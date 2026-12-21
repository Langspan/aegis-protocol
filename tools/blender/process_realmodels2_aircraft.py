#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 4 realmodels2 vetted Sketchfab aircraft GLBs
into Aegis Protocol game-ready LOD0 and single-surface LOD1 + ShadowProxy assets.

Processed roles:
  - ah1z    <- ah1z  (USMC Bell AH-1Z Viper, CC BY 4.0, Main_Rotor + Tail_Rotor)
  - mi28nm  <- mi28n (Russian Mil Mi-28N Havoc, CC BY 4.0, Main_Rotor + Tail_Rotor)
  - j20     <- j20   (PLAAF Chengdu J-20 Mighty Dragon, CC0 1.0, textured stealth camo)
  - su22    <- su17  (Sukhoi Su-17/Su-22 Fitter, CC BY 4.0, swing-wing tactical camo)

Usage:
  blender -b -P tools/blender/process_realmodels2_aircraft.py -- [--only role1,role2]
"""

import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from process_realmodels1_aircraft import (
    _add_team_wing_stripes,
    _build_textured_aircraft_lod1_and_proxy,
    _decimate_preserve_uv,
    _export_textured_glb,
    _level_coaxial_rotor,
    _strip_unused_roughness_to_clean_pbr,
)
from process_sketchfab_aircraft import (
    AIR_MATS,
    assign_air_mat,
    build_aircraft_lod1_and_proxy,
    get_air_mat,
)
from process_sketchfab_vehicles import (
    bake_cross_part_color0,
    count_tris,
    decimate_obj,
    export_scene_glb,
    fix_outward_normals,
    import_clean,
    join_objects,
    normalize_scale_and_ground,
    parent_keep_world,
    repivot_object,
    split_mesh_by_predicate,
    split_sharp_edges,
    total_tris,
    world_aabb,
)

ROOT = Path(__file__).resolve().parents[2]
AIRCRAFT_DIR = ROOT / "assets" / "models" / "aircraft"
SRC_DIR = Path(
    os.environ.get(
        "SF_DL2_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl2",
    )
)

# Extra linear RGB colors for LOD1 vertex-color baking on desert-camo Su-22 / USMC AH-1Z
AIR_MATS.setdefault("Paint_Tan", ((0.30, 0.25, 0.16), 0.12, 0.72))
AIR_MATS.setdefault("Canopy_Glass", ((0.02, 0.035, 0.048), 0.38, 0.10))
AIR_MATS.setdefault("Team_Stripe", ((0.18, 0.20, 0.22), 0.10, 0.64))


def _import_evaluated_armature_glb(src_glb, rot_z_deg=0.0, drop_names=()):
    """Imports a rigged glTF/GLB, evaluates its Armature deformation into clean static meshes,
    applies world transform + optional Z rotation, and drops the Armature and helper meshes."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(src_glb))
    dg = bpy.context.evaluated_depsgraph_get()
    rot_m = Matrix.Rotation(math.radians(rot_z_deg), 4, "Z") if rot_z_deg != 0.0 else Matrix.Identity(4)

    baked_objs = []
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            continue
        if o.name in drop_names or o.data.name in drop_names:
            continue
        eo = o.evaluated_get(dg)
        tmp_mesh = eo.to_mesh()
        new_mesh = bpy.data.meshes.new(name=o.data.name + "_baked")
        new_mesh.from_pydata(
            [rot_m @ (eo.matrix_world @ v.co) for v in tmp_mesh.vertices],
            [],
            [list(p.vertices) for p in tmp_mesh.polygons],
        )
        new_mesh.validate(verbose=False)
        new_mesh.update()
        # Preserve materials
        for mat in tmp_mesh.materials:
            new_mesh.materials.append(mat)
        for idx, p in enumerate(tmp_mesh.polygons):
            if idx < len(new_mesh.polygons):
                new_mesh.polygons[idx].material_index = p.material_index
        neg_det = (rot_m @ eo.matrix_world).determinant() < 0.0
        eo.to_mesh_clear()

        new_obj = bpy.data.objects.new(o.data.name, new_mesh)
        bpy.context.collection.objects.link(new_obj)
        if neg_det:
            bm = bmesh.new()
            bm.from_mesh(new_obj.data)
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
            bm.to_mesh(new_obj.data)
            bm.free()
            new_obj.data.update()
        baked_objs.append(new_obj)

    for o in list(bpy.data.objects):
        if o not in baked_objs:
            bpy.data.objects.remove(o, do_unlink=True)
    return baked_objs


# ---------------------------------------------------------------------------
# 1. USMC Bell AH-1Z Viper (DevPoly3D, CC BY 4.0) -> ah1z
# ---------------------------------------------------------------------------
def build_ah1z():
    DROP_INTERNAL = ("Plane.040_Internal_0", "Cube.026_Internal_0")
    # Nose already faces -Y in Blender (glTF +Z)
    meshes = import_clean(
        SRC_DIR / "ah1z" / "model.glb",
        rot_z_deg=0.0,
        drop_pred=lambda o: o.name in DROP_INTERNAL,
    )
    normalize_scale_and_ground(meshes, target_len_y=17.75)

    EXHAUST_NAMES = {
        "Cylinder.017_Metal_0",
        "Cube.024_Metal_0",
        "Cylinder.018_MainBody_0",
        "Cylinder.013_Metal_0",
    }
    GLASS_NAMES = {"Plane.021_Glass_0", "Sphere.001_Glass_0", "Sphere.002_Glass_0"}
    DARK_METAL_NAMES = {
        "Cylinder_MainBody_0",
        "Cylinder.005_Metal_0",
        "Cylinder.004_MainBody_0",
        "Cylinder.095_Metal_0",
        "Cylinder.094_MainBody_0",
        "Cube.021_MainBody_0",
    }

    hull_parts, main_rotor_parts, tail_rotor_parts = [], [], []
    mast_obj = None

    for o in meshes:
        nm = o.name
        mname = (
            o.material_slots[0].material.name.lower()
            if o.material_slots and o.material_slots[0].material
            else ""
        )
        tris = count_tris(o)

        if nm == "Cube.007_MainBody_0":
            assign_air_mat(o, "Blade")
            decimate_obj(o, 3200, merge_thresh=0.003)
            main_rotor_parts.append(o)
        elif nm == "pCube98.001_MainBody_0":
            assign_air_mat(o, "Blade")
            tail_rotor_parts.append(o)
        elif nm in GLASS_NAMES or "glass" in mname:
            assign_air_mat(o, "Glass")
            hull_parts.append(o)
        elif nm in EXHAUST_NAMES:
            assign_air_mat(o, "Exhaust")
            if tris > 700:
                decimate_obj(o, 550, merge_thresh=0.004)
            hull_parts.append(o)
        elif nm == "Cylinder.092_MainBody_0":
            # Stub wings + rocket pods + Hellfire rails (56.5k raw -> ~8.0k crisp silhouette)
            assign_air_mat(o, "Paint_DarkGrey")
            decimate_obj(o, 8000, merge_thresh=0.004)
            hull_parts.append(o)
        elif nm == "Plane.008_MainBody_0":
            # Primary sleek tandem fuselage
            assign_air_mat(o, "Paint_SeaGrey")
            if tris > 8500:
                decimate_obj(o, 8000, merge_thresh=0.002)
            hull_parts.append(o)
        elif nm == "Sphere_MainBody_0":
            # Nose TSS sensor turret ball
            assign_air_mat(o, "Paint_DarkGrey")
            decimate_obj(o, 900, merge_thresh=0.003)
            hull_parts.append(o)
        elif nm == "Cylinder.004_MainBody_0":
            # Stationary rotor mast shaft
            assign_air_mat(o, "Dark_Metal")
            decimate_obj(o, 900, merge_thresh=0.003)
            mast_obj = o
            hull_parts.append(o)
        elif nm in DARK_METAL_NAMES or "metal" in mname:
            assign_air_mat(o, "Dark_Metal")
            if tris > 950:
                decimate_obj(o, 800, merge_thresh=0.003)
            hull_parts.append(o)
        else:
            assign_air_mat(o, "Paint_SeaGrey")
            if tris > 1800:
                decimate_obj(o, 1400, merge_thresh=0.003)
            hull_parts.append(o)

    if mast_obj is not None:
        mx0, mx1, my0, my1, mz0, mz1 = world_aabb([mast_obj])
        hub_x = (mx0 + mx1) * 0.5
        hub_y = (my0 + my1) * 0.5
    else:
        hub_x, hub_y = 0.0, 0.0

    fuse = join_objects(hull_parts, "Hull")
    main_rotor = join_objects(main_rotor_parts, "Main_Rotor")
    tail_rotor = join_objects(tail_rotor_parts, "Tail_Rotor")

    if count_tris(fuse) > 29000:
        decimate_obj(fuse, 27500, merge_thresh=0.003)

    if main_rotor is not None:
        rx0, rx1, ry0, ry1, rz0, rz1 = world_aabb([main_rotor])
        if mast_obj is None:
            hub_x, hub_y = (rx0 + rx1) * 0.5, (ry0 + ry1) * 0.5
        hub_zs = [
            v.co.z
            for v in main_rotor.data.vertices
            if (v.co.x - hub_x) ** 2 + (v.co.y - hub_y) ** 2 < 0.8
        ]
        hub_z = (min(hub_zs) + max(hub_zs)) * 0.5 if hub_zs else (rz0 + rz1) * 0.5
        pivot = Vector((hub_x, hub_y, hub_z))
        _level_coaxial_rotor(main_rotor, pivot)
        repivot_object(main_rotor, pivot)
        parent_keep_world(main_rotor, fuse)

    if tail_rotor is not None:
        tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([tail_rotor])
        tpivot = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, (tz0 + tz1) * 0.5))
        repivot_object(tail_rotor, tpivot)
        parent_keep_world(tail_rotor, fuse)

    all_objs = [o for o in (fuse, main_rotor, tail_rotor) if o is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 40000:
        raise RuntimeError(f"ah1z exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'AH-1Z Viper Attack Helicopter – Military Gunship' by DevPoly3D "
        "(https://sketchfab.com/3d-models/ah-1z-viper-attack-helicopter-military-gunship-5dcf02be61c44d6badfca44f71765958, "
        "CC BY 4.0); scaled to 17.75m +Z forward, removed hidden cockpit interior, separated "
        "Main_Rotor and Tail_Rotor around hub pivots, decimated 124.8k -> <=34k LOD0, assigned "
        "USMC AircraftMaterials vehicle_pbr slots, baked COLOR_0, built single-surface LOD1 + "
        "ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "ah1z_hq.glb"
    lod1_path = AIRCRAFT_DIR / "ah1z_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(fuse, lod1_path, 0.44, cr)
    print(
        f"OK ah1z                 | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "ah1z",
        "path": "res://assets/models/aircraft/ah1z_hq.glb",
        "lod1": "res://assets/models/aircraft/ah1z_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 2. Russian Mil Mi-28N Havoc (Rukh3D, CC BY 4.0) -> mi28nm
# ---------------------------------------------------------------------------
def build_mi28nm():
    # Evaluate rigged Armature pose into static meshes; drop stray Icosphere & hidden interior
    meshes = _import_evaluated_armature_glb(
        SRC_DIR / "mi28n" / "model.glb",
        rot_z_deg=0.0,
        drop_names=("Icosphere", "Default_inter_0"),
    )

    # Straighten slewed chin 30mm cannon (gun_Body_0) around its nose mount so it aims -Y forward
    gun_obj = next((o for o in meshes if o.name.startswith("gun_Body")), None)
    if gun_obj is not None and gun_obj.data.vertices:
        # Gun pivot sits near Bone.005_05 (-0.002, -0.934) in pre-normalized coordinates;
        # tip is the frontmost (min-Y) vertex.
        tip = min((v.co for v in gun_obj.data.vertices), key=lambda c: c.y)
        base = Vector((-0.002, -0.934, tip.z))
        d = tip - base
        cur_ang = math.atan2(d.y, d.x)
        # Desired direction is -Y (-pi/2)
        delta_z = (-math.pi * 0.5) - cur_ang
        if abs(delta_z) > 0.02 and abs(delta_z) < 1.2:
            rm = Matrix.Rotation(delta_z, 4, "Z")
            for v in gun_obj.data.vertices:
                rel = v.co - base
                v.co = base + (rm @ rel)
            gun_obj.data.update()

    # Scale to real-world Mi-28N total length (rotor turning ~20.2 m, fuselage ~16.5 m)
    normalize_scale_and_ground(meshes, target_len_y=20.20)

    hull_parts, main_rotor_parts, tail_rotor_parts = [], [], []
    for o in meshes:
        nlow = o.name.lower()
        if nlow.startswith("rotor_body"):
            assign_air_mat(o, "Blade")
            main_rotor_parts.append(o)
        elif nlow.startswith("tail_rotor"):
            assign_air_mat(o, "Blade")
            tail_rotor_parts.append(o)
        elif nlow.startswith("glass"):
            assign_air_mat(o, "Glass")
            hull_parts.append(o)
        elif nlow.startswith("gun_body"):
            assign_air_mat(o, "Dark_Metal")
            hull_parts.append(o)
        else:
            # Split landing gear wheels at bottom (Z < 0.72 m) for Tyre shading
            tyre_o, body_o = split_mesh_by_predicate(
                o, lambda c, p: c.z < 0.72, "Mi28Wheels", "Mi28Body"
            )
            if tyre_o is not None:
                assign_air_mat(tyre_o, "Tyre")
                hull_parts.append(tyre_o)
            if body_o is not None:
                # Assign VKS dark slate-grey armor + dark-metal exhausts/pylons
                assign_air_mat(body_o, "Paint_DarkGrey")
                hull_parts.append(body_o)

    fuse = join_objects(hull_parts, "Hull")
    main_rotor = join_objects(main_rotor_parts, "Main_Rotor")
    tail_rotor = join_objects(tail_rotor_parts, "Tail_Rotor")

    # Compute exact hub pivots from rotor geometry (centered near mast)
    if main_rotor is not None:
        rx0, rx1, ry0, ry1, rz0, rz1 = world_aabb([main_rotor])
        # Find hub center from inner-most vertices around geometric midpoint
        cx0, cy0 = (rx0 + rx1) * 0.5, (ry0 + ry1) * 0.5
        hub_verts = [
            v.co
            for v in main_rotor.data.vertices
            if (v.co.x - cx0) ** 2 + (v.co.y - cy0) ** 2 < 2.25
        ]
        if hub_verts:
            hx = (min(c.x for c in hub_verts) + max(c.x for c in hub_verts)) * 0.5
            hy = (min(c.y for c in hub_verts) + max(c.y for c in hub_verts)) * 0.5
            hz = (min(c.z for c in hub_verts) + max(c.z for c in hub_verts)) * 0.5
        else:
            hx, hy, hz = cx0, cy0, (rz0 + rz1) * 0.5
        pivot = Vector((hx, hy, hz))
        _level_coaxial_rotor(main_rotor, pivot)
        repivot_object(main_rotor, pivot)
        parent_keep_world(main_rotor, fuse)

    if tail_rotor is not None:
        tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([tail_rotor])
        tpivot = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, (tz0 + tz1) * 0.5))
        repivot_object(tail_rotor, tpivot)
        parent_keep_world(tail_rotor, fuse)

    all_objs = [o for o in (fuse, main_rotor, tail_rotor) if o is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 40000:
        raise RuntimeError(f"mi28nm exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Mi-28N Havoc' by Rukh3D "
        "(https://sketchfab.com/3d-models/mi-28n-havoc-3e80c95bbadf46abbafba9d9a08afc68, CC BY 4.0); "
        "evaluated Armature to static hierarchy, dropped stray Icosphere and hidden cockpit interior, "
        "straightened 30mm chin cannon forward, scaled to 20.2m +Z forward, separated leveled "
        "Main_Rotor and Tail_Rotor around hub pivots, assigned VKS AircraftMaterials vehicle_pbr "
        "slots, baked COLOR_0, built single-surface LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "mi28nm_hq.glb"
    lod1_path = AIRCRAFT_DIR / "mi28nm_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(fuse, lod1_path, 0.44, cr)
    print(
        f"OK mi28nm               | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "mi28nm",
        "path": "res://assets/models/aircraft/mi28nm_hq.glb",
        "lod1": "res://assets/models/aircraft/mi28nm_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 3. PLAAF Chengdu J-20 Mighty Dragon (mgg8, CC0 1.0) -> j20
# ---------------------------------------------------------------------------
def build_j20():
    # Nose already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "j20" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=21.20)

    airframe_parts = []
    wheel_nose, wheel_l, wheel_r = None, None, None

    def _is_j20_gear_face(c, _p):
        # Nose wheel + strut + bay door: Y[-6.35, -3.60], |X| < 0.40, Z < 1.32
        if c.z < 1.32 and -6.35 < c.y < -3.60 and abs(c.x) < 0.42:
            return True
        # Main left/right wheels + struts + bay doors: Y[2.10, 3.40], 1.20 < |X| < 2.20, Z < 1.45
        if c.z < 1.45 and 2.10 < c.y < 3.40 and 1.15 < abs(c.x) < 2.25:
            return True
        return False

    for o in meshes:
        if o.name == "Object_8":
            gear_all, upper_o = split_mesh_by_predicate(
                o, _is_j20_gear_face, "J20GearAll", "J20DetailsUpper"
            )
            if upper_o is not None:
                _decimate_preserve_uv(upper_o, 4200, merge_thresh=0.002)
                airframe_parts.append(upper_o)
            if gear_all is not None:
                wn, gm = split_mesh_by_predicate(
                    gear_all, lambda c, p: c.y < 0.0, "Wheel_Nose", "J20GearMain"
                )
                wl, wr = (
                    split_mesh_by_predicate(gm, lambda c, p: c.x < 0.0, "Wheel_L", "Wheel_R")
                    if gm is not None
                    else (None, None)
                )
                for w in (wn, wl, wr):
                    if w is not None:
                        _decimate_preserve_uv(w, 450, merge_thresh=0.005)
                wheel_nose, wheel_l, wheel_r = wn, wl, wr
        else:
            tris = count_tris(o)
            if tris > 12000:
                _decimate_preserve_uv(o, int(tris * 0.40), merge_thresh=0.001)
            elif tris > 3500:
                _decimate_preserve_uv(o, int(tris * 0.50), merge_thresh=0.001)
            airframe_parts.append(o)

    body = join_objects(airframe_parts, "J20MightyDragon")
    if count_tris(body) > 31500:
        _decimate_preserve_uv(body, 30500, merge_thresh=0.001)

    for slot in body.material_slots:
        mat = slot.material
        if mat is None:
            continue
        mlow = mat.name.lower()
        if "palettematerial002" in mlow:
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.10, metal=0.36)
            mat.name = "Canopy_Glass"
        elif "j20_" in mlow:
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.58, metal=0.20)
        else:
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.52, metal=0.38)

    # Subtle flush upper-wing team ID bands on outer delta wing
    wing_zs = [
        v.co.z for v in body.data.vertices if 3.5 < abs(v.co.x) < 5.6 and 4.5 < v.co.y < 6.8
    ]
    z_wing = max(wing_zs) + 0.015 if wing_zs else 2.22
    body = _add_team_wing_stripes(
        body, y_pos=5.80, x_inner=3.60, x_outer=5.45, z_top=z_wing, thickness=0.04, width_y=0.55
    )

    all_objs = [o for o in (body, wheel_nose, wheel_l, wheel_r) if o is not None]
    for w in (wheel_nose, wheel_l, wheel_r):
        if w is not None:
            parent_keep_world(w, body)
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 44.0)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 40000:
        raise RuntimeError(f"j20 exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Chengdu J-20 — 62103' by mgg8 "
        "(https://sketchfab.com/3d-models/chengdu-j-20-62103-28275101534249d98fecfdfdce221921, "
        "CC0 1.0); normalized to 21.2m +Z forward, separated retractable Wheel_Nose/Wheel_L/Wheel_R, "
        "decimated 88.8k -> <=34k LOD0 preserving PLAAF stealth camo textures, added Team_Stripe "
        "wing bands, built 1-surface vertex-colored LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "j20_hq.glb"
    lod1_path = AIRCRAFT_DIR / "j20_lod1.glb"
    _export_textured_glb(hq_path, cr, max_dim=1024)

    lod1_tris, sh_tris = _build_textured_aircraft_lod1_and_proxy(body, lod1_path, 0.42, cr)
    print(
        f"OK j20                  | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "j20",
        "path": "res://assets/models/aircraft/j20_hq.glb",
        "lod1": "res://assets/models/aircraft/j20_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 4. Sukhoi Su-17 / Su-22 Fitter (manilov.ap, CC BY 4.0) -> su22
# ---------------------------------------------------------------------------
def build_su22():
    DROP_INTERIOR = {"kabina_vn-FACES.001", "kabina_vn-FACES.003"}
    # Raw VRML export sits rotated diagonally (~-133.57 deg nose); +43.57 deg Z aligns nose to -Y (glTF +Z)
    meshes = import_clean(
        SRC_DIR / "su17" / "model.glb",
        rot_z_deg=43.57,
        drop_pred=lambda o: o.name in DROP_INTERIOR,
    )
    normalize_scale_and_ground(meshes, target_len_y=19.02)

    NOSE_GEAR_PREFIXES = (
        "torus01",
        "cylinder13",
        "cylinder14",
        "cylinder15",
        "cylinder16",
        "cylinder17",
        "cylinder18",
        "cylinder19",
        "line02",
        "line09",
        "object01",
        "object07",
    )
    LEFT_GEAR_PREFIXES = (
        "torus03",
        "cylinder32",
        "cylinder33",
        "cylinder34",
        "cylinder35",
        "cylinder36",
        "cylinder37",
        "cylinder40",
        "cylinder41",
        "line19",
        "line20",
        "line34",
        "object08",
        "object10",
    )
    RIGHT_GEAR_PREFIXES = (
        "torus04",
        "cylinder74",
        "cylinder75",
        "cylinder76",
        "cylinder77",
        "cylinder78",
        "cylinder79",
        "cylinder80",
        "cylinder81",
        "line31",
        "line32",
        "line33",
        "object05",
        "object06",
    )

    airframe_parts = []
    gear_n_parts, gear_l_parts, gear_r_parts = [], [], []

    for o in meshes:
        nlow = o.name.lower()
        if any(nlow.startswith(p) for p in NOSE_GEAR_PREFIXES):
            assign_air_mat(o, "Tyre" if nlow.startswith("torus") else "Dark_Metal")
            gear_n_parts.append(o)
        elif any(nlow.startswith(p) for p in LEFT_GEAR_PREFIXES):
            assign_air_mat(o, "Tyre" if nlow.startswith("torus") else "Dark_Metal")
            gear_l_parts.append(o)
        elif any(nlow.startswith(p) for p in RIGHT_GEAR_PREFIXES):
            assign_air_mat(o, "Tyre" if nlow.startswith("torus") else "Dark_Metal")
            gear_r_parts.append(o)
        elif nlow == "kab_h-faces.003":
            assign_air_mat(o, "Canopy_Glass")
            airframe_parts.append(o)
        elif nlow.startswith("cylinder02"):
            assign_air_mat(o, "Exhaust")
            airframe_parts.append(o)
        elif nlow.startswith(("cone01", "capsule01", "capsule02", "capsule04", "chamferbox")):
            assign_air_mat(o, "Paint_DarkGrey")
            airframe_parts.append(o)
        elif nlow.startswith(("konsol_08", "konsol_09", "ellipse15", "ellipse16")):
            # Swept outer wings & horizontal tailplanes -> warm desert tan two-tone camo
            assign_air_mat(o, "Paint_Tan")
            airframe_parts.append(o)
        elif nlow.startswith(("box", "tube", "cylinder", "sphere", "line01")):
            # Pylons, pitot probes, cannon fairings, ventral fin -> dark gunmetal
            assign_air_mat(o, "Dark_Metal")
            airframe_parts.append(o)
        else:
            # Main fuselage, inner wing roots, dorsal spine, tail fin -> tactical olive
            assign_air_mat(o, "Paint_Olive")
            airframe_parts.append(o)

    body = join_objects(airframe_parts, "Su22Fitter")
    wheel_nose = join_objects(gear_n_parts, "Wheel_Nose")
    wheel_l = join_objects(gear_l_parts, "Wheel_L")
    wheel_r = join_objects(gear_r_parts, "Wheel_R")

    # Add subtle flush team ID stripes cleanly inside the swept outer wing chord
    wing_zs = [
        v.co.z for v in body.data.vertices if 2.6 < abs(v.co.x) < 4.2 and 3.8 < v.co.y < 5.4
    ]
    z_wing = max(wing_zs) + 0.012 if wing_zs else 1.98
    body = _add_team_wing_stripes(
        body, y_pos=4.65, x_inner=2.75, x_outer=3.95, z_top=z_wing, thickness=0.035, width_y=0.48
    )

    all_objs = [o for o in (body, wheel_nose, wheel_l, wheel_r) if o is not None]
    for w in (wheel_nose, wheel_l, wheel_r):
        if w is not None:
            parent_keep_world(w, body)
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 44.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 40000:
        raise RuntimeError(f"su22 exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Su17' by manilov.ap "
        "(https://sketchfab.com/3d-models/su17-a5dfc3d488c8441c8468a75ffad1ab75, CC BY 4.0); "
        "rotated +43.57 deg Z to align nose +Z forward, normalized to 19.02m, dropped internal "
        "cockpit geometry, separated retractable Wheel_Nose/Wheel_L/Wheel_R, consolidated 97 "
        "materials into clean IRGC tactical olive/tan AircraftMaterials PBR + Team_Stripe wing "
        "bands, baked COLOR_0, built single-surface LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "su22_hq.glb"
    lod1_path = AIRCRAFT_DIR / "su22_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(body, lod1_path, 0.50, cr)
    print(
        f"OK su22                 | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "su22",
        "path": "res://assets/models/aircraft/su22_hq.glb",
        "lod1": "res://assets/models/aircraft/su22_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


BUILDERS = {
    "ah1z": build_ah1z,
    "mi28nm": build_mi28nm,
    "j20": build_j20,
    "su22": build_su22,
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

    out_json = Path(
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels2_aircraft_meta.json"
    )
    out_json.parent.mkdir(parents=True, exist_ok=True)
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
