## Verifies vehicle turret/gun aiming & recoil, animated 6/3-soldier infantry squads,
## weapon bone attachments, per-HP soldier casualties, and 200-soldier resource sharing.
extends TestCase

const TURRET_VEHICLES: Array[String] = [
	"abrams",
	"t90m",
	"ifv",
	"pantsir",
	"mshorad",
	"howitzer",
	"rocket_artillery",
	"scout_car",
]


func test_vehicle_turrets_split_aim_toward_target_and_recoil_on_shot() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	for id: String in TURRET_VEHICLES:
		var unit := sim.spawn_unit(id, 0, Vector2i(20, 20))
		var view := EntityView.new()
		view.setup(unit)
		var turret_anim := view.turret_animator()
		check(turret_anim != null and turret_anim.has_turret(), "%s should have Turret node" % id)
		var turret := turret_anim.primary_turret() if turret_anim != null else null
		var gun := turret_anim.primary_gun() if turret_anim != null else null
		check(turret != null, "%s should expose primary Turret Node3D" % id)
		check(gun != null, "%s should expose primary Gun child Node3D" % id)
		view.free()

	var tank := sim.spawn_unit("abrams", 0, Vector2i(24, 24))
	tank.facing = Vector2i(0, -1000)
	var target := sim.spawn_unit("t90m", 1, Vector2i(28, 24))
	tank.target_id = target.id
	var view := EntityView.new()
	view.setup(tank)
	tree.root.add_child(view)
	var hull_yaw_before := view.rotation.y
	var turret := view.turret_animator().primary_turret()
	var gun := view.turret_animator().primary_gun()
	var gun_rest := gun.position
	for i: int in 40:
		view.update_from(tank, 0.0, 0.05, sim)
	check(
		absf(angle_difference(hull_yaw_before, view.rotation.y)) < 0.01,
		"stationary tank hull should keep its own facing while turret turns"
	)
	var expected_yaw := angle_difference(view.rotation.y, WorldSpace.yaw_for(target.pos - tank.pos))
	check(
		absf(angle_difference(turret.rotation.y, expected_yaw)) < 0.08,
		(
			"tank turret should aim toward target (got %.2f, expected %.2f)"
			% [turret.rotation.y, expected_yaw]
		)
	)
	view.on_shot(WorldSpace.to_world(tank.pos), WorldSpace.to_world(target.pos), 0)
	check(
		gun.position.distance_to(gun_rest) > 0.1,
		"gun barrel should recoil immediately on primary weapon shot"
	)
	for i: int in 25:
		view.update_from(tank, 0.0, 0.05, sim)
	check(
		gun.position.distance_to(gun_rest) < 0.02,
		"gun barrel should recover back to rest position after recoil"
	)
	view.free()
	ModelLibrary.clear_cache()


func test_infantry_squad_shows_soldiers_for_hp_with_weapons_and_animations() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	var rifles := sim.spawn_unit("rifleman", 0, Vector2i(22, 22))
	var view := EntityView.new()
	view.setup(rifles)
	tree.root.add_child(view)
	var squad := view.squad_animator()
	check(squad != null, "rifleman should have SquadAnimator")
	check(
		squad.total_soldiers() == 6,
		"rifle squad should have 6 soldiers, got %d" % squad.total_soldiers()
	)
	check(squad.alive_soldier_count() == 6, "full-HP rifle squad should have 6 alive soldiers")
	var attachments := view.model.find_children("WeaponAttachment", "BoneAttachment3D", true, false)
	check(attachments.size() == 6, "all 6 riflemen should attach weapon props to right hand bone")
	var first_ap := view.model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	check(first_ap != null, "rifleman should have AnimationPlayer")
	check(
		first_ap != null and first_ap.current_animation.to_lower().contains("idle"),
		"idle rifle squad should play Idle_Gun animation"
	)

	rifles.prev_pos = rifles.pos - Vector2i(100, 0)
	view.update_from(rifles, 0.0, 0.05, sim)
	check(
		first_ap != null and first_ap.current_animation.to_lower().contains("run"),
		"moving rifle squad should play Run animation"
	)

	rifles.prev_pos = rifles.pos
	rifles.engaged = true
	view.on_shot(
		WorldSpace.to_world(rifles.pos), WorldSpace.to_world(rifles.pos + Vector2i(2000, 0))
	)
	view.update_from(rifles, 0.0, 0.05, sim)
	check(
		first_ap != null and first_ap.current_animation.to_lower().contains("shoot"),
		"firing rifle squad should play shooting animation"
	)

	var max_hp := rifles.def.max_hp
	var expected_by_hp := [
		[max_hp, 6],
		[41, 5],
		[33, 4],
		[25, 3],
		[16, 2],
		[8, 1],
		[0, 0],
	]
	for pair: Array in expected_by_hp:
		rifles.hp = int(pair[0])
		view.update_from(rifles, 0.0, 0.05, sim)
		check(
			squad.alive_soldier_count() == int(pair[1]),
			(
				"at HP %d/%d expected %d alive soldiers, got %d"
				% [rifles.hp, max_hp, int(pair[1]), squad.alive_soldier_count()]
			)
		)
	for i: int in 60:
		view.update_from(rifles, 0.0, 0.05, sim)
	check(
		squad.visible_soldier_count() == 0,
		"fallen soldiers should hide after death animation completes"
	)
	view.free()

	for team_id: String in ["rocket_soldier", "aa_soldier", "sniper"]:
		var team := sim.spawn_unit(team_id, 0, Vector2i(24, 22))
		var tv := EntityView.new()
		tv.setup(team)
		var ts := tv.squad_animator()
		check(
			ts != null and ts.total_soldiers() == 3,
			"%s should spawn 3 soldiers in team formation" % team_id
		)
		team.hp = Fx.div(team.def.max_hp, 3)
		tv.update_from(team, 0.0, 0.05, sim)
		check(ts.alive_soldier_count() == 1, "%s at 1/3 HP should show 1 alive soldier" % team_id)
		tv.free()
	ModelLibrary.clear_cache()


func test_two_hundred_soldiers_share_animation_library_and_materials() -> void:
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	var views: Array[EntityView] = []
	var entities: Array[Entity] = []
	var lib_ids: Dictionary[int, bool] = {}
	var mat_ids: Dictionary[int, bool] = {}
	var total_soldiers := 0
	for i: int in 34:
		var e := sim.spawn_unit("rifleman", 0, Vector2i(16 + (i % 12), 16 + Fx.div(i, 12)))
		var v := EntityView.new()
		v.setup(e)
		views.append(v)
		entities.append(e)
		total_soldiers += v.squad_animator().total_soldiers()
		for node: Node in v.model.find_children("*", "AnimationPlayer", true, false):
			var ap := node as AnimationPlayer
			var lib := ap.get_animation_library("")
			if lib != null:
				lib_ids[lib.get_instance_id()] = true
		for node: Node in v.model.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if mi.mesh != null and mi.mesh.get_surface_count() > 0:
				var mat := mi.get_active_material(0)
				if mat != null:
					mat_ids[mat.get_instance_id()] = true
	check(total_soldiers >= 200, "should test >= 200 soldiers, got %d" % total_soldiers)
	check(
		lib_ids.size() == 1,
		"all 200+ riflemen should share 1 AnimationLibrary, got %d" % lib_ids.size()
	)
	# WHY: 10 O(1) shared materials (SSS skin, eye, brow, gear, LOD1, rifle, team), 0 duplicates.
	check(
		mat_ids.size() <= 12,
		(
			"200+ riflemen should share base materials (no per-soldier duplicates), got %d"
			% mat_ids.size()
		)
	)
	var start_ms := Time.get_ticks_msec()
	for frame: int in 20:
		for i: int in views.size():
			views[i].update_from(entities[i], 0.0, 0.016, sim)
	var elapsed_ms := Time.get_ticks_msec() - start_ms
	check(
		elapsed_ms < 2000,
		"20 frames of 204 soldiers should update quickly (< 2000 ms), took %d ms" % elapsed_ms
	)
	for v: EntityView in views:
		v.free()
	ModelLibrary.clear_cache()
