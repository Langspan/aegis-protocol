## Shared PBR/SSS materials, per-soldier variation (shape keys + instance uniforms),
## and faded visibility-range LOD setup for US and Russia infantry squads.
class_name InfantryMaterials
extends RefCounted

const TEX_DIR := "res://assets/textures/infantry/"
const SKIN_SHADER_PATH := "res://scripts/gameplay/infantry_skin.gdshader"
const EYE_SHADER_PATH := "res://scripts/gameplay/infantry_eye.gdshader"
const GEAR_SHADER_PATH := "res://scripts/gameplay/infantry_gear.gdshader"

const LOD0_END := 22.0
const LOD1_BEGIN := 19.0
const LOD1_END := 220.0
const LOD1_SHADOW_PROXY_END := 44.0
const LOD_FADE_MARGIN := 3.0
const FACE_DETAIL_END := 15.0

## Deterministic 6-profile facial variation presets per faction so no two soldiers in a squad
## look identical: [BroadJaw, LongGaunt, HeavyBrow, WeatheredAge, BroadFeatures].
const SHAPE_PRESETS_US: Array[Array] = [
	[0.45, 0.0, 0.25, 0.15, 0.0],
	[0.0, 0.55, 0.10, 0.35, 0.15],
	[0.20, 0.0, 0.50, 0.20, 0.65],
	[0.65, 0.0, 0.35, 0.65, 0.0],
	[0.0, 0.45, 0.55, 0.10, 0.35],
	[0.35, 0.25, 0.0, 0.50, 0.55],
]
const SHAPE_PRESETS_RU: Array[Array] = [
	[0.55, 0.0, 0.35, 0.25, 0.10],
	[0.0, 0.60, 0.20, 0.45, 0.0],
	[0.30, 0.0, 0.60, 0.30, 0.45],
	[0.65, 0.0, 0.40, 0.72, 0.0],
	[0.15, 0.35, 0.15, 0.18, 0.65],
	[0.40, 0.40, 0.45, 0.55, 0.20],
]
## Skin tone & beard presets: [melanin, warmth, stubble, age_contrast].
const SKIN_PRESETS_US: Array[Vector4] = [
	Vector4(0.02, 0.04, 0.32, 0.22),
	Vector4(0.28, 0.08, 0.62, 0.38),
	Vector4(0.74, 0.04, 0.42, 0.26),
	Vector4(-0.14, 0.10, 0.82, 0.68),
	Vector4(0.46, 0.06, 0.14, 0.18),
	Vector4(0.14, -0.02, 0.52, 0.48),
]
const SKIN_PRESETS_RU: Array[Vector4] = [
	Vector4(-0.12, 0.08, 0.48, 0.32),
	Vector4(-0.04, 0.04, 0.78, 0.52),
	Vector4(0.10, 0.12, 0.30, 0.28),
	Vector4(-0.18, 0.10, 0.88, 0.74),
	Vector4(0.26, 0.04, 0.20, 0.22),
	Vector4(0.04, 0.06, 0.62, 0.46),
]
## Realistic military iris colors: dark brown, warm brown, hazel, steel blue, green-grey, espresso.
const EYE_COLORS: Array[Vector4] = [
	Vector4(0.36, 0.23, 0.13, 1.0),
	Vector4(0.48, 0.34, 0.18, 1.0),
	Vector4(0.32, 0.42, 0.48, 1.0),
	Vector4(0.36, 0.42, 0.28, 1.0),
	Vector4(0.22, 0.15, 0.10, 1.0),
	Vector4(0.42, 0.32, 0.20, 1.0),
]

const DUST_COLOR_DESERT_US := Color(0.62, 0.54, 0.41)
const DUST_COLOR_DESERT_RU := Color(0.56, 0.49, 0.37)
const DUST_COLOR_TEMPERATE := Color(0.22, 0.21, 0.16)

static var _skin_shader: Shader
static var _eye_shader: Shader
static var _gear_shader: Shader
static var _textures: Dictionary[String, Texture2D] = {}
static var _skin_mats: Dictionary[String, ShaderMaterial] = {}
static var _gear_mats: Dictionary[String, ShaderMaterial] = {}
static var _lod1_mats: Dictionary[String, ShaderMaterial] = {}
static var _eye_mat: ShaderMaterial
static var _brow_mat: StandardMaterial3D
static var _shadow_proxy_mesh: BoxMesh
static var _biome: String = "desert"


## Sets the active match biome ("desert" or "temperate") for infantry uniforms & boot grime.
static func set_biome(biome: String) -> void:
	_biome = "temperate" if biome == "temperate" else "desert"


## Returns the active infantry biome ("desert" or "temperate").
static func current_biome() -> String:
	return _biome


## Returns the uniform palette ID for a faction and biome ("us_woodland", "us_desert", "ru_emr").
static func uniform_variant_for(faction: String, biome: String = "") -> String:
	var fac := "ru" if faction == "russia" or faction == "ru" else "us"
	if fac == "ru":
		return "ru_emr"
	return "us_woodland" if _resolve_biome(biome) == "temperate" else "us_desert"


## Releases cached shaders, textures, and shared materials (called from SquadAnimator.clear_cache).
static func clear_cache() -> void:
	_skin_shader = null
	_eye_shader = null
	_gear_shader = null
	_textures.clear()
	_skin_mats.clear()
	_gear_mats.clear()
	_lod1_mats.clear()
	_eye_mat = null
	_brow_mat = null
	_shadow_proxy_mesh = null
	_biome = "desert"


## Applies shared SSS skin, wet eye, and biome-aware woven gear shaders plus deterministic
## per-soldier face morphs, skin/stubble/dirt/sweat variation, and faded LOD visibility ranges.
static func apply_to_soldier(
	soldier: Node3D, faction: String, seed_id: int, biome: String = ""
) -> void:
	var skels := soldier.find_children("*", "Skeleton3D", true, false)
	if skels.is_empty():
		return
	var skel := skels[0] as Skeleton3D
	var fac := _detect_faction(skel, faction)
	var active_biome := _resolve_biome(biome)
	var profile := _build_variation_profile(fac, seed_id)
	var weights: Array = profile["shapes"]
	var skin_var: Vector4 = profile["skin"]
	var weather_var: Vector4 = profile["weather"]
	var eye_var: Vector4 = profile["eye"]
	var gear_var: Vector4 = profile["gear"]

	for child: Node in skel.get_children():
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var nm := mi.name
		if nm == "LOD1":
			_configure_lod1(mi, fac, active_biome, gear_var)
		elif nm.ends_with("_Head"):
			mi.set_surface_override_material(0, skin_material(fac))
			mi.set_instance_shader_parameter("skin_variation", skin_var)
			mi.set_instance_shader_parameter("weather_variation", weather_var)
			_apply_blend_shapes(mi, weights)
			_configure_lod0(mi, true)
		elif nm.ends_with("_Eyes"):
			mi.set_surface_override_material(0, eye_material())
			mi.set_instance_shader_parameter("eye_variation", eye_var)
			_apply_blend_shapes(mi, weights)
			_configure_lod0(mi, false, FACE_DETAIL_END)
		elif nm.ends_with("_Eyebrows"):
			mi.set_surface_override_material(0, eyebrow_material())
			_apply_blend_shapes(mi, weights)
			_configure_lod0(mi, false, FACE_DETAIL_END)
		elif nm.ends_with("_Body"):
			var src := mi.mesh.surface_get_material(0) as StandardMaterial3D
			var gmat := gear_material(fac, src, active_biome)
			if gmat != null:
				mi.set_surface_override_material(0, gmat)
				mi.set_instance_shader_parameter("gear_variation", gear_var)
			_configure_lod0(mi, true)
	_ensure_lod1_shadow_proxy(soldier)


static func _ensure_lod1_shadow_proxy(soldier: Node3D) -> void:
	var proxy := soldier.get_node_or_null("LOD1ShadowProxy") as MeshInstance3D
	if proxy == null:
		if _shadow_proxy_mesh == null:
			_shadow_proxy_mesh = BoxMesh.new()
			_shadow_proxy_mesh.size = Vector3(0.42, 1.66, 0.30)
		proxy = MeshInstance3D.new()
		proxy.name = "LOD1ShadowProxy"
		proxy.mesh = _shadow_proxy_mesh
		proxy.position = Vector3(0.0, 0.83, 0.0)
		proxy.material_override = VehicleLod1Materials.get_shadow_proxy_material()
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		proxy.visibility_range_begin = LOD1_BEGIN
		proxy.visibility_range_end = LOD1_SHADOW_PROXY_END
		soldier.add_child(proxy)
	proxy.visible = GraphicsSettings.infantry_lod1_shadows_enabled()


## Shared SSS skin ShaderMaterial for a faction ("us" or "ru").
static func skin_material(faction: String) -> ShaderMaterial:
	var fac := "ru" if faction == "russia" or faction == "ru" else "us"
	if _skin_mats.has(fac):
		return _skin_mats[fac]
	if _skin_shader == null:
		_skin_shader = load(SKIN_SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _skin_shader
	mat.set_shader_parameter("albedo_tex", _tex("soldier_face_albedo_%s.jpg" % fac))
	mat.set_shader_parameter("normal_tex", _tex("soldier_face_normal.png"))
	mat.set_shader_parameter("orm_mask_tex", _tex("soldier_face_orm_mask.png"))
	mat.set_shader_parameter("pore_normal_tex", _tex("skin_pore_normal.png"))
	mat.set_shader_parameter("pore_uv_scale", 22.0)
	mat.set_shader_parameter("pore_strength", 0.18)
	mat.set_shader_parameter("normal_strength", 0.90)
	mat.set_shader_parameter("sss_strength", 0.24)
	mat.set_shader_parameter("ao_strength", 0.92)
	_skin_mats[fac] = mat
	return mat


## Shared wet iris/sclera ShaderMaterial with per-soldier iris color instance uniform.
static func eye_material() -> ShaderMaterial:
	if _eye_mat == null:
		if _eye_shader == null:
			_eye_shader = load(EYE_SHADER_PATH) as Shader
		_eye_mat = ShaderMaterial.new()
		_eye_mat.shader = _eye_shader
		_eye_mat.set_shader_parameter("eye_albedo_tex", _tex("soldier_eye_albedo.png"))
		_eye_mat.set_shader_parameter("wet_roughness", 0.05)
		_eye_mat.set_shader_parameter("clearcoat_amount", 1.0)
	return _eye_mat


## Shared soft-alpha eyebrow hair-card material.
static func eyebrow_material() -> StandardMaterial3D:
	if _brow_mat == null:
		_brow_mat = StandardMaterial3D.new()
		_brow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_brow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_brow_mat.albedo_texture = _tex("soldier_eyebrow_alpha.png")
		_brow_mat.albedo_color = Color(0.18, 0.14, 0.11, 1.0)
		_brow_mat.roughness = 0.86
		_brow_mat.metallic = 0.0
	return _brow_mat


## Shared biome-aware tactical gear & uniform ShaderMaterial (baked 2K maps + weave + boot grime).
static func gear_material(
	faction: String, src: StandardMaterial3D, biome: String = ""
) -> ShaderMaterial:
	var fac := "ru" if faction == "russia" or faction == "ru" else "us"
	var active_biome := _resolve_biome(biome)
	var key := "%s:%s" % [fac, active_biome]
	if _gear_mats.has(key):
		return _gear_mats[key]
	if src == null or src.albedo_texture == null:
		return null
	if _gear_shader == null:
		_gear_shader = load(GEAR_SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _gear_shader
	mat.set_shader_parameter("albedo_tex", src.albedo_texture)
	if src.normal_texture != null:
		mat.set_shader_parameter("normal_tex", src.normal_texture)
	if src.roughness_texture != null:
		mat.set_shader_parameter("orm_tex", src.roughness_texture)
	elif src.ao_texture != null:
		mat.set_shader_parameter("orm_tex", src.ao_texture)
	mat.set_shader_parameter("weave_normal_tex", _tex("fabric_weave_normal.png"))
	mat.set_shader_parameter("weave_uv_scale", 26.0)
	mat.set_shader_parameter("weave_strength", 0.34)
	mat.set_shader_parameter("normal_strength", 1.0)
	var use_woodland := fac == "us" and active_biome == "temperate"
	mat.set_shader_parameter("woodland_mix", 1.0 if use_woodland else 0.0)
	mat.set_shader_parameter("preserve_skin", 0.0)
	mat.set_shader_parameter(
		"dust_color",
		(
			DUST_COLOR_TEMPERATE
			if active_biome == "temperate"
			else (DUST_COLOR_DESERT_RU if fac == "ru" else DUST_COLOR_DESERT_US)
		)
	)
	_gear_mats[key] = mat
	return mat


static func _lod1_woodland_material(src: StandardMaterial3D) -> ShaderMaterial:
	var key := "us:temperate:lod1"
	if _lod1_mats.has(key):
		return _lod1_mats[key]
	if src == null or src.albedo_texture == null:
		return null
	if _gear_shader == null:
		_gear_shader = load(GEAR_SHADER_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _gear_shader
	mat.set_shader_parameter("albedo_tex", src.albedo_texture)
	if src.normal_texture != null:
		mat.set_shader_parameter("normal_tex", src.normal_texture)
	if src.roughness_texture != null:
		mat.set_shader_parameter("orm_tex", src.roughness_texture)
	elif src.ao_texture != null:
		mat.set_shader_parameter("orm_tex", src.ao_texture)
	mat.set_shader_parameter("weave_normal_tex", _tex("fabric_weave_normal.png"))
	mat.set_shader_parameter("weave_uv_scale", 12.0)
	mat.set_shader_parameter("weave_strength", 0.0)
	mat.set_shader_parameter("normal_strength", 0.85)
	mat.set_shader_parameter("woodland_mix", 1.0)
	mat.set_shader_parameter("preserve_skin", 1.0)
	mat.set_shader_parameter("dust_color", DUST_COLOR_TEMPERATE)
	_lod1_mats[key] = mat
	return mat


static func _resolve_biome(biome: String) -> String:
	if biome != "":
		return "temperate" if biome == "temperate" else "desert"
	return _biome


static func _configure_lod0(
	mi: MeshInstance3D, cast_shadows: bool, range_end: float = LOD0_END
) -> void:
	mi.visibility_range_begin = 0.0
	mi.visibility_range_end = range_end
	mi.visibility_range_begin_margin = 0.0
	mi.visibility_range_end_margin = LOD_FADE_MARGIN
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mi.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)


static func _configure_lod1(
	mi: MeshInstance3D, fac: String, active_biome: String, gear_var: Vector4
) -> void:
	if fac == "us" and active_biome == "temperate":
		var src := mi.mesh.surface_get_material(0) as StandardMaterial3D
		var wmat := _lod1_woodland_material(src)
		mi.set_surface_override_material(0, wmat)
		if wmat != null:
			mi.set_instance_shader_parameter("gear_variation", gear_var)
	else:
		# WHY: LOD1 keeps its own baked 1K atlas on Desert and Russia; clear any override.
		mi.set_surface_override_material(0, null)
	mi.visibility_range_begin = LOD1_BEGIN
	mi.visibility_range_end = LOD1_END
	mi.visibility_range_begin_margin = LOD_FADE_MARGIN
	mi.visibility_range_end_margin = 10.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _apply_blend_shapes(mi: MeshInstance3D, weights: Array) -> void:
	var count := mi.get_blend_shape_count()
	for i: int in mini(count, weights.size()):
		mi.set_blend_shape_value(i, float(weights[i]))


static func _build_variation_profile(fac: String, seed_id: int) -> Dictionary:
	var idx := absi(seed_id) % 6
	var h1 := _hash01(seed_id * 17 + 3)
	var h2 := _hash01(seed_id * 31 + 11)
	var h3 := _hash01(seed_id * 53 + 19)
	var h4 := _hash01(seed_id * 71 + 29)
	var presets: Array[Array] = SHAPE_PRESETS_RU if fac == "ru" else SHAPE_PRESETS_US
	var base_shapes: Array = presets[idx]
	var shapes: Array[float] = []
	for i: int in base_shapes.size():
		var jitter := (_hash01(seed_id * 13 + i * 7) - 0.5) * 0.14
		shapes.append(clampf(float(base_shapes[i]) + jitter, 0.0, 0.92))

	var skin_presets: Array[Vector4] = SKIN_PRESETS_RU if fac == "ru" else SKIN_PRESETS_US
	var sv := skin_presets[idx]
	var skin := Vector4(
		clampf(sv.x + (h1 - 0.5) * 0.10, -0.22, 0.92),
		clampf(sv.y + (h2 - 0.5) * 0.06, -0.12, 0.16),
		clampf(sv.z + (h3 - 0.5) * 0.18, 0.0, 0.95),
		clampf(sv.w + (h4 - 0.5) * 0.14, 0.0, 1.0)
	)
	var weather := Vector4(
		0.14 + h2 * 0.44, 0.16 + h3 * 0.48, 0.10 + h4 * 0.65, float(absi(seed_id) % 97) * 0.37
	)
	var eye := EYE_COLORS[idx]
	var gear := Vector4(0.28 + h1 * 0.52, (h2 - 0.5) * 0.10, (h3 - 0.5) * 0.08, h4)
	return {"shapes": shapes, "skin": skin, "weather": weather, "eye": eye, "gear": gear}


static func _hash01(n: int) -> float:
	var x := absi((n * 1103515245 + 12345) & 0x7fffffff)
	return float(x % 10000) / 10000.0


static func _detect_faction(skel: Skeleton3D, fallback: String) -> String:
	for n: Node in skel.get_children():
		if n.name.contains("_RU_"):
			return "ru"
		if n.name.contains("_US_"):
			return "us"
	return "ru" if fallback == "russia" or fallback == "ru" else "us"


static func _tex(file_name: String) -> Texture2D:
	if not _textures.has(file_name):
		var path := TEX_DIR + file_name
		if ResourceLoader.exists(path):
			_textures[file_name] = load(path) as Texture2D
	return _textures.get(file_name, null)
