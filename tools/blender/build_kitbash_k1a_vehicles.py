#!/usr/bin/env python3
"""Headless Blender kitbash pipeline for Kitbash K1A — 8 derived ground vehicle models
built strictly from already-committed CC BY 4.0 repo donors plus original CC0 Blender
hard-surface geometry.

Built roles (LOD0 <= 40k tris, LOD1 35-55% 1-surface Vehicle_LOD1_Atlas + ShadowProxy,
Godot prefabs under assets/models/vehicles/prefabs/):
  1. avenger      <- light_utility_hq.glb (vinish.dev, CC BY 4.0) + Avenger Stinger turret
  2. malka        <- t14_armata_turret_hq.glb (ScurvyWoof, CC BY 4.0) + 2S7M cab/spade/203mm gun
  3. krasukha     <- aa_vehicle_turret_hq.glb (SanderWolf_, CC BY 4.0) + Krasukha-4 shelter/EwDish
  4. fajr5        <- fuel_tanker_hq.glb (vinish.dev, CC BY 4.0) + 4x 333mm Fajr-5 launcher
  5. fateh110     <- fuel_tanker_hq.glb (vinish.dev, CC BY 4.0) + Fateh-110 SRBM erector TEL
  6. bavar373     <- s400_turret_hq.glb (Chenzoss, CC BY 4.0) + 4x square Sayyad-4B canisters
  7. kowsar_mlrs  <- cargo_truck_hq.glb (vinish.dev, CC BY 4.0) + 40-tube 122mm MLRS pack
  8. sayyad_sam   <- apc_wheeled_hq.glb (vinish.dev, CC BY 4.0) + Khordad-15 radar/4x Sayyad pods

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/build_kitbash_k1a_vehicles.py -- [--only role1,role2]
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from process_sketchfab_vehicles import (
    VEHICLES_DIR,
    add_empty,
    assign_single_mat,
    count_tris,
    decimate_obj,
    finalize_and_export,
    fix_outward_normals,
    get_mat,
    join_objects,
    parent_keep_world,
    repivot_object,
    world_aabb,
)

ROOT = Path(__file__).resolve().parents[2]
META_OUT = Path(
    "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/kitbash_k1a_vehicles_meta.json"
)


# ---------------------------------------------------------------------------
# Reusable hard-surface geometry helpers (all CC0 original Blender geometry)
# ---------------------------------------------------------------------------
def _import_donor_glb(rel_path, keep_names=None):
    """Imports an existing committed GLB cleanly with baked world transforms."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ROOT / rel_path))
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    kept = []
    for o in meshes:
        if keep_names is not None and o.name not in keep_names:
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        mw = o.matrix_world.copy()
        neg_det = mw.determinant() < 0.0
        o.parent = None
        o.matrix_world = mw
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        if neg_det:
            bm = bmesh.new()
            bm.from_mesh(o.data)
            bmesh.ops.reverse_faces(bm, faces=bm.faces)
            bm.to_mesh(o.data)
            bm.free()
            o.data.update()
        # Clean Blender .001 suffixes on material names so VehicleMaterials matches cleanly
        for slot in o.material_slots:
            if slot.material is not None:
                base = slot.material.name.split(".")[0]
                slot.material = get_mat(base)
        kept.append(o)
    for o in list(bpy.data.objects):
        if o.type != "MESH":
            bpy.data.objects.remove(o, do_unlink=True)
    return kept


def _remap_materials(obj, mapping):
    """Remaps material names on `obj` using `{old_base: new_base}`."""
    for slot in obj.material_slots:
        if slot.material is None:
            continue
        base = slot.material.name.split(".")[0]
        if base in mapping:
            slot.material = get_mat(mapping[base])


def _delete_faces(obj, pred):
    """Deletes polygons where `pred(center_vec, mat_base_name)` is True."""
    mesh = obj.data
    slot_names = [
        s.material.name.split(".")[0] if s.material else "" for s in obj.material_slots
    ]
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.faces.ensure_lookup_table()
    to_del = []
    for f in bm.faces:
        c = f.calc_center_median()
        mn = slot_names[f.material_index] if f.material_index < len(slot_names) else ""
        if pred(c, mn):
            to_del.append(f)
    if to_del:
        bmesh.ops.delete(bm, geom=to_del, context="FACES")
        bm.to_mesh(mesh)
    bm.free()
    mesh.validate(verbose=False)
    mesh.update()


def _scale_shift_objs(objs, sx=1.0, sy=1.0, sz=1.0, dx=0.0, dy=0.0, dz=0.0):
    for o in objs:
        for v in o.data.vertices:
            v.co.x = v.co.x * sx + dx
            v.co.y = v.co.y * sy + dy
            v.co.z = v.co.z * sz + dz
        o.data.update()


def _ground_and_center(objs, target_len_y=None):
    x0, x1, y0, y1, z0, z1 = world_aabb(objs)
    scale = (target_len_y / max(y1 - y0, 1e-4)) if target_len_y else 1.0
    cx = (x0 + x1) * 0.5
    cy = (y0 + y1) * 0.5
    for o in objs:
        for v in o.data.vertices:
            v.co.x = (v.co.x - cx) * scale
            v.co.y = (v.co.y - cy) * scale
            v.co.z = (v.co.z - z0) * scale
        o.data.update()
    return world_aabb(objs)


def _new_obj_from_bm(name, bm, mat_name):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new(name + "_Mesh")
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    assign_single_mat(obj, mat_name)
    return obj


def _box(name, x0, x1, y0, y1, z0, z1, mat_name, bevel=0.0):
    bm = bmesh.new()
    cx, cy, cz = (x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5
    sx, sy, sz = abs(x1 - x0), abs(y1 - y0), abs(z1 - z0)
    m = Matrix.Translation((cx, cy, cz)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel,
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )
    return _new_obj_from_bm(name, bm, mat_name)


def _xform_box(name, size_xyz, xform, mat_name, bevel=0.0):
    bm = bmesh.new()
    sx, sy, sz = size_xyz
    m = xform @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.create_cube(bm, size=1.0, matrix=m)
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel,
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )
    return _new_obj_from_bm(name, bm, mat_name)


def _cyl(name, p0, p1, r1, r2, segs, mat_name):
    bm = bmesh.new()
    p0 = Vector(p0)
    p1 = Vector(p1)
    vec = p1 - p0
    length = max(vec.length, 1e-4)
    mid = (p0 + p1) * 0.5
    rot = vec.normalized().to_track_quat("Z", "Y").to_matrix().to_4x4()
    xform = Matrix.Translation(mid) @ rot
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=r1,
        radius2=r2,
        depth=length,
        matrix=xform,
    )
    return _new_obj_from_bm(name, bm, mat_name)


def _prism_y(name, y0, y1, profile_xz, mat_name):
    """Extrudes a 2D (x, z) polygon along Y from y0 to y1."""
    bm = bmesh.new()
    front = [bm.verts.new((x, y0, z)) for x, z in profile_xz]
    back = [bm.verts.new((x, y1, z)) for x, z in profile_xz]
    bm.faces.new(front)
    bm.faces.new(list(reversed(back)))
    n = len(profile_xz)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((front[i], front[j], back[j], back[i]))
    return _new_obj_from_bm(name, bm, mat_name)


def _rotate_objs_about(objs, pivot, pitch_deg=0.0):
    """Rotates objects around X at `pivot` (positive pitch lifts -Y nose UP toward +Z)."""
    # In Blender (-Y forward, +Z up, +X right): rotating by -pitch_deg around +X lifts -Y to +Z!
    rot = Matrix.Rotation(math.radians(-pitch_deg), 4, "X")
    piv = Vector(pivot)
    xform = Matrix.Translation(piv) @ rot @ Matrix.Translation(-piv)
    for o in objs:
        for v in o.data.vertices:
            v.co = xform @ v.co
        o.data.update()


def _add_stabilizer_jacks(prefix, xs, y_pos, z_top, mat_body="Steel_Dark", mat_pad="Steel_Dark"):
    parts = []
    for i, x in enumerate(xs):
        parts.append(_cyl(f"{prefix}Leg{i}", (x, y_pos, 0.06), (x, y_pos, z_top), 0.08, 0.09, 10, mat_body))
        parts.append(_box(f"{prefix}Pad{i}", x - 0.18, x + 0.18, y_pos - 0.18, y_pos + 0.18, 0.00, 0.08, mat_pad, 0.015))
    return parts


def _build_parabolic_dish(name, center, radius, depth, tilt_deg, segs=24, rings=5):
    """Builds a real thick concave parabolic reflector dish facing -Y tilted upward by `tilt_deg`."""
    bm = bmesh.new()
    # Build in local space: +Z is dish axis (opening), then orient to (-Y tilted up)
    front_rings = []
    back_rings = []
    thick = max(0.05, radius * 0.06)
    center_f = bm.verts.new((0.0, 0.0, 0.0))
    center_b = bm.verts.new((0.0, 0.0, -thick))
    for ri in range(1, rings + 1):
        t = ri / rings
        r = radius * t
        z = depth * (t * t)
        fr = []
        br = []
        for si in range(segs):
            ang = 2.0 * math.pi * si / segs
            x = math.cos(ang) * r
            y = math.sin(ang) * r
            fr.append(bm.verts.new((x, y, z)))
            br.append(bm.verts.new((x, y, z - thick * (1.0 - 0.35 * t))))
        front_rings.append(fr)
        back_rings.append(br)
    # Inner cap triangles
    for si in range(segs):
        sj = (si + 1) % segs
        bm.faces.new((center_f, front_rings[0][si], front_rings[0][sj]))
        bm.faces.new((center_b, back_rings[0][sj], back_rings[0][si]))
    # Concentric quads
    for ri in range(rings - 1):
        for si in range(segs):
            sj = (si + 1) % segs
            bm.faces.new((front_rings[ri][si], front_rings[ri + 1][si], front_rings[ri + 1][sj], front_rings[ri][sj]))
            bm.faces.new((back_rings[ri][sj], back_rings[ri + 1][sj], back_rings[ri + 1][si], back_rings[ri][si]))
    # Outer rim
    for si in range(segs):
        sj = (si + 1) % segs
        bm.faces.new((front_rings[-1][si], back_rings[-1][si], back_rings[-1][sj], front_rings[-1][sj]))

    # Orient +Z local axis to point forward (-Y) tilted up by tilt_deg
    rad = math.radians(tilt_deg)
    aim_dir = Vector((0.0, -math.cos(rad), math.sin(rad))).normalized()
    rot = aim_dir.to_track_quat("Z", "Y").to_matrix().to_4x4()
    xform = Matrix.Translation(Vector(center)) @ rot
    for v in bm.verts:
        v.co = xform @ v.co
    return _new_obj_from_bm(name, bm, "Radar"), aim_dir


# ---------------------------------------------------------------------------
# 1. AN/TWQ-1 Avenger (USA) -> avenger
# ---------------------------------------------------------------------------
def build_avenger():
    objs = _import_donor_glb("assets/models/vehicles/light_utility_hq.glb")
    base = objs[0]
    # Remove rear canvas canopy and rear tall whip antenna/hoops (cab ends at y=+0.72)
    _delete_faces(
        base,
        lambda c, mn: mn == "Canvas_Tan" or c.z > 2.22 or (c.y > 0.78 and c.z > 1.40),
    )
    _remap_materials(base, {"Paint_Sand": "Paint_Tan"})
    # Normalize HMMWV chassis to 4.95 m real length
    _ground_and_center([base], target_len_y=4.95)
    hb = world_aabb([base])
    # Measure cab roof & rear bed bounds
    # After 4.95/5.69 = 0.870 scale: cab ends around y=+0.63, bed runs y=[0.63..2.35], bed floor z~0.95
    hull_extras = [
        # Solid armored rear bed deck & side rails
        _box("AvBedFloor", -0.96, 0.96, 0.60, 2.28, 0.84, 1.06, "Paint_Tan", 0.02),
        _box("AvBedSideL", -1.04, -0.92, 0.62, 2.28, 0.96, 1.24, "Paint_Tan", 0.02),
        _box("AvBedSideR", 0.92, 1.04, 0.62, 2.28, 0.96, 1.24, "Paint_Tan", 0.02),
        _box("AvTailgate", -0.96, 0.96, 2.20, 2.30, 0.92, 1.22, "Paint_Tan", 0.02),
        # Solid cab back wall behind front seats
        _box("AvCabBack", -0.90, 0.90, 0.54, 0.66, 0.96, 1.78, "Paint_Tan", 0.02),
        # Turret pedestal base ring on bed
        _cyl("AvPedestalBase", (0.0, 1.42, 1.04), (0.0, 1.42, 1.24), 0.62, 0.58, 16, "Steel_Dark"),
        # Rear corner stowage / battery box
        _box("AvRearBox", -0.82, 0.82, 1.98, 2.22, 1.04, 1.32, "Steel_Dark", 0.02),
    ]
    hull = join_objects([base] + hull_extras, "Hull")

    # Avenger Gyro-Stabilized Turret (centered at rear bed y=1.42, base z=1.22)
    ty = 1.42
    tz = 1.22
    tur_parts = [
        # Rotating turntable ring & lower armored housing
        _cyl("AvRing", (0.0, ty, tz), (0.0, ty, tz + 0.16), 0.56, 0.54, 16, "Paint_Tan"),
        _box("AvTurBase", -0.50, 0.50, ty - 0.56, ty + 0.62, tz + 0.12, tz + 0.66, "Paint_Tan", 0.03),
        # Iconic sloped glazed operator canopy dome (central cab)
        _prism_y(
            "AvCabFrame",
            ty - 0.52,
            ty + 0.48,
            [(-0.44, tz + 0.64), (0.44, tz + 0.64), (0.34, tz + 1.22), (-0.34, tz + 1.22)],
            "Paint_Tan",
        ),
        # Front sloped glass canopy window & side observation panes
        _xform_box(
            "AvFrontGlass",
            (0.62, 0.05, 0.54),
            Matrix.Translation((0.0, ty - 0.52, tz + 0.92)) @ Matrix.Rotation(math.radians(-18.0), 4, "X"),
            "Window",
        ),
        _box("AvSideGlassL", -0.45, -0.37, ty - 0.42, ty + 0.24, tz + 0.72, tz + 1.12, "Window"),
        _box("AvSideGlassR", 0.37, 0.45, ty - 0.42, ty + 0.24, tz + 0.72, tz + 1.12, "Window"),
        _box("AvRoofCap", -0.36, 0.36, ty - 0.46, ty + 0.48, tz + 1.18, tz + 1.28, "Paint_Tan", 0.02),
        # Rear electronics / cooling pack & IFF antenna bar
        _box("AvBackPack", -0.46, 0.46, ty + 0.46, ty + 0.74, tz + 0.32, tz + 1.06, "Steel_Dark", 0.02),
        _box("AvIffRail", -0.42, 0.42, ty + 0.54, ty + 0.62, tz + 1.26, tz + 1.38, "Radar", 0.01),
        # Side elevation trunnion housings linking turret to twin Stinger pods
        _cyl("AvTrunnionAxle", (-0.64, ty + 0.04, tz + 0.78), (0.64, ty + 0.04, tz + 0.78), 0.10, 0.10, 12, "Steel_Dark"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Avenger Elevated Weapon Assembly (`Gun`): Twin 4-cell FIM-92 Stinger pods + FLIR + M3P .50 cal
    gpiv = Vector((0.0, ty + 0.04, tz + 0.78))
    gun_parts = []
    for side in (-1.0, 1.0):
        px = side * 0.82
        # Main boxy 4-cell Stinger missile pod housing (~0.46 W x 1.62 L x 0.46 H)
        gun_parts.append(
            _box(f"AvPod_{side}", px - 0.24, px + 0.24, gpiv.y - 0.90, gpiv.y + 0.74, gpiv.z - 0.18, gpiv.z + 0.30, "Paint_Tan", 0.025)
        )
        # Front bezel frame & rear blast shroud
        gun_parts.append(
            _box(f"AvPodBezel_{side}", px - 0.26, px + 0.26, gpiv.y - 0.94, gpiv.y - 0.84, gpiv.z - 0.20, gpiv.z + 0.32, "Steel_Dark", 0.015)
        )
        gun_parts.append(
            _box(f"AvPodRear_{side}", px - 0.22, px + 0.22, gpiv.y + 0.72, gpiv.y + 0.82, gpiv.z - 0.16, gpiv.z + 0.28, "Steel_Dark", 0.015)
        )
        # 2x2 Stinger launch tube collars & dark bores (4 per pod = 8 Stingers!)
        for dx in (-0.10, 0.10):
            for dz in (-0.06, 0.16):
                gun_parts.append(
                    _cyl(f"AvTube_{side}_{dx}_{dz}", (px + dx, gpiv.y - 0.95, gpiv.z + dz), (px + dx, gpiv.y - 0.82, gpiv.z + dz), 0.072, 0.072, 10, "Gun_Metal")
                )
                gun_parts.append(
                    _cyl(f"AvBore_{side}_{dx}_{dz}", (px + dx, gpiv.y - 0.96, gpiv.z + dz), (px + dx, gpiv.y - 0.92, gpiv.z + dz), 0.056, 0.056, 8, "Bore")
                )
                gun_parts.append(
                    _cyl(f"AvRearBore_{side}_{dx}_{dz}", (px + dx, gpiv.y + 0.79, gpiv.z + dz), (px + dx, gpiv.y + 0.83, gpiv.z + dz), 0.056, 0.056, 8, "Bore")
                )
        # Mounting bracket arm to turret trunnion
        bx0 = min(side * 0.50, side * 0.62)
        bx1 = max(side * 0.50, side * 0.62)
        gun_parts.append(_box(f"AvArm_{side}", bx0, bx1, gpiv.y - 0.18, gpiv.y + 0.18, gpiv.z - 0.12, gpiv.z + 0.14, "Steel_Dark", 0.015))

    # Left-side FLIR / Laser Rangefinder optical pod beneath left Stinger pod
    gun_parts.append(_box("AvFlirBox", -0.96, -0.68, gpiv.y - 0.52, gpiv.y + 0.06, gpiv.z - 0.44, gpiv.z - 0.18, "Steel_Dark", 0.02))
    gun_parts.append(_cyl("AvFlirLens", (-0.82, gpiv.y - 0.56, gpiv.z - 0.31), (-0.82, gpiv.y - 0.48, gpiv.z - 0.31), 0.09, 0.09, 12, "Lens"))

    # Right-side M3P .50 cal HMG slung beneath right Stinger pod
    gun_parts.append(_box("AvM3pRec", 0.74, 0.88, gpiv.y - 0.46, gpiv.y + 0.18, gpiv.z - 0.36, gpiv.z - 0.18, "Gun_Metal", 0.01))
    gun_parts.append(_box("AvM3pAmmo", 0.56, 0.74, gpiv.y - 0.24, gpiv.y + 0.06, gpiv.z - 0.38, gpiv.z - 0.18, "Paint_Olive", 0.01))
    gun_parts.append(_cyl("AvM3pJacket", (0.81, gpiv.y - 0.46, gpiv.z - 0.27), (0.81, gpiv.y - 0.86, gpiv.z - 0.27), 0.036, 0.032, 10, "Gun_Metal"))
    gun_parts.append(_cyl("AvM3pBarrel", (0.81, gpiv.y - 0.86, gpiv.z - 0.27), (0.81, gpiv.y - 1.44, gpiv.z - 0.27), 0.022, 0.019, 10, "Gun_Metal"))
    gun_parts.append(_cyl("AvM3pBore", (0.81, gpiv.y - 1.44, gpiv.z - 0.27), (0.81, gpiv.y - 1.47, gpiv.z - 0.27), 0.015, 0.015, 8, "Bore"))

    # Elevate twin Stinger pods + FLIR + M3P to +18 deg classic Avenger AA readiness pose
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=18.0)
    gun = join_objects(gun_parts, "Gun")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0004)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty, tz)))
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.04, gb[5] - 0.15), gun)

    cr = (
        "Derived from 'Tactical Utility 4x4' by vinish.dev "
        "(https://vinish.dev/free-3d-models/military-trucks-and-4x4s, CC BY 4.0) + original CC0 "
        "Blender AN/TWQ-1 Avenger gyro-stabilized turret, glazed operator canopy, twin 4-cell "
        "FIM-92 Stinger pods, FLIR tracker and M3P .50 cal HMG for Aegis Protocol."
    )
    return finalize_and_export("avenger", "avenger_turret_hq.glb", "avenger_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 2. 2S7M Malka 203 mm Heavy Siege Artillery (Russia) -> malka
# ---------------------------------------------------------------------------
def build_malka():
    # Donor: 7-roadwheel Russian tracked hull from T-14 Armata (ScurvyWoof, CC BY 4.0)
    objs = _import_donor_glb("assets/models/vehicles/t14_armata_turret_hq.glb", keep_names={"Hull"})
    base = objs[0]
    # Center hull first, then proportion to real 2S7M chassis: 3.38 m wide x ~10.5 m hull w/ spade
    _ground_and_center([base])
    b0 = world_aabb([base])
    sx = 3.38 / max(b0[1] - b0[0], 0.1)
    sy = 9.95 / max(b0[3] - b0[2], 0.1)
    sz = 1.00
    _scale_shift_objs([base], sx=sx, sy=sy, sz=sz)
    _ground_and_center([base])
    hb = world_aabb([base])
    # Hull body spans x=[-1.69, 1.69], y=[-4.975, 4.975], z=[0.00, 1.75]; rear spade extends to +5.55

    hull_extras = [
        # Solid armored hull deck cap closing turret ring
        _box("MkDeckCap", -1.42, 1.42, -4.35, 4.55, 1.42, 1.68, "Paint_Olive", 0.03),
        # Iconic low, flat front armored crew cab (2S7M forward cabin with sloped front visors)
        _prism_y(
            "MkFrontCab",
            -4.76,
            -2.15,
            [(-1.42, 1.60), (1.42, 1.60), (1.30, 2.48), (-1.30, 2.48)],
            "Paint_Olive",
        ),
        _box("MkCabSlopedNose", -1.34, 1.34, -4.95, -4.66, 1.56, 2.26, "Paint_Olive", 0.04),
        # Armored cab windshield visors (3 front + 2 side slits)
        _box("MkWinL", -1.06, -0.44, -4.97, -4.83, 1.96, 2.30, "Window"),
        _box("MkWinC", -0.34, 0.34, -4.97, -4.83, 1.96, 2.30, "Window"),
        _box("MkWinR", 0.44, 1.06, -4.97, -4.83, 1.96, 2.30, "Window"),
        _box("MkSideWinL", -1.44, -1.30, -4.32, -3.42, 2.00, 2.28, "Window"),
        _box("MkSideWinR", 1.30, 1.44, -4.32, -3.42, 2.00, 2.28, "Window"),
        # Cab roof commander hatches
        _cyl("MkHatchL", (-0.68, -3.20, 2.46), (-0.68, -3.20, 2.58), 0.32, 0.30, 12, "Paint_Olive"),
        _cyl("MkHatchR", (0.68, -3.20, 2.46), (0.68, -3.20, 2.58), 0.32, 0.30, 12, "Paint_Olive"),
        # Mid-hull engine deck louvers, exhaust pipes & side ammo/stowage bins
        _box("MkEngineDeck", -1.26, 1.26, -2.10, 1.55, 1.66, 1.88, "Paint_Olive", 0.03),
        _box("MkGrilleL", -1.02, -0.14, -1.65, 0.70, 1.86, 1.94, "Steel_Dark", 0.01),
        _box("MkGrilleR", 0.14, 1.02, -1.65, 0.70, 1.86, 1.94, "Steel_Dark", 0.01),
        _box("MkStowL", -1.62, -1.28, -1.95, 2.15, 1.66, 2.16, "Paint_Olive", 0.025),
        _box("MkStowR", 1.28, 1.62, -1.95, 2.15, 1.66, 2.16, "Paint_Olive", 0.025),
        # Twin side exhaust mufflers
        _cyl("MkExhL", (-1.52, -1.60, 2.20), (-1.52, 0.25, 2.20), 0.12, 0.12, 10, "Steel_Dark"),
        _cyl("MkExhR", (1.52, -1.60, 2.20), (1.52, 0.25, 2.20), 0.12, 0.12, 10, "Steel_Dark"),
        # Massive iconic 2S7M rear hydraulic earth spade / recoil dozer blade (stowed to y=+5.55)
        _box("MkSpadeBlade", -1.66, 1.66, 5.14, 5.53, 0.14, 1.60, "Paint_Olive", 0.04),
        _box("MkSpadeLip", -1.68, 1.68, 5.10, 5.55, 0.08, 0.26, "Steel_Dark", 0.02),
        # Spade heavy ribs & twin hinged hydraulic arms
        _box("MkSpadeRibL", -1.22, -1.04, 4.72, 5.20, 0.44, 1.48, "Steel_Dark", 0.02),
        _box("MkSpadeRibR", 1.04, 1.22, 4.72, 5.20, 0.44, 1.48, "Steel_Dark", 0.02),
        _cyl("MkSpadeCylL", (-1.12, 4.25, 1.56), (-1.12, 5.22, 1.12), 0.13, 0.11, 10, "Gun_Metal"),
        _cyl("MkSpadeCylR", (1.12, 4.25, 1.56), (1.12, 5.22, 1.12), 0.13, 0.11, 10, "Gun_Metal"),
        _box("MkRearBulk", -1.48, 1.48, 4.45, 4.95, 0.88, 1.72, "Paint_Olive", 0.03),
        # Heavy front cab A-frame travel lock cradle supporting the 203 mm barrel in travel pose
        _cyl("MkLockLegL", (-0.52, -4.44, 2.44), (-0.30, -4.44, 2.94), 0.065, 0.055, 10, "Steel_Dark"),
        _cyl("MkLockLegR", (0.52, -4.44, 2.44), (0.30, -4.44, 2.94), 0.065, 0.055, 10, "Steel_Dark"),
        _box("MkLockBase", -0.34, 0.34, -4.58, -4.30, 2.82, 2.94, "Steel_Dark", 0.015),
        _box("MkLockCheekL", -0.35, -0.25, -4.56, -4.32, 2.90, 3.24, "Steel_Dark", 0.012),
        _box("MkLockCheekR", 0.25, 0.35, -4.56, -4.32, 2.90, 3.24, "Steel_Dark", 0.012),
    ]
    hull = join_objects([base] + hull_extras, "Hull")

    # Open rear pedestal gun carriage (`Turret`) centered at y=+3.35, z=1.68
    ty = 3.35
    tz = 1.68
    tur_parts = [
        _cyl("MkBaseRing", (0.0, ty, tz), (0.0, ty, tz + 0.22), 1.12, 1.04, 18, "Steel_Dark"),
        _box("MkCarriageBase", -0.92, 0.92, ty - 0.85, ty + 0.85, tz + 0.18, tz + 0.54, "Paint_Olive", 0.03),
        # Heavy open-mount trunnion cheeks flanking the 203 mm breech
        _box("MkCheekL", -0.84, -0.46, ty - 0.62, ty + 0.72, tz + 0.50, tz + 1.44, "Paint_Olive", 0.03),
        _box("MkCheekR", 0.46, 0.84, ty - 0.62, ty + 0.72, tz + 0.50, tz + 1.44, "Paint_Olive", 0.03),
        # Right-side mechanical rammer / 203 mm shell loading crane arm
        _box("MkLoaderArm", 0.84, 1.18, ty - 0.25, ty + 1.15, tz + 0.62, tz + 1.18, "Steel_Dark", 0.02),
        _cyl("MkLoaderTray", (0.98, ty + 0.05, tz + 1.26), (0.98, ty + 1.25, tz + 1.26), 0.14, 0.14, 10, "Shell_Olive"),
        # Left-side gunner panoramic sight & elevation handwheel station
        _box("MkSightBox", -1.10, -0.84, ty - 0.45, ty + 0.28, tz + 0.70, tz + 1.30, "Paint_Olive", 0.02),
        _cyl("MkSightOpt", (-0.96, ty - 0.46, tz + 1.22), (-0.96, ty - 0.18, tz + 1.22), 0.08, 0.08, 10, "Lens"),
        # Twin large hydraulic equilibrator cylinders flanking the cheeks
        _cyl("MkEquilL", (-0.64, ty - 0.52, tz + 0.58), (-0.64, ty - 0.12, tz + 1.48), 0.11, 0.09, 10, "Gun_Metal"),
        _cyl("MkEquilR", (0.64, ty - 0.52, tz + 0.58), (0.64, ty - 0.12, tz + 1.48), 0.11, 0.09, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Authentic 203 mm 2A44 Siege Gun (`Gun`) pivoted at trunnion (0, ty=+3.35, z=2.86):
    # Real 2S7M is ~10.5 m hull, ~13.1 m overall (gun forward), so barrel overhangs hull front by
    # ~2.7 m and rests near horizontal (+2.2 deg) on the front cab travel lock when not firing.
    gpiv = Vector((0.0, ty, tz + 1.18))
    gun_parts = [
        # Heavy breech block & interrupted-screw breech housing
        _box("MkBreech", -0.42, 0.42, gpiv.y + 0.40, gpiv.y + 1.55, gpiv.z - 0.35, gpiv.z + 0.35, "Gun_Metal", 0.03),
        _cyl("MkBreechPlug", (0.0, gpiv.y + 1.55, gpiv.z), (0.0, gpiv.y + 1.82, gpiv.z), 0.25, 0.21, 12, "Steel_Dark"),
        # Heavy armored recoil cradle & sleeve
        _box("MkCradle", -0.46, 0.46, gpiv.y - 2.25, gpiv.y + 0.50, gpiv.z - 0.34, gpiv.z + 0.34, "Paint_Olive", 0.03),
        # Twin big hydro-pneumatic recuperators on top of cradle (signature 2A44 silhouette)
        _cyl("MkRecupL", (-0.25, gpiv.y - 2.35, gpiv.z + 0.40), (-0.25, gpiv.y + 0.60, gpiv.z + 0.40), 0.15, 0.15, 12, "Gun_Metal"),
        _cyl("MkRecupR", (0.25, gpiv.y - 2.35, gpiv.z + 0.40), (0.25, gpiv.y + 0.60, gpiv.z + 0.40), 0.15, 0.15, 12, "Gun_Metal"),
        # Thick stepped 203 mm barrel (rear jacket -> mid forged tube -> travel lock -> heavy muzzle)
        _cyl("MkBarrel1", (0.0, gpiv.y - 2.20, gpiv.z), (0.0, gpiv.y - 4.50, gpiv.z), 0.30, 0.27, 18, "Paint_Olive"),
        _cyl("MkBarrelCollar1", (0.0, gpiv.y - 4.45, gpiv.z), (0.0, gpiv.y - 4.78, gpiv.z), 0.31, 0.28, 16, "Steel_Dark"),
        _cyl("MkBarrel2", (0.0, gpiv.y - 4.74, gpiv.z), (0.0, gpiv.y - 7.85, gpiv.z), 0.265, 0.24, 18, "Gun_Metal"),
        _cyl("MkBarrelCollar2", (0.0, gpiv.y - 7.68, gpiv.z), (0.0, gpiv.y - 8.02, gpiv.z), 0.275, 0.255, 16, "Paint_Olive"),
        _cyl("MkBarrel3", (0.0, gpiv.y - 7.98, gpiv.z), (0.0, gpiv.y - 10.45, gpiv.z), 0.24, 0.225, 18, "Gun_Metal"),
        # Bold heavy 203 mm reinforced muzzle ring & deep dark bore (~2.7 m overhang past cab front)
        _cyl("MkMuzzleRing", (0.0, gpiv.y - 10.40, gpiv.z), (0.0, gpiv.y - 10.95, gpiv.z), 0.28, 0.295, 18, "Gun_Metal"),
        _cyl("MkMuzzleLip", (0.0, gpiv.y - 10.92, gpiv.z), (0.0, gpiv.y - 11.04, gpiv.z), 0.295, 0.25, 18, "Steel_Dark"),
        _cyl("MkBore", (0.0, gpiv.y - 10.98, gpiv.z), (0.0, gpiv.y - 11.06, gpiv.z), 0.16, 0.16, 14, "Bore"),
    ]
    # Rest near horizontal (+2.2 deg) seated squarely in the front cab travel lock
    pitch_deg = 2.2
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=pitch_deg)
    gun = join_objects(gun_parts, "Gun")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    # Re-center combined vehicle horizontally while keeping ground z=0
    ab = world_aabb([hull, turret, gun])
    dx = -(ab[0] + ab[1]) * 0.5
    dy = -(ab[2] + ab[3]) * 0.5
    dz = -ab[4]
    _scale_shift_objs([hull, turret, gun], dx=dx, dy=dy, dz=dz)
    ty += dy
    tz += dz
    gpiv = gpiv + Vector((dx, dy, dz))

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty, tz)))
    repivot_object(gun, gpiv)
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    muzzle_len = 11.08
    rad = math.radians(pitch_deg)
    muzzle_pt = (
        0.0,
        gpiv.y - muzzle_len * math.cos(rad),
        gpiv.z + muzzle_len * math.sin(rad),
    )
    add_empty("Muzzle", muzzle_pt, gun)

    cr = (
        "Derived from 'T-14 Armata (low-poly)' by ScurvyWoof "
        "(https://sketchfab.com/3d-models/1297ecea4be840dab4c1eccffa79e6f3, CC BY 4.0) 7-roadwheel "
        "tracked hull + original CC0 Blender 2S7M Malka forward armored cab, rear hydraulic earth "
        "spade, open rear pedestal mount and 203 mm 2A44 siege gun for Aegis Protocol."
    )
    return finalize_and_export("malka", "malka_turret_hq.glb", "malka_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 3. 1RL257 Krasukha-4 EW Truck (Russia) -> krasukha (ew_truck)
# ---------------------------------------------------------------------------
def build_krasukha():
    # Donor: KamAZ-6560 8x8 truck chassis + cab + 8 wheels from Pantsir-S1 (SanderWolf_, CC BY 4.0)
    keep = {
        "Hull",
        "Wheel_1L", "Wheel_1R", "Wheel_2L", "Wheel_2R",
        "Wheel_3L", "Wheel_3R", "Wheel_4L", "Wheel_4R",
    }
    objs = _import_donor_glb("assets/models/vehicles/aa_vehicle_turret_hq.glb", keep_names=keep)
    hull_base = next(o for o in objs if o.name == "Hull")
    wheels = [o for o in objs if o.name.startswith("Wheel_")]

    # Strip Pantsir rear weapon superstructure behind cab (y > -2.35 and z > 1.48)
    _delete_faces(hull_base, lambda c, mn: c.y > -2.35 and c.z > 1.48)

    # Build authentic Krasukha-4 armored KUNG electronics shelter on the 8x8 KamAZ bed
    # KamAZ cab ends at y=-2.45 (roof z=3.26), chassis rails run y=-2.4..+5.3, deck z=1.42
    shelter_parts = [
        # Solid dark inner cabin backing inside the KamAZ-6560 cab (prevents any see-through slits)
        _box("KrCabCore", -1.04, 1.04, -4.92, -3.05, 1.62, 2.86, "Steel_Dark"),
        # Flat steel subframe bed
        _box("KrBed", -1.42, 1.42, -2.32, 5.28, 1.32, 1.52, "Steel_Dark", 0.02),
        # Main beveled Krasukha-4 KUNG armored electronics shelter
        _box("KrShelter", -1.38, 1.38, -2.22, 5.12, 1.50, 3.24, "Paint_Olive", 0.06),
        # Recessed beveled roof equipment deck & side rain rails
        _box("KrRoofDeck", -1.24, 1.24, -2.05, 4.95, 3.22, 3.34, "Paint_Olive", 0.02),
        # Side cooling louvers & armored electronics service panels (both sides)
        _box("KrLouverL1", -1.43, -1.36, -1.75, -0.35, 2.02, 2.86, "Steel_Dark", 0.015),
        _box("KrLouverR1", 1.36, 1.43, -1.75, -0.35, 2.02, 2.86, "Steel_Dark", 0.015),
        _box("KrPanelL2", -1.42, -1.36, 0.25, 2.20, 1.85, 2.95, "Paint_Olive", 0.015),
        _box("KrPanelR2", 1.36, 1.42, 0.25, 2.20, 1.85, 2.95, "Paint_Olive", 0.015),
        _box("KrLouverL3", -1.43, -1.36, 2.70, 4.35, 2.05, 2.86, "Steel_Dark", 0.015),
        _box("KrLouverR3", 1.36, 1.43, 2.70, 4.35, 2.05, 2.86, "Steel_Dark", 0.015),
        # Rear armored crew access door + folding access ladder + HVAC power pack
        _box("KrRearDoor", -0.52, 0.52, 5.08, 5.18, 1.66, 3.04, "Steel_Dark", 0.02),
        _box("KrHvac", -1.12, 1.12, -2.18, -0.95, 3.28, 3.74, "Paint_Olive", 0.04),
        _box("KrHvacFanL", -0.82, -0.22, -2.21, -2.15, 3.38, 3.68, "Steel_Dark"),
        _box("KrHvacFanR", 0.22, 0.82, -2.21, -2.15, 3.38, 3.68, "Steel_Dark"),
        # Rear roof comms mast & generator exhaust muffler
        _cyl("KrExh", (-1.18, -1.95, 3.25), (-1.18, -1.95, 4.05), 0.08, 0.07, 10, "Steel_Dark"),
        # Fixed hydraulic turntable collar on mid-rear roof (y=+1.65, z=3.32)
        _cyl("KrDishCollar", (0.0, 1.65, 3.30), (0.0, 1.65, 3.66), 0.78, 0.70, 16, "Steel_Dark"),
        # Stabilizer outrigger housings at rear corners (retracted travel height z=0.45)
        _box("KrJackL", -1.52, -1.26, 4.55, 4.95, 0.45, 1.48, "Steel_Dark", 0.02),
        _box("KrJackR", 1.26, 1.52, 4.55, 4.95, 0.45, 1.48, "Steel_Dark", 0.02),
    ]
    shelter = join_objects(shelter_parts, "KrShelterJoined")
    fix_outward_normals(shelter, weld_dist=0.0005)
    # Keep donor hull_base normals untouched (already raycast-oriented in aa_vehicle_turret_hq.glb)
    hull = join_objects([hull_base, shelter], "Hull")

    # Rotating Krasukha-4 Parabolic EW Jamming Array (`EwDish` — spun by EntityView when deployed!)
    # Note: NO `Turret` node so EntityView runs its `_ew_dish` rotation loop cleanly!
    dy_p = 1.65
    dz_p = 3.66
    dish_parts = [
        # Heavy hydraulic mast & azimuth-elevation yoke
        _cyl("KrMast", (0.0, dy_p, dz_p), (0.0, dy_p, dz_p + 0.92), 0.34, 0.28, 14, "Paint_Olive"),
        _box("KrYokeBase", -0.68, 0.68, dy_p - 0.34, dy_p + 0.42, dz_p + 0.76, dz_p + 1.12, "Paint_Olive", 0.03),
        _box("KrYokeL", -0.72, -0.52, dy_p - 0.24, dy_p + 0.32, dz_p + 1.05, dz_p + 1.62, "Steel_Dark", 0.02),
        _box("KrYokeR", 0.52, 0.72, dy_p - 0.24, dy_p + 0.32, dz_p + 1.05, dz_p + 1.62, "Steel_Dark", 0.02),
        # Crossbar carrying twin flanking secondary Krasukha-4 jamming pods/dishes!
        _cyl("KrCrossBar", (-1.52, dy_p + 0.15, dz_p + 1.26), (1.52, dy_p + 0.15, dz_p + 1.26), 0.10, 0.10, 10, "Steel_Dark"),
    ]
    # Huge main circular concave parabolic dish (diameter 2.36 m, tilted +32 deg up)
    main_c = Vector((0.0, dy_p - 0.08, dz_p + 1.66))
    main_dish, aim_dir = _build_parabolic_dish("KrMainDish", main_c, radius=1.18, depth=0.38, tilt_deg=32.0, segs=24, rings=5)
    dish_parts.append(main_dish)
    # Dish rear structural backing ribs & counterweight box
    dish_parts.append(_cyl("KrDishBack", main_c - aim_dir * 0.26, main_c + aim_dir * 0.02, 0.48, 0.56, 14, "Paint_Olive"))
    # Tripod feed struts + central EW emitter feed horn
    horn_tip = main_c + aim_dir * 0.96
    dish_parts.append(_cyl("KrFeedHorn", main_c + aim_dir * 0.68, horn_tip, 0.13, 0.08, 12, "Steel_Dark"))
    dish_parts.append(_cyl("KrFeedCap", horn_tip, horn_tip + aim_dir * 0.08, 0.10, 0.10, 10, "Radar"))
    for ang_deg in (30.0, 150.0, 270.0):
        a = math.radians(ang_deg)
        # Tangent vectors around aim_dir
        right = Vector((1.0, 0.0, 0.0))
        up = right.cross(aim_dir).normalized()
        rim_pt = main_c + (right * math.cos(a) + up * math.sin(a)) * 0.92 + aim_dir * 0.28
        dish_parts.append(_cyl(f"KrStrut_{int(ang_deg)}", rim_pt, horn_tip - aim_dir * 0.06, 0.032, 0.026, 6, "Steel_Dark"))

    # Twin flanking secondary jamming dishes (signature 3-dish Krasukha-4 silhouette!)
    for side in (-1.0, 1.0):
        sc = Vector((side * 1.48, dy_p + 0.04, dz_p + 1.32))
        sdish, saim = _build_parabolic_dish(f"KrSubDish_{side}", sc, radius=0.48, depth=0.16, tilt_deg=26.0, segs=16, rings=3)
        dish_parts.append(sdish)
        dish_parts.append(_cyl(f"KrSubBack_{side}", sc - saim * 0.22, sc, 0.24, 0.28, 10, "Paint_Olive"))
        dish_parts.append(_cyl(f"KrSubFeed_{side}", sc + saim * 0.05, sc + saim * 0.42, 0.05, 0.035, 8, "Steel_Dark"))

    ew_dish = join_objects(dish_parts, "EwDish")
    fix_outward_normals(ew_dish, weld_dist=0.0005)

    all_objs = [hull, ew_dish] + wheels
    # Normalize height/ground cleanly while preserving exact KamAZ 10.8m scale
    ab = world_aabb(all_objs)
    _scale_shift_objs(all_objs, dx=-(ab[0] + ab[1]) * 0.5, dy=-(ab[2] + ab[3]) * 0.5, dz=-ab[4])
    sh_y = -(ab[2] + ab[3]) * 0.5
    sh_z = -ab[4]

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(ew_dish, Vector((0.0, dy_p + sh_y, dz_p + sh_z)))
    parent_keep_world(ew_dish, hull)
    for wo in wheels:
        wb = world_aabb([wo])
        repivot_object(wo, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(wo, hull)

    cr = (
        "Derived from 'Pantsir-S1' by SanderWolf (SanderWolf_) "
        "(https://sketchfab.com/3d-models/3cb67b0bae10418190e7ce32142231e4, CC BY 4.0) KamAZ 8x8 "
        "truck cab, chassis & 8 wheels + original CC0 Blender 1RL257 Krasukha-4 armored EW shelter "
        "and rotating 3-dish parabolic jamming array (EwDish) for Aegis Protocol."
    )
    return finalize_and_export(
        "krasukha", "krasukha_hq.glb", "krasukha_lod1.glb", 0.43, cr, no_weld_lod1=True
    )


# ---------------------------------------------------------------------------
# Helper: clean 6x6 bonneted truck chassis from fuel_tanker_hq.glb (vinish.dev)
# ---------------------------------------------------------------------------
def _load_6x6_truck_base(paint_mat, target_len_y=9.0):
    objs = _import_donor_glb("assets/models/vehicles/fuel_tanker_hq.glb")
    base = objs[0]
    # Remove tall whip antenna (z > 2.66) and rear cylindrical fuel tank (y > -0.88 and z > 1.26)
    _delete_faces(base, lambda c, mn: c.z > 2.66 or (c.y > -0.88 and c.z > 1.26))
    _remap_materials(base, {"Paint_Olive": paint_mat})
    _ground_and_center([base], target_len_y=target_len_y)
    return base


# ---------------------------------------------------------------------------
# 4. Fajr-5 333 mm Heavy Rocket Artillery (Iran) -> fajr5
# ---------------------------------------------------------------------------
def build_fajr5():
    base = _load_6x6_truck_base("Paint_Sand", target_len_y=9.2)
    # After 9.2/8.35 = 1.10x scale: cab spans y=[-4.8..-0.95], rear chassis y=[-0.95..+4.40], deck z~1.34
    hull_extras = [
        # Heavy steel flatbed frame & side rails
        _box("F5Bed", -1.26, 1.26, -0.92, 4.42, 1.18, 1.42, "Steel_Dark", 0.02),
        # Armored hydraulic/fire-control equipment box behind cab
        _box("F5EquipBox", -1.22, 1.22, -0.88, 0.35, 1.40, 2.52, "Paint_Sand", 0.03),
        _box("F5EquipVent", -0.85, 0.85, -0.90, -0.84, 1.72, 2.28, "Steel_Dark", 0.01),
        # Side wheel mudguards / tool lockers
        _box("F5LockerL", -1.34, -1.04, 0.38, 1.55, 1.18, 1.66, "Paint_Drab", 0.02),
        _box("F5LockerR", 1.04, 1.34, 0.38, 1.55, 1.18, 1.66, "Paint_Drab", 0.02),
        # Rear hydraulic stabilizing jacks (stowed/ready)
        *_add_stabilizer_jacks("F5Jack", (-1.24, 1.24), 4.18, 1.38),
        # Rear launcher turntable base
        _cyl("F5BaseRing", (0.0, 2.68, 1.40), (0.0, 2.68, 1.68), 0.92, 0.86, 16, "Steel_Dark"),
    ]
    hull = join_objects([base] + hull_extras, "Hull")

    # Rotating rear azimuth mount (`Turret`) at y=2.68, z=1.66
    ty = 2.68
    tz = 1.66
    tur_parts = [
        _box("F5TurDeck", -0.95, 0.95, ty - 0.85, ty + 1.15, tz, tz + 0.34, "Paint_Drab", 0.03),
        _box("F5CheekL", -0.92, -0.68, ty + 0.25, ty + 1.12, tz + 0.32, tz + 1.18, "Steel_Dark", 0.02),
        _box("F5CheekR", 0.68, 0.92, ty + 0.25, ty + 1.12, tz + 0.32, tz + 1.18, "Steel_Dark", 0.02),
        # Twin hydraulic elevation actuators
        _cyl("F5HydL", (-0.72, ty - 0.45, tz + 0.32), (-0.72, ty - 0.92, tz + 1.62), 0.08, 0.065, 10, "Gun_Metal"),
        _cyl("F5HydR", (0.72, ty - 0.45, tz + 0.32), (0.72, ty - 0.92, tz + 1.62), 0.08, 0.065, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Iconic 4-tube 333 mm Fajr-5 Heavy Rocket Launcher (`Gun`), pivoted near rear y=3.38, z=2.56
    gpiv = Vector((0.0, ty + 0.70, tz + 0.90))
    gun_parts = [
        # Heavy steel open box-truss cradle surrounding the 4 giant 333 mm tubes
        _box("F5FrameBot", -0.82, 0.82, gpiv.y - 4.75, gpiv.y + 1.15, gpiv.z - 0.56, gpiv.z - 0.42, "Steel_Dark", 0.02),
        _box("F5FrameTop", -0.82, 0.82, gpiv.y - 4.75, gpiv.y + 1.15, gpiv.z + 0.48, gpiv.z + 0.60, "Paint_Drab", 0.02),
    ]
    # Structural clamp bulkheads along the 6.1 m rocket launcher cage
    for by in (-4.45, -2.60, -0.75, 0.95):
        gun_parts.append(
            _box(f"F5Rib_{by:.1f}", -0.86, 0.86, gpiv.y + by - 0.14, gpiv.y + by + 0.14, gpiv.z - 0.54, gpiv.z + 0.58, "Paint_Drab", 0.02)
        )
    # 4 HUGE thick 333 mm cylindrical Fajr-5 launch tubes (2x2 cluster, 6.2 m long, 0.44 m OD!)
    for sx in (-0.38, 0.38):
        for sz in (-0.18, 0.28):
            gun_parts.append(
                _cyl(f"F5Tube_{sx}_{sz}", (sx, gpiv.y - 4.95, gpiv.z + sz), (sx, gpiv.y + 1.25, gpiv.z + sz), 0.21, 0.21, 14, "Paint_Sand")
            )
            # Flanged front muzzle collar + dark bore + rear blast ring
            gun_parts.append(
                _cyl(f"F5Muz_{sx}_{sz}", (sx, gpiv.y - 5.02, gpiv.z + sz), (sx, gpiv.y - 4.86, gpiv.z + sz), 0.24, 0.24, 12, "Steel_Dark")
            )
            gun_parts.append(
                _cyl(f"F5BoreF_{sx}_{sz}", (sx, gpiv.y - 5.04, gpiv.z + sz), (sx, gpiv.y - 4.96, gpiv.z + sz), 0.175, 0.175, 10, "Bore")
            )
            gun_parts.append(
                _cyl(f"F5BoreR_{sx}_{sz}", (sx, gpiv.y + 1.20, gpiv.z + sz), (sx, gpiv.y + 1.28, gpiv.z + sz), 0.175, 0.175, 10, "Bore")
            )

    # Elevate massive 4-tube 333 mm pack +28 deg!
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=28.0)
    gun = join_objects(gun_parts, "Gun")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    ab = world_aabb([hull, turret, gun])
    dx, dy, dz = -(ab[0] + ab[1]) * 0.5, -(ab[2] + ab[3]) * 0.5, -ab[4]
    _scale_shift_objs([hull, turret, gun], dx=dx, dy=dy, dz=dz)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.05, gb[5] - 0.20), gun)

    cr = (
        "Derived from 'Military Fuel Tanker 6x6' by vinish.dev "
        "(https://vinish.dev/free-3d-models/military-trucks-and-4x4s, CC BY 4.0) 6x6 bonneted truck "
        "cab & chassis + original CC0 Blender 4-tube 333 mm Fajr-5 MLRS launcher frame, hydraulic "
        "elevation cradle and outriggers for Aegis Protocol."
    )
    return finalize_and_export("fajr5", "fajr5_turret_hq.glb", "fajr5_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 5. Fateh-110 Road-Mobile Ballistic Missile TEL (Iran) -> fateh110
# ---------------------------------------------------------------------------
def build_fateh110():
    # Rugged Iranian 6x6 bonneted TEL (darker khaki-drab cab so distinct from sand Fajr-5)
    base = _load_6x6_truck_base("Paint_Drab", target_len_y=9.8)
    hull_extras = [
        # Long heavy steel TEL bed frame
        _box("FtBed", -1.32, 1.32, -0.95, 4.78, 1.24, 1.50, "Steel_Dark", 0.02),
        # Iconic slanted armored blast deflector shield behind the cab
        _box("FtBlastWall", -1.28, 1.28, -0.98, -0.78, 1.48, 2.86, "Paint_Drab", 0.025),
        _box("FtCabRoofGuard", -1.16, 1.16, -2.55, -0.82, 2.86, 2.98, "Steel_Dark", 0.015),
        # Side telemetry / hydraulics cabinets along TEL chassis
        _box("FtSideCabL", -1.36, -0.92, -0.72, 1.25, 1.48, 2.16, "Paint_Sand", 0.025),
        _box("FtSideCabR", 0.92, 1.36, -0.72, 1.25, 1.48, 2.16, "Paint_Sand", 0.025),
        # 4 heavy TEL ground-stabilizing outrigger jacks
        *_add_stabilizer_jacks("FtJackF", (-1.38, 1.38), -0.45, 1.48),
        *_add_stabilizer_jacks("FtJackR", (-1.38, 1.38), 4.45, 1.48),
        # Heavy rear hinge cradle
        _box("FtRearHinge", -1.04, 1.04, 3.85, 4.72, 1.48, 2.02, "Steel_Dark", 0.03),
    ]
    hull = join_objects([base] + hull_extras, "Hull")

    # Rear TEL azimuth base (`Turret`) at y=3.75, z=1.96
    ty = 3.75
    tz = 1.96
    tur_parts = [
        _cyl("FtTurRing", (0.0, ty, tz - 0.12), (0.0, ty, tz + 0.16), 0.94, 0.88, 14, "Steel_Dark"),
        _box("FtTrunL", -0.82, -0.56, ty - 0.45, ty + 0.72, tz + 0.12, tz + 0.88, "Paint_Drab", 0.02),
        _box("FtTrunR", 0.56, 0.82, ty - 0.45, ty + 0.72, tz + 0.12, tz + 0.88, "Paint_Drab", 0.02),
        # Twin angled hydraulic erector pistons connecting cleanly to the launch rail underside
        _cyl("FtErectL", (-0.42, ty - 1.50, tz - 0.15), (-0.42, ty - 2.05, tz + 2.48), 0.095, 0.075, 10, "Gun_Metal"),
        _cyl("FtErectR", (0.42, ty - 1.50, tz - 0.15), (0.42, ty - 2.05, tz + 2.48), 0.095, 0.075, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Iconic exposed Fateh-110 SRBM on inclined steel lattice launch rail (`Gun`), elevated +44 deg!
    gpiv = Vector((0.0, ty + 0.35, tz + 0.65))
    gun_parts = [
        # Inclined heavy steel lattice launch rail (7.6 m long)
        _box("FtRailL", -0.52, -0.34, gpiv.y - 7.10, gpiv.y + 0.55, gpiv.z - 0.24, gpiv.z - 0.02, "Steel_Dark", 0.015),
        _box("FtRailR", 0.34, 0.52, gpiv.y - 7.10, gpiv.y + 0.55, gpiv.z - 0.24, gpiv.z - 0.02, "Steel_Dark", 0.015),
        # Rear jet blast deflector plate at base of rail
        _box("FtBlastDef", -0.64, 0.64, gpiv.y + 0.45, gpiv.y + 0.62, gpiv.z - 0.36, gpiv.z + 0.64, "Steel_Dark", 0.02),
    ]
    # Rail cross-ties & missile cradle clamps
    for ry in (-6.4, -4.8, -3.2, -1.6, 0.0):
        gun_parts.append(
            _box(f"FtTie_{ry:.1f}", -0.52, 0.52, gpiv.y + ry - 0.12, gpiv.y + ry + 0.12, gpiv.z - 0.24, gpiv.z - 0.06, "Paint_Drab", 0.01)
        )
    # Huge exposed Fateh-110 SRBM (~8.5 m long, 0.64 m diameter, Rocket_White + Paint_Drab nose + Band_Yellow!)
    mz = gpiv.z + 0.38
    gun_parts.extend([
        # Exhaust nozzle & rear skirt
        _cyl("FtNozzle", (0.0, gpiv.y + 0.20, mz), (0.0, gpiv.y + 0.44, mz), 0.22, 0.29, 14, "Gun_Metal"),
        _cyl("FtNozBore", (0.0, gpiv.y + 0.42, mz), (0.0, gpiv.y + 0.47, mz), 0.20, 0.20, 10, "Bore"),
        # Main white solid-propellant rocket motor stage
        _cyl("FtBodyMain", (0.0, gpiv.y - 5.45, mz), (0.0, gpiv.y + 0.22, mz), 0.33, 0.33, 18, "Rocket_White"),
        # Tactical yellow warhead separation band (pops brilliantly at 40 m!)
        _cyl("FtBand", (0.0, gpiv.y - 5.82, mz), (0.0, gpiv.y - 5.44, mz), 0.335, 0.335, 16, "Band_Yellow"),
        # Tapered reentry warhead nose cone (Paint_Drab + dark nose tip)
        _cyl("FtNose1", (0.0, gpiv.y - 7.15, mz), (0.0, gpiv.y - 5.80, mz), 0.16, 0.33, 16, "Paint_Drab"),
        _cyl("FtNoseTip", (0.0, gpiv.y - 7.85, mz), (0.0, gpiv.y - 7.14, mz), 0.025, 0.16, 14, "Steel_Dark"),
        # 4 prominent cruciform Fateh-110 swept delta tail fins!
        _xform_box("FtTailFinH", (1.68, 0.92, 0.06), Matrix.Translation((0.0, gpiv.y - 0.42, mz)), "Paint_Drab", 0.01),
        _xform_box("FtTailFinV", (0.06, 0.92, 1.68), Matrix.Translation((0.0, gpiv.y - 0.42, mz)), "Paint_Drab", 0.01),
        # 4 smaller cruciform mid-forward guidance canards (signature Fateh-110 feature!)
        _xform_box("FtCanardH", (1.06, 0.46, 0.045), Matrix.Translation((0.0, gpiv.y - 5.20, mz)), "Steel_Dark", 0.008),
        _xform_box("FtCanardV", (0.045, 0.46, 1.06), Matrix.Translation((0.0, gpiv.y - 5.20, mz)), "Steel_Dark", 0.008),
    ])

    _rotate_objs_about(gun_parts, gpiv, pitch_deg=44.0)
    gun = join_objects(gun_parts, "Gun")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    ab = world_aabb([hull, turret, gun])
    dx, dy, dz = -(ab[0] + ab[1]) * 0.5, -(ab[2] + ab[3]) * 0.5, -ab[4]
    _scale_shift_objs([hull, turret, gun], dx=dx, dy=dy, dz=dz)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.05, gb[5] + 0.04), gun)

    cr = (
        "Derived from 'Military Fuel Tanker 6x6' by vinish.dev "
        "(https://vinish.dev/free-3d-models/military-trucks-and-4x4s, CC BY 4.0) 6x6 truck cab & "
        "chassis + original CC0 Blender Fateh-110 TEL lattice erector rail, blast shield, "
        "stabilizer outriggers and finned Fateh-110 SRBM for Aegis Protocol."
    )
    return finalize_and_export("fateh110", "fateh110_turret_hq.glb", "fateh110_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 6. Bavar-373 Strategic SAM Battery (Iran, Building/TEL) -> bavar373
# ---------------------------------------------------------------------------
def build_bavar373():
    # Donor: clean 8x8 heavy strategic TEL hull from S-400 (Chenzoss, CC BY 4.0)
    objs = _import_donor_glb("assets/models/vehicles/s400_turret_hq.glb", keep_names={"Hull"})
    base = objs[0]
    # Re-paint Russian olive -> Iranian desert sand/tan so Bavar-373 reads distinct immediately!
    _remap_materials(base, {"Paint_Olive": "Paint_Sand"})
    _ground_and_center([base], target_len_y=12.6)
    # Hull spans x=[-1.50, 1.50], y=[-6.30, 6.30], flat rear deck z=1.73, cab y=[-6.3..-4.3]

    hull_extras = [
        # Iranian Bavar-373 armored front cab brow & heavy bumper guard
        _box("BvCabBrow", -1.48, 1.48, -6.28, -5.82, 2.86, 3.06, "Paint_Tan", 0.025),
        _box("BvBumper", -1.56, 1.56, -6.42, -6.12, 0.78, 1.24, "Steel_Dark", 0.03),
        # Mid-hull Iranian Bavar-373 electronics/generator shelter cladding (tan + drab contrast)
        _box("BvMidBox", -1.48, 1.48, -2.55, 0.15, 1.72, 3.22, "Paint_Drab", 0.04),
        _box("BvMidVentL", -1.52, -1.46, -2.20, -0.30, 2.15, 2.90, "Steel_Dark", 0.015),
        _box("BvMidVentR", 1.46, 1.52, -2.20, -0.30, 2.15, 2.90, "Steel_Dark", 0.015),
        # Flat armored rear launcher bed & blast deflection apron
        _box("BvRearDeck", -1.48, 1.48, 0.15, 6.26, 1.66, 1.92, "Steel_Dark", 0.02),
        # 4 heavy deployed battery ground-stabilizing hydraulic jacks
        *_add_stabilizer_jacks("BvJackM", (-1.64, 1.64), 0.35, 1.78),
        *_add_stabilizer_jacks("BvJackR", (-1.64, 1.64), 5.45, 1.95),
    ]
    hull = join_objects([base] + hull_extras, "Hull")

    # Rear vertical-launch pedestal (`Turret`) at y=4.65, z=1.90
    ty = 4.65
    tz = 1.90
    tur_parts = [
        _box("BvTurBase", -1.36, 1.36, ty - 0.95, ty + 1.45, tz, tz + 0.44, "Steel_Dark", 0.03),
        _box("BvHingeL", -1.32, -1.04, ty + 0.35, ty + 1.38, tz + 0.38, tz + 1.18, "Paint_Sand", 0.025),
        _box("BvHingeR", 1.04, 1.32, ty + 0.35, ty + 1.38, tz + 0.38, tz + 1.18, "Paint_Sand", 0.025),
        # Twin heavy hydraulic erector cylinders propping up the 4 square canisters
        _cyl("BvHydL", (-1.12, ty - 2.25, 1.90), (-1.12, ty - 0.72, tz + 2.72), 0.13, 0.10, 10, "Gun_Metal"),
        _cyl("BvHydR", (1.12, ty - 2.25, 1.90), (1.12, ty - 0.72, tz + 2.72), 0.13, 0.10, 10, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Defining Bavar-373 signature: 4 MASSIVE SQUARE/RECTANGULAR Sayyad-4B launch canister boxes!
    # (2x2 cluster of thick ribbed square boxes erected at +75 deg — completely distinct from round S-400 tubes!)
    gpiv = Vector((0.0, ty + 0.75, tz + 0.85))
    gun_parts = [
        # Heavy lower base steel frame uniting the 4 square boxes
        _box("BvCradle", -1.24, 1.24, gpiv.y - 2.65, gpiv.y + 0.55, gpiv.z - 0.25, gpiv.z + 0.05, "Steel_Dark", 0.02),
    ]
    # Build 4 square canisters along -Y (length 6.4 m) BEFORE rotating +75 deg to near-vertical!
    for ix, sx in enumerate((-0.58, 0.58)):
        for iz, sz in enumerate((0.52, 1.62)):
            # Square cross-section 0.94 x 0.94 m, length 6.50 m
            gun_parts.append(
                _box(
                    f"BvBox_{ix}_{iz}",
                    sx - 0.47, sx + 0.47,
                    gpiv.y - 6.05, gpiv.y + 0.45,
                    gpiv.z + sz - 0.47, gpiv.z + sz + 0.47,
                    "Paint_Sand",
                    bevel=0.04,
                )
            )
            # 4 structural external reinforcement collar bands per square canister
            for by in (-5.35, -3.55, -1.75, 0.05):
                gun_parts.append(
                    _box(
                        f"BvRib_{ix}_{iz}_{by:.1f}",
                        sx - 0.51, sx + 0.51,
                        gpiv.y + by - 0.14, gpiv.y + by + 0.14,
                        gpiv.z + sz - 0.51, gpiv.z + sz + 0.51,
                        "Paint_Drab",
                        bevel=0.02,
                    )
                )
            # Beveled square top blowout cover cap + rear hot-launch exhaust vent
            gun_parts.append(
                _box(
                    f"BvCap_{ix}_{iz}",
                    sx - 0.43, sx + 0.43,
                    gpiv.y - 6.24, gpiv.y - 6.02,
                    gpiv.z + sz - 0.43, gpiv.z + sz + 0.43,
                    "Steel_Dark",
                    bevel=0.04,
                )
            )
            gun_parts.append(
                _box(
                    f"BvVent_{ix}_{iz}",
                    sx - 0.36, sx + 0.36,
                    gpiv.y + 0.43, gpiv.y + 0.56,
                    gpiv.z + sz - 0.36, gpiv.z + sz + 0.36,
                    "Bore",
                )
            )

    # Erect to +75 deg near-vertical Bavar-373 hot-launch posture!
    _rotate_objs_about(gun_parts, gpiv, pitch_deg=75.0)
    gun = join_objects(gun_parts, "Gun")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
    ab = world_aabb([hull, turret, gun])
    dx, dy, dz = -(ab[0] + ab[1]) * 0.5, -(ab[2] + ab[3]) * 0.5, -ab[4]
    _scale_shift_objs([hull, turret, gun], dx=dx, dy=dy, dz=dz)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, (gb[2] + gb[3]) * 0.5, gb[5] + 0.08), gun)

    cr = (
        "Derived from 'S-400 Triumf missile launcher truck' by Chenzoss "
        "(https://sketchfab.com/3d-models/s-400-triumf-missile-launcher-truck-c2631f0da36b49cda7d7f849b373283f, CC BY 4.0) 8x8 TEL "
        "chassis re-painted in Iranian desert sand + original CC0 Blender Bavar-373 mid-hull "
        "electronics shelter, deployed outriggers and 4 near-vertical square Sayyad-4B launch "
        "canister boxes for Aegis Protocol."
    )
    return finalize_and_export("bavar373", "bavar373_turret_hq.glb", "bavar373_turret_lod1.glb", 0.43, cr)


# ---------------------------------------------------------------------------
# 7. Kowsar / HM-20 122 mm Light MLRS (Iran) -> kowsar_mlrs
# ---------------------------------------------------------------------------
def build_kowsar_mlrs():
    # Donor: compact 4x4 tactical truck from cargo_truck_hq.glb (vinish.dev, CC BY 4.0)
    objs = _import_donor_glb("assets/models/vehicles/cargo_truck_hq.glb")
    base = objs[0]
    # Remove canvas cover, whip antenna (z > 2.56) and upper cargo hoops behind cab (y > -0.25, z > 1.24)
    _delete_faces(
        base,
        lambda c, mn: mn == "Canvas" or c.z > 2.56 or (c.y > -0.25 and c.z > 1.24),
    )
    # Paint dark Iranian olive-green so it contrasts clearly with sand Fajr-5 & tan US HIMARS
    _remap_materials(base, {"Paint_Drab": "Paint_Olive"})
    _ground_and_center([base], target_len_y=7.20)
    # Scaled 7.20/6.59 = 1.09x: cab y=[-3.8..-0.35], rear bed y=[-0.35..+3.40], deck z~1.34

    hull_extras = [
        # Flat steel rear launcher deck & cab back blast screen
        _box("KmBed", -1.24, 1.24, -0.35, 3.36, 1.18, 1.38, "Steel_Dark", 0.02),
        _box("KmBlastScreen", -1.16, 1.16, -0.44, -0.28, 1.36, 2.58, "Paint_Olive", 0.02),
        # Side reload rocket stowage boxes
        _box("KmSideBoxL", -1.28, -0.92, -0.20, 1.25, 1.36, 1.78, "Paint_Drab", 0.02),
        _box("KmSideBoxR", 0.92, 1.28, -0.20, 1.25, 1.36, 1.78, "Paint_Drab", 0.02),
        *_add_stabilizer_jacks("KmJack", (-1.18, 1.18), 3.12, 1.32),
        _cyl("KmBaseRing", (0.0, 1.78, 1.36), (0.0, 1.78, 1.62), 0.78, 0.72, 14, "Steel_Dark"),
    ]
    hull = join_objects([base] + hull_extras, "Hull")

    # Rotating rear launcher pedestal (`Turret`) at y=1.78, z=1.60
    ty = 1.78
    tz = 1.60
    tur_parts = [
        _box("KmTurBase", -0.86, 0.86, ty - 0.65, ty + 0.78, tz, tz + 0.30, "Paint_Olive", 0.025),
        _box("KmCheekL", -0.82, -0.60, ty - 0.15, ty + 0.65, tz + 0.28, tz + 0.92, "Steel_Dark", 0.02),
        _box("KmCheekR", 0.60, 0.82, ty - 0.15, ty + 0.65, tz + 0.28, tz + 0.92, "Steel_Dark", 0.02),
        _cyl("KmElevL", (-0.64, ty - 0.55, tz + 0.28), (-0.64, ty - 0.82, tz + 1.18), 0.06, 0.05, 8, "Gun_Metal"),
        _cyl("KmElevR", (0.64, ty - 0.55, tz + 0.28), (0.64, ty - 0.82, tz + 1.18), 0.06, 0.05, 8, "Gun_Metal"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Wide 40-tube (4 rows x 10 cols) 122 mm Grad/Hadid/Kowsar rocket bundle (`Gun`), elevated +24 deg!
    gpiv = Vector((0.0, ty + 0.22, tz + 0.72))
    gun_parts = [
        # Wide rectangular honeycomb outer rack (2.06 m wide x 3.25 m long x 0.88 m tall)
        _box("KmPackShell", -1.03, 1.03, gpiv.y - 2.15, gpiv.y + 1.12, gpiv.z - 0.16, gpiv.z + 0.72, "Paint_Drab", 0.03),
        # Front & rear heavy framing collars
        _box("KmCollarF", -1.07, 1.07, gpiv.y - 2.18, gpiv.y - 1.98, gpiv.z - 0.20, gpiv.z + 0.76, "Steel_Dark", 0.02),
        _box("KmCollarM", -1.07, 1.07, gpiv.y - 0.62, gpiv.y - 0.42, gpiv.z - 0.20, gpiv.z + 0.76, "Paint_Olive", 0.02),
        _box("KmCollarR", -1.07, 1.07, gpiv.y + 0.96, gpiv.y + 1.15, gpiv.z - 0.20, gpiv.z + 0.76, "Steel_Dark", 0.02),
        # Front/rear dark recessed honeycomb faceplate + 40 individual 122 mm tube muzzle rings!
        _box("KmFaceF", -0.98, 0.98, gpiv.y - 2.20, gpiv.y - 2.14, gpiv.z - 0.12, gpiv.z + 0.68, "Bore"),
        _box("KmFaceR", -0.98, 0.98, gpiv.y + 1.11, gpiv.y + 1.17, gpiv.z - 0.12, gpiv.z + 0.68, "Bore"),
    ]
    # 4 rows x 10 columns of crisp 122 mm protruding tube collars (8-seg cylinders -> ~320 tris total!)
    for row in range(4):
        tz_r = gpiv.z - 0.02 + row * 0.20
        for col in range(10):
            tx_c = -0.88 + col * 0.195
            gun_parts.append(
                _cyl(f"KmT_{row}_{col}", (tx_c, gpiv.y - 2.28, tz_r), (tx_c, gpiv.y - 2.14, tz_r), 0.072, 0.072, 8, "Gun_Metal")
            )
            gun_parts.append(
                _cyl(f"KmB_{row}_{col}", (tx_c, gpiv.y - 2.30, tz_r), (tx_c, gpiv.y - 2.24, tz_r), 0.054, 0.054, 6, "Bore")
            )

    _rotate_objs_about(gun_parts, gpiv, pitch_deg=24.0)
    gun = join_objects(gun_parts, "Gun")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0004)
    ab = world_aabb([hull, turret, gun])
    dx, dy, dz = -(ab[0] + ab[1]) * 0.5, -(ab[2] + ab[3]) * 0.5, -ab[4]
    _scale_shift_objs([hull, turret, gun], dx=dx, dy=dy, dz=dz)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.04, gb[5] - 0.15), gun)

    cr = (
        "Derived from 'Covered Cargo Truck 4x4' by vinish.dev "
        "(https://vinish.dev/free-3d-models/military-trucks-and-4x4s, CC BY 4.0) 4x4 tactical truck "
        "cab & chassis + original CC0 Blender 40-tube (4x10) 122 mm Kowsar / HM-20 rocket launcher "
        "pack and rear turntable for Aegis Protocol."
    )
    return finalize_and_export(
        "kowsar_mlrs", "kowsar_mlrs_turret_hq.glb", "kowsar_mlrs_turret_lod1.glb", 0.43, cr
    )


# ---------------------------------------------------------------------------
# 8. Sayyad Tactical SAM / 3rd Khordad TELAR (Iran) -> sayyad_sam
# ---------------------------------------------------------------------------
def build_sayyad_sam():
    # Donor: 6x6 wheeled armored carrier from apc_wheeled_hq.glb (vinish.dev, CC BY 4.0)
    objs = _import_donor_glb("assets/models/vehicles/apc_wheeled_hq.glb")
    base = objs[0]
    # Strip small roof MG turret and tall whip antenna (everything above hull roof z > 2.22)
    _delete_faces(base, lambda c, mn: c.z > 2.22)
    # Paint Iranian tactical grey-green so Sayyad TELAR contrasts with sand Bavar-373 and olive S-400
    _remap_materials(base, {"Paint_Sand": "Paint_GreyGreen"})
    _ground_and_center([base], target_len_y=8.40)
    # Scaled 8.40/7.85 = 1.07x: hull x=[-1.56, 1.56], y=[-4.20, 4.20], roof z~2.36

    hull_extras = [
        # Solid armored roof cap & TELAR electronics fairing behind forward driver cab
        _box("SyRoofCap", -1.26, 1.26, -1.65, 3.55, 2.22, 2.40, "Paint_GreyGreen", 0.025),
        _box("SyAuxGen", -1.12, 1.12, -1.60, -0.35, 2.38, 2.74, "Steel_Dark", 0.03),
        # Rotating turret collar on mid-rear roof (y=+1.25, z=2.38)
        _cyl("SyTurCollar", (0.0, 1.25, 2.36), (0.0, 1.25, 2.64), 1.08, 1.02, 16, "Steel_Dark"),
    ]
    hull = join_objects([base] + hull_extras, "Hull")

    # Rotating 3rd Khordad / Khordad-15 TELAR Turret (`Turret`):
    # Iconic large slanted front phased-array engagement radar + armored pedestal!
    ty = 1.25
    tz = 2.62
    tur_parts = [
        _box("SyTurBase", -1.16, 1.16, ty - 1.15, ty + 1.35, tz, tz + 0.54, "Paint_GreyGreen", 0.03),
        # Armored central radar equipment housing
        _box("SyRadarHouse", -0.62, 0.62, ty - 1.10, ty + 0.45, tz + 0.50, tz + 1.38, "Paint_GreyGreen", 0.03),
        # Iconic slanted phased-array engagement radar panel (3rd Khordad signature!)
        _xform_box(
            "SyPhasedFrame",
            (1.68, 0.24, 1.24),
            Matrix.Translation((0.0, ty - 1.18, tz + 1.32)) @ Matrix.Rotation(math.radians(-26.0), 4, "X"),
            "Paint_GreyGreen",
            bevel=0.03,
        ),
        _xform_box(
            "SyPhasedFace",
            (1.48, 0.06, 1.06),
            Matrix.Translation((0.0, ty - 1.30, tz + 1.37)) @ Matrix.Rotation(math.radians(-26.0), 4, "X"),
            "Radar",
            bevel=0.01,
        ),
        # Side canister support trunnion pedestals
        _box("SyTrunL", -1.18, -0.82, ty + 0.15, ty + 1.25, tz + 0.48, tz + 1.16, "Steel_Dark", 0.02),
        _box("SyTrunR", 0.82, 1.18, ty + 0.15, ty + 1.25, tz + 0.48, tz + 1.16, "Steel_Dark", 0.02),
        # Top acquisition radar pedestal post (supports spinning AaRadarBar!)
        _cyl("SyBarPost", (0.0, ty - 0.35, tz + 1.36), (0.0, ty - 0.35, tz + 1.88), 0.12, 0.10, 10, "Steel_Dark"),
    ]
    turret = join_objects(tur_parts, "Turret")

    # Spinning top acquisition/IFF radar bar (`AaRadarBar` — auto-rotated by EntityView!)
    bar_c = Vector((0.0, ty - 0.35, tz + 2.02))
    bar_parts = [
        _box("SyBarMain", -0.78, 0.78, bar_c.y - 0.14, bar_c.y + 0.14, bar_c.z - 0.14, bar_c.z + 0.16, "Radar", 0.02),
        _box("SyBarBack", -0.68, 0.68, bar_c.y + 0.10, bar_c.y + 0.22, bar_c.z - 0.12, bar_c.z + 0.14, "Paint_GreyGreen", 0.015),
    ]
    radar_bar = join_objects(bar_parts, "AaRadarBar")

    # 4 Elevated Rectangular Sayyad-3 SAM Canisters (`Gun`), 2 left + 2 right, tilted +38 deg!
    gpiv = Vector((0.0, ty + 0.75, tz + 0.96))
    gun_parts = [
        _cyl("SyCrossAxle", (-1.38, gpiv.y, gpiv.z), (1.38, gpiv.y, gpiv.z), 0.11, 0.11, 10, "Steel_Dark"),
    ]
    # 2 canisters flanking left, 2 flanking right (stacked or staggered 2x2 pair per side -> 4 total)
    for side in (-1.0, 1.0):
        for dz_i, dz in enumerate((0.18, 0.76)):
            px = side * 1.16
            # Rectangular beveled Sayyad-3 canister box (0.50 W x 4.45 L x 0.48 H)
            gun_parts.append(
                _box(
                    f"SyPod_{side}_{dz_i}",
                    px - 0.25, px + 0.25,
                    gpiv.y - 3.35, gpiv.y + 1.10,
                    gpiv.z + dz - 0.24, gpiv.z + dz + 0.24,
                    "Paint_Sand",
                    bevel=0.03,
                )
            )
            # Clamp bands + front nose cap + rear dark blast cover
            for by in (-2.75, -1.10, 0.55):
                gun_parts.append(
                    _box(
                        f"SyBand_{side}_{dz_i}_{by:.1f}",
                        px - 0.28, px + 0.28,
                        gpiv.y + by - 0.10, gpiv.y + by + 0.10,
                        gpiv.z + dz - 0.27, gpiv.z + dz + 0.27,
                        "Paint_Drab",
                        bevel=0.015,
                    )
                )
            gun_parts.append(
                _box(
                    f"SyCapF_{side}_{dz_i}",
                    px - 0.22, px + 0.22,
                    gpiv.y - 3.46, gpiv.y - 3.33,
                    gpiv.z + dz - 0.21, gpiv.z + dz + 0.21,
                    "Steel_Dark",
                    bevel=0.025,
                )
            )
            gun_parts.append(
                _box(
                    f"SyCapR_{side}_{dz_i}",
                    px - 0.20, px + 0.20,
                    gpiv.y + 1.08, gpiv.y + 1.16,
                    gpiv.z + dz - 0.19, gpiv.z + dz + 0.19,
                    "Bore",
                )
            )

    _rotate_objs_about(gun_parts, gpiv, pitch_deg=38.0)
    gun = join_objects(gun_parts, "Gun")

    all_objs = [hull, turret, gun, radar_bar]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
    ab = world_aabb(all_objs)
    dx, dy, dz = -(ab[0] + ab[1]) * 0.5, -(ab[2] + ab[3]) * 0.5, -ab[4]
    _scale_shift_objs(all_objs, dx=dx, dy=dy, dz=dz)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, ty + dy, tz + dz)))
    repivot_object(gun, gpiv + Vector((dx, dy, dz)))
    repivot_object(radar_bar, bar_c + Vector((dx, dy, dz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    parent_keep_world(radar_bar, turret)
    gb = world_aabb([gun])
    add_empty("Muzzle", (0.0, gb[2] - 0.05, gb[5] - 0.20), gun)

    cr = (
        "Derived from '6x6 Armored Personnel Carrier' by vinish.dev "
        "(https://vinish.dev/free-3d-models/armored-vehicles, CC BY 4.0) 6x6 armored wheeled hull + "
        "original CC0 Blender Sayyad / Khordad-15 TELAR turret, slanted phased-array radar, "
        "spinning AaRadarBar and 4 elevated Sayyad-3 SAM canisters for Aegis Protocol."
    )
    return finalize_and_export(
        "sayyad_sam", "sayyad_sam_turret_hq.glb", "sayyad_sam_turret_lod1.glb", 0.43, cr
    )


BUILDERS = {
    "avenger": build_avenger,
    "malka": build_malka,
    "krasukha": build_krasukha,
    "fajr5": build_fajr5,
    "fateh110": build_fateh110,
    "bavar373": build_bavar373,
    "kowsar_mlrs": build_kowsar_mlrs,
    "sayyad_sam": build_sayyad_sam,
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    only = None
    for i, a in enumerate(argv):
        if a == "--only" and i + 1 < len(argv):
            only = {x.strip() for x in argv[i + 1].split(",") if x.strip()}
    results = {}
    for role, fn in BUILDERS.items():
        if only is not None and role not in only:
            continue
        print(f"\n================ BUILDING {role} ================")
        results[role] = fn()
    META_OUT.parent.mkdir(parents=True, exist_ok=True)
    if META_OUT.exists() and only is not None:
        prev = json.loads(META_OUT.read_text(encoding="utf-8"))
        prev.update(results)
        results = prev
    META_OUT.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print("\n=== SUMMARY ===")
    for role, r in results.items():
        print(
            f"  {role:14s} HQ={r['tris_hq']:5d} LOD1={r['tris_lod1']:5d} "
            f"({r['lod1_pct']:4.1f}%) size_m={r['size_m']}"
        )


if __name__ == "__main__":
    main()
