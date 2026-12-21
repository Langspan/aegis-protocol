shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic;
uniform sampler2D weave_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D camo_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D zone_mask_tex : filter_linear_mipmap_anisotropic;

uniform float weave_uv_scale = 26.0;
uniform float weave_strength = 0.34;
uniform float normal_strength = 1.0;
uniform vec3 dust_color : source_color = vec3(0.62, 0.54, 0.41);
uniform float woodland_mix : hint_range(0.0, 1.0) = 0.0;
uniform float preserve_skin : hint_range(0.0, 1.0) = 0.0;
uniform float national_mix : hint_range(0.0, 1.0) = 0.0;
uniform float camo_uv_scale = 5.5;
uniform vec3 helmet_color : source_color = vec3(0.30, 0.34, 0.26);
uniform float helmet_camo_mix : hint_range(0.0, 1.0) = 0.45;
uniform vec3 kit_color : source_color = vec3(0.36, 0.36, 0.28);
uniform float kit_camo_mix : hint_range(0.0, 1.0) = 0.18;
uniform vec3 boot_color : source_color = vec3(0.16, 0.15, 0.14);
uniform float civilian_mix : hint_range(0.0, 1.0) = 0.0;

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

	if (national_mix > 0.001) {
		vec4 zones = texture(zone_mask_tex, UV);
		float helmet_m = zones.r;
		float kit_m = zones.g;
		float boot_m = zones.b;
		float upper_m = smoothstep(0.50, 0.75, zones.a);

		vec3 camo = texture(camo_tex, UV * camo_uv_scale).rgb;
		if (civilian_mix > 0.001) {
			// Per-soldier irregular jacket and trouser mix (linear RGB) for Basij militia squads.
			float s = gear_variation.w;
			vec3 j_col = s < 0.25 ? vec3(0.085, 0.105, 0.048) : (
				s < 0.50 ? vec3(0.210, 0.165, 0.092) : (
					s < 0.75 ? vec3(0.042, 0.046, 0.050) : vec3(0.125, 0.082, 0.048)
				)
			);
			float st = fract(s + 0.37);
			vec3 t_col = st < 0.25 ? vec3(0.036, 0.040, 0.045) : (
				st < 0.50 ? vec3(0.075, 0.092, 0.044) : (
					st < 0.75 ? vec3(0.048, 0.068, 0.096) : vec3(0.165, 0.135, 0.082)
				)
			);
			float twill = dot(camo, vec3(0.299, 0.587, 0.114));
			vec3 civ = mix(t_col, j_col, upper_m) * mix(0.86, 1.16, clamp(twill * 2.2, 0.0, 1.0));
			camo = mix(camo, civ, civilian_mix);
		}

		float base_lum = dot(alb, vec3(0.299, 0.587, 0.114));
		float detail = mix(0.76, 1.14, clamp(tex_ao * 0.72 + base_lum * 0.55, 0.0, 1.0));
		vec3 cloth_col = camo * detail;
		vec3 kit_col = mix(kit_color, camo * 0.92, kit_camo_mix) * mix(0.72, 1.12, tex_ao);
		vec3 helm_col = mix(helmet_color, camo * 0.95, helmet_camo_mix) * mix(0.74, 1.10, tex_ao);
		vec3 b_col = boot_color * mix(0.68, 1.15, clamp(tex_ao * 0.8 + base_lum * 0.4, 0.0, 1.0));

		vec3 nat_col = cloth_col;
		nat_col = mix(nat_col, kit_col, kit_m);
		nat_col = mix(nat_col, helm_col, helmet_m);
		nat_col = mix(nat_col, b_col, boot_m);

		float skin_guard = 0.0;
		if (preserve_skin > 0.5) {
			skin_guard = smoothstep(0.04, 0.14, alb.r - alb.g)
				* smoothstep(0.04, 0.12, alb.r - alb.b)
				* smoothstep(0.18, 0.30, alb.r);
		}
		alb = mix(alb, nat_col, national_mix * (1.0 - skin_guard));
	} else if (woodland_mix > 0.001) {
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
