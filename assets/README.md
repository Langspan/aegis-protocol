# Aegis Protocol Assets

All game art, 3D models, PBR textures, skies, audio, and license records live under `assets/`.
Because this repository is **public**, every file here must be **CC0 1.0** or **CC-BY** with its
source page, author, license, and modifications recorded in `assets/CREDITS.txt` and the license
text stored in `assets/licenses/`.

## Folder layout

```text
assets/
├── CREDITS.txt                # Per-file attribution, source URLs, licenses, modifications
├── README.md                  # This guide
├── licenses/                  # Full license legal code & per-source license statements
├── models/
│   ├── manifest.json          # Role -> path, size_m, forward axis, notes (read by ModelLibrary)
│   ├── aircraft/              # Fixed-wing jets, helicopters, UAVs
│   ├── buildings/             # Newly acquired building models (ammo bunker, container HQ, tents)
│   ├── structures/            # Existing base structures (both buildings/ and structures/ are valid)
│   ├── infantry/              # Rigged soldiers (Idle/Walk/Run)
│   ├── vehicles/              # Tanks, APCs, IFVs, trucks, artillery, AA vehicles
│   └── props/                 # Weapons, fortifications, rocks, foliage clumps
├── textures/
│   ├── sky/                   # 2k Radiance HDRI sky domes (Poly Haven, CC0)
│   ├── terrain/               # 1k–2k PBR ground sets (albedo, OpenGL normal, roughness)
│   └── materials/             # 1k PBR surface materials (metal, concrete, rust, corrugated steel)
└── sounds/                    # CC0 SFX (.ogg / .wav)
```

> **Note on `structures/` vs `buildings/`:** Early base structures were imported under
> `assets/models/structures/` and are referenced by `manifest.json` and active view code. New
> building models go into `assets/models/buildings/`. Both folders are valid; do not move existing
> files out of `structures/` without updating every manifest and scene reference.

## Adding a new asset

1. **Verify the license first:** CC0 1.0 or CC-BY (3.0 / 4.0) verified directly on the source page
   or embedded glTF metadata. Skip anything non-commercial, unclear, or behind a login wall.
2. **Prefer compact formats:** Self-contained `.glb` over loose `.gltf + .bin`; 1k JPEG PBR maps
   (OpenGL `+Y` normals) re-encoded cleanly to keep repo size low.
3. **Normalize scale & inspect:** Import via `godot --headless --path . --import`, then run:
   ```sh
   godot --headless --path . -s res://tools/asset_audit.gd
   python3 tools/ensure_lods.py --apply
   ```
4. **Register in `manifest.json` & `CREDITS.txt`:** Record exact Godot-measured `size_m` (enforced
   within 20% by `tests/test_assets.gd`) and append a per-file credit block in `CREDITS.txt`.
5. **Visual check:** Preview models in `scenes/asset_showcase.tscn` or with
   `tools/render_asset_showcase.gd` / `tools/model_sheet.gd`.

For RTS optimization guidelines (LODs, MultiMesh instancing, infantry VAT baking, geometry
budgets, and Terrain3D notes), see `docs/ASSETS.md`.

## Vehicle upgrade, LOD & MultiMesh pipeline

All 21 vehicle models in `assets/models/vehicles/` have been upgraded without modifying the
original CC BY 4.0 source GLBs:

- **Blender headless pipeline (`tools/blender/upgrade_vehicles.py`):** bakes linear geometric
  ambient occlusion (`R`), welded convex edge-wear (`G`), and normalized hull height (`B`) into
  `COLOR_0`, normalizes ground origin (`min y = 0`) and PBR fallbacks, and writes:
  - `assets/models/vehicles/<role>_hq.glb` (LOD0 — full silhouette + baked vertex channels)
  - `assets/models/vehicles/<role>_lod1.glb` (LOD1 — ~35–53% tris; dense `Rubber` wheels and
    `Track` links reduced to 20–24% while hull/turret/barrel silhouettes stay sharp at 56–75%)
  - `assets/models/vehicles/prefabs/<role>.tscn` (ready-to-place Godot prefab with LOD0/LOD1)
- **Shared PBR materials (`scripts/gameplay/vehicle_materials.gd` + `vehicle_pbr.gdshader`):**
  all vehicles share one lean CC0 texture pool in `assets/textures/materials/` (2K `Metal046B`
  only for hero tanks `tank_light`, `tank_heavy`, `tank_urban`; 1K maps for everything else)
  using object-space triplanar projection, baked AO crevices, screen-space edge chipping, and
  height/normal desert grime.
- **Import rules:** never end a glTF node name with `_vehicle` (Godot's importer turns it into
  a gravity-affected `VehicleBody3D`!). Keep `meshes/generate_lods=true` in `.import` files and
  verify every vehicle role with `tests/test_vehicle_models.gd` and `scenes/vehicle_showcase.tscn`.
- **LOD & MultiMesh suitability by vehicle class:**
  - **Explicit visibility-range LODs:** LOD0 renders `0–42 m` (cinematic + default RTS zoom),
    LOD1 renders `40–260 m` (zoomed-out RTS + distant battlefield) with `2 m` hysteresis.
  - **High MultiMesh suitability** (shared cached `ShaderMaterial`s, rigid single-mesh hulls):
    `tank_light`, `tank_heavy`, `tank_urban`, `ifv`, `apc_wheeled`, `apc_tracked`, `recon`,
    `light_utility`, `fuel_tanker`, `harvester`, `cargo_truck` — ideal for batching 30+ units
    at distant zoom via `MultiMeshInstance3D` (especially using `<role>_lod1.glb`).
  - **Low MultiMesh need** (1–4 per match): `mcv`, `command_vehicle`, `howitzer_sp`,
    `rocket_artillery`, `aa_vehicle`, `aa_vehicle_us`, `ballistic_launcher`, towed guns (`aa_gun`,
    `howitzer`, `sam_launcher`) — normal `Node3D` instances with LOD0/LOD1 are plenty, and once
    turret/barrel animation is added these benefit from separate turret child nodes anyway.

