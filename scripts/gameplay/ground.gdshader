shader_type spatial;

// Dual-biome ground: desert (sand, cracked earth, desert rock, oasis water) or
// temperate Eastern-European (mottled dark grass/earth, muddy tracks, forest floor, dark ponds).
// The mask texture has one pixel per map cell (r=patch, g=rock/woods, b=water).
uniform sampler2D mask : filter_linear;
uniform sampler2D base_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D base_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D patch_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float tiles = 16.0;
uniform float biome_temperate = 0.0;

void fragment() {
	vec3 m = texture(mask, UV).rgb;
	vec2 tuv = UV * tiles;
	// WHY: broad low-frequency mottling breaks up tile repetition across both desert and temperate maps.
	float broad_a = texture(base_tex, UV * tiles * 0.17).r;
	float broad_b = texture(patch_tex, UV * tiles * 0.11 + vec2(0.37, 0.61)).g;
	float mottle = smoothstep(0.28, 0.74, broad_a * 0.6 + broad_b * 0.4);

	vec3 desert_base = texture(base_tex, tuv).rgb * mix(0.72, 0.92, broad_a) * vec3(1.0, 0.94, 0.86);
	vec3 temp_grass = texture(base_tex, tuv).rgb * vec3(0.72, 0.78, 0.64);
	vec3 temp_mud = texture(patch_tex, tuv * 1.15).rgb * vec3(0.68, 0.64, 0.54);
	vec3 temp_base = mix(temp_grass, temp_mud, mottle * 0.42) * mix(0.78, 1.04, broad_a);
	vec3 base_col = mix(desert_base, temp_base, biome_temperate);

	vec3 patch_col = texture(patch_tex, tuv * 1.5).rgb * mix(vec3(1.0), vec3(0.72, 0.66, 0.58), biome_temperate);
	vec3 rock_col = texture(rock_tex, tuv * 0.65).rgb * mix(vec3(1.0), vec3(0.62, 0.66, 0.56), biome_temperate);

	vec3 col = mix(base_col, patch_col, m.r * mix(0.90, 0.82, biome_temperate));
	col = mix(col, rock_col, m.g * mix(0.85, 0.88, biome_temperate));
	float water = smoothstep(0.35, 0.65, m.b);
	vec3 water_col = mix(vec3(0.06, 0.20, 0.22), vec3(0.05, 0.10, 0.11), biome_temperate);
	col = mix(col, water_col, water);

	// Grounded military desaturation so HDR VFX and saturated tactical markers read first.
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	float sat = mix(0.76, 0.68, biome_temperate);
	col = mix(vec3(luma), col, mix(sat, 0.84, water));
	ALBEDO = col;
	NORMAL_MAP = texture(base_normal, tuv).rgb;
	NORMAL_MAP_DEPTH = (1.0 - water) * mix(1.0, 1.15, biome_temperate);
	ROUGHNESS = mix(mix(0.93, 0.95, biome_temperate), 0.08, water);
	SPECULAR = mix(mix(0.32, 0.18, biome_temperate), 0.88, water);
}
