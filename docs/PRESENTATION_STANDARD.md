# Aegis Protocol presentation standard

Decided 2026-12-19 by the project owner. It applies to every unit, building, effect and UI element,
not to any single feature. The Game Bible records how each rule is met (numbers, thresholds, assets)
and is the source of truth; this file is the standard those numbers are judged against.

## What the player must always be able to read

Aegis Protocol is a modern military RTS in the spirit of classic Command & Conquer (base building,
oil economy, power, production buildings, unit counters) with higher unit and vehicle fidelity. It is
not pure real-time tactics and not a simulation. The player plays mostly at a medium-to-far camera,
making decisions, and zooms closer for detail or spectacle. At all times they must perceive:

- ownership: which units and buildings belong to whom;
- unit type and role at a glance (tank, infantry, helicopter, building);
- health and status of selected units;
- movement and combat orders (paths, attack targets, formation);
- economy and production state (resources, what is being built, queue progress);
- battlefield events (incoming fire, explosions, deaths, reinforcements).

If the strategic view is unreadable the game is unplayable; if the close view has no fidelity the game
has no presence. Both must work.

## Two scales, one continuous blend

- **Strategic view** (~40 m, 45-60 degrees pitch): clean, readable, high-contrast commander view.
  Silhouettes, team color, ownership outlines, selection and major VFX stay instantly legible.
  Decision UI (nameplates, selection rings, order lines, resource and production state) punches
  through smoke, dust and effects.
- **Close spectator view** (~4 m, 15-30 degrees pitch): high-fidelity, cinematic. Individual
  soldiers, vehicle detail, rotor wash, muzzle flashes and material quality are convincing. Large
  strategic UI fades or collapses so models and effects dominate.
- The blend is driven by camera distance through a normalized `zoom_t` (0 = close, 1 = strategic).
  It applies to tank engagements, infantry combat, base construction, harvesting and ambient
  battlefield state as much as to helicopter hot drops.

## Free assets only

Vinish.Dev (vehicles, bases, soldiers), Grab3D (high-detail soldier), Poly Haven and ambientCG (PBR
textures), plus Godot built-in shaders, GPUParticles3D and procedural UI. No paid packs or paid
generation services. Every asset is listed in `assets/CREDITS.txt` and the Game Bible. Where a free
asset falls short, the gap is written down and the work stays within free options.

## Rules

1. **Dual-scale camera.** Smooth, damped, continuous zoom from ~4 m to ~40 m (and beyond for
   overview), exposes `zoom_t`, can track a moving unit or hold a fixed elevated view, never clips
   into terrain.
2. **Unit and building readability.** Every unit and building has a silhouette recognizable at
   strategic distance. Team color and ownership outlines are visible and consistent at both scales;
   team color is an accent, never a full material replacement. Selection feedback is clear (ring,
   outline or both). Health and status are available without the close camera. Infantry read as
   clusters at distance and show gear and animation up close. Vehicles show proper scale, distinct
   roles (tank, IFV, truck, helicopter) and readable turrets and weapons.
3. **Lighting, materials, atmosphere.** Naturalistic, desaturated modern military palette;
   high-roughness PBR from Poly Haven and ambientCG; a directional light with soft shadows that
   ground everything; subtle haze that softens distance without hurting readability; tonemapping and
   bloom tuned so muzzle flashes, tracers and explosion cores stand out against the muted world.
4. **VFX and combat feedback, distance-aware.** Tracers, muzzle flashes, impact dust and explosion
   cores are visible and high-contrast at strategic distance. Micro effects (sparks, faint weapon
   smoke) are reduced or culled at distance and enabled up close. Smoke, dust and trails may
   partially hide models but never ownership outlines or critical UI. Rotor wash, tank tracks,
   artillery impacts and building destruction all get signature-level attention.
5. **Tactical UI and the blend.** At strategic distance: team-colored floating nameplates rendered
   above particles, selection rings, order lines, attack indicators, compact status. Close up: large
   nameplates, rings and lines fade or collapse to minimal indicators. The side panel is
   high-contrast dark industrial with a clear hierarchy (resources, production tabs, queue with
   progress, selected unit details), never default Godot controls. All UI stays readable against the
   brightest and darkest parts of the battlefield.
6. **Animation and motion.** Motion shows intent (moving, attacking, dying, deploying). Infantry
   leave vehicles and helicopters in organic clusters and orient toward threats or cover. Vehicles
   bank, accelerate and brake with weight. Death and destruction are visible and persist long enough
   to mark the battlefield.
7. **Persistent battlefield marks.** Explosions, wrecks, craters and smoke leave lasting marks so the
   map records the fight, without hurting strategic readability.

## Documentation

Every decision made under this standard goes into the Game Bible: camera ranges and `zoom_t`
behaviour; asset sources and licences; silhouette and team color rules; VFX distance scaling and the
critical-versus-optional effect list; UI hierarchy, fade thresholds, StyleBox theme and nameplate
contents; lighting and material targets; animation standards and presentation-only hooks; the mark
system and lifetimes; and every open gap or free-asset limitation. A rule important enough to
implement is important enough to record there, not only in code comments or chat.

## Verification

Each presentation pass ends with before-and-after screenshots of the same scene at ~4 m and ~40 m,
covering at least one vehicle insertion or heavy combat moment and one ordinary base or resource area,
plus the list of every free asset used.

## Out of scope for presentation passes

Redesigning the core economy, pathfinding, AI or networking; paid assets; replacing working systems
with frameworks from other projects. (Gameplay work the owner asked for separately, such as the core
loop and transports, continues on its own track.)
