## Repeatable 1920x1080 UI/HUD capture tool across key match states.
## Usage: godot --path . -s res://tools/ui_shots.gd -- <out_dir> [prefix]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1920, 1080)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	var prefix := args[1] if args.size() > 1 else "ui"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = VIEWPORT_SIZE
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)

	await _shot_base_states(main, out_dir, prefix)
	await _shot_low_power(main, out_dir.path_join("%s_low_power.png" % prefix))
	await _shot_spectate(main, out_dir.path_join("%s_spectate.png" % prefix))
	await _shot_battle_40m(main, out_dir.path_join("%s_battle_40m.png" % prefix))

	main.queue_free()
	await _frames(2)
	UiTheme.clear_cache()
	ModelLibrary.clear_cache()
	quit()


func _start_scene(main: Node, spectate: bool, map_seed: int = 7) -> Dictionary:
	main.call("start", "usa", 0, map_seed, spectate)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var hud: Hud = main.get_node("UI/Hud")
	var input: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	game.fog_enabled = false
	cam.cancel_fly_in()
	cam.zoom = RtsCamera.DEFAULT_ZOOM
	cam.call("_apply_zoom")
	sidebar.visible = true
	hud.visible = true
	input.select([])
	return {
		"game": game,
		"world": world,
		"cam": cam,
		"sidebar": sidebar,
		"hud": hud,
		"input": input,
	}


func _build_demo_base(sim: Sim, low_power: bool) -> Dictionary:
	_clear_entities(sim)
	var base := _find_flat_patch(sim.map, 16, 12)
	var cy := sim.spawn_building("construction_yard", 0, base)
	sim.spawn_building("power_plant", 0, base + Vector2i(4, 0))
	if not low_power:
		sim.spawn_building("power_plant", 0, base + Vector2i(4, 3))
		sim.spawn_building("power_plant", 0, base + Vector2i(4, 6))
	sim.spawn_building("refinery", 0, base + Vector2i(0, 4))
	var bar := sim.spawn_building("barracks", 0, base + Vector2i(7, 0))
	var wf := sim.spawn_building("war_factory", 0, base + Vector2i(7, 3))
	sim.spawn_building("radar", 0, base + Vector2i(11, 0))
	sim.spawn_building("airfield", 0, base + Vector2i(11, 3))
	sim.spawn_building("guard_turret", 0, base + Vector2i(14, 1))
	var tank := sim.spawn_unit("abrams", 0, base + Vector2i(9, 8))
	tank.hp = 340
	tank.xp = 2200
	tank.vet_rank = 2
	var ifv := sim.spawn_unit("ifv", 0, base + Vector2i(6, 8))
	var sq := sim.spawn_unit("rifleman", 0, base + Vector2i(4, 9))
	sim.spawn_unit("tanker", 0, base + Vector2i(2, 8))
	var enemy_base := _find_flat_patch_near(sim.map, Vector2i(74, 74), 8, 8)
	sim.spawn_building("construction_yard", 1, enemy_base)
	sim.spawn_building("power_plant", 1, enemy_base + Vector2i(4, 0))
	var p0: PlayerState = sim.players[0]
	p0.credits = 4250
	SimEconomy.refresh_owned(sim)
	sim.step()
	return {
		"base": base,
		"cy": cy,
		"barracks": bar,
		"war_factory": wf,
		"tank": tank,
		"ifv": ifv,
		"rifleman": sq,
	}


func _shot_base_states(main: Node, out_dir: String, prefix: String) -> void:
	var ctx := _start_scene(main, false, 7)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var hud: Hud = ctx["hud"]
	var input: PlayerInput = ctx["input"]
	var sim: Sim = game.sim
	var refs := _build_demo_base(sim, false)
	var base: Vector2i = refs["base"]
	cam.focus(WorldSpace.cell_center(base + Vector2i(7, 5)))
	await _refresh_ui(sidebar, 8)
	await _capture(out_dir.path_join("%s_none.png" % prefix))

	if sidebar.has_method("detail_card"):
		var card: BuildDetailCard = sidebar.detail_card()
		card.on_item_hovered("power_plant", false, game.local_state())
		await _refresh_ui(sidebar, 4)
		await _capture(out_dir.path_join("%s_detail_card.png" % prefix))
		card.clear_card()

	var tank: Entity = refs["tank"]
	input.select([tank.id])
	await _refresh_ui(sidebar, 6)
	await _capture(out_dir.path_join("%s_unit.png" % prefix))

	var wf: Entity = refs["war_factory"]
	var q_tank := Command.make(Command.Type.QUEUE, 0)
	q_tank.def_id = "abrams"
	sim.issue(q_tank)
	var q_ifv := Command.make(Command.Type.QUEUE, 0)
	q_ifv.def_id = "ifv"
	sim.issue(q_ifv)
	var q_ifv2 := Command.make(Command.Type.QUEUE, 0)
	q_ifv2.def_id = "ifv"
	sim.issue(q_ifv2)
	var q_inf := Command.make(Command.Type.QUEUE, 0)
	q_inf.def_id = "rifleman"
	sim.issue(q_inf)
	var q_bldg := Command.make(Command.Type.QUEUE, 0)
	q_bldg.def_id = "power_plant"
	sim.issue(q_bldg)
	for i: int in 90:
		game.step_once()
	hud.say("Production underway — War Factory active.")
	input.select([wf.id])
	if sidebar.has_method("select_tab"):
		sidebar.call("select_tab", 3)
	await _refresh_ui(sidebar, 6)
	await _capture(out_dir.path_join("%s_building_queue.png" % prefix))


func _shot_low_power(main: Node, path: String) -> void:
	var ctx := _start_scene(main, false, 7)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var input: PlayerInput = ctx["input"]
	var refs := _build_demo_base(game.sim, true)
	var base: Vector2i = refs["base"]
	var wf: Entity = refs["war_factory"]
	var q_tank := Command.make(Command.Type.QUEUE, 0)
	q_tank.def_id = "abrams"
	game.sim.issue(q_tank)
	for i: int in 35:
		game.step_once()
	input.select([wf.id])
	cam.focus(WorldSpace.cell_center(base + Vector2i(7, 5)))
	await _refresh_ui(sidebar, 8)
	await _capture(path)


func _shot_spectate(main: Node, path: String) -> void:
	var ctx := _start_scene(main, true, 7)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	for i: int in 900:
		game.step_once()
	var focus_cell := game.sim.players[0].start_cell
	cam.focus(WorldSpace.cell_center(focus_cell) + Vector3(6.0, 0.0, -4.0))
	await _refresh_ui(sidebar, 10)
	await _capture(path)


func _shot_battle_40m(main: Node, path: String) -> void:
	var ctx := _start_scene(main, false, 7)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var input: PlayerInput = ctx["input"]
	var sim: Sim = game.sim
	_clear_entities(sim)
	var arena := _find_flat_patch(sim.map, 20, 14)
	sim.spawn_building("construction_yard", 0, arena + Vector2i(0, 0))
	sim.spawn_building("power_plant", 0, arena + Vector2i(0, 4))
	sim.spawn_building("radar", 0, arena + Vector2i(3, 4))
	sim.spawn_building("war_factory", 0, arena + Vector2i(0, 7))
	sim.spawn_building("construction_yard", 1, arena + Vector2i(16, 1))
	var group: Array[int] = []
	for i: int in 3:
		var t := sim.spawn_unit("abrams", 0, arena + Vector2i(6, 2 + i * 3))
		t.vet_rank = 1 if i == 0 else 0
		group.append(t.id)
	var ifv := sim.spawn_unit("ifv", 0, arena + Vector2i(5, 4))
	group.append(ifv.id)
	var sq1 := sim.spawn_unit("rifleman", 0, arena + Vector2i(7, 5))
	var sq2 := sim.spawn_unit("rocket_soldier", 0, arena + Vector2i(7, 7))
	group.append(sq1.id)
	group.append(sq2.id)
	var target_rt: Entity = null
	for i: int in 3:
		var rt := sim.spawn_unit("t90m", 1, arena + Vector2i(12, 2 + i * 3))
		rt.hp = 480
		if i == 1:
			target_rt = rt
	sim.spawn_unit("ifv", 1, arena + Vector2i(13, 5))
	sim.spawn_unit("rifleman", 1, arena + Vector2i(11, 6))
	sim.players[0].credits = 2650
	SimEconomy.refresh_owned(sim)
	for i: int in 45:
		game.step_once()
	input.select(group)
	if target_rt != null and not target_rt.dead:
		var atk_cmd := Command.make(Command.Type.ATTACK, 0, group)
		atk_cmd.target_id = target_rt.id
		sim.issue(atk_cmd)
		game.step_once()
		var tpos := WorldSpace.to_world(target_rt.pos)
		var world: WorldView = ctx["world"]
		var hud: Hud = ctx["hud"]
		var markers: Variant = world.get("order_markers")
		if markers != null:
			markers.call(
				"show_attack_target", tpos, EntityView.entity_radius(target_rt.def), target_rt.id
			)
		hud.order_feedback.record_order("attack", group, tpos, target_rt.id)
	cam.zoom = RtsCamera.DEFAULT_ZOOM
	cam.call("_apply_zoom")
	cam.focus(WorldSpace.cell_center(arena + Vector2i(9, 5)))
	await _refresh_ui(sidebar, 10)
	await _capture(path)


func _refresh_ui(sidebar: Sidebar, frames: int) -> void:
	sidebar.set("_refresh", 0.0)
	await _frames(frames)


func _clear_entities(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.def.id != "oil_derrick":
			e.dead = true
	sim.step()
	sim.winner = -1
	for p: PlayerState in sim.players:
		p.defeated = false


func _find_flat_patch(map: MapData, w: int, h: int) -> Vector2i:
	var mid_x := Fx.div(map.width - w, 2)
	var mid_y := Fx.div(map.height - h, 2)
	return _find_flat_patch_near(map, Vector2i(mid_x, mid_y), w, h)


func _find_flat_patch_near(map: MapData, target: Vector2i, w: int, h: int) -> Vector2i:
	for radius: int in range(0, 32, 2):
		for dy: int in range(-radius, radius + 1, 2):
			for dx: int in range(-radius, radius + 1, 2):
				var origin := Vector2i(target.x + dx, target.y + dy)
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
