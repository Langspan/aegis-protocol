## Verifies the 4 realmodels2 aircraft (AH-1Z, Mi-28NM, J-20, Su-22) meet LOD0/LOD1 budgets,
## AABB contracts, AircraftMaterials/HeliAnimator wiring, spinning rotors, and retractable gear.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const ROLES: Array[String] = ["ah1z", "mi28nm", "j20", "su22"]
const HELIS: Array[String] = ["ah1z", "mi28nm"]
const JETS: Array[String] = ["j20", "su22"]


## Checks LOD0/LOD1 budgets, AABB drift, ShadowProxy, rotors, blur discs, and retractable gear.
func test_realmodels2_aircraft_meet_budgets_and_hierarchies() -> void:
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
		check(hq_t > 1000 and hq_t <= MAX_LOD0_TRIS, "%s HQ tris %d <= 40k" % [role, hq_t])
		check(
			ratio >= 0.35 and ratio <= 0.55,
			"%s LOD1 ratio %.1f%% in 35-55%%" % [role, ratio * 100.0]
		)
		var linst := (load(l1_p) as PackedScene).instantiate()
		check(linst.find_child("ShadowProxy", true, false) != null, "%s LOD1 ShadowProxy" % role)
		linst.free()
		var hinst := (load(hq_p) as PackedScene).instantiate()
		if HELIS.has(role):
			check(AircraftMaterials.HELI_ROLES.has(role), "%s registered in HELI_ROLES" % role)
			check(
				(
					hinst.find_child("Main_Rotor", true, false) != null
					and hinst.find_child("Tail_Rotor", true, false) != null
				),
				"%s exposes Main_Rotor and Tail_Rotor" % role
			)
		else:
			for wn: String in ["Wheel_Nose", "Wheel_L", "Wheel_R"]:
				check(hinst.find_child(wn, true, false) != null, "%s exposes %s" % [role, wn])
		hinst.free()

	var sim := SimHelpers.new_match(7, [false, false])
	for heli_pair: Array in [["ah1z", 0, "usa"], ["mi28nm", 1, "russia"]]:
		var did := str(heli_pair[0])
		var heli := sim.spawn_unit(did, int(heli_pair[1]), Vector2i(22, 22))
		heli.air_state = Entity.AirState.OUTBOUND
		var hv := EntityView.new()
		hv.setup(heli, null, str(heli_pair[2]))
		check(hv.model.find_child("LOD1", true, false) != null, "%s attaches LOD1" % did)
		check(
			(
				hv.model.find_child("MainRotorDisc", true, false) != null
				and hv.model.find_child("TailRotorDisc", true, false) != null
			),
			"%s HeliAnimator attaches main and tail rotor discs" % did
		)
		var mr := hv.model.find_child("Main_Rotor", true, false) as Node3D
		var tr := hv.model.find_child("Tail_Rotor", true, false) as Node3D
		if mr != null and tr != null:
			var y0 := mr.rotation.y
			var x0 := tr.rotation.x
			hv.update_from(heli, 1.0, 0.05, sim)
			check(mr.rotation.y > y0 and tr.rotation.x > x0, "%s spins main and tail rotors" % did)
		hv.free()

	for jet_pair: Array in [["j20", 1, "china"], ["su22_ir", 1, "iran"]]:
		var did := str(jet_pair[0])
		var jet := sim.spawn_unit(did, int(jet_pair[1]), Vector2i(26, 22))
		jet.air_state = Entity.AirState.OUTBOUND
		var jv := EntityView.new()
		jv.setup(jet, null, str(jet_pair[2]))
		check(jv.model.find_child("LOD1", true, false) != null, "%s attaches LOD1" % did)
		var wn := jv.model.find_child("Wheel_Nose", true, false) as Node3D
		check(wn != null and not wn.visible, "%s retracts Wheel_Nose in flight" % did)
		jv.free()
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
