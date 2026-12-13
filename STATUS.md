# Project Status

Shared memory for humans and coding agents. **Read this first, update it last.**
Any new session (human or agent) must be able to resume from this file plus the repo alone.

| Field | Value |
|---|---|
| Active step | **D–F done (automated gates green) → waiting for Playtest 2** |
| Next human gate | **Playtest 2** (2 players online: build Refinery, earn resources, build Vehicle Factory, buy tank, roll out to waypoint) — see `docs/PLAYTEST_2.md` |
| Next approved step | none yet — Steps G–H (combat, vulnerable CV, win/restart, fill-bots) start after Playtest 2 feedback |
| Last human-verified build | none yet |
| Engine | Godot 4.7.2 stable, strictly typed GDScript (untyped/unsafe warnings = errors), Jolt Physics, ENet |
| Working title | *frontline-command-proto* (final game name to be chosen by the community) |

## What exists (Steps A–F)

- **A · Join & Diagnostics:** headless Linux server, two teams (Blue/Red), server-authoritative FPS movement, respawn (K), team switch (F2),
  Build-ID watermark, `F8` bug bundle (zip: info.json + last 200 client events + last 200 server events, team-filtered),
  protocol-version check at join (`PROTOCOL_VERSION = 2`), reconnect without ghost players.
- **B · Issue Order:** Commander seat at the team's Command Vehicle (C), top-down RTS camera, right-click waypoint,
  team-private delivery (enemy clients never receive it), out-of-map / non-commander refusals in plain English,
  request-id idempotency (duplicate packets execute once), per-peer rate limits, "Waypoint reached" team notice.
- **C · Drive to Order:** kinematic skid-steer drive model, 4-ray suspension tilt, enter/exit (E),
  Stage-1 netcode (30 Hz server tick, 15 Hz binary snapshots, 120 ms client interpolation, no prediction).
- **D · Generate Income:** 4 neutral Resource Nodes on `greybox_01` (2 home + 2 contested flank), team-private resource balance
  (starts at 150 res), Commander places Refinery blueprints (`[2]`, 100 res) with live green/red snapping ghost, Engineers construct
  blueprints by holding `LMB` or `F` (`BUTTON_BUILD`), unbuilt Refineries generate zero income, completed Refineries become solid and
  pay `+50 res` strictly once per `3 s` (`90` server ticks).
- **E · Build Factory:** Commander places rotatable Vehicle Factory blueprints (`[3]`, `R` rotates 45°, 300 res) with live exit-lane
  ghost and server-authoritative funds, slope, keep-out, and obstacle clearance validation; Engineers build them to 100% before use.
- **F · Buy & Roll Out:** Infantry standing beside a completed own-team Factory press `B` to buy a tank (`200 res`); server enforces
  `RequestLedger` idempotency (duplicate `request_id` never double-charges or double-spawns), atomic concurrent-buy handling, and
  blocked bay/exit-lane refusal in plain English before spawning the tank facing out the exit lane.

## Automated release gates (all passing)

| Gate | How |
|---|---|
| Strict typing | `tools/check_scripts.sh` (40 files, warnings = errors) |
| 29 unit tests (codec, interpolation, idempotency, rate limits, order rules, economy/build rules, drive model, suspension, logs) | `godot --headless --path . -s tests/run_unit_tests.gd` |
| Playtest 1 regression: server (`--starter-tank`) + 3 headless clients over real ENet (Steps A–C) | `python3 tests/integration/run_playtest1_sim.py` |
| Playtest 2 simulation: default server + 5 headless clients over real ENet (Steps D–F: income, building, duplicate/concurrent buy, blocked exit, rollout, privacy, F8) | `python3 tests/integration/run_playtest2_sim.py` |
| Same simulations against an **exported release archive** | `... --exported --godot <unzipped>/FrontlineCommand.x86_64` |

## Open items / known issues

- **Godot 4.7.2 release templates** log `Attempt to disconnect a nonexistent connection ... 'tree_exited', callable: ''` when a client
  disconnects/reconnects. Editor binary is silent; gameplay and reconnect verified unaffected. Allowlisted in the integration test.
  TODO: reproduce minimally and report upstream.
- Windows client verified only under Wine (boots, joins, handshake OK). Needs a real Windows tester in Playtest 1.
- Local player movement is server-authoritative with interpolation delay (~120 ms + RTT/2). Expected in Stage 1 — Playtest 1 should report whether it feels sluggish.
- No hosted server yet: someone must run the server package on a VPS or behind a UDP tunnel (`docs/HOSTING.md`) and rebuild clients with `tools/package.sh --server-address=...`.
- Not yet done from the vision: graphics presets / 3D render-resolution scaling, manifest hash, MultiMesh prop instancing (map is ~70 boxes, not needed yet).

## Open playtest bugs

_None reported yet._

## Decisions log

| Date | Decision | Why |
|---|---|---|
| 2026-11-22 | Neutral repo name `frontline-command-proto`, no "Empires" branding in code/assets | Trademark safety; clean-room original IP |
| 2026-11-22 | Apache-2.0 for code, CC BY 4.0 for original final assets | See `docs/PROJECT_VISION.md` §3 |
| 2026-11-22 | Tank = kinematic CharacterBody (skid sphere + raised hull box) + 4 suspension rays for tilt, not RigidBody wheels | Deterministic, no physics desync; Stage-1 rule "custom simple raycast vehicle" |
| 2026-11-22 | One RPC node (`NetBridge`), one generic numbered intent RPC (`Action` enum + request_id) | Single idempotency ledger reused for purchases in Step F |
| 2026-11-22 | Map generated by `tools/build_greybox_map.gd` into a normal `.tscn` (markers by node name) | Reproducible now, editable by mappers later |
| 2026-12-13 | Bumped `NetProtocol.PROTOCOL_VERSION` to `2`; added `PLACE_REFINERY`, `PLACE_FACTORY`, `BUY_VEHICLE` actions + reliable team-private `_rpc_economy` and `_rpc_buildings` | Keeps high-frequency binary snapshots slim while guaranteeing reliable economy/building sync on join, build, and team switch |
| 2026-12-13 | Pure `BuildRules` (`src/rules/build_rules.gd`) as single source of truth for costs, payout timing, OBB/exit-lane clearance, and purchase validation; default server starts without pre-built factories/tanks (`--starter-tank` preserves Playtest 1 sim) | Server authority and live client placement ghosts share exact rules; zero committed lore or faction branding |
| 2026-12-13 | Playtest feel tuning: snappier `TankDriveModel` (15.5 m/s top speed, 11.5 m/s² accel, 2.0/1.35 rad/s turn rates) + calmer default mouse sensitivity (`0.0010 rad/px`) with live persistent slider in `Esc` menu | Direct solo playtest feedback: tank felt sluggish and mouse aim was too fast |

## Rules for agents

1. One active step, one owner agent. Do not touch core state owned by another active step.
2. Fix failed playtest issues **before** adding new features (add a regression test that reproduces the F8 trace first).
3. Never put Valve / Empires code, assets, or proprietary material into prompts, code, or PRs.
4. Keep all gates green; bump `NetProtocol.PROTOCOL_VERSION` when an RPC, snapshot layout or Action id changes.
5. Update this file at the end of every work session (active step, open bugs, next step).
