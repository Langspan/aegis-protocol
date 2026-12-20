# Aegis Protocol

A modern-military real-time strategy game built in the open with
[Godot 4.8](https://godotengine.org) (typed GDScript) and AI coding agents: deploy your
MCV, build a base across Desert or Temperate battlefields, pump oil fields and capture
neutral derricks, and defeat the enemy base with combined arms — M1A2 Abrams and T-90M
Proryv tanks, Bradley and BMP-3 IFVs, infantry squads, HIMARS and Msta-S artillery,
layered air defense, UH-60 Black Hawk and Mi-8 helicopter hot drops, F-35A and Su-34
sorties, drones, electronic warfare, and Tier 4 superweapons — zooming seamlessly from a
readable 40 m strategic view with tactical nameplates down to a 4–6 m close-up combat
band. Local skirmish against the AI today (United States vs Russia, with Iran planned
third) on a deterministic integer simulation built so lockstep multiplayer can be added
later without a rewrite.

[![Aegis Protocol gameplay: strategic base and oil field, combined-arms fight with nameplates, and dual-scale zoom into a UH-60 helicopter hot drop](docs/media/gameplay.gif)](docs/media/gameplay.mp4)

*Scripted 1080p showcase ([full 28 s MP4](docs/media/gameplay.mp4)): strategic 40 m base
and oil economy, combined-arms clash with smoke-piercing tactical nameplates, smooth zoom
into a 4–6 m UH-60 Black Hawk / Mi-8 hot drop, and zoom back out. Captured with
`tools/record_readme_media.gd`.*

## Screenshots

| Combined-arms battle (40 m strategic view) | Helicopter hot drop (4–6 m close band) |
|---|---|
| [![Combined-arms fight with tactical nameplates](docs/media/strategic.png)](docs/media/strategic.png) | [![UH-60 Black Hawk hot drop at 5 m close zoom](docs/media/close_hotdrop.png)](docs/media/close_hotdrop.png) |
| **Base & oil field economy** | **Command sidebar & unit detail card** |
| [![US base and active oil field with fuel tankers](docs/media/base_oil.png)](docs/media/base_oil.png) | [![Military command sidebar with active queue and detail card](docs/media/sidebar_detail.png)](docs/media/sidebar_detail.png) |

## Play

1. Install [Godot 4.8+](https://godotengine.org/download) (standard, not .NET).
2. Run `godot --path .` (or open `project.godot` in the Godot editor and press ⌘B / F5).
3. Choose your side (**United States** or **Russia**), **Difficulty**, **AI style**,
   **Biome** (Desert or Temperate), and map, then click **Start skirmish** (or tick
   **Watch AI vs AI** to spectate).

First moves: press **D** to deploy your MCV into a Construction Yard, then build a
**Power Plant**, a **Refinery** (comes with a free Fuel Tanker), a **Barracks**, a
**War Factory**, and a **Radar Station** to unlock main battle tanks and your live
minimap.

### Difficulty

The skirmish menu includes three deterministic AI difficulty levels (plus four AI
personalities — **Rush**, **Boom**, **Tech**, **Turtle**, or **Auto**):

- **Easy**: slower AI think cadence, light early infantry probes held until **7:00**, and
  full armor, air raids, and support strikes held until **10:00** — comfortable pacing for
  learning the base build and tech tree.
- **Normal** *(default)*: balanced skirmish pacing that gives you room to build and expand,
  holding ground probes until **6:00** and full combined-arms attacks, air sorties, and
  support strikes until **8:00**.
- **Hard**: immediate full-tempo pressure from minute one with uncapped attack waves, air
  raids, and support strikes.

### Controls

| Action | Input |
|---|---|
| Select / box select | Left click / drag (`Shift` adds) |
| Move, attack, harvest, board, capture, rally | Right click (`Shift+RMB` queues) |
| Attack-move / stop / deploy or unload | `A` then click / `S` / `D` |
| Repair / sell selected building | `R` / `X` |
| Control groups | `Ctrl+1–9` (or `⌘+1–9`) to save, `1–9` to recall |
| Production tabs & build slots | `F2–F7` tabs; `Q W E T Y U I O F G` slots (right click cancels; click map when READY) |
| Camera pan & zoom (40 m ↔ 4–6 m) | Arrows, screen edges, middle-drag, `Alt`+middle-drag yaw, mouse wheel, `H` / `Space` = home |
| Cinematic follow / free spectator | `C` (follow) / `V` (free fly `WASD`/`QE`, `P`/`Space` pause, `T` slow-mo) |
| Debug, audio mixer & tuning menu | `F1` |

## Built in the open with AI agents

Most of the code and tests are written by parallel AI coding agents coordinated in one
shared checkout, with a human steering design and play-feel:

- [`docs/INDEX.md`](docs/INDEX.md) tracks every mechanic, unit, building, model, and the
  automated test that proves it.
- [`GAME_BIBLE.md`](GAME_BIBLE.md) holds the living design, faction balance, camera bands,
  and presentation rules.
- Every change passes `tools/check.sh` (formatting, lint, strict types, project rules,
  headless tests, and lockstep determinism checks).

## Develop

```sh
tools/setup.sh     # once: gdtoolkit + git hooks
tools/check.sh     # format, lint, project rules, strict types, headless tests
```

- `CLAUDE.md` — engineering rules and architecture layers.
- `docs/ARCHITECTURE.md`, `docs/MULTIPLAYER.md`, `docs/VERIFICATION.md`, `docs/ASSETS.md`.
- `tools/record_readme_media.gd` — captures the README screenshots and 1080p showcase video.
- `tools/balance_report.gd` — runs headless AI-vs-AI balance sweeps.

## Credits

All third-party 3D models, PBR textures, HDRI skies, music, and sound effects are CC0 or
CC-BY licensed. See [`assets/CREDITS.txt`](assets/CREDITS.txt) for the complete per-file
attribution list and `assets/licenses/` for full license texts.
