#!/usr/bin/env python3
"""Self-test suite for tools/check_architecture.py using synthetic mini-repositories."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(REPO_ROOT / "tools"))

import check_architecture as arch  # noqa: E402


def write_text(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


class SyntheticRepoMixin:
    def make_repo(
        self,
        files: dict[str, str],
        ratchet: dict | None = None,
    ) -> tuple[tempfile.TemporaryDirectory[str], Path, Path]:
        tmp = tempfile.TemporaryDirectory()
        root = Path(tmp.name)
        for rel, content in files.items():
            write_text(root / rel, content)
        ratchet_path = root / "tools" / "architecture_ratchet.json"
        default_ratchet = {
            "schema_version": 1,
            "default_max_lines": 350,
            "max_lines_overrides": {},
            "allowed_rpc_files": ["src/net/net_bridge.gd"],
            "allowed_process_roots": {
                "src/server/server_game.gd": {"hooks": ["_physics_process"]},
                "src/client/client_game.gd": {"hooks": ["_process", "_physics_process"]},
            },
            "allowed_input_files": ["src/client/client_input.gd"],
            "legacy_raw_input_sites": {},
            "legacy_layer_couplings": [],
            "legacy_role_chains": {},
            "legacy_tick_couplings": {},
        }
        if ratchet:
            default_ratchet.update(ratchet)
        write_text(ratchet_path, json.dumps(default_ratchet, indent=2))
        return tmp, root, ratchet_path


class TestCheckArchitecture(unittest.TestCase, SyntheticRepoMixin):
    def test_clean_synthetic_repo_passes(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/core/tick_config.gd": (
                    "class_name TickConfig\nextends RefCounted\n"
                    "const SIM_HZ: int = 60\nconst SIM_DT: float = 1.0 / 60.0\n"
                ),
                "src/rules/teams.gd": "class_name Teams\nextends RefCounted\nconst BLUE: int = 0\n",
                "src/sim/motor.gd": (
                    "class_name Motor\nextends RefCounted\n"
                    "static func step(v: float, dt: float) -> float:\n\treturn v + dt\n"
                ),
                "src/net/net_bridge.gd": (
                    "class_name NetBridge\nextends Node\n"
                    '@rpc("any_peer")\nfunc _rpc_ping() -> void:\n\tpass\n'
                ),
                "src/server/server_game.gd": (
                    "class_name ServerGame\nextends Node\n"
                    "func _physics_process(delta: float) -> void:\n\tMotor.step(1.0, delta)\n"
                ),
                "src/client/client_input.gd": (
                    "class_name ClientInput\nextends RefCounted\n"
                    'static func jump() -> bool:\n\treturn Input.is_action_pressed("jump")\n'
                ),
                "src/client/world_view.gd": "class_name WorldView\nextends Node3D\n",
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertTrue(report["ok"], report)
            self.assertEqual(report["metrics"]["arch_violations"], 0)
            self.assertEqual(report["metrics"]["owner_conflicts"], 0)
            self.assertEqual(report["metrics"]["cmd_clobbers"], 0)
            self.assertEqual(report["metrics"]["ratchet_breaches"], 0)

    def test_blocks_server_to_client_import_via_preload_and_symbol(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/client/hud.gd": "class_name Hud\nextends Control\nconst TAG: int = 1\n",
                "src/server/server_game.gd": (
                    "class_name ServerGame\nextends Node\n"
                    'const HUD_SCRIPT = preload("res://src/client/hud.gd")\n'
                    "func bad() -> int:\n\treturn Hud.TAG\n"
                ),
            },
            # Even if someone tried to allowlist server -> client in legacy_layer_couplings,
            # the gate MUST reject it unconditionally.
            ratchet={
                "legacy_layer_couplings": [
                    {"source": "src/server/server_game.gd", "target": "src/client/hud.gd"}
                ]
            },
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertGreaterEqual(report["metrics"]["layer_violations"], 1)
            self.assertIn("server <-> client", report["violations"]["layer_violations"][0])

    def test_blocks_client_to_server_import(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/server/server_game.gd": "class_name ServerGame\nextends Node\n",
                "src/client/world_view.gd": (
                    "class_name WorldView\nextends Node3D\n"
                    'var srv = load("res://src/server/server_game.gd")\n'
                ),
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertEqual(report["metrics"]["layer_violations"], 1)

    def test_blocks_physics_process_in_sim_and_entity_files(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/sim/tank_entity.gd": (
                    "class_name TankEntity\nextends CharacterBody3D\n"
                    "func _physics_process(delta: float) -> void:\n\tpass\n"
                ),
                "src/client/world_view.gd": (
                    "class_name WorldView\nextends Node3D\n"
                    "func _process(delta: float) -> void:\n\tpass\n"
                ),
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertEqual(report["metrics"]["entity_tick_violations"], 2)
            self.assertEqual(report["metrics"]["arch_violations"], 2)

    def test_blocks_raw_input_in_server_and_world_view(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/server/server_game.gd": (
                    "class_name ServerGame\nextends Node\n"
                    'func bad() -> bool:\n\treturn Input.is_action_pressed("jump")\n'
                ),
                "src/client/world_view.gd": (
                    "class_name WorldView\nextends Node3D\n"
                    'func bad() -> bool:\n\treturn Input.is_action_pressed("build")\n'
                    "func _unhandled_input(_ev: InputEvent) -> void:\n\tpass\n"
                ),
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertEqual(report["metrics"]["cmd_clobbers"], 3)

    def test_blocks_line_count_ratchet_breach_by_one_line(self) -> None:
        over_default = "\n".join(["# line"] * 351) + "\n"
        over_override = "\n".join(["# line"] * 401) + "\n"
        tmp, root, ratchet = self.make_repo(
            {
                "src/rules/new_rule.gd": over_default,
                "src/server/server_game.gd": over_override,
            },
            ratchet={"max_lines_overrides": {"src/server/server_game.gd": 400}},
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertEqual(report["metrics"]["ratchet_breaches"], 2)

    def test_blocks_extra_role_guard_chain_and_raw_tick_constant(self) -> None:
        chains_7 = "\n".join(
            [
                "class_name ServerGame",
                "extends Node",
                "func f(p: Object) -> void:",
            ]
            + ["\tif not p.alive or p.is_commander or p.vehicle_id != 0:\n\t\tpass"] * 7
        )
        tmp, root, ratchet = self.make_repo(
            {
                "src/server/server_game.gd": chains_7 + "\n",
                "src/sim/bad_sim.gd": (
                    "class_name BadSim\nextends RefCounted\n"
                    "const DT: float = 1.0 / 30.0\n"
                    "static func smooth(a: float, b: float) -> float:\n"
                    "\treturn lerpf(a, b, 0.35)\n"
                ),
                "src/rules/bad_rule.gd": (
                    "class_name BadRule\nextends RefCounted\n"
                    "const COOLDOWN_TICKS: int = 15\n"
                ),
            },
            ratchet={"legacy_role_chains": {"src/server/server_game.gd": {"max_count": 6}}},
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            # 1 role-chain breach + 1 bad_sim tick breach + 1 bad_rule tick breach = 3
            self.assertEqual(report["metrics"]["ratchet_breaches"], 3)

    def test_blocks_rpc_outside_net_bridge(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/server/server_game.gd": (
                    "class_name ServerGame\nextends Node\n"
                    '@rpc("any_peer")\nfunc illegal_rpc() -> void:\n\tpass\n'
                ),
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertEqual(report["metrics"]["rpc_violations"], 1)
            self.assertEqual(report["metrics"]["arch_violations"], 1)

    def test_action_owner_conflict_detection(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/rules/action_owner.gd": (
                    "class_name ActionOwner\nextends RefCounted\n"
                    "enum Mode { INFANTRY_WEAPON, COMMANDER_RTS }\n"
                ),
                "src/client/client_game.gd": (
                    "class_name ClientGame\nextends Node\n"
                    "enum Mode { INFANTRY, COMMANDER }\n"
                ),
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertEqual(report["metrics"]["owner_conflicts"], 1)

    def test_action_owner_blocks_direct_role_mutation_and_role_guard_chains(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/rules/action_owner.gd": (
                    "class_name ActionOwner\nextends RefCounted\n"
                    "enum Mode { DEAD, INFANTRY_WEAPON, VEHICLE_DRIVER, COMMANDER_RTS }\n"
                ),
                "src/server/server_commands.gd": (
                    "class_name ServerCommands\nextends RefCounted\n"
                    "static func bad(p: Object) -> void:\n"
                    "\tif not p.alive or p.is_commander or p.vehicle_id != 0:\n"
                    "\t\treturn\n"
                    "\tp.is_commander = true\n"
                    "\tp.vehicle_id = 0\n"
                ),
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertTrue(report["action_owner_present"])
            # 2 direct role-flag writes + 1 role-guard chain = 3 owner conflicts
            self.assertEqual(report["metrics"]["owner_conflicts"], 3)
            self.assertEqual(report["metrics"]["ratchet_breaches"], 1)

    def test_deps_tracks_preload_load_extends_and_transitive_callers(self) -> None:
        tmp, root, _ratchet = self.make_repo(
            {
                "src/rules/leaf_rule.gd": "class_name LeafRule\nextends RefCounted\nconst X: int = 1\n",
                "src/sim/mid_sim.gd": (
                    "class_name MidSim\nextends RefCounted\n"
                    'const LEAF = preload("res://src/rules/leaf_rule.gd")\n'
                ),
                "src/server/top_srv.gd": (
                    "class_name TopSrv\nextends Node\n"
                    "func step() -> void:\n\tvar _m := MidSim.new()\n"
                ),
                "tests/unit/test_leaf.gd": (
                    'extends "res://src/rules/leaf_rule.gd"\n'
                ),
            }
        )
        with tmp:
            files, class_to_file = arch.scan_gd_files(root)
            target = arch.resolve_dep_target("LeafRule", files, class_to_file)
            self.assertEqual(target, "src/rules/leaf_rule.gd")
            deps = arch.compute_deps(target, files)
            self.assertIn("src/sim/mid_sim.gd", deps["direct_callers"])
            self.assertIn("preload", deps["direct_callers"]["src/sim/mid_sim.gd"])
            self.assertIn("tests/unit/test_leaf.gd", deps["direct_callers"])
            affected = {item["file"]: item["hop"] for item in deps["transitively_affected"]}
            self.assertEqual(affected["src/sim/mid_sim.gd"], 1)
            self.assertEqual(affected["src/server/top_srv.gd"], 2)

    def test_ratchet_check_reports_shrinkage(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/server/server_game.gd": "\n".join(["# line"] * 380) + "\n",
            },
            ratchet={"max_lines_overrides": {"src/server/server_game.gd": 500}},
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertTrue(report["ok"])
            self.assertEqual(len(report["ratchet_tightenings"]), 1)
            self.assertIn("shrunk from 500 to 380", report["ratchet_tightenings"][0])

    def test_blocks_new_rules_and_sim_to_net_imports(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/net/net_protocol.gd": "class_name NetProtocol\nextends RefCounted\nconst P: int = 1\n",
                "src/rules/new_rules.gd": (
                    "class_name NewRules\nextends RefCounted\n"
                    "static func x() -> int:\n\treturn NetProtocol.P\n"
                ),
                "src/sim/new_sim.gd": (
                    "class_name NewSim\nextends RefCounted\n"
                    'const NP = preload("res://src/net/net_protocol.gd")\n'
                ),
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertFalse(report["ok"])
            self.assertEqual(report["metrics"]["layer_violations"], 2)

    def test_ignores_comments_strings_and_delta_invariant_lerpf(self) -> None:
        tmp, root, ratchet = self.make_repo(
            {
                "src/core/tick_config.gd": (
                    "class_name TickConfig\nextends RefCounted\n"
                    "static func exp_alpha(rate: float, dt: float) -> float:\n"
                    "\treturn 1.0 - exp(-rate * dt)\n"
                ),
                "src/sim/clean_sim.gd": (
                    "class_name CleanSim\nextends RefCounted\n"
                    '# Input.is_action_pressed("jump") 1.0 / 30.0\n'
                    'const DOC: String = "if not p.alive or p.is_commander: lerpf(a, b, 0.5)"\n'
                    "static func smooth(a: float, b: float, dt: float) -> float:\n"
                    "\treturn lerpf(a, b, TickConfig.exp_alpha(12.0, dt))\n"
                ),
            }
        )
        with tmp:
            report = arch.audit_repository(root, ratchet)
            self.assertTrue(report["ok"], report)

    def test_real_repository_baseline_passes(self) -> None:
        report = arch.audit_repository(
            REPO_ROOT, REPO_ROOT / "tools" / "architecture_ratchet.json"
        )
        self.assertTrue(report["ok"], report)
        self.assertTrue(report["action_owner_present"])
        self.assertEqual(report["metrics"]["arch_violations"], 0)
        self.assertEqual(report["metrics"]["owner_conflicts"], 0)
        self.assertEqual(report["metrics"]["cmd_clobbers"], 0)
        self.assertEqual(report["metrics"]["ratchet_breaches"], 0)
        self.assertEqual(report["legacy"]["legacy_role_chains"], 0)
        self.assertEqual(report["ratchet_tightenings"], [])


if __name__ == "__main__":
    unittest.main()
