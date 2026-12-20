#!/usr/bin/env python3
"""Headless Blender pipeline to upgrade Abrams (tank_urban) and T-90M (tank_heavy)
turret-split GLBs with Sketchfab Military Landvehicle Kit 1.2 guns and details.

Reads the unmodified `tank_{urban,heavy}_{hq,lod1}.glb` sources (so this script is
100% idempotent), splits Hull / Turret / Gun / Muzzle using `split_turrets.py` rules,
replaces the thin Gun barrel with the kit's detailed 120mm gun (with bellows, thermal
sleeves, fume extractor, MRS mirror shroud, and muzzle) for Abrams and the smoothbore
120mm/125mm gun for T-90M, adds tasteful details (CITV commander's sight, tow hooks &
cables, pioneer tools, and T-90M side skirt armor plates), bakes COLOR_0 (AO/wear/height)
using `upgrade_vehicles.py` so `vehicle_pbr.gdshader` matches seamlessly, and writes:
  - `assets/models/vehicles/tank_urban_turret_hq.glb`
  - `assets/models/vehicles/tank_urban_turret_lod1.glb`
  - `assets/models/vehicles/tank_heavy_turret_hq.glb`
  - `assets/models/vehicles/tank_heavy_turret_lod1.glb`

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/kitbash_tank_guns.py -- \
      --kit /path/to/veh_kit/model.glb [--only tank_urban,tank_heavy]
"""

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import split_turrets as st
import upgrade_vehicles as uv

ROOT = Path(__file__).resolve().parents[2]
VEHICLES_DIR = ROOT / "assets" / "models" / "vehicles"


def count_tris(obj):
    if obj is None or obj.type != "MESH":
        return 0
    obj.data.calc_loop_triangles()
    return len(obj.data.loop_triangles)


def world_bbox(obj):
    pts = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    mx = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mn, mx


def get_or_make_mat(name):
    """Returns a clean Blender material matching `VehicleMaterials` recipe names."""
    existing = bpy.data.materials.get(name)
    if existing is not None:
        return existing
    mat = bpy.data.materials.new(name=name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    if name in uv.MAT_PRESETS:
        rgb, metal, rough = uv.MAT_PRESETS[name]
        bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
        bsdf.inputs["Metallic"].default_value = metal
        bsdf.inputs["Roughness"].default_value = rough
    else:
        bsdf.inputs["Base Color"].default_value = (0.20, 0.22, 0.20, 1.0)
        bsdf.inputs["Metallic"].default_value = 0.2
        bsdf.inputs["Roughness"].default_value = 0.72
    return mat


def extract_kit_assembly(kit_by_name, parts_spec, name, decimate_tris=0, weld_dist=0.0005):
    """Clones and joins [(kit_node_name, mat_name), ...] preserving relative offsets."""
    clones = []
    for src_nm, mat_nm in parts_spec:
        src = kit_by_name.get(src_nm)
        if src is None:
            print(f"WARN: missing kit part {src_nm}")
            continue
        obj = src.copy()
        obj.data = src.data.copy()
        obj.name = f"{name}_{src_nm}"
        bpy.context.collection.objects.link(obj)
        obj.parent = None
        obj.matrix_world = src.matrix_world.copy()
        bpy.ops.object.select_all(action="DESELECT")
        obj.select_set(True)
        bpy.context.view_layer.objects.active = obj
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        mat = get_or_make_mat(mat_nm)
        obj.data.materials.clear()
        obj.data.materials.append(mat)
        # Ensure clean UV map exists for glTF export.
        if not obj.data.uv_layers:
            obj.data.uv_layers.new(name="UVMap")
        clones.append(obj)

    if not clones:
        return None
    bpy.ops.object.select_all(action="DESELECT")
    for c in clones:
        c.select_set(True)
    bpy.context.view_layer.objects.active = clones[0]
    if len(clones) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name

    # Recenter geometry at its bounding box center.
    mn, mx = world_bbox(joined)
    ctr = (mn + mx) * 0.5
    for v in joined.data.vertices:
        v.co -= ctr
    joined.data.update()

    if decimate_tris > 0 and count_tris(joined) > decimate_tris:
        bpy.ops.object.select_all(action="DESELECT")
        joined.select_set(True)
        bpy.context.view_layer.objects.active = joined
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.mesh.remove_doubles(threshold=weld_dist)
        bpy.ops.object.mode_set(mode="OBJECT")
        cur = count_tris(joined)
        if cur > decimate_tris:
            mod = joined.modifiers.new(name="Decimate", type="DECIMATE")
            mod.decimate_type = "COLLAPSE"
            mod.ratio = max(0.003, min(1.0, float(decimate_tris) / float(cur)))
            mod.use_collapse_triangulate = True
            bpy.ops.object.modifier_apply(modifier=mod.name)

    # Restore crisp hard-surface creases for vehicle_pbr edge-wear baking.
    bm = bmesh.new()
    bm.from_mesh(joined.data)
    bm.edges.ensure_lookup_table()
    bm.normal_update()
    sharp = []
    for e in bm.edges:
        if len(e.link_faces) == 2:
            dot = max(-1.0, min(1.0, e.link_faces[0].normal.dot(e.link_faces[1].normal)))
            if math.acos(dot) > math.radians(42.0):
                sharp.append(e)
    if sharp:
        bmesh.ops.split_edges(bm, edges=sharp)
    bm.to_mesh(joined.data)
    bm.free()
    joined.data.update()
    return joined


def place_assembly(obj, scale_xyz, rot_deg, world_pos):
    """Transforms `obj` vertices directly into world space (scale -> rotate -> translate)."""
    if isinstance(scale_xyz, (int, float)):
        sx = sy = sz = float(scale_xyz)
    else:
        sx, sy, sz = scale_xyz
    rot = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix()
    pos = Vector(world_pos)
    for v in obj.data.vertices:
        p = Vector((v.co.x * sx, v.co.y * sy, v.co.z * sz))
        v.co = (rot @ p) + pos
    obj.data.update()


def build_tank_gun_object(kit_by_name, role, is_lod1, gun_pivot_bl, muzzle_pt_bl):
    """Builds the replacement detailed 120mm / smoothbore Gun mesh pivoted at `gun_pivot_bl`."""
    if role == "tank_urban":
        paint = "Paint_GreyGreen"
        parts = [
            ("120mm_tank_gun_bellows_33", "Steel_Dark"),
            ("120mm_tank_gun_sleeves_38", paint),
            ("120mm_tank_gun_fume_extractor_35", paint),
            ("120mm_tank_gun_muzzle_37", "Gun_Metal"),
            ("120mm_tank_gun_mirror_ shroud_36", "Steel_Dark"),
            ("120mm_tank_gun_bolts_34", "Steel_Dark"),
        ]
        target_tris = 850 if is_lod1 else 2600
    else:
        paint = "Paint_Tan"
        parts = [
            ("120mm_tank_smoothbore_main_65", paint),
            ("120mm_tank_smoothbore_fume_extractor_64", paint),
            ("120mm_tank_smoothbore_clamp_63", "Steel_Dark"),
            ("120mm_tank_smoothbore_bolts_62", "Steel_Dark"),
            ("120mm_tank_smoothbore_mirror_66", "Steel_Dark"),
            ("120mm_tank_smoothbore_muzzle_67", "Gun_Metal"),
        ]
        target_tris = 800 if is_lod1 else 2400

    gun = extract_kit_assembly(kit_by_name, parts, "Gun", decimate_tris=target_tris)
    # Fit the barrel from slightly inside the mantlet (+0.30m behind gun_pivot) out to muzzle_pt_bl!
    mn, mx = world_bbox(gun)
    cur_len = mx.y - mn.y
    # Gun points along -Y in Blender (glTF +Z).
    breech_y = gun_pivot_bl.y + 0.35
    muzzle_y = muzzle_pt_bl.y
    desired_len = abs(breech_y - muzzle_y)
    scale_len = desired_len / max(cur_len, 0.01)
    # Give barrel heroic, unmistakable modern 120mm/125mm thickness (~0.40m fume extractor diameter).
    scale_rad = scale_len * 1.18

    for v in gun.data.vertices:
        # Map mx.y -> breech_y, mn.y -> muzzle_y, centered at gun_pivot_bl.x, gun_pivot_bl.z.
        y_world = breech_y - (mx.y - v.co.y) * scale_len
        x_world = gun_pivot_bl.x + v.co.x * scale_rad
        z_world = gun_pivot_bl.z + v.co.z * scale_rad
        v.co = Vector((x_world, y_world, z_world))
    gun.data.update()
    return gun


def raycast_top_z(mesh_obj, x, y, fallback_z):
    """Returns exact top surface Z and normal on `mesh_obj` at (x, y)."""
    bm = bmesh.new()
    bm.from_mesh(mesh_obj.data)
    bvh = BVHTree.FromBMesh(bm)
    loc, nrm, _, _ = bvh.ray_cast(Vector((x, y, 6.0)), Vector((0.0, 0.0, -1.0)), 10.0)
    bm.free()
    if loc is not None:
        return loc.z, nrm.normalized()
    return fallback_z, Vector((0.0, 0.0, 1.0))


def build_kit_details(kit_by_name, role, is_lod1, hull_base, turret_base):
    """Builds tasteful hull and turret details snapped cleanly onto Hull and Turret armor."""
    paint = "Paint_GreyGreen" if role == "tank_urban" else "Paint_Tan"
    hull_extras = []
    turret_extras = []

    # 1. Commander's Independent Thermal Viewer (CITV) on open flat turret roof!
    citv_parts = [
        ("rotating_commanders_sight_base_218", paint),
        ("rotating_commanders_sight_main_221", paint),
        ("rotating_commanders_sight_doors_220", "Steel_Dark"),
        ("rotating_commanders_sight_optics_box_223", "Steel_Dark"),
        ("rotating_commanders_sight_optics_222", "Lens"),
        ("rotating_commanders_sight_bolts_219", "Steel_Dark"),
        ("rotating_commanders_sight_wiper_224", "Steel_Dark"),
    ]
    citv = extract_kit_assembly(
        kit_by_name, citv_parts, "CITV", decimate_tris=280 if is_lod1 else 820
    )
    if citv is not None:
        cx, cy = (-0.82, -0.58) if role == "tank_urban" else (0.78, -0.05)
        roof_z, _ = raycast_top_z(turret_base, cx, cy, 2.77)
        mn, mx = world_bbox(citv)
        half_h = (mx.z - mn.z) * 0.5 * 0.42
        place_assembly(citv, 0.42, (0, 0, 0), (cx, cy, roof_z + half_h - 0.03))
        turret_extras.append(citv)

    # 2. Front glacis tow hooks (left & right).
    hook_parts = [
        ("tow_hook_02_main_189", "Steel_Dark"),
        ("tow_hook_02_pin_190", "Steel_Dark"),
        ("tow_hook_02_shackle_191", "Steel_Dark"),
    ]
    hook_tris = 120 if is_lod1 else 320
    front_y = -3.72 if role == "tank_urban" else -3.55
    hook_z = 1.15 if role == "tank_urban" else 1.12
    for side_x in (-1.02, 1.02):
        hk = extract_kit_assembly(
            kit_by_name, hook_parts, f"TowHook_{side_x}", decimate_tris=hook_tris
        )
        if hk is not None:
            place_assembly(hk, 0.28, (0, 0, 0), (side_x, front_y, hook_z))
            hull_extras.append(hk)

    # 3. Pioneer tools (shovel + axe) stowed flush along left & right rear hull deck!
    tool_tris = 120 if is_lod1 else 320
    shovel = extract_kit_assembly(
        kit_by_name,
        [
            ("shovel_bracket_42", "Steel_Dark"),
            ("shovel_handle_43", paint),
            ("shovel_head_44", "Steel_Dark"),
        ],
        "Shovel",
        decimate_tris=tool_tris,
    )
    if shovel is not None:
        sx, sy = 1.56, 2.30
        dz, _ = raycast_top_z(hull_base, sx, sy, 1.88)
        place_assembly(shovel, 0.44, (0, 90, 0), (sx, sy, dz + 0.05))
        hull_extras.append(shovel)

    axe = extract_kit_assembly(
        kit_by_name,
        [
            ("axe_brackets_39", "Steel_Dark"),
            ("axe_handle_40", paint),
            ("axe_head_41", "Steel_Dark"),
        ],
        "Axe",
        decimate_tris=tool_tris,
    )
    if axe is not None:
        ax, ay = -1.56, 2.30
        dz, _ = raycast_top_z(hull_base, ax, ay, 1.88)
        place_assembly(axe, 0.44, (0, -90, 0), (ax, ay, dz + 0.05))
        hull_extras.append(axe)

    # 5. For T-90M (tank_heavy): heavy bolted side-skirt armor plates along left & right hull sides!
    if role == "tank_heavy":
        plate_parts = [
            ("bazooka_plate_01_main_28", "Paint_Tan"),
            ("bazooka_plate_01_bolts_27", "Steel_Dark"),
        ]
        for side_sign, rot_z in [(-1.0, 90.0), (1.0, -90.0)]:
            pl = extract_kit_assembly(
                kit_by_name,
                plate_parts,
                f"SkirtPlate_{side_sign}",
                decimate_tris=200 if is_lod1 else 400,
            )
            if pl is not None:
                mn, mx = world_bbox(pl)
                sx = 5.40 / max(mx.x - mn.x, 0.01)
                sy = 0.09 / max(mx.y - mn.y, 0.01)
                sz = 0.76 / max(mx.z - mn.z, 0.01)
                place_assembly(pl, (sx, sy, sz), (0, 0, rot_z), (side_sign * 1.94, 0.0, 1.08))
                hull_extras.append(pl)

    return hull_extras, turret_extras


def join_and_bake_part(base_obj, extras, pivot_bl, name, bake_whole_ref_objs=None):
    """Joins `extras` into `base_obj`, bakes COLOR_0 AO/wear/height on new geometry, and shifts by -pivot_bl."""
    # Bake vertex colors (R=AO, G=convex wear, B=normalized height) on every new extra object
    # in world space BEFORE shifting to local pivot so height dust & AO match the hull/turret!
    for ex in extras:
        uv.bake_vertex_ao_wear_height(ex)
        # Override B channel height using true vehicle height (0..2.2m) so turret/gun don't get ground mud!
        mesh = ex.data
        col_attr = mesh.color_attributes.active_color
        if col_attr is not None:
            verts = mesh.vertices
            for poly in mesh.polygons:
                for loop_idx in poly.loop_indices:
                    vi = mesh.loops[loop_idx].vertex_index
                    z_norm = max(0.0, min(1.0, verts[vi].co.z / uv.DUST_HEIGHT_CAP))
                    c = col_attr.data[loop_idx].color
                    col_attr.data[loop_idx].color = (c[0], c[1], z_norm, 1.0)

    # Ensure `base_obj` is in world space if extras are being joined into it.
    objs = [base_obj] + extras if base_obj is not None else list(extras)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    joined = bpy.context.view_layer.objects.active
    joined.name = name
    joined.data.name = f"{name}_Mesh"

    if pivot_bl.length_squared > 0.0:
        for v in joined.data.vertices:
            v.co -= pivot_bl
    joined.data.update()
    joined.data.validate(verbose=False)
    return joined


def upgrade_tank(role, suffix, kit_path):
    is_lod1 = suffix == "lod1"
    spec = st.TURRET_SPECS[role]
    src_path = VEHICLES_DIR / f"{role}_{suffix}.glb"
    dst_path = VEHICLES_DIR / f"{role}_turret_{suffix}.glb"
    if not src_path.exists():
        print(f"SKIP {role}_{suffix}: missing {src_path}")
        return False

    st.clear_scene()
    bpy.ops.import_scene.gltf(filepath=str(src_path))
    meshes = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for m in meshes:
        m.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    src_obj = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    groups = st.classify_polygons(src_obj.data, spec["classify"])
    turret_pivot = st.gltf_to_blender(spec["turret_pivot"])
    gun_pivot = st.gltf_to_blender(spec["gun_pivot"])
    muzzle_pt = st.gltf_to_blender(spec["muzzle"])

    # Keep Hull and Turret in WORLD coordinates first so extras align & bake cleanly.
    hull_base = st.make_part_object(src_obj, "Hull_Base", groups["hull"], Vector((0.0, 0.0, 0.0)))
    turret_base = st.make_part_object(src_obj, "Turret_Base", groups["turret"], Vector((0.0, 0.0, 0.0)))
    bpy.data.objects.remove(src_obj, do_unlink=True)

    # Import Sketchfab Vehicle Parts Kit and extract gun + details.
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(kit_path))
    kit_objs = [o for o in bpy.data.objects if o not in before]
    kit_by_name = {
        (o.parent.name if o.parent else o.name): o
        for o in kit_objs
        if o.type == "MESH"
    }

    gun_world = build_tank_gun_object(kit_by_name, role, is_lod1, gun_pivot, muzzle_pt)
    hull_extras, turret_extras = build_kit_details(
        kit_by_name, role, is_lod1, hull_base, turret_base
    )

    # Remove raw kit objects from scene before baking & exporting.
    for o in kit_objs:
        if o.name in bpy.data.objects:
            bpy.data.objects.remove(o, do_unlink=True)

    # Join extras into Hull & Turret, bake COLOR_0 on new kit parts, and shift to exact pivots!
    hull_obj = join_and_bake_part(hull_base, hull_extras, Vector((0.0, 0.0, 0.0)), "Hull")
    hull_obj.location = Vector((0.0, 0.0, 0.0))

    turret_obj = join_and_bake_part(turret_base, turret_extras, turret_pivot, "Turret")
    turret_obj.location = turret_pivot

    gun_obj = join_and_bake_part(None, [gun_world], gun_pivot, "Gun")
    gun_obj.parent = turret_obj
    gun_obj.location = gun_pivot - turret_pivot

    muzzle = bpy.data.objects.new("Muzzle", None)
    bpy.context.collection.objects.link(muzzle)
    muzzle.parent = gun_obj
    muzzle.location = muzzle_pt - gun_pivot

    export_objs = [hull_obj, turret_obj, gun_obj, muzzle]
    bpy.ops.object.select_all(action="DESELECT")
    for o in export_objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = hull_obj

    copyright_text = (
        "Derived from vinish.dev free 3D model (CC BY 4.0) and Military Landvehicle Kit 1.2 "
        "by britdawgmasterfunk (Sketchfab, CC BY 4.0): 120mm/smoothbore gun, CITV sight, "
        "tow gear, pioneer tools, and armor plates, with baked COLOR_0 AO/wear for Aegis Protocol."
    )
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

    h_tris = count_tris(hull_obj)
    t_tris = count_tris(turret_obj)
    g_tris = count_tris(gun_obj)
    total = h_tris + t_tris + g_tris
    print(
        f"OK {role:12s} {suffix:4s} | Hull={h_tris:6d} + Turret={t_tris:5d} + Gun={g_tris:4d} "
        f"= {total:6d} tris ({dst_path.stat().st_size // 1024:4d} KB)"
    )
    return True


def main():
    argv = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    kit_path = None
    only = ["tank_urban", "tank_heavy"]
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

    for role in only:
        upgrade_tank(role, "hq", kit_path)
        upgrade_tank(role, "lod1", kit_path)


if __name__ == "__main__":
    main()
