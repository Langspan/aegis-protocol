## Verifies every debris and ejecta mesh has a real lit material, valid outward-facing
## normals (matching Godot CW front-face winding), and plausible tank-kill fragment dimensions.
extends TestCase

const MAX_BASE_DEBRIS_EXTENT := 0.25
const MAX_SPAWNED_FRAGMENT_EXTENT := 0.30


func test_every_debris_mesh_has_material_valid_outward_normals_and_plausible_size() -> void:
	var assets := VfxAssets.new()
	var marks := BattlefieldMarks.new()
	marks.setup(assets)
	tree.root.add_child(marks)
	var exp_big := ExplosionFx.new()
	exp_big.setup(assets, true)
	tree.root.add_child(exp_big)

	var meshes: Dictionary[String, Mesh] = {
		"frag_shard_mesh": assets.frag_shard_mesh,
		"frag_chip_mesh": assets.frag_chip_mesh,
		"frag_clod_mesh": assets.frag_clod_mesh,
		"debris_mesh": assets.debris_mesh,
		"marks_fallback_mesh": marks._debris_mesh,
	}
	for label: String in meshes.keys():
		_verify_debris_mesh(label, meshes[label])

	for k_val: int in VfxEjectaAssets.ALL_KINDS:
		var kind := k_val as CombatSurface.Kind
		var mat := assets.surface_frag_mat(kind)
		_verify_lit_debris_material("frag_mat_%s" % CombatSurface.kind_name(kind), mat)
		if kind == CombatSurface.Kind.ARMOR:
			check(
				mat.metallic <= 0.45 and mat.roughness >= 0.55,
				(
					"armor debris must shade like painted/charred hull steel (m=%.2f r=%.2f)"
					% [mat.metallic, mat.roughness]
				)
			)

	_verify_lit_debris_material("vfx_debris_mat", assets.debris_mat)
	_verify_lit_debris_material("marks_fallback_mat", marks._debris_mat)

	var deb_emitter: GPUParticles3D = exp_big._debris
	check(deb_emitter.draw_pass_1 != null, "ExplosionFx debris must bind a mesh")
	var deb_mat := deb_emitter.material_override as StandardMaterial3D
	_verify_lit_debris_material("explosion_debris_mat", deb_mat)
	var deb_pm := deb_emitter.process_material as ParticleProcessMaterial
	var ramp_tex := deb_pm.color_ramp as GradientTexture1D
	if deb_mat != null and ramp_tex != null and ramp_tex.gradient != null:
		var c0 := ramp_tex.gradient.get_color(0)
		var eff := Color(
			deb_mat.albedo_color.r * c0.r,
			deb_mat.albedo_color.g * c0.g,
			deb_mat.albedo_color.b * c0.b
		)
		check(
			eff.get_luminance() >= 0.20,
			(
				"ExplosionFx debris effective albedo must stay lit, not crushed black (lum=%.3f)"
				% eff.get_luminance()
			)
		)

	# WHY: spawn high-power tank-kill armor bursts and verify no fragment exceeds plausible size.
	marks.clear_all()
	for i: int in 4:
		marks.spawn_debris_burst(
			Vector3(float(i), 0.4, 0.0), 8, 1.35, CombatSurface.Kind.ARMOR, Vector3.RIGHT, 0.0
		)
	var solid_checked := 0
	for entry: Dictionary in marks._debris:
		if not bool(entry["active"]) or bool(entry["is_spark"]):
			continue
		var mi: MeshInstance3D = entry["node"]
		check(mi.mesh != null, "active debris fragment must bind a mesh")
		check(mi.material_override != null, "active debris fragment must bind a material")
		if mi.mesh != null:
			var sz := mi.mesh.get_aabb().size * mi.scale
			var max_dim := maxf(sz.x, maxf(sz.y, sz.z))
			check(
				max_dim <= MAX_SPAWNED_FRAGMENT_EXTENT,
				(
					"tank-kill debris fragment %.3f m exceeds %.2f m plausibility cap"
					% [max_dim, MAX_SPAWNED_FRAGMENT_EXTENT]
				)
			)
		solid_checked += 1
	check(solid_checked >= 8, "armor kill burst must spawn solid debris fragments")

	exp_big.queue_free()
	marks.queue_free()
	await tree.process_frame


func _verify_debris_mesh(label: String, mesh: Mesh) -> void:
	check(mesh != null, "%s must exist" % label)
	if mesh == null:
		return
	var sz := mesh.get_aabb().size
	var max_dim := maxf(sz.x, maxf(sz.y, sz.z))
	check(
		max_dim > 0.04 and max_dim <= MAX_BASE_DEBRIS_EXTENT,
		(
			"%s base max extent %.3f m must be in (0.04, %.2f]"
			% [label, max_dim, MAX_BASE_DEBRIS_EXTENT]
		)
	)
	var arr := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	check(verts.size() >= 12, "%s must contain closed 3D geometry" % label)
	check_eq(norms.size(), verts.size(), "%s must supply a normal per vertex" % label)
	if verts.is_empty() or norms.size() != verts.size():
		return
	var centroid := Vector3.ZERO
	for v: Vector3 in verts:
		centroid += v
	centroid /= float(verts.size())
	var raw_idx: Variant = arr[Mesh.ARRAY_INDEX]
	var idxs: PackedInt32Array = raw_idx if raw_idx != null else PackedInt32Array()
	var tri_count := Fx.div(idxs.size(), 3) if not idxs.is_empty() else Fx.div(verts.size(), 3)
	check(tri_count >= 4, "%s must contain at least 4 triangles" % label)
	var bad_len := 0
	var inverted := 0
	for t: int in tri_count:
		var i0 := idxs[t * 3] if not idxs.is_empty() else t * 3
		var i1 := idxs[t * 3 + 1] if not idxs.is_empty() else t * 3 + 1
		var i2 := idxs[t * 3 + 2] if not idxs.is_empty() else t * 3 + 2
		var a := verts[i0]
		var b := verts[i1]
		var c := verts[i2]
		# WHY: Godot front faces wind clockwise so (c - a) x (b - a) is the outward geometric normal.
		var geo := (c - a).cross(b - a)
		if geo.length_squared() <= 1e-10:
			continue
		geo = geo.normalized()
		var center := (a + b + c) / 3.0
		var outward_ok := geo.dot(center - centroid) > 0.0
		for idx: int in [i0, i1, i2]:
			var n := norms[idx]
			if not n.is_finite() or absf(n.length() - 1.0) > 0.02:
				bad_len += 1
			if n.dot(geo) < 0.85 or not outward_ok:
				inverted += 1
	check_eq(bad_len, 0, "%s must have finite unit normals on every vertex" % label)
	check_eq(inverted, 0, "%s must have strictly outward CW normals on every face" % label)


func _verify_lit_debris_material(label: String, mat: StandardMaterial3D) -> void:
	check(mat != null, "%s must be a StandardMaterial3D" % label)
	if mat == null:
		return
	check_eq(
		mat.shading_mode,
		BaseMaterial3D.SHADING_MODE_PER_PIXEL,
		"%s must use per-pixel lit shading" % label
	)
	check_eq(
		mat.cull_mode,
		BaseMaterial3D.CULL_DISABLED,
		"%s must be double-sided (CULL_DISABLED)" % label
	)
	check(
		mat.albedo_color.get_luminance() >= 0.15,
		(
			"%s albedo luminance %.3f must not render pure black"
			% [label, mat.albedo_color.get_luminance()]
		)
	)
