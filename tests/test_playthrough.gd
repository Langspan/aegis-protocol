## Headless end-to-end real-input playthrough test plus real-input regression guards.
## Runs the exact same BotRunner as tools/playthrough_bot.gd via Viewport.push_input.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"
const PlaythroughBot := preload("res://tools/playthrough_bot.gd")
const PlaythroughInput := preload("res://tools/playthrough_input.gd")


func test_full_human_playthrough_via_real_input() -> void:
	var runner := PlaythroughBot.BotRunner.new(tree, "", true)
	var result := await runner.run_all()
	var steps: Array = result["steps"]
	check_eq(steps.size(), 10, "playthrough bot must execute all 10 steps")
	for s_v: Variant in steps:
		var s := s_v as Dictionary
		check(
			bool(s["ok"]),
			"Step %d (%s) failed: %s" % [int(s["num"]), str(s["title"]), str(s["detail"])]
		)
	var errs: Array = result["errors"]
	var first_err := str(errs[0]) if not errs.is_empty() else ""
	check(errs.is_empty(), "playthrough logged %d error(s): %s" % [errs.size(), first_err])


func test_queuing_unit_keeps_tile_stable_for_second_click_and_edge_pan_tracks_motion() -> void:
	var old_size := tree.root.size
	tree.root.size = Vector2i(1920, 1080)
	var io := PlaythroughInput.new(tree, "", true)
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await io.frames(4)
	var hud: Hud = main.get_node("UI/Hud")
	var start_menu: StartMenu = main.get_node("UI/StartMenu")
	check(not hud.visible, "in-game HUD controls strip must stay hidden on StartMenu")

	var start_btn: Button = null
	for n: Node in start_menu.find_children("*", "Button", true, false):
		if (n as Button).text == "Start skirmish":
			start_btn = n as Button
			break
	check(start_btn != null, "StartMenu must have a Start skirmish button")
	if start_btn != null:
		await io.push_click(start_btn.get_global_rect().get_center())
	check(hud.visible, "HUD must become visible after clicking Start skirmish")

	var cam: RtsCamera = main.get_node("RtsCamera")
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	io.bind(game, world, cam)
	var pos_after_start := cam.position
	await io.frames(8)
	check(
		cam.position.distance_to(pos_after_start) < 0.05,
		"camera must not edge-drift before any mouse motion arrives"
	)

	await io.push_motion(Vector2(3.0, 540.0))
	await io.frames(8)
	check(
		cam.position.x < pos_after_start.x - 0.5,
		"pushing mouse motion near the left edge must pan the camera left"
	)
	await io.push_motion(Vector2(600.0, 540.0))

	var base := game.local_state().start_cell
	game.sim.spawn_building("construction_yard", 0, base)
	game.sim.spawn_building("power_plant", 0, base + Vector2i(4, 0))
	game.sim.spawn_building("barracks", 0, base + Vector2i(0, 4))
	SimEconomy.refresh_owned(game.sim)
	await io.wait_sidebar_refresh()

	await io.push_click(sidebar.tab_button(2).get_global_rect().get_center())
	await io.wait_sidebar_refresh()
	var rifle_tile: ProductionButton = sidebar.production_buttons()["rifleman"]
	var click_pt := rifle_tile.get_global_rect().get_center()
	var y_before := rifle_tile.get_global_rect().position.y
	await io.push_click(click_pt)
	await io.wait_ticks(2)
	await io.wait_sidebar_refresh()
	check(sidebar.is_queue_strip_visible(), "queue strip must show while training")
	var y_after := rifle_tile.get_global_rect().position.y
	check(
		absf(y_after - y_before) < 1.0,
		"queuing must not shift build tiles vertically (%.1f -> %.1f)" % [y_before, y_after]
	)
	await io.push_click(click_pt)
	await io.wait_ticks(2)
	check_eq(
		game.local_state().queue(EntityDef.Category.INFANTRY).size(),
		2,
		"second real click at the same screen position must queue a second Rifle Squad"
	)

	var p_in: PlayerInput = main.get_node("UI/PlayerInput")
	var map := game.sim.map
	var fog_well := Vector2i(-1, -1)
	for wy: int in map.height:
		for wx: int in map.width:
			var wc := Vector2i(wx, wy)
			if map.oil_at(wc) > 0 and not game.sim.fog.is_explored(0, wc):
				fog_well = wc
				break
		if fog_well != Vector2i(-1, -1):
			break
	check(fog_well != Vector2i(-1, -1), "map must have an unexplored oil well for fog ghost check")
	if fog_well != Vector2i(-1, -1):
		var ref_def := Rules.get_def("refinery")
		var near_fog := fog_well + Vector2i(2, 0)
		var sim_ok := game.sim.pathing.can_place(
			ref_def, near_fog, game.sim.buildings_of(0), game.sim.fog, 0
		)
		check(not sim_ok, "sim must reject forward refinery next to unexplored oil")
		game.local_state().ready_structure = "refinery"
		p_in.begin_placement("refinery")
		cam.focus(WorldSpace.cell_center(near_fog))
		await io.frames(2)
		var half := (
			Vector3(ref_def.footprint.x, 0.0, ref_def.footprint.y) * WorldSpace.CELL_SIZE * 0.5
		)
		await io.push_motion(
			io.screen_of(Vector3(near_fog.x, 0.0, near_fog.y) * WorldSpace.CELL_SIZE + half)
		)
		var ghost: MeshInstance3D = world.get("_ghost")
		var ghost_bad: Material = world.get("_ghost_bad")
		check(
			ghost.visible and ghost.material_override == ghost_bad,
			"placement ghost must show invalid over unexplored oil well"
		)

	main.queue_free()
	await io.frames(2)
	tree.root.size = old_size
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()
