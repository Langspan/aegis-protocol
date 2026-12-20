shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Soft volumetric billowing smoke & dust particle shader:
// - True scene-depth proximity fade (no hard clipping against ground/hulls)
// - Multi-octave noise wispy erosion driven by particle lifetime (CUSTOM.y) and random phase (CUSTOM.z)
// - Spherical + turbulent normal directional sun & hemisphere sky lighting (no flat cotton balls)
uniform sampler2D depth_tex : hint_depth_texture, filter_linear_mipmap;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec4 tint_color : source_color = vec4(0.62, 0.60, 0.56, 0.85);
uniform vec3 sun_dir = vec3(0.45, 0.72, 0.52);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.86);
uniform vec3 shadow_color : source_color = vec3(0.30, 0.32, 0.34);
uniform float proximity_fade_distance = 0.68;
uniform float edge_softness = 0.54;
uniform float noise_scale = 1.25;
uniform float billow_speed = 0.22;
uniform float rim_scatter = 0.22;

varying float v_age;
varying float v_seed;

void vertex() {
	v_age = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	v_seed = INSTANCE_CUSTOM.z + fract(float(INSTANCE_ID) * 0.6180339);
	// Camera-facing particle billboard preserving per-particle scale and Z-rotation.
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float rot = INSTANCE_CUSTOM.x;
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
	vec2 drift = vec2(v_age * billow_speed * 0.45, -v_age * billow_speed);

	// Dual-octave FBM & Worley billow sampling with organic swirl distortion.
	vec4 n_low = texture(noise_tex, UV * noise_scale + seed_off + drift * 0.65);
	vec2 warp = (n_low.rg - 0.5) * 0.24;
	vec4 n_hi = texture(noise_tex, UV * (noise_scale * 2.05) + seed_off * 1.7 + warp + drift);

	float billow = n_low.r * 0.60 + n_hi.g * 0.40;
	float wisp = n_low.b * 0.52 + n_hi.a * 0.48;

	// Radial density envelope that strictly reaches 0.0 before the quad edge (dist ~ 0.94).
	float radial = 1.0 - smoothstep(0.06, 0.94, dist);
	// Wispy noise carves ragged, organic cloud edges that thin further as the puff ages.
	float age_erode = mix(0.11, 0.36, smoothstep(0.45, 1.0, v_age));
	float shaped = radial * mix(0.62, 1.38, billow) + (wisp - 0.48) * edge_softness * radial;
	float edge_alpha = smoothstep(age_erode, age_erode + 0.44, shaped);
	// Softly taper outer rim so edges read as thinning vapor rather than round cotton balls.
	edge_alpha *= smoothstep(0.96, 0.50, dist);

	// True depth-buffer proximity fade eliminates hard clipping against terrain & vehicle hulls.
	float raw_depth = texture(depth_tex, SCREEN_UV).r;
	vec4 ndc = vec4(SCREEN_UV * 2.0 - 1.0, raw_depth, 1.0);
	vec4 view_scene = INV_PROJECTION_MATRIX * ndc;
	float scene_z = view_scene.z / view_scene.w;
	float depth_diff = max(VERTEX.z - scene_z, 0.0);
	float prox_fade = smoothstep(0.0, max(proximity_fade_distance, 0.05), depth_diff);

	// Fade gently if camera flies directly inside a large puff.
	float cam_fade = smoothstep(0.22, 1.25, -VERTEX.z);

	float alpha = edge_alpha * COLOR.a * tint_color.a * prox_fade * cam_fade;
	if (alpha < 0.004) {
		discard;
	}

	// Volumetric pseudo-normal: spherical puff dome perturbed by turbulent billow slopes.
	float nz = sqrt(max(1.0 - dot(centered, centered), 0.06));
	vec2 turb_n = (vec2(n_hi.r, n_hi.g) - 0.5) * 1.05;
	vec3 view_n = normalize(vec3(centered.x * 0.72 + turb_n.x, -centered.y * 0.72 + turb_n.y, nz));
	vec3 view_sun = normalize((VIEW_MATRIX * vec4(normalize(sun_dir), 0.0)).xyz);

	// Wrapped Lambertian sunlight + hemisphere sky/ground shading + thin-edge rim scatter.
	float ndl = clamp(dot(view_n, view_sun) * 0.55 + 0.45, 0.0, 1.0);
	float top_hemi = clamp(-centered.y * 0.45 + 0.55 + (billow - 0.5) * 0.28, 0.0, 1.0);
	float thickness = clamp(edge_alpha * 1.12, 0.0, 1.0);
	float rim = (1.0 - thickness) * rim_scatter * (0.45 + 0.55 * ndl);

	vec3 base_rgb = COLOR.rgb * tint_color.rgb;
	vec3 lit = mix(shadow_color * base_rgb, sun_color * base_rgb, clamp(ndl * 0.68 + top_hemi * 0.32, 0.0, 1.0));
	// Internal self-occlusion slightly deepens dense cloud undersides for grounded volume.
	lit *= mix(1.05, 0.84, thickness * (1.0 - ndl));
	lit += sun_color * base_rgb * rim;

	ALBEDO = lit;
	ALPHA = clamp(alpha, 0.0, 0.88);
}
