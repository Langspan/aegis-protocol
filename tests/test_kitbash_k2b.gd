## Verifies Kitbash K2B derived models (Europe & Turkey wheeled vehicles + Baba Yaga hexacopter)
## meet LOD0/LOD1 budgets, size_m match, node hierarchies, PBR wiring and unit->role mappings.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const VEHICLE_ROLES: Array[String] = [
	"homar_k",
	"bohdana",
	"vbci",
	"caesar_sph",
	"fennek",
	"boxer_crv",
	"iris_t_slm",
	"kirpi",
]
const UNIT_MAP := [
	["homar_k", "poland", "homar_k"],
	["bohdana", "ukraine", "bohdana"],
	["baba_yaga", "ukraine", "baba_yaga"],
	["vbci", "france", "vbci"],
	["caesar_sph", "france", "caesar_sph"],
	["fennek", "germany", "fennek"],
	["boxer_crv", "germany", "boxer_crv"],
	["iris_t_slm", "germany", "iris_t_slm"],
	["kirpi", "turkey", "kirpi"],
]


## Checks GLB budgets, AABB drift, LOD1 ratios, shadow proxies, hierarchies and proportions.
func test_kitbash_k2b_models_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in VEHICLE_ROLES:
		_check_role_budget(manifest, role, true)
		_check_vehicle_nodes(manifest[role], role)
		check(CombatSurface.WHEELED_ROLES.has(role), "%s registered wheeled" % role)
	_check_role_budget(manifest, "baba_yaga", false)
	_check_baba_yaga_nodes(manifest["baba_yaga"])
	check(AircraftPbrSpecs.AIR_ROLE_CLASS.has("baba_yaga"), "baba_yaga in AIR_ROLE_CLASS")
	check(AircraftMaterials.lod1_path_for("baba_yaga") != "", "baba_yaga has aircraft LOD1 path")
	check(
		ModelRoles.BUILDING_COMPATIBLE_VEHICLE_ROLES.has("iris_t_slm"),
		"iris_t_slm building-compatible TEL"
	)
	_check_k2b_proportions(manifest)
	ModelLibrary.clear_cache()


## Checks unit->role mappings, wheeled flags and live ModelLibrary.build() for all 9 K2B units.
func test_kitbash_k2b_unit_to_role_mappings() -> void:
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
		if VEHICLE_ROLES.has(exp_role):
			check(CombatSurface.is_wheeled(def, fac), "%s is wheeled" % did)
		var built := ModelLibrary.build(def, fac)
		check(built != null and built.get_child_count() > 0, "%s builds 3D model" % did)
		if built != null:
			_check_built_unit(did, built)
			built.free()
	ModelLibrary.clear_cache()


func _check_built_unit(did: String, built: Node3D) -> void:
	if did == "baba_yaga":
		for i: int in range(1, 7):
			var pname := "LiftProp_%d" % i
			check(built.find_child(pname, true, false) != null, "baba_yaga exposes %s" % pname)
	elif did == "iris_t_slm":
		var ok := (
			built.find_child("Turret", true, false) != null
			and built.find_child("Muzzle", true, false) != null
		)
		check(ok, "iris_t_slm building exposes Turret and Muzzle")
	else:
		var ok := (
			built.find_child("Turret", true, false) != null
			and built.find_child("Muzzle", true, false) != null
			and built.find_child("LOD1", true, false) != null
		)
		check(ok, "%s builds with Turret/Muzzle/LOD1" % did)
		if did == "boxer_crv":
			check(
				built.find_child("IfvAtgmPod", true, false) != null, "boxer_crv exposes IfvAtgmPod"
			)


func _check_k2b_proportions(manifest: Dictionary) -> void:
	# WHY: enforce published vehicle dimensions so barrels/masts/launchers never overshoot hull.
	for sph: String in ["bohdana", "caesar_sph"]:
		var entry: Dictionary = manifest.get(sph, {})
		var sz: Array = entry.get("size_m", [0.0, 0.0, 0.0])
		check(
			float(sz[2]) >= 9.0 and float(sz[2]) <= 10.6,
			"%s overall length %.2f m in [9.0, 10.6]" % [sph, float(sz[2])]
		)
		check(
			float(sz[1]) >= 4.2 and float(sz[1]) <= 5.5,
			"%s elevated 155 mm height %.2f m in [4.2, 5.5]" % [sph, float(sz[1])]
		)
	var fen_sz: Array = manifest.get("fennek", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(fen_sz[2]) >= 5.2 and float(fen_sz[2]) <= 5.9,
		"fennek length %.2f m in [5.2, 5.9]" % float(fen_sz[2])
	)
	check(
		float(fen_sz[1]) >= 3.0 and float(fen_sz[1]) <= 3.6,
		"fennek BAA mast height %.2f m in [3.0, 3.6]" % float(fen_sz[1])
	)
	var iris_sz: Array = manifest.get("iris_t_slm", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(iris_sz[1]) >= 6.0 and float(iris_sz[1]) <= 7.0,
		"iris_t_slm vertical canister height %.2f m in [6.0, 7.0]" % float(iris_sz[1])
	)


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
		var tur := inst.find_child("Turret", true, false) as MeshInstance3D
		var gun := tur.get_node_or_null("Gun") as MeshInstance3D if tur != null else null
		var ok_c := gun != null and gun.get_node_or_null("Muzzle") != null
		check(ok_c, "%s[%s] has Turret/Gun/Muzzle" % [role, key])
		if role == "boxer_crv":
			check(
				inst.find_child("IfvAtgmPod", true, false) != null,
				"boxer_crv[%s] has IfvAtgmPod" % key
			)
		if key == "lod1":
			check(inst.find_child("ShadowProxy", true, false) != null, "%s ShadowProxy" % role)
		inst.free()


func _check_baba_yaga_nodes(entry: Dictionary) -> void:
	var hq := (load(str(entry.get("path", ""))) as PackedScene).instantiate()
	for i: int in range(1, 7):
		var pname := "LiftProp_%d" % i
		check(hq.find_child(pname, true, false) != null, "baba_yaga HQ has %s" % pname)
	hq.free()
	var l1 := (load(str(entry.get("lod1", ""))) as PackedScene).instantiate()
	check(l1.find_child("ShadowProxy", true, false) != null, "baba_yaga LOD1 ShadowProxy")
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
	var dx := absf(actual.x - expected.x) / maxf(expected.x, 0.01)
	var dy := absf(actual.y - expected.y) / maxf(expected.y, 0.01)
	var dz := absf(actual.z - expected.z) / maxf(expected.z, 0.01)
	return maxf(dx, maxf(dy, dz))
