#!/usr/bin/env python3
"""Headless Blender 5.3 kitbash pipeline for Pass K2B — 9 derived Europe & Turkey
wheeled vehicle and air models built strictly from already-committed CC BY 4.0 repo
donors plus original CC0 Blender hard-surface geometry.

Built roles (LOD0 <= 40k tris, LOD1 35-55% 1-surface atlas + ShadowProxy, +Z forward,
ground origin y=0):
  1. homar_k    - Polish Homar-K 8x8 Jelcz P882.57 MLRS (two 6-tube 239 mm Chunmoo pods)
  2. bohdana    - Ukrainian 2S22 Bohdana 6x6 bonneted truck 155 mm L/52 SPH (open rear gun)
  3. baba_yaga  - Ukrainian Baba Yaga heavy hexacopter bomber drone (6 spinning LiftProp_*)
  4. vbci       - French Nexter VBCI 8x8 IFV (25 mm M811 Dragar turret)
  5. caesar_sph - French Nexter CAESAR 6x6 cab-over 155 mm L/52 SPH (massive rear spade)
  6. fennek     - German KMW Fennek 4x4 low-profile recon car (extended BAA sensor mast)
  7. boxer_crv  - German ARTEC GTK Boxer CRV 8x8 (big mission module, 30 mm RCT30 turret)
  8. iris_t_slm - German Diehl IRIS-T SLM MAN 8x8 SAM launcher (8 vertical canisters)
  9. kirpi      - Turkish BMC Kirpi II 4x4 MRAP (bonneted V-hull + ASELSAN SARP 12.7 mm RCWS)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/build_kitbash_k2b.py -- [--only role1,role2]
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from process_realmodels4_b import _build_scale_aware_lod1_and_proxy
from process_sketchfab_aircraft import AIR_MATS, assign_air_mat
from process_sketchfab_vehicles import (
    VEHICLES_DIR,
    add_empty,
    assign_single_mat,
    bake_cross_part_color0,
    count_tris,
    decimate_obj,
    encode_lod1_atlas_and_shadow_proxies,
    export_scene_glb,
    fix_outward_normals,
    get_mat,
    join_objects,
    parent_keep_world,
    repivot_object,
    split_mesh_by_predicate,
    split_sharp_edges,
    total_tris,
    world_aabb,
    write_prefab,
)
from vehicle_detail_lib import DetailBuilder

ROOT = Path(__file__).resolve().parents[2]
AIRCRAFT_DIR = ROOT / "assets" / "models" / "aircraft"
META_OUT = Path(
    "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/kitbash_k2b_meta.json"
)

AIR_MATS.setdefault("Team_Stripe", ((0.18, 0.20, 0.22), 0.10, 0.64))
AIR_MATS.setdefault("Paint_Olive", ((0.075, 0.095, 0.055), 0.12, 0.68))
AIR_MATS.setdefault("Paint_DarkGrey", ((0.035, 0.038, 0.042), 0.18, 0.62))
AIR_MATS.setdefault("Paint_LightGrey", ((0.14, 0.16, 0.18), 0.12, 0.66))
AIR_MATS.setdefault("Dark_Metal", ((0.055, 0.060, 0.066), 0.48, 0.50))
AIR_MATS.setdefault("Band_Yellow", ((0.52, 0.38, 0.04), 0.08, 0.58))
AIR_MATS.setdefault("Blade", ((0.018, 0.020, 0.022), 0.18, 0.68))
AIR_MATS.setdefault("Glass", ((0.012, 0.024, 0.036), 0.40, 0.10))


# ---------------------------------------------------------------------------
# Shared geometry & donor helpers
# ---------------------------------------------------------------------------
def _reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _import_donor(rel_path, keep_names=None, prefix="Donor"):
    """Imports a committed GLB, bakes world transforms, keeps requested mesh nodes."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / rel_path))
    added = [o for o in bpy.data.objects if o not in before]
    result = {}
    for o in added:
        base_name = o.name.split(".")[0]
        want = o.type == "MESH" and (keep_names is None or base_name in keep_names)
        if not want:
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
        for i, slot in enumerate(o.material_slots):
            if slot.material is not None:
                mname = slot.material.name.split(".")[0]
                o.data.materials[i] = get_mat(mname)
        o.name = f"{prefix}_{base_name}"
        result[base_name] = o

    kept_set = set(result.values())
    for o in added:
        if o not in kept_set:
            bpy.data.objects.remove(o, do_unlink=True)
    return result


def _remap_mats(obj, mapping):
    if obj is None or obj.type != "MESH":
        return
    for i, slot in enumerate(obj.material_slots):
        if slot.material is None:
            continue
        base = slot.material.name.split(".")[0]
        if base in mapping:
            obj.data.materials[i] = get_mat(mapping[base])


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


def _transform_verts(obj, matrix):
    for v in obj.data.vertices:
        v.co = matrix @ v.co
    obj.data.update()


def _scale_shift_objs(objs, sx=1.0, sy=1.0, sz=1.0, dx=0.0, dy=0.0, dz=0.0):
    for o in objs:
        for v in o.data.vertices:
            v.co.x = v.co.x * sx + dx
            v.co.y = v.co.y * sy + dy
            v.co.z = v.co.z * sz + dz
        o.data.update()


def _scale_around(obj, pivot, sx, sy, sz):
    p = Vector(pivot)
    m = Matrix.Translation(p) @ Matrix.Diagonal((sx, sy, sz, 1.0)) @ Matrix.Translation(-p)
    _transform_verts(obj, m)


def _translate(obj, dx, dy, dz):
    _transform_verts(obj, Matrix.Translation((dx, dy, dz)))


def _rotate_objs_about(objs, pivot, pitch_deg=0.0):
    """Positive pitch lifts -Y nose UP toward +Z around X axis at `pivot`."""
    rot = Matrix.Rotation(math.radians(-pitch_deg), 4, "X")
    piv = Vector(pivot)
    xform = Matrix.Translation(piv) @ rot @ Matrix.Translation(-piv)
    for o in objs:
        _transform_verts(o, xform)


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
            bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES", clamp_overlap=True
        )
    return _new_obj_from_bm(name, bm, mat_name)


def _xform_box(name, size_xyz, xform, mat_name, bevel=0.0):
    bm = bmesh.new()
    sx, sy, sz = size_xyz
    m = xform @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES", clamp_overlap=True
        )
    return _new_obj_from_bm(name, bm, mat_name)


def _cyl(name, p0, p1, r1, r2, segs, mat_name):
    bm = bmesh.new()
    p0, p1 = Vector(p0), Vector(p1)
    vec = p1 - p0
    length = max(vec.length, 1e-4)
    mid = (p0 + p1) * 0.5
    rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=r1,
        radius2=r2,
        depth=length,
        matrix=Matrix.Translation(mid) @ rot,
    )
    return _new_obj_from_bm(name, bm, mat_name)


def _add_prism_loft(db, sections, mat="Paint_Olive", bevel=0.0):
    """Lofts a closed hull/turret solid across ordered Z-rings (CCW from above)."""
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
            db.bm, geom=edges, offset=bevel, segments=1, affect="EDGES", clamp_overlap=True
        )
        for f in ret.get("faces", []):
            f.material_index = m_idx


def _add_flush_quad(db, p0, p1, p2, p3, inset_u=0.12, inset_v=0.14, thick=0.035, mat="Window"):
    """Adds a flush extruded plate lying mathematically coplanar on quad (p0, p1, p2, p3)."""
    pts = [Vector(p0), Vector(p1), Vector(p2), Vector(p3)]
    m_idx = db._m_idx(mat)

    def _bilerp(u, v):
        bot = pts[0].lerp(pts[1], u)
        top = pts[3].lerp(pts[2], u)
        return bot.lerp(top, v)

    q = [
        _bilerp(inset_u, inset_v),
        _bilerp(1.0 - inset_u, inset_v),
        _bilerp(1.0 - inset_u, 1.0 - inset_v),
        _bilerp(inset_u, 1.0 - inset_v),
    ]
    n = (q[1] - q[0]).cross(q[3] - q[0]).normalized()
    # Ensure normal points upward/forward (away from hull interior around (0, 0, 1.1))
    mid = (q[0] + q[1] + q[2] + q[3]) * 0.25
    if n.dot(mid - Vector((0.0, 0.0, 1.1))) < 0.0:
        n = -n
        q = [q[3], q[2], q[1], q[0]]
    v_in = [db.bm.verts.new(p - n * 0.015) for p in q]
    v_out = [db.bm.verts.new(p + n * thick) for p in q]
    new_faces = [
        db.bm.faces.new(tuple(reversed(v_in))),
        db.bm.faces.new(tuple(v_out)),
    ]
    for k in range(4):
        kn = (k + 1) % 4
        new_faces.append(db.bm.faces.new((v_in[k], v_in[kn], v_out[kn], v_out[k])))
    for f in new_faces:
        f.material_index = m_idx
    bmesh.ops.recalc_face_normals(db.bm, faces=new_faces)


def _add_stabilizer_jacks(prefix, xs, y_pos, z_top, mat_body="Steel_Dark", mat_pad="Steel_Dark"):
    parts = []
    for i, x in enumerate(xs):
        parts.append(
            _cyl(f"{prefix}Leg{i}", (x, y_pos, 0.06), (x, y_pos, z_top), 0.085, 0.095, 10, mat_body)
        )
        parts.append(
            _box(
                f"{prefix}Pad{i}",
                x - 0.19,
                x + 0.19,
                y_pos - 0.19,
                y_pos + 0.19,
                0.00,
                0.08,
                mat_pad,
                0.015,
            )
        )
    return parts


def _clone_obj(src, new_name):
    copy = src.copy()
    copy.data = src.data.copy()
    copy.name = new_name
    bpy.context.collection.objects.link(copy)
    return copy


def _extract_typhoon_wheel_template(typh_hull):
    """Extracts one crisp circular off-road wheel from Typhoon-53949 MRAP Hull (FL wheel)."""
    w, rem = split_mesh_by_predicate(
        typh_hull,
        lambda c, p: abs(c.x - (-1.10)) < 0.25 and math.hypot(c.y - (-1.825), c.z - 0.585) < 0.62,
        "WheelTemplate",
        "TyphRem",
    )
    if w is None:
        raise RuntimeError("Failed to extract reference wheel from typhoon_mrap_turret_hq.glb")
    return w, rem


def _place_wheels_from_template(template_wheel, wheel_specs, hub_mat="Steel_Dark", max_tris=900):
    """Places scaled/positioned clones of `template_wheel` at each (name, x, y, z, width, diam)."""
    if count_tris(template_wheel) > max_tris:
        decimate_obj(template_wheel, max_tris, merge_thresh=0.002)
    wb0 = world_aabb([template_wheel])
    cx0, cy0, cz0 = (wb0[0] + wb0[1]) * 0.5, (wb0[2] + wb0[3]) * 0.5, (wb0[4] + wb0[5]) * 0.5
    w0, d0y, d0z = max(wb0[1] - wb0[0], 0.05), max(wb0[3] - wb0[2], 0.05), max(wb0[5] - wb0[4], 0.05)

    out = []
    for wname, tx, ty, tz, tw, td in wheel_specs:
        w = _clone_obj(template_wheel, wname)
        sx = tw / w0
        sy = td / d0y
        sz = td / d0z
        # Mirror X for right-side wheels so outer hub faces outward
        flip_x = tx > 0.0
        for v in w.data.vertices:
            lx = (v.co.x - cx0) * (-sx if flip_x else sx)
            ly = (v.co.y - cy0) * sy
            lz = (v.co.z - cz0) * sz
            v.co.x = tx + lx
            v.co.y = ty + ly
            v.co.z = tz + lz
        if flip_x:
            bm = bmesh.new()
            bm.from_mesh(w.data)
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
            bm.to_mesh(w.data)
            bm.free()
        w.data.update()
        w.data.materials.clear()
        w.data.materials.append(get_mat("Rubber"))
        w.data.materials.append(get_mat(hub_mat))
        w.data.materials.append(get_mat("Steel_Dark"))
        r_out = td * 0.5
        for p in w.data.polygons:
            rad = math.hypot(p.center.y - ty, p.center.z - tz)
            if rad < r_out * 0.30:
                p.material_index = 2
            elif rad < r_out * 0.56:
                p.material_index = 1
            else:
                p.material_index = 0
        out.append(w)
    bpy.data.objects.remove(template_wheel, do_unlink=True)
    return out


def _place_apc8x8_wheels(wheel_objs, axle_ys, track_x, wheel_w, wheel_d, hub_mat, max_tris=650):
    """Positions and scales the 8 separate Wheel_* meshes from ifv_8x8_hq.glb cleanly."""
    # Pick one clean wheel as template and clone for exact symmetry
    tmpl = wheel_objs[0]
    if count_tris(tmpl) > max_tris:
        decimate_obj(tmpl, max_tris, merge_thresh=0.002)
    wb0 = world_aabb([tmpl])
    cx0, cy0, cz0 = (wb0[0] + wb0[1]) * 0.5, (wb0[2] + wb0[3]) * 0.5, (wb0[4] + wb0[5]) * 0.5
    w0, d0y, d0z = max(wb0[1] - wb0[0], 0.05), max(wb0[3] - wb0[2], 0.05), max(wb0[5] - wb0[4], 0.05)
    tmpl_is_pos_x = cx0 > 0.0

    placed = []
    for idx, ay in enumerate(axle_ys, start=1):
        for side_lbl, sx_sign in (("L", -1.0), ("R", 1.0)):
            tx = sx_sign * track_x
            tz = wheel_d * 0.5
            w = _clone_obj(tmpl, f"Wheel_{idx}{side_lbl}")
            need_flip = (tx > 0.0) != tmpl_is_pos_x
            sx = wheel_w / w0
            sy = wheel_d / d0y
            sz = wheel_d / d0z
            for v in w.data.vertices:
                v.co.x = tx + (v.co.x - cx0) * (-sx if need_flip else sx)
                v.co.y = ay + (v.co.y - cy0) * sy
                v.co.z = tz + (v.co.z - cz0) * sz
            if need_flip:
                bm = bmesh.new()
                bm.from_mesh(w.data)
                bmesh.ops.reverse_faces(bm, faces=bm.faces)
                bm.to_mesh(w.data)
                bm.free()
            w.data.update()
            w.data.materials.clear()
            w.data.materials.append(get_mat("Rubber"))
            w.data.materials.append(get_mat(hub_mat))
            w.data.materials.append(get_mat("Steel_Dark"))
            r_out = wheel_d * 0.5
            for p in w.data.polygons:
                rad = math.hypot(p.center.y - ay, p.center.z - tz)
                if rad < r_out * 0.30:
                    p.material_index = 2
                elif rad < r_out * 0.56:
                    p.material_index = 1
                else:
                    p.material_index = 0
            placed.append(w)

    for orig in wheel_objs:
        bpy.data.objects.remove(orig, do_unlink=True)
    return placed


def _finalize_vehicle(role, hq_name, lod1_name, lod1_ratio, copyright_text, no_weld_lod1=False):
    """Exports HQ + exact-ratio 1-surface LOD1 + ShadowProxy + .tscn prefab."""
    mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in mesh_objs:
        split_sharp_edges(o, 42.0)
    mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]
    bake_cross_part_color0(mesh_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(mesh_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    tris_hq = total_tris(mesh_objs)
    if tris_hq > 40000:
        raise RuntimeError(f"{role} LOD0 exceeded 40k tris ({tris_hq})")

    hq_path = VEHICLES_DIR / hq_name
    export_scene_glb(hq_path, copyright_text)

    for o in mesh_objs:
        cur = count_tris(o)
        if cur < 80:
            continue
        target_t = max(40, int(cur * lod1_ratio))
        thresh_seq = (0.0001,) if no_weld_lod1 else (0.0001, 0.001, 0.004, 0.012, 0.020)
        for thresh in thresh_seq:
            if count_tris(o) <= int(cur * (lod1_ratio + 0.05)):
                break
            decimate_obj(o, target_t, merge_thresh=thresh)
        split_sharp_edges(o, 44.0)

    mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]
    bake_cross_part_color0(mesh_objs)
    proxies = encode_lod1_atlas_and_shadow_proxies(mesh_objs)
    tris_lod1 = total_tris(mesh_objs)
    sh_tris = total_tris(proxies)

    lod1_path = VEHICLES_DIR / lod1_name
    export_scene_glb(lod1_path, copyright_text)

    hq_rel = f"assets/models/vehicles/{hq_name}"
    lod1_rel = f"assets/models/vehicles/{lod1_name}"
    write_prefab(role, hq_rel, lod1_rel)
    pct = 100.0 * tris_lod1 / max(tris_hq, 1)
    nodes = sorted(o.name for o in bpy.data.objects)
    print(
        f"OK {role:14s} | HQ={tris_hq:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={tris_lod1:5d} ({pct:4.1f}% +{sh_tris}sh, {lod1_path.stat().st_size//1024:4d}KB) "
        f"| size_m={size_gltf} | nodes={nodes}"
    )
    return {
        "role": role,
        "path": f"res://{hq_rel}",
        "lod1": f"res://{lod1_rel}",
        "prefab": f"res://assets/models/vehicles/prefabs/{role}.tscn",
        "size_m": size_gltf,
        "tris_hq": tris_hq,
        "tris_lod1": tris_lod1,
        "lod1_pct": round(pct, 1),
    }


def _recenter_ground(objs):
    """Centers objects horizontally around X=0, Y=0 and grounds min_Z to 0.0; returns (dx, dy, dz)."""
    ab = world_aabb(objs)
    dx = -(ab[0] + ab[1]) * 0.5
    dy = -(ab[2] + ab[3]) * 0.5
    dz = -ab[4]
    _scale_shift_objs(objs, dx=dx, dy=dy, dz=dz)
    return dx, dy, dz


def _build_open_155_gun(prefix, gpiv, barrel_len, paint_mat, brake_style="slotted"):
    """Builds an accurate open-mount 155 mm L/52 artillery piece along -Y from trunnion `gpiv`.

    Real 155 mm L/52 barrel = 8.06 m (from breech face to muzzle brake tip).
    Total length from rear breech plug (+1.35 m behind trunnion) to muzzle tip (-6.70 m ahead)
    is ~8.05 m! Never exaggerated beyond real L/52 length.
    """
    parts = [
        # Heavy forged breech ring, screw breech block & loading tray behind trunnion
        _box(
            f"{prefix}Breech",
            -0.30,
            0.30,
            gpiv.y + 0.15,
            gpiv.y + 1.18,
            gpiv.z - 0.28,
            gpiv.z + 0.28,
            "Gun_Metal",
            0.025,
        ),
        _cyl(
            f"{prefix}BreechPlug",
            (0.0, gpiv.y + 1.18, gpiv.z),
            (0.0, gpiv.y + 1.42, gpiv.z),
            0.20,
            0.17,
            12,
            "Steel_Dark",
        ),
        # Armored gun recoil cradle & slide rails
        _box(
            f"{prefix}Cradle",
            -0.34,
            0.34,
            gpiv.y - 1.85,
            gpiv.y + 0.25,
            gpiv.z - 0.26,
            gpiv.z + 0.24,
            paint_mat,
            0.025,
        ),
        # Twin large hydro-pneumatic recoil & recuperator cylinders mounted above cradle
        _cyl(
            f"{prefix}RecupL",
            (-0.19, gpiv.y - 1.95, gpiv.z + 0.30),
            (-0.19, gpiv.y + 0.35, gpiv.z + 0.30),
            0.105,
            0.105,
            12,
            "Gun_Metal",
        ),
        _cyl(
            f"{prefix}RecupR",
            (0.19, gpiv.y - 1.95, gpiv.z + 0.30),
            (0.19, gpiv.y + 0.35, gpiv.z + 0.30),
            0.105,
            0.105,
            12,
            "Gun_Metal",
        ),
    ]
    # Forward barrel run from trunnion (length = barrel_len - 1.35 m ahead of trunnion)
    fwd = barrel_len - 1.35
    b1 = fwd * 0.36
    b2 = fwd * 0.70
    b3 = fwd - 0.62
    parts.extend(
        [
            _cyl(
                f"{prefix}Bar1",
                (0.0, gpiv.y - 1.80, gpiv.z),
                (0.0, gpiv.y - b1, gpiv.z),
                0.175,
                0.155,
                16,
                paint_mat,
            ),
            _cyl(
                f"{prefix}Col1",
                (0.0, gpiv.y - b1 + 0.04, gpiv.z),
                (0.0, gpiv.y - b1 - 0.20, gpiv.z),
                0.185,
                0.165,
                14,
                "Steel_Dark",
            ),
            _cyl(
                f"{prefix}Bar2",
                (0.0, gpiv.y - b1 - 0.16, gpiv.z),
                (0.0, gpiv.y - b2, gpiv.z),
                0.150,
                0.132,
                16,
                "Gun_Metal",
            ),
            # Mid-barrel fume extractor / travel-lock collar
            _cyl(
                f"{prefix}Evac",
                (0.0, gpiv.y - b2 + 0.18, gpiv.z),
                (0.0, gpiv.y - b2 - 0.42, gpiv.z),
                0.195,
                0.195,
                16,
                paint_mat,
            ),
            _cyl(
                f"{prefix}Bar3",
                (0.0, gpiv.y - b2 - 0.38, gpiv.z),
                (0.0, gpiv.y - b3, gpiv.z),
                0.132,
                0.120,
                16,
                "Gun_Metal",
            ),
        ]
    )
    if brake_style == "double_baffle":
        # French CAESAR iconic wide flat double-baffle muzzle brake
        parts.extend(
            [
                _box(
                    f"{prefix}BrakeBody",
                    -0.25,
                    0.25,
                    gpiv.y - fwd + 0.04,
                    gpiv.y - b3 + 0.04,
                    gpiv.z - 0.145,
                    gpiv.z + 0.145,
                    "Gun_Metal",
                    0.02,
                ),
                _box(
                    f"{prefix}Baffle1",
                    -0.29,
                    0.29,
                    gpiv.y - fwd + 0.34,
                    gpiv.y - fwd + 0.46,
                    gpiv.z - 0.165,
                    gpiv.z + 0.165,
                    "Steel_Dark",
                    0.015,
                ),
                _box(
                    f"{prefix}Baffle2",
                    -0.29,
                    0.29,
                    gpiv.y - fwd + 0.02,
                    gpiv.y - fwd + 0.14,
                    gpiv.z - 0.165,
                    gpiv.z + 0.165,
                    "Steel_Dark",
                    0.015,
                ),
                _cyl(
                    f"{prefix}Bore",
                    (0.0, gpiv.y - fwd, gpiv.z),
                    (0.0, gpiv.y - fwd - 0.05, gpiv.z),
                    0.088,
                    0.088,
                    12,
                    "Bore",
                ),
            ]
        )
    else:
        # Bohdana slotted multi-baffle muzzle brake
        parts.extend(
            [
                _cyl(
                    f"{prefix}BrakeCyl",
                    (0.0, gpiv.y - b3 + 0.02, gpiv.z),
                    (0.0, gpiv.y - fwd + 0.02, gpiv.z),
                    0.185,
                    0.195,
                    14,
                    "Gun_Metal",
                ),
                _box(
                    f"{prefix}SlotL",
                    -0.23,
                    -0.16,
                    gpiv.y - fwd + 0.12,
                    gpiv.y - b3 - 0.08,
                    gpiv.z - 0.09,
                    gpiv.z + 0.09,
                    "Bore",
                ),
                _box(
                    f"{prefix}SlotR",
                    0.16,
                    0.23,
                    gpiv.y - fwd + 0.12,
                    gpiv.y - b3 - 0.08,
                    gpiv.z - 0.09,
                    gpiv.z + 0.09,
                    "Bore",
                ),
                _cyl(
                    f"{prefix}BrakeTip",
                    (0.0, gpiv.y - fwd + 0.04, gpiv.z),
                    (0.0, gpiv.y - fwd - 0.02, gpiv.z),
                    0.195,
                    0.155,
                    14,
                    "Steel_Dark",
                ),
                _cyl(
                    f"{prefix}Bore",
                    (0.0, gpiv.y - fwd, gpiv.z),
                    (0.0, gpiv.y - fwd - 0.05, gpiv.z),
                    0.090,
                    0.090,
                    12,
                    "Bore",
                ),
            ]
        )
    return parts, fwd


# ---------------------------------------------------------------------------
# 1. Polish Homar-K 8x8 MLRS (Jelcz P882.57 + K239 Chunmoo twin pods) -> homar_k
#    Published: L ~10.3 m, W ~2.6-2.9 m, H ~3.2 m (travel) / ~5.0 m (elevated).
#    Twin 239 mm 6-tube pods: each 4.10 m long x 1.06 m wide x 0.88 m tall.
# ---------------------------------------------------------------------------
def build_homar_k():
    _reset_scene()
    # Donor: 8 crisp heavy off-road truck wheels from Typhoon-53949 MRAP (Inmate3108, CC BY 4.0)
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", keep_names={"Hull"}, prefix="Typh")
    tmpl_w, typh_rem = _extract_typhoon_wheel_template(donors["Hull"])
    bpy.data.objects.remove(typh_rem, do_unlink=True)
    # Position 8 heavy off-road wheels to Jelcz P882.57 8x8 axle spacing:
    # Front twin steer axles (-3.55, -2.05) + Rear twin drive axles (+1.75, +3.25), D=1.28 m
    axle_ys = (-3.55, -2.05, 1.75, 3.25)
    wheel_specs = []
    for idx, ay in enumerate(axle_ys, start=1):
        wheel_specs.append((f"Wheel_{idx}L", -1.14, ay, 0.64, 0.42, 1.28))
        wheel_specs.append((f"Wheel_{idx}R", 1.14, ay, 0.64, 0.42, 1.28))
    wheels = _place_wheels_from_template(tmpl_w, wheel_specs, hub_mat="Paint_Green", max_tris=680)

    # Build unmistakable Polish Jelcz P882.57 8x8 armored cab-over truck hull (L=10.15 m, Y=[-5.08..+5.07])
    hdb = DetailBuilder("Jelcz8x8Hull", get_mat)
    # Heavy twin C-channel steel frame rails + axles + front tow bumper
    for sx in (-0.58, 0.58):
        hdb.add_box((0.18, 9.85, 0.28), (sx, 0.0, 1.02), mat="Steel_Dark", bevel=0.02)
    hdb.add_box((1.38, 9.50, 0.16), (0.0, 0.08, 1.18), mat="Steel_Dark")
    for ay in axle_ys:
        hdb.add_cyl(0.085, 2.04, (0.0, ay, 0.64), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=10)
    # Heavy protruding Jelcz steel front bumper + recessed headlights + brush guard
    hdb.add_box((2.60, 0.36, 0.44), (0.0, -4.92, 0.96), mat="Steel_Dark", bevel=0.03)
    for sx in (-0.98, 0.98):
        hdb.add_box((0.28, 0.10, 0.18), (sx, -5.08, 0.98), mat="Lamp", bevel=0.01)

    # Signature Polish Jelcz P882.57 flat-faced armored 4-door cab-over cabin (Y=-4.88..-2.18, Z=1.18..3.06)
    _add_prism_loft(
        hdb,
        [
            (1.18, [(-1.26, -4.86), (1.26, -4.86), (1.26, -2.18), (-1.26, -2.18)]),
            (2.14, [(-1.26, -4.88), (1.26, -4.88), (1.26, -2.18), (-1.26, -2.18)]),
            (3.04, [(-1.20, -4.56), (1.20, -4.56), (1.22, -2.18), (-1.22, -2.18)]),
        ],
        mat="Paint_Green",
        bevel=0.04,
    )
    # Slatted armored radiator grille + split sloped ballistic windshield + roof hatch & light bar
    hdb.add_box((1.62, 0.10, 0.56), (0.0, -4.89, 1.62), mat="Steel_Dark", bevel=0.015)
    for gz in (1.44, 1.56, 1.68, 1.80):
        hdb.add_box((1.52, 0.12, 0.045), (0.0, -4.91, gz), mat="Paint_Green")
    for sx in (-0.56, 0.56):
        hdb.add_box((0.94, 0.08, 0.62), (sx, -4.74, 2.58), rot_deg=(-19.0, 0.0, 0.0), mat="Window")
    hdb.add_box((0.12, 0.12, 0.66), (0.0, -4.75, 2.58), rot_deg=(-19.0, 0.0, 0.0), mat="Paint_Green")
    # Armored side cab doors & windows (flush with cab walls) + cab roof hatch
    for sx in (-1.0, 1.0):
        hdb.add_box((0.06, 0.88, 0.52), (sx * 1.24, -4.02, 2.54), rot_deg=(0.0, -sx * 4.0, 0.0), mat="Window")
        hdb.add_box((0.06, 0.68, 0.44), (sx * 1.24, -2.92, 2.54), rot_deg=(0.0, -sx * 4.0, 0.0), mat="Window")
        # Front wheel mudguard fenders & mid-chassis fuel/hydraulics cabinets
        hdb.add_box((0.52, 3.05, 0.12), (sx * 1.12, -2.80, 1.36), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.52, 3.15, 0.12), (sx * 1.12, 2.50, 1.36), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.46, 2.05, 0.68), (sx * 1.04, -0.15, 0.94), mat="Paint_Forest", bevel=0.025)
    hdb.add_cyl(0.32, 0.10, (0.48, -3.45, 3.07), mat="Paint_Forest", segs=12)
    # Spare off-road tire & vertical engine cooling/exhaust pack directly behind Jelcz cab (Y=-2.12..-0.75)
    hdb.add_box((2.44, 1.15, 1.38), (0.0, -1.52, 1.94), mat="Paint_Forest", bevel=0.03)
    hdb.add_cyl(0.56, 0.34, (-0.52, -1.48, 2.04), rot_deg=(90, 0, 0), mat="Rubber", segs=16)
    hdb.add_cyl(0.28, 0.36, (-0.52, -1.48, 2.04), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=12)
    hdb.add_cyl(0.10, 1.65, (1.16, -2.05, 2.25), mat="Steel_Dark", segs=10)
    # Armored flatbed launcher deck & turntable pedestal ring (Y=-0.85..+4.98)
    hdb.add_box((2.58, 5.82, 0.24), (0.0, 2.08, 1.38), mat="Steel_Dark", bevel=0.025)
    hdb.add_cyl(1.04, 0.24, (0.0, 2.25, 1.60), mat="Steel_Dark", segs=18)
    hull_body = hdb.finish()

    jacks = (
        _add_stabilizer_jacks("HkJackF", (-1.34, 1.34), -0.65, 1.40)
        + _add_stabilizer_jacks("HkJackR", (-1.34, 1.34), 4.65, 1.40)
    )
    hull = join_objects([hull_body] + jacks, "Hull")

    # Rotating K239 Chunmoo / Homar-K Azimuth Mount (`Turret`) at y=2.25, z=1.70
    ty, tz = 2.25, 1.70
    tur_parts = [
        _box("HkTurDeck", -1.24, 1.24, ty - 1.15, ty + 1.55, tz, tz + 0.34, "Paint_Green", 0.03),
        _box("HkCheekL", -1.26, -1.04, ty + 0.45, ty + 1.50, tz + 0.30, tz + 1.24, "Paint_Forest", 0.025),
        _box("HkCheekR", 1.04, 1.26, ty + 0.45, ty + 1.50, tz + 0.30, tz + 1.24, "Paint_Forest", 0.025),
        _box("HkCenterPost", -0.14, 0.14, ty + 0.45, ty + 1.45, tz + 0.30, tz + 1.18, "Steel_Dark", 0.02),
        # Twin hydraulic elevation rams supporting the twin Chunmoo pods
        _cyl("HkElevL", (-0.86, ty - 0.65, tz + 0.32), (-0.86, ty - 0.92, tz + 1.62), 0.095, 0.075, 10, "Gun_Metal"),
        _cyl("HkElevR", (0.86, ty - 0.65, tz + 0.32), (0.86, ty - 0.92, tz + 1.62), 0.095, 0.075, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Iconic K239 Chunmoo / Homar-K TWO SIDE-BY-SIDE 6-TUBE 239 mm LAUNCHER PODS (`Gun`, L=4.15 m!)
    # Completely distinct from single-pod HIMARS: twin separated pods with center gap + reload frame!
    gpiv = Vector((0.0, ty + 0.96, tz + 0.96))
    gun_parts = [
        # Heavy lower cradle frame linking the two pods + top self-loading crane rail
        _box("HkCradleBot", -1.22, 1.22, gpiv.y - 3.30, gpiv.y + 0.85, gpiv.z - 0.24, gpiv.z - 0.06, "Steel_Dark", 0.02),
        _box("HkCradleTop", -1.24, 1.24, gpiv.y - 3.20, gpiv.y + 0.80, gpiv.z + 0.92, gpiv.z + 1.04, "Paint_Forest", 0.02),
        _box("HkSideRailL", -1.28, -1.16, gpiv.y - 3.25, gpiv.y + 0.82, gpiv.z - 0.18, gpiv.z + 0.98, "Steel_Dark", 0.015),
        _box("HkSideRailR", 1.16, 1.28, gpiv.y - 3.25, gpiv.y + 0.82, gpiv.z - 0.18, gpiv.z + 0.98, "Steel_Dark", 0.015),
    ]
    # TWO distinct rectangular 239 mm pods side-by-side (left x=-0.62, right x=+0.62, visible 0.18 m center split!)
    for side in (-1.0, 1.0):
        px = side * 0.62
        # Pod outer armored cassette (1.04 m W x 4.12 m L x 0.88 m H)
        gun_parts.append(
            _box(
                f"HkPod_{side}",
                px - 0.52,
                px + 0.52,
                gpiv.y - 3.26,
                gpiv.y + 0.86,
                gpiv.z - 0.04,
                gpiv.z + 0.86,
                "Paint_Drab",
                bevel=0.03,
            )
        )
        # Front & rear reinforced steel bezel frames
        gun_parts.append(
            _box(
                f"HkBezelF_{side}",
                px - 0.55,
                px + 0.55,
                gpiv.y - 3.32,
                gpiv.y - 3.16,
                gpiv.z - 0.07,
                gpiv.z + 0.89,
                "Steel_Dark",
                bevel=0.015,
            )
        )
        gun_parts.append(
            _box(
                f"HkBezelR_{side}",
                px - 0.54,
                px + 0.54,
                gpiv.y + 0.78,
                gpiv.y + 0.92,
                gpiv.z - 0.06,
                gpiv.z + 0.88,
                "Steel_Dark",
                bevel=0.015,
            )
        )
        # 2 rows x 3 columns = 6 large 239 mm launch tubes per pod (12 total across both pods!)
        for row_z in (0.20, 0.62):
            for col_dx in (-0.31, 0.0, 0.31):
                gun_parts.append(
                    _cyl(
                        f"HkTubeF_{side}_{row_z:.1f}_{col_dx:.1f}",
                        (px + col_dx, gpiv.y - 3.38, gpiv.z + row_z),
                        (px + col_dx, gpiv.y - 3.22, gpiv.z + row_z),
                        0.135,
                        0.135,
                        10,
                        "Gun_Metal",
                    )
                )
                gun_parts.append(
                    _cyl(
                        f"HkBoreF_{side}_{row_z:.1f}_{col_dx:.1f}",
                        (px + col_dx, gpiv.y - 3.40, gpiv.z + row_z),
                        (px + col_dx, gpiv.y - 3.32, gpiv.z + row_z),
                        0.108,
                        0.108,
                        8,
                        "Bore",
                    )
                )
                gun_parts.append(
                    _cyl(
                        f"HkBoreR_{side}_{row_z:.1f}_{col_dx:.1f}",
                        (px + col_dx, gpiv.y + 0.86, gpiv.z + row_z),
                        (px + col_dx, gpiv.y + 0.94, gpiv.z + row_z),
                        0.108,
                        0.108,
                        8,
                        "Bore",
                    )
                )

    # Elevate twin pods +28 deg (classic Homar-K firing posture, total height ~5.0 m, length ~10.2 m)
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=28.0)
    gun = join_objects(gun_parts, "Gun")

    all_objs = [hull, turret, gun] + wheels
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    dx, dy, dz = _recenter_ground(all_objs)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.05, gb[5] - 0.18), gun)

    hb = world_aabb([hull] + wheels)
    tb_all = world_aabb(all_objs)
    print(
        f"  [homar_k dims] hull_L={hb[3]-hb[2]:.2f}m overall_L={tb_all[3]-tb_all[2]:.2f}m "
        f"W={tb_all[1]-tb_all[0]:.2f}m H={tb_all[5]-tb_all[4]:.2f}m (pods L=4.12m)"
    )

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "8 heavy 8x8 off-road truck wheels + original CC0 Blender Polish Jelcz P882.57 armored 8x8 "
        "cab-over chassis, stabilizer jacks and K239 Chunmoo / Homar-K twin 6-tube 239 mm MLRS pods "
        "for Aegis Protocol."
    )
    return _finalize_vehicle("homar_k", "homar_k_turret_hq.glb", "homar_k_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 2. Ukrainian 2S22 Bohdana 155 mm Wheeled SPH -> bohdana
#    Published (KrAZ-6322 6x6): chassis ~9.1 m, 155 mm L/52 barrel = 8.06 m,
#    overall length ~10.2-10.5 m, W ~2.75 m, H ~4.4 m (elevated +16 deg).
# ---------------------------------------------------------------------------
def build_bohdana():
    _reset_scene()
    # Donor: 6x6 bonneted truck chassis & wheels from vinish.dev Military Fuel Tanker 6x6 (CC BY 4.0)
    donors = _import_donor("assets/models/vehicles/fuel_tanker_hq.glb", prefix="FT6")
    base = list(donors.values())[0]
    # Strip cylindrical rear fuel tank and tall whip antenna; keep bonneted 6x6 hood, cab & axles
    _delete_faces(base, lambda c, mn: c.z > 2.66 or (c.y > -0.92 and c.z > 1.24))
    # Scale bonneted 6x6 chassis to KrAZ-6322 9.15 m length
    ab0 = world_aabb([base])
    sc = 9.15 / max(ab0[3] - ab0[2], 0.1)
    _scale_shift_objs(
        [base],
        sx=sc * 0.92,
        sy=sc,
        sz=sc * 0.96,
        dx=-(ab0[0] + ab0[1]) * 0.5 * sc * 0.92,
        dy=-(ab0[2] + ab0[3]) * 0.5 * sc,
        dz=-ab0[4] * sc * 0.96,
    )
    # Ukrainian Army olive green
    _remap_mats(base, {"Paint_Drab": "Paint_Olive"})

    # Add unmistakable 2S22 Bohdana armored KrAZ double-cab extension, mid ammo lockers & rear spades
    hdb = DetailBuilder("BohdanaHullKit", get_mat)
    # Armored double-cab rear crew compartment & roof armor cap (behind original cab y=-1.10..+0.45)
    _add_prism_loft(
        hdb,
        [
            (1.26, [(-1.26, -1.12), (1.26, -1.12), (1.26, 0.48), (-1.26, 0.48)]),
            (2.08, [(-1.26, -1.12), (1.26, -1.12), (1.26, 0.48), (-1.26, 0.48)]),
            (2.68, [(-1.14, -1.04), (1.14, -1.04), (1.14, 0.42), (-1.14, 0.42)]),
        ],
        mat="Paint_Olive",
        bevel=0.035,
    )
    # Rear double-cab armored side windows & front armored hood/visor brow
    for sx in (-1.0, 1.0):
        hdb.add_box((0.06, 0.72, 0.38), (sx * 1.21, -0.32, 2.34), rot_deg=(0.0, -sx * 10.0, 0.0), mat="Window")
    hdb.add_box((2.24, 0.24, 0.10), (0.0, -2.95, 2.52), mat="Steel_Dark", bevel=0.015)
    # Heavy steel flatbed frame & twin armored 155 mm ready-ammo lockers (mid-chassis y=+0.52..+2.15)
    hdb.add_box((2.50, 3.85, 0.22), (0.0, 2.42, 1.32), mat="Steel_Dark", bevel=0.02)
    for sx in (-1.0, 1.0):
        hdb.add_box((0.68, 1.48, 0.92), (sx * 0.94, 1.28, 1.88), mat="Paint_Olive", bevel=0.025)
        hdb.add_box((0.70, 0.42, 0.46), (sx * 0.94, 1.28, 1.98), mat="Paint_Drab", bevel=0.015)
    # Barrel travel-lock cradle frame over rear cab roof (supports 155 mm barrel cleanly)
    hdb.add_box((0.66, 0.24, 0.34), (0.0, 0.18, 2.84), mat="Steel_Dark", bevel=0.015)
    # Twin heavy hydraulic rear stabilizing spades at truck tail (y=+4.32..+4.82)
    for sx in (-1.02, 1.02):
        hdb.add_box((0.56, 0.34, 1.12), (sx, 4.58, 0.66), rot_deg=(18.0, 0.0, 0.0), mat="Paint_Olive", bevel=0.025)
        hdb.add_box((0.58, 0.38, 0.16), (sx, 4.72, 0.12), mat="Steel_Dark", bevel=0.015)
        hdb.add_cyl(0.08, 0.92, (sx, 4.12, 1.18), rot_deg=(65.0, 0.0, 0.0), mat="Gun_Metal", segs=10)
    # Open rear artillery pedestal ring at y=+3.20, z=1.42
    hdb.add_cyl(0.94, 0.24, (0.0, 3.20, 1.54), mat="Steel_Dark", segs=16)
    hull = join_objects([base, hdb.finish()], "Hull")

    # Open rear Bohdana gun carriage (`Turret`) at y=3.20, z=1.64
    ty, tz = 3.20, 1.64
    tur_parts = [
        _box("BhCarBase", -0.88, 0.88, ty - 0.72, ty + 0.88, tz, tz + 0.32, "Paint_Olive", 0.025),
        _box("BhCheekL", -0.68, -0.38, ty - 0.48, ty + 0.78, tz + 0.28, tz + 1.18, "Paint_Olive", 0.025),
        _box("BhCheekR", 0.38, 0.68, ty - 0.48, ty + 0.78, tz + 0.28, tz + 1.18, "Paint_Olive", 0.025),
        # Left gunner ballistic computer & panoramic sight station
        _box("BhSight", -0.96, -0.68, ty - 0.42, ty + 0.22, tz + 0.46, tz + 1.04, "Steel_Dark", 0.02),
        _cyl("BhOptic", (-0.82, ty - 0.44, tz + 0.94), (-0.82, ty - 0.22, tz + 0.94), 0.065, 0.065, 10, "Lens"),
        # Right automated projectile loading tray (signature Bohdana 2S22 feature)
        _box("BhRammer", 0.68, 1.02, ty - 0.12, ty + 1.12, tz + 0.48, tz + 0.96, "Paint_Drab", 0.02),
        # Twin hydraulic elevation equilibrators
        _cyl("BhEquilL", (-0.52, ty - 0.48, tz + 0.34), (-0.52, ty - 0.20, tz + 1.16), 0.085, 0.070, 10, "Gun_Metal"),
        _cyl("BhEquilR", (0.52, ty - 0.48, tz + 0.34), (0.52, ty - 0.20, tz + 1.16), 0.085, 0.070, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Open 155 mm L/52 Bohdana gun (`Gun`, real L/52 = 8.05 m total -> ~6.70 m forward of trunnion!)
    gpiv = Vector((0.0, ty + 0.10, tz + 1.04))
    gun_parts, fwd_len = _build_open_155_gun("Bh", gpiv, barrel_len=8.05, paint_mat="Paint_Olive", brake_style="slotted")
    pitch_deg = 16.0
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=pitch_deg)
    gun = join_objects(gun_parts, "Gun")

    all_objs = [hull, turret, gun]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
    dx, dy, dz = _recenter_ground(all_objs)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    rad = math.radians(pitch_deg)
    gp = gpiv + Vector((dx, dy, dz))
    add_empty("Muzzle", (0.0, gp.y - (fwd_len + 0.05) * math.cos(rad), gp.z + (fwd_len + 0.05) * math.sin(rad)), gun)

    hb = world_aabb([hull])
    tb_all = world_aabb(all_objs)
    print(
        f"  [bohdana dims] hull_L={hb[3]-hb[2]:.2f}m overall_L={tb_all[3]-tb_all[2]:.2f}m "
        f"W={tb_all[1]-tb_all[0]:.2f}m H={tb_all[5]-tb_all[4]:.2f}m (155mm L/52=8.05m)"
    )

    cr = (
        "Derived from 'Military Fuel Tanker 6x6' by vinish.dev "
        "(https://vinish.dev/free-3d-models/military-trucks-and-4x4s, CC BY 4.0) 6x6 bonneted truck "
        "chassis & wheels + original CC0 Blender Ukrainian 2S22 Bohdana armored double-cab, mid "
        "ammo lockers, twin rear hydraulic spades and open rear 155 mm L/52 gun for Aegis Protocol."
    )
    return _finalize_vehicle("bohdana", "bohdana_turret_hq.glb", "bohdana_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 3. Ukrainian Baba Yaga Heavy Hexacopter Bomber Drone -> baba_yaga
#    Published (Vampire / Kazhan heavy hexacopter): ~2.20 m rotor-tip span,
#    6 x 0.78 m carbon lift rotors (LiftProp_1..6), 4 x 82 mm mortar bombs.
# ---------------------------------------------------------------------------
def _new_air_obj(name, bm, mat_name):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    assign_air_mat(obj, mat_name)
    return obj


def _air_box(name, x0, x1, y0, y1, z0, z1, mat_name, bevel=0.0):
    bm = bmesh.new()
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    bmesh.ops.create_cube(
        bm, size=1.0, matrix=Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    )
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES", clamp_overlap=True
        )
    return _new_air_obj(name, bm, mat_name)


def _air_cyl(name, p0, p1, r1, r2, segs, mat_name):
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


def build_baba_yaga():
    _reset_scene()
    # Donor: spinning quadcopter propeller geometry from Amaranthus_retroflexus Combat FPV drone (CC BY 4.0)
    donors = _import_donor("assets/models/aircraft/fpv_swarm_hq.glb", keep_names={"LiftProp_FL"}, prefix="Fpv")
    prop_src = donors["LiftProp_FL"]
    if count_tris(prop_src) > 360:
        decimate_obj(prop_src, 340, merge_thresh=0.001)
    assign_air_mat(prop_src, "Blade")

    # Hexacopter layout: 6 radiating carbon-fiber arms at 30, 90, 150, 210, 270, 330 deg
    # (so front has clean twin V-arms framing the nose camera, distinct from quad X-drone!)
    arm_r = 0.80  # motor hub radius -> 1.60 m hub-to-hub, + 0.78 m props -> ~2.22 m overall span!
    deck_z = 0.54
    prop_z = 0.65
    prop_diam = 0.78

    pb0 = world_aabb([prop_src])
    pcx, pcy, pcz = (pb0[0] + pb0[1]) * 0.5, (pb0[2] + pb0[3]) * 0.5, (pb0[4] + pb0[5]) * 0.5
    p_span = max(pb0[1] - pb0[0], pb0[3] - pb0[2], 0.05)
    p_sc = prop_diam / p_span

    parts = []
    # 1. Central heavy octagonal carbon-fiber twin-plate avionics deck
    parts.append(_air_cyl("ByDeckBot", (0.0, 0.0, deck_z - 0.05), (0.0, 0.0, deck_z + 0.01), 0.34, 0.34, 8, "Paint_DarkGrey"))
    parts.append(_air_cyl("ByDeckTop", (0.0, 0.0, deck_z + 0.07), (0.0, 0.0, deck_z + 0.12), 0.31, 0.30, 8, "Paint_Olive"))
    # Central avionics/flight-controller core & dual oversized LiPo battery packs on top!
    parts.append(_air_box("ByCore", -0.24, 0.24, -0.26, 0.26, deck_z - 0.04, deck_z + 0.11, "Paint_DarkGrey", 0.02))
    for sx in (-0.14, 0.14):
        parts.append(_air_box(f"ByBatt_{sx}", sx - 0.09, sx + 0.09, -0.22, 0.20, deck_z + 0.11, deck_z + 0.23, "Paint_Olive", 0.015))
    # Flush Team_Stripe identification plate on top of central battery deck + outer arm bands
    parts.append(_air_box("ByTeamDeck", -0.22, 0.22, -0.16, 0.16, deck_z + 0.225, deck_z + 0.255, "Team_Stripe", 0.008))
    # Rear Starlink/GPS flat mushroom dome & twin telemetry antennas
    parts.append(_air_cyl("ByGpsMast", (0.0, 0.22, deck_z + 0.10), (0.0, 0.22, deck_z + 0.26), 0.022, 0.022, 8, "Dark_Metal"))
    parts.append(_air_cyl("ByGpsDome", (0.0, 0.22, deck_z + 0.25), (0.0, 0.22, deck_z + 0.30), 0.095, 0.085, 14, "Paint_LightGrey"))
    # Front night-vision thermal gimbal camera (Baba Yaga's signature night-bomber eye!)
    parts.append(_air_box("ByCamMount", -0.08, 0.08, -0.40, -0.24, deck_z - 0.08, deck_z + 0.04, "Dark_Metal", 0.012))
    parts.append(_air_cyl("ByCamLens", (0.0, -0.44, deck_z - 0.02), (0.0, -0.37, deck_z - 0.02), 0.048, 0.052, 12, "Glass"))

    # 2. 6 Radiating Carbon-Fiber Arms + Brushless Motor Bells + 6 Spinning LiftProp_1..6 Rotors!
    props = []
    prop_pivots = {}
    angles_deg = (30.0, 90.0, 150.0, 210.0, 270.0, 330.0)
    for i, ang_deg in enumerate(angles_deg, start=1):
        a = math.radians(ang_deg)
        ux, uy = math.cos(a), math.sin(a)
        hx, hy = ux * arm_r, uy * arm_r
        # Carbon tubular arm + root clamp + mid team-stripe collar + brushless motor bell
        parts.append(_air_cyl(f"ByArm_{i}", (ux * 0.22, uy * 0.22, deck_z + 0.03), (hx, hy, deck_z + 0.05), 0.030, 0.026, 10, "Paint_DarkGrey"))
        parts.append(_air_cyl(f"ByStripe_{i}", (ux * 0.44, uy * 0.44, deck_z + 0.038), (ux * 0.62, uy * 0.62, deck_z + 0.044), 0.036, 0.036, 10, "Team_Stripe"))
        parts.append(_air_cyl(f"ByMotor_{i}", (hx, hy, deck_z + 0.01), (hx, hy, prop_z - 0.02), 0.072, 0.068, 12, "Dark_Metal"))
        parts.append(_air_cyl(f"ByHub_{i}", (hx, hy, prop_z - 0.02), (hx, hy, prop_z + 0.035), 0.032, 0.024, 10, "Paint_LightGrey"))
        # Clone & scale donor FPV propeller onto this hexacopter motor hub
        pname = f"LiftProp_{i}"
        pobj = _clone_obj(prop_src, pname)
        rot_z = Matrix.Rotation(math.radians(ang_deg + (i * 25.0)), 4, "Z")
        for v in pobj.data.vertices:
            lv = Vector(((v.co.x - pcx) * p_sc, (v.co.y - pcy) * p_sc, (v.co.z - pcz) * min(p_sc * 0.75, 2.2)))
            rv = rot_z @ lv
            v.co.x = hx + rv.x
            v.co.y = hy + rv.y
            v.co.z = prop_z + rv.z
        pobj.data.update()
        assign_air_mat(pobj, "Blade")
        props.append(pobj)
        prop_pivots[pname] = Vector((hx, hy, prop_z))

    bpy.data.objects.remove(prop_src, do_unlink=True)

    # 3. Tall Carbon-Tube T-Landing Skids (clears underslung 82 mm mortar payload!)
    for sx in (-0.36, 0.36):
        parts.append(_air_cyl(f"BySkidRun_{sx}", (sx, -0.44, 0.03), (sx, 0.44, 0.03), 0.024, 0.024, 8, "Paint_DarkGrey"))
        for sy in (-0.22, 0.22):
            parts.append(_air_cyl(f"BySkidLeg_{sx}_{sy}", (sx * 0.62, sy, deck_z - 0.03), (sx, sy, 0.03), 0.022, 0.022, 8, "Paint_DarkGrey"))

    # 4. Signature Underslung 4-Round 82 mm Mortar Bomb Carousel Rack (drops bombs on armor!)
    parts.append(_air_box("ByDropRack", -0.22, 0.22, -0.22, 0.22, deck_z - 0.14, deck_z - 0.05, "Dark_Metal", 0.012))
    for bx in (-0.11, 0.11):
        for by in (-0.11, 0.11):
            # 82 mm mortar shell hanging nose-down/slightly-forward: teardrop body + yellow HE band + tail fins
            mz_top = deck_z - 0.12
            mz_bot = 0.12
            parts.append(_air_cyl(f"ByBombBody_{bx}_{by}", (bx, by, mz_bot + 0.08), (bx, by, mz_top - 0.08), 0.044, 0.038, 10, "Paint_Olive"))
            parts.append(_air_cyl(f"ByBombNose_{bx}_{by}", (bx, by, mz_bot), (bx, by, mz_bot + 0.08), 0.012, 0.044, 10, "Dark_Metal"))
            parts.append(_air_cyl(f"ByBombBand_{bx}_{by}", (bx, by, mz_bot + 0.09), (bx, by, mz_bot + 0.14), 0.046, 0.046, 10, "Band_Yellow"))
            parts.append(_air_cyl(f"ByBombTail_{bx}_{by}", (bx, by, mz_top - 0.09), (bx, by, mz_top), 0.018, 0.042, 8, "Paint_DarkGrey"))

    body = join_objects(parts, "BabaYaga")
    all_objs = [body] + props
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0003)
        split_sharp_edges(o, 42.0)

    dx, dy, dz = _recenter_ground(all_objs)
    repivot_object(body, Vector((0.0, 0.0, 0.0)))
    for pobj in props:
        piv = prop_pivots[pobj.name] + Vector((dx, dy, dz))
        repivot_object(pobj, piv)
        parent_keep_world(pobj, body)

    bake_cross_part_color0(all_objs)
    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 20000:
        raise RuntimeError(f"baba_yaga exceeded 20k drone LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Combat  FPV drone' by Amaranthus_retroflexus "
        "(https://sketchfab.com/3d-models/combat-fpv-drone-df640a20c2af49a6af7c371b2d49d51f, CC BY 4.0) "
        "propeller blades instanced into 6 spinning hexacopter rotors (LiftProp_1..6) + original "
        "CC0 Blender Ukrainian Baba Yaga heavy hexacopter carbon frame, dual battery deck, thermal "
        "camera, tall landing skids and 4-round 82 mm mortar drop rack for Aegis Protocol."
    )
    hq_path = AIRCRAFT_DIR / "baba_yaga_hq.glb"
    lod1_path = AIRCRAFT_DIR / "baba_yaga_lod1.glb"
    export_scene_glb(hq_path, cr)

    # Fold the 6 rotor blades into the LOD1 body so distant silhouettes keep the full 2.46x2.53 m
    # rotor span (zero AABB drift between LOD0 and LOD1).
    for pobj in props:
        mw = pobj.matrix_world.copy()
        pobj.parent = None
        pobj.matrix_world = Matrix.Identity(4)
        _transform_verts(pobj, mw)
    body = join_objects([body] + props, "BabaYaga")
    bake_cross_part_color0([body])

    lod1_target = max(600, int(hq_tris * 0.43) - 155)
    lod1_tris, sh_tris = _build_scale_aware_lod1_and_proxy(body, lod1_path, lod1_target, cr, textured=False)
    pct = 100.0 * (lod1_tris + sh_tris) / max(hq_tris, 1)
    print(
        f"OK {'baba_yaga':14s} | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh = {pct:4.1f}%, {lod1_path.stat().st_size//1024:4d}KB) "
        f"| size_m={size_gltf} | props=6"
    )
    return {
        "role": "baba_yaga",
        "path": "res://assets/models/aircraft/baba_yaga_hq.glb",
        "lod1": "res://assets/models/aircraft/baba_yaga_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris + sh_tris,
        "lod1_pct": round(pct, 1),
    }


# ---------------------------------------------------------------------------
# 4. French Nexter VBCI 8x8 IFV (25 mm Dragar turret) -> vbci
#    Published: Hull L=7.60 m, W=2.98 m, H=3.00 m, 25 mm M811 barrel ~2.0 m.
# ---------------------------------------------------------------------------
def build_vbci():
    _reset_scene()
    # Donor: 8 crisp 8x8 wheels from vinish.dev 8x8 Armoured Carrier (ifv_8x8_hq.glb, CC BY 4.0)
    keep = {f"Wheel_{i}{s}" for i in (1, 2, 3, 4) for s in ("L", "R")}
    donors = _import_donor("assets/models/vehicles/ifv_8x8_hq.glb", keep_names=keep, prefix="Apc8")
    axle_ys = (-2.42, -1.04, 0.72, 2.12)
    wheels = _place_apc8x8_wheels(
        list(donors.values()), axle_ys, track_x=1.24, wheel_w=0.44, wheel_d=1.18, hub_mat="Paint_Drab", max_tris=620
    )

    # Build unmistakable French Nexter VBCI 8x8 slab-sided armored hull (L=7.60 m, W=2.96 m, roof Z=2.18 m)
    hdb = DetailBuilder("VbciHull", get_mat)
    # Lower hull tub & V-belly
    _add_prism_loft(
        hdb,
        [
            (0.46, [(-0.88, -3.22), (0.88, -3.22), (0.88, 3.48), (-0.88, 3.48)]),
            (1.16, [(-1.38, -3.76), (1.38, -3.76), (1.42, 3.74), (-1.42, 3.74)]),
            (1.56, [(-1.46, -3.80), (1.46, -3.80), (1.46, 3.76), (-1.46, 3.76)]),
        ],
        mat="Paint_Drab",
        bevel=0.03,
    )
    # Upper hull: sleek steep VBCI glacis nose + high slab-sided troop compartment (roof Z=2.18 m)
    _add_prism_loft(
        hdb,
        [
            (1.54, [(-1.46, -3.78), (1.46, -3.78), (1.46, 3.74), (-1.46, 3.74)]),
            (2.18, [(-1.26, -1.78), (1.26, -1.78), (1.28, 3.58), (-1.28, 3.58)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Signature VBCI bolted slab titanium side appliqué armor panels (clean horizontal ridge line)
    for sx in (-1.0, 1.0):
        hdb.add_box((0.12, 6.95, 0.56), (sx * 1.44, 0.08, 1.54), mat="Paint_Drab", bevel=0.02)
        # 4 wheel-arch cutout fenders & mudguards
        for ay in axle_ys:
            hdb.add_box((0.20, 1.24, 0.10), (sx * 1.38, ay, 1.26), mat="Steel_Dark", bevel=0.015)
        # Side roof stowage rail & rear taillights
        hdb.add_box((0.08, 2.85, 0.14), (sx * 1.22, 1.85, 2.24), mat="Steel_Dark")
        hdb.add_box((0.20, 0.08, 0.22), (sx * 1.04, 3.76, 1.56), mat="Lamp_Red")
    # Front-left driver armored viewport hood + front-right louvered engine intake/exhaust deck (signature VBCI!)
    hdb.add_box((0.62, 0.68, 0.26), (-0.64, -2.18, 2.18), mat="Paint_Drab", bevel=0.025)
    hdb.add_box((0.46, 0.08, 0.14), (-0.64, -2.52, 2.22), mat="Window")
    hdb.add_box((0.92, 1.52, 0.06), (0.58, -2.52, 1.955), rot_deg=(17.7, 0.0, 0.0), mat="Steel_Dark", bevel=0.012)
    for i in range(6):
        hdb.add_box((0.84, 0.06, 0.045), (0.58, -3.12 + i * 0.22, 1.77 + i * 0.070), mat="Paint_Drab")
    # Headlights & front tow shackles
    for sx in (-1.12, 1.12):
        hdb.add_box((0.24, 0.12, 0.16), (sx, -3.76, 1.46), mat="Lamp", bevel=0.01)
    # Rear powered infantry ramp & twin troop roof hatches
    hdb.add_box((1.62, 0.14, 1.36), (0.0, 3.72, 1.42), mat="Paint_Drab", bevel=0.025)
    for sx in (-0.54, 0.54):
        hdb.add_box((0.68, 0.92, 0.09), (sx, 2.38, 2.21), mat="Paint_Drab", bevel=0.015)
    # Turret ring collar mounted slightly forward of mid-hull (y=-0.28)
    hdb.add_cyl(0.84, 0.10, (0.0, -0.28, 2.20), mat="Steel_Dark", segs=18)
    hull = join_objects([hdb.finish()], "Hull")

    # Signature French 1-Man Dragar 25 mm Turret (`Turret`) — compact, narrow, angular!
    ty, tz = -0.28, 2.24
    tdb = DetailBuilder("VbciDragarTurret", get_mat)
    _add_prism_loft(
        tdb,
        [
            (tz, [(-0.82, ty - 0.88), (0.82, ty - 0.88), (0.86, ty + 0.92), (-0.86, ty + 0.92)]),
            (tz + 0.44, [(-0.76, ty - 0.80), (0.76, ty - 0.80), (0.80, ty + 0.88), (-0.80, ty + 0.88)]),
            (tz + 0.72, [(-0.56, ty - 0.54), (0.56, ty - 0.54), (0.64, ty + 0.74), (-0.64, ty + 0.74)]),
        ],
        mat="Paint_Drab",
        bevel=0.03,
    )
    # Prominent right-front boxy thermal gunner sight + commander cupola + rear bustle stowage basket
    tdb.add_box((0.36, 0.44, 0.34), (0.52, ty - 0.56, tz + 0.66), mat="Paint_Drab", bevel=0.02)
    tdb.add_box((0.24, 0.06, 0.20), (0.52, ty - 0.79, tz + 0.66), mat="Lens")
    tdb.add_cyl(0.28, 0.14, (-0.18, ty + 0.18, tz + 0.78), mat="Paint_Drab", segs=14)
    tdb.add_box((1.18, 0.44, 0.34), (0.0, ty + 1.12, tz + 0.46), mat="Steel_Dark", bevel=0.02)
    # Galix 3-tube smoke grenade launchers on turret cheeks
    for sx in (-1.0, 1.0):
        tdb.add_smoke_launcher_bank(
            (sx * 0.82, ty + 0.08, tz + 0.44), yaw_deg=-sx * 16.0, tubes=3, pitch_deg=28.0, mat="Steel_Dark"
        )
    turret = tdb.finish()
    turret.name = "Turret"

    # Slender 25 mm M811 Autocannon (`Gun`, real barrel ~2.0 m from mantlet -> reaches y ~ -3.10 m, inside/flush w/ hull!)
    mantlet_y = ty - 0.82
    gun_z = tz + 0.36
    gdb = DetailBuilder("VbciGun25", get_mat)
    gdb.add_box((0.44, 0.34, 0.30), (0.0, mantlet_y + 0.06, gun_z), mat="Paint_Drab", bevel=0.02)
    gdb.add_cyl(0.068, 0.44, (0.0, mantlet_y - 0.26, gun_z), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=12)
    # 25 mm fluted barrel (1.98 m forward of mantlet -> realistic L/80 25 mm M811 length!)
    gdb.add_cyl(0.044, 1.48, (0.0, mantlet_y - 1.18, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=12, r_top=0.036)
    gdb.add_cyl(0.042, 0.18, (0.0, mantlet_y - 1.98, gun_z), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=12, r_top=0.046)
    gdb.add_cyl(0.026, 0.03, (0.0, mantlet_y - 2.08, gun_z), rot_deg=(90, 0, 0), mat="Bore", segs=8)
    # Coaxial 7.62 mm ANF1 MG beside main 25 mm cannon
    gdb.add_cyl(0.018, 0.56, (-0.16, mantlet_y - 0.34, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=8)
    gun = gdb.finish()
    gun.name = "Gun"

    all_objs = [hull, turret, gun] + wheels
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    dx, dy, dz = _recenter_ground(all_objs)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, Vector((0.0, mantlet_y + dy, gun_z + dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.03, gun_z + dz), gun)

    hb = world_aabb([hull] + wheels)
    tb_all = world_aabb(all_objs)
    print(
        f"  [vbci dims] hull_L={hb[3]-hb[2]:.2f}m overall_L={tb_all[3]-tb_all[2]:.2f}m "
        f"W={tb_all[1]-tb_all[0]:.2f}m H={tb_all[5]-tb_all[4]:.2f}m (25mm barrel=2.0m)"
    )

    cr = (
        "Derived from '8x8 Armoured Carrier' by vinish.dev "
        "(https://vinish.dev/free-3d-models/military-vehicles, CC BY 4.0) 8x8 wheels + original CC0 "
        "Blender French Nexter VBCI sloped-glacis 8x8 hull, front-right engine louvers, slab "
        "appliqué side armor and 1-man 25 mm M811 Dragar turret for Aegis Protocol."
    )
    return _finalize_vehicle("vbci", "vbci_turret_hq.glb", "vbci_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 5. French Nexter CAESAR 6x6 155 mm Truck SPH (with massive rear spade) -> caesar_sph
#    Published: L=10.0 m, W=2.55 m, H=3.7 m (travel) / ~4.6 m (elevated +20 deg),
#    155 mm L/52 barrel = 8.06 m, cab-over Renault Sherpa 5 6x6 + huge rear earth spade.
# ---------------------------------------------------------------------------
def build_caesar_sph():
    _reset_scene()
    # Donor: 6 clean circular off-road truck wheels from Typhoon-53949 MRAP (Inmate3108, CC BY 4.0)
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", keep_names={"Hull"}, prefix="Typh")
    tmpl_w, typh_rem = _extract_typhoon_wheel_template(donors["Hull"])
    bpy.data.objects.remove(typh_rem, do_unlink=True)
    # Renault Sherpa 5 6x6 axle layout: front axle y=-3.25, rear tandem axles y=+1.35, +2.85, D=1.24 m
    axle_ys = (-3.25, 1.35, 2.85)
    wheel_specs = []
    for idx, ay in enumerate(axle_ys, start=1):
        wheel_specs.append((f"Wheel_{idx}L", -1.10, ay, 0.62, 0.40, 1.24))
        wheel_specs.append((f"Wheel_{idx}R", 1.10, ay, 0.62, 0.40, 1.24))
    wheels = _place_wheels_from_template(tmpl_w, wheel_specs, hub_mat="Paint_Drab", max_tris=720)

    # Build unmistakable French CAESAR 6x6 cab-over chassis + huge folding rear recoil spade!
    hdb = DetailBuilder("CaesarHull", get_mat)
    # Heavy open ladder chassis frame (y=-4.45..+4.15) & 3 axles
    for sx in (-0.54, 0.54):
        hdb.add_box((0.18, 8.55, 0.26), (sx, -0.15, 0.98), mat="Steel_Dark", bevel=0.02)
    hdb.add_box((1.30, 8.20, 0.14), (0.0, -0.10, 1.14), mat="Steel_Dark")
    for ay in axle_ys:
        hdb.add_cyl(0.08, 1.98, (0.0, ay, 0.62), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=10)
    # Heavy steel front bumper + recessed headlights
    hdb.add_box((2.50, 0.34, 0.40), (0.0, -4.42, 0.94), mat="Steel_Dark", bevel=0.025)
    for sx in (-0.92, 0.92):
        hdb.add_box((0.26, 0.10, 0.16), (sx, -4.58, 0.96), mat="Lamp", bevel=0.01)

    # Compact flat-faced armored Renault Sherpa 5 CAB-OVER cab (y=-4.36..-1.88, Z=1.14..2.94)
    _add_prism_loft(
        hdb,
        [
            (1.14, [(-1.24, -4.36), (1.24, -4.36), (1.24, -1.88), (-1.24, -1.88)]),
            (2.04, [(-1.24, -4.38), (1.24, -4.38), (1.24, -1.88), (-1.24, -1.88)]),
            (2.92, [(-1.14, -4.08), (1.14, -4.08), (1.16, -1.88), (-1.16, -1.88)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Cab grille, split armored windshield, side armored windows & roof hatch
    hdb.add_box((1.48, 0.10, 0.48), (0.0, -4.39, 1.54), mat="Steel_Dark", bevel=0.015)
    for sx in (-0.52, 0.52):
        hdb.add_box((0.88, 0.08, 0.58), (sx, -4.24, 2.48), rot_deg=(-18.0, 0.0, 0.0), mat="Window")
    hdb.add_box((0.12, 0.10, 0.62), (0.0, -4.25, 2.48), rot_deg=(-18.0, 0.0, 0.0), mat="Paint_Drab")
    for sx in (-1.0, 1.0):
        hdb.add_box((0.06, 0.86, 0.46), (sx * 1.21, -3.50, 2.46), rot_deg=(0.0, -sx * 6.0, 0.0), mat="Window")
        hdb.add_box((0.06, 0.58, 0.42), (sx * 1.21, -2.46, 2.46), rot_deg=(0.0, -sx * 6.0, 0.0), mat="Window")
        # Wheel fenders + iconic twin armored 18-round 155 mm shell lockers behind cab (y=-1.68..+0.42)
        hdb.add_box((0.46, 1.48, 0.12), (sx * 1.08, -3.25, 1.32), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.46, 3.05, 0.12), (sx * 1.08, 2.10, 1.32), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.76, 2.02, 1.08), (sx * 0.90, -0.68, 1.76), mat="Paint_Tan", bevel=0.03)
        hdb.add_box((0.78, 0.62, 0.54), (sx * 0.90, -0.68, 1.84), mat="Paint_Drab", bevel=0.015)
    # Spare wheel tucked behind cab left + flat open rear gun platform deck (y=+0.42..+4.18)
    hdb.add_box((2.46, 3.74, 0.22), (0.0, 2.30, 1.30), mat="Steel_Dark", bevel=0.02)
    hdb.add_cyl(0.92, 0.24, (0.0, 3.12, 1.52), mat="Steel_Dark", segs=16)

    # ICONIC CAESAR SIGNATURE: MASSIVE FULL-WIDTH FOLDING REAR EARTH RECOIL SPADE (y=+4.15..+4.86)!
    hdb.add_box((2.58, 0.36, 1.24), (0.0, 4.54, 0.64), rot_deg=(24.0, 0.0, 0.0), mat="Paint_Drab", bevel=0.035)
    hdb.add_box((2.64, 0.46, 0.16), (0.0, 4.78, 0.08), mat="Steel_Dark", bevel=0.02)
    # Spade stiffening ribs & twin heavy diagonal hydraulic spade-deployment cylinders
    for rx in (-0.98, -0.34, 0.34, 0.98):
        hdb.add_box((0.12, 0.44, 1.02), (rx, 4.38, 0.74), rot_deg=(24.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.01)
    for sx in (-0.86, 0.86):
        hdb.add_cyl(0.095, 1.05, (sx, 3.92, 1.18), rot_deg=(62.0, 0.0, 0.0), mat="Gun_Metal", segs=10)
    hull = join_objects([hdb.finish()], "Hull")

    # Open rear CAESAR azimuth mount (`Turret`) at y=+3.12, z=1.62
    ty, tz = 3.12, 1.62
    tur_parts = [
        _box("CsTurBase", -0.84, 0.84, ty - 0.68, ty + 0.82, tz, tz + 0.30, "Paint_Drab", 0.025),
        _box("CsCheekL", -0.66, -0.36, ty - 0.42, ty + 0.72, tz + 0.26, tz + 1.16, "Paint_Drab", 0.025),
        _box("CsCheekR", 0.36, 0.66, ty - 0.42, ty + 0.72, tz + 0.26, tz + 1.16, "Paint_Drab", 0.025),
        # Semi-automatic hinged loading arm on rear right + fire-control terminal on left
        _box("CsLoadArm", 0.66, 0.98, ty - 0.08, ty + 1.02, tz + 0.44, tz + 0.92, "Steel_Dark", 0.02),
        _box("CsFcsBox", -0.92, -0.66, ty - 0.34, ty + 0.28, tz + 0.46, tz + 0.98, "Paint_Tan", 0.02),
        _cyl("CsHydL", (-0.50, ty - 0.44, tz + 0.32), (-0.50, ty - 0.16, tz + 1.18), 0.085, 0.070, 10, "Gun_Metal"),
        _cyl("CsHydR", (0.50, ty - 0.44, tz + 0.32), (0.50, ty - 0.16, tz + 1.18), 0.085, 0.070, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Open 155 mm L/52 TRF1/CAESAR Gun (`Gun`, real L/52 = 8.05 m, double-baffle French muzzle brake, elevated +20 deg!)
    gpiv = Vector((0.0, ty + 0.08, tz + 1.02))
    gun_parts, fwd_len = _build_open_155_gun("Cs", gpiv, barrel_len=8.05, paint_mat="Paint_Drab", brake_style="double_baffle")
    pitch_deg = 20.0
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=pitch_deg)
    gun = join_objects(gun_parts, "Gun")

    all_objs = [hull, turret, gun] + wheels
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    dx, dy, dz = _recenter_ground(all_objs)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)
    rad = math.radians(pitch_deg)
    gp = gpiv + Vector((dx, dy, dz))
    add_empty("Muzzle", (0.0, gp.y - (fwd_len + 0.05) * math.cos(rad), gp.z + (fwd_len + 0.05) * math.sin(rad)), gun)

    hb = world_aabb([hull] + wheels)
    tb_all = world_aabb(all_objs)
    print(
        f"  [caesar_sph dims] hull_L={hb[3]-hb[2]:.2f}m overall_L={tb_all[3]-tb_all[2]:.2f}m "
        f"W={tb_all[1]-tb_all[0]:.2f}m H={tb_all[5]-tb_all[4]:.2f}m (155mm L/52=8.05m)"
    )

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "6 off-road truck wheels + original CC0 Blender French Nexter CAESAR 6x6 Renault Sherpa 5 "
        "armored cab-over truck, mid-bed 155 mm ammo lockers, wide hydraulic rear earth spade and "
        "open 155 mm L/52 TRF1 howitzer with double-baffle muzzle brake for Aegis Protocol."
    )
    return _finalize_vehicle("caesar_sph", "caesar_sph_turret_hq.glb", "caesar_sph_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 6. German KMW Fennek 4x4 Low Recon Vehicle (with BAA sensor mast) -> fennek
#    Published: L=5.58 m, W=2.55 m, Hull roof H=1.79 m (ultra-low wedge!),
#    Extended BAA sensor mast H=3.29 m (+1.50 m above roof).
# ---------------------------------------------------------------------------
def build_fennek():
    _reset_scene()
    # Donor: 4 clean circular off-road wheels from Typhoon-53949 MRAP (Inmate3108, CC BY 4.0)
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", keep_names={"Hull"}, prefix="Typh")
    tmpl_w, typh_rem = _extract_typhoon_wheel_template(donors["Hull"])
    bpy.data.objects.remove(typh_rem, do_unlink=True)
    # Fennek 4x4 wide-set corners: wheelbase 3.00 m (-1.52, +1.48), D=1.02 m, W=2.54 m
    wheel_specs = [
        ("Wheel_FL", -1.06, -1.52, 0.51, 0.38, 1.02),
        ("Wheel_FR", 1.06, -1.52, 0.51, 0.38, 1.02),
        ("Wheel_RL", -1.06, 1.48, 0.51, 0.38, 1.02),
        ("Wheel_RR", 1.06, 1.48, 0.51, 0.38, 1.02),
    ]
    wheels = _place_wheels_from_template(tmpl_w, wheel_specs, hub_mat="Paint_Forest", max_tris=720)

    # Build unmistakable ultra-low stealthy wedge KMW Fennek hull (L=5.56 m, W=2.52 m, roof Z=1.78 m!)
    hdb = DetailBuilder("FennekHull", get_mat)
    # Lower hull tub & axles (ground clearance 0.42 m)
    for ay in (-1.52, 1.48):
        hdb.add_cyl(0.065, 1.94, (0.0, ay, 0.51), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=10)
    _add_prism_loft(
        hdb,
        [
            (0.42, [(-0.76, -2.38), (0.76, -2.38), (0.76, 2.38), (-0.76, 2.38)]),
            (0.96, [(-1.24, -2.76), (1.24, -2.76), (1.26, 2.66), (-1.26, 2.66)]),
            (1.24, [(-1.26, -2.72), (1.26, -2.72), (1.26, 2.74), (-1.26, 2.74)]),
        ],
        mat="Paint_Forest",
        bevel=0.03,
    )
    # Sleek 6-point faceted low-slung upper hull with authentic Fennek 3-pane wrap-around bow!
    bot_ring = [
        (-1.24, -1.78),
        (-0.82, -2.66),
        (0.82, -2.66),
        (1.24, -1.78),
        (1.25, 2.72),
        (-1.25, 2.72),
    ]
    top_ring = [
        (-0.96, -1.04),
        (-0.62, -1.52),
        (0.62, -1.52),
        (0.96, -1.04),
        (1.06, 2.52),
        (-1.06, 2.52),
    ]
    _add_prism_loft(
        hdb,
        [(1.22, bot_ring), (1.78, top_ring)],
        mat="Paint_Forest",
        bevel=0.035,
    )
    # Iconic Fennek 3-PANE WRAP-AROUND PANORAMIC ARMORED FRONT WINDSHIELD (mathematically flush!)
    # Left quarter pane (edge 0->1), center wide pane (edge 1->2), right quarter pane (edge 2->3)
    for idx_a, idx_b, iu in ((0, 1, 0.14), (1, 2, 0.10), (2, 3, 0.14)):
        p0 = (bot_ring[idx_a][0], bot_ring[idx_a][1], 1.22)
        p1 = (bot_ring[idx_b][0], bot_ring[idx_b][1], 1.22)
        p2 = (top_ring[idx_b][0], top_ring[idx_b][1], 1.78)
        p3 = (top_ring[idx_a][0], top_ring[idx_a][1], 1.78)
        _add_flush_quad(hdb, p0, p1, p2, p3, inset_u=iu, inset_v=0.22, thick=0.03, mat="Window")
    for sx in (-1.0, 1.0):
        # Side armored crew vision slit + beveled wheel-arch flares + headlights + taillights
        hdb.add_box((0.06, 0.56, 0.24), (sx * 1.12, -0.32, 1.56), rot_deg=(0.0, -sx * 24.0, 0.0), mat="Window")
        for ay in (-1.52, 1.48):
            hdb.add_box((0.28, 1.24, 0.10), (sx * 1.16, ay, 1.12), mat="Paint_Olive", bevel=0.015)
        hdb.add_box((0.22, 0.10, 0.14), (sx * 0.88, -2.74, 1.06), mat="Lamp", bevel=0.01)
        hdb.add_box((0.18, 0.08, 0.16), (sx * 0.94, 2.74, 1.18), mat="Lamp_Red")
    # Rear louvered engine deck (engine is rear-mounted on Fennek!) + dual rear stowage baskets
    hdb.add_box((1.48, 1.42, 0.08), (0.0, 1.58, 1.80), mat="Steel_Dark", bevel=0.015)
    for i in range(6):
        hdb.add_box((1.38, 0.08, 0.05), (0.0, 1.00 + i * 0.22, 1.84), mat="Paint_Forest")
    # Two forward-facing 3-tube smoke grenade launchers on front fenders
    for sx in (-1.0, 1.0):
        hdb.add_smoke_launcher_bank((sx * 0.98, -2.18, 1.38), yaw_deg=-sx * 14.0, tubes=3, pitch_deg=26.0, mat="Steel_Dark")

    # SIGNATURE FENNEK EXTENDED TELESCOPIC BAA OBSERVATION SENSOR MAST (left-rear roof, top Z=3.28 m!)
    # Real Fennek mast extends 1.50 m above 1.78 m roof -> 3.28 m total height (authentic proportion!)
    mx, my = -0.54, 0.72
    hdb.add_box((0.46, 0.52, 0.26), (mx, my, 1.88), mat="Paint_Olive", bevel=0.025)
    # 3-stage telescoping matte steel mast column
    hdb.add_cyl(0.095, 0.44, (mx, my, 2.20), mat="Paint_Forest", segs=12)
    hdb.add_cyl(0.075, 0.42, (mx, my, 2.58), mat="Steel_Dark", segs=12)
    hdb.add_cyl(0.058, 0.36, (mx, my, 2.92), mat="Gun_Metal", segs=12)
    # Boxy rectangular KMW BAA thermal/daylight/laser-rangefinder optical head at mast apex (Z=3.06..3.28)
    hdb.add_box((0.52, 0.36, 0.26), (mx, my - 0.04, 3.15), mat="Paint_Forest", bevel=0.025)
    hdb.add_box((0.20, 0.06, 0.16), (mx - 0.11, my - 0.23, 3.16), mat="Lens")
    hdb.add_cyl(0.055, 0.06, (mx + 0.12, my - 0.23, 3.16), rot_deg=(90, 0, 0), mat="Lens", segs=10)
    # Roof commander hatch + RWS pedestal base (right-center roof at x=+0.28, y=-0.15)
    hdb.add_cyl(0.32, 0.08, (0.28, -0.15, 1.82), mat="Steel_Dark", segs=14)
    hull = join_objects([hdb.finish()], "Hull")

    # Compact low-profile German FLW / Krauss-Maffei 40 mm GMG RWS (`Turret`/`Gun`/`Muzzle`)
    tx, ty, tz = 0.28, -0.15, 1.86
    tdb = DetailBuilder("FennekRwsTurret", get_mat)
    tdb.add_cyl(0.28, 0.12, (tx, ty, tz + 0.06), mat="Paint_Forest", segs=14)
    tdb.add_box((0.46, 0.50, 0.24), (tx, ty + 0.04, tz + 0.22), mat="Paint_Forest", bevel=0.02)
    # Left EO sight pod & right 40 mm GMG ammo box
    tdb.add_box((0.18, 0.28, 0.24), (tx - 0.26, ty - 0.06, tz + 0.32), mat="Steel_Dark", bevel=0.015)
    tdb.add_box((0.12, 0.05, 0.14), (tx - 0.26, ty - 0.21, tz + 0.32), mat="Lens")
    tdb.add_box((0.20, 0.36, 0.26), (tx + 0.26, ty + 0.02, tz + 0.30), mat="Paint_Olive", bevel=0.015)
    turret = tdb.finish()
    turret.name = "Turret"

    # 40 mm HK GMG automatic grenade launcher + barrel (`Gun`, compact ~0.95 m weapon length)
    gun_y = ty - 0.08
    gun_z = tz + 0.38
    gdb = DetailBuilder("FennekGmgGun", get_mat)
    gdb.add_box((0.18, 0.62, 0.18), (tx, gun_y - 0.06, gun_z), mat="Gun_Metal", bevel=0.015)
    gdb.add_cyl(0.042, 0.52, (tx, gun_y - 0.60, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=10)
    gdb.add_cyl(0.032, 0.03, (tx, gun_y - 0.87, gun_z), rot_deg=(90, 0, 0), mat="Bore", segs=8)
    gun = gdb.finish()
    gun.name = "Gun"

    all_objs = [hull, turret, gun] + wheels
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    dx, dy, dz = _recenter_ground(all_objs)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((tx + dx, ty + dy, tz + dz)))
    repivot_object(gun, Vector((tx + dx, gun_y + dy, gun_z + dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)
    gb = world_aabb([gun])
    add_empty("Muzzle", (tx + dx, gb[2] - 0.03, gun_z + dz), gun)

    hb = world_aabb([hull] + wheels)
    tb_all = world_aabb(all_objs)
    print(
        f"  [fennek dims] hull_L={hb[3]-hb[2]:.2f}m overall_L={tb_all[3]-tb_all[2]:.2f}m "
        f"W={tb_all[1]-tb_all[0]:.2f}m H_mast={tb_all[5]-tb_all[4]:.2f}m (roof=1.78m)"
    )

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "4 off-road wheels + original CC0 Blender German KMW Fennek ultra-low stealth wedge 4x4 "
        "recon hull, 3-pane wrap-around windshield, rear engine deck, extended telescopic BAA "
        "sensor mast and roof 40 mm GMG RWS for Aegis Protocol."
    )
    return _finalize_vehicle("fennek", "fennek_turret_hq.glb", "fennek_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 7. German ARTEC GTK Boxer CRV 8x8 (big mission module + 30 mm RCT30 turret) -> boxer_crv
#    Published: Hull L=7.93 m, W=2.99 m, Hull roof H=2.37 m, Total H=3.40 m,
#    30 mm MK30-2 barrel ~2.55 m (overall L ~8.20 m).
# ---------------------------------------------------------------------------
def build_boxer_crv():
    _reset_scene()
    # Donor: 8 heavy 8x8 wheels from vinish.dev 8x8 Armoured Carrier (ifv_8x8_hq.glb, CC BY 4.0)
    keep = {f"Wheel_{i}{s}" for i in (1, 2, 3, 4) for s in ("L", "R")}
    donors = _import_donor("assets/models/vehicles/ifv_8x8_hq.glb", keep_names=keep, prefix="Apc8")
    # Boxer wide imposing 8x8 stance: axles (-2.55, -1.10, +0.92, +2.38), D=1.24 m, track_x=1.24 m
    axle_ys = (-2.55, -1.10, 0.92, 2.38)
    wheels = _place_apc8x8_wheels(
        list(donors.values()), axle_ys, track_x=1.24, wheel_w=0.46, wheel_d=1.24, hub_mat="Paint_Forest", max_tris=620
    )

    # Build unmistakable German GTK Boxer 8x8: sharply faceted chisel-nose DRIVE MODULE + BIG STEPPED REAR MISSION MODULE!
    hdb = DetailBuilder("BoxerHull", get_mat)
    # 1. Lower stealth-faceted V-belly drive module chassis (Y=-3.96..+3.96)
    _add_prism_loft(
        hdb,
        [
            (0.48, [(-0.88, -3.28), (0.88, -3.28), (0.88, 3.62), (-0.88, 3.62)]),
            (1.22, [(-1.44, -3.96), (1.44, -3.96), (1.46, 3.92), (-1.46, 3.92)]),
            (1.66, [(-1.49, -3.72), (1.49, -3.72), (1.49, 3.94), (-1.49, 3.94)]),
        ],
        mat="Paint_Forest",
        bevel=0.03,
    )
    # 2. Forward DRIVE MODULE sloped chisel nose (Y=-3.74..-0.72, low height Z=1.64..2.08)
    _add_prism_loft(
        hdb,
        [
            (1.64, [(-1.48, -3.74), (1.48, -3.74), (1.48, -0.70), (-1.48, -0.70)]),
            (2.08, [(-1.26, -2.02), (1.26, -2.02), (1.30, -0.70), (-1.30, -0.70)]),
        ],
        mat="Paint_Forest",
        bevel=0.035,
    )
    # Front-right Boxer driver hatch & recessed armored visor + front-left large engine exhaust grille!
    hdb.add_box((0.64, 0.72, 0.24), (0.58, -1.64, 2.12), mat="Paint_Forest", bevel=0.025)
    hdb.add_box((0.48, 0.08, 0.14), (0.58, -2.00, 2.16), mat="Window")
    hdb.add_box((0.96, 1.58, 0.06), (-0.54, -2.68, 1.925), rot_deg=(14.4, 0.0, 0.0), mat="Steel_Dark", bevel=0.012)
    for i in range(6):
        hdb.add_box((0.88, 0.07, 0.045), (-0.54, -3.28 + i * 0.22, 1.77 + i * 0.056), mat="Paint_Forest")

    # 3. SIGNATURE BIG REAR MISSION MODULE (Y=-0.78..+3.92, visibly wider/taller stepped block Z=1.62..2.38!)
    # Clear dark recessed module separation seam at Y=-0.76!
    hdb.add_box((2.96, 0.08, 0.62), (0.0, -0.76, 1.88), mat="Steel_Dark")
    _add_prism_loft(
        hdb,
        [
            (1.56, [(-1.50, -0.72), (1.50, -0.72), (1.50, 3.92), (-1.50, 3.92)]),
            (1.94, [(-1.50, -0.72), (1.50, -0.72), (1.50, 3.92), (-1.50, 3.92)]),
            (2.38, [(-1.26, -0.46), (1.26, -0.46), (1.28, 3.74), (-1.28, 3.74)]),
        ],
        mat="Paint_Olive",
        bevel=0.04,
    )
    # Signature Boxer overhanging faceted composite side armor skirts & wheel cutout fairings
    for sx in (-1.0, 1.0):
        hdb.add_box((0.18, 4.48, 0.56), (sx * 1.44, 1.62, 1.62), mat="Paint_Forest", bevel=0.025)
        hdb.add_box((0.22, 1.18, 0.42), (sx * 1.42, -0.10, 1.38), mat="Paint_Olive", bevel=0.02)
        hdb.add_box((0.26, 0.10, 0.16), (sx * 1.12, -3.92, 1.44), mat="Lamp", bevel=0.01)
        hdb.add_box((0.20, 0.08, 0.22), (sx * 1.14, 3.94, 1.68), mat="Lamp_Red")
    # Heavy rear powered troop ramp & roof hatches
    hdb.add_box((1.72, 0.16, 1.42), (0.0, 3.90, 1.46), mat="Paint_Forest", bevel=0.025)
    hdb.add_cyl(0.96, 0.10, (0.0, 0.92, 2.40), mat="Steel_Dark", segs=18)
    hull = join_objects([hdb.finish()], "Hull")

    # Signature German 30 mm RCT30 / Lance Turret (`Turret`) mounted on the BIG rear mission module (y=+0.92)!
    ty, tz = 0.92, 2.42
    tdb = DetailBuilder("BoxerRct30Turret", get_mat)
    # Sharply faceted angular German composite turret (wider, blockier & more futuristic than VBCI's Dragar!)
    _add_prism_loft(
        tdb,
        [
            (tz, [(-1.08, ty - 1.24), (1.08, ty - 1.24), (1.14, ty + 1.36), (-1.14, ty + 1.36)]),
            (tz + 0.46, [(-1.14, ty - 1.16), (1.14, ty - 1.16), (1.18, ty + 1.42), (-1.18, ty + 1.42)]),
            (tz + 0.80, [(-0.84, ty - 0.72), (0.84, ty - 0.72), (0.94, ty + 1.24), (-0.94, ty + 1.24)]),
        ],
        mat="Paint_Forest",
        bevel=0.035,
    )
    # Recessed armored front wedge cheeks + rear ammo bustle + SEOSS panoramic commander sight
    tdb.add_box((1.38, 0.56, 0.44), (0.0, ty + 1.54, tz + 0.44), mat="Paint_Olive", bevel=0.03)
    # Tall right-rear SEOSS panoramic electro-optical commander sight + gunner front sight
    tdb.add_cyl(0.18, 0.34, (0.56, ty + 0.24, tz + 0.94), mat="Paint_Forest", segs=12)
    tdb.add_box((0.26, 0.26, 0.24), (0.56, ty + 0.24, tz + 1.16), mat="Steel_Dark", bevel=0.02)
    tdb.add_box((0.18, 0.05, 0.14), (0.56, ty + 0.10, tz + 1.16), mat="Lens")
    tdb.add_box((0.36, 0.36, 0.26), (-0.54, ty - 0.62, tz + 0.84), mat="Steel_Dark", bevel=0.02)
    tdb.add_box((0.24, 0.05, 0.16), (-0.54, ty - 0.81, tz + 0.84), mat="Lens")
    # Signature Boxer CRV side-mounted armored MELLS (Spike-LR) twin ATGM pod on left turret cheek!
    tdb.add_box((0.36, 1.22, 0.48), (-1.28, ty + 0.08, tz + 0.48), rot_deg=(-8.0, 0.0, 0.0), mat="Paint_Olive", bevel=0.025)
    tdb.add_box((0.30, 0.08, 0.40), (-1.28, ty - 0.54, tz + 0.56), rot_deg=(-8.0, 0.0, 0.0), mat="Steel_Dark")
    # Dual 4-tube smoke grenade launcher banks on turret flanks
    for sx in (-1.0, 1.0):
        tdb.add_smoke_launcher_bank(
            (sx * 1.10, ty - 0.42, tz + 0.52), yaw_deg=-sx * 18.0, tubes=4, pitch_deg=30.0, mat="Steel_Dark"
        )
    turret = tdb.finish()
    turret.name = "Turret"

    # 30 mm MK30-2/ABM Autocannon (`Gun`, real barrel ~2.55 m from mantlet -> stays flush with/just past hull!)
    mantlet_y = ty - 1.14
    gun_z = tz + 0.42
    gdb = DetailBuilder("BoxerGun30", get_mat)
    # Boxy armored RCT30 gun cradle & sleeve
    gdb.add_box((0.50, 0.44, 0.34), (0.0, mantlet_y + 0.08, gun_z), mat="Paint_Forest", bevel=0.025)
    gdb.add_box((0.22, 0.72, 0.20), (0.0, mantlet_y - 0.44, gun_z), mat="Steel_Dark", bevel=0.015)
    # 30 mm MK30-2 fluted barrel + ABM muzzle programmer brake (2.52 m forward of mantlet -> y = -2.74 m!)
    gdb.add_cyl(0.056, 1.62, (0.0, mantlet_y - 1.54, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=12, r_top=0.044)
    gdb.add_cyl(0.068, 0.24, (0.0, mantlet_y - 2.42, gun_z), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=12)
    gdb.add_cyl(0.036, 0.03, (0.0, mantlet_y - 2.55, gun_z), rot_deg=(90, 0, 0), mat="Bore", segs=8)
    # Coaxial 7.62 mm MG5 barrel
    gdb.add_cyl(0.020, 0.62, (0.18, mantlet_y - 0.40, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=8)
    gun = gdb.finish()
    gun.name = "Gun"

    all_objs = [hull, turret, gun] + wheels
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    dx, dy, dz = _recenter_ground(all_objs)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, Vector((0.0, mantlet_y + dy, gun_z + dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.03, gun_z + dz), gun)
    add_empty("IfvAtgmPod", (-1.28 + dx, ty + 0.08 + dy, tz + 0.48 + dz), turret)

    hb = world_aabb([hull] + wheels)
    tb_all = world_aabb(all_objs)
    print(
        f"  [boxer_crv dims] hull_L={hb[3]-hb[2]:.2f}m overall_L={tb_all[3]-tb_all[2]:.2f}m "
        f"W={tb_all[1]-tb_all[0]:.2f}m H={tb_all[5]-tb_all[4]:.2f}m (30mm barrel=2.55m)"
    )

    cr = (
        "Derived from '8x8 Armoured Carrier' by vinish.dev "
        "(https://vinish.dev/free-3d-models/military-vehicles, CC BY 4.0) 8x8 wheels + original CC0 "
        "Blender German ARTEC GTK Boxer chisel-nose drive module, stepped rear mission module, "
        "faceted 30 mm RCT30 / Lance turret, MELLS ATGM pod and SEOSS sight for Aegis Protocol."
    )
    return _finalize_vehicle("boxer_crv", "boxer_crv_turret_hq.glb", "boxer_crv_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 8. German Diehl IRIS-T SLM Launcher (MAN 8x8 + 8 vertical canisters) -> iris_t_slm
#    Published: MAN SX45/HX81 8x8 L ~10.3 m, W ~3.5 m (deployed jacks),
#    8 vertical rectangular canisters (4 wide x 2 deep, each 4.0 m long, erected +86 deg, H ~7.4 m).
# ---------------------------------------------------------------------------
def build_iris_t_slm():
    _reset_scene()
    # Donor: authentic European MAN 8x8 cab-over carrier from xFORTUNAx Patriot (sam_launcher_hq.glb, CC BY 4.0)
    donors = _import_donor("assets/models/vehicles/sam_launcher_hq.glb", keep_names={"Hull"}, prefix="Man8")
    base = donors["Hull"]
    # Strip Patriot generator house & rear turntable above Z=1.38 behind MAN cab (Y > -2.18)
    _delete_faces(base, lambda c, mn: c.y > -2.18 and c.z > 1.38)
    # Re-paint US desert tan -> German Bundeswehr dark forest green!
    _remap_mats(base, {"Paint_Tan": "Paint_Forest", "Paint_Sand": "Paint_Forest"})

    # Add solid inner cab core + IRIS-T SLM armored mid-chassis equipment shelter + 4 deployed outriggers
    hull_extras = [
        _box("IrCabCore", -1.06, 1.06, -4.32, -2.42, 1.48, 2.52, "Steel_Dark"),
        # Flat steel launcher bed frame along MAN 8x8 rails (Y=-2.15..+5.05)
        _box("IrBed", -1.42, 1.42, -2.12, 5.04, 1.24, 1.48, "Steel_Dark", 0.02),
        # Compact IRIS-T SLM mid-chassis hydraulic/power & datalink shelter behind MAN cab (Y=-2.05..+1.15)
        _box("IrShelter", -1.36, 1.36, -2.02, 1.18, 1.46, 2.74, "Paint_Forest", 0.04),
        _box("IrShVentL", -1.40, -1.34, -1.62, 0.72, 1.84, 2.46, "Steel_Dark", 0.015),
        _box("IrShVentR", 1.34, 1.40, -1.62, 0.72, 1.84, 2.46, "Steel_Dark", 0.015),
        # Roof datalink mast & folding comms dish on equipment shelter
        _cyl("IrCommsPost", (-0.82, -1.35, 2.72), (-0.82, -1.35, 3.62), 0.06, 0.05, 10, "Steel_Dark"),
        _box("IrCommsBox", -1.04, -0.60, -1.52, -1.18, 3.56, 3.84, "Radar", 0.02),
        # 4 heavy deployed IRIS-T SLM ground-stabilizing outrigger jacks (signature firing stance!)
        _box("IrOutBeamF", -1.72, 1.72, -1.25, -0.82, 1.18, 1.44, "Steel_Dark", 0.02),
        _box("IrOutBeamR", -1.72, 1.72, 4.35, 4.78, 1.18, 1.44, "Steel_Dark", 0.02),
        *_add_stabilizer_jacks("IrJackF", (-1.62, 1.62), -1.04, 1.40),
        *_add_stabilizer_jacks("IrJackR", (-1.62, 1.62), 4.56, 1.40),
        # Rear hot-launch blast deflector apron beneath the vertical 8-canister bank
        _box("IrBlastApron", -1.42, 1.42, 2.65, 5.10, 1.46, 1.66, "Steel_Dark", 0.02),
    ]
    extras_joined = join_objects(hull_extras, "IrHullExtras")
    fix_outward_normals(extras_joined, weld_dist=0.0005)
    hull = join_objects([base, extras_joined], "Hull")

    # Rear vertical-launch base & tilt hinge (`Turret`) at y=3.75, z=1.64
    ty, tz = 3.75, 1.64
    tur_parts = [
        _box("IrTurBase", -1.32, 1.32, ty - 0.92, ty + 1.18, tz, tz + 0.36, "Steel_Dark", 0.025),
        _box("IrHingeL", -1.32, -1.08, ty + 0.35, ty + 1.16, tz + 0.32, tz + 1.08, "Paint_Forest", 0.025),
        _box("IrHingeR", 1.08, 1.32, ty + 0.35, ty + 1.16, tz + 0.32, tz + 1.08, "Paint_Forest", 0.025),
        # Twin angled hydraulic erector rams propping the vertical 8-canister rack
        _cyl("IrErectL", (-1.12, ty - 1.55, tz + 0.15), (-1.12, ty - 0.18, tz + 2.45), 0.10, 0.08, 10, "Gun_Metal"),
        _cyl("IrErectR", (1.12, ty - 1.55, tz + 0.15), (1.12, ty - 0.18, tz + 2.45), 0.10, 0.08, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # ICONIC IRIS-T SLM SIGNATURE: 8 VERTICAL RECTANGULAR LAUNCH CANISTERS (4 wide x 2 deep = 8!)
    # Real IRIS-T SL canisters are ~4.0 m long x 0.48 m square, erected vertical (+86 deg)!
    gpiv = Vector((0.0, ty + 0.62, tz + 0.72))
    gun_parts = [
        # Steel erector truss cradle holding the 8 canisters together
        _box("IrFrameBot", -1.24, 1.24, gpiv.y - 3.92, gpiv.y + 0.18, gpiv.z - 0.14, gpiv.z + 0.06, "Steel_Dark", 0.02),
    ]
    # Build 4 columns (X) x 2 rows (Z before tilt -> front-back after +86 deg vertical tilt!) = 8 canisters!
    col_xs = (-0.87, -0.29, 0.29, 0.87)
    row_zs = (0.34, 0.94)
    for ci, cx in enumerate(col_xs):
        for ri, cz_off in enumerate(row_zs):
            # Rectangular 0.48 m x 0.48 m x 4.05 m IRIS-T SL canister box
            gun_parts.append(
                _box(
                    f"IrCan_{ci}_{ri}",
                    cx - 0.24,
                    cx + 0.24,
                    gpiv.y - 3.95,
                    gpiv.y + 0.10,
                    gpiv.z + cz_off - 0.24,
                    gpiv.z + cz_off + 0.24,
                    "Paint_Olive",
                    bevel=0.025,
                )
            )
            # 3 structural clamping collars per canister (gives crisp 8-cell silhouette!)
            for by in (-3.45, -1.95, -0.45):
                gun_parts.append(
                    _box(
                        f"IrCol_{ci}_{ri}_{by:.1f}",
                        cx - 0.265,
                        cx + 0.265,
                        gpiv.y + by - 0.09,
                        gpiv.y + by + 0.09,
                        gpiv.z + cz_off - 0.265,
                        gpiv.z + cz_off + 0.265,
                        "Paint_Forest",
                        bevel=0.012,
                    )
                )
            # Individual dark frangible blowout lid on top + rear exhaust vent
            gun_parts.append(
                _box(
                    f"IrCap_{ci}_{ri}",
                    cx - 0.21,
                    cx + 0.21,
                    gpiv.y - 4.08,
                    gpiv.y - 3.93,
                    gpiv.z + cz_off - 0.21,
                    gpiv.z + cz_off + 0.21,
                    "Steel_Dark",
                    bevel=0.02,
                )
            )
            gun_parts.append(
                _box(
                    f"IrVent_{ci}_{ri}",
                    cx - 0.17,
                    cx + 0.17,
                    gpiv.y + 0.08,
                    gpiv.y + 0.16,
                    gpiv.z + cz_off - 0.17,
                    gpiv.z + cz_off + 0.17,
                    "Bore",
                )
            )

    # Erect 8-canister pack to near-vertical +86 deg (classic IRIS-T SLM vertical launch posture!)
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=86.0)
    gun = join_objects(gun_parts, "Gun")

    for o in (turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    all_objs = [hull, turret, gun]
    dx, dy, dz = _recenter_ground(all_objs)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, (gb[2] + gb[3]) * 0.5, gb[5] + 0.08), gun)

    hb = world_aabb([hull])
    tb_all = world_aabb(all_objs)
    print(
        f"  [iris_t_slm dims] hull_L={hb[3]-hb[2]:.2f}m overall_L={tb_all[3]-tb_all[2]:.2f}m "
        f"W={tb_all[1]-tb_all[0]:.2f}m H={tb_all[5]-tb_all[4]:.2f}m (8x 4.05m canisters)"
    )

    cr = (
        "Derived from 'Patriot Launcher (MAN 8x8) with PAC-2 Missiles' by xFORTUNAx "
        "(https://sketchfab.com/3d-models/c02eb6f436074d62a6d24ac8dc79f04b, CC BY 4.0) MAN 8x8 "
        "chassis & cab re-painted in German Bundeswehr forest green + original CC0 Blender "
        "IRIS-T SLM mid-hull equipment shelter, 4 deployed outrigger jacks and 8 vertical square "
        "IRIS-T SL launch canisters (4x2 block) for Aegis Protocol."
    )
    return _finalize_vehicle(
        "iris_t_slm", "iris_t_slm_turret_hq.glb", "iris_t_slm_turret_lod1.glb", 0.43, cr, no_weld_lod1=True
    )


# ---------------------------------------------------------------------------
# 9. Turkish BMC Kirpi II 4x4 MRAP (ASELSAN SARP 12.7 mm RCWS) -> kirpi
#    Published: L=7.35 m, W=2.64 m, Roof H=2.65 m, Total H w/ SARP RCWS ~3.20 m.
# ---------------------------------------------------------------------------
def build_kirpi():
    _reset_scene()
    # Donor: 4 clean circular MRAP wheels & V-hull underbody from Typhoon-53949 MRAP (Inmate3108, CC BY 4.0)
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", keep_names={"Hull"}, prefix="Typh")
    tmpl_w, typh_rem = _extract_typhoon_wheel_template(donors["Hull"])
    under_part, rest_part = split_mesh_by_predicate(
        typh_rem,
        lambda c, p: c.z < 0.94 and abs(c.x) < 0.84 and -2.35 < c.y < 2.35,
        "KirpiUnderbody",
        "TyphDiscard",
    )
    if rest_part is not None:
        bpy.data.objects.remove(rest_part, do_unlink=True)
    if under_part is not None:
        _remap_mats(under_part, {"Paint_Olive": "Steel_Dark"})
        _scale_around(under_part, (0.0, 0.0, 0.45), 0.92, 1.18, 0.96)

    # BMC Kirpi II long 4x4 wheelbase: front y=-2.18, rear y=+2.02 (wheelbase 4.20 m!), D=1.24 m
    wheel_specs = [
        ("Wheel_FL", -1.12, -2.18, 0.62, 0.44, 1.24),
        ("Wheel_FR", 1.12, -2.18, 0.62, 0.44, 1.24),
        ("Wheel_RL", -1.12, 2.02, 0.62, 0.44, 1.24),
        ("Wheel_RR", 1.12, 2.02, 0.62, 0.44, 1.24),
    ]
    wheels = _place_wheels_from_template(tmpl_w, wheel_specs, hub_mat="Paint_Drab", max_tris=720)

    # Build unmistakable Turkish BMC Kirpi II 4x4 MRAP (L=7.34 m, W=2.66 m, roof Z=2.64 m!)
    mdb = DetailBuilder("KirpiBody", get_mat)
    # 1. High-clearance V-shaped mine-resistant monocoque lower hull (Z=0.64..1.42)
    _add_prism_loft(
        mdb,
        [
            (0.64, [(-0.52, -2.95), (0.52, -2.95), (0.52, 3.10), (-0.52, 3.10)]),
            (1.18, [(-1.18, -3.44), (1.18, -3.44), (1.20, 3.30), (-1.20, 3.30)]),
            (1.44, [(-1.28, -3.48), (1.28, -3.48), (1.28, 3.32), (-1.28, 3.32)]),
        ],
        mat="Paint_Drab",
        bevel=0.03,
    )
    # 2. Iconic BMC Kirpi steeply sloped armored front engine hood (Y=-3.46..-1.34, Z=1.40..2.10)
    _add_prism_loft(
        mdb,
        [
            (1.40, [(-1.24, -3.46), (1.24, -3.46), (1.26, -1.32), (-1.26, -1.32)]),
            (1.88, [(-1.02, -3.38), (1.02, -3.38), (1.20, -1.32), (-1.20, -1.32)]),
            (2.08, [(-0.84, -3.08), (0.84, -3.08), (1.06, -1.32), (-1.06, -1.32)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Trapezoidal armored louvered radiator grille + recessed quad headlights + heavy protruding winch bullbar!
    mdb.add_box((1.36, 0.12, 0.48), (0.0, -3.45, 1.62), mat="Steel_Dark", bevel=0.015)
    for gz in (1.46, 1.58, 1.70, 1.82):
        mdb.add_box((1.26, 0.14, 0.04), (0.0, -3.47, gz), mat="Gun_Metal")
    for sx in (-0.92, 0.92):
        mdb.add_box((0.28, 0.10, 0.18), (sx, -3.45, 1.52), mat="Lamp", bevel=0.01)
    mdb.add_box((2.52, 0.38, 0.36), (0.0, -3.56, 1.08), mat="Steel_Dark", bevel=0.025)
    mdb.add_box((1.48, 0.10, 0.10), (0.0, -3.66, 1.84), mat="Steel_Dark")
    for sx in (-0.70, 0.70):
        mdb.add_box((0.10, 0.10, 0.78), (sx, -3.66, 1.46), mat="Steel_Dark")

    # 3. Long, tall, sharply inward-canted BMC Kirpi II armored monocoque troop cabin (Y=-1.38..+3.36, Z=1.40..2.64)
    _add_prism_loft(
        mdb,
        [
            (1.40, [(-1.28, -1.38), (1.28, -1.38), (1.28, 3.34), (-1.28, 3.34)]),
            (2.02, [(-1.28, -1.38), (1.28, -1.38), (1.28, 3.34), (-1.28, 3.34)]),
            (2.64, [(-1.08, -1.04), (1.08, -1.04), (1.10, 3.24), (-1.10, 3.24)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Split armored windshield + armored brow visor
    for sx in (-0.52, 0.52):
        mdb.add_box((0.86, 0.08, 0.46), (sx, -1.22, 2.32), rot_deg=(-26.0, 0.0, 0.0), mat="Window")
    mdb.add_box((0.14, 0.12, 0.50), (0.0, -1.24, 2.32), rot_deg=(-26.0, 0.0, 0.0), mat="Paint_Drab")
    mdb.add_box((2.14, 0.28, 0.08), (0.0, -1.28, 2.60), rot_deg=(12.0, 0.0, 0.0), mat="Steel_Dark")

    # Signature Kirpi II side profile: 4 armored side windows per side with mesh/shutter frames + big mid stowage lockers!
    for sx in (-1.0, 1.0):
        for wy, ww in ((-0.58, 0.62), (0.36, 0.50), (1.30, 0.50), (2.24, 0.50)):
            mdb.add_box((0.06, ww, 0.34), (sx * 1.19, wy, 2.30), rot_deg=(0.0, -sx * 17.0, 0.0), mat="Window")
            mdb.add_box((0.08, ww + 0.08, 0.06), (sx * 1.22, wy, 2.11), mat="Steel_Dark")
            mdb.add_cyl(0.06, 0.06, (sx * 1.26, wy, 1.92), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=8)
        # Flared wheel arches + heavy mid-hull armored tool/battery lockers + crew step
        for wy in (-2.18, 2.02):
            mdb.add_box((0.36, 1.56, 0.14), (sx * 1.18, wy, 1.42), mat="Paint_Olive", bevel=0.02)
        mdb.add_box((0.30, 2.24, 0.52), (sx * 1.14, -0.08, 1.08), mat="Paint_Olive", bevel=0.025)
        mdb.add_box((0.18, 2.18, 0.08), (sx * 1.24, -0.08, 0.72), mat="Steel_Dark")
        # Rooftop luggage/cage rails & rear taillights
        mdb.add_box((0.06, 3.05, 0.14), (sx * 1.04, 1.48, 2.72), mat="Steel_Dark")
        mdb.add_box((0.18, 0.08, 0.24), (sx * 1.04, 3.36, 1.58), mat="Lamp_Red")
    # Right-side tall desert snorkel + rear troop ramp door + externally mounted rear spare wheel
    mdb.add_cyl(0.085, 1.42, (1.28, -1.40, 2.02), mat="Steel_Dark", segs=10)
    mdb.add_box((0.22, 0.22, 0.20), (1.28, -1.40, 2.74), mat="Steel_Dark", bevel=0.02)
    mdb.add_box((1.24, 0.12, 1.42), (-0.22, 3.35, 1.88), mat="Paint_Olive", bevel=0.025)
    mdb.add_cyl(0.56, 0.34, (0.50, 3.52, 1.82), rot_deg=(90, 0, 0), mat="Rubber", segs=18)
    mdb.add_cyl(0.28, 0.36, (0.50, 3.52, 1.82), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=14)
    # Rooftop HVAC pack & forward RCWS pedestal ring
    mdb.add_box((1.12, 0.88, 0.24), (0.0, 2.15, 2.76), mat="Paint_Olive", bevel=0.025)
    mdb.add_cyl(0.46, 0.10, (0.0, -0.18, 2.66), mat="Steel_Dark", segs=16)

    hull_parts = [mdb.finish()] + ([under_part] if under_part is not None else [])
    hull = join_objects(hull_parts, "Hull")

    # Signature Turkish ASELSAN SARP 12.7 mm Stabilized RCWS (`Turret`/`Gun`/`Muzzle`, total H ~3.22 m!)
    ty, tz = -0.18, 2.70
    tdb = DetailBuilder("KirpiSarpTurret", get_mat)
    tdb.add_cyl(0.40, 0.14, (0.0, ty, tz + 0.07), mat="Paint_Drab", segs=16)
    # Angular SARP yoke housing
    tdb.add_box((0.58, 0.54, 0.28), (0.0, ty + 0.06, tz + 0.26), mat="Paint_Drab", bevel=0.025)
    # Signature SARP left-offset thermal/daylight EO sensor box + right-side 12.7 mm ammo drum!
    tdb.add_box((0.26, 0.36, 0.32), (-0.34, ty - 0.08, tz + 0.38), mat="Paint_Olive", bevel=0.02)
    tdb.add_box((0.18, 0.05, 0.20), (-0.34, ty - 0.27, tz + 0.38), mat="Lens")
    tdb.add_box((0.24, 0.42, 0.32), (0.34, ty + 0.04, tz + 0.36), mat="Paint_Olive", bevel=0.02)
    # Twin rear smoke dischargers on RCWS
    tdb.add_smoke_launcher_bank((-0.34, ty + 0.26, tz + 0.42), yaw_deg=14.0, tubes=2, pitch_deg=32.0, mat="Steel_Dark")
    tdb.add_smoke_launcher_bank((0.34, ty + 0.26, tz + 0.42), yaw_deg=-14.0, tubes=2, pitch_deg=32.0, mat="Steel_Dark")
    turret = tdb.finish()
    turret.name = "Turret"

    # 12.7 mm M2HB heavy machine gun inside SARP cradle (`Gun`, barrel length ~1.14 m!)
    gun_y = ty - 0.06
    gun_z = tz + 0.42
    gdb = DetailBuilder("KirpiSarpGun", get_mat)
    gdb.add_box((0.16, 0.62, 0.18), (0.0, gun_y - 0.04, gun_z), mat="Gun_Metal", bevel=0.015)
    gdb.add_cyl(0.036, 0.32, (0.0, gun_y - 0.48, gun_z), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=10)
    gdb.add_cyl(0.024, 0.84, (0.0, gun_y - 1.02, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=10)
    gdb.add_cyl(0.016, 0.03, (0.0, gun_y - 1.45, gun_z), rot_deg=(90, 0, 0), mat="Bore", segs=8)
    gun = gdb.finish()
    gun.name = "Gun"

    all_objs = [hull, turret, gun] + wheels
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    dx, dy, dz = _recenter_ground(all_objs)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, Vector((0.0, gun_y + dy, gun_z + dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.03, gun_z + dz), gun)

    hb = world_aabb([hull] + wheels)
    tb_all = world_aabb(all_objs)
    print(
        f"  [kirpi dims] hull_L={hb[3]-hb[2]:.2f}m overall_L={tb_all[3]-tb_all[2]:.2f}m "
        f"W={tb_all[1]-tb_all[0]:.2f}m H={tb_all[5]-tb_all[4]:.2f}m (SARP 12.7mm L=1.14m)"
    )

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "4 off-road wheels & V-hull underbody + original CC0 Blender Turkish BMC Kirpi II 4x4 "
        "bonneted armored MRAP cabin, bullbar, 4 side gun-port windows, snorkel, rear spare tire "
        "and roof ASELSAN SARP 12.7 mm RCWS for Aegis Protocol."
    )
    return _finalize_vehicle("kirpi", "kirpi_turret_hq.glb", "kirpi_turret_lod1.glb", 0.43, cr)


BUILDERS = {
    "homar_k": build_homar_k,
    "bohdana": build_bohdana,
    "baba_yaga": build_baba_yaga,
    "vbci": build_vbci,
    "caesar_sph": build_caesar_sph,
    "fennek": build_fennek,
    "boxer_crv": build_boxer_crv,
    "iris_t_slm": build_iris_t_slm,
    "kirpi": build_kirpi,
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    only = None
    if "--only" in argv:
        idx = argv.index("--only")
        if idx + 1 < len(argv):
            only = {r.strip() for r in argv[idx + 1].split(",") if r.strip()}

    results = {}
    if META_OUT.exists() and only is not None:
        try:
            results = json.loads(META_OUT.read_text(encoding="utf-8"))
        except Exception:
            results = {}

    for role, fn in BUILDERS.items():
        if only is not None and role not in only:
            continue
        print(f"\n================ BUILDING {role} ================")
        results[role] = fn()

    META_OUT.parent.mkdir(parents=True, exist_ok=True)
    META_OUT.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print("\n=== K2B SUMMARY ===")
    for role, r in results.items():
        print(
            f"  {role:14s} HQ={r['tris_hq']:5d} LOD1={r['tris_lod1']:5d} "
            f"({r['lod1_pct']:4.1f}%) size_m={r['size_m']}"
        )


if __name__ == "__main__":
    main()
