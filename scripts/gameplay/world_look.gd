## Sky, sunlight, ACES filmic grading, bloom and volumetric haze driven by Presentation zoom_t/t.
## Supports both "desert" (midday arid) and "temperate" (Eastern-European late-afternoon overcast).
## Strategic (t=1): clean, neutral, light SSAO, subtle haze, tuned HDR bloom for VFX.
## Close (t=0): richer contrast, fuller SSAO, 4-split contact shadows, volumetric dust/haze.
class_name WorldLook
extends RefCounted

const SKY := "midday"
const SKY_TEMPERATE := "temperate"
const SUN_PITCH := -62.0
const SUN_YAW := 35.0
const SUN_PITCH_TEMPERATE := -36.0
const SUN_YAW_TEMPERATE := 48.0

const SSAO_INTENSITY_CLOSE := 2.35
const SSAO_INTENSITY_STRATEGIC := 1.15
const SSAO_RADIUS_CLOSE := 1.85
const SSAO_RADIUS_STRATEGIC := 1.15
const CONTRAST_CLOSE := 1.14
const CONTRAST_STRATEGIC := 1.05
const SATURATION_CLOSE_DESERT := 1.04
const SATURATION_STRATEGIC_DESERT := 0.95
const SATURATION_CLOSE_TEMPERATE := 0.92
const SATURATION_STRATEGIC_TEMPERATE := 0.84
const BRIGHTNESS_CLOSE := 0.97
const BRIGHTNESS_STRATEGIC := 0.99
const GLOW_INTENSITY_CLOSE := 0.86
const GLOW_INTENSITY_STRATEGIC := 0.62
const GLOW_BLOOM_CLOSE := 0.22
const GLOW_BLOOM_STRATEGIC := 0.14
const GLOW_HDR_THRESHOLD_CLOSE := 1.08
const GLOW_HDR_THRESHOLD_STRATEGIC := 1.18
const FOG_DENSITY_CLOSE := 0.0038
const FOG_DENSITY_STRATEGIC := 0.0014
const FOG_DENSITY_CLOSE_TEMPERATE := 0.0046
const FOG_DENSITY_STRATEGIC_TEMPERATE := 0.0019
const VOL_FOG_T_CUTOFF := 0.55
const VOL_FOG_DENSITY_CLOSE := 0.011
const VOL_FOG_HAZE_EXTRA := 0.016
const SHADOW_DIST_CLOSE := 42.0
const SHADOW_DIST_STRATEGIC := 92.0

static var _env_ref: WeakRef
static var _sun_ref: WeakRef
static var _biome: String = "desert"
static var _last_t := -1.0
static var _last_haze := -1.0


static func current_biome() -> String:
	return _biome


static func apply(env: Environment, sun: DirectionalLight3D, biome: String = "desert") -> void:
	_env_ref = weakref(env)
	_sun_ref = weakref(sun)
	_biome = biome if biome == "temperate" else "desert"
	InfantryMaterials.set_biome(_biome)
	_last_t = -1.0
	_last_haze = -1.0
	var is_temp := _biome == "temperate"
	var sky_key := SKY_TEMPERATE if is_temp else SKY
	var path := str(ModelLibrary.manifest().get("skies", {}).get(sky_key, ""))
	if path == "" or not ResourceLoader.exists(path):
		path = str(ModelLibrary.manifest().get("skies", {}).get(SKY, ""))
	if path != "" and ResourceLoader.exists(path):
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(path)
		env.sky = Sky.new()
		env.sky.sky_material = pano
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.78 if is_temp else 0.90
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.96 if is_temp else 1.00
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssil_enabled = false
	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_strength = 0.95
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.adjustment_enabled = true
	env.fog_enabled = true
	env.fog_light_color = Color(0.58, 0.63, 0.60) if is_temp else Color(0.88, 0.83, 0.75)
	env.fog_sky_affect = 0.24 if is_temp else 0.18
	env.volumetric_fog_albedo = Color(0.64, 0.67, 0.64) if is_temp else Color(0.90, 0.83, 0.72)
	env.volumetric_fog_emission = Color(0.14, 0.12, 0.10) if is_temp else Color(0.24, 0.14, 0.06)
	env.volumetric_fog_anisotropy = 0.55
	env.volumetric_fog_length = 48.0
	env.volumetric_fog_detail_spread = 1.6
	env.volumetric_fog_sky_affect = 0.22
	sun.rotation = Vector3(
		deg_to_rad(SUN_PITCH_TEMPERATE if is_temp else SUN_PITCH),
		deg_to_rad(SUN_YAW_TEMPERATE if is_temp else SUN_YAW),
		0.0
	)
	sun.light_color = Color(0.95, 0.90, 0.82) if is_temp else Color(1.0, 0.94, 0.84)
	sun.light_energy = 1.24 if is_temp else 1.42
	sun.light_angular_distance = 1.8 if is_temp else 0.65
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_split_1 = 0.35
	sun.directional_shadow_blend_splits = true
	apply_presentation(env, sun, Presentation.blend_t(), 0.0)


## Applies dual-scale post-processing and shadow settings for blend t and battle haze [0, 1].
static func apply_presentation(
	env: Environment, sun: DirectionalLight3D, blend_t: float, battle_haze := 0.0
) -> void:
	var t := clampf(blend_t, 0.0, 1.0)
	var haze := clampf(battle_haze, 0.0, 1.0)
	var is_temp := _biome == "temperate"
	if env != null:
		env.ssao_intensity = lerpf(SSAO_INTENSITY_CLOSE, SSAO_INTENSITY_STRATEGIC, t)
		env.ssao_radius = lerpf(SSAO_RADIUS_CLOSE, SSAO_RADIUS_STRATEGIC, t)
		env.ssao_power = lerpf(1.75, 1.35, t)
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
		env.fog_sun_scatter = lerpf(0.38 if is_temp else 0.42, 0.18 if is_temp else 0.22, t)
		env.fog_aerial_perspective = lerpf(0.82 if is_temp else 0.76, 0.56 if is_temp else 0.48, t)
		var close_w := 1.0 - smoothstep(0.0, VOL_FOG_T_CUTOFF, t)
		# WHY: volumetric fog stays off at strategic zoom to preserve strategic frame time.
		env.volumetric_fog_enabled = close_w > 0.01
		env.volumetric_fog_density = (VOL_FOG_DENSITY_CLOSE + haze * VOL_FOG_HAZE_EXTRA) * close_w
		env.volumetric_fog_emission_energy = (0.14 + haze * 0.26) * close_w
	if sun != null:
		var close_shadows := t < 0.45
		sun.directional_shadow_mode = (
			DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			if close_shadows
			else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
		)
		sun.directional_shadow_split_1 = 0.12 if close_shadows else 0.35
		sun.directional_shadow_split_2 = 0.28
		sun.directional_shadow_split_3 = 0.55
		sun.directional_shadow_blend_splits = close_shadows
		sun.directional_shadow_max_distance = lerpf(SHADOW_DIST_CLOSE, SHADOW_DIST_STRATEGIC, t)
		sun.shadow_bias = lerpf(0.012, 0.04, t)
		sun.shadow_normal_bias = lerpf(0.28, 1.2, t)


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
	InfantryMaterials.set_biome(_biome)
	_last_t = -1.0
	_last_haze = -1.0
