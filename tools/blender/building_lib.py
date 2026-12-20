#!/usr/bin/env python3
"""Shared headless Blender 5.3 industrial/military building toolkit for Aegis Protocol.

Provides high-detail beveled architectural primitives (I-beams, flanged pipe runs,
caged ladders, safety railings, perimeter fencing, HVAC chillers, blast doors,
recessed armored windows, sandbag walls, HESCO blocks, lattice towers, parabolic
dishes, multi-blade fans, concrete arches), full-assembly BVH vertex-color baking
(COLOR_0: R=AO, G=convex edge wear, B=normalized height), and clean hierarchy-
preserving LOD1 decimation.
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

# Material names match scripts/gameplay/building_materials.gd recipes 1:1.
MAT_PRESETS = {
    "Concrete_Base": ((0.56, 0.53, 0.48), 0.00, 0.88),
    "Concrete_Slab": ((0.50, 0.48, 0.44), 0.00, 0.90),
    "Concrete_Blast": ((0.60, 0.55, 0.46), 0.00, 0.86),
    "Concrete_Dark": ((0.38, 0.38, 0.36), 0.00, 0.90),
    "Concrete_Curb": ((0.62, 0.59, 0.53), 0.00, 0.88),
    "Corrugated_Tan": ((0.58, 0.52, 0.40), 0.30, 0.72),
    "Corrugated_Grey": ((0.42, 0.44, 0.45), 0.32, 0.70),
    "Corrugated_Olive": ((0.30, 0.34, 0.25), 0.30, 0.72),
    "Corrugated_Roof": ((0.36, 0.38, 0.39), 0.34, 0.68),
    "Corrugated_Dark": ((0.24, 0.26, 0.27), 0.34, 0.70),
    "Metal_Tan": ((0.58, 0.52, 0.39), 0.14, 0.74),
    "Metal_Drab": ((0.34, 0.34, 0.26), 0.14, 0.74),
    "Metal_Olive": ((0.27, 0.32, 0.22), 0.14, 0.74),
    "Metal_Grey": ((0.40, 0.42, 0.43), 0.16, 0.72),
    "Metal_White": ((0.72, 0.70, 0.65), 0.12, 0.72),
    "Metal_Yellow": ((0.72, 0.54, 0.14), 0.14, 0.68),
    "Metal_Tank": ((0.46, 0.47, 0.44), 0.18, 0.68),
    "Metal_BlueGrey": ((0.32, 0.37, 0.40), 0.16, 0.70),
    "Metal_Red": ((0.58, 0.18, 0.14), 0.14, 0.70),
    "Rust_Pipe": ((0.42, 0.32, 0.24), 0.38, 0.78),
    "Rust_Stack": ((0.34, 0.27, 0.22), 0.38, 0.80),
    "Rust_Heavy": ((0.46, 0.29, 0.18), 0.36, 0.82),
    "Steel_Dark": ((0.18, 0.19, 0.21), 0.76, 0.46),
    "Steel_Galv": ((0.44, 0.46, 0.47), 0.68, 0.48),
    "Steel_Gun": ((0.22, 0.23, 0.25), 0.84, 0.38),
    "Grate_Dark": ((0.20, 0.19, 0.18), 0.64, 0.62),
    "Asphalt_Pad": ((0.36, 0.36, 0.35), 0.00, 0.92),
    "Asphalt_Road": ((0.22, 0.22, 0.23), 0.00, 0.90),
    "Sandbag_Canvas": ((0.58, 0.52, 0.40), 0.00, 0.92),
    "Team_Trim": ((0.22, 0.48, 0.86), 0.08, 0.60),
    "Team_Roof_Stripe": ((0.22, 0.48, 0.86), 0.08, 0.60),
    "Light_Work": ((0.94, 0.91, 0.80), 0.12, 0.16),
    "Light_Bay": ((0.95, 0.78, 0.36), 0.10, 0.20),
    "Light_Window": ((0.18, 0.24, 0.28), 0.12, 0.22),
    "Light_Beacon": ((0.78, 0.10, 0.08), 0.05, 0.22),
    "Light_Active": ((0.20, 0.82, 0.95), 0.08, 0.18),
    "Flare_Flame": ((1.00, 0.56, 0.14), 0.00, 0.40),
    "Window_Dark": ((0.05, 0.08, 0.11), 0.12, 0.24),
    "Bore_Dark": ((0.03, 0.03, 0.03), 0.00, 0.95),
    "Sign_Hazard": ((0.80, 0.62, 0.12), 0.04, 0.56),
    "Sign_White": ((0.84, 0.82, 0.76), 0.04, 0.60),
    "Sign_Red": ((0.68, 0.14, 0.11), 0.04, 0.56),
    "Insulator_Ceramic": ((0.62, 0.58, 0.52), 0.08, 0.24),
}

AO_SAMPLES = 28
AO_MAX_DIST = 4.0
LOD_MODE = False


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


def make_empty(name, loc=(0.0, 0.0, 0.0), parent=None):
    obj = bpy.data.objects.new(name, None)
    obj.location = Vector(loc)
    bpy.context.collection.objects.link(obj)
    if parent is not None:
        obj.parent = parent
        obj.matrix_parent_inverse = Matrix.Identity(4)
    return obj


class MeshBuilder:
    """Accumulates beveled industrial subparts into one bmesh around a local pivot origin."""

    def __init__(self, name, mats, origin=(0.0, 0.0, 0.0)):
        self.name = name
        self.mats = mats
        self.origin = Vector(origin)
        self.bm = bmesh.new()
        self.mat_order = []
        self.mat_map = {}

    def mat_idx(self, mat_name):
        if mat_name not in self.mat_map:
            self.mat_map[mat_name] = len(self.mat_order)
            self.mat_order.append(self.mats[mat_name])
        return self.mat_map[mat_name]

    def _finish(self, verts, mat_name, smooth=False, xform=None):
        vset = set(verts)
        if xform is not None:
            for v in verts:
                v.co = xform @ v.co
        for v in verts:
            v.co -= self.origin
        midx = self.mat_idx(mat_name)
        seen = set()
        for v in verts:
            for f in v.link_faces:
                if f not in seen and all(fv in vset for fv in f.verts):
                    seen.add(f)
                    f.material_index = midx
                    f.smooth = smooth
        return seen

    def add_box(self, center, size, mat_name, rot_euler=(0.0, 0.0, 0.0), bevel=0.0):
        ret = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = ret["verts"]
        sx, sy, sz = size
        xf = (
            Matrix.Translation(Vector(center))
            @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
            @ Matrix.Diagonal((sx, sy, sz, 1.0))
        )
        eff_bevel = 0.0 if LOD_MODE else bevel
        if eff_bevel > 0.0:
            vset = set(verts)
            edges = list(
                {e for v in verts for e in v.link_edges if all(ev in vset for ev in e.verts)}
            )
            for v in verts:
                v.co = xf @ v.co
            bev = bmesh.ops.bevel(
                self.bm,
                geom=edges,
                offset=eff_bevel,
                segments=1,
                profile=0.5,
                affect="EDGES",
                clamp_overlap=True,
            )
            all_verts = [v for v in (vset | set(bev.get("verts", []))) if v.is_valid]
            self._finish(all_verts, mat_name, smooth=False, xform=None)
        else:
            self._finish(verts, mat_name, smooth=False, xform=xf)

    def add_cylinder(
        self,
        center,
        r1,
        r2,
        height,
        mat_name,
        segments=14,
        rot_euler=(0.0, 0.0, 0.0),
        smooth=True,
    ):
        eff_segs = max(6, segments // 2) if LOD_MODE else segments
        ret = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=eff_segs,
            radius1=r1,
            radius2=r2,
            depth=height,
        )
        xf = Matrix.Translation(Vector(center)) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        self._finish(ret["verts"], mat_name, smooth=smooth, xform=xf)

    def add_sphere(self, center, radius, mat_name, segments=14, rings=8, scale=(1.0, 1.0, 1.0)):
        eff_segs = max(8, segments // 2) if LOD_MODE else segments
        eff_rings = max(5, rings // 2) if LOD_MODE else rings
        ret = bmesh.ops.create_uvsphere(
            self.bm, u_segments=eff_segs, v_segments=eff_rings, radius=radius
        )
        xf = Matrix.Translation(Vector(center)) @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0))
        self._finish(ret["verts"], mat_name, smooth=True, xform=xf)

    def add_strut(self, p0, p1, w, h, mat_name):
        a = Vector(p0)
        b = Vector(p1)
        delta = b - a
        length = delta.length
        if length < 1e-4:
            return
        axis_y = delta.normalized()
        ref_up = Vector((0.0, 0.0, 1.0)) if abs(axis_y.z) < 0.95 else Vector((1.0, 0.0, 0.0))
        axis_x = axis_y.cross(ref_up).normalized()
        axis_z = axis_x.cross(axis_y).normalized()
        rot_m = Matrix((axis_x, axis_y, axis_z)).transposed().to_4x4()
        xf = Matrix.Translation((a + b) * 0.5) @ rot_m @ Matrix.Diagonal((w, length, h, 1.0))
        ret = bmesh.ops.create_cube(self.bm, size=1.0)
        self._finish(ret["verts"], mat_name, smooth=False, xform=xf)

    def add_rod(self, p0, p1, radius, mat_name, segments=10, smooth=True):
        a = Vector(p0)
        b = Vector(p1)
        delta = b - a
        length = delta.length
        if length < 1e-4:
            return
        axis_z = delta.normalized()
        ref = Vector((0.0, 0.0, 1.0)) if abs(axis_z.z) < 0.95 else Vector((1.0, 0.0, 0.0))
        axis_x = ref.cross(axis_z).normalized()
        axis_y = axis_z.cross(axis_x).normalized()
        rot_m = Matrix((axis_x, axis_y, axis_z)).transposed().to_4x4()
        xf = Matrix.Translation((a + b) * 0.5) @ rot_m
        eff_segs = max(4, segments // 2) if LOD_MODE else segments
        ret = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=eff_segs,
            radius1=radius,
            radius2=radius,
            depth=length,
        )
        self._finish(ret["verts"], mat_name, smooth=smooth, xform=xf)

    def add_ibeam(self, p0, p1, width, height, flange_t, web_t, mat_name):
        if LOD_MODE:
            self.add_strut(p0, p1, width, height, mat_name)
            return
        a = Vector(p0)
        b = Vector(p1)
        delta = b - a
        length = delta.length
        if length < 1e-4:
            return
        axis_y = delta.normalized()
        ref_up = Vector((0.0, 0.0, 1.0)) if abs(axis_y.z) < 0.95 else Vector((0.0, 1.0, 0.0))
        axis_x = axis_y.cross(ref_up).normalized()
        axis_z = axis_x.cross(axis_y).normalized()
        rot_m = Matrix((axis_x, axis_y, axis_z)).transposed().to_4x4()
        base_xf = Matrix.Translation((a + b) * 0.5) @ rot_m
        parts = [
            (Vector((0.0, 0.0, 0.0)), (web_t, length, max(height - 2.0 * flange_t, 0.01))),
            (Vector((0.0, 0.0, (height - flange_t) * 0.5)), (width, length, flange_t)),
            (Vector((0.0, 0.0, -(height - flange_t) * 0.5)), (width, length, flange_t)),
        ]
        for off, dims in parts:
            ret = bmesh.ops.create_cube(self.bm, size=1.0)
            xf = base_xf @ Matrix.Translation(off) @ Matrix.Diagonal((dims[0], dims[1], dims[2], 1.0))
            self._finish(ret["verts"], mat_name, smooth=False, xform=xf)

    def add_pipe_run(self, points, radius, mat_name="Rust_Pipe", segments=10, flange_mat="Steel_Dark"):
        pts = [Vector(p) for p in points]
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            self.add_rod(a, b, radius, mat_name, segments=segments)
            if not LOD_MODE and (b - a).length > radius * 3.5:
                d = (b - a).normalized()
                for frac in (0.18, 0.82):
                    fp = a.lerp(b, frac)
                    self.add_rod(
                        fp - d * 0.04, fp + d * 0.04, radius * 1.38, flange_mat, segments=segments
                    )
        if not LOD_MODE:
            for p in pts[1:-1]:
                self.add_sphere(p, radius * 1.12, mat_name, segments=10, rings=6)

    def add_ladder(
        self,
        base_pt,
        top_pt,
        facing_dir,
        width=0.46,
        mat_name="Steel_Dark",
        rung_mat="Metal_Yellow",
        cage=False,
    ):
        a = Vector(base_pt)
        b = Vector(top_pt)
        up = (b - a).normalized()
        fwd = Vector(facing_dir).normalized()
        right = fwd.cross(up).normalized()
        hw = width * 0.5
        self.add_rod(a - right * hw, b - right * hw, 0.028, mat_name, segments=8)
        self.add_rod(a + right * hw, b + right * hw, 0.028, mat_name, segments=8)
        length = (b - a).length
        step = 0.90 if LOD_MODE else 0.36
        n_rungs = max(2, int(length / step))
        for k in range(1, n_rungs):
            p = a.lerp(b, k / float(n_rungs))
            self.add_rod(p - right * hw, p + right * hw, 0.018, rung_mat, segments=6)
        if LOD_MODE:
            return
        for frac in (0.15, 0.5, 0.85):
            p = a.lerp(b, frac)
            for s in (-hw, hw):
                self.add_strut(p + right * s, p + right * s - fwd * 0.22, 0.03, 0.03, mat_name)
        if cage and length > 2.2:
            # OSHA ladder safety cage hoops from 2.0 m up to top.
            z0 = 1.8 / length
            hoop_r = width * 0.82
            for frac in (z0, (z0 + 1.0) * 0.5, 0.98):
                c = a.lerp(b, min(frac, 0.99)) + fwd * (hoop_r * 0.55)
                pts = []
                for j in range(9):
                    ang = -math.pi * 0.5 + math.pi * (j / 8.0)
                    pt = c + right * (math.sin(ang) * hoop_r) + fwd * (math.cos(ang) * hoop_r * 0.72)
                    pts.append(pt)
                for j in range(len(pts) - 1):
                    self.add_strut(pts[j], pts[j + 1], 0.025, 0.025, mat_name)
            for ang in (-0.85, 0.0, 0.85):
                p0 = a.lerp(b, z0) + fwd * (hoop_r * 0.55) + right * (math.sin(ang) * hoop_r) + fwd * (math.cos(ang) * hoop_r * 0.72)
                p1 = a.lerp(b, 0.98) + fwd * (hoop_r * 0.55) + right * (math.sin(ang) * hoop_r) + fwd * (math.cos(ang) * hoop_r * 0.72)
                self.add_strut(p0, p1, 0.022, 0.022, mat_name)

    def add_railing(self, points, height=0.95, mat_name="Metal_Yellow", post_spacing=1.4):
        pts = [Vector(p) for p in points]
        up = Vector((0.0, 0.0, 1.0))
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            dist = (b - a).length
            if dist < 0.05:
                continue
            self.add_strut(a + up * height, b + up * height, 0.04, 0.04, mat_name)
            self.add_strut(a + up * (height * 0.52), b + up * (height * 0.52), 0.03, 0.03, mat_name)
            if not LOD_MODE:
                self.add_strut(a + up * 0.06, b + up * 0.06, 0.03, 0.10, "Steel_Dark")
            sp = post_spacing * 1.6 if LOD_MODE else post_spacing
            n_posts = max(1, int(math.ceil(dist / sp)))
            for k in range(n_posts + 1):
                if i > 0 and k == 0:
                    continue
                p = a.lerp(b, k / float(n_posts))
                self.add_strut(p, p + up * height, 0.04, 0.04, mat_name)

    def add_fence_run(self, p0, p1, height=1.75, post_mat="Steel_Dark", mesh_mat="Steel_Galv"):
        a = Vector(p0)
        b = Vector(p1)
        dist = (b - a).length
        if dist < 0.2:
            return
        up = Vector((0.0, 0.0, 1.0))
        sp = 2.6 if LOD_MODE else 1.8
        n_posts = max(2, int(math.ceil(dist / sp)))
        for k in range(n_posts + 1):
            p = a.lerp(b, k / float(n_posts))
            self.add_rod(p, p + up * height, 0.045, post_mat, segments=8)
        rails = (0.14, 0.96) if LOD_MODE else (0.14, 0.52, 0.92, 1.0)
        for zf in rails:
            self.add_strut(a + up * (height * zf), b + up * (height * zf), 0.03, 0.03, post_mat)
        if not LOD_MODE:
            n_bars = max(4, int(dist / 0.45))
            for k in range(1, n_bars):
                p = a.lerp(b, k / float(n_bars))
                self.add_strut(p + up * 0.14, p + up * (height * 0.92), 0.018, 0.018, mesh_mat)

    def add_vent_unit(self, center, size, body_mat="Metal_Grey", louver_mat="Steel_Dark"):
        cx, cy, cz = center
        sx, sy, sz = size
        self.add_box((cx, cy, cz), (sx, sy, sz), body_mat, bevel=0.04)
        self.add_box((cx, cy, cz + sz * 0.5 + 0.04), (sx + 0.08, sy + 0.08, 0.08), "Steel_Dark", bevel=0.02)
        for k in range(3):
            lz = cz - sz * 0.24 + k * (sz * 0.24)
            self.add_box((cx, cy - sy * 0.505, lz), (sx * 0.72, 0.05, sz * 0.10), louver_mat)
            self.add_box((cx, cy + sy * 0.505, lz), (sx * 0.72, 0.05, sz * 0.10), louver_mat)
        self.add_cylinder((cx, cy, cz + sz * 0.5 + 0.14), min(sx, sy) * 0.34, min(sx, sy) * 0.36, 0.16, "Steel_Dark", segments=14)

    def add_blast_door(self, center, width, height, normal_dir, door_mat="Metal_Drab"):
        c = Vector(center)
        n = Vector(normal_dir).normalized()
        up = Vector((0.0, 0.0, 1.0))
        right = up.cross(n).normalized()
        rot_z = math.atan2(n.y, n.x) - math.pi * 0.5
        # Outer concrete/steel jamb + lintel.
        self.add_box(c + n * 0.06, (width + 0.32, 0.24, height + 0.24), "Steel_Dark", (0, 0, rot_z), bevel=0.03)
        self.add_box(c + n * 0.12, (width, 0.12, height), door_mat, (0, 0, rot_z), bevel=0.02)
        for zf in (-0.30, 0.0, 0.30):
            self.add_box(
                c + n * 0.18 + up * (height * zf), (width * 0.88, 0.05, 0.08), "Steel_Gun", (0, 0, rot_z)
            )
        # Overhead hazard warning header & door lamp.
        self.add_box(
            c + n * 0.14 + up * (height * 0.5 + 0.16),
            (width + 0.34, 0.18, 0.16),
            "Sign_Hazard",
            (0, 0, rot_z),
        )
        self.add_box(
            c + n * 0.22 + up * (height * 0.5 + 0.32),
            (0.42, 0.18, 0.14),
            "Light_Work",
            (0, 0, rot_z),
        )
        # Locking bar handle.
        self.add_box(c + n * 0.21 + right * (width * 0.32), (0.08, 0.08, 0.34), "Steel_Galv", (0, 0, rot_z))

    def add_recessed_window(self, center, width, height, normal_dir, lit=True):
        c = Vector(center)
        n = Vector(normal_dir).normalized()
        up = Vector((0.0, 0.0, 1.0))
        rot_z = math.atan2(n.y, n.x) - math.pi * 0.5
        self.add_box(c + n * 0.06, (width + 0.18, 0.18, height + 0.18), "Steel_Dark", (0, 0, rot_z), bevel=0.02)
        pane_mat = "Light_Window" if lit else "Window_Dark"
        self.add_box(c + n * 0.10, (width, 0.08, height), pane_mat, (0, 0, rot_z))
        # Sun visor brow & bottom sill.
        self.add_box(
            c + n * 0.18 + up * (height * 0.5 + 0.08),
            (width + 0.24, 0.26, 0.07),
            "Steel_Dark",
            (0, 0, rot_z),
        )
        self.add_box(
            c + n * 0.15 - up * (height * 0.5 + 0.07),
            (width + 0.22, 0.20, 0.07),
            "Concrete_Curb",
            (0, 0, rot_z),
        )
        if width > 1.1:
            self.add_box(c + n * 0.13, (0.06, 0.08, height), "Steel_Dark", (0, 0, rot_z))

    def add_arch_segment(
        self,
        y_center,
        length,
        radius_x,
        radius_z,
        z_base,
        thickness,
        mat_name,
        steps=16,
        x_center=0.0,
    ):
        hy = length * 0.5
        eff_steps = max(7, steps // 2) if LOD_MODE else steps
        midx = self.mat_idx(mat_name)
        ring_out_f, ring_out_b, ring_in_f, ring_in_b = [], [], [], []
        for i in range(eff_steps + 1):
            ang = math.pi * (float(i) / float(eff_steps))
            ca, sa = math.cos(ang), math.sin(ang)
            ox, oz = x_center + ca * radius_x, z_base + sa * radius_z
            ix = x_center + ca * max(radius_x - thickness, 0.1)
            iz = z_base + sa * max(radius_z - thickness, 0.1)
            ring_out_f.append(self.bm.verts.new(Vector((ox, y_center + hy, oz)) - self.origin))
            ring_out_b.append(self.bm.verts.new(Vector((ox, y_center - hy, oz)) - self.origin))
            ring_in_f.append(self.bm.verts.new(Vector((ix, y_center + hy, iz)) - self.origin))
            ring_in_b.append(self.bm.verts.new(Vector((ix, y_center - hy, iz)) - self.origin))

        def quad(a, b, c, d, smooth=False):
            try:
                f = self.bm.faces.new((a, b, c, d))
                f.material_index = midx
                f.smooth = smooth
            except ValueError:
                pass

        for i in range(eff_steps):
            quad(ring_out_b[i], ring_out_f[i], ring_out_f[i + 1], ring_out_b[i + 1], smooth=True)
            quad(ring_in_f[i], ring_in_b[i], ring_in_b[i + 1], ring_in_f[i + 1], smooth=True)
            quad(ring_out_f[i], ring_in_f[i], ring_in_f[i + 1], ring_out_f[i + 1], smooth=False)
            quad(ring_in_b[i], ring_out_b[i], ring_out_b[i + 1], ring_in_b[i + 1], smooth=False)
        quad(ring_out_b[0], ring_in_b[0], ring_in_f[0], ring_out_f[0])
        quad(ring_in_b[eff_steps], ring_out_b[eff_steps], ring_out_f[eff_steps], ring_in_f[eff_steps])

    def add_sandbag_wall(self, p0, p1, tiers=3, mat_name="Sandbag_Canvas"):
        a = Vector(p0)
        b = Vector(p1)
        delta = b - a
        dist = delta.length
        if dist < 0.3:
            return
        rot_z = math.atan2(delta.y, delta.x)
        bag_len = 0.56
        bag_w = 0.34
        bag_h = 0.16
        if LOD_MODE:
            n_lod = max(2, int(dist / 0.85))
            for tier in range(min(tiers, 2)):
                for k in range(n_lod):
                    frac = (k + 0.5) / float(n_lod)
                    pos = a.lerp(b, frac) + Vector((0.0, 0.0, bag_h * (tier * 1.45 + 0.75)))
                    self.add_box(pos, (0.80, bag_w, bag_h * 1.4), mat_name, (0, 0, rot_z))
            return
        n = max(1, int(dist / bag_len))
        for tier in range(tiers):
            stagger = 0.5 if (tier % 2 == 1) else 0.0
            for k in range(n):
                frac = (k + 0.5 + stagger * 0.4) / float(n)
                if frac > 0.98:
                    continue
                pos = a.lerp(b, frac) + Vector((0.0, 0.0, bag_h * (tier + 0.5)))
                self.add_box(pos, (bag_len * 0.94, bag_w, bag_h * 0.94), mat_name, (0, 0, rot_z), bevel=0.05)

    def add_hesco(self, center, size=(1.1, 1.1, 1.35)):
        cx, cy, cz = center
        sx, sy, sz = size
        self.add_box((cx, cy, cz), (sx, sy, sz), "Sandbag_Canvas", bevel=0.05)
        self.add_box((cx, cy, cz + sz * 0.48), (sx * 0.90, sy * 0.90, 0.08), "Concrete_Blast", bevel=0.02)
        for dx in (-sx * 0.5, sx * 0.5):
            for dy in (-sy * 0.5, sy * 0.5):
                self.add_strut((cx + dx, cy + dy, cz - sz * 0.5), (cx + dx, cy + dy, cz + sz * 0.5), 0.04, 0.04, "Steel_Galv")
        for zf in (-0.35, 0.0, 0.35):
            z = cz + sz * zf
            self.add_box((cx, cy, z), (sx + 0.04, sy + 0.04, 0.03), "Steel_Galv")

    def add_lattice_tower(self, base_center, base_w, top_w, height, levels=4, mat_name="Steel_Galv"):
        bx, by, bz = base_center
        corners_b = [
            Vector((bx - base_w * 0.5, by - base_w * 0.5, bz)),
            Vector((bx + base_w * 0.5, by - base_w * 0.5, bz)),
            Vector((bx + base_w * 0.5, by + base_w * 0.5, bz)),
            Vector((bx - base_w * 0.5, by + base_w * 0.5, bz)),
        ]
        corners_t = [
            Vector((bx - top_w * 0.5, by - top_w * 0.5, bz + height)),
            Vector((bx + top_w * 0.5, by - top_w * 0.5, bz + height)),
            Vector((bx + top_w * 0.5, by + top_w * 0.5, bz + height)),
            Vector((bx - top_w * 0.5, by + top_w * 0.5, bz + height)),
        ]
        for i in range(4):
            self.add_strut(corners_b[i], corners_t[i], 0.11, 0.11, mat_name)
        for lv in range(levels):
            f0 = lv / float(levels)
            f1 = (lv + 1) / float(levels)
            p0 = [corners_b[i].lerp(corners_t[i], f0) for i in range(4)]
            p1 = [corners_b[i].lerp(corners_t[i], f1) for i in range(4)]
            for i in range(4):
                j = (i + 1) % 4
                self.add_strut(p1[i], p1[j], 0.065, 0.065, mat_name)
                self.add_strut(p0[i], p1[j], 0.045, 0.045, "Steel_Dark")
                self.add_strut(p0[j], p1[i], 0.045, 0.045, "Steel_Dark")

    def add_trim_perimeter(self, cx, cy, cz, sx, sy, thick=0.22, height=0.18, mat_name="Team_Trim"):
        """Adds a thin hollow rectangular team-colored fascia trim around a roof edge."""
        hx, hy = sx * 0.5, sy * 0.5
        self.add_box((cx, cy - hy + thick * 0.5, cz), (sx, thick, height), mat_name, bevel=0.02)
        self.add_box((cx, cy + hy - thick * 0.5, cz), (sx, thick, height), mat_name, bevel=0.02)
        inner_y = max(sy - 2.0 * thick, 0.1)
        self.add_box((cx - hx + thick * 0.5, cy, cz), (thick, inner_y, height), mat_name, bevel=0.02)
        self.add_box((cx + hx - thick * 0.5, cy, cz), (thick, inner_y, height), mat_name, bevel=0.02)

    def add_fan_rotor(self, radius, blades=6, hub_mat="Steel_Dark", blade_mat="Metal_Grey"):
        """Adds a centered cooling fan rotor around self.origin spinning around Z."""
        ox, oy, oz = self.origin.x, self.origin.y, self.origin.z
        self.add_cylinder((ox, oy, oz), radius * 0.24, radius * 0.22, 0.14, hub_mat, segments=12)
        for k in range(blades):
            ang = 2.0 * math.pi * k / float(blades)
            bx = ox + math.cos(ang) * radius * 0.56
            by = oy + math.sin(ang) * radius * 0.56
            self.add_box(
                (bx, by, oz),
                (radius * 0.72, radius * 0.22, 0.035),
                blade_mat,
                rot_euler=(0.35, 0.0, ang),
            )

    def add_parabolic_dish(self, center, radius, depth, rot_euler=(0.0, 0.0, 0.0), dish_mat="Metal_White"):
        """Builds a faceted parabolic dish facing +Y in local frame, then rotated."""
        xf = Matrix.Translation(Vector(center)) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        segs = 14
        rings = 4
        midx_front = self.mat_idx(dish_mat)
        midx_back = self.mat_idx("Steel_Dark")
        ring_v = []
        for r_i in range(1, rings + 1):
            rf = r_i / float(rings)
            rad = radius * rf
            y = depth * (rf * rf)
            verts = []
            for s in range(segs):
                a = 2.0 * math.pi * s / float(segs)
                p = xf @ Vector((math.cos(a) * rad, y, math.sin(a) * rad)) - self.origin
                verts.append(self.bm.verts.new(p))
            ring_v.append(verts)
        center_f = self.bm.verts.new((xf @ Vector((0.0, 0.0, 0.0))) - self.origin)
        center_b = self.bm.verts.new((xf @ Vector((0.0, -0.09, 0.0))) - self.origin)
        # Front dish surface.
        for s in range(segs):
            sn = (s + 1) % segs
            f = self.bm.faces.new((center_f, ring_v[0][s], ring_v[0][sn]))
            f.material_index = midx_front
            f.smooth = True
        for r_i in range(rings - 1):
            for s in range(segs):
                sn = (s + 1) % segs
                f = self.bm.faces.new(
                    (ring_v[r_i][s], ring_v[r_i + 1][s], ring_v[r_i + 1][sn], ring_v[r_i][sn])
                )
                f.material_index = midx_front
                f.smooth = True
        # Back shell closing the rim.
        outer = ring_v[-1]
        for s in range(segs):
            sn = (s + 1) % segs
            f = self.bm.faces.new((center_b, outer[sn], outer[s]))
            f.material_index = midx_back
            f.smooth = False
        # Feed horn & tripod struts.
        tip = xf @ Vector((0.0, depth + radius * 0.58, 0.0))
        self.add_cylinder(tip, radius * 0.10, radius * 0.07, radius * 0.24, "Steel_Dark", segments=10, rot_euler=(rot_euler[0] + math.pi * 0.5, rot_euler[1], rot_euler[2]))
        for k in range(3):
            a = 2.0 * math.pi * k / 3.0
            rim_p = xf @ Vector((math.cos(a) * radius * 0.85, depth * 0.72, math.sin(a) * radius * 0.85))
            self.add_rod(rim_p, tip, 0.028, "Steel_Dark", segments=6)

    def add_signboard(self, center, width, height, normal_dir, bg_mat="Sign_White", stripe_mat="Sign_Hazard"):
        c = Vector(center)
        n = Vector(normal_dir).normalized()
        up = Vector((0.0, 0.0, 1.0))
        rot_z = math.atan2(n.y, n.x) - math.pi * 0.5
        self.add_box(c + n * 0.04, (width + 0.08, 0.06, height + 0.08), "Steel_Dark", (0, 0, rot_z))
        self.add_box(c + n * 0.08, (width, 0.04, height), bg_mat, (0, 0, rot_z))
        self.add_box(c + n * 0.105 + up * (height * 0.30), (width * 0.92, 0.02, height * 0.24), stripe_mat, (0, 0, rot_z))

    def finalize(self, parent=None):
        bmesh.ops.triangulate(self.bm, faces=self.bm.faces)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(f"{self.name}_Mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mat in self.mat_order:
            mesh.materials.append(mat)
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.collection.objects.link(obj)
        if parent is not None:
            bpy.context.view_layer.update()
            obj.parent = parent
            obj.matrix_parent_inverse = Matrix.Identity(4)
            obj.location = self.origin - parent.matrix_world.translation
        else:
            obj.location = self.origin
        return obj


def _fibonacci_hemisphere(n):
    dirs = []
    golden = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(n):
        z = (i + 0.5) / n
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = golden * i
        dirs.append(Vector((math.cos(theta) * r, math.sin(theta) * r, z)))
    return dirs


def bake_ao_wear_height(mesh_objs):
    """Bakes COLOR_0 (R=geometric AO, G=convex edge wear, B=normalized height) via full BVH."""
    bpy.context.view_layer.update()
    bm_all = bmesh.new()
    z_min, z_max = 1e9, -1e9
    for obj in mesh_objs:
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
    hemi = _fibonacci_hemisphere(AO_SAMPLES)

    for obj in mesh_objs:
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

            convex = 0.0
            for e in v.link_edges:
                if len(e.link_faces) == 2:
                    n1 = e.link_faces[0].normal
                    n2 = e.link_faces[1].normal
                    dot = max(-1.0, min(1.0, n1.dot(n2)))
                    ang = math.acos(dot)
                    other = e.other_vert(v)
                    mid = (v.co + other.co) * 0.5
                    fc = (
                        e.link_faces[0].calc_center_median()
                        + e.link_faces[1].calc_center_median()
                    ) * 0.5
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


def count_tris(objs):
    total = 0
    for obj in objs:
        if obj.type != "MESH":
            continue
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        total += len(bm.faces)
        bm.free()
    return total


def measure_gltf_size(objs):
    bpy.context.view_layer.update()
    xs, ys, zs = [], [], []
    for obj in objs:
        if obj.type != "MESH":
            continue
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


def collect_hierarchy(root_obj):
    out = [root_obj]
    for ch in root_obj.children:
        out.extend(collect_hierarchy(ch))
    return out


def export_glb(root_obj, out_path, copyright_str):
    objs = collect_hierarchy(root_obj)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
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


def clone_hierarchy_decimated(src_root, lod_ratio):
    """Duplicates full node tree (preserving animated pivots & names) and decimates meshes."""
    mapping = {}

    def _clone_node(src, parent_copy):
        if src.type == "MESH":
            cp = src.copy()
            cp.data = src.data.copy()
        else:
            cp = bpy.data.objects.new(src.name, None)
        cp.name = src.name
        cp.location = src.location.copy()
        cp.rotation_euler = src.rotation_euler.copy()
        cp.scale = src.scale.copy()
        bpy.context.collection.objects.link(cp)
        if parent_copy is not None:
            cp.parent = parent_copy
            cp.matrix_parent_inverse = Matrix.Identity(4)
        mapping[src] = cp
        for ch in src.children:
            _clone_node(ch, cp)
        return cp

    lod_root = _clone_node(src_root, None)
    lod_objs = collect_hierarchy(lod_root)
    for o in lod_objs:
        if o.type != "MESH":
            continue
        # Only decimate meshes large enough not to collapse thin animated parts.
        if len(o.data.polygons) < 40:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
        dec = o.modifiers.new(name="LodDecimate", type="DECIMATE")
        dec.decimate_type = "COLLAPSE"
        dec.ratio = lod_ratio
        dec.delimit = {"MATERIAL"}
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=dec.name)
        o.data.validate(verbose=False)
    bpy.context.view_layer.update()
    return lod_root


def build_and_export(role, builder_fn, lod1_ratio=0.45):
    global LOD_MODE
    LOD_MODE = False
    clear_scene()
    mats = make_materials()
    root_obj = make_empty(f"{role}_root")
    builder_fn(mats, root_obj)
    all_objs = collect_hierarchy(root_obj)
    mesh_objs = [o for o in all_objs if o.type == "MESH"]
    bake_ao_wear_height(mesh_objs)

    hq_tris = count_tris(mesh_objs)
    size_m = measure_gltf_size(mesh_objs)
    hq_path = STRUCT_DIR / f"{role}_hq.glb"
    lod1_path = STRUCT_DIR / f"{role}_lod1.glb"
    copy_str = f"Original CC0 {role} military structure built in Blender 5.3 for Aegis Protocol."
    export_glb(root_obj, hq_path, copy_str)

    # Build true parametric architectural LOD1 (zero destructive mesh collapse, all walls/roofs intact!).
    LOD_MODE = True
    clear_scene()
    mats_lod = make_materials()
    lod_root = make_empty(f"{role}_root")
    builder_fn(mats_lod, lod_root)
    LOD_MODE = False
    lod_meshes = [o for o in collect_hierarchy(lod_root) if o.type == "MESH"]
    bake_ao_wear_height(lod_meshes)
    lod_tris = count_tris(lod_meshes)
    ratio = lod_tris / max(hq_tris, 1)
    export_glb(lod_root, lod1_path, copy_str)

    print(
        f"OK {role:20s} | HQ={hq_tris:5d} tris ({hq_path.stat().st_size // 1024:3d} KB) "
        f"| LOD1={lod_tris:5d} tris ({ratio*100:4.1f}%, {lod1_path.stat().st_size // 1024:3d} KB) "
        f"| size_m={json.dumps(size_m)}"
    )
    return {"role": role, "hq_tris": hq_tris, "lod1_tris": lod_tris, "ratio": ratio, "size_m": size_m}
