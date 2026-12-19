## Renders 1920x1080 cinematic frames from low, dramatic angles during an AI-vs-AI
## battle and a jet air strike, plus one real RTS gameplay angle for readability.
## Usage: godot --path . -s res://tools/cinematic.gd -- <out_dir> [width] [height]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const BASE: Array[String] = [
	"power_plant",
	"power_plant",
	"refinery",
	"barracks",
	"radar",
	"airfield",
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(out_dir)
	var width := int(args[1]) if args.size() > 1 else 1920
	var height := int(args[2]) if args.size() > 2 else 1080
	root.size = Vector2i(width, height)
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(3)
	var cine_cam := Camera3D.new()
	cine_cam.fov = 38.0
	cine_cam.far = 450.0
	main.add_child(cine_cam)
	await _shoot_ai_battle(main, cine_cam, out_dir)
	await _shoot_airstrike(main, cine_cam, out_dir)
	await _shoot_pass2_showcase(main, cine_cam, out_dir)
	main.queue_free()
	await _frames(2)
	ModelLibrary.clear_cache()
	quit()


func _shoot_ai_battle(main: Node, cine_cam: Camera3D, out_dir: String) -> void:
	main.start("usa", 9, 7, true)
	var game: Game = main.get_node("Game")
	var sim := game.sim
	var ui: CanvasLayer = main.get_node("UI")
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	game.paused = true
	var hotspot := Vector3(64.0, 0.0, 64.0)
	var battle_found := false
	for i in 5400:
		game.step_once()
		if sim.tick >= 2200 and _count_combat_vehicles(sim) >= 4:
			var spot := _vehicle_shot_hotspot(sim)
			if spot != Vector3.ZERO:
				hotspot = spot
				battle_found = true
				break
	if not battle_found:
		hotspot = _closest_clash(sim)
	ui.visible = false
	cine_cam.current = true
	_aim(cine_cam, hotspot + Vector3(-13.5, 4.0, 13.5), hotspot + Vector3(0.0, 1.2, 0.0))
	game.paused = false
	await _wait_for_action(sim, 110)
	var active := _shot_hotspot(sim)
	if active != Vector3.ZERO:
		hotspot = hotspot.lerp(active, 0.55)
	_aim(cine_cam, hotspot + Vector3(-12.5, 3.6, 12.5), hotspot + Vector3(0.0, 1.3, 0.0))
	await _frames(6)
	await _shot(out_dir.path_join("cinematic_01_tank_clash.png"))
	await _frames(40)
	_aim(cine_cam, hotspot + Vector3(17.5, 8.2, 21.0), hotspot + Vector3(0.0, 1.6, 0.0))
	await _frames(4)
	await _shot(out_dir.path_join("cinematic_02_battle_wide.png"))
	ui.visible = true
	rts_cam.camera.current = true
	rts_cam.zoom = 34.0
	rts_cam.focus(hotspot)
	rts_cam.call("_apply_zoom")
	await _frames(18)
	await _shot(out_dir.path_join("cinematic_03_rts_combat.png"))


func _shoot_airstrike(main: Node, cine_cam: Camera3D, out_dir: String) -> void:
	main.start("usa", 0, 7, true)
	var game: Game = main.get_node("Game")
	var sim := game.sim
	var ui: CanvasLayer = main.get_node("UI")
	game.paused = true
	for p in sim.players:
		_stage_base(sim, p.id)
	var target := _first(sim, 1, "power_plant")
	var second_b := _first(sim, 1, "refinery")
	var third_b := _first(sim, 1, "barracks")
	if second_b != null:
		second_b.hp = Fx.div(second_b.def.max_hp * 2, 10)
	if third_b != null:
		third_b.hp = Fx.div(third_b.def.max_hp * 4, 10)
	var target_cell := target.center_cell()
	var defenders: Array[Entity] = []
	for offset: Vector2i in [Vector2i(-3, 2), Vector2i(-2, 4), Vector2i(3, 3)]:
		defenders.append(sim.spawn_unit("t90m", 1, target_cell + offset))
	for offset: Vector2i in [Vector2i(-4, 3), Vector2i(1, 5)]:
		sim.spawn_unit("rocket_soldier", 1, target_cell + offset)
	for offset: Vector2i in [Vector2i(-6, 5), Vector2i(-5, 6), Vector2i(-3, 6)]:
		sim.spawn_unit("abrams", 0, target_cell + offset)
	for offset: Vector2i in [Vector2i(-6, 4), Vector2i(-4, 7)]:
		sim.spawn_unit("rocket_soldier", 0, target_cell + offset)
	for i in 5:
		game.step_once()
	# WHY: knock out one vanguard tank so charred wreckage is already smoking as jets arrive.
	if not defenders.is_empty():
		sim.damage(defenders[0], defenders[0].hp + 50)
		game.step_once()
	var strike := Command.make(Command.Type.ATTACK, 0, _jets(sim, 0))
	strike.target_id = target.id
	sim.issue(strike)
	var focus := WorldSpace.to_world(target.pos)
	ui.visible = false
	cine_cam.current = true
	_aim(cine_cam, focus + Vector3(-14.5, 4.2, 18.0), focus + Vector3(0.0, 2.3, 0.0))
	game.paused = false
	var waited := 0
	while not _has_event(sim, "bomb") and waited < 1400:
		await process_frame
		waited += 1
	await _frames(5)
	await _shot(out_dir.path_join("cinematic_04_airstrike_impact.png"))
	await _frames(175)
	_aim(cine_cam, focus + Vector3(13.0, 6.2, 21.0), focus + Vector3(-1.5, 2.5, 0.0))
	await _frames(5)
	await _shot(out_dir.path_join("cinematic_05_aftermath_smoke.png"))
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	ui.visible = true
	rts_cam.camera.current = true
	rts_cam.zoom = 36.0
	rts_cam.focus(focus + Vector3(-1.0, 0.0, 2.0))
	rts_cam.call("_apply_zoom")
	await _frames(8)
	await _shot(out_dir.path_join("cinematic_06_rts_aftermath.png"))


func _shoot_pass2_showcase(main: Node, cine_cam: Camera3D, out_dir: String) -> void:
	main.start("usa", 0, 7, true)
	var game: Game = main.get_node("Game")
	var sim := game.sim
	var ui: CanvasLayer = main.get_node("UI")
	var rts_cam: RtsCamera = main.get_node("RtsCamera")
	var player_input: PlayerInput = main.get_node("UI/PlayerInput")
	game.paused = true
	ui.visible = false
	var start_pos := WorldSpace.cell_center(game.local_state().start_cell)
	var focus_pos := start_pos + Vector3(4.0, 0.0, -4.0)
	rts_cam.camera.current = true
	rts_cam.start_fly_in(start_pos, focus_pos, 3.5)
	await _frames(22)
	await _shot(out_dir.path_join("cinematic_09_mcv_flyin.png"))
	rts_cam.cancel_fly_in()
	var rock_spot := _find_rock_edge(sim.map)
	cine_cam.current = true
	_aim(cine_cam, rock_spot + Vector3(-8.5, 2.8, 9.0), rock_spot + Vector3(1.5, 0.9, -1.0))
	await _frames(6)
	await _shot(out_dir.path_join("cinematic_07_ridge_closeup.png"))
	var air_center := Vector2i(32, 32)
	var f35 := sim.spawn_unit("f35", 0, air_center + Vector2i(-3, 0))
	var su34 := sim.spawn_unit("su34", 1, air_center + Vector2i(0, -1))
	var heli := sim.spawn_unit("attack_heli", 0, air_center + Vector2i(3, 1))
	for air: Entity in [f35, su34, heli]:
		air.air_state = Entity.AirState.OUTBOUND
		air.facing = Vector2i(Fx.ONE, 0)
	var tanks: Array[int] = []
	for offset: Vector2i in [Vector2i(-2, 4), Vector2i(0, 5), Vector2i(2, 4)]:
		var tank := sim.spawn_unit("abrams", 0, air_center + offset)
		tank.facing = Vector2i(Fx.ONE, -Fx.ONE)
		tanks.append(tank.id)
	game.step_once()
	var air_w := WorldSpace.cell_center(air_center)
	cine_cam.current = true
	_aim(cine_cam, air_w + Vector3(-12.0, 7.2, 13.5), air_w + Vector3(0.0, 4.9, 0.0))
	await _frames(6)
	await _shot(out_dir.path_join("cinematic_08_aircraft_showcase.png"))
	player_input.select(tanks)
	rts_cam.camera.current = true
	rts_cam.set_cinematic(true)
	rts_cam.snap_cinematic()
	await _frames(8)
	await _shot(out_dir.path_join("cinematic_10_cine_follow_dof.png"))
	rts_cam.set_cinematic(false)


func _find_rock_edge(map: MapData) -> Vector3:
	for y in range(10, map.height - 10):
		for x in range(10, map.width - 10):
			var c := Vector2i(x, y)
			if map.terrain_at(c) != MapData.Terrain.ROCK:
				continue
			if map.terrain_at(c + Vector2i(0, 1)) != MapData.Terrain.GROUND:
				continue
			for offset: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1)]:
				if map.terrain_at(c + offset) == MapData.Terrain.WATER:
					return WorldSpace.cell_center(c)
	for y in range(10, map.height - 10):
		for x in range(10, map.width - 10):
			var c := Vector2i(x, y)
			if map.terrain_at(c) == MapData.Terrain.ROCK:
				if map.terrain_at(c + Vector2i(0, 1)) == MapData.Terrain.GROUND:
					return WorldSpace.cell_center(c)
	return WorldSpace.cell_center(Vector2i(20, 20))


func _stage_base(sim: Sim, player: int) -> void:
	var mcv: Entity = sim.units_of(player)[0]
	for u in sim.units_of(player):
		if u.def.deploys_to != "":
			mcv = u
	SimOrders.apply(sim, Command.make(Command.Type.DEPLOY, player, [mcv.id]))
	SimEconomy.refresh_owned(sim)
	var ai := AiController.new(player)
	for id in BASE:
		var spot := ai.find_spot(sim, Rules.get_def(id))
		sim.spawn_building(id, player, spot)
		SimEconomy.refresh_owned(sim)
	var faction := sim.players[player].faction
	for i in 2:
		var jet := sim.spawn_unit("f35" if faction == "usa" else "su34", player, mcv.center_cell())
		jet.ammo = jet.def.max_ammo
		SimAir.park(sim, jet)
		jet.pos = SimAir.dock_pos(sim.get_entity(jet.home_id), jet.dock)
		jet.prev_pos = jet.pos


func _wait_for_action(sim: Sim, max_frames: int) -> void:
	var seen_shots := 0
	for i in max_frames:
		await process_frame
		for ev in sim.events:
			if ev["type"] == "shot" or ev["type"] == "destroyed":
				seen_shots += 1
		if seen_shots >= 8 and i >= 24:
			return


func _count_combat_vehicles(sim: Sim) -> int:
	var count := 0
	for e: Entity in sim.entities.values():
		var is_armed_vehicle := (
			not e.dead and e.def.category == EntityDef.Category.VEHICLE and e.def.has_weapon()
		)
		if is_armed_vehicle:
			count += 1
	return count


func _vehicle_shot_hotspot(sim: Sim) -> Vector3:
	for ev in sim.events:
		if ev["type"] == "shot":
			var shooter := sim.get_entity(int(ev.get("from", -1)))
			if shooter != null and shooter.def.category == EntityDef.Category.VEHICLE:
				var a := WorldSpace.to_world(ev["from_pos"])
				var b := WorldSpace.to_world(ev["to_pos"])
				return a.lerp(b, 0.5)
	return Vector3.ZERO


func _shot_hotspot(sim: Sim) -> Vector3:
	var acc := Vector3.ZERO
	var n := 0
	for ev in sim.events:
		if ev["type"] == "shot":
			var a := WorldSpace.to_world(ev["from_pos"])
			var b := WorldSpace.to_world(ev["to_pos"])
			acc += a.lerp(b, 0.5)
			n += 1
		elif ev["type"] == "destroyed":
			acc += WorldSpace.to_world(ev["pos"])
			n += 1
	return acc / float(n) if n > 0 else Vector3.ZERO


func _closest_clash(sim: Sim) -> Vector3:
	var best_d := INF
	var mid := Vector3(64.0, 0.0, 64.0)
	var u0 := sim.units_of(0)
	var u1 := sim.units_of(1)
	for a in u0:
		for b in u1:
			var pa := WorldSpace.to_world(a.pos)
			var pb := WorldSpace.to_world(b.pos)
			var d := pa.distance_to(pb)
			if d < best_d:
				best_d = d
				mid = pa.lerp(pb, 0.5)
	return mid


func _has_event(sim: Sim, kind: String) -> bool:
	for ev in sim.events:
		if ev["type"] == kind:
			return true
	return false


func _jets(sim: Sim, player: int) -> Array[int]:
	var out: Array[int] = []
	for u in sim.units_of(player):
		if u.def.is_jet():
			out.append(u.id)
	return out


func _first(sim: Sim, player: int, def_id: String) -> Entity:
	for b in sim.buildings_of(player):
		if b.def.id == def_id:
			return b
	return null


func _aim(cam: Camera3D, pos: Vector3, target: Vector3) -> void:
	cam.look_at_from_position(pos, target, Vector3.UP)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved " + path)
