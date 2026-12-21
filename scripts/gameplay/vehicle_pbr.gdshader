shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Shared PBR + edge-wear + desert-grime shader for Aegis Protocol military vehicles.
// Expects Blender-baked linear vertex colors in COLOR:
//   R = geometric cavity AO (0.12..1.0)
//   G = welded convex edge mask (0.0..1.0)
//   B = normalized vehicle height (0.0 ground -> 1.0 upper hull)

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D metallic_tex : hint_default_black, filter_linear_mipmap, repeat_enable;

uniform sampler2D grime_albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grime_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D grime_roughness_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 base_color : source_color = vec3(0.48, 0.42, 0.30);
uniform vec3 edge_color : source_color = vec3(0.46, 0.45, 0.42);
uniform vec3 grime_color : source_color = vec3(0.28, 0.23, 0.17);
uniform vec3 top_dust_color : source_color = vec3(0.52, 0.45, 0.34);
uniform vec3 team_color : source_color = vec3(0.0, 0.0, 0.0);
uniform float team_strength = 0.0;
uniform float team_blend_t = 1.0;

uniform float uv_scale = 0.85;
uniform float normal_strength = 1.45;
uniform float roughness_min = 0.46;
uniform float roughness_max = 0.92;
uniform float roughness_use_g = 0.0;
uniform float metallic_base = 0.0;
uniform float metallic_tex_weight = 0.0;
uniform float tex_albedo_mix = 0.18;
uniform float detail_contrast = 0.62;
uniform float edge_wear_strength = 0.72;
uniform float dirt_height = 0.30;
uniform float dirt_strength = 0.45;
uniform float top_dust_strength = 0.15;
uniform float crevice_grime_strength = 0.56;
uniform float ao_darkening = 0.48;
uniform float rust_strength = 0.18;
uniform vec3 rust_color : source_color = vec3(0.30, 0.14, 0.07);
uniform float panel_scale = 1.0;
uniform float panel_contrast = 1.0;

// Per-vehicle deterministic variation (preserves 100% material sharing across platoons):
//   x = paint sun-fade / tonal shift (-1..1)
//   y = edge-wear & weathering delta (-1..1)
//   z = lower-hull mud & dust multiplier (0.5..1.6)
//   w = weathering UV/streak offset (0..12)
instance uniform vec4 vehicle_var = vec4(0.0, 0.0, 1.0, 0.0);

varying vec3 v_local_pos;
varying vec3 v_local_norm;
varying vec3 v_world_norm;
varying vec3 v_bake;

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

float panel_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// Subtle armor plate seams, staggered weld lines and per-plate paint variation.
vec3 sample_armor_panels(vec2 uv) {
	vec2 g = uv * vec2(0.54, 0.72);
	float row = floor(g.y);
	g.x += mod(row, 2.0) * 0.42;
	vec2 cell = floor(g);
	vec2 f = fract(g);
	vec2 d_edge = min(f, 1.0 - f);
	float seam = 1.0 - smoothstep(0.006, 0.018, min(d_edge.x, d_edge.y));
	vec2 bolt_d = abs(d_edge - vec2(0.055));
	float bolt = 1.0 - smoothstep(0.008, 0.017, length(bolt_d));
	float plate_var = panel_hash(cell);
	return vec3(seam, bolt, plate_var);
}

void vertex() {
	v_local_pos = VERTEX;
	v_local_norm = normalize(NORMAL);
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_bake = COLOR.rgb;
}

void fragment() {
	vec3 ln = normalize(v_local_norm);
	vec3 w = triplanar_blend(ln);
	vec3 var_off = vec3(vehicle_var.w * 0.37, vehicle_var.w * 0.19, vehicle_var.w * 0.53);
	float dust_mul = clamp(vehicle_var.z > 0.01 ? vehicle_var.z : 1.0, 0.45, 1.75);
	float wear_mul = clamp(1.0 + vehicle_var.y * 0.42, 0.55, 1.55);

	vec3 tex_alb = sample_triplanar(albedo_tex, v_local_pos + var_off * 0.25, w, uv_scale).rgb;
	vec4 rgh_samp = sample_triplanar(roughness_tex, v_local_pos + var_off * 0.25, w, uv_scale);
	float tex_rgh = mix(rgh_samp.r, rgh_samp.g, roughness_use_g);
	float tex_met = sample_triplanar(metallic_tex, v_local_pos + var_off * 0.25, w, uv_scale).r;

	vec3 macro_alb = sample_triplanar(albedo_tex, v_local_pos + vec3(1.9, 0.6, 1.1) + var_off, w, uv_scale * 0.28).rgb;
	vec3 grime_alb = sample_triplanar(grime_albedo_tex, v_local_pos + var_off * 0.5, w, 0.58).rgb;
	float grime_rgh = sample_triplanar(grime_roughness_tex, v_local_pos + var_off * 0.5, w, 0.58).r;
	float grime_macro = sample_triplanar(grime_roughness_tex, v_local_pos + vec3(1.3, 0.2, 2.7) + var_off, w, 0.22).r;

	// Convert linear texture luminance back to perceptual space before contrast stretching
	// so dark weathered metal maps retain full tonal breakup and scratches.
	float luma_lin = dot(tex_alb, vec3(0.299, 0.587, 0.114));
	float luma_percep = pow(max(luma_lin, 0.0001), 0.4545);
	float macro_percep = pow(max(dot(macro_alb, vec3(0.299, 0.587, 0.114)), 0.0001), 0.4545);

	float micro_norm = smoothstep(0.17, 0.44, luma_percep);
	float macro_norm = smoothstep(0.18, 0.42, macro_percep);
	float micro_mod = mix(1.0 - detail_contrast * 0.42, 1.0 + detail_contrast * 0.40, micro_norm);
	float macro_mod = mix(0.78, 1.20, clamp(macro_norm * 0.58 + grime_macro * 0.42, 0.0, 1.0));

	// Per-vehicle sun-bleaching & paint-batch shift so platoons never look cloned.
	vec3 varied_base = base_color * (1.0 + vehicle_var.x * vec3(0.14, 0.11, 0.07));
	varied_base = mix(varied_base, top_dust_color * 0.88, max(vehicle_var.x, 0.0) * 0.20);

	// Vertical rain, oil and dust runoff streaks down vertical armor walls.
	vec3 streak_p = vec3((v_local_pos.x + var_off.x) * 2.1, v_local_pos.y * 0.18, (v_local_pos.z + var_off.z) * 2.1);
	float streak_val = sample_triplanar(grime_roughness_tex, streak_p, w, 0.95).r;
	float streak_fine = sample_triplanar(roughness_tex, streak_p * vec3(1.8, 0.35, 1.8), w, 1.35).r;
	float side_mask = smoothstep(0.15, 0.85, 1.0 - abs(v_world_norm.y));
	float streaks = smoothstep(0.48, 0.78, streak_val * 0.65 + streak_fine * 0.35) * side_mask * 0.34 * wear_mul;

	vec3 surface_col = mix(varied_base * micro_mod, varied_base * (0.50 + pow(tex_alb, vec3(0.4545)) * 1.65), tex_albedo_mix) * macro_mod;
	surface_col = mix(surface_col, mix(surface_col * 0.52, grime_color * 0.85, 0.35), clamp(streaks, 0.0, 0.48));

	// High-contrast roughness breakup makes scuffed paint catch directional sun highlights.
	float rgh_stretched = smoothstep(0.20, 0.85, tex_rgh);
	float rough_var = clamp(rgh_stretched * 0.62 + grime_rgh * 0.22 + (1.0 - macro_norm) * 0.16, 0.0, 1.0);
	float rough = mix(roughness_min, roughness_max, rough_var);
	rough = mix(rough, max(rough - 0.16, 0.28), clamp(streaks * 0.7, 0.0, 0.4));
	float metal = clamp(mix(metallic_base, tex_met, metallic_tex_weight), 0.0, 0.96);

	// Subtle armor plate tonal shift & hairline weld seams (real 3D details carry primary silhouette).
	float armor_mask = smoothstep(0.24, 0.48, edge_wear_strength);
	if (armor_mask > 0.01) {
		vec3 p_x = sample_armor_panels(v_local_pos.zy * panel_scale);
		vec3 p_y = sample_armor_panels(v_local_pos.xz * panel_scale);
		vec3 p_z = sample_armor_panels(v_local_pos.xy * panel_scale);
		vec3 panel = p_x * w.x + p_y * w.y + p_z * w.z;
		float plate_tone = mix(0.94, 1.06, panel.z);
		surface_col *= mix(1.0, plate_tone, clamp(armor_mask * 0.72 * panel_contrast, 0.0, 1.0));
		rough = clamp(rough + (panel.z - 0.5) * 0.12 * armor_mask * panel_contrast, 0.08, 0.98);
		float seam_k = clamp(panel.x * armor_mask * panel_contrast, 0.0, 1.0);
		float seam_dark = mix(0.62, 0.40, clamp(panel_contrast - 1.0, 0.0, 1.0));
		surface_col = mix(surface_col, surface_col * seam_dark, seam_k * 0.62);
		rough = mix(rough, 0.90, seam_k * 0.46);
		float bolt_k = clamp(panel.y * armor_mask * panel_contrast, 0.0, 1.0);
		surface_col = mix(surface_col, edge_color * 0.88, bolt_k * 0.44);
		metal = mix(metal, 0.68, bolt_k * 0.48);
		rough = mix(rough, 0.34, bolt_k * 0.44);
	}

	float bake_ao = clamp(v_bake.r, 0.12, 1.0);
	float bake_edge = clamp(v_bake.g, 0.0, 1.0);
	float bake_height = clamp(v_bake.b, 0.0, 1.0);

	// Crisp chipped-paint bare-steel wear along sharp armor corners and high-scuff patches.
	float d_norm = length(fwidth(v_local_norm));
	float local_corner = smoothstep(0.04, 0.34, d_norm) * smoothstep(0.16, 0.62, bake_edge);
	float scuff_patches = smoothstep(0.70, 0.90, micro_norm * 0.62 + (1.0 - grime_rgh) * 0.38) * 0.24;
	float edge_mask = clamp((local_corner * 1.32 + scuff_patches) * edge_wear_strength * wear_mul, 0.0, 0.88);
	surface_col = mix(surface_col, edge_color, edge_mask);
	rough = mix(rough, 0.25, edge_mask * 0.82);
	metal = mix(metal, 0.84, edge_mask * 0.86);

	// Dark oil, exhaust soot and oxidized rust in recessed AO crevices.
	float crevice_base = pow(1.0 - bake_ao, 1.15) * (0.55 + 0.45 * grime_rgh);
	float crevice_mask = clamp(crevice_base * crevice_grime_strength * wear_mul, 0.0, 0.80);
	float rust_mask = clamp(crevice_base * rust_strength * smoothstep(0.35, 0.78, grime_macro) * wear_mul, 0.0, 0.48);
	surface_col = mix(surface_col, rust_color, rust_mask);
	surface_col = mix(surface_col, surface_col * 0.28, crevice_mask);
	rough = mix(rough, 0.88, clamp(crevice_mask + rust_mask, 0.0, 0.85));

	// Earth/mud splash gradient on lower hull, roadwheels & fenders (per-vehicle mud intensity).
	float noise_h = (grime_rgh - 0.5) * 0.24 + (grime_macro - 0.5) * 0.16;
	float eff_dirt_h = max(dirt_height * (0.85 + 0.28 * dust_mul), 0.06);
	float lower_grime = (1.0 - smoothstep(0.02, eff_dirt_h, bake_height + noise_h)) * dirt_strength * dust_mul;
	vec3 earth_grime = mix(grime_color, grime_alb * vec3(0.68, 0.60, 0.48), 0.52);
	surface_col = mix(surface_col, earth_grime, clamp(lower_grime, 0.0, 0.76));
	rough = mix(rough, 0.94, clamp(lower_grime, 0.0, 0.76));
	metal = mix(metal, 0.0, clamp(lower_grime, 0.0, 0.76));

	// Warm windblown desert dust settled on upward-facing top decks, ERA tops & hatches.
	float top_dust = smoothstep(0.62, 0.95, v_world_norm.y) * top_dust_strength * dust_mul * (0.35 + 0.65 * grime_macro);
	surface_col = mix(surface_col, top_dust_color, clamp(top_dust, 0.0, 0.52));
	rough = mix(rough, 0.94, clamp(top_dust, 0.0, 0.52));
	metal = mix(metal, 0.0, clamp(top_dust, 0.0, 0.52));

	// Team identification paint: realistic camo preserved at all zooms; at strategic zoom
	// (team_blend_t -> 1), adds a crisp narrow tactical ID band plus a ~30% up-facing roof tint.
	// At close zoom (team_blend_t == 0), zero tint so vehicles stay 100% realistic military camo.
	if (team_strength > 0.001 && team_blend_t > 0.001) {
		float up_face = smoothstep(0.64, 0.92, v_world_norm.y) * smoothstep(0.42, 0.78, bake_height);
		float band_h = smoothstep(0.55, 0.61, bake_height) * (1.0 - smoothstep(0.67, 0.73, bake_height));
		float id_stripe = band_h * (1.0 - abs(v_world_norm.y) * 0.45);
		float t_scale = clamp(team_blend_t, 0.0, 1.0);
		float team_mix = clamp((up_face * 0.34 + id_stripe * 0.46) * team_strength * t_scale, 0.0, 0.48);
		vec3 weathered_team = team_color * mix(0.76, 1.08, micro_norm) * mix(0.86, 1.06, macro_norm);
		surface_col = mix(surface_col, weathered_team, team_mix);
		rough = mix(rough, 0.62, team_mix * 0.35);
	}

	// Reinforce geometric AO so underbody, track arches, and hatches have deep 3D readability.
	surface_col *= mix(1.0 - ao_darkening, 1.0, bake_ao);

	vec3 base_n = sample_triplanar_normal(normal_tex, v_local_pos, ln, w, uv_scale, normal_strength * 1.25);
	vec3 dust_n = sample_triplanar_normal(grime_normal_tex, v_local_pos, ln, w, 0.55, 0.65);
	vec3 obj_n = normalize(mix(base_n, dust_n, clamp(lower_grime * 0.55, 0.0, 0.55)));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(obj_n, 0.0)).xyz);

	ALBEDO = surface_col;
	ROUGHNESS = clamp(rough, 0.06, 0.98);
	METALLIC = clamp(metal, 0.0, 0.96);
	SPECULAR = 0.48;
	AO = mix(0.18, 1.0, bake_ao);
	AO_LIGHT_AFFECT = 0.78;
}
