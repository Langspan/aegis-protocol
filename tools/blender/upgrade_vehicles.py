#!/usr/bin/env python3
"""Headless Blender pipeline to upgrade Aegis Protocol vehicle GLBs.

For each vehicle role in VEHICLES:
1. Imports the original vinish.dev GLB without modifying it.
2. Preserves exact real-world scale, ground origin (min Y = 0), and +Z forward.
3. Fixes PBR material factors (matte military CARC paint, bare steel, rubber, glass)
   and removes redundant tiny 256px embedded maps (shared 1K/2K CC0 textures are
   bound in Godot via scripts/gameplay/vehicle_materials.gd).
4. Bakes geometric ambient occlusion (R), convex edge wear (G), and normalized
   height for desert dust masking (B) into vertex color attribute `Color` (COLOR_0).
5. Exports clean `<role>_hq.glb` (LOD0) and selectively decimated `<role>_lod1.glb`
   (LOD1, ~35-45% tris, aggressively reducing dense wheels/tracks while keeping
   hull/turret/gun silhouettes sharp).

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/upgrade_vehicles.py -- [--only role1,role2]
"""

import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
VEHICLES_DIR = ROOT / "assets" / "models" / "vehicles"

# Role -> source GLB filename (originals are never overwritten).
VEHICLES = {
    "mcv": "communications_shelter_truck.glb",
    "harvester": "military_dump_truck_6x6.glb",
    "fuel_tanker": "military_fuel_tanker_6x6.glb",
    "tank_light": "light_recon_tank.glb",
    "tank_heavy": "modern_main_battle_tank.glb",
    "aa_vehicle": "anti_aircraft_tank.glb",
    "recon": "armored_scout_car.glb",
    "ifv": "ifv.glb",
    "rocket_artillery": "rocket_artillery.glb",
    "howitzer_sp": "howitzer_sp.glb",
    "aa_vehicle_us": "aa_vehicle_us.glb",
    "sam_launcher": "towed_rocket_launcher.glb",
    "ballistic_launcher": "rocket_on_erector_trailer.glb",
    "aa_gun": "twin_anti_aircraft_gun.glb",
    "howitzer": "towed_howitzer.glb",
    "apc_wheeled": "apc_6x6.glb",
    "apc_tracked": "tracked_armored_carrier.glb",
    "command_vehicle": "armored_command_post.glb",
    "cargo_truck": "covered_cargo_truck_4x4.glb",
    "light_utility": "tactical_utility_4x4.glb",
    "tank_urban": "urban_combat_tank.glb",
}

# Material-specific decimation ratios for LOD1. Dense wheels and track links are
# reduced aggressively while paint hulls and weapons keep crisp silhouettes.
LOD1_RATIO_BY_MAT = {
    "Rubber": 0.20,
    "Track": 0.24,
    "Steel_Dark": 0.42,
    "Canvas": 0.45,
}
LOD1_PAINT_RATIO = 0.56
LOD1_DETAIL_RATIO = 0.75
LOD1_MIN_FACES_TO_DECIMATE = 160

# Realistic matte military PBR fallback values (also read by external glTF viewers).
# Format: (base_rgb_linear, metallic, roughness)
MAT_PRESETS = {
    "Paint_Tan": ((0.44, 0.37, 0.25), 0.06, 0.78),
    "Paint_Sand": ((0.48, 0.41, 0.29), 0.06, 0.78),
    "Paint_Olive": ((0.19, 0.22, 0.14), 0.06, 0.80),
    "Paint_Green": ((0.16, 0.21, 0.14), 0.06, 0.80),
    "Paint_Forest": ((0.14, 0.19, 0.13), 0.06, 0.80),
    "Paint_GreyGreen": ((0.20, 0.23, 0.19), 0.06, 0.78),
    "Paint_Drab": ((0.24, 0.23, 0.17), 0.06, 0.80),
    "Steel_Dark": ((0.13, 0.14, 0.15), 0.72, 0.50),
    "Gun_Metal": ((0.16, 0.17, 0.18), 0.84, 0.38),
    "Track": ((0.12, 0.11, 0.10), 0.62, 0.68),
    "Rubber": ((0.06, 0.06, 0.065), 0.00, 0.90),
    "Canvas": ((0.30, 0.27, 0.20), 0.00, 0.92),
    "Lens": ((0.05, 0.10, 0.14), 0.15, 0.08),
    "Window": ((0.06, 0.09, 0.11), 0.10, 0.10),
    "Lamp": ((0.85, 0.82, 0.72), 0.10, 0.15),
    "Lamp_Red": ((0.55, 0.04, 0.03), 0.05, 0.20),
    "Radar": ((0.34, 0.35, 0.33), 0.22, 0.58),
    "Jerrycan": ((0.20, 0.22, 0.15), 0.12, 0.72),
    "Bore": ((0.02, 0.02, 0.02), 0.10, 0.92),
    "Brass": ((0.58, 0.44, 0.18), 0.88, 0.32),
    "Copper_Band": ((0.64, 0.28, 0.16), 0.85, 0.35),
    "Shell_Olive": ((0.18, 0.21, 0.13), 0.15, 0.62),
    "Band_Yellow": ((0.68, 0.56, 0.10), 0.05, 0.55),
    "Charge_Black": ((0.05, 0.05, 0.05), 0.10, 0.75),
    "Rocket_White": ((0.68, 0.68, 0.66), 0.08, 0.52),
    "Rocket_Dark": ((0.15, 0.16, 0.17), 0.45, 0.55),
}

AO_SAMPLES = 40
AO_MAX_DIST = 2.2
DUST_HEIGHT_CAP = 2.2


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def fibonacci_hemisphere(n):
    dirs = []
    golden_angle = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(n):
        z = (i + 0.5) / n
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = golden_angle * i
        dirs.append(Vector((math.cos(theta) * r, math.sin(theta) * r, z)))
    return dirs


HEMI_DIRS = fibonacci_hemisphere(AO_SAMPLES)


def tangent_frame(normal):
    up = Vector((0.0, 0.0, 1.0)) if abs(normal.z) < 0.92 else Vector((1.0, 0.0, 0.0))
    t = up.cross(normal).normalized()
    b = normal.cross(t)
    return t, b, normal


def clean_materials(obj):
    """Rebuilds each material slot with clean PBR values and no tiny embedded maps."""
    for slot in obj.material_slots:
        mat = slot.material
        if mat is None:
            continue
        base_name = mat.name.split(".")[0]
        mat.name = base_name
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

        if base_name in MAT_PRESETS:
            rgb, metal, rough = MAT_PRESETS[base_name]
            bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
            bsdf.inputs["Metallic"].default_value = metal
            bsdf.inputs["Roughness"].default_value = rough
        else:
            bsdf.inputs["Base Color"].default_value = (0.25, 0.25, 0.24, 1.0)
            bsdf.inputs["Metallic"].default_value = 0.2
            bsdf.inputs["Roughness"].default_value = 0.72

    # Remove unused embedded images so exported GLBs stay lightweight.
    for img in list(bpy.data.images):
        if img.users == 0:
            bpy.data.images.remove(img)


def bake_vertex_ao_wear_height(obj):
    """Bakes R=geometric AO, G=convex edge wear, B=normalized height into COLOR_0."""
    mesh = obj.data

    # Build a welded working copy to detect true convex corners even across split-normal edges.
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
        n0, n1 = f0.normal, f1.normal
        dot = max(-1.0, min(1.0, n0.dot(n1)))
        angle = math.acos(dot)
        if angle < 0.40:
            continue
        # Convexity test: vector from f0 center to f1 center points opposite to n0.
        delta = f1.calc_center_median() - f0.calc_center_median()
        if delta.dot(n0) < -1e-4:
            strength = min(1.0, (angle - 0.35) / 1.05)
            for v in edge.verts:
                k = pos_key(v.co)
                if strength > wear_by_pos.get(k, 0.0):
                    wear_by_pos[k] = strength

    bm_weld.free()

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    bm.normal_update()

    min_z = min(v.co.z for v in bm.verts)
    max_z = max(v.co.z for v in bm.verts)
    height_ref = min(max(max_z - min_z, 0.8), DUST_HEIGHT_CAP)

    bvh = BVHTree.FromBMesh(bm)

    # Compute raycast ambient occlusion per vertex (with strong ground-plane bounce).
    vert_ao = [1.0] * len(bm.verts)
    vert_wear = [0.0] * len(bm.verts)
    eps = 0.015
    for v in bm.verts:
        vert_wear[v.index] = wear_by_pos.get(pos_key(v.co), 0.0)
        n = v.normal
        if n.length_squared < 1e-6:
            n = Vector((0.0, 0.0, 1.0))
        else:
            n = n.normalized()
        t, b, wn = tangent_frame(n)
        origin = v.co + wn * eps
        occluded = 0.0
        for d in HEMI_DIRS:
            ray_dir = (t * d.x + b * d.y + wn * d.z).normalized()
            hit_loc, _hit_n, _hit_idx, hit_dist = bvh.ray_cast(origin, ray_dir, AO_MAX_DIST)
            if hit_loc is not None:
                falloff = 1.0 - (hit_dist / AO_MAX_DIST)
                occluded += 0.42 + 0.58 * falloff
            elif ray_dir.z < -0.02:
                dist_ground = (min_z - origin.z) / ray_dir.z
                if 0.0 < dist_ground < AO_MAX_DIST:
                    falloff = 1.0 - (dist_ground / AO_MAX_DIST)
                    occluded += 0.82 * falloff
        ao = 1.0 - (occluded / AO_SAMPLES)
        vert_ao[v.index] = max(0.12, min(1.0, ao))

    bm.free()

    while mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes[0])
    col_attr = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = col_attr
    mesh.color_attributes.render_color_index = 0

    verts = mesh.vertices
    for poly in mesh.polygons:
        for loop_idx in poly.loop_indices:
            vi = mesh.loops[loop_idx].vertex_index
            z_norm = max(0.0, min(1.0, (verts[vi].co.z - min_z) / height_ref))
            col_attr.data[loop_idx].color = (vert_ao[vi], vert_wear[vi], z_norm, 1.0)
    mesh.validate(verbose=False)


def decimate_for_lod1(obj):
    """Selectively decimates each material group to preserve silhouettes while cutting wheels/tracks."""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    # Separate by material so each surface gets its own tailored decimation ratio.
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.separate(type="MATERIAL")
    bpy.ops.object.mode_set(mode="OBJECT")

    parts = [o for o in bpy.context.selected_objects if o.type == "MESH"]
    for part in parts:
        faces = len(part.data.polygons)
        if faces < LOD1_MIN_FACES_TO_DECIMATE:
            continue
        mat_name = part.material_slots[0].material.name if part.material_slots and part.material_slots[0].material else ""
        if mat_name in LOD1_RATIO_BY_MAT:
            ratio = LOD1_RATIO_BY_MAT[mat_name]
        elif mat_name.startswith("Paint_"):
            ratio = LOD1_PAINT_RATIO
        else:
            ratio = LOD1_DETAIL_RATIO

        bpy.ops.object.select_all(action="DESELECT")
        part.select_set(True)
        bpy.context.view_layer.objects.active = part

        # Merge tiny duplicate vertices before decimation so collapse works cleanly.
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=0.0005)
        bpy.ops.object.mode_set(mode="OBJECT")

        mod = part.modifiers.new(name="LodDecimate", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)

    # Rejoin all material parts into a single clean mesh.
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    if len(parts) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active

    # Restore crisp hard-surface armor creases after welding/decimation.
    bm = bmesh.new()
    bm.from_mesh(joined.data)
    bm.edges.ensure_lookup_table()
    bm.normal_update()
    sharp_edges = []
    for edge in bm.edges:
        if len(edge.link_faces) == 2:
            dot = max(-1.0, min(1.0, edge.link_faces[0].normal.dot(edge.link_faces[1].normal)))
            if math.acos(dot) > math.radians(40.0):
                sharp_edges.append(edge)
    if sharp_edges:
        bmesh.ops.split_edges(bm, edges=sharp_edges)
    bm.to_mesh(joined.data)
    bm.free()

    # Re-bake vertex AO/wear/height on the decimated mesh so shading matches LOD0 seamlessly.
    bake_vertex_ao_wear_height(joined)
    return joined


def count_tris(obj):
    mesh = obj.data
    mesh.calc_loop_triangles()
    return len(mesh.loop_triangles)


def world_bounds_gltf(obj):
    """Returns glTF Y-up size [x, y, z] from Blender Z-up object bounds."""
    corners = [obj.matrix_world @ Vector(c) for c in obj.bound_box]
    xs = [c.x for c in corners]
    ys = [c.y for c in corners]
    zs = [c.z for c in corners]
    # Blender Z-up -> glTF Y-up: size_x = X, size_y = Z, size_z = Y.
    return (max(xs) - min(xs), max(zs) - min(zs), max(ys) - min(ys))


def export_glb(obj, path, copyright_text):
    obj.data.validate(verbose=False)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(
        filepath=str(path),
        export_format="GLB",
        use_selection=True,
        export_apply=True,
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


def process_vehicle(role, src_filename):
    src_path = VEHICLES_DIR / src_filename
    if not src_path.exists():
        print(f"SKIP {role}: missing {src_path}")
        return None

    clear_scene()
    bpy.ops.import_scene.gltf(filepath=str(src_path))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not meshes:
        print(f"ERROR {role}: no mesh objects in {src_filename}")
        return None

    # Join if multiple meshes exist, keeping origin at (0,0,0).
    bpy.ops.object.select_all(action="DESELECT")
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = f"{role}_mesh"

    # Apply transforms so local geometry is in true metres (origin at ground).
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    tris_orig = count_tris(obj)
    size_orig = world_bounds_gltf(obj)
    clean_materials(obj)
    bake_vertex_ao_wear_height(obj)

    copyright_text = (
        "Derived from vinish.dev free 3D model (CC BY 4.0) with baked vertex AO/wear, "
        "PBR cleanup and decimated LOD1 for Aegis Protocol."
    )

    hq_path = VEHICLES_DIR / f"{role}_hq.glb"
    export_glb(obj, hq_path, copyright_text)
    tris_hq = count_tris(obj)
    size_hq = world_bounds_gltf(obj)

    lod_obj = decimate_for_lod1(obj)
    lod_obj.name = f"{role}_mesh_lod1"
    lod_path = VEHICLES_DIR / f"{role}_lod1.glb"
    export_glb(lod_obj, lod_path, copyright_text)
    tris_lod = count_tris(lod_obj)
    size_lod = world_bounds_gltf(lod_obj)

    pct = (100.0 * tris_lod / max(tris_hq, 1))
    print(
        f"OK {role:20s} | HQ={tris_hq:6d} tris ({hq_path.stat().st_size//1024:4d} KB) "
        f"| LOD1={tris_lod:6d} tris ({pct:4.1f}%, {lod_path.stat().st_size//1024:4d} KB) "
        f"| size={[round(v, 2) for v in size_hq]} -> {[round(v, 2) for v in size_lod]}"
    )
    return {
        "role": role,
        "tris_orig": tris_orig,
        "tris_hq": tris_hq,
        "tris_lod1": tris_lod,
        "lod1_pct": round(pct, 1),
        "size_orig": [round(v, 3) for v in size_orig],
        "size_hq": [round(v, 3) for v in size_hq],
        "size_lod1": [round(v, 3) for v in size_lod],
    }


def main():
    only = None
    if "--" in sys.argv:
        extra = sys.argv[sys.argv.index("--") + 1 :]
        if len(extra) >= 2 and extra[0] == "--only":
            only = set(extra[1].split(","))

    for role, filename in VEHICLES.items():
        if only is not None and role not in only:
            continue
        process_vehicle(role, filename)


if __name__ == "__main__":
    main()
