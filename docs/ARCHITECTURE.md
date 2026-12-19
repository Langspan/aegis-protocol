# Architecture & Verification

## Verification pyramid

Adapted from Lauren Tan's (@poteto) "All Code Is Slop (Except Mine)" talk. The
most trusted, deterministic layers sit at the bottom, and prose rules are the
smallest layer at the top:

| Layer | What we use | Where |
|---|---|---|
| Codebase shape | Layered folders, one save path, tunables in one Resource | `scripts/`, `tools/check_project.py` |
| Static analysis | Strict GDScript (untyped code is a compile error), `gdlint`, `gdformat` | `project.godot [debug]`, `gdlintrc` |
| Tests | Headless integration and property-style tests | `tests/`, `tests/run_tests.gd` |
| Feedback loop | One gate everywhere: Claude Stop hook, git pre-commit, GitHub Actions | `tools/check.sh`, `.claude/settings.json`, `.githooks/`, `.github/workflows/` |
| Runtime | In-game debug menu with live tuning (build it early), the Godot MCP server | `scripts/ui/`, `.mcp.json` |
| Prose (smallest) | 8 core rules in CLAUDE.md, each tagged `[check]` or `[judgment]` | `CLAUDE.md` |

Godot exits with code 0 even when scripts fail to parse, so `tools/check.sh`
scans Godot's output for errors and doesn't trust the exit code alone.

## What `tools/check.sh` runs

1. `gdformat --check` on `scripts/`, `tests/`, `prototypes/`.
2. `gdlint` with the rules in `gdlintrc`.
3. `tools/check_project.py`: layers, no plain comments, one save path, no nodes
   in `scripts/core`, CLAUDE.md size and rule tags, leftover `.uid` files, and
   private words from the gitignored `.private-words` file.
4. `godot --headless --import`: strict typing and parse errors.
5. `tests/run_tests.gd`: every `tests/test_*.gd`, headless.

## The big picture

```
PlayerInput ─┐                         ┌─> WorldView (3D, interpolated)
AiController ┼─ Command ─> Sim.step() ─┼─> Sidebar / Minimap / Hud
(NetSession) ┘   (15 ticks/s, ints)    └─> events -> Effects (tracers, smoke, sound)
```

`Sim` is the whole match as plain data. Each tick: apply due Commands, let AIs
think (every 15 ticks), then `SimEconomy` (power, production, ore regrowth),
`SimHarvest`, `SimCombat` (targeting, shooting, engineers), `SimMovement`
(paths, separation), remove the dead, check victory. Systems are static
functions over the Sim so each stays small and testable. See `docs/MULTIPLAYER.md`
for why it's integer-only and Command-driven.

Units: positions are milli-cells (`Fx.ONE` = 1000 per cell). A cell is
`WorldSpace.CELL_SIZE` = 2 world units. Speeds are milli-cells per tick.

## Layers

```
scripts/core      the Sim: plain data + rules (RefCounted/Resource, no nodes, no floats)
   ↑
scripts/gameplay  3D view of the Sim: Game clock, WorldView, models, camera, effects
   ↑
scripts/ui        input → Commands, sidebar, minimap, HUD, menus, debug menu
   ↑
scenes/           .tscn wiring everything together
prototypes/       throwaway experiments, never imported by the above
tests/            may use anything
```

A file may use its own layer or lower ones. To talk "up" a layer, emit a signal.
`tools/check_project.py` enforces this through both `res://` paths and `class_name` references.

## Tuning

Unit and building stats live in `Rules` (`scripts/core/rules.gd`). Match-level
knobs (starting credits, income %, build speed %, damage %, AI aggression) live
in `SimTuning`, a Resource of `@export_range` ints; the F1 debug menu builds a
slider per field automatically.

## Saving

There's one pattern, and the check script enforces it.

- `SaveData` (`scripts/core/save_data.gd`) holds every saved field, along with
  `to_dict()`, `from_dict()` and `migrate()`. `from_dict` never trusts its input.
  Wrong types, negative numbers or NaN all fall back to safe defaults.
- `SaveStore` (`scripts/core/save_store.gd`) is the only code that touches
  `user://` or file I/O. It stores readable JSON at `user://save.json` and writes
  atomically (write a temp file, then rename it over the real one).
- Tests never touch the player's save: `tests/run_tests.gd` points
  `SaveStore.default_path` at a test file before running anything.

```gdscript
var save := SaveStore.load_data()
save.best_score = maxi(save.best_score, run_score)
SaveStore.save_data(save)
```

To add a field:
1. Add a typed var to `SaveData`.
2. Write it in `to_dict()` and read it defensively in `from_dict()`.
3. If old saves need converting, bump `VERSION` and add an `if v < N:` step in `migrate()`.
4. Extend `tests/test_save.gd`.

Why JSON and not SQLite or a Resource? Progress is usually a few numbers. JSON is
human-readable, diffable and safe to load. Godot `.tres` resources can run
embedded scripts when loaded, so they're unsafe for save files.

## CI

`.github/workflows/checks.yml` installs the pinned `gdtoolkit` and Godot
4.8-stable for Linux, then runs `tools/check.sh` on every push and PR.

## Gotchas (learned on earlier games)

- **Fast tests:** run Godot with `--fixed-fps 60` (exact 1/60 s steps, as fast
  as the CPU allows). `Engine.time_scale` makes each physics step bigger, which
  changes the simulation, so don't use it for speed.
- **Moving a physics body instantly:** use `PhysicsServer3D.body_set_state` for
  transform and velocities, so it works mid-crash or while the body sleeps.
- **Don't overwrite physics velocities every tick.** It fights the engine.
  Change them only when they're actually over a limit.
- **Trimesh/CSG ground is a hollow skin:** cap extreme speeds and add a rescue
  for anything that ends up under the ground.
- **Scratch scripts and screenshots** must point `SaveStore.default_path` at a
  scratch file, or they overwrite the player's real save.
- **Red-team tests:** mash random inputs for minutes of game time across several
  seeds, and check invariants every tick (finite numbers, inside the world, no
  soft-locks, restarts land at the start). Test every tuning slider at both ends.
