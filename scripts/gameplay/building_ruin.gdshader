shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 base_tint : source_color = vec3(0.46, 0.43, 0.39);
uniform vec3 soot_tint : source_color = vec3(0.08, 0.075, 0.07);
uniform vec3 ash_tint : source_color = vec3(0.28, 0.26, 0.24);
uniform vec3 dust_tint : source_color = vec3(0.48, 0.44, 0.38);
uniform float uv_scale = 0.52;
uniform float normal_strength = 1.25;
uniform float soot_radius = 2.6;
uniform float soot_strength = 0.78;
uniform float is_foundation = 0.0;

varying vec3 v_world_pos;
varying vec3 v_local_pos;
varying vec3 v_world_nrm;
varying vec3 v_inst_color;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

vec4 triplanar_sample(sampler2D tex, vec3 p, vec3 w) {
	return texture(tex, p.zy * uv_scale) * w.x
		+ texture(tex, p.xz * uv_scale) * w.y
		+ texture(tex, p.xy * uv_scale) * w.z;
}

void vertex() {
	v_local_pos = VERTEX;
	vec4 wp = MODEL_MATRIX * vec4(VERTEX, 1.0);
	v_world_pos = wp.xyz;
	v_world_nrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_inst_color = COLOR.rgb;
}

void fragment() {
	vec3 blend_w = abs(v_world_nrm);
	blend_w = pow(max(blend_w, vec3(0.001)), vec3(4.0));
	blend_w /= max(blend_w.x + blend_w.y + blend_w.z, 0.001);

	vec3 tex_alb = triplanar_sample(albedo_tex, v_world_pos, blend_w).rgb;
	vec3 tex_nrm = triplanar_sample(normal_tex, v_world_pos, blend_w).rgb;
	float tex_rgh = triplanar_sample(roughness_tex, v_world_pos, blend_w).r;

	float macro_n = value_noise(v_world_pos.xz * 0.65) * 0.60
		+ value_noise(v_world_pos.xz * 1.85 + vec2(7.3, 3.1)) * 0.40;
	float streak_n = value_noise(vec2(v_world_pos.x * 2.1 + v_world_pos.z * 2.1, v_world_pos.y * 0.6));

	vec3 surface_col = v_inst_color * base_tint * mix(vec3(0.75), tex_alb * 1.08, 0.62);

	float rad_t = clamp(length(v_local_pos.xz) / max(soot_radius, 0.5), 0.0, 1.35);
	float blast_core = 1.0 - smoothstep(0.12, 0.92, rad_t + (macro_n - 0.5) * 0.38);
	float ash_ring = (1.0 - smoothstep(0.55, 1.18, rad_t)) * (1.0 - blast_core * 0.6);

	float base_soot = 1.0 - smoothstep(0.04, 0.72, max(v_world_pos.y, 0.0));
	float wall_soot = clamp(base_soot * 0.68 + streak_n * 0.28 + (macro_n - 0.35) * 0.22, 0.0, 1.0);
	float soot_w = mix(wall_soot, blast_core, is_foundation) * soot_strength;

	vec3 col = mix(surface_col, ash_tint, clamp(ash_ring * 0.55 * is_foundation, 0.0, 0.6));
	col = mix(col, soot_tint, clamp(soot_w, 0.0, 0.84));

	float up_face = smoothstep(0.55, 0.95, v_world_nrm.y);
	// WHY: fractured top edges of broken walls catch dusty concrete tones so stubs read at 40 m.
	col = mix(col, dust_tint * (0.82 + 0.22 * macro_n), up_face * (1.0 - is_foundation) * 0.28);
	// WHY: weathered concrete curb rim on foundation separates the ruin footprint from bare dirt.
	float rim = smoothstep(0.76, 1.02, rad_t) * is_foundation;
	col = mix(col, dust_tint * 0.80, rim * 0.36);

	ALBEDO = clamp(col, vec3(0.04), vec3(0.62));
	ROUGHNESS = clamp(mix(0.78, 0.98, tex_rgh * 0.65 + soot_w * 0.35), 0.74, 0.98);
	METALLIC = 0.05;
	NORMAL_MAP = tex_nrm;
	NORMAL_MAP_DEPTH = normal_strength;
}
