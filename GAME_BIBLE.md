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

## Factions: United States, Russia & Iran (+ National Campaign Variants)

| | United States (blue) | Russia (red) | Iran (emerald) |
|---|---|---|---|
| Flavor | Precision, stealth, sensors, drones | Mass, armor, layered air defense | Asymmetric missiles, drone swarms, cheap irregulars |
| Main tank | **M1A2 Abrams**: fast (115), accurate, 500 HP, $800 | **T-90M Proryv**: tough (620 HP), heavy gun, $1000 | **Zulfiqar-3** ($680, lighter armor) & **Karrar MBT** ($860, Tier-3) |
| Strike jet | **F-35A Lightning II**: stealth, 2 bombs, $1650 | **Su-34 Fullback**: tough (400 HP), 3 bombs, $1550 | **HESA Kowsar**: light, cheap ($1150), 2 guided bombs |
| Signature | **MQ-9 Reaper** UCAV & **B-2 Spirit** | **Pantsir-S1**, **TOS-1A** & **Krasukha EW** | **Shahed-136** (×6 swarm), **Fateh-110 TEL**, **Bavar-373 SAM** |

All unit and building definitions live in deterministic JSON data files under `data/units/` (`shared.json`, `usa.json`, `russia.json`, `iran.json`, `poland.json`, `ukraine.json`, `china.json`, `uk.json`, `france.json`, `germany.json`, `turkey.json`, `india.json`, `north_korea.json`, `belarus.json`), loaded into integer `Rules` structures by `RulesLoader`. National campaign rosters extend a base faction via `extends` + `replaces` purely in data (**162 total units/buildings across 13 nations**, surpassing the 150+ goal).

### Full roster (162 units/buildings across 13 nations)

| Role | United States | Russia | Iran | Status |
|---|---|---|---|---|
| Rifle infantry | Rifle Squad (M4) | Motor Rifle Squad (AK-12) | IRGC Ground Force / Basij Militia | ✅ |
| Anti-tank infantry | Javelin Team | Kornet Team | Toophan ATGM Team | ✅ |
| Anti-air infantry | Stinger Team | Igla Team | Misagh-2 Team | ✅ |
| Specialist infantry | Delta Operators | Spetsnaz | Quds Force Saboteur | ✅ |
| Scout / MRAP / gun truck | JLTV | Tigr-M | ZU-23 Technical / Toofan MRAP | ✅ |
| IFV / wheeled carrier | M2 Bradley / Stryker Dragoon | BMP-3 / BMPT Terminator | Boragh IFV | ✅ |
| Light / fire-support armor | M10 Booker | — | Zulfiqar-3 Tank | ✅ |
| Main battle tank | M1A2 Abrams | T-90M Proryv / T-14 Armata | Zulfiqar-3 / Karrar MBT | ✅ |
| Air defense vehicle | M-SHORAD Stryker / AN/TWQ-1 Avenger | Pantsir-S1 / Tor-M2 | ZU-23 Technical / Sayyad Tactical SAM | ✅ |
| Artillery / TEL | M142 HIMARS / M109A7 Paladin | 2S19 Msta-S / TOS-1A / 2S7M Malka | Kowsar MLRS / Fajr-5 / Raad-2 / Fateh-110 TEL | ✅ |
| Drones & loitering | MQ-9 Reaper / Switchblade 600 (×4) | Geran-2 (×5) / Lancet-3 (×4) | Ababil-3 / Mohajer-6 / Shahed-129 / Shahed-136 (×6) / Arash-2 (×3) | ✅ |
| Electronic warfare | — | Krasukha EW | — | ✅ |
| Attack helicopter | AH-64 Apache / AH-1Z Viper | Ka-52 Alligator / Mi-28NM Havoc | AH-1J Toufan | ✅ |
| Strike jet | F-35A Lightning II / F-15EX Eagle II | Su-34 Fullback / Su-57 Felon | HESA Kowsar / Su-22 Fitter (IRGC) | ✅ |
| Long-range SAM | Patriot Battery | S-400 Triumf | Bavar-373 SAM | ✅ |
| Support power | Tomahawk Strike | Kinzhal Strike | Qiam-1 Strike | ✅ |
| Superweapon (Tier 4) | Strategic Command (B-2 Spirit) | Iskander-M Site | Missile City Silo (Shahab-3) | ✅ |

**National campaign variants (pure JSON data in `data/units/`, 81 variants across 10 nations):**
- **Poland (`poland.json`, base `usa`, 8 variants):** Grot Rifle Squad, Piorun MANPADS, KTO Rosomak, BWP Borsuk IFV, K2PL Black Panther, Leopard 2PL, AHS Krab 155 mm, Homar-K MLRS.
- **Ukraine (`ukraine.json`, base `usa`, 7 variants):** Stugna-P ATGM, Kozak-2M MRAP, BTR-4 Bucephalus, BM Oplot-M, 2S22 Bohdana 155 mm, Heavy Bomber Drone (Baba Yaga), FPV Drone Swarm.
- **China (`china.json`, base `russia`, 9 variants):** Dongfeng Mengshi, ZBD-04A IFV, Type 99A MBT, PGZ-09 SPAAG, PCL-181 155 mm SPH, PHL-16 MLRS, Wing Loong II UCAV, J-20 Mighty Dragon, HQ-9B SAM Battery.
- **United Kingdom (`uk.json`, base `usa`, 8 variants):** British Rifle Section (SA80A3), Starstreak HVM Team, Jackal 2 MWMIK, Ajax Armored Recon IFV, Challenger 3 MBT, AS-90 155 mm SPH, Stormer HVM, Eurofighter Typhoon FGR4.
- **France (`france.json`, base `usa`, 8 variants):** French Infantry Squad (HK416F), Akeron MP ATGM Team, EBRC Jaguar, VBCI 8×8 IFV, Leclerc XLR MBT, CAESAR 155 mm SPH, Eurocopter Tiger HAD, Dassault Rafale.
- **Germany (`germany.json`, base `usa`, 8 variants):** Panzergrenadier Squad (G36), Fennek Recon Vehicle, SPz Puma IFV, GTK Boxer CRV, Leopard 2A8 MBT, Flakpanzer Gepard, PzH 2000 155 mm, IRIS-T SLM Battery.
- **Turkey (`turkey.json`, base `usa`, 9 variants, wired into campaign neutral reinforcements):** Turkish Infantry Squad (MPT-76), BMC Kirpi II MRAP, Otokar Tulpar IFV, Altay MBT, ASELSAN Korkut SPAAG, T-155 Firtina SPH, Bayraktar TB2 UCAV, Bayraktar Akinci UCAV, HISAR-O+ SAM Battery.
- **India (`india.json`, base `russia`, 9 variants, wired into campaign neutral reinforcements):** Indian Army Squad (SIG-716), Kalyani M4 Armored Scout, BMP-2 Sarath IFV, Arjun Mk-1A MBT, K9 Vajra-T 155 mm, Pinaka Mk-II MLRS, Akash Mobile SAM, HAL LCH Prachand, HAL Tejas Mk-1A.
- **North Korea (`north_korea.json`, base `russia`, 8 variants):** KPA Infantry Squad (Type 88), Bulsae-4 ATGM Team, M-2010 Chunma-D APC, M2020 Cheonma-2 MBT, M-1989 Koksan 170 mm, KN-25 600 mm Super-MLRS, Pongae-5 (KN-06) SAM, Saetbyol-9 UCAV.
- **Belarus (`belarus.json`, base `russia`, 7 variants):** Belarusian Rifle Squad, Caiman 4×4 Recon, MZKT Volat V2 IFV, T-72BM2 Slingshot, Polonez-M 301 mm MLRS, Buk-MB3K SAM, Groza-S EW Truck.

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
(table in `scripts/core/rules.gd`), modified by veterancy (`SimVeterancy`) and
directional rock cover (`SimCover`) on direct-fire shots.

### Rock outcrop cover (`SimCover`)

- `Terrain.ROCK` outcrops block movement and building placement and grant **directional
  cover** against direct-fire weapons (rocks never block line of sight, pathing, or
  targeting; units still see and shoot over rocks).
- A ground unit standing on a walkable cell orthogonally or diagonally adjacent to a `ROCK`
  cell is in rock cover when the integer Bresenham line from the shooter's cell to the
  target's cell passes through a `ROCK` cell within 2 cells of the target.
- Covered ground units take **60%** direct-fire damage for infantry (`−40%`) and **75%** for
  vehicles (`−25%`, nearest-integer rounding, min 1).
- Air-launched weapons, artillery/indirect fire (`min_range > 0`), bombs, splash/area damage,
  and strategic strikes come from above and ignore rock cover. Aircraft and buildings never
  receive rock cover.
- Countering units entrenched behind rocks rewards flanking around the outcrop, artillery or
  rocket barrages, air strikes, or splash weapons.

| Unit | Role | Strong vs | Weak vs |
|---|---|---|---|
| Rifle Squad ($100) | Cheap screen, anti-infantry, can hit drones; gains −40% direct-fire damage behind rocks | Infantry, drones | Tanks, artillery, air |
| Rocket Team ($300) | Anti-armor and anti-air missiles; gains −40% direct-fire damage behind rocks | Tanks, drones | Infantry, artillery, air |
| Engineer ($500) | Captures enemy buildings, fully repairs your own | — | Everything |
| Abrams / T-90M | Main battle tanks; gain −25% direct-fire damage behind rocks | Vehicles, buildings | Rocket Teams, massed rockets, jets |
| MQ-9 Reaper | Fast flying raider/scout; ignores rock cover | Tankers, anything without AA, dug-in infantry | Rifles, rockets, Pantsir |
| Pantsir-S1 | Mobile air defense | Drones, jets, infantry | Tanks |
| F-35A / Su-34 | Bombing sorties from the Airfield: right-click a ground target, a bomb per pass, fly home, rearm one bomb per 4 s; bombs ignore rock cover | Buildings, infantry, light vehicles, units in cover | Air defense, rifles and rockets on the way in |
| Guard Turret | Static base defense, range 6 cells; buildings never get rock cover | Vehicles | Artillery (later), massed infantry |

*Counters note:* Direct-fire infantry and armor behind rock outcrops resist frontal fire
(`×0.6` infantry, `×0.75` vehicles) until flanked, bombarded with artillery/splash, or
struck from the air.

## Map design principles

- Point-symmetric (mirrored) maps — both the seeded `"Random"` generator and hand-made JSON maps
  under `maps/` (`MapLoader`) — so both sides are always fair. `tests/test_sim.gd` and
  `tests/test_maps.gd` verify exact mirror symmetry and reachability for bases, wells and derricks.
- Each base has two safe oil fields; a contested field in the center
  pulls armies into the middle.
- Rock ridges, rivers and bridges make chokepoints but never wall a base off; rock outcrops also
  provide directional direct-fire cover along their walkable edges (`RockCoverView`).
- 96×96 cells (was 64×64), start bases in opposite corners about 100 cells apart. Each side has two
  safe base fields and two expansion fields toward the middle. One cell = 2 m on screen.
- **Hand-made skirmish maps (`maps/*.json`, selectable in `StartMenu` alongside `Random`):**
  - **Crossroads** (`maps/crossroads.json`): wide open central arena with a contested 6-well field,
    two flanking rivers sealing off NW and SE expansion pockets (oil + derrick each), and two
    5-cell-wide modular concrete-and-asphalt road bridges (`BridgeView`: girder deck with curbs,
    guardrails, cutwater river piers, and sloped bank abutment ramps; 5,520 tris LOD0 / 1,728 tris
    LOD1) as chokepoints.
  - **Ridge Line** (`maps/ridge_line.json`): a tall diagonal central rock ridge (`height = 2`)
    splitting the battlefield with three mountain passes (NW, Center, SE), rich oil basins tucked
    directly behind the ridge on each side, and pass-flank Oil Derricks.
  - **Oil Terminal** (`maps/oil_terminal.json`): coastal tank farm and refinery district in the
    center flanked by twin shipping harbors with loading piers (`terminal_pier`), bulk crude storage
    tanks (`oil_tank_large`, `oil_storage`), gas flare stacks (`flare_stack`), elevated pipelines
    (`oil_pipeline`), concrete aprons/asphalt avenues, large rich central oil fields (8 wells × 245),
    and two wide land approaches per side.
  - **Airbase** (`maps/airbase.json`): abandoned military airfield centered on a 120 m long open
    asphalt runway kill zone (`runway_asphalt` with threshold keys, aiming bars, and yellow
    taxiways), six reinforced-concrete hardened aircraft shelters (`airbase_shelter`) as cover props,
    mirrored abandoned ATC control towers (`airbase_tower`), breached perimeter fence (`fence`,
    `watchtower`), and the richest oil on the map (8 wells × 260) right along the runway verges.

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
- Short, punchy sounds, throttled so big fights don't become noise: bus graph
  `Master` (hard limiter `-1 dBTP`) > `Music` (`MusicDuck` ducks `-6 dB` under explosions and
  radio without altering the Music slider), `SFX` (`Weapons`, `Explosions`, `Ambience`, `UI`),
  and `Radio` (bandpass + compressor), with dB mixer sliders in F1 Debug.
- **Adaptive music & battlefield atmosphere (`AudioManager`):** 3 CC-BY tracks (`menu`, `calm`
  build-up, `combat`) cross-fade over `2.4 s` with hysteresis driven by nearby combat intensity
  and base-under-attack spikes; biome ambient beds (dry desert wind vs temperate wind + birds)
  layer with distant artillery rumble and small-arms crackle that scale with fights on screen;
  close fights use pooled `AudioStreamPlayer3D` voices tuned for the 4–80 m camera
  (`unit_size = 18 m`, `max_distance = 135 m`, close-up richness boost, per-sound cooldowns,
  rate budget and 18-voice cap < 1 ms in 200-unit battles).
- **Faction radio alerts & tones:** priority Radio-bus warning tones for base under attack,
  construction complete and superweapon alerts, plus legacy US/Russia non-voice radio chirp assets.

### Unit Audio Feedback

Spoken military radio acknowledgments (`UnitVoice`, `data/audio/unit_voice.json`, `tools/voice/build_voice_lines.py`) give every local unit and building crisp selection and order feedback without ever touching the deterministic `Sim` (lockstep hash unchanged).

- **Classes & faction voices (219 mono OGG clips, 0.26–1.42 s, strictly < 1.5 s):**
  Every `EntityDef` maps deterministically in the view layer to one of four classes: `infantry` (human voice + field radio bandpass + PTT click/squelch), `vehicle` (heavier armored-hull intercom filter + subtle diesel/intercom bed + toggle click), `air` (helicopters, jets & drones: tighter urgent UHF headset filter + subtle CC0 rotor/turbine bed), and `building` (base-ops intercom voice + clean relay click). National campaign variants inherit their base faction's voice via `Rules.base_faction_of`.

| Faction | Language | Infantry (sel / mov / atk / ord) | Vehicle (sel / mov / atk / ord) | Air (sel / mov / atk / ord) | Building (sel / ord) | Total |
|---|---|---|---|---|---|---|
| United States (`usa`) | English | 6 / 5 / 5 / 5 (21) | 6 / 5 / 5 / 5 (21) | 6 / 5 / 5 / 5 (21) | 5 / 5 (10) | 73 |
| Russia (`russia`) | Russian | 6 / 5 / 5 / 5 (21) | 6 / 5 / 5 / 5 (21) | 6 / 5 / 5 / 5 (21) | 5 / 5 (10) | 73 |
| Iran (`iran`) | Persian | 6 / 5 / 5 / 5 (21) | 6 / 5 / 5 / 5 (21) | 6 / 5 / 5 / 5 (21) | 5 / 5 (10) | 73 |

- **Trigger rules, variation & throttles:**
  - **Local player only:** enemy units and spectator mode never speak.
  - **Selection vs order:** selection plays a `select` line; move/harvest/board play `move`; attack/attack-move/capture play `attack`; stop/deploy/unload/repair/sell/rally play `order`; queuing production in the sidebar plays a `building` `order` line.
  - **No back-to-back repeats:** each `(faction, class, kind)` draws from an independent shuffle bag that guards against repeating the tail across bag refills.
  - **Group rule:** selecting or ordering a mixed group plays **exactly one** line for the most numerous unit class (ties broken `air > vehicle > infantry > building`).
  - **Micro-adjustment suppression:** re-clicking the identical selection within `1.0 s` is silent (switching to a different unit speaks immediately); rapid repeated orders within `0.7 s` play only one line; Shift-queued waypoint chains play at most one line across the chain (`2.5 s` window).
- **Mix, bus & controls:**
  - Dedicated `UnitVoice` bus routed under `Radio` (`UnitVoice` → `Radio` bandpass + compressor → `Master` limiter). Clips are normalized to `-16 dB RMS / -1.5 dBTP` before the bus and played at `-4.5 dB` base gain so they match existing radio alerts without covering weapons or explosions.
  - Single active `AudioStreamPlayer`: a new voice line immediately cuts the previous one. Big explosions and bombs smoothly duck the voice player by `-7.5 dB` (without altering the player's `UnitVoice` bus slider or ducking `Explosions`/`Weapons`).
  - Controlled live via the **"Unit voices"** dB slider and on/off toggle in the **F1 DebugMenu** mixer, plus a synced **"Unit voices"** toggle on **StartMenu** (in-memory only; tests never touch real user saves).
- **Asset sources & licenses (audited 2026-12-20; full list in `assets/CREDITS.txt` and `assets/licenses/`):**
  - **Kenney "Voiceover Pack #1"** (`https://opengameart.org/content/voiceover-pack-40-lines`, **CC0 1.0**, Male: Jeffrey M. Smith, Female: Giselle) — 10 real human recordings used for fitting US tactical lines (`Ready`, `Go, go, go`, `Target engaged`, `Suppressing fire`, `Fire in the hole`, `Hold`).
  - **Piper TTS** (`https://github.com/rhasspy/piper`, **MIT**) with 10 verified CC0 / Public Domain models from `https://huggingface.co/rhasspy/piper-voices`:
    - US (`en_US`): `en_US-joe-medium` (OHF-Voice, **CC0**), `en_US-mike-medium` (OHF-Voice, **CC0**), `en_US-norman-medium` (LibriVox, **Public Domain**), `en_US-john-medium` (LibriVox, **Public Domain**), `en_US-kristin-medium` (LibriVox, **Public Domain**).
    - Russia (`ru_RU`): `ru_RU-denis-medium` (OHF-Voice, **CC0**), `ru_RU-dmitri-medium` (OHF-Voice **CC0** dataset; finetuned from NVIDIA Hi-Fi TTS `en_US-hifi_tts_92-medium` **CC BY 4.0** / LibriVox PD audio).
    - Iran (`fa_IR`): `fa_IR-amir-medium` (Datacula, **CC0**), `fa_IR-ganji-medium` (Datacula, **CC0**), `fa_IR-reza_ibrahim-medium` (Hedayatfar Persian Audio Dataset, **CC0**).
  - **Ambient rotor layer:** existing CC0 `assets/sounds/rotor_loop.wav` by `aquinn` (OpenGameArt, **CC0 1.0**).
- **Known gaps where free recorded audio was insufficient:**
  - Free CC0 human-recorded military voice packs covered only 10 fitting US English lines and zero Russian or Persian lines; the remaining 209 clips rely on CC0/PD Piper neural TTS models.
  - Among audited `ru_RU` Piper voices, only 2 speakers had clean CC0 datasets (`denis`, `dmitri`; `ruslan` is CC BY-NC-SA and `irina` has an unknown license and were rejected), giving Russia 2 distinct speakers vs 5 for US and 3 for Iran.
  - National campaign variants (Poland, Ukraine, China, UK, France, Germany, Turkey, India, North Korea, Belarus) inherit their base faction's voice pack rather than shipping separate per-nation languages.

## Readability, scale and camera (decided 2026-12-19, standing goals)

Judge every model, map and effect **from the default camera first**. Close-up and cinematic views are
a bonus; if something looks great close up but unreadable at play zoom, it is wrong.

### Camera bands (dual-scale: readable strategy, cinematic close up)

One normalized distance parameter drives presentation: `Presentation.zoom_t() = clamp((zoom - 4) / (40 - 4), 0, 1)` (`0.0` at `≤ 4 m` close spectator, `1.0` at `≥ 40 m` strategic; distances `> 40 m` stay `1.0` with overview extras). The legacy smooth blend `t` (`Presentation.compute_t(zoom)`) is expressed directly through `zoom_t` (`smoothstep(BLEND_START_ZT = 10/36 ≈ 0.278, 1.0, zoom_t)`). Team-color strength, unit readability scale boost (`1.35×` vehicles / `1.55×` infantry at 40 m; `1.0×` real proportions close up), smoke-piercing tactical nameplates, sector/range overlays, VFX density, post-processing, shadows, and DOF all read `zoom_t` / `t`.

| Band | Distance | Pitch (`pitch_deg_for_zoom`) | What it is for | Presentation |
|---|---|---|---|---|
| Overview | 60–80 m | −60° (eases −55° → −60° over 40–60 m) | Watching a whole front | `zoom_t = 1.0`, `t = 1.0`: strongest team color, units `1.45×` (`1.65×` infantry), full tactical UI, thinnest smoke, no DOF or volumetric fog |
| **Strategic (default)** | **40 m** (30–60 m) | **−55°** (subtle yaw `±35°` via Alt+Mid-drag) | **Normal play; judge at 1080p & 1440×900** | `zoom_t = 1.0`, `t = 1.0`: units `1.35×` (`1.55×` infantry + ground contact shadow), full smoke-piercing nameplates/icons, sector borders, order/LOS lines, 2-split shadows, ACES + HDR VFX bloom |
| Tactical | 14–30 m | smoothstep −55° → −40° | Micro in a fight | `zoom_t` `0.28 → 0.72`: UI/orders/sectors fade in across named thresholds; DOF enters below `t < 0.65`, volumetric fog below `t < 0.55`, 4-split shadows below `t < 0.45` |
| Close | 4–14 m | smoothstep −40° → −15° (look target rises `0 → 0.95 m`) | Watching the battle like a film | `zoom_t → 0.0`, `t = 0.0`: real `1.0×` proportions, nameplates/rings/borders faded out (transition pips only `0.08–0.14`), full VFX + micro-VFX, focus DOF, volumetric haze |
| Free / spectator (`V`) | any (`FOV 42°`) | free (pitch ±84°, min clearance 0.65 m) | Pause (`P`/`Space`), slow-mo (`T` 0.25×, `[`/`]` 0.1–2×), fly (`WASD`/`QE` + drag), orbit (`mid`/`Alt+drag`, `O`), entity tracking (`set_track_entity`) | Forced `zoom_t = 0.0`, `t = 0.0` with focus DOF, zero camera shake; leaving (`V`/`Esc`) restores exact RTS pose & sim clock |

#### `zoom_t` Tunable Thresholds (`scripts/gameplay/presentation.gd`)

| Constant | Value | Meaning |
|---|---|---|
| `UI_FADE_START` / `UI_FADE_END` | `0.14` / `0.55` | Smoothstep fade for tactical nameplates, selection rings (`0.0 → 0.68`), and ground rings (`0.04 → 0.46`) |
| `NAMEPLATE_PIP_ZT` | `0.08` | Minimal team diamond pips appear between `0.08` and `0.55` when zooming out before full plates |
| `ORDER_LINE_FADE_START` / `END` | `0.18` / `0.50` | Faint grey/white move lines, bright red targeting/LOS lines, and 3D order markers |
| `SECTOR_BORDER_FADE_START` / `END` | `0.22` / `0.62` | Glowing blue/red terrain-draped sector boundaries, frontline strip, and objective beacons (`TacticalOverlay3D`) |
| `RANGE_CIRCLE_FADE_START` / `END` | `0.20` / `0.56` | Semi-transparent selected-unit weapon/radar/supply range circles |
| `MICRO_VFX_CUTOFF_ZT` | `0.62` | Micro-VFX weight (`1.0` at 4 m → `0.0` by `zoom_t = 0.62`): faint infantry weapon smoke, close sparks, muzzle lights |
| `TRACER_WIDTH_CLOSE` / `STRATEGIC` | `1.0` / `1.55` | Solid HDR luminous tracer thickness multiplier from 4 m to 40 m |
| `UNIT_SCALE_STRATEGIC` / `OVERVIEW` | `1.35` / `1.45` | Vehicle/aircraft strategic readability boost (`1.0` close ≤14 m); infantry uses `1.55` / `1.65` |

Field of view 45° vertical (`RtsCamera.RTS_FOV`). `RtsCamera.MIN_ZOOM` = 4.0 m, `DEFAULT_ZOOM` = 40.0 m
(about 33 m high), `MAX_ZOOM` = 80.0 m, wheel step `1.12×` smoothed logarithmically (`CameraMotion.step_log_zoom`) with `ZOOM_DAMP = 12.0`. Pan speed
scales with zoom (`CameraMotion.pan_speed_scale`, `0.28×..1.85×`, drag `zoom * 0.0025`) with instant reversal zero-overshoot (`CameraMotion.step_pan_velocity`), dynamic near-plane scaling (`0.24 m` close → `0.65 m` strategic → `0.90 m` overview), smoothed obstacle clearance (`step_safe_lift`), bridge-deck-aware cursor picking (`CameraMotion.ground_point`), and pixel-dither camera proximity fade (`1.6–4.8 m`) on temperate conifer crowns (`MapPropAssets.apply_camera_fade`). The existing cinematic follow camera (`C`, `FOV 36°`) stays alongside `V`.

### HUD and camera visibility policy (Phase B)

- **One shared overlay policy (`OverlayPolicy`)**: live play and trailer/replay capture (`tools/record_trailer.gd` and shot scripts) share six independently toggleable layers (`screen_widgets`, `world_labels`, `order_lines`, `selection_rings`, `range_rings`, `threat_rings`, all toggleable in the `F1` debug menu). Capture modes (`COMMANDER_CAPTURE`, `CINEMATIC_CAPTURE`, plus timed `set_capture_fade`) override visibility temporarily without mutating sim state, selection, or player preferences; `clear_override()` restores the exact live toggles. Physical tracers, muzzle fire, explosions, and rotor wash remain visible in cinematic capture; enemy Krasukha EW domes respect fog of war.
- **Decision-first nameplate hierarchy (`NameplateLayout`)**: collision-aware 2D layout eliminates label overlap in dense crossings while always keeping selected units, active targets, hovered units, and status-badge units (`DROP`/`PIN`/`JAM`/`REARM`/`IDLE`) as full plates with non-hue team/role cues (blue bar/square for ally, red triangle/diamond for enemy, neutral ring, active target chevron). Unselected background units demote to compact bars or cluster badges and fade gently at overview zoom (48–78 m).
- **Grounded building ruins (`BuildingRuinFx`)**: destroyed structures leave a low scorched foundation slab with radial blast-soot gradients and a single per-ruin `MultiMeshInstance3D` of broken concrete wall stubs (`0.38–1.18 m`), interior rubble, and steel girders tinted to the building's own palette.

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

Every effect is built in layers driven by `Presentation.blend_t()`, with measured scripted-fight
particle density **5.74×** higher at `t = 0` (`998` active particles) than `t = 1` (`174`):

| Layer | Close (`t = 0`) | Strategic (`t = 1`) |
|---|---|---|
| Muzzle flash, tracer | Bright tracer + pooled `OmniLight3D` muzzle flash (`t < 0.50` only) | Bright tracer, `0` muzzle lights |
| Impact: sparks, dust, debris chunks | `44` sparks, `28` shockwave dust, `18` airborne + `5–8` physical bouncing debris chunks (`BattlefieldMarks`) | Thinned `amount_ratio` (`0.18` sparks, `0.12` dust, `0.20` debris), `1–2` debris chunks |
| Explosion: flash, fireball, shockwave | Big: `48` fire, `8` flash, `96` sparks, `36` debris, `32` soft radial shockwave dust, `20` volumetric smoke (`smoke_billow.gdshader`, proximity fade `0.75 m`) + rising `heat_shimmer.gdshader` (`t < 0.55`) | Same layers scaled by `amount_ratio`: fire `0.25`, flash `0.38`, sparks `0.18`, debris `0.20`, dust `0.12`, smoke `0.25`; no shimmer; flash `0.36 s`, fire `0.68 s` |
| Smoke: hits, wrecks, burning buildings | Full plumes (`amount_ratio 1.0`, soft proximity-faded grey-brown billows), burning-building heat shimmer (`t < 0.55`) | Thinned (`0.25` blast, `0.32` damage fire), fades within `6 s`; capped (`≤ 3` blast + `4` burning + `4` wreck = `11` sources) |
| Helicopter rotor wash (`RotorWashFx`) | Below `2.45 m`: `46` radial + `26` billow soft brown/grey dust clouds (`smoke_billow.gdshader`, `0.48 m` proximity fade, zero hard ground decal edge) expanding under hull; lingers densely `9.5 s` after liftoff then fades over `10.0 s` | Scaled `amount_ratio` `0.28×`, alpha `0.44` (vs `0.88` close); capped at `3` concurrent washes |
| Flares, smoke screens & gun smoke (`CombatVfx`) | `4`-flare ballistic salvo with tiny pinpoint HDR cores (`r = 0.028 m`, `Color(18.0, 14.8, 6.8)`) + continuous curling white smoke ribbons (`0.018 → 0.125 m`, `4.4 s` trail life) + `14` soft wisps; `18`-puff large overlapping grey-brown smoke screens (`scale 4.2–6.8`, `smoke_billow.gdshader`, `0.65 m` proximity fade, `10 s` emit / `16.5 s` hold); `6`-puff heavy cannon smoke + close-only infantry puffs + `6`-puff vehicle dust | Flare wisps `0.50×`, smoke screens `0.56×` (tactical nameplates draw above smoke in 2D), vehicle dust `0.32×`, infantry weapon puffs culled (`micro_vfx_weight = 0`) |
| Lingering battlefield haze | 48-particle `BattleAtmosphere` haze (`max_alpha 0.42`, decays `0.025/s` ~40 s) + `1.0×` ambient dust (`amount_ratio`) | Haze emitter OFF (`0` particles, `t ≥ 0.85`), ambient dust `amount_ratio 0.28` |
| Ground marks & building rubble | Persist all match (`256` pooled cap: `64` scorch craters + `112` dual-tread tracks every `1.35 m` + `80` bouncing debris chunks + `WreckageFx.add_building_rubble` collapsed slabs) | Persist all match (`256` pooled cap, oldest fade/sink; `+0.12 ms` at 40 m) |

- **Combat effects (Phase E, `CombatSurface`, `ImpactFx`, `VfxEjectaAssets`):** all combat visuals remain strictly view-only and driven by resolved sim events (lockstep hashes untouched). Direct-fire, ATGM, and artillery impacts trigger on exact projectile arrival with a tight HDR core guaranteed visible `>= 2` frames at both 30 and 60 fps, TAA-resilient spark streaks, and preset-capped `OmniLight3D` flashes (`2/4/6/8` on `Low/Medium/High/Ultra` with impact-over-muzzle priority). Ejecta use distinct surface-matched angular mesh fragments (armor shards + extinguishing spall sparks on armor, dark chips on asphalt/concrete, earthen clods on sand/soil/gravel) that arc away from the attacker-to-target sightline, land on terrain or bridge decks, and scale by preset caps (`20/36/48/72` chunks, `6/12/22/32 s` lifetimes, distant secondary culling at `32/42/54/76 m`). Surface pressure fronts decelerate and vary opacity inside the plume (`smoke_billow.gdshader`, max alpha `0.54` so cosmetic smoke never implies non-existent shot/LOS blocking), all smoke and aftermath drift with one unified `CombatSurface.SCENE_WIND`, vehicle dust and track marks scale by surface (suppressed on asphalt/bridges/water, neutral grey on gravel shoulders, tan on sand, earthen on soil), speed, and wheel vs track wake, and rotor wash emits cool white-blue spray over water.
- **Motion, helicopter PBR & terrain (`HeliAnimator`, `AircraftMaterials`, `TerrainView`):** helicopters (`transport_heli`, `attack_heli`) shade via the `vehicle_pbr.gdshader` pipeline (matte olive/dark-grey 2K weathered armor PBR, `panel_scale 0.64` / `panel_contrast 1.85` fuselage panel seams and rivets, tinted reflective cockpit glass, shared LOD1) and spin semi-transparent coned 4-blade motion-blurred rotor discs (`MainRotorDisc`/`TailRotorDisc`, rim alpha `0.0`), bank into turns, flare nose-up (`+0.28 rad`) into hot-drop LZs, settle to low hover (`1.25 m`), pitch nose-down (`−0.24 rad`) on departure, and tumble on destruction (`RotorWashFx.spawn_crash`). Temperate ground blends organic rotated `temperate_grass`, packed `dirt`, `gravel_desert`, and `temperate_forest` with smooth radial oil-pad falloff (zero striped ploughed mud or dark square smears). Armored vehicles (`EntityView`) pitch/roll on acceleration, braking, cornering, and main-gun recoil while kicking up throttled dust and dual track marks.
- **In-world tactical UI (`TacticalNameplates` + `TacticalOverlay3D`):** mobile units render batched 2D smoke-piercing nameplates (3 draw passes: solid fills → borders/vector class icons → font labels; capped at `48` full plates + compact team bars beyond 48 for ≥60 fps at 200 units) with team-colored icon box, concise callsign, segmented HP bar, and status badge (`DROP`, `RTB`, `CARGO`, `PIN`, `JAM`, `REARM`, `IDLE`). Faint grey/white move lines, thin red targeting/LOS lines, thin subtle sector borders (`0.14 m`, alpha `0.26`) + objective rings (`0.11 m`, alpha `0.28`), and constant-width hairline (`0.11 m` ≈ 1–2 px, alpha `0.26`) range circles shown only for a single selected unit with a tactically useful range (artillery, AA/SAM, turrets, support buildings, long-range armor) all fade cleanly to `0` as `zoom_t → 0`.
- **Battlefield persistence:** `WreckageFx` (`64` scorch craters + building rubble) + `BattlefieldMarks` (`112` vehicle tracks + `80` bouncing debris chunks, gravity `−19 m/s²`, restitution `0.38`, max 3 bounces, resting height `≤ 0.13 m`) = **256** total pooled marks.
- Burning buildings (`DamageFire`): flames and smoke only below 50% health (`amount_ratio` `1.0 → 0.32`), plus close-only heat shimmer (`t < 0.55`).
- Camera shake is small (`SHAKE_MAX_OFFSET = 0.85`, `SHAKE_RADIUS = 60 m`), only for big nearby blasts, and completely disabled in free spectator mode (`Mode.SPECTATOR`).

### Lighting and post-processing (Desert & Temperate biomes)

Driven live by `WorldLook.apply_presentation(env, sun, t, battle_haze)` across selectable **Desert** (default) and **Temperate** (Eastern-European dark conifer & mottled earth, selectable in `StartMenu`) biomes:

| Setting | Close (`t = 0`) | Strategic (`t = 1`) | Threshold / Curve |
|---|---|---|---|
| Tonemap | **ACES Filmic** (`exposure 1.00`, `white 5.5`) | **ACES Filmic** (`exposure 1.00`, `white 5.5`) | Constant |
| Sun (Desert / Temperate) | Desert: `#fff2d6` `2.35` (`−44°`) / Temperate: late-afternoon overcast `#e8edf5` `1.75` (`−34°`, `angular_distance 2.4°` soft shadows) | Same per biome | Per biome (`WorldLook.set_biome`) |
| SSAO (`ssil_enabled = false`) | `intensity 2.35`, `radius 1.85`, `power 1.75` | `intensity 1.15`, `radius 1.15`, `power 1.35` | Linear in `t` |
| Color grade (contrast / sat / bright) | Desert: `1.14 / 0.96 / 0.97` · Temperate: `1.14 / 0.86 / 0.96` | Desert: `1.05 / 0.93 / 0.99` · Temperate: `1.05 / 0.84 / 0.98` | Linear in `t` (slightly desaturated military tones) |
| Glow / HDR Bloom (intensity / bloom / HDR thresh) | Desert: `0.90 / 0.24 / 1.05` · Temperate: `0.95 / 0.28 / 1.02` | Desert: `0.70 / 0.16 / 1.14` · Temperate: `0.78 / 0.20 / 1.10` | Tuned so HDR emissives (>1.1: flares, tracers, blasts) bloom vividly without washing out terrain |
| Distance fog (density / scatter / aerial) | Desert: `0.0038 / 0.42 / 0.76` · Temperate: `0.0052 / 0.36 / 0.80` | Desert: `0.0014 / 0.22 / 0.48` · Temperate: `0.0022 / 0.18 / 0.56` | Linear in `t` |
| Volumetric dust/smoke fog | ON: `density 0.011 + 0.016·haze`, `length 48 m` | **OFF** | Smoothstep active `t < 0.55` |
| Depth of field (`CameraAttributesPractical`) | ON: focus at zoom/orbit distance, `blur 0.09` (`0.085` spectator) | **OFF** (`camera.attributes = null`) | Smoothstep active `t < 0.65` |
| Vignette (`BattleAtmosphere`) | `0.30` | `0.10` | Linear in `t` |
| Sun shadows (`DirectionalLight3D`) | **4 splits** (`0.12 / 0.28 / 0.55`), `42 m`, blended splits, `bias 0.012`, `normal_bias 0.28` | **2 splits** (`0.35`), `92 m`, unblended splits, `bias 0.04`, `normal_bias 1.2` | Switches at `t < 0.45` |

- Post-processing never hides ownership or health at the strategic camera.

#### Lighting and presets (Phase C)

- **One shared renderer look (`WorldLook`):** live play and trailer capture (`tools/record_trailer.gd`) share the exact same `WorldLook` lighting, shadows, aerial perspective, and ACES grade with zero trailer-only grade/sun overrides (capture may select player-accessible `time_of_day`: `Day` default or `Late Afternoon` in F1). Capping `ambient_light_sky_contribution` (`0.30` desert / `0.34` temperate) with cool sky bounce prevents HDRI sky discs from washing out shaded faces and cast shadows; side-raking world-space sun (`−38°/48°` desert `2.45`, `−30°/52°` temperate `2.05`), tightened strategic shadow bias (`0.028` / normal `0.62`, Split 0 at `0.64` covering the 40 m viewport), physical water Fresnel (`SPECULAR 0.18..0.28`, crossed ripples), and fixed ACES exposure (no auto-exposure pumping during blasts) keep armor grounded and silhouettes clear in both biomes.
- **Player graphics presets (`GraphicsSettings`, `SaveData` v5):** **Low / Medium / High (default) / Ultra** selectable in `StartMenu` and `F1 DebugMenu`, persisted via `SaveStore` with automatic v1–v4 save migration. View-only (lockstep hash identical across all tiers). Scales shadow atlas (`1024–4096`), cascades (`1/2/4` splits), distance (`60–108 m`), AA (`FXAA` on Low, `2×/4× MSAA` on Medium–Ultra; TAA stays off to preserve motion sharpness), SSAO/SSIL (`SSIL` on Ultra only), close volumetric fog (`High`/`Ultra`), render scale (`0.80–1.00`), foliage density (`0.35–1.00`), VFX particle caps (`0.45–1.20×`), and mesh LOD bias while keeping `High` above 60 fps @ 1080p GPU budget (`11.99 ms` live Crossroads bridge / `14.12 ms` 200-unit stress test).

#### Production assets across zoom range (Phase D)

- **Distinct 40 m building silhouettes & color discipline (`BuildingMaterials`, `build_{priority,secondary}_buildings.py`):** Every base facility exposes recognizable top-down equipment mass at 40 m (`CraneBridge`, `ExhaustStacks`, `DistillationColumn`/`StorageTanks`, Barracks pitched roof/`WaterTower`/`MusterCanopy`/`CommsMast`, `FoundryStacks`/`HangarShell`, wider `RadarDish`/`RadarPedestal`, `AtcTower`/`HasShelter`, `FarpShack`, `SatcomRadome`, `Turret`/`Gun`). Matte dielectric `dark_steel_1k_*` replaces glossy `painted_metal_*` on painted cladding; safety yellow stays on rails/bollards/hooks/curbs (`≤ 4.5%` area), roof team trim stays slim (`≤ 4.0%`), and `Light_Active` uses grounded amber status lamps (`≤ 2.0%` emissive).
- **Armor PBR, Pantsir-S1 outward normals, terrain ops & 3D mipmaps (`VehicleMaterials`, `TerrainSiteMask`, `InfantryMaterials`):** Pantsir-S1 (`aa_vehicle`) HQ/LOD1 GLBs preserve large flat shelter/cab plates intact with raycast-oriented outward normals (`0%` roof/front/rear backfacing). Intact vehicle `Paint_*` and `Rubber` stay strictly dielectric (`metallic = 0.0`) with steel exposed only at worn edges; `canvas_1k_arm.jpg` reads G-channel roughness; `vehicle_lod1.gdshader` matches LOD0 luminance. `TerrainSiteMask` adds view-only graded haul roads with wheel ruts, compacted base/oil aprons, gravel shoulders, dry drainage swales, and real terrain PBR roughness while keeping `TemperateForest`/`TerrainView` conifers strictly clear of roads and bridge approaches. `MapProps` replaces `Prop_Cars*` civilian pickups with military fuel drum clusters, stacked supply crates, and concrete barriers. All 113 standalone 3D PBR textures generate full mipmap chains (`mipmaps/generate=true`), and infantry attach a 12-tri static `LOD1ShadowProxy` (`19–44 m`, off on Low preset) to ground squads in mid-zoom.

#### Packaged acceptance, preset shadow bias & Fog-of-War view isolation (Phase F1)

- **Per-preset shadow bias (`GraphicsSettings`, `WorldLook`):** `shadow_bias_{close,strategic}` and `shadow_normal_bias_{close,strategic}` scale with atlas resolution and split count (`Low`: `0.085/0.115` and `1.35/1.85`; `Medium`: `0.032/0.048` and `0.52/0.90`; `High`/`Ultra`: tight `0.016–0.028` / `0.30–0.62`), eliminating Low-preset terrain shadow-acne striping while preserving High/Ultra track contact.
- **200-unit CPU headroom (`RockCoverOverlay`, `NameplateLayout`, `TacticalNameplates`, `PlayerInput`, `SquadAnimator`, `SquadDeployFx`):** Per-tick O(N) cached active-shooter rock-cover scans, 32 px Y-band spatial bucketing & compact-icon batching for nameplates, fog/dead `AnimationPlayer` pausing, and staggered 3-frame strategic-zoom (`≥ 26 m`, non-deploying) infantry animation stepping lift the 202-unit High 1080p probe from `60.0 fps` to `75.2 fps` (`13.30 ms` avg) with zero tactical cues removed.
- **Complete opposing-POV Fog of War isolation (`WorldView`, `TacticalOverlay3D`, `StrikeFx`, `ImpactFx`, `Effects`, `ProjectileFx`, `WreckageFx`, `EntityView`):** Hidden enemy units, shadows (`LOD1ShadowProxy`), lights/muzzle flashes, trails, nameplates, non-superweapon strikes/impacts, objective capture ring ownership, EW domes, and `UNSEEN` ruins stay hidden under fog while keeping identical lockstep hashes across presets and capture overlay toggles (`tests/test_visual_phase_f1.gd`).

### LOD strategy

| Level | When (`VehicleMaterials` / `BuildingMaterials` / `TerrainView`) | Budget & Fade |
|---|---|---|
| LOD0 (hero) | Vehicles `0–30.2 m` (`margin 4.4 m`, fully hidden past `30.2 m` so 40 m foreground at ~33 m renders LOD1 only); buildings `0–31.5 m` (`margin 3 m`); infantry `0–22 m` (`margin 3 m`, eyes/brows `0–15 m`) | Vehicles ≤ 40k tris, buildings ≤ 30k tris (priority bases 1.3k–12.2k), soldiers ≤ 25k (`7,772` tris anatomical head/eyes/brows + `13,498` tris body = `21,270` tris); 2K textures for hero tanks and infantry faces/gear, 1K–2K CC0 PBR + baked `COLOR_0` AO/wear/height; `VISIBILITY_RANGE_FADE_SELF` cross-fade at `28 m` (vehicles/helicopters), `30 m` (buildings), `19–22 m` (infantry) |
| LOD1 | Vehicles & helicopters `25.8–260 m` (`begin 4.4 m`, `end 16 m`); buildings `28.5–280 m` (`begin 3 m`, `end 20 m`); infantry `19–220 m` (`begin 3 m`, `end 10 m`, `cast_shadow = OFF`) | 35–55% of LOD0 (priority vehicles/buildings); all 21 vehicle roles merge each node (`Hull`/`Turret`/`Gun`/`AaRadarBar`/`Wheel_*`) to **1 surface** sharing **1 palette-atlas `vehicle_lod1.gdshader` material per team** (`~3` tex reads vs `33` triplanar reads, keeping `vehicle_var` instance uniforms & aiming turrets) + compact `170–220` tri voxel `ShadowProxy`/`TurretShadowProxy` (`SHADOWS_ONLY`, visible LOD1 meshes `cast_shadow = OFF`); helicopters ship 1-surface LOD1 fuselages + `160` tri shadow proxies; infantry ≤ 4k tris (`2,800` tris, 1 mesh / 1 shared 1K baked atlas); `VISIBILITY_RANGE_FADE_SELF` |
| Props / Debris / Far | `Rocks` `0–260 m` (`margin 18 m`), `Shrubs` `0–110 m` (`margin 14 m`), `BattlefieldMarks` debris `0–90 m` (`margin 12 m`) | MultiMesh props + `VISIBILITY_RANGE_FADE_SELF`; distant infantry VAT planned beyond 120 m |

- **Infantry heads, faces & skin (`InfantryMaterials` + `infantry_{skin,eye,gear}.gdshader`):**
  US (`soldier_us`) and Russia (`soldier_ru`) riflemen share Grab3D's 24-bone cm-scaled Armature
  and 6 two-handed rifle/death animations (`1` shared `AnimationLibrary` across 200+ soldiers).
  **LOD0** (`0–22 m`, `3 m` `VISIBILITY_RANGE_FADE_SELF`, eyes/brows `0–15 m`) totals `21,270` tris
  (`≤ 25k` budget): `7,772` tris for the fitted MakeHuman `hm08` anatomical head, wet clearcoat
  eyeballs, and `eyebrow012` hair cards + `13,498` tris for the watertight Cycles-baked Grab3D
  800k-tri tactical body/helmet/MOLLE gear. **LOD1** (`19–220 m`, `≤ 4k` budget) is `2,800` tris
  with a simplified head and 1 shared 1K baked atlas (`cast_shadow = OFF`).
  **Textures**: shared 2K (`2048×2048`) face albedo per faction, 2K face normal (Grab3D 800k-tri
  bake + Mindfront dermal pores), 2K packed RGBA mask (`R` Cycles+geo cavity AO, `G` T-zone/cheek
  roughness, `B` stubble follicle mask, `A` skin/SSS mask), 512px tiled skin-pore and ripstop
  fabric-weave normals, 512px eye/eyebrow maps, and 2K LOD0 gear maps (`COLOR_0` AO/height/cloth
  for boot-to-knee grime). **Shading, biome uniforms & squad animation variation**: `infantry_skin.gdshader` enables Godot 4
  `sss_mode_skin` (`SSS_STRENGTH`, `SSS_TRANSMITTANCE_*`, subtle `BACKLIGHT`), RNM macro+pore
  normals, and oily T-zone / drier cheek roughness; 5 asymmetric MakeHuman shape keys per faction
  (`BroadJaw`, `LongGaunt`, `HeavyBrow`, `WeatheredAge`, `BroadFeatures`) plus `instance uniform`
  melanin, warmth, stubble/beard, combat dirt, sweat, eye color, and gear wear produce 6 distinct
  soldiers per squad with zero material duplication. `InfantryMaterials` + `infantry_gear.gdshader`
  adapt uniforms to the active biome (`WorldView._on_match_started()` / `WorldLook.apply()`): on
  **Temperate**, US squads shift into green-dominant muted OCP/woodland olive (`woodland_mix = 1.0`,
  applied to both LOD0 body and shared LOD1 atlas with skin-tone preservation plus damp loam boot
  grime) while Russia keeps dark EMR green; **Desert** keeps warm tan OCP and sandy dust.
  `SquadAnimator` breaks run/idle lockstep purely in the view layer (Sim & lockstep hash untouched)
  via deterministic seeded per-soldier animation phase offsets applied on every looping state entry,
  `±8%` playback-rate (`speed_scale`) variation, subtle heading/stride sway jitter, and loose
  asymmetric formation offsets with seeded XZ scatter (`tests/test_infantry_heads.gd`,
  `tests/test_infantry_variation.gd`, `tests/test_detail.gd`). **Sources & licences**: Grab3D High-Detail & Rigged Soldier (CC0 1.0),
  MakeHuman/MPFB2 `hm08` base mesh, targets, eyes, eyebrows, and Mindfront/MakeHuman skins (CC0 1.0),
  Quaternius SWAT Death animation (CC0 1.0); verified in `assets/CREDITS.txt`.

- **Building materials & status (`BuildingMaterials` + `BuildingAnimator`):** all 11 priority structures
  (`construction_yard`, `power_plant`, `refinery`, `barracks`, `war_factory`, `bunker`, `sam_site`,
  `radar`, `airfield`, `helipad`, `tech_center`) use `building_pbr.gdshader` with CC0 ambientCG/Poly Haven
  concrete, corrugated steel, painted metal, rust, structural steel, and asphalt textures, baked `COLOR_0`
  AO/wear/height, panel seams, rain/rust streaks, and thin `Team_Trim` / `Team_Roof_Stripe` markings driven
  by `Presentation.team_color_strength()` (never painting whole buildings). `EntityView.set_powered(bool)`
  and `set_producing(bool)` drive animated sliding doors, gantry cranes, spinning radars/fans, refinery
  flare flames, stack smoke, and powered/unpowered lighting readable from 40 m.

Transitions use Godot `VISIBILITY_RANGE_FADE_SELF` instead of popping (`+0.05 ms` measured cost at
40 m). Every new model ships LOD0 and LOD1 and must look convincing at the close band, not only from
above.

### Performance targets

60 fps at 1080p on a mid-range PC with 200 units, 100 projectiles and active effects on screen; the
sim stays a small part of the frame. Use LODs, MultiMesh for repeated props and infantry far away,
and pooled effects.

### Current gaps against these goals (2026-12-19)

| Goal | Gap |
|---|---|
| Camera | Closed: default play camera is 40 m (`RtsCamera.DEFAULT_ZOOM`), 55° down, FOV 45°, with `Presentation` blend `t` (14–40 m) and repeatable 1080p capture tool `tools/readability_shots.gd` |
| Scale and spacing | Closed: 96 × 96 map (~100 cells base-to-base, expansion fields); `ModelLibrary` tuned to scale table (`BUILDING_FILL = 0.84`, `INFANTRY_HEIGHT = 1.1`, vehicle/jet lengths) + `Presentation.unit_scale()` (1.0× close, 1.1× strategic, 1.2× overview); measured 1080p sizes exceed targets (Abrams 101 px, T-90M 123 px, soldier 24 px, 2×2 building 183 px) |
| Readability | Closed: `vehicle_pbr.gdshader` + `TeamVisuals` paint team color on upper vehicle decks/bands, building surfaces, and infantry helmet covers (scaled by `t`); crisp ground rings/frames; terrain slightly desaturated; fixed LOD1 infantry skinning & 40–42 m vehicle LOD dead zone; distinct silhouettes for IFV, AA (`AaRadarBar` + pods), artillery and tanks |
| Density | Closed: `MapProps` exclusions widened around bases (13), wells (4) and lanes (3); ambient grass/scrub/tactical props thinned and low-contrast on the 96 × 96 map |
| VFX | Closed: burning building (4), explosion (3) and wreck (4) smoke capped (≤ 11 sources total), wreck smoke cut off at 6 s, smoke and ambient desert dust thinned at strategic zoom via `Presentation` |
| Feedback | Closed: `OrderMarkers` flashes green ring on move, amber crosshair on attack-move, red target-lock on attack, gold on harvest; crisp green corner brackets + inner ring on selection |
| Economy clarity | Closed: `StatusOverlay` draws pulsing unpowered lightning bolts on low-power buildings, production progress bars on active factories, working cargo vs pulsing `IDLE` badges on tankers, and oil well fill gauges (`DRY` when empty) |
| Strategic space | Closed for skirmish variety: seeded `"Random"` generator plus data-driven hand-made JSON maps (`maps/crossroads.json`, `maps/ridge_line.json`) loaded deterministically via `MapLoader` with 9 oil fields and 2 mirrored derricks each, selectable in `StartMenu` (`tests/test_maps.gd`) |
| Performance | Closed for 1v1 200-unit target: `tools/perf_probe.gd` measured 202 mixed units fighting at 1080p over 20 s — after adding upgraded vehicles/infantry/nameplates/VFX, improved from **36.8 fps** (`27.16 ms` avg / `118.76 ms` worst, `5,435` draw calls, `7.04M` primitives) to **70.9 fps** (`14.10 ms` avg / `26.75 ms` worst, `1,727` draw calls `-68.2%`, `3.28M` primitives `-53.4%`) via tightened `28 m ± 2.2 m` vehicle LOD cutoffs, merged 1-surface vehicle LOD1 palette-atlas shader (`vehicle_lod1.gdshader`, 1 shared material/team across all 21 roles), `170–220` tri voxel shadow proxies, 1-surface helicopter LOD1 + cached aircraft/silhouette materials, LOD1 wrecks + MultiMesh building rubble + cached wreck particle materials, and 2-split unblended `92 m` strategic sun shadows (`tests/test_performance.gd`) |

## Art review 2026-12-19 (user): the quality bar

Verdict: systems and scale are progressing, but assets, materials and effects are early prototype /
mid-alpha. They support neither clean strategic readability nor the cinematic close-up target yet.
The pumpjack is the current quality reference for environment assets; everything else is below it.

Must fix, in this order:
1. **Infantry and 2–3 key vehicles at LOD0** (Abrams, T-90M, one more): real head topology and skin
   shading with SSS; vehicles with panel detail, weathering, material variation and proper PBR.
2. **Priority buildings** (construction yard, power plant, refinery, barracks, war factory, defenses):
   surface detail, paneling, industrial and military materials, weathering. No featureless shapes
   (the white cooling towers are the worst case).
3. **Presentation blend verified with numbers and before/after shots:** strategic = strong but tasteful
   team color on the models, restrained effects; closer = less team-color boost, denser particles,
   better materials, post-processing.
4. **Persistent battlefield response:** scorch, debris, impact marks, craters and lingering effects that
   build up over a fight; impacts feel physical (debris, dust, scorch), not just orange bursts.
5. **Selection and ownership UI:** small, thin, semi-transparent selection rings; thin building
   ownership trim instead of thick outlines; larger, clearer health bars; power and production status
   on buildings; infantry identifiable at 40 m.
6. **Terrain:** ground variation (gravel, hardpan, tyre tracks, road and track decals, scrub patches),
   atmospheric depth; the empty flat sand exposes the low-detail assets.

**Sources for this pass: free only (decided 2026-12-19).** Vinish.Dev (vehicles, trucks, soldiers,
CC BY 4.0), Grab3D CC0 soldiers (the high-detail ~800k-triangle / 4K version as the base for close-up
faces), Sketchfab free kits (Military Landvehicle Kit and related kits by britdawgmasterfunk, CC BY 4.0)
for panel detail, armor and stowage, the GitHub shooter-asset-library (CC0 props), and Poly Haven and
ambientCG for every PBR texture. Kitbash and improve in Blender, weather, generate LODs, and credit
every source here and in `assets/CREDITS.txt`. No paid packs or paid photo-to-3D services.

Acceptance for every visual change: before/after shots at the default 40 m / 55° camera and at a
tactical/close view of the same scene, judged against this list.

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
| Core loop | Works end to end with tiered oil, multi-factory macro scaling, forward refineries/MCV expansion, and early→mid→late shifts; 24-match personality sweep runs 6:26–13:27 with 0 stalemates | No human playtest session logged in the fun log yet |
| Several ways to win | Tiers 1–4, armor/penetration counters, strikes/superweapons, and 4 viable AI strategies (`rush`, `boom`, `tech`, `turtle`) where every style wins across a 24-match pair sweep (`rush` 8/12, `boom` 8/12, `tech` 5/12, `turtle` 3/12; USA 14–10 Russia) | Tune Turtle/Tech matchups further from human play feedback |
| Expansion tension | Base fields (85–105/well) dry up around minute 6–8; expansions (145–190) and center (210–260) hold much richer oil; derricks yield $900/min; forward refineries beside explored wells and $2000 MCVs make expanding practical; blind AIs scout, expand (48/48 in sweep), fortify and defend expansions across Random, Crossroads (bridged flank pockets) and Ridge Line (behind-ridge oil basins) | More themed hand-made maps (e.g. urban/airbase layouts) |
| Readability and control | Ack sounds, health bars, crisp ground rings & selection brackets, 3D order markers, team color on models scaled by `Presentation` `t`, distinct class silhouettes, capped/thinned smoke | Close-up camera band & zoom-driven post-processing in progress |
| Scale and pacing | Map 96 × 96, bases ~100 cells apart; early (infantry + Scout/IFV) → mid (Radar + MBT + arty/drones) → late (air + Tech Center + Tier 4) composition shifts; unit & building scale tuned (67 fps at 200 units / 1080p) | Fine-tune early/mid/late timings from human play |
| Economy and base building | Tankers, pumpjacks, power, derricks, forward refineries, multi-factory production speed bonus, unpowered/production/idle-tanker/well-fill status overlays | Economy pacing not yet tuned from human play |
| Distinct units and counters | 40+ units with weapon/armor stats and distinct top-down vehicle silhouettes (MBT, IFV, AA, artillery, EW, trucks) | Bespoke 3D models still planned for stand-in slots (TOS-1A, M-SHORAD, Pantsir 8×8) |
| Faction personality | Real names, unique units per side, distinct US (clean two-tone NATO chirp) vs Russia (harsher single-tone VHF + static) radio acknowledgements | No voice lines or faction UI chrome variants yet |
| Skirmish AI | Blind fog-honest AI with 4 distinct personalities (`rush`, `boom`, `tech`, `turtle`) and 3 deterministic difficulty levels (`Easy`, `Normal` default, `Hard`) in `StartMenu` & `AiDifficulty`; Easy/Normal gate early attacks (~6:00+) and support strikes (~8:00+) so new players can build a base; Hard keeps full pressure; scouts & expands with forward refineries/MCVs, defends expansions, fans out in fog to finish games | Smarter tactical micro (focus fire, kiting, counter-picking enemy army comps) still future work |
| Longevity | Seeded `"Random"` map generator, deterministic JSON hand-made maps (`maps/*.json`), and data-driven JSON unit rosters (`data/units/*.json`, `RulesLoader`) powering 84 units across 6 nations | Expand nations toward 150+ units; add custom map/mod browser |
| Atmosphere | Bus graph with F1 dB mixer and ~6 dB music ducking + `-7.5 dB` explosion-under-voice ducking; 3-track adaptive cross-fading music (menu/calm/combat); biome wind/birds + fight-scaled distant artillery & small-arms bed; 4–80 m positional 3D combat SFX with cooldowns & voice caps; 219 spoken faction/class unit voice acknowledgments in English, Russian & Persian (`UnitVoice`, `test_unit_voice.gd`) plus priority radio alerts (`test_audio.gd`); desert & temperate skies/haze | Live-recorded actor voice packs for Russian/Persian and map-specific foley |
| Dual-scale presentation | Camera bands 4–80 m with pitch curve (−60° to −15°) and anti-clipping, free spectator camera (`V`: pause, orbit, fly, slow-mo 0.25×, zero shake), `t`-driven post/DOF/volumetric haze/shadows, 5.74× close VFX density with heat shimmer & muzzle lights, 256-cap persistent tracks/craters/bouncing debris, and `VISIBILITY_RANGE_FADE_SELF` LOD cross-fades | Hero vehicle/building/infantry LOD0 art polish continuing in dedicated asset passes |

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

## UI and HUD

The command interface follows a dark industrial military aesthetic: high-contrast gunmetal slate
panels, crisp 1 px borders with subtle bottom bevels, and team-color accents only (US steel blue /
Russia crimson), keeping 85.6% of the 1920×1080 viewport open for the battlefield.

### Theme and StyleBoxes (`assets/ui/aegis_theme.tres`, `scripts/ui/ui_theme.gd`)

- **Theme resource:** `assets/ui/aegis_theme.tres` wired to reusable `StyleBoxFlat` resources under
  `assets/ui/styles/` (`panel_shell.tres`, `panel_card.tres`, `panel_recessed.tres`,
  `btn_normal.tres`, `btn_hover.tres`, `btn_pressed.tres`, `btn_disabled.tres`, `bar_bg.tres`,
  `bar_fill.tres`, `tooltip_panel.tres`, `scroll_track.tres`, `scroll_grabber.tres`).
- **Palette:** Shell `#11161d` (`96%` alpha, `2 px` left border + `3 px` top team accent), cards
  `#19202a` (`1 px` border `#334559`), recessed wells `#0b0f15`, tiles `#1e2733` (hover `#283648`,
  locked `#13181e`). Semantic colors: credits gold `#facc47`, healthy/ready green `#38db75`,
  progress cyan `#47b8fa`, warning amber `#f5b82e`, alert/low-power red `#f2473d`.
- **Runtime team tinting:** `UiTheme.for_team(team_color)` duplicates the base theme with
  team-accented hover/focus/pressed borders and top shell trim (`UiTheme.make_shell`).
- **Fonts:** Godot's built-in sans-serif (zero third-party font licensing risk). Sizes tuned for
  1080p play at the 40 m camera: credits `24 px`, headers/titles `14–15 px`, tabs/stats/badges
  `10–12 px`, HUD notifications `14 px`.

### 3D Portrait Icon Pipeline (`tools/render_icons.gd` → `assets/ui/icons/`)

- Every unit, building, and support strike icon is rendered directly from our own 3D models at
  `192×192` transparent PNG (`MSAA 4×`, studio 3-point key/cool-rim/fill lighting, consistent 3/4
  angles, LOD0 forced, automatic AABB framing) — zero third-party icon art.
- Shared units whose models differ by faction (`rifleman`, `rocket_soldier`, `aa_soldier`,
  `engineer`, `sniper`, `point_defense`) also ship `<def_id>_russia.png`; strikes ship
  `strike_<power_id>.png`.
- Regenerate anytime with `godot --path . -s res://tools/render_icons.gd`.

### Sidebar, HUD and Feedback Layout Numbers (1920×1080)

| Element | Dimensions / Behavior |
|---|---|
| Command sidebar (`Sidebar.WIDTH`) | `276 px` wide (`14.4%` of 1920 px; leaves `1644 px` battlefield), `8 px` inner margins (`260 px` content) |
| Resource header | Faction header + match clock, `$` credits (`24 px`), `PWR OK / HIGH LOAD / LOW PWR` badge, `10 px` power bar, explicit `LOW POWER - 50% BUILD / RADAR OFF` alert strip |
| Radar minimap bezel | `236×236 px` `Minimap` inside machined recessed frame with `ONLINE / OFFLINE / JAMMED` status |
| Production tabs | 6 tabs in 3×2 grid (`Structures`, `Defense`, `Infantry`, `Vehicles`, `Aircraft`, `Strikes`, hotkeys `F2–F7`) with active-queue (`*`) and structure-ready (`!`) markers |
| Active queue strip | Auto-hiding horizontal strip showing active queues across all categories with portrait, `%`/`RDY`, count `×N`, progress bar, and direct `x` / right-click cancel |
| Build tiles (`ProductionButton`) | 2-column grid of `122×94 px` portrait tiles (`56 px` icon stage, `Q/W/E/T/Y/U/I/O/F/G` hotkeys, cost + power delta, `LOCK: <Prereq>` banner, progress fill + bar, `x` & right-click cancel) |
| Progressive-disclosure briefing (`BuildDetailCard`) | Auto-hiding left-accented card below the build grid: hovering or clicking any build tile (including locked ones) or strike card displays its `Rules` description, cost/build time/power/HP, grants & unlocks (`+100 power`, `Unlocks: ...`), live `OK/MISSING` prerequisites, and `Strong vs / Weak vs` matchups; switching tabs clears it |
| Selection intel (`SelectionPanel`) | Collapsible bottom card (`-`/`+`); compact idle strip when empty; single unit/building shows `56×56` portrait + veterancy, HP bar, status pills (`UNPOWERED`, `PRODUCING`, `PINNED`, `JAMMED`, `REPAIRING`, `EW ACTIVE`, `CARGO`, `IDLE`), context actions (`Deploy`/`Unload`/`Repair`/`Sell`), and stats/weapons; multi-unit shows clickable unit-type filter roster |
| Spectate scoreboard (`SpectatePanel`) | Gold-striped `SPECTATING` clock header + team-striped faction cards with credits, power bar + `LOW` badge, army value (`u / b`), and live production readout |
| HUD (`Hud`) | Top-left accented notification toasts (`4.5 s`, auto-cleared on match start, consecutive duplicates merge with `(xN)` count, building-ready toasts name the structure and explain sidebar + map placement), top-right superweapon countdown cards, bottom-left dark-backed controls strip, centered victory/defeat modal |
| Zoom-adaptive dimming (`Hud.zoom_t_for`) | `zoom_t = smoothstep(14.0, 40.0, cam.zoom)` (`1.0` at tactical 40 m, `0.0` at ≤ 14 m close-up): dims controls strip (`1.0 → 0.25`), toast log (`1.0 → 0.75`), and order lines (`1.0 → 0.22`) while keeping the `96%`-alpha `#11161d` command sidebar and superweapon alerts legible over both brightest midday desert and darkest shaded/temperate terrain (`docs/PRESENTATION_STANDARD.md` Rule 5) |
| Order & selection feedback (`OrderFeedback`) | Zero-lag tactical box selection with corner brackets and unit count; fading move/attack-move/attack/rally lines; active crimson attack lines; live dashed shift-queue path preview; cyan building rally line; ack sound on every accepted order |
| Repeatable UI capture | `godot --path . -s res://tools/ui_shots.gd -- <out_dir> [prefix]` (6 deterministic 1080p shots) |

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
| Camera | Arrows, screen edge, middle-drag, wheel zoom (4–80 m), Space = home |
| Free spectator / cinematic | `V` = free spectator (`WASD`/`QE` fly, drag look, mid/Alt-drag orbit, `O` recenter, `P`/`Space` pause, `T` 0.25× slow-mo, `[`/`]` speed, `V`/`Esc` exit), `C` = cinematic follow |
| Debug menu | F1 |

## Current state (2026-12-20)

The playable skirmish MVP and **Campaign Milestones 1, 2 & 3 (Variant C "Fronts")** are in the game:
- **Campaign (`scripts/campaign/`, `scripts/ui/campaign/`):** accessible from `StartMenu` via **New campaign** / **Continue campaign** alongside unchanged Skirmish. Deterministic integer turn-based Fronts sim (6 belligerent nations: US/Poland/Ukraine vs Russia/Iran/China + 4 neutral diplomatic actors: Turkey/Saudi Arabia/India/Kazakhstan; 15 theater regions across Eastern Europe, Middle East, East Asia; `CampaignCommand` mutations, `state_hash`, `SaveData` v4/`SaveStore` persistence with Milestone-1 & Milestone-2 save migration, deterministic `CampaignAi` & `CampaignDiplomacyAi` turns). Includes **Road & rail logistics** (`CampaignLogistics`: BFS supply paths back to capitals/ports, junction capture cut-offs with per-turn supply decay, broken/red rail rendering, and turn-based rail interdiction strikes), **National economy** (`CampaignEconomy`: integer GDP, Gulf/Caspian/Siberia oil income, industry level, imports, and coalition-wide + bilateral player/AI sanctions in the Nation Economy panel), **Factory production** (`CampaignProduction`: regional factory queues building 5 division types — mechanized, armored, air assault, air defense, artillery — over N turns with cancel refunds and capture halt), and **Diplomacy & Escalation** (`CampaignDiplomacy`, `CampaignDiplomacyActions`, `CampaignDiplomacyAi`, `CampaignDiplomacyPanel`: `-100..100` pair relations driving allied/friendly/neutral/hostile/at-war states, courting neutrals into alliances, bilateral sanctions, allied expeditionary reinforcements, local front ceasefires, 0–5 escalation ladder with superweapon/capital/homeland-strike triggers, Lv 5 mutual nuclear defeat, AI de-escalation at Lv 4, persistent top-bar 6-pip Escalation Gauge, and 1080p Diplomacy modal). Dark ops-room map with Natural Earth outlines (`assets/campaign/world_outline.json`), zoom-scaled min-size labels with single per-region strength badges at world zoom and division chips at theater zoom, `ZoomInput` zoom, drag pan, and skirmish battle hand-off/hand-back (`tests/test_campaign.gd`, `tests/test_campaign_m2.gd`, `tests/test_campaign_m3.gd`, `tools/campaign_bot.gd`).
- **Skirmish:** menu → match vs AI → victory/defeat → play again.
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

The ranked plan now lives in "Design pillars" → "Next steps"; the list below is the older roadmap.

1. [x] Skirmish MVP: build → harvest → produce → fight → win.
2. [x] Oil economy: pumpjack wells and fuel tankers.
3. [x] Prototype winners promoted: airfield sorties (airstrike A) and midday desert (look A).
4. [x] Real factions: United States vs Russia with real unit names.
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
13. [x] More maps (hand-made layouts on top of the seeded generator: Crossroads & Ridge Line in `maps/*.json`), then a map editor.
14. [x] Veterancy (3 ranks with chevrons, modest bonuses, Elite slow self-heal).
15. [x] Campaign Milestone 1 (Variant C "Fronts": deterministic campaign sim, dark ops-room world map, AI turns, save/load, and skirmish battle hand-off/hand-back).
16. [x] Campaign Milestone 2 (Road & rail supply paths + interdiction strikes, integer national economy with Gulf/Caspian/Siberia oil & coalition sanctions, multi-turn regional factory production queues for 5 division types, Milestone-1 save migration, and world-zoom readability).
17. [x] Campaign Milestone 3 (Diplomacy & Escalation Ladder: `-100..100` nation-pair relations, 4 neutral actors, influence-driven diplomatic actions including courting, alliances, bilateral sanctions, allied reinforcements, local ceasefires, hot-line de-escalation, 0–5 escalation ladder with superweapon/capital/homeland triggers and Lv 5 mutual nuclear loss, deterministic AI diplomacy, Milestone-2 save migration, top-bar gauge, and 1080p Diplomacy panel).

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
| 2026-12-20 | 😀 (New-player pass) | E2E bot on default settings was wiped before 4:00 by an AI tank wave + Kinzhal strike, identical "Construction complete" toasts stacked 3 lines, and Russian infantry looked neon toy-soldier green up close | Added deterministic `AiDifficulty` (Easy / Normal default / Hard) in `StartMenu` & sim (Normal gates attacks until 6:00 with a capped probe until 8:00, and gates support strikes/air raids until 8:00; Hard keeps full immediate pressure), merged consecutive HUD toasts with `(xN)` counts and named ready structures (`<Building> ready - click it in the sidebar, then click the map to place it.`), and re-graded Russian EMR/Ratnik HQ + LOD1 uniforms to desaturated olive-green with darker brown-grey breakup (mean sat 0.53 → 0.25); passive human survives past 8:00 on Normal, AI-vs-AI balance sweep finishes in 9:06–12:45 with 0 stalemates, and windowed bot passes with player base standing; `tests/test_newplayer.gd` guards all three |
| 2026-12-20 | 😀 (Hand-made maps) | Added deterministic JSON map format (`MapLoader`, integer heights & bridges, tiered oil fields, derricks, starts), two distinct point-symmetric 1v1 maps (`Crossroads` with open center + two bridged flank rivers; `Ridge Line` with a tall central ridge, three passes, and rich behind-ridge oil), 3D concrete `BridgeView`, minimap bridge/ridge shading, and `StartMenu` map picker (`Random / Crossroads / Ridge Line`) | 3-seed AI-vs-AI sweeps (aggression 5) finished with 0 stalemates and both sides winning on each map: Crossroads 9:13–9:36 (RU 2–1 US), Ridge Line 8:44–9:22 (RU 2–1 US); lockstep hashes match across runs, 80 m overviews verified via `tools/map_shots.gd`, windowed bot passes 10/10 at 76.3 fps; `tests/test_maps.gd` guards loading, symmetry, reachability, picker, AI completion and determinism |
| 2026-12-20 | 😀 (Real-place maps & bridge) | Upgraded Crossroads road bridges from flat slabs to modular Blender 5.3 LOD0/LOD1 concrete-and-asphalt girder bridges (`BridgeView`: curbs, steel guardrails, cutwater river piers plunging into visible river water, sloped abutment ramps, smooth unit deck elevation; 5,520 tris LOD0 / 1,728 tris LOD1) and added two point-symmetric real-place skirmish maps (`Oil Terminal` coastal tank farm/refinery/piers with two land approaches; `Airbase` abandoned military airfield with 120 m runway kill zone, 6 hardened aircraft shelters, ATC towers, perimeter fence, and rich airfield oil) rendered via `MapLandmarksView` | 3-seed AI-vs-AI sweeps (aggression 5) finished with 0 stalemates and both sides winning on each map: Oil Terminal 9:13–9:45 (US 2–1 RU), Airbase 11:25–13:07 (RU 2–1 US); lockstep hashes match across runs, before/after bridge shots (40 m & 6 m) and 80 m / 40 m map shots verified, windowed bot passes 10/10 with 0 errors at 83.8 fps; `tests/test_real_maps.gd` guards loading, symmetry, reachability, landmark/pathing contract, bridge LOD budgets, AI completion and determinism |
| 2026-12-20 | 😀 (Nations Step 1: data-driven rosters, Iran & national variants) | Moved all unit/building stats out of `Rules` code into deterministic `data/units/*.json` loaded by `RulesLoader` (bit-for-bit identical baseline stats and `3378458622` lockstep hash), added Iran as the 3rd playable skirmish faction (16 asymmetric units: Basij/IRGC/Toophan/Quds, ZU-23 Technical, Boragh IFV, Zulfiqar-3 & Karrar MBTs, Fajr-5 MLRS, Fateh-110 TEL, Shahed-136 ×6 swarm, Mohajer-6, Ababil-3, HESA Kowsar, Bavar-373 SAM, Missile City Silo + Qiam-1/Shahab-3 strikes), and added pure-data national variants for Poland (8), Ukraine (7), and China (9) wired into campaign battle rosters (84 total units across 6 nations) | AI-vs-AI sweeps (aggression 5, seeds 1–3) finished with 0 stalemates and both sides winning: Iran vs USA 9:21–10:15 (USA 2–1 Iran; 5-seed Iran 3–2 USA), Iran vs Russia 9:57–10:18 (Iran 2–1 Russia; 5-seed Iran 4–1 Russia); `tests/test_nations.gd` guards golden baseline, lockstep hash, bad-file errors, Iran roster/AI/StartMenu, national campaign rosters, and balance |
| 2026-12-20 | 😀 (Nations Step 2 balance fix) | After growing the roster to 162 units across 13 nations, Iran swept Russia 3–0 in seeds 1–3 (`test_iran_vs_us_and_russia_balance_no_stalemates`): Step-2 Iranian Tier-3 air/drones (`arash2` 48 HP/185 dmg, `shahed129` 34 dmg, `su22_ir` 3×165) and cheap artillery/SAMs (`kowsar_mlrs`, `raad2`, `sayyad_sam`) overwhelmed Russia once Tech Center completed, with `arash2` (20% roll) stacking on top of `shahed136` (25% roll) | Tuned only Step-2 Iran unit stats (`arash2`, `shahed129`, `su22_ir`, `sayyad_sam`, `kowsar_mlrs`, `raad2` in `data/units/iran.json`) and lowered Iran's `arash2` AI roll (`0..4` → `0..6` in `AiStrikes`), leaving all USA/Russia units, golden baseline, and lockstep hash `3378458622` untouched. Full 9-match sweep (aggression 5, seeds 1–3) finished with 0 stalemates and every side winning: USA vs Russia 10:14–11:35 (Russia 2–1 USA), Iran vs USA 10:18–11:59 (USA 2–1 Iran), Iran vs Russia 9:37–11:18 (Russia 2–1 Iran) |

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
- Skies: Poly Haven HDRIs (CC0): `kloofendal_48d_partly_cloudy_puresky_2k.hdr` (desert) and
  `farmland_overcast_2k.hdr` (temperate). Desert & temperate terrain PBR textures: ambientCG and
  Poly Haven (CC0): `aerial_grass_rock` (`temperate_grass_*`), `aerial_mud_1` (`temperate_mud_*`),
  `forrest_ground_01` (`temperate_forest_*`). Conifer trees (`conifer_spruce_01/02.glb`,
  `conifer_pine_01.glb`, `467–563` tris each): built in Blender 5.3 (`tools/blender/build_conifers.py`)
  using Poly Haven `pine_tree_01` bark and `fir_sapling_medium` needle sprigs (all CC0 1.0).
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
- Sketchfab vetted faction roster & infantry weapons (2026-12-20, all CC BY 4.0, full URLs and
  exact `"Changes:"` in `assets/CREDITS.txt`): `ifv` M2/M3 Bradley (mansoorsajidp), `ifv_ru`
  BMP-3 (Lampi / lampilamp), `tos1a` tracked TOS-1A Solntsepyok (Prisma3dModel / Prisma3dModel4),
  `rocket_artillery` M142 HIMARS (Denys.Cherkasov), `ballistic_launcher` 8x8 Iskander-M TEL
  (dofash_76), `sam_launcher` MAN 8x8 Patriot (xFORTUNAx), `aa_vehicle` 8x8 Pantsir-S1
  (SanderWolf_), `recon_ru` GAZ-2975 Tigr-M (maxwikdahl), `transport_helicopter` UH-60 Black
  Hawk (helijah), `transport_heli_ru` Mi-8 (jeandiz), `attack_drone` MQ-9 Reaper (Tyler V Howell /
  TVHowell), `loitering_munition` Geran-2/Shahed-136 (Chenzoss), `tomahawk` BGM-109 Tomahawk
  (rickslash), and 11 infantry weapons sharing 1 CC0-derived 1K PBR atlas (`m4a1` haoliu95,
  `ak74m` FJH, `ak12` rwroclav, `javelin` GoldbergR, `kornet` XEPCOH_552, `stinger`/`igla`
  xFORTUNAx, `svd` WillyG99, `m110` DU1701, `pkm`/`m249` TastyTony; verified in
  `tests/test_sketchfab_models.gd`). The B-2 uses the procedural `StrikeModels.b2_bomber`.
- Sketchfab vetted real-models pass 1 (2026-12-20, 7 CC BY 4.0 + 1 CC0 1.0, full URLs and exact
  `"Changes:"` in `assets/CREDITS.txt` Section 20): `t14_armata` T-14 Armata (ScurvyWoof, CC BY 4.0,
  2K hero PBR), `bmpt` BMPT Terminator 2 (SanderWolf_, CC BY 4.0), `tor_m2` 9K332 Tor-M2 with
  spinning `AaRadarBar` (Chenzoss, CC BY 4.0), `m109a7` M109A7 Paladin (Txy2u, CC BY 4.0, also
  mapped as tracked 155 mm SPH stand-in for `raad2`/`as90`/`firtina`/`k9_vajra`/`krab`/`pzh2000`),
  `su57` Sukhoi Su-57 Felon with Russian pixel camo (mgg8, CC0 1.0), `f15ex` Boeing F-15EX Eagle II
  (xFORTUNAx, CC BY 4.0), `attack_heli_ru` Kamov Ka-52 Alligator with counter-rotating coaxial twin
  `Main_Rotor`/`Main_Rotor_Upper` + dual `HeliAnimator` rotor discs for Russia & Russian-kit
  variants (maddex88, CC BY 4.0; US keeps Apache), and `tb2_bayraktar` Bayraktar TB2 twin-boom UCAV
  with `PusherProp` (Kellot, CC BY 4.0, also mapped for `mohajer6`/`ababil3`); verified in
  `tests/test_vehicle_models.gd` and `tests/test_model_roles.gd`.
- Sketchfab vetted real-models pass 2 — ground vehicles (2026-12-21, 4 CC BY 4.0, full URLs and
  exact `"Changes:"` in `assets/CREDITS.txt` Section 21): `type99a` PLA Type 99A MBT (philano,
  CC BY 4.0, 2K hero PBR), `challenger2` UK Challenger 2/3 MBT (buh / buh-late, CC BY 4.0, 2K hero
  PBR, mapped to `challenger3`), `k2` K-2 Black Panther MBT (jjj0605 / pejucho, CC BY 4.0, 2K hero
  PBR, mapped to `k2pl` and stand-in `altay`), and `s400` S-400 Triumf 8x8 4-tube SAM TEL
  (Chenzoss, CC BY 4.0, mapped to truck-mounted long-range/tactical SAM stand-ins `hq9`, `bavar373`,
  `pongae5`, `sayyad_sam`, `buk_mb3k`; Russia's fortified `sam_site` stays on `sam_site`); verified
  in `tests/test_vehicle_models.gd` and `tests/test_model_roles.gd`. Two pass-2 ground downloads
  were rejected on provenance and never imported: `leopard2a4` (`MirzaArrafiERV_45`, previously
  rejected uploader with game-rip `chassis.0`/`misc_a.*` materials) and `bm21` (`lm9241221`,
  contains Arma RV Engine material name `bm21_glass_co` and `AnyConv_com__*` converted textures).
- Sketchfab vetted real-models pass 3 — heavy ground vehicles (2026-12-21, 5 CC BY 4.0, full URLs
  and exact `"Changes:"` in `assets/CREDITS.txt` Section 21): `altay` Turkish Altay MBT (Kellot,
  CC BY 4.0, 2K hero PBR, parade flags removed), `leclerc` French Char Leclerc XLR MBT (andertan,
  CC BY 4.0, 2K hero PBR, decimated 114.4k → 37.5k LOD0, mapped to `leclerc_xlr`), `oplot`
  Ukrainian T-84 BM Oplot-M MBT (renat3846, CC BY 4.0, 2K hero PBR, mapped to `t84_oplot`),
  `pzh2000` German Panzerhaubitze 2000 155 mm SPH (gogiart / agt14032013, CC BY 4.0, decimated
  392.5k → 33.4k LOD0), and `buk` Buk-M2EK / Buk-MB3K 6×6 wheeled medium-range SAM TELAR with
  rotating radar turret and 4 raised 9M317 missiles (azlan, CC BY 4.0, mapped to `buk_mb3k` and
  stand-in `akash_sam`); verified in `tests/test_vehicle_models.gd` and `tests/test_model_roles.gd`.
  One pass-3 download (`kirpi` by `Feraxion`) was skipped because the uploaded model is a literal
  hedgehog animal (*kirpi* in Turkish), not a BMC Kirpi MRAP.
- Sketchfab vetted real-models pass 4 — ground vehicles (2026-12-21, 4 CC BY 4.0, full URLs and
  exact `"Changes:"` in `assets/CREDITS.txt` Section 20): `leopard2` German/Polish Leopard 2A8 /
  2PL MBT (dannzjs, CC BY 4.0, 2K hero PBR, decimated 255.9k → 34.6k LOD0, mapped to `leopard_2pl`
  and `leopard_2a8`), `gepard` German Flakpanzer Gepard tracked twin-35 mm SPAAG with spinning rear
  search radar `AaRadarBar` (S1Priv, CC BY 4.0, 21.4k LOD0, mapped to `gepard` and twin-35 mm SPAAG
  stand-in `korkut_aa`), `hq9` Chinese PLA HQ-9B 8×8 SAM TEL with 4 elevated cylindrical launch
  canisters (Chenzoss, CC BY 4.0, decimated 120.0k → 31.8k LOD0, mapped to `hq9`), and `t72`
  classic cast-turret T-72 MBT (jorasketch, CC BY 4.0, 2K hero PBR, decimated 138.4k → 32.8k LOD0,
  mapped to `t72b3m_by` and turreted MBT stand-in `zulfiqar`); `sf_dl4/himars` (`Denys.Cherkasov`,
  Sketchfab `9335f45a54e74ffea9301acf17615630`) is already shipped as `rocket_artillery` and already
  serves the US M142 HIMARS plus all 7 wheeled truck-MLRS stand-ins (`homar_k`, `pinaka_mlrs`,
  `phl16`, `kowsar_mlrs`, `fajr5`, `polonez_m`, `kn25_mlrs`); verified in
  `tests/test_realmodels4_vehicles.gd` and `tests/test_model_roles.gd`.
- Sketchfab vetted real-models pass 5 — wheeled vehicles (2026-12-21, 5 CC BY 4.0, full URLs and
  exact `"Changes:"` in `assets/CREDITS.txt` Section 20): `jackal` British Jackal 2 MWMIK 4×4
  desert recon truck with custom CC0 roof M2HB .50 cal HMG & shield (Mayess, CC BY 4.0, 27.4k LOD0,
  mapped to `jackal`), `ebrc_jaguar` French EBRC Jaguar 6×6 40 mm CTAS + Akeron MP recon vehicle
  (ROIF / ROIF9, CC BY 4.0, 4.8k LOD0 re-shaded in Scorpion `Paint_Drab`, mapped to `ebrc_jaguar`),
  `typhoon_mrap` KamAZ-53949 Typhoon-K 4×4 MRAP with 12.7 mm Kord RWS (Inmate / Inmate3108,
  CC BY 4.0, 13.9k LOD0, mapped to 4×4 MRAP stand-ins `toufan_mrap`, `cayman_scout`, `kirpi`, and
  `kalyani_m4`), `g6` Denel G6 6×6 155 mm wheeled self-propelled howitzer (DesertFox / desertfox2,
  CC BY 4.0, 13.1k LOD0, mapped to wheeled 155 mm SPH stand-ins `bohdana`, `caesar_sph`, and
  `pcl181`), and `kozak` Ukrainian Kozak-5 / Kozak-2M 4×4 turreted MRAP (ROIF / ROIF9, CC BY 4.0,
  2.7k LOD0 with turreted variant isolated and flush armored windows, mapped to `kozak`); all 5
  registered in `CombatSurface.WHEELED_ROLES` and verified in `tests/test_realmodels5_vehicles.gd`
  and `tests/test_model_roles.gd`.
- Derived kitbash pass K1A — US, Russia & Iran launchers, air defense, drones & artillery
  (2026-12-21, built in Blender 5.3 from committed CC BY 4.0 repo donors + original CC0 geometry,
  full donor credits in `assets/CREDITS.txt` Section 20): `avenger` (HMMWV + Stinger pods/M3P),
  `malka` (7-roadwheel 2S7M 203 mm siege gun + earth spade), `krasukha` (KamAZ 8×8 + KUNG shelter +
  rotating 3-dish `EwDish`), `fajr5` (6×6 4-tube 333 mm MLRS), `fateh110` (6×6 TEL + finned SRBM),
  `bavar373` (sand 8×8 TEL + 4 square vertical Sayyad-4B boxes), `kowsar_mlrs` (4×4 40-tube 122 mm
  MLRS), `sayyad_sam` (6×6 Khordad-15 TELAR + phased-array radar + `AaRadarBar`), `switchblade600`
  (tandem-wing loitering drone), `ababil3` (twin-boom H-tail drone), `shahed129` (bulbous-nose
  V-tail UCAV), and `kowsar` (twin-tail F-5 derivative strike jet); verified in
  `tests/test_kitbash_k1a.gd`.
- Derived kitbash pass K1B — US & Iran armour, trucks & artillery (2026-12-21, built in Blender 5.3
  from committed CC BY 4.0 repo donors + original CC0 geometry, full donor credits in
  `assets/CREDITS.txt` Section 20): `m10_booker` (US 105 mm light tank: ASCOD-2/Ajax hull + compact
  Abrams turret + 105 mm M35 gun), `zulfiqar` (Iranian Zulfiqar-3: T-72 hull/125 mm gun + new
  angular welded Abrams-style turret in desert sand), `karrar` (Iranian Karrar: T-72 hull + heavy
  ERA/slat cage + converted T-90M turret + tall RCWS + faceted thermal-shrouded 125 mm gun),
  `raad2` (Iranian Raad-2 155 mm SPH: T-72 tracked chassis + travel lock/spades + reshaped M109
  turret/155 mm gun + twin recuperators & DShK cupola), `zu23_technical` (4×4 desert pickup truck +
  extracted twin 23 mm ZU-23-2 autocannon), `boragh_ifv` (BMP-1-profile tracked IFV + 1-man 23 mm
  turret & side Toophan ATGM pod), and `toufan_mrap` (bonneted 4×4 V-hull MRAP + hexagonal open-top
  12.7 mm DShK turret); verified in `tests/test_kitbash_k1b.gd`.
- Derived kitbash pass K2A — Europe & Turkey tracked vehicles & HISAR-O+ (2026-12-21, built in
  Blender 5.3 from committed CC BY 4.0 repo donors + original CC0 geometry, full donor credits in
  `assets/CREDITS.txt` Section 20): `borsuk` (Polish amphibious BWP Borsuk IFV + ZSSW-30 + Spike-LR),
  `krab` (Polish AHS Krab 155 mm L/52 SPH on K9 hull + AS-90 Braveheart turret), `ajax_ifv`
  (British heavy boxy 7-wheel Ajax + shrouded 40 mm CT40 + Orion sight), `as90` (British AS-90
  155 mm L/39 SPH), `stormer_hvm` (British compact tracked Stormer HVM + twin 4-tube Starstreak pods
  + ADAD IR dome), `puma_ifv` (German Level-C wedge-armored SPz Puma + offset remote 30 mm + MELLS),
  `tulpar_ifv` (Turkish 7-wheel Otokar Tulpar + Mizrak-30 + OMTAS), `korkut_aa` (Turkish ACV-30
  amphibious hull + central twin-35 mm ATOM turret + spinning `AaRadarBar`), `firtina` (Turkish
  T-155 Firtina 155 mm L/52 SPH on K9 hull + wedge turret + SARP RCWS), and `hisar_o` (Turkish
  bonneted 6×6 Zetros SAM battery with 6 square vertical-launch canisters); verified in
  `tests/test_kitbash_k2a.gd`.
- Derived kitbash pass K2B — Europe & Turkey wheeled vehicles & heavy bomber drone (2026-12-21,
  built in Blender 5.3 from committed CC BY 4.0 repo donors + original CC0 geometry, full donor
  credits in `assets/CREDITS.txt` Section 20): `homar_k` (Polish 8×8 Jelcz P882.57 MLRS + twin
  6-tube 239 mm Chunmoo pods), `bohdana` (Ukrainian 6×6 bonneted KrAZ double-cab 155 mm L/52 open
  SPH), `baba_yaga` (Ukrainian heavy hexacopter bomber drone with 6 spinning `LiftProp_1..6` rotors
  & 4-round 82 mm mortar rack), `vbci` (French 8×8 slab-armored IFV + 25 mm Dragar turret),
  `caesar_sph` (French 6×6 cab-over Renault Sherpa 5 155 mm L/52 SPH + wide rear earth spade),
  `fennek` (German ultra-low 1.78 m 4×4 wedge scout + extended BAA sensor mast & 40 mm GMG RWS),
  `boxer_crv` (German 8×8 drive + stepped rear mission module + 30 mm RCT30 turret & MELLS pod),
  `iris_t_slm` (German MAN 8×8 SAM battery + 8 vertical square canisters in 4×2 block), and `kirpi`
  (Turkish 7.35 m bonneted BMC Kirpi II 4×4 MRAP + ASELSAN SARP 12.7 mm RCWS); verified in
  `tests/test_kitbash_k2b.gd`.
- Derived kitbash pass K3A — China & India vehicles & aircraft (2026-12-21, built in Blender 5.3
  from committed CC BY 4.0 repo donors + original CC0 geometry, full donor credits in
  `assets/CREDITS.txt` Section 20): `dongfeng_mengshi` (Chinese CSK-181 4×4 + QJZ-89 12.7 mm
  shielded cupola), `zbd04a` (Chinese slab-sided amphibious IFV + angular turret + 100 mm & 30 mm
  twin barrels), `pgz09` (Chinese 6-wheel twin-35 mm SPAAG + front dish, HN-6 pods & spinning
  `AaRadarBar`), `pcl181` (Chinese 6×6 recessed split-cab 155 mm L/52 SPH + rear spades), `phl16`
  (Chinese 8×8 Wanshan MLRS + two huge 370 mm 4-cell pods), `wing_loong` (Chinese 20.5 m Wing Loong
  II UCAV + upturned winglets, 6 BA-7 ATGMs, V-tail + ventral fin & `PusherProp`), `kalyani_m4`
  (Indian short-nose high-clearance 4×4 armored scout + 12.7 mm NSV RCWS), `abhay_ifv` (Indian
  BMP-2 Sarath ribbed-glacis tracked IFV + 30 mm 2A42 & roof Konkurs-M ATGM), `arjun_mk1a` (Indian
  7-wheel wide Kanchan MBT + massive boxy turret, ERA wedges & 120 mm rifled gun, 2K hero PBR),
  `k9_vajra` (Indian desert-tan K9 Vajra-T 155 mm L/52 SPH + APU/AC pack), `pinaka_mlrs` (Indian
  BEML-Tatra 8×8 2+2 axle MLRS + two 6-tube 214 mm pods), `akash_sam` (Indian tracked 3-missile
  ramjet SAM on tilted open rail), `prachand_heli` (Indian slim faceted tandem HAL LCH Prachand +
  4-blade `Main_Rotor`/`Tail_Rotor` & wheeled gear), and `tejas_mk1a` (Indian compact single-engine
  tailless compound-delta HAL Tejas Mk-1A built cleanly from committed CC BY 4.0 Su-22 retractable
  gear + original CC0 airframe); verified in `tests/test_kitbash_k3a.gd`.
- Derived kitbash pass K3B — North Korea, Belarus & unique Tier-4 strategic buildings (2026-12-21,
  built in Blender 5.3 from committed CC BY 4.0 repo donors + original CC0 geometry, full donor
  credits in `assets/CREDITS.txt` Section 20): `chonma_ifv` (North Korean 8×8 M-2010 Chunma-D boat
  hull + twin 14.5 mm & Bulsae-3 ATGM), `m2020_mbt` (North Korean M2020 Cheonma-2: T-72 running gear
  + T-14-like slab turret, 4 corner APS tubes & twin Bulsae-3 pod), `koksan` (North Korean M-1989
  170 mm L/52 long-barrel open siege gun on 8.25 m tracked chassis + rear spades), `kn25_mlrs`
  (North Korean 4-axle 8×8 truck + four huge 600 mm launch tubes), `pongae5` (North Korean 6×6
  S-300-like SAM TEL + 4 near-vertical ribbed canisters), `saetbyol9` (North Korean 20 m Reaper-like
  MALE UCAV + 6 underwing pylons & `PusherProp`), `cayman_scout` (Belarusian 4×4 Caiman low-slung
  amphibious recon hull + 12.7 mm NSVT), `volat_v2` (Belarusian MZKT Volat V2 8×8 chisel-nose IFV +
  Adunok-BM 30 mm & Konkurs-RB), `polonez_m` (Belarusian 8×8 MZKT-7930 + twin 4-tube 301 mm pods),
  `groza_ew` (Belarusian 6×6 Groza-S EW truck + tall telescopic mast & rotating `EwDish` array),
  plus original CC0 `BuildingMaterials` PBR Tier-4 structures `strategic_us` (US Strategic Command:
  hardened bunker, stealth flying-wing canopy, twin white radomes, comms tower & `RadarDish`) and
  `strategic_ir` (Iranian Missile City Silo: concrete tunnel bunker, open blast silo, upright
  Shahab-3 ballistic missile & launch gantry); verified in `tests/test_kitbash_k3b.gd`.
- Sketchfab vetted real-models pass 2 — aircraft (2026-12-21, 3 CC BY 4.0 + 1 CC0 1.0, full URLs
  and exact `"Changes:"` in `assets/CREDITS.txt` Section 22): `ah1z` USMC Bell AH-1Z Viper with
  spinning `Main_Rotor`/`Tail_Rotor` + `HeliAnimator` rotor discs (DevPoly3D, CC BY 4.0, decimated
  124.8k → 31.1k LOD0), `mi28nm` Russian Mil Mi-28N Havoc with leveled `Main_Rotor`/X-tail
  `Tail_Rotor` + `HeliAnimator` rotor discs (Rukh3D, CC BY 4.0), `j20` PLAAF Chengdu J-20 Mighty
  Dragon with low-vis stealth camo and retractable gear (mgg8, CC0 1.0), and `su22` Sukhoi
  Su-17/Su-22 Fitter for IRGC `su22_ir` with two-tone olive/tan camo and retractable gear
  (manilov.ap, CC BY 4.0); verified in `tests/test_realmodels2_aircraft.gd` and
  `tests/test_model_roles.gd`.
- Sketchfab vetted real-models pass 3 — wheeled combat vehicles & aircraft (2026-12-21, 7 CC BY 4.0,
  full URLs and exact `"Changes:"` in `assets/CREDITS.txt` Section 20): `stryker_dragoon` US M1126
  Stryker with custom CC0 Kongsberg MCT-30 30 mm unmanned Dragoon turret (ScurvyWoof, CC BY 4.0),
  `rosomak` Polish KTO Rosomak 8×8 Hitfist-30P IFV (Stachwel, CC BY 4.0), `btr4` Ukrainian BTR-4
  Bucephalus 8×8 with BM-7 Parus turret (Taher.Maknine, CC BY 4.0, decimated 102.2k → 31.3k LOD0),
  `akinci_ucav` Turkish Bayraktar Akinci twin-turboprop heavy UCAV (Kellot, CC BY 4.0, decimated
  101.7k → 21.3k LOD0), `rafale` French Dassault Rafale delta-canard strike fighter (quick_loop /
  so_O, CC BY 4.0, leveled from 23.5° banked pose, decimated 64.5k → 31.5k LOD0), `tiger_had`
  French Eurocopter EC665 Tiger HAD attack helicopter with 41 hidden cockpit interior meshes cut
  (88.8k → 30.6k LOD0) and spinning `Main_Rotor`/`Tail_Rotor` + `HeliAnimator` rotor discs (helijah,
  CC BY 4.0); verified in `tests/test_realmodels3_b.gd` and
  `tests/test_model_roles.gd`.
- Sketchfab vetted real-models pass 4 — aircraft & drones (2026-12-21, 5 CC BY 4.0, full URLs and
  exact `"Changes:"` in `assets/CREDITS.txt` Section 20): `typhoon` RAF Eurofighter Typhoon FGR4
  delta-canard fighter mapped to `typhoon_uk` (andertan, CC BY 4.0, decimated 54.1k → 31.0k LOD0,
  re-shaded in RAF Camouflage Grey with Luftwaffe crosses removed), `mohajer6` Iranian Qods
  Mohajer-6 twin-boom UCAV with spinning 3-blade `PusherProp` (flightclubua, CC BY 4.0, decimated
  36.0k → 19.8k LOD0), `lancet3` Russian ZALA Lancet-3 double-X-wing loitering munition with
  spinning `PusherProp` (RotodrelloCompamy, CC BY 4.0, 11.1k LOD0), `fpv_swarm` Ukrainian combat
  FPV quadcopter with underslung PG-7V warhead and 4 spinning `LiftProp_*` rotors
  (Amaranthus_retroflexus, CC BY 4.0, decimated 39.7k → 14.5k LOD0), and `arash2` Iranian heavy
  cropped-delta strike drone with spinning wooden `PusherProp` (faintastic, CC BY 4.0, decimated
  41.8k → 7.6k LOD0; Russian `geran` and Iranian `shahed136` keep their existing dedicated
  `loitering_munition` model); verified in `tests/test_realmodels4_b.gd` and
  `tests/test_model_roles.gd`.
- **Provenance rule (decided 2026-12-20):** a CC BY label on Sketchfab is not enough. Before using a
  model, read its description, its uploader's other uploads, and the internal material, node and
  texture names. Game-engine names (`ussr_*`, `vehicle_generic_smallspecmap`, `SK_*_LOD0`,
  `t_wep_*`, `*_co` Arma textures) or "from <game>" in a description mean it was extracted from a
  commercial game: reject it. Rejected so far: everything by Jeyhun1985, KojfDiscord, 42manako and
  MirzaArrafiERV_45, plus the BMP-3 (scout.), TOS-1A (L_elo), B-2 (Immersive3A), Javelin (STALKER72)
  and BM-21 Grad (lm9241221) uploads, the F-5M Tiger II (ioai25312: War Thunder-style part names
  `vehicle#aileron_*`, `vehicle#blister*`), and the HAL Tejas (dimal965: made to order for a
  commercial mobile game, so the artist's CC BY grant is unclear).
- Asset quality notes & next priorities: US/Russia infantry and the 5 priority vehicles (Abrams,
  T-90M, IFV, Pantsir-S1, M-SHORAD 8x8) are upgraded with LOD0 ≤ 40k, 35–55% LOD1, 2K hero PBR,
  and separate turrets/guns/radars/wheels. Next highest-impact asset grabs: bespoke Geran-2 /
  B-2 / Ka-52 / tracked TOS-1A / 8x8 Iskander TEL.
- Procedural (made in code, since no free model exists): oil pumpjack, guard turret,
  B-2 flying-wing bomber, effects.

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

## Trailer

The 90.0-second cinematic launch trailer (Phase F2 v4 cut) is captured 100% in-engine at `1920×1080 @ 60 fps` on the **verified default `High` graphics preset** (`render_scale = 1.0`, `4× MSAA`, `TAA = OFF`, `4096` shadows, shared `WorldLook` renderer with zero trailer-only lighting/grade/asset overrides or scripted bonus explosions) via `tools/record_trailer.gd` and its modular shot helpers (`tools/trailer_shots_{acts,extra,combat,climax}.gd`, `tools/trailer_cards.gd`). Video files are rendered into the gitignored scratchpad and never committed to the repository.

### Direction, Visual Treatment & Dual-Scale Choreography

- **Five-part accelerating structure (90.0 s, zero mid-trailer intertitle dead air):**
  1. `0–12 s` **Cold Open / Tank Duel** — no UI, low front-quarter tracking near the top of the tracks showing traverse, real 120mm recoil, tracer flight, and causal T-90M destruction.
  2. `12–28 s` **Base, Oil & Strategic Command** — oblique facility pullback (`10.5 m → 38 m`), oil-terminal pipe-to-convoy reveal on paved asphalt, and `s04_command_ui` establishing the Crossroads bridge chokepoint with one real assault command and a `0.23 s` sequence-time overlay fade.
  3. `28–55 s` **Bridge Consequence & Combined Arms** — exact-tick deterministic continuation (`s05_bridge_assault`) preserving left-to-right bridge crossing and entrance landmark into real kills, followed by mid-tactical armor, real HIMARS/Paladin volleys, landmark-anchored F-35A run, Patriot SAM intercept, and clean C-RAM/drone combat.
  4. `55–75 s` **Cinematic Close-Ups & Dual-Scale Dive** — zero HUD, real UH-60 hot-drop (low hover, natural rotor wash, staggered cabin exit & first sprint steps), woodland infantry + Bradley + Javelin, close Abrams duel, and an unbroken `62 m → 40 m → 6.0 m` strategic-to-close dive with `0.23 s` sequence-time overlay fade.
  5. `75–90 s` **Climax & Clean Logo Hit** — real B-2 Spirit carpet bombing and Iskander-M launch + exact-frame touchdown into scorched broken-wall concrete ruins, cutting cleanly on the `83.52 s` logo impact hit into the unchanged `AEGIS PROTOCOL` end card.
- **Shared renderer & overlay policy:** All 18 3D shots render through the live game's default `High` preset and `WorldLook` Temperate look with zero post-process color/exposure grading (`eq=`/`colorbalance=`), zero pre-planted fake battle scars, zero hidden world props, and zero scripted bonus explosions. All tactical overlays (including `RockCoverView` and Krasukha EW domes) are governed exclusively through `OverlayPolicy` (`CINEMATIC_CAPTURE` / `COMMANDER_CAPTURE` + sequence-time `set_capture_fade`) with verified abort/scrub recovery back to live play.
- **Two continuous dual-scale `zoom_t` moves:**
  1. `s02_base_pullback` (`12.0–18.0 s`): unbroken `RtsCamera` pull-back `10.5 m → 38.0 m` from MCV unfolding into Construction Yard out to full operational base footprint.
  2. `s15_dual_scale_dive` (`65.5–75.0 s`): unbroken `RtsCamera` exponential dive `62.0 m → 40.0 m → 6.0 m` from a scarred combined-arms strategic battle with live tactical nameplates down to ground-level Abrams combat as overlays fade cleanly to zero over `0.23 s` before close composition.

### Shot List

| # | Shot ID | Time (s) | Dur (s) | Act | Biome · Map | Dist (m) | Pitch (°) | `zoom_t` | Camera Path & Action |
|---|---|---|---|---|---|---|---|---|---|
| 1 | `s01a_cold_establish` | `0.0–6.0` | `6.0` | I: Cold Open | Temperate · `crossroads` | `14.5 → 7.6` | `−25° → −16°` | `0.29 → 0.10` | Low gliding push-in + gentle orbit (`+31° → +9°`) past a burning charred T-90M wreck & crater as an Abrams, Bradley & Rifle Squad advance through conifer mist (no UI). |
| 2 | `s01b_cold_contact` | `6.0–12.0` | `6.0` | I: Cold Open | Temperate · `crossroads` | `7.8 → 6.8` | `−14° → −10°` | `0.11 → 0.08` | Tight over-the-shoulder push (`fov 33°`, `0.42×` slow-mo) keeping the full Abrams, bright 120mm AP shot, and exploding Russian T-90M wreck & bunker framed cleanly together (no UI). |
| 3 | `s02_base_pullback` | `12.0–18.0` | `6.0` | II: Strategic Intro | Temperate · `crossroads` | **`8.0 → 40.0`** | **`−24° → −55°`** | **`0.11 → 1.00`** | **Dual-Scale Move #1:** real `RtsCamera` exponential pull-back + yaw (`−18° → +4°`) from MCV deploying into Construction Yard & War Factory rolling out armor to full 40 m strategic base footprint. |
| 4 | `s03_oil_convoy` | `18.0–22.5` | `4.5` | II: Strategic Intro | Temperate · `oil_terminal` | `14.5 → 12.0` | `−19° → −16°` | `0.29 → 0.22` | Low moving tracking dolly (`fov 34°`) alongside three Fuel Tankers & Bradley/JLTV escort rolling past the blazing Refinery flare stack, drifting smoke & giant steel oil storage tanks (no straight-down framing). |
| 5 | `s04_command_ui` | `22.5–28.0` | `5.5` | II: Strategic Intro | Temperate · `crossroads` | `40.0 → 36.0` | `−55° → −53°` | `1.00 → 0.89` | Intentional strategic commander beat: smooth diagonal pan + yaw (`−4° → +6°`) with 6-tab Sidebar, active War Factory production queue, selected battlegroup & flashing attack-move orders. |
| 6 | `s05_bridge_assault` | `28.0–33.0` | `5.0` | III: Escalation | Temperate · `crossroads` | `40.0 → 28.0` | `−55° → −49°` | `1.00 → 0.67` | Strategic-to-mid push + orbit (`−10° → +12°`) over the modular concrete river bridge as US Abrams, Bradleys, infantry & Apache clash with Russian T-90Ms, BMP-3s & Pantsir past bridgehead scars. |
| 7 | `s06_armor_ridge_mid` | `33.0–37.0` | `4.0` | III: Escalation | Temperate · `crossroads` | `21.5 → 15.0` | `−33° → −27°` | `0.49 → 0.31` | Sweeping mid-tactical tracking dolly (`+32° → +7°`) alongside US combined-arms armor & infantry pushing across open mottled grass past smoking wrecks & craters (UI off). |
| 8 | `s07_himars_barrage` | `37.0–41.0` | `4.0` | III: Escalation | Temperate · `crossroads` | `6.6 → 8.2` | `−6° → +18°` | `0.07 → 0.12` | Close, low hero angle (`fov 34°`) on twin M142 HIMARS beside a concrete ruin filling frame with launch flash, billowing backblast exhaust & roaring climbing rockets before tilting up into the salvo. |
| 9 | `s08_arty_impact` | `41.0–44.5` | `3.5` | III: Escalation | Temperate · `crossroads` | `15.6 → 11.4` | `−22° → −16°` | `0.32 → 0.21` | Matches rocket flight direction into a low tracking push (`0.58×` slow-mo) as artillery rockets slam into a Russian T-90M/BMP-3 column, raising deep dark smoke plumes, debris & charred wrecks. |
| 10 | `s09_f35_run` | `44.5–48.0` | `3.5` | III: Escalation | Temperate · `oil_terminal` | `17.5 → 12.6` | `−10° → −16°` | `0.38 → 0.24` | Low, tight industrial strike (`fov 34°`, `0.50×` slow-mo) framed past a burning foreground T-90M wreck as twin F-35A stealth jets sweep past Pantsir AA fire to obliterate a Russian depot beside giant oil tanks. |
| 11 | `s10_sam_intercept` | `48.0–51.5` | `3.5` | III: Escalation | Temperate · `crossroads` | `11.8 → 9.2` | `+6° → +22°` | `0.22 → 0.14` | Tight telephoto (`fov 26°`, `0.45×` slow-mo) framing the Patriot SAM launcher large in lower-left as blazing diagonal SAM streaks climb into incoming Russian Su-34 Fullbacks and erupt in a huge mid-air fireball & debris. |
| 12 | `s11_drone_ew` | `51.5–55.0` | `3.5` | III: Escalation | Temperate · `crossroads` | `16.0 → 11.5` | `−20° → −14°` | `0.33 → 0.21` | Continuous orbit (`−32° → +22°`) over a scarred meadow as MQ-9 Reaper & Geran-2 drone swarm dive through C-RAM flak tracers above a deployed Krasukha EW cyan jamming dome. |
| 13 | `s12_blackhawk_hotdrop` | `55.0–59.0` | `4.0` | IV: Close-Ups | Temperate · `crossroads` | `6.8 → 5.0` | `−15° → −11°` | `0.08 → 0.03` | Intimate tracking orbit (`+13° → −19°`, `0.55×` slow-mo) around a UH-60 Black Hawk flaring nose-up into low hover, swirling rotor wash, pinpoint HDR flares & curling smoke ribbons as infantry dismount beside Abrams & Bradley. |
| 14 | `s13_infantry_close` | `59.0–62.5` | `3.5` | IV: Close-Ups | Temperate · `crossroads` | `4.6 → 5.6` | `−12° → −11°` | `0.02 → 0.04` | Eye-level tracking dolly (`+26° → +8°`) beside green-dominant Temperate woodland US Rifle Squad & Javelin Team (21k-tri SSS heads + M4/Javelin, varied per-soldier strides & loose formation) advancing past a burning T-90M wreck alongside an M2 Bradley. |
| 15 | `s14_tank_crest` | `62.5–65.5` | `3.0` | IV: Close-Ups | Temperate · `crossroads` | `5.0 → 6.2` | `−12° → −9°` | `0.03 → 0.06` | Hero close dolly-orbit (`+26° → −18°`, `0.48×` slow-mo) on an M1A2 Abrams (TUSK skirts, stowage, 120mm gun) firing at point-blank range and destroying a Russian T-90M in billowing dust & debris. |
| 16 | `s15_dual_scale_dive` | `65.5–75.0` | `9.5` | IV: Close-Ups | Temperate · `crossroads` | **`62.0 → 40.0 → 5.0`** | **`−60° → −55° → −16°`** | **`1.00 → 0.03`** | **Dual-Scale Move #2:** unbroken `RtsCamera` exponential dive + yaw (`+8° → −28°`) from a 20-unit scarred strategic fight down to `5.0 m` ground-level close-up between blazing Abrams tanks (`0.45×` slow-mo T-90M kill). |
| 17 | `s16_climax_b2` | `75.0–79.0` | `4.0` | V: Climax & Logo | Temperate · `crossroads` | `15.8 → 18.6` | `+10° → −16°` | `0.33 → 0.41` | Low upward reveal (`0.36×`) of the stealth B-2 Spirit gliding across overcast clouds above a scarred Temperate Russian base framed past a burning foreground T-90M wreck, tilting down across rolling carpet-bomb fireballs & dark smoke columns. |
| 18 | `s17_climax_iskander_launch` | `79.0–81.2` | `2.2` | V: Climax & Logo | Temperate · `oil_terminal` | `14.4 → 19.2` | `−4° → +9°` | `0.29 → 0.42` | Rapid low-angle tilt-up crane (`0.42×`) framed between giant steel oil storage tanks as the Russian Iskander-M ballistic missile blasts skyward in an HDR exhaust plume. |
| 19 | `s18_climax_impact` | `81.2–83.5` | `2.3` | V: Climax & Logo | Temperate · `crossroads` | `13.8 → 18.4` | `+8° → −6°` | `0.27 → 0.40` | Ultra-low climax pull-back (`0.42×`, zero warning reticle) past burning foreground T-90M & Abrams wrecks as the Iskander plunges into a fortified base and erupts in a massive multi-tiered fireball, towering dark smoke column & flying debris, slamming cleanly to black at `83.5 s`. |
| 20 | `s19_title_card` | `83.5–90.0` | `6.5` | V: Climax & Logo | 2D Tactical Slate | — | — | — | Clean, loud logo impact hit at `83.52 s` locking in **AEGIS PROTOCOL** · **COMMAND THE MODERN WAR** · `github.com/Langspan/aegis-protocol` over dark ops-room slate, fading cleanly to black at `90.0 s`. |

### Music Cue Structure

All music is assembled strictly from the three already-credited **Alexandr Zhelanov** tracks in `assets/sounds/` (normalized & mixed to `−14 LUFS`, `−1.0 dBTP` true peak, 48 kHz stereo AAC):

1. **`0.0–12.0 s` (Sparse / Tense Cold Open):** `"Iron wasteland"` (`assets/sounds/music_menu.ogg`, CC BY 4.0, segment `40.0–53.6 s`), warm low-pass (`4.2 kHz`) at `0.48` gain with `1.0 s` fade-in so overcast wind and the `9.0 s` Abrams cannon kill dominate.
2. **`12.0–28.0 s` (Tactical Build-Up):** `1.8 s` crossfade at `12.0 s` into `"Enemy spotted"` (`assets/sounds/music_calm.ogg`, CC BY 3.0, segment `12.0–29.2 s`), ramping smoothly from `0.60 → 0.78` gain as base production and strategic command come online.
3. **`28.0–83.45 s` (Driving Escalation → Climax Peak at `70–83.45 s`):** `1.2 s` crossfade at `28.0 s` into `"Act of War"` (`assets/sounds/music_combat.ogg`, CC BY 3.0, native 80 BPM, segment `28.0–83.45 s`). Progressive gain envelope drives Act III at `0.76`, swells through Act IV close-ups (`55–70 s`, `0.76 → 0.92`), and peaks (`0.92 → 1.10`) across the `70–83.45 s` dual-scale payoff + B-2/Iskander climax before cutting sharply (`0.15 s` tail) at `83.45 s` to leave clean space for the logo hit.

### Sound Design

- **Distance-layered EQ & dynamics (100% existing credited `assets/sounds/` files, zero TTS/voices):**
  - *Strategic shots (`28–40 m`)*: `3.0 kHz` low-pass + `70 Hz` high-pass, restrained gain (`0.30–0.55`), layered with `ambience_distant_artillery.ogg` and `ambience_distant_small_arms.ogg` for battlefield scale.
  - *Mid-tactical shots (`11–24 m`)*: `6.8 kHz` low-pass, medium punch (`0.55–0.90`) for HIMARS missile volleys, F-35/Su-34 `jet_roar.ogg`, Patriot SAM launches, and artillery impacts.
  - *Close spectator shots (`4.4–6.8 m`)*: full-bandwidth crisp transient detail (`0.72–1.00`) for UH-60 `rotor_loop.wav`, infantry `shot_rifle.ogg`/`shot_mg.ogg`, point-blank 120mm `shot_cannon.ogg`, and close vehicle kills (`bomb_explosion.wav` + `explosion.ogg`).
- **Sparse procedural radio tones:** used on only 3 strategic/transition moments (`radio_construction_complete.ogg` at `13.45 s`, `radio_us_move.ogg` at `24.25 s`, `radio_superweapon_alert.ogg` at `74.60 s`) — never over the cold open, close-ups, or logo.
- **Clean logo hit (`83.52 s`):** tight layered sub-thump (`explosion.ogg`, +4 dB @ 90 Hz, `0.95 s` decay) + mechanical lock (`building_place.ogg`, `0.75 s`) landing directly on the `AEGIS PROTOCOL` reveal, followed by quiet `ambience_temperate_wind.ogg` decay.

### Assets Used & Licensing

Every 3D model, PBR texture, HDRI sky, music track, and sound effect in frame is free CC0 or CC BY and logged in `assets/CREDITS.txt` with full license texts under `assets/licenses/`:
- **Music:** Alexandr Zhelanov (`Iron wasteland` CC BY 4.0, `Enemy spotted` CC BY 3.0, `Act of War` CC BY 3.0).
- **SFX & Ambience:** Kenney (CC0), OpenGameArt CC0/CC BY contributors (`AntumDeluge`/InspectorJ, `Flixberry Entertainment`, `NenadSimic`, `KuraiWolf`, `Vincent Sevedge`, `aquinn`, `xhunterko`) + original CC0 procedural radio tones.
- **3D Models, Skies & Textures:** `vinish.dev` (CC BY 4.0), vetted Sketchfab CC BY 4.0 kits (`britdawgmasterfunk`, `mansoorsajidp`, `Denys.Cherkasov`, `dofash_76`, `xFORTUNAx`, `SanderWolf_`, `helijah`, `Tyler V Howell`, `Chenzoss`, weapon authors), Grab3D + MakeHuman/MPFB2 `hm08` infantry (CC0), Poly Haven skies (`farmland_overcast_2k.hdr`, `goegap_2k.hdr`) & terrain PBR (CC0), ambientCG PBR materials (CC0), original Blender buildings/conifers/modular bridges/airbase & oil-terminal landmarks (CC0).
- **End-card fonts (rendered externally in `trailer_cards.gd`, not committed):** Chakra Petch Bold, Barlow Condensed SemiBold, Share Tech Mono (SIL OFL 1.1).

### Known Visual Gaps (Free-Asset Limits)

- **B-2 Spirit (`StrikeModels.b2_bomber`):** no clean CC0/CC BY B-2 model exists, so it uses a procedural stealth flying-wing mesh; convincing as a moody overcast silhouette at mid distance, not suitable for extreme close-ups.
- **Krasukha EW (`ew_truck`):** uses an upgraded armored comms truck with a procedural EW dish rather than a bespoke KamAZ-6350/Krasukha-4 shelter mesh.
- **Strike jets (`f35`, `su34`):** `vinish.dev` faceted/carrier jet meshes lack animated control surfaces, landing gear, and volumetric afterburner cones.
- **Civilian scatter props (`civilian_car`):** flat untextured low-poly pickup meshes read as placeholders below 10 m and were hidden in `record_trailer.gd` during trailer capture.
- **Airbase shelters & flat runway (`airbase`):** hardened Quonset shelters and high-contrast runway asphalt read as simplified at mid/close range; Pass 3 moved the F-35, SAM, B-2, and Iskander impact beats onto grounded Temperate `crossroads` and `oil_terminal` terrain.
- **Infantry & audio limits:** rigged soldiers have walk/run/aim/shoot/death animations (with per-soldier phase, speed, heading, and formation variation plus Temperate/Desert biome uniforms) but no crouch/prone/cover stances or spoken unit voice lines (only non-voice procedural radio tones are used).

## Words we've learned

- **RTS**: real-time strategy; everyone plays at the same time, no turns.
- **Tick**: one step of the game simulation; ours runs 15 ticks every second.
- **Deterministic**: same start + same orders = exactly the same game, every time.
- **Lockstep**: multiplayer where every computer runs the same simulation and only shares orders.
- **Pathfinding (A\*)**: how a unit finds its way around rocks and buildings.
