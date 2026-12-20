## Act III Part 1 shot choreography (28-48 s: Bridge Assault, Ridge Push, HIMARS, Arty & F-35).
extends RefCounted


## Dispatches Act III Part 1 shots by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s05_bridge_assault":
			await _s05_bridge_assault(host, main)
		"s06_armor_ridge_mid":
			await _s06_armor_ridge_mid(host, main)
		"s07_himars_barrage":
			await _s07_himars_barrage(host, main)
		"s08_arty_impact":
			await _s08_arty_impact(host, main)
		"s09_f35_run":
			await _s09_f35_run(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


static func _s05_bridge_assault(host: SceneTree, main: Node) -> void:
	# WHY: 28-33 s strategic-to-mid push across the modular concrete river bridge with battle scars.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 105, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.CINEMATIC_CAPTURE, false)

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
	host.call(
		"seed_battle_scars",
		world,
		[[br_w + Vector3(8.5, 0.0, -5.0), 5.5], [br_w + Vector3(-7.0, 0.0, 6.5), 4.6]],
		[["ifv", br_w + Vector3(8.8, 0.0, -5.6), 1.9]],
		[[br_w + Vector3(9.0, 0.0, -5.4), 1.2]]
	)
	cam.set_spectator(false)
	var total := 300
	host.call("begin_shot", "s05_bridge_assault", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		cam.focus(br_w + Vector3(lerpf(-9.0, 7.5, su), 0.0, lerpf(7.0, -4.5, su)))
		cam.set_zoom(lerpf(40.0, 28.0, su), true)
		cam.set_yaw_deg(lerpf(-10.0, 12.0, su), true)
		if f == 120:
			host.call("grounded_impact", world, br_w + Vector3(7.0, 0.0, -3.5), false)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s05_bridge_assault", f, total)


static func _s06_armor_ridge_mid(host: SceneTree, main: Node) -> void:
	# WHY: 33-37 s mid-tactical combined-arms push on open rolling meadow framed by far conifers.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 106, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var pass_c := Vector2i(56, 62)
	var us_ids: Array[int] = []
	var ru_ids: Array[int] = []
	var keep: Array[Entity] = []
	var us_list: Array[Array] = [
		["abrams", Vector2i(-5, 3)],
		["abrams", Vector2i(-3, 5)],
		["ifv", Vector2i(-6, 0)],
		["ifv", Vector2i(-2, 7)],
		["rifleman", Vector2i(-1, 3)],
		["rocket_soldier", Vector2i(-4, 6)],
	]
	for s: Array in us_list:
		var u := sim.spawn_unit(
			str(s[0]), 0, host.call("walkable", sim, pass_c + (s[1] as Vector2i))
		)
		u.facing = Vector2i(900, -420)
		us_ids.append(u.id)
		keep.append(u)
	var ru_t1: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, pass_c + Vector2i(6, -3))
	)
	var ru_t2: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, pass_c + Vector2i(8, -1))
	)
	var ru_bmp: Entity = sim.spawn_unit(
		"ifv", 1, host.call("walkable", sim, pass_c + Vector2i(5, -5))
	)
	for r: Entity in [ru_t1, ru_t2, ru_bmp]:
		r.facing = Vector2i(-900, 420)
		ru_ids.append(r.id)
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, us_ids, pass_c + Vector2i(9, -4)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, ru_ids, pass_c + Vector2i(-5, 4)))
	await host.call("warmup_sim", game, 16)

	var p_w := WorldSpace.cell_center(pass_c)
	host.call(
		"seed_battle_scars",
		world,
		[[p_w + Vector3(3.0, 0.0, -1.8), 5.2], [p_w + Vector3(-2.4, 0.0, 3.0), 4.4]],
		[["t90m", p_w + Vector3(4.5, 0.0, -3.2), 2.1]],
		[[p_w + Vector3(4.8, 0.0, -3.0), 1.25]]
	)
	cam.set_spectator(true)
	cam.camera.fov = 40.0
	var total := 240
	host.call("begin_shot", "s06_armor_ridge_mid", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var focus := p_w + Vector3(lerpf(-4.0, 4.8, su), 1.3, lerpf(3.2, -2.0, su))
		var dist := lerpf(21.5, 15.0, su)
		var ang := lerpf(0.55, 0.12, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(11.8, 6.8, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 95 and not ru_bmp.dead:
			host.call("grounded_impact", world, WorldSpace.to_world(ru_bmp.pos), true)
			sim.damage(ru_bmp, 9999)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s06_armor_ridge_mid", f, total)


static func _s07_himars_barrage(host: SceneTree, main: Node) -> void:
	# WHY: 37-41 s close low Temperate HIMARS ripple launch filling frame with flash, smoke & rockets.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 107, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	# WHY: open eastern meadow (58, 57) has zero foreground pines occluding the HIMARS launcher.
	var base := Vector2i(58, 57)
	var h1: Entity = sim.spawn_unit("rocket_artillery", 0, host.call("walkable", sim, base))
	var h2: Entity = sim.spawn_unit(
		"rocket_artillery", 0, host.call("walkable", sim, base + Vector2i(3, -2))
	)
	var jltv: Entity = sim.spawn_unit(
		"scout_car", 0, host.call("walkable", sim, base + Vector2i(-3, 2))
	)
	var target: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, base + Vector2i(14, -14))
	)
	h1.facing = Vector2i(740, -670)
	h2.facing = Vector2i(740, -670)
	jltv.facing = Vector2i(780, -620)
	var cmd := Command.make(Command.Type.ATTACK, 0, [h1.id, h2.id])
	cmd.target_id = target.id
	sim.issue(cmd)
	await host.call("warmup_sim", game, 6)

	var p1 := WorldSpace.to_world(h1.pos)
	var p2 := WorldSpace.to_world(h2.pos)
	var t_world := WorldSpace.to_world(target.pos)
	host.call(
		"seed_battle_scars",
		world,
		[[p1 + Vector3(-2.6, 0.0, 2.2), 4.4]],
		[],
		[[p1 + Vector3(-3.0, 0.0, 2.5), 1.1]]
	)
	await host.call("step_frames", 8)

	cam.set_spectator(true)
	cam.camera.fov = 34.0
	var total := 240
	host.call("begin_shot", "s07_himars_barrage", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var tilt_u: float = host.call("smooth", clampf((u - 0.68) / 0.32, 0.0, 1.0))
		var eye := p1 + Vector3(lerpf(-3.8, -5.0, su), lerpf(1.60, 2.05, su), lerpf(5.0, 6.1, su))
		var look := (
			p1
			+ Vector3(
				lerpf(0.8, 5.2, tilt_u) + lerpf(0.0, 1.0, su),
				lerpf(1.60, 5.4, tilt_u),
				lerpf(-0.6, -4.6, tilt_u)
			)
		)
		cam.spectator.set_pose(cam, eye, look)
		if f == 18 or f == 56 or f == 98 or f == 142:
			var pod_exit := p1 + Vector3(0.65, 2.35, -0.60)
			var backblast := p1 + Vector3(-1.3, 1.0, 1.3)
			var sky_pt := pod_exit + Vector3(14.0, 11.5, -13.0)
			world.effects.blast(pod_exit, false, 0.14)
			world.effects.combat_vfx.spawn_smoke_screen(backblast, 1.25)
			world.effects.fire_shot(
				pod_exit, sky_pt, 12.0, EntityDef.Warhead.MISSILE, 0.1, 2.35, pod_exit, 0, true
			)
			world.effects.artillery_shot(pod_exit, t_world + Vector3(-1.5, 0, 0), true, true)
		elif f == 36 or f == 78 or f == 120:
			var pod2 := p2 + Vector3(0.65, 2.35, -0.60)
			var sky2 := pod2 + Vector3(14.0, 11.5, -13.0)
			world.effects.blast(pod2, false, 0.12)
			world.effects.combat_vfx.spawn_smoke_screen(p2 + Vector3(-1.2, 1.0, 1.2), 1.15)
			world.effects.fire_shot(
				pod2, sky2, 12.0, EntityDef.Warhead.MISSILE, 0.1, 2.35, pod2, 0, true
			)
			world.effects.artillery_shot(pod2, t_world + Vector3(1.5, 0, -1.5), true, true)
		await host.call("tick_record_frame", "s07_himars_barrage", f, total)


static func _s08_arty_impact(host: SceneTree, main: Node) -> void:
	# WHY: 41-44.5 s unobstructed open-field artillery impact leaving dark smoke & charred T-90M.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 108, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(58, 56)
	var t1: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, zone + Vector2i(-2, 1)))
	var t2: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, zone + Vector2i(2, -1)))
	var bmp: Entity = sim.spawn_unit("ifv", 1, host.call("walkable", sim, zone + Vector2i(0, 3)))
	var rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, zone + Vector2i(-3, -2))
	)
	for u: Entity in [t1, t2, bmp, rif]:
		u.facing = Vector2i(-800, 500)
	sim.issue(Command.make(Command.Type.MOVE, 1, [t1.id, t2.id, bmp.id], zone + Vector2i(-7, 5)))
	await host.call("warmup_sim", game, 8)

	var z_w := WorldSpace.cell_center(zone)
	var launch_from := z_w + Vector3(-28.0, 1.8, 18.0)
	host.call(
		"seed_battle_scars",
		world,
		[[z_w + Vector3(-4.2, 0.0, 2.2), 4.8]],
		[],
		[[z_w + Vector3(-4.5, 0.0, 2.4), 1.0]]
	)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 210
	host.call("begin_shot", "s08_arty_impact", total)
	for f: int in total:
		Engine.time_scale = 0.58 if f >= 68 and f <= 145 else 1.0
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var focus := z_w + Vector3(lerpf(-1.0, 2.4, su), lerpf(1.6, 1.3, su), lerpf(0.8, -0.6, su))
		var eye := (
			focus + Vector3(lerpf(-10.5, -7.8, su), lerpf(5.8, 3.2, su), lerpf(10.0, 7.6, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 4:
			world.effects.artillery_shot(launch_from, z_w + Vector3(-2.4, 0.0, 1.0), false, true)
		elif f == 16:
			world.effects.artillery_shot(launch_from, z_w + Vector3(2.4, 0.0, -1.2), false, true)
		elif f == 28:
			world.effects.artillery_shot(launch_from, z_w + Vector3(0.4, 0.0, 2.6), false, true)
		elif f == 66:
			host.call("grounded_impact", world, WorldSpace.to_world(t1.pos), true)
			if not t1.dead:
				sim.damage(t1, 9999)
		elif f == 86:
			host.call("grounded_impact", world, WorldSpace.to_world(bmp.pos), true)
			if not bmp.dead:
				sim.damage(bmp, 9999)
		elif f == 112:
			host.call("grounded_impact", world, z_w + Vector3(3.0, 0.0, -1.5), false)
		await host.call("tick_record_frame", "s08_arty_impact", f, total)


static func _s09_f35_run(host: SceneTree, main: Node) -> void:
	# WHY: 44.5-48 s low tight Temperate oil-terminal F-35A strike past a burning foreground wreck.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "oil_terminal", 109, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var af: Entity = host.call("place_clear", sim, "airfield", 0, Vector2i(28, 56))
	var dep: Entity = host.call("place_clear", sim, "war_factory", 1, Vector2i(48, 56))
	host.call("place_clear", sim, "bunker", 1, Vector2i(45, 55))
	host.call("place_clear", sim, "power_plant", 1, Vector2i(52, 56))
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, Vector2i(47, 59)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, Vector2i(51, 59)))
	t90.facing = Vector2i(-Fx.ONE, 0)
	pan.facing = Vector2i(-Fx.ONE, 0)
	var f1: Entity = sim.spawn_unit("f35", 0, Vector2i(36, 56))
	var f2: Entity = sim.spawn_unit("f35", 0, Vector2i(33, 58))
	for j: Entity in [f1, f2]:
		j.home_id = af.id
		j.ammo = 2
		j.facing = Vector2i(Fx.ONE, 0)
		j.air_state = Entity.AirState.OUTBOUND
		j.target_id = dep.id
		j.order = Entity.Order.ATTACK
	await host.call("warmup_sim", game, 2)

	var target_w := WorldSpace.to_world(dep.pos)
	# WHY: foreground burning T-90M wreck & smoke ground the Temperate oil-terminal F-35 strike.
	var cr := [
		[target_w + Vector3(-5.8, 0.0, 4.8), 5.0],
		[target_w + Vector3(3.2, 0.0, -2.5), 4.6],
	]
	var wr := [["t90m", target_w + Vector3(-6.4, 0.0, 5.2), 1.3]]
	var sm := [
		[target_w + Vector3(-6.0, 0.0, 5.0), 1.35],
		[target_w + Vector3(3.6, 0.0, -3.0), 1.2],
	]
	host.call("seed_battle_scars", world, cr, wr, sm)
	await host.call("step_frames", 10)

	cam.set_spectator(true)
	cam.camera.fov = 34.0
	var total := 210
	host.call("begin_shot", "s09_f35_run", total)
	for f: int in total:
		Engine.time_scale = 0.50 if f >= 88 and f <= 158 else 1.0
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var jp := WorldSpace.lerp_world(f1.prev_pos, f1.pos, game.alpha) + Vector3(0.0, 5.6, 0.0)
		var focus := jp.lerp(target_w + Vector3(0.5, 2.0, 0.0), smoothstep(0.05, 0.56, u))
		var e_off := Vector3(lerpf(-13.8, -8.8, su), lerpf(2.6, 3.2, su), lerpf(11.6, 9.2, su))
		var eye := target_w + e_off
		cam.spectator.set_pose(cam, eye, focus)
		if f == 52:
			world.effects.fire_shot(
				WorldSpace.to_world(pan.pos),
				jp,
				6.4,
				EntityDef.Warhead.MISSILE,
				0.6,
				1.3,
				Vector3.INF,
				1
			)
		elif f == 90:
			host.call("grounded_impact", world, target_w + Vector3(-1.4, 0.0, 0.5), true)
			world.effects.combat_vfx.spawn_smoke_screen(target_w + Vector3(-1.0, 2.2, 0.4), 1.45)
		elif f == 106:
			host.call("grounded_impact", world, target_w + Vector3(2.2, 0.0, -1.2), true)
			world.effects.combat_vfx.spawn_smoke_screen(target_w + Vector3(2.0, 3.0, -1.0), 1.5)
			if not dep.dead:
				sim.damage(dep, 9999)
		await host.call("tick_record_frame", "s09_f35_run", f, total)
