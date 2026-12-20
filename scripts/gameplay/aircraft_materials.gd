## Shared matte military aircraft PBR materials (vehicle_pbr pipeline with panel lines and
## weathering for helicopters) and single-surface helicopter LOD1 + shadow proxies.
class_name AircraftMaterials
extends RefCounted

const HELI_LOD1_BY_ROLE := {
	"attack_helicopter": "res://assets/models/aircraft/attack_helicopter_lod1.glb",
	"transport_helicopter": "res://assets/models/aircraft/utility_helicopter_lod1.glb",
	"transport_heli_ru": "res://assets/models/aircraft/transport_heli_ru_lod1.glb",
	"loitering_munition": "res://assets/models/aircraft/geran2_lod1.glb",
	"attack_drone": "res://assets/models/aircraft/mq9_reaper_lod1.glb",
}
const HELI_ROLES := {
	"attack_helicopter": true,
	"transport_helicopter": true,
	"transport_heli_ru": true,
}

static var _air_mats: Dictionary[String, Material] = {}
static var _team_pbr_mats: Array[ShaderMaterial] = []
static var _air_lod1_mat: StandardMaterial3D
static var _pbr_shader: Shader
static var _tex_cache: Dictionary[String, Texture2D] = {}


static func clear_cache() -> void:
	_air_mats.clear()
	_team_pbr_mats.clear()
	_air_lod1_mat = null
	_pbr_shader = null
	_tex_cache.clear()


static func lod1_path_for(role: String) -> String:
	return str(HELI_LOD1_BY_ROLE.get(role, ""))


## Updates cached helicopter vehicle_pbr materials from the current Presentation blend t.
static func sync_presentation() -> void:
	var strength := Presentation.team_color_strength()
	for mat: ShaderMaterial in _team_pbr_mats:
		mat.set_shader_parameter("team_blend_t", strength)


## Applies cached PBR paint overrides and attaches compact helicopter LOD1 when available.
static func tune_and_attach_lod1(
	model: Node3D, role: String, scenes: Dictionary[String, PackedScene]
) -> void:
	_tune_materials(model, role, -1)
	_attach_lod1(model, role, scenes)


## Re-applies team-aware vehicle_pbr materials on helicopters without breaking sharing.
static func apply_team(model: Node3D, role: String, owner_id: int) -> bool:
	if not HELI_ROLES.has(role):
		return false
	_tune_materials(model, role, owner_id)
	return true


static func _attach_lod1(
	model: Node3D, role: String, scenes: Dictionary[String, PackedScene]
) -> void:
	var lod1_path := lod1_path_for(role)
	if lod1_path == "" or not ResourceLoader.exists(lod1_path):
		return
	if not scenes.has(lod1_path):
		scenes[lod1_path] = load(lod1_path) as PackedScene
	var packed: PackedScene = scenes[lod1_path]
	if packed == null:
		return
	var lod0_end := VehicleLod1Materials.LOD0_END + VehicleLod1Materials.LOD_FADE_HALF
	var fade_span := VehicleLod1Materials.LOD_FADE_HALF * 2.0
	for child: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		if mi.name == "Tail_Rotor" or mi.name == "TailRotor":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		if (
			mi.name == "Main_Rotor"
			or mi.name == "MainRotor"
			or mi.name == "PusherProp"
			or mi.name == "Prop"
		):
			continue
		mi.visibility_range_begin = 0.0
		mi.visibility_range_end = lod0_end
		mi.visibility_range_begin_margin = 0.0
		mi.visibility_range_end_margin = fade_span
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	var lod1 := packed.instantiate() as Node3D
	if lod1 == null:
		return
	lod1.name = "LOD1"
	var lod1_mat := _lod1_material()
	var lod1_begin := VehicleLod1Materials.LOD1_BEGIN - VehicleLod1Materials.LOD_FADE_HALF
	for child: Node in lod1.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		mi.visibility_range_begin = lod1_begin
		mi.visibility_range_end = VehicleLod1Materials.LOD1_END
		mi.visibility_range_begin_margin = fade_span
		mi.visibility_range_end_margin = 16.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		if mi.name.begins_with("ShadowProxy"):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		else:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.set_surface_override_material(0, lod1_mat)
	model.add_child(lod1)


static func _lod1_material() -> StandardMaterial3D:
	if _air_lod1_mat == null:
		_air_lod1_mat = StandardMaterial3D.new()
		_air_lod1_mat.vertex_color_use_as_albedo = true
		_air_lod1_mat.albedo_color = Color(0.95, 0.97, 0.93)
		_air_lod1_mat.roughness = 0.80
		_air_lod1_mat.metallic = 0.14
		_air_lod1_mat.metallic_specular = 0.28
	return _air_lod1_mat


static func _tune_materials(model: Node3D, role: String, owner_id: int) -> void:
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		if mi.name == "MainRotorDisc" or mi.name == "TailRotorDisc":
			continue
		if mi.name.begins_with("ShadowProxy") or _is_inside_lod1(mi):
			continue
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s) as StandardMaterial3D
			if src == null:
				continue
			var tuned := _tuned_mat(src, role, owner_id)
			if tuned != null:
				mi.set_surface_override_material(s, tuned)


static func _tuned_mat(src: StandardMaterial3D, role: String, owner_id: int) -> Material:
	var mname := src.resource_name.get_slice(".", 0)
	if HELI_ROLES.has(role):
		var pbr := _heli_pbr_mat(role, mname, owner_id)
		if pbr != null:
			return pbr
	var cache_key := "%s:%s" % [role, mname]
	if _air_mats.has(cache_key):
		return _air_mats[cache_key]
	var color := src.albedo_color
	var rough := src.roughness
	var metal := src.metallic
	var spec_val := src.metallic_specular
	if mname == "Aluminium" or mname == "Steel":
		color = src.albedo_color.darkened(0.28)
		rough = 0.5
		metal = 0.55
		spec_val = 0.35
	else:
		var spec := _air_paint_spec(role, mname)
		if spec.is_empty():
			return null
		color = spec[0] as Color
		rough = float(spec[1])
		metal = float(spec[2])
		spec_val = float(spec[3])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.albedo_texture = src.albedo_texture
	mat.normal_enabled = src.normal_enabled
	mat.normal_texture = src.normal_texture
	mat.transparency = src.transparency
	mat.cull_mode = src.cull_mode
	mat.roughness = rough
	mat.metallic = metal
	mat.metallic_specular = spec_val
	_air_mats[cache_key] = mat
	return mat


static func _heli_pbr_mat(role: String, mname: String, owner_id: int) -> Material:
	var is_paint := mname.begins_with("Paint_")
	var team_key := str(owner_id) if (is_paint and owner_id >= 0) else "none"
	var cache_key := "heli_pbr:%s:%s:%s" % [role, team_key, mname]
	if _air_mats.has(cache_key):
		return _air_mats[cache_key]
	if mname == "Glass":
		var glass := StandardMaterial3D.new()
		glass.albedo_color = Color(0.06, 0.09, 0.11, 1.0)
		glass.roughness = 0.10
		glass.metallic = 0.38
		glass.metallic_specular = 0.65
		glass.clearcoat_enabled = true
		glass.clearcoat = 0.85
		glass.clearcoat_roughness = 0.08
		_air_mats[cache_key] = glass
		return glass
	var spec := _heli_pbr_spec(role, mname)
	if spec.is_empty():
		return null
	if _pbr_shader == null:
		_pbr_shader = load(VehicleMaterials.SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _pbr_shader
	var family := str(spec["family"])
	_bind_pbr_textures(mat, family)
	for param: String in spec:
		if param != "family":
			mat.set_shader_parameter(param, spec[param])
	if is_paint and owner_id >= 0:
		mat.set_shader_parameter("team_color", VehicleLod1Materials.team_paint_color(owner_id))
		mat.set_shader_parameter("team_strength", 0.58)
		mat.set_shader_parameter("team_blend_t", Presentation.team_color_strength())
		_team_pbr_mats.append(mat)
	_air_mats[cache_key] = mat
	return mat


static func _heli_pbr_spec(role: String, mname: String) -> Dictionary:
	var dark_col := (
		Color(0.20, 0.22, 0.22) if role == "attack_helicopter" else Color(0.21, 0.23, 0.22)
	)
	var rubber := {
		"family": "rubber",
		"base_color": Color(0.10, 0.105, 0.11),
		"edge_color": Color(0.20, 0.20, 0.20),
		"uv_scale": 1.1,
		"normal_strength": 0.90,
		"roughness_min": 0.76,
		"roughness_max": 0.94,
		"metallic_base": 0.0,
		"metallic_tex_weight": 0.0,
		"tex_albedo_mix": 0.30,
		"detail_contrast": 0.36,
		"edge_wear_strength": 0.12,
		"dirt_height": 0.12,
		"dirt_strength": 0.14,
		"top_dust_strength": 0.04,
		"panel_scale": 1.0,
		"panel_contrast": 0.0,
	}
	var steel := _heli_metal(Color(0.22, 0.24, 0.25), Color(0.46, 0.48, 0.50), 0.68, 0.38)
	var table := {
		"Paint_SeaGrey": _heli_paint(Color(0.25, 0.28, 0.24), Color(0.45, 0.47, 0.43), 0.66, 0.26),
		"Paint_Olive": _heli_paint(Color(0.25, 0.30, 0.20), Color(0.44, 0.46, 0.39), 0.70, 0.28),
		"Paint_DarkGrey": _heli_paint(dark_col, Color(0.42, 0.44, 0.44), 0.58, 0.30),
		"Blade": _heli_paint(Color(0.14, 0.15, 0.15), Color(0.32, 0.34, 0.34), 0.38, 0.75),
		"Dark_Metal": steel,
		"Steel": steel,
		"Aluminium": _heli_metal(Color(0.42, 0.44, 0.46), Color(0.62, 0.64, 0.66), 0.74, 0.34),
		"Exhaust": _heli_metal(Color(0.16, 0.14, 0.12), Color(0.34, 0.30, 0.26), 0.55, 0.52),
		"Tyre": rubber,
		"Black_Plastic": rubber,
	}
	return table.get(mname, {})


static func _heli_paint(base: Color, edge: Color, wear: float, uv_s: float) -> Dictionary:
	return {
		"family": "armor",
		"base_color": base,
		"edge_color": edge,
		"grime_color": Color(0.18, 0.17, 0.15),
		"top_dust_color": Color(0.42, 0.41, 0.36),
		"uv_scale": uv_s,
		"normal_strength": 1.18,
		"roughness_min": 0.58,
		"roughness_max": 0.89,
		"metallic_base": 0.10,
		"metallic_tex_weight": 0.16,
		"tex_albedo_mix": 0.30,
		"detail_contrast": 0.56,
		"edge_wear_strength": wear,
		"dirt_height": 0.10,
		"dirt_strength": 0.10,
		"top_dust_strength": 0.12,
		"crevice_grime_strength": 0.56,
		"rust_strength": 0.08,
		"panel_scale": 0.64,
		"panel_contrast": 1.85,
	}


static func _heli_metal(base: Color, edge: Color, metallic: float, r_min: float) -> Dictionary:
	return {
		"family": "steel",
		"base_color": base,
		"edge_color": edge,
		"grime_color": Color(0.14, 0.13, 0.12),
		"uv_scale": 0.85,
		"normal_strength": 1.05,
		"roughness_min": r_min,
		"roughness_max": r_min + 0.34,
		"metallic_base": metallic,
		"metallic_tex_weight": 0.35,
		"tex_albedo_mix": 0.40,
		"detail_contrast": 0.48,
		"edge_wear_strength": 0.52,
		"dirt_height": 0.08,
		"dirt_strength": 0.12,
		"top_dust_strength": 0.06,
		"panel_scale": 0.9,
		"panel_contrast": 0.75,
	}


static func _bind_pbr_textures(mat: ShaderMaterial, family: String) -> void:
	mat.set_shader_parameter("grime_albedo_tex", _tex("mud_dust_2k_albedo.jpg"))
	mat.set_shader_parameter("grime_normal_tex", _tex("mud_dust_2k_normal.jpg"))
	mat.set_shader_parameter("grime_roughness_tex", _tex("mud_dust_2k_roughness.jpg"))
	if family == "armor":
		mat.set_shader_parameter("albedo_tex", _tex("armor_weathered_2k_albedo.jpg"))
		mat.set_shader_parameter("normal_tex", _tex("armor_weathered_2k_normal.jpg"))
		mat.set_shader_parameter("roughness_tex", _tex("armor_weathered_2k_roughness.jpg"))
		mat.set_shader_parameter("metallic_tex", _tex("armor_weathered_2k_metallic.jpg"))
	elif family == "steel":
		mat.set_shader_parameter("albedo_tex", _tex("painted_armor_2k_albedo.jpg"))
		mat.set_shader_parameter("normal_tex", _tex("painted_armor_2k_normal.jpg"))
		mat.set_shader_parameter("roughness_tex", _tex("painted_armor_2k_roughness.jpg"))
		mat.set_shader_parameter("metallic_tex", _tex("painted_armor_2k_metallic.jpg"))
	elif family == "rubber":
		mat.set_shader_parameter("albedo_tex", _tex("rubber_1k_albedo.jpg"))
		mat.set_shader_parameter("normal_tex", _tex("rubber_1k_normal.jpg"))
		mat.set_shader_parameter("roughness_tex", _tex("rubber_1k_roughness.jpg"))


static func _tex(file_name: String) -> Texture2D:
	if not _tex_cache.has(file_name):
		var path := VehicleMaterials.TEX_DIR + file_name
		if ResourceLoader.exists(path):
			_tex_cache[file_name] = load(path) as Texture2D
	return _tex_cache.get(file_name, null)


static func _is_inside_lod1(node: Node) -> bool:
	var cur: Node = node
	while cur != null:
		if cur.name == "LOD1":
			return true
		cur = cur.get_parent()
	return false


static func _air_paint_spec(role: String, mname: String) -> Array:
	var table := {
		"stealth_fighter":
		{
			"Paint_Charcoal": [Color(0.27, 0.29, 0.32), 0.58, 0.2, 0.32],
			"Canopy_Gold": [Color(0.24, 0.2, 0.13, 0.68), 0.1, 0.35, 0.5],
			"Paint_Yellow": [Color(0.36, 0.34, 0.28), 0.65, 0.1, 0.32],
		},
		"fighter_alt":
		{
			"Paint_Gull": [Color(0.37, 0.42, 0.48), 0.66, 0.14, 0.3],
			"Paint_White": [Color(0.48, 0.52, 0.56), 0.7, 0.08, 0.28],
			"Plastic_White": [Color(0.48, 0.52, 0.56), 0.7, 0.08, 0.28],
			"Paint_DarkGrey": [Color(0.22, 0.25, 0.29), 0.64, 0.14, 0.32],
			"Paint_Yellow": [Color(0.42, 0.39, 0.32), 0.66, 0.1, 0.32],
		},
		"loitering_munition":
		{
			"Paint_DarkGrey": [Color(0.34, 0.36, 0.33), 0.72, 0.10, 0.26],
			"Dark_Metal": [Color(0.16, 0.17, 0.18), 0.52, 0.48, 0.32],
		},
		"vtol_drone":
		{
			"Plastic_White": [Color(0.27, 0.30, 0.24), 0.72, 0.12, 0.26],
			"Plastic_Orange": [Color(0.32, 0.35, 0.26), 0.70, 0.12, 0.26],
			"Plastic_Dark": [Color(0.16, 0.18, 0.17), 0.68, 0.18, 0.28],
			"Carbon": [Color(0.15, 0.16, 0.17), 0.58, 0.24, 0.30],
			"Prop_Black": [Color(0.11, 0.12, 0.13), 0.65, 0.18, 0.28],
			"Motor_Black": [Color(0.14, 0.15, 0.16), 0.54, 0.38, 0.32],
		},
		"attack_drone":
		{
			"Paint_Grey": [Color(0.56, 0.59, 0.62), 0.66, 0.14, 0.30],
			"Paint_DarkGrey": [Color(0.16, 0.17, 0.18), 0.62, 0.22, 0.32],
			"Paint_Olive": [Color(0.24, 0.28, 0.19), 0.74, 0.12, 0.28],
			"Dark_Metal": [Color(0.18, 0.19, 0.21), 0.48, 0.52, 0.36],
			"Blade": [Color(0.11, 0.12, 0.13), 0.68, 0.18, 0.28],
			"Glass": [Color(0.08, 0.12, 0.16), 0.10, 0.40, 0.60],
		},
	}
	var by_role: Dictionary = table.get(role, {})
	return by_role.get(mname, [])
