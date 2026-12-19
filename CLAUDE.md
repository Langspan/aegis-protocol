# Aegis Protocol

A modern-military real-time strategy game in Godot 4 (typed GDScript): build a
base, pump oil, train combined-arms forces, destroy the enemy base. Local
skirmish only for now, built so lockstep multiplayer can be added later
without a rewrite. Public repo: https://github.com/Langspan/aegis-protocol.

@GAME_BIBLE.md

## Core rules

Rules are checks first. Prose is only for what no tool can enforce, and each
`[judgment]` rule is a candidate to become a check (see "Corrections").

1. **Done means `tools/check.sh` passes.** Format, lint, strict types, project rules, headless tests. A Stop hook blocks finishing while it fails. Never weaken a check to get green; fix the root cause. [check: tools/check.sh, Stop hook, pre-commit, CI]
2. **The Sim is deterministic plain data.** `scripts/core` has no nodes, no floats in sim state, no wall-clock time, no unseeded randomness, and changes only through `Sim.issue(Command)`. This is what makes multiplayer possible later. [check: tools/check_project.py, tests/test_sim.gd lockstep hash]
3. **Prove it works.** Write or extend a test first where practical (Sim tests are fast: drive a match with Commands). For looks, run `tools/screenshot.gd` and look at the images. [check: tests/, judgment for feel]
4. **Respect the layers.** `scripts/core` (sim) ← `scripts/gameplay` (3D view) ← `scripts/ui` (input, HUD) ← `scenes`. Views read the Sim; only Commands write it. `prototypes/` is never imported. [check: tools/check_project.py]
5. **No plain comments.** Names and tests explain code. Use `##` doc comments for APIs, or `# WHY: <reason>` for non-obvious intent. [check: tools/check_project.py]
6. **Small, focused changes; fun first.** One idea per change, game playable after every change. Build the core loop (build → harvest → produce → fight) before polish. For a new mechanic, build 3–5 scrappy variants in `prototypes/` and ask which is most fun. [judgment]
7. **Licensed assets only.** CC0 or CC-BY (credited) with source, author and license in `assets/CREDITS.txt` and the license text in `assets/licenses/`. Nothing unclear. [judgment]
8. **The Game Bible is the source of truth.** Read `GAME_BIBLE.md` first. After any major change, update "Current state" and "Current priorities". Write design decisions and play feedback there, not in chat. [judgment]

## Commands

```sh
tools/check.sh                                     # the gate (run before saying done)
godot --path .                                     # play
godot --headless --path . -s res://tests/run_tests.gd               # tests only
godot --path . -s res://tools/screenshot.gd -- <out_dir> [ticks] [seed]   # look at it
godot --headless --path . -s res://tools/balance_report.gd -- [aggression] [seeds...]
gdformat scripts tests prototypes                  # auto-format (also runs after edits)
tools/setup.sh                                     # one-time: dev tools + git hooks
```

After adding a `class_name`, run `godot --headless --path . --import` once so
Godot's class cache knows it (otherwise "Identifier not declared" errors).

## Where things go

- `scripts/core/` the Sim: `Sim`, `SimOrders`, `SimEconomy`, `SimHarvest`,
  `SimCombat`, `SimMovement`, `SimAir` (jet sorties), `AiController`, `Rules` (all unit/building stats),
  `MapData`, `Pathing`, `Command`, `Entity`, `PlayerState`, `SimTuning`, `Fx`.
- `scripts/gameplay/` 3D view: `Game` (sim clock), `WorldView`, `EntityView`,
  `TerrainView`, `WorldLook` (sky, sun, haze), `Effects`, `RtsCamera`, `ModelLibrary`, `WorldSpace`.
- `scripts/ui/` `PlayerInput` (mouse/keys → Commands), `Sidebar`, `Minimap`,
  `Hud`, `StartMenu`, `DebugMenu` (F1), `main.gd` (wiring).
- New unit or building: add it in `Rules`, give it a model role in
  `assets/models/manifest.json` (or a fallback in `ModelLibrary`), add a test.
- Balance numbers live in `Rules`; match-level knobs in `SimTuning` (debug menu sliders).
- Details: `docs/ARCHITECTURE.md`, `docs/MULTIPLAYER.md`, `docs/VERIFICATION.md`, `docs/ASSETS.md`.

## Asset rules

- **Public repo = free CC0 or CC-BY only.** Verify the license on the source page (or embedded
  glTF metadata) before committing; log every file in `assets/CREDITS.txt` and keep license text
  in `assets/licenses/`. Skip anything non-commercial, unclear, or login-walled.
- **Paid packs never enter the public repo.** If we ever purchase commercial asset packs, store
  them in a separate private assets submodule (or private overlay repo), never committed here.
- **Import & audit:** prefer self-contained `.glb` and 1k PBR textures; run
  `godot --headless --path . -s res://tools/asset_audit.gd` and ensure `meshes/generate_lods=true`
  (`tests/test_assets.gd` checks every manifest path and 20% AABB size match).

## Vehicle quality rules

- **No raw flat vehicles:** every vehicle role ships `<role>_hq.glb`, decimated `<role>_lod1.glb`
  (~35–55% tris, wheels/tracks reduced aggressively), and `assets/models/vehicles/prefabs/<role>.tscn`
  generated via `tools/blender/upgrade_vehicles.py` and shaded via `VehicleMaterials` (`vehicle_pbr.gdshader`).
- **Textures & licensing:** keep CC0 PBR textures in `assets/textures/materials/` (1k default, 2k
  hero tanks only); preserve original CC-BY attribution plus exact `"Changes:"` in `assets/CREDITS.txt`.
- **Import pitfall:** never name a Blender/glTF mesh node `*_vehicle` (Godot converts `_vehicle`
  into a `VehicleBody3D` rigidbody). Verify with `tests/test_vehicle_models.gd` and `scenes/vehicle_showcase.tscn`.

## Working with us

- The user often prompts by voice. Work out the intent, make the change, then
  explain in plain words what changed and how to try it. Ask only when a
  choice really matters.
- Studio rules from earlier games (and the template) are defaults, not law:
  this game's Game Bible overrides them. This game is not aimed at kids.
- Load skills from `.claude/skills/`, starting with `router`.
- Follow the "Studio rules" in the Game Bible: lessons from earlier games.
- Commit messages say what changed in the game ("Make harvesters faster").
- Ask before pushing unless told to push.

## Corrections

When we correct you, make it stick, preferring options in this order:
1. A check (lint rule, `check_project.py` rule, or test) so it can't happen again.
2. An update to `GAME_BIBLE.md` (design intent, fun/not-fun notes).
3. A project skill in `.claude/skills/` for a repeatable workflow.
4. Only then, a new line here. Keep the core rules at 8 or fewer.
