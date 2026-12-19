## Renders the real game and saves screenshots, for checking looks without playing.
## Usage: godot --path . -s res://tools/screenshot.gd -- <out_dir> [ticks] [seed]
## Plays AI vs AI for `ticks`, then shoots the player 0 base, player 1 base and the menu.
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var ticks := int(args[1]) if args.size() > 1 else 1800
	var map_seed := int(args[2]) if args.size() > 2 else 7
	root.size = Vector2i(1600, 900)
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(5)
	await _shot(out_dir.path_join("menu.png"))
	main.start("usa", 7, map_seed, true)
	var game: Game = main.get_node("Game")
	game.paused = true
	for i in ticks:
		game.step_once()
	var cam: RtsCamera = main.get_node("RtsCamera")
	for p in game.sim.players:
		cam.focus(WorldSpace.cell_center(p.start_cell) + Vector3(4, 0, -4))
		await _frames(10)
		await _shot(out_dir.path_join("base_%d.png" % p.id))
	cam.zoom = 70.0
	cam.focus(Vector3(64, 0, 64))
	cam.call("_apply_zoom")
	await _frames(10)
	await _shot(out_dir.path_join("overview.png"))
	print(
		"tick %d entities %d winner %d" % [game.sim.tick, game.sim.entities.size(), game.sim.winner]
	)
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved " + path)
