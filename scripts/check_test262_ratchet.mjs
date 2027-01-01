#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

export function evaluateSmokeRatchet(summary, smokeCasesCount) {
  const failures = [];
  if (!summary || !summary.totals) {
    return { ok: false, failures: ["Missing summary.totals"] };
  }
  const t = summary.totals;
  if (t.total < smokeCasesCount) {
    failures.push(`smoke total=${t.total} < expected=${smokeCasesCount}`);
  }
  if (t.not_run !== 0) {
    failures.push(`smoke not_run=${t.not_run} (must be 0)`);
  }
  if ((t.crash ?? 0) !== 0) {
    failures.push(`smoke crash=${t.crash} (must be 0)`);
  }
  if (t.fail !== 0) {
    failures.push(`smoke fail=${t.fail} (must be 0)`);
  }
  if (t.timeout !== 0) {
    failures.push(`smoke timeout=${t.timeout} (must be 0)`);
  }
  if (t.skip !== 0) {
    failures.push(`smoke skip=${t.skip} (must be 0)`);
  }
  if (t.pass !== t.total) {
    failures.push(`smoke pass=${t.pass} != total=${t.total}`);
  }
  return { ok: failures.length === 0, failures };
}

function categoryKey(relPath) {
  const parts = String(relPath || "").split("/");
  if (parts.length >= 2) return `${parts[0]}/${parts[1]}`;
  return parts[0] || "unknown";
}

function caseStatus(entry) {
  if (!entry) return "";
  return typeof entry === "string" ? entry : entry.status || "";
}

export function evaluateFullRatchet(summary, baseline, options = {}) {
  const { currentNonPass = null, baselineNonPass = null, reverify = null } = options;
  const failures = [];
  const improvements = [];

  if (summary.test262_commit !== baseline.test262_commit) {
    failures.push(
      `test262_commit mismatch: got ${summary.test262_commit}, expected ${baseline.test262_commit}`,
    );
  }

  if (summary.totals.not_run !== 0) {
    failures.push(`not_run=${summary.totals.not_run} (must be 0)`);
  }

  if (summary.totals.total < baseline.min_total) {
    failures.push(`total=${summary.totals.total} < min_total=${baseline.min_total}`);
  }

  if (
    baseline.case_id_sha256 &&
    summary.case_id_sha256 &&
    summary.case_id_sha256 !== baseline.case_id_sha256
  ) {
    failures.push(
      `case_id_sha256 mismatch: got ${summary.case_id_sha256}, expected ${baseline.case_id_sha256}`,
    );
  }

  const observedCrash = summary.totals.crash ?? 0;
  const maxCrash = baseline.max_crash ?? 0;
  if (observedCrash > maxCrash) {
    failures.push(`crash=${observedCrash} > max_crash=${maxCrash}`);
  }

  // Strictly validate isolated timeout re-verification: never allow relaxed
  // timeout_ms or multi-worker reverify to credit parallel timeouts.
  const reverifyMap = new Map();
  const recoveredSet = new Set();
  const recoveredByCategory = new Map();
  let reverifyValid = true;
  if (reverify && Array.isArray(reverify.cases)) {
    if (
      reverify.timeout_ms != null &&
      summary.timeout_ms != null &&
      reverify.timeout_ms > summary.timeout_ms
    ) {
      reverifyValid = false;
      failures.push(
        `reverify timeout_ms=${reverify.timeout_ms} > summary timeout_ms=${summary.timeout_ms} (timeout relaxation disallowed)`,
      );
    }
    if (reverify.workers != null && reverify.workers !== 1) {
      reverifyValid = false;
      failures.push(`reverify workers=${reverify.workers} (must be 1)`);
    }
    if (reverifyValid) {
      const curCases = currentNonPass?.cases || null;
      for (const c of reverify.cases) {
        const caseId = `${c.path}#${c.variant}`;
        reverifyMap.set(caseId, c);
        if (
          c.isolated_status === "PASS" &&
          c.classification === "env_contention_recovered" &&
          (!curCases || caseStatus(curCases[caseId]) === "TIMEOUT")
        ) {
          if (!recoveredSet.has(caseId)) {
            recoveredSet.add(caseId);
            const cat = categoryKey(c.path);
            recoveredByCategory.set(cat, (recoveredByCategory.get(cat) ?? 0) + 1);
          }
        }
      }
    }
  }

  const rawPass = summary.totals.pass;
  const rawTimeout = summary.totals.timeout;
  const recoveredCount = Math.min(recoveredSet.size, rawTimeout);
  const effectivePass = rawPass + recoveredCount;
  const persistentTimeout = rawTimeout - recoveredCount;
  const maxRawTimeout = baseline.max_raw_timeout ?? Math.max(baseline.max_timeout * 4, 50);

  if (effectivePass < baseline.min_pass) {
    failures.push(
      `effective_pass=${effectivePass} (raw=${rawPass}, recovered=${recoveredCount}) < min_pass=${baseline.min_pass}`,
    );
  } else if (effectivePass > baseline.min_pass) {
    improvements.push(
      `pass +${effectivePass - baseline.min_pass} (${baseline.min_pass} -> ${effectivePass})`,
    );
  }

  if (persistentTimeout > baseline.max_timeout) {
    failures.push(
      `persistent_timeout=${persistentTimeout} (raw=${rawTimeout}, recovered=${recoveredCount}) > max_timeout=${baseline.max_timeout}`,
    );
  }

  if (rawTimeout > maxRawTimeout) {
    failures.push(`raw_timeout=${rawTimeout} > max_raw_timeout=${maxRawTimeout}`);
  }

  const observedShim = summary.by_cause?.transpiler_shim ?? 0;
  if (observedShim > baseline.max_transpiler_shim) {
    failures.push(
      `transpiler_shim=${observedShim} > max_transpiler_shim=${baseline.max_transpiler_shim}`,
    );
  }

  for (const [cat, minPass] of Object.entries(baseline.category_min_pass || {}).sort()) {
    const rawCatPass = summary.by_category?.[cat]?.pass ?? 0;
    const effectiveCatPass = rawCatPass + (recoveredByCategory.get(cat) ?? 0);
    if (effectiveCatPass < minPass) {
      failures.push(
        `category ${cat}: effective_pass=${effectiveCatPass} (raw=${rawCatPass}) < min_pass=${minPass}`,
      );
    } else if (effectiveCatPass > minPass) {
      improvements.push(`${cat}: +${effectiveCatPass - minPass}`);
    }
  }

  const diffReport = {
    schema_version: 2,
    case_id_diff_enabled: false,
    test262_commit: summary.test262_commit,
    case_id_sha256: summary.case_id_sha256 || null,
    baseline_case_id_sha256: baselineNonPass?.case_id_sha256 || baseline.case_id_sha256 || null,
    case_id_set_match: null,
    raw_totals: {
      total: summary.totals.total,
      pass: rawPass,
      fail: summary.totals.fail,
      crash: observedCrash,
      skip: summary.totals.skip,
      timeout: rawTimeout,
      not_run: summary.totals.not_run,
    },
    effective_totals: {
      pass: effectivePass,
      persistent_timeout: persistentTimeout,
      recovered_timeout: recoveredCount,
    },
    new_fail_cases: [],
    new_crash_cases: [],
    new_skip_cases: [],
    persistent_timeout_regressions: [],
    contention_timeout_cases: [],
    new_pass_cases: [],
    status_changed_cases: [],
  };

  if (currentNonPass && baselineNonPass) {
    diffReport.case_id_diff_enabled = true;
    if (currentNonPass.case_id_sha256 && baselineNonPass.case_id_sha256) {
      diffReport.case_id_set_match =
        currentNonPass.case_id_sha256 === baselineNonPass.case_id_sha256;
      if (!diffReport.case_id_set_match) {
        failures.push(
          `non_pass case_id_sha256 mismatch: got ${currentNonPass.case_id_sha256}, expected ${baselineNonPass.case_id_sha256}`,
        );
      }
    }

    const curCases = currentNonPass.cases || {};
    const baseCases = baselineNonPass.cases || {};

    for (const caseId of Object.keys(curCases).sort()) {
      const curStatus = caseStatus(curCases[caseId]);
      const baseStatus = caseStatus(baseCases[caseId]);
      if (!baseStatus) {
        if (curStatus === "CRASH") {
          diffReport.new_crash_cases.push(caseId);
        } else if (curStatus === "FAIL") {
          diffReport.new_fail_cases.push(caseId);
        } else if (curStatus === "SKIP") {
          diffReport.new_skip_cases.push(caseId);
        } else if (curStatus === "TIMEOUT") {
          const rev = reverifyMap.get(caseId);
          if (
            reverifyValid &&
            rev &&
            rev.isolated_status === "PASS" &&
            rev.classification === "env_contention_recovered"
          ) {
            diffReport.contention_timeout_cases.push(caseId);
          } else {
            diffReport.persistent_timeout_regressions.push(caseId);
          }
        } else {
          diffReport.new_fail_cases.push(caseId);
        }
      } else if (baseStatus !== curStatus) {
        diffReport.status_changed_cases.push({
          case_id: caseId,
          from: baseStatus,
          to: curStatus,
        });
        if (curStatus === "CRASH") {
          diffReport.new_crash_cases.push(caseId);
        }
      }
    }

    for (const caseId of Object.keys(baseCases).sort()) {
      if (!curCases[caseId]) {
        diffReport.new_pass_cases.push(caseId);
      }
    }

    if (diffReport.new_crash_cases.length > 0) {
      failures.push(
        `new_crash_cases=${diffReport.new_crash_cases.length}: ${diffReport.new_crash_cases.slice(0, 10).join(", ")}`,
      );
    }
    if (diffReport.new_fail_cases.length > 0) {
      failures.push(
        `new_fail_cases=${diffReport.new_fail_cases.length} (count-offsetting disallowed): ${diffReport.new_fail_cases.slice(0, 10).join(", ")}`,
      );
    }
    if (diffReport.new_skip_cases.length > 0) {
      failures.push(
        `new_skip_cases=${diffReport.new_skip_cases.length}: ${diffReport.new_skip_cases.slice(0, 10).join(", ")}`,
      );
    }
    if (diffReport.persistent_timeout_regressions.length > 0) {
      failures.push(
        `persistent_timeout_regressions=${diffReport.persistent_timeout_regressions.length}: ${diffReport.persistent_timeout_regressions.slice(0, 10).join(", ")}`,
      );
    }
  }

  return {
    ok: failures.length === 0,
    failures,
    improvements,
    diffReport,
  };
}

function parseCliArgs(argv) {
  const opts = {
    smoke: false,
    nonPass: "",
    baselineNonPass: "",
    reverify: "",
    diffOut: "",
    positional: [],
  };
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    if (k === "--smoke") opts.smoke = true;
    else if (k === "--non-pass") opts.nonPass = argv[++i];
    else if (k === "--baseline-non-pass") opts.baselineNonPass = argv[++i];
    else if (k === "--reverify") opts.reverify = argv[++i];
    else if (k === "--diff-out") opts.diffOut = argv[++i];
    else opts.positional.push(k);
  }
  return opts;
}

function runCli() {
  const opts = parseCliArgs(process.argv);

  if (opts.smoke) {
    const [summaryPath, smokeListPath] = opts.positional;
    if (!summaryPath || !smokeListPath) {
      console.error("Usage: check_test262_ratchet.mjs --smoke <summary.json> <smoke_cases.txt>");
      process.exit(64);
    }
    const summary = JSON.parse(fs.readFileSync(summaryPath, "utf8"));
    const smokeLines = fs
      .readFileSync(smokeListPath, "utf8")
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter((l) => l && !l.startsWith("#"));
    const res = evaluateSmokeRatchet(summary, smokeLines.length);
    console.log(
      `TEST262_SMOKE_RATCHET total=${summary.totals.total} pass=${summary.totals.pass} fail=${summary.totals.fail} crash=${summary.totals.crash ?? 0} timeout=${summary.totals.timeout} skip=${summary.totals.skip} not_run=${summary.totals.not_run}`,
    );
    if (!res.ok) {
      console.error(`TEST262_SMOKE_RATCHET_FAIL count=${res.failures.length}`);
      for (const f of res.failures) console.error(`  - ${f}`);
      process.exit(1);
    }
    console.log("TEST262_SMOKE_RATCHET_PASS");
    return;
  }

  const [summaryPath, baselinePath] = opts.positional;
  if (!summaryPath || !baselinePath) {
    console.error(
      "Usage: check_test262_ratchet.mjs <summary.json> <baseline.json> [--non-pass <path> --baseline-non-pass <path>] [--reverify <path>] [--diff-out <path>]",
    );
    process.exit(64);
  }

  const summary = JSON.parse(fs.readFileSync(summaryPath, "utf8"));
  const baseline = JSON.parse(fs.readFileSync(baselinePath, "utf8"));
  const currentNonPass = opts.nonPass && fs.existsSync(opts.nonPass)
    ? JSON.parse(fs.readFileSync(opts.nonPass, "utf8"))
    : null;
  const baselineNonPass = opts.baselineNonPass && fs.existsSync(opts.baselineNonPass)
    ? JSON.parse(fs.readFileSync(opts.baselineNonPass, "utf8"))
    : null;
  const reverify = opts.reverify && fs.existsSync(opts.reverify)
    ? JSON.parse(fs.readFileSync(opts.reverify, "utf8"))
    : null;

  const res = evaluateFullRatchet(summary, baseline, {
    currentNonPass,
    baselineNonPass,
    reverify,
  });

  if (opts.diffOut) {
    fs.mkdirSync(path.dirname(path.resolve(opts.diffOut)), { recursive: true });
    fs.writeFileSync(opts.diffOut, JSON.stringify(res.diffReport, null, 2) + "\n", "utf8");
  }

  const observedShim = summary.by_cause?.transpiler_shim ?? 0;
  const eff = res.diffReport.effective_totals;
  console.log(
    `TEST262_RATCHET commit=${summary.test262_commit} raw_pass=${summary.totals.pass}/${summary.totals.total} effective_pass=${eff.pass}/${summary.totals.total} (min_pass=${baseline.min_pass}) crash=${summary.totals.crash ?? 0} (max=${baseline.max_crash ?? 0}) raw_timeout=${summary.totals.timeout} persistent_timeout=${eff.persistent_timeout} (max=${baseline.max_timeout}) recovered=${eff.recovered_timeout} transpiler_shim=${observedShim} (max=${baseline.max_transpiler_shim})`,
  );

  if (res.diffReport.case_id_diff_enabled) {
    console.log(
      `TEST262_CASE_ID_DIFF new_fail=${res.diffReport.new_fail_cases.length} new_crash=${res.diffReport.new_crash_cases.length} new_skip=${res.diffReport.new_skip_cases.length} persistent_timeout=${res.diffReport.persistent_timeout_regressions.length} contention_timeout=${res.diffReport.contention_timeout_cases.length} new_pass=${res.diffReport.new_pass_cases.length}`,
    );
  }

  if (res.improvements.length > 0) {
    console.log(`TEST262_RATCHET_IMPROVEMENTS ${res.improvements.slice(0, 20).join(", ")}`);
  }

  if (!res.ok) {
    console.error(`TEST262_RATCHET_FAIL count=${res.failures.length}`);
    for (const f of res.failures) {
      console.error(`  - ${f}`);
    }
    process.exit(1);
  }

  console.log("TEST262_RATCHET_PASS");
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  runCli();
}
