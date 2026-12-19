# Comp: Systemic War (Play of Battle, Poland; PC, 2026)

Looked at 2026-12-19: Steam page (app 3270430), press coverage, and the trailer stills.
It is a modern-war grand strategy game with real-time tactical battles: 2008–2025,
USA, China, Russia, Ukraine, Poland, Turkey and more, "150+ unique units", "25+ hand-crafted
maps" of real places (Hostomel, Warsaw, Aleppo, Taiwan, Guam), and an economy/diplomacy
layer on a real road and rail map. Single-player, DirectX 11, GTX 1060 minimum.

We are not copying its grand-strategy layer: Aegis stays a C&C-paced base-building RTS. We
want its **level of detail**. Never copy its names, art, maps or units.

## What "their level of detail" means, and where we are

| Area | Systemic War (seen in stills / claimed) | Aegis today | Plan (index rows) |
|---|---|---|---|
| Vehicle models | PBR camo, weathering, rivets and stowage; turret and gun move | Decent models, but one mesh each, no moving turret | `Detail: vehicle models` |
| Infantry | 6–10 soldiers per squad, each animated: run, kneel, aim, fire with muzzle flash | 3 figures, mostly static | `Detail: infantry squads` |
| Weapons | Each vehicle has several weapons (autocannon + MG), each with damage, DPS, penetration, range in meters, suppression, aim time and burst | One weapon per unit; warhead × armor table | `Weapon systems` |
| Armor | Armor value vs weapon penetration | Armor classes | `Weapon systems` |
| Suppression | Infantry get pinned under fire | none | `Suppression` |
| Visibility | Per-unit visibility range (e.g. 560 m) | full map vision | `Fog of war / shroud` |
| Maps | Real places: airports, hangars, parking lots with cars, lamp posts, grass and crops | Seeded desert with rocks and pumpjacks | `Detail: map props and ground cover`, `Real-place maps` |
| Effects | Burning wrecks, dense smoke, tracers, muzzle blast with sparks | Particle pass 1 done | Done; pass 2 running |
| Unit info | Stats panel: cost, armor, visibility, speed, each weapon's numbers | Name, HP | `Unit stats panel` |
| Formations | Division → brigade → battalion → company, real unit names | Control groups | Later, optional |
| Tech | Weapon research tree with real variants | Building tech tree | Kept C&C-style |

## Biggest gap first

1. Moving turrets and animated infantry squads: these make every screenshot look alive.
2. Map dressing and ground cover: cars, hangars, fences, lamp posts, grass clumps.
3. Weapon systems with several weapons and penetration, then suppression and fog of war.
