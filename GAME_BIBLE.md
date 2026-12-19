# Game Bible: Aegis Protocol

The living source of truth for what the game *is* and how it should *feel*.
Every session reads this. Update it whenever we learn something about the fun,
and after every major change (update "Current state" and "Current priorities").

## Why this game (market gap, researched 2026-12-19)

See `docs/MARKET.md`. In short, modern-warfare RTS games with real units exist
(Broken Arrow, WARNO), but they are tactical wargames with no base building.
Classic base-building RTS games are coming back (Tempest Rising and several
Generals-style indies), but they use fictional factions. Almost nobody makes
**classic C&C pacing (MCV, harvesting, build queues, superweapons) with real
present-day militaries and a strong single-player skirmish against the AI.**
That gap is what Aegis Protocol fills.

## Core fantasy

You are the commander of a modern combined-arms task force dropped onto
contested ground with one Mobile Construction Vehicle. Deploy it, build a
base in minutes, get the harvesters rolling, and send drones, tanks and
infantry to wipe out the enemy base before they do the same to you. It plays
like the fast, readable base-building RTS games of the 90s, with today's
battlefield: drones, air defense, sensors and, later, electronic warfare.

## Core loop (keep this fun before adding anything)

1. **Build**: deploy the MCV, add power, a refinery, then production.
2. **Harvest**: harvesters bring ore to the refinery, and the ore pays for everything.
3. **Produce**: train infantry and build vehicles and drones that counter what the enemy fields.
4. **Fight**: defend your harvesters and base, then attack-move a wave into the enemy base.
5. **Win** by destroying the enemy Construction Yard and any MCVs (a match takes 6–10 minutes).

## Factions (fictional, no real-world nations)

| | Meridian Accord (blue by default) | Bastion Coalition (red by default) |
|---|---|---|
| Flavor | Precision, speed, sensors, drones | Mass, armor, layered air defense |
| Main tank | **Sabre MBT**: fast (115), accurate, 420 HP, $800 | **Bison Heavy Tank**: slow (80), 650 HP, big gun, $950 |
| Signature | **Kestrel Drone**: flies over everything, only rifles, rockets and flak can hit it | **Flak Track**: rapid-fire anti-air, also shreds infantry |
| Plan for later | Recon drones, satellite uplink, precision-strike support power | EW jammer truck, artillery, thermobaric support power |

Shared: Rifle Squad, Rocket Team, Engineer, Harvester, MCV and every structure.

## Resource system

- **Oil fields**: each base has two fields and there's a contested field in the
  middle. A field is 5 **wells**, each with a pumpjack holding 70–110 loads of
  crude. Wells run dry and don't refill (optional slow seep: `SimTuning.oil_seeps`).
  Pumpjacks block movement and building.
- A **Fuel Tanker** pumps 20 loads × $35 = $700 a trip at a well and unloads
  next to the nearest **Refinery**. Tankers are automatic, spread across wells,
  and skip wells they can't reach.
- **Credits are paid as production progresses**, not up front. With no money,
  production pauses. Cancelling refunds what was paid.
- **Power**: Power Plants make +100 power and the Construction Yard +10. Other
  buildings use power. With low power, production runs at half speed and the
  radar (minimap) shuts off.

## Tech tree

```
Construction Yard (from MCV)
└─ Power Plant
   ├─ Barracks ─────────── Rifle Squad, Rocket Team, Engineer
   │  └─ Guard Turret
   └─ Refinery (+ free Harvester)
      ├─ War Factory ───── Harvester, Sabre MBT / Bison, Flak Track (Bastion)
      └─ Radar Station ─── minimap; with War Factory: MCV, Kestrel Drone (Accord)
```

## Unit roles and counters

Damage is `weapon damage × warhead-vs-armor % × SimTuning.damage_percent`
(table in `scripts/core/rules.gd`).

| Unit | Role | Strong vs | Weak vs |
|---|---|---|---|
| Rifle Squad ($100) | Cheap screen, anti-infantry, can hit drones | Infantry, drones | Tanks |
| Rocket Team ($300) | Anti-armor and anti-air missiles | Tanks, drones | Infantry |
| Engineer ($500) | Captures enemy buildings, fully repairs your own | — | Everything |
| Sabre / Bison | Main battle tanks | Vehicles, buildings | Rocket Teams, massed rockets |
| Kestrel Drone | Fast flying raider/scout | Harvesters, anything without AA | Rifles, rockets, flak |
| Flak Track | Mobile air defense | Drones, infantry | Tanks |
| Guard Turret | Static base defense, range 6 cells | Vehicles | Artillery (later), massed infantry |

## Map design principles

- Point-symmetric (mirrored) maps from a seed, so both sides are always fair.
  `tests/test_sim.gd` checks the mirror and that ore and both bases are reachable.
- Each base has two safe ore fields; a richer contested field in the center
  pulls armies into the middle.
- Rock ridges and lakes make chokepoints but never wall a base off.
- 64×64 cells, start bases in opposite corners. One cell = 2 m on screen.

## Audience and tone

A realistic modern-warfare RTS for teens and adults, not a kids' game. The
kid-friendly studio rule from Summit Scramble does not apply here.

**Decision (2026-12-19): real countries, real militaries, real aircraft.**
The first matchup is the **United States vs Russia**: both have real air forces
and layered air defense, so the strike-vs-air-defense fight works in both
directions, and Russia's Geran-2 (its version of Iran's Shahed) keeps drone
swarms in the game. **Iran comes third** as an asymmetric missiles, drones and
irregular-forces faction. The current Meridian Accord and Bastion Coalition code
factions are placeholders that will become the US and Russia.

**Economy (decided 2026-12-19):** oil fields with pumpjacks and fuel tanker
trucks, not crystals. Tankers pump crude at a well and haul it to a refinery.

**Naming fallback:** use real names for now. If trademarks or a store ever
make that a problem, switch to generalized names that everyone will still
recognize (for example "F-35" becomes a "Lightning-class stealth fighter"). Keep
every player-facing name in `Rules` display names and faction names, never
hard-coded elsewhere, so that rename touches one file.

## Look and sound rules

- Realistic modern military models (vinish.dev pack) on a bright, readable map.
  Readability beats realism: team-colored discs under units, colored base plates
  under buildings, health bars when damaged or selected.
- Destruction should be spectacular and believable: fireballs, smoke columns, wreckage, craters.
- Short, punchy sounds, throttled so big fights don't become noise.

## Controls

| Action | Input |
|---|---|
| Select / box select / add to selection | Left click / drag / Shift |
| Move, attack, harvest, engineer capture | Right click |
| Rally point for a building | Select the building, right click |
| Attack-move | A, then left click |
| Stop / Deploy MCV | S / D |
| Control groups | Ctrl+1–9 to save, 1–9 to recall |
| Build | Click a sidebar button (right click cancels), place when READY |
| Camera | Arrows, screen edge, middle-drag, wheel zoom, Space = home |
| Debug menu | F1 |

## Current state (2026-12-19)

The playable skirmish MVP is done: menu → match vs AI → victory/defeat → play again.
Deterministic integer sim at 15 ticks/s, two factions, 7 structures, 9 units,
harvesting, power, production queues, placement, A* pathing, formations,
attack-move, control groups, rally points, engineers, AI that builds and attacks,
radar minimap, debug menu, and 19 headless tests including a lockstep hash
test. Oil economy (pumpjack wells, fuel tankers). AI vs AI matches end in 4–7
minutes. Prototypes waiting for a decision: air strikes and desert look.

## Current priorities

1. [x] Skirmish MVP: build → harvest → produce → fight → win.
2. [x] Oil economy: pumpjack wells and fuel tankers.
3. [ ] **Pick prototype winners** (`prototypes/airstrike/BRIEF.md`, `prototypes/look/BRIEF.md`):
   how F-35 strikes work (A sorties / B support power / C loitering CAS) and the
   look (A midday / B golden hour / C dust haze). Then promote the winners into the game.
4. [ ] Turn the placeholder factions into the US and Russia (real units, see roster below).
5. [ ] Visual overhaul: desert terrain with hills, photographic sky, particle explosions and smoke,
   rotor and jet animation, then 4K gallery renders.
6. [ ] **Play it and fill in the fun log.** Tune economy speed and unit costs from real play.
7. [ ] Fog of war / shroud (sim-side visibility per player; the AI must respect it too).
8. [ ] Better unit feedback: muzzle flashes, turret facing, death animation for infantry.
9. [ ] More units: IFV, artillery, recon drone, attack helicopter; walls and mines.
10. [ ] One support power per faction (long cooldown).
11. [ ] Smarter AI: scouting, rebuilding, army composition vs what it sees.
12. [ ] More maps (hand-made layouts on top of the seeded generator), then a map editor.
13. [ ] Veterancy (optional).

Future aspirations (documented only, see `docs/MULTIPLAYER.md`): lockstep
multiplayer, campaign, more factions, full tech trees, electronic warfare,
drone swarms, logistics/supply, Steam release (Windows first).

## Known performance notes

- Vehicle models are 10k–36k triangles. That's fine for dozens of units, but for
  hundreds we'll want LODs or lighter models (Kenney and Quaternius CC0 packs are
  good low-poly candidates).
- Sim cost is tiny: a 9-minute AI-vs-AI match simulates headless in about 1.5 s.

## Studio rules (apply to every game)

Lessons learned from earlier games. They hold unless we decide together to change one here.

- **Realistic looks.** Vehicles and objects look realistic in proportions, parts and materials.
- **No private names in the repo.** The repo is public. Private words go one per
  line in the gitignored `.private-words` file; `tools/check_project.py` fails if any appears.
- **Read back before building.** For a new design, say your understanding back in
  plain words and wait for a yes before building it.
- **Fun first.** Core loop before polish. For a new mechanic, build 3–5 scrappy
  prototypes in `prototypes/`, play them, keep the winner and delete the rest.
- **Debug menu early.** Every tuning number gets a live slider (F1).
- **Tests never touch the real save.**
- **Learn from open-source games** in the same genre (OpenRA, 0 A.D., Spring/Beyond All Reason)
  for mechanics and presentation, but never copy another game's names, art, units or maps.
- **Commit and push after each finished step**, when pushing is allowed.
- **Offer to launch the game** after each change (`godot --path .`, or ⌘B in the editor).

## Fun / not-fun log

Write down what you noticed while playing. Be specific about what happened, where, and what you expected.

| Date | Fun 😀 or not 😕 | What happened | What we changed |
|---|---|---|---|
| 2026-12-19 | (AI vs AI only so far) | Economy feels slow: ~$600 banked at 5 min with 7 buildings | Not yet: wait for human play feedback |
| 2026-12-19 | 😕 (AI vs AI) | After switching to oil wells, tankers got stuck when a refinery's dock or a well was blocked, so both sides went broke and stalemated | Tankers unload anywhere next to the refinery and skip unreachable wells; `tests/test_oil.gd` guards it. Matches now end in 4–7 min; Bastion wins 4 of 6 |

## Asset sources and credits

All third-party files are listed in `assets/CREDITS.txt` with source, author,
license and changes. License texts are in `assets/licenses/`.

- 3D models: vinish.dev free 3D models, **CC BY 4.0** (attribution required and
  shown on the start menu).
- Sounds: Kenney Sci-Fi, Impact and Interface Sounds, CC0.
- Terrain textures: ambientCG Grass004, Ground054, Concrete031, Rock030, CC0.
- Aircraft, SAM launchers, AA gun, howitzer, fuel tanker, aircraft shelter,
  drilling rig, gas flare: vinish.dev, CC BY 4.0. Missile: Jarlan Perez via
  poly.pizza, CC BY 3.0 (needs its own credit line).
- Skies: Poly Haven HDRIs (CC0). Desert textures: ambientCG and Poly Haven (CC0).
  Battle sounds: Kenney and OpenGameArt (CC0).
- Procedural (made in code, since no free model exists): oil pumpjack, guard turret,
  Kestrel drone, effects, water.

## Words we've learned

- **RTS**: real-time strategy; everyone plays at the same time, no turns.
- **Tick**: one step of the game simulation; ours runs 15 ticks every second.
- **Deterministic**: same start + same orders = exactly the same game, every time.
- **Lockstep**: multiplayer where every computer runs the same simulation and only shares orders.
- **Pathfinding (A\*)**: how a unit finds its way around rocks and buildings.
