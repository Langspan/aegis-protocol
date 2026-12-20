shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic;
uniform sampler2D weave_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;

uniform float weave_uv_scale = 26.0;
uniform float weave_strength = 0.34;
uniform float normal_strength = 1.0;
uniform vec3 dust_color : source_color = vec3(0.62, 0.54, 0.41);
uniform float woodland_mix : hint_range(0.0, 1.0) = 0.0;
uniform float preserve_skin : hint_range(0.0, 1.0) = 0.0;

instance uniform vec4 gear_variation = vec4(0.35, 0.0, 0.0, 0.0);

varying float v_ao;
varying float v_height;
varying float v_cloth;

vec3 blend_rnm(vec3 n1, vec3 n2) {
	vec3 t = n1 + vec3(0.0, 0.0, 1.0);
	vec3 u = n2 * vec3(-1.0, -1.0, 1.0);
	return normalize(t * dot(t, u) - u * t.z);
}

void vertex() {
	v_ao = COLOR.r;
	v_height = COLOR.g;
	v_cloth = COLOR.b;
}

void fragment() {
	vec3 alb = texture(albedo_tex, UV).rgb;
	vec3 orm = texture(orm_tex, UV).rgb;
	float tex_ao = orm.r;
	float rough = orm.g;
	float metal = orm.b;

	float dust_amt = clamp(gear_variation.x, 0.0, 1.0);
	float bleach = clamp(gear_variation.y, -0.10, 0.14);
	float rough_shift = clamp(gear_variation.z, -0.08, 0.12);

	if (woodland_mix > 0.001) {
		// Remap warm desert OCP tan into muted green-dominant Temperate OCP/woodland olive tones.
		vec3 woodland = vec3(
			alb.r * 0.24 + alb.g * 0.19 + alb.b * 0.05,
			alb.r * 0.23 + alb.g * 0.36 + alb.b * 0.09,
			alb.r * 0.09 + alb.g * 0.17 + alb.b * 0.26
		);
		float skin_guard = 0.0;
		if (preserve_skin > 0.5) {
			skin_guard = smoothstep(0.06, 0.16, alb.r - alb.g) * smoothstep(0.05, 0.14, alb.b);
		}
		float cloth_weight = preserve_skin > 0.5 ? (1.0 - skin_guard) : mix(0.84, 1.0, v_cloth);
		alb = mix(alb, woodland, woodland_mix * cloth_weight);
	}

	// Subtle per-soldier sun-bleach / dye batch variation on cloth so squads feel lived-in.
	alb *= 1.0 + bleach * v_cloth;

	// Height-based desert dust & grime gradient: heaviest on boots & lower shins, light on knees.
	float boot_grad = 1.0 - smoothstep(0.02, 0.24, v_height);
	float knee_grad = exp(-pow((v_height - 0.29) / 0.075, 2.0)) * 0.45;
	float dust_mask = clamp((boot_grad * 0.78 + knee_grad) * (0.55 + 0.65 * dust_amt), 0.0, 0.72);
	alb = mix(alb, dust_color, dust_mask);

	// Combine 2K baked 800k-tri gear normal with tiled ripstop fabric weave normal on cloth!
	vec3 macro_n = texture(normal_tex, UV).xyz * 2.0 - 1.0;
	macro_n.xy *= normal_strength;
	macro_n = normalize(macro_n);

	vec3 weave_n = texture(weave_normal_tex, UV * weave_uv_scale).xyz * 2.0 - 1.0;
	weave_n.xy *= weave_strength * v_cloth;
	weave_n = normalize(weave_n);

	vec3 final_n = blend_rnm(macro_n, weave_n);
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	ALBEDO = alb;
	METALLIC = clamp(metal * (1.0 - dust_mask), 0.0, 0.45);
	ROUGHNESS = clamp(mix(rough + rough_shift, 0.94, dust_mask * 0.85), 0.32, 0.97);
	SPECULAR = mix(0.45, 0.22, v_cloth * 0.6 + dust_mask * 0.4);
	AO = clamp(tex_ao * mix(0.75, 1.0, v_ao), 0.35, 1.0);
	AO_LIGHT_AFFECT = 0.60;
}
