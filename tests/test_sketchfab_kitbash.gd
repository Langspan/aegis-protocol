## Verifies Sketchfab kitbashed US/Russia infantry (budget, LOD1, rig, animations, faction swap)
## and upgraded Abrams/T-90M 120mm tank guns (hierarchy, tris, VehicleMaterials shader pipeline).
extends TestCase

# WHY: GAME_BIBLE.md soldier LOD0 budget (<= 25k total including 6-10k anatomical hero head).
const MAX_SOLDIER_LOD0_TRIS := 25000
const MAX_SOLDIER_LOD1_TRIS := 6000
const REQUIRED_ANIMS: Array[String] = [
	"Idle_Gun",
	"Idle_Gun_Pointing",
	"Idle_Gun_Shoot",
	"Run",
	"Walk",
	"Death",
]


func test_kitbashed_soldiers_meet_budget_have_lod1_and_two_handed_animations() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	for role: String in ["soldier_us", "soldier_ru"]:
		check(manifest.has(role), "manifest.json should include %s" % role)
		var entry: Dictionary = manifest.get(role, {})
		var hq_path := str(entry.get("path", ""))
		var lod1_path := str(entry.get("lod1", ""))
		check(ResourceLoader.exists(hq_path), "%s HQ GLB should exist: %s" % [role, hq_path])
		check(ResourceLoader.exists(lod1_path), "%s LOD1 GLB should exist: %s" % [role, lod1_path])
		var hq := _inspect_soldier(hq_path)
		var lod1 := _inspect_soldier(lod1_path)
		var hq_tris := int(hq["tris"])
		var lod1_tris := int(lod1["tris"])
		check(
			hq_tris > 4000 and hq_tris <= MAX_SOLDIER_LOD0_TRIS,
			"%s LOD0 tris %d should be in (4000, %d]" % [role, hq_tris, MAX_SOLDIER_LOD0_TRIS]
		)
		check(
			lod1_tris > 1000 and lod1_tris <= MAX_SOLDIER_LOD1_TRIS,
			"%s LOD1 tris %d should be in (1000, %d]" % [role, lod1_tris, MAX_SOLDIER_LOD1_TRIS]
		)
		check(
			int(hq["bones"]) == 24,
			"%s should preserve 24-bone Grab3D rig, got %d" % [role, int(hq["bones"])]
		)
		check(
			bool(hq["has_hands"]), "%s skeleton should expose RightHand and LeftHand bones" % role
		)
		var anims: PackedStringArray = hq["anims"]
		for req: String in REQUIRED_ANIMS:
			check(
				anims.has(req),
				"%s should include animation '%s' (got %s)" % [role, req, str(anims)]
			)

	var sim := SimHelpers.new_match(7, [false, false])
	var us_sq := sim.spawn_unit("rifleman", 0, Vector2i(20, 20))
	var ru_sq := sim.spawn_unit("rifleman", 1, Vector2i(24, 20))
	var us_view := EntityView.new()
	us_view.setup(us_sq, null, "usa")
	var ru_view := EntityView.new()
	ru_view.setup(ru_sq, null, "russia")

	var us_meshes := us_view.model.find_children("*", "MeshInstance3D", true, false)
	var ru_meshes := ru_view.model.find_children("*", "MeshInstance3D", true, false)
	var us_mat: Material = (us_meshes[0] as MeshInstance3D).get_active_material(0)
	var ru_mat: Material = (ru_meshes[0] as MeshInstance3D).get_active_material(0)
	check(
		us_mat != null and ru_mat != null and us_mat != ru_mat,
		"US and Russia infantry squads should use distinct faction materials"
	)
	var us_lod1s := us_view.model.find_children("LOD1", "MeshInstance3D", true, false)
	var ru_lod1s := ru_view.model.find_children("LOD1", "MeshInstance3D", true, false)
	check(us_lod1s.size() == 6, "US rifle squad should attach 6 shared-skeleton LOD1 meshes")
	check(ru_lod1s.size() == 6, "RU rifle squad should attach 6 shared-skeleton LOD1 meshes")
	var us_aps := us_view.model.find_children("*", "AnimationPlayer", true, false)
	check(us_aps.size() == 6, "US rifle squad should keep 1 AnimationPlayer per soldier")

	us_view.free()
	ru_view.free()
	ModelLibrary.clear_cache()


func test_abrams_and_t90m_have_kitbashed_guns_hierarchy_and_vehicle_pbr() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	var pairs := [["abrams", "tank_urban"], ["t90m", "tank_heavy"]]
	for pair: Array in pairs:
		var def_id := str(pair[0])
		var role := str(pair[1])
		var entry: Dictionary = manifest.get(role, {})
		var hq_info := _inspect_tank(str(entry.get("path", "")))
		var lod1_info := _inspect_tank(str(entry.get("lod1", "")))
		check(bool(hq_info["valid_hierarchy"]), "%s HQ must keep Hull/Turret/Gun/Muzzle" % role)
		check(bool(lod1_info["valid_hierarchy"]), "%s LOD1 must keep Hull/Turret/Gun/Muzzle" % role)
		var hq_gun_tris := int(hq_info["gun_tris"])
		var lod_gun_tris := int(lod1_info["gun_tris"])
		check(
			hq_gun_tris >= 1800,
			(
				"%s HQ Gun should be the upgraded detailed 120mm barrel (>=1800 tris, got %d)"
				% [role, hq_gun_tris]
			)
		)
		check(
			lod_gun_tris > 300 and lod_gun_tris < hq_gun_tris,
			(
				"%s LOD1 Gun tris (%d) should be decimated below HQ (%d)"
				% [role, lod_gun_tris, hq_gun_tris]
			)
		)

		var built := ModelLibrary.build(Rules.get_def(def_id))
		var gun_nodes := built.find_children("Gun", "MeshInstance3D", true, false)
		check(gun_nodes.size() >= 2, "%s should build LOD0 and LOD1 Gun meshes" % def_id)
		var shader_ok := 0
		for g: Node in gun_nodes:
			var mi := g as MeshInstance3D
			if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				var mat := mi.get_surface_override_material(0) as ShaderMaterial
				if mat != null and mat.shader != null:
					shader_ok += 1
		check(
			shader_ok >= 2,
			"%s Gun LOD0 and LOD1 should use VehicleMaterials vehicle_pbr shader" % def_id
		)
		built.free()
	ModelLibrary.clear_cache()


func _inspect_soldier(path: String) -> Dictionary:
	var packed := load(path) as PackedScene
	if packed == null:
		return {"tris": 0, "bones": 0, "has_hands": false, "anims": PackedStringArray()}
	var inst := packed.instantiate()
	var tris := 0
	for n: Node in inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi != null:
			tris += _mesh_tris(mi.mesh)
	var skels := inst.find_children("*", "Skeleton3D", true, false)
	var bones := 0
	var has_hands := false
	if not skels.is_empty():
		var sk := skels[0] as Skeleton3D
		bones = sk.get_bone_count()
		has_hands = sk.find_bone("RightHand") >= 0 and sk.find_bone("LeftHand") >= 0
	var ap := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var anims := ap.get_animation_list() if ap != null else PackedStringArray()
	inst.free()
	return {"tris": tris, "bones": bones, "has_hands": has_hands, "anims": anims}


func _inspect_tank(path: String) -> Dictionary:
	var packed := load(path) as PackedScene
	if packed == null:
		return {"valid_hierarchy": false, "gun_tris": 0}
	var inst := packed.instantiate()
	var hull := inst.find_child("Hull", true, false) as MeshInstance3D
	var turret := inst.find_child("Turret", true, false) as MeshInstance3D
	var gun := turret.get_node_or_null("Gun") as MeshInstance3D if turret != null else null
	var muzzle := gun.get_node_or_null("Muzzle") as Node3D if gun != null else null
	var valid := hull != null and turret != null and gun != null and muzzle != null
	var gun_tris := _mesh_tris(gun.mesh) if gun != null else 0
	inst.free()
	return {"valid_hierarchy": valid, "gun_tris": gun_tris}


func _mesh_tris(mesh: Mesh) -> int:
	var am := mesh as ArrayMesh
	if am == null:
		return 0
	var total := 0
	for s: int in am.get_surface_count():
		var il := am.surface_get_array_index_len(s)
		var cnt := il if il > 0 else am.surface_get_array_len(s)
		total += int(floor(float(cnt) / 3.0))
	return total
