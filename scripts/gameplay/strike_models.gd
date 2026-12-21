## Procedural and composed 3D models for B-2 Spirit flying wing, Geran-2 delta
## drone, Iskander-M launch pad, and Krasukha EW jamming dish/beacon.
class_name StrikeModels
extends RefCounted

const EW_LENGTH := 2.5
const B2_SPAN := 7.8
const GERAN_LENGTH := ModelRoles.DEFAULT_LOITERING_LENGTH


static func handles(def: EntityDef) -> bool:
	if def.is_kamikaze or def.ew_radius > 0:
		return true
	return (
		def.id
		in ["strategic_ru", "strategic_ir", "ew_truck", "b2", "geran", "shahed136", "fpv_swarm"]
	)


static func try_build(
	def: EntityDef, import_fn: Callable, scenes: Dictionary[String, PackedScene] = {}
) -> Node3D:
	if def.id == "strategic_ru" or def.id == "strategic_ir":
		var span := maxi(def.footprint.x, def.footprint.y) * WorldSpace.CELL_SIZE
		return strategic_ru_pad(def, import_fn.call(def.id, "xz", span * 0.80))
	if def.ew_radius > 0:
		var role := ModelLibrary.role_for_def(def.id, def.faction)
		return attach_ew_array(import_fn.call(role, "z", EW_LENGTH))
	if def.id == "b2":
		return _imported_strike_air("stealth_bomber", "x", B2_SPAN, import_fn, scenes, b2_bomber)
	if def.is_kamikaze:
		var role := ModelLibrary.role_for_def(def.id, def.faction)
		var target_len := ModelRoles.length_for_def(def)
		return _imported_strike_air(role, "z", target_len, import_fn, scenes, geran_drone)
	return null


static func _imported_strike_air(
	role: String,
	axis: String,
	target: float,
	import_fn: Callable,
	scenes: Dictionary[String, PackedScene],
	fallback_fn: Callable
) -> Node3D:
	var entry: Dictionary = ModelLibrary.manifest().get(role, {})
	var path := str(entry.get("path", ""))
	if path == "" or not ResourceLoader.exists(path):
		return fallback_fn.call() as Node3D
	var model := import_fn.call(role, axis, target) as Node3D
	if model == null:
		return fallback_fn.call() as Node3D
	AircraftMaterials.tune_and_attach_lod1(model, role, scenes)
	return model


## Iconic B-2 Spirit flying-wing stealth bomber facing -Z.
static func b2_bomber() -> Node3D:
	var root := Node3D.new()
	root.name = "B2Spirit"
	var hull_mat := _matte(Color(0.15, 0.17, 0.2), 0.62, 0.22)
	var accent_mat := _matte(Color(0.22, 0.24, 0.28), 0.55, 0.25)
	var canopy_mat := _matte(Color(0.12, 0.18, 0.22), 0.14, 0.45)
	var wing := MeshInstance3D.new()
	wing.mesh = _b2_wing_mesh()
	wing.material_override = hull_mat
	root.add_child(wing)
	var spine := MeshInstance3D.new()
	var spine_box := BoxMesh.new()
	spine_box.size = Vector3(1.15, 0.26, 2.15)
	spine.mesh = spine_box
	spine.position = Vector3(0.0, 0.14, -0.35)
	spine.material_override = hull_mat
	root.add_child(spine)
	var canopy := MeshInstance3D.new()
	var c_mesh := BoxMesh.new()
	c_mesh.size = Vector3(0.74, 0.14, 0.62)
	canopy.mesh = c_mesh
	canopy.position = Vector3(0.0, 0.26, -0.92)
	canopy.rotation.x = 0.18
	canopy.material_override = canopy_mat
	root.add_child(canopy)
	for side: float in [-0.72, 0.72]:
		var intake := MeshInstance3D.new()
		var i_mesh := BoxMesh.new()
		i_mesh.size = Vector3(0.42, 0.18, 1.35)
		intake.mesh = i_mesh
		intake.position = Vector3(side, 0.16, -0.15)
		intake.material_override = accent_mat
		root.add_child(intake)
	return root


## Iconic Geran-2 cropped-delta one-way attack drone facing -Z, with rear pusher prop.
static func geran_drone() -> Node3D:
	var root := Node3D.new()
	root.name = "Geran2"
	var body_mat := _matte(Color(0.45, 0.47, 0.41), 0.72, 0.1)
	var dark_mat := _matte(Color(0.18, 0.2, 0.22), 0.65, 0.18)
	var wing := MeshInstance3D.new()
	wing.mesh = _geran_wing_mesh()
	wing.material_override = body_mat
	root.add_child(wing)
	var fuse := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.13
	cyl.bottom_radius = 0.08
	cyl.height = 1.55
	fuse.mesh = cyl
	fuse.rotation.x = PI / 2.0
	fuse.position = Vector3(0.0, 0.05, 0.02)
	fuse.material_override = body_mat
	root.add_child(fuse)
	var nose := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.08
	cone.bottom_radius = 0.01
	cone.height = 0.34
	nose.mesh = cone
	nose.rotation.x = PI / 2.0
	nose.position = Vector3(0.0, 0.05, -0.92)
	nose.material_override = dark_mat
	root.add_child(nose)
	for side: float in [-0.78, 0.78]:
		var fin := MeshInstance3D.new()
		var fm := BoxMesh.new()
		fm.size = Vector3(0.04, 0.26, 0.36)
		fin.mesh = fm
		fin.position = Vector3(side, 0.06, 0.56)
		fin.material_override = dark_mat
		root.add_child(fin)
	var prop := Node3D.new()
	prop.name = "PusherProp"
	prop.position = Vector3(0.0, 0.05, 0.84)
	var blade := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.05, 0.03)
	blade.mesh = bm
	blade.material_override = dark_mat
	prop.add_child(blade)
	root.add_child(prop)
	return root


## Reinforced concrete missile pad with blast markings and ballistic erector.
static func strategic_ru_pad(def: EntityDef, launcher: Node3D) -> Node3D:
	var span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
	var root := Node3D.new()
	var pad := _box(Vector3(span.x - 0.5, 0.14, span.y - 0.5), Color(0.38, 0.39, 0.37))
	root.add_child(pad)
	for x: float in [-span.x * 0.32, span.x * 0.32]:
		var stripe := _box(Vector3(0.18, 0.15, span.y * 0.7), Color(0.85, 0.65, 0.15))
		stripe.position = Vector3(x, 0.0, 0.0)
		root.add_child(stripe)
	var blast_wall := _box(Vector3(span.x * 0.55, 0.75, 0.35), Color(0.45, 0.44, 0.41))
	blast_wall.position = Vector3(0.0, 0.0, -span.y * 0.34)
	root.add_child(blast_wall)
	launcher.position = Vector3(0.0, 0.14, 0.35)
	root.add_child(launcher)
	return root


## Adds an EW radar dish mast and glowing jamming beacon on top of the Krasukha hull.
static func attach_ew_array(hull: Node3D) -> Node3D:
	var root := Node3D.new()
	root.add_child(hull)
	var existing_dish := hull.find_child("EwDish", true, false) as Node3D
	if existing_dish != null:
		# WHY: derived Krasukha GLB already ships a real parabolic EwDish; add beacon only.
		var glow := MeshInstance3D.new()
		glow.name = "EwBeacon"
		var gs := SphereMesh.new()
		gs.radius = 0.36
		gs.height = 0.72
		glow.mesh = gs
		glow.position = Vector3(0.0, 2.35, 0.0)
		var gmat := StandardMaterial3D.new()
		gmat.albedo_color = Color(0.2, 0.9, 1.0)
		gmat.emission_enabled = true
		gmat.emission = Color(0.2, 0.9, 1.0)
		gmat.emission_energy_multiplier = 2.4
		glow.material_override = gmat
		glow.visible = false
		existing_dish.add_child(glow)
		return root
	var dish_pivot := Node3D.new()
	dish_pivot.name = "EwDish"
	dish_pivot.position = Vector3(0.0, 1.55, -0.15)
	var mast := _cylinder(0.08, 0.45, Color(0.28, 0.31, 0.28))
	mast.position.y = 0.22
	dish_pivot.add_child(mast)
	var dish := _cylinder(0.62, 0.14, Color(0.76, 0.80, 0.78))
	dish.position = Vector3(0.0, 0.58, -0.14)
	dish.rotation.x = 0.9
	dish_pivot.add_child(dish)
	var beacon := MeshInstance3D.new()
	beacon.name = "EwBeacon"
	var sphere := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	beacon.mesh = sphere
	beacon.position = Vector3(0.0, 0.66, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.9, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.2, 0.9, 1.0)
	mat.emission_energy_multiplier = 2.4
	beacon.material_override = mat
	beacon.visible = false
	dish_pivot.add_child(beacon)
	root.add_child(dish_pivot)
	return root


static func _b2_wing_mesh() -> ArrayMesh:
	# WHY: B-2's iconic swept leading edge + W-sawtooth trailing edge reads cleanly from RTS view.
	var poly := PackedVector2Array(
		[
			Vector2(0.0, -1.65),
			Vector2(3.85, 0.65),
			Vector2(3.65, 1.15),
			Vector2(2.15, 0.62),
			Vector2(1.15, 1.15),
			Vector2(0.0, 0.52),
			Vector2(-1.15, 1.15),
			Vector2(-2.15, 0.62),
			Vector2(-3.65, 1.15),
			Vector2(-3.85, 0.65),
		]
	)
	return _extruded_slab(poly, 0.18)


static func _geran_wing_mesh() -> ArrayMesh:
	var poly := PackedVector2Array(
		[
			Vector2(0.0, -0.92),
			Vector2(0.8, 0.42),
			Vector2(0.8, 0.76),
			Vector2(-0.8, 0.76),
			Vector2(-0.8, 0.42),
		]
	)
	return _extruded_slab(poly, 0.07)


static func _extruded_slab(poly: PackedVector2Array, thickness: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_h := thickness * 0.5
	var indices := Geometry2D.triangulate_polygon(poly)
	var i := 0
	while i + 2 < indices.size():
		var a := poly[indices[i]]
		var b := poly[indices[i + 1]]
		var c := poly[indices[i + 2]]
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(a.x, half_h, a.y))
		st.add_vertex(Vector3(b.x, half_h, b.y))
		st.add_vertex(Vector3(c.x, half_h, c.y))
		st.set_normal(Vector3.DOWN)
		st.add_vertex(Vector3(a.x, -half_h, a.y))
		st.add_vertex(Vector3(c.x, -half_h, c.y))
		st.add_vertex(Vector3(b.x, -half_h, b.y))
		i += 3
	for k: int in poly.size():
		var p0 := poly[k]
		var p1 := poly[(k + 1) % poly.size()]
		var v0 := Vector3(p0.x, -half_h, p0.y)
		var v1 := Vector3(p1.x, -half_h, p1.y)
		var v2 := Vector3(p1.x, half_h, p1.y)
		var v3 := Vector3(p0.x, half_h, p0.y)
		var n := (v1 - v0).cross(v3 - v0).normalized()
		st.set_normal(n)
		st.add_vertex(v0)
		st.add_vertex(v1)
		st.add_vertex(v2)
		st.add_vertex(v0)
		st.add_vertex(v2)
		st.add_vertex(v3)
	return st.commit()


static func _box(size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position.y = size.y / 2.0
	node.material_override = _matte(color, 0.8, 0.08)
	return node


static func _cylinder(radius: float, height: float, color: Color) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = _matte(color, 0.72, 0.15)
	return node


static func _matte(color: Color, rough: float, metal: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = rough
	mat.metallic = metal
	return mat
