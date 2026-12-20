## Real input routed through the viewport, the way a player's mouse and trackpad reach the game.
## Guards the 2026-12-19 playtest: clicks selected nothing and trackpad pinch/scroll didn't zoom.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func _push_click(viewport: Viewport, pos: Vector2) -> void:
	for pressed: bool in [true, false]:
		var b := InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = pressed
		b.position = pos
		b.global_position = pos
		viewport.push_input(b)


## WHY: the camera may ease toward its zoom; the goal is what an input changes at once.
func _zoom_goal(cam: RtsCamera) -> float:
	var goal: Variant = cam.get("_target_zoom")
	return goal if goal is float else cam.zoom


func test_left_click_and_box_drag_select_units_through_the_viewport() -> void:
	# WHY: the headless window is 64x64, where the sidebar covers the whole map; use a real screen.
	var old_size := tree.root.size
	tree.root.size = Vector2i(1920, 1080)
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 5, 7, false)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	var player_input: PlayerInput = main.get_node("UI/PlayerInput")
	rts_cam.cancel_fly_in()
	var center := game.local_state().start_cell + Vector2i(3, 3)
	var tank := game.sim.spawn_unit("abrams", 0, center)
	game.step_once()
	rts_cam.focus(WorldSpace.cell_center(center))
	await tree.process_frame
	await tree.process_frame
	var viewport := tree.root.get_viewport()
	var tank_screen := rts_cam.camera.unproject_position(WorldSpace.cell_center(center))
	player_input.select([])
	_push_click(viewport, tank_screen)
	await tree.process_frame
	check(player_input.selected == [tank.id], "a left click on a tank selects it")

	player_input.select([])
	var from := tank_screen - Vector2(60.0, 60.0)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = from
	viewport.push_input(press)
	var move := InputEventMouseMotion.new()
	move.position = tank_screen + Vector2(60.0, 60.0)
	viewport.push_input(move)
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	release.position = move.position
	viewport.push_input(release)
	await tree.process_frame
	check(player_input.selected.has(tank.id), "a box drag around a tank selects it")
	main.queue_free()
	await tree.process_frame
	tree.root.size = old_size
	ModelLibrary.clear_cache()


func test_trackpad_pinch_and_two_finger_scroll_zoom_the_camera() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 5, 7, false)
	await tree.process_frame
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	rts_cam.cancel_fly_in()
	var viewport := tree.root.get_viewport()
	var before := _zoom_goal(rts_cam)
	var pinch_in := InputEventMagnifyGesture.new()
	pinch_in.factor = 1.3
	pinch_in.position = Vector2(400.0, 300.0)
	viewport.push_input(pinch_in)
	check(_zoom_goal(rts_cam) < before, "pinching out (spreading fingers) zooms in")
	var mid := _zoom_goal(rts_cam)
	var scroll := InputEventPanGesture.new()
	scroll.delta = Vector2(0.0, 4.0)
	scroll.position = Vector2(400.0, 300.0)
	viewport.push_input(scroll)
	check(_zoom_goal(rts_cam) > mid, "two-finger scroll down zooms out")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()
