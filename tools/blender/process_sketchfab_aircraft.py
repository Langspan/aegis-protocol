#!/usr/bin/env python3
"""Headless Blender pipeline to convert vetted CC-BY 4.0 Sketchfab aircraft and missile GLBs
into Aegis Protocol game-ready LOD0 and single-surface LOD1 + shadow proxy assets.

Processed roles:
  - transport_helicopter <- uh60     (US Sikorsky UH-60 Black Hawk, Main_Rotor + Tail_Rotor)
  - transport_heli_ru    <- mi8      (Russian Mi-8 Transport Heli, Main_Rotor + Tail_Rotor)
  - stealth_bomber       <- b2       (US B-2 Spirit flying-wing stealth bomber)
  - loitering_munition   <- shahed   (Russian Geran-2 / Shahed-136 drone with PusherProp)
  - attack_drone         <- mq9      (US MQ-9 Reaper armed UAV with spinning rear Prop)
  - tomahawk             <- tomahawk (US BGM-109 Tomahawk cruise missile)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/process_sketchfab_aircraft.py -- [--only role1,role2]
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
PROPS_DIR = ROOT / "assets" / "models" / "props"
SKETCHFAB_DIR = Path(
    os.environ.get(
        "SKETCHFAB_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sketchfab",
    )
)

# Material presets matching AircraftMaterials._heli_pbr_spec & _air_paint_spec (linear RGB)
AIR_MATS = {
    "Paint_Olive": ((0.06, 0.08, 0.04), 0.10, 0.78),
    "Paint_SeaGrey": ((0.06, 0.075, 0.055), 0.10, 0.78),
    "Paint_DarkGrey": ((0.045, 0.052, 0.052), 0.12, 0.74),
    "Paint_Charcoal": ((0.045, 0.050, 0.058), 0.18, 0.62),
    "Paint_Grey": ((0.22, 0.24, 0.26), 0.14, 0.64),
    "Blade": ((0.025, 0.028, 0.028), 0.15, 0.72),
    "Dark_Metal": ((0.05, 0.055, 0.06), 0.68, 0.44),
    "Steel": ((0.08, 0.09, 0.10), 0.72, 0.42),
    "Exhaust": ((0.04, 0.032, 0.028), 0.55, 0.54),
    "Tyre": ((0.015, 0.016, 0.017), 0.00, 0.90),
    "Glass": ((0.02, 0.035, 0.045), 0.35, 0.10),
    "Canopy_Gold": ((0.06, 0.045, 0.02), 0.35, 0.12),
    "Band_Yellow": ((0.55, 0.44, 0.08), 0.05, 0.55),
}


def get_air_mat(name):
    mat = bpy.data.materials.get(name)
    if mat is None:
        mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    rgb, metal, rough = AIR_MATS.get(name, ((0.08, 0.09, 0.08), 0.14, 0.75))
    bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    return mat


def assign_air_mat(obj, mat_name):
    m = get_air_mat(mat_name)
    obj.data.materials.clear()
    obj.data.materials.append(m)
    for p in obj.data.polygons:
        p.material_index = 0


def build_aircraft_lod1_and_proxy(body, lod1_path, target_ratio, copyright_text):
    """Creates a single-surface vertex-colored LOD1 fuselage + ~160-tri voxel ShadowProxy."""
    # Remove any rotor/prop nodes so only the fuselage stays in LOD1
    for o in list(bpy.data.objects):
        if o != body:
            bpy.data.objects.remove(o, do_unlink=True)

    # Bake per-face linear color into COLOR_0 before merging to 1 material
    slot_cols = []
    for slot in body.material_slots:
        if slot.material is None:
            slot_cols.append((0.05, 0.06, 0.05))
        else:
            bname = slot.material.name.split(".")[0]
            slot_cols.append(AIR_MATS.get(bname, ((0.06, 0.07, 0.06), 0.1, 0.8))[0])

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

    lod1_mat = bpy.data.materials.new(name="Aircraft_LOD1")
    lod1_mat.use_nodes = True
    bsdf = lod1_mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (1.0, 1.0, 1.0, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.14
    bsdf.inputs["Roughness"].default_value = 0.82
    mesh.materials.clear()
    mesh.materials.append(lod1_mat)

    cur = count_tris(body)
    target = max(400, int(cur * target_ratio))
    for thresh in (0.0002, 0.002, 0.01, 0.03):
        if count_tris(body) <= int(target * 1.12):
            break
        decimate_obj(body, target, merge_thresh=thresh)

    # Compact voxel shadow proxy (~160 tris)
    proxy = body.copy()
    proxy.data = body.data.copy()
    proxy.name = "ShadowProxy"
    proxy.data.name = "ShadowProxy_Mesh"
    bpy.context.collection.objects.link(proxy)
    parent_keep_world(proxy, body)
    bpy.ops.object.select_all(action="DESELECT")
    proxy.select_set(True)
    bpy.context.view_layer.objects.active = proxy
    rm = proxy.modifiers.new(name="ShadowRemesh", type="REMESH")
    rm.mode = "VOXEL"
    rm.voxel_size = 0.30
    bpy.ops.object.modifier_apply(modifier=rm.name)
    pcur = count_tris(proxy)
    if pcur > 165:
        d2 = proxy.modifiers.new(name="ShadowDec", type="DECIMATE")
        d2.decimate_type = "COLLAPSE"
        d2.ratio = max(0.005, min(1.0, 160.0 / float(max(pcur, 1))))
        d2.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=d2.name)
    for v in proxy.data.vertices:
        v.co *= 0.98
    sh_mat = bpy.data.materials.new(name="Aircraft_Shadow_Proxy")
    sh_mat.use_nodes = True
    proxy.data.materials.clear()
    proxy.data.materials.append(sh_mat)
    while proxy.data.color_attributes:
        proxy.data.color_attributes.remove(proxy.data.color_attributes[0])
    while proxy.data.uv_layers:
        proxy.data.uv_layers.remove(proxy.data.uv_layers[0])
    proxy.data.validate(verbose=False)
    proxy.data.update()

    export_scene_glb(lod1_path, copyright_text)
    return count_tris(body), count_tris(proxy)


# ---------------------------------------------------------------------------
# 1. UH-60 Black Hawk -> transport_helicopter
# ---------------------------------------------------------------------------
def build_uh60():
    # Drop hidden internal cockpit gauges/dials (~25k wasted tris invisible behind tinted glass)
    DROP_TOKENS = (
        "_ai.png", "_alt.", "_asi.", "_attitude", "_hsi.", "_instr", "_mfd.", "_pfd.",
        "_torque.", "_panel.", "_none", "transparentgreen", "transparentred",
    )

    def drop_gauges(o):
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        if mname == "transparent":
            return True
        return any(tok in mname for tok in DROP_TOKENS)

    # Nose faces -X in raw -> rotate +90 deg Z so nose faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "uh60" / "model.glb", rot_z_deg=90.0, drop_pred=drop_gauges)
    normalize_scale_and_ground(meshes, target_len_y=19.76)

    fuse_parts, main_rotor_parts, tail_rotor_parts = [], [], []
    for o in meshes:
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        if "mainrotor" in mname:
            # Main rotor blades & hub
            assign_air_mat(o, "Blade" if (ox1 - ox0) > 4.0 else "Dark_Metal")
            main_rotor_parts.append(o)
        elif mname == "defaultwhite" and oy0 > 6.5 and oz1 > 3.2:
            # Canted 4-blade tail rotor at rear fin!
            assign_air_mat(o, "Blade")
            tail_rotor_parts.append(o)
        elif "transparentext" in mname:
            assign_air_mat(o, "Glass")
            fuse_parts.append(o)
        elif "interior" in mname or "seats" in mname:
            assign_air_mat(o, "Dark_Metal")
            decimate_obj(o, 600, merge_thresh=0.005)
            fuse_parts.append(o)
        elif oz1 < 1.15 and (oy1 - oy0) < 2.5:
            # Landing gear wheels/struts
            assign_air_mat(o, "Tyre" if oz0 < 0.15 else "Dark_Metal")
            fuse_parts.append(o)
        else:
            # Fuselage exterior -> US Army matte olive drab / dark grey
            assign_air_mat(o, "Paint_Olive")
            fuse_parts.append(o)

    fuse = join_objects(fuse_parts, "Hull")
    main_rotor = join_objects(main_rotor_parts, "Main_Rotor")
    tail_rotor = join_objects(tail_rotor_parts, "Tail_Rotor")

    decimate_obj(fuse, 18500, merge_thresh=0.002)
    decimate_obj(main_rotor, 5200, merge_thresh=0.002)
    decimate_obj(tail_rotor, 800, merge_thresh=0.002)

    # Center pivots on rotor hubs
    if main_rotor is not None:
        mx0, mx1, my0, my1, mz0, mz1 = world_aabb([main_rotor])
        repivot_object(main_rotor, Vector(((mx0 + mx1) * 0.5, (my0 + my1) * 0.5, mz0 + 0.35)))
    if tail_rotor is not None:
        tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([tail_rotor])
        repivot_object(tail_rotor, Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, (tz0 + tz1) * 0.5)))

    all_objs = [o for o in (fuse, main_rotor, tail_rotor) if o is not None]
    for o in all_objs:
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    cr = "Derived from 'Sikorsky UH-60 Black Hawk' by helijah (https://sketchfab.com/3d-models/sikorsky-uh-60-black-hawk-ee81eb66006b4d8980d0cf9ff6304b69, CC BY 4.0); removed internal cockpit dials, separated Main_Rotor and Tail_Rotor, assigned AircraftMaterials vehicle_pbr slots, baked COLOR_0, built single-surface LOD1 + ShadowProxy for Aegis Protocol."

    hq_path = AIRCRAFT_DIR / "utility_helicopter.glb"
    lod1_path = AIRCRAFT_DIR / "utility_helicopter_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(fuse, lod1_path, 0.38, cr)
    print(f"OK transport_helicopter | HQ={hq_tris:5d} | LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}")
    return {
        "role": "transport_helicopter",
        "path": "res://assets/models/aircraft/utility_helicopter.glb",
        "lod1": "res://assets/models/aircraft/utility_helicopter_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 2. Mi-8 Transport Helicopter -> transport_heli_ru
# ---------------------------------------------------------------------------
def build_mi8():
    # Nose already faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "mi8" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=25.30)

    fuse_parts, main_rotor_parts, tail_rotor_parts = [], [], []
    for o in meshes:
        nlow = o.name.lower()
        mname = o.material_slots[0].material.name.lower() if o.material_slots and o.material_slots[0].material else ""
        if "rotor_hub" in nlow:
            assign_air_mat(o, "Blade")
            main_rotor_parts.append(o)
        elif "rotor_q" in nlow:
            assign_air_mat(o, "Blade")
            tail_rotor_parts.append(o)
        elif "glass" in mname or "glass" in nlow:
            assign_air_mat(o, "Glass")
            fuse_parts.append(o)
        elif "exhaust" in nlow:
            assign_air_mat(o, "Exhaust")
            fuse_parts.append(o)
        elif "landing gear" in nlow:
            # Lower wheels as Tyre, upper struts as Dark_Metal
            w_o, s_o = split_mesh_by_predicate(o, lambda c, p: c.z < 0.85, o.name + "_tyre", o.name + "_strut")
            if w_o:
                assign_air_mat(w_o, "Tyre")
                fuse_parts.append(w_o)
            if s_o:
                assign_air_mat(s_o, "Dark_Metal")
                fuse_parts.append(s_o)
        elif "cockpit" in mname:
            assign_air_mat(o, "Dark_Metal")
            fuse_parts.append(o)
        elif "pitot" in nlow or "antena" in nlow or "prt" in nlow or "light" in nlow:
            assign_air_mat(o, "Steel")
            fuse_parts.append(o)
        else:
            # Russian Mi-8 fuselage: Paint_SeaGrey / Paint_Olive
            assign_air_mat(o, "Paint_SeaGrey")
            fuse_parts.append(o)

    fuse = join_objects(fuse_parts, "Hull")
    main_rotor = join_objects(main_rotor_parts, "Main_Rotor")
    tail_rotor = join_objects(tail_rotor_parts, "Tail_Rotor")

    decimate_obj(fuse, 10500, merge_thresh=0.002)
    decimate_obj(main_rotor, 4200, merge_thresh=0.004)
    decimate_obj(tail_rotor, 1200, merge_thresh=0.003)

    if main_rotor is not None:
        mx0, mx1, my0, my1, mz0, mz1 = world_aabb([main_rotor])
        repivot_object(main_rotor, Vector(((mx0 + mx1) * 0.5, (my0 + my1) * 0.5, mz0 + 0.35)))
    if tail_rotor is not None:
        tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([tail_rotor])
        repivot_object(tail_rotor, Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, (tz0 + tz1) * 0.5)))

    all_objs = [o for o in (fuse, main_rotor, tail_rotor) if o is not None]
    for o in all_objs:
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    cr = "Derived from 'Russian Transport Heli' (Mi-8) by Mateusz Wolinski / jeandiz (https://sketchfab.com/3d-models/russian-transport-heli-ab981d28f7124a489cd1b1992b2e467b, CC BY 4.0); separated Main_Rotor and Tail_Rotor, decimated rotor hubs, assigned AircraftMaterials vehicle_pbr slots, baked COLOR_0, built single-surface LOD1 + ShadowProxy for Aegis Protocol."

    hq_path = AIRCRAFT_DIR / "transport_heli_ru.glb"
    lod1_path = AIRCRAFT_DIR / "transport_heli_ru_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(fuse, lod1_path, 0.42, cr)
    print(f"OK transport_heli_ru    | HQ={hq_tris:5d} | LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}")
    return {
        "role": "transport_heli_ru",
        "path": "res://assets/models/aircraft/transport_heli_ru.glb",
        "lod1": "res://assets/models/aircraft/transport_heli_ru_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 3. B-2 Spirit -> stealth_bomber
# ---------------------------------------------------------------------------
def build_b2():
    # Nose already faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "b2" / "model.glb", rot_z_deg=0.0)
    # Remove any retracted/extended landing gear dangling below wing belly (if any sits well below z=2.5 raw)
    # Note: in raw coords Z=[0.06, 11.14], main wing is Z=[3.0, 11.1]; Object_12 Z=[0.06, 7.17] includes gear + center belly
    normalize_scale_and_ground(meshes, target_width_x=52.40)

    # Trim dangling landing gear struts so B-2 is clean in flight!
    cleaned = []
    for o in meshes:
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        if oz0 < 1.85 and oz1 > 2.20:
            up_o, gear_o = split_mesh_by_predicate(o, lambda c, p: c.z >= 1.88, o.name, o.name + "_gear")
            if gear_o is not None:
                bpy.data.objects.remove(gear_o, do_unlink=True)
            if up_o is not None:
                cleaned.append(up_o)
        elif oz1 < 1.88:
            bpy.data.objects.remove(o, do_unlink=True)
        else:
            cleaned.append(o)

    normalize_scale_and_ground(cleaned, target_width_x=52.40)

    parts = []
    for o in cleaned:
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        # Cockpit glazing near front-center top
        if abs(ox0) < 3.5 and abs(ox1) < 3.5 and oy0 < -6.0 and oz0 > 2.0 and (ox1 - ox0) < 5.0:
            assign_air_mat(o, "Canopy_Gold")
        elif (oz1 - oz0) < 1.6 and abs(ox0 + ox1) > 4.0 and abs(ox0 + ox1) < 16.0 and oz0 > 1.8:
            # Dorsal stealth engine intakes/exhausts
            assign_air_mat(o, "Dark_Metal")
        else:
            assign_air_mat(o, "Paint_Charcoal")
        parts.append(o)

    body = join_objects(parts, "B2Spirit")
    # Weld wing panel seams and fix inverted faces across B-2 sub-meshes so stealth skin is spotless
    fix_outward_normals(body, weld_dist=0.002)
    split_sharp_edges(body, 40.0)
    bake_cross_part_color0([body])

    x0, x1, y0, y1, z0, z1 = world_aabb([body])
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = count_tris(body)
    cr = "Derived from '[PBR] B-2 Spirit' by Immersive3D / Immersive3A (https://sketchfab.com/3d-models/pbr-b-2-spirit-b16592b1083948a49ae2afa90d190a08, CC BY 4.0); cleaned flight configuration, scaled to 52.4m span, assigned matte stealth charcoal PBR, baked COLOR_0, built LOD1 + ShadowProxy for Aegis Protocol."

    hq_path = AIRCRAFT_DIR / "b2_spirit_hq.glb"
    lod1_path = AIRCRAFT_DIR / "b2_spirit_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(body, lod1_path, 0.44, cr)
    print(f"OK stealth_bomber       | HQ={hq_tris:5d} | LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}")
    return {
        "role": "stealth_bomber",
        "path": "res://assets/models/aircraft/b2_spirit_hq.glb",
        "lod1": "res://assets/models/aircraft/b2_spirit_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 4. Geran-2 / Shahed-136 -> loitering_munition
# ---------------------------------------------------------------------------
def build_shahed():
    # Nose faces +Y in raw -> rotate 180 deg Z so nose faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "shahed" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=3.50)

    joined = join_objects(meshes, "GeranRaw")
    # Weld Object_2 + Object_3 seam and unify outward normals before splitting PusherProp
    fix_outward_normals(joined, weld_dist=0.001)
    x0, x1, y0, y1, z0, z1 = world_aabb([joined])

    # Split rear pusher propeller blades at the very tail (y > y1 - 0.14) into PusherProp so EntityView spins it!
    prop, body = split_mesh_by_predicate(
        joined,
        lambda c, p: c.y > (y1 - 0.14) and abs(c.x) < 0.48,
        "PusherProp",
        "Geran2",
    )
    assign_air_mat(body, "Paint_DarkGrey")
    # Also darken rear engine block + wingtip stabilizers on body
    dark_m = get_air_mat("Dark_Metal")
    body.data.materials.append(dark_m)  # idx 1
    for p in body.data.polygons:
        c = p.center
        if c.y > (y1 - 0.48) and abs(c.x) < 0.35:
            p.material_index = 1
        elif abs(c.x) > (x1 - 0.12):
            p.material_index = 1

    decimate_obj(body, 13000, merge_thresh=0.001)
    if prop is not None:
        assign_air_mat(prop, "Dark_Metal")
        decimate_obj(prop, 1200, merge_thresh=0.001)
        px0, px1, py0, py1, pz0, pz1 = world_aabb([prop])
        repivot_object(prop, Vector((0.0, (py0 + py1) * 0.5, (pz0 + pz1) * 0.5)))

    all_objs = [o for o in (body, prop) if o is not None]
    for o in all_objs:
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    cr = "Derived from 'Iranian Shahed-136 military drone' by Chenzoss (https://sketchfab.com/3d-models/iranian-shahed-136-military-drone-af8ac3d45ade494fb280c99922513ae2, CC BY 4.0); separated PusherProp node, scaled to 3.5m length, decimated from 120k to LOD0/LOD1, baked COLOR_0 for Aegis Protocol."

    hq_path = AIRCRAFT_DIR / "geran2_hq.glb"
    lod1_path = AIRCRAFT_DIR / "geran2_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(body, lod1_path, 0.44, cr)
    print(f"OK loitering_munition   | HQ={hq_tris:5d} | LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}")
    return {
        "role": "loitering_munition",
        "path": "res://assets/models/aircraft/geran2_hq.glb",
        "lod1": "res://assets/models/aircraft/geran2_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 5. MQ-9 Reaper (Tyler V Howell / TVHowell) -> attack_drone
# ---------------------------------------------------------------------------
def build_mq9():
    # Nose faces +X in raw, wings span Y -> rotate -90 deg Z so nose faces -Y in Blender (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "mq9" / "model.glb", rot_z_deg=-90.0)
    normalize_scale_and_ground(meshes, target_width_x=20.10)

    body_parts, prop_parts = [], []
    for o in meshes:
        mname = (
            o.material_slots[0].material.name.lower()
            if o.material_slots and o.material_slots[0].material
            else ""
        )
        ox0, ox1, oy0, oy1, oz0, oz1 = world_aabb([o])
        tris = count_tris(o)

        # Rear 4-blade pusher propeller (defaultMaterial.024) + tail spinner cone (defaultMaterial.023)
        if mname == "body_mat" and oy0 > 3.6:
            assign_air_mat(o, "Blade" if (oz1 - oz0) > 0.6 else "Dark_Metal")
            if tris > 420:
                decimate_obj(o, 400, merge_thresh=0.004)
            prop_parts.append(o)
            continue

        if "rocket_mat" == mname:
            # 4 underwing AGM-114 Hellfire missiles (4912 tris each raw -> 850 each)
            assign_air_mat(o, "Paint_DarkGrey")
            decimate_obj(o, 850, merge_thresh=0.006)
        elif "big_rocket_mat" == mname:
            # 2 underwing GBU-12 Paveway bombs
            assign_air_mat(o, "Paint_Olive")
            if tris > 600:
                decimate_obj(o, 560, merge_thresh=0.005)
        elif "rocket_system_mat" == mname:
            # Underwing weapon pylons & racks
            assign_air_mat(o, "Dark_Metal")
            if tris > 750:
                decimate_obj(o, 720, merge_thresh=0.005)
        elif "camerasystem_mat" == mname:
            # Nose EO/IR MTS-B sensor turret ball
            assign_air_mat(o, "Dark_Metal" if tris > 1200 else "Glass")
            if tris > 950:
                decimate_obj(o, 900, merge_thresh=0.005)
        elif "extras_mat" == mname:
            # Dorsal/ventral antennas & pitot/satcom details
            assign_air_mat(o, "Dark_Metal")
            if tris > 700:
                decimate_obj(o, 650, merge_thresh=0.005)
        else:
            # USAF low-vis ghost grey fuselage, high-aspect wings & V-tail
            assign_air_mat(o, "Paint_Grey")
        body_parts.append(o)

    body = join_objects(body_parts, "MQ9Reaper")
    prop = join_objects(prop_parts, "Prop")

    # Safety cap strictly <= 25,000 tris total LOD0
    if count_tris(body) > 22500:
        decimate_obj(body, 22000, merge_thresh=0.003)

    if prop is not None:
        # Pivot spinning rear Prop cleanly on the fuselage centerline at the spinner hub
        px0, px1, py0, py1, pz0, pz1 = world_aabb([prop])
        # Compute hub Z from the fuselage/spinner center (use body rear centerline around Y=py0)
        rear_zs = [v.co.z for v in body.data.vertices if v.co.y > py0 - 0.5]
        hub_z = (min(rear_zs) + max(rear_zs)) * 0.5 if rear_zs else (pz0 + pz1) * 0.5
        repivot_object(prop, Vector((0.0, (py0 + py1) * 0.5, hub_z)))

    all_objs = [o for o in (body, prop) if o is not None]
    for o in all_objs:
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 25000:
        raise RuntimeError(f"attack_drone MQ-9 exceeded 25k LOD0 budget ({hq_tris})")
    cr = "Derived from 'MQ-9 Reaper' by Tyler V Howell / TVHowell (https://sketchfab.com/3d-models/eff549610fee4f20904f7b388a3a0830, CC BY 4.0); rotated -90 deg to +Z forward, scaled to 20.1 m wingspan, separated spinning rear Prop node, decimated underwing ordnance 41.4k -> <=25k LOD0, assigned USAF matte grey PBR, baked COLOR_0, built 1-surface LOD1 + ShadowProxy for Aegis Protocol."

    hq_path = AIRCRAFT_DIR / "mq9_reaper_hq.glb"
    lod1_path = AIRCRAFT_DIR / "mq9_reaper_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(body, lod1_path, 0.42, cr)
    print(f"OK attack_drone         | HQ={hq_tris:5d} | LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}")
    return {
        "role": "attack_drone",
        "path": "res://assets/models/aircraft/mq9_reaper_hq.glb",
        "lod1": "res://assets/models/aircraft/mq9_reaper_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 6. BGM-109 Tomahawk -> tomahawk
# ---------------------------------------------------------------------------
def build_tomahawk():
    # Nose faces -Y (glTF +Z)
    meshes = import_clean(SKETCHFAB_DIR / "tomahawk" / "model.glb", rot_z_deg=0.0)
    # Scale to real-world 5.56m length and center at origin (0, 0, 0) for in-flight missile attachment
    x0, x1, y0, y1, z0, z1 = world_aabb(meshes)
    scale = 5.56 / max(y1 - y0, 1e-5)
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    for o in meshes:
        nlow = o.name.lower()
        for v in o.data.vertices:
            v.co.x = (v.co.x - cx) * scale
            v.co.y = (v.co.y - cy) * scale
            v.co.z = (v.co.z - cz) * scale
        o.data.update()
        if "start_engine" in nlow or "aigrab" in nlow or "connect" in nlow:
            assign_air_mat(o, "Dark_Metal")
        else:
            assign_air_mat(o, "Paint_Grey")

    missile = join_objects(meshes, "Tomahawk")
    split_sharp_edges(missile, 42.0)
    # Remove any COLOR_0 so Godot StandardMaterial3D does not tint the missile with AO/wear/height RGB!
    while missile.data.color_attributes:
        missile.data.color_attributes.remove(missile.data.color_attributes[0])
    missile.data.update()

    x0, x1, y0, y1, z0, z1 = world_aabb([missile])
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    tris = count_tris(missile)
    cr = "Derived from 'BGM-109 Tomahawk missile' by RickSlash (https://sketchfab.com/3d-models/bgm-109-tomahawk-missile-da71eb1c023b444aba15ff37710e9613, CC BY 4.0); normalized to 5.56m centered flight pose, assigned low-vis tactical grey PBR and warhead band, baked COLOR_0 for Aegis Protocol."

    out_path = PROPS_DIR / "tomahawk.glb"
    export_scene_glb(out_path, cr)
    print(f"OK tomahawk             | tris={tris:5d} ({out_path.stat().st_size//1024:3d}KB) | size_m={size_gltf}")
    return {
        "role": "tomahawk",
        "path": "res://assets/models/props/tomahawk.glb",
        "size_m": size_gltf,
        "tris_hq": tris,
    }


BUILDERS = {
    "transport_helicopter": build_uh60,
    "transport_heli_ru": build_mi8,
    "stealth_bomber": build_b2,
    "loitering_munition": build_shahed,
    "attack_drone": build_mq9,
    "tomahawk": build_tomahawk,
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

    out_json = Path("/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/aircraft_meta.json")
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
