#!/usr/bin/env python3
"""Headless Blender pipeline to build single-material LOD1 fuselages + shadow proxies for helicopters.

Generates:
  - assets/models/aircraft/attack_helicopter_lod1.glb
  - assets/models/aircraft/utility_helicopter_lod1.glb

Each LOD1 GLB keeps only the decimated fuselage (~4.2k tris, 1 vertex-colored material
`Aircraft_LOD1`) plus a ~160-tri voxel-fused `ShadowProxy` mesh. `Main_Rotor` and `Tail_Rotor`
stay on the base scene so HeliAnimator spins them identically at all zoom levels.

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/optimize_aircraft_lod1.py
"""

from pathlib import Path

import bpy

ROOT = Path(__file__).resolve().parents[2]
AIRCRAFT_DIR = ROOT / "assets" / "models" / "aircraft"

# Match ModelLibrary._air_paint_spec matte military colors (linear RGB).
HELI_OVERRIDES = {
    "attack_helicopter": {
        "Paint_Olive": (0.033, 0.043, 0.030),
        "Paint_DarkGrey": (0.019, 0.024, 0.027),
        "Aluminium": (0.18, 0.19, 0.20),
        "Steel": (0.16, 0.17, 0.18),
    },
    "utility_helicopter": {
        "Paint_SeaGrey": (0.027, 0.033, 0.030),
        "Paint_DarkGrey": (0.015, 0.019, 0.019),
        "Aluminium": (0.18, 0.19, 0.20),
        "Steel": (0.16, 0.17, 0.18),
    },
}


def count_tris(obj):
    if obj is None or obj.type != "MESH":
        return 0
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def slot_base_color_linear(slot, overrides):
    if slot.material is None:
        return (0.05, 0.06, 0.05)
    name = slot.material.name.split(".")[0]
    if name in overrides:
        return overrides[name]
    if slot.material.node_tree:
        for n in slot.material.node_tree.nodes:
            if n.type == "BSDF_PRINCIPLED":
                c = n.inputs["Base Color"].default_value
                return (float(c[0]), float(c[1]), float(c[2]))
    return (0.06, 0.07, 0.06)


def make_mat(name, rough=0.84, metal=0.14):
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (1.0, 1.0, 1.0, 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def build_heli_lod1(src_name, dst_name, key):
    src_path = AIRCRAFT_DIR / src_name
    dst_path = AIRCRAFT_DIR / dst_name
    overrides = HELI_OVERRIDES[key]

    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(src_path))

    # Remove rotor nodes (they stay on the base LOD0 scene so HeliAnimator controls one set).
    for obj in list(bpy.data.objects):
        if "rotor" in obj.name.lower():
            bpy.data.objects.remove(obj, do_unlink=True)

    fuselages = [o for o in bpy.data.objects if o.type == "MESH"]
    if not fuselages:
        raise RuntimeError(f"No fuselage mesh found in {src_name}")
    body = fuselages[0]
    before_tris = count_tris(body)
    before_surfs = len(body.material_slots)

    # Bake per-face linear RGB color into vertex color COLOR_0 before merging materials.
    slot_cols = [slot_base_color_linear(s, overrides) for s in body.material_slots]
    mesh = body.data
    while mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes[0])
    vcol = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = vcol
    mesh.color_attributes.render_color_index = 0
    for poly in mesh.polygons:
        c = slot_cols[poly.material_index] if poly.material_index < len(slot_cols) else (0.05, 0.06, 0.05)
        for li in poly.loop_indices:
            vcol.data[li].color = (c[0], c[1], c[2], 1.0)
        poly.material_index = 0

    body_mat = make_mat("Aircraft_LOD1", rough=0.84, metal=0.14)
    shadow_mat = make_mat("Aircraft_Shadow_Proxy", rough=0.9, metal=0.0)
    mesh.materials.clear()
    mesh.materials.append(body_mat)

    # Decimate fuselage gently to ~32% (~4.5k tris) preserving silhouette & weapon pods.
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.001)
    bpy.ops.object.mode_set(mode="OBJECT")
    dec = body.modifiers.new(name="HeliLod1", type="DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = 0.30
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=dec.name)
    body.data.validate(verbose=False)
    body.data.update()

    # Build compact voxel shadow proxy (~160 tris) parented to fuselage.
    proxy = body.copy()
    proxy.data = body.data.copy()
    proxy.name = "ShadowProxy"
    proxy.data.name = "ShadowProxy_Mesh"
    bpy.context.collection.objects.link(proxy)
    proxy.parent = body
    proxy.matrix_parent_inverse = body.matrix_world.inverted()
    proxy.matrix_world = body.matrix_world.copy()
    bpy.ops.object.select_all(action="DESELECT")
    proxy.select_set(True)
    bpy.context.view_layer.objects.active = proxy
    rm = proxy.modifiers.new(name="ShadowRemesh", type="REMESH")
    rm.mode = "VOXEL"
    rm.voxel_size = 0.28
    bpy.ops.object.modifier_apply(modifier=rm.name)
    cur = count_tris(proxy)
    if cur > 160:
        d2 = proxy.modifiers.new(name="ShadowDec", type="DECIMATE")
        d2.decimate_type = "COLLAPSE"
        d2.ratio = max(0.005, min(1.0, 160.0 / float(max(cur, 1))))
        d2.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=d2.name)
    for v in proxy.data.vertices:
        v.co *= 0.98
    proxy.data.materials.clear()
    proxy.data.materials.append(shadow_mat)
    while proxy.data.color_attributes:
        proxy.data.color_attributes.remove(proxy.data.color_attributes[0])
    while proxy.data.uv_layers:
        proxy.data.uv_layers.remove(proxy.data.uv_layers[0])
    proxy.data.validate(verbose=False)
    proxy.data.update()

    after_tris = count_tris(body)
    sh_tris = count_tris(proxy)
    bpy.ops.export_scene.gltf(
        filepath=str(dst_path),
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_texcoords=False,
        export_normals=True,
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
        export_materials="EXPORT",
    )
    print(
        f"OK {dst_name:32s} surfs: {before_surfs:2d} -> 1 | "
        f"tris: {before_tris:5d} -> {after_tris:5d} (+{sh_tris:3d} shadow)"
    )


def main():
    build_heli_lod1("attack_helicopter.glb", "attack_helicopter_lod1.glb", "attack_helicopter")
    build_heli_lod1("utility_helicopter.glb", "utility_helicopter_lod1.glb", "utility_helicopter")


if __name__ == "__main__":
    main()
