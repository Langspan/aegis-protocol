#!/usr/bin/env bash
# WHY: one gate for humans, Claude's Stop hook, the pre-commit hook and CI.
# Godot exits 0 even when scripts fail to parse, so its output is scanned for errors.
set -uo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-godot}"
GD_DIRS=(scripts tests prototypes)
LOG="$(mktemp)"; trap 'rm -f "$LOG"' EXIT
fail=0

step() { printf '\n== %s\n' "$1"; }
godot_ok() {
  "$GODOT" --headless --path . "$@" >"$LOG" 2>&1; local code=$?
  if [ $code -ne 0 ] || grep -qE 'SCRIPT ERROR|^ERROR:|Parse Error|Failed to load' "$LOG"; then
    grep -E -A2 'SCRIPT ERROR|ERROR|FAIL|Parse Error|Failed' "$LOG" | head -60; return 1
  fi
}

step "format (gdformat --check)"
gdformat --check "${GD_DIRS[@]}" || { echo "Fix: run 'gdformat ${GD_DIRS[*]}'"; fail=1; }

step "lint (gdlint)"
gdlint "${GD_DIRS[@]}" || fail=1

step "project rules (layers, comments, saves, CLAUDE.md)"
python3 tools/check_project.py || fail=1

step "godot import (types + parse errors)"
godot_ok --import && echo "import clean" || fail=1

step "tests (headless)"
if godot_ok --fixed-fps 60 -s res://tests/run_tests.gd; then grep -E '^  (ok|FAIL)|tests,' "$LOG"; else fail=1; fi

echo
if [ $fail -ne 0 ]; then echo "CHECKS FAILED"; exit 1; fi
echo "ALL CHECKS PASSED"
