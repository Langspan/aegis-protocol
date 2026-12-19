## Sky, sunlight and haze for the battlefield. The midday desert look won the
## look prototype (prototypes/look/BRIEF.md): hard sun, real sky, light haze.
class_name WorldLook
extends RefCounted

const SKY := "midday"
const SUN_PITCH := -62.0
const SUN_YAW := 35.0


static func apply(env: Environment, sun: DirectionalLight3D) -> void:
	var path := str(ModelLibrary.manifest().get("skies", {}).get(SKY, ""))
	if path != "" and ResourceLoader.exists(path):
		var pano := PanoramaSkyMaterial.new()
		pano.panorama = load(path)
		env.sky = Sky.new()
		env.sky.sky_material = pano
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.92
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.02
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_intensity = 1.65
	env.ssao_radius = 1.4
	env.ssil_enabled = true
	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_intensity = 0.55
	env.glow_strength = 0.85
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.15
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.09
	env.adjustment_saturation = 1.06
	env.adjustment_brightness = 0.99
	env.fog_enabled = true
	env.fog_density = 0.0022
	env.fog_light_color = Color(0.91, 0.85, 0.76)
	env.fog_sun_scatter = 0.28
	env.fog_sky_affect = 0.18
	env.fog_aerial_perspective = 0.65
	sun.rotation = Vector3(deg_to_rad(SUN_PITCH), deg_to_rad(SUN_YAW), 0.0)
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = 1.45
	sun.light_angular_distance = 0.55
	sun.shadow_enabled = true
	sun.directional_shadow_blend_splits = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
