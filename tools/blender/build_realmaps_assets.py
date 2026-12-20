#!/usr/bin/env python3
"""Headless Blender 5.3 builder for modular road bridge & real-place map props.

Builds original CC0 architectural/industrial assets using building_lib.py with
baked COLOR_0 (AO/wear/height) for BuildingMaterials PBR + parametric LOD1:
  - Modular road bridge: bridge_deck, bridge_pier, bridge_abutment
  - Oil Terminal props:  oil_tank_large, oil_pipeline, terminal_pier
  - Airbase props:       airbase_shelter, airbase_tower
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
import building_lib as bl

PROPS_DIR = bl.ROOT / "assets" / "models" / "props"

DECK_TOP = 1.12
DECK_SLAB_BOT = 0.80
GIRDER_BOT = 0.44
BRIDGE_W = 10.0
DECK_LEN = 4.0
RAMP_LEN = 4.2


def add_wedge(mb, x0, x1, y0, y1, z_b0, z_t0, z_b1, z_t1, mat_name):
    """Adds a sloped prism along Blender Y (y0 -> y1) with per-end Z bottom/top."""
    midx = mb.mat_idx(mat_name)
    pts = [
        Vector((x0, y0, z_b0)),
        Vector((x1, y0, z_b0)),
        Vector((x1, y0, z_t0)),
        Vector((x0, y0, z_t0)),
        Vector((x0, y1, z_b1)),
        Vector((x1, y1, z_b1)),
        Vector((x1, y1, z_t1)),
        Vector((x0, y1, z_t1)),
    ]
    vs = [mb.bm.verts.new(p - mb.origin) for p in pts]
    faces = [
        (vs[0], vs[3], vs[2], vs[1]),
        (vs[4], vs[5], vs[6], vs[7]),
        (vs[0], vs[1], vs[5], vs[4]),
        (vs[3], vs[7], vs[6], vs[2]),
        (vs[0], vs[4], vs[7], vs[3]),
        (vs[1], vs[2], vs[6], vs[5]),
    ]
    for fverts in faces:
        try:
            f = mb.bm.faces.new(fverts)
            f.material_index = midx
            f.smooth = False
        except ValueError:
            pass


def build_bridge_deck(mats, root):
    """4 m modular span of a 10 m wide military/highway concrete girder bridge."""
    mb = bl.MeshBuilder("BridgeDeck", mats)
    hw = BRIDGE_W * 0.5
    hl = DECK_LEN * 0.5
    road_w = BRIDGE_W - 1.24

    # Precast concrete deck slab + asphalt wearing surface.
    mb.add_box(
        (0.0, 0.0, (DECK_SLAB_BOT + DECK_TOP - 0.08) * 0.5),
        (BRIDGE_W + 0.36, DECK_LEN, (DECK_TOP - 0.08) - DECK_SLAB_BOT),
        "Concrete_Slab",
        bevel=0.025,
    )
    mb.add_box(
        (0.0, 0.0, DECK_TOP - 0.04),
        (road_w, DECK_LEN, 0.08),
        "Asphalt_Road",
    )

    # Four longitudinal precast concrete I-girders + cross diaphragms beneath deck.
    girder_h = DECK_SLAB_BOT - GIRDER_BOT
    girder_z = (DECK_SLAB_BOT + GIRDER_BOT) * 0.5
    for gx in (-3.8, -1.3, 1.3, 3.8):
        mb.add_box((gx, 0.0, girder_z), (0.36, DECK_LEN, girder_h), "Concrete_Dark", bevel=0.02)
        if not bl.LOD_MODE:
            mb.add_box(
                (gx, 0.0, GIRDER_BOT + 0.05),
                (0.56, DECK_LEN, 0.10),
                "Concrete_Base",
                bevel=0.015,
            )
    for dy in (-1.35, 1.35):
        mb.add_box((0.0, dy, girder_z + 0.02), (BRIDGE_W - 1.2, 0.22, girder_h * 0.78), "Concrete_Dark")

    # Steel expansion joint strips at module ends + painted road markings.
    for ey in (-hl + 0.03, hl - 0.03):
        mb.add_box((0.0, ey, DECK_TOP + 0.004), (road_w, 0.06, 0.012), "Steel_Dark")
    for side in (-1.0, 1.0):
        mb.add_box((side * (road_w * 0.5 - 0.28), 0.0, DECK_TOP + 0.006), (0.14, DECK_LEN - 0.12, 0.015), "Sign_White")
    mb.add_box((0.0, -0.95, DECK_TOP + 0.006), (0.18, 1.35, 0.015), "Sign_Hazard")
    mb.add_box((0.0, 0.95, DECK_TOP + 0.006), (0.18, 1.35, 0.015), "Sign_Hazard")

    # Stepped concrete curbs, sidewalk coping, scuppers, and steel W-beam guardrails.
    for side in (-1.0, 1.0):
        cx = side * (hw - 0.24)
        mb.add_box((cx, 0.0, DECK_TOP + 0.14), (0.64, DECK_LEN, 0.28), "Concrete_Curb", bevel=0.03)
        mb.add_box((cx + side * 0.12, 0.0, DECK_TOP + 0.34), (0.42, DECK_LEN, 0.14), "Concrete_Base", bevel=0.025)
        # Exterior fascia parapet lip.
        mb.add_box((side * (hw + 0.16), 0.0, DECK_SLAB_BOT + 0.20), (0.18, DECK_LEN, 0.52), "Concrete_Base", bevel=0.02)
        if not bl.LOD_MODE:
            # Recessed gutter drainage grates & underside utility pipe.
            for gy in (-1.0, 1.0):
                mb.add_box((side * (road_w * 0.5 - 0.14), gy, DECK_TOP + 0.005), (0.24, 0.42, 0.02), "Grate_Dark")
            mb.add_rod(
                (side * (hw - 0.55), -hl, DECK_SLAB_BOT - 0.08),
                (side * (hw - 0.55), hl, DECK_SLAB_BOT - 0.08),
                0.055,
                "Rust_Pipe",
                segments=8,
            )

        # Heavy steel guardrail posts + double horizontal rails.
        rx = side * (hw - 0.06)
        rail_base = DECK_TOP + 0.41
        post_ys = (-1.33, 1.33) if bl.LOD_MODE else (-1.5, -0.5, 0.5, 1.5)
        for py in post_ys:
            mb.add_box((rx, py, rail_base + 0.38), (0.11, 0.11, 0.76), "Steel_Dark", bevel=0.01)
            if not bl.LOD_MODE:
                mb.add_box((rx, py, rail_base + 0.02), (0.22, 0.22, 0.04), "Steel_Dark")
                mb.add_box((rx - side * 0.065, py, rail_base + 0.50), (0.02, 0.08, 0.12), "Sign_Hazard")
        # Lower W-beam vehicular rail + top safety handrail.
        mb.add_box((rx - side * 0.05, 0.0, rail_base + 0.34), (0.09, DECK_LEN, 0.18), "Steel_Galv", bevel=0.012)
        mb.add_box((rx, 0.0, rail_base + 0.74), (0.08, DECK_LEN, 0.08), "Steel_Galv", bevel=0.01)

    mb.finalize(root)


def build_bridge_pier(mats, root):
    """Concrete hammerhead river pier with proud cutwater noses descending into water."""
    mb = bl.MeshBuilder("BridgePier", mats)
    # Full-width concrete pier cap beam extending slightly past deck fascia.
    mb.add_box((0.0, 0.0, 0.30), (BRIDGE_W + 1.05, 0.96, 0.30), "Concrete_Base", bevel=0.03)
    # Elastomeric steel bearing pads under each girder.
    for gx in (-3.8, -1.3, 1.3, 3.8):
        mb.add_box((gx, 0.0, 0.46), (0.58, 0.56, 0.07), "Steel_Dark")

    # Interior river columns + exterior proud concrete cutwater piers visible from 40 m & 6 m.
    for px in (-4.95, -2.0, 2.0, 4.95):
        w_col = 1.25 if abs(px) > 3.5 else 0.95
        mb.add_box((px, 0.0, -0.22), (w_col, 1.02, 0.96), "Concrete_Base", bevel=0.04)
        mb.add_box((px, 0.0, 0.02), (w_col + 0.18, 1.18, 0.24), "Concrete_Dark", bevel=0.03)
    # Prominent upstream/downstream triangular concrete cutwater noses projecting into river.
    for side in (-1.0, 1.0):
        nx = side * 5.65
        mb.add_box(
            (nx, 0.0, -0.14),
            (0.86, 0.86, 0.88),
            "Concrete_Blast",
            rot_euler=(0.0, 0.0, math.pi * 0.25),
            bevel=0.03,
        )
        mb.add_box(
            (nx, 0.0, 0.02),
            (0.98, 0.98, 0.24),
            "Concrete_Dark",
            rot_euler=(0.0, 0.0, math.pi * 0.25),
            bevel=0.02,
        )
        # Sloped concrete ice-breaker cap on top of cutwater nose.
        mb.add_box(
            (nx - side * 0.14, 0.0, 0.36),
            (0.68, 0.68, 0.18),
            "Concrete_Curb",
            rot_euler=(0.0, 0.0, math.pi * 0.25),
            bevel=0.02,
        )
    # Submerged tie beam connecting river columns.
    mb.add_box((0.0, 0.0, -0.25), (9.8, 0.62, 0.44), "Concrete_Dark")
    mb.finalize(root)


def build_bridge_abutment(mats, root):
    """Sloped bank approach ramp + concrete abutment headwall and flared wing walls.

    Blender Y=0 connects flush to the bridge deck (Z=DECK_TOP); Blender Y=-RAMP_LEN
    meets the riverbank ground cleanly at Z=0.0.
    """
    mb = bl.MeshBuilder("BridgeAbutment", mats)
    hw = BRIDGE_W * 0.5
    road_w = BRIDGE_W - 1.24

    # Heavy concrete abutment bridge-seat headwall embedded into riverbank.
    mb.add_box((0.0, -0.28, 0.18), (BRIDGE_W + 0.72, 0.72, 1.38), "Concrete_Dark", bevel=0.03)
    # Sloped structural concrete ramp core + asphalt approach surface.
    add_wedge(mb, -hw - 0.16, hw + 0.16, 0.0, -RAMP_LEN, -0.25, DECK_TOP - 0.06, -0.25, -0.02, "Concrete_Slab")
    add_wedge(
        mb,
        -road_w * 0.5,
        road_w * 0.5,
        0.0,
        -RAMP_LEN,
        DECK_TOP - 0.08,
        DECK_TOP,
        -0.04,
        0.02,
        "Asphalt_Road",
    )

    # Sloped road edge lines and center dash on ramp.
    for side in (-1.0, 1.0):
        ex = side * (road_w * 0.5 - 0.28)
        add_wedge(
            mb,
            ex - 0.07,
            ex + 0.07,
            -0.06,
            -RAMP_LEN + 0.25,
            DECK_TOP - 0.01,
            DECK_TOP + 0.008,
            0.03,
            0.055,
            "Sign_White",
        )
    add_wedge(
        mb,
        -0.09,
        0.09,
        -0.55,
        -2.25,
        DECK_TOP * 0.85,
        DECK_TOP * 0.88 + 0.01,
        DECK_TOP * 0.45,
        DECK_TOP * 0.48 + 0.01,
        "Sign_Hazard",
    )

    # Sloped curbs, flared concrete retaining wing walls, seamless guardrails, and hazard bollards.
    rail_base = DECK_TOP + 0.41
    for side in (-1.0, 1.0):
        cx0 = side * (hw - 0.56)
        cx1 = side * (hw + 0.18)
        lo_x, hi_x = min(cx0, cx1), max(cx0, cx1)
        add_wedge(mb, lo_x, hi_x, 0.0, -RAMP_LEN, 0.0, DECK_TOP + 0.41, -0.10, 0.16, "Concrete_Curb")
        # Flared concrete retaining wing walls angling outward into the bank.
        w_ang = side * 0.26
        mb.add_box(
            (side * (hw + 0.62), -RAMP_LEN * 0.44, 0.26),
            (0.48, RAMP_LEN * 0.84, 1.12),
            "Concrete_Blast",
            rot_euler=(0.0, 0.0, w_ang),
            bevel=0.03,
        )
        # Sloped approach steel guardrail starting at exact deck rail height & X (zero seam).
        rx = side * (hw - 0.06)
        w_hi = Vector((rx - side * 0.05, 0.04, rail_base + 0.34))
        w_lo = Vector((rx + side * 0.36, -RAMP_LEN + 0.22, 0.56))
        t_hi = Vector((rx, 0.04, rail_base + 0.74))
        t_lo = Vector((rx + side * 0.40, -RAMP_LEN + 0.22, 0.94))
        mb.add_strut(w_hi, w_lo, 0.09, 0.18, "Steel_Galv")
        mb.add_strut(t_hi, t_lo, 0.08, 0.08, "Steel_Galv")
        for frac in (0.14, 0.48, 0.82):
            wp = w_hi.lerp(w_lo, frac)
            tp = t_hi.lerp(t_lo, frac)
            mb.add_strut(Vector((tp.x, tp.y, wp.z - 0.42)), tp, 0.10, 0.10, "Steel_Dark")
        # Black/yellow hazard chevron bollard at entrance corner.
        bx = rx + side * 0.44
        by = -RAMP_LEN + 0.18
        mb.add_box((bx, by, 0.50), (0.26, 0.26, 1.00), "Steel_Dark", bevel=0.02)
        mb.add_box((bx, by, 0.80), (0.28, 0.28, 0.26), "Sign_Hazard")

    mb.finalize(root)


def build_oil_tank_large(mats, root):
    """Coastal terminal bulk crude storage tank (8 m x 8 m concrete bund, 5.2 m tall)."""
    mb = bl.MeshBuilder("OilTankLarge", mats)
    # Concrete foundation pad + octagonal containment bund wall.
    mb.add_box((0.0, 0.0, 0.10), (7.8, 7.8, 0.20), "Concrete_Slab", bevel=0.03)
    for side in (-1.0, 1.0):
        mb.add_box((0.0, side * 3.72, 0.52), (7.6, 0.34, 0.72), "Concrete_Blast", bevel=0.025)
        mb.add_box((side * 3.72, 0.0, 0.52), (0.34, 7.2, 0.72), "Concrete_Blast", bevel=0.025)

    # Cylindrical weathered steel bulk storage tank with floating/domed roof.
    r = 3.05
    h = 4.35
    mb.add_cylinder((0.0, 0.0, 0.20 + h * 0.5), r, r, h, "Metal_White", segments=24, smooth=True)
    # Horizontal welded seam stiffener rings.
    for rz in (1.45, 2.95, 4.48):
        mb.add_cylinder((0.0, 0.0, rz), r + 0.07, r + 0.07, 0.10, "Metal_Grey", segments=24, smooth=True)
    # Shallow conical roof + central breather vent dome.
    mb.add_cylinder((0.0, 0.0, 4.78), r + 0.04, 0.45, 0.48, "Metal_Tank", segments=24, smooth=True)
    mb.add_cylinder((0.0, 0.0, 5.10), 0.45, 0.38, 0.26, "Steel_Dark", segments=14, smooth=True)

    # Rooftop safety handrail around perimeter + exterior access ladder + manifold pipe.
    ring_pts = []
    n_rail = 8 if bl.LOD_MODE else 14
    for i in range(n_rail + 1):
        ang = (i / float(n_rail)) * math.tau
        ring_pts.append((math.cos(ang) * (r - 0.15), math.sin(ang) * (r - 0.15), 4.56))
    mb.add_railing(ring_pts, height=0.82, mat_name="Metal_Yellow", post_spacing=1.8)
    mb.add_ladder((r + 0.14, 0.0, 0.20), (r + 0.14, 0.0, 4.62), (1.0, 0.0, 0.0), cage=True)
    # Hazard band & discharge manifold pipe exiting bund.
    mb.add_box((-r - 0.02, 0.0, 2.2), (0.08, 1.3, 0.42), "Sign_Red")
    mb.add_pipe_run(
        [(-r + 0.1, 0.55, 0.72), (-3.85, 0.55, 0.72), (-3.85, 0.55, 1.15)],
        0.16,
        mat_name="Rust_Pipe",
    )
    mb.add_pipe_run(
        [(-r + 0.1, -0.55, 0.72), (-3.85, -0.55, 0.72), (-3.85, -0.55, 1.15)],
        0.16,
        mat_name="Steel_Galv",
    )
    mb.finalize(root)


def build_oil_pipeline(mats, root):
    """8 m modular industrial steel crude pipeline rack on concrete trestles."""
    mb = bl.MeshBuilder("OilPipeline", mats)
    hl = 4.0
    # Three concrete-footed steel H-frame pipe trestle bents.
    for px in (-3.2, 0.0, 3.2):
        mb.add_box((px, 0.0, 0.18), (0.48, 1.75, 0.36), "Concrete_Base", bevel=0.02)
        for py in (-0.68, 0.68):
            mb.add_box((px, py, 0.72), (0.14, 0.14, 0.92), "Steel_Dark")
        mb.add_box((px, 0.0, 1.14), (0.18, 1.62, 0.14), "Steel_Dark")

    # Triple flanged crude-oil transfer pipes along X.
    pipe_specs = [
        (-0.46, 1.38, 0.17, "Rust_Pipe"),
        (0.00, 1.42, 0.21, "Metal_Tank"),
        (0.46, 1.38, 0.17, "Steel_Galv"),
    ]
    for py, pz, pr, pmat in pipe_specs:
        mb.add_pipe_run([(-hl, py, pz), (0.0, py, pz), (hl, py, pz)], pr, mat_name=pmat)
    if not bl.LOD_MODE:
        # Center pressure valve & yellow isolation gate wheel.
        mb.add_cylinder((0.0, 0.0, 1.72), 0.10, 0.10, 0.34, "Steel_Dark", segments=10)
        mb.add_cylinder((0.0, 0.0, 1.92), 0.26, 0.26, 0.05, "Sign_Red", segments=12)
        mb.add_box((0.0, 0.85, 0.88), (0.65, 0.06, 0.24), "Sign_Hazard")
    mb.finalize(root)


def build_terminal_pier(mats, root):
    """Coastal oil-tanker loading jetty (10 m wide x 16 m long) over water."""
    mb = bl.MeshBuilder("TerminalPier", mats)
    w, l = 9.6, 15.6
    hl = l * 0.5
    deck_z = 0.78
    # Heavy concrete jetty deck slab + asphalt service lane + yellow dock curb.
    mb.add_box((0.0, 0.0, deck_z - 0.18), (w, l, 0.36), "Concrete_Slab", bevel=0.03)
    mb.add_box((0.0, -0.4, deck_z + 0.01), (w - 1.8, l - 1.6, 0.04), "Asphalt_Pad")
    for side in (-1.0, 1.0):
        mb.add_box((side * (w * 0.5 - 0.25), 0.0, deck_z + 0.10), (0.46, l, 0.20), "Concrete_Curb", bevel=0.02)
        mb.add_box((side * (w * 0.5 - 0.55), 0.0, deck_z + 0.03), (0.14, l - 0.8, 0.02), "Sign_Hazard")

    # Cylindrical steel/concrete pilings plunging into coastal water + cross bracing.
    piling_ys = (-6.5, -3.2, 0.0, 3.2, 6.5)
    for py in piling_ys:
        mb.add_box((0.0, py, deck_z - 0.48), (w - 0.6, 0.42, 0.34), "Concrete_Dark")
        for px in (-4.0, -1.35, 1.35, 4.0):
            mb.add_cylinder((px, py, -0.35), 0.28, 0.28, 1.65, "Concrete_Dark", segments=10, smooth=True)
        # Black rubber ship fenders + yellow mooring bollards along both pier edges.
        for side in (-1.0, 1.0):
            mb.add_box((side * (w * 0.5 + 0.10), py, deck_z - 0.28), (0.22, 0.55, 0.75), "Steel_Dark")
            mb.add_cylinder((side * (w * 0.5 - 0.26), py, deck_z + 0.34), 0.16, 0.14, 0.34, "Metal_Yellow", segments=10)

    # Elevated manifold pipeline running down pier center to twin marine loading arms.
    mb.add_pipe_run([(-2.8, -hl + 0.4, deck_z + 0.48), (-2.8, hl - 2.6, deck_z + 0.48)], 0.18, mat_name="Rust_Pipe")
    mb.add_pipe_run([(-2.3, -hl + 0.4, deck_z + 0.48), (-2.3, hl - 2.6, deck_z + 0.48)], 0.18, mat_name="Metal_Tank")
    # Twin articulated marine crude-oil loading arms near pier head (+Y).
    for ay in (2.2, 4.6):
        mb.add_box((-2.5, ay, deck_z + 0.45), (1.4, 1.1, 0.90), "Concrete_Base", bevel=0.02)
        mb.add_cylinder((-2.5, ay, deck_z + 1.85), 0.22, 0.20, 2.0, "Metal_Red", segments=12)
        mb.add_pipe_run(
            [(-2.5, ay, deck_z + 2.8), (-0.8, ay, deck_z + 4.2), (2.2, ay, deck_z + 3.0), (2.8, ay, deck_z + 1.4)],
            0.14,
            mat_name="Metal_Yellow",
        )

    # Small pier-head control booth & red marine navigation beacon.
    mb.add_box((2.4, hl - 2.2, deck_z + 1.15), (2.4, 2.6, 2.3), "Corrugated_Grey", bevel=0.03)
    mb.add_recessed_window((2.4, hl - 0.9, deck_z + 1.45), 1.5, 0.75, (0.0, 1.0, 0.0), lit=False)
    mb.add_rod((2.4, hl - 2.2, deck_z + 2.3), (2.4, hl - 2.2, deck_z + 4.8), 0.08, "Steel_Galv", segments=8)
    mb.add_cylinder((2.4, hl - 2.2, deck_z + 4.95), 0.20, 0.20, 0.30, "Sign_Red", segments=10)
    mb.add_railing(
        [(-w * 0.5 + 0.2, hl - 0.2, deck_z + 0.2), (w * 0.5 - 0.2, hl - 0.2, deck_z + 0.2)],
        height=0.90,
        mat_name="Metal_Yellow",
        post_spacing=2.0,
    )
    mb.finalize(root)


def build_airbase_shelter(mats, root):
    """Abandoned hardened aircraft shelter (HAS): 8 m wide x 10 m deep concrete arch."""
    mb = bl.MeshBuilder("AirbaseShelter", mats)
    # Concrete floor slab & apron threshold.
    mb.add_box((0.0, 0.0, 0.12), (8.0, 10.0, 0.24), "Concrete_Slab", bevel=0.03)
    # Main reinforced concrete arched vault (open front -Y, walled rear +Y).
    mb.add_arch_segment(0.0, 9.2, 3.85, 4.35, 0.20, 0.58, "Concrete_Blast", steps=16)
    mb.add_arch_segment(0.0, 9.0, 3.24, 3.74, 0.20, 0.14, "Corrugated_Dark", steps=14)
    # External transverse structural concrete ribs & earth-berm side buttresses.
    for ry in (-3.6, -1.8, 0.0, 1.8, 3.6):
        mb.add_arch_segment(ry, 0.42, 4.06, 4.52, 0.20, 0.34, "Concrete_Base", steps=14)
    for side in (-1.0, 1.0):
        mb.add_box((side * 3.88, 0.0, 0.85), (0.62, 9.4, 1.45), "Concrete_Dark", bevel=0.04)

    # Rear blast wall + jet exhaust deflector chute.
    mb.add_box((0.0, 4.45, 2.05), (6.4, 0.52, 3.7), "Concrete_Base", bevel=0.03)
    mb.add_box((0.0, 4.82, 1.35), (2.6, 0.42, 1.9), "Steel_Dark")
    mb.add_box((0.0, 4.92, 1.35), (2.2, 0.18, 1.5), "Bore_Dark")

    # Darkened hangar interior backdrop + heavy sliding blast doors (ajar/abandoned).
    mb.add_box((0.0, -3.5, 1.85), (5.8, 0.18, 3.3), "Bore_Dark")
    # Overhead steel sliding door rail beam & hazard stripe.
    mb.add_box((0.0, -4.65, 3.82), (7.9, 0.38, 0.34), "Steel_Dark", bevel=0.02)
    mb.add_box((0.0, -4.85, 3.82), (6.8, 0.06, 0.16), "Sign_Hazard")
    # Left blast door partially closed, right blast door pushed wide open.
    mb.add_box((-2.25, -4.62, 1.92), (2.55, 0.34, 3.50), "Corrugated_Grey", bevel=0.03)
    mb.add_box((3.05, -4.62, 1.92), (1.75, 0.34, 3.50), "Corrugated_Grey", bevel=0.03)
    if not bl.LOD_MODE:
        for dx in (-2.25, 3.05):
            mb.add_box((dx, -4.80, 1.92), (1.4, 0.06, 0.22), "Rust_Heavy")
        mb.add_box((0.0, 0.0, 4.78), (0.85, 1.25, 0.55), "Metal_Grey", bevel=0.02)
        mb.add_rod((0.0, 3.8, 4.55), (0.0, 3.8, 6.2), 0.045, "Steel_Galv", segments=6)

    mb.finalize(root)


def build_airbase_tower(mats, root):
    """Abandoned military airfield ATC control tower (6 m x 6 m base, 11.2 m tall)."""
    mb = bl.MeshBuilder("AirbaseTower", mats)
    # Base concrete apron & single-story abandoned ops annex.
    mb.add_box((0.0, 0.0, 0.14), (6.0, 6.0, 0.28), "Concrete_Slab", bevel=0.03)
    mb.add_box((0.4, 0.4, 1.38), (4.8, 4.4, 2.2), "Concrete_Base", bevel=0.03)
    mb.add_box((0.4, 0.4, 2.55), (5.0, 4.6, 0.18), "Concrete_Curb", bevel=0.02)
    mb.add_blast_door((0.4, -1.80, 1.20), 1.35, 1.95, (0.0, -1.0, 0.0), door_mat="Metal_Grey")
    mb.add_recessed_window((-2.0, 0.4, 1.55), 1.6, 0.85, (-1.0, 0.0, 0.0), lit=False)

    # Tapered reinforced-concrete control shaft with vertical ribs & exterior caged ladder.
    mb.add_box((-0.6, -0.3, 5.10), (2.75, 2.75, 5.4), "Concrete_Blast", bevel=0.04)
    for cx in (-1.92, 0.72):
        for cy in (-1.62, 1.02):
            mb.add_box((cx, cy, 5.10), (0.34, 0.34, 5.5), "Concrete_Dark", bevel=0.02)
    mb.add_ladder((0.85, -0.3, 2.60), (0.85, -0.3, 7.80), (1.0, 0.0, 0.0), cage=True)

    # Cantilevered observation deck + railed steel catwalk.
    mb.add_box((-0.6, -0.3, 7.90), (4.6, 4.6, 0.34), "Concrete_Base", bevel=0.03)
    mb.add_railing(
        [
            (-2.8, -2.5, 8.08),
            (1.6, -2.5, 8.08),
            (1.6, 1.9, 8.08),
            (-2.8, 1.9, 8.08),
            (-2.8, -2.5, 8.08),
        ],
        height=0.92,
        mat_name="Steel_Galv",
        post_spacing=1.5,
    )

    # Canted panoramic abandoned ATC glass cab (dark/unlit glass + angled mullions).
    mb.add_box((-0.6, -0.3, 9.05), (3.4, 3.4, 1.95), "Window_Dark")
    for cx in (-2.26, 1.06):
        for cy in (-1.96, 1.36):
            mb.add_box((cx, cy, 9.05), (0.24, 0.24, 2.02), "Steel_Dark")
    mb.add_box((-0.6, -0.3, 8.20), (3.56, 3.56, 0.34), "Metal_Grey", bevel=0.02)
    # Overhanging sun-visor roof canopy.
    mb.add_box((-0.6, -0.3, 10.12), (4.35, 4.35, 0.26), "Corrugated_Roof", bevel=0.03)

    # Rooftop abandoned radar dome/mast + UHF antennas + windsock mast.
    mb.add_cylinder((-0.6, -0.3, 10.55), 0.72, 0.64, 0.60, "Metal_Grey", segments=14)
    mb.add_box((-0.6, -0.3, 11.05), (1.95, 0.28, 0.42), "Metal_White", bevel=0.02)
    mb.add_rod((0.95, 1.15, 10.22), (0.95, 1.15, 12.1), 0.045, "Steel_Galv", segments=8)
    mb.add_rod((-2.05, -1.65, 10.22), (-2.05, -1.65, 11.75), 0.04, "Steel_Dark", segments=8)
    mb.add_cylinder((-2.05, -1.65, 11.82), 0.14, 0.14, 0.18, "Sign_Red", segments=10)
    mb.finalize(root)


def build_prop(role, builder_fn):
    bl.LOD_MODE = False
    bl.clear_scene()
    mats = bl.make_materials()
    root_obj = bl.make_empty(f"{role}_root")
    builder_fn(mats, root_obj)
    mesh_objs = [o for o in bl.collect_hierarchy(root_obj) if o.type == "MESH"]
    bl.bake_ao_wear_height(mesh_objs)
    hq_tris = bl.count_tris(mesh_objs)
    size_m = bl.measure_gltf_size(mesh_objs)
    hq_path = PROPS_DIR / f"{role}_hq.glb"
    lod1_path = PROPS_DIR / f"{role}_lod1.glb"
    copy_str = f"Original CC0 {role} environment asset built in Blender 5.3 for Aegis Protocol."
    bl.export_glb(root_obj, hq_path, copy_str)

    bl.LOD_MODE = True
    bl.clear_scene()
    mats_lod = bl.make_materials()
    lod_root = bl.make_empty(f"{role}_root")
    builder_fn(mats_lod, lod_root)
    bl.LOD_MODE = False
    lod_meshes = [o for o in bl.collect_hierarchy(lod_root) if o.type == "MESH"]
    bl.bake_ao_wear_height(lod_meshes)
    lod_tris = bl.count_tris(lod_meshes)
    ratio = lod_tris / max(hq_tris, 1)
    bl.export_glb(lod_root, lod1_path, copy_str)
    print(
        f"OK {role:18s} | HQ={hq_tris:5d} tris ({hq_path.stat().st_size // 1024:3d} KB) "
        f"| LOD1={lod_tris:5d} tris ({ratio*100:4.1f}%, {lod1_path.stat().st_size // 1024:3d} KB) "
        f"| size_m={json.dumps(size_m)}"
    )
    return {
        "role": role,
        "hq_tris": hq_tris,
        "lod1_tris": lod_tris,
        "ratio": round(ratio, 3),
        "size_m": size_m,
    }


def main():
    builders = [
        ("bridge_deck", build_bridge_deck),
        ("bridge_pier", build_bridge_pier),
        ("bridge_abutment", build_bridge_abutment),
        ("oil_tank_large", build_oil_tank_large),
        ("oil_pipeline", build_oil_pipeline),
        ("terminal_pier", build_terminal_pier),
        ("airbase_shelter", build_airbase_shelter),
        ("airbase_tower", build_airbase_tower),
    ]
    results = [build_prop(role, fn) for role, fn in builders]
    bridge_total_hq = results[0]["hq_tris"] * 2 + results[1]["hq_tris"] * 2 + results[2]["hq_tris"] * 2
    bridge_total_lod1 = (
        results[0]["lod1_tris"] * 2 + results[1]["lod1_tris"] * 2 + results[2]["lod1_tris"] * 2
    )
    print(f"ASSEMBLED CROSSROADS BRIDGE: HQ={bridge_total_hq} tris (budget <=8000), LOD1={bridge_total_lod1} tris")
    out_json = PROPS_DIR / "_realmaps_build_summary.json"
    out_json.write_text(json.dumps(results, indent=2) + "\n")


if __name__ == "__main__":
    main()
