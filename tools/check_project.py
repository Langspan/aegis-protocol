#!/usr/bin/env python3
"""Project rules that lint can't express. Every failure says how to fix the root cause."""
import json
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LAYERS = {"scripts/core": 0, "scripts/gameplay": 1, "scripts/ui": 2, "scenes": 3}
SAVE_OWNER = "scripts/core/save_store.gd"
NOT_SIM = {SAVE_OWNER, "scripts/core/save_data.gd"}
SAVE_APIS = re.compile(r"user://|FileAccess\.open|ResourceSaver\.save|ConfigFile\.new")
NODE_APIS = re.compile(r"^extends\s+(Node|Node2D|Node3D|Control|CanvasItem)\b|get_node\(|\$[A-Za-z_\"]", re.M)
CORE_NONDETERMINISM = re.compile(
    r"\bfloat\b|\bVector[23]\b(?!i)|\bTime\.|OS\.get_ticks|(?<!\.)\brand[fi]\w*\(|\brandomize\(")
RES_PATH = re.compile(r"res://([\w/.\-]+)")
MAX_CLAUDE_LINES = 200
MAX_CORE_RULES = 8
PRIVATE_WORDS = ROOT / ".private-words"
# WHY: gates run in fresh checkouts without gitignored files, so the deny-list also lives outside the
# repo at a fixed path every checkout can read. A missing list fails the check instead of skipping it.
PRIVATE_WORDS_HOME = Path.home() / ".config" / "aegis" / "private-words"
errors: list[str] = []


def rel(p: Path) -> str:
    return p.relative_to(ROOT).as_posix()


def layer_of(path: str) -> int | None:
    for prefix, level in LAYERS.items():
        if path.startswith(prefix + "/"):
            return level
    return None


def code_and_comment(line: str) -> tuple[str, str | None]:
    quote = None
    for i, ch in enumerate(line):
        if quote:
            if ch == "\\":
                continue
            if ch == quote:
                quote = None
        elif ch in "\"'":
            quote = ch
        elif ch == "#":
            return line[:i], line[i:]
    return line, None


def game_files() -> list[Path]:
    out = []
    for p in ROOT.rglob("*"):
        parts = p.relative_to(ROOT).parts
        if parts[0] in {".git", ".godot", ".claude", "addons"} or not p.is_file():
            continue
        if p.suffix in {".gd", ".tscn", ".tres"}:
            out.append(p)
    return out


def class_names() -> dict[str, str]:
    names = {}
    for p in ROOT.glob("**/*.gd"):
        m = re.search(r"^class_name\s+(\w+)", p.read_text(), re.M)
        if m and ".claude" not in p.parts:
            names[m.group(1)] = rel(p)
    return names


def check_file(p: Path, classes: dict[str, str]) -> None:
    path = rel(p)
    text = p.read_text()
    code_lines = []
    for n, line in enumerate(text.splitlines(), 1):
        code, comment = code_and_comment(line) if p.suffix == ".gd" else (line, None)
        code_lines.append(code)
        if comment and not comment.startswith("##") and not comment.startswith("# WHY:"):
            errors.append(f"{path}:{n}: plain comment. Delete it, or if the intent is truly "
                          "non-obvious, use '# WHY: <reason>' (doc comments '##' are fine).")
    code = "\n".join(code_lines)
    refs = set(RES_PATH.findall(code))
    refs |= {classes[w] for w in re.findall(r"\b[A-Z]\w+\b", code) if w in classes}
    refs.discard(path)

    mine = layer_of(path)
    is_test = path.startswith("tests/")
    is_tool = path.startswith("tools/")
    for ref in refs:
        if ref.startswith("prototypes/") and not (path.startswith("prototypes/") or is_test):
            errors.append(f"{path}: uses {ref}. Game code must not depend on prototypes; "
                          "promote the winning prototype into scripts/ instead.")
        if ref.startswith("tests/") and not is_test:
            errors.append(f"{path}: uses {ref}. Only tests may use test code.")
        theirs = layer_of(ref)
        if mine is not None and theirs is not None and theirs > mine:
            errors.append(f"{path}: depends on higher layer {ref}. Layers flow "
                          "core <- gameplay <- ui <- scenes; pass data down or emit a signal up.")

    if p.suffix == ".gd" and path != SAVE_OWNER and not is_test and SAVE_APIS.search(code):
        if not is_tool or "user://" in code:
            errors.append(f"{path}: touches save files directly. Use SaveData + SaveStore "
                          "(see docs/ARCHITECTURE.md#saving).")
    if mine == 0 and p.suffix == ".gd" and path not in NOT_SIM:
        for n, line in enumerate(code_lines, 1):
            if CORE_NONDETERMINISM.search(line):
                errors.append(f"{path}:{n}: non-deterministic code in the Sim (floats, clock or "
                              "unseeded random). Use ints/Vector2i, sim.tick and sim.rng so "
                              "lockstep multiplayer stays in sync (docs/MULTIPLAYER.md).")
    if mine == 0 and p.suffix == ".gd" and NODE_APIS.search(code):
        errors.append(f"{path}: scripts/core must be plain data/logic (RefCounted/Resource), "
                      "no nodes. Move scene code to scripts/gameplay or scripts/ui.")


def check_claude_md() -> None:
    p = ROOT / "CLAUDE.md"
    lines = p.read_text().splitlines()
    if len(lines) > MAX_CLAUDE_LINES:
        errors.append(f"CLAUDE.md has {len(lines)} lines (max {MAX_CLAUDE_LINES}). "
                      "Turn a rule into a check, or move detail to docs/.")
    in_rules, rules = False, []
    for line in lines:
        if line.startswith("## "):
            in_rules = line.strip() == "## Core rules"
        elif in_rules and re.match(r"^\d+\. ", line):
            rules.append(line)
    if not rules:
        errors.append("CLAUDE.md: missing '## Core rules' numbered list.")
    if len(rules) > MAX_CORE_RULES:
        errors.append(f"CLAUDE.md has {len(rules)} core rules (max {MAX_CORE_RULES}).")
    for r in rules:
        if "[check:" not in r and "[judgment]" not in r:
            errors.append(f"CLAUDE.md rule lacks '[check: ...]' or '[judgment]' tag: {r[:60]}")


def check_orphan_uids() -> None:
    for p in ROOT.rglob("*.uid"):
        if ".godot" in p.parts or ".claude" in p.parts:
            continue
        if not p.with_suffix("").exists():
            errors.append(f"{rel(p)}: leftover .uid for a deleted file. Delete it.")


def check_missing_uids() -> None:
    # WHY: Godot writes a .uid next to every script and shader on import; if it isn't committed,
    # the first import on a clean checkout creates it and LangSpan landing refuses the changed tree.
    for p in game_files() + list(ROOT.rglob("*.gdshader")):
        if p.suffix in {".gd", ".gdshader"} and not Path(f"{p}.uid").exists():
            if not {".godot", ".claude", "addons"} & set(p.relative_to(ROOT).parts):
                errors.append(f"{rel(p)}: missing {p.name}.uid. Run godot --headless --path . --import"
                              " and commit the .uid file with the script.")


def check_private_words() -> None:
    """The repo is public. .private-words (gitignored, one per line) lists names that must never appear."""
    source = next((p for p in (PRIVATE_WORDS_HOME, PRIVATE_WORDS) if p.exists()), None)
    if source is None:
        if os.environ.get("CI") == "true":
            print("note: no private-words list in CI; the local hook and land gate enforce it")
            return
        errors.append(f"no private-words list at {PRIVATE_WORDS_HOME} or .private-words: "
                      "the public-repo privacy check cannot run. Create one (one word per line).")
        return
    words = [w.strip().lower() for w in source.read_text().splitlines() if w.strip()]
    for p in ROOT.rglob("*"):
        parts = p.relative_to(ROOT).parts
        if parts[0] in {".git", ".godot"} or p == PRIVATE_WORDS or not p.is_file():
            continue
        try:
            text = (p.relative_to(ROOT).as_posix() + "\n" + p.read_text()).lower()
        except (UnicodeDecodeError, OSError):
            continue
        for w in words:
            if w in text:
                errors.append(f"{rel(p)}: contains a private word from .private-words. "
                              "This repo is public: use a generic name instead.")


def check_design_index() -> None:
    """docs/INDEX.md must list every unit and building in data/units/*.json, and only name tests that exist."""
    index_path = ROOT / "docs" / "INDEX.md"
    if not index_path.exists():
        errors.append("docs/INDEX.md is missing: it is the design index of every mechanic and unit.")
        return
    index = index_path.read_text()
    units_dir = ROOT / "data" / "units"
    unit_files = sorted(units_dir.glob("*.json")) if units_dir.exists() else []
    if not unit_files:
        errors.append("data/units/*.json: no unit data files found.")
    for uf in unit_files:
        try:
            payload = json.loads(uf.read_text())
        except json.JSONDecodeError as exc:
            errors.append(f"{rel(uf)}: invalid JSON ({exc}).")
            continue
        units = payload.get("units")
        if not isinstance(units, list):
            errors.append(f"{rel(uf)}: missing 'units' array.")
            continue
        for entry in units:
            if not isinstance(entry, dict) or not entry.get("id"):
                continue
            def_id = str(entry["id"])
            if f"`{def_id}`" not in index:
                errors.append(
                    f"docs/INDEX.md: no row for `{def_id}` (it is in {rel(uf)}). Add it."
                )
    rules = (ROOT / "scripts" / "core" / "rules.gd").read_text()
    for def_id in re.findall(r'_(?:unit|building|add)\("(\w+)"', rules):
        if f"`{def_id}`" not in index:
            errors.append(f"docs/INDEX.md: no row for `{def_id}` (it is in Rules). Add it.")
    tests = "\n".join(p.read_text() for p in (ROOT / "tests").glob("*.gd"))
    for name in sorted(set(re.findall(r"`(test_\w+)`", index))):
        if f"func {name}(" not in tests:
            errors.append(f"docs/INDEX.md names `{name}`, but no test has that name.")


def main() -> int:
    check_private_words()
    check_design_index()
    check_orphan_uids()
    check_missing_uids()
    classes = class_names()
    for p in game_files():
        check_file(p, classes)
    check_claude_md()
    for e in errors:
        print("RULE  " + e)
    print(f"check_project: {len(errors)} problem(s)")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
