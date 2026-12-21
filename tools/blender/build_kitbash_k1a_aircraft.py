#!/usr/bin/env python3
"""Headless Blender kitbash pipeline for Kitbash K1A — 4 derived aircraft & drone models
built strictly from already-committed CC BY 4.0 repo donors plus original CC0 Blender
hard-surface airframe geometry.

Built roles (LOD0 <= 25k/40k tris, LOD1 35-55% 1-surface vertex-colored + ShadowProxy):
  1. switchblade600 <- lancet3_hq.glb (RotodrelloCompamy, CC BY 4.0) PusherProp + tandem-wing airframe
  2. ababil3        <- mohajer6_hq.glb (flightclubua, CC BY 4.0) PusherProp + twin-boom H-tail airframe
  3. shahed129      <- mq9_reaper_hq.glb (Tyler V Howell, CC BY 4.0) Prop + Hermes-style V-tail UCAV
  4. kowsar         <- su22_hq.glb (manilov.ap, CC BY 4.0) Wheel_* gear + twin-tail F-5 Kowsar/Saeqeh jet

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/build_kitbash_k1a_aircraft.py -- [--only role1,role2]
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from process_realmodels1_aircraft import _add_team_wing_stripes
from process_realmodels4_b import _build_scale_aware_lod1_and_proxy
from process_sketchfab_aircraft import AIR_MATS, assign_air_mat, get_air_mat
from process_sketchfab_vehicles import (
    bake_cross_part_color0,
    count_tris,
    decimate_obj,
    export_scene_glb,
    fix_outward_normals,
    join_objects,
    parent_keep_world,
    repivot_object,
    split_sharp_edges,
    total_tris,
    world_aabb,
)

ROOT = Path(__file__).resolve().parents[2]
AIRCRAFT_DIR = ROOT / "assets" / "models" / "aircraft"
META_OUT = Path(
    "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/kitbash_k1a_aircraft_meta.json"
)

# Register clean linear PBR presets for LOD1 vertex-color baking & glTF fallback
AIR_MATS.setdefault("Canopy_Glass", ((0.02, 0.035, 0.048), 0.38, 0.10))
AIR_MATS.setdefault("Team_Stripe", ((0.18, 0.20, 0.22), 0.10, 0.64))
AIR_MATS.setdefault("Paint_LightGrey", ((0.14, 0.16, 0.18), 0.12, 0.66))
AIR_MATS.setdefault("Paint_SlateGrey", ((0.075, 0.09, 0.105), 0.12, 0.68))
AIR_MATS.setdefault("Paint_SandGrey", ((0.19, 0.17, 0.11), 0.10, 0.70))
AIR_MATS.setdefault("Paint_Tan", ((0.22, 0.18, 0.10), 0.10, 0.70))
AIR_MATS.setdefault("Paint_Olive", ((0.075, 0.095, 0.055), 0.12, 0.68))
AIR_MATS.setdefault("Paint_DarkGrey", ((0.035, 0.038, 0.042), 0.18, 0.62))
AIR_MATS.setdefault("Paint_Ordnance", ((0.34, 0.35, 0.33), 0.10, 0.62))
AIR_MATS.setdefault("Optics_Blue", ((0.01, 0.025, 0.07), 0.42, 0.12))
AIR_MATS.setdefault("Band_Yellow", ((0.52, 0.38, 0.04), 0.08, 0.58))
AIR_MATS.setdefault("Exhaust", ((0.03, 0.025, 0.022), 0.56, 0.54))
AIR_MATS.setdefault("Tyre", ((0.015, 0.016, 0.017), 0.04, 0.86))
AIR_MATS.setdefault("Blade", ((0.018, 0.020, 0.022), 0.18, 0.68))
AIR_MATS.setdefault("Glass", ((0.012, 0.024, 0.036), 0.40, 0.10))


# ---------------------------------------------------------------------------
# Hard-surface aircraft geometry helpers (all CC0 Blender geometry)
# ---------------------------------------------------------------------------
def _import_donor_nodes(rel_path, keep_names):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / rel_path))
    kept = {}
    for o in list(bpy.data.objects):
        if o.type != "MESH" or o.name not in keep_names:
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        mw = o.matrix_world.copy()
        neg_det = mw.determinant() < 0.0
        o.parent = None
        o.matrix_world = mw
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        if neg_det:
            bm = bmesh.new()
            bm.from_mesh(o.data)
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
            bm.to_mesh(o.data)
            bm.free()
            o.data.update()
        kept[o.name] = o
    return kept


def _new_air_obj(name, bm, mat_name):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    assign_air_mat(obj, mat_name)
    return obj


def _loft_fuselage(name, stations, segs=16, mat_name="Paint_DarkGrey", cap_ends=True):
    """Lofts a smooth aircraft fuselage along Y from a list of (y, rx, rz, z_center) stations."""
    bm = bmesh.new()
    rings = []
    for y, rx, rz, zc in stations:
        ring = []
        for i in range(segs):
            ang = 2.0 * math.pi * i / segs
            x = math.cos(ang) * rx
            z = zc + math.sin(ang) * rz
            ring.append(bm.verts.new((x, y, z)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    if cap_ends:
        bm.faces.new(list(reversed(rings[0])))
        bm.faces.new(rings[-1])
    return _new_air_obj(name, bm, mat_name)


def _airfoil_ring(bm, x, y_le, y_te, z_mid, thick, tilt_z=0.0):
    """Creates a clean 8-vertex cambered airfoil cross-section at span station X."""
    c = y_te - y_le
    # (frac_chord, z_offset_frac)
    pts = [
        (0.00, 0.00),
        (0.14, +0.46),
        (0.42, +0.50),
        (0.76, +0.26),
        (1.00, 0.00),
        (0.76, -0.18),
        (0.42, -0.32),
        (0.14, -0.30),
    ]
    verts = []
    for fc, fz in pts:
        y = y_le + c * fc
        z = z_mid + thick * fz + tilt_z * (fc - 0.5) * c
        verts.append(bm.verts.new((x, y, z)))
    return verts


def _build_wing_pair(name, root_spec, tip_spec, mat_name, mid_spec=None):
    """Builds symmetric left/right airfoil wings. Each spec = (x, y_le, y_te, z, thick)."""
    parts = []
    for side in (-1.0, 1.0):
        bm = bmesh.new()
        specs = [root_spec, mid_spec, tip_spec] if mid_spec else [root_spec, tip_spec]
        rings = []
        for x, y_le, y_te, z, th in specs:
            rings.append(_airfoil_ring(bm, side * x, y_le, y_te, z, th))
        n = len(rings[0])
        for k in range(len(rings) - 1):
            r0, r1 = rings[k], rings[k + 1]
            for i in range(n):
                j = (i + 1) % n
                if side > 0:
                    bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
                else:
                    bm.faces.new((r0[j], r0[i], r1[i], r1[j]))
        bm.faces.new(rings[0] if side < 0 else list(reversed(rings[0])))
        bm.faces.new(rings[-1] if side > 0 else list(reversed(rings[-1])))
        parts.append(_new_air_obj(f"{name}_{'R' if side > 0 else 'L'}", bm, mat_name))
    return parts


def _build_fin(name, root_xyz_le, root_chord, root_th, tip_xyz_le, tip_chord, tip_th, mat_name):
    """Builds a canted or vertical airfoil fin/tailplane from root to tip."""
    bm = bmesh.new()
    rx, ry, rz = root_xyz_le
    tx, ty, tz = tip_xyz_le
    # Normal to span vector in XZ plane for thickness direction
    sv = Vector((tx - rx, 0.0, tz - rz))
    if sv.length < 1e-4:
        nv = Vector((1.0, 0.0, 0.0))
    else:
        nv = Vector((-sv.z, 0.0, sv.x)).normalized()

    def make_ring(ox, oy, oz, chord, th):
        pts = [
            (0.00, 0.00),
            (0.22, +0.48),
            (0.60, +0.44),
            (1.00, 0.00),
            (0.60, -0.44),
            (0.22, -0.48),
        ]
        return [
            bm.verts.new((ox + nv.x * th * fn, oy + chord * fc, oz + nv.z * th * fn))
            for fc, fn in pts
        ]

    r0 = make_ring(rx, ry, rz, root_chord, root_th)
    r1 = make_ring(tx, ty, tz, tip_chord, tip_th)
    n = len(r0)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    bm.faces.new(list(reversed(r0)))
    bm.faces.new(r1)
    return _new_air_obj(name, bm, mat_name)


def _cyl_air(name, p0, p1, r1, r2, segs, mat_name):
    bm = bmesh.new()
    p0, p1 = Vector(p0), Vector(p1)
    vec = p1 - p0
    mid = (p0 + p1) * 0.5
    rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=r1,
        radius2=r2,
        depth=max(vec.length, 1e-4),
        matrix=Matrix.Translation(mid) @ rot,
    )
    return _new_air_obj(name, bm, mat_name)


def _box_air(name, x0, x1, y0, y1, z0, z1, mat_name, bevel=0.0):
    bm = bmesh.new()
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    bmesh.ops.create_cube(
        bm,
        size=1.0,
        matrix=Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0)),
    )
    if bevel > 0.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES", clamp_overlap=True)
    return _new_air_obj(name, bm, mat_name)


def _sphere_air(name, center, radius, segs, rings, mat_name):
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(
        bm,
        u_segments=segs,
        v_segments=rings,
        radius=radius,
        matrix=Matrix.Translation(Vector(center)),
    )
    return _new_air_obj(name, bm, mat_name)


def _reposition_prop(prop, target_pos, target_diam):
    """Centers `prop`, scales its diameter (X/Z span) to `target_diam`, and moves it to `target_pos`."""
    b = world_aabb([prop])
    cx, cy, cz = (b[0] + b[1]) * 0.5, (b[2] + b[3]) * 0.5, (b[4] + b[5]) * 0.5
    cur_d = max(b[1] - b[0], b[5] - b[4], 1e-4)
    sc = target_diam / cur_d
    tp = Vector(target_pos)
    for v in prop.data.vertices:
        v.co.x = (v.co.x - cx) * sc + tp.x
        v.co.y = (v.co.y - cy) * sc + tp.y
        v.co.z = (v.co.z - cz) * sc + tp.z
    prop.data.update()
    assign_air_mat(prop, "Blade")


def _build_missile(prefix, center, length, radius, fin_span, body_mat="Paint_DarkGrey", nose_mat="Paint_Ordnance", band=True):
    cx, cy, cz = center
    parts = [
        _cyl_air(f"{prefix}Body", (cx, cy - length * 0.38, cz), (cx, cy + length * 0.50, cz), radius, radius, 10, body_mat),
        _cyl_air(f"{prefix}Nose", (cx, cy - length * 0.54, cz), (cx, cy - length * 0.38, cz), radius * 0.15, radius, 10, nose_mat),
        _box_air(f"{prefix}FinH", cx - fin_span * 0.5, cx + fin_span * 0.5, cy + length * 0.30, cy + length * 0.48, cz - 0.012, cz + 0.012, "Dark_Metal"),
        _box_air(f"{prefix}FinV", cx - 0.012, cx + 0.012, cy + length * 0.30, cy + length * 0.48, cz - fin_span * 0.5, cz + fin_span * 0.5, "Dark_Metal"),
    ]
    if band:
        parts.append(
            _cyl_air(f"{prefix}Band", (cx, cy - length * 0.34, cz), (cx, cy - length * 0.24, cz), radius * 1.03, radius * 1.03, 10, "Band_Yellow")
        )
    return parts


def _export_aircraft(role, body, extra_children, cr, max_tris=25000):
    all_objs = [body] + [c for c in extra_children if c is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0003)
        split_sharp_edges(o, 42.0)

    # Shift to centered X/Y and ground min_z = 0
    ab = world_aabb(all_objs)
    dx, dy, dz = -(ab[0] + ab[1]) * 0.5, -(ab[2] + ab[3]) * 0.5, -ab[4]
    for o in all_objs:
        for v in o.data.vertices:
            v.co.x += dx
            v.co.y += dy
            v.co.z += dz
        o.data.update()

    # Re-pivot each child cleanly at its center and parent to body
    repivot_object(body, Vector((0.0, 0.0, 0.0)))
    for ch in extra_children:
        if ch is None:
            continue
        cb = world_aabb([ch])
        piv = Vector(((cb[0] + cb[1]) * 0.5, (cb[2] + cb[3]) * 0.5, (cb[4] + cb[5]) * 0.5))
        if ch.name == "PusherProp":
            piv.x = 0.0
        repivot_object(ch, piv)
        parent_keep_world(ch, body)

    bake_cross_part_color0(all_objs)
    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > max_tris:
        raise RuntimeError(f"{role} exceeded {max_tris} LOD0 budget ({hq_tris})")

    hq_path = AIRCRAFT_DIR / f"{role}_hq.glb"
    lod1_path = AIRCRAFT_DIR / f"{role}_lod1.glb"
    export_scene_glb(hq_path, cr)

    # Build 1-surface vertex-colored LOD1 + scale-aware ShadowProxy (strictly 35-55% of HQ)
    # Note: _build_scale_aware_lod1_and_proxy deletes other objects and decimates `body`
    lod1_target = max(450, int(hq_tris * 0.43) - 155)
    lod1_tris, sh_tris = _build_scale_aware_lod1_and_proxy(body, lod1_path, lod1_target, cr, textured=False)
    pct = 100.0 * (lod1_tris + sh_tris) / max(hq_tris, 1)
    print(
        f"OK {role:16s} | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh = {pct:4.1f}%, {lod1_path.stat().st_size//1024:4d}KB) "
        f"| size_m={size_gltf}"
    )
    return {
        "role": role,
        "path": f"res://assets/models/aircraft/{role}_hq.glb",
        "lod1": f"res://assets/models/aircraft/{role}_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris + sh_tris,
        "lod1_pct": round(pct, 1),
    }


# ---------------------------------------------------------------------------
# 1. Switchblade 600 Tandem-Wing Loitering Munition (USA) -> switchblade600
# ---------------------------------------------------------------------------
def build_switchblade600():
    # Harvest spinning PusherProp from vetted Lancet-3 donor (RotodrelloCompamy, CC BY 4.0)
    donors = _import_donor_nodes("assets/models/aircraft/lancet3_hq.glb", {"PusherProp"})
    prop = donors["PusherProp"]
    _reposition_prop(prop, target_pos=(0.0, 0.65, 0.14), target_diam=0.32)

    parts = []
    # Sleek charcoal tube-launched Switchblade 600 fuselage (length ~1.28 m, center z=0.14)
    fuse_st = [
        (-0.62, 0.025, 0.025, 0.14),
        (-0.54, 0.072, 0.072, 0.14),
        (-0.36, 0.082, 0.080, 0.14),
        (0.18, 0.082, 0.080, 0.14),
        (0.46, 0.068, 0.066, 0.14),
        (0.62, 0.036, 0.036, 0.14),
    ]
    parts.append(_loft_fuselage("SbFuse", fuse_st, segs=16, mat_name="Paint_DarkGrey"))
    # Nose EO/IR gimbal seeker dome + dark bezel + subtle yellow warhead collar
    parts.append(_sphere_air("SbSeeker", (0.0, -0.60, 0.14), 0.056, 14, 10, "Optics_Blue"))
    parts.append(_cyl_air("SbNoseRing", (0.0, -0.56, 0.14), (0.0, -0.51, 0.14), 0.076, 0.076, 14, "Dark_Metal"))
    parts.append(_cyl_air("SbBand", (0.0, -0.34, 0.14), (0.0, -0.27, 0.14), 0.084, 0.084, 14, "Paint_SlateGrey"))
    # Dorsal battery/wing-pivot fairing & ventral launcher lug
    parts.append(_box_air("SbDorsal", -0.055, 0.055, -0.10, 0.40, 0.19, 0.24, "Paint_SlateGrey", 0.012))
    parts.append(_box_air("SbVentral", -0.045, 0.045, -0.34, 0.02, 0.04, 0.09, "Dark_Metal", 0.01))

    # Signature Switchblade 600 STAGGERED TANDEM WINGS (completely distinct from delta Geran & X-wing Lancet!)
    # 1. Forward low-mounted straight/lightly-swept wings (span 1.24 m)
    parts.extend(
        _build_wing_pair(
            "SbFwdWing",
            root_spec=(0.05, -0.30, -0.12, 0.09, 0.028),
            tip_spec=(0.62, -0.22, -0.08, 0.11, 0.016),
            mat_name="Paint_SlateGrey",
        )
    )
    # 2. Rear high-mounted longer wings (span 1.50 m)
    parts.extend(
        _build_wing_pair(
            "SbRearWing",
            root_spec=(0.05, 0.16, 0.36, 0.21, 0.030),
            tip_spec=(0.75, 0.24, 0.40, 0.24, 0.016),
            mat_name="Paint_DarkGrey",
        )
    )
    # Twin small canted vertical tail fins at rear
    for side in (-1.0, 1.0):
        parts.append(
            _build_fin(
                f"SbTail_{side}",
                root_xyz_le=(side * 0.04, 0.42, 0.16),
                root_chord=0.18,
                root_th=0.018,
                tip_xyz_le=(side * 0.14, 0.50, 0.32),
                tip_chord=0.11,
                tip_th=0.010,
                mat_name="Paint_SlateGrey",
            )
        )
    # Tail motor housing collar
    parts.append(_cyl_air("SbMotor", (0.0, 0.58, 0.14), (0.0, 0.65, 0.14), 0.042, 0.034, 12, "Dark_Metal"))

    body = join_objects(parts, "Switchblade600")
    # Flush Team_Stripe bands across the wider upper rear wings so it reads cleanly at 40 m!
    body = _add_team_wing_stripes(
        body, y_pos=0.29, x_inner=0.20, x_outer=0.58, z_top=0.245, thickness=0.008, width_y=0.11
    )
    cr = (
        "Derived from 'ZALA LANCET' by RotodrelloCompamy "
        "(https://sketchfab.com/3d-models/zala-lancet-d8a934c43fd34f9c873ed54c296e2939, CC BY 4.0) "
        "PusherProp + original CC0 Blender AeroVironment Switchblade 600 tandem-wing fuselage, "
        "EO/IR seeker nose dome and twin tail fins for Aegis Protocol."
    )
    return _export_aircraft("switchblade600", body, [prop], cr, max_tris=12000)


# ---------------------------------------------------------------------------
# 2. HESA Ababil-3 Twin-Boom H-Tail Drone (Iran) -> ababil3
# ---------------------------------------------------------------------------
def build_ababil3():
    # Harvest spinning 3-blade PusherProp from vetted Mohajer-6 donor (flightclubua, CC BY 4.0)
    donors = _import_donor_nodes("assets/models/aircraft/mohajer6_hq.glb", {"PusherProp"})
    prop = donors["PusherProp"]
    _reposition_prop(prop, target_pos=(0.0, 0.72, 1.12), target_diam=1.08)

    parts = []
    # Ababil-3 / Seeker compact cylindrical-boxy central fuselage pod (y = -2.15 .. +0.62, z ~ 1.05)
    pod_st = [
        (-2.12, 0.08, 0.08, 1.02),
        (-1.82, 0.25, 0.24, 1.04),
        (-1.20, 0.31, 0.30, 1.08),
        (-0.15, 0.32, 0.32, 1.10),
        (0.42, 0.28, 0.28, 1.11),
        (0.66, 0.16, 0.16, 1.12),
    ]
    parts.append(_loft_fuselage("AbPod", pod_st, segs=16, mat_name="Paint_SandGrey"))
    # Faceted nose optical window + underslung gimbaled EO/IR turret ball
    parts.append(_box_air("AbNoseWin", -0.18, 0.18, -2.02, -1.78, 1.02, 1.22, "Glass", 0.02))
    parts.append(_cyl_air("AbEoBase", (0.0, -1.30, 0.72), (0.0, -1.30, 0.86), 0.14, 0.16, 12, "Paint_DarkGrey"))
    parts.append(_sphere_air("AbEoBall", (0.0, -1.30, 0.66), 0.17, 14, 10, "Paint_DarkGrey"))
    parts.append(_sphere_air("AbEoLens", (0.0, -1.43, 0.65), 0.09, 10, 8, "Glass"))
    # Dorsal satcom/avionics fairing & engine cowling vents
    parts.append(_box_air("AbSpine", -0.16, 0.16, -0.95, 0.38, 1.34, 1.48, "Paint_LightGrey", 0.03))
    parts.append(_cyl_air("AbPropHub", (0.0, 0.58, 1.12), (0.0, 0.74, 1.12), 0.13, 0.07, 12, "Dark_Metal"))

    # High-mounted STRAIGHT UNSWEPT RECTANGULAR WING (span 7.00 m, chord 0.84 m — classic Ababil-3!)
    parts.extend(
        _build_wing_pair(
            "AbWing",
            root_spec=(0.18, -0.68, 0.18, 1.36, 0.13),
            mid_spec=(1.85, -0.68, 0.18, 1.38, 0.11),
            tip_spec=(3.50, -0.64, 0.16, 1.41, 0.06),
            mat_name="Paint_SandGrey",
        )
    )
    # Wingtip endplate fairings
    for side in (-1.0, 1.0):
        parts.append(_box_air(f"AbTip_{side}", side * 3.48 - 0.04, side * 3.48 + 0.04, -0.66, 0.18, 1.34, 1.48, "Paint_DarkGrey", 0.015))

    # TWIN PARALLEL CYLINDRICAL TAIL BOOMS (x = +-0.98, y = -0.35 .. +2.38)
    for side in (-1.0, 1.0):
        bx = side * 0.98
        parts.append(_cyl_air(f"AbBoom_{side}", (bx, -0.45, 1.32), (bx, 2.38, 1.24), 0.085, 0.068, 12, "Paint_SandGrey"))
        # Classic square H-tail vertical fins at boom tips!
        parts.append(
            _build_fin(
                f"AbVFin_{side}",
                root_xyz_le=(bx, 1.68, 1.02),
                root_chord=0.72,
                root_th=0.065,
                tip_xyz_le=(bx, 1.92, 1.72),
                tip_chord=0.52,
                tip_th=0.045,
                mat_name="Paint_SandGrey",
            )
        )
    # Straight high H-tail horizontal stabilizer bridging the two vertical fins!
    parts.extend(
        _build_wing_pair(
            "AbHStab",
            root_spec=(0.0, 1.88, 2.40, 1.62, 0.065),
            tip_spec=(1.04, 1.88, 2.40, 1.62, 0.055),
            mat_name="Paint_LightGrey",
        )
    )

    # Fixed tricycle landing gear (nose + twin splayed main gear struts & wheels)
    parts.append(_cyl_air("AbNoseStrut", (0.0, -1.70, 0.18), (0.0, -1.62, 0.84), 0.032, 0.036, 8, "Dark_Metal"))
    parts.append(_cyl_air("AbNoseWheel", (-0.06, -1.70, 0.16), (0.06, -1.70, 0.16), 0.16, 0.16, 12, "Tyre"))
    for side in (-1.0, 1.0):
        parts.append(_cyl_air(f"AbMainStrut_{side}", (side * 0.26, -0.10, 0.82), (side * 0.72, -0.02, 0.20), 0.038, 0.034, 8, "Dark_Metal"))
        parts.append(_cyl_air(f"AbMainWheel_{side}", (side * 0.72 - 0.07, -0.02, 0.18), (side * 0.72 + 0.07, -0.02, 0.18), 0.18, 0.18, 12, "Tyre"))
        # Underwing pylons + Sadid-345 micro-bombs
        px = side * 1.52
        parts.append(_box_air(f"AbPylon_{side}", px - 0.04, px + 0.04, -0.48, -0.04, 1.12, 1.34, "Dark_Metal"))
        parts.extend(_build_missile(f"AbMun_{side}_", (px, -0.26, 1.04), length=1.08, radius=0.068, fin_span=0.22))

    body = join_objects(parts, "Ababil3")
    body = _add_team_wing_stripes(
        body, y_pos=-0.26, x_inner=1.75, x_outer=3.05, z_top=1.46, thickness=0.015, width_y=0.38
    )
    cr = (
        "Derived from 'Qods Mohajer-6 - Iranian Surveillance UAV drone' by flightclubua "
        "(https://sketchfab.com/3d-models/qods-mohajer-6-iranian-surveillance-uav-drone-454fa50f1c95418ca25e54d44148bb33, CC BY 4.0) "
        "PusherProp + original CC0 Blender HESA Ababil-3 cylindrical pod, straight high rectangular "
        "wing, twin tail booms, square H-tail and Sadid micro-bombs for Aegis Protocol."
    )
    return _export_aircraft("ababil3", body, [prop], cr, max_tris=18000)


# ---------------------------------------------------------------------------
# 3. HESA Shahed-129 Heavy Armed UCAV (Iran) -> shahed129
# ---------------------------------------------------------------------------
def build_shahed129():
    # Harvest spinning rear Prop from vetted MQ-9 Reaper donor (Tyler V Howell, CC BY 4.0)
    donors = _import_donor_nodes("assets/models/aircraft/mq9_reaper_hq.glb", {"Prop"})
    prop = donors["Prop"]
    prop.name = "PusherProp"
    _reposition_prop(prop, target_pos=(0.0, 4.05, 1.10), target_diam=1.55)

    parts = []
    # Signature Shahed-129 / Hermes-450 long slender fuselage (8.0 m) with BULBOUS STEPPED SATCOM NOSE!
    fuse_st = [
        (-4.00, 0.06, 0.06, 0.96),
        (-3.65, 0.34, 0.30, 1.02),
        (-3.05, 0.46, 0.44, 1.12),   # bulbous satcom avionics nose dome!
        (-2.25, 0.46, 0.44, 1.14),
        (-1.45, 0.36, 0.34, 1.08),   # classic Hermes-450 step-down behind nose dome!
        (0.45, 0.34, 0.34, 1.08),
        (2.10, 0.28, 0.28, 1.09),
        (3.45, 0.20, 0.20, 1.10),
        (3.98, 0.11, 0.11, 1.10),
    ]
    parts.append(_loft_fuselage("Sh129Fuse", fuse_st, segs=18, mat_name="Paint_SandGrey"))
    # Dark avionics nose cap & dorsal engine intake scoop
    parts.append(_sphere_air("Sh129NoseCap", (0.0, -3.92, 0.98), 0.18, 12, 8, "Paint_DarkGrey"))
    parts.append(_box_air("Sh129Intake", -0.18, 0.18, 1.45, 2.85, 1.32, 1.56, "Paint_DarkGrey", 0.04))
    # Chin EO/IR gimbaled targeting turret beneath the bulbous nose
    parts.append(_cyl_air("Sh129EoCollar", (0.0, -2.55, 0.62), (0.0, -2.55, 0.80), 0.18, 0.20, 14, "Paint_DarkGrey"))
    parts.append(_sphere_air("Sh129EoBall", (0.0, -2.55, 0.54), 0.24, 14, 10, "Paint_DarkGrey"))
    parts.append(_sphere_air("Sh129EoLens", (0.0, -2.74, 0.52), 0.11, 10, 8, "Glass"))
    parts.append(_cyl_air("Sh129PropHub", (0.0, 3.88, 1.10), (0.0, 4.10, 1.10), 0.14, 0.07, 12, "Dark_Metal"))

    # Long narrow STRAIGHT UNSWEPT high-aspect Shahed-129 wings (span 16.0 m!)
    parts.extend(
        _build_wing_pair(
            "Sh129Wing",
            root_spec=(0.24, -0.55, 0.52, 1.16, 0.18),
            mid_spec=(4.20, -0.45, 0.40, 1.24, 0.13),
            tip_spec=(8.00, -0.30, 0.22, 1.34, 0.06),
            mat_name="Paint_SandGrey",
        )
    )
    # 4 Underwing pylons carrying 4 Sadid-345 precision guided missiles (2 per wing)
    for side in (-1.0, 1.0):
        for px_abs in (1.75, 2.95):
            px = side * px_abs
            parts.append(_box_air(f"Sh129Pyl_{side}_{px_abs}", px - 0.05, px + 0.05, -0.35, 0.25, 0.88, 1.18, "Dark_Metal"))
            parts.extend(_build_missile(f"Sh129Sadid_{side}_{px_abs}_", (px, -0.08, 0.78), length=1.65, radius=0.085, fin_span=0.28))

    # Tall upward V-tail (signature Hermes-450 / Shahed-129 V-tail, NO ventral fin)
    for side in (-1.0, 1.0):
        parts.append(
            _build_fin(
                f"Sh129VTail_{side}",
                root_xyz_le=(side * 0.14, 2.75, 1.18),
                root_chord=0.95,
                root_th=0.085,
                tip_xyz_le=(side * 1.68, 3.45, 2.62),
                tip_chord=0.44,
                tip_th=0.045,
                mat_name="Paint_SandGrey",
            )
        )

    body = join_objects(parts, "Shahed129")
    # Crisp flush Team_Stripe wing bands on outer mid-wings
    body = _add_team_wing_stripes(
        body, y_pos=-0.04, x_inner=3.60, x_outer=6.10, z_top=1.34, thickness=0.02, width_y=0.42
    )
    cr = (
        "Derived from 'MQ-9 Reaper' by Tyler V Howell (TVHowell) "
        "(https://sketchfab.com/3d-models/eff549610fee4f20904f7b388a3a0830, CC BY 4.0) rear Prop + "
        "original CC0 Blender HESA Shahed-129 bulbous-nose fuselage, straight 16 m wings, V-tail "
        "and 4 Sadid-345 ATGMs for Aegis Protocol."
    )
    return _export_aircraft("shahed129", body, [prop], cr, max_tris=20000)


# ---------------------------------------------------------------------------
# 4. HESA Kowsar / Saeqeh Twin-Tail F-5 Strike Fighter (Iran) -> kowsar
# ---------------------------------------------------------------------------
def build_kowsar():
    # Harvest clean retractable Wheel_Nose, Wheel_L, Wheel_R from vetted Su-22 donor (manilov.ap, CC BY 4.0)
    donors = _import_donor_nodes("assets/models/aircraft/su22_hq.glb", {"Wheel_Nose", "Wheel_L", "Wheel_R"})
    w_nose = donors["Wheel_Nose"]
    w_left = donors["Wheel_L"]
    w_right = donors["Wheel_R"]

    def _fit_gear(obj, tx, ty, target_h):
        if count_tris(obj) > 650:
            decimate_obj(obj, 550, merge_thresh=0.002)
        b = world_aabb([obj])
        cx, cy, z0, z1 = (b[0] + b[1]) * 0.5, (b[2] + b[3]) * 0.5, b[4], b[5]
        sc = target_h / max(z1 - z0, 0.1)
        for v in obj.data.vertices:
            v.co.x = (v.co.x - cx) * sc + tx
            v.co.y = (v.co.y - cy) * sc + ty
            v.co.z = (v.co.z - z0) * sc
        obj.data.update()
        # Preserve Dark_Metal / Tyre slots cleanly
        for slot in obj.material_slots:
            if slot.material is not None:
                bn = slot.material.name.split(".")[0]
                slot.material = get_air_mat("Tyre" if "tyre" in bn.lower() else "Dark_Metal")

    # F-5 tricycle landing gear stance (z=0 ground, fuselage belly z~1.12)
    _fit_gear(w_nose, tx=0.0, ty=-4.15, target_h=1.22)
    _fit_gear(w_left, tx=-1.65, ty=0.85, target_h=1.35)
    _fit_gear(w_right, tx=1.65, ty=0.85, target_h=1.35)

    parts = []
    # Sleek slender area-ruled Northrop F-5F / HESA Kowsar fuselage (14.70 m length!)
    fuse_st = [
        (-7.35, 0.04, 0.04, 1.56),   # needle nosecone tip
        (-6.50, 0.24, 0.22, 1.58),
        (-5.20, 0.44, 0.40, 1.62),
        (-3.60, 0.56, 0.50, 1.66),   # front cockpit
        (-1.40, 0.62, 0.56, 1.70),   # rear cockpit / intake shoulder
        (0.80, 0.68, 0.54, 1.68),    # area-ruled mid fuselage
        (3.40, 0.72, 0.54, 1.68),    # twin J85 engine bays
        (5.60, 0.66, 0.48, 1.68),
        (6.85, 0.52, 0.40, 1.68),    # tailcone before nozzles
    ]
    parts.append(_loft_fuselage("KwFuse", fuse_st, segs=32, mat_name="Paint_Tan"))
    # Dark radome tip + needle pitot probe
    parts.append(_cyl_air("KwRadome", (0.0, -7.38, 1.56), (0.0, -6.55, 1.58), 0.04, 0.23, 20, "Paint_DarkGrey"))
    parts.append(_cyl_air("KwPitot", (0.0, -7.95, 1.56), (0.0, -7.35, 1.56), 0.014, 0.028, 10, "Dark_Metal"))
    # Dorsal olive tactical camo spine fairing running from rear canopy to tail
    spine_st = [
        (-0.85, 0.34, 0.20, 2.20),
        (1.60, 0.38, 0.22, 2.22),
        (4.60, 0.32, 0.18, 2.16),
        (6.65, 0.18, 0.12, 2.02),
    ]
    parts.append(_loft_fuselage("KwSpine", spine_st, segs=20, mat_name="Paint_Olive"))

    # Tandem TWO-SEAT bubble canopy (signature F-5F / HESA Kowsar silhouette!)
    canopy_st = [
        (-4.55, 0.14, 0.08, 2.02),
        (-3.95, 0.36, 0.30, 2.16),
        (-2.65, 0.40, 0.36, 2.24),
        (-1.30, 0.38, 0.34, 2.22),
        (-0.55, 0.22, 0.16, 2.12),
    ]
    parts.append(_loft_fuselage("KwCanopy", canopy_st, segs=24, mat_name="Canopy_Glass"))
    # Canopy frame sill & center bow separating front/rear cockpits
    parts.append(_box_air("KwCanopyBow", -0.40, 0.40, -2.72, -2.56, 2.04, 2.60, "Paint_DarkGrey", 0.015))

    # Iconic compact side-mounted F-5 D-shaped engine intakes flanking rear cockpit
    for side in (-1.0, 1.0):
        ix = side * 0.72
        parts.append(
            _box_air(f"KwIntake_{side}", min(side * 0.48, side * 0.96), max(side * 0.48, side * 0.96), -1.85, 3.25, 1.38, 2.00, "Paint_Olive", 0.06)
        )
        # Dark recessed intake lip mouth + splitter plate
        parts.append(
            _box_air(f"KwIntakeLip_{side}", min(side * 0.56, side * 0.94), max(side * 0.56, side * 0.94), -1.94, -1.80, 1.44, 1.94, "Paint_DarkGrey", 0.02)
        )
        # Compact LERX strakes ahead of wing root
        parts.append(
            _build_fin(
                f"KwLerx_{side}",
                root_xyz_le=(side * 0.52, -2.65, 1.56),
                root_chord=2.60,
                root_th=0.07,
                tip_xyz_le=(side * 0.98, -0.75, 1.56),
                tip_chord=1.20,
                tip_th=0.05,
                mat_name="Paint_Tan",
            )
        )

    # Crisp short trapezoidal F-5 supersonic wings (wingspan 8.20 m, straight trailing edge!)
    parts.extend(
        _build_wing_pair(
            "KwWing",
            root_spec=(0.62, -0.65, 2.65, 1.56, 0.20),
            mid_spec=(2.40, 0.42, 2.65, 1.54, 0.14),
            tip_spec=(4.05, 1.42, 2.65, 1.50, 0.08),
            mat_name="Paint_Tan",
        )
    )
    # Olive camo overlay panels on mid-wings + wingtip missile launch rails & twin AIM-9/Fattah missiles!
    for side in (-1.0, 1.0):
        parts.append(_box_air(f"KwTipRail_{side}", side * 4.08 - 0.06, side * 4.08 + 0.06, 1.10, 2.88, 1.46, 1.56, "Dark_Metal", 0.015))
        parts.extend(_build_missile(f"KwTipAam_{side}_", (side * 4.18, 1.65, 1.51), length=2.85, radius=0.072, fin_span=0.38, body_mat="Paint_Ordnance", nose_mat="Dark_Metal"))
        # Underwing pylons + 2 Yasin guided glide bombs (matches Iran's Kowsar weapon in iran.json!)
        px = side * 2.15
        parts.append(_box_air(f"KwPylon_{side}", px - 0.06, px + 0.06, 0.55, 2.05, 1.18, 1.52, "Dark_Metal"))
        parts.extend(_build_missile(f"KwYasin_{side}_", (px, 1.25, 1.02), length=2.45, radius=0.14, fin_span=0.58, body_mat="Paint_Olive", nose_mat="Paint_DarkGrey"))

    # Centerline ventral fuel tank
    parts.append(_cyl_air("KwCenterTank", (0.0, -0.85, 0.94), (0.0, 2.45, 0.94), 0.22, 0.22, 14, "Paint_LightGrey"))
    parts.append(_cyl_air("KwTankNose", (0.0, -1.45, 0.94), (0.0, -0.85, 0.94), 0.04, 0.22, 12, "Paint_LightGrey"))
    parts.append(_cyl_air("KwTankTail", (0.0, 2.45, 0.94), (0.0, 3.05, 0.94), 0.22, 0.04, 12, "Paint_LightGrey"))

    # ICONIC SAEQEH / KOWSAR TWIN OUTWARD-CANTED VERTICAL TAIL FINS (F-5 twin-tail silhouette!)
    for side in (-1.0, 1.0):
        parts.append(
            _build_fin(
                f"KwTwinTail_{side}",
                root_xyz_le=(side * 0.42, 3.75, 1.98),
                root_chord=2.85,
                root_th=0.13,
                tip_xyz_le=(side * 1.48, 5.45, 4.02),
                tip_chord=1.18,
                tip_th=0.06,
                mat_name="Paint_Olive",
            )
        )
    # Low all-moving swept horizontal stabilators
    parts.extend(
        _build_wing_pair(
            "KwHStab",
            root_spec=(0.48, 4.45, 6.55, 1.58, 0.11),
            tip_spec=(2.58, 5.65, 6.72, 1.54, 0.055),
            mat_name="Paint_Tan",
        )
    )
    # Twin close-set J85 afterburner exhaust nozzles
    for side in (-1.0, 1.0):
        nx = side * 0.28
        parts.append(_cyl_air(f"KwNoz_{side}", (nx, 6.75, 1.68), (nx, 7.32, 1.68), 0.25, 0.21, 14, "Exhaust"))
        parts.append(_cyl_air(f"KwNozInner_{side}", (nx, 7.28, 1.68), (nx, 7.36, 1.68), 0.17, 0.17, 12, "Paint_DarkGrey"))

    body = join_objects(parts, "KowsarJet")
    # Flush Team_Stripe tactical bands across the trapezoidal F-5 wings
    body = _add_team_wing_stripes(
        body, y_pos=1.78, x_inner=1.55, x_outer=3.35, z_top=1.64, thickness=0.022, width_y=0.58
    )

    cr = (
        "Derived from 'Su17' by manilov.ap "
        "(https://sketchfab.com/3d-models/su17-a5dfc3d488c8441c8468a75ffad1ab75, CC BY 4.0) "
        "retractable Wheel_Nose/Wheel_L/Wheel_R landing gear + original CC0 Blender HESA Kowsar / "
        "Saeqeh twin-tail F-5 supersonic fuselage, tandem canopy, side intakes, trapezoidal wings, "
        "canted twin vertical tails and Yasin guided bombs for Aegis Protocol."
    )
    return _export_aircraft("kowsar", body, [w_nose, w_left, w_right], cr, max_tris=35000)


BUILDERS = {
    "switchblade600": build_switchblade600,
    "ababil3": build_ababil3,
    "shahed129": build_shahed129,
    "kowsar": build_kowsar,
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    only = None
    for i, a in enumerate(argv):
        if a == "--only" and i + 1 < len(argv):
            only = {x.strip() for x in argv[i + 1].split(",") if x.strip()}
    results = {}
    for role, fn in BUILDERS.items():
        if only is not None and role not in only:
            continue
        print(f"\n================ BUILDING {role} ================")
        results[role] = fn()
    META_OUT.parent.mkdir(parents=True, exist_ok=True)
    if META_OUT.exists() and only is not None:
        prev = json.loads(META_OUT.read_text(encoding="utf-8"))
        prev.update(results)
        results = prev
    META_OUT.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print("\n=== SUMMARY ===")
    for role, r in results.items():
        print(
            f"  {role:16s} HQ={r['tris_hq']:5d} LOD1={r['tris_lod1']:5d} "
            f"({r['lod1_pct']:4.1f}%) size_m={r['size_m']}"
        )


if __name__ == "__main__":
    main()
