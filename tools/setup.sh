#!/usr/bin/env bash
# WHY: one-time setup after cloning: pinned dev tools + the shared git hooks.
set -euo pipefail
cd "$(dirname "$0")/.."
command -v godot >/dev/null || echo "Install Godot 4.8+ and put 'godot' on PATH (macOS: brew install --cask godot)."
if command -v uv >/dev/null; then uv tool install -q "$(cat tools/requirements.txt)"
else python3 -m pip install --user -r tools/requirements.txt; fi
git config core.hooksPath .githooks
echo "Setup done. Run tools/check.sh to verify."
