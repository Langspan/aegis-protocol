## Shared PBR materials, wear/dirt shading, and visibility-range LOD setup for vehicles.
class_name VehicleMaterials
extends RefCounted

const SHADER_PATH := "res://scripts/gameplay/vehicle_pbr.gdshader"
const TEX_DIR := "res://assets/textures/materials/"
const LOD0_END := 28.0
const LOD0_MARGIN := 0.0
const LOD1_BEGIN := 28.0
const LOD1_END := 260.0
const LOD1_MARGIN := 0.0
const LOD_FADE_HALF := 2.2
const INFANTRY_LOD0_END := 28.0
const INFANTRY_LOD1_BEGIN := 28.0
const INFANTRY_LOD1_END := 220.0

## Priority hero vehicles receive 2K weathered armor, grime, rust, rubber & fabric PBR maps.
const HERO_ROLES := {
	"tank_light": true,
	"tank_heavy": true,
	"tank_urban": true,
	"t14_armata": true,
	"type99a": true,
	"challenger2": true,
	"k2": true,
	"altay": true,
	"leclerc": true,
	"oplot": true,
	"arjun_mk1a": true,
	"leopard2": true,
	"t72": true,
	"ifv": true,
	"ifv_ru": true,
}

## Canonical unit-class entries for K3A China/India vehicle roles (keeps ModelRoles <= 400 lines).
const K3A_ROLE_CLASS := {
	"dongfeng_mengshi": "vehicle",
	"zbd04a": "vehicle",
	"pgz09": "vehicle",
	"pcl181": "vehicle",
	"phl16": "vehicle",
	"kalyani_m4": "vehicle",
	"abhay_ifv": "vehicle",
	"arjun_mk1a": "vehicle",
	"k9_vajra": "vehicle",
	"pinaka_mlrs": "vehicle",
	"akash_sam": "vehicle",
}

const ACCENT_RECIPES := VehicleLod1Materials.ACCENT_RECIPES

static var _shader: Shader
static var _textures: Dictionary[String, Texture2D] = {}
static var _materials: Dictionary[String, Material] = {}
static var _team_materials: Array[ShaderMaterial] = []
static var _lod_scenes: Dictionary[String, PackedScene] = {}
static var _infantry_lod1_meshes: Dictionary[String, Dictionary] = {}


## Releases cached shaders, materials, textures, and LOD scenes (for test cleanup).
static func clear_cache() -> void:
	_shader = null
	_textures.clear()
	_materials.clear()
	_team_materials.clear()
	_lod_scenes.clear()
	_infantry_lod1_meshes.clear()
	VehicleLod1Materials.clear_cache()


## Applies upgraded PBR materials and attaches the decimated LOD1 child when configured.
static func enhance_imported(model: Node3D, role: String, entry: Dictionary) -> void:
	var lod1_path := str(entry.get("lod1", ""))
	if lod1_path == "":
		return
	if str(entry.get("path", "")).begins_with("res://assets/models/infantry/"):
		_attach_infantry_lod1(model, lod1_path)
		return
	apply_to(model, role)
	_set_visibility_range(model, 0.0, LOD0_END + LOD_FADE_HALF, 0.0, LOD_FADE_HALF * 2.0)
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
	VehicleLod1Materials.configure_lod1_shadows(lod1)
	_set_visibility_range(lod1, LOD1_BEGIN - LOD_FADE_HALF, LOD1_END, LOD_FADE_HALF * 2.0, 16.0)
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
	lod0_mi.visibility_range_end = INFANTRY_LOD0_END + LOD_FADE_HALF
	lod0_mi.visibility_range_end_margin = LOD_FADE_HALF * 2.0
	lod0_mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	var lod1_mi := MeshInstance3D.new()
	lod1_mi.name = "LOD1"
	lod1_mi.mesh = lod_mesh
	lod1_mi.skin = cached.get("skin") as Skin
	lod1_mi.skeleton = NodePath("..")
	var shared_mat := lod0_mi.get_active_material(0)
	if shared_mat != null:
		lod1_mi.set_surface_override_material(0, shared_mat)
	lod1_mi.visibility_range_begin = INFANTRY_LOD1_BEGIN - LOD_FADE_HALF
	lod1_mi.visibility_range_end = INFANTRY_LOD1_END
	lod1_mi.visibility_range_begin_margin = LOD_FADE_HALF * 2.0
	lod1_mi.visibility_range_end_margin = 14.0
	lod1_mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	lod1_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	skel.add_child(lod1_mi)


## Configures a standalone vehicle prefab scene that already contains LOD0 and LOD1 children.
static func setup_prefab(root: Node3D, role: String) -> void:
	var lod0 := root.get_node_or_null("LOD0") as Node3D
	var lod1 := root.get_node_or_null("LOD1") as Node3D
	if lod0 != null:
		apply_to(lod0, role)
		_set_visibility_range(lod0, 0.0, LOD0_END + LOD_FADE_HALF, 0.0, LOD_FADE_HALF * 2.0)
	if lod1 != null:
		apply_to(lod1, role)
		VehicleLod1Materials.configure_lod1_shadows(lod1)
		_set_visibility_range(lod1, LOD1_BEGIN - LOD_FADE_HALF, LOD1_END, LOD_FADE_HALF * 2.0, 16.0)


## Overrides every surface on `root` with shared high-resolution vehicle PBR materials.
static func apply_to(root: Node3D, role: String, owner_id: int = -1) -> void:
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
			var upgraded: Material = null
			if mat_name == "Vehicle_LOD1_Atlas":
				upgraded = VehicleLod1Materials.get_lod1_material(
					owner_id,
					_tex("dark_steel_1k_albedo.jpg"),
					_tex("desert_grime_1k_roughness.jpg")
				)
			elif mat_name == "Vehicle_Shadow_Proxy":
				upgraded = VehicleLod1Materials.get_shadow_proxy_material()
			else:
				upgraded = _get_material(mat_name, is_hero, owner_id)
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


## Updates cached team-tinted vehicle PBR materials from the current Presentation blend t.
static func sync_presentation() -> void:
	var strength := Presentation.team_color_strength()
	for mat: ShaderMaterial in _team_materials:
		mat.set_shader_parameter("team_blend_t", strength)
	VehicleLod1Materials.sync_presentation()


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


static func _get_material(mat_name: String, is_hero: bool, owner_id: int = -1) -> Material:
	var tier := "2k" if is_hero else "1k"
	var team_strength := VehicleLod1Materials.team_strength_for(mat_name) if owner_id >= 0 else 0.0
	var team_key := str(owner_id) if team_strength > 0.0 else "none"
	var key := "%s:%s:%s" % [tier, team_key, mat_name]
	if _materials.has(key):
		return _materials[key]
	var recipes := VehicleLod1Materials.pbr_recipes()
	var built: Material = null
	if recipes.has(mat_name):
		var sm := _build_shader_material(recipes[mat_name] as Dictionary, is_hero)
		if team_strength > 0.0:
			sm.set_shader_parameter("team_color", VehicleLod1Materials.team_paint_color(owner_id))
			sm.set_shader_parameter("team_strength", team_strength)
			sm.set_shader_parameter("team_blend_t", Presentation.team_color_strength())
			_team_materials.append(sm)
		built = sm
	elif VehicleLod1Materials.ACCENT_RECIPES.has(mat_name):
		built = _build_accent_material(VehicleLod1Materials.ACCENT_RECIPES[mat_name] as Array)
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
			mat.set_shader_parameter("roughness_use_g", 0.0)
		else:
			mat.set_shader_parameter("albedo_tex", _tex("canvas_1k_albedo.jpg"))
			mat.set_shader_parameter("normal_tex", _tex("canvas_1k_normal.jpg"))
			mat.set_shader_parameter("roughness_tex", _tex("canvas_1k_arm.jpg"))
			mat.set_shader_parameter("roughness_use_g", 1.0)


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


static func _tex(file_name: String) -> Texture2D:
	if not _textures.has(file_name):
		var path := TEX_DIR + file_name
		if ResourceLoader.exists(path):
			_textures[file_name] = load(path) as Texture2D
	return _textures.get(file_name, null)
