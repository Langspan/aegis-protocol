## Verifies all 17 national infantry units map to distinct national uniform variants,
## load shared camo/zone ShaderMaterials on LOD0 & LOD1, keep 40 m team markings,
## bind all rigged soldier animations, and remain strictly view-only.
extends TestCase

const EXPECTED_UNIT_ROLES := {
	"basij_militia": ["iran", "soldier_basij", 6],
	"irgc_infantry": ["iran", "soldier_iran", 6],
	"toophan_team": ["iran", "soldier_iran", 3],
	"quds_commando": ["iran", "soldier_quds", 3],
	"grot_squad": ["poland", "soldier_poland", 6],
	"piorun_team": ["poland", "soldier_poland", 3],
	"stugna_team": ["ukraine", "soldier_ukraine", 3],
	"uk_rifles": ["uk", "soldier_uk", 6],
	"starstreak_team": ["uk", "soldier_uk", 3],
	"fr_rifles": ["france", "soldier_france", 6],
	"mmp_team": ["france", "soldier_france", 3],
	"de_rifles": ["germany", "soldier_germany", 6],
	"tr_rifles": ["turkey", "soldier_turkey", 6],
	"in_rifles": ["india", "soldier_india", 6],
	"kpa_infantry": ["north_korea", "soldier_dprk", 6],
	"bulsae_team": ["north_korea", "soldier_dprk", 3],
	"by_rifles": ["belarus", "soldier_belarus", 6],
}


func test_national_uniforms_map_load_and_bind_animations() -> void:
	ModelLibrary.clear_cache()
	var manifest := ModelLibrary.manifest()
	var sim := SimHelpers.new_match(7, [false, false])

	for def_id: String in EXPECTED_UNIT_ROLES:
		var spec: Array = EXPECTED_UNIT_ROLES[def_id]
		var nation := str(spec[0])
		var expected_role := str(spec[1])
		var expected_count := int(spec[2])

		var def := Rules.get_def(def_id)
		check(def != null, "def '%s' must exist in Rules" % def_id)
		if def == null:
			continue
		var role := ModelLibrary.role_for_def(def_id, nation)
		check_eq(role, expected_role, "'%s' (%s) maps to '%s'" % [def_id, nation, expected_role])
		check_eq(
			ModelRoles.role_class_of(role),
			"infantry",
			"role '%s' registered as infantry" % expected_role
		)
		check(manifest.has(role), "manifest.json contains role '%s'" % expected_role)

		var unit := sim.spawn_unit(def_id, 0, Vector2i(22, 22))
		var view := EntityView.new()
		view.setup(unit, null, nation)
		tree.root.add_child(view)

		var squad := view.squad_animator()
		check(squad != null, "'%s' has SquadAnimator" % def_id)
		if squad != null:
			check_eq(
				squad.total_soldiers(),
				expected_count,
				"'%s' spawns %d soldiers" % [def_id, expected_count]
			)
		var soldier0 := view.model.get_node_or_null("Soldier_0") as Node3D
		check(soldier0 != null, "'%s' builds Soldier_0" % def_id)
		if soldier0 != null:
			_check_soldier_materials(def_id, expected_role, soldier0)
			_check_soldier_animations(def_id, unit, view, soldier0, sim)
		var helmets := view.model.find_children("TeamHelmetCover", "MeshInstance3D", true, false)
		check_eq(
			helmets.size(),
			expected_count,
			"'%s' keeps 40 m TeamHelmetCover on all soldiers" % def_id
		)
		var weapons := view.model.find_children("WeaponAttachment", "BoneAttachment3D", true, false)
		check_eq(
			weapons.size(), expected_count, "'%s' keeps weapon attachment on all soldiers" % def_id
		)

		view.free()
	ModelLibrary.clear_cache()


func test_national_uniforms_textures_distinct_credited_and_shared() -> void:
	ModelLibrary.clear_cache()
	var credits := FileAccess.get_file_as_string("res://assets/CREDITS.txt")
	var roles := NationalUniforms.all_roles()
	check_eq(roles.size(), 12, "all 12 national soldier variants are configured")

	for ztex: String in [NationalUniforms.LOD0_ZONES_TEX, NationalUniforms.LOD1_ZONES_TEX]:
		var zpath := NationalUniforms.TEX_DIR + ztex
		check(ResourceLoader.exists(zpath), "zone mask exists: %s" % zpath)
		var loaded := load(zpath) as Texture2D
		check(
			loaded != null and loaded.get_image().has_mipmaps(),
			"zone mask loads with mipmaps: %s" % ztex
		)
		check(credits.contains(ztex), "CREDITS.txt lists %s" % ztex)

	var seen_camo: Dictionary[String, bool] = {}
	for role: String in roles:
		var spec := NationalUniforms.spec_for(role)
		var fname := str(spec.get("camo_tex", ""))
		check(fname != "" and not seen_camo.has(fname), "%s uses unique camo texture" % role)
		seen_camo[fname] = true
		var cpath := NationalUniforms.TEX_DIR + fname
		check(ResourceLoader.exists(cpath), "camo texture exists: %s" % cpath)
		var tex := load(cpath) as Texture2D
		check(
			tex != null and tex.get_width() == 512 and tex.get_image().has_mipmaps(),
			"camo texture %s is 512x512 with mipmaps" % fname
		)
		check(credits.contains(fname), "CREDITS.txt lists %s" % fname)

	# WHY: verify O(1) material and AnimationLibrary sharing across multiple national squads.
	var sim := SimHelpers.new_match(7, [false, false])
	var views: Array[EntityView] = []
	var lib_ids: Dictionary[int, bool] = {}
	var body_mat_ids: Dictionary[int, bool] = {}
	for i: int in 4:
		var u := sim.spawn_unit("de_rifles", 0, Vector2i(20 + i * 2, 20))
		var v := EntityView.new()
		v.setup(u, null, "germany")
		views.append(v)
		for n: Node in v.model.find_children("*", "AnimationPlayer", true, false):
			var lib := (n as AnimationPlayer).get_animation_library("")
			if lib != null:
				lib_ids[lib.get_instance_id()] = true
		for n: Node in v.model.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.name.ends_with("_Body"):
				var mat := mi.get_surface_override_material(0)
				if mat != null:
					body_mat_ids[mat.get_instance_id()] = true
	check_eq(lib_ids.size(), 1, "national squads share 1 AnimationLibrary")
	check_eq(body_mat_ids.size(), 1, "4 German squads share 1 cached gear ShaderMaterial")
	for v: EntityView in views:
		v.free()
	ModelLibrary.clear_cache()


func _check_soldier_materials(def_id: String, role: String, soldier0: Node3D) -> void:
	var body := _find_mesh_suffix(soldier0, "_Body")
	var lod1 := soldier0.find_child("LOD1", true, false) as MeshInstance3D
	check(body != null and lod1 != null, "'%s' has Body and LOD1 meshes" % def_id)
	if body != null:
		var bmat := body.get_surface_override_material(0) as ShaderMaterial
		check(bmat != null, "'%s' Body uses ShaderMaterial" % def_id)
		if bmat != null:
			check(
				float(bmat.get_shader_parameter("national_mix")) >= 0.99,
				"'%s' Body enables national_mix" % def_id
			)
			check(
				bmat.get_shader_parameter("camo_tex") is Texture2D,
				"'%s' Body binds camo_tex" % def_id
			)
			check(
				bmat.get_shader_parameter("zone_mask_tex") is Texture2D,
				"'%s' Body binds zone_mask_tex" % def_id
			)
	if lod1 != null:
		var lmat := lod1.get_surface_override_material(0) as ShaderMaterial
		check(lmat != null, "'%s' LOD1 uses national ShaderMaterial" % def_id)
		if lmat != null:
			check(
				float(lmat.get_shader_parameter("national_mix")) >= 0.99,
				"'%s' LOD1 enables national_mix for 40 m readability" % def_id
			)
			check(
				float(lmat.get_shader_parameter("preserve_skin")) >= 0.99,
				"'%s' LOD1 preserves face skin" % def_id
			)
	var hg_style := str(NationalUniforms.spec_for(role).get("headgear", ""))
	if hg_style != "":
		var hg := soldier0.find_child("NationalHeadgear", true, false) as Node3D
		check(hg != null, "'%s' attaches '%s' close-up headgear to Head bone" % [def_id, hg_style])


func _check_soldier_animations(
	def_id: String, unit: Entity, view: EntityView, soldier0: Node3D, sim: Sim
) -> void:
	var ap := soldier0.find_child("AnimationPlayer", true, false) as AnimationPlayer
	check(ap != null, "'%s' Soldier_0 has AnimationPlayer" % def_id)
	if ap == null:
		return
	check(ap.current_animation.to_lower().contains("idle"), "'%s' starts in Idle anim" % def_id)
	unit.prev_pos = unit.pos - Vector2i(120, 0)
	view.update_from(unit, 0.0, 0.05, sim)
	check(ap.current_animation.to_lower().contains("run"), "'%s' binds Run anim on move" % def_id)
	unit.prev_pos = unit.pos
	unit.engaged = true
	view.on_shot(WorldSpace.to_world(unit.pos), WorldSpace.to_world(unit.pos + Vector2i(1500, 0)))
	view.update_from(unit, 0.0, 0.05, sim)
	check(
		ap.current_animation.to_lower().contains("shoot"), "'%s' binds Shoot anim on fire" % def_id
	)


func _find_mesh_suffix(root_node: Node, suffix: String) -> MeshInstance3D:
	for n: Node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi != null and mi.name.ends_with(suffix):
			return mi
	return null
