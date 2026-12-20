## Shared matte military aircraft materials and single-surface helicopter LOD1 + shadow proxies.
class_name AircraftMaterials
extends RefCounted

const HELI_LOD1_BY_ROLE := {
	"attack_helicopter": "res://assets/models/aircraft/attack_helicopter_lod1.glb",
	"transport_helicopter": "res://assets/models/aircraft/utility_helicopter_lod1.glb",
}

static var _air_mats: Dictionary[String, StandardMaterial3D] = {}
static var _air_lod1_mat: StandardMaterial3D


static func clear_cache() -> void:
	_air_mats.clear()
	_air_lod1_mat = null


static func lod1_path_for(role: String) -> String:
	return str(HELI_LOD1_BY_ROLE.get(role, ""))


## Applies cached matte paint overrides and attaches compact helicopter LOD1 when available.
static func tune_and_attach_lod1(
	model: Node3D, role: String, scenes: Dictionary[String, PackedScene]
) -> void:
	_tune_materials(model, role)
	_attach_lod1(model, role, scenes)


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
		if mi.name == "Tail_Rotor":
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			continue
		if mi.name == "Main_Rotor":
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
		_air_lod1_mat.roughness = 0.85
		_air_lod1_mat.metallic = 0.14
		_air_lod1_mat.metallic_specular = 0.24
	return _air_lod1_mat


static func _tune_materials(model: Node3D, role: String) -> void:
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s) as StandardMaterial3D
			if src == null:
				continue
			var tuned := _tuned_mat(src, role)
			if tuned != null:
				mi.set_surface_override_material(s, tuned)


static func _tuned_mat(src: StandardMaterial3D, role: String) -> StandardMaterial3D:
	var mname := src.resource_name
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
		"attack_helicopter":
		{
			"Paint_Olive": [Color(0.20, 0.23, 0.19), 0.86, 0.10, 0.22],
			"Paint_DarkGrey": [Color(0.15, 0.17, 0.18), 0.84, 0.12, 0.24],
		},
		"transport_helicopter":
		{
			"Paint_SeaGrey": [Color(0.18, 0.20, 0.19), 0.86, 0.10, 0.22],
			"Paint_DarkGrey": [Color(0.13, 0.15, 0.15), 0.84, 0.12, 0.22],
		},
	}
	var by_role: Dictionary = table.get(role, {})
	return by_role.get(mname, [])
