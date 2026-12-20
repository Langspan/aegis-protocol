"""Generates 3 game-ready Eastern-European conifer GLBs using Poly Haven CC0 textures.

Source textures (Poly Haven, CC0 1.0):
  - pine_tree_01 bark (Rob Tuytel / Rico Cilliers)
  - fir_sapling_medium needle twigs (Rob Tuytel / Rico Cilliers)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/build_conifers.py
"""
import math
import os
import random
from pathlib import Path
import bpy
import bmesh
import numpy as np
from mathutils import Euler, Matrix, Vector

ROOT = Path(__file__).resolve().parents[2]
STAGE = Path("/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/ph_trees")
OUT_MODELS = ROOT / "assets/models/props"
OUT_TEX = ROOT / "assets/textures/props"
OUT_MODELS.mkdir(parents=True, exist_ok=True)
OUT_TEX.mkdir(parents=True, exist_ok=True)


def build_needle_atlas() -> tuple[Path, Path]:
    """Extracts the 2 largest fir needle sprigs into a lush RGBA bough card texture."""
    diff_src = STAGE / "fir_sapling_medium/textures/fir_sapling_medium_twigs_diff_1k.jpg"
    norm_src = STAGE / "fir_sapling_medium/textures/fir_sapling_medium_twigs_nor_gl_1k.jpg"
    img_d = bpy.data.images.load(str(diff_src))
    img_n = bpy.data.images.load(str(norm_src))
    w, h = img_d.size[0], img_d.size[1]
    d_arr = np.array(img_d.pixels[:], dtype=np.float32).reshape((h, w, 4))
    n_arr = np.array(img_n.pixels[:], dtype=np.float32).reshape((h, w, 4))

    # Build a 512x512 lush composite conifer bough card by overlapping rotated crops
    # of the real Poly Haven fir sprigs (in Blender image coordinates y=0 is bottom).
    out_sz = 512
    # Crop main large fir sprig (center-lower in display -> y in [0.18..0.62], x in [0.28..0.66])
    y0, y1 = int(h * 0.20), int(h * 0.62)
    x0, x1 = int(w * 0.28), int(w * 0.66)
    sprig_d = d_arr[y0:y1, x0:x1].copy()
    sprig_n = n_arr[y0:y1, x0:x1].copy()

    # Second sprig (lower-right in display -> y in [0.14..0.58], x in [0.60..0.98])
    y20, y21 = int(h * 0.14), int(h * 0.57)
    x20, x21 = int(w * 0.61), int(w * 0.97)
    sprig2_d = d_arr[y20:y21, x20:x21].copy()
    sprig2_n = n_arr[y20:y21, x20:x21].copy()

    def make_alpha(rgb: np.ndarray) -> np.ndarray:
        mx = np.max(rgb[:, :, :3], axis=2)
        a = np.clip((mx - 0.045) / 0.065, 0.0, 1.0)
        return a

    def resize_nn_bilinear(arr: np.ndarray, th: int, tw: int) -> np.ndarray:
        sh, sw, c = arr.shape
        ys = np.linspace(0, sh - 1, th)
        xs = np.linspace(0, sw - 1, tw)
        y0i = np.floor(ys).astype(np.int32)
        x0i = np.floor(xs).astype(np.int32)
        y1i = np.minimum(y0i + 1, sh - 1)
        x1i = np.minimum(x0i + 1, sw - 1)
        fy = (ys - y0i)[:, None, None]
        fx = (xs - x0i)[None, :, None]
        top = arr[y0i][:, x0i] * (1.0 - fx) + arr[y0i][:, x1i] * fx
        bot = arr[y1i][:, x0i] * (1.0 - fx) + arr[y1i][:, x1i] * fx
        return top * (1.0 - fy) + bot * fy

    canvas_d = np.zeros((out_sz, out_sz, 4), dtype=np.float32)
    canvas_n = np.zeros((out_sz, out_sz, 4), dtype=np.float32)
    canvas_n[:, :, 0] = 0.5
    canvas_n[:, :, 1] = 0.5
    canvas_n[:, :, 2] = 1.0
    canvas_n[:, :, 3] = 1.0

    # Stamp multiple slightly shifted/flipped sprigs to build a dense, organic conifer bough fan
    stamps = [
        (sprig_d, sprig_n, 0.50, 0.52, 0.88, False, 0.82),
        (sprig2_d, sprig2_n, 0.30, 0.44, 0.72, False, 0.76),
        (sprig2_d, sprig2_n, 0.70, 0.44, 0.72, True, 0.76),
        (sprig_d, sprig_n, 0.50, 0.36, 0.78, True, 0.70),
        (sprig_d, sprig_n, 0.36, 0.62, 0.62, False, 0.88),
        (sprig_d, sprig_n, 0.64, 0.62, 0.62, True, 0.88),
    ]
    for sd, sn, cx, cy, scale, flip_x, shade in stamps:
        sh, sw = int(out_sz * scale), int(out_sz * scale * 0.92)
        rd = resize_nn_bilinear(sd, sh, sw)
        rn = resize_nn_bilinear(sn, sh, sw)
        if flip_x:
            rd = rd[:, ::-1, :]
            rn = rn[:, ::-1, :]
            rn[:, :, 0] = 1.0 - rn[:, :, 0]
        alpha = make_alpha(rd)
        # Grounded dark conifer green grading
        rgb = rd[:, :, :3].copy()
        luma = rgb[:, :, 0:1] * 0.299 + rgb[:, :, 1:2] * 0.587 + rgb[:, :, 2:3] * 0.114
        rgb = luma * 0.28 + rgb * 0.72
        rgb[:, :, 0] *= 0.68 * shade
        rgb[:, :, 1] *= 0.76 * shade
        rgb[:, :, 2] *= 0.66 * shade

        oy = int(cy * out_sz - sh * 0.5)
        ox = int(cx * out_sz - sw * 0.5)
        sy0, sy1 = max(0, oy), min(out_sz, oy + sh)
        sx0, sx1 = max(0, ox), min(out_sz, ox + sw)
        ty0, ty1 = sy0 - oy, sy1 - oy
        tx0, tx1 = sx0 - ox, sx1 - ox
        if sy1 <= sy0 or sx1 <= sx0:
            continue
        a_sub = alpha[ty0:ty1, tx0:tx1, None]
        # Alpha over composite
        dst_rgb = canvas_d[sy0:sy1, sx0:sx1, :3]
        dst_a = canvas_d[sy0:sy1, sx0:sx1, 3:4]
        out_a = a_sub + dst_a * (1.0 - a_sub)
        safe_a = np.maximum(out_a, 1e-5)
        canvas_d[sy0:sy1, sx0:sx1, :3] = (rgb[ty0:ty1, tx0:tx1] * a_sub + dst_rgb * dst_a * (1.0 - a_sub)) / safe_a
        canvas_d[sy0:sy1, sx0:sx1, 3:4] = out_a
        canvas_n[sy0:sy1, sx0:sx1, :3] = rn[ty0:ty1, tx0:tx1, :3] * a_sub + canvas_n[sy0:sy1, sx0:sx1, :3] * (1.0 - a_sub)

    # Dilate RGB into transparent pixels to prevent black mipmap fringes
    fg = canvas_d[:, :, 3] > 0.15
    avg_col = np.mean(canvas_d[fg, :3], axis=0) if np.any(fg) else np.array([0.08, 0.14, 0.06])
    bg = canvas_d[:, :, 3] <= 0.15
    canvas_d[bg, :3] = avg_col * 0.85

    alb_path = OUT_TEX / "conifer_needles_albedo.png"
    nrm_path = OUT_TEX / "conifer_needles_normal.png"

    out_d = bpy.data.images.new("NeedleAlbedo", width=out_sz, height=out_sz, alpha=True)
    out_d.pixels.foreach_set(canvas_d.ravel())
    out_d.filepath_raw = str(alb_path)
    out_d.file_format = "PNG"
    out_d.save()

    out_n = bpy.data.images.new("NeedleNormal", width=out_sz, height=out_sz, alpha=False)
    out_n.pixels.foreach_set(canvas_n.ravel())
    out_n.filepath_raw = str(nrm_path)
    out_n.file_format = "PNG"
    out_n.save()

    # Copy bark albedo & normal into assets/textures/props/ at 512px for compact GLBs
    bark_d = bpy.data.images.load(str(STAGE / "pine_tree_01/textures/pine_tree_01_bark_diff_1k.jpg"))
    bark_d.scale(512, 512)
    bark_alb = OUT_TEX / "conifer_bark_albedo.jpg"
    bark_d.filepath_raw = str(bark_alb)
    bark_d.file_format = "JPEG"
    bark_d.save()

    bark_n = bpy.data.images.load(str(STAGE / "pine_tree_01/textures/pine_tree_01_bark_nor_gl_1k.jpg"))
    bark_n.scale(512, 512)
    bark_nrm = OUT_TEX / "conifer_bark_normal.jpg"
    bark_n.filepath_raw = str(bark_nrm)
    bark_n.file_format = "JPEG"
    bark_n.save()

    return alb_path, nrm_path


def make_materials(needle_alb: Path, needle_nrm: Path) -> tuple[bpy.types.Material, bpy.types.Material]:
    bark_mat = bpy.data.materials.new("ConiferBark")
    bark_mat.use_nodes = True
    nt = bark_mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = 0.92
    bsdf.inputs["Metallic"].default_value = 0.0
    tex_d = nt.nodes.new("ShaderNodeTexImage")
    tex_d.image = bpy.data.images.load(str(OUT_TEX / "conifer_bark_albedo.jpg"))
    nt.links.new(tex_d.outputs["Color"], bsdf.inputs["Base Color"])
    tex_n = nt.nodes.new("ShaderNodeTexImage")
    tex_n.image = bpy.data.images.load(str(OUT_TEX / "conifer_bark_normal.jpg"))
    tex_n.image.colorspace_settings.name = "Non-Color"
    nrm = nt.nodes.new("ShaderNodeNormalMap")
    nrm.inputs["Strength"].default_value = 0.85
    nt.links.new(tex_n.outputs["Color"], nrm.inputs["Color"])
    nt.links.new(nrm.outputs["Normal"], bsdf.inputs["Normal"])

    fol_mat = bpy.data.materials.new("ConiferNeedles")
    fol_mat.use_nodes = True
    fol_mat.use_backface_culling = False
    fol_mat.blend_method = "CLIP"
    nt2 = fol_mat.node_tree
    bsdf2 = nt2.nodes["Principled BSDF"]
    bsdf2.inputs["Roughness"].default_value = 0.88
    bsdf2.inputs["Metallic"].default_value = 0.0
    if "Specular IOR Level" in bsdf2.inputs:
        bsdf2.inputs["Specular IOR Level"].default_value = 0.16
    tex_fd = nt2.nodes.new("ShaderNodeTexImage")
    tex_fd.image = bpy.data.images.load(str(needle_alb))
    nt2.links.new(tex_fd.outputs["Color"], bsdf2.inputs["Base Color"])
    nt2.links.new(tex_fd.outputs["Alpha"], bsdf2.inputs["Alpha"])
    tex_fn = nt2.nodes.new("ShaderNodeTexImage")
    tex_fn.image = bpy.data.images.load(str(needle_nrm))
    tex_fn.image.colorspace_settings.name = "Non-Color"
    nrm2 = nt2.nodes.new("ShaderNodeNormalMap")
    nrm2.inputs["Strength"].default_value = 0.7
    nt2.links.new(tex_fn.outputs["Color"], nrm2.inputs["Color"])
    nt2.links.new(nrm2.outputs["Normal"], bsdf2.inputs["Normal"])
    return bark_mat, fol_mat


def build_conifer(
    name: str,
    seed: int,
    height: float,
    canopy_r: float,
    start_frac: float,
    tiers: int,
    bark_mat: bpy.types.Material,
    fol_mat: bpy.types.Material,
) -> Path:
    rng = random.Random(seed)
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()

    # 1. Trunk with subtle bend and root flare
    bm_t = bmesh.new()
    segs = 7
    rings = 8
    prev_ring = None
    uv_t = bm_t.loops.layers.uv.new("UVMap")
    lean_x = rng.uniform(-0.12, 0.12)
    lean_y = rng.uniform(-0.12, 0.12)
    for r_i in range(rings + 1):
        u = r_i / rings
        z = u * height * 0.94
        rad = canopy_r * 0.095 * ((1.0 - u * 0.88) ** 1.15)
        if r_i == 0:
            rad *= 1.45
        cx = lean_x * (u ** 1.5)
        cy = lean_y * (u ** 1.5)
        ring = []
        for s_i in range(segs):
            ang = 2.0 * math.pi * s_i / segs
            jit = rng.uniform(0.92, 1.08)
            v = bm_t.verts.new((cx + math.cos(ang) * rad * jit, cy + math.sin(ang) * rad * jit, z))
            ring.append(v)
        if prev_ring is not None:
            for s_i in range(segs):
                sn = (s_i + 1) % segs
                f = bm_t.faces.new((prev_ring[s_i], prev_ring[sn], ring[sn], ring[s_i]))
                for loop, (uu, vv) in zip(
                    f.loops, [(s_i / segs, (r_i - 1) * 0.5), ((s_i + 1) / segs, (r_i - 1) * 0.5),
                              ((s_i + 1) / segs, r_i * 0.5), (s_i / segs, r_i * 0.5)]
                ):
                    loop[uv_t].uv = (uu, vv)
        prev_ring = ring
    tip = bm_t.verts.new((lean_x, lean_y, height * 0.98))
    for s_i in range(segs):
        sn = (s_i + 1) % segs
        bm_t.faces.new((prev_ring[s_i], prev_ring[sn], tip))

    trunk_mesh = bpy.data.meshes.new(name + "_Trunk")
    bm_t.to_mesh(trunk_mesh)
    bm_t.free()
    trunk_mesh.materials.append(bark_mat)
    trunk_obj = bpy.data.objects.new(name + "_Trunk", trunk_mesh)
    bpy.context.collection.objects.link(trunk_obj)

    # 2. Layered drooping bough needle cards (crossed curved quads)
    bm_f = bmesh.new()
    uv_f = bm_f.loops.layers.uv.new("UVMap")

    def add_bough_card(origin: Vector, length: float, width: float, yaw: float, droop: float, roll: float):
        # Slightly arched 2x1 card so it catches light nicely from both side & top views
        hw = width * 0.5
        mid_z = 0.08 * length
        tip_z = -droop * length
        pts = [
            Vector((0.0, -hw * 0.55, 0.0)),
            Vector((0.0, hw * 0.55, 0.0)),
            Vector((length * 0.52, -hw, mid_z)),
            Vector((length * 0.52, hw, mid_z)),
            Vector((length, -hw * 0.42, tip_z)),
            Vector((length, hw * 0.42, tip_z)),
        ]
        rot = Euler((roll, 0.0, yaw), "XYZ").to_matrix()
        verts = [bm_f.verts.new(origin + rot @ p) for p in pts]
        f1 = bm_f.faces.new((verts[0], verts[1], verts[3], verts[2]))
        f2 = bm_f.faces.new((verts[2], verts[3], verts[5], verts[4]))
        for f, v0, v1 in [(f1, 0.05, 0.55), (f2, 0.55, 0.98)]:
            uvs = [(0.08, v0), (0.92, v0), (0.92, v1), (0.08, v1)]
            for loop, uv in zip(f.loops, uvs):
                loop[uv_f].uv = uv

    for t_i in range(tiers):
        frac = t_i / max(tiers - 1, 1)
        z = height * (start_frac + (0.97 - start_frac) * frac)
        u_trunk = z / height
        cx = lean_x * (u_trunk ** 1.5)
        cy = lean_y * (u_trunk ** 1.5)
        # Conical spruce silhouette with slight organic fullness
        profile = (1.0 - frac * 0.86) ** 0.85
        r_tier = canopy_r * profile * rng.uniform(0.90, 1.10)
        boughs = max(4, int(round(8 - frac * 4)))
        base_yaw = rng.uniform(0.0, math.tau)
        for b_i in range(boughs):
            yaw = base_yaw + (b_i / boughs) * math.tau + rng.uniform(-0.22, 0.22)
            blen = r_tier * rng.uniform(0.92, 1.18)
            bw = blen * rng.uniform(0.88, 1.15)
            droop = rng.uniform(0.16, 0.34) * (1.0 - frac * 0.45)
            orig = Vector((cx, cy, z + rng.uniform(-0.12, 0.12)))
            # Horizontal-ish bough card + pitched cross-card for full 3D silhouette from 4 m & 40 m
            add_bough_card(orig, blen, bw, yaw, droop, rng.uniform(-0.22, 0.22))
            add_bough_card(orig + Vector((0, 0, 0.14)), blen * 0.92, bw * 0.78, yaw + 0.14, droop * 0.85, 0.82)

    # Crown spire cards at the very top
    top_o = Vector((lean_x, lean_y, height * 0.88))
    for k in range(3):
        yaw = k * (math.tau / 3.0) + rng.uniform(-0.2, 0.2)
        add_bough_card(top_o, height * 0.16, canopy_r * 0.26, yaw, -0.78, 1.15)

    fol_mesh = bpy.data.meshes.new(name + "_Needles")
    bm_f.to_mesh(fol_mesh)
    bm_f.free()
    fol_mesh.materials.append(fol_mat)
    fol_obj = bpy.data.objects.new(name + "_Needles", fol_mesh)
    bpy.context.collection.objects.link(fol_obj)

    # Join into one clean static mesh for fast MultiMesh instancing
    bpy.ops.object.select_all(action="DESELECT")
    trunk_obj.select_set(True)
    fol_obj.select_set(True)
    bpy.context.view_layer.objects.active = trunk_obj
    bpy.ops.object.join()
    trunk_obj.name = name

    # Smooth normals on trunk, keep card normals crisp
    tris = sum(len(p.vertices) - 2 for p in trunk_obj.data.polygons)
    out_glb = OUT_MODELS / f"{name}.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(out_glb),
        export_format="GLB",
        export_materials="EXPORT",
        export_yup=True,
        use_selection=True,
    )
    bb = [trunk_obj.matrix_world @ Vector(c) for c in trunk_obj.bound_box]
    xs = [v.x for v in bb]
    ys = [v.y for v in bb]
    zs = [v.z for v in bb]
    # Exported Y-up sizes: [X, Z_blender -> Y_gltf, Y_blender -> Z_gltf]
    print(
        f"  built {out_glb.name}: {tris} tris, {out_glb.stat().st_size // 1024} KB, "
        f"size_m=[{max(xs)-min(xs):.2f}, {max(zs)-min(zs):.2f}, {max(ys)-min(ys):.2f}]"
    )
    return out_glb


def main():
    needle_alb, needle_nrm = build_needle_atlas()
    bark_mat, fol_mat = make_materials(needle_alb, needle_nrm)
    # Real-world proportions: ~7.5-9.2 m tall, ~3.0-3.6 m canopy diameter
    build_conifer("conifer_spruce_01", 101, 8.6, 1.65, 0.16, 9, bark_mat, fol_mat)
    build_conifer("conifer_spruce_02", 202, 7.4, 1.48, 0.14, 8, bark_mat, fol_mat)
    build_conifer("conifer_pine_01", 303, 9.2, 1.78, 0.34, 7, bark_mat, fol_mat)


if __name__ == "__main__":
    main()
