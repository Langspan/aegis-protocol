## Verifies kitbash K2A derived Europe & Turkey vehicles (borsuk, krab, ajax_ifv, as90,
## stormer_hvm, puma_ifv, tulpar_ifv, korkut_aa, firtina, hisar_o) meet LOD0/LOD1 budgets,
## size_m match, Hull/Turret/Gun/Muzzle (+ AaRadarBar) hierarchy, surface wiring, and mappings.
extends TestCase

const MAX_SIZE_DRIFT := 0.20
const MAX_LOD0_TRIS := 40000
const ROLES: Array[String] = [
	"borsuk",
	"krab",
	"ajax_ifv",
	"as90",
	"stormer_hvm",
	"puma_ifv",
	"tulpar_ifv",
	"korkut_aa",
	"firtina",
	"hisar_o",
]
const TRACKED: Array[String] = [
	"borsuk",
	"krab",
	"ajax_ifv",
	"as90",
	"stormer_hvm",
	"puma_ifv",
	"tulpar_ifv",
	"korkut_aa",
	"firtina",
]
const WHEELED: Array[String] = ["hisar_o"]


func test_kitbash_k2a_vehicles_meet_budgets_and_hierarchies() -> void:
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
			if role == "korkut_aa":
				check(
					inst.find_child("AaRadarBar", true, false) != null,
					"korkut_aa[%s] AaRadarBar" % key
				)
			check(key != "lod1" or inst.find_child("ShadowProxy", true, false) != null, "proxy")
			inst.free()
	for w_role: String in WHEELED:
		check(CombatSurface.WHEELED_ROLES.has(w_role), "%s registered as wheeled" % w_role)
	for t_role: String in TRACKED:
		check(not CombatSurface.WHEELED_ROLES.has(t_role), "%s stays tracked" % t_role)
	check(
		ModelRoles.BUILDING_COMPATIBLE_VEHICLE_ROLES.has("hisar_o"),
		"hisar_o building-compatible SAM TEL"
	)
	ModelLibrary.clear_cache()


## Verifies unit-to-role mappings, drive types, and live ModelLibrary.build() for all 10 K2A units.
func test_kitbash_k2a_unit_to_role_mappings() -> void:
	ModelLibrary.clear_cache()
	var pairs: Array = [
		["borsuk", "poland", false],
		["krab", "poland", false],
		["ajax_ifv", "uk", false],
		["as90", "uk", false],
		["stormer_hvm", "uk", false],
		["puma_ifv", "germany", false],
		["tulpar_ifv", "turkey", false],
		["korkut_aa", "turkey", false],
		["firtina", "turkey", false],
		["hisar_o", "turkey", true],
	]
	for item: Array in pairs:
		var uid := str(item[0])
		var fac := str(item[1])
		var want_wheeled := bool(item[2])
		var def := Rules.get_def(uid)
		check(def != null, "def '%s' exists" % uid)
		check_eq(
			ModelLibrary.role_for_def(uid, fac), uid, "%s (%s) dedicated derived role" % [uid, fac]
		)
		check_eq(
			CombatSurface.is_wheeled(def, fac),
			want_wheeled,
			"%s wheeled=%s" % [uid, str(want_wheeled)]
		)
		var built := ModelLibrary.build(def, fac)
		var ok := (
			built.find_child("Hull", true, false) != null
			and built.find_child("Turret", true, false) != null
			and built.find_child("Gun", true, false) != null
			and built.find_child("Muzzle", true, false) != null
			and built.find_child("LOD1", true, false) != null
		)
		check(ok, "%s builds with Hull/Turret/Gun/Muzzle/LOD1" % uid)
		if uid == "korkut_aa":
			check(
				built.find_child("AaRadarBar", true, false) != null,
				"korkut_aa builds spinning AaRadarBar"
			)
		built.free()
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
