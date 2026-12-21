## Verifies realmodels3 heavy ground vehicles (Altay, Leclerc, Oplot, PzH 2000, Buk)
## meet LOD0/LOD1 budgets, size_m match, Hull/Turret/Gun/Muzzle hierarchy, and PBR wiring.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const ROLES: Array[String] = ["altay", "leclerc", "oplot", "pzh2000", "buk"]
const HERO_2K: Array[String] = ["altay", "leclerc", "oplot"]


func test_realmodels3_heavy_vehicles_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in ROLES:
		var entry: Dictionary = manifest.get(role, {})
		var hq_p := str(entry.get("path", ""))
		var l1_p := str(entry.get("lod1", ""))
		var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
		var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
		check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs" % role)
		check(ResourceLoader.exists(str(entry.get("prefab", ""))), "%s prefab" % role)
		var hq_t := int(_inspect_glb(role, hq_p, exp_v)["tris"])
		var l1_t := int(_inspect_glb(role + ":lod1", l1_p, exp_v)["tris"])
		var ratio := float(l1_t) / maxf(float(hq_t), 1.0)
		check(hq_t > 1000 and hq_t <= MAX_LOD0_TRIS, "%s HQ %d <= 40k" % [role, hq_t])
		check(ratio >= 0.35 and ratio <= 0.55, "%s LOD1 %.1f%%" % [role, ratio * 100.0])
		for key: String in ["path", "lod1"]:
			var inst := (load(str(entry.get(key, ""))) as PackedScene).instantiate()
			var tur := inst.find_child("Turret", true, false) as MeshInstance3D
			var gun := tur.get_node_or_null("Gun") as MeshInstance3D if tur != null else null
			var ok_c := inst.find_child("Hull", true, false) != null and gun != null
			check(ok_c and gun.get_node_or_null("Muzzle") != null, "%s[%s] chain" % [role, key])
			check(key != "lod1" or inst.find_child("ShadowProxy", true, false) != null, "proxy")
			inst.free()
	for hero: String in HERO_2K:
		check(VehicleMaterials.HERO_ROLES.has(hero), "%s uses 2K hero PBR" % hero)
	check(CombatSurface.WHEELED_ROLES.has("buk"), "buk 6x6 wheeled")
	ModelLibrary.clear_cache()


func _inspect_glb(label: String, path: String, expected: Vector3) -> Dictionary:
	var packed := load(path) as PackedScene
	check(packed != null, "%s failed to load: %s" % [label, path])
	if packed == null:
		return {"tris": 0}
	var inst := packed.instantiate()
	var bodies := inst.find_children("*", "VehicleBody3D", true, false)
	check(bodies.is_empty(), "%s must not import as VehicleBody3D" % label)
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
			"%s size %s drifts %.1f%% from %s" % [label, box.size, drift * 100.0, expected]
		)
	return {"tris": tris}


func _max_drift(actual: Vector3, expected: Vector3) -> float:
	var best := 0.0
	for i: int in 3:
		var denom := maxf(absf(expected[i]), 0.05)
		best = maxf(best, absf(actual[i] - expected[i]) / denom)
	return best
