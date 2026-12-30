# heme

`f4ah6o/heme` is a standalone Pure MoonBit JavaScript engine whose generated packages (`generated/`) are mechanically transpiled from unmodified `context-dot-dev/blood-browser` (`pkg/engine/js`) using `f4ah6o/bmoon`, bundled with its Pure MoonBit compatibility runtime (`runtime/`) and public embeddable API (`f4ah6o/heme/engine`).

- **Public surface**: import `f4ah6o/heme/engine` (`Engine`, `Context`, `JsValue`, `JsHandle`, `JsError`, `EngineError`). Generated internal packages under `generated/` are not part of the public API.
- **No consumer-time regeneration**: consumer builds compile committed production packages directly without fetching upstream repositories or running codegen.
- **Deterministic regeneration**: pinned upstream commits, toolchain metadata, generation options, and SHA-256 digests live in `upstream.lock`. Verify with `./scripts/regenerate.sh --verify-only` or regenerate with `./scripts/regenerate.sh --write`.
- **Licensing & attribution**: see `LICENSE`, `THIRD-PARTY.md`, and `UNICODE-LICENSE.txt`.