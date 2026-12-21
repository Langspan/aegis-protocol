#!/usr/bin/env python3
"""Headless Blender 5.3 kitbash pipeline for Pass K2A — 10 derived Europe & Turkey
vehicles built strictly from already-committed CC BY 4.0 repo donors plus original
CC0 Blender hard-surface geometry.

Built roles (LOD0 <= 40k tris, LOD1 35-55% 1-surface Vehicle_LOD1_Atlas + ShadowProxy,
Godot prefabs under assets/models/vehicles/prefabs/):
  1. borsuk      (Poland)  - BWP Borsuk amphibious IFV (ZSSW-30 unmanned turret + Spike-LR)
  2. krab        (Poland)  - AHS Krab 155 mm L/52 SPH (K9 hull + AS-90 Braveheart turret)
  3. ajax_ifv    (UK)      - Ajax Armored Recon IFV (heavy boxy 7-wheel ASCOD-2 + 40mm CT40)
  4. as90        (UK)      - AS-90 155 mm L/39 SPH (slab hull + blocky turret + stocky L/39)
  5. stormer_hvm (UK)      - Alvis Stormer HVM (compact CVR(T) chassis + 8-tube Starstreak)
  6. puma_ifv    (Germany) - SPz Puma IFV (Level-C wedge armor + offset remote 30mm + MELLS)
  7. tulpar_ifv  (Turkey)  - Otokar Tulpar IFV (7-wheel hull + Mizrak-30 turret + OMTAS)
  8. korkut_aa   (Turkey)  - ASELSAN Korkut SPAAG (ACV-30 hull + central twin-35 + roof radar)
  9. firtina     (Turkey)  - T-155 Firtina 155 mm L/52 SPH (K9 hull + wedge K9 turret + SARP)
 10. hisar_o     (Turkey)  - HISAR-O+ SAM Battery (bonneted Zetros 6x6 + 6 square VLS pods)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/build_kitbash_k2a.py -- [--only role1,role2]
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from process_sketchfab_vehicles import (
    VEHICLES_DIR,
    add_empty,
    assign_single_mat,
    bake_cross_part_color0,
    count_tris,
    decimate_obj,
    encode_lod1_atlas_and_shadow_proxies,
    export_scene_glb,
    finalize_and_export,
    fix_outward_normals,
    get_mat,
    join_objects,
    parent_keep_world,
    repivot_object,
    split_sharp_edges,
    total_tris,
    world_aabb,
    write_prefab,
)
from vehicle_detail_lib import DetailBuilder

ROOT = Path(__file__).resolve().parents[2]
META_OUT = Path(
    "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/kitbash_k2a_meta.json"
)


# ---------------------------------------------------------------------------
# Donor import & reusable CC0 hard-surface geometry helpers
# ---------------------------------------------------------------------------
def _import_donor_glb(rel_path, keep_names=None):
    """Imports an existing committed GLB cleanly with baked world transforms."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / rel_path))
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    kept = []
    for o in meshes:
        base_name = o.name.split(".")[0]
        if keep_names is not None and base_name not in keep_names:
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
        for idx, slot in enumerate(o.material_slots):
            if slot.material is not None:
                mname = slot.material.name.split(".")[0]
                o.data.materials[idx] = get_mat(mname)
        kept.append(o)
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    return kept


def _remap_materials(obj, mapping):
    for idx, slot in enumerate(obj.material_slots):
        if slot.material is None:
            continue
        base = slot.material.name.split(".")[0]
        if base in mapping:
            obj.data.materials[idx] = get_mat(mapping[base])


def _delete_faces(obj, pred):
    mesh = obj.data
    slot_names = [
        s.material.name.split(".")[0] if s.material else "" for s in obj.material_slots
    ]
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.faces.ensure_lookup_table()
    to_del = []
    for f in bm.faces:
        c = f.calc_center_median()
        mn = slot_names[f.material_index] if f.material_index < len(slot_names) else ""
        if pred(c, mn):
            to_del.append(f)
    if to_del:
        bmesh.ops.delete(bm, geom=to_del, context="FACES")
        bm.to_mesh(mesh)
    bm.free()
    mesh.validate(verbose=False)
    mesh.update()


def _extract_tracked_running_gear(
    rel_path,
    node_name,
    z_max_track,
    x_hub_min,
    z_hub_max,
    target_track_w,
    target_track_l,
    target_track_h,
    hub_paint_mat,
):
    """Extracts clean donor tracks, roadwheels & wheel hubs, centered at (0,0,0) and scaled."""
    objs = _import_donor_glb(rel_path, keep_names={node_name})
    gear = objs[0]
    _delete_faces(
        gear,
        lambda c, mn: not (
            (mn in ("Track", "Rubber") and c.z <= z_max_track)
            or (abs(c.x) >= x_hub_min and c.z <= z_hub_max)
        ),
    )
    # Remap any original Paint_* on roadwheel hubs to national paint
    paint_map = {
        "Paint_Tan": hub_paint_mat,
        "Paint_Sand": hub_paint_mat,
        "Paint_Olive": hub_paint_mat,
        "Paint_Green": hub_paint_mat,
        "Paint_Forest": hub_paint_mat,
        "Paint_GreyGreen": hub_paint_mat,
        "Paint_Drab": hub_paint_mat,
    }
    _remap_materials(gear, paint_map)
    x0, x1, y0, y1, z0, z1 = world_aabb([gear])
    cx = (x0 + x1) * 0.5
    cy = (y0 + y1) * 0.5
    sx = target_track_w / max(x1 - x0, 1e-4)
    sy = target_track_l / max(y1 - y0, 1e-4)
    sz = target_track_h / max(z1 - z0, 1e-4)
    for v in gear.data.vertices:
        v.co.x = (v.co.x - cx) * sx
        v.co.y = (v.co.y - cy) * sy
        v.co.z = (v.co.z - z0) * sz
    gear.data.update()
    gear.name = "RunningGear"
    return gear


def _new_obj_from_bm(name, bm, mat_name):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    assign_single_mat(obj, mat_name)
    return obj


def _box(name, x0, x1, y0, y1, z0, z1, mat_name, bevel=0.0):
    bm = bmesh.new()
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    m = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=min(bevel, min(sx, sy, sz) * 0.35),
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )
    return _new_obj_from_bm(name, bm, mat_name)


def _cyl(name, p0, p1, r1, r2, segs, mat_name):
    """Builds a capped cylinder/cone directly between world points p0 and p1."""
    bm = bmesh.new()
    p0 = Vector(p0)
    p1 = Vector(p1)
    vec = p1 - p0
    length = max(vec.length, 1e-4)
    mid = (p0 + p1) * 0.5
    rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    xform = Matrix.Translation(mid) @ rot
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=r1,
        radius2=r2,
        depth=length,
        matrix=xform,
    )
    return _new_obj_from_bm(name, bm, mat_name)


def _add_prism_loft(db, sections, mat="Paint_Olive", bevel=0.0):
    """Lofts a closed convex/faceted armor hull or turret across ordered Z-rings."""
    m_idx = db._m_idx(mat)
    rings = []
    for z, pts in sections:
        rings.append([db.bm.verts.new((x, y, z)) for x, y in pts])
    n = len(rings[0])
    new_faces = []
    f_bot = db.bm.faces.new(tuple(reversed(rings[0])))
    f_bot.material_index = m_idx
    new_faces.append(f_bot)
    f_top = db.bm.faces.new(tuple(rings[-1]))
    f_top.material_index = m_idx
    new_faces.append(f_top)
    for r_i in range(len(rings) - 1):
        r0, r1 = rings[r_i], rings[r_i + 1]
        for k in range(n):
            kn = (k + 1) % n
            f = db.bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = m_idx
            new_faces.append(f)
    bmesh.ops.recalc_face_normals(db.bm, faces=new_faces)
    if bevel > 0.0:
        edges = list({e for f in new_faces for e in f.edges})
        ret = bmesh.ops.bevel(
            db.bm,
            geom=edges,
            offset=bevel,
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )
        for f in ret.get("faces", []):
            f.material_index = m_idx


def _add_cyl_p0_p1(db, p0, p1, r1, r2=None, segs=12, mat="Gun_Metal"):
    """Adds a capped cylinder between p0 and p1 directly into a DetailBuilder."""
    p0 = Vector(p0)
    p1 = Vector(p1)
    vec = p1 - p0
    length = max(vec.length, 1e-4)
    mid = (p0 + p1) * 0.5
    rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    xform = Matrix.Translation(mid) @ rot
    rt = r1 if r2 is None else r2
    ret = bmesh.ops.create_cone(
        db.bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=r1,
        radius2=rt,
        depth=length,
        matrix=xform,
    )
    m_idx = db._m_idx(mat)
    for f in {f for v in ret["verts"] for f in v.link_faces}:
        f.material_index = m_idx


def _rotate_objs_about(objs, pivot, pitch_deg=0.0):
    """Rotates objects around X at `pivot` (positive pitch lifts -Y forward UP toward +Z)."""
    rot = Matrix.Rotation(math.radians(-pitch_deg), 4, "X")
    piv = Vector(pivot)
    xform = Matrix.Translation(piv) @ rot @ Matrix.Translation(-piv)
    for o in objs:
        for v in o.data.vertices:
            v.co = xform @ v.co
        o.data.update()


def _shift_objs(objs, dx=0.0, dy=0.0, dz=0.0):
    for o in objs:
        for v in o.data.vertices:
            v.co.x += dx
            v.co.y += dy
            v.co.z += dz
        o.data.update()


def _add_155mm_barrel(
    db,
    pivot_y,
    pivot_z,
    barrel_len,
    pitch_deg,
    paint_mat,
    has_recuperators=True,
    slotted_brake=True,
):
    """Builds an authentic 155 mm SPH cannon barrel from trunnion pivot along -Y pitched UP."""
    p0 = Vector((0.0, pivot_y, pivot_z))
    rad = math.radians(pitch_deg)
    fwd = Vector((0.0, -math.cos(rad), math.sin(rad)))
    up = Vector((0.0, math.sin(rad), math.cos(rad)))

    # Armored trunnion cradle & heavy stepped recoil sleeve
    _add_cyl_p0_p1(db, p0 - fwd * 0.15, p0 + fwd * 1.15, 0.24, 0.20, 14, paint_mat)
    _add_cyl_p0_p1(db, p0 + fwd * 1.12, p0 + fwd * 1.72, 0.19, 0.15, 14, "Steel_Dark")

    # Twin parallel upper/side recoil recuperator cylinders on cradle
    if has_recuperators:
        for sx in (-0.21, 0.21):
            rp0 = p0 + Vector((sx, 0.0, 0.0)) + up * 0.16 - fwd * 0.10
            rp1 = rp0 + fwd * 1.55
            _add_cyl_p0_p1(db, rp0, rp1, 0.075, 0.072, 10, "Steel_Dark")
            _add_cyl_p0_p1(db, rp1, rp1 + fwd * 0.12, 0.082, 0.065, 10, "Gun_Metal")

    # Main 155 mm heavy tapered tube
    tube_end = barrel_len - 0.56
    _add_cyl_p0_p1(db, p0 + fwd * 1.65, p0 + fwd * tube_end, 0.132, 0.106, 16, paint_mat)

    # Prominent mid-barrel cylindrical fume extractor / bore evacuator
    evac_s = barrel_len * 0.44
    evac_e = evac_s + 0.88
    _add_cyl_p0_p1(db, p0 + fwd * (evac_s - 0.12), p0 + fwd * evac_s, 0.126, 0.185, 16, paint_mat)
    _add_cyl_p0_p1(db, p0 + fwd * evac_s, p0 + fwd * evac_e, 0.185, 0.185, 16, paint_mat)
    _add_cyl_p0_p1(db, p0 + fwd * evac_e, p0 + fwd * (evac_e + 0.12), 0.185, 0.122, 16, paint_mat)

    # Heavy double-baffle / slotted artillery muzzle brake
    mb_s = barrel_len - 0.58
    mb_e = barrel_len
    mb_mid = p0 + fwd * ((mb_s + mb_e) * 0.5)
    rot_m = Euler((math.radians(-pitch_deg), 0.0, 0.0), "XYZ")
    if slotted_brake:
        # Wide angular NATO slotted double-baffle muzzle brake (Krab / Firtina / AS-90)
        db.add_box(
            (0.42, 0.56, 0.28),
            mb_mid,
            rot_deg=(math.degrees(rot_m.x), 0.0, 0.0),
            mat="Gun_Metal",
            bevel=0.025,
        )
        for off in (-0.13, 0.13):
            for sx in (-0.21, 0.21):
                db.add_box(
                    (0.04, 0.14, 0.16),
                    mb_mid + fwd * off + Vector((sx, 0.0, 0.0)),
                    rot_deg=(math.degrees(rot_m.x), 0.0, 0.0),
                    mat="Bore",
                )
    else:
        _add_cyl_p0_p1(db, p0 + fwd * mb_s, p0 + fwd * mb_e, 0.17, 0.18, 12, "Gun_Metal")
    # Dark muzzle bore face
    _add_cyl_p0_p1(db, p0 + fwd * (mb_e - 0.04), p0 + fwd * (mb_e + 0.03), 0.088, 0.088, 12, "Bore")
    return p0 + fwd * (mb_e + 0.05)


def _add_autocannon_barrel(db, pivot_pos, barrel_len, pitch_deg=1.5, calibre_r=0.042, mat="Gun_Metal", shroud_len=0.0, shroud_w=0.16, muzzle_box=False):
    """Builds a 30 mm / 40 mm IFV autocannon barrel from pivot_pos along -Y."""
    p0 = Vector(pivot_pos)
    rad = math.radians(pitch_deg)
    fwd = Vector((0.0, -math.cos(rad), math.sin(rad)))
    # Armored mantlet collar
    _add_cyl_p0_p1(db, p0 - fwd * 0.10, p0 + fwd * 0.42, calibre_r * 2.2, calibre_r * 1.6, 12, "Steel_Dark")
    # Optional rectangular thermal / structural shroud (40mm CT40 / Puma / ZSSW-30)
    if shroud_len > 0.0:
        db.add_box(
            (shroud_w, shroud_len, shroud_w * 0.92),
            p0 + fwd * (0.28 + shroud_len * 0.5),
            rot_deg=(-pitch_deg, 0.0, 0.0),
            mat="Steel_Dark",
            bevel=0.015,
        )
    # Main barrel tube
    _add_cyl_p0_p1(db, p0 + fwd * 0.35, p0 + fwd * (barrel_len - 0.18), calibre_r * 1.15, calibre_r * 0.88, 12, mat)
    # Muzzle brake or Puma rectangular ABM programmer
    mb_p = p0 + fwd * (barrel_len - 0.08)
    if muzzle_box:
        db.add_box(
            (calibre_r * 3.1, 0.24, calibre_r * 2.6),
            mb_p,
            rot_deg=(-pitch_deg, 0.0, 0.0),
            mat="Gun_Metal",
            bevel=0.012,
        )
    else:
        _add_cyl_p0_p1(db, p0 + fwd * (barrel_len - 0.20), p0 + fwd * barrel_len, calibre_r * 1.45, calibre_r * 1.45, 10, "Gun_Metal")
    _add_cyl_p0_p1(db, p0 + fwd * (barrel_len - 0.02), p0 + fwd * (barrel_len + 0.03), calibre_r * 0.68, calibre_r * 0.68, 8, "Bore")
    return p0 + fwd * (barrel_len + 0.04)


def _add_rcws_mg(db, base_pos, paint_mat="Paint_Drab", scale=1.0):
    """Adds a compact roof-mounted 12.7 mm RCWS / SARP / Protector station facing -Y."""
    p = Vector(base_pos)
    s = scale
    db.add_cyl(0.18 * s, 0.12 * s, p + Vector((0.0, 0.0, 0.06 * s)), mat="Steel_Dark", segs=12)
    db.add_box((0.28 * s, 0.34 * s, 0.24 * s), p + Vector((0.0, 0.02 * s, 0.22 * s)), mat=paint_mat, bevel=0.015 * s)
    # EO/IR sensor box on left side of RWS
    db.add_box((0.16 * s, 0.22 * s, 0.20 * s), p + Vector((0.20 * s, -0.02 * s, 0.24 * s)), mat="Steel_Dark", bevel=0.012 * s)
    db.add_box((0.10 * s, 0.04 * s, 0.10 * s), p + Vector((0.20 * s, -0.14 * s, 0.24 * s)), mat="Lens")
    # Ammo box on right side
    db.add_box((0.14 * s, 0.26 * s, 0.18 * s), p + Vector((-0.20 * s, 0.02 * s, 0.22 * s)), mat=paint_mat, bevel=0.01 * s)
    # 12.7 mm barrel
    _add_cyl_p0_p1(db, p + Vector((0.0, -0.12 * s, 0.28 * s)), p + Vector((0.0, -0.98 * s, 0.32 * s)), 0.026 * s, 0.020 * s, 8, "Gun_Metal")


def _add_atgm_twin_pod(db, center, paint_mat, accent_mat="Steel_Dark", pitch_deg=12.0, length=1.35, width=0.46, height=0.34):
    """Adds an elevated armored twin-tube ATGM launcher box (Spike-LR / MELLS / OMTAS)."""
    c = Vector(center)
    rot = (-pitch_deg, 0.0, 0.0)
    db.add_box((width, length, height), c, rot_deg=rot, mat=paint_mat, bevel=0.025)
    # Front armored shutter/tube caps + rear exhaust blast caps
    rad = math.radians(pitch_deg)
    fwd = Vector((0.0, -math.cos(rad), math.sin(rad)))
    for sx in (-width * 0.24, width * 0.24):
        fpt = c + Vector((sx, 0.0, 0.0)) + fwd * (length * 0.50)
        rpt = c + Vector((sx, 0.0, 0.0)) - fwd * (length * 0.50)
        _add_cyl_p0_p1(db, fpt - fwd * 0.02, fpt + fwd * 0.05, width * 0.19, width * 0.19, 10, accent_mat)
        _add_cyl_p0_p1(db, fpt + fwd * 0.04, fpt + fwd * 0.06, width * 0.13, width * 0.13, 8, "Bore")
        _add_cyl_p0_p1(db, rpt - fwd * 0.04, rpt + fwd * 0.02, width * 0.18, width * 0.18, 10, "Bore")


def _add_rear_spades(db, hull_rear_y, width_x=1.22, mat="Steel_Dark"):
    """Adds twin stowed rear artillery recoil spades for SPHs."""
    for sx in (-width_x, width_x):
        db.add_box((0.46, 0.16, 0.72), (sx, hull_rear_y + 0.12, 0.92), rot_deg=(10.0, 0.0, 0.0), mat=mat, bevel=0.02)
        db.add_box((0.14, 0.34, 0.22), (sx, hull_rear_y - 0.02, 1.18), mat=mat, bevel=0.015)


def _add_travel_lock(db, nose_y, deck_z, mat="Steel_Dark"):
    """Adds a folded/semi-raised front A-frame 155 mm barrel travel lock."""
    for sx in (-0.36, 0.36):
        _add_cyl_p0_p1(db, (sx, nose_y + 0.25, deck_z), (sx * 0.55, nose_y - 0.05, deck_z + 0.52), 0.045, 0.04, 8, mat)
    db.add_box((0.48, 0.18, 0.14), (0.0, nose_y - 0.05, deck_z + 0.52), mat=mat, bevel=0.015)


def _finalize_k2a(role, hull, turret, gun, muzzle_world, cr, extra_turret_children=None, hull_len_meas=0.0, no_weld_lod1=False):
    """Centers/grounds, repivots Hull/Turret/Gun/Muzzle, exports HQ/LOD1/prefab, records exact dims."""
    extra_turret_children = extra_turret_children or []
    all_parts = [hull, turret, gun] + list(extra_turret_children)
    for o in all_parts:
        if o is not hull:
            fix_outward_normals(o, weld_dist=0.0005)
    # Ground at Z=0, center X=0 and Y=0 across all parts
    ab = world_aabb(all_parts)
    dx = -(ab[0] + ab[1]) * 0.5
    dy = -(ab[2] + ab[3]) * 0.5
    dz = -ab[4]
    _shift_objs(all_parts, dx=dx, dy=dy, dz=dz)
    muzzle_shifted = Vector(muzzle_world) + Vector((dx, dy, dz))

    # Compute hull vs overall lengths after grounding for our exact dimensional report
    hb = world_aabb([hull])
    gb = world_aabb([gun])
    tb = world_aabb([turret])
    ab2 = world_aabb(all_parts)
    actual_hull_len = round(hb[3] - hb[2], 3) if hull_len_meas <= 0.0 else round(hull_len_meas, 3)
    actual_overall_len = round(ab2[3] - ab2[2], 3)
    actual_gun_overhang = round(max(0.0, hb[2] - gb[2]), 3)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (tb[2] + tb[3]) * 0.5, tb[4])))
    repivot_object(gun, Vector((0.0, gb[3] - 0.15, (gb[4] + gb[5]) * 0.5)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    for ch in extra_turret_children:
        cb = world_aabb([ch])
        repivot_object(ch, Vector(((cb[0] + cb[1]) * 0.5, (cb[2] + cb[3]) * 0.5, cb[4])))
        parent_keep_world(ch, turret)
    add_empty("Muzzle", muzzle_shifted, gun)

    meta = finalize_and_export(
        role,
        f"{role}_turret_hq.glb",
        f"{role}_turret_lod1.glb",
        0.43,
        cr,
        no_weld_lod1=no_weld_lod1,
    )
    meta["hull_len_m"] = actual_hull_len
    meta["overall_len_m"] = actual_overall_len
    meta["gun_overhang_m"] = actual_gun_overhang
    print(
        f"   DIMS {role:14s} | hull_L={actual_hull_len:.2f}m overall_L={actual_overall_len:.2f}m "
        f"overhang={actual_gun_overhang:.2f}m W={meta['size_m'][0]:.2f}m H={meta['size_m'][1]:.2f}m"
    )
    return meta


# ---------------------------------------------------------------------------
# 1. Poland — BWP Borsuk Amphibious IFV (ZSSW-30) -> borsuk
#    Real dims: Hull 7.60 m, Overall ~7.65 m, W 3.40 m, H 3.00 m (6 road wheels)
# ---------------------------------------------------------------------------
def build_borsuk():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/ifv_turret_hq.glb",
        "Hull",
        z_max_track=0.80,
        x_hub_min=1.26,
        z_hub_max=0.74,
        target_track_w=3.06,
        target_track_l=6.05,
        target_track_h=0.82,
        hub_paint_mat="Paint_Green",
    )
    # Shift running gear slightly rearward so the long amphibious boat nose projects forward!
    _shift_objs([gear], dy=0.22)

    hdb = DetailBuilder("BorsukHull", get_mat)
    # Lower hull belly tub between tracks
    hdb.add_box((2.16, 6.20, 0.62), (0.0, 0.15, 0.68), mat="Paint_Green", bevel=0.03)
    # Iconic BWP Borsuk long steeply-sloped amphibious boat hull (L=7.55 m: y=-3.82..+3.73)
    _add_prism_loft(
        hdb,
        [
            (0.84, [(-1.58, -3.55), (1.58, -3.55), (1.62, 3.68), (-1.62, 3.68)]),
            (1.36, [(-1.68, -3.82), (1.68, -3.82), (1.68, 3.72), (-1.68, 3.72)]),
            (1.88, [(-1.32, -2.18), (1.32, -2.18), (1.42, 3.55), (-1.42, 3.55)]),
        ],
        mat="Paint_Green",
        bevel=0.04,
    )
    # Buoyant modular floating side sponsons (signature wide amphibious Borsuk profile!)
    for sx in (-1.0, 1.0):
        hdb.add_box((0.26, 6.35, 0.56), (sx * 1.56, 0.18, 1.24), mat="Paint_Forest", bevel=0.03)
        hdb.add_box((0.14, 5.85, 0.30), (sx * 1.62, 0.25, 0.84), mat="Rubber", bevel=0.015)
        # Recessed front headlights in armored housings
        hdb.add_box((0.26, 0.14, 0.18), (sx * 1.18, -3.72, 1.38), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.18, 0.08, 0.12), (sx * 1.18, -3.79, 1.38), mat="Lamp")
        # Rear amphibious hydrojet waterjet shrouds (defining Borsuk cue!)
        hdb.add_cyl(0.24, 0.36, (sx * 0.98, 3.74, 1.04), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=12)
        hdb.add_cyl(0.16, 0.38, (sx * 0.98, 3.76, 1.04), rot_deg=(90, 0, 0), mat="Bore", segs=10)
    # Folded bow hydroplane trim vane on the steeply-sloped front glacis
    hdb.add_box((2.76, 0.10, 0.44), (0.0, -3.56, 1.48), rot_deg=(-54.0, 0.0, 0.0), mat="Paint_Forest", bevel=0.02)
    # Front-right engine deck louvers + driver cupola on front-left
    hdb.add_box((1.05, 1.45, 0.08), (-0.52, -1.35, 1.90), mat="Steel_Dark", bevel=0.015)
    for i in range(7):
        hdb.add_box((0.96, 0.07, 0.05), (-0.52, -1.92 + i * 0.19, 1.94), mat="Paint_Green")
    hdb.add_cyl(0.32, 0.12, (0.64, -1.55, 1.92), mat="Paint_Green", segs=12)
    hdb.add_box((0.46, 0.14, 0.10), (0.64, -1.84, 1.98), mat="Window")
    # Rear troop compartment ramp + roof hatches
    hdb.add_box((1.42, 0.12, 0.96), (0.0, 3.68, 1.32), mat="Paint_Forest", bevel=0.02)
    for sx in (-0.52, 0.52):
        hdb.add_box((0.56, 0.72, 0.08), (sx, 2.55, 1.90), mat="Paint_Forest", bevel=0.015)
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # ZSSW-30 Polish unmanned faceted turret (centered slightly rear of mid-hull: y=+0.38)
    ty = 0.38
    tz = 1.88
    tdb = DetailBuilder("BorsukTurret", get_mat)
    tdb.add_cyl(0.92, 0.10, (0.0, ty, tz + 0.04), mat="Steel_Dark", segs=18)
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-0.88, ty - 1.15), (0.88, ty - 1.15), (1.08, ty + 0.15), (0.94, ty + 1.35), (-0.94, ty + 1.35), (-1.08, ty + 0.15)]),
            (tz + 0.62, [(-0.62, ty - 0.88), (0.62, ty - 0.88), (0.84, ty + 0.15), (0.76, ty + 1.24), (-0.76, ty + 1.24), (-0.84, ty + 0.15)]),
        ],
        mat="Paint_Green",
        bevel=0.03,
    )
    # Right-side (-X in Blender facing -Y) elevated armored twin Spike-LR ATGM pod (ZSSW-30 hallmark!)
    _add_atgm_twin_pod(tdb, (-1.18, ty + 0.18, tz + 0.48), "Paint_Forest", "Steel_Dark", pitch_deg=14.0, length=1.32, width=0.44, height=0.38)
    # Dual roof EO/IR panoramic sights (commander GOD-1 tall sight + gunner GOC-1 sight)
    tdb.add_cyl(0.18, 0.42, (0.42, ty + 0.48, tz + 0.82), mat="Paint_Forest", segs=12)
    tdb.add_box((0.28, 0.28, 0.24), (0.42, ty + 0.46, tz + 1.02), mat="Steel_Dark", bevel=0.02)
    tdb.add_box((0.18, 0.06, 0.14), (0.42, ty + 0.31, tz + 1.02), mat="Lens")
    tdb.add_box((0.30, 0.36, 0.28), (-0.42, ty - 0.28, tz + 0.74), mat="Paint_Forest", bevel=0.02)
    tdb.add_box((0.18, 0.06, 0.14), (-0.42, ty - 0.47, tz + 0.74), mat="Lens")
    # 8x smoke dischargers on turret front cheeks
    tdb.add_smoke_launcher_bank((-0.94, ty - 0.64, tz + 0.42), yaw_deg=-25.0, tubes=4, mat="Paint_Green")
    tdb.add_smoke_launcher_bank((0.94, ty - 0.64, tz + 0.42), yaw_deg=25.0, tubes=4, mat="Paint_Green")
    turret = tdb.finish()
    turret.name = "Turret"

    # 30 mm Mk44S Bushmaster II autocannon (length 2.95 m from trunnion at y=ty-0.95 -> nose y=-3.90 -> 0.08 m overhang!)
    gdb = DetailBuilder("BorsukGun", get_mat)
    muzzle = _add_autocannon_barrel(
        gdb,
        (0.0, ty - 0.92, tz + 0.36),
        barrel_len=2.92,
        pitch_deg=1.5,
        calibre_r=0.044,
        mat="Gun_Metal",
        shroud_len=0.72,
        shroud_w=0.20,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived Polish BWP Borsuk amphibious IFV: 6-roadwheel tracked running gear from "
        "'M3 BRADLEY US infantry fighting vehicle' by DerpDude (mansoorsajidp, Sketchfab, CC BY 4.0) "
        "+ original CC0 Blender amphibious boat-nose hull, buoyant side sponsons, rear waterjets, "
        "ZSSW-30 unmanned turret, 30mm Mk44S Bushmaster II & twin Spike-LR ATGM pod."
    )
    return _finalize_k2a("borsuk", hull, turret, gun, muzzle, cr)


# ---------------------------------------------------------------------------
# 2. Poland — AHS Krab 155 mm L/52 SPH (K9 hull + AS-90 Braveheart turret) -> krab
#    Real dims: Hull 7.44 m, Overall 12.05 m (overhang 4.61 m), W 3.64 m, H 3.40 m
# ---------------------------------------------------------------------------
def build_krab():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/k2_turret_hq.glb",
        "Hull",
        z_max_track=1.06,
        x_hub_min=1.22,
        z_hub_max=0.92,
        target_track_w=3.44,
        target_track_l=6.92,
        target_track_h=0.98,
        hub_paint_mat="Paint_Green",
    )

    hdb = DetailBuilder("KrabHull", get_mat)
    # Solid lower belly tub
    hdb.add_box((2.36, 6.80, 0.72), (0.0, 0.0, 0.76), mat="Paint_Green", bevel=0.03)
    # K9 Thunder 7.44 m sloped glacis tracked hull (y = -3.72 .. +3.72)
    _add_prism_loft(
        hdb,
        [
            (0.92, [(-1.72, -3.55), (1.72, -3.55), (1.72, 3.66), (-1.72, 3.66)]),
            (1.36, [(-1.78, -3.72), (1.78, -3.72), (1.78, 3.72), (-1.78, 3.72)]),
            (1.74, [(-1.58, -2.52), (1.58, -2.52), (1.62, 3.66), (-1.62, 3.66)]),
        ],
        mat="Paint_Green",
        bevel=0.04,
    )
    # Heavy flat steel track mudguards & side stowage boxes
    for sx in (-1.0, 1.0):
        hdb.add_box((0.26, 7.12, 0.34), (sx * 1.66, 0.0, 1.18), mat="Paint_Forest", bevel=0.025)
        hdb.add_box((0.22, 2.25, 0.32), (sx * 1.64, -1.65, 1.50), mat="Paint_Forest", bevel=0.02)
        hdb.add_box((0.24, 0.14, 0.16), (sx * 1.32, -3.66, 1.44), mat="Lamp", bevel=0.01)
    # K9 front-left engine deck grille + front-right armored driver hood
    hdb.add_box((1.22, 1.72, 0.08), (0.58, -1.85, 1.76), mat="Steel_Dark", bevel=0.015)
    for i in range(8):
        hdb.add_box((1.14, 0.08, 0.05), (0.58, -2.55 + i * 0.20, 1.80), mat="Paint_Green")
    hdb.add_box((0.88, 1.05, 0.24), (-0.78, -2.02, 1.82), mat="Paint_Forest", bevel=0.03)
    hdb.add_box((0.52, 0.10, 0.12), (-0.78, -2.56, 1.86), mat="Window")
    _add_travel_lock(hdb, -3.52, 1.42, mat="Steel_Dark")
    _add_rear_spades(hdb, 3.70, width_x=1.18, mat="Steel_Dark")
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # AHS Krab AS-90 Braveheart rear turret (wide, chunky, chamfered upper edges, stepped side bustle bins)
    ty = 1.28
    tz = 1.74
    tdb = DetailBuilder("KrabTurret", get_mat)
    tdb.add_cyl(1.26, 0.10, (0.0, ty, tz + 0.04), mat="Steel_Dark", segs=20)
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-1.38, ty - 1.98), (1.38, ty - 1.98), (1.62, ty - 0.92), (1.62, ty + 2.38), (-1.62, ty + 2.38), (-1.62, ty - 0.92)]),
            (tz + 0.88, [(-1.34, ty - 1.90), (1.34, ty - 1.90), (1.60, ty - 0.86), (1.60, ty + 2.36), (-1.60, ty + 2.36), (-1.60, ty - 0.86)]),
            (tz + 1.28, [(-1.08, ty - 1.52), (1.08, ty - 1.52), (1.32, ty - 0.65), (1.32, ty + 2.18), (-1.32, ty + 2.18), (-1.32, ty - 0.65)]),
        ],
        mat="Paint_Green",
        bevel=0.04,
    )
    # Stepped Braveheart side stowage baskets & rear bustle rail
    for sx in (-1.0, 1.0):
        tdb.add_box((0.24, 2.35, 0.56), (sx * 1.70, ty + 0.85, tz + 0.58), mat="Paint_Forest", bevel=0.025)
    tdb.add_box((2.58, 0.34, 0.44), (0.0, ty + 2.52, tz + 0.68), mat="Steel_Dark", bevel=0.02)
    # Forward heavy armored gun mantlet collar
    tdb.add_box((1.06, 0.62, 0.74), (0.0, ty - 2.02, tz + 0.58), mat="Paint_Forest", bevel=0.04)
    # Twin roof hatches + Polish WKM-B 12.7 mm MG cupola
    tdb.add_cyl(0.36, 0.14, (0.68, ty - 0.35, tz + 1.32), mat="Paint_Forest", segs=12)
    _add_rcws_mg(tdb, (-0.72, ty - 0.18, tz + 1.28), paint_mat="Paint_Forest", scale=0.85)
    tdb.add_smoke_launcher_bank((-1.42, ty - 1.56, tz + 0.66), yaw_deg=-22.0, tubes=4, mat="Paint_Green")
    tdb.add_smoke_launcher_bank((1.42, ty - 1.56, tz + 0.66), yaw_deg=22.0, tubes=4, mat="Paint_Green")
    turret = tdb.finish()
    turret.name = "Turret"

    # 155 mm L/52 barrel: trunnion at y = ty - 1.95 = -0.67; overall length target 12.05 m
    # Hull rear is +3.72, so muzzle must reach y = 3.72 - 12.05 = -8.33 -> barrel_len = 7.72 m at +7 deg!
    gdb = DetailBuilder("KrabGun", get_mat)
    muzzle = _add_155mm_barrel(
        gdb,
        pivot_y=ty - 1.92,
        pivot_z=tz + 0.62,
        barrel_len=7.74,
        pitch_deg=7.0,
        paint_mat="Paint_Green",
        has_recuperators=True,
        slotted_brake=True,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived Polish AHS Krab 155mm L/52 SPH: 6-roadwheel tracked running gear from "
        "'K-2 Black Panther' by jjj0605 (pejucho, Sketchfab, CC BY 4.0) + original CC0 Blender "
        "K9-type sloped hull, travel lock, rear spades, AS-90 Braveheart turret, 12.7mm MG & 155mm L/52 gun."
    )
    return _finalize_k2a("krab", hull, turret, gun, muzzle, cr, hull_len_meas=7.44)


# ---------------------------------------------------------------------------
# 3. United Kingdom — Ajax Armored Recon IFV (ASCOD-2, 40 mm CT40) -> ajax_ifv
#    Real dims: Hull 7.35 m, Overall 7.62 m (overhang 0.27 m), W 3.40 m, H 3.32 m (7 road wheels)
# ---------------------------------------------------------------------------
def build_ajax_ifv():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/altay_turret_hq.glb",
        "Hull",
        z_max_track=1.08,
        x_hub_min=1.24,
        z_hub_max=0.96,
        target_track_w=3.16,
        target_track_l=6.55,
        target_track_h=0.92,
        hub_paint_mat="Paint_Drab",
    )

    hdb = DetailBuilder("AjaxHull", get_mat)
    hdb.add_box((2.18, 6.60, 0.68), (0.0, 0.0, 0.72), mat="Paint_Drab", bevel=0.03)
    # BIG, BOXY, heavy slab-sided British Ajax hull (7.35 m long: y=-3.68..+3.67, high roof z=2.04!)
    _add_prism_loft(
        hdb,
        [
            (0.88, [(-1.66, -3.52), (1.66, -3.52), (1.66, 3.64), (-1.66, 3.64)]),
            (1.42, [(-1.70, -3.68), (1.70, -3.68), (1.70, 3.67), (-1.70, 3.67)]),
            (2.04, [(-1.58, -2.55), (1.58, -2.55), (1.62, 3.58), (-1.62, 3.58)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Thick vertical segmented modular composite armor side skirts (Ajax signature chunky sides!)
    for sx in (-1.0, 1.0):
        for seg_i in range(5):
            sy = -2.65 + seg_i * 1.32
            hdb.add_box((0.18, 1.24, 0.96), (sx * 1.68, sy, 1.38), mat="Paint_Olive", bevel=0.025)
        hdb.add_box((0.28, 0.16, 0.18), (sx * 1.28, -3.64, 1.46), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.20, 0.08, 0.12), (sx * 1.28, -3.72, 1.46), mat="Lamp")
        # Rear external stowage panniers
        hdb.add_box((0.32, 1.10, 0.56), (sx * 1.56, 3.05, 1.62), mat="Paint_Drab", bevel=0.02)
    # Prominent front-right ASCOD-2 louvered engine exhaust deck + left driver cupola
    hdb.add_box((1.16, 1.62, 0.10), (-0.58, -1.78, 2.06), mat="Steel_Dark", bevel=0.015)
    for i in range(8):
        hdb.add_box((1.08, 0.08, 0.06), (-0.58, -2.44 + i * 0.19, 2.11), mat="Paint_Drab")
    hdb.add_cyl(0.32, 0.12, (0.72, -2.05, 2.08), mat="Paint_Olive", segs=12)
    hdb.add_box((0.44, 0.12, 0.12), (0.72, -2.35, 2.14), mat="Window")
    # Heavy rear ramp door
    hdb.add_box((1.48, 0.14, 1.04), (0.0, 3.68, 1.42), mat="Paint_Olive", bevel=0.02)
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # Large boxy faceted Lockheed Martin Ajax turret (set mid-hull y=+0.18, roof z=2.84)
    ty = 0.18
    tz = 2.04
    tdb = DetailBuilder("AjaxTurret", get_mat)
    tdb.add_cyl(1.06, 0.10, (0.0, ty, tz + 0.04), mat="Steel_Dark", segs=18)
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-1.02, ty - 1.38), (1.02, ty - 1.38), (1.36, ty - 0.25), (1.32, ty + 1.55), (-1.32, ty + 1.55), (-1.36, ty - 0.25)]),
            (tz + 0.78, [(-0.88, ty - 1.18), (0.88, ty - 1.18), (1.22, ty - 0.20), (1.18, ty + 1.45), (-1.18, ty + 1.45), (-1.22, ty - 0.20)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Chunky side cheek armor slabs & rear bustle stowage cage
    for sx in (-1.0, 1.0):
        tdb.add_box((0.20, 1.65, 0.54), (sx * 1.32, ty + 0.52, tz + 0.44), mat="Paint_Olive", bevel=0.025)
    tdb.add_box((2.16, 0.42, 0.46), (0.0, ty + 1.72, tz + 0.50), mat="Steel_Dark", bevel=0.02)
    # Tall Orion primary panoramic recon sight (signature Ajax feature!) + Kongsberg Protector RWS
    tdb.add_cyl(0.22, 0.46, (0.58, ty + 0.28, tz + 1.00), mat="Paint_Olive", segs=12)
    tdb.add_box((0.36, 0.34, 0.28), (0.58, ty + 0.24, tz + 1.24), mat="Steel_Dark", bevel=0.02)
    tdb.add_box((0.24, 0.06, 0.16), (0.58, ty + 0.06, tz + 1.24), mat="Lens")
    _add_rcws_mg(tdb, (-0.58, ty + 0.62, tz + 0.78), paint_mat="Paint_Olive", scale=0.88)
    # 8x British smoke grenade dischargers on front cheeks
    tdb.add_smoke_launcher_bank((-1.14, ty - 0.85, tz + 0.46), yaw_deg=-24.0, tubes=4, mat="Paint_Drab")
    tdb.add_smoke_launcher_bank((1.14, ty - 0.85, tz + 0.46), yaw_deg=24.0, tubes=4, mat="Paint_Drab")
    turret = tdb.finish()
    turret.name = "Turret"

    # 40 mm CT40 cased-telescoped cannon with signature rectangular thermal base shroud!
    # Trunnion at y = ty - 1.20 = -1.02; barrel_len 2.94 -> tip y = -3.96 -> 0.28 m overhang (7.63 m overall!)
    gdb = DetailBuilder("AjaxGun", get_mat)
    muzzle = _add_autocannon_barrel(
        gdb,
        (0.0, ty - 1.18, tz + 0.42),
        barrel_len=2.92,
        pitch_deg=1.5,
        calibre_r=0.056,
        mat="Gun_Metal",
        shroud_len=1.08,
        shroud_w=0.28,
        muzzle_box=False,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived British Ajax Armored Recon IFV: 7-roadwheel tracked running gear from "
        "'Altay MBT' by Kellot (Sketchfab, CC BY 4.0) + original CC0 Blender heavy boxy ASCOD-2 "
        "hull with modular composite skirts, Lockheed Martin turret, 40mm CT40 cannon, Orion sight & RWS."
    )
    return _finalize_k2a("ajax_ifv", hull, turret, gun, muzzle, cr)


# ---------------------------------------------------------------------------
# 4. United Kingdom — AS-90 155 mm L/39 SPH -> as90
#    Real dims: Hull 7.20 m, Overall 9.07 m (L/39 overhang 1.87 m!), W 3.50 m, H 3.32 m
# ---------------------------------------------------------------------------
def build_as90():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/k2_turret_hq.glb",
        "Hull",
        z_max_track=1.06,
        x_hub_min=1.22,
        z_hub_max=0.92,
        target_track_w=3.34,
        target_track_l=6.62,
        target_track_h=0.96,
        hub_paint_mat="Paint_Drab",
    )

    hdb = DetailBuilder("AS90Hull", get_mat)
    hdb.add_box((2.28, 6.60, 0.72), (0.0, 0.0, 0.74), mat="Paint_Drab", bevel=0.03)
    # Distinct British AS-90 flat slab-sided 7.20 m steel hull (y = -3.60 .. +3.60)
    _add_prism_loft(
        hdb,
        [
            (0.90, [(-1.68, -3.48), (1.68, -3.48), (1.68, 3.56), (-1.68, 3.56)]),
            (1.42, [(-1.74, -3.60), (1.74, -3.60), (1.74, 3.60), (-1.74, 3.60)]),
            (1.78, [(-1.64, -2.92), (1.64, -2.92), (1.66, 3.58), (-1.66, 3.58)]),
        ],
        mat="Paint_Drab",
        bevel=0.035,
    )
    # Straight British heavy side track skirts + front-right engine louvres + front-left driver cab
    for sx in (-1.0, 1.0):
        hdb.add_box((0.20, 6.95, 0.42), (sx * 1.66, 0.0, 1.18), mat="Paint_Olive", bevel=0.02)
        hdb.add_box((0.24, 0.14, 0.16), (sx * 1.28, -3.56, 1.48), mat="Lamp", bevel=0.01)
    hdb.add_box((1.24, 1.68, 0.10), (-0.64, -2.02, 1.80), mat="Steel_Dark", bevel=0.015)
    for i in range(7):
        hdb.add_box((1.16, 0.08, 0.05), (-0.64, -2.64 + i * 0.21, 1.85), mat="Paint_Drab")
    hdb.add_box((0.86, 1.02, 0.24), (0.76, -2.28, 1.88), mat="Paint_Olive", bevel=0.025)
    hdb.add_box((0.50, 0.10, 0.12), (0.76, -2.80, 1.92), mat="Window")
    _add_travel_lock(hdb, -3.38, 1.46, mat="Steel_Dark")
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # Massive blocky British AS-90 rear-mounted turret (tall, wide, beveled upper chamfer)
    ty = 1.05
    tz = 1.78
    tdb = DetailBuilder("AS90Turret", get_mat)
    tdb.add_cyl(1.28, 0.10, (0.0, ty, tz + 0.04), mat="Steel_Dark", segs=20)
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-1.46, ty - 1.96), (1.46, ty - 1.96), (1.64, ty - 0.96), (1.64, ty + 2.48), (-1.64, ty + 2.48), (-1.64, ty - 0.96)]),
            (tz + 0.96, [(-1.42, ty - 1.88), (1.42, ty - 1.88), (1.62, ty - 0.90), (1.62, ty + 2.46), (-1.62, ty + 2.46), (-1.62, ty - 0.90)]),
            (tz + 1.28, [(-1.16, ty - 1.54), (1.16, ty - 1.54), (1.36, ty - 0.72), (1.36, ty + 2.30), (-1.36, ty + 2.30), (-1.36, ty - 0.72)]),
        ],
        mat="Paint_Drab",
        bevel=0.035,
    )
    # Iconic big twin side stowage cages & rear turret ammo door
    for sx in (-1.0, 1.0):
        tdb.add_box((0.26, 2.45, 0.58), (sx * 1.66, ty + 0.72, tz + 0.56), mat="Paint_Olive", bevel=0.02)
    tdb.add_box((1.38, 0.14, 0.88), (0.0, ty + 2.50, tz + 0.56), mat="Paint_Olive", bevel=0.02)
    # Heavy boxy front mantlet + twin roof commander/loader cupolas + pintle 7.62 mm GPMG
    tdb.add_box((1.10, 0.60, 0.76), (0.0, ty - 1.98, tz + 0.58), mat="Paint_Olive", bevel=0.035)
    tdb.add_cyl(0.38, 0.20, (-0.76, ty - 0.12, tz + 1.36), mat="Paint_Olive", segs=12)
    tdb.add_cyl(0.34, 0.14, (0.74, ty + 0.12, tz + 1.33), mat="Paint_Olive", segs=12)
    _add_cyl_p0_p1(tdb, (-0.76, ty - 0.30, tz + 1.48), (-0.76, ty - 1.05, tz + 1.54), 0.024, 0.018, 8, "Gun_Metal")
    tdb.add_smoke_launcher_bank((-1.48, ty - 1.58, tz + 0.68), yaw_deg=-20.0, tubes=5, mat="Paint_Drab")
    tdb.add_smoke_launcher_bank((1.48, ty - 1.58, tz + 0.68), yaw_deg=20.0, tubes=5, mat="Paint_Drab")
    turret = tdb.finish()
    turret.name = "Turret"

    # Stocky British 155 mm L/39 L31 cannon: overall target 9.07 m!
    # Hull rear is +3.60, so muzzle reaches y = 3.60 - 9.07 = -5.47 -> trunnion at y = ty - 1.92 = -0.87 -> barrel_len = 4.66 m at +8 deg!
    gdb = DetailBuilder("AS90Gun", get_mat)
    muzzle = _add_155mm_barrel(
        gdb,
        pivot_y=ty - 1.90,
        pivot_z=tz + 0.62,
        barrel_len=4.68,
        pitch_deg=8.0,
        paint_mat="Paint_Drab",
        has_recuperators=True,
        slotted_brake=True,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived British AS-90 155mm L/39 SPH: 6-roadwheel tracked running gear from "
        "'K-2 Black Panther' by jjj0605 (pejucho, Sketchfab, CC BY 4.0) + original CC0 Blender "
        "AS-90 flat-sided hull, blocky rear turret, side stowage cages & 155mm L/39 L31 howitzer."
    )
    return _finalize_k2a("as90", hull, turret, gun, muzzle, cr, hull_len_meas=7.20)


# ---------------------------------------------------------------------------
# 5. United Kingdom — Alvis Stormer HVM (Starstreak) -> stormer_hvm
#    Real dims: Hull 5.27 m, Overall 5.30 m, W 2.76 m, H 3.40 m (compact CVR(T) tracks!)
# ---------------------------------------------------------------------------
def build_stormer_hvm():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/apc_tracked_hq.glb",
        "apc_tracked_mesh",
        z_max_track=0.98,
        x_hub_min=0.95,
        z_hub_max=0.78,
        target_track_w=2.62,
        target_track_l=4.72,
        target_track_h=0.76,
        hub_paint_mat="Paint_Drab",
    )

    hdb = DetailBuilder("StormerHull", get_mat)
    hdb.add_box((1.72, 4.72, 0.56), (0.0, 0.0, 0.60), mat="Paint_Drab", bevel=0.025)
    # Compact low-slung Alvis CVR(T) Stormer sloped-nose tracked hull (L = 5.27 m: y=-2.64..+2.63)
    _add_prism_loft(
        hdb,
        [
            (0.72, [(-1.32, -2.52), (1.32, -2.52), (1.34, 2.60), (-1.34, 2.60)]),
            (1.22, [(-1.38, -2.64), (1.38, -2.64), (1.38, 2.63), (-1.38, 2.63)]),
            (1.78, [(-1.18, -1.05), (1.18, -1.05), (1.22, 2.52), (-1.22, 2.52)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Distinct flat track fenders, front-right ribbed engine louver deck & front-left driver hood
    for sx in (-1.0, 1.0):
        hdb.add_box((0.20, 4.92, 0.24), (sx * 1.28, 0.0, 0.96), mat="Paint_Olive", bevel=0.02)
        hdb.add_box((0.20, 0.14, 0.14), (sx * 1.02, -2.56, 1.24), mat="Lamp", bevel=0.01)
        # Side stowage bins along compact hull flanks
        hdb.add_box((0.18, 2.15, 0.36), (sx * 1.32, 0.92, 1.36), mat="Paint_Olive", bevel=0.02)
    hdb.add_box((0.92, 1.24, 0.06), (-0.48, -1.82, 1.50), rot_deg=(19.5, 0.0, 0.0), mat="Steel_Dark", bevel=0.012)
    for i in range(5):
        frac = (float(i) / 4.0) - 0.5
        hdb.add_box((0.86, 0.07, 0.04), (-0.48, -1.82 + frac * 0.96, 1.53 + frac * 0.34), rot_deg=(19.5, 0.0, 0.0), mat="Paint_Drab")
    hdb.add_box((0.68, 0.82, 0.22), (0.58, -1.42, 1.72), mat="Paint_Olive", bevel=0.025)
    hdb.add_box((0.46, 0.10, 0.14), (0.58, -1.84, 1.76), mat="Window")
    # Roof ADAD passive IR mast base just forward of launcher + rear crew door
    hdb.add_box((1.16, 0.12, 0.92), (0.0, 2.62, 1.24), mat="Paint_Olive", bevel=0.02)
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # Central Starstreak HVM pedestal turret (`Turret`) at y = +0.52, z = 1.78
    # Includes central ADAD passive infrared dome & optical tracking head between twin launcher pods!
    ty = 0.52
    tz = 1.78
    tdb = DetailBuilder("StormerTurret", get_mat)
    tdb.add_cyl(0.68, 0.18, (0.0, ty, tz + 0.09), mat="Steel_Dark", segs=16)
    # Central armored pedestal & yoke carrying the twin flanking 4-cell Starstreak pods
    tdb.add_box((0.72, 0.92, 0.82), (0.0, ty, tz + 0.54), mat="Paint_Drab", bevel=0.03)
    # Transverse trunnion bar connecting left & right 4-tube pods
    _add_cyl_p0_p1(tdb, (-0.72, ty, tz + 0.78), (0.72, ty, tz + 0.78), 0.10, 0.10, 12, "Steel_Dark")
    # Iconic central roof ADAD passive infrared sensor dome + laser-beam-riding sighting pod (H=3.40m!)
    tdb.add_cyl(0.24, 0.34, (0.0, ty - 0.08, tz + 1.12), mat="Paint_Olive", segs=14)
    tdb.add_cyl(0.27, 0.32, (0.0, ty - 0.08, tz + 1.44), mat="Steel_Dark", segs=16)
    tdb.add_cyl(0.28, 0.12, (0.0, ty - 0.08, tz + 1.44), mat="Lens", segs=16)
    tdb.add_cyl(0.24, 0.08, (0.0, ty - 0.08, tz + 1.62), r_top=0.14, mat="Paint_Drab", segs=14)
    # Front-mounted optical targeting sight box on turret pedestal
    tdb.add_box((0.36, 0.32, 0.30), (0.0, ty - 0.52, tz + 0.62), mat="Steel_Dark", bevel=0.02)
    tdb.add_box((0.24, 0.06, 0.18), (0.0, ty - 0.69, tz + 0.62), mat="Lens")
    turret = tdb.finish()
    turret.name = "Turret"

    # Signature twin 4-tube rectangular Starstreak HVM launcher pods (`Gun`, 8 missiles total, pitched +24 deg!)
    gpiv = Vector((0.0, ty, tz + 0.78))
    gun_parts = []
    for side in (-1.0, 1.0):
        px = side * 0.86
        # Armored rectangular 4-cell Starstreak missile box (2x2 tubes inside, 1.72 m long)
        gun_parts.append(
            _box(
                f"StPod_{side}",
                px - 0.30, px + 0.30,
                gpiv.y - 0.92, gpiv.y + 0.80,
                gpiv.z - 0.30, gpiv.z + 0.30,
                "Paint_Olive",
                bevel=0.03,
            )
        )
        # Mounting bracket to central yoke
        gun_parts.append(
            _box(
                f"StBrk_{side}",
                side * 0.34, side * 0.60,
                gpiv.y - 0.24, gpiv.y + 0.24,
                gpiv.z - 0.14, gpiv.z + 0.14,
                "Steel_Dark",
                0.015,
            )
        )
        # 4 distinct circular Starstreak missile canister tubes & caps per pod (8 total!)
        for ix in (-0.13, 0.13):
            for iz in (-0.13, 0.13):
                gun_parts.append(
                    _cyl(
                        f"StTubeF_{side}_{ix}_{iz}",
                        (px + ix, gpiv.y - 0.98, gpiv.z + iz),
                        (px + ix, gpiv.y - 0.88, gpiv.z + iz),
                        0.105, 0.105, 10, "Steel_Dark",
                    )
                )
                gun_parts.append(
                    _cyl(
                        f"StCapF_{side}_{ix}_{iz}",
                        (px + ix, gpiv.y - 1.00, gpiv.z + iz),
                        (px + ix, gpiv.y - 0.96, gpiv.z + iz),
                        0.075, 0.075, 8, "Band_Yellow",
                    )
                )
                gun_parts.append(
                    _cyl(
                        f"StCapR_{side}_{ix}_{iz}",
                        (px + ix, gpiv.y + 0.78, gpiv.z + iz),
                        (px + ix, gpiv.y + 0.86, gpiv.z + iz),
                        0.095, 0.095, 10, "Bore",
                    )
                )

    _rotate_objs_about(gun_parts, gpiv, pitch_deg=24.0)
    gun = join_objects(gun_parts, "Gun")
    gb = world_aabb([gun])
    muzzle = Vector((0.0, gb[2] - 0.04, gb[5] - 0.10))

    cr = (
        "Derived British Alvis Stormer HVM mobile air defense: compact tracked running gear from "
        "'Tracked Armored Carrier' by vinish.dev (https://vinish.dev/free-3d-models/armored-vehicles, "
        "CC BY 4.0) + original CC0 Blender CVR(T) sloped hull, ADAD passive IR dome & twin 4-tube "
        "Starstreak HVM missile launcher pods."
    )
    return _finalize_k2a("stormer_hvm", hull, turret, gun, muzzle, cr)


# ---------------------------------------------------------------------------
# 6. Germany — SPz Puma IFV (Level-C wedge armor + offset remote 30 mm + MELLS) -> puma_ifv
#    Real dims: Hull 7.33 m, Overall 7.60 m (overhang 0.27 m), W 3.70 m, H 3.06 m (6 road wheels)
# ---------------------------------------------------------------------------
def build_puma_ifv():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/ifv_turret_hq.glb",
        "Hull",
        z_max_track=0.80,
        x_hub_min=1.26,
        z_hub_max=0.74,
        target_track_w=3.20,
        target_track_l=6.00,
        target_track_h=0.84,
        hub_paint_mat="Paint_Olive",
    )

    hdb = DetailBuilder("PumaHull", get_mat)
    hdb.add_box((2.24, 6.20, 0.64), (0.0, 0.0, 0.68), mat="Paint_Olive", bevel=0.03)
    # SPz Puma aggressive sharp beak-nose wedge hull (7.33 m: y = -3.68 .. +3.65)
    _add_prism_loft(
        hdb,
        [
            (0.84, [(-1.54, -3.15), (1.54, -3.15), (1.60, 3.60), (-1.60, 3.60)]),
            (1.36, [(-1.62, -3.68), (1.62, -3.68), (1.66, 3.65), (-1.66, 3.65)]),
            (1.94, [(-1.46, -2.12), (1.46, -2.12), (1.52, 3.52), (-1.52, 3.52)]),
        ],
        mat="Paint_Olive",
        bevel=0.035,
    )
    # Defining SPz Puma Level-C FLARED ANGULAR WEDGE side composite armor skirts (W = 3.68 m!)
    for sx in (-1.0, 1.0):
        # Upper inward-beveled + lower outward-beveled wedge armor blocks along both flanks
        _add_prism_loft(
            hdb,
            [
                (0.76, [(sx * 1.62, -3.05), (sx * 1.76, -2.85), (sx * 1.76, 3.25), (sx * 1.62, 3.45)] if sx > 0 else [(sx * 1.76, -2.85), (sx * 1.62, -3.05), (sx * 1.62, 3.45), (sx * 1.76, 3.25)]),
                (1.24, [(sx * 1.62, -3.18), (sx * 1.84, -2.95), (sx * 1.84, 3.32), (sx * 1.62, 3.52)] if sx > 0 else [(sx * 1.84, -2.95), (sx * 1.62, -3.18), (sx * 1.62, 3.52), (sx * 1.84, 3.32)]),
                (1.76, [(sx * 1.50, -2.80), (sx * 1.66, -2.65), (sx * 1.66, 3.30), (sx * 1.50, 3.46)] if sx > 0 else [(sx * 1.66, -2.65), (sx * 1.50, -2.80), (sx * 1.50, 3.46), (sx * 1.66, 3.30)]),
            ],
            mat="Paint_Forest",
            bevel=0.025,
        )
        # Front beak bumper & headlights
        hdb.add_box((0.26, 0.14, 0.16), (sx * 1.18, -3.60, 1.42), mat="Lamp", bevel=0.01)
    # Front-right angled armored engine exhaust deck + driver periscopes on front-left
    hdb.add_box((1.08, 1.52, 0.08), (-0.54, -1.62, 1.96), mat="Steel_Dark", bevel=0.015)
    for i in range(7):
        hdb.add_box((0.98, 0.07, 0.05), (-0.54, -2.20 + i * 0.19, 2.00), mat="Paint_Olive")
    hdb.add_cyl(0.32, 0.10, (0.68, -1.78, 1.97), mat="Paint_Forest", segs=12)
    hdb.add_box((0.46, 0.12, 0.10), (0.68, -2.06, 2.02), mat="Window")
    # Distinctive Puma rear-right armored exhaust grille + rear troop ramp
    hdb.add_box((0.52, 0.92, 0.12), (-1.12, 2.75, 1.96), mat="Steel_Dark", bevel=0.015)
    hdb.add_box((1.44, 0.12, 0.96), (0.0, 3.65, 1.36), mat="Paint_Forest", bevel=0.02)
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # Compact low-profile ASYMMETRIC remote unmanned Puma turret (offset slightly left, +X in Blender!)
    ty = 0.25
    tz = 1.94
    tdb = DetailBuilder("PumaTurret", get_mat)
    tdb.add_cyl(0.86, 0.10, (0.0, ty, tz + 0.04), mat="Steel_Dark", segs=18)
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-0.78, ty - 1.24), (0.86, ty - 1.24), (1.02, ty - 0.10), (0.94, ty + 1.38), (-0.86, ty + 1.38), (-0.94, ty - 0.10)]),
            (tz + 0.62, [(-0.56, ty - 0.94), (0.64, ty - 0.94), (0.82, ty - 0.05), (0.76, ty + 1.24), (-0.68, ty + 1.24), (-0.74, ty - 0.05)]),
        ],
        mat="Paint_Olive",
        bevel=0.035,
    )
    # Defining Puma LEFT-SIDE (+X in Blender facing -Y) boxy twin-tube MELLS Spike-LR launcher pod!
    _add_atgm_twin_pod(tdb, (1.14, ty + 0.12, tz + 0.42), "Paint_Forest", "Steel_Dark", pitch_deg=12.0, length=1.36, width=0.46, height=0.40)
    # Tall PERI RTWL commander panoramic sight + cylindrical MUSS active soft-kill IR jammer!
    tdb.add_cyl(0.18, 0.36, (-0.42, ty + 0.38, tz + 0.80), mat="Paint_Forest", segs=12)
    tdb.add_box((0.28, 0.28, 0.24), (-0.42, ty + 0.35, tz + 1.00), mat="Steel_Dark", bevel=0.02)
    tdb.add_box((0.18, 0.06, 0.14), (-0.42, ty + 0.20, tz + 1.00), mat="Lens")
    # MUSS cylindrical IR jammer drum at rear-left of turret roof
    tdb.add_cyl(0.20, 0.26, (0.44, ty + 0.86, tz + 0.76), mat="Steel_Dark", segs=14)
    tdb.add_cyl(0.21, 0.08, (0.44, ty + 0.86, tz + 0.82), mat="Lens", segs=14)
    # Rear turret smoke grenade dispensers (characteristic Puma rear-facing/angled banks)
    tdb.add_smoke_launcher_bank((-0.88, ty - 0.72, tz + 0.38), yaw_deg=-26.0, tubes=4, mat="Paint_Olive")
    tdb.add_smoke_launcher_bank((0.88, ty - 0.72, tz + 0.38), yaw_deg=26.0, tubes=4, mat="Paint_Olive")
    turret = tdb.finish()
    turret.name = "Turret"

    # 30 mm MK30-2/ABM autocannon with distinctive rectangular ABM muzzle programmer!
    # Trunnion at y = ty - 1.02 = -0.77; barrel_len 3.16 -> tip y = -3.93 -> 0.25 m overhang (7.58 m overall!)
    gdb = DetailBuilder("PumaGun", get_mat)
    muzzle = _add_autocannon_barrel(
        gdb,
        (0.06, ty - 1.02, tz + 0.34),
        barrel_len=3.14,
        pitch_deg=1.2,
        calibre_r=0.044,
        mat="Gun_Metal",
        shroud_len=0.82,
        shroud_w=0.22,
        muzzle_box=True,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived German SPz Puma IFV: 6-roadwheel tracked running gear from "
        "'M3 BRADLEY US infantry fighting vehicle' by DerpDude (mansoorsajidp, Sketchfab, CC BY 4.0) "
        "+ original CC0 Blender Level-C wedge-armored hull, remote unmanned turret, 30mm MK30-2/ABM "
        "cannon, left-side twin MELLS Spike-LR launcher, PERI RTWL sight & MUSS jammer."
    )
    return _finalize_k2a("puma_ifv", hull, turret, gun, muzzle, cr)


# ---------------------------------------------------------------------------
# 7. Turkey — Otokar Tulpar IFV (7-wheel hull + Mizrak-30 + OMTAS) -> tulpar_ifv
#    Real dims: Hull 7.20 m, Overall 7.35 m (overhang 0.15 m), W 3.45 m, H 2.98 m (7 road wheels)
# ---------------------------------------------------------------------------
def build_tulpar_ifv():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/altay_turret_hq.glb",
        "Hull",
        z_max_track=1.08,
        x_hub_min=1.24,
        z_hub_max=0.96,
        target_track_w=3.20,
        target_track_l=6.42,
        target_track_h=0.90,
        hub_paint_mat="Paint_Tan",
    )

    hdb = DetailBuilder("TulparHull", get_mat)
    hdb.add_box((2.20, 6.45, 0.66), (0.0, 0.0, 0.70), mat="Paint_Tan", bevel=0.03)
    # Otokar Tulpar sleek angular 7.20 m tracked IFV hull (y = -3.60 .. +3.60)
    _add_prism_loft(
        hdb,
        [
            (0.86, [(-1.64, -3.44), (1.64, -3.44), (1.66, 3.55), (-1.66, 3.55)]),
            (1.36, [(-1.72, -3.60), (1.72, -3.60), (1.72, 3.60), (-1.72, 3.60)]),
            (1.94, [(-1.46, -2.18), (1.46, -2.18), (1.50, 3.48), (-1.50, 3.48)]),
        ],
        mat="Paint_Tan",
        bevel=0.04,
    )
    # Bolted modular composite side armor skirts (distinctive Turkish khaki-tan + drab contrast!)
    for sx in (-1.0, 1.0):
        for seg_i in range(6):
            sy = -2.65 + seg_i * 1.06
            hdb.add_box((0.16, 0.98, 0.78), (sx * 1.68, sy, 1.24), mat="Paint_Drab", bevel=0.02)
        # Twin recessed armored headlight housings on nose corners
        hdb.add_box((0.30, 0.16, 0.20), (sx * 1.26, -3.54, 1.40), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.20, 0.08, 0.12), (sx * 1.26, -3.63, 1.40), mat="Lamp")
    # Front-right angled powerpack louver deck + front-left driver hatch/vision blocks
    hdb.add_box((1.12, 1.54, 0.08), (-0.54, -1.62, 1.96), mat="Steel_Dark", bevel=0.015)
    for i in range(7):
        hdb.add_box((1.02, 0.08, 0.05), (-0.54, -2.20 + i * 0.19, 2.00), mat="Paint_Tan")
    hdb.add_cyl(0.32, 0.10, (0.68, -1.72, 1.97), mat="Paint_Drab", segs=12)
    hdb.add_box((0.46, 0.12, 0.10), (0.68, -2.00, 2.02), mat="Window")
    hdb.add_box((1.42, 0.12, 0.96), (0.0, 3.60, 1.36), mat="Paint_Drab", bevel=0.02)
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # Otokar Mizrak-30 low-profile angular hexagonal unmanned turret
    ty = 0.22
    tz = 1.94
    tdb = DetailBuilder("TulparTurret", get_mat)
    tdb.add_cyl(0.92, 0.10, (0.0, ty, tz + 0.04), mat="Steel_Dark", segs=18)
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-0.88, ty - 1.18), (0.88, ty - 1.18), (1.16, ty - 0.12), (1.02, ty + 1.32), (-1.02, ty + 1.32), (-1.16, ty - 0.12)]),
            (tz + 0.62, [(-0.64, ty - 0.90), (0.64, ty - 0.90), (0.92, ty - 0.08), (0.82, ty + 1.20), (-0.82, ty + 1.20), (-0.92, ty - 0.08)]),
        ],
        mat="Paint_Tan",
        bevel=0.035,
    )
    # Right-side (-X in Blender facing -Y) elevated armored twin OMTAS ATGM missile pod!
    _add_atgm_twin_pod(tdb, (-1.24, ty + 0.10, tz + 0.44), "Paint_Drab", "Steel_Dark", pitch_deg=15.0, length=1.34, width=0.46, height=0.38)
    # Independent stabilized commander & gunner sights
    tdb.add_cyl(0.18, 0.32, (0.44, ty + 0.36, tz + 0.78), mat="Paint_Drab", segs=12)
    tdb.add_box((0.26, 0.28, 0.22), (0.44, ty + 0.34, tz + 0.95), mat="Steel_Dark", bevel=0.02)
    tdb.add_box((0.18, 0.06, 0.12), (0.44, ty + 0.19, tz + 0.95), mat="Lens")
    tdb.add_box((0.28, 0.32, 0.24), (-0.42, ty - 0.30, tz + 0.70), mat="Paint_Drab", bevel=0.02)
    tdb.add_box((0.18, 0.06, 0.12), (-0.42, ty - 0.47, tz + 0.70), mat="Lens")
    tdb.add_smoke_launcher_bank((-1.02, ty - 0.68, tz + 0.42), yaw_deg=-24.0, tubes=4, mat="Paint_Tan")
    tdb.add_smoke_launcher_bank((1.02, ty - 0.68, tz + 0.42), yaw_deg=24.0, tubes=4, mat="Paint_Tan")
    turret = tdb.finish()
    turret.name = "Turret"

    # 30 mm Mizrak autocannon: trunnion at y = ty - 0.96 = -0.74; barrel_len 2.98 -> tip y = -3.72 -> 0.12 m overhang (7.32 m overall!)
    gdb = DetailBuilder("TulparGun", get_mat)
    muzzle = _add_autocannon_barrel(
        gdb,
        (0.0, ty - 0.96, tz + 0.34),
        barrel_len=2.98,
        pitch_deg=1.5,
        calibre_r=0.044,
        mat="Gun_Metal",
        shroud_len=0.68,
        shroud_w=0.20,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived Turkish Otokar Tulpar IFV: 7-roadwheel tracked running gear from "
        "'Altay MBT' by Kellot (Sketchfab, CC BY 4.0) + original CC0 Blender Tulpar sloped hull, "
        "bolted modular skirts, Mizrak-30 unmanned turret, 30mm autocannon & twin OMTAS ATGM pod."
    )
    return _finalize_k2a("tulpar_ifv", hull, turret, gun, muzzle, cr)


# ---------------------------------------------------------------------------
# 8. Turkey — ASELSAN Korkut SPAAG (ACV-30 hull + CENTRAL twin-35 + roof radar) -> korkut_aa
#    Real dims: Hull 7.00 m, Overall 7.45 m (overhang 0.45 m), W 3.18 m, H 3.55 m
# ---------------------------------------------------------------------------
def build_korkut_aa():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/ifv_turret_hq.glb",
        "Hull",
        z_max_track=0.80,
        x_hub_min=1.26,
        z_hub_max=0.74,
        target_track_w=2.96,
        target_track_l=5.95,
        target_track_h=0.82,
        hub_paint_mat="Paint_Drab",
    )

    hdb = DetailBuilder("KorkutHull", get_mat)
    hdb.add_box((2.06, 6.00, 0.64), (0.0, 0.0, 0.68), mat="Paint_Drab", bevel=0.03)
    # Tall boxy amphibious FNSS ACV-30 hull (L = 7.00 m: y = -3.50 .. +3.50, W = 3.16 m, H = 2.04 m)
    _add_prism_loft(
        hdb,
        [
            (0.84, [(-1.54, -3.30), (1.54, -3.30), (1.56, 3.46), (-1.56, 3.46)]),
            (1.42, [(-1.58, -3.50), (1.58, -3.50), (1.58, 3.50), (-1.58, 3.50)]),
            (2.04, [(-1.42, -2.28), (1.42, -2.28), (1.46, 3.44), (-1.46, 3.44)]),
        ],
        mat="Paint_Drab",
        bevel=0.035,
    )
    # Amphibious bow wave deflector trim vane + vertical side float-armor panels + rear waterjets!
    hdb.add_box((2.64, 0.10, 0.46), (0.0, -3.34, 1.50), rot_deg=(-48.0, 0.0, 0.0), mat="Paint_Tan", bevel=0.02)
    for sx in (-1.0, 1.0):
        hdb.add_box((0.14, 6.18, 0.66), (sx * 1.54, 0.08, 1.24), mat="Paint_Tan", bevel=0.02)
        hdb.add_box((0.24, 0.14, 0.16), (sx * 1.16, -3.44, 1.44), mat="Lamp", bevel=0.01)
        hdb.add_cyl(0.22, 0.34, (sx * 0.94, 3.52, 1.06), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=12)
        hdb.add_cyl(0.15, 0.36, (sx * 0.94, 3.54, 1.06), rot_deg=(90, 0, 0), mat="Bore", segs=10)
    # Front-right engine grille + front-left driver cupola
    hdb.add_box((1.02, 1.38, 0.08), (-0.50, -1.60, 2.06), mat="Steel_Dark", bevel=0.015)
    for i in range(6):
        hdb.add_box((0.94, 0.08, 0.05), (-0.50, -2.10 + i * 0.20, 2.10), mat="Paint_Drab")
    hdb.add_cyl(0.30, 0.10, (0.62, -1.78, 2.07), mat="Paint_Tan", segs=12)
    hdb.add_box((0.44, 0.12, 0.10), (0.62, -2.06, 2.12), mat="Window")
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # Compact central unmanned ASELSAN Korkut turret (totally different from Gepard's wide outboard pods!)
    ty = 0.35
    tz = 2.04
    tdb = DetailBuilder("KorkutTurret", get_mat)
    tdb.add_cyl(0.96, 0.10, (0.0, ty, tz + 0.04), mat="Steel_Dark", segs=18)
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-0.96, ty - 1.15), (0.96, ty - 1.15), (1.14, ty + 0.15), (1.02, ty + 1.38), (-1.02, ty + 1.38), (-1.14, ty + 0.15)]),
            (tz + 0.78, [(-0.80, ty - 0.95), (0.80, ty - 0.95), (0.98, ty + 0.15), (0.88, ty + 1.24), (-0.88, ty + 1.24), (-0.98, ty + 0.15)]),
        ],
        mat="Paint_Tan",
        bevel=0.035,
    )
    # Central armored gun slot housing + left-side electro-optical tracking sensor ball!
    tdb.add_box((0.76, 0.56, 0.56), (0.0, ty - 1.06, tz + 0.44), mat="Paint_Drab", bevel=0.03)
    tdb.add_cyl(0.18, 0.28, (0.58, ty - 0.18, tz + 0.92), mat="Steel_Dark", segs=12)
    tdb.add_box((0.32, 0.30, 0.26), (0.58, ty - 0.22, tz + 1.06), mat="Steel_Dark", bevel=0.02)
    tdb.add_box((0.20, 0.06, 0.14), (0.58, ty - 0.38, tz + 1.06), mat="Lens")
    tdb.add_smoke_launcher_bank((-0.98, ty - 0.65, tz + 0.46), yaw_deg=-22.0, tubes=4, mat="Paint_Drab")
    tdb.add_smoke_launcher_bank((0.98, ty - 0.65, tz + 0.46), yaw_deg=22.0, tubes=4, mat="Paint_Drab")
    turret = tdb.finish()
    turret.name = "Turret"

    # Roof-mounted ASELSAN 3D fire-control tracking radar (`AaRadarBar` — spins in EntityView!)
    rdb = DetailBuilder("KorkutRadar", get_mat)
    ry = ty + 0.48
    rz = tz + 0.78
    rdb.add_cyl(0.24, 0.24, (0.0, ry, rz + 0.12), mat="Steel_Dark", segs=14)
    # Iconic Korkut boxy/faceted white-grey radome/planar-array tracking radar on turret roof (H = 3.55 m!)
    rdb.add_box((0.86, 0.48, 0.52), (0.0, ry, rz + 0.46), mat="Paint_Tan", bevel=0.035)
    rdb.add_box((0.76, 0.10, 0.42), (0.0, ry - 0.25, rz + 0.46), mat="Radar", bevel=0.015)
    radar_bar = rdb.finish()
    radar_bar.name = "AaRadarBar"

    # Defining Korkut weapon: CLOSELY-SPACED CENTRAL TWIN 35 mm KDC-02 Oerlikon barrels (pitched +14 deg!)
    # Trunnion y = ty - 1.12 = -0.77; barrel_len 3.28 m pitched +14 deg -> tip y = -3.95 -> 0.45 m overhang (7.45 m overall!)
    gdb = DetailBuilder("KorkutGun", get_mat)
    rad = math.radians(14.0)
    fwd = Vector((0.0, -math.cos(rad), math.sin(rad)))
    muzzles = []
    for sx in (-0.17, 0.17):
        p0 = Vector((sx, ty - 1.08, tz + 0.46))
        # Twin parallel 35 mm fluted barrels + perforated cooling jackets + ATOM airburst muzzle velocity coils!
        _add_cyl_p0_p1(gdb, p0 - fwd * 0.10, p0 + fwd * 1.12, 0.088, 0.072, 12, "Steel_Dark")
        _add_cyl_p0_p1(gdb, p0 + fwd * 1.08, p0 + fwd * 2.98, 0.056, 0.044, 12, "Gun_Metal")
        # Prominent cylindrical ATOM airburst programming muzzle sleeve (Korkut signature!)
        _add_cyl_p0_p1(gdb, p0 + fwd * 2.92, p0 + fwd * 3.26, 0.074, 0.068, 12, "Paint_Drab")
        _add_cyl_p0_p1(gdb, p0 + fwd * 3.24, p0 + fwd * 3.30, 0.036, 0.036, 8, "Bore")
        muzzles.append(p0 + fwd * 3.32)
    # Cross-brace yoke tying the twin 35 mm barrels together near the cradle
    gdb.add_box((0.52, 0.24, 0.22), Vector((0.0, ty - 1.08, tz + 0.46)) + fwd * 0.45, rot_deg=(-14.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.015)
    gun = gdb.finish()
    gun.name = "Gun"
    muzzle = (muzzles[0] + muzzles[1]) * 0.5

    cr = (
        "Derived Turkish ASELSAN Korkut twin-35mm SPAAG: 6-roadwheel tracked running gear from "
        "'M3 BRADLEY US infantry fighting vehicle' by DerpDude (mansoorsajidp, Sketchfab, CC BY 4.0) "
        "+ original CC0 Blender amphibious FNSS ACV-30 hull, central unmanned twin-35mm KDC-02 turret "
        "with ATOM airburst muzzle programmers & roof-mounted 3D fire-control radar (AaRadarBar)."
    )
    return _finalize_k2a(
        "korkut_aa",
        hull,
        turret,
        gun,
        muzzle,
        cr,
        extra_turret_children=[radar_bar],
        hull_len_meas=7.00,
    )


# ---------------------------------------------------------------------------
# 9. Turkey — T-155 Firtina 155 mm L/52 SPH (K9 hull + angular wedge K9 turret + SARP) -> firtina
#    Real dims: Hull 7.44 m, Overall 12.00 m (overhang 4.56 m), W 3.48 m, H 3.43 m
# ---------------------------------------------------------------------------
def build_firtina():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/k2_turret_hq.glb",
        "Hull",
        z_max_track=1.06,
        x_hub_min=1.22,
        z_hub_max=0.92,
        target_track_w=3.34,
        target_track_l=6.92,
        target_track_h=0.96,
        hub_paint_mat="Paint_Tan",
    )

    hdb = DetailBuilder("FirtinaHull", get_mat)
    hdb.add_box((2.30, 6.80, 0.70), (0.0, 0.0, 0.74), mat="Paint_Tan", bevel=0.03)
    # K9/Firtina 7.44 m sloped hull in Turkish khaki-tan (`Paint_Tan` + `Paint_Drab` trim)
    _add_prism_loft(
        hdb,
        [
            (0.90, [(-1.66, -3.55), (1.66, -3.55), (1.68, 3.66), (-1.68, 3.66)]),
            (1.34, [(-1.74, -3.72), (1.74, -3.72), (1.74, 3.72), (-1.74, 3.72)]),
            (1.72, [(-1.54, -2.48), (1.54, -2.48), (1.58, 3.66), (-1.58, 3.66)]),
        ],
        mat="Paint_Tan",
        bevel=0.04,
    )
    for sx in (-1.0, 1.0):
        hdb.add_box((0.20, 7.12, 0.34), (sx * 1.64, 0.0, 1.16), mat="Paint_Drab", bevel=0.02)
        hdb.add_box((0.24, 0.14, 0.16), (sx * 1.28, -3.66, 1.42), mat="Lamp", bevel=0.01)
    # Front-left engine louvers + front-right driver hood + travel lock + rear spades
    hdb.add_box((1.20, 1.72, 0.08), (0.56, -1.84, 1.74), mat="Steel_Dark", bevel=0.015)
    for i in range(8):
        hdb.add_box((1.12, 0.08, 0.05), (0.56, -2.54 + i * 0.20, 1.78), mat="Paint_Tan")
    hdb.add_box((0.86, 1.04, 0.22), (-0.76, -2.02, 1.80), mat="Paint_Drab", bevel=0.03)
    hdb.add_box((0.50, 0.10, 0.12), (-0.76, -2.54, 1.84), mat="Window")
    _add_travel_lock(hdb, -3.52, 1.40, mat="Steel_Dark")
    _add_rear_spades(hdb, 3.70, width_x=1.14, mat="Steel_Dark")
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([gear, hull_body], "Hull")

    # Signature K9 / T-155 Firtina ANGULAR WEDGE-NOSED turret (sharply tapered front cheeks, sleeker than Krab/AS-90!)
    ty = 1.24
    tz = 1.72
    tdb = DetailBuilder("FirtinaTurret", get_mat)
    tdb.add_cyl(1.20, 0.10, (0.0, ty, tz + 0.04), mat="Steel_Dark", segs=20)
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-0.76, ty - 2.12), (0.76, ty - 2.12), (1.56, ty - 0.56), (1.56, ty + 2.28), (-1.56, ty + 2.28), (-1.56, ty - 0.56)]),
            (tz + 0.72, [(-0.72, ty - 2.02), (0.72, ty - 2.02), (1.52, ty - 0.52), (1.52, ty + 2.24), (-1.52, ty + 2.24), (-1.52, ty - 0.52)]),
            (tz + 1.12, [(-0.56, ty - 1.56), (0.56, ty - 1.56), (1.26, ty - 0.38), (1.26, ty + 2.06), (-1.26, ty + 2.06), (-1.26, ty - 0.38)]),
        ],
        mat="Paint_Tan",
        bevel=0.04,
    )
    # Rear bustle stowage rack & side APU/ammo boxes
    tdb.add_box((2.46, 0.44, 0.46), (0.0, ty + 2.48, tz + 0.58), mat="Steel_Dark", bevel=0.02)
    for sx in (-1.0, 1.0):
        tdb.add_box((0.20, 1.85, 0.48), (sx * 1.60, ty + 0.92, tz + 0.46), mat="Paint_Drab", bevel=0.02)
    # Heavy tapered gun mantlet + Firtina-II signature roof ASELSAN SARP 12.7 mm RCWS!
    tdb.add_box((0.92, 0.60, 0.68), (0.0, ty - 2.10, tz + 0.52), mat="Paint_Drab", bevel=0.035)
    tdb.add_cyl(0.34, 0.14, (0.64, ty + 0.12, tz + 1.16), mat="Paint_Drab", segs=12)
    _add_rcws_mg(tdb, (-0.64, ty + 0.08, tz + 1.12), paint_mat="Paint_Drab", scale=1.08)
    tdb.add_smoke_launcher_bank((-1.26, ty - 1.24, tz + 0.56), yaw_deg=-34.0, tubes=4, mat="Paint_Tan")
    tdb.add_smoke_launcher_bank((1.26, ty - 1.24, tz + 0.56), yaw_deg=34.0, tubes=4, mat="Paint_Tan")
    turret = tdb.finish()
    turret.name = "Turret"

    # 155 mm L/52 MKE cannon: overall target 12.00 m!
    # Hull rear is +3.72, muzzle reaches y = 3.72 - 12.00 = -8.28; trunnion at y = ty - 2.04 = -0.80 -> barrel_len = 7.56 m at +7 deg!
    gdb = DetailBuilder("FirtinaGun", get_mat)
    muzzle = _add_155mm_barrel(
        gdb,
        pivot_y=ty - 2.02,
        pivot_z=tz + 0.56,
        barrel_len=7.56,
        pitch_deg=7.0,
        paint_mat="Paint_Tan",
        has_recuperators=True,
        slotted_brake=True,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived Turkish T-155 Firtina 155mm L/52 SPH: 6-roadwheel tracked running gear from "
        "'K-2 Black Panther' by jjj0605 (pejucho, Sketchfab, CC BY 4.0) + original CC0 Blender "
        "K9-derived hull, angular wedge-nosed K9/Firtina turret, ASELSAN SARP 12.7mm RCWS & 155mm L/52 gun."
    )
    return _finalize_k2a("firtina", hull, turret, gun, muzzle, cr, hull_len_meas=7.44)


# ---------------------------------------------------------------------------
# 10. Turkey — HISAR-O+ SAM Battery (Mercedes-Benz Zetros 6x6 + 6 square VLS pods) -> hisar_o
#     Real dims: Truck L 9.20 m, W 3.45 m (deployed outriggers), H 6.55 m (6 VLS canisters at +82 deg)
# ---------------------------------------------------------------------------
def build_hisar_o():
    # Donor: bonneted 6x6 military truck cab & chassis from vinish.dev Military Fuel Tanker 6x6
    objs = _import_donor_glb("assets/models/vehicles/fuel_tanker_hq.glb")
    base = objs[0]
    _delete_faces(base, lambda c, mn: c.z > 2.66 or (c.y > -0.88 and c.z > 1.26))
    _remap_materials(base, {"Paint_Olive": "Paint_Drab"})
    x0, x1, y0, y1, z0, z1 = world_aabb([base])
    scale = 9.20 / max(y1 - y0, 1e-4)
    cx, cy = (x0 + x1) * 0.5, (y0 + y1) * 0.5
    for v in base.data.vertices:
        v.co.x = (v.co.x - cx) * scale
        v.co.y = (v.co.y - cy) * scale
        v.co.z = (v.co.z - z0) * scale
    base.data.update()

    # After scaling to 9.20 m: bonneted Zetros-like cab y = [-4.80, -0.95], rear frame y = [-0.95, +4.40], deck z ~ 1.36
    hdb = DetailBuilder("HisarOHull", get_mat)
    # Armored Mercedes Zetros nose bumper guard & flush radiator grille
    hdb.add_box((2.58, 0.34, 0.36), (0.0, -4.76, 0.96), mat="Steel_Dark", bevel=0.025)
    hdb.add_box((1.56, 0.14, 0.32), (0.0, -4.64, 1.24), mat="Steel_Dark", bevel=0.015)
    # Heavy flat steel launcher deck frame
    hdb.add_box((2.64, 5.42, 0.26), (0.0, 1.72, 1.32), mat="Steel_Dark", bevel=0.02)
    # Mid-chassis armored ASELSAN HISAR-O+ fire-control/power shelter behind the cab
    hdb.add_box((2.54, 1.62, 1.42), (0.0, -0.10, 2.12), mat="Paint_Drab", bevel=0.04)
    for sx in (-1.0, 1.0):
        hdb.add_box((0.08, 1.10, 0.68), (sx * 1.28, -0.08, 2.26), mat="Steel_Dark", bevel=0.015)
        # Side cable/comms cabinets along launcher bed
        hdb.add_box((0.32, 1.35, 0.44), (sx * 1.24, 1.55, 1.52), mat="Paint_Tan", bevel=0.02)
    # Compact folded data-link antenna mast on shelter roof (height well below canisters)
    _add_cyl_p0_p1(hdb, (0.76, -0.48, 2.82), (0.76, -0.48, 3.88), 0.06, 0.045, 10, "Steel_Dark")
    hdb.add_box((0.36, 0.24, 0.28), (0.76, -0.48, 3.98), mat="Radar", bevel=0.02)
    # 4 deployed wide hydraulic battery stabilizer outriggers (W = 3.45 m deployed!)
    for oy in (0.75, 4.18):
        hdb.add_box((3.28, 0.28, 0.24), (0.0, oy, 1.18), mat="Steel_Dark", bevel=0.02)
        for sx in (-1.56, 1.56):
            _add_cyl_p0_p1(hdb, (sx, oy, 0.08), (sx, oy, 1.32), 0.11, 0.11, 10, "Steel_Dark")
            hdb.add_box((0.36, 0.36, 0.10), (sx, oy, 0.05), mat="Steel_Dark", bevel=0.015)
    hull_body = hdb.finish()
    fix_outward_normals(hull_body, weld_dist=0.0005)
    hull = join_objects([base, hull_body], "Hull")

    # Rear launcher turntable & hydraulic erection base (`Turret`) centered cleanly over rear axles
    ty = 2.34
    tz = 1.46
    tdb = DetailBuilder("HisarOTurret", get_mat)
    tdb.add_cyl(1.12, 0.22, (0.0, ty, tz + 0.11), mat="Steel_Dark", segs=18)
    tdb.add_box((2.24, 2.18, 0.34), (0.0, ty + 0.12, tz + 0.36), mat="Paint_Drab", bevel=0.03)
    for sx in (-1.04, 1.04):
        tdb.add_box((0.24, 0.92, 0.86), (sx, ty + 0.56, tz + 0.84), mat="Paint_Drab", bevel=0.02)
        # Twin angled hydraulic erector pistons propping up the 6-cell vertical canister bank
        _add_cyl_p0_p1(tdb, (sx * 0.84, ty - 0.82, tz + 0.44), (sx * 0.84, ty - 0.02, tz + 2.42), 0.10, 0.08, 10, "Gun_Metal")
    turret = tdb.finish()
    turret.name = "Turret"

    # Signature ASELSAN HISAR-O+ 6-CELL (2 wide x 3 deep) SQUARE VERTICAL-LAUNCH CANISTER BANK (`Gun`)!
    # Built horizontal along -Y (4.65 m long) then erected to +82 deg near-vertical (total H = 6.8 m!)
    gpiv = Vector((0.0, ty + 0.54, tz + 0.82))
    gun_parts = [
        _box(
            "HoCradle",
            -1.02, 1.02,
            gpiv.y - 2.10, gpiv.y + 0.44,
            gpiv.z - 0.18, gpiv.z + 0.06,
            "Steel_Dark",
            bevel=0.02,
        )
    ]
    # 2 columns (X = ±0.42) x 3 rows (Z = 0.34, 0.96, 1.58 before rotation -> sits cleanly over rear bed!)
    for ix, sx in enumerate((-0.42, 0.42)):
        for iz, sz in enumerate((0.34, 0.96, 1.58)):
            # Square HISAR-O+ canister (0.58 x 0.58 m cross-section, 4.68 m long)
            gun_parts.append(
                _box(
                    f"HoCan_{ix}_{iz}",
                    sx - 0.29, sx + 0.29,
                    gpiv.y - 4.30, gpiv.y + 0.38,
                    gpiv.z + sz - 0.29, gpiv.z + sz + 0.29,
                    "Paint_Tan",
                    bevel=0.03,
                )
            )
            # 3 dark structural reinforcing collar bands per canister
            for by in (-3.65, -2.05, -0.45):
                gun_parts.append(
                    _box(
                        f"HoBand_{ix}_{iz}_{by:.1f}",
                        sx - 0.32, sx + 0.32,
                        gpiv.y + by - 0.10, gpiv.y + by + 0.10,
                        gpiv.z + sz - 0.32, gpiv.z + sz + 0.32,
                        "Paint_Drab",
                        bevel=0.015,
                    )
                )
            # Beveled top blowout cap + dark bottom hot-launch exhaust vent
            gun_parts.append(
                _box(
                    f"HoCap_{ix}_{iz}",
                    sx - 0.26, sx + 0.26,
                    gpiv.y - 4.44, gpiv.y - 4.28,
                    gpiv.z + sz - 0.26, gpiv.z + sz + 0.26,
                    "Steel_Dark",
                    bevel=0.03,
                )
            )
            gun_parts.append(
                _box(
                    f"HoVent_{ix}_{iz}",
                    sx - 0.22, sx + 0.22,
                    gpiv.y + 0.36, gpiv.y + 0.46,
                    gpiv.z + sz - 0.22, gpiv.z + sz + 0.22,
                    "Bore",
                )
            )

    # Erect 6-canister bank to +82 deg near-vertical 360-degree VLS posture!
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=82.0)
    gun = join_objects(gun_parts, "Gun")
    gb = world_aabb([gun])
    muzzle = Vector((0.0, (gb[2] + gb[3]) * 0.5, gb[5] + 0.08))

    cr = (
        "Derived Turkish ASELSAN HISAR-O+ SAM Battery: 6x6 bonneted truck cab & chassis from "
        "'Military Fuel Tanker 6x6' by vinish.dev (https://vinish.dev/free-3d-models/military-trucks-and-4x4s, "
        "CC BY 4.0) + original CC0 Blender Zetros bumper trim, mid-chassis fire-control shelter, "
        "4 deployed hydraulic outriggers & 6 near-vertical square HISAR-O+ VLS canisters (2x3 bank)."
    )
    return _finalize_k2a("hisar_o", hull, turret, gun, muzzle, cr, hull_len_meas=9.20)


BUILDERS = {
    "borsuk": build_borsuk,
    "krab": build_krab,
    "ajax_ifv": build_ajax_ifv,
    "as90": build_as90,
    "stormer_hvm": build_stormer_hvm,
    "puma_ifv": build_puma_ifv,
    "tulpar_ifv": build_tulpar_ifv,
    "korkut_aa": build_korkut_aa,
    "firtina": build_firtina,
    "hisar_o": build_hisar_o,
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    only = None
    if "--only" in argv:
        idx = argv.index("--only")
        if idx + 1 < len(argv):
            only = {r.strip() for r in argv[idx + 1].split(",") if r.strip()}

    results = {}
    if META_OUT.exists():
        try:
            results = json.loads(META_OUT.read_text())
        except Exception:
            results = {}

    for role, fn in BUILDERS.items():
        if only is not None and role not in only:
            continue
        print(f"\n=== Building K2A derived vehicle: {role} ===")
        results[role] = fn()

    META_OUT.parent.mkdir(parents=True, exist_ok=True)
    META_OUT.write_text(json.dumps(results, indent=2))
    print(f"\nWrote K2A metadata to {META_OUT}")


if __name__ == "__main__":
    main()
