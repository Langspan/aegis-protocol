## Phase A map readability, production-complete alerts, and FPS-invariant weapon trails tests.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func test_bridge_approaches_water_depth_and_airfield_pads() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start",
		"usa",
		0,
		4303,
		true,
		"auto",
		"temperate",
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var bridges := world.terrain.get_node_or_null("Bridges") as BridgeView
	check(bridges != null and bridges.get_child_count() == 2, "Crossroads has 2 bridges")
	if bridges != null and bridges.get_child_count() > 0:
		var b0 := bridges.get_child(0) as Node3D
		check(b0.get_node_or_null("Approach_North") != null, "Bridge has north road approach apron")
		check(b0.get_node_or_null("Approach_South") != null, "Bridge has south road approach apron")
		var d0 := b0.get_node_or_null("Deck_0") as Node3D
		check(
			d0 != null and d0.scale.x > 1.1,
			"Bridge visual deck widens by curb margin so rails clear walkable carriageway"
		)
	var app_w := BridgeView.approach_dirt_weight(game.sim.map, Vector2i(28, 25))
	check(app_w > 0.3, "Bridge approach dirt weight blends into terrain (%.2f)" % app_w)
	var deep_w := BridgeView.water_depth_and_bank(game.sim.map, Vector2i(22, 28))
	var bank_w := BridgeView.water_depth_and_bank(game.sim.map, Vector2i(22, 26))
	var dry_w := BridgeView.water_depth_and_bank(game.sim.map, Vector2i(12, 83))
	check(deep_w.x > 0.5, "River water cell encodes water depth (%.2f)" % deep_w.x)
	check(bank_w.x < deep_w.x, "River bank encodes shallower/edge cue than channel")
	check_eq(dry_w.x, 0.0, "Dry inland cell has zero water mask")

	main.call(
		"start", "usa", 0, 4304, true, "auto", "temperate", AiDifficulty.NORMAL, MapData.MAP_AIRBASE
	)
	await tree.process_frame
	var lm := world.terrain.get_node_or_null("Landmarks")
	check(lm != null and lm.get_node_or_null("WellServicePads") != null, "Airbase adds well pads")
	check(
		lm != null and lm.get_node_or_null("WellPadHazardTrim") != null,
		"Airbase adds well pad hazard trim"
	)

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func test_production_alert_names_unit_location_keeps_selection_and_cancel() -> void:
	ModelLibrary.clear_cache()
	UiTheme.clear_cache()
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.call(
		"start",
		"usa",
		0,
		4305,
		false,
		"auto",
		"temperate",
		AiDifficulty.NORMAL,
		MapData.MAP_CROSSROADS
	)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	var hud: Hud = main.get_node("UI/Hud")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var minimap := sidebar.find_children("*", "Minimap", true, false)[0] as Minimap
	cam.cancel_fly_in()
	game.paused = true
	var sim: Sim = game.sim
	_clear_sim(sim)
	sim.players[0].credits = 6000
	var b0 := Vector2i(14, 78)
	sim.spawn_building("construction_yard", 0, b0)
	sim.spawn_building("power_plant", 0, b0 + Vector2i(-4, 0))
	sim.spawn_building("power_plant", 0, b0 + Vector2i(-4, -4))
	sim.spawn_building("refinery", 0, b0 + Vector2i(4, 0))
	sim.spawn_building("barracks", 0, b0 + Vector2i(0, -4))
	sim.spawn_building("war_factory", 0, b0 + Vector2i(4, -5))
	sim.spawn_building("radar", 0, b0 + Vector2i(8, -3))
	var scout := sim.spawn_unit("abrams", 0, sim.pathing.nearest_walkable(Vector2i(28, 30)))
	SimEconomy.refresh_owned(sim)
	sim.fog.refresh(sim)

	var bridge_focus := WorldSpace.cell_center(Vector2i(28, 28))
	cam.focus(bridge_focus)
	pi.select([scout.id])
	await tree.process_frame
	var cam_before := cam.position
	var sel_before: Array[int] = pi.selected.duplicate()
	var pings_before := minimap.active_ping_count()

	var q_inf := Command.make(Command.Type.QUEUE, 0)
	q_inf.def_id = "rifleman"
	var q_veh := Command.make(Command.Type.QUEUE, 0)
	q_veh.def_id = "abrams"
	sim.issue(q_inf)
	sim.issue(q_veh)
	game.step_once()
	var p0 := sim.players[0]
	p0.progress[EntityDef.Category.INFANTRY] = Rules.get_def("rifleman").build_ticks * 100 - 1
	p0.progress[EntityDef.Category.VEHICLE] = Rules.get_def("abrams").build_ticks * 100 - 1
	game.step_once()

	var toasts := hud.active_toast_texts()
	var saw_rifle := false
	var saw_abrams := false
	for t: String in toasts:
		if t.contains("Rifle Squad") and t.contains("Barracks"):
			saw_rifle = true
		if t.contains("Abrams") and t.contains("War Factory"):
			saw_abrams = true
	check(saw_rifle, "Infantry alert names unit & Barracks (got %s)" % str(toasts))
	check(saw_abrams, "Vehicle alert names unit & War Factory (got %s)" % str(toasts))
	check_eq(pi.selected, sel_before, "Production completion must not change current selection")
	check(
		cam.position.distance_to(cam_before) < 0.01,
		"Production completion must not move player camera automatically"
	)
	check_eq(
		minimap.active_ping_count(),
		pings_before + 2,
		"Two simultaneous completions add two minimap cues"
	)

	check(hud.focus_last_production(), "Focus action moves camera to completed production")
	check(cam.position.distance_to(cam_before) > 10.0, "Focus action moved camera toward base")
	check_eq(pi.selected, sel_before, "Focus action preserves current unit selection")

	var toasts_pre_cancel := hud.active_toast_texts().size()
	var pings_pre_cancel := minimap.active_ping_count()
	var q_can := Command.make(Command.Type.QUEUE, 0)
	q_can.def_id = "scout_car"
	sim.issue(q_can)
	game.step_once()
	var c_cmd := Command.make(Command.Type.CANCEL, 0)
	c_cmd.def_id = "scout_car"
	sim.issue(c_cmd)
	for _k: int in 10:
		game.step_once()
	check_eq(
		hud.active_toast_texts().size(), toasts_pre_cancel, "Canceled job emits no ready toast"
	)
	check_eq(minimap.active_ping_count(), pings_pre_cancel, "Canceled job emits no minimap ping")

	main.queue_free()
	await tree.process_frame
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()


func test_weapon_trails_are_continuous_capped_separate_and_fps_invariant() -> void:
	var assets := VfxAssets.new()
	var low_fx := ProjectileFx.new()
	var high_fx := ProjectileFx.new()
	low_fx.setup(assets)
	high_fx.setup(assets)

	var starts: Array[Vector3] = [
		Vector3(0.0, 1.5, 0.0), Vector3(4.0, 1.5, 0.0), Vector3(8.0, 1.5, 0.0)
	]
	for i: int in 3:
		var s := starts[i]
		var e := s + Vector3(0.0, 0.0, -18.0)
		low_fx.spawn_shot(s, e, EntityDef.Warhead.MISSILE, 0.4, 0)
		high_fx.spawn_shot(s, e, EntityDef.Warhead.MISSILE, 0.4, 0)

	for _f: int in 6:
		low_fx.step_fx(0.06)
	for _f: int in 24:
		high_fx.step_fx(0.015)

	check_eq(low_fx.active_missile_trail_count(), 3, "Low FPS keeps 3 separate trails")
	check_eq(high_fx.active_missile_trail_count(), 3, "High FPS keeps 3 separate trails")
	var low_segs := low_fx.active_missile_trail_segments()
	var high_segs := high_fx.active_missile_trail_segments()
	check(low_segs >= 18, "Low FPS produces continuous multi-segment exhaust (got %d)" % low_segs)
	check(
		absi(low_segs - high_segs) <= maxi(Fx.div(high_segs, 4), 4),
		"Low FPS (%d) and high FPS (%d) salvos match trail continuity" % [low_segs, high_segs]
	)
	check(
		(
			high_fx.active_missile_trail_points()
			<= ProjectileFx.MISSILE_POOL * ProjectileFx.MISSILE_TRAIL_MAX_PTS
		),
		"Trail vertex count stays strictly within capped overdraw budget"
	)

	for _f: int in 40:
		low_fx.step_fx(0.06)
	check_eq(low_fx.active_missile_trail_count(), 0, "Exhaust trails age out and clear cleanly")

	low_fx.free()
	high_fx.free()


func _clear_sim(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		e.dead = true
	sim.step()
	for p: PlayerState in sim.players:
		p.defeated = false
	sim.winner = -1
