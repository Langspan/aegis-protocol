#!/usr/bin/env python3
"""Headless Blender pipeline to convert vetted CC-BY 4.0 Sketchfab vehicle GLBs
into Aegis Protocol game-ready LOD0, LOD1 (1-surface palette-atlas + shadow proxy),
and Godot prefabs.

Processed roles:
  - ifv_ru            <- bmp3b    (Russian BMP-3 tracked IFV, hero 2K PBR)
  - ifv               <- bradley  (US M2/M3 Bradley tracked IFV, hero 2K PBR)
  - tos1a             <- tos1ab   (Russian TOS-1A tracked thermobaric launcher)
  - rocket_artillery  <- himars   (US M142 HIMARS 6x6 rocket artillery)
  - ballistic_launcher<- iskander (Russian 9P78-1 Iskander-M 8x8 TEL)
  - sam_launcher      <- patriot  (US Patriot MAN 8x8 PAC-2 launcher)
  - aa_vehicle        <- pantsir  (Russian Pantsir-S1 KamAZ 8x8 AA vehicle)
  - recon_ru          <- tigr     (Russian GAZ-2975 Tigr-M 4x4 scout car)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/process_sketchfab_vehicles.py -- [--only role1,role2]
"""

import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
VEHICLES_DIR = ROOT / "assets" / "models" / "vehicles"
PREFABS_DIR = VEHICLES_DIR / "prefabs"
SKETCHFAB_DIR = Path(
    os.environ.get(
        "SKETCHFAB_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sketchfab",
    )
)

# Must match VehicleLod1Materials.LOD1_PALETTE_ORDER in scripts/gameplay/vehicle_lod1_materials.gd!
PALETTE_ORDER = [
    "Paint_Tan",
    "Paint_Sand",
    "Paint_Olive",
    "Paint_Green",
    "Paint_Forest",
    "Paint_GreyGreen",
    "Paint_Drab",
    "Paint_Grey",
    "Paint_Yellow",
    "Paint_Block",
    "Radar",
    "Jerrycan",
    "Rocket_White",
    "Shell_Olive",
    "Steel_Dark",
    "Gun_Metal",
    "Rocket_Dark",
    "Brass",
    "Copper_Band",
    "Track",
    "Rubber",
    "Canvas",
    "Canvas_Tan",
    "Lens",
    "Window",
    "Lamp",
    "Lamp_Red",
    "Bore",
    "Band_Yellow",
    "Charge_Black",
]
PALETTE_SIZE = 32
PALETTE_INDEX = {name: i for i, name in enumerate(PALETTE_ORDER)}
FALLBACK_IDX = PALETTE_INDEX["Steel_Dark"]

# Fallback linear PBR values for external glTF viewers (Godot overrides via VehicleMaterials).
MAT_PRESETS = {
    "Paint_Tan": ((0.44, 0.37, 0.25), 0.06, 0.78),
    "Paint_Sand": ((0.48, 0.41, 0.29), 0.06, 0.78),
    "Paint_Olive": ((0.19, 0.22, 0.14), 0.06, 0.80),
    "Paint_Green": ((0.16, 0.21, 0.14), 0.06, 0.80),
    "Paint_Forest": ((0.14, 0.19, 0.13), 0.06, 0.80),
    "Paint_GreyGreen": ((0.20, 0.23, 0.19), 0.06, 0.78),
    "Paint_Drab": ((0.24, 0.23, 0.17), 0.06, 0.80),
    "Paint_Grey": ((0.24, 0.25, 0.26), 0.08, 0.76),
    "Steel_Dark": ((0.13, 0.14, 0.15), 0.72, 0.50),
    "Gun_Metal": ((0.16, 0.17, 0.18), 0.84, 0.38),
    "Track": ((0.12, 0.11, 0.10), 0.62, 0.68),
    "Rubber": ((0.06, 0.06, 0.065), 0.00, 0.90),
    "Canvas": ((0.30, 0.27, 0.20), 0.00, 0.92),
    "Canvas_Tan": ((0.36, 0.32, 0.22), 0.00, 0.92),
    "Lens": ((0.05, 0.10, 0.14), 0.15, 0.08),
    "Window": ((0.06, 0.09, 0.11), 0.10, 0.10),
    "Lamp": ((0.85, 0.82, 0.72), 0.10, 0.15),
    "Lamp_Red": ((0.55, 0.04, 0.03), 0.05, 0.20),
    "Radar": ((0.34, 0.35, 0.33), 0.22, 0.58),
    "Rocket_White": ((0.68, 0.68, 0.66), 0.08, 0.52),
    "Rocket_Dark": ((0.15, 0.16, 0.17), 0.45, 0.55),
    "Bore": ((0.02, 0.02, 0.02), 0.10, 0.92),
    "Band_Yellow": ((0.68, 0.56, 0.10), 0.05, 0.55),
}

AO_SAMPLES = 36
AO_MAX_DIST = 2.2
DUST_HEIGHT_CAP = 2.4


def fibonacci_hemisphere(n):
    dirs = []
    ga = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(n):
        z = (i + 0.5) / n
        r = math.sqrt(max(0.0, 1.0 - z * z))
        th = ga * i
        dirs.append(Vector((math.cos(th) * r, math.sin(th) * r, z)))
    return dirs


HEMI_DIRS = fibonacci_hemisphere(AO_SAMPLES)


def tangent_frame(normal):
    up = Vector((0.0, 0.0, 1.0)) if abs(normal.z) < 0.92 else Vector((1.0, 0.0, 0.0))
    t = up.cross(normal).normalized()
    b = normal.cross(t)
    return t, b, normal


def get_mat(name):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    rgb, metal, rough = MAT_PRESETS.get(name, ((0.25, 0.25, 0.24), 0.2, 0.72))
    bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    return mat


def get_atlas_mat(name="Vehicle_LOD1_Atlas"):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (0.35, 0.34, 0.28, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.12
    bsdf.inputs["Roughness"].default_value = 0.78
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def count_tris(obj):
    if obj is None or obj.type != "MESH":
        return 0
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def total_tris(objs):
    return sum(count_tris(o) for o in objs if o.type == "MESH")


def world_aabb(objs):
    xs, ys, zs = [], [], []
    for o in objs:
        if o.type != "MESH" or not o.data.vertices:
            continue
        mw = o.matrix_world
        for v in o.data.vertices:
            w = mw @ v.co
            xs.append(w.x)
            ys.append(w.y)
            zs.append(w.z)
    return (min(xs), max(xs), min(ys), max(ys), min(zs), max(zs))


def fix_outward_normals(obj, weld_dist=0.0005):
    """Welds seam verts and fixes inverted face normals per manifold component."""
    if obj is None or obj.type != "MESH" or not obj.data.polygons:
        return
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    if weld_dist > 0.0:
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=weld_dist)
    bm.verts.ensure_lookup_table()
    bm.edges.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    # Walk manifold-connected components so touching SketchUp boxes don't block normal flipping
    visited = set()
    for f in bm.faces:
        if f.index in visited:
            continue
        comp = []
        stack = [f]
        visited.add(f.index)
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for e in cur.edges:
                if len(e.link_faces) == 2:
                    for nf in e.link_faces:
                        if nf.index not in visited:
                            visited.add(nf.index)
                            stack.append(nf)
        if comp:
            bmesh.ops.recalc_face_normals(bm, faces=comp)
            # For closed shells, verify signed volume > 0; if negative, flip!
            comp_set = set(comp)
            is_closed = True
            for cf in comp:
                for ce in cf.edges:
                    if sum(1 for lf in ce.link_faces if lf in comp_set) != 2:
                        is_closed = False
                        break
                if not is_closed:
                    break
            if is_closed and len(comp) >= 4:
                vol = 0.0
                for cf in comp:
                    vs = [v.co for v in cf.verts]
                    v0 = vs[0]
                    for k in range(1, len(vs) - 1):
                        vol += v0.dot(vs[k].cross(vs[k + 1])) / 6.0
                if vol < 0.0:
                    bmesh.ops.reverse_faces(bm, faces=comp)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False)
    obj.data.update()


def orient_faces_outward_raycast(obj):
    """Uses BVH multi-ray visibility to flip single-sided SketchUp panels so exterior faces point outward."""
    if obj is None or obj.type != "MESH" or not obj.data.polygons:
        return
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    bm.normal_update()
    bvh = BVHTree.FromBMesh(bm)

    # 5-ray narrow cone around normal (+0, ±t, ±b) to test which side sees open sky
    flipped = 0
    for f in bm.faces:
        n = f.normal
        if n.length_squared < 1e-8:
            continue
        n = n.normalized()
        t, b, _ = tangent_frame(n)
        c = f.calc_center_median()
        dirs = (
            n,
            (n + t * 0.35).normalized(),
            (n - t * 0.35).normalized(),
            (n + b * 0.35).normalized(),
            (n - b * 0.35).normalized(),
        )
        esc_pos = 0
        esc_neg = 0
        for d in dirs:
            hit_p, _, _, _ = bvh.ray_cast(c + n * 0.008, d, 25.0)
            if hit_p is None:
                esc_pos += 1
            hit_n, _, _, _ = bvh.ray_cast(c - n * 0.008, -d, 25.0)
            if hit_n is None:
                esc_neg += 1
        if esc_neg > esc_pos:
            f.normal_flip()
            flipped += 1
    if flipped > 0:
        bm.normal_update()
        bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False)
    obj.data.update()
    print(f"  raycast-orient {obj.name}: flipped {flipped} inward faces")


def import_clean(src_glb, rot_z_deg=0.0, drop_pred=None):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(src_glb))
    # Bake world transforms onto every mesh and unparent from Sketchfab wrappers.
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    kept = []
    for o in meshes:
        if drop_pred and drop_pred(o):
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        mw = o.matrix_world.copy()
        neg_det = mw.determinant() < 0.0
        o.parent = None
        o.matrix_world = mw
        if rot_z_deg != 0.0:
            rm = Matrix.Rotation(math.radians(rot_z_deg), 4, "Z")
            o.matrix_world = rm @ o.matrix_world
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
        kept.append(o)
    # Remove non-mesh helper empties/cameras/lights
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    return kept


def normalize_scale_and_ground(meshes, target_len_y=None, target_width_x=None):
    x0, x1, y0, y1, z0, z1 = world_aabb(meshes)
    sx, sy, sz = x1 - x0, y1 - y0, z1 - z0
    if target_len_y is not None:
        scale = target_len_y / max(sy, 1e-5)
    elif target_width_x is not None:
        scale = target_width_x / max(sx, 1e-5)
    else:
        scale = 1.0
    cx = (x0 + x1) * 0.5
    cy = (y0 + y1) * 0.5
    for o in meshes:
        for v in o.data.vertices:
            v.co.x = (v.co.x - cx) * scale
            v.co.y = (v.co.y - cy) * scale
            v.co.z = (v.co.z - z0) * scale
        o.data.update()
    return world_aabb(meshes)


def assign_single_mat(obj, mat_name):
    m = get_mat(mat_name)
    obj.data.materials.clear()
    obj.data.materials.append(m)
    for p in obj.data.polygons:
        p.material_index = 0


def join_objects(objs, name):
    valid = []
    for o in objs:
        if o is None or o.type != "MESH":
            continue
        if len(o.data.polygons) == 0:
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        valid.append(o)
    if not valid:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for o in valid:
        o.select_set(True)
    bpy.context.view_layer.objects.active = valid[0]
    if len(valid) > 1:
        bpy.ops.object.join()
    res = bpy.context.view_layer.objects.active
    res.name = name
    res.data.name = name + "_Mesh"
    return res


def decimate_obj(obj, target_tris, merge_thresh=0.0006):
    if obj is None or obj.type != "MESH":
        return
    cur = count_tris(obj)
    if cur <= target_tris or target_tris <= 0:
        return
    # Weld duplicate/split vertices via bmesh so DECIMATE collapses across hard seams reliably.
    if merge_thresh > 0.0:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge_thresh)
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()
    cur2 = count_tris(obj)
    if cur2 <= target_tris:
        return
    ratio = max(0.02, min(0.99, float(target_tris) / float(max(cur2, 1))))
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    mod = obj.modifiers.new(name="Decimate", type="DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = ratio
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.data.validate(verbose=False)
    obj.data.update()


def split_sharp_edges(obj, angle_deg=42.0):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.edges.ensure_lookup_table()
    bm.normal_update()
    rad = math.radians(angle_deg)
    sharp = []
    for e in bm.edges:
        if len(e.link_faces) == 2:
            d = max(-1.0, min(1.0, e.link_faces[0].normal.dot(e.link_faces[1].normal)))
            if math.acos(d) > rad:
                sharp.append(e)
    if sharp:
        bmesh.ops.split_edges(bm, edges=sharp)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def split_mesh_by_predicate(obj, pred_fn, name_true, name_false):
    """Splits polygons of `obj` into two mesh objects using pred_fn(face_center_world, poly)."""
    mesh = obj.data
    mw = obj.matrix_world
    true_polys = []
    false_polys = []
    for p in mesh.polygons:
        c = mw @ p.center
        if pred_fn(c, p):
            true_polys.append(p.index)
        else:
            false_polys.append(p.index)
    if not true_polys:
        obj.name = name_false
        return None, obj
    if not false_polys:
        obj.name = name_true
        return obj, None

    def extract(indices, out_name):
        dup = obj.copy()
        dup.data = obj.data.copy()
        dup.name = out_name
        dup.data.name = out_name + "_Mesh"
        bpy.context.collection.objects.link(dup)
        bm = bmesh.new()
        bm.from_mesh(dup.data)
        bm.faces.ensure_lookup_table()
        keep = set(indices)
        del_faces = [f for f in bm.faces if f.index not in keep]
        bmesh.ops.delete(bm, geom=del_faces, context="FACES")
        bm.to_mesh(dup.data)
        bm.free()
        dup.data.update()
        return dup

    t_obj = extract(true_polys, name_true)
    f_obj = extract(false_polys, name_false)
    bpy.data.objects.remove(obj, do_unlink=True)
    return t_obj, f_obj


def repivot_object(obj, pivot_world):
    """Moves object origin to `pivot_world` while keeping vertices fixed in world space."""
    pivot = Vector(pivot_world)
    for v in obj.data.vertices:
        v.co = (obj.matrix_world @ v.co) - pivot
    obj.matrix_world = Matrix.Translation(pivot)
    obj.data.update()


def parent_keep_world(child, parent):
    mw = child.matrix_world.copy()
    child.parent = parent
    child.matrix_parent_inverse = parent.matrix_world.inverted()
    child.matrix_world = mw


def bake_cross_part_color0(mesh_objs):
    """Bakes R=cross-part raycast AO, G=convex edge wear, B=normalized world height into COLOR_0."""
    # Combine all vertices/faces in world space into one BVH for true cross-part occlusion.
    bm_all = bmesh.new()
    for o in mesh_objs:
        if o.type != "MESH" or not o.data.polygons:
            continue
        tmp = bmesh.new()
        tmp.from_mesh(o.data)
        bmesh.ops.transform(tmp, matrix=o.matrix_world, verts=tmp.verts)
        # copy into bm_all
        vmap = {}
        for v in tmp.verts:
            vmap[v.index] = bm_all.verts.new(v.co)
        for f in tmp.faces:
            try:
                bm_all.faces.new([vmap[v.index] for v in f.verts])
            except ValueError:
                pass
        tmp.free()

    bm_all.verts.ensure_lookup_table()
    bm_all.faces.ensure_lookup_table()
    bm_all.normal_update()
    min_z = min(v.co.z for v in bm_all.verts)
    max_z = max(v.co.z for v in bm_all.verts)
    height_ref = min(max(max_z - min_z, 0.9), DUST_HEIGHT_CAP)
    bvh = BVHTree.FromBMesh(bm_all)

    # Welded copy for convex edge wear detection
    bmesh.ops.remove_doubles(bm_all, verts=bm_all.verts, dist=0.003)
    bm_all.edges.ensure_lookup_table()
    bm_all.normal_update()

    def pos_key(co):
        return (round(co.x * 200.0), round(co.y * 200.0), round(co.z * 200.0))

    wear_by_pos = {}
    for edge in bm_all.edges:
        if len(edge.link_faces) != 2:
            continue
        f0, f1 = edge.link_faces
        n0, n1 = f0.normal, f1.normal
        dot = max(-1.0, min(1.0, n0.dot(n1)))
        ang = math.acos(dot)
        if ang < 0.42:
            continue
        delta = f1.calc_center_median() - f0.calc_center_median()
        if delta.dot(n0) < -1e-4:
            strength = min(1.0, (ang - 0.36) / 1.02)
            for v in edge.verts:
                k = pos_key(v.co)
                if strength > wear_by_pos.get(k, 0.0):
                    wear_by_pos[k] = strength

    for o in mesh_objs:
        if o.type != "MESH" or not o.data.polygons:
            continue
        mesh = o.data
        mw = o.matrix_world
        rm = mw.to_3x3().normalized()

        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.verts.ensure_lookup_table()
        bm.normal_update()

        vert_ao = [1.0] * len(bm.verts)
        vert_wear = [0.0] * len(bm.verts)
        vert_z = [0.0] * len(bm.verts)
        eps = 0.018
        for v in bm.verts:
            wco = mw @ v.co
            vert_z[v.index] = max(0.0, min(1.0, (wco.z - min_z) / height_ref))
            vert_wear[v.index] = wear_by_pos.get(pos_key(wco), 0.0)
            wn = rm @ v.normal
            if wn.length_squared < 1e-6:
                wn = Vector((0.0, 0.0, 1.0))
            else:
                wn = wn.normalized()
            t, b, wn = tangent_frame(wn)
            origin = wco + wn * eps
            occ = 0.0
            for d in HEMI_DIRS:
                rdir = (t * d.x + b * d.y + wn * d.z).normalized()
                hit_loc, _hn, _hi, hdist = bvh.ray_cast(origin, rdir, AO_MAX_DIST)
                if hit_loc is not None:
                    fall = 1.0 - (hdist / AO_MAX_DIST)
                    occ += 0.42 + 0.58 * fall
                elif rdir.z < -0.02:
                    dg = (min_z - origin.z) / rdir.z
                    if 0.0 < dg < AO_MAX_DIST:
                        occ += 0.82 * (1.0 - dg / AO_MAX_DIST)
            vert_ao[v.index] = max(0.14, min(1.0, 1.0 - occ / AO_SAMPLES))
        bm.free()

        while mesh.color_attributes:
            mesh.color_attributes.remove(mesh.color_attributes[0])
        col = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
        mesh.color_attributes.active_color = col
        mesh.color_attributes.render_color_index = 0
        for poly in mesh.polygons:
            for li in poly.loop_indices:
                vi = mesh.loops[li].vertex_index
                col.data[li].color = (vert_ao[vi], vert_wear[vi], vert_z[vi], 1.0)
        mesh.validate(verbose=False)
        mesh.update()

    bm_all.free()


def encode_lod1_atlas_and_shadow_proxies(mesh_objs):
    atlas_mat = get_atlas_mat("Vehicle_LOD1_Atlas")
    shadow_mat = get_atlas_mat("Vehicle_Shadow_Proxy")

    for o in mesh_objs:
        mesh = o.data
        if not mesh.polygons:
            continue
        slot_to_pal = []
        for slot in o.material_slots:
            if slot.material is None:
                slot_to_pal.append(FALLBACK_IDX)
            else:
                bname = slot.material.name.split(".")[0]
                slot_to_pal.append(PALETTE_INDEX.get(bname, FALLBACK_IDX))
        if not mesh.uv_layers:
            mesh.uv_layers.new(name="UVMap")
        uv_layer = mesh.uv_layers.active.data
        for poly in mesh.polygons:
            mi = poly.material_index
            pidx = slot_to_pal[mi] if mi < len(slot_to_pal) else FALLBACK_IDX
            u = (float(pidx) + 0.5) / float(PALETTE_SIZE)
            for li in poly.loop_indices:
                uv_layer[li].uv = (u, 0.5)
            poly.material_index = 0
        mesh.materials.clear()
        mesh.materials.append(atlas_mat)
        if mesh.color_attributes:
            mesh.color_attributes.active_color = mesh.color_attributes[0]
            mesh.color_attributes.render_color_index = 0
        mesh.validate(verbose=False)
        mesh.update()

    def make_proxy(src, pname, target_tris, vox, parent_o):
        if src is None or count_tris(src) == 0:
            return None
        dup = src.copy()
        dup.data = src.data.copy()
        dup.name = pname
        dup.data.name = pname + "_Mesh"
        bpy.context.collection.objects.link(dup)
        dup.parent = parent_o
        dup.matrix_parent_inverse = parent_o.matrix_world.inverted()
        dup.matrix_world = src.matrix_world.copy()
        bpy.ops.object.select_all(action="DESELECT")
        dup.select_set(True)
        bpy.context.view_layer.objects.active = dup
        rm = dup.modifiers.new(name="ShadowRemesh", type="REMESH")
        rm.mode = "VOXEL"
        rm.voxel_size = vox
        rm.adaptivity = 0.0
        bpy.ops.object.modifier_apply(modifier=rm.name)
        cur = count_tris(dup)
        if cur > target_tris:
            dec = dup.modifiers.new(name="ShadowDec", type="DECIMATE")
            dec.decimate_type = "COLLAPSE"
            dec.ratio = max(0.005, min(1.0, float(target_tris) / float(max(cur, 1))))
            dec.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=dec.name)
        for v in dup.data.vertices:
            v.co *= 0.98
        dup.data.materials.clear()
        dup.data.materials.append(shadow_mat)
        while dup.data.color_attributes:
            dup.data.color_attributes.remove(dup.data.color_attributes[0])
        col = dup.data.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
        dup.data.color_attributes.active_color = col
        dup.data.color_attributes.render_color_index = 0
        for item in col.data:
            item.color = (1.0, 0.0, 0.5, 1.0)
        while dup.data.uv_layers:
            dup.data.uv_layers.remove(dup.data.uv_layers[0])
        dup.data.validate(verbose=False)
        dup.data.update()
        return dup

    hull_obj = next((o for o in mesh_objs if o.name == "Hull"), None)
    turret_obj = next((o for o in mesh_objs if o.name == "Turret"), None)
    gun_obj = next((o for o in mesh_objs if o.name == "Gun"), None)
    proxies = []
    if hull_obj is not None:
        proxies.append(make_proxy(hull_obj, "ShadowProxy", 150, 0.24, hull_obj))
    elif mesh_objs:
        primary = max(mesh_objs, key=count_tris)
        proxies.append(make_proxy(primary, "ShadowProxy", 180, 0.24, primary))
    if turret_obj is not None:
        proxy_src = turret_obj
        if gun_obj is not None and count_tris(turret_obj) < 120 and count_tris(gun_obj) > count_tris(turret_obj) * 2:
            proxy_src = gun_obj
        proxies.append(make_proxy(proxy_src, "TurretShadowProxy", 70, 0.20, turret_obj))
    return [p for p in proxies if p is not None]


def add_empty(name, world_pos, parent):
    emp = bpy.data.objects.new(name, None)
    emp.empty_display_size = 0.25
    bpy.context.collection.objects.link(emp)
    emp.matrix_world = Matrix.Translation(Vector(world_pos))
    parent_keep_world(emp, parent)
    return emp


def export_scene_glb(path, copyright_text):
    # Purge unused images so GLBs stay tiny and clean
    for img in list(bpy.data.images):
        bpy.data.images.remove(img)
    bpy.ops.export_scene.gltf(
        filepath=str(path),
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_texcoords=True,
        export_normals=True,
        export_tangents=False,
        export_attributes=True,
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
        export_materials="EXPORT",
        export_copyright=copyright_text,
    )


def write_prefab(role, hq_rel, lod1_rel):
    PREFABS_DIR.mkdir(parents=True, exist_ok=True)
    tscn = f"""[gd_scene load_steps=4 format=3]

[ext_resource type="Script" path="res://scripts/gameplay/vehicle_prefab.gd" id="1"]
[ext_resource type="PackedScene" path="res://{hq_rel}" id="2"]
[ext_resource type="PackedScene" path="res://{lod1_rel}" id="3"]

[node name="{role}" type="Node3D"]
script = ExtResource("1")
role = "{role}"

[node name="LOD0" parent="." instance=ExtResource("2")]

[node name="LOD1" parent="." instance=ExtResource("3")]
"""
    (PREFABS_DIR / f"{role}.tscn").write_text(tscn)


def finalize_and_export(role, hq_name, lod1_name, lod1_ratio, copyright_text, no_weld_lod1=False):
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

    # For LOD1 (40m strategic view), merge Wheel_* into Hull to eliminate 6-8 extra draw calls per wheeled truck!
    wheel_lod1 = [o for o in mesh_objs if o.name.startswith("Wheel_")]
    hull_lod1 = next((o for o in mesh_objs if o.name == "Hull"), None)
    if wheel_lod1 and hull_lod1 is not None:
        for wo in wheel_lod1:
            wo.parent = None
            bpy.ops.object.select_all(action="DESELECT")
            wo.select_set(True)
            bpy.context.view_layer.objects.active = wo
            bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        hull_lod1 = join_objects([hull_lod1] + wheel_lod1, "Hull")
        mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]

    # Decimate each mesh proportionally for LOD1 (strictly 35-48% of HQ for >=60 fps in 200-unit battles)
    for o in mesh_objs:
        cur = count_tris(o)
        if cur < 80:
            continue
        # Record HQ local bounds to guard against rare Blender DECIMATE vertex spikes
        lx = [v.co.x for v in o.data.vertices]
        ly = [v.co.y for v in o.data.vertices]
        lz = [v.co.z for v in o.data.vertices]
        bmin = (min(lx) - 0.02, min(ly) - 0.02, min(lz) - 0.02)
        bmax = (max(lx) + 0.02, max(ly) + 0.02, max(lz) + 0.02)
        r = lod1_ratio
        target_t = max(40, int(cur * r))
        if no_weld_lod1:
            # Preserve large flat SketchUp armor plates (area > 0.04 m^2) 100% intact so LOD1
            # never deletes shelter roofs or cab walls; decimate only small details & wheels!
            orig_parent = o.parent
            orig_children = list(o.children)
            orig_mw = o.matrix_world.copy()
            orig_name = o.name
            plates_o, det_o = split_mesh_by_predicate(
                o, lambda c, p: p.area > 0.04, orig_name + "_plates", orig_name + "_det"
            )
            plate_tris = count_tris(plates_o) if plates_o is not None else 0
            det_target = max(40, target_t - plate_tris)
            if det_o is not None:
                for thresh in (0.004, 0.015, 0.035):
                    if count_tris(det_o) <= int(det_target * 1.12):
                        break
                    decimate_obj(det_o, det_target, merge_thresh=thresh)
                if count_tris(det_o) > int(det_target * 1.15):
                    decimate_obj(det_o, det_target, merge_thresh=0.06)
                orient_faces_outward_raycast(det_o)
            if plates_o is not None:
                orient_faces_outward_raycast(plates_o)
            if plates_o is not None and det_o is not None:
                o = join_objects([plates_o, det_o], orig_name)
            elif plates_o is not None:
                o = plates_o
                o.name = orig_name
            elif det_o is not None:
                o = det_o
                o.name = orig_name
            o.matrix_world = orig_mw
            if orig_parent is not None:
                parent_keep_world(o, orig_parent)
            for ch in orig_children:
                parent_keep_world(ch, o)
        else:
            for thresh in (0.0001, 0.0008, 0.003, 0.012, 0.035):
                if count_tris(o) <= int(cur * (r + 0.06)):
                    break
                decimate_obj(o, target_t, merge_thresh=thresh)
            if count_tris(o) > int(cur * (r + 0.08)):
                # Planar cleanup for coplanar SketchUp walls, then collapse to exact target
                bpy.ops.object.select_all(action="DESELECT")
                o.select_set(True)
                bpy.context.view_layer.objects.active = o
                pmod = o.modifiers.new(name="Lod1Planar", type="DECIMATE")
                pmod.decimate_type = "DISSOLVE"
                pmod.angle_limit = math.radians(5.0)
                bpy.ops.object.modifier_apply(modifier=pmod.name)
                decimate_obj(o, target_t, merge_thresh=0.05)
        for v in o.data.vertices:
            v.co.x = max(bmin[0], min(bmax[0], v.co.x))
            v.co.y = max(bmin[1], min(bmax[1], v.co.y))
            v.co.z = max(bmin[2], min(bmax[2], v.co.z))
        o.data.update()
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
        f"OK {role:20s} | HQ={tris_hq:5d} ({hq_path.stat().st_size//1024:4d}KB) "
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


# ---------------------------------------------------------------------------
# 1. BMP-3 (Lampi / lampilamp) -> ifv_ru
# ---------------------------------------------------------------------------
def build_ifv_ru():
    # Drop the 17.7k-tri overhead anti-drone mesh canopy (Cube.142_Metall_0) so the classic
    # low-profile BMP-3 turret silhouette reads cleanly from 40 m and stays crisp under budget.
    def drop_canopy(o):
        return o.name.startswith("Cube.142")

    # Nose/gun already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "bmp3b" / "model.glb", rot_z_deg=0.0, drop_pred=drop_canopy)

    # Classify parts in raw coordinates BEFORE scaling (hull deck ~ Z=0.37, turret Z=[0.37..0.92])
    gun_prefixes = ("Cylinder.002", "Cylinder.007", "Cylinder.014", "Cylinder.003")
    hull_parts, turret_parts, gun_parts = [], [], []

    for o in meshes:
        if not o.data.vertices:
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        mname = (
            o.material_slots[0].material.name.lower()
            if o.material_slots and o.material_slots[0].material
            else ""
        )
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        cx, cy, cz = (ox0 + ox1) * 0.5, (oy0 + oy1) * 0.5, (oz0 + oz1) * 0.5
        dx, dy, dz = ox1 - ox0, oy1 - oy0, oz1 - oz0
        tris = count_tris(o)

        # 1. Gun group: 100mm 2A70 barrel, 30mm 2A72 barrel, laser rangefinder box, coax MG
        if o.name.startswith(gun_prefixes):
            if "black" in mname:
                assign_single_mat(o, "Steel_Dark")
            elif o.name.startswith("Cylinder.014"):
                assign_single_mat(o, "Paint_Green")
            else:
                assign_single_mat(o, "Gun_Metal")
            if tris > 450:
                decimate_obj(o, 420, merge_thresh=0.004)
            gun_parts.append(o)
            continue

        # 2. Turret group: everything on the circular BMP-3 turret above the hull deck seam
        is_turret = (
            oz0 >= 0.370
            and oy0 > -1.16
            and oy1 < 0.62
            and abs(cx) < 0.78
            and not o.name.startswith(("Cube.137", "Cube.138", "Cube.139"))
        )
        if is_turret:
            if "glossy" in mname:
                assign_single_mat(o, "Lens")
            elif "material" in mname:
                assign_single_mat(o, "Canvas")
            elif "black" in mname or o.name.startswith(("Cylinder.015", "Cylinder.016")):
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_Green")
            # Decimate dense NURBS straps/pipes/handles & smoke launchers individually so turret dome stays sharp
            if o.name.startswith("NurbsPath") and tris > 180:
                decimate_obj(o, 110, merge_thresh=0.008)
            elif o.name.startswith("Mball") and tris > 600:
                decimate_obj(o, 520, merge_thresh=0.010)
            elif tris > 600 and max(dx, dy, dz) < 0.55:
                decimate_obj(o, 220, merge_thresh=0.008)
            turret_parts.append(o)
            continue

        # 3. Hull group: tracks, roadwheels, hull body, hatches, unditching log, tow cables
        if "tree" in mname:
            # Iconic Russian wooden unditching log along hull side
            assign_single_mat(o, "Canvas_Tan")
            hull_parts.append(o)
            continue
        if "emission" in mname:
            assign_single_mat(o, "Lamp")
            hull_parts.append(o)
            continue
        if "glossy" in mname:
            assign_single_mat(o, "Lens")
            hull_parts.append(o)
            continue
        if "reshetka" in mname:
            assign_single_mat(o, "Steel_Dark")
            hull_parts.append(o)
            continue

        # Individual track links (150 links @ 1540 tris each = 178k raw tris!) -> 42 tris each (~6.3k total)
        if oz1 < 0.05 and "black" in mname and tris >= 800 and max(dx, dy, dz) < 0.45:
            assign_single_mat(o, "Track")
            decimate_obj(o, 42, merge_thresh=0.012)
            hull_parts.append(o)
            continue

        # Roadwheels & sprockets at z < 0.05
        if oz1 < 0.05:
            if "black" in mname:
                assign_single_mat(o, "Rubber")
            else:
                assign_single_mat(o, "Paint_Green")
            if tris > 320:
                decimate_obj(o, 240, merge_thresh=0.008)
            hull_parts.append(o)
            continue

        # Spare track links on hull deck (Cube.137..139)
        if o.name.startswith(("Cube.137", "Cube.138", "Cube.139")):
            assign_single_mat(o, "Track")
            decimate_obj(o, 70, merge_thresh=0.012)
            hull_parts.append(o)
            continue

        # Dense small deck greebles / NURBS tow cables / hatch hinges -> aggressive per-piece budget
        if "black" in mname:
            assign_single_mat(o, "Steel_Dark")
        elif "material" in mname:
            assign_single_mat(o, "Canvas")
        else:
            assign_single_mat(o, "Paint_Green")

        if o.name.startswith("NurbsPath") and tris > 220:
            decimate_obj(o, 140, merge_thresh=0.010)
        elif o.name != "Plane_Metall_0" and tris > 500:
            cap = 260 if max(dx, dy, dz) < 0.9 else 480
            decimate_obj(o, cap, merge_thresh=0.012)
        hull_parts.append(o)

    all_parts = hull_parts + turret_parts + gun_parts
    normalize_scale_and_ground(all_parts, target_len_y=7.14)

    hull = join_objects(hull_parts, "Hull")
    turret = join_objects(turret_parts, "Turret")
    gun = join_objects(gun_parts, "Gun")

    # Gentle safety caps only if still over target (aim ~30k total, <= 40k hard cap)
    if count_tris(hull) > 25000:
        decimate_obj(hull, 24500, merge_thresh=0.005)
    if count_tris(turret) > 8500:
        decimate_obj(turret, 8000, merge_thresh=0.004)
    if count_tris(gun) > 2000:
        decimate_obj(gun, 1800, merge_thresh=0.002)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    turret_piv = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, tz0 + 0.04))
    gun_piv = Vector(((gx0 + gx1) * 0.5, gy1 - 0.12, (gz0 + gz1) * 0.5))
    muzzle_pt = Vector(((gx0 + gx1) * 0.5, gy0 - 0.05, (gz0 + gz1) * 0.5))

    repivot_object(turret, turret_piv)
    repivot_object(gun, gun_piv)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", muzzle_pt, gun)
    # Marker so VehicleSilhouettes._attach_ifv_kit never overlays Bradley stand-in boxes on BMP-3
    add_empty("IfvAtgmPod", turret_piv + Vector((0.0, 0.0, 0.35)), turret)

    return finalize_and_export(
        "ifv_ru",
        "ifv_ru_turret_hq.glb",
        "ifv_ru_turret_lod1.glb",
        0.43,
        "Derived from 'BMP-3' by Lampi / lampilamp (https://sketchfab.com/3d-models/a45b0e7355634b8c8b7e30af416ace73, CC BY 4.0); removed overhead anti-drone mesh canopy for clean RTS silhouette, scaled to 7.14 m (+Z forward, ground origin), split Hull/Turret/Gun/Muzzle, assigned VehicleMaterials slots, decimated 334k -> <=40k LOD0 and 1-surface palette-atlas LOD1 + shadow proxies, baked COLOR_0 for Aegis Protocol.",
        no_weld_lod1=True,
    )


# ---------------------------------------------------------------------------
# 2. M2/M3 Bradley -> ifv
# ---------------------------------------------------------------------------
def build_ifv_bradley():
    meshes = import_clean(SKETCHFAB_DIR / "bradley" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=6.55)

    hull_parts, turret_parts, gun_parts = [], [], []
    # Also find the overall hull top Z (~1.95 m after scaling to 6.55 m)
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb(meshes)
    turret_z = gz1 * 0.60

    for o in meshes:
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        tris = count_tris(o)
        is_dark = "material.010" in mname
        is_rubber = "rubber" in mname

        # 25mm Bushmaster barrel & coax MG: slender dark tubes sticking forward at turret height
        if is_dark and oz0 > turret_z and (oy1 - oy0) > 0.12 and (ox1 - ox0) < 0.35:
            assign_single_mat(o, "Gun_Metal")
            gun_parts.append(o)
            continue

        # Tracks: huge 58k-tri side track assemblies at z < 0.85, |x| > 1.1
        if tris > 40000 and oz1 < 0.95 and (ox0 > 0.8 or ox1 < -0.8):
            assign_single_mat(o, "Track")
            decimate_obj(o, 2500, merge_thresh=0.0012)
            hull_parts.append(o)
            continue

        # Lower track pads / dark track guides / 12 roadwheels
        if oz1 < 0.95 and (ox0 > 0.9 or ox1 < -0.9):
            if is_rubber:
                assign_single_mat(o, "Rubber")
            elif is_dark or tris > 3500:
                assign_single_mat(o, "Track")
                if tris > 3000:
                    decimate_obj(o, 500, merge_thresh=0.008)
            else:
                assign_single_mat(o, "Paint_Tan")
                if tris > 1000:
                    # Weld tiny hub bolts (1.2 cm) BEFORE decimation so circular roadwheel rims stay round!
                    decimate_obj(o, 480, merge_thresh=0.012)
            hull_parts.append(o)
            continue

        # Turret parts sit cleanly above turret_z (mantlet/turret/CIV/TOW pod)
        if oz0 >= turret_z * 0.96:
            if is_dark:
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_Tan")
            turret_parts.append(o)
            continue

        # Mixed mantlet piece (Object_43) or hull body
        if oz1 > turret_z + 0.25 and (ox1 - ox0) < 2.2:
            t_o, h_o = split_mesh_by_predicate(o, lambda c, p: c.z > turret_z, o.name + "_t", o.name + "_h")
            if t_o:
                assign_single_mat(t_o, "Paint_Tan")
                turret_parts.append(t_o)
            if h_o:
                assign_single_mat(h_o, "Paint_Tan")
                hull_parts.append(h_o)
            continue

        # Hull headlights / optics
        if "material.013" in mname:
            assign_single_mat(o, "Lamp")
        elif is_dark:
            assign_single_mat(o, "Steel_Dark")
        else:
            assign_single_mat(o, "Paint_Tan")
        # Weld microscopic 1-1.5 cm fillet/rivet triangles FIRST so large flat hull armor plates stay razor-sharp!
        if tris > 20000 and (ox1 - ox0) < 1.5 and (oy1 - oy0) < 1.0:
            decimate_obj(o, 900, merge_thresh=0.015)
        elif tris > 40000:
            decimate_obj(o, 9500, merge_thresh=0.016)
        elif tris > 15000:
            decimate_obj(o, 6500, merge_thresh=0.016)
        hull_parts.append(o)

    hull = join_objects(hull_parts, "Hull")
    turret = join_objects(turret_parts, "Turret")
    gun = join_objects(gun_parts, "Gun")

    # Parts are already cleanly budgeted; only cap gently if total exceeds 38k!
    if count_tris(hull) > 27500:
        decimate_obj(hull, 27500, merge_thresh=0.008)
    decimate_obj(turret, 8500, merge_thresh=0.004)
    decimate_obj(gun, 1800, merge_thresh=0.002)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    turret_piv = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, tz0 + 0.04))
    gun_piv = Vector(((gx0 + gx1) * 0.5, gy1 - 0.10, (gz0 + gz1) * 0.5))
    muzzle_pt = Vector(((gx0 + gx1) * 0.5, gy0 - 0.05, (gz0 + gz1) * 0.5))

    repivot_object(turret, turret_piv)
    repivot_object(gun, gun_piv)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", muzzle_pt, gun)
    # Marker so VehicleSilhouettes._attach_ifv_kit does not overlay raw boxes on our real TOW pod.
    add_empty("IfvAtgmPod", turret_piv + Vector((1.0, 0.0, 0.35)), turret)

    return finalize_and_export(
        "ifv",
        "ifv_turret_hq.glb",
        "ifv_turret_lod1.glb",
        0.38,
        "Derived from 'M3 BRADLEY US infantry fighting vehicle' by DerpDude / mansoorsajidp (https://sketchfab.com/3d-models/m3-bradley-us-infantry-fighting-vehicle-99ab5c2396784da49e26adac2626548d, CC BY 4.0); split Hull/Turret/Gun/Muzzle, decimated LOD0/LOD1, baked COLOR_0 for Aegis Protocol.",
    )


# ---------------------------------------------------------------------------
# 3. TOS-1A (Prisma3dModel / Prisma3dModel4) -> tos1a
# ---------------------------------------------------------------------------
def build_tos1a():
    # Front glacis faces +X in raw -> rotate -90 deg Z so front faces -Y in Blender (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "tos1ab" / "model.glb", rot_z_deg=-90.0)
    raw_obj = join_objects(meshes, "Tos1aRaw")
    # Weld coplanar/duplicate vertices and unify outward normals on the 2.2k low-poly mesh
    fix_outward_normals(raw_obj, weld_dist=0.0005)
    x0, x1, y0, y1, z0, z1 = normalize_scale_and_ground([raw_obj], target_len_y=7.24)
    # Slightly refine lateral/height proportions to authentic T-72/TOS-1A silhouette (~3.85 m wide, ~3.45 m tall)
    for v in raw_obj.data.vertices:
        v.co.x *= 0.84
        v.co.z *= 0.88
    raw_obj.data.update()
    x0, x1, y0, y1, z0, z1 = world_aabb([raw_obj])

    # Split at the turntable seam (z ~ 1.70 m) and launcher box base (z ~ 2.02 m):
    # - Hull: tracked T-72 chassis (z <= 1.70 m)
    # - Turret: circular turntable ring (1.70 < z <= 2.02 m) -> yaws the rocket launcher box!
    # - Gun (child of Turret): 10-tube armored rocket launcher box (z > 2.02 m) -> elevates & recoils!
    upper, hull = split_mesh_by_predicate(raw_obj, lambda c, p: c.z > 1.70, "TosUpper", "Hull")
    gun, turret = split_mesh_by_predicate(upper, lambda c, p: c.z > 2.02, "Gun", "Turret")

    # Assign rich multi-material VehicleMaterials slots to Hull for tracked-chassis PBR look:
    # 0=Paint_Olive (hull/skirts), 1=Track (outer treads/lower tracks), 2=Rubber (roadwheels), 3=Steel_Dark (rear deck)
    hull.data.materials.clear()
    for mname in ("Paint_Olive", "Track", "Rubber", "Steel_Dark"):
        hull.data.materials.append(get_mat(mname))
    hx_half = max(abs(x0), abs(x1))
    for p in hull.data.polygons:
        c = p.center
        n = p.normal
        if c.z < 0.74 and abs(c.x) > hx_half * 0.56:
            # Lower side track runs & roadwheels (strictly below the armored side skirts)
            if abs(n.x) > 0.72 and 0.14 < c.z < 0.72 and -2.65 < c.y < 2.65:
                p.material_index = 2  # dark roadwheel faces
            else:
                p.material_index = 1  # iron track runs
        elif c.z < 0.35:
            p.material_index = 1  # lower belly/track undersides
        elif c.z > 1.44 and c.y > 1.85 and abs(n.z) > 0.85 and abs(c.x) < hx_half * 0.54:
            p.material_index = 3  # rear engine deck louvers
        else:
            p.material_index = 0  # Russian olive armor hull & skirts

    # Turret turntable pedestal: dark armored steel
    if turret is not None:
        assign_single_mat(turret, "Steel_Dark")

    # Rocket launcher box (Gun): Paint_Olive armored box + Steel_Dark collars + Bore dark tube interiors
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    gun.data.materials.clear()
    for mname in ("Paint_Olive", "Steel_Dark", "Bore", "Rocket_Dark"):
        gun.data.materials.append(get_mat(mname))
    for p in gun.data.polygons:
        c = p.center
        n = p.normal
        # Protruding rocket tube fronts (-Y) & rears (+Y)
        if c.y < gy0 + 0.24:
            if n.y < -0.55 and c.y > gy0 + 0.04:
                p.material_index = 2  # dark recessed launch tube bores
            else:
                p.material_index = 1  # steel front launch tube rings
        elif c.y > gy1 - 0.22:
            p.material_index = 3  # rear blast/exhaust tube caps
        else:
            p.material_index = 0  # Russian olive armored launcher box

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    turret_piv = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, tz0 + 0.04))
    gun_piv = Vector(((gx0 + gx1) * 0.5, (gy0 + gy1) * 0.5 + 0.10, gz0 + 0.28))
    muzzle_pt = Vector(((gx0 + gx1) * 0.5, gy0 - 0.06, (gz0 + gz1) * 0.5))

    repivot_object(turret, turret_piv)
    repivot_object(gun, gun_piv)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", muzzle_pt, gun)

    return finalize_and_export(
        "tos1a",
        "tos1a_turret_hq.glb",
        "tos1a_turret_lod1.glb",
        0.44,
        "Derived from 'TOS-1A Solntsepek (Low-Poly)' by Prisma3dModel / Prisma3dModel4 (https://sketchfab.com/3d-models/3d801e8cdc6a4f89bd1b5345d662fcc3, CC BY 4.0); rotated -90 deg to +Z forward, scaled to 7.24 m T-72 tracked chassis, kept 2.2k geometry, split Hull/Turret/Gun/Muzzle, assigned VehicleMaterials PBR slots (Paint_Olive/Track/Rubber/Steel_Dark/Bore), baked COLOR_0, built 1-surface LOD1 + shadow proxies for Aegis Protocol.",
    )


# ---------------------------------------------------------------------------
# 4. M142 HIMARS -> rocket_artillery
# ---------------------------------------------------------------------------
def build_himars():
    # Drop Object_5 (the floating missile hovering above the truck!)
    def drop_missile(o):
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        return "missle" in mname or "missile" in mname

    # Cab faces +Y in raw -> rotate 180 deg Z so cab faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "himars" / "model.glb", rot_z_deg=180.0, drop_pred=drop_missile)
    # Trim any stray missile-blast geometry sticking out to the side of the truck chassis (|x| > 360 raw)
    cleaned_himars = []
    for o in meshes:
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        if ox0 < -380.0 or ox1 > 380.0:
            in_o, drop_o = split_mesh_by_predicate(
                o, lambda c, p: -360.0 <= c.x <= 360.0 and -950.0 <= c.y <= 950.0, o.name, o.name + "_drop"
            )
            if drop_o is not None:
                bpy.data.objects.remove(drop_o, do_unlink=True)
            if in_o is not None:
                cleaned_himars.append(in_o)
        else:
            cleaned_himars.append(o)
    meshes = cleaned_himars
    normalize_scale_and_ground(meshes, target_len_y=7.00)

    hull_parts, wheel_parts, launcher_parts = [], [], []
    for o in meshes:
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        tris = count_tris(o)

        if mname == "default" and oz1 < 1.15 and tris > 5000:
            # 3 wheel layers (tires + rims + hubs) spanning all 6 wheels
            assign_single_mat(o, "Rubber" if oz0 < 0.08 else "Paint_Tan")
            wheel_parts.append(o)
        elif "03_-_default" in mname:
            assign_single_mat(o, "Window")
            hull_parts.append(o)
        elif "material_62" in mname or "material_63" in mname:
            assign_single_mat(o, "Lamp_Red" if oy0 > 0.0 else "Lamp")
            hull_parts.append(o)
        elif "material_148" in mname or mname == "default":
            assign_single_mat(o, "Steel_Dark")
            hull_parts.append(o)
        elif "tire" in mname:
            assign_single_mat(o, "Steel_Dark")
            hull_parts.append(o)
        elif oz1 > 2.65:
            # Object_14: HIMARS elevating 6-tube launcher pod (extends to z=3.7m!) + some cab roof parts
            assign_single_mat(o, "Paint_Tan")
            launcher_parts.append(o)
        else:
            assign_single_mat(o, "Paint_Tan")
            hull_parts.append(o)

    # Split launcher_parts cleanly: rear launcher pod (y > -0.65) vs cab/chassis
    turret_parts, gun_parts = [], []
    for lo in launcher_parts:
        pod_o, rest_o = split_mesh_by_predicate(
            lo, lambda c, p: c.y > -0.65 and c.z > 1.25, lo.name + "_pod", lo.name + "_hull"
        )
        if rest_o:
            hull_parts.append(rest_o)
        if pod_o:
            # Split pod base/turntable (z < 1.75) as Turret and elevated launcher box (z >= 1.75) as Gun
            g_o, t_o = split_mesh_by_predicate(
                pod_o, lambda c, p: c.z >= 1.72, pod_o.name + "_gun", pod_o.name + "_tur"
            )
            if g_o:
                gun_parts.append(g_o)
            if t_o:
                turret_parts.append(t_o)

    # Split 6 wheels cleanly by side (X<0 / X>0) and 3 Y axles!
    wheels_joined = join_objects(wheel_parts, "WheelsTmp")
    wheel_objs = []
    if wheels_joined is not None:
        wx0, wx1, wy0, wy1, wz0, wz1 = world_aabb([wheels_joined])
        # Front axle around y < -0.5, mid/rear tandem axles behind y > 0.5
        y_split1 = (wy0 + wy1) * 0.5 - 0.55
        y_split2 = wy1 - (wy1 - wy0) * 0.23
        buckets = {
            "Wheel_FL": [],
            "Wheel_FR": [],
            "Wheel_ML": [],
            "Wheel_MR": [],
            "Wheel_RL": [],
            "Wheel_RR": [],
        }
        mw = wheels_joined.matrix_world
        for p in wheels_joined.data.polygons:
            c = mw @ p.center
            side = "L" if c.x < 0.0 else "R"
            if c.y < y_split1:
                axle = "F"
            elif c.y < y_split2:
                axle = "M"
            else:
                axle = "R"
            buckets[f"Wheel_{axle}{side}"].append(p.index)
        for wname, idxs in buckets.items():
            if not idxs:
                continue
            dup = wheels_joined.copy()
            dup.data = wheels_joined.data.copy()
            dup.name = wname
            dup.data.name = wname + "_Mesh"
            bpy.context.collection.objects.link(dup)
            bm = bmesh.new()
            bm.from_mesh(dup.data)
            bm.faces.ensure_lookup_table()
            keep = set(idxs)
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
            bm.to_mesh(dup.data)
            bm.free()
            dup.data.update()
            decimate_obj(dup, 1100, merge_thresh=0.0015)
            cx0, cx1, cy0, cy1, cz0, cz1 = world_aabb([dup])
            repivot_object(dup, Vector(((cx0 + cx1) * 0.5, (cy0 + cy1) * 0.5, (cz0 + cz1) * 0.5)))
            wheel_objs.append(dup)
        bpy.data.objects.remove(wheels_joined, do_unlink=True)

    hull = join_objects(hull_parts, "Hull")
    turret = join_objects(turret_parts, "Turret")
    gun = join_objects(gun_parts, "Gun")

    # Fallback if turret was empty (ensure Turret & Gun both exist for TurretAnimator)
    if turret is None and gun is not None:
        turret = bpy.data.objects.new("Turret", bpy.data.meshes.new("Turret_Mesh"))
        bpy.context.collection.objects.link(turret)
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=0.65)
        bm.to_mesh(turret.data)
        bm.free()
        assign_single_mat(turret, "Steel_Dark")
        gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
        turret.location = Vector(((gx0 + gx1) * 0.5, (gy0 + gy1) * 0.5, gz0 - 0.15))

    decimate_obj(hull, 14000, merge_thresh=0.0012)
    decimate_obj(turret, 2500, merge_thresh=0.001)
    decimate_obj(gun, 6000, merge_thresh=0.001)

    for w in wheel_objs:
        parent_keep_world(w, hull)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    turret_piv = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, tz0 + 0.05))
    gun_piv = Vector(((gx0 + gx1) * 0.5, gy1 - 0.35, gz0 + 0.25))
    muzzle_pt = Vector(((gx0 + gx1) * 0.5, gy0 - 0.06, gz1 - 0.25))

    repivot_object(turret, turret_piv)
    repivot_object(gun, gun_piv)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", muzzle_pt, gun)

    return finalize_and_export(
        "rocket_artillery",
        "rocket_artillery_turret_hq.glb",
        "rocket_artillery_turret_lod1.glb",
        0.38,
        "Derived from 'M142 HIMARS | FREE MODEL' by Denis.Cherkasov1 / Denys.Cherkasov (https://sketchfab.com/3d-models/m142-himars-free-model-9335f45a54e74ffea9301acf17615630, CC BY 4.0); removed floating missile prop, split Hull/Turret/Gun/Muzzle and 6 Wheel_* nodes, decimated LOD0/LOD1, baked COLOR_0 for Aegis Protocol.",
    )


# ---------------------------------------------------------------------------
# 5. Iskander-M 8x8 TEL -> ballistic_launcher
# ---------------------------------------------------------------------------
def build_iskander():
    # Cab faces -X in raw -> rotate +90 deg Z so cab faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "iskander" / "model.glb", rot_z_deg=90.0)
    normalize_scale_and_ground(meshes, target_len_y=12.70)

    hull_parts, wheel_axles = [], []
    for o in meshes:
        nlow = o.name.lower()
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        if nlow.startswith("tube_1"):
            assign_single_mat(o, "Rubber")
            wheel_axles.append(o)
        elif "loft" in nlow or "cap_1_mat" in nlow or "cap_2_mat" in nlow:
            # The raised 9M723 ballistic missile body!
            assign_single_mat(o, "Paint_GreyGreen")
            hull_parts.append(o)
        elif "m_0135" in mname or "material" == mname:
            assign_single_mat(o, "Steel_Dark")
            hull_parts.append(o)
        elif "material_4" in mname:
            assign_single_mat(o, "Window")
            hull_parts.append(o)
        elif "sadam" in mname:
            assign_single_mat(o, "Lamp")
            hull_parts.append(o)
        elif "mat.5" in mname:
            assign_single_mat(o, "Steel_Dark")
            hull_parts.append(o)
        else:
            assign_single_mat(o, "Paint_Green")
            hull_parts.append(o)

    hull = join_objects(hull_parts, "Hull")
    decimate_obj(hull, 11000, merge_thresh=0.001)

    # Split 4 axles into 8 separate Wheel_* nodes
    wheel_axles.sort(key=lambda o: world_aabb([o])[2])  # sort front (-Y) to rear (+Y)
    wheel_objs = []
    for idx, axle in enumerate(wheel_axles):
        l_o, r_o = split_mesh_by_predicate(
            axle, lambda c, p: c.x < 0.0, f"Wheel_{idx+1}L", f"Wheel_{idx+1}R"
        )
        for wo in (l_o, r_o):
            if wo is None:
                continue
            decimate_obj(wo, 900, merge_thresh=0.0015)
            wx0, wx1, wy0, wy1, wz0, wz1 = world_aabb([wo])
            repivot_object(wo, Vector(((wx0 + wx1) * 0.5, (wy0 + wy1) * 0.5, (wz0 + wz1) * 0.5)))
            parent_keep_world(wo, hull)
            wheel_objs.append(wo)

    return finalize_and_export(
        "ballistic_launcher",
        "ballistic_launcher_hq.glb",
        "ballistic_launcher_lod1.glb",
        0.44,
        "Derived from 'ISKANDER' by dofash_76 (https://sketchfab.com/3d-models/iskander-244b511ee2ca4f3794d118b872ee229c, CC BY 4.0); normalized to 12.7m 8x8 TEL with 8 Wheel_* nodes, VehicleMaterials slots, decimated LOD0/LOD1 and baked COLOR_0 for Aegis Protocol.",
    )


# ---------------------------------------------------------------------------
# 6. Patriot MAN 8x8 -> sam_launcher
# ---------------------------------------------------------------------------
def build_patriot():
    # Drop display missile on stand beside truck, flame FX, and distant stray clutter
    def drop_extras(o):
        pname = o.parent.name.lower() if o.parent else ""
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        if "msl_show" in pname or "stand_" in pname or "fx_flame" in mname or "stand_paint" in mname:
            return True
        return False

    # Cab faces +Y in raw -> rotate 180 deg Z so cab faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "patriot" / "model.glb", rot_z_deg=180.0, drop_pred=drop_extras)
    # Trim any stray vertices outside main truck bounds before scaling (body_clutter_4 had stray pieces)
    cleaned = []
    for o in meshes:
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        if ox0 < -2.4 or ox1 > 2.4 or oy0 < -7.5 or oy1 > 7.8:
            # Keep only polygons inside truck envelope
            in_o, _ = split_mesh_by_predicate(
                o,
                lambda c, p: -2.2 <= c.x <= 2.2 and -6.2 <= c.y <= 7.2 and c.z >= -0.05,
                o.name,
                o.name + "_drop",
            )
            if _ is not None:
                bpy.data.objects.remove(_, do_unlink=True)
            if in_o is not None:
                cleaned.append(in_o)
        else:
            cleaned.append(o)

    normalize_scale_and_ground(cleaned, target_len_y=10.20)

    hull_parts, turret_parts, gun_parts = [], [], []
    for o in cleaned:
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        if "glass" in mname:
            assign_single_mat(o, "Window")
            hull_parts.append(o)
        elif "pt_w" in mname:
            # Chassis + wheels: split lower tire region as Rubber, upper frame as Steel_Dark
            w_o, f_o = split_mesh_by_predicate(o, lambda c, p: c.z < 0.82 and abs(c.x) > 0.68, o.name + "_w", o.name + "_f")
            if w_o:
                assign_single_mat(w_o, "Rubber")
                hull_parts.append(w_o)
            if f_o:
                assign_single_mat(f_o, "Steel_Dark")
                hull_parts.append(f_o)
        elif "pc2_white" in mname or "pc2_nose" in mname:
            assign_single_mat(o, "Rocket_White")
            gun_parts.append(o)
        elif "pc2_red" in mname:
            assign_single_mat(o, "Lamp_Red")
            gun_parts.append(o)
        elif "pc2_dark" in mname:
            assign_single_mat(o, "Steel_Dark")
            gun_parts.append(o)
        elif "pt_b" in mname:
            # 4-cell PAC-2 canister launcher pack!
            assign_single_mat(o, "Paint_Tan")
            gun_parts.append(o)
        elif "pt_c" in mname and oz0 > 1.95 and oy0 > -1.2:
            assign_single_mat(o, "Steel_Dark")
            gun_parts.append(o)
        elif oz0 > 1.20 and oz1 < 2.35 and oy0 > -0.2 and oy1 < 2.6 and abs(ox0) < 0.8 and abs(ox1) < 0.8:
            assign_single_mat(o, "Steel_Dark")
            turret_parts.append(o)
        elif "pt_c" in mname:
            assign_single_mat(o, "Steel_Dark")
            hull_parts.append(o)
        else:
            assign_single_mat(o, "Paint_Tan")
            hull_parts.append(o)

    hull = join_objects(hull_parts, "Hull")
    turret = join_objects(turret_parts, "Turret")
    gun = join_objects(gun_parts, "Gun")

    if turret is None:
        turret = bpy.data.objects.new("Turret", bpy.data.meshes.new("Turret_Mesh"))
        bpy.context.collection.objects.link(turret)
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=0.8)
        bm.to_mesh(turret.data)
        bm.free()
        assign_single_mat(turret, "Steel_Dark")
        gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
        turret.location = Vector(((gx0 + gx1) * 0.5, (gy0 + gy1) * 0.5, gz0 - 0.15))

    decimate_obj(hull, 21000, merge_thresh=0.0015)
    decimate_obj(turret, 1800, merge_thresh=0.0012)
    decimate_obj(gun, 11000, merge_thresh=0.0015)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    turret_piv = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, tz0 + 0.05))
    # Elevate Patriot 4-cell launcher pack 36 deg upward directly on mesh vertices (immune to QUATERNION rotation_mode!)
    gun_piv = Vector(((gx0 + gx1) * 0.5, gy1 - 0.55, gz0 + 0.15))
    repivot_object(turret, turret_piv)
    repivot_object(gun, gun_piv)
    elev_mat = Matrix.Rotation(math.radians(-36.0), 4, "X")
    for v in gun.data.vertices:
        v.co = elev_mat @ v.co
    gun.data.update()

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_pt = Vector(((gx0 + gx1) * 0.5, gy0 - 0.08, gz1 - 0.25))
    parent_keep_world(gun, turret)
    add_empty("Muzzle", muzzle_pt, gun)

    return finalize_and_export(
        "sam_launcher",
        "sam_launcher_hq.glb",
        "sam_launcher_lod1.glb",
        0.44,
        "Derived from 'Patriot Launcher (MAN 8x8) with PAC-2 Missiles' by xFORTUNAx (https://sketchfab.com/3d-models/patriot-launcher-man-8x8-with-pac-2-missiles-c02eb6f436074d62a6d24ac8dc79f04b, CC BY 4.0); removed standalone display missile/cradle, split Hull/Turret/Gun/Muzzle, elevated launcher canisters 32 deg, decimated LOD0/LOD1, baked COLOR_0 for Aegis Protocol.",
    )


# ---------------------------------------------------------------------------
# 7. Pantsir-S1 8x8 KamAZ -> aa_vehicle
# ---------------------------------------------------------------------------
def build_pantsir():
    # Cab faces +Y in raw -> rotate 180 deg Z so cab faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "pantsir" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=10.80)
    # NOTE: Pantsir SketchUp armor walls & cab doors are zero-thickness double-sided face pairs!
    # NEVER run remove_doubles on Object_10 / Object_14 or Blender deletes both faces of every flat wall!

    hull_parts, wheel_raw, module_parts = [], [], []
    for o in meshes:
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        tris = count_tris(o)
        # 8 wheels sit at z in [0, 1.45] with tris=4776 (single) or 9552 (axle pair)
        if oz0 < 0.08 and oz1 < 1.55 and tris >= 4000 and (oy1 - oy0) < 1.8:
            assign_single_mat(o, "Rubber")
            wheel_raw.append(o)
        elif oz1 > 4.20:
            # Object_13: Pantsir turret + twin 6-tube SAM pods + twin 30mm guns + top search radar!
            module_parts.append(o)
        elif oz0 > 1.35 and oy0 < -3.8 and (oy1 - oy0) < 1.6:
            # Cab front (Object_14, 2952 tris): split windshield as Window, keep outward normals clean
            w_o, c_o = split_mesh_by_predicate(
                o, lambda c, p: 2.05 < c.z < 2.75 and c.y < -4.4, o.name + "_win", o.name + "_cab"
            )
            for part_o, mname in ((w_o, "Window"), (c_o, "Paint_Olive")):
                if part_o is None:
                    continue
                assign_single_mat(part_o, mname)
                hull_parts.append(part_o)
        elif oz0 > 1.25 and tris == 4776 and (oy1 - oy0) < 1.2:
            # Spare tire mounted behind cab (Object_3): rubber, budget to 550 tris
            assign_single_mat(o, "Rubber")
            decimate_obj(o, 550, merge_thresh=0.014)
            hull_parts.append(o)
        elif oz1 < 1.20:
            # Underbody axle differentials (Object_2, 9, 11): budget tightly to 280 tris each
            assign_single_mat(o, "Steel_Dark")
            decimate_obj(o, 280, merge_thresh=0.014)
            hull_parts.append(o)
        elif tris > 15000:
            # Main KamAZ 8x8 armored cab & combat shelter (Object_10, 24766 tris):
            # Split large flat armor walls (area > 0.06) from small details so DECIMATE never collapses walls.
            assign_single_mat(o, "Paint_Olive")
            walls_o, detail_o = split_mesh_by_predicate(
                o, lambda c, p: p.area > 0.06, o.name + "_walls", o.name + "_det"
            )
            if walls_o is not None:
                hull_parts.append(walls_o)
            if detail_o is not None:
                decimate_obj(detail_o, 7000, merge_thresh=0.006)
                if count_tris(detail_o) > 8000:
                    decimate_obj(detail_o, 7000, merge_thresh=0.014)
                hull_parts.append(detail_o)
        else:
            # Chassis rails & supports (Object_8, 4248 tris): weld tiny rail segments cleanly
            assign_single_mat(o, "Steel_Dark")
            decimate_obj(o, 1400, merge_thresh=0.012)
            hull_parts.append(o)

    # Split Pantsir combat module into:
    # - AaRadarBar (top search radar wedge above z > 3.92)
    # - Gun (twin outer SAM pods & 30mm autocannons: |x| > 0.72 and z > 2.25)
    # - Turret (central combat module & tracking radar)
    mod_joined = join_objects(module_parts, "PantsirModuleTmp")
    radar_bar, rest_mod = split_mesh_by_predicate(
        mod_joined, lambda c, p: c.z > 3.92 and c.y > 0.0, "AaRadarBar", "ModLower"
    )
    if radar_bar is not None:
        assign_single_mat(radar_bar, "Radar")

    gun, turret = split_mesh_by_predicate(
        rest_mod,
        lambda c, p: (abs(c.x) > 0.72 and c.z > 2.20 and c.y > -0.8) or (c.z > 2.45 and c.y < -1.2),
        "Gun",
        "Turret",
    )
    if gun is not None:
        assign_single_mat(gun, "Gun_Metal")
    if turret is not None:
        assign_single_mat(turret, "Paint_Olive")

    # Separate 8 wheels cleanly
    wheel_objs = []
    # Separate front single wheels and axle pairs
    single_wheels = []
    for wo in wheel_raw:
        wx0, wx1, wy0, wy1, wz0, wz1 = world_aabb([wo])
        if wx0 < -0.5 and wx1 > 0.5:
            l_o, r_o = split_mesh_by_predicate(wo, lambda c, p: c.x < 0.0, wo.name + "_L", wo.name + "_R")
            if l_o:
                single_wheels.append(l_o)
            if r_o:
                single_wheels.append(r_o)
        else:
            single_wheels.append(wo)

    single_wheels.sort(key=lambda o: (round(world_aabb([o])[2], 1), world_aabb([o])[0]))
    for i, wo in enumerate(single_wheels):
        side = "L" if (world_aabb([wo])[0] + world_aabb([wo])[1]) < 0.0 else "R"
        wo.name = f"Wheel_{(i // 2) + 1}{side}"
        wo.data.name = wo.name + "_Mesh"
        decimate_obj(wo, 700, merge_thresh=0.004)
        wx0, wx1, wy0, wy1, wz0, wz1 = world_aabb([wo])
        repivot_object(wo, Vector(((wx0 + wx1) * 0.5, (wy0 + wy1) * 0.5, (wz0 + wz1) * 0.5)))
        wheel_objs.append(wo)

    # Decimate robustly: if first pass leaves >target (disconnected shells), retry with larger merge
    def cap_tris(o, limit):
        if o is None:
            return
        decimate_obj(o, limit, merge_thresh=0.002)
        if count_tris(o) > limit:
            decimate_obj(o, limit, merge_thresh=0.01)
        if count_tris(o) > limit:
            # Planar or hard collapse directly to ratio
            mod = o.modifiers.new(name="HardDec", type="DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = max(0.05, float(limit) / float(max(count_tris(o), 1)))
            mod.use_collapse_triangulate = True
            bpy.ops.object.select_all(action="DESELECT")
            o.select_set(True)
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.modifier_apply(modifier=mod.name)

    for wo in wheel_objs:
        decimate_obj(wo, 650, merge_thresh=0.022)
        if count_tris(wo) > 850:
            decimate_obj(wo, 650, merge_thresh=0.040)
        fix_outward_normals(wo)
        orient_faces_outward_raycast(wo)
    hull = join_objects(hull_parts, "Hull")
    print("PANTSIR PARTS:", [(o.name, count_tris(o)) for o in bpy.data.objects if o.type == "MESH"])
    if count_tris(hull) > 25000:
        decimate_obj(hull, 24000, merge_thresh=0.001)
    orient_faces_outward_raycast(hull)
    # Keep turret, gun, and radar_bar crisp with strictly outward normals!
    if turret is not None:
        if count_tris(turret) > 2600:
            decimate_obj(turret, 2600, merge_thresh=0.001)
        orient_faces_outward_raycast(turret)
    if gun is not None:
        if count_tris(gun) > 2200:
            decimate_obj(gun, 2200, merge_thresh=0.001)
        orient_faces_outward_raycast(gun)
    if radar_bar is not None:
        if count_tris(radar_bar) > 1000:
            decimate_obj(radar_bar, 1000, merge_thresh=0.001)
        orient_faces_outward_raycast(radar_bar)

    for w in wheel_objs:
        parent_keep_world(w, hull)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    turret_piv = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, tz0 + 0.05))
    gun_piv = Vector(((gx0 + gx1) * 0.5, (gy0 + gy1) * 0.5, (gz0 + gz1) * 0.5))
    muzzle_pt = Vector(((gx0 + gx1) * 0.5, gy0 - 0.12, (gz0 + gz1) * 0.5 + 0.10))

    repivot_object(turret, turret_piv)
    repivot_object(gun, gun_piv)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", muzzle_pt, gun)
    if radar_bar is not None:
        rx0, rx1, ry0, ry1, rz0, rz1 = world_aabb([radar_bar])
        repivot_object(radar_bar, Vector(((rx0 + rx1) * 0.5, (ry0 + ry1) * 0.5, rz0)))
        parent_keep_world(radar_bar, turret)

    return finalize_and_export(
        "aa_vehicle",
        "aa_vehicle_turret_hq.glb",
        "aa_vehicle_turret_lod1.glb",
        0.42,
        "Derived from 'Pantsir-S1' by SanderWolf (https://sketchfab.com/3d-models/pantsir-s1-3cb67b0bae10418190e7ce32142231e4, CC BY 4.0); split Hull/Turret/Gun/Muzzle/AaRadarBar and 8 Wheel_* nodes, oriented all exterior normals outward, assigned VehicleMaterials slots, decimated LOD0/LOD1, baked COLOR_0 for Aegis Protocol.",
        no_weld_lod1=True,
    )


# ---------------------------------------------------------------------------
# 8. GAZ-2975 Tigr-M -> recon_ru
# ---------------------------------------------------------------------------
def build_tigr():
    meshes = import_clean(SKETCHFAB_DIR / "tigr" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=5.70)

    joined = join_objects(meshes, "TigrRaw")
    x0, x1, y0, y1, z0, z1 = world_aabb([joined])

    # Separate 4 wheels cleanly: polygons near the 4 wheel wells (z < 0.98, |x| > 0.72, near front/rear axles)
    def is_wheel(c, p):
        in_x = abs(c.x) > 0.70
        in_z = c.z < 1.02
        in_front = -2.25 < c.y < -0.95
        in_rear = 0.85 < c.y < 2.25
        return in_x and in_z and (in_front or in_rear)

    wheels_all, hull = split_mesh_by_predicate(joined, is_wheel, "WheelsTmp", "Hull")
    assign_single_mat(hull, "Paint_Olive")

    # Re-assign windshield & side windows + dark bumper/grill on Hull by position
    win_mat = get_mat("Window")
    steel_mat = get_mat("Steel_Dark")
    lamp_mat = get_mat("Lamp")
    hull.data.materials.append(win_mat)   # idx 1
    hull.data.materials.append(steel_mat) # idx 2
    hull.data.materials.append(lamp_mat)  # idx 3
    for p in hull.data.polygons:
        c = p.center
        # Sloped windshield in front of cab
        if abs(c.x) < 0.88 and -1.05 < c.y < -0.35 and 1.55 < c.z < 2.18 and p.normal.y < -0.35:
            p.material_index = 1
        # Front bullbar & grill
        elif c.y < -2.42 and c.z < 1.55:
            p.material_index = 2
        # Front headlights
        elif abs(c.x) > 0.52 and abs(c.x) < 0.86 and c.y < -2.35 and 0.88 < c.z < 1.18:
            p.material_index = 3

    wheel_objs = []
    if wheels_all is not None:
        assign_single_mat(wheels_all, "Rubber")
        buckets = {"Wheel_FL": [], "Wheel_FR": [], "Wheel_RL": [], "Wheel_RR": []}
        for p in wheels_all.data.polygons:
            c = p.center
            key = f"Wheel_{'F' if c.y < 0.0 else 'R'}{'L' if c.x < 0.0 else 'R'}"
            buckets[key].append(p.index)
        for wname, idxs in buckets.items():
            if not idxs:
                continue
            dup = wheels_all.copy()
            dup.data = wheels_all.data.copy()
            dup.name = wname
            dup.data.name = wname + "_Mesh"
            bpy.context.collection.objects.link(dup)
            bm = bmesh.new()
            bm.from_mesh(dup.data)
            bm.faces.ensure_lookup_table()
            keep = set(idxs)
            bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
            bm.to_mesh(dup.data)
            bm.free()
            dup.data.update()
            decimate_obj(dup, 1100, merge_thresh=0.0015)
            wx0, wx1, wy0, wy1, wz0, wz1 = world_aabb([dup])
            repivot_object(dup, Vector(((wx0 + wx1) * 0.5, (wy0 + wy1) * 0.5, (wz0 + wz1) * 0.5)))
            parent_keep_world(dup, hull)
            wheel_objs.append(dup)
        bpy.data.objects.remove(wheels_all, do_unlink=True)

    # Mount authentic compact Russian roof turret ring + Kord 12.7mm HMG on top of Tigr-M roof hatch
    roof_z = z1 - 0.04
    turret_piv = Vector((0.0, 0.20, roof_z))
    bm_t = bmesh.new()
    # Turret ring & armored gun shield
    bmesh.ops.create_cone(
        bm_t, cap_ends=True, cap_tris=False, segments=20, radius1=0.46, radius2=0.44, depth=0.14,
        matrix=Matrix.Translation((0.0, 0.0, 0.07))
    )
    bmesh.ops.create_cube(
        bm_t, size=1.0,
        matrix=Matrix.Translation((0.0, -0.34, 0.34)) @ Matrix.Diagonal((0.56, 0.05, 0.38, 1.0))
    )
    bmesh.ops.create_cube(
        bm_t, size=1.0,
        matrix=Matrix.Translation((-0.30, -0.18, 0.32)) @ Matrix.Rotation(math.radians(-24), 4, "Z") @ Matrix.Diagonal((0.04, 0.34, 0.34, 1.0))
    )
    bmesh.ops.create_cube(
        bm_t, size=1.0,
        matrix=Matrix.Translation((0.30, -0.18, 0.32)) @ Matrix.Rotation(math.radians(24), 4, "Z") @ Matrix.Diagonal((0.04, 0.34, 0.34, 1.0))
    )
    t_mesh = bpy.data.meshes.new("Turret_Mesh")
    bm_t.to_mesh(t_mesh)
    bm_t.free()
    turret = bpy.data.objects.new("Turret", t_mesh)
    bpy.context.collection.objects.link(turret)
    turret.matrix_world = Matrix.Translation(turret_piv)
    assign_single_mat(turret, "Paint_Olive")

    # Kord 12.7mm HMG receiver + barrel + ammo box
    gun_piv = turret_piv + Vector((0.0, -0.18, 0.36))
    bm_g = bmesh.new()
    # Receiver
    bmesh.ops.create_cube(
        bm_g, size=1.0,
        matrix=Matrix.Translation((0.0, -0.15, 0.0)) @ Matrix.Diagonal((0.12, 0.62, 0.14, 1.0))
    )
    # Barrel extending along -Y (glTF +Z)
    bmesh.ops.create_cone(
        bm_g, cap_ends=True, cap_tris=False, segments=12, radius1=0.028, radius2=0.024, depth=1.05,
        matrix=Matrix.Translation((0.0, -0.92, 0.01)) @ Matrix.Rotation(math.radians(90), 4, "X")
    )
    # Muzzle brake
    bmesh.ops.create_cone(
        bm_g, cap_ends=True, cap_tris=False, segments=12, radius1=0.040, radius2=0.038, depth=0.14,
        matrix=Matrix.Translation((0.0, -1.48, 0.01)) @ Matrix.Rotation(math.radians(90), 4, "X")
    )
    # Ammo box on side
    bmesh.ops.create_cube(
        bm_g, size=1.0,
        matrix=Matrix.Translation((0.16, -0.18, -0.04)) @ Matrix.Diagonal((0.16, 0.24, 0.18, 1.0))
    )
    g_mesh = bpy.data.meshes.new("Gun_Mesh")
    bm_g.to_mesh(g_mesh)
    bm_g.free()
    gun = bpy.data.objects.new("Gun", g_mesh)
    bpy.context.collection.objects.link(gun)
    gun.matrix_world = Matrix.Translation(gun_piv)
    assign_single_mat(gun, "Gun_Metal")

    parent_keep_world(gun, turret)
    add_empty("Muzzle", gun_piv + Vector((0.0, -1.56, 0.01)), gun)

    decimate_obj(hull, 15000, merge_thresh=0.001)

    return finalize_and_export(
        "recon_ru",
        "recon_ru_turret_hq.glb",
        "recon_ru_turret_lod1.glb",
        0.44,
        "Derived from 'GAZ-2975 Tigr' by maxwikdahl (https://sketchfab.com/3d-models/gaz-2975-tigr-3822ce58f7534f4fa1c032d750ac0246, CC BY 4.0); separated 4 Wheel_* nodes, added Russian roof turret ring & Kord 12.7mm HMG (Turret/Gun/Muzzle), assigned VehicleMaterials slots, decimated LOD0/LOD1, baked COLOR_0 for Aegis Protocol.",
    )


BUILDERS = {
    "ifv_ru": build_ifv_ru,
    "ifv": build_ifv_bradley,
    "tos1a": build_tos1a,
    "rocket_artillery": build_himars,
    "ballistic_launcher": build_iskander,
    "sam_launcher": build_patriot,
    "aa_vehicle": build_pantsir,
    "recon_ru": build_tigr,
}


def main():
    only = None
    if "--" in sys.argv:
        extra = sys.argv[sys.argv.index("--") + 1 :]
        if "--only" in extra:
            idx = extra.index("--only")
            if idx + 1 < len(extra):
                only = set(extra[idx + 1].split(","))

    results = {}
    for role, fn in BUILDERS.items():
        if only is not None and role not in only:
            continue
        results[role] = fn()

    out_json = Path("/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/vehicles_meta.json")
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
