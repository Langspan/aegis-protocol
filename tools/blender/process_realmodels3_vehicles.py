#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 5 vetted realmodels3 heavy ground-vehicle GLBs
into Aegis Protocol game-ready LOD0, LOD1 (1-surface Vehicle_LOD1_Atlas + ShadowProxy),
and Godot prefabs.

Processed roles (1 other download rejected on wrong subject: kirpi is a hedgehog animal, not an MRAP):
  - altay   <- altay   (Turkish Altay MBT, 2K hero PBR)
  - leclerc <- leclerc (French Char Leclerc XLR MBT, 2K hero PBR)
  - oplot   <- oplot   (Ukrainian T-84 BM Oplot-M MBT, 2K hero PBR)
  - pzh2000 <- pzh2000 (German Panzerhaubitze 2000 155mm SPH)
  - buk     <- buk     (Buk-M2EK / Buk-MB3K 6x6 wheeled medium SAM TELAR)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/process_realmodels3_vehicles.py -- [--only role1,role2]
"""

import json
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
    world_aabb,
)

SRC_DIR = Path(
    os.environ.get(
        "SF_DL3_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl3",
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
# 1. Turkish Altay MBT (Kellot, CC BY 4.0) -> altay
# ---------------------------------------------------------------------------
def build_altay():
    # Raw barrel points +X -> rotate -90 deg Z so front & 120mm gun face -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "altay" / "model.glb", rot_z_deg=-90.0)
    # Remove the 2 oversized parade flags before normalizing scale so length & height are true tank
    kept = []
    for o in _strip_empty_or_tiny(meshes):
        if _mat_name(o) == "flag" or o.name in ("Object_44", "Object_39"):
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        kept.append(o)
    normalize_scale_and_ground(kept, target_len_y=10.30)

    track_objs, hull_objs, turret_objs, gun_objs = [], [], [], []
    body_obj = None
    for o in kept:
        m = _mat_name(o)
        b = world_aabb([o])
        tris = count_tris(o)

        # 120mm L/55 barrel
        if o.name == "Object_21":
            gun_objs.append(o)
            continue

        # Combined hull + turret armor shell (Object_4)
        if o.name == "Object_4":
            body_obj = o
            continue

        # Lower tracks, sprockets, and roadwheels (46.6k raw -> ~12k)
        if m in ("palett", "palett_dark") and b[5] < 1.25:
            if tris > 12000:
                decimate_obj(o, 4400, merge_thresh=0.004)
                assign_single_mat(o, "Track")
            elif tris > 6000:
                decimate_obj(o, 2800, merge_thresh=0.003)
                assign_single_mat(o, "Rubber" if m == "palett_dark" else "Steel_Dark")
            else:
                decimate_obj(o, 600, merge_thresh=0.003)
                assign_single_mat(o, "Track" if m == "palett" else "Steel_Dark")
            track_objs.append(o)
            continue

        # Front headlights on hull glacis
        if o.name == "Object_7":
            assign_single_mat(o, "Lamp")
            hull_objs.append(o)
            continue

        # Everything else is mounted on the turret (mantlet, ring, RCWS MG, smoke pods, sights, antennas)
        if b[5] > 3.65 and (b[1] - b[0]) < 0.45:
            # Trim the 2 tall rear flagpoles/antennas down to tactical 3.60 m height
            for v in o.data.vertices:
                if v.co.z > 3.60:
                    v.co.z = 3.60
            o.data.update()
            decimate_obj(o, 180, merge_thresh=0.003)
            assign_single_mat(o, "Steel_Dark")
        elif o.name == "Object_32":
            # High-poly MG ammo belt -> decimate cleanly
            decimate_obj(o, 320, merge_thresh=0.002)
            assign_single_mat(o, "Brass")
        elif o.name == "Object_26":
            assign_single_mat(o, "Lamp")
        elif o.name in ("Object_20", "Object_41"):
            assign_single_mat(o, "Paint_Drab")
        elif m == "barrel":
            assign_single_mat(o, "Gun_Metal")
        elif o.name == "Object_34":
            # Commander panoramic sight housing + glass
            assign_single_mat(o, "Steel_Dark")
            o.data.materials.append(get_mat("Lens"))
            for p in o.data.polygons:
                if p.center.y < 3.85 and p.center.z > 3.30:
                    p.material_index = 1
        else:
            assign_single_mat(o, "Steel_Dark")
        turret_objs.append(o)

    if body_obj is None:
        raise RuntimeError("altay missing main body Object_4")

    # Split Object_4 cleanly at hull deck Z = 1.92
    turret_shell, hull_shell = split_mesh_by_predicate(
        body_obj,
        lambda c, p: c.z >= 1.92,
        "AltayTurretShell",
        "AltayHullShell",
    )
    if turret_shell is None or hull_shell is None:
        raise RuntimeError(f"altay body split failed: turret={turret_shell} hull={hull_shell}")

    # Shade hull shell: Turkish NATO Paint_Drab armor + Steel_Dark rear engine deck grilles
    assign_single_mat(hull_shell, "Paint_Drab")
    hull_shell.data.materials.append(get_mat("Steel_Dark"))  # 1
    for p in hull_shell.data.polygons:
        c = p.center
        if c.y > 2.95 and abs(c.x) < 1.30 and c.z > 1.55:
            p.material_index = 1
        elif c.y < -1.85 and c.z < 0.72:
            p.material_index = 1

    # Solid hull deck cap beneath turret ring so turret yaw never shows gaps
    deck_cap = _add_solid_box(
        "AltayDeckCap", -1.32, 1.32, -0.55, 3.65, 1.50, 1.88, "Paint_Drab"
    )
    hull = join_objects([hull_shell, deck_cap] + hull_objs + track_objs, "Hull")

    # Shade turret shell: Turkish Paint_Drab + Lens gunner sight aperture
    assign_single_mat(turret_shell, "Paint_Drab")
    turret_shell.data.materials.append(get_mat("Lens"))  # 1
    for p in turret_shell.data.polygons:
        c = p.center
        if c.y < -0.40 and 0.40 < abs(c.x) < 1.15 and 2.55 < c.z < 3.05:
            p.material_index = 1
    turret = join_objects([turret_shell] + turret_objs, "Turret")

    gun = join_objects(gun_objs, "Gun")
    if hull is None or turret is None or gun is None:
        raise RuntimeError(f"altay join failed: hull={hull} turret={turret} gun={gun}")

    # Shade 120mm L/55 barrel: Paint_Drab thermal sleeve + Gun_Metal evacuator/muzzle + Bore
    assign_single_mat(gun, "Paint_Drab")
    gun.data.materials.append(get_mat("Gun_Metal"))  # 1
    gun.data.materials.append(get_mat("Bore"))       # 2
    for p in gun.data.polygons:
        c = p.center
        if c.y < -5.06:
            p.material_index = 2 if abs(c.x) < 0.09 else 1
        elif c.y < -4.70 or (-3.05 < c.y < -2.05):
            p.material_index = 1

    for o in (hull, turret, gun):
        orient_faces_outward_raycast(o)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_z = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 2.20, 1.90)))
    repivot_object(gun, Vector((0.0, -0.76, muzzle_z)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gy0 - 0.02, muzzle_z), gun)

    cr = (
        "Derived from 'Turkish Altay Tank' by Kellot "
        "(https://sketchfab.com/3d-models/turkish-altay-tank-989a8def4b534ca2aab9cddeea41bd4b, "
        "CC BY 4.0); rotated -90 deg Z to +Z forward, removed oversized parade flags, scaled to "
        "10.3m (ground origin), trimmed tall rear antenna poles to 3.6m, decimated dense tracks & "
        "roadwheels (59.6k -> ~22k LOD0), separated Hull/Turret/Gun/Muzzle with solid hull deck "
        "cap, assigned 2K hero VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface "
        "LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "altay",
        "altay_turret_hq.glb",
        "altay_turret_lod1.glb",
        0.43,
        cr,
    )


# ---------------------------------------------------------------------------
# 2. French Char Leclerc XLR MBT (andertan, CC BY 4.0) -> leclerc
# ---------------------------------------------------------------------------
def build_leclerc():
    # Raw barrel points +X -> rotate -90 deg Z so front & 120mm gun face -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "leclerc" / "model.glb", rot_z_deg=-90.0)
    normalize_scale_and_ground(meshes, target_len_y=9.87)

    hull_objs, turret_objs, gun_objs = [], [], []
    for o in _strip_empty_or_tiny(meshes):
        b = world_aabb([o])
        m = _mat_name(o)
        tris = count_tris(o)

        # Gun objects: extending forward Y < -3.0 or gun mantlet cylinder (Y in [-4.95, -0.60], |X| < 0.25, Z > 1.65)
        if b[2] < -3.0 or (b[3] < -0.55 and b[4] > 1.65 and abs(b[0]) < 0.30 and abs(b[1]) < 0.30):
            if m in ("Material.005", "Material.001", "Material.002"):
                assign_single_mat(o, "Gun_Metal")
            elif m == "Nato_black.001":
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_GreyGreen")
            gun_objs.append(o)
            continue

        # Turret objects: sitting above Z >= 1.24 and Y in [-0.95, 3.72]
        if b[4] >= 1.24 and b[2] >= -0.95 and b[3] <= 3.72 and b[5] > 1.90:
            if m == "glass":
                assign_single_mat(o, "Lens")
            elif m in ("Dark", "Material.001"):
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_GreyGreen")
            turret_objs.append(o)
            continue

        # Hull, tracks, roadwheels, headlights
        if tris > 30000:
            # Object_5 (37.4k) & Object_6 (36.6k): individual track links & running gear
            decimate_obj(o, 5600, merge_thresh=0.003)
            assign_single_mat(o, "Track" if b[5] < 1.25 else "Rubber")
            if b[5] >= 1.25:
                o.data.materials.append(get_mat("Track"))
                o.data.materials.append(get_mat("Steel_Dark"))
                for p in o.data.polygons:
                    if p.center.z > 0.95:
                        p.material_index = 2
                    elif p.center.z < 0.25 or p.center.y < -1.45 or p.center.y > 3.90:
                        p.material_index = 1
        elif tris > 12000:
            # Object_23 (18.2k): main armored hull shell & composite side skirts
            decimate_obj(o, 11500, merge_thresh=0.0018)
            assign_single_mat(o, "Paint_GreyGreen")
            o.data.materials.append(get_mat("Steel_Dark"))  # 1
            for p in o.data.polygons:
                c = p.center
                if c.y > 3.05 and abs(c.x) < 1.28 and c.z > 1.28:
                    p.material_index = 1
        elif m in ("Glow_Glass", "High_Gloss_Plastic", "Basic_Glass", "Fake_Glass"):
            assign_single_mat(o, "Lamp" if m in ("Glow_Glass", "Basic_Glass") else "Lens")
        elif m in ("Dark", "Nato_black") or m.startswith("Nato_black."):
            if tris > 1500:
                decimate_obj(o, int(tris * 0.65), merge_thresh=0.002)
            assign_single_mat(o, "Steel_Dark")
        else:
            assign_single_mat(o, "Paint_GreyGreen")
        hull_objs.append(o)

    deck_cap = _add_solid_box(
        "LeclercDeckCap", -1.25, 1.25, -0.70, 3.25, 1.12, 1.34, "Paint_GreyGreen"
    )
    hull = join_objects(hull_objs + [deck_cap], "Hull")
    turret = join_objects(turret_objs, "Turret")
    gun = join_objects(gun_objs, "Gun")
    if hull is None or turret is None or gun is None:
        raise RuntimeError(f"leclerc split failed: hull={hull} turret={turret} gun={gun}")

    # Shade Gun tip bore cleanly
    if "Bore" not in [s.material.name for s in gun.material_slots if s.material]:
        gun.data.materials.append(get_mat("Bore"))
    bore_idx = [s.material.name for s in gun.material_slots].index("Bore")
    for p in gun.data.polygons:
        if p.center.y < -4.88 and abs(p.center.x - 0.02) < 0.07:
            p.material_index = bore_idx

    # Shade turret roof sights & bustle rail nicely
    if "Lens" not in [s.material.name for s in turret.material_slots if s.material]:
        turret.data.materials.append(get_mat("Lens"))
    lens_idx = [s.material.name for s in turret.material_slots].index("Lens")
    for p in turret.data.polygons:
        c = p.center
        if c.z > 2.45 and c.y < 0.85 and abs(c.x) < 0.70 and p.normal.y < -0.55:
            p.material_index = lens_idx

    # Keep LOD0 comfortably below 36k tris
    if count_tris(gun) > 3800:
        decimate_obj(gun, 3200, merge_thresh=0.0012)

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_x = (gx0 + gx1) * 0.5
    muzzle_z = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 1.15, 1.32)))
    repivot_object(gun, Vector((muzzle_x, -0.68, muzzle_z)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (muzzle_x, gy0 - 0.02, muzzle_z), gun)

    cr = (
        "Derived from 'Char Leclerc' by andertan "
        "(https://sketchfab.com/3d-models/char-leclerc-84a0918d2f534c2eb003ab3cb3029c03, CC BY 4.0); "
        "rotated -90 deg Z to +Z forward, scaled to 9.87m (ground origin), decimated 74k-tri "
        "individual track links & running gear (114.4k -> ~32k LOD0) while preserving full composite "
        "turret, bustle basket, HL-70 sight, and 120mm CN120-26 gun, separated Hull/Turret/Gun/Muzzle "
        "with solid hull deck cap, assigned French NATO 2K hero VehicleMaterials PBR slots, baked "
        "COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "leclerc",
        "leclerc_turret_hq.glb",
        "leclerc_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 3. Ukrainian T-84 BM Oplot-M MBT (renat3846, CC BY 4.0) -> oplot
# ---------------------------------------------------------------------------
def build_oplot():
    # Already faces -Y in Blender (glTF +Z); only 28.2k tris total (zero LOD0 decimation needed)
    meshes = import_clean(SRC_DIR / "oplot" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=9.72)

    hull_raw, turret_raw, glass_raw = None, None, None
    for o in _strip_empty_or_tiny(meshes):
        m = _mat_name(o)
        if m == "oplot_glass":
            glass_raw = o
        elif world_aabb([o])[4] < 0.50:
            hull_raw = o
        else:
            turret_raw = o

    if hull_raw is None or turret_raw is None:
        raise RuntimeError(f"oplot missing nodes: hull={hull_raw} turret={turret_raw}")

    # Clamp ultra-thin antenna tip above Z = 3.25 so AABB height stays realistic
    for v in turret_raw.data.vertices:
        if v.co.z > 3.25:
            v.co.z = 3.25
    turret_raw.data.update()

    # Split 125mm KBA-3 gun barrel cleanly ahead of mantlet (Y < -1.16, |X| < 0.25, Z in [1.55, 2.15])
    gun, turret_body = split_mesh_by_predicate(
        turret_raw,
        lambda c, p: c.y < -1.16 and abs(c.x) < 0.25 and 1.55 < c.z < 2.15,
        "Gun",
        "OplotTurretBody",
    )
    if gun is None or turret_body is None:
        raise RuntimeError(f"oplot gun split failed: gun={gun} turret={turret_body}")

    # Shade Hull: Ukrainian Paint_Green armor + Track + Rubber roadwheels + Steel_Dark rear log/grilles
    assign_single_mat(hull_raw, "Paint_Green")
    hull_raw.data.materials.append(get_mat("Track"))       # 1
    hull_raw.data.materials.append(get_mat("Rubber"))      # 2
    hull_raw.data.materials.append(get_mat("Steel_Dark"))  # 3
    hull_raw.data.materials.append(get_mat("Lamp"))        # 4
    for p in hull_raw.data.polygons:
        c = p.center
        if c.z < 0.72 and abs(c.x) > 1.18:
            p.material_index = 2 if (c.z > 0.14 and abs(c.x) < 1.62 and -1.55 < c.y < 3.85) else 1
        elif c.y > 4.25 and c.z > 0.55:
            # Rear unditching log & tow hooks
            p.material_index = 3
        elif c.y > 2.65 and abs(c.x) < 1.15 and c.z > 1.30:
            # Engine deck grilles
            p.material_index = 3
        elif p.area < 0.02 and c.y < -1.95 and 0.90 < abs(c.x) < 1.65 and 1.15 < c.z < 1.60:
            p.material_index = 4

    deck_cap = _add_solid_box(
        "OplotDeckCap", -1.22, 1.22, -0.75, 2.45, 1.25, 1.48, "Paint_Green"
    )
    hull = join_objects([hull_raw, deck_cap], "Hull")

    # Shade Turret: Ukrainian Paint_Green + Steel_Dark RCWS MG/smoke launchers/bustle rail + Lens
    assign_single_mat(turret_body, "Paint_Green")
    turret_body.data.materials.append(get_mat("Steel_Dark"))  # 1
    for p in turret_body.data.polygons:
        c = p.center
        if c.z > 2.52 and (c.y > 0.20 or abs(c.x) > 0.65):
            # Roof 12.7mm RCWS MG, smoke tubes, mast & antennas
            p.material_index = 1
        elif c.y > 2.15 and c.z > 1.85:
            # Rear bustle stowage railing
            p.material_index = 1
        elif c.y < 0.45 and abs(c.x) > 1.10 and c.z > 2.18:
            # Side smoke grenade launchers
            p.material_index = 1

    turret_parts = [turret_body]
    if glass_raw is not None:
        assign_single_mat(glass_raw, "Lens")
        turret_parts.append(glass_raw)
    turret = join_objects(turret_parts, "Turret")

    # Shade 125mm KBA-3 gun: Paint_Green thermal shroud + Gun_Metal fume extractor/MRS + Bore
    assign_single_mat(gun, "Paint_Green")
    gun.data.materials.append(get_mat("Gun_Metal"))  # 1
    gun.data.materials.append(get_mat("Bore"))       # 2
    for p in gun.data.polygons:
        c = p.center
        if c.y < -4.80:
            p.material_index = 2 if abs(c.x) < 0.08 else 1
        elif c.y < -4.45 or (-2.85 < c.y < -2.10):
            p.material_index = 1

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_z = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 0.72, 1.46)))
    repivot_object(gun, Vector((0.0, -1.16, muzzle_z)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gy0 - 0.02, muzzle_z), gun)

    cr = (
        "Derived from 'T-84 Oplot main battle tank' by renat3846 "
        "(https://sketchfab.com/3d-models/t-84-oplot-main-battle-tank-7042bb298b5640dab6efae98a65f42e2, "
        "CC BY 4.0); scaled to 9.72m (+Z forward, ground origin), clamped thin antenna to 3.25m, "
        "separated 125mm KBA-3 Gun & Muzzle from Turret and added solid hull deck cap under turret "
        "ring, assigned Ukrainian 2K hero VehicleMaterials PBR slots (28.2k LOD0 untouched), baked "
        "COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "oplot",
        "oplot_turret_hq.glb",
        "oplot_turret_lod1.glb",
        0.43,
        cr,
    )


# ---------------------------------------------------------------------------
# 4. German Panzerhaubitze 2000 155mm SPH (gogiart / agt14032013, CC BY 4.0) -> pzh2000
# ---------------------------------------------------------------------------
def build_pzh2000():
    # Raw barrel points -X -> rotate +90 deg Z so front & 155mm L/52 gun face -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "pzh2000" / "model.glb", rot_z_deg=90.0)
    normalize_scale_and_ground(meshes, target_len_y=11.67)

    # First pass: tame ultra-dense micro-meshes BEFORE joining so silhouette stays razor-sharp
    # Object_21 (87.6k) & Object_22 (15.4k) are tiny rear whip antennas/bases (103k tris alone!).
    # Object_49 (14.3k), Object_47 (10.4k), Object_50 (15.8k) are dense small fittings.
    # Object_44 (13.5k) & Object_5 (13.2k) are left/right individual track link belts.
    track_objs, main_objs = [], []
    for o in _strip_empty_or_tiny(meshes):
        b = world_aabb([o])
        tris = count_tris(o)
        if o.name in ("Object_21", "Object_22"):
            # Drop ultra-dense 103k-tri microscopic whip-antenna strands (keeps realistic 3.35m roof)
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        if o.name in ("Object_44", "Object_5"):
            decimate_obj(o, 3200, merge_thresh=0.0035)
            assign_single_mat(o, "Track")
            track_objs.append(o)
            continue
        if o.name == "Object_49":
            decimate_obj(o, 260, merge_thresh=0.003)
        elif o.name == "Object_47":
            decimate_obj(o, 360, merge_thresh=0.003)
        elif o.name == "Object_50":
            decimate_obj(o, 1200, merge_thresh=0.003)
        elif tris > 6000:
            # Gentle pre-decimation of medium-dense parts to make joining fast and clean
            decimate_obj(o, int(tris * 0.45), merge_thresh=0.0020)
        main_objs.append(o)

    body_all = join_objects(main_objs, "PzhBodyAll")

    # Separate 155mm L/52 gun barrel (slightly elevated along z_axis(y) = 2.62 - 0.042 * y,
    # extending forward from mantlet Y = 0.72 to muzzle Y = -5.84, centered at X ~ -0.095).
    def is_gun(c, p):
        if c.y >= 0.72:
            return False
        if abs(c.x + 0.095) > 0.34:
            return False
        z_axis = 2.62 - 0.042 * c.y
        return abs(c.z - z_axis) < 0.34

    gun, body_rest = split_mesh_by_predicate(body_all, is_gun, "Gun", "PzhNoGun")

    # Separate large rear-mounted angular PzH 2000 turret (Y >= 0.55 and Z >= 1.90)
    turret, hull_body = split_mesh_by_predicate(
        body_rest,
        lambda c, p: c.y >= 0.55 and c.z >= 1.90,
        "Turret",
        "PzhHullBody",
    )
    if gun is None or turret is None or hull_body is None:
        raise RuntimeError(f"pzh2000 split failed: gun={gun} turret={turret} hull={hull_body}")

    # Decimate each component to a crisp ~34.5k LOD0 total (6.4k tracks + 13.5k hull + 12.2k turret + 2.6k gun)
    decimate_obj(hull_body, 13500, merge_thresh=0.0022)
    decimate_obj(turret, 12200, merge_thresh=0.0022)
    decimate_obj(gun, 2600, merge_thresh=0.0014)

    # Shade HullBody: German NATO Paint_Olive + Rubber roadwheels + Steel_Dark grilles/travel-lock
    assign_single_mat(hull_body, "Paint_Olive")
    hull_body.data.materials.append(get_mat("Rubber"))      # 1
    hull_body.data.materials.append(get_mat("Steel_Dark"))  # 2
    hull_body.data.materials.append(get_mat("Lamp"))        # 3
    for p in hull_body.data.polygons:
        c = p.center
        if c.z < 1.05 and abs(c.x) > 1.10:
            p.material_index = 1
        elif -1.95 < c.y < 0.40 and c.z > 1.65:
            # Front engine deck ventilation grilles & barrel travel lock
            p.material_index = 2
        elif p.area < 0.02 and c.y < -2.15 and 0.90 < abs(c.x) < 1.65 and 1.25 < c.z < 1.75:
            p.material_index = 3

    deck_cap = _add_solid_box(
        "PzhDeckCap", -1.42, 1.42, 0.55, 5.15, 1.62, 1.88, "Paint_Olive"
    )
    # Solid inner hull tub so thin open hull/engine-deck walls never show slivers from any angle
    lower_tub = _add_solid_box(
        "PzhLowerTub", -1.24, 1.24, -1.85, 4.75, 0.42, 1.74, "Paint_Olive"
    )
    hull = join_objects([hull_body, deck_cap, lower_tub] + track_objs, "Hull")

    # Shade Turret: German NATO Paint_Olive + Steel_Dark roof hatches/smoke pods/tools + Lens optics
    assign_single_mat(turret, "Paint_Olive")
    turret.data.materials.append(get_mat("Steel_Dark"))  # 1
    turret.data.materials.append(get_mat("Lens"))        # 2
    for p in turret.data.polygons:
        c = p.center
        if c.z > 3.04:
            # Roof cupola hatches, PERI sight & MG3 ring
            p.material_index = 2 if (c.y < 2.25 and abs(c.x) < 0.70 and p.normal.y < -0.45) else 1
        elif c.y < 1.55 and abs(c.x) > 0.60 and 2.15 < c.z < 2.85:
            # Front turret smoke dischargers & side grille
            p.material_index = 1
        elif abs(c.x) > 1.78 and 1.20 < c.y < 5.05 and 1.90 < c.z < 2.30:
            # Exterior pioneer tools on turret sides
            p.material_index = 1

    # Shade 155mm L/52 Gun: Paint_Olive barrel + Gun_Metal fume extractor & slotted muzzle brake + Bore
    assign_single_mat(gun, "Paint_Olive")
    gun.data.materials.append(get_mat("Gun_Metal"))  # 1
    gun.data.materials.append(get_mat("Bore"))       # 2
    for p in gun.data.polygons:
        c = p.center
        if c.y < -5.74:
            p.material_index = 2 if abs(c.x + 0.095) < 0.10 else 1
        elif c.y < -4.95 or (-1.65 < c.y < -0.55):
            p.material_index = 1

    for o in (hull, turret, gun):
        orient_faces_outward_raycast(o)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    gun_x = (gx0 + gx1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 2.95, 1.88)))
    repivot_object(gun, Vector((gun_x, 0.70, 2.60)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_x, gy0 - 0.02, gz1 - 0.12), gun)

    cr = (
        "Derived from 'Panzerhaubitze 2000' by gogiart (agt14032013) "
        "(https://sketchfab.com/3d-models/panzerhaubitze-2000-16fd81fed1c445a6a608a14847ae44d1, "
        "CC BY 4.0); rotated +90 deg Z to +Z forward, scaled to 11.67m (ground origin), removed "
        "103k-tri microscopic whip-antenna strands, decimated tracks, fittings, hull, turret & "
        "155mm L/52 gun (392.5k -> ~33k LOD0) preserving crisp PzH 2000 silhouette, separated "
        "Hull/Turret/Gun/Muzzle with solid hull deck cap, assigned German NATO VehicleMaterials "
        "PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "pzh2000",
        "pzh2000_turret_hq.glb",
        "pzh2000_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 5. Buk-M2EK / Buk-MB3K 6x6 SAM TELAR (azlan, CC BY 4.0) -> buk
# ---------------------------------------------------------------------------
def build_buk():
    # Raw cab & raised missiles point +Y -> rotate 180 deg Z so front faces -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "buk" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=9.30)

    wheel_objs, hull_objs, turret_objs, gun_objs = [], [], [], []
    for o in _strip_empty_or_tiny(meshes):
        b = world_aabb([o])
        tris = count_tris(o)

        # 3 wheel axles (29.2k raw -> ~6.9k total)
        if b[5] < 1.40 and tris > 5000:
            decimate_obj(o, 2300, merge_thresh=0.003)
            assign_single_mat(o, "Rubber")
            o.data.materials.append(get_mat("Steel_Dark"))  # 1
            for p in o.data.polygons:
                # Inner hubs and axle shafts
                if abs(p.center.x) < 1.15 or (0.36 < p.center.z < 0.86 and abs(p.center.x) > 1.38):
                    p.material_index = 1
            wheel_objs.append(o)
            continue

        # Object_5 (8.5k): 6x6 MZKT-6922 armored chassis + front cab
        if o.name == "Object_5":
            assign_single_mat(o, "Paint_Olive")
            o.data.materials.append(get_mat("Steel_Dark"))  # 1
            o.data.materials.append(get_mat("Window"))      # 2
            o.data.materials.append(get_mat("Lamp"))        # 3
            for p in o.data.polygons:
                c = p.center
                if c.y < -3.95 and abs(c.x) < 1.35 and 1.65 < c.z < 2.25:
                    p.material_index = 2
                elif p.area < 0.04 and c.y < -4.20 and 1.15 < abs(c.x) < 1.68 and 1.05 < c.z < 1.65:
                    p.material_index = 3
                elif c.z < 0.85 or (c.y > 2.25 and abs(c.x) < 1.25 and c.z > 2.55):
                    p.material_index = 1
            hull_objs.append(o)
            continue

        # Object_4 (6.9k): rotating Buk TELAR upper turret with front sloped engagement radar dome
        if o.name == "Object_4":
            assign_single_mat(o, "Paint_Olive")
            o.data.materials.append(get_mat("Radar"))       # 1
            o.data.materials.append(get_mat("Steel_Dark"))  # 2
            for p in o.data.polygons:
                c = p.center
                n = p.normal
                # Iconic sloped front phased-array radar radome face
                if c.y < -2.35 and abs(c.x) < 1.30 and 2.80 < c.z < 3.95 and n.y < -0.40:
                    p.material_index = 1
                elif c.z > 3.95:
                    # Roof railings & optical sensor head
                    p.material_index = 2
            turret_objs.append(o)
            continue

        # Object_3 (2.2k): 4 elevated 9M317 SAM missiles (white missile bodies + dark exhausts/fins)
        if o.name == "Object_3":
            assign_single_mat(o, "Rocket_White")
            o.data.materials.append(get_mat("Steel_Dark"))  # 1
            for p in o.data.polygons:
                c = p.center
                if c.z < 4.15 and c.y > 2.45:
                    p.material_index = 1
            gun_objs.append(o)
            continue

        # Object_2 (1.9k): front cab mirrors/guards (Y < -2.5, Z < 2.65) + launcher rails/cradle (rest)
        if o.name == "Object_2":
            cab_bits, launcher_bits = split_mesh_by_predicate(
                o,
                lambda c, p: c.y < -2.0 and c.z < 2.65,
                "BukCabBits",
                "BukLauncherCradle",
            )
            if cab_bits is not None:
                assign_single_mat(cab_bits, "Steel_Dark")
                hull_objs.append(cab_bits)
            if launcher_bits is not None:
                assign_single_mat(launcher_bits, "Steel_Dark")
                launcher_bits.data.materials.append(get_mat("Rocket_White"))  # 1
                for p in launcher_bits.data.polygons:
                    if p.center.z > 4.65:
                        p.material_index = 1
                gun_objs.append(launcher_bits)
            continue

        assign_single_mat(o, "Paint_Olive")
        hull_objs.append(o)

    deck_cap = _add_solid_box(
        "BukDeckCap", -1.45, 1.45, -3.20, 2.20, 2.45, 2.70, "Paint_Olive"
    )
    hull = join_objects(hull_objs + wheel_objs + [deck_cap], "Hull")
    turret = join_objects(turret_objs, "Turret")
    gun = join_objects(gun_objs, "Gun")
    if hull is None or turret is None or gun is None:
        raise RuntimeError(f"buk split failed: hull={hull} turret={turret} gun={gun}")

    for o in (hull, turret, gun):
        orient_faces_outward_raycast(o)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    gun_x = (gx0 + gx1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, -0.55, 2.70)))
    repivot_object(gun, Vector((gun_x, 2.00, 3.30)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    # Place Muzzle at forward-top tips of the 4 elevated 9M317 missiles
    add_empty("Muzzle", (gun_x, gy0 + 0.15, gz1 - 0.15), gun)

    cr = (
        "Derived from 'BUK Missile System' by azlan "
        "(https://sketchfab.com/3d-models/buk-missile-system-7663f9fca2ce485da8c0fafcf2d40d10, "
        "CC BY 4.0); rotated 180 deg Z to +Z forward, scaled to 9.30m (ground origin), decimated "
        "6 high-poly tires (48.6k -> ~26.5k LOD0) preserving full 6x6 chassis, engagement radar "
        "turret, and 4 raised 9M317 missiles, separated Hull/Turret/Gun/Muzzle (rotating radar "
        "turret + raisable 4-missile launcher cradle) with solid deck cap, assigned VehicleMaterials "
        "PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "buk",
        "buk_turret_hq.glb",
        "buk_turret_lod1.glb",
        0.42,
        cr,
    )


BUILDERS = {
    "altay": build_altay,
    "leclerc": build_leclerc,
    "oplot": build_oplot,
    "pzh2000": build_pzh2000,
    "buk": build_buk,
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
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels3_a_meta.json"
    )
    out_json.parent.mkdir(parents=True, exist_ok=True)
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
