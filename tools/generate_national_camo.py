#!/usr/bin/env python3
"""Generates CC0 seamless national camouflage textures and soldier UV zone masks.

Original procedural artwork created for Aegis Protocol (CC0 1.0). Zero external
downloads. Uses periodic FFT noise and multi-scale pattern synthesis for 12
national infantry uniform variants, plus exact 3D rest-pose bone/position UV
rasterization from the CC0 Grab3D soldier meshes (`soldier_us_hq.glb` and
`soldier_us_lod1.glb`).

Usage:
  /Applications/Blender.app/Contents/Resources/5.3/python/bin/python3.13 \\
      tools/generate_national_camo.py
"""
from __future__ import annotations

import json
import struct
import zlib
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parent.parent
INFANTRY_MODELS = ROOT / "assets" / "models" / "infantry"
TEX_OUT = ROOT / "assets" / "textures" / "infantry"
TEX_SIZE = 512


def write_png_rgba(path: Path, rgba: np.ndarray) -> None:
    """Writes an HxWx4 uint8 array as a lossless PNG without external deps."""
    h, w, c = rgba.shape
    assert c in (3, 4)
    color_type = 6 if c == 4 else 2
    raw = b"".join(b"\x00" + rgba[y].tobytes() for y in range(h))

    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, color_type, 0, 0, 0)
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw, level=9))
        + chunk(b"IEND", b"")
    )
    path.write_bytes(png)


def periodic_fbm(
    size: int,
    seed: int,
    freq_x: float,
    freq_y: float,
    octaves: int = 3,
    persistence: float = 0.5,
) -> np.ndarray:
    """Zero-seam tileable 2D FBM noise in [0, 1] via band-limited 2D FFT."""
    rng = np.random.default_rng(seed)
    fx = np.fft.fftfreq(size) * size
    fy = np.fft.fftfreq(size) * size
    ky, kx = np.meshgrid(fy, fx, indexing="ij")
    acc = np.zeros((size, size), dtype=np.float64)
    amp = 1.0
    for oct_i in range(octaves):
        sx = freq_x * (2.0**oct_i)
        sy = freq_y * (2.0**oct_i)
        r2 = (kx / max(sx, 0.5)) ** 2 + (ky / max(sy, 0.5)) ** 2
        # Band-pass Gaussian envelope so large blobs stay crisp and tile cleanly.
        filt = np.exp(-0.5 * r2) * (1.0 - np.exp(-2.5 * r2))
        phase = rng.uniform(0.0, 2.0 * np.pi, size=(size, size))
        spec = np.exp(1j * phase) * filt
        layer = np.fft.ifft2(spec).real
        layer -= layer.mean()
        std = layer.std()
        if std > 1e-8:
            layer /= std
        acc += layer * amp
        amp *= persistence
    lo, hi = np.percentile(acc, 2.0), np.percentile(acc, 98.0)
    return np.clip((acc - lo) / max(hi - lo, 1e-6), 0.0, 1.0)


def domain_warp(
    field: np.ndarray,
    seed: int,
    strength: float = 16.0,
    freq: float = 5.0,
) -> np.ndarray:
    """Applies periodic domain warping to turn smooth blobs into organic camo shapes."""
    size = field.shape[0]
    dx = (periodic_fbm(size, seed, freq, freq, octaves=2) - 0.5) * 2.0 * strength
    dy = (periodic_fbm(size, seed + 17, freq, freq, octaves=2) - 0.5) * 2.0 * strength
    yy, xx = np.meshgrid(np.arange(size), np.arange(size), indexing="ij")
    sx = np.mod(np.round(xx + dx).astype(np.int32), size)
    sy = np.mod(np.round(yy + dy).astype(np.int32), size)
    return field[sy, sx]


def pixelate(field: np.ndarray, block: int) -> np.ndarray:
    """Quantizes a periodic 2D field into crisp digital camo pixel blocks."""
    size = field.shape[0]
    small = field.reshape(size // block, block, size // block, block).mean(axis=(1, 3))
    return np.repeat(np.repeat(small, block, axis=0), block, axis=1)


def hex_rgb(code: str) -> np.ndarray:
    code = code.lstrip("#")
    return np.array(
        [int(code[0:2], 16), int(code[2:4], 16), int(code[4:6], 16)], dtype=np.float32
    ) / 255.0


def add_fabric_micro_grain(rgb: np.ndarray, seed: int, strength: float = 0.028) -> np.ndarray:
    """Adds subtle ripstop/twill micro-variation so cloth never looks flat plastic."""
    size = rgb.shape[0]
    yy, xx = np.meshgrid(np.arange(size), np.arange(size), indexing="ij")
    twill = np.sin((xx + yy) * (2.0 * np.pi / 4.0)) * 0.45 + np.sin(
        (xx - yy) * (2.0 * np.pi / 8.0)
    ) * 0.35
    grain = (periodic_fbm(size, seed + 901, 40.0, 40.0, octaves=2) - 0.5) * 2.0
    mod = 1.0 + (twill * 0.35 + grain * 0.65) * strength
    return np.clip(rgb * mod[:, :, None], 0.0, 1.0)


def paint_layers(
    size: int, base_hex: str, layers: list[tuple[np.ndarray, float, str, float]]
) -> np.ndarray:
    """Composites (field, threshold, color_hex, softness) layers onto base color."""
    out = np.broadcast_to(hex_rgb(base_hex), (size, size, 3)).copy()
    for field, thresh, col_hex, soft in layers:
        if soft <= 0.0:
            mask = (field >= thresh).astype(np.float32)
        else:
            t = np.clip((field - (thresh - soft)) / max(2.0 * soft, 1e-5), 0.0, 1.0)
            mask = t * t * (3.0 - 2.0 * t)
        col = hex_rgb(col_hex)
        out = out * (1.0 - mask[:, :, None]) + col[None, None, :] * mask[:, :, None]
    return out


def make_camo_textures() -> dict[str, np.ndarray]:
    """Generates all 12 seamless 512x512 national camo textures."""
    s = TEX_SIZE
    out: dict[str, np.ndarray] = {}

    # 1. Iran IRGC Woodland (bold M81-style woodland blobs: olive, dark brown, warm sand, charcoal)
    f1 = domain_warp(periodic_fbm(s, 101, 3.8, 4.6, 3), 102, 22.0, 3.5)
    f2 = domain_warp(periodic_fbm(s, 103, 4.2, 5.2, 3), 104, 20.0, 4.0)
    f3 = domain_warp(periodic_fbm(s, 105, 5.0, 6.0, 3), 106, 18.0, 4.5)
    out["camo_iran_woodland.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#4e5c39",
            [
                (f1, 0.58, "#8e7e58", 0.025),
                (f2, 0.56, "#412e21", 0.025),
                (f3, 0.72, "#20231d", 0.020),
            ],
        ),
        107,
    )

    # 2. Iran Basij Militia (plain worn olive twill base; shader mixes civilian/olive per soldier)
    fb1 = periodic_fbm(s, 201, 6.0, 6.0, 3)
    fb2 = periodic_fbm(s, 202, 18.0, 18.0, 2)
    out["camo_iran_basij.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#545c3e",
            [
                (fb1, 0.52, "#4a5136", 0.22),
                (fb2, 0.62, "#616849", 0.25),
            ],
        ),
        203,
        strength=0.045,
    )

    # 3. Iran Quds Force Saboteur (dark charcoal/slate-olive low-vis special-ops camo)
    fq1 = domain_warp(periodic_fbm(s, 301, 5.5, 5.5, 3), 302, 16.0, 5.0)
    fq2 = domain_warp(periodic_fbm(s, 303, 7.5, 6.5, 3), 304, 14.0, 6.0)
    out["camo_iran_quds.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#272b29",
            [
                (fq1, 0.54, "#364037", 0.04),
                (fq2, 0.64, "#181a1b", 0.03),
                (1.0 - fq1, 0.74, "#444a46", 0.05),
            ],
        ),
        305,
        strength=0.032,
    )

    # 4. Poland wz.93 "Pantera" (distinctive dark forest green, espresso brown, black amoebas on sage)
    fp1 = domain_warp(periodic_fbm(s, 401, 5.0, 5.2, 3), 402, 26.0, 4.5)
    fp2 = domain_warp(periodic_fbm(s, 403, 5.8, 5.0, 3), 404, 24.0, 5.0)
    fp3 = domain_warp(periodic_fbm(s, 405, 6.8, 6.4, 3), 406, 20.0, 5.5)
    out["camo_poland_wz93.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#6c7755",
            [
                (fp1, 0.44, "#3b5034", 0.02),
                (fp2, 0.60, "#462d21", 0.02),
                (fp3, 0.74, "#1a1d1b", 0.015),
            ],
        ),
        407,
    )

    # 5. Ukraine MM-14 "Pixel" (crisp orthogonal light sand-grey, sage, khaki-olive, dark olive pixels)
    fu_big = pixelate(periodic_fbm(s, 501, 5.5, 5.5, 3), 16)
    fu_mid = pixelate(periodic_fbm(s, 502, 11.0, 11.0, 2), 8)
    fu_mix = fu_big * 0.68 + fu_mid * 0.32
    fu_dk = pixelate(periodic_fbm(s, 503, 9.0, 9.0, 3), 8)
    out["camo_ukraine_mm14.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#a7a189",
            [
                (fu_mix, 0.44, "#7f876f", 0.0),
                (fu_mix, 0.60, "#636a52", 0.0),
                (fu_dk, 0.71, "#3d4133", 0.0),
            ],
        ),
        504,
        strength=0.024,
    )

    # 6. UK MTP Multi-Terrain Pattern (horizontal DPM-meets-Multicam buff/sand, sage, ochre, cream)
    fuk1 = domain_warp(periodic_fbm(s, 601, 3.0, 6.8, 3), 602, 18.0, 3.8)
    fuk2 = domain_warp(periodic_fbm(s, 603, 4.2, 8.5, 3), 604, 16.0, 4.6)
    fuk3 = domain_warp(periodic_fbm(s, 605, 5.2, 10.5, 3), 606, 14.0, 5.2)
    fuk4 = domain_warp(periodic_fbm(s, 607, 6.0, 11.5, 2), 608, 12.0, 6.0)
    out["camo_uk_mtp.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#b3a581",
            [
                (fuk1, 0.48, "#878b68", 0.075),
                (fuk2, 0.58, "#745d3f", 0.055),
                (fuk3, 0.68, "#536042", 0.040),
                (fuk4, 0.78, "#cfc5a4", 0.030),
            ],
        ),
        609,
    )

    # 7. France CCE Camouflage Centre-Europe (bold broad horizontal forest green, chestnut, black, khaki)
    ff1 = domain_warp(periodic_fbm(s, 701, 2.6, 5.0, 3), 702, 24.0, 3.2)
    ff2 = domain_warp(periodic_fbm(s, 703, 3.0, 5.4, 3), 704, 22.0, 3.5)
    ff3 = domain_warp(periodic_fbm(s, 705, 3.6, 6.2, 3), 706, 18.0, 4.0)
    out["camo_france_cce.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#91815c",
            [
                (ff1, 0.40, "#3b5637", 0.02),
                (ff2, 0.56, "#613d27", 0.02),
                (ff3, 0.72, "#1c1f1e", 0.015),
            ],
        ),
        707,
    )

    # 8. Germany Flecktarn 5-color (unmistakable dense dappled flecks + rust-brown & charcoal dots)
    fg_base = periodic_fbm(s, 801, 8.0, 8.0, 2)
    fg_d1 = domain_warp(periodic_fbm(s, 802, 16.0, 16.0, 2), 803, 8.0, 10.0)
    fg_d2 = domain_warp(periodic_fbm(s, 804, 18.0, 18.0, 2), 805, 8.0, 11.0)
    fg_d3 = domain_warp(periodic_fbm(s, 806, 20.0, 20.0, 2), 807, 7.0, 12.0)
    fg_d4 = domain_warp(periodic_fbm(s, 808, 17.0, 17.0, 2), 809, 7.0, 10.0)
    out["camo_germany_flecktarn.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#5a6744",
            [
                (fg_base, 0.62, "#7c8566", 0.04),
                (fg_d1, 0.54, "#34472d", 0.025),
                (fg_d2, 0.62, "#743b26", 0.020),
                (fg_d3, 0.69, "#1d201d", 0.018),
                (fg_d4, 0.78, "#828a6c", 0.020),
            ],
        ),
        810,
    )

    # 9. Turkey M2021 Nano-Camo (arid-woodland khaki/ochre/olive-brown stepped micro-organic)
    ft1 = pixelate(periodic_fbm(s, 901, 7.0, 7.0, 3), 8)
    ft2 = domain_warp(periodic_fbm(s, 902, 8.5, 8.5, 3), 903, 12.0, 7.0)
    ft3 = pixelate(periodic_fbm(s, 904, 11.0, 11.0, 2), 8)
    out["camo_turkey_m2021.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#a4926c",
            [
                (ft1 * 0.6 + ft2 * 0.4, 0.48, "#6f7254", 0.025),
                (ft2, 0.60, "#624f3a", 0.025),
                (ft3, 0.72, "#3c412f", 0.015),
            ],
        ),
        905,
    )

    # 10. India Army Digital / Woodland (rich olive, warm earthen terracotta-brown, khaki, jungle green)
    fi1 = pixelate(periodic_fbm(s, 1001, 5.5, 6.5, 3), 8)
    fi2 = pixelate(periodic_fbm(s, 1002, 8.5, 7.5, 3), 8)
    fi3 = pixelate(periodic_fbm(s, 1003, 10.0, 10.0, 2), 4)
    out["camo_india_digital.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#4f6039",
            [
                (fi1, 0.56, "#9a8962", 0.0),
                (fi2, 0.56, "#6f4c31", 0.0),
                (fi3, 0.70, "#2c3923", 0.0),
            ],
        ),
        1004,
        strength=0.025,
    )

    # 11. North Korea KPA Classic Plain Olive-Drab (solid mustard-olive cloth weave, no camo pattern)
    fk1 = periodic_fbm(s, 1101, 5.0, 5.0, 3)
    fk2 = periodic_fbm(s, 1102, 16.0, 16.0, 2)
    out["camo_dprk_olive.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#636442",
            [
                (fk1, 0.50, "#595b3b", 0.28),
                (fk2, 0.58, "#6c6d49", 0.30),
            ],
        ),
        1103,
        strength=0.048,
    )

    # 12. Belarus Woodland / Spruce Pixel (cooler pine/spruce-green dominant vs Russia warm-brown EMR)
    fby1 = domain_warp(periodic_fbm(s, 1201, 5.0, 5.8, 3), 1202, 18.0, 4.5)
    fby2 = pixelate(periodic_fbm(s, 1203, 9.5, 9.5, 3), 8)
    fby3 = domain_warp(periodic_fbm(s, 1204, 7.2, 7.2, 2), 1205, 14.0, 6.0)
    out["camo_belarus_woodland.png"] = add_fabric_micro_grain(
        paint_layers(
            s,
            "#3e5d46",
            [
                (fby1, 0.57, "#728673", 0.03),
                (fby2, 0.62, "#243529", 0.01),
                (fby3, 0.70, "#4e4d3f", 0.03),
            ],
        ),
        1206,
    )

    return out


def _read_glb_mesh(path: Path) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray, list[str]]:
    data = path.read_bytes()
    clen, _ = struct.unpack("<II", data[12:20])
    gltf = json.loads(data[20 : 20 + clen])
    blob = data[20 + clen + 8 :]

    def read_acc(idx: int) -> np.ndarray:
        acc = gltf["accessors"][idx]
        bv = gltf["bufferViews"][acc["bufferView"]]
        off = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
        dtype = {5126: np.float32, 5123: np.uint16, 5125: np.uint32, 5121: np.uint8}[
            acc["componentType"]
        ]
        comps = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        arr = np.frombuffer(blob, dtype=dtype, count=acc["count"] * comps, offset=off)
        return arr.reshape((acc["count"], comps)) if comps > 1 else arr

    prim = gltf["meshes"][0]["primitives"][0]
    pos = read_acc(prim["attributes"]["POSITION"]).astype(np.float32)
    uv = read_acc(prim["attributes"]["TEXCOORD_0"]).astype(np.float32)
    idx = read_acc(prim["indices"]).astype(np.int32).reshape((-1, 3))
    jnt = read_acc(prim["attributes"]["JOINTS_0"])
    wgt = read_acc(prim["attributes"]["WEIGHTS_0"]).astype(np.float32)
    dom_joint = jnt[np.arange(len(jnt)), np.argmax(wgt, axis=1)]
    joint_names = [gltf["nodes"][ni]["name"] for ni in gltf["skins"][0]["joints"]]
    return pos, uv, idx, dom_joint, joint_names


def _classify_vertices(
    pos: np.ndarray, dom_joint: np.ndarray, joint_names: list[str]
) -> np.ndarray:
    """Computes per-vertex (helmet, kit, boots_gloves, upper_garment) in [0..1]."""
    x, y, z = pos[:, 0], pos[:, 1], pos[:, 2]
    n = len(pos)
    out = np.zeros((n, 4), dtype=np.float32)

    name_to_idx = {nm: i for i, nm in enumerate(joint_names)}
    head_i = name_to_idx.get("Head", -1)
    boot_set = {
        name_to_idx.get(nm, -1)
        for nm in ("LeftFoot", "LeftToeBase", "RightFoot", "RightToeBase")
    }
    hand_set = {name_to_idx.get(nm, -1) for nm in ("LeftHand", "RightHand")}
    torso_set = {
        name_to_idx.get(nm, -1)
        for nm in ("Spine02", "Spine01", "Spine", "LeftShoulder", "RightShoulder")
    }
    hips_i = name_to_idx.get("Hips", -1)

    is_helmet = ((dom_joint == head_i) & (y > 1.535)) | (y > 1.565)
    is_boot = np.isin(dom_joint, list(boot_set)) | (y < 0.225)
    is_hand = np.isin(dom_joint, list(hand_set)) | (np.abs(x) > 0.495)
    is_boots_gloves = is_boot | is_hand

    # Plate carrier / tactical vest / backpack / duty belt pouches on torso core + kneepads.
    in_vest_core = (
        np.isin(dom_joint, list(torso_set))
        & (np.abs(x) < 0.205)
        & (y >= 1.03)
        & (y <= 1.485)
    )
    in_belt_pouches = (dom_joint == hips_i) & (y >= 0.96) & (y <= 1.14)
    in_kneepads = (y >= 0.43) & (y <= 0.56) & (z > 0.042)
    is_kit = (in_vest_core | in_belt_pouches | in_kneepads) & (~is_helmet) & (~is_boots_gloves)

    # Upper garment (jacket/shirt/sleeves) vs lower garment (trousers), stored in [0.25..1.0].
    is_upper = (y >= 0.95) & (~is_helmet)

    out[:, 0] = is_helmet.astype(np.float32)
    out[:, 1] = is_kit.astype(np.float32)
    out[:, 2] = is_boots_gloves.astype(np.float32)
    out[:, 3] = np.where(is_upper, 1.0, 0.25).astype(np.float32)
    return out


def bake_zone_mask(glb_path: Path, size: int = 512, dilate_px: int = 12) -> np.ndarray:
    """Rasterizes per-vertex body zone masks into UV space with clean island dilation."""
    pos, uv, tris, dom_joint, joint_names = _read_glb_mesh(glb_path)
    vzones = _classify_vertices(pos, dom_joint, joint_names)

    canvas = np.zeros((size, size, 4), dtype=np.float32)
    filled = np.zeros((size, size), dtype=bool)

    # glTF UV v=0 is top of image (same convention as PNG rows).
    px = np.clip(uv[:, 0] * (size - 1), 0.0, size - 1)
    py = np.clip(uv[:, 1] * (size - 1), 0.0, size - 1)

    for tri in tris:
        i0, i1, i2 = int(tri[0]), int(tri[1]), int(tri[2])
        x0, y0 = float(px[i0]), float(py[i0])
        x1, y1 = float(px[i1]), float(py[i1])
        x2, y2 = float(px[i2]), float(py[i2])

        min_x = max(0, int(np.floor(min(x0, x1, x2))))
        max_x = min(size - 1, int(np.ceil(max(x0, x1, x2))))
        min_y = max(0, int(np.floor(min(y0, y1, y2))))
        max_y = min(size - 1, int(np.ceil(max(y0, y1, y2))))

        denom = (y1 - y2) * (x0 - x2) + (x2 - x1) * (y0 - y2)
        if abs(denom) < 1e-6:
            cx = int(round((x0 + x1 + x2) / 3.0))
            cy = int(round((y0 + y1 + y2) / 3.0))
            canvas[cy, cx] = (vzones[i0] + vzones[i1] + vzones[i2]) / 3.0
            filled[cy, cx] = True
            continue

        xs = np.arange(min_x, max_x + 1, dtype=np.float32) + 0.5
        ys = np.arange(min_y, max_y + 1, dtype=np.float32) + 0.5
        gy, gx = np.meshgrid(ys, xs, indexing="ij")
        w0 = ((y1 - y2) * (gx - x2) + (x2 - x1) * (gy - y2)) / denom
        w1 = ((y2 - y0) * (gx - x2) + (x0 - x2) * (gy - y2)) / denom
        w2 = 1.0 - w0 - w1
        eps = -0.02
        hit = (w0 >= eps) & (w1 >= eps) & (w2 >= eps)
        if not hit.any():
            cx = int(round((x0 + x1 + x2) / 3.0))
            cy = int(round((y0 + y1 + y2) / 3.0))
            canvas[cy, cx] = (vzones[i0] + vzones[i1] + vzones[i2]) / 3.0
            filled[cy, cx] = True
            continue
        w0c = np.clip(w0[hit], 0.0, 1.0)
        w1c = np.clip(w1[hit], 0.0, 1.0)
        w2c = np.clip(w2[hit], 0.0, 1.0)
        wsum = np.maximum(w0c + w1c + w2c, 1e-6)
        w0c /= wsum
        w1c /= wsum
        w2c /= wsum
        val = (
            w0c[:, None] * vzones[i0]
            + w1c[:, None] * vzones[i1]
            + w2c[:, None] * vzones[i2]
        )
        sub_c = canvas[min_y : max_y + 1, min_x : max_x + 1]
        sub_f = filled[min_y : max_y + 1, min_x : max_x + 1]
        sub_c[hit] = val
        sub_f[hit] = True

    # Dilate filled UV islands outward so mipmaps never bleed black into seams.
    cur_c = canvas
    cur_f = filled
    for _ in range(dilate_px):
        if cur_f.all():
            break
        acc = np.zeros_like(cur_c)
        cnt = np.zeros((size, size), dtype=np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
            sh_f = np.roll(np.roll(cur_f, dy, axis=0), dx, axis=1)
            sh_c = np.roll(np.roll(cur_c, dy, axis=0), dx, axis=1)
            w = 1.0 if (dy == 0 or dx == 0) else 0.7
            acc += sh_c * (sh_f[:, :, None] * w)
            cnt += sh_f * w
        grow = (~cur_f) & (cnt > 0.0)
        cur_c = cur_c.copy()
        cur_c[grow] = acc[grow] / cnt[grow, None]
        cur_f = cur_f | grow

    # Any remaining far-background pixels default to neutral cloth (alpha=0.25).
    cur_c[~cur_f] = np.array([0.0, 0.0, 0.0, 0.25], dtype=np.float32)
    return np.clip(np.round(cur_c * 255.0), 0, 255).astype(np.uint8)


def main() -> None:
    TEX_OUT.mkdir(parents=True, exist_ok=True)
    camos = make_camo_textures()
    for fname, rgb in camos.items():
        rgba = np.concatenate(
            [np.clip(np.round(rgb * 255.0), 0, 255).astype(np.uint8), np.full((TEX_SIZE, TEX_SIZE, 1), 255, dtype=np.uint8)],
            axis=2,
        )
        out_path = TEX_OUT / fname
        write_png_rgba(out_path, rgba[:, :, :3])
        print(f"wrote {out_path.name} ({out_path.stat().st_size // 1024} KB)")

    lod0_mask = bake_zone_mask(INFANTRY_MODELS / "soldier_us_hq.glb", size=512, dilate_px=14)
    p0 = TEX_OUT / "soldier_lod0_zones.png"
    write_png_rgba(p0, lod0_mask)
    print(f"wrote {p0.name} ({p0.stat().st_size // 1024} KB)")

    lod1_mask = bake_zone_mask(INFANTRY_MODELS / "soldier_us_lod1.glb", size=512, dilate_px=14)
    p1 = TEX_OUT / "soldier_lod1_zones.png"
    write_png_rgba(p1, lod1_mask)
    print(f"wrote {p1.name} ({p1.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
