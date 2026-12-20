#!/usr/bin/env python3
"""Headless Blender 5.3 pipeline to build a realistic animated oilfield pumpjack.

Constructs an authentic Lufkin-style nodding-donkey beam pumping unit with:
- BaseFrame (static): heavy steel I-beam skid on concrete pad, wellhead stuffing box &
  flowline valve stack, 4-leg A-frame Samson Post with cross-bracing, ladder & saddle
  bearing, ribbed Gearbox reducer housing, finned Electric Motor, V-belt safety guard,
  and electrical control box.
- WalkingBeam (animated, pivoted at the saddle bearing): flanged steel I-beam,
  reinforcement web stiffeners, curved Horse Head arc with wireline groove & bridle
  cables, and rear equalizer cross-beam.
- CrankArm (animated, pivoted at the gearbox output shaft): twin cast-steel crank arms
  with heavy curved bolted counterweights and wrist-pin bosses.

Bakes COLOR_0 (R=geometric AO, G=convex edge wear, B=normalized height) across the full
assembled BVH for Godot's `vehicle_pbr.gdshader` (`VehicleMaterials`) and exports both:
- `assets/models/props/pumpjack_hq.glb`   (LOD0)
- `assets/models/props/pumpjack_lod1.glb` (LOD1, preserving animated node hierarchy)

Usage:
  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/blender/build_pumpjack.py
"""

import json
import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[2]
PROPS_DIR = ROOT / "assets" / "models" / "props"
HQ_PATH = PROPS_DIR / "pumpjack_hq.glb"
LOD1_PATH = PROPS_DIR / "pumpjack_lod1.glb"

# Pivot coordinates in Blender space (X right, +Y toward wellhead -> glTF -Z, +Z up -> glTF +Y).
SADDLE_PIVOT = Vector((0.0, 0.12, 2.58))
CRANK_PIVOT = Vector((0.0, -1.16, 1.12))

MAT_PRESETS = {
    "Paint_Yellow": ((0.64, 0.46, 0.12), 0.08, 0.76),
    "Paint_Grey": ((0.30, 0.32, 0.33), 0.08, 0.80),
    "Paint_Drab": ((0.24, 0.24, 0.19), 0.08, 0.80),
    "Steel_Dark": ((0.14, 0.15, 0.16), 0.74, 0.48),
    "Gun_Metal": ((0.18, 0.19, 0.21), 0.86, 0.36),
    "Track": ((0.13, 0.11, 0.10), 0.62, 0.68),
    "Rubber": ((0.06, 0.06, 0.065), 0.00, 0.90),
    "Lamp_Red": ((0.60, 0.06, 0.05), 0.05, 0.22),
}

AO_SAMPLES = 36
AO_MAX_DIST = 2.4
DUST_HEIGHT_CAP = 2.6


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


def ensure_mat_index(obj, mat):
    for i, slot in enumerate(obj.material_slots):
        if slot.material == mat:
            return i
    obj.data.materials.append(mat)
    return len(obj.data.materials) - 1


class MeshBuilder:
    """Helper to accumulate faceted/beveled mechanical subparts into one bmesh with materials."""

    def __init__(self, name, mats, origin=Vector((0.0, 0.0, 0.0))):
        self.name = name
        self.mats = mats
        self.origin = origin.copy()
        self.bm = bmesh.new()
        self.mat_order = []
        self.mat_map = {}

    def mat_idx(self, mat_name):
        if mat_name not in self.mat_map:
            self.mat_map[mat_name] = len(self.mat_order)
            self.mat_order.append(self.mats[mat_name])
        return self.mat_map[mat_name]

    def _finish_geom(self, verts, mat_name, smooth=False, xform=None):
        vset = set(verts)
        if xform is not None:
            for v in verts:
                v.co = xform @ v.co
        for v in verts:
            v.co -= self.origin
        midx = self.mat_idx(mat_name)
        seen_faces = set()
        for v in verts:
            for f in v.link_faces:
                if f not in seen_faces and all(fv in vset for fv in f.verts):
                    seen_faces.add(f)
                    f.material_index = midx
                    f.smooth = smooth
        return seen_faces

    def add_box(self, center, size, mat_name, rot_euler=(0.0, 0.0, 0.0), bevel=0.0):
        ret = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = ret["verts"]
        sx, sy, sz = size
        scale_m = Matrix.Diagonal((sx, sy, sz, 1.0))
        rot_m = Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        trans_m = Matrix.Translation(Vector(center))
        xf = trans_m @ rot_m @ scale_m
        if bevel > 0.0:
            vset = set(verts)
            edges = list({e for v in verts for e in v.link_edges if all(ev in vset for ev in e.verts)})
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
            self._finish_geom(all_verts, mat_name, smooth=False, xform=None)
        else:
            self._finish_geom(verts, mat_name, smooth=False, xform=xf)

    def add_ibeam(self, p0, p1, width, height, flange_t, web_t, mat_name):
        """Creates a realistic structural steel I-beam from p0 to p1 (with Z as beam-height axis)."""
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
        mid = (a + b) * 0.5
        base_xf = Matrix.Translation(mid) @ rot_m

        # Web + top flange + bottom flange.
        parts = [
            (Vector((0.0, 0.0, 0.0)), (web_t, length, max(height - 2.0 * flange_t, 0.01))),
            (Vector((0.0, 0.0, (height - flange_t) * 0.5)), (width, length, flange_t)),
            (Vector((0.0, 0.0, -(height - flange_t) * 0.5)), (width, length, flange_t)),
        ]
        for off, dims in parts:
            ret = bmesh.ops.create_cube(self.bm, size=1.0)
            xf = base_xf @ Matrix.Translation(off) @ Matrix.Diagonal((dims[0], dims[1], dims[2], 1.0))
            self._finish_geom(ret["verts"], mat_name, smooth=False, xform=xf)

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
        self._finish_geom(ret["verts"], mat_name, smooth=False, xform=xf)

    def add_cylinder(
        self, center, radius1, radius2, depth, mat_name, segments=16, rot_euler=(0.0, 0.0, 0.0), smooth=True
    ):
        ret = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=segments,
            radius1=radius1,
            radius2=radius2,
            depth=depth,
        )
        xf = Matrix.Translation(Vector(center)) @ Euler(rot_euler, "XYZ").to_matrix().to_4x4()
        self._finish_geom(ret["verts"], mat_name, smooth=smooth, xform=xf)

    def add_extruded_profile_x(self, pts_yz, x_center, thickness, mat_name, smooth=False):
        """Extrudes a 2D polygon in the (Y, Z) plane along X by `thickness` centered at `x_center`."""
        x0 = x_center - thickness * 0.5
        x1 = x_center + thickness * 0.5
        v_front = [self.bm.verts.new(Vector((x0, y, z))) for y, z in pts_yz]
        v_back = [self.bm.verts.new(Vector((x1, y, z))) for y, z in pts_yz]
        n = len(pts_yz)
        faces = []
        faces.append(self.bm.faces.new(list(reversed(v_front))))
        faces.append(self.bm.faces.new(v_back))
        for i in range(n):
            j = (i + 1) % n
            faces.append(self.bm.faces.new([v_front[i], v_front[j], v_back[j], v_back[i]]))
        all_v = v_front + v_back
        for v in all_v:
            v.co -= self.origin
        midx = self.mat_idx(mat_name)
        for f in faces:
            f.material_index = midx
            f.smooth = smooth
        bmesh.ops.recalc_face_normals(self.bm, faces=faces)

    def to_object(self):
        bmesh.ops.triangulate(self.bm, faces=self.bm.faces)
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        mesh = bpy.data.meshes.new(f"{self.name}_Mesh")
        self.bm.to_mesh(mesh)
        self.bm.free()
        for mat in self.mat_order:
            mesh.materials.append(mat)
        obj = bpy.data.objects.new(self.name, mesh)
        obj.location = self.origin
        bpy.context.collection.objects.link(obj)
        return obj


def build_base_frame(mats):
    b = MeshBuilder("BaseFrame", mats, Vector((0.0, 0.0, 0.0)))

    # 1. Concrete foundation pad + heavy twin I-beam base skid.
    b.add_box((0.0, -0.22, 0.055), (1.82, 5.15, 0.11), "Paint_Grey", bevel=0.025)
    for sx in (-0.54, 0.54):
        b.add_ibeam((sx, -2.55, 0.21), (sx, 2.02, 0.21), 0.18, 0.20, 0.03, 0.035, "Steel_Dark")
        # Anchor bolt pads along skid.
        for sy in (-2.25, -1.15, 0.12, 1.35):
            b.add_box((sx + (0.14 if sx > 0 else -0.14), sy, 0.145), (0.14, 0.18, 0.07), "Track")
    # Cross-beams tying the skid together.
    for sy in (-2.42, -1.62, -0.72, 0.12, 0.96, 1.72):
        b.add_ibeam((-0.54, sy, 0.20), (0.54, sy, 0.20), 0.14, 0.16, 0.025, 0.03, "Steel_Dark")

    # 2. Wellhead, oil catch pan, stuffing box, Christmas tree valves & flowline (+Y = 2.15).
    wy = 2.16
    b.add_cylinder((0.0, wy, 0.13), 0.42, 0.44, 0.06, "Track", segments=18, smooth=True)
    b.add_cylinder((0.0, wy, 0.20), 0.24, 0.24, 0.08, "Steel_Dark", segments=16, smooth=True)
    b.add_cylinder((0.0, wy, 0.48), 0.10, 0.11, 0.52, "Gun_Metal", segments=14, smooth=True)
    b.add_cylinder((0.0, wy, 0.74), 0.14, 0.14, 0.06, "Steel_Dark", segments=14, smooth=True)
    b.add_cylinder((0.0, wy, 0.92), 0.065, 0.08, 0.30, "Gun_Metal", segments=12, smooth=True)
    # Polished rod guide collar & tall polished rod extending into the horse-head carrier bar.
    b.add_cylinder((0.0, wy, 1.56), 0.028, 0.028, 1.24, "Gun_Metal", segments=10, smooth=True)
    # Horizontal flowline tee & shutoff handwheel.
    b.add_cylinder(
        (0.32, wy, 0.50), 0.045, 0.045, 0.62, "Steel_Dark", segments=12, rot_euler=(0.0, math.pi * 0.5, 0.0)
    )
    b.add_cylinder((0.60, wy, 0.30), 0.045, 0.045, 0.42, "Steel_Dark", segments=12)
    b.add_cylinder(
        (-0.18, wy, 0.52), 0.095, 0.095, 0.03, "Lamp_Red", segments=14, rot_euler=(0.0, math.pi * 0.5, 0.0)
    )

    # 3. 4-leg A-frame Samson Post centered at y = 0.12, rising to Saddle Bearing at z = 2.58.
    py = SADDLE_PIVOT.y
    pz = SADDLE_PIVOT.z - 0.18
    # Front and rear pairs of angled steel legs.
    legs = [
        (Vector((-0.52, py + 0.72, 0.28)), Vector((-0.20, py + 0.12, pz))),
        (Vector((0.52, py + 0.72, 0.28)), Vector((0.20, py + 0.12, pz))),
        (Vector((-0.52, py - 0.64, 0.28)), Vector((-0.20, py - 0.12, pz))),
        (Vector((0.52, py - 0.64, 0.28)), Vector((0.20, py - 0.12, pz))),
    ]
    for p0, p1 in legs:
        b.add_ibeam(p0, p1, 0.13, 0.13, 0.022, 0.024, "Steel_Dark")

    # Horizontal & X-bracing on Samson Post.
    for frac in (0.34, 0.68):
        fl = legs[0][0].lerp(legs[0][1], frac)
        fr = legs[1][0].lerp(legs[1][1], frac)
        rl = legs[2][0].lerp(legs[2][1], frac)
        rr = legs[3][0].lerp(legs[3][1], frac)
        b.add_strut(fl, fr, 0.06, 0.06, "Steel_Dark")
        b.add_strut(rl, rr, 0.06, 0.06, "Steel_Dark")
        b.add_strut(fl, rl, 0.06, 0.06, "Steel_Dark")
        b.add_strut(fr, rr, 0.06, 0.06, "Steel_Dark")
    # Diagonal X braces on front/back faces.
    b.add_strut(legs[0][0].lerp(legs[0][1], 0.08), legs[1][0].lerp(legs[1][1], 0.66), 0.045, 0.045, "Steel_Dark")
    b.add_strut(legs[1][0].lerp(legs[1][1], 0.08), legs[0][0].lerp(legs[0][1], 0.66), 0.045, 0.045, "Steel_Dark")
    b.add_strut(legs[2][0].lerp(legs[2][1], 0.08), legs[3][0].lerp(legs[3][1], 0.66), 0.045, 0.045, "Steel_Dark")
    b.add_strut(legs[3][0].lerp(legs[3][1], 0.08), legs[2][0].lerp(legs[2][1], 0.66), 0.045, 0.045, "Steel_Dark")

    # Maintenance access ladder on the +X side of the Samson Post.
    lad_bot_a = Vector((0.64, py + 0.14, 0.28))
    lad_top_a = Vector((0.34, py + 0.14, pz - 0.08))
    lad_bot_b = Vector((0.64, py - 0.14, 0.28))
    lad_top_b = Vector((0.34, py - 0.14, pz - 0.08))
    b.add_strut(lad_bot_a, lad_top_a, 0.03, 0.03, "Paint_Yellow")
    b.add_strut(lad_bot_b, lad_top_b, 0.03, 0.03, "Paint_Yellow")
    for k in range(1, 8):
        t = k / 8.0
        b.add_strut(lad_bot_a.lerp(lad_top_a, t), lad_bot_b.lerp(lad_top_b, t), 0.022, 0.022, "Paint_Yellow")

    # Top cap plate & heavy Saddle Bearing pillow-blocks.
    b.add_box((0.0, py, pz + 0.04), (0.64, 0.50, 0.09), "Steel_Dark", bevel=0.015)
    for sx in (-0.20, 0.20):
        b.add_box((sx, py, pz + 0.15), (0.14, 0.28, 0.16), "Gun_Metal", bevel=0.02)
    b.add_cylinder(
        (0.0, py, SADDLE_PIVOT.z), 0.075, 0.075, 0.66, "Gun_Metal", segments=16, rot_euler=(0.0, math.pi * 0.5, 0.0)
    )

    # 4. Gearbox / Speed Reducer Pedestal & Ribbed Cast-Iron Housing at CRANK_PIVOT.
    gy = CRANK_PIVOT.y
    gz = CRANK_PIVOT.z
    # Steel pedestal raising gearbox above skid.
    b.add_box((0.0, gy, 0.49), (0.86, 0.92, 0.42), "Steel_Dark", bevel=0.02)
    # Main cast gearbox body (stepped lower sump + upper gear case).
    b.add_box((0.0, gy, 0.88), (0.74, 0.98, 0.44), "Paint_Drab", bevel=0.03)
    b.add_box((0.0, gy + 0.04, 1.18), (0.66, 0.74, 0.46), "Paint_Drab", bevel=0.04)
    # Cast structural cooling ribs along sides of gearbox.
    for ry in (-0.28, -0.08, 0.12, 0.30):
        b.add_box((0.0, gy + ry, 0.94), (0.80, 0.045, 0.34), "Track")
    # Top inspection cover flange.
    b.add_box((0.0, gy + 0.04, 1.43), (0.50, 0.52, 0.05), "Steel_Dark", bevel=0.01)
    # Output crank shaft protruding left & right.
    b.add_cylinder(
        (0.0, gy, gz), 0.11, 0.11, 1.24, "Gun_Metal", segments=18, rot_euler=(0.0, math.pi * 0.5, 0.0)
    )
    # Input pulley sheave (at rear-side of gearbox).
    b.add_cylinder(
        (0.46, gy - 0.30, 0.88), 0.24, 0.24, 0.10, "Gun_Metal", segments=18, rot_euler=(0.0, math.pi * 0.5, 0.0)
    )

    # 5. Electric Motor / Prime Mover & Teardrop V-Belt Guard at rear (y = -2.18).
    my = -2.14
    # Slide-rail motor mount.
    b.add_box((0.0, my, 0.36), (0.76, 0.72, 0.14), "Steel_Dark", bevel=0.015)
    # Main finned motor barrel (aligned along X).
    b.add_cylinder(
        (-0.04, my, 0.66), 0.26, 0.26, 0.64, "Paint_Grey", segments=18, rot_euler=(0.0, math.pi * 0.5, 0.0)
    )
    # Cooling fins ringing the motor barrel.
    for fx in (-0.28, -0.20, -0.12, -0.04, 0.04, 0.12, 0.20):
        b.add_cylinder(
            (fx, my, 0.66), 0.285, 0.285, 0.025, "Steel_Dark", segments=18, rot_euler=(0.0, math.pi * 0.5, 0.0)
        )
    # Fan shroud + top electrical terminal box.
    b.add_cylinder(
        (-0.38, my, 0.66), 0.24, 0.26, 0.14, "Steel_Dark", segments=16, rot_euler=(0.0, math.pi * 0.5, 0.0)
    )
    b.add_box((-0.04, my, 0.96), (0.20, 0.18, 0.14), "Steel_Dark", bevel=0.015)
    # Teardrop V-belt safety guard bridging motor pulley to gearbox pulley (+X side).
    guard_pts = [
        (my - 0.18, 0.50),
        (my - 0.18, 0.82),
        (gy - 0.24, 1.14),
        (gy - 0.06, 1.04),
        (gy - 0.06, 0.70),
        (my + 0.06, 0.48),
    ]
    b.add_extruded_profile_x(guard_pts, 0.46, 0.16, "Paint_Yellow")
    # Control cabinet mounted on vertical post beside motor (-X side).
    b.add_strut((-0.66, my + 0.18, 0.22), (-0.66, my + 0.18, 1.38), 0.05, 0.05, "Steel_Dark")
    b.add_box((-0.66, my + 0.18, 1.24), (0.24, 0.34, 0.46), "Paint_Grey", bevel=0.015)

    return b.to_object()


def build_walking_beam(mats):
    b = MeshBuilder("WalkingBeam", mats, SADDLE_PIVOT)
    pz = SADDLE_PIVOT.z
    py = SADDLE_PIVOT.y

    # 1. Main wide-flange I-beam from rear equalizer (y = -1.52) to horse head (y = +1.86).
    b.add_ibeam((0.0, -1.52, pz + 0.18), (0.0, 1.86, pz + 0.18), 0.28, 0.38, 0.048, 0.055, "Paint_Yellow")

    # Web stiffener ribs along the walking beam.
    for sy in (-1.20, -0.58, py, 0.82, 1.44):
        b.add_box((0.0, sy, pz + 0.18), (0.26, 0.04, 0.30), "Steel_Dark")

    # Center saddle bearing clamp plate gripping the pivot shaft.
    b.add_box((0.0, py, pz + 0.01), (0.44, 0.38, 0.10), "Steel_Dark", bevel=0.012)

    # Rear tail equalizer bearing & cross-beam at y = -1.16 (directly above crank shaft!).
    ey = CRANK_PIVOT.y
    b.add_box((0.0, ey, pz - 0.06), (1.16, 0.18, 0.16), "Steel_Dark", bevel=0.02)
    b.add_cylinder(
        (0.0, ey, pz - 0.04), 0.09, 0.09, 0.38, "Gun_Metal", segments=14, rot_euler=(0.0, math.pi * 0.5, 0.0)
    )
    # Twin pitman connecting rods reaching cleanly down to the crank pin zone.
    for sx in (-0.54, 0.54):
        b.add_strut((sx, ey, pz - 0.10), (sx, ey, CRANK_PIVOT.z + 0.36), 0.06, 0.06, "Steel_Dark")

    # 2. Iconic curved Horse Head at the front (arc centered on SADDLE_PIVOT, radius ~2.04m).
    arc_r = 2.04
    arc_steps = 12
    a_top = 0.26
    a_bot = -0.34
    outer_pts = []
    inner_pts = []
    for k in range(arc_steps + 1):
        ang = a_top + (a_bot - a_top) * (k / float(arc_steps))
        oy = py + math.cos(ang) * arc_r
        oz = pz + math.sin(ang) * arc_r
        outer_pts.append((oy, oz))
        # Inner cutout curve narrows gracefully toward the beam nose.
        ir = arc_r - (0.30 + 0.12 * math.cos((ang - a_top) * 2.5))
        inner_pts.append((py + math.cos(ang) * ir, pz + math.sin(ang) * ir))

    # Main horse head cheek web (extruded along X).
    cheek_poly = outer_pts + list(reversed(inner_pts))
    b.add_extruded_profile_x(cheek_poly, 0.0, 0.24, "Paint_Yellow")

    # Raised curved faceplate rim along the front arc (wireline track) with dark steel trim.
    rim_outer = []
    rim_inner = []
    for k in range(arc_steps + 1):
        ang = a_top + (a_bot - a_top) * (k / float(arc_steps))
        rim_outer.append((py + math.cos(ang) * (arc_r + 0.045), pz + math.sin(ang) * (arc_r + 0.045)))
        rim_inner.append((py + math.cos(ang) * (arc_r - 0.04), pz + math.sin(ang) * (arc_r - 0.04)))
    b.add_extruded_profile_x(rim_outer + list(reversed(rim_inner)), 0.0, 0.34, "Steel_Dark")

    # Throat brace struts connecting horse head back to walking beam.
    b.add_strut((0.0, py + 1.46, pz + 0.26), (0.0, outer_pts[1][0] - 0.12, outer_pts[1][1] - 0.04), 0.14, 0.09, "Paint_Yellow")
    b.add_strut((0.0, py + 1.46, pz + 0.04), (0.0, outer_pts[-2][0] - 0.14, outer_pts[-2][1] + 0.08), 0.14, 0.09, "Paint_Yellow")

    # Dual steel wireline bridle cables hanging straight down from top of horse head to carrier bar.
    bridle_y = py + arc_r + 0.02
    bridle_top_z = pz + math.sin(a_top - 0.05) * arc_r
    bridle_bot_z = pz - 1.15
    for sx in (-0.08, 0.08):
        b.add_cylinder((sx, bridle_y, (bridle_top_z + bridle_bot_z) * 0.5), 0.018, 0.018, bridle_top_z - bridle_bot_z, "Gun_Metal", segments=8)
    # Carrier bar + polished rod clamp at bottom of bridle.
    b.add_box((0.0, bridle_y, bridle_bot_z), (0.24, 0.09, 0.08), "Steel_Dark", bevel=0.01)

    return b.to_object()


def build_crank_arm(mats):
    b = MeshBuilder("CrankArm", mats, CRANK_PIVOT)
    gy = CRANK_PIVOT.y
    gz = CRANK_PIVOT.z

    # Twin heavy fan-shaped crank arms + segmented counterweights on both sides of gearbox.
    for sx in (-0.54, 0.54):
        # Hub collar gripping gearbox output shaft.
        b.add_cylinder(
            (sx, gy, gz), 0.18, 0.18, 0.16, "Gun_Metal", segments=16, rot_euler=(0.0, math.pi * 0.5, 0.0)
        )
        # Crank arm body (elongated tapered bar extending to counterweight radius ~0.88m).
        arm_pts = [
            (gy - 0.20, gz - 0.18),
            (gy - 0.28, gz + 0.72),
            (gy + 0.28, gz + 0.72),
            (gy + 0.20, gz - 0.18),
        ]
        b.add_extruded_profile_x(arm_pts, sx, 0.11, "Steel_Dark")

        # Curved heavy fan counterweight slab bolted at outer radius of crank arm.
        cw_outer = []
        cw_inner = []
        r_out = 0.92
        r_in = 0.52
        for k in range(9):
            ang = math.radians(52.0 + k * (76.0 / 8.0))
            cw_outer.append((gy + math.cos(ang) * r_out, gz + math.sin(ang) * r_out))
            cw_inner.append((gy + math.cos(ang) * r_in, gz + math.sin(ang) * r_in))
        cw_poly = cw_outer + list(reversed(cw_inner))
        b.add_extruded_profile_x(cw_poly, sx + (0.04 if sx > 0 else -0.04), 0.18, "Paint_Yellow")

        # Secondary dark iron trim weight + wrist pin boss.
        b.add_box((sx + (0.11 if sx > 0 else -0.11), gy, gz + 0.74), (0.06, 0.32, 0.16), "Track", bevel=0.012)
        b.add_cylinder(
            (sx, gy, gz + 0.52), 0.065, 0.065, 0.22, "Gun_Metal", segments=12, rot_euler=(0.0, math.pi * 0.5, 0.0)
        )

    return b.to_object()


def fibonacci_hemisphere(n):
    dirs = []
    golden_angle = math.pi * (3.0 - math.sqrt(5.0))
    for i in range(n):
        z = (i + 0.5) / n
        r = math.sqrt(max(0.0, 1.0 - z * z))
        theta = golden_angle * i
        dirs.append(Vector((math.cos(theta) * r, math.sin(theta) * r, z)))
    return dirs


HEMI_DIRS = fibonacci_hemisphere(AO_SAMPLES)


def tangent_frame(normal):
    up = Vector((0.0, 0.0, 1.0)) if abs(normal.z) < 0.92 else Vector((1.0, 0.0, 0.0))
    t = up.cross(normal).normalized()
    b = normal.cross(t)
    return t, b, normal


def bake_ao_wear_height_multi(objs):
    """Bakes R=AO, G=convex edge wear, B=normalized height against the combined world BVH."""
    # Combined world-space BVH so crevices between BaseFrame, WalkingBeam and CrankArm occlude.
    bm_all = bmesh.new()
    for obj in objs:
        tmp = bmesh.new()
        tmp.from_mesh(obj.data)
        bmesh.ops.transform(tmp, matrix=obj.matrix_world, verts=tmp.verts)
        for v in tmp.verts:
            bm_all.verts.new(v.co)
        tmp.verts.ensure_lookup_table()
        bm_all.verts.ensure_lookup_table()
        base_idx = len(bm_all.verts) - len(tmp.verts)
        for f in tmp.faces:
            try:
                bm_all.faces.new([bm_all.verts[base_idx + v.index] for v in f.verts])
            except ValueError:
                pass
        tmp.free()

    bmesh.ops.triangulate(bm_all, faces=bm_all.faces)
    bm_all.verts.ensure_lookup_table()
    bm_all.faces.ensure_lookup_table()
    bvh = BVHTree.FromBMesh(bm_all)
    min_z = min((v.co.z for v in bm_all.verts), default=0.0)
    bm_all.free()

    for obj in objs:
        mesh = obj.data
        world_m = obj.matrix_world
        rot_m = world_m.to_3x3().normalized()

        bm_weld = bmesh.new()
        bm_weld.from_mesh(mesh)
        bmesh.ops.remove_doubles(bm_weld, verts=bm_weld.verts, dist=0.002)
        bm_weld.verts.ensure_lookup_table()
        bm_weld.edges.ensure_lookup_table()
        bm_weld.faces.ensure_lookup_table()
        bm_weld.normal_update()

        def pos_key(co):
            return (round(co.x * 250.0), round(co.y * 250.0), round(co.z * 250.0))

        wear_by_pos = {}
        for edge in bm_weld.edges:
            if len(edge.link_faces) != 2:
                continue
            f0, f1 = edge.link_faces
            dot = max(-1.0, min(1.0, f0.normal.dot(f1.normal)))
            angle = math.acos(dot)
            if angle < 0.40:
                continue
            delta = f1.calc_center_median() - f0.calc_center_median()
            if delta.dot(f0.normal) < -1e-4:
                strength = min(1.0, (angle - 0.35) / 1.05)
                for v in edge.verts:
                    k = pos_key(v.co)
                    if strength > wear_by_pos.get(k, 0.0):
                        wear_by_pos[k] = strength
        bm_weld.free()

        bm = bmesh.new()
        bm.from_mesh(mesh)
        bm.verts.ensure_lookup_table()
        bm.faces.ensure_lookup_table()
        bm.normal_update()

        ao_by_vert = []
        for v in bm.verts:
            wpos = world_m @ v.co
            wnrm = (rot_m @ v.normal).normalized()
            if wnrm.length_squared < 1e-6:
                ao_by_vert.append(0.85)
                continue
            t, b_ax, n = tangent_frame(wnrm)
            origin = wpos + n * 0.015
            occ = 0.0
            for d in HEMI_DIRS:
                wdir = t * d.x + b_ax * d.y + n * d.z
                hit_loc, _hn, _hi, hit_dist = bvh.ray_cast(origin, wdir, AO_MAX_DIST)
                if hit_loc is not None:
                    occ += 1.0 - (hit_dist / AO_MAX_DIST) * 0.65
                elif wdir.z < -0.05:
                    gdist = (wpos.z - min_z) / max(0.05, -wdir.z)
                    if gdist < AO_MAX_DIST:
                        occ += (1.0 - gdist / AO_MAX_DIST) * 0.72
            ao_by_vert.append(max(0.18, min(1.0, 1.0 - (occ / AO_SAMPLES) * 1.15)))

        uv_layer = bm.loops.layers.uv.verify()
        color_layer = bm.loops.layers.color.verify()
        for f in bm.faces:
            fn = f.normal
            ax, ay, az = abs(fn.x), abs(fn.y), abs(fn.z)
            for loop in f.loops:
                v = loop.vert
                wpos = world_m @ v.co
                # Simple clean box-projected UV in meters for triplanar/detail PBR sampling.
                if az >= ax and az >= ay:
                    loop[uv_layer].uv = (wpos.x * 0.5, wpos.y * 0.5)
                elif ax >= ay:
                    loop[uv_layer].uv = (wpos.y * 0.5, wpos.z * 0.5)
                else:
                    loop[uv_layer].uv = (wpos.x * 0.5, wpos.z * 0.5)
                ao = ao_by_vert[v.index]
                wear = wear_by_pos.get(pos_key(v.co), 0.0)
                h_norm = max(0.0, min(1.0, (wpos.z - min_z) / DUST_HEIGHT_CAP))
                loop[color_layer] = (ao, wear, h_norm, 1.0)

        bm.to_mesh(mesh)
        bm.free()
        if mesh.color_attributes:
            mesh.color_attributes[0].name = "Color"
        mesh.update()


def count_tris(objs):
    total = 0
    for o in objs:
        o.data.calc_loop_triangles()
        total += len(o.data.loop_triangles)
    return total


def measure_gltf_size(objs):
    """Returns [width_x, height_y, depth_z] in glTF Y-up meters."""
    xs, ys, zs = [], [], []
    for o in objs:
        for v in o.data.vertices:
            wp = o.matrix_world @ v.co
            xs.append(wp.x)
            ys.append(wp.z)  # Blender Z -> glTF Y
            zs.append(-wp.y)  # Blender +Y -> glTF -Z
    return [
        round(max(xs) - min(xs), 3),
        round(max(ys) - min(ys), 3),
        round(max(zs) - min(zs), 3),
    ]


def export_hierarchy(root_obj, parts, out_path):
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
        export_copyright="Original CC0 oilfield pumpjack built for Aegis Protocol.",
    )


def make_lod1_copy(root_obj, parts):
    lod_root = bpy.data.objects.new("PumpjackRoot_LOD1", None)
    bpy.context.collection.objects.link(lod_root)
    lod_parts = []
    ratios = {"BaseFrame": 0.45, "WalkingBeam": 0.55, "CrankArm": 0.50}
    for p in parts:
        cp = p.copy()
        cp.data = p.data.copy()
        cp.name = p.name
        bpy.context.collection.objects.link(cp)
        cp.parent = lod_root
        cp.matrix_parent_inverse = Matrix.Identity(4)
        bpy.ops.object.select_all(action="DESELECT")
        cp.select_set(True)
        bpy.context.view_layer.objects.active = cp
        dec = cp.modifiers.new(name="LodDecimate", type="DECIMATE")
        dec.decimate_type = "COLLAPSE"
        dec.ratio = ratios.get(p.name, 0.5)
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=dec.name)
        lod_parts.append(cp)
    return lod_root, lod_parts


def main():
    clear_scene()
    mats = make_materials()

    root_obj = bpy.data.objects.new("PumpjackRoot", None)
    bpy.context.collection.objects.link(root_obj)

    base = build_base_frame(mats)
    beam = build_walking_beam(mats)
    crank = build_crank_arm(mats)
    parts = [base, beam, crank]
    for p in parts:
        p.parent = root_obj
        p.matrix_parent_inverse = Matrix.Identity(4)
    bpy.context.view_layer.update()

    bake_ao_wear_height_multi(parts)

    hq_tris = count_tris(parts)
    size_m = measure_gltf_size(parts)
    export_hierarchy(root_obj, parts, HQ_PATH)

    # Rename HQ parts temporarily so LOD1 keeps clean names "BaseFrame"/"WalkingBeam"/"CrankArm".
    for p in parts:
        p.name = p.name + "_HQ"
    lod_parts = []
    lod_root = bpy.data.objects.new("Pumpjack", None)
    bpy.context.collection.objects.link(lod_root)
    ratios = {"BaseFrame_HQ": 0.44, "WalkingBeam_HQ": 0.52, "CrankArm_HQ": 0.48}
    for p in parts:
        cp = p.copy()
        cp.data = p.data.copy()
        cp.name = p.name.replace("_HQ", "")
        bpy.context.collection.objects.link(cp)
        cp.parent = lod_root
        cp.matrix_parent_inverse = Matrix.Identity(4)
        bpy.ops.object.select_all(action="DESELECT")
        cp.select_set(True)
        bpy.context.view_layer.objects.active = cp
        dec = cp.modifiers.new(name="LodDecimate", type="DECIMATE")
        dec.decimate_type = "COLLAPSE"
        dec.ratio = ratios.get(p.name, 0.5)
        dec.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=dec.name)
        lod_parts.append(cp)
    bpy.context.view_layer.update()

    lod_tris = count_tris(lod_parts)
    export_hierarchy(lod_root, lod_parts, LOD1_PATH)

    print(
        f"OK pumpjack | HQ={hq_tris} tris ({HQ_PATH.stat().st_size // 1024} KB) "
        f"| LOD1={lod_tris} tris ({LOD1_PATH.stat().st_size // 1024} KB) "
        f"| size_m={json.dumps(size_m)}"
    )


if __name__ == "__main__":
    main()
