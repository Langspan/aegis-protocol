## Loads prop meshes from manifest.json and builds weathered concrete MultiMeshes for MapProps.
class_name MapPropAssets
extends RefCounted


static func load_meshes(role: String) -> Array[Mesh]:
	var entry: Dictionary = ModelLibrary.manifest().get(role, {})
	var paths: Array[String] = []
	var variants: Variant = entry.get("variants", [])
	if variants is Array and not (variants as Array).is_empty():
		for v: Variant in variants as Array:
			paths.append(str(v))
	else:
		var single := str(entry.get("path", ""))
		if single != "":
			paths.append(single)
	var out: Array[Mesh] = []
	for path in paths:
		if path == "" or not ResourceLoader.exists(path):
			continue
		var scene := load(path) as PackedScene
		if scene == null:
			continue
		var inst := scene.instantiate()
		for child in inst.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi != null and mi.mesh != null:
				out.append(mi.mesh)
		inst.free()
	return out


## Applies desert weathered-concrete CC0 PBR textures to ruined building meshes.
static func weather_concrete(meshes: Array[Mesh]) -> Array[Mesh]:
	var albedo_path := ModelLibrary.texture_path("weathered_concrete", "albedo")
	var normal_path := ModelLibrary.texture_path("weathered_concrete", "normal")
	var rough_path := ModelLibrary.texture_path("weathered_concrete", "roughness")
	if albedo_path == "" or not ResourceLoader.exists(albedo_path):
		return meshes
	var albedo := load(albedo_path) as Texture2D
	var normal := load(normal_path) as Texture2D if ResourceLoader.exists(normal_path) else null
	var rough := load(rough_path) as Texture2D if ResourceLoader.exists(rough_path) else null
	var out: Array[Mesh] = []
	for src_mesh: Mesh in meshes:
		var dup := src_mesh.duplicate() as Mesh
		for s in dup.get_surface_count():
			var orig := dup.surface_get_material(s) as StandardMaterial3D
			if orig == null or orig.resource_name == "Rust_Steel":
				continue
			var mat := orig.duplicate() as StandardMaterial3D
			mat.albedo_texture = albedo
			mat.albedo_color = orig.albedo_color * Color(1.04, 0.96, 0.84)
			mat.uv1_triplanar = true
			mat.uv1_scale = Vector3.ONE * 0.35
			if normal != null:
				mat.normal_enabled = true
				mat.normal_texture = normal
			if rough != null:
				mat.roughness_texture = rough
			dup.surface_set_material(s, mat)
		out.append(dup)
	return out


## Applies hardware dithered camera-proximity fade so zooming through tree crowns never clips/pops.
static func apply_camera_fade(
	meshes: Array[Mesh], fade_min: float = 1.6, fade_max: float = 4.8
) -> Array[Mesh]:
	var out: Array[Mesh] = []
	for src_mesh: Mesh in meshes:
		var dup := src_mesh.duplicate() as Mesh
		for s: int in dup.get_surface_count():
			var orig := dup.surface_get_material(s) as BaseMaterial3D
			if orig == null:
				continue
			var mat := orig.duplicate() as BaseMaterial3D
			mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
			mat.distance_fade_min_distance = fade_min
			mat.distance_fade_max_distance = fade_max
			dup.surface_set_material(s, mat)
		out.append(dup)
	return out


static func fit_scale(mesh: Mesh, target: float, axis: String) -> float:
	var sz := mesh.get_aabb().size
	var extent := sz.z
	if axis == "x":
		extent = sz.x
	elif axis == "y":
		extent = sz.y
	elif axis == "xz":
		extent = maxf(sz.x, sz.z)
	return target / maxf(extent, 0.1)


static func make_multimesh(
	node_name: String,
	mesh: Mesh,
	transforms: Array[Transform3D],
	colors: Array[Color],
	vis_end: float,
	cast_shadows: bool
) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		if i < colors.size():
			mm.set_instance_color(i, colors[i])
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = mm
	node.visibility_range_end = vis_end
	node.visibility_range_end_margin = 10.0
	node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	node.cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if cast_shadows
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	return node


static func bfs_path(map: MapData, from: Vector2i, to: Vector2i) -> Array[Vector2i]:
	var start := nearest_ground(map, from)
	var goal := nearest_ground(map, to)
	if start == Pathing.NO_CELL or goal == Pathing.NO_CELL:
		return []
	var prev: Dictionary[Vector2i, Vector2i] = {start: start}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		if cur == goal:
			break
		for d: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nxt := cur + d
			if map.is_passable(nxt) and not prev.has(nxt):
				prev[nxt] = cur
				queue.append(nxt)
	if not prev.has(goal):
		return []
	var out: Array[Vector2i] = []
	var step := goal
	while step != start:
		out.append(step)
		step = prev[step]
	out.append(start)
	return out


static func nearest_ground(map: MapData, cell: Vector2i) -> Vector2i:
	if map.is_passable(cell):
		return cell
	for r in range(1, 6):
		for c: Vector2i in Pathing.ring(cell, r):
			if map.is_passable(c):
				return c
	return Pathing.NO_CELL


static func mark_disc(
	map: MapData, dict: Dictionary[Vector2i, bool], center: Vector2i, radius: int
) -> void:
	var r_sq := radius * radius
	for dy in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			if dx * dx + dy * dy <= r_sq and map.in_bounds(center + Vector2i(dx, dy)):
				dict[center + Vector2i(dx, dy)] = true


static func empty_batches(n: int) -> Array[Array]:
	var out: Array[Array] = []
	for i in n:
		out.append([])
	return out


static func shuffle_cells(arr: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


## Appends clustered fuel-drum or stacked ammo-crate companions around an anchor supply prop.
static func append_supply_cluster(
	batches: Array[Array],
	v: int,
	mesh: Mesh,
	cell: Vector2i,
	sc: float,
	yaw: float,
	category: String,
	rng: RandomNumberGenerator
) -> void:
	var aabb := mesh.get_aabb()
	var offsets := (
		[Vector3(0.68, 0.0, 0.18), Vector3(0.28, 0.0, -0.62)]
		if category == "supply_drums"
		else [Vector3(0.15, aabb.size.y * sc * 0.95, 0.08)]
	)
	for off: Vector3 in offsets:
		var rot_off := Basis(Vector3.UP, yaw) * off
		var b := Basis(Vector3.UP, yaw + rng.randf_range(-0.4, 0.4)).scaled(Vector3.ONE * sc)
		var spot := (
			WorldSpace.cell_center(cell) + rot_off + Vector3(0.0, -aabb.position.y * sc, 0.0)
		)
		batches[v].append(Transform3D(b, spot))


## Appends a companion desert boulder beside an anchor rock to form medium-scale outcrops.
static func append_companion_boulder(
	batches: Array[Array],
	cols: Array[Array],
	v: int,
	mesh: Mesh,
	cell: Vector2i,
	scale_base: float,
	val: float,
	rng: RandomNumberGenerator
) -> void:
	var aabb := mesh.get_aabb()
	var sub_s := scale_base * rng.randf_range(0.45, 0.68)
	var sub_b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(sub_s, sub_s * 0.72, sub_s))
	var ang := rng.randf() * TAU
	var off := Vector3(cos(ang) * 0.65, -aabb.position.y * sub_s - 0.10, sin(ang) * 0.65)
	batches[v].append(Transform3D(sub_b, WorldSpace.cell_center(cell) + off))
	cols[v].append(Color(val * 0.95, val * 0.91, val * 0.85))


static func has_neighbor_terrain(map: MapData, cell: Vector2i, terrain: MapData.Terrain) -> bool:
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if map.terrain_at(cell + dir) == terrain:
			return true
	return false


## Weathers glossy civilian blue drums into matte military olive-drab & dark steel fuel drums.
static func weather_military_drums(meshes: Array[Mesh]) -> Array[Mesh]:
	var out: Array[Mesh] = []
	for src_mesh: Mesh in meshes:
		var dup := src_mesh.duplicate() as Mesh
		for s: int in dup.get_surface_count():
			var orig := dup.surface_get_material(s) as StandardMaterial3D
			var mat := (
				orig.duplicate() as StandardMaterial3D if orig != null else StandardMaterial3D.new()
			)
			mat.albedo_color = Color(0.32, 0.35, 0.26)
			mat.roughness = 0.80
			mat.metallic = 0.16
			dup.surface_set_material(s, mat)
		out.append(dup)
	return out


static func shoulder_yaw(map: MapData, cell: Vector2i, rng: RandomNumberGenerator) -> float:
	for dir: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		if map.terrain_at(cell + dir) != MapData.Terrain.GROUND:
			return atan2(float(dir.x), float(dir.y))
	return rng.randf() * TAU
