# Graph Report - fpsrts  (2026-12-13)

## Corpus Check
- 19 files · ~16,787 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 91 file(s) not represented in the graph (top: .uid 41, .gd 40, (none) 3)
- WARNING: 91 of 111 files seen (82%) have no supported extractor and are missing from this graph entirely. It may look complete while representing only part of the codebase.

## Summary
- 153 nodes · 300 edges · 12 communities (7 shown, 5 thin omitted)
- Extraction: 95% EXTRACTED · 5% INFERRED · 0% AMBIGUOUS · INFERRED: 15 edges (avg confidence: 0.88)
- Token cost: 0 input · 0 output

## Graph Freshness
- Built from commit: `ed41fdaa`
- Run `git rev-parse HEAD` and compare to check if the graph is stale.
- Run `graphify update .` after code changes (no API cost).

## Community Hubs (Navigation)
- Architecture Contracts & Tick Phases
- Integration Simulation Harnesses
- Playtests & Hosting Guides
- check_architecture.py
- EU / German Clean-Room Legal Framework & Distribution
- .make_repo
- CI Workflow Step Definitions
- Release Packaging Script
- Dedicated Server Launcher
- Build Stamp Utility
- Project Branding Assets
- dev_quality.sh

## God Nodes (most connected - your core abstractions)
1. `ROADMAP_STATUS.md — Roadmap & Verified Codebase Status` - 21 edges
2. `TestCheckArchitecture` - 16 edges
3. `ARCHITECTURE_CONTRACTS.md — Technical Interface Specification` - 15 edges
4. `PROJECT_VISION.md — Product, Legal & Design Blueprint` - 13 edges
5. `AGENTS.md — Binding Architecture Constitution` - 12 edges
6. `scan_gd_files()` - 10 edges
7. `Contract 5 — Open-Source Zero-Trust Anti-Cheat` - 10 edges
8. `README.md — Frontline Command Prototype Overview` - 10 edges
9. `audit_repository()` - 9 edges
10. `main()` - 9 edges

## Surprising Connections (you probably didn't know these)
- `EU / German Clean-Room Legal Framework & Distribution` --semantically_similar_to--> `Clean-Room & Licensing Law`  [INFERRED] [semantically similar]
  docs/PROJECT_VISION.md → AGENTS.md
- `Tick-Rate Independence & Strict GDScript Law` --references--> `Contract 3 — Three-Clock Architecture (60 Hz / 30 Hz / Uncapped High-FPS)`  [EXTRACTED]
  AGENTS.md → docs/ARCHITECTURE_CONTRACTS.md
- `Repository Directory Layout` --conceptually_related_to--> `Contract 1.1 — Strict One-Way Layer Graph`  [INFERRED]
  README.md → docs/ARCHITECTURE_CONTRACTS.md
- `AGENTS.md — Binding Architecture Constitution` --references--> `ARCHITECTURE_CONTRACTS.md — Technical Interface Specification`  [EXTRACTED]
  AGENTS.md → docs/ARCHITECTURE_CONTRACTS.md
- `Community Contribution Roles` --references--> `ARCHITECTURE_CONTRACTS.md — Technical Interface Specification`  [EXTRACTED]
  README.md → docs/ARCHITECTURE_CONTRACTS.md

## Import Cycles
- None detected.

## Hyperedges (group relationships)
- **Binding Architecture Constitution Laws** — agents_clean_room_licensing_law, agents_graphify_mandate, agents_zero_band_aid_law, agents_one_way_layer_dependency_law, agents_tick_rate_independence_law, agents_stage_discipline_quality_gates [EXTRACTED 1.00]
- **EU / German Clean-Room Legal Baseline Citations** — docs_project_vision_clean_room_legal_framework, docs_project_vision_cjeu_sas_institute, docs_project_vision_cjeu_nintendo_pc_box, docs_project_vision_german_urhg [EXTRACTED 1.00]
- **Flicker-Free Stage Sequence (Etappe 0A - Etappe 6)** — docs_roadmap_status_stage_0a, docs_roadmap_status_stage_0b, docs_roadmap_status_stage_1, docs_roadmap_status_stage_2, docs_roadmap_status_stage_3, docs_roadmap_status_stage_4, docs_roadmap_status_stage_5, docs_roadmap_status_stage_6 [EXTRACTED 1.00]
- **The 4 Documentation Pillars (Single Source of Truth)** — agents_architecture_constitution, docs_project_vision_blueprint, docs_architecture_contracts_spec, docs_roadmap_status_ledger [EXTRACTED 1.00]
- **The 7 Binding Technical Architecture Contracts** — docs_architecture_contracts_contract_1_layer_hierarchy, docs_architecture_contracts_server_tick_phases, docs_architecture_contracts_actionowner, docs_architecture_contracts_three_clock_architecture, docs_architecture_contracts_stage2_netcode, docs_architecture_contracts_zero_trust_anticheat, docs_architecture_contracts_combat_armor_heat_cv, docs_architecture_contracts_defs_and_manifest_hash, docs_architecture_contracts_bot_law [EXTRACTED 1.00]
- **Stage 1 Behavior-Preserving Structural Cut** — docs_roadmap_status_stage_1, docs_architecture_contracts_server_tick_phases, docs_architecture_contracts_actionowner, docs_architecture_contracts_defs_and_manifest_hash, docs_roadmap_status_god_class_audit [EXTRACTED 1.00]
- **F8 Diagnostic Zip & Regression Workflow** — docs_hosting_logs_and_f8_diagnostics, docs_playtest_1_feedback_and_f8, docs_playtest_2_feedback_and_f8, agents_stage_discipline_quality_gates [INFERRED 0.85]
- **Steps A-F IST Playtest & Dedicated Hosting Suite** — docs_roadmap_status_ist_baseline_steps_a_f, docs_playtest_1_guide, docs_playtest_2_guide, docs_hosting_dedicated_server_guide [INFERRED 0.95]

## Communities (12 total, 5 thin omitted)

### Community 0 - "Architecture Contracts & Tick Phases"
Cohesion: 0.19
Nodes (13): ARCHITECTURE_CONTRACTS.md — Technical Interface Specification, Scalable Stylized PBR, Native Godot Mapping & Portal Readiness, PROJECT_VISION.md — Product, Legal & Design Blueprint, Godot 4.7 Technical Stack, V1.0 Core vs. Post-1.0 Scope Matrix, Hardcoded 30 Hz / 15 Hz / Per-Tick Locations Inventory, Stage 1 (Etappe 1) — Behavior-Preserving Structural Cut, Stage 2 (Etappe 2) — Stage-2 Netcode & Three-Clock Upgrade (60/30/High-FPS) (+5 more)

### Community 1 - "Integration Simulation Harnesses"
Cohesion: 0.12
Nodes (10): env, GODOT_VERSION, name, on, pull_request, push, branches, main() (+2 more)

### Community 2 - "Playtests & Hosting Guides"
Cohesion: 0.17
Nodes (18): AGENTS.md — Binding Architecture Constitution, HOSTING.md — Hosting a Dedicated Test Server, Dedicated Server Deployment Options & Packaging, Server Event Logs, Protocol Check & F8 Host Copies, Playtest 1 Commander & Driver Loop, Playtest 1 Feedback Criteria & F8 Diagnostic Zip, PLAYTEST_1.md — Playtest 1 Quick Join Guide (Steps A-C), Playtest 2 Economy, Factory & Tank Buy Loop (+10 more)

### Community 3 - "check_architecture.py"
Cohesion: 0.16
Nodes (14): audit_repository(), compute_deps(), GdFileInfo, has_per_tick_lerpf(), layer_of(), load_ratchet(), main(), normalize_rel() (+6 more)

### Community 4 - "EU / German Clean-Room Legal Framework & Distribution"
Cohesion: 0.40
Nodes (3): CJEU Nintendo v. PC Box (C-355/12), CJEU SAS Institute (C-406/10), German Copyright Act (UrhG §§ 2, 23, 69a, 69d)

### Community 5 - ".make_repo"
Cohesion: 0.14
Nodes (3): SyntheticRepoMixin, TestCheckArchitecture, write_text()

### Community 6 - "CI Workflow Step Definitions"
Cohesion: 0.15
Nodes (13): jobs, test, if, name, run, uses, with, runs-on (+5 more)

## Knowledge Gaps
- **8 isolated node(s):** `Project Icon (icon.svg)`, `Dedicated Server Deployment Options & Packaging`, `Playtest 1 Commander & Driver Loop`, `Playtest 2 Economy, Factory & Tank Buy Loop`, `CJEU Nintendo v. PC Box (C-355/12)` (+3 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 46 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **5 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `jobs` connect `CI Workflow Step Definitions` to `Integration Simulation Harnesses`?**
  _High betweenness centrality (0.077) - this node is a cross-community bridge._
- **What connects `Project Icon (icon.svg)`, `Dedicated Server Deployment Options & Packaging`, `Playtest 1 Commander & Driver Loop` to the rest of the system?**
  _8 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `Integration Simulation Harnesses` be split into smaller, more focused modules?**
  _Cohesion score 0.11956521739130435 - nodes in this community are weakly interconnected._
- **Should `.make_repo` be split into smaller, more focused modules?**
  _Cohesion score 0.14130434782608695 - nodes in this community are weakly interconnected._