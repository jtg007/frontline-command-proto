# Roadmap & Verified Codebase Status

Shared living status ledger for maintainers and coding agents (replaces the former root `STATUS.md`).
**Read this file first at session start; update it last before committing any completed stage (`Etappe`).**

| Field | Current Value |
|---|---|
| **Completed Stage** | **Stage 1B (`Etappe 1B`)** — Central `ActionOwner` (`src/rules/action_owner.gd`, `owner_conflicts=0`, `role_chains=0`), acyclic flat server decomposition (`server_game.gd` `1,123 -> 109` lines + `ServerState` + 7 flat tick phases + session/seat/command handlers) |
| **Next Approved Stage** | **Stage 1C (`Etappe 1C`)** — Client input/camera/ghost decomposition (`client_game.gd < 350` lines, `raw_input_sites: 10 -> 0`) |
| **Playable Code Baseline** | **Steps A–F (Stage-1 Netcode Prototype)** — `30 Hz` sim / `15 Hz` snapshots / `120 ms` interpolation, economy, building placement, tank buy & rollout (100% behavior-invariant) |
| **Human Playtest Gate** | **Playtest 2** ready on the Steps A–F build (`docs/PLAYTEST_2.md`, `docs/HOSTING.md`) |
| **Engine & Wire Protocol** | Godot `4.7.2` stable · strictly typed GDScript · Jolt 3D Physics · ENet · `ProtocolMeta.PROTOCOL_VERSION = 3` + SHA-256 `manifest_hash` |

---

## Section A — Verified IST Codebase State (Baseline: Steps A–F)

### A.1 What Actually Exists in Code Today

- **Step A · Join, Handshake & Diagnostics:** Headless Linux dedicated server (`--server`), `Blue`/`Red` teams, FPS infantry movement (`PlayerMotor`), manual respawn (`K`), team switch (`F2`), on-screen Build-ID watermark, one-key `F8` diagnostic zip (`info.json` + team-filtered `client_events.log` + `server_events.log`), protocol mismatch rejection (`PROTOCOL_VERSION = 2`), clean reconnect without ghost players.
- **Step B · Commander Seat & Team-Private Orders:** Commander toggle (`C`) near the static map CV placeholder, top-down RTS camera, right-click 3D team waypoint (strictly private to own-team peers), plain-English refusals (`OrderRules`), `RequestLedger` duplicate-packet idempotency, per-peer `RateLimiter` buckets, and `"Waypoint reached"` arrival notices.
- **Step C · Kinematic Raycast Tank:** Deterministic skid-steer `TankDriveModel` (`15.5 m/s` top speed, `11.5 m/s²` accel), 4-corner raycast `TankSuspension` hull pitch/roll, enter/exit (`E`), persistent mouse-sensitivity slider in `Esc` menu, and Stage-1 server-authoritative snapshot interpolation (`30 Hz` server tick, `15 Hz` binary snapshots, `120 ms` client buffer, zero client prediction).
- **Step D · Resource Nodes & Refinery Economy:** 4 neutral Resource Nodes on `maps/greybox_01/greybox_01.tscn` (2 home + 2 contested flank), team-private resource ledger (`150` starting res), Commander Refinery blueprint placement (`[2]`, `100 res`) with snapping green/red ghost, infantry construction (`LMB` or `F` -> `BUTTON_BUILD`), zero income while unbuilt, solid collider on completion, and `+50 res` every `3.0 s` (`90` ticks at 30 Hz).
- **Step E · Rotatable Vehicle Factory:** Commander Factory blueprint placement (`[3]`, `R` rotates 45°, `300 res`) with live exit-lane ghost, server-authoritative OBB overlap, keep-out radius, ground-flatness, and physics obstacle clearance checks (`BuildRules`).
- **Step F · Idempotent Tank Purchase & Rollout:** Infantry standing clear of the spawn bay beside a completed own-team Factory press `B` (`200 res`) to spawn a tank facing out the exit lane; `RequestLedger` prevents double-charge/double-spawn on packet retry, concurrent buys serialize atomically, and blocked bays/exit lanes refuse in plain English.

### A.2 File Size Inventory & God-Class Risk Audit (`65` GDScript Files)

Total repository scripts: **65 `.gd` files**, **4 `defs/*.json` files**, **2 Python integration harnesses**, **1 Python architecture gate + self-tests**, **3 shell scripts**.

| File | Lines | Current Role & Architectural Assessment |
|---|---:|---|
| `src/client/client_game.gd` | **985** | **Acute God-Class Risk (Stage 1C target).** Switched to `ActionOwner.Mode` in Stage 1B (`-7` lines); still bundles ENet client + local server spawning, raw keyboard/mouse handling (`10` raw input sites), 4 camera modes, placement ghost raycasts, HUD string formatting, `F8` bug export, and bot hooks. **Decompose across Stages 1C–2.** |
| `src/client/playtest2_bot.gd` | **525** | Headless client E2E test bot for Steps D–F (Commander, Engineer, 2 concurrent Buyers, Red Spy). |
| `src/client/bot_brain.gd` | **359** | Headless client E2E test bot for Steps A–C (Commander, Driver reconnect/rollout, Red Spy). |
| `src/rules/action_owner.gd` | **343** | Central `ActionOwner` (`Mode`, `SeatContext`, atomic transitions, full capability matrix, plain-English refusals; `owner_conflicts=0`, `role_chains=0`). |
| `src/rules/build_rules.gd` | **333** | Pure building/economy/purchase validation backed by `GameDefs` + `TickConfig`. |
| `src/client/hud.gd` | **284** | Procedural HUD + `WaypointIndicator` + Commander bar + pause menu. Keep new UI screens (Tank Customizer, Minimap, Tech Tree, Squads) in separate sub-panel classes. |
| `tools/build_greybox_map.gd` | **248** | Procedural generator for `maps/greybox_01/greybox_01.tscn` (currently bakes static CV placeholder boxes at `lines 99–105`). |
| `src/client/visual_factory.gd` | **233** | Shared cached greybox meshes/materials for players, tanks, buildings, blueprints, ghosts, and waypoints. |
| `src/server/*` (13 files) | **11–204** | Acyclic flat server architecture landed in Stage 1B: slim `server_game.gd` (`109`), `server_state.gd` (`204`), 7 flat tick phases (`server_tick_inputs` .. `server_tick_snapshots`, `11–163`), `server_seats.gd` (`106`), `server_session.gd` (`132`), `server_commands.gd` (`143`), `server_build_commands.gd` (`186`). Zero `_physics_process` outside `server_game.gd`. |
| `src/defs/*` (6 files) | **21–193** | Schema-validated `GameDefs` registry (`def_schema.gd`, `economy_def.gd`, `building_defs.gd`, `vehicle_defs.gd`, `infantry_def.gd`, `game_defs.gd`) + canonical SHA-256 `manifest_hash`. |
| `src/client/world_view.gd` | **182** | Central visual renderer for interpolated players/vehicles and synced buildings (currently labels enemy blueprints openly at `lines 129–130`). |
| `src/net/net_bridge.gd` | **165** | Sole `@rpc` node (`ENet` channels `0`, `1`, `2`). Clean boundary — carries `manifest_hash` in `_rpc_hello`/`_rpc_welcome`; extend in Stage 2 for `InputCommand` and `Ed25519` challenge. |
| `src/client/join_menu.gd` | **158** | Join screen (`line 48` still displays static Playtest 1 subtitle text; update during UI touch). |
| `src/net/snapshot_codec.gd` | **143** | Fixed-width binary player (`26 B`) & vehicle (`35 B`) snapshot encoder/decoder (no `enter_view`/`leave_view` flags yet). |
| `src/net/snapshot_buffer.gd` | **108** | Client interpolation clock & buffer (`120 ms` delay, no `enter_view` snap handling yet). |
| *Remaining 33 `.gd` files* | **9–198** | Compact, focused `core/`, `sim/`, `rules/`, `world/`, and `tests/` scripts (incl. `test_action_owner.gd`, `198`). |

### A.3 Tick-Rate & Clock Migration Status

All **20** legacy per-tick / `30 Hz` couplings across GDScript (`server_game.gd`, `client_game.gd`, `net_protocol.gd`, `snapshot_codec.gd`, `build_rules.gd`, `tank_suspension.gd`, `test_sim.gd`, `test_snapshot_buffer.gd`) were resolved in **Stage 1A** via `src/core/tick_config.gd` (`TickConfig.seconds_to_ticks`, `TickConfig.ticks_to_seconds`, `TickConfig.exp_alpha`) and `defs/*.json` (`tick_couplings = 0`).

Remaining intentional `30 Hz / 15 Hz` Stage-1 baseline settings scheduled for **Stage 2**:
- `project.godot:35` (`common/physics_ticks_per_second=30`) & `src/core/tick_config.gd` (`SIM_TICK_HZ = 30`, `SNAPSHOT_HZ = 15`) -> upgrade to `60 Hz / 30 Hz` in **Stage 2**.
- `src/net/net_protocol.gd` (`INTERP_DELAY_SEC = 0.12`) -> lower to `~0.055–0.060 s` for remote entities + `0 ms` local prediction in **Stage 2**.
- `src/client/client_game.gd` (`_input_seq` without prediction) -> upgrade to `InputCommand(tick)` prediction + sub-tick render interpolation in **Stage 2**.

### A.4 Other Structural Gaps Identified in IST Code

- **Client Input & Camera Monolith:** Server role flags and all `6` copied guard chains were eliminated via `ActionOwner` in **Stage 1B** (`role_chains=0`, `owner_conflicts=0`); `ClientGame` still carries `10` raw input sites plus camera/ghost logic -> decompose into `ClientInput`, camera rig, and ghost controller in **Stage 1C**.
- **Unfiltered World Broadcasts (Maphack Exposure):** `ServerTickSnapshots.broadcast_snapshots()` and `broadcast_buildings()` (`src/server/server_tick_snapshots.gd`) currently send all players, vehicles, and enemy blueprints of both teams to all connected peers -> `enter_view`/`leave_view` plumbing built in **Stage 2**, full spotting/relevancy culling armed in **Stage 6** (with close-range/spotted rules).
- **Static Map CV Boxes:** `tools/build_greybox_map.gd:99-105` places immovable box geometry for CVs -> replaced by drivable, armored, vulnerable Command Vehicle entities in **Stage 3**.

### A.5 Current Automated Release Gates & Open Operational Items

| Gate | Command | Verified Result |
|---|---|---|
| Architecture gate self-tests | `python3 -m unittest tests/tools/test_check_architecture.py` | **PASS** (`15` synthetic + baseline tests, armed `ActionOwner` conflict check) |
| Architecture & ratchet gate | `python3 tools/check_architecture.py` | **PASS** (`arch_violations=0`, `owner_conflicts=0`, `cmd_clobbers=0`, `ratchet_breaches=0`; tightened ratchets: `0` layer couplings, `0` tick couplings, `0` role chains, `10` raw input sites, `3` oversized files) |
| Strict typed GDScript static check | `tools/check_scripts.sh` | **PASS** (`65` files, warnings = errors) |
| Unit & rule test suite | `godot --headless --path . -s tests/run_unit_tests.gd` | **PASS** (`42` tests, `0` failures) |
| Unified fast gate | `./tools/dev_quality.sh fast` | **PASS** (`DEV_QUALITY_FAST: PASS`) |
| Playtest 1 ENet multi-process sim (Steps A–C) | `python3 tests/integration/run_playtest1_sim.py` | **PASS** (1 server `--starter-tank` + 3 bot clients) |
| Playtest 2 ENet multi-process sim (Steps D–F) | `python3 tests/integration/run_playtest2_sim.py` | **PASS** (1 default server + 5 bot clients) |
| Unified full release gate | `./tools/dev_quality.sh full` | **PASS** (`DEV_QUALITY_FULL: PASS`) |

**Known Operational / Engine Notes:**
- **Godot `4.7.2` release templates** log a benign `Signal: 'tree_exited', callable: ''` line when `SceneMultiplayer` swaps peers on disconnect/reconnect (editor binary is silent; gameplay and reconnect verified unaffected; allowlisted in `run_playtest1_sim.py` and `run_playtest2_sim.py`).
- **Windows export** (`FrontlineCommand.exe`) verified booting and handshaking under Wine; native Windows feedback pending live Playtest.
- **Open Playtest Bugs:** _None reported yet._

---

## Section B — Binding Flicker-Free Stage Sequence (`Etappe 0A` – `Etappe 6`)

No feature is built on temporary foundations that would have to be torn down later. Refactoring stages and feature stages are strictly separated:

| Stage (`Etappe`) | Scope & Deliverables | Governing Contracts & Exit Gate |
|---|---|---|
| **Stage 0A (`Etappe 0A`)** *(done)* | **Documentation Consolidation & Architecture Constitution:** Read-only IST audit of all 40 `.gd` files; establish 4-pillar docs (`AGENTS.md`, `docs/PROJECT_VISION.md`, `docs/ARCHITECTURE_CONTRACTS.md`, `docs/ROADMAP_STATUS.md`); remove root `STATUS.md` split-brain; align `README.md`, `PLAYTEST_1.md`, `PLAYTEST_2.md`, `HOSTING.md`. | **Gate:** `git diff` touches exclusively `.md` files; `check_scripts.sh` (40 files) + `30` unit tests remain 100% green. |
| **Stage 0B (`Etappe 0B`)** *(done)* | **Knowledge Graph & Automated Architecture Gates:** Initialize persistent `Graphify` graph (`graphify-out/`) for docs/tools/CI; implement `tools/check_architecture.py` + `tools/architecture_ratchet.json` (exact GDScript `--deps` scanner, one-way layer imports, zero `server` <-> `client` cross-imports, sole `@rpc` in `NetBridge`, zero unauthorized `_process`/`_physics_process`, input/ActionOwner discipline, line-count & tick-coupling ratchets, `--ratchet-check`); self-tests (`tests/tools/test_check_architecture.py`); unified `tools/dev_quality.sh` (`fast` / `full`) + GitHub CI wiring. **Zero gameplay code touched.** | **Gate:** Contracts 1, 3, 5 · `tools/dev_quality.sh full` green; 14 synthetic + baseline tests verify every violation class is caught. |
| **Stage 1A (`Etappe 1A`)** *(done)* | **Layer Decoupling, `TickConfig` & Externalized `defs/`:** Extract `TeamIds` + `ProtocolMeta` into `src/core/` (`layer_couplings: 5 -> 0`); introduce `src/core/tick_config.gd` + `delta`-invariant `TankSuspension` smoothing (`tick_couplings: 20 -> 0`); externalize economy/building/vehicle/infantry values into schema-validated `defs/*.json` + `src/defs/` with canonical SHA-256 `manifest_hash` handshake (`PROTOCOL_VERSION = 3`, `defs/*.json` packaged in `export_presets.cfg`); shrink `build_rules.gd` to `333` lines. **Zero gameplay change.** | **Gate:** Contracts 1, 3, 7 · `layer_couplings=0`, `tick_couplings=0`, `build_rules.gd <= 350`; `test_tick_config.gd` + `test_game_defs.gd` + Playtest 1 & 2 ENet sims pass unchanged; `dev_quality.sh full` green. |
| **Stage 1B (`Etappe 1B`)** *(done)* | **Central `ActionOwner` & Flat Server Tick Phases:** Introduced pure `ActionOwner` (`src/rules/action_owner.gd`, 8 exclusive modes, atomic `SeatContext` transitions, full capability matrix + plain-English refusals; `owner_conflicts=0`, `role_chains: 6 -> 0`); cut `server_game.gd` (`1,123 -> 109` lines) into `ServerState`, 7 flat tick phases (`server_tick_inputs` .. `server_tick_snapshots`), `ServerSeats`, `ServerSession`, `ServerCommands`, and `ServerBuildCommands` (acyclic DAG, every file `<= 204` lines); switched `ClientGame`/bots to `ActionOwner.Mode`. **Zero gameplay change.** | **Gate:** Contracts 1, 2 · `server_game.gd = 109` lines (`<= 350`), `role_chains=0`, `owner_conflicts=0`; `test_action_owner.gd` (`42` unit tests total) + Playtest 1 & 2 ENet sims pass unchanged; `dev_quality.sh full` green. |
| **Stage 1C (`Etappe 1C`)** | **Client Input, Camera & Ghost Decomposition:** Decompose `src/client/client_game.gd` (`985 -> < 350` lines) into `ClientInput` (`raw_input_sites: 10 -> 0`), camera controller rig, placement ghost controller, and HUD formatting helpers; trim legacy bot harnesses under ratchet limits. **Zero gameplay change.** | **Gate:** Contracts 1, 2 · `client_game.gd < 350` lines, `raw_input_sites=0`, `cmd_clobbers=0`; Playtest 1 & 2 ENet sims pass unchanged; `dev_quality.sh full` green. |
| **Stage 2 (`Etappe 2`)** | **Stage-2 Netcode & Three-Clock Upgrade (`60 / 30 / High-FPS`):** Switch simulation to **`60 Hz`** and snapshots to **`30 Hz`** (`~55–60 ms` remote interp); implement deterministic `InputCommand(tick, owner_mode, move_axes, aim_angles, action_mask)` stream with 3-command redundancy; Client-Side Prediction & Server Reconciliation for both on-foot infantry and driven vehicles; sub-tick render interpolation for uncapped **`160–700+ FPS`** + instant mouse crosshair; `SnapshotBuffer` `enter_view` / `leave_view` snap plumbing; server 64-tick Transform History ringbuffer; local `Ed25519` handshake identity (`user://identity.key`) & anomaly counters. | **Gate:** Contracts 3, 4, 5 · Automated reconciliation, artificial-latency/packet-loss, `enter_view` non-lerp, and monotonic-tick tests pass; `dev_quality.sh full` green. |
| **Stage 3 (`Etappe 3`)** | **Combat Core, 4-Side Armor, Heat & Drivable CV:** Infantry rifle with server-authoritative spread and **`<= 200 ms` lag-compensated** hitscan + server LOS check; tank turret/barrel with physical traverse inertia + `WeaponHeat` cooling/overheat lock; `ArmorPlates[FRONT, LEFT, RIGHT, REAR]` + `HullHP` + damage/resistance matrix from `defs/`; replace static map CV boxes with **drivable & destructible Command Vehicles** hosting the `COMMANDER_RTS` seat. | **Gate:** Contracts 4, 5, 6, 7 · Unit & ENet integration tests verify quadrant armor stripping -> hull damage, `200 ms` rewind cap, turret heat lockout, and driving/destroying the enemy CV; `dev_quality.sh full` green. |
| **Stage 4 (`Etappe 4`)** | **Complete Match Loop & Residue-Free Multi-Round Reset:** Energy-based Engineer universal tool (`INFANTRY_TOOL`: construct blueprints, repair buildings, restore individual directional vehicle armor plates, deconstruct enemy structures); Barracks forward spawns; team ticket pool & bleed rules; dual victory condition (tickets == `0` **or** CV destruction); 100% residue-free in-place `reset_round()` without server restart. | **Gate:** Contracts 2, 6 · Multi-round ENet integration test completes Round 1 -> `reset_round()` -> Round 2 with zero leaked nodes, zero leftover funds/buildings, and identical winner state on all clients; ready for **live Playtest 3**. |
| **Stage 5 (`Etappe 5`)** | **Server-Side `InputCommand` Fill-Bots & 32-Slot Performance Gate:** Server-side fill-bots (`src/server/bots/`: Infantry, Engineer, Tank Driver/Gunner, and Emergency Bot-Commander) operating strictly via `InputCommand` / `Action` intents without fog-of-war cheats; staggered bot perception ticks; automated **32-slot stress & benchmark gate**. | **Gate:** Contracts 3, 5, 7 · 32 active slots (bots + headless clients) hold 60-Hz server tick **`p95 < 5.0 ms`** over full match + round reset; zero direct-state bot mutations verified by `check_architecture.py`. |
| **Stage 6 (`Etappe 6`)** | **Tactical Depth & Full Zero-Trust Culling:** Tactical Minimap & 3D spotting; Fog-of-War with **armed per-team/per-client Snapshot & Building Relevancy Culling** (unspotted enemy CVs/blueprints/vehicles never sent over wire); all 4 infantry classes (Scout, Rifleman, Grenadier, Engineer); Squads & class-based leader abilities; Radar & streamlined 3-branch research tree; `WeightBudget`-validated **Tank Customizer UI**; compact admin match replay recorder. | **Gate:** Contracts 2, 5, 6, 7 · Spy-client packet audit proves zero wire leakage of unspotted enemy CV/buildings; legal custom tank loadouts diverge measurably in combat; `defs/` ready for automated **Astro Starlight** community portal & V1.0 art/lore pass. |

---

## Decisions Log

| Date | Decision | Rationale |
|---|---|---|
| `2026-11-22` | Neutral prototype title `frontline-command-proto`; Apache-2.0 code, CC BY 4.0 original assets | Clean-room IP safety; zero protected branding in repo |
| `2026-11-22` | Kinematic `CharacterBody3D` tank (skid sphere + raised hull) + 4-ray `TankSuspension` | Deterministic, desync-free vehicle physics suitable for shared Stage-2 client prediction |
| `2026-11-22` | Single RPC node (`NetBridge`) + `RequestLedger` idempotency + per-peer `RateLimiter` | Clean transport boundary; duplicate packets never double-charge or double-spawn |
| `2026-11-22` | Reproducible native Godot map (`tools/build_greybox_map.gd` -> `greybox_01.tscn`) with scriptless `Markers` | Zero map-script coupling; editable directly in Godot editor |
| `2026-12-13` | `PROTOCOL_VERSION = 2`: pure `BuildRules` for Refinery/Factory placement, OBB exit-lane checks & tank buying; snappier `TankDriveModel` (`15.5 m/s`) + persistent mouse sensitivity slider | Completed Steps D–F baseline (`40` `.gd` files, `30` unit tests, Playtest 1 & 2 ENet sims green) |
| `2026-12-13` | **Stage 0A Architectural Realignment:** Retired old `30 Hz` target, old `Steps G–H` order, and root `STATUS.md`; locked in 4-pillar docs (`AGENTS.md`, `PROJECT_VISION.md`, `ARCHITECTURE_CONTRACTS.md`, `ROADMAP_STATUS.md`) | Prevents god-class sprawl and throwaway combat code by landing `ActionOwner`, `defs/`, `60/30/High-FPS` Stage-2 prediction, and Zero-Trust culling plumbing *before* combat, drivable CV, match reset, and bots |
| `2026-12-13` | **Stage 0B Automated Gates & Dual-Graph Tooling:** Paired `Graphify` (`graphify-out/` for docs, CI, and Python/Bash tooling) with `tools/check_architecture.py --deps` + `tools/architecture_ratchet.json` + `tools/dev_quality.sh` | Verified empirically that `graphify` CLI v0.9.127 has no `.gd` AST extractor (40 `.gd` files unclassified); pairing Graphify with a zero-dependency Python GDScript dependency scanner and hard ratchet gate guarantees 100% `preload("res://...")`/`class_name` accuracy and blocks regressions before Stage 1 refactoring |
| `2026-12-13` | **Stage 1A Core Decoupling, `TickConfig` & `defs/` (`PROTOCOL_VERSION = 3`):** Added `TeamIds`, `ProtocolMeta`, `TickConfig`, `defs/*.json`, `src/defs/*`, and `manifest_hash` handshake check (`e3a27ff0f6df...`) while keeping `30 Hz / 15 Hz` invariant | Eliminates all `5` layer couplings and all `20` tick-rate couplings, shrinks `build_rules.gd` below `350` lines (`333`), prepares Contract 6/7 chassis/armor/HP fields in pure JSON, and locks `defs/*.json` parity between server and clients before splitting `server_game.gd` / `client_game.gd` in Stages 1B–1C |
| `2026-12-13` | **Stage 1B Central `ActionOwner` & Acyclic Server Phase Split:** Added `src/rules/action_owner.gd` + `tests/unit/test_action_owner.gd`, migrated `ClientGame`/bots off competing `enum Mode`, and split `server_game.gd` (`1,123 -> 109` lines) into `ServerState`, 7 flat tick phases, `ServerSeats`, `ServerSession`, `ServerCommands`, and `ServerBuildCommands` | Arms `owner_conflicts=0` across the entire repo, permanently zeroes `legacy_role_chains` (`6 -> 0`), establishes the final 7-phase server tick pipeline (with Stage-3 combat and Stage-4 round hooks) in a cycle-free DAG with zero gameplay change |
