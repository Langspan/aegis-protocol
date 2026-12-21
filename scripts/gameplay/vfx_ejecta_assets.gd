## Procedural angular ejecta fragment meshes, surface-matched dust/fragment materials,
## and localized HDR impact core resources built for VfxAssets (zero external assets).
class_name VfxEjectaAssets
extends RefCounted

const ALL_KINDS: Array[int] = [
	CombatSurface.Kind.SAND,
	CombatSurface.Kind.SOIL,
	CombatSurface.Kind.GRAVEL,
	CombatSurface.Kind.ASPHALT,
	CombatSurface.Kind.CONCRETE,
	CombatSurface.Kind.WATER,
	CombatSurface.Kind.ARMOR,
	CombatSurface.Kind.INFANTRY,
]


## Builds distinct angular fragment meshes (metal shard, concrete chip, earthen clod, impact core).
static func populate_meshes(assets: VfxAssets) -> void:
	assets.frag_shard_mesh = _make_shard_mesh()
	assets.frag_chip_mesh = _make_chip_mesh()
	assets.frag_clod_mesh = _make_clod_mesh()
	assets.impact_core_mesh = SphereMesh.new()
	assets.impact_core_mesh.radius = 0.24
	assets.impact_core_mesh.height = 0.48
	assets.impact_core_mesh.radial_segments = 12
	assets.impact_core_mesh.rings = 6


## Builds shared surface-matched dust billow, opaque ejecta, hot spark, and impact-core materials.
static func populate_materials(assets: VfxAssets) -> void:
	assets.soft_dust_mats.clear()
	assets.frag_mats.clear()
	for k_val: int in ALL_KINDS:
		var kind := k_val as CombatSurface.Kind
		var dc := CombatSurface.dust_color(kind)
		var base_a := 0.48 if kind != CombatSurface.Kind.ARMOR else 0.36
		if kind == CombatSurface.Kind.ASPHALT:
			base_a = 0.40
		elif kind == CombatSurface.Kind.CONCRETE:
			base_a = 0.46
		var dmat := assets.make_billow_smoke_mat(
			Color(dc.r, dc.g, dc.b, base_a), 0.36, 0.72, 1.24, 0.34
		)
		dmat.set_shader_parameter("puff_aspect", Vector2(2.05, 0.62))
		dmat.set_shader_parameter("rotation_scale", 0.22)
		assets.soft_dust_mats[k_val] = dmat
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = CombatSurface.ejecta_color(kind)
		# WHY: painted/charred tank steel uses moderate metallic/roughness so facets never crush black.
		fmat.metallic = 0.26 if kind == CombatSurface.Kind.ARMOR else 0.04
		fmat.roughness = 0.72 if kind == CombatSurface.Kind.ARMOR else 0.90
		fmat.cull_mode = BaseMaterial3D.CULL_DISABLED
		if assets.wreck_mat != null and assets.wreck_mat.normal_texture != null:
			fmat.normal_enabled = true
			fmat.normal_texture = assets.wreck_mat.normal_texture
			fmat.normal_scale = 0.65 if kind == CombatSurface.Kind.ARMOR else 0.45
		assets.frag_mats[k_val] = fmat
	assets.frag_spark_mat = StandardMaterial3D.new()
	assets.frag_spark_mat.albedo_color = Color(3.0, 1.75, 0.50, 1.0)
	assets.frag_spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	assets.frag_spark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	# WHY: tight HDR core blooms locally under ACES without washing out the target silhouette.
	assets.impact_core_mat = StandardMaterial3D.new()
	assets.impact_core_mat.albedo_color = Color(5.8, 4.2, 1.9, 1.0)
	assets.impact_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	assets.debris_mat = StandardMaterial3D.new()
	# WHY: keep base albedo light since vertex_color_use_as_albedo multiplies by particle color ramp.
	assets.debris_mat.albedo_color = Color(0.76, 0.74, 0.70)
	assets.debris_mat.metallic = 0.22
	assets.debris_mat.roughness = 0.82
	assets.debris_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	assets.debris_mat.vertex_color_use_as_albedo = true
	if assets.wreck_mat != null and assets.wreck_mat.normal_texture != null:
		assets.debris_mat.normal_enabled = true
		assets.debris_mat.normal_texture = assets.wreck_mat.normal_texture
		assets.debris_mat.normal_scale = 0.55


## Builds per-surface shared vehicle-dust billow materials for CombatVfx.
static func build_vehicle_dust_mats(
	assets: VfxAssets, biome: String
) -> Dictionary[int, ShaderMaterial]:
	var out: Dictionary[int, ShaderMaterial] = {}
	for k_val: int in [
		CombatSurface.Kind.SAND,
		CombatSurface.Kind.SOIL,
		CombatSurface.Kind.GRAVEL,
		CombatSurface.Kind.CONCRETE,
		CombatSurface.Kind.ASPHALT,
		CombatSurface.Kind.WATER,
	]:
		var kind := k_val as CombatSurface.Kind
		var c := CombatSurface.dust_color(kind, biome)
		var base_a := 0.42 * maxf(CombatSurface.vehicle_dust_strength(kind), 0.14)
		var mat := assets.make_billow_smoke_mat(
			Color(c.r, c.g, c.b, base_a), 0.42, 0.72, 1.18, 0.30
		)
		mat.set_shader_parameter("puff_aspect", Vector2(1.95, 0.64))
		mat.set_shader_parameter("rotation_scale", 0.20)
		out[k_val] = mat
	return out


## Returns a distinct procedural mesh shape suited to `kind` (metal shard, concrete chip, clod).
static func mesh_for_surface(assets: VfxAssets, kind: CombatSurface.Kind, variant: int) -> Mesh:
	if kind == CombatSurface.Kind.ARMOR:
		return assets.frag_shard_mesh if variant % 3 != 2 else assets.frag_chip_mesh
	if kind == CombatSurface.Kind.ASPHALT or kind == CombatSurface.Kind.CONCRETE:
		return assets.frag_chip_mesh if variant % 3 != 2 else assets.frag_shard_mesh
	return assets.frag_clod_mesh if variant % 4 != 3 else assets.frag_chip_mesh


static func _make_shard_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# WHY: closed beveled armor plate (~0.17x0.044x0.19 m) with CW outward normals lights every face.
	var top: Array[Vector3] = [
		Vector3(0.085, 0.020, -0.040),
		Vector3(0.060, 0.022, 0.085),
		Vector3(-0.055, 0.019, 0.095),
		Vector3(-0.080, 0.021, -0.025),
		Vector3(-0.010, 0.023, -0.092),
	]
	var bot: Array[Vector3] = [
		Vector3(0.072, -0.020, -0.032),
		Vector3(0.052, -0.021, 0.074),
		Vector3(-0.048, -0.022, 0.082),
		Vector3(-0.070, -0.019, -0.020),
		Vector3(-0.008, -0.020, -0.080),
	]
	var top_c := Vector3(0.0, 0.024, 0.004)
	var bot_c := Vector3(0.0, -0.023, 0.004)
	var n := top.size()
	for i: int in n:
		var j := (i + 1) % n
		_add_tri_facet(st, top_c, top[i], top[j])
		_add_tri_facet(st, bot_c, bot[j], bot[i])
		_add_tri_facet(st, top[i], bot[i], bot[j])
		_add_tri_facet(st, top[i], bot[j], top[j])
	return st.commit()


static func _make_chip_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var b0 := Vector3(-0.082, -0.038, -0.076)
	var b1 := Vector3(0.086, -0.038, -0.042)
	var b2 := Vector3(0.062, -0.038, 0.086)
	var b3 := Vector3(-0.074, -0.038, 0.064)
	var t0 := Vector3(-0.062, 0.038, -0.056)
	var t1 := Vector3(0.056, 0.042, -0.036)
	var t2 := Vector3(0.038, 0.032, 0.068)
	var t3 := Vector3(-0.056, 0.036, 0.048)
	_add_tri_facet(st, t0, t1, t2)
	_add_tri_facet(st, t0, t2, t3)
	_add_tri_facet(st, b2, b1, b0)
	_add_tri_facet(st, b3, b2, b0)
	for pair: Array in [[b0, b1, t1, t0], [b1, b2, t2, t1], [b2, b3, t3, t2], [b3, b0, t0, t3]]:
		_add_tri_facet(st, pair[0] as Vector3, pair[1] as Vector3, pair[2] as Vector3)
		_add_tri_facet(st, pair[0] as Vector3, pair[2] as Vector3, pair[3] as Vector3)
	return st.commit()


static func _make_clod_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var top := Vector3(0.008, 0.068, -0.006)
	var bot := Vector3(-0.008, -0.054, 0.006)
	var ring: Array[Vector3] = [
		Vector3(0.078, 0.008, 0.000),
		Vector3(0.036, -0.014, 0.072),
		Vector3(-0.050, 0.014, 0.064),
		Vector3(-0.084, -0.008, -0.014),
		Vector3(-0.028, 0.008, -0.078),
		Vector3(0.058, -0.008, -0.058),
	]
	for i: int in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		_add_tri_facet(st, a, b, top)
		_add_tri_facet(st, b, a, bot)
	return st.commit()


static func _add_tri_facet(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	# WHY: Godot front faces wind clockwise; (c - a).cross(b - a) points strictly outward.
	var n := (c - a).cross(b - a)
	n = n.normalized() if n.length_squared() > 0.00001 else Vector3.UP
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.set_uv(Vector2(v.x * 5.0 + 0.5, v.z * 5.0 + 0.5))
		st.add_vertex(v)


## Builds ParticleProcessMaterial for CombatVfx smoke screens, muzzle puffs, impact puffs, and dust.
static func make_combat_vfx_pm(kind: String) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	var is_scr := kind == "screen"
	var is_muz := kind == "muzzle"
	var is_imp := kind == "impact"
	if is_scr or kind == "dust":
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(2.8, 0.22, 2.2) if is_scr else Vector3(0.85, 0.08, 0.55)
	pm.direction = Vector3(0.24, 0.20, 0.10) if is_scr else Vector3(0.20, 0.08, 0.09)
	if is_muz:
		pm.direction = Vector3(0.0, 0.12, -1.0)
	elif is_imp:
		pm.direction = Vector3(0.0, 0.85, 0.35)
	pm.spread = 38.0 if is_imp else (28.0 if is_muz else 32.0)
	pm.initial_velocity_min = 1.4 if is_muz else (0.9 if is_imp else 0.24)
	pm.initial_velocity_max = 3.2 if is_muz else (2.4 if is_imp else 0.70)
	pm.damping_min = 3.2 if is_imp else (2.6 if is_muz else (0.55 if is_scr else 1.2))
	pm.damping_max = 4.8 if is_imp else (4.2 if is_muz else (0.95 if is_scr else 1.9))
	pm.gravity = CombatSurface.wind_drift(-0.04, 0.36)
	if is_scr:
		pm.gravity = CombatSurface.wind_drift(0.06, 0.42)
	elif is_muz:
		pm.gravity = CombatSurface.wind_drift(0.30, 0.24)
	elif is_imp:
		pm.gravity = CombatSurface.wind_drift(-0.18, 0.35)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	var spin := 8.0 if is_scr else 16.0
	pm.angular_velocity_min = -spin
	pm.angular_velocity_max = spin
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 4.8 if is_scr else (0.72 if is_muz else (0.58 if is_imp else 1.55))
	pm.scale_max = 7.4 if is_scr else (1.40 if is_muz else (1.15 if is_imp else 2.55))
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.56), Vector2(0.35, 1.12), Vector2(1.0, 1.78)]
	)
	var base := Color(0.95, 0.94, 0.92)
	var peak_a := 0.44 if (is_scr or is_muz) else (0.46 if is_imp else 0.38)
	var ramp: Array[Color] = [
		Color(base, 0.0),
		Color(base, peak_a),
		Color(base.r * 0.94, base.g * 0.93, base.b * 0.91, peak_a * 0.65),
		Color(base.r * 0.88, base.g * 0.87, base.b * 0.85, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.16, 0.66, 1.0], ramp)
	return pm


## Builds the tight decelerating ground dust-front ParticleProcessMaterial for ExplosionFx.
static func make_explosion_dust_pm(s: float) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	# WHY: tight ring + strong damping expands as a low dust front that slows and breaks up.
	pm.emission_ring_radius = 0.62 * s
	pm.emission_ring_inner_radius = 0.22 * s
	pm.emission_ring_height = 0.06
	pm.direction = Vector3(0.0, 0.08, 0.0)
	pm.spread = 28.0
	pm.initial_velocity_min = 0.25 * s
	pm.initial_velocity_max = 0.85 * s
	pm.radial_velocity_min = 6.2 * s
	pm.radial_velocity_max = 11.4 * s
	pm.damping_min = 3.8
	pm.damping_max = 5.6
	pm.gravity = CombatSurface.wind_drift(-0.24, 0.65)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 1.55 * s
	pm.scale_max = 2.85 * s
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.42), Vector2(0.28, 1.08), Vector2(0.70, 1.52), Vector2(1.0, 1.85)]
	)
	var dust_cols: Array[Color] = [
		Color(0.96, 0.94, 0.90, 0.0),
		Color(0.95, 0.92, 0.88, 0.56),
		Color(0.90, 0.88, 0.84, 0.30),
		Color(0.86, 0.84, 0.80, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.12, 0.54, 1.0], dust_cols)
	return pm


## Builds helicopter crash smoke-trail ParticleProcessMaterial aligned with scene wind.
static func make_crash_smoke_pm() -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.35
	pm.direction = Vector3.UP
	pm.spread = 28.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 2.0
	pm.gravity = CombatSurface.wind_drift(1.1, 0.72)
	pm.scale_min = 0.85
	pm.scale_max = 1.65
	pm.scale_curve = VfxAssets.curve_tex([Vector2(0.0, 0.45), Vector2(0.4, 1.2), Vector2(1.0, 1.9)])
	var cols: Array[Color] = [
		Color(1.4, 0.55, 0.12, 0.85),
		Color(0.14, 0.13, 0.12, 0.90),
		Color(0.18, 0.17, 0.16, 0.62),
		Color(0.24, 0.23, 0.22, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.14, 0.62, 1.0], cols)
	return pm


## Builds the procedural radial muzzle-star texture used by ProjectileFx.
static func make_muzzle_tex(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in size:
		for x in size:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var dist := sqrt(dx * dx + dy * dy)
			var angle := atan2(dy, dx)
			var spike := (
				pow(maxf(cos(angle * 2.0), 0.0), 3.0) + pow(maxf(sin(angle * 2.0), 0.0), 3.0)
			)
			var core := pow(clampf(1.0 - dist * 1.6, 0.0, 1.0), 1.5)
			var star := clampf(1.0 - dist, 0.0, 1.0) * spike * 0.75
			img.set_pixel(x, y, Color(1.0, 0.92, 0.7, clampf(core + star, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


## Builds grounded ballistic explosion spark ParticleProcessMaterial (gravity + quick fade).
static func make_explosion_sparks_pm(
	s: float, big: bool, gravity_y: float
) -> ParticleProcessMaterial:
	var pm := ParticleProcessMaterial.new()
	pm.particle_flag_align_y = true
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.22 * s
	pm.direction = Vector3(0.0, 0.78, 0.0)
	pm.spread = 70.0
	var vel_s := 1.15 if big else 0.78
	pm.initial_velocity_min = 2.4 * vel_s
	pm.initial_velocity_max = 6.2 * vel_s
	pm.damping_min = 0.20
	pm.damping_max = 0.45
	pm.gravity = Vector3(0.0, gravity_y, 0.0)
	pm.scale_min = 0.24
	pm.scale_max = 0.54 if big else 0.42
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 1.0), Vector2(0.55, 0.65), Vector2(1.0, 0.05)]
	)
	var spark_cols: Array[Color] = [
		Color(2.0, 1.35, 0.52, 1.0),
		Color(1.4, 0.52, 0.08, 0.76),
		Color(0.50, 0.10, 0.02, 0.22),
		Color(0.12, 0.02, 0.0, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.30, 0.68, 1.0], spark_cols)
	return pm


## Builds dual-tread vehicle track decal texture used by BattlefieldMarks.
static func make_track_tex(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y: int in size:
		var v := float(y) / float(size)
		var end_fade := smoothstep(0.0, 0.16, v) * smoothstep(1.0, 0.84, v)
		var cleat := 0.55 + 0.45 * absf(sin(v * PI * 7.0))
		for x: int in size:
			var u := float(x) / float(size)
			var left_t := 1.0 - smoothstep(0.05, 0.14, absf(u - 0.22))
			var right_t := 1.0 - smoothstep(0.05, 0.14, absf(u - 0.78))
			var alpha := maxf(left_t, right_t) * cleat * end_fade * 0.72
			img.set_pixel(x, y, Color(0.26, 0.21, 0.15, alpha))
	return ImageTexture.create_from_image(img)
