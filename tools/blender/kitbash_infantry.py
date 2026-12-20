#!/usr/bin/env python3
"""Headless Blender pipeline to kitbash realistic US and Russia infantry soldiers.

Combines:
- Rigged Grab3D modern soldier (`assets/models/infantry/grab3d_soldier.glb`, CC0, 24-bone cm-scaled Armature)
- Sketchfab "Military_Character_Kit_Textured" by britdawgmasterfunk (CC BY 4.0)
- Quaternius SWAT `Death` animation (`assets/models/infantry/special_forces.glb`, CC0) retargeted onto Grab3D

Exports:
- `assets/models/infantry/soldier_us_hq.glb`   (LOD0 <= 20k tris, coyote/multicam)
- `assets/models/infantry/soldier_us_lod1.glb` (LOD1 <= 6k tris)
- `assets/models/infantry/soldier_ru_hq.glb`   (LOD0 <= 20k tris, green EMR/Ratnik)
- `assets/models/infantry/soldier_ru_lod1.glb` (LOD1 <= 6k tris)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/kitbash_infantry.py -- \
      --kit /path/to/char_kit/model.glb [--only us,ru] [--preview /path/to/preview_dir]
"""

import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Quaternion, Vector

ROOT = Path(__file__).resolve().parents[2]
INFANTRY_DIR = ROOT / "assets" / "models" / "infantry"
INFANTRY_TEX_DIR = ROOT / "assets" / "textures" / "infantry"
GRAB3D_GLB = INFANTRY_DIR / "grab3d_soldier.glb"
QUAT_GLB = INFANTRY_DIR / "special_forces.glb"
RIFLE_GLB = ROOT / "assets" / "models" / "props" / "lowpoly_assault_rifle.glb"

sys.path.insert(0, str(Path(__file__).resolve().parent))
import infantry_head_builder as head_builder

ATLAS_GRID = 4
TILE_SIZE = 512
ATLAS_SIZE = ATLAS_GRID * TILE_SIZE  # 2048x2048
ATLAS_PAD = 3

QUAT_TO_GRAB3D = {
    "Hips": "Hips",
    "Abdomen": "Spine02",
    "Torso": "Spine01",
    "Chest": "Spine",
    "Neck": "neck",
    "Head": "Head",
    "Shoulder.L": "LeftShoulder",
    "UpperArm.L": "LeftArm",
    "LowerArm.L": "LeftForeArm",
    "Wrist.L": "LeftHand",
    "Shoulder.R": "RightShoulder",
    "UpperArm.R": "RightArm",
    "LowerArm.R": "RightForeArm",
    "Wrist.R": "RightHand",
    "UpperLeg.L": "LeftUpLeg",
    "LowerLeg.L": "LeftLeg",
    "Foot.L": "LeftFoot",
    "UpperLeg.R": "RightUpLeg",
    "LowerLeg.R": "RightLeg",
    "Foot.R": "RightFoot",
}

GRAB3D_HIERARCHY_ORDER = [
    "Hips",
    "Spine02",
    "Spine01",
    "Spine",
    "neck",
    "Head",
    "LeftShoulder",
    "LeftArm",
    "LeftForeArm",
    "LeftHand",
    "RightShoulder",
    "RightArm",
    "RightForeArm",
    "RightHand",
    "LeftUpLeg",
    "LeftLeg",
    "LeftFoot",
    "LeftToeBase",
    "RightUpLeg",
    "RightLeg",
    "RightFoot",
    "RightToeBase",
]


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def count_tris(obj):
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def world_bbox(obj):
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mn, mx


def get_material_images(mat):
    if mat is None or not mat.node_tree:
        return None, None, None
    bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        return None, None, None

    def find_tex(inp_name):
        sock = bsdf.inputs.get(inp_name)
        if not sock or not sock.is_linked:
            return None
        visited = set()
        stack = [sock.links[0].from_node]
        while stack:
            node = stack.pop()
            if node in visited:
                continue
            visited.add(node)
            if node.type == "TEX_IMAGE" and node.image is not None:
                return node.image
            for i in node.inputs:
                if i.is_linked:
                    stack.append(i.links[0].from_node)
        return None

    return find_tex("Base Color"), find_tex("Roughness") or find_tex("Metallic"), find_tex("Normal")


def image_to_rgba_tile(img, tile_size, default_rgba):
    if img is None:
        arr = np.zeros((tile_size, tile_size, 4), dtype=np.float32)
        arr[:, :] = default_rgba
        return arr
    dup = img.copy()
    if dup.size[0] != tile_size or dup.size[1] != tile_size:
        dup.scale(tile_size, tile_size)
    buf = np.empty(tile_size * tile_size * 4, dtype=np.float32)
    dup.pixels.foreach_get(buf)
    bpy.data.images.remove(dup)
    return buf.reshape((tile_size, tile_size, 4))


def retint_albedo(arr, mode):
    out = arr.copy()
    rgb = out[:, :, :3]
    lum = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]

    if mode == "keep":
        return out
    elif mode == "us_shirt":
        out[:, :, 0] = np.clip(lum * 1.06 + 0.04, 0.0, 1.0)
        out[:, :, 1] = np.clip(lum * 0.91 + 0.02, 0.0, 1.0)
        out[:, :, 2] = np.clip(lum * 0.67, 0.0, 1.0)
    elif mode == "us_trousers":
        r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
        out[:, :, 0] = np.clip(r * 1.18 + g * 0.34 + 0.04, 0.0, 1.0)
        out[:, :, 1] = np.clip(g * 0.94 + r * 0.24 + 0.02, 0.0, 1.0)
        out[:, :, 2] = np.clip(b * 0.78 + lum * 0.24, 0.0, 1.0)
    elif mode == "us_gear":
        r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
        out[:, :, 0] = np.clip(r * 1.24 + g * 0.18 + 0.03, 0.0, 1.0)
        out[:, :, 1] = np.clip(g * 0.96 + r * 0.15 + 0.01, 0.0, 1.0)
        out[:, :, 2] = np.clip(b * 0.72 + lum * 0.14, 0.0, 1.0)
    elif mode == "us_boot":
        r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
        out[:, :, 0] = np.clip(r * 1.26 + 0.06, 0.0, 1.0)
        out[:, :, 1] = np.clip(g * 1.14 + 0.04, 0.0, 1.0)
        out[:, :, 2] = np.clip(b * 0.88 + 0.01, 0.0, 1.0)
    elif mode == "us_glove":
        out[:, :, 0] = np.clip(lum * 1.00 + 0.02, 0.0, 1.0)
        out[:, :, 1] = np.clip(lum * 0.86 + 0.01, 0.0, 1.0)
        out[:, :, 2] = np.clip(lum * 0.62, 0.0, 1.0)
    elif mode == "ru_shirt":
        out[:, :, 0] = np.clip(lum * 0.42, 0.0, 1.0)
        out[:, :, 1] = np.clip(lum * 0.56 + 0.02, 0.0, 1.0)
        out[:, :, 2] = np.clip(lum * 0.32, 0.0, 1.0)
    elif mode == "ru_trousers":
        r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
        out[:, :, 0] = np.clip(r * 0.58, 0.0, 1.0)
        out[:, :, 1] = np.clip(g * 0.78 + 0.01, 0.0, 1.0)
        out[:, :, 2] = np.clip(b * 0.54, 0.0, 1.0)
    elif mode == "ru_gear":
        r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
        out[:, :, 0] = np.clip(r * 0.50 + g * 0.08, 0.0, 1.0)
        out[:, :, 1] = np.clip(g * 0.74 + r * 0.06, 0.0, 1.0)
        out[:, :, 2] = np.clip(b * 0.46, 0.0, 1.0)
    elif mode == "ru_boot":
        out[:, :, 0] = np.clip(lum * 0.34, 0.0, 1.0)
        out[:, :, 1] = np.clip(lum * 0.35, 0.0, 1.0)
        out[:, :, 2] = np.clip(lum * 0.34, 0.0, 1.0)
    elif mode == "ru_glove":
        out[:, :, 0] = np.clip(lum * 0.34, 0.0, 1.0)
        out[:, :, 1] = np.clip(lum * 0.40, 0.0, 1.0)
        out[:, :, 2] = np.clip(lum * 0.31, 0.0, 1.0)
    return out


def remap_uvs_to_tile(mesh, tile_idx):
    uv_layer = mesh.uv_layers.active
    if uv_layer is None:
        uv_layer = mesh.uv_layers.new(name="UVMap")
    col = tile_idx % ATLAS_GRID
    row = tile_idx // ATLAS_GRID
    pad = ATLAS_PAD / float(ATLAS_SIZE)
    span = (1.0 / ATLAS_GRID) - 2.0 * pad
    u0 = col / float(ATLAS_GRID) + pad
    v0 = row / float(ATLAS_GRID) + pad
    for d in uv_layer.data:
        u = max(0.0, min(1.0, d.uv[0]))
        v = max(0.0, min(1.0, d.uv[1]))
        d.uv[0] = u0 + u * span
        d.uv[1] = v0 + v * span


def build_atlas_material(name, tile_specs, faction="us"):
    alb_canvas = np.zeros((ATLAS_SIZE, ATLAS_SIZE, 4), dtype=np.float32)
    alb_canvas[:, :, 3] = 1.0
    orm_canvas = np.zeros((ATLAS_SIZE, ATLAS_SIZE, 4), dtype=np.float32)
    orm_canvas[:, :, 0] = 1.0
    orm_canvas[:, :, 1] = 0.85
    orm_canvas[:, :, 2] = 0.0
    orm_canvas[:, :, 3] = 1.0
    nrm_canvas = np.zeros((ATLAS_SIZE, ATLAS_SIZE, 4), dtype=np.float32)
    nrm_canvas[:, :, 0] = 0.5
    nrm_canvas[:, :, 1] = 0.5
    nrm_canvas[:, :, 2] = 1.0
    nrm_canvas[:, :, 3] = 1.0

    for tile_idx, src_mat, tint_mode in tile_specs:
        col = tile_idx % ATLAS_GRID
        row = tile_idx // ATLAS_GRID
        x0, x1 = col * TILE_SIZE, (col + 1) * TILE_SIZE
        y0, y1 = row * TILE_SIZE, (row + 1) * TILE_SIZE
        if tint_mode == "tactical_head":
            alb_tile, orm_tile, nrm_tile = make_head_tile_arrays(TILE_SIZE, faction)
        else:
            alb_img, orm_img, nrm_img = get_material_images(src_mat)
            alb_tile = retint_albedo(
                image_to_rgba_tile(alb_img, TILE_SIZE, (0.4, 0.4, 0.35, 1.0)), tint_mode
            )
            orm_tile = image_to_rgba_tile(orm_img, TILE_SIZE, (1.0, 0.85, 0.0, 1.0))
            orm_tile[:, :, 1] = np.clip(orm_tile[:, :, 1], 0.65, 0.96)
            orm_tile[:, :, 2] = np.clip(orm_tile[:, :, 2], 0.0, 0.22)
            nrm_tile = image_to_rgba_tile(nrm_img, TILE_SIZE, (0.5, 0.5, 1.0, 1.0))
        alb_canvas[y0:y1, x0:x1] = alb_tile
        orm_canvas[y0:y1, x0:x1] = orm_tile
        nrm_canvas[y0:y1, x0:x1] = nrm_tile

    def make_img(img_name, arr, colorspace):
        img = bpy.data.images.new(img_name, width=ATLAS_SIZE, height=ATLAS_SIZE, alpha=False)
        img.colorspace_settings.name = colorspace
        img.pixels.foreach_set(arr.ravel())
        img.pack()
        return img

    alb_img = make_img(f"{name}_albedo", alb_canvas, "sRGB")
    orm_img = make_img(f"{name}_orm", orm_canvas, "Non-Color")
    nrm_img = make_img(f"{name}_normal", nrm_canvas, "Non-Color")

    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex_alb = nt.nodes.new("ShaderNodeTexImage")
    tex_alb.image = alb_img
    nt.links.new(tex_alb.outputs["Color"], bsdf.inputs["Base Color"])

    tex_orm = nt.nodes.new("ShaderNodeTexImage")
    tex_orm.image = orm_img
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(tex_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    tex_nrm = nt.nodes.new("ShaderNodeTexImage")
    tex_nrm.image = nrm_img
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = 0.85
    nt.links.new(tex_nrm.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def clone_kit_part(src_obj, name, target_tris, mirror_x=False):
    obj = src_obj.copy()
    obj.data = src_obj.data.copy()
    obj.name = name
    bpy.context.collection.objects.link(obj)
    obj.parent = None
    obj.matrix_world = src_obj.matrix_world.copy()

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    mn, mx = world_bbox(obj)
    ctr = (mn + mx) * 0.5
    for v in obj.data.vertices:
        v.co -= ctr
    obj.data.update()

    if mirror_x:
        for v in obj.data.vertices:
            v.co.x = -v.co.x
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.reverse_faces(bm, faces=bm.faces)
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()

    cur_tris = count_tris(obj)
    if target_tris > 0 and cur_tris > target_tris:
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=0.0002)
        bpy.ops.object.mode_set(mode="OBJECT")
        cur_tris = count_tris(obj)
        if cur_tris > target_tris:
            mod = obj.modifiers.new(name="Decimate", type="DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = max(0.02, min(1.0, float(target_tris) / float(cur_tris)))
            mod.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=mod.name)

    return obj


def fit_part(obj, target_min, target_max, rot_euler=(0.0, 0.0, 0.0)):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if any(abs(a) > 1e-5 for a in rot_euler):
        obj.rotation_euler = Euler(rot_euler, "XYZ")
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)

    mn, mx = world_bbox(obj)
    cur_sz = mx - mn
    tgt_min = Vector(target_min)
    tgt_max = Vector(target_max)
    tgt_sz = tgt_max - tgt_min
    sx = tgt_sz.x / max(cur_sz.x, 1e-4)
    sy = tgt_sz.y / max(cur_sz.y, 1e-4)
    sz = tgt_sz.z / max(cur_sz.z, 1e-4)

    cur_ctr = (mn + mx) * 0.5
    tgt_ctr = (tgt_min + tgt_max) * 0.5
    for v in obj.data.vertices:
        v.co = Vector(
            (
                (v.co.x - cur_ctr.x) * sx + tgt_ctr.x,
                (v.co.y - cur_ctr.y) * sy + tgt_ctr.y,
                (v.co.z - cur_ctr.z) * sz + tgt_ctr.z,
            )
        )
    obj.data.update()


def fit_shirt_sleeves_to_arms(shirt, arm):
    """Smoothly aligns shirt sleeves onto Grab3D's shoulder->elbow->wrist arm axes before skinning."""
    l_sh = arm.matrix_world @ arm.data.bones["LeftArm"].head_local
    l_el = arm.matrix_world @ arm.data.bones["LeftForeArm"].head_local
    l_wr = arm.matrix_world @ arm.data.bones["LeftHand"].head_local

    # Measure current sleeve axis on the +X side of the shirt.
    cuff_pts = [v.co for v in shirt.data.vertices if v.co.x > 0.44]
    sh_pts = [v.co for v in shirt.data.vertices if 0.16 < v.co.x < 0.24 and v.co.z > 1.25]
    if not cuff_pts or not sh_pts:
        return
    cuff_ctr = sum(cuff_pts, Vector()) / len(cuff_pts)
    sh_ctr = sum(sh_pts, Vector()) / len(sh_pts)

    # Shift sleeve vertices smoothly along Y and Z so elbow & cuff align with Grab3D's arm bones!
    for v in shirt.data.vertices:
        ax = abs(v.co.x)
        if ax <= 0.175:
            continue
        sign = 1.0 if v.co.x >= 0.0 else -1.0
        t = max(0.0, min(1.0, (ax - sh_ctr.x) / max(cuff_ctr.x - sh_ctr.x, 0.05)))
        # Target bone centerline at parameter t (piecewise shoulder->elbow->wrist).
        if t < 0.52:
            u = t / 0.52
            tgt_yz = l_sh.lerp(l_el, u)
        else:
            u = (t - 0.52) / 0.48
            tgt_yz = l_el.lerp(l_wr, u)
        cur_yz = sh_ctr.lerp(cuff_ctr, t)
        # Smooth blend weight from shoulder seam (0) into full sleeve alignment (1).
        w = t * t * (3.0 - 2.0 * t)
        v.co.y += (tgt_yz.y - cur_yz.y) * w
        v.co.z += (tgt_yz.z - cur_yz.z) * w
        # Slight horizontal reach match toward wrist X.
        v.co.x += sign * (l_wr.x - cuff_ctr.x) * (t * t) * 0.5
    shirt.data.update()


def curl_glove_fingers(glove, is_right):
    """Subtly curls glove fingers inward into a natural rifle-gripping posture."""
    mn, mx = world_bbox(glove)
    # Grab3D hand runs from wrist (inner X, high Z) to fingertips (outer X, low Z).
    # Curl vertices in the lower-outer half of the glove inward toward the palm (-Y / +X).
    for v in glove.data.vertices:
        t = (mx.z - v.co.z) / max(mx.z - mn.z, 0.01)
        if t > 0.42:
            u = (t - 0.42) / 0.58
            curl = u * u
            # Pull fingertips toward palm (-Y) and slightly inward toward wrist.
            v.co.y -= curl * 0.032
            v.co.z += curl * 0.018
            v.co.x += (0.022 if is_right else -0.022) * curl
    glove.data.update()


def trim_kneepad_back_straps(kp):
    """Keeps only the molded front knee cap shell, seated flush against the trouser knee."""
    mn, mx = world_bbox(kp)
    cut_y = mn.y + (mx.y - mn.y) * 0.28
    bm = bmesh.new()
    bm.from_mesh(kp.data)
    drop = [v for v in bm.verts if v.co.y > cut_y]
    if drop:
        bmesh.ops.delete(bm, geom=drop, context="VERTS")
    bm.to_mesh(kp.data)
    bm.free()
    kp.data.update()


def skin_rigid(obj, bone_name, arm):
    obj.vertex_groups.clear()
    vg = obj.vertex_groups.new(name=bone_name)
    vg.add([v.index for v in obj.data.vertices], 1.0, "REPLACE")
    inv_arm = arm.matrix_world.inverted()
    for v in obj.data.vertices:
        v.co = inv_arm @ v.co
    obj.data.update()
    obj.parent = arm
    obj.matrix_parent_inverse = Matrix.Identity(4)
    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm


def skin_transfer_from_body(obj, body_ref, arm):
    inv_arm = arm.matrix_world.inverted()
    for v in obj.data.vertices:
        v.co = inv_arm @ v.co
    obj.data.update()
    obj.parent = arm
    obj.matrix_parent_inverse = Matrix.Identity(4)

    obj.vertex_groups.clear()
    for vg in body_ref.vertex_groups:
        obj.vertex_groups.new(name=vg.name)

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    dt = obj.modifiers.new(name="WeightTransfer", type="DATA_TRANSFER")
    dt.object = body_ref
    dt.use_vert_data = True
    dt.data_types_verts = {"VGROUP_WEIGHTS"}
    dt.vert_mapping = "POLYINTERP_NEAREST"
    bpy.ops.object.modifier_apply(modifier=dt.name)

    bpy.ops.object.mode_set(mode="WEIGHT_PAINT")
    bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
    bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
    bpy.ops.object.mode_set(mode="OBJECT")

    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm


def build_clean_tactical_head(arm, faction):
    """Creates a sculpted human head with painted face features, shemagh/balaclava collar,
    and helmet-mounted ballistic goggles under the kit helmet.

    Fits Grab3D's `Head` and `neck` bones seamlessly. Uses tile 0 (high-res cylindrical
    face texture + woven shemagh/balaclava + matte goggle frame + smoked lens).
    """
    bm = bmesh.new()
    hc_y = -0.024
    hc_z = 1.652

    # 1. Sculpted human head (24x18 sphere deformed into realistic skull, brow, nose, jaw, chin).
    ret_h = bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=18, radius=1.0)
    head_verts = ret_h["verts"]
    for v in head_verts:
        x, y, z = v.co.x, v.co.y, v.co.z
        # Base cranial ellipsoid with narrower lower jaw and chin taper.
        jaw_t = max(0.0, (-z - 0.15) / 0.85)
        sx = 0.088 * (1.0 - 0.24 * jaw_t * jaw_t)
        sy = 0.104 * (1.0 - 0.14 * jaw_t)
        sz = 0.118
        px = x * sx
        py = y * sy + hc_y
        pz = z * sz + hc_z

        # Front face sculpting (y < 0 faces forward -Y).
        if y < -0.15:
            front_w = min(1.0, (-y - 0.15) / 0.65)
            # Brow ridge protrusion (z ~ +0.16..+0.34).
            brow = math.exp(-((z - 0.22) / 0.12) ** 2) * math.exp(-((x / 0.58) ** 2))
            py -= 0.009 * brow * front_w
            # Orbital eye-socket recesses (x ~ +-0.24, z ~ +0.06).
            for ex in (-0.24, 0.24):
                eye_d = math.exp(-(((x - ex) / 0.14) ** 2 + ((z - 0.06) / 0.10) ** 2))
                py += 0.009 * eye_d * front_w
            # Nose bridge & nose tip (center x ~ 0, z ~ -0.18..+0.12).
            nose_bridge = math.exp(-((x / 0.13) ** 2)) * math.exp(-(((z + 0.06) / 0.18) ** 2))
            nose_tip = math.exp(-((x / 0.11) ** 2)) * math.exp(-(((z + 0.17) / 0.09) ** 2))
            py -= (0.014 * nose_bridge + 0.011 * nose_tip) * front_w
            # Cheekbone fullness (x ~ +-0.48, z ~ -0.12).
            for cx in (-0.48, 0.48):
                cheek = math.exp(-(((x - cx) / 0.22) ** 2 + ((z + 0.12) / 0.18) ** 2))
                py -= 0.006 * cheek * front_w
            # Subtle mouth/lips contour & defined chin (z ~ -0.44 and -0.74).
            lips = math.exp(-((x / 0.24) ** 2)) * math.exp(-(((z + 0.42) / 0.09) ** 2))
            chin = math.exp(-((x / 0.26) ** 2)) * math.exp(-(((z + 0.72) / 0.16) ** 2))
            py -= (0.005 * lips + 0.011 * chin) * front_w

        # Subtle ear bumps on sides under helmet cut.
        if abs(x) > 0.80 and -0.25 < z < 0.18 and -0.22 < y < 0.32:
            ear = math.exp(-(((z + 0.04) / 0.18) ** 2 + ((y - 0.05) / 0.20) ** 2))
            px += (0.012 if x > 0 else -0.012) * ear

        v.co = Vector((px, py, pz))

    # 2. Anatomical neck tucked cleanly inside collar.
    ret_n = bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=16,
        radius1=0.064,
        radius2=0.054,
        depth=0.115,
    )
    neck_verts = ret_n["verts"]
    for v in neck_verts:
        v.co += Vector((0.0, -0.012, 1.515))

    # 3. Draped tactical shemagh (US) / ribbed balaclava collar (RU) bridging neck & shirt collar.
    ret_s = bmesh.ops.create_uvsphere(bm, u_segments=18, v_segments=10, radius=1.0)
    scarf_verts = ret_s["verts"]
    for v in scarf_verts:
        x, y, z = v.co.x, v.co.y, v.co.z
        ang = math.atan2(x, -y)
        fold = 1.0 + 0.07 * math.sin(ang * 5.0 + z * 4.0) + 0.05 * math.cos(z * 9.0)
        # Wider at bottom to sit over shirt collar & tuck neatly under jaw.
        taper = 1.0 - 0.24 * ((z + 1.0) * 0.5)
        rx = (0.106 if faction == "us" else 0.092) * taper * fold
        ry = (0.104 if faction == "us" else 0.090) * taper * fold
        rz = 0.062 if faction == "us" else 0.056
        # Drop slightly lower in front like a wrapped shemagh fold.
        front_drop = -0.016 * max(0.0, -y) if faction == "us" else -0.008 * max(0.0, -y)
        v.co = Vector((x * rx, y * ry - 0.016, z * rz + 1.508 + front_drop))

    # 4. Helmet-mounted ballistic goggles (matte polymer frame + dark smoked dual lens).
    # Resting on the front brow of the helmet so the soldier's real face stays clearly visible!
    goggle_frame_verts = []
    goggle_lens_verts = []
    ret_gf = bmesh.ops.create_uvsphere(bm, u_segments=18, v_segments=8, radius=1.0)
    goggle_frame_verts = ret_gf["verts"]
    for v in goggle_frame_verts:
        x, y, z = v.co.x, v.co.y, v.co.z
        ang = x * 0.88
        rad = 0.138 + (0.015 if y < 0.0 else -0.010)
        gx = math.sin(ang) * rad
        gy = -math.cos(ang) * rad - 0.022
        # Subtle nose-bridge notch in bottom center of frame.
        notch = 0.009 * math.exp(-((x / 0.22) ** 2)) if z < 0.0 else 0.0
        gz = 1.734 + z * 0.030 + notch
        v.co = Vector((gx, gy, gz))

    ret_gl = bmesh.ops.create_uvsphere(bm, u_segments=16, v_segments=6, radius=1.0)
    goggle_lens_verts = ret_gl["verts"]
    for v in goggle_lens_verts:
        x, y, z = v.co.x, v.co.y, v.co.z
        ang = x * 0.78
        rad = 0.144 + (0.012 if y < 0.0 else -0.006)
        gx = math.sin(ang) * rad
        gy = -math.cos(ang) * rad - 0.022
        notch = 0.008 * math.exp(-((x / 0.22) ** 2)) if z < 0.0 else 0.0
        gz = 1.734 + z * 0.023 + notch
        v.co = Vector((gx, gy, gz))

    # Elastic goggle strap wrapping around helmet sides & rear.
    ret_st = bmesh.ops.create_cone(
        bm,
        cap_ends=False,
        cap_tris=False,
        segments=20,
        radius1=0.136,
        radius2=0.136,
        depth=0.026,
    )
    strap_verts = ret_st["verts"]
    for v in strap_verts:
        v.co = Vector((v.co.x * 0.99, v.co.y * 1.08 - 0.018, v.co.z + 1.726))

    uv_layer = bm.loops.layers.uv.new("UVMap")
    head_set = set(head_verts)
    neck_set = set(neck_verts)
    scarf_set = set(scarf_verts)
    frame_set = set(goggle_frame_verts) | set(strap_verts)
    lens_set = set(goggle_lens_verts)

    for f in bm.faces:
        f.smooth = True
        in_head = all(v in head_set for v in f.verts)
        in_lens = all(v in lens_set for v in f.verts)
        in_frame = all(v in frame_set for v in f.verts)
        in_scarf = all(v in scarf_set for v in f.verts)
        in_neck = all(v in neck_set for v in f.verts)
        for loop in f.loops:
            vp = loop.vert.co
            if in_lens:
                loop[uv_layer].uv = (0.5, 0.96)
            elif in_frame:
                loop[uv_layer].uv = (0.5, 0.88)
            elif in_scarf or in_neck:
                ang = math.atan2(vp.x, -(vp.y + 0.016))
                u = 0.5 + (ang / (2.0 * math.pi)) * 0.90
                v_coord = 0.71 + max(0.0, min(1.0, (vp.z - 1.44) / 0.14)) * 0.12
                loop[uv_layer].uv = (max(0.02, min(0.98, u)), v_coord)
            elif in_head:
                # Cylindrical frontal projection centered on -Y face into v in [0.02..0.68].
                dx = vp.x
                dy = -(vp.y - hc_y)
                theta = math.atan2(dx, dy)  # 0 = dead front, +-pi = back of head.
                u = 0.5 + (theta / math.pi) * 0.46
                v_norm = (vp.z - (hc_z - 0.122)) / 0.244
                v_coord = 0.02 + max(0.0, min(1.0, v_norm)) * 0.66
                loop[uv_layer].uv = (max(0.02, min(0.98, u)), v_coord)
            else:
                loop[uv_layer].uv = (0.5, 0.35)

    mesh = bpy.data.meshes.new("Tactical_HeadNeck_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    obj = bpy.data.objects.new("Tactical_HeadNeck", mesh)
    bpy.context.collection.objects.link(obj)

    inv_arm = arm.matrix_world.inverted()
    vg_head = obj.vertex_groups.new(name="Head")
    vg_neck = obj.vertex_groups.new(name="neck")
    for v in obj.data.vertices:
        wz = v.co.z
        if wz >= 1.565:
            vg_head.add([v.index], 1.0, "REPLACE")
        elif wz <= 1.505:
            vg_neck.add([v.index], 1.0, "REPLACE")
        else:
            t = (wz - 1.505) / 0.060
            vg_head.add([v.index], t, "REPLACE")
            vg_neck.add([v.index], 1.0 - t, "REPLACE")
        v.co = inv_arm @ v.co
    obj.data.update()
    obj.parent = arm
    obj.matrix_parent_inverse = Matrix.Identity(4)
    mod = obj.modifiers.new(name="Armature", type="ARMATURE")
    mod.object = arm
    return obj


def make_head_tile_arrays(tile_size, faction):
    """Generates a detailed 512x512 face texture (skin, eyes, brows, nose, lips, stubble,
    hairline, RU half-balaclava), woven shemagh/gaiter band, and goggle frame/lens bands."""
    alb = np.zeros((tile_size, tile_size, 4), dtype=np.float32)
    alb[:, :, 3] = 1.0
    orm = np.zeros((tile_size, tile_size, 4), dtype=np.float32)
    orm[:, :, 0] = 1.0
    orm[:, :, 1] = 0.72
    orm[:, :, 2] = 0.0
    orm[:, :, 3] = 1.0
    nrm = np.zeros((tile_size, tile_size, 4), dtype=np.float32)
    nrm[:, :, 0] = 0.5
    nrm[:, :, 1] = 0.5
    nrm[:, :, 2] = 1.0
    nrm[:, :, 3] = 1.0

    # Coordinate grids in [0..1]: u horizontal (0.5 = nose center), v vertical (0 = bottom).
    u = np.linspace(0.0, 1.0, tile_size, dtype=np.float32)[None, :]
    v = np.linspace(0.0, 1.0, tile_size, dtype=np.float32)[:, None]
    du = u - 0.5

    # --- Region 1: v in [0.0..0.70] Cylindrical Human Face + Buzzcut Hair ---
    face_mask = v < 0.70
    # Warm sun-weathered rugged skin base with subtle cheek warmth and fine micro-grain.
    grain = (
        np.sin(u * 145.0) * np.cos(v * 163.0) * 0.014
        + np.sin((u + v) * 230.0) * 0.010
    )
    skin_r = np.full((tile_size, tile_size), 0.73, dtype=np.float32) + grain
    skin_g = np.full((tile_size, tile_size), 0.53, dtype=np.float32) + grain * 0.85
    skin_b = np.full((tile_size, tile_size), 0.40, dtype=np.float32) + grain * 0.75

    # Natural facial warmth on cheeks & nose bridge.
    cheek_warm = (
        np.exp(-(((du - 0.075) / 0.048) ** 2 + ((v - 0.31) / 0.048) ** 2))
        + np.exp(-(((du + 0.075) / 0.048) ** 2 + ((v - 0.31) / 0.048) ** 2))
    )
    skin_r += cheek_warm * 0.040
    skin_g -= cheek_warm * 0.015
    skin_b -= cheek_warm * 0.020

    # Rugged 5-o'clock beard stubble across lower jaw, chin, and upper lip.
    stubble = (
        np.exp(-((du / 0.115) ** 2))
        * np.clip((0.285 - v) / 0.070, 0.0, 1.0)
        * np.clip((v - 0.075) / 0.055, 0.0, 1.0)
    )
    stubble_tex = 0.72 + 0.28 * np.sin(u * 420.0) * np.cos(v * 410.0)
    stubble_amt = stubble * stubble_tex * 0.21
    skin_r -= stubble_amt * 1.05
    skin_g -= stubble_amt * 0.92
    skin_b -= stubble_amt * 0.72

    # Orbital eye-socket shading (natural brow & temple depth).
    orbit = (
        np.exp(-(((du - 0.046) / 0.032) ** 2 + ((v - 0.376) / 0.026) ** 2))
        + np.exp(-(((du + 0.046) / 0.032) ** 2 + ((v - 0.376) / 0.026) ** 2))
    )
    skin_r -= orbit * 0.14
    skin_g -= orbit * 0.13
    skin_b -= orbit * 0.10

    # Nose bridge highlight + side-nose shadow + under-nose shadow & nostrils.
    nose_hi = np.exp(-((du / 0.011) ** 2 + ((v - 0.340) / 0.048) ** 2))
    skin_r += nose_hi * 0.065
    skin_g += nose_hi * 0.055
    skin_b += nose_hi * 0.040
    nose_sides = (
        np.exp(-(((du - 0.020) / 0.011) ** 2 + ((v - 0.332) / 0.042) ** 2))
        + np.exp(-(((du + 0.020) / 0.011) ** 2 + ((v - 0.332) / 0.042) ** 2))
    )
    under_nose = np.exp(-((du / 0.020) ** 2 + ((v - 0.290) / 0.010) ** 2))
    nostrils = (
        np.exp(-(((du - 0.010) / 0.0055) ** 2 + ((v - 0.294) / 0.005) ** 2))
        + np.exp(-(((du + 0.010) / 0.0055) ** 2 + ((v - 0.294) / 0.005) ** 2))
    )
    nose_sh = nose_sides * 0.11 + under_nose * 0.18 + nostrils * 0.36
    skin_r -= nose_sh
    skin_g -= nose_sh * 0.88
    skin_b -= nose_sh * 0.75

    # Natural mouth & lip line (v ~ 0.236, cleanly visible above helmet chinstrap).
    lips_m = np.exp(-((du / 0.034) ** 2 + ((v - 0.236) / 0.012) ** 2))
    lip_line = np.exp(-((du / 0.031) ** 2 + ((v - 0.237) / 0.0036) ** 2))
    chin_sh = np.exp(-((du / 0.030) ** 2 + ((v - 0.208) / 0.012) ** 2))
    skin_r = skin_r * (1.0 - lips_m * 0.22) + lips_m * 0.11 - lip_line * 0.30 - chin_sh * 0.10
    skin_g = skin_g * (1.0 - lips_m * 0.35) + lips_m * 0.06 - lip_line * 0.26 - chin_sh * 0.08
    skin_b = skin_b * (1.0 - lips_m * 0.38) + lips_m * 0.05 - lip_line * 0.22 - chin_sh * 0.07

    # Eyes: anatomically spaced (eu = +-0.045), almond sclera, iris, pupil, lash line, eyebrows!
    for sign in (-1.0, 1.0):
        eu = sign * 0.045
        ev = 0.372
        dx_e = (du - eu) / 0.0195
        dy_e = (v - ev) / 0.0092
        eye_r2 = dx_e * dx_e + dy_e * dy_e
        sclera = np.clip((1.0 - eye_r2) * 3.0, 0.0, 1.0)
        skin_r = skin_r * (1.0 - sclera) + 0.82 * sclera
        skin_g = skin_g * (1.0 - sclera) + 0.79 * sclera
        skin_b = skin_b * (1.0 - sclera) + 0.76 * sclera

        ir_r = np.sqrt(((du - eu) / 0.0092) ** 2 + ((v - ev) / 0.0088) ** 2)
        iris = np.clip((1.0 - ir_r) * 3.5, 0.0, 1.0) * sclera
        pupil = np.clip((0.48 - ir_r) * 5.0, 0.0, 1.0) * sclera
        ir_col = (0.20, 0.27, 0.24) if faction == "us" else (0.19, 0.16, 0.13)
        skin_r = skin_r * (1.0 - iris) + ir_col[0] * iris
        skin_g = skin_g * (1.0 - iris) + ir_col[1] * iris
        skin_b = skin_b * (1.0 - iris) + ir_col[2] * iris
        skin_r = skin_r * (1.0 - pupil) + 0.03 * pupil
        skin_g = skin_g * (1.0 - pupil) + 0.03 * pupil
        skin_b = skin_b * (1.0 - pupil) + 0.03 * pupil

        spec = np.exp(-(((du - (eu - 0.003)) / 0.0024) ** 2 + ((v - (ev + 0.0025)) / 0.0024) ** 2))
        skin_r += spec * 0.38 * sclera
        skin_g += spec * 0.38 * sclera
        skin_b += spec * 0.38 * sclera

        # Crisp dark upper eyelid / lash crease.
        lash = np.exp(-(((du - eu) / 0.022) ** 2 + ((v - (ev + 0.0085)) / 0.0038) ** 2))
        skin_r = skin_r * (1.0 - lash * 0.76) + 0.10 * lash * 0.76
        skin_g = skin_g * (1.0 - lash * 0.76) + 0.07 * lash * 0.76
        skin_b = skin_b * (1.0 - lash * 0.76) + 0.05 * lash * 0.76

        # Determined, slightly furrowed eyebrows right above the orbital ridge.
        brow_arch = 0.402 + 0.005 * np.cos((du - eu) * 42.0) + 0.004 * sign * (du - eu) * 14.0
        brow_m = np.exp(-(((du - eu) / 0.027) ** 2 + ((v - brow_arch) / 0.0068) ** 2))
        brow_m = np.clip(brow_m * 1.45, 0.0, 0.92)
        b_col = (0.14, 0.10, 0.07) if faction == "us" else (0.12, 0.09, 0.07)
        skin_r = skin_r * (1.0 - brow_m) + b_col[0] * brow_m
        skin_g = skin_g * (1.0 - brow_m) + b_col[1] * brow_m
        skin_b = skin_b * (1.0 - brow_m) + b_col[2] * brow_m

    # Military buzzcut hair on back/sides & upper forehead under the helmet.
    hair_edge = 0.49 + 0.04 * np.cos(du * 12.0) - np.clip((np.abs(du) - 0.17) * 1.4, 0.0, 0.34)
    hair_m = np.clip((v - hair_edge) * 28.0, 0.0, 1.0)
    back_m = np.clip((np.abs(du) - 0.23) * 22.0, 0.0, 1.0) * np.clip((v - 0.14) * 18.0, 0.0, 1.0)
    hair_tot = np.clip(np.maximum(hair_m, back_m), 0.0, 1.0)
    h_noise = 0.86 + 0.14 * np.sin(u * 310.0) * np.cos(v * 290.0)
    skin_r = skin_r * (1.0 - hair_tot) + 0.14 * h_noise * hair_tot
    skin_g = skin_g * (1.0 - hair_tot) + 0.10 * h_noise * hair_tot
    skin_b = skin_b * (1.0 - hair_tot) + 0.07 * h_noise * hair_tot

    # Russian soldiers wear a full-hood olive-charcoal balaclava with a crisp eye opening!
    balaclava_mask = np.zeros((tile_size, tile_size), dtype=np.float32)
    if faction == "ru":
        hem_bot = 0.328 + 0.018 * np.exp(-((du / 0.045) ** 2))
        hem_top = 0.422 + 0.010 * np.cos(du * 18.0)
        eye_window = (
            np.clip((v - hem_bot) * 65.0, 0.0, 1.0)
            * np.clip((hem_top - v) * 65.0, 0.0, 1.0)
            * np.clip((0.108 - np.abs(du)) * 45.0, 0.0, 1.0)
        )
        balaclava_mask = (1.0 - eye_window) * face_mask.astype(np.float32)
        rib = 0.88 + 0.12 * np.sin(u * 260.0) * np.cos(v * 240.0) + 0.06 * np.sin(v * 95.0)
        skin_r = skin_r * (1.0 - balaclava_mask) + (0.15 * rib) * balaclava_mask
        skin_g = skin_g * (1.0 - balaclava_mask) + (0.20 * rib) * balaclava_mask
        skin_b = skin_b * (1.0 - balaclava_mask) + (0.13 * rib) * balaclava_mask

    alb[:, :, 0] = np.where(face_mask, np.clip(skin_r, 0.0, 1.0), alb[:, :, 0])
    alb[:, :, 1] = np.where(face_mask, np.clip(skin_g, 0.0, 1.0), alb[:, :, 1])
    alb[:, :, 2] = np.where(face_mask, np.clip(skin_b, 0.0, 1.0), alb[:, :, 2])
    face_rough = 0.64 * (1.0 - balaclava_mask) + 0.92 * balaclava_mask + hair_tot * 0.22
    orm[:, :, 1] = np.where(face_mask, np.clip(face_rough, 0.45, 0.96), orm[:, :, 1])

    # --- Region 2: v in [0.70..0.84] Woven Shemagh (US) / Ribbed Gaiter (RU) ---
    h1 = int(tile_size * 0.70)
    h2 = int(tile_size * 0.84)
    su = u[:, :]
    sv = v[h1:h2, :]
    if faction == "us":
        # Desert coyote tan woven keffiyeh/shemagh pattern with dark olive-brown checks.
        weave_a = (np.sin(su * 160.0) * np.sin(sv * 160.0)) > 0.15
        stripe = np.abs(np.sin((su + sv) * 48.0)) > 0.86
        pat = np.where(weave_a | stripe, 0.70, 1.0).astype(np.float32)
        fold_sh = (0.86 + 0.14 * np.sin(sv * 75.0 + su * 14.0)).astype(np.float32)
        alb[h1:h2, :, 0] = np.clip(0.56 * pat * fold_sh, 0.0, 1.0)
        alb[h1:h2, :, 1] = np.clip(0.47 * pat * fold_sh, 0.0, 1.0)
        alb[h1:h2, :, 2] = np.clip(0.33 * pat * fold_sh, 0.0, 1.0)
    else:
        knit = (0.86 + 0.14 * np.sin(su * 220.0) * np.cos(sv * 190.0)).astype(np.float32)
        fold_sh = (0.88 + 0.12 * np.sin(sv * 85.0)).astype(np.float32)
        alb[h1:h2, :, 0] = np.clip(0.16 * knit * fold_sh, 0.0, 1.0)
        alb[h1:h2, :, 1] = np.clip(0.22 * knit * fold_sh, 0.0, 1.0)
        alb[h1:h2, :, 2] = np.clip(0.14 * knit * fold_sh, 0.0, 1.0)
    orm[h1:h2, :, 1] = 0.92
    nrm[h1:h2, :, 0] = np.clip(0.5 + 0.12 * np.sin(su * 190.0), 0.2, 0.8)
    nrm[h1:h2, :, 1] = np.clip(0.5 + 0.12 * np.cos(sv * 180.0), 0.2, 0.8)

    # --- Region 3: v in [0.84..0.92] Ballistic Goggle Polymer Frame & Strap ---
    h3 = int(tile_size * 0.92)
    if faction == "us":
        alb[h2:h3, :, :3] = (0.34, 0.29, 0.21)
    else:
        alb[h2:h3, :, :3] = (0.14, 0.16, 0.13)
    orm[h2:h3, :, 1] = 0.72
    orm[h2:h3, :, 2] = 0.08

    # --- Region 4: v in [0.92..1.00] Dark Smoked Ballistic Goggle Lens ---
    alb[h3:, :, :3] = (0.04, 0.055, 0.07)
    orm[h3:, :, 1] = 0.12
    orm[h3:, :, 2] = 0.35
    return alb, orm, nrm


# ==============================================================================
# Analytical 2-Bone IK (Zero-Twist Shortest Arc) + Two-Handed Rifle Animations
# ==============================================================================


def solve_two_bone_ik(root_pos, mid_len, end_len, target_pos, pole_pos):
    to_tgt = target_pos - root_pos
    dist = to_tgt.length
    max_reach = (mid_len + end_len) * 0.992
    min_reach = abs(mid_len - end_len) + 1e-4
    if dist < 1e-5:
        fwd = Vector((0.0, -1.0, 0.0))
        dist = min_reach
    else:
        fwd = to_tgt / dist
        dist = max(min_reach, min(max_reach, dist))

    cos_a = (mid_len * mid_len + dist * dist - end_len * end_len) / (2.0 * mid_len * dist)
    cos_a = max(-1.0, min(1.0, cos_a))
    sin_a = math.sqrt(max(0.0, 1.0 - cos_a * cos_a))

    pole_vec = pole_pos - root_pos
    pole_perp = pole_vec - fwd * pole_vec.dot(fwd)
    if pole_perp.length < 1e-5:
        pole_perp = Vector((0.0, 1.0, -1.0))
        pole_perp = pole_perp - fwd * pole_perp.dot(fwd)
    pole_dir = pole_perp.normalized()

    mid_pos = root_pos + fwd * (mid_len * cos_a) + pole_dir * (mid_len * sin_a)
    eff_pos = root_pos + fwd * dist
    return mid_pos, eff_pos


def set_bone_world_rotation(arm, pb, target_rot_3x3):
    bpy.context.view_layer.update()
    arm_rot = arm.matrix_world.to_3x3().normalized()
    if pb.parent:
        parent_world_rot = arm_rot @ pb.parent.matrix.to_3x3().normalized()
        rest_rel = pb.parent.bone.matrix_local.to_3x3().inverted() @ pb.bone.matrix_local.to_3x3()
    else:
        parent_world_rot = arm_rot
        rest_rel = pb.bone.matrix_local.to_3x3()
    desired_local = (parent_world_rot @ rest_rel).inverted() @ target_rot_3x3
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = desired_local.to_quaternion().normalized()
    bpy.context.view_layer.update()


def swing_bone_y_no_twist(arm, pb, target_dir):
    """Rotates `pb` from its current parent-carried orientation by shortest-arc swing (zero twist)."""
    pb.rotation_mode = "QUATERNION"
    pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
    bpy.context.view_layer.update()
    arm_rot = arm.matrix_world.to_3x3().normalized()
    cur_rot = arm_rot @ pb.matrix.to_3x3().normalized()
    cur_y = cur_rot.col[1].normalized()
    swing = cur_y.rotation_difference(target_dir.normalized()).to_matrix()
    set_bone_world_rotation(arm, pb, swing @ cur_rot)


def build_arm_ik_pose(
    arm,
    r_hand_target,
    l_hand_target,
    rifle_fwd,
    rifle_up,
    r_elbow_pole,
    l_elbow_pole,
):
    bpy.context.view_layer.update()
    rf = rifle_fwd.normalized()
    ru = (rifle_up - rf * rifle_up.dot(rf)).normalized()
    rr = rf.cross(ru).normalized()

    # Reset shoulders & arms to neutral before computing shortest-arc swings!
    for bname in [
        "RightShoulder",
        "RightArm",
        "RightForeArm",
        "RightHand",
        "LeftShoulder",
        "LeftArm",
        "LeftForeArm",
        "LeftHand",
    ]:
        pb = arm.pose.bones[bname]
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
    bpy.context.view_layer.update()

    # Right arm IK using zero-twist shortest-arc swings!
    pb_ra = arm.pose.bones["RightArm"]
    pb_rf = arm.pose.bones["RightForeArm"]
    pb_rh = arm.pose.bones["RightHand"]
    ra_pos = arm.matrix_world @ pb_ra.head
    ra_len = (arm.matrix_world @ pb_rf.head - ra_pos).length
    rf_len = (arm.matrix_world @ pb_rh.head - (arm.matrix_world @ pb_rf.head)).length

    r_elbow, r_wrist = solve_two_bone_ik(ra_pos, ra_len, rf_len, r_hand_target, r_elbow_pole)
    swing_bone_y_no_twist(arm, pb_ra, r_elbow - ra_pos)
    r_elbow_actual = arm.matrix_world @ pb_rf.head
    swing_bone_y_no_twist(arm, pb_rf, r_wrist - r_elbow_actual)

    # Orient RightHand cleanly for weapon attachment (SquadAnimator: prop +X -> bone +Y, prop +Y -> bone -X).
    rh_x = -ru
    rh_y = rf
    rh_z = rh_x.cross(rh_y).normalized()
    set_bone_world_rotation(arm, pb_rh, Matrix((rh_x, rh_y, rh_z)).transposed())

    # Left arm IK using zero-twist shortest-arc swings!
    pb_la = arm.pose.bones["LeftArm"]
    pb_lf = arm.pose.bones["LeftForeArm"]
    pb_lh = arm.pose.bones["LeftHand"]
    la_pos = arm.matrix_world @ pb_la.head
    la_len = (arm.matrix_world @ pb_lf.head - la_pos).length
    lf_len = (arm.matrix_world @ pb_lh.head - (arm.matrix_world @ pb_lf.head)).length

    l_elbow, l_wrist = solve_two_bone_ik(la_pos, la_len, lf_len, l_hand_target, l_elbow_pole)
    swing_bone_y_no_twist(arm, pb_la, l_elbow - la_pos)
    l_elbow_actual = arm.matrix_world @ pb_lf.head
    swing_bone_y_no_twist(arm, pb_lf, l_wrist - l_elbow_actual)

    # Orient LeftHand gently (minimal twist from forearm) so palm cradles under handguard!
    swing_bone_y_no_twist(arm, pb_lh, (rf * 0.55 + rr * 0.78 + ru * 0.25).normalized())


def reset_pose(arm):
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.location = Vector((0.0, 0.0, 0.0))
        pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
        pb.scale = Vector((1.0, 1.0, 1.0))
    bpy.context.view_layer.update()


def keyframe_all_bones(arm, frame):
    for pb in arm.pose.bones:
        pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)
        if pb.name == "Hips":
            pb.keyframe_insert(data_path="location", frame=frame)


def apply_combat_stance_lower_body(arm, crouch_m=0.04, yaw_deg=18.0, breath=0.0):
    reset_pose(arm)
    hips = arm.pose.bones["Hips"]
    hips_drop_world = Vector((0.0, 0.02, -crouch_m))
    hips_mat_inv = (arm.matrix_world.to_3x3() @ hips.bone.matrix_local.to_3x3()).inverted()
    hips.location = hips_mat_inv @ hips_drop_world

    def add_world_rot(bname, rx_deg, ry_deg, rz_deg):
        pb = arm.pose.bones[bname]
        bpy.context.view_layer.update()
        cur_w = arm.matrix_world.to_3x3().normalized() @ pb.matrix.to_3x3().normalized()
        delta = Euler((math.radians(rx_deg), math.radians(ry_deg), math.radians(rz_deg)), "XYZ").to_matrix()
        set_bone_world_rotation(arm, pb, delta @ cur_w)

    add_world_rot("Hips", 3.0, 0.0, -yaw_deg * 0.55)
    add_world_rot("Spine02", 4.0 + breath * 1.2, 0.0, -yaw_deg * 0.25)
    add_world_rot("Spine01", 4.0 + breath * 1.0, 0.0, -yaw_deg * 0.20)
    add_world_rot("Spine", 3.0, 0.0, 0.0)
    add_world_rot("neck", -4.0, 0.0, yaw_deg * 0.45)
    add_world_rot("Head", -4.0, 0.0, yaw_deg * 0.55)

    knee_bend = 14.0 + crouch_m * 210.0
    add_world_rot("LeftUpLeg", -knee_bend * 0.85, 0.0, 8.0)
    add_world_rot("LeftLeg", knee_bend * 1.15, 0.0, 0.0)
    add_world_rot("LeftFoot", -knee_bend * 0.30, 0.0, 0.0)

    add_world_rot("RightUpLeg", knee_bend * 0.25, 0.0, -14.0)
    add_world_rot("RightLeg", knee_bend * 0.80, 0.0, 0.0)
    add_world_rot("RightFoot", -knee_bend * 0.90, 0.0, 0.0)
    bpy.context.view_layer.update()

    l_foot_z = (arm.matrix_world @ arm.pose.bones["LeftToeBase"].head).z
    r_foot_z = (arm.matrix_world @ arm.pose.bones["RightToeBase"].head).z
    corr_z = 0.040 - min(l_foot_z, r_foot_z)
    hips.location += hips_mat_inv @ Vector((0.0, 0.0, corr_z))
    bpy.context.view_layer.update()


def create_two_handed_action(arm, action_name, frames, pose_fn):
    act = bpy.data.actions.new(name=action_name)
    arm.animation_data_create()
    arm.animation_data.action = act
    for f in frames:
        t = float(f - frames[0]) / max(float(frames[-1] - frames[0]), 1.0)
        pose_fn(arm, t, f)
        keyframe_all_bones(arm, f)
    return act


def build_upper_body_rifle_overlay(arm, src_action, new_name):
    f0, f1 = int(round(src_action.frame_range[0])), int(round(src_action.frame_range[1]))
    frames = list(range(f0, f1 + 1))

    arm.animation_data_create()
    arm.animation_data.action = src_action
    sampled = {}
    for f in frames:
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        sampled[f] = {
            pb.name: (pb.location.copy(), pb.rotation_quaternion.copy())
            for pb in arm.pose.bones
        }

    act = bpy.data.actions.new(name=new_name)
    arm.animation_data.action = act
    for f in frames:
        t = float(f - frames[0]) / max(float(frames[-1] - frames[0]), 1.0)
        for pb in arm.pose.bones:
            pb.rotation_mode = "QUATERNION"
            loc, rot = sampled[f][pb.name]
            pb.location = loc
            pb.rotation_quaternion = rot
        bpy.context.view_layer.update()

        chest = arm.matrix_world @ arm.pose.bones["Spine01"].head
        sway = math.sin(t * 2.0 * math.pi)
        r_hand = chest + Vector((-0.14, -0.22, -0.02 + sway * 0.014))
        rifle_fwd = Vector((0.36, -0.92, -0.14)).normalized()
        rifle_up = Vector((0.08, -0.10, 0.99)).normalized()
        # Left hand directly under the rifle handguard (~0.32m forward + 0.03m up along rifle).
        l_hand = r_hand + rifle_fwd * 0.32 + rifle_up * 0.02
        r_pole = chest + Vector((-0.44, 0.14, -0.24))
        l_pole = chest + Vector((0.38, -0.04, -0.26))
        build_arm_ik_pose(arm, r_hand, l_hand, rifle_fwd, rifle_up, r_pole, l_pole)
        keyframe_all_bones(arm, f)

    return act


def retarget_quaternius_death(grab_arm):
    before = set(bpy.data.objects)
    before_acts = set(bpy.data.actions)
    bpy.ops.import_scene.gltf(filepath=str(QUAT_GLB))
    new_objs = [o for o in bpy.data.objects if o not in before]
    new_acts = [a for a in bpy.data.actions if a not in before_acts]

    quat_arm = next((o for o in new_objs if o.type == "ARMATURE"), None)
    death_act = next((a for a in new_acts if a.name.endswith("|Death") or a.name == "Death"), None)
    if quat_arm is None or death_act is None:
        return None

    quat_arm.data.pose_position = "REST"
    grab_arm.data.pose_position = "REST"
    bpy.context.view_layer.update()

    quat_arm_rot = quat_arm.matrix_world.to_3x3().normalized()
    grab_arm_rot = grab_arm.matrix_world.to_3x3().normalized()

    quat_rest_rot = {
        qb.name: quat_arm_rot @ qb.matrix_local.to_3x3().normalized()
        for qb in quat_arm.data.bones
    }
    grab_rest_rot = {
        gb.name: grab_arm_rot @ gb.matrix_local.to_3x3().normalized()
        for gb in grab_arm.data.bones
    }

    quat_hips_rest = quat_arm.matrix_world @ quat_arm.data.bones["Hips"].head_local
    grab_hips_rest = grab_arm.matrix_world @ grab_arm.data.bones["Hips"].head_local
    scale_ratio = grab_hips_rest.z / max(quat_hips_rest.z, 0.1)

    quat_arm.data.pose_position = "POSE"
    grab_arm.data.pose_position = "POSE"
    quat_arm.animation_data_create()
    quat_arm.animation_data.action = death_act

    out_act = bpy.data.actions.new(name="Death")
    grab_arm.animation_data_create()
    grab_arm.animation_data.action = out_act

    f0 = int(round(death_act.frame_range[0]))
    f1 = int(round(death_act.frame_range[1]))
    inv_grab_hips = (
        grab_arm.matrix_world.to_3x3() @ grab_arm.data.bones["Hips"].matrix_local.to_3x3()
    ).inverted()
    inv_map = {v: k for k, v in QUAT_TO_GRAB3D.items()}

    for f in range(f0, f1 + 1):
        bpy.context.scene.frame_set(f)
        bpy.context.view_layer.update()
        reset_pose(grab_arm)

        q_hips_pos = quat_arm.matrix_world @ quat_arm.pose.bones["Hips"].head
        delta_w = (q_hips_pos - quat_hips_rest) * scale_ratio
        grab_arm.pose.bones["Hips"].location = inv_grab_hips @ delta_w

        for gname in GRAB3D_HIERARCHY_ORDER:
            qname = inv_map.get(gname)
            if qname is None or qname not in quat_arm.pose.bones:
                continue
            qpb = quat_arm.pose.bones[qname]
            gpb = grab_arm.pose.bones[gname]
            q_world_rot = quat_arm_rot @ qpb.matrix.to_3x3().normalized()
            r_delta = q_world_rot @ quat_rest_rot[qname].inverted()
            set_bone_world_rotation(grab_arm, gpb, r_delta @ grab_rest_rot[gname])

        bpy.context.view_layer.update()
        min_z = min((grab_arm.matrix_world @ pb.head).z for pb in grab_arm.pose.bones)
        if min_z < 0.06:
            grab_arm.pose.bones["Hips"].location += inv_grab_hips @ Vector((0.0, 0.0, 0.06 - min_z))
            bpy.context.view_layer.update()

        keyframe_all_bones(grab_arm, f)

    for o in new_objs:
        bpy.data.objects.remove(o, do_unlink=True)
    for a in new_acts:
        if a.users == 0:
            bpy.data.actions.remove(a)

    return out_act


def setup_animations(arm):
    orig_run = bpy.data.actions.get("run")
    orig_walk = bpy.data.actions.get("walk")

    # 1. Idle_Gun (two-handed low-ready combat hold).
    def pose_idle(a, t, _f):
        breath = math.sin(t * 2.0 * math.pi)
        apply_combat_stance_lower_body(a, crouch_m=0.04, yaw_deg=18.0, breath=breath)
        chest = a.matrix_world @ a.pose.bones["Spine01"].head
        r_hand = chest + Vector((-0.14, -0.23, 0.02 + breath * 0.008))
        rifle_fwd = Vector((0.26, -0.95, -0.17 + breath * 0.015)).normalized()
        rifle_up = Vector((0.06, -0.15, 0.985)).normalized()
        l_hand = r_hand + rifle_fwd * 0.32 + rifle_up * 0.02
        r_pole = chest + Vector((-0.44, 0.14, -0.24))
        l_pole = chest + Vector((0.36, -0.06, -0.26))
        build_arm_ik_pose(a, r_hand, l_hand, rifle_fwd, rifle_up, r_pole, l_pole)

    act_idle = create_two_handed_action(arm, "Idle_Gun", [0, 10, 20, 30, 40], pose_idle)

    # 2. Idle_Gun_Pointing (braced shouldered two-handed aim).
    def pose_aim(a, t, _f):
        breath = math.sin(t * 2.0 * math.pi)
        apply_combat_stance_lower_body(a, crouch_m=0.09, yaw_deg=24.0, breath=breath * 0.6)
        chest = a.matrix_world @ a.pose.bones["Spine01"].head
        # Stock tucked into right shoulder pocket, sights below eye level, barrel dead straight (-Y).
        r_hand = chest + Vector((-0.15, -0.25, 0.11 + breath * 0.005))
        rifle_fwd = Vector((0.02, -0.998, 0.01 + breath * 0.01)).normalized()
        rifle_up = Vector((0.0, 0.01, 1.0)).normalized()
        l_hand = r_hand + rifle_fwd * 0.33 + rifle_up * 0.02
        r_pole = chest + Vector((-0.46, 0.08, -0.14))
        l_pole = chest + Vector((0.34, -0.14, -0.24))
        build_arm_ik_pose(a, r_hand, l_hand, rifle_fwd, rifle_up, r_pole, l_pole)

    act_aim = create_two_handed_action(arm, "Idle_Gun_Pointing", [0, 8, 16, 24, 32], pose_aim)

    # 3. Idle_Gun_Shoot (shouldered two-handed firing with crisp recoil pulse).
    def pose_shoot(a, t, f):
        if f <= 2:
            kick = f / 2.0
        elif f <= 6:
            kick = 1.0 - (f - 2.0) / 4.0 * 0.65
        else:
            kick = max(0.0, 0.35 * (1.0 - (f - 6.0) / 10.0))
        apply_combat_stance_lower_body(a, crouch_m=0.09, yaw_deg=24.0, breath=-kick * 1.4)
        chest = a.matrix_world @ a.pose.bones["Spine01"].head
        r_hand = chest + Vector((-0.15, -0.25 + kick * 0.042, 0.11 + kick * 0.016))
        rifle_fwd = Vector((0.02, -0.998, 0.015 + kick * 0.08)).normalized()
        rifle_up = Vector((0.0, 0.015 + kick * 0.08, 1.0)).normalized()
        l_hand = r_hand + rifle_fwd * 0.33 + rifle_up * 0.02
        r_pole = chest + Vector((-0.46, 0.10 + kick * 0.04, -0.14))
        l_pole = chest + Vector((0.34, -0.12 + kick * 0.03, -0.24))
        build_arm_ik_pose(a, r_hand, l_hand, rifle_fwd, rifle_up, r_pole, l_pole)

    act_shoot = create_two_handed_action(
        arm, "Idle_Gun_Shoot", [0, 2, 4, 6, 10, 14, 16], pose_shoot
    )

    act_run = build_upper_body_rifle_overlay(arm, orig_run, "Run") if orig_run else None
    act_walk = build_upper_body_rifle_overlay(arm, orig_walk, "Walk") if orig_walk else None
    act_death = retarget_quaternius_death(arm)

    keep_acts = [a for a in [act_idle, act_aim, act_shoot, act_run, act_walk, act_death] if a]
    for a in list(bpy.data.actions):
        if a not in keep_acts:
            bpy.data.actions.remove(a)

    arm.animation_data_create()
    arm.animation_data.action = None
    for tr in list(arm.animation_data.nla_tracks):
        arm.animation_data.nla_tracks.remove(tr)
    for a in keep_acts:
        tr = arm.animation_data.nla_tracks.new()
        tr.name = a.name
        strip = tr.strips.new(a.name, int(a.frame_range[0]), a)
        strip.name = a.name
        tr.mute = False
    arm.animation_data.action = act_idle
    return keep_acts


# ==============================================================================
# Build One Faction Soldier (LOD0 + LOD1)
# ==============================================================================


def build_faction(faction, kit_path, preview_dir=None):
    assert faction in ("us", "ru")
    clear_scene()

    bpy.ops.import_scene.gltf(filepath=str(GRAB3D_GLB))
    for o in list(bpy.context.scene.objects):
        if o.name.startswith("Icosphere"):
            bpy.data.objects.remove(o, do_unlink=True)
    arm = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
    body_ref = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    arm.data.pose_position = "REST"
    bpy.context.view_layer.update()
    grab3d_mat = body_ref.material_slots[0].material if body_ref.material_slots else None

    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(kit_path))
    kit_objs = [o for o in bpy.data.objects if o not in before]
    kit_by_name = {
        (o.parent.name if o.parent else o.name): o
        for o in kit_objs
        if o.type == "MESH"
    }

    tile_specs = [(0, None, "tactical_head")]
    assembled = []

    def add_part(obj, tile_idx, skin_mode, bone_name=None):
        remap_uvs_to_tile(obj.data, tile_idx)
        if skin_mode == "transfer":
            skin_transfer_from_body(obj, body_ref, arm)
        elif skin_mode == "rigid":
            skin_rigid(obj, bone_name, arm)
        assembled.append(obj)

    head_neck = build_clean_tactical_head(arm, faction)
    remap_uvs_to_tile(head_neck.data, 0)
    assembled.append(head_neck)

    # Combat shirt with sleeves aligned to Grab3D shoulder->elbow->wrist axes!
    shirt_src = kit_by_name["shirt1_25"]
    tile_specs.append((1, shirt_src.material_slots[0].material, f"{faction}_shirt"))
    shirt = clone_kit_part(shirt_src, "Kit_Shirt", target_tris=2400)
    fit_part(shirt, (-0.54, -0.17, 0.94), (0.54, 0.17, 1.54))
    fit_shirt_sleeves_to_arms(shirt, arm)
    add_part(shirt, 1, "transfer")

    # Tactical trousers.
    trousers_src = kit_by_name["trousers1_24"]
    tile_specs.append((2, trousers_src.material_slots[0].material, f"{faction}_trousers"))
    trousers = clone_kit_part(trousers_src, "Kit_Trousers", target_tris=2600)
    fit_part(trousers, (-0.255, -0.165, 0.13), (0.255, 0.195, 1.07))
    add_part(trousers, 2, "transfer")

    # Helmet (rigid-weighted to Head).
    if faction == "us":
        helm_src = kit_by_name["helmet1_18"]
        tile_specs.append((3, helm_src.material_slots[0].material, "us_gear"))
        helm = clone_kit_part(helm_src, "Kit_Helmet", target_tris=2000)
        fit_part(helm, (-0.136, -0.178, 1.545), (0.136, 0.142, 1.825))
        add_part(helm, 3, "rigid", "Head")
    else:
        helm_src = kit_by_name["low poly parts1.002_15"]
        tile_specs.append((3, helm_src.material_slots[0].material, "ru_gear"))
        helm = clone_kit_part(helm_src, "Kit_Helmet", target_tris=2000)
        fit_part(helm, (-0.138, -0.178, 1.540), (0.138, 0.145, 1.828))
        add_part(helm, 3, "rigid", "Head")

    # Plate carrier / Body armor + pouches.
    if faction == "us":
        armor_src = kit_by_name["armourset1R_0"]
        tile_specs.append((4, armor_src.material_slots[0].material, "us_gear"))
        armor = clone_kit_part(armor_src, "Kit_PlateCarrier", target_tris=3200)
        fit_part(armor, (-0.215, -0.245, 0.99), (0.215, 0.230, 1.50))
        add_part(armor, 4, "rigid", "Spine01")
    else:
        armor_src = kit_by_name["bodyarmour_lowpoly_1"]
        tile_specs.append((4, armor_src.material_slots[0].material, "ru_gear"))
        armor = clone_kit_part(armor_src, "Kit_BodyArmor", target_tris=1500)
        fit_part(armor, (-0.225, -0.215, 0.99), (0.225, 0.215, 1.51))
        add_part(armor, 4, "rigid", "Spine01")

        pouch_mat = kit_by_name["armourpouches1_low_3"].material_slots[0].material
        tile_specs.append((5, pouch_mat, "ru_gear"))
        pouch_placements = [
            ("armourpouches1_low_3", "RU_MagL", (-0.12, -0.265, 1.04), (-0.03, -0.195, 1.21)),
            ("armourpouches1_low_3", "RU_MagC", (-0.04, -0.270, 1.04), (0.05, -0.200, 1.21)),
            ("armourpouches1_low.001_9", "RU_MagR", (0.05, -0.265, 1.04), (0.13, -0.195, 1.21)),
            ("armourpouches1_low.002_10", "RU_Util", (-0.22, -0.175, 1.04), (-0.13, -0.075, 1.18)),
            ("armourpouches1_low.004_12", "RU_Radio", (0.11, -0.235, 1.22), (0.20, -0.145, 1.52)),
        ]
        for src_nm, pnm, bmin, bmax in pouch_placements:
            pobj = clone_kit_part(kit_by_name[src_nm], pnm, target_tris=400)
            fit_part(pobj, bmin, bmax)
            add_part(pobj, 5, "rigid", "Spine01")

    # Hydration pack on back.
    hyd_src = kit_by_name["hydrationpack1_16"]
    tile_specs.append((6, hyd_src.material_slots[0].material, f"{faction}_gear"))
    hyd = clone_kit_part(hyd_src, "Kit_HydrationPack", target_tris=800)
    fit_part(hyd, (-0.125, 0.165, 1.06), (0.125, 0.285, 1.46), rot_euler=(0.0, 0.0, math.pi))
    add_part(hyd, 6, "rigid", "Spine01")

    # MOLLE battle belt.
    belt_src = kit_by_name["mollebelt1_22"]
    tile_specs.append((7, belt_src.material_slots[0].material, f"{faction}_gear"))
    belt = clone_kit_part(belt_src, "Kit_MolleBelt", target_tris=700)
    fit_part(belt, (-0.235, -0.190, 0.935), (0.235, 0.205, 1.055))
    add_part(belt, 7, "transfer")

    # Boots.
    if faction == "us":
        boot_src = kit_by_name["boot1_20"]
        tile_specs.append((8, boot_src.material_slots[0].material, "us_boot"))
    else:
        boot_src = kit_by_name["low poly parts1_13"]
        tile_specs.append((8, boot_src.material_slots[0].material, "ru_boot"))
    boot_l = clone_kit_part(boot_src, "Kit_BootL", target_tris=750, mirror_x=False)
    fit_part(boot_l, (0.125, -0.185, 0.0), (0.265, 0.125, 0.23))
    add_part(boot_l, 8, "transfer")
    boot_r = clone_kit_part(boot_src, "Kit_BootR", target_tris=750, mirror_x=True)
    fit_part(boot_r, (-0.265, -0.185, 0.0), (-0.125, 0.125, 0.23))
    add_part(boot_r, 8, "transfer")

    # Gloves (curled fingers for natural rifle grip, rigid-weighted to LeftHand/RightHand).
    glove_src = kit_by_name["gloves1_19"]
    tile_specs.append((9, glove_src.material_slots[0].material, f"{faction}_glove"))
    glove_l = clone_kit_part(glove_src, "Kit_GloveL", target_tris=550, mirror_x=False)
    fit_part(glove_l, (0.485, -0.165, 0.875), (0.635, -0.055, 1.035))
    curl_glove_fingers(glove_l, is_right=False)
    add_part(glove_l, 9, "rigid", "LeftHand")
    glove_r = clone_kit_part(glove_src, "Kit_GloveR", target_tris=550, mirror_x=True)
    fit_part(glove_r, (-0.635, -0.165, 0.875), (-0.485, -0.055, 1.035))
    curl_glove_fingers(glove_r, is_right=True)
    add_part(glove_r, 9, "rigid", "RightHand")

    # Knee pads (trimmed flush against trouser knees, zero loose back hoops).
    kp_src = kit_by_name["low poly parts1.001_14"]
    tile_specs.append((10, kp_src.material_slots[0].material, f"{faction}_gear"))
    kp_l = clone_kit_part(kp_src, "Kit_KneePadL", target_tris=350, mirror_x=False)
    trim_kneepad_back_straps(kp_l)
    fit_part(kp_l, (0.112, -0.118, 0.455), (0.212, -0.055, 0.555))
    add_part(kp_l, 10, "rigid", "LeftLeg")
    kp_r = clone_kit_part(kp_src, "Kit_KneePadR", target_tris=350, mirror_x=True)
    trim_kneepad_back_straps(kp_r)
    fit_part(kp_r, (-0.212, -0.118, 0.455), (-0.112, -0.055, 0.555))
    add_part(kp_r, 10, "rigid", "RightLeg")

    atlas_mat = build_atlas_material(f"Soldier_{faction.upper()}_Atlas", tile_specs, faction)

    bpy.data.objects.remove(body_ref, do_unlink=True)
    for o in kit_objs:
        if o.name in bpy.data.objects:
            bpy.data.objects.remove(o, do_unlink=True)

    for o in assembled:
        o.data.materials.clear()
        o.data.materials.append(atlas_mat)

    bpy.ops.object.select_all(action="DESELECT")
    for o in assembled:
        o.select_set(True)
    bpy.context.view_layer.objects.active = assembled[0]
    bpy.ops.object.join()
    soldier_mesh = bpy.context.view_layer.objects.active
    soldier_mesh.name = f"Soldier_{faction.upper()}"
    soldier_mesh.data.name = f"Soldier_{faction.upper()}_Mesh"
    soldier_mesh.data.validate(verbose=False)

    arm_mods = [m for m in soldier_mesh.modifiers if m.type == "ARMATURE"]
    for m in arm_mods[1:]:
        soldier_mesh.modifiers.remove(m)
    if not arm_mods:
        m = soldier_mesh.modifiers.new(name="Armature", type="ARMATURE")
        m.object = arm
    else:
        arm_mods[0].object = arm

    for mat in list(bpy.data.materials):
        if mat != atlas_mat and mat.users == 0:
            bpy.data.materials.remove(mat)
    for img in list(bpy.data.images):
        if img.users == 0:
            bpy.data.images.remove(img)

    arm.data.pose_position = "POSE"
    bpy.context.view_layer.update()
    keep_acts = setup_animations(arm)

    hq_tris = count_tris(soldier_mesh)
    assert hq_tris <= 20000, f"{faction} HQ tris {hq_tris} exceeds 20,000 budget!"

    copyright_text = (
        "Kitbashed for Aegis Protocol from Grab3D Rigged Soldier (CC0 1.0), "
        "Military_Character_Kit_Textured by britdawgmasterfunk (Sketchfab, CC BY 4.0), "
        "and Quaternius SWAT Death animation (CC0 1.0)."
    )

    def export_glb(mesh_obj, out_path):
        bpy.ops.object.select_all(action="DESELECT")
        arm.select_set(True)
        mesh_obj.select_set(True)
        bpy.context.view_layer.objects.active = arm
        bpy.ops.export_scene.gltf(
            filepath=str(out_path),
            export_format="GLB",
            use_selection=True,
            export_animations=True,
            export_nla_strips=True,
            export_skins=True,
            export_materials="EXPORT",
            export_image_format="JPEG",
            export_image_quality=86,
            export_texcoords=True,
            export_normals=True,
            export_yup=True,
            export_copyright=copyright_text,
        )

    hq_path = INFANTRY_DIR / f"soldier_{faction}_hq.glb"
    export_glb(soldier_mesh, hq_path)

    if preview_dir is not None:
        render_pose_previews(arm, soldier_mesh, keep_acts, faction, Path(preview_dir))

    lod_mesh = soldier_mesh.copy()
    lod_mesh.data = soldier_mesh.data.copy()
    lod_mesh.name = f"Soldier_{faction.upper()}_LOD1"
    lod_mesh.data.name = f"Soldier_{faction.upper()}_LOD1_Mesh"
    bpy.context.collection.objects.link(lod_mesh)
    lod_mesh.parent = arm
    lod_mesh.matrix_parent_inverse = Matrix.Identity(4)

    bpy.ops.object.select_all(action="DESELECT")
    lod_mesh.select_set(True)
    bpy.context.view_layer.objects.active = lod_mesh
    dec = lod_mesh.modifiers.new(name="LodDecimate", type="DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = min(0.95, 5200.0 / max(float(hq_tris), 1.0))
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_move_to_index(modifier=dec.name, index=0)
    bpy.ops.object.modifier_apply(modifier=dec.name)
    lod_mesh.data.validate(verbose=False)

    lod_tris = count_tris(lod_mesh)
    assert lod_tris <= 6000, f"{faction} LOD1 tris {lod_tris} exceeds 6,000 budget!"
    lod_path = INFANTRY_DIR / f"soldier_{faction}_lod1.glb"
    export_glb(lod_mesh, lod_path)

    print(
        f"OK soldier_{faction} | HQ={hq_tris} tris ({hq_path.stat().st_size // 1024} KB) "
        f"| LOD1={lod_tris} tris ({lod_path.stat().st_size // 1024} KB) "
        f"| anims={[a.name for a in keep_acts]}"
    )


def render_pose_previews(arm, soldier_mesh, acts, faction, out_dir):
    out_dir.mkdir(parents=True, exist_ok=True)
    before_names = set(bpy.data.objects.keys())
    bpy.ops.import_scene.gltf(filepath=str(RIFLE_GLB))
    new_names = [n for n in bpy.data.objects.keys() if n not in before_names]
    rifle_meshes = [bpy.data.objects[n] for n in new_names if bpy.data.objects[n].type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for m in rifle_meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = rifle_meshes[0]
    if len(rifle_meshes) > 1:
        bpy.ops.object.join()
    rifle = bpy.context.view_layer.objects.active
    rifle.parent = None
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for n in new_names:
        if n in bpy.data.objects and bpy.data.objects[n] != rifle:
            bpy.data.objects.remove(bpy.data.objects[n], do_unlink=True)

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.lens = 55
    cam = bpy.data.objects.new("PreviewCam", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    bpy.context.scene.camera = cam

    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.rotation_euler = (math.radians(48), math.radians(15), math.radians(-30))
    sun.data.energy = 3.8
    bpy.context.scene.collection.objects.link(sun)

    fill = bpy.data.objects.new("Fill", bpy.data.lights.new("Fill", "SUN"))
    fill.rotation_euler = (math.radians(65), math.radians(-20), math.radians(140))
    fill.data.energy = 1.4
    bpy.context.scene.collection.objects.link(fill)

    w = bpy.data.worlds.new("PreviewWorld")
    w.color = (0.45, 0.42, 0.36)
    bpy.context.scene.world = w

    s = bpy.context.scene
    s.render.engine = "BLENDER_EEVEE"
    s.render.resolution_x = 960
    s.render.resolution_y = 960

    def aim_cam(pos, target):
        cam.location = Vector(pos)
        direction = Vector(target) - cam.location
        cam.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()

    def sync_rifle_to_right_hand():
        bpy.context.view_layer.update()
        pb = arm.pose.bones["RightHand"]
        hand_pos = arm.matrix_world @ pb.head
        hand_rot = (
            arm.matrix_world.to_3x3().normalized() @ pb.matrix.to_3x3().normalized()
        ).to_4x4()
        # Match SquadAnimator._build_weapon_holder for Grab3D RightHand:
        # scale 0.84, pistol grip seated right inside RightHand palm (offset +0.06 bone +X = -0.06 up, -0.08 bone +Y = back).
        sc = 0.84
        prop_basis = Matrix(
            (
                (0.0, 0.0, -sc, 0.06),
                (sc, 0.0, 0.0, -0.09),
                (0.0, sc, 0.0, 0.0),
                (0.0, 0.0, 0.0, 1.0),
            )
        )
        rifle.matrix_world = Matrix.Translation(hand_pos) @ hand_rot @ prop_basis

    act_map = {a.name: a for a in acts}
    shots = [
        ("idle_front", "Idle_Gun", 0, (-1.05, -2.25, 1.15), (0.0, 0.0, 0.92)),
        ("aim_side", "Idle_Gun_Pointing", 0, (-2.15, -1.15, 1.25), (0.0, -0.15, 1.02)),
        ("shoot", "Idle_Gun_Shoot", 2, (-1.60, -1.90, 1.20), (0.0, -0.15, 1.02)),
        ("run", "Run", 4, (-1.75, -1.95, 1.15), (0.0, 0.0, 0.90)),
        ("death", "Death", 24, (-1.80, -1.90, 1.55), (0.0, 0.25, 0.20)),
    ]
    for tr in arm.animation_data.nla_tracks:
        tr.mute = True
    for label, aname, frame, cpos, ctgt in shots:
        act = act_map.get(aname)
        if act is None:
            continue
        arm.animation_data.action = act
        bpy.context.scene.frame_set(frame)
        sync_rifle_to_right_hand()
        aim_cam(cpos, ctgt)
        s.render.filepath = str(out_dir / f"preview_{faction}_{label}.png")
        bpy.ops.render.render(write_still=True)

    for tr in arm.animation_data.nla_tracks:
        tr.mute = False
    arm.animation_data.action = act_map.get("Idle_Gun")
    for o in [rifle, cam, sun, fill]:
        bpy.data.objects.remove(o, do_unlink=True)


def _strip_tile0_faces(obj):
    """Removes old tile-0 (sphere head/gaiter/goggles) faces from an existing kitbashed soldier."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    uv_layer = bm.loops.layers.uv.active
    drop_faces = []
    for f in bm.faces:
        u = sum(loop[uv_layer].uv[0] for loop in f.loops) / len(f.loops)
        v = sum(loop[uv_layer].uv[1] for loop in f.loops) / len(f.loops)
        col = min(3, max(0, int(u * 4.0)))
        row = min(3, max(0, int(v * 4.0)))
        if row * 4 + col == 0:
            drop_faces.append(f)
    if drop_faces:
        bmesh.ops.delete(bm, geom=drop_faces, context="FACES")
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def _make_gear_material(name, alb_arr, orm_arr, nrm_arr):
    """Packs upgraded 2K albedo/ORM/normal arrays into a glTF-exportable Blender Principled material."""
    size = alb_arr.shape[0]

    def mk(img_name, arr, cs):
        img = bpy.data.images.new(img_name, width=size, height=size, alpha=False)
        img.colorspace_settings.name = cs
        img.pixels.foreach_set(np.clip(arr, 0.0, 1.0).astype(np.float32).ravel())
        img.pack()
        return img

    alb_img = mk(f"{name}_albedo", alb_arr, "sRGB")
    orm_img = mk(f"{name}_orm", orm_arr, "Non-Color")
    nrm_img = mk(f"{name}_normal", nrm_arr, "Non-Color")

    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    t_alb = nt.nodes.new("ShaderNodeTexImage")
    t_alb.image = alb_img
    nt.links.new(t_alb.outputs["Color"], bsdf.inputs["Base Color"])

    t_orm = nt.nodes.new("ShaderNodeTexImage")
    t_orm.image = orm_img
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(t_orm.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])

    t_nrm = nt.nodes.new("ShaderNodeTexImage")
    t_nrm.image = nrm_img
    nmap = nt.nodes.new("ShaderNodeNormalMap")
    nmap.inputs["Strength"].default_value = 0.90
    nt.links.new(t_nrm.outputs["Color"], nmap.inputs["Color"])
    nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def upgrade_faction_from_existing(faction, existing_dir, mh_src, preview_dir=None):
    """Upgrades an existing kitbashed soldier GLB with MakeHuman CC0 head/eyes/eyebrows,
    5 asymmetric facial shape keys, upgraded combat-shirt/gear atlas, and simplified LOD1."""
    assert faction in ("us", "ru")
    clear_scene()

    src_glb = Path(existing_dir) / f"soldier_{faction}_hq.glb"
    bpy.ops.import_scene.gltf(filepath=str(src_glb))
    arm = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
    body_obj = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    arm.data.pose_position = "REST"
    bpy.context.view_layer.update()

    # Extract existing 2K gear atlas images before replacing the material.
    orig_mat = body_obj.material_slots[0].material if body_obj.material_slots else None
    alb_img, orm_img, nrm_img = get_material_images(orig_mat)
    alb_arr = image_to_rgba_tile(alb_img, ATLAS_SIZE, (0.4, 0.4, 0.35, 1.0))
    orm_arr = image_to_rgba_tile(orm_img, ATLAS_SIZE, (1.0, 0.85, 0.0, 1.0))
    nrm_arr = image_to_rgba_tile(nrm_img, ATLAS_SIZE, (0.5, 0.5, 1.0, 1.0))

    alb_arr, orm_arr, nrm_arr = head_builder.enhance_gear_atlas_images(
        alb_arr, orm_arr, nrm_arr, faction, INFANTRY_TEX_DIR / f"soldier_face_albedo_{faction}.jpg"
    )
    gear_mat = _make_gear_material(f"Soldier_{faction.upper()}_Gear", alb_arr, orm_arr, nrm_arr)

    # Strip old tile-0 UV-sphere head, add refined neck collar + ballistic goggles.
    _strip_tile0_faces(body_obj)
    collar_goggles = head_builder.build_tactical_collar_and_goggles(arm, faction)
    remap_uvs_to_tile(collar_goggles.data, 0)

    for o in (body_obj, collar_goggles):
        o.data.materials.clear()
        o.data.materials.append(gear_mat)

    bpy.ops.object.select_all(action="DESELECT")
    body_obj.select_set(True)
    collar_goggles.select_set(True)
    bpy.context.view_layer.objects.active = body_obj
    bpy.ops.object.join()
    body_obj = bpy.context.view_layer.objects.active
    body_obj.name = f"Soldier_{faction.upper()}_Body"
    body_obj.data.name = f"Soldier_{faction.upper()}_Body_Mesh"
    body_obj.data.validate(verbose=False)
    head_builder.bake_body_vertex_attributes(body_obj, arm)

    # Build MakeHuman CC0 Hero Head + High-Poly Eyes + Eyebrows + simplified LOD1 head.
    head_obj, eyes_obj, brows_obj, lod_head = head_builder.build_makehuman_head_assembly(
        arm, faction, Path(mh_src), INFANTRY_TEX_DIR
    )

    arm.data.pose_position = "POSE"
    bpy.context.view_layer.update()

    # Keep all 6 animations active on NLA tracks.
    keep_acts = [a for a in bpy.data.actions if a.name in ("Idle_Gun", "Idle_Gun_Pointing", "Idle_Gun_Shoot", "Run", "Walk", "Death")]
    arm.animation_data_create()
    arm.animation_data.action = None
    for tr in list(arm.animation_data.nla_tracks):
        arm.animation_data.nla_tracks.remove(tr)
    for a in keep_acts:
        tr = arm.animation_data.nla_tracks.new()
        tr.name = a.name
        strip = tr.strips.new(a.name, int(a.frame_range[0]), a)
        strip.name = a.name
        tr.mute = False
    idle_act = next((a for a in keep_acts if a.name == "Idle_Gun"), None)
    if idle_act:
        arm.animation_data.action = idle_act

    body_tris = count_tris(body_obj)
    head_tris = count_tris(head_obj) + count_tris(eyes_obj) + count_tris(brows_obj)
    hq_tris = body_tris + head_tris
    assert 6000 <= head_tris <= 10000, f"{faction} head+face tris {head_tris} out of [6000, 10000]!"
    assert hq_tris <= 25000, f"{faction} HQ tris {hq_tris} exceeds 25,000 budget!"

    copyright_text = (
        "Kitbashed for Aegis Protocol from Grab3D Rigged Soldier (CC0 1.0), "
        "MakeHuman / MPFB2 hm08 base head, targets, high-poly eyes, eyebrows and Mindfront/MakeHuman "
        "male skins (CC0 1.0), Military_Character_Kit_Textured by britdawgmasterfunk "
        "(Sketchfab, CC BY 4.0), and Quaternius SWAT Death animation (CC0 1.0)."
    )

    def export_glb(mesh_objs, out_path):
        bpy.ops.object.select_all(action="DESELECT")
        arm.select_set(True)
        for mo in mesh_objs:
            mo.select_set(True)
        bpy.context.view_layer.objects.active = arm
        bpy.ops.export_scene.gltf(
            filepath=str(out_path),
            export_format="GLB",
            use_selection=True,
            export_animations=True,
            export_nla_strips=True,
            export_skins=True,
            export_morph=True,
            export_morph_normal=True,
            export_attributes=True,
            export_vertex_color="ACTIVE",
            export_materials="EXPORT",
            export_image_format="JPEG",
            export_image_quality=88,
            export_texcoords=True,
            export_normals=True,
            export_yup=True,
            export_copyright=copyright_text,
        )

    hq_path = INFANTRY_DIR / f"soldier_{faction}_hq.glb"
    export_glb([body_obj, head_obj, eyes_obj, brows_obj], hq_path)

    if preview_dir is not None:
        _render_head_sanity_preview(arm, [body_obj, head_obj, eyes_obj, brows_obj], faction, Path(preview_dir))

    # --- Build single-mesh LOD1 (<= 6k tris) with simplified MakeHuman head mapped into tile 0 ---
    lod_body = body_obj.copy()
    lod_body.data = body_obj.data.copy()
    lod_body.name = f"Soldier_{faction.upper()}_LOD1"
    bpy.context.collection.objects.link(lod_body)
    lod_body.parent = arm
    lod_body.matrix_parent_inverse = Matrix.Identity(4)

    bpy.ops.object.select_all(action="DESELECT")
    lod_body.select_set(True)
    bpy.context.view_layer.objects.active = lod_body
    dec = lod_body.modifiers.new(name="LodDecimate", type="DECIMATE")
    dec.decimate_type = "COLLAPSE"
    dec.ratio = min(0.95, 4500.0 / max(float(body_tris), 1.0))
    dec.use_collapse_triangulate = True
    bpy.ops.object.modifier_move_to_index(modifier=dec.name, index=0)
    bpy.ops.object.modifier_apply(modifier=dec.name)

    # Remap simplified LOD1 head UVs into tile 0 face area (u in [0..0.25], v in [0..0.175]).
    uv_h = lod_head.data.uv_layers.active
    pad = ATLAS_PAD / float(ATLAS_SIZE)
    u_span = (1.0 / ATLAS_GRID) - 2.0 * pad
    v_span = (0.70 / ATLAS_GRID) - 2.0 * pad
    for d in uv_h.data:
        d.uv[0] = pad + max(0.0, min(1.0, d.uv[0])) * u_span
        d.uv[1] = pad + max(0.0, min(1.0, d.uv[1])) * v_span

    # Build lightweight 1K combined atlas for LOD1 (cheap distant material, zero SSS).
    alb_1k = head_builder.resize_bilinear(alb_arr, 1024, 1024)
    orm_1k = head_builder.resize_bilinear(orm_arr, 1024, 1024)
    nrm_1k = head_builder.resize_bilinear(nrm_arr, 1024, 1024)
    lod1_mat = _make_gear_material(f"Soldier_{faction.upper()}_LOD1_Atlas", alb_1k, orm_1k, nrm_1k)

    for o in (lod_body, lod_head):
        o.data.materials.clear()
        o.data.materials.append(lod1_mat)

    bpy.ops.object.select_all(action="DESELECT")
    lod_body.select_set(True)
    lod_head.select_set(True)
    bpy.context.view_layer.objects.active = lod_body
    bpy.ops.object.join()
    lod_mesh = bpy.context.view_layer.objects.active
    lod_mesh.name = f"Soldier_{faction.upper()}_LOD1"
    lod_mesh.data.name = f"Soldier_{faction.upper()}_LOD1_Mesh"
    lod_mesh.data.validate(verbose=False)

    lod_tris = count_tris(lod_mesh)
    assert lod_tris <= 6000, f"{faction} LOD1 tris {lod_tris} exceeds 6,000 budget!"
    lod_path = INFANTRY_DIR / f"soldier_{faction}_lod1.glb"
    export_glb([lod_mesh], lod_path)

    print(
        f"OK soldier_{faction} | HQ={hq_tris} tris (body={body_tris}, head+eyes+brows={head_tris}) "
        f"({hq_path.stat().st_size // 1024} KB) | LOD1={lod_tris} tris ({lod_path.stat().st_size // 1024} KB)"
    )


def build_from_grab3d_hd(grab3d_hd_glb, mh_src, anim_src_dir, only=("us", "ru"), preview_dir=None):
    """Builds upgraded US & Russia soldier LOD0 + LOD1 GLBs by Cycles-baking Grab3D's 800k-tri / 4K
    CC0 soldier onto clean LOD0 body (~14k tris) + LOD1 (~4.9k tris) + MakeHuman CC0 anatomical
    head/eyes/eyebrows (~8.7k tris, 5 asymmetric shape keys), rigged to Grab3D's 24-bone Armature
    with all 6 two-handed rifle animations preserved."""
    grab3d_hd_glb = Path(grab3d_hd_glb)
    mh_src = Path(mh_src)
    anim_src_dir = Path(anim_src_dir)

    # 1. Bake shared 2K face textures (Grab3D 800k-tri face -> MakeHuman UV + Mindfront normal/spec).
    head_builder.build_shared_infantry_textures(mh_src, grab3d_hd_glb, INFANTRY_TEX_DIR)

    # 2. Decimate & Cycles-bake Grab3D 800k-tri HD body (LOD0 ~14.2k) and full LOD1 (~4.95k) once!
    body_lo, (b_alb, b_orm, b_nrm), lod1_lo, (l_alb, l_orm, l_nrm) = (
        head_builder.build_baked_grab3d_body_and_lod1(grab3d_hd_glb)
    )
    # Save intermediate baked geometry to a temp .blend so both US and RU reuse the exact bake!
    tmp_blend = INFANTRY_TEX_DIR / "_tmp_grab3d_baked.blend"
    for o in list(bpy.data.objects):
        if o not in (body_lo, lod1_lo):
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.ops.wm.save_as_mainfile(filepath=str(tmp_blend))

    # Detect skin pixels on LOD1 baked albedo so faction retint preserves the LOD1 soldier's face skin!
    lr, lg, lb = l_alb[:, :, 0], l_alb[:, :, 1], l_alb[:, :, 2]
    lod1_skin_mask = (lr > lg + 0.030) & (lr > lb + 0.045) & (lr > 0.18)

    for faction in only:
        clear_scene()
        # Import Grab3D 24-bone Armature + 6 two-handed animations from existing kitbashed soldier.
        bpy.ops.import_scene.gltf(filepath=str(anim_src_dir / f"soldier_{faction}_hq.glb"))
        arm = next(o for o in bpy.context.scene.objects if o.type == "ARMATURE")
        old_meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
        for o in old_meshes:
            bpy.data.objects.remove(o, do_unlink=True)
        arm.data.pose_position = "REST"
        bpy.context.view_layer.update()

        # Import Grab3D base mesh + its Armature in REST pose as 1:1 metre-aligned weight-transfer source!
        before_g = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=str(GRAB3D_GLB))
        new_g = [o for o in bpy.data.objects if o not in before_g]
        weight_ref = next(o for o in new_g if o.type == "MESH")
        for o in new_g:
            if o.type == "ARMATURE":
                o.data.pose_position = "REST"
        bpy.context.view_layer.update()

        # Append baked Grab3D HD body & LOD1 meshes from temp .blend and bake their world transform to identity.
        with bpy.data.libraries.load(str(tmp_blend), link=False) as (data_from, data_to):
            data_to.objects = ["Grab3D_Body_LOD0", "Grab3D_Full_LOD1"]
        body_obj = bpy.data.objects["Grab3D_Body_LOD0"]
        lod1_obj = bpy.data.objects["Grab3D_Full_LOD1"]
        bpy.context.collection.objects.link(body_obj)
        bpy.context.collection.objects.link(lod1_obj)

        for mo in (body_obj, lod1_obj):
            mo.data.transform(mo.matrix_world)
            mo.matrix_world = Matrix.Identity(4)
            mo.data.update()

        body_obj.name = f"Soldier_{faction.upper()}_Body"
        body_obj.data.name = f"Soldier_{faction.upper()}_Body_Mesh"
        lod1_obj.name = f"Soldier_{faction.upper()}_LOD1"
        lod1_obj.data.name = f"Soldier_{faction.upper()}_LOD1_Mesh"

        # Verify 1:1 world-space overlap between baked HD body and Grab3D rigged weight source.
        w_mn, w_mx = world_bbox(weight_ref)
        b_mn, b_mx = world_bbox(body_obj)
        assert abs(w_mx.z - b_mx.z) < 0.05, f"Weight ref z={w_mx.z:.3f} vs body z={b_mx.z:.3f}"

        # Bake COLOR_0 (AO, height, cloth mask) in world space BEFORE skin_transfer moves to arm local!
        head_builder.bake_body_vertex_attributes(body_obj)
        skin_transfer_from_body(body_obj, weight_ref, arm)
        skin_transfer_from_body(lod1_obj, weight_ref, arm)
        # Ensure helmet/chinstrap vertices above z=1.56 are 100% rigid on Head so helmet tracks face exactly!
        inv_arm = arm.matrix_world.inverted()
        for mo in (body_obj, lod1_obj):
            vg_h = mo.vertex_groups.get("Head") or mo.vertex_groups.new(name="Head")
            for v in mo.data.vertices:
                wz = (arm.matrix_world @ v.co).z
                if wz >= 1.565:
                    for vg in mo.vertex_groups:
                        vg.remove([v.index])
                    vg_h.add([v.index], 1.0, "REPLACE")
        for o in new_g:
            if o.name in bpy.data.objects:
                bpy.data.objects.remove(o, do_unlink=True)

        # Build faction-retinted 2K LOD0 gear material & 1K LOD1 material.
        fac_b_alb = head_builder._retint_grab3d_body_for_faction(b_alb, faction)
        fac_l_alb = head_builder._retint_grab3d_body_for_faction(l_alb, faction, lod1_skin_mask)
        gear_mat = _make_gear_material(f"Soldier_{faction.upper()}_Gear", fac_b_alb, b_orm, b_nrm)
        lod1_mat = _make_gear_material(f"Soldier_{faction.upper()}_LOD1_Atlas", fac_l_alb, l_orm, l_nrm)

        body_obj.data.materials.clear()
        body_obj.data.materials.append(gear_mat)
        lod1_obj.data.materials.clear()
        lod1_obj.data.materials.append(lod1_mat)

        # Build MakeHuman CC0 Hero Head + High-Poly Eyes + Eyebrows (5 asymmetric shape keys, value=0).
        head_obj, eyes_obj, brows_obj = head_builder.build_makehuman_head_assembly(
            arm, faction, mh_src, INFANTRY_TEX_DIR
        )

        # Keep all 6 animations cleanly on NLA tracks.
        keep_acts = [
            a
            for a in bpy.data.actions
            if a.name in ("Idle_Gun", "Idle_Gun_Pointing", "Idle_Gun_Shoot", "Run", "Walk", "Death")
        ]
        arm.animation_data_create()
        arm.animation_data.action = None
        for tr in list(arm.animation_data.nla_tracks):
            arm.animation_data.nla_tracks.remove(tr)
        for a in keep_acts:
            tr = arm.animation_data.nla_tracks.new()
            tr.name = a.name
            strip = tr.strips.new(a.name, int(a.frame_range[0]), a)
            strip.name = a.name
            tr.mute = False
        idle_act = next((a for a in keep_acts if a.name == "Idle_Gun"), None)
        if idle_act:
            arm.animation_data.action = idle_act

        # Export in POSE mode so Blender evaluates all 6 NLA animation tracks (bind pose comes from edit_bones).
        arm.data.pose_position = "POSE"
        bpy.context.view_layer.update()

        body_tris = count_tris(body_obj)
        head_tris = count_tris(head_obj) + count_tris(eyes_obj) + count_tris(brows_obj)
        hq_tris = body_tris + head_tris
        lod_tris = count_tris(lod1_obj)
        assert 6000 <= head_tris <= 10000, f"{faction} head+face tris {head_tris} out of [6000, 10000]!"
        assert hq_tris <= 25000, f"{faction} HQ tris {hq_tris} exceeds 25,000 budget!"
        assert lod_tris <= 6000, f"{faction} LOD1 tris {lod_tris} exceeds 6,000 budget!"

        copyright_text = (
            "Created for Aegis Protocol from Grab3D High-Detail & Rigged Soldier (CC0 1.0, grab3d.com), "
            "MakeHuman / MPFB2 hm08 base head, morph/asymmetry targets, high-poly eyes, eyebrows and "
            "Mindfront/MakeHuman male skins (CC0 1.0), and Quaternius SWAT Death animation (CC0 1.0)."
        )

        def export_glb(mesh_objs, out_path):
            bpy.ops.object.select_all(action="DESELECT")
            arm.select_set(True)
            for mo in mesh_objs:
                mo.select_set(True)
            bpy.context.view_layer.objects.active = arm
            bpy.ops.export_scene.gltf(
                filepath=str(out_path),
                export_format="GLB",
                use_selection=True,
                export_animations=True,
                export_nla_strips=True,
                export_skins=True,
                export_morph=True,
                export_morph_normal=True,
                export_attributes=True,
                export_vertex_color="ACTIVE",
                export_materials="EXPORT",
                export_image_format="JPEG",
                export_image_quality=88,
                export_texcoords=True,
                export_normals=True,
                export_yup=True,
                export_copyright=copyright_text,
            )

        hq_path = INFANTRY_DIR / f"soldier_{faction}_hq.glb"
        export_glb([body_obj, head_obj, eyes_obj, brows_obj], hq_path)

        if preview_dir is not None:
            lod1_obj.hide_render = True
            _render_head_sanity_preview(arm, [body_obj, head_obj, eyes_obj, brows_obj], faction, Path(preview_dir))
            lod1_obj.hide_render = False

        lod_path = INFANTRY_DIR / f"soldier_{faction}_lod1.glb"
        export_glb([lod1_obj], lod_path)

        print(
            f"OK soldier_{faction} | HQ={hq_tris} tris (body={body_tris}, head+eyes+brows={head_tris}) "
            f"({hq_path.stat().st_size // 1024} KB) | LOD1={lod_tris} tris ({lod_path.stat().st_size // 1024} KB)"
        )

    if tmp_blend.exists():
        tmp_blend.unlink()


def _render_head_sanity_preview(arm, meshes, faction, out_dir):
    """Renders quick Eevee close-up portrait of the head/helmet/eyes fit for visual verification."""
    out_dir.mkdir(parents=True, exist_ok=True)
    cam_data = bpy.data.cameras.new("HeadCam")
    cam_data.lens = 75
    cam = bpy.data.objects.new("HeadCam", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    bpy.context.scene.camera = cam

    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.rotation_euler = (math.radians(66), math.radians(12), math.radians(-22))
    sun.data.energy = 3.2
    bpy.context.scene.collection.objects.link(sun)

    fill = bpy.data.objects.new("Fill", bpy.data.lights.new("Fill", "SUN"))
    fill.rotation_euler = (math.radians(72), math.radians(-18), math.radians(150))
    fill.data.energy = 1.6
    bpy.context.scene.collection.objects.link(fill)

    w = bpy.data.worlds.new("HeadWorld")
    w.color = (0.48, 0.45, 0.40)
    bpy.context.scene.world = w

    s = bpy.context.scene
    s.render.engine = "BLENDER_EEVEE"
    s.render.resolution_x = 800
    s.render.resolution_y = 800

    arm.data.pose_position = "REST"
    bpy.context.view_layer.update()

    for label, pos in [("front", (0.10, -0.78, 1.63)), ("side34", (-0.40, -0.68, 1.63))]:
        cam.location = Vector(pos)
        cam.rotation_euler = (Vector((0.0, -0.04, 1.62)) - cam.location).to_track_quat("-Z", "Y").to_euler()
        s.render.filepath = str(out_dir / f"blender_head_{faction}_{label}.png")
        bpy.ops.render.render(write_still=True)

    for o in [cam, sun, fill]:
        bpy.data.objects.remove(o, do_unlink=True)


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    kit_path = None
    from_existing = None
    mh_src = None
    grab3d_hd = None
    only = ["us", "ru"]
    preview_dir = None
    i = 0
    while i < len(argv):
        if argv[i] == "--kit" and i + 1 < len(argv):
            kit_path = Path(argv[i + 1])
            i += 2
        elif argv[i] == "--from-existing" and i + 1 < len(argv):
            from_existing = Path(argv[i + 1])
            i += 2
        elif argv[i] == "--mh-src" and i + 1 < len(argv):
            mh_src = Path(argv[i + 1])
            i += 2
        elif argv[i] == "--grab3d-hd" and i + 1 < len(argv):
            grab3d_hd = Path(argv[i + 1])
            i += 2
        elif argv[i] == "--only" and i + 1 < len(argv):
            only = argv[i + 1].split(",")
            i += 2
        elif argv[i] == "--preview" and i + 1 < len(argv):
            preview_dir = argv[i + 1]
            i += 2
        else:
            i += 1

    if grab3d_hd is not None:
        if mh_src is None or from_existing is None:
            raise SystemExit("ERROR: pass --grab3d-hd <hd.glb> --mh-src <dir> --from-existing <anim_dir>")
        build_from_grab3d_hd(grab3d_hd, mh_src, from_existing, only, preview_dir)
        return

    if from_existing is not None:
        if mh_src is None or not mh_src.exists():
            raise SystemExit("ERROR: pass --mh-src /path/to/makehuman_cc0_src")
        clear_scene()
        head_builder.build_shared_infantry_textures(mh_src, grab3d_hd, INFANTRY_TEX_DIR)
        for faction in only:
            upgrade_faction_from_existing(faction, from_existing, mh_src, preview_dir)
        return

    if kit_path is None or not kit_path.exists():
        raise SystemExit("ERROR: pass --grab3d-hd <hd.glb> --mh-src <dir> --from-existing <dir>")

    for faction in only:
        build_faction(faction, kit_path, preview_dir)


if __name__ == "__main__":
    main()
