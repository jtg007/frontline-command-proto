# Project Vision — Free, Open-Source FPS/RTS Spiritual Successor

**Timeless Product, Legal & Design Blueprint · Working Prototype Title: `Frontline Command Proto` (final community name pending)**

> **Navigation Across the 4 Documentation Pillars**
> - **Agent Constitution & Daily Rules:** [`AGENTS.md`](../AGENTS.md)
> - **Technical Interface Contracts (60/30/High-FPS, Prediction, Zero-Trust Anti-Cheat, Armor/Heat, `defs/`):** [`docs/ARCHITECTURE_CONTRACTS.md`](ARCHITECTURE_CONTRACTS.md)
> - **Verified IST Codebase Audit & Binding Stage Roadmap (`Etappe 0A`–`Etappe 6`):** [`docs/ROADMAP_STATUS.md`](ROADMAP_STATUS.md)

---

## 1. Mission & Core Decisions

We are building an independent, 100% free, open-source, clean-room FPS/RTS hybrid with its own universe, dense tactical maps, and self-hostable dedicated Linux server — preserving the deep combined-arms magic of genre classics (*Empires*) while eliminating the single-core frame drops, sluggish netcode compromises, empty-server deadlocks, and opaque UI frustrations that hold older mods back.

Until Version 1.0 branding is chosen with the community, development stays **strictly neutral and lore-free** (`Blue` vs. `Red`, functional unit/structure identifiers, zero borrowed faction names or lore).

| Decision | Binding Direction | What Would Change This Decision |
|---|---|---|
| **Technical Stack** | **Godot 4.7.x**, strictly typed GDScript, multi-threaded **Jolt 3D Physics**, **ENet** UDP networking, Forward+ / Compatibility scalable rendering, headless Linux dedicated server. Profiled hotspots migrate to C++ GDExtension only when measured necessary. | A dense 32/64-player combat benchmark misses the `60+ FPS` older-PC budget despite localized main-thread and GPU instancing optimization. |
| **Licensing & Distribution** | **Apache-2.0** for all original code and tools; **CC BY 4.0** for original final 3D, 2D, audio, and map assets. Direct IP join without platform account lock-in. | Explicit project governance vote for copyleft or verified rights for an official title. |
| **Simulation & Render Cadence** | **60 Hz** authoritative server simulation (`p95 < 5.0 ms` tick work at 32–64 slots + bots), **30 Hz** relevancy-filtered snapshots, **uncapped 160–700+ FPS** client rendering with zero 60-Hz micro-stutter, and **60+ FPS** floor on older baseline hardware. | Real-world 64-player profiling requires targeted C++ GDExtension offloading for inner loops (never a downgrade of tick responsiveness). |
| **V1.0 Core Scope** | **Classic Mode**, 2 asymmetric original factions, 4 classes (Scout, Rifleman, Grenadier, Engineer), Squads & leader abilities, streamlined 3-branch research tree, 4 chassis (Jeep, APC mobile spawn, Medium Tank, Heavy Tank) + drivable Command Vehicle, server-side fill-bots, and 2–3 dense modular maps. | Conquest, Mission/Escort, Light Tank/AFV, Artillery, 5-branch research expansion, built-in VoIP, and optional TrenchBroom brush bridge ship cleanly **Post-1.0**. |

---

## 2. The 6 Mechanical Core Laws (Veteran FPS/RTS Feel)

Every architecture decision and gameplay slice serves six non-negotiable mechanical laws so the game feels razor-sharp to FPS and RTS veterans alike — without throwaway prototypes that have to be rewritten later:

1. **0-ms Directness (Prediction + Instant Crosshair vs. Physical Turret Inertia):**
   Local infantry movement and local vehicle driving use **Client-Side Prediction & Server Reconciliation** (`0 ms` perceived input delay). Mouse look drives an **instantaneous 1:1 crosshair** on every rendered frame, while physical tank turrets and barrels rotate smoothly toward that aim vector according to chassis/turret traverse limits.
2. **4-Side Directional Armor, Hull HP, Weapon Heat & Damage Resistances from Day 1 of Combat:**
   Vehicles never use disposable single-pool placeholder hitpoints. From the very first combat slice, vehicles model four independent directional armor pools (`FRONT`, `LEFT`, `RIGHT`, `REAR`), underlying `HullHP` once a side's plates are stripped, weapon heat accumulation/cooling with overheat penalties, and explicit damage vs. resistance classes (anti-infantry, kinetic anti-armor, explosive/siege). Flanking, angling armor, and heat discipline matter immediately.
3. **Drivable Command Vehicle (CV) as a Heavy Chassis with RTS Seat:**
   The Command Vehicle is a heavy, drivable, vulnerable vehicle chassis with a dedicated Commander RTS seat — not a static building placeholder. Commanders (or drivers) can reposition the CV, advance with the front, hide in defilade, or retreat under pressure, making CV escort and hunting central strategic drama.
4. **Energy-Based Engineer Universal Tool:**
   Engineers carry one unified, energy/charge-managed universal tool covering the entire battlefield logistics loop: constructing unbuilt blueprints, repairing damaged friendly buildings, restoring individual directional armor plates on vehicles, and deconstructing/sabotaging structures.
5. **Dual Victory Dynamics Powered by Held Refinery Income:**
   Rounds remain tense and decisive through **two active win conditions**: depleting enemy **team tickets** (bleeding via casualties and map control) **or** destroying the enemy **Command Vehicle** — all fueled by periodic resource payouts from contested Refineries built on map Resource Nodes.
6. **Unambiguous Role & Input Ownership (`ActionOwner`):**
   Players transition seamlessly between on-foot weapons, the Engineer universal tool, multi-seat vehicle stations (driver, gunner, passenger), the top-down RTS Commander interface, and modal menus/customizers. A single central `ActionOwner` state machine guarantees zero input clobbering, zero stuck keys, and crystal-clear seat/role authority (`docs/ARCHITECTURE_CONTRACTS.md`, Contract 2).

---

## 3. Core Improvements Over Legacy Source-Era Hybrids

1. **Dense, Lived-In Battlefields Without Losing High-FPS Snap:** Legacy Source 2013 maps stay fast largely because strict entity and brush limits keep terrain bare — yet single-core combat spikes still cause harsh frame drops. Multi-threaded Jolt physics, `MultiMeshInstance3D` modular prop instancing, and flat array-driven tick phases enable rich cover, ruins, trenches, and foliage at high FPS.
2. **Never an Empty Server (Fill-Bots as a First-Class System):** Server-side fill-bots (infantry, Engineers, vehicle drivers, and an emergency Bot-Commander when no human takes the CV) keep 4–8 human lobbies genuinely playable and drive automated 32–64 slot load tests. Bots emit the exact same `InputCommand` stream as human players (`Contract 7`).
3. **Readable Onboarding & Plain-English Feedback:** Clear 3D in-world Commander orders, live green/red building and exit-lane placement ghosts, exact plain-English refusal reasons (*"Factory exit is blocked by another tank"*, *"Need 150 more team resources"*), and a visual tank customizer with transparent weight, armor, and heat budgets.
4. **Zero-Trust Anti-Cheat & Built-In Anti-Griefing:** Pure server input authority, server-side weapon spread, bounded lag-compensation (`<= 200 ms`), per-team/per-client **Relevancy Culling** so unspotted enemy CVs/buildings/vehicles never cross the wire (`Contract 5`), Commander vote-eject, CV-griefing safeguards, and passwordless local `Ed25519` server moderation identities.

---

## 4. Functional V1.0 Core vs. Post-1.0 Scope Matrix

Functional behavior is inspired by observable genre conventions (referencing public manuals and wiki documentation as behavioral context only; all numbers, schemas, code, and assets are authored independently).

| Core System | Observable Gameplay Function | Target Scope |
|---|---|---|
| **Teams & Factions** | Two asymmetric factions executing the same economy-to-frontline loop with distinct gear, structures, and chassis silhouettes (developed neutrally as `Blue`/`Red` until V1.0 art/lore pass). | **V1.0 Core** |
| **4 Infantry Classes** | **Scout** (recon/spotting, stealth, sabotage), **Rifleman** (frontline rifles, anti-armor grenade), **Grenadier** (anti-vehicle launcher/mortar, mines), **Engineer** (energy universal tool, deployables, resupply/revive). | **V1.0 Core** (core skills; expanded skill catalog **Post-1.0**) |
| **Squads** | Squad management, HUD status, squad points from coordinated play, passive leader proximity aura + active class-based squad abilities. | **V1.0 Core** |
| **Drivable CV & Commander** | Heavy drivable Command Vehicle with RTS top-down camera, unit/group orders, structure blueprint placement, and research selection. | **V1.0 Core** |
| **Recon, Spotting & Culling** | Line-of-sight spotting, sensors, minimap, 3D contextual pings, quick-voice commands, and strict server-side network relevancy culling of unspotted enemy assets. | **V1.0 Core** (integrated VoIP **Post-1.0**) |
| **Economy & Structures** | Refineries on Resource Nodes pay periodic team income; Barracks (spawns), Armory (loadout/ammo), Radar (research), Vehicle Factory, Repair Pad, Walls, and Turrets with distinct blueprint/built/damaged/destroyed states. | **V1.0 Core** |
| **Research Tree** | Active Radar unlocks a streamlined **3-branch research tree** modifying engines, armor materials, weapons, and chassis availability with real strategic trade-offs. | **V1.0 Core** (expanded 5-branch tree **Post-1.0**) |
| **Chassis & Customization** | **Jeep**, **APC** (mobile team spawn & transport), **Medium Tank**, **Heavy Tank**, plus **Command Vehicle**. Data-driven engine, directional armor plate counts, and weapon slots constrained by `WeightBudget` and cost. | **V1.0 Core** (Light Tank/AFV & Artillery **Post-1.0**) |
| **Directional Combat & Heat** | 4-side armor (`FRONT`/`LEFT`/`RIGHT`/`REAR`) + `HullHP`, weapon heat/cooling, damage vs. resistance classes, logistics repair/rearm. | **V1.0 Core** (from Combat Day 1) |
| **Game Modes** | **Classic Mode** (base building, Refinery economy, dual Ticket + CV-destruction victory, clean multi-round server reset). | **V1.0 Core** (Conquest & Mission/Escort **Post-1.0**) |

---

## 5. Lessons From Earlier Genre Port Attempts

1. **Unified Direction Beats Committee Drift:** Remake projects stall when scope and architecture have no clear tie-breaker. Written contracts (`docs/ARCHITECTURE_CONTRACTS.md`) and a single Design Owner keep scope decisive.
2. **Vertical Online Slices Beat Offline Asset Catalogs:** Modeling 40 weapons or offline suspension demos before network synchronization hides real risks. Every stage ships behind automated ENet multi-process tests and live community playtests.
3. **Never Build Throwaway Foundations:** Deferring Client-Side Prediction, 4-side armor, or Relevancy Culling until *after* combat and UI exist forces painful rewrites ("band-aids"). Build the timing, ownership, data, and netcode contracts **before** stacking combat and content on top (`docs/ROADMAP_STATUS.md`).

---

## 6. Legal Framework, Clean-Room Process & Distribution

### EU / German Clean-Room Baseline

Under CJEU case law (*SAS Institute* C-406/10; *Nintendo v. PC Box* C-355/12) and German copyright law (UrhG §§ 2, 23, 69a, 69d), abstract gameplay **functionality** (*"a Refinery on a resource node credits periodic team funds; four directional armor pools absorb hits before hull HP"*) is unprotectable, whereas concrete **expression** (source code, meshes, textures, audio, map geometry, UI art, faction names, and lore) enjoys strict protection.

| Domain | Mandatory Clean-Room Rule |
|---|---|
| **Mechanics & Specs** | Write functional behavioral specifications and test criteria in original wording from normal gameplay observation. Zero decompilation. |
| **Code & AI Context** | **Zero** Valve Source SDK code, Empires code, decompiled dumps, bot hooks, scripts, or extracted assets may ever enter the repository, issue tracker, or any AI prompt/context. |
| **Title, Factions & Lore** | Ship under a 100% original title, world, faction identities, terminology, and iconography. Never distribute publicly as *"Empires 2"*. Keep prototype builds lore-free until trademark-checked V1.0 naming is chosen. |
| **Maps, 3D Art & Audio** | Author new terrain, proportions, modular prop kits, sightlines, and soundscapes from tactical briefs. Never convert BSP/VMF maps, trace minimaps, re-texture original models, or imitate voice lines. |
| **Provenance & Manifest** | Track authorship, license, and AI-tool provenance with DCO sign-off; auto-generate license/attribution manifests for every packaged release. |

### Licensing & Distribution Channels

- **Code & Tools (`Apache-2.0`):** Permissive open source with explicit patent grant; compatible with standalone distribution and optional decoupled Steamworks wrappers later.
- **Original Final Assets (`CC BY 4.0`):** Freely redistributable and moddable with attribution (avoid `NC`/`ND` restrictions).
- **Release Channels:** Direct standalone zips with SHA-256 checksums via **GitHub Releases** and **itch.io** during playtests and V1.0; optional free **Steam** release once V1.0 Core is battle-tested (keeping direct-IP non-Steam builds 100% functional forever). Apply accurate AI disclosure tags if any generated player-facing assets ever exist (classic procedural code and bot state machines are exempt).

---

## 7. Performance Targets, High-FPS Architecture & CPU Discipline

Detailed wire protocols, tick budgets, and interpolation contracts live in [`docs/ARCHITECTURE_CONTRACTS.md`](ARCHITECTURE_CONTRACTS.md) (Contracts 1, 3, 4, and 5). The product-level performance bars are binding:

- **Authoritative Server Simulation (`60 Hz`):** Fixed `16.667 ms` simulation step supporting **32–64 player slots + server-side fill-bots** with server tick execution time **`p95 < 5.0 ms`** on a modest dedicated Linux core. Network snapshots transmit at **30 Hz** (`~55–60 ms` remote entity interpolation), splitting high-frequency transforms from event/state changes.
- **Uncapped High-FPS Client Rendering (`160–700+ FPS`):** Modern high-refresh monitors run completely uncapped without 60-Hz simulation micro-stutter. Local camera rotation updates every render frame from raw mouse delta, and locally predicted infantry/vehicle visuals interpolate smoothly between the previous and current 60-Hz simulation states.
- **Older-Hardware Client Floor (`60+ FPS` Hard Gate):** Steady **60+ FPS** (`p95 <= 16.6 ms`) at `1280x720` Low during active 32-to-64-player combat on older quad-core CPUs + entry-level GPUs (4th-gen Intel i5 + GTX 750 Ti 2 GB / Ryzen Vega 8, 8 GB RAM). Built-in **3D Render Resolution Scaling** (`50%–100%` 3D viewport with native-resolution 2D HUD/minimap/text) keeps even older office iGPUs playable near 60 FPS.
- **Main-Thread Anti-Bottleneck Discipline:**
  1. **Flat Phase Managers Over Node Sprawl:** Step players, vehicles, projectiles, construction, and sensors in flat arrays inside central tick phases — zero per-entity `_physics_process()` scripts.
  2. **Staggered Low-Frequency Work:** Spread spotting/relevancy scans, bot tactical re-planning, and minimap updates across round-robin tick buckets.
  3. **Instancing & Static Colliders:** Batch repeated map props via `MultiMeshInstance3D`; keep completed structures on static colliders; sleep idle bodies.
  4. **Built-In `F8` Telemetry:** Every build ships with a one-key `F8` diagnostic bundle (`info.json` with FPS/frame-time percentiles, ping/loss, hardware info, plus team-filtered client/server event tails).

---

## 8. Art Direction, Modular Mapping & Community Portal Readiness

- **Scalable Stylized PBR (Mid-Poly):** Grounded military-industrial readability (weathered painted steel, concrete, mud, bold faction silhouettes, colorblind-safe icons, distinct audio signatures) readable instantly from both eye-level FPS combat and zoomed-out RTS Commander altitude. Tactical cover and silhouettes remain identical across **Low (Compatibility / OpenGL 3.3)** and **High (Forward+ / Vulkan / D3D12)** presets.
- **Native Godot Mapping Pipeline:**
  - *Prototype Phase:* Reproducible, editor-editable native Godot greybox scenes (`maps/greybox_01/`) with pure `Markers` metadata (`MapInfo`) and zero embedded map scripts.
  - *Community Production Phase:* Official **Godot 4.7 Mapper Starter Kit** combining open-source terrain sculpting (e.g. Terrain3D), a 25–40 piece trim-sheet modular prop kit (`MultiMeshInstance3D`), and drag-and-drop gameplay markers (Spawns, Resource Nodes, No-Build Zones, clearance guides). Optional **TrenchBroom + FuncGodot** support follows Post-1.0 for brush-workflow veterans.
- **Data-Driven `defs/` & Community Wiki/Portal Readiness:** Every weapon, chassis, armor type, building, and tech node lives in external, schema-validated definition files (`defs/`) verified at join by `manifest_hash` (`Contract 7`) — enabling zero-drift balance patches and direct automated generation of an **Astro Starlight** community stats & mechanics portal.

---

## 9. Governance, Decentralized Hosting & Execution

- **Decisive Governance:** A named Project Lead / Design Owner holds tie-breaking authority over V1.0 scope, balance philosophy, and architectural contracts, backed by at least two repository/infrastructure admins (zero single point of failure).
- **Decentralized Self-Hostable Servers:** Lightweight headless Linux server zips and Docker images run on any basic VPS (`~5 EUR/month`, 1 UDP port) or UDP tunnel (`docs/HOSTING.md`). Direct IP join works permanently without central account servers.
- **Where Execution Lives:** All technical interface specs live in [`docs/ARCHITECTURE_CONTRACTS.md`](ARCHITECTURE_CONTRACTS.md). Current verified code status and the binding stage-by-stage build order live exclusively in [`docs/ROADMAP_STATUS.md`](ROADMAP_STATUS.md).
