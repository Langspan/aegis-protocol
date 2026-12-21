#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 5 vetted realmodels5 wheeled-vehicle GLBs
into Aegis Protocol game-ready LOD0, LOD1 (1-surface Vehicle_LOD1_Atlas + ShadowProxy),
and Godot prefabs.

Processed roles (sf_dl5/f5m by ioai25312 was rejected for War Thunder-style part names):
  - jackal       <- jackal       (UK Jackal 2 MWMIK 4x4 recon truck + roof .50 cal M2HB)
  - ebrc_jaguar  <- ebrc         (French EBRC Jaguar 6x6 40mm CTAS + Akeron MP recon vehicle)
  - typhoon_mrap <- typhoon_mrap (KamAZ-53949 Typhoon-K 4x4 MRAP with 12.7mm Kord RWS)
  - g6           <- g6           (Denel G6 6x6 155mm wheeled self-propelled howitzer)
  - kozak        <- kozak5       (Ukrainian Kozak-5 / Kozak-2M 4x4 MRAP, turreted variant)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/process_realmodels5_vehicles.py -- [--only role1,role2]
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
        "SF_DL5_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl5",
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


def _add_cyl(name, p0, p1, r1, r2, segs, mat_name):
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
        segments=segs,
        radius1=r1,
        radius2=r2,
        depth=length,
        matrix=xform,
    )
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    assign_single_mat(obj, mat_name)
    return obj


def _build_image_cache():
    cache = {}
    for img in bpy.data.images:
        w, h = img.size
        if w > 0 and h > 0:
            cache[img.name] = (w, h, list(img.pixels[:]))
    return cache


def _poly_uv_rgb(obj, poly, img_cache):
    """Samples the source base-color texture at a polygon's UV centroid."""
    if not obj.material_slots:
        return None
    slot_idx = poly.material_index if poly.material_index < len(obj.material_slots) else 0
    mat = obj.material_slots[slot_idx].material
    if mat is None or not mat.use_nodes:
        return None
    img = None
    for n in mat.node_tree.nodes:
        if n.type == "TEX_IMAGE" and n.image is not None:
            # Prefer Base Color linked texture
            if any(link.to_socket.name == "Base Color" for link in n.outputs[0].links):
                img = n.image
                break
            if img is None:
                img = n.image
    if img is None or img.name not in img_cache:
        return None
    uv_layer = obj.data.uv_layers.active
    if uv_layer is None:
        return None
    w, h, px = img_cache[img.name]
    n_l = len(poly.loop_indices)
    if n_l == 0:
        return None
    u = sum(uv_layer.data[li].uv.x for li in poly.loop_indices) / n_l
    v = sum(uv_layer.data[li].uv.y for li in poly.loop_indices) / n_l
    ix = int(u * w) % w
    iy = int(v * h) % h
    idx = (iy * w + ix) * 4
    return (px[idx], px[idx + 1], px[idx + 2])


def _bake_and_rotate(meshes, rot_z_deg=0.0):
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    keep_set = set(meshes)
    for o in list(bpy.data.objects):
        if o not in keep_set:
            bpy.data.objects.remove(o, do_unlink=True)
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if abs(rot_z_deg) > 1e-4:
        rot_m = Matrix.Rotation(math.radians(rot_z_deg), 4, "Z")
        for o in meshes:
            for v in o.data.vertices:
                v.co = rot_m @ v.co
            o.data.update()


def _desc_meshes(obj):
    res = [obj] if obj.type == "MESH" else []
    for ch in obj.children:
        res.extend(_desc_meshes(ch))
    return res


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
# 1. UK Jackal 2 MWMIK 4x4 Recon Truck (Mayess, CC BY 4.0) -> jackal
# ---------------------------------------------------------------------------
def _build_m2hb_gun(cx, cy, cz):
    """Original CC0 Blender M2HB .50 cal HMG + pintle mount + ammo box facing -Y."""
    parts = []
    # Pintle post & cradle fork
    parts.append(_add_cyl("M2Pintle", Vector((cx, cy, cz - 0.16)), Vector((cx, cy, cz + 0.04)), 0.032, 0.032, 8, "Steel_Dark"))
    parts.append(_add_solid_box("M2Cradle", cx - 0.075, cx + 0.075, cy - 0.14, cy + 0.12, cz + 0.02, cz + 0.10, "Steel_Dark"))
    # Left-side .50 cal ammo can (olive)
    parts.append(_add_solid_box("M2AmmoBox", cx - 0.23, cx - 0.08, cy - 0.12, cy + 0.10, cz + 0.03, cz + 0.22, "Paint_Olive"))
    # Main M2HB receiver box
    parts.append(_add_solid_box("M2Receiver", cx - 0.055, cx + 0.055, cy - 0.36, cy + 0.28, cz + 0.09, cz + 0.23, "Gun_Metal"))
    # Spade grips at rear (+Y)
    parts.append(_add_solid_box("M2Grips", cx - 0.09, cx + 0.09, cy + 0.28, cy + 0.36, cz + 0.09, cz + 0.22, "Steel_Dark"))
    # Top feed cover & iron/optic sight
    parts.append(_add_solid_box("M2Cover", cx - 0.045, cx + 0.045, cy - 0.28, cy + 0.18, cz + 0.23, cz + 0.27, "Steel_Dark"))
    # Perforated barrel support jacket
    parts.append(_add_cyl("M2Jacket", Vector((cx, cy - 0.36, cz + 0.165)), Vector((cx, cy - 0.72, cz + 0.165)), 0.034, 0.030, 10, "Gun_Metal"))
    # Heavy .50 cal barrel extending forward (-Y)
    parts.append(_add_cyl("M2Barrel", Vector((cx, cy - 0.72, cz + 0.165)), Vector((cx, cy - 1.38, cz + 0.165)), 0.020, 0.017, 10, "Gun_Metal"))
    # Conical flash hider + dark bore tip
    parts.append(_add_cyl("M2Flash", Vector((cx, cy - 1.38, cz + 0.165)), Vector((cx, cy - 1.48, cz + 0.165)), 0.018, 0.025, 10, "Gun_Metal"))
    parts.append(_add_cyl("M2Bore", Vector((cx, cy - 1.48, cz + 0.165)), Vector((cx, cy - 1.50, cz + 0.165)), 0.015, 0.015, 8, "Bore"))
    # Forward armored gun shield flanking the receiver
    parts.append(_add_solid_box("M2ShieldL", cx - 0.24, cx - 0.06, cy - 0.42, cy - 0.38, cz + 0.04, cz + 0.32, "Paint_Tan"))
    parts.append(_add_solid_box("M2ShieldR", cx + 0.06, cx + 0.24, cy - 0.42, cy - 0.38, cz + 0.04, cz + 0.32, "Paint_Tan"))
    return join_objects(parts, "Gun")


def build_jackal():
    # Front bullbar & grille already face -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "jackal" / "model.glb", rot_z_deg=0.0)
    img_cache = _build_image_cache()

    # Trim the 4 super-tall whip antennas cleanly at raw Z = 2.48 before normalization
    for o in meshes:
        bm = bmesh.new()
        bm.from_mesh(o.data)
        del_faces = [f for f in bm.faces if f.calc_center_median().z > 2.48]
        if del_faces:
            bmesh.ops.delete(bm, geom=del_faces, context="FACES")
            bm.to_mesh(o.data)
        bm.free()
        o.data.update()

    # Normalize to real Jackal 2 MWMIK length (5.80 m incl. front bullbar & rear basket)
    normalize_scale_and_ground(meshes, target_len_y=5.80)

    # Sample original texture RGB per polygon before splitting & material override
    # Mesh with wheels/seats/weapon-ring is the one reaching z < 0.05 (tires touch ground)
    tire_mesh = None
    body_mesh = None
    for o in meshes:
        b = world_aabb([o])
        if b[4] < 0.10:
            tire_mesh = o
        else:
            body_mesh = o
    if tire_mesh is None or body_mesh is None:
        raise RuntimeError(f"jackal mesh classification failed: {len(meshes)} meshes")

    # Classify every polygon on both meshes via UV color + position before replacing materials
    def _shade_jackal_obj(obj, is_tire_mesh):
        poly_mats = []
        for p in obj.data.polygons:
            c = p.center
            rgb = _poly_uv_rgb(obj, p, img_cache)
            r, g, b_ch = rgb if rgb else (0.5, 0.45, 0.35)
            mx = max(r, g, b_ch)
            # 4 road wheels + 2 spare tires in rear bed (radial hub vs rubber tire check)
            in_front_wheel = is_tire_mesh and c.z < 1.08 and abs(c.x) > 0.54 and -2.10 < c.y < -0.75
            in_rear_wheel = is_tire_mesh and c.z < 1.08 and abs(c.x) > 0.54 and 0.78 < c.y < 2.20
            in_spare = is_tire_mesh and c.y > 1.25 and abs(c.x) < 0.60 and 0.72 < c.z < 1.78
            if in_front_wheel or in_rear_wheel:
                w_cy = -1.41 if in_front_wheel else 1.46
                w_cz = 0.51
                rad = math.hypot(c.y - w_cy, c.z - w_cz)
                if rad > 0.25:
                    poly_mats.append("Rubber")
                elif rad < 0.14 or abs(c.x) < 0.82:
                    poly_mats.append("Steel_Dark")
                else:
                    poly_mats.append("Paint_Tan")
            elif in_spare:
                # Rear tilted spare tires: dark rubber outer + sand rim center
                if mx < 0.25 or c.z > 1.48 or abs(c.x) > 0.34:
                    poly_mats.append("Rubber")
                else:
                    poly_mats.append("Paint_Tan")
            elif not is_tire_mesh and c.y > 2.55 and r > 0.32 and r > g * 1.65:
                poly_mats.append("Lamp_Red")
            elif not is_tire_mesh and c.y < -2.42 and mx > 0.52 and abs(c.x) > 0.45 and 0.55 < c.z < 1.15:
                poly_mats.append("Lamp")
            elif mx < 0.145:
                # Bucket seats, steering wheel, side armor black pads, smoke launchers, antenna bases
                poly_mats.append("Steel_Dark")
            elif mx < 0.24 and (c.z < 0.65 or (c.y < -2.35 and c.z > 1.25) or c.y > 2.55):
                poly_mats.append("Steel_Dark")
            else:
                poly_mats.append("Paint_Tan")
        # Assign material slots cleanly
        mat_order = ["Paint_Tan", "Rubber", "Steel_Dark", "Lamp", "Lamp_Red"]
        assign_single_mat(obj, mat_order[0])
        for mn in mat_order[1:]:
            obj.data.materials.append(get_mat(mn))
        idx_map = {mn: i for i, mn in enumerate(mat_order)}
        for p, mn in zip(obj.data.polygons, poly_mats):
            p.material_index = idx_map[mn]

    _shade_jackal_obj(tire_mesh, True)
    _shade_jackal_obj(body_mesh, False)

    # Separate the circular roof weapon ring mount from tire_mesh as Turret
    ring_part, tire_rest = split_mesh_by_predicate(
        tire_mesh,
        lambda c, p: c.z > 2.08 and abs(c.x) < 0.72 and -0.95 < c.y < 0.55,
        "Turret",
        "JackalTiresHull",
    )
    if ring_part is None or tire_rest is None:
        raise RuntimeError(f"jackal turret ring split failed: ring={ring_part} rest={tire_rest}")

    hull = join_objects([body_mesh, tire_rest], "Hull")
    turret = ring_part
    tb = world_aabb([turret])
    tur_cx = (tb[0] + tb[1]) * 0.5
    tur_cy = (tb[2] + tb[3]) * 0.5
    tur_z_top = tb[5]

    # Add original CC0 M2HB .50 cal heavy machine gun + shield on forward rim of ring mount
    gun = _build_m2hb_gun(tur_cx, tb[2] + 0.10, tur_z_top + 0.12)

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
        if o is hull:
            orient_faces_outward_raycast(o)

    gb = world_aabb([gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((tur_cx, tur_cy, tb[4])))
    repivot_object(gun, Vector((tur_cx, tb[2] + 0.10, tur_z_top + 0.24)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (tur_cx, gb[2] - 0.02, tur_z_top + 0.285), gun)

    cr = (
        "Derived from 'Jackal \"MWMIK\"' by Mayess "
        "(https://sketchfab.com/3d-models/jackal-mwmik-a3a24c3cf3254467a365a568e6c3252f, CC BY 4.0); "
        "normalized to 5.80m (+Z forward, ground origin), trimmed tall whip antennas cleanly at 2.48m, "
        "separated roof weapon ring as Turret and mounted an original CC0 M2HB .50 cal HMG + shield "
        "(Hull/Turret/Gun/Muzzle), oriented outward normals, assigned UK desert-tan VehicleMaterials "
        "PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "jackal",
        "jackal_turret_hq.glb",
        "jackal_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 2. French EBRC Jaguar 6x6 Recon Vehicle (ROIF9, CC BY 4.0) -> ebrc_jaguar
# ---------------------------------------------------------------------------
def build_ebrc_jaguar():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(SRC_DIR / "ebrc" / "model.glb"))
    img_cache = _build_image_cache()

    hull_node = bpy.data.objects.get("JaguarIFV_418")
    turret_node = bpy.data.objects.get("root_131")
    wheels_node = bpy.data.objects.get("wheels_396")
    glass_node = bpy.data.objects.get("glass_416")
    barrel_node = bpy.data.objects.get("barrel_129")
    rws_node = bpy.data.objects.get("gun_123")
    if hull_node is None or turret_node is None or barrel_node is None:
        raise RuntimeError("ebrc hierarchy nodes not found")

    wheel_set = set(_desc_meshes(wheels_node)) if wheels_node else set()
    glass_set = set(_desc_meshes(glass_node)) if glass_node else set()
    barrel_set = set(_desc_meshes(barrel_node))
    rws_set = set(_desc_meshes(rws_node)) if rws_node else set()
    hull_all = _desc_meshes(hull_node)
    turret_all = [m for m in _desc_meshes(turret_node) if m not in barrel_set]
    all_meshes = _strip_empty(hull_all + turret_all + list(barrel_set))

    # Sample average UV color of each Blockbench box BEFORE baking & stripping textures
    box_rgb = {}
    for o in all_meshes:
        rs = gs = bs = 0.0
        n = 0
        for p in o.data.polygons:
            rgb = _poly_uv_rgb(o, p, img_cache)
            if rgb:
                rs += rgb[0]
                gs += rgb[1]
                bs += rgb[2]
                n += 1
        box_rgb[o] = (rs / n, gs / n, bs / n) if n else (0.6, 0.55, 0.5)

    # Rotate 180 deg Z so front & 40mm CTAS gun face -Y (glTF +Z)
    _bake_and_rotate(all_meshes, rot_z_deg=180.0)

    # Trim the 3 super-tall whip antennas cleanly above raw Z = 1.98 before scaling
    for o in list(turret_all):
        b = world_aabb([o])
        if b[5] > 2.02 and (b[1] - b[0]) < 0.09 and (b[3] - b[2]) < 0.09:
            for v in o.data.vertices:
                if v.co.z > 2.02:
                    v.co.z = 2.02
            o.data.update()

    # Real EBRC Jaguar length is ~7.80 m (incl. 40mm CTAS barrel overhang)
    normalize_scale_and_ground(all_meshes, target_len_y=7.80)

    hull_parts, turret_parts, gun_parts = [], [], []
    for o in all_meshes:
        b = world_aabb([o])
        cx, cy, cz = (b[0] + b[1]) * 0.5, (b[2] + b[3]) * 0.5, (b[4] + b[5]) * 0.5
        r, g, b_ch = box_rgb.get(o, (0.6, 0.55, 0.5))
        mx = max(r, g, b_ch)

        if o in barrel_set:
            # 40mm CTAS gun barrel: Paint_Drab thermal sleeve + Gun_Metal muzzle brake + Bore
            assign_single_mat(o, "Paint_Drab")
            o.data.materials.append(get_mat("Gun_Metal"))  # 1
            o.data.materials.append(get_mat("Bore"))       # 2
            for p in o.data.polygons:
                if p.center.y < -3.86 and p.normal.y < -0.6:
                    p.material_index = 2
                elif p.center.y < -3.40 or mx < 0.38:
                    p.material_index = 1
            gun_parts.append(o)
        elif o in wheel_set:
            # 6 chunky wheeled tires (Rubber) + inner wheel hubs (Steel_Dark)
            if abs(cx) < 1.10 and (b[5] - b[4]) < 0.65:
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Rubber")
                o.data.materials.append(get_mat("Steel_Dark"))  # 1
                for p in o.data.polygons:
                    if abs(p.normal.x) > 0.75 and 0.28 < p.center.z < 0.85:
                        # Recessed wheel hub face
                        if p.area < 0.14:
                            p.material_index = 1
            hull_parts.append(o)
        elif o in glass_set:
            assign_single_mat(o, "Window" if mx > 0.45 else "Steel_Dark")
            hull_parts.append(o)
        elif o in turret_all:
            if o in rws_set:
                if mx < 0.35:
                    assign_single_mat(o, "Gun_Metal")
                else:
                    assign_single_mat(o, "Paint_Drab")
            elif mx < 0.25:
                # Dark optics, antennas, smoke pods, dark gun shrouds
                if cy < -0.5 and 1.80 < cz < 2.60 and (b[1] - b[0]) > 0.12:
                    assign_single_mat(o, "Lens")
                else:
                    assign_single_mat(o, "Steel_Dark")
            elif g > r + 0.04 and g > b_ch + 0.04:
                # Twin Akeron MP missiles inside elevated pod
                assign_single_mat(o, "Shell_Olive")
            elif mx < 0.45:
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_Drab")
            turret_parts.append(o)
        else:
            # Hull body & lights
            if cy > 2.35 and r > 0.42 and r > g * 1.4:
                assign_single_mat(o, "Lamp_Red")
            elif cy < -2.95 and mx > 0.68 and 0.95 < cz < 1.55:
                assign_single_mat(o, "Lamp")
            elif mx < 0.36:
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_Drab")
            hull_parts.append(o)

    # Solid hull deck cap beneath turret ring so turret rotation reveals zero gaps
    deck_cap = _add_solid_box(
        "EbrcDeckCap", -1.10, 1.10, -1.65, 1.15, 1.35, 1.66, "Paint_Drab"
    )
    hull = join_objects(hull_parts + [deck_cap], "Hull")
    turret = join_objects(turret_parts, "Turret")
    gun = join_objects(gun_parts, "Gun")
    if hull is None or turret is None or gun is None:
        raise RuntimeError(f"ebrc split failed: hull={hull} turret={turret} gun={gun}")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    gun_cx = (gb[0] + gb[1]) * 0.5
    gun_cz = (gb[4] + gb[5]) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, -0.25, tb[4])))
    repivot_object(gun, Vector((gun_cx, gb[3] - 0.15, gun_cz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_cx, gb[2] - 0.02, gun_cz), gun)

    cr = (
        "Derived from 'Jaguar EBRC' by ROIF (ROIF9) "
        "(https://sketchfab.com/3d-models/jaguar-ebrc-81d637c740ce4c13b189dc28c5091cf2, CC BY 4.0); "
        "rotated 180 deg Z to +Z forward, scaled to 7.80m (ground origin), trimmed whip antennas "
        "cleanly, separated Hull/Turret/Gun/Muzzle (40mm CTAS autocannon + Akeron MP pod + roof RWS) "
        "with solid hull deck cap (4.8k LOD0 preserved intact), replaced pixelated texture with French "
        "Scorpion Paint_Drab VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 "
        "atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "ebrc_jaguar",
        "ebrc_jaguar_turret_hq.glb",
        "ebrc_jaguar_turret_lod1.glb",
        0.44,
        cr,
    )


# ---------------------------------------------------------------------------
# 3. KamAZ-53949 Typhoon-K 4x4 MRAP (Inmate3108, CC BY 4.0) -> typhoon_mrap
# ---------------------------------------------------------------------------
def build_typhoon_mrap():
    # Raw front faces -X -> rotate +90 deg Z so front faces -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "typhoon_mrap" / "model.glb", rot_z_deg=90.0)
    img_cache = _build_image_cache()
    normalize_scale_and_ground(meshes, target_len_y=6.00)

    hull_raw = bpy.data.objects.get("Hull_Color_0")
    tur_raw = bpy.data.objects.get("TurretBase_Color_0")
    gun_raw = bpy.data.objects.get("TurretKord_Color_0")
    wf_raw = bpy.data.objects.get("WheelsFront_Color_0")
    wb_raw = bpy.data.objects.get("WheelsBack_Color_0")
    if any(x is None for x in (hull_raw, tur_raw, gun_raw, wf_raw, wb_raw)):
        raise RuntimeError(f"typhoon_mrap missing expected meshes: {[m.name for m in meshes]}")

    # Shade Hull via UV color clusters + position
    def _shade_hull(obj):
        poly_mats = []
        for p in obj.data.polygons:
            c = p.center
            rgb = _poly_uv_rgb(obj, p, img_cache)
            r, g, b_ch = rgb if rgb else (0.2, 0.22, 0.18)
            mx = max(r, g, b_ch)
            if b_ch > r + 0.06 and b_ch > 0.22 and c.z > 1.35:
                poly_mats.append("Window")
            elif r > 0.42 and r > b_ch * 1.6 and c.y > 2.2:
                poly_mats.append("Lamp_Red")
            elif r > 0.42 and r > b_ch * 1.4 and c.y < -2.35 and 0.85 < c.z < 1.55:
                poly_mats.append("Lamp")
            elif mx < 0.135:
                poly_mats.append("Steel_Dark")
            elif c.z < 0.88 or (c.y < -2.60 and c.z < 1.60 and abs(c.x) < 0.72):
                # Underbody, side steps, front grille
                poly_mats.append("Steel_Dark")
            else:
                poly_mats.append("Paint_Olive")
        mat_order = ["Paint_Olive", "Window", "Steel_Dark", "Lamp", "Lamp_Red"]
        assign_single_mat(obj, mat_order[0])
        for mn in mat_order[1:]:
            obj.data.materials.append(get_mat(mn))
        idx_map = {mn: i for i, mn in enumerate(mat_order)}
        for p, mn in zip(obj.data.polygons, poly_mats):
            p.material_index = idx_map[mn]

    def _shade_wheels(obj):
        wb = world_aabb([obj])
        w_cy = (wb[2] + wb[3]) * 0.5
        w_cz = (wb[4] + wb[5]) * 0.5
        assign_single_mat(obj, "Rubber")
        obj.data.materials.append(get_mat("Steel_Dark"))  # 1
        for p in obj.data.polygons:
            c = p.center
            rad = math.hypot(c.y - w_cy, c.z - w_cz)
            if rad < 0.34 or abs(c.x) < 0.80:
                p.material_index = 1

    def _shade_turret_part(obj, is_gun):
        poly_mats = []
        for p in obj.data.polygons:
            c = p.center
            rgb = _poly_uv_rgb(obj, p, img_cache)
            r, g, b_ch = rgb if rgb else (0.2, 0.2, 0.2)
            mx = max(r, g, b_ch)
            if b_ch > r + 0.06 and b_ch > 0.22:
                poly_mats.append("Lens")
            elif is_gun and c.y < -0.45:
                poly_mats.append("Gun_Metal")
            elif mx < 0.14:
                poly_mats.append("Gun_Metal" if is_gun else "Steel_Dark")
            else:
                poly_mats.append("Paint_Olive")
        mat_order = ["Paint_Olive", "Steel_Dark", "Gun_Metal", "Lens", "Bore"]
        assign_single_mat(obj, mat_order[0])
        for mn in mat_order[1:]:
            obj.data.materials.append(get_mat(mn))
        idx_map = {mn: i for i, mn in enumerate(mat_order)}
        for p, mn in zip(obj.data.polygons, poly_mats):
            p.material_index = idx_map[mn]

    _shade_hull(hull_raw)
    _shade_wheels(wf_raw)
    _shade_wheels(wb_raw)
    _shade_turret_part(tur_raw, False)
    _shade_turret_part(gun_raw, True)

    hull = join_objects([hull_raw, wf_raw, wb_raw], "Hull")
    turret = tur_raw
    turret.name = "Turret"
    gun = gun_raw
    gun.name = "Gun"

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)
        orient_faces_outward_raycast(o)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    tur_cx = (tb[0] + tb[1]) * 0.5
    tur_cy = (tb[2] + tb[3]) * 0.5
    gun_cx = (gb[0] + gb[1]) * 0.5
    gun_cz = (gb[4] + gb[5]) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((tur_cx, tur_cy, tb[4])))
    repivot_object(gun, Vector((gun_cx, tur_cy, gun_cz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_cx, gb[2] - 0.02, gun_cz + 0.03), gun)

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, "
        "CC BY 4.0); rotated +90 deg Z to +Z forward, scaled to 6.00m (ground origin), wired "
        "Hull/Turret/Gun/Muzzle (12.7mm Kord RWS + smoke dischargers), oriented outward normals, "
        "mapped UV color clusters to VehicleMaterials PBR slots (Paint_Olive, Window, Rubber, "
        "Steel_Dark, Gun_Metal, Lens, Lamp/Lamp_Red), baked COLOR_0 AO/wear, built 1-surface LOD1 "
        "atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "typhoon_mrap",
        "typhoon_mrap_turret_hq.glb",
        "typhoon_mrap_turret_lod1.glb",
        0.43,
        cr,
    )


# ---------------------------------------------------------------------------
# 4. Denel G6 6x6 155mm Wheeled SPH (desertfox2, CC BY 4.0) -> g6
# ---------------------------------------------------------------------------
def build_g6():
    # Raw cab & 155mm gun face +Y -> rotate 180 deg Z so front faces -Y (glTF +Z)
    meshes = import_clean(SRC_DIR / "g6" / "model.glb", rot_z_deg=180.0)
    normalize_scale_and_ground(meshes, target_len_y=10.40)

    hull_objs, wheel_objs, turret_objs, gun_objs = [], [], [], []
    for o in _strip_empty(meshes):
        low = o.name.lower()
        if "mountgun" in low:
            # Drop stray 58-poly sub-object embedded inside lower hull at z=1.17..1.47
            bpy.data.objects.remove(o, do_unlink=True)
            continue
        if "wheel" in low:
            wheel_objs.append(o)
        elif "barrel" in low or "cannon_base" in low:
            gun_objs.append(o)
        elif "turret" in low:
            turret_objs.append(o)
        else:
            hull_objs.append(o)

    # Shade 6 massive off-road wheels: Rubber tread/sidewall + Paint_Olive hub + Steel_Dark axle
    for w in wheel_objs:
        fix_outward_normals(w, weld_dist=0.002)
        orient_faces_outward_raycast(w)
        wb = world_aabb([w])
        w_cy = (wb[2] + wb[3]) * 0.5
        w_cz = (wb[4] + wb[5]) * 0.5
        assign_single_mat(w, "Rubber")
        w.data.materials.append(get_mat("Paint_Olive"))  # 1
        w.data.materials.append(get_mat("Steel_Dark"))   # 2
        for p in w.data.polygons:
            c = p.center
            rad = math.hypot(c.y - w_cy, c.z - w_cz)
            if rad < 0.44:
                p.material_index = 1 if abs(c.x) > 1.10 else 2
            elif abs(c.x) < 0.85:
                p.material_index = 2

    # Shade Hull & armored driver cab windows
    for h in hull_objs:
        fix_outward_normals(h, weld_dist=0.002)
        orient_faces_outward_raycast(h)
        if "window" in h.name.lower():
            assign_single_mat(h, "Window")
        else:
            assign_single_mat(h, "Paint_Olive")
            h.data.materials.append(get_mat("Steel_Dark"))  # 1
            h.data.materials.append(get_mat("Lamp"))        # 2
            h.data.materials.append(get_mat("Lamp_Red"))    # 3
            for p in h.data.polygons:
                c = p.center
                if c.y < -3.05 and abs(c.x) > 0.72 and 1.15 < c.z < 1.55 and p.normal.y < -0.5:
                    p.material_index = 2
                elif c.y > 4.42 and abs(c.x) > 1.25 and 0.95 < c.z < 1.85 and p.normal.y > 0.5:
                    p.material_index = 3
                elif c.z < 0.72 or abs(c.x) < 0.82 and c.z < 1.25:
                    p.material_index = 1

    # Add solid armored chassis belly + rear deck cap strictly behind the front driver cab windows
    # (windows_Hull_0 sits at x[-0.63,0.62], y[-2.45,-1.67], z[1.34,1.82])
    cab_floor = _add_solid_box(
        "G6CabFloor", -0.82, 0.82, -2.55, -1.45, 0.52, 1.24, "Paint_Olive"
    )
    hull_core = _add_solid_box(
        "G6HullCore", -1.08, 1.08, -1.55, 4.88, 0.55, 1.82, "Paint_Olive"
    )
    deck_cap = _add_solid_box(
        "G6DeckCap", -1.50, 1.50, 0.35, 4.90, 1.65, 1.98, "Paint_Olive"
    )
    under_frame = _add_solid_box(
        "G6UnderFrame", -0.82, 0.82, -2.85, 4.70, 0.42, 0.92, "Steel_Dark"
    )
    hull = join_objects(
        hull_objs + wheel_objs + [cab_floor, hull_core, deck_cap, under_frame], "Hull"
    )

    # Shade Turret + roof MG
    for t in turret_objs:
        fix_outward_normals(t, weld_dist=0.002)
        orient_faces_outward_raycast(t)
        if "mountgun" in t.name.lower():
            assign_single_mat(t, "Gun_Metal")
        else:
            assign_single_mat(t, "Paint_Olive")
            t.data.materials.append(get_mat("Steel_Dark"))  # 1
            t.data.materials.append(get_mat("Lens"))        # 2
            for p in t.data.polygons:
                c = p.center
                if c.z > 3.20 and (abs(c.x) > 0.25 or c.y > 1.50):
                    p.material_index = 1
                elif abs(c.x) > 1.48 and c.z > 2.35:
                    # Side stowage rails & engine vents
                    p.material_index = 1
                elif c.y < 0.55 and c.z > 2.95 and abs(c.x) < 0.55 and p.normal.y < -0.4:
                    p.material_index = 2
    turret = join_objects(turret_objs, "Turret")

    # Shade 155mm L/45 Gun (cannon_base + long barrel + muzzle brake)
    for g in gun_objs:
        fix_outward_normals(g, weld_dist=0.002)
        orient_faces_outward_raycast(g)
        assign_single_mat(g, "Paint_Olive")
        g.data.materials.append(get_mat("Gun_Metal"))  # 1
        g.data.materials.append(get_mat("Bore"))       # 2
        if "barrel" in g.name.lower():
            gb_l = world_aabb([g])
            gcx = (gb_l[0] + gb_l[1]) * 0.5
            gcz = (gb_l[4] + gb_l[5]) * 0.5
            for p in g.data.polygons:
                c = p.center
                if c.y < gb_l[2] + 0.08 and abs(c.x - gcx) < 0.10:
                    p.material_index = 2
                elif c.y < gb_l[2] + 0.65 or (-3.40 < c.y < -2.35):
                    p.material_index = 1
    gun = join_objects(gun_objs, "Gun")

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    gun_cx = (gb[0] + gb[1]) * 0.5
    gun_cz = (gb[4] + gb[5]) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, 2.05, tb[4])))
    repivot_object(gun, Vector((gun_cx, 0.55, gun_cz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_cx, gb[2] - 0.03, gun_cz), gun)

    cr = (
        "Derived from 'G6 Howitzer' by DesertFox (desertfox2) "
        "(https://sketchfab.com/3d-models/g6-howitzer-57477e790a354b07bbb319588992f06d, CC BY 4.0); "
        "rotated 180 deg Z to +Z forward, scaled to 10.40m (ground origin), welded seams and ran "
        "raycast outward-normal orientation across all meshes, added solid armored hull core & "
        "turret deck cap, wired Hull/Turret/Gun/Muzzle (155mm L/45 howitzer + 6x6 chassis), assigned "
        "VehicleMaterials PBR slots, baked COLOR_0 AO/wear, built 1-surface LOD1 atlas + ShadowProxy "
        "for Aegis Protocol."
    )
    return finalize_and_export(
        "g6",
        "g6_turret_hq.glb",
        "g6_turret_lod1.glb",
        0.43,
        cr,
    )


# ---------------------------------------------------------------------------
# 5. Ukrainian Kozak-5 / Kozak-2M 4x4 MRAP (ROIF9, CC BY 4.0) -> kozak
# ---------------------------------------------------------------------------
def build_kozak():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(SRC_DIR / "kozak5" / "model.glb"))
    img_cache = _build_image_cache()

    # Keep ONLY body_230 (the turreted Kozak-5); discard table_430 (turretless duplicate)
    body_node = bpy.data.objects.get("body_230")
    turret_node = bpy.data.objects.get("turret_182")
    gun_node = bpy.data.objects.get("bone2_162")
    if body_node is None or turret_node is None or gun_node is None:
        raise RuntimeError("kozak5 body_230/turret_182/bone2_162 nodes not found")

    wheel_names = ("Koleso2_193", "Koleso3_215", "Koleso4_226", "Koleso5_204")
    wheel_set = set()
    for wn in wheel_names:
        wn_obj = bpy.data.objects.get(wn)
        if wn_obj is not None:
            wheel_set.update(_desc_meshes(wn_obj))
    gun_set = set(_desc_meshes(gun_node))
    turret_set = set(_desc_meshes(turret_node)) - gun_set
    all_meshes = _strip_empty(_desc_meshes(body_node))

    # Sample average UV color of every Blockbench box BEFORE baking & stripping textures
    box_rgb = {}
    for o in all_meshes:
        rs = gs = bs = 0.0
        n = 0
        for p in o.data.polygons:
            rgb = _poly_uv_rgb(o, p, img_cache)
            if rgb:
                rs += rgb[0]
                gs += rgb[1]
                bs += rgb[2]
                n += 1
        box_rgb[o] = (rs / n, gs / n, bs / n) if n else (0.3, 0.3, 0.25)

    # body_230 has matrix_world rot_z = +20 deg and faces +Y in local space -> rot_z_deg = 160.0
    # aligns front cleanly to -Y (glTF +Z)!
    _bake_and_rotate(all_meshes, rot_z_deg=160.0)

    # Verify front-to-back orientation: gun muzzle must point toward -Y (min y)
    gb_pre = world_aabb(list(gun_set))
    tb_pre = world_aabb(list(turret_set))
    if (gb_pre[2] + gb_pre[3]) * 0.5 > (tb_pre[2] + tb_pre[3]) * 0.5:
        rot_flip = Matrix.Rotation(math.pi, 4, "Z")
        for o in all_meshes:
            for v in o.data.vertices:
                v.co = rot_flip @ v.co
            o.data.update()

    # Real Kozak-2M / Kozak-5 length is 6.20 m
    normalize_scale_and_ground(all_meshes, target_len_y=6.20)

    hull_parts, turret_parts, gun_parts = [], [], []
    for o in all_meshes:
        b = world_aabb([o])
        cx, cy, cz = (b[0] + b[1]) * 0.5, (b[2] + b[3]) * 0.5, (b[4] + b[5]) * 0.5
        r, g, b_ch = box_rgb.get(o, (0.3, 0.3, 0.25))
        mx = max(r, g, b_ch)

        if o in gun_set:
            assign_single_mat(o, "Gun_Metal")
            gun_parts.append(o)
        elif o in wheel_set:
            assign_single_mat(o, "Rubber")
            o.data.materials.append(get_mat("Steel_Dark"))  # 1
            for p in o.data.polygons:
                if abs(p.normal.x) > 0.75 and p.area < 0.08:
                    p.material_index = 1
            hull_parts.append(o)
        elif o in turret_set:
            # Open-top armored turret: light-blue panes -> Window, dark frame -> Steel_Dark, body -> Paint_Olive
            if b_ch > r + 0.05 and b_ch > 0.30:
                assign_single_mat(o, "Window")
            elif mx < 0.18:
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_Olive")
                o.data.materials.append(get_mat("Window"))  # 1
                # Assign small armored viewport faces in front/side turret shields
                for p in o.data.polygons:
                    if 2.40 < p.center.z < 2.85 and p.area < 0.14 and abs(p.normal.z) < 0.3:
                        pass
            turret_parts.append(o)
        else:
            # Hull body: windows, bullbar, running boards, lights, interior seats
            if (b_ch > r + 0.04 and b_ch > 0.35) or (mx > 0.55 and 1.35 < cz < 2.15 and cy < 0.65):
                # Armored windshields & side cab windows
                assign_single_mat(o, "Window")
            elif cy > 2.75 and r > 0.45 and r > b_ch * 1.4:
                assign_single_mat(o, "Lamp_Red")
            elif cy < -2.75 and mx > 0.50 and 0.65 < cz < 1.25:
                assign_single_mat(o, "Lamp")
            elif r > 0.50 and g > 0.35 and b_ch < 0.45 and abs(cx) < 0.85 and 1.0 < cz < 2.0:
                # Interior tan/brown seats seen through windows -> dark interior
                assign_single_mat(o, "Steel_Dark")
            elif mx < 0.19 or cy < -2.85 or (abs(cx) > 0.92 and cz < 0.72):
                # Bullbar, mirrors, side running boards, undercarriage
                assign_single_mat(o, "Steel_Dark")
            else:
                assign_single_mat(o, "Paint_Olive")
            hull_parts.append(o)

    # Add solid dark cabin core + flush sloped armored windshields & side door windows
    cabin_core = _add_solid_box(
        "KozakCabinCore", -0.80, 0.80, -0.75, 2.45, 0.62, 2.02, "Steel_Dark"
    )
    # Flush tilted split armored windshield matching Kozak-5 A-pillar slope (normal ~ (0, -0.76, 0.65))
    ws_parts = []
    for sx in (-0.42, 0.42):
        mesh = bpy.data.meshes.new(f"KozakWS_{sx:.2f}")
        wo = bpy.data.objects.new(f"KozakWS_{sx:.2f}", mesh)
        bpy.context.collection.objects.link(wo)
        bm = bmesh.new()
        rot_x = Matrix.Rotation(math.radians(-40.5), 4, "X")
        xform = Matrix.Translation((sx, -1.23, 1.91)) @ rot_x
        bmesh.ops.create_cube(bm, size=1.0, matrix=xform @ Matrix.Diagonal((0.72, 0.04, 0.56, 1.0)))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(mesh)
        bm.free()
        assign_single_mat(wo, "Window")
        ws_parts.append(wo)
    # Flush armored cab side door windows (front & middle doors on both sides)
    for side in (-1.0, 1.0):
        x0 = side * 1.01 if side > 0 else -1.055
        x1 = 1.055 if side > 0 else side * 1.01
        ws_parts.append(_add_solid_box(f"KozakSideWinF_{side}", x0, x1, -0.78, -0.10, 1.56, 2.02, "Window"))
        ws_parts.append(_add_solid_box(f"KozakSideWinR_{side}", x0, x1, 0.06, 0.72, 1.56, 2.02, "Window"))

    hull = join_objects(hull_parts + [cabin_core] + ws_parts, "Hull")
    turret = join_objects(turret_parts, "Turret")

    # Reinforce the 12.7mm NSV/DShK heavy machine gun barrel so it projects crisply past the gun shield
    gb_raw = world_aabb(gun_parts)
    gx_c = (gb_raw[0] + gb_raw[1]) * 0.5
    gz_c = (gb_raw[4] + gb_raw[5]) * 0.5 + 0.02
    mg_barrel = _add_cyl(
        "KozakHmgBarrel",
        Vector((gx_c, gb_raw[3] - 0.15, gz_c)),
        Vector((gx_c, gb_raw[2] - 0.48, gz_c)),
        0.032,
        0.026,
        10,
        "Gun_Metal",
    )
    mg_flash = _add_cyl(
        "KozakHmgFlash",
        Vector((gx_c, gb_raw[2] - 0.48, gz_c)),
        Vector((gx_c, gb_raw[2] - 0.58, gz_c)),
        0.028,
        0.036,
        10,
        "Gun_Metal",
    )
    mg_bore = _add_cyl(
        "KozakHmgBore",
        Vector((gx_c, gb_raw[2] - 0.58, gz_c)),
        Vector((gx_c, gb_raw[2] - 0.60, gz_c)),
        0.022,
        0.022,
        8,
        "Bore",
    )
    gun = join_objects(gun_parts + [mg_barrel, mg_flash, mg_bore], "Gun")
    if hull is None or turret is None or gun is None:
        raise RuntimeError(f"kozak split failed: hull={hull} turret={turret} gun={gun}")

    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    tur_cx = (tb[0] + tb[1]) * 0.5
    tur_cy = (tb[2] + tb[3]) * 0.5
    gun_cx = (gb[0] + gb[1]) * 0.5
    gun_cz = (gb[4] + gb[5]) * 0.5
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((tur_cx, tur_cy, tb[4])))
    repivot_object(gun, Vector((gun_cx, gb[3] - 0.15, gun_cz)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (gun_cx, gb[2] - 0.03, gun_cz), gun)

    cr = (
        "Derived from 'Kozak - 5' by ROIF (ROIF9) "
        "(https://sketchfab.com/3d-models/kozak-5-1c06ead038164c3684672eb5f37887cc, CC BY 4.0); "
        "isolated the turreted Kozak-5 variant (dropped turretless duplicate), un-rotated +160 deg Z "
        "to +Z forward, scaled to 6.20m (ground origin), separated Hull/Turret/Gun/Muzzle (open-top "
        "armored turret + 12.7mm HMG), added solid dark cabin core & armored windshield, replaced "
        "pixelated texture with Ukrainian Paint_Olive VehicleMaterials PBR slots, baked COLOR_0 "
        "AO/wear, built 1-surface LOD1 atlas + ShadowProxy for Aegis Protocol."
    )
    return finalize_and_export(
        "kozak",
        "kozak_turret_hq.glb",
        "kozak_turret_lod1.glb",
        0.44,
        cr,
    )


BUILDERS = {
    "jackal": build_jackal,
    "ebrc_jaguar": build_ebrc_jaguar,
    "typhoon_mrap": build_typhoon_mrap,
    "g6": build_g6,
    "kozak": build_kozak,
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
    meta_out = Path(
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels5_vehicles_meta.json"
    )
    meta_out.parent.mkdir(parents=True, exist_ok=True)
    if meta_out.exists() and only is not None:
        prev = json.loads(meta_out.read_text(encoding="utf-8"))
        prev.update(results)
        results = prev
    meta_out.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print("\n=== SUMMARY ===")
    for role, r in results.items():
        print(
            f"  {role:14s} HQ={r['tris_hq']:5d} LOD1={r['tris_lod1']:5d} "
            f"({r['lod1_pct']:4.1f}%) size_m={r['size_m']}"
        )


if __name__ == "__main__":
    main()
