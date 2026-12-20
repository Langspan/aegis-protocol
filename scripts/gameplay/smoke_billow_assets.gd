## Procedural textures and ShaderMaterials for soft volumetric billowing smoke,
## rotor-wash dust, and pinpoint HDR flare halos (zero external assets).
class_name SmokeBillowAssets
extends RefCounted

const SHADER_PATH := "res://scripts/gameplay/smoke_billow.gdshader"


## Builds a soft volumetric billowing smoke/dust ShaderMaterial with depth proximity fade.
static func make_material(
	shader: Shader,
	noise_tex: Texture2D,
	tint: Color,
	prox_dist := 0.70,
	edge_soft := 0.56,
	n_scale := 1.28,
	billow_spd := 0.24
) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("noise_tex", noise_tex)
	mat.set_shader_parameter("tint_color", tint)
	mat.set_shader_parameter("proximity_fade_distance", prox_dist)
	mat.set_shader_parameter("edge_softness", edge_soft)
	mat.set_shader_parameter("noise_scale", n_scale)
	mat.set_shader_parameter("billow_speed", billow_spd)
	mat.set_shader_parameter("sun_dir", Vector3(0.48, 0.74, 0.46))
	mat.set_shader_parameter("sun_color", Color(1.0, 0.96, 0.89))
	mat.set_shader_parameter("shadow_color", Color(0.58, 0.60, 0.61))
	mat.set_shader_parameter("rim_scatter", 0.32)
	mat.set_shader_parameter("puff_aspect", Vector2(1.42, 0.86))
	mat.set_shader_parameter("rotation_scale", 0.80)
	return mat


## Seamless 4-channel RGBA cloud noise: R=low FBM, G=high FBM, B=Worley lobes, A=wispy edges.
static func make_billow_noise_tex(size: int) -> ImageTexture:
	var fbm_low := FastNoiseLite.new()
	fbm_low.seed = 419
	fbm_low.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fbm_low.frequency = 0.035
	fbm_low.fractal_octaves = 4
	var fbm_hi := FastNoiseLite.new()
	fbm_hi.seed = 733
	fbm_hi.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	fbm_hi.frequency = 0.085
	fbm_hi.fractal_octaves = 5
	var cell := FastNoiseLite.new()
	cell.seed = 977
	cell.noise_type = FastNoiseLite.TYPE_CELLULAR
	cell.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	cell.frequency = 0.055
	var wisp := FastNoiseLite.new()
	wisp.seed = 1291
	wisp.noise_type = FastNoiseLite.TYPE_PERLIN
	wisp.frequency = 0.11
	wisp.fractal_octaves = 4
	var img_r := fbm_low.get_seamless_image(size, size)
	var img_g := fbm_hi.get_seamless_image(size, size)
	var img_b := cell.get_seamless_image(size, size)
	var img_a := wisp.get_seamless_image(size, size)
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y: int in size:
		for x: int in size:
			var r := img_r.get_pixel(x, y).r
			var g := img_g.get_pixel(x, y).r
			var b := 1.0 - img_b.get_pixel(x, y).r
			var a := img_a.get_pixel(x, y).r
			img.set_pixel(x, y, Color(r, g, b, a))
	return ImageTexture.create_from_image(img)


## Pinpoint radial glow texture for HDR countermeasure flares.
static func make_flare_halo_tex(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y: int in size:
		for x: int in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var dist := sqrt(dx * dx + dy * dy)
			var core := exp(-dist * dist * 32.0)
			var halo := pow(clampf(1.0 - dist, 0.0, 1.0), 4.2) * 0.38
			var a := clampf(core + halo, 0.0, 1.0)
			var warm := clampf(1.0 - dist * 0.7, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, lerpf(0.76, 0.98, warm), lerpf(0.32, 0.88, warm), a))
	return ImageTexture.create_from_image(img)


## Wispy multi-octave smoke sprite that thins smoothly to zero before the quad edge.
static func make_smoke_tex(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 109
	noise.frequency = 0.048
	noise.fractal_octaves = 5
	var wisp_noise := FastNoiseLite.new()
	wisp_noise.seed = 313
	wisp_noise.frequency = 0.095
	wisp_noise.fractal_octaves = 4
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y: int in size:
		for x: int in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var dist := sqrt(dx * dx + dy * dy)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var w := wisp_noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var radial := 1.0 - smoothstep(0.12, 0.92, dist)
			var shaped := radial * lerpf(0.45, 1.25, n) + (w - 0.5) * 0.42 * radial
			var alpha := smoothstep(0.20, 0.82, shaped) * (1.0 - smoothstep(0.68, 0.94, dist))
			var sun_shade := clampf(
				0.74 - dy * 0.24 - dx * 0.12 + (n - 0.5) * 0.28 + (w - 0.5) * 0.12, 0.38, 0.96
			)
			img.set_pixel(x, y, Color(sun_shade, sun_shade * 0.98, sun_shade * 0.95, alpha))
	return ImageTexture.create_from_image(img)


## Irregular ground blast scorch decal with disturbed soil & ash (never a round black hole).
static func make_scorch_tex(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 211
	noise.frequency = 0.055
	noise.fractal_octaves = 4
	var grain := FastNoiseLite.new()
	grain.seed = 547
	grain.frequency = 0.16
	grain.fractal_octaves = 3
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y: int in size:
		for x: int in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var raw_d := sqrt(dx * dx + dy * dy)
			# WHY: domain-warped coordinates break circularity so blast scars read as torn dirt.
			var wx := noise.get_noise_2d(float(x) + 19.0, float(y) - 11.0) * 0.28
			var wy := noise.get_noise_2d(float(x) - 23.0, float(y) + 17.0) * 0.28
			var dist := sqrt((dx + wx) * (dx + wx) + (dy + wy) * (dy + wy))
			var angle := atan2(dy + wy * 0.5, dx + wx * 0.5)
			var ray_n := noise.get_noise_2d(dx * 22.0, dy * 22.0) * 3.6
			var rays := pow(0.5 + 0.5 * sin(angle * 7.0 + ray_n), 1.6)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var g_n := grain.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var edge := dist - (n - 0.5) * 0.24 - rays * 0.18
			var guard := 1.0 - smoothstep(0.76, 0.96, raw_d)
			var a := clampf(1.0 - smoothstep(0.18, 0.88, edge), 0.0, 1.0) * guard
			a *= lerpf(0.46, 0.72, g_n) * 0.72
			var char_zone := (1.0 - smoothstep(0.08, 0.56, dist)) * lerpf(0.65, 1.0, n)
			var base := lerpf(0.39, 0.24, char_zone) + (g_n - 0.5) * 0.09
			var r := clampf(base * 1.03, 0.0, 1.0)
			var g := clampf(base * 0.95, 0.0, 1.0)
			var b := clampf(base * 0.83, 0.0, 1.0)
			img.set_pixel(x, y, Color(r, g, b, a))
	return ImageTexture.create_from_image(img)


## Soft feathered ambient dust sprite texture.
static func make_dust_tex(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 307
	noise.frequency = 0.032
	noise.fractal_octaves = 3
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y: int in size:
		for x: int in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := ((float(y) + 0.5 - half) / half) * 1.4
			var dist := sqrt(dx * dx + dy * dy)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var a := clampf(1.0 - dist, 0.0, 1.0) * lerpf(0.35, 1.0, n)
			a = pow(a, 1.8)
			img.set_pixel(x, y, Color(1.0, 0.94, 0.82, a))
	return ImageTexture.create_from_image(img)


## Cross-feathered wispy smoke ribbon texture for countermeasure flare trails.
static func make_ribbon_tex(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 613
	noise.frequency = 0.15
	noise.fractal_octaves = 4
	var wisp := FastNoiseLite.new()
	wisp.seed = 821
	wisp.frequency = 0.09
	wisp.fractal_octaves = 3
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y: int in size:
		var v := (float(y) + 0.5) / float(size)
		var cross := pow(sin(clampf(v, 0.0, 1.0) * PI), 2.55)
		for x: int in size:
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var w := wisp.get_noise_2d(float(x) * 1.4, float(y) * 0.7) * 0.5 + 0.5
			var a := clampf(cross * lerpf(0.26, 1.05, n) * lerpf(0.45, 1.0, w), 0.0, 1.0)
			var shade := lerpf(0.84, 1.0, n)
			img.set_pixel(x, y, Color(shade, shade, shade * 0.98, a))
	return ImageTexture.create_from_image(img)


## Builds the pinpoint HDR flare core, radial glare halo, and soft smoke-ribbon materials.
static func make_flare_materials(flare_halo_tex: Texture2D, ribbon_tex: Texture2D) -> Dictionary:
	var core := StandardMaterial3D.new()
	# WHY: tiny pinpoint core with high HDR luminance blooms vividly under ACES without blobbing.
	core.albedo_color = Color(18.0, 14.8, 6.8, 1.0)
	core.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var halo := StandardMaterial3D.new()
	halo.albedo_texture = flare_halo_tex
	halo.albedo_color = Color(6.4, 5.1, 2.2, 0.65)
	halo.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	halo.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	halo.billboard_keep_scale = true
	halo.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var ribbon := StandardMaterial3D.new()
	ribbon.albedo_texture = ribbon_tex
	ribbon.albedo_color = Color(0.92, 0.91, 0.88, 0.62)
	ribbon.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ribbon.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	ribbon.roughness = 1.0
	ribbon.cull_mode = BaseMaterial3D.CULL_DISABLED
	ribbon.vertex_color_use_as_albedo = true
	ribbon.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	ribbon.proximity_fade_enabled = true
	ribbon.proximity_fade_distance = 0.45
	return {"core": core, "halo": halo, "ribbon": ribbon}


## ParticleProcessMaterial for soft drifting flare trail wisps (dissolves within ~1.65 s).
static func make_flare_wisp_pm() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.22, 0.06, 0.10)
	pm.spread = 22.0
	pm.initial_velocity_min = 0.08
	pm.initial_velocity_max = 0.24
	pm.damping_min = 0.20
	pm.damping_max = 0.45
	pm.gravity = Vector3(0.28, 0.04, 0.14)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -18.0
	pm.angular_velocity_max = 18.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 0.14
	pm.scale_max = 0.28
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.48), Vector2(0.35, 1.05), Vector2(1.0, 1.75)]
	)
	pm.color_ramp = (
		VfxAssets
		. hdr_ramp(
			[0.0, 0.15, 0.60, 1.0],
			[
				Color(0.92, 0.91, 0.89, 0.0),
				Color(0.92, 0.91, 0.89, 0.34),
				Color(0.86, 0.85, 0.83, 0.18),
				Color(0.80, 0.79, 0.77, 0.0),
			]
		)
	)
	return pm


## Appends one camera-facing quad segment to a flare smoke ImmediateMesh ribbon.
static func add_ribbon_quad(
	mesh: ImmediateMesh,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	u0: float,
	u1: float,
	c0: Color,
	c1: Color
) -> void:
	mesh.surface_set_color(c0)
	mesh.surface_set_uv(Vector2(u0, 0.0))
	mesh.surface_add_vertex(a)
	mesh.surface_set_color(c0)
	mesh.surface_set_uv(Vector2(u0, 1.0))
	mesh.surface_add_vertex(b)
	mesh.surface_set_color(c1)
	mesh.surface_set_uv(Vector2(u1, 1.0))
	mesh.surface_add_vertex(c)
	mesh.surface_set_color(c0)
	mesh.surface_set_uv(Vector2(u0, 0.0))
	mesh.surface_add_vertex(a)
	mesh.surface_set_color(c1)
	mesh.surface_set_uv(Vector2(u1, 1.0))
	mesh.surface_add_vertex(c)
	mesh.surface_set_color(c1)
	mesh.surface_set_uv(Vector2(u1, 0.0))
	mesh.surface_add_vertex(d)


## Builds one camera-facing continuous flare smoke ribbon into `mesh`.
static func emit_flare_ribbon(
	mesh: ImmediateMesh,
	pts: Array,
	ages: Array,
	cam_local: Vector3,
	burning: bool,
	tip_pos: Vector3,
	trail_life_sec: float
) -> void:
	var count := pts.size() + (1 if burning else 0)
	if count < 2:
		return
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	var prev_u := 0.0
	var prev_a := 0.0
	for i: int in count:
		var p: Vector3 = tip_pos if (burning and i == count - 1) else (pts[i] as Vector3)
		var pt_age: float = 0.0 if (burning and i == count - 1) else float(ages[i])
		var p_prev: Vector3 = pts[maxi(i - 1, 0)] as Vector3 if i > 0 else p
		var p_next: Vector3 = (
			tip_pos
			if (burning and i + 1 == count - 1)
			else (pts[mini(i + 1, pts.size() - 1)] as Vector3)
		)
		var tang := p_next - p_prev
		tang = tang.normalized() if tang.length_squared() >= 0.0001 else Vector3.UP
		var side := tang.cross((cam_local - p).normalized())
		side = side.normalized() if side.length_squared() >= 0.0001 else Vector3.RIGHT
		var life_t := clampf(pt_age / trail_life_sec, 0.0, 1.0)
		var half_w := lerpf(0.013, 0.058, pow(life_t, 0.72))
		var tail_fade := pow(1.0 - smoothstep(0.15, 1.0, life_t), 1.35)
		var head_fade := smoothstep(0.0, 0.05, float(i) / float(maxi(count - 1, 1)))
		var alpha := clampf(tail_fade * (0.28 + 0.72 * head_fade), 0.0, 1.0)
		var cur_l := p - side * half_w
		var cur_r := p + side * half_w
		var cur_u := float(i) * 0.25
		if i > 0:
			var c0 := Color(0.90, 0.89, 0.86, prev_a)
			var c1 := Color(0.90, 0.89, 0.86, alpha)
			add_ribbon_quad(mesh, prev_l, prev_r, cur_r, cur_l, prev_u, cur_u, c0, c1)
		prev_l = cur_l
		prev_r = cur_r
		prev_u = cur_u
		prev_a = alpha


## Tunes shared VfxAssets explosion dust & dark smoke billow ShaderMaterials once.
static func configure_explosion_billows(assets: VfxAssets) -> void:
	if assets.soft_dust_mat != null:
		assets.soft_dust_mat.set_shader_parameter("tint_color", Color(0.80, 0.76, 0.69, 0.50))
		assets.soft_dust_mat.set_shader_parameter("puff_aspect", Vector2(2.05, 0.64))
		assets.soft_dust_mat.set_shader_parameter("rotation_scale", 0.22)
		assets.soft_dust_mat.set_shader_parameter("edge_softness", 0.72)
		assets.soft_dust_mat.set_shader_parameter("billow_speed", 0.34)
	if assets.soft_dark_smoke_mat != null:
		assets.soft_dark_smoke_mat.set_shader_parameter("puff_aspect", Vector2(1.48, 0.90))
		assets.soft_dark_smoke_mat.set_shader_parameter("rotation_scale", 0.58)
		assets.soft_dark_smoke_mat.set_shader_parameter("edge_softness", 0.70)
		assets.soft_dark_smoke_mat.set_shader_parameter("billow_speed", 0.28)
