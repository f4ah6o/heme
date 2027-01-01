#!/usr/bin/env node

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const SCRIPT_PATH = fileURLToPath(import.meta.url);
const DEFAULT_ROOT = path.resolve(path.dirname(SCRIPT_PATH), "..");
const VERSION_RE = /^(\d+)\.(\d+)\.(\d+)$/;
const BUMP_KINDS = new Set(["patch", "minor", "major"]);

function readText(rootDir, relPath) {
  return fs.readFileSync(path.join(rootDir, relPath), "utf8");
}

function writeText(rootDir, relPath, content) {
  fs.writeFileSync(path.join(rootDir, relPath), content);
}

export function bumpSemver(version, kind) {
  const match = VERSION_RE.exec(version);
  if (!match) throw new Error(`Invalid semver: ${version}`);
  if (!BUMP_KINDS.has(kind)) throw new Error(`Invalid bump kind: ${kind}`);
  const parts = match.slice(1).map(Number);
  const index = { major: 0, minor: 1, patch: 2 }[kind];
  parts[index] += 1;
  for (let i = index + 1; i < parts.length; i += 1) parts[i] = 0;
  return parts.join(".");
}

function rootVersionPattern() {
  return /^version = "(\d+\.\d+\.\d+)"$/gm;
}

function consumerPinPattern() {
  return /("f4ah6o\/heme@)(\d+\.\d+\.\d+)(")/g;
}

function readmePinPattern() {
  return /(f4ah6o\/heme@)(\d+\.\d+\.\d+)/g;
}

export function currentVersion(rootDir = DEFAULT_ROOT) {
  const source = readText(rootDir, "moon.mod");
  const matches = [...source.matchAll(rootVersionPattern())];
  if (matches.length !== 1) {
    throw new Error(`Expected exactly one version line in moon.mod, found ${matches.length}`);
  }
  return matches[0][1];
}

function pinChecks() {
  return [
    ["examples/consumer_check/moon.mod", consumerPinPattern(), "f4ah6o/heme dependency pin", 1],
    ["tools/test262_cli/moon.mod", consumerPinPattern(), "f4ah6o/heme dependency pin", 1],
    ["README.md", readmePinPattern(), "README f4ah6o/heme install pin", null],
  ];
}

export function verify(rootDir = DEFAULT_ROOT) {
  const version = currentVersion(rootDir);
  for (const [relPath, pattern, label, expectedCount] of pinChecks()) {
    const source = readText(rootDir, relPath);
    const matches = [...source.matchAll(pattern)];
    if (matches.length === 0) {
      throw new Error(`${relPath}: missing ${label}`);
    }
    if (expectedCount !== null && matches.length !== expectedCount) {
      throw new Error(`${relPath}: expected ${expectedCount} ${label} occurrence(s), found ${matches.length}`);
    }
    for (const match of matches) {
      if (match[2] !== version) {
        throw new Error(`${relPath}: ${label} is ${match[2]}, expected ${version}`);
      }
    }
  }
  return version;
}

export function bump(rootDir, kind) {
  const oldVersion = verify(rootDir);
  const newVersion = bumpSemver(oldVersion, kind);
  const updates = [];

  const moonMod = readText(rootDir, "moon.mod");
  const moonModMatches = [...moonMod.matchAll(rootVersionPattern())];
  if (moonModMatches.length !== 1) {
    throw new Error("moon.mod: expected exactly one version line");
  }
  updates.push(["moon.mod", moonMod.replace(rootVersionPattern(), `version = "${newVersion}"`)]);

  for (const [relPath, pattern, label, expectedCount] of pinChecks()) {
    const source = readText(rootDir, relPath);
    const matches = [...source.matchAll(pattern)];
    if (matches.length === 0) {
      throw new Error(`${relPath}: missing ${label}`);
    }
    if (expectedCount !== null && matches.length !== expectedCount) {
      throw new Error(`${relPath}: expected ${expectedCount} ${label} occurrence(s), found ${matches.length}`);
    }
    const replacement = relPath === "README.md"
      ? (_, prefix) => `${prefix}${newVersion}`
      : (_, prefix, _old, suffix) => `${prefix}${newVersion}${suffix}`;
    updates.push([relPath, source.replace(pattern, replacement)]);
  }

  for (const [relPath, content] of updates) writeText(rootDir, relPath, content);
  verify(rootDir);
  return newVersion;
}

function main(argv) {
  const [command, kind] = argv;
  if (command === "current") {
    console.log(currentVersion());
    return;
  }
  if (command === "verify") {
    console.log(verify());
    return;
  }
  if (command === "bump") {
    if (!kind) throw new Error("Usage: release_version.mjs bump <patch|minor|major>");
    console.log(bump(DEFAULT_ROOT, kind));
    return;
  }
  throw new Error("Usage: release_version.mjs <current|verify|bump> [patch|minor|major]");
}

if (process.argv[1] && path.resolve(process.argv[1]) === SCRIPT_PATH) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exit(1);
  }
}
