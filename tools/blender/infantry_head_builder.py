#!/usr/bin/env python3
"""Grab3D 800k-tri / 4K CC0 + MakeHuman / MPFB2 CC0 infantry head, eyes, eyebrows,
Cycles bake, and body/gear builder for Aegis Protocol.

All input assets are verified CC0 1.0 Universal (Public Domain):
- Grab3D High-Detail Soldier (~800k tris, 4K PBR, https://grab3d.com/models/characters/soldier/)
- Grab3D Rigged Soldier (24-bone cm-scaled Armature, https://grab3d.com/models/characters/soldier/)
- MakeHuman / MPFB2 hm08 base head, facial & asymmetry targets, high-poly eyes, eyebrows,
  and Mindfront / MakeHuman male skins (https://github.com/makehumancommunity/mpfb2)
- Quaternius SWAT Death animation (retargeted onto Grab3D rig)
"""

import gzip
import math
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

HEAD_UV_U0 = 0.630
HEAD_UV_U1 = 1.000
HEAD_UV_V0 = 0.135
HEAD_UV_V1 = 0.835

FACE_TEX_SIZE = 2048
BODY_TEX_SIZE = 2048
LOD1_TEX_SIZE = 1024
MICRO_TEX_SIZE = 512

# Five facial morph shape keys per faction (each includes real MakeHuman CC0 asymmetry targets).
SHAPE_KEY_RECIPES = {
    "us": {
        "Face_BroadJaw": [
            ("head/head-square.target.gz", 0.72),
            ("chin/chin-width-incr.target.gz", 0.68),
            ("chin/chin-bones-incr.target.gz", 0.60),
            ("nose/nose-scale-horiz-incr.target.gz", 0.38),
            ("eyebrows/eyebrows-trans-down.target.gz", 0.32),
            ("asym/asym-jaw-1-r.target.gz", 0.35),
            ("asym/asym-nose-1-l.target.gz", 0.25),
        ],
        "Face_LongGaunt": [
            ("head/head-oval.target.gz", 0.55),
            ("head/head-fat-decr.target.gz", 0.62),
            ("chin/chin-height-incr.target.gz", 0.52),
            ("nose/nose-scale-vert-incr.target.gz", 0.42),
            ("nose/nose-hump-incr.target.gz", 0.52),
            ("cheek/l-cheek-volume-decr.target.gz", 0.55),
            ("cheek/r-cheek-volume-decr.target.gz", 0.55),
            ("asym/asym-cheek-1-l.target.gz", 0.32),
            ("asym/asym-mouth-1-r.target.gz", 0.28),
        ],
        "Face_HeavyBrow": [
            ("forehead/forehead-trans-forward.target.gz", 0.55),
            ("eyebrows/eyebrows-angle-down.target.gz", 0.55),
            ("cheek/l-cheek-bones-incr.target.gz", 0.62),
            ("cheek/r-cheek-bones-incr.target.gz", 0.62),
            ("nose/nose-greek-incr.target.gz", 0.48),
            ("chin/chin-prominent-incr.target.gz", 0.48),
            ("asym/asym-brown-1-l.target.gz", 0.35),
            ("asym/asym-jaw-2-r.target.gz", 0.30),
        ],
        "Face_WeatheredAge": [
            ("head/head-age-incr.target.gz", 0.75),
            ("macrodetails/caucasian-male-old.target.gz", 0.52),
            ("eyes/l-eye-bag-incr.target.gz", 0.55),
            ("eyes/r-eye-bag-incr.target.gz", 0.55),
            ("mouth/mouth-laugh-lines-in.target.gz", 0.55),
            ("nose/nose-point-down.target.gz", 0.42),
            ("asym/asym-cheek-2-r.target.gz", 0.30),
            ("asym/asym-nose-2-l.target.gz", 0.25),
        ],
        "Face_BroadFeatures": [
            ("macrodetails/african-male-young.target.gz", 0.52),
            ("nose/nose-nostrils-width-incr.target.gz", 0.48),
            ("nose/nose-scale-horiz-incr.target.gz", 0.35),
            ("mouth/mouth-lowerlip-volume-incr.target.gz", 0.42),
            ("cheek/l-cheek-bones-incr.target.gz", 0.42),
            ("cheek/r-cheek-bones-incr.target.gz", 0.42),
            ("asym/asym-jaw-3-l.target.gz", 0.30),
            ("asym/asym-ear-1-r.target.gz", 0.25),
        ],
    },
    "ru": {
        "Face_BroadJaw": [
            ("head/head-rectangular.target.gz", 0.70),
            ("chin/chin-width-incr.target.gz", 0.72),
            ("chin/chin-bones-incr.target.gz", 0.65),
            ("cheek/l-cheek-bones-incr.target.gz", 0.55),
            ("cheek/r-cheek-bones-incr.target.gz", 0.55),
            ("asym/asym-jaw-1-l.target.gz", 0.35),
            ("asym/asym-nose-1-r.target.gz", 0.26),
        ],
        "Face_LongGaunt": [
            ("head/head-fat-decr.target.gz", 0.68),
            ("chin/chin-height-incr.target.gz", 0.48),
            ("nose/nose-hump-incr.target.gz", 0.60),
            ("nose/nose-scale-vert-incr.target.gz", 0.40),
            ("cheek/l-cheek-volume-decr.target.gz", 0.60),
            ("cheek/r-cheek-volume-decr.target.gz", 0.60),
            ("asym/asym-cheek-1-r.target.gz", 0.34),
            ("asym/asym-mouth-1-l.target.gz", 0.28),
        ],
        "Face_HeavyBrow": [
            ("forehead/forehead-trans-forward.target.gz", 0.60),
            ("eyebrows/eyebrows-angle-down.target.gz", 0.62),
            ("eyebrows/eyebrows-trans-down.target.gz", 0.38),
            ("nose/nose-scale-depth-incr.target.gz", 0.45),
            ("chin/chin-prominent-incr.target.gz", 0.52),
            ("asym/asym-brown-1-r.target.gz", 0.36),
            ("asym/asym-jaw-2-l.target.gz", 0.30),
        ],
        "Face_WeatheredAge": [
            ("head/head-age-incr.target.gz", 0.80),
            ("macrodetails/caucasian-male-old.target.gz", 0.58),
            ("eyes/l-eye-bag-incr.target.gz", 0.60),
            ("eyes/r-eye-bag-incr.target.gz", 0.60),
            ("mouth/mouth-laugh-lines-in.target.gz", 0.60),
            ("nose/nose-point-down.target.gz", 0.42),
            ("asym/asym-cheek-2-l.target.gz", 0.30),
            ("asym/asym-nose-2-r.target.gz", 0.25),
        ],
        "Face_BroadFeatures": [
            ("macrodetails/asian-male-young.target.gz", 0.45),
            ("head/head-round.target.gz", 0.45),
            ("cheek/l-cheek-bones-incr.target.gz", 0.65),
            ("cheek/r-cheek-bones-incr.target.gz", 0.65),
            ("nose/nose-nostrils-width-incr.target.gz", 0.40),
            ("asym/asym-jaw-3-r.target.gz", 0.30),
            ("asym/asym-ear-1-l.target.gz", 0.25),
        ],
    },
}


def setup_cycles_gpu(samples=16):
    """Configures Cycles on Metal GPU (falling back cleanly to CPU if unavailable)."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.cycles.max_bounces = 2
    scene.cycles.diffuse_bounces = 1
    try:
        prefs = bpy.context.preferences.addons["cycles"].preferences
        prefs.compute_device_type = "METAL"
        prefs.get_devices()
        gpu_ok = False
        for d in prefs.devices:
            if d.type == "METAL":
                d.use = True
                gpu_ok = True
            else:
                d.use = False
        scene.cycles.device = "GPU" if gpu_ok else "CPU"
    except Exception:
        scene.cycles.device = "CPU"


def parse_obj_raw(path: Path):
    """Parses raw OBJ vertex coordinates, UVs, and faces grouped by `g`."""
    verts, uvs, faces = [], [], []
    cur_g = "default"
    for line in path.read_text().splitlines():
        if line.startswith("v "):
            p = line.split()
            verts.append((float(p[1]), float(p[2]), float(p[3])))
        elif line.startswith("vt "):
            p = line.split()
            uvs.append((float(p[1]), float(p[2])))
        elif line.startswith("g "):
            cur_g = line[2:].strip()
        elif line.startswith("f "):
            parts = line.split()[1:]
            fv, fvt = [], []
            for item in parts:
                seg = item.split("/")
                fv.append(int(seg[0]) - 1)
                fvt.append(int(seg[1]) - 1 if len(seg) > 1 and seg[1] else 0)
            faces.append((cur_g, fv, fvt))
    return np.array(verts, dtype=np.float64), np.array(uvs, dtype=np.float64), faces


def load_target_deltas(path: Path, n_verts: int):
    delta = np.zeros((n_verts, 3), dtype=np.float64)
    if not path.exists():
        return delta
    with gzip.open(path, "rt") as f:
        for line in f:
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            p = s.split()
            if len(p) >= 4:
                vi = int(p[0])
                if 0 <= vi < n_verts:
                    delta[vi, 0] += float(p[1])
                    delta[vi, 1] += float(p[2])
                    delta[vi, 2] += float(p[3])
    return delta


def apply_target_recipe(base_verts: np.ndarray, targets_dir: Path, recipe):
    out = base_verts.copy()
    n = len(base_verts)
    for rel, weight in recipe:
        out += load_target_deltas(targets_dir / rel, n) * float(weight)
    return out


def parse_mhclo(path: Path):
    scales = {}
    entries = []
    in_verts = False
    for line in path.read_text().splitlines():
        s = line.strip()
        if not s or s.startswith("#"):
            continue
        if in_verts:
            p = s.split()
            if len(p) == 1:
                entries.append(("exact", int(p[0])))
            elif len(p) >= 9:
                entries.append(
                    (
                        "bary",
                        int(p[0]),
                        int(p[1]),
                        int(p[2]),
                        float(p[3]),
                        float(p[4]),
                        float(p[5]),
                        float(p[6]),
                        float(p[7]),
                        float(p[8]),
                    )
                )
        elif s.startswith("verts "):
            in_verts = True
        elif s.startswith(("x_scale ", "y_scale ", "z_scale ")):
            p = s.split()
            scales[p[0]] = (int(p[1]), int(p[2]), float(p[3]))
    return scales, entries


def project_mhclo(base_verts: np.ndarray, scales, entries):
    sx = sy = sz = 1.0
    if "x_scale" in scales:
        a, b, d = scales["x_scale"]
        sx = abs(base_verts[b, 0] - base_verts[a, 0]) / max(d, 1e-6)
    if "y_scale" in scales:
        a, b, d = scales["y_scale"]
        sy = abs(base_verts[b, 1] - base_verts[a, 1]) / max(d, 1e-6)
    if "z_scale" in scales:
        a, b, d = scales["z_scale"]
        sz = abs(base_verts[b, 2] - base_verts[a, 2]) / max(d, 1e-6)
    out = np.zeros((len(entries), 3), dtype=np.float64)
    for idx, e in enumerate(entries):
        if e[0] == "exact":
            out[idx] = base_verts[e[1]]
        else:
            _, v0, v1, v2, w0, w1, w2, ox, oy, oz = e
            p = w0 * base_verts[v0] + w1 * base_verts[v1] + w2 * base_verts[v2]
            out[idx] = p + np.array([ox * sx, oy * sy, oz * sz], dtype=np.float64)
    return out


def mh_to_grab3d(pts_mh: np.ndarray, scale_m: float, offset_xyz):
    """Proper rotation (+90 deg X, det=+1) from MakeHuman raw OBJ (dm) to Grab3D world (m)."""
    ox, oy, oz = offset_xyz
    out = np.empty_like(pts_mh)
    out[:, 0] = pts_mh[:, 0] * scale_m + ox
    out[:, 1] = -pts_mh[:, 2] * scale_m + oy
    out[:, 2] = pts_mh[:, 1] * scale_m + oz
    return out


def remap_head_uv(u, v):
    un = (u - HEAD_UV_U0) / (HEAD_UV_U1 - HEAD_UV_U0)
    vn = (v - HEAD_UV_V0) / (HEAD_UV_V1 - HEAD_UV_V0)
    return float(max(0.001, min(0.999, un))), float(max(0.001, min(0.999, vn)))


def load_image_rgba(path: Path):
    img = bpy.data.images.load(str(path), check_existing=False)
    w, h = img.size[0], img.size[1]
    buf = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(buf)
    bpy.data.images.remove(img)
    return buf.reshape((h, w, 4))


def blender_image_to_rgba(img):
    w, h = img.size[0], img.size[1]
    buf = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(buf)
    return buf.reshape((h, w, 4))


def save_image_rgba(arr: np.ndarray, path: Path, colorspace="sRGB", fmt="PNG", quality=93):
    path.parent.mkdir(parents=True, exist_ok=True)
    h, w = arr.shape[0], arr.shape[1]
    has_alpha = fmt == "PNG"
    img = bpy.data.images.new(path.stem, width=w, height=h, alpha=has_alpha)
    img.colorspace_settings.name = colorspace
    img.pixels.foreach_set(np.clip(arr, 0.0, 1.0).astype(np.float32).ravel())
    img.filepath_raw = str(path)
    img.file_format = fmt
    if fmt == "JPEG":
        bpy.context.scene.render.image_settings.quality = quality
    img.save()
    bpy.data.images.remove(img)


def crop_and_resize_bilinear(src: np.ndarray, u0: float, u1: float, v0: float, v1: float, size: int):
    sh, sw, _ = src.shape
    us = np.linspace(u0, u1, size, dtype=np.float32) * (sw - 1)
    vs = np.linspace(v0, v1, size, dtype=np.float32) * (sh - 1)
    x0 = np.clip(np.floor(us).astype(np.int32), 0, sw - 2)
    y0 = np.clip(np.floor(vs).astype(np.int32), 0, sh - 2)
    fx = (us - x0)[None, :, None]
    fy = (vs - y0)[:, None, None]
    return (src[np.ix_(y0, x0)] * (1.0 - fx) + src[np.ix_(y0, x0 + 1)] * fx) * (1.0 - fy) + (
        src[np.ix_(y0 + 1, x0)] * (1.0 - fx) + src[np.ix_(y0 + 1, x0 + 1)] * fx
    ) * fy


def resize_bilinear(src: np.ndarray, out_w: int, out_h: int):
    sh, sw, _ = src.shape
    us = np.linspace(0.0, sw - 1.0, out_w, dtype=np.float32)
    vs = np.linspace(0.0, sh - 1.0, out_h, dtype=np.float32)
    x0 = np.clip(np.floor(us).astype(np.int32), 0, sw - 2)
    y0 = np.clip(np.floor(vs).astype(np.int32), 0, sh - 2)
    fx = (us - x0)[None, :, None]
    fy = (vs - y0)[:, None, None]
    return (src[np.ix_(y0, x0)] * (1.0 - fx) + src[np.ix_(y0, x0 + 1)] * fx) * (1.0 - fy) + (
        src[np.ix_(y0 + 1, x0)] * (1.0 - fx) + src[np.ix_(y0 + 1, x0 + 1)] * fx
    ) * fy


def rasterize_head_attributes(head_tris_uv, head_tris_attr, size: int):
    k = head_tris_attr.shape[2]
    out = np.zeros((size, size, k), dtype=np.float32)
    cov = np.zeros((size, size), dtype=np.bool_)
    px_uv = head_tris_uv * (size - 1)
    for ti in range(len(head_tris_uv)):
        p0, p1, p2 = px_uv[ti]
        x0 = max(0, int(math.floor(min(p0[0], p1[0], p2[0]))))
        x1 = min(size - 1, int(math.ceil(max(p0[0], p1[0], p2[0]))))
        y0 = max(0, int(math.floor(min(p0[1], p1[1], p2[1]))))
        y1 = min(size - 1, int(math.ceil(max(p0[1], p1[1], p2[1]))))
        if x1 < x0 or y1 < y0:
            continue
        denom = (p1[1] - p2[1]) * (p0[0] - p2[0]) + (p2[0] - p1[0]) * (p0[1] - p2[1])
        if abs(denom) < 1e-8:
            continue
        xs = np.arange(x0, x1 + 1, dtype=np.float32)[None, :]
        ys = np.arange(y0, y1 + 1, dtype=np.float32)[:, None]
        w0 = ((p1[1] - p2[1]) * (xs - p2[0]) + (p2[0] - p1[0]) * (ys - p2[1])) / denom
        w1 = ((p2[1] - p0[1]) * (xs - p2[0]) + (p0[0] - p2[0]) * (ys - p2[1])) / denom
        w2 = 1.0 - w0 - w1
        mask = (w0 >= -0.02) & (w1 >= -0.02) & (w2 >= -0.02)
        if not np.any(mask):
            continue
        a0, a1, a2 = head_tris_attr[ti]
        vals = (
            w0[:, :, None] * a0[None, None, :]
            + w1[:, :, None] * a1[None, None, :]
            + w2[:, :, None] * a2[None, None, :]
        )
        out[y0 : y1 + 1, x0 : x1 + 1][mask] = vals[mask]
        cov[y0 : y1 + 1, x0 : x1 + 1] |= mask

    for _ in range(12):
        missing = ~cov
        if not np.any(missing):
            break
        acc = np.zeros_like(out)
        cnt = np.zeros((size, size), dtype=np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
            sy = slice(max(0, dy), size + min(0, dy))
            sx = slice(max(0, dx), size + min(0, dx))
            ty = slice(max(0, -dy), size + min(0, -dy))
            tx = slice(max(0, -dx), size + min(0, -dx))
            c = cov[sy, sx]
            acc[ty, tx] += np.where(c[:, :, None], out[sy, sx], 0.0)
            cnt[ty, tx] += c.astype(np.float32)
        fill = missing & (cnt > 0.0)
        if not np.any(fill):
            break
        out[fill] = acc[fill] / cnt[fill, None]
        cov[fill] = True
    return out


def generate_pore_normal_map(size: int) -> np.ndarray:
    rng = np.random.default_rng(20261219)
    u = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    v = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    uu, vv = np.meshgrid(u, v)
    height = np.zeros((size, size), dtype=np.float32)
    n_pores = 480
    px = rng.random(n_pores).astype(np.float32)
    py = rng.random(n_pores).astype(np.float32)
    pr = rng.uniform(0.008, 0.017, size=n_pores).astype(np.float32)
    pd = rng.uniform(0.45, 1.0, size=n_pores).astype(np.float32)
    for i in range(n_pores):
        dx = np.minimum(np.abs(uu - px[i]), 1.0 - np.abs(uu - px[i]))
        dy = np.minimum(np.abs(vv - py[i]), 1.0 - np.abs(vv - py[i]))
        r2 = (dx * dx + dy * dy) / (pr[i] * pr[i])
        height -= pd[i] * np.exp(-r2 * 2.2) * 0.65
        height += pd[i] * np.exp(-((np.sqrt(r2 + 1e-6) - 1.05) ** 2) * 5.0) * 0.14
    for freq_x, freq_y, amp, phase in [
        (14, 9, 0.09, 0.4),
        (11, -15, 0.08, 1.7),
        (23, 17, 0.05, 2.9),
        (19, -24, 0.05, 0.8),
        (37, 29, 0.03, 1.2),
    ]:
        height += amp * np.sin(2.0 * np.pi * (freq_x * uu + freq_y * vv) + phase)
    gx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 4.2
    gy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 4.2
    nx, ny, nz = -gx, -gy, np.ones_like(gx)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    nrm = np.ones((size, size, 4), dtype=np.float32)
    nrm[:, :, 0] = np.clip(nx * inv_len * 0.5 + 0.5, 0.0, 1.0)
    nrm[:, :, 1] = np.clip(ny * inv_len * 0.5 + 0.5, 0.0, 1.0)
    nrm[:, :, 2] = np.clip(nz * inv_len * 0.5 + 0.5, 0.0, 1.0)
    return nrm


def generate_fabric_weave_normal_map(size: int) -> np.ndarray:
    u = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    v = np.linspace(0.0, 1.0, size, endpoint=False, dtype=np.float32)
    uu, vv = np.meshgrid(u, v)
    warp = np.sin(2.0 * np.pi * uu * 64.0)
    weft = np.sin(2.0 * np.pi * vv * 64.0)
    twill = np.sin(2.0 * np.pi * (uu * 48.0 + vv * 48.0)) * 0.35
    rip_x = np.exp(-((np.sin(np.pi * uu * 8.0)) ** 2) * 32.0) * 0.55
    rip_y = np.exp(-((np.sin(np.pi * vv * 8.0)) ** 2) * 32.0) * 0.55
    height = (warp * weft) * 0.32 + twill * 0.18 + rip_x + rip_y
    gx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 2.8
    gy = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) * 2.8
    nx, ny, nz = -gx, -gy, np.ones_like(gx)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz)
    nrm = np.ones((size, size, 4), dtype=np.float32)
    nrm[:, :, 0] = np.clip(nx * inv_len * 0.5 + 0.5, 0.0, 1.0)
    nrm[:, :, 1] = np.clip(ny * inv_len * 0.5 + 0.5, 0.0, 1.0)
    nrm[:, :, 2] = np.clip(nz * inv_len * 0.5 + 0.5, 0.0, 1.0)
    return nrm


def extract_mh_head_topology(mh_src: Path):
    base_obj = mh_src / "mpfb2/src/mpfb/data/3dobjs/base.obj"
    base_verts, base_uvs, all_faces = parse_obj_raw(base_obj)
    head_faces = []
    for g, fv, fvt in all_faces:
        if g != "body":
            continue
        if all(
            base_verts[vi, 1] >= 5.2 and base_uvs[ti, 0] > 0.62 and base_uvs[ti, 1] > 0.14
            for vi, ti in zip(fv, fvt)
        ):
            head_faces.append((fv, fvt))
    used_v = sorted({vi for fv, _ in head_faces for vi in fv})
    old_to_new = {old: new for new, old in enumerate(used_v)}
    return base_verts, base_uvs, head_faces, used_v, old_to_new


def _compute_grab3d_head_fit(base_mh_head: np.ndarray, faction: str):
    """Aligns MakeHuman head 1:1 onto Grab3D HD's face landmarks:
    nose tip=(0, -0.155, 1.616), chin=(0, -0.132, 1.548), eyes=(+-0.031, -0.125, 1.652),
    crown safely tucked under Grab3D HD's helmet (z <= 1.765)."""
    center = np.abs(base_mh_head[:, 0]) < 0.15
    nose_idx = int(np.argmax(np.where(center, base_mh_head[:, 2], -1e9)))
    nose_p = base_mh_head[nose_idx]
    chin_y = float(np.min(np.where(center & (base_mh_head[:, 2] > nose_p[2] - 0.85), base_mh_head[:, 1], 1e9)))

    # Grab3D HD face height from chin (1.548) to nose tip (1.616) = 0.068 m.
    tgt_chin_z = 1.547 if faction == "us" else 1.545
    tgt_nose_z = 1.615 if faction == "us" else 1.613
    tgt_nose_y = -0.154

    scale_m = (tgt_nose_z - tgt_chin_z) / max(float(nose_p[1]) - chin_y, 0.55)
    # Clamp scale to natural human head size (roughly 0.088..0.095 m per dm).
    scale_m = float(max(0.087, min(0.095, scale_m)))
    ox = 0.0
    oy = tgt_nose_y + float(nose_p[2]) * scale_m
    oz = tgt_nose_z - float(nose_p[1]) * scale_m
    return scale_m, (ox, oy, oz)


def _tuck_scalp_under_grab3d_helmet(pts_world: np.ndarray):
    """Keeps upper skull and side temples tucked cleanly inside Grab3D HD's helmet shell."""
    out = pts_world.copy()
    for i in range(len(out)):
        x, y, z = out[i]
        # Above Grab3D helmet brow (z > 1.668) compress skull cleanly under helmet interior.
        if z > 1.668:
            t = min(1.0, (z - 1.668) / 0.055)
            out[i, 0] *= 1.0 - 0.14 * t
            out[i, 1] = (y + 0.030) * (1.0 - 0.14 * t) - 0.030
            out[i, 2] -= 0.018 * t
        if out[i, 2] > 1.745:
            out[i, 2] = 1.745 + (out[i, 2] - 1.745) * 0.15
        # Keep outer ear tips clear of Grab3D helmet side rails / ear rims.
        if abs(x) > 0.072 and 1.56 < z < 1.69 and y > -0.06:
            ex = min(1.0, (abs(x) - 0.072) / 0.018)
            out[i, 0] *= 1.0 - 0.15 * ex
    return out


def _add_seamless_neck_skirt(head_faces_idx, head_uvs_face, base_pts_w, shape_pts_w_dict):
    """Extrudes ONLY the single closed lower-neck boundary loop down into Grab3D's zip collar."""
    edge_count = {}
    edge_uv = {}
    for fi, fv in enumerate(head_faces_idx):
        fuv = head_uvs_face[fi]
        n = len(fv)
        for k in range(n):
            a, b = fv[k], fv[(k + 1) % n]
            key = (min(a, b), max(a, b))
            edge_count[key] = edge_count.get(key, 0) + 1
            edge_uv[(a, b)] = (fuv[k], fuv[(k + 1) % n])

    b_edges = []
    adj = {}
    for fi, fv in enumerate(head_faces_idx):
        n = len(fv)
        for k in range(n):
            a, b = fv[k], fv[(k + 1) % n]
            if edge_count[(min(a, b), max(a, b))] == 1:
                b_edges.append((a, b))
                adj.setdefault(a, []).append((a, b))
                adj.setdefault(b, []).append((a, b))

    seen_v = set()
    loops = []
    for a, b in b_edges:
        if a in seen_v:
            continue
        stack = [a]
        comp_v = set()
        comp_e = []
        while stack:
            u = stack.pop()
            if u in seen_v:
                continue
            seen_v.add(u)
            comp_v.add(u)
            for ea, eb in adj.get(u, []):
                comp_e.append((ea, eb))
                if ea not in seen_v:
                    stack.append(ea)
                if eb not in seen_v:
                    stack.append(eb)
        uniq_e = list(dict.fromkeys(comp_e))
        pts = base_pts_w[list(comp_v)]
        span = float(np.ptp(pts[:, 0]) + np.ptp(pts[:, 1]))
        mean_z = float(np.mean(pts[:, 2]))
        mean_y = float(np.mean(pts[:, 1]))
        if span > 0.15 and mean_z < 1.61 and mean_y > -0.09:
            loops.append((span, uniq_e))

    if not loops:
        return head_faces_idx, head_uvs_face, base_pts_w, shape_pts_w_dict
    loops.sort(key=lambda item: item[0], reverse=True)
    neck_edges = loops[0][1]

    boundary_verts = sorted({v for e in neck_edges for v in e})
    b_pts = base_pts_w[boundary_verts]
    cx = float(np.mean(b_pts[:, 0]))
    cy = float(np.mean(b_pts[:, 1])) + 0.022
    z_bot = 1.465

    new_base = list(base_pts_w)
    new_shapes = {k: list(v) for k, v in shape_pts_w_dict.items()}
    new_faces = list(head_faces_idx)
    new_uvs = list(head_uvs_face)

    prev_map = {v: v for v in boundary_verts}
    prev_t = 0.0
    for t in (0.33, 0.67, 1.0):
        cur_map = {}
        for v in boundary_verts:
            p0 = base_pts_w[v]
            dx = p0[0] - cx
            dy = p0[1] - cy
            rad = math.hypot(dx, dy)
            tgt_rad = 0.045 + 0.002 * t
            sc = (1.0 - t) + t * (tgt_rad / max(rad, 0.02))
            p_new = np.array(
                [cx + dx * sc, cy + dy * sc, p0[2] * (1.0 - t) + z_bot * t], dtype=np.float64
            )
            vi_new = len(new_base)
            new_base.append(p_new)
            for sk_k, sk_arr in shape_pts_w_dict.items():
                delta = (sk_arr[v] - p0) * (1.0 - t)
                new_shapes[sk_k].append(p_new + delta)
            cur_map[v] = vi_new
        dv0 = -0.022 * prev_t
        dv1 = -0.022 * t
        for a, b in neck_edges:
            a0, b0 = prev_map[a], prev_map[b]
            a1, b1 = cur_map[a], cur_map[b]
            new_faces.append([b0, a0, a1, b1])
            uva, uvb = edge_uv[(a, b)]
            uva0 = (uva[0], max(0.01, min(0.99, uva[1] + dv0)))
            uvb0 = (uvb[0], max(0.01, min(0.99, uvb[1] + dv0)))
            uva1 = (uva[0], max(0.01, min(0.99, uva[1] + dv1)))
            uvb1 = (uvb[0], max(0.01, min(0.99, uvb[1] + dv1)))
            new_uvs.append([uvb0, uva0, uva1, uvb1])
        prev_map = cur_map
        prev_t = t

    return (
        new_faces,
        new_uvs,
        np.array(new_base, dtype=np.float64),
        {k: np.array(v, dtype=np.float64) for k, v in new_shapes.items()},
    )


def compute_head_3d_masks(pts_mh: np.ndarray, head_faces, used_v, old_to_new, base_uvs):
    """Computes anatomically aligned per-vertex (AO/cavity, T-zone oiliness, stubble mask, skin mask, front face weight)."""
    n = len(used_v)
    sub = pts_mh[used_v]
    center_mask = np.abs(sub[:, 0]) < 0.12
    nose_idx = int(np.argmax(np.where(center_mask, sub[:, 2], -1e9)))
    nose_p = sub[nose_idx]
    chin_p = sub[int(np.argmin(np.where((np.abs(sub[:, 0]) < 0.15) & (sub[:, 2] > nose_p[2] - 0.65), sub[:, 1], 1e9)))]

    adj = [set() for _ in range(n)]
    v_nrm = np.zeros((n, 3), dtype=np.float64)
    for fv, _ in head_faces:
        idx = [old_to_new[v] for v in fv]
        for k in range(len(idx)):
            adj[idx[k]].add(idx[(k + 1) % len(idx)])
            adj[idx[k]].add(idx[(k - 1) % len(idx)])
        p0, p1, p2 = sub[idx[0]], sub[idx[1]], sub[idx[2]]
        fn = np.cross(p1 - p0, p2 - p0)
        for vi in idx:
            v_nrm[vi] += fn
    v_nrm /= np.maximum(np.linalg.norm(v_nrm, axis=1, keepdims=True), 1e-8)

    ao = np.ones(n, dtype=np.float32)
    for i in range(n):
        nbrs = list(adj[i])
        if nbrs:
            lap = np.mean(sub[nbrs], axis=0) - sub[i]
            conc = float(np.dot(lap, v_nrm[i]))
            ao[i] = np.clip(1.0 - max(0.0, conc) * 14.0, 0.44, 1.0)

    x, y, z = sub[:, 0], sub[:, 1], sub[:, 2]
    eye_y = nose_p[1] + 0.36
    mouth_y = chin_p[1] + (nose_p[1] - chin_p[1]) * 0.46
    for sx in (-0.33, 0.33):
        orbit = np.exp(-(((x - sx) / 0.24) ** 2 + ((y - eye_y) / 0.18) ** 2)) * np.clip((z - 0.85) * 2.5, 0.0, 1.0)
        ao *= 1.0 - orbit * 0.22
    under_nose = np.exp(-((x / 0.22) ** 2 + ((y - (nose_p[1] - 0.14)) / 0.10) ** 2)) * np.clip((z - 1.1) * 2.0, 0.0, 1.0)
    ao *= 1.0 - under_nose * 0.24
    helmet_rim = np.clip((y - (eye_y + 0.32)) / 0.28, 0.0, 1.0)
    ao *= 1.0 - helmet_rim * 0.20
    under_chin = np.clip((chin_p[1] + 0.25 - y) / 0.28, 0.0, 1.0) * np.clip((1.25 - z) / 0.55, 0.0, 1.0)
    ao *= 1.0 - under_chin * 0.18
    ao = np.clip(ao, 0.36, 1.0).astype(np.float32)

    forehead_t = np.exp(-((x / 0.48) ** 2 + ((y - (eye_y + 0.44)) / 0.28) ** 2)) * np.clip((z - 0.95) * 2.5, 0.0, 1.0)
    nose_t = np.exp(-((x / 0.22) ** 2 + ((y - (nose_p[1] + 0.08)) / 0.28) ** 2)) * np.clip((z - 1.15) * 2.5, 0.0, 1.0)
    chin_t = np.exp(-((x / 0.26) ** 2 + ((y - (chin_p[1] + 0.12)) / 0.16) ** 2)) * np.clip((z - 1.05) * 2.5, 0.0, 1.0)
    lips_t = np.exp(-((x / 0.26) ** 2 + ((y - mouth_y) / 0.09) ** 2)) * np.clip((z - 1.15) * 2.5, 0.0, 1.0)
    t_zone = np.clip(np.maximum.reduce([forehead_t * 0.78, nose_t * 0.95, chin_t * 0.65, lips_t * 1.1]), 0.0, 1.0).astype(np.float32)

    jaw_line_y = mouth_y + 0.14 + np.abs(x) * 0.22
    in_lower_face = np.clip((jaw_line_y - y) / 0.24, 0.0, 1.0)
    in_front_jaw = np.clip((z - 0.42) / 0.42, 0.0, 1.0)
    not_far_back_neck = np.clip((y - (chin_p[1] - 0.22)) / 0.28, 0.0, 1.0)
    lip_clear = 1.0 - np.clip(np.exp(-((x / 0.27) ** 2 + ((y - mouth_y) / 0.085) ** 2)) * 1.35, 0.0, 1.0)
    mustache = np.exp(-((x / 0.28) ** 2 + ((y - (mouth_y + 0.12)) / 0.075) ** 2)) * np.clip((z - 1.18) * 3.0, 0.0, 1.0)
    stubble = np.clip(np.maximum(in_lower_face * in_front_jaw * not_far_back_neck, mustache * 0.92) * lip_clear, 0.0, 1.0).astype(np.float32)

    hair_line_y = eye_y + 0.52 - np.clip(np.abs(x) - 0.48, 0.0, 0.6) * 0.85
    scalp_back = np.clip((0.58 - z) / 0.45, 0.0, 1.0) * np.clip((y - (eye_y - 0.35)) / 0.35, 0.0, 1.0)
    scalp_top = np.clip((y - hair_line_y) / 0.24, 0.0, 1.0)
    hair_mask = np.clip(np.maximum(scalp_top, scalp_back), 0.0, 1.0)
    ear_skin = np.clip((np.abs(x) - 0.68) / 0.14, 0.0, 1.0) * np.exp(-(((y - (nose_p[1] + 0.10)) / 0.35) ** 2))
    skin_mask = np.clip(1.0 - hair_mask * (1.0 - ear_skin), 0.0, 1.0).astype(np.float32)

    # Front-face mask where Grab3D 800k-tri face bake is unobstructed by Grab3D's helmet/chinstrap,
    # excluding exact lip, eyelid, and nostril zones so MakeHuman's UV-locked lips/lids have zero ghosting.
    mouth_cut = 1.0 - np.clip(
        np.exp(-((x / 0.34) ** 2 + ((y - (mouth_y - 0.04)) / 0.19) ** 2)) * 1.5, 0.0, 1.0
    )
    eye_cut = np.ones(n, dtype=np.float32)
    for sx in (-0.33, 0.33):
        eye_cut *= 1.0 - np.clip(
            np.exp(-(((x - sx) / 0.25) ** 2 + ((y - eye_y) / 0.17) ** 2)) * 1.5, 0.0, 1.0
        )
    nostril_cut = 1.0 - np.clip(
        np.exp(-((x / 0.19) ** 2 + ((y - (nose_p[1] - 0.08)) / 0.11) ** 2)) * 1.3, 0.0, 1.0
    )
    front_face = (
        np.clip((z - 0.82) / 0.35, 0.0, 1.0)
        * np.clip((eye_y + 0.14 - y) / 0.18, 0.0, 1.0)
        * np.clip((y - (chin_p[1] + 0.10)) / 0.18, 0.0, 1.0)
        * np.clip((0.62 - np.abs(x)) / 0.18, 0.0, 1.0)
        * mouth_cut
        * eye_cut
        * nostril_cut
    ).astype(np.float32)

    tri_uvs, tri_attrs = [], []
    attrs_v = np.stack([ao, t_zone, stubble, skin_mask, front_face], axis=1)
    for fv, fvt in head_faces:
        for k in range(1, len(fv) - 1):
            is_ = [0, k, k + 1]
            tri_uvs.append([remap_head_uv(base_uvs[fvt[j], 0], base_uvs[fvt[j], 1]) for j in is_])
            tri_attrs.append([attrs_v[old_to_new[fv[j]]] for j in is_])
    return np.array(tri_uvs, dtype=np.float32), np.array(tri_attrs, dtype=np.float32)


def _split_grab3d_hd_skin_mask(hd_obj):
    """Returns per-face bool mask identifying Grab3D HD's exposed face/neck skin triangles
    using both 3D position and Grab3D's 4K albedo color (warm skin vs olive/camo helmet/chinstrap)."""
    mat = hd_obj.material_slots[0].material
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    alb_img = bsdf.inputs["Base Color"].links[0].from_node.image
    w, h = alb_img.size[0], alb_img.size[1]
    pix = blender_image_to_rgba(alb_img)

    me = hd_obj.data
    uv_data = me.uv_layers.active.data
    mw = hd_obj.matrix_world
    verts_w = np.array([tuple(mw @ v.co) for v in me.vertices], dtype=np.float64)

    skin_faces = np.zeros(len(me.polygons), dtype=np.bool_)
    for pi, poly in enumerate(me.polygons):
        vs = list(poly.vertices)
        c = verts_w[vs].mean(axis=0)
        # Only consider head/neck region (above collar z=1.50, below helmet brow z=1.675).
        if c[2] < 1.505 or c[2] > 1.678 or abs(c[0]) > 0.095:
            continue
        # Sample 4K albedo at polygon UV center.
        u = sum(uv_data[li].uv[0] for li in poly.loop_indices) / len(poly.loop_indices)
        v = sum(uv_data[li].uv[1] for li in poly.loop_indices) / len(poly.loop_indices)
        px = min(w - 1, max(0, int(u * (w - 1))))
        py = min(h - 1, max(0, int(v * (h - 1))))
        r, g, b = float(pix[py, px, 0]), float(pix[py, px, 1]), float(pix[py, px, 2])
        # Skin/lips/eyes/brows on Grab3D's face vs olive/green camo helmet & chinstrap!
        is_warm_skin = (r > g + 0.030) and (r > b + 0.045) and (r > 0.16)
        is_eye_or_brow = (c[2] > 1.615 and c[2] < 1.668 and c[1] < -0.100 and abs(c[0]) < 0.062)
        if is_warm_skin or is_eye_or_brow:
            skin_faces[pi] = True
    return skin_faces


def _cycles_bake_grab3d_head_to_mh(grab3d_hd_glb: Path, mh_src: Path):
    """Cycles-bakes Grab3D's 800k-tri / 4K CC0 face albedo, tangent normal, and AO onto
    our aligned MakeHuman hm08 2048x2048 face UV layout."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    setup_cycles_gpu(samples=12)

    bpy.ops.import_scene.gltf(filepath=str(grab3d_hd_glb))
    hd_obj = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    skin_mask = _split_grab3d_hd_skin_mask(hd_obj)

    # Create a skin-only high-poly copy so helmet & chinstrap never occlude or project onto the jaw!
    hd_skin = hd_obj.copy()
    hd_skin.data = hd_obj.data.copy()
    hd_skin.name = "Grab3D_HD_SkinOnly"
    bpy.context.collection.objects.link(hd_skin)
    bm = bmesh.new()
    bm.from_mesh(hd_skin.data)
    bm.faces.ensure_lookup_table()
    drop = [bm.faces[i] for i in range(len(bm.faces)) if not skin_mask[i]]
    if drop:
        bmesh.ops.delete(bm, geom=drop, context="FACES")
    bm.to_mesh(hd_skin.data)
    bm.free()
    hd_skin.data.update()
    hd_obj.hide_render = True
    hd_obj.hide_viewport = True

    # Build aligned MakeHuman head target mesh.
    targets_dir = mh_src / "mpfb2/src/mpfb/data/targets"
    base_verts, base_uvs, head_faces, used_v, old_to_new = extract_mh_head_topology(mh_src)
    base_mh = apply_target_recipe(
        base_verts,
        targets_dir,
        [
            ("macrodetails/caucasian-male-young.target.gz", 0.65),
            ("macrodetails/caucasian-male-old.target.gz", 0.22),
            ("head/head-rectangular.target.gz", 0.18),
            ("chin/chin-prominent-incr.target.gz", 0.22),
        ],
    )
    scale_m, offset_xyz = _compute_grab3d_head_fit(base_mh[used_v], "us")
    head_w = _tuck_scalp_under_grab3d_helmet(mh_to_grab3d(base_mh[used_v], scale_m, offset_xyz))
    head_faces_idx = [[old_to_new[v] for v in fv] for fv, _ in head_faces]
    head_uvs_face = [
        [remap_head_uv(base_uvs[ti, 0], base_uvs[ti, 1]) for ti in fvt] for _, fvt in head_faces
    ]
    target_obj = _build_bmesh_with_shape_keys(
        "MH_BakeTarget", "MH_BakeTarget_Mesh", head_faces_idx, head_uvs_face, head_w, {}
    )

    mat = bpy.data.materials.new("BakeTargetMat")
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    tex_node = nt.nodes.new("ShaderNodeTexImage")
    target_obj.data.materials.append(mat)

    def run_bake(bake_type, cs, use_selected=True, pass_filter=None):
        img = bpy.data.images.new(f"bake_{bake_type}", width=FACE_TEX_SIZE, height=FACE_TEX_SIZE, alpha=True)
        img.colorspace_settings.name = cs
        tex_node.image = img
        nt.nodes.active = tex_node
        bpy.ops.object.select_all(action="DESELECT")
        if use_selected:
            hd_skin.select_set(True)
        target_obj.select_set(True)
        bpy.context.view_layer.objects.active = target_obj
        kwargs = {
            "type": bake_type,
            "use_selected_to_active": use_selected,
            "cage_extrusion": 0.028,
            "max_ray_distance": 0.055,
            "margin": 12,
            "use_clear": True,
        }
        if pass_filter is not None:
            kwargs["pass_filter"] = pass_filter
        bpy.ops.object.bake(**kwargs)
        arr = blender_image_to_rgba(img)
        bpy.data.images.remove(img)
        return arr

    # 1. Bake Grab3D 4K face albedo (pure diffuse color, zero lighting!).
    baked_alb = run_bake("DIFFUSE", "sRGB", use_selected=True, pass_filter={"COLOR"})
    # 2. Bake Grab3D 800k-tri tangent-space face normal!
    baked_nrm = run_bake("NORMAL", "Non-Color", use_selected=True)
    # 3. Bake real Cycles raytraced AO with Grab3D's helmet unhidden so helmet brow casts true soft AO!
    hd_skin.hide_render = True
    hd_obj.hide_render = False
    baked_ao = run_bake("AO", "Non-Color", use_selected=False)

    print("  Cycles Metal bake from Grab3D 800k-tri / 4K head complete!")
    return baked_alb, baked_nrm, baked_ao


def build_shared_infantry_textures(mh_src: Path, grab3d_hd_glb: Path, out_dir: Path):
    """Generates all shared CC0 2K face textures (baking Grab3D 800k-tri / 4K head detail into
    our MakeHuman hm08 2K face UV layout), eye/eyebrow maps, and 512px micro-normals."""
    out_dir.mkdir(parents=True, exist_ok=True)
    baked_alb, baked_nrm, baked_ao = _cycles_bake_grab3d_head_to_mh(grab3d_hd_glb, mh_src)

    targets_dir = mh_src / "mpfb2/src/mpfb/data/targets"
    base_verts, base_uvs, head_faces, used_v, old_to_new = extract_mh_head_topology(mh_src)
    male_verts = apply_target_recipe(
        base_verts,
        targets_dir,
        [
            ("macrodetails/caucasian-male-young.target.gz", 0.65),
            ("macrodetails/caucasian-male-old.target.gz", 0.22),
        ],
    )
    tri_uvs, tri_attrs = compute_head_3d_masks(male_verts, head_faces, used_v, old_to_new, base_uvs)
    masks_2k = rasterize_head_attributes(tri_uvs, tri_attrs, FACE_TEX_SIZE)
    geo_ao = masks_2k[:, :, 0]
    tzone_2k = masks_2k[:, :, 1]
    stubble_2k = masks_2k[:, :, 2]
    skin_2k = masks_2k[:, :, 3]
    front_face_2k = masks_2k[:, :, 4]

    # Load MakeHuman CC0 male skins to fill areas occluded by Grab3D's helmet (ears, scalp, temples, neck).
    mid_head = crop_and_resize_bilinear(
        load_image_rgba(mh_src / "assets/skins/middleage_caucasian_male/middleage_lightskinned_male_diffuse.png"),
        HEAD_UV_U0,
        HEAD_UV_U1,
        HEAD_UV_V0,
        HEAD_UV_V1,
        FACE_TEX_SIZE,
    )
    old_head = crop_and_resize_bilinear(
        load_image_rgba(mh_src / "assets/skins/old_caucasian_male/old_lightskinned_male_diffuse.png"),
        HEAD_UV_U0,
        HEAD_UV_U1,
        HEAD_UV_V0,
        HEAD_UV_V1,
        FACE_TEX_SIZE,
    )
    mh_base = mid_head * 0.78 + old_head * 0.22

    # Valid Grab3D skin-hit mask (exclude missed rays or dark eye/brow bleed near eye openings).
    b_r, b_g, b_b = baked_alb[:, :, 0], baked_alb[:, :, 1], baked_alb[:, :, 2]
    valid_hit = (baked_alb[:, :, 3] > 0.5) & (b_r > 0.18) & (b_r > b_g + 0.015)
    # Match MakeHuman peripheral skin mean color smoothly to Grab3D's baked skin tone so zero seam!
    blend_w = np.clip(front_face_2k * valid_hit.astype(np.float32) * 0.82, 0.0, 0.85)
    if np.any(blend_w > 0.4):
        grab_mean = np.mean(baked_alb[blend_w > 0.4, :3], axis=0)
        mh_mean = np.mean(mh_base[blend_w > 0.4, :3], axis=0)
        color_ratio = np.clip(grab_mean / np.maximum(mh_mean, 0.08), 0.72, 1.32)
        mh_matched = np.clip(mh_base[:, :, :3] * color_ratio[None, None, :], 0.0, 1.0)
    else:
        mh_matched = mh_base[:, :, :3]

    u_g = np.linspace(0.0, 1.0, FACE_TEX_SIZE, dtype=np.float32)[None, :]
    v_g = np.linspace(0.0, 1.0, FACE_TEX_SIZE, dtype=np.float32)[:, None]
    mottle = (
        np.sin(u_g * 53.0 + np.cos(v_g * 41.0) * 1.4) * np.cos(v_g * 67.0) * 0.014
        + np.sin(u_g * 131.0 - v_g * 119.0) * 0.008
    ) * skin_2k

    fused_rgb = mh_matched * (1.0 - blend_w[:, :, None]) + baked_alb[:, :, :3] * blend_w[:, :, None]

    # US 2K face albedo: Grab3D baked face + warm sun-weathered tone + buzzcut scalp.
    alb_us = np.ones((FACE_TEX_SIZE, FACE_TEX_SIZE, 4), dtype=np.float32)
    alb_us[:, :, 0] = np.clip(fused_rgb[:, :, 0] * 1.00 + mottle * 1.2 + tzone_2k * 0.022, 0.0, 1.0)
    alb_us[:, :, 1] = np.clip(fused_rgb[:, :, 1] * 0.96 + mottle * 0.8 - tzone_2k * 0.006, 0.0, 1.0)
    alb_us[:, :, 2] = np.clip(fused_rgb[:, :, 2] * 0.93 + mottle * 0.6 - tzone_2k * 0.012, 0.0, 1.0)
    alb_us[:, :, :3] *= (1.0 - (1.0 - skin_2k) * 0.24)[:, :, None]
    save_image_rgba(alb_us, out_dir / "soldier_face_albedo_us.jpg", "sRGB", "JPEG", quality=93)

    # RU 2K face albedo: Grab3D baked face + slightly cooler weathered Eastern-European complexion.
    ru_age = np.clip(old_head[:, :, :3] * (color_ratio[None, None, :] if np.any(blend_w > 0.4) else 1.0), 0.0, 1.0)
    fused_ru = fused_rgb * 0.82 + ru_age * 0.18
    alb_ru = np.ones((FACE_TEX_SIZE, FACE_TEX_SIZE, 4), dtype=np.float32)
    alb_ru[:, :, 0] = np.clip(fused_ru[:, :, 0] * 1.01 + mottle * 1.3 + tzone_2k * 0.028, 0.0, 1.0)
    alb_ru[:, :, 1] = np.clip(fused_ru[:, :, 1] * 0.95 + mottle * 0.7 - tzone_2k * 0.008, 0.0, 1.0)
    alb_ru[:, :, 2] = np.clip(fused_ru[:, :, 2] * 0.95 + mottle * 0.6 - tzone_2k * 0.010, 0.0, 1.0)
    alb_ru[:, :, :3] *= (1.0 - (1.0 - skin_2k) * 0.30)[:, :, None]
    save_image_rgba(alb_ru, out_dir / "soldier_face_albedo_ru.jpg", "sRGB", "JPEG", quality=93)

    # 2. Dedicated 2K Face Normal Map: combines Grab3D 800k-tri baked tangent normal + Mindfront CC0 pore/wrinkle normal!
    nrm_mh = crop_and_resize_bilinear(
        load_image_rgba(mh_src / "assets/skins/mindfront_skin_male_african_middleage/skin_male_african_middleage_NRM.png"),
        HEAD_UV_U0,
        HEAD_UV_U1,
        HEAD_UV_V0,
        HEAD_UV_V1,
        FACE_TEX_SIZE,
    )
    mh_nx = (nrm_mh[:, :, 0] * 2.0 - 1.0) * 1.35
    mh_ny = (nrm_mh[:, :, 1] * 2.0 - 1.0) * 1.35
    # Extract Grab3D high-frequency tangent detail where rays hit cleanly.
    gb_nx = (baked_nrm[:, :, 0] * 2.0 - 1.0) * blend_w * 0.85
    gb_ny = (baked_nrm[:, :, 1] * 2.0 - 1.0) * blend_w * 0.85
    # Add fine follicle relief on stubble region.
    fol_x = np.sin(u_g * 520.0 + v_g * 190.0) * np.cos(v_g * 490.0) * (0.03 + 0.08 * stubble_2k)
    fol_y = np.cos(u_g * 470.0 - v_g * 510.0) * (0.03 + 0.08 * stubble_2k)
    nx = np.clip(mh_nx + gb_nx + fol_x, -0.92, 0.92)
    ny = np.clip(mh_ny + gb_ny + fol_y, -0.92, 0.92)
    nz = np.sqrt(np.maximum(1.0 - nx * nx - ny * ny, 0.08))
    nrm_out = np.ones((FACE_TEX_SIZE, FACE_TEX_SIZE, 4), dtype=np.float32)
    nrm_out[:, :, 0] = np.clip(nx * 0.5 + 0.5, 0.0, 1.0)
    nrm_out[:, :, 1] = np.clip(ny * 0.5 + 0.5, 0.0, 1.0)
    nrm_out[:, :, 2] = np.clip(nz * 0.5 + 0.5, 0.0, 1.0)
    save_image_rgba(nrm_out, out_dir / "soldier_face_normal.png", "Non-Color", "PNG")

    # 3. Dedicated 2K Packed ORM + Masks RGBA:
    #    R = Cycles raytraced + geometric Cavity/AO, G = Roughness (oily T-zone, drier cheeks),
    #    B = Stubble/Beard mask, A = Skin/SSS mask.
    spec_mh = crop_and_resize_bilinear(
        load_image_rgba(mh_src / "assets/skins/mindfront_skin_male_african_middleage/skin_male_african_middleage_SPEC.png"),
        HEAD_UV_U0,
        HEAD_UV_U1,
        HEAD_UV_V0,
        HEAD_UV_V1,
        FACE_TEX_SIZE,
    )[:, :, 0]
    ao_final = np.clip(geo_ao * 0.55 + np.clip(baked_ao[:, :, 0], 0.35, 1.0) * 0.45, 0.36, 1.0)
    spec_delta = (0.52 - spec_mh) * 0.24
    base_rough = 0.61 - tzone_2k * 0.23 + spec_delta
    rough_2k = np.clip(base_rough * skin_2k + 0.86 * (1.0 - skin_2k), 0.26, 0.92)

    rng = np.random.default_rng(7741)
    fol_n = rng.uniform(0.55, 1.0, size=(FACE_TEX_SIZE // 2, FACE_TEX_SIZE // 2)).astype(np.float32)
    fol_2k = np.repeat(np.repeat(fol_n, 2, axis=0), 2, axis=1)
    stubble_tex = np.clip(stubble_2k * (0.45 + 0.55 * fol_2k), 0.0, 1.0)

    orm_mask = np.zeros((FACE_TEX_SIZE, FACE_TEX_SIZE, 4), dtype=np.float32)
    orm_mask[:, :, 0] = ao_final
    orm_mask[:, :, 1] = rough_2k
    orm_mask[:, :, 2] = stubble_tex
    orm_mask[:, :, 3] = skin_2k
    save_image_rgba(orm_mask, out_dir / "soldier_face_orm_mask.png", "Non-Color", "PNG")

    # 4. Seamless 512x512 dermal micro-pore normal + tactical fabric weave normal.
    save_image_rgba(generate_pore_normal_map(MICRO_TEX_SIZE), out_dir / "skin_pore_normal.png", "Non-Color", "PNG")
    save_image_rgba(generate_fabric_weave_normal_map(MICRO_TEX_SIZE), out_dir / "fabric_weave_normal.png", "Non-Color", "PNG")

    # 5. Neutral-bright detailed Eye texture (512x512) & Eyebrow alpha texture (512x256).
    eye_bg = load_image_rgba(mh_src / "assets/eyes/materials/bluegreen_eye.png")
    eye_br = load_image_rgba(mh_src / "assets/eyes/materials/brown_eye.png")
    eye_mix = resize_bilinear(eye_bg * 0.55 + eye_br * 0.45, 512, 512)
    eye_mix[:, :, 3] = 1.0
    save_image_rgba(eye_mix, out_dir / "soldier_eye_albedo.png", "sRGB", "PNG")

    brow_img = load_image_rgba(mh_src / "assets/eyebrows/eyebrow012/eyebrow012.png")
    save_image_rgba(resize_bilinear(brow_img, 512, 512), out_dir / "soldier_eyebrow_alpha.png", "sRGB", "PNG")
    print(f"OK generated shared infantry 2K Grab3D+MakeHuman face & micro textures in {out_dir}")


def _build_bmesh_with_shape_keys(name, mesh_name, faces_idx, uv_per_face, base_pts, shape_pts_dict, mat_indices=None):
    bm = bmesh.new()
    verts = [bm.verts.new(Vector(p)) for p in base_pts]
    bm.verts.ensure_lookup_table()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for fi, fv in enumerate(faces_idx):
        try:
            f = bm.faces.new([verts[i] for i in fv])
        except ValueError:
            continue
        f.smooth = True
        if mat_indices is not None:
            f.material_index = mat_indices[fi]
        for loop, uv in zip(f.loops, uv_per_face[fi]):
            loop[uv_layer].uv = uv

    mesh = bpy.data.meshes.new(mesh_name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()

    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if shape_pts_dict:
        basis = obj.shape_key_add(name="Basis", from_mix=False)
        basis.value = 0.0
        mesh.shape_keys.use_relative = True
        for sk_name, sk_pts in shape_pts_dict.items():
            sk = obj.shape_key_add(name=sk_name, from_mix=False)
            sk.value = 0.0
            for vi, p in enumerate(sk_pts):
                sk.data[vi].co = Vector(p)
    mesh.update()
    return obj


def _make_simple_pbr_mat(name, albedo_path: Path, normal_path: Path = None, rough=0.55, alpha=False):
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.inputs["Roughness"].default_value = rough
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    if albedo_path is not None and albedo_path.exists():
        img = bpy.data.images.load(str(albedo_path), check_existing=True)
        img.colorspace_settings.name = "sRGB"
        img.pack()
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = img
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        if alpha:
            nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
            if hasattr(mat, "surface_render_method"):
                mat.surface_render_method = "BLENDED"
            if hasattr(mat, "blend_method"):
                mat.blend_method = "BLEND"

    if normal_path is not None and normal_path.exists():
        nimg = bpy.data.images.load(str(normal_path), check_existing=True)
        nimg.colorspace_settings.name = "Non-Color"
        nimg.pack()
        ntex = nt.nodes.new("ShaderNodeTexImage")
        ntex.image = nimg
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nmap.inputs["Strength"].default_value = 0.85
        nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
        nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def build_makehuman_head_assembly(arm, faction: str, mh_src: Path, tex_dir: Path):
    """Builds fitted MakeHuman CC0 Hero Head (aligned 1:1 to Grab3D HD helmet/chinstrap/collar),
    High-Poly Eyes (Sclera+Iris & Wet Cornea), Eyebrows, all with 5 asymmetric shape keys (value=0)."""
    targets_dir = mh_src / "mpfb2/src/mpfb/data/targets"
    base_verts, base_uvs, head_faces, used_v, old_to_new = extract_mh_head_topology(mh_src)

    if faction == "us":
        base_recipe = [
            ("macrodetails/caucasian-male-young.target.gz", 0.65),
            ("macrodetails/caucasian-male-old.target.gz", 0.22),
            ("head/head-rectangular.target.gz", 0.18),
            ("chin/chin-prominent-incr.target.gz", 0.20),
            ("eyebrows/eyebrows-angle-down.target.gz", 0.25),
            ("asym/asym-nose-1-l.target.gz", 0.12),
            ("asym/asym-jaw-1-r.target.gz", 0.10),
        ]
    else:
        base_recipe = [
            ("macrodetails/caucasian-male-young.target.gz", 0.58),
            ("macrodetails/caucasian-male-old.target.gz", 0.30),
            ("head/head-square.target.gz", 0.22),
            ("cheek/l-cheek-bones-incr.target.gz", 0.24),
            ("cheek/r-cheek-bones-incr.target.gz", 0.24),
            ("eyebrows/eyebrows-angle-down.target.gz", 0.32),
            ("asym/asym-nose-1-r.target.gz", 0.14),
            ("asym/asym-jaw-1-l.target.gz", 0.12),
        ]

    base_mh = apply_target_recipe(base_verts, targets_dir, base_recipe)
    head_scale, head_offset = _compute_grab3d_head_fit(base_mh[used_v], faction)
    variant_mh = {
        sk_name: apply_target_recipe(base_mh, targets_dir, sk_recipe)
        for sk_name, sk_recipe in SHAPE_KEY_RECIPES[faction].items()
    }

    head_base_w = _tuck_scalp_under_grab3d_helmet(mh_to_grab3d(base_mh[used_v], head_scale, head_offset))
    head_shapes_w = {
        sk_name: _tuck_scalp_under_grab3d_helmet(mh_to_grab3d(vmh[used_v], head_scale, head_offset))
        for sk_name, vmh in variant_mh.items()
    }
    head_faces_idx = [[old_to_new[v] for v in fv] for fv, _ in head_faces]
    head_uvs_face = [
        [remap_head_uv(base_uvs[ti, 0], base_uvs[ti, 1]) for ti in fvt] for _, fvt in head_faces
    ]
    head_faces_idx, head_uvs_face, head_base_w, head_shapes_w = _add_seamless_neck_skirt(
        head_faces_idx, head_uvs_face, head_base_w, head_shapes_w
    )

    inv_arm = np.array(arm.matrix_world.inverted(), dtype=np.float64)

    def to_arm_local(pts_w):
        hom = np.concatenate([pts_w, np.ones((len(pts_w), 1), dtype=np.float64)], axis=1)
        return (hom @ inv_arm.T)[:, :3]

    head_obj = _build_bmesh_with_shape_keys(
        f"Soldier_{faction.upper()}_Head",
        f"Soldier_{faction.upper()}_Head_Mesh",
        head_faces_idx,
        head_uvs_face,
        to_arm_local(head_base_w),
        {k: to_arm_local(v) for k, v in head_shapes_w.items()},
    )
    vg_head = head_obj.vertex_groups.new(name="Head")
    vg_neck = head_obj.vertex_groups.new(name="neck")
    for vi, p in enumerate(head_base_w):
        wz = float(p[2])
        if wz >= 1.565:
            vg_head.add([vi], 1.0, "REPLACE")
        elif wz <= 1.515:
            vg_neck.add([vi], 1.0, "REPLACE")
        else:
            t = (wz - 1.515) / 0.050
            vg_head.add([vi], t, "REPLACE")
            vg_neck.add([vi], 1.0 - t, "REPLACE")
    head_obj.parent = arm
    head_obj.matrix_parent_inverse = Matrix.Identity(4)
    head_obj.modifiers.new(name="Armature", type="ARMATURE").object = arm
    head_obj.data.materials.append(
        _make_simple_pbr_mat(f"Soldier_{faction.upper()}_Skin", tex_dir / f"soldier_face_albedo_{faction}.jpg", None, 0.50)
    )

    # High-poly eyeballs (inner sclera+concave-iris shell; wet clearcoat highlight is in infantry_eye.gdshader).
    _, eye_uvs, eye_faces = parse_obj_raw(mh_src / "assets/eyes/high-poly/high-poly.obj")
    eye_scales, eye_entries = parse_mhclo(mh_src / "assets/eyes/high-poly/high-poly.mhclo")
    eye_base_w = mh_to_grab3d(project_mhclo(base_mh, eye_scales, eye_entries), head_scale, head_offset)
    eye_shapes_w = {
        sk_name: mh_to_grab3d(project_mhclo(vmh, eye_scales, eye_entries), head_scale, head_offset)
        for sk_name, vmh in variant_mh.items()
    }
    # Drop outer transparent cornea dome (u > 0.85, v < 0.16) to save 980 tris + 1 alpha draw call.
    kept_eye = [
        (fv, fvt)
        for _, fv, fvt in eye_faces
        if not all(eye_uvs[ti, 0] > 0.85 and eye_uvs[ti, 1] < 0.16 for ti in fvt)
    ]
    used_ev = sorted({vi for fv, _ in kept_eye for vi in fv})
    ev_map = {old: new for new, old in enumerate(used_ev)}
    eye_faces_idx = [[ev_map[vi] for vi in fv] for fv, _ in kept_eye]
    eye_uvs_face = [[(float(eye_uvs[ti, 0]), float(eye_uvs[ti, 1])) for ti in fvt] for _, fvt in kept_eye]
    eye_base_sub = eye_base_w[used_ev]
    eye_shapes_sub = {k: v[used_ev] for k, v in eye_shapes_w.items()}
    eyes_obj = _build_bmesh_with_shape_keys(
        f"Soldier_{faction.upper()}_Eyes",
        f"Soldier_{faction.upper()}_Eyes_Mesh",
        eye_faces_idx,
        eye_uvs_face,
        to_arm_local(eye_base_sub),
        {k: to_arm_local(v) for k, v in eye_shapes_sub.items()},
    )
    eyes_obj.vertex_groups.new(name="Head").add(list(range(len(eye_base_sub))), 1.0, "REPLACE")
    eyes_obj.parent = arm
    eyes_obj.matrix_parent_inverse = Matrix.Identity(4)
    eyes_obj.modifiers.new(name="Armature", type="ARMATURE").object = arm

    eye_mat = _make_simple_pbr_mat(f"Soldier_{faction.upper()}_EyeSclera", tex_dir / "soldier_eye_albedo.png", None, 0.04)
    eyes_obj.data.materials.append(eye_mat)

    # Eyebrow hair cards (`eyebrow012` thick rugged masculine brows, exact `.mhclo` tracking).
    _, brow_uvs, brow_faces = parse_obj_raw(mh_src / "assets/eyebrows/eyebrow012/eyebrow012.obj")
    brow_scales, brow_entries = parse_mhclo(mh_src / "assets/eyebrows/eyebrow012/eyebrow012.mhclo")
    brow_base_w = mh_to_grab3d(project_mhclo(base_mh, brow_scales, brow_entries), head_scale, head_offset)
    brow_base_w[:, 1] -= 0.0007
    brow_shapes_w = {}
    for sk_name, vmh in variant_mh.items():
        pts = mh_to_grab3d(project_mhclo(vmh, brow_scales, brow_entries), head_scale, head_offset)
        pts[:, 1] -= 0.0007
        brow_shapes_w[sk_name] = pts
    brow_faces_idx = [fv for _, fv, _ in brow_faces]
    brow_uvs_face = [[(float(brow_uvs[ti, 0]), float(brow_uvs[ti, 1])) for ti in fvt] for _, _, fvt in brow_faces]
    brows_obj = _build_bmesh_with_shape_keys(
        f"Soldier_{faction.upper()}_Eyebrows",
        f"Soldier_{faction.upper()}_Eyebrows_Mesh",
        brow_faces_idx,
        brow_uvs_face,
        to_arm_local(brow_base_w),
        {k: to_arm_local(v) for k, v in brow_shapes_w.items()},
    )
    brows_obj.vertex_groups.new(name="Head").add(list(range(len(brow_base_w))), 1.0, "REPLACE")
    brows_obj.parent = arm
    brows_obj.matrix_parent_inverse = Matrix.Identity(4)
    brows_obj.modifiers.new(name="Armature", type="ARMATURE").object = arm
    brows_obj.data.materials.append(
        _make_simple_pbr_mat(f"Soldier_{faction.upper()}_Eyebrows", tex_dir / "soldier_eyebrow_alpha.png", None, 0.82, alpha=True)
    )
    return head_obj, eyes_obj, brows_obj


def _retint_grab3d_body_for_faction(alb: np.ndarray, faction: str, keep_skin_mask=None):
    """Retints Grab3D's grey-green digital camo cleanly into distinct, high-contrast US Desert
    Multicam/Coyote OCP vs Russia Dark EMR Green Ratnik (preserving dark pouches/boots/straps)."""
    out = alb.copy()
    r, g, b = out[:, :, 0], out[:, :, 1], out[:, :, 2]
    lum = 0.299 * r + 0.587 * g + 0.114 * b
    if faction == "us":
        # Warm desert Multicam / Coyote tan OCP (high contrast on sand with dark olive/brown patches).
        nr = np.clip(r * 1.38 + g * 0.16 + 0.03, 0.0, 1.0)
        ng = np.clip(g * 1.06 + r * 0.12 + 0.01, 0.0, 1.0)
        nb = np.clip(b * 0.74 + lum * 0.08, 0.0, 1.0)
    else:
        # Muted desaturated Russian EMR / Ratnik olive-green with darker brown-grey digital breakup.
        t = np.clip((lum - 0.07) / 0.31, 0.0, 1.0)
        olive_mix = t * t * (3.0 - 2.0 * t)
        brown_r = lum * 1.12 + 0.014
        brown_g = lum * 1.04 + 0.010
        brown_b = lum * 0.87 + 0.008
        olive_r = lum * 0.98 + 0.012
        olive_g = lum * 1.08 + 0.014
        olive_b = lum * 0.82 + 0.009
        scale = np.clip(0.92 + 0.12 * olive_mix, 0.86, 1.04)
        nr = np.clip((brown_r * (1.0 - olive_mix) + olive_r * olive_mix) * scale, 0.0, 1.0)
        ng = np.clip((brown_g * (1.0 - olive_mix) + olive_g * olive_mix) * scale, 0.0, 1.0)
        nb = np.clip((brown_b * (1.0 - olive_mix) + olive_b * olive_mix) * scale, 0.0, 1.0)
    if keep_skin_mask is not None:
        nr = np.where(keep_skin_mask, r, nr)
        ng = np.where(keep_skin_mask, g, ng)
        nb = np.where(keep_skin_mask, b, nb)
    out[:, :, 0] = nr
    out[:, :, 1] = ng
    out[:, :, 2] = nb
    return out


def build_baked_grab3d_body_and_lod1(grab3d_hd_glb: Path, body_target_tris=13500, lod1_target_tris=2800):
    """Decimates Grab3D's 800k-tri CC0 soldier into a clean ~14k-tri LOD0 body (face removed so
    MakeHuman hero head fits cleanly inside helmet/chinstrap/collar) and a ~4.9k-tri full LOD1,
    Cycles-baking 2K (LOD0) and 1K (LOD1) albedo, 800k-tri tangent normals, roughness, and AO!"""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    setup_cycles_gpu(samples=12)

    bpy.ops.import_scene.gltf(filepath=str(grab3d_hd_glb))
    hd_obj = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    skin_mask = _split_grab3d_hd_skin_mask(hd_obj)

    def make_decimated_baked(name, target_tris, tex_size, remove_face):
        lo = hd_obj.copy()
        lo.data = hd_obj.data.copy()
        lo.name = name
        bpy.context.collection.objects.link(lo)
        bm = bmesh.new()
        bm.from_mesh(lo.data)
        bm.faces.ensure_lookup_table()
        if remove_face:
            # Keep fabric collar & chinstrap 100% intact, remove Grab3D's inner face & neck skin.
            drop = []
            mw = lo.matrix_world
            for i, f in enumerate(bm.faces):
                if skin_mask[i]:
                    c = mw @ f.calc_center_median()
                    if c.z > 1.522 and abs(c.x) < 0.090:
                        drop.append(f)
            if drop:
                bmesh.ops.delete(bm, geom=drop, context="FACES")
        # Weld split UV-seam vertices watertight BEFORE decimation so helmet/collar/chinstrap never crack!
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0008)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(lo.data)
        bm.free()
        lo.data.update()

        lo.data.calc_loop_triangles()
        cur_t = len(lo.data.loop_triangles)
        bpy.ops.object.select_all(action="DESELECT")
        lo.select_set(True)
        bpy.context.view_layer.objects.active = lo
        dec = lo.modifiers.new(name="Dec", type="DECIMATE")
        dec.decimate_type = "COLLAPSE"
        dec.ratio = max(0.004, min(0.95, float(target_tris) / float(cur_t)))
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=dec.name)

        # Clean normals & smooth shading post-decimation for artifact-free tangent normal baking.
        bm2 = bmesh.new()
        bm2.from_mesh(lo.data)
        bmesh.ops.recalc_face_normals(bm2, faces=bm2.faces)
        for f in bm2.faces:
            f.smooth = True
        bm2.to_mesh(lo.data)
        bm2.free()
        lo.data.validate(clean_customdata=False)
        lo.data.update()

        # Clean Smart UV unwrap for crisp, distortion-free 2K/1K bakes!
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=math.radians(62.0), island_margin=0.004)
        bpy.ops.object.mode_set(mode="OBJECT")

        lo.data.materials.clear()
        mat = bpy.data.materials.new(f"{name}_BakeMat")
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        tex_node = nt.nodes.new("ShaderNodeTexImage")
        lo.data.materials.append(mat)

        def bake_pass(btype, cs, pass_filter=None):
            img = bpy.data.images.new(f"{name}_{btype}", width=tex_size, height=tex_size, alpha=False)
            img.colorspace_settings.name = cs
            tex_node.image = img
            nt.nodes.active = tex_node
            bpy.ops.object.select_all(action="DESELECT")
            hd_obj.select_set(True)
            lo.select_set(True)
            bpy.context.view_layer.objects.active = lo
            kwargs = {
                "type": btype,
                "use_selected_to_active": True,
                "cage_extrusion": 0.022,
                "max_ray_distance": 0.045,
                "margin": 8,
                "use_clear": True,
            }
            if pass_filter is not None:
                kwargs["pass_filter"] = pass_filter
            bpy.ops.object.bake(**kwargs)
            arr = blender_image_to_rgba(img)
            bpy.data.images.remove(img)
            return arr

        alb = bake_pass("DIFFUSE", "sRGB", pass_filter={"COLOR"})
        nrm = bake_pass("NORMAL", "Non-Color")
        rgh = bake_pass("ROUGHNESS", "Non-Color")
        ao = bake_pass("AO", "Non-Color")
        orm = np.ones((tex_size, tex_size, 4), dtype=np.float32)
        orm[:, :, 0] = np.clip(ao[:, :, 0], 0.35, 1.0)
        orm[:, :, 1] = np.clip(rgh[:, :, 0] * 0.92 + 0.08, 0.45, 0.96)
        orm[:, :, 2] = 0.04
        lo.data.calc_loop_triangles()
        print(f"  Cycles-baked {name}: {len(lo.data.loop_triangles)} tris, {tex_size}px maps")
        return lo, alb, orm, nrm

    body_lo, b_alb, b_orm, b_nrm = make_decimated_baked("Grab3D_Body_LOD0", body_target_tris, BODY_TEX_SIZE, True)
    lod1_lo, l_alb, l_orm, l_nrm = make_decimated_baked("Grab3D_Full_LOD1", lod1_target_tris, LOD1_TEX_SIZE, False)

    # Export clean intermediate meshes (without HD) into a temp .blend or return arrays + mesh data.
    return body_lo, (b_alb, b_orm, b_nrm), lod1_lo, (l_alb, l_orm, l_nrm)


def bake_body_vertex_attributes(body_obj):
    """Bakes vertex COLOR_0 on Soldier_Body: R=geometric AO, G=world height (0..1.85m), B=cloth mask."""
    mesh = body_obj.data
    if "COLOR_0" in mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes["COLOR_0"])
    col_attr = mesh.color_attributes.new(name="COLOR_0", type="BYTE_COLOR", domain="CORNER")
    mw = body_obj.matrix_world
    verts_w = np.array([tuple(mw @ v.co) for v in mesh.vertices], dtype=np.float64)
    n = len(mesh.vertices)
    adj = [set() for _ in range(n)]
    v_nrm = np.zeros((n, 3), dtype=np.float64)
    for poly in mesh.polygons:
        vs = list(poly.vertices)
        for k in range(len(vs)):
            adj[vs[k]].add(vs[(k + 1) % len(vs)])
            adj[vs[k]].add(vs[(k - 1) % len(vs)])
        fn = np.cross(verts_w[vs[1]] - verts_w[vs[0]], verts_w[vs[2]] - verts_w[vs[0]])
        for vi in vs:
            v_nrm[vi] += fn
    v_nrm /= np.maximum(np.linalg.norm(v_nrm, axis=1, keepdims=True), 1e-8)

    v_ao = np.ones(n, dtype=np.float32)
    for i in range(n):
        nbrs = list(adj[i])
        if nbrs:
            lap = np.mean(verts_w[nbrs], axis=0) - verts_w[i]
            v_ao[i] = np.clip(1.0 - max(0.0, float(np.dot(lap, v_nrm[i]))) * 4.5, 0.55, 1.0)
        v_ao[i] *= 0.80 + 0.20 * min(1.0, max(0.0, float(verts_w[i, 2]) / 0.24))

    for poly in mesh.polygons:
        for li in poly.loop_indices:
            vi = mesh.loops[li].vertex_index
            z = float(verts_w[vi, 2])
            # Cloth = shirt/trousers/vest/pouches (z in 0.22..1.53), non-cloth = boots (<0.22) & helmet (>1.53).
            is_cloth = 1.0 if (0.22 <= z <= 1.54) else 0.15
            col_attr.data[li].color = (float(v_ao[vi]), float(np.clip(z / 1.85, 0.0, 1.0)), is_cloth, 1.0)
    mesh.update()
