#!/usr/bin/env python3
"""Headless Blender pipeline to optimize all vehicle LOD1 GLBs for 200-unit RTS battles.

For every vehicle role in assets/models/manifest.json:
1. Preserves exact node hierarchy (Hull, Turret, Gun, Muzzle, AaRadarBar, Wheel_*) and AABB.
2. Encodes each face's material slot index into TEXCOORD_0 (UV.x = (slot + 0.5) / 32.0) and
   merges all 6-15 materials on every mesh node into 1 single material (`Vehicle_LOD1_Atlas`)
   so each node submits 1 surface / 1 draw call sharing 1 ShaderMaterial per team across all roles.
3. Preserves baked COLOR_0 (R=AO, G=edge wear, B=height) intact via export_vertex_color="ACTIVE".
4. Builds ultra-low-poly voxel-fused shadow proxy child(ren) (`ShadowProxy` under Hull/root, and
   `TurretShadowProxy` under Turret when present, ~150-240 tris total) so LOD1 visible meshes
   can skip shadow casting and shadows cost ~98% fewer triangles and ~85% fewer draw calls.

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/optimize_vehicle_lod1.py -- \
      [--only role1,role2] [--from-head]
"""

import json
import subprocess
import sys
import tempfile
from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
MANIFEST_PATH = ROOT / "assets" / "models" / "manifest.json"
PALETTE_SIZE = 32

# Must match VehicleMaterials.LOD1_PALETTE_ORDER in scripts/gameplay/vehicle_materials.gd!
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
PALETTE_INDEX = {name: i for i, name in enumerate(PALETTE_ORDER)}
FALLBACK_IDX = PALETTE_INDEX["Steel_Dark"]

NON_PRIORITY_TARGET_RATIO = {
    "howitzer_sp": 0.52,
    "command_vehicle": 0.58,
    "tank_light": 0.58,
    "apc_tracked": 0.60,
}


def count_tris(obj):
    if obj is None or obj.type != "MESH":
        return 0
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def get_or_make_atlas_mat(name="Vehicle_LOD1_Atlas"):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    if nt is None:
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


def encode_palette_uv_and_merge_materials(obj, atlas_mat):
    """Encodes per-polygon material slot into UV.x and collapses all slots into 1 material."""
    mesh = obj.data
    if not mesh.polygons:
        return

    slot_to_pal = []
    for slot in obj.material_slots:
        if slot.material is None:
            slot_to_pal.append(FALLBACK_IDX)
            continue
        base_name = slot.material.name.split(".")[0]
        slot_to_pal.append(PALETTE_INDEX.get(base_name, FALLBACK_IDX))

    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv_layer = mesh.uv_layers.active.data

    for poly in mesh.polygons:
        mi = poly.material_index
        pal_idx = slot_to_pal[mi] if mi < len(slot_to_pal) else FALLBACK_IDX
        u = (float(pal_idx) + 0.5) / float(PALETTE_SIZE)
        for loop_idx in poly.loop_indices:
            uv_layer[loop_idx].uv = (u, 0.5)
        poly.material_index = 0

    mesh.materials.clear()
    mesh.materials.append(atlas_mat)
    if mesh.color_attributes:
        mesh.color_attributes.active_color = mesh.color_attributes[0]
        mesh.color_attributes.render_color_index = 0
    mesh.validate(verbose=False)
    mesh.update()


def maybe_decimate(obj, ratio):
    if ratio >= 0.99 or len(obj.data.polygons) < 300:
        return
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.0008)
    bpy.ops.object.mode_set(mode="OBJECT")
    mod = obj.modifiers.new(name="PerfDecimate", type="DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = max(0.15, min(1.0, ratio))
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.data.validate(verbose=False)
    obj.data.update()


def make_shadow_proxy(src_obj, proxy_name, target_tris, voxel_size, shadow_mat, parent_obj):
    """Creates a tiny watertight voxel-fused shadow proxy mesh parented to `parent_obj`."""
    cur_tris = count_tris(src_obj)
    if cur_tris == 0:
        return None
    dup = src_obj.copy()
    dup.data = src_obj.data.copy()
    dup.name = proxy_name
    dup.data.name = proxy_name + "_Mesh"
    bpy.context.collection.objects.link(dup)
    dup.parent = parent_obj
    dup.matrix_parent_inverse = parent_obj.matrix_world.inverted()
    dup.matrix_world = src_obj.matrix_world.copy()

    bpy.ops.object.select_all(action="DESELECT")
    dup.select_set(True)
    bpy.context.view_layer.objects.active = dup

    # Voxel remesh fuses all disconnected track links/wheels into one clean silhouette shell.
    rm = dup.modifiers.new(name="ShadowRemesh", type="REMESH")
    rm.mode = "VOXEL"
    rm.voxel_size = voxel_size
    rm.adaptivity = 0.0
    bpy.ops.object.modifier_apply(modifier=rm.name)

    after_remesh = count_tris(dup)
    if after_remesh > target_tris:
        dec = dup.modifiers.new(name="ShadowDecimate", type="DECIMATE")
        dec.decimate_type = "COLLAPSE"
        dec.ratio = max(0.005, min(1.0, float(target_tris) / float(max(after_remesh, 1))))
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=dec.name)

    # Slightly shrink proxy inward (2%) so it never protrudes past the visible hull AABB.
    for v in dup.data.vertices:
        v.co *= 0.98

    dup.data.materials.clear()
    dup.data.materials.append(shadow_mat)
    while dup.data.color_attributes:
        dup.data.color_attributes.remove(dup.data.color_attributes[0])
    while dup.data.uv_layers:
        dup.data.uv_layers.remove(dup.data.uv_layers[0])
    dup.data.validate(verbose=False)
    dup.data.update()
    return dup


def process_lod1(role, lod1_rel_path, from_head=False):
    lod1_path = ROOT / lod1_rel_path
    if not lod1_path.exists():
        print(f"SKIP {role}: missing {lod1_rel_path}")
        return

    src_path = lod1_path
    tmp_file = None
    if from_head:
        raw = subprocess.check_output(["git", "show", f"HEAD:{lod1_rel_path}"], cwd=str(ROOT))
        tmp_file = tempfile.NamedTemporaryFile(suffix=".glb", delete=False)
        tmp_file.write(raw)
        tmp_file.close()
        src_path = Path(tmp_file.name)

    try:
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=str(src_path))
    finally:
        if tmp_file is not None:
            Path(tmp_file.name).unlink(missing_ok=True)

    for obj in list(bpy.data.objects):
        if obj.name.startswith("ShadowProxy") or obj.name.startswith("TurretShadowProxy"):
            bpy.data.objects.remove(obj, do_unlink=True)

    mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]
    if not mesh_objs:
        print(f"WARN {role}: no meshes in {lod1_rel_path}")
        return

    already_atlas = all(
        len(o.material_slots) == 1
        and o.material_slots[0].material is not None
        and o.material_slots[0].material.name.split(".")[0] == "Vehicle_LOD1_Atlas"
        for o in mesh_objs
    )
    if already_atlas:
        print(f"SKIP {role}: {lod1_rel_path} already uses Vehicle_LOD1_Atlas (pass --from-head to rebuild)")
        return

    before_surfs = sum(max(1, len(o.material_slots)) for o in mesh_objs)
    before_tris = sum(count_tris(o) for o in mesh_objs)

    atlas_mat = get_or_make_atlas_mat("Vehicle_LOD1_Atlas")
    shadow_mat = get_or_make_atlas_mat("Vehicle_Shadow_Proxy")

    extra_ratio = NON_PRIORITY_TARGET_RATIO.get(role, 1.0)
    for o in mesh_objs:
        encode_palette_uv_and_merge_materials(o, atlas_mat)
        if extra_ratio < 0.99 and o.name != "Gun":
            maybe_decimate(o, extra_ratio)

    hull_obj = next((o for o in mesh_objs if o.name == "Hull"), None)
    turret_obj = next((o for o in mesh_objs if o.name == "Turret"), None)
    if hull_obj is not None:
        make_shadow_proxy(hull_obj, "ShadowProxy", 150, 0.24, shadow_mat, hull_obj)
    else:
        primary = max(mesh_objs, key=count_tris)
        make_shadow_proxy(primary, "ShadowProxy", 180, 0.24, shadow_mat, primary)
    if turret_obj is not None:
        make_shadow_proxy(turret_obj, "TurretShadowProxy", 70, 0.20, shadow_mat, turret_obj)

    after_meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    vis_meshes = [o for o in after_meshes if "ShadowProxy" not in o.name]
    sh_meshes = [o for o in after_meshes if "ShadowProxy" in o.name]
    after_surfs = sum(max(1, len(o.material_slots)) for o in vis_meshes)
    after_tris = sum(count_tris(o) for o in vis_meshes)
    sh_tris = sum(count_tris(o) for o in sh_meshes)
    has_vcol = all(bool(o.data.color_attributes) for o in vis_meshes)

    bpy.ops.export_scene.gltf(
        filepath=str(lod1_path),
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_texcoords=True,
        export_normals=True,
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
        export_materials="EXPORT",
    )
    print(
        f"OK {role:20s} surfs: {before_surfs:2d} -> {after_surfs:2d} | "
        f"tris: {before_tris:5d} -> {after_tris:5d} (+{sh_tris:3d} shadow) | vcol={has_vcol}"
    )


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    only = None
    from_head = "--from-head" in argv
    if "--only" in argv:
        idx = argv.index("--only")
        if idx + 1 < len(argv):
            only = set(argv[idx + 1].split(","))

    manifest = json.loads(MANIFEST_PATH.read_text())
    processed_paths = set()
    for role, entry in manifest.items():
        if not isinstance(entry, dict):
            continue
        p = entry.get("path", "")
        if not p.startswith("res://assets/models/vehicles/"):
            continue
        if only is not None and role not in only:
            continue
        lp = entry.get("lod1", "")
        if not lp.startswith("res://"):
            continue
        rel = lp.replace("res://", "")
        if rel in processed_paths:
            continue
        processed_paths.add(rel)
        process_lod1(role, rel, from_head=from_head)


if __name__ == "__main__":
    main()
