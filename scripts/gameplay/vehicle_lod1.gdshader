shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// Fast single-material palette-atlas PBR shader for vehicle LOD1 (28..260 m).
// Preserves exact per-slot colors, metallic/roughness, team markings, baked COLOR_0
// cavity AO / edge wear / dirt height, and per-vehicle instance variation with ~3 texture
// reads per fragment instead of 33 triplanar reads.

uniform sampler2D palette_tex : filter_nearest, repeat_disable;
uniform sampler2D detail_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grime_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec3 grime_color : source_color = vec3(0.28, 0.23, 0.17);
uniform vec3 top_dust_color : source_color = vec3(0.52, 0.45, 0.34);
uniform vec3 team_color : source_color = vec3(0.0, 0.0, 0.0);
uniform float team_blend_t = 1.0;

instance uniform vec4 vehicle_var = vec4(0.0, 0.0, 1.0, 0.0);

varying vec3 v_local_pos;
varying vec3 v_world_norm;
varying vec3 v_bake;
varying vec2 v_slot_uv;

void vertex() {
	v_local_pos = VERTEX;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_bake = COLOR.rgb;
	v_slot_uv = UV;
}

void fragment() {
	float u = v_slot_uv.x;
	vec4 row0 = texture(palette_tex, vec2(u, 0.125));
	vec4 row1 = texture(palette_tex, vec2(u, 0.375));
	vec4 row2 = texture(palette_tex, vec2(u, 0.625));
	vec4 row3 = texture(palette_tex, vec2(u, 0.875));

	vec3 base_color = row0.rgb;
	float metallic_base = row0.a;
	vec3 edge_color = row1.rgb;
	float rough_mid = row1.a;
	float team_strength = row2.r;
	float edge_wear_strength = row2.g;
	float dirt_strength = row2.b;
	float top_dust_strength = row2.a;
	vec3 emit_col = row3.rgb;
	float dirt_height = row3.a;

	float dust_mul = clamp(vehicle_var.z > 0.01 ? vehicle_var.z : 1.0, 0.45, 1.75);
	float wear_mul = clamp(1.0 + vehicle_var.y * 0.42, 0.55, 1.55);
	vec2 var_uv = vec2(vehicle_var.w * 0.37, vehicle_var.w * 0.53);

	// Fast dominant-plane projection (2 texture samples total vs 33 triplanar samples in LOD0).
	vec2 proj_uv = v_local_pos.xz + vec2(v_local_pos.y * 0.45, v_local_pos.y * 0.35);
	vec3 tex_alb = texture(detail_tex, (proj_uv + var_uv * 0.25) * 0.68).rgb;
	float grime_rgh = texture(grime_tex, (proj_uv + var_uv * 0.5) * 0.45).r;

	float luma_lin = dot(tex_alb, vec3(0.299, 0.587, 0.114));
	float luma_percep = pow(max(luma_lin, 0.0001), 0.4545);
	float micro_norm = smoothstep(0.17, 0.44, luma_percep);
	float macro_mod = mix(0.84, 1.14, clamp(micro_norm * 0.55 + grime_rgh * 0.45, 0.0, 1.0));

	vec3 varied_base = base_color * (1.0 + vehicle_var.x * vec3(0.14, 0.11, 0.07));
	varied_base = mix(varied_base, top_dust_color * 0.88, max(vehicle_var.x, 0.0) * 0.20);
	// Match LOD0 triplanar albedo & vertical weathering average luminance to avoid a 28 m pop.
	vec3 surface_col = varied_base * 0.91 * mix(0.86, 1.14, micro_norm) * macro_mod;
	float rough = clamp(rough_mid + (grime_rgh - 0.5) * 0.22, 0.06, 0.98);
	float metal = clamp(metallic_base, 0.0, 0.96);

	float bake_ao = clamp(v_bake.r, 0.12, 1.0);
	float bake_edge = clamp(v_bake.g, 0.0, 1.0);
	float bake_height = clamp(v_bake.b, 0.0, 1.0);

	// Edge wear on sharp corners from baked convex edge mask.
	float edge_mask = clamp(smoothstep(0.22, 0.72, bake_edge) * edge_wear_strength * 0.55 * wear_mul, 0.0, 0.75);
	surface_col = mix(surface_col, edge_color, edge_mask);
	rough = mix(rough, 0.28, edge_mask * 0.7);
	metal = mix(metal, 0.82, edge_mask * 0.75);

	// Crevice darkening from baked geometric AO.
	float crevice_mask = clamp(pow(1.0 - bake_ao, 1.15) * 0.56 * wear_mul, 0.0, 0.75);
	surface_col = mix(surface_col, surface_col * 0.30, crevice_mask);
	rough = mix(rough, 0.88, crevice_mask * 0.75);

	// Lower-hull earth/mud splash gradient.
	float eff_dirt_h = max(dirt_height * (0.85 + 0.28 * dust_mul), 0.06);
	float lower_grime = (1.0 - smoothstep(0.02, eff_dirt_h, bake_height + (grime_rgh - 0.5) * 0.22)) * dirt_strength * dust_mul;
	surface_col = mix(surface_col, grime_color, clamp(lower_grime, 0.0, 0.72));
	rough = mix(rough, 0.94, clamp(lower_grime, 0.0, 0.72));
	metal = mix(metal, 0.0, clamp(lower_grime, 0.0, 0.72));

	// Upward-facing windblown desert dust.
	float top_dust = smoothstep(0.62, 0.95, v_world_norm.y) * top_dust_strength * dust_mul * (0.4 + 0.6 * grime_rgh);
	surface_col = mix(surface_col, top_dust_color, clamp(top_dust, 0.0, 0.50));
	rough = mix(rough, 0.94, clamp(top_dust, 0.0, 0.50));
	metal = mix(metal, 0.0, clamp(top_dust, 0.0, 0.50));

	// Identical strategic team ID band + roof tint as LOD0.
	if (team_strength > 0.001 && team_blend_t > 0.001) {
		float up_face = smoothstep(0.64, 0.92, v_world_norm.y) * smoothstep(0.42, 0.78, bake_height);
		float band_h = smoothstep(0.55, 0.61, bake_height) * (1.0 - smoothstep(0.67, 0.73, bake_height));
		float id_stripe = band_h * (1.0 - abs(v_world_norm.y) * 0.45);
		float t_scale = clamp(team_blend_t, 0.0, 1.0);
		float team_mix = clamp((up_face * 0.34 + id_stripe * 0.46) * team_strength * t_scale, 0.0, 0.48);
		vec3 weathered_team = team_color * mix(0.78, 1.08, micro_norm);
		surface_col = mix(surface_col, weathered_team, team_mix);
		rough = mix(rough, 0.62, team_mix * 0.35);
	}

	surface_col *= mix(0.52, 1.0, bake_ao);

	ALBEDO = surface_col;
	ROUGHNESS = clamp(rough, 0.06, 0.98);
	METALLIC = clamp(metal, 0.0, 0.96);
	SPECULAR = 0.48;
	EMISSION = emit_col;
	AO = mix(0.18, 1.0, bake_ao);
	AO_LIGHT_AFFECT = 0.78;
}
