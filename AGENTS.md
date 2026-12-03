# Repository instructions for AI coding agents

This repository is **Project A.S.C.E.N.T** — an action roguelike dungeon crawler (Flutter/Dart AOT, custom 3D renderer over `dart:ui`, deterministic fixed-step simulation). The previous MOBA ("Projeto Arena") is archived under `_LegacyArchive/` and is **not compiled**; consult it only for history. The archived `docs/DEVELOPMENT_PROTOCOL.md` and `docs/ASSET_PIPELINE_CC0.md` live in `_LegacyArchive/docs/` and no longer govern this codebase.

## Hard rules

- **Stack is fixed**: Flutter + single dependency `vector_math`. No `flutter_scene`, no native plugins, no `.glb`/asset files — all geometry is procedural code.
- **Strict typing**: zero `dynamic`, zero `dart:mirrors`/reflection. `dart:math` is banned inside `lib/game/**` (use `Mathx` from `lib/game/core/mathx.dart`) so the simulation stays deterministic across x86 tests and ARM64 AOT.
- **Simulation invariants**: fixed 1/60 timestep; sealed FSMs (`GameState`, `EntityState`) matched with exhaustive switches; integer collision bitmasks (`Masks`); preallocated pools — no allocation during combat ticks; presentation-only math (`atan2Approx`, `sinApprox`, damp) never drives gameplay logic.
- **Identity must not change**: `applicationId com.duckdream.projectarena`, `NEON_BREACH_*` signing scheme, version `1.0.0+80` path (versionCode ≥ 74), release tag namespace `project-ascent-*` (legacy tag `project-arena-1.8.0` stays untouched).

## Validation honesty

Local validation is impossible in the current sandbox (no Flutter/Dart SDK, egress blocked to pub.dev/storage.googleapis.com). Therefore:

- `tool/check_dart.py` (static, SDK-less) and `tool/verify_ci_policy.py` must pass before commit, but they do **not** replace `flutter analyze` / `flutter test`.
- Never claim analyze/test/build results that were not actually produced. State plainly that CI is the validator.
- CI (`.github/workflows/android-release.yml`) runs analyze → test → build → badging → apksigner. A PR is only "done" when CI is green.

## Do not

- edit source before auditing the current branch and relevant call paths;
- mark code presence or a successful APK build as proof of gameplay correctness;
- weaken tests to make an implementation pass;
- claim a feature, device test, or downloadable artifact is complete without evidence;
- commit keystores, `key.properties`, or the Gradle wrapper jar (already covered by `.gitignore`);
- move, rename, or delete `_LegacyArchive/` or the repository root.

## Conventions

- Dart: `flutter analyze` clean under the strict lints in `analysis_options.yaml`; files end with a newline; imports use `package:project_ascent/...`.
- New gameplay values go in `lib/game/sim/config.dart` (single tuning source).
- New tests go in `test/` mirroring the subsystem (`physics_test`, `generator_test`, `combat_test`, `sim_test`, `upgrades_test`, `render_test`, `math_rng_test`).
- Work happens on the session branch; keep commits scoped and messages in English or Portuguese, consistently.
