#!/usr/bin/env node
import assert from "node:assert/strict";
import test from "node:test";
import { evaluateFullRatchet, evaluateSmokeRatchet } from "./check_test262_ratchet.mjs";
import { classifyReverifyResult } from "./reverify_test262_timeouts.mjs";

function makeBaseSummary() {
  return {
    test262_commit: "3bdf15a6e251c469fea90cc613486b84272785a7",
    case_id_sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    totals: {
      total: 47995,
      executed: 47163,
      pass: 46059,
      fail: 1102,
      crash: 0,
      skip: 832,
      timeout: 2,
      not_run: 0,
    },
    by_cause: {
      syntax_parser: 100,
      builtins_runtime: 1000,
      transpiler_shim: 0,
      upstream_blood_constraint: 2,
      harness_host_unsupported: 832,
    },
    by_category: {
      "built-ins/Array": { pass: 3075 },
      "language/expressions": { pass: 10877 },
    },
  };
}

function makeBaseline() {
  return {
    test262_commit: "3bdf15a6e251c469fea90cc613486b84272785a7",
    case_id_sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    min_total: 47995,
    min_pass: 46048,
    max_timeout: 13,
    max_crash: 0,
    max_transpiler_shim: 0,
    category_min_pass: {
      "built-ins/Array": 3075,
      "language/expressions": 10877,
    },
  };
}

function makeNonPass(cases) {
  return {
    schema_version: 1,
    test262_commit: "3bdf15a6e251c469fea90cc613486b84272785a7",
    case_id_sha256: "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    total_cases: 47995,
    non_pass_count: Object.keys(cases).length,
    cases,
  };
}

test("full ratchet passes on clean matching baseline", () => {
  const res = evaluateFullRatchet(makeBaseSummary(), makeBaseline(), {
    currentNonPass: makeNonPass({ "a/b.js#non-strict": { status: "FAIL" } }),
    baselineNonPass: makeNonPass({ "a/b.js#non-strict": { status: "FAIL" } }),
  });
  assert.equal(res.ok, true);
  assert.equal(res.failures.length, 0);
  assert.equal(res.diffReport.new_fail_cases.length, 0);
  assert.equal(res.diffReport.new_pass_cases.length, 0);
});

test("negative: count-offset regression (+1 pass, +1 fail, net 0) MUST FAIL", () => {
  const res = evaluateFullRatchet(makeBaseSummary(), makeBaseline(), {
    currentNonPass: makeNonPass({
      "new/regressed.js#non-strict": { status: "FAIL" },
    }),
    baselineNonPass: makeNonPass({
      "old/fixed.js#non-strict": { status: "FAIL" },
    }),
  });
  assert.equal(res.ok, false);
  assert.deepEqual(res.diffReport.new_fail_cases, ["new/regressed.js#non-strict"]);
  assert.deepEqual(res.diffReport.new_pass_cases, ["old/fixed.js#non-strict"]);
  assert.ok(res.failures.some((f) => f.includes("new_fail_cases=1")));
});

test("negative: CRASH MUST FAIL even when total pass >= min_pass", () => {
  const summary = makeBaseSummary();
  summary.totals.crash = 1;
  summary.totals.fail = 1101;
  const res = evaluateFullRatchet(summary, makeBaseline(), {
    currentNonPass: makeNonPass({ "c/crash.js#non-strict": { status: "CRASH" } }),
    baselineNonPass: makeNonPass({}),
  });
  assert.equal(res.ok, false);
  assert.ok(res.failures.some((f) => f.includes("crash=1")));
  assert.deepEqual(res.diffReport.new_crash_cases, ["c/crash.js#non-strict"]);
});

test("negative: persistent new TIMEOUT MUST FAIL", () => {
  const res = evaluateFullRatchet(makeBaseSummary(), makeBaseline(), {
    currentNonPass: makeNonPass({ "t/slow.js#non-strict": { status: "TIMEOUT" } }),
    baselineNonPass: makeNonPass({}),
    reverify: {
      cases: [
        {
          path: "t/slow.js",
          variant: "non-strict",
          isolated_status: "TIMEOUT",
          classification: "persistent_timeout",
        },
      ],
    },
  });
  assert.equal(res.ok, false);
  assert.deepEqual(res.diffReport.persistent_timeout_regressions, ["t/slow.js#non-strict"]);
});

test("positive: env-contention recovered TIMEOUT within max_timeout passes and is recorded", () => {
  const res = evaluateFullRatchet(makeBaseSummary(), makeBaseline(), {
    currentNonPass: makeNonPass({ "t/jitter.js#non-strict": { status: "TIMEOUT" } }),
    baselineNonPass: makeNonPass({}),
    reverify: {
      cases: [
        {
          path: "t/jitter.js",
          variant: "non-strict",
          isolated_status: "PASS",
          classification: "env_contention_recovered",
        },
      ],
    },
  });
  assert.equal(res.ok, true);
  assert.deepEqual(res.diffReport.contention_timeout_cases, ["t/jitter.js#non-strict"]);
  assert.deepEqual(res.diffReport.persistent_timeout_regressions, []);
});

test("negative: not_run > 0 MUST FAIL", () => {
  const summary = makeBaseSummary();
  summary.totals.not_run = 1;
  const res = evaluateFullRatchet(summary, makeBaseline());
  assert.equal(res.ok, false);
  assert.ok(res.failures.some((f) => f.includes("not_run=1")));
});

test("negative: test262_commit mismatch MUST FAIL", () => {
  const summary = makeBaseSummary();
  summary.test262_commit = "0000000000000000000000000000000000000000";
  const res = evaluateFullRatchet(summary, makeBaseline());
  assert.equal(res.ok, false);
  assert.ok(res.failures.some((f) => f.includes("test262_commit mismatch")));
});

test("negative: case_id_sha256 mismatch MUST FAIL", () => {
  const summary = makeBaseSummary();
  summary.case_id_sha256 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
  const res = evaluateFullRatchet(summary, makeBaseline());
  assert.equal(res.ok, false);
  assert.ok(res.failures.some((f) => f.includes("case_id_sha256 mismatch")));
});

test("negative: category_min_pass regression MUST FAIL", () => {
  const summary = makeBaseSummary();
  summary.by_category["built-ins/Array"].pass = 3074;
  const res = evaluateFullRatchet(summary, makeBaseline());
  assert.equal(res.ok, false);
  assert.ok(res.failures.some((f) => f.includes("category built-ins/Array")));
});

test("negative: transpiler_shim > 0 MUST FAIL", () => {
  const summary = makeBaseSummary();
  summary.by_cause.transpiler_shim = 1;
  const res = evaluateFullRatchet(summary, makeBaseline());
  assert.equal(res.ok, false);
  assert.ok(res.failures.some((f) => f.includes("transpiler_shim=1")));
});

test("smoke ratchet passes on 100% pass and fails on any failure/skip/timeout", () => {
  const okRes = evaluateSmokeRatchet(
    { totals: { total: 60, pass: 60, fail: 0, crash: 0, skip: 0, timeout: 0, not_run: 0 } },
    60,
  );
  assert.equal(okRes.ok, true);

  const failRes = evaluateSmokeRatchet(
    { totals: { total: 60, pass: 59, fail: 1, crash: 0, skip: 0, timeout: 0, not_run: 0 } },
    60,
  );
  assert.equal(failRes.ok, false);
  assert.ok(failRes.failures.some((f) => f.includes("smoke fail=1")));
});

test("reverify distinguishes HeapLimitError from TimeoutError on exitCode 3", () => {
  const item = {
    relPath: "built-ins/Array/oom.js",
    variant: "non-strict",
    meta: { negative: null, flags: [], includes: [], features: [] },
  };
  const heapRes = classifyReverifyResult(item, {
    exitCode: 3,
    signal: null,
    hardKilled: false,
    stdout: "__HEME_T262_RUNTIME__\n",
    stderr: JSON.stringify({ ok: false, error: { kind: "HeapLimitError", name: "RangeError", message: "OOM" } }),
  });
  assert.equal(heapRes.isolatedStatus, "FAIL");
  assert.equal(heapRes.classification, "isolated_non_pass");

  const timeoutRes = classifyReverifyResult(item, {
    exitCode: 3,
    signal: null,
    hardKilled: false,
    stdout: "__HEME_T262_RUNTIME__\n",
    stderr: JSON.stringify({ ok: false, error: { kind: "TimeoutError", name: "TimeoutError", message: "timeout" } }),
  });
  assert.equal(timeoutRes.isolatedStatus, "TIMEOUT");
  assert.equal(timeoutRes.classification, "persistent_timeout");
});

test("reverify honors negative and async frontmatter semantics instead of exitCode === 0", () => {
  const negItem = {
    relPath: "language/neg.js",
    variant: "non-strict",
    meta: { negative: { phase: "runtime", type: "TypeError" }, flags: [], includes: [], features: [] },
  };
  const negPassRes = classifyReverifyResult(negItem, {
    exitCode: 0,
    signal: null,
    hardKilled: false,
    stdout: "__HEME_T262_RUNTIME__\n",
    stderr: "",
  });
  assert.equal(negPassRes.isolatedStatus, "FAIL");
  assert.equal(negPassRes.classification, "isolated_non_pass");

  const asyncItem = {
    relPath: "language/async.js",
    variant: "non-strict",
    meta: { negative: null, flags: ["async"], includes: [], features: [] },
  };
  const asyncMissingDone = classifyReverifyResult(asyncItem, {
    exitCode: 0,
    signal: null,
    hardKilled: false,
    stdout: "__HEME_T262_RUNTIME__\n",
    stderr: "",
  });
  assert.equal(asyncMissingDone.isolatedStatus, "FAIL");
  assert.equal(asyncMissingDone.classification, "isolated_non_pass");
});

test("effective ratchet credits same-timeout isolated env_contention_recovered cases", () => {
  const summary = makeBaseSummary();
  summary.timeout_ms = 1500;
  summary.totals.pass = 46042;
  summary.totals.timeout = 19;
  summary.by_category["built-ins/Array"].pass = 3074;
  const reverifyCases = Array.from({ length: 17 }, (_, i) => ({
    path: i === 0 ? "built-ins/Array/slow.js" : `language/expressions/slow_${i}.js`,
    variant: "non-strict",
    isolated_status: "PASS",
    classification: "env_contention_recovered",
  }));
  const res = evaluateFullRatchet(summary, makeBaseline(), {
    reverify: { timeout_ms: 1500, workers: 1, cases: reverifyCases },
  });
  assert.equal(res.ok, true);
  assert.equal(res.diffReport.effective_totals.pass, 46059);
  assert.equal(res.diffReport.effective_totals.persistent_timeout, 2);
  assert.equal(res.diffReport.effective_totals.recovered_timeout, 17);
});

test("negative: reverify with relaxed timeout_ms MUST FAIL", () => {
  const summary = makeBaseSummary();
  summary.timeout_ms = 1500;
  summary.totals.pass = 46042;
  summary.totals.timeout = 19;
  const res = evaluateFullRatchet(summary, makeBaseline(), {
    reverify: {
      timeout_ms: 3000,
      workers: 1,
      cases: [
        {
          path: "built-ins/Array/slow.js",
          variant: "non-strict",
          isolated_status: "PASS",
          classification: "env_contention_recovered",
        },
      ],
    },
  });
  assert.equal(res.ok, false);
  assert.ok(res.failures.some((f) => f.includes("timeout relaxation disallowed")));
});

test("negative: raw_timeout exceeding max_raw_timeout MUST FAIL even when recovered", () => {
  const summary = makeBaseSummary();
  summary.timeout_ms = 1500;
  summary.totals.pass = 46008;
  summary.totals.timeout = 51;
  const baseline = { ...makeBaseline(), max_raw_timeout: 50 };
  const reverifyCases = Array.from({ length: 51 }, (_, i) => ({
    path: `language/expressions/t_${i}.js`,
    variant: "non-strict",
    isolated_status: "PASS",
    classification: "env_contention_recovered",
  }));
  const res = evaluateFullRatchet(summary, baseline, {
    reverify: { timeout_ms: 1500, workers: 1, cases: reverifyCases },
  });
  assert.equal(res.ok, false);
  assert.ok(res.failures.some((f) => f.includes("raw_timeout=51 > max_raw_timeout=50")));
});

test("compact string non_pass_cases.json format detects count-offsetting regression", () => {
  const res = evaluateFullRatchet(makeBaseSummary(), makeBaseline(), {
    currentNonPass: makeNonPass({ "new/fail.js#non-strict": "FAIL" }),
    baselineNonPass: makeNonPass({ "old/fail.js#non-strict": "FAIL" }),
  });
  assert.equal(res.ok, false);
  assert.deepEqual(res.diffReport.new_fail_cases, ["new/fail.js#non-strict"]);
  assert.deepEqual(res.diffReport.new_pass_cases, ["old/fail.js#non-strict"]);
});
