#!/usr/bin/env python3
"""Headless Blender 5.3 kitbash pipeline for Pass K1B derived vehicles (US & Iran):
armour, trucks, and self-propelled artillery built purely from committed CC BY / CC0
repo donors + original CC0 Blender hard-surface parts.

Derived roles:
  1. m10_booker     - US M10 Booker 105mm light tank (Bradley tracked chassis reshaped to
                      ASCOD-2/Ajax hull + scaled Abrams angular turret + new 105mm M35 gun)
  2. zulfiqar       - Iranian Zulfiqar-3 MBT (T-72 hull & 125mm gun + new angular welded
                      Abrams-style Zulfiqar-3 turret, desert sand)
  3. karrar         - Iranian Karrar MBT (T-72 hull + heavy ERA skirts/slat cage + modified
                      T-90M/Karrar ERA turret + tall RCWS + rear slat bustle + new shrouded
                      125mm thermal-jacket gun)
  4. raad2          - Iranian Raad-2 155mm tracked SPH (T-72 tracked hull + front travel lock
                      & rear spades + reshaped M109A7 rear turret/155mm HM44 gun with double-
                      baffle muzzle brake & DShK cupola)
  5. zu23_technical - Iranian ZU-23 Technical (new CC0 4x4 military pickup truck + Tigr-M
                      off-road wheels + extracted vinish.dev twin ZU-23-2 23mm autocannon)
  6. boragh_ifv     - Iranian Boragh tracked IFV (BMP-3 low-slung amphibious hull reshaped to
                      BMP-1/Boragh profile + new 1-man 23mm turret & side Toophan ATGM pod)
  7. toufan_mrap    - Iranian Toofan 4x4 MRAP (Typhoon-53949 V-hull underbody + Tigr-M 4x4
                      wheels + new bonneted Toofan armored cabin, bullbar, snorkel, rear spare
                      wheel & hexagonal open-top armored 12.7mm DShK roof turret)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/process_kitbash_k1b.py -- [--only role1,role2]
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
    bake_cross_part_color0,
    count_tris,
    decimate_obj,
    encode_lod1_atlas_and_shadow_proxies,
    export_scene_glb,
    finalize_and_export,
    fix_outward_normals,
    get_mat,
    join_objects,
    normalize_scale_and_ground,
    orient_faces_outward_raycast,
    parent_keep_world,
    repivot_object,
    split_mesh_by_predicate,
    split_sharp_edges,
    total_tris,
    world_aabb,
    write_prefab,
)
from vehicle_detail_lib import DetailBuilder

META_OUT = Path(
    "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/kitbash_k1b_meta.json"
)


# ---------------------------------------------------------------------------
# Shared geometry & donor helpers
# ---------------------------------------------------------------------------
def _reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def _import_donor(glb_name, keep_names=None, prefix="Donor"):
    """Imports a committed vehicle GLB, bakes world transforms, keeps selected meshes."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(VEHICLES_DIR / glb_name))
    added = [o for o in bpy.data.objects if o not in before]
    result = {}
    for o in added:
        base_name = o.name.split(".")[0]
        want = o.type == "MESH" and (keep_names is None or base_name in keep_names)
        if not want:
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
        # Normalize material slots onto canonical get_mat() instances
        for i, slot in enumerate(o.material_slots):
            if slot.material is not None:
                mname = slot.material.name.split(".")[0]
                o.data.materials[i] = get_mat(mname)
        o.name = f"{prefix}_{base_name}"
        result[base_name] = o

    kept_set = set(result.values())
    for o in added:
        if o not in kept_set:
            bpy.data.objects.remove(o, do_unlink=True)
    return result


def _remap_mats(obj, mapping):
    if obj is None or obj.type != "MESH":
        return
    for i, slot in enumerate(obj.material_slots):
        if slot.material is None:
            continue
        base = slot.material.name.split(".")[0]
        if base in mapping:
            obj.data.materials[i] = get_mat(mapping[base])


def _transform_verts(obj, matrix):
    for v in obj.data.vertices:
        v.co = matrix @ v.co
    obj.data.update()


def _scale_around(obj, pivot, sx, sy, sz):
    p = Vector(pivot)
    m = Matrix.Translation(p) @ Matrix.Diagonal((sx, sy, sz, 1.0)) @ Matrix.Translation(-p)
    _transform_verts(obj, m)


def _translate(obj, dx, dy, dz):
    _transform_verts(obj, Matrix.Translation((dx, dy, dz)))


def _rotate_around(obj, pivot, rx_deg=0.0, ry_deg=0.0, rz_deg=0.0):
    p = Vector(pivot)
    rot = Euler(
        (math.radians(rx_deg), math.radians(ry_deg), math.radians(rz_deg)), "XYZ"
    ).to_matrix().to_4x4()
    m = Matrix.Translation(p) @ rot @ Matrix.Translation(-p)
    _transform_verts(obj, m)


def _clamp_thin_antennas(obj, max_z):
    """Deletes thin whip-antenna faces above max_z cleanly."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    del_faces = [f for f in bm.faces if f.calc_center_median().z > max_z]
    if del_faces:
        bmesh.ops.delete(bm, geom=del_faces, context="FACES")
        bm.to_mesh(obj.data)
        obj.data.update()
    bm.free()


def _add_prism_loft(db, sections, mat="Paint_Sand", bevel=0.0):
    """Lofts a closed convex/faceted armor hull or turret across ordered Z-rings.

    sections: list of (z, [(x, y), ...]) all with the same vertex count (CCW from above).
    """
    m_idx = db._m_idx(mat)
    rings = []
    for z, pts in sections:
        rings.append([db.bm.verts.new((x, y, z)) for x, y in pts])
    n = len(rings[0])
    new_faces = []
    # Bottom cap (reversed so normal points -Z)
    f_bot = db.bm.faces.new(tuple(reversed(rings[0])))
    f_bot.material_index = m_idx
    new_faces.append(f_bot)
    # Top cap (normal +Z)
    f_top = db.bm.faces.new(tuple(rings[-1]))
    f_top.material_index = m_idx
    new_faces.append(f_top)
    # Side quads
    for r_i in range(len(rings) - 1):
        r0, r1 = rings[r_i], rings[r_i + 1]
        for k in range(n):
            kn = (k + 1) % n
            f = db.bm.faces.new((r0[k], r0[kn], r1[kn], r1[k]))
            f.material_index = m_idx
            new_faces.append(f)
    bmesh.ops.recalc_face_normals(db.bm, faces=new_faces)
    if bevel > 0.0:
        edges = list({e for f in new_faces for e in f.edges})
        ret = bmesh.ops.bevel(
            db.bm,
            geom=edges,
            offset=bevel,
            segments=1,
            affect="EDGES",
            clamp_overlap=True,
        )
        for f in ret.get("faces", []):
            f.material_index = m_idx


def _add_dshk_mg(db, base_pos, yaw_deg=0.0, pitch_deg=6.0):
    """Adds an iconic 12.7mm DShK heavy machine gun on a pintle mount facing -Y."""
    origin = Vector(base_pos)
    rot_m = Euler(
        (math.radians(pitch_deg), 0.0, math.radians(yaw_deg)), "XYZ"
    ).to_matrix().to_4x4()
    xform = Matrix.Translation(origin) @ rot_m

    def _p(x, y, z):
        return xform @ Vector((x, y, z))

    rdeg = (pitch_deg, 0.0, yaw_deg)
    # Pintle post & cradle
    db.add_cyl(0.032, 0.24, origin + Vector((0.0, 0.0, 0.10)), mat="Steel_Dark", segs=8)
    db.add_box((0.12, 0.24, 0.09), _p(0.0, 0.0, 0.22), rot_deg=rdeg, mat="Steel_Dark", bevel=0.01)
    # Left-side green 50-round DShK ammo box
    db.add_box((0.16, 0.24, 0.18), _p(-0.15, -0.02, 0.28), rot_deg=rdeg, mat="Paint_Olive", bevel=0.015)
    # Main receiver + spade grips
    db.add_box((0.10, 0.56, 0.13), _p(0.0, -0.04, 0.30), rot_deg=rdeg, mat="Gun_Metal", bevel=0.012)
    db.add_box((0.18, 0.08, 0.12), _p(0.0, 0.28, 0.30), rot_deg=rdeg, mat="Steel_Dark", bevel=0.01)
    # Finned barrel + iconic DShK T-shaped muzzle brake
    b_rot = (90.0 + pitch_deg, 0.0, yaw_deg)
    db.add_cyl(0.026, 0.88, _p(0.0, -0.74, 0.31), rot_deg=b_rot, mat="Gun_Metal", segs=10)
    db.add_box((0.11, 0.10, 0.065), _p(0.0, -1.20, 0.31), rot_deg=rdeg, mat="Gun_Metal", bevel=0.008)
    db.add_cyl(0.016, 0.03, _p(0.0, -1.255, 0.31), rot_deg=b_rot, mat="Bore", segs=8)


def _add_slat_panel(db, center, width, height, depth_axis="y", bars=6, mat="Steel_Dark"):
    """Adds a military RPG slat-cage armor panel."""
    cx, cy, cz = center
    bar_t = 0.022
    if depth_axis == "y":
        # Spans X, vertical Z, facing Y
        for i in range(bars):
            frac = (float(i) / max(bars - 1, 1)) - 0.5
            db.add_box((width, bar_t * 2.0, bar_t), (cx, cy, cz + frac * height), mat=mat)
        for fx in (-0.48, -0.16, 0.16, 0.48):
            db.add_box((bar_t, bar_t * 2.2, height), (cx + fx * width, cy, cz), mat=mat)
    else:
        # Spans Y, vertical Z, facing X
        for i in range(bars):
            frac = (float(i) / max(bars - 1, 1)) - 0.5
            db.add_box((bar_t * 2.0, width, bar_t), (cx, cy, cz + frac * height), mat=mat)
        for fy in (-0.48, -0.16, 0.16, 0.48):
            db.add_box((bar_t * 2.2, bar_t, height), (cx, cy + fy * width, cz), mat=mat)


# ---------------------------------------------------------------------------
# 1. US M10 Booker 105mm Light Tank -> m10_booker
#    Donors: M2 Bradley Hull (mansoorsajidp) + M1A2 Abrams Turret (vinish.dev /
#            britdawgmasterfunk) + new CC0 ASCOD-2 upper deck & 105mm M35 gun
# ---------------------------------------------------------------------------
def build_m10_booker():
    _reset_scene()
    brad = _import_donor("ifv_turret_hq.glb", keep_names={"Hull"}, prefix="Brad")
    abr = _import_donor("tank_urban_turret_hq.glb", keep_names={"Turret"}, prefix="Abr")

    hull_base = brad["Hull"]
    turret_base = abr["Turret"]

    # Reshape Bradley tracked chassis to sleeker, lower ASCOD-2 / Ajax 6-roadwheel hull:
    # Target hull ~ 3.44 m wide, 6.75 m long, 1.68 m deck height
    hb0 = world_aabb([hull_base])
    _scale_around(hull_base, (0.0, 0.0, 0.0), 0.94, 1.03, 0.80)
    # Slice off any raised rear Bradley troop-roof hump above Z=1.52 so turret sits low & sleek
    bm = bmesh.new()
    bm.from_mesh(hull_base.data)
    for v in bm.verts:
        if v.co.z > 1.56:
            v.co.z = 1.56 + (v.co.z - 1.56) * 0.25
    bm.to_mesh(hull_base.data)
    bm.free()
    hull_base.data.update()

    # Add ASCOD-2 / M10 Booker signature hull superstructure (sloped glacis, front-right
    # louvered engine deck, front-left driver hatch, bolted side armor skirts, rear ammo door)
    hdb = DetailBuilder("BookerHullKit", get_mat)
    # Clean sloped upper glacis nose & solid turret deck cap
    _add_prism_loft(
        hdb,
        [
            (1.22, [(-1.58, -3.32), (1.58, -3.32), (1.58, 3.22), (-1.58, 3.22)]),
            (1.64, [(-1.38, -2.55), (1.38, -2.55), (1.42, 3.16), (-1.42, 3.16)]),
        ],
        mat="Paint_Tan",
        bevel=0.04,
    )
    # Front-right ASCOD-2 louvered engine exhaust grille (signature Ajax/Booker cue)
    hdb.add_box((1.02, 1.48, 0.09), (0.64, -1.78, 1.66), mat="Steel_Dark", bevel=0.015)
    for i in range(9):
        hdb.add_box((0.94, 0.07, 0.06), (0.64, -2.42 + i * 0.16, 1.71), mat="Paint_Tan")
    # Front-left driver hatch + armored periscope hood
    hdb.add_cyl(0.32, 0.10, (-0.72, -2.05, 1.67), mat="Paint_Tan", segs=12)
    hdb.add_box((0.46, 0.18, 0.14), (-0.72, -2.38, 1.70), mat="Steel_Dark", bevel=0.02)
    for dx in (-0.14, 0.0, 0.14):
        hdb.add_box((0.09, 0.05, 0.07), (-0.72 + dx, -2.46, 1.72), mat="Lens")
    # Heavy modular Booker/ASCOD-2 side armor skirts covering upper track run
    for sx in (-1.0, 1.0):
        hdb.add_box((0.12, 6.18, 0.56), (sx * 1.72, 0.02, 0.96), mat="Paint_Tan", bevel=0.02)
        # Segmented skirt seams + lower mud rubber lip
        hdb.add_box((0.06, 6.12, 0.14), (sx * 1.74, 0.02, 0.62), mat="Rubber")
        for seg_y in (-2.1, -1.0, 0.1, 1.2, 2.3):
            hdb.add_box((0.15, 0.04, 0.52), (sx * 1.73, seg_y, 0.96), mat="Steel_Dark")
        # Front armored headlight cages & tow shackles
        hdb.add_box((0.26, 0.14, 0.16), (sx * 1.26, -3.28, 1.26), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.18, 0.05, 0.10), (sx * 1.26, -3.35, 1.26), mat="Lamp")
        hdb.add_box((0.16, 0.24, 0.16), (sx * 0.92, -3.36, 0.96), mat="Steel_Dark", bevel=0.015)
        # Rear taillights & mudflaps
        hdb.add_box((0.16, 0.06, 0.10), (sx * 1.32, 3.24, 1.38), mat="Lamp_Red")
    # Rear troop/ammo replenishment door + stowage boxes
    hdb.add_box((1.05, 0.10, 0.92), (0.0, 3.24, 1.05), mat="Paint_Sand", bevel=0.02)
    hdb.add_box((0.52, 0.24, 0.34), (-0.98, 3.24, 1.18), mat="Paint_Tan", bevel=0.02)
    hdb.add_box((0.52, 0.24, 0.34), (0.98, 3.24, 1.18), mat="Paint_Tan", bevel=0.02)
    hull_kit = hdb.finish()

    # Decimate Bradley hull slightly so total stays ~24k tris
    decimate_obj(hull_base, 17500, merge_thresh=0.001)
    hull = join_objects([hull_base, hull_kit], "Hull")

    # Compact Abrams-derived M10 Booker turret:
    # Trim tall whip antennas above raw Z=3.05, then scale to 77% width, 74% length, 74% height
    _clamp_thin_antennas(turret_base, 3.05)
    tb0 = world_aabb([turret_base])
    tur_cx = (tb0[0] + tb0[1]) * 0.5
    tur_cy = (tb0[2] + tb0[3]) * 0.5
    _scale_around(turret_base, (tur_cx, tur_cy, tb0[4]), 0.77, 0.74, 0.76)
    # Seat turret cleanly on Booker mid-rear deck (turret ring at Y=+0.45, Z=1.60)
    tb1 = world_aabb([turret_base])
    _translate(turret_base, -((tb1[0] + tb1[1]) * 0.5), 0.78 - ((tb1[2] + tb1[3]) * 0.5), 1.58 - tb1[4])
    # Add tucked turret ring collar so rotation never exposes gaps (fits cleanly inside cheeks)
    tdb = DetailBuilder("BookerTurretCollar", get_mat)
    tdb.add_cyl(0.88, 0.16, (0.0, 0.45, 1.62), mat="Steel_Dark", segs=24)
    turret = join_objects([turret_base, tdb.finish()], "Turret")

    # Build crisp original CC0 105mm M35 rifled gun (visibly slimmer than 120mm Abrams gun,
    # with armored mantlet, coax M240C, thermal sleeve, offset bore evacuator & MRS tip)
    tb = world_aabb([turret])
    mantlet_y = tb[2] + 0.12
    gun_z = 2.02
    gdb = DetailBuilder("BookerGun105", get_mat)
    # Compact armored mantlet + rubber recoil collar + coax MG
    gdb.add_box((0.56, 0.42, 0.36), (0.0, mantlet_y + 0.08, gun_z), mat="Paint_Tan", bevel=0.03)
    gdb.add_cyl(0.115, 0.38, (0.0, mantlet_y - 0.18, gun_z), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=14)
    gdb.add_cyl(0.026, 0.46, (0.20, mantlet_y - 0.24, gun_z + 0.04), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=8)
    # Rear barrel section with tan thermal sleeve (length 1.45 m)
    gdb.add_cyl(0.082, 1.45, (0.0, mantlet_y - 0.98, gun_z), rot_deg=(90, 0, 0), mat="Paint_Tan", segs=16, r_top=0.074)
    # Mid-barrel offset bore evacuator / fume extractor (classic M35/L7 105mm signature)
    gdb.add_cyl(0.122, 0.62, (0.0, mantlet_y - 1.98, gun_z + 0.018), rot_deg=(90, 0, 0), mat="Paint_Sand", segs=16, r_top=0.118)
    gdb.add_cyl(0.086, 0.10, (0.0, mantlet_y - 1.65, gun_z + 0.012), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=14)
    gdb.add_cyl(0.082, 0.10, (0.0, mantlet_y - 2.31, gun_z + 0.012), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=14)
    # Slimmer forward 105mm tube (length 1.95 m)
    gdb.add_cyl(0.068, 1.95, (0.0, mantlet_y - 3.30, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=16, r_top=0.056)
    # Muzzle collar + MRS sensor post + dark bore
    tip_y = mantlet_y - 4.30
    gdb.add_cyl(0.070, 0.18, (0.0, tip_y + 0.04, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=14)
    gdb.add_box((0.036, 0.04, 0.11), (0.0, tip_y + 0.06, gun_z + 0.085), mat="Steel_Dark")
    gdb.add_cyl(0.048, 0.04, (0.0, tip_y - 0.06, gun_z), rot_deg=(90, 0, 0), mat="Bore", segs=12)
    gun = gdb.finish()
    gun.name = "Gun"

    normalize_scale_and_ground([hull, turret, gun], target_len_y=8.95)
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    tur_ring_y = (tb[2] + tb[3]) * 0.5 - 0.30
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, tur_ring_y, tb[4])))
    repivot_object(gun, Vector((0.0, gb[3] - 0.15, (gb[4] + gb[5]) * 0.5)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gb[2] - 0.03, (gb[4] + gb[5]) * 0.5), gun)

    cr = (
        "Derived M10 Booker light tank: tracked chassis from 'M2/M3 Bradley' by mansoorsajidp "
        "(Sketchfab, CC BY 4.0) reshaped to ASCOD-2/Ajax proportions with original CC0 front-right "
        "louvered engine deck, sloped glacis & modular skirts; compact angular turret derived from "
        "M1A2 Abrams ('Battle Tank' by vinish.dev + 'Military Landvehicle Kit 1.2' by "
        "britdawgmasterfunk, CC BY 4.0); original CC0 105mm M35 rifled gun with thermal sleeve & "
        "fume extractor. Built for Aegis Protocol."
    )
    return finalize_and_export(
        "m10_booker",
        "m10_booker_turret_hq.glb",
        "m10_booker_turret_lod1.glb",
        0.43,
        cr,
    )


# ---------------------------------------------------------------------------
# 2. Iranian Zulfiqar-3 MBT -> zulfiqar
#    Donors: T-72 Hull & 125mm Gun (jorasketch, CC BY 4.0) + new CC0 angular
#            Abrams-style welded Zulfiqar-3 turret & modular desert skirts
# ---------------------------------------------------------------------------
def build_zulfiqar():
    _reset_scene()
    t72 = _import_donor("t72_turret_hq.glb", keep_names={"Hull", "Gun"}, prefix="T72")
    hull_base = t72["Hull"]
    gun_base = t72["Gun"]

    # Re-shade Russian/Belarusian green to Iranian Army desert sand (Paint_Sand)
    sand_map = {"Paint_Green": "Paint_Sand", "Paint_Olive": "Paint_Sand"}
    _remap_mats(hull_base, sand_map)
    _remap_mats(gun_base, sand_map)

    # Shift T-72 Hull + Gun so hull center sits near Y=0 (T-72 hull was Y[-2.21,+4.77], mid=+1.28)
    _translate(hull_base, 0.0, -1.28, 0.0)
    _translate(gun_base, 0.0, -1.28, 0.0)

    # Add Zulfiqar-3's distinctive flat modular slab side skirts & glacis appliqué armor
    hdb = DetailBuilder("ZulfiqarHullKit", get_mat)
    # Flat slab side skirts hiding upper track run (classic Zulfiqar-3 visual cue)
    for sx in (-1.0, 1.0):
        hdb.add_box((0.11, 6.42, 0.62), (sx * 1.90, 0.02, 0.92), mat="Paint_Sand", bevel=0.02)
        hdb.add_box((0.06, 6.36, 0.14), (sx * 1.92, 0.02, 0.58), mat="Rubber")
        for seg_y in (-2.1, -1.05, 0.0, 1.05, 2.1):
            hdb.add_box((0.14, 0.035, 0.58), (sx * 1.91, seg_y, 0.92), mat="Steel_Dark")
        # Front fender stowage boxes
        hdb.add_box((0.36, 1.05, 0.24), (sx * 1.56, -2.05, 1.38), mat="Paint_Drab", bevel=0.02)
    # Solid turret deck cap at Z=1.36..1.48 so rotating angular turret has zero hull gap
    hdb.add_cyl(1.24, 0.14, (0.0, -0.18, 1.44), mat="Steel_Dark", segs=24)
    hull = join_objects([hull_base, hdb.finish()], "Hull")

    # Build iconic Iranian Zulfiqar-3 welded angular Abrams-style turret (CC0 Blender)
    # Centered around turret ring Y = -0.18, deck Z = 1.46, extending forward to Y=-2.05 and
    # back into a long rectangular rear bustle to Y=+2.35!
    tdb = DetailBuilder("ZulfiqarTurret", get_mat)
    ty = -0.18
    # Main faceted welded turret body: sharp wedge cheeks tapering forward + wide boxy bustle
    _add_prism_loft(
        tdb,
        [
            (
                1.48,
                [
                    (-0.92, ty - 1.88),
                    (0.92, ty - 1.88),
                    (1.66, ty - 0.45),
                    (1.58, ty + 1.05),
                    (1.36, ty + 2.38),
                    (-1.36, ty + 2.38),
                    (-1.58, ty + 1.05),
                    (-1.66, ty - 0.45),
                ],
            ),
            (
                1.92,
                [
                    (-0.84, ty - 1.72),
                    (0.84, ty - 1.72),
                    (1.56, ty - 0.36),
                    (1.50, ty + 1.08),
                    (1.32, ty + 2.42),
                    (-1.32, ty + 2.42),
                    (-1.50, ty + 1.08),
                    (-1.56, ty - 0.36),
                ],
            ),
            (
                2.28,
                [
                    (-0.74, ty - 1.18),
                    (0.74, ty - 1.18),
                    (1.26, ty - 0.18),
                    (1.24, ty + 1.12),
                    (1.18, ty + 2.34),
                    (-1.18, ty + 2.34),
                    (-1.24, ty + 1.12),
                    (-1.26, ty - 0.18),
                ],
            ),
        ],
        mat="Paint_Sand",
        bevel=0.04,
    )
    # Recessed armored gun mantlet shroud block at front
    tdb.add_box((0.82, 0.48, 0.48), (0.0, ty - 1.76, 1.84), mat="Paint_Drab", bevel=0.03)
    # Turret cheek composite armor cheek plates (hugging the wedge cheeks tightly)
    for sx in (-1.0, 1.0):
        tdb.add_box(
            (0.16, 1.32, 0.50),
            (sx * 1.15, ty - 1.04, 1.84),
            rot_deg=(0.0, sx * 12.0, -sx * 26.0),
            mat="Paint_Sand",
            bevel=0.025,
        )
        # Side bustle stowage racks + ammo cans
        tdb.add_box((0.18, 1.32, 0.44), (sx * 1.48, ty + 1.62, 1.88), mat="Paint_Drab", bevel=0.02)
        # Twin 6-tube smoke grenade discharger banks on turret cheeks
        tdb.add_smoke_launcher_bank(
            (sx * 1.54, ty - 0.25, 1.98), yaw_deg=-sx * 14.0, tubes=4, pitch_deg=30.0, mat="Paint_Sand"
        )
    # Rear bustle welded stowage basket packed with gear (signature Abrams/Zulfiqar silhouette)
    tdb.add_bustle_stowage_rack(
        (0.0, ty + 2.66, 1.72), width=2.24, depth=0.66, height=0.52, paint_mat="Paint_Sand", packed=True
    )
    # Roof hatches: gunner laser rangefinder doghouse (right-front), loader hatch (left),
    # commander cupola with periscopes + roof 12.7mm DShK AA MG (right-rear)
    tdb.add_box((0.52, 0.64, 0.30), (0.68, ty - 0.62, 2.38), mat="Paint_Sand", bevel=0.025)
    tdb.add_box((0.30, 0.08, 0.16), (0.68, ty - 0.94, 2.40), mat="Lens")
    tdb.add_cyl(0.36, 0.12, (-0.58, ty + 0.26, 2.32), mat="Paint_Sand", segs=14)
    tdb.add_cyl(0.42, 0.22, (0.62, ty + 0.36, 2.36), mat="Paint_Sand", segs=16)
    tdb.add_cyl(0.36, 0.08, (0.62, ty + 0.36, 2.48), mat="Steel_Dark", segs=16)
    # Panoramic commander sight + crosswind sensor mast
    tdb.add_cyl(0.18, 0.30, (-0.64, ty - 0.48, 2.40), mat="Paint_Drab", segs=12)
    tdb.add_box((0.16, 0.06, 0.12), (-0.64, ty - 0.63, 2.44), mat="Lens")
    tdb.add_cyl(0.028, 0.56, (-0.98, ty + 1.85, 2.54), mat="Steel_Dark", segs=8)
    # Roof DShK 12.7mm MG on commander cupola
    _add_dshk_mg(tdb, (0.62, ty + 0.24, 2.48), yaw_deg=0.0, pitch_deg=5.0)
    # Blow-off ammo roof panels on rear bustle
    tdb.add_box((1.62, 0.96, 0.06), (0.0, ty + 1.62, 2.30), mat="Paint_Drab", bevel=0.01)
    turret = tdb.finish()
    turret.name = "Turret"

    # Align T-72 125mm gun cleanly to the Zulfiqar-3 turret mantlet (Z=1.84, Y_trunnion=ty-1.60)
    gb0 = world_aabb([gun_base])
    _translate(
        gun_base,
        -((gb0[0] + gb0[1]) * 0.5),
        (ty - 1.48) - gb0[3],
        1.84 - ((gb0[4] + gb0[5]) * 0.5),
    )
    gun = gun_base
    gun.name = "Gun"

    normalize_scale_and_ground([hull, turret, gun], target_len_y=9.60)
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (tb[2] + tb[3]) * 0.5 - 0.35, tb[4])))
    repivot_object(gun, Vector((0.0, gb[3] - 0.15, (gb[4] + gb[5]) * 0.5)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gb[2] - 0.03, (gb[4] + gb[5]) * 0.5), gun)

    cr = (
        "Derived Iranian Zulfiqar-3 MBT: T-72 tracked hull & 125mm 2A46 smoothbore gun from "
        "'T-72' by jorasketch (Sketchfab, CC BY 4.0) re-shaded in Iranian desert sand with "
        "modular flat side skirts; original CC0 angular Abrams-style welded Zulfiqar-3 turret "
        "with wedge cheeks, rectangular bustle stowage rack, laser rangefinder, smoke dischargers "
        "& roof DShK 12.7mm MG. Built for Aegis Protocol."
    )
    return finalize_and_export(
        "zulfiqar",
        "zulfiqar_turret_hq.glb",
        "zulfiqar_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 3. Iranian Karrar MBT -> karrar
#    Donors: T-72 Hull (jorasketch, CC BY 4.0) + T-90M Turret base (vinish.dev +
#            britdawgmasterfunk, CC BY 4.0) + new CC0 Karrar heavy ERA skirts,
#            rear slat-cage bustle box, tall RCWS & shrouded 125mm stealth gun
# ---------------------------------------------------------------------------
def build_karrar():
    _reset_scene()
    t72 = _import_donor("t72_turret_hq.glb", keep_names={"Hull"}, prefix="T72")
    t90 = _import_donor("tank_heavy_turret_hq.glb", keep_names={"Turret"}, prefix="T90")

    hull_base = t72["Hull"]
    turret_base = t90["Turret"]

    # Iranian IRGC olive-drab camo (Paint_Drab primary + Paint_Olive accents)
    irgc_map = {
        "Paint_Green": "Paint_Drab",
        "Paint_Olive": "Paint_Drab",
        "Paint_Forest": "Paint_Olive",
    }
    _remap_mats(hull_base, irgc_map)
    _remap_mats(turret_base, irgc_map)

    # Center T-72 hull around Y=0
    _translate(hull_base, 0.0, -1.28, 0.0)

    # Upgrade T-72 hull with heavy Karrar ERA side skirts, glacis ERA bricks, rear slat cages,
    # and twin external rear fuel drums
    hdb = DetailBuilder("KarrarHullArmor", get_mat)
    # Heavy segmented ERA armor panels along hull sides
    for sx in (-1.0, 1.0):
        for i in range(6):
            y_pos = -2.45 + i * 0.96
            hdb.add_box(
                (0.18, 0.88, 0.56),
                (sx * 1.92, y_pos, 0.96),
                mat="Paint_Drab" if i % 2 == 0 else "Paint_Olive",
                bevel=0.02,
            )
            hdb.add_box((0.08, 0.86, 0.14), (sx * 1.94, y_pos, 0.62), mat="Rubber")
        # Rear hull engine-bay side slat cages (Karrar signature)
        _add_slat_panel(hdb, (sx * 1.98, 2.58, 1.08), width=1.42, height=0.62, depth_axis="x", bars=5)
    # Upper glacis Karrar ERA brick array
    for row in range(2):
        for col in range(-3, 4):
            hdb.add_box(
                (0.36, 0.34, 0.11),
                (col * 0.40, -2.85 + row * 0.42, 1.08 + row * 0.18),
                rot_deg=(-22.0, 0.0, 0.0),
                mat="Paint_Olive",
                bevel=0.015,
            )
    # Twin rear external cylindrical fuel drums + rear slat cage
    for sx in (-0.82, 0.82):
        hdb.add_cyl(0.28, 1.12, (sx, 3.66, 1.16), rot_deg=(0, 90, 0), mat="Paint_Drab", segs=14)
        hdb.add_cyl(0.30, 0.06, (sx - 0.32, 3.66, 1.16), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=12)
        hdb.add_cyl(0.30, 0.06, (sx + 0.32, 3.66, 1.16), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=12)
    hdb.add_cyl(1.24, 0.14, (0.0, -0.18, 1.44), mat="Steel_Dark", segs=24)
    hull = join_objects([hull_base, hdb.finish()], "Hull")

    # Convert T-90M turret into Iranian Karrar turret:
    # Trim tall whip antennas above raw Z=3.32, scale cleanly to fit T-72 hull (~3.55 m wide)
    _clamp_thin_antennas(turret_base, 3.32)
    tb0 = world_aabb([turret_base])
    _scale_around(
        turret_base, ((tb0[0] + tb0[1]) * 0.5, (tb0[2] + tb0[3]) * 0.5, tb0[4]), 0.88, 0.84, 0.84
    )
    tb1 = world_aabb([turret_base])
    ty = -0.18
    _translate(turret_base, -((tb1[0] + tb1[1]) * 0.5), (ty + 0.18) - ((tb1[2] + tb1[3]) * 0.5), 1.44 - tb1[4])

    # Add Karrar's unmistakable silhouette upgrades:
    # 1. Oversized rectangular rear bustle ammo compartment wrapped in slat armor
    # 2. Prominent angled side-wedge ERA modules
    # 3. Tall boxy roof-mounted 12.7mm RCWS weapon station + panoramic sight
    tdb = DetailBuilder("KarrarTurretKit", get_mat)
    # Prominent rear bustle ammo box + surrounding RPG slat cage (signature Karrar outline!)
    tdb.add_box((2.16, 1.28, 0.66), (0.0, ty + 2.08, 1.98), mat="Paint_Drab", bevel=0.03)
    tdb.add_box((1.92, 1.10, 0.08), (0.0, ty + 2.08, 2.34), mat="Paint_Olive", bevel=0.01)
    _add_slat_panel(tdb, (0.0, ty + 2.80, 1.98), width=2.36, height=0.68, depth_axis="y", bars=5)
    for sx in (-1.0, 1.0):
        _add_slat_panel(tdb, (sx * 1.22, ty + 2.10, 1.98), width=1.34, height=0.66, depth_axis="x", bars=5)
        # Bold wedge cheek ERA shells (extra-sharp Karrar V-profile, hugged snugly to turret)
        tdb.add_box(
            (0.24, 1.20, 0.54),
            (sx * 1.14, ty - 1.08, 1.84),
            rot_deg=(0.0, sx * 14.0, -sx * 32.0),
            mat="Paint_Olive",
            bevel=0.025,
        )
    # Tall Karrar roof-mounted 12.7mm RCWS station (distinctive right-rear turret silhouette)
    rcws_x, rcws_y, rcws_z = 0.66, ty + 0.62, 2.52
    tdb.add_cyl(0.26, 0.24, (rcws_x, rcws_y, rcws_z), mat="Steel_Dark", segs=12)
    tdb.add_box((0.46, 0.58, 0.36), (rcws_x, rcws_y - 0.04, rcws_z + 0.28), mat="Paint_Drab", bevel=0.025)
    tdb.add_box((0.18, 0.14, 0.18), (rcws_x - 0.26, rcws_y - 0.20, rcws_z + 0.30), mat="Steel_Dark", bevel=0.015)
    tdb.add_box((0.12, 0.05, 0.12), (rcws_x - 0.26, rcws_y - 0.28, rcws_z + 0.30), mat="Lens")
    tdb.add_cyl(0.028, 0.92, (rcws_x + 0.04, rcws_y - 0.72, rcws_z + 0.30), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=10)
    # Left-side commander panoramic EO sight pod
    tdb.add_cyl(0.22, 0.38, (-0.64, ty - 0.28, 2.54), mat="Paint_Olive", segs=12)
    tdb.add_box((0.20, 0.08, 0.16), (-0.64, ty - 0.48, 2.60), mat="Lens")
    turret = join_objects([turret_base, tdb.finish()], "Turret")

    # Build Karrar's signature 125mm 2A46M gun with FULL-LENGTH FACETED THERMAL STEALTH SHROUD!
    tb = world_aabb([turret])
    mantlet_y = tb[2] + 0.16
    gun_z = 1.88
    gdb = DetailBuilder("KarrarShroudedGun", get_mat)
    # Armored mantlet + breech housing
    gdb.add_box((0.72, 0.48, 0.44), (0.0, mantlet_y + 0.10, gun_z), mat="Paint_Drab", bevel=0.03)
    # Iconic Karrar angular octagonal/trapezoidal thermal shroud wrapping the 125mm barrel!
    gdb.add_box((0.25, 2.15, 0.26), (0.0, mantlet_y - 1.12, gun_z), mat="Paint_Drab", bevel=0.05)
    # Raised fume extractor sleeve housing mid-barrel
    gdb.add_box((0.30, 0.72, 0.31), (0.0, mantlet_y - 2.48, gun_z + 0.01), mat="Paint_Olive", bevel=0.06)
    # Forward tapered shrouded barrel + exposed steel muzzle tip
    gdb.add_box((0.20, 1.65, 0.21), (0.0, mantlet_y - 3.60, gun_z), mat="Paint_Drab", bevel=0.045)
    gdb.add_cyl(0.082, 0.62, (0.0, mantlet_y - 4.65, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=16, r_top=0.074)
    # Muzzle collar + MRS sensor + dark bore
    tip_y = mantlet_y - 4.98
    gdb.add_cyl(0.090, 0.16, (0.0, tip_y + 0.06, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=14)
    gdb.add_box((0.04, 0.05, 0.12), (0.0, tip_y + 0.08, gun_z + 0.10), mat="Steel_Dark")
    gdb.add_cyl(0.062, 0.04, (0.0, tip_y - 0.03, gun_z), rot_deg=(90, 0, 0), mat="Bore", segs=12)
    gun = gdb.finish()
    gun.name = "Gun"

    normalize_scale_and_ground([hull, turret, gun], target_len_y=9.90)
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (tb[2] + tb[3]) * 0.5 - 0.42, tb[4])))
    repivot_object(gun, Vector((0.0, gb[3] - 0.15, (gb[4] + gb[5]) * 0.5)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gb[2] - 0.03, (gb[4] + gb[5]) * 0.5), gun)

    cr = (
        "Derived Iranian Karrar MBT: T-72 tracked hull from 'T-72' by jorasketch (Sketchfab, "
        "CC BY 4.0) upgraded with original CC0 Karrar ERA skirts, glacis ERA, rear slat cages & "
        "twin fuel drums; turret derived from T-90M ('Modern Main Battle Tank' by vinish.dev + "
        "'Military Landvehicle Kit 1.2' by britdawgmasterfunk, CC BY 4.0) converted with original "
        "CC0 Karrar slatted rear bustle box, tall roof 12.7mm RCWS & signature faceted thermal-"
        "shrouded 125mm gun. Built for Aegis Protocol."
    )
    return finalize_and_export(
        "karrar",
        "karrar_turret_hq.glb",
        "karrar_turret_lod1.glb",
        0.42,
        cr,
    )


# ---------------------------------------------------------------------------
# 4. Iranian Raad-2 155mm Tracked SPH -> raad2
#    Donors: T-72 Tracked Hull (jorasketch, CC BY 4.0) + M109A7 Rear Artillery
#            Turret & 155mm Gun (Txy2u, CC BY 4.0) reshaped with Raad-2 front
#            travel lock, rear spades, double-baffle brake & DShK cupola
# ---------------------------------------------------------------------------
def build_raad2():
    _reset_scene()
    t72 = _import_donor("t72_turret_hq.glb", keep_names={"Hull"}, prefix="T72")
    pal = _import_donor("m109a7_turret_hq.glb", keep_names={"Turret", "Gun"}, prefix="Pal")

    hull_base = t72["Hull"]
    turret_base = pal["Turret"]
    gun_base = pal["Gun"]

    # Iranian desert-drab two-tone: Paint_Sand chassis/turret + Paint_Drab fittings
    _remap_mats(hull_base, {"Paint_Green": "Paint_Sand", "Paint_Olive": "Paint_Sand"})
    _remap_mats(turret_base, {"Paint_Tan": "Paint_Sand"})
    _remap_mats(gun_base, {"Paint_Tan": "Paint_Sand"})

    # Center T-72 tracked chassis around Y=0, slightly lower/sleeker forward glacis
    _translate(hull_base, 0.0, -1.28, 0.0)
    # Decimate T-72 hull slightly so combined hull + Paladin turret stays comfortably <= 32k tris
    decimate_obj(hull_base, 14500, merge_thresh=0.001)

    # Convert T-72 chassis into Raad-2 SPH hull:
    # - Front-left driver station hood, front-right engine grille
    # - Prominent folding A-frame front gun travel lock (classic SPH cue)
    # - Heavy twin rear hydraulic recoil stabilizer spades at the tail
    hdb = DetailBuilder("Raad2HullKit", get_mat)
    # Solid rear deck platform supporting the aft-mounted artillery turret
    hdb.add_box((3.24, 3.90, 0.24), (0.0, 1.38, 1.44), mat="Paint_Sand", bevel=0.03)
    # Front-right engine louvers + front-left driver hatch
    hdb.add_box((1.05, 1.38, 0.10), (0.72, -1.86, 1.48), mat="Steel_Dark", bevel=0.015)
    for i in range(7):
        hdb.add_box((0.96, 0.07, 0.06), (0.72, -2.42 + i * 0.18, 1.54), mat="Paint_Drab")
    hdb.add_box((0.68, 0.62, 0.16), (-0.72, -2.18, 1.48), mat="Paint_Sand", bevel=0.02)
    hdb.add_box((0.36, 0.08, 0.10), (-0.72, -2.50, 1.50), mat="Lens")
    # Prominent front A-frame gun travel lock welded solidly onto upper glacis
    for sx in (-0.42, 0.42):
        hdb.add_cyl(
            0.052, 0.96, (sx * 0.66, -2.85, 1.48), rot_deg=(-18.0, sx * 20.0, 0.0), mat="Steel_Dark", segs=8
        )
    hdb.add_box((0.46, 0.24, 0.22), (0.0, -2.94, 1.90), mat="Paint_Drab", bevel=0.02)
    # Twin heavy rear recoil stabilizer spades (distinctive Raad-2 / M109 rear silhouette)
    for sx in (-1.18, 1.18):
        hdb.add_box((0.66, 0.44, 0.68), (sx, 3.68, 0.68), rot_deg=(18.0, 0.0, 0.0), mat="Paint_Drab", bevel=0.025)
        hdb.add_cyl(0.065, 0.68, (sx, 3.44, 1.05), rot_deg=(58.0, 0.0, 0.0), mat="Steel_Dark", segs=10)
    # Side mudguard stowage boxes
    for sx in (-1.0, 1.0):
        hdb.add_box((0.32, 1.85, 0.26), (sx * 1.62, -0.55, 1.46), mat="Paint_Drab", bevel=0.02)
    hull = join_objects([hull_base, hdb.finish()], "Hull")

    # Reshape Paladin turret into shorter, angular Iranian Raad-2 rear artillery turret
    # seated cleanly onto the aft T-72 deck
    decimate_obj(turret_base, 9500, merge_thresh=0.001)
    tb0 = world_aabb([turret_base])
    tur_cx = (tb0[0] + tb0[1]) * 0.5
    tur_cy = (tb0[2] + tb0[3]) * 0.5
    _scale_around(turret_base, (tur_cx, tur_cy, tb0[4]), 0.94, 0.84, 0.96)
    tb1 = world_aabb([turret_base])
    # Position turret at aft end of T-72 hull (rear overhang Y ~ +3.65, base seated on deck Z=1.50)
    dy_tur = 1.42 - ((tb1[2] + tb1[3]) * 0.5)
    dz_tur = 1.48 - tb1[4]
    _translate(turret_base, -((tb1[0] + tb1[1]) * 0.5), dy_tur, dz_tur)

    # Add Raad-2 turret differentiators: side stowage baskets, twin recoil recuperator shroud,
    # Iranian roof commander cupola + 12.7mm DShK AA MG
    tb2 = world_aabb([turret_base])
    tdb = DetailBuilder("Raad2TurretKit", get_mat)
    # Side turret stowage baskets (distinctive dark-drab rails along boxy turret sides)
    for sx in (-1.0, 1.0):
        tdb.add_box((0.22, 2.25, 0.42), (sx * 1.68, 1.68, 2.24), mat="Paint_Drab", bevel=0.02)
        tdb.add_rolled_tarp((sx * 1.72, 1.72, 2.54), length=1.65, radius=0.11, rot_deg=(90, 0, 0), mat="Canvas_Tan")
    # Commander cupola + DShK 12.7mm MG seated solidly on right turret roof
    tdb.add_cyl(0.36, 0.28, (0.76, 0.72, tb2[5] - 0.14), mat="Paint_Sand", segs=14)
    _add_dshk_mg(tdb, (0.76, 0.62, tb2[5] - 0.02), yaw_deg=0.0, pitch_deg=6.0)
    # Panoramic artillery direct-fire sight seated flush on left front roof + rear ammo doors
    tdb.add_box((0.28, 0.34, 0.30), (-0.72, 0.56, tb2[5] - 0.12), mat="Paint_Drab", bevel=0.02)
    tdb.add_box((0.18, 0.06, 0.14), (-0.72, 0.38, tb2[5] - 0.10), mat="Lens")
    tdb.add_box((1.55, 0.12, 0.96), (0.0, tb2[3] + 0.02, 2.18), mat="Paint_Drab", bevel=0.02)
    turret = join_objects([turret_base, tdb.finish()], "Turret")

    # Align & upgrade 155mm HM44 gun deeply seated into Raad-2 turret front mantlet
    # (zero air gap even when turret rotates!) with parallel twin recoil recuperators
    gb0 = world_aabb([gun_base])
    _translate(
        gun_base,
        -((gb0[0] + gb0[1]) * 0.5),
        (tb2[2] + 0.96) - gb0[3],
        (tb2[4] + 0.50) - gb0[4],
    )
    gb1 = world_aabb([gun_base])
    breech_p = Vector((0.0, gb1[3] - 0.16, gb1[4] + 0.24))
    tip_p = Vector((0.0, gb1[2] + 0.06, gb1[5] - 0.14))
    gdir = (tip_p - breech_p).normalized()
    pitch_deg = math.degrees(math.atan2(gdir.z, -gdir.y))
    gdb = DetailBuilder("Raad2GunUpgrade", get_mat)
    # Solid armored breech mantlet block bridging gun root cleanly into turret front face
    gdb.add_box((0.78, 0.72, 0.62), (0.0, gb1[3] - 0.04, gb1[4] + 0.26), mat="Paint_Sand", bevel=0.03)
    # Twin side recoil recuperator cylinders flanking gun cradle (parallel to barrel!)
    # Note: cylinder local +Z rotated (90 - pitch_deg) around X aligns with (0, -cos(p), +sin(p))
    for sx in (-0.25, 0.25):
        p_rec = breech_p + gdir * 0.62 + Vector((sx, 0.0, 0.02))
        gdb.add_cyl(0.082, 1.24, p_rec, rot_deg=(90.0 - pitch_deg, 0.0, 0.0), mat="Paint_Drab", segs=12)
        p_cap = breech_p + gdir * 1.26 + Vector((sx, 0.0, 0.02))
        gdb.add_cyl(0.088, 0.08, p_cap, rot_deg=(90.0 - pitch_deg, 0.0, 0.0), mat="Steel_Dark", segs=12)
    gun = join_objects([gun_base, gdb.finish()], "Gun")

    normalize_scale_and_ground([hull, turret, gun], target_len_y=9.65)
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (tb[2] + tb[3]) * 0.5 - 0.15, tb[4])))
    repivot_object(gun, Vector((0.0, gb[3] - 0.22, gb[4] + 0.22)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gb[2] - 0.04, gb[5] - 0.14), gun)

    cr = (
        "Derived Iranian Raad-2 155mm tracked SPH: T-72 tracked chassis from 'T-72' by jorasketch "
        "(Sketchfab, CC BY 4.0) with original CC0 front A-frame travel lock & twin rear recoil "
        "spades; rear artillery turret & 155mm barrel from 'M109A7 Paladin' by Txy2u (Sketchfab, "
        "CC BY 4.0) reshaped and fitted with original CC0 twin recuperators, double-baffle muzzle "
        "brake, side stowage baskets & roof 12.7mm DShK cupola. Built for Aegis Protocol."
    )
    return finalize_and_export(
        "raad2",
        "raad2_turret_hq.glb",
        "raad2_turret_lod1.glb",
        0.42,
        cr,
    )


def _extract_typhoon_wheels(typh_hull, targets, hub_mat="Steel_Dark"):
    """Extracts the 4 crisp round off-road tires+rims from Typhoon-53949 MRAP Hull."""
    # Typhoon wheel centers: FL(-1.10,-1.825,0.585), FR(+1.08,-1.825,0.585),
    # RL(-1.10,+1.355,0.585), RR(+1.08,+1.355,0.585), R=0.58m
    src_centers = {
        "Wheel_FL": (-1.10, -1.825, 0.585),
        "Wheel_FR": (1.08, -1.825, 0.585),
        "Wheel_RL": (-1.10, 1.355, 0.585),
        "Wheel_RR": (1.08, 1.355, 0.585),
    }
    wheels_out = []
    cur_obj = typh_hull
    for wname, (tx, ty_w, tz, target_w, target_d) in targets.items():
        sx_c, sy_c, sz_c = src_centers[wname]
        w, cur_obj = split_mesh_by_predicate(
            cur_obj,
            lambda c, p, cx=sx_c, cy=sy_c, cz=sz_c: (
                abs(c.x - cx) < 0.25 and math.hypot(c.y - cy, c.z - cz) < 0.62
            ),
            wname,
            "TyphRem",
        )
        if w is None:
            raise RuntimeError(f"Failed to extract {wname} from typhoon_mrap_turret_hq.glb")
        wb = world_aabb([w])
        wcx, wcy, wcz = (wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5
        _scale_around(
            w,
            (wcx, wcy, wcz),
            target_w / max(wb[1] - wb[0], 0.05),
            target_d / max(wb[3] - wb[2], 0.05),
            target_d / max(wb[5] - wb[4], 0.05),
        )
        wb2 = world_aabb([w])
        _translate(
            w,
            tx - (wb2[0] + wb2[1]) * 0.5,
            ty_w - (wb2[2] + wb2[3]) * 0.5,
            tz - (wb2[4] + wb2[5]) * 0.5,
        )
        w.data.materials.clear()
        w.data.materials.append(get_mat("Rubber"))
        w.data.materials.append(get_mat(hub_mat))
        w.data.materials.append(get_mat("Steel_Dark"))
        r_outer = target_d * 0.5
        for p in w.data.polygons:
            rad = math.hypot(p.center.y - ty_w, p.center.z - tz)
            if rad < r_outer * 0.30:
                p.material_index = 2
            elif rad < r_outer * 0.56:
                p.material_index = 1
            else:
                p.material_index = 0
        wheels_out.append(w)
    return wheels_out, cur_obj


# ---------------------------------------------------------------------------
# 5. Iranian ZU-23 Technical -> zu23_technical
#    Donors: Twin ZU-23-2 gun from aa_gun_hq.glb (vinish.dev, CC BY 4.0) +
#            4x4 off-road wheels from Typhoon-53949 MRAP (Inmate3108, CC BY 4.0) +
#            original CC0 4x4 military pickup truck body (Land Cruiser 70 / Safir)
# ---------------------------------------------------------------------------
def build_zu23_technical():
    _reset_scene()
    typh = _import_donor("typhoon_mrap_turret_hq.glb", keep_names={"Hull"}, prefix="Typh")
    aagun = _import_donor("aa_gun_hq.glb", keep_names={"aa_gun_mesh"}, prefix="AA")

    # 1. Extract the upper ZU-23-2 rotating twin 23mm autocannon from vinish.dev aa_gun_hq.glb
    #    (discard towed wheels, rubber tires & lower cross-outrigger jacks below Z=0.64)
    aa_raw = aagun["aa_gun_mesh"]
    mat_names = [s.material.name.split(".")[0] if s.material else "" for s in aa_raw.material_slots]

    def _is_zu23_upper(c, p):
        m = mat_names[p.material_index] if p.material_index < len(mat_names) else ""
        if m == "Rubber":
            return False
        if c.z < 0.64:
            return False
        if abs(c.x) > 0.84 or c.y > 1.06:
            return False
        if c.y < -0.82 and c.z < 1.24:
            return False
        return True

    zu_upper, zu_discard = split_mesh_by_predicate(aa_raw, _is_zu23_upper, "ZU23Upper", "ZUDiscard")
    if zu_discard is not None:
        bpy.data.objects.remove(zu_discard, do_unlink=True)
    if zu_upper is None:
        raise RuntimeError("zu23_technical: failed to extract upper ZU-23-2 from aa_gun_hq.glb")

    # Split extracted ZU-23-2 into Gun (elevated twin 23mm barrels + cradle) vs Turret (pedestal,
    # turntable, gunner seat, twin ammo boxes & trunnion cheeks)
    def _is_zu23_barrels(c, p):
        m = mat_names[p.material_index] if p.material_index < len(mat_names) else ""
        if c.z >= 1.46:
            return True
        if m in ("Gun_Metal", "Bore") and c.y < -0.35 and c.z >= 1.15:
            return True
        return False

    zu_gun, zu_tur = split_mesh_by_predicate(zu_upper, _is_zu23_barrels, "Gun", "Turret")
    if zu_gun is None or zu_tur is None:
        raise RuntimeError("zu23_technical: failed to split ZU-23-2 into Turret & Gun")

    # Re-shade ZU-23-2 turret carriage in IRGC olive-drab so it contrasts crisply against sand truck
    _remap_mats(zu_tur, {"Paint_Sand": "Paint_Olive", "Paint_Drab": "Paint_Olive"})
    _remap_mats(zu_gun, {"Paint_Sand": "Paint_Olive", "Paint_Drab": "Paint_Olive"})

    # Scale ZU-23-2 cleanly to realistic 4x4 pickup bed scale (78%) and seat in open rear bed
    # Pickup bed floor is at Z=0.88, Y=[0.30..2.52], center Y=1.42
    tb0 = world_aabb([zu_tur])
    pivot_zu = Vector(((tb0[0] + tb0[1]) * 0.5, (tb0[2] + tb0[3]) * 0.5, tb0[4]))
    for o in (zu_tur, zu_gun):
        _scale_around(o, pivot_zu, 0.78, 0.78, 0.78)
    # Pitch twin 23mm barrels slightly downward (+3 deg around X) and elevate pedestal +0.16 m
    # so twin 23mm barrels soar cleanly ABOVE the pickup cab roof & rollbar with zero clipping!
    gb_pre = world_aabb([zu_gun])
    trunnion_p = Vector((0.0, gb_pre[3] - 0.12, gb_pre[4] + 0.14))
    _rotate_around(zu_gun, trunnion_p, rx_deg=3.0)
    # Translate whole ZU-23-2 mount onto reinforced pedestal in pickup cargo bed (Y=+1.42, Z=1.30)
    tb1 = world_aabb([zu_tur])
    dx_zu = -((tb1[0] + tb1[1]) * 0.5)
    dy_zu = 1.42 - ((tb1[2] + tb1[3]) * 0.5)
    dz_zu = 1.30 - tb1[4]
    _translate(zu_tur, dx_zu, dy_zu, dz_zu)
    _translate(zu_gun, dx_zu, dy_zu, dz_zu)

    # Add solid pedestal column + twin bold side ammo boxes on the Turret so it sits solidly in bed
    zdb = DetailBuilder("ZU23Pedestal", get_mat)
    zdb.add_cyl(0.24, 0.50, (0.0, 1.42, 1.12), mat="Steel_Dark", segs=12)
    zdb.add_cyl(0.46, 0.08, (0.0, 1.42, 0.89), mat="Steel_Dark", segs=16)
    for sx in (-0.54, 0.54):
        zdb.add_box((0.20, 0.44, 0.30), (sx, 1.38, 1.72), mat="Paint_Olive", bevel=0.015)
    zu_tur = join_objects([zu_tur, zdb.finish()], "Turret")

    # 2. Build detailed CC0 4x4 Military Pickup Truck (Toyota Land Cruiser 70 / Safir style)
    #    Dimensions: W=2.04 m, L=5.32 m (Y=-2.66..+2.66), Cab roof Z=1.92 m, Bed floor Z=0.86 m
    pdb = DetailBuilder("PickupBody", get_mat)
    # Heavy ladder chassis frame, axles & underbody skid plate
    for sx in (-0.54, 0.54):
        pdb.add_box((0.12, 4.92, 0.18), (sx, 0.0, 0.56), mat="Steel_Dark")
    pdb.add_box((1.22, 4.45, 0.14), (0.0, 0.08, 0.68), mat="Steel_Dark")
    pdb.add_cyl(0.06, 1.72, (0.0, -1.58, 0.44), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=10)
    pdb.add_cyl(0.06, 1.72, (0.0, 1.52, 0.44), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=10)

    # Bonneted front engine hood & sculpted fenders (Y=-2.56..-0.92)
    _add_prism_loft(
        pdb,
        [
            (0.68, [(-0.98, -2.52), (0.98, -2.52), (0.98, -0.90), (-0.98, -0.90)]),
            (1.24, [(-0.96, -2.50), (0.96, -2.50), (0.96, -0.90), (-0.96, -0.90)]),
            (1.36, [(-0.86, -2.38), (0.86, -2.38), (0.90, -0.90), (-0.90, -0.90)]),
        ],
        mat="Paint_Sand",
        bevel=0.035,
    )
    # Front radiator grille slats, recessed headlights & heavy steel desert bullbar
    pdb.add_box((1.16, 0.08, 0.34), (0.0, -2.53, 1.04), mat="Steel_Dark", bevel=0.01)
    for gz in (0.94, 1.04, 1.14):
        pdb.add_box((1.10, 0.10, 0.03), (0.0, -2.55, gz), mat="Gun_Metal")
    for sx in (-0.74, 0.74):
        pdb.add_box((0.28, 0.08, 0.18), (sx, -2.53, 1.06), mat="Lamp", bevel=0.01)
        pdb.add_box((0.20, 0.14, 0.10), (sx, -2.56, 0.86), mat="Steel_Dark")
    # Steel front bumper & tubular brush guard bullbar
    pdb.add_box((1.96, 0.24, 0.20), (0.0, -2.62, 0.72), mat="Steel_Dark", bevel=0.02)
    pdb.add_box((1.06, 0.07, 0.07), (0.0, -2.68, 1.24), mat="Steel_Dark")
    for sx in (-0.52, 0.52):
        pdb.add_box((0.07, 0.07, 0.54), (sx, -2.68, 0.98), mat="Steel_Dark")
        pdb.add_box((0.44, 0.06, 0.06), (sx * 1.42, -2.66, 1.12), mat="Steel_Dark")

    # Two-door pickup cab with sloped windshield, door windows & roof rack (Y=-0.94..+0.26)
    _add_prism_loft(
        pdb,
        [
            (0.68, [(-0.98, -0.94), (0.98, -0.94), (0.98, 0.26), (-0.98, 0.26)]),
            (1.32, [(-0.98, -0.94), (0.98, -0.94), (0.98, 0.26), (-0.98, 0.26)]),
            (1.94, [(-0.84, -0.62), (0.84, -0.62), (0.86, 0.20), (-0.86, 0.20)]),
        ],
        mat="Paint_Sand",
        bevel=0.035,
    )
    # Sloped windshield pane, rear cab glass & side door windows (Window)
    pdb.add_box((1.52, 0.06, 0.52), (0.0, -0.78, 1.62), rot_deg=(-26.0, 0.0, 0.0), mat="Window")
    pdb.add_box((1.38, 0.06, 0.42), (0.0, 0.24, 1.64), mat="Window")
    for sx in (-1.0, 1.0):
        pdb.add_box((0.06, 0.78, 0.44), (sx * 0.91, -0.24, 1.62), rot_deg=(0.0, -sx * 11.0, 0.0), mat="Window")
        # Side mirrors, door handles & heavy steel side step rock sliders
        pdb.add_box((0.18, 0.08, 0.14), (sx * 1.04, -0.66, 1.44), mat="Steel_Dark", bevel=0.01)
        pdb.add_box((0.18, 1.18, 0.08), (sx * 0.96, -0.34, 0.58), mat="Steel_Dark")
        # Flush rugged fender flares over wheel arches
        for wy in (-1.58, 1.52):
            pdb.add_box((0.12, 0.96, 0.10), (sx * 0.99, wy, 1.02), mat="Steel_Dark", bevel=0.02)
    # Tubular headache rollbar behind cab
    for sx in (-0.84, 0.84):
        pdb.add_cyl(0.04, 0.72, (sx, 0.34, 1.62), mat="Steel_Dark", segs=8)
    pdb.add_cyl(0.04, 1.72, (0.0, 0.34, 1.96), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=8)

    # Open rear pickup cargo bed (Y=+0.28..+2.64) with paneled side walls, tailgate & ammo crates!
    pdb.add_box((1.94, 2.36, 0.16), (0.0, 1.46, 0.80), mat="Paint_Sand", bevel=0.02)
    for sx in (-1.0, 1.0):
        pdb.add_box((0.14, 2.36, 0.56), (sx * 0.92, 1.46, 1.08), mat="Paint_Sand", bevel=0.02)
        # Top tie-down rail on bed sides
        pdb.add_box((0.08, 2.26, 0.06), (sx * 0.92, 1.46, 1.38), mat="Steel_Dark")
        # Rear taillights & rear bumper step
        pdb.add_box((0.14, 0.06, 0.22), (sx * 0.88, 2.64, 1.06), mat="Lamp_Red")
    # Tailgate (reinforced rear panel) + rear steel bumper
    pdb.add_box((1.92, 0.12, 0.54), (0.0, 2.60, 1.08), mat="Paint_Sand", bevel=0.02)
    pdb.add_box((1.96, 0.18, 0.16), (0.0, 2.68, 0.66), mat="Steel_Dark", bevel=0.02)
    # Cargo bed combat clutter: 23mm ammo crates & jerrycans tucked against front bulkhead
    pdb.add_ammo_box((-0.56, 0.64, 1.02), size=(0.42, 0.52, 0.30), mat="Paint_Olive")
    pdb.add_ammo_box((0.56, 0.64, 1.02), size=(0.42, 0.52, 0.30), mat="Paint_Olive")
    pdb.add_jerrycan((-0.68, 2.24, 1.08), mat="Jerrycan")
    pdb.add_jerrycan((0.68, 2.24, 1.08), mat="Jerrycan")
    pickup_body = pdb.finish()

    # 3. Fit the 4 clean circular off-road wheels extracted from Typhoon-53949 MRAP
    wheel_targets = {
        "Wheel_FL": (-0.90, -1.58, 0.44, 0.30, 0.88),
        "Wheel_FR": (0.90, -1.58, 0.44, 0.30, 0.88),
        "Wheel_RL": (-0.90, 1.52, 0.44, 0.30, 0.88),
        "Wheel_RR": (0.90, 1.52, 0.44, 0.30, 0.88),
    }
    wheels_out, typh_rem = _extract_typhoon_wheels(typh["Hull"], wheel_targets, hub_mat="Steel_Dark")
    if typh_rem is not None:
        bpy.data.objects.remove(typh_rem, do_unlink=True)

    hull = join_objects([pickup_body] + wheels_out, "Hull")
    all_parts = [hull, zu_tur, zu_gun]
    normalize_scale_and_ground(all_parts, target_len_y=5.40)
    for o in all_parts:
        fix_outward_normals(o, weld_dist=0.0005)
    orient_faces_outward_raycast(zu_tur)
    orient_faces_outward_raycast(zu_gun)

    tb = world_aabb([zu_tur])
    gb = world_aabb([zu_gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(zu_tur, Vector((0.0, (tb[2] + tb[3]) * 0.5, tb[4])))
    repivot_object(zu_gun, Vector((0.0, gb[3] - 0.10, gb[4] + 0.14)))
    parent_keep_world(zu_tur, hull)
    parent_keep_world(zu_gun, zu_tur)
    add_empty("Muzzle", (0.0, gb[2] - 0.04, gb[5] - 0.06), zu_gun)

    cr = (
        "Derived Iranian ZU-23 Technical: twin ZU-23-2 23mm autocannon & rotating mount extracted "
        "from 'Twin Anti Aircraft Gun' by vinish.dev (CC BY 4.0); 4x4 off-road wheels from "
        "'Typhoon-53949 MRAP' by Inmate (Inmate3108, Sketchfab, CC BY 4.0); original CC0 bonneted "
        "4x4 military pickup truck chassis, bullbar, cab, rollbar & open cargo bed with ammo "
        "crates. Built for Aegis Protocol."
    )
    return finalize_and_export(
        "zu23_technical",
        "zu23_technical_turret_hq.glb",
        "zu23_technical_turret_lod1.glb",
        0.43,
        cr,
    )


# ---------------------------------------------------------------------------
# 6. Iranian Boragh Tracked IFV -> boragh_ifv
#    Donors: BMP-3 Amphibious Tracked Hull (Lampi / lampilamp, CC BY 4.0)
#            reshaped to sleeker BMP-1/Boragh profile + new CC0 1-man Boragh
#            turret, 23mm autocannon & side-mounted Toophan ATGM launcher pod
# ---------------------------------------------------------------------------
def build_boragh_ifv():
    _reset_scene()
    bmp = _import_donor("ifv_ru_turret_hq.glb", keep_names={"Hull"}, prefix="BMP3")
    hull_base = bmp["Hull"]

    # Re-shade Russian Paint_Green to Iranian olive-drab (Paint_Drab)
    _remap_mats(hull_base, {"Paint_Green": "Paint_Drab", "Paint_Olive": "Paint_Drab"})

    # Reshape BMP-3 hull to narrower, sleeker BMP-1 / Boragh proportions (W~2.92m, L~6.72m, H~1.68m).
    # Keep full BMP-3 roadwheel resolution intact (26k LOD0, well <= 40k).
    _scale_around(hull_base, (0.0, 0.0, 0.0), 0.94, 0.95, 0.90)

    # Add Boragh / BMP-1 signature hull details:
    # - Steep chisel nose wave-deflector trim vane
    # - Front-right ribbed engine intake/exhaust deck sitting flush on the sloped glacis
    # - Side appliqué skirt plates + twin rear troop roof hatches & rear troop doors
    hdb = DetailBuilder("BoraghHullKit", get_mat)
    # Solid turret deck collar
    hdb.add_cyl(0.84, 0.14, (0.0, -0.32, 1.66), mat="Steel_Dark", segs=20)
    # Chisel front wave-deflector trim vane
    hdb.add_box((2.24, 0.08, 0.32), (0.0, -3.24, 1.18), rot_deg=(28.0, 0.0, 0.0), mat="Paint_Sand", bevel=0.015)
    # Front-right BMP-1 ribbed engine louvers (flush with inward-sloping glacis!)
    hdb.add_box((0.86, 1.28, 0.07), (0.44, -2.02, 1.48), rot_deg=(7.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.01)
    for i in range(7):
        ly = -2.56 + i * 0.18
        lz = 1.45 + i * 0.022
        hdb.add_box((0.78, 0.06, 0.045), (0.44, ly, lz), rot_deg=(7.0, 0.0, 0.0), mat="Paint_Drab")
    # Front-left driver & commander tandem hatches seated flush on sloped nose deck
    hdb.add_cyl(0.28, 0.09, (-0.54, -2.26, 1.48), rot_deg=(7.0, 0.0, 0.0), mat="Paint_Drab", segs=12)
    hdb.add_cyl(0.28, 0.09, (-0.54, -1.58, 1.62), mat="Paint_Drab", segs=12)
    # Rear troop compartment roof hatches (twin rectangular hatches) & rear troop doors
    for sx in (-0.56, 0.56):
        hdb.add_box((0.68, 1.18, 0.08), (sx, 1.82, 1.72), mat="Paint_Sand", bevel=0.015)
        hdb.add_box((0.76, 0.10, 0.88), (sx * 0.88, 3.36, 1.16), mat="Paint_Drab", bevel=0.02)
        # Side armor mudguard skirts & firing port vision blocks
        hdb.add_box((0.08, 5.75, 0.42), (sx * 1.48, 0.02, 0.96), mat="Paint_Drab", bevel=0.015)
        for fy in (0.95, 1.75, 2.55):
            hdb.add_box((0.06, 0.16, 0.12), (sx * 1.38, fy, 1.46), mat="Steel_Dark")
    hull = join_objects([hull_base, hdb.finish()], "Hull")

    # Build authentic Boragh compact 1-man conical/angular turret + 23mm autocannon + Toophan ATGM!
    ty = -0.32
    tdb = DetailBuilder("BoraghTurret", get_mat)
    # Low-profile sloped octagonal/conical BMP-1/Boragh turret
    _add_prism_loft(
        tdb,
        [
            (
                1.68,
                [
                    (-0.56, ty - 0.86),
                    (0.56, ty - 0.86),
                    (0.88, ty - 0.22),
                    (0.86, ty + 0.52),
                    (0.60, ty + 0.94),
                    (-0.60, ty + 0.94),
                    (-0.86, ty + 0.52),
                    (-0.88, ty - 0.22),
                ],
            ),
            (
                2.24,
                [
                    (-0.42, ty - 0.66),
                    (0.42, ty - 0.66),
                    (0.68, ty - 0.16),
                    (0.66, ty + 0.44),
                    (0.48, ty + 0.78),
                    (-0.48, ty + 0.78),
                    (-0.66, ty + 0.44),
                    (-0.68, ty - 0.16),
                ],
            ),
        ],
        mat="Paint_Drab",
        bevel=0.035,
    )
    # Top gunner hatch, periscope ring & rear turret stowage box
    tdb.add_cyl(0.32, 0.10, (-0.10, ty + 0.14, 2.26), mat="Paint_Sand", segs=12)
    tdb.add_box((0.36, 0.22, 0.18), (0.30, ty - 0.36, 2.30), mat="Steel_Dark", bevel=0.015)
    tdb.add_box((0.20, 0.06, 0.12), (0.30, ty - 0.48, 2.30), mat="Lens")
    tdb.add_box((0.92, 0.34, 0.34), (0.0, ty + 0.96, 1.98), mat="Paint_Sand", bevel=0.02)
    # Twin 3-tube smoke grenade launchers on turret sides
    for sx in (-1.0, 1.0):
        tdb.add_smoke_launcher_bank(
            (sx * 0.74, ty + 0.12, 2.02), yaw_deg=-sx * 18.0, tubes=3, pitch_deg=32.0, mat="Paint_Drab"
        )
    # Signature side-mounted Toophan (TOW-style) ATGM tube launcher on right turret cheek!
    tdb.add_box((0.26, 0.14, 0.22), (0.82, ty - 0.08, 2.12), mat="Steel_Dark", bevel=0.01)
    # Elevated Toophan missile launch tube (pitched +8 deg UP: rot_x = 82 deg!)
    atgm_pitch = 8.0
    atgm_rad = math.radians(atgm_pitch)
    atgm_dir = Vector((0.0, -math.cos(atgm_rad), math.sin(atgm_rad)))
    atgm_c = Vector((0.98, ty - 0.14, 2.24))
    tdb.add_cyl(0.095, 1.38, atgm_c, rot_deg=(90.0 - atgm_pitch, 0.0, 0.0), mat="Paint_Olive", segs=12)
    tdb.add_cyl(
        0.118, 0.20, atgm_c - atgm_dir * 0.72, rot_deg=(90.0 - atgm_pitch, 0.0, 0.0), mat="Steel_Dark", segs=12, r_top=0.095
    )
    tdb.add_cyl(
        0.075, 0.05, atgm_c + atgm_dir * 0.70, rot_deg=(90.0 - atgm_pitch, 0.0, 0.0), mat="Bore", segs=10
    )
    tdb.add_box((0.20, 0.28, 0.20), (0.80, ty - 0.26, 2.34), mat="Paint_Sand", bevel=0.015)
    tdb.add_box((0.14, 0.05, 0.12), (0.80, ty - 0.41, 2.34), mat="Lens")
    turret = tdb.finish()
    turret.name = "Turret"

    # Build 23mm autocannon + coaxial 7.62mm PKT Gun
    mantlet_y = ty - 0.78
    gun_z = 1.98
    gdb = DetailBuilder("BoraghGun23", get_mat)
    # Armored gun mantlet + dust boot
    gdb.add_box((0.46, 0.34, 0.30), (0.0, mantlet_y + 0.06, gun_z), mat="Paint_Sand", bevel=0.025)
    gdb.add_cyl(0.072, 0.48, (0.0, mantlet_y - 0.28, gun_z), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=12)
    # 23mm fluted/stepped autocannon barrel (~2.05 m total overhang) + conical flash hider
    gdb.add_cyl(0.044, 1.48, (0.0, mantlet_y - 1.24, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=12, r_top=0.036)
    gdb.add_cyl(0.036, 0.22, (0.0, mantlet_y - 2.08, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=12, r_top=0.052)
    gdb.add_cyl(0.032, 0.03, (0.0, mantlet_y - 2.20, gun_z), rot_deg=(90, 0, 0), mat="Bore", segs=8)
    # Coaxial 7.62mm PKT barrel beside main cannon
    gdb.add_cyl(0.018, 0.62, (-0.16, mantlet_y - 0.38, gun_z), rot_deg=(90, 0, 0), mat="Gun_Metal", segs=8)
    gun = gdb.finish()
    gun.name = "Gun"

    normalize_scale_and_ground([hull, turret, gun], target_len_y=6.85)
    for o in (hull, turret, gun):
        fix_outward_normals(o, weld_dist=0.0005)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (tb[2] + tb[3]) * 0.5 - 0.05, tb[4])))
    repivot_object(gun, Vector((0.0, gb[3] - 0.14, (gb[4] + gb[5]) * 0.5)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gb[2] - 0.03, (gb[4] + gb[5]) * 0.5), gun)
    # Marker empty so VehicleSilhouettes skips any generic fallback TOW box
    add_empty("IfvAtgmPod", (0.98, ty - 0.14, 2.24), turret)

    cr = (
        "Derived Iranian Boragh tracked IFV: low-slung amphibious tracked hull from 'BMP-3' by "
        "Lampi (lampilamp, Sketchfab, CC BY 4.0) reshaped to BMP-1/Boragh proportions with "
        "original CC0 chisel trim vane, front-right engine louvers & twin rear troop hatches; "
        "original CC0 compact 1-man conical turret with 23mm autocannon, coax PKT & side-mounted "
        "Toophan ATGM tube launcher. Built for Aegis Protocol."
    )
    return _finalize_exact_lod1(
        "boragh_ifv",
        "boragh_ifv_turret_hq.glb",
        "boragh_ifv_turret_lod1.glb",
        0.44,
        cr,
    )


def _finalize_exact_lod1(role, hq_name, lod1_name, lod1_ratio, copyright_text):
    """Same pipeline as finalize_and_export, but collapses LOD1 cleanly to lod1_ratio without
    aggressive 5-deg planar dissolve overshooting below 35% on multi-material BMP-3 hulls."""
    mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]
    for o in mesh_objs:
        split_sharp_edges(o, 42.0)
    mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]
    bake_cross_part_color0(mesh_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(mesh_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    tris_hq = total_tris(mesh_objs)
    if tris_hq > 40000:
        raise RuntimeError(f"{role} LOD0 exceeded 40k tris ({tris_hq})")

    hq_path = VEHICLES_DIR / hq_name
    export_scene_glb(hq_path, copyright_text)

    for o in mesh_objs:
        cur = count_tris(o)
        if cur < 80:
            continue
        target_t = max(40, int(cur * lod1_ratio))
        for thresh in (0.0001, 0.001, 0.004, 0.012, 0.020):
            if count_tris(o) <= int(cur * (lod1_ratio + 0.05)):
                break
            decimate_obj(o, target_t, merge_thresh=thresh)
        split_sharp_edges(o, 44.0)

    mesh_objs = [o for o in bpy.data.objects if o.type == "MESH"]
    bake_cross_part_color0(mesh_objs)
    proxies = encode_lod1_atlas_and_shadow_proxies(mesh_objs)
    tris_lod1 = total_tris(mesh_objs)
    sh_tris = total_tris(proxies)

    lod1_path = VEHICLES_DIR / lod1_name
    export_scene_glb(lod1_path, copyright_text)

    hq_rel = f"assets/models/vehicles/{hq_name}"
    lod1_rel = f"assets/models/vehicles/{lod1_name}"
    write_prefab(role, hq_rel, lod1_rel)
    pct = 100.0 * tris_lod1 / max(tris_hq, 1)
    nodes = sorted(o.name for o in bpy.data.objects)
    print(
        f"OK {role:20s} | HQ={tris_hq:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={tris_lod1:5d} ({pct:4.1f}% +{sh_tris}sh, {lod1_path.stat().st_size//1024:4d}KB) "
        f"| size_m={size_gltf} | nodes={nodes}"
    )
    return {
        "role": role,
        "path": f"res://{hq_rel}",
        "lod1": f"res://{lod1_rel}",
        "prefab": f"res://assets/models/vehicles/prefabs/{role}.tscn",
        "size_m": size_gltf,
        "tris_hq": tris_hq,
        "tris_lod1": tris_lod1,
        "lod1_pct": round(pct, 1),
    }


# ---------------------------------------------------------------------------
# 7. Iranian Toofan 4x4 MRAP -> toufan_mrap
#    Donors: Typhoon-53949 V-hull underbody & 4x4 off-road wheels (Inmate3108,
#            CC BY 4.0) + original CC0 bonneted Toofan MRAP armored cabin,
#            sloped engine hood, bullbar, snorkel, rear spare tire & hexagonal
#            open-top armored 12.7mm DShK roof turret
# ---------------------------------------------------------------------------
def build_toufan_mrap():
    _reset_scene()
    typh = _import_donor("typhoon_mrap_turret_hq.glb", keep_names={"Hull"}, prefix="Typh")
    typh_hull = typh["Hull"]

    # Extract the 4 crisp round 4x4 MRAP wheels cleanly FIRST, then keep the heavy V-hull
    # underbody chassis frame (Z < 0.96, |X| < 0.85) so Toofan inherits authentic MRAP
    # running gear while the entire visible body is the iconic BONNETED Iranian Toofan MRAP!
    wheel_targets = {
        "Wheel_FL": (-1.14, -1.88, 0.61, 0.42, 1.22),
        "Wheel_FR": (1.14, -1.88, 0.61, 0.42, 1.22),
        "Wheel_RL": (-1.14, 1.72, 0.61, 0.42, 1.22),
        "Wheel_RR": (1.14, 1.72, 0.61, 0.42, 1.22),
    }
    wheels_out, typh_rem = _extract_typhoon_wheels(typh_hull, wheel_targets, hub_mat="Paint_Sand")
    under_part, rest_part = split_mesh_by_predicate(
        typh_rem,
        lambda c, p: c.z < 0.96 and abs(c.x) < 0.86 and -2.35 < c.y < 2.35,
        "ToofanUnderbody",
        "TyphDiscard",
    )
    if rest_part is not None:
        bpy.data.objects.remove(rest_part, do_unlink=True)
    if under_part is not None:
        _remap_mats(under_part, {"Paint_Olive": "Steel_Dark"})
        _scale_around(under_part, (0.0, 0.0, 0.45), 0.92, 1.04, 0.95)

    # Build unmistakable Iranian Toofan 4x4 MRAP body (Streit Typhoon / Cougar bonneted silhouette):
    # W ~ 2.66 m, L ~ 6.32 m (Y=-3.16..+3.16), Cabin roof Z = 2.64 m
    mdb = DetailBuilder("ToofanBody", get_mat)

    # 1. V-shaped armored lower blast hull (Z=0.62..1.38)
    _add_prism_loft(
        mdb,
        [
            (0.62, [(-0.52, -2.50), (0.52, -2.50), (0.52, 2.65), (-0.52, 2.65)]),
            (1.18, [(-1.16, -2.88), (1.16, -2.88), (1.16, 2.82), (-1.16, 2.82)]),
            (1.42, [(-1.24, -2.92), (1.24, -2.92), (1.24, 2.82), (-1.24, 2.82)]),
        ],
        mat="Paint_Sand",
        bevel=0.03,
    )

    # 2. Iconic BONNETED sloped forward engine hood (Y=-2.98..-1.18, Z=1.34..2.06)
    _add_prism_loft(
        mdb,
        [
            (1.36, [(-1.18, -2.96), (1.18, -2.96), (1.22, -1.16), (-1.22, -1.16)]),
            (1.86, [(-1.04, -2.90), (1.04, -2.90), (1.18, -1.16), (-1.18, -1.16)]),
            (2.04, [(-0.86, -2.68), (0.86, -2.68), (1.06, -1.16), (-1.06, -1.16)]),
        ],
        mat="Paint_Sand",
        bevel=0.04,
    )
    # Armored louvered radiator grille, recessed headlights & heavy steel front bullbar
    mdb.add_box((1.34, 0.12, 0.50), (0.0, -2.95, 1.56), mat="Steel_Dark", bevel=0.015)
    for gz in (1.38, 1.50, 1.62, 1.74):
        mdb.add_box((1.26, 0.14, 0.04), (0.0, -2.97, gz), mat="Gun_Metal")
    for sx in (-0.88, 0.88):
        mdb.add_box((0.26, 0.10, 0.18), (sx, -2.95, 1.48), mat="Lamp", bevel=0.01)
    # Heavy front angled steel bumper + brush guard bullbar + tow shackles
    mdb.add_box((2.46, 0.34, 0.32), (0.0, -3.04, 1.06), mat="Steel_Dark", bevel=0.025)
    mdb.add_box((1.36, 0.09, 0.09), (0.0, -3.14, 1.78), mat="Steel_Dark")
    for sx in (-0.64, 0.64):
        mdb.add_box((0.09, 0.09, 0.72), (sx, -3.14, 1.44), mat="Steel_Dark")
        mdb.add_box((0.18, 0.24, 0.16), (sx * 1.15, -3.18, 1.04), mat="Gun_Metal")

    # 3. Tall angular armored crew & troop compartment (Y=-1.26..+2.86, Z=1.36..2.62)
    _add_prism_loft(
        mdb,
        [
            (1.36, [(-1.26, -1.26), (1.26, -1.26), (1.26, 2.84), (-1.26, 2.84)]),
            (2.04, [(-1.26, -1.26), (1.26, -1.26), (1.26, 2.84), (-1.26, 2.84)]),
            (2.62, [(-1.12, -0.92), (1.12, -0.92), (1.14, 2.74), (-1.14, 2.74)]),
        ],
        mat="Paint_Sand",
        bevel=0.04,
    )
    # Split armored windshield with thick center pillar & overhanging visor brow
    for sx in (-0.54, 0.54):
        mdb.add_box((0.88, 0.08, 0.46), (sx, -1.10, 2.30), rot_deg=(-26.0, 0.0, 0.0), mat="Window")
    mdb.add_box((0.14, 0.12, 0.52), (0.0, -1.12, 2.30), rot_deg=(-26.0, 0.0, 0.0), mat="Paint_Sand")
    mdb.add_box((2.16, 0.26, 0.08), (0.0, -1.14, 2.58), rot_deg=(12.0, 0.0, 0.0), mat="Steel_Dark")
    # Armored side windows with firing ports + heavy flared fenders + side stowage bins & steps
    for sx in (-1.0, 1.0):
        # Cab door window + 2 armored troop compartment gun-port windows (flush with inward slope!)
        for wy, ww in ((-0.52, 0.66), (0.58, 0.48), (1.68, 0.48)):
            mdb.add_box((0.06, ww, 0.34), (sx * 1.20, wy, 2.26), rot_deg=(0.0, -sx * 12.0, 0.0), mat="Window")
            # Steel gun-port bezel & firing hatch below window
            mdb.add_box((0.08, ww + 0.08, 0.06), (sx * 1.23, wy, 2.08), mat="Steel_Dark")
            mdb.add_cyl(0.065, 0.06, (sx * 1.26, wy, 1.88), rot_deg=(0, 90, 0), mat="Steel_Dark", segs=8)
        # Trapezoidal armored wheel-arch fenders (front & rear)
        for wy in (-1.88, 1.72):
            mdb.add_box((0.36, 1.52, 0.14), (sx * 1.18, wy, 1.40), mat="Paint_Drab", bevel=0.02)
        # Mid-body armored battery/tool bin + crew boarding step bar
        mdb.add_box((0.26, 1.72, 0.46), (sx * 1.14, -0.08, 1.06), mat="Paint_Drab", bevel=0.02)
        mdb.add_box((0.18, 1.66, 0.08), (sx * 1.24, -0.08, 0.72), mat="Steel_Dark")
        # Rear taillights & roof stowage rail
        mdb.add_box((0.18, 0.08, 0.24), (sx * 1.02, 2.86, 1.54), mat="Lamp_Red")
        mdb.add_box((0.06, 2.10, 0.14), (sx * 1.06, 1.52, 2.70), mat="Steel_Dark")
    # Right A-pillar tall desert air-intake snorkel (classic MRAP detail)
    mdb.add_cyl(0.085, 1.38, (1.28, -1.26, 1.98), mat="Steel_Dark", segs=10)
    mdb.add_box((0.22, 0.22, 0.20), (1.28, -1.26, 2.70), mat="Steel_Dark", bevel=0.02)
    # Rear troop door + side-hinged rear roof ladder + spare wheel bracket
    mdb.add_box((1.12, 0.10, 1.36), (-0.18, 2.85, 1.84), mat="Paint_Drab", bevel=0.02)
    # Externally mounted rear spare off-road tire (iconic Toofan/MRAP silhouette)
    mdb.add_cyl(0.54, 0.32, (0.48, 3.04, 1.78), rot_deg=(90, 0, 0), mat="Rubber", segs=18)
    mdb.add_cyl(0.28, 0.34, (0.48, 3.04, 1.78), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=14)
    # Roof turret ring base
    mdb.add_cyl(0.72, 0.10, (0.0, -0.18, 2.64), mat="Steel_Dark", segs=18)
    mrap_body = mdb.finish()

    hull_parts = [mrap_body] + wheels_out
    if under_part is not None:
        hull_parts.append(under_part)
    hull = join_objects(hull_parts, "Hull")

    # 5. Build Toofan's signature open-top hexagonal armored roof gun turret + 12.7mm DShK HMG!
    ty = -0.18
    tz_base = 2.66
    tdb = DetailBuilder("ToofanTurret", get_mat)
    # 6 angled armored shield plates forming an open-top hexagonal gunner turret
    n_sides = 6
    r_bot, r_top = 0.72, 0.62
    h_shield = 0.56
    for i in range(n_sides):
        ang = math.radians(i * 60.0 + 30.0)
        nx, ny = math.cos(ang), math.sin(ang)
        cx_p = nx * ((r_bot + r_top) * 0.5)
        cy_p = ty + ny * ((r_bot + r_top) * 0.5)
        yaw_p = math.degrees(ang) + 90.0
        tdb.add_box(
            (0.76, 0.08, h_shield),
            (cx_p, cy_p, tz_base + h_shield * 0.5),
            rot_deg=(10.0, 0.0, yaw_p),
            mat="Paint_Sand",
            bevel=0.015,
        )
        # Flush armored vision glass port on front 3 shields (pushed strictly along outward normal)
        if ny < -0.2:
            tdb.add_box(
                (0.28, 0.04, 0.14),
                (cx_p + nx * 0.035, cy_p + ny * 0.035, tz_base + h_shield * 0.62),
                rot_deg=(10.0, 0.0, yaw_p),
                mat="Window",
            )
    # Turret base ring floor + open rear armored roof hatch swung cleanly behind gunner
    tdb.add_cyl(0.68, 0.08, (0.0, ty, tz_base + 0.04), mat="Steel_Dark", segs=18)
    tdb.add_box(
        (0.68, 0.48, 0.06),
        (0.0, ty + 0.68, tz_base + h_shield + 0.10),
        rot_deg=(-35.0, 0.0, 0.0),
        mat="Paint_Drab",
        bevel=0.01,
    )
    turret = tdb.finish()
    turret.name = "Turret"

    # 12.7mm DShK HMG mounted at forward rim of hexagonal turret
    gdb = DetailBuilder("ToofanDShK", get_mat)
    _add_dshk_mg(gdb, (0.0, ty - 0.42, tz_base + 0.30), yaw_deg=0.0, pitch_deg=3.0)
    gun = gdb.finish()
    gun.name = "Gun"

    all_parts = [hull, turret, gun]
    normalize_scale_and_ground(all_parts, target_len_y=6.35)
    for o in all_parts:
        fix_outward_normals(o, weld_dist=0.0005)

    tb = world_aabb([turret])
    gb = world_aabb([gun])
    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (tb[2] + tb[3]) * 0.5, tb[4])))
    repivot_object(gun, Vector((0.0, gb[3] - 0.20, (gb[4] + gb[5]) * 0.5)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    add_empty("Muzzle", (0.0, gb[2] - 0.03, (gb[4] + gb[5]) * 0.5), gun)

    cr = (
        "Derived Iranian Toofan 4x4 MRAP: V-hull armored underbody & 4x4 off-road wheels from "
        "'Typhoon-53949 MRAP' by Inmate (Inmate3108, Sketchfab, CC BY 4.0); original CC0 bonneted "
        "Toofan MRAP armored hood & cabin, front bullbar, desert snorkel, rear spare tire & "
        "open-top hexagonal armored turret with 12.7mm DShK HMG. Built for Aegis Protocol."
    )
    return finalize_and_export(
        "toufan_mrap",
        "toufan_mrap_turret_hq.glb",
        "toufan_mrap_turret_lod1.glb",
        0.43,
        cr,
    )


BUILDERS = {
    "m10_booker": build_m10_booker,
    "zulfiqar": build_zulfiqar,
    "karrar": build_karrar,
    "raad2": build_raad2,
    "zu23_technical": build_zu23_technical,
    "boragh_ifv": build_boragh_ifv,
    "toufan_mrap": build_toufan_mrap,
}


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    only = None
    if "--only" in argv:
        idx = argv.index("--only")
        if idx + 1 < len(argv):
            only = {r.strip() for r in argv[idx + 1].split(",") if r.strip()}

    results = {}
    if META_OUT.exists():
        try:
            results = json.loads(META_OUT.read_text())
        except Exception:
            results = {}

    for role, fn in BUILDERS.items():
        if only is not None and role not in only:
            continue
        print(f"\n=== Building derived vehicle: {role} ===")
        results[role] = fn()

    META_OUT.parent.mkdir(parents=True, exist_ok=True)
    META_OUT.write_text(json.dumps(results, indent=2))
    print(f"\nWrote metadata to {META_OUT}")


if __name__ == "__main__":
    main()
