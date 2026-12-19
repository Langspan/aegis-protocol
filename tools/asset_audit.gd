## Headless audit of every 3D model under assets/models/ and manifest.json.
## Reports triangle count, real AABB size in meters, material count, animation
## clips, LOD import status, and manifest size_m drift.
## Usage:
##   godot --headless --path . -s res://tools/asset_audit.gd
##   godot --headless --path . -s res://tools/asset_audit.gd -- --manifest-only
##   godot --headless --path . -s res://tools/asset_audit.gd -- --json
extends SceneTree

const MODELS_ROOT := "res://assets/models"
const MAX_SIZE_DRIFT := 0.20


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var manifest_only := args.has("--manifest-only")
	var as_json := args.has("--json")
	var manifest := ModelLibrary.manifest()
	var role_by_path: Dictionary = {}
	var manifest_entries: Dictionary = {}
	for key: String in manifest:
		var entry: Variant = manifest[key]
		if entry is Dictionary and (entry as Dictionary).has("size_m"):
			var d := entry as Dictionary
			var p := str(d.get("path", ""))
			if p != "":
				role_by_path[p] = key
				manifest_entries[key] = d
	var paths: Array[String] = []
	if manifest_only:
		for key: String in manifest_entries:
			var p := str((manifest_entries[key] as Dictionary).get("path", ""))
			if not paths.has(p):
				paths.append(p)
	else:
		_collect_models(MODELS_ROOT, paths)
	paths.sort()
	var rows: Array[Dictionary] = []
	var total_tris := 0
	var warnings := 0
	for path: String in paths:
		var role := str(role_by_path.get(path, "-"))
		var entry: Dictionary = manifest_entries.get(role, {})
		var row := _audit_model(path, role, entry)
		rows.append(row)
		total_tris += int(row["tris"])
		if bool(row["size_warn"]) or not bool(row["lods_enabled"]):
			warnings += 1
	if as_json:
		print(JSON.stringify(rows, "  "))
	else:
		_print_table(rows, total_tris, warnings)
	ModelLibrary.clear_cache()
	quit(0)


func _collect_models(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			var full := dir_path.path_join(name)
			if dir.current_is_dir():
				_collect_models(full, out)
			elif name.ends_with(".glb") or name.ends_with(".gltf"):
				out.append(full)
		name = dir.get_next()
	dir.list_dir_end()


func _audit_model(path: String, role: String, entry: Dictionary) -> Dictionary:
	var row := {
		"role": role,
		"path": path,
		"loaded": false,
		"tris": 0,
		"meshes": 0,
		"materials": 0,
		"bones": 0,
		"anims": [],
		"aabb_min": [0.0, 0.0, 0.0],
		"aabb_max": [0.0, 0.0, 0.0],
		"size_m": [0.0, 0.0, 0.0],
		"manifest_size_m": entry.get("size_m", []),
		"size_drift": 0.0,
		"size_warn": false,
		"lods_enabled": _import_has_flag(path, "meshes/generate_lods=true"),
		"shadow_meshes": _import_has_flag(path, "meshes/create_shadow_meshes=true"),
	}
	if not ResourceLoader.exists(path):
		return row
	var packed := load(path) as PackedScene
	if packed == null:
		return row
	var instance := packed.instantiate()
	if instance == null:
		return row
	row["loaded"] = true
	var stats := _measure_tree(instance)
	row["tris"] = stats["tris"]
	row["meshes"] = stats["meshes"]
	row["materials"] = stats["materials"]
	row["bones"] = stats["bones"]
	row["anims"] = stats["anims"]
	var box: AABB = stats["aabb"]
	var s := box.size
	row["aabb_min"] = [_r3(box.position.x), _r3(box.position.y), _r3(box.position.z)]
	row["aabb_max"] = [_r3(box.end.x), _r3(box.end.y), _r3(box.end.z)]
	row["size_m"] = [_r3(s.x), _r3(s.y), _r3(s.z)]
	if entry.has("size_m"):
		var m_size: Array = entry["size_m"]
		var expected := Vector3(float(m_size[0]), float(m_size[1]), float(m_size[2]))
		var drift := _max_drift(s, expected)
		# WHY: multi-variant Poly Haven packs store single-variant local union size in manifest.json.
		if int(stats["meshes"]) > 1:
			var local_box: AABB = stats["local_union"]
			drift = minf(drift, _max_drift(local_box.size, expected))
		row["size_drift"] = _r3(drift)
		row["size_warn"] = drift > MAX_SIZE_DRIFT
	instance.free()
	return row


func _measure_tree(root_node: Node) -> Dictionary:
	var tris := 0
	var mesh_count := 0
	var mat_ids: Dictionary = {}
	var bones := 0
	var anims: Array[String] = []
	var has_box := false
	var total_box := AABB()
	var local_union := AABB()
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
				mesh_count += 1
				var local_box := mi.mesh.get_aabb()
				var mesh_xform := xform
				# WHY: rest-pose skinning (global_rest * bind_pose) cancels cm-scaled armatures.
				if mi.skin != null and mi.skin.get_bind_count() > 0:
					var skel := mi.get_parent() as Skeleton3D
					if skel != null and skel.get_bone_count() > 0:
						var skin_xform := skel.get_bone_global_rest(0) * mi.skin.get_bind_pose(0)
						mesh_xform = xform * skin_xform
				var world_box := _transform_aabb(mesh_xform, local_box)
				total_box = world_box if not has_box else total_box.merge(world_box)
				local_union = local_box if not has_box else local_union.merge(local_box)
				has_box = true
				for surf in mi.mesh.get_surface_count():
					tris += _surface_tris(mi.mesh, surf)
					var mat := mi.get_active_material(surf)
					if mat != null:
						mat_ids[mat.get_instance_id()] = true
		elif node is Skeleton3D:
			bones += (node as Skeleton3D).get_bone_count()
		elif node is AnimationPlayer:
			for anim_name: StringName in (node as AnimationPlayer).get_animation_list():
				var s_name := String(anim_name)
				if not anims.has(s_name):
					anims.append(s_name)
		for child in node.get_children():
			stack.append([child, xform])
	anims.sort()
	return {
		"tris": tris,
		"meshes": mesh_count,
		"materials": mat_ids.size(),
		"bones": bones,
		"anims": anims,
		"aabb": total_box if has_box else AABB(),
		"local_union": local_union if has_box else AABB(),
	}


func _surface_tris(mesh: Mesh, surface: int) -> int:
	var arrays := mesh.surface_get_arrays(surface)
	if arrays.is_empty():
		return 0
	var indices: Variant = arrays[Mesh.ARRAY_INDEX]
	if indices is PackedInt32Array and (indices as PackedInt32Array).size() > 0:
		return int(floor(float((indices as PackedInt32Array).size()) / 3.0))
	var verts: Variant = arrays[Mesh.ARRAY_VERTEX]
	if verts is PackedVector3Array:
		return int(floor(float((verts as PackedVector3Array).size()) / 3.0))
	return 0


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


func _import_has_flag(model_path: String, flag_line: String) -> bool:
	var imp := model_path + ".import"
	if not FileAccess.file_exists(imp):
		return false
	return FileAccess.get_file_as_string(imp).contains(flag_line)


func _r3(v: float) -> float:
	return snappedf(v, 0.001)


func _print_table(rows: Array[Dictionary], total_tris: int, warnings: int) -> void:
	print(
		(
			"%-24s %8s %4s %4s %5s  %-22s %6s %4s  %s"
			% ["ROLE", "TRIS", "MSH", "MAT", "BONE", "REAL SIZE (m)", "DRIFT", "LOD", "PATH"]
		)
	)
	print("-".repeat(110))
	for row: Dictionary in rows:
		var sz: Array = row["size_m"]
		var sz_str := "%.2fx%.2fx%.2f" % [float(sz[0]), float(sz[1]), float(sz[2])]
		var drift_str := (
			"%5.1f%%" % [float(row["size_drift"]) * 100.0]
			if not (row["manifest_size_m"] as Array).is_empty()
			else "    -"
		)
		var lod_str := "ok" if bool(row["lods_enabled"]) else "NO"
		var flag := " !" if bool(row["size_warn"]) or not bool(row["lods_enabled"]) else ""
		var rel_path := str(row["path"]).replace("res://assets/models/", "")
		print(
			(
				"%-24s %8d %4d %4d %5d  %-22s %6s %4s  %s%s"
				% [
					str(row["role"]).substr(0, 24),
					int(row["tris"]),
					int(row["meshes"]),
					int(row["materials"]),
					int(row["bones"]),
					sz_str,
					drift_str,
					lod_str,
					rel_path,
					flag,
				]
			)
		)
	print("-".repeat(110))
	print("Models: %d | Total triangles: %d | Warnings: %d" % [rows.size(), total_tris, warnings])
