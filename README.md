# heme

`f4ah6o/heme` is a standalone Pure MoonBit JavaScript engine whose generated packages (`generated/`) are mechanically transpiled from unmodified `context-dot-dev/blood-browser` (`pkg/engine/js`) using `f4ah6o/bmoon`, bundled with its Pure MoonBit compatibility runtime (`runtime/`) and public embeddable API (`f4ah6o/heme/engine`).

- **Public surface**: import `f4ah6o/heme/engine` (`Engine`, `Context`, `JsValue`, `JsHandle`, `JsError`, `EngineError`). Generated internal packages under `generated/` are not part of the public API.
- **No consumer-time regeneration**: consumer builds compile committed production packages directly without fetching upstream repositories or running codegen.
- **Deterministic regeneration**: pinned upstream commits, toolchain metadata, generation options, and SHA-256 digests live in `upstream.lock`. Verify with `./scripts/regenerate.sh --verify-only` or regenerate with `./scripts/regenerate.sh --write`.
- **Independent Test262 CI**: `.github/workflows/test262.yml` tests `f4ah6o/heme/engine` directly via the isolated test-only CLI (`tools/test262_cli/`) against pinned `tc39/test262` (`test262/config.json`) with zero runtime dependency on `f4ah6o/bmoon`. PRs run ratchet negative tests and the deterministic 60-case smoke suite (`test262/smoke_cases.txt`); `main` pushes, weekly schedules, and manual dispatches run the full 47,995-case suite with isolated timeout re-verification and case-ID-level regression ratchets.
- **Licensing & attribution**: see `LICENSE`, `THIRD-PARTY.md`, and `UNICODE-LICENSE.txt`.