## Verifies every manifest asset loads cleanly, every model's manifest size_m
## matches its real instantiated AABB within 20%, LOD generation is enabled,
## and scenes/asset_showcase.tscn builds terrain, units and MultiMesh foliage.
extends TestCase

const MAX_SIZE_DRIFT := 0.20


func test_every_manifest_model_loads_and_matches_size() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	check(not manifest.is_empty(), "manifest.json should load and be non-empty")
	var model_count := 0
	for key: String in manifest:
		var raw: Variant = manifest[key]
		if not (raw is Dictionary):
			continue
		var entry := raw as Dictionary
		if key == "textures":
			_check_textures(entry)
			continue
		if key == "sounds" or key == "skies":
			_check_path_dict(key, entry)
			continue
		if not entry.has("size_m"):
			continue
		model_count += 1
		var path := str(entry.get("path", ""))
		check(path != "" and ResourceLoader.exists(path), "manifest[%s] missing: %s" % [key, path])
		if not ResourceLoader.exists(path):
			continue
		_check_model_entry(key, path, entry["size_m"] as Array)
		for var_path: Variant in entry.get("variants", []):
			var vp := str(var_path)
			check(ResourceLoader.exists(vp), "manifest[%s] variant missing: %s" % [key, vp])
	check(model_count >= 50, "expected >= 50 models in manifest, got %d" % model_count)
	ModelLibrary.clear_cache()


func test_asset_showcase_loads_units_terrain_and_multimesh_foliage() -> void:
	var path := "res://scenes/asset_showcase.tscn"
	check(ResourceLoader.exists(path), "asset_showcase.tscn should exist")
	var packed := load(path) as PackedScene
	check(packed != null, "asset_showcase.tscn should load as PackedScene")
	var showcase := packed.instantiate() as AssetShowcase
	check(showcase != null, "asset_showcase root should be AssetShowcase")
	tree.root.add_child(showcase)
	await tree.process_frame
	var terrain := showcase.get_node_or_null("TerrainPatch") as MeshInstance3D
	check(terrain != null and terrain.mesh != null, "showcase should build TerrainPatch mesh")
	check(
		showcase.placed_units.size() >= 13,
		(
			"showcase should place all 13 new unit/building prefabs, got %d"
			% showcase.placed_units.size()
		)
	)
	var total_foliage := 0
	for mmi: MultiMeshInstance3D in showcase.foliage_multimeshes:
		if mmi.multimesh != null:
			total_foliage += mmi.multimesh.instance_count
	check(
		showcase.foliage_multimeshes.size() >= 2 and total_foliage >= 100,
		"showcase should scatter MultiMesh grass/scrub (>= 100 instances), got %d" % total_foliage
	)
	showcase.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func _check_model_entry(role: String, path: String, size_arr: Array) -> void:
	var imp := path + ".import"
	if FileAccess.file_exists(imp):
		var imp_txt := FileAccess.get_file_as_string(imp)
		check(
			imp_txt.contains("meshes/generate_lods=true"),
			"manifest[%s] should have meshes/generate_lods=true in .import" % role
		)
	var packed := load(path) as PackedScene
	check(packed != null, "manifest[%s] failed to load PackedScene: %s" % [role, path])
	if packed == null:
		return
	var inst := packed.instantiate()
	check(inst != null, "manifest[%s] failed to instantiate: %s" % [role, path])
	if inst == null:
		return
	var measured := _measure_aabb(inst)
	inst.free()
	var mesh_count := int(measured["meshes"])
	check(mesh_count > 0, "manifest[%s] has no MeshInstance3D nodes" % role)
	if mesh_count == 0:
		return
	var expected := Vector3(float(size_arr[0]), float(size_arr[1]), float(size_arr[2]))
	var world_box: AABB = measured["world_box"]
	var drift := _max_drift(world_box.size, expected)
	# WHY: multi-variant Poly Haven packs store single-variant local union size in manifest.json.
	if mesh_count > 1:
		var local_box: AABB = measured["local_box"]
		drift = minf(drift, _max_drift(local_box.size, expected))
	check(
		drift <= MAX_SIZE_DRIFT,
		(
			"manifest[%s] size_m %s drifts %.1f%% from real AABB %s (max 20%%)"
			% [role, expected, drift * 100.0, world_box.size]
		)
	)


func _check_textures(textures: Dictionary) -> void:
	for surf: String in textures:
		var maps: Dictionary = textures[surf]
		for map_key: String in maps:
			var p := str(maps[map_key])
			check(ResourceLoader.exists(p), "texture[%s.%s] missing: %s" % [surf, map_key, p])


func _check_path_dict(section: String, items: Dictionary) -> void:
	for key: String in items:
		var p := str(items[key])
		check(ResourceLoader.exists(p), "%s[%s] missing: %s" % [section, key, p])


func _measure_aabb(root_node: Node) -> Dictionary:
	var has_box := false
	var world_box := AABB()
	var local_box := AABB()
	var meshes := 0
	var stack: Array = [[root_node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var node := pair[0] as Node
		var xform: Transform3D = pair[1]
		if node is Node3D:
			xform = xform * (node as Node3D).transform
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null:
				meshes += 1
				var lb := mi.mesh.get_aabb()
				var mesh_xform := xform
				# WHY: rest-pose skinning (global_rest * bind_pose) cancels cm-scaled armatures.
				if mi.skin != null and mi.skin.get_bind_count() > 0:
					var skel := mi.get_parent() as Skeleton3D
					if skel != null and skel.get_bone_count() > 0:
						mesh_xform = (
							xform * (skel.get_bone_global_rest(0) * mi.skin.get_bind_pose(0))
						)
				var wb := _transform_aabb(mesh_xform, lb)
				world_box = wb if not has_box else world_box.merge(wb)
				local_box = lb if not has_box else local_box.merge(lb)
				has_box = true
		for child in node.get_children():
			stack.append([child, xform])
	return {"meshes": meshes, "world_box": world_box, "local_box": local_box}


func _transform_aabb(xform: Transform3D, box: AABB) -> AABB:
	var out := AABB(xform * box.get_endpoint(0), Vector3.ZERO)
	for i in range(1, 8):
		out = out.expand(xform * box.get_endpoint(i))
	return out


func _max_drift(actual: Vector3, expected: Vector3) -> float:
	var best := 0.0
	for i in 3:
		var denom := maxf(absf(expected[i]), 0.05)
		best = maxf(best, absf(actual[i] - expected[i]) / denom)
	return best
