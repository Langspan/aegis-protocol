#!/usr/bin/env python3
"""Procedural hard-surface detail & military stowage library for Blender 5.3 vehicle kitbashing.

Builds clean, beveled, game-ready military hardware details (ERA blocks, TUSK reactive skirts,
welded bustle stowage racks packed with bags/boxes/jerry cans/camo rolls, catenary tow cables,
smoke grenade launchers, rear external fuel drums, slat cages, TOW/ATGM pods, Pantsir SAM tube
banks, RIwP missile pods, rotating radar arrays, armor bolt strips, and louvered vents) that snap
onto vehicle hulls/turrets and bake seamlessly into COLOR_0 for `vehicle_pbr.gdshader`.
"""

import math

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector


def _mat_slot_index(obj, mat_getter, mat_name):
    mat = mat_getter(mat_name)
    for idx, slot in enumerate(obj.material_slots):
        if slot.material == mat:
            return idx
    obj.data.materials.append(mat)
    return len(obj.material_slots) - 1


class DetailBuilder:
    """Accumulates beveled hard-surface primitives into one clean multi-material mesh."""

    def __init__(self, name, mat_getter):
        self.name = name
        self.mat_getter = mat_getter
        self.mesh = bpy.data.meshes.new(f"{name}_Mesh")
        self.obj = bpy.data.objects.new(name, self.mesh)
        bpy.context.collection.objects.link(self.obj)
        self.bm = bmesh.new()

    def _m_idx(self, mat_name):
        return _mat_slot_index(self.obj, self.mat_getter, mat_name)

    def _xform(self, pos, rot_deg=(0.0, 0.0, 0.0)):
        rot = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix().to_4x4()
        return Matrix.Translation(Vector(pos)) @ rot

    def add_box(self, size, pos, rot_deg=(0.0, 0.0, 0.0), mat="Steel_Dark", bevel=0.0):
        sx, sy, sz = size
        ret = bmesh.ops.create_cube(self.bm, size=1.0)
        verts = ret["verts"]
        scale_m = Matrix.Diagonal((sx, sy, sz, 1.0))
        bmesh.ops.transform(self.bm, matrix=scale_m, verts=verts)
        if bevel > 0.0:
            edges = list({e for v in verts for e in v.link_edges})
            bevel_ret = bmesh.ops.bevel(
                self.bm,
                geom=edges,
                offset=min(bevel, min(sx, sy, sz) * 0.35),
                segments=1,
                affect="EDGES",
                clamp_overlap=True,
            )
            verts = [v for v in (set(verts) | set(bevel_ret.get("verts", []))) if v.is_valid]
        m_idx = self._m_idx(mat)
        faces = {f for v in verts for f in v.link_faces}
        for f in faces:
            f.material_index = m_idx
        bmesh.ops.transform(self.bm, matrix=self._xform(pos, rot_deg), verts=verts)

    def add_cyl(
        self,
        radius,
        depth,
        pos,
        rot_deg=(0.0, 0.0, 0.0),
        mat="Steel_Dark",
        segs=12,
        r_top=None,
    ):
        rt = radius if r_top is None else r_top
        ret = bmesh.ops.create_cone(
            self.bm,
            cap_ends=True,
            cap_tris=False,
            segments=segs,
            radius1=radius,
            radius2=rt,
            depth=depth,
        )
        verts = ret["verts"]
        m_idx = self._m_idx(mat)
        for f in {f for v in verts for f in v.link_faces}:
            f.material_index = m_idx
        bmesh.ops.transform(self.bm, matrix=self._xform(pos, rot_deg), verts=verts)

    def add_tube_path(self, points, radius, mat="Steel_Dark", segs=8):
        """Sweeps a clean circular tube along a 3D polyline (for draped tow cables / pipes)."""
        if len(points) < 2:
            return
        pts = [Vector(p) for p in points]
        rings = []
        m_idx = self._m_idx(mat)
        for i, p in enumerate(pts):
            if i == 0:
                tangent = (pts[1] - pts[0]).normalized()
            elif i == len(pts) - 1:
                tangent = (pts[-1] - pts[-2]).normalized()
            else:
                tangent = (pts[i + 1] - pts[i - 1]).normalized()
            if tangent.length_squared < 1e-6:
                tangent = Vector((0.0, 1.0, 0.0))
            up = Vector((0.0, 0.0, 1.0)) if abs(tangent.z) < 0.9 else Vector((1.0, 0.0, 0.0))
            side = tangent.cross(up).normalized()
            binorm = side.cross(tangent).normalized()
            ring = []
            for s in range(segs):
                ang = (2.0 * math.pi * s) / segs
                v_pos = p + (side * math.cos(ang) + binorm * math.sin(ang)) * radius
                ring.append(self.bm.verts.new(v_pos))
            rings.append(ring)
        for i in range(len(rings) - 1):
            r0, r1 = rings[i], rings[i + 1]
            for s in range(segs):
                sn = (s + 1) % segs
                try:
                    f = self.bm.faces.new((r0[s], r0[sn], r1[sn], r1[s]))
                    f.material_index = m_idx
                except ValueError:
                    pass
        for cap_ring, rev in ((rings[0], True), (rings[-1], False)):
            try:
                f = self.bm.faces.new(tuple(reversed(cap_ring)) if rev else tuple(cap_ring))
                f.material_index = m_idx
            except ValueError:
                pass

    def add_bolt_row(self, start, end, count, radius=0.024, depth=0.024, rot_deg=(0, 0, 0)):
        p0, p1 = Vector(start), Vector(end)
        for i in range(count):
            t = 0.0 if count <= 1 else float(i) / float(count - 1)
            p = p0.lerp(p1, t)
            self.add_cyl(radius, depth, p, rot_deg=rot_deg, mat="Steel_Dark", segs=6)

    def add_smoke_launcher_bank(
        self, pos, yaw_deg=0.0, tubes=4, pitch_deg=32.0, mat="Paint_Tan", is_lod1=False
    ):
        """Adds an angled multi-tube smoke grenade discharger cluster on a turret cheek."""
        segs = 6 if is_lod1 else 10
        rot_m = Euler((0.0, 0.0, math.radians(yaw_deg)), "XYZ").to_matrix()
        origin = Vector(pos)
        # Base mounting plate
        self.add_box(
            (0.08, 0.24 + tubes * 0.04, 0.14),
            origin,
            rot_deg=(0.0, 0.0, yaw_deg),
            mat="Steel_Dark",
            bevel=0.01,
        )
        spread = 10.0
        for i in range(tubes):
            frac = (float(i) / max(tubes - 1, 1)) - 0.5
            local_off = Vector((0.06, frac * (tubes * 0.085), (i % 2) * 0.055))
            world_p = origin + rot_m @ local_off
            t_yaw = yaw_deg + frac * spread * 2.0
            # Cylinder local +Z points along barrel; +X rotation tilts +Z toward -Y (fwd) + +Z (up)
            self.add_cyl(
                0.044,
                0.30,
                world_p,
                rot_deg=(90.0 - pitch_deg, 0.0, t_yaw),
                mat="Steel_Dark",
                segs=segs,
            )
            # Rubber cap tip
            tip_rot = Euler(
                (math.radians(90.0 - pitch_deg), 0.0, math.radians(t_yaw)), "XYZ"
            ).to_matrix()
            tip_p = world_p + tip_rot @ Vector((0.0, 0.0, 0.155))
            self.add_cyl(
                0.048,
                0.03,
                tip_p,
                rot_deg=(90.0 - pitch_deg, 0.0, t_yaw),
                mat="Rubber",
                segs=segs,
            )

    def add_jerrycan(self, pos, rot_deg=(0.0, 0.0, 0.0), mat="Jerrycan"):
        """Adds a realistic 20L NATO jerry can with top carry handle, spout, and side ribs."""
        base_m = self._xform(pos, rot_deg)
        # Main body (0.17 x 0.35 x 0.47 m)
        self.add_box((0.17, 0.35, 0.44), pos, rot_deg=rot_deg, mat=mat, bevel=0.025)
        # Recessed handle rails + filler neck on top
        for dy in (-0.11, 0.0, 0.11):
            p = base_m @ Vector((0.0, dy, 0.24))
            self.add_box((0.03, 0.03, 0.06), p, rot_deg=rot_deg, mat=mat)
        bar_p = base_m @ Vector((0.0, 0.0, 0.265))
        self.add_box((0.035, 0.26, 0.025), bar_p, rot_deg=rot_deg, mat=mat)
        cap_p = base_m @ Vector((0.0, -0.11, 0.255))
        self.add_cyl(0.028, 0.05, cap_p, rot_deg=rot_deg, mat="Steel_Dark", segs=8)

    def add_ammo_box(self, pos, size=(0.36, 0.52, 0.28), rot_deg=(0.0, 0.0, 0.0), mat="Paint_Olive"):
        """Adds a heavy metal ammunition/equipment crate with lid rim and corner clasps."""
        self.add_box(size, pos, rot_deg=rot_deg, mat=mat, bevel=0.014)
        base_m = self._xform(pos, rot_deg)
        lid_p = base_m @ Vector((0.0, 0.0, size[2] * 0.46))
        self.add_box(
            (size[0] * 1.04, size[1] * 1.04, size[2] * 0.14),
            lid_p,
            rot_deg=rot_deg,
            mat=mat,
            bevel=0.008,
        )
        for sx in (-1.0, 1.0):
            clasp_p = base_m @ Vector((sx * size[0] * 0.51, 0.0, size[2] * 0.26))
            self.add_box((0.025, 0.07, 0.10), clasp_p, rot_deg=rot_deg, mat="Steel_Dark")

    def add_canvas_pack(
        self, pos, size=(0.46, 0.34, 0.30), rot_deg=(0.0, 0.0, 0.0), mat="Canvas"
    ):
        """Adds a strapped canvas rucksack / duffle pack with cinched leather/steel straps."""
        self.add_box(size, pos, rot_deg=rot_deg, mat=mat, bevel=min(size) * 0.22)
        base_m = self._xform(pos, rot_deg)
        for sx in (-0.28, 0.28):
            sp = base_m @ Vector((sx * size[0], 0.0, 0.0))
            self.add_box(
                (0.035, size[1] * 1.04, size[2] * 1.04), sp, rot_deg=rot_deg, mat="Steel_Dark"
            )

    def add_rolled_tarp(self, pos, length=1.10, radius=0.14, rot_deg=(0.0, 90.0, 0.0), mat="Canvas_Tan", is_lod1=False):
        """Adds a rolled camouflage net / tarp cylinder bound with dark tie-down straps."""
        segs = 8 if is_lod1 else 14
        self.add_cyl(radius, length, pos, rot_deg=rot_deg, mat=mat, segs=segs)
        base_m = self._xform(pos, rot_deg)
        for frac in (-0.32, 0.0, 0.32):
            sp = base_m @ Vector((0.0, 0.0, frac * length))
            self.add_cyl(radius * 1.06, 0.045, sp, rot_deg=rot_deg, mat="Steel_Dark", segs=segs)

    def add_bustle_stowage_rack(
        self, center, width, depth, height, paint_mat="Paint_Tan", is_lod1=False, packed=True
    ):
        """Adds a welded rear turret bustle rack cage packed with military stowage gear."""
        cx, cy, cz = center
        bar = 0.032
        # Floor rails + perimeter frame
        self.add_box((width, depth, bar), (cx, cy, cz), mat="Steel_Dark")
        self.add_box((width, bar, bar), (cx, cy + depth * 0.5, cz + height), mat="Steel_Dark")
        for sx in (-1.0, 1.0):
            x = cx + sx * width * 0.5
            self.add_box((bar, depth, bar), (x, cy, cz + height), mat="Steel_Dark")
            for fy in (-0.45, 0.0, 0.45):
                self.add_box(
                    (bar, bar, height), (x, cy + fy * depth, cz + height * 0.5), mat="Steel_Dark"
                )
        n_posts = 4 if is_lod1 else 7
        for i in range(n_posts):
            fx = -0.46 + 0.92 * (float(i) / max(n_posts - 1, 1))
            self.add_box(
                (bar, bar, height),
                (cx + fx * width, cy + depth * 0.5, cz + height * 0.5),
                mat="Steel_Dark",
            )
        if not packed:
            return
        # Pack realistic military gear inside the bustle basket
        floor_z = cz + bar * 0.6
        # Rolled tarp / camo net across the back rail
        self.add_rolled_tarp(
            (cx, cy + depth * 0.24, floor_z + height * 0.85),
            length=width * 0.78,
            radius=0.13,
            rot_deg=(0.0, 90.0, 0.0),
            mat="Canvas_Tan" if paint_mat != "Paint_Tan" else "Canvas",
            is_lod1=is_lod1,
        )
        # Ammo crate on left
        self.add_ammo_box(
            (cx - width * 0.28, cy - depth * 0.06, floor_z + 0.16),
            size=(min(0.46, width * 0.28), min(0.42, depth * 0.65), 0.30),
            rot_deg=(0.0, 0.0, 5.0),
            mat="Paint_Olive" if paint_mat == "Paint_Tan" else "Paint_Drab",
        )
        # Canvas duffle pack in center
        self.add_canvas_pack(
            (cx + width * 0.03, cy - depth * 0.04, floor_z + 0.17),
            size=(min(0.56, width * 0.32), min(0.42, depth * 0.66), 0.32),
            rot_deg=(0.0, 0.0, -4.0),
            mat="Canvas_Tan",
        )
        # Pair of strapped NATO jerry cans on right
        if width >= 1.4:
            self.add_jerrycan(
                (cx + width * 0.30, cy - depth * 0.06, floor_z + 0.22),
                rot_deg=(0.0, 0.0, 8.0),
                mat="Jerrycan",
            )
            if not is_lod1:
                self.add_jerrycan(
                    (cx + width * 0.40, cy - depth * 0.04, floor_z + 0.22),
                    rot_deg=(0.0, 0.0, -6.0),
                    mat="Paint_Tan" if paint_mat != "Paint_Tan" else "Jerrycan",
                )

    def add_era_row(
        self,
        start,
        end,
        count,
        brick_size=(0.30, 0.42, 0.12),
        rot_deg=(0.0, 0.0, 0.0),
        mat="Paint_Olive",
        with_bolts=True,
    ):
        """Places a crisp row of beveled Explosive Reactive Armor (ERA) bricks with seam gaps."""
        p0, p1 = Vector(start), Vector(end)
        base_rot = Euler(tuple(math.radians(a) for a in rot_deg), "XYZ").to_matrix()
        for i in range(count):
            t = 0.5 if count <= 1 else float(i) / float(count - 1)
            p = p0.lerp(p1, t)
            self.add_box(brick_size, p, rot_deg=rot_deg, mat=mat, bevel=0.018)
            if with_bolts:
                for bx in (-brick_size[0] * 0.32, brick_size[0] * 0.32):
                    bp = p + base_rot @ Vector((bx, 0.0, brick_size[2] * 0.52))
                    self.add_cyl(0.018, 0.02, bp, rot_deg=rot_deg, mat="Steel_Dark", segs=6)

    def add_slat_cage(self, center, width, height, bars=5, facing_axis="y", mat="Steel_Dark"):
        """Adds RPG bar-slat armor screen."""
        cx, cy, cz = center
        thick = 0.022
        depth = 0.07
        if facing_axis == "y":
            for i in range(bars):
                fz = -0.45 + 0.90 * (float(i) / max(bars - 1, 1))
                self.add_box((width, depth, thick), (cx, cy, cz + fz * height), mat=mat)
            for fx in (-0.48, -0.16, 0.16, 0.48):
                self.add_box((thick, depth * 1.15, height), (cx + fx * width, cy, cz), mat=mat)
        else:
            for i in range(bars):
                fz = -0.45 + 0.90 * (float(i) / max(bars - 1, 1))
                self.add_box((depth, width, thick), (cx, cy, cz + fz * height), mat=mat)
            for fy in (-0.48, 0.0, 0.48):
                self.add_box((depth * 1.15, thick, height), (cx, cy + fy * width, cz), mat=mat)

    def add_external_fuel_drum(self, pos, radius=0.25, length=0.92, mat="Paint_Olive", is_lod1=False):
        """Adds a signature Russian MBT cylindrical rear external fuel drum with straps & ribs."""
        segs = 10 if is_lod1 else 16
        cx, cy, cz = pos
        self.add_cyl(radius, length, pos, rot_deg=(0.0, 90.0, 0.0), mat=mat, segs=segs)
        # End chimes + center stiffening ribs + mounting straps
        for fx in (-0.46, -0.18, 0.18, 0.46):
            r_band = radius * (1.05 if abs(fx) > 0.3 else 1.03)
            self.add_cyl(
                r_band,
                0.035,
                (cx + fx * length, cy, cz),
                rot_deg=(0.0, 90.0, 0.0),
                mat="Steel_Dark" if abs(fx) < 0.3 else mat,
                segs=segs,
            )
        # Mounting cradle brackets under drum
        for fx in (-0.30, 0.30):
            self.add_box(
                (0.06, radius * 1.5, radius * 0.9),
                (cx + fx * length, cy - radius * 0.35, cz - radius * 0.55),
                mat="Steel_Dark",
            )

    def add_draped_tow_cable(self, start, end, sag_vec, radius=0.032, is_lod1=False):
        """Adds a catenary draped steel tow cable with forged eye loops at both ends."""
        p0, p1, sag = Vector(start), Vector(end), Vector(sag_vec)
        steps = 6 if is_lod1 else 12
        pts = []
        for i in range(steps + 1):
            t = float(i) / float(steps)
            arc = 4.0 * t * (1.0 - t)
            pts.append(p0.lerp(p1, t) + sag * arc)
        self.add_tube_path(pts, radius, mat="Steel_Dark", segs=6 if is_lod1 else 8)
        # Forged eye rings at both ends
        for ep in (p0, p1):
            self.add_cyl(radius * 2.1, radius * 2.2, ep, rot_deg=(90.0, 0.0, 0.0), mat="Steel_Dark", segs=8)

    def finish(self):
        """Writes bmesh to mesh, creates UVMap, splits sharp edges, and returns the object."""
        self.bm.normal_update()
        self.bm.edges.ensure_lookup_table()
        sharp = []
        for e in self.bm.edges:
            if len(e.link_faces) == 2:
                dot = max(-1.0, min(1.0, e.link_faces[0].normal.dot(e.link_faces[1].normal)))
                if math.acos(dot) > math.radians(40.0):
                    sharp.append(e)
        if sharp:
            bmesh.ops.split_edges(self.bm, edges=sharp)
        self.bm.to_mesh(self.mesh)
        self.bm.free()
        if not self.mesh.uv_layers:
            self.mesh.uv_layers.new(name="UVMap")
        self.mesh.update()
        self.mesh.validate(verbose=False)
        return self.obj
