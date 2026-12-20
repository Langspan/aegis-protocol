## Repeatable 1920x1080 BEFORE/AFTER vehicle quality capture tool.
## Captures priority vehicles (Abrams, T-90M, IFV, plus Pantsir & M-SHORAD) at:
## - Default 40 m / 55 deg strategic camera (both team colors)
## - Tactical ~15 m camera (both team colors + platoon variation row)
## - Spectator low-angle ~4 m hero close-ups (both team colors)
## Usage: godot --path . -s res://tools/vehicle_quality_shots.gd -- <out_dir> [prefix]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1920, 1080)
const LINEUP_UNITS: Array[String] = ["abrams", "t90m", "ifv", "pantsir", "mshorad"]
const HERO_UNITS: Array[String] = ["abrams", "t90m", "ifv", "pantsir", "mshorad"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var prefix := args[1] if args.size() > 1 else "shot"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = VIEWPORT_SIZE
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)

	await _shot_lineup(main, out_dir.path_join("%s_40m_both_teams.png" % prefix), 40.0)
	await _shot_lineup(main, out_dir.path_join("%s_15m_both_teams.png" % prefix), 15.0)
	await _shot_platoon(main, out_dir.path_join("%s_15m_platoon_var.png" % prefix))
	for def_id: String in HERO_UNITS:
		await _shot_close_pair(
			main, def_id, out_dir.path_join("%s_4m_%s_both.png" % [prefix, def_id])
		)

	main.queue_free()
	await _frames(2)
	ModelLibrary.clear_cache()
	quit()


func _reset_scene(main: Node, map_seed: int) -> Dictionary:
	main.call("start", "usa", 0, map_seed, false)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Control = main.get_node("UI/Sidebar")
	var hud: Control = main.get_node("UI/Hud")
	var input: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	game.fog_enabled = false
	cam.cancel_fly_in()
	cam.set_zoom(RtsCamera.DEFAULT_ZOOM, true)
	sidebar.visible = false
	hud.visible = false
	input.select([])
	return {"game": game, "world": world, "cam": cam, "input": input}


func _shot_lineup(main: Node, path: String, zoom_m: float) -> void:
	var ctx := _reset_scene(main, 7)
	var sim: Sim = ctx["game"].sim
	var cam: RtsCamera = ctx["cam"]
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 20, 12)
	var spacing := 3
	for i: int in LINEUP_UNITS.size():
		var uid := LINEUP_UNITS[i]
		var e0 := sim.spawn_unit(uid, 0, base + Vector2i(2 + i * spacing, 3))
		e0.facing = Vector2i(700, 700)
		var e1 := sim.spawn_unit(uid, 1, base + Vector2i(2 + i * spacing, 7))
		e1.facing = Vector2i(700, 700)
	cam.set_zoom(zoom_m, true)
	cam.focus(WorldSpace.cell_center(base + Vector2i(8, 5)))
	await _frames(10)
	await _capture(path)


func _shot_platoon(main: Node, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var sim: Sim = ctx["game"].sim
	var cam: RtsCamera = ctx["cam"]
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 18, 12)
	var group_defs: Array[String] = ["abrams", "t90m", "ifv"]
	for row: int in group_defs.size():
		var uid := group_defs[row]
		var team := 1 if uid == "t90m" else 0
		for col: int in 4:
			var ent := sim.spawn_unit(uid, team, base + Vector2i(2 + col * 3, 2 + row * 3))
			ent.facing = Vector2i(700, 700)
	cam.set_zoom(14.5, true)
	cam.focus(WorldSpace.cell_center(base + Vector2i(6, 5)))
	await _frames(10)
	await _capture(path)


func _shot_close_pair(main: Node, def_id: String, path: String) -> void:
	var ctx := _reset_scene(main, 7)
	var sim: Sim = ctx["game"].sim
	var cam: RtsCamera = ctx["cam"]
	var world: WorldView = ctx["world"]
	_clear_units(sim)
	var base := _find_flat_patch(sim.map, 12, 10)
	var primary_team := 1 if (def_id == "t90m" or def_id == "pantsir") else 0
	var alt_team := 1 - primary_team
	var hero := sim.spawn_unit(def_id, primary_team, base + Vector2i(5, 5))
	hero.facing = Vector2i(650, 760)
	var wing := sim.spawn_unit(def_id, alt_team, base + Vector2i(7, 4))
	wing.facing = Vector2i(820, 560)
	await _frames(4)
	# WHY: rotate hero turret slightly to verify Hull/Turret/Gun hierarchy stays intact.
	var view := world.view_of(hero.id)
	if view != null:
		for t: Node in view.model.find_children("Turret", "Node3D", true, false):
			(t as Node3D).rotation.y = 0.28
	var hero_pos := WorldSpace.to_world(hero.pos)
	if ResourceLoader.exists("res://scripts/gameplay/presentation.gd"):
		var pres: Variant = load("res://scripts/gameplay/presentation.gd")
		if pres != null:
			pres.call("update_from_zoom", 4.2)
	if ResourceLoader.exists("res://scripts/gameplay/team_visuals.gd"):
		var tv: Variant = load("res://scripts/gameplay/team_visuals.gd")
		if tv != null:
			tv.call("sync_presentation")
	var spec := Camera3D.new()
	spec.fov = 38.0
	spec.near = 0.1
	spec.far = 300.0
	world.add_child(spec)
	var cam_pos := hero_pos + Vector3(-2.65, 1.48, 3.05)
	var look_at_pt := hero_pos + Vector3(0.45, 0.72, -0.25)
	spec.position = cam_pos
	spec.look_at(look_at_pt, Vector3.UP)
	spec.make_current()
	cam.camera.current = false
	await _frames(10)
	await _capture(path)
	spec.queue_free()
	cam.camera.make_current()


func _clear_units(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.def.id != "oil_derrick":
			e.dead = true
	sim.step()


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


func _frames(count: int) -> void:
	for _i: int in count:
		await process_frame


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var err := img.save_png(path)
	print("SHOT %s (err=%d, %dx%d)" % [path, err, img.get_width(), img.get_height()])
