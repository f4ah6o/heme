#!/usr/bin/env node
import fs from "node:fs";
import path from "node:path";
import { spawn } from "node:child_process";

const RUNTIME_MARKER = "__HEME_T262_RUNTIME__";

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

function stripQuotes(v) {
  const t = v.trim();
  if ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'"))) {
    return t.slice(1, -1);
  }
  return t;
}

function parseFrontmatterIncludes(source) {
  const start = source.indexOf("/*---");
  const end = start >= 0 ? source.indexOf("---*/", start + 5) : -1;
  const meta = { flags: [], includes: [] };
  if (start < 0 || end < 0) return meta;
  const lines = source.slice(start + 5, end).split(/\r?\n/);
  let listKey = null;
  for (const raw of lines) {
    const trimmed = raw.trim();
    if (!trimmed || trimmed.startsWith("#")) continue;
    const indent = raw.length - raw.trimStart().length;
    if (indent === 0) {
      listKey = null;
      const idx = trimmed.indexOf(":");
      if (idx < 0) continue;
      const key = trimmed.slice(0, idx).trim();
      const val = trimmed.slice(idx + 1).trim();
      if (key === "flags" || key === "includes") {
        if (val.startsWith("[") && val.endsWith("]")) {
          const inner = val.slice(1, -1).trim();
          meta[key] = inner ? inner.split(",").map(stripQuotes).filter(Boolean) : [];
        } else if (!val) {
          listKey = key;
        }
      }
    } else if (listKey && trimmed.startsWith("-")) {
      const item = stripQuotes(trimmed.slice(1));
      if (item) meta[listKey].push(item);
    }
  }
  return meta;
}

function buildSource(testSource, variant, meta, harnessDir) {
  if (variant === "raw") return testSource;
  const chunks = [];
  if (variant === "strict") chunks.push('"use strict";');
  const includes = ["assert.js", "sta.js"];
  if (meta.flags.includes("async")) includes.push("doneprintHandle.js");
  for (const inc of meta.includes) {
    if (!includes.includes(inc)) includes.push(inc);
  }
  for (const inc of includes) {
    chunks.push(fs.readFileSync(path.join(harnessDir, inc), "utf8"));
  }
  chunks.push(`console.log("${RUNTIME_MARKER}");`);
  chunks.push(testSource);
  return chunks.join("\n");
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
        exit_code: code,
        signal,
        hard_killed: hardKilled,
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
  const reverify = [];
  let recovered = 0;
  let persistent = 0;
  let failed = 0;

  for (const item of timeouts) {
    const full = path.join(testRoot, item.path);
    const src = fs.readFileSync(full, "utf8");
    const meta = parseFrontmatterIncludes(src);
    const built = buildSource(src, item.variant, meta, harnessDir);
    const r = await runSingle(opts.cliBin, built, timeoutMs, hardKillGraceMs, heapLimitBytes);

    let isolatedStatus;
    let classification;
    if (r.hard_killed || r.exit_code === 3) {
      isolatedStatus = "TIMEOUT";
      classification = "persistent_timeout";
      persistent++;
    } else if (r.exit_code === 0) {
      isolatedStatus = "PASS";
      classification = "env_contention_recovered";
      recovered++;
    } else {
      isolatedStatus = "FAIL";
      classification = "isolated_non_pass";
      failed++;
    }

    reverify.push({
      path: item.path,
      variant: item.variant,
      original_status: "TIMEOUT",
      original_reason: item.reason || "",
      isolated_status: isolatedStatus,
      isolated_elapsed_ms: r.elapsed_ms,
      isolated_exit_code: r.exit_code,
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

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
