#!/usr/bin/env bash
set -euo pipefail

# Deterministic regeneration & verification script for f4ah6o/heme.
# Usage:
#   scripts/regenerate.sh --write        # Regenerate runtime/ + generated/ and update upstream.lock digests
#   scripts/regenerate.sh --verify-only  # Regenerate into two empty dirs, verify determinism, prod audit, and git tree match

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

BLOOD_REPO="$(node -e "const d=JSON.parse(require('fs').readFileSync(process.argv[1],'utf8')); console.log(d.upstream.blood_browser.repo)" "$LOCK_FILE")"
BLOOD_COMMIT="$(node -e "const d=JSON.parse(require('fs').readFileSync(process.argv[1],'utf8')); console.log(d.upstream.blood_browser.commit)" "$LOCK_FILE")"
BMOON_REPO="$(node -e "const d=JSON.parse(require('fs').readFileSync(process.argv[1],'utf8')); console.log(d.upstream.bmoon.repo)" "$LOCK_FILE")"
BMOON_COMMIT="$(node -e "const d=JSON.parse(require('fs').readFileSync(process.argv[1],'utf8')); console.log(d.upstream.bmoon.commit)" "$LOCK_FILE")"
PKG_PREFIX="$(node -e "const d=JSON.parse(require('fs').readFileSync(process.argv[1],'utf8')); console.log(d.options.pkg_prefix)" "$LOCK_FILE")"
RUNTIME_PKG="$(node -e "const d=JSON.parse(require('fs').readFileSync(process.argv[1],'utf8')); console.log(d.options.runtime_pkg)" "$LOCK_FILE")"
EMIT_MODULES="$(node -e "const d=JSON.parse(require('fs').readFileSync(process.argv[1],'utf8')); console.log(d.options.emit_modules)" "$LOCK_FILE")"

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

echo "=== Checking out pinned upstreams ==="
checkout_pinned "$BLOOD_REPO" "$BLOOD_COMMIT" "${WORK_DIR}/blood-browser"
checkout_pinned "$BMOON_REPO" "$BMOON_COMMIT" "${WORK_DIR}/bmoon"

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
grep -E 'PROD_MODE_AUDIT enabled=1 written_modules=8 emitted_tests=0 vfs_files=0 prod_violations=0' "${WORK_DIR}/regen_a.log"
if find "${WORK_DIR}/regen_a" -name '*.blood' -o -name '*_test.mbt' -o -name '*vfs*' | grep -q .; then
  echo "ERROR: prohibited test/VFS/Blood files found in generated output" >&2
  exit 1
fi
if grep -rn 'f4ah6o/bmoon' "${WORK_DIR}/regen_a"; then
  echo "ERROR: leftover f4ah6o/bmoon import found in generated output" >&2
  exit 1
fi

if [ "$MODE" = "--write" ]; then
  echo "=== Syncing runtime/ and generated/ ==="
  rm -rf "${REPO_ROOT}/runtime" "${REPO_ROOT}/generated"
  mkdir -p "${REPO_ROOT}/runtime" "${REPO_ROOT}/generated"
  cp -R "${WORK_DIR}/bmoon/runtime/." "${REPO_ROOT}/runtime/"
  cp -R "${WORK_DIR}/regen_a/." "${REPO_ROOT}/generated/"

  echo "=== Updating upstream.lock digests and toolchain ==="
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
      if (entry.isDirectory()) {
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
  runtime: hashTree('runtime'),
  generated: hashTree('generated'),
};

fs.writeFileSync(lockPath, JSON.stringify(lock, null, 2) + '\n');
NODE_EOF
  echo "=== Regeneration complete (--write) ==="
else
  echo "=== Comparing committed runtime/ against pinned bmoon/runtime ==="
  diff -ruN "${WORK_DIR}/bmoon/runtime" "${REPO_ROOT}/runtime"
  echo "=== Comparing committed generated/ against fresh empty-dir regeneration ==="
  diff -ruN "${WORK_DIR}/regen_a" "${REPO_ROOT}/generated"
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
      if (entry.isDirectory()) walk(full);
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

verifySection('runtime', lock.digests && lock.digests.runtime);
verifySection('generated', lock.digests && lock.digests.generated);
console.log('UPSTREAM_LOCK_DIGESTS_OK');
NODE_EOF
  echo "=== Verification complete (--verify-only) ==="
fi
