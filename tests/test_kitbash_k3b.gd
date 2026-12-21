## Verifies Kitbash K3B derived models (North Korea & Belarus vehicles/UCAV + US & Iran
## strategic buildings) meet LOD0/LOD1 budgets, size_m match, node hierarchies, published
## proportions, Phase D building discipline caps, PBR wiring and unit->role mappings.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const MAX_BLDG_TRIS := 30000
const MAX_FOOTPRINT_FILL := 0.85
const TURRET_ROLES: Array[String] = [
	"chonma_ifv",
	"m2020_mbt",
	"koksan",
	"kn25_mlrs",
	"pongae5",
	"cayman_scout",
	"volat_v2",
	"polonez_m",
]
const VEHICLE_ROLES: Array[String] = [
	"chonma_ifv",
	"m2020_mbt",
	"koksan",
	"kn25_mlrs",
	"pongae5",
	"cayman_scout",
	"volat_v2",
	"polonez_m",
	"groza_ew",
]
const WHEELED_K3B: Array[String] = [
	"chonma_ifv",
	"kn25_mlrs",
	"pongae5",
	"cayman_scout",
	"volat_v2",
	"polonez_m",
	"groza_ew",
]
const TRACKED_K3B: Array[String] = ["m2020_mbt", "koksan"]
const BUILDING_ROLES: Array[String] = ["strategic_us", "strategic_ir"]
const UNIT_MAP := [
	["chonma_ifv", "north_korea", "chonma_ifv"],
	["m2020_mbt", "north_korea", "m2020_mbt"],
	["koksan", "north_korea", "koksan"],
	["kn25_mlrs", "north_korea", "kn25_mlrs"],
	["pongae5", "north_korea", "pongae5"],
	["saetbyol9", "north_korea", "saetbyol9"],
	["cayman_scout", "belarus", "cayman_scout"],
	["volat_v2", "belarus", "volat_v2"],
	["polonez_m", "belarus", "polonez_m"],
	["groza_ew", "belarus", "groza_ew"],
	["strategic_us", "usa", "strategic_us"],
	["strategic_ir", "iran", "strategic_ir"],
]


## Checks GLB budgets, AABB drift, LOD1 ratios, shadow proxies, hierarchies and proportions.
func test_kitbash_k3b_models_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in VEHICLE_ROLES:
		_check_role_budget(manifest, role, true)
		_check_vehicle_nodes(manifest[role], role)
	for wrole: String in WHEELED_K3B:
		check(CombatSurface.WHEELED_ROLES.has(wrole), "%s registered wheeled" % wrole)
	for trole: String in TRACKED_K3B:
		check(not CombatSurface.WHEELED_ROLES.has(trole), "%s is tracked, not wheeled" % trole)
	check(
		ModelRoles.BUILDING_COMPATIBLE_VEHICLE_ROLES.has("pongae5"),
		"pongae5 building-compatible TEL"
	)

	_check_role_budget(manifest, "saetbyol9", false)
	_check_saetbyol9_nodes(manifest["saetbyol9"])
	check(AircraftPbrSpecs.AIR_ROLE_CLASS.has("saetbyol9"), "saetbyol9 in AIR_ROLE_CLASS")
	check(AircraftMaterials.lod1_path_for("saetbyol9") != "", "saetbyol9 has aircraft LOD1 path")

	for brole: String in BUILDING_ROLES:
		_check_strategic_building(manifest, brole)

	_check_k3b_proportions(manifest)
	ModelLibrary.clear_cache()


## Checks unit->role mappings, wheeled flags and live ModelLibrary.build() for all 12 K3B defs.
func test_kitbash_k3b_unit_to_role_mappings() -> void:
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
		if WHEELED_K3B.has(exp_role):
			check(CombatSurface.is_wheeled(def, fac), "%s is wheeled" % did)
		elif TRACKED_K3B.has(exp_role):
			check(not CombatSurface.is_wheeled(def, fac), "%s is tracked" % did)
		var built := ModelLibrary.build(def, fac)
		check(built != null and built.get_child_count() > 0, "%s builds 3D model" % did)
		if built != null:
			_check_built_unit(did, built)
			built.free()
	ModelLibrary.clear_cache()


func _check_built_unit(did: String, built: Node3D) -> void:
	if did == "saetbyol9":
		check(built.find_child("PusherProp", true, false) != null, "saetbyol9 exposes PusherProp")
	elif did == "groza_ew":
		check(built.find_child("EwDish", true, false) != null, "groza_ew exposes EwDish")
		check(built.find_child("EwBeacon", true, false) != null, "groza_ew attaches EwBeacon")
		check(built.find_child("Turret", true, false) == null, "groza_ew omits Turret for EW spin")
	elif did == "strategic_us":
		check(built.find_child("CommandDeck", true, false) != null, "strategic_us CommandDeck")
		check(built.find_child("SatcomArray", true, false) != null, "strategic_us SatcomArray")
		check(built.find_child("RadarDish", true, false) != null, "strategic_us RadarDish")
		check(built.find_child("LOD1", true, false) != null, "strategic_us attaches LOD1")
	elif did == "strategic_ir":
		check(built.find_child("SiloShaft", true, false) != null, "strategic_ir SiloShaft")
		check(built.find_child("ShahabMissile", true, false) != null, "strategic_ir ShahabMissile")
		check(built.find_child("GantryTower", true, false) != null, "strategic_ir GantryTower")
		check(built.find_child("TunnelPortal", true, false) != null, "strategic_ir TunnelPortal")
		check(built.find_child("LOD1", true, false) != null, "strategic_ir attaches LOD1")
	elif did == "pongae5":
		var ok := (
			built.find_child("Turret", true, false) != null
			and built.find_child("Muzzle", true, false) != null
		)
		check(ok, "pongae5 building exposes Turret and Muzzle")
	else:
		var ok := (
			built.find_child("Turret", true, false) != null
			and built.find_child("Muzzle", true, false) != null
			and built.find_child("LOD1", true, false) != null
		)
		check(ok, "%s builds with Turret/Muzzle/LOD1" % did)
		if did == "chonma_ifv" or did == "volat_v2":
			check(
				built.find_child("IfvAtgmPod", true, false) != null, "%s exposes IfvAtgmPod" % did
			)


func _check_k3b_proportions(manifest: Dictionary) -> void:
	# WHY: enforce published dimensions (K1 Malka lesson: guns/masts/launchers never overshoot).
	var kk_sz: Array = manifest.get("koksan", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(kk_sz[2]) >= 11.4 and float(kk_sz[2]) <= 13.5,
		"koksan overall length %.2f m in [11.4, 13.5]" % float(kk_sz[2])
	)
	check(
		float(kk_sz[1]) >= 3.8 and float(kk_sz[1]) <= 5.2,
		"koksan elevated 170 mm height %.2f m in [3.8, 5.2]" % float(kk_sz[1])
	)
	var m20_sz: Array = manifest.get("m2020_mbt", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(m20_sz[2]) >= 9.6 and float(m20_sz[2]) <= 10.9,
		"m2020_mbt overall length %.2f m in [9.6, 10.9]" % float(m20_sz[2])
	)
	var kn_sz: Array = manifest.get("kn25_mlrs", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(kn_sz[2]) >= 10.2 and float(kn_sz[2]) <= 11.6,
		"kn25_mlrs length %.2f m in [10.2, 11.6]" % float(kn_sz[2])
	)
	var pn_sz: Array = manifest.get("pongae5", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(pn_sz[1]) >= 7.5 and float(pn_sz[1]) <= 9.2,
		"pongae5 erected canister height %.2f m in [7.5, 9.2]" % float(pn_sz[1])
	)
	var pl_sz: Array = manifest.get("polonez_m", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(pl_sz[2]) >= 11.8 and float(pl_sz[2]) <= 13.2,
		"polonez_m MZKT-7930 length %.2f m in [11.8, 13.2]" % float(pl_sz[2])
	)
	var gz_sz: Array = manifest.get("groza_ew", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(gz_sz[1]) >= 5.2 and float(gz_sz[1]) <= 6.4,
		"groza_ew mast/dish height %.2f m in [5.2, 6.4]" % float(gz_sz[1])
	)


func _check_strategic_building(manifest: Dictionary, role: String) -> void:
	check(manifest.has(role), "%s present in manifest.json" % role)
	var entry: Dictionary = manifest.get(role, {})
	check(BuildingMaterials.uses_building_pbr(entry), "%s enables building_pbr" % role)
	var hq_p := str(entry.get("path", ""))
	var l1_p := str(entry.get("lod1", ""))
	var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
	var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
	check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs exist" % role)
	var hq_t := int(_inspect_glb(role, hq_p, exp_v)["tris"])
	var l1_t := int(_inspect_glb(role + ":lod1", l1_p, exp_v)["tris"])
	var ratio := float(l1_t) / maxf(float(hq_t), 1.0)
	check(hq_t >= 1000 and hq_t <= MAX_BLDG_TRIS, "%s HQ %d in [1k, 30k]" % [role, hq_t])
	check(ratio >= 0.35 and ratio <= 0.55, "%s LOD1 %.1f%% in [35, 55]" % [role, ratio * 100.0])
	var def := Rules.get_def(role)
	var built := ModelLibrary.build(def, def.faction)
	var fp_span := Vector2(def.footprint) * WorldSpace.CELL_SIZE
	var box := _measure_lod0_aabb(built)
	check(
		(
			box.size.x / fp_span.x <= MAX_FOOTPRINT_FILL + 0.015
			and box.size.z / fp_span.y <= MAX_FOOTPRINT_FILL + 0.015
		),
		(
			"%s footprint fill (%.2f, %.2f) <= %.2f"
			% [role, box.size.x / fp_span.x, box.size.z / fp_span.y, MAX_FOOTPRINT_FILL]
		)
	)
	built.free()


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
		elif role == "groza_ew":
			check(inst.find_child("EwDish", true, false) != null, "groza_ew[%s] EwDish" % key)
			check(inst.find_child("Turret", true, false) == null, "groza_ew[%s] no Turret" % key)
		if role == "chonma_ifv" or role == "volat_v2":
			check(
				inst.find_child("IfvAtgmPod", true, false) != null,
				"%s[%s] has IfvAtgmPod" % [role, key]
			)
		if key == "lod1":
			check(inst.find_child("ShadowProxy", true, false) != null, "%s ShadowProxy" % role)
		inst.free()


func _check_saetbyol9_nodes(entry: Dictionary) -> void:
	var hq := (load(str(entry.get("path", ""))) as PackedScene).instantiate()
	check(hq.find_child("PusherProp", true, false) != null, "saetbyol9 HQ has PusherProp")
	hq.free()
	var l1 := (load(str(entry.get("lod1", ""))) as PackedScene).instantiate()
	check(l1.find_child("ShadowProxy", true, false) != null, "saetbyol9 LOD1 ShadowProxy")
	l1.free()


func _measure_lod0_aabb(root_node: Node3D) -> AABB:
	var lod1 := root_node.find_child("LOD1", true, false)
	var has_box := false
	var out := AABB()
	var stack: Array = [[root_node, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var node := pair[0] as Node
		if node == lod1:
			continue
		var xf: Transform3D = pair[1]
		if node is Node3D:
			xf = xf * (node as Node3D).transform
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			if mi.mesh != null:
				var lb := mi.mesh.get_aabb()
				var wb := AABB(xf * lb.get_endpoint(0), Vector3.ZERO)
				for i: int in range(1, 8):
					wb = wb.expand(xf * lb.get_endpoint(i))
				out = wb if not has_box else out.merge(wb)
				has_box = true
		for ch: Node in node.get_children():
			stack.append([ch, xf])
	return out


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
