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
base in minutes, get the fuel tankers rolling, and send jets, drones, tanks and
infantry to wipe out the enemy base before they do the same to you. It plays
like the fast, readable base-building RTS games of the 90s, with today's
battlefield: drones, air defense, sensors and, later, electronic warfare.

## Core loop (keep this fun before adding anything)

1. **Build**: deploy the MCV, add power, a refinery, then production.
2. **Harvest**: fuel tankers pump oil and haul it to the refinery; oil pays for everything.
3. **Produce**: train infantry and build vehicles and drones that counter what the enemy fields.
4. **Fight**: defend your tankers and base, then attack-move a wave into the enemy base.
5. **Win** by destroying the enemy Construction Yard and any MCVs (a match takes 6–10 minutes).

## Factions: United States vs Russia (Iran comes third)

| | United States (blue by default) | Russia (red by default) |
|---|---|---|
| Flavor | Precision, stealth, sensors, drones | Mass, armor, layered air defense |
| Main tank | **M1A2 Abrams**: fast (115), accurate, 420 HP, $800 | **T-90M Proryv**: slower (80), 650 HP, big gun, $950 |
| Strike jet | **F-35A Lightning II**: stealth (air defense must be twice as close), 2 bombs, $1800 | **Su-34 Fullback**: tougher (400 HP), 3 bombs, $1600 |
| Signature | **MQ-9 Reaper** drone: flies over everything | **Pantsir-S1**: mobile air defense, also shreds infantry |

Shared for now: Rifle Squad, Rocket Team, Engineer, Fuel Tanker, MCV and every structure.

### Full roster plan (built a few at a time, each tested and balanced)

| Role | United States | Russia | Status |
|---|---|---|---|
| Rifle infantry | Rifle Squad (M4) | Rifle Squad (AK-12) | ✅ (shared) |
| Anti-tank infantry | Javelin Team | Kornet Team | ✅ (shared, each side's name) |
| Anti-air infantry | Stinger Team | Igla Team | ✅ (shared) |
| Scout car | JLTV | Tigr-M | ✅ (shared) |
| Engineer | Combat Engineer | Sapper | ✅ (shared) |
| Main battle tank | M1A2 Abrams | T-90M Proryv | ✅ |
| Infantry fighting vehicle | M2 Bradley | BMP-3 | planned |
| Air defense vehicle | M-SHORAD | Pantsir-S1 | ✅ Russia only |
| Artillery | M142 HIMARS | 2S19 Msta-S | planned |
| Drone | MQ-9 Reaper | Geran-2 (one-way attack swarm) | ✅ US only |
| Attack helicopter | AH-64 Apache | Ka-52 Alligator | planned |
| Strike jet | F-35A Lightning II | Su-34 Fullback | ✅ |
| Long-range SAM (building) | Patriot | S-400 | planned |
| Support power | Tomahawk strike | Kinzhal strike | planned |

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
   └─ Refinery (+ free Fuel Tanker)
      ├─ War Factory ───── Fuel Tanker, Abrams / T-90M, Pantsir-S1 (Russia)
      └─ Radar Station ─── minimap; with War Factory: MCV, MQ-9 Reaper (US)
         └─ Airfield ───── F-35A (US) / Su-34 (Russia), two jets per airfield
```

## Unit roles and counters

Damage is `weapon damage × warhead-vs-armor % × SimTuning.damage_percent`
(table in `scripts/core/rules.gd`).

| Unit | Role | Strong vs | Weak vs |
|---|---|---|---|
| Rifle Squad ($100) | Cheap screen, anti-infantry, can hit drones | Infantry, drones | Tanks |
| Rocket Team ($300) | Anti-armor and anti-air missiles | Tanks, drones | Infantry |
| Engineer ($500) | Captures enemy buildings, fully repairs your own | — | Everything |
| Abrams / T-90M | Main battle tanks | Vehicles, buildings | Rocket Teams, massed rockets, jets |
| MQ-9 Reaper | Fast flying raider/scout | Tankers, anything without AA | Rifles, rockets, Pantsir |
| Pantsir-S1 | Mobile air defense | Drones, jets, infantry | Tanks |
| F-35A / Su-34 | Bombing sorties from the Airfield: right-click a ground target, a bomb per pass, fly home, rearm one bomb per 4 s | Buildings, infantry, light vehicles | Air defense, rifles and rockets on the way in |
| Guard Turret | Static base defense, range 6 cells | Vehicles | Artillery (later), massed infantry |

## Map design principles

- Point-symmetric (mirrored) maps from a seed, so both sides are always fair.
  `tests/test_sim.gd` checks the mirror and that the oil wells and both bases are reachable.
- Each base has two safe oil fields; a contested field in the center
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
irregular-forces faction. (Done: the code factions are now `usa` and `russia`.)

**Campaign (decided 2026-12-19):** a turn-based world map of real places, nations, roads and
rail, economy and diplomacy wraps the real-time battles: moving into an enemy-held place starts
an Aegis battle there. Whole world, many nations, 150+ units. Skirmish stays as it is.
Design: `docs/CAMPAIGN.md`.

**Economy (decided 2026-12-19):** oil fields with pumpjacks and fuel tanker
trucks, not crystals. Tankers pump crude at a well and haul it to a refinery.

**Naming fallback:** use real names for now. If trademarks or a store ever
make that a problem, switch to generalized names that everyone will still
recognize (for example "F-35" becomes a "Lightning-class stealth fighter"). Keep
every player-facing name in `Rules` display names and faction names, never
hard-coded elsewhere, so that rename touches one file.

## Look and sound rules

- **Decision (2026-12-19): midday desert** (look prototype A): hard sun, real HDRI sky,
  sand and cracked earth, light haze. Most readable from the RTS camera.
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
Deterministic integer sim at 15 ticks/s, the US vs Russia, 8 structures, 13 units,
harvesting, power, production queues, placement, A* pathing, formations,
attack-move, control groups, rally points, engineers, AI that builds and attacks,
radar minimap, debug menu, and 29 headless tests including a lockstep hash
test. Oil economy (pumpjack wells, fuel tankers). Airfields with F-35A / Su-34
bombing sorties (the AI uses them too). Midday desert look with a real sky.
AI vs AI matches end in 4–9 minutes.

## Current priorities

1. [x] Skirmish MVP: build → harvest → produce → fight → win.
2. [x] Oil economy: pumpjack wells and fuel tankers.
3. [x] Prototype winners promoted: airfield sorties (airstrike A) and midday desert (look A).
4. [x] Real factions: United States vs Russia with real unit names.
5. [ ] **Fill out the roster** (table above): IFVs (Bradley / BMP-3), artillery (HIMARS /
   Msta-S), attack helicopters (Apache / Ka-52), AA infantry, US M-SHORAD, Geran-2 swarm.
6. [ ] Visual overhaul: particle explosions, fire and smoke columns, wreckage and craters;
   then 4K gallery renders.
7. [ ] **Play it and fill in the fun log.** Tune economy speed and unit costs from real play.
8. [ ] Fog of war / shroud (sim-side visibility per player; the AI must respect it too).
9. [ ] Better unit feedback: muzzle flashes, turret facing, death animation for infantry.
10. [ ] Walls and mines.
11. [ ] One support power per faction (long cooldown).
12. [ ] Smarter AI: scouting, rebuilding, army composition vs what it sees.
13. [ ] More maps (hand-made layouts on top of the seeded generator), then a map editor.
14. [ ] Veterancy (optional).

The full design index (every mechanic, unit and building, with status, model and test) is
`docs/INDEX.md`; `tools/check_project.py` keeps it in step with `Rules` and the tests.

Future aspirations (documented only, see `docs/MULTIPLAYER.md`): lockstep
multiplayer, campaign, more factions, full tech trees, electronic warfare,
drone swarms, logistics/supply, Steam release (Windows first).

## Known performance notes

- Vehicle models are 10k–40k triangles (`urban_combat_tank` 40.4k, `tank_heavy` 36.5k,
  `howitzer_sp` 34.7k, `ifv` 34.0k); Godot auto-LODs (`meshes/generate_lods=true`) and shadow
  meshes are enabled across all models (`tools/asset_audit.gd`, `tools/ensure_lods.py`,
  `tests/test_assets.gd`). For 100+ unit battles, switch distant vehicles to `MultiMeshInstance3D`
  and decimate dense wheel/track geometry (see `docs/ASSETS.md`).
- Infantry optimization: close squads use full `Skeleton3D` rigs (Grab3D hero soldier decimated
  from 279k → 12.5k tris, 13.2 → 2.08 MB while preserving rig, walk/run and 1k PBR maps;
  vinish.dev soldiers are 16k–17.7k tris). Distant squads should bake Idle/Walk/Run to Vertex
  Animation Textures (VAT) + `MultiMeshInstance3D` (`docs/ASSETS.md`).
- Terrain3D v1.1.0-stable (MIT) was evaluated on Godot 4.8 and blocked: cold headless `--import`
  crashes with SIGABRT (-6) on macOS and headless instantiation logs an `ERROR:` without an active
  camera. We use a native heightmap `ArrayMesh` + PBR splat shader + `MultiMeshInstance3D`
  grass/scrub fallback instead (`scenes/asset_showcase.tscn`).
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
| 2026-12-19 | 😀 (AI vs AI) | After adding tier-3 buildings/units, P1 won 9/9 (top-left `find_spot` put P1's refinery on its oil field and P0's behind its base) and seed 6 stalemated to 30:00 because exact waypoint matching deadlocked crowded tanks/tankers and broke AIs couldn't cancel non-vehicle queues | Added half-cell waypoint arrival tolerance (`SimMovement`), center-scored fair placement + full-queue economy rescue (`AiPlanner`), and stalled-AI army commit; `tests/test_balance.gd` guards it. Seeds 1–10 now end in 4:01–13:23 (median ~7:17) with 0 stalemates (USA 6–4 Russia), zero stat changes |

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
- Starter asset expansion (2026-12-19, verified in `scenes/asset_showcase.tscn`):
  6 additional vinish.dev vehicles (6x6 APC, tracked APC, armored command post, covered cargo
  truck, tactical 4x4, urban combat tank), 3 vinish.dev rigged soldiers (desert soldier, field
  officer, radio operator), 3 vinish.dev buildings under `assets/models/buildings/` (ammo bunker,
  container HQ, army tent) and 2 fortification props (hedgehog, razor wire) — all CC BY 4.0.
  Grab3D high-detail rigged modern soldier (CC0, decimated to 12.5k tris / 2.08 MB in Blender;
  keep cm-scaled `Armature` untouched on import so skinning evaluates at 1.80 m). Two CC0 low-poly
  rifle props from Quaternius via `shooter-asset-library` (1.2k–2.8k tris). Poly Haven
  `grass_medium_01` (CC0, 17 clumps packed into one GLB) for MultiMesh grass. Five ambientCG 1k
  PBR material/terrain sets (`gravel_desert`, `corrugated_steel`, `painted_metal`,
  `weathered_concrete`, `rust_metal`, CC0).
- Asset quality notes & next priorities: Grab3D's soldier is a major visual jump over vinish.dev's
  smooth-shaded soldiers; vinish.dev vehicles remain single-mesh (no separate turret/barrel/wheel
  nodes yet). Highest-impact next free grabs: Sketchfab CC0 `britdawgmasterfunk` Military
  Landvehicle Kit 1.2 & Military Character Kit (blocked on Sketchfab login), bespoke Geran-2 /
  B-2 / Ka-52 models, and turret-separated vehicle meshes.
- Procedural (made in code, since no free model exists): oil pumpjack, guard turret,
  Reaper drone fallback, effects.

## Words we've learned

- **RTS**: real-time strategy; everyone plays at the same time, no turns.
- **Tick**: one step of the game simulation; ours runs 15 ticks every second.
- **Deterministic**: same start + same orders = exactly the same game, every time.
- **Lockstep**: multiplayer where every computer runs the same simulation and only shares orders.
- **Pathfinding (A\*)**: how a unit finds its way around rocks and buildings.
