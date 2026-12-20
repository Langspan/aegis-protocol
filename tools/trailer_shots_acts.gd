## Acts I-II shot choreography (0-12 s Cold Open, 12-28 s Strategic View Introduction).
extends RefCounted


## Dispatches Acts I-II shots by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s01a_cold_establish":
			await _s01a_cold_establish(host, main)
		"s01b_cold_contact":
			await _s01b_cold_contact(host, main)
		"s02_base_pullback":
			await _s02_base_pullback(host, main)
		"s03_oil_convoy":
			await _s03_oil_convoy(host, main)
		"s04_command_ui":
			await _s04_command_ui(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


static func _s01a_cold_establish(host: SceneTree, main: Node) -> void:
	# WHY: 0-6 s cold open — overcast temperate atmosphere, no UI, lived-in scarred battlefield.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 101, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	# WHY: open clearing (21, 69) has zero stray foreground trees or wells in frame.
	var zone := Vector2i(21, 69)
	var ab: Entity = sim.spawn_unit("abrams", 0, host.call("walkable", sim, zone + Vector2i(-4, 2)))
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, zone + Vector2i(-7, -1)))
	var rif: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, zone + Vector2i(-3, 5))
	)
	ab.vet_rank = 1
	ab.facing = Vector2i(940, -340)
	brad.facing = Vector2i(940, -340)
	rif.facing = Vector2i(940, -340)
	sim.issue(Command.make(Command.Type.MOVE, 0, [ab.id, brad.id, rif.id], zone + Vector2i(6, -3)))

	var z_w := WorldSpace.cell_center(zone)
	await host.call("warmup_sim", game, 6)
	host.call(
		"seed_battle_scars",
		world,
		[[z_w + Vector3(3.6, 0.0, -2.4), 5.6], [z_w + Vector3(-2.5, 0.0, -4.5), 4.2]],
		[["t90m", z_w + Vector3(4.2, 0.0, -2.8), 2.4]],
		[[z_w + Vector3(4.4, 0.0, -3.0), 1.3], [z_w + Vector3(-4.0, 0.0, -5.0), 1.2]]
	)
	await host.call("step_frames", 18)

	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 360
	host.call("begin_shot", "s01a_cold_establish", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var ab_p := WorldSpace.lerp_world(ab.prev_pos, ab.pos, game.alpha)
		var focus := (
			ab_p + Vector3(lerpf(1.8, 0.6, su), lerpf(1.3, 1.05, su), lerpf(-0.9, -0.3, su))
		)
		var dist := lerpf(14.5, 7.6, su)
		var ang := lerpf(0.54, 0.16, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(6.2, 2.1, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		await host.call("tick_record_frame", "s01a_cold_establish", f, total)


static func _s01b_cold_contact(host: SceneTree, main: Node) -> void:
	# WHY: 6-12 s cold open payoff — continues motion from s01a into unobstructed 120mm kill.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 101, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(19, 68)
	var ab: Entity = sim.spawn_unit("abrams", 0, host.call("walkable", sim, zone + Vector2i(-2, 1)))
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, zone + Vector2i(-5, 3)))
	var bunker: Entity = host.call("place_clear", sim, "bunker", 1, zone + Vector2i(4, -3))
	var ru_t90: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, zone + Vector2i(5, -1))
	)
	ab.vet_rank = 1
	ab.facing = Vector2i(940, -340)
	brad.facing = Vector2i(940, -340)
	ru_t90.facing = Vector2i(-920, 380)
	sim.issue(Command.make(Command.Type.MOVE, 0, [ab.id, brad.id], zone + Vector2i(1, 0)))

	var ab_w := WorldSpace.to_world(ab.pos)
	var bk_w := WorldSpace.to_world(bunker.pos)
	var t90_w := WorldSpace.to_world(ru_t90.pos)
	await host.call("warmup_sim", game, 6)
	host.call(
		"seed_battle_scars",
		world,
		[[ab_w + Vector3(3.2, 0.0, -2.5), 4.6]],
		[],
		[[ab_w + Vector3(4.2, 0.0, -4.4), 1.15]]
	)
	await host.call("step_frames", 12)

	cam.set_spectator(true)
	cam.camera.fov = 36.0
	var total := 360
	host.call("begin_shot", "s01b_cold_contact", total)
	for f: int in total:
		Engine.time_scale = 0.42 if f >= 185 and f <= 285 else 1.0
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var cur_ab := WorldSpace.lerp_world(ab.prev_pos, ab.pos, game.alpha)
		var focus := cur_ab.lerp(t90_w, smoothstep(0.35, 0.85, su) * 0.45) + Vector3(0.4, 1.15, 0.0)
		var ang := lerpf(0.32, -0.36, su)
		var dist := lerpf(6.0, 4.6, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(1.45, 0.88, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 120:
			var aim_cmd := Command.make(Command.Type.ATTACK, 0, [ab.id])
			aim_cmd.target_id = ru_t90.id
			sim.issue(aim_cmd)
		elif f == 180:
			world.effects.fire_shot(
				cur_ab, t90_w, 0.9, EntityDef.Warhead.ARMOR_PIERCING, 1.5, 1.25, Vector3.INF, 0
			)
		elif f == 192:
			host.call("grounded_impact", world, t90_w, true)
			if not ru_t90.dead:
				sim.damage(ru_t90, 9999)
		elif f == 224:
			host.call("grounded_impact", world, bk_w, false)
			if not bunker.dead:
				sim.damage(bunker, 9999)
		host.call("keep_alive", [ab, brad] as Array[Entity])
		await host.call("tick_record_frame", "s01b_cold_contact", f, total)


static func _s02_base_pullback(host: SceneTree, main: Node) -> void:
	# WHY: Dual-Scale Move #1 (Close 8 m -> Strategic 40 m) via real RtsCamera zoom_t curve.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 102, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var pi: PlayerInput = ctx["pi"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	# WHY: base on open clearing (20, 66) keeps zero pumpjacks in frame during the 8 m -> 40 m pull.
	var origin := Vector2i(20, 66)
	var mcv: Entity = sim.spawn_unit("mcv", 0, host.call("walkable", sim, origin + Vector2i(-1, 1)))
	mcv.facing = Vector2i(Fx.ONE, -200)
	sim.issue(Command.make(Command.Type.MOVE, 0, [mcv.id], origin))
	_place_batch(
		host,
		sim,
		origin,
		[
			["power_plant", -5, -2],
			["power_plant", -5, 2],
			["radar", -1, -5],
			["barracks", -1, 5],
			["guard_turret", 9, -3],
		]
	)
	var ref: Entity = host.call("place_clear", sim, "refinery", 0, origin + Vector2i(4, -2))
	var wf: Entity = host.call("place_clear", sim, "war_factory", 0, origin + Vector2i(4, 3))
	var ab: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, wf.cell + Vector2i(1, 3))
	)
	var brad: Entity = sim.spawn_unit(
		"ifv", 0, host.call("walkable", sim, wf.cell + Vector2i(4, 2))
	)
	var rif: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, origin + Vector2i(2, 6))
	)
	sim.players[0].credits = 6500
	SimEconomy.refresh_owned(sim)
	for def_id: String in ["abrams", "rifleman"]:
		var q := Command.make(Command.Type.QUEUE, 0)
		q.def_id = def_id
		sim.issue(q)
	await host.call("warmup_sim", game, 6)

	var mcv_start_w := WorldSpace.to_world(mcv.pos)
	var base_w := WorldSpace.cell_center(origin + Vector2i(2, -1))
	pi.visible = true
	cam.set_spectator(false)
	cam.focus(mcv_start_w)
	cam.set_zoom(8.0, true)
	cam.set_yaw_deg(-18.0, true)
	var total := 360
	host.call("begin_shot", "s02_base_pullback", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		if f == 56 and not mcv.dead:
			sim.issue(Command.make(Command.Type.DEPLOY, 0, [mcv.id]))
		elif f == 88 and not mcv.dead:
			sim.issue(Command.make(Command.Type.DEPLOY, 0, [mcv.id]))
		elif f == 125:
			sim.issue(
				Command.make(
					Command.Type.MOVE, 0, [ab.id, brad.id, rif.id], origin + Vector2i(13, -7)
				)
			)
			var t0: Entity = sim.spawn_unit(
				"tanker", 0, host.call("walkable", sim, ref.cell + Vector2i(2, -2))
			)
			sim.issue(Command.make(Command.Type.HARVEST, 0, [t0.id], Vector2i(22, 82)))
		# WHY: exponential pullback 8.0 m -> 40.0 m smoothly sweeps zoom_t from 0.11 to 1.00.
		var zoom_m := (
			8.0 * pow(40.0 / 8.0, host.call("smooth", clampf((u - 0.12) / 0.84, 0.0, 1.0)))
		)
		cam.focus(mcv_start_w.lerp(base_w + Vector3(3.0, 0.0, -2.0), su))
		cam.set_yaw_deg(lerpf(-18.0, 4.0, su), true)
		cam.set_zoom(zoom_m, true)
		await host.call("tick_record_frame", "s02_base_pullback", f, total)


static func _s03_oil_convoy(host: SceneTree, main: Node) -> void:
	# WHY: the ONE intentional oil-economy beat in the trailer (nodding pumpjacks, refinery, tankers).
	var ctx: Dictionary = host.call("start_match", main, "temperate", "oil_terminal", 103, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))
	var ref: Entity = host.call("place_clear", sim, "refinery", 0, Vector2i(41, 48))
	host.call("place_clear", sim, "power_plant", 0, Vector2i(37, 48))
	host.call("place_clear", sim, "guard_turret", 0, Vector2i(42, 43))
	host.call("place_clear", sim, "oil_derrick", 0, Vector2i(46, 43))
	var wells: Array[Vector2i] = host.call("wells_near", sim.map, Vector2i(47, 47), 6)
	var w0 := wells[0] if wells.size() > 0 else Vector2i(47, 47)
	var w1 := wells[1] if wells.size() > 1 else Vector2i(49, 48)
	var w2 := wells[2] if wells.size() > 2 else Vector2i(46, 49)
	var t0: Entity = sim.spawn_unit("tanker", 0, host.call("walkable", sim, w0 + Vector2i(-1, 0)))
	var t1: Entity = sim.spawn_unit(
		"tanker", 0, host.call("walkable", sim, ref.cell + Vector2i(3, 1))
	)
	var t2: Entity = sim.spawn_unit("tanker", 0, host.call("walkable", sim, w2 + Vector2i(-2, 1)))
	var esc: Entity = sim.spawn_unit("scout_car", 0, host.call("walkable", sim, Vector2i(44, 51)))
	esc.facing = Vector2i(Fx.ONE, -250)
	sim.issue(Command.make(Command.Type.HARVEST, 0, [t0.id], w0))
	sim.issue(Command.make(Command.Type.HARVEST, 0, [t1.id], w1))
	sim.issue(Command.make(Command.Type.HARVEST, 0, [t2.id], w2))
	sim.issue(Command.make(Command.Type.MOVE, 0, [esc.id], Vector2i(50, 48)))
	await host.call("warmup_sim", game, 24)

	var mid_w := WorldSpace.cell_center(Vector2i(45, 47))
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 270
	host.call("begin_shot", "s03_oil_convoy", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var focus := mid_w + Vector3(lerpf(-2.0, 3.8, su), 1.6, lerpf(1.2, -1.0, su))
		var eye := (
			focus + Vector3(lerpf(-10.5, -14.0, su), lerpf(10.5, 14.2, su), lerpf(12.0, 14.5, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		await host.call("tick_record_frame", "s03_oil_convoy", f, total)


static func _s04_command_ui(host: SceneTree, main: Node) -> void:
	# WHY: kept & upgraded intentional strategic UI beat — 40 m -> 36 m, zero foreground pumpjacks.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 104, true)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sidebar: Sidebar = ctx["sidebar"]
	var hud: Hud = ctx["hud"]
	var pi: PlayerInput = ctx["pi"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var base := Vector2i(20, 70)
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
	sim.issue(Command.make(Command.Type.HARVEST, 0, [tk.id], Vector2i(34, 78)))
	sim.players[0].credits = 5400
	SimEconomy.refresh_owned(sim)
	for def_id: String in ["abrams", "ifv", "rifleman"]:
		var q := Command.make(Command.Type.QUEUE, 0)
		q.def_id = def_id
		sim.issue(q)
	await host.call("warmup_sim", game, 32)

	var base_w := WorldSpace.to_world(cy.pos) + Vector3(5.0, 0.0, -5.5)
	cam.set_spectator(false)
	cam.focus(base_w)
	cam.set_zoom(40.0, true)
	cam.set_yaw_deg(-4.0, true)
	sidebar.visible = true
	hud.visible = true
	pi.visible = true
	sidebar.select_tab(3)
	pi.select([ab1.id, ab2.id, brad.id, msh.id])
	hud.say("Armored task force moving to river crossing.")
	var card: BuildDetailCard = sidebar.detail_card()
	var total := 330
	host.call("begin_shot", "s04_command_ui", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		cam.focus(base_w.lerp(base_w + Vector3(8.5, 0.0, -8.5), su))
		cam.set_zoom(lerpf(40.0, 36.0, su), true)
		cam.set_yaw_deg(lerpf(-4.0, 6.0, su), true)
		if f == 32:
			card.on_item_hovered("abrams", false, game.local_state())
		elif f == 105:
			var ids: Array[int] = [ab1.id, ab2.id, brad.id, msh.id, rif.id, heli.id]
			sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, ids, base + Vector2i(16, -20)))
		elif f == 240:
			card.clear_card()
		await host.call("tick_record_frame", "s04_command_ui", f, total)


static func _place_batch(host: SceneTree, sim: Sim, origin: Vector2i, specs: Array) -> void:
	for s: Array in specs:
		host.call("place_clear", sim, str(s[0]), 0, origin + Vector2i(int(s[1]), int(s[2])))
