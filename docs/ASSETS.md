# RTS Asset Pipeline & Optimization Guide

This document describes how 3D models, PBR textures, foliage, and terrain assets are audited,
imported, and optimized for large-scale RTS battles in **Aegis Protocol** (Godot 4.8, Forward+).

## 1. Scale, Orientation & Manifest Contract

- **Units:** `1.0 Godot unit = 1.0 real-world meter` (`Y`-up, origin at ground `min_y = 0`).
- **Facing:** Most imported GLBs (vinish.dev, Quaternius, Grab3D) face **`+Z`**. Godot's forward
  axis is **`-Z`**, so `ModelLibrary` and unit prefabs in `scenes/units/` rotate `+Z` models by
  `PI` around Y.
- **Manifest contract:** `assets/models/manifest.json` stores `path`, `size_m` (`[X, Y, Z]` in
  meters), `forward`, and notes. `tests/test_assets.gd` verifies headless that every manifest path
  loads cleanly and its real instantiated AABB is within **20%** of `size_m`.
- **Skinned armature note:** Some FBX-derived GLBs (such as Grab3D's rigged soldier) use a
  centimeter-scaled `Armature` (`scale = 0.01`) paired with meter-scale vertices and compensating
  inverse-bind matrices. Do **not** blindly apply scale to the `Armature` in Blender without
  rescaling bone rest/animation tracks; keep the mesh unparented or preserve the `0.01` skeleton
  scale so `global_rest * bind_pose` evaluates to true meters.

## 2. Automated Auditing & LOD Generation

Run the headless audit tool after adding or modifying any model:

```sh
godot --headless --path . -s res://tools/asset_audit.gd
godot --headless --path . -s res://tools/asset_audit.gd -- --manifest-only
godot --headless --path . -s res://tools/asset_audit.gd -- --json
```

It reports triangle count, mesh count, material count, skeleton bone count, animation clips, real
AABB dimensions in meters, drift against `manifest.json`, and `.import` LOD flags.

### Godot Built-in LODs

Godot 4 automatically generates mesh LOD chains and shadow meshes on glTF/GLB import when these
flags are enabled in `*.glb.import` / `*.gltf.import`:

```ini
meshes/generate_lods=true
meshes/create_shadow_meshes=true
```

Run `python3 tools/ensure_lods.py` (or `--apply`) to enforce both flags across every model import
file, then re-import with `godot --headless --path . --import`. In `tests/test_assets.gd`, every
manifest model is checked for `meshes/generate_lods=true`.

At runtime, tune viewport LOD aggressiveness via `Viewport.mesh_lod_threshold` (default `1.0`;
raising to `2.0–3.0` when zoomed out in RTS view switches 30k-tri vehicles to ~4k-tri LODs early).

## 3. Polygon Budgets & Geometry Reduction

Current asset audit findings across `assets/models/`:

| Category | Current Tri Range | RTS Target (LOD0) | Notes |
|---|---|---|---|
| Tanks / SPGs / IFVs | 10k – 40k | 6k – 15k | Vinish.dev tracked vehicles (`urban_combat_tank` 40.4k, `tank_heavy` 36.5k, `howitzer_sp` 34.7k, `ifv` 34.0k) spend heavy geometry on individual track links, road wheels, and cylinders. |
| Trucks / Light 4x4s | 7.6k – 14k | 4k – 10k | Good baseline; auto-LODs cover zoomed-out view. |
| Infantry (close) | 7.7k – 17.7k | 3k – 12k | Grab3D source soldier was **278,969 tris (13.2 MB)**; Blender Collapse Decimate (`ratio = 0.045`) reduced it to **12,553 tris (2.08 MB)** while keeping its 24-bone rig, `walk`/`run` animations, and 1k PBR maps. |
| Weapon props | 1.2k – 13.4k | 0.5k – 2k | Prefer CC0 `lowpoly_assault_rifle.glb` (1,248 tris) over `rifle_prop.glb` (13,447 tris) for squad weapons. |
| Buildings | 0.3k – 14.3k | 1k – 8k | Very light; `ammo_bunker` (1,043 tris) and `container_hq` (2,087 tris) are ideal RTS budgets. |
| Photogrammetry rocks | 40k – 98k | 2k – 8k | Namaqualand boulders rely heavily on `meshes/generate_lods=true` + `MultiMeshInstance3D`. |

### Reducing Overly Dense Geometry (Wheels, Tracks & High-Poly Sculpts)

When a model exceeds ~20k triangles:
1. **Skinned characters:** Apply Blender's `DECIMATE` modifier (`COLLAPSE`, triangulate enabled)
   directly to the mesh while preserving vertex groups/weights and UVs, then export GLB with JPEG
   textures at quality 85.
2. **Tracked vehicles:** Separate tracks/wheels in Blender, decimate cylindrical road wheels and
   track links (`ratio = 0.25–0.35`), or bake track tread detail into a normal map on a simplified
   belt mesh. This typically cuts 35k-tri tanks down to ~10k–12k tris without changing the RTS
   silhouette.

## 4. MultiMesh Instancing for Massed RTS Units & Props

In an RTS with 100–400 units on screen, individual `Node3D` + `MeshInstance3D` draw calls become
the main CPU bottleneck:

- **Foliage, rocks, and base props (implemented now):** Use `MultiMeshInstance3D` batched by mesh
  variant (see `scripts/gameplay/asset_showcase.gd` and `scripts/gameplay/terrain_view.gd`). Turn
  off shadows (`SHADOW_CASTING_SETTING_OFF`) on small grass/scrub tufts and set
  `visibility_range_end` so distant ground cover culls cheaply.
- **Identical vehicles (recommended next step for 100+ unit battles):** Group distant or identical
  vehicle hulls by role into a single `MultiMeshInstance3D` per role (encoding team tint in
  `INSTANCE_CUSTOM` or `COLOR`). Only spawn full articulated `Node3D` hierarchies (with rotating
  turrets, recoil, and tracks) within close camera range (`< 45 m`).

## 5. Infantry Optimization: Full Skeleton Close + VAT Baking at Distance

Skinned `Skeleton3D` animation scales poorly past ~60–80 simultaneous soldiers on CPU/skinning
buffers, yet infantry squads need 6–8 visible soldiers each. Use a two-tier hybrid pipeline:

1. **Close tier (`< 35 m` from camera, or selected squads):** Full `Skeleton3D` + `AnimationPlayer`
   using rigged GLBs (`grab3d_soldier.glb`, `desert_soldier.glb`, `infantry_soldier.glb`). Supports
   weapon `BoneAttachment3D`, smooth blending, and exact aiming.
2. **Distant tier (`>= 35 m` from camera): Vertex Animation Textures (VAT) + `MultiMeshInstance3D`:**
   - **Offline bake (Blender Python or Godot headless script):** Sample each clip (`Idle`, `Walk`,
     `Run`, `Shoot`, `Death`) at 15–20 fps. For each vertex `v` and frame `f`, write the skinned
     vertex position (or delta from rest pose) into an uncompressed `RGBAF` (16-bit half-float
     `.exr`) texture of dimensions `[vertex_count x total_frames]`, plus a second `RGBA8` texture
     for baked normals if needed. Pack all clips vertically into one atlas and record `[start_frame,
     frame_count, fps]` per clip.
   - **Runtime shader:** Render all distant soldiers of a given mesh in **one** `MultiMeshInstance3D`
     draw call. Store `(clip_start, clip_len, time_offset, team_id)` in `INSTANCE_CUSTOM` per
     instance. In `vertex()`, fetch the current and next frame texels via `texelFetch(vat_pos, ...)`
     and linearly interpolate `VERTEX` on the GPU with zero CPU skinning cost.
   - **Expected gain:** 400–800 animated soldiers drop from ~400 skeletal evaluations + draw calls to
     **1 draw call** and `< 0.2 ms` GPU vertex time.

## 6. Terrain3D Evaluation & MultiMesh Fallback

We evaluated **TokisanGames/Terrain3D v1.1.0-stable** (MIT license, officially listing Godot
4.5–4.8+ support) in an isolated Godot `4.8.stable` test project before touching the repository:

- **Blocker 1 (cold headless import crash):** On a clean checkout (empty `.godot/` cache — the
  exact environment used by CI and `langspan check --mine`), `godot --headless --path . --import`
  aborted with **SIGABRT (exit code -6)** during initial project scan / GDExtension import on macOS.
- **Blocker 2 (headless runtime error):** Instantiating `Terrain3D` headless without an active
  camera logs `ERROR: Terrain3D:_grab_camera: Cannot find clipmap target or active camera`, which
  fails `tools/check.sh`'s strict `ERROR:` log gate.
- **Blocker 3 (repo weight):** Full multi-platform native binaries add ~58.4 MB uncompressed.

**Decision:** Terrain3D is **not** installed. Instead, Aegis Protocol uses a native GDScript
**heightmap `ArrayMesh`/`SurfaceTool` + PBR splat shader + `MultiMeshInstance3D` foliage** pipeline
(demonstrated in `scenes/asset_showcase.tscn` and `scripts/gameplay/asset_showcase.gd`), which
imports cleanly headless in `< 1 s`, adds zero native binary weight, and supports deterministic
height sampling directly from the sim/map seed.

## 7. Showcase & Verification

- **Interactive showcase:** Open `scenes/asset_showcase.tscn` in Godot, or render inspection views:
  ```sh
  godot --path . -s res://tools/render_asset_showcase.gd -- /tmp/asset_shots
  ```
- **Unit prefabs:** Reusable single-unit scenes live in `scenes/units/*.tscn` (already rotated to
  face Godot `-Z` forward).
- **Headless gate test:** `tests/test_assets.gd` runs as part of `tests/run_tests.gd` and
  `langspan check --mine -- tools/check.sh`.
