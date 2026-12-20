#!/usr/bin/env python3
"""Headless Blender pipeline to build 11 game-ready infantry weapons sharing ONE 1K PBR atlas.

Generates:
  - assets/textures/weapons/weapons_atlas_{albedo,normal,roughness,metallic}.jpg (1024x1024, CC0)
  - assets/models/weapons/{m4a1,ak74m,ak12,javelin,kornet,stinger,igla,svd,m110,pkm,m249}.glb

All 11 weapons:
  - <= 4,000 tris LOD0 (target 2,400-3,600 tris), hidden past 22 m at runtime in SquadAnimator
  - 1 single shared material (`Weapons_Atlas_1K`) mapped into the 4x4 1K swatch atlas
  - Barrel/muzzle pointing +X, top/sights pointing +Y (glTF Y-up), origin at right-hand pistol grip
  - Baked COLOR_0 ambient occlusion for crisp close-up crevices

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/process_sketchfab_weapons.py
"""

import json
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
from process_sketchfab_vehicles import (
    count_tris,
    decimate_obj,
    export_scene_glb,
    import_clean,
    join_objects,
    split_sharp_edges,
    world_aabb,
)

ROOT = Path(__file__).resolve().parents[2]
WEAPONS_DIR = ROOT / "assets" / "models" / "weapons"
TEX_MATS_DIR = ROOT / "assets" / "textures" / "materials"
TEX_WEP_DIR = ROOT / "assets" / "textures" / "weapons"
SKETCHFAB_DIR = Path(
    os.environ.get(
        "SKETCHFAB_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sketchfab",
    )
)

# 4x4 grid of 256x256 swatches in a 1024x1024 shared weapon atlas.
# Format: idx: (name, srgb_albedo, roughness, metallic, texture_style)
SWATCHES = {
    0: ("gunmetal", (0.14, 0.15, 0.16), 0.36, 0.86, "steel"),
    1: ("steel_dark", (0.09, 0.095, 0.105), 0.44, 0.74, "steel"),
    2: ("polymer_black", (0.08, 0.085, 0.09), 0.72, 0.05, "rubber"),
    3: ("polymer_fde", (0.48, 0.41, 0.30), 0.68, 0.05, "rubber"),
    4: ("polymer_plum", (0.16, 0.13, 0.14), 0.66, 0.06, "rubber"),
    5: ("wood_laminate", (0.36, 0.20, 0.10), 0.56, 0.02, "wood"),
    6: ("tube_olive_us", (0.24, 0.28, 0.17), 0.76, 0.08, "paint"),
    7: ("tube_green_ru", (0.18, 0.25, 0.15), 0.78, 0.08, "paint"),
    8: ("ammo_box_od", (0.20, 0.24, 0.15), 0.64, 0.38, "paint"),
    9: ("brass", (0.72, 0.56, 0.22), 0.26, 0.92, "steel"),
    10: ("optic_lens", (0.04, 0.12, 0.16), 0.08, 0.35, "smooth"),
    11: ("band_yellow", (0.78, 0.62, 0.12), 0.55, 0.05, "paint"),
    12: ("rubber_grip", (0.06, 0.062, 0.065), 0.86, 0.00, "rubber"),
    13: ("tan_cerakote", (0.52, 0.45, 0.33), 0.58, 0.18, "paint"),
    14: ("copper", (0.76, 0.38, 0.22), 0.28, 0.88, "steel"),
    15: ("chrome_bolt", (0.52, 0.54, 0.56), 0.26, 0.94, "steel"),
}


def load_tex_tile(filename, size=256):
    p = TEX_MATS_DIR / filename
    if not p.exists():
        return np.full((size, size, 3), 0.5, dtype=np.float32)
    img = bpy.data.images.load(str(p))
    w, h = img.size[0], img.size[1]
    arr = np.array(img.pixels[:], dtype=np.float32).reshape((h, w, 4))[:, :, :3]
    bpy.data.images.remove(img)
    # Downsample cleanly via stride to 256x256
    ys = np.linspace(0, h - 1, size).astype(np.int32)
    xs = np.linspace(0, w - 1, size).astype(np.int32)
    return arr[np.ix_(ys, xs)]


def save_jpg(arr_rgb, path, quality=90):
    h, w, _ = arr_rgb.shape
    rgba = np.ones((h, w, 4), dtype=np.float32)
    rgba[:, :, :3] = np.clip(arr_rgb, 0.0, 1.0)
    img = bpy.data.images.new(path.stem, width=w, height=h, alpha=False)
    img.pixels[:] = rgba.ravel().tolist()
    img.filepath_raw = str(path)
    img.file_format = "JPEG"
    bpy.context.scene.render.image_settings.quality = quality
    img.save()
    bpy.data.images.remove(img)


def generate_shared_1k_atlas():
    TEX_WEP_DIR.mkdir(parents=True, exist_ok=True)
    steel_a = load_tex_tile("dark_steel_1k_albedo.jpg", 256)
    steel_n = load_tex_tile("dark_steel_1k_normal.jpg", 256)
    steel_r = load_tex_tile("dark_steel_1k_roughness.jpg", 256)[:, :, 0]
    rub_a = load_tex_tile("rubber_1k_albedo.jpg", 256)
    rub_n = load_tex_tile("rubber_1k_normal.jpg", 256)
    rub_r = load_tex_tile("rubber_1k_roughness.jpg", 256)[:, :, 0]

    # Procedural fine wood grain (256x256)
    yy, xx = np.mgrid[0:256, 0:256].astype(np.float32)
    grain = 0.5 + 0.35 * np.sin(yy * 0.42 + 4.5 * np.sin(xx * 0.06)) + 0.15 * np.sin(yy * 1.1)
    wood_detail = np.stack([grain, grain * 0.96, grain * 0.90], axis=-1)
    gx = np.gradient(grain, axis=1) * 0.35
    gy = np.gradient(grain, axis=0) * 0.35
    wood_n = np.stack([0.5 + gx, 0.5 + gy, np.ones_like(gx)], axis=-1)

    atlas_a = np.zeros((1024, 1024, 3), dtype=np.float32)
    atlas_n = np.zeros((1024, 1024, 3), dtype=np.float32)
    atlas_r = np.zeros((1024, 1024, 3), dtype=np.float32)
    atlas_m = np.zeros((1024, 1024, 3), dtype=np.float32)

    for idx, (_name, col, rough, metal, style) in SWATCHES.items():
        row = idx // 4
        col_i = idx % 4
        y0, y1 = row * 256, (row + 1) * 256
        x0, x1 = col_i * 256, (col_i + 1) * 256
        base = np.array(col, dtype=np.float32).reshape((1, 1, 3))

        if style == "steel":
            det = 0.78 + 0.44 * (steel_a - np.mean(steel_a) + 0.5)
            albedo = base * det
            norm = steel_n
            rmap = np.clip(rough + (steel_r - 0.5) * 0.22, 0.12, 0.95)
        elif style == "rubber":
            det = 0.84 + 0.32 * (rub_a - np.mean(rub_a) + 0.5)
            albedo = base * det
            norm = rub_n
            rmap = np.clip(rough + (rub_r - 0.5) * 0.18, 0.25, 0.96)
        elif style == "wood":
            albedo = base * (0.72 + 0.56 * wood_detail)
            norm = wood_n
            rmap = np.clip(rough + (grain - 0.5) * 0.14, 0.30, 0.85)
        elif style == "paint":
            det = 0.86 + 0.28 * (steel_a - np.mean(steel_a) + 0.5)
            albedo = base * det
            norm = 0.5 + (steel_n - 0.5) * 0.55
            rmap = np.clip(rough + (steel_r - 0.5) * 0.16, 0.30, 0.95)
        else:
            albedo = np.broadcast_to(base, (256, 256, 3)).copy()
            norm = np.broadcast_to(np.array([0.5, 0.5, 1.0], dtype=np.float32), (256, 256, 3)).copy()
            rmap = np.full((256, 256), rough, dtype=np.float32)

        atlas_a[y0:y1, x0:x1] = np.clip(albedo, 0.0, 1.0)
        atlas_n[y0:y1, x0:x1] = np.clip(norm, 0.0, 1.0)
        atlas_r[y0:y1, x0:x1] = rmap[:, :, None]
        atlas_m[y0:y1, x0:x1] = metal

    save_jpg(atlas_a, TEX_WEP_DIR / "weapons_atlas_albedo.jpg", quality=92)
    save_jpg(atlas_n, TEX_WEP_DIR / "weapons_atlas_normal.jpg", quality=92)
    save_jpg(atlas_r, TEX_WEP_DIR / "weapons_atlas_roughness.jpg", quality=90)
    save_jpg(atlas_m, TEX_WEP_DIR / "weapons_atlas_metallic.jpg", quality=90)
    print("OK generated 1K shared weapon atlas in assets/textures/weapons/")


def get_weapon_atlas_mat():
    mat = bpy.data.materials.get("Weapons_Atlas_1K")
    if mat is None:
        mat = bpy.data.materials.new(name="Weapons_Atlas_1K")
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Base Color"].default_value = (0.18, 0.18, 0.18, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.45
    bsdf.inputs["Roughness"].default_value = 0.52
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def bake_weapon_ao(obj):
    """Fast 20-ray vertex AO into COLOR_0 (greyscale) so weapons have crisp crevice contrast."""
    mesh = obj.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()
    bm.normal_update()
    bvh = BVHTree.FromBMesh(bm)

    ga = math.pi * (3.0 - math.sqrt(5.0))
    dirs = []
    for i in range(20):
        z = (i + 0.5) / 20.0
        r = math.sqrt(max(0.0, 1.0 - z * z))
        dirs.append(Vector((math.cos(ga * i) * r, math.sin(ga * i) * r, z)))

    vert_ao = [1.0] * len(bm.verts)
    for v in bm.verts:
        n = v.normal.normalized() if v.normal.length_squared > 1e-6 else Vector((0, 0, 1))
        up = Vector((0, 0, 1)) if abs(n.z) < 0.9 else Vector((1, 0, 0))
        t = up.cross(n).normalized()
        b = n.cross(t)
        ori = v.co + n * 0.004
        occ = 0.0
        for d in dirs:
            rdir = (t * d.x + b * d.y + n * d.z).normalized()
            hit, _, _, dist = bvh.ray_cast(ori, rdir, 0.22)
            if hit is not None:
                occ += 0.45 + 0.55 * (1.0 - dist / 0.22)
        vert_ao[v.index] = max(0.38, min(1.0, 1.0 - occ / 20.0))
    bm.free()

    while mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes[0])
    col = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = col
    mesh.color_attributes.render_color_index = 0
    for poly in mesh.polygons:
        for li in poly.loop_indices:
            a = vert_ao[mesh.loops[li].vertex_index]
            col.data[li].color = (a, a, a, 1.0)
    mesh.validate(verbose=False)
    mesh.update()


def project_swatch_uvs(obj, swatch_fn):
    """Maps each polygon's UVs inside its assigned 4x4 swatch cell in the 1K shared atlas."""
    mesh = obj.data
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv_data = mesh.uv_layers.active.data
    x0, x1, y0, y1, z0, z1 = world_aabb([obj])
    span = max(x1 - x0, y1 - y0, z1 - z0, 0.1)

    for poly in mesh.polygons:
        sidx = swatch_fn(poly, obj)
        row = sidx // 4
        col_i = sidx % 4
        # Keep safe 8% inset margin inside each 256x256 tile so mipmaps never bleed across swatches!
        u_min = (col_i + 0.08) / 4.0
        u_span = 0.84 / 4.0
        v_min = (row + 0.08) / 4.0
        v_span = 0.84 / 4.0
        for li in poly.loop_indices:
            v = mesh.vertices[mesh.loops[li].vertex_index].co
            # Box-project local coordinates cleanly into [0, 1] inside the tile
            u_local = ((v.x - x0) / span * 2.5) % 1.0
            v_local = (((v.z - z0) + (v.y - y0)) / span * 2.5) % 1.0
            uv_data[li].uv = (u_min + u_local * u_span, v_min + v_local * v_span)
        poly.material_index = 0

    atlas_mat = get_weapon_atlas_mat()
    mesh.materials.clear()
    mesh.materials.append(atlas_mat)
    mesh.validate(verbose=False)
    mesh.update()


def build_weapon(
    name,
    rot_z_deg,
    target_len_x,
    grip_frac_xyz,
    target_tris,
    swatch_fn,
    copyright_text,
    drop_pred=None,
    extra_rot_x_deg=0.0,
    src_dir_name=None,
    pre_rot_x_deg=0.0,
):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(SKETCHFAB_DIR / (src_dir_name or name) / "model.glb"))
    dg = bpy.context.evaluated_depsgraph_get()
    rot_m = Matrix.Identity(4)
    if pre_rot_x_deg != 0.0:
        rot_m = Matrix.Rotation(math.radians(pre_rot_x_deg), 4, "X") @ rot_m
    if rot_z_deg != 0.0:
        rot_m = Matrix.Rotation(math.radians(rot_z_deg), 4, "Z") @ rot_m
    if extra_rot_x_deg != 0.0:
        rot_m = Matrix.Rotation(math.radians(extra_rot_x_deg), 4, "X") @ rot_m
    raw_meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    meshes = []
    for o in raw_meshes:
        if drop_pred and drop_pred(o):
            continue
        ev = o.evaluated_get(dg)
        new_mesh = bpy.data.meshes.new_from_object(ev)
        mw = rot_m @ o.matrix_world.copy()
        for v in new_mesh.vertices:
            v.co = mw @ v.co
        new_mesh.update()
        new_obj = bpy.data.objects.new(o.name + "_baked", new_mesh)
        bpy.context.collection.objects.link(new_obj)
        meshes.append(new_obj)
    for o in list(bpy.data.objects):
        if o not in meshes:
            bpy.data.objects.remove(o, do_unlink=True)

    # Tag each mesh's source material/name onto polygon groups by joining AFTER recording material slots
    obj = join_objects(meshes, f"Weapon_{name}")
    # Scale to exact real-world length along +X, place origin at right-hand pistol/trigger grip!
    x0, x1, y0, y1, z0, z1 = world_aabb([obj])
    scale = target_len_x / max(x1 - x0, 1e-5)
    gx = x0 + (x1 - x0) * grip_frac_xyz[0]
    gy = (y0 + y1) * 0.5 + (y1 - y0) * grip_frac_xyz[1]
    gz = z0 + (z1 - z0) * grip_frac_xyz[2]
    for v in obj.data.vertices:
        v.co.x = (v.co.x - gx) * scale
        v.co.y = (v.co.y - gy) * scale
        v.co.z = (v.co.z - gz) * scale
    obj.data.update()

    # Decimate strictly <= 4000 tris
    for thresh in (0.0002, 0.001, 0.004, 0.01):
        if count_tris(obj) <= target_tris:
            break
        decimate_obj(obj, target_tris, merge_thresh=thresh)
    if count_tris(obj) > 3950:
        decimate_obj(obj, 3600, merge_thresh=0.015)

    split_sharp_edges(obj, 44.0)
    project_swatch_uvs(obj, swatch_fn)
    bake_weapon_ao(obj)

    x0, x1, y0, y1, z0, z1 = world_aabb([obj])
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    tris = count_tris(obj)
    if tris > 4000:
        raise RuntimeError(f"weapon {name} exceeded 4000 tris ({tris})")

    WEAPONS_DIR.mkdir(parents=True, exist_ok=True)
    out_path = WEAPONS_DIR / f"{name}.glb"
    export_scene_glb(out_path, copyright_text)
    print(f"OK weapon {name:10s} | tris={tris:4d} ({out_path.stat().st_size//1024:3d}KB) | size_m={size_gltf}")
    return {
        "role": f"weapon_{name}",
        "path": f"res://assets/models/weapons/{name}.glb",
        "size_m": size_gltf,
        "forward": "+x",
        "tris": tris,
    }


def mat_name_of(poly, obj):
    if poly.material_index < len(obj.material_slots) and obj.material_slots[poly.material_index].material:
        return obj.material_slots[poly.material_index].material.name.lower()
    return ""


def process_all_weapons(only=None):
    results = {}

    def want(wname):
        return only is None or wname in only

    # 1. M4A1 (US rifleman)
    def sw_m4a1(p, o):
        mn = mat_name_of(p, o)
        if "furniture" in mn:
            return 2  # matte black polymer stock/grip/handguard
        if "mag" in mn:
            return 1  # dark steel STANAG mag
        return 0  # gunmetal receiver/barrel

    if want("m4a1"):
        results["weapon_m4a1"] = build_weapon(
        "m4a1",
        rot_z_deg=90.0,
        target_len_x=0.84,
        grip_frac_xyz=(0.30, 0.0, 0.22),
        target_tris=3400,
        swatch_fn=sw_m4a1,
        drop_pred=lambda o: (o.parent and o.parent.name.lower() in ("ammo", "mag_20rnd")) or "mag_20rnd" in o.name.lower() or "ammo_" in o.name.lower(),
        copyright_text="Derived from 'Colt M4A1 Carbine' by 8sianDude / haoliu95 (https://sketchfab.com/3d-models/colt-m4a1-carbine-fa4a73faf4234e5db4066335074a7655, CC BY 4.0); removed loose ammo/spare mag, decimated <=4k, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 2. AK-74M (Russian rifleman variant)
    def sw_ak74m(p, o):
        x0, x1, _, _, z0, z1 = world_aabb([o])
        u = (p.center.x - x0) / max(x1 - x0, 0.01)
        if u < 0.28 or (0.50 < u < 0.72 and p.center.z < (z0 + z1) * 0.55):
            return 4  # Russian plum/dark polymer stock & handguard
        if p.center.z < z0 + (z1 - z0) * 0.42:
            return 2  # polymer mag & grip
        return 0  # dark parkerized steel receiver & barrel

    if want("ak74m"):
        results["weapon_ak74m"] = build_weapon(
        "ak74m",
        rot_z_deg=-90.0,
        target_len_x=0.94,
        grip_frac_xyz=(0.30, 0.0, 0.28),
        target_tris=3300,
        swatch_fn=sw_ak74m,
        drop_pred=lambda o: any(k in o.name.lower() for k in ("round_low", "shell_low")),
        copyright_text="Derived from 'AK-74M Assault Rifle' by FJH (https://sketchfab.com/3d-models/ak-74m-assault-rifle-9084c3bae8224d338103997bc3101480, CC BY 4.0); removed loose rounds, decimated <=4k, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 3. AK-12 (Russian primary rifleman)
    def sw_ak12(p, o):
        x0, x1, _, _, z0, z1 = world_aabb([o])
        u = (p.center.x - x0) / max(x1 - x0, 0.01)
        if p.center.z > z1 - (z1 - z0) * 0.22 and 0.25 < u < 0.52:
            return 10  # optic lens/sight
        if u < 0.26 or p.center.z < z0 + (z1 - z0) * 0.40:
            return 2  # matte black modern AK-12 polymer furniture & mag
        return 0  # dark gunmetal receiver & barrel

    if want("ak12"):
        results["weapon_ak12"] = build_weapon(
        "ak12",
        rot_z_deg=0.0,
        target_len_x=0.94,
        grip_frac_xyz=(0.30, 0.0, 0.30),
        target_tris=3300,
        swatch_fn=sw_ak12,
        copyright_text="Derived from 'AK-12' by rwroclav (https://sketchfab.com/3d-models/ak-12-f78ad7ae10ad4335b3ad81be3ec15bb0, CC BY 4.0); decimated <=4k, normalized to +X grip origin, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 4. FGM-148 Javelin (GoldbergR -> javelinb; US AT team)
    def sw_javelin(p, o):
        mn = mat_name_of(p, o)
        x0, x1, _, _, _, _ = world_aabb([o])
        u = (p.center.x - x0) / max(x1 - x0, 0.01)
        if "material_8" in mn or ("material_6" in mn and 0.67 < u < 0.72):
            return 11  # iconic Javelin yellow warhead band
        if "material_7" in mn:
            return 12  # black foam shock-absorber endcaps
        if "material_6" in mn:
            return 6  # US olive drab missile launch tube
        if "scope" in mn or "material_5" in mn:
            return 10  # CLU thermal optic lens
        if "material_4" in mn:
            return 1  # dark steel CLU latch & mount
        return 2  # matte black polymer CLU housing & grips

    def drop_javelin_internal_missile(o):
        if o.material_slots and o.material_slots[0].material:
            return "missile" in o.material_slots[0].material.name.lower()
        return False

    if want("javelin"):
        results["weapon_javelin"] = build_weapon(
            "javelin",
            src_dir_name="javelinb",
            pre_rot_x_deg=20.35,
            rot_z_deg=-90.0,
            target_len_x=1.20,
            grip_frac_xyz=(0.44, 0.05, 0.16),
            target_tris=3300,
            swatch_fn=sw_javelin,
            drop_pred=drop_javelin_internal_missile,
            copyright_text="Derived from 'FGM-148 Javelin (Low-Poly)' by GoldbergR (https://sketchfab.com/3d-models/140a6ed5943b4b668401a46750fb0686, CC BY 4.0); dropped enclosed internal missile mesh, leveled tube +20.35 deg to horizontal +X forward, scaled to 1.20 m shoulder grip origin, decimated 6.8k -> <=4k tris, mapped to shared 1K weapon atlas for Aegis Protocol.",
        )

    # 5. 9M133 Kornet (Russian AT team - shoulder tube + thermal sight, tripod & loose missile removed)
    def sw_kornet(p, o):
        x0, x1, _, _, z0, z1 = world_aabb([o])
        if p.center.z < (z0 + z1) * 0.45:
            return 1  # dark steel sight & firing mechanism
        u = (p.center.x - x0) / max(x1 - x0, 0.01)
        if u < 0.08 or u > 0.92:
            return 12  # rubber endcaps
        return 7  # Russian military green launch tube

    def drop_kornet_tripod_and_missile(o):
        pname = o.parent.name.lower() if o.parent else ""
        if "missile" in pname or o.name == "Object_4":
            return True
        # Object_10 is the ground tripod (Z=[-6.49, -3.05] in raw)
        _, _, _, _, z0, z1 = world_aabb([o])
        return z1 < -2.8

    if want("kornet"):
        results["weapon_kornet"] = build_weapon(
        "kornet",
        rot_z_deg=180.0,
        target_len_x=1.21,
        grip_frac_xyz=(0.55, 0.0, 0.25),
        target_tris=3200,
        swatch_fn=sw_kornet,
        drop_pred=drop_kornet_tripod_and_missile,
        copyright_text="Derived from '9M133 Kornet / AT-14 Spriggan' by XEPCOH_552 (https://sketchfab.com/3d-models/9m133-kornet-at-14-spriggan-8b1d8e081c9744598b2ec4127d1c72df, CC BY 4.0); removed ground tripod and loose display missile for shoulder carry, decimated <=4k, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 6. FIM-92 Stinger (US AA team)
    def sw_stinger(p, o):
        mn = mat_name_of(p, o)
        if "stg_g" in mn:
            return 1  # grip, IFF antenna, sight
        return 6  # US olive drab Stinger tube

    if want("stinger"):
        results["weapon_stinger"] = build_weapon(
        "stinger",
        rot_z_deg=-90.0,
        target_len_x=1.52,
        grip_frac_xyz=(0.66, 0.0, 0.22),
        target_tris=3200,
        swatch_fn=sw_stinger,
        drop_pred=lambda o: o.parent and any(k in o.parent.name.lower() for k in ("stg_msl", "stg_mfins")),
        copyright_text="Derived from 'FIM-92 Stinger MANPADS Launcher and Missile' by xFORTUNAx (https://sketchfab.com/3d-models/fim-92-stinger-manpads-launcher-and-missile-f03b574e2907406399925efb401b0073, CC BY 4.0); removed loose display missile, decimated <=4k, normalized to grip origin, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 7. 9K338 Igla-S (Russian AA team)
    def sw_igla(p, o):
        x0, x1, _, _, z0, z1 = world_aabb([o])
        if p.center.z < z0 + (z1 - z0) * 0.42:
            return 1  # grip & front BCU sphere
        return 7  # Russian green Igla-S launch tube

    if want("igla"):
        results["weapon_igla"] = build_weapon(
        "igla",
        rot_z_deg=-90.0,
        target_len_x=1.65,
        grip_frac_xyz=(0.68, 0.0, 0.22),
        target_tris=3200,
        swatch_fn=sw_igla,
        drop_pred=lambda o: o.parent and any(k in o.parent.name.lower() for k in ("ms_body", "ms_fins")),
        copyright_text="Derived from '9K338 Igla-S MANPADS and 9M342 missile' by xFORTUNAx (https://sketchfab.com/3d-models/9k338-igla-s-manpads-and-9m342-missile-c6915db171ee4bcf8438074c3ddece91, CC BY 4.0); removed loose display missile, decimated <=4k, normalized to grip origin, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 8. SVD Dragunov (Russian sniper)
    def sw_svd(p, o):
        x0, x1, _, _, z0, z1 = world_aabb([o])
        u = (p.center.x - x0) / max(x1 - x0, 0.01)
        if u < 0.27 or (0.45 < u < 0.64):
            return 5  # iconic Dragunov wood laminate stock & handguard!
        return 0  # dark gunmetal receiver, barrel & suppressor

    if want("svd"):
        results["weapon_svd"] = build_weapon(
        "svd",
        rot_z_deg=90.0,
        target_len_x=1.24,
        grip_frac_xyz=(0.24, 0.0, 0.28),
        target_tris=3400,
        swatch_fn=sw_svd,
        drop_pred=lambda o: o.name.lower().startswith("icosphere"),
        copyright_text="Derived from 'SVD (Dragunov) *Updated*' by WillyG99 (https://sketchfab.com/3d-models/svd-dragunov-updated-d4a9412275aa4974b146ad8ce9dc5fc2, CC BY 4.0); removed stray Icosphere, decimated from 40k to <=4k, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 9. M110 SASS (US sniper)
    def sw_m110(p, o):
        mn = mat_name_of(p, o)
        if "fde" in mn:
            return 3  # FDE desert tan stock & grip
        if "material" in mn:
            return 13  # iconic M110 tan cerakote receiver & rail!
        if "polymer" in mn:
            return 2
        if "stell" in mn:
            return 15
        return 0

    def drop_m110_loose(o):
        pname = o.parent.name.lower() if o.parent else ""
        return pname.startswith("76251_0") or "case_3" in pname or "20rnd mag_2" in pname

    if want("m110"):
        results["weapon_m110"] = build_weapon(
        "m110",
        rot_z_deg=0.0,
        target_len_x=1.03,
        grip_frac_xyz=(0.30, 0.0, 0.30),
        target_tris=3400,
        swatch_fn=sw_m110,
        drop_pred=drop_m110_loose,
        copyright_text="Derived from 'low-poly M110 SASS' by D_U / DU1701 (https://sketchfab.com/3d-models/low-poly-m110-sass-3253ae4c38a540ff9ed5f948886ad722, CC BY 4.0); removed loose rounds/spare mag, decimated <=4k, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 10. PKM (Russian MG gunner)
    def sw_pkm(p, o):
        x0, x1, _, _, z0, z1 = world_aabb([o])
        u = (p.center.x - x0) / max(x1 - x0, 0.01)
        if u < 0.24:
            return 5  # PKM laminate wood stock
        if p.center.z < z0 + (z1 - z0) * 0.42 and 0.32 < u < 0.60:
            return 8  # olive green 100-round steel ammo box!
        if 0.38 < u < 0.56 and abs(p.center.y) > 0.045:
            return 9  # brass belt!
        return 0  # dark gunmetal receiver, fluted barrel & bipod

    if want("pkm"):
        results["weapon_pkm"] = build_weapon(
        "pkm",
        rot_z_deg=0.0,
        target_len_x=1.19,
        grip_frac_xyz=(0.28, 0.0, 0.34),
        target_tris=3400,
        swatch_fn=sw_pkm,
        drop_pred=lambda o: o.name.lower().startswith("icosphere"),
        copyright_text="Derived from 'Low-Poly PKM' by TastyTony (https://sketchfab.com/3d-models/low-poly-pkm-626082c669c740efa06e03c63b7bc2d9, CC BY 4.0); removed rig/Icosphere, decimated <=4k, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    # 11. M249 SAW (US MG gunner)
    def sw_m249(p, o):
        x0, x1, _, _, z0, z1 = world_aabb([o])
        u = (p.center.x - x0) / max(x1 - x0, 0.01)
        if p.center.z < z0 + (z1 - z0) * 0.42 and 0.36 < u < 0.62:
            return 8  # OD green 200-round SAW drum box
        if u < 0.25:
            return 2  # matte black polymer stock
        if 0.42 < u < 0.58 and p.center.y < -0.04:
            return 9  # brass 5.56 belt
        return 0  # dark gunmetal receiver & barrel

    if want("m249"):
        results["weapon_m249"] = build_weapon(
        "m249",
        rot_z_deg=0.0,
        target_len_x=1.04,
        grip_frac_xyz=(0.30, 0.0, 0.34),
        target_tris=3400,
        swatch_fn=sw_m249,
        drop_pred=lambda o: o.name.lower().startswith("icosphere"),
        copyright_text="Derived from 'Low-Poly M249 SAW' by TastyTony (https://sketchfab.com/3d-models/low-poly-m249-saw-76011c365636451c90a8e3a46c2d8ca5, CC BY 4.0); removed rig/Icosphere, decimated <=4k, mapped to shared 1K weapon atlas for Aegis Protocol.",
    )

    out_json = Path("/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/weapons_meta.json")
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


def main():
    only = None
    if "--" in sys.argv:
        extra = sys.argv[sys.argv.index("--") + 1 :]
        if "--only" in extra:
            idx = extra.index("--only")
            if idx + 1 < len(extra):
                only = set(extra[idx + 1].split(","))
    if only is None:
        generate_shared_1k_atlas()
    process_all_weapons(only=only)


if __name__ == "__main__":
    main()
