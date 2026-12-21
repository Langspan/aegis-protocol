shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Soft volumetric billowing smoke & dust particle shader:
// - Stretched, non-spherical per-particle aspect ratios with constrained tilt for ground dust
// - True scene-depth proximity fade (no hard clipping against ground/hulls)
// - Domain-warped multi-octave wispy erosion driven by lifetime (CUSTOM.y) and seed (CUSTOM.z)
// - Soft atmospheric sky/sun scattering (light grey-tan edges, never opaque brown spheres)
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 tint_color : source_color = vec4(0.78, 0.75, 0.70, 0.60);
uniform vec3 sun_dir = vec3(0.45, 0.72, 0.52);
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.89);
uniform vec3 shadow_color : source_color = vec3(0.58, 0.60, 0.61);
uniform float proximity_fade_distance = 0.68;
uniform float edge_softness = 0.68;
uniform float noise_scale = 1.25;
uniform float billow_speed = 0.28;
uniform float rim_scatter = 0.32;
uniform vec2 puff_aspect = vec2(1.42, 0.86);
uniform float rotation_scale = 0.80;

varying float v_age;
varying float v_seed;

void vertex() {
	v_age = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	v_seed = INSTANCE_CUSTOM.z + fract(float(INSTANCE_ID) * 0.6180339);
	float aspect_jit = mix(0.84, 1.24, fract(v_seed * 7.13 + 0.29));
	// Camera-facing stretched billboard preserving per-particle scale and damped Z-rotation.
	float sx = length(MODEL_MATRIX[0].xyz) * puff_aspect.x * aspect_jit;
	float sy = length(MODEL_MATRIX[1].xyz) * puff_aspect.y / sqrt(aspect_jit);
	float rot = INSTANCE_CUSTOM.x * rotation_scale;
	float cr = cos(rot);
	float sr = sin(rot);
	mat4 mv = VIEW_MATRIX * MODEL_MATRIX;
	mv[0] = vec4(cr * sx, sr * sx, 0.0, 0.0);
	mv[1] = vec4(-sr * sy, cr * sy, 0.0, 0.0);
	mv[2] = vec4(0.0, 0.0, 1.0, 0.0);
	MODELVIEW_MATRIX = mv;
}

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float dist = length(centered);
	if (dist >= 1.0) {
		discard;
	}

	// Per-particle seed shifts noise lookup so neighboring puffs never share a silhouette.
	vec2 seed_off = vec2(fract(v_seed * 13.37 + 0.17), fract(v_seed * 29.71 + 0.43));
	vec2 drift = vec2(v_age * billow_speed * 0.90, -v_age * billow_speed * 0.55);

	// Dual-octave FBM & Worley billow sampling with organic swirl distortion.
	vec4 n_low = texture(noise_tex, UV * noise_scale + seed_off + drift * 0.65);
	vec2 warp = (n_low.rg - 0.5) * 0.34;
	vec4 n_hi = texture(noise_tex, UV * (noise_scale * 2.15) + seed_off * 1.7 + warp + drift);

	float billow = n_low.r * 0.54 + n_hi.g * 0.46;
	float wisp = n_low.b * 0.46 + n_hi.a * 0.54;

	// Domain-warped radial field breaks circularity into irregular drifting cloud lobes.
	vec2 lobe_warp = (n_low.rg - 0.5) * 0.46 + (n_hi.ba - 0.5) * 0.18;
	float dist_w = length(centered + lobe_warp);
	float radial = pow(clamp(1.0 - smoothstep(0.04, 0.94, dist_w), 0.0, 1.0), 1.35);
	float edge_guard = 1.0 - smoothstep(0.70, 0.98, dist);

	// Drifting erosion carves holes and feathery wisps with per-puff density variation inside the plume.
	float puff_density = mix(0.68, 1.26, fract(v_seed * 11.17 + 0.37));
	float age_erode = mix(0.14, 0.58, smoothstep(0.22, 1.0, v_age));
	float shaped = radial * mix(0.38, 1.38, billow) + (wisp - 0.50) * edge_softness * radial;
	float edge_alpha = smoothstep(age_erode, age_erode + 0.62, shaped) * edge_guard * puff_density;
	edge_alpha = clamp(pow(max(edge_alpha, 0.0), 1.15), 0.0, 1.0);

	// True depth-buffer proximity fade eliminates hard clipping against terrain & vehicle hulls.
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vec4 view_scene = INV_PROJECTION_MATRIX * ndc;
	float scene_z = view_scene.z / view_scene.w;
	float depth_diff = max(VERTEX.z - scene_z, 0.0);
	float prox_fade = smoothstep(0.0, max(proximity_fade_distance, 0.05), depth_diff);

	// Fade gently if camera flies directly inside a large puff.
	float cam_fade = smoothstep(0.22, 1.35, -VERTEX.z);

	float alpha = edge_alpha * COLOR.a * tint_color.a * prox_fade * cam_fade;
	if (alpha < 0.004) {
		discard;
	}

	// Soft turbulent normal (weak dome curvature avoids shading puffs as 3D spheres).
	float nz = sqrt(max(1.0 - dot(centered, centered), 0.16));
	vec2 turb_n = (vec2(n_hi.r, n_hi.g) - 0.5) * 1.15;
	vec3 view_n = normalize(vec3(centered.x * 0.28 + turb_n.x, -centered.y * 0.28 + turb_n.y, nz));
	vec3 view_sun = normalize((VIEW_MATRIX * vec4(normalize(sun_dir), 0.0)).xyz);

	// Bright atmospheric sky-scatter + sunlit wispy rim.
	float ndl = clamp(dot(view_n, view_sun) * 0.45 + 0.55, 0.0, 1.0);
	float top_hemi = clamp(-centered.y * 0.28 + 0.62 + (billow - 0.5) * 0.24, 0.0, 1.0);
	float thickness = clamp(edge_alpha * 1.05, 0.0, 1.0);
	float rim = (1.0 - thickness) * rim_scatter * (0.50 + 0.50 * ndl);

	vec3 base_rgb = COLOR.rgb * tint_color.rgb;
	vec3 lit = mix(shadow_color * base_rgb, sun_color * base_rgb, clamp(ndl * 0.62 + top_hemi * 0.38, 0.0, 1.0));
	lit *= mix(1.04, 0.92, thickness * (1.0 - ndl));
	lit += sun_color * base_rgb * rim;

	ALBEDO = lit;
	ALPHA = clamp(alpha, 0.0, 0.54);
}
