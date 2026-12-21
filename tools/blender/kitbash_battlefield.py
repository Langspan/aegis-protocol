#!/usr/bin/env python3
"""Headless Blender 5.3 pipeline to build Aegis Protocol battlefield structures and props.

Generates:
  1. Upgraded structures (HQ + decimated LOD1, VehicleMaterials PBR + baked COLOR_0):
     - assets/models/structures/guard_turret_{hq,lod1}.glb   (Hull/Turret/Gun/Muzzle)
     - assets/models/structures/repair_depot_{hq,lod1}.glb   (Open drive-on bay + gantry crane)
     - assets/models/structures/point_defense_us_{hq,lod1}.glb (Phalanx C-RAM: Hull/Turret/Gun/Muzzle)
     - assets/models/structures/point_defense_ru_{hq,lod1}.glb (Tor-M2: Hull/Turret/Gun/Muzzle)
  2. Battlefield map props (lightweight MultiMesh-ready GLBs):
     - assets/models/props/civilian_car.glb       (2 parked desert vehicles: pickup + sedan)
     - assets/models/props/lamp_post.glb          (desert street lamp post)
     - assets/models/props/ruined_building.glb    (2 blasted desert concrete ruins with rebar/rubble)

Kitbashes detailed gun barrels, CITV/FLIR optics, hatches, ERA bricks, roadwheels, tires,
vents, beacons, floodlights, and pioneer tools from Sketchfab "Military Landvehicle Kit 1.2"
by britdawgmasterfunk (CC BY 4.0). Raw kit GLB is never committed.

Usage:
  blender -b -P tools/blender/kitbash_battlefield.py -- \
      --kit /path/to/veh_kit/model.glb [--only guard_turret,repair_depot,...]
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import kitbash_tank_guns as ktg
import split_turrets as st
import upgrade_vehicles as uv

ROOT = Path(__file__).resolve().parents[2]
STRUCT_DIR = ROOT / "assets" / "models" / "structures"
PROPS_DIR = ROOT / "assets" / "models" / "props"

EXTRA_MATS = {
    "Concrete": ((0.56, 0.51, 0.43), 0.02, 0.90),
    "Concrete_Dark": ((0.33, 0.31, 0.28), 0.02, 0.92),
    "Sandbag": ((0.58, 0.49, 0.34), 0.00, 0.94),
    "Radome_White": ((0.76, 0.74, 0.68), 0.04, 0.58),
    "Hazard_Black": ((0.06, 0.06, 0.06), 0.05, 0.75),
    "Rust_Steel": ((0.28, 0.16, 0.10), 0.55, 0.76),
    "Galv_Steel": ((0.44, 0.45, 0.46), 0.70, 0.48),
    "Car_White": ((0.70, 0.67, 0.60), 0.14, 0.48),
    "Car_Beige": ((0.56, 0.49, 0.37), 0.12, 0.52),
    "Car_Blue": ((0.22, 0.30, 0.38), 0.16, 0.50),
    "Rubble": ((0.48, 0.43, 0.36), 0.00, 0.95),
    "Plaster_Burnt": ((0.24, 0.21, 0.19), 0.00, 0.96),
}


def get_mat(name):
    existing = bpy.data.materials.get(name)
    if existing is not None:
        return existing
    if name in uv.MAT_PRESETS:
        return ktg.get_or_make_mat(name)
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    rgb, metal, rough = EXTRA_MATS.get(name, ((0.4, 0.4, 0.38), 0.1, 0.75))
    bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = rough
    return mat


def make_mesh_obj(name, bm, mat_name, box_uv=True):
    """Converts a bmesh to a Blender object with clean box-projected UVs and material."""
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    uv_layer = bm.loops.layers.uv.verify()
    if box_uv:
        for f in bm.faces:
            n = f.normal
            ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
            for loop in f.loops:
                co = loop.vert.co
                if az >= ax and az >= ay:
                    loop[uv_layer].uv = (co.x * 0.5, co.y * 0.5)
                elif ax >= ay:
                    loop[uv_layer].uv = (co.y * 0.5, co.z * 0.5)
                else:
                    loop[uv_layer].uv = (co.x * 0.5, co.z * 0.5)
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.data.materials.append(get_mat(mat_name))
    return obj


def add_box(name, size, center, mat_name, rot_deg=(0, 0, 0), bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel,
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )
    rot = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(center)) @ rot, verts=bm.verts)
    return make_mesh_obj(name, bm, mat_name)


def add_cyl(name, r1, r2, depth, segs, center, mat_name, rot_deg=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segs,
        radius1=r1,
        radius2=r2,
        depth=depth,
    )
    rot = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(center)) @ rot, verts=bm.verts)
    return make_mesh_obj(name, bm, mat_name)


def add_dome(name, radius, segs, rings, center, mat_name):
    """Upper hemisphere dome resting on z=center[2]."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings * 2, radius=radius)
    to_del = [v for v in bm.verts if v.co.z < -0.001]
    if to_del:
        bmesh.ops.delete(bm, geom=to_del, context="VERTS")
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(center)), verts=bm.verts)
    return make_mesh_obj(name, bm, mat_name)


def add_prism(name, pts_2d, z0, z1, mat_name, rot_deg=(0, 0, 0), offset=(0, 0, 0)):
    """Extrudes a 2D polygon [(x, y), ...] from z0 to z1."""
    bm = bmesh.new()
    bot = [bm.verts.new((p[0], p[1], z0)) for p in pts_2d]
    top = [bm.verts.new((p[0], p[1], z1)) for p in pts_2d]
    n = len(pts_2d)
    bm.faces.new(list(reversed(bot)))
    bm.faces.new(top)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([bot[i], bot[j], top[j], top[i]])
    rot = Euler([math.radians(a) for a in rot_deg], "XYZ").to_matrix().to_4x4()
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(offset)) @ rot, verts=bm.verts)
    return make_mesh_obj(name, bm, mat_name)


def add_tapered_prism(name, bot_pts, top_pts, z0, z1, mat_name):
    bm = bmesh.new()
    bot = [bm.verts.new((p[0], p[1], z0)) for p in bot_pts]
    top = [bm.verts.new((p[0], p[1], z1)) for p in top_pts]
    n = len(bot_pts)
    bm.faces.new(list(reversed(bot)))
    bm.faces.new(top)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new([bot[i], bot[j], top[j], top[i]])
    return make_mesh_obj(name, bm, mat_name)


def join_objects(objs, name, pivot_bl=None, bake=True, dust_cap=2.2, grayscale_ao=False):
    """Joins objs, splits sharp creases, bakes COLOR_0 (RGB vehicle masks or grayscale AO), shifts pivot."""
    valid = [o for o in objs if o is not None and o.type == "MESH" and len(o.data.polygons) > 0]
    if not valid:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for o in valid:
        o.select_set(True)
    bpy.context.view_layer.objects.active = valid[0]
    if len(valid) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # Split sharp edges so flat faces look crisp under smooth normals + PBR edge wear.
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.edges.ensure_lookup_table()
    bm.normal_update()
    sharp = []
    for e in bm.edges:
        if len(e.link_faces) == 2:
            dot = max(-1.0, min(1.0, e.link_faces[0].normal.dot(e.link_faces[1].normal)))
            if math.acos(dot) > math.radians(40.0):
                sharp.append(e)
    if sharp:
        bmesh.ops.split_edges(bm, edges=sharp)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()

    if bake:
        uv.bake_vertex_ao_wear_height(obj)
        col_attr = obj.data.color_attributes.active_color
        if col_attr is not None:
            verts = obj.data.vertices
            for poly in obj.data.polygons:
                for loop_idx in poly.loop_indices:
                    vi = obj.data.loops[loop_idx].vertex_index
                    c = col_attr.data[loop_idx].color
                    if grayscale_ao:
                        # WHY: non-shader props use StandardMaterial3D where COLOR_0 multiplies RGB.
                        ao = 0.58 + 0.42 * c[0]
                        col_attr.data[loop_idx].color = (ao, ao, ao, 1.0)
                    else:
                        z_norm = max(0.0, min(1.0, verts[vi].co.z / max(dust_cap, 0.1)))
                        col_attr.data[loop_idx].color = (c[0], c[1], z_norm, 1.0)

    if pivot_bl is not None and pivot_bl.length > 0.0:
        for v in obj.data.vertices:
            v.co -= pivot_bl
        obj.data.update()
    return obj


def decimate_obj(obj, ratio):
    if obj is None or obj.type != "MESH" or ratio >= 0.98:
        return
    if ktg.count_tris(obj) < 180:
        return
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    mod = obj.modifiers.new(name="Decimate", type="DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = max(0.15, min(0.95, ratio))
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)


def load_kit(kit_path):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(kit_path))
    kit_objs = [o for o in bpy.data.objects if o not in before]
    kit_by_name = {
        (o.parent.name if o.parent else o.name): o for o in kit_objs if o.type == "MESH"
    }
    return kit_objs, kit_by_name


def cleanup_kit(kit_objs):
    for o in kit_objs:
        if o.name in bpy.data.objects:
            bpy.data.objects.remove(o, do_unlink=True)


def measure_gltf_bounds(objs):
    """Returns glTF (Y-up) size [sx, sy, sz] and min/max for a set of Blender mesh objects."""
    pts = []
    for o in objs:
        if o is None or o.type != "MESH":
            continue
        mw = o.matrix_world
        for v in o.data.vertices:
            w = mw @ v.co
            # Blender (x, y, z) -> glTF (x, z, -y)
            pts.append(Vector((w.x, w.z, -w.y)))
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    sz = mx - mn
    return [round(sz.x, 3), round(sz.y, 3), round(sz.z, 3)], mn, mx


def export_glb(objs, dst_path, copyright_text):
    dst_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        if o is not None:
            o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(
        filepath=str(dst_path),
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_texcoords=True,
        export_normals=True,
        export_tangents=False,
        export_attributes=True,
        export_vertex_color="ACTIVE",
        export_all_vertex_colors=True,
        export_materials="EXPORT",
        export_copyright=copyright_text,
        export_yup=True,
    )


def kit_part(kit_by_name, spec, name, scale, rot_deg, pos, decimate_tris=0):
    obj = ktg.extract_kit_assembly(kit_by_name, spec, name, decimate_tris=decimate_tris)
    if obj is None:
        return None
    ktg.place_assembly(obj, scale, rot_deg, pos)
    return obj


# ==============================================================================
# 1. GUARD TURRET (Fortified 57mm Automated Cannon Emplacement)
#    Hierarchy: Hull, Turret (child: Gun (child: Muzzle))
#    Forward in Blender: -Y (glTF +Z)
# ==============================================================================
def build_guard_turret(kit_path, suffix):
    is_lod1 = suffix == "lod1"
    st.clear_scene()
    kit_objs, kit = load_kit(kit_path)

    hull_parts = []
    # Heavy octagonal concrete foundation & sloped armored plinth (min Z = 0).
    oct_bot = [
        (math.cos(math.radians(22.5 + 45 * i)) * 1.75, math.sin(math.radians(22.5 + 45 * i)) * 1.75)
        for i in range(8)
    ]
    oct_mid = [(x * 0.94, y * 0.94) for x, y in oct_bot]
    oct_top = [(x * 0.78, y * 0.78) for x, y in oct_bot]
    hull_parts.append(add_tapered_prism("PlinthLow", oct_bot, oct_mid, 0.0, 0.35, "Paint_Sand"))
    hull_parts.append(add_tapered_prism("PlinthMain", oct_mid, oct_top, 0.35, 1.15, "Paint_Tan"))
    # Sandbag reinforcement ring around base corners
    for i in range(8):
        ang = math.radians(45 * i)
        bx, by = math.cos(ang) * 1.62, math.sin(ang) * 1.62
        hull_parts.append(
            add_box(
                f"Sandbag_{i}",
                (0.75, 0.36, 0.38),
                (bx, by, 0.19),
                "Canvas",
                rot_deg=(0, 0, math.degrees(ang) + 90),
                bevel=0.05,
            )
        )
    # Armored corner buttresses & access door frame on rear (+Y)
    for i in range(4):
        ang = math.radians(45 + 90 * i)
        bx, by = math.cos(ang) * 1.38, math.sin(ang) * 1.38
        hull_parts.append(
            add_box(
                f"Buttress_{i}",
                (0.32, 0.42, 0.92),
                (bx, by, 0.56),
                "Steel_Dark",
                rot_deg=(0, 0, math.degrees(ang)),
                bevel=0.02,
            )
        )
    hull_parts.append(add_box("RearDoor", (0.62, 0.14, 0.78), (0.0, 1.40, 0.54), "Steel_Dark"))
    # Turret ring collar
    segs = 12 if is_lod1 else 24
    hull_parts.append(add_cyl("RingBase", 1.05, 0.98, 0.18, segs, (0.0, 0.0, 1.24), "Steel_Dark"))
    hull_parts.append(add_cyl("RingRace", 0.88, 0.88, 0.12, segs, (0.0, 0.0, 1.34), "Gun_Metal"))

    # Armored louver panel on side of plinth
    hull_parts.append(add_box("BaseVent", (0.14, 0.56, 0.42), (1.38, 0.0, 0.72), "Steel_Dark"))

    # ---- TURRET (pivoted at (0, 0, 1.38)) ----
    turret_pivot = Vector((0.0, 0.0, 1.38))
    turret_parts = []
    # Modern angular 57mm AU-220M / remote armored turret body (front faces -Y)
    t_bot = [
        (-0.88, -0.78),
        (0.88, -0.78),
        (1.06, -0.15),
        (0.95, 1.15),
        (-0.95, 1.15),
        (-1.06, -0.15),
    ]
    t_top = [
        (-0.62, -0.58),
        (0.62, -0.58),
        (0.82, -0.05),
        (0.76, 0.98),
        (-0.76, 0.98),
        (-0.82, -0.05),
    ]
    turret_parts.append(add_tapered_prism("TurretShell", t_bot, t_top, 1.38, 2.26, "Paint_Tan"))
    # Rear ammo bustle magazine with blowout panels
    turret_parts.append(
        add_box("Bustle", (1.52, 0.78, 0.62), (0.0, 1.38, 1.88), "Paint_Olive", bevel=0.04)
    )
    turret_parts.append(
        add_box("BlowoutPanelL", (0.56, 0.56, 0.06), (-0.36, 1.38, 2.20), "Steel_Dark")
    )
    turret_parts.append(
        add_box("BlowoutPanelR", (0.56, 0.56, 0.06), (0.36, 1.38, 2.20), "Steel_Dark")
    )
    # Armored gun mantlet housing (front cheeks)
    turret_parts.append(
        add_box("MantletCowl", (0.72, 0.52, 0.52), (0.0, -0.82, 1.82), "Paint_Olive", bevel=0.04)
    )
    # Side smoke grenade launchers (3 tubes per side)
    for side in (-1.0, 1.0):
        for k in range(3):
            turret_parts.append(
                add_cyl(
                    f"Smoke_{side}_{k}",
                    0.045,
                    0.045,
                    0.26,
                    8,
                    (side * 0.94, -0.35 + k * 0.14, 1.84 + k * 0.05),
                    "Steel_Dark",
                    rot_deg=(55, 0, side * -25),
                )
            )
    # Kitbashed ERA side armor bricks
    for side in (-1.0, 1.0):
        for k in range(3):
            era = kit_part(
                kit,
                [("era_block1_143", "Paint_Olive")],
                f"ERA_{side}_{k}",
                0.62,
                (0, 0, 90 if side > 0 else -90),
                (side * 0.98, 0.05 + k * 0.34, 1.78),
                decimate_tris=40 if is_lod1 else 90,
            )
            if era:
                turret_parts.append(era)
    # Kitbashed CITV commander's sight on turret roof
    citv = kit_part(
        kit,
        [
            ("rotating_commanders_sight_base_218", "Paint_Tan"),
            ("rotating_commanders_sight_main_221", "Paint_Olive"),
            ("rotating_commanders_sight_optics_box_223", "Steel_Dark"),
            ("rotating_commanders_sight_optics_222", "Lens"),
        ],
        "TurretCITV",
        0.58,
        (0, 0, 180),
        (0.42, 0.15, 2.48),
        decimate_tris=180 if is_lod1 else 450,
    )
    if citv:
        turret_parts.append(citv)
    # Kitbashed roof hatch
    hatch = kit_part(
        kit,
        [
            ("hatch_01_main_50", "Paint_Tan"),
            ("hatch_01_hinge_48", "Steel_Dark"),
        ],
        "TurretHatch",
        0.52,
        (0, 0, 0),
        (-0.34, 0.25, 2.28),
        decimate_tris=80 if is_lod1 else 180,
    )
    if hatch:
        turret_parts.append(hatch)
    # Radio whip antenna
    turret_parts.append(
        add_cyl("AntBase", 0.05, 0.03, 0.16, 8, (-0.58, 1.05, 2.34), "Steel_Dark")
    )
    turret_parts.append(
        add_cyl("AntWhip", 0.018, 0.008, 1.05, 6, (-0.58, 1.05, 2.92), "Steel_Dark")
    )

    # ---- GUN (child of Turret, pivoted at trunnion (0, -0.78, 1.82)) ----
    gun_pivot = Vector((0.0, -0.78, 1.82))
    gun_parts = []
    # Mantlet trunnion block
    gun_parts.append(
        add_box("Trunnion", (0.56, 0.44, 0.38), (0.0, -0.82, 1.82), "Steel_Dark", bevel=0.03)
    )
    # Kitbashed 57mm main gun barrel from 120mm_tank_gun parts, aligned along -Y!
    kit_gun = ktg.extract_kit_assembly(
        kit,
        [
            ("120mm_tank_gun_bellows_33", "Steel_Dark"),
            ("120mm_tank_gun_sleeves_38", "Paint_Tan"),
            ("120mm_tank_gun_fume_extractor_35", "Paint_Olive"),
            ("120mm_tank_gun_mirror_ shroud_36", "Steel_Dark"),
            ("120mm_tank_gun_muzzle_37", "Gun_Metal"),
            ("120mm_tank_gun_bolts_34", "Steel_Dark"),
        ],
        "MainCannon",
        decimate_tris=420 if is_lod1 else 1200,
    )
    if kit_gun is not None:
        mn, mx = ktg.world_bbox(kit_gun)
        # In kit, gun long axis is Y; check extents to orient muzzle toward -Y.
        ext = mx - mn
        barrel_len = 2.25
        if ext.y >= ext.x and ext.y >= ext.z:
            sy = barrel_len / max(ext.y, 0.01)
            sx = 0.24 / max(ext.x, 0.01)
            sz = 0.24 / max(ext.z, 0.01)
            ktg.place_assembly(kit_gun, (sx, sy, sz), (0, 0, 0), (0.0, -0.78 - barrel_len * 0.5, 1.82))
        else:
            sx = barrel_len / max(ext.x, 0.01)
            sy = 0.24 / max(ext.y, 0.01)
            sz = 0.24 / max(ext.z, 0.01)
            ktg.place_assembly(kit_gun, (sx, sy, sz), (0, 0, 90), (0.0, -0.78 - barrel_len * 0.5, 1.82))
        gun_parts.append(kit_gun)
    # Muzzle brake & dark bore + coaxial 7.62mm MG barrel
    gun_parts.append(
        add_box("MuzzleBrake", (0.16, 0.24, 0.15), (0.0, -2.98, 1.82), "Gun_Metal", bevel=0.02)
    )
    gun_parts.append(
        add_cyl("BoreCap", 0.05, 0.05, 0.04, 10, (0.0, -3.10, 1.82), "Bore", rot_deg=(90, 0, 0))
    )
    gun_parts.append(
        add_cyl(
            "CoaxMG", 0.024, 0.022, 0.95, 8, (0.20, -1.35, 1.84), "Gun_Metal", rot_deg=(90, 0, 0)
        )
    )
    muzzle_pt = Vector((0.0, -3.12, 1.82))

    cleanup_kit(kit_objs)

    hull_obj = join_objects(hull_parts, "Hull", Vector((0, 0, 0)), bake=True, dust_cap=2.4)
    turret_obj = join_objects(turret_parts, "Turret", turret_pivot, bake=True, dust_cap=2.4)
    gun_obj = join_objects(gun_parts, "Gun", gun_pivot, bake=True, dust_cap=2.4)

    if is_lod1:
        decimate_obj(hull_obj, 0.45)
        decimate_obj(turret_obj, 0.45)
        decimate_obj(gun_obj, 0.45)

    hull_obj.location = Vector((0, 0, 0))
    turret_obj.location = turret_pivot
    gun_obj.parent = turret_obj
    gun_obj.location = gun_pivot - turret_pivot

    muzzle = bpy.data.objects.new("Muzzle", None)
    bpy.context.collection.objects.link(muzzle)
    muzzle.parent = gun_obj
    muzzle.location = muzzle_pt - gun_pivot

    bpy.context.view_layer.update()
    size_m, _, _ = measure_gltf_bounds([hull_obj, turret_obj, gun_obj])
    dst = STRUCT_DIR / f"guard_turret_{suffix}.glb"
    copyright_text = (
        "Original base/turret geometry for Aegis Protocol kitbashed with Military Landvehicle "
        "Kit 1.2 by britdawgmasterfunk (Sketchfab, CC BY 4.0)."
    )
    export_glb([hull_obj, turret_obj, gun_obj, muzzle], dst, copyright_text)
    tris = ktg.count_tris(hull_obj) + ktg.count_tris(turret_obj) + ktg.count_tris(gun_obj)
    print(f"OK guard_turret_{suffix}: {tris} tris, size_m={size_m}")
    return size_m, tris


# ==============================================================================
# 2. REPAIR DEPOT (Open Drive-On Service Bay + Overhead Gantry Crane + Workshop)
#    Forward in Blender: -Y (glTF +Z = open drive-in front)
# ==============================================================================
def build_repair_depot(kit_path, suffix):
    is_lod1 = suffix == "lod1"
    st.clear_scene()
    kit_objs, kit = load_kit(kit_path)
    parts = []
    segs = 10 if is_lod1 else 18

    # 1. Heavy concrete apron slab (11.6 x 11.6 m, thickness 0.24 m)
    parts.append(add_box("ConcretePad", (11.6, 11.6, 0.24), (0.0, 0.0, 0.12), "Paint_Sand", bevel=0.04))
    # Recessed oil/drainage grate in center drive-on bay (y in [-5.0, 1.5])
    parts.append(add_box("DrainPit", (3.6, 4.8, 0.04), (0.0, -1.6, 0.245), "Steel_Dark"))
    for i in range(7):
        parts.append(
            add_box(f"GrateBar_{i}", (3.4, 0.12, 0.05), (0.0, -3.7 + i * 0.7, 0.255), "Gun_Metal")
        )
    # Yellow hazard bay lane markings (left, right, front edge)
    for side in (-1.0, 1.0):
        parts.append(add_box(f"LaneStripe_{side}", (0.28, 6.2, 0.04), (side * 3.1, -1.6, 0.255), "Band_Yellow"))
        # Corner yellow safety bollards along bay entrance
        for by in (-4.8, -1.8, 1.2):
            parts.append(add_cyl(f"Bollard_{side}_{by}", 0.14, 0.14, 0.95, 8, (side * 3.55, by, 0.70), "Band_Yellow"))
            parts.append(add_cyl(f"BollardTop_{side}_{by}", 0.145, 0.145, 0.14, 8, (side * 3.55, by, 1.12), "Hazard_Black"))

    # 2. Overhead Steel Portal Gantry Crane spanning the drive-on bay (high clearance z = 4.6 m!)
    for side in (-1.0, 1.0):
        # Twin vertical steel legs + diagonal braces at y = -4.2 and y = 0.8
        for ly in (-4.0, 0.6):
            parts.append(add_box(f"GantryCol_{side}_{ly}", (0.38, 0.38, 4.6), (side * 4.2, ly, 2.54), "Steel_Dark"))
            parts.append(add_box(f"GantryFoot_{side}_{ly}", (0.72, 0.72, 0.22), (side * 4.2, ly, 0.35), "Band_Yellow"))
        # Longitudinal gantry rail beams (weathered dark steel; safety yellow reserved for floor lanes/hooks)
        parts.append(add_box(f"GantryRail_{side}", (0.34, 5.8, 0.48), (side * 4.2, -1.7, 4.86), "Steel_Dark"))
        # Side diagonal sway braces
        parts.append(
            add_box(f"SideBraceA_{side}", (0.16, 2.6, 0.16), (side * 4.2, -3.0, 3.85), "Steel_Dark", rot_deg=(40, 0, 0))
        )
        parts.append(
            add_box(f"SideBraceB_{side}", (0.16, 2.6, 0.16), (side * 4.2, -0.4, 3.85), "Steel_Dark", rot_deg=(-40, 0, 0))
        )
    # Cross-bay twin weathered steel crane bridge girders with narrow hazard end accents (at y = -1.9)
    for dy in (-0.36, 0.36):
        parts.append(add_box(f"BridgeGirder_{dy}", (9.2, 0.32, 0.56), (0.0, -1.9 + dy, 5.28), "Paint_Drab", bevel=0.02))
        # Narrow hazard warning bands near girder ends only
        for hx in (-3.6, 3.6):
            parts.append(add_box(f"HazardBand_{dy}_{hx}", (0.45, 0.35, 0.58), (hx, -1.9 + dy, 5.28), "Band_Yellow"))
    # Overhead winch trolley & chain hook
    parts.append(add_box("HoistTrolley", (1.35, 1.25, 0.62), (0.35, -1.9, 5.12), "Steel_Dark", bevel=0.03))
    parts.append(add_cyl("WinchDrum", 0.26, 0.26, 0.85, segs, (0.35, -1.9, 4.80), "Gun_Metal", rot_deg=(0, 90, 0)))
    parts.append(add_cyl("HoistCable", 0.035, 0.035, 1.35, 6, (0.35, -1.9, 4.05), "Steel_Dark"))
    parts.append(add_box("HookBlock", (0.32, 0.24, 0.34), (0.35, -1.9, 3.35), "Band_Yellow"))
    # Front overhead steel cross-tie beam & floodlight banks bolted directly to it
    parts.append(add_box("FrontTieBeam", (8.7, 0.24, 0.30), (0.0, -4.0, 4.86), "Steel_Dark"))
    for fx in (-2.2, 2.2):
        parts.append(add_box(f"FloodHousing_{fx}", (0.75, 0.28, 0.24), (fx, -4.16, 4.78), "Steel_Dark"))
        parts.append(add_box(f"FloodLens_{fx}", (0.64, 0.08, 0.16), (fx, -4.28, 4.75), "Lamp"))
    for bx in (-4.2, 4.2):
        beacon = kit_part(
            kit,
            [("beacon_light_01_frame_68", "Steel_Dark"), ("beacon_light_01_lense_69", "Lamp")],
            f"GantryBeacon_{bx}",
            0.55,
            (0, 0, 0),
            (bx, -4.1, 5.25),
            decimate_tris=60 if is_lod1 else 140,
        )
        if beacon:
            parts.append(beacon)

    # 3. Rear Armored Maintenance Workshop Hall (y in [2.0, 5.4], keeps front bay completely clear!)
    parts.append(add_box("WorkshopBody", (10.6, 3.3, 3.6), (0.0, 3.7, 2.04), "Paint_Tan", bevel=0.05))
    # Sloped corrugated metal roof with overhang
    parts.append(
        add_box("WorkshopRoof", (11.2, 3.9, 0.24), (0.0, 3.65, 3.96), "Paint_Olive", rot_deg=(6, 0, 0))
    )
    for rx in range(-5, 6):
        parts.append(
            add_box(f"RoofRib_{rx}", (0.14, 3.85, 0.10), (rx * 1.0, 3.65, 4.10), "Steel_Dark", rot_deg=(6, 0, 0))
        )
    # Twin recessed dark service bay doors facing the repair pad (-Y)
    for dx in (-2.5, 2.5):
        parts.append(add_box(f"BayFrame_{dx}", (3.2, 0.24, 2.85), (dx, 2.04, 1.66), "Steel_Dark"))
        parts.append(add_box(f"BayInterior_{dx}", (2.8, 0.16, 2.55), (dx, 2.08, 1.54), "Bore"))
        parts.append(add_box(f"BayHeader_{dx}", (3.2, 0.26, 0.24), (dx, 2.02, 3.04), "Band_Yellow"))
    # Rooftop HVAC / compressor unit & exhaust stacks
    parts.append(add_box("RoofHVAC", (2.2, 1.4, 0.85), (-2.4, 3.8, 4.46), "Steel_Dark", bevel=0.04))
    parts.append(add_box("RoofGen", (2.0, 1.3, 0.80), (2.6, 3.8, 4.42), "Paint_Olive", bevel=0.04))
    for vx in (-2.4, 2.6):
        parts.append(add_box(f"RoofGrille_{vx}", (1.5, 0.10, 0.55), (vx, 3.12, 4.46), "Gun_Metal"))
    parts.append(add_cyl("GenStackA", 0.12, 0.12, 0.95, 8, (3.4, 3.9, 5.15), "Steel_Dark"))
    parts.append(add_cyl("GenStackB", 0.12, 0.12, 0.80, 8, (3.0, 3.9, 5.08), "Steel_Dark"))

    # 4. Side Logistics: Spare Tank Roadwheels, Armored Tires, Oil Drums, Tool Bench & Crates
    # Left side (x = -4.95): stacked spare tank roadwheels & oil drums
    for k in range(3):
        rw = kit_part(
            kit,
            [
                ("tank_roadwheel_01_main_a_242", "Paint_Olive"),
                ("tank_roadwheel_01_rubber_a_245", "Rubber"),
                ("tank_roadwheel_01_hub_bolts_241", "Steel_Dark"),
            ],
            f"SpareRoadwheel_{k}",
            0.72,
            (0, 0, 0),
            (-4.95, -2.6 + k * 0.95, 0.56),
            decimate_tris=120 if is_lod1 else 320,
        )
        if rw:
            parts.append(rw)
    for k in range(3):
        parts.append(
            add_cyl(f"OilDrum_{k}", 0.34, 0.34, 0.96, segs, (-4.95, 0.3 + k * 0.72, 0.72), "Paint_Olive")
        )
    # Right side (x = +4.95): spare armored truck wheels & supply crates + pioneer tools
    for k in range(2):
        tw = kit_part(
            kit,
            [("apc_wheel_tyre_8", "Rubber"), ("apc_wheel_main_7", "Paint_Tan")],
            f"SpareTire_{k}",
            0.78,
            (0, 90, 0),
            (5.05, -2.8 + k * 1.15, 0.52),
            decimate_tris=120 if is_lod1 else 320,
        )
        if tw:
            parts.append(tw)
    parts.append(add_box("CrateA", (1.1, 1.5, 0.82), (4.95, -0.3, 0.65), "Paint_Drab", bevel=0.03))
    parts.append(add_box("CrateB", (0.95, 1.2, 0.68), (4.95, 1.0, 0.58), "Paint_Tan", bevel=0.03))
    parts.append(add_box("CrateTop", (0.85, 0.95, 0.55), (4.95, -0.3, 1.34), "Canvas", rot_deg=(0, 0, 14)))
    if not is_lod1:
        hammer = kit_part(
            kit,
            [("sledge_hammer_handle_46", "Paint_Drab"), ("sledge_hammer_head_47", "Steel_Dark")],
            "BenchHammer",
            0.75,
            (0, 90, 20),
            (4.65, 1.0, 1.0),
            decimate_tris=120,
        )
        if hammer:
            parts.append(hammer)

    cleanup_kit(kit_objs)
    depot_obj = join_objects(parts, "RepairDepot", Vector((0, 0, 0)), bake=True, dust_cap=3.5)
    if is_lod1:
        decimate_obj(depot_obj, 0.45)

    bpy.context.view_layer.update()
    size_m, _, _ = measure_gltf_bounds([depot_obj])
    dst = STRUCT_DIR / f"repair_depot_{suffix}.glb"
    copyright_text = (
        "Original field repair depot and gantry crane geometry for Aegis Protocol kitbashed with "
        "Military Landvehicle Kit 1.2 by britdawgmasterfunk (Sketchfab, CC BY 4.0)."
    )
    export_glb([depot_obj], dst, copyright_text)
    tris = ktg.count_tris(depot_obj)
    print(f"OK repair_depot_{suffix}: {tris} tris, size_m={size_m}")
    return size_m, tris


# ==============================================================================
# 3A. US POINT DEFENSE: LAND-BASED PHALANX C-RAM
#     Hierarchy: Hull, Turret (child: Gun (child: Muzzle))
# ==============================================================================
def build_point_defense_us(kit_path, suffix):
    is_lod1 = suffix == "lod1"
    st.clear_scene()
    kit_objs, kit = load_kit(kit_path)
    segs = 12 if is_lod1 else 24

    # ---- HULL: Armored skid/trailer base + 4 hydraulic stabilizer jacks + generator ----
    hull_parts = []
    hull_parts.append(add_box("SkidDeck", (2.6, 3.2, 0.34), (0.0, 0.15, 0.44), "Paint_Tan", bevel=0.04))
    hull_parts.append(add_box("SkidFrame", (2.2, 2.9, 0.24), (0.0, 0.15, 0.24), "Steel_Dark"))
    # 4 Outrigger stabilizer legs + ground pads
    for sx in (-1.0, 1.0):
        for sy in (-1.0, 1.0):
            hull_parts.append(
                add_box(f"OutArm_{sx}_{sy}", (0.75, 0.22, 0.18), (sx * 1.48, 0.15 + sy * 1.38, 0.42), "Steel_Dark", rot_deg=(0, 0, sx * sy * 32))
            )
            hull_parts.append(
                add_cyl(f"OutJack_{sx}_{sy}", 0.10, 0.10, 0.46, 8, (sx * 1.72, 0.15 + sy * 1.54, 0.24), "Gun_Metal")
            )
            hull_parts.append(
                add_box(f"OutFoot_{sx}_{sy}", (0.42, 0.42, 0.08), (sx * 1.72, 0.15 + sy * 1.54, 0.04), "Steel_Dark")
            )
    # Rear generator cabinet & louver
    hull_parts.append(add_box("GenBox", (1.65, 0.95, 0.88), (0.0, 1.25, 1.02), "Paint_Sand", bevel=0.03))
    vent = kit_part(
        kit,
        [("vent_01_198", "Steel_Dark")],
        "GenVent",
        0.52,
        (90, 0, 180),
        (0.0, 1.75, 1.04),
        decimate_tris=60 if is_lod1 else 160,
    )
    if vent:
        hull_parts.append(vent)
    beacon = kit_part(
        kit,
        [("beacon_light_01_frame_68", "Steel_Dark"), ("beacon_light_01_lense_69", "Lamp")],
        "CramBeacon",
        0.35,
        (0, 0, 0),
        (0.65, 1.25, 1.55),
        decimate_tris=50 if is_lod1 else 120,
    )
    if beacon:
        hull_parts.append(beacon)
    # Cylindrical mount pedestal
    hull_parts.append(add_cyl("MountBase", 0.92, 0.82, 0.48, segs, (0.0, -0.22, 0.85), "Paint_Tan"))
    hull_parts.append(add_cyl("MountRing", 0.78, 0.78, 0.12, segs, (0.0, -0.22, 1.12), "Steel_Dark"))

    # ---- TURRET: Iconic Phalanx tall cylindrical radome ("R2-D2") + barbette + ammo drum + FLIR ----
    turret_pivot = Vector((0.0, -0.22, 1.16))
    turret_parts = []
    # Rotating barbette fork cheeks
    turret_parts.append(add_box("BarbetteBase", (1.36, 1.24, 0.34), (0.0, -0.22, 1.33), "Paint_Sand", bevel=0.04))
    for side in (-1.0, 1.0):
        turret_parts.append(
            add_box(f"BarbetteCheek_{side}", (0.28, 0.92, 1.02), (side * 0.62, -0.18, 1.92), "Paint_Tan", bevel=0.03)
        )
    # Iconic Phalanx cylindrical white/light-tan Ku-band radome + rounded dome top
    turret_parts.append(
        add_cyl("PhalanxRadome", 0.48, 0.48, 1.38, segs, (0.0, -0.14, 2.48), "Rocket_White")
    )
    turret_parts.append(
        add_dome("PhalanxCap", 0.48, segs, 6 if is_lod1 else 10, (0.0, -0.14, 3.17), "Rocket_White")
    )
    # Dark collar band around radome base
    turret_parts.append(
        add_cyl("RadomeCollar", 0.51, 0.51, 0.14, segs, (0.0, -0.14, 1.82), "Steel_Dark")
    )
    # Slung cylindrical 20mm ammunition drum underneath front of turret
    turret_parts.append(
        add_cyl("AmmoDrum", 0.42, 0.42, 0.88, segs, (0.0, -0.58, 1.56), "Paint_Olive", rot_deg=(90, 0, 0))
    )
    # Side-mounted FLIR electro-optical sensor ball from Sketchfab kit
    flir = kit_part(
        kit,
        [
            ("rotating_sight_cluster_base_178", "Steel_Dark"),
            ("rotating_sight_cluster_ball_177", "Paint_Tan"),
            ("rotating_sight_cluster_sensors_181", "Steel_Dark"),
            ("rotating_sight_cluster_sensors_lense_182", "Lens"),
        ],
        "CramFLIR",
        0.52,
        (0, 0, 180),
        (0.88, -0.30, 2.28),
        decimate_tris=180 if is_lod1 else 450,
    )
    if flir:
        turret_parts.append(flir)

    # ---- GUN: 6-barrel M61A1 Vulcan rotary Gatling cannon (child of Turret) ----
    gun_pivot = Vector((0.0, -0.68, 1.98))
    gun_parts = []
    # Gun breech & shroud
    gun_parts.append(
        add_box("VulcanShroud", (0.36, 0.55, 0.36), (0.0, -0.78, 1.98), "Steel_Dark", rot_deg=(-18, 0, 0), bevel=0.02)
    )
    # 6 distinct rotary barrels pointing forward (-Y) and angled up 18 deg for AA silhouette
    pitch = math.radians(18.0)
    dir_v = Vector((0.0, -math.cos(pitch), math.sin(pitch)))
    up_v = Vector((0.0, math.sin(pitch), math.cos(pitch)))
    right_v = Vector((1.0, 0.0, 0.0))
    b_len = 1.75
    b_start = gun_pivot + dir_v * 0.25
    b_mid = b_start + dir_v * (b_len * 0.5)
    b_segs = 6 if is_lod1 else 8
    for i in range(6):
        ang = math.radians(60.0 * i)
        radial = right_v * (math.cos(ang) * 0.082) + up_v * (math.sin(ang) * 0.082)
        gun_parts.append(
            add_cyl(
                f"VulcanBarrel_{i}",
                0.024,
                0.024,
                b_len,
                b_segs,
                tuple(b_mid + radial),
                "Gun_Metal",
                rot_deg=(90.0 - 18.0, 0, 0),
            )
        )
    # 3 circular barrel-clamp rings along the Gatling bundle
    for frac in (0.28, 0.62, 0.94):
        c_pos = b_start + dir_v * (b_len * frac)
        gun_parts.append(
            add_cyl(
                f"Clamp_{frac:.2f}",
                0.125,
                0.125,
                0.08,
                segs,
                tuple(c_pos),
                "Steel_Dark",
                rot_deg=(90.0 - 18.0, 0, 0),
            )
        )
    muzzle_pt = b_start + dir_v * (b_len + 0.06)

    cleanup_kit(kit_objs)
    hull_obj = join_objects(hull_parts, "Hull", Vector((0, 0, 0)), bake=True, dust_cap=2.4)
    turret_obj = join_objects(turret_parts, "Turret", turret_pivot, bake=True, dust_cap=2.4)
    gun_obj = join_objects(gun_parts, "Gun", gun_pivot, bake=True, dust_cap=2.4)

    if is_lod1:
        decimate_obj(hull_obj, 0.45)
        decimate_obj(turret_obj, 0.45)
        decimate_obj(gun_obj, 0.50)

    hull_obj.location = Vector((0, 0, 0))
    turret_obj.location = turret_pivot
    gun_obj.parent = turret_obj
    gun_obj.location = gun_pivot - turret_pivot

    muzzle = bpy.data.objects.new("Muzzle", None)
    bpy.context.collection.objects.link(muzzle)
    muzzle.parent = gun_obj
    muzzle.location = muzzle_pt - gun_pivot

    bpy.context.view_layer.update()
    size_m, _, _ = measure_gltf_bounds([hull_obj, turret_obj, gun_obj])
    dst = STRUCT_DIR / f"point_defense_us_{suffix}.glb"
    copyright_text = (
        "Original Phalanx C-RAM geometry for Aegis Protocol kitbashed with Military Landvehicle "
        "Kit 1.2 by britdawgmasterfunk (Sketchfab, CC BY 4.0)."
    )
    export_glb([hull_obj, turret_obj, gun_obj, muzzle], dst, copyright_text)
    tris = ktg.count_tris(hull_obj) + ktg.count_tris(turret_obj) + ktg.count_tris(gun_obj)
    print(f"OK point_defense_us_{suffix}: {tris} tris, size_m={size_m}")
    return size_m, tris


# ==============================================================================
# 3B. RUSSIA POINT DEFENSE: TOR-M2 SAM EMPLACEMENT
#     Hierarchy: Hull, Turret (child: Gun (child: Muzzle))
# ==============================================================================
def build_point_defense_ru(kit_path, suffix):
    is_lod1 = suffix == "lod1"
    st.clear_scene()
    kit_objs, kit = load_kit(kit_path)
    segs = 12 if is_lod1 else 20

    # ---- HULL: Armored octagonal firing pad + generator box ----
    hull_parts = []
    oct_bot = [
        (math.cos(math.radians(22.5 + 45 * i)) * 1.90, math.sin(math.radians(22.5 + 45 * i)) * 1.90)
        for i in range(8)
    ]
    oct_top = [(x * 0.86, y * 0.86) for x, y in oct_bot]
    hull_parts.append(add_tapered_prism("TorBase", oct_bot, oct_top, 0.0, 0.72, "Paint_Green"))
    hull_parts.append(add_cyl("TorRing", 1.18, 1.12, 0.16, segs, (0.0, 0.0, 0.80), "Steel_Dark"))
    hull_parts.append(add_box("TorGen", (1.35, 0.68, 0.56), (0.0, 1.32, 0.64), "Paint_Olive", bevel=0.03))
    hull_parts.append(add_box("TorGenGrille", (0.92, 0.08, 0.34), (0.0, 1.66, 0.64), "Steel_Dark"))
    hull_parts.append(add_cyl("TorExhaustPipe", 0.08, 0.08, 0.45, 8, (0.58, 1.46, 0.98), "Gun_Metal"))

    # ---- TURRET: Angular Tor-M2 vertical-launch missile module + top search radar ----
    turret_pivot = Vector((0.0, 0.0, 0.88))
    turret_parts = []
    t_bot = [
        (-1.05, -0.95),
        (1.05, -0.95),
        (1.22, 0.10),
        (1.08, 1.25),
        (-1.08, 1.25),
        (-1.22, 0.10),
    ]
    t_top = [
        (-0.88, -0.72),
        (0.88, -0.72),
        (1.02, 0.12),
        (0.92, 1.10),
        (-0.92, 1.10),
        (-1.02, 0.12),
    ]
    turret_parts.append(add_tapered_prism("TorTurretBody", t_bot, t_top, 0.88, 2.28, "Paint_Olive"))
    # 8 Vertical SAM missile launch tube hatches (2 rows x 4 columns on turret deck)
    for row in (-1, 1):
        for col in (-1.5, -0.5, 0.5, 1.5):
            turret_parts.append(
                add_cyl(
                    f"VLS_{row}_{col}",
                    0.15,
                    0.15,
                    0.12,
                    10,
                    (col * 0.36, 0.15 + row * 0.34, 2.34),
                    "Steel_Dark",
                )
            )
            turret_parts.append(
                add_cyl(
                    f"VLSCap_{row}_{col}",
                    0.12,
                    0.12,
                    0.06,
                    10,
                    (col * 0.36, 0.15 + row * 0.34, 2.41),
                    "Paint_Green",
                )
            )
    # Top-rear rotating Search Radar Mast & iconic Tor curved bar antenna
    turret_parts.append(add_cyl("SearchMast", 0.24, 0.20, 0.72, segs, (0.0, 0.88, 2.64), "Paint_Green"))
    turret_parts.append(
        add_box("SearchBarMain", (2.10, 0.22, 0.42), (0.0, 0.88, 3.16), "Radar", bevel=0.03)
    )
    for sx in (-1.02, 1.02):
        turret_parts.append(
            add_box(f"SearchBarWing_{sx}", (0.36, 0.20, 0.38), (sx * 1.14, 0.80, 3.16), "Radar", rot_deg=(0, 0, sx * -18))
        )
    # Kitbashed commander optical tracker on side roof
    opt = kit_part(
        kit,
        [
            ("rotating_commanders_sight_base_218", "Paint_Green"),
            ("rotating_commanders_sight_main_221", "Paint_Olive"),
            ("rotating_commanders_sight_optics_222", "Lens"),
        ],
        "TorOptics",
        0.52,
        (0, 0, 180),
        (0.76, -0.42, 2.46),
        decimate_tris=140 if is_lod1 else 360,
    )
    if opt:
        turret_parts.append(opt)
    # Kitbashed side hatch
    hatch = kit_part(
        kit,
        [("hatch_03_main_57", "Paint_Green"), ("hatch_03_hinges_56", "Steel_Dark")],
        "TorHatch",
        0.52,
        (90, 0, 90),
        (-1.12, 0.25, 1.56),
        decimate_tris=60 if is_lod1 else 160,
    )
    if hatch:
        turret_parts.append(hatch)

    # ---- GUN: Front sloped phased-array Engagement Radar Dish + optical tracker + launch muzzle ----
    gun_pivot = Vector((0.0, -0.88, 1.78))
    gun_parts = []
    # Distinctive circular/octagonal sloped phased-array engagement radar on front face (-Y)
    gun_parts.append(
        add_cyl(
            "TrackRadarBacking",
            0.62,
            0.56,
            0.22,
            segs,
            (0.0, -1.04, 1.88),
            "Paint_Green",
            rot_deg=(68, 0, 0),
        )
    )
    gun_parts.append(
        add_cyl(
            "TrackRadarFace",
            0.54,
            0.54,
            0.08,
            segs,
            (0.0, -1.12, 1.92),
            "Radar",
            rot_deg=(68, 0, 0),
        )
    )
    # Side missile-guidance optical box
    gun_parts.append(
        add_box("TrackOpticBox", (0.28, 0.34, 0.28), (-0.72, -0.96, 2.02), "Steel_Dark", bevel=0.02)
    )
    gun_parts.append(add_box("TrackOpticLens", (0.20, 0.06, 0.18), (-0.72, -1.13, 2.02), "Lens"))
    # Muzzle at front-top above VLS bay so tracers/missiles launch cleanly
    muzzle_pt = Vector((0.0, -1.25, 2.38))

    cleanup_kit(kit_objs)
    hull_obj = join_objects(hull_parts, "Hull", Vector((0, 0, 0)), bake=True, dust_cap=2.4)
    turret_obj = join_objects(turret_parts, "Turret", turret_pivot, bake=True, dust_cap=2.4)
    gun_obj = join_objects(gun_parts, "Gun", gun_pivot, bake=True, dust_cap=2.4)

    if is_lod1:
        decimate_obj(hull_obj, 0.45)
        decimate_obj(turret_obj, 0.45)
        decimate_obj(gun_obj, 0.45)

    hull_obj.location = Vector((0, 0, 0))
    turret_obj.location = turret_pivot
    gun_obj.parent = turret_obj
    gun_obj.location = gun_pivot - turret_pivot

    muzzle = bpy.data.objects.new("Muzzle", None)
    bpy.context.collection.objects.link(muzzle)
    muzzle.parent = gun_obj
    muzzle.location = muzzle_pt - gun_pivot

    bpy.context.view_layer.update()
    size_m, _, _ = measure_gltf_bounds([hull_obj, turret_obj, gun_obj])
    dst = STRUCT_DIR / f"point_defense_ru_{suffix}.glb"
    copyright_text = (
        "Original Tor-M2 emplacement geometry for Aegis Protocol kitbashed with Military "
        "Landvehicle Kit 1.2 by britdawgmasterfunk (Sketchfab, CC BY 4.0)."
    )
    export_glb([hull_obj, turret_obj, gun_obj, muzzle], dst, copyright_text)
    tris = ktg.count_tris(hull_obj) + ktg.count_tris(turret_obj) + ktg.count_tris(gun_obj)
    print(f"OK point_defense_ru_{suffix}: {tris} tris, size_m={size_m}")
    return size_m, tris


# ==============================================================================
# 4. MAP PROPS: CIVILIAN CARS, LAMP POST, RUINED BUILDINGS
# ==============================================================================
def _make_pickup_parts(paint_mat):
    p = []
    # Lower chassis & bed (length 4.7m along Y, front -Y)
    p.append(add_box("PickupBody", (1.82, 4.65, 0.68), (0.0, 0.0, 0.66), paint_mat, bevel=0.06))
    # Hood slightly lower & tapered
    p.append(add_box("PickupHood", (1.76, 1.38, 0.22), (0.0, -1.60, 1.04), paint_mat, bevel=0.05))
    # Cab & tinted glass greenhouse
    p.append(add_box("PickupCab", (1.68, 1.48, 0.68), (0.0, -0.25, 1.34), paint_mat, bevel=0.06))
    p.append(add_box("PickupWindshield", (1.56, 0.14, 0.52), (0.0, -0.96, 1.34), "Window", rot_deg=(24, 0, 0)))
    p.append(add_box("PickupSideGlass", (1.70, 1.24, 0.46), (0.0, -0.24, 1.34), "Window"))
    # Open pickup bed recess & dark liner
    p.append(add_box("PickupBedLiner", (1.58, 1.85, 0.10), (0.0, 1.34, 0.98), "Charge_Black"))
    for sx in (-0.84, 0.84):
        p.append(add_box(f"BedSide_{sx}", (0.14, 1.95, 0.34), (sx, 1.34, 1.12), paint_mat))
    p.append(add_box("Tailgate", (1.82, 0.14, 0.34), (0.0, 2.26, 1.12), paint_mat))
    # Front/rear bumpers, grille, headlights & taillights
    p.append(add_box("FrontBumper", (1.88, 0.22, 0.26), (0.0, -2.32, 0.46), "Steel_Dark", bevel=0.03))
    p.append(add_box("RearBumper", (1.86, 0.20, 0.24), (0.0, 2.34, 0.46), "Steel_Dark", bevel=0.03))
    p.append(add_box("Grille", (1.05, 0.08, 0.32), (0.0, -2.33, 0.82), "Charge_Black"))
    for sx in (-0.68, 0.68):
        p.append(add_box(f"Headlight_{sx}", (0.34, 0.08, 0.20), (sx, -2.33, 0.84), "Lamp"))
        p.append(add_box(f"Taillight_{sx}", (0.28, 0.08, 0.22), (sx, 2.34, 0.86), "Lamp_Red"))
    # 4 Wheels
    for sx in (-0.86, 0.86):
        for sy in (-1.45, 1.40):
            p.append(add_cyl(f"Tire_{sx}_{sy}", 0.38, 0.38, 0.26, 12, (sx, sy, 0.38), "Rubber", rot_deg=(0, 90, 0)))
            p.append(add_cyl(f"Rim_{sx}_{sy}", 0.22, 0.22, 0.28, 10, (sx, sy, 0.38), "Galv_Steel", rot_deg=(0, 90, 0)))
    return p


def _make_sedan_parts(paint_mat):
    p = []
    # Sedan body (length 4.45m along Y, front -Y)
    p.append(add_box("SedanLower", (1.76, 4.42, 0.62), (0.0, 0.0, 0.60), paint_mat, bevel=0.07))
    p.append(add_box("SedanCabin", (1.56, 2.05, 0.56), (0.0, 0.10, 1.16), paint_mat, bevel=0.08))
    p.append(add_box("SedanFrontGlass", (1.44, 0.14, 0.48), (0.0, -0.92, 1.15), "Window", rot_deg=(30, 0, 0)))
    p.append(add_box("SedanRearGlass", (1.44, 0.14, 0.48), (0.0, 1.12, 1.15), "Window", rot_deg=(-30, 0, 0)))
    p.append(add_box("SedanSideGlass", (1.58, 1.66, 0.40), (0.0, 0.10, 1.16), "Window"))
    p.append(add_box("SedanBumperF", (1.80, 0.20, 0.22), (0.0, -2.20, 0.42), "Steel_Dark", bevel=0.03))
    p.append(add_box("SedanBumperR", (1.80, 0.20, 0.22), (0.0, 2.20, 0.42), "Steel_Dark", bevel=0.03))
    for sx in (-0.64, 0.64):
        p.append(add_box(f"SHead_{sx}", (0.32, 0.08, 0.18), (sx, -2.21, 0.74), "Lamp"))
        p.append(add_box(f"STail_{sx}", (0.32, 0.08, 0.18), (sx, 2.21, 0.74), "Lamp_Red"))
    for sx in (-0.82, 0.82):
        for sy in (-1.35, 1.32):
            p.append(add_cyl(f"STire_{sx}_{sy}", 0.34, 0.34, 0.22, 12, (sx, sy, 0.34), "Rubber", rot_deg=(0, 90, 0)))
            p.append(add_cyl(f"SRim_{sx}_{sy}", 0.20, 0.20, 0.24, 10, (sx, sy, 0.34), "Galv_Steel", rot_deg=(0, 90, 0)))
    return p


def build_civilian_car():
    st.clear_scene()
    pickup = join_objects(
        _make_pickup_parts("Car_White"), "Civilian_Pickup", bake=True, grayscale_ao=True
    )
    sedan = join_objects(
        _make_sedan_parts("Car_Beige"), "Civilian_Sedan", bake=True, grayscale_ao=True
    )
    # Keep both centered at origin (MultiMesh extracts each mesh separately).
    bpy.context.view_layer.update()
    size_m, _, _ = measure_gltf_bounds([pickup, sedan])
    dst = PROPS_DIR / "civilian_car.glb"
    export_glb([pickup, sedan], dst, "Original civilian desert vehicle props for Aegis Protocol (CC0).")
    tris = ktg.count_tris(pickup) + ktg.count_tris(sedan)
    print(f"OK civilian_car: {tris} tris (2 variants), size_m={size_m}")
    return size_m, tris


def build_lamp_post():
    st.clear_scene()
    p = []
    # Concrete base plinth
    p.append(add_cyl("Plinth", 0.26, 0.22, 0.55, 8, (0.0, 0.0, 0.275), "Concrete"))
    # Tapered galvanized steel pole (6.2 m tall)
    p.append(add_cyl("Pole", 0.11, 0.065, 5.8, 10, (0.0, 0.0, 3.45), "Galv_Steel"))
    # Angled outreach arm extending along -Y (glTF +Z)
    p.append(add_cyl("Arm", 0.055, 0.045, 1.55, 8, (0.0, -0.68, 6.48), "Galv_Steel", rot_deg=(76, 0, 0)))
    # Cobra-head luminaire housing + glass lens
    p.append(add_box("Luminaire", (0.34, 0.68, 0.18), (0.0, -1.52, 6.66), "Galv_Steel", bevel=0.03))
    p.append(add_box("LumLens", (0.26, 0.52, 0.06), (0.0, -1.52, 6.56), "Lamp"))
    lamp = join_objects(p, "Lamp_Post", bake=True, grayscale_ao=True)
    bpy.context.view_layer.update()
    size_m, _, _ = measure_gltf_bounds([lamp])
    dst = PROPS_DIR / "lamp_post.glb"
    export_glb([lamp], dst, "Original desert street lamp post prop for Aegis Protocol (CC0).")
    tris = ktg.count_tris(lamp)
    print(f"OK lamp_post: {tris} tris, size_m={size_m}")
    return size_m, tris


def _make_ruin_a():
    """Blasted desert concrete compound (~9.0 x 7.0 x 4.2 m) with broken walls, rebar & rubble."""
    p = []
    # Cracked concrete floor slab
    p.append(add_box("FloorSlab", (8.8, 6.8, 0.24), (0.0, 0.0, 0.12), "Concrete_Dark"))
    # Intact rear-left corner walls (stepped jagged heights)
    # West wall (x = -4.2) with two window gaps
    p.append(add_box("WallW_Low", (0.38, 6.6, 1.25), (-4.2, 0.0, 0.86), "Concrete"))
    p.append(add_box("WallW_Pillar1", (0.40, 1.35, 3.85), (-4.2, -2.55, 2.15), "Concrete"))
    p.append(add_box("WallW_Pillar2", (0.40, 1.25, 3.30), (-4.2, 0.0, 1.88), "Concrete"))
    p.append(add_box("WallW_Pillar3", (0.40, 1.45, 2.60), (-4.2, 2.52, 1.54), "Concrete"))
    p.append(add_box("WallW_Lintel", (0.40, 4.4, 0.65), (-4.2, -1.0, 3.72), "Concrete"))
    # North wall (y = 3.2) blown open on right half
    p.append(add_box("WallN_Left", (4.8, 0.38, 3.65), (-1.9, 3.2, 2.06), "Concrete"))
    p.append(add_box("WallN_Stump", (2.6, 0.38, 1.35), (2.9, 3.2, 0.90), "Concrete"))
    # South wall (y = -3.2) blasted low in center
    p.append(add_box("WallS_Left", (3.2, 0.38, 2.85), (-2.7, -3.2, 1.66), "Concrete"))
    p.append(add_box("WallS_Mid", (2.8, 0.38, 0.95), (0.2, -3.2, 0.70), "Plaster_Burnt"))
    p.append(add_box("WallS_Right", (2.4, 0.38, 2.10), (3.1, -3.2, 1.28), "Concrete"))
    # East wall (x = 4.2) shattered down to knee height
    p.append(add_box("WallE_Low", (0.38, 6.2, 0.88), (4.2, 0.0, 0.68), "Concrete_Dark"))
    # Partial collapsed concrete roof slab resting diagonally inside
    p.append(
        add_box("CollapsedRoof", (4.2, 3.6, 0.28), (-1.8, 1.1, 2.55), "Concrete_Dark", rot_deg=(16, -24, 4))
    )
    # Protruding bent steel rebar rods along broken wall tops
    for i, (rx, ry, rz, ang) in enumerate([
        (-4.2, 1.4, 2.95, 18),
        (-4.2, 1.9, 2.92, -12),
        (0.55, 3.2, 3.70, 26),
        (0.55, 3.2, 3.15, -15),
        (-1.1, -3.2, 2.85, 22),
        (2.0, -3.2, 2.15, -24),
    ]):
        p.append(
            add_cyl(f"Rebar_{i}", 0.028, 0.028, 0.95, 6, (rx, ry, rz), "Rust_Steel", rot_deg=(ang, 35, i * 25))
        )
    # Interior & exterior rubble piles (tilted concrete blocks)
    for i, (bx, by, sx, sy, sz, yaw) in enumerate([
        (1.6, 0.8, 1.6, 1.2, 0.72, 22),
        (2.8, -0.9, 1.4, 1.1, 0.65, -35),
        (0.2, -1.8, 1.3, 0.9, 0.52, 14),
        (-0.8, 1.6, 1.5, 1.0, 0.60, 48),
        (3.5, 1.8, 1.2, 1.0, 0.55, -18),
        (4.8, -1.4, 1.1, 0.85, 0.45, 32),
    ]):
        p.append(
            add_box(f"Rubble_{i}", (sx, sy, sz), (bx, by, sz * 0.45), "Rubble", rot_deg=(12, -10, yaw))
        )
    return p


def _make_ruin_b():
    """Shattered two-room desert corner ruin (~7.4 x 6.4 x 3.6 m)."""
    p = []
    p.append(add_box("FloorB", (7.2, 6.2, 0.22), (0.0, 0.0, 0.11), "Concrete_Dark"))
    p.append(add_box("WallA", (7.0, 0.36, 3.35), (0.0, 2.9, 1.90), "Concrete"))
    p.append(add_box("WallB", (0.36, 5.8, 3.10), (-3.4, 0.0, 1.78), "Concrete"))
    # Window cutout pillars on east side
    p.append(add_box("WallC1", (0.36, 2.2, 2.40), (3.4, 1.8, 1.42), "Concrete"))
    p.append(add_box("WallC2", (0.36, 1.8, 1.10), (3.4, -2.0, 0.76), "Plaster_Burnt"))
    # Interior partition wall stump
    p.append(add_box("Partition", (0.30, 3.4, 2.25), (0.2, 1.1, 1.34), "Plaster_Burnt"))
    # Jagged fallen slab & rubble
    p.append(add_box("FallenSlabB", (3.2, 2.6, 0.24), (1.3, -0.6, 0.92), "Concrete_Dark", rot_deg=(-22, 18, 10)))
    for i, (bx, by, sz, yaw) in enumerate([
        (-1.4, -1.6, 0.62, 18),
        (0.4, -2.2, 0.54, -28),
        (2.4, -1.5, 0.58, 42),
        (-2.2, 0.8, 0.50, -14),
    ]):
        p.append(add_box(f"RubbleB_{i}", (1.35, 1.0, sz), (bx, by, sz * 0.45), "Rubble", rot_deg=(14, -8, yaw)))
    for i, (rx, ry, rz) in enumerate([
        (3.4, 0.7, 2.45),
        (-3.4, -2.6, 2.85),
        (0.2, -0.5, 2.35),
    ]):
        p.append(add_cyl(f"RebarB_{i}", 0.026, 0.026, 0.85, 6, (rx, ry, rz), "Rust_Steel", rot_deg=(24, 30, i * 40)))
    return p


def build_ruined_building():
    st.clear_scene()
    ruin_a = join_objects(_make_ruin_a(), "Ruined_Compound_A", bake=True, grayscale_ao=True)
    ruin_b = join_objects(_make_ruin_b(), "Ruined_Corner_B", bake=True, grayscale_ao=True)
    bpy.context.view_layer.update()
    size_m, _, _ = measure_gltf_bounds([ruin_a, ruin_b])
    dst = PROPS_DIR / "ruined_building.glb"
    export_glb([ruin_a, ruin_b], dst, "Original ruined desert building props for Aegis Protocol (CC0).")
    tris = ktg.count_tris(ruin_a) + ktg.count_tris(ruin_b)
    print(f"OK ruined_building: {tris} tris (2 variants), size_m={size_m}")
    return size_m, tris


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    kit_path = None
    only = [
        "guard_turret",
        "repair_depot",
        "point_defense_us",
        "point_defense_ru",
        "civilian_car",
        "lamp_post",
        "ruined_building",
    ]
    i = 0
    while i < len(argv):
        if argv[i] == "--kit" and i + 1 < len(argv):
            kit_path = Path(argv[i + 1])
            i += 2
        elif argv[i] == "--only" and i + 1 < len(argv):
            only = argv[i + 1].split(",")
            i += 2
        else:
            i += 1
    if kit_path is None or not kit_path.exists():
        raise SystemExit("ERROR: pass --kit /path/to/veh_kit/model.glb")

    summary = {}
    if "guard_turret" in only:
        s_hq, t_hq = build_guard_turret(kit_path, "hq")
        s_lod, t_lod = build_guard_turret(kit_path, "lod1")
        summary["guard_turret"] = {"size_m": s_hq, "hq_tris": t_hq, "lod1_tris": t_lod}
    if "repair_depot" in only:
        s_hq, t_hq = build_repair_depot(kit_path, "hq")
        s_lod, t_lod = build_repair_depot(kit_path, "lod1")
        summary["repair_depot"] = {"size_m": s_hq, "hq_tris": t_hq, "lod1_tris": t_lod}
    if "point_defense_us" in only:
        s_hq, t_hq = build_point_defense_us(kit_path, "hq")
        s_lod, t_lod = build_point_defense_us(kit_path, "lod1")
        summary["point_defense_us"] = {"size_m": s_hq, "hq_tris": t_hq, "lod1_tris": t_lod}
    if "point_defense_ru" in only:
        s_hq, t_hq = build_point_defense_ru(kit_path, "hq")
        s_lod, t_lod = build_point_defense_ru(kit_path, "lod1")
        summary["point_defense_ru"] = {"size_m": s_hq, "hq_tris": t_hq, "lod1_tris": t_lod}
    if "civilian_car" in only:
        s, t = build_civilian_car()
        summary["civilian_car"] = {"size_m": s, "tris": t}
    if "lamp_post" in only:
        s, t = build_lamp_post()
        summary["lamp_post"] = {"size_m": s, "tris": t}
    if "ruined_building" in only:
        s, t = build_ruined_building()
        summary["ruined_building"] = {"size_m": s, "tris": t}

    print("SUMMARY_JSON:", json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
