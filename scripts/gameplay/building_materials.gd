## Shared industrial PBR materials, thin team trim, status lighting surfaces, and LOD1
## setup for Aegis Protocol buildings using CC0 concrete, corrugated, painted metal, and rust maps.
class_name BuildingMaterials
extends RefCounted

const SHADER_PATH := "res://scripts/gameplay/building_pbr.gdshader"
const TEX_DIR := "res://assets/textures/materials/"
const TERRAIN_TEX_DIR := "res://assets/textures/terrain/"

const LOD0_END := 30.0
const LOD1_BEGIN := 30.0
const LOD1_END := 280.0
const LOD_FADE_HALF := 1.5

## Emissive/glass/hazard accent specs:
## [albedo, metallic, roughness, specular, emission, powered_energy, producing_energy]
const LIGHT_RECIPES := {
	"Light_Work": [Color(0.92, 0.88, 0.76), 0.08, 0.22, 0.45, Color(0.98, 0.90, 0.70), 0.90, 1.45],
	"Light_Bay": [Color(0.92, 0.76, 0.38), 0.06, 0.24, 0.42, Color(0.98, 0.72, 0.24), 0.25, 1.65],
	"Light_Window":
	[Color(0.08, 0.11, 0.14), 0.08, 0.22, 0.50, Color(0.84, 0.76, 0.54), 0.45, 0.72],
	"Light_Beacon":
	[Color(0.72, 0.12, 0.10), 0.04, 0.24, 0.46, Color(0.96, 0.18, 0.12), 1.15, 1.75],
	"Light_Active":
	[Color(0.82, 0.66, 0.26), 0.06, 0.22, 0.45, Color(0.92, 0.72, 0.26), 0.16, 1.30],
	"Flare_Flame": [Color(1.0, 0.56, 0.14), 0.0, 0.40, 0.0, Color(1.0, 0.52, 0.10), 3.10, 3.90],
}

const STATIC_ACCENTS := {
	"Window_Dark": [Color(0.05, 0.08, 0.11), 0.08, 0.24, 0.42],
	"Bore_Dark": [Color(0.025, 0.028, 0.03), 0.0, 0.95, 0.18],
	"Sign_Hazard": [Color(0.66, 0.50, 0.14), 0.0, 0.68, 0.30],
	"Sign_White": [Color(0.78, 0.76, 0.70), 0.0, 0.68, 0.30],
	"Sign_Red": [Color(0.60, 0.16, 0.13), 0.0, 0.66, 0.30],
	"Insulator_Ceramic": [Color(0.62, 0.58, 0.52), 0.0, 0.26, 0.54],
}

const FAMILY_TEXTURES := {
	"concrete": [TEX_DIR, "weathered_concrete_", "roughness.jpg", ""],
	"corrugated": [TEX_DIR, "corrugated_steel_", "roughness.jpg", "metalness.jpg"],
	"painted": [TEX_DIR, "dark_steel_1k_", "roughness.jpg", ""],
	"rust": [TEX_DIR, "rust_metal_", "roughness.jpg", "metalness.jpg"],
	"steel": [TEX_DIR, "dark_steel_1k_", "roughness.jpg", "metallic.jpg"],
	"grate": [TEX_DIR, "track_iron_1k_", "roughness.jpg", "metallic.jpg"],
	"asphalt": [TERRAIN_TEX_DIR, "runway_asphalt_", "roughness.jpg", ""],
	"canvas": [TEX_DIR, "canvas_1k_", "arm.jpg", ""],
}
const FAM_KEYS: Array[String] = [
	"uv_scale",
	"normal_strength",
	"roughness_min",
	"roughness_max",
	"metallic_base",
	"metallic_tex_weight",
	"tex_albedo_mix",
	"edge_wear_strength",
	"panel_scale",
	"panel_strength",
	"streak_strength",
]

static var _shader: Shader
static var _textures: Dictionary[String, Texture2D] = {}
static var _materials: Dictionary[String, Material] = {}
static var _team_trim_mats: Array[ShaderMaterial] = []
static var _lod_scenes: Dictionary[String, PackedScene] = {}
static var _recipes: Dictionary = {}


## Releases cached shaders, materials, textures, and LOD scenes (for test cleanup).
static func clear_cache() -> void:
	_shader = null
	_textures.clear()
	_materials.clear()
	_team_trim_mats.clear()
	_lod_scenes.clear()
	_recipes.clear()


## True when a building manifest entry declares building PBR material pipeline.
static func uses_building_pbr(entry: Dictionary) -> bool:
	return bool(entry.get("building_pbr", false))


## Applies industrial building PBR materials and attaches decimated LOD1 with fade.
static func enhance_imported(model: Node3D, role: String, entry: Dictionary) -> void:
	apply_to(model, role, -1)
	var lod1_path := str(entry.get("lod1", ""))
	if lod1_path == "" or not ResourceLoader.exists(lod1_path):
		return
	# WHY: keep full-opacity LOD0/LOD1 overlap so custom PBR shaders never hit a 30 m fade hole.
	var margin := 2.0
	_set_visibility_range(model, 0.0, LOD0_END + margin + 1.0, 0.0, margin)
	if not _lod_scenes.has(lod1_path):
		_lod_scenes[lod1_path] = load(lod1_path) as PackedScene
	var packed: PackedScene = _lod_scenes[lod1_path]
	if packed == null:
		return
	var lod1 := packed.instantiate() as Node3D
	if lod1 == null:
		return
	lod1.name = "LOD1"
	apply_to(lod1, role, -1)
	_set_visibility_range(lod1, LOD1_BEGIN - margin - 1.0, LOD1_END, margin, 20.0)
	model.add_child(lod1)


## Overrides matching building material slots on `root` (and its LOD1 child) with PBR shaders.
static func apply_to(root: Node3D, _role: String, owner_id: int = -1) -> bool:
	var matched := false
	for child: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			if src == null:
				continue
			var mat_name := src.resource_name.get_slice(".", 0)
			var upgraded := _get_material(mat_name, owner_id)
			if upgraded != null:
				mi.set_surface_override_material(s, upgraded)
				matched = true
	return matched


## Returns a cached powered/unpowered/producing material variant for a light surface slot.
static func status_light_material(
	mat_name: String, powered: bool, producing: bool
) -> StandardMaterial3D:
	if not LIGHT_RECIPES.has(mat_name):
		return null
	var state := "off" if not powered else ("prod" if producing else "on")
	var key := "light:%s:%s" % [mat_name, state]
	if _materials.has(key):
		return _materials[key] as StandardMaterial3D
	var spec: Array = LIGHT_RECIPES[mat_name]
	var mat := StandardMaterial3D.new()
	if not powered:
		var base_col := (spec[0] as Color).darkened(0.72)
		mat.albedo_color = base_col
		mat.metallic = float(spec[1])
		mat.roughness = minf(float(spec[2]) + 0.25, 0.88)
		mat.metallic_specular = float(spec[3]) * 0.5
		mat.emission_enabled = false
	else:
		mat.albedo_color = spec[0] as Color
		mat.metallic = float(spec[1])
		mat.roughness = float(spec[2])
		mat.metallic_specular = float(spec[3])
		mat.emission_enabled = true
		mat.emission = spec[4] as Color
		mat.emission_energy_multiplier = float(spec[6]) if producing else float(spec[5])
	_materials[key] = mat
	return mat


## Syncs thin team-trim shaders with the current Presentation blend t.
static func sync_presentation() -> void:
	var strength := _team_color_strength()
	for mat: ShaderMaterial in _team_trim_mats:
		mat.set_shader_parameter("team_blend_t", strength)


## True if `mat_name` is a known BuildingMaterials PBR or light/accent surface name.
static func has_recipe(mat_name: String) -> bool:
	return (
		_pbr_recipes().has(mat_name)
		or LIGHT_RECIPES.has(mat_name)
		or STATIC_ACCENTS.has(mat_name)
		or mat_name == "Team_Trim"
		or mat_name == "Team_Roof_Stripe"
	)


static func _set_visibility_range(
	root: Node3D, begin_dist: float, end_dist: float, begin_margin: float, end_margin: float
) -> void:
	for child: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi == null:
			continue
		gi.visibility_range_begin = begin_dist
		gi.visibility_range_end = end_dist
		gi.visibility_range_begin_margin = begin_margin
		gi.visibility_range_end_margin = end_margin
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF


static func _get_material(mat_name: String, owner_id: int) -> Material:
	if mat_name == "Team_Trim" or mat_name == "Team_Roof_Stripe":
		return _team_trim_material(mat_name, owner_id)
	if LIGHT_RECIPES.has(mat_name):
		return status_light_material(mat_name, true, false)
	if STATIC_ACCENTS.has(mat_name):
		var skey := "accent:" + mat_name
		if not _materials.has(skey):
			_materials[skey] = _build_static_accent(STATIC_ACCENTS[mat_name] as Array)
		return _materials[skey]
	var recipes := _pbr_recipes()
	if not recipes.has(mat_name):
		return null
	var key := "bldg:" + mat_name
	if not _materials.has(key):
		_materials[key] = _build_shader_material(recipes[mat_name] as Dictionary)
	return _materials[key]


static func _team_trim_material(mat_name: String, owner_id: int) -> ShaderMaterial:
	var oid := owner_id if owner_id >= 0 else 0
	var key := "trim:%s:%d" % [mat_name, oid]
	if _materials.has(key):
		return _materials[key] as ShaderMaterial
	var spec := _surface(
		"painted",
		Color(0.50, 0.50, 0.50),
		Color(0.38, 0.38, 0.36),
		_fam([0.65, 0.75, 0.58, 0.86, 0.0, 0.0, 0.22, 0.24, 0.0, 0.0, 0.18])
	)
	spec["dirt_height"] = 0.16
	spec["dirt_strength"] = 0.18
	spec["top_dust_strength"] = 0.10
	spec["crevice_grime_strength"] = 0.34
	spec["ao_darkening"] = 0.32
	var mat := _build_shader_material(spec)
	mat.set_shader_parameter("team_trim_mode", 1.0)
	mat.set_shader_parameter("team_color", _team_color(oid))
	mat.set_shader_parameter("team_blend_t", _team_color_strength())
	_materials[key] = mat
	_team_trim_mats.append(mat)
	return mat


static func _team_color_strength() -> float:
	if not ResourceLoader.exists("res://scripts/gameplay/presentation.gd"):
		return 1.0
	var pres := load("res://scripts/gameplay/presentation.gd") as GDScript
	if pres != null:
		return float(pres.call("team_color_strength"))
	return 1.0


static func _team_color(owner_id: int) -> Color:
	if owner_id == 0:
		return Color(0.16, 0.38, 0.76)
	if owner_id == 1:
		return Color(0.76, 0.17, 0.15)
	var c := WorldSpace.player_color(owner_id)
	return Color.from_hsv(c.h, clampf(c.s * 0.96, 0.0, 1.0), clampf(c.v * 0.84, 0.0, 1.0))


static func _build_static_accent(spec: Array) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = spec[0] as Color
	mat.metallic = float(spec[1])
	mat.roughness = float(spec[2])
	mat.metallic_specular = float(spec[3])
	return mat


static func _build_shader_material(spec: Dictionary) -> ShaderMaterial:
	if _shader == null:
		_shader = load(SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	_bind_family_textures(mat, str(spec["family"]))
	mat.set_shader_parameter("grime_albedo_tex", _tex(TEX_DIR, "desert_grime_1k_albedo.jpg"))
	mat.set_shader_parameter("grime_normal_tex", _tex(TEX_DIR, "desert_grime_1k_normal.jpg"))
	mat.set_shader_parameter("grime_roughness_tex", _tex(TEX_DIR, "desert_grime_1k_roughness.jpg"))
	mat.set_shader_parameter("team_trim_mode", 0.0)
	for param: String in spec:
		if param != "family":
			mat.set_shader_parameter(param, spec[param])
	return mat


static func _bind_family_textures(mat: ShaderMaterial, family: String) -> void:
	var cfg: Array = FAMILY_TEXTURES.get(family, [])
	if cfg.is_empty():
		return
	var dir_p := str(cfg[0])
	var prefix := str(cfg[1])
	mat.set_shader_parameter("albedo_tex", _tex(dir_p, prefix + "albedo.jpg"))
	mat.set_shader_parameter("normal_tex", _tex(dir_p, prefix + "normal.jpg"))
	var rgh_suf := str(cfg[2])
	mat.set_shader_parameter("roughness_tex", _tex(dir_p, prefix + rgh_suf))
	mat.set_shader_parameter("roughness_use_g", 1.0 if rgh_suf.contains("arm") else 0.0)
	var met_suf := str(cfg[3])
	if met_suf != "":
		mat.set_shader_parameter("metallic_tex", _tex(dir_p, prefix + met_suf))


static func _pbr_recipes() -> Dictionary:
	if not _recipes.is_empty():
		return _recipes
	var concrete_cfg := _fam([0.55, 1.25, 0.76, 0.97, 0.0, 0.0, 0.55, 0.36, 0.0, 0.0, 0.36])
	concrete_cfg["dirt_strength"] = 0.48
	concrete_cfg["top_dust_strength"] = 0.28
	var corr_cfg := _fam([0.58, 1.45, 0.56, 0.90, 0.04, 0.08, 0.42, 0.52, 0.32, 0.28, 0.34])
	var paint_cfg := _fam([0.62, 0.95, 0.60, 0.88, 0.0, 0.0, 0.24, 0.48, 0.48, 0.30, 0.26])
	var rust_cfg := _fam([0.65, 1.35, 0.58, 0.96, 0.38, 0.45, 0.62, 0.72, 0.0, 0.0, 0.42])
	var grate_cfg := _fam([1.25, 1.10, 0.46, 0.84, 0.64, 0.35, 0.42, 0.42, 0.0, 0.0, 0.26])
	var asphalt_cfg := _fam([0.24, 1.10, 0.80, 0.98, 0.0, 0.0, 0.60, 0.18, 0.22, 0.24, 0.26])
	var road_cfg := _fam([0.34, 1.25, 0.78, 0.96, 0.0, 0.0, 0.68, 0.20, 0.0, 0.0, 0.18])
	road_cfg["top_dust_strength"] = 0.14
	var canvas_cfg := _fam([1.20, 1.10, 0.84, 0.98, 0.0, 0.0, 0.52, 0.08, 0.0, 0.0, 0.26])
	_recipes = {
		"Concrete_Base": _conc(Color(0.56, 0.53, 0.48), 0.36, 0.42, 0.45, concrete_cfg),
		"Concrete_Slab": _conc(Color(0.50, 0.48, 0.44), 0.30, 0.35, 0.38, concrete_cfg),
		"Concrete_Blast": _conc(Color(0.60, 0.55, 0.46), 0.42, 0.55, 0.52, concrete_cfg),
		"Concrete_Dark": _conc(Color(0.38, 0.38, 0.36), 0.40, 0.48, 0.48, concrete_cfg),
		"Concrete_Curb": _conc(Color(0.62, 0.59, 0.53), 0.48, 0.0, 0.0, concrete_cfg),
		"Corrugated_Tan": _wear("corrugated", Color(0.58, 0.52, 0.40), 0.52, corr_cfg),
		"Corrugated_Grey": _wear("corrugated", Color(0.42, 0.44, 0.45), 0.56, corr_cfg),
		"Corrugated_Olive": _wear("corrugated", Color(0.30, 0.34, 0.25), 0.52, corr_cfg),
		"Corrugated_Roof": _wear("corrugated", Color(0.36, 0.38, 0.39), 0.62, corr_cfg),
		"Corrugated_Dark": _wear("corrugated", Color(0.24, 0.26, 0.27), 0.58, corr_cfg),
		"Metal_Tan": _wear("painted", Color(0.58, 0.52, 0.39), 0.44, paint_cfg),
		"Metal_Drab": _wear("painted", Color(0.34, 0.34, 0.26), 0.48, paint_cfg),
		"Metal_Olive": _wear("painted", Color(0.27, 0.32, 0.22), 0.48, paint_cfg),
		"Metal_Grey": _wear("painted", Color(0.40, 0.42, 0.43), 0.52, paint_cfg),
		"Metal_White": _wear("painted", Color(0.72, 0.70, 0.65), 0.36, paint_cfg),
		"Metal_Yellow": _wear("painted", Color(0.58, 0.44, 0.14), 0.56, paint_cfg),
		"Metal_Tank": _wear("painted", Color(0.46, 0.47, 0.44), 0.50, paint_cfg),
		"Metal_BlueGrey": _wear("painted", Color(0.32, 0.37, 0.40), 0.48, paint_cfg),
		"Metal_Red": _wear("painted", Color(0.58, 0.18, 0.14), 0.46, paint_cfg),
		"Rust_Pipe": _wear("rust", Color(0.42, 0.32, 0.24), 0.72, rust_cfg),
		"Rust_Stack": _wear("rust", Color(0.34, 0.27, 0.22), 0.68, rust_cfg),
		"Rust_Heavy": _wear("rust", Color(0.46, 0.29, 0.18), 0.78, rust_cfg),
		"Steel_Dark": _steel(Color(0.18, 0.19, 0.21), 0.76, 0.34),
		"Steel_Galv": _steel(Color(0.44, 0.46, 0.47), 0.68, 0.38),
		"Steel_Gun": _steel(Color(0.22, 0.23, 0.25), 0.84, 0.28),
		"Grate_Dark":
		_surface("grate", Color(0.20, 0.19, 0.18), Color(0.42, 0.40, 0.38), grate_cfg),
		"Asphalt_Pad":
		_surface("asphalt", Color(0.36, 0.36, 0.35), Color(0.46, 0.45, 0.42), asphalt_cfg),
		"Asphalt_Road":
		_surface("asphalt", Color(0.22, 0.22, 0.23), Color(0.34, 0.33, 0.31), road_cfg),
		"Sandbag_Canvas":
		_surface("canvas", Color(0.58, 0.52, 0.40), Color(0.68, 0.62, 0.50), canvas_cfg),
	}
	return _recipes


static func _fam(vals: Array[float]) -> Dictionary:
	var out := {}
	for i: int in FAM_KEYS.size():
		out[FAM_KEYS[i]] = vals[i]
	return out


static func _surface(family: String, base: Color, edge: Color, extra: Dictionary) -> Dictionary:
	var out := {"family": family, "base_color": base, "edge_color": edge, "uv_scale": 0.55}
	for k: String in extra:
		out[k] = extra[k]
	return out


static func _conc(
	base: Color, uv_s: float, panel_s: float, panel_str: float, cfg: Dictionary
) -> Dictionary:
	var d := _surface("concrete", base, base.lightened(0.16), cfg)
	d["uv_scale"] = uv_s
	d["panel_scale"] = panel_s
	d["panel_strength"] = panel_str
	return d


static func _wear(family: String, base: Color, wear: float, cfg: Dictionary) -> Dictionary:
	var edge := Color(0.36, 0.35, 0.34) if family == "rust" else Color(0.44, 0.43, 0.41)
	var d := _surface(family, base, edge, cfg)
	d["edge_wear_strength"] = wear
	return d


static func _steel(base: Color, metallic: float, r_min: float) -> Dictionary:
	return _surface(
		"steel",
		base,
		Color(0.50, 0.51, 0.52),
		{
			"uv_scale": 0.90,
			"roughness_min": r_min,
			"roughness_max": r_min + 0.34,
			"metallic_base": metallic,
			"metallic_tex_weight": 0.38,
			"edge_wear_strength": 0.52,
		}
	)


static func _tex(dir_path: String, file_name: String) -> Texture2D:
	var full := dir_path + file_name
	if not _textures.has(full):
		if ResourceLoader.exists(full):
			_textures[full] = load(full) as Texture2D
	return _textures.get(full, null)
