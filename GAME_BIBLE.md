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
| Infantry fighting vehicle | M2 Bradley | BMP-3 | ✅ |
| Air defense vehicle | M-SHORAD | Pantsir-S1 | ✅ |
| Artillery | M142 HIMARS | 2S19 Msta-S / TOS-1A | ✅ |
| Drone | MQ-9 Reaper | Geran-2 (one-way attack swarm, x5) | ✅ |
| Electronic warfare | — | Krasukha EW (jams drones & radar) | ✅ Russia only |
| Attack helicopter | AH-64 Apache | Ka-52 Alligator | ✅ |
| Strike jet | F-35A Lightning II | Su-34 Fullback | ✅ |
| Long-range SAM (building) | Patriot | S-400 | ✅ |
| Support power | Tomahawk strike | Kinzhal strike | ✅ |
| Superweapon (Tier 4) | Strategic Command (B-2 Spirit) | Iskander-M Site | ✅ |

## Resource system

- **Oil fields**: each base has two safe fields (85–105 loads/well, running dry around minute
  6–8 in a normal game), two richer mid-map expansion fields per side (145–190 loads/well), and a
  contested center field (210–260 loads/well), plus two flank Oil Derricks ($30 every 2 s = $900/min).
  A field is 5 **wells**; wells run dry and don't refill (optional slow seep: `SimTuning.oil_seeps`).
  Pumpjacks block movement and building.
- **Expanding**: players can place a **forward Refinery** beside any explored oil well (which also
  grants build radius for expansion defenses) or build an **MCV** ($2000 at War Factory) to deploy a
  second Construction Yard. Multiple War Factories / Barracks speed up unit production (+50% per
  extra factory, up to 250%) so expanded economies translate directly into larger armies.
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
   ├─ Barracks ─────────── Rifle Squad, Rocket Team, AA Team, Engineer
   │  └─ Guard Turret, AT Bunker, Point Defense
   └─ Refinery (+ free Fuel Tanker; can also be placed forward beside explored oil)
      ├─ War Factory ───── Early mech: Fuel Tanker, MCV ($2000), Scout Car ($400), IFV ($550), M-SHORAD / Pantsir
      └─ Radar Station ─── Minimap, Tomahawk/Kinzhal; Mid tier: Abrams ($800) / T-90M ($1000), Snipers, Reaper / Geran-2, HIMARS / Msta-S
         ├─ Airfield ───── Late tier: F-35A ($1650) / Su-34 ($1550), two jets per airfield
         ├─ Helipad ────── Late tier: Apache / Ka-52 ($1100), Transport Heli
         └─ Tech Center ── Patriot / S-400, Delta / Spetsnaz, Krasukha EW, TOS-1A → Tier 4 Strategic Command / Iskander-M
```

**Early / mid / late progression reasoning (2026-12-19):** previously Abrams ($800) and T-90M ($950)
unlocked immediately at War Factory alongside IFVs ($600), so early mechanized skirmishes were
skipped and T-90M (650 HP, 85 dmg) outperformed Abrams (420 HP, 55 dmg) heavily (Russia 8–2 USA).
Gating MBTs behind `War Factory + Radar` gives Scout Cars ($400) and Bradley/BMP-3 IFVs ($550) a
real early-game role; tuning Abrams (500 HP, 62 dmg, $800) vs T-90M (620 HP, 84 dmg, $1000) keeps
T-90M stronger 1v1 while making equal-cost armies even; moving TOS-1A to `Tech Center`, raising
Geran-2 to $550, and slightly lowering Apache/Ka-52 ($1100) and jet costs ($1650/$1550) shifts late
armies cleanly toward combined arms, air power and superweapons.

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
- 96×96 cells (was 64×64), start bases in opposite corners about 100 cells apart. Each side has two
  safe base fields and two expansion fields toward the middle. One cell = 2 m on screen.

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

## Readability, scale and camera (decided 2026-12-19, standing goals)

Judge every model, map and effect **from the default camera first**. Close-up and cinematic views are
a bonus; if something looks great close up but unreadable at play zoom, it is wrong.

### Camera bands (dual-scale: readable strategy, cinematic close up)

One number drives presentation: the **presentation blend** `t` from the camera distance
(`t = 1` at the strategic camera and above, `t = 0` at close zoom, smooth in between, about 14–40 m).
Team-color strength, the small size boost for units, VFX opacity and density, and post-processing all
read `t`, so the game is clean when you play and dense and cinematic when you lean in.

| Band | Distance | Pitch | What it is for | Presentation |
|---|---|---|---|---|
| Overview | 60–80 m | 60° | Watching a whole front | `t = 1`: strongest team color, units drawn up to 1.2× size, thinnest smoke, no DOF |
| **Strategic (default)** | **40 m** (30–60) | **55°** | **Normal play; judge everything here first** | `t = 1`: as above, units 1.1× |
| Tactical | 14–30 m | eases 55° → 40° | Micro in a fight | `t` blends toward real proportions and fuller effects |
| Close | 4–14 m | eases 40° → 15° | Watching the battle like a film | `t = 0`: real proportions, full VFX, DOF, stronger grading |
| Free / spectator | any | free | Pause, orbit, fly through, slow motion | As close, plus a free camera |

Field of view 45° vertical. `RtsCamera.DEFAULT_ZOOM` = 40 m (about 33 m high); at 16:9 the default
view shows about 30 × 20 cells (60 × 40 m), a third of the map width. The existing cinematic follow
camera (C) is one of the spectator tools.

### Scale and spacing (1 cell = 2 m)

| Thing | Guideline |
|---|---|
| Skirmish map | 96 × 96 cells (192 m) for 1v1; base to base at least 60 cells (about 3 screens) |
| Map layout | Each base: 2 safe oil fields. Between bases: expansion fields and capturable derricks on each side, one contested center field, open ground for fronts, chokepoints from rock and water |
| Buildings | Model fills ≤ 85% of its footprint. The AI leaves a 1-cell lane between its buildings |
| Vehicles | 1.0–1.4 cells long (tanks 1.3, scout cars 0.9, artillery and launchers 1.3–1.4) |
| Infantry | Soldier ≈ 1.1 m tall drawn; a squad stays within one cell |
| Aircraft | Drawn larger than life (jets ≈ 1.8 cells) and well above the ground so they read as air |
| Size on screen at default zoom, 1080p | Tank ≥ 70 px long, soldier ≥ 22 px tall, a 2×2 building ≥ 110 px wide |

### Readability rules

1. **Ownership first.** Every unit and building shows its team color in two ways: the ground ring/plate,
   and team color on the model itself (a painted band or top surfaces). Team colors are the most
   saturated things on screen; terrain and props stay muted.
2. **Silhouette over surface detail.** From above, each unit class has its own outline: tanks (long
   gun on a turret), IFVs (boxy, short gun), artillery (long tube or launcher box), air defense
   (radar or missile racks), trucks (cab + bed), infantry (small clusters). Units that only differ in
   surface detail get a different silhouette or size.
3. **Hierarchy.** Units and their status > buildings > resources > terrain > props and ambient effects.
   Props never sit on bases, oil fields or main lanes, and stay low-contrast and sparse.
4. **Status at a glance.** Health bars on selected and damaged units. Buildings show unpowered,
   producing (progress) and damaged states; tankers show working vs idle; oil wells show how full
   they are.
5. **Orders always answer.** Selection is a bright bracket or ring; a move order flashes a marker on
   the ground, an attack order flashes the target; every accepted order plays a short sound.

### VFX rules (dual-scale)

Every effect is built in layers, and each layer has a strategic and a close setting chosen by `t`:

| Layer | Close (`t = 0`) | Strategic (`t = 1`) |
|---|---|---|
| Muzzle flash, tracer | Bright, with a flash light and heat shimmer | Bright and small, no light |
| Impact: sparks, dust, debris chunks | Dense, physical, debris bounces and stays | Small puff, a few sparks |
| Explosion: flash, fireball, shockwave | Full fireball, shockwave dust ring, flying debris | Flash ≤ 0.5 s, fireball ≤ 1.5 s |
| Smoke: hits, wrecks, burning buildings | Thick plumes that drift and linger, lit by fire | Thin, low, fades within about 6 s; at most about 12 sources |
| Lingering battlefield haze | Light haze over long fights | Barely visible |
| Ground marks: scorch, craters, track marks, debris | Persist all match | Persist all match |

- At the strategic camera a unit is never hidden by smoke or fire for more than about a second.
- **Battlefield persistence:** scorch marks, craters, debris and wrecks build up so the ground shows the
  history of the fight. They are flat or low (decals and small meshes), pooled, and the oldest fade
  out once a cap is reached (about 256 marks), so they never block the view.
- Burning buildings: flames and smoke only below 50% health; more of both up close.
- Camera shake is small, only for big nearby blasts, and off in the spectator camera.

### Lighting and post-processing

- Dynamic sun with shadows, SSAO, glow for fire and muzzle flashes, filmic tonemap and a desert grade.
- Strategic (`t = 1`): clean and neutral, no DOF, light SSAO, little fog, shadows tuned for contrast.
- Close (`t = 0`): stronger grade, DOF on the focus point, volumetric dust and smoke lit by fire,
  fuller SSAO and contact shadows.
- Post-processing never hides ownership or health at the strategic camera.

### LOD strategy

| Level | When | Budget |
|---|---|---|
| LOD0 (hero) | Closer than about 30 m | Vehicles ≤ 40k triangles, soldiers ≤ 20k, 2K textures for hero units, 1K for others; full PBR (normal, roughness, metal, AO, weathering, per-unit variation) |
| LOD1 | 30–120 m | 35–55% of LOD0; still has turret, gun and wheels as separate parts |
| LOD2 / far | Beyond 120 m | Simple meshes; infantry as baked animation (VAT) in MultiMesh |

Transitions fade instead of popping. Props beyond about 120 m drop shadows. Every new model ships
LOD0 and LOD1 and must look convincing at the close band, not only from above.

### Performance targets

60 fps at 1080p on a mid-range PC with 200 units, 100 projectiles and active effects on screen; the
sim stays a small part of the frame. Use LODs, MultiMesh for repeated props and infantry far away,
and pooled effects.

### Current gaps against these goals (2026-12-19)

| Goal | Gap |
|---|---|
| Camera | Default was 34 m and not written down; no rule for judging assets from it |
| Scale and spacing | Fixed first: map was 64 × 64 cells with bases about 61 cells apart (diagonal); now 96 × 96, about 100 apart, with expansion fields. Unit and building visual scale not yet re-tuned |
| Readability | Vehicles in desert camo look alike from above; team color only on the ground disc; IFV, AA and artillery silhouettes are close to tanks |
| Density | Seeded props and ground cover add clutter near bases and lanes |
| VFX | Black smoke from burning buildings blankets the view in big fights |
| Feedback | Orders play a sound but have no ground marker |
| Economy clarity | Unpowered buildings and idle tankers aren't shown on the unit; well fill level not shown |
| Strategic space | One seeded generator; now 9 oil fields (2 safe + 2 expansions per side, 1 center) and 2 flank derricks. No hand-made maps yet |
| Performance | Never measured with 200 units |

## Design pillars (what players value in great RTS games, adopted 2026-12-19)

From StarCraft, Red Alert 2, Age of Empires 2, Warcraft 3 and Company of Heroes. These are standing
goals; every system is judged against them.

1. **Core loop: economy → production → army → expansion → combat.** The player almost always has
   something useful to do.
2. **Several ways to win.** Early pressure, fast expansion, teching and defensive play are all viable;
   no single build dominates.
3. **Expansion tension.** Staying on one base forever is a risk, not the default: base oil runs out
   and the richest oil is in contested ground.
4. **Readability and control come first** (see "Readability, scale and camera"). Orders answer at
   once; pathing is sensible; damage, health and ownership read at a glance.
5. **Scale and pacing.** Room for front lines and maneuver; a clear early, mid and late game with
   shifting army compositions; positioning and decisions matter more than APM.
6. **Economy and base building feel good.** Harvesting is active and understandable, the base visibly
   grows, and power and production status read from the default camera.
7. **Distinct units and counters.** Every unit has a role and a look you can tell apart at normal
   zoom; composition beats raw numbers.
8. **Faction personality.** Even with real militaries: voice lines, visual identity, playstyle
   leanings (US precision and air power, Russia mass, armor and layered air defense).
9. **A strong skirmish AI.** Challenging but understandable; different personalities.
10. **Longevity.** Map variety and room for modding (data-driven rules and maps).
11. **Atmosphere.** Sound, feedback and the feeling of building and commanding a force are satisfying
    in single-player.
12. **Dual-scale presentation.** Clear at the strategic camera, a convincing modern battlefield up
    close (see camera bands, VFX, lighting and LOD rules above).

### Where we stand against the pillars (2026-12-19)

| Pillar | Now | Biggest gap |
|---|---|---|
| Core loop | Works end to end; AI-vs-AI games run 6–12 min | No human play notes yet; downtime and pacing unmeasured |
| Several ways to win | Tiers 1–4, armor and penetration counters, strikes and superweapons | The AI plays one build; balance only measured by AI mirror matches |
| Expansion tension | Wells run dry; 2 expansion fields per side and 2 derricks since the bigger map | Base oil may last too long; AI doesn't expand on purpose; no forward refinery play |
| Readability and control | Ack sounds, health bars, ground discs; default camera defined | Team color only on discs; similar silhouettes; no order markers; heavy smoke |
| Scale and pacing | Map 96 × 96, bases about 100 cells apart | Unit and building scale not re-tuned; early/mid/late compositions not designed |
| Economy and base building | Tankers, pumpjacks, power, derricks | Power and production status not shown on buildings; idle tankers not flagged |
| Distinct units and counters | 40+ units with weapon and armor stats | Several vehicles look alike from above |
| Faction personality | Real names, unique units per side | No voice lines, music or faction UI identity |
| Skirmish AI | Blind fog-honest AI with 4 distinct personalities (`rush`, `boom`, `tech`, `turtle`) selectable via seed (`auto`) or Start Menu; scouts & expands with forward refineries/MCVs, defends expansions, fans out in fog to finish games | Smarter tactical micro (focus fire, kiting, counter-picking enemy army comps) still future work |
| Longevity | Seeded map generator | No hand-made maps; rules live in code, not data files |
| Atmosphere | Kenney and OpenGameArt sounds, desert sky and haze | No music, voices or ambient battle sound |
| Dual-scale presentation | Upgraded PBR vehicles with LOD1, split turrets, kitted soldiers, cinematic follow camera, wrecks and craters | Zoom stops at 22 m; no zoom-based pitch, post or VFX; no free camera; pumpjacks and some buildings are crude |

### Next steps, most important first

1. **Readability pass with the presentation blend:** team color on models, unit scale and silhouettes,
   fewer props, order markers, power/production/tanker status icons, VFX scaled by `t`, 200-unit perf probe.
2. **Dual-scale camera and look:** zoom down to 4 m with the pitch curve, free spectator camera (pause,
   orbit, fly, slow motion), post-processing and VFX layers driven by `t`, persistent battlefield marks.
3. **Core loop and strategy:** expansion tension (smaller base fields, richer contested fields, forward
   refineries), AI personalities (rush, boom, tech, turtle) that can each win, and a human playtest
   session logged in the fun log.
4. **Faction personality and atmosphere:** unit voice acknowledgements per faction, music, ambient
   battle sound, faction UI accents (licensed CC0/CC-BY or original only).
5. **Longevity:** hand-made maps on top of the generator, then move unit stats from `Rules` code into
   data files for modding.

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
Deterministic integer sim at 15 ticks/s, the US vs Russia, 17 structures, 26 units,
harvesting, power, production queues, placement, A* pathing, formations,
attack-move, control groups, rally points, engineers, specialists, transports,
support powers (Tomahawk / Kinzhal), Tier-4 superweapons (Strategic Command B-2 Spirit /
Iskander-M Site with warnings, countdowns and minimap pings), Geran-2 x5 one-way drone swarms,
Krasukha EW drone/radar jamming, deterministic sim-side fog of war / shroud (black shroud, grey
fog with last-known building ghosts, smooth 3D overlay, fog-aware minimap, spectate/F1 toggle,
and blind scouting AI), 3-rank unit veterancy (XP from kills, chevrons over units and stats panel,
modest damage/armor/rate bonuses, slow Elite self-heal), AI that scouts, builds and attacks with
all tiers, radar minimap, debug menu, and 98 headless tests including lockstep hash checks covering
visibility and veterancy. Oil economy (pumpjack wells, fuel tankers, capturable neutral derricks).
Airfields with F-35A / Su-34 bombing sorties and Helipads with Apache / Ka-52 / transports. Midday
desert look with a real sky. Blind AI vs AI matches on the 96x96 map end in 5:09–11:12 (median
7:53, plus one 18:20 outlier) across seeds 1–10 with 0 stalemates (both sides win; Russia 8–2 USA).

## Current priorities

1. [x] Skirmish MVP: build → harvest → produce → fight → win.
2. [x] Oil economy: pumpjack wells and fuel tankers.
3. [x] Prototype winners promoted: airfield sorties (airstrike A) and midday desert (look A).
4. [x] Real factions: United States vs Russia with real unit names.
The ranked plan now lives in "Design pillars" → "Next steps"; the list below is the older roadmap.

5. [x] **Fill out the roster** (table above): IFVs (Bradley / BMP-3), artillery (HIMARS /
   Msta-S / TOS-1A), attack helicopters (Apache / Ka-52), AA infantry, US M-SHORAD, Geran-2 swarm,
   Krasukha EW, and Tier-4 superweapons (Strategic Command B-2 / Iskander-M Site).
6. [ ] Visual overhaul: particle explosions, fire and smoke columns, wreckage and craters;
   then 4K gallery renders.
7. [ ] **Play it and fill in the fun log.** Tune economy speed and unit costs from real play.
8. [x] Fog of war / shroud (sim-side visibility per player; the AI respects it and scouts).
9. [ ] Better unit feedback: muzzle flashes, turret facing, death animation for infantry.
10. [ ] Walls and mines.
11. [x] One support power per faction (long cooldown: Tomahawk / Kinzhal) + Tier-4 superweapons.
12. [ ] Smarter AI: scouting, rebuilding, army composition vs what it sees.
13. [ ] More maps (hand-made layouts on top of the seeded generator), then a map editor.
14. [x] Veterancy (3 ranks with chevrons, modest bonuses, Elite slow self-heal).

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
- Terrain3D v1.1.0-stable (MIT) is installed in `addons/terrain_3d` (Windows/Linux/macOS binaries,
  editor plugin enabled), re-tested 2026-12-19 on Godot 4.8: cold and warm headless import are clean.
  Give a Terrain3D node its camera (`set_camera`) before it enters the tree, or it logs an `ERROR:`
  headless. Guarded by `tests/test_terrain3d.gd`. The match map still uses `TerrainView`'s heightmap
  mesh; moving the map onto Terrain3D (clipmap LOD, painted texture layers, sculpted ridges) is next.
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
| 2026-12-19 | 😀 (AI vs AI) | Added support powers (Tomahawk / Kinzhal), Tier-4 superweapons (Strategic Command B-2 / Iskander-M Site), Geran-2 x5 one-way drone swarms, and Krasukha EW jamming | 10-seed balance sweep (aggression 5, seeds 1–10) ended in 4:36–7:33 (median 5:56) with 0 stalemates (USA 7–3 Russia); `tests/test_strikes.gd` guards all 4 mechanics and counters |
| 2026-12-19 | 😀 (AI vs AI) | Added sim-side fog of war / shroud (`SimFog`, smooth depth-projected `FogView`, last-known building ghosts, fog-aware minimap, spectate/F1 toggle, blind scouting AI) and 3-rank unit veterancy (`SimVeterancy`, chevrons, Elite self-heal). Initially P0 won 10/10 because top-left `find_spot` tie-breaking plus refinery dock overlap gave P0 zero-drive unloads while P1's refinery sat behind base | Added mirror-symmetric `find_spot` tie-breaking + 2-cell refinery dock oil margin (`AiPlanner`), symmetric scout waypoints + Geran/heli recon (`SimFog`/`AiStrikes`/`AiHelis`), and modest non-snowballing veterancy bonuses. Isolated 10-seed sweep on 96x96 map (aggression 5, seeds 1–10) ended in 5:09–11:12 (median 7:53, one 18:20 outlier) with 0 stalemates and both sides winning (Russia 8–2 USA); `tests/test_fog_veterancy.gd` guards both features |
| 2026-12-19 | 😀 (AI vs AI) | Core loop & strategy pass: tuned map oil tiers (base 85–105 drying ~6–8 min, expansions 145–190, center 210–260, derricks $30/2s), added fog-honest forward refineries and practical $2000 MCV expansion, multi-factory production speed bonus, early/mid/late unit gates (MBTs behind Radar, TOS-1A behind Tech Center, balanced Abrams vs T-90M), and 4 AI personalities (`rush`, `boom`, `tech`, `turtle`) in `StartMenu` & `tools/balance_report.gd -- pairs` | 24-match personality-pair sweep (aggression 5, seeds 1–2, both sides) ran 6:26–13:27 with 0 stalemates, 48/48 AI expansions, balanced factions (USA 14–10 Russia), and all 4 styles winning (`rush` 8/12, `boom` 8/12, `tech` 5/12, `turtle` 3/12); `tests/test_coreloop.gd` guards every mechanic |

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
- Sketchfab kitbashes (2026-12-19, `britdawgmasterfunk` on Sketchfab, CC BY 4.0):
  - **Realistic faction infantry** (`tools/blender/kitbash_infantry.py`, `infantry_head_builder.py`,
    all CC0 1.0): Cycles-baked Grab3D's 800k-tri / 4K soldier (`grab3d.com`, CC0) onto Grab3D's
    24-bone cm-scaled Armature (CC0) and fitted MakeHuman/MPFB2 `hm08` anatomical heads, 5
    asymmetric facial morph shape keys per faction, two-surface wet eyeballs, `eyebrow012` cards,
    and Mindfront/MakeHuman CC0 male skins in two distinct variants — `soldier_us` (Desert
    Multicam/Coyote OCP, 22.9k LOD0 / 4.95k LOD1) and `soldier_ru` (dark EMR/Ratnik green, 22.9k
    LOD0 / 4.95k LOD1) — with 2K face albedo/normal/ORM+stubble+SSS maps, `sss_mode_skin` skin
    shading, per-soldier `instance uniform` variation, two-handed rifle `Idle_Gun`/`Idle_Gun_Pointing`/
    `Idle_Gun_Shoot`/`Run`/`Walk` animations, and retargeted Quaternius SWAT `Death` animation.
    Shared `Skeleton3D`/`AnimationLibrary`/materials keep 200+ soldiers fast (`tests/test_detail.gd`,
    `tests/test_sketchfab_kitbash.gd`, `tests/test_infantry_heads.gd`).
  - **Priority close-up vehicles & AA** (`tools/blender/kitbash_tank_guns.py` + `vehicle_detail_lib.py`):
    rebuilt `tank_urban` (M1A2 Abrams on vinish.dev `military/battle-tank.glb`), `tank_heavy`
    (T-90M Proryv on `modern_main_battle_tank.glb`), `ifv` (M2 Bradley / BMP-3 on `ifv.glb`),
    `aa_vehicle` (Pantsir-S1 on `anti_aircraft_tank.glb`), and `aa_vehicle_us` (M-SHORAD Stryker
    on vinish.dev `military/apc-8x8.glb` with 8 separate `Wheel_*` nodes) using Sketchfab
    `Military Landvehicle Kit 1.2` + `M2 .50cal machinegun` (CC BY 4.0) and original hard-surface
    details: 120mm/125mm/25mm/30mm guns, Relikt ERA arrowhead cheeks & rear fuel drums (T-90M),
    TUSK reactive skirts & packed bustle stowage (Abrams), elevated twin-tube TOW pod & troop
    hatches (IFV), 12-tube SAM pods (Pantsir), and RIwP quad-Stinger + twin-Hellfire + MHR radar
    panels (M-SHORAD). All 5 priority vehicles stay strictly ≤ 40k LOD0 tris with 40–46% LOD1
    fade transitions, cross-part baked COLOR_0 AO/wear, 2K Poly Haven (`metal_plate`,
    `rusty_metal_04`, `brown_mud_dry`) & ambientCG (`Metal046B`, `Rubber004`, `Fabric030`) CC0 PBR
    textures for the three hero roles (`tank_urban`, `tank_heavy`, `ifv`), and per-vehicle
    `instance uniform vec4 vehicle_var` weathering variation in `vehicle_pbr.gdshader`.
- Asset quality notes & next priorities: US/Russia infantry and the 5 priority vehicles (Abrams,
  T-90M, IFV, Pantsir-S1, M-SHORAD 8x8) are upgraded with LOD0 ≤ 40k, 35–55% LOD1, 2K hero PBR,
  and separate turrets/guns/radars/wheels. Next highest-impact asset grabs: bespoke Geran-2 /
  B-2 / Ka-52 / tracked TOS-1A / 8x8 Iskander TEL.
- Procedural (made in code, since no free model exists): oil pumpjack, guard turret,
  Reaper drone fallback, effects.

### Vehicle model audit & quality status (2026-12-19)

All 21 vehicle models under `assets/models/vehicles/` (originally single-mesh `vinish.dev` CC BY 4.0
GLBs with tiny 256–512 px embedded textures) were upgraded in Blender 5.3.1 (`tools/blender/upgrade_vehicles.py`,
`split_turrets.py`, `kitbash_tank_guns.py`, `vehicle_detail_lib.py`) with cross-part baked geometric
AO, convex edge-wear, height mud/dust gradients, vertical rain/oil streaks, shared CC0 Poly Haven &
ambientCG PBR textures (`scripts/gameplay/vehicle_materials.gd` + `vehicle_pbr.gdshader`: **2K**
across armor, steel, rust/tracks, mud/dust, rubber & canvas for priority heroes `tank_urban`,
`tank_heavy`, `ifv`; **1K** for other vehicles), per-vehicle `instance uniform vec4 vehicle_var`
platoon variation (sun-fade, wear, mud density, UV offset without breaking material sharing),
smooth fade-mode LOD transitions (`0–31 m` ±3 m fade LOD0, `31–260 m` LOD1), and Godot prefabs
(`assets/models/vehicles/prefabs/`). Priority budgets enforced in `tests/test_vehicle_models.gd`:
**LOD0 ≤ 40k tris**, **LOD1 35–55%** with separate `Hull`/`Turret`/`Gun`/`Muzzle` (plus 8 separate
`Wheel_*` nodes on M-SHORAD and spinning `AaRadarBar` on AA vehicles). Verified in
`scenes/vehicle_showcase.tscn` and repeatable 1080p capture tool `tools/vehicle_quality_shots.gd`.

| Role | In-game unit(s) | Original GLB | HQ → LOD1 tris | Scale (`size_m`) | Status & quality notes | MultiMesh |
|---|---|---|---|---|---|---|
| `tank_heavy` | T-90M Proryv | `modern_main_battle_tank.glb` | 37.4k → 16.5k (44%) | 4.2×5.2×11.5 m | Hero (2K PBR + variation) + split Hull/Turret/Gun/Muzzle + Relikt ERA arrowhead cheeks/glacis/skirts, twin rear fuel drums, slat cage, 125mm gun, CITV, RCWS MG, smoke launchers & tow cables | High (LOD1) |
| `tank_light` | (reserve MBT) | `light_recon_tank.glb` | 23.2k → 8.3k (36%) | 2.8×4.0×5.6 m | Upgraded (2K PBR); light recon stand-in | High (LOD1) |
| `tank_urban` | M1A2 Abrams | `battle_tank.glb` | 34.2k → 14.0k (41%) | 4.1×4.7×10.5 m | Hero (2K PBR + variation) + native split Hull/Turret/Gun/Muzzle + 120mm M256 gun, Sketchfab M2 .50cal, CITV, TUSK reactive skirts, packed bustle stowage (bags/boxes/jerry cans/tarp), smoke launchers & cables | High (LOD1) |
| `ifv` | M2 Bradley / BMP-3 | `ifv.glb` | 31.5k → 14.3k (46%) | 3.6×4.6×7.5 m | Hero (2K PBR + variation) + split Hull/Turret/Gun/Muzzle + 25mm Bushmaster, elevated twin-tube TOW pod, BRAT appliqué skirts, roof troop hatches, CIV optics, bustle stowage, trim vane & cables | High (LOD1) |
| `aa_vehicle` | Pantsir-S1 | `anti_aircraft_tank.glb` | 28.5k → 13.1k (46%) | 3.7×4.0×6.8 m | Upgraded (1K PBR + variation) + split Hull/Turret/Gun/Muzzle/AaRadarBar + twin 6-tube 57E6 SAM pods (12 tubes), EO ball, spinning phased-array radar, skirts & stowage | Low |
| `aa_vehicle_us` | M-SHORAD Stryker | `apc_8x8.glb` | 25.0k → 10.7k (43%) | 3.2×4.2×8.1 m | Upgraded (1K PBR + variation) + native split Hull/Turret/Gun/Muzzle/AaRadarBar + 8 separate `Wheel_*` nodes + RIwP quad-Stinger & twin-Hellfire pods, 30mm gun, 4-corner MHR radars & stowage | Low |
| `howitzer_sp` | 2S19 Msta-S | `howitzer_sp.glb` | 34.7k → 12.4k (36%) | 3.6×5.4×11.3 m | Upgraded (1K PBR); strong tracked SP artillery silhouette | Low |
| `rocket_artillery` | M142 HIMARS (+ TOS-1A stand-in) | `rocket_artillery.glb` | 12.1k → 4.4k (36%) | 3.0×4.8×8.2 m | Upgraded (1K PBR); good HIMARS truck; **recreate tracked TOS-1A separately** | Low |
| `recon` | JLTV / Tigr-M | `armored_scout_car.glb` | 7.6k → 2.9k (38%) | 2.6×3.8×5.6 m | Upgraded (1K PBR); clean 4x4 scout silhouette | High (LOD1) |
| `fuel_tanker` | Fuel Tanker | `military_fuel_tanker_6x6.glb` | 14.1k → 5.5k (39%) | 3.0×4.7×8.4 m | Upgraded (1K PBR); realistic 6x6 tanker | High (LOD1) |
| `mcv` | MCV | `communications_shelter_truck.glb` | 10.1k → 4.0k (39%) | 2.9×7.0×6.1 m | Upgraded (1K PBR); clear comms truck silhouette | Low |
| `harvester` | (fallback) | `military_dump_truck_6x6.glb` | 13.0k → 5.0k (39%) | 3.0×4.5×7.9 m | Upgraded (1K PBR); clean 6x6 dump truck | Medium |
| `ballistic_launcher` | Iskander-M (planned) | `rocket_on_erector_trailer.glb` | 7.9k → 3.3k (42%) | 3.1×6.3×8.0 m | Upgraded (1K PBR); weak towed-trailer stand-in — **recreate as 8x8 Iskander TEL** | Low |
| `sam_launcher` | Patriot / S-400 pad | `towed_rocket_launcher.glb` | 7.4k → 3.7k (50%) | 2.5×2.4×4.8 m | Upgraded (1K PBR); good pad launcher | Low |
| `aa_gun` | C-RAM / Tor-M2 | `twin_anti_aircraft_gun.glb` | 10.4k → 4.5k (43%) | 4.1×3.0×5.5 m | Upgraded (1K PBR + canvas); towed AA gun stand-in | Low |
| `howitzer` | (towed artillery) | `towed_howitzer.glb` | 7.5k → 4.0k (53%) | 4.2×3.3×10.1 m | Upgraded (1K PBR); good static field gun | Low |
| `apc_wheeled` | (extra APC) | `apc_6x6.glb` | 13.1k → 4.7k (36%) | 2.9×4.5×7.8 m | Upgraded (1K PBR); clean 6x6 APC | High (LOD1) |
| `apc_tracked` | (extra APC) | `tracked_armored_carrier.glb` | 22.5k → 8.0k (36%) | 2.8×4.0×5.2 m | Upgraded (1K PBR); M113/MT-LB silhouette | High (LOD1) |
| `command_vehicle` | (EW/HQ candidate) | `armored_command_post.glb` | 26.4k → 9.4k (36%) | 3.4×5.5×6.2 m | Upgraded (1K PBR); strong armored comms/EW stand-in | Low |
| `cargo_truck` | (logistics prop) | `covered_cargo_truck_4x4.glb` | 11.0k → 4.4k (40%) | 2.9×4.6×6.6 m | Upgraded (1K PBR + canvas); clean 4x4 truck | High (LOD1) |
| `light_utility` | (scout alt) | `tactical_utility_4x4.glb` | 10.8k → 4.4k (41%) | 2.6×3.8×5.7 m | Upgraded (1K PBR + tan canvas); JLTV-like 4x4 | High (LOD1) |

- **Current status:** All 5 priority combat vehicles (Abrams, T-90M, IFV, Pantsir-S1, M-SHORAD 8x8) now ship separate `Hull`/`Turret`/`Gun`/`Muzzle` (plus 8 separate `Wheel_*` on M-SHORAD and spinning `AaRadarBar` on AA), LOD0 ≤ 40k tris, 41–46% fade LOD1, 2K hero PBR, and per-vehicle instance variation.
- **Next highest-impact vehicles to upgrade:** (1) **TOS-1A** (dedicated tracked thermobaric rocket chassis separate from HIMARS), (2) **Iskander-M TEL** (8x8 ballistic missile transporter-erector-launcher), (3) **BMP-3** (separate Russian IFV mesh distinct from M2 Bradley).

## Words we've learned

- **RTS**: real-time strategy; everyone plays at the same time, no turns.
- **Tick**: one step of the game simulation; ours runs 15 ticks every second.
- **Deterministic**: same start + same orders = exactly the same game, every time.
- **Lockstep**: multiplayer where every computer runs the same simulation and only shares orders.
- **Pathfinding (A\*)**: how a unit finds its way around rocks and buildings.
