# Aegis Protocol

A modern-military real-time strategy game built in the open with
[Godot 4](https://godotengine.org) and AI coding agents. Deploy your MCV,
build a base, send fuel tankers to the oil fields, and take down the enemy
base with tanks, infantry, drones, air defense and F-35 strikes.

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
