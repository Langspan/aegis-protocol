#!/usr/bin/env python3
"""Headless Blender 5.3 kitbash pipeline for Pass K3B — 10 North Korea & Belarus derived
vehicles/UCAV plus 2 unique strategic buildings (`strategic_us`, `strategic_ir`).

All derived vehicles/UCAV use ONLY already-committed CC BY 4.0 repo donors plus original
CC0 Blender hard-surface geometry; the 2 strategic buildings use the repo's CC0
`building_lib.py` + `BuildingMaterials` PBR pipeline.

Built roles (Vehicles/UCAV: +Z forward, ground origin, LOD0 <= 40k, LOD1 35-55% + ShadowProxy;
Buildings: -Z forward, building_pbr=true, footprint fill <= 85%, LOD0 <= 30k, LOD1 35-55%):
  1. chonma_ifv   (NK)      - M-2010 Chunma-D 8x8 APC (twin 14.5 mm KPVT + Bulsae-3 ATGM)
  2. m2020_mbt    (NK)      - M2020 Cheonma-2 MBT (T-72-style hull + T-14-like slab turret + APS + Bulsae)
  3. koksan       (NK)      - M-1989 Koksan 170 mm SPG (long tracked hull + open 170 mm L/52 gun)
  4. kn25_mlrs    (NK)      - KN-25 600 mm Super-MLRS (4-axle 8x8 truck + 4 huge 600 mm tubes)
  5. pongae5      (NK)      - Pongae-5 (KN-06) SAM (6x6 TEL + 4 S-300-style cylindrical canisters)
  6. saetbyol9    (NK)      - Saetbyol-9 MALE UCAV (Reaper-class airframe + 6 pylons + PusherProp)
  7. cayman_scout (Belarus) - Caiman 4x4 amphibious recon car (BRDM-2-derived V-hull + 12.7 mm NSVT)
  8. volat_v2     (Belarus) - MZKT-690003 Volat V2 8x8 IFV (Adunok-BM 30 mm + Konkurs-RB ATGM)
  9. polonez_m    (Belarus) - Polonez-M 8x8 MZKT-7930 MLRS (two 4-tube 301 mm pods)
 10. groza_ew     (Belarus) - Groza-S 6x6 EW truck (telescopic antenna mast + rotating EwDish array)
 11. strategic_us (USA)     - Strategic Command (STRATCOM bunker, stealth canopy, twin radomes, RadarDish)
 12. strategic_ir (Iran)    - Missile City Silo (hardened tunnel bunker, open blast silo, upright Shahab-3)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/build_kitbash_k3b.py -- [--only role1,role2]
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
from process_realmodels1_aircraft import _add_team_wing_stripes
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


class _MeshAcc:
    """Lightweight multi-material bmesh accumulator for hard-surface armor parts."""

    def __init__(self):
        self.bm = bmesh.new()
        self.mat_order = []
        self.mat_map = {}

    def _m_idx(self, mat_name):
        if mat_name not in self.mat_map:
            self.mat_map[mat_name] = len(self.mat_order)
            self.mat_order.append(get_mat(mat_name))
        return self.mat_map[mat_name]

    def add_box(self, pos, size, mat="Steel_Dark", rot=(0.0, 0.0, 0.0), bevel=0.0):
        sx, sy, sz = size
        ret = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = ret["verts"]
        bmesh.ops.transform(self.bm, matrix=Matrix.Diagonal((sx, sy, sz, 1.0)), verts=verts)
        if bevel > 0.0:
            edges = list({e for v in verts for e in v.link_edges})
            bev = bmesh.ops.bevel(
                self.bm,
                geom=edges,
                offset=min(bevel, min(sx, sy, sz) * 0.35),
                segments=1,
                affect="EDGES",
                clamp_overlap=True,
            )
            verts = [v for v in (set(verts) | set(bev.get("verts", []))) if v.is_valid]
        m_idx = self._m_idx(mat)
        for f in {f for v in verts for f in v.link_faces}:
            f.material_index = m_idx
        xf = Matrix.Translation(Vector(pos)) @ Euler(rot, "XYZ").to_matrix().to_4x4()
        bmesh.ops.transform(self.bm, matrix=xf, verts=verts)

    def add_cyl(self, p0, p1, r1, r2, segs, mat="Steel_Dark"):
        a, b = Vector(p0), Vector(p1)
        vec = b - a
        depth = max(vec.length, 1e-4)
        mid = (a + b) * 0.5
        rot_m = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
        ret = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=segs,
            radius1=r1,
            radius2=r2,
            depth=depth,
            matrix=Matrix.Translation(mid) @ rot_m,
        )
        m_idx = self._m_idx(mat)
        for f in {f for v in ret["verts"] for f in v.link_faces}:
            f.material_index = m_idx

    def to_object(self, name):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(name + "_Mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mat in self.mat_order:
            mesh.materials.append(mat)
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


DetailBuilder = _MeshAcc

ROOT = Path(__file__).resolve().parents[2]
AIRCRAFT_DIR = ROOT / "assets" / "models" / "aircraft"
META_OUT = Path(
    "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/kitbash_k3b_meta.json"
)

AIR_MATS.setdefault("Team_Stripe", ((0.18, 0.20, 0.22), 0.10, 0.64))
AIR_MATS.setdefault("Paint_SlateGrey", ((0.085, 0.098, 0.112), 0.12, 0.66))
AIR_MATS.setdefault("Paint_LightGrey", ((0.16, 0.18, 0.195), 0.12, 0.66))
AIR_MATS.setdefault("Paint_DarkGrey", ((0.035, 0.038, 0.042), 0.18, 0.62))
AIR_MATS.setdefault("Paint_Ordnance", ((0.34, 0.35, 0.33), 0.10, 0.62))
AIR_MATS.setdefault("Dark_Metal", ((0.055, 0.060, 0.066), 0.48, 0.50))
AIR_MATS.setdefault("Band_Yellow", ((0.52, 0.38, 0.04), 0.08, 0.58))
AIR_MATS.setdefault("Blade", ((0.018, 0.020, 0.022), 0.18, 0.68))
AIR_MATS.setdefault("Glass", ((0.012, 0.024, 0.036), 0.40, 0.10))


# ---------------------------------------------------------------------------
# Shared donor & hard-surface geometry helpers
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
        for idx, slot in enumerate(o.material_slots):
            if slot.material is not None:
                mname = slot.material.name.split(".")[0]
                o.data.materials[idx] = get_mat(mname)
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


def _rotate_objs_about(objs, pivot, pitch_deg=0.0):
    """Positive pitch lifts -Y nose UP toward +Z around X axis at `pivot`."""
    rot = Matrix.Rotation(math.radians(-pitch_deg), 4, "X")
    piv = Vector(pivot)
    xform = Matrix.Translation(piv) @ rot @ Matrix.Translation(-piv)
    for o in objs:
        _transform_verts(o, xform)


def _recenter_ground(objs):
    ab = world_aabb(objs)
    dx = -(ab[0] + ab[1]) * 0.5
    dy = -(ab[2] + ab[3]) * 0.5
    dz = -ab[4]
    _scale_shift_objs(objs, dx=dx, dy=dy, dz=dz)
    return dx, dy, dz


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


def _xform_box(name, size_xyz, xform, mat_name, bevel=0.0):
    bm = bmesh.new()
    sx, sy, sz = size_xyz
    m = xform @ Matrix.Diagonal((sx, sy, sz, 1.0))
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


def _add_flush_quad(db, p0, p1, p2, p3, inset_u=0.10, inset_v=0.14, thick=0.035, mat="Window", ref_pt=(0.0, 0.0, 1.1)):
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
    mid = (q[0] + q[1] + q[2] + q[3]) * 0.25
    if n.dot(mid - Vector(ref_pt)) < 0.0:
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


def _build_parabolic_dish(name, center, radius, depth, tilt_deg, segs=22, rings=4):
    """Builds a concave parabolic reflector dish facing -Y tilted up by `tilt_deg`."""
    bm = bmesh.new()
    front_rings = []
    back_rings = []
    thick = max(0.045, radius * 0.07)
    center_f = bm.verts.new((0.0, 0.0, 0.0))
    center_b = bm.verts.new((0.0, 0.0, -thick))
    for ri in range(1, rings + 1):
        t = ri / rings
        r = radius * t
        z = depth * (t * t)
        fr, br = [], []
        for si in range(segs):
            ang = 2.0 * math.pi * si / segs
            x = math.cos(ang) * r
            y = math.sin(ang) * r
            fr.append(bm.verts.new((x, y, z)))
            br.append(bm.verts.new((x, y, z - thick * (1.0 - 0.35 * t))))
        front_rings.append(fr)
        back_rings.append(br)
    for si in range(segs):
        sj = (si + 1) % segs
        bm.faces.new((center_f, front_rings[0][si], front_rings[0][sj]))
        bm.faces.new((center_b, back_rings[0][sj], back_rings[0][si]))
    for ri in range(rings - 1):
        for si in range(segs):
            sj = (si + 1) % segs
            bm.faces.new((front_rings[ri][si], front_rings[ri + 1][si], front_rings[ri + 1][sj], front_rings[ri][sj]))
            bm.faces.new((back_rings[ri][sj], back_rings[ri + 1][sj], back_rings[ri + 1][si], back_rings[ri][si]))
    for si in range(segs):
        sj = (si + 1) % segs
        bm.faces.new((front_rings[-1][si], back_rings[-1][si], back_rings[-1][sj], front_rings[-1][sj]))

    rad = math.radians(tilt_deg)
    aim_dir = Vector((0.0, -math.cos(rad), math.sin(rad))).normalized()
    rot = aim_dir.to_track_quat("Z", "Y").to_matrix().to_4x4()
    xform = Matrix.Translation(Vector(center)) @ rot
    for v in bm.verts:
        v.co = xform @ v.co
    return _new_obj_from_bm(name, bm, "Radar"), aim_dir


def _clone_obj(src, new_name):
    copy = src.copy()
    copy.data = src.data.copy()
    copy.name = new_name
    bpy.context.collection.objects.link(copy)
    return copy


def _extract_typhoon_wheel_template(typh_hull):
    w, rem = split_mesh_by_predicate(
        typh_hull,
        lambda c, p: abs(c.x - (-1.10)) < 0.25 and math.hypot(c.y - (-1.825), c.z - 0.585) < 0.62,
        "WheelTemplate",
        "TyphRem",
    )
    if w is None:
        raise RuntimeError("Failed to extract wheel from typhoon_mrap_turret_hq.glb")
    return w, rem


def _place_wheels_from_template(template_wheel, wheel_specs, hub_mat="Steel_Dark", max_tris=900):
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
                lx = (v.co.x - cx0) * (-sx if need_flip else sx)
                ly = (v.co.y - cy0) * sy
                lz = (v.co.z - cz0) * sz
                v.co.x = tx + lx
                v.co.y = ay + ly
                v.co.z = tz + lz
            if need_flip:
                bm = bmesh.new()
                bm.from_mesh(w.data)
                bmesh.ops.reverse_faces(bm, faces=bm.faces)
                bm.to_mesh(w.data)
                bm.free()
            w.data.update()
            _remap_mats(w, {"Paint_Olive": hub_mat, "Paint_Tan": hub_mat})
            placed.append(w)
    for o in wheel_objs:
        bpy.data.objects.remove(o, do_unlink=True)
    return placed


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
    _reset_scene()
    donors = _import_donor(rel_path, keep_names={node_name}, prefix="Gear")
    gear = donors[node_name]
    _delete_faces(
        gear,
        lambda c, mn: not (
            (mn in ("Track", "Rubber") and c.z <= z_max_track)
            or (abs(c.x) >= x_hub_min and c.z <= z_hub_max)
        ),
    )
    paint_map = {
        "Paint_Tan": hub_paint_mat,
        "Paint_Sand": hub_paint_mat,
        "Paint_Olive": hub_paint_mat,
        "Paint_Green": hub_paint_mat,
        "Paint_Forest": hub_paint_mat,
        "Paint_GreyGreen": hub_paint_mat,
        "Paint_Drab": hub_paint_mat,
    }
    _remap_mats(gear, paint_map)
    x0, x1, y0, y1, z0, z1 = world_aabb([gear])
    cx, cy = (x0 + x1) * 0.5, (y0 + y1) * 0.5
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


def _export_vehicle(role, hq_name, lod1_name, lod1_ratio, copyright_text, no_weld_lod1=False):
    """Exports HQ GLB, decimates to 1-surface LOD1 atlas + ShadowProxy, writes prefab."""
    mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in mesh_objs:
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(mesh_objs)
    tris_hq = total_tris(mesh_objs)
    x0, x1, y0, y1, z0, z1 = world_aabb(mesh_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]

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
    total_lod1 = tris_lod1 + sh_tris

    lod1_path = VEHICLES_DIR / lod1_name
    export_scene_glb(lod1_path, copyright_text)

    hq_rel = f"assets/models/vehicles/{hq_name}"
    lod1_rel = f"assets/models/vehicles/{lod1_name}"
    write_prefab(role, hq_rel, lod1_rel)
    pct_mesh = 100.0 * tris_lod1 / max(tris_hq, 1)
    pct_tot = 100.0 * total_lod1 / max(tris_hq, 1)
    nodes = sorted(o.name for o in bpy.data.objects)
    print(
        f"OK {role:14s} | HQ={tris_hq:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={tris_lod1:5d}+{sh_tris}sh={total_lod1:5d} ({pct_tot:4.1f}% tot / {pct_mesh:4.1f}% mesh) "
        f"| size_m={size_gltf} | nodes={nodes}"
    )
    return {
        "role": role,
        "path": f"res://{hq_rel}",
        "lod1": f"res://{lod1_rel}",
        "prefab": f"res://assets/models/vehicles/prefabs/{role}.tscn",
        "size_m": size_gltf,
        "tris_hq": tris_hq,
        "tris_lod1_mesh": tris_lod1,
        "tris_lod1_total": total_lod1,
        "lod1_pct": round(pct_tot, 1),
    }


# ---------------------------------------------------------------------------
# 1. chonma_ifv (North Korea) — M-2010 Chunma-D 8x8 APC (twin 14.5 mm + Bulsae-3)
# Real published dims: Hull L=7.65 m, W=2.90 m, H=2.62 m (boat hull, paired 2+2 wheels)
# ---------------------------------------------------------------------------
def build_chonma_ifv():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    w_tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    if rem is not None:
        bpy.data.objects.remove(rem, do_unlink=True)

    # Classic BTR-80 / M-2010 paired 2+2 wheel spacing with central troop side-door gap!
    axle_ys = [-2.50, -1.16, 1.06, 2.40]
    wheel_specs = []
    for idx, ay in enumerate(axle_ys, start=1):
        wheel_specs.append((f"Wheel_{idx}L", -1.24, ay, 0.56, 0.38, 1.12))
        wheel_specs.append((f"Wheel_{idx}R", 1.24, ay, 0.56, 0.38, 1.12))
    wheels = _place_wheels_from_template(w_tmpl, wheel_specs, hub_mat="Paint_Olive", max_tris=650)

    db = DetailBuilder()
    # BTR-80 / M-2010 boat-shaped amphibious 8x8 hull (L=7.65 m: y=-3.82..+3.83, W=2.84 m)
    _add_prism_loft(
        db,
        [
            (0.54, [(-0.88, -3.22), (0.88, -3.22), (1.02, -2.10), (1.02, 2.75), (0.86, 3.68), (-0.86, 3.68), (-1.02, 2.75), (-1.02, -2.10)]),
            (1.20, [(-1.05, -3.82), (1.05, -3.82), (1.42, -2.85), (1.42, 3.35), (1.18, 3.82), (-1.18, 3.82), (-1.42, 3.35), (-1.42, -2.85)]),
            (1.62, [(-0.96, -3.40), (0.96, -3.40), (1.36, -2.55), (1.36, 3.30), (1.10, 3.76), (-1.10, 3.76), (-1.36, 3.30), (-1.36, -2.55)]),
            (1.88, [(-0.82, -2.35), (0.82, -2.35), (1.10, -1.65), (1.10, 2.25), (0.96, 3.32), (-0.96, 3.32), (-1.10, 2.25), (-1.10, -1.65)]),
        ],
        mat="Paint_Olive",
        bevel=0.025,
    )
    # Recessed twin driver/commander armored windshield visors on sloped bow
    _add_flush_quad(
        db,
        (-0.88, -3.28, 1.62),
        (-0.08, -3.28, 1.62),
        (-0.08, -2.42, 1.86),
        (-0.78, -2.42, 1.86),
        inset_u=0.14,
        inset_v=0.22,
        thick=0.04,
        mat="Window",
    )
    _add_flush_quad(
        db,
        (0.08, -3.28, 1.62),
        (0.88, -3.28, 1.62),
        (0.78, -2.42, 1.86),
        (0.08, -2.42, 1.86),
        inset_u=0.14,
        inset_v=0.22,
        thick=0.04,
        mat="Window",
    )
    # Forward hinged wave-deflector trim vane
    db.add_box((0.0, -3.76, 1.24), (1.88, 0.08, 0.40), "Paint_Drab", rot=(math.radians(32.0), 0.0, 0.0))
    # Wheel arch mudguards & side troop door between axles 2 and 3 (distinctive BTR/M-2010 cue)
    for sx in (-1.0, 1.0):
        db.add_box((sx * 1.43, -0.05, 1.28), (0.08, 1.02, 0.72), "Paint_Drab")
        db.add_box((sx * 1.45, -0.05, 0.88), (0.14, 0.94, 0.08), "Steel_Dark")
        # Side firing ports along upper hull slope
        for py in (-1.65, -0.85, 0.55, 1.35):
            db.add_box((sx * 1.28, py, 1.66), (0.08, 0.16, 0.12), "Steel_Dark")
        # Headlights with brush guards
        db.add_box((sx * 0.92, -3.66, 1.38), (0.20, 0.14, 0.16), "Lamp")
        db.add_box((sx * 0.92, -3.72, 1.38), (0.24, 0.04, 0.22), "Steel_Dark")
        # Rear exhaust pipes along aft flanks
        db.add_cyl((sx * 1.18, 2.35, 1.66), (sx * 1.18, 3.62, 1.56), 0.075, 0.075, 10, "Steel_Dark")
    # Sloped rear engine-deck louver grilles & rear waterjet propulsion shroud
    for lx in (-0.48, 0.48):
        db.add_box((lx, 2.55, 1.88), (0.72, 1.18, 0.06), "Steel_Dark")
    db.add_cyl((0.0, 3.68, 1.02), (0.0, 3.92, 1.02), 0.26, 0.22, 14, "Steel_Dark")
    db.add_cyl((0.0, 3.88, 1.02), (0.0, 3.94, 1.02), 0.19, 0.19, 12, "Bore")
    # Roof hatches behind turret
    for hx in (-0.38, 0.38):
        db.add_box((hx, 0.85, 1.91), (0.52, 0.62, 0.07), "Paint_Drab")
    # Axle differential tubes connecting left & right wheels under belly
    for ay in axle_ys:
        db.add_cyl((-1.15, ay, 0.56), (1.15, ay, 0.56), 0.11, 0.11, 10, "Steel_Dark")
    hull = db.to_object("Hull")
    fix_outward_normals(hull, weld_dist=0.0004)

    # Compact conical M-2010 KPA turret at y=-0.78, z=1.88
    ty, tz = -0.78, 1.88
    tdb = DetailBuilder()
    tdb.add_cyl((0.0, ty, tz), (0.0, ty, tz + 0.14), 0.84, 0.80, 16, "Steel_Dark")
    tdb.add_cyl((0.0, ty, tz + 0.12), (0.0, ty, tz + 0.58), 0.82, 0.54, 14, "Paint_Olive")
    # Armored gun mantlet housing & commander cupola hatch
    tdb.add_box((0.0, ty - 0.68, tz + 0.38), (0.56, 0.46, 0.36), "Paint_Drab")
    tdb.add_cyl((0.18, ty + 0.10, tz + 0.60), (0.18, ty + 0.10, tz + 0.70), 0.24, 0.22, 12, "Paint_Drab")
    tdb.add_box((-0.26, ty - 0.26, tz + 0.64), (0.20, 0.22, 0.18), "Steel_Dark")
    tdb.add_box((-0.26, ty - 0.38, tz + 0.64), (0.14, 0.04, 0.12), "Lens")
    # Side smoke grenade dischargers (3 per side)
    for sx in (-1.0, 1.0):
        for k in range(3):
            tdb.add_cyl(
                (sx * 0.66, ty + 0.12 - k * 0.12, tz + 0.42),
                (sx * 0.78, ty - 0.06 - k * 0.12, tz + 0.54),
                0.042,
                0.042,
                8,
                "Steel_Dark",
            )
    turret = tdb.to_object("Turret")
    fix_outward_normals(turret, weld_dist=0.0004)

    # Overhead/side Bulsae-3 ATGM tube pod (`IfvAtgmPod`, signature NK upgrade on M-2010!)
    pdb = DetailBuilder()
    pdb.add_box((0.58, ty + 0.02, tz + 0.52), (0.16, 0.38, 0.24), "Steel_Dark")
    pdb.add_cyl((0.76, ty - 0.72, tz + 0.66), (0.76, ty + 0.62, tz + 0.50), 0.115, 0.115, 12, "Paint_Drab")
    pdb.add_cyl((0.76, ty - 0.74, tz + 0.66), (0.76, ty - 0.68, tz + 0.66), 0.12, 0.09, 12, "Steel_Dark")
    pdb.add_cyl((0.76, ty + 0.60, tz + 0.50), (0.76, ty + 0.68, tz + 0.49), 0.12, 0.12, 12, "Bore")
    atgm_pod = pdb.to_object("IfvAtgmPod")
    fix_outward_normals(atgm_pod, weld_dist=0.0004)

    # Twin 14.5 mm KPVT heavy machine gun barrels (`Gun`, 1.40 m long -> reaches y=-2.82, well inside bow -3.82!)
    gpiv = Vector((0.0, ty - 0.76, tz + 0.38))
    gdb = DetailBuilder()
    gdb.add_box((0.0, gpiv.y + 0.04, gpiv.z), (0.34, 0.26, 0.20), "Steel_Dark")
    for gx in (-0.09, 0.09):
        gdb.add_cyl((gx, gpiv.y - 0.06, gpiv.z), (gx, gpiv.y - 0.62, gpiv.z), 0.042, 0.036, 10, "Gun_Metal")
        gdb.add_cyl((gx, gpiv.y - 0.60, gpiv.z), (gx, gpiv.y - 1.34, gpiv.z), 0.028, 0.024, 10, "Gun_Metal")
        gdb.add_cyl((gx, gpiv.y - 1.32, gpiv.z), (gx, gpiv.y - 1.44, gpiv.z), 0.034, 0.038, 10, "Steel_Dark")
        gdb.add_cyl((gx, gpiv.y - 1.43, gpiv.z), (gx, gpiv.y - 1.46, gpiv.z), 0.018, 0.018, 8, "Bore")
    gun = gdb.to_object("Gun")
    fix_outward_normals(gun, weld_dist=0.0004)

    all_objs = [hull, turret, atgm_pod, gun] + wheels
    dx, dy, dz = _recenter_ground(all_objs)
    tpiv = Vector((0.0 + dx, ty + dy, tz + dz))
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, tpiv)
    repivot_object(atgm_pod, tpiv)
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(atgm_pod, turret)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gpiv.x, gpiv.y - 1.46, gpiv.z), gun)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "8 off-road wheels + original CC0 Blender North Korean M-2010 Chunma-D 8x8 amphibious boat hull, "
        "paired 2+2 wheel spacing, conical turret, twin 14.5 mm KPVT & Bulsae-3 ATGM pod."
    )
    return _export_vehicle("chonma_ifv", "chonma_ifv_turret_hq.glb", "chonma_ifv_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 2. m2020_mbt (North Korea) — M2020 Cheonma-2 MBT
# Real published dims: Hull L=7.55 m, Overall L (gun fwd)=10.20 m (~2.65 m overhang),
# W=3.68 m, H=2.72 m (T-72-style tracked chassis + T-14-like angular slab turret + 4 APS + twin Bulsae)
# ---------------------------------------------------------------------------
def build_m2020_mbt():
    # Donor: tracked running gear & lower hull from T-72 (jorasketch, CC BY 4.0)
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/t72_turret_hq.glb",
        "Hull",
        z_max_track=1.18,
        x_hub_min=1.08,
        z_hub_max=0.92,
        target_track_w=3.44,
        target_track_l=6.92,
        target_track_h=1.05,
        hub_paint_mat="Paint_Olive",
    )
    # Clip any protruding donor T-72 front/rear mudguard strips past the track sprockets
    # Check every vertex of each face (not just centroid) so long low strips cannot overhang!
    bm_g = bmesh.new()
    bm_g.from_mesh(gear.data)
    drop_f = [
        f
        for f in bm_g.faces
        if any(v.co.y < -3.38 or v.co.y > 3.42 for v in f.verts)
        or any(v.co.y < -3.05 and v.co.z < 0.28 for v in f.verts)
    ]
    if drop_f:
        bmesh.ops.delete(bm_g, geom=drop_f, context="FACES")
    bm_g.to_mesh(gear.data)
    bm_g.free()
    gear.data.update()
    if count_tris(gear) > 13000:
        decimate_obj(gear, 12000, merge_thresh=0.002)

    db = DetailBuilder()
    # Elongated T-72-derived M2020 armored hull (L=7.55 m: y=-3.80..+3.75, W=3.68 m with skirts)
    _add_prism_loft(
        db,
        [
            (0.46, [(-1.08, -3.28), (1.08, -3.28), (1.14, 3.40), (-1.14, 3.40)]),
            (0.98, [(-1.68, -3.80), (1.68, -3.80), (1.72, 3.68), (-1.72, 3.68)]),
            (1.38, [(-1.58, -2.85), (1.58, -2.85), (1.68, 3.55), (-1.68, 3.55)]),
            (1.44, [(-1.42, -2.55), (1.42, -2.55), (1.54, 3.35), (-1.54, 3.35)]),
        ],
        mat="Paint_Olive",
        bevel=0.025,
    )
    # Sloped composite upper glacis ERA bricks (M2020 tiled front glacis)
    for ix in range(-3, 4):
        db.add_box(
            (ix * 0.42, -3.32, 1.18),
            (0.38, 0.72, 0.11),
            "Paint_Drab",
            rot=(math.radians(22.0), 0.0, 0.0),
        )
    # Full-length heavy composite side skirts (front 2/3 solid slabs + rear 1/3 slat cage — iconic M2020!)
    for sx in (-1.0, 1.0):
        # 5 heavy composite forward skirt blocks
        for k in range(5):
            db.add_box((sx * 1.78, -2.95 + k * 0.92, 0.94), (0.14, 0.86, 0.66), "Paint_Drab")
        # Rear engine-bay slat bar armor cage (4 horizontal bars + vertical posts)
        for rz in (0.64, 0.82, 1.00, 1.18):
            db.add_box((sx * 1.81, 2.52, rz), (0.06, 2.25, 0.045), "Steel_Dark")
        for ry in (1.50, 2.20, 2.90, 3.55):
            db.add_box((sx * 1.78, ry, 0.92), (0.10, 0.06, 0.62), "Steel_Dark")
        # Headlights & front fender mudflaps
        db.add_box((sx * 1.38, -3.76, 1.12), (0.22, 0.14, 0.16), "Lamp")
        db.add_box((sx * 1.46, -3.74, 0.76), (0.48, 0.10, 0.34), "Rubber")
    # Rear engine deck louver grilles + twin external fuel drums (classic T-72 lineage) + rear slat cage
    for lx in (-0.64, 0.64):
        db.add_box((lx, 2.38, 1.46), (1.02, 1.45, 0.06), "Steel_Dark")
    for fx in (-0.82, 0.82):
        db.add_cyl((fx - 0.38, 3.74, 1.24), (fx + 0.38, 3.74, 1.24), 0.23, 0.23, 12, "Paint_Drab")
    for rz in (0.76, 0.96, 1.16):
        db.add_box((0.0, 3.92, rz), (2.95, 0.05, 0.045), "Steel_Dark")
    # Driver periscope hood center-front
    db.add_box((0.0, -2.74, 1.46), (0.56, 0.34, 0.14), "Paint_Olive")
    db.add_box((0.0, -2.91, 1.46), (0.36, 0.04, 0.08), "Lens")
    hull_upper = db.to_object("HullUpper")
    fix_outward_normals(hull_upper, weld_dist=0.0004)
    hull = join_objects([gear, hull_upper], "Hull")

    # T-14-like wide angular slab turret (`Turret`) with Abrams/Armata bustle & 4 corner APS tubes!
    ty, tz = -0.35, 1.44
    tdb = DetailBuilder()
    tdb.add_cyl((0.0, ty, tz), (0.0, ty, tz + 0.12), 1.18, 1.14, 18, "Steel_Dark")
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-0.88, ty - 1.72), (0.88, ty - 1.72), (1.42, ty - 0.70), (1.36, ty + 1.45), (1.16, ty + 2.38), (-1.16, ty + 2.38), (-1.36, ty + 1.45), (-1.42, ty - 0.70)]),
            (tz + 0.56, [(-0.92, ty - 1.88), (0.92, ty - 1.88), (1.46, ty - 0.78), (1.38, ty + 1.45), (1.20, ty + 2.46), (-1.20, ty + 2.46), (-1.38, ty + 1.45), (-1.46, ty - 0.78)]),
            (tz + 0.84, [(-0.76, ty - 1.38), (0.76, ty - 1.38), (1.24, ty - 0.55), (1.20, ty + 1.42), (1.12, ty + 2.38), (-1.12, ty + 2.38), (-1.20, ty + 1.42), (-1.24, ty - 0.55)]),
        ],
        mat="Paint_Olive",
        bevel=0.03,
    )
    # Recessed armored gun mantlet mask
    tdb.add_box((0.0, ty - 1.84, tz + 0.48), (0.82, 0.42, 0.46), "Paint_Drab")
    # Slatted rear turret bustle basket (M2020 signature rear silhouette)
    for rz in (tz + 0.34, tz + 0.52, tz + 0.70):
        tdb.add_box((0.0, ty + 2.66, rz), (2.28, 0.05, 0.04), "Steel_Dark")
        for sx in (-1.0, 1.0):
            tdb.add_box((sx * 1.24, ty + 2.08, rz), (0.05, 1.18, 0.04), "Steel_Dark")
    # 4 corner hard-kill APS triple-tube launchers (2 front cheeks, 2 rear flanks — iconic M2020 feature!)
    for sx in (-1.0, 1.0):
        # Forward cheek APS triple-tube cluster
        for k in range(3):
            tdb.add_cyl(
                (sx * (1.24 + k * 0.06), ty - 1.05 + k * 0.14, tz + 0.18),
                (sx * (1.46 + k * 0.06), ty - 1.24 + k * 0.14, tz + 0.24),
                0.055,
                0.055,
                8,
                "Steel_Dark",
            )
        # Rear flank APS cluster
        for k in range(2):
            tdb.add_cyl(
                (sx * 1.36, ty + 0.85 + k * 0.16, tz + 0.22),
                (sx * 1.56, ty + 0.96 + k * 0.16, tz + 0.28),
                0.055,
                0.055,
                8,
                "Steel_Dark",
            )
        # Turret cheek radar panels (AESA APS sensors)
        tdb.add_box((sx * 1.28, ty - 1.26, tz + 0.54), (0.28, 0.08, 0.24), "Radar", rot=(0.0, 0.0, sx * math.radians(28.0)))
    # Twin right-side Bulsae-3 ATGM canister pod (distinctive Cheonma-2 feature!)
    tdb.add_box((1.44, ty + 0.10, tz + 0.56), (0.20, 0.56, 0.30), "Steel_Dark")
    for dz_t in (-0.12, 0.12):
        tdb.add_cyl((1.62, ty - 0.68, tz + 0.62 + dz_t), (1.62, ty + 0.78, tz + 0.48 + dz_t), 0.105, 0.105, 10, "Paint_Drab")
        tdb.add_cyl((1.62, ty - 0.70, tz + 0.62 + dz_t), (1.62, ty - 0.64, tz + 0.62 + dz_t), 0.11, 0.085, 10, "Steel_Dark")
    # Panoramic commander CITV sight, gunner thermal doghouse, hatches & 30 mm AGS/MG cupola
    tdb.add_cyl((-0.56, ty + 0.22, tz + 0.84), (-0.56, ty + 0.22, tz + 1.24), 0.18, 0.16, 12, "Paint_Drab")
    tdb.add_box((-0.56, ty + 0.06, tz + 1.14), (0.22, 0.14, 0.16), "Lens")
    tdb.add_box((0.52, ty - 0.78, tz + 0.98), (0.36, 0.44, 0.28), "Paint_Drab")
    tdb.add_box((0.52, ty - 1.01, tz + 0.98), (0.24, 0.04, 0.18), "Lens")
    tdb.add_cyl((0.56, ty + 0.35, tz + 0.84), (0.56, ty + 0.35, tz + 0.96), 0.36, 0.34, 14, "Paint_Drab")
    tdb.add_cyl((-0.42, ty + 0.85, tz + 0.84), (-0.42, ty + 0.85, tz + 0.94), 0.34, 0.32, 14, "Paint_Drab")
    # Roof 7.62/12.7 mm MG mount
    tdb.add_cyl((0.56, ty + 0.22, tz + 1.12), (0.56, ty - 0.56, tz + 1.16), 0.032, 0.025, 8, "Gun_Metal")
    turret = tdb.to_object("Turret")
    fix_outward_normals(turret, weld_dist=0.0004)

    # 125 mm Smoothbore Main Gun (`Gun`): total length from mantlet pivot (y=-2.08) to muzzle (y=-6.46) = 4.38 m
    # Overhang beyond front glacis (-3.80) = 2.66 m -> overall L = 10.22 m (exact real Cheonma-2 proportion!)
    gpiv = Vector((0.0, ty - 1.73, tz + 0.48))
    gdb = DetailBuilder()
    gdb.add_cyl((0.0, gpiv.y + 0.10, gpiv.z), (0.0, gpiv.y - 1.45, gpiv.z), 0.135, 0.115, 16, "Paint_Olive")
    # Bore evacuator (fume extractor) mid-barrel
    gdb.add_cyl((0.0, gpiv.y - 1.40, gpiv.z), (0.0, gpiv.y - 2.38, gpiv.z), 0.155, 0.155, 16, "Paint_Drab")
    # Forward thermal-sleeved 125 mm tube + muzzle reference sensor
    gdb.add_cyl((0.0, gpiv.y - 2.35, gpiv.z), (0.0, gpiv.y - 4.32, gpiv.z), 0.105, 0.095, 16, "Gun_Metal")
    gdb.add_cyl((0.0, gpiv.y - 4.26, gpiv.z), (0.0, gpiv.y - 4.38, gpiv.z), 0.115, 0.105, 16, "Steel_Dark")
    gdb.add_box((0.0, gpiv.y - 4.28, gpiv.z + 0.13), (0.06, 0.10, 0.09), "Steel_Dark")
    gdb.add_cyl((0.0, gpiv.y - 4.36, gpiv.z), (0.0, gpiv.y - 4.40, gpiv.z), 0.065, 0.065, 12, "Bore")
    gun = gdb.to_object("Gun")
    fix_outward_normals(gun, weld_dist=0.0004)

    all_objs = [hull, turret, gun]
    dx, dy, dz = _recenter_ground(all_objs)
    tpiv = Vector((0.0 + dx, ty + dy, tz + dz))
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, tpiv)
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gpiv.x, gpiv.y - 4.40, gpiv.z), gun)

    cr = (
        "Derived from 'T-72' by jorasketch "
        "(https://sketchfab.com/3d-models/t-72-44642db0628240a89c205e9a4c1e334b, CC BY 4.0) "
        "tracked running gear + original CC0 Blender North Korean M2020 Cheonma-2 elongated hull, "
        "composite/slat skirts, T-14-style angular slab turret, 4 corner APS tubes, twin Bulsae-3 ATGM pod & 125 mm gun."
    )
    return _export_vehicle("m2020_mbt", "m2020_mbt_turret_hq.glb", "m2020_mbt_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 3. koksan (North Korea) — M-1989 Koksan 170 mm Self-Propelled Siege Gun
# Real published dims: Hull L=8.25 m (+ twin rear spades -> 8.95 m), W=3.32 m,
# 170 mm L/52 barrel = 8.90 m total (breech to muzzle brake), elevated +11 deg,
# forward overhang beyond hull bow = ~3.55 m -> overall L = ~12.50 m (1.51x hull, NOT 2x!).
# ---------------------------------------------------------------------------
def build_koksan():
    # Donor: 6-roadwheel tracked running gear from K-2 Black Panther (jjj0605, CC BY 4.0)
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/k2_turret_hq.glb",
        "Hull",
        z_max_track=1.25,
        x_hub_min=1.08,
        z_hub_max=1.00,
        target_track_w=3.26,
        target_track_l=7.65,
        target_track_h=1.02,
        hub_paint_mat="Paint_Olive",
    )

    db = DetailBuilder()
    # Long M-1989 Koksan tracked chassis (hull y=-4.12..+4.13 = 8.25 m, W=3.32 m)
    _add_prism_loft(
        db,
        [
            (0.46, [(-1.05, -3.72), (1.05, -3.72), (1.08, 3.85), (-1.08, 3.85)]),
            (1.06, [(-1.62, -4.12), (1.62, -4.12), (1.64, 4.13), (-1.64, 4.13)]),
            (1.48, [(-1.58, -3.50), (1.58, -3.50), (1.60, 4.02), (-1.60, 4.02)]),
        ],
        mat="Paint_Olive",
        bevel=0.025,
    )
    # Forward enclosed M-1989 armored crew cab & ammo locker (y=-3.55..-0.55, roof z=2.36 m)
    _add_prism_loft(
        db,
        [
            (1.46, [(-1.46, -3.55), (1.46, -3.55), (1.48, -0.52), (-1.48, -0.52)]),
            (2.14, [(-1.38, -3.28), (1.38, -3.28), (1.42, -0.56), (-1.42, -0.56)]),
            (2.36, [(-1.26, -2.92), (1.26, -2.92), (1.34, -0.62), (-1.34, -0.62)]),
        ],
        mat="Paint_Olive",
        bevel=0.025,
    )
    # Twin front cab armored windshield slits (flush) & roof hatches
    for sx in (-1.0, 1.0):
        x0, x1 = (sx * 0.16, sx * 1.10) if sx > 0 else (sx * 1.10, sx * 0.16)
        _add_flush_quad(
            db,
            (x0, -3.38, 1.82),
            (x1, -3.38, 1.82),
            (x1 * 0.96, -3.14, 2.22),
            (x0 * 0.96, -3.14, 2.22),
            inset_u=0.08,
            inset_v=0.14,
            thick=0.035,
            mat="Window",
            ref_pt=(0.0, -2.0, 1.8),
        )
        db.add_box((sx * 1.24, -4.08, 1.24), (0.22, 0.14, 0.16), "Lamp")
        # Side ammo stowage boxes along open mid-rear gun deck (M-1989 carries 12 rounds!)
        db.add_box((sx * 1.38, 0.72, 1.72), (0.42, 2.25, 0.48), "Paint_Drab")
        # Side fenders
        db.add_box((sx * 1.64, 0.0, 1.12), (0.08, 7.90, 0.24), "Paint_Drab")
    # Front A-frame barrel travel lock stanchion mounted at front bow
    for sx in (-1.0, 1.0):
        db.add_cyl((sx * 0.62, -3.76, 1.48), (sx * 0.26, -3.86, 2.74), 0.065, 0.055, 8, "Steel_Dark")
    db.add_box((0.0, -3.86, 2.74), (0.58, 0.18, 0.16), "Steel_Dark")
    # Open rear working platform deck & twin massive hydraulic recoil spades at stern (+Y)
    db.add_box((0.0, 1.85, 1.50), (2.25, 4.35, 0.08), "Steel_Dark")
    for sx in (-1.0, 1.0):
        # Twin large triangular/rectangular Koksan hydraulic rear recoil spades
        db.add_box((sx * 0.95, 4.46, 0.68), (0.98, 0.24, 1.28), "Paint_Drab", rot=(math.radians(-18.0), 0.0, 0.0))
        db.add_box((sx * 0.95, 4.66, 0.16), (1.02, 0.34, 0.26), "Steel_Dark")
        db.add_cyl((sx * 0.95, 3.85, 1.36), (sx * 0.95, 4.42, 0.74), 0.11, 0.10, 10, "Gun_Metal")
    # Engine deck exhausts behind forward cab
    for sx in (-1.0, 1.0):
        db.add_cyl((sx * 1.12, -0.52, 1.62), (sx * 1.12, -0.52, 2.58), 0.09, 0.08, 10, "Steel_Dark")
    hull_upper = db.to_object("HullUpper")
    fix_outward_normals(hull_upper, weld_dist=0.0004)
    hull = join_objects([gear, hull_upper], "Hull")

    # Open rear gun pedestal & trunnion carriage (`Turret`) at y=+1.65, z=1.54
    ty, tz = 1.65, 1.54
    tdb = DetailBuilder()
    tdb.add_cyl((0.0, ty, tz), (0.0, ty, tz + 0.20), 0.96, 0.90, 16, "Steel_Dark")
    tdb.add_box((0.0, ty, tz + 0.36), (1.68, 1.65, 0.32), "Paint_Olive")
    # Twin tall open gun carriage side cheeks + equilibrator cylinders + gunner sight
    for sx in (-1.0, 1.0):
        tdb.add_box((sx * 0.64, ty + 0.04, tz + 0.92), (0.30, 1.24, 0.92), "Paint_Olive")
        tdb.add_cyl((sx * 0.44, ty - 0.50, tz + 0.56), (sx * 0.44, ty - 0.06, tz + 1.38), 0.095, 0.085, 10, "Gun_Metal")
    # Rear fold-down loading tray & elevation handwheels
    tdb.add_box((0.0, ty + 1.08, tz + 0.62), (0.64, 0.92, 0.12), "Steel_Dark")
    tdb.add_box((-0.88, ty - 0.18, tz + 0.96), (0.24, 0.42, 0.38), "Paint_Drab")
    tdb.add_cyl((-0.88, ty - 0.42, tz + 1.06), (-0.88, ty - 0.20, tz + 1.06), 0.075, 0.075, 10, "Lens")
    turret = tdb.to_object("Turret")
    fix_outward_normals(turret, weld_dist=0.0004)

    # Iconic M-1989 Koksan 170 mm L/52 Long-Range Siege Cannon (`Gun`)
    # Total barrel length from breech (+1.35 m behind trunnion) to muzzle brake tip (-7.55 m ahead) = 8.90 m!
    # At +11.5 deg elevation, muzzle sits at y = 1.65 - 7.55*cos(11.5) = -5.75 m (only 1.63 m? Wait:
    # Let's place trunnion at y=+0.95 so breech is at +2.35 (well inside stern +4.13) and muzzle reaches
    # y = 0.95 - 7.55*cos(11.5) = -6.45 -> forward overhang beyond bow (-4.12) = 2.33 m,
    # Wait: let's check real Koksan overhang: real M-1989 hull ~8.25 m, overall ~12.5-13.5 m ->
    # overhang ~3.3-3.6 m past bow! To get ~3.45 m overhang with 8.90 m barrel, put trunnion at y=+0.35:
    # breech at y=+1.85 (cleanly over rear deck, 2.25 m ahead of stern!), muzzle at y=-7.45 ->
    # overhang = 3.33 m past bow, overall L = 4.83 - (-7.45) = 12.28 m (1.49x hull L)!
    # Let's shift Turret to ty = +0.55 so trunnion is at y=+0.55:
    _scale_shift_objs([turret], dy=-1.10)
    ty = 0.55
    gpiv = Vector((0.0, ty, tz + 1.12))
    gun_parts = [
        _box("KkBreech", -0.34, 0.34, gpiv.y + 0.20, gpiv.y + 1.38, gpiv.z - 0.30, gpiv.z + 0.30, "Gun_Metal", 0.025),
        _cyl("KkBreechPlug", (0.0, gpiv.y + 1.38, gpiv.z), (0.0, gpiv.y + 1.62, gpiv.z), 0.22, 0.18, 12, "Steel_Dark"),
        _box("KkCradle", -0.38, 0.38, gpiv.y - 2.15, gpiv.y + 0.30, gpiv.z - 0.28, gpiv.z + 0.26, "Paint_Olive", 0.025),
        # Signature massive Koksan twin upper recoil & recuperator cylinders
        _cyl("KkRecupL", (-0.21, gpiv.y - 2.45, gpiv.z + 0.34), (-0.21, gpiv.y + 0.45, gpiv.z + 0.34), 0.125, 0.125, 12, "Gun_Metal"),
        _cyl("KkRecupR", (0.21, gpiv.y - 2.45, gpiv.z + 0.34), (0.21, gpiv.y + 0.45, gpiv.z + 0.34), 0.125, 0.125, 12, "Gun_Metal"),
        # Forged 170 mm L/52 stepped long barrel (total tube length = 8.95 m from breech to brake tip!)
        _cyl("KkTube1", (0.0, gpiv.y - 2.10, gpiv.z), (0.0, gpiv.y - 4.45, gpiv.z), 0.23, 0.20, 16, "Paint_Olive"),
        _cyl("KkCollar", (0.0, gpiv.y - 4.40, gpiv.z), (0.0, gpiv.y - 4.66, gpiv.z), 0.24, 0.21, 14, "Steel_Dark"),
        _cyl("KkTube2", (0.0, gpiv.y - 4.62, gpiv.z), (0.0, gpiv.y - 7.15, gpiv.z), 0.195, 0.165, 16, "Gun_Metal"),
        # Signature heavy slotted multi-baffle 170 mm muzzle brake (length 0.72 m)
        _cyl("KkBrakeBase", (0.0, gpiv.y - 7.12, gpiv.z), (0.0, gpiv.y - 7.30, gpiv.z), 0.22, 0.26, 16, "Steel_Dark"),
        _box("KkBrakeBody", -0.27, 0.27, gpiv.y - 7.82, gpiv.y - 7.26, gpiv.z - 0.22, gpiv.z + 0.22, "Gun_Metal", 0.02),
        _box("KkBrakeSlot1", -0.29, 0.29, gpiv.y - 7.48, gpiv.y - 7.36, gpiv.z - 0.15, gpiv.z + 0.15, "Bore"),
        _box("KkBrakeSlot2", -0.29, 0.29, gpiv.y - 7.70, gpiv.y - 7.58, gpiv.z - 0.15, gpiv.z + 0.15, "Bore"),
        _cyl("KkBore", (0.0, gpiv.y - 7.80, gpiv.z), (0.0, gpiv.y - 7.86, gpiv.z), 0.135, 0.135, 12, "Bore"),
    ]
    pitch_deg = 12.0
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=pitch_deg)
    gun = join_objects(gun_parts, "Gun")
    fix_outward_normals(gun, weld_dist=0.0004)

    all_objs = [hull, turret, gun]
    dx, dy, dz = _recenter_ground(all_objs)
    tpiv = Vector((0.0 + dx, ty + dy, tz + dz))
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, tpiv)
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    rad = math.radians(pitch_deg)
    muzzle_len = 7.86
    add_empty(
        "Muzzle",
        (gpiv.x, gpiv.y - muzzle_len * math.cos(rad), gpiv.z + muzzle_len * math.sin(rad)),
        gun,
    )

    cr = (
        "Derived from 'K-2 Black Panther' by jjj0605 (pejucho) "
        "(https://sketchfab.com/3d-models/k-2-black-panther-d9f38b6b64c640ccba86e09e82112a57, CC BY 4.0) "
        "6-roadwheel tracked running gear + original CC0 Blender North Korean M-1989 Koksan 8.25 m chassis, "
        "forward crew cab, twin rear hydraulic spades, open carriage & 8.95 m 170 mm L/52 siege gun."
    )
    return _export_vehicle("koksan", "koksan_turret_hq.glb", "koksan_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 4. kn25_mlrs (North Korea) — KN-25 600 mm Super-Large MLRS (4-axle 8x8, 4 huge tubes)
# Real published dims: Tatra T815 8x8 TEL L=10.6 m, W=2.88 m (3.34 m w/ jacks),
# 4 massive 600 mm cylindrical tubes (0.74 m OD x 7.50 m long) elevated +22 deg -> H=5.25 m.
# ---------------------------------------------------------------------------
def build_kn25_mlrs():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    w_tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    if rem is not None:
        bpy.data.objects.remove(rem, do_unlink=True)

    # 4-axle 8x8 Tatra T815 spacing (front pair + rear pair)
    axle_ys = [-3.65, -2.08, 1.92, 3.48]
    wheel_specs = []
    for idx, ay in enumerate(axle_ys, start=1):
        wheel_specs.append((f"Wheel_{idx}L", -1.22, ay, 0.64, 0.44, 1.28))
        wheel_specs.append((f"Wheel_{idx}R", 1.22, ay, 0.64, 0.44, 1.28))
    wheels = _place_wheels_from_template(w_tmpl, wheel_specs, hub_mat="Paint_Olive", max_tris=680)

    parts = [
        # Heavy 8x8 Tatra ladder chassis frame & flatbed deck (y=-5.30..+5.25 = 10.55 m)
        _box("KnFrameL", -0.82, -0.50, -5.22, 5.18, 0.84, 1.28, "Steel_Dark", 0.02),
        _box("KnFrameR", 0.50, 0.82, -5.22, 5.18, 0.84, 1.28, "Steel_Dark", 0.02),
        _box("KnDeck", -1.36, 1.36, -1.95, 5.20, 1.26, 1.50, "Paint_Olive", 0.025),
        # Armored Tatra T815 cab-over crew cabin (y=-5.25..-2.75, roof z=3.02 m)
        _box("KnCabLower", -1.34, 1.34, -5.25, -2.75, 1.08, 2.04, "Paint_Olive", 0.04),
        _box("KnCabUpper", -1.30, 1.30, -5.18, -2.78, 2.00, 3.02, "Paint_Olive", 0.04),
        _box("KnBumper", -1.42, 1.42, -5.36, -5.14, 0.72, 1.12, "Steel_Dark", 0.02),
        _box("KnGrille", -0.88, 0.88, -5.28, -5.20, 1.22, 1.88, "Steel_Dark", 0.015),
        # Split armored cab windshield & side cab windows
        _box("KnWinL", -1.16, -0.06, -5.21, -5.14, 2.12, 2.78, "Window"),
        _box("KnWinR", 0.06, 1.16, -5.21, -5.14, 2.12, 2.78, "Window"),
        _box("KnSideWinL", -1.33, -1.28, -4.82, -3.65, 2.14, 2.76, "Window"),
        _box("KnSideWinR", 1.28, 1.33, -4.82, -3.65, 2.14, 2.76, "Window"),
        _box("KnHeadL", -1.20, -0.96, -5.34, -5.24, 0.86, 1.02, "Lamp"),
        _box("KnHeadR", 0.96, 1.20, -5.34, -5.24, 0.86, 1.02, "Lamp"),
        # Cab roof hatch & blast shield brow
        _box("KnCabRoofRack", -1.18, 1.18, -4.90, -2.92, 3.00, 3.10, "Steel_Dark", 0.015),
        # Mid-chassis electronics/generator bay behind cab (y=-2.65..-0.45)
        _box("KnEquipBay", -1.32, 1.32, -2.65, -0.55, 1.48, 2.78, "Paint_Drab", 0.03),
        _box("KnLouverL", -1.36, -1.30, -2.35, -0.85, 1.78, 2.52, "Steel_Dark"),
        _box("KnLouverR", 1.30, 1.36, -2.35, -0.85, 1.78, 2.52, "Steel_Dark"),
        # Side fuel tanks & wheel fenders
        _box("KnTankL", -1.34, -0.84, -1.15, 0.95, 0.68, 1.26, "Steel_Dark", 0.02),
        _box("KnTankR", 0.84, 1.34, -1.15, 0.95, 0.68, 1.26, "Steel_Dark", 0.02),
        # Stabilizer outrigger crossbeams (mid & rear)
        _box("KnOutBeam1", -1.68, 1.68, -0.35, 0.15, 1.08, 1.34, "Steel_Dark", 0.02),
        _box("KnOutBeam2", -1.68, 1.68, 4.42, 4.92, 1.08, 1.34, "Steel_Dark", 0.02),
    ]
    parts.extend(_add_stabilizer_jacks("KnJackF", [-1.52, 1.52], -0.10, 1.22))
    parts.extend(_add_stabilizer_jacks("KnJackR", [-1.52, 1.52], 4.67, 1.22))
    for i, ay in enumerate(axle_ys):
        parts.append(_cyl(f"KnAxle{i}", (-1.15, ay, 0.64), (1.15, ay, 0.64), 0.12, 0.12, 10, "Steel_Dark"))
    hull = join_objects(parts, "Hull")
    fix_outward_normals(hull, weld_dist=0.0004)

    # Rear azimuth turntable & elevation forks (`Turret`) at y=+2.65, z=1.50
    ty, tz = 2.65, 1.50
    tur_parts = [
        _cyl("KnTurRing", (0.0, ty, tz), (0.0, ty, tz + 0.24), 1.18, 1.12, 18, "Steel_Dark"),
        _box("KnTurBase", -1.16, 1.16, ty - 1.15, ty + 1.40, tz + 0.20, tz + 0.54, "Paint_Olive", 0.03),
        _box("KnForkL", -1.12, -0.84, ty + 0.65, ty + 1.55, tz + 0.48, tz + 1.35, "Steel_Dark", 0.025),
        _box("KnForkR", 0.84, 1.12, ty + 0.65, ty + 1.55, tz + 0.48, tz + 1.35, "Steel_Dark", 0.025),
        # Twin hydraulic elevation rams
        _cyl("KnRamL", (-0.68, ty - 0.65, tz + 0.50), (-0.68, ty - 0.95, tz + 1.72), 0.10, 0.085, 10, "Gun_Metal"),
        _cyl("KnRamR", (0.68, ty - 0.65, tz + 0.50), (0.68, ty - 0.95, tz + 1.72), 0.10, 0.085, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")
    fix_outward_normals(turret, weld_dist=0.0004)

    # Iconic 4 HUGE 600 mm KN-25 cylindrical launch tubes (2x2 bank, OD=0.76 m, L=7.50 m!)
    gpiv = Vector((0.0, ty + 1.12, tz + 1.16))
    gun_parts = [
        # Heavy structural cradle frame clamping the 4 huge 600 mm tubes
        _box("KnCradleSpine", -0.86, 0.86, gpiv.y - 4.45, gpiv.y + 0.85, gpiv.z - 0.14, gpiv.z + 0.16, "Steel_Dark", 0.02),
    ]
    tube_y0 = gpiv.y - 6.15  # front mouth
    tube_y1 = gpiv.y + 1.35  # rear exhaust bell (total tube L = 7.50 m!)
    tube_centers = [
        (-0.46, gpiv.z + 0.44),
        (0.46, gpiv.z + 0.44),
        (-0.46, gpiv.z + 1.24),
        (0.46, gpiv.z + 1.24),
    ]
    for idx, (tx, tzc) in enumerate(tube_centers):
        gun_parts.append(_cyl(f"KnTube{idx}", (tx, tube_y0, tzc), (tx, tube_y1, tzc), 0.37, 0.37, 16, "Paint_Drab"))
        # Prominent flanged clamp collars along each massive 600 mm tube (reads cleanly from 40 m!)
        for cy in (tube_y0 + 0.55, tube_y0 + 2.55, tube_y0 + 4.75, tube_y1 - 0.55):
            gun_parts.append(_cyl(f"KnRing{idx}_{cy:.1f}", (tx, cy - 0.12, tzc), (tx, cy + 0.12, tzc), 0.405, 0.405, 16, "Steel_Dark"))
        # Front frangible dome cap & dark blast ring + rear blast cone
        gun_parts.append(_cyl(f"KnCapF{idx}", (tx, tube_y0 - 0.16, tzc), (tx, tube_y0, tzc), 0.22, 0.37, 14, "Paint_Grey"))
        gun_parts.append(_cyl(f"KnBoreR{idx}", (tx, tube_y1, tzc), (tx, tube_y1 + 0.10, tzc), 0.33, 0.33, 14, "Bore"))
    # Outer vertical tie-straps joining the 2x2 cluster into one unmistakable super-MLRS block
    for cy in (tube_y0 + 0.55, tube_y0 + 2.55, tube_y0 + 4.75, tube_y1 - 0.55):
        gun_parts.append(_box(f"KnClampH_{cy:.1f}", -0.92, 0.92, cy - 0.11, cy + 0.11, gpiv.z + 0.78, gpiv.z + 0.90, "Steel_Dark", 0.015))
        gun_parts.append(_box(f"KnClampV_{cy:.1f}", -0.08, 0.08, cy - 0.11, cy + 0.11, gpiv.z + 0.12, gpiv.z + 1.62, "Steel_Dark", 0.015))

    pitch_deg = 18.0
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=pitch_deg)
    gun = join_objects(gun_parts, "Gun")
    fix_outward_normals(gun, weld_dist=0.0004)

    all_objs = [hull, turret, gun] + wheels
    dx, dy, dz = _recenter_ground(all_objs)
    tpiv = Vector((0.0 + dx, ty + dy, tz + dz))
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, tpiv)
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    rad = math.radians(pitch_deg)
    # Muzzle at front center of elevated 2x2 tube cluster
    rel_y = -6.32
    rel_z = 0.84
    my = gpiv.y + rel_y * math.cos(rad) - rel_z * math.sin(rad)
    mz = gpiv.z - rel_y * math.sin(rad) + rel_z * math.cos(rad)
    add_empty("Muzzle", (gpiv.x, my, mz), gun)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "8 heavy off-road wheels + original CC0 Blender North Korean KN-25 8x8 Tatra-style cab-over TEL, "
        "4 stabilizer jacks & 4 massive 600 mm cylindrical launch tubes."
    )
    return _export_vehicle("kn25_mlrs", "kn25_mlrs_turret_hq.glb", "kn25_mlrs_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 5. pongae5 (North Korea) — Pongae-5 (KN-06) SAM TEL (6x6 cab-over + 4 near-vertical tubes)
# Real published dims: 6x6 Taebaeksan-96 / KamAZ-derived heavy TEL L=10.1 m, W=3.48 m (w/ jacks),
# 4 cylindrical ribbed S-300-style SAM canisters (OD=0.64 m x 6.90 m long) erected at +80 deg -> H=7.65 m.
# ---------------------------------------------------------------------------
def build_pongae5():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    w_tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    if rem is not None:
        bpy.data.objects.remove(rem, do_unlink=True)

    # 6x6 heavy DPRK TEL wheel layout (1 front steer axle + 2 rear tandem bogie axles)
    axle_ys = [-3.35, 1.55, 3.15]
    wheel_specs = []
    for idx, ay in enumerate(axle_ys, start=1):
        wheel_specs.append((f"Wheel_{idx}L", -1.18, ay, 0.62, 0.44, 1.24))
        wheel_specs.append((f"Wheel_{idx}R", 1.18, ay, 0.62, 0.44, 1.24))
    wheels = _place_wheels_from_template(w_tmpl, wheel_specs, hub_mat="Paint_Olive", max_tris=720)

    parts = [
        # Heavy 6x6 TEL chassis frame & rear deck (y=-4.95..+5.05 = 10.0 m)
        _box("PnFrameL", -0.80, -0.48, -4.90, 4.98, 0.80, 1.24, "Steel_Dark", 0.02),
        _box("PnFrameR", 0.48, 0.80, -4.90, 4.98, 0.80, 1.24, "Steel_Dark", 0.02),
        _box("PnDeck", -1.34, 1.34, -2.10, 4.98, 1.22, 1.46, "Paint_Olive", 0.025),
        # Armored Taebaeksan-96 / KamAZ-style cab-over cab (y=-4.95..-2.65, roof z=3.06 m)
        _box("PnCabLow", -1.32, 1.32, -4.95, -2.65, 1.06, 2.02, "Paint_Olive", 0.04),
        _box("PnCabTop", -1.28, 1.28, -4.88, -2.68, 1.98, 3.06, "Paint_Olive", 0.04),
        _box("PnBumper", -1.38, 1.38, -5.06, -4.88, 0.72, 1.10, "Steel_Dark", 0.02),
        _box("PnGrille", -0.84, 0.84, -4.98, -4.90, 1.24, 1.88, "Steel_Dark", 0.015),
        _box("PnWinL", -1.12, -0.06, -4.91, -4.84, 2.14, 2.80, "Window"),
        _box("PnWinR", 0.06, 1.12, -4.91, -4.84, 2.14, 2.80, "Window"),
        _box("PnSideWinL", -1.31, -1.26, -4.55, -3.55, 2.16, 2.78, "Window"),
        _box("PnSideWinR", 1.26, 1.31, -4.55, -3.55, 2.16, 2.78, "Window"),
        _box("PnHeadL", -1.18, -0.94, -5.04, -4.94, 0.86, 1.02, "Lamp"),
        _box("PnHeadR", 0.94, 1.18, -5.04, -4.94, 0.86, 1.02, "Lamp"),
        # Mid-chassis KN-06 fire-control & hydraulic power shelter (y=-2.45..+0.95)
        _box("PnShelter", -1.32, 1.32, -2.45, 0.95, 1.46, 2.88, "Paint_Drab", 0.035),
        _box("PnShLouverL", -1.36, -1.30, -2.10, 0.45, 1.82, 2.58, "Steel_Dark"),
        _box("PnShLouverR", 1.30, 1.36, -2.10, 0.45, 1.82, 2.58, "Steel_Dark"),
        # Roof datalink dome & whip comms mast on electronics shelter
        _cyl("PnDome", (0.0, -0.85, 2.88), (0.0, -0.85, 3.24), 0.42, 0.36, 14, "Radar"),
        _cyl("PnMast", (-0.95, -1.95, 2.88), (-0.95, -1.95, 4.15), 0.04, 0.03, 8, "Steel_Dark"),
        # 4 deployed outrigger beams & hydraulic leveling pads (W=3.48 m deployed)
        _box("PnOutF", -1.74, 1.74, -0.85, -0.40, 1.06, 1.32, "Steel_Dark", 0.02),
        _box("PnOutR", -1.74, 1.74, 4.15, 4.65, 1.06, 1.32, "Steel_Dark", 0.02),
        # Rear steel flame deflector skirt under the vertical launch canisters
        _box("PnBlastPlate", -1.30, 1.30, 4.55, 5.10, 0.52, 1.24, "Steel_Dark", 0.02),
    ]
    parts.extend(_add_stabilizer_jacks("PnJackF", [-1.56, 1.56], -0.62, 1.20))
    parts.extend(_add_stabilizer_jacks("PnJackR", [-1.56, 1.56], 4.40, 1.20))
    for i, ay in enumerate(axle_ys):
        parts.append(_cyl(f"PnAxle{i}", (-1.12, ay, 0.62), (1.12, ay, 0.62), 0.12, 0.12, 10, "Steel_Dark"))
    hull = join_objects(parts, "Hull")
    fix_outward_normals(hull, weld_dist=0.0004)

    # Rear erector base & hydraulic lift truss (`Turret`) at y=+3.55, z=1.46
    ty, tz = 3.55, 1.46
    tur_parts = [
        _box("PnErectBase", -1.24, 1.24, ty - 1.10, ty + 1.28, tz, tz + 0.34, "Steel_Dark", 0.025),
        # Twin tall rear trunnion pivot towers & hydraulic lift cylinders
        _box("PnPivotL", -1.16, -0.88, ty + 0.45, ty + 1.25, tz + 0.30, tz + 1.38, "Paint_Olive", 0.025),
        _box("PnPivotR", 0.88, 1.16, ty + 0.45, ty + 1.25, tz + 0.30, tz + 1.38, "Paint_Olive", 0.025),
        _cyl("PnLiftRamL", (-0.86, ty - 0.85, tz + 0.34), (-0.86, ty + 0.05, tz + 2.65), 0.11, 0.09, 10, "Gun_Metal"),
        _cyl("PnLiftRamR", (0.86, ty - 0.85, tz + 0.34), (0.86, ty + 0.05, tz + 2.65), 0.11, 0.09, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")
    fix_outward_normals(turret, weld_dist=0.0004)

    # 4 S-300 / Pongae-5 long ribbed cylindrical SAM canisters (`Gun`, 2x2 arched cluster erected to +82 deg!)
    gpiv = Vector((0.0, ty + 0.85, tz + 1.05))
    gun_parts = [
        # Heavy steel erector spine truss behind the 4 canisters
        _box("PnSpineL", -0.88, -0.70, gpiv.y - 5.10, gpiv.y + 0.20, gpiv.z - 0.14, gpiv.z + 0.12, "Steel_Dark", 0.015),
        _box("PnSpineR", 0.70, 0.88, gpiv.y - 5.10, gpiv.y + 0.20, gpiv.z - 0.14, gpiv.z + 0.12, "Steel_Dark", 0.015),
    ]
    can_y0 = gpiv.y - 5.90  # top mouth (becomes +Z when pitched +82 deg!)
    can_y1 = gpiv.y + 0.55  # bottom breech (total canister length = 6.45 m)
    # 4 cylinders arranged in an S-300-like 2x2 arched bank (upper pair slightly closer together)
    can_offsets = [
        (-0.82, gpiv.z + 0.42),
        (0.82, gpiv.z + 0.42),
        (-0.36, gpiv.z + 1.06),
        (0.36, gpiv.z + 1.06),
    ]
    for idx, (cx, czc) in enumerate(can_offsets):
        gun_parts.append(_cyl(f"PnCan{idx}", (cx, can_y0, czc), (cx, can_y1, czc), 0.31, 0.31, 16, "Paint_GreyGreen"))
        # 5 circumferential stiffening ribs per S-300/KN-06 canister
        for frac in (0.10, 0.30, 0.52, 0.74, 0.92):
            ry = can_y0 + (can_y1 - can_y0) * frac
            gun_parts.append(_cyl(f"PnRib{idx}_{frac:.2f}", (cx, ry - 0.08, czc), (cx, ry + 0.08, czc), 0.345, 0.345, 14, "Steel_Dark"))
        # Frangible white/grey top missile cap & dark rear exhaust cap
        gun_parts.append(_cyl(f"PnTopCap{idx}", (cx, can_y0 - 0.14, czc), (cx, can_y0, czc), 0.26, 0.32, 14, "Rocket_White"))
        gun_parts.append(_cyl(f"PnBotCap{idx}", (cx, can_y1, czc), (cx, can_y1 + 0.12, czc), 0.30, 0.28, 12, "Steel_Dark"))
    # Cross-bracing saddles linking all 4 canisters
    for ry in (can_y0 + 1.2, can_y0 + 3.4, can_y1 - 0.9):
        gun_parts.append(_box(f"PnSaddle{ry:.1f}", -1.06, 1.06, ry - 0.10, ry + 0.10, gpiv.z + 0.62, gpiv.z + 0.78, "Steel_Dark", 0.015))

    pitch_deg = 82.0
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=pitch_deg)
    gun = join_objects(gun_parts, "Gun")
    fix_outward_normals(gun, weld_dist=0.0004)

    all_objs = [hull, turret, gun] + wheels
    dx, dy, dz = _recenter_ground(all_objs)
    tpiv = Vector((0.0 + dx, ty + dy, tz + dz))
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, tpiv)
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    rad = math.radians(pitch_deg)
    rel_y, rel_z = -6.06, 0.74
    my = gpiv.y + rel_y * math.cos(rad) - rel_z * math.sin(rad)
    mz = gpiv.z - rel_y * math.sin(rad) + rel_z * math.cos(rad)
    add_empty("Muzzle", (gpiv.x, my, mz), gun)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "6 heavy off-road wheels + original CC0 Blender North Korean Pongae-5 (KN-06) 6x6 cab-over SAM TEL, "
        "electronics shelter, 4 outriggers & 4 near-vertical ribbed S-300-style cylindrical canisters."
    )
    return _export_vehicle("pongae5", "pongae5_turret_hq.glb", "pongae5_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 6. saetbyol9 (North Korea) — Saetbyol-9 MALE UCAV (Reaper-class, 6 pylons, PusherProp)
# Real published dims: Wingspan = 20.0 m, Length = 10.8 m, Height = 2.85 m.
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


def _loft_fuselage(name, stations, segs=16, mat_name="Paint_SlateGrey"):
    bm = bmesh.new()
    rings = []
    for y, rx, rz, zc in stations:
        ring = []
        for i in range(segs):
            ang = 2.0 * math.pi * i / segs
            ring.append(bm.verts.new((math.cos(ang) * rx, y, zc + math.sin(ang) * rz)))
        rings.append(ring)
    for k in range(len(rings) - 1):
        r0, r1 = rings[k], rings[k + 1]
        for i in range(segs):
            j = (i + 1) % segs
            bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    return _new_air_obj(name, bm, mat_name)


def _build_wing_pair(name, root_spec, tip_spec, mat_name):
    parts = []
    pts = [
        (0.00, 0.00), (0.14, +0.46), (0.42, +0.50), (0.76, +0.26),
        (1.00, 0.00), (0.76, -0.18), (0.42, -0.32), (0.14, -0.30),
    ]
    for side in (-1.0, 1.0):
        bm = bmesh.new()
        rings = []
        for x, y_le, y_te, z, th in (root_spec, tip_spec):
            c = y_te - y_le
            rings.append([bm.verts.new((side * x, y_le + c * fc, z + th * fz)) for fc, fz in pts])
        n = len(rings[0])
        r0, r1 = rings[0], rings[1]
        for i in range(n):
            j = (i + 1) % n
            if side > 0:
                bm.faces.new((r0[i], r0[j], r1[j], r1[i]))
            else:
                bm.faces.new((r0[j], r0[i], r1[i], r1[j]))
        bm.faces.new(r0 if side < 0 else list(reversed(r0)))
        bm.faces.new(r1 if side > 0 else list(reversed(r1)))
        parts.append(_new_air_obj(f"{name}_{'R' if side > 0 else 'L'}", bm, mat_name))
    return parts


def _build_fin(name, root_xyz_le, root_chord, root_th, tip_xyz_le, tip_chord, tip_th, mat_name):
    bm = bmesh.new()
    rx, ry, rz = root_xyz_le
    tx, ty, tz = tip_xyz_le
    sv = Vector((tx - rx, 0.0, tz - rz))
    nv = Vector((-sv.z, 0.0, sv.x)).normalized() if sv.length > 1e-4 else Vector((1.0, 0.0, 0.0))
    pts = [(0.00, 0.00), (0.22, +0.48), (0.60, +0.44), (1.00, 0.00), (0.60, -0.44), (0.22, -0.48)]
    r0 = [bm.verts.new((rx + nv.x * root_th * fn, ry + root_chord * fc, rz + nv.z * root_th * fn)) for fc, fn in pts]
    r1 = [bm.verts.new((tx + nv.x * tip_th * fn, ty + tip_chord * fc, tz + nv.z * tip_th * fn)) for fc, fn in pts]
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
        bm, cap_ends=True, cap_tris=False, segments=segs, radius1=r1, radius2=r2,
        depth=max(vec.length, 1e-4), matrix=Matrix.Translation(mid) @ rot,
    )
    return _new_air_obj(name, bm, mat_name)


def _box_air(name, x0, x1, y0, y1, z0, z1, mat_name):
    bm = bmesh.new()
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    bmesh.ops.create_cube(bm, size=1.0, matrix=Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0)))
    return _new_air_obj(name, bm, mat_name)


def build_saetbyol9():
    _reset_scene()
    # Donor: spinning rear Prop from MQ-9 Reaper (Tyler V Howell / TVHowell, CC BY 4.0)
    donors = _import_donor("assets/models/aircraft/mq9_reaper_hq.glb", {"Prop"}, "Reaper")
    prop = donors["Prop"]
    prop.name = "PusherProp"
    # Scale & place PusherProp cleanly at tail hub (0.0, +5.22, 1.02), diameter = 2.15 m
    pb = world_aabb([prop])
    pcx, pcy, pcz = (pb[0] + pb[1]) * 0.5, (pb[2] + pb[3]) * 0.5, (pb[4] + pb[5]) * 0.5
    cur_d = max(pb[1] - pb[0], pb[5] - pb[4], 1e-4)
    sc = 2.15 / cur_d
    for v in prop.data.vertices:
        v.co.x = (v.co.x - pcx) * sc
        v.co.y = (v.co.y - pcy) * sc + 5.22
        v.co.z = (v.co.z - pcz) * sc + 1.02
    prop.data.update()
    assign_air_mat(prop, "Blade")

    # Saetbyol-9 fuselage (L=10.65 m: y=-5.42..+5.20, bulbous stepped SATCOM dome nose, sleek aft boom)
    stations = [
        (-5.42, 0.14, 0.12, 0.72),
        (-5.05, 0.44, 0.36, 0.80),
        (-4.35, 0.62, 0.58, 1.02),
        (-3.10, 0.64, 0.62, 1.08),
        (-1.60, 0.56, 0.50, 1.02),
        (0.20, 0.48, 0.44, 1.00),
        (2.40, 0.38, 0.36, 1.00),
        (4.45, 0.28, 0.28, 1.02),
        (5.15, 0.16, 0.16, 1.02),
    ]
    parts = [
        _loft_fuselage("SbFuselage", stations, segs=18, mat_name="Paint_SlateGrey"),
        # Dorsal turboprop intake scoop behind wing root (distinctive Reaper/Saetbyol-9 cue)
        _box_air("SbIntake", -0.26, 0.26, 1.15, 2.75, 1.32, 1.66, "Paint_DarkGrey"),
        _box_air("SbIntakeMouth", -0.22, 0.22, 1.12, 1.20, 1.36, 1.62, "Dark_Metal"),
        # Ventral EO/IR multi-spectral sensor ball turret under forward nose
        _cyl_air("SbTurretNeck", (0.0, -3.55, 0.48), (0.0, -3.55, 0.24), 0.16, 0.18, 12, "Paint_DarkGrey"),
        _cyl_air("SbTurretLens", (0.0, -3.76, 0.22), (0.0, -3.40, 0.22), 0.18, 0.18, 12, "Glass"),
        # Spinner cone in front of rear PusherProp
        _cyl_air("SbSpinner", (0.0, 5.05, 1.02), (0.0, 5.42, 1.02), 0.18, 0.04, 12, "Paint_DarkGrey"),
    ]
    # High-aspect-ratio 20.0 m tapered straight wings (slight upward dihedral, slightly wider chord than MQ-9)
    parts.extend(
        _build_wing_pair(
            "SbWing",
            root_spec=(0.45, -1.05, 0.45, 0.88, 0.24),
            tip_spec=(10.00, -0.25, 0.42, 1.24, 0.08),
            mat_name="Paint_SlateGrey",
        )
    )
    # Upturned V-tail fins + ventral stabilizer fin (iconic Y-tail Reaper/Saetbyol-9 silhouette!)
    parts.append(_build_fin("SbVTailL", (-0.18, 3.85, 1.12), 1.12, 0.10, (-2.35, 4.78, 2.78), 0.56, 0.055, "Paint_SlateGrey"))
    parts.append(_build_fin("SbVTailR", (0.18, 3.85, 1.12), 1.12, 0.10, (2.35, 4.78, 2.78), 0.56, 0.055, "Paint_SlateGrey"))
    parts.append(_build_fin("SbVentralFin", (0.0, 3.72, 0.88), 1.18, 0.09, (0.0, 4.72, 0.04), 0.62, 0.05, "Paint_DarkGrey"))

    # 6 underwing pylons (3 per wing — Saetbyol-9 signature heavy loadout!) + 6 guided ATGMs
    for side in (-1.0, 1.0):
        for idx, (px, mlen) in enumerate([(1.75, 1.65), (2.95, 1.55), (4.10, 1.40)]):
            x = side * px
            z_wing = 0.88 + (px / 10.0) * 0.36
            parts.append(_box_air(f"SbPylon_{side}_{idx}", x - 0.06, x + 0.06, -0.58, 0.12, z_wing - 0.34, z_wing, "Paint_DarkGrey"))
            mz = z_wing - 0.44
            parts.append(_cyl_air(f"SbMslBody_{side}_{idx}", (x, -0.20 - mlen * 0.5, mz), (x, -0.20 + mlen * 0.5, mz), 0.09, 0.09, 10, "Paint_DarkGrey"))
            parts.append(_cyl_air(f"SbMslNose_{side}_{idx}", (x, -0.20 - mlen * 0.5 - 0.24, mz), (x, -0.20 - mlen * 0.5, mz), 0.02, 0.09, 10, "Paint_Ordnance"))
            parts.append(_cyl_air(f"SbMslBand_{side}_{idx}", (x, -0.20 - mlen * 0.35, mz), (x, -0.20 - mlen * 0.22, mz), 0.095, 0.095, 10, "Band_Yellow"))

    body = join_objects(parts, "Saetbyol9")
    # Add flush upper-wing Team_Stripe tactical bands (dihedral matched at x=4.6..6.8 -> z~1.12)
    body = _add_team_wing_stripes(
        body, y_pos=-0.08, x_inner=4.50, x_outer=6.80, z_top=1.18, thickness=0.028, width_y=0.46
    )
    for o in (body, prop):
        fix_outward_normals(o, weld_dist=0.0003)
        split_sharp_edges(o, 42.0)

    all_objs = [body, prop]
    dx, dy, dz = _recenter_ground(all_objs)
    repivot_object(body, Vector((0.0, 0.0, 0.0)))
    pb2 = world_aabb([prop])
    repivot_object(prop, Vector((0.0, (pb2[2] + pb2[3]) * 0.5, (pb2[4] + pb2[5]) * 0.5)))
    parent_keep_world(prop, body)

    bake_cross_part_color0(all_objs)
    tris_hq = total_tris(all_objs)
    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]

    cr = (
        "Derived from 'MQ-9 Reaper' by Tyler V Howell (TVHowell) "
        "(https://sketchfab.com/3d-models/eff549610fee4f20904f7b388a3a0830, CC BY 4.0) "
        "spinning rear Prop + original CC0 Blender North Korean Saetbyol-9 20 m MALE UCAV airframe, "
        "stepped SATCOM nose, Y-tail & 6 underwing missile pylons."
    )
    hq_path = AIRCRAFT_DIR / "saetbyol9_hq.glb"
    lod1_path = AIRCRAFT_DIR / "saetbyol9_lod1.glb"
    export_scene_glb(hq_path, cr)

    # Target ~43% total LOD1 tris including ~150-tri ShadowProxy
    target_l1 = max(500, int(tris_hq * 0.43) - 140)
    _build_scale_aware_lod1_and_proxy(body, lod1_path, target_l1, cr, textured=False)
    tris_lod1 = total_tris([o for o in bpy.data.objects if o.type == "MESH"])
    pct = 100.0 * tris_lod1 / max(tris_hq, 1)
    print(
        f"OK {'saetbyol9':14s} | HQ={tris_hq:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={tris_lod1:5d} ({pct:4.1f}%, {lod1_path.stat().st_size//1024:4d}KB) "
        f"| size_m={size_gltf}"
    )
    return {
        "role": "saetbyol9",
        "path": "res://assets/models/aircraft/saetbyol9_hq.glb",
        "lod1": "res://assets/models/aircraft/saetbyol9_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": tris_hq,
        "tris_lod1_total": tris_lod1,
        "lod1_pct": round(pct, 1),
    }


# ---------------------------------------------------------------------------
# 7. cayman_scout (Belarus) — Caiman 4x4 Amphibious Armored Recon Vehicle
# Real published dims: L=6.00 m, W=2.82 m, Hull roof H=2.07 m, Total H w/ 12.7 mm NSVT=2.65 m.
# BRDM-2-derived faceted boat-shaped 4x4 hull with big corner wheels, pointed bow & twin waterjets.
# ---------------------------------------------------------------------------
def build_cayman_scout():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    w_tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    if rem is not None:
        bpy.data.objects.remove(rem, do_unlink=True)

    # Wide-stance 4x4 wheels pushed toward corners (wheelbase 3.10 m, diam 1.12 m)
    wheel_specs = [
        ("Wheel_FL", -1.20, -1.62, 0.56, 0.40, 1.12),
        ("Wheel_FR", 1.20, -1.62, 0.56, 0.40, 1.12),
        ("Wheel_RL", -1.20, 1.56, 0.56, 0.40, 1.12),
        ("Wheel_RR", 1.20, 1.56, 0.56, 0.40, 1.12),
    ]
    wheels = _place_wheels_from_template(w_tmpl, wheel_specs, hub_mat="Paint_Forest", max_tris=760)

    db = DetailBuilder()
    # Low-slung faceted Caiman amphibious boat hull (L=6.00 m: y=-3.00..+3.00, W=2.76 m)
    _add_prism_loft(
        db,
        [
            (0.50, [(-0.84, -2.55), (0.84, -2.55), (0.98, -1.35), (0.98, 2.15), (0.82, 2.86), (-0.82, 2.86), (-0.98, 2.15), (-0.98, -1.35)]),
            (1.18, [(-1.02, -3.00), (1.02, -3.00), (1.38, -1.92), (1.38, 2.55), (1.16, 2.98), (-1.16, 2.98), (-1.38, 2.55), (-1.38, -1.92)]),
            (1.56, [(-0.96, -2.62), (0.96, -2.62), (1.32, -1.65), (1.32, 2.48), (1.08, 2.92), (-1.08, 2.92), (-1.32, 2.48), (-1.32, -1.65)]),
            (2.06, [(-0.84, -1.38), (0.84, -1.38), (1.02, -0.65), (1.02, 1.25), (0.92, 2.60), (-0.92, 2.60), (-1.02, 1.25), (-1.02, -0.65)]),
        ],
        mat="Paint_Forest",
        bevel=0.025,
    )
    # Twin steeply sloped Caiman armored front windshield panes (flush)
    _add_flush_quad(
        db,
        (-0.90, -2.55, 1.56),
        (-0.08, -2.55, 1.56),
        (-0.08, -1.45, 2.04),
        (-0.78, -1.45, 2.04),
        inset_u=0.10,
        inset_v=0.16,
        thick=0.04,
        mat="Window",
    )
    _add_flush_quad(
        db,
        (0.08, -2.55, 1.56),
        (0.90, -2.55, 1.56),
        (0.78, -1.45, 2.04),
        (0.08, -1.45, 2.04),
        inset_u=0.10,
        inset_v=0.16,
        thick=0.04,
        mat="Window",
    )
    # Side cabin doors & small armored side vision windows (Caiman replaces BRDM belly wheels with side doors!)
    for sx in (-1.0, 1.0):
        db.add_box((sx * 1.24, -0.02, 1.38), (0.08, 0.92, 0.88), "Paint_Olive")
        db.add_box((sx * 1.18, -0.18, 1.80), (0.06, 0.42, 0.22), "Window", rot=(0.0, sx * math.radians(-26.0), 0.0))
        db.add_box((sx * 1.18, 0.48, 1.80), (0.06, 0.36, 0.22), "Window", rot=(0.0, sx * math.radians(-26.0), 0.0))
        # Twin rear amphibious waterjet shrouds
        db.add_cyl((sx * 0.56, 2.86, 0.96), (sx * 0.56, 3.04, 0.96), 0.20, 0.17, 12, "Steel_Dark")
        db.add_cyl((sx * 0.56, 3.00, 0.96), (sx * 0.56, 3.06, 0.96), 0.14, 0.14, 10, "Bore")
        # Front headlights & wave deflector
        db.add_box((sx * 0.86, -2.90, 1.32), (0.18, 0.12, 0.14), "Lamp")
        db.add_cyl((sx * 0.96, 1.45, 1.98), (sx * 0.96, 2.75, 1.88), 0.065, 0.065, 10, "Steel_Dark")
    db.add_box((0.0, -2.96, 1.18), (1.76, 0.08, 0.36), "Paint_Olive", rot=(math.radians(28.0), 0.0, 0.0))
    # Rear engine deck louvers & spare stowage rack
    for lx in (-0.42, 0.42):
        db.add_box((lx, 1.96, 2.07), (0.66, 0.94, 0.06), "Steel_Dark")
    # Axles
    for ay in (-1.62, 1.56):
        db.add_cyl((-1.12, ay, 0.56), (1.12, ay, 0.56), 0.11, 0.11, 10, "Steel_Dark")
    hull = db.to_object("Hull")
    fix_outward_normals(hull, weld_dist=0.0004)

    # Compact roof armored cupola & open-shield 12.7 mm NSVT mount (`Turret`)
    ty, tz = -0.10, 2.06
    tdb = DetailBuilder()
    tdb.add_cyl((0.0, ty, tz), (0.0, ty, tz + 0.18), 0.58, 0.54, 14, "Paint_Forest")
    tdb.add_box((0.0, ty - 0.38, tz + 0.34), (0.72, 0.08, 0.44), "Paint_Olive")
    for sx in (-1.0, 1.0):
        tdb.add_box((sx * 0.44, ty - 0.16, tz + 0.34), (0.08, 0.48, 0.40), "Paint_Olive", rot=(0.0, 0.0, sx * math.radians(-20.0)))
        for k in range(3):
            tdb.add_cyl(
                (sx * 0.48, ty + 0.12 - k * 0.10, tz + 0.30),
                (sx * 0.58, ty - 0.04 - k * 0.10, tz + 0.42),
                0.036,
                0.036,
                8,
                "Steel_Dark",
            )
    tdb.add_box((0.28, ty + 0.02, tz + 0.32), (0.20, 0.30, 0.20), "Steel_Dark")
    turret = tdb.to_object("Turret")
    fix_outward_normals(turret, weld_dist=0.0004)

    # 12.7 mm NSVT HMG (`Gun`, 1.35 m barrel, stays cleanly inside hull front!)
    gpiv = Vector((0.0, ty - 0.32, tz + 0.46))
    gdb = DetailBuilder()
    gdb.add_box((0.0, gpiv.y + 0.12, gpiv.z), (0.16, 0.52, 0.16), "Steel_Dark")
    gdb.add_cyl((0.0, gpiv.y - 0.12, gpiv.z), (0.0, gpiv.y - 1.18, gpiv.z), 0.032, 0.026, 10, "Gun_Metal")
    gdb.add_cyl((0.0, gpiv.y - 1.16, gpiv.z), (0.0, gpiv.y - 1.32, gpiv.z), 0.038, 0.044, 10, "Steel_Dark")
    gdb.add_cyl((0.0, gpiv.y - 1.31, gpiv.z), (0.0, gpiv.y - 1.35, gpiv.z), 0.020, 0.020, 8, "Bore")
    gun = gdb.to_object("Gun")
    fix_outward_normals(gun, weld_dist=0.0004)

    all_objs = [hull, turret, gun] + wheels
    dx, dy, dz = _recenter_ground(all_objs)
    tpiv = Vector((0.0 + dx, ty + dy, tz + dz))
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, tpiv)
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gpiv.x, gpiv.y - 1.35, gpiv.z), gun)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "4 off-road wheels + original CC0 Blender Belarusian Caiman 4x4 amphibious boat-shaped hull, "
        "side doors, twin rear waterjets & roof 12.7 mm NSVT gun shield turret."
    )
    return _export_vehicle("cayman_scout", "cayman_scout_turret_hq.glb", "cayman_scout_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 8. volat_v2 (Belarus) — MZKT-690003 Volat V2 8x8 IFV (Adunok-BM 30 mm + Konkurs-RB)
# Real published dims: Hull L=8.30 m, Overall L=8.30 m, W=3.15 m, H=3.10 m.
# Sleek modern Patria/Bumerang-like 8x8 chisel-nose IFV with evenly spaced 4 axles.
# ---------------------------------------------------------------------------
def build_volat_v2():
    _reset_scene()
    w_names = {"Wheel_1L", "Wheel_1R", "Wheel_2L", "Wheel_2R", "Wheel_3L", "Wheel_3R", "Wheel_4L", "Wheel_4R"}
    donors = _import_donor("assets/models/vehicles/ifv_8x8_hq.glb", w_names, "Apc8")
    # Evenly spaced 4 axles (modern Patria/Volat V2 layout — distinct from Chonma's 2+2 gap!)
    axle_ys = [-2.55, -0.92, 0.72, 2.35]
    wheels = _place_apc8x8_wheels(
        list(donors.values()), axle_ys=axle_ys, track_x=1.34, wheel_w=0.44, wheel_d=1.18, hub_mat="Paint_Forest", max_tris=620
    )

    db = DetailBuilder()
    # Sleek chisel-beak 8x8 Volat V2 hull (L=8.30 m: y=-4.15..+4.15, W=3.14 m, roof z=2.16 m)
    _add_prism_loft(
        db,
        [
            (0.54, [(-0.92, -3.55), (0.92, -3.55), (1.12, -2.65), (1.12, 3.55), (0.98, 3.82), (-0.98, 3.82), (-1.12, 3.55), (-1.12, -2.65)]),
            (1.30, [(-1.32, -4.15), (1.32, -4.15), (1.56, -3.15), (1.56, 3.92), (1.38, 4.15), (-1.38, 4.15), (-1.56, 3.92), (-1.56, -3.15)]),
            (1.88, [(-1.24, -3.45), (1.24, -3.45), (1.52, -2.60), (1.52, 3.85), (1.30, 4.08), (-1.30, 4.08), (-1.52, 3.85), (-1.52, -2.60)]),
            (2.16, [(-1.08, -2.35), (1.08, -2.35), (1.32, -1.65), (1.32, 3.65), (1.18, 3.96), (-1.18, 3.96), (-1.32, 3.65), (-1.32, -1.65)]),
        ],
        mat="Paint_Forest",
        bevel=0.03,
    )
    # Bolted modular composite side armor plates (Volat V2 hallmark)
    for sx in (-1.0, 1.0):
        for k in range(4):
            db.add_box((sx * 1.56, -2.15 + k * 1.48, 1.62), (0.09, 1.36, 0.56), "Paint_Olive")
        # Front LED headlight clusters & rear waterjet propulsion pods
        db.add_box((sx * 1.16, -4.08, 1.42), (0.26, 0.12, 0.14), "Lamp")
        db.add_cyl((sx * 0.72, 4.02, 1.06), (sx * 0.72, 4.24, 1.06), 0.22, 0.19, 12, "Steel_Dark")
        db.add_cyl((sx * 0.72, 4.20, 1.06), (sx * 0.72, 4.26, 1.06), 0.16, 0.16, 10, "Bore")
    # Front-right flush sloped engine-deck louver grilles & front-left driver hatch/periscopes
    db.add_box((0.56, -2.85, 2.02), (0.94, 1.12, 0.06), "Steel_Dark", rot=(math.radians(15.5), 0.0, 0.0))
    db.add_box((-0.62, -2.55, 2.18), (0.58, 0.46, 0.10), "Paint_Olive")
    for px in (-0.78, -0.62, -0.46):
        db.add_box((px, -2.80, 2.22), (0.11, 0.08, 0.09), "Lens")
    # Rear troop ramp outline & twin rear roof troop hatches
    db.add_box((0.0, 4.10, 1.42), (1.36, 0.08, 1.24), "Steel_Dark")
    for hx in (-0.44, 0.44):
        db.add_box((hx, 2.45, 2.19), (0.64, 0.88, 0.07), "Paint_Olive")
    # Bow amphibious trim vane folded flush
    db.add_box((0.0, -4.08, 1.38), (2.22, 0.08, 0.36), "Paint_Olive", rot=(math.radians(34.0), 0.0, 0.0))
    for ay in axle_ys:
        db.add_cyl((-1.22, ay, 0.59), (1.22, ay, 0.59), 0.11, 0.11, 10, "Steel_Dark")
    hull = db.to_object("Hull")
    fix_outward_normals(hull, weld_dist=0.0004)

    # Angular Belarusian Adunok-BM 30 mm unmanned turret (`Turret`) at y=-0.05, z=2.16
    ty, tz = -0.05, 2.16
    tdb = DetailBuilder()
    tdb.add_cyl((0.0, ty, tz), (0.0, ty, tz + 0.12), 0.94, 0.90, 16, "Steel_Dark")
    _add_prism_loft(
        tdb,
        [
            (tz + 0.08, [(-0.72, ty - 1.08), (0.72, ty - 1.08), (0.98, ty - 0.30), (0.94, ty + 1.02), (0.76, ty + 1.28), (-0.76, ty + 1.28), (-0.94, ty + 1.02), (-0.98, ty - 0.30)]),
            (tz + 0.52, [(-0.62, ty - 0.94), (0.62, ty - 0.94), (0.86, ty - 0.24), (0.84, ty + 0.98), (0.68, ty + 1.20), (-0.68, ty + 1.20), (-0.84, ty + 0.98), (-0.86, ty - 0.24)]),
            (tz + 0.68, [(-0.48, ty - 0.68), (0.48, ty - 0.68), (0.70, ty - 0.15), (0.68, ty + 0.88), (0.56, ty + 1.08), (-0.56, ty + 1.08), (-0.68, ty + 0.88), (-0.70, ty - 0.15)]),
        ],
        mat="Paint_Forest",
        bevel=0.025,
    )
    # Panoramic roof EO sensor mast (signature Adunok-BM feature, brings H to 3.12 m)
    tdb.add_cyl((-0.34, ty - 0.12, tz + 0.68), (-0.34, ty - 0.12, tz + 0.96), 0.15, 0.14, 12, "Paint_Olive")
    tdb.add_box((-0.34, ty - 0.25, tz + 0.86), (0.18, 0.10, 0.16), "Lens")
    # Forward 6-tube smoke dischargers (3 per cheek)
    for sx in (-1.0, 1.0):
        for k in range(3):
            tdb.add_cyl(
                (sx * 0.84, ty - 0.45 + k * 0.14, tz + 0.44),
                (sx * 0.98, ty - 0.64 + k * 0.14, tz + 0.56),
                0.044,
                0.044,
                8,
                "Steel_Dark",
            )
    turret = tdb.to_object("Turret")
    fix_outward_normals(turret, weld_dist=0.0004)

    # Right-side twin Konkurs-RB ATGM pod (`IfvAtgmPod`)
    pdb = DetailBuilder()
    pdb.add_box((0.98, ty + 0.08, tz + 0.46), (0.20, 0.48, 0.26), "Steel_Dark")
    for dz_t in (-0.11, 0.11):
        pdb.add_cyl((1.18, ty - 0.58, tz + 0.52 + dz_t), (1.18, ty + 0.70, tz + 0.40 + dz_t), 0.098, 0.098, 10, "Paint_Olive")
        pdb.add_cyl((1.18, ty - 0.60, tz + 0.52 + dz_t), (1.18, ty - 0.54, tz + 0.52 + dz_t), 0.102, 0.08, 10, "Steel_Dark")
    atgm_pod = pdb.to_object("IfvAtgmPod")
    fix_outward_normals(atgm_pod, weld_dist=0.0004)

    # 30 mm 2A42 autocannon + coax PKT (`Gun`, barrel 2.42 m -> reaches y=-3.42, cleanly behind bow -4.15!)
    gpiv = Vector((0.0, ty - 0.95, tz + 0.36))
    gdb = DetailBuilder()
    gdb.add_box((0.0, gpiv.y + 0.05, gpiv.z), (0.38, 0.32, 0.24), "Steel_Dark")
    gdb.add_cyl((0.0, gpiv.y - 0.08, gpiv.z), (0.0, gpiv.y - 0.95, gpiv.z), 0.068, 0.056, 12, "Paint_Olive")
    gdb.add_cyl((0.0, gpiv.y - 0.92, gpiv.z), (0.0, gpiv.y - 2.26, gpiv.z), 0.044, 0.036, 12, "Gun_Metal")
    gdb.add_box((0.0, gpiv.y - 2.34, gpiv.z), (0.10, 0.20, 0.09), "Steel_Dark")
    gdb.add_cyl((0.0, gpiv.y - 2.42, gpiv.z), (0.0, gpiv.y - 2.46, gpiv.z), 0.025, 0.025, 8, "Bore")
    # Coaxial PKT barrel
    gdb.add_cyl((0.14, gpiv.y - 0.08, gpiv.z), (0.14, gpiv.y - 0.85, gpiv.z), 0.020, 0.018, 8, "Gun_Metal")
    gun = gdb.to_object("Gun")
    fix_outward_normals(gun, weld_dist=0.0004)

    all_objs = [hull, turret, atgm_pod, gun] + wheels
    dx, dy, dz = _recenter_ground(all_objs)
    tpiv = Vector((0.0 + dx, ty + dy, tz + dz))
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, tpiv)
    repivot_object(atgm_pod, tpiv)
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(atgm_pod, turret)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gpiv.x, gpiv.y - 2.46, gpiv.z), gun)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)

    cr = (
        "Derived from '8x8 Armoured Carrier' by vinish.dev "
        "(https://vinish.dev/free-3d-models/military-vehicles, CC BY 4.0) 8x8 wheels + "
        "original CC0 Blender Belarusian MZKT-690003 Volat V2 8x8 chisel-nose IFV hull, "
        "modular side armor, Adunok-BM 30 mm unmanned turret & twin Konkurs-RB ATGM pod."
    )
    return _export_vehicle("volat_v2", "volat_v2_turret_hq.glb", "volat_v2_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 9. polonez_m (Belarus) — Polonez-M 8x8 MZKT-7930 Heavy 301 mm MLRS (two 4-tube pods)
# Real published dims: MZKT-7930 8x8 L=12.60 m, W=3.05 m (3.50 m w/ jacks),
# Two side-by-side 4-tube (2x2) rectangular 301 mm A300 pods (5.20 m x 0.98 m x 0.98 m each)
# elevated +25 deg -> H=5.42 m.
# ---------------------------------------------------------------------------
def build_polonez_m():
    _reset_scene()
    # Donor: exact real-world MZKT-7930 Astrolog 8x8 split cab + frame + 8 wheels from Iskander-M (dofash_76, CC BY 4.0)
    keep = {
        "Hull",
        "Wheel_1L", "Wheel_1R", "Wheel_2L", "Wheel_2R",
        "Wheel_3L", "Wheel_3R", "Wheel_4L", "Wheel_4R",
    }
    donors = _import_donor("assets/models/vehicles/ballistic_launcher_hq.glb", keep, "Mzkt")
    mzkt_hull = donors["Hull"]
    wheels = []
    for k in ("Wheel_1L", "Wheel_1R", "Wheel_2L", "Wheel_2R", "Wheel_3L", "Wheel_3R", "Wheel_4L", "Wheel_4R"):
        w = donors[k]
        w.name = k
        wheels.append(w)

    # Strip Iskander-M missile & clamshell doors behind MZKT-7930 cab (y > -2.85 and z > 1.50)
    _delete_faces(mzkt_hull, lambda c, mn: c.y > -2.85 and c.z > 1.50)
    _remap_mats(mzkt_hull, {"Paint_GreyGreen": "Paint_Forest", "Paint_Green": "Paint_Forest"})

    # Add Polonez-M mid-chassis engine/electronics bay, flatbed deck & 4 deployed stabilizer jacks
    deck_parts = [
        # Heavy steel flatbed rails over rear 3/4 of MZKT-7930 (y=-2.80..+6.15)
        _box("PlDeck", -1.42, 1.42, -2.80, 6.18, 1.32, 1.56, "Steel_Dark", 0.025),
        # Engine/fire-control module directly behind the MZKT twin cab (y=-2.75..-0.45)
        _box("PlEngineBay", -1.36, 1.36, -2.75, -0.45, 1.54, 2.86, "Paint_Forest", 0.04),
        _box("PlEngGrilleL", -1.40, -1.34, -2.40, -0.75, 1.84, 2.58, "Steel_Dark"),
        _box("PlEngGrilleR", 1.34, 1.40, -2.40, -0.75, 1.84, 2.58, "Steel_Dark"),
        _box("PlEngTop", -1.16, 1.16, -2.55, -0.65, 2.84, 2.94, "Steel_Dark"),
        # Rear exhaust stacks behind engine bay
        _cyl("PlExhL", (-1.18, -0.65, 2.84), (-1.18, -0.65, 3.42), 0.09, 0.08, 10, "Steel_Dark"),
        _cyl("PlExhR", (1.18, -0.65, 2.84), (1.18, -0.65, 3.42), 0.09, 0.08, 10, "Steel_Dark"),
        # Outrigger crossbeams & 4 deployed jacks (W=3.50 m)
        _box("PlOut1", -1.75, 1.75, -0.15, 0.35, 1.06, 1.34, "Steel_Dark", 0.02),
        _box("PlOut2", -1.75, 1.75, 5.55, 6.05, 1.06, 1.34, "Steel_Dark", 0.02),
        # Side mudguards over axles 3 & 4
        _box("PlFendL", -1.46, -1.04, 1.45, 5.75, 1.38, 1.48, "Paint_Forest", 0.015),
        _box("PlFendR", 1.04, 1.46, 1.45, 5.75, 1.38, 1.48, "Paint_Forest", 0.015),
    ]
    deck_parts.extend(_add_stabilizer_jacks("PlJackF", [-1.56, 1.56], 0.10, 1.24))
    deck_parts.extend(_add_stabilizer_jacks("PlJackR", [-1.56, 1.56], 5.80, 1.24))
    deck = join_objects(deck_parts, "PlDeckJoined")
    fix_outward_normals(deck, weld_dist=0.0004)
    hull = join_objects([mzkt_hull, deck], "Hull")

    # Rear Polonez-M azimuth turntable & twin elevation forks (`Turret`) at y=+3.20, z=1.56
    ty, tz = 3.20, 1.56
    tur_parts = [
        _cyl("PlTurRing", (0.0, ty, tz), (0.0, ty, tz + 0.26), 1.28, 1.22, 18, "Steel_Dark"),
        _box("PlTurBase", -1.26, 1.26, ty - 1.35, ty + 1.55, tz + 0.22, tz + 0.56, "Paint_Forest", 0.03),
        _box("PlForkL", -1.24, -0.96, ty + 0.72, ty + 1.62, tz + 0.50, tz + 1.42, "Steel_Dark", 0.025),
        _box("PlForkR", 0.96, 1.24, ty + 0.72, ty + 1.62, tz + 0.50, tz + 1.42, "Steel_Dark", 0.025),
        _cyl("PlRamL", (-0.72, ty - 0.78, tz + 0.52), (-0.72, ty - 1.05, tz + 1.78), 0.105, 0.09, 10, "Gun_Metal"),
        _cyl("PlRamR", (0.72, ty - 0.78, tz + 0.52), (0.72, ty - 1.05, tz + 1.78), 0.105, 0.09, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")
    fix_outward_normals(turret, weld_dist=0.0004)

    # Twin side-by-side 4-tube (2x2) 301 mm A300 rectangular missile pods (`Gun`) — iconic Polonez-M silhouette!
    # Each pod = 5.35 m long x 1.04 m wide x 1.02 m tall, separated by a crisp 0.34 m center gap!
    gpiv = Vector((0.0, ty + 1.18, tz + 1.22))
    pod_y0 = gpiv.y - 4.45
    pod_y1 = gpiv.y + 0.90
    gun_parts = [
        _box("PlPodBeam", -1.16, 1.16, pod_y0 + 0.65, pod_y1 - 0.45, gpiv.z - 0.12, gpiv.z + 0.12, "Steel_Dark", 0.02),
    ]
    for side_idx, sx in enumerate((-0.70, 0.70)):
        # Armored rectangular transport-launch pod container
        gun_parts.append(
            _box(f"PlPod_{side_idx}", sx - 0.50, sx + 0.50, pod_y0, pod_y1, gpiv.z + 0.10, gpiv.z + 1.12, "Paint_Olive", 0.035)
        )
        # 3 external steel reinforcement ribs per pod
        for ry in (pod_y0 + 0.45, pod_y0 + 2.55, pod_y1 - 0.55):
            gun_parts.append(
                _box(f"PlRib_{side_idx}_{ry:.1f}", sx - 0.53, sx + 0.53, ry - 0.09, ry + 0.09, gpiv.z + 0.07, gpiv.z + 1.15, "Steel_Dark", 0.015)
            )
        # 4 (2x2) recessed 301 mm launch tube faces on front & rear of each pod
        for ox in (-0.23, 0.23):
            for oz in (0.36, 0.86):
                gun_parts.append(_cyl(f"PlTubeF_{side_idx}_{ox}_{oz}", (sx + ox, pod_y0 - 0.06, gpiv.z + oz), (sx + ox, pod_y0 + 0.06, gpiv.z + oz), 0.175, 0.175, 12, "Paint_Grey"))
                gun_parts.append(_cyl(f"PlBoreR_{side_idx}_{ox}_{oz}", (sx + ox, pod_y1 - 0.04, gpiv.z + oz), (sx + ox, pod_y1 + 0.06, gpiv.z + oz), 0.16, 0.16, 12, "Bore"))

    pitch_deg = 25.0
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=pitch_deg)
    gun = join_objects(gun_parts, "Gun")
    fix_outward_normals(gun, weld_dist=0.0004)

    all_objs = [hull, turret, gun] + wheels
    dx, dy, dz = _recenter_ground(all_objs)
    tpiv = Vector((0.0 + dx, ty + dy, tz + dz))
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, tpiv)
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    rad = math.radians(pitch_deg)
    rel_y, rel_z = -4.52, 0.60
    my = gpiv.y + rel_y * math.cos(rad) - rel_z * math.sin(rad)
    mz = gpiv.z - rel_y * math.sin(rad) + rel_z * math.cos(rad)
    add_empty("Muzzle", (gpiv.x, my, mz), gun)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)

    cr = (
        "Derived from '9P78-1 Iskander-M' by dofash_76 "
        "(https://sketchfab.com/3d-models/e58c5e3a425e43099247fa46cfdc2400, CC BY 4.0) "
        "MZKT-7930 Astrolog 8x8 twin-cab chassis & 8 wheels + original CC0 Blender Belarusian "
        "Polonez-M mid-deck engine module, 4 stabilizer jacks & twin 4-tube 301 mm rocket pods."
    )
    return _export_vehicle("polonez_m", "polonez_m_turret_hq.glb", "polonez_m_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 10. groza_ew (Belarus) — Groza-S / Groza-6 6x6 Counter-Drone EW Truck (masts + dishes)
# Real published dims: MAZ-5316 6x6 truck L=8.25 m, W=2.72 m, roof H=3.26 m,
# rear telescopic directional counter-UAV mast H=5.85 m, rotating `EwDish` array H=5.55 m.
# NOTE: Exports `Hull` + `EwDish` + `Wheel_1L..3R` (NO `Turret` node, matching `krasukha`!).
# ---------------------------------------------------------------------------
def build_groza_ew():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    w_tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    if rem is not None:
        bpy.data.objects.remove(rem, do_unlink=True)

    # 6x6 MAZ-5316 truck wheel layout
    axle_ys = [-2.68, 1.35, 2.78]
    wheel_specs = []
    for idx, ay in enumerate(axle_ys, start=1):
        wheel_specs.append((f"Wheel_{idx}L", -1.14, ay, 0.58, 0.40, 1.16))
        wheel_specs.append((f"Wheel_{idx}R", 1.14, ay, 0.58, 0.40, 1.16))
    wheels = _place_wheels_from_template(w_tmpl, wheel_specs, hub_mat="Paint_Forest", max_tris=720)

    parts = [
        # 6x6 MAZ-5316 chassis rails & deck (L=8.25 m: y=-4.12..+4.13)
        _box("GzFrameL", -0.74, -0.44, -4.08, 4.06, 0.78, 1.18, "Steel_Dark", 0.02),
        _box("GzFrameR", 0.44, 0.74, -4.08, 4.06, 0.78, 1.18, "Steel_Dark", 0.02),
        _box("GzDeck", -1.28, 1.28, -1.68, 4.08, 1.16, 1.36, "Steel_Dark", 0.02),
        # MAZ-5316 cab-over military cab (y=-4.12..-1.92, roof z=2.92 m)
        _box("GzCabLow", -1.26, 1.26, -4.12, -1.92, 1.00, 1.92, "Paint_Forest", 0.04),
        _box("GzCabTop", -1.22, 1.22, -4.06, -1.95, 1.88, 2.92, "Paint_Forest", 0.04),
        _box("GzBumper", -1.32, 1.32, -4.20, -4.04, 0.68, 1.04, "Steel_Dark", 0.02),
        _box("GzGrille", -0.80, 0.80, -4.15, -4.08, 1.16, 1.78, "Steel_Dark", 0.015),
        _box("GzWinL", -1.06, -0.05, -4.09, -4.02, 2.04, 2.68, "Window"),
        _box("GzWinR", 0.05, 1.06, -4.09, -4.02, 2.04, 2.68, "Window"),
        _box("GzSideWinL", -1.25, -1.20, -3.72, -2.75, 2.06, 2.66, "Window"),
        _box("GzSideWinR", 1.20, 1.25, -3.72, -2.75, 2.06, 2.66, "Window"),
        _box("GzHeadL", -1.12, -0.88, -4.18, -4.10, 0.80, 0.96, "Lamp"),
        _box("GzHeadR", 0.88, 1.12, -4.18, -4.10, 0.80, 0.96, "Lamp"),
        # Cab roof DF ring antenna (signature Groza-S direction-finder crown!)
        _cyl("GzCabDfPost", (0.0, -2.95, 2.92), (0.0, -2.95, 3.42), 0.07, 0.06, 10, "Steel_Dark"),
        _cyl("GzCabDfRing", (0.0, -2.95, 3.42), (0.0, -2.95, 3.56), 0.56, 0.56, 16, "Radar"),
        # Chamfered Belarusian KUNG EW equipment shelter (y=-1.65..+3.95, roof z=3.22 m)
        _box("GzShelter", -1.26, 1.26, -1.65, 3.95, 1.36, 3.16, "Paint_Forest", 0.06),
        _box("GzRoofDeck", -1.14, 1.14, -1.52, 3.82, 3.14, 3.24, "Paint_Olive", 0.02),
        # Side cooling grilles, power generator locker & rear access door
        _box("GzHvac", -0.96, 0.96, -1.62, -0.68, 3.22, 3.66, "Paint_Olive", 0.03),
        _box("GzLouverL", -1.30, -1.24, -1.10, 1.20, 1.88, 2.74, "Steel_Dark"),
        _box("GzLouverR", 1.24, 1.30, -1.10, 1.20, 1.88, 2.74, "Steel_Dark"),
        _box("GzDoorR", -0.48, 0.48, 3.92, 4.02, 1.56, 2.92, "Steel_Dark", 0.02),
        # Fixed rear-left tall telescopic counter-drone EW mast (rises to 5.85 m — distinct from Krasukha!)
        _cyl("GzMastBase", (-0.82, 3.35, 3.22), (-0.82, 3.35, 4.45), 0.11, 0.09, 10, "Steel_Dark"),
        _cyl("GzMastTop", (-0.82, 3.35, 4.42), (-0.82, 3.35, 5.78), 0.075, 0.055, 10, "Steel_Dark"),
        # Crossbar & 4 vertical dipole/helical counter-UAV jamming elements atop the tall mast
        _cyl("GzMastBar", (-1.42, 3.35, 5.42), (-0.22, 3.35, 5.42), 0.035, 0.035, 8, "Steel_Dark"),
        _cyl("GzDipole1", (-1.38, 3.35, 5.05), (-1.38, 3.35, 5.82), 0.028, 0.028, 8, "Radar"),
        _cyl("GzDipole2", (-0.26, 3.35, 5.05), (-0.26, 3.35, 5.82), 0.028, 0.028, 8, "Radar"),
        _cyl("GzMastDome", (-0.82, 3.35, 5.65), (-0.82, 3.35, 5.92), 0.18, 0.14, 12, "Radar"),
        # Rear-right secondary UHF/spoofing mast
        _cyl("GzMastR", (0.86, 3.35, 3.22), (0.86, 3.35, 4.88), 0.06, 0.045, 8, "Steel_Dark"),
        _box("GzPanelR", 0.62, 1.10, 3.26, 3.44, 4.42, 4.86, "Radar", 0.02),
        # Mid-roof turntable collar for rotating `EwDish` array at (0.0, 0.85, 3.24)
        _cyl("GzDishCollar", (0.0, 0.85, 3.22), (0.0, 0.85, 3.52), 0.62, 0.54, 16, "Steel_Dark"),
    ]
    parts.extend(_add_stabilizer_jacks("GzJackF", [-1.34, 1.34], -1.25, 1.24))
    parts.extend(_add_stabilizer_jacks("GzJackR", [-1.34, 1.34], 3.75, 1.24))
    for i, ay in enumerate(axle_ys):
        parts.append(_cyl(f"GzAxle{i}", (-1.08, ay, 0.58), (1.08, ay, 0.58), 0.11, 0.11, 10, "Steel_Dark"))
    hull = join_objects(parts, "Hull")
    fix_outward_normals(hull, weld_dist=0.0004)

    # Rotating `EwDish` array at (0.0, 0.85, 3.52):
    # Central directional counter-drone phased-array jammer panel + twin offset parabolic dishes!
    # Apex sits at z = 3.52 + 2.15 = 5.67 m so StrikeModels' EwBeacon (local y=+2.35) crowns it cleanly.
    dy_p, dz_p = 0.85, 3.52
    dish_parts = [
        _cyl("GzRotMast", (0.0, dy_p, dz_p), (0.0, dy_p, dz_p + 1.05), 0.24, 0.20, 14, "Paint_Forest"),
        _box("GzRotYoke", -1.22, 1.22, dy_p - 0.24, dy_p + 0.24, dz_p + 0.86, dz_p + 1.14, "Steel_Dark", 0.025),
        # Central tilted rectangular phased-array counter-UAV jamming panel (distinct Groza-S silhouette!)
        _xform_box(
            "GzMainPanel",
            (1.18, 0.20, 1.10),
            Matrix.Translation((0.0, dy_p - 0.10, dz_p + 1.62)) @ Matrix.Rotation(math.radians(-22.0), 4, "X"),
            "Radar",
            bevel=0.025,
        ),
        _xform_box(
            "GzMainPanelBack",
            (1.06, 0.14, 0.98),
            Matrix.Translation((0.0, dy_p + 0.04, dz_p + 1.56)) @ Matrix.Rotation(math.radians(-22.0), 4, "X"),
            "Paint_Olive",
            bevel=0.02,
        ),
    ]
    # Twin flanking parabolic jamming dishes on the rotating crossbar
    for side in (-1.0, 1.0):
        sc = Vector((side * 1.18, dy_p - 0.04, dz_p + 1.38))
        sdish, saim = _build_parabolic_dish(f"GzDish_{side}", sc, radius=0.58, depth=0.20, tilt_deg=28.0, segs=18, rings=4)
        dish_parts.append(sdish)
        dish_parts.append(_cyl(f"GzDishBack_{side}", sc - saim * 0.22, sc + saim * 0.02, 0.26, 0.30, 12, "Paint_Forest"))
        dish_parts.append(_cyl(f"GzDishFeed_{side}", sc + saim * 0.04, sc + saim * 0.52, 0.055, 0.038, 8, "Steel_Dark"))

    ew_dish = join_objects(dish_parts, "EwDish")
    fix_outward_normals(ew_dish, weld_dist=0.0004)

    all_objs = [hull, ew_dish] + wheels
    dx, dy, dz = _recenter_ground(all_objs)
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(ew_dish, Vector((0.0 + dx, dy_p + dy, dz_p + dz)))
    parent_keep_world(ew_dish, hull)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "6 off-road wheels + original CC0 Blender Belarusian Groza-S 6x6 MAZ cab-over EW truck, "
        "KUNG electronics shelter, roof DF ring, tall telescopic counter-UAV mast & rotating EwDish array."
    )
    return _export_vehicle("groza_ew", "groza_ew_hq.glb", "groza_ew_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 11. strategic_us (USA, unique, 3x3 building) — US Strategic Command (STRATCOM / B-2 Hub)
# Original CC0 Blender 5.3 via building_lib.py (building_pbr=true, forward=-z, footprint 3x3)
# ---------------------------------------------------------------------------
def _measure_building_material_caps(root_obj):
    stats = {"total": 0.0, "yellow": 0.0, "trim": 0.0, "emit": 0.0}
    for o in bl.collect_hierarchy(root_obj):
        if o.type != "MESH":
            continue
        for p in o.data.polygons:
            a = p.area
            stats["total"] += a
            mat = o.material_slots[p.material_index].material if p.material_index < len(o.material_slots) else None
            mn = mat.name.split(".")[0].lower() if mat else ""
            if "yellow" in mn or "hazard" in mn:
                stats["yellow"] += a
            if "team_trim" in mn or "trim" in mn:
                stats["trim"] += a
            if "light_" in mn or "beacon" in mn or "flare" in mn:
                stats["emit"] += a
    tot = max(stats["total"], 1e-4)
    return {
        "yellow_pct": round(100.0 * stats["yellow"] / tot, 2),
        "trim_pct": round(100.0 * stats["trim"] / tot, 2),
        "emit_pct": round(100.0 * stats["emit"] / tot, 2),
    }


def build_strategic_us_mesh(mats, root):
    """3x3 US Strategic Command (STRATCOM): hardened bunker, stealth canopy, twin radomes, comms tower."""
    b = bl.MeshBuilder("MainBody", mats)

    # Reinforced concrete security compound pad + front paved access plaza (14.2 x 14.0 m)
    b.add_box((0.0, 0.0, 0.16), (14.2, 14.0, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((0.0, -5.20, 0.34), (9.8, 2.8, 0.06), "Asphalt_Pad", bevel=0.02)
    # Compact security bollards (kept minimal to stay well below 4.5% yellow cap)
    for bx in (-4.4, -2.2, 2.2, 4.4):
        b.add_cylinder((bx, -6.35, 0.64), 0.13, 0.13, 0.66, "Steel_Dark", segments=10)

    # 1. Lower Octagonal/Crossed Hardened Underground Command Bunker (12.4 x 10.2 x 3.2 m)
    b.add_box((0.0, 0.40, 1.88), (12.4, 9.2, 3.16), "Concrete_Blast", bevel=0.14)
    b.add_box((0.0, 0.40, 1.88), (9.8, 10.6, 3.16), "Concrete_Blast", bevel=0.14)
    # Heavy perimeter structural blast buttresses
    for rx in (-4.6, -2.3, 2.3, 4.6):
        b.add_box((rx, -4.55, 1.72), (0.62, 0.64, 2.88), "Concrete_Base", bevel=0.05)
        b.add_box((rx, 5.45, 1.72), (0.62, 0.64, 2.88), "Concrete_Base", bevel=0.05)
    for ry in (-2.2, 0.40, 3.0):
        b.add_box((-6.25, ry, 1.72), (0.60, 0.62, 2.88), "Concrete_Base", bevel=0.05)
        b.add_box((6.25, ry, 1.72), (0.60, 0.62, 2.88), "Concrete_Base", bevel=0.05)
    # Massive fortified front NORAD-style blast entrance & overhanging security canopy
    b.add_blast_door((0.0, -4.92, 1.54), 2.80, 2.38, (0.0, -1.0, 0.0), "Steel_Dark")
    b.add_box((0.0, -5.25, 3.02), (4.20, 0.96, 0.28), "Concrete_Dark", bevel=0.04)
    b.add_box((-2.85, -4.88, 3.06), (0.52, 0.18, 0.16), "Light_Work")
    b.add_box((2.85, -4.88, 3.06), (0.52, 0.18, 0.16), "Light_Work")
    b.add_signboard((-3.65, -4.65, 1.82), 1.15, 0.56, (0.0, -1.0, 0.0), "Sign_White", "Sign_Red")
    b.add_signboard((3.65, -4.65, 1.82), 1.15, 0.56, (0.0, -1.0, 0.0), "Sign_White", "Sign_Hazard")

    # 2. Dark Stealth-Faceted Strategic Ops Command Deck (`CommandDeck`, iconic 40 m silhouette!)
    deck_b = bl.MeshBuilder("CommandDeck", mats, origin=(0.0, -0.35, 3.48))
    deck_b.add_box((0.0, -0.35, 4.46), (8.8, 6.4, 1.98), "Corrugated_Dark", bevel=0.10)
    # Angular B-2 flying-wing stealth chevron roof canopy over the strategic command bridge!
    deck_b.add_box((0.0, -1.35, 5.62), (9.6, 3.2, 0.34), "Steel_Dark", bevel=0.08)
    deck_b.add_box((-2.85, 0.55, 5.62), (4.6, 3.4, 0.34), "Steel_Dark", rot_euler=(0.0, 0.0, math.radians(24.0)), bevel=0.08)
    deck_b.add_box((2.85, 0.55, 5.62), (4.6, 3.4, 0.34), "Steel_Dark", rot_euler=(0.0, 0.0, math.radians(-24.0)), bevel=0.08)
    # Thin hollow team-colored parapet fascia around upper command deck (strictly <= 3% total area)
    deck_b.add_trim_perimeter(0.0, -0.35, 5.44, 8.95, 6.55, thick=0.14, height=0.14, mat_name="Team_Trim")
    # Recessed lit Strategic Command War-Room observation windows across front & sides
    for wx in (-2.4, 0.0, 2.4):
        deck_b.add_recessed_window((wx, -3.56, 4.54), 1.85, 0.62, (0.0, -1.0, 0.0), lit=True)
    for sx in (-4.42, 4.42):
        deck_b.add_recessed_window((sx, -0.35, 4.54), 2.40, 0.62, (-1.0 if sx < 0 else 1.0, 0.0, 0.0), lit=True)
    deck_b.add_cylinder((0.0, -3.45, 5.90), 0.16, 0.16, 0.22, "Light_Active", segments=12)
    deck_b.finalize(root)

    # 3. Twin White Geodesic Strategic SATCOM Radomes (`SatcomArray` — primary + secondary NORAD/STRATCOM pair!)
    rad_b = bl.MeshBuilder("SatcomArray", mats, origin=(-2.85, 2.05, 5.60))
    # building_lib.add_sphere halves segments/rings in LOD_MODE; passing 2x in LOD_MODE keeps identical
    # radome surface curvature so the 29-33 m LOD0/LOD1 overlap never chord-sags into LOD0's shadow.
    r_segs1, r_rings1, r_rad1 = (28, 16, 2.06) if bl.LOD_MODE else (14, 8, 2.06)
    r_segs2, r_rings2, r_rad2 = (24, 14, 1.32) if bl.LOD_MODE else (12, 7, 1.32)
    # Large primary strategic SATCOM radome (west-rear)
    rad_b.add_cylinder((-2.85, 2.05, 6.08), 2.15, 2.02, 1.02, "Concrete_Base", segments=12 if bl.LOD_MODE else 16)
    rad_b.add_sphere((-2.85, 2.05, 7.68), r_rad1, "Metal_White", segments=r_segs1, rings=r_rings1)
    rad_b.add_cylinder((-2.85, 2.05, 6.66), 2.12, 2.12, 0.18, "Steel_Dark", segments=12 if bl.LOD_MODE else 16)
    rad_b.add_rod((-2.85, 2.05, 9.65), (-2.85, 2.05, 10.65), 0.05, "Steel_Galv", segments=6 if bl.LOD_MODE else 8)
    rad_b.add_cylinder((-2.85, 2.05, 10.72), 0.13, 0.11, 0.22, "Light_Beacon", segments=6 if bl.LOD_MODE else 10)
    # Secondary smaller SATCOM radome (east-rear, gives unmistakable twin-dome 40 m silhouette!)
    rad_b.add_cylinder((2.55, 2.45, 5.95), 1.38, 1.30, 0.78, "Concrete_Base", segments=10 if bl.LOD_MODE else 14)
    rad_b.add_sphere((2.55, 2.45, 7.05), r_rad2, "Metal_White", segments=r_segs2, rings=r_rings2)
    rad_b.add_cylinder((2.55, 2.45, 6.38), 1.36, 1.36, 0.14, "Steel_Dark", segments=10 if bl.LOD_MODE else 14)
    rad_b.finalize(root)

    # 4. Tall Strategic VLF/HF Lattice Comms Tower (`CommsTower`, northeast corner, rises to 10.6 m)
    tow_b = bl.MeshBuilder("CommsTower", mats, origin=(4.65, 3.15, 3.46))
    tow_b.add_box((4.65, 3.15, 3.68), (2.15, 2.15, 0.44), "Concrete_Dark", bevel=0.04)
    tow_b.add_lattice_tower((4.65, 3.15, 3.90), 1.72, 0.78, 5.45, levels=4, mat_name="Steel_Galv")
    tow_b.add_rod((4.65, 3.15, 9.35), (4.65, 3.15, 10.65), 0.06, "Steel_Galv", segments=8)
    tow_b.add_rod((3.65, 3.15, 9.85), (5.65, 3.15, 9.85), 0.04, "Steel_Galv", segments=6)
    tow_b.add_rod((4.65, 2.15, 9.85), (4.65, 4.15, 9.85), 0.04, "Steel_Galv", segments=6)
    tow_b.add_cylinder((4.65, 3.15, 10.74), 0.13, 0.11, 0.22, "Light_Beacon", segments=10)
    tow_b.finalize(root)

    # 5. Spinning Strategic Early-Warning / Bomber Uplink Dish (`RadarDish`, center-front roof)
    r_origin = (0.0, -1.65, 5.82)
    b.add_cylinder((0.0, -1.65, 5.82), 0.66, 0.56, 0.46, "Steel_Dark", segments=14)
    rb = bl.MeshBuilder("RadarDish", mats, origin=r_origin)
    rb.add_cylinder((0.0, -1.65, 6.32), 0.28, 0.24, 0.58, "Metal_Grey", segments=12)
    rb.add_parabolic_dish((0.0, -1.65, 7.12), 1.48, 0.52, rot_euler=(-0.50, 0.0, 0.0), dish_mat="Metal_White")
    rb.finalize(root)

    # 6. Hardened Backup Power & Cooling Plant (west lower deck) with 2 spinning Fans + Exhaust Stack
    b.add_box((-5.25, -0.45, 3.74), (1.72, 5.6, 0.76), "Metal_Grey", bevel=0.04)
    for idx, fy in enumerate((-1.75, 0.85)):
        b.add_cylinder((-5.25, fy, 4.20), 0.56, 0.54, 0.20, "Steel_Dark", segments=14)
        b.add_cylinder((-5.25, fy, 4.16), 0.46, 0.46, 0.06, "Bore_Dark", segments=14)
        fan_b = bl.MeshBuilder(f"Fan_{idx}", mats, origin=(-5.25, fy, 4.24))
        fan_b.add_fan_rotor(0.44, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
        fan_b.finalize(root)
    b.add_cylinder((5.25, -1.85, 4.55), 0.26, 0.22, 2.25, "Rust_Stack", segments=12)
    bl.make_empty("StackEmit_0", (5.25, -1.85, 5.75), root)
    b.add_ladder((0.0, 5.52, 0.35), (0.0, 5.52, 3.60), (0.0, 1.0, 0.0), cage=True)

    b.finalize(root)


# ---------------------------------------------------------------------------
# 12. strategic_ir (Iran, unique, 3x3 building) — Missile City Silo (Shahab-3 Superweapon)
# Original CC0 Blender 5.3 via building_lib.py (building_pbr=true, forward=-z, footprint 3x3)
# ---------------------------------------------------------------------------
def build_strategic_ir_mesh(mats, root):
    """3x3 Iranian Missile City Silo: concrete tunnel bunker, open blast silo, upright Shahab-3 & gantry."""
    b = bl.MeshBuilder("MainBody", mats)

    # Heavy desert-concrete bunker foundation pad (14.2 x 14.0 m)
    b.add_box((0.0, 0.0, 0.16), (14.2, 14.0, 0.32), "Concrete_Slab", bevel=0.06)
    b.add_box((0.0, -5.35, 0.34), (9.4, 2.4, 0.06), "Asphalt_Pad", bevel=0.02)

    # 1. Massive Reinforced-Concrete "Missile City" Earth-Mounded Bunker Deck (12.8 x 11.4 x 3.0 m)
    # Recessed central/west silo bay framed by thick sloped desert-concrete blast walls!
    b.add_box((0.0, 0.55, 1.56), (12.8, 10.6, 2.52), "Concrete_Blast", bevel=0.16)
    # Thick sloped concrete blast revetment berms flanking west, rear, and east
    b.add_box((-5.45, 0.55, 2.25), (1.95, 10.4, 3.45), "Concrete_Base", bevel=0.14)
    b.add_box((0.0, 4.95, 2.35), (12.6, 1.90, 3.65), "Concrete_Base", bevel=0.14)
    # Protective HESCO/sandbag revetment blocks along front-west flank
    for sy in (-3.65, -2.35):
        b.add_hesco((-5.65, sy, 0.94), (1.15, 1.15, 1.24))

    # 2. Hardened Circular Missile Silo Shaft & Twin Slid-Open Armored Blast Doors (`SiloShaft`)
    sx_c, sy_c = -1.55, 0.35
    silo_b = bl.MeshBuilder("SiloShaft", mats, origin=(sx_c, sy_c, 2.82))
    # Raised reinforced concrete circular blast collar + dark recessed launch pit
    silo_b.add_cylinder((sx_c, sy_c, 3.12), 2.75, 2.58, 0.72, "Concrete_Dark", segments=20)
    silo_b.add_cylinder((sx_c, sy_c, 3.38), 2.02, 2.02, 0.28, "Bore_Dark", segments=20)
    # Heavy steel flame-trench exhaust vents flanking the silo collar
    for vy in (sy_c - 2.68, sy_c + 2.68):
        silo_b.add_box((sx_c, vy, 3.02), (2.45, 0.64, 0.42), "Steel_Dark", bevel=0.03)
        silo_b.add_box((sx_c, vy, 3.24), (2.15, 0.44, 0.08), "Grate_Dark")
    # Twin thick armored concrete-and-steel silo blast doors slid open to left & right!
    silo_b.add_box((sx_c - 2.65, sy_c, 3.22), (1.65, 3.45, 0.44), "Metal_Drab", bevel=0.05)
    silo_b.add_box((sx_c + 2.65, sy_c, 3.22), (1.65, 3.45, 0.44), "Metal_Drab", bevel=0.05)
    # Subtle steel guide rails under the slid-open silo doors
    for ry in (sy_c - 1.35, sy_c + 1.35):
        silo_b.add_box((sx_c, ry, 2.94), (6.95, 0.16, 0.12), "Steel_Dark")
    # Compact hazard warning markers at silo collar corners (strictly <= 3% yellow)
    for hx in (sx_c - 1.95, sx_c + 1.95):
        for hy in (sy_c - 1.95, sy_c + 1.95):
            silo_b.add_box((hx, hy, 3.48), (0.36, 0.36, 0.06), "Sign_Hazard")
    silo_b.finalize(root)

    # 3. Towering Upright Shahab-3 Ballistic Missile (`ShahabMissile`, rises to 11.4 m!)
    # Instant 40 m read as an Iranian ballistic missile silo!
    m_b = bl.MeshBuilder("ShahabMissile", mats, origin=(sx_c, sy_c, 3.35))
    # Main liquid-fueled booster cylinder (white/olive-grey Iranian tactical finish)
    m_b.add_cylinder((sx_c, sy_c, 6.25), 0.68, 0.68, 5.80, "Metal_White", segments=18)
    # Olive military accent band + lower nozzle shroud
    m_b.add_cylinder((sx_c, sy_c, 4.25), 0.70, 0.70, 0.85, "Metal_Olive", segments=18)
    m_b.add_cylinder((sx_c, sy_c, 3.48), 0.74, 0.68, 0.42, "Steel_Dark", segments=16)
    # Iconic Shahab-3 "baby-bottle" triconic tapered reentry warhead nosecone (z=9.15..11.45 m!)
    m_b.add_cylinder((sx_c, sy_c, 9.60), 0.68, 0.44, 0.90, "Metal_Grey", segments=18)
    m_b.add_cylinder((sx_c, sy_c, 10.45), 0.44, 0.24, 0.85, "Metal_White", segments=18)
    m_b.add_cylinder((sx_c, sy_c, 11.15), 0.24, 0.04, 0.58, "Metal_Red", segments=16)
    # 4 bold cruciform delta tail stabilizer fins at the base of the missile
    for ang_deg in (0, 90, 180, 270):
        a = math.radians(ang_deg)
        fx = sx_c + math.cos(a) * 0.96
        fy = sy_c + math.sin(a) * 0.96
        m_b.add_box((fx, fy, 4.05), (0.68, 0.10, 1.32), "Steel_Dark", rot_euler=(0.0, 0.0, a), bevel=0.015)
    m_b.finalize(root)

    # 4. Steel Umbilical Launch Gantry Tower (`GantryTower`) directly behind silo shaft
    gx, gy = sx_c, sy_c + 3.45
    g_b = bl.MeshBuilder("GantryTower", mats, origin=(gx, gy, 2.82))
    g_b.add_lattice_tower((gx, gy, 3.25), 1.65, 1.05, 6.85, levels=5, mat_name="Steel_Galv")
    # Twin umbilical service arms reaching forward toward the Shahab-3 missile
    for az in (5.95, 8.35):
        g_b.add_box((gx, gy - 1.35, az), (0.36, 2.15, 0.26), "Steel_Dark", bevel=0.02)
    g_b.add_cylinder((gx, gy, 10.22), 0.14, 0.12, 0.24, "Light_Beacon", segments=10)
    g_b.finalize(root)

    # 5. Arched Underground "Missile City" Tunnel Bunker Portal (`TunnelPortal`, front-east face!)
    tun_b = bl.MeshBuilder("TunnelPortal", mats, origin=(3.65, -4.55, 1.65))
    tun_b.add_box((3.65, -4.45, 1.82), (4.65, 1.45, 3.05), "Concrete_Blast", bevel=0.12)
    # Ribbed concrete tunnel arch hood & recessed heavy twin steel blast doors
    tun_b.add_box((3.65, -5.28, 3.12), (4.95, 0.85, 0.42), "Concrete_Dark", bevel=0.06)
    tun_b.add_blast_door((3.65, -5.18, 1.48), 3.15, 2.42, (0.0, -1.0, 0.0), "Metal_Drab")
    tun_b.add_box((3.65, -5.56, 3.04), (0.72, 0.18, 0.18), "Light_Work")
    tun_b.add_signboard((1.65, -5.18, 2.15), 0.92, 0.48, (0.0, -1.0, 0.0), "Sign_Red", "Sign_White")
    tun_b.finalize(root)

    # 6. East Launch-Control Blockhouse, Spinning Telemetry `RadarDish`, Cooling `Fan_0` & Thin `Team_Trim`
    b.add_box((3.95, 0.95, 3.82), (4.35, 6.25, 2.02), "Corrugated_Tan", bevel=0.08)
    b.add_box((3.95, 0.95, 4.92), (4.55, 6.45, 0.24), "Concrete_Dark", bevel=0.05)
    b.add_trim_perimeter(3.95, 0.95, 5.02, 4.62, 6.52, thick=0.15, height=0.14, mat_name="Team_Trim")
    b.add_recessed_window((3.95, -2.18, 4.02), 2.25, 0.64, (0.0, -1.0, 0.0), lit=True)
    b.add_cylinder((5.95, -1.95, 5.26), 0.16, 0.16, 0.24, "Light_Active", segments=12)

    # Spinning Telemetry Tracking Dish (`RadarDish`) atop control blockhouse
    r_origin = (3.95, 2.15, 5.15)
    b.add_cylinder((3.95, 2.15, 5.15), 0.56, 0.48, 0.42, "Steel_Dark", segments=14)
    rb = bl.MeshBuilder("RadarDish", mats, origin=r_origin)
    rb.add_cylinder((3.95, 2.15, 5.65), 0.24, 0.20, 0.54, "Metal_Grey", segments=12)
    rb.add_parabolic_dish((3.95, 2.15, 6.38), 1.24, 0.44, rot_euler=(-0.55, 0.0, 0.0), dish_mat="Metal_Tan")
    rb.finalize(root)

    # Rooftop ventilation chiller (`Fan_0`) + backup diesel exhaust (`StackEmit_0`)
    b.add_box((3.95, -0.55, 5.38), (1.45, 1.45, 0.64), "Metal_Grey", bevel=0.04)
    b.add_cylinder((3.95, -0.55, 5.74), 0.48, 0.46, 0.14, "Steel_Dark", segments=12)
    fan_b = bl.MeshBuilder("Fan_0", mats, origin=(3.95, -0.55, 5.82))
    fan_b.add_fan_rotor(0.40, blades=6, hub_mat="Steel_Dark", blade_mat="Steel_Galv")
    fan_b.finalize(root)
    b.add_cylinder((5.55, 3.65, 4.65), 0.24, 0.20, 2.15, "Rust_Stack", segments=12)
    bl.make_empty("StackEmit_0", (5.55, 3.65, 5.80), root)

    b.finalize(root)


def _export_building(role, builder_fn, lod1_target_ratio=0.45):
    bl.LOD_MODE = False
    bl.clear_scene()
    mats = bl.make_materials()
    root_obj = bl.make_empty(f"{role}_root")
    builder_fn(mats, root_obj)
    all_objs = bl.collect_hierarchy(root_obj)
    mesh_objs = [o for o in all_objs if o.type == "MESH"]
    bl.bake_ao_wear_height(mesh_objs)
    hq_tris = bl.count_tris(mesh_objs)
    size_m = bl.measure_gltf_size(mesh_objs)
    caps = _measure_building_material_caps(root_obj)

    hq_path = bl.STRUCT_DIR / f"{role}_hq.glb"
    lod1_path = bl.STRUCT_DIR / f"{role}_lod1.glb"
    copy_str = f"Original CC0 {role} military strategic structure built in Blender 5.3 for Aegis Protocol."
    bl.export_glb(root_obj, hq_path, copy_str)

    # First try parametric LOD_MODE; if ratio falls outside [0.38, 0.52], fall back to clean hierarchy decimation
    bl.LOD_MODE = True
    bl.clear_scene()
    mats_lod = bl.make_materials()
    lod_root = bl.make_empty(f"{role}_root")
    builder_fn(mats_lod, lod_root)
    bl.LOD_MODE = False
    lod_meshes = [o for o in bl.collect_hierarchy(lod_root) if o.type == "MESH"]
    lod_tris = bl.count_tris(lod_meshes)
    ratio = lod_tris / max(hq_tris, 1)

    if ratio < 0.37 or ratio > 0.53:
        bl.clear_scene()
        mats2 = bl.make_materials()
        src_root = bl.make_empty(f"{role}_root")
        bl.LOD_MODE = False
        builder_fn(mats2, src_root)
        # Decimate non-radome meshes to lod1_target_ratio while keeping SatcomArray surface exact
        lod_root = bl.clone_hierarchy_decimated(src_root, lod1_target_ratio)
        src_by_name = {o.name: o for o in bl.collect_hierarchy(src_root) if o.type == "MESH"}
        for lo in bl.collect_hierarchy(lod_root):
            if lo.type == "MESH" and lo.name.startswith("SatcomArray") and "SatcomArray" in src_by_name:
                src_m = src_by_name["SatcomArray"]
                lo.data = src_m.data.copy()
        for o in bl.collect_hierarchy(src_root):
            bpy.data.objects.remove(o, do_unlink=True)
        lod_meshes = [o for o in bl.collect_hierarchy(lod_root) if o.type == "MESH"]
        lod_tris = bl.count_tris(lod_meshes)
        ratio = lod_tris / max(hq_tris, 1)

    bl.bake_ao_wear_height(lod_meshes)
    bl.export_glb(lod_root, lod1_path, copy_str)
    print(
        f"OK {role:14s} | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:3d}KB) "
        f"| LOD1={lod_tris:5d} ({ratio*100:4.1f}%, {lod1_path.stat().st_size//1024:3d}KB) "
        f"| size_m={size_m} | caps={caps}"
    )
    return {
        "role": role,
        "path": f"res://assets/models/structures/{role}_hq.glb",
        "lod1": f"res://assets/models/structures/{role}_lod1.glb",
        "building_pbr": True,
        "size_m": size_m,
        "forward": "-z",
        "tris_hq": hq_tris,
        "tris_lod1_total": lod_tris,
        "lod1_pct": round(ratio * 100.0, 1),
        "caps": caps,
    }


BUILDERS = {
    "chonma_ifv": build_chonma_ifv,
    "m2020_mbt": build_m2020_mbt,
    "koksan": build_koksan,
    "kn25_mlrs": build_kn25_mlrs,
    "pongae5": build_pongae5,
    "saetbyol9": build_saetbyol9,
    "cayman_scout": build_cayman_scout,
    "volat_v2": build_volat_v2,
    "polonez_m": build_polonez_m,
    "groza_ew": build_groza_ew,
    "strategic_us": lambda: _export_building("strategic_us", build_strategic_us_mesh, 0.45),
    "strategic_ir": lambda: _export_building("strategic_ir", build_strategic_ir_mesh, 0.45),
}


def main():
    only = None
    if "--" in sys.argv:
        args = sys.argv[sys.argv.index("--") + 1 :]
        for i, a in enumerate(args):
            if a == "--only" and i + 1 < len(args):
                only = [s.strip() for s in args[i + 1].split(",") if s.strip()]

    meta = {}
    if META_OUT.exists():
        try:
            meta = json.loads(META_OUT.read_text())
        except Exception:
            meta = {}

    targets = only if only else list(BUILDERS.keys())
    for role in targets:
        if role not in BUILDERS:
            raise SystemExit(f"Unknown role: {role}")
        meta[role] = BUILDERS[role]()

    META_OUT.parent.mkdir(parents=True, exist_ok=True)
    META_OUT.write_text(json.dumps(meta, indent=2) + "\n")
    print(f"Wrote metadata -> {META_OUT} ({len(meta)} roles)")


if __name__ == "__main__":
    main()
