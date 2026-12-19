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
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.ssao_enabled = true
	env.ssao_intensity = 1.5
	env.ssil_enabled = true
	env.glow_enabled = true
	env.glow_bloom = 0.05
	env.fog_enabled = true
	env.fog_density = 0.0015
	env.fog_light_color = Color(0.85, 0.83, 0.78)
	env.fog_sky_affect = 0.15
	env.fog_aerial_perspective = 0.6
	sun.rotation = Vector3(deg_to_rad(SUN_PITCH), deg_to_rad(SUN_YAW), 0.0)
	sun.light_color = Color(1.0, 0.96, 0.88)
	sun.light_energy = 1.35
	sun.light_angular_distance = 0.5
	sun.shadow_enabled = true
