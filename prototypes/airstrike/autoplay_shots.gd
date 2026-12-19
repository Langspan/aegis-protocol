## Plays an air-strike prototype by itself (clicks for you) and saves screenshots.
## Usage: godot --path . -s res://prototypes/airstrike/autoplay_shots.gd --
##     <a|b|c> <out_dir> [stealth 1|0]
extends SceneTree

const FRAMES := 60 * 14
const SHOT_EVERY := 60 * 2

var _scene: AirSandbox


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var variant := args[0] if args.size() > 0 else "a"
	var out_dir := args[1] if args.size() > 1 else OS.get_user_data_dir()
	root.size = Vector2i(1920, 1080)
	var packed: PackedScene = load("res://prototypes/airstrike/airstrike_%s.tscn" % variant)
	_scene = packed.instantiate()
	root.add_child(_scene)
	await process_frame
	_scene.stealth = args.size() < 3 or args[2] == "1"
	_scene.rts_camera.focus(Vector3(55, 0, 55))
	_scene.rts_camera.zoom = 70.0
	_scene.rts_camera.call("_apply_zoom")
	await process_frame
	_order(variant)
	for f in FRAMES:
		await process_frame
		if variant == "c" and f == 120:
			_click(MOUSE_BUTTON_RIGHT, Vector3(78, 0, 40))
			_click(MOUSE_BUTTON_RIGHT, Vector3(92, 0, 22))
		if f % SHOT_EVERY == SHOT_EVERY - 1:
			await RenderingServer.frame_post_draw
			var path := out_dir.path_join("%s_%02d.png" % [variant, Fx.div(f, SHOT_EVERY)])
			root.get_texture().get_image().save_png(path)
	print(_scene.log_label.text)
	quit()


func _order(variant: String) -> void:
	var sam := Vector3(78, 0, 40)
	match variant:
		"a":
			_scene.call("_unhandled_input", _press(MOUSE_BUTTON_RIGHT, sam))
		"b", "c":
			(_scene.get("_button") as Button).pressed.emit()
			_click(MOUSE_BUTTON_LEFT, sam)


func _click(button: MouseButton, world: Vector3) -> void:
	_scene.call("_unhandled_input", _press(button, world))


func _press(button: MouseButton, world: Vector3) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	ev.position = _scene.rts_camera.camera.unproject_position(world)
	return ev
