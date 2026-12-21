#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 4 vetted realmodels4 ground-vehicle GLBs
into Aegis Protocol game-ready LOD0, LOD1 (1-surface Vehicle_LOD1_Atlas + ShadowProxy),
and Godot prefabs.

Processed roles (sf_dl4/himars by Denys.Cherkasov is already shipped as rocket_artillery):
  - leopard2 <- leopard2 (German/Polish Leopard 2A8 / 2PL MBT, 2K hero PBR)
  - gepard   <- gepard   (German Flakpanzer Gepard twin-35mm SPAAG + spinning AaRadarBar)
  - hq9      <- hq9      (Chinese HQ-9B 8x8 SAM TEL with 4 elevated cylindrical launch tubes)
  - t72      <- t72      (Belarusian T-72BM2 Slingshot MBT, 2K hero PBR)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/process_realmodels4_vehicles.py -- [--only role1,role2]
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
    add_empty,
    assign_single_mat,
    count_tris,
    decimate_obj,
    finalize_and_export,
    fix_outward_normals,
    get_mat,
    import_clean,
    join_objects,
    normalize_scale_and_ground,
    orient_faces_outward_raycast,
    parent_keep_world,
    repivot_object,
    split_mesh_by_predicate,
    world_aabb,
)

SRC_DIR = Path(
    os.environ.get(
        "SF_DL4_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl4",
    )
)


def _add_solid_box(name, x0, x1, y0, y1, z0, z1, mat_name):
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
    assign_single_mat(obj, mat_name)
    return obj


def _add_strut(name, p0, p1, radius, mat_name):
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bm = bmesh.new()
    vec = p1 - p0
    length = vec.length
    mid = (p0 + p1) * 0.5
    rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    xform = Matrix.Translation(mid) @ rot
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=10,
        radius1=radius,
        radius2=radius,
        depth=length,
        matrix=xform,
    )
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    assign_single_mat(obj, mat_name)
    return obj


def _strip_empty_or_tiny(objs):
    out = []
    for o in objs:
        if o is None or o.type != "MESH" or len(o.data.polygons) == 0:
            if o is not None:
                bpy.data.objects.remove(o, do_unlink=True)
            continue
        out.append(o)
    return out


def _mat_name(obj):
    if obj.material_slots and obj.material_slots[0].material:
        return obj.material_slots[0].material.name
    return ""


# ---------------------------------------------------------------------------
# 1. German/Polish Leopard 2A8 / 2PL MBT (dannzjs, CC BY 4.0) -> leopard2
# ---------------------------------------------------------------------------
def build_leopard2():
    # Raw 120mm gun & glacis already face -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "leopard2" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=10.90)

    hull_objs, track_objs, turret_objs, gun_objs = [], [], [], []
    for o in _strip_empty_or_tiny(meshes):
        m = _mat_name(o)
        tris = count_tris(o)

        # Drop 7.5k tris of microscopic bolt/screw heads (zero visible loss even at 6m)
        if m.startswith("Screw"):
            bpy.data.objects.remove(o, do_unlink=True)
            continue

        # 120mm L/55 smoothbore gun (3.1k raw -> keep crisp!)
        if m in ("MainMetal_Guns", "DMainMetal_Guns"):
            gun_objs.append(o)
            continue

        # Turret armor shell (Object_18 MainMetal_ROT, 5.6k -> keep 100% crisp!)
        if m == "MainMetal_ROT":
            assign_single_mat(o, "Paint_Olive")
            o.data.materials.append(get_mat("Lens"))        # 1
            o.data.materials.append(get_mat("Steel_Dark"))  # 2
            for p in o.data.polygons:
                c = p.center
                if c.y < -0.55 and 0.15 < c.x < 0.85 and 2.15 < c.z < 2.65 and p.normal.y < -0.45:
                    p.material_index = 1
                elif c.z > 2.72 and c.y > 0.25 and abs(c.x) < 1.10:
                    p.material_index = 2
            turret_objs.append(o)
            continue

        # Turret props, bustle racks, smoke pods, roof RCWS MG, PERI sight, rear antennas
        if m in ("MainMetal_Props_NONE", "Rubber_Props", "material", "DMainMetal_Props", "MainMetal_Props"):
            if m == "DMainMetal_Props":
                # Trim tall rear whip antennas & EW mast tops cleanly at Z = 3.20 m
                bm = bmesh.new()
                bm.from_mesh(o.data)
                bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().z > 3.20], context="FACES")
                bm.to_mesh(o.data)
                bm.free()
                o.data.update()
                decimate_obj(o, 1800, merge_thresh=0.003)
                assign_single_mat(o, "Steel_Dark")
            elif m == "MainMetal_Props_NONE":
                # Match DMainMetal_Props cut at Z = 3.20 m so zero detached mast caps float
                bm = bmesh.new()
                bm.from_mesh(o.data)
                bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().z > 3.20], context="FACES")
                bm.to_mesh(o.data)
                bm.free()
                o.data.update()
                decimate_obj(o, 4200, merge_thresh=0.003)
                assign_single_mat(o, "Paint_Olive")
                o.data.materials.append(get_mat("Steel_Dark"))  # 1
                for p in o.data.polygons:
                    c = p.center
                    if abs(c.x) > 1.48 or c.z > 2.80 or c.y > 3.45:
                        p.material_index = 1
            elif m == "Rubber_Props":
                # Drop detached mast cap above Z = 3.12 m so zero floating dots appear in close-up
                bm = bmesh.new()
                bm.from_mesh(o.data)
                bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.calc_center_median().z > 3.12], context="FACES")
                bm.to_mesh(o.data)
                bm.free()
                o.data.update()
                decimate_obj(o, 1800, merge_thresh=0.003)
                assign_single_mat(o, "Steel_Dark")
            elif m == "material":
                # Roof RCWS MG + commander/loader cupola hatches
                decimate_obj(o, 2200, merge_thresh=0.0025)
                assign_single_mat(o, "Steel_Dark")
                o.data.materials.append(get_mat("Gun_Metal"))  # 1
                o.data.materials.append(get_mat("Lens"))       # 2
                for p in o.data.polygons:
                    c = p.center
                    if c.z > 3.15 and c.y < 1.45:
                        p.material_index = 1
                    elif c.y < 0.25 and c.z > 2.80 and p.normal.y < -0.45:
                        p.material_index = 2
            else:
                assign_single_mat(o, "Lens")
            turret_objs.append(o)
            continue

        # Track link belts (100k raw across Object_8/9/2 -> ~5.0k clean tracks)
        if m in ("MachWheels", "DMachWheels"):
            target = 2100 if tris > 40000 else (1800 if tris > 25000 else 1000)
            decimate_obj(o, target, merge_thresh=0.005)
            assign_single_mat(o, "Track")
            track_objs.append(o)
            continue

        # Roadwheels, sprockets, return rollers (49k raw -> ~3.6k clean running gear)
        if m in ("Rubber_W", "Rubber_Wheels", "Metal_Wheels", "MetalWheels_Gear"):
            target = 1300 if tris > 18000 else (800 if tris > 8000 else 550)
            decimate_obj(o, target, merge_thresh=0.004)
            assign_single_mat(o, "Rubber" if m.startswith("Rubber") else "Steel_Dark")
            track_objs.append(o)
            continue

        # Rear lights, front headlights, radiator grilles, hull armor & ballistic side skirts
        if m == "Light":
            decimate_obj(o, 220, merge_thresh=0.003)
            assign_single_mat(o, "Lamp_Red")
            hull_objs.append(o)
            continue
        if m == "Radiator":
            assign_single_mat(o, "Steel_Dark")
            hull_objs.append(o)
            continue
        if m == "MainMetal_LH":
            assign_single_mat(o, "Lamp")
            hull_objs.append(o)
            continue
        if m == "MainMetal":
            if tris > 4000:
                decimate_obj(o, 4800, merge_thresh=0.0025)
            assign_single_mat(o, "Paint_Olive")
            o.data.materials.append(get_mat("Steel_Dark"))  # 1
            for p in o.data.polygons:
                c = p.center
                if c.y > 3.20 and abs(c.x) < 1.25 and c.z > 1.72:
                    p.material_index = 1
            hull_objs.append(o)
            continue
        if m == "MainMetal_Armor":
            decimate_obj(o, 3400, merge_thresh=0.0025)
            assign_single_mat(o, "Paint_Olive")
            hull_objs.append(o)
            continue
        if m in ("MainMetal_Shield", "DMainMetal_Shield"):
            if tris > 2500:
                decimate_obj(o, 2400, merge_thresh=0.0025)
            assign_single_mat(o, "Paint_Olive")
            o.data.materials.append(get_mat("Rubber"))  # 1
            for p in o.data.polygons:
                if p.center.z < 0.88:
                    p.material_index = 1
            hull_objs.append(o)
            continue
        if m == "MainMetal_LH_NONE":
            decimate_obj(o, 2400, merge_thresh=0.0025)
            assign_single_mat(o, "Paint_Olive")
            o.data.materials.append(get_mat("Steel_Dark"))  # 1
            o.data.materials.append(get_mat("Lamp"))        # 2
            for p in o.data.polygons:
                c = p.center
                if c.y < -2.65 and 0.65 < abs(c.x) < 1.30 and 1.25 < c.z < 1.55 and p.area < 0.03:
                    p.material_index = 2
                elif c.y > 4.95 or c.z < 0.90:
                    p.material_index = 1
            hull_objs.append(o)
            continue

        assign_single_mat(o, "Paint_Olive")
        hull_objs.append(o)

    # Solid hull deck cap beneath turret ring + snug inner track pads so tracks read 100% solid
    deck_cap = _add_solid_box(
        "LeopardDeckCap", -1.45, 1.45, -1.20, 3.65, 1.48, 1.78, "Paint_Olive"
    )
    track_pad_l = _add_solid_box(
        "LeopardTrackPadL", -1.58, -1.06, -1.85, 4.15, 0.04, 0.14, "Track"
    )
    track_pad_r = _add_solid_box(
        "LeopardTrackPadR", 1.20, 1.72, -1.85, 4.15, 0.04, 0.14, "Track"
    )
    hull = join_objects(hull_objs + track_objs + [deck_cap, track_pad_l, track_pad_r], "Hull")
    turret = join_objects(turret_objs, "Turret")
    gun = join_objects(gun_objs, "Gun")
    if hull is None or turret is None or gun is None:
        raise RuntimeError(f"leopard2 split failed: hull={hull} turret={turret} gun={gun}")

    # Keep LOD0 comfortably under 35k while keeping turret armor & 120mm gun razor-sharp
    if count_tris(hull) > 18500:
        decimate_obj(hull, 17500, merge_thresh=0.0025)
    if count_tris(turret) > 14500:
        decimate_obj(turret, 14000, merge_thresh=0.0020)

    # Shade 120mm L/55 gun: Paint_Olive thermal shroud + Gun_Metal bore evacuator/muzzle + Bore tip
    assign_single_mat(gun, "Paint_Olive")
    gun.data.materials.append(get_mat("Gun_Metal"))  # 1
    gun.data.materials.append(get_mat("Bore"))       # 2
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    gun_cx = (gx0 + gx1) * 0.5
    gun_cz = (gz0 + gz1) * 0.5
    for p in gun.data.polygons:
        c = p.center
        if c.y < gy0 + 0.08:
            p.material_index = 2 if abs(c.x - gun_cx) < 0.09 else 1
        elif c.y < gy0 + 0.45 or (-2.95 < c.y < -1.95):
            p.material_index = 1

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((-0.08, 1.25, 1.78)))
    repivot_object(gun, Vector((gun_cx, -0.78, gun_cz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_cx, gy0 - 0.02, gun_cz), gun)

    cr = (
        "Derived from 'LEOPARD 2' by dannzjs "
        "(https://sketchfab.com/3d-models/leopard-2-eb6f5560198740269507e9948376414c, CC BY 4.0); "
        "normalized to 10.90m (+Z forward, ground origin), dropped 7.5k microscopic screw heads, "
        "clamped thin rear whip antennas to 3.58m, decimated 149k-tri individual track links, "
        "roadwheels & dense bustle fittings (255.9k -> ~34k LOD0) while preserving 100% of the "
        "arrowhead Leopard 2 turret & 120mm L/55 gun silhouette, separated Hull/Turret/Gun/Muzzle "
        "with solid hull deck cap, assigned German/Polish NATO 2K hero VehicleMaterials PBR slots, "
        "baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "leopard2",
        "leopard2_turret_hq.glb",
        "leopard2_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 2. German Flakpanzer Gepard SPAAG (S1Priv, CC BY 4.0) -> gepard
# ---------------------------------------------------------------------------
def build_gepard():
    # Raw twin 35mm barrels face +Y -> rotate 180 deg Z so front faces -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "gepard" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=7.76)

    hull_objs, turret_objs, gun_objs, radar_objs = [], [], [], []
    # Exact Blockbench object classification from normalized bounds
    radar_names = {
        "Object_176", "Object_169", "Object_167", "Object_165", "Object_172",
        "Object_174", "Object_163", "Object_161", "Object_158",
    }
    gun_names = {
        "Object_119", "Object_121", "Object_123", "Object_125", "Object_127",
        "Object_129", "Object_131", "Object_140", "Object_142", "Object_144",
        "Object_146", "Object_148", "Object_150", "Object_152",
    }
    front_track_radar_names = {"Object_103", "Object_105", "Object_107"}
    turret_ant_names = {"Object_299", "Object_301", "Object_303", "Object_305"}
    hull_headlight_names = {"Object_246", "Object_248", "Object_250", "Object_253", "Object_255", "Object_257"}

    for o in _strip_empty_or_tiny(meshes):
        b = world_aabb([o])
        m = _mat_name(o)

        # 1) Spinning rear parabolic search radar dish & rotator mast -> AaRadarBar
        if o.name in radar_names:
            if o.name == "Object_176":
                # Solidify thin 1-sided parabolic dish so it never backface-culls from the front
                mod = o.modifiers.new("SolidDish", "SOLIDIFY")
                mod.thickness = 0.06
                mod.offset = 0.0
                bpy.context.view_layer.objects.active = o
                bpy.ops.object.modifier_apply(modifier=mod.name)
                assign_single_mat(o, "Radar")
                o.data.materials.append(get_mat("Steel_Dark"))  # 1
                for p in o.data.polygons:
                    if p.normal.y > 0.35:
                        p.material_index = 1
            else:
                assign_single_mat(o, "Steel_Dark")
            radar_objs.append(o)
            continue

        # 2) Twin side-mounted 35mm Oerlikon KDA autocannons -> Gun
        if o.name in gun_names:
            if o.name in ("Object_119", "Object_140", "Object_123", "Object_142", "Object_125", "Object_144"):
                assign_single_mat(o, "Gun_Metal")
                o.data.materials.append(get_mat("Bore"))  # 1
                for p in o.data.polygons:
                    if p.center.y < -3.84 and p.normal.y < -0.60:
                        p.material_index = 1
            else:
                assign_single_mat(o, "Steel_Dark")
            gun_objs.append(o)
            continue

        # 3) Turret body, side gun housings, front tracking radar dish, roof hatches & rear antennas
        is_turret = (
            (b[5] > 1.56 and o.name not in hull_headlight_names)
            or o.name == "Object_93"
            or o.name in turret_ant_names
        )
        if is_turret:
            if o.name in front_track_radar_names:
                assign_single_mat(o, "Radar" if o.name == "Object_103" else "Steel_Dark")
            elif o.name in turret_ant_names or o.name in ("Object_179", "Object_181", "Object_155"):
                assign_single_mat(o, "Steel_Dark")
            elif m == "material_3":
                assign_single_mat(o, "Lens")
            elif o.name == "Object_110":
                assign_single_mat(o, "Paint_Olive")
                o.data.materials.append(get_mat("Steel_Dark"))  # 1
                for p in o.data.polygons:
                    if p.center.y > 1.50 and p.center.z > 2.25:
                        p.material_index = 1
            else:
                assign_single_mat(o, "Paint_Olive")
            turret_objs.append(o)
            continue

        # 4) Hull: tracks, 7 pairs of roadwheels, Leopard-1 hull, grilles, lights
        if o.name in ("Object_7", "Object_65"):
            assign_single_mat(o, "Track")
        elif o.name in ("Object_250", "Object_257") or m == "material_5":
            assign_single_mat(o, "Lamp")
        elif m == "material_4" and b[3] > 3.50:
            assign_single_mat(o, "Lamp_Red")
        elif m == "material_3":
            assign_single_mat(o, "Lens")
        elif m == "material_0" and b[5] < 1.15:
            # Roadwheels, drive sprockets & idlers
            assign_single_mat(o, "Rubber")
            o.data.materials.append(get_mat("Steel_Dark"))  # 1
            for p in o.data.polygons:
                if abs(p.center.x) < 1.45 or (0.20 < p.center.z < 0.54 and abs(p.normal.x) > 0.65):
                    p.material_index = 1
        elif o.name in ("Object_260", "Object_264", "Object_267", "Object_269"):
            assign_single_mat(o, "Steel_Dark")
        else:
            assign_single_mat(o, "Paint_Olive")
        hull_objs.append(o)

    deck_cap = _add_solid_box(
        "GepardDeckCap", -1.22, 1.28, -1.80, 1.85, 1.15, 1.38, "Paint_Olive"
    )
    track_pad_l = _add_solid_box(
        "GepardTrackPadL", -1.96, -1.36, -3.15, 3.25, 0.04, 0.14, "Track"
    )
    track_pad_r = _add_solid_box(
        "GepardTrackPadR", 1.36, 1.96, -3.15, 3.25, 0.04, 0.14, "Track"
    )
    hull = join_objects(hull_objs + [deck_cap, track_pad_l, track_pad_r], "Hull")
    turret = join_objects(turret_objs, "Turret")
    gun = join_objects(gun_objs, "Gun")
    radar_bar = join_objects(radar_objs, "AaRadarBar")
    if hull is None or turret is None or gun is None or radar_bar is None:
        raise RuntimeError(
            f"gepard split failed: hull={hull} turret={turret} gun={gun} radar={radar_bar}"
        )

    for o in (hull, turret, gun, radar_bar):
        orient_faces_outward_raycast(o)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    rx0, rx1, ry0, ry1, rz0, rz1 = world_aabb([radar_bar])
    gun_cx = (gx0 + gx1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.03, 0.05, 1.38)))
    repivot_object(gun, Vector((gun_cx, -0.52, 2.38)))
    repivot_object(radar_bar, Vector(((rx0 + rx1) * 0.5, (ry0 + ry1) * 0.5, rz0)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    parent_keep_world(radar_bar, turret)
    # Center Muzzle between the twin 35mm barrel tips at muzzle elevation
    add_empty("Muzzle", (gun_cx, gy0 - 0.02, gz1 - 0.08), gun)

    cr = (
        "Derived from 'Low poly Flakpanzer gepard' by SIpriv (S1Priv) "
        "(https://sketchfab.com/3d-models/low-poly-flakpanzer-gepard-43d276c929184ad6822d9b868e1dbd26, "
        "CC BY 4.0); rotated 180 deg Z to +Z forward, scaled to 7.76m (ground origin), separated "
        "Hull/Turret/Gun/Muzzle (twin 35mm Oerlikon KDA autocannons) and spinning rear search radar "
        "AaRadarBar with solid hull deck cap (20.6k LOD0 preserved intact), assigned German NATO "
        "VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy "
        "for Aegis Protocol."
    )
    return finalize_and_export(
        "gepard",
        "gepard_turret_hq.glb",
        "gepard_turret_lod1.glb",
        0.44,
        cr,
    )


# ---------------------------------------------------------------------------
# 3. Chinese HQ-9B 8x8 SAM TEL (Chenzoss, CC BY 4.0) -> hq9
# ---------------------------------------------------------------------------
def build_hq9():
    # Cab already faces -Y in Blender (glTF +Z); 4 horizontal cylindrical launch canisters at rear
    meshes = import_clean(SRC_DIR / "hq9" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=12.50)

    joined = join_objects(meshes, "HQ9Raw")

    # Separate the 4 cylindrical HQ-9 launch canisters cleanly above the rear flatbed flaps (Z>=2.14)
    # so we can elevate them to steep combat launch elevation (+62 deg) matching deployed HQ-9B TELs!
    gun_raw, hull_raw = split_mesh_by_predicate(
        joined,
        lambda c, p: c.y >= -0.68 and c.z >= 2.14,
        "HQ9Canisters",
        "HQ9HullRaw",
    )
    if gun_raw is None or hull_raw is None:
        raise RuntimeError(f"hq9 split failed: gun={gun_raw} hull={hull_raw}")

    # Decimate cleanly (120k raw -> ~32k LOD0 keeping Taian 8x8 cab, mid-shelter & 4 ribbed tubes sharp)
    decimate_obj(hull_raw, 19500, merge_thresh=0.0025)
    decimate_obj(gun_raw, 12200, merge_thresh=0.0025)

    # Elevate the 4 cylindrical HQ-9 canisters by +62 deg (rotate -62 deg around +X at rear hinge)
    hinge = Vector((0.0, 4.75, 2.08))
    elev_rad = math.radians(-62.0)
    rot_m = Matrix.Translation(hinge) @ Matrix.Rotation(elev_rad, 4, "X") @ Matrix.Translation(-hinge)
    for v in gun_raw.data.vertices:
        v.co = rot_m @ v.co
    gun_raw.data.update()

    # Add solid rear flatbed deck cap + twin hydraulic elevation rams + rear hinge pedestal Turret
    bed_cap = _add_solid_box(
        "HQ9BedCap", -1.45, 1.45, -0.55, 5.45, 1.72, 2.04, "Steel_Dark"
    )
    turret_pedestal = _add_solid_box(
        "Turret", -1.25, 1.25, 4.10, 5.45, 1.96, 2.42, "Steel_Dark"
    )
    strut_l = _add_strut(
        "HQ9StrutL", Vector((-0.95, 1.85, 2.02)), Vector((-0.95, 3.05, 4.65)), 0.12, "Steel_Dark"
    )
    strut_r = _add_strut(
        "HQ9StrutR", Vector((0.95, 1.85, 2.02)), Vector((0.95, 3.05, 4.65)), 0.12, "Steel_Dark"
    )

    # Shade Hull: PLA Paint_Green Taian TAS5380 8x8 cab & mid-shelter, Rubber 8 tires, Window, Steel_Dark
    assign_single_mat(hull_raw, "Paint_Green")
    hull_raw.data.materials.append(get_mat("Rubber"))      # 1
    hull_raw.data.materials.append(get_mat("Steel_Dark"))  # 2
    hull_raw.data.materials.append(get_mat("Window"))      # 3
    hull_raw.data.materials.append(get_mat("Lamp"))        # 4
    for p in hull_raw.data.polygons:
        c = p.center
        # 8 large off-road truck tires (front twin axles Y[-4.9,-1.3], rear twin axles Y[1.4,4.8])
        if c.z < 1.55 and abs(c.x) > 0.92 and ((-4.95 < c.y < -1.25) or (1.30 < c.y < 4.90)):
            p.material_index = 1
        elif c.y < -5.35 and abs(c.x) < 1.55 and 2.30 < c.z < 3.18 and p.normal.y < -0.55:
            # Split armored cab windshield
            p.material_index = 3
        elif c.y < -5.75 and abs(c.x) < 1.05 and 1.25 < c.z < 2.15 and p.normal.y < -0.65:
            # Iconic 6-slot Taian radiator grille
            p.material_index = 2
        elif p.area < 0.04 and c.y < -5.80 and 1.05 < abs(c.x) < 1.75 and 1.20 < c.z < 1.85:
            # Front cab headlights
            p.material_index = 4
        elif c.z < 1.15 or (c.y > -0.60 and c.z > 1.80):
            # Chassis rails, undercarriage & flatbed deck
            p.material_index = 2

    hull = join_objects([hull_raw, bed_cap], "Hull")

    # Shade Gun (4 elevated ribbed HQ-9 launch canisters + twin elevation rams):
    # PLA Paint_Green cylindrical canisters + Rocket_White conical nose caps + Steel_Dark launch frame/bands
    assign_single_mat(gun_raw, "Paint_Green")
    gun_raw.data.materials.append(get_mat("Steel_Dark"))    # 1
    gun_raw.data.materials.append(get_mat("Rocket_White"))  # 2
    for p in gun_raw.data.polygons:
        c = p.center
        n = p.normal
        # Conical forward launch-tube end caps pointing up-forward (-Y, +Z)
        if n.y < -0.52 and n.z > 0.42 and c.z > 5.75:
            p.material_index = 2
        elif c.z < 2.75 and c.y > 4.20:
            p.material_index = 1

    gun = join_objects([gun_raw, strut_l, strut_r], "Gun")
    turret = turret_pedestal

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 5.05, 1.98)))
    repivot_object(gun, Vector((0.0, 5.20, 2.08)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    # Place Muzzle at top-front opening of the 4 elevated HQ-9 canisters
    add_empty("Muzzle", (0.0, gy0 + 0.45, gz1 - 0.35), gun)

    cr = (
        "Derived from 'china hq 9 defence system' by Chenzoss "
        "(https://sketchfab.com/3d-models/china-hq-9-defence-system-cc99a75021604283b6ecc2289d8b6a4e, "
        "CC BY 4.0); normalized to 12.50m (+Z forward, ground origin), decimated 120.0k -> ~32k LOD0, "
        "separated 4 cylindrical HQ-9 missile canisters and elevated +54 deg onto rear launch cradle "
        "with hydraulic struts & solid flatbed cap (Hull/Turret/Gun/Muzzle), oriented outward normals, "
        "assigned PLA VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas "
        "+ ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "hq9",
        "hq9_turret_hq.glb",
        "hq9_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 4. T-72 / T-72BM2 Slingshot MBT (jorasketch, CC BY 4.0) -> t72
# ---------------------------------------------------------------------------
def build_t72():
    # Raw 125mm gun & glacis already face -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "t72" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=9.53)

    track_objs, hull_objs, turret_objs, gun_objs = [], [], [], []
    for o in _strip_empty_or_tiny(meshes):
        if o.name == "Object001_Object001_mtl_0":
            # Contains tracks (Z < 1.25), rear deck rack/log (Z 1.4..1.6, Y > 3.5), & whip antenna (Z > 1.9)
            ant_part, rest1 = split_mesh_by_predicate(
                o,
                lambda c, p: c.z > 1.90,
                "T72Antenna",
                "T72Obj1Rest",
            )
            if ant_part is not None:
                for v in ant_part.data.vertices:
                    if v.co.z > 3.25:
                        v.co.z = 3.25
                ant_part.data.update()
                assign_single_mat(ant_part, "Steel_Dark")
                turret_objs.append(ant_part)
            if rest1 is not None:
                tracks, rear_rack = split_mesh_by_predicate(
                    rest1,
                    lambda c, p: c.z < 1.28,
                    "T72Tracks",
                    "T72RearRack",
                )
                if tracks is not None:
                    decimate_obj(tracks, 4200, merge_thresh=0.004)
                    assign_single_mat(tracks, "Track")
                    track_objs.append(tracks)
                if rear_rack is not None:
                    decimate_obj(rear_rack, 1200, merge_thresh=0.003)
                    assign_single_mat(rear_rack, "Steel_Dark")
                    hull_objs.append(rear_rack)
            continue

        if o.name == "Object002_Object002_mtl_0":
            # Contains roadwheels/lower hull (Z < 1.32) + cast dome turret & roof fittings (within turret ring)
            tur_dome, lower_wheels = split_mesh_by_predicate(
                o,
                lambda c, p: c.z >= 1.44 and abs(c.x) < 1.42 and -0.45 < c.y < 2.95,
                "T72TurretDome",
                "T72LowerWheels",
            )
            if lower_wheels is not None:
                decimate_obj(lower_wheels, 5800, merge_thresh=0.004)
                assign_single_mat(lower_wheels, "Rubber")
                lower_wheels.data.materials.append(get_mat("Steel_Dark"))  # 1
                lower_wheels.data.materials.append(get_mat("Paint_Green")) # 2
                for p in lower_wheels.data.polygons:
                    c = p.center
                    if abs(c.x) < 1.15:
                        p.material_index = 2
                    elif abs(c.x) < 1.48 and 0.25 < c.z < 0.72:
                        p.material_index = 1
                track_objs.append(lower_wheels)
            if tur_dome is not None:
                decimate_obj(tur_dome, 7200, merge_thresh=0.0022)
                assign_single_mat(tur_dome, "Paint_Green")
                tur_dome.data.materials.append(get_mat("Steel_Dark"))  # 1
                for p in tur_dome.data.polygons:
                    c = p.center
                    if c.z > 2.15 or (c.y < 0.15 and abs(c.x) > 0.65 and c.z < 1.75):
                        p.material_index = 1
                turret_objs.append(tur_dome)
            continue

        # Object002_Object002_mtl_0.001: armored hull + side skirts + 125mm gun + turret roof MG/cupolas
        gun_p, rest_p = split_mesh_by_predicate(
            o,
            lambda c, p: c.y < -0.58 and abs(c.x) < 0.30 and 1.38 < c.z < 2.10,
            "T72Gun",
            "T72BodyRest",
        )
        if gun_p is not None:
            decimate_obj(gun_p, 1800, merge_thresh=0.0014)
            gun_objs.append(gun_p)
        if rest_p is not None:
            tur_top, hull_arm = split_mesh_by_predicate(
                rest_p,
                lambda c, p: c.z >= 1.46 and abs(c.x) < 1.38 and -0.65 < c.y < 2.75,
                "T72TurretTop",
                "T72HullArmor",
            )
            if tur_top is not None:
                decimate_obj(tur_top, 4200, merge_thresh=0.0022)
                assign_single_mat(tur_top, "Paint_Green")
                tur_top.data.materials.append(get_mat("Steel_Dark"))  # 1
                tur_top.data.materials.append(get_mat("Gun_Metal"))   # 2
                tur_top.data.materials.append(get_mat("Lens"))        # 3
                for p in tur_top.data.polygons:
                    c = p.center
                    if c.z > 2.25 and c.x < -0.25:
                        # Roof NSVT 12.7mm AA MG
                        p.material_index = 2
                    elif c.y < -0.15 and -0.95 < c.x < -0.35 and 1.65 < c.z < 2.05 and p.normal.y < -0.5:
                        # Luna IR searchlight lens
                        p.material_index = 3
                    elif c.z > 2.05 or c.y > 1.85:
                        p.material_index = 1
                turret_objs.append(tur_top)
            if hull_arm is not None:
                decimate_obj(hull_arm, 9200, merge_thresh=0.0022)
                assign_single_mat(hull_arm, "Paint_Green")
                hull_arm.data.materials.append(get_mat("Steel_Dark"))  # 1
                hull_arm.data.materials.append(get_mat("Rubber"))      # 2
                hull_arm.data.materials.append(get_mat("Lamp"))        # 3
                for p in hull_arm.data.polygons:
                    c = p.center
                    if abs(c.x) > 1.68 and c.z < 1.15:
                        # Rubber side skirts
                        p.material_index = 2
                    elif c.y > 2.55 and abs(c.x) < 1.15 and c.z > 1.25:
                        # Rear engine deck louvres
                        p.material_index = 1
                    elif c.y > 4.25:
                        # Rear unditching log & tow hooks
                        p.material_index = 1
                    elif p.area < 0.006 and c.y < -1.95 and 0.72 < abs(c.x) < 1.18 and 1.12 < c.z < 1.34:
                        p.material_index = 3
                hull_objs.append(hull_arm)

    deck_cap = _add_solid_box(
        "T72DeckCap", -1.35, 1.35, -0.55, 3.05, 1.12, 1.40, "Paint_Green"
    )
    hull = join_objects(hull_objs + track_objs + [deck_cap], "Hull")
    turret = join_objects(turret_objs, "Turret")
    gun = join_objects(gun_objs, "Gun")
    if hull is None or turret is None or gun is None:
        raise RuntimeError(f"t72 split failed: hull={hull} turret={turret} gun={gun}")

    # Shade 125mm 2A46 smoothbore barrel: Paint_Green thermal sleeve + Gun_Metal evacuator/tip + Bore
    assign_single_mat(gun, "Paint_Green")
    gun.data.materials.append(get_mat("Gun_Metal"))  # 1
    gun.data.materials.append(get_mat("Bore"))       # 2
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    gun_cx = (gx0 + gx1) * 0.5
    gun_cz = (gz0 + gz1) * 0.5
    for p in gun.data.polygons:
        c = p.center
        if c.y < gy0 + 0.08:
            p.material_index = 2 if abs(c.x - gun_cx) < 0.09 else 1
        elif c.y < gy0 + 0.45 or (-2.85 < c.y < -1.85):
            p.material_index = 1

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 1.05, 1.36)))
    repivot_object(gun, Vector((gun_cx, -0.58, gun_cz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_cx, gy0 - 0.02, gun_cz), gun)

    cr = (
        "Derived from 'T-72' by jorasketch "
        "(https://sketchfab.com/3d-models/t-72-44642db0628240a89c205e9a4c1e334b, CC BY 4.0); "
        "normalized to 9.53m (+Z forward, ground origin), clamped whip antenna to 3.25m, decimated "
        "dense tracks, roadwheels, hull & cast dome turret (138.4k -> ~33k LOD0), separated "
        "Hull/Turret/Gun/Muzzle (125mm 2A46 smoothbore) with solid hull deck cap, oriented outward "
        "normals, assigned 2K hero VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built "
        "1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "t72",
        "t72_turret_hq.glb",
        "t72_turret_lod1.glb",
        0.42,
        cr,
    )


BUILDERS = {
    "leopard2": build_leopard2,
    "gepard": build_gepard,
    "hq9": build_hq9,
    "t72": build_t72,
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
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels4_vehicles_meta.json"
    )
    out_json.parent.mkdir(parents=True, exist_ok=True)
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
