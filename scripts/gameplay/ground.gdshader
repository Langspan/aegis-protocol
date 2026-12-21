shader_type spatial;

// Dual-biome ground: desert (sand, gravel, cracked earth, desert rock, oasis water) or
// temperate Eastern-European (organic meadow grass, packed earth, weathered gravel, forest floor).
// mask: r=oil-pad dirt/gravel, g=rock/woods, b=water depth, a=bank contact shadow.
// site_mask: r=graded haul roads/tracks, g=compacted base/oil aprons, b=gravel shoulders, a=drainage swales.
uniform sampler2D mask : filter_linear;
uniform sampler2D site_mask : hint_default_black, filter_linear;
uniform sampler2D base_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D base_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D base_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D patch_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D patch_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D patch_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D gravel_rough : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float tiles = 16.0;
uniform float biome_temperate = 0.0;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(p);
		p = rot * p * 2.07 + vec2(13.7, 7.3);
		amp *= 0.5;
	}
	return v;
}

vec2 rot_uv(vec2 uv, float ang) {
	float c = cos(ang);
	float s = sin(ang);
	return mat2(vec2(c, -s), vec2(s, c)) * uv;
}

// Dual rotated sample eliminates tile seams and directional streaks at 4 m and 40 m.
vec3 sample_natural(sampler2D tex, vec2 uv, float blend_w) {
	vec3 a = texture(tex, uv).rgb;
	vec3 b = texture(tex, rot_uv(uv * 0.67 + vec2(0.31, 0.57), 0.78)).rgb;
	return mix(a, b, blend_w);
}

void fragment() {
	vec4 m = texture(mask, UV);
	vec4 site = texture(site_mask, UV);
	vec2 tuv = UV * tiles;

	// Multi-scale organic noise drives natural grass, packed dirt, and gravel variation.
	float n_macro = fbm(UV * 11.5);
	float n_mid = fbm(UV * 29.0 + vec2(4.2, 9.1));
	float n_detail = fbm(UV * 68.0 + vec2(1.7, 5.3));
	float rot_blend = smoothstep(0.25, 0.75, n_mid);
	// Desert biome: warm rippled sand + gravel scatter + dry drainage swales breaking up repetition.
	vec3 desert_sand = sample_natural(base_tex, tuv, rot_blend * 0.45) * mix(0.76, 0.94, n_macro) * vec3(1.0, 0.94, 0.86);
	vec3 desert_gravel = sample_natural(gravel_tex, tuv * 1.45, rot_blend * 0.5) * vec3(0.92, 0.84, 0.72);
	vec3 desert_silt = sample_natural(patch_tex, tuv * 1.25, rot_blend * 0.5) * vec3(0.84, 0.75, 0.63);
	float desert_grv_w = smoothstep(0.54, 0.82, n_macro * 0.65 + n_mid * 0.35) * 0.32;
	vec3 desert_base = mix(desert_sand, desert_gravel, desert_grv_w);
	float drain_w = smoothstep(0.20, 0.82, site.a + (n_mid - 0.5) * 0.28) * (1.0 - m.g);
	desert_base = mix(desert_base, mix(desert_silt, desert_gravel * 0.90, n_detail), drain_w * 0.42);
	// Temperate biome: natural muted meadow grass + dry earth + crushed gravel (zero stripes).
	vec3 temp_grass = sample_natural(base_tex, tuv * 1.12, rot_blend * 0.55) * vec3(0.84, 0.89, 0.76);
	vec3 temp_dirt = sample_natural(patch_tex, tuv * 1.35, rot_blend * 0.55) * vec3(0.76, 0.70, 0.59);
	vec3 temp_gravel = sample_natural(gravel_tex, tuv * 1.85, rot_blend * 0.55) * vec3(0.80, 0.77, 0.71);
	float dirt_field = smoothstep(0.42, 0.74, n_macro * 0.62 + n_mid * 0.38) * 0.38;
	float gravel_field = smoothstep(0.56, 0.84, n_mid * 0.55 + n_detail * 0.45) * 0.24;
	vec3 temp_base = mix(mix(temp_grass, temp_dirt, dirt_field), temp_gravel, gravel_field);
	temp_base = mix(temp_base, temp_dirt * 0.92, drain_w * 0.22);
	// Gentle broad cloud-shadow / soil moisture modulation (never dark smears).
	temp_base *= mix(0.88, 1.08, n_macro);
	vec3 base_col = mix(desert_base, temp_base, biome_temperate);

	// Operational site surfaces: compacted base aprons, gravel shoulders, and graded haul roads.
	float pad_noise = (n_mid - 0.5) * 0.38 + (n_detail - 0.5) * 0.18;
	float pad_mask = smoothstep(0.14, 0.78, m.r + pad_noise * smoothstep(0.02, 0.28, m.r));
	float apron_mask = smoothstep(0.16, 0.76, site.g + pad_noise * 0.45) * (1.0 - m.g);
	float shoulder_mask = smoothstep(0.14, 0.72, site.b + pad_noise * 0.40) * (1.0 - m.g);
	float road_core = smoothstep(0.24, 0.82, site.r + (n_detail - 0.5) * 0.16) * (1.0 - m.g);
	// Subtle dual wheel-track compaction ruts along graded haul routes.
	float rut_band = smoothstep(0.32, 0.56, site.r) * (1.0 - smoothstep(0.68, 0.88, site.r));
	float track_ruts = rut_band * (0.65 + 0.35 * n_detail);

	vec3 desert_pad = sample_natural(patch_tex, tuv * 1.45, rot_blend * 0.5) * vec3(0.95, 0.90, 0.84);
	vec3 temp_pad = mix(temp_dirt * 0.94, temp_gravel * 0.96, smoothstep(0.32, 0.72, n_detail * 0.6 + n_mid * 0.4));
	vec3 patch_col = mix(desert_pad, temp_pad, biome_temperate);
	vec3 gravel_col = mix(desert_gravel * 0.96, temp_gravel * 0.95, biome_temperate);
	vec3 road_col = mix(
		mix(desert_silt * 0.88, desert_gravel * 0.86, 0.48),
		mix(temp_dirt * 0.86, temp_gravel * 0.90, 0.55),
		biome_temperate
	);
	road_col *= mix(1.0, 0.84, track_ruts * 0.75);

	vec3 rock_col = sample_natural(rock_tex, tuv * 0.75, rot_blend * 0.45) * mix(vec3(1.0), vec3(0.74, 0.77, 0.67), biome_temperate);

	vec3 col = mix(base_col, gravel_col, shoulder_mask * mix(0.62, 0.56, biome_temperate));
	col = mix(col, mix(patch_col, gravel_col, 0.42), apron_mask * mix(0.66, 0.60, biome_temperate));
	col = mix(col, road_col, road_core * mix(0.74, 0.70, biome_temperate));
	col = mix(col, patch_col, pad_mask * mix(0.82, 0.76, biome_temperate));
	col = mix(col, rock_col, m.g * mix(0.85, 0.82, biome_temperate));

	// Steep riverbank mud/gravel rim + shallow-to-deep river depth gradient (never implies a ford).
	float bank_w = smoothstep(0.06, 0.32, m.b) * (1.0 - smoothstep(0.36, 0.52, m.b));
	float wet_rim = smoothstep(0.22, 0.42, m.b) * (1.0 - smoothstep(0.44, 0.56, m.b));
	vec3 bank_col = mix(vec3(0.44, 0.38, 0.29), vec3(0.23, 0.21, 0.17), biome_temperate);
	bank_col *= mix(0.78, 1.08, n_detail);
	bank_col *= mix(1.0, 0.68, wet_rim);
	col = mix(col, bank_col, clamp(bank_w * 0.88 + m.a * 0.46, 0.0, 0.92));
	col *= mix(1.0, 0.70, m.a * (1.0 - smoothstep(0.42, 0.62, m.b)));

	float water = smoothstep(0.36, 0.54, m.b);
	float depth_t = smoothstep(0.50, 0.90, m.b);
	vec3 shallow_col = mix(vec3(0.08, 0.19, 0.18), vec3(0.055, 0.105, 0.095), biome_temperate);
	vec3 deep_col = mix(vec3(0.022, 0.085, 0.115), vec3(0.018, 0.048, 0.065), biome_temperate);
	vec3 water_col = mix(shallow_col, deep_col, depth_t) * mix(0.88, 1.08, n_mid);
	col = mix(col, water_col, water);

	// Grounded military desaturation so HDR VFX and saturated tactical markers read first.
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	float sat = mix(0.78, 0.76, biome_temperate);
	col = mix(vec3(luma), col, mix(sat, 0.92, water));

	// Blended surface normal across grass/sand, compacted haul roads, gravel shoulders, and water.
	vec3 n_base = texture(base_normal, tuv * mix(1.0, 1.12, biome_temperate)).rgb;
	vec3 n_patch = texture(patch_normal, tuv * 1.35).rgb;
	vec3 n_gravel = texture(gravel_normal, tuv * 1.85).rgb;
	float grv_n_w = clamp(
		gravel_field * biome_temperate + shoulder_mask * 0.62 + (pad_mask * 0.48 + bank_w * 0.55) * biome_temperate,
		0.0,
		0.85
	);
	float compact_w = clamp(
		pad_mask * 0.65 + road_core * 0.72 + apron_mask * 0.55 + drain_w * 0.35 + dirt_field * biome_temperate + bank_w * 0.45,
		0.0,
		0.88
	);
	vec3 n_mix = mix(n_base, n_patch, compact_w);
	n_mix = mix(n_mix, n_gravel, grv_n_w);
	vec3 n_water_a = texture(base_normal, tuv * 2.6 + vec2(TIME * 0.024, -TIME * 0.016)).rgb;
	vec3 n_water_b = texture(base_normal, rot_uv(tuv * 3.9, 0.92) + vec2(-TIME * 0.018, TIME * 0.022)).rgb;
	vec3 n_water = mix(n_water_a, n_water_b, 0.5);
	n_mix = mix(n_mix, mix(vec3(0.5, 0.5, 1.0), n_water, 0.42), water);

	// Real PBR terrain roughness blended across loose sand, compacted tracks, gravel shoulders & wet banks.
	float r_base = mix(0.88, 0.97, texture(base_rough, tuv * mix(1.0, 1.12, biome_temperate)).r);
	float r_patch = mix(0.74, 0.92, texture(patch_rough, tuv * 1.35).r);
	float r_gravel = mix(0.78, 0.94, texture(gravel_rough, tuv * 1.85).r);
	float land_rough = mix(r_base, r_gravel, clamp(shoulder_mask * 0.70 + gravel_field * 0.45, 0.0, 0.85));
	land_rough = mix(land_rough, r_patch, clamp(pad_mask * 0.68 + apron_mask * 0.58 + drain_w * 0.35, 0.0, 0.85));
	land_rough = mix(land_rough, clamp(r_patch - 0.09, 0.68, 0.86), clamp(road_core * 0.78 + track_ruts * 0.35, 0.0, 0.90));
	land_rough = mix(land_rough, 0.56, wet_rim);
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float water_rough = mix(0.36, 0.22, depth_t) + (1.0 - ndotv) * 0.14;
	float water_spec = mix(0.18, 0.28, depth_t) * mix(0.68, 1.0, ndotv);
	float land_spec = mix(mix(0.30, 0.20, biome_temperate), 0.38, clamp(road_core * 0.6 + wet_rim * 0.8, 0.0, 1.0));

	ALBEDO = col;
	NORMAL_MAP = n_mix;
	NORMAL_MAP_DEPTH = mix(mix(0.95, 1.05, biome_temperate), 0.52, water);
	ROUGHNESS = mix(land_rough, clamp(water_rough, 0.18, 0.55), water);
	SPECULAR = mix(land_spec, water_spec, water);
}
