#!/usr/bin/env bash
# Unified local & CI quality gate for frontline-command-proto.
# Usage:
#   ./tools/dev_quality.sh [fast|full] [--godot <binary>]
set -euo pipefail

MODE="fast"
GODOT="${GODOT:-godot}"

while [ "$#" -gt 0 ]; do
  case "$1" in
    fast|full)
      MODE="$1"
      shift
      ;;
    --godot)
      shift
      if [ "$#" -eq 0 ]; then
        echo "ERROR: --godot requires a binary path" >&2
        exit 2
      fi
      GODOT="$1"
      shift
      ;;
    -h|--help)
      echo "Usage: ./tools/dev_quality.sh [fast|full] [--godot <binary>]"
      exit 0
      ;;
    *)
      echo "ERROR: Unknown argument '$1'. Expected 'fast', 'full', or '--godot <binary>'." >&2
      exit 2
      ;;
  esac
done

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> [1/4] Architecture gate self-tests"
python3 -m unittest tests/tools/test_check_architecture.py

echo "==> [2/4] Architecture & ratchet audit"
python3 tools/check_architecture.py
ARCH_SUMMARY="$(python3 tools/check_architecture.py --summary)"

echo "==> [3/4] Strict GDScript check (warnings are errors)"
./tools/check_scripts.sh "$GODOT"

echo "==> [4/4] GDScript unit tests"
"$GODOT" --headless --path . -s tests/run_unit_tests.gd

echo "DEV_QUALITY_FAST: PASS | ${ARCH_SUMMARY}"

if [ "$MODE" = "full" ]; then
  echo "==> [5/6] Playtest 1 ENet multi-process simulation (Steps A-C)"
  python3 tests/integration/run_playtest1_sim.py --godot "$GODOT"

  echo "==> [6/6] Playtest 2 ENet multi-process simulation (Steps D-F)"
  python3 tests/integration/run_playtest2_sim.py --godot "$GODOT"

  echo "DEV_QUALITY_FULL: PASS | ${ARCH_SUMMARY}"
fi
