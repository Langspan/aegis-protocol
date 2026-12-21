## Verifies Kitbash K3A derived China & India models (11 ground vehicles + Wing Loong II UCAV,
## HAL LCH Prachand attack helicopter & HAL Tejas Mk-1A tailless delta jet) meet LOD0/LOD1
## budgets, size_m match, node hierarchies, PBR/surface wiring, dimensions, and unit->role maps.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const VEHICLE_ROLES: Array[String] = [
	"dongfeng_mengshi",
	"zbd04a",
	"pgz09",
	"pcl181",
	"phl16",
	"kalyani_m4",
	"abhay_ifv",
	"arjun_mk1a",
	"k9_vajra",
	"pinaka_mlrs",
	"akash_sam",
]
const WHEELED_ROLES: Array[String] = [
	"dongfeng_mengshi",
	"pcl181",
	"phl16",
	"kalyani_m4",
	"pinaka_mlrs",
]
const TRACKED_ROLES: Array[String] = [
	"zbd04a",
	"pgz09",
	"abhay_ifv",
	"arjun_mk1a",
	"k9_vajra",
	"akash_sam",
]
const AIR_ROLES: Array[String] = ["wing_loong", "prachand_heli", "tejas_mk1a"]
const UNIT_MAP := [
	["dongfeng_mengshi", "china", "dongfeng_mengshi"],
	["zbd04a", "china", "zbd04a"],
	["pgz09", "china", "pgz09"],
	["pcl181", "china", "pcl181"],
	["phl16", "china", "phl16"],
	["wing_loong", "china", "wing_loong"],
	["kalyani_m4", "india", "kalyani_m4"],
	["abhay_ifv", "india", "abhay_ifv"],
	["arjun_mk1a", "india", "arjun_mk1a"],
	["k9_vajra", "india", "k9_vajra"],
	["pinaka_mlrs", "india", "pinaka_mlrs"],
	["akash_sam", "india", "akash_sam"],
	["prachand_heli", "india", "prachand_heli"],
	["tejas_mk1a", "india", "tejas_mk1a"],
]


## Checks GLB budgets, AABB drift, LOD1 ratios, shadow proxies, hierarchies, and dimensions.
func test_kitbash_k3a_models_meet_budgets_and_hierarchies() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in VEHICLE_ROLES:
		_check_role_budget(manifest, role, true, true)
		_check_vehicle_nodes(manifest[role], role)
	for w_role: String in WHEELED_ROLES:
		check(CombatSurface.WHEELED_ROLES.has(w_role), "%s registered wheeled" % w_role)
	for t_role: String in TRACKED_ROLES:
		check(not CombatSurface.WHEELED_ROLES.has(t_role), "%s stays tracked" % t_role)
	check(VehicleMaterials.HERO_ROLES.has("arjun_mk1a"), "arjun_mk1a uses 2K hero PBR")
	for a_role: String in AIR_ROLES:
		_check_role_budget(manifest, a_role, false, a_role != "prachand_heli")
		check(AircraftPbrSpecs.AIR_ROLE_CLASS.has(a_role), "%s in AIR_ROLE_CLASS" % a_role)
		check(AircraftMaterials.lod1_path_for(a_role) != "", "%s registered aircraft LOD1" % a_role)
		_check_air_nodes(manifest[a_role], a_role)
	check(AircraftMaterials.HELI_ROLES.has("prachand_heli"), "prachand_heli in HELI_ROLES")
	_check_k3a_proportions(manifest)
	ModelLibrary.clear_cache()


## Checks unit->role mappings, drive types, rotor/prop/gear animators, and live ModelLibrary.build.
func test_kitbash_k3a_unit_to_role_mappings() -> void:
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
			var want_w := WHEELED_ROLES.has(exp_role)
			check_eq(CombatSurface.is_wheeled(def, fac), want_w, "%s wheeled=%s" % [did, want_w])
		var built := ModelLibrary.build(def, fac)
		check(built != null and built.get_child_count() > 0, "%s builds 3D model" % did)
		if built != null:
			_check_built_unit(did, built)
			built.free()
	_check_air_animators()
	ModelLibrary.clear_cache()


func _check_air_animators() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	var heli := sim.spawn_unit("prachand_heli", 0, Vector2i(22, 22))
	heli.air_state = Entity.AirState.OUTBOUND
	var hv := EntityView.new()
	hv.setup(heli, null, "india")
	check(hv.model.find_child("LOD1", true, false) != null, "prachand_heli attaches LOD1")
	check(
		(
			hv.model.find_child("MainRotorDisc", true, false) != null
			and hv.model.find_child("TailRotorDisc", true, false) != null
		),
		"prachand_heli HeliAnimator attaches main and tail rotor discs"
	)
	var mr := hv.model.find_child("Main_Rotor", true, false) as Node3D
	var tr := hv.model.find_child("Tail_Rotor", true, false) as Node3D
	if mr != null and tr != null:
		var y0 := mr.rotation.y
		var x0 := tr.rotation.x
		hv.update_from(heli, 1.0, 0.05, sim)
		check(mr.rotation.y > y0 and tr.rotation.x > x0, "prachand_heli spins main & tail rotors")
	hv.free()

	var jet := sim.spawn_unit("tejas_mk1a", 0, Vector2i(26, 22))
	jet.air_state = Entity.AirState.OUTBOUND
	var jv := EntityView.new()
	jv.setup(jet, null, "india")
	check(jv.model.find_child("LOD1", true, false) != null, "tejas_mk1a attaches LOD1")
	var wn := jv.model.find_child("Wheel_Nose", true, false) as Node3D
	check(wn != null and not wn.visible, "tejas_mk1a retracts Wheel_Nose in flight")
	jv.free()


func _check_built_unit(did: String, built: Node3D) -> void:
	if did == "wing_loong":
		check(built.find_child("PusherProp", true, false) != null, "wing_loong exposes PusherProp")
		check(built.find_child("LOD1", true, false) != null, "wing_loong attaches LOD1")
	elif did == "prachand_heli":
		check(
			(
				built.find_child("Main_Rotor", true, false) != null
				and built.find_child("Tail_Rotor", true, false) != null
			),
			"prachand_heli exposes Main_Rotor & Tail_Rotor"
		)
	elif did == "tejas_mk1a":
		for wn: String in ["Wheel_Nose", "Wheel_L", "Wheel_R"]:
			check(built.find_child(wn, true, false) != null, "tejas_mk1a exposes %s" % wn)
	else:
		var ok := (
			built.find_child("Hull", true, false) != null
			and built.find_child("Turret", true, false) != null
			and built.find_child("Gun", true, false) != null
			and built.find_child("Muzzle", true, false) != null
			and built.find_child("LOD1", true, false) != null
		)
		check(ok, "%s builds with Hull/Turret/Gun/Muzzle/LOD1" % did)
		if did == "pgz09":
			check(built.find_child("AaRadarBar", true, false) != null, "pgz09 exposes AaRadarBar")


func _check_k3a_proportions(manifest: Dictionary) -> void:
	# WHY: enforce published vehicle/gun/aircraft dimensions so barrels & spans stay authentic.
	var pcl_sz: Array = manifest.get("pcl181", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(pcl_sz[2]) >= 9.0 and float(pcl_sz[2]) <= 10.2,
		"pcl181 length %.2f m in [9.0, 10.2]" % float(pcl_sz[2])
	)
	var arj_sz: Array = manifest.get("arjun_mk1a", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(arj_sz[2]) >= 10.0 and float(arj_sz[2]) <= 11.2,
		"arjun_mk1a overall length %.2f m in [10.0, 11.2]" % float(arj_sz[2])
	)
	var k9_sz: Array = manifest.get("k9_vajra", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(k9_sz[2]) >= 11.5 and float(k9_sz[2]) <= 12.6,
		"k9_vajra overall length %.2f m in [11.5, 12.6]" % float(k9_sz[2])
	)
	var tej_sz: Array = manifest.get("tejas_mk1a", {}).get("size_m", [0.0, 0.0, 0.0])
	check(
		float(tej_sz[0]) >= 7.8 and float(tej_sz[0]) <= 8.6,
		"tejas_mk1a wingspan %.2f m in [7.8, 8.6]" % float(tej_sz[0])
	)
	check(
		float(tej_sz[2]) >= 12.8 and float(tej_sz[2]) <= 13.8,
		"tejas_mk1a length %.2f m in [12.8, 13.8]" % float(tej_sz[2])
	)


func _check_role_budget(
	manifest: Dictionary, role: String, need_prefab: bool, check_lod1_aabb: bool
) -> void:
	check(manifest.has(role), "%s present in manifest.json" % role)
	var entry: Dictionary = manifest.get(role, {})
	var hq_p := str(entry.get("path", ""))
	var l1_p := str(entry.get("lod1", ""))
	var sz: Array = entry.get("size_m", [1.0, 1.0, 1.0])
	var exp_v := Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
	check(ResourceLoader.exists(hq_p) and ResourceLoader.exists(l1_p), "%s GLBs exist" % role)
	if need_prefab:
		check(ResourceLoader.exists(str(entry.get("prefab", ""))), "%s prefab exists" % role)
	var hq_t := _inspect_glb(role, hq_p, exp_v, true)
	var l1_t := _inspect_glb(role + ":lod1", l1_p, exp_v, check_lod1_aabb)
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
		if role == "pgz09":
			check(
				inst.find_child("AaRadarBar", true, false) != null, "pgz09[%s] has AaRadarBar" % key
			)
		if key == "lod1":
			check(inst.find_child("ShadowProxy", true, false) != null, "%s ShadowProxy" % role)
		inst.free()


func _check_air_nodes(entry: Dictionary, role: String) -> void:
	var hq := (load(str(entry.get("path", ""))) as PackedScene).instantiate()
	if role == "wing_loong":
		check(hq.find_child("PusherProp", true, false) != null, "wing_loong HQ has PusherProp")
	elif role == "prachand_heli":
		check(
			(
				hq.find_child("Main_Rotor", true, false) != null
				and hq.find_child("Tail_Rotor", true, false) != null
			),
			"prachand_heli HQ has Main_Rotor & Tail_Rotor"
		)
	elif role == "tejas_mk1a":
		for wn: String in ["Wheel_Nose", "Wheel_L", "Wheel_R"]:
			check(hq.find_child(wn, true, false) != null, "tejas_mk1a HQ has %s" % wn)
	hq.free()
	var l1 := (load(str(entry.get("lod1", ""))) as PackedScene).instantiate()
	check(l1.find_child("ShadowProxy", true, false) != null, "%s LOD1 ShadowProxy" % role)
	l1.free()


func _inspect_glb(label: String, path: String, expected: Vector3, check_aabb: bool) -> int:
	var packed := load(path) as PackedScene
	check(packed != null, "%s failed to load: %s" % [label, path])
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
	check(has_box, "%s has no MeshInstance3D geometry" % label)
	if has_box and check_aabb:
		var drift := _max_drift(box.size, expected)
		check(
			drift <= MAX_SIZE_DRIFT,
			"%s size %s drifts %.1f%% from %s" % [label, box.size, drift * 100.0, expected]
		)
	return tris


func _max_drift(actual: Vector3, expected: Vector3) -> float:
	var best := 0.0
	for i: int in 3:
		var denom := maxf(absf(expected[i]), 0.05)
		best = maxf(best, absf(actual[i] - expected[i]) / denom)
	return best
