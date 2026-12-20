shader_type spatial;
render_mode unshaded, fog_disabled, depth_test_disabled, depth_draw_never, cull_front;

// Smooth terrain fog-of-war and shroud overlay projected onto world XZ from the depth buffer.
// Fog texture encodes 0.0 = black shroud (unseen), 0.5 = grey fog (seen), 1.0 = visible.
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D fog_tex : filter_linear, repeat_disable;
uniform vec2 map_world_size = vec2(128.0, 128.0);
uniform vec2 map_cells = vec2(64.0, 64.0);

float sample_smooth_fog(vec2 uv) {
	vec2 texel = vec2(0.75) / map_cells;
	float c = texture(fog_tex, uv).r * 0.36;
	c += texture(fog_tex, uv + vec2(texel.x, 0.0)).r * 0.11;
	c += texture(fog_tex, uv - vec2(texel.x, 0.0)).r * 0.11;
	c += texture(fog_tex, uv + vec2(0.0, texel.y)).r * 0.11;
	c += texture(fog_tex, uv - vec2(0.0, texel.y)).r * 0.11;
	c += texture(fog_tex, uv + vec2(texel.x, texel.y)).r * 0.05;
	c += texture(fog_tex, uv + vec2(-texel.x, texel.y)).r * 0.05;
	c += texture(fog_tex, uv + vec2(texel.x, -texel.y)).r * 0.05;
	c += texture(fog_tex, uv + vec2(-texel.x, -texel.y)).r * 0.05;
	return c;
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).x;
	if (depth <= 0.00001) {
		discard;
	}
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth);
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	vec4 world = INV_VIEW_MATRIX * vec4(view.xyz, 1.0);
	// WHY: keep high-flying aircraft crisp above the ground fog layer.
	float height_fade = 1.0 - smoothstep(4.2, 6.4, world.y);
	if (height_fade <= 0.001) {
		discard;
	}
	vec2 uv = world.xz / map_world_size;
	vec2 edge_dist = max(vec2(0.0) - uv, uv - vec2(1.0));
	float outside = max(edge_dist.x, edge_dist.y);
	float vis = sample_smooth_fog(clamp(uv, vec2(0.0), vec2(1.0)));
	vis *= 1.0 - smoothstep(0.0, 0.03, outside);
	float shroud = 1.0 - smoothstep(0.06, 0.38, vis);
	float fog = 1.0 - smoothstep(0.56, 0.92, vis);
	vec3 col = mix(vec3(0.04, 0.05, 0.07), vec3(0.01, 0.012, 0.016), shroud);
	float alpha = clamp(mix(fog * 0.58, 1.0, shroud), 0.0, 1.0) * height_fade;
	if (alpha <= 0.002) {
		discard;
	}
	ALBEDO = col;
	ALPHA = alpha;
}
