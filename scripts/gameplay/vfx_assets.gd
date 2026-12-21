## Procedural VFX textures, meshes and materials built in code (zero external assets).
## Owned by WorldView so every resource is freed cleanly when a match ends.
class_name VfxAssets
extends RefCounted

const SMOKE_BILLOW_SHADER := "res://scripts/gameplay/smoke_billow.gdshader"
const SMOKE_CINE_HEIGHT := 7.5
const SMOKE_RTS_HEIGHT := 24.0
const SMOKE_ALPHA_CINE := 0.86
const SMOKE_ALPHA_RTS := 0.36
const DARK_SMOKE_ALPHA_CINE := 0.94
const DARK_SMOKE_ALPHA_RTS := 0.40

var fire_tex: ImageTexture
var smoke_tex: ImageTexture
var billow_noise_tex: ImageTexture
var flare_halo_tex: ImageTexture
var spark_tex: ImageTexture
var ring_tex: ImageTexture
var scorch_tex: ImageTexture
var scorch_normal_tex: ImageTexture
var muzzle_tex: ImageTexture
var dust_tex: ImageTexture

var fire_mat: StandardMaterial3D
var fire_add_mat: StandardMaterial3D
var smoke_mat: StandardMaterial3D
var dark_smoke_mat: StandardMaterial3D
var soft_smoke_mat: ShaderMaterial
var soft_dark_smoke_mat: ShaderMaterial
var soft_dust_mat: ShaderMaterial
var soft_dust_mats: Dictionary[int, ShaderMaterial] = {}
var spark_mat: StandardMaterial3D
var debris_mat: StandardMaterial3D
var frag_mats: Dictionary[int, StandardMaterial3D] = {}
var frag_spark_mat: StandardMaterial3D
var impact_core_mat: StandardMaterial3D
var ring_mat: StandardMaterial3D
var dust_mat: StandardMaterial3D
var muzzle_mat: StandardMaterial3D
var tracer_bullet_mat: StandardMaterial3D
var tracer_red_mat: StandardMaterial3D
var tracer_ap_mat: StandardMaterial3D
var tracer_he_mat: StandardMaterial3D
var missile_mat: StandardMaterial3D
var missile_trail_mat: StandardMaterial3D
var wreck_mat: StandardMaterial3D

var quad_mesh: QuadMesh
var spark_mesh: ArrayMesh
var debris_mesh: BoxMesh
var frag_shard_mesh: ArrayMesh
var frag_chip_mesh: ArrayMesh
var frag_clod_mesh: ArrayMesh
var frag_spark_mesh: ArrayMesh
var impact_core_mesh: SphereMesh
var ring_mesh: PlaneMesh
var muzzle_mesh: ArrayMesh
var tracer_mesh: ArrayMesh
var flare_core_mesh: SphereMesh
var _billow_shader: Shader


func _init() -> void:
	fire_tex = _make_fire_tex(128)
	smoke_tex = SmokeBillowAssets.make_smoke_tex(128)
	billow_noise_tex = SmokeBillowAssets.make_billow_noise_tex(128)
	flare_halo_tex = SmokeBillowAssets.make_flare_halo_tex(64)
	spark_tex = _make_spark_tex(64)
	ring_tex = _make_ring_tex(128)
	scorch_tex = SmokeBillowAssets.make_scorch_tex(128)
	scorch_normal_tex = WreckageFx.make_crater_normal_tex(128)
	muzzle_tex = VfxEjectaAssets.make_muzzle_tex(64)
	dust_tex = SmokeBillowAssets.make_dust_tex(128)
	_billow_shader = load(SmokeBillowAssets.SHADER_PATH) as Shader
	_build_meshes()
	_build_materials()


func _build_meshes() -> void:
	quad_mesh = QuadMesh.new()
	quad_mesh.size = Vector2.ONE
	spark_mesh = _crossed_quad(0.08, 0.44)
	debris_mesh = BoxMesh.new()
	debris_mesh.size = Vector3(0.15, 0.08, 0.22)
	frag_spark_mesh = _crossed_quad(0.06, 0.28)
	VfxEjectaAssets.populate_meshes(self)
	ring_mesh = PlaneMesh.new()
	ring_mesh.size = Vector2.ONE
	muzzle_mesh = _star_mesh(0.85)
	tracer_mesh = _crossed_quad_z(0.095, 1.0)
	flare_core_mesh = SphereMesh.new()
	flare_core_mesh.radius = 0.028
	flare_core_mesh.height = 0.056
	flare_core_mesh.radial_segments = 10
	flare_core_mesh.rings = 6


func _build_materials() -> void:
	fire_mat = _emissive_billboard(fire_tex, Color(1.0, 1.0, 1.0, 1.0), 0.5)
	fire_add_mat = _additive_billboard(fire_tex, Color(1.0, 0.9, 0.75, 1.0), 0.4)
	smoke_mat = _smoke_billboard(smoke_tex, Color(0.68, 0.65, 0.61, SMOKE_ALPHA_RTS), 1.15)
	dark_smoke_mat = _smoke_billboard(
		smoke_tex, Color(0.36, 0.34, 0.32, DARK_SMOKE_ALPHA_RTS), 1.15
	)
	soft_smoke_mat = make_billow_smoke_mat(
		Color(0.60, 0.57, 0.52, SMOKE_ALPHA_RTS), 0.72, 0.54, 1.24
	)
	soft_dark_smoke_mat = make_billow_smoke_mat(
		Color(0.32, 0.30, 0.28, DARK_SMOKE_ALPHA_RTS), 0.75, 0.56, 1.28
	)
	soft_dust_mat = make_billow_smoke_mat(Color(0.60, 0.54, 0.45, 0.68), 0.48, 0.58, 1.15)
	VfxEjectaAssets.populate_materials(self)
	spark_mat = _additive_aligned(spark_tex, Color(2.2, 1.45, 0.58, 1.0))
	debris_mat = StandardMaterial3D.new()
	debris_mat.albedo_color = Color(0.16, 0.14, 0.13)
	debris_mat.roughness = 0.9
	debris_mat.vertex_color_use_as_albedo = true
	ring_mat = StandardMaterial3D.new()
	ring_mat.albedo_texture = ring_tex
	ring_mat.albedo_color = Color(1.15, 0.85, 0.5, 0.6)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ring_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	ring_mat.vertex_color_use_as_albedo = true
	dust_mat = _smoke_billboard(dust_tex, Color(0.88, 0.78, 0.62, 0.24), 1.2)
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	muzzle_mat = _additive_aligned(muzzle_tex, Color(3.0, 2.1, 0.85, 1.0))
	tracer_bullet_mat = _additive_aligned(spark_tex, Color(2.8, 2.1, 0.90, 1.0))
	tracer_red_mat = _additive_aligned(spark_tex, Color(3.2, 0.72, 0.28, 1.0))
	tracer_ap_mat = _additive_aligned(spark_tex, Color(3.8, 2.7, 1.10, 1.0))
	tracer_he_mat = _additive_aligned(spark_tex, Color(3.2, 1.35, 0.36, 1.0))
	missile_mat = _additive_aligned(spark_tex, Color(4.2, 2.6, 1.05, 1.0))
	missile_trail_mat = _smoke_billboard(smoke_tex, Color(0.86, 0.85, 0.82, 0.62), 0.75)
	wreck_mat = StandardMaterial3D.new()
	wreck_mat.albedo_color = Color(0.14, 0.12, 0.11)
	wreck_mat.roughness = 0.90
	wreck_mat.metallic = 0.34
	wreck_mat.uv1_triplanar = true
	wreck_mat.uv1_scale = Vector3.ONE * 0.65
	var rust_norm := ModelLibrary.texture_path("rust_metal", "normal")
	if rust_norm != "" and ResourceLoader.exists(rust_norm):
		wreck_mat.normal_enabled = true
		wreck_mat.normal_texture = load(rust_norm) as Texture2D
		wreck_mat.normal_scale = 0.85
	var rust_rough := ModelLibrary.texture_path("rust_metal", "roughness")
	if rust_rough != "" and ResourceLoader.exists(rust_rough):
		wreck_mat.roughness_texture = load(rust_rough) as Texture2D


## Returns a shared surface-matched soft billow dust ShaderMaterial for `kind`.
func surface_dust_mat(kind: CombatSurface.Kind) -> ShaderMaterial:
	return soft_dust_mats.get(int(kind), soft_dust_mat) as ShaderMaterial


## Returns a shared opaque ejecta material matched to `kind`.
func surface_frag_mat(kind: CombatSurface.Kind) -> StandardMaterial3D:
	return frag_mats.get(int(kind), debris_mat) as StandardMaterial3D


## Returns a distinct procedural mesh shape suited to `kind` (metal shard, concrete chip, clod).
func surface_frag_mesh(kind: CombatSurface.Kind, variant: int = 0) -> Mesh:
	return VfxEjectaAssets.mesh_for_surface(self, kind, variant)


## Builds a soft volumetric billowing smoke/dust ShaderMaterial with depth proximity fade.
func make_billow_smoke_mat(
	tint: Color, prox_dist := 0.70, edge_soft := 0.56, n_scale := 1.28, billow_spd := 0.24
) -> ShaderMaterial:
	return SmokeBillowAssets.make_material(
		_billow_shader, billow_noise_tex, tint, prox_dist, edge_soft, n_scale, billow_spd
	)


## Syncs both legacy and soft-billow smoke tints from Presentation blend t.
func sync_presentation_smoke(alpha_mul: float, blend_t: float) -> void:
	var light_a := clampf(SMOKE_ALPHA_CINE * alpha_mul, 0.12, 1.0)
	var shade := lerpf(0.28, 0.46, blend_t)
	var dark_a := clampf(DARK_SMOKE_ALPHA_CINE * alpha_mul, 0.14, 1.0)
	smoke_mat.albedo_color.a = light_a
	dark_smoke_mat.albedo_color = Color(shade, shade * 0.96, shade * 0.92, dark_a)
	if soft_smoke_mat != null:
		var sc: Color = soft_smoke_mat.get_shader_parameter("tint_color")
		soft_smoke_mat.set_shader_parameter("tint_color", Color(sc.r, sc.g, sc.b, light_a))
	if soft_dark_smoke_mat != null:
		soft_dark_smoke_mat.set_shader_parameter(
			"tint_color", Color(shade, shade * 0.95, shade * 0.90, dark_a)
		)


## Thins smoke opacity from the high RTS view while keeping richer plumes at cinematic height.
func update_smoke_for_camera_height(cam_y: float) -> void:
	var rts_blend := clampf(
		(cam_y - SMOKE_CINE_HEIGHT) / (SMOKE_RTS_HEIGHT - SMOKE_CINE_HEIGHT), 0.0, 1.0
	)
	var light_a := lerpf(SMOKE_ALPHA_CINE, SMOKE_ALPHA_RTS, rts_blend)
	var shade := lerpf(0.28, 0.46, rts_blend)
	var dark_a := lerpf(DARK_SMOKE_ALPHA_CINE, DARK_SMOKE_ALPHA_RTS, rts_blend)
	if smoke_mat != null:
		smoke_mat.albedo_color.a = light_a
	if dark_smoke_mat != null:
		dark_smoke_mat.albedo_color = Color(shade, shade * 0.96, shade * 0.92, dark_a)
	if soft_smoke_mat != null:
		var c: Color = soft_smoke_mat.get_shader_parameter("tint_color")
		soft_smoke_mat.set_shader_parameter("tint_color", Color(c.r, c.g, c.b, light_a))
	if soft_dark_smoke_mat != null:
		soft_dark_smoke_mat.set_shader_parameter(
			"tint_color", Color(shade, shade * 0.95, shade * 0.90, dark_a)
		)


func _emissive_billboard(tex: Texture2D, tint: Color, fade_dist: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = tint
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.proximity_fade_enabled = true
	mat.proximity_fade_distance = fade_dist
	return mat


func _additive_billboard(tex: Texture2D, tint: Color, fade_dist: float) -> StandardMaterial3D:
	var mat := _emissive_billboard(tex, tint, fade_dist)
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return mat


func _smoke_billboard(tex: Texture2D, tint: Color, fade_dist: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = tint
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	mat.roughness = 1.0
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.proximity_fade_enabled = true
	mat.proximity_fade_distance = fade_dist
	return mat


func _additive_aligned(tex: Texture2D, tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = tint
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return mat


func _make_fire_tex(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 41
	noise.frequency = 0.055
	noise.fractal_octaves = 4
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in size:
		for x in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var dist := sqrt(dx * dx + dy * dy)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var radial := clampf(1.0 - dist + (n - 0.45) * 0.42, 0.0, 1.0)
			var alpha := pow(radial, 1.6)
			var core := clampf(1.0 - dist * 1.4 + n * 0.25, 0.0, 1.0)
			var lum := lerpf(0.65, 1.0, core)
			img.set_pixel(x, y, Color(lum, lum * lerpf(0.75, 1.0, core), lum * core, alpha))
	return ImageTexture.create_from_image(img)


func _make_spark_tex(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in size:
		for x in size:
			var dx := absf((float(x) + 0.5 - half) / half)
			var dy := absf((float(y) + 0.5 - half) / half)
			var gx := clampf(1.0 - dx * 1.35, 0.0, 1.0)
			var gy := clampf(1.0 - dy * 1.02, 0.0, 1.0)
			var a := pow(gx, 1.2) * pow(gy, 1.1)
			img.set_pixel(x, y, Color(1.0, 0.96, 0.88, a))
	return ImageTexture.create_from_image(img)


func _make_ring_tex(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.09
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in size:
		for x in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var dist := sqrt(dx * dx + dy * dy)
			var n := noise.get_noise_2d(float(x), float(y)) * 0.08
			var band := 1.0 - clampf(absf(dist - 0.74 + n) / 0.22, 0.0, 1.0)
			var a := pow(band, 2.0) * (1.0 - smoothstep(0.9, 1.0, dist))
			img.set_pixel(x, y, Color(1.0, 0.9, 0.75, a))
	return ImageTexture.create_from_image(img)


func _crossed_quad(width: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var hh := height * 0.5
	var a0 := Vector3(-hw, -hh, 0)
	var b0 := Vector3(hw, -hh, 0)
	var c0 := Vector3(hw, hh, 0)
	var d0 := Vector3(-hw, hh, 0)
	_add_quad(st, a0, b0, c0, d0)
	var a1 := Vector3(0, -hh, -hw)
	var b1 := Vector3(0, -hh, hw)
	var c1 := Vector3(0, hh, hw)
	var d1 := Vector3(0, hh, -hw)
	_add_quad(st, a1, b1, c1, d1)
	return st.commit()


func _crossed_quad_z(width: float, length: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := width * 0.5
	var hl := length * 0.5
	var a0 := Vector3(-hw, 0, -hl)
	var b0 := Vector3(hw, 0, -hl)
	var c0 := Vector3(hw, 0, hl)
	var d0 := Vector3(-hw, 0, hl)
	_add_quad(st, a0, b0, c0, d0)
	var a1 := Vector3(0, -hw, -hl)
	var b1 := Vector3(0, hw, -hl)
	var c1 := Vector3(0, hw, hl)
	var d1 := Vector3(0, -hw, hl)
	_add_quad(st, a1, b1, c1, d1)
	return st.commit()


func _star_mesh(size: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size * 0.5
	_add_quad(st, Vector3(-h, -h, 0), Vector3(h, -h, 0), Vector3(h, h, 0), Vector3(-h, h, 0))
	_add_quad(st, Vector3(0, -h, -h), Vector3(0, -h, h), Vector3(0, h, h), Vector3(0, h, -h))
	_add_quad(st, Vector3(-h, 0, -h), Vector3(h, 0, -h), Vector3(h, 0, h), Vector3(-h, 0, h))
	return st.commit()


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_uv(Vector2(0, 1))
	st.add_vertex(a)
	st.set_uv(Vector2(1, 1))
	st.add_vertex(b)
	st.set_uv(Vector2(1, 0))
	st.add_vertex(c)
	st.set_uv(Vector2(0, 1))
	st.add_vertex(a)
	st.set_uv(Vector2(1, 0))
	st.add_vertex(c)
	st.set_uv(Vector2(0, 0))
	st.add_vertex(d)


## Builds a GradientTexture1D with HDR enabled for hot additive fire/spark ramps.
static func hdr_ramp(offsets: Array[float], colors: Array[Color]) -> GradientTexture1D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array(offsets)
	grad.colors = PackedColorArray(colors)
	var tex := GradientTexture1D.new()
	tex.use_hdr = true
	tex.gradient = grad
	return tex


## Builds a smooth CurveTexture from [t, value] pairs.
static func curve_tex(points: Array[Vector2]) -> CurveTexture:
	var curve := Curve.new()
	curve.max_value = 3.0
	for p in points:
		curve.add_point(p)
	var tex := CurveTexture.new()
	tex.curve = curve
	return tex
