import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

import { bump, bumpSemver, currentVersion, verify } from "./release_version.mjs";
import { auditPackageList, parsePackageList } from "./audit_mooncakes_package.mjs";

function makeFixture() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "heme-release-"));
  fs.mkdirSync(path.join(root, "examples/consumer_check"), { recursive: true });
  fs.mkdirSync(path.join(root, "tools/test262_cli"), { recursive: true });
  fs.writeFileSync(path.join(root, "moon.mod"), [
    "name = \"f4ah6o/heme\"",
    "",
    "version = \"0.1.0\"",
    "",
    "import {",
    "  \"f4ah6o/bmoon@0.1.0\",",
    "}",
    "",
  ].join("\n"));
  fs.writeFileSync(path.join(root, "examples/consumer_check/moon.mod"), [
    "name = \"f4ah6o/heme_consumer_check\"",
    "",
    "version = \"0.1.0\"",
    "",
    "import {",
    "  \"f4ah6o/heme@0.1.0\",",
    "}",
    "",
  ].join("\n"));
  fs.writeFileSync(path.join(root, "tools/test262_cli/moon.mod"), [
    "name = \"f4ah6o/heme_test262_cli\"",
    "",
    "version = \"0.1.0\"",
    "",
    "import {",
    "  \"f4ah6o/heme@0.1.0\",",
    "}",
    "",
  ].join("\n"));
  fs.writeFileSync(path.join(root, "README.md"), [
    "# heme",
    "",
    "```",
    "import {",
    "  \"f4ah6o/heme@0.1.0\",",
    "  \"f4ah6o/bmoon@0.1.0\",",
    "}",
    "```",
    "",
    "The runtime is provided by `f4ah6o/bmoon@0.1.0`.",
    "",
  ].join("\n"));
  fs.writeFileSync(path.join(root, "upstream.lock"), JSON.stringify({
    upstream: { bmoon: { version: "0.1.0", commit: "181f3544458f91a7aca3435c525d8097c07069a8" } },
  }, null, 2) + "\n");
  return root;
}

test("bumpSemver handles patch, minor, and major", () => {
  assert.equal(bumpSemver("0.1.0", "patch"), "0.1.1");
  assert.equal(bumpSemver("0.1.9", "minor"), "0.2.0");
  assert.equal(bumpSemver("1.2.3", "major"), "2.0.0");
  assert.throws(() => bumpSemver("0.1.0", "none"));
  assert.throws(() => bumpSemver("v0.1.0", "patch"));
});

test("bump synchronizes heme version, consumer/test262 pins, and README heme pin only", () => {
  const root = makeFixture();
  try {
    const lockBefore = fs.readFileSync(path.join(root, "upstream.lock"), "utf8");
    assert.equal(currentVersion(root), "0.1.0");
    assert.equal(verify(root), "0.1.0");
    assert.equal(bump(root, "patch"), "0.1.1");
    assert.equal(verify(root), "0.1.1");

    const rootMod = fs.readFileSync(path.join(root, "moon.mod"), "utf8");
    assert.match(rootMod, /version = "0\.1\.1"/);
    assert.match(rootMod, /f4ah6o\/bmoon@0\.1\.0/);

    const consumer = fs.readFileSync(path.join(root, "examples/consumer_check/moon.mod"), "utf8");
    assert.match(consumer, /version = "0\.1\.0"/);
    assert.match(consumer, /f4ah6o\/heme@0\.1\.1/);
    assert.doesNotMatch(consumer, /f4ah6o\/heme@0\.1\.0/);

    const test262Cli = fs.readFileSync(path.join(root, "tools/test262_cli/moon.mod"), "utf8");
    assert.match(test262Cli, /version = "0\.1\.0"/);
    assert.match(test262Cli, /f4ah6o\/heme@0\.1\.1/);
    assert.doesNotMatch(test262Cli, /f4ah6o\/heme@0\.1\.0/);

    const readme = fs.readFileSync(path.join(root, "README.md"), "utf8");
    assert.match(readme, /f4ah6o\/heme@0\.1\.1/);
    assert.doesNotMatch(readme, /f4ah6o\/heme@0\.1\.0/);
    assert.match(readme, /f4ah6o\/bmoon@0\.1\.0/);
    assert.equal(fs.readFileSync(path.join(root, "upstream.lock"), "utf8"), lockBefore);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("bump supports minor and major without changing bmoon pins", () => {
  const root = makeFixture();
  try {
    assert.equal(bump(root, "minor"), "0.2.0");
    assert.equal(verify(root), "0.2.0");
    const readme = fs.readFileSync(path.join(root, "README.md"), "utf8");
    assert.match(readme, /f4ah6o\/bmoon@0\.1\.0/);
    assert.equal(bump(root, "major"), "1.0.0");
    assert.equal(verify(root), "1.0.0");
    const rootMod = fs.readFileSync(path.join(root, "moon.mod"), "utf8");
    assert.match(rootMod, /f4ah6o\/bmoon@0\.1\.0/);
    const test262Cli = fs.readFileSync(path.join(root, "tools/test262_cli/moon.mod"), "utf8");
    assert.match(test262Cli, /f4ah6o\/heme@1\.0\.0/);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("verify and bump reject a mismatched consumer pin without rewriting files", () => {
  const root = makeFixture();
  try {
    const consumerPath = path.join(root, "examples/consumer_check/moon.mod");
    fs.writeFileSync(consumerPath, fs.readFileSync(consumerPath, "utf8").replace("@0.1.0", "@9.9.9"));
    const rootBefore = fs.readFileSync(path.join(root, "moon.mod"), "utf8");
    const readmeBefore = fs.readFileSync(path.join(root, "README.md"), "utf8");
    assert.throws(() => verify(root), /expected 0\.1\.0/);
    assert.throws(() => bump(root, "patch"), /expected 0\.1\.0/);
    assert.equal(fs.readFileSync(path.join(root, "moon.mod"), "utf8"), rootBefore);
    assert.equal(fs.readFileSync(path.join(root, "README.md"), "utf8"), readmeBefore);
    assert.equal(currentVersion(root), "0.1.0");
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("verify and bump reject a mismatched README pin without rewriting files", () => {
  const root = makeFixture();
  try {
    const readmePath = path.join(root, "README.md");
    fs.writeFileSync(readmePath, fs.readFileSync(readmePath, "utf8").replace("f4ah6o/heme@0.1.0", "f4ah6o/heme@9.9.9"));
    const rootBefore = fs.readFileSync(path.join(root, "moon.mod"), "utf8");
    const consumerBefore = fs.readFileSync(path.join(root, "examples/consumer_check/moon.mod"), "utf8");
    assert.throws(() => verify(root), /expected 0\.1\.0/);
    assert.throws(() => bump(root, "minor"), /expected 0\.1\.0/);
    assert.equal(fs.readFileSync(path.join(root, "moon.mod"), "utf8"), rootBefore);
    assert.equal(fs.readFileSync(path.join(root, "examples/consumer_check/moon.mod"), "utf8"), consumerBefore);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("verify and bump reject a mismatched Test262 CLI pin without rewriting files", () => {
  const root = makeFixture();
  try {
    const cliModPath = path.join(root, "tools/test262_cli/moon.mod");
    fs.writeFileSync(cliModPath, fs.readFileSync(cliModPath, "utf8").replace("f4ah6o/heme@0.1.0", "f4ah6o/heme@9.9.9"));
    const rootBefore = fs.readFileSync(path.join(root, "moon.mod"), "utf8");
    const consumerBefore = fs.readFileSync(path.join(root, "examples/consumer_check/moon.mod"), "utf8");
    assert.throws(() => verify(root), /expected 0\.1\.0/);
    assert.throws(() => bump(root, "patch"), /expected 0\.1\.0/);
    assert.equal(fs.readFileSync(path.join(root, "moon.mod"), "utf8"), rootBefore);
    assert.equal(fs.readFileSync(path.join(root, "examples/consumer_check/moon.mod"), "utf8"), consumerBefore);
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
});

const PACKAGE_LIST = [
  "Warning: [0001]",
  "   ╭─[ /tmp/build/runtime/std_num.mbt:1:1 ]",
  "Check passed",
  "moon.mod",
  "README.md",
  "LICENSE",
  "THIRD-PARTY.md",
  "UNICODE-LICENSE.txt",
  "engine/moon.pkg",
  "generated/js/moon.pkg",
  "upstream.lock",
  "Package to /tmp/out/f4ah6o-heme-0.1.0.zip",
  "",
].join("\n");

test("audit accepts a clean package list and ignores warnings before Check passed", () => {
  const files = parsePackageList(PACKAGE_LIST);
  assert.deepEqual(files, ["moon.mod", "README.md", "LICENSE", "THIRD-PARTY.md", "UNICODE-LICENSE.txt", "engine/moon.pkg", "generated/js/moon.pkg", "upstream.lock"]);
  assert.deepEqual(auditPackageList(PACKAGE_LIST).errors, []);
});

test("audit rejects forbidden development entries and missing required entries", () => {
  const forbidden = ["runtime/std_num.mbt", ".github/workflows/ci.yml", "examples/consumer_check/moon.mod", "scripts/release_version.mjs", "tools/test262_cli/moon.mod", "test262/config.json", "moon.work", "_build/x", "target/x"];
  const output = ["Check passed", ...forbidden, "moon.mod", "Package to /tmp/out.zip", ""].join("\n");
  const { errors } = auditPackageList(output);
  for (const entry of forbidden) {
    assert.ok(errors.some((error) => error.includes(entry)), `expected forbidden entry error for ${entry}`);
  }
  assert.ok(errors.some((error) => error.includes("Missing required file: README.md")));
  assert.ok(errors.some((error) => error.includes("Missing required file: LICENSE")));
  assert.ok(errors.some((error) => error.includes("Missing required directory contents: engine/")));
  assert.ok(errors.some((error) => error.includes("Missing required directory contents: generated/")));
});

test("audit supports a raw file list without markers", () => {
  const raw = ["moon.mod", "README.md", "LICENSE", "THIRD-PARTY.md", "UNICODE-LICENSE.txt", "engine/moon.pkg", "generated/js/moon.pkg", "upstream.lock", ""].join("\n");
  assert.deepEqual(auditPackageList(raw).errors, []);
});
