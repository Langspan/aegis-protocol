#!/usr/bin/env python3
"""Headless Blender 5.3 pipeline to build detailed PBR LOD0 + LOD1 base buildings.

Upgrades the two hero base structures for 4-8 m close-up inspection while keeping
distinct, unmistakable silhouettes at 40 m strategic RTS zoom:
- `construction_yard`: Reinforced concrete pad curbing, armored command/engineering
  shelter with blast doors, recessed windows, rooftop HVAC & radar/comms mast, heavy
  overhead fabrication gantry crane with trolley/hook, generator skid, steel girder
  rack, and fuel drum cluster.
- `war_factory`: Hardened ribbed blast-concrete armored vehicle assembly hangar with
  buttresses, recessed armored bay opening & sliding blast doors, interior overhead
  bridge crane rail, side logistics annex with exhaust stacks, industrial roof vents,
  exterior hoist boom, warning beacons, and hazard-striped vehicle exit ramp.

Bakes COLOR_0 (R=geometric AO, G=convex edge wear, B=normalized height) across the
assembled BVH for Godot's `vehicle_pbr.gdshader` (`VehicleMaterials`) and exports:
- `assets/models/structures/construction_yard_hq.glb` / `construction_yard_lod1.glb`
- `assets/models/structures/war_factory_hq.glb` / `war_factory_lod1.glb`

Usage:
  blender -b -P tools/blender/build_base_buildings.py
"""

import json
import math
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
STRUCT_DIR = ROOT / "assets" / "models" / "structures"

MAT_PRESETS = {
    "Paint_Tan": ((0.55, 0.49, 0.36), 0.06, 0.78),
    "Paint_Sand": ((0.57, 0.51, 0.38), 0.06, 0.78),
    "Paint_Grey": ((0.36, 0.37, 0.36), 0.08, 0.82),
    "Paint_Drab": ((0.30, 0.29, 0.22), 0.08, 0.80),
    "Paint_Yellow": ((0.68, 0.50, 0.14), 0.08, 0.74),
    "Paint_Olive": ((0.25, 0.29, 0.19), 0.08, 0.80),
    "Steel_Dark": ((0.16, 0.17, 0.18), 0.76, 0.46),
    "Gun_Metal": ((0.20, 0.21, 0.23), 0.86, 0.36),
    "Track": ((0.18, 0.17, 0.16), 0.62, 0.66),
    "Rubber": ((0.08, 0.085, 0.09), 0.00, 0.90),
    "Window": ((0.06, 0.09, 0.12), 0.10, 0.28),
    "Lamp": ((0.92, 0.89, 0.78), 0.15, 0.14),
    "Lamp_Red": ((0.60, 0.06, 0.05), 0.05, 0.22),
    "Bore": ((0.03, 0.03, 0.03), 0.00, 0.94),
    "Band_Yellow": ((0.76, 0.62, 0.14), 0.00, 0.62),
}

AO_SAMPLES = 32
AO_MAX_DIST = 4.2


def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_materials():
    mats = {}
    for name, (rgb, metal, rough) in MAT_PRESETS.items():
        mat = bpy.data.materials.new(name=name)
        nt = mat.node_tree
        nt.nodes.clear()
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        bsdf.inputs["Base Color"].default_value = (rgb[0], rgb[1], rgb[2], 1.0)
        bsdf.inputs["Metallic"].default_value = metal
        bsdf.inputs["Roughness"].default_value = rough
        nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
        mats[name] = mat
    return mats


class MeshBuilder:
    """Accumulates beveled industrial subparts into one bmesh with named material slots."""

    def __init__(self, name, mats):
        self.name = name
        self.mats = mats
        self.bm = bmesh.new()
        self.mat_order = []
        self.mat_map = {}

    def mat_idx(self, mat_name):
        if mat_name not in self.mat_map:
            self.mat_map[mat_name] = len(self.mat_order)
            self.mat_order.append(self.mats[mat_name])
        return self.mat_map[mat_name]

    def _assign(self, verts, mat_name, smooth=False, xform=None):
        vset = set(verts)
        if xform is not None:
            for v in verts:
                v.co = xform @ v.co
        midx = self.mat_idx(mat_name)
        seen = set()
        for v in verts:
            for f in v.link_faces:
                if f not in seen and all(fv in vset for fv in f.verts):
                    seen.add(f)
                    f.material_index = midx
                    f.smooth = smooth

    def add_box(self, center, size, mat_name, rot_euler=(0.0, 0.0, 0.0), bevel=0.0):
        ret = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = ret["verts"]
        sx, sy, sz = size
        xf = (
            Matrix.Translation(Vector(center))
            @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
            @ Matrix.Diagonal((sx, sy, sz, 1.0))
        )
        if bevel > 0.0:
            vset = set(verts)
            edges = list(
                {e for v in verts for e in v.link_edges if all(ev in vset for ev in e.verts)}
            )
            for v in verts:
                v.co = xf @ v.co
            bev = bmesh.ops.bevel(
                self.bm,
                geom=edges,
                offset=bevel,
                segments=1,
                profile=0.5,
                affect="EDGES",
                clamp_overlap=True,
            )
            all_verts = [v for v in (vset | set(bev.get("verts", []))) if v.is_valid]
            self._assign(all_verts, mat_name, smooth=False)
        else:
            self._assign(verts, mat_name, smooth=False, xform=xf)

    def add_cylinder(
        self, center, radius, height, mat_name, segments=14, rot_euler=(0.0, 0.0, 0.0), smooth=True
    ):
        ret = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=segments,
            radius1=radius,
            radius2=radius,
            depth=height,
        )
        xf = Matrix.Translation(Vector(center)) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        self._assign(ret["verts"], mat_name, smooth=smooth, xform=xf)

    def add_arch_segment(
        self,
        y_center,
        length,
        radius_x,
        radius_z,
        z_base,
        thickness,
        mat_name,
        steps=14,
    ):
        """Builds a thick semi-cylindrical concrete/steel bunker arch running along Y."""
        hy = length * 0.5
        midx = self.mat_idx(mat_name)
        ring_out_f = []
        ring_out_b = []
        ring_in_f = []
        ring_in_b = []
        for i in range(steps + 1):
            ang = math.pi * (float(i) / float(steps))
            ca = math.cos(ang)
            sa = math.sin(ang)
            ox = ca * radius_x
            oz = z_base + sa * radius_z
            ix = ca * max(radius_x - thickness, 0.1)
            iz = z_base + sa * max(radius_z - thickness, 0.1)
            ring_out_f.append(self.bm.verts.new((ox, y_center + hy, oz)))
            ring_out_b.append(self.bm.verts.new((ox, y_center - hy, oz)))
            ring_in_f.append(self.bm.verts.new((ix, y_center + hy, iz)))
            ring_in_b.append(self.bm.verts.new((ix, y_center - hy, iz)))

        def quad(a, b, c, d, smooth=False):
            try:
                f = self.bm.faces.new((a, b, c, d))
                f.material_index = midx
                f.smooth = smooth
            except ValueError:
                pass

        for i in range(steps):
            quad(ring_out_b[i], ring_out_f[i], ring_out_f[i + 1], ring_out_b[i + 1], smooth=True)
            quad(ring_in_f[i], ring_in_b[i], ring_in_b[i + 1], ring_in_f[i + 1], smooth=True)
            quad(ring_out_f[i], ring_in_f[i], ring_in_f[i + 1], ring_out_f[i + 1], smooth=False)
            quad(ring_in_b[i], ring_out_b[i], ring_out_b[i + 1], ring_in_b[i + 1], smooth=False)
        quad(ring_out_b[0], ring_in_b[0], ring_in_f[0], ring_out_f[0])
        quad(ring_in_b[steps], ring_out_b[steps], ring_out_f[steps], ring_in_f[steps])

    def finalize(self):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(self.name)
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mat in self.mat_order:
            mesh.materials.append(mat)
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        return obj


def build_construction_yard(mats):
    """Builds a 14 x 12 m heavy military Construction Yard with command module & gantry crane."""
    b = MeshBuilder("ConstructionYard", mats)

    # Heavy concrete perimeter curb & armored steel fabrication deck.
    b.add_box((0.0, 0.0, 0.14), (14.2, 11.8, 0.28), "Paint_Grey", bevel=0.06)
    b.add_box((1.9, -0.4, 0.30), (8.2, 9.6, 0.08), "Track", bevel=0.02)
    for y in (-5.65, 5.65):
        b.add_box((0.0, y, 0.34), (13.8, 0.36, 0.24), "Paint_Grey", bevel=0.04)
    for x in (-6.85, 6.85):
        b.add_box((x, 0.0, 0.34), (0.36, 11.2, 0.24), "Paint_Grey", bevel=0.04)
    for sx in (-6.5, 6.5):
        for sy in (-5.3, 5.3):
            b.add_box((sx, sy, 0.44), (0.65, 0.65, 0.32), "Band_Yellow", bevel=0.04)

    # Armored Command & Engineering Module (west side, X = -4.2).
    b.add_box((-4.2, 0.3, 1.85), (4.6, 9.2, 3.2), "Paint_Tan", bevel=0.10)
    b.add_box((-4.2, 0.3, 3.55), (4.85, 9.45, 0.26), "Paint_Drab", bevel=0.06)
    # Structural wall ribs along command bunker.
    for y in (-3.6, -1.8, 0.0, 1.8, 3.6):
        b.add_box((-6.52, y, 1.85), (0.24, 0.28, 3.15), "Steel_Dark", bevel=0.03)
        b.add_box((-1.88, y, 1.85), (0.22, 0.26, 3.15), "Steel_Dark", bevel=0.03)
    # Armored control observation bay overlooking the construction gantry.
    b.add_box((-2.25, 2.2, 2.75), (1.35, 3.6, 1.35), "Paint_Drab", bevel=0.06)
    for wy in (1.1, 2.2, 3.3):
        b.add_box((-1.56, wy, 2.82), (0.12, 0.82, 0.56), "Window")
        b.add_box((-1.53, wy, 3.16), (0.22, 0.90, 0.08), "Steel_Dark")
    # Reinforced double blast door facing fabrication bay.
    b.add_box((-1.88, -1.7, 1.35), (0.18, 2.2, 2.2), "Steel_Dark", bevel=0.03)
    b.add_box((-1.78, -1.7, 1.35), (0.10, 1.9, 1.95), "Gun_Metal", bevel=0.02)
    b.add_box((-1.74, -1.7, 2.55), (0.22, 2.4, 0.16), "Band_Yellow")

    # Rooftop HVAC chillers, armored vents, comms mast and satellite dish.
    for hy in (-2.6, -1.0):
        b.add_box((-4.6, hy, 4.05), (1.45, 1.1, 0.78), "Paint_Grey", bevel=0.05)
        b.add_cylinder((-4.6, hy, 4.48), 0.36, 0.12, "Steel_Dark", segments=12)
    b.add_box((-3.2, 2.4, 4.15), (1.2, 1.2, 0.95), "Paint_Grey", bevel=0.05)
    # Lattice comms mast + radar dish + red aviation beacon.
    b.add_cylinder((-3.2, 2.4, 5.9), 0.12, 2.8, "Steel_Dark", segments=10)
    for rz in (4.9, 5.6, 6.3, 6.9):
        b.add_box((-3.2, 2.4, rz), (0.68, 0.68, 0.06), "Steel_Dark")
    b.add_cylinder(
        (-3.2, 2.78, 6.55), 0.62, 0.16, "Paint_Grey", segments=16, rot_euler=(math.radians(72), 0, 0)
    )
    b.add_cylinder((-3.2, 2.4, 7.42), 0.13, 0.22, "Lamp_Red", segments=10)

    # Heavy Overhead Steel Fabrication Gantry Crane (spanning X = -0.8 to +6.1).
    for gx in (-0.65, 5.95):
        for gy in (-4.4, 0.0, 4.4):
            # Footing pedestal + heavy I-beam steel column.
            b.add_box((gx, gy, 0.52), (0.72, 0.72, 0.48), "Paint_Grey", bevel=0.04)
            b.add_box((gx, gy, 3.15), (0.34, 0.34, 4.9), "Paint_Yellow", bevel=0.03)
            b.add_box((gx, gy, 3.15), (0.44, 0.12, 4.85), "Steel_Dark")
        # Longitudinal top runway girder.
        b.add_box((gx, 0.0, 5.68), (0.46, 9.6, 0.56), "Paint_Yellow", bevel=0.04)
        b.add_box((gx, 0.0, 5.98), (0.22, 9.5, 0.12), "Gun_Metal")
        # Diagonal knee bracing tucked cleanly under the top runway girder.
        for sy in (-1.0, 1.0):
            b.add_box(
                (gx, sy * 3.85, 5.02),
                (0.20, 1.30, 0.20),
                "Steel_Dark",
                rot_euler=(-sy * math.radians(42), 0.0, 0.0),
            )
    # Movable twin-girder overhead crane bridge + hoist trolley + yellow hook block.
    bridge_y = 0.85
    for by in (bridge_y - 0.55, bridge_y + 0.55):
        b.add_box((2.65, by, 6.32), (7.4, 0.36, 0.62), "Paint_Yellow", bevel=0.04)
    b.add_box((-0.65, bridge_y, 6.18), (0.68, 1.75, 0.42), "Steel_Dark", bevel=0.03)
    b.add_box((5.95, bridge_y, 6.18), (0.68, 1.75, 0.42), "Steel_Dark", bevel=0.03)
    # Hoist trolley & cables + hook block suspended over workbay.
    b.add_box((2.85, bridge_y, 6.72), (1.35, 1.45, 0.55), "Steel_Dark", bevel=0.04)
    b.add_cylinder(
        (2.85, bridge_y, 6.95), 0.28, 0.95, "Gun_Metal", segments=12, rot_euler=(0, math.pi / 2, 0)
    )
    for cx in (2.62, 3.08):
        b.add_cylinder((cx, bridge_y, 4.95), 0.035, 3.1, "Gun_Metal", segments=8)
    b.add_box((2.85, bridge_y, 3.25), (0.68, 0.38, 0.58), "Band_Yellow", bevel=0.04)
    b.add_box((2.85, bridge_y, 2.82), (0.16, 0.16, 0.36), "Steel_Dark")

    # Fabrication bay workpieces: prefab armor bulkhead frame, steel I-beam stack, generator & drums.
    b.add_box((2.85, 0.85, 0.92), (3.1, 2.2, 1.15), "Paint_Drab", bevel=0.06)
    b.add_box((2.85, 0.85, 1.56), (2.4, 1.6, 0.22), "Steel_Dark", bevel=0.03)
    # Stacked steel girder supply rack.
    for row in range(3):
        b.add_box((2.6, -3.15 + row * 0.42, 0.62), (3.8, 0.24, 0.26), "Steel_Dark", bevel=0.02)
        b.add_box((2.6, -3.15 + row * 0.42, 0.90), (3.6, 0.22, 0.24), "Gun_Metal", bevel=0.02)
    # Diesel field generator skid (southeast corner).
    b.add_box((4.4, -3.5, 1.05), (2.2, 1.35, 1.35), "Paint_Olive", bevel=0.05)
    b.add_cylinder((5.2, -3.5, 2.05), 0.11, 0.95, "Gun_Metal", segments=10)
    # Fuel/lubricant drum cluster (northeast corner).
    for dx, dy in ((4.2, 3.5), (4.85, 3.5), (4.5, 4.12), (5.15, 4.08)):
        b.add_cylinder((dx, dy, 0.78), 0.28, 0.88, "Paint_Drab", segments=12)
    # Workbay floodlights on gantry columns.
    for gy in (-4.4, 4.4):
        b.add_box((5.65, gy, 5.25), (0.35, 0.55, 0.24), "Lamp")
        b.add_box((-0.35, gy, 5.25), (0.35, 0.55, 0.24), "Lamp")

    return [b.finalize()]


def build_war_factory(mats):
    """Builds a 14 x 16 m fortified Armored Vehicle Assembly Hangar (+Y = front exit apron)."""
    b = MeshBuilder("WarFactory", mats)

    # Heavy concrete apron foundation & vehicle exit pad (+Y front -> glTF -Z; forward='+z' flips).
    # Wait: manifest uses forward='+z', so in Blender -Y is glTF +Z (front exit apron).
    b.add_box((0.0, 0.0, 0.15), (14.4, 16.0, 0.30), "Paint_Grey", bevel=0.06)
    # Exit ramp & yellow hazard lane guides on -Y front apron.
    b.add_box((0.0, -5.6, 0.32), (7.6, 4.4, 0.06), "Track", bevel=0.02)
    for sx in (-3.95, 3.95):
        b.add_box((sx, -5.6, 0.38), (0.36, 4.2, 0.18), "Band_Yellow", bevel=0.03)

    # Main hardened arched concrete hangar body (Y = -3.6 to +7.0).
    hangar_y = 1.7
    hangar_len = 10.6
    b.add_arch_segment(
        y_center=hangar_y,
        length=hangar_len,
        radius_x=5.6,
        radius_z=5.0,
        z_base=0.30,
        thickness=0.65,
        mat_name="Paint_Tan",
        steps=16,
    )
    # Heavy reinforced exterior concrete blast ribs & ground buttresses along the arch.
    for ry in (-3.3, -1.3, 0.7, 2.7, 4.7, 6.7):
        b.add_arch_segment(
            y_center=ry,
            length=0.52,
            radius_x=5.95,
            radius_z=5.32,
            z_base=0.30,
            thickness=0.55,
            mat_name="Paint_Grey",
            steps=16,
        )
        for sx in (-5.75, 5.75):
            b.add_box((sx, ry, 1.35), (0.95, 0.65, 2.15), "Paint_Grey", bevel=0.05)

    # Rear armored bulkhead wall fitted cleanly inside the concrete arch (+Y = +6.72).
    b.add_arch_segment(
        y_center=6.72,
        length=0.55,
        radius_x=5.45,
        radius_z=4.85,
        z_base=0.30,
        thickness=5.35,
        mat_name="Paint_Drab",
        steps=16,
    )
    b.add_box((0.0, 6.82, 1.55), (3.4, 0.35, 2.3), "Steel_Dark", bevel=0.04)
    # Dark recessed interior vehicle bay depth behind front doorway.
    b.add_box((0.0, -3.1, 2.05), (7.2, 0.45, 3.5), "Bore")
    # Heavy front armored portal frame + partially open twin sliding blast doors (-Y = -3.6).
    b.add_box((0.0, -3.65, 4.15), (8.6, 0.65, 0.85), "Steel_Dark", bevel=0.05)
    b.add_box((0.0, -3.88, 3.92), (7.8, 0.25, 0.26), "Band_Yellow")
    for sx in (-4.4, 4.4):
        b.add_box((sx, -3.65, 2.15), (0.95, 0.85, 3.85), "Paint_Grey", bevel=0.05)
    # Twin recessed steel blast doors flanking the bay opening.
    for sx in (-3.25, 3.25):
        b.add_box((sx, -3.45, 1.98), (1.45, 0.34, 3.45), "Steel_Dark", bevel=0.03)
        for rz in (0.9, 1.9, 2.9):
            b.add_box((sx, -3.64, rz), (1.28, 0.08, 0.14), "Gun_Metal")
    # Interior overhead crane rail beam protruding slightly out the front bay.
    b.add_box((0.0, -3.6, 3.52), (0.36, 3.2, 0.38), "Paint_Yellow", bevel=0.02)

    # Armored logistics & assembly annex bolted to the east flank (X = +6.0).
    b.add_box((5.9, 1.8, 1.65), (2.4, 8.6, 2.75), "Paint_Drab", bevel=0.08)
    b.add_box((5.9, 1.8, 3.12), (2.6, 8.8, 0.22), "Steel_Dark", bevel=0.04)
    for wy in (-0.8, 1.8, 4.4):
        b.add_box((7.12, wy, 2.05), (0.14, 1.35, 0.68), "Window")
    # Twin industrial exhaust stacks & heavy dust collector cyclones on annex roof.
    for ey in (4.1, 5.2):
        b.add_cylinder((6.1, ey, 4.45), 0.32, 2.65, "Gun_Metal", segments=12)
        b.add_cylinder((6.1, ey, 5.78), 0.40, 0.18, "Steel_Dark", segments=12)
    b.add_box((5.9, 0.6, 3.68), (1.6, 2.4, 0.92), "Paint_Grey", bevel=0.05)

    # Industrial roof turbine ventilators & blast ducting along hangar ridge.
    for vy in (-1.0, 1.6, 4.2):
        b.add_box((0.0, vy, 5.45), (1.35, 1.15, 0.58), "Steel_Dark", bevel=0.04)
        b.add_cylinder((0.0, vy, 5.92), 0.42, 0.42, "Gun_Metal", segments=12)
        b.add_cylinder((0.0, vy, 6.18), 0.56, 0.12, "Paint_Grey", segments=12)

    # West-side maintenance jib crane & spare track/armor crate pallets.
    b.add_cylinder((-6.2, -1.6, 2.2), 0.22, 3.8, "Paint_Yellow", segments=10)
    b.add_box((-5.4, -2.2, 3.95), (2.2, 0.28, 0.32), "Paint_Yellow", rot_euler=(0, 0, -0.45))
    b.add_box((-6.0, 2.8, 0.92), (1.45, 2.6, 1.25), "Paint_Olive", bevel=0.05)
    b.add_box((-6.0, 5.3, 0.78), (1.3, 1.6, 0.96), "Paint_Drab", bevel=0.04)

    # Portal floodlights & red obstacle beacons.
    for sx in (-3.6, 3.6):
        b.add_box((sx, -3.95, 4.22), (0.65, 0.24, 0.28), "Lamp")
    for sy in (-3.3, 6.7):
        b.add_cylinder((0.0, sy, 5.82), 0.14, 0.22, "Lamp_Red", segments=10)

    return [b.finalize()]


def fibonacci_hemisphere(n):
    dirs = []
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(n):
        z = (i + 0.5) / n
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = golden * i
        dirs.append(Vector((math.cos(theta) * r, math.sin(theta) * r, z)))
    return dirs


def bake_ao_wear_height(parts):
    bm_all = bmesh.new()
    z_min, z_max = 1e9, -1e9
    for obj in parts:
        mw = obj.matrix_world
        tmp = bmesh.new()
        tmp.from_mesh(obj.data)
        for v in tmp.verts:
            wp = mw @ v.co
            z_min = min(z_min, wp.z)
            z_max = max(z_max, wp.z)
        bmesh.ops.transform(tmp, matrix=mw, verts=tmp.verts)
        bmesh.ops.triangulate(tmp, faces=tmp.faces)
        me_tmp = bpy.data.meshes.new("_bvh_tmp")
        tmp.to_mesh(me_tmp)
        tmp.free()
        bm_all.from_mesh(me_tmp)
        bpy.data.meshes.remove(me_tmp)
    bvh = BVHTree.FromBMesh(bm_all)
    bm_all.free()

    z_span = max(z_max - z_min, 0.25)
    hemi = fibonacci_hemisphere(AO_SAMPLES)

    for obj in parts:
        me = obj.data
        mw = obj.matrix_world
        nrm_m = mw.to_3x3().inverted_safe().transposed()
        bm = bmesh.new()
        bm.from_mesh(me)
        bm.verts.ensure_lookup_table()
        bm.edges.ensure_lookup_table()
        bm.faces.ensure_lookup_table()

        vert_col = {}
        for v in bm.verts:
            wp = mw @ v.co
            wn = (nrm_m @ v.normal).normalized()
            if wn.length_squared < 0.01:
                wn = Vector((0.0, 0.0, 1.0))
            ref = Vector((0.0, 0.0, 1.0)) if abs(wn.z) < 0.9 else Vector((1.0, 0.0, 0.0))
            tx = wn.cross(ref).normalized()
            ty = wn.cross(tx).normalized()
            origin = wp + wn * 0.03
            hits = 0
            for d in hemi:
                ray_d = (tx * d.x + ty * d.y + wn * d.z).normalized()
                if bvh.ray_cast(origin, ray_d, AO_MAX_DIST)[0] is not None:
                    hits += 1
            ao = max(0.14, min(1.0, 1.0 - (hits / AO_SAMPLES) * 0.88))

            # Convex edge wear from dihedral angle.
            convex = 0.0
            for e in v.link_edges:
                if len(e.link_faces) == 2:
                    n1 = e.link_faces[0].normal
                    n2 = e.link_faces[1].normal
                    dot = max(-1.0, min(1.0, n1.dot(n2)))
                    ang = math.acos(dot)
                    # Check convexity via edge midpoint offset.
                    other = e.other_vert(v)
                    mid = (v.co + other.co) * 0.5
                    fc = (e.link_faces[0].calc_center_median() + e.link_faces[1].calc_center_median()) * 0.5
                    if (mid - fc).dot(n1 + n2) > 0.0:
                        convex = max(convex, min(1.0, ang / (math.pi * 0.55)))
            h_norm = max(0.0, min(1.0, (wp.z - z_min) / z_span))
            vert_col[v.index] = (ao, convex, h_norm, 1.0)

        col_layer = bm.loops.layers.color.verify()
        for f in bm.faces:
            for loop in f.loops:
                loop[col_layer] = vert_col[loop.vert.index]
        bm.to_mesh(me)
        bm.free()
        me.update()


def count_tris(parts):
    total = 0
    for obj in parts:
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        total += len(bm.faces)
        bm.free()
    return total


def measure_gltf_size(parts):
    xs, ys, zs = [], [], []
    for obj in parts:
        mw = obj.matrix_world
        for v in obj.data.vertices:
            wp = mw @ v.co
            xs.append(wp.x)
            ys.append(wp.z)
            zs.append(-wp.y)
    return [
        round(max(xs) - min(xs), 3),
        round(max(ys) - min(ys), 3),
        round(max(zs) - min(zs), 3),
    ]


def export_glb(root_obj, parts, out_path, copyright_str):
    bpy.ops.object.select_all(action="DESELECT")
    root_obj.select_set(True)
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = root_obj
    out_path.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=str(out_path),
        export_format="GLB",
        use_selection=True,
        export_texcoords=True,
        export_normals=True,
        export_vertex_color="MATERIAL",
        export_all_vertex_colors=True,
        export_materials="EXPORT",
        export_yup=True,
        export_copyright=copyright_str,
    )


def build_and_export(role, builder_fn, lod1_ratio):
    clear_scene()
    mats = make_materials()
    root_obj = bpy.data.objects.new(f"{role}_root", None)
    bpy.context.collection.objects.link(root_obj)
    parts = builder_fn(mats)
    for p in parts:
        p.parent = root_obj
        p.matrix_parent_inverse = Matrix.Identity(4)
    bpy.context.view_layer.update()

    bake_ao_wear_height(parts)
    hq_tris = count_tris(parts)
    size_m = measure_gltf_size(parts)
    hq_path = STRUCT_DIR / f"{role}_hq.glb"
    lod1_path = STRUCT_DIR / f"{role}_lod1.glb"
    copy_str = f"Original CC0 {role} military structure built for Aegis Protocol."
    export_glb(root_obj, parts, hq_path, copy_str)

    lod_root = bpy.data.objects.new(f"{role}_lod1", None)
    bpy.context.collection.objects.link(lod_root)
    lod_parts = []
    for p in parts:
        cp = p.copy()
        cp.data = p.data.copy()
        cp.name = p.name + "_LOD1"
        bpy.context.collection.objects.link(cp)
        cp.parent = lod_root
        cp.matrix_parent_inverse = Matrix.Identity(4)
        bpy.ops.object.select_all(action="DESELECT")
        cp.select_set(True)
        bpy.context.view_layer.objects.active = cp
        dec = cp.modifiers.new(name="LodDecimate", type="DECIMATE")
        dec.decimate_type = "COLLAPSE"
        dec.ratio = lod1_ratio
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=dec.name)
        lod_parts.append(cp)
    bpy.context.view_layer.update()
    lod_tris = count_tris(lod_parts)
    export_glb(lod_root, lod_parts, lod1_path, copy_str)

    print(
        f"OK {role} | HQ={hq_tris} tris ({hq_path.stat().st_size // 1024} KB) "
        f"| LOD1={lod_tris} tris ({lod1_path.stat().st_size // 1024} KB) "
        f"| size_m={json.dumps(size_m)}"
    )


def main():
    build_and_export("construction_yard", build_construction_yard, 0.48)
    build_and_export("war_factory", build_war_factory, 0.46)


if __name__ == "__main__":
    main()
