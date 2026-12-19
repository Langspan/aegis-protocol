# Prototype: how should F-35 strikes work?

**Question:** which way of using jets is the most fun in a base-building RTS,
while the enemy's air defense makes every strike a risk?

**Core verb:** pick a target, send jets, watch them run the gauntlet of SAMs.

Shared sandbox: a Russian base (refinery, barracks, tanks) defended by an
S-400-style SAM site with a search radar. The SAM spots ordinary jets at 40 m but
stealth F-35s only at 14 m (rings on the ground). Each launch makes the jet
pop flares (50% chance to spoof the missile). Kill the SAM first and the rest is easy.

| | Variant | How you use jets | Inspired by |
|---|---|---|---|
| A | **Airfield sorties** | You own 2 F-35s parked at your airfield. Click one, right-click a target: it takes off, bombs, flies home, rearms (8 s). Lose a jet and it's gone. | Red Alert airfields and MiGs, Generals' Raptors (OpenRA: aircraft rearm at their host airfield) |
| B | **Support power** | An "Air Strike" button with a 25 s cooldown. Click an area: 2 jets come in from the map edge, bomb, and leave. Nothing to manage. | Generals general's powers, C&C3 support powers |
| C | **Loitering CAS** | Call in one jet that circles for 40 s. While it's on station, right-click targets and it dives on each (4 bombs). | Modern close air support with a JTAC; World in Conflict call-ins |

**Keep signals:** you want to do it again; you plan around the SAM (kill it
first, or go stealth); a lost jet stings but isn't frustrating.
**Kill signals:** it feels like clicking a button and waiting; jets are too
fast to see what happened; the SAM makes it pointless or irrelevant.

Play: `godot --path . res://prototypes/airstrike/airstrike_a.tscn` (or `_b`, `_c`).
Keys: left-click selects (A), right-click targets, `S` toggles the stealth
F-35 vs a non-stealth jet, `R` resets, `Tab` shows the SAM rings.

**Decision (2026-12-19): A, airfield sorties.** Built into the game as the Airfield + F-35A / Su-34. B (support power) may return later as the US support power.

Watch without playing: `godot --path . -s res://prototypes/airstrike/autoplay_shots.gd -- <a|b|c> <out_dir> [stealth 1|0]`
