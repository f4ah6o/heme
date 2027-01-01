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

  if (summary.totals.pass < baseline.min_pass) {
    failures.push(`pass=${summary.totals.pass} < min_pass=${baseline.min_pass}`);
  } else if (summary.totals.pass > baseline.min_pass) {
    improvements.push(
      `pass +${summary.totals.pass - baseline.min_pass} (${baseline.min_pass} -> ${summary.totals.pass})`,
    );
  }

  if (summary.totals.timeout > baseline.max_timeout) {
    failures.push(`timeout=${summary.totals.timeout} > max_timeout=${baseline.max_timeout}`);
  }

  const observedShim = summary.by_cause?.transpiler_shim ?? 0;
  if (observedShim > baseline.max_transpiler_shim) {
    failures.push(
      `transpiler_shim=${observedShim} > max_transpiler_shim=${baseline.max_transpiler_shim}`,
    );
  }

  for (const [cat, minPass] of Object.entries(baseline.category_min_pass || {}).sort()) {
    const actual = summary.by_category?.[cat]?.pass ?? 0;
    if (actual < minPass) {
      failures.push(`category ${cat}: pass=${actual} < min_pass=${minPass}`);
    } else if (actual > minPass) {
      improvements.push(`${cat}: +${actual - minPass}`);
    }
  }

  const diffReport = {
    schema_version: 1,
    case_id_diff_enabled: false,
    test262_commit: summary.test262_commit,
    case_id_sha256: summary.case_id_sha256 || null,
    baseline_case_id_sha256: baselineNonPass?.case_id_sha256 || baseline.case_id_sha256 || null,
    case_id_set_match: null,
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

    const reverifyMap = new Map();
    if (reverify && Array.isArray(reverify.cases)) {
      for (const c of reverify.cases) {
        reverifyMap.set(`${c.path}#${c.variant}`, c);
      }
    }

    const curCases = currentNonPass.cases || {};
    const baseCases = baselineNonPass.cases || {};

    for (const caseId of Object.keys(curCases).sort()) {
      const cur = curCases[caseId];
      const base = baseCases[caseId];
      if (!base) {
        if (cur.status === "CRASH") {
          diffReport.new_crash_cases.push(caseId);
        } else if (cur.status === "FAIL") {
          diffReport.new_fail_cases.push(caseId);
        } else if (cur.status === "SKIP") {
          diffReport.new_skip_cases.push(caseId);
        } else if (cur.status === "TIMEOUT") {
          const rev = reverifyMap.get(caseId);
          if (rev && rev.isolated_status === "PASS" && rev.classification === "env_contention_recovered") {
            diffReport.contention_timeout_cases.push(caseId);
          } else {
            diffReport.persistent_timeout_regressions.push(caseId);
          }
        } else {
          diffReport.new_fail_cases.push(caseId);
        }
      } else if (base.status !== cur.status) {
        diffReport.status_changed_cases.push({
          case_id: caseId,
          from: base.status,
          to: cur.status,
        });
        if (cur.status === "CRASH") {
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
  console.log(
    `TEST262_RATCHET commit=${summary.test262_commit} pass=${summary.totals.pass}/${summary.totals.total} (min_pass=${baseline.min_pass}) crash=${summary.totals.crash ?? 0} (max=${baseline.max_crash ?? 0}) timeout=${summary.totals.timeout} (max=${baseline.max_timeout}) transpiler_shim=${observedShim} (max=${baseline.max_transpiler_shim})`,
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
