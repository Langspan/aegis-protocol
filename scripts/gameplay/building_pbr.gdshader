shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Shared architectural & industrial PBR shader for Aegis Protocol military buildings.
// Expects Blender-baked linear vertex colors in COLOR:
//   R = geometric cavity AO (0.12..1.0)
//   G = welded convex edge mask (0.0..1.0)
//   B = normalized structure height (0.0 ground -> 1.0 roof peak)

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metallic_tex : hint_default_black, filter_linear_mipmap, repeat_enable;

uniform sampler2D grime_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grime_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grime_roughness_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 base_color : source_color = vec3(0.55, 0.51, 0.44);
uniform vec3 edge_color : source_color = vec3(0.45, 0.44, 0.41);
uniform vec3 grime_color : source_color = vec3(0.28, 0.24, 0.18);
uniform vec3 top_dust_color : source_color = vec3(0.56, 0.49, 0.39);
uniform vec3 streak_color : source_color = vec3(0.22, 0.17, 0.12);
uniform vec3 team_color : source_color = vec3(0.14, 0.46, 0.96);
uniform float team_trim_mode = 0.0;
uniform float team_blend_t = 1.0;
uniform float roughness_use_g = 0.0;

uniform float uv_scale = 0.42;
uniform float normal_strength = 1.15;
uniform float roughness_min = 0.55;
uniform float roughness_max = 0.95;
uniform float metallic_base = 0.04;
uniform float metallic_tex_weight = 0.15;
uniform float tex_albedo_mix = 0.48;
uniform float detail_contrast = 0.46;
uniform float panel_scale = 0.0;
uniform float panel_strength = 0.0;
uniform float edge_wear_strength = 0.42;
uniform float dirt_height = 0.26;
uniform float dirt_strength = 0.42;
uniform float top_dust_strength = 0.22;
uniform float streak_strength = 0.30;
uniform float crevice_grime_strength = 0.54;
uniform float ao_darkening = 0.50;

varying vec3 v_local_pos;
varying vec3 v_world_pos;
varying vec3 v_local_norm;
varying vec3 v_world_norm;
varying vec3 v_bake;
varying float v_inst_seed;

vec3 triplanar_blend(vec3 n) {
	vec3 w = pow(abs(n), vec3(4.0));
	return w / max(w.x + w.y + w.z, 0.0001);
}

vec4 sample_triplanar(sampler2D tex, vec3 p, vec3 w, float scale) {
	vec4 x = texture(tex, p.zy * scale);
	vec4 y = texture(tex, p.xz * scale);
	vec4 z = texture(tex, p.xy * scale);
	return x * w.x + y * w.y + z * w.z;
}

vec3 unpack_normal_xy(vec3 enc) {
	vec2 xy = enc.xy * 2.0 - 1.0;
	float z = sqrt(max(1.0 - dot(xy, xy), 0.001));
	return vec3(xy, z);
}

vec3 sample_triplanar_normal(sampler2D tex, vec3 p, vec3 n, vec3 w, float scale, float strength) {
	vec3 nx = unpack_normal_xy(texture(tex, p.zy * scale).rgb);
	vec3 ny = unpack_normal_xy(texture(tex, p.xz * scale).rgb);
	vec3 nz = unpack_normal_xy(texture(tex, p.xy * scale).rgb);
	nx.xy *= strength;
	ny.xy *= strength;
	nz.xy *= strength;
	vec3 world_nx = vec3(n.x, n.y + nx.y, n.z + nx.x);
	vec3 world_ny = vec3(n.x + ny.x, n.y, n.z + ny.y);
	vec3 world_nz = vec3(n.x + nz.x, n.y + nz.y, n.z);
	return normalize(world_nx * w.x + world_ny * w.y + world_nz * w.z);
}

float panel_seam_mask(vec3 p, vec3 w, float scale) {
	vec2 gx = abs(fract(p.zy * scale) - 0.5);
	vec2 gy = abs(fract(p.xz * scale) - 0.5);
	vec2 gz = abs(fract(p.xy * scale) - 0.5);
	float sx = max(smoothstep(0.465, 0.495, gx.x), smoothstep(0.465, 0.495, gx.y));
	float sy = max(smoothstep(0.465, 0.495, gy.x), smoothstep(0.465, 0.495, gy.y));
	float sz = max(smoothstep(0.465, 0.495, gz.x), smoothstep(0.465, 0.495, gz.y));
	return sx * w.x + sy * w.y + sz * w.z;
}

void vertex() {
	v_local_pos = VERTEX;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_local_norm = normalize(NORMAL);
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_bake = COLOR.rgb;
	vec3 orig = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_inst_seed = fract(sin(dot(orig.xz, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec3 ln = normalize(v_local_norm);
	vec3 w = triplanar_blend(ln);
	vec3 p = v_local_pos + vec3(v_inst_seed * 3.7, 0.0, v_inst_seed * 5.3);

	vec3 tex_alb = sample_triplanar(albedo_tex, p, w, uv_scale).rgb;
	vec4 tex_rgh_s = sample_triplanar(roughness_tex, p, w, uv_scale);
	float tex_rgh = mix(tex_rgh_s.r, tex_rgh_s.g, roughness_use_g);
	float tex_met = sample_triplanar(metallic_tex, p, w, uv_scale).r;

	vec3 macro_alb = sample_triplanar(albedo_tex, p + vec3(2.3, 0.8, 1.7), w, uv_scale * 0.24).rgb;
	vec3 grime_alb = sample_triplanar(grime_albedo_tex, p, w, 0.34).rgb;
	float grime_rgh = sample_triplanar(grime_roughness_tex, p, w, 0.34).r;
	float grime_macro = sample_triplanar(grime_roughness_tex, p + vec3(1.9, 0.4, 3.1), w, 0.12).r;

	float luma_lin = dot(tex_alb, vec3(0.299, 0.587, 0.114));
	float luma_percep = pow(max(luma_lin, 0.0001), 0.4545);
	float macro_percep = pow(max(dot(macro_alb, vec3(0.299, 0.587, 0.114)), 0.0001), 0.4545);

	float micro_norm = smoothstep(0.18, 0.72, luma_percep);
	float macro_norm = smoothstep(0.20, 0.68, macro_percep);
	float micro_mod = mix(1.0 - detail_contrast * 0.38, 1.0 + detail_contrast * 0.34, micro_norm);
	float macro_mod = mix(0.80, 1.18, clamp(macro_norm * 0.55 + grime_macro * 0.45, 0.0, 1.0));
	float inst_tint = mix(0.94, 1.06, v_inst_seed);

	vec3 effective_base = base_color * inst_tint;
	if (team_trim_mode > 0.5) {
		float t_vis = clamp(team_blend_t, 0.0, 1.0);
		vec3 muted_team = mix(vec3(dot(team_color, vec3(0.30, 0.59, 0.11))), team_color, mix(0.52, 0.90, t_vis));
		effective_base = muted_team * mix(0.74, 0.94, t_vis);
	}

	vec3 tex_percep = pow(max(tex_alb, vec3(0.001)), vec3(0.4545));
	vec3 surface_col = mix(
		effective_base * micro_mod,
		effective_base * (0.45 + tex_percep * 1.15),
		tex_albedo_mix
	) * macro_mod;

	// Architectural panel joints / expansion seams for concrete blocks & steel cladding.
	float seam = 0.0;
	if (panel_scale > 0.01 && panel_strength > 0.01) {
		seam = panel_seam_mask(v_local_pos, w, panel_scale) * panel_strength;
		surface_col = mix(surface_col, surface_col * 0.52, seam);
	}

	// Vertical rain, rust & oil drip streaks down walls, silos and stacks.
	vec3 streak_p = vec3(p.x * 1.35, p.y * 0.16, p.z * 1.35);
	float streak_val = sample_triplanar(grime_roughness_tex, streak_p, w, 0.55).r;
	float side_mask = 1.0 - abs(v_world_norm.y);
	float streaks = smoothstep(0.48, 0.80, streak_val) * side_mask * streak_strength;
	surface_col = mix(surface_col, mix(surface_col * 0.58, streak_color, 0.42), streaks);

	float rgh_stretched = smoothstep(0.18, 0.86, tex_rgh);
	float rough_var = clamp(rgh_stretched * 0.62 + grime_rgh * 0.24 + (1.0 - macro_norm) * 0.14, 0.0, 1.0);
	float rough = mix(roughness_min, roughness_max, rough_var);
	rough = mix(rough, 0.94, seam * 0.6);
	float metal = clamp(mix(metallic_base, tex_met, metallic_tex_weight), 0.0, 0.94);

	float bake_ao = clamp(v_bake.r, 0.12, 1.0);
	float bake_edge = clamp(v_bake.g, 0.0, 1.0);
	float bake_height = clamp(v_bake.b, 0.0, 1.0);

	// Chipped paint / weathered concrete bevel edge highlights.
	float d_norm = length(fwidth(v_local_norm));
	float local_corner = smoothstep(0.04, 0.34, d_norm) * smoothstep(0.16, 0.62, bake_edge);
	float scuff_patches = smoothstep(0.70, 0.92, micro_norm * 0.60 + (1.0 - grime_rgh) * 0.40) * 0.18;
	float edge_mask = clamp((local_corner * 1.15 + scuff_patches) * edge_wear_strength, 0.0, 0.82);
	surface_col = mix(surface_col, edge_color, edge_mask);
	rough = mix(rough, 0.34, edge_mask * 0.55);
	metal = mix(metal, max(metallic_base, 0.55), edge_mask * 0.50);

	// Recessed crevice grime (under roof overhangs, rib junctions, stairwells, louvers).
	float crevice_mask = clamp(pow(1.0 - bake_ao, 1.15) * crevice_grime_strength * (0.58 + 0.42 * grime_rgh), 0.0, 0.78);
	surface_col = mix(surface_col, surface_col * 0.28, crevice_mask);
	rough = mix(rough, 0.90, crevice_mask * 0.55);

	// Desert earth & sand splash along building foundations.
	float noise_h = (grime_rgh - 0.5) * 0.18 + (grime_macro - 0.5) * 0.14;
	float lower_grime = (1.0 - smoothstep(0.01, max(dirt_height, 0.06), bake_height + noise_h)) * dirt_strength;
	vec3 earth_grime = mix(grime_color, grime_alb * vec3(0.62, 0.55, 0.44), 0.46);
	surface_col = mix(surface_col, earth_grime, clamp(lower_grime, 0.0, 0.65));
	rough = mix(rough, 0.94, clamp(lower_grime, 0.0, 0.65));
	metal = mix(metal, 0.0, clamp(lower_grime, 0.0, 0.65));

	// Windblown desert dust settled on roofs and horizontal ledges.
	float top_dust = smoothstep(0.62, 0.95, v_world_norm.y) * top_dust_strength * (0.35 + 0.65 * grime_macro);
	if (team_trim_mode > 0.5) {
		top_dust *= 0.35;
	}
	surface_col = mix(surface_col, top_dust_color, clamp(top_dust, 0.0, 0.42));
	rough = mix(rough, 0.94, clamp(top_dust, 0.0, 0.42));
	metal = mix(metal, 0.0, clamp(top_dust, 0.0, 0.42));

	surface_col *= mix(1.0 - ao_darkening, 1.0, bake_ao);

	vec3 base_n = sample_triplanar_normal(normal_tex, p, ln, w, uv_scale, normal_strength);
	vec3 dust_n = sample_triplanar_normal(grime_normal_tex, p, ln, w, 0.34, 0.55);
	vec3 obj_n = normalize(mix(base_n, dust_n, clamp(lower_grime * 0.50, 0.0, 0.50)));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(obj_n, 0.0)).xyz);

	ALBEDO = surface_col;
	ROUGHNESS = clamp(rough, 0.08, 0.98);
	METALLIC = clamp(metal, 0.0, 0.94);
	SPECULAR = 0.45;
	AO = mix(0.20, 1.0, bake_ao);
	AO_LIGHT_AFFECT = 0.78;
}
