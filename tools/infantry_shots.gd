## Repeatable 1920x1080 infantry camera-band capture tool (strategic 40 m, tactical 15 m,
## close 5 m, and 1.5 m head-and-shoulders portraits for US and Russia squads).
## Usage: godot --path . -s res://tools/infantry_shots.gd -- <out_dir> [prefix]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1920, 1080)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var prefix := args[1] if args.size() > 1 else "infantry"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = VIEWPORT_SIZE
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)

	var ctx := await _setup_stage(main)
	var cam: RtsCamera = ctx["cam"]
	var world: WorldView = ctx["world"]
	var us_ent: Entity = ctx["us_rifle"]
	var ru_ent: Entity = ctx["ru_rifle"]
	var mid_world: Vector3 = ctx["mid_world"]

	## (a) Default strategic camera: RtsCamera.DEFAULT_ZOOM (40 m / 55 deg) at 1920x1080.
	cam.zoom = RtsCamera.DEFAULT_ZOOM
	cam.focus(mid_world)
	await _frames(8)
	await _capture(out_dir.path_join("%s_strategic_40m.png" % prefix))

	var us_view := world.view_of(us_ent.id)
	var ru_view := world.view_of(ru_ent.id)
	var us_pos := us_view.global_position
	var ru_pos := ru_view.global_position

	## (b) Tactical band (~15 m) for US and Russia squads.
	_set_cam_zoom(cam, 15.0)
	cam.focus(us_pos)
	await _frames(8)
	await _capture(out_dir.path_join("%s_tactical_15m_us.png" % prefix))

	_set_cam_zoom(cam, 15.0)
	cam.focus(ru_pos)
	await _frames(8)
	await _capture(out_dir.path_join("%s_tactical_15m_ru.png" % prefix))

	## (c) Close band (~5 m) for US and Russia squads.
	_set_cam_zoom(cam, 5.0)
	cam.focus(us_pos)
	await _frames(8)
	await _capture(out_dir.path_join("%s_close_5m_us.png" % prefix))

	_set_cam_zoom(cam, 5.0)
	cam.focus(ru_pos)
	await _frames(8)
	await _capture(out_dir.path_join("%s_close_5m_ru.png" % prefix))

	## (d) Head-and-shoulders portraits (~1.5 m) for US and Russia lead soldiers + squad lineup.
	await _capture_portrait(
		cam, us_view, "Soldier_0", out_dir.path_join("%s_portrait_1_5m_us.png" % prefix)
	)
	await _capture_portrait(
		cam, ru_view, "Soldier_0", out_dir.path_join("%s_portrait_1_5m_ru.png" % prefix)
	)
	await _capture_squad_faces(cam, us_view, out_dir.path_join("%s_faces_lineup_us.png" % prefix))
	await _capture_squad_faces(cam, ru_view, out_dir.path_join("%s_faces_lineup_ru.png" % prefix))

	main.queue_free()
	await _frames(2)
	ModelLibrary.clear_cache()
	quit()


func _setup_stage(main: Node) -> Dictionary:
	main.call("start", "usa", 0, 7, false)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Control = main.get_node("UI/Sidebar")
	var hud: Control = main.get_node("UI/Hud")
	var input: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	game.fog_enabled = false
	cam.cancel_fly_in()
	sidebar.visible = false
	hud.visible = false
	input.select([])

	var sim: Sim = game.sim
	for e: Entity in sim.entities.values():
		if e.def.id != "oil_derrick":
			e.dead = true
	sim.step()

	var patch := _find_flat_patch(sim.map, 14, 10)
	var us_cell := patch + Vector2i(3, 5)
	var ru_cell := patch + Vector2i(8, 5)
	var us_rifle := sim.spawn_unit("rifleman", 0, us_cell)
	var ru_rifle := sim.spawn_unit("rifleman", 1, ru_cell)
	var us_team := sim.spawn_unit("rocket_soldier", 0, patch + Vector2i(3, 2))
	var ru_team := sim.spawn_unit("rocket_soldier", 1, patch + Vector2i(8, 2))
	# WHY: face soldiers slightly 3/4 toward +Z so midday desert sun lights their faces clearly.
	var sun_face := Vector2i(260, 965)
	for u: Entity in [us_rifle, ru_rifle, us_team, ru_team]:
		u.facing = sun_face
	var mid_world := WorldSpace.cell_center(patch + Vector2i(5, 4))
	cam.focus(mid_world)
	await _frames(10)
	return {
		"game": game,
		"world": world,
		"cam": cam,
		"us_rifle": us_rifle,
		"ru_rifle": ru_rifle,
		"mid_world": mid_world,
	}


func _capture_portrait(
	cam: RtsCamera, squad_view: EntityView, soldier_name: String, path: String
) -> void:
	var soldier := squad_view.model.get_node_or_null(soldier_name) as Node3D
	if soldier == null:
		return
	_set_cam_zoom(cam, 4.0)
	var head_pos := soldier.global_position + Vector3(0.0, 0.94, 0.0)
	var forward := -squad_view.global_transform.basis.z.normalized()
	var right := squad_view.global_transform.basis.x.normalized()
	var cam_pos := head_pos + forward * 1.45 + right * 0.28 + Vector3(0.0, 0.08, 0.0)
	cam.camera.fov = 30.0
	cam.camera.attributes = null
	cam.position = Vector3(head_pos.x, 0.0, head_pos.z)
	cam.camera.global_transform = Transform3D(
		Basis.looking_at((head_pos - cam_pos).normalized(), Vector3.UP), cam_pos
	)
	await _frames(8)
	await _capture(path)
	cam.camera.fov = RtsCamera.RTS_FOV


func _capture_squad_faces(cam: RtsCamera, squad_view: EntityView, path: String) -> void:
	_set_cam_zoom(cam, 4.0)
	var center := squad_view.global_position + Vector3(0.0, 0.90, 0.0)
	var forward := -squad_view.global_transform.basis.z.normalized()
	var right := squad_view.global_transform.basis.x.normalized()
	var cam_pos := center + forward * 2.55 + right * 0.35 + Vector3(0.0, 0.25, 0.0)
	cam.camera.fov = 34.0
	cam.camera.attributes = null
	cam.position = Vector3(center.x, 0.0, center.z)
	cam.camera.global_transform = Transform3D(
		Basis.looking_at((center - cam_pos).normalized(), Vector3.UP), cam_pos
	)
	await _frames(8)
	await _capture(path)
	cam.camera.fov = RtsCamera.RTS_FOV


func _set_cam_zoom(cam: RtsCamera, zoom_m: float) -> void:
	if cam.has_method("set_zoom"):
		cam.call("set_zoom", zoom_m, true)
	else:
		cam.zoom = zoom_m
		cam.call("_apply_zoom")


func _find_flat_patch(map: MapData, w: int, h: int) -> Vector2i:
	var mid_x := Fx.div(map.width - w, 2)
	var mid_y := Fx.div(map.height - h, 2)
	for radius: int in range(0, 32, 2):
		for dy: int in range(-radius, radius + 1, 2):
			for dx: int in range(-radius, radius + 1, 2):
				var origin := Vector2i(mid_x + dx, mid_y + dy)
				if _patch_clear(map, origin, w, h):
					return origin
	return Vector2i(16, 16)


func _patch_clear(map: MapData, origin: Vector2i, w: int, h: int) -> bool:
	if (
		origin.x < 4
		or origin.y < 4
		or origin.x + w >= map.width - 4
		or origin.y + h >= map.height - 4
	):
		return false
	for y: int in range(origin.y, origin.y + h):
		for x: int in range(origin.x, origin.x + w):
			var c := Vector2i(x, y)
			if map.terrain_at(c) != MapData.Terrain.GROUND or map.is_well(c):
				return false
	return true


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved " + path)
