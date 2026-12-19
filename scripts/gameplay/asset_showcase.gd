## Interactive asset showcase scene: places the newly acquired CC0 / CC-BY
## vehicles, rigged infantry, buildings, props, 1k PBR materials and MultiMesh
## grass/scrub on a sculpted desert terrain patch using the game's midday look.
class_name AssetShowcase
extends Node3D

const TERRAIN_HALF := 34.0
const TERRAIN_SUBDIV := 48
const GRASS_COUNT := 260
const SHRUB_COUNT := 90

const VEHICLE_PREFABS: Array[Dictionary] = [
	{"name": "tank_urban", "pos": Vector3(-13.0, 0.0, 4.0), "yaw": PI - 0.45},
	{"name": "apc_wheeled", "pos": Vector3(-6.0, 0.0, 4.0), "yaw": PI - 0.35},
	{"name": "apc_tracked", "pos": Vector3(0.5, 0.0, 4.0), "yaw": PI - 0.25},
	{"name": "command_vehicle", "pos": Vector3(6.5, 0.0, 4.0), "yaw": PI - 0.35},
	{"name": "cargo_truck", "pos": Vector3(13.0, 0.0, 4.0), "yaw": PI - 0.4},
	{"name": "light_utility", "pos": Vector3(-9.5, 0.0, 11.5), "yaw": PI - 0.25},
]
const INFANTRY_PREFABS: Array[Dictionary] = [
	{"name": "soldier_hero", "pos": Vector3(-2.6, 0.0, 11.5), "yaw": PI + 0.15, "anim": "walk"},
	{"name": "desert_soldier", "pos": Vector3(-0.8, 0.0, 11.5), "yaw": PI + 0.05, "anim": "Idle"},
	{"name": "field_officer", "pos": Vector3(1.0, 0.0, 11.5), "yaw": PI - 0.05, "anim": "Idle"},
	{"name": "radio_operator", "pos": Vector3(2.8, 0.0, 11.5), "yaw": PI - 0.15, "anim": "Idle"},
]
const BUILDING_PREFABS: Array[Dictionary] = [
	{"name": "ammo_bunker", "pos": Vector3(-13.5, 0.0, -10.5), "yaw": PI + 0.15},
	{"name": "container_hq", "pos": Vector3(0.5, 0.0, -11.5), "yaw": PI},
	{"name": "army_tent", "pos": Vector3(13.0, 0.0, -10.5), "yaw": PI - 0.2},
]
const MATERIAL_SWATCHES: Array[String] = [
	"corrugated_steel",
	"painted_metal",
	"weathered_concrete",
	"rust_metal",
]

@export var unit_prefab_dir := ""
var foliage_multimeshes: Array[MultiMeshInstance3D] = []
var placed_units: Array[Node3D] = []


func _ready() -> void:
	_setup_lighting()
	_build_terrain()
	_build_apron_and_swatches()
	_place_prefab_group(VEHICLE_PREFABS, "Vehicles")
	_place_prefab_group(INFANTRY_PREFABS, "Infantry")
	_place_prefab_group(BUILDING_PREFABS, "Buildings")
	_place_props()
	_scatter_multimesh_foliage()
	_setup_default_camera()


## Deterministic gentle terrain height: flat inside the central compound, rising
## into low arid ridges around the perimeter.
static func sample_height(x: float, z: float) -> float:
	var dist := maxf(absf(x) - 18.0, absf(z) - 15.0)
	if dist <= 0.0:
		return 0.0
	var ramp := clampf(dist / 12.0, 0.0, 1.0)
	var smooth := ramp * ramp * (3.0 - 2.0 * ramp)
	var ridge := sin(x * 0.14 + 0.5) * cos(z * 0.16 - 0.3) * 1.4
	var detail := sin(x * 0.37 - z * 0.29) * 0.35
	return smooth * (1.8 + ridge + detail)


func _setup_lighting() -> void:
	var env := WorldEnvironment.new()
	env.name = "WorldEnvironment"
	env.environment = Environment.new()
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	add_child(env)
	add_child(sun)
	WorldLook.apply(env.environment, sun)


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := (TERRAIN_HALF * 2.0) / float(TERRAIN_SUBDIV)
	var uv_scale := 0.12
	for iz in TERRAIN_SUBDIV:
		for ix in TERRAIN_SUBDIV:
			var x0 := -TERRAIN_HALF + float(ix) * step
			var z0 := -TERRAIN_HALF + float(iz) * step
			var x1 := x0 + step
			var z1 := z0 + step
			var p00 := Vector3(x0, sample_height(x0, z0), z0)
			var p10 := Vector3(x1, sample_height(x1, z0), z0)
			var p01 := Vector3(x0, sample_height(x0, z1), z1)
			var p11 := Vector3(x1, sample_height(x1, z1), z1)
			var u00 := Vector2(x0 * uv_scale, z0 * uv_scale)
			var u10 := Vector2(x1 * uv_scale, z0 * uv_scale)
			var u01 := Vector2(x0 * uv_scale, z1 * uv_scale)
			var u11 := Vector2(x1 * uv_scale, z1 * uv_scale)
			st.set_uv(u00)
			st.add_vertex(p00)
			st.set_uv(u10)
			st.add_vertex(p10)
			st.set_uv(u11)
			st.add_vertex(p11)
			st.set_uv(u00)
			st.add_vertex(p00)
			st.set_uv(u11)
			st.add_vertex(p11)
			st.set_uv(u01)
			st.add_vertex(p01)
	st.generate_normals()
	st.generate_tangents()
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "TerrainPatch"
	mesh_inst.mesh = st.commit()
	mesh_inst.material_override = _make_pbr_material("gravel_desert", Color(0.96, 0.9, 0.8))
	add_child(mesh_inst)


func _build_apron_and_swatches() -> void:
	var pad := MeshInstance3D.new()
	pad.name = "ConcreteApron"
	var box := BoxMesh.new()
	box.size = Vector3(34.0, 0.08, 22.0)
	pad.mesh = box
	pad.position = Vector3(0.0, -0.02, 2.0)
	var concrete_mat := _make_pbr_material("weathered_concrete", Color(0.68, 0.65, 0.6))
	concrete_mat.uv1_scale = Vector3(6.0, 4.0, 1.0)
	pad.material_override = concrete_mat
	add_child(pad)

	var swatches := Node3D.new()
	swatches.name = "MaterialSwatches"
	add_child(swatches)
	for i in MATERIAL_SWATCHES.size():
		var mat_name := MATERIAL_SWATCHES[i]
		var panel := MeshInstance3D.new()
		panel.name = "Swatch_" + mat_name
		var pmesh := BoxMesh.new()
		pmesh.size = Vector3(2.2, 1.8, 0.25)
		panel.mesh = pmesh
		panel.position = Vector3(6.5 + float(i) * 2.6, 0.9, 11.5)
		panel.material_override = _make_pbr_material(mat_name, Color.WHITE)
		swatches.add_child(panel)
		_add_label(swatches, mat_name, panel.position + Vector3(0.0, 1.25, 0.0))


func _place_prefab_group(items: Array[Dictionary], group_name: String) -> void:
	var group := Node3D.new()
	group.name = group_name
	add_child(group)
	for item: Dictionary in items:
		var unit_name := str(item["name"])
		var path := (
			unit_prefab_dir.path_join("%s.tscn" % unit_name) if unit_prefab_dir != "" else ""
		)
		var flip_z := false
		if path == "" or not ResourceLoader.exists(path):
			var entry: Dictionary = ModelLibrary.manifest().get(unit_name, {})
			path = str(entry.get("path", ""))
			flip_z = str(entry.get("forward", "")) == "+z"
		if path == "" or not ResourceLoader.exists(path):
			continue
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var node := packed.instantiate() as Node3D
		if node == null:
			continue
		var pos: Vector3 = item["pos"]
		pos.y = sample_height(pos.x, pos.z)
		node.position = pos
		node.rotation.y = float(item.get("yaw", 0.0)) + (PI if flip_z else 0.0)
		group.add_child(node)
		placed_units.append(node)
		if item.has("anim"):
			_play_anim(node, str(item["anim"]))
		_add_label(group, unit_name, pos + Vector3(0.0, 0.2, 2.4))


func _place_props() -> void:
	var props := Node3D.new()
	props.name = "Props"
	add_child(props)
	for i in 4:
		var x := -15.0 + float(i) * 2.2
		_spawn_manifest_prop(props, "at_hedgehog", Vector3(x, 0.0, 15.2), float(i) * 0.4)
	for i in 3:
		var x := -4.0 + float(i) * 5.2
		_spawn_manifest_prop(props, "razor_wire", Vector3(x, 0.0, 15.5), 0.0)
	var rack_x := 4.4
	_spawn_manifest_prop(
		props, "lowpoly_rifle_prop", Vector3(rack_x, 0.9, 11.5), 0.0, Vector3(0.0, 0.0, 0.15)
	)
	_spawn_manifest_prop(
		props, "lowpoly_carbine_prop", Vector3(rack_x, 1.35, 11.5), 0.0, Vector3(0.0, 0.0, 0.15)
	)


func _spawn_manifest_prop(
	parent: Node3D,
	role: String,
	pos: Vector3,
	yaw: float,
	rot_offset: Vector3 = Vector3.ZERO,
) -> void:
	var entry: Dictionary = ModelLibrary.manifest().get(role, {})
	var path := str(entry.get("path", ""))
	if path == "" or not ResourceLoader.exists(path):
		return
	var packed := load(path) as PackedScene
	if packed == null:
		return
	var node := packed.instantiate() as Node3D
	if node == null:
		return
	var p := pos
	p.y += sample_height(p.x, p.z)
	node.position = p
	node.rotation = rot_offset + Vector3(0.0, yaw, 0.0)
	parent.add_child(node)


func _scatter_multimesh_foliage() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42077
	var grass_meshes := _extract_meshes("grass_clumps")
	var shrub_meshes := _extract_meshes("tree")
	if not grass_meshes.is_empty():
		_scatter_batch("MultiMeshGrass", grass_meshes, GRASS_COUNT, 2.2, 3.6, rng)
	if not shrub_meshes.is_empty():
		_scatter_batch("MultiMeshScrub", shrub_meshes, SHRUB_COUNT, 1.2, 2.2, rng)


func _scatter_batch(
	prefix: String,
	meshes: Array[Mesh],
	total_count: int,
	min_scale: float,
	max_scale: float,
	rng: RandomNumberGenerator,
) -> void:
	var variants := mini(meshes.size(), 4)
	var buckets: Array[Array] = []
	for i in variants:
		buckets.append([])
	for i in total_count:
		var x := rng.randf_range(-TERRAIN_HALF + 2.0, TERRAIN_HALF - 2.0)
		var z := rng.randf_range(-TERRAIN_HALF + 2.0, TERRAIN_HALF - 2.0)
		if absf(x) < 17.5 and z > -9.0 and z < 13.5:
			continue
		var y := sample_height(x, z)
		var s := rng.randf_range(min_scale, max_scale)
		var basis := Basis.from_euler(Vector3(0.0, rng.randf_range(0.0, TAU), 0.0)).scaled(
			Vector3.ONE * s
		)
		var xform := Transform3D(basis, Vector3(x, y - 0.02, z))
		buckets[i % variants].append(xform)
	for v in variants:
		var xforms: Array = buckets[v]
		if xforms.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[v]
		mm.instance_count = xforms.size()
		for j in xforms.size():
			mm.set_instance_transform(j, xforms[j] as Transform3D)
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d" % [prefix, v]
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		foliage_multimeshes.append(mmi)


func _extract_meshes(role: String) -> Array[Mesh]:
	var out: Array[Mesh] = []
	var entry: Dictionary = ModelLibrary.manifest().get(role, {})
	var path := str(entry.get("path", ""))
	if path == "" or not ResourceLoader.exists(path):
		return out
	var packed := load(path) as PackedScene
	if packed == null:
		return out
	var inst := packed.instantiate()
	for child in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi != null and mi.mesh != null:
			out.append(mi.mesh)
	inst.free()
	return out


func _make_pbr_material(tex_name: String, tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.roughness = 0.85
	var albedo_p := ModelLibrary.texture_path(tex_name, "albedo")
	if albedo_p != "" and ResourceLoader.exists(albedo_p):
		mat.albedo_texture = load(albedo_p) as Texture2D
	var normal_p := ModelLibrary.texture_path(tex_name, "normal")
	if normal_p != "" and ResourceLoader.exists(normal_p):
		mat.normal_enabled = true
		mat.normal_texture = load(normal_p) as Texture2D
	var rough_p := ModelLibrary.texture_path(tex_name, "roughness")
	if rough_p != "" and ResourceLoader.exists(rough_p):
		mat.roughness_texture = load(rough_p) as Texture2D
		mat.roughness = 1.0
	var metal_p := ModelLibrary.texture_path(tex_name, "metalness")
	if metal_p != "" and ResourceLoader.exists(metal_p):
		mat.metallic_texture = load(metal_p) as Texture2D
		mat.metallic = 1.0
	return mat


func _play_anim(node: Node, anim_name: String) -> void:
	for child in node.find_children("*", "AnimationPlayer", true, false):
		var ap := child as AnimationPlayer
		if ap != null and ap.has_animation(anim_name):
			ap.play(anim_name)
			ap.seek(0.25, true)
			return


func _add_label(parent: Node3D, text: String, pos: Vector3) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.font_size = 42
	lbl.pixel_size = 0.008
	lbl.outline_size = 8
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = pos
	parent.add_child(lbl)


func _setup_default_camera() -> void:
	var cam := Camera3D.new()
	cam.name = "ShowcaseCamera"
	cam.fov = 45.0
	add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 22.0, 32.0), Vector3(0.0, 1.0, 0.0))
	cam.make_current()
