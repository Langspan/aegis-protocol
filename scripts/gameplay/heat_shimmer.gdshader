shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Close-up rising heat distortion shimmer near fires and blasts (hidden at strategic zoom).
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float shimmer_strength : hint_range(0.0, 0.04) = 0.012;
uniform float rise_speed = 2.6;
uniform float intensity : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	mat4 inv_view = INV_VIEW_MATRIX;
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(inv_view[0].xyz, 0.0),
		vec4(inv_view[1].xyz, 0.0),
		vec4(inv_view[2].xyz, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0)
	);
}

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float radial = clamp(1.0 - dot(centered, centered), 0.0, 1.0);
	float mask = radial * radial * intensity;
	float t = TIME * rise_speed;
	float wave_x = sin(UV.y * 22.0 - t * 3.1 + UV.x * 9.0) * cos(UV.x * 14.0 + t * 1.7);
	float wave_y = cos(UV.y * 18.0 - t * 2.5 - UV.x * 11.0);
	vec2 offset = vec2(wave_x, wave_y * 0.65) * shimmer_strength * mask;
	vec3 refracted = texture(screen_tex, clamp(SCREEN_UV + offset, vec2(0.002), vec2(0.998))).rgb;
	ALBEDO = refracted;
	ALPHA = clamp(mask * 0.92, 0.0, 1.0);
}
