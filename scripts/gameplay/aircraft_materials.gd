## Shared matte military aircraft PBR materials (vehicle_pbr pipeline with panel lines and
## weathering for helicopters) and single-surface helicopter LOD1 + shadow proxies.
class_name AircraftMaterials
extends RefCounted

const HELI_LOD1_BY_ROLE := {
	"attack_helicopter": "res://assets/models/aircraft/attack_helicopter_lod1.glb",
	"attack_heli_ru": "res://assets/models/aircraft/ka52_lod1.glb",
	"transport_helicopter": "res://assets/models/aircraft/utility_helicopter_lod1.glb",
	"transport_heli_ru": "res://assets/models/aircraft/transport_heli_ru_lod1.glb",
	"loitering_munition": "res://assets/models/aircraft/geran2_lod1.glb",
	"attack_drone": "res://assets/models/aircraft/mq9_reaper_lod1.glb",
	"tb2_bayraktar": "res://assets/models/aircraft/tb2_bayraktar_lod1.glb",
	"su57": "res://assets/models/aircraft/su57_lod1.glb",
	"f15ex": "res://assets/models/aircraft/f15ex_lod1.glb",
	"ah1z": "res://assets/models/aircraft/ah1z_lod1.glb",
	"mi28nm": "res://assets/models/aircraft/mi28nm_lod1.glb",
	"j20": "res://assets/models/aircraft/j20_lod1.glb",
	"su22": "res://assets/models/aircraft/su22_lod1.glb",
	"akinci_ucav": "res://assets/models/aircraft/akinci_ucav_lod1.glb",
	"rafale": "res://assets/models/aircraft/rafale_lod1.glb",
	"tiger_had": "res://assets/models/aircraft/tiger_had_lod1.glb",
	"prachand_heli": "res://assets/models/aircraft/prachand_heli_lod1.glb",
	"tejas_mk1a": "res://assets/models/aircraft/tejas_mk1a_lod1.glb",
	"wing_loong": "res://assets/models/aircraft/wing_loong_lod1.glb",
	"typhoon": "res://assets/models/aircraft/typhoon_lod1.glb",
	"mohajer6": "res://assets/models/aircraft/mohajer6_lod1.glb",
	"switchblade600": "res://assets/models/aircraft/switchblade600_lod1.glb",
	"ababil3": "res://assets/models/aircraft/ababil3_lod1.glb",
	"shahed129": "res://assets/models/aircraft/shahed129_lod1.glb",
	"kowsar": "res://assets/models/aircraft/kowsar_lod1.glb",
	"lancet3": "res://assets/models/aircraft/lancet3_lod1.glb",
	"baba_yaga": "res://assets/models/aircraft/baba_yaga_lod1.glb",
	"saetbyol9": "res://assets/models/aircraft/saetbyol9_lod1.glb",
	"fpv_swarm": "res://assets/models/aircraft/fpv_swarm_lod1.glb",
	"arash2": "res://assets/models/aircraft/arash2_lod1.glb",
}
const HELI_ROLES := {
	"attack_helicopter": true,
	"attack_heli_ru": true,
	"ah1z": true,
	"mi28nm": true,
	"tiger_had": true,
	"prachand_heli": true,
	"transport_helicopter": true,
	"transport_heli_ru": true,
}

static var _air_mats: Dictionary[String, Material] = {}
static var _team_pbr_mats: Array[ShaderMaterial] = []
static var _team_stripe_mats: Dictionary[int, StandardMaterial3D] = {}
static var _air_lod1_mat: StandardMaterial3D
static var _pbr_shader: Shader
static var _tex_cache: Dictionary[String, Texture2D] = {}


static func clear_cache() -> void:
	_air_mats.clear()
	_team_pbr_mats.clear()
	_team_stripe_mats.clear()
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
	var stripe_mix := lerpf(0.45, 0.92, clampf(strength, 0.0, 1.0))
	for owner_id: int in _team_stripe_mats:
		var base := Color(0.28, 0.30, 0.32)
		var tc := VehicleLod1Materials.team_paint_color(owner_id)
		_team_stripe_mats[owner_id].albedo_color = base.lerp(tc, stripe_mix)


## Applies cached PBR paint overrides and attaches compact helicopter LOD1 when available.
static func tune_and_attach_lod1(
	model: Node3D, role: String, scenes: Dictionary[String, PackedScene]
) -> void:
	_tune_materials(model, role, -1)
	_attach_lod1(model, role, scenes)


## Re-applies team-aware vehicle_pbr materials on helicopters without breaking sharing.
static func apply_team(model: Node3D, role: String, owner_id: int) -> bool:
	if HELI_ROLES.has(role):
		_tune_materials(model, role, owner_id)
		return true
	_apply_team_stripes(model, owner_id)
	return false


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
			or mi.name == "Main_Rotor_Upper"
			or mi.name == "MainRotorUpper"
			or mi.name == "PusherProp"
			or mi.name == "Prop"
			or mi.name.begins_with("LiftProp_")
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
		if (
			mi.name == "MainRotorDisc"
			or mi.name == "MainRotorDiscUpper"
			or mi.name == "TailRotorDisc"
		):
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


static func _apply_team_stripes(model: Node3D, owner_id: int) -> void:
	if owner_id < 0:
		return
	var stripe_mat := _team_stripe_material(owner_id)
	for child: Node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null or _is_inside_lod1(mi):
			continue
		for s: int in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(s)
			if src != null and src.resource_name.get_slice(".", 0) == "Team_Stripe":
				mi.set_surface_override_material(s, stripe_mat)


static func _team_stripe_material(owner_id: int) -> StandardMaterial3D:
	if not _team_stripe_mats.has(owner_id):
		var mat := StandardMaterial3D.new()
		var base := Color(0.28, 0.30, 0.32)
		var tc := VehicleLod1Materials.team_paint_color(owner_id)
		var mix_w := lerpf(0.45, 0.92, clampf(Presentation.team_color_strength(), 0.0, 1.0))
		mat.albedo_color = base.lerp(tc, mix_w)
		mat.roughness = 0.62
		mat.metallic = 0.12
		_team_stripe_mats[owner_id] = mat
	return _team_stripe_mats[owner_id]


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
		var spec := AircraftPbrSpecs.air_paint_spec(role, mname)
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
	var spec := AircraftPbrSpecs.heli_pbr_spec(role, mname)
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


## Finds spinning drone propeller nodes (rear PusherProp/Prop and quadcopter LiftProp_*).
static func find_drone_props(model: Node3D) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var pusher := model.find_child("PusherProp", true, false) as Node3D
	if pusher == null:
		pusher = model.find_child("Prop", true, false) as Node3D
	if pusher != null:
		out.append(pusher)
	for child: Node in model.find_children("LiftProp_*", "Node3D", true, false):
		var prop := child as Node3D
		if prop != null and not _is_inside_lod1(prop):
			out.append(prop)
	return out


## Spins drone propellers: rear pusher props around local Z, multi-rotor lift props around Y.
static func spin_drone_props(props: Array[Node3D], delta: float) -> void:
	for i: int in props.size():
		var prop := props[i]
		if prop == null:
			continue
		if prop.name.begins_with("LiftProp_"):
			var dir := 1.0 if (i % 2) == 0 else -1.0
			prop.rotation.y += delta * 38.0 * dir
		else:
			prop.rotation.z += delta * 28.0
