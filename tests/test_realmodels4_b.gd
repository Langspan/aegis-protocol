## Verifies the 5 realmodels4 aircraft and drone models (Eurofighter Typhoon, Qods Mohajer-6,
## ZALA Lancet-3, Combat FPV quadcopter, and Arash-2 / Shahed-136) meet LOD0/LOD1 budgets,
## AABB contracts, AircraftMaterials/StrikeModels wiring, ShadowProxy, and spinning props.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const ROLES: Array[String] = ["typhoon", "mohajer6", "lancet3", "fpv_swarm", "arash2"]


## Checks LOD0/LOD1 budgets, ShadowProxy, AircraftMaterials LOD1 registration, and prop animation.
func test_realmodels4_aircraft_and_drones_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()

	for role: String in ROLES:
		var entry: Dictionary = manifest.get(role, {})
		var hq_p := str(entry.get("path", ""))
		var l1_p := str(entry.get("lod1", ""))
		var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
		var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
		check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs exist" % role)
		check(AircraftMaterials.lod1_path_for(role) == l1_p, "%s LOD1 registered" % role)
		var hq_t := _inspect_glb(role, hq_p, exp_v)
		var l1_t := _inspect_glb(role + ":lod1", l1_p, exp_v)
		var ratio := float(l1_t) / maxf(float(hq_t), 1.0)
		var max_t := MAX_LOD0_TRIS if role == "typhoon" else 25000
		check(hq_t > 1000 and hq_t <= max_t, "%s HQ %d <= %d" % [role, hq_t, max_t])
		check(ratio >= 0.35 and ratio <= 0.55, "%s LOD1 %.1f%% in 35-55%%" % [role, ratio * 100.0])
		var linst := (load(l1_p) as PackedScene).instantiate()
		check(linst.find_child("ShadowProxy", true, false) != null, "%s ShadowProxy" % role)
		linst.free()
		var hinst := (load(hq_p) as PackedScene).instantiate()
		if role in ["mohajer6", "lancet3", "arash2"]:
			check(
				hinst.find_child("PusherProp", true, false) != null, "%s exposes PusherProp" % role
			)
		elif role == "fpv_swarm":
			var lift := hinst.find_children("LiftProp_*", "Node3D", true, false)
			check_eq(lift.size(), 4, "fpv_swarm exposes 4 LiftProp_* rotors")
		hinst.free()

	var sim := SimHelpers.new_match(11, [false, false])

	var fpv := sim.spawn_unit("fpv_swarm", 0, Vector2i(22, 22))
	var fv := EntityView.new()
	fv.setup(fpv, null, "ukraine")
	check(fv.model.find_child("LOD1", true, false) != null, "fpv_swarm attaches LOD1")
	var lift_props := fv.model.find_children("LiftProp_*", "Node3D", true, false)
	check_eq(lift_props.size(), 4, "fpv_swarm EntityView keeps 4 LiftProp_* rotors")
	if lift_props.size() == 4:
		var y0 := (lift_props[0] as Node3D).rotation.y
		var y1 := (lift_props[1] as Node3D).rotation.y
		fv.update_from(fpv, 1.0, 0.05, sim)
		check(
			(
				absf((lift_props[0] as Node3D).rotation.y - y0) > 0.5
				and absf((lift_props[1] as Node3D).rotation.y - y1) > 0.5
			),
			"fpv_swarm spins quadcopter LiftProp_* rotors"
		)
	fv.free()

	for pair: Array in [
		["mohajer6", "iran"],
		["lancet3", "russia"],
		["arash2", "iran"],
	]:
		var did := str(pair[0])
		var fac := str(pair[1])
		var unit := sim.spawn_unit(did, 0, Vector2i(24, 24))
		var view := EntityView.new()
		view.setup(unit, null, fac)
		check(view.model.find_child("LOD1", true, false) != null, "%s attaches LOD1" % did)
		var prop := view.model.find_child("PusherProp", true, false) as Node3D
		check(prop != null, "%s EntityView exposes PusherProp" % did)
		if prop != null:
			var z0 := prop.rotation.z
			view.update_from(unit, 1.0, 0.05, sim)
			check(prop.rotation.z > z0, "%s spins PusherProp" % did)
		view.free()

	var typ := sim.spawn_unit("typhoon_uk", 0, Vector2i(26, 26))
	typ.air_state = Entity.AirState.OUTBOUND
	var tv := EntityView.new()
	tv.setup(typ, null, "uk")
	check(tv.model.find_child("LOD1", true, false) != null, "typhoon_uk attaches LOD1")
	tv.free()

	ModelLibrary.clear_cache()


func _inspect_glb(label: String, path: String, expected: Vector3) -> int:
	var packed := load(path) as PackedScene
	check(packed != null, "%s loads PackedScene" % label)
	if packed == null:
		return 0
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
	check(has_box, "%s has MeshInstance3D geometry" % label)
	if has_box and not label.ends_with(":lod1"):
		var drift := _max_drift(box.size, expected)
		check(
			drift <= MAX_SIZE_DRIFT,
			"%s size %s drifts %.1f%% from manifest %s" % [label, box.size, drift * 100.0, expected]
		)
	return tris


func _max_drift(actual: Vector3, expected: Vector3) -> float:
	var best := 0.0
	for i: int in 3:
		var denom := maxf(absf(expected[i]), 0.05)
		best = maxf(best, absf(actual[i] - expected[i]) / denom)
	return best
