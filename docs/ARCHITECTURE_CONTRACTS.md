# Architecture Contracts — Technical Interface Specification

Binding technical contracts across all simulation, networking, security, combat, and data layers. These contracts exist so every stage (`Etappe 0B`–`Etappe 6`, see [`docs/ROADMAP_STATUS.md`](ROADMAP_STATUS.md)) builds directly onto final interfaces without throwaway prototypes or god-class band-aids.

---

## Contract 1 — Layer Hierarchy & Flat Server Tick Phases

### 1.1 Strict One-Way Layer Graph

Enforced mechanically by `tools/check_architecture.py` (from Stage 0B onward):

```text
src/core/  ->  src/defs/  ->  src/rules/ & src/sim/ (+ src/world/)  ->  src/net/  ->  src/server/ | src/client/
```

| Layer | Permitted Imports | Responsibility | Forbidden |
|---|---|---|---|
| `src/core/` | Godot built-ins only | `tick_config.gd`, `event_log.gd`, `frame_stats.gd`, `launch_args.gd`, `build_info.gd` | Any import from higher layers |
| `src/defs/` | `core` | Declarative unit/weapon/chassis/building/tech records, schema validator, `manifest_hash` | Scene nodes, physics bodies, `net`, `server`, `client` |
| `src/rules/` | `core`, `defs`, `world` | Pure validation & state rules (`action_owner.gd`, `order_rules.gd`, `build_rules.gd`, `combat_rules.gd`, `teams.gd`) returning plain-English refusal reasons | `net`, `server`, `client`, `Node` trees |
| `src/sim/` | `core`, `defs`, `rules` | Deterministic shared movement, suspension, turret traverse, projectile, and body builders (`player_motor.gd`, `tank_drive_model.gd`, `tank_suspension.gd`, `body_factory.gd`) | RPCs, HUD, rendering, `server`/`client` state |
| `src/world/` | `core` | Pure map marker & bounds extraction (`map_info.gd`) from scriptless `.tscn` maps | Game rules, RPCs |
| `src/net/` | `core`, `defs`, `rules`, `sim` | `net_protocol.gd`, binary codecs, `snapshot_buffer.gd`, `rate_limiter.gd`, `request_ledger.gd`, and `net_bridge.gd` (sole `@rpc` node) | Direct `server` or `client` imports |
| `src/server/` | `core`, `defs`, `rules`, `sim`, `world`, `net` | Authoritative server orchestrator, flat tick phases, transform history, relevancy filter, server fill-bots | Any import from `src/client/*` |
| `src/client/` | `core`, `defs`, `rules`, `sim`, `world`, `net` | Client orchestrator, local prediction/reconciliation, cameras, `world_view.gd`, modular HUD panels, `F8` bug bundle | Any import from `src/server/*` |

### 1.2 Server Decomposition Into Orchestrator + 7 Flat Tick Phases

`src/server/server_game.gd` is cut into a slim lifecycle/ENet orchestrator (`< 350` lines) holding a flat `ServerWorldState` struct and stepping **seven deterministic phase modules** (`src/server/phases/`) in fixed order every 60-Hz simulation tick:

1. **`tick_inputs.gd`** — Drain and validate incoming client `InputCommand` packets (monotonic tick & bounds checks) and numbered `Action` intents (`RequestLedger` idempotency + `RateLimiter` buckets + `ActionOwner` transitions); merge `InputCommand` outputs from server-side fill-bots.
2. **`tick_movement.gd`** — Step all alive on-foot infantry bodies (`ActionOwner` in `INFANTRY_*`) using `PlayerMotor` + `move_and_slide()`; handle world-floor kill plane; append infantry OBBs to the server Transform History ringbuffer.
3. **`tick_vehicles.gd`** — Step all active vehicle bodies (Jeep, APC, Medium/Heavy Tank, and **drivable Command Vehicles**) via `TankDriveModel` + `delta`-invariant `TankSuspension`, advance turret/barrel angles toward gunner/driver aim at chassis traverse limits, update seated occupant world positions, and record vehicle OBBs into Transform History.
4. **`tick_combat.gd`** — Advance weapon cooldowns and `WeaponHeat` cooling/overheat locks; resolve lag-compensated hitscan traces (rewound up to `200 ms`) and step active ballistic projectiles in flat arrays; apply quadrant `ArmorPlates` -> `HullHP` damage and emit kill/destruction events.
5. **`tick_economy_build.gd`** — Step Engineer universal-tool energy regeneration/consumption (blueprint construction, structure repair, per-quadrant vehicle armor plate repair, enemy deconstruction) and credit periodic Refinery resource payouts.
6. **`tick_match_state.gd`** — Process respawn timers, spawn point validation (base, Barracks, APC), waypoint arrival checks, ticket bleed, dual victory conditions (tickets == `0` or enemy CV destroyed), and trigger residue-free `reset_round()` transitions.
7. **`tick_snapshots.gd`** — Update staggered team spotting/relevancy sets, encode per-team/per-client filtered **30-Hz** entity snapshots (with `enter_view` / `leave_view` transitions), flush dirty reliable state deltas, and drop timed-out pending peers.

**Client Symmetry Rule:** `src/client/client_game.gd` and `src/client/hud.gd` follow the same anti-god-class discipline — local prediction/reconciliation, camera controllers, placement ghosts, and new UI screens (Tank Customizer, Minimap, Tech Tree, Squads) live in dedicated `src/client/` sub-modules rather than growing `client_game.gd` or `hud.gd`.

---

## Contract 2 — Central `ActionOwner` & Seat Context

### 2.1 Exclusive Ownership State Model (`src/rules/action_owner.gd`)

Every player on both server and client holds an explicit `SeatContext` (`mode: ActionOwner.Mode`, `vehicle_id: int`, `seat_index: int`, `active_slot: int`). Input routing and server validation consult `ActionOwner` as the **single source of truth**:

| `ActionOwner.Mode` | Movement / Axes Target | Mouse / Aim Target | Primary / Secondary Actions |
|---|---|---|---|
| `INFANTRY_WEAPON` | On-foot `PlayerMotor` (`WASD` + jump) | Instant FPS camera + weapon aim | Fire equipped weapon, reload, enter vehicle (`E`), take CV RTS seat (`C`) |
| `INFANTRY_TOOL` | On-foot `PlayerMotor` (`WASD` + jump) | Instant FPS camera + tool ray | Engineer universal tool (build / repair building / repair armor plate / deconstruct) |
| `VEHICLE_DRIVER` | Chassis throttle & steering (`TankDriveModel`) | 3rd-person / driver view + hull/coax aim | Driver weapon (if defined on chassis), switch seat, exit vehicle (`E`) |
| `VEHICLE_GUNNER` | None (chassis driven by driver) | Instant crosshair; turret/barrel tracks with inertia | Fire turret weapon groups (subject to `WeaponHeat`), switch seat, exit (`E`) |
| `VEHICLE_PASSENGER` | None | Free passenger look | Switch seat, exit (`E`) |
| `COMMANDER_RTS` | Local RTS camera pan (`WASD`) & rotate (`Q`/`E`) | RTS ground/unit cursor & placement ghost | Place waypoints, place structure blueprints, select research, issue tactical orders, leave RTS seat (`C`) |
| `MENU_LOCKED` | Suppressed (emits zeroed `move_axes`) | UI cursor (`MOUSE_MODE_VISIBLE`) | Modal UI only (Esc menu, Tank Customizer, Spawn/Class selector); zero world actions |

*(Dead / awaiting-respawn state is gated explicitly by `alive == false` before `ActionOwner` dispatches any world movement, tool, or weapon input.)*

### 2.2 Hard Ownership Invariants

- **`owner_conflicts == 0`:** Every physical input event and `InputCommand` bit belongs to **at most one** active subsystem per tick. Clicking in `COMMANDER_RTS` or `MENU_LOCKED` can never simultaneously trigger `BUTTON_BUILD` or weapon fire.
- **`cmd_clobbers == 0`:** Switching `ActionOwner.Mode` executes an atomic transition helper that clears latched action bits and edge triggers cleanly at the transition boundary — never via end-of-tick button masking hacks or copied `if not alive or is_commander or vehicle_id != 0` chains.

---

## Contract 3 — Three-Clock Architecture (`60 Hz` / `30 Hz` / Uncapped High-FPS)

### 3.1 Clock 1: Authoritative Simulation at `60 Hz` (`src/core/tick_config.gd`)

- Fixed simulation frequency: **`60 Hz`** (`SIM_DT = 1.0 / 60.0 = 16.6667 ms`, `project.godot` `common/physics_ticks_per_second = 60`).
- **Server CPU Budget:** Tick execution time **`p95 < 5.0 ms`** (`p99 < 8.0 ms`) at 32–64 populated slots + server fill-bots on a single dedicated server core.
- **Time-in-Seconds Law:** All gameplay durations live in seconds (`float`) and convert solely through `TickConfig`:
  - `TickConfig.seconds_to_ticks(sec: float) -> int`
  - `TickConfig.ticks_to_seconds(ticks: int) -> float`
  - `TickConfig.exp_alpha(rate_per_sec: float, dt: float) -> float` (`1.0 - exp(-rate_per_sec * dt)`) — replacing all per-tick `lerpf` smoothing constants.

### 3.2 Clock 2: Network Snapshots at `30 Hz`

- Server emits world snapshots every `SNAPSHOT_STRIDE_TICKS = 2` simulation ticks (**`30 Hz`**, `33.333 ms` interval).
- Remote entity interpolation buffer (`SnapshotBuffer`) targets **`~55–60 ms`** (`INTERP_DELAY_SEC = 0.060`), cutting Stage-1 visual latency (`120 ms`) in half while surviving single-packet jitter cleanly.
- **High-Frequency vs. Rare State Separation:**
  - *Unreliable Sequenced (`ENet channel 2`, 30 Hz):* Binary transforms, velocities, hull tilt, turret/barrel angles, compact state flags, and `enter_view` / `leave_view` visibility markers for relevant dynamic entities only.
  - *Reliable Ordered (`ENet channel 0`, event-driven):* Structure blueprints/completion/damage, economy balances, armor/hull health changes, research state, seat/roster updates, and match/round transitions.

### 3.3 Clock 3: Uncapped Client Rendering (`160–700+ FPS` & `60+ FPS` Low Floor)

- Client rendering runs uncapped (`run/max_fps = 0`, optional user frame cap / VSync toggle in settings).
- **Zero 60-Hz Micro-Stutter on High-Refresh Displays:**
  1. Raw `InputEventMouseMotion` updates the local camera/crosshair angles immediately on the render frame (`0 ms` look latency).
  2. Locally predicted entities (local infantry body and locally driven vehicle) store `prev_sim_transform` and `curr_sim_transform` on each 60-Hz physics step and render at `prev_sim_transform.interpolate_with(curr_sim_transform, Engine.get_physics_interpolation_fraction())` on every rendered frame (`160–700+ FPS`).
  3. Remote entities sample smoothly at continuous `render_time()` from `SnapshotBuffer`.

---

## Contract 4 — Stage-2 Netcode (Prediction, Reconciliation & Lag Compensation)

### 4.1 Deterministic `InputCommand` Wire Stream (`ENet channel 1`)

Every 60-Hz client physics tick produces one `InputCommand`:

| Field | Type | Description |
|---|---|---|
| `tick` | `u32` (`int`) | Client simulation tick (monotonically increasing, synchronized to server lead offset) |
| `owner_mode` | `u8` (`int`) | Active `ActionOwner.Mode` under which the command was generated |
| `move_axes` | `2 x f32` (`Vector2`) | Normalized `[-1..1]` movement (`strafe/forward` on foot, `steer/throttle` in driver seat) |
| `aim_angles` | `2 x f32` (`Vector2`) | `yaw` (`[-PI..PI]`) and `pitch` (`[-1.5..1.5]`) in radians |
| `action_mask` | `u16` (`int`) | Bitmask of active continuous/edge actions (`JUMP`, `FIRE_PRIMARY`, `FIRE_SECONDARY`, `TOOL_USE`, `TOOL_ALT`, `RELOAD`) |

Each unreliable-sequenced input packet packs the current command plus the **last 2 prior commands** (`3` commands total) so single UDP packet loss never drops a movement/fire tick on the server.

### 4.2 Client-Side Prediction & Reconciliation (Infantry & Driven Vehicles)

- **Shared Simulation Code:** Client prediction calls the exact same pure `src/sim/` steppers (`PlayerMotor`, `TankDriveModel`, `TankSuspension`) against local static world/building colliders as the server runs in `tick_movement` / `tick_vehicles`.
- **Reconciliation Loop:**
  1. Client stores `(tick, InputCommand, PredictedState)` in a `128`-tick ringbuffer.
  2. Each 30-Hz server snapshot carries `ack_input_tick` plus the authoritative local player / driven-vehicle state at that tick.
  3. If authoritative vs. predicted error at `ack_input_tick` exceeds threshold (`0.05 m` position or `0.01 rad` yaw), client snaps the physics body to the authoritative state at `ack_input_tick`, replays commands `(ack_input_tick + 1 .. current_client_tick)`, and absorbs the visual delta into an exponentially decaying `visual_error_offset` (`exp_alpha(22.0, render_dt)`) so corrections feel seamless.

### 4.3 Server Transform History Ringbuffer (Lag Compensation)

- Server stores a `64`-tick (`~1.06 s` at 60 Hz) flat ringbuffer of world transforms and OBBs for all alive players and vehicles.
- When validating a hitscan shot from `InputCommand` at `cmd_tick`, the server computes the shooter's target view time, clamps rewind strictly to **`<= 200 ms`** (`<= 12` ticks at 60 Hz), interpolates target OBBs at that historical timestamp, performs the ray/OBB intersection + static world occlusion raycast, and restores current transforms immediately.
- Ballistic tank shells and rockets are not rewound across the whole flight; they spawn server-authoritatively with instant client muzzle/tracer prediction.

---

## Contract 5 — Open-Source Zero-Trust Anti-Cheat

Because every line of client GDScript is open source (`Apache-2.0`), the server assumes **zero trust** in client binaries:

1. **Pure Input Authority & Server-Owned Spread:**
   - Clients never transmit coordinates, velocity, hit confirmations, damage amounts, resource changes, or spread vectors.
   - Weapon recoil/spread cones are rolled exclusively on the server via a per-peer server-seeded RNG (`Client` predicts visual tracer direction cosmetically using synced public seed rules only where non-exploitable, or displays authoritative impact decals). Speedhacks, fire-rate cheats, and no-spread hacks fail by construction.
2. **Per-Team / Per-Client Relevancy Culling (Anti-Maphack & Anti-CV-Snipe):**
   - Server replaces global shared snapshot/building broadcasts with **per-team + per-client filtered visibility sets**:
     - Friendly entities and buildings are always included for own-team peers.
     - **Enemy buildings (especially unbuilt blueprints), enemy Command Vehicles, and distant enemy vehicles/infantry** are transmitted **only** when spotted by own-team line-of-sight, active sensors/Radar rules, or within a tight close-proximity audio/combat radius (`e.g. 25 m` infantry / `45 m` loud vehicle engine) of the recipient player.
   - **`SnapshotBuffer` `enter_view` / `leave_view` Contract:**
     - Snapshots encode explicit entity presence/entry flags. When an entity enters (or re-enters) a client's relevancy set (`enter_view`), `SnapshotBuffer` and `WorldView` **snap immediately** to the new authoritative transform — never lerping from a stale old coordinate across the map.
     - When an entity leaves relevancy (`leave_view`), its live 3D actor is immediately hidden/despawned (never left drifting), while optional last-known tactical icons decay cleanly on the minimap.
3. **Bounded `200 ms` Lag-Comp, Monotonic Ticks & Server LOS:**
   - Server enforces strictly monotonic `InputCommand.tick` within `[server_tick - 15 .. server_tick + 4]`; out-of-window or duplicate ticks are dropped.
   - Lag-compensation rewind is hard-capped at **`200 ms`** so artificial-lag ("backtrack") cheats cannot shoot players long after they reach cover.
   - Every hitscan shot, Engineer tool beam, seat entry, and purchase checks unobstructed server-side distance and line-of-sight.
4. **Anomaly Telemetry, Compact Admin Replay & Local `Ed25519` Identity:**
   - Invalid tick bursts, NaN/Inf payloads, rate-limit floods, and impossible intent attempts increment per-peer anomaly counters logged under `ANOMALY` in `EventLog` (auto-disconnecting abusive peers above threshold).
   - Dedicated servers can record compact binary snapshot + event streams (`user://replays/`) so community admins can inspect match replays without heavy video capture.
   - **Account-Free Persistent Moderation (`Ed25519`):** Clients auto-generate a local `Ed25519` keypair stored at `user://identity.key` on first launch and sign a random server nonce during the join handshake (`Crypto` / Godot crypto primitives). Servers log and moderate players by their public-key SHA-256 fingerprint (`kick`/`ban`/admin lists, vote-eject tracking) — providing durable community moderation with **zero central master account or login server**.

---

## Contract 6 — Combat, 4-Side Armor, Weapon Heat, Drivable CV & Multi-Round Reset

### 6.1 Directional Armor, Hull HP, Heat & Weight Budget

Every combat vehicle (including the Command Vehicle) implements this exact authoritative state model from the first combat commit (Stage 3):

- **`ArmorPlates[4]` (`FRONT = 0`, `LEFT = 1`, `RIGHT = 2`, `REAR = 3`):**
  - Impact angle in the target hull's local XZ frame (`-Z` = Front) selects the struck quadrant (`±45°` cones).
  - Each quadrant holds `plate_count: int`, `max_hp: float`, and `hp: float`. Incoming post-resistance damage depletes `ArmorPlates[quadrant].hp` first; any overflow damage passes straight into `HullHP`.
- **`HullHP`:** Structural core hitpoints (`hull_hp` / `max_hull_hp`). When `hull_hp <= 0.0`, the vehicle is destroyed (ejecting/killing occupants and spawning a short-lived wreck event).
- **`WeaponHeat`:** Each mounted vehicle weapon tracks `heat: float` (`0.0 .. max_heat`), `heat_per_shot: float`, `cooling_per_sec: float`, `overheated: bool`, and `recover_heat: float`. Overheated weapons lock firing until cooled below `recover_heat`.
- **`WeightBudget`:** `chassis.base_weight + engine.weight + total_armor_weight + total_weapon_weight <= chassis.max_weight`. Server `BUY_VEHICLE` rejects overweight, invalid-slot, unresearched, or unaffordable loadouts with plain-English explanations.
- **Damage vs. Resistance Matrix:** Every damage source carries a `DamageClass` (`SMALL_ARMS`, `HEAVY_MG`, `KINETIC_AP`, `EXPLOSIVE_AT`, `SIEGE`, `DECONSTRUCT`) resolved against the target's `ResistanceClass` (`INFANTRY`, `LIGHT_ARMOR`, `STANDARD_ARMOR`, `HEAVY_ARMOR`, `VEHICLE_HULL`, `BUILDING`, `COMMAND_VEHICLE`) via data table lookup in `defs/`.

### 6.2 Drivable Command Vehicle (CV)

- Each team starts every round with one authoritative **drivable Command Vehicle** entity (`ServerVehicle` with `chassis_id = &"command_vehicle"`): heavy 4-side armor + `HullHP`, driver seat (`VEHICLE_DRIVER`) for repositioning, and Commander station (`COMMANDER_RTS`) accessible by teammates (`C`).
- Static map CV placeholder meshes in `greybox_01` are replaced by CV spawn markers (`CVSpawn_T0`, `CVSpawn_T1`).

### 6.3 Residue-Free Multi-Round Reset (`reset_round()`)

- When a team's tickets hit `0` **or** a team's Command Vehicle reaches `HullHP <= 0.0`, the server enters a brief `POST_ROUND` summary phase (announcing winner + victory cause) and then executes `reset_round()` **in-place without restarting the server process or disconnecting peers**:
  - Frees all vehicle bodies, building bodies, active projectiles, and transient timers.
  - Clears `buildings`, `vehicles`, `waypoints`, Transform History ringbuffers, spotting tables, and per-round counters.
  - Resets `team_resources`, `team_tickets`, and research trees to `defs/` starting values; increments `round_id`.
  - Spawns fresh drivable CVs at `CVSpawn_T*`, resets every connected player's `SeatContext` to `INFANTRY_WEAPON`, respawns all players at home spawns, and broadcasts a clean baseline snapshot + economy + empty building list.

---

## Contract 7 — Data Definitions (`defs/`), `manifest_hash` & Bot Law

### 7.1 Externalized Schema-Validated Definitions (`defs/` + `src/defs/`)

- Zero magic gameplay numbers remain hardcoded inside `rules/`, `sim/`, `server/`, or `client/` once migrated in Stage 1+.
- Declarative definition files under `res://defs/` (`buildings.json`, `vehicles.json`, `weapons.json`, `armor_engines.json`, `classes.json`, `research.json`, `damage_matrix.json`, `match_rules.json`) are loaded once at startup into immutable typed records in `src/defs/def_registry.gd`.
- **`src/defs/schema_validator.gd`** runs identically in unit tests, CI (`dev_quality.sh`), client startup, and dedicated server startup — rejecting missing cross-references, negative costs/weights, cyclic tech prerequisites, or out-of-range angles/rates.
- **`manifest_hash` Join Gate:** `DefRegistry` computes a canonical SHA-256 `manifest_hash` over all loaded definition files. `_rpc_hello` and `_rpc_welcome` verify `protocol_version` **and** `manifest_hash`; clients with modified or outdated `defs/` are rejected before spawning.
- **Astro Starlight Portal Compatibility:** Keep `defs/` strictly pure JSON/data (no embedded GDScript expressions or Godot binary object blobs) so an automated **Astro Starlight** documentation/community portal can ingest `defs/` directly to render always-current unit, weapon, building, and tech tables.

### 7.2 The Bot Law (Fill-Bots Are Pure `InputCommand` Producers)

- Server-side fill-bots (`src/server/bots/`: Infantry, Engineer, Vehicle Driver/Gunner, and Emergency Bot-Commander) operate under two iron rules:
  1. **No State Shortcuts:** A bot may **never** write directly to entity positions, velocities, health, armor, resources, or building progress. Every bot action is emitted strictly as a standard `InputCommand` or numbered `Action` intent fed into `tick_inputs.gd` and validated by `ActionOwner`, `OrderRules`, `BuildRules`, and `CombatRules`.
  2. **No Fog-of-War Cheating:** Bot perception queries only own-team structures, own-team waypoints, and enemies currently inside the team's legitimate spotted/relevancy set (`Contract 5`).
