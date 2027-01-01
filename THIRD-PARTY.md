# Third-Party Notices and Attribution

`f4ah6o/heme` is a standalone Pure MoonBit JavaScript engine whose generated
packages (`generated/`) are mechanically transpiled from unmodified
`context-dot-dev/blood-browser` (`pkg/engine/js`) using `f4ah6o/bmoon`, and
which depends on the compatibility runtime published as `f4ah6o/bmoon/runtime`
by the external Mooncakes module `f4ah6o/bmoon@0.1.1` (the runtime is not
vendored in this repository).

`upstream.lock` records the exact pinned upstream commits and `bmoon` version
used only for regeneration, the generation options, toolchain metadata, and
SHA-256 digests of the committed `generated/` tree. Runtime source is not
vendored and therefore is not copied or digested by this repository.

## Upstream Sources

| Component | Upstream Repository | Location in `heme` | License |
|---|---|---|---|
| Blood Browser JS engine (`pkg/engine/js`) | `context-dot-dev/blood-browser` | `generated/` | MIT (`Copyright (c) 2026 Context.dev and Blood Browser contributors`) |
| `bmoon` transpiler (regeneration only) | `f4ah6o/bmoon` (pinned source in `upstream.lock`) | generation tooling, not redistributed | MIT (`Copyright (c) 2026 f4ah6o`) |
| `bmoon` runtime (`f4ah6o/bmoon/runtime`) | `f4ah6o/bmoon@0.1.1` on Mooncakes (external dependency) | resolved as a module dependency, not vendored | MIT (`Copyright (c) 2026 f4ah6o`) |

## Third-Party Material Transpiled from `pkg/engine/js`

The following third-party notices from `context-dot-dev/blood-browser`
(`THIRD-PARTY.md` and source file headers) apply to the transpiled code in
`generated/`:

1. **Unicode Character Data, CLDR Names/Formats, ICU4X Calendar Data**
   - Upstream sources: `pkg/engine/js/intl_data.blood`, `pkg/engine/js/temporal_data.blood`, `pkg/engine/js/date_names.blood`
   - License: [Unicode License V3](UNICODE-LICENSE.txt) (`Copyright © 1991-2026 Unicode, Inc.`), including the BSD-3-Clause Burmese dictionary notice (`Copyright (c) 2013, LeRoy Benjamin Sharon`) included verbatim in `UNICODE-LICENSE.txt`.

2. **Elementary Math Functions (`Math.*`, fdlibm)**
   - Upstream source: `pkg/engine/js/num_math.blood`
   - Notice (SunSoft `fdlibm` as maintained by FreeBSD):
     > Developed at SunSoft, a Sun Microsystems, Inc. business.
     > Permission to use, copy, modify, and distribute this software is freely
     > granted, provided that this notice is preserved.

3. **`Math.pow` (Arm `optimized-routines`)**
   - Upstream source: `pkg/engine/js/num_pow.blood`
   - License: MIT (`Copyright (c) 2018 Arm Limited`).
