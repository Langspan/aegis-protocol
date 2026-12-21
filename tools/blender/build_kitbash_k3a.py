#!/usr/bin/env python3
"""Headless Blender 5.3 kitbash pipeline for Pass K3A — 14 derived China & India
vehicle and aircraft models built strictly from already-committed CC BY 4.0 repo
donors plus original CC0 Blender hard-surface geometry.

Built roles (LOD0 <= 40k tris, LOD1 35-55% + ShadowProxy, +Z forward, ground origin):
  China (6):
    1. dongfeng_mengshi - PLA CSK-181 4x4 armored utility scout (12.7 mm QJZ-89 cupola)
    2. zbd04a           - PLA ZBD-04A tracked IFV (angular turret, 100 mm + 30 mm twin barrels)
    3. pgz09            - PLA PGZ-09 tracked twin-35 mm SPAAG (front dish + spinning AaRadarBar)
    4. pcl181           - PLA PCL-181 6x6 truck 155 mm L/52 SPH (split-roof cab + rear spades)
    5. phl16            - PLA PHL-16 8x8 heavy MLRS (two big 370 mm 2x2 modular pods)
    6. wing_loong       - CAIG Wing Loong II MALE UCAV (upturned winglets, V-tail, PusherProp)
  India (8):
    7. kalyani_m4       - Indian Kalyani M4 4x4 armored scout (short-nose flat-floor MRAP)
    8. abhay_ifv        - Indian BMP-2 Sarath tracked IFV (ribbed glacis, 30 mm + Konkurs-M)
    9. arjun_mk1a       - Indian Arjun Mk-1A MBT (7-wheel hull, huge boxy Kanchan turret, 120 mm)
   10. k9_vajra         - Indian K9 Vajra-T desert-tan 155 mm L/52 SPH (K9 family + AC unit)
   11. pinaka_mlrs      - Indian Pinaka Mk-II 8x8 Tatra truck MLRS (2+2 axles, two 6-tube pods)
   12. akash_sam        - Indian Akash tracked mobile SAM (three ramjet missiles on tilted rail)
   13. prachand_heli    - Indian HAL LCH Prachand light attack heli (slim tandem, Main/Tail_Rotor)
   14. tejas_mk1a       - Indian HAL Tejas Mk-1A compact single-engine tailless compound-delta jet

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b \
    -P tools/blender/build_kitbash_k3a.py -- [--only role1,role2]
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_kitbash_k1a_aircraft import (
    _box_air,
    _build_fin,
    _build_missile,
    _build_wing_pair,
    _cyl_air,
    _import_donor_nodes,
    _loft_fuselage,
    _reposition_prop,
    _sphere_air,
)
from build_kitbash_k2a import (
    _add_155mm_barrel,
    _add_autocannon_barrel,
    _add_cyl_p0_p1,
    _add_prism_loft,
    _add_rcws_mg,
    _add_rear_spades,
    _add_travel_lock,
    _extract_tracked_running_gear,
    _finalize_k2a,
    _shift_objs,
)
from build_kitbash_k2b import (
    _add_flush_quad,
    _add_stabilizer_jacks,
    _box,
    _cyl,
    _extract_typhoon_wheel_template,
    _finalize_vehicle,
    _import_donor,
    _place_wheels_from_template,
    _recenter_ground,
    _reset_scene,
    _rotate_objs_about,
)
from process_realmodels1_aircraft import _add_team_wing_stripes, _level_coaxial_rotor
from process_realmodels4_b import _build_scale_aware_lod1_and_proxy
from process_sketchfab_aircraft import (
    AIR_MATS,
    assign_air_mat,
    build_aircraft_lod1_and_proxy,
    get_air_mat,
)
from process_sketchfab_vehicles import (
    add_empty,
    bake_cross_part_color0,
    count_tris,
    decimate_obj,
    export_scene_glb,
    fix_outward_normals,
    get_mat,
    join_objects,
    parent_keep_world,
    repivot_object,
    split_sharp_edges,
    total_tris,
    world_aabb,
)
from vehicle_detail_lib import DetailBuilder

ROOT = Path(__file__).resolve().parents[2]
AIRCRAFT_DIR = ROOT / "assets" / "models" / "aircraft"
META_OUT = Path(
    "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/kitbash_k3a_meta.json"
)

# Register clean linear PBR presets for aircraft LOD1 vertex-color baking
AIR_MATS.setdefault("Canopy_Glass", ((0.02, 0.035, 0.048), 0.38, 0.10))
AIR_MATS.setdefault("Team_Stripe", ((0.18, 0.20, 0.22), 0.10, 0.64))
AIR_MATS.setdefault("Paint_LightGrey", ((0.20, 0.22, 0.24), 0.14, 0.64))
AIR_MATS.setdefault("Paint_SlateGrey", ((0.11, 0.13, 0.15), 0.16, 0.64))
AIR_MATS.setdefault("Paint_DarkGrey", ((0.04, 0.045, 0.05), 0.18, 0.62))
AIR_MATS.setdefault("Paint_Olive", ((0.075, 0.095, 0.055), 0.12, 0.68))
AIR_MATS.setdefault("Paint_SeaGrey", ((0.09, 0.10, 0.11), 0.14, 0.66))
AIR_MATS.setdefault("Paint_Ordnance", ((0.34, 0.35, 0.33), 0.10, 0.62))
AIR_MATS.setdefault("Dark_Metal", ((0.055, 0.060, 0.066), 0.48, 0.50))
AIR_MATS.setdefault("Band_Yellow", ((0.52, 0.38, 0.04), 0.08, 0.58))
AIR_MATS.setdefault("Exhaust", ((0.03, 0.025, 0.022), 0.56, 0.54))
AIR_MATS.setdefault("Tyre", ((0.015, 0.016, 0.017), 0.04, 0.86))
AIR_MATS.setdefault("Blade", ((0.018, 0.020, 0.022), 0.18, 0.68))
AIR_MATS.setdefault("Glass", ((0.012, 0.024, 0.036), 0.40, 0.10))


def _finalize_wheeled_k3a(role, hull, turret, gun, wheels, muzzle_world, cr, extra_turret=None):
    """Grounds/centers wheeled vehicle + Wheel_* + Hull/Turret/Gun/Muzzle and exports."""
    extra_turret = extra_turret or []
    all_parts = [hull, turret, gun] + list(extra_turret) + list(wheels)
    for o in [hull, turret, gun] + list(extra_turret):
        fix_outward_normals(o, weld_dist=0.0004)
    dx, dy, dz = _recenter_ground(all_parts)
    muzzle_pt = Vector(muzzle_world) + Vector((dx, dy, dz))

    hb = world_aabb([hull] + list(wheels))
    gb = world_aabb([gun])
    tb = world_aabb([turret])
    ab = world_aabb(all_parts)
    hull_len = round(hb[3] - hb[2], 3)
    overall_len = round(ab[3] - ab[2], 3)
    overhang = round(max(0.0, hb[2] - gb[2]), 3)

    repivot_object(hull, Vector((0.0, 0.0, 0.0)))
    repivot_object(turret, Vector((0.0, (tb[2] + tb[3]) * 0.5, tb[4])))
    repivot_object(gun, Vector((0.0, gb[3] - 0.15, (gb[4] + gb[5]) * 0.5)))
    parent_keep_world(turret, hull)
    parent_keep_world(gun, turret)
    for ch in extra_turret:
        cb = world_aabb([ch])
        repivot_object(ch, Vector(((cb[0] + cb[1]) * 0.5, (cb[2] + cb[3]) * 0.5, cb[4])))
        parent_keep_world(ch, turret)
    for w in wheels:
        wb = world_aabb([w])
        repivot_object(w, Vector(((wb[0] + wb[1]) * 0.5, (wb[2] + wb[3]) * 0.5, (wb[4] + wb[5]) * 0.5)))
        parent_keep_world(w, hull)
    add_empty("Muzzle", muzzle_pt, gun)

    meta = _finalize_vehicle(
        role,
        f"{role}_turret_hq.glb",
        f"{role}_turret_lod1.glb",
        0.42,
        cr,
    )
    meta["hull_len_m"] = hull_len
    meta["overall_len_m"] = overall_len
    meta["gun_overhang_m"] = overhang
    print(
        f"   DIMS {role:16s} | hull_L={hull_len:.2f}m overall_L={overall_len:.2f}m "
        f"overhang={overhang:.2f}m W={meta['size_m'][0]:.2f}m H={meta['size_m'][1]:.2f}m"
    )
    return meta


def _export_air_k3a(role, body, extra_children, cr, max_tris=28000, is_heli=False):
    """Exports aircraft/drone/heli HQ GLB + single-surface LOD1 + ShadowProxy."""
    all_objs = [body] + [c for c in extra_children if c is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0003)
        split_sharp_edges(o, 42.0)

    ab = world_aabb(all_objs)
    dx, dy, dz = -(ab[0] + ab[1]) * 0.5, -(ab[2] + ab[3]) * 0.5, -ab[4]
    for o in all_objs:
        for v in o.data.vertices:
            v.co.x += dx
            v.co.y += dy
            v.co.z += dz
        o.data.update()

    repivot_object(body, Vector((0.0, 0.0, 0.0)))
    for ch in extra_children:
        if ch is None:
            continue
        cb = world_aabb([ch])
        piv = Vector(((cb[0] + cb[1]) * 0.5, (cb[2] + cb[3]) * 0.5, (cb[4] + cb[5]) * 0.5))
        if ch.name == "PusherProp":
            piv.x = 0.0
        elif ch.name == "Main_Rotor":
            piv.x = 0.0
            piv.z = cb[4] + (cb[5] - cb[4]) * 0.45
        repivot_object(ch, piv)
        parent_keep_world(ch, body)

    bake_cross_part_color0(all_objs)
    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > max_tris:
        raise RuntimeError(f"{role} exceeded {max_tris} LOD0 budget ({hq_tris})")

    hq_path = AIRCRAFT_DIR / f"{role}_hq.glb"
    lod1_path = AIRCRAFT_DIR / f"{role}_lod1.glb"
    export_scene_glb(hq_path, cr)

    if is_heli:
        # Heli LOD1 keeps fuselage + ShadowProxy; aim for ~44% of TOTAL HQ tris
        fuse_tris = max(count_tris(body), 1)
        want_lod1 = max(600, int(hq_tris * 0.44) - 180)
        ratio = min(0.85, max(0.25, want_lod1 / fuse_tris))
        lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(body, lod1_path, ratio, cr)
    else:
        lod1_target = max(450, int(hq_tris * 0.43) - 155)
        lod1_tris, sh_tris = _build_scale_aware_lod1_and_proxy(
            body, lod1_path, lod1_target, cr, textured=False
        )
    pct = 100.0 * (lod1_tris + sh_tris) / max(hq_tris, 1)
    print(
        f"OK {role:16s} | HQ={hq_tris:5d} ({hq_path.stat().st_size // 1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh = {pct:4.1f}%, {lod1_path.stat().st_size // 1024:4d}KB) "
        f"| size_m={size_gltf}"
    )
    return {
        "role": role,
        "path": f"res://assets/models/aircraft/{role}_hq.glb",
        "lod1": f"res://assets/models/aircraft/{role}_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris + sh_tris,
        "lod1_pct": round(pct, 1),
    }


# ---------------------------------------------------------------------------
# 1. CHINA — Dongfeng Mengshi CSK-181 4x4 Armored Recon -> dongfeng_mengshi
#    Real dims: L 5.65 m, W 2.38 m, Roof H 2.12 m, Total H w/ cupola 2.78 m
# ---------------------------------------------------------------------------
def build_dongfeng_mengshi():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    bpy.data.objects.remove(rem, do_unlink=True)

    # Wide 4x4 CSK-181 stance (wheelbase 3.45 m, track 2.02 m, tire D=1.06 m)
    wheels = _place_wheels_from_template(
        tmpl,
        [
            ("Wheel_FL", -1.00, -1.78, 0.53, 0.38, 1.06),
            ("Wheel_FR", +1.00, -1.78, 0.53, 0.38, 1.06),
            ("Wheel_RL", -1.00, +1.67, 0.53, 0.38, 1.06),
            ("Wheel_RR", +1.00, +1.67, 0.53, 0.38, 1.06),
        ],
        hub_mat="Paint_Green",
        max_tris=820,
    )

    hdb = DetailBuilder("MengshiHull", get_mat)
    # Armored V-floor underbody & chassis rails
    hdb.add_box((1.58, 5.10, 0.42), (0.0, 0.02, 0.62), mat="Steel_Dark", bevel=0.03)
    # Wide flat-hood Mengshi III / CSK-181 lower body (y=-2.78..+2.68 = 5.46 m)
    _add_prism_loft(
        hdb,
        [
            (0.76, [(-1.14, -2.74), (1.14, -2.74), (1.16, 2.66), (-1.16, 2.66)]),
            (1.38, [(-1.18, -2.78), (1.18, -2.78), (1.18, 2.68), (-1.18, 2.68)]),
            (1.52, [(-1.08, -2.62), (1.08, -2.62), (1.14, 2.58), (-1.14, 2.58)]),
        ],
        mat="Paint_Green",
        bevel=0.035,
    )
    # Signature broad Mengshi sloped hood + boxy 4-door armored cab + slanted fastback rear!
    _add_prism_loft(
        hdb,
        [
            (1.48, [(-1.08, -0.96), (1.08, -0.96), (1.10, 2.52), (-1.10, 2.52)]),
            (2.12, [(-0.94, -0.52), (0.94, -0.52), (0.96, 1.72), (-0.96, 1.72)]),
        ],
        mat="Paint_Green",
        bevel=0.035,
    )
    # Flush split 2-pane armored windshield on angled front cab face
    for sx in (-1.0, 1.0):
        x_in = 0.08 * sx
        x_out = 0.88 * sx
        xa, xb = (x_in, x_out) if sx > 0 else (x_out, x_in)
        _add_flush_quad(
            hdb,
            (xa, -0.96, 1.48),
            (xb, -0.96, 1.48),
            (xb * 0.90, -0.52, 2.12),
            (xa * 0.90, -0.52, 2.12),
            inset_u=0.06,
            inset_v=0.14,
            thick=0.03,
            mat="Window",
        )
    # Side armored door windows (2 per side, flush) & flared boxy wheel-arch fenders
    for sx in (-1.0, 1.0):
        for y0, y1 in ((-0.42, 0.34), (0.50, 1.38)):
            _add_flush_quad(
                hdb,
                (sx * 1.09, y0, 1.54),
                (sx * 1.09, y1, 1.54),
                (sx * 0.97, y1, 2.04),
                (sx * 0.97, y0, 2.04),
                inset_u=0.08,
                inset_v=0.12,
                thick=0.03,
                mat="Window",
            )
        # Flared fenders over front and rear wheels
        for wy in (-1.78, 1.67):
            hdb.add_box((0.22, 1.24, 0.12), (sx * 1.14, wy, 1.28), mat="Paint_Forest", bevel=0.02)
        # Running boards / side steps between axles
        hdb.add_box((0.24, 2.08, 0.08), (sx * 1.12, -0.06, 0.72), mat="Steel_Dark", bevel=0.015)
        # Slanted armored headlights + steel guard
        hdb.add_box((0.26, 0.10, 0.14), (sx * 0.84, -2.79, 1.26), mat="Lamp")
        hdb.add_box((0.18, 0.08, 0.12), (sx * 0.88, 2.69, 1.12), mat="Lamp_Red")
    # Iconic Mengshi slatted radiator grille + central armored hood bulge + heavy bullbar
    hdb.add_box((1.22, 0.10, 0.42), (0.0, -2.78, 1.24), mat="Steel_Dark", bevel=0.015)
    for k in range(5):
        hdb.add_box((1.12, 0.12, 0.035), (0.0, -2.81, 1.08 + k * 0.075), mat="Bore")
    hdb.add_box((1.10, 1.35, 0.08), (0.0, -1.78, 1.54), mat="Paint_Forest", bevel=0.02)
    # Heavy front steel bullbar & winch bumper (brings hull L to ~5.65 m)
    hdb.add_box((2.14, 0.24, 0.22), (0.0, -2.86, 0.88), mat="Steel_Dark", bevel=0.02)
    hdb.add_box((1.36, 0.16, 0.46), (0.0, -2.90, 1.16), mat="Steel_Dark", bevel=0.02)
    # Snorkel on right A-pillar + roof luggage rack + rear spare tire on fastback
    _add_cyl_p0_p1(hdb, (-1.12, -1.06, 1.38), (-1.04, -0.60, 2.18), 0.06, 0.055, 8, "Steel_Dark")
    hdb.add_cyl(0.46, 0.30, (0.0, 2.64, 1.44), rot_deg=(62.0, 0.0, 0.0), mat="Rubber", segs=14)
    hdb.add_cyl(0.24, 0.32, (0.0, 2.64, 1.44), rot_deg=(62.0, 0.0, 0.0), mat="Paint_Green", segs=12)
    hull = hdb.finish()
    hull.name = "Hull"

    # Armored 360-deg roof gunner turret ring + faceted gun shield (y=0.35, z=2.12)
    tdb = DetailBuilder("MengshiTurret", get_mat)
    tdb.add_cyl(0.56, 0.14, (0.0, 0.35, 2.19), mat="Paint_Forest", segs=14)
    # Faceted open-top armored shield (front + angled cheek wings)
    tdb.add_box((0.68, 0.08, 0.48), (0.0, -0.10, 2.48), mat="Paint_Green", bevel=0.015)
    for sx in (-1.0, 1.0):
        tdb.add_box(
            (0.08, 0.56, 0.46),
            (sx * 0.44, 0.16, 2.47),
            rot_deg=(0.0, 0.0, sx * 22.0),
            mat="Paint_Forest",
            bevel=0.015,
        )
    # Side ammo box & pintle cradle
    tdb.add_box((0.18, 0.32, 0.24), (0.28, 0.18, 2.48), mat="Paint_Olive", bevel=0.015)
    tdb.add_box((0.18, 0.24, 0.18), (0.0, 0.22, 2.38), mat="Steel_Dark", bevel=0.01)
    turret = tdb.finish()
    turret.name = "Turret"

    # QJZ-89 12.7 mm HMG (1.15 m barrel, stays cleanly behind front bumper)
    gdb = DetailBuilder("MengshiGun", get_mat)
    gdb.add_box((0.14, 0.56, 0.16), (0.0, 0.10, 2.58), mat="Gun_Metal", bevel=0.012)
    _add_cyl_p0_p1(gdb, (0.0, -0.16, 2.60), (0.0, -1.26, 2.65), 0.032, 0.024, 10, "Gun_Metal")
    _add_cyl_p0_p1(gdb, (0.0, -1.24, 2.65), (0.0, -1.36, 2.66), 0.044, 0.042, 10, "Steel_Dark")
    _add_cyl_p0_p1(gdb, (0.0, -1.35, 2.66), (0.0, -1.38, 2.66), 0.020, 0.020, 8, "Bore")
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "4 off-road wheels + original CC0 Blender Chinese Dongfeng Mengshi CSK-181 4x4 armored utility "
        "body, slatted grille, bullbar, fastback rear & QJZ-89 12.7 mm shielded turret for Aegis Protocol."
    )
    return _finalize_wheeled_k3a("dongfeng_mengshi", hull, turret, gun, wheels, (0.0, -1.40, 2.66), cr)


# ---------------------------------------------------------------------------
# 2. CHINA — ZBD-04A Tracked IFV (100 mm + 30 mm turret) -> zbd04a
#    Real dims: Hull 7.15 m, Overall 7.52 m, W 3.20 m, H 2.82 m (6 roadwheels)
# ---------------------------------------------------------------------------
def build_zbd04a():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/ifv_turret_hq.glb",
        "Hull",
        z_max_track=0.80,
        x_hub_min=1.26,
        z_hub_max=0.74,
        target_track_w=2.92,
        target_track_l=5.85,
        target_track_h=0.80,
        hub_paint_mat="Paint_Green",
    )
    _shift_objs([gear], dy=0.14)

    hdb = DetailBuilder("Zbd04aHull", get_mat)
    # Belly tub between tracks
    hdb.add_box((2.04, 5.95, 0.58), (0.0, 0.12, 0.66), mat="Paint_Green", bevel=0.03)
    # Slab-sided ZBD-04A hull (L=7.15 m: y=-3.62..+3.53; wider, flatter sides than BMP-3!)
    _add_prism_loft(
        hdb,
        [
            (0.82, [(-1.52, -3.30), (1.52, -3.30), (1.56, 3.48), (-1.56, 3.48)]),
            (1.24, [(-1.58, -3.62), (1.58, -3.62), (1.58, 3.53), (-1.58, 3.53)]),
            (1.74, [(-1.42, -1.85), (1.42, -1.85), (1.46, 3.44), (-1.46, 3.44)]),
        ],
        mat="Paint_Green",
        bevel=0.035,
    )
    # Heavy vertical modular composite appliqué side armor panels (defining ZBD-04A silhouette!)
    for sx in (-1.0, 1.0):
        hdb.add_box((0.18, 6.20, 0.64), (sx * 1.54, 0.14, 1.18), mat="Paint_Forest", bevel=0.025)
        hdb.add_box((0.12, 5.65, 0.24), (sx * 1.56, 0.18, 0.78), mat="Rubber", bevel=0.015)
        # Headlights + rear waterjet shrouds
        hdb.add_box((0.24, 0.12, 0.16), (sx * 1.14, -3.52, 1.28), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.16, 0.06, 0.10), (sx * 1.14, -3.59, 1.28), mat="Lamp")
        hdb.add_cyl(0.22, 0.34, (sx * 0.92, 3.54, 0.98), rot_deg=(90, 0, 0), mat="Steel_Dark", segs=12)
        hdb.add_cyl(0.15, 0.36, (sx * 0.92, 3.56, 0.98), rot_deg=(90, 0, 0), mat="Bore", segs=10)
    # Folded bow hydroplane trim vane lying flush along the sloped front glacis
    hdb.add_box((2.68, 0.42, 0.08), (0.0, -3.30, 1.36), rot_deg=(+16.0, 0.0, 0.0), mat="Paint_Forest", bevel=0.015)
    # Front-right engine deck louvers (flush on glacis, positive X slope ~+15.8 deg)
    hdb.add_box((1.02, 1.28, 0.06), (-0.54, -2.52, 1.56), rot_deg=(+15.5, 0.0, 0.0), mat="Steel_Dark", bevel=0.012)
    for k in range(6):
        ly = -3.02 + k * 0.19
        lz = 1.42 + k * 0.053
        hdb.add_box((0.92, 0.055, 0.05), (-0.54, ly, lz), rot_deg=(+15.5, 0.0, 0.0), mat="Bore")
    # Driver cupola on front-left + twin rear troop roof hatches
    hdb.add_cyl(0.32, 0.12, (0.64, -1.78, 1.78), mat="Paint_Forest", segs=12)
    for sx in (-0.55, 0.55):
        hdb.add_box((0.72, 1.12, 0.10), (sx, 2.48, 1.78), mat="Paint_Forest", bevel=0.02)
    hull_body = hdb.finish()
    hull = join_objects([gear, hull_body], "Hull")

    # Angular welded wedge-cheek ZBD-04A turret (distinct from rounded BMP-3!)
    tdb = DetailBuilder("Zbd04aTurret", get_mat)
    _add_prism_loft(
        tdb,
        [
            (1.74, [(-0.78, -1.02), (0.78, -1.02), (1.16, -0.05), (1.02, 1.32), (-1.02, 1.32), (-1.16, -0.05)]),
            (2.26, [(-0.62, -0.82), (0.62, -0.82), (0.94, 0.02), (0.86, 1.24), (-0.86, 1.24), (-0.94, 0.02)]),
            (2.44, [(-0.52, -0.68), (0.52, -0.68), (0.80, 0.08), (0.76, 1.12), (-0.76, 1.12), (-0.80, 0.08)]),
        ],
        mat="Paint_Green",
        bevel=0.03,
    )
    # Recessed twin-gun mantlet box + rear turret stowage basket
    tdb.add_box((0.72, 0.36, 0.38), (0.0, -0.96, 2.08), mat="Paint_Forest", bevel=0.02)
    tdb.add_box((1.52, 0.56, 0.36), (0.0, 1.54, 2.16), mat="Steel_Dark", bevel=0.02)
    # Commander panoramic sight (CITV) + gunner thermal sight box + dual roof hatches
    tdb.add_cyl(0.18, 0.34, (-0.42, 0.38, 2.62), mat="Paint_Forest", segs=12)
    tdb.add_box((0.18, 0.08, 0.16), (-0.42, 0.22, 2.66), mat="Lens")
    tdb.add_box((0.30, 0.38, 0.26), (0.44, -0.26, 2.54), mat="Paint_Forest", bevel=0.015)
    tdb.add_box((0.18, 0.06, 0.14), (0.44, -0.46, 2.54), mat="Lens")
    for sx in (-0.44, 0.44):
        tdb.add_cyl(0.28, 0.09, (sx, 0.72, 2.48), mat="Paint_Green", segs=12)
    # Twin 3-tube smoke grenade discharger banks on turret cheeks
    for sx in (-1.0, 1.0):
        for k in range(3):
            p0 = (sx * (0.98 + k * 0.06), -0.44 + k * 0.12, 2.10)
            p1 = (sx * (1.12 + k * 0.06), -0.64 + k * 0.12, 2.26)
            _add_cyl_p0_p1(tdb, p0, p1, 0.042, 0.042, 8, "Steel_Dark")
    turret = tdb.finish()
    turret.name = "Turret"

    # Signature ZBD-04A twin parallel barrels: 100 mm rifled gun/ATGM (3.05 m) + 30 mm ZPT-99 (2.68 m)!
    gdb = DetailBuilder("Zbd04aGun", get_mat)
    # 100 mm main low-pressure gun (center-left x=+0.08, length 3.05 m -> reaches y=-4.00, 0.38 m overhang)
    _add_cyl_p0_p1(gdb, (0.08, -0.92, 2.08), (0.08, -1.62, 2.11), 0.115, 0.092, 14, "Paint_Forest")
    _add_cyl_p0_p1(gdb, (0.08, -1.60, 2.11), (0.08, -3.96, 2.20), 0.084, 0.072, 14, "Paint_Green")
    _add_cyl_p0_p1(gdb, (0.08, -3.95, 2.20), (0.08, -4.00, 2.20), 0.056, 0.056, 10, "Bore")
    # 30 mm ZPT-99 autocannon tightly parallel alongside (x=-0.16, length 2.68 m)
    _add_autocannon_barrel(
        gdb, (-0.16, -0.96, 2.10), barrel_len=2.68, pitch_deg=2.2, calibre_r=0.036, mat="Gun_Metal"
    )
    # Coaxial 7.62 mm stub on right + twin-barrel bracket clamp
    gdb.add_box((0.36, 0.14, 0.18), (-0.04, -2.55, 2.14), mat="Steel_Dark", bevel=0.01)
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'M3 BRADLEY US infantry fighting vehicle' by DerpDude (mansoorsajidp) "
        "(https://sketchfab.com/3d-models/99ab5c2396784da49e26adac2626548d, CC BY 4.0) 6-roadwheel "
        "tracked running gear + original CC0 Blender PLA ZBD-04A slab-sided amphibious hull, modular "
        "appliqué side skirts, angular wedge turret & twin 100 mm + 30 mm parallel barrels for Aegis Protocol."
    )
    return _finalize_k2a("zbd04a", hull, turret, gun, (0.08, -4.04, 2.20), cr)


# ---------------------------------------------------------------------------
# 3. CHINA — PGZ-09 Tracked Twin-35 mm SPAAG + Search Radar -> pgz09
#    Real dims: Hull 6.70 m, Overall 7.18 m, W 3.20 m, H w/ radar 3.85 m (6 wheels)
# ---------------------------------------------------------------------------
def build_pgz09():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/k2_turret_hq.glb",
        "Hull",
        z_max_track=0.92,
        x_hub_min=1.22,
        z_hub_max=0.86,
        target_track_w=3.06,
        target_track_l=6.10,
        target_track_h=0.88,
        hub_paint_mat="Paint_Green",
    )

    hdb = DetailBuilder("Pgz09Hull", get_mat)
    hdb.add_box((2.14, 6.10, 0.62), (0.0, 0.0, 0.68), mat="Paint_Green", bevel=0.03)
    # 6-wheel PLZ-05/Type-90-derived tracked hull (L=6.70 m: y=-3.35..+3.35)
    _add_prism_loft(
        hdb,
        [
            (0.84, [(-1.54, -3.18), (1.54, -3.18), (1.56, 3.30), (-1.56, 3.30)]),
            (1.26, [(-1.60, -3.35), (1.60, -3.35), (1.60, 3.35), (-1.60, 3.35)]),
            (1.68, [(-1.46, -2.02), (1.46, -2.02), (1.48, 3.22), (-1.48, 3.22)]),
        ],
        mat="Paint_Green",
        bevel=0.035,
    )
    for sx in (-1.0, 1.0):
        hdb.add_box((0.14, 6.25, 0.56), (sx * 1.56, 0.02, 1.12), mat="Paint_Forest", bevel=0.02)
        hdb.add_box((0.24, 0.14, 0.16), (sx * 1.12, -3.28, 1.30), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.16, 0.06, 0.10), (sx * 1.12, -3.36, 1.30), mat="Lamp")
    # Front-right armored engine louvers (flush on glacis, slope +17.5 deg) + driver hatch front-left
    hdb.add_box((1.06, 1.12, 0.06), (-0.54, -2.58, 1.48), rot_deg=(+17.5, 0.0, 0.0), mat="Steel_Dark", bevel=0.012)
    hdb.add_cyl(0.32, 0.10, (0.64, -2.18, 1.72), mat="Paint_Forest", segs=12)
    hull_body = hdb.finish()
    hull = join_objects([gear, hull_body], "Hull")

    # Tall broad angular PGZ-09 turret + front tracking radar dish + outboard gun mounts
    tdb = DetailBuilder("Pgz09Turret", get_mat)
    _add_prism_loft(
        tdb,
        [
            (1.68, [(-1.08, -1.10), (1.08, -1.10), (1.24, 0.25), (1.14, 1.65), (-1.14, 1.65), (-1.24, 0.25)]),
            (2.58, [(-0.92, -0.92), (0.92, -0.92), (1.08, 0.25), (1.02, 1.54), (-1.02, 1.54), (-1.08, 0.25)]),
        ],
        mat="Paint_Green",
        bevel=0.035,
    )
    # Front-mounted circular PGZ-09 tracking radar dish + EO/thermal director pod beside it
    tdb.add_box((0.46, 0.42, 0.44), (0.28, -1.12, 2.28), mat="Paint_Forest", bevel=0.02)
    tdb.add_cyl(0.36, 0.14, (0.28, -1.36, 2.28), rot_deg=(90.0, 0.0, 0.0), mat="Radar", segs=16)
    tdb.add_cyl(0.06, 0.24, (0.28, -1.46, 2.28), rot_deg=(90.0, 0.0, 0.0), mat="Steel_Dark", segs=8)
    # EO/IR sight pod on front-left of turret roof
    tdb.add_box((0.36, 0.42, 0.36), (-0.42, -0.86, 2.68), mat="Paint_Forest", bevel=0.02)
    tdb.add_box((0.24, 0.08, 0.18), (-0.42, -1.08, 2.68), mat="Lens")
    # Rear radar pedestal base (supports spinning AaRadarBar)
    tdb.add_box((0.62, 0.62, 0.34), (0.0, 1.05, 2.74), mat="Paint_Forest", bevel=0.02)
    # Twin outboard 35 mm armored gun housings + twin HN-6 MANPADS dual-tube pods on sturdy pylons!
    for sx in (-1.0, 1.0):
        tdb.add_box((0.46, 1.18, 0.56), (sx * 1.36, -0.15, 2.18), mat="Paint_Forest", bevel=0.025)
        tdb.add_box((0.20, 0.52, 0.36), (sx * 1.36, -0.18, 2.60), mat="Steel_Dark", bevel=0.015)
        # Dual HN-6 SAM tubes perched solidly on outer roof pylon brackets
        for dz in (0.0, 0.17):
            _add_cyl_p0_p1(
                tdb,
                (sx * 1.36, 0.36, 2.52 + dz),
                (sx * 1.36, -0.82, 2.84 + dz),
                0.068,
                0.068,
                10,
                "Paint_Green",
            )
            _add_cyl_p0_p1(
                tdb,
                (sx * 1.36, -0.81, 2.84 + dz),
                (sx * 1.36, -0.86, 2.85 + dz),
                0.055,
                0.055,
                8,
                "Bore",
            )
    turret = tdb.finish()
    turret.name = "Turret"

    # Twin outboard 35 mm PG99 L/90 barrels (3.15 m long, pitched +14 deg, with MV radar collars!)
    gdb = DetailBuilder("Pgz09Gun", get_mat)
    pitch = 14.0
    rad = math.radians(pitch)
    fwd = Vector((0.0, -math.cos(rad), math.sin(rad)))
    for sx in (-1.36, 1.36):
        p0 = Vector((sx, -0.70, 2.24))
        _add_cyl_p0_p1(gdb, p0 - fwd * 0.12, p0 + fwd * 0.72, 0.088, 0.068, 12, "Steel_Dark")
        _add_cyl_p0_p1(gdb, p0 + fwd * 0.70, p0 + fwd * 2.85, 0.056, 0.044, 12, "Gun_Metal")
        # Iconic twin-ring muzzle velocity measuring sensor (Oerlikon/PG99 cue!)
        _add_cyl_p0_p1(gdb, p0 + fwd * 2.82, p0 + fwd * 3.12, 0.072, 0.066, 12, "Steel_Dark")
        _add_cyl_p0_p1(gdb, p0 + fwd * 3.11, p0 + fwd * 3.16, 0.036, 0.036, 8, "Bore")
    muzzle_pt = Vector((0.0, -0.70, 2.24)) + fwd * 3.18
    gun = gdb.finish()
    gun.name = "Gun"

    # Spinning rear rectangular planar search radar bar (AaRadarBar -> spins in EntityView!)
    rdb = DetailBuilder("Pgz09Radar", get_mat)
    rdb.add_cyl(0.14, 0.44, (0.0, 1.05, 3.12), mat="Steel_Dark", segs=10)
    rdb.add_box((1.92, 0.18, 0.54), (0.0, 1.05, 3.58), rot_deg=(-6.0, 0.0, 0.0), mat="Radar", bevel=0.025)
    rdb.add_box((1.98, 0.10, 0.58), (0.0, 1.12, 3.58), rot_deg=(-6.0, 0.0, 0.0), mat="Paint_Forest", bevel=0.02)
    radar_bar = rdb.finish()
    radar_bar.name = "AaRadarBar"

    cr = (
        "Derived from 'K-2 Black Panther' by jjj0605 (pejucho) "
        "(https://sketchfab.com/3d-models/k-2-black-panther-d9f38b6b64c640ccba86e09e82112a57, CC BY 4.0) "
        "6-roadwheel tracked running gear + original CC0 Blender PLA PGZ-09 tracked hull, broad angular "
        "turret, twin outboard 35 mm PG99 cannons with MV collars, front tracking dish, twin HN-6 pods "
        "& spinning AaRadarBar search radar for Aegis Protocol."
    )
    return _finalize_k2a("pgz09", hull, turret, gun, muzzle_pt, cr, extra_turret_children=[radar_bar])


# ---------------------------------------------------------------------------
# 4. CHINA — PCL-181 6x6 Truck 155 mm L/52 SPH -> pcl181
#    Real dims: L 9.30 m (overall 9.55 m), W 2.65 m, Cab H 2.95 m, Gun apex 4.75 m
#    Barrel: 155 mm L/52 = 8.06 m mounted at rear, pitched +18 deg over split cab
# ---------------------------------------------------------------------------
def build_pcl181():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    bpy.data.objects.remove(rem, do_unlink=True)

    # 6x6 Taian/Shaanxi truck wheel layout (1 front axle, 2 rear tandem axles)
    wheels = _place_wheels_from_template(
        tmpl,
        [
            ("Wheel_1L", -1.08, -3.15, 0.62, 0.42, 1.24),
            ("Wheel_1R", +1.08, -3.15, 0.62, 0.42, 1.24),
            ("Wheel_2L", -1.08, +1.68, 0.62, 0.42, 1.24),
            ("Wheel_2R", +1.08, +1.68, 0.62, 0.42, 1.24),
            ("Wheel_3L", -1.08, +3.14, 0.62, 0.42, 1.24),
            ("Wheel_3R", +1.08, +3.14, 0.62, 0.42, 1.24),
        ],
        hub_mat="Paint_Green",
        max_tris=720,
    )

    hdb = DetailBuilder("Pcl181Hull", get_mat)
    # Heavy 6x6 ladder frame rails & flatbed deck (y=-4.58..+4.46 = 9.04 m + spades -> 9.52 m)
    hdb.add_box((1.56, 8.80, 0.42), (0.0, -0.06, 0.86), mat="Steel_Dark", bevel=0.02)
    hdb.add_box((2.46, 5.75, 0.24), (0.0, 1.48, 1.38), mat="Paint_Green", bevel=0.02)
    # Signature PCL-181 WIDE ARMORED SPLIT-ROOF CAB-OVER DOUBLE CAB (recessed central gun trough!)
    # Lower full-width cab body (y=-4.55..-1.65, z=1.12..2.12)
    _add_prism_loft(
        hdb,
        [
            (1.12, [(-1.26, -4.55), (1.26, -4.55), (1.26, -1.62), (-1.26, -1.62)]),
            (2.08, [(-1.26, -4.48), (1.26, -4.48), (1.26, -1.62), (-1.26, -1.62)]),
        ],
        mat="Paint_Green",
        bevel=0.03,
    )
    # Left and right raised upper cab pods flanking the recessed central gun-barrel channel!
    for sx in (-1.0, 1.0):
        x0, x1 = (0.32, 1.24) if sx > 0 else (-1.24, -0.32)
        _add_prism_loft(
            hdb,
            [
                (2.06, [(x0, -4.46), (x1, -4.46), (x1, -1.64), (x0, -1.64)]),
                (2.92, [(x0 + 0.04, -4.16), (x1 - 0.04, -4.16), (x1 - 0.04, -1.72), (x0 + 0.04, -1.72)]),
            ],
            mat="Paint_Green",
            bevel=0.03,
        )
        # Flush angled armored windshield on each split cab half
        _add_flush_quad(
            hdb,
            (x0 + 0.06, -4.46, 2.12),
            (x1 - 0.06, -4.46, 2.12),
            (x1 - 0.08, -4.16, 2.86),
            (x0 + 0.08, -4.16, 2.86),
            inset_u=0.06,
            inset_v=0.10,
            thick=0.03,
            mat="Window",
        )
        # Side cab windows
        _add_flush_quad(
            hdb,
            (sx * 1.24, -4.02, 2.14),
            (sx * 1.24, -2.02, 2.14),
            (sx * 1.20, -2.02, 2.80),
            (sx * 1.20, -4.02, 2.80),
            inset_u=0.08,
            inset_v=0.12,
            thick=0.03,
            mat="Window",
        )
        # Massive mid-chassis 155 mm projectile/charge storage lockers (defining PCL-181 cue!)
        hdb.add_box((0.68, 2.75, 1.28), (sx * 0.94, 0.04, 2.08), mat="Paint_Forest", bevel=0.025)
        hdb.add_box((0.70, 2.45, 0.06), (sx * 0.94, 0.04, 2.10), mat="Steel_Dark")
        # Front headlights & bumper
        hdb.add_box((0.24, 0.08, 0.14), (sx * 0.96, -4.56, 1.38), mat="Lamp")
        # Twin deployed rear hydraulic recoil spades dug into earth
        hdb.add_box((0.62, 0.24, 1.18), (sx * 0.92, 4.72, 0.56), rot_deg=(24.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.02)
        _add_cyl_p0_p1(hdb, (sx * 0.92, 3.85, 1.38), (sx * 0.92, 4.62, 0.88), 0.085, 0.08, 10, "Steel_Dark")
    # Heavy front steel bumper + radiator grille + central gun travel cradle between split cab halves
    hdb.add_box((2.54, 0.26, 0.34), (0.0, -4.60, 1.06), mat="Steel_Dark", bevel=0.02)
    hdb.add_box((1.56, 0.08, 0.48), (0.0, -4.56, 1.62), mat="Steel_Dark", bevel=0.015)
    hdb.add_box((0.58, 0.26, 0.24), (0.0, -3.55, 2.22), mat="Steel_Dark", bevel=0.015)
    hull = hdb.finish()
    hull.name = "Hull"

    # Rear open 155 mm turntable & gun carriage (y=+3.42)
    tdb = DetailBuilder("Pcl181Turret", get_mat)
    tdb.add_cyl(0.86, 0.28, (0.0, 3.42, 1.64), mat="Steel_Dark", segs=14)
    for sx in (-0.48, 0.48):
        tdb.add_box((0.20, 0.92, 0.92), (sx, 3.38, 2.18), mat="Paint_Forest", bevel=0.02)
    # Automated flick-rammer tray & gunner digital fire-control station on left side
    tdb.add_box((0.44, 0.86, 0.48), (-0.72, 3.24, 2.08), mat="Paint_Green", bevel=0.02)
    tdb.add_box((0.36, 0.92, 0.16), (0.0, 3.92, 2.12), mat="Steel_Dark", bevel=0.015)
    turret = tdb.finish()
    turret.name = "Turret"

    # 155 mm L/52 AH-4 / PLZ-05 barrel (8.05 m long, pitched +18 deg forward over split cab!)
    # Pivot at y=+3.32, z=2.36 -> muzzle at y = 3.32 - 8.05*cos(18) = -4.34 (cleanly inside front bumper -4.73!)
    gdb = DetailBuilder("Pcl181Gun", get_mat)
    muzzle_pt = _add_155mm_barrel(
        gdb,
        pivot_y=3.32,
        pivot_z=2.36,
        barrel_len=8.05,
        pitch_deg=18.0,
        paint_mat="Paint_Green",
        has_recuperators=True,
        slotted_brake=True,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "6 heavy off-road wheels + original CC0 Blender PLA PCL-181 6x6 truck chassis, recessed split-roof "
        "armored double cab, mid 155 mm ammo lockers, twin rear spades & rear 155 mm L/52 gun for Aegis Protocol."
    )
    return _finalize_wheeled_k3a("pcl181", hull, turret, gun, wheels, muzzle_pt, cr)


# ---------------------------------------------------------------------------
# 5. CHINA — PHL-16 / PCL-191 8x8 Heavy MLRS (two big 370 mm pods) -> phl16
#    Real dims: L 10.60 m (overall 10.85 m), W 3.10 m (3.40 m jacks), H 5.25 m
# ---------------------------------------------------------------------------
def build_phl16():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    bpy.data.objects.remove(rem, do_unlink=True)

    # Heavy Wanshan WS2400-series 8x8 axle spacing (front pair + rear pair, big 1.44 m tires)
    wheels = _place_wheels_from_template(
        tmpl,
        [
            ("Wheel_1L", -1.26, -3.55, 0.72, 0.50, 1.44),
            ("Wheel_1R", +1.26, -3.55, 0.72, 0.50, 1.44),
            ("Wheel_2L", -1.26, -1.78, 0.72, 0.50, 1.44),
            ("Wheel_2R", +1.26, -1.78, 0.72, 0.50, 1.44),
            ("Wheel_3L", -1.26, +1.72, 0.72, 0.50, 1.44),
            ("Wheel_3R", +1.26, +1.72, 0.72, 0.50, 1.44),
            ("Wheel_4L", -1.26, +3.48, 0.72, 0.50, 1.44),
            ("Wheel_4R", +1.26, +3.48, 0.72, 0.50, 1.44),
        ],
        hub_mat="Paint_Green",
        max_tris=640,
    )

    hdb = DetailBuilder("Phl16Hull", get_mat)
    # Heavy 8x8 chassis beam & rear launcher platform (L=10.55 m: y=-5.28..+5.27)
    hdb.add_box((1.92, 10.25, 0.52), (0.0, 0.0, 1.02), mat="Steel_Dark", bevel=0.025)
    hdb.add_box((2.98, 7.65, 0.30), (0.0, 1.40, 1.56), mat="Paint_Green", bevel=0.025)
    # Signature PLA wide flat-faced armored Wanshan 8x8 cab (3.02 m wide!)
    _add_prism_loft(
        hdb,
        [
            (1.26, [(-1.50, -5.28), (1.50, -5.28), (1.50, -2.55), (-1.50, -2.55)]),
            (2.26, [(-1.50, -5.24), (1.50, -5.24), (1.50, -2.55), (-1.50, -2.55)]),
            (3.12, [(-1.44, -4.92), (1.44, -4.92), (1.44, -2.62), (-1.44, -2.62)]),
        ],
        mat="Paint_Green",
        bevel=0.04,
    )
    # Twin wide armored windshields + side doors
    for sx in (-1.0, 1.0):
        xa, xb = (0.10, 1.34) if sx > 0 else (-1.34, -0.10)
        _add_flush_quad(
            hdb,
            (xa, -5.24, 2.28),
            (xb, -5.24, 2.28),
            (xb * 0.96, -4.92, 3.04),
            (xa * 0.96, -4.92, 3.04),
            inset_u=0.05,
            inset_v=0.10,
            thick=0.03,
            mat="Window",
        )
        _add_flush_quad(
            hdb,
            (sx * 1.49, -4.72, 2.28),
            (sx * 1.49, -3.02, 2.28),
            (sx * 1.44, -3.02, 3.00),
            (sx * 1.44, -4.72, 3.00),
            inset_u=0.08,
            inset_v=0.12,
            thick=0.03,
            mat="Window",
        )
        hdb.add_box((0.28, 0.10, 0.16), (sx * 1.12, -5.29, 1.62), mat="Lamp")
        # Engine/hydraulic power compartment directly behind the wide cab
        hdb.add_box((1.12, 1.95, 1.32), (sx * 0.88, -1.48, 2.32), mat="Paint_Forest", bevel=0.025)
    # Heavy front bumper & radiator grille
    hdb.add_box((3.08, 0.30, 0.42), (0.0, -5.34, 1.12), mat="Steel_Dark", bevel=0.025)
    hdb.add_box((2.10, 0.08, 0.56), (0.0, -5.29, 1.80), mat="Steel_Dark", bevel=0.015)
    hull_body = hdb.finish()
    jacks = _add_stabilizer_jacks("Phl16JackF", (-1.52, 1.52), -0.25, 1.48) + _add_stabilizer_jacks(
        "Phl16JackR", (-1.52, 1.52), 4.68, 1.48
    )
    hull = join_objects([hull_body] + jacks, "Hull")

    # Rear heavy azimuth turntable & elevating frame (y=+2.55)
    tdb = DetailBuilder("Phl16Turret", get_mat)
    tdb.add_cyl(1.18, 0.34, (0.0, 2.55, 1.88), mat="Steel_Dark", segs=16)
    tdb.add_box((2.58, 2.65, 0.36), (0.0, 2.60, 2.18), mat="Paint_Forest", bevel=0.025)
    for sx in (-0.98, 0.98):
        tdb.add_box((0.24, 1.15, 0.82), (sx, 3.72, 2.58), mat="Paint_Forest", bevel=0.02)
    turret = tdb.finish()
    turret.name = "Turret"

    # TWO BIG 370 mm 4-cell (2x2) modular rocket pods (5.25 m long each, elevated +26 deg!)
    gdb = DetailBuilder("Phl16Gun", get_mat)
    pod_len = 5.25
    pod_w = 1.16
    pod_h = 1.16
    piv_y = 3.85
    piv_z = 2.68
    pitch = 26.0
    rad = math.radians(pitch)
    fwd = Vector((0.0, -math.cos(rad), math.sin(rad)))
    up = Vector((0.0, math.sin(rad), math.cos(rad)))
    # Center structural spine & elevating rams
    c_mid = Vector((0.0, piv_y, piv_z)) + fwd * (pod_len * 0.42) + up * 0.46
    gdb.add_box((0.28, pod_len * 0.88, 0.42), c_mid, rot_deg=(-pitch, 0.0, 0.0), mat="Steel_Dark", bevel=0.02)
    for sx in (-0.78, 0.78):
        p_center = Vector((sx, piv_y, piv_z)) + fwd * (pod_len * 0.42) + up * 0.64
        # Outer armored modular container box
        gdb.add_box((pod_w, pod_len, pod_h), p_center, rot_deg=(-pitch, 0.0, 0.0), mat="Paint_Green", bevel=0.03)
        # Ribbed reinforcement bands along the massive pods (reads crisply at 40 m!)
        for frac in (-0.36, 0.0, 0.36):
            gdb.add_box(
                (pod_w + 0.07, 0.24, pod_h + 0.07),
                p_center + fwd * (pod_len * frac),
                rot_deg=(-pitch, 0.0, 0.0),
                mat="Paint_Forest",
                bevel=0.015,
            )
        # 2x2 big 370 mm launch tube faces (front + rear blast doors)
        for ox in (-0.27, 0.27):
            for oz in (-0.27, 0.27):
                f_pt = p_center + fwd * (pod_len * 0.50) + Vector((ox, 0.0, 0.0)) + up * oz
                r_pt = p_center - fwd * (pod_len * 0.50) + Vector((ox, 0.0, 0.0)) + up * oz
                _add_cyl_p0_p1(gdb, f_pt - fwd * 0.04, f_pt + fwd * 0.06, 0.21, 0.21, 12, "Steel_Dark")
                _add_cyl_p0_p1(gdb, f_pt + fwd * 0.04, f_pt + fwd * 0.08, 0.16, 0.16, 10, "Bore")
                _add_cyl_p0_p1(gdb, r_pt - fwd * 0.06, r_pt + fwd * 0.04, 0.20, 0.20, 10, "Bore")
    muzzle_pt = Vector((0.0, piv_y, piv_z)) + fwd * (pod_len * 0.94) + up * 0.64
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "8 heavy off-road wheels + original CC0 Blender PLA PHL-16 / PCL-191 8x8 Wanshan chassis, wide "
        "armored cab-over, stabilizer jacks & two large 370 mm 4-cell modular MLRS pods for Aegis Protocol."
    )
    return _finalize_wheeled_k3a("phl16", hull, turret, gun, wheels, muzzle_pt, cr)


# ---------------------------------------------------------------------------
# 6. CHINA — CAIG Wing Loong II MALE UCAV -> wing_loong
#    Real dims: L 11.00 m, Wingspan 20.50 m (upturned winglets), V-tail + ventral fin, PusherProp
# ---------------------------------------------------------------------------
def build_wing_loong():
    donors = _import_donor_nodes("assets/models/aircraft/mq9_reaper_hq.glb", {"Prop"})
    prop = donors["Prop"]
    prop.name = "PusherProp"
    _reposition_prop(prop, target_pos=(0.0, 5.52, 1.38), target_diam=1.78)

    parts = []
    # Smooth blended satcom-hump Wing Loong II fuselage (11.00 m: y=-5.48..+5.48)
    fuse_st = [
        (-5.48, 0.06, 0.06, 1.24),
        (-5.05, 0.36, 0.32, 1.32),
        (-4.20, 0.56, 0.54, 1.48),   # smooth satcom dome (blended, unlike Shahed step-down)
        (-2.90, 0.58, 0.58, 1.54),
        (-1.40, 0.50, 0.48, 1.46),
        (0.60, 0.44, 0.42, 1.40),
        (2.80, 0.36, 0.34, 1.38),
        (4.65, 0.24, 0.24, 1.38),
        (5.44, 0.12, 0.12, 1.38),
    ]
    parts.append(_loft_fuselage("Wl2Fuse", fuse_st, segs=22, mat_name="Paint_LightGrey"))
    # Dorsal turboprop air intake scoop near rear fuselage + prop spinner
    parts.append(_box_air("Wl2Intake", -0.22, 0.22, 1.85, 3.65, 1.66, 1.98, "Paint_DarkGrey", 0.05))
    parts.append(_cyl_air("Wl2PropHub", (0.0, 5.34, 1.38), (0.0, 5.62, 1.38), 0.15, 0.07, 12, "Dark_Metal"))
    # Chin EO/IR gimbal turret under nose
    parts.append(_cyl_air("Wl2EoNeck", (0.0, -3.72, 0.86), (0.0, -3.72, 1.08), 0.20, 0.22, 14, "Paint_DarkGrey"))
    parts.append(_sphere_air("Wl2EoBall", (0.0, -3.72, 0.74), 0.28, 14, 10, "Paint_DarkGrey"))
    parts.append(_sphere_air("Wl2EoLens", (0.0, -3.96, 0.72), 0.13, 10, 8, "Glass"))

    # Long slender tapered Wing Loong II wings (20.50 m span!) + signature UPTURNED WINGLETS!
    parts.extend(
        _build_wing_pair(
            "Wl2Wing",
            root_spec=(0.36, -0.78, 0.64, 1.32, 0.22),
            mid_spec=(5.20, -0.42, 0.52, 1.44, 0.14),
            tip_spec=(9.95, -0.05, 0.42, 1.56, 0.065),
            mat_name="Paint_LightGrey",
        )
    )
    for side in (-1.0, 1.0):
        # Signature Wing Loong II upturned blended winglets (distinct from MQ-9 Reaper flat tips!)
        parts.append(
            _build_fin(
                f"Wl2Winglet_{side}",
                root_xyz_le=(side * 9.92, -0.05, 1.56),
                root_chord=0.47,
                root_th=0.055,
                tip_xyz_le=(side * 10.25, 0.18, 2.24),
                tip_chord=0.26,
                tip_th=0.032,
                mat_name="Paint_SlateGrey",
            )
        )
        # 6 underwing hardpoints (3 per wing!) carrying Blue Arrow-7 ATGMs
        for px_abs in (1.75, 2.85, 3.95):
            px = side * px_abs
            parts.append(_box_air(f"Wl2Pyl_{side}_{px_abs}", px - 0.05, px + 0.05, -0.40, 0.28, 1.06, 1.38, "Dark_Metal"))
            parts.extend(
                _build_missile(
                    f"Wl2BA7_{side}_{px_abs}_",
                    (px, -0.08, 0.96),
                    length=1.72,
                    radius=0.075,
                    fin_span=0.26,
                    body_mat="Paint_DarkGrey",
                    nose_mat="Paint_Ordnance",
                )
            )
        # Tall upward V-tail fins
        parts.append(
            _build_fin(
                f"Wl2VTail_{side}",
                root_xyz_le=(side * 0.16, 3.72, 1.46),
                root_chord=1.22,
                root_th=0.095,
                tip_xyz_le=(side * 2.25, 4.62, 3.24),
                tip_chord=0.52,
                tip_th=0.048,
                mat_name="Paint_LightGrey",
            )
        )
    # Distinctive ventral stabilizer fin beneath rear fuselage (ground clearance at z=0.0!)
    parts.append(
        _build_fin(
            "Wl2VentralFin",
            root_xyz_le=(0.0, 3.75, 1.24),
            root_chord=1.25,
            root_th=0.08,
            tip_xyz_le=(0.0, 4.42, 0.02),
            tip_chord=0.62,
            tip_th=0.04,
            mat_name="Paint_SlateGrey",
        )
    )

    body = join_objects(parts, "WingLoong")
    body = _add_team_wing_stripes(
        body, y_pos=0.14, x_inner=4.85, x_outer=7.65, z_top=1.56, thickness=0.022, width_y=0.46
    )
    cr = (
        "Derived from 'MQ-9 Reaper' by Tyler V Howell (TVHowell) "
        "(https://sketchfab.com/3d-models/eff549610fee4f20904f7b388a3a0830, CC BY 4.0) rear Prop + "
        "original CC0 Blender CAIG Wing Loong II MALE UCAV airframe, upturned winglets, 6 Blue Arrow-7 "
        "ATGM pylons, upward V-tail & ventral fin for Aegis Protocol."
    )
    return _export_air_k3a("wing_loong", body, [prop], cr, max_tris=22000, is_heli=False)


# ---------------------------------------------------------------------------
# 7. INDIA — Kalyani M4 Armored 4x4 Scout (Mbombe 4 family) -> kalyani_m4
#    Real dims: L 6.10 m, W 2.60 m, Roof H 2.48 m, Total H w/ 12.7 mm RWS 3.15 m
# ---------------------------------------------------------------------------
def build_kalyani_m4():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    bpy.data.objects.remove(rem, do_unlink=True)

    # Signature Kalyani M4 / Mbombe 4 massive corner-pushed 4x4 wheels (4.10 m wheelbase, 1.32 m tires!)
    wheels = _place_wheels_from_template(
        tmpl,
        [
            ("Wheel_FL", -1.08, -2.06, 0.66, 0.44, 1.32),
            ("Wheel_FR", +1.08, -2.06, 0.66, 0.44, 1.32),
            ("Wheel_RL", -1.08, +2.04, 0.66, 0.44, 1.32),
            ("Wheel_RR", +1.08, +2.04, 0.66, 0.44, 1.32),
        ],
        hub_mat="Paint_Drab",
        max_tris=820,
    )

    hdb = DetailBuilder("KalyaniHull", get_mat)
    # High-clearance flat-floor mine-protected armored belly tub
    hdb.add_box((1.58, 5.45, 0.56), (0.0, 0.0, 0.88), mat="Steel_Dark", bevel=0.03)
    # Signature Kalyani M4 short-nose faceted monocoque body (L=6.10 m: y=-3.05..+3.05)
    # Almost cab-forward steeply-raked snub nose + tall armored tumblehome sides!
    _add_prism_loft(
        hdb,
        [
            (0.96, [(-1.18, -2.86), (1.18, -2.86), (1.24, 2.98), (-1.24, 2.98)]),
            (1.66, [(-1.26, -3.04), (1.26, -3.04), (1.28, 3.04), (-1.28, 3.04)]),
            (2.46, [(-1.06, -1.72), (1.06, -1.72), (1.10, 2.86), (-1.10, 2.86)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Wide split armored windshield flush on steeply raked front glacis
    for sx in (-1.0, 1.0):
        xa, xb = (0.08, 1.00) if sx > 0 else (-1.00, -0.08)
        _add_flush_quad(
            hdb,
            (xa, -2.56, 1.92),
            (xb, -2.56, 1.92),
            (xb * 0.94, -1.74, 2.44),
            (xa * 0.94, -1.74, 2.44),
            inset_u=0.06,
            inset_v=0.10,
            thick=0.03,
            mat="Window",
        )
        # 3 small armored vision ports along tumblehome side walls
        for y0, y1 in ((-1.38, -0.78), (-0.18, 0.42), (0.98, 1.58)):
            _add_flush_quad(
                hdb,
                (sx * 1.24, y0, 1.78),
                (sx * 1.24, y1, 1.78),
                (sx * 1.12, y1, 2.34),
                (sx * 1.12, y0, 2.34),
                inset_u=0.08,
                inset_v=0.14,
                thick=0.03,
                mat="Window",
            )
        # Angular flared wheel-arch armor boxes & side stowage bins
        hdb.add_box((0.20, 2.28, 0.34), (sx * 1.22, 0.0, 1.04), mat="Paint_Olive", bevel=0.02)
        hdb.add_box((0.26, 0.12, 0.16), (sx * 0.92, -3.05, 1.48), mat="Lamp")
        hdb.add_box((0.18, 0.08, 0.14), (sx * 0.96, 3.05, 1.38), mat="Lamp_Red")
        # Roof equipment rails
        hdb.add_box((0.08, 3.60, 0.12), (sx * 0.98, 0.56, 2.52), mat="Steel_Dark", bevel=0.01)
    # Front armored radiator grille + steel bullbar winch + rear troop ramp & spare wheel
    hdb.add_box((1.38, 0.10, 0.44), (0.0, -3.05, 1.52), mat="Steel_Dark", bevel=0.015)
    hdb.add_box((2.16, 0.24, 0.28), (0.0, -3.10, 1.12), mat="Steel_Dark", bevel=0.02)
    hdb.add_box((1.38, 0.14, 1.28), (0.0, 3.04, 1.76), mat="Paint_Olive", bevel=0.02)
    hdb.add_cyl(0.54, 0.34, (0.58, 3.20, 1.72), rot_deg=(90.0, 0.0, 0.0), mat="Rubber", segs=14)
    hdb.add_cyl(0.28, 0.36, (0.58, 3.20, 1.72), rot_deg=(90.0, 0.0, 0.0), mat="Paint_Drab", segs=12)
    hull = hdb.finish()
    hull.name = "Hull"

    # Compact Indian 12.7 mm NSV RCWS / roof weapon station (y=-0.35, z=2.46)
    tdb = DetailBuilder("KalyaniTurret", get_mat)
    tdb.add_cyl(0.46, 0.14, (0.0, -0.35, 2.53), mat="Paint_Olive", segs=14)
    tdb.add_box((0.52, 0.58, 0.42), (0.0, -0.35, 2.82), mat="Paint_Drab", bevel=0.02)
    tdb.add_box((0.24, 0.30, 0.28), (0.34, -0.36, 2.86), mat="Steel_Dark", bevel=0.015)
    tdb.add_box((0.14, 0.06, 0.14), (0.34, -0.52, 2.86), mat="Lens")
    tdb.add_box((0.20, 0.36, 0.26), (-0.34, -0.34, 2.82), mat="Paint_Olive", bevel=0.015)
    turret = tdb.finish()
    turret.name = "Turret"

    # 12.7 mm NSV heavy machine gun (1.20 m barrel, stays well behind front bumper)
    gdb = DetailBuilder("KalyaniGun", get_mat)
    gdb.add_box((0.14, 0.48, 0.16), (0.0, -0.54, 2.94), mat="Gun_Metal", bevel=0.012)
    _add_cyl_p0_p1(gdb, (0.0, -0.76, 2.95), (0.0, -1.86, 3.00), 0.032, 0.025, 10, "Gun_Metal")
    _add_cyl_p0_p1(gdb, (0.0, -1.84, 3.00), (0.0, -1.96, 3.01), 0.044, 0.042, 10, "Steel_Dark")
    _add_cyl_p0_p1(gdb, (0.0, -1.95, 3.01), (0.0, -1.98, 3.01), 0.020, 0.020, 8, "Bore")
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "4 off-road wheels + original CC0 Blender Indian Kalyani M4 short-nose faceted monocoque 4x4 "
        "scout body, armored vision ports, rear ramp & 12.7 mm NSV RCWS for Aegis Protocol."
    )
    return _finalize_wheeled_k3a("kalyani_m4", hull, turret, gun, wheels, (0.0, -2.00, 3.01), cr)


# ---------------------------------------------------------------------------
# 8. INDIA — BMP-2 Sarath Tracked IFV (30 mm 2A42 + Konkurs-M) -> abhay_ifv
#    Real dims: Hull 6.72 m, Overall 6.74 m, W 3.15 m, H 2.45 m (6 roadwheels)
# ---------------------------------------------------------------------------
def build_abhay_ifv():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/ifv_turret_hq.glb",
        "Hull",
        z_max_track=0.80,
        x_hub_min=1.26,
        z_hub_max=0.74,
        target_track_w=2.98,
        target_track_l=5.55,
        target_track_h=0.72,
        hub_paint_mat="Paint_Olive",
    )
    _shift_objs([gear], dy=0.22)

    hdb = DetailBuilder("Bmp2SarathHull", get_mat)
    # Low-slung BMP-2 belly tub
    hdb.add_box((2.08, 5.65, 0.48), (0.0, 0.16, 0.58), mat="Paint_Olive", bevel=0.025)
    # Classic razor-nosed ultra-low BMP-2 Sarath hull (L=6.72 m: y=-3.42..+3.30, roof z=1.56 m!)
    _add_prism_loft(
        hdb,
        [
            (0.70, [(-1.48, -3.14), (1.48, -3.14), (1.50, 3.24), (-1.50, 3.24)]),
            (1.06, [(-1.56, -3.42), (1.56, -3.42), (1.56, 3.30), (-1.56, 3.30)]),
            (1.56, [(-1.26, -1.10), (1.26, -1.10), (1.30, 3.16), (-1.30, 3.16)]),
        ],
        mat="Paint_Olive",
        bevel=0.03,
    )
    # Iconic BMP-2 ribbed long front glacis engine deck (positive X slope = +12.2 deg!)
    hdb.add_box((1.38, 1.85, 0.06), (-0.28, -2.26, 1.32), rot_deg=(+12.2, 0.0, 0.0), mat="Paint_Drab", bevel=0.01)
    for k in range(7):
        rx = -0.84 + k * 0.18
        hdb.add_box((0.06, 1.72, 0.06), (rx, -2.26, 1.35), rot_deg=(+12.2, 0.0, 0.0), mat="Steel_Dark")
    # Bow trim vane lying folded flush along the sharp BMP-2 nose + side skirts + rear doors
    hdb.add_box((2.58, 0.36, 0.07), (0.0, -3.18, 1.14), rot_deg=(+13.0, 0.0, 0.0), mat="Paint_Drab", bevel=0.015)
    for sx in (-1.0, 1.0):
        hdb.add_box((0.14, 5.72, 0.38), (sx * 1.54, 0.14, 0.90), mat="Paint_Drab", bevel=0.02)
        hdb.add_box((0.20, 0.12, 0.14), (sx * 1.08, -3.30, 1.14), mat="Lamp")
        # Rear troop doors + roof troop hatches
        hdb.add_box((0.64, 0.14, 0.68), (sx * 0.42, 3.28, 1.14), mat="Paint_Drab", bevel=0.02)
        hdb.add_box((0.56, 0.88, 0.08), (sx * 0.56, 2.38, 1.60), mat="Paint_Drab", bevel=0.015)
    # Driver + front passenger hatches on left ahead of turret
    hdb.add_cyl(0.28, 0.09, (0.64, -1.72, 1.46), mat="Paint_Drab", segs=12)
    hdb.add_cyl(0.26, 0.09, (0.64, -0.98, 1.60), mat="Paint_Drab", segs=12)
    hull_body = hdb.finish()
    hull = join_objects([gear, hull_body], "Hull")

    # Iconic flat wide 2-man BMP-2 Sarath hexagonal saucer turret (centered rearward at y=+0.45!)
    tdb = DetailBuilder("Bmp2Turret", get_mat)
    _add_prism_loft(
        tdb,
        [
            (1.56, [(-0.76, -0.58), (0.76, -0.58), (1.16, 0.32), (0.94, 1.42), (-0.94, 1.42), (-1.16, 0.32)]),
            (2.04, [(-0.56, -0.34), (0.56, -0.34), (0.90, 0.38), (0.76, 1.24), (-0.76, 1.24), (-0.90, 0.38)]),
        ],
        mat="Paint_Olive",
        bevel=0.03,
    )
    # Gun mantlet + commander/gunner roof hatches + IR searchlight beside gun
    tdb.add_box((0.52, 0.34, 0.28), (0.0, -0.54, 1.82), mat="Paint_Drab", bevel=0.02)
    tdb.add_cyl(0.14, 0.16, (-0.42, -0.44, 2.02), rot_deg=(90.0, 0.0, 0.0), mat="Steel_Dark", segs=10)
    tdb.add_cyl(0.11, 0.04, (-0.42, -0.53, 2.02), rot_deg=(90.0, 0.0, 0.0), mat="Lens", segs=10)
    for sx in (-0.38, 0.38):
        tdb.add_cyl(0.27, 0.08, (sx, 0.68, 2.08), mat="Paint_Drab", segs=12)
    # 3+3 Tucha smoke grenade tubes on turret cheeks
    for sx in (-1.0, 1.0):
        for k in range(3):
            p0 = (sx * (0.94 + k * 0.06), 0.16 + k * 0.12, 1.82)
            p1 = (sx * (1.08 + k * 0.06), -0.02 + k * 0.12, 1.98)
            _add_cyl_p0_p1(tdb, p0, p1, 0.04, 0.04, 8, "Steel_Dark")
    # SIGNATURE ROOF-MOUNTED 9M113 KONKURS-M ATGM LAUNCHER ON PINTLE (reads at 40 m!)
    tdb.add_cyl(0.08, 0.32, (0.04, 0.34, 2.18), mat="Steel_Dark", segs=10)
    _add_cyl_p0_p1(tdb, (0.04, 0.94, 2.28), (0.04, -0.34, 2.40), 0.095, 0.095, 12, "Paint_Drab")
    _add_cyl_p0_p1(tdb, (0.04, -0.32, 2.40), (0.04, -0.40, 2.41), 0.115, 0.115, 12, "Steel_Dark")
    _add_cyl_p0_p1(tdb, (0.04, -0.39, 2.41), (0.04, -0.42, 2.41), 0.075, 0.075, 10, "Bore")
    _add_cyl_p0_p1(tdb, (0.04, 0.92, 2.28), (0.04, 0.98, 2.27), 0.082, 0.082, 10, "Bore")
    turret = tdb.finish()
    turret.name = "Turret"

    # Single long slender 30 mm 2A42 autocannon (2.42 m long -> ends at y=-3.00, cleanly inside bow -3.42!)
    gdb = DetailBuilder("Bmp2Gun", get_mat)
    muzzle_pt = _add_autocannon_barrel(
        gdb,
        (0.0, -0.58, 1.84),
        barrel_len=2.42,
        pitch_deg=1.8,
        calibre_r=0.036,
        mat="Gun_Metal",
        muzzle_box=True,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'M3 BRADLEY US infantry fighting vehicle' by DerpDude (mansoorsajidp) "
        "(https://sketchfab.com/3d-models/99ab5c2396784da49e26adac2626548d, CC BY 4.0) 6-roadwheel "
        "tracked running gear + original CC0 Blender Indian BMP-2 Sarath sharp ribbed-glacis hull, "
        "wide flat 2-man turret, 30 mm 2A42 autocannon & roof Konkurs-M ATGM launcher for Aegis Protocol."
    )
    return _finalize_k2a("abhay_ifv", hull, turret, gun, muzzle_pt, cr)


# ---------------------------------------------------------------------------
# 9. INDIA — Arjun Mk-1A MBT (7-wheel heavy hull, BIG BOXY Kanchan turret) -> arjun_mk1a
#    Real dims: Hull 7.95 m, Overall 10.64 m, W 3.86 m, H 3.15 m (7 roadwheels)
# ---------------------------------------------------------------------------
def build_arjun_mk1a():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/altay_turret_hq.glb",
        "Hull",
        z_max_track=0.92,
        x_hub_min=1.22,
        z_hub_max=0.84,
        target_track_w=3.58,
        target_track_l=6.95,
        target_track_h=0.92,
        hub_paint_mat="Paint_Drab",
    )

    hdb = DetailBuilder("ArjunHull", get_mat)
    hdb.add_box((2.48, 7.10, 0.68), (0.0, 0.0, 0.72), mat="Paint_Drab", bevel=0.03)
    # Wide heavy 7.95 m Arjun Mk-1A hull (y=-3.98..+3.97, W=3.86 m with heavy Kanchan skirts!)
    _add_prism_loft(
        hdb,
        [
            (0.86, [(-1.82, -3.72), (1.82, -3.72), (1.84, 3.88), (-1.84, 3.88)]),
            (1.36, [(-1.90, -3.98), (1.90, -3.98), (1.90, 3.97), (-1.90, 3.97)]),
            (1.78, [(-1.72, -2.42), (1.72, -2.42), (1.74, 3.82), (-1.74, 3.82)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Heavy slab Kanchan armored side skirts (8 thick modular blocks per side)
    for sx in (-1.0, 1.0):
        for k in range(8):
            sy = -3.15 + k * 0.90
            hdb.add_box((0.20, 0.84, 0.72), (sx * 1.84, sy, 1.18), mat="Paint_Tan" if k < 3 else "Paint_Drab", bevel=0.02)
        hdb.add_box((0.10, 7.15, 0.24), (sx * 1.86, 0.0, 0.74), mat="Rubber", bevel=0.01)
        # Front headlights & mine-plow mounting lugs (Arjun Mk-1A hallmark!)
        hdb.add_box((0.28, 0.16, 0.18), (sx * 1.44, -3.92, 1.44), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.18, 0.06, 0.12), (sx * 1.44, -4.01, 1.44), mat="Lamp")
        hdb.add_box((0.24, 0.24, 0.24), (sx * 0.96, -4.02, 1.06), mat="Steel_Dark", bevel=0.02)
    # Mk-1A glacis ERA applique wedge tiles (flush along +15 deg glacis)
    for k in range(6):
        gx = -1.25 + k * 0.50
        hdb.add_box((0.44, 0.72, 0.14), (gx, -3.22, 1.56), rot_deg=(+15.0, 0.0, 0.0), mat="Paint_Tan", bevel=0.018)
    # Rear engine deck radiator louvers + twin rear exhaust grilles
    hdb.add_box((2.40, 1.75, 0.08), (0.0, 2.75, 1.80), mat="Steel_Dark", bevel=0.015)
    for k in range(6):
        hdb.add_box((2.22, 0.10, 0.06), (0.0, 2.04 + k * 0.28, 1.83), mat="Bore")
    hull_body = hdb.finish()
    hull = join_objects([gear, hull_body], "Hull")

    # SIGNATURE ARJUN MK-1A HUGE WIDE FLAT-FRONTED BOXY KANCHAN TURRET!
    tdb = DetailBuilder("ArjunTurret", get_mat)
    # Massive squared Kanchan composite turret core (W=3.48 m, L=4.45 m, flat tall sides!)
    _add_prism_loft(
        tdb,
        [
            (1.78, [(-1.58, -1.72), (1.58, -1.72), (1.74, -0.45), (1.64, 2.68), (-1.64, 2.68), (-1.74, -0.45)]),
            (2.58, [(-1.46, -1.62), (1.46, -1.62), (1.66, -0.42), (1.58, 2.62), (-1.58, 2.62), (-1.66, -0.42)]),
            (2.74, [(-1.34, -1.42), (1.34, -1.42), (1.50, -0.35), (1.46, 2.48), (-1.46, 2.48), (-1.50, -0.35)]),
        ],
        mat="Paint_Drab",
        bevel=0.04,
    )
    # Mk-1A distinctive angled ERA cheek armor modules & massive boxy gun mantlet
    for sx in (-1.0, 1.0):
        tdb.add_box((1.06, 0.44, 0.74), (sx * 0.96, -1.74, 2.24), rot_deg=(0.0, 0.0, sx * 14.0), mat="Paint_Tan", bevel=0.03)
        # Side bustle stowage racks & armored composite cheek boxes
        tdb.add_box((0.24, 2.48, 0.54), (sx * 1.72, 1.04, 2.26), mat="Paint_Tan", bevel=0.025)
        # Twin 6-barrel smoke discharger banks
        for k in range(3):
            p0 = (sx * 1.62, -0.82 + k * 0.16, 2.38)
            p1 = (sx * 1.82, -1.04 + k * 0.16, 2.58)
            _add_cyl_p0_p1(tdb, p0, p1, 0.048, 0.048, 8, "Steel_Dark")
    # Recessed boxy mantlet + armored gunner primary sight doghouse (right front roof)
    tdb.add_box((0.72, 0.44, 0.56), (0.0, -1.76, 2.24), mat="Steel_Dark", bevel=0.025)
    tdb.add_box((0.46, 0.56, 0.36), (-0.78, -1.06, 2.74), mat="Paint_Tan", bevel=0.02)
    tdb.add_box((0.30, 0.08, 0.22), (-0.78, -1.36, 2.74), mat="Lens")
    # Tall Commander's Panoramic Sight (CPS Mk-II) + 12.7 mm NSVT RCWS on roof + rear bustle rack
    tdb.add_cyl(0.22, 0.44, (-0.76, 0.26, 2.94), mat="Paint_Drab", segs=12)
    tdb.add_box((0.24, 0.10, 0.20), (-0.76, 0.06, 2.98), mat="Lens")
    _add_rcws_mg(tdb, (0.72, 0.32, 2.74), paint_mat="Paint_Tan", scale=1.05)
    tdb.add_box((2.68, 0.68, 0.46), (0.0, 2.88, 2.38), mat="Steel_Dark", bevel=0.02)
    turret = tdb.finish()
    turret.name = "Turret"

    # 120 mm Kanchan rifled gun (5.20 m from mantlet y=-1.68 -> tip at y=-6.88; hull nose=-4.02 -> 2.86 m overhang -> overall 10.85 m!)
    gdb = DetailBuilder("ArjunGun", get_mat)
    p0 = Vector((0.0, -1.68, 2.24))
    fwd = Vector((0.0, -1.0, 0.025)).normalized()
    _add_cyl_p0_p1(gdb, p0 - fwd * 0.15, p0 + fwd * 1.15, 0.155, 0.125, 16, "Paint_Tan")
    _add_cyl_p0_p1(gdb, p0 + fwd * 1.12, p0 + fwd * 5.00, 0.112, 0.092, 16, "Paint_Drab")
    # Prominent cylindrical bore evacuator at mid-barrel
    _add_cyl_p0_p1(gdb, p0 + fwd * 2.08, p0 + fwd * 2.18, 0.106, 0.165, 16, "Paint_Tan")
    _add_cyl_p0_p1(gdb, p0 + fwd * 2.18, p0 + fwd * 2.96, 0.165, 0.165, 16, "Paint_Tan")
    _add_cyl_p0_p1(gdb, p0 + fwd * 2.96, p0 + fwd * 3.06, 0.165, 0.102, 16, "Paint_Tan")
    # Muzzle reference sensor (MRS) + dark bore
    gdb.add_box((0.08, 0.14, 0.14), p0 + fwd * 4.86 + Vector((0.0, 0.0, 0.12)), mat="Steel_Dark")
    _add_cyl_p0_p1(gdb, p0 + fwd * 4.96, p0 + fwd * 5.04, 0.068, 0.068, 12, "Bore")
    muzzle_pt = p0 + fwd * 5.08
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'Altay MBT' by Kellot "
        "(https://sketchfab.com/3d-models/altay-mbt-7bc07521d7b14b34a846fb2e75d1d4ee, CC BY 4.0) "
        "7-roadwheel heavy tracked running gear + original CC0 Blender Indian Arjun Mk-1A wide 3.86 m "
        "Kanchan hull, glacis ERA, massive boxy flat-fronted turret, CPS sight, NSVT RCWS & 120 mm "
        "rifled gun for Aegis Protocol."
    )
    return _finalize_k2a("arjun_mk1a", hull, turret, gun, muzzle_pt, cr)


# ---------------------------------------------------------------------------
# 10. INDIA — K9 Vajra-T 155 mm L/52 Desert SPH (K9 family) -> k9_vajra
#     Real dims: Hull 7.44 m, Overall 12.00 m, W 3.40 m, H 3.35 m (6 roadwheels)
# ---------------------------------------------------------------------------
def build_k9_vajra():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/k2_turret_hq.glb",
        "Hull",
        z_max_track=0.92,
        x_hub_min=1.22,
        z_hub_max=0.86,
        target_track_w=3.22,
        target_track_l=6.55,
        target_track_h=0.90,
        hub_paint_mat="Paint_Tan",
    )

    hdb = DetailBuilder("K9VajraHull", get_mat)
    hdb.add_box((2.24, 6.60, 0.64), (0.0, 0.0, 0.72), mat="Paint_Tan", bevel=0.03)
    # K9 Thunder 7.44 m hull (y=-3.72..+3.72, W=3.40 m, desert-tan Vajra-T livery!)
    _add_prism_loft(
        hdb,
        [
            (0.86, [(-1.64, -3.52), (1.64, -3.52), (1.66, 3.66), (-1.66, 3.66)]),
            (1.36, [(-1.70, -3.72), (1.70, -3.72), (1.70, 3.72), (-1.70, 3.72)]),
            (1.76, [(-1.56, -2.42), (1.56, -2.42), (1.58, 3.58), (-1.58, 3.58)]),
        ],
        mat="Paint_Tan",
        bevel=0.035,
    )
    for sx in (-1.0, 1.0):
        hdb.add_box((0.14, 6.80, 0.56), (sx * 1.66, 0.0, 1.12), mat="Paint_Drab", bevel=0.02)
        hdb.add_box((0.24, 0.14, 0.16), (sx * 1.24, -3.65, 1.40), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.16, 0.06, 0.10), (sx * 1.24, -3.73, 1.40), mat="Lamp")
    # Front-right desert radiator louvers (flush +16 deg glacis) + front A-frame barrel travel lock
    hdb.add_box((1.12, 1.18, 0.06), (-0.58, -2.92, 1.56), rot_deg=(+16.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.012)
    hdb.add_cyl(0.32, 0.10, (0.76, -2.52, 1.80), mat="Paint_Drab", segs=12)
    _add_travel_lock(hdb, nose_y=-3.28, deck_z=1.54, mat="Steel_Dark")
    _add_rear_spades(hdb, hull_rear_y=3.70, width_x=1.22, mat="Steel_Dark")
    hull_body = hdb.finish()
    hull = join_objects([gear, hull_body], "Hull")

    # Rear-set angular K9 Vajra-T turret + distinctive Indian desert APU / AC environmental box!
    tdb = DetailBuilder("K9VajraTurret", get_mat)
    _add_prism_loft(
        tdb,
        [
            (1.76, [(-1.12, -0.78), (1.12, -0.78), (1.56, 0.62), (1.48, 3.56), (-1.48, 3.56), (-1.56, 0.62)]),
            (2.68, [(-0.94, -0.54), (0.94, -0.54), (1.38, 0.68), (1.34, 3.44), (-1.34, 3.44), (-1.38, 0.68)]),
            (2.96, [(-0.82, -0.36), (0.82, -0.36), (1.22, 0.72), (1.20, 3.26), (-1.20, 3.26), (-1.22, 0.72)]),
        ],
        mat="Paint_Tan",
        bevel=0.04,
    )
    # Armored gun trunnion housing + side stowage baskets + commander's cupola & 12.7 mm MG
    tdb.add_box((0.86, 0.68, 0.68), (0.0, -0.74, 2.38), mat="Paint_Drab", bevel=0.025)
    for sx in (-1.0, 1.0):
        tdb.add_box((0.24, 2.28, 0.52), (sx * 1.54, 1.98, 2.28), mat="Paint_Drab", bevel=0.02)
    # Signature Vajra-T desert air-conditioning / APU unit on rear-left bustle roof!
    tdb.add_box((0.86, 0.96, 0.42), (0.58, 2.68, 3.12), mat="Paint_Drab", bevel=0.025)
    tdb.add_box((0.68, 0.08, 0.26), (0.58, 3.18, 3.12), mat="Steel_Dark")
    # Commander hatch & 12.7 mm HMG pintle on right roof
    tdb.add_cyl(0.36, 0.14, (-0.64, 1.24, 3.02), mat="Paint_Drab", segs=12)
    _add_rcws_mg(tdb, (-0.64, 1.24, 3.08), paint_mat="Paint_Tan", scale=0.88)
    turret = tdb.finish()
    turret.name = "Turret"

    # 155 mm L/52 Vajra barrel (7.80 m from trunnion y=-0.56 -> tip at y=-8.30; overall L = 8.30 + 3.72 = 12.02 m!)
    gdb = DetailBuilder("K9VajraGun", get_mat)
    muzzle_pt = _add_155mm_barrel(
        gdb,
        pivot_y=-0.56,
        pivot_z=2.36,
        barrel_len=7.80,
        pitch_deg=7.0,
        paint_mat="Paint_Tan",
        has_recuperators=True,
        slotted_brake=True,
    )
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'K-2 Black Panther' by jjj0605 (pejucho) "
        "(https://sketchfab.com/3d-models/k-2-black-panther-d9f38b6b64c640ccba86e09e82112a57, CC BY 4.0) "
        "6-roadwheel tracked running gear + original CC0 Blender Indian K9 Vajra-T desert-adapted 7.44 m "
        "K9 hull, barrel travel lock, rear spades, angular turret with desert APU/AC pack & 155 mm L/52 "
        "howitzer for Aegis Protocol."
    )
    return _finalize_k2a("k9_vajra", hull, turret, gun, muzzle_pt, cr)


# ---------------------------------------------------------------------------
# 11. INDIA — Pinaka Mk-II MLRS on 8x8 BEML-Tatra T815 Truck (two 6-tube pods) -> pinaka_mlrs
#     Real dims: L 10.20 m (overall 10.35 m), W 2.85 m (3.30 m jacks), H 4.85 m
# ---------------------------------------------------------------------------
def build_pinaka_mlrs():
    _reset_scene()
    donors = _import_donor("assets/models/vehicles/typhoon_mrap_turret_hq.glb", {"Hull"}, "Typh")
    tmpl, rem = _extract_typhoon_wheel_template(donors["Hull"])
    bpy.data.objects.remove(rem, do_unlink=True)

    # Signature BEML-Tatra T815 8x8 2+2 axle layout (tight front pair + mid gap + tight rear pair!)
    wheels = _place_wheels_from_template(
        tmpl,
        [
            ("Wheel_1L", -1.16, -3.52, 0.64, 0.44, 1.28),
            ("Wheel_1R", +1.16, -3.52, 0.64, 0.44, 1.28),
            ("Wheel_2L", -1.16, -1.96, 0.64, 0.44, 1.28),
            ("Wheel_2R", +1.16, -1.96, 0.64, 0.44, 1.28),
            ("Wheel_3L", -1.16, +1.64, 0.64, 0.44, 1.28),
            ("Wheel_3R", +1.16, +1.64, 0.64, 0.44, 1.28),
            ("Wheel_4L", -1.16, +3.18, 0.64, 0.44, 1.28),
            ("Wheel_4R", +1.16, +3.18, 0.64, 0.44, 1.28),
        ],
        hub_mat="Paint_Drab",
        max_tris=640,
    )

    hdb = DetailBuilder("PinakaHull", get_mat)
    # Tatra backbone chassis & deck (L=10.20 m: y=-5.10..+5.10)
    hdb.add_box((1.72, 9.85, 0.46), (0.0, 0.0, 0.94), mat="Steel_Dark", bevel=0.02)
    hdb.add_box((2.70, 7.25, 0.26), (0.0, 1.38, 1.44), mat="Paint_Drab", bevel=0.02)
    # Signature BEML-Tatra T815 forward-control cab (beveled lower nose + vertical cab + sun visor!)
    _add_prism_loft(
        hdb,
        [
            (1.16, [(-1.34, -5.06), (1.34, -5.06), (1.34, -2.52), (-1.34, -2.52)]),
            (2.04, [(-1.36, -5.10), (1.36, -5.10), (1.36, -2.52), (-1.36, -2.52)]),
            (2.96, [(-1.30, -4.82), (1.30, -4.82), (1.30, -2.58), (-1.30, -2.58)]),
        ],
        mat="Paint_Drab",
        bevel=0.035,
    )
    # Tatra roof sun-visor brow + 2-pane armored windshield + side windows
    hdb.add_box((2.58, 0.28, 0.09), (0.0, -4.92, 2.94), rot_deg=(12.0, 0.0, 0.0), mat="Paint_Olive", bevel=0.01)
    for sx in (-1.0, 1.0):
        xa, xb = (0.08, 1.20) if sx > 0 else (-1.20, -0.08)
        _add_flush_quad(
            hdb,
            (xa, -5.08, 2.08),
            (xb, -5.08, 2.08),
            (xb * 0.95, -4.82, 2.86),
            (xa * 0.95, -4.82, 2.86),
            inset_u=0.06,
            inset_v=0.10,
            thick=0.03,
            mat="Window",
        )
        _add_flush_quad(
            hdb,
            (sx * 1.35, -4.62, 2.10),
            (sx * 1.35, -2.92, 2.10),
            (sx * 1.30, -2.92, 2.84),
            (sx * 1.30, -4.62, 2.84),
            inset_u=0.08,
            inset_v=0.12,
            thick=0.03,
            mat="Window",
        )
        hdb.add_box((0.24, 0.10, 0.14), (sx * 1.00, -5.10, 1.48), mat="Lamp")
    # Mid-chassis Pinaka generator/fire-control electronics cabinet between axles 2 and 3
    hdb.add_box((2.38, 1.95, 1.24), (0.0, -0.82, 2.14), mat="Paint_Olive", bevel=0.025)
    hdb.add_box((2.76, 0.28, 0.36), (0.0, -5.12, 1.04), mat="Steel_Dark", bevel=0.02)
    hdb.add_box((1.78, 0.08, 0.44), (0.0, -5.11, 1.66), mat="Steel_Dark", bevel=0.015)
    hull_body = hdb.finish()
    jacks = _add_stabilizer_jacks("PinakaJackF", (-1.46, 1.46), 0.45, 1.38) + _add_stabilizer_jacks(
        "PinakaJackR", (-1.46, 1.46), 4.55, 1.38
    )
    hull = join_objects([hull_body] + jacks, "Hull")

    # Rear turntable pedestal (y=+2.58)
    tdb = DetailBuilder("PinakaTurret", get_mat)
    tdb.add_cyl(1.06, 0.30, (0.0, 2.58, 1.72), mat="Steel_Dark", segs=16)
    tdb.add_box((2.34, 2.30, 0.34), (0.0, 2.64, 2.02), mat="Paint_Olive", bevel=0.025)
    for sx in (-0.86, 0.86):
        tdb.add_box((0.22, 1.04, 0.72), (sx, 3.62, 2.38), mat="Paint_Olive", bevel=0.02)
    turret = tdb.finish()
    turret.name = "Turret"

    # TWO 6-TUBE (3x2) 214 mm PINAKA ROCKET PODS (4.95 m long, elevated +26 deg, distinct cylindrical tubes!)
    gdb = DetailBuilder("PinakaGun", get_mat)
    pod_len = 4.95
    piv_y = 3.74
    piv_z = 2.48
    pitch = 26.0
    rad = math.radians(pitch)
    fwd = Vector((0.0, -math.cos(rad), math.sin(rad)))
    up = Vector((0.0, math.sin(rad), math.cos(rad)))
    c_mid = Vector((0.0, piv_y, piv_z)) + fwd * (pod_len * 0.44) + up * 0.38
    gdb.add_box((0.30, pod_len * 0.84, 0.32), c_mid, rot_deg=(-pitch, 0.0, 0.0), mat="Steel_Dark", bevel=0.02)
    for sx in (-0.70, 0.70):
        p_center = Vector((sx, piv_y, piv_z)) + fwd * (pod_len * 0.44) + up * 0.56
        # Open-framed Pinaka pod collar straps + 6 cylindrical 214 mm launch tubes (3 wide x 2 tall)!
        for frac in (-0.42, 0.0, 0.42):
            gdb.add_box(
                (0.96, 0.22, 0.70),
                p_center + fwd * (pod_len * frac),
                rot_deg=(-pitch, 0.0, 0.0),
                mat="Paint_Drab",
                bevel=0.015,
            )
        for ox in (-0.28, 0.0, 0.28):
            for oz in (-0.15, 0.15):
                t_c = p_center + Vector((ox, 0.0, 0.0)) + up * oz
                p_back = t_c - fwd * (pod_len * 0.50)
                p_front = t_c + fwd * (pod_len * 0.50)
                _add_cyl_p0_p1(gdb, p_back, p_front, 0.125, 0.125, 10, "Paint_Olive")
                _add_cyl_p0_p1(gdb, p_front - fwd * 0.03, p_front + fwd * 0.04, 0.095, 0.095, 8, "Bore")
                _add_cyl_p0_p1(gdb, p_back - fwd * 0.04, p_back + fwd * 0.03, 0.095, 0.095, 8, "Bore")
    muzzle_pt = Vector((0.0, piv_y, piv_z)) + fwd * (pod_len * 0.96) + up * 0.56
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'Typhoon-53949 MRAP' by Inmate (Inmate3108) "
        "(https://sketchfab.com/3d-models/typhoon-53949-mrap-101f595def4f4a5b8bbb288b78175db7, CC BY 4.0) "
        "8 off-road wheels + original CC0 Blender Indian Pinaka Mk-II BEML-Tatra T815 8x8 truck "
        "(2+2 axle spacing), forward-control cab, outriggers & twin 6-tube 214 mm rocket pods for Aegis Protocol."
    )
    return _finalize_wheeled_k3a("pinaka_mlrs", hull, turret, gun, wheels, muzzle_pt, cr)


# ---------------------------------------------------------------------------
# 12. INDIA — Akash Mobile SAM (tracked 6-wheel carrier, 3 big ramjet missiles on rail) -> akash_sam
#     Real dims: Hull 7.10 m, Overall 7.55 m, W 3.25 m, Elevated H 4.85 m (3 x 5.78 m missiles!)
# ---------------------------------------------------------------------------
def build_akash_sam():
    gear = _extract_tracked_running_gear(
        "assets/models/vehicles/k2_turret_hq.glb",
        "Hull",
        z_max_track=0.92,
        x_hub_min=1.22,
        z_hub_max=0.86,
        target_track_w=3.08,
        target_track_l=6.35,
        target_track_h=0.86,
        hub_paint_mat="Paint_Olive",
    )

    hdb = DetailBuilder("AkashHull", get_mat)
    hdb.add_box((2.18, 6.40, 0.58), (0.0, 0.0, 0.68), mat="Paint_Olive", bevel=0.03)
    # Low flat-deck Indian Army tracked Akash launcher chassis (L=7.10 m: y=-3.55..+3.55)
    _add_prism_loft(
        hdb,
        [
            (0.84, [(-1.54, -3.32), (1.54, -3.32), (1.58, 3.48), (-1.58, 3.48)]),
            (1.28, [(-1.62, -3.55), (1.62, -3.55), (1.62, 3.55), (-1.62, 3.55)]),
            (1.72, [(-1.48, -2.18), (1.48, -2.18), (1.50, 3.42), (-1.50, 3.42)]),
        ],
        mat="Paint_Olive",
        bevel=0.035,
    )
    for sx in (-1.0, 1.0):
        hdb.add_box((0.14, 6.55, 0.52), (sx * 1.58, 0.0, 1.08), mat="Paint_Drab", bevel=0.02)
        hdb.add_box((0.24, 0.14, 0.16), (sx * 1.18, -3.46, 1.32), mat="Steel_Dark", bevel=0.015)
        hdb.add_box((0.16, 0.06, 0.10), (sx * 1.18, -3.54, 1.32), mat="Lamp")
        # Side stowage lockers on upper sponsons
        hdb.add_box((0.28, 2.20, 0.34), (sx * 1.44, -0.35, 1.62), mat="Paint_Drab", bevel=0.02)
    # Armored forward crew cabin glacis hatches & front-right radiator grille
    hdb.add_box((1.06, 1.04, 0.06), (-0.54, -2.72, 1.52), rot_deg=(+17.5, 0.0, 0.0), mat="Steel_Dark", bevel=0.012)
    hdb.add_cyl(0.32, 0.10, (0.68, -2.28, 1.76), mat="Paint_Drab", segs=12)
    hdb.add_box((0.88, 0.34, 0.24), (0.0, -2.42, 1.78), mat="Paint_Drab", bevel=0.02)
    hdb.add_box((0.68, 0.06, 0.14), (0.0, -2.60, 1.78), mat="Window")
    hull_body = hdb.finish()
    hull = join_objects([gear, hull_body], "Hull")

    # 360-deg armored turntable pedestal + twin elevating arms (y=+0.82)
    tdb = DetailBuilder("AkashTurret", get_mat)
    tdb.add_cyl(1.16, 0.38, (0.0, 0.82, 1.91), mat="Paint_Drab", segs=16)
    tdb.add_box((1.92, 1.84, 0.56), (0.0, 0.82, 2.34), mat="Paint_Olive", bevel=0.03)
    for sx in (-0.82, 0.82):
        tdb.add_box((0.22, 0.92, 0.72), (sx, 1.12, 2.78), mat="Paint_Drab", bevel=0.02)
    turret = tdb.finish()
    turret.name = "Turret"

    # OPEN 3-RAIL ELEVATING LAUNCHER WITH THREE BIG AKASH RAMJET SAM MISSILES (+32 deg!)
    gdb = DetailBuilder("AkashGun", get_mat)
    piv_y = 1.18
    piv_z = 2.86
    pitch = 32.0
    rad = math.radians(pitch)
    fwd = Vector((0.0, -math.cos(rad), math.sin(rad)))
    up = Vector((0.0, math.sin(rad), math.cos(rad)))
    # Wide open launch-rail crossbar cradle (y along rail, 3 rails at x = -0.82, 0.0, +0.82)
    rail_len = 4.45
    rail_mid = Vector((0.0, piv_y, piv_z)) + fwd * 0.88
    for off in (-1.35, 0.0, 1.35):
        gdb.add_box((2.10, 0.22, 0.20), rail_mid + fwd * off, rot_deg=(-pitch, 0.0, 0.0), mat="Steel_Dark", bevel=0.015)
    for mx in (-0.84, 0.0, 0.84):
        # Individual steel launch rail beam
        rc = Vector((mx, piv_y, piv_z)) + fwd * 0.95 + up * 0.14
        gdb.add_box((0.18, rail_len, 0.14), rc, rot_deg=(-pitch, 0.0, 0.0), mat="Paint_Drab", bevel=0.012)
        # BIG 5.65 m AKASH RAMJET MISSILE sitting atop rail (high-contrast Rocket_White + Band_Yellow!)
        mc = rc + up * 0.30 + fwd * 0.30
        m_tail = mc - fwd * 2.55
        m_nose_base = mc + fwd * 2.05
        m_nose_tip = mc + fwd * 3.05
        # Main cylindrical missile body (D = 0.36 m)
        _add_cyl_p0_p1(gdb, m_tail, m_nose_base, 0.18, 0.18, 14, "Rocket_White")
        # Ogive pointed nosecone
        _add_cyl_p0_p1(gdb, m_nose_base, m_nose_tip, 0.18, 0.025, 14, "Rocket_White")
        # Yellow warhead identification ring + dark nozzle
        _add_cyl_p0_p1(gdb, m_nose_base - fwd * 0.42, m_nose_base - fwd * 0.12, 0.186, 0.186, 14, "Band_Yellow")
        _add_cyl_p0_p1(gdb, m_tail - fwd * 0.12, m_tail, 0.14, 0.17, 12, "Steel_Dark")
        # 4 signature Akash side ramjet air-intake ducts (45 deg diagonals around mid-body!)
        for ang_deg in (45.0, 135.0, 225.0, 315.0):
            ar = math.radians(ang_deg)
            off_v = Vector((math.cos(ar) * 0.21, 0.0, 0.0)) + up * (math.sin(ar) * 0.21)
            _add_cyl_p0_p1(gdb, m_tail + fwd * 0.65 + off_v, m_tail + fwd * 2.55 + off_v, 0.052, 0.048, 8, "Paint_Drab")
        # 4 cruciform mid-body clipped-delta wings & 4 tail control fins
        gdb.add_box((0.92, 0.96, 0.032), mc + fwd * 0.22, rot_deg=(-pitch, 0.0, 0.0), mat="Paint_Olive")
        gdb.add_box((0.032, 0.96, 0.92), mc + fwd * 0.22, rot_deg=(-pitch, 0.0, 0.0), mat="Paint_Olive")
        gdb.add_box((0.72, 0.44, 0.028), m_tail + fwd * 0.26, rot_deg=(-pitch, 0.0, 0.0), mat="Steel_Dark")
        gdb.add_box((0.028, 0.44, 0.72), m_tail + fwd * 0.26, rot_deg=(-pitch, 0.0, 0.0), mat="Steel_Dark")
    muzzle_pt = Vector((0.0, piv_y, piv_z)) + fwd * 4.30 + up * 0.46
    gun = gdb.finish()
    gun.name = "Gun"

    cr = (
        "Derived from 'K-2 Black Panther' by jjj0605 (pejucho) "
        "(https://sketchfab.com/3d-models/k-2-black-panther-d9f38b6b64c640ccba86e09e82112a57, CC BY 4.0) "
        "6-roadwheel tracked running gear + original CC0 Blender Indian Akash Mobile SAM tracked hull, "
        "360-deg pedestal turret, 3-rail elevating launcher & three 5.65 m ramjet missiles for Aegis Protocol."
    )
    return _finalize_k2a("akash_sam", hull, turret, gun, muzzle_pt, cr)


# ---------------------------------------------------------------------------
# 13. INDIA — HAL LCH Prachand Light Attack Helicopter -> prachand_heli
#     Real dims: Fuse L 15.80 m, Main Rotor D 13.20 m (4-blade), Tail Rotor D 2.05 m (4-blade),
#     H 4.70 m, Slim tandem fuselage W 1.35 m, Stub wings 4.60 m, Wheeled gear
# ---------------------------------------------------------------------------
def build_prachand_heli():
    # Harvest clean 4-blade Main_Rotor & 4-blade Tail_Rotor from vetted AH-1Z donor (DevPoly3D, CC BY 4.0)
    donors = _import_donor_nodes("assets/models/aircraft/ah1z_hq.glb", {"Main_Rotor", "Tail_Rotor"})
    main_rotor = donors["Main_Rotor"]
    tail_rotor = donors["Tail_Rotor"]

    # Scale Main_Rotor to Prachand 13.20 m diameter & position atop mast (y=-1.20, z=4.18)
    if count_tris(main_rotor) > 2600:
        decimate_obj(main_rotor, 2400, merge_thresh=0.003)
    mb = world_aabb([main_rotor])
    mcx, mcy, mcz = (mb[0] + mb[1]) * 0.5, (mb[2] + mb[3]) * 0.5, (mb[4] + mb[5]) * 0.5
    cur_md = max(mb[1] - mb[0], mb[3] - mb[2], 1.0)
    msc = 13.20 / cur_md
    for v in main_rotor.data.vertices:
        v.co.x = (v.co.x - mcx) * msc
        v.co.y = (v.co.y - mcy) * msc - 1.20
        v.co.z = (v.co.z - mcz) * msc + 4.18
    main_rotor.data.update()
    _level_coaxial_rotor(main_rotor, Vector((0.0, -1.20, 4.18)))
    assign_air_mat(main_rotor, "Blade")

    # Scale 4-blade Tail_Rotor to 2.05 m diameter & mount on right side of swept tail fin (x=0.38, y=7.62, z=3.75)
    tb = world_aabb([tail_rotor])
    tcx, tcy, tcz = (tb[0] + tb[1]) * 0.5, (tb[2] + tb[3]) * 0.5, (tb[4] + tb[5]) * 0.5
    cur_td = max(tb[3] - tb[2], tb[5] - tb[4], 0.5)
    tsc = 2.05 / cur_td
    for v in tail_rotor.data.vertices:
        v.co.x = (v.co.x - tcx) * tsc + 0.36
        v.co.y = (v.co.y - tcy) * tsc + 7.62
        v.co.z = (v.co.z - tcz) * tsc + 3.72
    tail_rotor.data.update()
    assign_air_mat(tail_rotor, "Blade")

    parts = []
    # Ultra-slim faceted stealthy HAL LCH Prachand tandem fuselage (L=15.40 m: y=-7.55..+7.85, W=1.36 m!)
    fuse_st = [
        (-7.45, 0.14, 0.12, 1.48),   # pointed nose
        (-6.75, 0.44, 0.38, 1.54),   # front gunner nose bay
        (-5.25, 0.62, 0.60, 1.72),   # stepped tandem cockpit front
        (-3.20, 0.68, 0.72, 1.88),   # rear pilot cockpit / stub wing root
        (-0.80, 0.72, 0.74, 1.98),   # main transmission / fuel core
        (1.20, 0.56, 0.58, 2.02),    # faceted taper into slim tailboom
        (3.60, 0.34, 0.38, 2.06),
        (6.40, 0.22, 0.28, 2.12),
        (7.55, 0.14, 0.22, 2.16),    # tail fin root
    ]
    parts.append(_loft_fuselage("PrachFuse", fuse_st, segs=8, mat_name="Paint_DarkGrey"))
    # Angular faceted stealth nose cheeks & stepped flat-glass tandem canopy!
    canopy_st = [
        (-6.20, 0.18, 0.10, 1.92),
        (-5.55, 0.44, 0.34, 2.18),
        (-4.15, 0.48, 0.44, 2.38),   # gunner -> pilot step-up
        (-2.65, 0.52, 0.48, 2.58),   # pilot greenhouse
        (-1.65, 0.44, 0.34, 2.54),
    ]
    parts.append(_loft_fuselage("PrachCanopy", canopy_st, segs=8, mat_name="Glass"))
    # Dark canopy armor frames separating tandem cockpits
    for fy, fz in ((-4.85, 2.28), (-3.40, 2.52)):
        parts.append(_box_air(f"PrachFrame_{fy}", -0.48, 0.48, fy - 0.08, fy + 0.08, fz - 0.32, fz + 0.38, "Paint_DarkGrey", 0.015))

    # Twin dorsal Shakti turboshaft engine nacelles + IR-suppressed upswept exhaust ducts!
    for side in (-1.0, 1.0):
        parts.append(
            _box_air(f"PrachEng_{side}", min(side * 0.22, side * 0.78), max(side * 0.22, side * 0.78), -2.35, 0.95, 2.48, 3.12, "Paint_Olive", 0.06)
        )
        parts.append(
            _cyl_air(f"PrachInt_{side}", (side * 0.50, -2.42, 2.80), (side * 0.50, -2.28, 2.80), 0.22, 0.24, 12, "Dark_Metal")
        )
        parts.append(
            _cyl_air(f"PrachExh_{side}", (side * 0.54, 0.72, 2.78), (side * 0.82, 1.48, 3.04), 0.20, 0.16, 12, "Exhaust")
        )
    # Main rotor mast fairing & transmission housing
    parts.append(_cyl_air("PrachMastFair", (0.0, -1.20, 2.95), (0.0, -1.20, 3.68), 0.34, 0.24, 14, "Paint_Olive"))
    parts.append(_cyl_air("PrachMastShaft", (0.0, -1.20, 3.62), (0.0, -1.20, 4.18), 0.14, 0.14, 12, "Dark_Metal"))

    # Nose EO/IR COMPASS turret ball + chin-mounted 20 mm M621 Nexter turret gun!
    parts.append(_sphere_air("PrachEoBall", (0.0, -7.52, 1.48), 0.28, 14, 10, "Paint_DarkGrey"))
    parts.append(_sphere_air("PrachEoLens", (0.0, -7.76, 1.48), 0.13, 10, 8, "Glass"))
    parts.append(_box_air("PrachGunTur", -0.22, 0.22, -6.48, -5.68, 0.98, 1.32, "Dark_Metal", 0.02))
    parts.append(_cyl_air("PrachGun20", (0.0, -6.42, 1.12), (0.0, -7.88, 1.10), 0.048, 0.036, 10, "Dark_Metal"))

    # Compact swept Prachand stub wings (4.60 m span!) + quad Dhruvastra ATGMs + 70 mm rocket pods
    parts.extend(
        _build_wing_pair(
            "PrachStub",
            root_spec=(0.64, -2.25, -0.45, 1.88, 0.24),
            tip_spec=(2.32, -1.65, -0.65, 1.72, 0.12),
            mat_name="Paint_Olive",
        )
    )
    for side in (-1.0, 1.0):
        # Inner pylon: 12-tube 70 mm FZ275 rocket pod
        ix = side * 1.38
        parts.append(_box_air(f"PrachPylIn_{side}", ix - 0.06, ix + 0.06, -1.78, -0.92, 1.34, 1.80, "Dark_Metal"))
        parts.append(_cyl_air(f"PrachRktPod_{side}", (ix, -2.18, 1.24), (ix, -0.68, 1.24), 0.22, 0.22, 14, "Paint_DarkGrey"))
        # Outer pylon: quad Dhruvastra / Helina ATGM rack (2x2 missiles)
        ox = side * 2.12
        parts.append(_box_air(f"PrachPylOut_{side}", ox - 0.06, ox + 0.06, -1.62, -0.88, 1.28, 1.74, "Dark_Metal"))
        parts.append(_box_air(f"PrachRack_{side}", ox - 0.26, ox + 0.26, -1.52, -0.96, 1.16, 1.32, "Dark_Metal"))
        for dx in (-0.16, 0.16):
            for dz in (-0.12, 0.12):
                parts.extend(
                    _build_missile(
                        f"PrachAtgm_{side}_{dx}_{dz}_",
                        (ox + dx, -1.28, 1.16 + dz),
                        length=1.68,
                        radius=0.065,
                        fin_span=0.18,
                        body_mat="Paint_DarkGrey",
                        nose_mat="Paint_Ordnance",
                        band=False,
                    )
                )
        # Crashworthy splayed fixed wheeled main landing gear (Prachand signature!)
        parts.append(_cyl_air(f"PrachGearLeg_{side}", (side * 0.56, -2.85, 1.26), (side * 1.18, -2.92, 0.34), 0.07, 0.06, 10, "Dark_Metal"))
        parts.append(_cyl_air(f"PrachGearBrace_{side}", (side * 0.54, -2.05, 1.24), (side * 1.14, -2.92, 0.42), 0.045, 0.04, 8, "Dark_Metal"))
        parts.append(_cyl_air(f"PrachWheel_{side}", (side * 1.18 - 0.14, -2.92, 0.32), (side * 1.18 + 0.14, -2.92, 0.32), 0.32, 0.32, 14, "Tyre"))
    # Rear crashworthy tailwheel under tailboom
    parts.append(_cyl_air("PrachTailStrut", (0.0, 5.95, 1.88), (0.0, 6.28, 0.36), 0.055, 0.045, 10, "Dark_Metal"))
    parts.append(_cyl_air("PrachTailWheel", (-0.09, 6.28, 0.22), (0.09, 6.28, 0.22), 0.22, 0.22, 12, "Tyre"))

    # Swept vertical tail fin + mid-tailboom horizontal stabilizer with endplates!
    parts.append(
        _build_fin(
            "PrachTailFin",
            root_xyz_le=(0.0, 6.22, 2.08),
            root_chord=1.35,
            root_th=0.18,
            tip_xyz_le=(0.0, 7.18, 4.38),
            tip_chord=0.82,
            tip_th=0.12,
            mat_name="Paint_DarkGrey",
        )
    )
    parts.extend(
        _build_wing_pair(
            "PrachHStab",
            root_spec=(0.18, 5.25, 6.18, 2.18, 0.12),
            tip_spec=(1.42, 5.42, 6.12, 2.18, 0.07),
            mat_name="Paint_Olive",
        )
    )
    for side in (-1.0, 1.0):
        parts.append(_box_air(f"PrachEndplate_{side}", side * 1.42 - 0.04, side * 1.42 + 0.04, 5.38, 6.16, 1.92, 2.48, "Paint_DarkGrey", 0.01))

    body = join_objects(parts, "Hull")
    cr = (
        "Derived from 'AH-1Z Viper Attack Helicopter – Military Gunship' by DevPoly3D "
        "(https://sketchfab.com/3d-models/ah-1z-viper-attack-helicopter-military-gunship-5dcf02be61c44d6badfca44f71765958, CC BY 4.0) "
        "4-blade Main_Rotor & 4-blade Tail_Rotor + original CC0 Blender Indian HAL LCH Prachand slim "
        "faceted tandem attack helicopter fuselage, stepped flat-glass canopy, 20 mm chin turret, twin "
        "Shakti nacelles, stub wings with Dhruvastra ATGMs & rocket pods and wheeled gear for Aegis Protocol."
    )
    return _export_air_k3a("prachand_heli", body, [main_rotor, tail_rotor], cr, max_tris=28000, is_heli=True)


# ---------------------------------------------------------------------------
# 14. INDIA — HAL Tejas Mk-1A Compact Tailless Compound-Delta Jet -> tejas_mk1a
#     Real dims: L 13.20 m, Wingspan 8.20 m, H 4.40 m, single engine, single fin, NO tailplane!
#     Built cleanly from committed CC BY 4.0 Su-22 retractable gear + original CC0 Blender geometry
#     (never using the provenance-rejected dimal965 upload).
# ---------------------------------------------------------------------------
def build_tejas_mk1a():
    donors = _import_donor_nodes(
        "assets/models/aircraft/su22_hq.glb", {"Wheel_Nose", "Wheel_L", "Wheel_R"}
    )
    w_nose = donors["Wheel_Nose"]
    w_left = donors["Wheel_L"]
    w_right = donors["Wheel_R"]

    def _fit_gear(obj, tx, ty, target_h):
        if count_tris(obj) > 620:
            decimate_obj(obj, 520, merge_thresh=0.002)
        b = world_aabb([obj])
        cx, cy, z0, z1 = (b[0] + b[1]) * 0.5, (b[2] + b[3]) * 0.5, b[4], b[5]
        sc = target_h / max(z1 - z0, 0.1)
        for v in obj.data.vertices:
            v.co.x = (v.co.x - cx) * sc + tx
            v.co.y = (v.co.y - cy) * sc + ty
            v.co.z = (v.co.z - z0) * sc
        obj.data.update()
        for slot in obj.material_slots:
            if slot.material is not None:
                bn = slot.material.name.split(".")[0]
                slot.material = get_air_mat("Tyre" if "tyre" in bn.lower() else "Dark_Metal")

    # Compact Tejas tricycle landing gear stance (ground z=0, fuselage belly z~1.12)
    _fit_gear(w_nose, tx=0.0, ty=-3.65, target_h=1.18)
    _fit_gear(w_left, tx=-1.42, ty=1.22, target_h=1.28)
    _fit_gear(w_right, tx=1.42, ty=1.22, target_h=1.28)

    parts = []
    # Compact area-ruled single-engine HAL Tejas Mk-1A fuselage (13.20 m: y=-6.60..+6.60!)
    fuse_st = [
        (-6.55, 0.04, 0.04, 1.56),   # pointed nose radome tip
        (-5.75, 0.28, 0.26, 1.58),
        (-4.55, 0.48, 0.44, 1.62),   # radome / cockpit junction
        (-2.85, 0.58, 0.52, 1.66),   # single-seat cockpit
        (-0.85, 0.70, 0.58, 1.68),   # wide Y-duct bifurcated intake shoulder
        (1.60, 0.74, 0.58, 1.66),    # single GE F404 fuselage core
        (4.10, 0.66, 0.54, 1.66),
        (5.65, 0.52, 0.48, 1.66),    # single nozzle taper
    ]
    parts.append(_loft_fuselage("TejFuse", fuse_st, segs=32, mat_name="Paint_LightGrey"))
    # Dark Mk-1A AESA radome nosecone + pitot probe + IFR refueling probe on right nose!
    parts.append(_cyl_air("TejRadome", (0.0, -6.58, 1.56), (0.0, -5.52, 1.58), 0.045, 0.31, 22, "Paint_DarkGrey"))
    parts.append(_cyl_air("TejPitot", (0.0, -7.08, 1.56), (0.0, -6.55, 1.56), 0.014, 0.026, 10, "Dark_Metal"))
    parts.append(_cyl_air("TejIfrProbe", (-0.42, -3.95, 1.84), (-0.52, -4.95, 1.82), 0.034, 0.024, 10, "Dark_Metal"))
    # Dorsal avionics spine fairing from rear canopy straight into the single vertical fin
    spine_st = [
        (-1.45, 0.34, 0.24, 2.22),
        (1.20, 0.36, 0.26, 2.24),
        (3.85, 0.28, 0.20, 2.18),
        (5.55, 0.16, 0.12, 2.02),
    ]
    parts.append(_loft_fuselage("TejSpine", spine_st, segs=18, mat_name="Paint_SlateGrey"))

    # Crisp single-seat teardrop bubble canopy (distinctive short compact LCA look)
    canopy_st = [
        (-4.05, 0.14, 0.08, 2.00),
        (-3.55, 0.38, 0.30, 2.18),
        (-2.45, 0.42, 0.38, 2.28),
        (-1.55, 0.34, 0.26, 2.20),
        (-1.10, 0.18, 0.12, 2.12),
    ]
    parts.append(_loft_fuselage("TejCanopy", canopy_st, segs=24, mat_name="Canopy_Glass"))

    # Twin side-mounted Tejas bifurcated Y-duct intakes tucked under the wing leading edge!
    for side in (-1.0, 1.0):
        parts.append(
            _box_air(
                f"TejIntake_{side}",
                min(side * 0.48, side * 1.02),
                max(side * 0.48, side * 1.02),
                -2.05,
                2.85,
                1.28,
                1.86,
                "Paint_SlateGrey",
                0.08,
            )
        )
        parts.append(
            _box_air(
                f"TejIntakeMouth_{side}",
                min(side * 0.56, side * 0.98),
                max(side * 0.56, side * 0.98),
                -2.16,
                -2.00,
                1.34,
                1.80,
                "Paint_DarkGrey",
                0.03,
            )
        )

    # ICONIC HAL TEJAS TAILLESS COMPOUND-DELTA WING (8.20 m span, NO tailplane, NO canards!)
    # Inner crank: ~50 deg sweep (-1.85 -> +0.85 over x=0.65..2.05)
    # Outer crank: ~62 deg sweep (+0.85 -> +3.85 over x=2.05..4.10), straight trailing edge at y=+4.78!
    parts.extend(
        _build_wing_pair(
            "TejDeltaWing",
            root_spec=(0.64, -1.85, 4.78, 1.48, 0.24),
            mid_spec=(2.05, 0.45, 4.78, 1.46, 0.16),
            tip_spec=(4.10, 3.65, 4.78, 1.44, 0.075),
            mat_name="Paint_LightGrey",
        )
    )
    # Underwing elevon actuator fairings (2 per wing), pylons, 2 Sudarshan LGBs & 2 outer Astra AAMs!
    for side in (-1.0, 1.0):
        # Inner pylon: Sudarshan Laser-Guided Bomb (matches india.json!)
        ix = side * 1.65
        parts.append(_box_air(f"TejPylIn_{side}", ix - 0.055, ix + 0.055, 1.05, 2.75, 1.10, 1.46, "Dark_Metal"))
        parts.extend(
            _build_missile(
                f"TejSudarshan_{side}_",
                (ix, 1.90, 0.96),
                length=2.45,
                radius=0.145,
                fin_span=0.52,
                body_mat="Paint_Olive",
                nose_mat="Paint_DarkGrey",
            )
        )
        # Outer pylon: Astra / ASRAAM air-to-air missile
        ox = side * 3.15
        parts.append(_box_air(f"TejPylOut_{side}", ox - 0.045, ox + 0.045, 2.68, 4.10, 1.18, 1.44, "Dark_Metal"))
        parts.extend(
            _build_missile(
                f"TejAstra_{side}_",
                (ox, 3.35, 1.10),
                length=2.75,
                radius=0.072,
                fin_span=0.34,
                body_mat="Paint_Ordnance",
                nose_mat="Dark_Metal",
            )
        )
    # Centerline ventral drop tank
    parts.append(_cyl_air("TejDropTank", (0.0, -0.65, 0.92), (0.0, 2.55, 0.92), 0.22, 0.22, 14, "Paint_LightGrey"))
    parts.append(_cyl_air("TejTankNose", (0.0, -1.25, 0.92), (0.0, -0.65, 0.92), 0.04, 0.22, 12, "Paint_LightGrey"))
    parts.append(_cyl_air("TejTankTail", (0.0, 2.55, 0.92), (0.0, 3.15, 0.92), 0.22, 0.04, 12, "Paint_LightGrey"))

    # SINGLE TALL SWEPT VERTICAL TAIL FIN (with dorsal strake & RWR tip pod; ZERO horizontal tail!)
    parts.append(
        _build_fin(
            "TejSingleFin",
            root_xyz_le=(0.0, 2.15, 2.04),
            root_chord=3.55,
            root_th=0.16,
            tip_xyz_le=(0.0, 4.68, 4.40),
            tip_chord=0.98,
            tip_th=0.065,
            mat_name="Paint_LightGrey",
        )
    )
    parts.append(_cyl_air("TejRwrPod", (0.0, 4.48, 4.38), (0.0, 5.58, 4.38), 0.055, 0.045, 10, "Paint_DarkGrey"))

    # SINGLE GE F404-IN20 AFTERBURNER EXHAUST NOZZLE (centerline!)
    parts.append(_cyl_air("TejNozzle", (0.0, 5.55, 1.66), (0.0, 6.22, 1.66), 0.44, 0.36, 20, "Exhaust"))
    parts.append(_cyl_air("TejNozInner", (0.0, 6.18, 1.66), (0.0, 6.26, 1.66), 0.30, 0.30, 16, "Paint_DarkGrey"))

    body = join_objects(parts, "TejasJet")
    # Crisp flush Team_Stripe bands on outer compound-delta wings
    body = _add_team_wing_stripes(
        body, y_pos=3.75, x_inner=1.75, x_outer=3.45, z_top=1.58, thickness=0.022, width_y=0.68
    )

    cr = (
        "Derived from 'Su17' by manilov.ap "
        "(https://sketchfab.com/3d-models/su17-a5dfc3d488c8441c8468a75ffad1ab75, CC BY 4.0) "
        "retractable Wheel_Nose/Wheel_L/Wheel_R landing gear + original CC0 Blender Indian HAL Tejas "
        "Mk-1A compact single-engine tailless compound-delta fuselage, single vertical tail fin, "
        "Y-duct intakes, Sudarshan LGBs & Astra AAMs for Aegis Protocol."
    )
    return _export_air_k3a("tejas_mk1a", body, [w_nose, w_left, w_right], cr, max_tris=32000, is_heli=False)


BUILDERS = {
    "dongfeng_mengshi": build_dongfeng_mengshi,
    "zbd04a": build_zbd04a,
    "pgz09": build_pgz09,
    "pcl181": build_pcl181,
    "phl16": build_phl16,
    "wing_loong": build_wing_loong,
    "kalyani_m4": build_kalyani_m4,
    "abhay_ifv": build_abhay_ifv,
    "arjun_mk1a": build_arjun_mk1a,
    "k9_vajra": build_k9_vajra,
    "pinaka_mlrs": build_pinaka_mlrs,
    "akash_sam": build_akash_sam,
    "prachand_heli": build_prachand_heli,
    "tejas_mk1a": build_tejas_mk1a,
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
    print("\n=== PASS K3A SUMMARY ===")
    for role, r in results.items():
        print(
            f"  {role:18s} HQ={r['tris_hq']:5d} LOD1={r['tris_lod1']:5d} "
            f"({r['lod1_pct']:4.1f}%) size_m={r['size_m']}"
        )


if __name__ == "__main__":
    main()
