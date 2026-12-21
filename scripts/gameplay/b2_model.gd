## Sculpted 3D B-2 Spirit flying-wing stealth bomber with lofted airfoil camber,
## faceted cockpit canopy, twin dorsal S-duct nacelles, ventral weapon-bay seams,
## and procedural RAM stealth panel-line albedo/normal materials.
class_name B2Model
extends RefCounted

## Half-span stations: [x, z_le, z_te, top_height, bottom_depth] facing -Z.
const WING_STATIONS: Array[Array] = [
	[0.00, -1.68, 0.56, 0.44, 0.16],
	[0.44, -1.40, 0.78, 0.40, 0.15],
	[0.88, -1.12, 1.02, 0.34, 0.13],
	[1.22, -0.90, 1.24, 0.25, 0.10],
	[1.68, -0.60, 0.96, 0.18, 0.08],
	[2.16, -0.28, 0.68, 0.14, 0.06],
	[2.88, 0.18, 0.96, 0.10, 0.04],
	[3.58, 0.64, 1.24, 0.06, 0.025],
	[3.90, 0.86, 1.04, 0.02, 0.01],
]
const CHORD_T: Array[float] = [0.0, 0.20, 0.44, 0.74, 1.0]
const TOP_PROFILE: Array[float] = [0.0, 0.86, 1.0, 0.48, 0.0]
const BOT_PROFILE: Array[float] = [0.0, 0.78, 1.0, 0.44, 0.0]

static var _hull_mat: StandardMaterial3D
static var _trim_mat: StandardMaterial3D
static var _canopy_mat: StandardMaterial3D
static var _exhaust_mat: StandardMaterial3D
static var _intake_mat: StandardMaterial3D


## Releases cached B-2 materials and procedural textures.
static func clear_cache() -> void:
	_hull_mat = null
	_trim_mat = null
	_canopy_mat = null
	_exhaust_mat = null
	_intake_mat = null


## Builds the sculpted 3D B-2 Spirit root node ("B2Spirit") facing -Z with 7.8 m span.
static func build() -> Node3D:
	_ensure_materials()
	var root := Node3D.new()
	root.name = "B2Spirit"

	var airframe := MeshInstance3D.new()
	airframe.name = "Airframe"
	airframe.mesh = _build_airframe_mesh()
	airframe.material_override = _hull_mat
	root.add_child(airframe)

	var le_band := MeshInstance3D.new()
	le_band.name = "LeadingEdgeRAM"
	le_band.mesh = _build_leading_edge_band()
	le_band.material_override = _trim_mat
	root.add_child(le_band)

	var canopy := MeshInstance3D.new()
	canopy.name = "Canopy"
	canopy.mesh = _build_canopy_mesh()
	canopy.material_override = _canopy_mat
	root.add_child(canopy)

	for sign_x: float in [-1.0, 1.0]:
		var side_tag := "L" if sign_x < 0.0 else "R"
		var nac := MeshInstance3D.new()
		nac.name = "Nacelle_%s" % side_tag
		nac.mesh = _build_nacelle_mesh(sign_x)
		nac.material_override = _trim_mat
		root.add_child(nac)

		var intake := MeshInstance3D.new()
		intake.name = "IntakeCavity_%s" % side_tag
		var im := BoxMesh.new()
		im.size = Vector3(0.36, 0.13, 0.14)
		intake.mesh = im
		intake.position = Vector3(sign_x * 0.72, 0.36, -0.78)
		intake.rotation.y = sign_x * 0.34
		intake.material_override = _intake_mat
		root.add_child(intake)

		var exhaust := MeshInstance3D.new()
		exhaust.name = "ExhaustTrough_%s" % side_tag
		var em := BoxMesh.new()
		em.size = Vector3(0.38, 0.08, 0.42)
		exhaust.mesh = em
		exhaust.position = Vector3(sign_x * 0.72, 0.20, 0.56)
		exhaust.rotation.y = -sign_x * 0.24
		exhaust.material_override = _exhaust_mat
		root.add_child(exhaust)

	var bay := MeshInstance3D.new()
	bay.name = "VentralBayFairing"
	bay.mesh = _build_ventral_bay_mesh()
	bay.material_override = _trim_mat
	root.add_child(bay)
	return root


static func _build_airframe_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sign_x: float in [1.0, -1.0]:
		for s_idx: int in WING_STATIONS.size() - 1:
			var s0: Array = WING_STATIONS[s_idx]
			var s1: Array = WING_STATIONS[s_idx + 1]
			for c_idx: int in CHORD_T.size() - 1:
				var p00_t := _station_pt(s0, c_idx, sign_x, true)
				var p10_t := _station_pt(s1, c_idx, sign_x, true)
				var p11_t := _station_pt(s1, c_idx + 1, sign_x, true)
				var p01_t := _station_pt(s0, c_idx + 1, sign_x, true)
				if sign_x > 0.0:
					_add_quad_smooth(st, p00_t, p10_t, p11_t, p01_t)
				else:
					_add_quad_smooth(st, p10_t, p00_t, p01_t, p11_t)

				var p00_b := _station_pt(s0, c_idx, sign_x, false)
				var p10_b := _station_pt(s1, c_idx, sign_x, false)
				var p11_b := _station_pt(s1, c_idx + 1, sign_x, false)
				var p01_b := _station_pt(s0, c_idx + 1, sign_x, false)
				if sign_x > 0.0:
					_add_quad_smooth(st, p01_b, p11_b, p10_b, p00_b)
				else:
					_add_quad_smooth(st, p11_b, p01_b, p00_b, p10_b)
	st.generate_normals()
	return st.commit()


static func _build_leading_edge_band() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for sign_x: float in [1.0, -1.0]:
		for s_idx: int in WING_STATIONS.size() - 1:
			var s0: Array = WING_STATIONS[s_idx]
			var s1: Array = WING_STATIONS[s_idx + 1]
			var a0 := _station_pt(s0, 0, sign_x, true) + Vector3(0.0, 0.008, -0.006)
			var a1 := _station_pt(s1, 0, sign_x, true) + Vector3(0.0, 0.008, -0.006)
			var b0 := _station_pt(s0, 1, sign_x, true) + Vector3(0.0, 0.008, 0.0)
			var b1 := _station_pt(s1, 1, sign_x, true) + Vector3(0.0, 0.008, 0.0)
			var m0 := a0.lerp(b0, 0.55)
			var m1 := a1.lerp(b1, 0.55)
			if sign_x > 0.0:
				_add_quad_flat(st, a0, a1, m1, m0)
			else:
				_add_quad_flat(st, a1, a0, m0, m1)

			var c0 := _station_pt(s0, 0, sign_x, false) + Vector3(0.0, -0.008, -0.006)
			var c1 := _station_pt(s1, 0, sign_x, false) + Vector3(0.0, -0.008, -0.006)
			var d0 := _station_pt(s0, 1, sign_x, false) + Vector3(0.0, -0.008, 0.0)
			var d1 := _station_pt(s1, 1, sign_x, false) + Vector3(0.0, -0.008, 0.0)
			var n0 := c0.lerp(d0, 0.55)
			var n1 := c1.lerp(d1, 0.55)
			if sign_x > 0.0:
				_add_quad_flat(st, n0, n1, c1, c0)
			else:
				_add_quad_flat(st, n1, n0, c0, c1)
	return st.commit()


static func _build_canopy_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nose := Vector3(0.0, 0.34, -1.36)
	var mid_top := Vector3(0.0, 0.52, -0.90)
	var aft := Vector3(0.0, 0.46, -0.44)
	var fl := Vector3(-0.32, 0.39, -1.04)
	var fr := Vector3(0.32, 0.39, -1.04)
	var al := Vector3(-0.38, 0.37, -0.58)
	var ar := Vector3(0.38, 0.37, -0.58)
	_add_tri_flat(st, nose, fr, mid_top)
	_add_tri_flat(st, nose, mid_top, fl)
	_add_quad_flat(st, fl, mid_top, aft, al)
	_add_quad_flat(st, mid_top, fr, ar, aft)
	_add_tri_flat(st, al, aft, ar)
	return st.commit()


static func _build_nacelle_mesh(sign_x: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cx := sign_x * 0.72
	var hw := 0.24
	var z_f := -0.78
	var z_m := -0.15
	var z_r := 0.62
	var y_b := 0.22
	var y_t := 0.44
	var fl := Vector3(cx - hw, y_b, z_f)
	var fr := Vector3(cx + hw, y_b, z_f)
	var ftl := Vector3(cx - hw * 0.78, y_t, z_f + 0.10)
	var ftr := Vector3(cx + hw * 0.78, y_t, z_f + 0.10)
	var mtl := Vector3(cx - hw * 0.82, y_t + 0.02, z_m)
	var mtr := Vector3(cx + hw * 0.82, y_t + 0.02, z_m)
	var ml := Vector3(cx - hw * 1.06, y_b, z_m)
	var mr := Vector3(cx + hw * 1.06, y_b, z_m)
	var rl := Vector3(cx - hw * 0.88, y_b - 0.06, z_r)
	var rr := Vector3(cx + hw * 0.88, y_b - 0.06, z_r)
	var rtl := Vector3(cx - hw * 0.64, y_b + 0.08, z_r)
	var rtr := Vector3(cx + hw * 0.64, y_b + 0.08, z_r)
	_add_quad_flat(st, ftl, ftr, mtr, mtl)
	_add_quad_flat(st, mtl, mtr, rtr, rtl)
	_add_quad_flat(st, fl, ftl, mtl, ml)
	_add_quad_flat(st, ml, mtl, rtl, rl)
	_add_quad_flat(st, ftr, fr, mr, mtr)
	_add_quad_flat(st, mtr, mr, rr, rtr)
	return st.commit()


static func _build_ventral_bay_mesh() -> ArrayMesh:
	# WHY: recessed ventral bomb-bay panels give real depth when seen from low ground angles.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side_x: float in [-0.34, 0.34]:
		var y_v := -0.175
		var p0 := Vector3(side_x - 0.26, y_v, -0.78)
		var p1 := Vector3(side_x + 0.26, y_v, -0.78)
		var p2 := Vector3(side_x + 0.22, y_v + 0.03, 0.32)
		var p3 := Vector3(side_x - 0.22, y_v + 0.03, 0.32)
		_add_quad_flat(st, p3, p2, p1, p0)
	return st.commit()


static func _station_pt(station: Array, chord_idx: int, sign_x: float, top: bool) -> Vector3:
	var x := float(station[0]) * sign_x
	var z := lerpf(float(station[1]), float(station[2]), CHORD_T[chord_idx])
	var y := (
		float(station[3]) * TOP_PROFILE[chord_idx]
		if top
		else -float(station[4]) * BOT_PROFILE[chord_idx]
	)
	return Vector3(x, y, z)


static func _uv_for(p: Vector3) -> Vector2:
	return Vector2(clampf((p.x + 3.9) / 7.8, 0.0, 1.0), clampf((p.z + 1.7) / 3.1, 0.0, 1.0))


static func _add_quad_smooth(
	st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3
) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		st.set_uv(_uv_for(v))
		st.add_vertex(v)


static func _add_quad_flat(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_add_tri_flat(st, a, b, c)
	_add_tri_flat(st, a, c, d)


static func _add_tri_flat(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (b - a).cross(c - a)
	n = n.normalized() if n.length_squared() > 0.00001 else Vector3.UP
	for v: Vector3 in [a, b, c]:
		st.set_normal(n)
		st.set_uv(_uv_for(v))
		st.add_vertex(v)


static func _ensure_materials() -> void:
	if _hull_mat != null:
		return
	var texs := _make_ram_textures(256)
	_hull_mat = StandardMaterial3D.new()
	# WHY: gunmetal-grey RAM stealth finish reads cleanly against clouds and trees without crushing.
	_hull_mat.albedo_color = Color(0.88, 0.90, 0.94)
	_hull_mat.albedo_texture = texs["albedo"] as Texture2D
	_hull_mat.normal_enabled = true
	_hull_mat.normal_texture = texs["normal"] as Texture2D
	_hull_mat.normal_scale = 0.72
	_hull_mat.roughness = 0.56
	_hull_mat.metallic = 0.24
	_hull_mat.metallic_specular = 0.42

	_trim_mat = StandardMaterial3D.new()
	_trim_mat.albedo_color = Color(0.37, 0.40, 0.45)
	_trim_mat.roughness = 0.48
	_trim_mat.metallic = 0.30
	_trim_mat.metallic_specular = 0.48

	_canopy_mat = StandardMaterial3D.new()
	_canopy_mat.albedo_color = Color(0.22, 0.26, 0.25)
	_canopy_mat.roughness = 0.12
	_canopy_mat.metallic = 0.48
	_canopy_mat.metallic_specular = 0.72
	_canopy_mat.clearcoat_enabled = true
	_canopy_mat.clearcoat = 0.88
	_canopy_mat.clearcoat_roughness = 0.08

	_exhaust_mat = StandardMaterial3D.new()
	_exhaust_mat.albedo_color = Color(0.24, 0.25, 0.27)
	_exhaust_mat.roughness = 0.38
	_exhaust_mat.metallic = 0.68

	_intake_mat = StandardMaterial3D.new()
	_intake_mat.albedo_color = Color(0.08, 0.09, 0.11)
	_intake_mat.roughness = 0.85
	_intake_mat.metallic = 0.15


static func _make_ram_textures(size: int) -> Dictionary:
	var alb := Image.create(size, size, true, Image.FORMAT_RGB8)
	var heights := PackedFloat32Array()
	heights.resize(size * size)
	for y: int in size:
		var v := float(y) / float(size)
		for x: int in size:
			var u := float(x) / float(size)
			var sym_u := absf(u - 0.5) * 2.0
			var cell_x := int(floor(u * 12.0))
			var cell_y := int(floor(v * 6.0))
			var hash_v := float(((cell_x * 37 + cell_y * 73) % 19) - 9) * 0.0045
			var base := Color(0.26 + hash_v, 0.28 + hash_v, 0.32 + hash_v)
			var gx := absf(fposmod(u * 12.0, 1.0) - 0.5)
			var gy := absf(fposmod(v * 6.0, 1.0) - 0.5)
			var seam := gx > 0.465 or gy > 0.455
			var diag := absf(fposmod(sym_u * 4.5 - v * 2.8, 1.0) - 0.5) > 0.465
			var h := 0.5
			if seam or diag:
				base = base.lightened(0.14)
				h = 0.28
			elif sym_u < 0.18 and v > 0.22 and v < 0.72:
				base = base.darkened(0.08)
				h = 0.42
			elif sym_u > 0.52 and sym_u < 0.62 and v > 0.40 and v < 0.56:
				base = base.lightened(0.16)
				h = 0.54
			alb.set_pixel(x, y, base)
			heights[y * size + x] = h
	alb.generate_mipmaps()
	var norm := Image.create(size, size, true, Image.FORMAT_RGB8)
	for y: int in size:
		var ym := maxi(y - 1, 0)
		var yp := mini(y + 1, size - 1)
		for x: int in size:
			var xm := maxi(x - 1, 0)
			var xp := mini(x + 1, size - 1)
			var dx := (heights[y * size + xp] - heights[y * size + xm]) * 2.4
			var dy := (heights[yp * size + x] - heights[ym * size + x]) * 2.4
			var n := Vector3(-dx, dy, 1.0).normalized()
			norm.set_pixel(x, y, Color(n.x * 0.5 + 0.5, n.y * 0.5 + 0.5, n.z * 0.5 + 0.5))
	norm.generate_mipmaps()
	return {
		"albedo": ImageTexture.create_from_image(alb),
		"normal": ImageTexture.create_from_image(norm),
	}
