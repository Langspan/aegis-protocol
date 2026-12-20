## Verifies every upgraded vehicle role loads cleanly, has a decimated LOD1,
## fits within 20% of manifest size_m, and builds with VehicleMaterials + LOD1.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const PRIORITY_ROLES: Array[String] = [
	"tank_urban",
	"tank_heavy",
	"ifv",
	"aa_vehicle",
	"aa_vehicle_us",
]
const HERO_2K_ROLES: Array[String] = ["tank_urban", "tank_heavy", "ifv"]
const VEHICLES_PREFIX := "res://assets/models/vehicles/"


func test_every_vehicle_role_loads_has_lod_and_matches_size() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	check(not manifest.is_empty(), "manifest.json should load")
	var vehicle_roles := 0
	for role: String in manifest:
		var raw: Variant = manifest[role]
		if not (raw is Dictionary):
			continue
		var entry := raw as Dictionary
		var path := str(entry.get("path", ""))
		if not path.begins_with(VEHICLES_PREFIX):
			continue
		vehicle_roles += 1
		check(ResourceLoader.exists(path), "vehicle[%s] HQ GLB missing: %s" % [role, path])
		var lod1_path := str(entry.get("lod1", ""))
		check(
			lod1_path != "" and ResourceLoader.exists(lod1_path),
			"vehicle[%s] missing lod1 path in manifest: %s" % [role, lod1_path]
		)
		var prefab_path := str(entry.get("prefab", ""))
		check(
			prefab_path != "" and ResourceLoader.exists(prefab_path),
			"vehicle[%s] missing prefab scene in manifest: %s" % [role, prefab_path]
		)
		if not ResourceLoader.exists(path) or not ResourceLoader.exists(lod1_path):
			continue
		var size_arr: Array = entry.get("size_m", [1.0, 1.0, 1.0])
		var expected := Vector3(float(size_arr[0]), float(size_arr[1]), float(size_arr[2]))
		var hq_info := _inspect_glb(role, path, expected)
		var lod_info := _inspect_glb(role + ":lod1", lod1_path, expected)
		var hq_tris := int(hq_info["tris"])
		var lod_tris := int(lod_info["tris"])
		check(
			hq_tris > 0 and lod_tris > 0 and lod_tris < hq_tris,
			"vehicle[%s] LOD1 tris (%d) must be lower than HQ (%d)" % [role, lod_tris, hq_tris]
		)
		var ratio := float(lod_tris) / maxf(float(hq_tris), 1.0)
		check(
			ratio <= 0.60,
			"vehicle[%s] LOD1 ratio %.1f%% should be <= 60%% of HQ" % [role, ratio * 100.0]
		)
		if ResourceLoader.exists(prefab_path):
			_check_prefab(role, prefab_path)
	check(vehicle_roles >= 20, "expected >= 20 vehicle roles in manifest, got %d" % vehicle_roles)
	ModelLibrary.clear_cache()


func test_model_library_builds_upgraded_vehicles_with_lod1_and_materials() -> void:
	ModelLibrary.clear_cache()
	var checked := 0
	for id: String in Rules.all_ids():
		var def := Rules.get_def(id)
		if def == null or def.category != EntityDef.Category.VEHICLE:
			continue
		var built := ModelLibrary.build(def)
		var lod1 := built.find_child("LOD1", true, false) as Node3D
		check(lod1 != null, "ModelLibrary.build(%s) should attach LOD1 child" % def.id)
		var overridden := 0
		for child: Node in built.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				if mi.get_surface_override_material(0) != null:
					overridden += 1
		check(
			overridden >= 2,
			"ModelLibrary.build(%s) should apply VehicleMaterials to LOD0 and LOD1" % def.id
		)
		built.free()
		checked += 1
	check(checked >= 10, "expected >= 10 vehicle defs tested, got %d" % checked)
	ModelLibrary.clear_cache()


func test_vehicle_showcase_scene_loads_and_populates_pairs() -> void:
	var path := "res://scenes/vehicle_showcase.tscn"
	check(ResourceLoader.exists(path), "scenes/vehicle_showcase.tscn should exist")
	var packed := load(path) as PackedScene
	check(packed != null, "vehicle_showcase.tscn should load as PackedScene")
	var showcase := packed.instantiate() as VehicleShowcase
	check(showcase != null, "vehicle_showcase root should be VehicleShowcase")
	tree.root.add_child(showcase)
	await tree.process_frame
	var meshes := showcase.find_children("*", "MeshInstance3D", true, false)
	check(
		meshes.size() >= 30,
		"vehicle_showcase should spawn old + upgraded pairs (>= 30 meshes), got %d" % meshes.size()
	)
	showcase.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func _inspect_glb(label: String, path: String, expected: Vector3) -> Dictionary:
	var packed := load(path) as PackedScene
	check(packed != null, "%s failed to load PackedScene: %s" % [label, path])
	if packed == null:
		return {"tris": 0}
	var inst := packed.instantiate()
	var bodies := inst.find_children("*", "VehicleBody3D", true, false)
	check(
		bodies.is_empty(),
		"%s should not import as VehicleBody3D (avoid _vehicle node suffix)" % label
	)
	var tris := 0
	var has_box := false
	var box := AABB()
	var stack: Array = [[inst, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var node := pair[0] as Node
		var xform: Transform3D = pair[1]
		if node is Node3D:
			xform = xform * (node as Node3D).transform
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null:
				var lb := mi.mesh.get_aabb()
				var aabb := AABB(xform * lb.get_endpoint(0), Vector3.ZERO)
				for i: int in range(1, 8):
					aabb = aabb.expand(xform * lb.get_endpoint(i))
				box = aabb if not has_box else box.merge(aabb)
				has_box = true
				var am := mi.mesh as ArrayMesh
				if am != null:
					for s: int in am.get_surface_count():
						var idx_len := am.surface_get_array_index_len(s)
						var cnt := idx_len if idx_len > 0 else am.surface_get_array_len(s)
						tris += int(floor(float(cnt) / 3.0))
		for child: Node in node.get_children():
			stack.append([child, xform])
	inst.free()
	check(has_box, "%s has no MeshInstance3D geometry" % label)
	if has_box:
		var drift := _max_drift(box.size, expected)
		check(
			drift <= MAX_SIZE_DRIFT,
			(
				"%s size %s drifts %.1f%% from manifest size_m %s"
				% [label, box.size, drift * 100.0, expected]
			)
		)
	return {"tris": tris}


func _check_prefab(role: String, prefab_path: String) -> void:
	var packed := load(prefab_path) as PackedScene
	check(packed != null, "prefab[%s] failed to load: %s" % [role, prefab_path])
	if packed == null:
		return
	var node := packed.instantiate() as Node3D
	tree.root.add_child(node)
	var lod0 := node.get_node_or_null("LOD0") as Node3D
	var lod1 := node.get_node_or_null("LOD1") as Node3D
	check(lod0 != null and lod1 != null, "prefab[%s] must contain LOD0 and LOD1" % role)
	if lod0 != null and lod1 != null:
		var g0 := lod0.find_children("*", "GeometryInstance3D", true, false)
		var g1 := lod1.find_children("*", "GeometryInstance3D", true, false)
		check(
			not g0.is_empty() and (g0[0] as GeometryInstance3D).visibility_range_end > 0.0,
			"prefab[%s] LOD0 should configure visibility_range_end" % role
		)
		check(
			not g1.is_empty() and (g1[0] as GeometryInstance3D).visibility_range_begin > 0.0,
			"prefab[%s] LOD1 should configure visibility_range_begin" % role
		)
	node.queue_free()


func _max_drift(actual: Vector3, expected: Vector3) -> float:
	var best := 0.0
	for i: int in 3:
		var denom := maxf(absf(expected[i]), 0.05)
		best = maxf(best, absf(actual[i] - expected[i]) / denom)
	return best
