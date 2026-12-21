#!/usr/bin/env python3
"""Headless Blender 5.3 pipeline for Aegis Protocol priority base buildings (LOD0 + LOD1).

Builds 5 hero industrial/military structures matching or exceeding the Blender pumpjack bar:
1. construction_yard  (3x3) - Armored command shelter, heavy fabrication gantry crane,
                              animated CraneBridge, RadarDish, HVAC fans, generator & pipes.
2. power_plant        (2x2) - Modern military field power station (replaces white cooling tower):
                              corrugated turbine hall, twin rusted exhaust stacks, HV transformer
                              yard with ceramic bushings & portal gantry, forced-draft cooling
                              bank with twin spinning fans, day-fuel tank, security fencing.
3. refinery           (3x3) - Crude oil refinery: fractional distillation column with platforms
                              & caged ladder, twin baffled crude storage tanks in concrete berm,
                              flanged pipe rack, tanker offloading gantry, flare derrick with
                              animated FlareFlame, control house.
4. barracks           (2x2) - Fortified FOB infantry barracks: two-wing modular armored billets,
                              HESCO & sandbag perimeter, covered muster/gear bay with animated
                              sliding Door_L/Door_R, rooftop HVAC fan, water tank & comms mast.
5. war_factory        (3x3) - Armored vehicle assembly hangar: precast ribbed blast concrete arch,
                              corrugated side fabrication annex, twin rusted foundry stacks,
                              animated sliding blast doors Door_L/Door_R, animated CraneBridge,
                              spinning roof extractors, jib crane & asphalt rollout apron.

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/build_priority_buildings.py
"""

import json
import math
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import building_lib as bl


def build_construction_yard(mats, root):
    """3x3 Construction Yard: armored engineering HQ + overhead steel gantry crane."""
    b = bl.MeshBuilder("MainBody", mats)

    # Reinforced concrete pad with perimeter curb, drainage grates, corner bollards.
    b.add_box((0.0, 0.0, 0.16), (13.8, 13.4, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((1.9, -0.3, 0.34), (8.4, 10.6, 0.06), "Asphalt_Pad", bevel=0.02)
    for y in (-6.48, 6.48):
        b.add_box((0.0, y, 0.38), (13.6, 0.34, 0.24), "Concrete_Curb", bevel=0.04)
    for x in (-6.68, 6.68):
        b.add_box((x, 0.0, 0.38), (0.34, 12.8, 0.24), "Concrete_Curb", bevel=0.04)
    # Drainage grates across fabrication bay floor.
    for gy in (-4.2, 0.0, 4.2):
        b.add_box((1.9, gy, 0.38), (7.6, 0.42, 0.04), "Grate_Dark")
    # Yellow steel corner safety bollards.
    for sx in (-6.25, 6.25):
        for sy in (-6.0, 6.0):
            b.add_cylinder((sx, sy, 0.72), 0.14, 0.14, 0.78, "Metal_Yellow", segments=10)
            b.add_cylinder((sx, sy, 1.06), 0.15, 0.15, 0.10, "Steel_Dark", segments=10)

    # Armored Command & Engineering Module (west side, X = -4.25).
    b.add_box((-4.25, 0.1, 1.92), (4.5, 10.6, 3.2), "Concrete_Base", bevel=0.09)
    # Corrugated steel cladding band & heavy roof slab with parapet.
    b.add_box((-4.25, 0.1, 2.75), (4.62, 10.4, 1.35), "Corrugated_Tan", bevel=0.04)
    b.add_box((-4.25, 0.1, 3.62), (4.85, 10.9, 0.28), "Concrete_Dark", bevel=0.05)
    # Thin hollow team-colored fascia trim strip along upper roof parapet (roof stays dark concrete!).
    b.add_trim_perimeter(-4.25, 0.1, 3.74, 4.92, 10.96, thick=0.14, height=0.14, mat_name="Team_Trim")

    # Structural wall pilasters & panel ribs along command module.
    for y in (-4.4, -2.2, 0.0, 2.2, 4.4):
        b.add_box((-6.56, y, 1.92), (0.28, 0.30, 3.25), "Steel_Dark", bevel=0.03)
        b.add_box((-1.94, y, 1.92), (0.24, 0.28, 3.25), "Steel_Dark", bevel=0.03)
    # Front signage, conduit pipes & blast entrance on south (-Y) facade.
    b.add_blast_door((-4.25, -5.22, 1.48), 1.65, 2.25, (0.0, -1.0, 0.0), "Metal_Drab")
    b.add_signboard((-5.75, -5.22, 2.35), 0.95, 0.62, (0.0, -1.0, 0.0), "Sign_White", "Sign_Hazard")
    b.add_pipe_run(
        [(-6.60, -3.5, 0.4), (-6.60, -3.5, 3.2), (-6.60, 3.8, 3.2), (-6.60, 3.8, 0.4)],
        0.09,
        "Rust_Pipe",
    )
    # Cantilevered armored observation cab overlooking the gantry bay.
    b.add_box((-2.15, 2.0, 2.82), (1.45, 4.2, 1.45), "Metal_Drab", bevel=0.06)
    for wy in (0.7, 2.0, 3.3):
        b.add_recessed_window((-1.42, wy, 2.88), 0.96, 0.64, (1.0, 0.0, 0.0), lit=True)
    # Recessed front-facing ops window on upper deck.
    b.add_recessed_window((-2.15, -0.12, 2.88), 0.92, 0.60, (0.0, -1.0, 0.0), lit=True)
    # Bay-side double armored equipment door.
    b.add_blast_door((-1.98, -2.2, 1.42), 2.1, 2.15, (1.0, 0.0, 0.0), "Metal_Grey")
    # Caged maintenance ladder on north end (+Y) up to command roof.
    b.add_ladder((-5.2, 5.45, 0.35), (-5.2, 5.45, 3.85), (0.0, 1.0, 0.0), cage=True)
    # Rooftop safety railing around HVAC deck.
    b.add_railing(
        [(-6.45, -5.1, 3.76), (-6.45, 5.2, 3.76), (-2.05, 5.2, 3.76)], height=0.85, mat_name="Metal_Yellow"
    )
    # Rooftop HVAC chillers with recessed circular fan housings (animated Fan_0, Fan_1).
    for idx, hy in enumerate((-2.9, -1.1)):
        b.add_box((-4.45, hy, 4.20), (1.75, 1.30, 0.86), "Metal_Grey", bevel=0.05)
        b.add_cylinder((-4.45, hy, 4.68), 0.46, 0.48, 0.16, "Steel_Dark", segments=16)
        b.add_cylinder((-4.45, hy, 4.64), 0.40, 0.40, 0.06, "Bore_Dark", segments=14)
        fan_b = bl.MeshBuilder(f"Fan_{idx}", mats, origin=(-4.45, hy, 4.72))
        fan_b.add_fan_rotor(0.38, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
        fan_b.finalize(root)
    # Rooftop comms pedestal & lattice mast + aviation beacon.
    b.add_box((-3.55, 2.75, 4.26), (1.45, 1.45, 0.98), "Concrete_Dark", bevel=0.05)
    b.add_lattice_tower((-3.55, 2.75, 4.75), 0.95, 0.42, 2.65, levels=3, mat_name="Steel_Galv")
    b.add_cylinder((-3.55, 2.75, 7.52), 0.13, 0.11, 0.24, "Light_Beacon", segments=10)
    # Rotating rooftop comms/surveillance dish (animated RadarDish).
    dish_origin = (-3.55, 2.75, 6.85)
    dish_b = bl.MeshBuilder("RadarDish", mats, origin=dish_origin)
    dish_b.add_cylinder(dish_origin, 0.16, 0.16, 0.30, "Steel_Dark", segments=12)
    dish_b.add_parabolic_dish(
        (dish_origin[0], dish_origin[1] + 0.36, dish_origin[2] + 0.18),
        0.72,
        0.26,
        rot_euler=(-0.18, 0.0, 0.0),
        dish_mat="Metal_White",
    )
    dish_b.finalize(root)

    # Heavy Overhead Steel Fabrication Gantry (spanning X = -0.65 to +6.05).
    for gx in (-0.65, 6.05):
        for gy in (-5.0, 0.0, 5.0):
            b.add_box((gx, gy, 0.56), (0.82, 0.82, 0.48), "Concrete_Base", bevel=0.05)
            b.add_ibeam((gx, gy, 0.80), (gx, gy, 5.85), 0.38, 0.42, 0.05, 0.06, "Steel_Dark")
        # Longitudinal top plate girder + steel crane rail (weathered steel; safety yellow on rails/hooks only).
        b.add_ibeam((gx, -5.6, 5.85), (gx, 5.6, 5.85), 0.48, 0.62, 0.08, 0.09, "Metal_Drab")
        b.add_box((gx, 0.0, 6.20), (0.20, 11.1, 0.12), "Steel_Gun")
        # Thin team-colored accent plate on outer gantry girder!
        if gx > 0.0:
            b.add_box((gx + 0.26, 0.0, 5.86), (0.06, 8.2, 0.16), "Team_Trim")
        # Knee braces.
        for sy in (-1.0, 1.0):
            b.add_strut((gx, sy * 4.9, 4.45), (gx, sy * 3.7, 5.65), 0.16, 0.16, "Steel_Dark")
            b.add_strut((gx, sy * 0.15, 4.45), (gx, sy * 1.25, 5.65), 0.16, 0.16, "Steel_Dark")
    # Caged ladder up southeast gantry column.
    b.add_ladder((6.38, -5.0, 0.35), (6.38, -5.0, 5.95), (1.0, 0.0, 0.0), cage=True)
    # Workbay floodlights & active status beacon on gantry columns.
    for gy in (-5.0, 5.0):
        b.add_box((5.72, gy, 5.32), (0.42, 0.62, 0.26), "Light_Work")
        b.add_box((-0.32, gy, 5.32), (0.42, 0.62, 0.26), "Light_Work")
    b.add_cylinder((6.05, -5.45, 6.45), 0.16, 0.16, 0.26, "Light_Active", segments=12)

    # Animated Overhead Gantry Crane Bridge + Hoist Trolley + Hook (moves along Y when producing).
    crane_origin = (2.70, 0.0, 6.45)
    cb = bl.MeshBuilder("CraneBridge", mats, origin=crane_origin)
    for by in (-0.60, 0.60):
        cb.add_ibeam((-0.85, by, 6.52), (6.25, by, 6.52), 0.38, 0.62, 0.07, 0.08, "Metal_Drab")
        for hx in (-0.55, 5.95):
            cb.add_box((hx, by, 6.52), (0.55, 0.42, 0.64), "Sign_Hazard", bevel=0.02)
    cb.add_box((2.70, -0.82, 6.54), (5.4, 0.06, 0.14), "Team_Roof_Stripe")
    cb.add_box((-0.65, 0.0, 6.32), (0.76, 1.95, 0.44), "Steel_Dark", bevel=0.04)
    cb.add_box((6.05, 0.0, 6.32), (0.76, 1.95, 0.44), "Steel_Dark", bevel=0.04)
    cb.add_box((2.80, 0.0, 6.96), (1.50, 1.55, 0.56), "Steel_Dark", bevel=0.04)
    cb.add_cylinder((2.80, 0.0, 7.22), 0.30, 0.30, 1.02, "Steel_Gun", segments=14, rot_euler=(0, math.pi * 0.5, 0))
    for cx in (2.56, 3.04):
        cb.add_rod((cx, 0.0, 6.72), (cx, 0.0, 3.55), 0.036, "Steel_Gun", segments=8)
    cb.add_box((2.80, 0.0, 3.38), (0.76, 0.44, 0.62), "Sign_Hazard", bevel=0.04)
    cb.add_box((2.80, 0.0, 2.92), (0.20, 0.18, 0.38), "Steel_Dark")
    # Glowing work light beneath crane bridge (brightens when producing!).
    cb.add_box((2.80, 0.0, 6.16), (1.15, 0.52, 0.14), "Light_Bay")
    cb.finalize(root)

    # Fabrication Bay Workpieces: armored hull jig, steel girder rack, diesel generator, fuel drums.
    b.add_box((2.70, 0.4, 0.96), (3.4, 2.5, 1.15), "Metal_Drab", bevel=0.06)
    b.add_box((2.70, 0.4, 1.66), (2.5, 1.75, 0.30), "Steel_Dark", bevel=0.04)
    b.add_box((2.70, 0.4, 1.85), (1.4, 0.8, 0.12), "Light_Bay")
    # Stacked steel I-beams on supply cradles.
    for row in range(3):
        yy = -3.45 + row * 0.46
        b.add_ibeam((0.65, yy, 0.64), (4.25, yy, 0.64), 0.24, 0.26, 0.04, 0.04, "Rust_Heavy")
        b.add_ibeam((0.75, yy, 0.94), (4.10, yy, 0.94), 0.22, 0.24, 0.04, 0.04, "Steel_Gun")
    # Diesel field generator skid with exhaust stack (StackEmit_0).
    b.add_box((4.45, -3.75, 1.08), (2.3, 1.45, 1.38), "Corrugated_Olive", bevel=0.05)
    b.add_box((4.45, -3.75, 1.82), (2.4, 1.55, 0.12), "Steel_Dark", bevel=0.02)
    b.add_cylinder((5.25, -3.75, 2.45), 0.12, 0.12, 1.35, "Rust_Stack", segments=10)
    bl.make_empty("StackEmit_0", (5.25, -3.75, 3.15), root)
    # Fuel/lubricant drum cluster + pallet crates.
    for dx, dy in ((4.1, 3.5), (4.78, 3.5), (4.44, 4.14), (5.12, 4.12)):
        b.add_cylinder((dx, dy, 0.82), 0.29, 0.29, 0.92, "Rust_Pipe", segments=12)
        b.add_cylinder((dx, dy, 1.29), 0.27, 0.27, 0.04, "Steel_Dark", segments=12)
    b.add_sandbag_wall((0.8, 5.75, 0.34), (4.6, 5.75, 0.34), tiers=3)

    b.finalize(root)


def build_power_plant(mats, root):
    """2x2 Modern Military Field Power Station (replaces the featureless white cooling tower)."""
    b = bl.MeshBuilder("MainBody", mats)

    # Heavy concrete foundation pad with containment berm, drainage grates & corner bollards.
    b.add_box((0.0, 0.0, 0.16), (10.4, 10.2, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((0.0, 0.0, 0.34), (9.8, 9.6, 0.06), "Concrete_Dark", bevel=0.02)
    for sx in (-4.85, 4.85):
        for sy in (-4.75, 4.75):
            b.add_cylinder((sx, sy, 0.68), 0.13, 0.13, 0.68, "Metal_Yellow", segments=10)

    # 1. Main Corrugated Turbine-Generator Hall (west half, X = -2.15, Y = -0.35).
    b.add_box((-2.15, -0.35, 1.10), (4.55, 8.1, 1.56), "Concrete_Base", bevel=0.06)
    b.add_box((-2.15, -0.35, 2.75), (4.48, 8.0, 1.85), "Corrugated_Grey", bevel=0.05)
    # Pitched industrial standing-seam steel roof with overhang & ridge ventilator.
    b.add_box((-2.15, -0.35, 3.82), (4.76, 8.35, 0.32), "Corrugated_Roof", bevel=0.05)
    b.add_box((-2.15, -0.35, 4.18), (1.35, 7.2, 0.42), "Steel_Dark", bevel=0.04)
    # Thin hollow team-colored fascia trim strip along hall cornice.
    b.add_trim_perimeter(-2.15, -0.35, 3.64, 4.82, 8.40, thick=0.14, height=0.14, mat_name="Team_Trim")
    # Exterior vertical structural ribs & intake louvers on turbine hall walls.
    for ry in (-3.6, -2.0, -0.35, 1.3, 2.95):
        b.add_box((-4.44, ry, 2.05), (0.24, 0.24, 3.38), "Steel_Dark", bevel=0.03)
        b.add_box((0.14, ry, 2.05), (0.22, 0.24, 3.38), "Steel_Dark", bevel=0.03)
    # Front (-Y) armored access door, control room windows, high-voltage warning signage.
    b.add_blast_door((-2.85, -4.40, 1.42), 1.55, 2.15, (0.0, -1.0, 0.0), "Metal_Drab")
    b.add_recessed_window((-1.05, -4.40, 2.45), 1.35, 0.72, (0.0, -1.0, 0.0), lit=True)
    b.add_signboard((-1.05, -4.40, 1.35), 1.05, 0.66, (0.0, -1.0, 0.0), "Sign_Hazard", "Sign_Red")
    # Caged maintenance ladder on west wall up to turbine hall roof.
    b.add_ladder((-4.52, -2.8, 0.35), (-4.52, -2.8, 3.95), (-1.0, 0.0, 0.0), cage=True)
    # Work floodlights & status beacon on hall.
    b.add_box((-2.15, -4.55, 3.32), (0.72, 0.24, 0.22), "Light_Work")
    b.add_box((0.25, -2.4, 3.32), (0.24, 0.62, 0.22), "Light_Work")
    b.add_cylinder((-0.15, -4.15, 4.18), 0.16, 0.16, 0.28, "Light_Active", segments=12)

    # 2. Twin Industrial Exhaust Stacks with Mufflers, Collars, Catwalk & Smoke Emitters (named silhouette feature).
    stacks_b = bl.MeshBuilder("ExhaustStacks", mats, origin=(-3.25, 1.55, 4.0))
    for idx, sy in enumerate((0.55, 2.55)):
        # Bold exhaust duct exiting turbine roof into muffler drum & tall stack readable at 40 m.
        stacks_b.add_cylinder((-3.25, sy, 4.65), 0.66, 0.64, 1.50, "Steel_Dark", segments=16)
        stacks_b.add_cylinder((-3.25, sy, 7.15), 0.54, 0.46, 3.85, "Rust_Stack", segments=16)
        # Reinforcing collar rings & top rain rim.
        for cz in (5.85, 7.35, 8.92):
            stacks_b.add_cylinder((-3.25, sy, cz), 0.62, 0.62, 0.16, "Steel_Dark", segments=16)
        stacks_b.add_cylinder((-3.25, sy, 9.08), 0.40, 0.40, 0.08, "Bore_Dark", segments=14)
        # Narrow hazard warning ring near stack top.
        stacks_b.add_cylinder((-3.25, sy, 8.25), 0.50, 0.49, 0.34, "Sign_Hazard", segments=16)
        bl.make_empty(f"StackEmit_{idx}", (-3.25, sy, 9.15), root)
    # Brace truss linking the twin stacks + aviation beacon on taller rear stack.
    stacks_b.add_strut((-3.25, 0.55, 7.35), (-3.25, 2.55, 7.35), 0.14, 0.16, "Steel_Dark")
    stacks_b.add_strut((-3.25, 0.55, 5.85), (-3.25, 2.55, 7.35), 0.09, 0.09, "Steel_Dark")
    stacks_b.add_cylinder((-3.25, 3.02, 8.92), 0.12, 0.12, 0.24, "Light_Beacon", segments=10)
    stacks_b.finalize(root)

    # 3. Forced-Draft Ribbed Cooling Cell Bank (northeast quadrant, X = +2.35, Y = +2.05)
    #    Two large circular top fan shrouds with spinning Fan_0 & Fan_1 readable from 40 m!
    b.add_box((2.35, 2.05, 1.52), (4.1, 4.4, 2.38), "Concrete_Blast", bevel=0.07)
    b.add_box((2.35, 2.05, 2.82), (4.26, 4.56, 0.22), "Steel_Dark", bevel=0.04)
    # Concrete structural cooling ribs & louvered intake bays on east side.
    for ky in (0.4, 1.5, 2.6, 3.7):
        b.add_box((4.42, ky, 1.52), (0.22, 0.22, 2.32), "Concrete_Curb", bevel=0.02)
    for ly in (0.95, 2.05, 3.15):
        b.add_box((4.42, ly, 1.15), (0.14, 0.85, 1.15), "Grate_Dark")
    # Twin cooling fan shrouds + spinning rotors (Fan_0, Fan_1) cleanly visible from above!
    for idx, fy in enumerate((1.05, 3.05)):
        b.add_cylinder((2.35, fy, 3.12), 0.98, 0.90, 0.44, "Metal_Grey", segments=18)
        b.add_cylinder((2.35, fy, 3.24), 0.78, 0.78, 0.24, "Bore_Dark", segments=16)
        for k in range(12):
            a0 = 2.0 * math.pi * k / 12.0
            a1 = 2.0 * math.pi * (k + 1) / 12.0
            p0 = (2.35 + math.cos(a0) * 0.88, fy + math.sin(a0) * 0.88, 3.38)
            p1 = (2.35 + math.cos(a1) * 0.88, fy + math.sin(a1) * 0.88, 3.38)
            b.add_strut(p0, p1, 0.10, 0.08, "Sign_Hazard")
        fan_b = bl.MeshBuilder(f"Fan_{idx}", mats, origin=(2.35, fy, 3.42))
        fan_b.add_fan_rotor(0.76, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
        fan_b.finalize(root)
    # Heavy flanged coolant piping connecting turbine hall to cooling bank.
    b.add_pipe_run([(0.05, 1.05, 2.2), (0.35, 1.05, 2.2), (0.35, 1.05, 1.6)], 0.16, "Rust_Pipe")
    b.add_pipe_run([(0.05, 3.05, 2.2), (0.35, 3.05, 2.2), (0.35, 3.05, 1.6)], 0.16, "Rust_Pipe")
    b.add_railing(
        [(0.35, -0.05, 2.94), (4.35, -0.05, 2.94), (4.35, 4.15, 2.94), (0.35, 4.15, 2.94)],
        height=0.80,
        mat_name="Metal_Yellow",
    )

    # 4. High-Voltage Step-Up Transformer Yard & Portal Busbar Gantry (southeast, X=+2.4, Y=-2.45).
    for tx in (1.45, 3.35):
        # Oil-cooled transformer tank + cooling radiator fin banks.
        b.add_box((tx, -2.15, 1.18), (1.15, 1.65, 1.62), "Metal_BlueGrey", bevel=0.04)
        for ry in (-2.65, -2.30, -1.95, -1.60):
            b.add_box((tx, ry, 1.15), (1.42, 0.10, 1.28), "Steel_Dark")
        # Cylindrical oil conservator tank on top.
        b.add_cylinder((tx, -2.15, 2.26), 0.24, 0.24, 1.15, "Metal_Grey", segments=12, rot_euler=(math.pi * 0.5, 0, 0))
        # Three angled porcelain HV bushing insulators per transformer.
        for iy in (-2.60, -2.15, -1.70):
            b.add_cylinder(
                (tx + 0.12, iy, 2.45), 0.09, 0.06, 0.85, "Insulator_Ceramic", segments=10, rot_euler=(0.0, 0.22, 0.0)
            )
            b.add_rod((tx + 0.22, iy, 2.85), (tx + 0.22, iy, 3.85), 0.025, "Rust_Heavy", segments=6)
    # Steel substation portal A-frame gantry + overhead HV busbars.
    for gx in (0.75, 4.15):
        b.add_ibeam((gx, -3.55, 0.35), (gx, -3.55, 4.25), 0.24, 0.26, 0.04, 0.04, "Steel_Galv")
        b.add_strut((gx, -3.55, 3.45), (gx, -4.15, 0.35), 0.10, 0.10, "Steel_Galv")
    b.add_ibeam((0.65, -3.55, 4.12), (4.25, -3.55, 4.12), 0.24, 0.28, 0.04, 0.04, "Steel_Galv")
    for by in (-2.60, -2.15, -1.70):
        b.add_rod((0.95, by, 3.85), (3.85, by, 3.85), 0.032, "Steel_Galv", segments=6)
    # Security perimeter fence enclosing the HV transformer yard + danger sign.
    b.add_fence_run((0.45, -4.45, 0.35), (4.55, -4.45, 0.35), height=1.55)
    b.add_fence_run((4.55, -4.45, 0.35), (4.55, -0.35, 0.35), height=1.55)
    b.add_signboard((2.50, -4.48, 1.15), 0.85, 0.52, (0.0, -1.0, 0.0), "Sign_Hazard", "Sign_Red")

    # 5. Horizontal Day-Fuel Tank on concrete saddles (rear northwest corner).
    b.add_cylinder((-2.2, 4.25, 1.15), 0.62, 0.62, 3.2, "Metal_Tan", segments=16, rot_euler=(0, math.pi * 0.5, 0))
    for sx in (-3.2, -1.2):
        b.add_box((sx, 4.25, 0.56), (0.34, 1.15, 0.48), "Concrete_Base", bevel=0.03)
    b.add_pipe_run([(-2.2, 3.65, 1.15), (-2.2, 3.65, 1.85), (-2.2, 3.55, 1.85)], 0.08, "Rust_Pipe")

    b.finalize(root)


def build_refinery(mats, root):
    """3x3 Military Crude Oil Refinery: distillation tower, storage tanks, offloading bay & flare."""
    b = bl.MeshBuilder("MainBody", mats)

    # Heavy concrete foundation pad + asphalt tanker offloading drive-lane along front (-Y).
    b.add_box((0.0, 0.0, 0.16), (14.0, 13.6, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((0.0, -4.45, 0.34), (12.8, 3.8, 0.06), "Asphalt_Pad", bevel=0.02)
    # Yellow lane guides & concrete bumper curbs for fuel tankers.
    for sy in (-6.15, -2.75):
        b.add_box((0.0, sy, 0.39), (11.6, 0.24, 0.08), "Sign_Hazard")
    for sx in (-6.6, 6.6):
        for sy in (-6.4, 6.4):
            b.add_cylinder((sx, sy, 0.72), 0.14, 0.14, 0.78, "Metal_Yellow", segments=10)

    # 1. Concrete Containment Dike Berm + Twin Heavy Crude Storage Tanks (named silhouette feature).
    berm_cx, berm_cy = -2.65, 2.35
    b.add_box((berm_cx, berm_cy - 3.6, 0.68), (7.6, 0.42, 0.76), "Concrete_Curb", bevel=0.04)
    b.add_box((berm_cx, berm_cy + 3.6, 0.68), (7.6, 0.42, 0.76), "Concrete_Curb", bevel=0.04)
    b.add_box((berm_cx - 3.65, berm_cy, 0.68), (0.42, 7.6, 0.76), "Concrete_Curb", bevel=0.04)
    b.add_box((berm_cx + 3.65, berm_cy, 0.68), (0.42, 7.6, 0.76), "Concrete_Curb", bevel=0.04)
    tanks_b = bl.MeshBuilder("StorageTanks", mats, origin=(berm_cx, berm_cy, 0.35))
    for tx in (-4.45, -0.85):
        # Ribbed steel storage tank + conical roof + thin team identification band near top!
        tanks_b.add_cylinder((tx, berm_cy, 2.45), 1.58, 1.58, 4.15, "Metal_Tank", segments=22)
        tanks_b.add_cylinder((tx, berm_cy, 4.78), 1.62, 0.25, 0.56, "Corrugated_Roof", segments=22)
        # Reinforcing ring stiffeners + thin team trim band.
        tanks_b.add_cylinder((tx, berm_cy, 1.45), 1.63, 1.63, 0.12, "Steel_Dark", segments=22)
        tanks_b.add_cylinder((tx, berm_cy, 3.05), 1.63, 1.63, 0.12, "Steel_Dark", segments=22)
        tanks_b.add_cylinder((tx, berm_cy, 4.22), 1.64, 1.64, 0.20, "Team_Trim", segments=22)
        # Top breather vents & hatch.
        tanks_b.add_cylinder((tx, berm_cy, 5.15), 0.28, 0.24, 0.32, "Steel_Dark", segments=12)
        tanks_b.add_ladder((tx, berm_cy - 1.62, 0.35), (tx, berm_cy - 1.62, 4.65), (0.0, -1.0, 0.0), cage=True)
    # Overhead catwalk bridging the two storage tanks.
    tanks_b.add_box((-2.65, berm_cy, 4.88), (4.4, 0.85, 0.12), "Grate_Dark")
    tanks_b.add_railing([(-4.65, berm_cy - 0.40, 4.94), (-0.65, berm_cy - 0.40, 4.94)], height=0.85)
    tanks_b.add_railing([(-4.65, berm_cy + 0.40, 4.94), (-0.65, berm_cy + 0.40, 4.94)], height=0.85)
    tanks_b.finalize(root)

    # 2. Fractional Distillation Column & Cracking Unit (named silhouette feature at 40 m).
    col_x, col_y = 3.25, 1.35
    col_b = bl.MeshBuilder("DistillationColumn", mats, origin=(col_x, col_y, 0.35))
    col_b.add_box((col_x, col_y, 0.72), (2.8, 2.8, 0.82), "Concrete_Base", bevel=0.06)
    col_b.add_cylinder((col_x, col_y, 3.85), 1.05, 1.05, 5.5, "Metal_Grey", segments=20)
    col_b.add_cylinder((col_x, col_y, 7.65), 0.82, 0.76, 2.4, "Metal_Tank", segments=18)
    col_b.add_sphere((col_x, col_y, 8.85), 0.76, "Metal_Tank", segments=18, rings=8)
    # Three circular maintenance platforms with railings around distillation column.
    for pz in (3.1, 5.4, 7.4):
        pr = 1.68 if pz < 6.0 else 1.45
        col_b.add_cylinder((col_x, col_y, pz), pr, pr, 0.14, "Grate_Dark", segments=16)
        ring_pts = [
            (col_x + math.cos(2 * math.pi * k / 12) * pr, col_y + math.sin(2 * math.pi * k / 12) * pr, pz + 0.08)
            for k in range(13)
        ]
        col_b.add_railing(ring_pts, height=0.82, post_spacing=1.0)
    col_b.add_ladder((col_x - 1.15, col_y - 0.9, 0.4), (col_x - 1.15, col_y - 0.9, 7.5), (-0.7, -0.7, 0.0), cage=True)
    col_b.add_cylinder((col_x, col_y, 9.76), 0.14, 0.12, 0.28, "Light_Beacon", segments=10)
    col_b.finalize(root)
    # Horizontal heat exchanger drums beside distillation column.
    for ez in (1.35, 2.45):
        b.add_cylinder((5.35, 0.95, ez), 0.46, 0.46, 2.9, "Rust_Pipe", segments=14, rot_euler=(math.pi * 0.5, 0, 0))
        b.add_box((5.35, 0.95, ez - 0.48), (0.95, 2.2, 0.16), "Steel_Dark")

    # 3. Complex Overhead Pipe Rack linking Tanks -> Distillation -> Offloading Gantry.
    for px in (1.15, 1.65):
        b.add_pipe_run(
            [(-0.85, 2.35, 1.85), (px, 2.35, 1.85), (px, 2.35, 3.65), (px, -2.55, 3.65), (px, -2.55, 1.65)],
            0.14,
            "Rust_Pipe" if px < 1.4 else "Steel_Galv",
        )
    b.add_pipe_run([(col_x, col_y, 6.2), (col_x - 1.6, col_y, 6.2), (1.65, 1.35, 3.65)], 0.15, "Rust_Pipe")
    # Pipe rack portal support frames.
    for ry in (-1.2, 0.8, 2.6):
        b.add_ibeam((0.85, ry, 0.35), (0.85, ry, 3.85), 0.20, 0.22, 0.03, 0.03, "Steel_Dark")
        b.add_ibeam((1.95, ry, 0.35), (1.95, ry, 3.85), 0.20, 0.22, 0.03, 0.03, "Steel_Dark")
        b.add_ibeam((0.80, ry, 3.45), (2.00, ry, 3.45), 0.22, 0.22, 0.03, 0.03, "Steel_Dark")

    # 4. Refinery Control & Pump House (front-west, X = -4.2, Y = -2.25).
    b.add_box((-4.2, -1.85, 1.65), (3.8, 2.9, 2.68), "Concrete_Base", bevel=0.06)
    b.add_box((-4.2, -1.85, 3.12), (4.05, 3.15, 0.26), "Corrugated_Roof", bevel=0.04)
    b.add_trim_perimeter(-4.2, -1.85, 3.24, 4.10, 3.20, thick=0.14, height=0.13, mat_name="Team_Roof_Stripe")
    b.add_recessed_window((-4.2, -3.32, 2.05), 1.85, 0.72, (0.0, -1.0, 0.0), lit=True)
    b.add_blast_door((-2.28, -1.85, 1.38), 1.25, 2.05, (1.0, 0.0, 0.0), "Metal_Drab")
    b.add_signboard((-5.5, -3.32, 1.45), 0.85, 0.56, (0.0, -1.0, 0.0), "Sign_Hazard", "Sign_Red")
    # Control house rooftop HVAC with spinning Fan_0.
    b.add_box((-4.2, -1.85, 3.66), (1.45, 1.20, 0.62), "Metal_Grey", bevel=0.04)
    fan_b = bl.MeshBuilder("Fan_0", mats, origin=(-4.2, -1.85, 4.04))
    fan_b.add_fan_rotor(0.36, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
    fan_b.finalize(root)

    # 5. Tanker Offloading Canopy & Pumping Gantry (front-east, X = +2.6, Y = -4.15).
    for gx in (0.4, 4.8):
        for gy in (-5.65, -2.65):
            b.add_ibeam((gx, gy, 0.35), (gx, gy, 4.05), 0.28, 0.30, 0.04, 0.04, "Steel_Dark")
    b.add_box((2.6, -4.15, 4.18), (5.2, 3.65, 0.34), "Corrugated_Roof", bevel=0.05)
    b.add_box((2.6, -5.98, 4.18), (5.24, 0.12, 0.14), "Team_Trim")
    b.add_box((2.6, -4.15, 3.94), (3.4, 1.2, 0.14), "Light_Bay")
    for lx in (0.9, 4.3):
        b.add_box((lx, -5.92, 3.85), (0.55, 0.22, 0.20), "Light_Work")
    # Pumping manifold island + articulated loading hoses.
    b.add_box((2.6, -2.95, 0.85), (3.2, 0.95, 1.02), "Concrete_Dark", bevel=0.04)
    for ax in (1.7, 2.6, 3.5):
        b.add_pipe_run([(ax, -2.95, 1.35), (ax, -2.95, 2.75), (ax, -3.75, 2.75), (ax, -3.75, 1.85)], 0.09, "Rust_Pipe")
    b.add_cylinder((4.8, -5.65, 4.55), 0.16, 0.16, 0.28, "Light_Active", segments=12)

    # 6. Guyed Flare Stack Derrick + Animated FlareFlame (rear-east corner, X = +5.35, Y = +5.05).
    fx, fy = 5.35, 5.05
    b.add_cylinder((fx - 1.15, fy, 1.05), 0.55, 0.55, 1.6, "Rust_Stack", segments=14, rot_euler=(0, math.pi * 0.5, 0))
    b.add_lattice_tower((fx, fy, 0.35), 1.35, 0.45, 8.8, levels=5, mat_name="Steel_Dark")
    b.add_cylinder((fx, fy, 5.25), 0.18, 0.15, 9.6, "Rust_Stack", segments=12)
    b.add_pipe_run([(col_x + 0.8, col_y + 0.8, 3.1), (fx - 1.15, fy, 3.1), (fx - 1.15, fy, 1.5)], 0.13, "Rust_Pipe")
    bl.make_empty("StackEmit_0", (fx, fy, 10.65), root)
    # Animated emissive flare flame cone at top of stack (hidden when unpowered!).
    flame_b = bl.MeshBuilder("FlareFlame", mats, origin=(fx, fy, 10.05))
    flame_b.add_cylinder((fx, fy, 10.48), 0.32, 0.02, 0.95, "Flare_Flame", segments=10)
    flame_b.add_cylinder((fx + 0.06, fy - 0.04, 10.75), 0.20, 0.02, 0.72, "Flare_Flame", segments=8)
    flame_b.finalize(root)

    b.finalize(root)


def build_barracks(mats, root):
    """2x2 Fortified FOB Military Barracks: armored billets, HESCO corners & animated muster bay."""
    b = bl.MeshBuilder("MainBody", mats)

    # Reinforced concrete compound pad + perimeter HESCO bastions & sandbag guard revetment.
    b.add_box((0.0, 0.0, 0.16), (10.6, 10.4, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((0.0, -3.15, 0.34), (7.6, 3.6, 0.06), "Asphalt_Pad", bevel=0.02)
    # Protective HESCO bastions flanking the compound front corners.
    for sx in (-4.45, 4.45):
        b.add_hesco((sx, -4.35, 0.96), (1.25, 1.15, 1.32))
        b.add_hesco((sx, -3.15, 0.96), (1.25, 1.15, 1.32))
    b.add_sandbag_wall((-3.55, -4.75, 0.34), (-1.95, -4.75, 0.34), tiers=3)
    b.add_sandbag_wall((1.95, -4.75, 0.34), (3.55, -4.75, 0.34), tiers=3)

    # 1. Main Armored Billeting & Ops Hall (rear & west-east L-complex, Y = +1.35).
    b.add_box((0.0, 1.55, 1.75), (9.4, 5.2, 2.88), "Concrete_Blast", bevel=0.08)
    b.add_box((0.0, 1.55, 2.32), (9.52, 5.05, 1.55), "Corrugated_Tan", bevel=0.04)
    # Heavy pitched military billet roof with central clerestory ridge monitor (distinct at 40 m!).
    b.add_box((0.0, 1.55, 3.34), (9.85, 5.65, 0.26), "Corrugated_Roof", bevel=0.05)
    b.add_box((0.0, 0.25, 3.88), (9.65, 3.05, 0.22), "Corrugated_Olive", rot_euler=(0.30, 0.0, 0.0), bevel=0.03)
    b.add_box((0.0, 2.85, 3.88), (9.65, 3.05, 0.22), "Corrugated_Olive", rot_euler=(-0.30, 0.0, 0.0), bevel=0.03)
    b.add_box((0.0, 1.55, 4.46), (8.6, 1.15, 0.42), "Steel_Dark", bevel=0.04)
    # Thin hollow team-colored fascia trim band along upper eave edge (no oversized roof blocks!).
    b.add_trim_perimeter(0.0, 1.55, 3.44, 9.90, 5.70, thick=0.14, height=0.13, mat_name="Team_Trim")
    # Structural wall pilasters along front and back of barracks.
    for rx in (-4.55, -2.4, 0.0, 2.4, 4.55):
        b.add_box((rx, 4.18, 1.75), (0.26, 0.22, 2.95), "Steel_Dark", bevel=0.03)
        b.add_box((rx, -1.08, 1.75), (0.26, 0.22, 2.95), "Steel_Dark", bevel=0.03)
    # Recessed armored billet windows with sun-visors on front & side walls.
    for wx in (-3.45, 3.45):
        b.add_recessed_window((wx, -1.08, 2.15), 1.45, 0.72, (0.0, -1.0, 0.0), lit=True)
    for wy in (0.4, 2.7):
        b.add_recessed_window((-4.72, wy, 2.15), 1.35, 0.68, (-1.0, 0.0, 0.0), lit=True)
        b.add_recessed_window((4.72, wy, 2.15), 1.35, 0.68, (1.0, 0.0, 0.0), lit=True)

    # 2. Covered Troop Muster & Gear Bay (center-front, X = 0.0, Y = -2.05) with animated Door_L/R!
    # Deep dark recessed bay interior + glowing production bay light inside.
    b.add_box((0.0, -0.78, 1.48), (3.4, 0.45, 2.30), "Bore_Dark")
    b.add_box((0.0, -0.95, 2.42), (2.4, 0.35, 0.18), "Light_Bay")
    # Steel portal frame & bold projecting troop-muster canopy awning (named silhouette feature).
    canopy_b = bl.MeshBuilder("MusterCanopy", mats, origin=(0.0, -2.55, 3.15))
    for px in (-2.05, 2.05):
        canopy_b.add_ibeam((px, -1.25, 0.35), (px, -1.25, 3.10), 0.28, 0.30, 0.04, 0.04, "Steel_Dark")
        canopy_b.add_ibeam((px, -3.85, 0.35), (px, -3.85, 2.95), 0.24, 0.26, 0.04, 0.04, "Steel_Dark")
    canopy_b.add_box((0.0, -2.55, 3.16), (4.85, 3.15, 0.26), "Corrugated_Tan", rot_euler=(0.08, 0.0, 0.0), bevel=0.04)
    canopy_b.add_box((0.0, -4.10, 3.04), (4.88, 0.12, 0.18), "Sign_Hazard")
    canopy_b.add_box((0.0, -4.12, 2.78), (0.85, 0.22, 0.18), "Light_Work")
    canopy_b.add_cylinder((2.15, -3.95, 3.38), 0.15, 0.15, 0.26, "Light_Active", segments=12)
    canopy_b.finalize(root)
    # Signage flanking muster entrance.
    b.add_signboard((-2.75, -1.10, 1.35), 0.92, 0.58, (0.0, -1.0, 0.0), "Sign_White", "Sign_Hazard")
    b.add_signboard((2.75, -1.10, 1.35), 0.92, 0.58, (0.0, -1.0, 0.0), "Sign_White", "Sign_Red")

    # Animated sliding blast doors (Door_L slides -X, Door_R slides +X when training!).
    for name, sx in (("Door_L", -0.82), ("Door_R", 0.82)):
        db = bl.MeshBuilder(name, mats, origin=(sx, -1.16, 1.48))
        db.add_box((sx, -1.16, 1.48), (1.58, 0.18, 2.28), "Metal_Olive", bevel=0.03)
        for rz in (0.82, 1.48, 2.14):
            db.add_box((sx, -1.26, rz), (1.42, 0.06, 0.12), "Steel_Dark")
        db.add_box((sx, -1.27, 1.48), (0.24, 0.05, 0.62), "Sign_Hazard")
        db.finalize(root)

    # 3. Rooftop Equipment: HVAC Chiller + spinning Fan_0, Prominent Elevated WaterTower, CommsMast.
    b.add_box((-2.75, 1.55, 4.15), (2.25, 1.75, 0.92), "Metal_Grey", bevel=0.05)
    b.add_cylinder((-2.75, 1.55, 4.68), 0.56, 0.58, 0.16, "Steel_Dark", segments=16)
    fan_b = bl.MeshBuilder("Fan_0", mats, origin=(-2.75, 1.55, 4.72))
    fan_b.add_fan_rotor(0.48, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
    fan_b.finalize(root)
    # Prominent elevated cylindrical FOB water tower on steel legs (readable silhouette at 40 m!).
    wt_b = bl.MeshBuilder("WaterTower", mats, origin=(3.05, 1.55, 3.55))
    for lx in (2.20, 3.90):
        for ly in (0.70, 2.40):
            wt_b.add_strut((lx, ly, 3.50), (lx, ly, 4.95), 0.14, 0.14, "Steel_Dark")
    wt_b.add_cylinder((3.05, 1.55, 5.68), 1.15, 1.15, 1.52, "Metal_Tank", segments=18)
    wt_b.add_cylinder((3.05, 1.55, 6.56), 1.20, 0.24, 0.34, "Corrugated_Roof", segments=18)
    wt_b.add_cylinder((3.05, 1.55, 5.25), 1.18, 1.18, 0.10, "Steel_Dark", segments=18)
    wt_b.add_pipe_run([(3.05, 2.75, 4.95), (3.05, 4.30, 4.95), (3.05, 4.30, 0.45)], 0.10, "Rust_Pipe")
    wt_b.finalize(root)
    # Tall tactical comms lattice mast + dual whip antennae + dish (named silhouette feature).
    cm_b = bl.MeshBuilder("CommsMast", mats, origin=(0.25, 2.75, 3.55))
    cm_b.add_lattice_tower((0.25, 2.75, 3.55), 0.95, 0.42, 3.35, levels=3, mat_name="Steel_Galv")
    cm_b.add_parabolic_dish((0.25, 2.30, 5.95), 0.62, 0.24, rot_euler=(0.0, 0.0, math.pi), dish_mat="Metal_White")
    cm_b.add_rod((0.25, 2.75, 6.90), (0.25, 2.75, 7.65), 0.04, "Steel_Galv", segments=8)
    cm_b.add_cylinder((0.25, 2.75, 7.72), 0.12, 0.11, 0.22, "Light_Beacon", segments=10)
    cm_b.finalize(root)
    # External roof ladder on rear wall + ammo/gear crate stacks under side eaves.
    b.add_ladder((-1.4, 4.25, 0.35), (-1.4, 4.25, 3.55), (0.0, 1.0, 0.0), cage=True)
    for cx, cy, cz in ((-3.4, -2.5, 0.72), (-3.4, -2.5, 1.38), (3.35, -2.4, 0.72)):
        b.add_box((cx, cy, cz), (1.15, 0.85, 0.64), "Metal_Olive", bevel=0.04)
    # Perimeter floodlights.
    for fx in (-4.4, 4.4):
        b.add_box((fx, -1.18, 3.12), (0.48, 0.22, 0.20), "Light_Work")

    b.finalize(root)


def build_war_factory(mats, root):
    """3x3 Armored Vehicle Assembly Hangar: ribbed blast arch, animated doors & crane, stacks."""
    b = bl.MeshBuilder("MainBody", mats)

    # Reinforced concrete apron & textured asphalt vehicle rollout lane (-Y front).
    b.add_box((0.0, 0.0, 0.16), (14.4, 14.4, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((-0.6, -4.95, 0.34), (7.8, 4.1, 0.06), "Asphalt_Pad", bevel=0.02)
    for sx in (-4.55, 3.35):
        b.add_box((sx, -4.95, 0.40), (0.38, 3.9, 0.18), "Sign_Hazard", bevel=0.03)
    b.add_box((-0.6, -3.15, 0.38), (7.4, 0.48, 0.04), "Grate_Dark")
    for sx in (-6.85, 6.85):
        for sy in (-6.85, 6.85):
            b.add_cylinder((sx, sy, 0.72), 0.14, 0.14, 0.78, "Metal_Yellow", segments=10)

    # 1. Hardened Ribbed Blast-Concrete & Corrugated Steel Vehicle Assembly Hangar (X = -0.6).
    hx = -0.6
    # Base corrugated shell arch (shifted to hx via helper offset boxes + arch).
    # Build arch centered at X = 0 then offset? Better: center hangar at X = -0.55 by building
    # its own MeshBuilder at origin (-0.55, 0, 0) or just centering the hangar at X = -0.6!
    hangar = bl.MeshBuilder("HangarShell", mats, origin=(0.0, 0.0, 0.0))
    hangar.add_arch_segment(
        y_center=1.95,
        length=9.8,
        radius_x=5.25,
        radius_z=4.75,
        z_base=0.32,
        thickness=0.58,
        mat_name="Corrugated_Tan",
        steps=18,
        x_center=hx,
    )
    for ry in (-2.75, -0.85, 1.05, 2.95, 4.85, 6.65):
        hangar.add_arch_segment(
            y_center=ry,
            length=0.54,
            radius_x=5.58,
            radius_z=5.06,
            z_base=0.32,
            thickness=0.50,
            mat_name="Concrete_Blast",
            steps=18,
            x_center=hx,
        )
        for sx in (-5.35, 5.35):
            hangar.add_box((hx + sx, ry, 1.38), (0.95, 0.68, 2.18), "Concrete_Base", bevel=0.05)
    # Rear concrete bulkhead wall + service blast door (+Y = 6.65).
    hangar.add_arch_segment(
        y_center=6.65,
        length=0.52,
        radius_x=5.12,
        radius_z=4.60,
        z_base=0.32,
        thickness=5.0,
        mat_name="Concrete_Dark",
        steps=18,
        x_center=hx,
    )
    hangar.add_blast_door((hx, 6.92, 1.55), 3.1, 2.35, (0.0, 1.0, 0.0), "Metal_Drab")
    hangar.add_ladder((hx - 2.65, 6.96, 0.35), (hx - 2.65, 6.96, 5.45), (0.0, 1.0, 0.0), cage=True)
    # Thin team-colored tactical roof ridge stripe & front portal trim band (NOT whole roof!).
    hangar.add_box((hx, 1.95, 5.42), (0.44, 8.6, 0.12), "Team_Roof_Stripe", bevel=0.02)
    hangar.finalize(root)

    # Front armored portal frame (-Y = -2.95) & deep recessed interior bay.
    b.add_box((hx, -1.95, 2.15), (7.6, 0.55, 3.65), "Bore_Dark")
    b.add_box((hx, -2.45, 3.65), (5.8, 0.95, 0.22), "Light_Bay")
    b.add_box((hx, -3.05, 4.18), (8.8, 0.72, 0.88), "Steel_Dark", bevel=0.05)
    b.add_box((hx, -3.44, 4.42), (8.4, 0.12, 0.16), "Team_Trim")
    b.add_box((hx, -3.44, 3.92), (7.8, 0.16, 0.24), "Sign_Hazard")
    for sx in (-4.45, 4.45):
        b.add_box((hx + sx, -3.05, 2.18), (0.98, 0.92, 3.85), "Concrete_Base", bevel=0.05)
    b.add_signboard((hx - 4.45, -3.54, 2.45), 0.78, 0.58, (0.0, -1.0, 0.0), "Sign_White", "Sign_Hazard")
    b.add_signboard((hx + 4.45, -3.54, 2.45), 0.78, 0.58, (0.0, -1.0, 0.0), "Sign_White", "Sign_Red")
    for sx in (-3.45, 3.45):
        b.add_box((hx + sx, -3.48, 4.22), (0.72, 0.26, 0.26), "Light_Work")
    b.add_cylinder((hx, -3.32, 4.82), 0.18, 0.18, 0.28, "Light_Active", segments=12)

    # Animated Heavy Sliding Armored Blast Doors (Door_L slides -X, Door_R slides +X when producing!).
    for name, off_x in (("Door_L", -1.82), ("Door_R", 1.82)):
        db = bl.MeshBuilder(name, mats, origin=(hx + off_x, -2.85, 2.02))
        db.add_box((hx + off_x, -2.85, 2.02), (3.55, 0.34, 3.42), "Metal_Drab", bevel=0.04)
        for rz in (0.92, 1.98, 3.04):
            db.add_box((hx + off_x, -3.04, rz), (3.32, 0.08, 0.16), "Steel_Dark")
        db.add_box((hx + off_x, -3.05, 0.52), (3.36, 0.06, 0.22), "Sign_Hazard")
        db.finalize(root)

    # Animated Interior/Exterior Protruding Overhead Assembly Crane (CraneBridge translates along Y).
    cb = bl.MeshBuilder("CraneBridge", mats, origin=(hx, -2.4, 3.56))
    cb.add_ibeam((hx, -4.45, 3.56), (hx, -0.85, 3.56), 0.38, 0.42, 0.05, 0.06, "Steel_Dark")
    cb.add_box((hx, -3.65, 3.22), (0.85, 0.85, 0.38), "Steel_Dark", bevel=0.03)
    cb.add_box((hx, -3.65, 2.86), (0.42, 0.28, 0.32), "Sign_Hazard")
    cb.finalize(root)

    # 2. Rooftop Turbine Exhaust Ventilators with spinning Fan_0 & Fan_1 + red beacons.
    for idx, vy in enumerate((0.25, 3.75)):
        b.add_box((hx, vy, 5.42), (1.55, 1.45, 0.56), "Steel_Dark", bevel=0.04)
        b.add_cylinder((hx, vy, 5.88), 0.58, 0.54, 0.42, "Metal_Grey", segments=16)
        fan_b = bl.MeshBuilder(f"Fan_{idx}", mats, origin=(hx, vy, 6.02))
        fan_b.add_fan_rotor(0.46, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
        fan_b.finalize(root)
    for sy in (-2.75, 6.65):
        b.add_cylinder((hx, sy, 5.65), 0.14, 0.12, 0.24, "Light_Beacon", segments=10)

    # 3. East Fabrication & Foundry Annex (X = +5.65) with Twin Rusted Stacks (named FoundryStacks).
    b.add_box((5.65, 1.95, 1.65), (2.8, 9.2, 2.75), "Corrugated_Olive", bevel=0.06)
    b.add_box((5.65, 1.95, 3.14), (3.0, 9.4, 0.24), "Steel_Dark", bevel=0.04)
    for wy in (-1.0, 1.7, 4.4):
        b.add_recessed_window((7.06, wy, 2.08), 1.45, 0.70, (1.0, 0.0, 0.0), lit=True)
    fs_b = bl.MeshBuilder("FoundryStacks", mats, origin=(5.85, 4.55, 3.25))
    for idx, ey in enumerate((3.85, 5.25)):
        fs_b.add_cylinder((5.85, ey, 4.85), 0.36, 0.32, 3.25, "Rust_Stack", segments=14)
        fs_b.add_cylinder((5.85, ey, 6.45), 0.42, 0.42, 0.18, "Steel_Dark", segments=14)
        fs_b.add_cylinder((5.85, ey, 5.95), 0.35, 0.34, 0.30, "Sign_Hazard", segments=14)
        bl.make_empty(f"StackEmit_{idx}", (5.85, ey, 6.58), root)
    # Dust-collector cyclone & exhaust ducting on annex roof.
    fs_b.add_cylinder((5.65, 0.55, 4.25), 0.72, 0.72, 1.45, "Metal_Grey", segments=14)
    fs_b.add_cylinder((5.65, 0.55, 3.25), 0.72, 0.22, 0.85, "Metal_Grey", segments=14)
    fs_b.add_pipe_run([(5.65, 0.55, 4.95), (5.65, 3.85, 4.95)], 0.18, "Rust_Pipe")
    fs_b.finalize(root)

    # 4. West Maintenance Yard: jib crane, spare armored crates & rack.
    b.add_cylinder((-6.35, -1.85, 2.25), 0.22, 0.24, 3.85, "Steel_Dark", segments=12)
    b.add_ibeam((-6.35, -1.85, 4.02), (-4.65, -3.15, 4.02), 0.24, 0.30, 0.04, 0.04, "Metal_Drab")
    b.add_box((-6.25, 2.4, 0.95), (1.35, 2.8, 1.25), "Metal_Olive", bevel=0.05)
    b.add_box((-6.25, 5.05, 0.82), (1.25, 1.65, 0.98), "Metal_Drab", bevel=0.04)

    b.finalize(root)


def main():
    results = []
    results.append(bl.build_and_export("construction_yard", build_construction_yard, 0.46))
    results.append(bl.build_and_export("power_plant", build_power_plant, 0.46))
    results.append(bl.build_and_export("refinery", build_refinery, 0.46))
    results.append(bl.build_and_export("barracks", build_barracks, 0.46))
    results.append(bl.build_and_export("war_factory", build_war_factory, 0.46))
    print("SUMMARY_PRIORITY:", json.dumps(results))


if __name__ == "__main__":
    main()
