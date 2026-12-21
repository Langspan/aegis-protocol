#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 7 vetted realmodels3 wheeled-vehicle & aircraft GLBs
into Aegis Protocol game-ready LOD0, LOD1 (1-surface atlas + ShadowProxy), and Godot prefabs.

Processed roles (all 7 provenance-checked clean; 0 rejected):
  Ground wheeled vehicles (VehicleMaterials pipeline + prefabs):
  - stryker_dragoon <- stryker (M1126 Stryker + Kongsberg MCT-30 30mm Dragoon turret, CC BY 4.0)
  - rosomak         <- rosomak (Polish KTO Rosomak 8x8 30mm IFV, CC BY 4.0)
  - btr4            <- btr4    (Ukrainian BTR-4 Bucephalus 8x8 30mm IFV, CC BY 4.0)

  Aircraft (AircraftMaterials pipeline + LOD1 + ShadowProxy):
  - akinci_ucav     <- akinci  (Turkish Bayraktar Akinci heavy twin-turboprop UCAV, CC BY 4.0)
  - rafale          <- rafale  (French Dassault Rafale delta-canard strike fighter, CC BY 4.0)
  - tiger_had       <- tiger   (French Eurocopter Tiger HAD attack heli, Main_Rotor + Tail_Rotor)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/process_realmodels3_b.py -- [--only role1,role2]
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
)
from process_sketchfab_vehicles import (
    add_empty,
    assign_single_mat,
    bake_cross_part_color0,
    count_tris,
    decimate_obj,
    export_scene_glb,
    finalize_and_export,
    fix_outward_normals,
    get_mat,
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
        "SF_DL3_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl3",
    )
)

AIR_MATS.setdefault("Canopy_Glass", ((0.02, 0.035, 0.048), 0.38, 0.10))
AIR_MATS.setdefault("Team_Stripe", ((0.18, 0.20, 0.22), 0.10, 0.64))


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


def _add_cylinder(name, center, radius_base, radius_tip, length, axis, segs, mat_name):
    """Creates a clean closed cylinder oriented along `axis` ('-Y', '+Z', '+X', etc.)."""
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=radius_base,
        radius2=radius_tip,
        depth=length,
    )
    if axis == "-Y":
        rot = Matrix.Rotation(math.radians(90.0), 4, "X")
        bmesh.ops.transform(bm, matrix=rot, verts=bm.verts)
    elif axis == "+X":
        rot = Matrix.Rotation(math.radians(90.0), 4, "Y")
        bmesh.ops.transform(bm, matrix=rot, verts=bm.verts)
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    assign_single_mat(obj, mat_name)
    return obj


def _strip_empty(objs):
    out = []
    for o in objs:
        if o is None or o.type != "MESH" or len(o.data.polygons) == 0:
            if o is not None:
                bpy.data.objects.remove(o, do_unlink=True)
            continue
        out.append(o)
    return out


# ---------------------------------------------------------------------------
# 1. US Stryker Dragoon (M1126 Stryker by ScurvyWoof + MCT-30 30mm turret)
# ---------------------------------------------------------------------------
def _build_mct30_turret_and_gun(cx, cy, z_deck):
    """Builds a crisp unmanned Kongsberg MCT-30 30mm Dragoon turret + XM813 autocannon."""
    turret_parts = []

    # Turret base ring / bearing race
    turret_parts.append(
        _add_cylinder("MctRing", (cx, cy, z_deck + 0.06), 0.72, 0.70, 0.14, "+Z", 20, "Steel_Dark")
    )

    # Main faceted unmanned armored turret body (sloped front/sides, rear ammo bustle)
    mesh = bpy.data.meshes.new("MctBody_Mesh")
    body = bpy.data.objects.new("MctBody", mesh)
    bpy.context.collection.objects.link(body)
    bm = bmesh.new()
    # Bottom ring (z_deck + 0.12) and top deck (z_deck + 0.76) with angled front cheeks
    z0 = z_deck + 0.12
    z1 = z_deck + 0.76
    bot_pts = [
        (-0.52, -0.78, z0),
        (0.52, -0.78, z0),
        (0.84, -0.22, z0),
        (0.82, 0.86, z0),
        (0.62, 1.12, z0),
        (-0.62, 1.12, z0),
        (-0.82, 0.86, z0),
        (-0.84, -0.22, z0),
    ]
    top_pts = [
        (-0.42, -0.60, z1),
        (0.42, -0.60, z1),
        (0.66, -0.14, z1),
        (0.64, 0.78, z1),
        (0.50, 0.98, z1),
        (-0.50, 0.98, z1),
        (-0.64, 0.78, z1),
        (-0.66, -0.14, z1),
    ]
    bverts = [bm.verts.new((cx + p[0], cy + p[1], p[2])) for p in bot_pts]
    tverts = [bm.verts.new((cx + p[0], cy + p[1], p[2])) for p in top_pts]
    n = len(bverts)
    bm.faces.new(list(reversed(bverts)))
    bm.faces.new(tverts)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((bverts[i], bverts[j], tverts[j], tverts[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    assign_single_mat(body, "Paint_Drab")
    turret_parts.append(body)

    # Armored side appliqué cheek pods (left/right)
    for sx in (-1.0, 1.0):
        x_in = cx + sx * 0.72
        x_out = cx + sx * 0.88
        turret_parts.append(
            _add_solid_box(
                f"MctSidePod_{'R' if sx > 0 else 'L'}",
                min(x_in, x_out),
                max(x_in, x_out),
                cy - 0.20,
                cy + 0.76,
                z_deck + 0.22,
                z_deck + 0.64,
                "Paint_Drab",
            )
        )
        # 4-tube smoke grenade launcher cluster on front-side turret cheeks
        for k in range(3):
            sx_pos = cx + sx * (0.64 + k * 0.05)
            sy_pos = cy - 0.56 + k * 0.07
            turret_parts.append(
                _add_cylinder(
                    f"MctSmoke_{sx}_{k}",
                    (sx_pos, sy_pos, z_deck + 0.54),
                    0.036,
                    0.036,
                    0.22,
                    "-Y",
                    8,
                    "Steel_Dark",
                )
            )

    # Rear bustle ammo/electronics rack
    turret_parts.append(
        _add_solid_box(
            "MctBustle",
            cx - 0.56,
            cx + 0.56,
            cy + 0.96,
            cy + 1.24,
            z_deck + 0.30,
            z_deck + 0.68,
            "Steel_Dark",
        )
    )
    # Commander panoramic EO/IR sight mast (left-top) + gunner sight (right-front)
    turret_parts.append(
        _add_cylinder(
            "MctCitvBase", (cx - 0.32, cy + 0.22, z_deck + 0.88), 0.16, 0.15, 0.26, "+Z", 12, "Paint_Drab"
        )
    )
    turret_parts.append(
        _add_solid_box(
            "MctCitvLens",
            cx - 0.44,
            cx - 0.20,
            cy + 0.04,
            cy + 0.14,
            z_deck + 0.82,
            z_deck + 0.96,
            "Lens",
        )
    )
    turret_parts.append(
        _add_solid_box(
            "MctGunnerSight",
            cx + 0.22,
            cx + 0.48,
            cy - 0.54,
            cy - 0.16,
            z_deck + 0.74,
            z_deck + 0.94,
            "Paint_Drab",
        )
    )
    turret_parts.append(
        _add_solid_box(
            "MctGunnerLens",
            cx + 0.26,
            cx + 0.44,
            cy - 0.57,
            cy - 0.52,
            z_deck + 0.78,
            z_deck + 0.90,
            "Lens",
        )
    )
    # Top hatch cover & comms stub
    turret_parts.append(
        _add_cylinder(
            "MctHatch", (cx + 0.14, cy + 0.42, z_deck + 0.79), 0.24, 0.23, 0.07, "+Z", 12, "Steel_Dark"
        )
    )

    turret = join_objects(turret_parts, "Turret")

    # Gun: armored mantlet + 30mm XM813 Bushmaster II barrel + muzzle brake + coax 7.62mm MG
    gz = z_deck + 0.48
    gy_mantlet = cy - 0.76
    gun_parts = [
        _add_solid_box(
            "MctMantlet",
            cx - 0.26,
            cx + 0.26,
            gy_mantlet - 0.22,
            gy_mantlet + 0.16,
            gz - 0.18,
            gz + 0.18,
            "Paint_Drab",
        ),
        # Fluted heavy 30mm rear jacket
        _add_cylinder(
            "MctJacket", (cx, gy_mantlet - 0.62, gz), 0.078, 0.068, 0.85, "-Y", 14, "Steel_Dark"
        ),
        # Main 30mm XM813 barrel (total barrel ~2.45 m forward of mantlet)
        _add_cylinder(
            "MctBarrel", (cx, gy_mantlet - 1.55, gz), 0.056, 0.044, 1.95, "-Y", 14, "Gun_Metal"
        ),
        # Slotted muzzle brake
        _add_cylinder(
            "MctBrake", (cx, gy_mantlet - 2.58, gz), 0.068, 0.062, 0.22, "-Y", 12, "Steel_Dark"
        ),
        # Bore dark tip
        _add_cylinder(
            "MctBore", (cx, gy_mantlet - 2.69, gz), 0.036, 0.036, 0.03, "-Y", 10, "Bore"
        ),
        # Coaxial 7.62mm MG barrel right of main gun
        _add_cylinder(
            "MctCoax", (cx + 0.17, gy_mantlet - 0.56, gz + 0.02), 0.024, 0.020, 0.78, "-Y", 10, "Gun_Metal"
        ),
    ]
    gun = join_objects(gun_parts, "Gun")
    return turret, gun, Vector((cx, gy_mantlet, gz)), gy_mantlet - 2.72


def build_stryker_dragoon():
    # Drop the small offset M2 .50cal RWS (Object_14..26); replace with MCT-30 30mm Dragoon turret
    DROP_RWS = {f"Object_{i}" for i in range(14, 27)}
    # Front already faces -Y in Blender (glTF +Z)
    meshes = import_clean(
        SRC_DIR / "stryker" / "model.glb",
        rot_z_deg=0.0,
        drop_pred=lambda o: o.name in DROP_RWS,
    )
    normalize_scale_and_ground(meshes, target_len_y=6.95)

    hull_parts = []
    for o in _strip_empty(meshes):
        nm = o.name
        if nm == "Object_12":
            assign_single_mat(o, "Rubber")
        elif nm in ("Object_9", "Object_10"):
            assign_single_mat(o, "Lamp")
        elif nm == "Object_8":
            assign_single_mat(o, "Lamp_Red")
        elif nm == "Object_11":
            assign_single_mat(o, "Lens")
        elif nm == "Object_7":
            # Clamp whip antennas to realistic 3.25m ceiling
            for v in o.data.vertices:
                if v.co.z > 3.25:
                    v.co.z = 3.25
            o.data.update()
            assign_single_mat(o, "Steel_Dark")
        elif nm in ("Object_6", "Object_29"):
            assign_single_mat(o, "Steel_Dark")
        else:
            assign_single_mat(o, "Paint_Drab")
        hull_parts.append(o)

    # Measure hull roof deck height for MCT-30 turret seating
    hx0, hx1, hy0, hy1, hz0, hz1 = world_aabb([o for o in hull_parts if o.name == "Object_5"])
    z_deck = hz1 - 0.04
    deck_cap = _add_solid_box(
        "StrykerDeckCap", -0.82, 0.82, -1.15, 1.35, z_deck - 0.25, z_deck + 0.02, "Paint_Drab"
    )
    hull_parts.append(deck_cap)
    hull = join_objects(hull_parts, "Hull")

    turret, gun, gun_pivot, muzzle_y = _build_mct30_turret_and_gun(0.0, -0.08, z_deck)

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, -0.08, z_deck)))
    repivot_object(gun, gun_pivot)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, muzzle_y, gun_pivot.z), gun)

    cr = (
        "Derived from 'M1126 Stryker (low-poly)' by ScurvyWoof "
        "(https://sketchfab.com/3d-models/m1126-stryker-low-poly-66eef8e96a3f477eba57e656ce8ac7a0, "
        "CC BY 4.0); normalized to 6.95m hull +Z forward, clamped whip antennas to 3.25m, "
        "replaced offset .50cal RWS with original CC0 Kongsberg MCT-30 30mm unmanned Dragoon "
        "turret & XM813 autocannon (Hull/Turret/Gun/Muzzle), assigned US VehicleMaterials PBR "
        "slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "stryker_dragoon",
        "stryker_dragoon_turret_hq.glb",
        "stryker_dragoon_turret_lod1.glb",
        0.44,
        cr,
    )


# ---------------------------------------------------------------------------
# 2. Polish KTO Rosomak 8x8 IFV (Stachwel, CC BY 4.0) -> rosomak
# ---------------------------------------------------------------------------
def _import_rosomak_camo_static(src_glb):
    """Evaluates only the Camo half of Stachwel's KTO Rosomak Armature into static meshes,
    preserving vertex-group-based splits for Hull, Wheels (tires vs suspension), Turret, and Gun."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(src_glb))
    dg = bpy.context.evaluated_depsgraph_get()

    KEEP_NAMES = {"Object_7", "Object_8", "Object_9"}
    result = {}

    for o in list(bpy.data.objects):
        if o.type != "MESH" or o.name not in KEEP_NAMES:
            continue
        eo = o.evaluated_get(dg)
        tmp = eo.to_mesh()
        world_verts = [eo.matrix_world @ v.co for v in tmp.vertices]
        faces = [list(p.vertices) for p in tmp.polygons]
        # Map each original vertex index to its dominant vertex group name
        vg_names = [g.name for g in o.vertex_groups]
        v_dom = [""] * len(world_verts)
        for v in o.data.vertices:
            if v.index < len(v_dom) and v.groups:
                best = max(v.groups, key=lambda g: g.weight)
                if best.weight > 0.4 and best.group < len(vg_names):
                    v_dom[v.index] = vg_names[best.group]
        eo.to_mesh_clear()

        if o.name == "Object_7":
            m = bpy.data.meshes.new("RosHull_Mesh")
            m.from_pydata(world_verts, [], faces)
            m.validate(verbose=False)
            m.update()
            ob = bpy.data.objects.new("RosHull", m)
            bpy.context.collection.objects.link(ob)
            result["hull"] = ob
        elif o.name == "Object_8":
            # Split into rubber wheels (Wheel_*) vs suspension/axles (Hull_01)
            wheel_faces, susp_faces = [], []
            for f in faces:
                is_w = any(v_dom[vi].startswith("Wheel_") for vi in f)
                (wheel_faces if is_w else susp_faces).append(f)
            for key, flist in (("wheels", wheel_faces), ("susp", susp_faces)):
                used = sorted({vi for f in flist for vi in f})
                remap = {old: idx for idx, old in enumerate(used)}
                sub_v = [world_verts[vi] for vi in used]
                sub_f = [[remap[vi] for vi in f] for f in flist]
                m = bpy.data.meshes.new(f"Ros_{key}_Mesh")
                m.from_pydata(sub_v, [], sub_f)
                m.validate(verbose=False)
                m.update()
                ob = bpy.data.objects.new(f"Ros_{key}", m)
                bpy.context.collection.objects.link(ob)
                result[key] = ob
        elif o.name == "Object_9":
            # Split into Gun (Gun_03) vs Turret (Turret_02)
            gun_faces, tur_faces = [], []
            for f in faces:
                is_g = any(v_dom[vi].startswith("Gun") for vi in f)
                (gun_faces if is_g else tur_faces).append(f)
            for key, flist in (("gun", gun_faces), ("turret", tur_faces)):
                used = sorted({vi for f in flist for vi in f})
                remap = {old: idx for idx, old in enumerate(used)}
                sub_v = [world_verts[vi] for vi in used]
                sub_f = [[remap[vi] for vi in f] for f in flist]
                m = bpy.data.meshes.new(f"Ros_{key}_Mesh")
                m.from_pydata(sub_v, [], sub_f)
                m.validate(verbose=False)
                m.update()
                ob = bpy.data.objects.new(f"Ros_{key}", m)
                bpy.context.collection.objects.link(ob)
                result[key] = ob

    keep_objs = set(result.values())
    for o in list(bpy.data.objects):
        if o not in keep_objs:
            bpy.data.objects.remove(o, do_unlink=True)
    return result


def build_rosomak():
    parts = _import_rosomak_camo_static(SRC_DIR / "rosomak" / "model.glb")
    all_raw = list(parts.values())
    normalize_scale_and_ground(all_raw, target_len_y=7.77)

    hull_raw = parts["hull"]
    wheels_raw = parts["wheels"]
    susp_raw = parts["susp"]
    turret = parts["turret"]
    gun = parts["gun"]

    # Decimate 8 high-poly wheels (~18k -> ~8.5k) so LOD0 sits cleanly around ~21k tris
    decimate_obj(wheels_raw, 8500, merge_thresh=0.0025)
    decimate_obj(susp_raw, 2600, merge_thresh=0.0025)

    # Shade tires vs inner wheel hubs
    assign_single_mat(wheels_raw, "Rubber")
    wheels_raw.data.materials.append(get_mat("Steel_Dark"))  # 1
    for p in wheels_raw.data.polygons:
        c = p.center
        # Outer rim hubs centered around Z~0.60
        if abs(c.x) > 1.24 and 0.42 < c.z < 0.78:
            p.material_index = 1

    assign_single_mat(susp_raw, "Steel_Dark")

    # Shade Hull: Polish NATO Paint_Green + Steel_Dark trim/grilles + Lamp/Lamp_Red + Lens
    assign_single_mat(hull_raw, "Paint_Green")
    hull_raw.data.materials.append(get_mat("Steel_Dark"))  # 1
    hull_raw.data.materials.append(get_mat("Lamp"))        # 2
    hull_raw.data.materials.append(get_mat("Lamp_Red"))    # 3
    hull_raw.data.materials.append(get_mat("Lens"))        # 4
    for p in hull_raw.data.polygons:
        c = p.center
        if c.y < -3.55 and 0.65 < abs(c.x) < 1.25 and 1.25 < c.z < 1.65 and p.area < 0.03:
            p.material_index = 2
        elif c.y > 3.72 and 0.75 < abs(c.x) < 1.28 and 1.20 < c.z < 1.75 and p.area < 0.03:
            p.material_index = 3
        elif c.z < 0.58 or (c.y > 3.55 and abs(c.x) < 0.85 and c.z < 1.35):
            p.material_index = 1

    # Solid deck cap under turret ring
    deck_cap = _add_solid_box(
        "RosDeckCap", -1.05, 1.05, -0.70, 1.90, 1.98, 2.28, "Paint_Green"
    )
    hull = join_objects([hull_raw, wheels_raw, susp_raw, deck_cap], "Hull")

    # Clamp any tall thin turret whip antennas above Z=3.65m so height reads realistically
    for v in turret.data.vertices:
        if v.co.z > 3.65:
            v.co.z = 3.65
    turret.data.update()

    # Shade Hitfist-30P Turret: Paint_Green + Steel_Dark hatches/smoke launchers + Lens sights
    turret.name = "Turret"
    assign_single_mat(turret, "Paint_Green")
    turret.data.materials.append(get_mat("Steel_Dark"))  # 1
    turret.data.materials.append(get_mat("Lens"))        # 2
    for p in turret.data.polygons:
        c = p.center
        if c.z > 3.10:
            p.material_index = 2 if (c.y < 0.65 and c.z < 3.42) else 1
        elif abs(c.x) > 0.88 and c.y < 0.40 and 2.50 < c.z < 2.95:
            p.material_index = 1

    # Shade 30mm Bushmaster II Gun: Gun_Metal barrel + Paint_Green mantlet + Bore tip
    gun.name = "Gun"
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    assign_single_mat(gun, "Gun_Metal")
    gun.data.materials.append(get_mat("Paint_Green"))  # 1
    gun.data.materials.append(get_mat("Bore"))         # 2
    for p in gun.data.polygons:
        c = p.center
        if c.y < gy0 + 0.08:
            p.material_index = 2
        elif c.y > gy1 - 0.55:
            p.material_index = 1

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    gun_cx = (gx0 + gx1) * 0.5
    gun_cz = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (ty0 + ty1) * 0.5, tz0)))
    repivot_object(gun, Vector((gun_cx, gy1 - 0.20, gun_cz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_cx, gy0 - 0.02, gun_cz), gun)

    cr = (
        "Derived from 'KTO Rosomak' by Stachwel "
        "(https://sketchfab.com/3d-models/kto-rosomak-34d3c61ce8a04ab099037cdcf8c7bd68, CC BY 4.0); "
        "extracted single Camo rig into static meshes, normalized to 7.77m +Z forward, clamped "
        "whip antennas to 3.65m, decimated high-poly wheels, separated Hull/Turret/Gun/Muzzle from "
        "vertex groups, added deck cap under turret ring, assigned Polish VehicleMaterials PBR "
        "slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "rosomak",
        "rosomak_turret_hq.glb",
        "rosomak_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 3. Ukrainian BTR-4 Bucephalus 8x8 IFV (Taher.Maknine, CC BY 4.0) -> btr4
# ---------------------------------------------------------------------------
def build_btr4():
    # Front/30mm cannon already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "btr4" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=7.65)

    raw_all = join_objects(_strip_empty(meshes), "Btr4Raw")

    # Split 30mm ZTM-1 cannon barrel forward of BM-7 Parus turret
    gun, rest1 = split_mesh_by_predicate(
        raw_all,
        lambda c, p: c.z >= 2.60 and c.y < 0.05 and -0.35 < c.x < 0.30,
        "Gun",
        "Btr4NoGun",
    )
    # Split BM-7 Parus remote turret + Barrier ATGM twin-tube pod above hull roof (Z >= 2.28)
    turret, hull_raw = split_mesh_by_predicate(
        rest1,
        lambda c, p: c.z >= 2.28 and -0.40 < c.y < 2.65,
        "Turret",
        "Btr4HullRaw",
    )
    if gun is None or turret is None or hull_raw is None:
        raise RuntimeError(f"btr4 split failed: gun={gun} turret={turret} hull={hull_raw}")

    # Decimate 102.2k -> ~32k LOD0 while preserving crisp BTR-4 cab, wheels, and BM-7 turret
    decimate_obj(hull_raw, 21500, merge_thresh=0.0028)
    decimate_obj(turret, 8800, merge_thresh=0.0022)
    decimate_obj(gun, 1400, merge_thresh=0.0015)

    # Shade Hull: Ukrainian Paint_GreyGreen + Rubber tires + Window cab glass + Steel_Dark + Lamp
    assign_single_mat(hull_raw, "Paint_GreyGreen")
    hull_raw.data.materials.append(get_mat("Rubber"))      # 1
    hull_raw.data.materials.append(get_mat("Steel_Dark"))  # 2
    hull_raw.data.materials.append(get_mat("Window"))      # 3
    hull_raw.data.materials.append(get_mat("Lamp"))        # 4
    hull_raw.data.materials.append(get_mat("Lamp_Red"))    # 5
    for p in hull_raw.data.polygons:
        c = p.center
        if c.z < 1.06 and abs(c.x) > 0.94 and -2.60 < c.y < 3.05:
            p.material_index = 1
        elif c.y < -2.25 and 1.38 < c.z < 2.15 and abs(c.x) < 1.05 and p.normal.y < -0.35:
            # Sloped armored cab front driver/commander windshields
            p.material_index = 3
        elif c.y < -3.55 and 0.72 < abs(c.x) < 1.20 and 1.20 < c.z < 1.48 and p.area < 0.006:
            p.material_index = 4
        elif c.y > 3.55 and 0.70 < abs(c.x) < 1.30 and 1.10 < c.z < 1.65 and p.area < 0.03:
            p.material_index = 5
        elif c.z < 0.62 or (c.y > 3.25 and abs(c.x) < 0.95 and c.z < 1.25):
            p.material_index = 2

    deck_cap = _add_solid_box(
        "Btr4DeckCap", -0.95, 0.95, -0.25, 2.20, 2.02, 2.26, "Paint_GreyGreen"
    )
    hull = join_objects([hull_raw, deck_cap], "Hull")

    # Shade BM-7 Parus Turret: Paint_GreyGreen + Steel_Dark Barrier ATGM pods/launcher + Lens optics
    assign_single_mat(turret, "Paint_GreyGreen")
    turret.data.materials.append(get_mat("Steel_Dark"))  # 1
    turret.data.materials.append(get_mat("Lens"))        # 2
    for p in turret.data.polygons:
        c = p.center
        if c.x < -0.48 or c.x > 0.56:
            # Side Barrier ATGM pods & smoke dischargers
            p.material_index = 1
        elif c.z > 2.86 and c.y < 0.85:
            p.material_index = 2

    # Shade 30mm ZTM-1 Gun
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    assign_single_mat(gun, "Gun_Metal")
    gun.data.materials.append(get_mat("Bore"))  # 1
    for p in gun.data.polygons:
        if p.center.y < gy0 + 0.08:
            p.material_index = 1

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([turret])
    gx0, gx1, gy0, gy1, gz0, gz1 = world_aabb([gun])
    gun_cx = (gx0 + gx1) * 0.5
    gun_cz = (gz0 + gz1) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (ty0 + ty1) * 0.5, tz0)))
    repivot_object(gun, Vector((gun_cx, gy1 - 0.12, gun_cz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_cx, gy0 - 0.02, gun_cz), gun)

    cr = (
        "Derived from 'BTR-4 vehicle' by Taher.Maknine "
        "(https://sketchfab.com/3d-models/btr-4-vehicle-0653ced66d2f49cebdc4edfd0f0db04a, CC BY 4.0); "
        "normalized to 7.65m +Z forward, decimated 102.2k -> ~32k LOD0 preserving 8x8 hull and "
        "BM-7 Parus turret silhouette, separated Hull/Turret/Gun/Muzzle, added hull deck cap, "
        "assigned Ukrainian VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface "
        "LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "btr4",
        "btr4_turret_hq.glb",
        "btr4_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 4. Turkish Bayraktar Akinci Heavy UCAV (Kellot, CC BY 4.0) -> akinci_ucav
# ---------------------------------------------------------------------------
def build_akinci_ucav():
    # Drop hanging tricycle landing gear so Akinci flies clean in combat flight (like MQ-9 Reaper)
    DROP_GEAR = {"Object_20", "Object_21", "Object_22", "Object_24", "Object_31", "Object_32"}
    # Nose already faces -Y in Blender (glTF +Z)
    meshes = import_clean(
        SRC_DIR / "akinci" / "model.glb",
        rot_z_deg=0.0,
        drop_pred=lambda o: o.name in DROP_GEAR,
    )
    # Real Bayraktar Akinci: 20.0m wingspan, ~11.1-12.2m length
    normalize_scale_and_ground(meshes, target_width_x=20.0)

    parts = []
    for o in _strip_empty(meshes):
        nm = o.name
        if nm == "Object_8":
            # High-aspect twisted gull wings (40.4k -> ~7.5k)
            decimate_obj(o, 7500, merge_thresh=0.003)
            assign_air_mat(o, "Paint_Grey")
        elif nm == "Object_4":
            # Main fuselage & tall vertical fin (28.4k -> ~6.5k)
            decimate_obj(o, 6500, merge_thresh=0.003)
            assign_air_mat(o, "Paint_Grey")
        elif nm == "Object_6":
            # Horizontal tailplane (20.5k -> ~1.6k)
            decimate_obj(o, 1600, merge_thresh=0.004)
            assign_air_mat(o, "Paint_Grey")
        elif nm == "Object_28":
            # Underwing MAM-T / SOM strike munitions (6.7k -> ~2.4k)
            decimate_obj(o, 2400, merge_thresh=0.003)
            assign_air_mat(o, "Paint_DarkGrey")
        elif nm == "Object_29":
            assign_air_mat(o, "Band_Yellow")
        elif nm == "Object_13":
            # Twin wing-mounted 5-blade turboprop propellers
            assign_air_mat(o, "Blade")
        elif nm == "Object_18":
            assign_air_mat(o, "Glass")
        elif nm in ("Object_17", "Object_11"):
            assign_air_mat(o, "Dark_Metal")
        else:
            assign_air_mat(o, "Paint_Grey")
        parts.append(o)

    body = join_objects(parts, "AkinciUcav")

    # Add flush Team_Stripe bands conforming closely to the twisted gull-wing upper surface
    wing_zs_in = [
        v.co.z for v in body.data.vertices if 4.4 < abs(v.co.x) < 5.0 and -2.6 < v.co.y < -1.2
    ]
    wing_zs_out = [
        v.co.z for v in body.data.vertices if 6.2 < abs(v.co.x) < 6.8 and -2.6 < v.co.y < -1.2
    ]
    wing_ys = [v.co.y for v in body.data.vertices if 4.5 < abs(v.co.x) < 6.7]
    z_in = max(wing_zs_in) if wing_zs_in else 2.05
    z_out = max(wing_zs_out) if wing_zs_out else z_in
    z_wing = (z_in + z_out) * 0.5 + 0.006
    y_wing = (min(wing_ys) + max(wing_ys)) * 0.5 if wing_ys else -2.10
    body = _add_team_wing_stripes(
        body, y_pos=y_wing, x_inner=4.60, x_outer=6.55, z_top=z_wing, thickness=0.022, width_y=0.46
    )
    # Tilt the stripe vertices along X to match the gull wing dihedral so zero edge floats
    slope = (z_out - z_in) / 1.95
    x_mid = 5.575
    for v in body.data.vertices:
        if 4.55 < abs(v.co.x) < 6.60 and abs(v.co.y - y_wing) < 0.28 and abs(v.co.z - z_wing) < 0.06:
            v.co.z += (abs(v.co.x) - x_mid) * slope
    body.data.update()

    fix_outward_normals(body, weld_dist=0.0005)
    split_sharp_edges(body, 42.0)
    bake_cross_part_color0([body])

    x0, x1, y0, y1, z0, z1 = world_aabb([body])
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = count_tris(body)
    if hq_tris > 25000:
        raise RuntimeError(f"akinci_ucav exceeded 25k UCAV LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Bayraktar Akinci' by Kellot "
        "(https://sketchfab.com/3d-models/bayraktar-akinci-6888b15081a8436f83baf35f5e0d50ed, "
        "CC BY 4.0); scaled to 20.0m wingspan +Z forward, retracted landing gear for clean flight "
        "profile, decimated 101.7k -> ~21k LOD0 preserving gull wings, twin turboprops, EO/IR "
        "sensor & underwing munitions, assigned Turkish Air Force AircraftMaterials PBR + "
        "Team_Stripe wing bands, baked COLOR_0, built 1-surface LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "akinci_ucav_hq.glb"
    lod1_path = AIRCRAFT_DIR / "akinci_ucav_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(body, lod1_path, 0.44, cr)
    print(
        f"OK akinci_ucav          | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "akinci_ucav",
        "path": "res://assets/models/aircraft/akinci_ucav_hq.glb",
        "lod1": "res://assets/models/aircraft/akinci_ucav_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 5. French Dassault Rafale (quick_loop / so_O, CC BY 4.0) -> rafale
# ---------------------------------------------------------------------------
def build_rafale():
    meshes = import_clean(SRC_DIR / "rafale" / "model.glb", rot_z_deg=0.0)

    def _center(o):
        ws = [v.co for v in o.data.vertices]
        return sum(ws, Vector()) / max(len(ws), 1)

    # Compute exact orthonormal basis to remove the source's banked/pitched flight pose:
    #   +X (right) = symmetric wingtip missile R - L
    #   -Y (forward) = nose cone (Cône001) - exhausts (reacteur)
    #   +Z (up) = right x back  (so vertical tail fin points +Z)
    ml = bpy.data.objects.get("Cylindre007_low_Material _30_0")
    mr = bpy.data.objects.get("Cylindre008_low_Material _30_0")
    exh = bpy.data.objects.get("reacteur_low_Material _32_0")
    nose = next((o for o in meshes if "ne001" in o.name.lower()), None)
    if ml is None or mr is None or exh is None or nose is None:
        raise RuntimeError(f"rafale alignment anchors missing: {ml} {mr} {exh} {nose}")

    right = (_center(mr) - _center(ml)).normalized()
    back_raw = (_center(exh) - _center(nose)).normalized()
    # Orthogonalize up = back x right (Wait: right=+X, back=+Y -> right x back = +Z!)
    up = right.cross(back_raw).normalized()
    # Make sure vertical tail fin (`Objet_low_Material _32_0`) is on +up side
    tail_fin = bpy.data.objects.get("Objet_low_Material _32_0")
    if tail_fin is not None and (_center(tail_fin) - _center(exh)).dot(up) < 0.0:
        up = -up
    back = up.cross(right).normalized()
    # Build 3x3 rotation matrix mapping world -> aligned frame (rows = right, back, up)
    rot_align = Matrix((right, back, up)).to_4x4()
    for o in meshes:
        for v in o.data.vertices:
            v.co = rot_align @ v.co
        o.data.update()

    # Scale to real-world Dassault Rafale length 15.27m (+Z forward, ground origin)
    normalize_scale_and_ground(meshes, target_len_y=15.27)

    # Decimate heavy parts while preserving Substance Painter UV0 textures
    for o in meshes:
        nl = o.name.lower()
        t = count_tris(o)
        if nl.startswith(("cylindre003", "cylindre007", "cylindre008", "cylindre009")):
            _decimate_preserve_uv(o, 1100, merge_thresh=0.002)
        elif nl.startswith("bombe"):
            _decimate_preserve_uv(o, 2600, merge_thresh=0.002)
        elif nl.startswith("objet001"):
            _decimate_preserve_uv(o, 15500, merge_thresh=0.001)
        elif t > 2500:
            _decimate_preserve_uv(o, int(t * 0.62), merge_thresh=0.001)

    body = join_objects(meshes, "DassaultRafale")
    if count_tris(body) > 33000:
        _decimate_preserve_uv(body, 31500, merge_thresh=0.001)

    for slot in body.material_slots:
        mat = slot.material
        if mat is None:
            continue
        mlow = mat.name.lower()
        if "29" in mlow:
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.10, metal=0.38)
            mat.name = "Canopy_Glass"
        else:
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.60, metal=0.20)

    # Flush Team_Stripe wing bands cleanly inside the swept outer delta wing chord
    wing_zs = [
        v.co.z for v in body.data.vertices if 2.6 < abs(v.co.x) < 4.1 and 2.6 < v.co.y < 3.8
    ]
    z_wing = max(wing_zs) + 0.008 if wing_zs else 1.50
    body = _add_team_wing_stripes(
        body, y_pos=3.22, x_inner=2.65, x_outer=4.05, z_top=z_wing, thickness=0.022, width_y=0.44
    )

    fix_outward_normals(body, weld_dist=0.0005)
    split_sharp_edges(body, 44.0)

    x0, x1, y0, y1, z0, z1 = world_aabb([body])
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = count_tris(body)
    if hq_tris > 40000:
        raise RuntimeError(f"rafale exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Dassault Rafale' by quick_loop (so_O) "
        "(https://sketchfab.com/3d-models/dassault-rafale-d8bbfb0970ca4128b73e7e5364828fd3, "
        "CC BY 4.0); leveled 23.5 deg banked/pitched flight pose to exact horizontal +Z forward, "
        "normalized to 15.27m, decimated 64.5k -> ~31k LOD0 preserving Substance Painter textures "
        "(single UV0, JPEG-packed <= 1024px), tuned Canopy_Glass, added flush Team_Stripe delta "
        "wing bands, built 1-surface vertex-colored LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "rafale_hq.glb"
    lod1_path = AIRCRAFT_DIR / "rafale_lod1.glb"
    _export_textured_glb(hq_path, cr, max_dim=1024)

    lod1_tris, sh_tris = _build_textured_aircraft_lod1_and_proxy(body, lod1_path, 0.42, cr)
    print(
        f"OK rafale               | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "rafale",
        "path": "res://assets/models/aircraft/rafale_hq.glb",
        "lod1": "res://assets/models/aircraft/rafale_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 6. French Eurocopter Tiger HAD (helijah, CC BY 4.0) -> tiger_had
# ---------------------------------------------------------------------------
def build_tiger_had():
    # Cut ALL 41 FlightGear cockpit interior/instrument/panel/beacon meshes (~58k wasted tris)
    KEEP_EXTERIOR = {"Object_13", "Object_14", "Object_38", "Object_39", "Object_40", "Object_47"}

    # Raw nose faces -X -> rotate +90 deg Z so nose faces -Y (glTF +Z)
    meshes = import_clean(
        SRC_DIR / "tiger" / "model.glb",
        rot_z_deg=90.0,
        drop_pred=lambda o: o.name not in KEEP_EXTERIOR,
    )
    # Real Eurocopter Tiger length ~15.80m (rotor turning; 13.0m rotor diameter)
    normalize_scale_and_ground(meshes, target_len_y=15.80)

    hull_parts, main_rotor_parts, tail_rotor_parts = [], [], []

    for o in _strip_empty(meshes):
        nm = o.name
        if nm == "Object_14":
            # Split Main_Rotor (Y < 5.0) vs Tail_Rotor (Y >= 5.0)
            mr, tr = split_mesh_by_predicate(
                o, lambda c, p: c.y < 5.0, "TigerMainRotor", "TigerTailRotor"
            )
            if mr is not None:
                assign_air_mat(mr, "Blade")
                main_rotor_parts.append(mr)
            if tr is not None:
                assign_air_mat(tr, "Blade")
                tail_rotor_parts.append(tr)
        elif nm == "Object_47":
            # Keep only canopy glass (Y < -0.5); drop stray tiny tail beacon at Y > 5.0
            canopy, drop_b = split_mesh_by_predicate(
                o, lambda c, p: c.y < -0.5, "TigerCanopy", "TigerDropBeacon"
            )
            if drop_b is not None:
                bpy.data.objects.remove(drop_b, do_unlink=True)
            if canopy is not None:
                assign_air_mat(canopy, "Glass")
                hull_parts.append(canopy)
        elif nm == "Object_13":
            assign_air_mat(o, "Dark_Metal")
            hull_parts.append(o)
        elif nm == "Object_40":
            assign_air_mat(o, "Paint_DarkGrey")
            hull_parts.append(o)
        elif nm in ("Object_38", "Object_39"):
            # Split wheels (Z < 0.78 and Y in [-2.6, 7.6], excluding chin cannon Y < -4.2)
            tyre_o, rest_o = split_mesh_by_predicate(
                o,
                lambda c, p: c.z < 0.78 and c.y > -3.2,
                nm + "_Tyre",
                nm + "_Body",
            )
            if tyre_o is not None:
                assign_air_mat(tyre_o, "Tyre")
                hull_parts.append(tyre_o)
            if rest_o is not None:
                # Shade primary fuselage French ALAT matte olive + dark-grey stub wings/pods/gun
                assign_air_mat(rest_o, "Paint_Olive")
                rest_o.data.materials.append(get_mat("Paint_DarkGrey"))  # 1
                rest_o.data.materials.append(get_mat("Dark_Metal"))      # 2
                rest_o.data.materials.append(get_mat("Exhaust"))         # 3
                for p in rest_o.data.polygons:
                    c = p.center
                    if c.y < -4.85 and c.z < 1.35:
                        # Chin 30mm GIAT 30 cannon turret
                        p.material_index = 2
                    elif abs(c.x) > 0.85 and -3.0 < c.y < 1.2:
                        # Stub wings, rocket pods & missile rails
                        p.material_index = 1
                    elif -1.2 < c.y < 1.2 and c.z > 2.45:
                        # Rotor mast & engine exhaust fairings
                        p.material_index = 3 if c.y > -0.2 else 2
                hull_parts.append(rest_o)

    fuse = join_objects(hull_parts, "Hull")
    main_rotor = join_objects(main_rotor_parts, "Main_Rotor")
    tail_rotor = join_objects(tail_rotor_parts, "Tail_Rotor")

    if main_rotor is None or tail_rotor is None:
        raise RuntimeError(f"tiger_had rotor split failed: main={main_rotor} tail={tail_rotor}")

    # Compute exact hub pivots and level Main_Rotor flat for HeliAnimator
    rx0, rx1, ry0, ry1, rz0, rz1 = world_aabb([main_rotor])
    cx0, cy0 = (rx0 + rx1) * 0.5, (ry0 + ry1) * 0.5
    hub_verts = [
        v.co
        for v in main_rotor.data.vertices
        if (v.co.x - cx0) ** 2 + (v.co.y - cy0) ** 2 < 1.8
    ]
    if hub_verts:
        hx = (min(c.x for c in hub_verts) + max(c.x for c in hub_verts)) * 0.5
        hy = (min(c.y for c in hub_verts) + max(c.y for c in hub_verts)) * 0.5
        hz = (min(c.z for c in hub_verts) + max(c.z for c in hub_verts)) * 0.5
    else:
        hx, hy, hz = cx0, cy0, (rz0 + rz1) * 0.5
    mpivot = Vector((hx, hy, hz))
    _level_coaxial_rotor(main_rotor, mpivot)
    repivot_object(main_rotor, mpivot)
    parent_keep_world(main_rotor, fuse)

    tx0, tx1, ty0, ty1, tz0, tz1 = world_aabb([tail_rotor])
    tpivot = Vector(((tx0 + tx1) * 0.5, (ty0 + ty1) * 0.5, (tz0 + tz1) * 0.5))
    repivot_object(tail_rotor, tpivot)
    parent_keep_world(tail_rotor, fuse)

    all_objs = [fuse, main_rotor, tail_rotor]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 40000:
        raise RuntimeError(f"tiger_had exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Eurocopter EC665 \"Tigre\"' by helijah "
        "(https://sketchfab.com/3d-models/eurocopter-ec665-tigre-71a9db4048f6488fbad922812041d0e6, "
        "CC BY 4.0); cut all 41 hidden cockpit interior/instrument meshes (88.8k -> ~30.5k LOD0), "
        "rotated +90 deg Z to +Z forward, scaled to 15.8m, separated leveled Main_Rotor and "
        "Tail_Rotor around hub pivots for HeliAnimator rotor discs, assigned French ALAT "
        "AircraftMaterials vehicle_pbr slots, baked COLOR_0, built 1-surface LOD1 + ShadowProxy "
        "for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "tiger_had_hq.glb"
    lod1_path = AIRCRAFT_DIR / "tiger_had_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(fuse, lod1_path, 0.44, cr)
    print(
        f"OK tiger_had            | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "tiger_had",
        "path": "res://assets/models/aircraft/tiger_had_hq.glb",
        "lod1": "res://assets/models/aircraft/tiger_had_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
BUILDERS = {
    "stryker_dragoon": build_stryker_dragoon,
    "rosomak": build_rosomak,
    "btr4": build_btr4,
    "akinci_ucav": build_akinci_ucav,
    "rafale": build_rafale,
    "tiger_had": build_tiger_had,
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
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels3_b_meta.json"
    )
    out_json.parent.mkdir(parents=True, exist_ok=True)
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
