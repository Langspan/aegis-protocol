shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, sss_mode_skin;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_mask_tex : filter_linear_mipmap_anisotropic;
uniform sampler2D pore_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;

uniform float pore_uv_scale = 22.0;
uniform float pore_strength = 0.18;
uniform float normal_strength = 0.90;
uniform float sss_strength = 0.24;
uniform float ao_strength = 0.92;
uniform vec3 dirt_color : source_color = vec3(0.44, 0.36, 0.26);

instance uniform vec4 skin_variation = vec4(0.0, 0.0, 0.0, 0.25);
instance uniform vec4 weather_variation = vec4(0.15, 0.20, 0.25, 0.0);

vec3 blend_rnm(vec3 n1, vec3 n2) {
	vec3 t = n1 + vec3(0.0, 0.0, 1.0);
	vec3 u = n2 * vec3(-1.0, -1.0, 1.0);
	return normalize(t * dot(t, u) - u * t.z);
}

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec3 base_alb = texture(albedo_tex, UV).rgb;
	vec4 orm_mask = texture(orm_mask_tex, UV);
	float cavity_ao = orm_mask.r;
	float base_rough = orm_mask.g;
	float stubble_mask = orm_mask.b;
	float skin_mask = orm_mask.a;

	float melanin = clamp(skin_variation.x, -0.25, 0.95);
	float warmth = clamp(skin_variation.y, -0.15, 0.18);
	float stubble_amt = clamp(skin_variation.z, 0.0, 1.0);
	float age_contrast = clamp(skin_variation.w, 0.0, 1.0);

	float dirt_amt = clamp(weather_variation.x, 0.0, 1.0);
	float sweat_amt = clamp(weather_variation.y, 0.0, 1.0);
	float hair_shade = clamp(weather_variation.z, 0.0, 1.0);
	float seed_off = weather_variation.w;

	// Physically plausible melanin tone curve: natural fair -> olive/tan -> deep umber/espresso (no neon orange).
	vec3 col = base_alb;
	if (skin_mask > 0.01) {
		vec3 skin_col = col;
		float luma = dot(skin_col, vec3(0.299, 0.587, 0.114));
		if (melanin >= 0.0) {
			vec3 desat = mix(vec3(luma), skin_col, mix(1.0, 0.76, melanin));
			vec3 mel_tint = mix(vec3(1.0), vec3(0.32, 0.24, 0.18), melanin);
			skin_col = desat * mel_tint;
		} else {
			float fair = -melanin;
			skin_col = mix(skin_col, mix(vec3(luma), skin_col, 0.90) * vec3(1.08, 1.09, 1.11), fair);
		}
		// Subtle ruddy/olive undertone variation without oversaturating red channel.
		skin_col.r *= 1.0 + warmth * 0.22;
		skin_col.g *= 1.0 + warmth * 0.04;
		skin_col.b *= 1.0 - warmth * 0.14;
		col = mix(col, skin_col, skin_mask);
	}

	// Hair shade variation on buzzcut hair & stubble.
	vec3 beard_col = mix(vec3(0.055, 0.042, 0.032), vec3(0.24, 0.19, 0.14), hair_shade);
	col = mix(mix(col, beard_col * 1.25, 0.35), col, skin_mask);

	// Per-soldier stubble / short combat beard mask with fine dermal follicle frequency.
	float fine_fol = value_noise(UV * 340.0 + vec2(seed_off * 11.3, seed_off * 7.1));
	float stubble_cov = clamp(stubble_mask * stubble_amt * (0.64 + 0.44 * fine_fol), 0.0, 0.86);
	col = mix(col, mix(col * 0.44, beard_col, 0.62), stubble_cov);

	// Per-soldier asymmetric combat dirt / desert dust smudges on cheeks, brow, and jaw.
	float n_macro = value_noise(UV * 6.5 + vec2(seed_off * 3.7, seed_off * 5.9));
	float n_med = value_noise(UV * 19.0 + vec2(seed_off * 9.1, -seed_off * 4.3));
	float dirt_pat = smoothstep(0.42, 0.78, n_macro * 0.65 + n_med * 0.35);
	float dirt_cov = clamp(dirt_pat * dirt_amt * 0.58 * skin_mask, 0.0, 0.55);
	col = mix(col, dirt_color * (0.72 + 0.35 * n_med), dirt_cov);

	// Macro face normal + tiled dermal micro-pore normal via RNM.
	vec3 macro_n = texture(normal_tex, UV).xyz * 2.0 - 1.0;
	macro_n.xy *= normal_strength * (0.90 + 0.35 * age_contrast);
	macro_n = normalize(macro_n);

	vec3 pore_n = texture(pore_normal_tex, UV * pore_uv_scale).xyz * 2.0 - 1.0;
	pore_n.xy *= pore_strength * skin_mask * (1.0 + 0.35 * stubble_cov);
	pore_n = normalize(pore_n);

	vec3 final_n = blend_rnm(macro_n, pore_n);
	NORMAL_MAP = final_n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;

	// Roughness: oily T-zone (~0.40) / drier cheeks (~0.66) + subtle sweat sheen + matte beard & desert dust.
	float tzone_sweat = clamp(1.0 - smoothstep(0.32, 0.62, base_rough), 0.0, 1.0);
	float rough = (base_rough + 0.05) - sweat_amt * (0.07 + 0.09 * tzone_sweat) * skin_mask;
	rough = mix(rough, 0.86, stubble_cov * 0.78);
	rough = mix(rough, 0.92, dirt_cov * 0.85);

	float ao = mix(1.0, cavity_ao, ao_strength * (0.88 + 0.28 * age_contrast));

	ALBEDO = col;
	METALLIC = 0.0;
	ROUGHNESS = clamp(rough, 0.34, 0.95);
	SPECULAR = mix(0.30, 0.44, sweat_amt * skin_mask * (1.0 - dirt_cov));
	AO = ao;
	AO_LIGHT_AFFECT = 0.72;

	// Physically restrained Godot 4 skin subsurface scattering + subtle warm terminator wrap.
	float sss_mask = skin_mask * (1.0 - stubble_cov * 0.55) * (1.0 - dirt_cov * 0.55);
	SSS_STRENGTH = sss_strength * sss_mask;
	SSS_TRANSMITTANCE_COLOR = vec4(0.78, 0.26, 0.16, 1.0);
	SSS_TRANSMITTANCE_DEPTH = 0.032;
	SSS_TRANSMITTANCE_BOOST = 0.10;
	BACKLIGHT = vec3(0.055, 0.018, 0.009) * sss_mask;
}
