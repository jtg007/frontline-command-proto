#!/usr/bin/env python3
"""Automated release gate for Steps D-F (simulated Playtest 2).

Starts one headless dedicated server (default economy mode, NO starter tanks) and five
headless bot clients talking real ENet over localhost:

  BotCommander (Blue)  checks funds, tests poor-Factory refusal, places Refinery, verifies
                       zero unbuilt income, waits for payouts, places Factory, drops rollout
                       waypoint, observes bought tank arrive, saves F8 bundle
  BotEngineer  (Blue)  builds Refinery, tests unbuilt-Factory buy refusal, builds Factory,
                       tests duplicate request_id buy & blocked exit refusal, drives Tank #1
  BotBuyerA    (Blue)  waits at Factory; once Tank #1 clears exit, sends concurrent BUY_VEHICLE
  BotBuyerB    (Blue)  races BotBuyerA on concurrent BUY_VEHICLE -> only 1 tank spawns
  BotSpy       (Red)   tests non-commander refusals; never receives Blue waypoint or economy

Usage: tests/integration/run_playtest2_sim.py [--godot godot] [--project .] [--port 27622]
Exit code 0 = every check passed. Results land in tests/output/p2_*.
"""
import argparse
import json
import os
import subprocess
import sys
import time
from pathlib import Path


KNOWN_BENIGN = [
    "Signal: 'tree_exited', callable: ''",
    "Signal 'tree_exited' is already connected to given callable ''",
]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--godot", default=os.environ.get("GODOT", "godot"))
    ap.add_argument("--project", default=str(Path(__file__).resolve().parents[2]))
    ap.add_argument("--port", type=int, default=27622)
    ap.add_argument("--timeout", type=float, default=180.0)
    ap.add_argument("--exported", action="store_true",
                    help="--godot is an exported game binary (release smoke test): don't pass --path")
    args = ap.parse_args()

    project = Path(args.project).resolve()
    out = project / "tests" / "output"
    out.mkdir(parents=True, exist_ok=True)
    for f in out.glob("p2_*.json"):
        f.unlink()
    base = [args.godot, "--headless"] + ([] if args.exported else ["--path", str(project)])
    addr = f"127.0.0.1:{args.port}"
    logs = {}

    def spawn(name, user_args):
        log = open(out / f"p2_{name}.log", "w")
        logs[name] = log
        return subprocess.Popen(base + ["--"] + user_args, stdout=log, stderr=subprocess.STDOUT)

    server = spawn("server", ["--server", f"--port={args.port}", "--exit-when-empty",
                              f"--test-timeout={args.timeout}", f"--test-out={out / 'p2_server.json'}"])
    deadline = time.time() + 20
    while time.time() < deadline:
        if "SERVER_READY" in (out / "p2_server.log").read_text(errors="replace"):
            break
        if server.poll() is not None:
            print("server exited before becoming ready")
            print((out / "p2_server.log").read_text(errors="replace"))
            return 1
        time.sleep(0.2)
    else:
        print("server did not become ready")
        server.kill()
        return 1

    bots = {
        "commander": ("p2_commander", ["--name=BotCommander", "--team=blue"]),
        "engineer": ("p2_engineer", ["--name=BotEngineer", "--team=blue"]),
        "buyer_a": ("p2_buyer", ["--name=BotBuyerA", "--team=blue"]),
        "buyer_b": ("p2_buyer", ["--name=BotBuyerB", "--team=blue"]),
        "spy": ("p2_spy", ["--name=BotSpy", "--team=red"]),
    }
    procs = {}
    for name, (role, extra) in bots.items():
        procs[name] = spawn(name, [f"--connect={addr}", f"--bot={role}", f"--test-timeout={args.timeout - 10}",
                                   f"--test-out={out / ('p2_' + name + '.json')}"] + extra)
        time.sleep(0.35)

    end = time.time() + args.timeout
    for p in list(procs.values()) + [server]:
        try:
            p.wait(timeout=max(1.0, end - time.time()))
        except subprocess.TimeoutExpired:
            p.kill()
    for log in logs.values():
        log.close()

    ok = True
    print("=" * 64)
    for name in list(bots) + ["server"]:
        path = out / f"p2_{name}.json"
        if not path.exists():
            print(f"[{name}] NO RESULT FILE (see tests/output/p2_{name}.log)")
            ok = False
            continue
        res = json.loads(path.read_text())
        passed = bool(res.get("passed"))
        ok &= passed
        print(f"[{name}] {'PASSED' if passed else 'FAILED'}" + (f" in {res.get('duration_sec')} s" if "duration_sec" in res else ""))
        for cname, val in sorted(res.get("checks", {}).items()):
            print(f"    {'ok ' if val else 'XX '} {cname}")
        for note in res.get("notes", []):
            print(f"    note: {note}")

    server_res = out / "p2_server.json"
    if server_res.exists():
        s = json.loads(server_res.read_text())
        wp_sends = s.get("waypoint_sends_by_peer", {})
        econ_sends = s.get("economy_sends_by_peer", {})
        payouts = s.get("refinery_payout_count", [0, 0])
        purchases = s.get("tank_purchases", [0, 0])
        vcount = s.get("vehicle_count", -1)
        print(f"[server] payouts={payouts}, tank_purchases={purchases}, vehicles={vcount}")
        print(f"[server] waypoint_sends={wp_sends}")
        print(f"[server] economy_sends={econ_sends}")
        if [p for p, c in wp_sends.items() if c[0] > 0 and c[1] > 0]:
            print("[server] XX waypoint leak across teams")
            ok = False
        if [p for p, c in econ_sends.items() if c[0] > 0 and c[1] > 0]:
            print("[server] XX economy leak across teams")
            ok = False
        if payouts[0] < 10 or payouts[1] != 0:
            print(f"[server] XX unexpected payout counts: {payouts}")
            ok = False
        if purchases != [2, 0] or vcount != 2:
            print(f"[server] XX expected exactly 2 Blue tank purchases and 2 vehicles, got purchases={purchases} vehicles={vcount}")
            ok = False

    for name in ["server"] + list(bots):
        text = (out / f"p2_{name}.log").read_text(errors="replace")
        errors = [l for l in text.splitlines() if ("SCRIPT ERROR" in l or l.startswith("ERROR:"))
                  and not any(k in l for k in KNOWN_BENIGN)]
        if errors:
            ok = False
            print(f"[{name}] engine errors:")
            for l in errors[:10]:
                print("    " + l)
    print("=" * 64)
    print("PLAYTEST 2 SIMULATION: " + ("PASSED" if ok else "FAILED"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
