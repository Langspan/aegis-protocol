## Shared PBR materials, wear/dirt shading, and visibility-range LOD setup for vehicles.
class_name VehicleMaterials
extends RefCounted

const SHADER_PATH := "res://scripts/gameplay/vehicle_pbr.gdshader"
const TEX_DIR := "res://assets/textures/materials/"
const LOD0_END := 42.0
const LOD0_MARGIN := 2.0
const LOD1_BEGIN := 40.0
const LOD1_END := 260.0
const LOD1_MARGIN := 2.0
const INFANTRY_LOD0_END := 28.0
const INFANTRY_LOD1_BEGIN := 26.0
const INFANTRY_LOD1_END := 220.0

## Priority hero vehicles receive 2K weathered armor, grime, rust, rubber & fabric PBR maps.
const HERO_ROLES := {
	"tank_light": true,
	"tank_heavy": true,
	"tank_urban": true,
	"ifv": true,
}

## Accent specs: [albedo, metallic, roughness, specular, clearcoat, emission, energy]
const ACCENT_RECIPES := {
	"Lens": [Color(0.05, 0.14, 0.17), 0.35, 0.06, 0.50, 0.85, Color.BLACK, 0.0],
	"Window": [Color(0.05, 0.08, 0.11), 0.08, 0.36, 0.28, 0.0, Color.BLACK, 0.0],
	"Lamp": [Color(0.92, 0.89, 0.78), 0.15, 0.14, 0.50, 0.0, Color(0.95, 0.88, 0.68), 0.45],
	"Lamp_Red": [Color(0.60, 0.06, 0.05), 0.05, 0.22, 0.50, 0.0, Color(0.75, 0.08, 0.05), 0.35],
	"Bore": [Color(0.03, 0.03, 0.03), 0.0, 0.92, 0.20, 0.0, Color.BLACK, 0.0],
	"Band_Yellow": [Color(0.76, 0.62, 0.14), 0.0, 0.62, 0.35, 0.0, Color.BLACK, 0.0],
	"Charge_Black": [Color(0.07, 0.07, 0.07), 0.0, 0.78, 0.30, 0.0, Color.BLACK, 0.0],
}

static var _shader: Shader
static var _textures: Dictionary[String, Texture2D] = {}
static var _materials: Dictionary[String, Material] = {}
static var _lod_scenes: Dictionary[String, PackedScene] = {}
static var _infantry_lod1_meshes: Dictionary[String, Dictionary] = {}
static var _recipes: Dictionary = {}


## Releases cached shaders, materials, textures, and LOD scenes (for test cleanup).
static func clear_cache() -> void:
	_shader = null
	_textures.clear()
	_materials.clear()
	_lod_scenes.clear()
	_infantry_lod1_meshes.clear()
	_recipes.clear()


## Applies upgraded PBR materials and attaches the decimated LOD1 child when configured.
static func enhance_imported(model: Node3D, role: String, entry: Dictionary) -> void:
	var lod1_path := str(entry.get("lod1", ""))
	if lod1_path == "":
		return
	if str(entry.get("path", "")).begins_with("res://assets/models/infantry/"):
		_attach_infantry_lod1(model, lod1_path)
		return
	apply_to(model, role)
	_set_visibility_range(model, 0.0, LOD0_END, 0.0, LOD0_MARGIN)
	if not ResourceLoader.exists(lod1_path):
		return
	if not _lod_scenes.has(lod1_path):
		_lod_scenes[lod1_path] = load(lod1_path) as PackedScene
	var packed: PackedScene = _lod_scenes[lod1_path]
	if packed == null:
		return
	var lod1 := packed.instantiate() as Node3D
	if lod1 == null:
		return
	lod1.name = "LOD1"
	apply_to(lod1, role)
	_set_visibility_range(lod1, LOD1_BEGIN, LOD1_END, LOD1_MARGIN, LOD1_MARGIN)
	model.add_child(lod1)


## Shares an infantry soldier's Skeleton3D, AnimationPlayer, and material with its decimated LOD1.
static func _attach_infantry_lod1(soldier: Node3D, lod1_path: String) -> void:
	if not ResourceLoader.exists(lod1_path):
		return
	var skels := soldier.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var skel := skels[0] as Skeleton3D
	var lod0_mi: MeshInstance3D = null
	for ch: Node in skel.get_children():
		if ch is MeshInstance3D:
			lod0_mi = ch as MeshInstance3D
			break
	if lod0_mi == null:
		return
	if not _infantry_lod1_meshes.has(lod1_path):
		var packed := load(lod1_path) as PackedScene
		if packed == null:
			return
		var tmp := packed.instantiate()
		var src_mis := tmp.find_children("*", "MeshInstance3D", true, false)
		var info := {}
		if not src_mis.is_empty():
			var smi := src_mis[0] as MeshInstance3D
			info = {"mesh": smi.mesh, "skin": smi.skin}
		tmp.free()
		_infantry_lod1_meshes[lod1_path] = info
	var cached: Dictionary = _infantry_lod1_meshes[lod1_path]
	var lod_mesh := cached.get("mesh") as Mesh
	if lod_mesh == null:
		return
	lod0_mi.visibility_range_begin = 0.0
	lod0_mi.visibility_range_end = INFANTRY_LOD0_END
	lod0_mi.visibility_range_end_margin = LOD0_MARGIN
	lod0_mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	var lod1_mi := MeshInstance3D.new()
	lod1_mi.name = "LOD1"
	lod1_mi.mesh = lod_mesh
	lod1_mi.skin = cached.get("skin") as Skin
	var shared_mat := lod0_mi.get_active_material(0)
	if shared_mat != null:
		lod1_mi.set_surface_override_material(0, shared_mat)
	lod1_mi.visibility_range_begin = INFANTRY_LOD1_BEGIN
	lod1_mi.visibility_range_end = INFANTRY_LOD1_END
	lod1_mi.visibility_range_begin_margin = LOD1_MARGIN
	lod1_mi.visibility_range_end_margin = LOD1_MARGIN
	lod1_mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	skel.add_child(lod1_mi)


## Configures a standalone vehicle prefab scene that already contains LOD0 and LOD1 children.
static func setup_prefab(root: Node3D, role: String) -> void:
	var lod0 := root.get_node_or_null("LOD0") as Node3D
	var lod1 := root.get_node_or_null("LOD1") as Node3D
	if lod0 != null:
		apply_to(lod0, role)
		_set_visibility_range(lod0, 0.0, LOD0_END, 0.0, LOD0_MARGIN)
	if lod1 != null:
		apply_to(lod1, role)
		_set_visibility_range(lod1, LOD1_BEGIN, LOD1_END, LOD1_MARGIN, LOD1_MARGIN)


## Overrides every surface on `root` with shared high-resolution vehicle PBR materials.
static func apply_to(root: Node3D, role: String) -> void:
	var is_hero := HERO_ROLES.has(role)
	for child: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			if src == null:
				continue
			var mat_name := src.resource_name.get_slice(".", 0)
			var upgraded := _get_material(mat_name, is_hero)
			if upgraded != null:
				mi.set_surface_override_material(s, upgraded)


## Applies deterministic per-vehicle instance uniforms so groups never look cloned.
static func apply_variation(root: Node3D, seed_id: int) -> void:
	var vec := variation_for_seed(seed_id)
	for child: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi != null:
			gi.set_instance_shader_parameter("vehicle_var", vec)


## Pure deterministic variation vector from entity id: (paint_shift, wear_delta, dust_mul, uv_off).
static func variation_for_seed(seed_id: int) -> Vector4:
	var h1 := absi((seed_id * 1103515245 + 12345) & 0x7FFFFFFF)
	var h2 := absi((h1 * 1664525 + 1013904223) & 0x7FFFFFFF)
	var h3 := absi((h2 * 22695477 + 1) & 0x7FFFFFFF)
	var h4 := absi((h3 * 69069 + 1) & 0x7FFFFFFF)
	var paint_shift := (float(h1 % 1000) / 500.0) - 1.0
	var wear_delta := (float(h2 % 1000) / 500.0) - 1.0
	var dust_mul := 0.68 + (float(h3 % 1000) / 1000.0) * 0.78
	var uv_off := float(h4 % 1200) / 100.0
	return Vector4(paint_shift, wear_delta, dust_mul, uv_off)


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
		gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED


static func _get_material(mat_name: String, is_hero: bool) -> Material:
	var tier := "2k" if is_hero else "1k"
	var key := "%s:%s" % [tier, mat_name]
	if _materials.has(key):
		return _materials[key]
	var recipes := _pbr_recipes()
	var built: Material = null
	if recipes.has(mat_name):
		built = _build_shader_material(recipes[mat_name] as Dictionary, is_hero)
	elif ACCENT_RECIPES.has(mat_name):
		built = _build_accent_material(ACCENT_RECIPES[mat_name] as Array)
	if built != null:
		_materials[key] = built
	return built


static func _build_shader_material(spec: Dictionary, is_hero: bool) -> ShaderMaterial:
	if _shader == null:
		_shader = load(SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	_bind_family_textures(mat, str(spec["family"]), is_hero)
	var grime_prefix := "mud_dust_2k_" if is_hero else "desert_grime_1k_"
	mat.set_shader_parameter("grime_albedo_tex", _tex(grime_prefix + "albedo.jpg"))
	mat.set_shader_parameter("grime_normal_tex", _tex(grime_prefix + "normal.jpg"))
	mat.set_shader_parameter("grime_roughness_tex", _tex(grime_prefix + "roughness.jpg"))
	for param: String in spec:
		if param != "family":
			mat.set_shader_parameter(param, spec[param])
	return mat


static func _bind_family_textures(mat: ShaderMaterial, family: String, is_hero: bool) -> void:
	if family == "armor":
		var prefix := "armor_weathered_2k_" if is_hero else "dark_steel_1k_"
		mat.set_shader_parameter("albedo_tex", _tex(prefix + "albedo.jpg"))
		mat.set_shader_parameter("normal_tex", _tex(prefix + "normal.jpg"))
		mat.set_shader_parameter("roughness_tex", _tex(prefix + "roughness.jpg"))
		mat.set_shader_parameter("metallic_tex", _tex(prefix + "metallic.jpg"))
	elif family == "steel":
		var prefix := "painted_armor_2k_" if is_hero else "dark_steel_1k_"
		mat.set_shader_parameter("albedo_tex", _tex(prefix + "albedo.jpg"))
		mat.set_shader_parameter("normal_tex", _tex(prefix + "normal.jpg"))
		mat.set_shader_parameter("roughness_tex", _tex(prefix + "roughness.jpg"))
		mat.set_shader_parameter("metallic_tex", _tex(prefix + "metallic.jpg"))
	elif family == "track":
		var prefix := "rust_2k_" if is_hero else "track_iron_1k_"
		mat.set_shader_parameter("albedo_tex", _tex(prefix + "albedo.jpg"))
		mat.set_shader_parameter("normal_tex", _tex(prefix + "normal.jpg"))
		mat.set_shader_parameter("roughness_tex", _tex(prefix + "roughness.jpg"))
		mat.set_shader_parameter("metallic_tex", _tex(prefix + "metallic.jpg"))
	elif family == "rubber":
		var prefix := "rubber_2k_" if is_hero else "rubber_1k_"
		mat.set_shader_parameter("albedo_tex", _tex(prefix + "albedo.jpg"))
		mat.set_shader_parameter("normal_tex", _tex(prefix + "normal.jpg"))
		mat.set_shader_parameter("roughness_tex", _tex(prefix + "roughness.jpg"))
	elif family == "canvas":
		if is_hero:
			mat.set_shader_parameter("albedo_tex", _tex("canvas_2k_albedo.jpg"))
			mat.set_shader_parameter("normal_tex", _tex("canvas_2k_normal.jpg"))
			mat.set_shader_parameter("roughness_tex", _tex("canvas_2k_roughness.jpg"))
		else:
			mat.set_shader_parameter("albedo_tex", _tex("canvas_1k_albedo.jpg"))
			mat.set_shader_parameter("normal_tex", _tex("canvas_1k_normal.jpg"))
			mat.set_shader_parameter("roughness_tex", _tex("canvas_1k_arm.jpg"))


static func _build_accent_material(spec: Array) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = spec[0] as Color
	mat.metallic = float(spec[1])
	mat.roughness = float(spec[2])
	mat.metallic_specular = float(spec[3])
	var cc := float(spec[4])
	if cc > 0.0:
		mat.clearcoat_enabled = true
		mat.clearcoat = cc
	var energy := float(spec[6])
	if energy > 0.0:
		mat.emission_enabled = true
		mat.emission = spec[5] as Color
		mat.emission_energy_multiplier = energy
	return mat


static func _pbr_recipes() -> Dictionary:
	if not _recipes.is_empty():
		return _recipes
	_recipes = {
		"Paint_Tan": _paint(Color(0.55, 0.49, 0.36), Color(0.32, 0.31, 0.28), 0.56, 0.42),
		"Paint_Sand": _paint(Color(0.57, 0.51, 0.38), Color(0.33, 0.32, 0.29), 0.54, 0.40),
		"Paint_Olive": _paint(Color(0.25, 0.29, 0.19), Color(0.34, 0.35, 0.32), 0.62, 0.48),
		"Paint_Green": _paint(Color(0.21, 0.28, 0.19), Color(0.32, 0.34, 0.31), 0.60, 0.48),
		"Paint_Forest": _paint(Color(0.19, 0.26, 0.18), Color(0.31, 0.33, 0.30), 0.62, 0.48),
		"Paint_GreyGreen": _paint(Color(0.26, 0.30, 0.24), Color(0.35, 0.36, 0.34), 0.62, 0.46),
		"Paint_Drab": _paint(Color(0.32, 0.31, 0.22), Color(0.36, 0.35, 0.31), 0.58, 0.46),
		"Paint_Grey": _paint(Color(0.32, 0.34, 0.35), Color(0.42, 0.43, 0.44), 0.58, 0.46),
		"Paint_Yellow": _paint(Color(0.68, 0.50, 0.14), Color(0.32, 0.31, 0.28), 0.62, 0.44),
		"Paint_Block": _paint(Color(0.24, 0.27, 0.22), Color(0.38, 0.39, 0.36), 0.64, 0.48),
		"Radar": _paint(Color(0.44, 0.45, 0.43), Color(0.30, 0.31, 0.30), 0.30, 0.15, 0.20),
		"Jerrycan": _paint(Color(0.27, 0.30, 0.20), Color(0.34, 0.34, 0.32), 0.48, 0.30, 0.16),
		"Rocket_White": _paint(Color(0.75, 0.74, 0.71), Color(0.48, 0.48, 0.47), 0.22, 0.12, 0.10),
		"Shell_Olive": _paint(Color(0.24, 0.28, 0.18), Color(0.32, 0.33, 0.30), 0.32, 0.20, 0.20),
		"Steel_Dark": _metal("steel", Color(0.18, 0.19, 0.20), Color(0.42, 0.43, 0.44), 0.76, 0.36),
		"Gun_Metal": _metal("steel", Color(0.20, 0.21, 0.23), Color(0.48, 0.50, 0.52), 0.86, 0.26),
		"Rocket_Dark":
		_metal("steel", Color(0.20, 0.21, 0.23), Color(0.40, 0.41, 0.42), 0.58, 0.40),
		"Brass": _metal("steel", Color(0.68, 0.54, 0.24), Color(0.80, 0.68, 0.36), 0.90, 0.22),
		"Copper_Band":
		_metal("steel", Color(0.74, 0.36, 0.22), Color(0.84, 0.50, 0.34), 0.86, 0.26),
		"Track": _metal("track", Color(0.20, 0.19, 0.17), Color(0.44, 0.42, 0.39), 0.66, 0.46),
		"Rubber":
		{
			"family": "rubber",
			"base_color": Color(0.08, 0.085, 0.09),
			"edge_color": Color(0.16, 0.16, 0.16),
			"uv_scale": 1.65,
			"normal_strength": 0.95,
			"roughness_min": 0.78,
			"roughness_max": 0.96,
			"metallic_base": 0.0,
			"metallic_tex_weight": 0.0,
			"tex_albedo_mix": 0.32,
			"detail_contrast": 0.34,
			"edge_wear_strength": 0.08,
			"dirt_height": 0.18,
			"dirt_strength": 0.22,
			"top_dust_strength": 0.03,
		},
		"Canvas": _canvas(Color(0.45, 0.41, 0.31), Color(0.54, 0.49, 0.38)),
		"Canvas_Tan": _canvas(Color(0.52, 0.46, 0.34), Color(0.58, 0.52, 0.40)),
	}
	return _recipes


static func _paint(
	base: Color, edge: Color, wear: float, dirt: float, metallic := 0.06
) -> Dictionary:
	return {
		"family": "armor",
		"base_color": base,
		"edge_color": edge,
		"uv_scale": 0.68,
		"normal_strength": 0.95,
		"roughness_min": 0.58,
		"roughness_max": 0.92,
		"metallic_base": metallic,
		"metallic_tex_weight": 0.14,
		"tex_albedo_mix": 0.32,
		"detail_contrast": 0.50,
		"edge_wear_strength": wear,
		"dirt_height": 0.38,
		"dirt_strength": dirt,
		"top_dust_strength": 0.16,
	}


static func _metal(
	family: String, base: Color, edge: Color, metallic: float, r_min: float
) -> Dictionary:
	return {
		"family": family,
		"base_color": base,
		"edge_color": edge,
		"uv_scale": 1.15 if family == "steel" else 1.35,
		"normal_strength": 0.90,
		"roughness_min": r_min,
		"roughness_max": r_min + 0.30,
		"metallic_base": metallic,
		"metallic_tex_weight": 0.40,
		"tex_albedo_mix": 0.44,
		"detail_contrast": 0.40,
		"edge_wear_strength": 0.46,
		"dirt_height": 0.32,
		"dirt_strength": 0.34,
		"top_dust_strength": 0.08,
	}


static func _canvas(base: Color, edge: Color) -> Dictionary:
	return {
		"family": "canvas",
		"base_color": base,
		"edge_color": edge,
		"uv_scale": 1.40,
		"normal_strength": 0.90,
		"roughness_min": 0.84,
		"roughness_max": 0.97,
		"metallic_base": 0.0,
		"metallic_tex_weight": 0.0,
		"tex_albedo_mix": 0.55,
		"detail_contrast": 0.30,
		"edge_wear_strength": 0.06,
		"dirt_height": 0.34,
		"dirt_strength": 0.32,
		"top_dust_strength": 0.16,
	}


static func _tex(file_name: String) -> Texture2D:
	if not _textures.has(file_name):
		var path := TEX_DIR + file_name
		if ResourceLoader.exists(path):
			_textures[file_name] = load(path) as Texture2D
	return _textures.get(file_name, null)
