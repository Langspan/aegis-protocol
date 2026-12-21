#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 4 vetted realmodels2 ground-vehicle GLBs
into Aegis Protocol game-ready LOD0, LOD1 (1-surface Vehicle_LOD1_Atlas + ShadowProxy),
and Godot prefabs.

Processed roles (2 other downloads rejected on provenance: leopard2a4 & bm21):
  - type99a     <- type99      (PLA Type 99A MBT, 2K hero PBR)
  - challenger2 <- challenger2 (UK Challenger 2/3 MBT, 2K hero PBR)
  - k2          <- k2          (ROK/Polish K2PL Black Panther MBT, 2K hero PBR)
  - s400        <- s400        (S-400 Triumf 8x8 4-tube SAM TEL)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/process_realmodels2_vehicles.py -- [--only role1,role2]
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
        "SF_DL2_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl2",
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


# ---------------------------------------------------------------------------
# 1. PLA Type 99A MBT (philano, CC BY 4.0) -> type99a
# ---------------------------------------------------------------------------
def build_type99a():
    # Raw barrel points +Y -> rotate 180 deg Z so front & 125mm gun face -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "type99" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=10.80)

    body_objs, track_objs = [], []
    for o in _strip_empty_or_tiny(meshes):
        b = world_aabb([o])
        if b[5] < 1.25:
            # Object_7: lower track belts
            assign_single_mat(o, "Track")
            track_objs.append(o)
        else:
            body_objs.append(o)

    body_all = join_objects(body_objs, "Type99BodyAll")

    # Separate 125mm smoothbore gun barrel (extends forward from mantlet Y=-0.62 to Y=-5.40)
    gun, body_rest = split_mesh_by_predicate(
        body_all,
        lambda c, p: c.y < -0.62 and abs(c.x) < 0.30 and 1.35 < c.z < 1.95,
        "Gun",
        "Type99NoGun",
    )
    # Separate wedge turret + slat bustle cages + cupola (Z >= 1.44 and Y < 2.95)
    # Leaves engine deck and twin rear external fuel drums (Y > 3.5) cleanly on Hull.
    turret, hull_body = split_mesh_by_predicate(
        body_rest,
        lambda c, p: c.z >= 1.44 and c.y < 2.95,
        "Turret",
        "Type99HullBody",
    )
    if gun is None or turret is None or hull_body is None:
        raise RuntimeError(f"type99a split failed: gun={gun} turret={turret} hull={hull_body}")

    # Shade HullBody: PLA olive-green armor, Rubber roadwheels, Steel_Dark engine grilles/drums
    assign_single_mat(hull_body, "Paint_Green")
    hull_body.data.materials.append(get_mat("Rubber"))      # 1
    hull_body.data.materials.append(get_mat("Steel_Dark"))  # 2
    hull_body.data.materials.append(get_mat("Track"))       # 3
    hull_body.data.materials.append(get_mat("Lamp"))        # 4
    for p in hull_body.data.polygons:
        c = p.center
        if c.z < 0.80 and abs(c.x) > 1.15:
            p.material_index = 1 if abs(c.x) > 1.30 and c.z > 0.14 else 3
        elif c.y > 4.25 and c.z > 0.72:
            # Twin rear fuel drums & unditching log mount
            p.material_index = 2
        elif c.y > 2.30 and abs(c.x) < 1.15 and c.z > 1.18:
            # Engine deck grilles
            p.material_index = 2
        elif p.area < 0.015 and c.y < -2.45 and 0.85 < abs(c.x) < 1.45 and 1.05 < c.z < 1.35:
            p.material_index = 4

    deck_cap = _add_solid_box(
        "Type99DeckCap", -1.24, 1.24, -0.75, 2.70, 1.15, 1.38, "Paint_Green"
    )
    hull = join_objects([hull_body, deck_cap] + track_objs, "Hull")

    # Shade Turret: PLA green armor, Steel_Dark slat bustle/smoke launchers/MG, Lens optics
    assign_single_mat(turret, "Paint_Green")
    turret.data.materials.append(get_mat("Steel_Dark"))  # 1
    turret.data.materials.append(get_mat("Lens"))        # 2
    for p in turret.data.polygons:
        c = p.center
        if (abs(c.x) > 1.12 and c.y > 0.55) or c.y > 2.32:
            # Slat armor bustle cages & rear snorkel tube
            p.material_index = 1
        elif c.z > 2.22:
            # Cupola hatch fittings, AA MG & laser dazzler mast
            p.material_index = 2 if (c.x < -0.25 and c.y < 1.55 and c.z < 2.45) else 1
        elif c.y < 0.45 and abs(c.x) > 0.92 and 1.55 < c.z < 1.95:
            # Side smoke dischargers
            p.material_index = 1

    # Shade Gun: green thermal shroud + Gun_Metal bore evacuator/muzzle + Bore tip
    assign_single_mat(gun, "Paint_Green")
    gun.data.materials.append(get_mat("Gun_Metal"))  # 1
    gun.data.materials.append(get_mat("Bore"))       # 2
    for p in gun.data.polygons:
        c = p.center
        if c.y < -5.32:
            p.material_index = 2
        elif c.y < -4.85 or (-3.55 < c.y < -2.70):
            p.material_index = 1

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_z = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 0.85, 1.38)))
    repivot_object(gun, Vector((0.0, -0.62, muzzle_z)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gy0 - 0.02, muzzle_z), gun)

    cr = (
        "Derived from 'Type 99 MBT' by philano "
        "(https://sketchfab.com/3d-models/type-99-mbt-7075c92c5ef1408497f1530703ff2942, CC BY 4.0); "
        "rotated 180 deg to +Z forward, scaled to 10.8m, fixed outward normals, separated "
        "Hull/Turret/Gun/Muzzle, assigned PLA 2K hero VehicleMaterials PBR slots, baked COLOR_0 "
        "AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "type99a",
        "type99a_turret_hq.glb",
        "type99a_turret_lod1.glb",
        0.44,
        cr,
    )


# ---------------------------------------------------------------------------
# 2. UK Challenger 2/3 MBT (buh / buh-late, CC BY 4.0) -> challenger2
# ---------------------------------------------------------------------------
def build_challenger2():
    # Front/120mm gun already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "challenger2" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=11.20)

    track_objs, wheel_objs, body_objs = [], [], []
    for o in _strip_empty_or_tiny(meshes):
        nlow = o.name.lower()
        mname = (
            o.material_slots[0].material.name.lower()
            if o.material_slots and o.material_slots[0].material
            else ""
        )
        if "truck" in nlow or "truck" in mname:
            # Individual track links (28.3k raw) -> decimate to crisp continuous belt
            decimate_obj(o, 6400, merge_thresh=0.0025)
            assign_single_mat(o, "Track")
            track_objs.append(o)
        elif world_aabb([o])[5] < 1.00:
            # Inner suspension/roadwheel group (3.2k raw)
            decimate_obj(o, 900, merge_thresh=0.002)
            assign_single_mat(o, "Rubber")
            wheel_objs.append(o)
        else:
            body_objs.append(o)

    body_all = join_objects(body_objs, "Ch2BodyAll")

    # Trim ultra-tall thin whip antennas above Z=3.45 so height matches real Challenger silhouette
    _, body_all = split_mesh_by_predicate(
        body_all,
        lambda c, p: c.z > 3.45,
        "Ch2DropAnt",
        "Ch2Clean",
    )
    drop_a = bpy.data.objects.get("Ch2DropAnt")
    if drop_a is not None:
        bpy.data.objects.remove(drop_a, do_unlink=True)

    # Separate 120mm L30A1 gun barrel (forward of mantlet Y=-1.76, |X|<0.32, Z in [1.68, 2.30])
    gun, body_rest = split_mesh_by_predicate(
        body_all,
        lambda c, p: c.y < -1.76 and abs(c.x) < 0.32 and 1.65 < c.z < 2.32,
        "Gun",
        "Ch2NoGun",
    )
    # Separate Dorchester turret + commander MG + stowage rails (Z >= 1.66 and -1.85 < Y < 3.85)
    turret, hull_body = split_mesh_by_predicate(
        body_rest,
        lambda c, p: c.z >= 1.66 and -1.85 < c.y < 3.85,
        "Turret",
        "Ch2HullBody",
    )
    if gun is None or turret is None or hull_body is None:
        raise RuntimeError(f"challenger2 split failed: gun={gun} turret={turret} hull={hull_body}")

    # Split lower roadwheels/suspension on hull_body (Z < 0.95) for stronger decimation
    hull_low, hull_upper = split_mesh_by_predicate(
        hull_body,
        lambda c, p: c.z < 0.95,
        "Ch2HullLow",
        "Ch2HullUpper",
    )
    if hull_low is not None:
        decimate_obj(hull_low, 5200, merge_thresh=0.0025)
        assign_single_mat(hull_low, "Rubber")
        hull_low.data.materials.append(get_mat("Paint_Drab"))  # 1
        hull_low.data.materials.append(get_mat("Steel_Dark"))  # 2
        for p in hull_low.data.polygons:
            c = p.center
            if abs(c.x) < 1.10:
                p.material_index = 1 if c.z > 0.45 else 2
    if hull_upper is not None:
        decimate_obj(hull_upper, 7500, merge_thresh=0.0018)
        assign_single_mat(hull_upper, "Paint_Drab")
        hull_upper.data.materials.append(get_mat("Steel_Dark"))  # 1
        hull_upper.data.materials.append(get_mat("Lamp"))        # 2
        for p in hull_upper.data.polygons:
            c = p.center
            if c.y > 3.65 and c.z > 1.38:
                # Rear engine grilles & external fuel drum fittings
                p.material_index = 1
            elif p.area < 0.012 and c.y < -2.30 and 0.95 < abs(c.x) < 1.55 and 1.25 < c.z < 1.56:
                p.material_index = 2

    ch2_cap = _add_solid_box(
        "Ch2DeckCap", -1.28, 1.28, -1.35, 3.65, 1.35, 1.60, "Paint_Drab"
    )
    hull_parts = [p for p in [hull_upper, hull_low, ch2_cap] + track_objs + wheel_objs if p is not None]
    hull = join_objects(hull_parts, "Hull")

    # Clamp thin whip antenna vertices strictly to Z <= 3.45 so AABB height stays realistic
    for v in turret.data.vertices:
        if v.co.z > 3.45:
            v.co.z = 3.45
    turret.data.update()

    # Decimate turret & gun to hit ~34k LOD0 budget while preserving crisp Dorchester edges
    decimate_obj(turret, 12500, merge_thresh=0.0015)
    decimate_obj(gun, 2600, merge_thresh=0.0012)

    # Shade Turret: British NATO Paint_Drab + Steel_Dark rails/MG/smoke pods + Lens optics
    assign_single_mat(turret, "Paint_Drab")
    turret.data.materials.append(get_mat("Steel_Dark"))  # 1
    turret.data.materials.append(get_mat("Lens"))        # 2
    for p in turret.data.polygons:
        c = p.center
        if c.z > 2.86:
            # Roof GPMG, commander panoramic sight housing & antenna bases
            p.material_index = 2 if (c.y < 1.05 and abs(c.x) < 0.85 and c.z < 3.08) else 1
        elif abs(c.x) > 1.48 and 0.20 < c.y < 2.85 and 1.95 < c.z < 2.42:
            # Signature Challenger side turret bar-stowage rails
            p.material_index = 1
        elif c.y < -0.95 and 0.65 < abs(c.x) < 1.40 and 1.95 < c.z < 2.38:
            # Front turret smoke dischargers
            p.material_index = 1

    # Shade Gun: Paint_Drab thermal sleeve + Gun_Metal fume extractor/MRS tip + Bore
    assign_single_mat(gun, "Paint_Drab")
    gun.data.materials.append(get_mat("Gun_Metal"))  # 1
    gun.data.materials.append(get_mat("Bore"))       # 2
    for p in gun.data.polygons:
        c = p.center
        if c.y < -5.52:
            p.material_index = 2 if abs(c.x) < 0.08 else 1
        elif c.y < -5.15 or (-4.15 < c.y < -3.35):
            p.material_index = 1

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_z = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 1.05, 1.62)))
    repivot_object(gun, Vector((0.0, -1.76, muzzle_z)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gy0 - 0.02, muzzle_z), gun)

    cr = (
        "Derived from 'Challenger II' by buh (buh-late) "
        "(https://sketchfab.com/3d-models/challenger-ii-f7869d0d85ff4a65b2e1333ab00b25cf, CC BY 4.0); "
        "normalized to 11.2m +Z forward, trimmed whip antennas above 3.45m, decimated tracks/hull/"
        "turret 141.7k -> ~34k LOD0, separated Hull/Turret/Gun/Muzzle, assigned UK NATO 2K hero "
        "VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy "
        "for Aegis Protocol."
    )
    return finalize_and_export(
        "challenger2",
        "challenger2_turret_hq.glb",
        "challenger2_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 3. K2 / K2PL Black Panther MBT (jjj0605 / pejucho, CC BY 4.0) -> k2
# ---------------------------------------------------------------------------
def build_k2():
    # Raw barrel points +Y -> rotate 180 deg Z so front & 120mm L/55 gun face -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "k2" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=10.80)

    track_objs, hull_objs, turret_objs, gun_objs = [], [], [], []
    for o in _strip_empty_or_tiny(meshes):
        b = world_aabb([o])
        tris = count_tris(o)
        mname = (
            o.material_slots[0].material.name
            if o.material_slots and o.material_slots[0].material
            else ""
        )

        # 1) 12 giant track-belt objects (301k of 340k tris!) -> decimate heavily to ~6.5k total
        if tris > 5000 and b[5] < 1.55:
            if tris > 30000:
                decimate_obj(o, 1150, merge_thresh=0.006)
                assign_single_mat(o, "Track")
            elif tris > 8000:
                decimate_obj(o, 350, merge_thresh=0.005)
                assign_single_mat(o, "Track")
            else:
                decimate_obj(o, 220, merge_thresh=0.005)
                assign_single_mat(o, "Steel_Dark")
            track_objs.append(o)
            continue

        # 2) Separate 120mm L/55 gun barrel (Object_89) and bore cap (Object_90)
        if b[2] < -4.50:
            assign_single_mat(o, "Bore" if mname == "material_3" else "Paint_GreyGreen")
            gun_objs.append(o)
            continue

        # 3) Turret objects: turret ring (Object_92) + everything rising above Z=2.02
        if b[5] > 2.02 or o.name == "Object_92":
            # Trim 4 ultra-tall whip antennas (extending up to Z=6.22m!) down to Z=3.20m
            if b[5] > 3.25 and (b[1] - b[0]) < 0.25 and (b[3] - b[2]) < 0.25:
                for v in o.data.vertices:
                    if v.co.z > 3.20:
                        v.co.z = 3.20
                o.data.update()
                assign_single_mat(o, "Steel_Dark")
            elif mname == "material_5":
                # Rear turret bustle railing basket
                assign_single_mat(o, "Steel_Dark")
            elif mname == "material_3":
                # Smoke discharger bores & optic glass
                assign_single_mat(o, "Lens" if b[4] > 2.40 else "Bore")
            elif b[4] > 2.55 and (b[1] - b[0]) < 0.30:
                # Commander sight / antenna masts
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_GreyGreen")
            turret_objs.append(o)
            continue

        # 4) Hull objects (main chassis, roadwheels, ERA side skirts, headlights, rear grille)
        if b[5] < 1.46 and b[4] < 0.65 and abs((b[0] + b[1]) * 0.5) > 1.15:
            # 12 roadwheels + idlers + drive sprockets
            decimate_obj(o, 260, merge_thresh=0.0025)
            assign_single_mat(o, "Rubber" if b[4] < 0.25 else "Steel_Dark")
        elif mname in ("material_3", "material_4") and b[2] < -2.0:
            assign_single_mat(o, "Lamp")
        elif mname == "material_1":
            assign_single_mat(o, "Steel_Dark")
        elif b[2] > 4.80:
            # Rear exhaust grille
            assign_single_mat(o, "Steel_Dark")
        else:
            assign_single_mat(o, "Paint_GreyGreen")
        hull_objs.append(o)

    # Snug inner lower track run tucked tightly inside the decimated track links
    for sx in (-1.0, 1.0):
        x_mid = sx * 1.48
        track_objs.append(
            _add_solid_box(
                f"K2TrackPad_{'R' if sx > 0 else 'L'}",
                x_mid - 0.21,
                x_mid + 0.21,
                -0.88,
                4.05,
                0.04,
                0.11,
                "Track",
            )
        )

    hull = join_objects(hull_objs + track_objs, "Hull")
    turret = join_objects(turret_objs, "Turret")
    gun = join_objects(gun_objs, "Gun")
    if hull is None or turret is None or gun is None:
        raise RuntimeError(f"k2 split failed: hull={hull} turret={turret} gun={gun}")

    # Trim any stray polygon above Z=3.22 on turret and cap LOD0 comfortably under 35k
    decimate_obj(hull, 15500, merge_thresh=0.0022)
    decimate_obj(turret, 14000, merge_thresh=0.0014)
    decimate_obj(gun, 1200, merge_thresh=0.0008)

    # Give 120mm L/55 barrel Paint_GreyGreen shroud + Gun_Metal evacuator/MRS + Bore tip
    assign_single_mat(gun, "Paint_GreyGreen")
    gun.data.materials.append(get_mat("Gun_Metal"))  # 1
    gun.data.materials.append(get_mat("Bore"))       # 2
    for p in gun.data.polygons:
        c = p.center
        if c.y < -5.33:
            p.material_index = 2 if abs(c.x) < 0.08 else 1
        elif c.y < -4.90 or (-2.60 < c.y < -1.55):
            p.material_index = 1

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    muzzle_z = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 1.25, 1.72)))
    repivot_object(gun, Vector((0.0, -0.88, muzzle_z)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gy0 - 0.02, muzzle_z), gun)

    cr = (
        "Derived from 'K-2 Black Panther tank' by jjj0605 / pejucho "
        "(https://sketchfab.com/3d-models/k-2-black-panther-tank-8f79997ad7e14deea07a5a60c8af5308, "
        "CC BY 4.0); rotated 180 deg to +Z forward, scaled to 10.8m, trimmed tall whip antennas to "
        "3.2m, decimated 301k-tri track links & roadwheels (340k -> ~32k LOD0) preserving full "
        "hull/turret/ERA silhouette, separated Hull/Turret/Gun/Muzzle, assigned 2K hero "
        "VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy "
        "for Aegis Protocol."
    )
    return finalize_and_export(
        "k2",
        "k2_turret_hq.glb",
        "k2_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 4. S-400 Triumf 8x8 SAM Launcher Truck (Chenzoss, CC BY 4.0) -> s400
# ---------------------------------------------------------------------------
def build_s400():
    # Cab already faces -Y in Blender (glTF +Z); 4 raised SAM canisters at rear (+Y)
    meshes = import_clean(SRC_DIR / "s400" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=12.60)

    joined = join_objects(meshes, "S400Raw")

    # Split into 3 clean functional parts BEFORE decimation so canisters stay crisp:
    # 1) Gun: the 4 elevated 5P85TE2 missile canisters + launch cradle frame above the flatbed.
    #    Rear hinge rises from Y~4.4..6.3 at Z~2.45 up-forward to Y~0.85 at Z~6.68.
    def is_canisters(c, p):
        if c.y <= 0.55:
            return False
        # Clean diagonal cut underneath the 4 tilted tubes & cradle struts
        if c.z >= 3.05:
            return True
        if c.y > 3.60 and c.z >= 2.28:
            return True
        return False

    gun, rest1 = split_mesh_by_predicate(joined, is_canisters, "Gun", "S400Rest1")

    # 2) Turret: rear launcher hinge pedestal / deck mount (Y in [3.50, 5.95], Z in [1.80, 2.28])
    turret, hull = split_mesh_by_predicate(
        rest1,
        lambda c, p: c.y > 3.55 and c.y < 5.95 and c.z >= 1.85 and abs(c.x) < 1.18,
        "Turret",
        "Hull",
    )
    if gun is None or hull is None:
        raise RuntimeError(f"s400 split failed: gun={gun} turret={turret} hull={hull}")
    if turret is None or count_tris(turret) < 40:
        # Ensure Turret node exists for TurretAnimator
        if turret is not None:
            bpy.data.objects.remove(turret, do_unlink=True)
        turret = bpy.data.objects.new("Turret", bpy.data.meshes.new("Turret_Mesh"))
        bpy.context.collection.objects.link(turret)
        bm = bmesh.new()
        bmesh.ops.create_cube(bm, size=0.9)
        bm.to_mesh(turret.data)
        bm.free()
        turret.location = Vector((0.0, 4.65, 2.00))

    # Decimate 120k raw -> ~32k LOD0 (keep cab, 4 giant canisters & mid-module sharp)
    decimate_obj(hull, 18500, merge_thresh=0.0022)
    decimate_obj(turret, 1200, merge_thresh=0.002)
    decimate_obj(gun, 12500, merge_thresh=0.002)

    # Shade Hull: Russian Paint_Olive cab/chassis, Rubber tires, Window windshield, Steel_Dark chassis/mast
    assign_single_mat(hull, "Paint_Olive")
    hull.data.materials.append(get_mat("Rubber"))      # 1
    hull.data.materials.append(get_mat("Steel_Dark"))  # 2
    hull.data.materials.append(get_mat("Window"))      # 3
    hull.data.materials.append(get_mat("Radar"))       # 4
    hull.data.materials.append(get_mat("Lamp"))        # 5
    for p in hull.data.polygons:
        c = p.center
        if c.z < 1.18 and abs(c.x) > 0.72 and ((-4.45 < c.y < -0.55) or (1.55 < c.y < 5.65)):
            # 8 large off-road truck tires
            p.material_index = 1
        elif c.y < -5.32 and abs(c.x) < 1.12 and 1.72 < c.z < 2.55:
            # Split armored cab windshield
            p.material_index = 3
        elif p.area < 0.025 and c.y < -6.00 and 0.65 < abs(c.x) < 1.25 and 0.85 < c.z < 1.28:
            # Front bumper headlights
            p.material_index = 5
        elif -1.90 < c.y < 0.15 and c.z > 2.35 and abs(c.x) < 0.85:
            # Mid-chassis radar/comms mast & generator unit
            p.material_index = 4 if c.z > 3.35 else 2
        elif c.z < 0.95 or (c.y > 0.30 and abs(c.x) < 0.95 and c.z > 1.78):
            # Undercarriage frame & rear flatbed deck plating
            p.material_index = 2

    assign_single_mat(turret, "Steel_Dark")

    # Shade Gun (4 raised 5P85TE2 SAM canisters + launch frame):
    # Olive launch tubes + Steel_Dark support frame/bands + Radar/Light-grey front canister caps
    assign_single_mat(gun, "Paint_Olive")
    gun.data.materials.append(get_mat("Steel_Dark"))    # 1
    gun.data.materials.append(get_mat("Rocket_White"))  # 2
    for p in gun.data.polygons:
        c = p.center
        n = p.normal
        # Front nose caps of the 4 elevated tubes (normal pointing forward-up along (-Y, +Z))
        if (n.y < -0.55 and n.z > 0.35 and c.z > 4.65 and c.y < 2.85):
            p.material_index = 2
        elif abs(c.x) < 0.42 and c.z < 4.95:
            # Central elevation frame & hydraulic struts between the two canister pairs
            p.material_index = 1
        elif c.z < 2.80:
            # Rear base hinge brackets
            p.material_index = 1

    s400_bed = _add_solid_box(
        "S400BedCap", -1.16, 1.16, 3.45, 5.85, 1.62, 1.86, "Steel_Dark"
    )
    hull = join_objects([hull, s400_bed], "Hull")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (ty0 + ty1) * 0.5, tz0)))
    repivot_object(gun, Vector((0.0, 4.65, 2.35)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    # Place Muzzle at top-front opening of the 4 elevated missile canisters
    add_empty("Muzzle", (0.0, gy0 + 0.35, gz1 - 0.55), gun)

    cr = (
        "Derived from 'S-400 Triumf missile launcher truck' by Chenzoss "
        "(https://sketchfab.com/3d-models/s-400-triumf-missile-launcher-truck-c2631f0da36b49cda7d7f849b373283f, "
        "CC BY 4.0); normalized to 12.6m +Z forward, decimated 120.0k -> ~32k LOD0, separated "
        "Hull/Turret/Gun/Muzzle (4 elevated SAM canisters on rear launcher cradle), assigned "
        "VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy "
        "for Aegis Protocol."
    )
    return finalize_and_export(
        "s400",
        "s400_turret_hq.glb",
        "s400_turret_lod1.glb",
        0.42,
        cr,
    )


BUILDERS = {
    "type99a": build_type99a,
    "challenger2": build_challenger2,
    "k2": build_k2,
    "s400": build_s400,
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
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels2_vehicles_meta.json"
    )
    out_json.parent.mkdir(parents=True, exist_ok=True)
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
