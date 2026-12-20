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
	mat.set_shader_parameter("sun_color", Color(1.0, 0.95, 0.87))
	mat.set_shader_parameter("shadow_color", Color(0.30, 0.32, 0.34))
	mat.set_shader_parameter("rim_scatter", 0.22)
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


## Ground blast scorch decal with warm dirt/charred-ash center (never a pitch-black hole).
static func make_scorch_tex(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 211
	noise.frequency = 0.065
	noise.fractal_octaves = 4
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y: int in size:
		for x: int in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var dist := sqrt(dx * dx + dy * dy)
			var angle := atan2(dy, dx)
			var ray_noise := noise.get_noise_2d(dx * 30.0, dy * 30.0) * 4.0
			var rays := 0.5 + 0.5 * sin(angle * 11.0 + ray_noise)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var edge := dist - (n - 0.5) * 0.28 - rays * 0.14
			var a := clampf(1.0 - smoothstep(0.24, 0.92, edge), 0.0, 1.0) * 0.78
			var rim := exp(-pow((dist - 0.58) / 0.17, 2.0)) * (0.65 + 0.35 * n)
			var pit := 1.0 - smoothstep(0.08, 0.50, dist)
			var base := lerpf(0.30, 0.12, pit)
			var r := clampf(base + rim * 0.22, 0.0, 1.0)
			var g := clampf(base * 0.90 + rim * 0.17, 0.0, 1.0)
			var b := clampf(base * 0.78 + rim * 0.12, 0.0, 1.0)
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
	noise.frequency = 0.18
	noise.fractal_octaves = 4
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y: int in size:
		var v := (float(y) + 0.5) / float(size)
		var cross := pow(sin(clampf(v, 0.0, 1.0) * PI), 2.15)
		for x: int in size:
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var a := clampf(cross * lerpf(0.42, 1.18, n), 0.0, 1.0)
			var shade := lerpf(0.82, 1.0, n)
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
