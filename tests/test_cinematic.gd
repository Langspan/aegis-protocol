## Smoke tests for match-start MCV fly-in and the C-key cinematic follow camera.
extends TestCase

const MAIN_SCENE := "res://scenes/main.tscn"


func test_fly_in_off_in_headless_and_runs_cleanly_when_started() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 5, 7, false)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	check(not rts_cam.is_flying_in(), "fly-in stays off automatically in headless tests")
	var start_pos := WorldSpace.cell_center(game.local_state().start_cell)
	var focus_pos := start_pos + Vector3(4.0, 0.0, -4.0)
	rts_cam.start_fly_in(start_pos, focus_pos, 3.5)
	check(rts_cam.is_flying_in(), "fly-in activates when started")
	check(
		rts_cam.camera.global_position.distance_to(start_pos) < 20.0,
		"fly-in camera starts near the player MCV"
	)
	await tree.process_frame
	await tree.process_frame
	var skip := InputEventKey.new()
	skip.keycode = KEY_SPACE
	skip.pressed = true
	rts_cam._input(skip)
	check(not rts_cam.is_flying_in(), "any key skips fly-in cleanly")
	check(is_equal_approx(rts_cam.camera.fov, RtsCamera.RTS_FOV), "RTS FOV restored on skip")
	rts_cam.start_fly_in(start_pos, focus_pos, 0.1)
	# WHY: headless frames can be far shorter than 1/60 s; wait on time, not a frame count.
	var waited_ms := 0
	var started := Time.get_ticks_msec()
	while rts_cam.is_flying_in() and waited_ms < 2000:
		await tree.process_frame
		waited_ms = Time.get_ticks_msec() - started
	check(not rts_cam.is_flying_in(), "fly-in finishes cleanly on its own")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()


func test_cinematic_camera_toggle_follows_selection_with_dof() -> void:
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	tree.root.add_child(main)
	await tree.process_frame
	main.start("usa", 5, 7, false)
	await tree.process_frame
	var game: Game = main.get_node("Game")
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	var player_input: PlayerInput = main.get_node("UI/PlayerInput")
	var center := game.local_state().start_cell
	var tank_a := game.sim.spawn_unit("abrams", 0, center + Vector2i(2, -1))
	var tank_b := game.sim.spawn_unit("abrams", 0, center + Vector2i(3, -2))
	game.step_once()
	player_input.select([tank_a.id, tank_b.id])
	var press_c := InputEventKey.new()
	press_c.keycode = KEY_C
	press_c.pressed = true
	player_input._unhandled_key_input(press_c)
	check(rts_cam.is_cinematic(), "C toggles cinematic follow on")
	rts_cam.snap_cinematic()
	var group_pos := WorldSpace.to_world(tank_a.pos)
	check(
		rts_cam.camera.global_position.distance_to(group_pos) < 30.0,
		"cinematic camera frames the selected group in world space"
	)
	var attrs := rts_cam.camera.attributes as CameraAttributesPractical
	check(attrs != null and attrs.dof_blur_far_enabled, "DoF enabled in cinematic mode")
	for i in 6:
		await tree.process_frame
	player_input._unhandled_key_input(press_c)
	check(not rts_cam.is_cinematic(), "C again returns to RTS camera")
	check(rts_cam.camera.attributes == null, "DoF cleared on return to RTS view")
	player_input.select([])
	player_input._unhandled_key_input(press_c)
	check(rts_cam.is_cinematic(), "C works safely even with empty selection")
	for i in 4:
		await tree.process_frame
	var press_esc := InputEventKey.new()
	press_esc.keycode = KEY_ESCAPE
	press_esc.pressed = true
	player_input._unhandled_key_input(press_esc)
	check(not rts_cam.is_cinematic(), "Escape exits cinematic mode cleanly")
	main.queue_free()
	await tree.process_frame
	ModelLibrary.clear_cache()
