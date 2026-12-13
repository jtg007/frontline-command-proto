# AGENTS.md — Binding Architecture Constitution

Mandatory, exception-free ground rules for every coding agent and contributor working in this repository.

## The 4 Documentation Pillars (Single Source of Truth)

1. **`AGENTS.md`** *(this file)* — Non-negotiable clean-room, layer, anti-band-aid, and stage rules.
2. **`docs/PROJECT_VISION.md`** — Product vision, legal framework, 6 mechanical core laws, and performance targets.
3. **`docs/ARCHITECTURE_CONTRACTS.md`** — The 7 binding technical interface contracts.
4. **`docs/ROADMAP_STATUS.md`** — Verified IST codebase audit, known issues, decisions log, and flicker-free stage sequence (`Etappe 0A`–`Etappe 6`). **Read first at session start; update last before committing a stage.**

---

## 1. Clean-Room & Licensing Law

- **Licenses:** All project code and tools are licensed strictly under **Apache-2.0**; all original final 3D/2D/audio/map assets under **CC BY 4.0**. Maintain clear provenance (DCO principle).
- **Observable Behavior Only:** Mechanical inspiration from genre classics (*Empires*) is derived strictly from publicly observable gameplay behavior (inputs, functional rules, observable outcomes) described in our own words.
- **Hard Prohibition:** Never copy, decompile, convert, or feed foreign source code (Source SDK, Empires code, bot hooks, scripts), extracted assets, BSP/VMF maps, or protected titles, faction names, logos, and lore into the repository, comments, tests, or AI prompts.
- **Lore-Free Until V1.0:** Keep code, IDs, and prototype visuals neutral and lore-free (`Blue` / `Red`, generic unit/weapon IDs) until community branding is finalized for V1.0.

## 2. Graphify Mandate (Knowledge-Graph Discipline)

- **Query Before Changing Code:** Before editing code or docs, inspect callers, dependencies, and blast radius:
  - For **GDScript (`.gd`)** dependencies, callers, and transitive impact (since `graphify` CLI v0.9.x does not extract `.gd` ASTs): `python3 tools/check_architecture.py --deps <path_or_symbol>`.
  - For **docs, CI, Python/Bash tools, and architecture concepts**: `graphify query "<Question>"`, `graphify callers <Symbol> [--depth 3]`, `graphify affected "<Node>"`, `graphify importers <File>`.
- **Update at Stage End:** At the end of every stage (`Etappe`), run `graphify update .` (and `/graphify . --update` in an AI session when docs changed) so the persistent graph stays synchronized with code and docs.

## 3. Zero-Band-Aid Law (Striktes Pflaster-Verbot)

- **No Loose Flags on God Classes:** Never bolt ad-hoc boolean/ID flags, special-case branches, or modal UI state onto orchestrators (`src/server/server_game.gd`, `src/client/client_game.gd`, `src/client/hud.gd`).
- **No Copied Guard Chains or End-of-Tick Key Masking:** Scattered checks like `if not p.alive or p.is_commander or p.vehicle_id != 0` and late tick-end button masking are forbidden.
- **Single `ActionOwner` Authority:** Role, seat, tool, and menu input ownership is governed exclusively by one central `ActionOwner` module (`docs/ARCHITECTURE_CONTRACTS.md`, Contract 2) enforcing `owner_conflicts = 0` and `cmd_clobbers = 0`.
- **Flat Tick Phases Over Node Sprawl:** Server logic executes exclusively through flat tick-phase modules operating on compact collections (`Contract 1`). Physics bodies (`CharacterBody3D`, `StaticBody3D`) and client visual nodes **never** carry per-entity `_physics_process()` scripts.

## 4. One-Way Layer Dependency Law (Schicht-Einbahnstraße)

Dependencies flow strictly in one forward direction — never backward, and never sideways between `server` and `client`:

```text
src/core/  ->  src/defs/  ->  src/rules/ & src/sim/ (+ src/world/)  ->  src/net/  ->  src/server/ | src/client/
```

- `core`: Engine-level utilities (`tick_config.gd`, `event_log.gd`, `frame_stats.gd`, `launch_args.gd`, `build_info.gd`). Knows no higher layer.
- `defs`: Externalized unit/weapon/building data definitions, schema validator, and `manifest_hash`.
- `rules` & `sim`: Pure, deterministic gameplay validation and movement/combat math. Zero imports from `net`, `server`, or `client`.
- `net`: Protocol constants, binary codecs, `SnapshotBuffer`, `RateLimiter`, `RequestLedger`, and `NetBridge` (the **only** node with `@rpc` methods).
- **`server` <-> `client` Isolation:** `src/server/*` never references `src/client/*`, and `src/client/*` never references `src/server/*`. Server-side fill-bots produce real `InputCommand` structs (`Contract 7`).
- Bump `NetProtocol.PROTOCOL_VERSION` whenever RPC signatures, `Action` IDs, or binary snapshot layouts change; mismatched data definitions are rejected at handshake via `manifest_hash`.

## 5. Tick-Rate Independence & Strict GDScript

- **Strictly Typed GDScript:** Static types for every variable, property, parameter, and return value are mandatory (`untyped_declaration` and `unsafe_*` warnings are fatal errors in `project.godot`).
- **Metric & Coordinate Conventions:** `1.0` unit = `1 m`, durations in seconds (`float`), angles in radians, `+Y` up, `-Z` forward.
- **No Raw Tick Counts in Gameplay Rules:** Express all durations, cooldowns, respawn timers, payout intervals, heat dissipation, and smoothing rates in **seconds** via `src/core/tick_config.gd` (`Contract 3`) or `delta`-invariant damping (`1.0 - exp(-rate * delta)`) — never hardcoded `30`/`90`-tick integers or per-tick `lerpf` constants.

## 6. Stage Discipline & Quality Gates (Etappen-Disziplin)

- **Separate Refactoring from Features:** Structural cuts (behavior-preserving refactors) and new features or bugfixes **always** live in separate stages (`Etappen`) with separate git commits.
- **Regression Test First:** Reproduce any playtest bug from its `F8` debug bundle in an automated test and fix it before starting new stage features.
- **Mandatory Green Gate Before Every Stage Commit:**
  - *Until Stage 0B (`Etappe 0B`):*
    1. `tools/check_scripts.sh`
    2. `godot --headless --path . -s tests/run_unit_tests.gd`
    3. `python3 tests/integration/run_playtest1_sim.py`
    4. `python3 tests/integration/run_playtest2_sim.py`
  - *From Stage 0B (`Etappe 0B`) onward:* `tools/dev_quality.sh fast` during iteration; `tools/dev_quality.sh full` (including `tools/check_architecture.py`) completely green before every stage checkpoint.
  - Finish every stage by updating `docs/ROADMAP_STATUS.md`, running `graphify update .`, and creating a clean local git commit.
