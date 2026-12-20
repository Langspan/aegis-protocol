## Strategic sweep (S07) and Drones / Electronic Warfare (S12a, S12b) shots for record_trailer.gd.
extends RefCounted


## Dispatches S07, S12a, and S12b by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s06_gameplay_ui":
			await _s06_gameplay_ui(host, main)
		"s07_strategic_sweep":
			await _s07_strategic_sweep(host, main)
		"s12a_drones":
			await _s12a_drones(host, main)
		"s12b_ew_jam":
			await _s12b_ew_jam(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


static func _s06_gameplay_ui(host: SceneTree, main: Node) -> void:
	# WHY: deliberate real-gameplay UI beat — 40 m strategic RTS view with Sidebar, HUD, and orders.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 15, true)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var hud: Hud = ctx["hud"]
	var pi: PlayerInput = ctx["pi"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	# WHY: keep an enemy Construction Yard alive off-screen so Victory modal never triggers.
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))
	var base := Vector2i(18, 72)
	var cy: Entity = host.call("place_clear", sim, "construction_yard", 0, base)
	var ref: Entity = host.call("place_clear", sim, "refinery", 0, base + Vector2i(5, 0))
	host.call("place_clear", sim, "war_factory", 0, base + Vector2i(0, -5))
	host.call("place_clear", sim, "power_plant", 0, base + Vector2i(-4, 0))
	host.call("place_clear", sim, "power_plant", 0, base + Vector2i(-4, -4))
	host.call("place_clear", sim, "barracks", 0, base + Vector2i(5, -5))
	host.call("place_clear", sim, "radar", 0, base + Vector2i(9, -4))
	host.call("place_clear", sim, "helipad", 0, base + Vector2i(9, 1))
	var ab1: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, base + Vector2i(3, -8))
	)
	var ab2: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, base + Vector2i(6, -8))
	)
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, base + Vector2i(8, -7)))
	var msh: Entity = sim.spawn_unit(
		"mshorad", 0, host.call("walkable", sim, base + Vector2i(1, -8))
	)
	var rif: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, base + Vector2i(6, -6))
	)
	var heli: Entity = sim.spawn_unit("attack_heli", 0, base + Vector2i(10, 2))
	var tk: Entity = sim.spawn_unit(
		"tanker", 0, host.call("walkable", sim, ref.cell + Vector2i(2, 3))
	)
	sim.issue(Command.make(Command.Type.HARVEST, 0, [tk.id], Vector2i(22, 82)))
	sim.players[0].credits = 5400
	SimEconomy.refresh_owned(sim)
	for def_id: String in ["abrams", "ifv", "rifleman"]:
		var q := Command.make(Command.Type.QUEUE, 0)
		q.def_id = def_id
		sim.issue(q)
	await host.call("warmup_sim", game, 32)

	var base_w := WorldSpace.to_world(cy.pos) + Vector3(5.0, 0.0, -6.0)
	cam.set_spectator(false)
	cam.focus(base_w)
	cam.set_zoom(40.0, true)
	cam.set_yaw_deg(0.0, true)
	sidebar.visible = true
	hud.visible = true
	pi.visible = true
	sidebar.select_tab(3)
	pi.select([ab1.id, ab2.id, brad.id, msh.id])
	hud.say("War Factory online — Armored battlegroup moving to bridge.")
	var card: BuildDetailCard = sidebar.detail_card()
	var total := 360
	host.call("begin_shot", "s06_gameplay_ui", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		cam.focus(base_w.lerp(base_w + Vector3(8.5, 0.0, -7.5), su))
		if f == 36:
			card.on_item_hovered("rocket_artillery", false, game.local_state())
		elif f == 120:
			var ids: Array[int] = [ab1.id, ab2.id, brad.id, msh.id, rif.id, heli.id]
			sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, ids, base + Vector2i(18, -18)))
		elif f == 215:
			card.on_item_hovered("abrams", false, game.local_state())
		elif f == 310:
			card.clear_card()
		await host.call("tick_record_frame", "s06_gameplay_ui", f, total)


static func _s07_strategic_sweep(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 19, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var pi: PlayerInput = ctx["pi"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	pi.visible = true
	var br := Vector2i(28, 28)
	var us_specs: Array[Array] = [
		["abrams", Vector2i(-6, 4)],
		["abrams", Vector2i(-4, 7)],
		["abrams", Vector2i(-8, 6)],
		["ifv", Vector2i(-3, 3)],
		["ifv", Vector2i(-6, 9)],
		["mshorad", Vector2i(-9, 8)],
		["rifleman", Vector2i(-2, 5)],
		["rocket_soldier", Vector2i(-4, 2)],
		["attack_heli", Vector2i(-7, 1)],
	]
	var ru_specs: Array[Array] = [
		["t90m", Vector2i(6, -3)],
		["t90m", Vector2i(8, -5)],
		["t90m", Vector2i(9, -1)],
		["ifv", Vector2i(5, -6)],
		["pantsir", Vector2i(10, -4)],
		["rifleman", Vector2i(4, -2)],
		["rocket_soldier", Vector2i(7, -2)],
	]
	var us_ids: Array[int] = []
	var ru_ids: Array[int] = []
	var keep: Array[Entity] = []
	for s: Array in us_specs:
		var def_id := str(s[0])
		var cell := br + (s[1] as Vector2i)
		var pos_c: Vector2i = (
			cell if Rules.get_def(def_id).is_air() else host.call("walkable", sim, cell)
		)
		var u := sim.spawn_unit(def_id, 0, pos_c)
		u.facing = Vector2i(Fx.ONE, -500)
		us_ids.append(u.id)
		keep.append(u)
	for s: Array in ru_specs:
		var cell := br + (s[1] as Vector2i)
		var u := sim.spawn_unit(str(s[0]), 1, host.call("walkable", sim, cell))
		u.facing = Vector2i(-Fx.ONE, 500)
		ru_ids.append(u.id)
		keep.append(u)
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, us_ids, br + Vector2i(7, -3)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, ru_ids, br + Vector2i(-5, 4)))
	await host.call("warmup_sim", game, 18)

	var br_w := WorldSpace.cell_center(br)
	cam.set_spectator(false)
	var total := 270
	host.call("begin_shot", "s07_strategic_sweep", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		cam.focus(br_w + Vector3(lerpf(-10.0, 9.0, su), 0.0, lerpf(8.0, -5.0, su)))
		cam.set_zoom(lerpf(40.0, 48.0, su), true)
		cam.set_yaw_deg(lerpf(-12.0, 14.0, su), true)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s07_strategic_sweep", f, total)


static func _s12a_drones(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "airbase", 51, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var mid := Vector2i(44, 46)
	var cram: Entity = host.call("place_clear", sim, "point_defense", 0, mid + Vector2i(-4, 2))
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, mid + Vector2i(-2, 3)))
	var reaper: Entity = sim.spawn_unit("reaper", 0, mid + Vector2i(-3, -1))
	reaper.facing = Vector2i(Fx.ONE, 180)
	var g_ids: Array[int] = []
	for i: int in 5:
		var g: Entity = sim.spawn_unit("geran", 1, mid + Vector2i(3 + (i % 3) * 2, -2 + i))
		g.facing = Vector2i(-Fx.ONE, 120)
		g_ids.append(g.id)
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, g_ids, mid + Vector2i(-4, 2)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, [reaper.id], mid + Vector2i(6, 1)))
	await host.call("warmup_sim", game, 4)
	var mid_w := WorldSpace.cell_center(mid)
	cam.set_spectator(true)
	cam.camera.fov = 40.0
	var keep: Array[Entity] = [cram, brad, reaper]
	var total := 90
	host.call("begin_shot", "s12a_drones", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var focus := mid_w + Vector3(lerpf(2.5, -1.5, u), 5.6, 0.0)
		var eye := mid_w + Vector3(lerpf(-6.5, -4.5, u), lerpf(4.8, 3.8, u), lerpf(11.0, 9.2, u))
		cam.spectator.set_pose(cam, eye, focus)
		if f == 12 or f == 32 or f == 54:
			world.effects.fire_shot(
				WorldSpace.to_world(cram.pos),
				mid_w + Vector3(2.2, 6.2, -0.5),
				6.2,
				EntityDef.Warhead.BULLET,
				0.5,
				1.6,
				Vector3.INF,
				0
			)
		elif f == 42:
			world.effects.blast(mid_w + Vector3(2.0, 6.0, -0.5), false, 0.0)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s12a_drones", f, total)


static func _s12b_ew_jam(host: SceneTree, main: Node) -> void:
	# WHY: open desert airbase apron keeps Krasukha EW dish & cyan jamming dome 100% unobstructed.
	var ctx: Dictionary = host.call("start_match", main, "desert", "airbase", 52, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var mid := Vector2i(48, 46)
	var ew: Entity = sim.spawn_unit("ew_truck", 1, host.call("walkable", sim, mid))
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, mid + Vector2i(-3, 2)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, mid + Vector2i(3, 2)))
	ew.facing = Vector2i(-600, 800)
	t90.facing = Vector2i(-Fx.ONE, 200)
	pan.facing = Vector2i(-700, 700)
	SimEw.toggle_deploy(sim, ew)
	var r1: Entity = sim.spawn_unit("reaper", 0, mid + Vector2i(-6, -2))
	var r2: Entity = sim.spawn_unit("reaper", 0, mid + Vector2i(-4, 3))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, [r1.id, r2.id], mid))
	await host.call("warmup_sim", game, 6)
	var ew_w := WorldSpace.to_world(ew.pos)
	cam.set_spectator(true)
	cam.camera.fov = 44.0
	var total := 90
	host.call("begin_shot", "s12b_ew_jam", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var ang := lerpf(-0.48, 0.32, host.call("smooth", u) as float)
		var eye := ew_w + Vector3(sin(ang) * 15.0, lerpf(7.8, 5.8, u), cos(ang) * 15.0)
		cam.spectator.set_pose(cam, eye, ew_w + Vector3(0.0, 1.8, 0.0))
		await host.call("tick_record_frame", "s12b_ew_jam", f, total)
