shader_type spatial;

uniform sampler2D mask : filter_linear;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D dirt_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float tiles = 16.0;

void fragment() {
	vec3 m = texture(mask, UV).rgb;
	vec2 tuv = UV * tiles;
	vec3 grass = texture(grass_tex, tuv).rgb * vec3(0.9, 1.0, 0.85);
	vec3 dirt = texture(dirt_tex, tuv).rgb;
	vec3 rock = texture(rock_tex, tuv * 0.5).rgb;
	vec3 col = mix(grass, dirt, m.r);
	col = mix(col, rock, m.g * 0.85);
	col = mix(col, vec3(0.08, 0.2, 0.25), m.b);
	ALBEDO = col;
	ROUGHNESS = 0.95;
}
