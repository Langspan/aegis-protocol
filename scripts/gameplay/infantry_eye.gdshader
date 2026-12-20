shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D eye_albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform float wet_roughness = 0.05;
uniform float clearcoat_amount = 1.0;

instance uniform vec4 eye_variation = vec4(0.52, 0.38, 0.24, 1.0);

void fragment() {
	vec3 tex = texture(eye_albedo_tex, UV).rgb;
	float luma = dot(tex, vec3(0.299, 0.587, 0.114));
	float max_c = max(tex.r, max(tex.g, tex.b));
	float min_c = min(tex.r, min(tex.g, tex.b));
	float sat = (max_c - min_c) / max(max_c, 0.001);

	// Isolate the iris fibers (colorful ring between black pupil and pale sclera) for per-soldier tint.
	float iris_mask = smoothstep(0.08, 0.22, sat) * smoothstep(0.06, 0.18, luma);
	vec3 iris_tinted = eye_variation.rgb * (luma * 2.15);
	vec3 col = mix(tex, iris_tinted, iris_mask * 0.85);

	// Subtle warm sclera attenuation & eyelid-socket top shadow so eyes never glow white.
	float top_shadow = mix(0.68, 1.0, smoothstep(0.0, 0.55, abs(NORMAL.y)));
	col *= mix(vec3(0.92, 0.88, 0.85), vec3(1.0), iris_mask) * (0.82 + 0.18 * top_shadow);

	ALBEDO = clamp(col, vec3(0.0), vec3(1.0));
	METALLIC = 0.0;
	ROUGHNESS = wet_roughness;
	SPECULAR = 0.75;
	CLEARCOAT = clearcoat_amount;
	CLEARCOAT_ROUGHNESS = 0.025;
}
