#!/usr/bin/env bash
# WHY: formats every GDScript file Claude writes so style never needs a prose rule.
f="$(python3 -c 'import json,sys; print(json.load(sys.stdin).get("tool_input",{}).get("file_path",""))')"
case "$f" in *.gd) command -v gdformat >/dev/null && gdformat -q "$f" 2>/dev/null ;; esac
exit 0
