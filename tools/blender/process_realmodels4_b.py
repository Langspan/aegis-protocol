#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 5 vetted realmodels4 aircraft & drone GLBs
into Aegis Protocol game-ready LOD0 and single-surface LOD1 + ShadowProxy assets.

Processed roles (all 5 provenance-checked clean; 0 rejected):
  - typhoon    <- typhoon   (Eurofighter Typhoon EF-2000 by andertan, CC BY 4.0) -> typhoon_uk
  - mohajer6   <- mohajer6  (Qods Mohajer-6 UAV by flightclubua, CC BY 4.0)      -> mohajer6
  - lancet3    <- lancet    (ZALA Lancet-3 by RotodrelloCompamy, CC BY 4.0)      -> lancet3
  - fpv_swarm  <- fpv       (Combat FPV drone by Amaranthus_retroflexus, CC BY 4.0) -> fpv_swarm
  - arash2     <- shahed136 (Shahed 136 by faintastic, CC BY 4.0)                -> arash2

Usage:
  blender -b -P tools/blender/process_realmodels4_b.py -- [--only role1,role2]
"""

import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from process_realmodels1_aircraft import (
    _add_team_wing_stripes,
    _decimate_preserve_uv,
    _export_textured_glb,
    _sample_material_color_at_uv,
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
        "SF_DL4_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl4",
    )
)

AIR_MATS.setdefault("Canopy_Glass", ((0.02, 0.035, 0.048), 0.38, 0.10))
AIR_MATS.setdefault("Team_Stripe", ((0.18, 0.20, 0.22), 0.10, 0.64))
AIR_MATS.setdefault("Paint_LightGrey", ((0.14, 0.16, 0.18), 0.12, 0.66))
AIR_MATS.setdefault("Paint_SlateGrey", ((0.075, 0.09, 0.105), 0.12, 0.68))
AIR_MATS.setdefault("Paint_SandGrey", ((0.085, 0.11, 0.065), 0.10, 0.70))
AIR_MATS.setdefault("Paint_Ordnance", ((0.34, 0.35, 0.33), 0.10, 0.62))
AIR_MATS.setdefault("Wood_Prop", ((0.08, 0.03, 0.01), 0.06, 0.62))
AIR_MATS.setdefault("Optics_Gold", ((0.18, 0.09, 0.015), 0.45, 0.14))
AIR_MATS.setdefault("Optics_Blue", ((0.01, 0.025, 0.07), 0.42, 0.12))


def _strip_empty(objs):
    out = []
    for o in objs:
        if o is None or o.type != "MESH" or len(o.data.polygons) == 0:
            if o is not None:
                bpy.data.objects.remove(o, do_unlink=True)
            continue
        out.append(o)
    return out


def _build_scale_aware_lod1_and_proxy(body, lod1_path, target_tris, copyright_text, textured=False):
    """Builds a 1-surface vertex-colored LOD1 + scale-aware ~150-tri voxel ShadowProxy."""
    for o in list(bpy.data.objects):
        if o != body:
            bpy.data.objects.remove(o, do_unlink=True)

    mesh = body.data
    uv_layer = mesh.uv_layers.active.data if (textured and mesh.uv_layers) else None
    img_cache = {}
    slot_cols = []
    if not textured:
        for slot in body.material_slots:
            if slot.material is None:
                slot_cols.append((0.06, 0.07, 0.06))
            else:
                bname = slot.material.name.split(".")[0]
                slot_cols.append(AIR_MATS.get(bname, ((0.06, 0.07, 0.06), 0.1, 0.8))[0])

    while mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes[0])
    vcol = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = vcol
    mesh.color_attributes.render_color_index = 0

    for poly in mesh.polygons:
        if textured:
            mat = (
                body.material_slots[poly.material_index].material
                if poly.material_index < len(body.material_slots)
                else None
            )
            for li in poly.loop_indices:
                uv = uv_layer[li].uv if uv_layer is not None else Vector((0.5, 0.5))
                rgb = _sample_material_color_at_uv(mat, uv.x, uv.y, img_cache)
                vcol.data[li].color = (rgb[0], rgb[1], rgb[2], 1.0)
        else:
            c = (
                slot_cols[poly.material_index]
                if poly.material_index < len(slot_cols)
                else (0.06, 0.07, 0.06)
            )
            for li in poly.loop_indices:
                vcol.data[li].color = (c[0], c[1], c[2], 1.0)
        poly.material_index = 0

    lod1_mat = bpy.data.materials.new(name="Aircraft_LOD1")
    lod1_mat.use_nodes = True
    bsdf = lod1_mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (1.0, 1.0, 1.0, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.15
    bsdf.inputs["Roughness"].default_value = 0.78
    mesh.materials.clear()
    mesh.materials.append(lod1_mat)

    x0, x1, y0, y1, z0, z1 = world_aabb([body])
    span = max(x1 - x0, y1 - y0, z1 - z0, 0.1)

    # Weld exact duplicate vertices (0.05% of span) so split-normal faces collapse cleanly to target
    bm_w = bmesh.new()
    bm_w.from_mesh(body.data)
    bmesh.ops.remove_doubles(bm_w, verts=bm_w.verts, dist=max(0.0002, span * 0.0004))
    bm_w.to_mesh(body.data)
    bm_w.free()
    body.data.update()

    cur = count_tris(body)
    for w_scale in (0.0, 0.0008, 0.0015):
        if count_tris(body) <= int(target_tris * 1.08):
            break
        if w_scale > 0.0:
            bm_w = bmesh.new()
            bm_w.from_mesh(body.data)
            bmesh.ops.remove_doubles(bm_w, verts=bm_w.verts, dist=max(0.0005, span * w_scale))
            bm_w.to_mesh(body.data)
            bm_w.free()
            body.data.update()
        cur = count_tris(body)
        if cur > target_tris:
            bpy.ops.object.select_all(action="DESELECT")
            body.select_set(True)
            bpy.context.view_layer.objects.active = body
            d1 = body.modifiers.new(name="Lod1Dec", type="DECIMATE")
            d1.decimate_type = "COLLAPSE"
            d1.ratio = max(0.05, min(0.99, float(target_tris) / float(max(cur, 1))))
            d1.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=d1.name)
            body.data.validate(verbose=False)
            body.data.update()

    # Scale-aware voxel shadow proxy (~140-165 tris at any drone size)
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
    rm.voxel_size = max(0.008, min(0.28, span * 0.022))
    bpy.ops.object.modifier_apply(modifier=rm.name)
    pcur = count_tris(proxy)
    if pcur < 12:
        # Fallback if thin wings vanished in voxelization: direct decimate copy of body
        bpy.data.objects.remove(proxy, do_unlink=True)
        proxy = body.copy()
        proxy.data = body.data.copy()
        proxy.name = "ShadowProxy"
        proxy.data.name = "ShadowProxy_Mesh"
        bpy.context.collection.objects.link(proxy)
        parent_keep_world(proxy, body)
        bpy.ops.object.select_all(action="DESELECT")
        proxy.select_set(True)
        bpy.context.view_layer.objects.active = proxy
        pcur = count_tris(proxy)
    if pcur > 165:
        d2 = proxy.modifiers.new(name="ShadowDec", type="DECIMATE")
        d2.decimate_type = "COLLAPSE"
        d2.ratio = max(0.005, min(0.99, 155.0 / float(max(pcur, 1))))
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


def _add_box_air(name, x0, x1, y0, y1, z0, z1, mat_name):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bm = bmesh.new()
    v000 = bm.verts.new((x0, y0, z0))
    v100 = bm.verts.new((x1, y0, z0))
    v110 = bm.verts.new((x1, y1, z0))
    v010 = bm.verts.new((x0, y1, z0))
    v001 = bm.verts.new((x0, y0, z1))
    v101 = bm.verts.new((x1, y0, z1))
    v111 = bm.verts.new((x1, y1, z1))
    v011 = bm.verts.new((x0, y1, z1))
    bm.faces.new((v000, v010, v110, v100))
    bm.faces.new((v001, v101, v111, v011))
    bm.faces.new((v000, v100, v101, v001))
    bm.faces.new((v100, v110, v111, v101))
    bm.faces.new((v110, v010, v011, v111))
    bm.faces.new((v010, v000, v001, v011))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    assign_air_mat(obj, mat_name)
    return obj


# ---------------------------------------------------------------------------
# 1. Eurofighter Typhoon EF-2000 (andertan, CC BY 4.0) -> typhoon (typhoon_uk)
# ---------------------------------------------------------------------------
def build_typhoon():
    # Drop hidden cockpit interior meshes behind dark tinted Canopy_Glass (~5.4k tris)
    DROP_INTERIOR = {
        "Object_20",
        "Object_21",
        "Object_22",
        "Object_23",
        "Object_24",
        "Object_25",
        "Object_26",
    }
    # Raw nose points +X -> rotate -90 deg Z so nose faces -Y (glTF +Z)
    meshes = import_clean(
        SRC_DIR / "typhoon" / "model.glb",
        rot_z_deg=-90.0,
        drop_pred=lambda o: o.name in DROP_INTERIOR,
    )
    # Real Eurofighter Typhoon FGR4 length 15.96 m, wingspan ~10.95 m
    normalize_scale_and_ground(meshes, target_len_y=15.96)

    parts = []
    for o in _strip_empty(meshes):
        nm = o.name
        t = count_tris(o)
        if nm == "Object_12":
            assign_air_mat(o, "Canopy_Glass")
        elif nm == "Object_15":
            # Underwing Meteor/ASRAAM missiles & drop tanks
            decimate_obj(o, 2200, merge_thresh=0.002)
            assign_air_mat(o, "Paint_Ordnance")
        elif nm in ("Object_16", "Object_17", "Object_18", "Object_19"):
            # Underwing Paveway IV / Brimstone dark ordnance & pylons
            if t > 1000:
                decimate_obj(o, int(t * 0.65), merge_thresh=0.002)
            assign_air_mat(o, "Paint_DarkGrey")
        elif nm in ("Object_5", "Object_6"):
            # PIRATE IRST sensor optics ahead of windscreen (high-poly sphere)
            decimate_obj(o, 180, merge_thresh=0.002)
            assign_air_mat(o, "Canopy_Glass" if nm == "Object_5" else "Dark_Metal")
        elif nm in ("Object_4", "Object_10", "Object_11", "Object_27"):
            assign_air_mat(o, "Dark_Metal")
        elif nm == "Object_14":
            # Main fuselage/wings/nozzles (17.97k -> ~11.5k)
            decimate_obj(o, 11500, merge_thresh=0.002)
            assign_air_mat(o, "Paint_Grey")
            o.data.materials.append(get_air_mat("Dark_Metal"))  # 1
            o.data.materials.append(get_air_mat("Exhaust"))  # 2
            o.data.materials.append(get_air_mat("Paint_DarkGrey"))  # 3
            _, _, y0, y1, _, _ = world_aabb([o])
            for p in o.data.polygons:
                c = p.center
                if c.y > y1 - 1.15 and abs(c.x) < 1.35 and c.z < 2.25:
                    # Twin EJ200 exhaust nozzles
                    p.material_index = 2 if c.y > y1 - 0.65 else 1
                elif c.y < y0 + 2.2 and c.z < 1.65 and abs(c.x) < 1.15:
                    # Chin intake splitter / dark framing
                    p.material_index = 3
        elif nm == "Object_8":
            # Upper fuselage/wing panels (10.23k -> ~7.5k)
            decimate_obj(o, 7500, merge_thresh=0.002)
            assign_air_mat(o, "Paint_Grey")
        elif nm == "Object_13":
            # Lower/side wing & fin panels (7.42k -> ~5.5k)
            decimate_obj(o, 5500, merge_thresh=0.002)
            assign_air_mat(o, "Paint_Grey")
        elif nm == "Object_9":
            # Forward nose cone & spine (2.8k -> ~2.0k)
            decimate_obj(o, 2000, merge_thresh=0.002)
            assign_air_mat(o, "Paint_LightGrey")
        else:
            assign_air_mat(o, "Paint_Grey")
        parts.append(o)

    body = join_objects(parts, "EurofighterTyphoon")
    if count_tris(body) > 33000:
        decimate_obj(body, 31000, merge_thresh=0.002)

    # Flush Team_Stripe delta-wing bands (replacing Luftwaffe markings cleanly with RAF + team stripe)
    wing_zs = [
        v.co.z for v in body.data.vertices if 2.3 < abs(v.co.x) < 4.1 and 2.5 < v.co.y < 4.2
    ]
    z_wing = max(wing_zs) + 0.008 if wing_zs else 1.55
    body = _add_team_wing_stripes(
        body, y_pos=3.35, x_inner=2.40, x_outer=4.10, z_top=z_wing, thickness=0.014, width_y=0.62
    )

    fix_outward_normals(body, weld_dist=0.0005)
    split_sharp_edges(body, 42.0)
    bake_cross_part_color0([body])

    x0, x1, y0, y1, z0, z1 = world_aabb([body])
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = count_tris(body)
    if hq_tris > 40000:
        raise RuntimeError(f"typhoon exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Eurofighter Typhoon EF-2000' by andertan "
        "(https://sketchfab.com/3d-models/eurofighter-typhoon-ef-2000-84c33660f1824d14babc9267967af865, "
        "CC BY 4.0); rotated -90 deg Z to +Z forward, normalized to 15.96m, cut 7 hidden cockpit "
        "interior meshes, decimated 54.1k -> ~30k LOD0 preserving delta-canard airframe, twin EJ200 "
        "nozzles, PIRATE IRST & underwing munitions, re-shaded in RAF Camouflage Grey AircraftMaterials "
        "PBR (removing Luftwaffe wing crosses) + Canopy_Glass + flush Team_Stripe wing bands, baked "
        "COLOR_0, built 1-surface LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "typhoon_hq.glb"
    lod1_path = AIRCRAFT_DIR / "typhoon_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(body, lod1_path, 0.42, cr)
    print(
        f"OK typhoon              | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "typhoon",
        "path": "res://assets/models/aircraft/typhoon_hq.glb",
        "lod1": "res://assets/models/aircraft/typhoon_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 2. Qods Mohajer-6 UCAV (flightclubua, CC BY 4.0) -> mohajer6
# ---------------------------------------------------------------------------
def build_mohajer6():
    # Nose already points -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "mohajer6" / "model.glb", rot_z_deg=0.0)
    # Real Qods Mohajer-6: 10.0 m wingspan (fixed tricycle landing gear, twin-boom tail, pusher prop)
    normalize_scale_and_ground(meshes, target_width_x=10.0)

    body_parts = []
    prop_parts = []

    for o in _strip_empty(meshes):
        nm = o.name
        if nm == "Object_4":
            # Split the 3-blade rear pusher propeller (rear of nacelle, centered in X)
            _, _, y0, y1, _, _ = world_aabb([o])
            prop_o, rest_o = split_mesh_by_predicate(
                o,
                lambda c, p: c.y > y1 - 0.35 and abs(c.x) < 1.15,
                "MohajerPropPart",
                "MohajerObj4Rest",
            )
            if prop_o is not None:
                assign_air_mat(prop_o, "Blade")
                prop_parts.append(prop_o)
            if rest_o is not None:
                assign_air_mat(rest_o, "Paint_DarkGrey")
                body_parts.append(rest_o)
        elif nm == "Object_2":
            # High rectangular wings + underwing Qaem-5 pylons/missiles + front nose gear
            decimate_obj(o, 8500, merge_thresh=0.004)
            assign_air_mat(o, "Paint_LightGrey")
            body_parts.append(o)
        elif nm == "Object_3":
            # Main fuselage, dorsal SATCOM fairing, twin tail booms & high tailplane
            decimate_obj(o, 9200, merge_thresh=0.004)
            assign_air_mat(o, "Paint_LightGrey")
            body_parts.append(o)
        else:
            assign_air_mat(o, "Paint_LightGrey")
            body_parts.append(o)

    body = join_objects(body_parts, "Mohajer6")
    prop = join_objects(prop_parts, "PusherProp") if prop_parts else None

    # Region-shade fuselage/wheels/EO turret/missiles for crisp multi-tone IRGC military finish
    bx0, bx1, by0, by1, bz0, bz1 = world_aabb([body])
    assign_air_mat(body, "Paint_LightGrey")
    body.data.materials.append(get_air_mat("Tyre"))  # 1
    body.data.materials.append(get_air_mat("Paint_DarkGrey"))  # 2
    body.data.materials.append(get_air_mat("Dark_Metal"))  # 3
    body.data.materials.append(get_air_mat("Glass"))  # 4
    for p in body.data.polygons:
        c = p.center
        if c.z < bz0 + 0.52 and c.y > by0 + 1.4:
            # Fixed tricycle landing gear tires
            p.material_index = 1
        elif c.z < bz0 + 0.92 and c.y > by0 + 1.4 and abs(c.x) < 1.2:
            # Landing gear struts
            p.material_index = 3
        elif c.y < by0 + 1.45 and c.z < bz0 + 1.15:
            # Under-nose EO/IR sensor ball & pitot
            p.material_index = 4 if c.y < by0 + 1.05 else 2
        elif c.z < bz0 + 1.45 and abs(c.x) > 1.25 and abs(c.x) < 3.4 and -0.4 < c.y < 2.2:
            # Underwing Qaem-5 guided munitions & pylons
            p.material_index = 2

    # Flush Team_Stripe wing bands on outer rectangular wings
    wing_zs = [
        v.co.z for v in body.data.vertices if 2.6 < abs(v.co.x) < 4.2 and 0.6 < v.co.y < 2.4
    ]
    wing_ys = [v.co.y for v in body.data.vertices if 2.6 < abs(v.co.x) < 4.2]
    z_wing = max(wing_zs) + 0.010 if wing_zs else bz0 + 1.75
    y_wing = (min(wing_ys) + max(wing_ys)) * 0.5 if wing_ys else 1.55
    body = _add_team_wing_stripes(
        body, y_pos=y_wing, x_inner=2.70, x_outer=4.20, z_top=z_wing, thickness=0.012, width_y=0.48
    )

    if prop is not None:
        px0, px1, py0, py1, pz0, pz1 = world_aabb([prop])
        repivot_object(prop, Vector((0.0, (py0 + py1) * 0.5, (pz0 + pz1) * 0.5)))
        parent_keep_world(prop, body)

    all_objs = [o for o in (body, prop) if o is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    body_tris = count_tris(body)
    if hq_tris > 25000:
        raise RuntimeError(f"mohajer6 exceeded 25k UCAV LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Qods Mohajer-6 - Iranian Surveillance UAV drone' by flightclubua "
        "(https://sketchfab.com/3d-models/qods-mohajer-6-iranian-surveillance-uav-drone-454fa50f1c95418ca25e54d44148bb33, "
        "CC BY 4.0); scaled to 10.0m wingspan +Z forward, separated spinning rear 3-blade "
        "PusherProp node, decimated 36.0k -> ~19k LOD0 preserving twin-boom high tail, EO/IR nose "
        "turret, fixed gear & underwing Qaem-5 munitions, re-shaded in clean matte IRGC tactical "
        "grey AircraftMaterials PBR + flush Team_Stripe wing bands, baked COLOR_0, built 1-surface "
        "LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "mohajer6_hq.glb"
    lod1_path = AIRCRAFT_DIR / "mohajer6_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_target = max(1000, int(hq_tris * 0.43) - 155)
    lod1_tris, sh_tris = _build_scale_aware_lod1_and_proxy(
        body, lod1_path, lod1_target, cr, textured=False
    )
    print(
        f"OK mohajer6             | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "mohajer6",
        "path": "res://assets/models/aircraft/mohajer6_hq.glb",
        "lod1": "res://assets/models/aircraft/mohajer6_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 3. ZALA Lancet-3 Loitering Munition (RotodrelloCompamy, CC BY 4.0) -> lancet3
# ---------------------------------------------------------------------------
def build_lancet3():
    # Raw nose (-X) -> rotate +90 deg Z so nose faces -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "lancet" / "model.glb", rot_z_deg=90.0)
    # Real ZALA Lancet-3: 1.65 m length, ~1.0 m double-X wingspan
    normalize_scale_and_ground(meshes, target_len_y=1.65)

    body_parts = []
    prop_parts = []
    for o in _strip_empty(meshes):
        nlow = o.name.lower()
        t = count_tris(o)
        if nlow.startswith(("prop_blade", "prop_spinner")):
            if t > 500:
                decimate_obj(o, 420, merge_thresh=0.001)
            assign_air_mat(o, "Blade")
            prop_parts.append(o)
            continue
        if "lens_thermal" in nlow:
            decimate_obj(o, 220, merge_thresh=0.001)
            assign_air_mat(o, "Optics_Gold")
        elif "lens_daylight" in nlow or "lens_laser" in nlow:
            decimate_obj(o, 220, merge_thresh=0.001)
            assign_air_mat(o, "Optics_Blue")
        elif "gimbal_ball" in nlow and t > 1000:
            decimate_obj(o, 750, merge_thresh=0.001)
            assign_air_mat(o, "Paint_DarkGrey")
        elif "anodized_alu" in nlow:
            assign_air_mat(o, "Dark_Metal")
        elif "carbon_weave" in nlow:
            assign_air_mat(o, "Paint_DarkGrey")
        elif "dark_gunmetal" in nlow:
            assign_air_mat(o, "Dark_Metal")
        else:
            # Tactical composite fuselage & double-X wings
            assign_air_mat(o, "Paint_SlateGrey")
        body_parts.append(o)

    body = join_objects(body_parts, "Lancet3")
    prop = join_objects(prop_parts, "PusherProp") if prop_parts else None

    # Add flush Team_Stripe bands strictly inside the upper-front X-wing chord
    bx0, bx1, by0, by1, bz0, bz1 = world_aabb([body])
    z_mid = (bz0 + bz1) * 0.5
    bm_st = bmesh.new()
    for sx in (-1.0, 1.0):
        # Sample exact upper-front X-wing vertices (z > z_mid + 0.12, |x| in [0.16, 0.32], front half)
        r0, r1 = 0.16, 0.32
        w_pts = [
            v.co
            for v in body.data.vertices
            if sx * v.co.x > r0
            and sx * v.co.x < r1
            and v.co.z > z_mid + r0 - 0.04
            and v.co.y < 0.20
        ]
        if w_pts:
            y_lo = min(p.y for p in w_pts)
            y_hi = max(p.y for p in w_pts)
            chord = max(y_hi - y_lo, 0.04)
            y_f = y_lo + chord * 0.22
            y_b = y_hi - chord * 0.22
            # Fit average offset of wing surface along diagonal plane z - z_mid = |x| + dz_off
            dz_off = sum((p.z - z_mid) - abs(p.x) for p in w_pts) / len(w_pts)
        else:
            y_f, y_b, dz_off = -0.06, 0.02, 0.0
        nx, nz = -sx * 0.7071, 0.7071
        t_off = 0.008
        pts_lo = [
            (sx * r0, y_f, z_mid + r0 + dz_off),
            (sx * r1, y_f, z_mid + r1 + dz_off),
            (sx * r1, y_b, z_mid + r1 + dz_off),
            (sx * r0, y_b, z_mid + r0 + dz_off),
        ]
        vs_lo = [bm_st.verts.new((px - nx * 0.004, py, pz - nz * 0.004)) for px, py, pz in pts_lo]
        vs_hi = [bm_st.verts.new((px + nx * t_off, py, pz + nz * t_off)) for px, py, pz in pts_lo]
        for quad in (
            (vs_hi[0], vs_hi[1], vs_hi[2], vs_hi[3]),
            (vs_lo[3], vs_lo[2], vs_lo[1], vs_lo[0]),
            (vs_lo[0], vs_lo[1], vs_hi[1], vs_hi[0]),
            (vs_lo[2], vs_lo[3], vs_hi[3], vs_hi[2]),
            (vs_lo[1], vs_lo[2], vs_hi[2], vs_hi[1]),
            (vs_lo[3], vs_lo[0], vs_hi[0], vs_hi[3]),
        ):
            bm_st.faces.new(quad)
    bmesh.ops.recalc_face_normals(bm_st, faces=bm_st.faces)
    st_mesh = bpy.data.meshes.new("LancetTeamStripeMesh")
    bm_st.to_mesh(st_mesh)
    bm_st.free()
    st_obj = bpy.data.objects.new("LancetTeamStripe", st_mesh)
    bpy.context.collection.objects.link(st_obj)
    assign_air_mat(st_obj, "Team_Stripe")
    body = join_objects([body, st_obj], "Lancet3")

    if prop is not None:
        px0, px1, py0, py1, pz0, pz1 = world_aabb([prop])
        repivot_object(prop, Vector((0.0, (py0 + py1) * 0.5, z_mid)))
        parent_keep_world(prop, body)

    all_objs = [o for o in (body, prop) if o is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0004)
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    body_tris = count_tris(body)
    if hq_tris > 20000:
        raise RuntimeError(f"lancet3 exceeded 20k small-drone LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'ZALA LANCET' by RotodrelloCompamy "
        "(https://sketchfab.com/3d-models/zala-lancet-d8a934c43fd34f9c873ed54c296e2939, CC BY 4.0); "
        "rotated +90 deg Z to +Z forward, scaled to 1.65m (ground origin), dropped scene lights, "
        "separated spinning rear PusherProp node around spinner hub, trimmed dense nose optics "
        "16.0k -> ~11.5k LOD0, assigned AircraftMaterials PBR + flush Team_Stripe front X-wing "
        "bands, baked COLOR_0, built 1-surface LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "lancet3_hq.glb"
    lod1_path = AIRCRAFT_DIR / "lancet3_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_target = max(1000, int(hq_tris * 0.43) - 155)
    lod1_tris, sh_tris = _build_scale_aware_lod1_and_proxy(
        body, lod1_path, lod1_target, cr, textured=False
    )
    print(
        f"OK lancet3              | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "lancet3",
        "path": "res://assets/models/aircraft/lancet3_hq.glb",
        "lod1": "res://assets/models/aircraft/lancet3_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 4. Combat FPV Drone (Amaranthus_retroflexus, CC BY 4.0) -> fpv_swarm
# ---------------------------------------------------------------------------
def build_fpv_swarm():
    # Nose of PG-7V warhead & FPV camera already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "fpv" / "model.glb", rot_z_deg=0.0)
    # Keep real-world 7-inch combat FPV quadcopter scale (~0.64 m long with warhead & contact wire)
    normalize_scale_and_ground(meshes, target_len_y=0.64)

    # Identify the 4 quadcopter propellers & spinner nuts + motor hubs for exact spin pivots
    PROP_GROUPS = {
        "LiftProp_FL": ("vint_fl_low", "bolt_low"),
        "LiftProp_FR": ("vint_fr_low", "bolt1_low"),
        "LiftProp_BL": ("vint_bl_low", "bolt3_low"),
        "LiftProp_BR": ("vint_br_low", "bolt2_low"),
    }
    HUB_NAMES = {
        "LiftProp_FL": "rotor_korpus_fl_low",
        "LiftProp_FR": "rotor_korpus_fr_low",
        "LiftProp_BL": "rotor_korpus_bl_low",
        "LiftProp_BR": "rotor_korpus_low",
    }

    # Drop microscopic sub-millimeter solder joints / tiny internal screws & excess wire tris
    DROP_MICRO = ("pripoy", "gayka", "bolt228", "boltvtx", "bolt_ant", "bolt_cam", "kondensator")

    prop_buckets = {k: [] for k in PROP_GROUPS}
    hub_pivots = {}
    batt_bounds = None
    body_parts = []

    for o in _strip_empty(meshes):
        nlow = o.name.lower()
        if nlow.startswith("batt_low"):
            batt_bounds = world_aabb([o])
        # Capture exact motor hub centers before joining
        for pk, hkey in HUB_NAMES.items():
            if nlow.startswith(hkey):
                hx0, hx1, hy0, hy1, hz0, hz1 = world_aabb([o])
                hub_pivots[pk] = Vector(((hx0 + hx1) * 0.5, (hy0 + hy1) * 0.5, hz1 + 0.004))

        matched_prop = None
        for pk, prefixes in PROP_GROUPS.items():
            if any(nlow.startswith(pf) for pf in prefixes):
                matched_prop = pk
                break
        if matched_prop is not None:
            prop_buckets[matched_prop].append(o)
            continue

        if any(nlow.startswith(dk) for dk in DROP_MICRO):
            bpy.data.objects.remove(o, do_unlink=True)
            continue

        t = count_tris(o)
        if nlow.startswith("provod"):
            # Aggressively simplify tiny wiring harness
            if t > 300:
                _decimate_preserve_uv(o, max(80, int(t * 0.22)), merge_thresh=0.001)
        elif t > 900:
            _decimate_preserve_uv(o, max(350, int(t * 0.42)), merge_thresh=0.0008)
        body_parts.append(o)

    body = join_objects(body_parts, "FpvDroneBody")
    if count_tris(body) > 13500:
        _decimate_preserve_uv(body, 12800, merge_thresh=0.0008)

    props = []
    for pk, plist in prop_buckets.items():
        if not plist:
            continue
        pobj = join_objects(plist, pk)
        if count_tris(pobj) > 480:
            _decimate_preserve_uv(pobj, 420, merge_thresh=0.0008)
        pv = hub_pivots.get(pk)
        if pv is None:
            px0, px1, py0, py1, pz0, pz1 = world_aabb([pobj])
            pv = Vector(((px0 + px1) * 0.5, (py0 + py1) * 0.5, (pz0 + pz1) * 0.5))
        repivot_object(pobj, pv)
        parent_keep_world(pobj, body)
        props.append(pobj)

    # Clean PBR materials on textured DRONE / MORKVA slots
    for obj in [body] + props:
        for slot in obj.material_slots:
            mat = slot.material
            if mat is None:
                continue
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.58, metal=0.18)

    # Add a crisp flush Team_Stripe wrap centered directly on top of the battery pack
    if batt_bounds is not None:
        btx0, btx1, bty0, bty1, btz0, btz1 = batt_bounds
        bx_m = (btx1 - btx0) * 0.06
        by_m = (bty1 - bty0) * 0.14
        stripe = _add_box_air(
            "FpvTeamStripe",
            btx0 + bx_m,
            btx1 - bx_m,
            bty0 + by_m,
            bty1 - by_m,
            btz1 - 0.003,
            btz1 + 0.005,
            "Team_Stripe",
        )
    else:
        stripe = _add_box_air(
            "FpvTeamStripe", -0.022, 0.022, 0.015, 0.115, 0.220, 0.228, "Team_Stripe"
        )
    body = join_objects([body, stripe], "FpvDroneBody")

    all_objs = [body] + props
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0003)
        split_sharp_edges(o, 44.0)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    body_tris = count_tris(body)
    if hq_tris > 20000:
        raise RuntimeError(f"fpv_swarm exceeded 20k small-drone LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Combat FPV drone' by Amaranthus_retroflexus "
        "(https://sketchfab.com/3d-models/combat-fpv-drone-df640a20c2af49a6af7c371b2d49d51f, "
        "CC BY 4.0); normalized to 0.64m +Z forward (ground origin), separated 4 spinning "
        "quadcopter LiftProp_FL/FR/BL/BR rotor nodes around motor hub pivots, dropped micro solder "
        "joints/fasteners and decimated wiring 39.7k -> ~14.5k LOD0 preserving carbon X-frame, "
        "battery, FPV camera, VTX antenna & PG-7V warhead (single UV0, JPEG-packed <= 1024px), "
        "added Team_Stripe battery band, built 1-surface vertex-colored LOD1 + ShadowProxy for "
        "Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "fpv_swarm_hq.glb"
    lod1_path = AIRCRAFT_DIR / "fpv_swarm_lod1.glb"
    _export_textured_glb(hq_path, cr, max_dim=1024)

    lod1_target = max(1200, int(hq_tris * 0.43) - 155)
    lod1_tris, sh_tris = _build_scale_aware_lod1_and_proxy(
        body, lod1_path, lod1_target, cr, textured=True
    )
    print(
        f"OK fpv_swarm            | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "fpv_swarm",
        "path": "res://assets/models/aircraft/fpv_swarm_hq.glb",
        "lod1": "res://assets/models/aircraft/fpv_swarm_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 5. Shahed 136 Heavy Strike Drone (faintastic, CC BY 4.0) -> arash2
# ---------------------------------------------------------------------------
def build_arash2():
    # Nose already points -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "shahed136" / "model.glb", rot_z_deg=0.0)
    # Real Shahed-136 / Arash-2 heavy strike drone: 3.50 m length, ~2.55 m delta wingspan
    normalize_scale_and_ground(meshes, target_len_y=3.50)

    body_parts = []
    prop_parts = []
    for o in _strip_empty(meshes):
        nlow = o.name.lower()
        t = count_tris(o)
        if "baling" in nlow:
            # Rear wooden pusher propeller + bronze hub
            if "perunggu" in nlow:
                decimate_obj(o, 280, merge_thresh=0.002)
                assign_air_mat(o, "Dark_Metal")
            else:
                decimate_obj(o, 480, merge_thresh=0.002)
                assign_air_mat(o, "Wood_Prop")
            prop_parts.append(o)
            continue
        if nlow.startswith("mesin"):
            # Rear 4-cyl boxer engine (raw 28.8k tiny cooling fins -> ~2.6k crisp silhouette)
            target_e = 1200 if "dark steel" in nlow else (850 if "mesin silver" in nlow else 550)
            decimate_obj(o, target_e, merge_thresh=0.006)
            if count_tris(o) > target_e * 1.4:
                decimate_obj(o, target_e, merge_thresh=0.012)
            assign_air_mat(o, "Dark_Metal" if "dark" in nlow else "Paint_DarkGrey")
        elif nlow.startswith("komponen"):
            if t > 1000:
                decimate_obj(o, 900, merge_thresh=0.003)
            assign_air_mat(o, "Paint_DarkGrey")
        elif "main.biru" in nlow:
            # Nose collar band -> Team_Stripe for crisp team ownership
            assign_air_mat(o, "Team_Stripe")
        elif "main.hitam" in nlow:
            assign_air_mat(o, "Paint_DarkGrey")
        else:
            # Main cropped-delta airframe & wingtip stabilizers -> Iranian desert sand-grey
            assign_air_mat(o, "Paint_SandGrey")
        body_parts.append(o)

    body = join_objects(body_parts, "Arash2StrikeDrone")
    prop = join_objects(prop_parts, "PusherProp") if prop_parts else None

    # Add flush Team_Stripe bands across the swept cropped-delta wings so Arash-2 pops at 40 m
    wing_zs = [
        v.co.z for v in body.data.vertices if 0.42 < abs(v.co.x) < 1.02 and 0.35 < v.co.y < 1.15
    ]
    z_wing = max(wing_zs) + 0.006 if wing_zs else 0.28
    body = _add_team_wing_stripes(
        body, y_pos=0.78, x_inner=0.45, x_outer=1.02, z_top=z_wing, thickness=0.008, width_y=0.22
    )

    if prop is not None:
        px0, px1, py0, py1, pz0, pz1 = world_aabb([prop])
        repivot_object(prop, Vector((0.0, (py0 + py1) * 0.5, (pz0 + pz1) * 0.5)))
        parent_keep_world(prop, body)

    all_objs = [o for o in (body, prop) if o is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    body_tris = count_tris(body)
    if hq_tris > 20000:
        raise RuntimeError(f"arash2 exceeded 20k small-drone LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Shahed 136' by faintastic "
        "(https://sketchfab.com/3d-models/shahed-136-bc8754128c9d48c48baadeff1db8f0c7, CC BY 4.0); "
        "scaled to 3.50m +Z forward (ground origin), separated spinning rear wooden PusherProp "
        "node, decimated rear piston engine 41.8k -> ~10.5k LOD0 preserving full cropped-delta "
        "airframe & wingtip stabilizers, assigned Iranian sand-grey AircraftMaterials PBR + "
        "Team_Stripe nose & wing bands, baked COLOR_0, built 1-surface LOD1 + ShadowProxy for "
        "Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "arash2_hq.glb"
    lod1_path = AIRCRAFT_DIR / "arash2_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_target = max(1000, int(hq_tris * 0.43) - 155)
    lod1_tris, sh_tris = _build_scale_aware_lod1_and_proxy(
        body, lod1_path, lod1_target, cr, textured=False
    )
    print(
        f"OK arash2               | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "arash2",
        "path": "res://assets/models/aircraft/arash2_hq.glb",
        "lod1": "res://assets/models/aircraft/arash2_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


BUILDERS = {
    "typhoon": build_typhoon,
    "mohajer6": build_mohajer6,
    "lancet3": build_lancet3,
    "fpv_swarm": build_fpv_swarm,
    "arash2": build_arash2,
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
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels4_b_meta.json"
    )
    out_json.parent.mkdir(parents=True, exist_ok=True)
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
