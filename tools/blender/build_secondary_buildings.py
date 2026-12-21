#!/usr/bin/env python3
"""Headless Blender 5.3 pipeline for Aegis Protocol secondary buildings & defenses (LOD0 + LOD1).

Builds 6 realistic modern military structures & defenses matching the Blender pumpjack bar:
6.  bunker       (2x2) - Fortified reinforced-concrete ATGM pillbox with HESCO/sandbag skirt,
                         recessed firing slits, armored rear blast door, roof ATGM pod
                         (Turret/Gun/Muzzle for TurretAnimator), comms mast & floodlights.
7.  sam_site     (2x2) - Integrated fortified Patriot/S-400 SAM battery: concrete blast walls,
                         rotating 4-cell inclined SAM canister launcher (Turret/Gun/Muzzle),
                         engagement radar shelter with spinning RadarDish, generator & cables.
8.  radar        (2x2) - Modern military air-surveillance radar & C2 station: concrete/corrugated
                         ops bunker, HVAC Fan_0, fenced yard, braced lattice pedestal with caged
                         ladder & service deck, spinning parabolic RadarDish & aviation beacon.
9.  airfield     (4x4) - Forward military airbase: asphalt/concrete apron with taxiway lines &
                         blast deflectors, hardened ribbed aircraft shelter with animated
                         Door_L/Door_R, side ATC control tower with lit cab & spinning RadarDish,
                         JP-8 fuel skid & taxiway lights.
10. helipad      (2x2) - Military FARP helipad: raised concrete/asphalt deck with recessed H &
                         touchdown ring, corner approach beacons, ops shack, JP-8 fuel skid,
                         fire cart & windsock.
11. tech_center  (3x3) - Fortified C4ISR & Research Center: two-tier brutalist concrete/composite
                         bunker, horizontal louvered lit observation bands, geodesic radome,
                         spinning RadarDish, 3-fan server chiller bank (Fan_0..2), blast doors.

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/build_secondary_buildings.py
"""

import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import building_lib as bl


def build_bunker(mats, root):
    """2x2 Reinforced Concrete Anti-Tank Pillbox & ATGM Emplacement."""
    b = bl.MeshBuilder("MainBody", mats)

    # Heavy concrete apron pad + drainage curb.
    b.add_box((0.0, 0.0, 0.14), (8.2, 8.0, 0.28), "Concrete_Slab", bevel=0.05)
    # Protective HESCO & sandbag revetment perimeter flanking the casemate.
    for sx in (-3.35, 3.35):
        b.add_hesco((sx, -2.65, 0.88), (1.15, 1.15, 1.24))
        b.add_hesco((sx, 0.0, 0.88), (1.15, 1.15, 1.24))
        b.add_hesco((sx, 2.55, 0.88), (1.15, 1.15, 1.24))
    b.add_sandbag_wall((-2.6, -3.55, 0.28), (2.6, -3.55, 0.28), tiers=3)
    b.add_sandbag_wall((-2.5, 3.55, 0.28), (-1.1, 3.55, 0.28), tiers=3)
    b.add_sandbag_wall((1.1, 3.55, 0.28), (2.5, 3.55, 0.28), tiers=3)

    # Octagonal/chamfered brutalist reinforced-concrete main casemate body.
    b.add_box((0.0, 0.0, 1.48), (5.2, 4.8, 2.40), "Concrete_Blast", bevel=0.22)
    b.add_box((0.0, 0.0, 1.48), (4.6, 5.4, 2.40), "Concrete_Blast", bevel=0.22)
    # Thick sloped blast roof slab + thin hollow team trim fascia around upper parapet!
    b.add_box((0.0, 0.0, 2.84), (5.65, 5.55, 0.36), "Concrete_Dark", bevel=0.10)
    b.add_trim_perimeter(0.0, 0.0, 2.98, 5.72, 5.62, thick=0.14, height=0.13, mat_name="Team_Trim")
    # Prominent overhanging armored firing embrasure hood + recessed slits (distinct AT pillbox at 40 m).
    b.add_box((0.0, -2.72, 1.72), (3.6, 0.26, 0.68), "Steel_Dark", bevel=0.03)
    b.add_box((0.0, -2.80, 1.72), (3.15, 0.12, 0.36), "Bore_Dark")
    b.add_box((0.0, -2.96, 2.22), (4.25, 0.72, 0.24), "Concrete_Blast", bevel=0.05)
    for sx in (-2.62, 2.62):
        b.add_box((sx, 0.0, 1.72), (0.22, 2.55, 0.56), "Steel_Dark", bevel=0.03)
        b.add_box((sx * 1.02, 0.0, 1.72), (0.12, 2.15, 0.30), "Bore_Dark")
    # Armored rear blast entrance door (+Y) + caged roof ladder.
    b.add_blast_door((0.0, 2.70, 1.25), 1.45, 1.92, (0.0, 1.0, 0.0), "Metal_Drab")
    b.add_ladder((1.65, 2.75, 0.28), (1.65, 2.75, 3.05), (0.0, 1.0, 0.0), cage=False)
    # Rooftop ventilation cowls, periscope optics, ammo boxes, whip antenna & work floodlights.
    for vx in (-1.85, 1.85):
        b.add_cylinder((vx, 1.45, 3.35), 0.24, 0.24, 0.52, "Steel_Dark", segments=12)
        b.add_cylinder((vx, 1.45, 3.62), 0.38, 0.12, 0.18, "Metal_Grey", segments=12)
    b.add_rod((-2.05, -1.75, 3.02), (-2.05, -1.75, 5.15), 0.03, "Steel_Dark", segments=8)
    b.add_cylinder((-2.05, -1.75, 5.22), 0.09, 0.09, 0.16, "Light_Beacon", segments=10)
    for fx in (-1.65, 1.65):
        b.add_box((fx, -2.86, 2.66), (0.48, 0.22, 0.20), "Light_Work")
    b.add_signboard((2.25, -2.62, 1.25), 0.72, 0.48, (0.0, -1.0, 0.0), "Sign_Hazard", "Sign_Red")

    # Roof armored cupola ring + bold rotating ATGM Remote Weapon Station (Turret / Gun / Muzzle).
    b.add_cylinder((0.0, -0.25, 3.26), 1.48, 1.32, 0.48, "Metal_Olive", segments=16)
    b.finalize(root)

    # Turret (rotates around Blender Z -> glTF Y) + bold twin-tube ATGM Gun + Muzzle.
    turret_pivot = (0.0, -0.25, 3.52)
    tb = bl.MeshBuilder("Turret", mats, origin=turret_pivot)
    tb.add_box((0.0, -0.25, 3.88), (1.48, 1.56, 0.72), "Metal_Olive", bevel=0.05)
    tb.add_box((0.0, -1.04, 3.94), (0.68, 0.26, 0.38), "Window_Dark")
    tb.add_box((0.0, -0.25, 4.28), (0.76, 0.62, 0.10), "Team_Roof_Stripe")
    turret_obj = tb.finalize(root)

    gun_pivot = (0.0, -0.25, 4.10)
    gb = bl.MeshBuilder("Gun", mats, origin=gun_pivot)
    for gx in (-0.98, 0.98):
        gb.add_box((gx, -0.35, 4.16), (0.46, 2.25, 0.46), "Metal_Drab", bevel=0.03)
        gb.add_cylinder((gx, -1.48, 4.16), 0.16, 0.16, 0.18, "Bore_Dark", segments=12, rot_euler=(math.pi * 0.5, 0, 0))
    gb.add_cylinder((0.0, -0.95, 4.38), 0.14, 0.16, 0.65, "Steel_Gun", segments=12, rot_euler=(math.pi * 0.5, 0, 0))
    gun_obj = gb.finalize(turret_obj)
    bl.make_empty("Muzzle", (0.0, -1.55, 0.08), gun_obj)


def build_sam_site(mats, root):
    """2x2 Integrated Patriot/S-400 SAM Battery Emplacement with Rotating Launcher & Radar."""
    b = bl.MeshBuilder("MainBody", mats)

    # Heavy concrete missile pad + blast containment curbs + corner bollards.
    b.add_box((0.0, 0.0, 0.16), (10.4, 10.2, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((-1.65, -0.35, 0.34), (5.8, 6.2, 0.06), "Asphalt_Pad", bevel=0.02)
    # Angled precast concrete blast walls protecting the rear/flanks of the missile bay.
    b.add_box((-1.65, 4.45, 1.35), (6.4, 0.58, 2.15), "Concrete_Blast", bevel=0.06)
    b.add_box((-4.75, 0.85, 1.15), (0.58, 7.6, 1.75), "Concrete_Blast", bevel=0.06)
    # Narrow segmented yellow hazard exclusion ring around missile launch turntable (no solid hidden disc).
    sam_ring_segs = 6 if bl.LOD_MODE else 20
    for k in range(sam_ring_segs):
        a0 = 2.0 * math.pi * k / sam_ring_segs
        a1 = 2.0 * math.pi * (k + 1) / sam_ring_segs
        p0 = (-1.65 + math.cos(a0) * 2.42, -0.45 + math.sin(a0) * 2.42, 0.42)
        p1 = (-1.65 + math.cos(a1) * 2.42, -0.45 + math.sin(a1) * 2.42, 0.42)
        b.add_strut(p0, p1, 0.14, 0.04, "Sign_Hazard")
    b.add_cylinder((-1.65, -0.45, 0.42), 2.28, 2.28, 0.05, "Concrete_Dark", segments=24)
    # Heavy circular concrete turntable plinth + hydraulic outrigger legs.
    b.add_cylinder((-1.65, -0.45, 0.65), 1.45, 1.32, 0.48, "Steel_Dark", segments=18)
    for ang_deg in (45, 135, 225, 315):
        a = math.radians(ang_deg)
        p0 = (-1.65 + math.cos(a) * 1.15, -0.45 + math.sin(a) * 1.15, 0.72)
        p1 = (-1.65 + math.cos(a) * 2.15, -0.45 + math.sin(a) * 2.15, 0.42)
        b.add_strut(p0, p1, 0.24, 0.22, "Metal_Olive")
        b.add_box((p1[0], p1[1], 0.40), (0.52, 0.52, 0.16), "Steel_Dark")

    # Engagement Radar & Fire-Control Shelter (east side, X = +3.15).
    b.add_box((3.15, 0.85, 1.52), (2.95, 5.8, 2.42), "Corrugated_Olive", bevel=0.06)
    b.add_box((3.15, 0.85, 2.85), (3.15, 6.0, 0.22), "Steel_Dark", bevel=0.04)
    b.add_trim_perimeter(3.15, 0.85, 2.94, 3.20, 6.05, thick=0.13, height=0.13, mat_name="Team_Trim")
    b.add_blast_door((3.15, -2.06, 1.28), 1.28, 1.88, (0.0, -1.0, 0.0), "Metal_Drab")
    b.add_recessed_window((1.66, 0.85, 1.88), 1.35, 0.62, (-1.0, 0.0, 0.0), lit=True)
    b.add_signboard((3.15, -2.08, 2.42), 1.15, 0.45, (0.0, -1.0, 0.0), "Sign_Hazard", "Sign_Red")
    # Armored cable conduit tray connecting radar shelter to SAM launcher.
    b.add_box((0.55, -0.45, 0.44), (2.4, 0.48, 0.18), "Steel_Dark", bevel=0.02)
    # Generator skid (southeast corner) + exhaust pipe.
    b.add_box((3.25, -3.55, 0.96), (2.15, 1.45, 1.28), "Metal_Drab", bevel=0.04)
    b.add_cylinder((4.05, -3.55, 2.02), 0.11, 0.11, 1.05, "Rust_Stack", segments=10)
    bl.make_empty("StackEmit_0", (4.05, -3.55, 2.58), root)
    # Radar pedestal tower on shelter roof + aviation beacon + work lights.
    b.add_lattice_tower((3.15, 1.95, 2.96), 1.35, 0.82, 2.35, levels=2, mat_name="Steel_Galv")
    b.add_cylinder((3.15, 3.65, 3.25), 0.14, 0.14, 0.24, "Light_Beacon", segments=10)
    b.add_cylinder((-4.55, -2.95, 0.85), 0.16, 0.16, 0.26, "Light_Active", segments=12)
    for fx in (-4.4, 1.8):
        b.add_box((fx, -4.35, 0.95), (0.48, 0.24, 0.22), "Light_Work")
    b.finalize(root)

    # Animated Phased-Array Engagement Radar Dish (spins when powered!).
    r_origin = (3.15, 1.95, 5.45)
    rb = bl.MeshBuilder("RadarDish", mats, origin=r_origin)
    rb.add_cylinder(r_origin, 0.42, 0.42, 0.35, "Steel_Dark", segments=14)
    # Tilted octagonal phased-array face plate (Patriot MPQ-65 / S-400 Grave Stone style).
    rb.add_box((r_origin[0], r_origin[1], r_origin[2] + 0.92), (1.95, 0.42, 1.65), "Metal_Tan", rot_euler=(-0.38, 0, 0), bevel=0.06)
    rb.add_box((r_origin[0], r_origin[1] - 0.22, r_origin[2] + 0.96), (1.62, 0.08, 1.32), "Concrete_Dark", rot_euler=(-0.38, 0, 0))
    rb.add_box((r_origin[0], r_origin[1] - 0.24, r_origin[2] + 1.66), (1.68, 0.10, 0.16), "Team_Roof_Stripe", rot_euler=(-0.38, 0, 0))
    rb.finalize(root)

    # Rotating 4-Cell Inclined SAM Canister Launcher (Turret / Gun / Muzzle for TurretAnimator!).
    t_origin = (-1.65, -0.45, 0.92)
    tb = bl.MeshBuilder("Turret", mats, origin=t_origin)
    tb.add_box((t_origin[0], t_origin[1], 1.18), (2.35, 2.75, 0.48), "Metal_Olive", bevel=0.05)
    for sx in (-0.98, 0.98):
        tb.add_box((t_origin[0] + sx, t_origin[1] + 0.55, 1.95), (0.28, 0.72, 1.25), "Steel_Dark", bevel=0.03)
    tb.add_box((t_origin[0], t_origin[1] - 1.38, 1.22), (2.25, 0.08, 0.20), "Team_Trim")
    turret_obj = tb.finalize(root)

    # Inclined 4-canister missile rack pitched up at ~36 deg toward -Y (Godot +Z? Wait: -Y is +Z!).
    g_origin = (-1.65, 0.10, 2.25)
    gb = bl.MeshBuilder("Gun", mats, origin=g_origin)
    pitch = math.radians(34.0)
    for col in (-0.64, 0.64):
        for row in (-0.34, 0.34):
            # Local offset rotated by pitch around X (front faces -Y and up +Z).
            dy = -row * math.sin(pitch)
            dz = row * math.cos(pitch)
            cx = g_origin[0] + col
            cy = g_origin[1] - 0.55 + dy
            cz = g_origin[2] + 0.45 + dz
            gb.add_box((cx, cy, cz), (0.56, 3.85, 0.56), "Metal_Tan", rot_euler=(-pitch, 0, 0), bevel=0.04)
            # Frangible missile canister end cap on front face.
            fx = cx
            fy = cy - math.cos(pitch) * 1.94
            fz = cz + math.sin(pitch) * 1.94
            gb.add_box((fx, fy, fz), (0.48, 0.08, 0.48), "Metal_Red", rot_euler=(-pitch, 0, 0))
    # Hydraulic elevation struts under rack.
    for sx in (-0.65, 0.65):
        gb.add_rod((g_origin[0] + sx, g_origin[1] - 1.05, 1.35), (g_origin[0] + sx, g_origin[1] - 1.15, 2.65), 0.09, "Steel_Gun", segments=10)
    gun_obj = gb.finalize(turret_obj)
    bl.make_empty("Muzzle", (0.0, -2.25, 1.55), gun_obj)


def build_radar(mats, root):
    """2x2 Modern Military Air-Surveillance Radar & C2 Station (compact, spinning RadarDish)."""
    b = bl.MeshBuilder("MainBody", mats)

    # Heavy concrete equipment compound pad + perimeter security fence (gate aligned to door!).
    b.add_box((0.0, 0.0, 0.16), (10.2, 10.0, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_fence_run((-4.75, -4.65, 0.32), (-3.55, -4.65, 0.32), height=1.55)
    b.add_fence_run((-1.55, -4.65, 0.32), (4.75, -4.65, 0.32), height=1.55)
    b.add_fence_run((-4.75, -4.65, 0.32), (-4.75, 4.65, 0.32), height=1.55)
    b.add_fence_run((4.75, -4.65, 0.32), (4.75, 4.65, 0.32), height=1.55)
    b.add_fence_run((-4.75, 4.65, 0.32), (4.75, 4.65, 0.32), height=1.55)

    # 1. Fortified C2 & Signal Processing Bunker (front-west/center, X = -0.85, Y = -1.15).
    b.add_box((-0.85, -1.15, 1.62), (6.4, 4.4, 2.65), "Concrete_Blast", bevel=0.08)
    b.add_box((-0.85, -1.15, 2.25), (6.52, 4.25, 1.35), "Corrugated_Grey", bevel=0.04)
    b.add_box((-0.85, -1.15, 3.08), (6.75, 4.75, 0.26), "Concrete_Dark", bevel=0.05)
    # Thin hollow team-colored roof fascia band (roof stays dark concrete!).
    b.add_trim_perimeter(-0.85, -1.15, 3.18, 6.80, 4.80, thick=0.14, height=0.13, mat_name="Team_Trim")
    # Front blast entrance, lit C2 ops windows, signage & work lights.
    b.add_blast_door((-2.55, -3.38, 1.38), 1.45, 2.05, (0.0, -1.0, 0.0), "Metal_Drab")
    b.add_recessed_window((0.45, -3.38, 2.15), 2.15, 0.72, (0.0, -1.0, 0.0), lit=True)
    b.add_signboard((0.45, -3.38, 1.15), 1.10, 0.56, (0.0, -1.0, 0.0), "Sign_White", "Sign_Hazard")
    b.add_box((-0.85, -3.52, 2.90), (0.72, 0.22, 0.20), "Light_Work")
    # Rooftop HVAC cooling chiller + spinning Fan_0.
    b.add_box((-2.45, -1.15, 3.62), (1.75, 1.45, 0.80), "Metal_Grey", bevel=0.04)
    fan_b = bl.MeshBuilder("Fan_0", mats, origin=(-2.45, -1.15, 4.08))
    fan_b.add_fan_rotor(0.42, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
    fan_b.finalize(root)
    # Backup diesel power unit beside bunker (east side).
    b.add_box((3.35, -1.85, 0.98), (1.45, 2.35, 1.32), "Metal_Olive", bevel=0.04)
    b.add_cylinder((3.65, -2.55, 2.05), 0.10, 0.10, 1.05, "Rust_Stack", segments=10)
    bl.make_empty("StackEmit_0", (3.65, -2.55, 2.60), root)

    # 2. Heavy Braced Steel Lattice Radar Pedestal Tower (named silhouette feature).
    tx, ty = 0.65, 1.85
    ped_b = bl.MeshBuilder("RadarPedestal", mats, origin=(tx, ty, 0.35))
    ped_b.add_box((tx, ty, 0.65), (3.4, 3.4, 0.68), "Concrete_Base", bevel=0.06)
    ped_b.add_lattice_tower((tx, ty, 0.98), 2.75, 1.55, 4.75, levels=4, mat_name="Steel_Galv")
    # Railed steel maintenance deck at top of lattice pedestal.
    ped_b.add_box((tx, ty, 5.82), (2.95, 2.95, 0.18), "Grate_Dark", bevel=0.02)
    ped_b.add_railing(
        [
            (tx - 1.42, ty - 1.42, 5.92),
            (tx + 1.42, ty - 1.42, 5.92),
            (tx + 1.42, ty + 1.42, 5.92),
            (tx - 1.42, ty + 1.42, 5.92),
            (tx - 1.42, ty - 1.42, 5.92),
        ],
        height=0.88,
        mat_name="Metal_Yellow",
    )
    ped_b.add_ladder((tx - 1.42, ty - 0.55, 0.35), (tx - 1.42, ty - 0.55, 5.95), (-1.0, 0.0, 0.0), cage=True)
    ped_b.add_pipe_run([(0.65, 0.95, 3.15), (0.65, 1.35, 3.15), (0.65, 1.35, 5.85)], 0.12, "Steel_Dark")
    ped_b.add_cylinder((tx + 1.25, ty - 1.25, 6.92), 0.14, 0.12, 0.24, "Light_Beacon", segments=10)
    ped_b.add_cylinder((tx - 1.25, ty - 1.25, 6.92), 0.15, 0.15, 0.24, "Light_Active", segments=12)
    ped_b.finalize(root)
    b.finalize(root)

    # 3. Bold Wide Spinning Air-Surveillance Curved Radar Array (dominates footprint at 40 m!).
    r_origin = (tx, ty, 6.05)
    rb = bl.MeshBuilder("RadarDish", mats, origin=r_origin)
    rb.add_cylinder((tx, ty, 6.48), 0.56, 0.52, 0.85, "Metal_Grey", segments=16)
    rb.add_box((tx, ty, 7.05), (1.25, 1.05, 0.48), "Steel_Dark", bevel=0.04)
    # Wide deeply-curved air-surveillance reflector (5.8 m span, tilted back to catch 40 m top-down light!).
    for seg in (-2, -1, 0, 1, 2):
        sx = seg * 1.16
        sy = -abs(seg) * 0.22
        yaw = -seg * 0.18
        rb.add_box((tx + sx, ty + sy + 0.18, 7.98), (1.18, 0.20, 1.85), "Metal_White", rot_euler=(0.30, 0, yaw), bevel=0.02)
        rb.add_box((tx + sx, ty + sy + 0.30, 7.98), (1.10, 0.12, 0.30), "Steel_Dark", rot_euler=(0.30, 0, yaw))
    # Top IFF bar + slim team accent stripe + bold front feed horn boom.
    rb.add_box((tx, ty + 0.05, 9.05), (4.25, 0.18, 0.22), "Team_Roof_Stripe", bevel=0.02)
    rb.add_rod((tx, ty, 7.62), (tx, ty - 2.15, 7.78), 0.08, "Steel_Dark", segments=8)
    rb.add_box((tx, ty - 2.18, 7.82), (0.52, 0.34, 0.34), "Sign_Hazard", bevel=0.03)
    rb.finalize(root)


def build_airfield(mats, root):
    """4x4 Forward Military Airbase: asphalt apron, HAS shelter with sliding doors, ATC tower."""
    b = bl.MeshBuilder("MainBody", mats)

    # Full-footprint textured asphalt & concrete flightline apron (19.6 x 19.6 m -> 84% of 8x8 m!).
    b.add_box((0.0, 0.0, 0.14), (19.6, 19.6, 0.28), "Concrete_Slab", bevel=0.06)
    b.add_box((0.0, -2.85, 0.30), (18.4, 13.0, 0.06), "Asphalt_Pad", bevel=0.02)
    # Crisp yellow taxiway lead-in lines, parking T-marks & edge hazard curbs for 2 jet hardstands.
    for px in (-4.4, 4.4):
        b.add_box((px, -3.95, 0.35), (0.28, 9.6, 0.03), "Sign_Hazard")
        b.add_box((px, -8.35, 0.35), (2.4, 0.28, 0.03), "Sign_Hazard")
        b.add_box((px, -1.65, 0.35), (3.6, 0.24, 0.03), "Sign_Hazard")
        # Angled concrete jet-blast deflectors behind the parking bays.
        b.add_box((px, 1.35, 0.88), (4.2, 0.42, 1.15), "Concrete_Blast", rot_euler=(0.45, 0, 0), bevel=0.04)
    # Taxiway perimeter lighting bollards (Light_Work + Light_Active).
    for lx in (-8.8, 0.0, 8.8):
        for ly in (-8.8, -4.5, -0.2):
            b.add_cylinder((lx, ly, 0.56), 0.14, 0.16, 0.42, "Steel_Dark", segments=10)
            b.add_cylinder((lx, ly, 0.82), 0.12, 0.12, 0.16, "Light_Active" if ly < -6.0 else "Light_Work", segments=10)

    # 1. Hardened Aircraft Shelter (HAS) along rear-west (X = -2.2, Y = +5.25).
    hx = -2.2
    has_b = bl.MeshBuilder("HasShelter", mats, origin=(0.0, 0.0, 0.0))
    has_b.add_arch_segment(
        y_center=5.35,
        length=8.4,
        radius_x=5.65,
        radius_z=4.65,
        z_base=0.28,
        thickness=0.58,
        mat_name="Corrugated_Grey",
        steps=18,
        x_center=hx,
    )
    for ry in (1.45, 3.4, 5.35, 7.3, 9.25):
        has_b.add_arch_segment(
            y_center=ry,
            length=0.52,
            radius_x=5.95,
            radius_z=4.95,
            z_base=0.28,
            thickness=0.46,
            mat_name="Concrete_Blast",
            steps=18,
            x_center=hx,
        )
        for sx in (-5.75, 5.75):
            has_b.add_box((hx + sx, ry, 1.25), (0.95, 0.65, 1.95), "Concrete_Base", bevel=0.05)
    # Rear concrete jet exhaust deflector wall (+Y = 9.3).
    has_b.add_arch_segment(
        y_center=9.25,
        length=0.55,
        radius_x=5.55,
        radius_z=4.55,
        z_base=0.28,
        thickness=5.4,
        mat_name="Concrete_Dark",
        steps=18,
        x_center=hx,
    )
    has_b.add_box((hx, 9.55, 1.65), (3.4, 0.42, 2.2), "Grate_Dark")
    # Thin team roof identification stripe along HAS crown!
    has_b.add_box((hx, 5.35, 5.28), (0.48, 7.6, 0.12), "Team_Roof_Stripe", bevel=0.02)
    has_b.finalize(root)

    # HAS front portal frame, recessed bay & animated sliding blast doors (Door_L, Door_R).
    b.add_box((hx, 1.85, 2.05), (8.2, 0.50, 3.45), "Bore_Dark")
    b.add_box((hx, 1.55, 3.55), (6.2, 0.75, 0.20), "Light_Bay")
    b.add_box((hx, 1.15, 3.92), (9.4, 0.68, 0.72), "Steel_Dark", bevel=0.05)
    b.add_box((hx, 0.78, 4.12), (8.8, 0.12, 0.15), "Team_Trim")
    b.add_box((hx, 0.78, 3.68), (8.4, 0.14, 0.22), "Sign_Hazard")
    for sx in (-4.85, 4.85):
        b.add_box((hx + sx, 1.15, 2.05), (0.92, 0.88, 3.65), "Concrete_Base", bevel=0.05)
    for sx in (-3.6, 3.6):
        b.add_box((hx + sx, 0.74, 3.92), (0.72, 0.24, 0.24), "Light_Work")
    for name, off_x in (("Door_L", -1.95), ("Door_R", 1.95)):
        db = bl.MeshBuilder(name, mats, origin=(hx + off_x, 1.28, 1.92))
        db.add_box((hx + off_x, 1.28, 1.92), (3.85, 0.32, 3.22), "Metal_Grey", bevel=0.04)
        for rz in (0.95, 1.92, 2.88):
            db.add_box((hx + off_x, 1.10, rz), (3.62, 0.08, 0.14), "Steel_Dark")
        db.finalize(root)

    # 2. Air Traffic Control (ATC) Tower (named silhouette feature, rear-east corner).
    ax, ay = 6.55, 5.65
    atc_b = bl.MeshBuilder("AtcTower", mats, origin=(ax, ay, 0.28))
    atc_b.add_box((ax, ay, 2.15), (3.6, 3.8, 3.75), "Concrete_Base", bevel=0.08)
    atc_b.add_blast_door((ax, ay - 1.92, 1.32), 1.35, 1.98, (0.0, -1.0, 0.0), "Metal_Drab")
    atc_b.add_ladder((ax + 1.85, ay, 0.32), (ax + 1.85, ay, 4.15), (1.0, 0.0, 0.0), cage=True)
    # Angled cantilevered ATC observation cab with wrap-around lit glass & catwalk.
    atc_b.add_box((ax, ay, 4.22), (4.45, 4.55, 0.26), "Steel_Dark", bevel=0.04)
    atc_b.add_railing(
        [
            (ax - 2.18, ay - 2.22, 4.36),
            (ax + 2.18, ay - 2.22, 4.36),
            (ax + 2.18, ay + 2.22, 4.36),
            (ax - 2.18, ay + 2.22, 4.36),
            (ax - 2.18, ay - 2.22, 4.36),
        ],
        height=0.82,
    )
    atc_b.add_box((ax, ay, 5.22), (3.65, 3.75, 1.65), "Metal_Grey", bevel=0.06)
    atc_b.add_recessed_window((ax, ay - 1.88, 5.32), 2.85, 0.92, (0.0, -1.0, 0.0), lit=True)
    atc_b.add_recessed_window((ax - 1.84, ay, 5.32), 2.85, 0.92, (-1.0, 0.0, 0.0), lit=True)
    atc_b.add_recessed_window((ax + 1.84, ay, 5.32), 2.85, 0.92, (1.0, 0.0, 0.0), lit=True)
    atc_b.add_box((ax, ay, 6.22), (4.25, 4.35, 0.28), "Concrete_Dark", bevel=0.05)
    atc_b.add_trim_perimeter(ax, ay, 6.32, 4.30, 4.40, thick=0.14, height=0.13, mat_name="Team_Trim")
    atc_b.add_cylinder((ax + 1.65, ay - 1.65, 6.72), 0.16, 0.14, 0.30, "Light_Beacon", segments=10)
    atc_b.finalize(root)
    # Rotating airfield surveillance radar atop ATC tower (RadarDish).
    r_origin = (ax, ay, 6.55)
    rb = bl.MeshBuilder("RadarDish", mats, origin=r_origin)
    rb.add_cylinder((ax, ay, 6.92), 0.32, 0.32, 0.65, "Steel_Dark", segments=12)
    rb.add_box((ax, ay, 7.45), (2.45, 0.24, 0.62), "Metal_White", bevel=0.03)
    rb.add_box((ax, ay, 7.82), (1.85, 0.12, 0.16), "Sign_Red")
    rb.finalize(root)

    # 3. Aviation JP-8 Fuel Tank Skid, Hose Cabinet & Windsock Mast (east side).
    b.add_cylinder((7.65, -1.65, 1.25), 0.78, 0.78, 3.85, "Metal_Tan", segments=16, rot_euler=(math.pi * 0.5, 0, 0))
    for fy in (-2.9, -0.4):
        b.add_box((7.65, fy, 0.58), (1.45, 0.38, 0.52), "Concrete_Base", bevel=0.03)
    b.add_box((6.45, -1.65, 0.98), (0.85, 1.15, 1.28), "Metal_Drab", bevel=0.04)
    # Windsock mast (front-west corner).
    b.add_rod((-8.45, 2.25, 0.32), (-8.45, 2.25, 4.85), 0.08, "Steel_Galv", segments=10)
    b.add_cylinder((-7.85, 2.25, 4.55), 0.24, 0.12, 1.15, "Metal_Red", segments=12, rot_euler=(0, math.pi * 0.5, 0))
    b.add_cylinder((-7.85, 2.25, 4.55), 0.20, 0.16, 0.36, "Sign_White", segments=12, rot_euler=(0, math.pi * 0.5, 0))

    b.finalize(root)


def build_helipad(mats, root):
    """2x2 Military FARP Helipad: concrete/asphalt deck, H-marking, ops shack, fuel skid."""
    b = bl.MeshBuilder("MainBody", mats)

    # Raised concrete foundation & beveled landing deck (10.6 x 10.4 m).
    b.add_box((0.0, 0.0, 0.16), (10.6, 10.4, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((-0.65, -0.35, 0.36), (8.2, 8.2, 0.10), "Asphalt_Pad", bevel=0.04)
    # Perimeter concrete containment curbs with compact corner hazard edge markers.
    for sy in (-4.45, 3.75):
        b.add_box((-0.65, sy, 0.42), (8.1, 0.24, 0.10), "Concrete_Base")
    for sx in (-4.75, 3.45):
        b.add_box((sx, -0.35, 0.42), (0.24, 8.1, 0.10), "Concrete_Base")
    for cx_m in (-4.75, 3.45):
        for cy_m in (-4.45, 3.75):
            b.add_box((cx_m, cy_m, 0.45), (0.65, 0.26, 0.08), "Sign_Hazard")
    # Touchdown circle segments + bold white/yellow 'H' pad marking.
    cx, cy = -0.65, -0.35
    r_ring = 3.05
    segs = 10 if bl.LOD_MODE else 20
    for k in range(segs):
        a0 = 2.0 * math.pi * k / segs
        a1 = 2.0 * math.pi * (k + 1) / segs
        p0 = (cx + math.cos(a0) * r_ring, cy + math.sin(a0) * r_ring, 0.425)
        p1 = (cx + math.cos(a1) * r_ring, cy + math.sin(a1) * r_ring, 0.425)
        b.add_strut(p0, p1, 0.26, 0.03, "Sign_White")
    b.add_box((cx - 1.15, cy, 0.43), (0.42, 3.15, 0.03), "Sign_Hazard")
    b.add_box((cx + 1.15, cy, 0.43), (0.42, 3.15, 0.03), "Sign_Hazard")
    b.add_box((cx, cy, 0.43), (2.30, 0.42, 0.03), "Sign_Hazard")
    # Thin team trim border stripe along front & rear pad edges!
    b.add_box((-0.65, -4.88, 0.36), (8.4, 0.16, 0.12), "Team_Trim")
    b.add_box((-0.65, 4.88, 0.36), (8.4, 0.16, 0.12), "Team_Trim")
    # Four corner perimeter approach beacons (Light_Work / Light_Active).
    for sx in (-4.75, 3.45):
        for sy in (-4.45, 3.75):
            b.add_cylinder((sx, sy, 0.56), 0.18, 0.20, 0.32, "Steel_Dark", segments=10)
            b.add_cylinder((sx, sy, 0.78), 0.14, 0.14, 0.16, "Light_Active" if sy < 0 else "Light_Work", segments=10)

    # Low-profile FARP Flight-Ops Control Shack (named silhouette feature, kept low so rotor blades clear).
    shack_b = bl.MeshBuilder("FarpShack", mats, origin=(4.42, 1.85, 0.35))
    shack_b.add_box((4.42, 1.85, 1.18), (1.45, 3.6, 1.72), "Corrugated_Olive", bevel=0.05)
    shack_b.add_box((4.42, 1.85, 2.12), (1.62, 3.78, 0.18), "Steel_Dark", bevel=0.03)
    shack_b.add_trim_perimeter(4.42, 1.85, 2.20, 1.66, 3.82, thick=0.12, height=0.10, mat_name="Team_Roof_Stripe")
    shack_b.add_recessed_window((3.68, 1.85, 1.38), 1.65, 0.58, (-1.0, 0.0, 0.0), lit=True)
    shack_b.add_cylinder((4.42, 3.45, 2.42), 0.12, 0.12, 0.22, "Light_Beacon", segments=10)
    shack_b.add_rod((4.75, 3.25, 2.22), (4.75, 3.25, 3.95), 0.04, "Steel_Galv", segments=8)
    shack_b.finalize(root)

    # JP-8 Refueling Skid, Hose Reel & Fire-Suppression Cart (southeast edge).
    b.add_cylinder((4.42, -2.05, 0.88), 0.52, 0.52, 2.35, "Metal_Tan", segments=14, rot_euler=(math.pi * 0.5, 0, 0))
    b.add_box((4.42, -3.45, 0.76), (0.95, 0.72, 0.88), "Metal_Drab", bevel=0.03)
    b.add_cylinder((4.42, -4.15, 0.72), 0.24, 0.24, 0.82, "Metal_Red", segments=12)
    # Windsock mast (northwest corner).
    b.add_rod((-4.85, 4.45, 0.32), (-4.85, 4.45, 3.65), 0.06, "Steel_Galv", segments=8)
    b.add_cylinder((-4.35, 4.45, 3.42), 0.20, 0.10, 0.92, "Metal_Red", segments=10, rot_euler=(0, math.pi * 0.5, 0))

    b.finalize(root)


def build_tech_center(mats, root):
    """3x3 Fortified Military C4ISR & Research Center (replaces the 489-tri white shoebox)."""
    b = bl.MeshBuilder("MainBody", mats)

    # Reinforced concrete security compound pad with perimeter bollards & access apron.
    b.add_box((0.0, 0.0, 0.16), (14.2, 13.8, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((0.0, -5.25, 0.34), (9.6, 2.6, 0.06), "Asphalt_Pad", bevel=0.02)
    for bx in (-5.8, -3.8, -1.8, 1.8, 3.8, 5.8):
        b.add_cylinder((bx, -6.35, 0.68), 0.14, 0.14, 0.72, "Metal_Yellow", segments=10)

    # 1. Lower Brutalist Reinforced-Concrete Bunker Tier (12.2 x 9.6 x 3.0 m).
    b.add_box((0.0, 0.45, 1.82), (12.2, 9.6, 3.02), "Concrete_Blast", bevel=0.10)
    # Angled concrete structural buttresses around perimeter (clear of front blast door!).
    for rx in (-5.2, -2.6, 0.0, 2.6, 5.2):
        if abs(rx) > 0.5:
            b.add_box((rx, -4.45, 1.65), (0.58, 0.56, 2.75), "Concrete_Base", bevel=0.04)
        b.add_box((rx, 5.35, 1.65), (0.58, 0.56, 2.75), "Concrete_Base", bevel=0.04)
    for ry in (-2.4, 0.45, 3.3):
        b.add_box((-6.18, ry, 1.65), (0.56, 0.58, 2.75), "Concrete_Base", bevel=0.04)
        b.add_box((6.18, ry, 1.65), (0.56, 0.58, 2.75), "Concrete_Base", bevel=0.04)
    # Recessed armored front entrance lobby, security sign & floodlights.
    b.add_blast_door((0.0, -4.38, 1.48), 2.35, 2.25, (0.0, -1.0, 0.0), "Metal_BlueGrey")
    b.add_box((0.0, -4.65, 2.88), (3.4, 0.78, 0.24), "Steel_Dark", bevel=0.04)
    b.add_signboard((-3.85, -4.38, 1.85), 1.35, 0.68, (0.0, -1.0, 0.0), "Sign_White", "Sign_Hazard")
    b.add_signboard((3.85, -4.38, 1.85), 1.35, 0.68, (0.0, -1.0, 0.0), "Sign_White", "Sign_Red")
    for fx in (-3.8, 3.8):
        b.add_box((fx, -4.52, 3.12), (0.68, 0.24, 0.22), "Light_Work")

    # 2. Upper Tier Armored C4ISR Lab & Louvered Observation Deck (9.4 x 7.2 x 2.15 m).
    b.add_box((-0.45, 0.65, 4.35), (9.4, 7.2, 2.08), "Metal_BlueGrey", bevel=0.08)
    b.add_box((-0.45, 0.65, 5.50), (9.85, 7.65, 0.28), "Concrete_Dark", bevel=0.05)
    # Thin hollow team-colored fascia trim band around upper lab cornice (roof stays concrete!).
    b.add_trim_perimeter(-0.45, 0.65, 5.60, 9.92, 7.72, thick=0.15, height=0.14, mat_name="Team_Trim")
    # Recessed continuous armored observation windows with horizontal sun-louver blades!
    for wx in (-3.0, 0.0, 2.4):
        b.add_recessed_window((wx, -2.98, 4.42), 2.05, 0.78, (0.0, -1.0, 0.0), lit=True)
    for wy in (-0.8, 2.1):
        b.add_recessed_window((-5.18, wy, 4.42), 2.25, 0.78, (-1.0, 0.0, 0.0), lit=True)
        b.add_recessed_window((4.28, wy, 4.42), 2.25, 0.78, (1.0, 0.0, 0.0), lit=True)
    # Rooftop safety railings + caged maintenance ladder on rear wall.
    b.add_railing(
        [(-5.15, -2.95, 5.66), (4.25, -2.95, 5.66), (4.25, 4.25, 5.66), (-5.15, 4.25, 5.66), (-5.15, -2.95, 5.66)],
        height=0.82,
        mat_name="Steel_Galv",
    )
    b.add_ladder((1.65, 5.42, 0.35), (1.65, 5.42, 5.72), (0.0, 1.0, 0.0), cage=True)

    # 3. Geodesic Satcom Radome (named silhouette feature at 40 m).
    radome_b = bl.MeshBuilder("SatcomRadome", mats, origin=(-2.65, 0.85, 5.65))
    radome_b.add_cylinder((-2.65, 0.85, 6.15), 2.05, 1.95, 1.05, "Concrete_Base", segments=16)
    radome_b.add_sphere((-2.65, 0.85, 7.65), 1.98, "Metal_White", segments=16, rings=10)
    # Structural equatorial collar & apex lightning rod + red beacon.
    radome_b.add_cylinder((-2.65, 0.85, 6.72), 2.04, 2.04, 0.18, "Steel_Dark", segments=16)
    radome_b.add_rod((-2.65, 0.85, 9.55), (-2.65, 0.85, 10.65), 0.05, "Steel_Galv", segments=8)
    radome_b.add_cylinder((-2.65, 0.85, 10.72), 0.14, 0.12, 0.26, "Light_Beacon", segments=10)
    radome_b.finalize(root)
    b.add_cylinder((3.95, -2.75, 5.95), 0.18, 0.18, 0.28, "Light_Active", segments=12)

    # 4. Rotating Deep-Space / Satellite Tracking Dish on east roof (RadarDish).
    s_origin = (2.15, 1.45, 5.85)
    b.add_cylinder((2.15, 1.45, 5.85), 0.72, 0.62, 0.56, "Steel_Dark", segments=14)
    sb = bl.MeshBuilder("RadarDish", mats, origin=s_origin)
    sb.add_cylinder((2.15, 1.45, 6.42), 0.32, 0.28, 0.65, "Metal_Grey", segments=12)
    sb.add_parabolic_dish(
        (2.15, 1.45, 7.25), 1.38, 0.48, rot_euler=(-0.55, 0.0, 0.0), dish_mat="Metal_White"
    )
    sb.finalize(root)

    # 5. Industrial Server-Room Chiller Array (east lower roof deck) with 3 spinning Fans!
    b.add_box((5.15, 0.45, 3.72), (1.75, 7.6, 0.82), "Metal_Grey", bevel=0.05)
    for idx, fy in enumerate((-2.0, 0.45, 2.9)):
        b.add_cylinder((5.15, fy, 4.22), 0.56, 0.54, 0.22, "Steel_Dark", segments=14)
        b.add_cylinder((5.15, fy, 4.18), 0.46, 0.46, 0.06, "Bore_Dark", segments=14)
        fan_b = bl.MeshBuilder(f"Fan_{idx}", mats, origin=(5.15, fy, 4.26))
        fan_b.add_fan_rotor(0.44, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
        fan_b.finalize(root)
    b.add_pipe_run([(5.15, -3.45, 3.65), (5.15, -4.42, 3.65), (5.15, -4.42, 0.45)], 0.11, "Rust_Pipe")

    b.finalize(root)


def main():
    results = []
    results.append(bl.build_and_export("bunker", build_bunker, 0.46))
    results.append(bl.build_and_export("sam_site", build_sam_site, 0.46))
    results.append(bl.build_and_export("radar", build_radar, 0.46))
    results.append(bl.build_and_export("airfield", build_airfield, 0.46))
    results.append(bl.build_and_export("helipad", build_helipad, 0.46))
    results.append(bl.build_and_export("tech_center", build_tech_center, 0.46))
    print("SUMMARY_SECONDARY:", json.dumps(results))


if __name__ == "__main__":
    main()
