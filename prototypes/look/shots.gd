## Saves a screenshot of each look variant.
## Usage: godot --path . -s res://prototypes/look/shots.gd -- <out_dir> [width] [height]
extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var width := int(args[1]) if args.size() > 1 else 1920
	var height := int(args[2]) if args.size() > 2 else 1080
	root.size = Vector2i(width, height)
	for v: String in ["a", "b", "c"]:
		var scene: Node3D = (
			(load("res://prototypes/look/look_%s.tscn" % v) as PackedScene).instantiate()
		)
		root.add_child(scene)
		for view: String in ["rts", "cinematic"]:
			scene.call("set_view", view == "cinematic")
			for i in 90:
				await process_frame
			await RenderingServer.frame_post_draw
			var name := "look_%s_%s.png" % [v, view]
			root.get_texture().get_image().save_png(out_dir.path_join(name))
		scene.queue_free()
		await process_frame
	quit()
