# Frontline Command (Prototype) — Free, Open-Source FPS/RTS Hybrid

**100% Free & Open Source (`Apache-2.0` Code · `CC BY 4.0` Original Assets) · Clean-Room Spiritual Successor in the FPS/RTS Combined-Arms Genre**

*(Note: `Frontline Command Proto` is a neutral, lore-free development codename; final game title and original factions will be chosen with the community for V1.0.)*

An RTS Commander managing economy, base construction, and research from a **drivable Command Vehicle**, Engineers racing to construct forward structures and repair directional tank armor under fire, and custom-built vehicles with **4-side armor and weapon heat management** rolling out to break frontlines — built from scratch on **Godot 4.7** (strictly typed GDScript, multi-threaded Jolt 3D physics, ENet dedicated Linux server) for **uncapped 160–700+ FPS** responsiveness on modern PCs and a hard **60+ FPS** baseline on older hardware.

---

## Documentation Architecture (The 4 Binding Pillars)

Start here before contributing code, reviewing pull requests, or running a coding agent:

| Document | Purpose |
|---|---|
| **[`AGENTS.md`](AGENTS.md)** | **Architecture Constitution:** Mandatory clean-room rules, Graphify workflow, zero-band-aid law, one-way layer dependencies, tick-rate independence, and stage gates. |
| **[`docs/PROJECT_VISION.md`](docs/PROJECT_VISION.md)** | **Product & Legal Vision:** Clean-room IP framework, the **6 Mechanical Core Laws** for authentic veteran FPS/RTS feel, V1.0 Core vs. Post-1.0 scope, scalable stylized PBR art, and hardware targets. |
| **[`docs/ARCHITECTURE_CONTRACTS.md`](docs/ARCHITECTURE_CONTRACTS.md)** | **7 Technical Contracts:** Flat server tick phases, central `ActionOwner`, `60 Hz / 30 Hz / High-FPS` three-clock model, Stage-2 prediction & lag-comp, Zero-Trust anti-cheat & relevancy culling, 4-side armor/heat/CV model, and `defs/` + Bot Law. |
| **[`docs/ROADMAP_STATUS.md`](docs/ROADMAP_STATUS.md)** | **Verified IST Status & Roadmap:** Honest audit of the current codebase (`Steps A–F`), known issues, decisions log, and the binding flicker-free stage sequence (**`Etappe 0A` – `Etappe 6`**). |

**Current IST Build Guides (`Steps A–F` Prototype):**
- [`docs/PLAYTEST_2.md`](docs/PLAYTEST_2.md) — Current default build guide (Refinery income, rotatable Vehicle Factory, tank purchase & rollout)
- [`docs/PLAYTEST_1.md`](docs/PLAYTEST_1.md) — Starter-tank slice guide (`--starter-tank`: Commander waypoint & tank driving)
- [`docs/HOSTING.md`](docs/HOSTING.md) — Running the headless Linux dedicated server (`UDP 27515`) on a VPS or UDP tunnel

---

## Current Verified IST Build vs. Upcoming Stages

We ship small, online-playable slices verified by automated multi-process ENet tests instead of disappearing into multi-year offline development:

- **Playable Today (`Steps A–F` Baseline):**
  - Headless Linux dedicated server + Windows/Linux clients over ENet (`PROTOCOL_VERSION = 2`), reconnect handling, and one-key **`F8` diagnostic zip bundles**.
  - Commander seat (`C`), RTS top-down camera, team-private 3D waypoints, `RequestLedger` duplicate-packet idempotency, and per-peer rate limiting.
  - Resource Nodes, Refinery construction & periodic payouts (`+50 res / 3 s`), rotatable Vehicle Factory placement with live exit-lane ghosts and OBB clearance validation, atomic tank buying (`B`), and deterministic skid-steer raycast tank driving (`E`).
  - *Honest IST Note:* The current `Steps A–F` build still runs on **Stage-1 netcode** (`30 Hz` sim / `15 Hz` snapshots / `120 ms` interpolation, static CV placeholder boxes, no combat yet). See [`docs/ROADMAP_STATUS.md`](docs/ROADMAP_STATUS.md) for the exact audit.
- **Next Flicker-Free Stages (`Etappe 0B` – `Etappe 6`):**
  - **`0B`:** `Graphify` knowledge graph + `tools/check_architecture.py` + `tools/dev_quality.sh` (`fast`/`full`).
  - **`1`:** Behavior-preserving structural cut (`server_game.gd` tick phases, central `ActionOwner`, `tick_config.gd`, external `defs/` + `manifest_hash`).
  - **`2`:** Stage-2 netcode & clock upgrade (**`60 Hz` sim / `30 Hz` snapshots**, Client-Side Prediction & Reconciliation for infantry + vehicles, **`160–700+ FPS`** render smoothing, `enter_view`/`leave_view` plumbing, Transform History, `Ed25519` handshake identity).
  - **`3`:** Combat core (`<= 200 ms` lag-comp rifle, turret inertia + `WeaponHeat`, 4-side `ArmorPlates` + `HullHP` + resistances, **drivable & destructible Command Vehicle**).
  - **`4`:** Complete match loop (energy-based Engineer universal tool, Barracks, Tickets + CV-destruction victory, residue-free multi-round reset).
  - **`5`:** Server-side `InputCommand` fill-bots + 32-slot performance gate (`p95 < 5.0 ms`).
  - **`6`:** Tactical depth (Minimap, Spotting/Fog-of-War with armed Zero-Trust Snapshot Culling, 4 classes, Squads, 3-branch research tree, Tank Customizer UI).

---

## Developer Quick Start

Requires **Godot 4.7.x** (`4.7.2` stable pinned in CI) and **Python 3** for multi-process ENet integration tests.

```bash
# Launch interactive client (Menu -> "Host local test server + join" for instant solo test)
godot --path .

# Run headless dedicated server (default Playtest 2 economy mode on UDP 27515)
godot --headless --path . -- --server
# Optional Playtest 1 mode with pre-spawned tanks:
godot --headless --path . -- --server --starter-tank

# Direct-connect a client from CLI
godot --path . -- --connect=127.0.0.1:27515 --name=Ann --team=blue

# Run all automated quality gates (40 GDScript files, 30 unit tests, 2 ENet simulations)
tools/check_scripts.sh
godot --headless --path . -s tests/run_unit_tests.gd
python3 tests/integration/run_playtest1_sim.py
python3 tests/integration/run_playtest2_sim.py

# Package Windows/Linux clients + Linux dedicated server archives into dist/
tools/package.sh --server-address=HOST:PORT
```

---

## Repository Layout

| Path | Contents |
|---|---|
| `src/core/` | Engine-level primitives (`BuildInfo`, `EventLog`, `FrameStats`, `LaunchArgs`; `TickConfig` in Stage 1) |
| `src/rules/` | Pure, transport-free gameplay rules returning plain-English refusal messages (`Teams`, `OrderRules`, `BuildRules`; `ActionOwner` in Stage 1) |
| `src/sim/` | Deterministic movement & collider builders (`PlayerMotor`, `TankDriveModel`, `TankSuspension`, `BodyFactory`) |
| `src/world/` | Scriptless map metadata extraction (`MapInfo` reading `Markers` from `.tscn` scenes) |
| `src/net/` | `NetBridge` (the **only** `@rpc` node), `NetProtocol`, `SnapshotCodec`, `SnapshotBuffer`, `RequestLedger`, `RateLimiter` |
| `src/server/` | Authoritative dedicated server simulation (`ServerGame`, decomposing into flat `phases/` in Stage 1) |
| `src/client/` | Client presentation, cameras, placement ghosts, procedural `Hud`, `JoinMenu`, `WorldView`, `VisualFactory`, `BugReporter` (`F8`), E2E test bots |
| `maps/greybox_01/` | Reproducible native Godot greybox battlefield generated by `tools/build_greybox_map.gd` |
| `tests/` | `30` fast unit tests (`tests/unit/`) + multi-process ENet simulations (`tests/integration/`) |
| `tools/` | Static typing gate (`check_scripts.sh`), map generator, build stamper, release packager (`package.sh`) |

---

## How to Get Involved

| Role | How You Contribute | What You Need |
|---|---|---|
| **Playtester & Hardware Benchmarker** | Join hosted playtests (10–20 min), test on older quad-cores/iGPUs or high-refresh rigs, press **`F8`** on any bug, and share a 1-sentence report + FPS. | Windows or Linux PC; zero account or port-forwarding required. |
| **Genre Veteran & Balance Reviewer** | Critique armor angles, heat curves, research trade-offs, and anti-griefing rules; propose original faction/game names. | FPS/RTS tactical experience and honest feedback. |
| **3D, Texture, UI & Audio Creator** | Author grounded mid-poly vehicles, structures, reusable modular props, trim-sheet PBR textures, crisp HUD icons, or original SFX (`CC BY 4.0`). | Blender, Krita/GIMP/Inkscape, or Audacity. |
| **Mapper & Layout Designer** | Sketch tactical choke points/sightlines now, or sculpt open vehicle terrain and modular cover directly in Godot 4.7. | Pen/Excalidraw or Godot 4.7. |
| **Coder, Reviewer & AI-Assisted Builder** | Implement scoped stages or review PRs under [`AGENTS.md`](AGENTS.md) and [`docs/ARCHITECTURE_CONTRACTS.md`](docs/ARCHITECTURE_CONTRACTS.md). *(Strict Clean-Room Law: never use proprietary Valve/Empires code or assets.)* | Godot 4.7, strictly typed GDScript, Git. |
| **Test Server Hoster** | Host a lightweight dedicated Linux server during 32/64-slot community stress tests ([`docs/HOSTING.md`](docs/HOSTING.md)). | Basic Linux VPS (`~5 EUR/month`) or open UDP port. |
