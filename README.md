# heme

`f4ah6o/heme` is a standalone Pure MoonBit JavaScript engine whose generated packages (`generated/`) are mechanically transpiled from unmodified `context-dot-dev/blood-browser` (`pkg/engine/js`) using `f4ah6o/bmoon`, with public embeddable API `f4ah6o/heme/engine`.

- **Public surface**: import `f4ah6o/heme/engine` (`Engine`, `Context`, `JsValue`, `JsHandle`, `JsError`, `EngineError`). Generated internal packages under `generated/` are not part of the public API.
- **Runtime dependency**: `runtime/` is not vendored in this repository. `f4ah6o/heme` declares `f4ah6o/bmoon@0.1.0` as a normal MoonBit module dependency and imports its runtime as `f4ah6o/bmoon/runtime` from Mooncakes. If Mooncakes cannot resolve that dependency, the build fails explicitly; there is no vendored fallback.
- **No consumer-time regeneration**: consumer builds compile committed production packages directly without fetching upstream repositories or running codegen. Only the regeneration scripts check out the pinned upstream sources.
- **Deterministic regeneration**: `upstream.lock` records the pinned `blood-browser` and `bmoon` commits, the `bmoon` version, generation options, toolchain metadata, and SHA-256 digests of `generated/`. The pinned `bmoon` source is used only for regeneration; generated packages and `engine/` import the runtime from Mooncakes. Verify with `./scripts/regenerate.sh --verify-only` or regenerate with `./scripts/regenerate.sh --write`.
- **Licensing & attribution**: see `LICENSE`, `THIRD-PARTY.md`, and `UNICODE-LICENSE.txt`.

## Install from Mooncakes

Add heme to a MoonBit module:

```toml
# Transitive runtime dependency: f4ah6o/bmoon@0.1.0 (f4ah6o/bmoon/runtime).
# Consumers declare only heme; a heme release bump updates only f4ah6o/heme@0.1.0.
import {
  "f4ah6o/heme@0.1.0",
}
```

The runtime is resolved transitively as `f4ah6o/bmoon@0.1.0` (`f4ah6o/bmoon/runtime`); consumers do not declare `bmoon` directly. Both pins are shown here to document the dependency relationship, and a heme version bump changes only the `f4ah6o/heme@...` pin.

## Regeneration and parity

`scripts/regenerate.sh --verify-only` checks that two fresh regenerations are deterministic, match the committed `generated/` tree and `upstream.lock` digests, that `runtime/` is absent, that no legacy heme-local runtime imports or unexpected `f4ah6o/bmoon` package references remain, and that the lock, root `moon.mod`, and checked-out `bmoon` versions agree.

Before releasing a migration or generated-code change, run all three jobs in `.github/workflows/parity.yml` (manual `workflow_dispatch`): `upstream-391`, `differential-240`, and `Test262`. Release and publish must wait for those parity gates to pass with no regression.

## Release and publish workflows

Both workflows are manual (`workflow_dispatch`) and target `f4ah6o/heme` on `main`:

- `.github/workflows/release.yml` accepts `bump` (`patch`, `minor`, `major`, or `none`) and `dry_run`. It verifies that HEAD matches `origin/main`, determines the version, runs the release-script tests, regeneration verification, engine and external-consumer native/js/wasm-gc tests, and the Mooncakes package audit. For a real non-`none` bump it commits the version updates as `chore(release): vX.Y.Z`, pushes to `main` only if remote `main` still matches the pre-commit `base_head`, creates or reuses tag `vX.Y.Z` and the GitHub Release, and then calls the publish workflow. `bump=none` reuses the current version and is the supported path for the initial `0.1.0` publication and for retrying a failed publish.
- `.github/workflows/publish-mooncakes.yml` is a reusable workflow (`workflow_call` with `version` and release tag `ref`) that can also be dispatched directly with `dry_run`. It verifies the version, checks that the release tag exists and points at HEAD (for real publishes), runs `moon update`, audits package contents with `moon package --list` and `scripts/audit_mooncakes_package.mjs`, and for real publishes runs `moon publish --dry-run`, publishes, treats an already-published version as success, and verifies that the version is visible on Mooncakes.

Real publishing requires the repository secret `MOONCAKES_CREDENTIALS_JSON`, a JSON object containing a Mooncakes token. Only a real publish writes it to `~/.moon/credentials.json`, verifies `moon whoami` is `f4ah6o`, and removes the credentials file afterward. `dry_run=true` never writes credentials or runs `moon whoami`. An empty `MOON_HOME` was verified to make `moon publish --dry-run` fail with `Registry login is required`; therefore, in `dry_run=true` mode the workflow skips publish (including `moon publish --dry-run`) and validates only `moon package --list` plus the package audit. It succeeds without the secret.

The release workflow pushes directly to `main`. If branch protection is enabled later, the workflow will need a separate PR-based or bypass design. A release tag that already points at a different commit is rejected; a reused `bump=none` tag is accepted only when it points at HEAD. If remote `main` moves after the bump commit is created, the workflow fails without pushing and must be re-run.
