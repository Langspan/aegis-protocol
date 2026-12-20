#!/usr/bin/env python3
"""Headless Blender pipeline to convert the 4 realmodels1 vetted Sketchfab aircraft GLBs
into Aegis Protocol game-ready LOD0 and single-surface LOD1 + ShadowProxy assets.

Processed roles:
  - su57          <- su57_mgg8     (Russian Sukhoi Su-57 Felon, CC0 1.0, textured digital camo)
  - f15ex         <- f15ex_xfortunax (US Boeing F-15EX Eagle II, CC BY 4.0, textured camo)
  - attack_heli_ru<- ka52_maddex88 (Russian Kamov Ka-52 Alligator, CC BY 4.0, coaxial twin rotors)
  - tb2_bayraktar <- tb2_kellot    (Turkish Bayraktar TB2 UCAV, CC BY 4.0, PusherProp)

Usage:
  blender -b -P tools/blender/process_realmodels1_aircraft.py -- [--only role1,role2]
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
from process_sketchfab_aircraft import (
    AIR_MATS,
    assign_air_mat,
    build_aircraft_lod1_and_proxy,
    get_air_mat,
)
from process_sketchfab_vehicles import (
    bake_cross_part_color0,
    count_tris,
    decimate_obj,
    export_scene_glb,
    fix_outward_normals,
    import_clean,
    join_objects,
    normalize_scale_and_ground,
    parent_keep_world,
    repivot_object,
    split_mesh_by_predicate,
    split_sharp_edges,
    total_tris,
    world_aabb,
)

ROOT = Path(__file__).resolve().parents[2]
AIRCRAFT_DIR = ROOT / "assets" / "models" / "aircraft"
SRC_DIR = Path(
    os.environ.get(
        "SF_DL_DIR",
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/sf_dl",
    )
)


def _decimate_preserve_uv(obj, target_tris, merge_thresh=0.0):
    """Decimates a textured mesh while preserving UV seams cleanly."""
    if obj is None or obj.type != "MESH":
        return
    cur = count_tris(obj)
    if cur <= target_tris or target_tris <= 0:
        return
    if merge_thresh > 0.0:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge_thresh)
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()
    cur2 = count_tris(obj)
    if cur2 <= target_tris:
        return
    ratio = max(0.03, min(0.99, float(target_tris) / float(max(cur2, 1))))
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    mod = obj.modifiers.new(name="DecimateUV", type="DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = ratio
    mod.delimit = {"MATERIAL"}
    mod.use_collapse_triangulate = True
    bpy.ops.object.modifier_apply(modifier=mod.name)
    obj.data.validate(verbose=False)
    obj.data.update()


def _export_textured_glb(path, copyright_text, max_dim=1024):
    """Exports GLB keeping used albedo textures downscaled & JPEG-compressed."""
    used_imgs = set()
    for obj in bpy.data.objects:
        if obj.type != "MESH":
            continue
        while len(obj.data.uv_layers) > 1:
            obj.data.uv_layers.remove(obj.data.uv_layers[-1])
        for slot in obj.material_slots:
            mat = slot.material
            if mat and mat.node_tree:
                for node in mat.node_tree.nodes:
                    if node.type == "TEX_IMAGE" and node.image is not None:
                        used_imgs.add(node.image)
    for img in list(bpy.data.images):
        if img not in used_imgs:
            bpy.data.images.remove(img)
        else:
            w, h = img.size[0], img.size[1]
            if max(w, h) > max_dim and w > 0 and h > 0:
                sc = float(max_dim) / float(max(w, h))
                img.scale(max(4, int(w * sc)), max(4, int(h * sc)))
    bpy.ops.export_scene.gltf(
        filepath=str(path),
        export_format="GLB",
        export_yup=True,
        export_apply=False,
        export_texcoords=True,
        export_normals=True,
        export_tangents=False,
        export_attributes=True,
        export_vertex_color="NONE",
        export_materials="EXPORT",
        export_image_format="JPEG",
        export_image_quality=86,
        export_copyright=copyright_text,
    )


def _sample_material_color_at_uv(mat, u, v, img_cache):
    """Samples linear RGB color from a material's Base Color texture or default color."""
    if mat is None or not mat.node_tree:
        return (0.20, 0.23, 0.26)
    bsdf = None
    for n in mat.node_tree.nodes:
        if n.type == "BSDF_PRINCIPLED":
            bsdf = n
            break
    if bsdf is None:
        return (0.20, 0.23, 0.26)
    bc_inp = bsdf.inputs["Base Color"]
    if bc_inp.is_linked:
        src_node = bc_inp.links[0].from_node
        if src_node.type == "TEX_IMAGE" and src_node.image is not None:
            img = src_node.image
            if img.name not in img_cache:
                w, h = img.size[0], img.size[1]
                if w > 0 and h > 0:
                    img_cache[img.name] = (w, h, list(img.pixels[:]))
                else:
                    img_cache[img.name] = None
            entry = img_cache[img.name]
            if entry is not None:
                w, h, px = entry
                uu = u % 1.0
                vv = v % 1.0
                ix = min(w - 1, max(0, int(uu * w)))
                iy = min(h - 1, max(0, int(vv * h)))
                idx = (iy * w + ix) * 4
                r, g, b = px[idx], px[idx + 1], px[idx + 2]
                # Convert sRGB pixel buffer to linear for glTF COLOR_0
                def s2l(c):
                    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
                return (s2l(r), s2l(g), s2l(b))
    c = bc_inp.default_value
    return (float(c[0]), float(c[1]), float(c[2]))


def _build_textured_aircraft_lod1_and_proxy(body, lod1_path, target_ratio, copyright_text):
    """Builds a 1-surface vertex-colored LOD1 sampling the source camo textures into COLOR_0
    plus a ~160-tri voxel ShadowProxy."""
    for o in list(bpy.data.objects):
        if o != body:
            bpy.data.objects.remove(o, do_unlink=True)

    mesh = body.data
    uv_layer = mesh.uv_layers.active.data if mesh.uv_layers else None
    img_cache = {}

    while mesh.color_attributes:
        mesh.color_attributes.remove(mesh.color_attributes[0])
    vcol = mesh.color_attributes.new(name="Color", type="FLOAT_COLOR", domain="CORNER")
    mesh.color_attributes.active_color = vcol
    mesh.color_attributes.render_color_index = 0

    for poly in mesh.polygons:
        mat = (
            body.material_slots[poly.material_index].material
            if poly.material_index < len(body.material_slots)
            else None
        )
        if uv_layer is not None:
            for li in poly.loop_indices:
                uv = uv_layer[li].uv
                rgb = _sample_material_color_at_uv(mat, uv.x, uv.y, img_cache)
                vcol.data[li].color = (rgb[0], rgb[1], rgb[2], 1.0)
        else:
            rgb = _sample_material_color_at_uv(mat, 0.5, 0.5, img_cache)
            for li in poly.loop_indices:
                vcol.data[li].color = (rgb[0], rgb[1], rgb[2], 1.0)
        poly.material_index = 0

    lod1_mat = bpy.data.materials.new(name="Aircraft_LOD1")
    lod1_mat.use_nodes = True
    bsdf = lod1_mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (1.0, 1.0, 1.0, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.16
    bsdf.inputs["Roughness"].default_value = 0.72
    mesh.materials.clear()
    mesh.materials.append(lod1_mat)

    cur = count_tris(body)
    target = max(600, int(cur * target_ratio))
    for thresh in (0.0005, 0.003, 0.015, 0.04):
        if count_tris(body) <= int(target * 1.12):
            break
        decimate_obj(body, target, merge_thresh=thresh)

    proxy = body.copy()
    proxy.data = body.data.copy()
    proxy.name = "ShadowProxy"
    proxy.data.name = "ShadowProxy_Mesh"
    bpy.context.collection.objects.link(proxy)
    parent_keep_world(proxy, body)
    bpy.ops.object.select_all(action="DESELECT")
    proxy.select_set(True)
    bpy.context.view_layer.objects.active = proxy
    rm = proxy.modifiers.new(name="ShadowRemesh", type="REMESH")
    rm.mode = "VOXEL"
    rm.voxel_size = 0.35
    bpy.ops.object.modifier_apply(modifier=rm.name)
    pcur = count_tris(proxy)
    if pcur > 165:
        d2 = proxy.modifiers.new(name="ShadowDec", type="DECIMATE")
        d2.decimate_type = "COLLAPSE"
        d2.ratio = max(0.005, min(1.0, 160.0 / float(max(pcur, 1))))
        d2.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=d2.name)
    for v in proxy.data.vertices:
        v.co *= 0.98
    sh_mat = bpy.data.materials.new(name="Aircraft_Shadow_Proxy")
    sh_mat.use_nodes = True
    proxy.data.materials.clear()
    proxy.data.materials.append(sh_mat)
    while proxy.data.color_attributes:
        proxy.data.color_attributes.remove(proxy.data.color_attributes[0])
    while proxy.data.uv_layers:
        proxy.data.uv_layers.remove(proxy.data.uv_layers[0])
    proxy.data.validate(verbose=False)
    proxy.data.update()

    export_scene_glb(lod1_path, copyright_text)
    return count_tris(body), count_tris(proxy)


def _strip_unused_roughness_to_clean_pbr(mat, rough=0.58, metal=0.20):
    """Keeps Base Color texture intact while normalizing glossy/plastic Sketchfab roughness."""
    if mat is None or not mat.node_tree:
        return
    nt = mat.node_tree
    bsdf = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if bsdf is None:
        return
    for inp_name, val in (("Roughness", rough), ("Metallic", metal)):
        inp = bsdf.inputs.get(inp_name)
        if inp is not None:
            for lk in list(inp.links):
                nt.links.remove(lk)
            inp.default_value = val
    # Remove any secondary UV Map nodes so all textures share UV0 (avoids Godot glTF UV warning)
    for node in list(nt.nodes):
        if node.type == "UVMAP":
            nt.nodes.remove(node)


def _add_team_wing_stripes(body_obj, y_pos, x_inner, x_outer, z_top, thickness=0.05, width_y=0.75):
    """Adds subtle flush upper-wing tactical team ID bands (Team_Stripe material) on L & R wings."""
    mat = bpy.data.materials.get("Team_Stripe")
    if mat is None:
        mat = bpy.data.materials.new(name="Team_Stripe")
        mat.use_nodes = True
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (0.35, 0.38, 0.42, 1.0)
        bsdf.inputs["Metallic"].default_value = 0.08
        bsdf.inputs["Roughness"].default_value = 0.68

    stripes = []
    for side in (-1.0, 1.0):
        bpy.ops.mesh.primitive_cube_add(size=1.0)
        s = bpy.context.active_object
        s.name = f"TeamStripe_{'L' if side < 0 else 'R'}"
        cx = side * (x_inner + x_outer) * 0.5
        wx = abs(x_outer - x_inner)
        for v in s.data.vertices:
            v.co.x = cx + v.co.x * wx
            v.co.y = y_pos + v.co.y * width_y
            v.co.z = z_top + v.co.z * thickness
        s.data.materials.clear()
        s.data.materials.append(mat)
        s.data.update()
        stripes.append(s)
    return join_objects([body_obj] + stripes, body_obj.name)


# ---------------------------------------------------------------------------
# 1. Sukhoi Su-57 Felon (mgg8, CC0 1.0) -> su57
# ---------------------------------------------------------------------------
def build_su57():
    # Nose already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "su57_mgg8" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=20.10)

    airframe_parts = []
    wheel_nose, wheel_l, wheel_r = None, None, None

    for o in meshes:
        if o.name == "Object_7":
            # Contains landing gear below Z=0.96 plus upper intakes/exhausts/cockpit frame above
            gear_all, upper_o = split_mesh_by_predicate(
                o, lambda c, p: c.z < 0.96, "Su57GearAll", "Su57ArchUpper"
            )
            if upper_o is not None:
                _decimate_preserve_uv(upper_o, 4200, merge_thresh=0.002)
                airframe_parts.append(upper_o)
            if gear_all is not None:
                wn, gm = split_mesh_by_predicate(
                    gear_all, lambda c, p: c.y < -1.0, "Wheel_Nose", "Su57GearMain"
                )
                wl, wr = (
                    split_mesh_by_predicate(gm, lambda c, p: c.x < 0.0, "Wheel_L", "Wheel_R")
                    if gm is not None
                    else (None, None)
                )
                for w in (wn, wl, wr):
                    if w is not None:
                        _decimate_preserve_uv(w, 450, merge_thresh=0.005)
                wheel_nose, wheel_l, wheel_r = wn, wl, wr
        else:
            tris = count_tris(o)
            if tris > 12000:
                _decimate_preserve_uv(o, int(tris * 0.44), merge_thresh=0.001)
            elif tris > 4000:
                _decimate_preserve_uv(o, int(tris * 0.55), merge_thresh=0.001)
            airframe_parts.append(o)

    body = join_objects(airframe_parts, "Su57Felon")
    if count_tris(body) > 31500:
        _decimate_preserve_uv(body, 30500, merge_thresh=0.001)

    # Normalize material roughness & give canopy sleek dark glass look while keeping pixel camo!
    for slot in body.material_slots:
        mat = slot.material
        if mat is None:
            continue
        mlow = mat.name.lower()
        if "palettematerial002" in mlow:
            # Canopy glass -> dark tinted reflective glass
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.10, metal=0.35)
            mat.name = "Canopy_Glass"
        elif "su57_" in mlow:
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.60, metal=0.18)
        else:
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.52, metal=0.38)

    # Add subtle tactical wingtip team stripe bands so ownership reads clearly at 40 m
    # Check wing top height around X=+/-5.0, Y=2.8..3.8
    wing_zs = [
        v.co.z for v in body.data.vertices if 4.3 < abs(v.co.x) < 6.0 and 2.5 < v.co.y < 4.5
    ]
    z_wing = max(wing_zs) + 0.015 if wing_zs else 2.05
    body = _add_team_wing_stripes(body, y_pos=3.45, x_inner=4.45, x_outer=6.10, z_top=z_wing, thickness=0.04, width_y=0.55)

    all_objs = [o for o in (body, wheel_nose, wheel_l, wheel_r) if o is not None]
    for w in (wheel_nose, wheel_l, wheel_r):
        if w is not None:
            parent_keep_world(w, body)
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 44.0)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 40000:
        raise RuntimeError(f"su57 exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Sukhoi Su-57 — 054' by mgg8 "
        "(https://sketchfab.com/3d-models/3b5c6ecdbc54480384411551457217a6, CC0 1.0); "
        "scaled to 20.1m +Z forward, separated retractable Wheel_Nose/Wheel_L/Wheel_R, "
        "decimated 84.6k -> <=35k LOD0 preserving digital camo textures, added Team_Stripe "
        "wing bands, built 1-surface vertex-colored LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "su57_hq.glb"
    lod1_path = AIRCRAFT_DIR / "su57_lod1.glb"
    _export_textured_glb(hq_path, cr, max_dim=1024)

    lod1_tris, sh_tris = _build_textured_aircraft_lod1_and_proxy(body, lod1_path, 0.42, cr)
    print(
        f"OK su57                 | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "su57",
        "path": "res://assets/models/aircraft/su57_hq.glb",
        "lod1": "res://assets/models/aircraft/su57_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 2. Boeing F-15EX Eagle II (xFORTUNAx, CC BY 4.0) -> f15ex
# ---------------------------------------------------------------------------
def build_f15ex():
    # Drop hidden cockpit interior, deep intake fan blades & speedbrake actuator rods (~27k wasted tris!)
    DROP_PARENTS = (
        "cockpit_int_",
        "fan_l_",
        "fan_r_",
        "speedbrake_cyl_",
        "speedbrake_rod_",
    )

    # Record parent names BEFORE import_clean unparents objects!
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(SRC_DIR / "f15ex_xfortunax" / "model.glb"))
    parent_by_name = {}
    for o in bpy.data.objects:
        if o.type == "MESH":
            parent_by_name[o.name] = o.parent.name if o.parent else ""

    def drop_pred(o):
        pn = parent_by_name.get(o.name, "")
        return any(pn.startswith(pref) for pref in DROP_PARENTS)

    # Raw nose faces +Y -> rotate 180 deg Z so nose faces -Y (glTF +Z)
    meshes = import_clean(
        SRC_DIR / "f15ex_xfortunax" / "model.glb", rot_z_deg=180.0, drop_pred=drop_pred
    )
    normalize_scale_and_ground(meshes, target_len_y=19.43)

    airframe_parts = []
    gear_n_parts, gear_l_parts, gear_r_parts = [], [], []
    for o in meshes:
        pn = parent_by_name.get(o.name, "")
        if pn.startswith("gear_n_") or pn.startswith("door_n_"):
            gear_n_parts.append(o)
        elif pn.startswith("gear_m_l_") or pn.startswith("door_m_l_") or pn.startswith("gear_m_brace_l"):
            gear_l_parts.append(o)
        elif pn.startswith("gear_m_r_") or pn.startswith("door_m_r_") or pn.startswith("gear_m_brace_r"):
            gear_r_parts.append(o)
        else:
            tris = count_tris(o)
            if pn.startswith("F15_skin_"):
                if tris > 15000:
                    _decimate_preserve_uv(o, int(tris * 0.28), merge_thresh=0.002)
                elif tris > 2000:
                    _decimate_preserve_uv(o, int(tris * 0.45), merge_thresh=0.002)
            elif pn.startswith("nozzle_") or pn.startswith("canopy_3") or pn.startswith("screen_frame_"):
                _decimate_preserve_uv(o, max(450, int(tris * 0.25)), merge_thresh=0.002)
            elif pn.startswith("canopy_glass_") or pn.startswith("screen_glass_"):
                _decimate_preserve_uv(o, max(350, int(tris * 0.30)), merge_thresh=0.002)
            elif tris > 1200:
                _decimate_preserve_uv(o, int(tris * 0.50), merge_thresh=0.002)
            airframe_parts.append(o)

    body = join_objects(airframe_parts, "F15EX")
    wheel_nose = join_objects(gear_n_parts, "Wheel_Nose")
    wheel_l = join_objects(gear_l_parts, "Wheel_L")
    wheel_r = join_objects(gear_r_parts, "Wheel_R")

    for w in (wheel_nose, wheel_l, wheel_r):
        if w is not None:
            for th in (0.015, 0.045, 0.08):
                if count_tris(w) <= 550:
                    break
                decimate_obj(w, 480, merge_thresh=th)
            parent_keep_world(w, body)

    if count_tris(body) > 29000:
        _decimate_preserve_uv(body, 28000, merge_thresh=0.004)

    for slot in body.material_slots:
        mat = slot.material
        if mat is None:
            continue
        if "glass" in mat.name.lower():
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.10, metal=0.35)
            bsdf = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
            if bsdf:
                bsdf.inputs["Base Color"].default_value = (0.05, 0.08, 0.11, 1.0)
        else:
            _strip_unused_roughness_to_clean_pbr(mat, rough=0.58, metal=0.20)

    # Add subtle tactical wingtip team stripe bands on outer upper wings
    wing_zs = [
        v.co.z for v in body.data.vertices if 4.0 < abs(v.co.x) < 5.6 and 2.5 < v.co.y < 5.0
    ]
    z_wing = max(wing_zs) + 0.015 if wing_zs else 2.55
    body = _add_team_wing_stripes(body, y_pos=3.65, x_inner=4.15, x_outer=5.75, z_top=z_wing, thickness=0.04, width_y=0.55)

    all_objs = [o for o in (body, wheel_nose, wheel_l, wheel_r) if o is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 44.0)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 40000:
        raise RuntimeError(f"f15ex exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'F-15EX Eagle II - Game-Ready Jet' by xFORTUNAx "
        "(https://sketchfab.com/3d-models/ff701d5bbc1f483dbd6d46db3008c12f, CC BY 4.0); "
        "rotated 180 deg to +Z forward, dropped internal cockpit/fan geometry, separated "
        "retractable Wheel_Nose/Wheel_L/Wheel_R, decimated 184k -> <=35k LOD0 preserving "
        "camo albedo texture, added Team_Stripe wing bands, built 1-surface LOD1 + "
        "ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "f15ex_hq.glb"
    lod1_path = AIRCRAFT_DIR / "f15ex_lod1.glb"
    _export_textured_glb(hq_path, cr, max_dim=1024)

    lod1_tris, sh_tris = _build_textured_aircraft_lod1_and_proxy(body, lod1_path, 0.42, cr)
    print(
        f"OK f15ex                | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "f15ex",
        "path": "res://assets/models/aircraft/f15ex_hq.glb",
        "lod1": "res://assets/models/aircraft/f15ex_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 3. Kamov Ka-52 Alligator (maddex88, CC BY 4.0) -> attack_heli_ru
# ---------------------------------------------------------------------------
def _level_coaxial_rotor(rotor_obj, hub_pivot):
    """Levels a forward-tilted coaxial rotor cleanly into the horizontal XY plane around hub_pivot
    so it spins flat around vertical Z (Godot Y) with zero wobble."""
    # Fit best-fit tilt angle (pitch around X) from outer blade vertices (r > 1.5 m)
    sum_yz = 0.0
    sum_yy = 0.0
    for v in rotor_obj.data.vertices:
        dx = v.co.x - hub_pivot.x
        dy = v.co.y - hub_pivot.y
        dz = v.co.z - hub_pivot.z
        if dx * dx + dy * dy > 2.25:
            sum_yz += dy * dz
            sum_yy += dy * dy
    if sum_yy > 1e-4:
        pitch = math.atan2(sum_yz, sum_yy)
        # Rotate by -pitch around X centered at hub_pivot
        rot_m = Matrix.Rotation(-pitch, 4, "X")
        for v in rotor_obj.data.vertices:
            rel = v.co - hub_pivot
            v.co = hub_pivot + (rot_m @ rel)
        rotor_obj.data.update()


def build_ka52():
    # Nose already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "ka52_maddex88" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_len_y=16.00)

    LOWER_ROTOR_KEYS = (
        "rotor2_",
        "nosic_1_",
        "cylinder_6_",
        "cylinder_1_",
        "rotor_part_",
        "leaf_2_",
        "leaf_3_",
        "boole_02",
        "loft_nurbs_6",
        "loft_nurbs_7",
        "loft_nurbs_8",
        "cap_1_4_",
        "cap_2_4_",
        "cap_1_5_",
        "cap_2_5_",
        "cap_1_6_",
        "cap_2_6_",
    )
    UPPER_ROTOR_KEYS = (
        "boole_9_cylinder_3",
        "cylinder_7_",
        "cylinder_2_",
        "boole_2_02",
        "boole_3_02",
        "boole_4_02",
        "loft_nurbs_3",
        "loft_nurbs_4",
        "loft_nurbs_5",
        "cap_1__0",
        "cap_2__0",
        "cap_1_2_",
        "cap_2_2_",
        "cap_1_3_",
        "cap_2_3_",
    )

    hull_parts, lower_parts, upper_parts = [], [], []
    mast_obj = None

    for o in meshes:
        nlow = o.name.lower()
        tris = count_tris(o)

        if any(nlow.startswith(k) for k in LOWER_ROTOR_KEYS):
            if nlow.startswith(("leaf_", "boole_02")):
                assign_air_mat(o, "Blade")
                decimate_obj(o, 750, merge_thresh=0.003)
            else:
                assign_air_mat(o, "Dark_Metal")
                if tris > 1800:
                    decimate_obj(o, 1500, merge_thresh=0.004)
            lower_parts.append(o)
        elif any(nlow.startswith(k) for k in UPPER_ROTOR_KEYS):
            if nlow.startswith(("boole_2_02", "boole_3_02", "boole_4_02")):
                assign_air_mat(o, "Blade")
                decimate_obj(o, 750, merge_thresh=0.003)
            else:
                assign_air_mat(o, "Dark_Metal")
                if tris > 1800:
                    decimate_obj(o, 1500, merge_thresh=0.004)
            upper_parts.append(o)
        elif nlow.startswith("rotor_08"):
            # Central stationary coaxial rotor mast shaft
            assign_air_mat(o, "Dark_Metal")
            mast_obj = o
            hull_parts.append(o)
        elif "cabine_glass" in nlow:
            assign_air_mat(o, "Glass")
            hull_parts.append(o)
        elif "cabine_steel" in nlow:
            assign_air_mat(o, "Dark_Metal")
            decimate_obj(o, 1100, merge_thresh=0.003)
            hull_parts.append(o)
        elif "wheel" in nlow:
            assign_air_mat(o, "Tyre")
            decimate_obj(o, 450, merge_thresh=0.004)
            hull_parts.append(o)
        elif "back_leg" in nlow or "boole_5" in nlow or "loft_nurbs_material #45" in nlow or "_8_" in nlow:
            assign_air_mat(o, "Dark_Metal")
            decimate_obj(o, 500, merge_thresh=0.004)
            hull_parts.append(o)
        elif "bombs_" in nlow:
            # Underwing rocket pods & Vikhr ATGM rails
            assign_air_mat(o, "Paint_Olive")
            decimate_obj(o, 2200, merge_thresh=0.003)
            hull_parts.append(o)
        else:
            # Main Ka-52 fuselage, stub wings, vertical & horizontal tail -> VKS dark slate grey
            assign_air_mat(o, "Paint_DarkGrey")
            hull_parts.append(o)

    # Measure exact rotor mast centerline BEFORE joining
    if mast_obj is not None:
        mx0, mx1, my0, my1, mz0, mz1 = world_aabb([mast_obj])
        hub_x = (mx0 + mx1) * 0.5
        hub_y = (my0 + my1) * 0.5
    else:
        hub_x, hub_y = 0.0, -1.42

    fuse = join_objects(hull_parts, "Hull")
    main_rotor = join_objects(lower_parts, "Main_Rotor")
    upper_rotor = join_objects(upper_parts, "Main_Rotor_Upper")

    # Compute hub Z for lower & upper rotors from near-hub vertices (r < 0.8 m)
    def hub_z_of(rot_obj, fallback_z):
        zs = [
            v.co.z
            for v in rot_obj.data.vertices
            if (v.co.x - hub_x) ** 2 + (v.co.y - hub_y) ** 2 < 0.64
        ]
        return (min(zs) + max(zs)) * 0.5 if zs else fallback_z

    lz0, lz1 = world_aabb([main_rotor])[4:6]
    uz0, uz1 = world_aabb([upper_rotor])[4:6]
    lower_pivot = Vector((hub_x, hub_y, hub_z_of(main_rotor, (lz0 + lz1) * 0.5)))
    upper_pivot = Vector((hub_x, hub_y, hub_z_of(upper_rotor, (uz0 + uz1) * 0.5)))

    # Level both coaxial rotors flat into horizontal plane so counter-rotation has zero wobble!
    _level_coaxial_rotor(main_rotor, lower_pivot)
    _level_coaxial_rotor(upper_rotor, upper_pivot)

    repivot_object(main_rotor, lower_pivot)
    repivot_object(upper_rotor, upper_pivot)
    parent_keep_world(main_rotor, fuse)
    parent_keep_world(upper_rotor, fuse)

    all_objs = [fuse, main_rotor, upper_rotor]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 40000:
        raise RuntimeError(f"attack_heli_ru Ka-52 exceeded 40k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Ka-52' by maddex88 "
        "(https://sketchfab.com/3d-models/a7f227659c1a42ec92ea7329ab1d90d6, CC BY 4.0); "
        "scaled to 16.0m +Z forward, separated coaxial twin Main_Rotor and "
        "Main_Rotor_Upper nodes leveled for flat counter-rotation, decimated hubs & gear "
        "85.6k -> <=28k LOD0, assigned AircraftMaterials vehicle_pbr slots, baked COLOR_0, "
        "built single-surface LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "ka52_hq.glb"
    lod1_path = AIRCRAFT_DIR / "ka52_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(fuse, lod1_path, 0.42, cr)
    print(
        f"OK attack_heli_ru       | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "attack_heli_ru",
        "path": "res://assets/models/aircraft/ka52_hq.glb",
        "lod1": "res://assets/models/aircraft/ka52_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


# ---------------------------------------------------------------------------
# 4. Bayraktar TB2 (Kellot, CC BY 4.0) -> tb2_bayraktar
# ---------------------------------------------------------------------------
def build_tb2():
    # Nose already faces -Y in Blender (glTF +Z)
    meshes = import_clean(SRC_DIR / "tb2_kellot" / "model.glb", rot_z_deg=0.0)
    normalize_scale_and_ground(meshes, target_width_x=12.00)

    body_parts, prop_parts = [], []
    for o in meshes:
        mname = (
            o.material_slots[0].material.name.lower()
            if o.material_slots and o.material_slots[0].material
            else ""
        )
        tris = count_tris(o)
        if mname == "angles":
            # Rear 2-blade pusher propeller (tb2_ruzgargulleri_9)
            assign_air_mat(o, "Blade")
            decimate_obj(o, 750, merge_thresh=0.004)
            prop_parts.append(o)
            continue
        elif mname == "bomb":
            assign_air_mat(o, "Paint_DarkGrey")
            decimate_obj(o, 1400, merge_thresh=0.004)
        elif mname == "bomb_yellow":
            assign_air_mat(o, "Band_Yellow")
        elif mname == "camera":
            assign_air_mat(o, "Glass")
            decimate_obj(o, 450, merge_thresh=0.003)
        elif mname == "material.001":
            assign_air_mat(o, "Dark_Metal")
        elif mname == "tekerlek":
            assign_air_mat(o, "Tyre")
            decimate_obj(o, 380, merge_thresh=0.004)
        else:
            # Airframe fuselage, high-aspect wings, inverted-V twin-boom tail -> tactical light grey
            assign_air_mat(o, "Paint_Grey")
            if tris > 4500:
                decimate_obj(o, int(tris * 0.55), merge_thresh=0.003)
            elif tris > 2500:
                decimate_obj(o, int(tris * 0.45), merge_thresh=0.003)
        body_parts.append(o)

    body = join_objects(body_parts, "TB2Bayraktar")
    prop = join_objects(prop_parts, "PusherProp")

    if count_tris(body) > 17500:
        decimate_obj(body, 16500, merge_thresh=0.003)

    # Add subtle upper-wing tactical team stripes following the exact wing dihedral flush
    in_zs = [v.co.z for v in body.data.vertices if 2.6 < abs(v.co.x) < 3.0 and -0.75 < v.co.y < 0.15]
    out_zs = [v.co.z for v in body.data.vertices if 4.2 < abs(v.co.x) < 4.6 and -0.75 < v.co.y < 0.15]
    z_in = max(in_zs) if in_zs else 1.42
    z_out = max(out_zs) if out_zs else 1.50
    dihedral_deg = math.degrees(math.atan2(z_out - z_in, 1.6))
    z_mid = (z_in + z_out) * 0.5 + 0.006
    bm_st = bmesh.new()
    for side in (-1.0, 1.0):
        x0_s, x1_s = sorted((side * 2.8, side * 4.4))
        z0_s = z_in if abs(x0_s) < abs(x1_s) else z_out
        z1_s = z_out if abs(x0_s) < abs(x1_s) else z_in
        y_f, y_b = -0.54, -0.22
        v0 = bm_st.verts.new((x0_s, y_f, z0_s - 0.008))
        v1 = bm_st.verts.new((x1_s, y_f, z1_s - 0.008))
        v2 = bm_st.verts.new((x1_s, y_b, z1_s - 0.008))
        v3 = bm_st.verts.new((x0_s, y_b, z0_s - 0.008))
        v4 = bm_st.verts.new((x0_s, y_f, z0_s + 0.010))
        v5 = bm_st.verts.new((x1_s, y_f, z1_s + 0.010))
        v6 = bm_st.verts.new((x1_s, y_b, z1_s + 0.010))
        v7 = bm_st.verts.new((x0_s, y_b, z0_s + 0.010))
        for quad in (
            (v4, v5, v6, v7),
            (v3, v2, v1, v0),
            (v0, v1, v5, v4),
            (v2, v3, v7, v6),
            (v1, v2, v6, v5),
            (v3, v0, v4, v7),
        ):
            bm_st.faces.new(quad)
    bmesh.ops.recalc_face_normals(bm_st, faces=bm_st.faces)
    st_mesh = bpy.data.meshes.new("TB2TeamStripeMesh")
    bm_st.to_mesh(st_mesh)
    bm_st.free()
    st_obj = bpy.data.objects.new("TB2TeamStripe", st_mesh)
    bpy.context.collection.objects.link(st_obj)
    assign_air_mat(st_obj, "Team_Stripe")
    _ = dihedral_deg, z_mid
    body = join_objects([body, st_obj], "TB2Bayraktar")

    if prop is not None:
        px0, px1, py0, py1, pz0, pz1 = world_aabb([prop])
        repivot_object(prop, Vector((0.0, (py0 + py1) * 0.5, (pz0 + pz1) * 0.5)))
        parent_keep_world(prop, body)

    all_objs = [o for o in (body, prop) if o is not None]
    for o in all_objs:
        fix_outward_normals(o, weld_dist=0.0005)
        split_sharp_edges(o, 42.0)
    bake_cross_part_color0(all_objs)

    x0, x1, y0, y1, z0, z1 = world_aabb(all_objs)
    size_gltf = [round(x1 - x0, 3), round(z1 - z0, 3), round(y1 - y0, 3)]
    hq_tris = total_tris(all_objs)
    if hq_tris > 25000:
        raise RuntimeError(f"tb2_bayraktar exceeded 25k LOD0 budget ({hq_tris})")

    cr = (
        "Derived from 'Bayraktar TB2' by Kellot "
        "(https://sketchfab.com/3d-models/097dbe6815c24f31957c111cd922a7cd, CC BY 4.0); "
        "scaled to 12.0m wingspan +Z forward, separated spinning PusherProp node, "
        "decimated 30.6k -> <=19k LOD0, assigned AircraftMaterials tactical grey PBR + "
        "Team_Stripe wing bands, baked COLOR_0, built 1-surface LOD1 + ShadowProxy for Aegis Protocol."
    )

    hq_path = AIRCRAFT_DIR / "tb2_bayraktar_hq.glb"
    lod1_path = AIRCRAFT_DIR / "tb2_bayraktar_lod1.glb"
    export_scene_glb(hq_path, cr)

    lod1_tris, sh_tris = build_aircraft_lod1_and_proxy(body, lod1_path, 0.42, cr)
    print(
        f"OK tb2_bayraktar        | HQ={hq_tris:5d} ({hq_path.stat().st_size//1024:4d}KB) "
        f"| LOD1={lod1_tris:5d} (+{sh_tris}sh) | size_m={size_gltf}"
    )
    return {
        "role": "tb2_bayraktar",
        "path": "res://assets/models/aircraft/tb2_bayraktar_hq.glb",
        "lod1": "res://assets/models/aircraft/tb2_bayraktar_lod1.glb",
        "size_m": size_gltf,
        "tris_hq": hq_tris,
        "tris_lod1": lod1_tris,
    }


BUILDERS = {
    "su57": build_su57,
    "f15ex": build_f15ex,
    "attack_heli_ru": build_ka52,
    "tb2_bayraktar": build_tb2,
}


def main():
    only = None
    if "--" in sys.argv:
        extra = sys.argv[sys.argv.index("--") + 1 :]
        if "--only" in extra:
            idx = extra.index("--only")
            if idx + 1 < len(extra):
                only = set(extra[idx + 1].split(","))

    results = {}
    for role, fn in BUILDERS.items():
        if only is not None and role not in only:
            continue
        results[role] = fn()

    out_json = Path(
        "/Users/jonlange/claude-tmp/claude-501/s/675190927382/scratchpad/agy/realmodels1_aircraft_meta.json"
    )
    out_json.parent.mkdir(parents=True, exist_ok=True)
    prev = json.loads(out_json.read_text()) if out_json.exists() else {}
    prev.update(results)
    out_json.write_text(json.dumps(prev, indent=2))
    print("WROTE", out_json)


if __name__ == "__main__":
    main()
