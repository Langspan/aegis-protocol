# Multiplayer aspirations (not built yet)

Everything is local today. **Do not add networking code** until we decide to.
But every change must keep this path open.

## The plan: deterministic lockstep

RTS games send *orders*, not unit positions. Every peer runs the same `Sim`
and applies the same `Command`s on the same tick, so they stay identical.

What is already in place:

| Need | Where |
|---|---|
| All state in one plain-data object | `Sim` (`scripts/core/`) with no nodes |
| Integer-only sim (no float drift between CPUs) | `Fx`, milli-cell `Vector2i` positions, int `SimTuning`; enforced by `tools/check_project.py` |
| Seeded randomness | `Sim.rng` (map seed); AI uses it, nothing else random |
| Every change is a Command | `Sim.issue()`; `PlayerInput` and `AiController` both only produce Commands |
| Commands are serializable | `Command.to_dict()` / `from_dict()` (tested round-trip) |
| Commands scheduled by tick | `Command.tick`; `Sim` applies them at that tick |
| Desync detection | `Sim.state_hash()`; `tests/test_sim.gd` checks two runs match |
| Fixed tick independent of frame rate | `Game` steps at `Rules.TICKS_PER_SECOND` (15) |
| View interpolation | `Entity.prev_pos` + `Game.alpha` |

## What adding it will take

1. A `NetSession` node beside `Game` that collects local Commands, stamps them
   with `tick + INPUT_DELAY` (2–3 ticks), exchanges them with peers, and only
   lets `Game` step tick N when every peer's commands for N have arrived.
2. Exchange `state_hash()` every ~30 ticks; on mismatch, stop and report.
3. Match settings (`SimTuning`, seed, factions) agreed before start.
   The F1 debug cheats edit the Sim directly and must be disabled online.
4. AI players run inside the Sim on every peer (already deterministic).
5. Fog of war is per-player in the Sim, but every peer still simulates everything.

## Known risks to check before going online

- `AStarGrid2D` uses floats internally. It is deterministic on one build, but
  cross-platform builds (Windows vs macOS vs ARM) need a desync soak test, or a
  small integer A* in `Pathing` to replace it.
- `hash()` in `state_hash()` is per-engine-version: all peers must run the same build.
- Dictionary iteration order is insertion order in Godot, so entity order is
  deterministic as long as entities are only created inside `Sim.step()`.

## Server-authoritative alternative

If we ever want hot-join or cheat resistance, the same `Sim` can run on a
headless server (`godot --headless`) that broadcasts snapshots. Commands stay
the input format either way, which is why everything goes through them.
