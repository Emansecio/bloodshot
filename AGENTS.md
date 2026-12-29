# Bloodshot: rules for agents

A deterministic, code-first, agent-native film studio in Blood — 2D/2.5D compositing, pre-comp layers,
tracking, kinetic typography, MetalRT path tracing, OpenPBR materials, procedural geometry and
simulation, non-linear timelines, linear EXR plates, AgX film grading, and BS.1770-4 audio mastering.
Every film is a pure function `t_ns -> Frame`: one executable checks itself on the CPU,
scrubs live, and renders frame-exact 60 fps picture and sound.

Layout: the engine (`src/` minus `src/examples/`), native platform hosts (`src/mac/`, `src/linux/`,
`src/win/`), the films (`src/examples/`), and the repo's own commands and checks (`tools/`, `std` only; nested folders with their own `workspace.blood` stay standalone).

- **Workflow:** Load the `bloodshot` skill or read [skills/bloodshot/SKILL.md](skills/bloodshot/SKILL.md).
- **Map:** [ARCHITECTURE.md](ARCHITECTURE.md) — read before moving code across folders or touching
  capture, a Metal pass, the mix, or the verifier.
- **Style & glossary:** [docs/style.md](docs/style.md), [docs/GLOSSARY.md](docs/GLOSSARY.md), and [Blood's style guide](https://github.com/anomalyco/blood/blob/dev/docs/style.md).
- **Commands:** `./scripts/bloodshot help`. **Films:** `./scripts/bloodshot list`.
  **Catalog:** `./scripts/bloodshot catalog "<query>" --json` searches recipes, signatures, CLI
  commands, and film examples. [Film, editing and tracking guides](docs/).
- **Language:** Blood `0.0.23` (pinned in [scripts/install-toolchain.sh](scripts/install-toolchain.sh) and [scripts/BLOOD_SHA](scripts/BLOOD_SHA); `priv`, `let`, `@derive(Copy)`). A primitive's
  contract is the `///` header of its file.
- **Security:** [.github/SECURITY.md](.github/SECURITY.md).

## The gate

`./scripts/bloodshot check` must exit 0 before calling work done:

- **DAG.** Live 5-batch DAG: `core < scene < verify < host < leaf`, tests included. Reusable engine code
  lives in `core`/`scene`/`verify`/`host` (simulation solvers in `src/sim/`, host and GPU tests in `src/host/tests/`).
  Code needed by a lower batch moves down; never import up.
- **Engine and tools files stay small.** Under 750 lines outside tests, under 800 total. Split by capability
  into a new file in the same folder. Films are exempt.
- **Native C/Obj-C, shader, and shell files stay small.** Each `.c`, `.m`, and `.h` file in `src/mac/`,
  `src/linux/`, `src/win/`, `src/gpu/`, top-level `src/*.h`, and non-vendor `tools/` is at most 750 lines, and each non-vendor `src/**/*.inc` and `tools/**/*.inc`
  shader include and `scripts/**/*.sh` shell script is at most 750 lines. Every `src/mac/*.m` is listed in `src/mac/sources.list` (built incrementally into `src/.maclib/libbsmac.a` by `scripts/lib/mac_archive.sh`) and every non-vendor `src/{linux,win,gpu}/**/*.c` is listed in `c_sources`
  in `src/package.blood`; macOS Obj-C compiles under `-std=c23 -fobjc-arc -Wall -Wextra -Werror`
  and exports only `bloodshot_*` symbols.
- **Lint is clean.** `blood-lint.json` is `{"lexicon": true, "allow": [], "affine": ["bloodshot.Coupled", "bloodshot.Hooked"]}` — 0 warnings and 0
  `advice`; only `unwired_export` (up to `unwired_cap` in `scripts/lib/checks.sh`) is allowed. Every `catch`
  names and reports or re-fails the expected error; duplicate owners with `.clone()` or hand them
  over with `move`.
- **Tests are hermetic.** Write generated fixtures under `target/`. `target/`, `pkg/`, and
  `.blood/` are gitignored.
- **Only Blood, no Python.** Every engine module, CLI tool, generator, QA check, and test is
  written in Blood (with C23/Obj-C/MSL/WGSL only for native platform/GPU hosts and minimal
  POSIX/bash glue in `scripts/`). Zero `.py`, `.pyw`, `.pyi`, or `.py.inc` files, zero Python
  shebangs, zero inline Python (`-c` / heredoc), and zero runtime `python3` subprocesses; PRs
  adding Python are rejected in review and by `tools/python_files.blood` (across `src/`, `tools/`,
  `scripts/`, and `.github/workflows/`).
- **Films keep their place.** Each film in `src/examples/{flagship,bgrep,hex,studies}/` is either a
  single file `<short_name>.blood` or a folder `<short_name>/main.blood` with sibling `*.blood`
  helpers, using `namespace bloodshot.<short_name>` and a unique short name. The `leaf` batch in
  `src/package.blood` includes `src/examples/**/*.blood` (covering empty groups and multi-file
  subfolders without manifest edits); a new top-level group joins `EXAMPLE_GROUPS` in `scripts/bloodshot`.
- **Pure frames.** No wall clock, unseeded randomness, or cross-frame state in `draw`.
- **`pkg/` is read-only.** Its 15 packages match `scripts/BLOOD_SHA`. Make library changes
  upstream. Reserve `./scripts/bloodshot sync` for a matching Blood checkout: it replaces
  the packages and resets the stores.

While iterating, run only what you changed (`./scripts/bloodshot test --only <path>`); run the full
gate once at the end. Any change to a shader, layer, text, effect, or path tracer also runs
`./scripts/bloodshot pictures` on macOS (inspect `target/pictures/<name>.diff.png`; re-run with
`--approve` only when the change is intentional).

## Style, naming, and layout

Bloodshot follows [Blood's normative style guide](https://github.com/anomalyco/blood/blob/dev/docs/style.md) to the letter, plus our repo-specific [Style & DSL Guide](docs/style.md) and [Canonical Glossary](docs/GLOSSARY.md).

- **One concept, one word.** Check [docs/GLOSSARY.md](docs/GLOSSARY.md) before introducing a public noun. `Stage` is 2D/2.5D, `Rig` is a character skeleton, `Track` is an NLE lane, `Channel` is an animated curve, `Bus` is an audio mixer bus, and `Tracker` is optical matchmove. Never introduce private codenames or versioned names (`*V2`, `*_ex`, `*_fast`). *(In `0.1.0`, call the live symbols `Scene<T>`, `Scene3D`, `Mesh3D`/`*3D`, `V3`/`Transform3D`, and `Perf*`/`Proj*`; `Scene<T>` → `Film<P>`, `Scene3D` → `Scene`, dropping `*3D`, `pkg/math` `Vec3`/`Transform`, and `namespace bloodshot.{character,project}` are planned for `0.2` — see [docs/GLOSSARY.md](docs/GLOSSARY.md#5-naming-decisions).)*
- **Closed suffixes & verbs.** `Options` (per-call `Copy` defaults), `Config` (long-lived setup), `Spec` (what to create/draw), `Params` (required bundle / live parameters), `Error` + `Error.Kind`, `Kind` (tag), `Mode` (policy), `Id` (`priv raw: std.NonMaxU32`). Use `Owner.Companion` dotted names on real owner types (never empty dummy owners). No `*Opts`, `*Cfg`, `*Err`, `*Problem`, `*Info`, `*Bank`, `*Type`, or new `*3D` on inherently 3D nouns. No `get_*`, `of_*`, `make_*`, `*_opt`, `*_spec`, `*_view`, or `.None` enum variants. Reserve `add` for arithmetic; use `insert`/`push` on builders.
- **No sentinels, no positional soup.** Use `Option<T>` and `std.NonMaxU32` (never `0xFFFF_FFFF`, `0`, `-1.0`, or `-120.0` for "absent/off"). Any `pub fn` with 3+ options takes a defaulted `Options`/`Spec` struct; keep `pub fn` arity `< 6` parameters. Prefer `pkg/math` (`math.Vec3`, `math.Transform`) for new math (migrating existing `V3`/`Transform3D` is planned for `0.2`).
- **Modern Blood syntax.** Explicit `pub`/`priv` on every item and field; `let` (never `let mut`); no trailing `;`; `.len()`; leading-dot variants (`.Some(x)`); `key: value` attributes; `..base` updates; brace closures (`{ x => ... }`) and `A -> B` borrowed callbacks vs `fn(A) -> B` code pointers; prefer scoped trailing-brace closures over new manual `begin`/`end` pairs (in `0.1.x`, call live `Stage.layer_begin`/`layer_end` and `Stage.bleed_begin`/`bleed_end`; scoped `s.layer(t) { mut l => ... }` is planned for `0.2`); `@derive(Copy)` strictly `≤ 64` B; `@budget(...)` only on `priv` test helpers, never on `pub fn` (default-enforced by `pub_fn_budget`, `709 → 0`).
- **No file-scope prefixes.** Never write 2–4 letter `priv fn` prefixes (`proj_`, `perf_`, `wc_`, `vu_`) on new code. In Blood `0.0.23`, `priv fn Type.method` is file-local, so share cross-file internal helpers inside the parent `namespace` as clearly named free `priv fn`s (or `pub fn Type.method` on a `priv` type), or move standalone sub-APIs to their owning child namespace.
- **Folder breadth & nesting.** The studio folder hierarchy is live under `src/` (currently max **20** non-test `.blood` files per folder; 0 folders > 20). Aim for **~15** non-test `.blood` files per folder; **hard cap 25** enforced on `src/` (warn > 20). Max nesting depth **3** under `src/` (e.g. `src/sim/fluid/`). Never add `util/`, `misc/`, `helpers/`, `common/`, or `foo/foo.blood`. Every test file ends in plural `*_tests.blood` (never `*_tests_*.blood`) and exports **zero** `pub` items.
- **CI enforcement (live and enforced).** `blood-lint.json` is `{"lexicon": true, "allow": [], "affine": ["bloodshot.Coupled", "bloodshot.Hooked"]}` (0 warnings and 0 `advice` beyond `unwired_export`, capped by `unwired_cap` in `scripts/lib/checks.sh`), `tools/lexicon.blood --check` enforces banned suffixes, retired `pub` codenames (`banned_codename`), `.None` variants, zero `pub` test exports, trailing semicolons, plural `*_tests.blood` naming, zero `@budget(...)` on `pub fn` (`pub_fn_budget`), no `DEFAULT_*` constants (`default_const`), and (in `src/`) no `foo/foo.blood` and the `≤ 25` folder-breadth cap (with `--strict` adding `deep_nesting` — down to `2` from `147`, `file_prefix` incl. `*3D`, and exact `V3`), `./scripts/bloodshot dag` enforces the 5-batch DAG, and the pure-Blood gate above rejects foreign scripts. See [docs/GLOSSARY.md](docs/GLOSSARY.md#7-ci-lint-gate-specification).

## Making or changing a film

1. Start from the nearest flagship in `src/examples/flagship/` or [skills/bloodshot/references/first-film.md](skills/bloodshot/references/first-film.md).
   List editable controls with `./scripts/bloodshot params <film>` (or `./target/<film> --params --json`)
   and adjust them without rebuilding via `--set NAME=VALUE`.
2. Run `./scripts/bloodshot verify <film>` until it prints `CLEAN`. Fix the scene, not the thresholds.
3. Inspect `./scripts/bloodshot beats <film>` or `strip <film>` beside your reference before rendering.
   To render selected shuttered frames in one bake, run `./target/<film> --stills <dir> --at f0,f12,...`
   (writes `<dir>/fN.png`; optional `--json`, `--views`, `--negative`, `--resume`, `--loop`).
4. Run `./scripts/bloodshot render <film>` for 1080p60 only once stills match; check motion and sound.

## Cinema craft

Summary of the core rules (full guides live in `skills/bloodshot/references/`).

- **Material & light.** Use `Stage.surface` (`.glass`, `.sculpted`, `.brushed`) over flat grey
  boxes, `Stage.shader` stamps (`OpticalBeam`, `HatchSpan`) in linear light, SF Symbols via
  `ImageSpec.sf_symbol`, and a `CinemaGrade` (`apple_dark`, `crimson_halation`, `editorial_print`,
  or `studio_neutral` for calibrated 3D).
- **Groups move as layers.** Wrap moving/fading groups in `Stage.layer_begin` .. `layer_end`
  (up to `LAYER_MAX` = 64 flat layers; 8 linear stack slots).
- **Audio.** Keep silence silent by default — never inject `add_studio_bed` or synthetic room-tone
  unless explicitly asked (`MixGraph.new` defaults `room_tone_dbfs` to `.None`). Master once to a
  BS.1770-4 target (`MixGraph` with voice, `audio.sfx.Track.master_clean` without); leave ~0.5 dB
  headroom for AAC and never master sparse foley alone to `-16 LUFS` or with single-pass `loudnorm`.
- **Timing & easing.** Put picture and sound cues on one `BeatGrid`; declare hard cuts in
  `Scene.cuts`. Never use `Smoothstep`/`smoother` on position, scale, or camera glides — use
  `Ease.snap()`, `Ease.whip()`, `ExpoOut`, `CircOut`, `Bezier`, or springs (`spring_snappy`,
  `spring_smooth`, `spring_camera`, `spring_tactile`, `spring_settle`; `src/core/ease.blood`).
- **Camera, bleed & type.** Zoom with `CameraRig` (keep `MacroLens` zoom near 1.0). Declare
  off-frame placement with `Stage.place_bleed` or `Stage.bleed_begin` .. `bleed_end`. Measure type
  with `SfText` / `TypeStyle.tracking(em)` and stay inside frame budgets (4,096 tris/quads/strokes,
  256 shader rects).

## Worktrees, builds and renders

- **Toolchain.** On macOS arm64 and Linux x86-64, run `./scripts/bloodshot setup` in a fresh
  checkout or worktree. It installs the pinned Blood `0.0.23` compiler, its standard library and the
  workspace packages at `scripts/BLOOD_SHA`. See [setup](docs/setup.md) for prerequisites, overrides, Windows and recovery.
- **Linked worktrees.** To reuse a matching installation, copy `pkg/` as real files
  (`cp -cR <main>/pkg pkg` on macOS or `cp -a <main>/pkg pkg` on Linux), and export
  `BLOOD_BIN=<main>/.toolchain/blood-0.0.23-$(cut -c1-9 scripts/BLOOD_SHA)/bin/blood` and
  `BLOOD_STD_STORE=<main>/.toolchain/blood-0.0.23-$(cut -c1-9 scripts/BLOOD_SHA)/bin/std-store` (or
  `<main>/.blood/std-store` for `sync`-populated checkouts). Blood 0.0.23 stores workspace
  caches under `<cache>/v1/ws/<key>/f36/` (override with a `0700` `BLOOD_CACHE_DIR` outside the checkout).
- **Builds & remote renders.** `build`, `verify`, `strip`, `beats`, and `render` rebuild incrementally (`build --force` forces a rebuild) and
  notice timestamp-preserving edits. `target/<film>` is a standalone macOS executable; copy it
  with its referenced assets (preserving repo-relative paths) to run on another compatible Mac.
  Nothing rendered is committed.

## Local macOS Optimization Discipline & Agent Harness

This checkout carries verified local Apple Silicon optimizations. Preserve every invariant below before keeping any change:

### Zero-regression optimization contract
- **No trade-off regressions.** Never ship an optimization that regresses runtime frame time, visual/pixel parity, build latency, memory/resource cleanup, concurrency safety, or any repo gate.
- **Measure before and after.** Establish a warm baseline first (`BLOODSHOT_GPU_INFO=1`, `blood build --self-profile-json`, `--session` NDJSON, or `perf/`), test under identical conditions, and keep a change only when it delivers a repeatable win above measurement noise.
- **Verify parity and gates.** Confirm exact byte/pixel parity against the unmodified baseline (or inspect visual diffs intentionally), add a focused regression test when testable offline, run targeted tests (`./scripts/bloodshot test --only <path>`), and pass `./scripts/bloodshot static`, `./scripts/bloodshot dag`, and `./scripts/bloodshot lint --check`. Never weaken tests, silence errors, or violate zero-Python / file-size / `-Wall -Wextra -Werror` rules.
- **Revert neutral or regressive ideas and remember why:**
  - `flat_loop` vs `spatial_quartet` priority (including extending `flat_loop` to `denoise_passes > 0`): rejected (`flat_loop` was ~20–43% slower on `celadon` due to software-BVH SIMD ray divergence across asynchronous bounce depths).
  - `--dev` builds or `BLOOD_DIRECT_LD=1`: rejected (minimal warm gain; `--dev` triggered ~55 s cold rebuilds).
  - Dynamic `.dylib` for `src/mac`: rejected (Apple `ld` links static `libbsmac.a` in ~167 ms, so a `.dylib` adds `@rpath`/relocation fragility for negligible gain).
  - `MTLLibraryOptimizationLevelSize` on `tier=surface`: rejected (-1.1%, inside noise; `max_threads` stayed `384`).
  - `__attribute__((noinline))` on `path()` in `BS_SURFACE_ONLY`: rejected (+6.9% regression; inlining lets Metal drop unused args/branches).
  - `MTLSizeMake(8, 8, 1)` on `adaptWave` wave 0: rejected (+18.7% regression on 6-row adaptive strips due to masked rows and strided `176 B/px` `adaptState` writes; keep `(32, 2, 1)` on `adaptWave` and guard `(8, 8, 1)` on `tile.size.height >= 8`).
  - `MTLResourceStorageModePrivate` on OIDN Metal buffers (`mtlBuf[0..2]`): rejected (neutral-to-slower `oidn_exec_ms` vs unified-memory `StorageModeShared`).
  - Deduplicating `filtered_surface`/`triangle_hit_pos` vertex reads on static scenes: rejected (-0.2%, inside noise; L1 already serves both reads).
  - Gating `coatFrame` in `evaluate()`/`finish()` when `!has_maps`: rejected (+3.6% regression from AGX inliner/register scheduling sensitivity).
- **Upstream policy.** `CONTRIBUTING.md` rejects external PRs and code patches in issues; keep local optimizations cleanly maintained in this checkout only.

### Local macOS build & runtime architecture
- **Incremental macOS static archive (`src/.maclib/libbsmac.a`).** `src/mac/sources.list` lists all `src/mac/*.m` translation units (checked 1:1 by `./scripts/bloodshot static`). `scripts/lib/mac_archive.sh` compiles them in parallel with Blood's exact flags (`--target=arm64-apple-macosx15.0 -O3 -std=c23 -fobjc-arc -Wall -Wextra -Werror -mcpu=apple-m1`) and `-MMD` depfiles + single-pass nanosecond `stat` invalidation, and `src/package.blood` links `lib_dirs: [".maclib"]`, `libs: ["z", "bsmac"]`.
  - Result: warm film-only 1-line edit `stage=link` dropped from ~3.3–3.7 s to ~0.59 s (total rebuild ~4.6 s to ~1.74 s), no-op `./scripts/bloodshot build` dropped from ~4.9 s to ~40 ms, single-`.m`/`.inc`/`#embed .blood` edits recompile only the affected `.o` (~0.7–0.9 s), and Metal PNG output stays bit-for-bit identical to `HEAD`.
  - When adding or removing a `src/mac/*.m` file, update `src/mac/sources.list` (do not put `mac/*.m` back into `c_sources` in `src/package.blood`). Keep `-Wall -Wextra -Werror` in both `src/package.blood` and `scripts/lib/mac_archive.sh`.
- **OIDN 4-slot LRU filter cache (`src/mac/pathtrace_oidn_mac.m`).** Keeps up to 4 `(w, h, guided, auxMode, quality)` filters resident across full-frame and cropped `object`/`rect` renders inside `--session` (~6–8× faster OIDN return passes, exact byte parity). Always verify changes with `./scripts/bloodshot test --only src/host/tests/session_tests.blood` and `./scripts/bloodshot test --only src/host/tests/pathtrace_oidn_tests.blood`.
- **MetalRT 3D path-tracing optimizations (`src/mac/shaders/pathtrace_ser.metal.inc`, `src/mac/pathtrace_strips.h`, `src/mac/shaders/pathtrace_restir.metal.inc`).**
  - `visible_hit()` sets `q.force_opacity(forced_opacity::opaque)` on auxiliary rays (no intersection function table; alpha stays software-filtered in `covered()`).
  - Software-RT (`!hardwareRT`) raises non-deforming fixed/scalar strip budget from `2M` to `16M` rays (leaving adaptive/deforming/plume/groom caps intact) and uses 2D-coherent `MTLSizeMake(8, 8, 1)` threadgroups for `lanes == 4 && tile.size.height >= 8` (2×4 pixel tiles per 32-lane SIMD group).
  - `direct_light()` splits `proposal()` into `sample_direct()` + `eval_direct()` so non-DI shadow rays defer `evaluate()`/`mis()`/`probe_weight()` until after `visibility_skipped()` confirms visibility (skipping BSDF/MIS work on occluded rays and reducing live registers across shadow traversal).
  - Measured interleaved A/B on Apple M1 Pro (1080p, 100% bit-exact parity incl. 15/15 `pictures`): `celadon` fixed `spp=32` `5,824 ms -> 5,026 ms` (`-13.7%`), adaptive `spp=32 tol=0.03` `3,672 ms -> 3,314 ms` (`-9.8%`), moving 6-frame video `spp=16` `2,852 -> 2,523 ms/f` (`-11.5%`).
- **2D multi-tap static-frame collapse & dedup (`src/host/capture/render_loop.blood`).** On 8-bit macOS shutter renders (`!spec.deep`, excluding linear plates, `InkWater` dither-phase readers, and custom shaders), `probe_static_shutter()` probes endpoint taps (`eff_n - 1`, then `0` so moving frames reject in 2 evals with tap `0` warm) and interior taps; when every tap shares the exact `FrameHash`, static frames collapse to 1 direct pass (`shutter_mac.m` exact LUT identity) or 0 passes on `prev_hash` hit (`repeat_last`).
  - Measured interleaved A/B on `copper_relay` 150f 1080p60 8× shutter: `2,236 ms -> 1,425 ms` (`-36.3%`, `67 -> 105 fps`, `dedup 0/150 -> 61/150`), with 150/150 exact `frame-sha256` parity; regression-tested in `src/host/tests/capture_session_tests.blood`.

### Fast agent harness (macOS arm64)
- **Standalone CLI (~25 ms startup):** prefer `bloodshot` (`~/.local/bin/bloodshot`) for `probe`, `project`, `sheet`, `image`, `qa`, `measure`, `track`, and `daylight`; use `./scripts/bloodshot` from repo root for `catalog`, `build`, `verify`, `test`, `static`, `dag`, `lint`, and `render`.
- **Zero-relink lookdev loop:** author new films in `src/examples/studies/<slug>.blood` (unique `namespace bloodshot.<slug>;`, starting with `a`–`z`), expose tunable controls via `FilmParams` + `run_parametric_cli`, build once with `./scripts/bloodshot build <slug>`, then drive `./target/<slug>` directly (`--lint --json`, `--stills`, `--crop`, `--pick`, or persistent `--session --size 640x360 --scale 1` NDJSON).
- **Preview vs delivery budgets:** 2D stills at `--size 960x540 --scale 1` and motion checks with `--draft` (540p30); 3D lookdev at `640x360` with `BLOODSHOT_SPP=16 BLOODSHOT_DENOISE=oidn`; 1080p 3D stills with `BLOODSHOT_ADAPTIVE_ERROR=0.03`; 1080p60 3D video with `BLOODSHOT_SPP=16 BLOODSHOT_DENOISE=oidn --temporal-merge 1`.
- **Headless visual QA:** inspect rendered PNG stills/contact sheets directly before full 60 fps renders; never launch `bloodshot view` or GUI windows without explicit user permission.
