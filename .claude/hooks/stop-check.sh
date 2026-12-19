#!/usr/bin/env bash
# WHY: blocks Claude from finishing while tools/check.sh fails. Skips the run when
# nothing changed since the last pass, so chatting without edits stays fast.
cd "${CLAUDE_PROJECT_DIR:-$(dirname "$0")/../..}" || exit 0
stamp_file=".godot/last_check_ok"
state="$(git ls-files -z --cached --others --exclude-standard | xargs -0 shasum 2>/dev/null | shasum | cut -d' ' -f1)"
[ -f "$stamp_file" ] && [ "$(cat "$stamp_file")" = "$state" ] && exit 0
if out="$(tools/check.sh 2>&1)"; then
  mkdir -p .godot && echo "$state" > "$stamp_file"
  exit 0
fi
{
  echo "tools/check.sh failed. You are not done: fix the root cause (never weaken a check), then finish."
  echo "$out" | tail -60
} >&2
exit 2
