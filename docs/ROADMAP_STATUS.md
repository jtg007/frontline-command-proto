# Roadmap & Verified Codebase Status

Shared living status ledger for maintainers and coding agents (replaces the former root `STATUS.md`).
**Read this file first at session start; update it last before committing any completed stage (`Etappe`).**

| Field | Current Value |
|---|---|
| **Completed Stage** | **Stage 0B (`Etappe 0B`)** — Graphify knowledge graph, exact GDScript dependency scanner, ratchet architecture gate (`tools/check_architecture.py`) & `tools/dev_quality.sh` |
| **Next Approved Stage** | **Stage 1 (`Etappe 1`)** — Behavior-preserving structural cut (flat server tick phases, `ActionOwner`, `TickConfig`, `defs/` + `manifest_hash`) |
| **Playable Code Baseline** | **Steps A–F (Stage-1 Netcode Prototype)** — `30 Hz` sim / `15 Hz` snapshots / `120 ms` interpolation, economy, building placement, tank buy & rollout |
| **Human Playtest Gate** | **Playtest 2** ready on the Steps A–F build (`docs/PLAYTEST_2.md`, `docs/HOSTING.md`) |
| **Engine & Wire Protocol** | Godot `4.7.2` stable · strictly typed GDScript · Jolt 3D Physics · ENet · `NetProtocol.PROTOCOL_VERSION = 2` |

---

## Section A — Verified IST Codebase State (Baseline: Steps A–F)

### A.1 What Actually Exists in Code Today

- **Step A · Join, Handshake & Diagnostics:** Headless Linux dedicated server (`--server`), `Blue`/`Red` teams, FPS infantry movement (`PlayerMotor`), manual respawn (`K`), team switch (`F2`), on-screen Build-ID watermark, one-key `F8` diagnostic zip (`info.json` + team-filtered `client_events.log` + `server_events.log`), protocol mismatch rejection (`PROTOCOL_VERSION = 2`), clean reconnect without ghost players.
- **Step B · Commander Seat & Team-Private Orders:** Commander toggle (`C`) near the static map CV placeholder, top-down RTS camera, right-click 3D team waypoint (strictly private to own-team peers), plain-English refusals (`OrderRules`), `RequestLedger` duplicate-packet idempotency, per-peer `RateLimiter` buckets, and `"Waypoint reached"` arrival notices.
- **Step C · Kinematic Raycast Tank:** Deterministic skid-steer `TankDriveModel` (`15.5 m/s` top speed, `11.5 m/s²` accel), 4-corner raycast `TankSuspension` hull pitch/roll, enter/exit (`E`), persistent mouse-sensitivity slider in `Esc` menu, and Stage-1 server-authoritative snapshot interpolation (`30 Hz` server tick, `15 Hz` binary snapshots, `120 ms` client buffer, zero client prediction).
- **Step D · Resource Nodes & Refinery Economy:** 4 neutral Resource Nodes on `maps/greybox_01/greybox_01.tscn` (2 home + 2 contested flank), team-private resource ledger (`150` starting res), Commander Refinery blueprint placement (`[2]`, `100 res`) with snapping green/red ghost, infantry construction (`LMB` or `F` -> `BUTTON_BUILD`), zero income while unbuilt, solid collider on completion, and `+50 res` every `3.0 s` (`90` ticks at 30 Hz).
- **Step E · Rotatable Vehicle Factory:** Commander Factory blueprint placement (`[3]`, `R` rotates 45°, `300 res`) with live exit-lane ghost, server-authoritative OBB overlap, keep-out radius, ground-flatness, and physics obstacle clearance checks (`BuildRules`).
- **Step F · Idempotent Tank Purchase & Rollout:** Infantry standing clear of the spawn bay beside a completed own-team Factory press `B` (`200 res`) to spawn a tank facing out the exit lane; `RequestLedger` prevents double-charge/double-spawn on packet retry, concurrent buys serialize atomically, and blocked bays/exit lanes refuse in plain English.

### A.2 File Size Inventory & God-Class Risk Audit (`40` GDScript Files)

Total repository code/test scripts: **40 `.gd` files**, **2 Python integration harnesses**, **3 shell scripts** (`6,627` total lines).

| File | Lines | Current Role & Architectural Assessment |
|---|---:|---|
| `src/server/server_game.gd` | **1,124** | **Acute God-Class Risk.** Bundles ENet lifecycle, auth/hello, rate-limiting, seat toggles, loose player flags, movement, suspension raycasts, building placement/clearance, economy payouts, unfiltered snapshots, `F8` logs, and CI JSON dumps. **Cut into orchestrator + 7 flat tick phases in Stage 1.** |
| `src/client/client_game.gd` | **993** | **Acute God-Class Risk.** Bundles ENet client + local server spawning, mode derivation, raw keyboard/mouse handling, 4 camera modes, placement ghost raycasts, HUD string formatting, `F8` bug export, and bot hooks. **Decompose across Stages 1–2 (`ActionOwner`, predictor, camera rig, ghost controller).** |
| `src/client/playtest2_bot.gd` | **525** | Headless client E2E test bot for Steps D–F (Commander, Engineer, 2 concurrent Buyers, Red Spy). |
| `src/rules/build_rules.gd` | **371** | Pure building/economy/purchase validation; currently embeds hardcoded building/tank constants (`defs/` migration in Stage 1). |
| `src/client/bot_brain.gd` | **359** | Headless client E2E test bot for Steps A–C (Commander, Driver reconnect/rollout, Red Spy). |
| `src/client/hud.gd` | **282** | Procedural HUD + `WaypointIndicator` + Commander bar + pause menu. Keep new UI screens (Tank Customizer, Minimap, Tech Tree, Squads) in separate sub-panel classes. |
| `tools/build_greybox_map.gd` | **248** | Procedural generator for `maps/greybox_01/greybox_01.tscn` (currently bakes static CV placeholder boxes at `lines 99–105`). |
| `src/client/visual_factory.gd` | **231** | Shared cached greybox meshes/materials for players, tanks, buildings, blueprints, ghosts, and waypoints. |
| `src/client/world_view.gd` | **182** | Central visual renderer for interpolated players/vehicles and synced buildings (currently labels enemy blueprints openly at `lines 129–130`). |
| `src/net/net_bridge.gd` | **165** | Sole `@rpc` node (`ENet` channels `0`, `1`, `2`). Clean boundary — extend for Stage-2 `InputCommand`, `manifest_hash`, and `Ed25519` challenge. |
| `src/client/join_menu.gd` | **158** | Join screen (`line 48` still displays static Playtest 1 subtitle text; update during Stage 1/UI touch). |
| `src/net/snapshot_codec.gd` | **143** | Fixed-width binary player (`26 B`) & vehicle (`35 B`) snapshot encoder/decoder (no `enter_view`/`leave_view` flags yet). |
| `src/net/snapshot_buffer.gd` | **108** | Client interpolation clock & buffer (`120 ms` delay, no `enter_view` snap handling yet). |
| *Remaining 27 `.gd` files* | **10–142** | Compact, focused `core/`, `sim/`, `rules/`, `world/`, and `tests/` scripts. |

### A.3 Complete Inventory of Hardcoded `30 Hz` / `15 Hz` / Per-Tick Locations

Every hardcoded tick-rate assumption found during the Stage 0A read-only audit, scheduled for replacement by `src/core/tick_config.gd` (Stage 1) and the `60 Hz / 30 Hz` clock upgrade (Stage 2):

| Location (`File:Line`) | Current IST Constant / Expression | Why It Breaks on `60 Hz` & Target Fix |
|---|---|---|
| `project.godot:35` | `common/physics_ticks_per_second=30` | Engine physics runs at `30 Hz`. Switch to `60` in **Stage 2** once all rules use `TickConfig`. |
| `src/net/net_protocol.gd:13` | `const TICK_RATE: int = 30` | Couples protocol header to `30 Hz`. Delegate to `TickConfig.SIM_HZ` (**Stage 1**, raised to `60` in **Stage 2**). |
| `src/net/net_protocol.gd:14` | `const SNAPSHOT_INTERVAL_TICKS: int = 2` (`15 Hz`) | Move to `TickConfig.SNAPSHOT_STRIDE_TICKS = 2` -> automatically yields **`30 Hz` snapshots** at `60 Hz` sim (**Stage 2**). |
| `src/net/net_protocol.gd:15` | `const INTERP_DELAY_SEC: float = 0.12` (`120 ms`) | Tuned for `15 Hz` snapshots and currently delays even the **local** player. Lower to `~0.055–0.060 s` for remote entities; predict local player/vehicle at `0 ms` (**Stage 2**). |
| `src/net/snapshot_codec.gd:3,54-55` | `15 Hz` docstring & `float(tick) / NetProtocol.TICK_RATE` | Route through `TickConfig.ticks_to_seconds(tick)` (**Stage 1**). |
| `src/rules/build_rules.gd:17,96-97,308-317` | `REFINERY_INTERVAL_TICKS = NetProtocol.TICK_RATE * 3` (`90` ticks) | Move `payout_interval_sec: 3.0` to `defs/buildings.json` and convert via `TickConfig.seconds_to_ticks()` (**Stage 1**). |
| `src/server/server_game.gd:14,986` & `src/client/client_game.gd:558` | `RESPAWN_DELAY_TICKS = NetProtocol.TICK_RATE * 3` + `"respawning in 3 s."` | Move `respawn_delay_sec: 3.0` to `defs/match_rules.json` + `TickConfig.seconds_to_ticks()` (**Stage 1**). |
| `src/server/server_game.gd:15,522` | `WAYPOINT_CHECK_INTERVAL_TICKS: int = 5` | Raw tick count (`6 Hz` at 30 Hz, silently becomes `12 Hz` at 60 Hz). Express as `TickConfig.seconds_to_ticks(0.15)` (**Stage 1**). |
| `src/server/server_game.gd:16,655` | `BUILD_PROGRESS_SYNC_TICKS: int = 3` | Raw tick count (`10 Hz` at 30 Hz, silently becomes `20 Hz` at 60 Hz). Express as `TickConfig.seconds_to_ticks(0.10)` (**Stage 1**). |
| `src/sim/tank_suspension.gd:10` & `src/server/server_game.gd:588-590` | `TankSuspension.SMOOTHING = 0.35` per tick + `lerpf(v.hull_y, ..., 0.5)` per tick | Per-tick lerp factors make suspension twice as stiff at `60 Hz`! Replace with `TickConfig.exp_alpha(rate_per_sec, delta)` (**Stage 1**). |
| `src/client/client_game.gd:304` | `NetProtocol.SNAPSHOT_INTERVAL_TICKS * 6` | Raw `12`-tick gap threshold changes duration across tick rates. Use `TickConfig.seconds_to_ticks(0.40)` (**Stage 1**). |
| `src/client/client_game.gd:479-512` | 30-Hz `_input_seq` without prediction; local camera follows delayed snapshot | Upgrade to `InputCommand(tick)` client prediction + sub-tick `prev/curr` render interpolation for `160–700+ FPS` (**Stage 2**). |
| `tests/unit/test_sim.gd:3,8,22,25,28,34` | `const DT: float = 1.0 / 30.0` & `range(30)` loops | Parameterize via `TickConfig.SIM_DT` and `TickConfig.SIM_HZ` (**Stage 1 / Stage 2**). |
| `tests/unit/test_snapshot_buffer.gd:17-19,29-30,45` | `_snap(30, 0.0)` = `1.0 s`, `(2.0 / 30.0)`, `_snap(300, 0.0)` = `10.0 s` | Compute ticks from `TickConfig.SIM_HZ` and `TickConfig.SNAPSHOT_STRIDE_TICKS` (**Stage 1 / Stage 2**). |

### A.4 Other Structural Gaps Identified in IST Code

- **Scattered Role Flags:** `ServerPlayer` (`alive`, `is_commander`, `vehicle_id`) repeats manual guard chains at `server_game.gd:533, 613, 692, 708, 796, 824`, while `ClientGame` mixes `Mode`, `_cmd_tool`, and `_hud.is_menu_open()` -> unified by `ActionOwner` in **Stage 1**.
- **Unfiltered World Broadcasts (Maphack Exposure):** `_broadcast_snapshots()` (`server_game.gd:834-865`) and `_broadcast_buildings()` (`server_game.gd:1024-1027`) currently send all players, vehicles, and enemy blueprints of both teams to all connected peers -> `enter_view`/`leave_view` plumbing built in **Stage 2**, full spotting/relevancy culling armed in **Stage 6** (with close-range/spotted rules).
- **Static Map CV Boxes:** `tools/build_greybox_map.gd:99-105` places immovable box geometry for CVs -> replaced by drivable, armored, vulnerable Command Vehicle entities in **Stage 3**.

### A.5 Current Automated Release Gates & Open Operational Items

| Gate | Command | Verified Result |
|---|---|---|
| Architecture gate self-tests | `python3 -m unittest tests/tools/test_check_architecture.py` | **PASS** (`14` synthetic + baseline tests) |
| Architecture & ratchet gate | `python3 tools/check_architecture.py` | **PASS** (`arch_violations=0`, `owner_conflicts=0`, `cmd_clobbers=0`, `ratchet_breaches=0`; Etappe-1 legacy ratchets frozen: `5` layer couplings, `6` role chains, `20` tick couplings, `10` raw input sites, `5` oversized files) |
| Strict typed GDScript static check | `tools/check_scripts.sh` | **PASS** (`40` files, warnings = errors) |
| Unit & rule test suite | `godot --headless --path . -s tests/run_unit_tests.gd` | **PASS** (`30` tests, `0` failures) |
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
| **Stage 1 (`Etappe 1`)** | **Behavior-Preserving Structural Cut:** Split `server_game.gd` into slim orchestrator + 7 flat tick-phase modules (`tick_inputs` .. `tick_snapshots`); introduce central `ActionOwner` (`owner_conflicts = 0`, `cmd_clobbers = 0`); introduce `src/core/tick_config.gd` + `delta`-invariant `TankSuspension` smoothing; extract existing economy/building/vehicle/movement constants into schema-validated `defs/` + handshake `manifest_hash`. **Zero gameplay change.** | **Gate:** Contracts 1, 2, 3, 7 · `server_game.gd < 350` lines; `manifest_hash` mismatch test passes; existing Playtest 1 & Playtest 2 ENet sims pass unchanged; `dev_quality.sh full` green. |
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
