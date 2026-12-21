## Verifies Kitbash K1A derived models (US/Russia/Iran launchers, air defence, drones, artillery)
## meet LOD0/LOD1 budgets, size_m match, node hierarchies, PBR wiring and unit->role mappings.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const TURRET_ROLES: Array[String] = [
	"avenger", "malka", "fajr5", "fateh110", "bavar373", "kowsar_mlrs", "sayyad_sam"
]
const VEHICLE_ROLES: Array[String] = [
	"avenger", "malka", "krasukha", "fajr5", "fateh110", "bavar373", "kowsar_mlrs", "sayyad_sam"
]
const WHEELED_K1A: Array[String] = [
	"avenger", "krasukha", "fajr5", "fateh110", "bavar373", "kowsar_mlrs", "sayyad_sam"
]
const AIR_ROLES: Array[String] = ["switchblade600", "ababil3", "shahed129", "kowsar"]
const PROP_DRONES: Array[String] = ["switchblade600", "ababil3", "shahed129"]
const UNIT_MAP := [
	["avenger", "usa", "avenger"],
	["malka", "russia", "malka"],
	["ew_truck", "russia", "krasukha"],
	["fajr5", "iran", "fajr5"],
	["fateh110", "iran", "fateh110"],
	["bavar373", "iran", "bavar373"],
	["kowsar_mlrs", "iran", "kowsar_mlrs"],
	["sayyad_sam", "iran", "sayyad_sam"],
	["switchblade600", "usa", "switchblade600"],
	["ababil3", "iran", "ababil3"],
	["shahed129", "iran", "shahed129"],
	["kowsar", "iran", "kowsar"],
]


## Checks GLB budgets, AABB drift, LOD1 ratios, shadow proxies, hierarchies and gameplay wiring.
func test_kitbash_k1a_models_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in VEHICLE_ROLES:
		_check_role_budget(manifest, role, true)
		_check_vehicle_nodes(manifest[role], role)
	for role: String in AIR_ROLES:
		_check_role_budget(manifest, role, false)
		_check_aircraft_nodes(manifest[role], role)
		check(AircraftPbrSpecs.AIR_ROLE_CLASS.has(role), "%s in AIR_ROLE_CLASS" % role)
		check(AircraftMaterials.lod1_path_for(role) != "", "%s has aircraft LOD1 path" % role)
	for wrole: String in WHEELED_K1A:
		check(CombatSurface.WHEELED_ROLES.has(wrole), "%s registered wheeled" % wrole)
	check(not CombatSurface.WHEELED_ROLES.has("malka"), "malka is tracked, not wheeled")
	check(ModelRoles.BUILDING_COMPATIBLE_VEHICLE_ROLES.has("bavar373"), "bavar373 building TEL")
	check(ModelRoles.LOITERING_ROLES.has("switchblade600"), "switchblade600 loitering role")
	_check_malka_proportions(manifest["malka"])
	ModelLibrary.clear_cache()


func _check_malka_proportions(entry: Dictionary) -> void:
	# WHY: real 2S7M hull is ~10.5 m, overall ~13.1 m (~2.6-3 m overhang), near-horizontal travel lock.
	for key: String in ["path", "lod1"]:
		var inst := (load(str(entry.get(key, ""))) as PackedScene).instantiate()
		var hull := inst.find_child("Hull", true, false) as MeshInstance3D
		var tur := inst.find_child("Turret", true, false) as MeshInstance3D
		var gun := tur.get_node_or_null("Gun") as MeshInstance3D if tur != null else null
		var muz := gun.get_node_or_null("Muzzle") as Node3D if gun != null else null
		check(hull != null and gun != null and muz != null, "malka[%s] has Hull/Gun/Muzzle" % key)
		if hull != null and gun != null and muz != null:
			var hull_box := _node_world_aabb(inst, hull)
			var gun_box := _node_world_aabb(inst, gun)
			var total_box := hull_box.merge(gun_box)
			var overhang := gun_box.end.z - hull_box.end.z
			check(
				hull_box.size.z >= 9.8 and hull_box.size.z <= 11.2,
				"malka[%s] hull length %.2f m in [9.8, 11.2]" % [key, hull_box.size.z]
			)
			check(
				total_box.size.z >= 12.4 and total_box.size.z <= 13.8,
				"malka[%s] overall length %.2f m in [12.4, 13.8]" % [key, total_box.size.z]
			)
			check(
				overhang >= 2.2 and overhang <= 3.2,
				"malka[%s] barrel overhang %.2f m in [2.2, 3.2]" % [key, overhang]
			)
			check(
				total_box.size.y >= 3.0 and total_box.size.y <= 4.2,
				"malka[%s] travel height %.2f m in [3.0, 4.2]" % [key, total_box.size.y]
			)
			var muz_w := _world_xform(inst, muz).origin
			check(
				absf(muz_w.x) < 0.08 and muz_w.z >= gun_box.end.z - 0.15 and muz_w.y < 4.0,
				"malka[%s] Muzzle %s sits at horizontal barrel tip" % [key, muz_w]
			)
		inst.free()


func _world_xform(root_node: Node, target: Node3D) -> Transform3D:
	var chain: Array[Node3D] = []
	var cur: Node = target
	while cur != null and cur != root_node:
		if cur is Node3D:
			chain.append(cur as Node3D)
		cur = cur.get_parent()
	var xf := Transform3D.IDENTITY
	for i: int in range(chain.size() - 1, -1, -1):
		xf = xf * chain[i].transform
	return xf


func _node_world_aabb(root_node: Node, mi: MeshInstance3D) -> AABB:
	var xf := _world_xform(root_node, mi)
	var lb := mi.mesh.get_aabb()
	var out := AABB(xf * lb.get_endpoint(0), Vector3.ZERO)
	for i: int in range(1, 8):
		out = out.expand(xf * lb.get_endpoint(i))
	return out


## Checks unit->role mappings and runtime ModelLibrary.build() hierarchy for all 12 K1A units.
func test_kitbash_k1a_unit_to_role_mappings() -> void:
	ModelLibrary.clear_cache()
	for row: Array in UNIT_MAP:
		var did := str(row[0])
		var fac := str(row[1])
		var exp_role := str(row[2])
		check_eq(
			ModelLibrary.role_for_def(did, fac), exp_role, "%s (%s) -> %s" % [did, fac, exp_role]
		)
		var def := Rules.get_def(did)
		check(def != null, "def '%s' exists" % did)
		if def == null:
			continue
		var built := ModelLibrary.build(def, fac)
		check(built != null and built.get_child_count() > 0, "%s builds 3D model" % did)
		if built != null:
			_check_built_unit(did, built)
			built.free()
	ModelLibrary.clear_cache()


func _check_built_unit(did: String, built: Node3D) -> void:
	if did == "bavar373":
		var ok := (
			built.find_child("Turret", true, false) != null
			and built.find_child("Muzzle", true, false) != null
		)
		check(ok, "bavar373 building exposes Turret and Muzzle")
	elif did == "ew_truck":
		check(built.find_child("EwDish", true, false) != null, "ew_truck exposes EwDish")
		check(built.find_child("EwBeacon", true, false) != null, "ew_truck attaches EwBeacon")
		check(built.find_child("Turret", true, false) == null, "ew_truck omits Turret for EW spin")
	elif did == "sayyad_sam":
		check(built.find_child("AaRadarBar", true, false) != null, "sayyad_sam exposes AaRadarBar")
	elif PROP_DRONES.has(did):
		check(built.find_child("PusherProp", true, false) != null, "%s exposes PusherProp" % did)
	elif did == "kowsar":
		check(built.find_child("Wheel_Nose", true, false) != null, "kowsar exposes Wheel_Nose")


func _check_role_budget(manifest: Dictionary, role: String, need_prefab: bool) -> void:
	check(manifest.has(role), "%s present in manifest.json" % role)
	var entry: Dictionary = manifest.get(role, {})
	var hq_p := str(entry.get("path", ""))
	var l1_p := str(entry.get("lod1", ""))
	var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
	var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
	check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs exist" % role)
	if need_prefab:
		check(ResourceLoader.exists(str(entry.get("prefab", ""))), "%s prefab exists" % role)
	var hq_t := int(_inspect_glb(role, hq_p, exp_v)["tris"])
	var l1_t := int(_inspect_glb(role + ":lod1", l1_p, exp_v)["tris"])
	var ratio := float(l1_t) / maxf(float(hq_t), 1.0)
	check(hq_t > 1000 and hq_t <= MAX_LOD0_TRIS, "%s HQ %d in (1k, 40k]" % [role, hq_t])
	check(ratio >= 0.35 and ratio <= 0.55, "%s LOD1 %.1f%% in [35, 55]" % [role, ratio * 100.0])


func _check_vehicle_nodes(entry: Dictionary, role: String) -> void:
	for key: String in ["path", "lod1"]:
		var inst := (load(str(entry.get(key, ""))) as PackedScene).instantiate()
		check(inst.find_child("Hull", true, false) != null, "%s[%s] has Hull" % [role, key])
		if TURRET_ROLES.has(role):
			var tur := inst.find_child("Turret", true, false) as MeshInstance3D
			var gun := tur.get_node_or_null("Gun") as MeshInstance3D if tur != null else null
			var ok_c := gun != null and gun.get_node_or_null("Muzzle") != null
			check(ok_c, "%s[%s] has Turret/Gun/Muzzle" % [role, key])
		elif role == "krasukha":
			check(inst.find_child("EwDish", true, false) != null, "krasukha[%s] EwDish" % key)
			check(inst.find_child("Turret", true, false) == null, "krasukha[%s] no Turret" % key)
		if role == "sayyad_sam":
			check(inst.find_child("AaRadarBar", true, false) != null, "sayyad[%s] radar" % key)
		if key == "lod1":
			check(inst.find_child("ShadowProxy", true, false) != null, "%s ShadowProxy" % role)
		inst.free()


func _check_aircraft_nodes(entry: Dictionary, role: String) -> void:
	var hq := (load(str(entry.get("path", ""))) as PackedScene).instantiate()
	if PROP_DRONES.has(role):
		check(hq.find_child("PusherProp", true, false) != null, "%s HQ PusherProp" % role)
	elif role == "kowsar":
		for wname: String in ["Wheel_Nose", "Wheel_L", "Wheel_R"]:
			check(hq.find_child(wname, true, false) != null, "kowsar HQ %s" % wname)
	hq.free()
	var l1 := (load(str(entry.get("lod1", ""))) as PackedScene).instantiate()
	check(l1.find_child("ShadowProxy", true, false) != null, "%s LOD1 ShadowProxy" % role)
	l1.free()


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
