# Prototype: what should the desert battlefield look like?

**Question:** which lighting and atmosphere makes Aegis Protocol look most
impressive and stays readable from the RTS camera?

Same scene in each variant: rolling desert hills with a flat valley, an oil
field with pumpjacks, a base, a column of tanks, jets overhead and ongoing explosions.

| | Variant | Mood |
|---|---|---|
| A | **Midday** | Hard sun, short shadows, bleached sand, clear sky. Most readable. |
| B | **Golden hour** | Low warm sun, long shadows, glowing sky. Most cinematic. |
| C | **Dust haze** | Overcast, thick volumetric dust and fog, muted colors. Most "war footage". |

**Keep signals:** you want screenshots of it; units still pop out from the ground.
**Kill signals:** it looks like a mobile game; you lose track of units.

Play: `godot --path . res://prototypes/look/look_a.tscn` (or `_b`, `_c`), with the RTS camera.
Screenshots: `godot --path . -s res://prototypes/look/shots.gd -- <out_dir> [width] [height]`

**Decision (2026-12-19): A, midday.** Most readable from the RTS camera; built into the game as `WorldLook`. B (golden hour) is a candidate for menus and trailers.
