## Captures 80 m overview (and 40 m tactical detail) screenshots of Random, Crossroads,
## and Ridge Line maps plus the StartMenu map picker.
## Usage: godot --path . -s res://tools/map_shots.gd -- <out_dir> [ticks] [seed]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const MAPS: Array[String] = [
	MapData.MAP_RANDOM,
	MapData.MAP_CROSSROADS,
	MapData.MAP_RIDGE_LINE,
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var ticks := int(args[1]) if args.size() > 1 else 2400
	var map_seed := int(args[2]) if args.size() > 2 else 7
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(6)
	var menu: StartMenu = main.get_node("UI/StartMenu")
	menu.select_map(MapData.MAP_CROSSROADS)
	await _frames(4)
	await _shot(out_dir.path_join("start_menu_maps.png"))

	var game: Game = main.get_node("Game")
	var cam: RtsCamera = main.get_node("RtsCamera")
	for map_id: String in MAPS:
		main.call("start", "usa", 5, map_seed, true, "auto", "desert", AiDifficulty.NORMAL, map_id)
		game.paused = true
		for i: int in ticks:
			game.step_once()
		var map := game.sim.map
		var mid := Vector3(
			float(map.width) * WorldSpace.CELL_SIZE * 0.5,
			0.0,
			float(map.height) * WorldSpace.CELL_SIZE * 0.5
		)
		cam.zoom = RtsCamera.MAX_ZOOM
		cam.focus(mid)
		cam.call("_apply_zoom")
		await _frames(10)
		await _shot(out_dir.path_join("%s_overview_80m.png" % map_id))
		if map_id == MapData.MAP_CROSSROADS:
			cam.zoom = RtsCamera.DEFAULT_ZOOM
			cam.focus(WorldSpace.cell_center(Vector2i(28, 28)))
			cam.call("_apply_zoom")
			await _frames(10)
			await _shot(out_dir.path_join("crossroads_bridge_40m.png"))
		elif map_id == MapData.MAP_RIDGE_LINE:
			cam.zoom = RtsCamera.DEFAULT_ZOOM
			cam.focus(WorldSpace.cell_center(Vector2i(42, 52)))
			cam.call("_apply_zoom")
			await _frames(10)
			await _shot(out_dir.path_join("ridge_line_pass_40m.png"))
		print(
			(
				"%s: tick=%d entities=%d winner=%d"
				% [map_id, game.sim.tick, game.sim.entities.size(), game.sim.winner]
			)
		)
	main.queue_free()
	await _frames(2)
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()
	quit()


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved " + path)
