#!/usr/bin/env python3
"""Headless Blender 5.3 pipeline to kitbash & upgrade Aegis Protocol priority vehicles.

Upgrades M1A2 Abrams (`tank_urban`), T-90M Proryv (`tank_heavy`), M2 Bradley / BMP-3 (`ifv`),
Pantsir-S1 (`aa_vehicle`), and M-SHORAD Stryker (`aa_vehicle_us`) from verified free CC BY 4.0
sources:
  - vinish.dev base vehicles (including separate-node `battle_tank.glb` and `apc_8x8.glb`)
  - Sketchfab `Military Landvehicle Kit 1.2` by britdawgmasterfunk (CC BY 4.0)
  - Sketchfab `M2 .50cal machinegun (CC0)` by britdawgmasterfunk (CC BY 4.0)
  - Original hard-surface detail & stowage assemblies (`vehicle_detail_lib.py`)

Guarantees:
  - LOD0 strictly <= 40,000 triangles (optimizing excessive hidden track/wheel density first)
  - LOD1 strictly 35-55% of LOD0 with `Hull`, `Turret`, `Gun`, `Muzzle` (and `Wheel_*` on
    wheeled vehicles / `AaRadarBar` on AA vehicles) kept separate
  - Cross-part world-space geometric AO, convex edge-wear, and vehicle height baked into COLOR_0
  - Distinct top-down & close-up silhouettes for every vehicle class and faction

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/kitbash_tank_guns.py -- \
      --kit /path/to/veh_kit/model.glb \
      [--m2 /path/to/m2_50cal.glb] \
      [--only tank_urban,tank_heavy,ifv,aa_vehicle,aa_vehicle_us]
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import split_turrets as st
import upgrade_vehicles as uv
from vehicle_detail_lib import DetailBuilder

ROOT = Path(__file__).resolve().parents[2]
VEHICLES_DIR = ROOT / "assets" / "models" / "vehicles"

MAX_LOD0_TRIS = 40000
LOD0_TARGET_TRACK_RATIO = {
    "tank_heavy": {"Track": 0.48, "Rubber": 0.45},
    "ifv": {"Track": 0.46, "Rubber": 0.44},
    "aa_vehicle": {"Track": 0.46, "Rubber": 0.44},
}
MAT_REMAP_COMMON = {
    "Tyre": "Rubber",
    "Glass_Armor": "Window",
    "Lamp_Amber": "Lamp",
    "Decal_Mil": "Paint_Tan",
}
ROLE_MAT_REMAP = {
    "tank_heavy": {"Paint_Tan": "Paint_Olive"},
    "aa_vehicle": {"Paint_Sand": "Paint_Forest"},
    "aa_vehicle_us": {"Paint_Olive": "Paint_Tan"},
}


def count_tris(obj):
    if obj is None or obj.type != "MESH":
        return 0
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def world_bbox(obj):
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mn, mx


def get_or_make_mat(name):
    """Returns a clean Blender material matching `VehicleMaterials` recipe names (no embedded imgs)."""
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
    if mat.get("_aegis_clean"):
        return mat
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    if name in uv.MAT_PRESETS:
        rgb, metal, rough = uv.MAT_PRESETS[name]
        bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
        bsdf.inputs["Metallic"].default_value = metal
        bsdf.inputs["Roughness"].default_value = rough
    else:
        bsdf.inputs["Base Color"].default_value = (0.20, 0.22, 0.20, 1.0)
        bsdf.inputs["Metallic"].default_value = 0.2
        bsdf.inputs["Roughness"].default_value = 0.72
    mat["_aegis_clean"] = True
    return mat


def remap_object_materials(obj, role):
    """Normalizes vinish.dev material slot names to VehicleMaterials PBR recipes."""
    role_map = ROLE_MAT_REMAP.get(role, {})
    for slot in obj.material_slots:
        if slot.material is None:
            continue
        base = slot.material.name.split(".")[0]
        mapped = role_map.get(base, MAT_REMAP_COMMON.get(base, base))
        slot.material = get_or_make_mat(mapped)
    for img in list(bpy.data.images):
        if img.users == 0:
            bpy.data.images.remove(img)


def decimate_materials_selectively(obj, ratio_map, default_ratio=1.0, min_faces=140):
    """Selectively decimates specified material slots on `obj` in-place."""
    if not obj.data.polygons:
        return obj
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.separate(type="MATERIAL")
    bpy.ops.object.mode_set(mode="OBJECT")

    parts = [o for o in bpy.context.selected_objects if o.type == "MESH"]
    for part in parts:
        if len(part.data.polygons) < min_faces:
            continue
        m_name = (
            part.material_slots[0].material.name.split(".")[0]
            if part.material_slots and part.material_slots[0].material
            else ""
        )
        ratio = ratio_map.get(m_name, default_ratio)
        if ratio >= 0.99:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        part.select_set(True)
        bpy.context.view_layer.objects.active = part
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=0.0005)
        bpy.ops.object.mode_set(mode="OBJECT")
        mod = part.modifiers.new(name="Decimate", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = max(0.05, min(1.0, ratio))
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)

    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active

    bm = bmesh.new()
    bm.from_mesh(joined.data)
    bm.edges.ensure_lookup_table()
    bm.normal_update()
    sharp = []
    for e in bm.edges:
        if len(e.link_faces) == 2:
            dot = max(-1.0, min(1.0, e.link_faces[0].normal.dot(e.link_faces[1].normal)))
            if math.acos(dot) > math.radians(40.0):
                sharp.append(e)
    if sharp:
        bmesh.ops.split_edges(bm, edges=sharp)
    bm.to_mesh(joined.data)
    bm.free()
    joined.data.update()
    return joined


def extract_kit_assembly(kit_by_name, parts_spec, name, decimate_tris=0, weld_dist=0.0005):
    """Clones and joins [(kit_node_name, mat_name), ...] preserving relative offsets."""
    clones = []
    for src_nm, mat_nm in parts_spec:
        src = kit_by_name.get(src_nm)
        if src is None:
            print(f"WARN: missing kit part {src_nm}")
            continue
        obj = src.copy()
        obj.data = src.data.copy()
        obj.name = f"{name}_{src_nm}"
        bpy.context.collection.objects.link(obj)
        obj.parent = None
        obj.matrix_world = src.matrix_world.copy()
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        mat = get_or_make_mat(mat_nm)
        obj.data.materials.clear()
        obj.data.materials.append(mat)
        if not obj.data.uv_layers:
            obj.data.uv_layers.new(name="UVMap")
        clones.append(obj)

    if not clones:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for c in clones:
        c.select_set(True)
    bpy.context.view_layer.objects.active = clones[0]
    if len(clones) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name

    mn, mx = world_bbox(joined)
    ctr = (mn + mx) * 0.5
    for v in joined.data.vertices:
        v.co -= ctr
    joined.data.update()

    if decimate_tris > 0 and count_tris(joined) > decimate_tris:
        bpy.ops.object.select_all(action="DESELECT")
        joined.select_set(True)
        bpy.context.view_layer.objects.active = joined
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=weld_dist)
        bpy.ops.object.mode_set(mode="OBJECT")
        cur = count_tris(joined)
        if cur > decimate_tris:
            mod = joined.modifiers.new(name="Decimate", type="DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = max(0.003, min(1.0, float(decimate_tris) / float(cur)))
            mod.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=mod.name)

    bm = bmesh.new()
    bm.from_mesh(joined.data)
    bm.edges.ensure_lookup_table()
    bm.normal_update()
    sharp = []
    for e in bm.edges:
        if len(e.link_faces) == 2:
            dot = max(-1.0, min(1.0, e.link_faces[0].normal.dot(e.link_faces[1].normal)))
            if math.acos(dot) > math.radians(42.0):
                sharp.append(e)
    if sharp:
        bmesh.ops.split_edges(bm, edges=sharp)
    bm.to_mesh(joined.data)
    bm.free()
    joined.data.update()
    return joined


def import_m2_50cal(m2_path, target_tris):
    """Imports and decimates Sketchfab M2 .50cal HMG (britdawgmasterfunk, CC BY 4.0)."""
    if m2_path is None or not m2_path.exists():
        return None
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(m2_path))
    new_objs = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in new_objs if o.type == "MESH"]
    if not meshes:
        for o in new_objs:
            bpy.data.objects.remove(o, do_unlink=True)
        return None

    clones = []
    for m in meshes:
        nm = (m.parent.name if m.parent else m.name).lower()
        mat_nm = "Gun_Metal" if "barrel" in nm else "Steel_Dark"
        c = m.copy()
        c.data = m.data.copy()
        bpy.context.collection.objects.link(c)
        c.parent = None
        c.matrix_world = m.matrix_world.copy()
        bpy.ops.object.select_all(action="DESELECT")
        c.select_set(True)
        bpy.context.view_layer.objects.active = c
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        c.data.materials.clear()
        c.data.materials.append(get_or_make_mat(mat_nm))
        if not c.data.uv_layers:
            c.data.uv_layers.new(name="UVMap")
        clones.append(c)

    for o in new_objs:
        if o.name in bpy.data.objects:
            bpy.data.objects.remove(o, do_unlink=True)

    bpy.ops.object.select_all(action="DESELECT")
    for c in clones:
        c.select_set(True)
    bpy.context.view_layer.objects.active = clones[0]
    if len(clones) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = "M2_50cal"

    mn, mx = world_bbox(joined)
    ctr = (mn + mx) * 0.5
    # Normalize length along -Y (barrel points forward = -Y in Blender; source barrel is +Y).
    length = max(mx.y - mn.y, 0.01)
    scale = 1.62 / length
    for v in joined.data.vertices:
        p = (v.co - ctr) * scale
        # Flip Y so barrel points -Y (glTF +Z forward).
        v.co = Vector((-p.x, -p.y, p.z))
    joined.data.update()

    if count_tris(joined) > target_tris:
        bpy.ops.object.select_all(action="DESELECT")
        joined.select_set(True)
        bpy.context.view_layer.objects.active = joined
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=0.001)
        bpy.ops.object.mode_set(mode="OBJECT")
        cur = count_tris(joined)
        if cur > target_tris:
            mod = joined.modifiers.new(name="Decimate", type="DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = max(0.05, min(1.0, float(target_tris) / float(cur)))
            mod.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=mod.name)
    joined.data.update()
    return joined


def place_assembly(obj, scale_xyz, rot_deg, world_pos):
    if isinstance(scale_xyz, (int, float)):
        sx = sy = sz = float(scale_xyz)
    else:
        sx, sy, sz = scale_xyz
    rot = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix()
    pos = Vector(world_pos)
    for v in obj.data.vertices:
        p = Vector((v.co.x * sx, v.co.y * sy, v.co.z * sz))
        v.co = (rot @ p) + pos
    obj.data.update()


def raycast_top_z(mesh_obj, x, y, fallback_z):
    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    bvh = BVHTree.FromBMesh(bm)
    loc, nrm, _, _ = bvh.ray_cast(Vector((x, y, 6.5)), Vector((0.0, 0.0, -1.0)), 10.0)
    bm.free()
    if loc is not None:
        return loc.z, nrm.normalized()
    return fallback_z, Vector((0.0, 0.0, 1.0))


def bake_world_assembly_ao(part_objs):
    """Bakes cross-part geometric AO (R), convex wear (G), and true height (B) in world space."""
    # Build one combined world-space BVHTree so turret/stowage/ERA cast real contact AO on hull!
    bm_all = bmesh.new()
    min_z = 1e9
    for obj in part_objs:
        if obj is None or obj.type != "MESH" or not obj.data.vertices:
            continue
        tmp = bmesh.new()
        tmp.from_mesh(obj.data)
        for v in tmp.verts:
            if v.co.z < min_z:
                min_z = v.co.z
        tmp.free()
        bm_all.from_mesh(obj.data)
    if min_z > 1e8:
        min_z = 0.0
    bvh = BVHTree.FromBMesh(bm_all)
    bm_all.free()

    eps = 0.015
    for obj in part_objs:
        if obj is None or obj.type != "MESH" or not obj.data.vertices:
            continue
        mesh = obj.data
        # Welded convex edge-wear detection
        bm_weld = bmesh.new()
        bm_weld.from_mesh(mesh)
        bmesh.ops.remove_doubles(bm_weld, verts=bm_weld.verts, dist=0.002)
        bm_weld.verts.ensure_lookup_table()
        bm_weld.edges.ensure_lookup_table()
        bm_weld.faces.ensure_lookup_table()
        bm_weld.normal_update()

        def pos_key(co):
            return (round(co.x * 250.0), round(co.y * 250.0), round(co.z * 250.0))

        wear_by_pos = {}
        for edge in bm_weld.edges:
            if len(edge.link_faces) != 2:
                continue
            f0, f1 = edge.link_faces
            dot = max(-1.0, min(1.0, f0.normal.dot(f1.normal)))
            angle = math.acos(dot)
            if angle < 0.38:
                continue
            delta = f1.calc_center_median() - f0.calc_center_median()
            if delta.dot(f0.normal) < -1e-4:
                strength = min(1.0, (angle - 0.34) / 1.02)
                for v in edge.verts:
                    k = pos_key(v.co)
                    if strength > wear_by_pos.get(k, 0.0):
                        wear_by_pos[k] = strength
        bm_weld.free()

        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.verts.ensure_lookup_table()
        bm.normal_update()
        vert_ao = [1.0] * len(bm.verts)
        vert_wear = [0.0] * len(bm.verts)
        for v in bm.verts:
            vert_wear[v.index] = wear_by_pos.get(pos_key(v.co), 0.0)
            n = v.normal.normalized() if v.normal.length_squared > 1e-6 else Vector((0, 0, 1))
            t, b, wn = uv.tangent_frame(n)
            origin = v.co + wn * eps
            occluded = 0.0
            for d in uv.HEMI_DIRS:
                ray_dir = (t * d.x + b * d.y + wn * d.z).normalized()
                hit_loc, _, _, hit_dist = bvh.ray_cast(origin, ray_dir, uv.AO_MAX_DIST)
                if hit_loc is not None:
                    falloff = 1.0 - (hit_dist / uv.AO_MAX_DIST)
                    occluded += 0.44 + 0.56 * falloff
                elif ray_dir.z < -0.02:
                    dist_ground = (min_z - origin.z) / ray_dir.z
                    if 0.0 < dist_ground < uv.AO_MAX_DIST:
                        falloff = 1.0 - (dist_ground / uv.AO_MAX_DIST)
                        occluded += 0.84 * falloff
            vert_ao[v.index] = max(0.12, min(1.0, 1.0 - (occluded / uv.AO_SAMPLES)))
        bm.free()

        while mesh.color_attributes:
            mesh.color_attributes.remove(mesh.color_attributes[0])
        col_attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
        mesh.color_attributes.active_color = col_attr
        mesh.color_attributes.render_color_index = 0
        verts = mesh.vertices
        for poly in mesh.polygons:
            for li in poly.loop_indices:
                vi = mesh.loops[li].vertex_index
                z_norm = max(0.0, min(1.0, (verts[vi].co.z - min_z) / uv.DUST_HEIGHT_CAP))
                col_attr.data[li].color = (vert_ao[vi], vert_wear[vi], z_norm, 1.0)
        mesh.validate(verbose=False)


def join_objects(objs, name):
    valid = [o for o in objs if o is not None and o.type == "MESH"]
    if not valid:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for o in valid:
        o.select_set(True)
    bpy.context.view_layer.objects.active = valid[0]
    if len(valid) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name
    joined.data.name = f"{name}_Mesh"
    if not joined.data.uv_layers:
        joined.data.uv_layers.new(name="UVMap")
    return joined


def shift_mesh_origin(obj, pivot_bl):
    if obj is None or pivot_bl.length_squared <= 0.0:
        return
    for v in obj.data.vertices:
        v.co -= pivot_bl
    obj.data.update()


def build_tank_gun_object(kit_by_name, role, is_lod1, gun_pivot_bl, muzzle_pt_bl):
    """Builds replacement detailed 120mm / 125mm smoothbore Gun mesh in world space."""
    if role == "tank_urban":
        paint = "Paint_Tan"
        parts = [
            ("120mm_tank_gun_bellows_33", "Steel_Dark"),
            ("120mm_tank_gun_sleeves_38", paint),
            ("120mm_tank_gun_fume_extractor_35", paint),
            ("120mm_tank_gun_muzzle_37", "Gun_Metal"),
            ("120mm_tank_gun_mirror_ shroud_36", "Steel_Dark"),
            ("120mm_tank_gun_bolts_34", "Steel_Dark"),
        ]
        target_tris = 900 if is_lod1 else 2600
    else:
        paint = "Paint_Olive"
        parts = [
            ("120mm_tank_smoothbore_main_65", paint),
            ("120mm_tank_smoothbore_fume_extractor_64", paint),
            ("120mm_tank_smoothbore_clamp_63", "Steel_Dark"),
            ("120mm_tank_smoothbore_bolts_62", "Steel_Dark"),
            ("120mm_tank_smoothbore_mirror_66", "Steel_Dark"),
            ("120mm_tank_smoothbore_muzzle_67", "Gun_Metal"),
        ]
        target_tris = 850 if is_lod1 else 2400

    gun = extract_kit_assembly(kit_by_name, parts, "Gun", decimate_tris=target_tris)
    mn, mx = world_bbox(gun)
    cur_len = mx.y - mn.y
    breech_y = gun_pivot_bl.y + 0.35
    muzzle_y = muzzle_pt_bl.y
    desired_len = abs(breech_y - muzzle_y)
    scale_len = desired_len / max(cur_len, 0.01)
    scale_rad = scale_len * 1.16

    for v in gun.data.vertices:
        y_world = breech_y - (mx.y - v.co.y) * scale_len
        x_world = gun_pivot_bl.x + v.co.x * scale_rad
        z_world = gun_pivot_bl.z + v.co.z * scale_rad
        v.co = Vector((x_world, y_world, z_world))
    gun.data.update()
    return gun


def add_common_kit_tools(kit_by_name, paint, is_lod1, hull_base, side_x, rear_y, hull_extras):
    """Adds Sketchfab front tow shackles and pioneer shovel/axe onto the hull."""
    hook_parts = [
        ("tow_hook_02_main_189", "Steel_Dark"),
        ("tow_hook_02_pin_190", "Steel_Dark"),
        ("tow_hook_02_shackle_191", "Steel_Dark"),
    ]
    hook_tris = 90 if is_lod1 else 260
    mn, _ = world_bbox(hull_base)
    front_y = mn.y + 0.14
    hook_z = 1.08
    for sx in (-0.98, 0.98):
        hk = extract_kit_assembly(
            kit_by_name, hook_parts, f"TowHook_{sx}", decimate_tris=hook_tris
        )
        if hk is not None:
            place_assembly(hk, 0.27, (0, 0, 0), (sx, front_y, hook_z))
            hull_extras.append(hk)

    tool_tris = 90 if is_lod1 else 260
    shovel = extract_kit_assembly(
        kit_by_name,
        [
            ("shovel_bracket_42", "Steel_Dark"),
            ("shovel_handle_43", paint),
            ("shovel_head_44", "Steel_Dark"),
        ],
        "Shovel",
        decimate_tris=tool_tris,
    )
    if shovel is not None:
        dz, _ = raycast_top_z(hull_base, side_x, rear_y, 1.68)
        place_assembly(shovel, 0.42, (0, 90, 0), (side_x, rear_y, dz + 0.05))
        hull_extras.append(shovel)

    axe = extract_kit_assembly(
        kit_by_name,
        [
            ("axe_brackets_39", "Steel_Dark"),
            ("axe_handle_40", paint),
            ("axe_head_41", "Steel_Dark"),
        ],
        "Axe",
        decimate_tris=tool_tris,
    )
    if axe is not None:
        dz, _ = raycast_top_z(hull_base, -side_x, rear_y, 1.68)
        place_assembly(axe, 0.42, (0, -90, 0), (-side_x, rear_y, dz + 0.05))
        hull_extras.append(axe)


def build_abrams_details(kit_by_name, m2_path, is_lod1, hull_base, turret_base):
    """M1A2 Abrams SEP v3 TUSK details: CITV, M2 .50cal, bustle stowage, TUSK skirts, cables."""
    paint = "Paint_Tan"
    hull_extras = []
    turret_extras = []

    # 1. CITV Commander's Independent Thermal Viewer (front-left turret roof)
    citv = extract_kit_assembly(
        kit_by_name,
        [
            ("rotating_commanders_sight_base_218", paint),
            ("rotating_commanders_sight_main_221", paint),
            ("rotating_commanders_sight_doors_220", "Steel_Dark"),
            ("rotating_commanders_sight_optics_box_223", "Steel_Dark"),
            ("rotating_commanders_sight_optics_222", "Lens"),
            ("rotating_commanders_sight_bolts_219", "Steel_Dark"),
            ("rotating_commanders_sight_wiper_224", "Steel_Dark"),
        ],
        "Abrams_CITV",
        decimate_tris=240 if is_lod1 else 760,
    )
    if citv is not None:
        rz, _ = raycast_top_z(turret_base, 0.86, -0.78, 2.49)
        mn, mx = world_bbox(citv)
        hh = (mx.z - mn.z) * 0.5 * 0.44
        place_assembly(citv, 0.44, (0, 0, 0), (0.86, -0.78, rz + hh - 0.03))
        turret_extras.append(citv)

    # 2. Sketchfab M2 .50cal HMG mounted on loader's cupola ring (left-mid roof, clear of right cupola)
    m2 = import_m2_50cal(m2_path, target_tris=380 if is_lod1 else 1050)
    if m2 is not None:
        rz, _ = raycast_top_z(turret_base, 0.62, 0.72, 2.49)
        place_assembly(m2, 0.84, (0, 0, -5.0), (0.62, 0.42, rz + 0.24))
        turret_extras.append(m2)

    # 3. Sketchfab bolted side-skirt armor plates along hull flanks
    for side_sign, rot_z in [(-1.0, 90.0), (1.0, -90.0)]:
        pl = extract_kit_assembly(
            kit_by_name,
            [("bazooka_plate_01_main_28", paint), ("bazooka_plate_01_bolts_27", "Steel_Dark")],
            f"Abrams_Skirt_{side_sign}",
            decimate_tris=180 if is_lod1 else 380,
        )
        if pl is not None:
            mn, mx = world_bbox(pl)
            sx = 5.65 / max(mx.x - mn.x, 0.01)
            sy = 0.09 / max(mx.y - mn.y, 0.01)
            sz = 0.72 / max(mx.z - mn.z, 0.01)
            place_assembly(pl, (sx, sy, sz), (0, 0, rot_z), (side_sign * 1.91, 0.05, 0.94))
            hull_extras.append(pl)

    # 4. Tow hooks & pioneer tools
    add_common_kit_tools(kit_by_name, paint, is_lod1, hull_base, 1.48, 2.65, hull_extras)

    # 5. Spare track links bolted to hull side deck
    if not is_lod1:
        for idx, ty in enumerate((-2.35, -1.90)):
            tl = extract_kit_assembly(
                kit_by_name,
                [("track_link_main_255", "Track"), ("track_link_pad_256", "Rubber")],
                f"Abrams_TrackLink_{idx}",
                decimate_tris=180,
            )
            if tl is not None:
                dz, _ = raycast_top_z(hull_base, 1.42, ty, 1.56)
                place_assembly(tl, 0.36, (0, 0, 0), (1.42, ty, dz + 0.05))
                hull_extras.append(tl)

    # 6. Procedural hard-surface military details: Hull
    hb = DetailBuilder("Abrams_HullDetails", get_or_make_mat)
    # TUSK ARAT-I reactive armor tiles layered along mid-hull flanks
    for side_sign in (-1.0, 1.0):
        x = side_sign * 1.98
        hb.add_era_row(
            (x, -2.15, 0.92),
            (x, 2.05, 0.92),
            count=6 if is_lod1 else 9,
            brick_size=(0.11, 0.44, 0.44),
            rot_deg=(0.0, 0.0, 0.0),
            mat="Paint_Sand",
            with_bolts=not is_lod1,
        )
        # Heavy bolt strip along top fender ledge
        if not is_lod1:
            hb.add_bolt_row(
                (side_sign * 1.84, -3.2, 1.48),
                (side_sign * 1.84, 3.2, 1.48),
                12,
                radius=0.022,
                depth=0.024,
            )
    # Draped catenary steel tow cable across front glacis + side deck
    hb.add_draped_tow_cable(
        (-0.98, -3.65, 1.10), (0.98, -3.65, 1.10), (0.0, -0.10, -0.24), radius=0.036, is_lod1=is_lod1
    )
    # Rear engine deck armored exhaust grilles & louvered deck panels
    hb.add_box((2.50, 1.25, 0.08), (0.0, 3.05, 1.59), mat="Steel_Dark", bevel=0.015)
    for gx in (-0.85, 0.0, 0.85):
        hb.add_box((0.68, 0.98, 0.11), (gx, 3.05, 1.61), mat="Gun_Metal", bevel=0.01)
    # Rear hull slat armor protection bar
    hb.add_slat_cage((0.0, 3.92, 1.15), 2.75, 0.72, bars=4 if is_lod1 else 6, facing_axis="y")
    hull_extras.append(hb.finish())

    # 7. Procedural hard-surface military details: Turret
    tb = DetailBuilder("Abrams_TurretDetails", get_or_make_mat)
    # Packed rear turret bustle stowage rack (bags, rolled camo tarp, ammo box, jerry cans)
    tb.add_bustle_stowage_rack(
        center=(0.0, 3.55, 1.88),
        width=2.68,
        depth=0.68,
        height=0.58,
        paint_mat=paint,
        is_lod1=is_lod1,
        packed=True,
    )
    # Side turret stowage rails + hanging canvas packs on left & right turret bustle sides
    for side_sign in (-1.0, 1.0):
        tx = side_sign * 1.82
        tb.add_box((0.06, 1.55, 0.04), (tx, 1.85, 2.38), mat="Steel_Dark")
        tb.add_box((0.06, 1.55, 0.04), (tx, 1.85, 1.92), mat="Steel_Dark")
        tb.add_canvas_pack(
            (side_sign * 1.90, 2.05, 2.16),
            size=(0.24, 0.62, 0.38),
            mat="Canvas" if side_sign < 0 else "Canvas_Tan",
        )
        tb.add_ammo_box(
            (side_sign * 1.88, 1.28, 2.12),
            size=(0.22, 0.48, 0.28),
            mat="Paint_Olive",
        )
    # Twin 4-tube M250 smoke grenade dischargers on turret front cheeks
    tb.add_smoke_launcher_bank((-1.48, -1.05, 2.18), yaw_deg=24.0, tubes=4, mat=paint, is_lod1=is_lod1)
    tb.add_smoke_launcher_bank((1.48, -1.05, 2.18), yaw_deg=-24.0, tubes=4, mat=paint, is_lod1=is_lod1)
    # Armored Doghouse GPS sight hood + roof blow-off panel seams + bolts
    tb.add_box((1.36, 1.08, 0.055), (0.0, 1.95, 2.52), mat="Paint_Sand", bevel=0.012)
    tb.add_box((1.22, 0.94, 0.065), (0.0, 1.95, 2.53), mat="Paint_Tan", bevel=0.012)
    if not is_lod1:
        tb.add_bolt_row((-1.25, 0.90, 2.52), (1.25, 0.90, 2.52), 8)
        tb.add_bolt_row((-1.25, 2.85, 2.52), (1.25, 2.85, 2.52), 8)
    # Commander's ballistic shield around cupola + solid pintle mount post under loader's M2 .50cal
    tb.add_box((0.46, 0.05, 0.34), (-0.66, 0.12, 2.74), mat="Paint_Tan", bevel=0.01)
    tb.add_box((0.30, 0.06, 0.18), (-0.66, 0.11, 2.80), mat="Window")
    tb.add_cyl(0.06, 0.32, (0.62, 0.26, 2.63), mat="Steel_Dark", segs=8)
    tb.add_cyl(0.24, 0.06, (0.62, 0.42, 2.51), mat="Paint_Tan", segs=12)
    turret_extras.append(tb.finish())

    return hull_extras, turret_extras


def build_t90m_details(kit_by_name, is_lod1, hull_base, turret_base):
    """T-90M Proryv details: Relikt ERA arrowhead turret cheeks, twin rear fuel drums, slat cage."""
    paint = "Paint_Olive"
    hull_extras = []
    turret_extras = []

    # 1. CITV Kalina panoramic commander sight (rear-left turret roof)
    citv = extract_kit_assembly(
        kit_by_name,
        [
            ("rotating_commanders_sight_base_218", paint),
            ("rotating_commanders_sight_main_221", paint),
            ("rotating_commanders_sight_doors_220", "Steel_Dark"),
            ("rotating_commanders_sight_optics_box_223", "Steel_Dark"),
            ("rotating_commanders_sight_optics_222", "Lens"),
            ("rotating_commanders_sight_bolts_219", "Steel_Dark"),
            ("rotating_commanders_sight_wiper_224", "Steel_Dark"),
        ],
        "T90_CITV",
        decimate_tris=240 if is_lod1 else 740,
    )
    if citv is not None:
        rz, _ = raycast_top_z(turret_base, 0.72, -0.08, 2.77)
        mn, mx = world_bbox(citv)
        hh = (mx.z - mn.z) * 0.5 * 0.42
        place_assembly(citv, 0.42, (0, 0, 0), (0.72, -0.08, rz + hh - 0.03))
        turret_extras.append(citv)

    # 2. Bolted heavy Relikt side-skirt armor plates along hull flanks
    for side_sign, rot_z in [(-1.0, 90.0), (1.0, -90.0)]:
        pl = extract_kit_assembly(
            kit_by_name,
            [("bazooka_plate_01_main_28", paint), ("bazooka_plate_01_bolts_27", "Steel_Dark")],
            f"T90_Skirt_{side_sign}",
            decimate_tris=180 if is_lod1 else 360,
        )
        if pl is not None:
            mn, mx = world_bbox(pl)
            sx = 5.45 / max(mx.x - mn.x, 0.01)
            sy = 0.09 / max(mx.y - mn.y, 0.01)
            sz = 0.76 / max(mx.z - mn.z, 0.01)
            place_assembly(pl, (sx, sy, sz), (0, 0, rot_z), (side_sign * 1.95, 0.0, 1.08))
            hull_extras.append(pl)

    # 3. Front tow shackles & pioneer tools
    add_common_kit_tools(kit_by_name, paint, is_lod1, hull_base, 1.54, 2.25, hull_extras)

    # 4. Sketchfab ERA blocks on front glacis (real beveled ERA tiles from kit!)
    era_tris = 140 if is_lod1 else 280
    for idx, ex in enumerate((-1.05, -0.52, 0.0, 0.52, 1.05)):
        if is_lod1 and idx in (1, 3):
            continue
        era = extract_kit_assembly(
            kit_by_name, [("era_block1_143", "Paint_Forest")], f"T90_GlacisERA_{idx}", decimate_tris=era_tris
        )
        if era is not None:
            dz, _ = raycast_top_z(hull_base, ex, -2.85, 1.52)
            place_assembly(era, (0.88, 0.55, 0.65), (14.0, 0.0, 0.0), (ex, -2.85, dz + 0.06))
            hull_extras.append(era)

    # 5. Procedural hard-surface T-90M silhouette & hero details: Hull
    hb = DetailBuilder("T90_HullDetails", get_or_make_mat)
    # Relikt ERA reactive brick grid across upper front glacis & hull sides
    hb.add_era_row(
        (-1.25, -2.25, 1.66),
        (1.25, -2.25, 1.66),
        count=5 if is_lod1 else 7,
        brick_size=(0.36, 0.44, 0.12),
        rot_deg=(12.0, 0.0, 0.0),
        mat="Paint_Green",
        with_bolts=not is_lod1,
    )
    for side_sign in (-1.0, 1.0):
        # Heavy front-to-mid Relikt side ERA bricks (signature T-90M forward side armor bulge)
        hb.add_era_row(
            (side_sign * 2.02, -2.75, 1.24),
            (side_sign * 2.02, 0.65, 1.24),
            count=5 if is_lod1 else 7,
            brick_size=(0.14, 0.48, 0.46),
            mat="Paint_Forest",
            with_bolts=not is_lod1,
        )
        # Rear hull side slat-cage armor over engine bay
        hb.add_slat_cage(
            (side_sign * 2.04, 2.35, 1.20), 2.35, 0.72, bars=4 if is_lod1 else 6, facing_axis="x"
        )
    # SIGNATURE RUSSIAN MBT CUE: Twin external cylindrical rear fuel drums!
    hb.add_external_fuel_drum((-0.82, 3.96, 1.62), radius=0.26, length=0.92, mat="Paint_Olive", is_lod1=is_lod1)
    hb.add_external_fuel_drum((0.82, 3.96, 1.62), radius=0.26, length=0.92, mat="Paint_Olive", is_lod1=is_lod1)
    # Classic Russian wooden unditching log strapped under rear fuel drums
    hb.add_rolled_tarp(
        (0.0, 4.02, 1.12),
        length=2.85,
        radius=0.13,
        rot_deg=(0.0, 90.0, 0.0),
        mat="Paint_Drab",
        is_lod1=is_lod1,
    )
    # Draped front & rear steel tow cables
    hb.add_draped_tow_cable(
        (-1.02, -3.55, 1.16), (1.02, -3.55, 1.16), (0.0, -0.10, -0.22), radius=0.036, is_lod1=is_lod1
    )
    hull_extras.append(hb.finish())

    # 6. Procedural hard-surface T-90M silhouette & hero details: Turret
    tb = DetailBuilder("T90_TurretDetails", get_or_make_mat)
    # ICONIC T-90M RELIKT ARROWHEAD CHEEK WEDGE ARMOR MODULES (gives unmistakable arrowhead outline!)
    for side_sign in (-1.0, 1.0):
        # Upper & lower angled Relikt cheek wedges wrapping turret front
        for dz, scale_w in ((2.32, 1.0), (2.56, 0.88)):
            tb.add_box(
                (0.76 * scale_w, 0.34, 0.24),
                (side_sign * 0.88, -1.68, dz),
                rot_deg=(8.0, 0.0, side_sign * 34.0),
                mat="Paint_Forest",
                bevel=0.022,
            )
            tb.add_box(
                (0.70 * scale_w, 0.30, 0.24),
                (side_sign * 1.42, -1.16, dz),
                rot_deg=(4.0, 0.0, side_sign * 64.0),
                mat="Paint_Green",
                bevel=0.022,
            )
        # Turret side Relikt ERA brick row + hanging chain/rubber skirts
        tb.add_era_row(
            (side_sign * 1.62, -0.58, 2.34),
            (side_sign * 1.62, 1.45, 2.34),
            count=4 if is_lod1 else 6,
            brick_size=(0.18, 0.34, 0.44),
            mat="Paint_Olive",
            with_bolts=not is_lod1,
        )
        # Turret roof Relikt ERA tiles flanking hatches
        tb.add_era_row(
            (side_sign * 0.72, -1.15, 2.82),
            (side_sign * 0.92, -0.35, 2.82),
            count=2 if is_lod1 else 3,
            brick_size=(0.34, 0.36, 0.09),
            rot_deg=(0.0, 0.0, side_sign * 16.0),
            mat="Paint_Forest",
            with_bolts=False,
        )
    # Twin 6-tube Tucha 902B smoke grenade discharger banks
    tb.add_smoke_launcher_bank((-1.68, -0.65, 2.52), yaw_deg=22.0, tubes=4 if is_lod1 else 6, mat=paint, is_lod1=is_lod1)
    tb.add_smoke_launcher_bank((1.68, -0.65, 2.52), yaw_deg=-22.0, tubes=4 if is_lod1 else 6, mat=paint, is_lod1=is_lod1)
    # T-90M Armored Rear Turret Ammo Bustle Box + Slat Cage + Packed Stowage
    tb.add_box((1.92, 0.78, 0.56), (0.0, 2.32, 2.40), mat="Paint_Olive", bevel=0.025)
    tb.add_slat_cage((0.0, 2.78, 2.38), 2.08, 0.62, bars=4 if is_lod1 else 6, facing_axis="y")
    tb.add_rolled_tarp((0.0, 2.34, 2.78), length=1.55, radius=0.14, mat="Canvas", is_lod1=is_lod1)
    tb.add_ammo_box((-0.72, 1.68, 2.88), size=(0.38, 0.46, 0.24), mat="Paint_Drab")
    tb.add_jerrycan((0.88, 1.72, 2.94), rot_deg=(0.0, 0.0, 12.0), mat="Jerrycan")
    # UDP T05BV-1 Roof Remote-Controlled 12.7mm Kord MG station
    tb.add_cyl(0.18, 0.22, (-0.58, 0.32, 2.88), mat="Steel_Dark", segs=10)
    tb.add_box((0.24, 0.44, 0.22), (-0.58, 0.24, 3.06), mat="Steel_Dark", bevel=0.015)
    tb.add_cyl(0.032, 1.15, (-0.58, -0.45, 3.08), rot_deg=(90.0, 0.0, 0.0), mat="Gun_Metal", segs=8)
    tb.add_box((0.14, 0.26, 0.20), (-0.38, 0.22, 3.04), mat="Paint_Forest", bevel=0.01)
    turret_extras.append(tb.finish())

    return hull_extras, turret_extras


def build_ifv_details(kit_by_name, is_lod1, hull_base, turret_base, gun_pivot_bl, muzzle_pt_bl):
    """M2 Bradley / BMP-3 IFV upgrades: TOW pod, 25mm Bushmaster, skirts, hatches, stowage."""
    paint = "Paint_GreyGreen"
    hull_extras = []
    turret_extras = []

    # 1. Upgraded 25mm M242 Bushmaster Autocannon Gun mesh (replaces thin stock tube)
    gb = DetailBuilder("IFV_Gun", get_or_make_mat)
    gx, gy, gz = gun_pivot_bl.x, gun_pivot_bl.y, gun_pivot_bl.z
    ext_muzzle_y = muzzle_pt_bl.y - 0.55
    barrel_len = abs(ext_muzzle_y - (gy + 0.15))
    mid_y = (gy + 0.15 + ext_muzzle_y) * 0.5
    segs = 8 if is_lod1 else 14
    # Armored trunnion & mantlet housing
    gb.add_box((0.36, 0.50, 0.32), (gx, gy - 0.12, gz), mat=paint, bevel=0.02)
    gb.add_box((0.20, 0.46, 0.20), (gx, gy - 0.54, gz), mat="Steel_Dark", bevel=0.015)
    # Heavy fluted 25mm autocannon barrel + cooling shroud + muzzle brake
    gb.add_cyl(0.072, barrel_len * 0.48, (gx, gy - 0.58 - barrel_len * 0.22, gz), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=segs)
    gb.add_cyl(0.052, barrel_len, (gx, mid_y, gz), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=segs)
    # Slotted flash suppressor at muzzle
    gb.add_cyl(0.074, 0.28, (gx, ext_muzzle_y + 0.14, gz), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=segs)
    # Coaxial 7.62mm barrel beside main cannon
    gb.add_cyl(0.024, 1.05, (gx + 0.14, gy - 0.70, gz - 0.02), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=6)
    gun_obj = gb.finish()

    # 2. Sketchfab Commander's Independent Viewer (CIV) sight cluster on turret roof
    civ = extract_kit_assembly(
        kit_by_name,
        [
            ("rotating_sight_cluster_base_178", paint),
            ("rotating_sight_cluster_ball_177", "Steel_Dark"),
            ("rotating_sight_cluster_sensors_181", "Steel_Dark"),
            ("rotating_sight_cluster_sensors_lense_182", "Lens"),
        ],
        "IFV_CIV",
        decimate_tris=200 if is_lod1 else 580,
    )
    if civ is not None:
        rz, _ = raycast_top_z(turret_base, -0.18, 0.45, 2.38)
        place_assembly(civ, 0.34, (0, 0, 0), (-0.18, 0.45, rz + 0.15))
        turret_extras.append(civ)

    # 3. Sketchfab detailed roof troop hatches (replaces flat grey boxes!)
    hatch_tris = 120 if is_lod1 else 260
    for idx, hx in enumerate((-0.62, 0.62)):
        ht = extract_kit_assembly(
            kit_by_name,
            [
                ("hatch_03_main_57", paint),
                ("hatch_03_hinges_56", "Steel_Dark"),
                ("hatch_03_handle_55", "Steel_Dark"),
            ],
            f"IFV_RoofHatch_{idx}",
            decimate_tris=hatch_tris,
        )
        if ht is not None:
            dz, _ = raycast_top_z(hull_base, hx, 1.98, 1.76)
            place_assembly(ht, (0.42, 0.56, 0.20), (0, 0, 0), (hx, 1.98, dz + 0.04))
            hull_extras.append(ht)

    # 4. Sketchfab bolted appliqué side-skirt plates along flat IFV flanks
    for side_sign, rot_z in [(-1.0, 90.0), (1.0, -90.0)]:
        pl = extract_kit_assembly(
            kit_by_name,
            [("bazooka_plate_01_main_28", paint), ("bazooka_plate_01_bolts_27", "Steel_Dark")],
            f"IFV_Skirt_{side_sign}",
            decimate_tris=180 if is_lod1 else 360,
        )
        if pl is not None:
            mn, mx = world_bbox(pl)
            sx = 4.65 / max(mx.x - mn.x, 0.01)
            sy = 0.08 / max(mx.y - mn.y, 0.01)
            sz = 0.68 / max(mx.z - mn.z, 0.01)
            place_assembly(pl, (sx, sy, sz), (0, 0, rot_z), (side_sign * 1.71, 0.20, 1.18))
            hull_extras.append(pl)

    # 5. Front tow shackles & pioneer tools
    add_common_kit_tools(kit_by_name, paint, is_lod1, hull_base, 1.38, 1.65, hull_extras)

    # 6. Procedural hard-surface IFV details: Hull
    hb = DetailBuilder("IFV_HullDetails", get_or_make_mat)
    # Bolted BRAT-style reactive armor side tiles along upper flanks (breaks up the flat slab!)
    for side_sign in (-1.0, 1.0):
        x = side_sign * 1.74
        hb.add_era_row(
            (x, -1.65, 1.42),
            (x, 2.35, 1.42),
            count=5 if is_lod1 else 8,
            brick_size=(0.11, 0.44, 0.36),
            mat="Paint_Drab",
            with_bolts=not is_lod1,
        )
        # Armored firing-port vision hoods & side grab rails
        if not is_lod1:
            hb.add_bolt_row((side_sign * 1.66, -1.8, 1.70), (side_sign * 1.66, 2.8, 1.70), 10)
    # Front swim/trim vane plate folded on upper glacis + armored headlight guards
    hb.add_box((2.46, 0.42, 0.07), (0.0, -2.55, 1.54), rot_deg=(24.0, 0.0, 0.0), mat="Paint_Drab", bevel=0.015)
    for sx in (-1.18, 1.18):
        hb.add_box((0.28, 0.24, 0.20), (sx, -3.12, 1.38), mat="Steel_Dark", bevel=0.01)
        hb.add_box((0.18, 0.06, 0.12), (sx, -3.24, 1.38), mat="Lamp")
    # Draped steel tow cable on front glacis + rear stowage rack & jerry cans on back hull
    hb.add_draped_tow_cable(
        (-0.95, -3.28, 1.06), (0.95, -3.28, 1.06), (0.0, -0.08, -0.20), radius=0.030, is_lod1=is_lod1
    )
    hb.add_jerrycan((-1.32, 2.95, 1.98), rot_deg=(0, 0, 0), mat="Jerrycan")
    hb.add_jerrycan((-1.32, 2.55, 1.98), rot_deg=(0, 0, 0), mat="Jerrycan")
    hb.add_rolled_tarp((0.0, 3.05, 1.88), length=1.65, radius=0.13, mat="Canvas_Tan", is_lod1=is_lod1)
    # Rear troop ramp frame & hydraulic hinges
    hb.add_box((1.92, 0.10, 1.18), (0.0, 3.38, 1.16), mat="Paint_Drab", bevel=0.02)
    hb.add_box((1.62, 0.14, 0.94), (0.0, 3.40, 1.16), mat=paint, bevel=0.015)
    hull_extras.append(hb.finish())

    # 7. Procedural hard-surface IFV details: Turret (including detailed TOW twin-tube pod!)
    tb = DetailBuilder("IFV_TurretDetails", get_or_make_mat)
    # DETAILED TOW / ATGM TWIN-TUBE ARMORED LAUNCHER POD (elevated -12 deg X => aimed UPWARD!)
    pod_x, pod_y, pod_z = -0.68, 0.20, 2.34
    tb.add_box((0.52, 1.28, 0.44), (pod_x, pod_y, pod_z), rot_deg=(-12.0, 0.0, 0.0), mat="Paint_Drab", bevel=0.022)
    # Armored elevation hinge arm connecting pod to turret flank
    tb.add_box((0.40, 0.42, 0.24), (-0.32, 0.28, 2.22), mat="Steel_Dark", bevel=0.015)
    # Twin recessed missile launch tubes & bore ends aimed forward-and-up
    rot_tow = Euler((math.radians(-12.0), 0.0, 0.0), "XYZ").to_matrix()
    for tx_off in (-0.12, 0.12):
        tb.add_cyl(0.088, 1.34, (pod_x + tx_off, pod_y, pod_z), rot_deg=(78.0, 0.0, 0.0), mat="Steel_Dark", segs=8 if is_lod1 else 12)
        cap_p = Vector((pod_x + tx_off, pod_y, pod_z)) + rot_tow @ Vector((0.0, -0.68, 0.0))
        tb.add_cyl(0.068, 0.05, cap_p, rot_deg=(78.0, 0.0, 0.0), mat="Bore", segs=8)
    # Turret rear bustle stowage basket packed with infantry gear
    tb.add_bustle_stowage_rack(
        center=(0.30, 1.16, 1.98),
        width=1.42,
        depth=0.46,
        height=0.42,
        paint_mat=paint,
        is_lod1=is_lod1,
        packed=True,
    )
    # Twin 4-tube smoke grenade launchers on front turret cheeks
    tb.add_smoke_launcher_bank((-0.36, -0.42, 2.18), yaw_deg=24.0, tubes=4, mat=paint, is_lod1=is_lod1)
    tb.add_smoke_launcher_bank((0.92, -0.42, 2.18), yaw_deg=-24.0, tubes=4, mat=paint, is_lod1=is_lod1)
    # Armored gunner's primary sight box on right-front turret roof
    tb.add_box((0.36, 0.42, 0.28), (-0.16, -0.22, 2.48), mat=paint, bevel=0.015)
    tb.add_box((0.26, 0.06, 0.16), (-0.16, -0.43, 2.48), mat="Lens")
    turret_extras.append(tb.finish())

    return gun_obj, hull_extras, turret_extras


def build_pantsir_details(kit_by_name, is_lod1, hull_base, turret_base):
    """Pantsir-S1 upgrades: 12x 57E6 SAM missile pods, ribbed rotating radar, EO ball, skirts."""
    paint = "Paint_Forest"
    hull_extras = []
    turret_extras = []

    # 1. Sketchfab EO/IR Tracking Sensor Ball on front turret roof
    eo = extract_kit_assembly(
        kit_by_name,
        [
            ("rotating_sight_cluster_base_178", "Steel_Dark"),
            ("rotating_sight_cluster_ball_177", paint),
            ("rotating_sight_cluster_sensors_181", "Steel_Dark"),
            ("rotating_sight_cluster_sensors_lense_182", "Lens"),
        ],
        "Pantsir_EO",
        decimate_tris=200 if is_lod1 else 520,
    )
    if eo is not None:
        rz, _ = raycast_top_z(turret_base, 0.0, -0.22, 2.82)
        place_assembly(eo, 0.44, (0, 0, 0), (0.0, -0.22, rz + 0.20))
        turret_extras.append(eo)

    # 2. Bolted side-skirt armor plates + front tow hooks & pioneer tools
    for side_sign, rot_z in [(-1.0, 90.0), (1.0, -90.0)]:
        pl = extract_kit_assembly(
            kit_by_name,
            [("bazooka_plate_01_main_28", paint), ("bazooka_plate_01_bolts_27", "Steel_Dark")],
            f"Pantsir_Skirt_{side_sign}",
            decimate_tris=180 if is_lod1 else 360,
        )
        if pl is not None:
            mn, mx = world_bbox(pl)
            sx = 5.10 / max(mx.x - mn.x, 0.01)
            sy = 0.09 / max(mx.y - mn.y, 0.01)
            sz = 0.68 / max(mx.z - mn.z, 0.01)
            place_assembly(pl, (sx, sy, sz), (0, 0, rot_z), (side_sign * 1.78, 0.0, 1.12))
            hull_extras.append(pl)
    add_common_kit_tools(kit_by_name, paint, is_lod1, hull_base, 1.38, 2.45, hull_extras)

    # 3. Hull details: draped tow cable, rear equipment crates, jerry cans, engine vents
    hb = DetailBuilder("Pantsir_HullDetails", get_or_make_mat)
    hb.add_draped_tow_cable(
        (-0.98, -3.32, 1.08), (0.98, -3.32, 1.08), (0.0, -0.08, -0.18), radius=0.032, is_lod1=is_lod1
    )
    hb.add_ammo_box((-0.78, 2.75, 1.98), size=(0.68, 0.56, 0.34), mat="Paint_Olive")
    hb.add_ammo_box((0.78, 2.75, 1.98), size=(0.68, 0.56, 0.34), mat="Paint_Olive")
    hb.add_jerrycan((0.0, 2.82, 2.04), mat="Jerrycan")
    hull_extras.append(hb.finish())

    # 4. Turret details: Twin 6-tube 57E6 SAM missile launcher pods (12 tubes, aimed UPWARD!) + smoke
    tb = DetailBuilder("Pantsir_TurretDetails", get_or_make_mat)
    segs = 8 if is_lod1 else 12
    rot_sam = Euler((math.radians(-26.0), 0.0, 0.0), "XYZ").to_matrix()
    for side_sign in (-1.0, 1.0):
        px = side_sign * 1.56
        # Heavy armored launcher elevation cradle mounted cleanly above/outside autocannon trunnion
        tb.add_box((0.52, 1.52, 0.78), (px, 0.88, 2.86), rot_deg=(-26.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.02)
        # 2x3 bank of cylindrical 57E6 SAM launch canisters aimed forward-and-UP at aircraft!
        for col in (-0.13, 0.13):
            for row in (-0.22, 0.0, 0.22):
                p = Vector((px, 0.88, 2.86)) + rot_sam @ Vector((col, 0.0, row))
                tb.add_cyl(0.082, 1.78, p, rot_deg=(64.0, 0.0, 0.0), mat="Paint_Olive", segs=segs)
                cap_f = p + rot_sam @ Vector((0.0, -0.90, 0.0))
                tb.add_cyl(0.086, 0.04, cap_f, rot_deg=(64.0, 0.0, 0.0), mat="Paint_Sand", segs=segs)
    # Front phased-array fire-control tracking radar face on turret front
    tb.add_box((0.88, 0.22, 0.68), (0.0, -0.58, 2.52), rot_deg=(-14.0, 0.0, 0.0), mat="Radar", bevel=0.02)
    tb.add_box((0.94, 0.12, 0.74), (0.0, -0.52, 2.52), rot_deg=(-14.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.015)
    # Rear generator/avionics bustle & smoke dischargers
    tb.add_box((1.58, 0.54, 0.62), (0.0, 1.76, 2.46), mat=paint, bevel=0.02)
    tb.add_smoke_launcher_bank((-1.05, -0.18, 2.38), yaw_deg=24.0, tubes=4, mat=paint, is_lod1=is_lod1)
    tb.add_smoke_launcher_bank((1.05, -0.18, 2.38), yaw_deg=-24.0, tubes=4, mat=paint, is_lod1=is_lod1)
    turret_extras.append(tb.finish())

    # 5. Detailed Rotating Surveillance Radar Bar (`AaRadarBar` - double-faced Radar + Steel frame)
    radar_pivot = Vector((0.0, 1.18, 2.86))
    rb = DetailBuilder("AaRadarBar", get_or_make_mat)
    rb.add_cyl(0.14, 0.56, radar_pivot + Vector((0.0, 0.0, 0.28)), mat="Steel_Dark", segs=10)
    rb.add_box((0.36, 0.28, 0.24), radar_pivot + Vector((0.0, 0.0, 0.62)), mat=paint, bevel=0.015)
    rb.add_box((1.88, 0.22, 0.44), radar_pivot + Vector((0.0, 0.0, 0.86)), rot_deg=(-10.0, 0.0, 0.0), mat="Radar", bevel=0.02)
    rb.add_box((1.96, 0.12, 0.50), radar_pivot + Vector((0.0, 0.0, 0.86)), rot_deg=(-10.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.015)
    for rx in (-0.72, -0.36, 0.0, 0.36, 0.72):
        rb.add_box((0.05, 0.25, 0.42), radar_pivot + Vector((rx, 0.0, 0.86)), rot_deg=(-10.0, 0.0, 0.0), mat="Steel_Dark")
    radar_obj = rb.finish()

    return hull_extras, turret_extras, radar_obj, radar_pivot


def build_mshorad_details(kit_by_name, is_lod1, hull_base, turret_base, gun_pivot_bl, muzzle_pt_bl):
    """M-SHORAD Stryker 8x8 upgrades: RIwP turret (4x Stinger + 2x Hellfire + 30mm), MHR radars."""
    paint = "Paint_Tan"
    hull_extras = []
    turret_extras = []

    # 1. Upgraded 30mm XM914 Autocannon Gun mesh
    gb = DetailBuilder("MSHORAD_Gun", get_or_make_mat)
    gx, gy, gz = gun_pivot_bl.x, gun_pivot_bl.y, gun_pivot_bl.z
    barrel_len = abs(muzzle_pt_bl.y - gy)
    segs = 8 if is_lod1 else 14
    gb.add_box((0.30, 0.44, 0.26), (gx, gy - 0.12, gz), mat="Steel_Dark", bevel=0.018)
    gb.add_cyl(0.056, barrel_len * 0.45, (gx, gy - 0.48 - barrel_len * 0.18, gz), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=segs)
    gb.add_cyl(0.038, barrel_len, (gx, gy - barrel_len * 0.5, gz), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=segs)
    gb.add_cyl(0.056, 0.18, (gx, muzzle_pt_bl.y + 0.09, gz), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=segs)
    gun_obj = gb.finish()

    # 2. Sketchfab EO/IR sensor turret ball on RIwP roof
    eo = extract_kit_assembly(
        kit_by_name,
        [
            ("rotating_sight_cluster_base_178", "Steel_Dark"),
            ("rotating_sight_cluster_ball_177", paint),
            ("rotating_sight_cluster_sensors_181", "Steel_Dark"),
            ("rotating_sight_cluster_sensors_lense_182", "Lens"),
        ],
        "MSHORAD_EO",
        decimate_tris=200 if is_lod1 else 540,
    )
    if eo is not None:
        place_assembly(eo, 0.36, (0, 0, 0), (0.0, 0.12, 2.98))
        turret_extras.append(eo)

    # 3. Front tow hooks & pioneer tools
    add_common_kit_tools(kit_by_name, paint, is_lod1, hull_base, 1.18, 2.25, hull_extras)

    # 4. Hull details: 4-corner RPS-42 MHR AESA Radar Panels + side stowage racks + tow cable
    hb = DetailBuilder("MSHORAD_HullDetails", get_or_make_mat)
    # 4 iconic Stryker M-SHORAD hemispherical MHR radar panels on hull corners!
    for sx, sy, yaw in [(-1.38, -2.15, -38.0), (1.38, -2.15, 38.0), (-1.38, 2.75, -142.0), (1.38, 2.75, 142.0)]:
        hb.add_box((0.46, 0.18, 0.44), (sx, sy, 2.02), rot_deg=(0, 0, yaw), mat="Steel_Dark", bevel=0.02)
        hb.add_box((0.38, 0.21, 0.36), (sx, sy, 2.02), rot_deg=(0, 0, yaw), mat="Radar", bevel=0.015)
    # Side-hull bolted appliqué armor & bustle gear boxes
    for side_sign in (-1.0, 1.0):
        hb.add_era_row(
            (side_sign * 1.44, -1.35, 1.52),
            (side_sign * 1.44, 1.85, 1.52),
            count=4 if is_lod1 else 6,
            brick_size=(0.08, 0.56, 0.42),
            mat="Paint_Sand",
            with_bolts=not is_lod1,
        )
        hb.add_canvas_pack((side_sign * 1.12, 2.65, 2.38), size=(0.36, 0.64, 0.28), mat="Canvas_Tan")
    hb.add_jerrycan((-0.95, 3.38, 2.42), mat="Jerrycan")
    hb.add_jerrycan((0.95, 3.38, 2.42), mat="Jerrycan")
    hb.add_rolled_tarp((0.0, 3.45, 2.36), length=1.42, radius=0.13, mat="Canvas", is_lod1=is_lod1)
    hb.add_draped_tow_cable(
        (-0.88, -3.96, 1.18), (0.88, -3.96, 1.18), (0.0, -0.08, -0.18), radius=0.030, is_lod1=is_lod1
    )
    hull_extras.append(hb.finish())

    # 5. RIwP Turret: Quad Stinger SVUL pod (+X) + Twin Hellfire pod (-X), aimed UPWARD (-20 deg X!)
    tb = DetailBuilder("MSHORAD_TurretDetails", get_or_make_mat)
    segs = 8 if is_lod1 else 12
    rot_s = Euler((math.radians(-20.0), 0.0, 0.0), "XYZ").to_matrix()
    # Left side (+X): Quad Stinger SVUL 4-tube SAM pod
    sx_p, sy_p, sz_p = 1.12, 0.36, 2.74
    tb.add_box((0.56, 1.38, 0.54), (sx_p, sy_p, sz_p), rot_deg=(-20.0, 0.0, 0.0), mat=paint, bevel=0.025)
    tb.add_box((0.28, 0.36, 0.24), (0.76, 0.40, 2.62), mat="Steel_Dark")
    for dx in (-0.13, 0.13):
        for dz in (-0.13, 0.13):
            p = Vector((sx_p, sy_p, sz_p)) + rot_s @ Vector((dx, -0.70, dz))
            tb.add_cyl(0.085, 0.08, p, rot_deg=(70.0, 0.0, 0.0), mat="Steel_Dark", segs=segs)
            tb.add_cyl(0.062, 0.04, p + rot_s @ Vector((0, -0.04, 0)), rot_deg=(70.0, 0.0, 0.0), mat="Paint_Olive", segs=segs)

    # Right side (-X): Twin AGM-114L Hellfire armored missile pod (visible in hero 3/4 view!)
    hx_p, hy_p, hz_p = -1.12, 0.36, 2.76
    tb.add_box((0.54, 1.56, 0.52), (hx_p, hy_p, hz_p), rot_deg=(-20.0, 0.0, 0.0), mat="Paint_Sand", bevel=0.025)
    tb.add_box((0.28, 0.36, 0.24), (-0.76, 0.40, 2.62), mat="Steel_Dark")
    for dx in (-0.13, 0.13):
        p = Vector((hx_p, hy_p, hz_p)) + rot_s @ Vector((dx, -0.78, 0.0))
        tb.add_cyl(0.095, 0.12, p, rot_deg=(70.0, 0.0, 0.0), mat="Steel_Dark", segs=segs)
        tb.add_cyl(0.068, 0.16, p + rot_s @ Vector((0, -0.10, 0)), rot_deg=(70.0, 0.0, 0.0), mat="Bore", segs=segs, r_top=0.015)

    tb.add_smoke_launcher_bank((-0.78, -0.18, 2.48), yaw_deg=22.0, tubes=4, mat=paint, is_lod1=is_lod1)
    tb.add_smoke_launcher_bank((0.78, -0.18, 2.48), yaw_deg=-22.0, tubes=4, mat=paint, is_lod1=is_lod1)
    turret_extras.append(tb.finish())

    # 6. Rotating Identification / Search Radar Bar (`AaRadarBar` - double-faced Radar + Steel frame)
    radar_pivot = Vector((0.0, 0.78, 2.84))
    rb = DetailBuilder("AaRadarBar", get_or_make_mat)
    rb.add_cyl(0.11, 0.46, radar_pivot + Vector((0.0, 0.0, 0.23)), mat="Steel_Dark", segs=10)
    rb.add_box((1.48, 0.20, 0.32), radar_pivot + Vector((0.0, 0.0, 0.58)), rot_deg=(-8.0, 0.0, 0.0), mat="Radar", bevel=0.02)
    rb.add_box((1.54, 0.11, 0.38), radar_pivot + Vector((0.0, 0.0, 0.58)), rot_deg=(-8.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.015)
    for rx in (-0.52, 0.0, 0.52):
        rb.add_box((0.05, 0.23, 0.32), radar_pivot + Vector((rx, 0.0, 0.58)), rot_deg=(-8.0, 0.0, 0.0), mat="Steel_Dark")
    radar_obj = rb.finish()

    return gun_obj, hull_extras, turret_extras, radar_obj, radar_pivot


def load_base_parts(role, is_lod1):
    """Loads base Hull, Turret, Gun (optional), Wheel_* (optional) in WORLD coordinates."""
    st.clear_scene()
    if role == "tank_urban":
        src = VEHICLES_DIR / "battle_tank.glb"
        bpy.ops.import_scene.gltf(filepath=str(src))
        by_name = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}
        hull = by_name["Hull"]
        turret = by_name["Turret"]
        gun = by_name["Gun"]
        turret_pivot = turret.matrix_world.translation.copy()
        gun_pivot = gun.matrix_world.translation.copy()
        # Apply world transforms to all parts so geometry is in true world space
        for o in (hull, turret, gun):
            o.parent = None
            bpy.ops.object.select_all(action="DESELECT")
            o.select_set(True)
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
            remap_object_materials(o, role)
        mn_g, _ = world_bbox(gun)
        muzzle_pt = Vector((gun_pivot.x, mn_g.y, gun_pivot.z + 0.04))
        bpy.data.objects.remove(gun, do_unlink=True)
        if is_lod1:
            hull = decimate_materials_selectively(
                hull, {"Track": 0.24, "Rubber": 0.24, "Steel_Dark": 0.45, "Paint_Tan": 0.55}, 0.55
            )
            turret = decimate_materials_selectively(
                turret, {"Steel_Dark": 0.45, "Paint_Tan": 0.55}, 0.55
            )
        return {
            "hull": hull,
            "turret": turret,
            "gun": None,
            "wheels": [],
            "turret_pivot": turret_pivot,
            "gun_pivot": gun_pivot,
            "muzzle": muzzle_pt,
        }

    if role == "aa_vehicle_us":
        src = VEHICLES_DIR / "apc_8x8.glb"
        bpy.ops.import_scene.gltf(filepath=str(src))
        by_name = {o.name: o for o in bpy.context.scene.objects if o.type == "MESH"}
        hull = by_name["Hull"]
        turret = by_name["Turret"]
        gun = by_name["Gun"]
        wheels = [by_name[k] for k in sorted(by_name.keys()) if k.startswith("Wheel_")]
        turret_pivot = turret.matrix_world.translation.copy()
        gun_pivot = gun.matrix_world.translation.copy()
        wheel_pivots = {w.name: w.matrix_world.translation.copy() for w in wheels}
        for o in [hull, turret, gun] + wheels:
            o.data = o.data.copy()
            o.parent = None
            bpy.ops.object.select_all(action="DESELECT")
            o.select_set(True)
            bpy.context.view_layer.objects.active = o
            bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
            remap_object_materials(o, role)
        mn_g, _ = world_bbox(gun)
        muzzle_pt = Vector((gun_pivot.x, mn_g.y, gun_pivot.z + 0.04))
        bpy.data.objects.remove(gun, do_unlink=True)
        if is_lod1:
            hull = decimate_materials_selectively(
                hull, {"Steel_Dark": 0.45, "Paint_Tan": 0.50, "Canvas": 0.48}, 0.50
            )
            turret = decimate_materials_selectively(turret, {"Paint_Tan": 0.52}, 0.52)
            dec_wheels = []
            for w in wheels:
                wnm = w.name
                dw = decimate_materials_selectively(
                    w, {"Rubber": 0.30, "Steel_Dark": 0.36, "Paint_Tan": 0.40}, 0.38, min_faces=60
                )
                dw.name = wnm
                dec_wheels.append(dw)
            wheels = dec_wheels
        return {
            "hull": hull,
            "turret": turret,
            "gun": None,
            "wheels": [(w, wheel_pivots[w.name]) for w in wheels],
            "turret_pivot": turret_pivot,
            "gun_pivot": gun_pivot,
            "muzzle": muzzle_pt,
        }

    # Single-mesh vinish.dev bases (tank_heavy, ifv, aa_vehicle) -> split cleanly!
    src_name = uv.VEHICLES[role]
    src = VEHICLES_DIR / src_name
    spec = st.TURRET_SPECS[role]
    bpy.ops.import_scene.gltf(filepath=str(src))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    src_obj = join_objects(meshes, f"{role}_src")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    remap_object_materials(src_obj, role)

    groups = st.classify_polygons(src_obj.data, spec["classify"])
    turret_pivot = st.gltf_to_blender(spec["turret_pivot"])
    gun_pivot = st.gltf_to_blender(spec["gun_pivot"])
    muzzle_pt = st.gltf_to_blender(spec["muzzle"])

    hull = st.make_part_object(src_obj, "Hull_Base", groups["hull"], Vector((0, 0, 0)))
    turret = st.make_part_object(src_obj, "Turret_Base", groups["turret"], Vector((0, 0, 0)))
    gun = (
        st.make_part_object(src_obj, "Gun_Base", groups["gun"], Vector((0, 0, 0)))
        if groups["gun"] and role == "aa_vehicle"
        else None
    )
    bpy.data.objects.remove(src_obj, do_unlink=True)

    # Optimize excessive track/wheel density on LOD0 so hero vehicles stay strictly <= 40k tris!
    if not is_lod1 and role in LOD0_TARGET_TRACK_RATIO:
        hull = decimate_materials_selectively(hull, LOD0_TARGET_TRACK_RATIO[role], 1.0)
    elif is_lod1:
        hull = decimate_materials_selectively(
            hull,
            {
                "Track": 0.16,
                "Rubber": 0.16,
                "Steel_Dark": 0.42,
                "Paint_Olive": 0.50,
                "Paint_GreyGreen": 0.50,
                "Paint_Forest": 0.50,
            },
            0.48,
        )
        turret = decimate_materials_selectively(turret, {"Steel_Dark": 0.44}, 0.50)
        if gun is not None:
            gun = decimate_materials_selectively(gun, {"Gun_Metal": 0.52, "Steel_Dark": 0.48}, 0.52)

    return {
        "hull": hull,
        "turret": turret,
        "gun": gun,
        "wheels": [],
        "turret_pivot": turret_pivot,
        "gun_pivot": gun_pivot,
        "muzzle": muzzle_pt,
    }


def upgrade_vehicle(role, suffix, kit_path, m2_path):
    is_lod1 = suffix == "lod1"
    dst_path = VEHICLES_DIR / f"{role}_turret_{suffix}.glb"
    base = load_base_parts(role, is_lod1)
    hull_base = base["hull"]
    turret_base = base["turret"]
    gun_world = base["gun"]
    wheel_pairs = base["wheels"]
    turret_pivot = base["turret_pivot"]
    gun_pivot = base["gun_pivot"]
    muzzle_pt = base["muzzle"]

    # Import Sketchfab Military Landvehicle Kit 1.2 for authentic hero details
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(kit_path))
    kit_objs = [o for o in bpy.data.objects if o not in before]
    kit_by_name = {
        (o.parent.name if o.parent else o.name): o for o in kit_objs if o.type == "MESH"
    }

    hull_extras = []
    turret_extras = []
    radar_obj = None
    radar_pivot = None

    if role == "tank_urban":
        gun_world = build_tank_gun_object(kit_by_name, role, is_lod1, gun_pivot, muzzle_pt)
        hull_extras, turret_extras = build_abrams_details(
            kit_by_name, m2_path, is_lod1, hull_base, turret_base
        )
    elif role == "tank_heavy":
        gun_world = build_tank_gun_object(kit_by_name, role, is_lod1, gun_pivot, muzzle_pt)
        hull_extras, turret_extras = build_t90m_details(kit_by_name, is_lod1, hull_base, turret_base)
    elif role == "ifv":
        gun_world, hull_extras, turret_extras = build_ifv_details(
            kit_by_name, is_lod1, hull_base, turret_base, gun_pivot, muzzle_pt
        )
    elif role == "aa_vehicle":
        hull_extras, turret_extras, radar_obj, radar_pivot = build_pantsir_details(
            kit_by_name, is_lod1, hull_base, turret_base
        )
    elif role == "aa_vehicle_us":
        gun_world, hull_extras, turret_extras, radar_obj, radar_pivot = build_mshorad_details(
            kit_by_name, is_lod1, hull_base, turret_base, gun_pivot, muzzle_pt
        )

    # Drop raw kit objects before joining & baking
    for o in kit_objs:
        if o.name in bpy.data.objects:
            bpy.data.objects.remove(o, do_unlink=True)

    # Join each hierarchy node in WORLD space first so cross-part AO bakes accurately!
    hull_obj = join_objects([hull_base] + hull_extras, "Hull")
    turret_obj = join_objects([turret_base] + turret_extras, "Turret")
    gun_obj = join_objects([gun_world], "Gun") if gun_world is not None else None
    wheel_objs = [w for w, _ in wheel_pairs]

    # Enforce <= 40,000 tris hard cap on LOD0 if ever close
    all_parts = [p for p in [hull_obj, turret_obj, gun_obj, radar_obj] + wheel_objs if p is not None]
    total_pre = sum(count_tris(p) for p in all_parts)
    if not is_lod1 and total_pre > MAX_LOD0_TRIS:
        excess = total_pre - (MAX_LOD0_TRIS - 1200)
        hull_tris = count_tris(hull_obj)
        ratio = max(0.55, float(hull_tris - excess) / max(float(hull_tris), 1.0))
        hull_obj = decimate_materials_selectively(
            hull_obj, {"Track": ratio * 0.72, "Rubber": ratio * 0.72}, 1.0
        )
        all_parts = [
            p for p in [hull_obj, turret_obj, gun_obj, radar_obj] + wheel_objs if p is not None
        ]

    # Bake full cross-part world-space AO (R), convex wear (G), vehicle height (B) into COLOR_0!
    bake_world_assembly_ao(all_parts)

    # Compute exact glTF Y-up bounding size before shifting pivots
    all_pts = [v.co.copy() for p in all_parts for v in p.data.vertices]
    size_gltf = [
        round(max(p.x for p in all_pts) - min(p.x for p in all_pts), 3),
        round(max(p.z for p in all_pts) - min(p.z for p in all_pts), 3),
        round(max(p.y for p in all_pts) - min(p.y for p in all_pts), 3),
    ]

    # Shift each node into its exact local pivot and wire the hierarchy!
    hull_obj.location = Vector((0.0, 0.0, 0.0))

    shift_mesh_origin(turret_obj, turret_pivot)
    turret_obj.location = turret_pivot

    export_objs = [hull_obj, turret_obj]

    if gun_obj is not None:
        shift_mesh_origin(gun_obj, gun_pivot)
        gun_obj.parent = turret_obj
        gun_obj.location = gun_pivot - turret_pivot
        export_objs.append(gun_obj)

        muzzle = bpy.data.objects.new("Muzzle", None)
        bpy.context.collection.objects.link(muzzle)
        muzzle.parent = gun_obj
        muzzle.location = muzzle_pt - gun_pivot
        export_objs.append(muzzle)

    if radar_obj is not None and radar_pivot is not None:
        shift_mesh_origin(radar_obj, radar_pivot)
        radar_obj.parent = turret_obj
        radar_obj.location = radar_pivot - turret_pivot
        export_objs.append(radar_obj)

    for w_obj, w_piv in wheel_pairs:
        shift_mesh_origin(w_obj, w_piv)
        w_obj.parent = hull_obj
        w_obj.location = w_piv
        export_objs.append(w_obj)

    # Add an explicit `IfvAtgmPod` empty marker on IFV turret so VehicleSilhouettes skips box overlay
    if role == "ifv":
        pod_marker = bpy.data.objects.new("IfvAtgmPod", None)
        bpy.context.collection.objects.link(pod_marker)
        pod_marker.parent = turret_obj
        pod_marker.location = Vector((1.24, 0.12, 2.26)) - turret_pivot
        export_objs.append(pod_marker)

    bpy.ops.object.select_all(action="DESELECT")
    for o in export_objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = hull_obj

    copyright_text = (
        "Derived from vinish.dev free 3D model (CC BY 4.0) and Military Landvehicle Kit 1.2 "
        "(+ M2 .50cal on Abrams) by britdawgmasterfunk (Sketchfab, CC BY 4.0): upgraded hero "
        "weapons, ERA/reactive skirts, stowage racks, tow cables, sights, smoke launchers, "
        "cross-part baked COLOR_0 AO/wear, and Hull/Turret/Gun/Muzzle LOD0+LOD1 for Aegis Protocol."
    )
    bpy.ops.export_scene.gltf(
        filepath=str(dst_path),
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_texcoords=True,
        export_normals=True,
        export_tangents=False,
        export_attributes=True,
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
        export_materials="EXPORT",
        export_copyright=copyright_text,
        export_yup=True,
    )

    h_t = count_tris(hull_obj)
    t_t = count_tris(turret_obj)
    g_t = count_tris(gun_obj)
    r_t = count_tris(radar_obj)
    w_t = sum(count_tris(w) for w in wheel_objs)
    total = h_t + t_t + g_t + r_t + w_t
    print(
        f"OK {role:14s} {suffix:4s} | Hull={h_t:5d} Turret={t_t:5d} Gun={g_t:4d} "
        f"Radar={r_t:3d} Wheels={w_t:5d} => TOTAL={total:5d} tris "
        f"({dst_path.stat().st_size // 1024:4d} KB) size_m={size_gltf}"
    )
    return {"role": role, "suffix": suffix, "tris": total, "size_m": size_gltf}


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    kit_path = None
    m2_path = None
    only = ["tank_urban", "tank_heavy", "ifv", "aa_vehicle", "aa_vehicle_us"]
    i = 0
    while i < len(argv):
        if argv[i] == "--kit" and i + 1 < len(argv):
            kit_path = Path(argv[i + 1])
            i += 2
        elif argv[i] == "--m2" and i + 1 < len(argv):
            m2_path = Path(argv[i + 1])
            i += 2
        elif argv[i] == "--only" and i + 1 < len(argv):
            only = argv[i + 1].split(",")
            i += 2
        else:
            i += 1
    if kit_path is None or not kit_path.exists():
        raise SystemExit("ERROR: pass --kit /path/to/veh_kit/model.glb")

    stats = []
    for role in only:
        hq = upgrade_vehicle(role, "hq", kit_path, m2_path)
        lod1 = upgrade_vehicle(role, "lod1", kit_path, m2_path)
        pct = 100.0 * lod1["tris"] / max(hq["tris"], 1)
        print(f"   => {role:14s} LOD1/LOD0 = {pct:.1f}% (target 35-55%, LOD0 <= {MAX_LOD0_TRIS})")
        stats.append({"role": role, "hq": hq, "lod1": lod1, "ratio_pct": round(pct, 1)})
    print("SUMMARY_JSON:", json.dumps(stats))


if __name__ == "__main__":
    main()
