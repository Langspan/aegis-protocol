# Aegis Protocol

A modern-military real-time strategy game built in the open with
[Godot 4](https://godotengine.org) and AI coding agents. Deploy your MCV,
build a base, send fuel tankers to the oil fields, and take down the enemy
base with tanks, infantry, drones, air defense and F-35 strikes.

[![Aegis Protocol gameplay: an AI-vs-AI match with air strikes, tank battles and the cinematic camera](docs/media/gameplay.gif)](docs/media/gameplay.mp4)

*A real AI-vs-AI match, nothing staged ([60 s video](docs/media/gameplay.mp4)). Recorded with
`tools/record_match.gd`.*

The **United States** vs **Russia** on a desert battlefield, with Iran planned
as a third faction. Local skirmish against an AI for now. The
simulation is deterministic, so multiplayer can be added later.

## Play

1. Install [Godot 4.8+](https://godotengine.org/download) (standard, not .NET).
2. `godot --path .` (or open `project.godot` and press ⌘B / F5).
3. Pick a side and difficulty, then **Start skirmish**.

| Action | Input |
|---|---|
| Select / box select | Left click / drag (Shift adds) |
| Move, attack, harvest, capture | Right click |
| Attack-move / stop / deploy MCV | A then click / S / D |
| Control groups | Ctrl+1–9, then 1–9 |
| Build | Sidebar buttons (right click cancels); click the map when READY |
| Camera | Arrows, screen edges, middle-drag, mouse wheel, Space = home |
| Debug and tuning menu | F1 |

First moves: press **D** to deploy the MCV, then build a Power Plant, a
Refinery, Barracks and a War Factory.

## Built by a team of AI agents

Almost all of this game is written by AI coding agents working together, with a human
deciding what to build and what is fun:

- **A lead agent** (Claude Code) keeps the plan in [`docs/INDEX.md`](docs/INDEX.md) — every
  mechanic, unit and building, with its status, model and the test that proves it — and
  hands out rows of it.
- **Worker agents** (Antigravity running Gemini, plus Claude sub-agents for model sourcing)
  each take one scope, such as base defenses, artillery, helicopters, weapon systems, the
  cinematic look or campaign prototypes, and build it end to end with tests.
- They all work **in one shared checkout at the same time**. [LangSpan](https://github.com/Langspan)
  tracks which lines each agent wrote, warns agents before they edit the same code, and
  `langspan commit --mine` commits only an agent's own lines.
- **One gate for everyone:** `tools/check.sh` (format, lint, strict types, project rules,
  headless tests, a lockstep determinism check and a balance sweep). The pre-commit hook runs
  it on exactly what is being committed, so one agent's unfinished work can't block or slip
  into another's commit. The lead agent reviews each worker's report and screenshots before
  pushing.
- **Prove it, don't claim it:** sim features come with headless tests; looks come with
  rendered screenshots that the agent must look at; balance comes with AI-vs-AI sweeps.

## Develop

```sh
tools/setup.sh     # once: gdtoolkit + git hooks
tools/check.sh     # format, lint, project rules, strict types, headless tests
```

- `CLAUDE.md`: rules for AI agents working on the project.
- `GAME_BIBLE.md`: design (factions, economy, tech tree, priorities, fun log).
- `docs/ARCHITECTURE.md`, `docs/MULTIPLAYER.md`, `docs/VERIFICATION.md`.
- `tools/screenshot.gd` renders screenshots; `tools/balance_report.gd` plays AI-vs-AI matches headless.

## Credits

- 3D models by [vinish.dev](https://vinish.dev/free-3d-models/),
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
- Sounds by [Kenney](https://kenney.nl) (CC0). Terrain textures by [ambientCG](https://ambientcg.com) (CC0).
- Full per-file list: [`assets/CREDITS.txt`](assets/CREDITS.txt).
- Godot game-dev agent skills from
  [awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills).
