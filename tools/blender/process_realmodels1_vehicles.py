#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 4 realmodels1 vetted Sketchfab vehicle GLBs
into Aegis Protocol game-ready LOD0, LOD1 (1-surface Vehicle_LOD1_Atlas + ShadowProxy),
and Godot prefabs.

Processed roles:
  - t14_armata <- t14_scurvywoof  (Russian T-14 Armata MBT, hero 2K PBR)
  - bmpt       <- bmpt_sanderwolf (Russian BMPT Terminator 2)
  - tor_m2     <- torm2_chenzoss  (Russian 9K332 Tor-M2 tracked SAM + spinning AaRadarBar)
  - m109a7     <- m109a6_txy2u    (US M109A7 Paladin 155 mm tracked SPH)

Usage:
  blender -b -P tools/blender/process_realmodels1_vehicles.py -- [--only role1,role2]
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
    total_tris,
    world_aabb,
)

SRC_DIR = Path(
    os.environ.get(
        "SF_DL_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl",
    )
)


def _strip_empty_or_tiny(objs):
    out = []
    for o in objs:
        if o is None or o.type != "MESH" or len(o.data.polygons) == 0:
            if o is not None:
                bpy.data.objects.remove(o, do_unlink=True)
            continue
        out.append(o)
    return out


# ---------------------------------------------------------------------------
# 1. T-14 Armata (ScurvyWoof, CC BY 4.0) -> t14_armata
# ---------------------------------------------------------------------------
def build_t14_armata():
    # Front/gun already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "t14_scurvywoof" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=10.80)

    # Identify Hull vs Turret objects by Z bounds & known layout from inspection:
    # Hull objects sit below Z=1.76; Turret + RCWS objects have Z_min >= 1.50 and Z_max > 1.78
    # (Object_12 is driver periscope on hull at Z=[1.60,1.71], Y=[-0.54,0.13])
    hull_objs, turret_raw = [], []
    for o in meshes:
        x0, x1, y0, y1, z0, z1 = world_aabb([o])
        mname = (
            o.material_slots[0].material.name
            if o.material_slots and o.material_slots[0].material
            else ""
        )
        # Map raw untextured material slots to shared VehicleMaterials recipes
        if mname in ("Material", "Material.001"):
            assign_single_mat(o, "Paint_Olive")
        elif mname == "Material.002":
            assign_single_mat(o, "Steel_Dark")
        elif mname == "Material.003":
            assign_single_mat(o, "Gun_Metal" if z0 > 1.5 else "Steel_Dark")
        elif mname == "Material.004":
            assign_single_mat(o, "Rubber")
        elif mname == "Material.005":
            assign_single_mat(o, "Lamp")
        elif mname == "Material.006":
            assign_single_mat(o, "Lamp_Red")
        elif mname == "Material.007":
            assign_single_mat(o, "Bore")
        elif mname == "Material.008":
            assign_single_mat(o, "Lens")
        elif mname == "Material.009":
            assign_single_mat(o, "Lens")
        elif mname == "Material.010":
            assign_single_mat(o, "Track" if z0 < 0.5 else "Steel_Dark")
        else:
            assign_single_mat(o, "Paint_Olive")

        if z1 > 1.78 or (z0 >= 1.55 and (y0 < -2.8 or y1 > 0.25)):
            turret_raw.append(o)
        else:
            hull_objs.append(o)

    hull = join_objects(hull_objs, "Hull")
    turret_all = join_objects(turret_raw, "TurretAll")

    # Separate 125mm 2A82-1M gun barrel (extends forward from mantlet Y=-0.52 to Y=-5.40)
    gun, turret = split_mesh_by_predicate(
        turret_all,
        lambda c, p: c.y < -0.52 and abs(c.x) < 0.34 and 1.50 < c.z < 2.22,
        "Gun",
        "Turret",
    )
    if gun is None or turret is None:
        raise RuntimeError("t14_armata: failed to split Gun from Turret")

    # Give gun barrel clean Gun_Metal/Paint_Olive contrast while keeping Bore tip
    gun_metal = get_mat("Gun_Metal")
    bore_mat = get_mat("Bore")
    paint_mat = get_mat("Paint_Olive")
    gun.data.materials.clear()
    gun.data.materials.append(paint_mat)  # 0: thermal shroud
    gun.data.materials.append(gun_metal)  # 1: exposed steel rings/muzzle
    gun.data.materials.append(bore_mat)   # 2: bore interior
    for p in gun.data.polygons:
        c = p.center
        if c.y < -5.30:
            p.material_index = 2
        elif c.y < -4.75 or (-3.0 < c.y < -2.4):
            p.material_index = 1
        else:
            p.material_index = 0

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0004)

    # Turret ring pivot centered on turret base; gun pivot at mantlet; muzzle at barrel tip
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_z = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 1.15, 1.70)))
    repivot_object(gun, Vector((0.0, -0.52, muzzle_z)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gy0 - 0.02, muzzle_z), gun)

    cr = (
        "Derived from 'T-14 Armata (low-poly)' by ScurvyWoof "
        "(https://sketchfab.com/3d-models/1297ecea4be840dab4c1eccffa79e6f3, CC BY 4.0); "
        "normalized to 10.8m +Z forward, separated Hull/Turret/Gun/Muzzle, assigned "
        "VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas "
        "+ ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "t14_armata",
        "t14_armata_turret_hq.glb",
        "t14_armata_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 2. BMPT Terminator 2 (SanderWolf_, CC BY 4.0) -> bmpt
# ---------------------------------------------------------------------------
def build_bmpt():
    # Front/twin 30mm guns already face -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "bmpt_sanderwolf" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=7.20)

    hull_objs, turret_raw = [], []
    for o in meshes:
        x0, x1, y0, y1, z0, z1 = world_aabb([o])
        if z0 > 1.40:
            # Object_6: combat module + twin 30mm + quad Ataka pods + antenna
            turret_raw.append(o)
        elif z1 < 1.30:
            # Tracks (Object_7 widest X[-1.61,1.61]) vs roadwheels (Object_2/3/5)
            if (x1 - x0) > 3.10:
                assign_single_mat(o, "Track")
            else:
                assign_single_mat(o, "Rubber")
            hull_objs.append(o)
        else:
            # Main hull + ERA side skirts (Object_4)
            assign_single_mat(o, "Paint_Olive")
            hull_objs.append(o)

    hull = join_objects(hull_objs, "Hull")
    turret_all = join_objects(turret_raw, "TurretAll")

    # Trim ultra-tall thin whip antenna above Z=3.45 so height matches real 3.45m BMPT
    _, turret_all = split_mesh_by_predicate(
        turret_all,
        lambda c, p: c.z > 3.45,
        "DropAntenna",
        "TurretClean",
    )
    drop_a = bpy.data.objects.get("DropAntenna")
    if drop_a is not None:
        bpy.data.objects.remove(drop_a, do_unlink=True)

    # Fix SanderWolf mixed/inverted face normals BEFORE splitting Gun so cull_back is 100% solid!
    for o in (hull, turret_all):
        fix_outward_normals(o, weld_dist=0.0005)
        orient_faces_outward_raycast(o)

    # Split twin 30mm 2A42 barrels (Y < -0.25, abs(X) < 0.26, Z > 2.05) into Gun
    gun, turret = split_mesh_by_predicate(
        turret_all,
        lambda c, p: c.y < -0.25 and abs(c.x) < 0.28 and c.z > 2.05,
        "Gun",
        "Turret",
    )
    if gun is None or turret is None:
        raise RuntimeError("bmpt: failed to split Gun from Turret")

    # Shade Hull accents (engine deck grille, headlights, tracks already Track/Rubber)
    hull_paint = get_mat("Paint_Olive")
    hull_steel = get_mat("Steel_Dark")
    hull_lamp = get_mat("Lamp")
    if len(hull.data.materials) == 0:
        hull.data.materials.append(hull_paint)
    steel_idx = len(hull.data.materials)
    hull.data.materials.append(hull_steel)
    lamp_idx = len(hull.data.materials)
    hull.data.materials.append(hull_lamp)
    for p in hull.data.polygons:
        c = p.center
        cur_m = hull.data.materials[p.material_index].name.split(".")[0]
        if cur_m in ("Track", "Rubber"):
            continue
        if p.area < 0.012 and c.y < -3.05 and 0.60 < abs(c.x) < 0.90 and 1.15 < c.z < 1.48:
            p.material_index = lamp_idx
        elif c.y > 1.75 and abs(c.x) < 1.15 and c.z > 1.45:
            p.material_index = steel_idx

    # Shade Turret: olive armor + dark steel Ataka pods/mount + red missile caps + optics lens
    t_paint = get_mat("Paint_Olive")
    t_steel = get_mat("Steel_Dark")
    t_lens = get_mat("Lens")
    t_red = get_mat("Lamp_Red")
    turret.data.materials.clear()
    turret.data.materials.append(t_paint)  # 0
    turret.data.materials.append(t_steel)  # 1
    turret.data.materials.append(t_lens)   # 2
    turret.data.materials.append(t_red)    # 3
    for p in turret.data.polygons:
        c = p.center
        if abs(c.x) > 0.72 and c.y < -0.45 and c.z > 2.25:
            p.material_index = 3
        elif abs(c.x) > 0.70 and c.z > 2.20:
            p.material_index = 1
        elif c.z > 2.75 and c.y > 0.45:
            p.material_index = 2 if c.y < 0.75 else 1
        else:
            p.material_index = 0

    assign_single_mat(gun, "Gun_Metal")

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_z = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 0.35, 1.75)))
    repivot_object(gun, Vector((0.0, -0.24, muzzle_z)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gy0 - 0.02, muzzle_z), gun)

    cr = (
        "Derived from 'BMPT Terminator 2' by SanderWolf_ "
        "(https://sketchfab.com/3d-models/8d023ae2bccb473ca0af973397b58e6d, CC BY 4.0); "
        "normalized to 7.2m +Z forward, recalculated outward normals, separated "
        "Hull/Turret/Gun/Muzzle, assigned VehicleMaterials PBR slots, baked COLOR_0 "
        "AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "bmpt",
        "bmpt_turret_hq.glb",
        "bmpt_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 3. Tor-M2 SAM-15 (Chenzoss, CC BY 4.0) -> tor_m2
# ---------------------------------------------------------------------------
def build_tor_m2():
    # Raw faces +Y -> rotate 180 deg Z so front glacis & engagement radar face -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "torm2_chenzoss" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=7.50)

    joined = join_objects(meshes, "TorRaw")
    # Split into 4 clean functional regions BEFORE decimation so each gets ideal tri budget:
    # 1) Top spinning search radar + IFF cage (AaRadarBar): Z >= 3.52 and Y > 0.85
    radar_bar, rest1 = split_mesh_by_predicate(
        joined,
        lambda c, p: c.z >= 3.52 and c.y > 0.85,
        "AaRadarBar",
        "TorRest1",
    )
    # 2) Tracked lower chassis / wheels (super dense 53k tris in Z < 1.15): decimate aggressively
    tracks_low, rest2 = split_mesh_by_predicate(
        rest1,
        lambda c, p: c.z < 1.15,
        "TorTracksLow",
        "TorRest2",
    )
    # 3) Turret body (Z >= 1.82 and -2.25 < Y < 2.55, leaving rear hull whip antennas on Hull)
    turret_all, hull_upper = split_mesh_by_predicate(
        rest2,
        lambda c, p: c.z >= 1.82 and -2.25 < c.y < 2.55,
        "TorTurretAll",
        "TorHullUpper",
    )
    # 4) Front phased-array engagement radar on turret nose -> Gun node for TurretAnimator
    gun, turret = split_mesh_by_predicate(
        turret_all,
        lambda c, p: c.y < -1.20 and c.z >= 2.25,
        "Gun",
        "Turret",
    )
    if radar_bar is None or turret is None or gun is None:
        raise RuntimeError(
            f"tor_m2 split failed: radar={radar_bar} turret={turret} gun={gun}"
        )

    # Decimate each part sensibly (120k raw -> ~33k LOD0 keeping turret & radar crisp)
    decimate_obj(tracks_low, 11500, merge_thresh=0.002)
    decimate_obj(hull_upper, 7500, merge_thresh=0.0015)
    decimate_obj(turret, 9500, merge_thresh=0.0015)
    decimate_obj(gun, 2200, merge_thresh=0.001)
    decimate_obj(radar_bar, 3200, merge_thresh=0.001)

    # Material assignments on tracks_low: outer belts Track, inner wheels Rubber, inner belly Olive
    assign_single_mat(tracks_low, "Track")
    m_rub = get_mat("Rubber")
    m_oli = get_mat("Paint_Olive")
    tracks_low.data.materials.append(m_rub)  # 1
    tracks_low.data.materials.append(m_oli)  # 2
    for p in tracks_low.data.polygons:
        c = p.center
        if abs(c.x) < 1.05:
            p.material_index = 2
        elif 0.14 < c.z < 0.86 and abs(c.x) > 1.38:
            p.material_index = 1

    # Hull upper: Paint_Olive + Steel_Dark deck grilles/mufflers + Window/Lamp
    assign_single_mat(hull_upper, "Paint_Olive")
    m_st = get_mat("Steel_Dark")
    m_win = get_mat("Window")
    m_lmp = get_mat("Lamp")
    hull_upper.data.materials.append(m_st)   # 1
    hull_upper.data.materials.append(m_win)  # 2
    hull_upper.data.materials.append(m_lmp)  # 3
    for p in hull_upper.data.polygons:
        c = p.center
        if p.area < 0.010 and c.y < -3.50 and 0.95 < abs(c.x) < 1.35 and 1.35 < c.z < 1.60:
            p.material_index = 3
        elif c.y > 2.55 and c.z > 1.60:
            p.material_index = 1

    hull = join_objects([tracks_low, hull_upper], "Hull")

    # Turret: Paint_Olive + dark steel VLS deck hatch & mechanical fittings
    assign_single_mat(turret, "Paint_Olive")
    turret.data.materials.append(get_mat("Steel_Dark"))  # 1
    for p in turret.data.polygons:
        c = p.center
        if c.z > 3.25 and -0.85 < c.y < 0.85 and abs(c.x) < 0.75:
            p.material_index = 1

    # Gun (front engagement radar): Radar panel face + Steel_Dark mount
    assign_single_mat(gun, "Radar")
    gun.data.materials.append(get_mat("Steel_Dark"))  # 1
    for p in gun.data.polygons:
        if p.center.y > -1.45:
            p.material_index = 1

    # AaRadarBar (top search radar + IFF cage): Radar dish + Steel_Dark IFF cage/mast
    assign_single_mat(radar_bar, "Radar")
    radar_bar.data.materials.append(get_mat("Steel_Dark"))  # 1
    for p in radar_bar.data.polygons:
        c = p.center
        if c.z > 4.68 or c.z < 3.72:
            p.material_index = 1

    for o in (hull, turret, gun, radar_bar):
        fix_outward_normals(o, weld_dist=0.0005)

    rx0, rx1, ry0, ry1, rz0, rz1 = world_aabb([radar_bar])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 0.15, 1.82)))
    repivot_object(gun, Vector((0.0, (gy0 + gy1) * 0.5, (gz0 + gz1) * 0.5)))
    repivot_object(radar_bar, Vector((0.0, (ry0 + ry1) * 0.5, rz0)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    parent_keep_world(radar_bar, turret)
    # Place Muzzle at top of the vertical launch bay so SAMs launch straight from the turret
    add_empty("Muzzle", (0.0, 0.0, tz1 + 0.05), gun)

    cr = (
        "Derived from 'Tor-M2 (SAM-15)' by Chenzoss "
        "(https://sketchfab.com/3d-models/f7df8c790fd14a3cba9e8b863715abcf, CC BY 4.0); "
        "rotated 180 deg to +Z forward, scaled to 7.5m, decimated 120k -> ~34k LOD0, "
        "separated Hull/Turret/Gun/Muzzle and spinning AaRadarBar, assigned "
        "VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas "
        "+ ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "tor_m2",
        "tor_m2_turret_hq.glb",
        "tor_m2_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 4. M109A6/A7 Paladin (Txy2u, CC BY 4.0) -> m109a7
# ---------------------------------------------------------------------------
def build_m109a7():
    # Raw barrel points +Y -> rotate 180 deg Z so front & 155mm barrel face -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "m109a6_txy2u" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=9.10)

    # First decimate the super-dense track/roadwheel/hub objects aggressively (~93k -> ~11k!)
    track_objs, wheel_objs, hull_small, body_objs = [], [], [], []
    for o in _strip_empty_or_tiny(meshes):
        b = world_aabb([o])
        tris = count_tris(o)
        if o.name in ("Object_13", "Object_14"):
            decimate_obj(o, 3600, merge_thresh=0.002)
            assign_single_mat(o, "Track")
            track_objs.append(o)
        elif o.name in ("Object_9", "Object_10"):
            decimate_obj(o, 2800, merge_thresh=0.002)
            assign_single_mat(o, "Rubber")
            wheel_objs.append(o)
        elif o.name in ("Object_25", "Object_26"):
            decimate_obj(o, 650, merge_thresh=0.003)
            assign_single_mat(o, "Steel_Dark")
            hull_small.append(o)
        elif o.name in ("Object_30", "Object_31"):
            # Rear taillights/reflectors (5k tris raw!)
            decimate_obj(o, 350, merge_thresh=0.002)
            assign_single_mat(o, "Lamp_Red")
            hull_small.append(o)
        elif o.name in ("Object_33", "Object_34", "Object_4"):
            # Front headlights
            decimate_obj(o, 300, merge_thresh=0.002)
            assign_single_mat(o, "Lamp")
            hull_small.append(o)
        elif o.name in ("Object_19",):
            # Front barrel travel lock on hull glacis (5.8k raw!)
            decimate_obj(o, 1100, merge_thresh=0.002)
            assign_single_mat(o, "Steel_Dark")
            hull_small.append(o)
        elif o.name in ("Object_18", "Object_28"):
            # Rear hull spades & doors (9.6k raw!)
            decimate_obj(o, 1400, merge_thresh=0.002)
            assign_single_mat(o, "Steel_Dark" if o.name == "Object_28" else "Paint_Tan")
            hull_small.append(o)
        else:
            # Main armor/turret/barrel/details -> assign tan or dark steel by raw material
            mname = (
                o.material_slots[0].material.name
                if o.material_slots and o.material_slots[0].material
                else ""
            )
            if mname in ("Material.002", "Material.016"):
                assign_single_mat(o, "Steel_Dark")
            elif mname in ("Material.013",):
                assign_single_mat(o, "Lens")
            else:
                assign_single_mat(o, "Paint_Tan")
            if tris > 4200:
                decimate_obj(o, int(tris * 0.55), merge_thresh=0.0015)
            body_objs.append(o)

    body_all = join_objects(body_objs, "M109BodyAll")

    # Separate 155mm M284 cannon barrel + muzzle brake + mantlet forward of Y=-0.42
    # Barrel rises from Z~1.75 at Y=-0.42 up to Z~3.08 at Y=-4.55, centered in X (|X| < 0.42)
    gun, body_rest = split_mesh_by_predicate(
        body_all,
        lambda c, p: c.y < -0.40 and abs(c.x) < 0.42 and c.z > 1.56,
        "Gun",
        "M109NoGun",
    )
    # Separate boxy Paladin turret (Z >= 1.44 and Y > -0.65) from lower hull
    turret, hull_body = split_mesh_by_predicate(
        body_rest,
        lambda c, p: c.z >= 1.44 and c.y > -0.65,
        "Turret",
        "M109HullBody",
    )
    if gun is None or turret is None:
        raise RuntimeError(f"m109a7 split failed: gun={gun} turret={turret}")

    hull = join_objects([hull_body] + track_objs + wheel_objs + hull_small, "Hull")

    # Cap total LOD0 strictly <= 36k tris
    decimate_obj(hull, 18500, merge_thresh=0.0015)
    decimate_obj(turret, 12500, merge_thresh=0.0012)
    decimate_obj(gun, 2800, merge_thresh=0.001)

    # Give the 155mm gun barrel metallic gun-steel & bore contrast + tan recoil cradle
    m_tan = get_mat("Paint_Tan")
    m_gm = get_mat("Gun_Metal")
    m_bore = get_mat("Bore")
    gun.data.materials.clear()
    gun.data.materials.append(m_tan)   # 0: tan barrel sleeve & cradle
    gun.data.materials.append(m_gm)    # 1: muzzle brake & fume extractor bands
    gun.data.materials.append(m_bore)  # 2: muzzle bore
    for p in gun.data.polygons:
        c = p.center
        if c.y < -4.35:
            p.material_index = 2 if abs(c.x) < 0.10 else 1
        elif c.y < -3.75 or (-2.75 < c.y < -1.95):
            p.material_index = 1
        else:
            p.material_index = 0

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    # Barrel is elevated; pivot at mantlet (0, -0.40, 1.88), muzzle at barrel tip (0, gy0, gz1 - 0.14)
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 1.85, 1.44)))
    repivot_object(gun, Vector((0.0, -0.40, 1.88)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gy0 - 0.02, gz1 - 0.14), gun)

    cr = (
        "Derived from 'M109A6 Paladin' by Txy2u "
        "(https://sketchfab.com/3d-models/9c64279e743f4c14acf19000edba3ae2, CC BY 4.0); "
        "rotated 180 deg to +Z forward, scaled to 9.1m, decimated tracks/wheels & hull "
        "174k -> ~34k LOD0, separated Hull/Turret/Gun/Muzzle, assigned US desert-tan "
        "VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas "
        "+ ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "m109a7",
        "m109a7_turret_hq.glb",
        "m109a7_turret_lod1.glb",
        0.43,
        cr,
    )


BUILDERS = {
    "t14_armata": build_t14_armata,
    "bmpt": build_bmpt,
    "tor_m2": build_tor_m2,
    "m109a7": build_m109a7,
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
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels1_vehicles_meta.json"
    )
    out_json.parent.mkdir(parents=True, exist_ok=True)
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
