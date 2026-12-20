## Escalation shot choreography (Act IV: hot drops, HIMARS, F-35, SAMs, drones & EW).
extends RefCounted


## Dispatches Act IV escalation shots by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s08a_blackhawk_drop":
			await _s08a_blackhawk_drop(host, main)
		"s08b_mi8_drop":
			await _s08b_mi8_drop(host, main)
		"s09a_himars_launch":
			await _s09a_himars_launch(host, main)
		"s09b_himars_impact":
			await _s09b_himars_impact(host, main)
		"s10_f35_strike":
			await _s10_f35_strike(host, main)
		"s11_air_defense":
			await _s11_air_defense(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


static func _s08a_blackhawk_drop(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 11, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var lz := Vector2i(44, 52)
	var hawk: Entity = host.call(
		"spawn_loaded_heli", sim, 0, lz + Vector2i(-8, 4), Vector2i(Fx.ONE, -300)
	)
	var mi8: Entity = host.call(
		"spawn_loaded_heli", sim, 1, lz + Vector2i(10, -4), Vector2i(-Fx.ONE, 220)
	)
	var abrams: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, lz + Vector2i(-6, 5))
	)
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, lz + Vector2i(-5, -3)))
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, lz + Vector2i(9, -2)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, lz + Vector2i(11, 3)))
	var ru_rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, lz + Vector2i(7, 2))
	)
	abrams.facing = Vector2i(Fx.ONE, -150)
	t90.facing = Vector2i(-Fx.ONE, 150)
	sim.issue(Command.make(Command.Type.HOT_DROP, 0, [hawk.id], lz))
	sim.issue(Command.make(Command.Type.HOT_DROP, 1, [mi8.id], lz + Vector2i(6, -3)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, [abrams.id, brad.id], lz + Vector2i(8, 0)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, [t90.id, ru_rif.id], lz + Vector2i(-4, 1)))
	var aa := Command.make(Command.Type.ATTACK, 1, [pan.id])
	aa.target_id = hawk.id
	sim.issue(aa)
	var lz_w := WorldSpace.cell_center(lz)
	await host.call("warmup_sim", game, 26)
	world.effects.combat_vfx.spawn_smoke_screen(lz_w + Vector3(2.8, 0.0, -1.6), 1.2)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var keep: Array[Entity] = [hawk, mi8, abrams, t90, pan]
	var total := 180
	host.call("begin_shot", "s08a_blackhawk_drop", total)
	for f: int in total:
		Engine.time_scale = 0.55 if f >= 68 and f <= 135 else 1.0
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var hp := WorldSpace.lerp_world(hawk.prev_pos, hawk.pos, game.alpha)
		var focus := hp.lerp(lz_w, 0.35) + Vector3(0.4, 1.55, 0.0)
		var ang := lerpf(0.55, -0.25, su)
		var dist := lerpf(8.8, 6.2, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(2.3, 1.4, u), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		world.effects.rotor_wash.pulse(hawk.id, hp, 1.35)
		if f == 24 or f == 92:
			world.effects.combat_vfx.spawn_flares(
				hp + Vector3(0.0, 2.5, 0.0), Vector3(1.0, 0.0, -0.2)
			)
		elif f == 46:
			world.effects.fire_shot(
				WorldSpace.to_world(pan.pos),
				hp + Vector3(0.4, 2.3, -0.4),
				2.3,
				EntityDef.Warhead.MISSILE,
				0.6,
				1.3,
				Vector3.INF,
				1
			)
		elif f == 112:
			world.effects.blast(lz_w + Vector3(5.6, 0.0, -2.5), true, 0.0)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s08a_blackhawk_drop", f, total)


static func _s08b_mi8_drop(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "temperate", "ridge_line", 14, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var lz := Vector2i(50, 44)
	var mi8: Entity = host.call(
		"spawn_loaded_heli", sim, 1, lz + Vector2i(7, -3), Vector2i(-Fx.ONE, 200)
	)
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, lz + Vector2i(5, 4)))
	var bmp: Entity = sim.spawn_unit("ifv", 1, host.call("walkable", sim, lz + Vector2i(6, -5)))
	var us_msh: Entity = sim.spawn_unit(
		"mshorad", 0, host.call("walkable", sim, lz + Vector2i(-9, 2))
	)
	var us_rif: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, lz + Vector2i(-7, -1))
	)
	sim.issue(Command.make(Command.Type.HOT_DROP, 1, [mi8.id], lz))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, [t90.id, bmp.id], lz + Vector2i(-8, 1)))
	sim.issue(
		Command.make(Command.Type.ATTACK_MOVE, 0, [us_msh.id, us_rif.id], lz + Vector2i(4, 0))
	)
	var lz_w := WorldSpace.cell_center(lz)
	await host.call("warmup_sim", game, 28)
	world.effects.combat_vfx.spawn_smoke_screen(lz_w + Vector3(-2.5, 0.0, 1.5), 1.1)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var keep: Array[Entity] = [mi8, t90, bmp, us_msh]
	var total := 90
	host.call("begin_shot", "s08b_mi8_drop", total)
	for f: int in total:
		Engine.time_scale = 0.7
		var u := float(f) / float(total - 1)
		var mp := WorldSpace.lerp_world(mi8.prev_pos, mi8.pos, game.alpha)
		var focus := mp + Vector3(0.0, 1.4, 0.0)
		var eye := focus + Vector3(lerpf(-4.2, -5.6, u), lerpf(1.2, 1.7, u), lerpf(4.0, 2.8, u))
		cam.spectator.set_pose(cam, eye, focus)
		world.effects.rotor_wash.pulse(mi8.id, mp, 1.25)
		if f == 12:
			world.effects.combat_vfx.spawn_flares(
				mp + Vector3(0.0, 2.4, 0.0), Vector3(-1.0, 0.0, 0.25)
			)
		elif f == 42:
			world.effects.blast(lz_w + Vector3(-4.5, 0.0, 2.0), true, 0.0)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s08b_mi8_drop", f, total)


static func _s09a_himars_launch(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "ridge_line", 21, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var base := Vector2i(23, 62)
	var h1: Entity = sim.spawn_unit("rocket_artillery", 0, host.call("walkable", sim, base))
	var h2: Entity = sim.spawn_unit(
		"rocket_artillery", 0, host.call("walkable", sim, base + Vector2i(3, 1))
	)
	var jltv: Entity = sim.spawn_unit(
		"scout_car", 0, host.call("walkable", sim, base + Vector2i(-3, 2))
	)
	var target: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, base + Vector2i(14, -10))
	)
	h1.facing = Vector2i(820, -570)
	h2.facing = Vector2i(820, -570)
	jltv.facing = Vector2i(700, -700)
	var cmd := Command.make(Command.Type.ATTACK, 0, [h1.id, h2.id])
	cmd.target_id = target.id
	sim.issue(cmd)
	await host.call("warmup_sim", game, 6)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var p1 := WorldSpace.to_world(h1.pos)
	var p2 := WorldSpace.to_world(h2.pos)
	var mid := p1.lerp(p2, 0.50) + Vector3(0.0, 1.4, 0.0)
	var t_world := WorldSpace.to_world(target.pos)
	var total := 90
	host.call("begin_shot", "s09a_himars_launch", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var eye := mid + Vector3(lerpf(-5.2, -3.6, su), lerpf(1.2, 2.2, su), lerpf(5.8, 6.4, su))
		cam.spectator.set_pose(
			cam, eye, mid + Vector3(lerpf(0.2, 2.2, su), lerpf(0.6, 2.8, su), -1.0)
		)
		if f == 6 or f == 20 or f == 34:
			world.effects.artillery_shot(
				p1 + Vector3(0.0, 2.2, 0.0), t_world + Vector3(0, 0, -2), true, true
			)
		elif f == 13 or f == 27 or f == 41:
			world.effects.artillery_shot(
				p2 + Vector3(0.0, 2.2, 0.0), t_world + Vector3(3, 0, 2), true, true
			)
		await host.call("tick_record_frame", "s09a_himars_launch", f, total)


static func _s09b_himars_impact(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "ridge_line", 21, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var zone := Vector2i(47, 46)
	var t1: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, zone + Vector2i(-2, 1)))
	var t2: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, zone + Vector2i(2, -1)))
	var bmp: Entity = sim.spawn_unit("ifv", 1, host.call("walkable", sim, zone + Vector2i(0, 3)))
	var rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, zone + Vector2i(-3, -2))
	)
	for u: Entity in [t1, t2, bmp, rif]:
		u.facing = Vector2i(-800, 500)
	sim.issue(Command.make(Command.Type.MOVE, 1, [t1.id, t2.id, bmp.id], zone + Vector2i(-8, 6)))
	await host.call("warmup_sim", game, 8)
	var z_w := WorldSpace.cell_center(zone)
	var launch_from := z_w + Vector3(-28.0, 1.5, 20.0)
	cam.set_spectator(true)
	cam.camera.fov = 40.0
	var total := 90
	host.call("begin_shot", "s09b_himars_impact", total)
	for f: int in total:
		Engine.time_scale = 0.65 if f >= 34 and f <= 72 else 1.0
		var u := float(f) / float(total - 1)
		var eye := z_w + Vector3(lerpf(-9.5, -11.5, u), lerpf(4.6, 3.8, u), lerpf(10.5, 8.2, u))
		cam.spectator.set_pose(cam, eye, z_w + Vector3(0.5, 1.0, 0.0))
		if f == 2:
			world.effects.artillery_shot(launch_from, z_w + Vector3(-2.5, 0.0, 1.2), true, true)
		elif f == 12:
			world.effects.artillery_shot(launch_from, z_w + Vector3(2.8, 0.0, -1.6), true, true)
		elif f == 22:
			world.effects.artillery_shot(launch_from, z_w + Vector3(0.4, 0.0, 2.8), true, true)
		elif f == 34:
			world.effects.bomb(z_w + Vector3(-2.2, 0.0, 1.0))
			sim.damage(t1, 700)
		elif f == 46:
			world.effects.bomb(z_w + Vector3(2.5, 0.0, -1.2))
			sim.damage(bmp, 500)
		elif f == 58:
			world.effects.blast(z_w + Vector3(0.6, 0.0, 2.4), true, 0.0)
		await host.call("tick_record_frame", "s09b_himars_impact", f, total)


static func _s10_f35_strike(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "airbase", 31, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var af: Entity = host.call("place_clear", sim, "airfield", 0, Vector2i(16, 46))
	var dep: Entity = host.call("place_clear", sim, "war_factory", 1, Vector2i(50, 44))
	host.call("place_clear", sim, "bunker", 1, Vector2i(46, 42))
	host.call("place_clear", sim, "power_plant", 1, Vector2i(55, 45))
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, Vector2i(47, 49)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, Vector2i(53, 50)))
	t90.facing = Vector2i(-Fx.ONE, 0)
	var f1: Entity = sim.spawn_unit("f35", 0, Vector2i(34, 46))
	var f2: Entity = sim.spawn_unit("f35", 0, Vector2i(31, 49))
	for j: Entity in [f1, f2]:
		j.home_id = af.id
		j.ammo = 2
		j.facing = Vector2i(Fx.ONE, 0)
		j.air_state = Entity.AirState.OUTBOUND
		j.target_id = dep.id
		j.order = Entity.Order.ATTACK
	await host.call("warmup_sim", game, 2)
	var target_w := WorldSpace.to_world(dep.pos)
	cam.set_spectator(true)
	cam.camera.fov = 40.0
	var total := 180
	host.call("begin_shot", "s10_f35_strike", total)
	for f: int in total:
		Engine.time_scale = 0.45 if f >= 82 and f <= 135 else 1.0
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var jp := WorldSpace.lerp_world(f1.prev_pos, f1.pos, game.alpha) + Vector3(0.0, 7.5, 0.0)
		var focus := jp.lerp(target_w + Vector3(0.0, 2.5, 0.0), smoothstep(0.25, 0.72, u))
		var eye := (
			target_w + Vector3(lerpf(-18.0, -8.5, su), lerpf(4.8, 7.2, su), lerpf(15.5, 13.0, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 54:
			world.effects.fire_shot(
				WorldSpace.to_world(pan.pos),
				jp,
				7.5,
				EntityDef.Warhead.MISSILE,
				0.6,
				1.3,
				Vector3.INF,
				1
			)
		elif f == 86:
			world.effects.bomb(target_w + Vector3(-1.5, 0.0, 0.5))
		elif f == 98:
			world.effects.bomb(target_w + Vector3(3.2, 0.0, -1.8))
			sim.damage(dep, 1400)
		await host.call("tick_record_frame", "s10_f35_strike", f, total)


static func _s11_air_defense(host: SceneTree, main: Node) -> void:
	var ctx: Dictionary = host.call("start_match", main, "desert", "oil_terminal", 41, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	var sam1: Entity = host.call("place_clear", sim, "sam_site", 0, Vector2i(43, 44))
	var sam2: Entity = host.call("place_clear", sim, "sam_site", 0, Vector2i(46, 48))
	host.call("place_clear", sim, "point_defense", 0, Vector2i(41, 48))
	host.call("place_clear", sim, "radar", 0, Vector2i(39, 44))
	var msh: Entity = sim.spawn_unit("mshorad", 0, host.call("walkable", sim, Vector2i(45, 42)))
	var su1: Entity = sim.spawn_unit("su34", 1, Vector2i(62, 42))
	var su2: Entity = sim.spawn_unit("su34", 1, Vector2i(64, 47))
	for j: Entity in [su1, su2]:
		j.ammo = 3
		j.facing = Vector2i(-Fx.ONE, 150)
		j.air_state = Entity.AirState.OUTBOUND
		j.target_id = sam1.id
		j.order = Entity.Order.ATTACK
	await host.call("warmup_sim", game, 2)
	var sam_w := WorldSpace.to_world(sam1.pos)
	var sam2_w := WorldSpace.to_world(sam2.pos)
	cam.set_spectator(true)
	cam.camera.fov = 42.0
	var total := 180
	host.call("begin_shot", "s11_air_defense", total)
	for f: int in total:
		Engine.time_scale = 0.5 if f >= 90 and f <= 145 else 1.0
		var u := float(f) / float(total - 1)
		var su_pos := (
			WorldSpace.lerp_world(su1.prev_pos, su1.pos, game.alpha) + Vector3(0.0, 7.6, 0.0)
			if not su1.dead
			else sam_w + Vector3(12.0, 7.6, -2.0)
		)
		var focus := (sam_w + Vector3(2.0, 3.0, 0.0)).lerp(su_pos, smoothstep(0.18, 0.68, u))
		var eye := sam_w + Vector3(lerpf(-9.0, -5.0, u), lerpf(2.2, 3.8, u), lerpf(11.5, 13.5, u))
		cam.spectator.set_pose(cam, eye, focus)
		if f == 24 or f == 56:
			world.effects.fire_shot(
				sam_w, su_pos, 7.5, EntityDef.Warhead.MISSILE, 0.6, 2.2, Vector3.INF, 0
			)
		elif f == 38 or f == 72:
			world.effects.fire_shot(
				sam2_w,
				su_pos + Vector3(2.0, 0.4, 3.0),
				7.5,
				EntityDef.Warhead.MISSILE,
				0.6,
				2.2,
				Vector3.INF,
				0
			)
		elif f == 50:
			world.effects.fire_shot(
				WorldSpace.to_world(msh.pos),
				su_pos,
				7.5,
				EntityDef.Warhead.HIGH_EXPLOSIVE,
				0.6,
				1.4,
				Vector3.INF,
				0
			)
		elif f == 94:
			world.effects.blast(su_pos, true, 0.0)
			if not su1.dead:
				sim.damage(su1, 800)
		elif f == 120:
			world.effects.blast(su_pos + Vector3(4.0, 0.6, 4.5), true, 0.0)
		await host.call("tick_record_frame", "s11_air_defense", f, total)
