#!/usr/bin/env python3
"""Headless Blender pipeline to split single-mesh vehicle GLBs into Hull / Turret / Gun nodes.

Reads upgraded `<role>_hq.glb` and `<role>_lod1.glb` without overwriting them and writes:
  - `assets/models/vehicles/<role>_turret_hq.glb`
  - `assets/models/vehicles/<role>_turret_lod1.glb`

Each exported GLB contains:
  - `Hull`   (MeshInstance3D at origin 0,0,0)
  - `Turret` (MeshInstance3D pivoted at the turret ring, rotates about Y)
    - `Gun`  (child MeshInstance3D of Turret, pivoted at the trunnion, recoils along -Z)
      - `Muzzle` (Empty at barrel tip for muzzle flash and tracer origin)

Preserves all vertex normals, UVs, material slots, and baked COLOR_0 (AO/wear/height).

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/split_turrets.py -- [--only role1,role2]
"""

import sys
from collections import defaultdict
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

ROOT = Path(__file__).resolve().parents[2]
VEHICLES_DIR = ROOT / "assets" / "models" / "vehicles"

# Coordinate note:
#   glTF (Y-up, +Z forward) <-> Blender (Z-up, -Y forward):
#     blender_x = gltf_x
#     blender_y = -gltf_z
#     blender_z = gltf_y
# All pivot/muzzle coordinates and predicate bounds below are expressed in glTF Y-up space.


def gltf_to_blender(pt):
    return Vector((pt[0], -pt[2], pt[1]))


def classify_mbt(comp):
    """Abrams (tank_urban) and T-90M (tank_heavy)."""
    if comp["max_z"] > 5.0 and comp["min_y"] >= 2.10:
        return "gun"
    if comp["min_y"] >= 1.905 and comp["max_y"] > 1.96:
        return "turret"
    return "hull"


def classify_ifv(comp):
    """Tracked IFV (offset turret at x=+0.30, driver & troop hatches on hull roof)."""
    if comp["max_z"] > 2.0 and comp["min_y"] >= 1.95 and comp["min_x"] >= 0.15 and comp["max_x"] <= 0.45:
        return "gun"
    if comp["min_y"] >= 1.76 and comp["max_y"] > 1.88:
        return "turret"
    return "hull"


def classify_aa_vehicle(comp):
    """Tracked twin-autocannon AA vehicle (Pantsir-S1 / Gepard-style)."""
    if comp["min_y"] >= 2.38 and comp["max_z"] > 1.5 and (comp["min_x"] >= 1.35 or comp["max_x"] <= -1.35):
        return "gun"
    if comp["min_y"] >= 1.80 and comp["max_y"] > 1.85:
        return "turret"
    return "hull"


def classify_aa_vehicle_us(comp):
    """8x8 fire support / M-SHORAD vehicle (rear hull jerrycans stay on hull)."""
    if comp["min_y"] >= 2.15 and comp["max_z"] > 3.0:
        return "gun"
    if comp["min_y"] >= 1.92 and comp["max_y"] > 1.96 and comp["min_z"] > -2.90:
        return "turret"
    return "hull"


def classify_howitzer_sp(comp):
    """Self-propelled howitzer (rear turret; front hull travel lock stays on hull)."""
    if comp["min_y"] >= 2.05 and comp["max_z"] > 5.0:
        return "gun"
    is_travel_lock = comp["min_z"] > 2.5 and comp["max_z"] < 3.3 and comp["max_y"] < 2.3
    if comp["min_y"] >= 1.80 and comp["max_y"] > 1.85 and not is_travel_lock:
        return "turret"
    return "hull"


def classify_rocket_artillery(comp):
    """6x6 rocket launcher truck (rear rotating pod; front cab stays on hull)."""
    if comp["min_y"] >= 1.42 and comp["max_z"] < 0.5:
        return "gun"
    if comp["min_y"] >= 1.29 and comp["max_z"] < 0.5:
        return "turret"
    return "hull"


def classify_recon(comp):
    """4x4 scout car with roof MG turret (rear hull antenna stays on hull)."""
    if comp["min_y"] >= 1.94 and comp["max_z"] > 0.15 and abs(comp["min_x"]) < 0.15 and abs(comp["max_x"]) < 0.15:
        return "gun"
    if comp["min_y"] >= 1.74 and comp["min_z"] > -1.30:
        return "turret"
    return "hull"


TURRET_SPECS = {
    "tank_urban": {
        "turret_pivot": (0.0, 1.91, -0.45),
        "gun_pivot": (0.0, 2.34, 1.90),
        "muzzle": (0.0, 2.34, 7.22),
        "classify": classify_mbt,
    },
    "tank_heavy": {
        "turret_pivot": (0.0, 1.91, -0.45),
        "gun_pivot": (0.0, 2.34, 1.90),
        "muzzle": (0.0, 2.34, 7.22),
        "classify": classify_mbt,
    },
    "ifv": {
        "turret_pivot": (0.30, 1.77, -0.28),
        "gun_pivot": (0.30, 2.07, 0.85),
        "muzzle": (0.30, 2.07, 3.52),
        "classify": classify_ifv,
    },
    "aa_vehicle": {
        "turret_pivot": (0.0, 1.81, -0.55),
        "gun_pivot": (0.0, 2.45, 0.12),
        "muzzle": (0.0, 3.60, 2.40),
        "classify": classify_aa_vehicle,
    },
    "aa_vehicle_us": {
        "turret_pivot": (0.0, 1.93, -0.70),
        "gun_pivot": (0.0, 2.29, 1.05),
        "muzzle": (0.0, 2.29, 5.72),
        "classify": classify_aa_vehicle_us,
    },
    "howitzer_sp": {
        "turret_pivot": (0.0, 1.81, -1.60),
        "gun_pivot": (0.0, 2.36, 0.55),
        "muzzle": (0.0, 2.28, 7.52),
        "classify": classify_howitzer_sp,
    },
    "rocket_artillery": {
        "turret_pivot": (0.0, 1.43, -2.50),
        "gun_pivot": (0.0, 2.20, -2.50),
        "muzzle": (0.0, 3.20, 0.04),
        "classify": classify_rocket_artillery,
    },
    "recon": {
        "turret_pivot": (0.0, 1.75, -0.50),
        "gun_pivot": (0.0, 2.00, 0.12),
        "muzzle": (0.0, 2.00, 1.10),
        "classify": classify_recon,
    },
}


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def classify_polygons(mesh, classify_fn):
    """Groups faces into welded connected components and assigns each face to hull/turret/gun.

    Uses spatial quantization (5 mm) for connectivity so split-normal edges stay glued
    together as whole solid parts, without altering original mesh vertices or attributes.
    """
    verts = mesh.vertices
    polys = mesh.polygons
    n_polys = len(polys)
    if n_polys == 0:
        return {"hull": [], "turret": [], "gun": []}

    # Quantized vertex position -> list of polygon indices touching that 3D point.
    key_to_polys = defaultdict(list)
    poly_keys = []
    for p in polys:
        keys = []
        for vi in p.vertices:
            co = verts[vi].co
            k = (round(co.x * 200.0), round(co.y * 200.0), round(co.z * 200.0))
            keys.append(k)
            key_to_polys[k].append(p.index)
        poly_keys.append(keys)

    visited = [False] * n_polys
    groups = {"hull": [], "turret": [], "gun": []}

    for start in range(n_polys):
        if visited[start]:
            continue
        stack = [start]
        visited[start] = True
        comp_polys = []
        while stack:
            cur = stack.pop()
            comp_polys.append(cur)
            for k in poly_keys[cur]:
                for nb in key_to_polys[k]:
                    if not visited[nb]:
                        visited[nb] = True
                        stack.append(nb)

        min_x = min_y = min_z = 1e9
        max_x = max_y = max_z = -1e9
        for pi in comp_polys:
            for vi in polys[pi].vertices:
                co = verts[vi].co
                # Convert Blender Z-up -> glTF Y-up: x=x, y=z, z=-y.
                gx, gy, gz = co.x, co.z, -co.y
                if gx < min_x:
                    min_x = gx
                if gx > max_x:
                    max_x = gx
                if gy < min_y:
                    min_y = gy
                if gy > max_y:
                    max_y = gy
                if gz < min_z:
                    min_z = gz
                if gz > max_z:
                    max_z = gz

        bucket = classify_fn(
            {
                "min_x": min_x,
                "max_x": max_x,
                "min_y": min_y,
                "max_y": max_y,
                "min_z": min_z,
                "max_z": max_z,
                "face_count": len(comp_polys),
            }
        )
        groups[bucket].extend(comp_polys)

    return groups


def make_part_object(src_obj, name, keep_indices, pivot_bl):
    """Creates a clean mesh object containing only `keep_indices`, shifted by `-pivot_bl`."""
    keep_set = set(keep_indices)
    new_obj = src_obj.copy()
    new_obj.data = src_obj.data.copy()
    new_obj.name = name
    new_obj.data.name = f"{name}_Mesh"
    bpy.context.collection.objects.link(new_obj)

    bm = bmesh.new()
    bm.from_mesh(new_obj.data)
    bm.faces.ensure_lookup_table()
    drop_faces = [f for f in bm.faces if f.index not in keep_set]
    if drop_faces:
        bmesh.ops.delete(bm, geom=drop_faces, context="FACES")
    orphan_verts = [v for v in bm.verts if not v.link_faces]
    if orphan_verts:
        bmesh.ops.delete(bm, geom=orphan_verts, context="VERTS")
    if pivot_bl.length_squared > 0.0:
        for v in bm.verts:
            v.co -= pivot_bl
    bm.to_mesh(new_obj.data)
    bm.free()

    new_obj.data.update()
    new_obj.data.validate(verbose=False)
    return new_obj


def count_tris(obj):
    if obj is None or obj.type != "MESH":
        return 0
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def split_file(role, suffix, spec):
    src_path = VEHICLES_DIR / f"{role}_{suffix}.glb"
    dst_path = VEHICLES_DIR / f"{role}_turret_{suffix}.glb"
    if not src_path.exists():
        print(f"SKIP {role}_{suffix}: missing {src_path}")
        return False

    clear_scene()
    bpy.ops.import_scene.gltf(filepath=str(src_path))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not meshes:
        print(f"ERROR {role}_{suffix}: no mesh in {src_path}")
        return False

    bpy.ops.object.select_all(action="DESELECT")
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    src_obj = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    orig_tris = count_tris(src_obj)
    groups = classify_polygons(src_obj.data, spec["classify"])
    if not groups["hull"] or not groups["turret"]:
        print(
            f"ERROR {role}_{suffix}: bad split hull={len(groups['hull'])} "
            f"turret={len(groups['turret'])} gun={len(groups['gun'])}"
        )
        return False

    turret_pivot = gltf_to_blender(spec["turret_pivot"])
    gun_pivot = gltf_to_blender(spec["gun_pivot"])
    muzzle_pt = gltf_to_blender(spec["muzzle"])

    hull_obj = make_part_object(src_obj, "Hull", groups["hull"], Vector((0.0, 0.0, 0.0)))
    hull_obj.location = Vector((0.0, 0.0, 0.0))

    turret_obj = make_part_object(src_obj, "Turret", groups["turret"], turret_pivot)
    turret_obj.location = turret_pivot

    export_objs = [hull_obj, turret_obj]
    gun_obj = None
    if groups["gun"]:
        gun_obj = make_part_object(src_obj, "Gun", groups["gun"], gun_pivot)
        gun_obj.parent = turret_obj
        gun_obj.location = gun_pivot - turret_pivot
        export_objs.append(gun_obj)

        muzzle = bpy.data.objects.new("Muzzle", None)
        bpy.context.collection.objects.link(muzzle)
        muzzle.parent = gun_obj
        muzzle.location = muzzle_pt - gun_pivot
        export_objs.append(muzzle)
    else:
        muzzle = bpy.data.objects.new("Muzzle", None)
        bpy.context.collection.objects.link(muzzle)
        muzzle.parent = turret_obj
        muzzle.location = muzzle_pt - turret_pivot
        export_objs.append(muzzle)

    # Remove the unsplit source mesh before export.
    bpy.data.objects.remove(src_obj, do_unlink=True)

    bpy.ops.object.select_all(action="DESELECT")
    for o in export_objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = hull_obj

    copyright_text = (
        "Derived from vinish.dev free 3D model (CC BY 4.0) with baked vertex AO/wear, "
        "PBR cleanup, decimated LOD1, and separated Hull/Turret/Gun hierarchy for Aegis Protocol."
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

    h_tris = count_tris(hull_obj)
    t_tris = count_tris(turret_obj)
    g_tris = count_tris(gun_obj)
    total = h_tris + t_tris + g_tris
    print(
        f"OK {role:18s} {suffix:4s} | orig={orig_tris:6d} -> "
        f"Hull={h_tris:6d} + Turret={t_tris:5d} + Gun={g_tris:4d} = {total:6d} "
        f"({dst_path.stat().st_size // 1024:4d} KB)"
    )
    return True


def main():
    only = None
    if "--" in sys.argv:
        extra = sys.argv[sys.argv.index("--") + 1 :]
        if len(extra) >= 2 and extra[0] == "--only":
            only = set(extra[1].split(","))

    for role, spec in TURRET_SPECS.items():
        if only is not None and role not in only:
            continue
        split_file(role, "hq", spec)
        split_file(role, "lod1", spec)


if __name__ == "__main__":
    main()
