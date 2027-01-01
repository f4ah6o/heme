#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import { spawn } from "node:child_process";
import { pathToFileURL } from "node:url";
import { parseFrontmatter, buildSource, evaluateRun } from "./run_test262.mjs";

function parseArgs(argv) {
  const opts = {
    config: "test262/config.json",
    test262Dir: "",
    cliBin: "",
    summary: "",
    jsonl: "",
    timeoutMs: null,
    out: "/tmp/test262-out/timeout_reverify.json",
  };
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    if (k === "--config") opts.config = argv[++i];
    else if (k === "--test262-dir") opts.test262Dir = argv[++i];
    else if (k === "--cli-bin") opts.cliBin = argv[++i];
    else if (k === "--summary") opts.summary = argv[++i];
    else if (k === "--jsonl") opts.jsonl = argv[++i];
    else if (k === "--timeout-ms") opts.timeoutMs = Number(argv[++i]);
    else if (k === "--out") opts.out = argv[++i];
    else {
      console.error(`Unknown argument: ${k}`);
      process.exit(64);
    }
  }
  return opts;
}

export function classifyReverifyResult(item, proc) {
  const evaluated = evaluateRun(item, proc);
  if (evaluated.status === "TIMEOUT") {
    return {
      isolatedStatus: "TIMEOUT",
      classification: "persistent_timeout",
      reason: evaluated.reason || "",
    };
  }
  if (evaluated.status === "PASS") {
    return {
      isolatedStatus: "PASS",
      classification: "env_contention_recovered",
      reason: "",
    };
  }
  return {
    isolatedStatus: evaluated.status,
    classification: "isolated_non_pass",
    reason: evaluated.reason || "",
  };
}

function runSingle(cliBin, sourceCode, timeoutMs, hardKillGraceMs, heapLimitBytes) {
  return new Promise((resolve) => {
    const t0 = performance.now();
    const child = spawn(
      cliBin,
      [
        "--test262",
        "--json-result",
        "--timeout-ms",
        String(timeoutMs),
        "--heap-limit",
        String(heapLimitBytes),
        "-",
      ],
      { stdio: ["pipe", "pipe", "pipe"] },
    );
    let hardKilled = false;
    const outChunks = [];
    const errChunks = [];
    const timer = setTimeout(() => {
      hardKilled = true;
      child.kill("SIGKILL");
    }, timeoutMs + hardKillGraceMs);
    child.stdout.on("data", (c) => outChunks.push(c));
    child.stderr.on("data", (c) => errChunks.push(c));
    child.stdin.on("error", () => {});
    child.on("close", (code, signal) => {
      clearTimeout(timer);
      resolve({
        elapsed_ms: Number((performance.now() - t0).toFixed(2)),
        exitCode: code,
        signal,
        hardKilled,
        stdout: Buffer.concat(outChunks).toString("utf8"),
        stderr: Buffer.concat(errChunks).toString("utf8"),
      });
    });
    child.stdin.end(sourceCode);
  });
}

async function main() {
  const opts = parseArgs(process.argv);
  if (!opts.test262Dir || !opts.cliBin || !opts.jsonl) {
    console.error("Usage: --test262-dir DIR --cli-bin BIN --jsonl PATH [--summary PATH] [--out PATH]");
    process.exit(64);
  }
  const cfg = fs.existsSync(opts.config)
    ? JSON.parse(fs.readFileSync(opts.config, "utf8"))
    : {};
  const timeoutMs = opts.timeoutMs ?? cfg.timeout_ms ?? 1500;
  const hardKillGraceMs = cfg.hard_kill_grace_ms ?? 1500;
  const heapLimitBytes = cfg.heap_limit_bytes ?? 134217728;

  const lines = fs.readFileSync(opts.jsonl, "utf8").split(/\r?\n/).filter(Boolean);
  const timeouts = [];
  for (const line of lines) {
    const rec = JSON.parse(line);
    if (rec.status === "TIMEOUT") timeouts.push(rec);
  }

  const testRoot = path.join(opts.test262Dir, "test");
  const harnessDir = path.join(opts.test262Dir, "harness");
  const harnessCache = new Map();
  const reverify = [];
  let recovered = 0;
  let persistent = 0;
  let failed = 0;

  for (const item of timeouts) {
    const full = path.join(testRoot, item.path);
    const src = fs.readFileSync(full, "utf8");
    const meta = parseFrontmatter(src);
    const built = buildSource(src, item.variant, meta, harnessCache, harnessDir);
    if (!built.ok) {
      failed++;
      reverify.push({
        path: item.path,
        variant: item.variant,
        original_status: "TIMEOUT",
        original_reason: item.reason || "",
        isolated_status: "SKIP",
        isolated_reason: "missing_harness_include",
        isolated_elapsed_ms: 0,
        isolated_exit_code: null,
        classification: "isolated_non_pass",
      });
      continue;
    }
    const r = await runSingle(opts.cliBin, built.code, timeoutMs, hardKillGraceMs, heapLimitBytes);
    const evalItem = { relPath: item.path, variant: item.variant, meta };
    const { isolatedStatus, classification, reason } = classifyReverifyResult(evalItem, r);
    if (classification === "persistent_timeout") persistent++;
    else if (classification === "env_contention_recovered") recovered++;
    else failed++;

    reverify.push({
      path: item.path,
      variant: item.variant,
      original_status: "TIMEOUT",
      original_reason: item.reason || "",
      isolated_status: isolatedStatus,
      isolated_reason: reason,
      isolated_elapsed_ms: r.elapsed_ms,
      isolated_exit_code: r.exitCode,
      classification,
    });
  }

  const report = {
    schema_version: 1,
    note: "Diagnostic-only isolated single-worker re-verification of parallel TIMEOUT cases. Does not alter summary.json or ratchet thresholds.",
    timeout_ms: timeoutMs,
    hard_kill_grace_ms: hardKillGraceMs,
    heap_limit_bytes: heapLimitBytes,
    workers: 1,
    original_summary_path: opts.summary || null,
    original_timeout_count: timeouts.length,
    isolated_recovered_pass: recovered,
    isolated_persistent_timeout: persistent,
    isolated_failed: failed,
    cases: reverify,
  };

  fs.mkdirSync(path.dirname(path.resolve(opts.out)), { recursive: true });
  fs.writeFileSync(opts.out, JSON.stringify(report, null, 2) + "\n", "utf8");
  console.log(
    `TEST262_TIMEOUT_REVERIFY original=${timeouts.length} recovered_pass=${recovered} persistent_timeout=${persistent} isolated_fail=${failed} out=${opts.out}`,
  );
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main().catch((err) => {
    console.error(err);
    process.exit(1);
  });
}
