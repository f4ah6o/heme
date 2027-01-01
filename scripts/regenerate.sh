#!/usr/bin/env bash
set -euo pipefail

# Deterministic regeneration & verification script for f4ah6o/heme.
# Usage:
#   scripts/regenerate.sh --write        # Regenerate generated/ and update upstream.lock generated digests/toolchain
#   scripts/regenerate.sh --verify-only  # Regenerate into two empty dirs, verify determinism, prod audit, imports, and committed tree match

MODE="${1:-}"
if [ "$MODE" != "--write" ] && [ "$MODE" != "--verify-only" ]; then
  echo "Usage: $0 [--write | --verify-only]" >&2
  exit 2
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOCK_FILE="${REPO_ROOT}/upstream.lock"
if [ ! -f "$LOCK_FILE" ]; then
  echo "ERROR: missing ${LOCK_FILE}" >&2
  exit 1
fi

readarray -t LOCK_FIELDS < <(node - "$LOCK_FILE" << 'NODE_EOF'
const fs = require('fs');
const d = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const repoRe = /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/;
const shaRe = /^[0-9a-f]{40}$/;
const semverRe = /^\d+\.\d+\.\d+$/;
for (const [name, entry] of [['blood_browser', d.upstream.blood_browser], ['bmoon', d.upstream.bmoon]]) {
  if (!repoRe.test(entry.repo) || !shaRe.test(entry.commit)) {
    console.error(`Invalid ${name} repo/commit in upstream.lock`);
    process.exit(1);
  }
}
if (!semverRe.test(d.upstream.bmoon.version || '')) {
  console.error('Invalid bmoon version in upstream.lock');
  process.exit(1);
}
if (d.options.runtime_pkg !== 'f4ah6o/bmoon/runtime') {
  console.error(`options.runtime_pkg must be f4ah6o/bmoon/runtime, got ${d.options.runtime_pkg}`);
  process.exit(1);
}
if (!d.digests || !d.digests.generated || Object.prototype.hasOwnProperty.call(d.digests, 'runtime')) {
  console.error('upstream.lock digests must contain generated and must not contain runtime');
  process.exit(1);
}
console.log(d.upstream.blood_browser.repo);
console.log(d.upstream.blood_browser.commit);
console.log(d.upstream.bmoon.repo);
console.log(d.upstream.bmoon.commit);
console.log(d.upstream.bmoon.version);
console.log(d.options.pkg_prefix);
console.log(d.options.runtime_pkg);
console.log(d.options.emit_modules);
NODE_EOF
)
BLOOD_REPO="${LOCK_FIELDS[0]}"
BLOOD_COMMIT="${LOCK_FIELDS[1]}"
BMOON_REPO="${LOCK_FIELDS[2]}"
BMOON_COMMIT="${LOCK_FIELDS[3]}"
BMOON_VERSION="${LOCK_FIELDS[4]}"
PKG_PREFIX="${LOCK_FIELDS[5]}"
RUNTIME_PKG="${LOCK_FIELDS[6]}"
EMIT_MODULES="${LOCK_FIELDS[7]}"
EXPECTED_MODULE_COUNT="$(awk -F',' '{print NF}' <<< "$EMIT_MODULES")"

if [ -e "${REPO_ROOT}/runtime" ]; then
  echo "ERROR: runtime/ must not exist; runtime is provided by ${RUNTIME_PKG} from mooncakes" >&2
  exit 1
fi

echo "=== Checking moon.mod bmoon dependency against upstream.lock ==="
node - "${REPO_ROOT}/moon.mod" "$BMOON_REPO" "$BMOON_VERSION" << 'NODE_EOF'
const fs = require('fs');
const [manifestPath, bmoonRepo, expected] = process.argv.slice(2);
const source = fs.readFileSync(manifestPath, 'utf8');
const escaped = bmoonRepo.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const re = new RegExp(`"${escaped}@([^"]+)"`, 'g');
const matches = [...source.matchAll(re)];
if (matches.length !== 1) {
  console.error(`moon.mod: expected exactly one ${bmoonRepo}@<version> dependency, found ${matches.length}`);
  process.exit(1);
}
if (matches[0][1] !== expected) {
  console.error(`moon.mod: ${bmoonRepo} dependency is ${matches[0][1]}, upstream.lock says ${expected}`);
  process.exit(1);
}
console.log(`MOON_MOD_BMOON_VERSION_OK ${bmoonRepo}@${expected}`);
NODE_EOF

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/heme-regen-XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

checkout_pinned() {
  local repo="$1"
  local commit="$2"
  local dest="$3"
  mkdir -p "$dest"
  git init -q "$dest"
  git -C "$dest" remote add origin "https://github.com/${repo}.git"
  git -C "$dest" fetch -q --depth 1 origin "$commit"
  git -C "$dest" checkout -q FETCH_HEAD
  local actual
  actual="$(git -C "$dest" rev-parse HEAD)"
  if [ "$actual" != "$commit" ]; then
    echo "ERROR: expected ${repo}@${commit}, got ${actual}" >&2
    exit 1
  fi
}

audit_runtime_imports() {
  local label="$1"
  shift
  local roots=("$@")
  if grep -RIn --exclude-dir='_build' --exclude-dir='target' --exclude-dir='.mooncakes' 'f4ah6o/heme/runtime' "${roots[@]}"; then
    echo "ERROR: leftover f4ah6o/heme/runtime import found in ${label}" >&2
    exit 1
  fi
  local bad
  bad="$(grep -RInoE 'f4ah6o/bmoon[^"[:space:]]*' "${roots[@]}" | grep -v 'f4ah6o/bmoon/runtime' || true)"
  if [ -n "$bad" ]; then
    echo "ERROR: bmoon package other than f4ah6o/bmoon/runtime found in ${label}:" >&2
    echo "$bad" >&2
    exit 1
  fi
  if ! grep -Rq '"f4ah6o/bmoon/runtime"' "${roots[@]}"; then
    echo "ERROR: no f4ah6o/bmoon/runtime import found in ${label}" >&2
    exit 1
  fi
  echo "RUNTIME_IMPORT_AUDIT_OK ${label}"
}

echo "=== Checking out pinned upstreams ==="
checkout_pinned "$BLOOD_REPO" "$BLOOD_COMMIT" "${WORK_DIR}/blood-browser"
checkout_pinned "$BMOON_REPO" "$BMOON_COMMIT" "${WORK_DIR}/bmoon"

echo "=== Checking checked-out bmoon version against upstream.lock ==="
node - "${WORK_DIR}/bmoon/moon.mod" "$BMOON_VERSION" << 'NODE_EOF'
const fs = require('fs');
const [manifestPath, expected] = process.argv.slice(2);
const source = fs.readFileSync(manifestPath, 'utf8');
const matches = [...source.matchAll(/^version = "(\d+\.\d+\.\d+)"$/gm)];
if (matches.length !== 1) {
  console.error(`bmoon moon.mod: expected exactly one version line, found ${matches.length}`);
  process.exit(1);
}
if (matches[0][1] !== expected) {
  console.error(`checked-out bmoon version is ${matches[0][1]}, upstream.lock says ${expected}`);
  process.exit(1);
}
console.log(`BMOON_CHECKOUT_VERSION_OK ${expected}`);
NODE_EOF

run_codegen() {
  local out_dir="$1"
  local log_file="$2"
  mkdir -p "$out_dir"
  (
    cd "${WORK_DIR}/bmoon"
    BMOON_CORPUS_DIR="${WORK_DIR}/blood-browser/pkg/engine/js" \
    BMOON_CORPUS_STRICT=1 \
    BMOON_PROD_MODE=1 \
    BMOON_PKG_PREFIX="$PKG_PREFIX" \
    BMOON_RUNTIME_PKG="$RUNTIME_PKG" \
    BMOON_OUT_DIR="$out_dir" \
    BMOON_EMIT_MODULES="$EMIT_MODULES" \
    moon run tools/corpus_check --target js
  ) | tee "$log_file"
}

echo "=== Pass 1: regenerating into empty directory A ==="
run_codegen "${WORK_DIR}/regen_a" "${WORK_DIR}/regen_a.log"

echo "=== Pass 2: regenerating into empty directory B ==="
run_codegen "${WORK_DIR}/regen_b" "${WORK_DIR}/regen_b.log"

echo "=== Verifying 2-empty-directory determinism ==="
diff -ruN "${WORK_DIR}/regen_a" "${WORK_DIR}/regen_b"

echo "=== Verifying production mode audit (zero test VFS / zero emitted tests / zero violations) ==="
AUDIT_LINE="^PROD_MODE_AUDIT enabled=1 written_modules=${EXPECTED_MODULE_COUNT} emitted_tests=0 vfs_files=0 prod_violations=0$"
grep -Eq "$AUDIT_LINE" "${WORK_DIR}/regen_a.log"
grep -Eq "$AUDIT_LINE" "${WORK_DIR}/regen_b.log"
if find "${WORK_DIR}/regen_a" -type l | grep -q .; then
  echo "ERROR: symlinks are prohibited in generated/" >&2
  exit 1
fi
if find "${WORK_DIR}/regen_a" \( -name '*.blood' -o -name '*_test.mbt' -o -name '*vfs*' \) | grep -q .; then
  echo "ERROR: prohibited test/VFS/Blood files found in generated output" >&2
  exit 1
fi
audit_runtime_imports "fresh generated output" "${WORK_DIR}/regen_a"
audit_runtime_imports "engine" "${REPO_ROOT}/engine"

if [ "$MODE" = "--write" ]; then
  echo "=== Syncing generated/ ==="
  rm -rf "${REPO_ROOT}/generated"
  mkdir -p "${REPO_ROOT}/generated"
  cp -R "${WORK_DIR}/regen_a/." "${REPO_ROOT}/generated/"
  audit_runtime_imports "committed generated/ and engine" "${REPO_ROOT}/generated" "${REPO_ROOT}/engine"

  echo "=== Updating upstream.lock generated digests and toolchain ==="
  MOON_VER="$(moon version --all | tr '\n' ';' | sed 's/;$//')"
  NODE_VER="$(node --version)"
  node - "$LOCK_FILE" "$REPO_ROOT" "$MOON_VER" "$NODE_VER" << 'NODE_EOF'
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const [lockPath, repoRoot, moonVer, nodeVer] = process.argv.slice(2);
const lock = JSON.parse(fs.readFileSync(lockPath, 'utf8'));

function hashTree(relDir) {
  const base = path.join(repoRoot, relDir);
  const out = {};
  function walk(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
      const full = path.join(dir, entry.name);
      if (entry.isSymbolicLink()) {
        throw new Error(`Symlink not permitted: ${full}`);
      } else if (entry.isDirectory()) {
        walk(full);
      } else if (entry.isFile()) {
        const rel = path.relative(repoRoot, full).split(path.sep).join('/');
        const sha = crypto.createHash('sha256').update(fs.readFileSync(full)).digest('hex');
        out[rel] = sha;
      }
    }
  }
  walk(base);
  return out;
}

lock.toolchain = {
  moon: moonVer,
  node: nodeVer,
};
lock.digests = {
  generated: hashTree('generated'),
};

fs.writeFileSync(lockPath, JSON.stringify(lock, null, 2) + '\n');
NODE_EOF
  echo "=== Regeneration complete (--write) ==="
else
  echo "=== Comparing committed generated/ against fresh empty-dir regeneration ==="
  diff -ruN "${WORK_DIR}/regen_a" "${REPO_ROOT}/generated"
  audit_runtime_imports "committed generated/" "${REPO_ROOT}/generated"
  echo "=== Verifying upstream.lock sha256 digests ==="
  node - "$LOCK_FILE" "$REPO_ROOT" << 'NODE_EOF'
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const [lockPath, repoRoot] = process.argv.slice(2);
const lock = JSON.parse(fs.readFileSync(lockPath, 'utf8'));

function verifySection(name, expectedMap) {
  const base = path.join(repoRoot, name);
  const actualMap = {};
  function walk(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
      const full = path.join(dir, entry.name);
      if (entry.isSymbolicLink()) {
        throw new Error(`Symlink not permitted: ${full}`);
      } else if (entry.isDirectory()) walk(full);
      else if (entry.isFile()) {
        const rel = path.relative(repoRoot, full).split(path.sep).join('/');
        actualMap[rel] = crypto.createHash('sha256').update(fs.readFileSync(full)).digest('hex');
      }
    }
  }
  walk(base);
  const expectedKeys = Object.keys(expectedMap || {}).sort();
  const actualKeys = Object.keys(actualMap).sort();
  if (JSON.stringify(expectedKeys) !== JSON.stringify(actualKeys)) {
    console.error(`Digest file list mismatch in ${name}`);
    process.exit(1);
  }
  for (const k of actualKeys) {
    if (actualMap[k] !== expectedMap[k]) {
      console.error(`Digest mismatch for ${k}: expected ${expectedMap[k]}, actual ${actualMap[k]}`);
      process.exit(1);
    }
  }
}

if (!lock.digests || Object.prototype.hasOwnProperty.call(lock.digests, 'runtime')) {
  console.error('upstream.lock digests must not contain runtime');
  process.exit(1);
}
verifySection('generated', lock.digests.generated);
console.log('UPSTREAM_LOCK_DIGESTS_OK');
NODE_EOF
  echo "=== Verification complete (--verify-only) ==="
fi
