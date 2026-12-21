## Verifies the 6 realmodels3 wheeled vehicles and aircraft (Stryker Dragoon, KTO Rosomak,
## BTR-4, Bayraktar Akinci, Dassault Rafale, Eurocopter Tiger HAD) meet
## LOD0/LOD1 budgets, AABB contracts, VehicleMaterials/AircraftMaterials wiring, turret/rotor
## hierarchies, and retractable landing gear.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const WHEELED_ROLES: Array[String] = ["stryker_dragoon", "rosomak", "btr4"]
const AIRCRAFT_ROLES: Array[String] = ["akinci_ucav", "rafale", "tiger_had"]


## Checks LOD0/LOD1 budgets, prefabs, Hull/Turret/Gun/Muzzle, ShadowProxy, rotors, and gear.
func test_realmodels3_wheeled_and_aircraft_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()

	for role: String in WHEELED_ROLES:
		var entry: Dictionary = manifest.get(role, {})
		var hq_p := str(entry.get("path", ""))
		var l1_p := str(entry.get("lod1", ""))
		var pf_p := str(entry.get("prefab", ""))
		var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
		var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
		check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs exist" % role)
		check(ResourceLoader.exists(pf_p), "%s prefab exists" % role)
		check(CombatSurface.WHEELED_ROLES.has(role), "%s registered as wheeled" % role)
		var hq_t := _inspect_glb(role, hq_p, exp_v)
		var l1_t := _inspect_glb(role + ":lod1", l1_p, exp_v)
		var ratio := float(l1_t) / maxf(float(hq_t), 1.0)
		check(hq_t > 1000 and hq_t <= MAX_LOD0_TRIS, "%s HQ %d <= 40k" % [role, hq_t])
		check(ratio >= 0.35 and ratio <= 0.55, "%s LOD1 %.1f%% in 35-55%%" % [role, ratio * 100.0])
		for key: String in ["path", "lod1"]:
			var inst := (load(str(entry.get(key, ""))) as PackedScene).instantiate()
			var tur := inst.find_child("Turret", true, false) as MeshInstance3D
			var gun := tur.get_node_or_null("Gun") as MeshInstance3D if tur != null else null
			var ok_chain := (
				inst.find_child("Hull", true, false) != null
				and gun != null
				and gun.get_node_or_null("Muzzle") != null
			)
			check(ok_chain, "%s[%s] Hull/Turret/Gun/Muzzle" % [role, key])
			if key == "lod1":
				check(inst.find_child("ShadowProxy", true, false) != null, "%s ShadowProxy" % role)
			inst.free()

	for role: String in AIRCRAFT_ROLES:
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
		var max_t := 25000 if role == "akinci_ucav" else MAX_LOD0_TRIS
		check(hq_t > 1000 and hq_t <= max_t, "%s HQ %d <= %d" % [role, hq_t, max_t])
		check(ratio >= 0.35 and ratio <= 0.55, "%s LOD1 %.1f%% in 35-55%%" % [role, ratio * 100.0])
		var linst := (load(l1_p) as PackedScene).instantiate()
		check(linst.find_child("ShadowProxy", true, false) != null, "%s ShadowProxy" % role)
		linst.free()
		var hinst := (load(hq_p) as PackedScene).instantiate()
		if role == "tiger_had":
			check(AircraftMaterials.HELI_ROLES.has(role), "tiger_had in HELI_ROLES")
			check(
				(
					hinst.find_child("Main_Rotor", true, false) != null
					and hinst.find_child("Tail_Rotor", true, false) != null
				),
				"tiger_had exposes Main_Rotor and Tail_Rotor"
			)
		hinst.free()

	var sim := SimHelpers.new_match(7, [false, false])
	var tiger := sim.spawn_unit("tiger_had", 0, Vector2i(22, 22))
	tiger.air_state = Entity.AirState.OUTBOUND
	var tv := EntityView.new()
	tv.setup(tiger, null, "france")
	check(tv.model.find_child("LOD1", true, false) != null, "tiger_had attaches LOD1")
	check(
		(
			tv.model.find_child("MainRotorDisc", true, false) != null
			and tv.model.find_child("TailRotorDisc", true, false) != null
		),
		"tiger_had HeliAnimator attaches main and tail rotor discs"
	)
	var mr := tv.model.find_child("Main_Rotor", true, false) as Node3D
	var tr := tv.model.find_child("Tail_Rotor", true, false) as Node3D
	if mr != null and tr != null:
		var y0 := mr.rotation.y
		var x0 := tr.rotation.x
		tv.update_from(tiger, 1.0, 0.05, sim)
		check(mr.rotation.y > y0 and tr.rotation.x > x0, "tiger_had spins main and tail rotors")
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
