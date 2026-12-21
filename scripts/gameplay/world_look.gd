## Sky, sunlight, ACES filmic grading, bloom and volumetric haze driven by Presentation zoom_t/t.
## Supports both "desert" (midday arid) and "temperate" (Eastern-European late-afternoon overcast).
## Strategic (t=1): clean, neutral, light SSAO, subtle haze, tuned HDR bloom for VFX.
## Close (t=0): richer contrast, fuller SSAO, 4-split contact shadows, volumetric dust/haze.
class_name WorldLook
extends RefCounted

const SKY := "midday"
const SKY_GOLDEN := "golden"
const SKY_TEMPERATE := "temperate"
const TIME_DAY := "day"
const TIME_LATE_AFTERNOON := "late_afternoon"
const TIMES_OF_DAY: Array[String] = [TIME_DAY, TIME_LATE_AFTERNOON]
const SUN_PITCH := -38.0
const SUN_YAW := 48.0
const SUN_PITCH_TEMPERATE := -30.0
const SUN_YAW_TEMPERATE := 52.0
const SUN_PITCH_LATE_DESERT := -22.0
const SUN_YAW_LATE_DESERT := 58.0
const SUN_PITCH_LATE_TEMPERATE := -21.0
const SUN_YAW_LATE_TEMPERATE := 56.0
## Close (t=0) and strategic (t=1) post-processing targets.
const SSAO_INTENSITY_CLOSE := 2.25
const SSAO_INTENSITY_STRATEGIC := 1.12
const SSAO_RADIUS_CLOSE := 1.70
const SSAO_RADIUS_STRATEGIC := 1.10
const CONTRAST_CLOSE := 1.12
const CONTRAST_STRATEGIC := 1.04
const SATURATION_CLOSE_DESERT := 1.00
const SATURATION_STRATEGIC_DESERT := 0.96
const SATURATION_CLOSE_TEMPERATE := 0.94
const SATURATION_STRATEGIC_TEMPERATE := 0.90
const BRIGHTNESS_CLOSE := 0.99
const BRIGHTNESS_STRATEGIC := 1.00
const GLOW_INTENSITY_CLOSE := 0.72
const GLOW_INTENSITY_STRATEGIC := 0.56
const GLOW_BLOOM_CLOSE := 0.18
const GLOW_BLOOM_STRATEGIC := 0.14
const GLOW_HDR_THRESHOLD_CLOSE := 1.15
const GLOW_HDR_THRESHOLD_STRATEGIC := 1.24
const FOG_DENSITY_CLOSE := 0.0031
const FOG_DENSITY_STRATEGIC := 0.0010
const FOG_DENSITY_CLOSE_TEMPERATE := 0.0033
const FOG_DENSITY_STRATEGIC_TEMPERATE := 0.0013
const VOL_FOG_T_CUTOFF := 0.55
const VOL_FOG_DENSITY_CLOSE := 0.0086
const VOL_FOG_HAZE_EXTRA := 0.009
const SHADOW_DIST_CLOSE := 48.0
const SHADOW_DIST_STRATEGIC := 86.0

static var _env_ref: WeakRef
static var _sun_ref: WeakRef
static var _biome: String = "desert"
static var _time_of_day: String = TIME_DAY
static var _last_t := -1.0
static var _last_haze := -1.0


static func current_biome() -> String:
	return _biome


## Currently active world time of day ("day" or "late_afternoon").
static func current_time_of_day() -> String:
	return _time_of_day


## Switches time of day on the currently bound WorldEnvironment and Sun.
static func set_time_of_day(tod: String) -> void:
	var normalized := TIME_LATE_AFTERNOON if tod == TIME_LATE_AFTERNOON else TIME_DAY
	if normalized == _time_of_day:
		return
	_time_of_day = normalized
	var env := _env_ref.get_ref() as Environment if _env_ref != null else null
	var sun := _sun_ref.get_ref() as DirectionalLight3D if _sun_ref != null else null
	if env != null and sun != null:
		apply(env, sun, _biome, _time_of_day)


static func apply(
	env: Environment, sun: DirectionalLight3D, biome: String = "desert", tod: String = ""
) -> void:
	_env_ref = weakref(env)
	_sun_ref = weakref(sun)
	_biome = biome if biome == "temperate" else "desert"
	if tod != "":
		_time_of_day = TIME_LATE_AFTERNOON if tod == TIME_LATE_AFTERNOON else TIME_DAY
	InfantryMaterials.set_biome(_biome)
	_last_t = -1.0
	_last_haze = -1.0
	var is_temp := _biome == "temperate"
	var is_late := _time_of_day == TIME_LATE_AFTERNOON
	var sky_key := SKY_TEMPERATE if is_temp else (SKY_GOLDEN if is_late else SKY)
	var path := str(ModelLibrary.manifest().get("skies", {}).get(sky_key, ""))
	if path == "" or not ResourceLoader.exists(path):
		path = str(ModelLibrary.manifest().get("skies", {}).get(SKY, ""))
	if path != "" and ResourceLoader.exists(path):
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(path)
		env.sky = Sky.new()
		env.sky.sky_material = pano
	env.background_mode = Environment.BG_SKY
	env.background_energy_multiplier = 0.80 if is_temp else 0.86
	# WHY: capping sky_contribution prevents HDR sky discs from flooding shadows and shaded faces.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.34 if is_temp else 0.30
	env.ambient_light_color = Color(0.48, 0.53, 0.58) if is_temp else Color(0.48, 0.56, 0.68)
	env.ambient_light_energy = 0.42 if is_temp else 0.38
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.00 if is_temp else 0.98
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssil_enabled = false
	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_strength = 0.90
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	env.adjustment_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.56, 0.62, 0.66) if is_temp else Color(0.84, 0.78, 0.69)
	env.fog_light_energy = 0.68 if is_temp else 0.72
	env.fog_sky_affect = 0.16 if is_temp else 0.14
	env.volumetric_fog_albedo = Color(0.62, 0.65, 0.66) if is_temp else Color(0.86, 0.80, 0.70)
	env.volumetric_fog_emission = Color(0.08, 0.08, 0.08) if is_temp else Color(0.16, 0.11, 0.06)
	env.volumetric_fog_gi_inject = 0.35
	env.volumetric_fog_anisotropy = 0.68
	env.volumetric_fog_length = 72.0
	env.volumetric_fog_detail_spread = 2.0
	env.volumetric_fog_sky_affect = 0.14
	var pitch_deg := (
		(SUN_PITCH_LATE_TEMPERATE if is_late else SUN_PITCH_TEMPERATE)
		if is_temp
		else (SUN_PITCH_LATE_DESERT if is_late else SUN_PITCH)
	)
	var yaw_deg := (
		(SUN_YAW_LATE_TEMPERATE if is_late else SUN_YAW_TEMPERATE)
		if is_temp
		else (SUN_YAW_LATE_DESERT if is_late else SUN_YAW)
	)
	sun.rotation = Vector3(deg_to_rad(pitch_deg), deg_to_rad(yaw_deg), 0.0)
	if is_temp:
		sun.light_color = Color(0.96, 0.88, 0.78) if is_late else Color(0.98, 0.92, 0.84)
		sun.light_energy = 1.90 if is_late else 2.05
		sun.light_angular_distance = 1.85 if is_late else 1.65
	else:
		sun.light_color = Color(1.0, 0.86, 0.68) if is_late else Color(1.0, 0.94, 0.83)
		sun.light_energy = 2.30 if is_late else 2.45
		sun.light_angular_distance = 1.25 if is_late else 0.90
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.64
	sun.directional_shadow_blend_splits = true
	apply_presentation(env, sun, Presentation.blend_t(), 0.0)


## Applies dual-scale post-processing and shadow settings for blend t and battle haze [0, 1].
static func apply_presentation(
	env: Environment, sun: DirectionalLight3D, blend_t: float, battle_haze := 0.0
) -> void:
	var t := clampf(blend_t, 0.0, 1.0)
	var haze := clampf(battle_haze, 0.0, 1.0)
	var is_temp := _biome == "temperate"
	var cfg := GraphicsSettings.config()
	if env != null:
		var ssao_on := bool(cfg["ssao_enabled"])
		var ssao_mul := float(cfg["ssao_scale"])
		env.ssao_enabled = ssao_on
		env.ssao_intensity = (
			lerpf(SSAO_INTENSITY_CLOSE, SSAO_INTENSITY_STRATEGIC, t) * ssao_mul if ssao_on else 0.0
		)
		env.ssao_radius = lerpf(SSAO_RADIUS_CLOSE, SSAO_RADIUS_STRATEGIC, t)
		env.ssao_power = lerpf(1.75, 1.35, t)
		env.ssil_enabled = bool(cfg["ssil_enabled"])
		env.ssil_intensity = float(cfg["ssil_intensity"])
		env.ssil_radius = 2.2
		env.adjustment_contrast = lerpf(CONTRAST_CLOSE, CONTRAST_STRATEGIC, t)
		var sat_close := SATURATION_CLOSE_TEMPERATE if is_temp else SATURATION_CLOSE_DESERT
		var sat_strat := SATURATION_STRATEGIC_TEMPERATE if is_temp else SATURATION_STRATEGIC_DESERT
		env.adjustment_saturation = lerpf(sat_close, sat_strat, t)
		env.adjustment_brightness = lerpf(BRIGHTNESS_CLOSE, BRIGHTNESS_STRATEGIC, t)
		env.glow_intensity = lerpf(GLOW_INTENSITY_CLOSE, GLOW_INTENSITY_STRATEGIC, t)
		env.glow_bloom = lerpf(GLOW_BLOOM_CLOSE, GLOW_BLOOM_STRATEGIC, t)
		env.glow_hdr_threshold = lerpf(GLOW_HDR_THRESHOLD_CLOSE, GLOW_HDR_THRESHOLD_STRATEGIC, t)
		var fog_c := FOG_DENSITY_CLOSE_TEMPERATE if is_temp else FOG_DENSITY_CLOSE
		var fog_s := FOG_DENSITY_STRATEGIC_TEMPERATE if is_temp else FOG_DENSITY_STRATEGIC
		env.fog_density = lerpf(fog_c, fog_s, t)
		env.fog_sun_scatter = lerpf(0.28 if is_temp else 0.32, 0.14 if is_temp else 0.16, t)
		env.fog_aerial_perspective = lerpf(0.56 if is_temp else 0.52, 0.44 if is_temp else 0.40, t)
		var close_w := 1.0 - smoothstep(0.0, VOL_FOG_T_CUTOFF, t)
		# WHY: volumetric fog stays off at strategic zoom and lower presets to protect frame time.
		env.volumetric_fog_enabled = bool(cfg["volumetric_fog_allowed"]) and close_w > 0.01
		env.volumetric_fog_density = (VOL_FOG_DENSITY_CLOSE + haze * VOL_FOG_HAZE_EXTRA) * close_w
		env.volumetric_fog_emission_energy = (0.02 + haze * 0.06) * close_w
	if sun != null:
		var close_shadows := t < 0.45
		var split_key := "shadow_splits_close" if close_shadows else "shadow_splits_strategic"
		var splits := int(cfg[split_key])
		sun.directional_shadow_mode = _shadow_mode_for_splits(splits)
		# WHY: 0.64 split on 2-split strategic keeps the entire 40 m viewport inside crisp Split 0.
		sun.directional_shadow_split_1 = 0.14 if splits >= 4 else 0.64
		sun.directional_shadow_split_2 = 0.32
		sun.directional_shadow_split_3 = 0.58
		sun.directional_shadow_blend_splits = splits >= 4
		var dist_c := float(cfg["shadow_dist_close"])
		var dist_s := float(cfg["shadow_dist_strategic"])
		sun.directional_shadow_max_distance = lerpf(dist_c, dist_s, t)
		sun.shadow_bias = lerpf(
			float(cfg.get("shadow_bias_close", 0.018)),
			float(cfg.get("shadow_bias_strategic", 0.028)),
			t
		)
		sun.shadow_normal_bias = lerpf(
			float(cfg.get("shadow_normal_bias_close", 0.32)),
			float(cfg.get("shadow_normal_bias_strategic", 0.62)),
			t
		)


## Forces immediate re-application of the active GraphicsSettings preset to Environment and Sun.
static func refresh_graphics() -> void:
	var env := _env_ref.get_ref() as Environment if _env_ref != null else null
	var sun := _sun_ref.get_ref() as DirectionalLight3D if _sun_ref != null else null
	if env == null and sun == null:
		return
	var t := _last_t if _last_t >= 0.0 else Presentation.blend_t()
	var haze := maxf(_last_haze, 0.0)
	apply_presentation(env, sun, t, haze)


static func _shadow_mode_for_splits(splits: int) -> DirectionalLight3D.ShadowMode:
	if splits >= 4:
		return DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	if splits >= 2:
		return DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	return DirectionalLight3D.SHADOW_ORTHOGONAL


## Syncs the currently bound WorldEnvironment and Sun to the live Presentation blend and haze.
static func sync_presentation(blend_t := -1.0, battle_haze := 0.0) -> void:
	var t := Presentation.blend_t() if blend_t < 0.0 else clampf(blend_t, 0.0, 1.0)
	var haze := clampf(battle_haze, 0.0, 1.0)
	if absf(t - _last_t) < 0.002 and absf(haze - _last_haze) < 0.005:
		return
	var env := _env_ref.get_ref() as Environment if _env_ref != null else null
	var sun := _sun_ref.get_ref() as DirectionalLight3D if _sun_ref != null else null
	if env == null and sun == null:
		return
	_last_t = t
	_last_haze = haze
	apply_presentation(env, sun, t, haze)


## Clears cached weak references (used by tests between scenes).
static func clear_refs() -> void:
	_env_ref = null
	_sun_ref = null
	_biome = "desert"
	_time_of_day = TIME_DAY
	InfantryMaterials.set_biome(_biome)
	_last_t = -1.0
	_last_haze = -1.0
