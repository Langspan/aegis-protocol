#!/usr/bin/env python3
"""Ensure Godot .glb.import and .gltf.import files generate LODs and shadow meshes.

Usage:
    python3 tools/ensure_lods.py          # report any missing LOD flags
    python3 tools/ensure_lods.py --apply  # enable meshes/generate_lods & shadow meshes
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent / "assets" / "models"
REQUIRED_FLAGS = {
    "meshes/generate_lods": "true",
    "meshes/create_shadow_meshes": "true",
}


def process_import(path: Path, apply: bool) -> list[str]:
    text = path.read_text()
    changes: list[str] = []
    updated = text
    for key, val in REQUIRED_FLAGS.items():
        desired = f"{key}={val}"
        pattern = re.compile(rf"^{re.escape(key)}=.*$", re.M)
        if pattern.search(updated):
            if desired not in updated:
                updated = pattern.sub(desired, updated)
                changes.append(f"set {desired}")
        else:
            updated = updated.rstrip() + f"\n{desired}\n"
            changes.append(f"added {desired}")
    if apply and changes:
        path.write_text(updated)
    return changes


def main() -> int:
    apply = "--apply" in sys.argv[1:]
    imports = sorted(list(ROOT.rglob("*.glb.import")) + list(ROOT.rglob("*.gltf.import")))
    needs_update = 0
    for imp in imports:
        changes = process_import(imp, apply)
        if changes:
            needs_update += 1
            verb = "UPDATED" if apply else "NEEDS_FIX"
            print(f"{verb}  {imp.relative_to(ROOT)}: {', '.join(changes)}")
    print(f"Checked {len(imports)} model import files ({needs_update} needed LOD/shadow fixes).")
    return 0 if apply or needs_update == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
