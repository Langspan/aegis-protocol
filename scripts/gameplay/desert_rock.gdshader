shader_type spatial;

// Desert photogrammetry rock with subtle warm desert palette tint, per-instance
// color variation, and world-space sand blending at the base and upward ledges.
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec3 desert_tint : source_color = vec3(1.0, 0.9, 0.78);
uniform vec2 map_world_size = vec2(128.0, 128.0);
uniform float ground_tiles = 16.0;
uniform float blend_height = 0.68;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec3 v_tint;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_tint = COLOR.rgb;
}

void fragment() {
	vec3 rock_col = texture(albedo_tex, UV).rgb * desert_tint * v_tint;
	vec3 arm = texture(arm_tex, UV).rgb;
	vec2 sand_uv = (v_world_pos.xz / map_world_size) * ground_tiles;
	// WHY: match ground.gdshader sand tone so rock bases melt seamlessly into the desert floor.
	float broad = texture(sand_tex, sand_uv * 0.17).r;
	vec3 sand_col = texture(sand_tex, sand_uv).rgb * mix(0.72, 0.92, broad) * vec3(1.0, 0.94, 0.86);
	float noise = texture(sand_tex, v_world_pos.xz * 0.21).r;
	float h = v_world_pos.y + (noise - 0.5) * 0.28;
	float base_blend = 1.0 - smoothstep(-0.05, blend_height, h);
	float dust = smoothstep(0.64, 0.95, v_world_normal.y) * 0.24 * (0.65 + 0.35 * noise);
	float sand_mask = clamp(max(base_blend, dust), 0.0, 1.0);
	ALBEDO = mix(rock_col, sand_col, sand_mask);
	NORMAL_MAP = mix(texture(normal_tex, UV).rgb, texture(sand_normal, sand_uv).rgb, base_blend * 0.75);
	NORMAL_MAP_DEPTH = mix(1.0, 0.6, base_blend);
	ROUGHNESS = mix(clamp(arm.g, 0.68, 0.96), 0.93, sand_mask);
	METALLIC = 0.0;
	AO = mix(mix(0.42, 1.0, arm.r), 1.0, base_blend);
	AO_LIGHT_AFFECT = 0.55;
}
