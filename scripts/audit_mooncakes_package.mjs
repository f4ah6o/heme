#!/usr/bin/env node
/**
 * Audit the file list produced by `moon package --list`.
 *
 * Usage:
 *   moon package --list > /tmp/package-list.txt 2>&1
 *   node scripts/audit_mooncakes_package.mjs /tmp/package-list.txt
 *
 * The list can also be piped on stdin:
 *   moon package --list 2>&1 | node scripts/audit_mooncakes_package.mjs
 *
 * The script extracts the file list between `Check passed` and `Package to`,
 * ignoring MoonBit warnings and other diagnostic output. It fails when a
 * development-only entry is packaged or a required published entry is absent.
 */

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPT_PATH = fileURLToPath(import.meta.url);
const ANSI_RE = /\u001b\[[0-?]*[ -/]*[@-~]/g;

const FORBIDDEN = [
  { label: "runtime/", pattern: /^runtime(?:\/|$)/ },
  { label: ".github/", pattern: /^\.github(?:\/|$)/ },
  { label: "examples/", pattern: /^examples(?:\/|$)/ },
  { label: "scripts/", pattern: /^scripts(?:\/|$)/ },
  { label: "tools/", pattern: /^tools(?:\/|$)/ },
  { label: "test262/", pattern: /^test262(?:\/|$)/ },
  { label: "moon.work", pattern: /^moon\.work$/ },
  { label: "_build/", pattern: /^_build(?:\/|$)/ },
  { label: "target/", pattern: /^target(?:\/|$)/ },
];

const REQUIRED_FILES = [
  "moon.mod",
  "README.md",
  "LICENSE",
  "THIRD-PARTY.md",
  "UNICODE-LICENSE.txt",
  "upstream.lock",
];

const REQUIRED_TREES = ["engine/", "generated/"];

export function parsePackageList(output) {
  const lines = output.replace(ANSI_RE, "").replace(/\r\n?/g, "\n").split("\n");
  const checkIndex = lines.findIndex((line) => line.trim() === "Check passed");
  let candidates;

  if (checkIndex !== -1) {
    const packageIndex = lines.findIndex((line, index) => index > checkIndex && line.trim().startsWith("Package to "));
    if (packageIndex === -1) {
      throw new Error("Could not find the end of the package file list (missing `Package to` line)");
    }
    candidates = lines.slice(checkIndex + 1, packageIndex);
  } else {
    const packageIndex = lines.findIndex((line) => line.trim().startsWith("Package to "));
    const raw = packageIndex === -1 ? lines : lines.slice(0, packageIndex);
    candidates = raw.filter((line) => {
      const trimmed = line.trim();
      return trimmed.length > 0
        && /^[A-Za-z0-9._+\-/]+$/.test(trimmed)
        && !trimmed.startsWith("Warning")
        && !trimmed.startsWith("Error")
        && !trimmed.startsWith("Finished.")
        && !trimmed.startsWith("Check ");
    });
  }

  const files = candidates.map((line) => line.trim()).filter((line) => line.length > 0);
  if (files.length === 0) {
    throw new Error("Could not find any package files in `moon package --list` output");
  }
  return files;
}

export function auditPackageList(output) {
  const files = parsePackageList(output);
  const fileSet = new Set(files);
  const errors = [];

  for (const file of REQUIRED_FILES) {
    if (!fileSet.has(file)) errors.push(`Missing required file: ${file}`);
  }
  for (const tree of REQUIRED_TREES) {
    if (!files.some((file) => file.startsWith(tree))) {
      errors.push(`Missing required directory contents: ${tree}`);
    }
  }
  for (const file of files) {
    for (const { label, pattern } of FORBIDDEN) {
      if (pattern.test(file)) errors.push(`Forbidden package entry: ${file} (${label})`);
    }
  }

  return { files, errors };
}

function readInput(argv) {
  const args = argv.filter((arg) => arg !== "-");
  if (args.length > 1) {
    throw new Error("Usage: audit_mooncakes_package.mjs [package-list-file]");
  }
  if (args.length === 1) return fs.readFileSync(args[0], "utf8");
  return fs.readFileSync(0, "utf8");
}

function main(argv) {
  try {
    const { files, errors } = auditPackageList(readInput(argv));
    if (errors.length > 0) {
      for (const error of errors) console.error(error);
      console.error(`MOONCAKES_PACKAGE_AUDIT_FAILED errors=${errors.length}`);
      process.exitCode = 1;
      return;
    }
    console.log(`MOONCAKES_PACKAGE_AUDIT_OK files=${files.length}`);
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === SCRIPT_PATH) {
  main(process.argv.slice(2));
}
