#!/usr/bin/env node
import crypto from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawn } from "node:child_process";
import { pathToFileURL } from "node:url";

const RUNTIME_MARKER = "__HEME_T262_RUNTIME__";
const ASYNC_DONE_MARKER = "Test262:AsyncTestComplete";
const ASYNC_FAIL_PREFIX = "Test262:AsyncTestFailure:";

const UPSTREAM_UNSUPPORTED_FEATURES = new Set([
  "Temporal",
  "ShadowRealm",
  "Atomics",
  "Atomics.waitAsync",
  "SharedArrayBuffer",
  "Float16Array",
  "decorators",
  "explicit-resource-management",
  "iterator-helpers",
  "set-methods",
  "resizable-arraybuffer",
  "arraybuffer-transfer",
  "uint8array-base64",
  "regexp-v-flag",
  "regexp-duplicate-named-groups",
  "regexp-modifiers",
  "FinalizationRegistry",
  "WeakRef",
  "tail-call-optimization",
  "import-attributes",
  "import-assertions",
  "import-defer",
  "source-phase-imports",
  "json-modules",
  "Math.sumPrecise",
  "RegExp.escape",
  "Promise.try",
  "Error.isError",
  "Array.fromAsync",
  "Symbol.dispose",
  "Symbol.asyncDispose",
  "joint-iteration",
  "immutable-arraybuffer",
  "upsert",
]);

function isUpstreamUnsupportedFeature(feat) {
  if (UPSTREAM_UNSUPPORTED_FEATURES.has(feat)) return true;
  if (feat.startsWith("Intl.") || feat.startsWith("Temporal")) return true;
  return false;
}

function parseArgs(argv) {
  const opts = {
    config: "test262/config.json",
    test262Dir: "",
    cliBin: "",
    suites: null,
    caseList: "",
    mode: null,
    timeoutMs: null,
    hardKillGraceMs: null,
    heapLimitBytes: null,
    workers: Math.max(1, os.cpus().length),
    maxTests: 0,
    out: "/tmp/test262_summary.json",
    jsonl: "",
    nonPassOut: "",
    retryTimeoutsSerial: false,
  };
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    if (k === "--config") opts.config = argv[++i];
    else if (k === "--test262-dir") opts.test262Dir = argv[++i];
    else if (k === "--cli-bin") opts.cliBin = argv[++i];
    else if (k === "--suites") opts.suites = argv[++i].split(",").map((s) => s.trim()).filter(Boolean);
    else if (k === "--case-list") opts.caseList = argv[++i];
    else if (k === "--mode") opts.mode = argv[++i];
    else if (k === "--timeout-ms") opts.timeoutMs = Number(argv[++i]);
    else if (k === "--hard-kill-grace-ms") opts.hardKillGraceMs = Number(argv[++i]);
    else if (k === "--heap-limit") opts.heapLimitBytes = Number(argv[++i]);
    else if (k === "--workers") opts.workers = Math.max(1, Number(argv[++i]));
    else if (k === "--max-tests") opts.maxTests = Math.max(0, Number(argv[++i]));
    else if (k === "--out") opts.out = argv[++i];
    else if (k === "--jsonl") opts.jsonl = argv[++i];
    else if (k === "--non-pass-out") opts.nonPassOut = argv[++i];
    else if (k === "--retry-timeouts-serial") opts.retryTimeoutsSerial = true;
    else {
      console.error(`Unknown argument: ${k}`);
      process.exit(64);
    }
  }
  return opts;
}

function stripQuotes(v) {
  const t = v.trim();
  if ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'"))) {
    return t.slice(1, -1);
  }
  return t;
}

function parseInlineArray(raw) {
  const inner = raw.trim().slice(1, -1).trim();
  if (!inner) return [];
  return inner.split(",").map((s) => stripQuotes(s)).filter(Boolean);
}

function parseFrontmatter(source) {
  const start = source.indexOf("/*---");
  const end = start >= 0 ? source.indexOf("---*/", start + 5) : -1;
  const meta = {
    negative: null,
    flags: [],
    includes: [],
    features: [],
  };
  if (start < 0 || end < 0) return meta;

  const yaml = source.slice(start + 5, end);
  const lines = yaml.split(/\r?\n/);
  let currentListKey = null;
  let inNegative = false;

  for (const rawLine of lines) {
    const trimmed = rawLine.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;

    const indent = rawLine.length - rawLine.trimStart().length;
    if (indent === 0) {
      currentListKey = null;
      inNegative = false;

      const colonIdx = trimmed.indexOf(":");
      if (colonIdx < 0) continue;
      const key = trimmed.slice(0, colonIdx).trim();
      const val = trimmed.slice(colonIdx + 1).trim();

      if (key === "negative") {
        meta.negative = { phase: "", type: "" };
        inNegative = true;
      } else if (key === "flags" || key === "includes" || key === "features") {
        if (val.startsWith("[") && val.endsWith("]")) {
          meta[key] = parseInlineArray(val);
        } else if (!val) {
          currentListKey = key;
        }
      }
    } else if (inNegative && meta.negative) {
      const colonIdx = trimmed.indexOf(":");
      if (colonIdx > 0) {
        const nkey = trimmed.slice(0, colonIdx).trim();
        const nval = stripQuotes(trimmed.slice(colonIdx + 1));
        if (nkey === "phase" || nkey === "type") {
          meta.negative[nkey] = nval;
        }
      }
    } else if (currentListKey && trimmed.startsWith("-")) {
      const item = stripQuotes(trimmed.slice(1));
      if (item) meta[currentListKey].push(item);
    }
  }

  return meta;
}

function collectTestFiles(rootDir, suites) {
  const testRoot = path.join(rootDir, "test");
  const files = [];

  function walk(dir) {
    const entries = fs.readdirSync(dir, { withFileTypes: true });
    entries.sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
    for (const ent of entries) {
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) {
        walk(full);
      } else if (ent.isFile() && ent.name.endsWith(".js") && !ent.name.endsWith("_FIXTURE.js")) {
        files.push(path.relative(testRoot, full).split(path.sep).join("/"));
      }
    }
  }

  for (const suite of suites) {
    const suiteDir = path.join(testRoot, suite);
    if (!fs.existsSync(suiteDir)) {
      console.error(`Suite directory not found: ${suiteDir}`);
      process.exit(1);
    }
    walk(suiteDir);
  }
  return files;
}

function loadCaseList(rootDir, caseListPath) {
  const testRoot = path.join(rootDir, "test");
  const raw = fs.readFileSync(caseListPath, "utf8");
  const files = [];
  const seen = new Set();
  for (const rawLine of raw.split(/\r?\n/)) {
    const line = rawLine.trim();
    if (!line || line.startsWith("#")) continue;
    const normalized = line.startsWith("test/") ? line.slice("test/".length) : line;
    if (seen.has(normalized)) continue;
    const full = path.join(testRoot, normalized);
    if (!fs.existsSync(full)) {
      console.error(`Case list entry not found in test262: ${normalized}`);
      process.exit(1);
    }
    seen.add(normalized);
    files.push(normalized);
  }
  if (files.length === 0) {
    console.error(`Case list is empty: ${caseListPath}`);
    process.exit(1);
  }
  return files;
}

function categoryKey(relPath) {
  const parts = relPath.split("/");
  if (parts.length >= 2) return `${parts[0]}/${parts[1]}`;
  return parts[0] || "unknown";
}

function expandVariants(relPath, meta, mode) {
  const flags = new Set(meta.flags);
  if (flags.has("module")) {
    return [{ relPath, variant: "module", skip: true, skipReason: "module_flag", meta }];
  }
  if (flags.has("raw")) {
    return [{ relPath, variant: "raw", skip: false, meta }];
  }
  if (flags.has("onlyStrict")) {
    return [{ relPath, variant: "strict", skip: false, meta }];
  }
  if (flags.has("noStrict")) {
    return [{ relPath, variant: "non-strict", skip: false, meta }];
  }
  if (mode === "both") {
    return [
      { relPath, variant: "non-strict", skip: false, meta },
      { relPath, variant: "strict", skip: false, meta },
    ];
  }
  return [{ relPath, variant: "non-strict", skip: false, meta }];
}

function buildSource(testSource, variant, meta, harnessCache, harnessDir) {
  if (variant === "raw") {
    return { ok: true, code: testSource };
  }
  const chunks = [];
  if (variant === "strict") {
    chunks.push('"use strict";');
  }
  const includes = ["assert.js", "sta.js"];
  if (meta.flags.includes("async")) {
    includes.push("doneprintHandle.js");
  }
  for (const inc of meta.includes) {
    if (!includes.includes(inc)) includes.push(inc);
  }
  for (const inc of includes) {
    let text = harnessCache.get(inc);
    if (text === undefined) {
      const full = path.join(harnessDir, inc);
      if (!fs.existsSync(full)) {
        return { ok: false, missingInclude: inc };
      }
      text = fs.readFileSync(full, "utf8");
      harnessCache.set(inc, text);
    }
    chunks.push(text);
  }
  chunks.push(`console.log("${RUNTIME_MARKER}");`);
  chunks.push(testSource);
  return { ok: true, code: chunks.join("\n") };
}

function parseJsonError(stderr) {
  const lines = stderr.split(/\r?\n/);
  for (let i = lines.length - 1; i >= 0; i--) {
    const line = lines[i].trim();
    if (line.startsWith("{") && line.endsWith("}")) {
      try {
        const obj = JSON.parse(line);
        if (obj && obj.ok === false && obj.error) return obj.error;
      } catch {
        // ignore non-JSON lines
      }
    }
  }
  return null;
}

function runHemeProcess(cliBin, sourceCode, timeoutMs, hardKillGraceMs, heapLimitBytes) {
  return new Promise((resolve) => {
    const args = [
      "--test262",
      "--json-result",
      "--timeout-ms",
      String(timeoutMs),
      "--heap-limit",
      String(heapLimitBytes),
      "-",
    ];
    const child = spawn(cliBin, args, { stdio: ["pipe", "pipe", "pipe"] });
    const stdoutChunks = [];
    const stderrChunks = [];
    let hardKilled = false;

    const timer = setTimeout(() => {
      hardKilled = true;
      child.kill("SIGKILL");
    }, timeoutMs + hardKillGraceMs);

    child.stdout.on("data", (chunk) => stdoutChunks.push(chunk));
    child.stderr.on("data", (chunk) => stderrChunks.push(chunk));
    child.stdin.on("error", () => {});

    child.on("error", (err) => {
      clearTimeout(timer);
      resolve({
        exitCode: -1,
        signal: null,
        stdout: "",
        stderr: String(err),
        hardKilled: false,
      });
    });

    child.on("close", (code, signal) => {
      clearTimeout(timer);
      resolve({
        exitCode: code,
        signal,
        stdout: Buffer.concat(stdoutChunks).toString("utf8"),
        stderr: Buffer.concat(stderrChunks).toString("utf8"),
        hardKilled,
      });
    });

    child.stdin.end(sourceCode);
  });
}

function classifyFailureCause(meta, detail) {
  if (detail.status === "SKIP") {
    return "harness_host_unsupported";
  }
  if (detail.status === "TIMEOUT") {
    return "upstream_blood_constraint";
  }
  if (
    detail.status === "CRASH" ||
    detail.signal ||
    detail.reason === "native_crash" ||
    detail.reason === "non_json_crash"
  ) {
    return "transpiler_shim";
  }
  const msg = `${detail.errorName || ""} ${detail.errorMessage || ""} ${detail.stderr || ""}`;
  if (/PanicError|unreachable|index out of bounds|MoonBit/i.test(msg)) {
    return "transpiler_shim";
  }
  if (detail.errorKind === "HeapLimitError") {
    return "upstream_blood_constraint";
  }
  if (
    msg.includes("heme-test262 host:") ||
    msg.includes("bmoon-js host:") ||
    msg.includes("$262.") ||
    msg.includes("IsHTMLDDA") ||
    detail.reason === "missing_harness_include"
  ) {
    return "harness_host_unsupported";
  }
  if (meta.features.some(isUpstreamUnsupportedFeature)) {
    return "upstream_blood_constraint";
  }
  if (
    detail.observedPhase === "parse" ||
    (meta.negative && meta.negative.phase === "parse")
  ) {
    return "syntax_parser";
  }
  return "builtins_runtime";
}

function evaluateRun(item, proc) {
  const { relPath, variant, meta } = item;
  const isAsync = meta.flags.includes("async");
  const isRaw = variant === "raw";

  if (proc.hardKilled) {
    const detail = {
      path: relPath,
      variant,
      status: "TIMEOUT",
      reason: "hard_kill_timeout",
      errorKind: "TimeoutError",
      errorName: "TimeoutError",
      errorMessage: "Killed after hard timeout grace period",
      observedPhase: "runtime",
    };
    detail.cause = classifyFailureCause(meta, detail);
    return detail;
  }

  if (proc.signal) {
    const detail = {
      path: relPath,
      variant,
      status: "CRASH",
      reason: "native_crash",
      signal: proc.signal,
      errorKind: "Crash",
      errorName: proc.signal,
      errorMessage: `Terminated by signal ${proc.signal}`,
      stderr: proc.stderr.slice(0, 300),
      observedPhase: "runtime",
    };
    detail.cause = classifyFailureCause(meta, detail);
    return detail;
  }

  const errObj = parseJsonError(proc.stderr);
  const reachedRuntime = isRaw ? proc.exitCode !== 2 : proc.stdout.includes(RUNTIME_MARKER);

  if (proc.exitCode === 3) {
    if (errObj && errObj.kind === "TimeoutError") {
      const detail = {
        path: relPath,
        variant,
        status: "TIMEOUT",
        reason: "vm_timeout",
        errorKind: "TimeoutError",
        errorName: errObj.name || "TimeoutError",
        errorMessage: errObj.message || "Execution timed out",
        observedPhase: reachedRuntime ? "runtime" : "parse",
      };
      detail.cause = classifyFailureCause(meta, detail);
      return detail;
    }
    const detail = {
      path: relPath,
      variant,
      status: "FAIL",
      reason: "heap_limit",
      errorKind: errObj?.kind || "HeapLimitError",
      errorName: errObj?.name || "HeapLimitError",
      errorMessage: errObj?.message || proc.stderr.slice(0, 200),
      observedPhase: reachedRuntime ? "runtime" : "parse",
    };
    detail.cause = classifyFailureCause(meta, detail);
    return detail;
  }

  if (proc.exitCode !== 0 && !errObj) {
    const detail = {
      path: relPath,
      variant,
      status: "CRASH",
      reason: "non_json_crash",
      errorKind: "Crash",
      errorName: `ExitCode(${proc.exitCode})`,
      errorMessage: proc.stderr.trim().slice(0, 300) || `Unexpected exit code ${proc.exitCode}`,
      stderr: proc.stderr.slice(0, 300),
      observedPhase: reachedRuntime ? "runtime" : "parse",
    };
    detail.cause = classifyFailureCause(meta, detail);
    return detail;
  }

  const observedPhase =
    proc.exitCode === 0
      ? "none"
      : errObj && errObj.kind === "SyntaxError" && !reachedRuntime
        ? "parse"
        : "runtime";

  if (meta.negative) {
    const expPhase = meta.negative.phase || "runtime";
    const expType = meta.negative.type || "";

    if (expPhase === "parse") {
      if (
        observedPhase === "parse" &&
        errObj &&
        (!expType || errObj.name === expType || errObj.kind === expType)
      ) {
        return { path: relPath, variant, status: "PASS" };
      }
      const detail = {
        path: relPath,
        variant,
        status: "FAIL",
        reason: proc.exitCode === 0 ? "expected_parse_error_but_passed" : "wrong_parse_error",
        errorKind: errObj?.kind || "None",
        errorName: errObj?.name || "None",
        errorMessage:
          proc.exitCode === 0
            ? `Expected parse ${expType} but script succeeded`
            : `Expected parse ${expType}, got ${observedPhase} ${errObj?.name}: ${errObj?.message || ""}`,
        observedPhase,
      };
      detail.cause = classifyFailureCause(meta, detail);
      return detail;
    }

    if (expPhase === "runtime" || expPhase === "resolution") {
      const asyncFailLine = proc.stdout
        .split(/\r?\n/)
        .find((l) => l.includes(ASYNC_FAIL_PREFIX));
      if (
        observedPhase === "runtime" &&
        errObj &&
        (!expType || errObj.name === expType || errObj.kind === expType)
      ) {
        return { path: relPath, variant, status: "PASS" };
      }
      if (isAsync && asyncFailLine && (!expType || asyncFailLine.includes(expType))) {
        return { path: relPath, variant, status: "PASS" };
      }
      const detail = {
        path: relPath,
        variant,
        status: "FAIL",
        reason: proc.exitCode === 0 ? "expected_runtime_error_but_passed" : "wrong_runtime_error",
        errorKind: errObj?.kind || "None",
        errorName: errObj?.name || "None",
        errorMessage:
          proc.exitCode === 0
            ? `Expected runtime ${expType} but script succeeded`
            : `Expected runtime ${expType}, got ${observedPhase} ${errObj?.name}: ${errObj?.message || ""}`,
        observedPhase,
      };
      detail.cause = classifyFailureCause(meta, detail);
      return detail;
    }
  }

  if (proc.exitCode !== 0) {
    const detail = {
      path: relPath,
      variant,
      status: "FAIL",
      reason: observedPhase === "parse" ? "unexpected_parse_error" : "unexpected_runtime_error",
      errorKind: errObj?.kind || "Error",
      errorName: errObj?.name || "Error",
      errorMessage: (errObj?.message || "").slice(0, 300),
      observedPhase,
    };
    detail.cause = classifyFailureCause(meta, detail);
    return detail;
  }

  if (isAsync) {
    const asyncFailLine = proc.stdout
      .split(/\r?\n/)
      .find((l) => l.includes(ASYNC_FAIL_PREFIX));
    if (asyncFailLine) {
      const detail = {
        path: relPath,
        variant,
        status: "FAIL",
        reason: "async_test_failure",
        errorKind: "AsyncFailure",
        errorName: "Test262Error",
        errorMessage: asyncFailLine.slice(0, 300),
        observedPhase: "runtime",
      };
      detail.cause = classifyFailureCause(meta, detail);
      return detail;
    }
    if (!proc.stdout.includes(ASYNC_DONE_MARKER)) {
      const detail = {
        path: relPath,
        variant,
        status: "FAIL",
        reason: "async_done_missing",
        errorKind: "AsyncIncomplete",
        errorName: "AsyncIncomplete",
        errorMessage: "Async test exited 0 without calling $DONE()",
        observedPhase: "runtime",
      };
      detail.cause = classifyFailureCause(meta, detail);
      return detail;
    }
  }

  return { path: relPath, variant, status: "PASS" };
}

function makeBucket() {
  return {
    total: 0,
    pass: 0,
    fail: 0,
    crash: 0,
    skip: 0,
    timeout: 0,
    not_run: 0,
  };
}

function bumpBucket(b, status) {
  b.total++;
  if (status === "PASS") b.pass++;
  else if (status === "FAIL") b.fail++;
  else if (status === "CRASH") b.crash++;
  else if (status === "SKIP") b.skip++;
  else if (status === "TIMEOUT") b.timeout++;
  else b.not_run++;
}

async function main() {
  const opts = parseArgs(process.argv);
  const cfg = fs.existsSync(opts.config)
    ? JSON.parse(fs.readFileSync(opts.config, "utf8"))
    : {};

  const test262Dir = opts.test262Dir || process.env.TEST262_DIR;
  const cliBin = opts.cliBin || process.env.HEME_TEST262_BIN;
  if (!test262Dir || !fs.existsSync(test262Dir)) {
    console.error("Missing or invalid --test262-dir");
    process.exit(64);
  }
  if (!cliBin || !fs.existsSync(cliBin)) {
    console.error("Missing or invalid --cli-bin");
    process.exit(64);
  }

  const suites = opts.suites || cfg.suites || ["language", "built-ins"];
  const mode = opts.mode || cfg.mode || "default";
  const timeoutMs = opts.timeoutMs ?? cfg.timeout_ms ?? 1500;
  const hardKillGraceMs = opts.hardKillGraceMs ?? cfg.hard_kill_grace_ms ?? 1500;
  const heapLimitBytes = opts.heapLimitBytes ?? cfg.heap_limit_bytes ?? 134217728;
  const pinnedCommit = cfg.test262_commit || "unknown";

  const testRoot = path.join(test262Dir, "test");
  const harnessDir = path.join(test262Dir, "harness");
  const harnessCache = new Map();

  const discoveredFiles = opts.caseList
    ? loadCaseList(test262Dir, opts.caseList)
    : collectTestFiles(test262Dir, suites);

  const workItems = [];
  for (const relPath of discoveredFiles) {
    const full = path.join(testRoot, relPath);
    const src = fs.readFileSync(full, "utf8");
    const meta = parseFrontmatter(src);
    for (const item of expandVariants(relPath, meta, mode)) {
      workItems.push(item);
    }
  }

  const caseIdsSorted = workItems.map((it) => `${it.relPath}#${it.variant}`).sort();
  const caseIdSha256 = crypto
    .createHash("sha256")
    .update(caseIdsSorted.join("\n") + "\n")
    .digest("hex");

  const totalDiscovered = workItems.length;
  const runLimit = opts.maxTests > 0 ? Math.min(opts.maxTests, totalDiscovered) : totalDiscovered;

  const totals = makeBucket();
  const bySuite = {};
  const byCategory = {};
  const byCause = {
    syntax_parser: 0,
    builtins_runtime: 0,
    transpiler_shim: 0,
    upstream_blood_constraint: 0,
    harness_host_unsupported: 0,
  };
  const samplesByCause = {
    syntax_parser: [],
    builtins_runtime: [],
    transpiler_shim: [],
    upstream_blood_constraint: [],
    harness_host_unsupported: [],
  };
  const nonPassCases = {};

  let jsonlStream = null;
  if (opts.jsonl) {
    fs.mkdirSync(path.dirname(path.resolve(opts.jsonl)), { recursive: true });
    jsonlStream = fs.createWriteStream(opts.jsonl, { encoding: "utf8" });
  }

  const startMs = Date.now();
  const results = new Array(totalDiscovered);
  const liveTotals = makeBucket();
  let nextIdx = 0;
  let completed = 0;

  function recordResult(item, res) {
    const suite = item.relPath.split("/")[0] || "unknown";
    const cat = categoryKey(item.relPath);
    if (!bySuite[suite]) bySuite[suite] = makeBucket();
    if (!byCategory[cat]) byCategory[cat] = makeBucket();

    bumpBucket(totals, res.status);
    bumpBucket(bySuite[suite], res.status);
    bumpBucket(byCategory[cat], res.status);

    if (res.status !== "PASS") {
      const caseId = `${res.path}#${res.variant}`;
      nonPassCases[caseId] = {
        status: res.status,
        reason: res.reason || res.skipReason || "",
        cause: res.cause || "",
      };
    }

    if (res.status !== "PASS" && res.status !== "NOT_RUN") {
      const cause = res.cause || "builtins_runtime";
      byCause[cause] = (byCause[cause] || 0) + 1;
      if (samplesByCause[cause] && samplesByCause[cause].length < 15) {
        samplesByCause[cause].push({
          path: res.path,
          variant: res.variant,
          status: res.status,
          reason: res.reason || res.skipReason || "",
          errorName: res.errorName || "",
          errorMessage: (res.errorMessage || "").slice(0, 180),
          features: item.meta.features,
        });
      }
    }

    if (jsonlStream) {
      jsonlStream.write(JSON.stringify(res) + "\n");
    }
  }

  async function executeItem(item) {
    if (item.skip) {
      return {
        path: item.relPath,
        variant: item.variant,
        status: "SKIP",
        skipReason: item.skipReason,
        cause: "harness_host_unsupported",
      };
    }
    const src = fs.readFileSync(path.join(testRoot, item.relPath), "utf8");
    const built = buildSource(src, item.variant, item.meta, harnessCache, harnessDir);
    if (!built.ok) {
      return {
        path: item.relPath,
        variant: item.variant,
        status: "SKIP",
        reason: "missing_harness_include",
        errorMessage: `Missing harness include: ${built.missingInclude}`,
        cause: "harness_host_unsupported",
      };
    }
    const proc = await runHemeProcess(
      cliBin,
      built.code,
      timeoutMs,
      hardKillGraceMs,
      heapLimitBytes,
    );
    return evaluateRun(item, proc);
  }

  async function worker() {
    while (true) {
      const idx = nextIdx++;
      if (idx >= runLimit) break;
      const item = workItems[idx];
      const res = await executeItem(item);
      results[idx] = { item, res };
      bumpBucket(liveTotals, res.status);
      completed++;
      if (completed % 2000 === 0 || completed === runLimit) {
        const elapsedSec = ((Date.now() - startMs) / 1000).toFixed(1);
        console.log(
          `[progress] ${completed}/${runLimit} pass=${liveTotals.pass} fail=${liveTotals.fail} crash=${liveTotals.crash} skip=${liveTotals.skip} timeout=${liveTotals.timeout} elapsed=${elapsedSec}s`,
        );
      }
    }
  }

  await Promise.all(Array.from({ length: opts.workers }, () => worker()));

  for (let i = runLimit; i < totalDiscovered; i++) {
    const item = workItems[i];
    results[i] = {
      item,
      res: {
        path: item.relPath,
        variant: item.variant,
        status: "NOT_RUN",
        reason: "max_tests_limit",
      },
    };
  }

  const serialTimeoutRetry = {
    enabled: opts.retryTimeoutsSerial,
    attempted: 0,
    recovered_pass: 0,
    recovered_fail: 0,
    persistent_timeout: 0,
    cases: [],
  };

  if (opts.retryTimeoutsSerial) {
    const timeoutIndices = [];
    for (let i = 0; i < runLimit; i++) {
      if (results[i].res.status === "TIMEOUT") {
        timeoutIndices.push(i);
      }
    }
    serialTimeoutRetry.attempted = timeoutIndices.length;
    for (const idx of timeoutIndices) {
      const { item, res: origRes } = results[idx];
      const retriedRes = await executeItem(item);
      // Diagnostic only: never mutate results[idx].res so summary.totals and
      // results.jsonl remain strictly anchored to the primary parallel run.
      if (retriedRes.status === "PASS") serialTimeoutRetry.recovered_pass++;
      else if (retriedRes.status === "TIMEOUT") serialTimeoutRetry.persistent_timeout++;
      else serialTimeoutRetry.recovered_fail++;
      serialTimeoutRetry.cases.push({
        path: item.relPath,
        variant: item.variant,
        initial_reason: origRes.reason || "",
        final_status: retriedRes.status,
      });
    }
    console.log(
      `TEST262_SERIAL_TIMEOUT_RETRY attempted=${serialTimeoutRetry.attempted} recovered_pass=${serialTimeoutRetry.recovered_pass} recovered_fail=${serialTimeoutRetry.recovered_fail} persistent_timeout=${serialTimeoutRetry.persistent_timeout}`,
    );
  }

  for (let i = 0; i < totalDiscovered; i++) {
    recordResult(results[i].item, results[i].res);
  }

  if (jsonlStream) {
    await new Promise((resolve) => jsonlStream.end(resolve));
  }

  const wallSec = Number(((Date.now() - startMs) / 1000).toFixed(2));
  const executed = totals.pass + totals.fail + totals.crash + totals.timeout;
  const passRateExecuted = executed > 0 ? Number(((totals.pass / executed) * 100).toFixed(2)) : 0;
  const passRateTotal = totals.total > 0 ? Number(((totals.pass / totals.total) * 100).toFixed(2)) : 0;

  if (
    totals.pass + totals.fail + totals.crash + totals.skip + totals.timeout + totals.not_run !==
    totals.total
  ) {
    console.error("ACCOUNTING_INVARIANT_VIOLATION");
    process.exit(1);
  }

  const sortedCategories = {};
  for (const k of Object.keys(byCategory).sort()) {
    const b = byCategory[k];
    const ex = b.pass + b.fail + b.crash + b.timeout;
    sortedCategories[k] = {
      ...b,
      pass_rate_executed: ex > 0 ? Number(((b.pass / ex) * 100).toFixed(2)) : 0,
      pass_rate_total: b.total > 0 ? Number(((b.pass / b.total) * 100).toFixed(2)) : 0,
    };
  }

  const summary = {
    schema_version: 2,
    test262_commit: pinnedCommit,
    suites: opts.caseList ? ["case_list"] : suites,
    case_list: opts.caseList || null,
    case_id_sha256: caseIdSha256,
    mode,
    timeout_ms: timeoutMs,
    hard_kill_grace_ms: hardKillGraceMs,
    heap_limit_bytes: heapLimitBytes,
    workers: opts.workers,
    wall_sec: wallSec,
    serial_timeout_retry: serialTimeoutRetry,
    totals: {
      ...totals,
      executed,
      pass_rate_executed: passRateExecuted,
      pass_rate_total: passRateTotal,
    },
    by_suite: bySuite,
    by_cause: byCause,
    by_category: sortedCategories,
    samples_by_cause: samplesByCause,
  };

  fs.mkdirSync(path.dirname(path.resolve(opts.out)), { recursive: true });
  fs.writeFileSync(opts.out, JSON.stringify(summary, null, 2) + "\n", "utf8");

  if (opts.nonPassOut) {
    const sortedNonPass = {};
    for (const k of Object.keys(nonPassCases).sort()) {
      sortedNonPass[k] = nonPassCases[k];
    }
    const nonPassDoc = {
      schema_version: 1,
      test262_commit: pinnedCommit,
      case_id_sha256: caseIdSha256,
      total_cases: totals.total,
      non_pass_count: Object.keys(sortedNonPass).length,
      cases: sortedNonPass,
    };
    fs.mkdirSync(path.dirname(path.resolve(opts.nonPassOut)), { recursive: true });
    fs.writeFileSync(opts.nonPassOut, JSON.stringify(nonPassDoc, null, 2) + "\n", "utf8");
  }

  console.log(
    `TEST262_SUMMARY commit=${pinnedCommit} case_id_sha256=${caseIdSha256.slice(0, 12)} total=${totals.total} executed=${executed} pass=${totals.pass} fail=${totals.fail} crash=${totals.crash} skip=${totals.skip} timeout=${totals.timeout} not_run=${totals.not_run} pass_rate_exec=${passRateExecuted}% pass_rate_total=${passRateTotal}% wall_sec=${wallSec}`,
  );
  console.log(`TEST262_CAUSES ${JSON.stringify(byCause)}`);
}

export { parseFrontmatter, buildSource, parseJsonError, classifyFailureCause, evaluateRun };

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((err) => {
    console.error(err);
    process.exit(1);
  });
}
