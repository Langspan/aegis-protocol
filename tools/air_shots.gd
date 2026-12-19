## Renders a staged air strike in the real game: each side gets an airfield and
## two jets, player 0's jets bomb the enemy base. For checking how jets look.
## Usage: godot --path . -s res://tools/air_shots.gd -- <out_dir> [width] [height]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const BASE: Array[String] = ["power_plant", "power_plant", "refinery", "radar", "airfield"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	root.size = Vector2i(
		int(args[1]) if args.size() > 1 else 1920, int(args[2]) if args.size() > 2 else 1080
	)
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(3)
	main.start("accord", 0, 7, true)
	var game: Game = main.get_node("Game")
	var sim := game.sim
	game.paused = true
	for p in sim.players:
		_stage_base(sim, p.id)
	for i in 5:
		game.step_once()
	var cam: RtsCamera = main.get_node("RtsCamera")
	var home := _first(sim, 0, "airfield")
	cam.focus(WorldSpace.to_world(home.pos) + Vector3(0, 0, 3))
	cam.zoom = 30.0
	cam.call("_apply_zoom")
	await _frames(20)
	await _shot(out_dir.path_join("air_0_parked.png"))
	var target := _first(sim, 1, "power_plant")
	var strike := Command.make(Command.Type.ATTACK, 0, _jets(sim, 0))
	strike.target_id = target.id
	sim.issue(strike)
	game.paused = false
	await _frames(60)
	var jet := sim.get_entity(_jets(sim, 0)[0])
	cam.focus(WorldSpace.to_world(jet.pos))
	await _frames(2)
	await _shot(out_dir.path_join("air_1_flight.png"))
	cam.focus(WorldSpace.to_world(target.pos))
	var waited := 0
	while not _bombed(sim) and waited < 1200:
		await process_frame
		waited += 1
	await _frames(6)
	await _shot(out_dir.path_join("air_2_impact.png"))
	await _frames(30)
	await _shot(out_dir.path_join("air_3_after.png"))
	quit()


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
		var jet := sim.spawn_unit(
			"f35" if faction == "accord" else "su34", player, mcv.center_cell()
		)
		jet.ammo = jet.def.max_ammo
		SimAir.park(sim, jet)
		jet.pos = SimAir.dock_pos(sim.get_entity(jet.home_id), jet.dock)
		jet.prev_pos = jet.pos


func _bombed(sim: Sim) -> bool:
	for ev in sim.events:
		if ev["type"] == "bomb":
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


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("saved " + path)
