shader_type spatial;

// Desert ground: sand everywhere, cracked earth around oil wells, rock on ridges,
// water in oases. The mask texture has one pixel per map cell (r=patch, g=rock, b=water).
uniform sampler2D mask : filter_linear;
uniform sampler2D base_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D base_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D patch_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float tiles = 16.0;

void fragment() {
	vec3 m = texture(mask, UV).rgb;
	vec2 tuv = UV * tiles;
	// WHY: a second, much larger sample of the sand hides the repeating tile pattern.
	float broad = texture(base_tex, UV * tiles * 0.17).r;
	vec3 sand = texture(base_tex, tuv).rgb * mix(0.72, 0.92, broad) * vec3(1.0, 0.94, 0.86);
	vec3 patch = texture(patch_tex, tuv * 1.5).rgb;
	vec3 rock = texture(rock_tex, tuv * 0.5).rgb;
	vec3 col = mix(sand, patch, m.r * 0.9);
	col = mix(col, rock, m.g * 0.85);
	float water = smoothstep(0.35, 0.65, m.b);
	col = mix(col, vec3(0.06, 0.20, 0.22), water);
	// Slightly desaturate terrain so saturated team colors on units read first.
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(luma), col, mix(0.76, 0.86, water));
	ALBEDO = col;
	NORMAL_MAP = texture(base_normal, tuv).rgb;
	NORMAL_MAP_DEPTH = 1.0 - water;
	ROUGHNESS = mix(0.92, 0.08, water);
	SPECULAR = mix(0.5, 0.9, water);
}
