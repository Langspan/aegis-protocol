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
