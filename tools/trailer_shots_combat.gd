## Act III Part 2 (48-55 s) and Act IV Close-Ups (55-65.5 s) shot choreography.
extends RefCounted


## Dispatches Act III Part 2 and Act IV Close-Up shots by ID; returns true if handled.
static func run_shot(host: SceneTree, main: Node, shot_id: String) -> bool:
	var handled := true
	match shot_id:
		"s10_sam_intercept":
			await _s10_sam_intercept(host, main)
		"s11_drone_ew":
			await _s11_drone_ew(host, main)
		"s12_blackhawk_hotdrop":
			await _s12_blackhawk_hotdrop(host, main)
		"s13_infantry_close":
			await _s13_infantry_close(host, main)
		"s14_tank_crest":
			await _s14_tank_crest(host, main)
		_:
			handled = false
	Engine.time_scale = 1.0
	return handled


static func _s10_sam_intercept(host: SceneTree, main: Node) -> void:
	# WHY: 48-51.5 s tight telephoto Temperate Patriot SAM launch & large mid-air Su-34 kill.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 110, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(56, 62)
	var sam1: Entity = host.call("place_clear", sim, "sam_site", 0, zone)
	var sam2: Entity = host.call("place_clear", sim, "sam_site", 0, zone + Vector2i(3, 3))
	var msh: Entity = sim.spawn_unit(
		"mshorad", 0, host.call("walkable", sim, zone + Vector2i(2, -2))
	)
	msh.facing = Vector2i(860, -500)
	var su1: Entity = sim.spawn_unit("su34", 1, zone + Vector2i(14, -7))
	var su2: Entity = sim.spawn_unit("su34", 1, zone + Vector2i(17, -4))
	for j: Entity in [su1, su2]:
		j.ammo = 3
		j.facing = Vector2i(-880, 460)
		j.air_state = Entity.AirState.OUTBOUND
		j.target_id = sam1.id
		j.order = Entity.Order.ATTACK
	await host.call("warmup_sim", game, 2)

	var sam_w := WorldSpace.to_world(sam1.pos)
	var sam2_w := WorldSpace.to_world(sam2.pos)
	host.call(
		"seed_battle_scars",
		world,
		[[sam_w + Vector3(3.6, 0.0, 2.2), 4.6]],
		[],
		[[sam_w + Vector3(4.2, 0.0, 2.6), 1.0]]
	)
	await host.call("step_frames", 8)

	cam.set_spectator(true)
	cam.camera.fov = 26.0
	var total := 210
	host.call("begin_shot", "s10_sam_intercept", total)
	var kill_pos := sam_w + Vector3(11.0, 6.2, -5.5)
	for f: int in total:
		Engine.time_scale = 0.45 if f >= 90 and f <= 165 else 1.0
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var su_pos := (
			WorldSpace.lerp_world(su1.prev_pos, su1.pos, game.alpha) + Vector3(0.0, 6.2, 0.0)
			if not su1.dead
			else kill_pos
		)
		var base_f := sam_w + Vector3(1.8, 2.1, -0.5)
		var focus := base_f.lerp(su_pos, smoothstep(0.14, 0.56, u))
		var eye := (
			sam_w + Vector3(lerpf(-7.8, -4.6, su), lerpf(1.75, 2.45, su), lerpf(8.8, 7.6, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 16 or f == 48:
			var pod := sam_w + Vector3(0.4, 2.4, -0.3)
			world.effects.blast(pod, false, 0.14)
			world.effects.combat_vfx.spawn_smoke_screen(sam_w + Vector3(-0.8, 1.0, 0.8), 1.2)
			world.effects.fire_shot(
				pod, su_pos, 6.2, EntityDef.Warhead.MISSILE, 0.1, 2.4, pod, 0, true
			)
		elif f == 30 or f == 66:
			var pod2 := sam2_w + Vector3(0.4, 2.4, -0.3)
			var tgt2 := su_pos + Vector3(1.2, 0.3, 1.0)
			world.effects.blast(pod2, false, 0.12)
			world.effects.fire_shot(
				pod2, tgt2, 6.2, EntityDef.Warhead.MISSILE, 0.1, 2.4, pod2, 0, true
			)
		elif f == 44 or f == 78:
			var mp := WorldSpace.to_world(msh.pos)
			world.effects.fire_shot(
				mp, su_pos, 6.2, EntityDef.Warhead.HIGH_EXPLOSIVE, 0.6, 1.5, Vector3.INF, 0, true
			)
		elif f == 94:
			kill_pos = su_pos
			world.effects.blast(kill_pos, true, 0.25)
			world.effects.blast(kill_pos + Vector3(0.8, 0.6, -0.5), false, 0.0)
			world.effects.blast(kill_pos + Vector3(-0.7, -0.4, 0.6), false, 0.0)
			world.effects.combat_vfx.spawn_smoke_screen(kill_pos, 1.6)
			world.effects.marks().spawn_debris_burst(kill_pos, 22, 1.5)
			if not su1.dead:
				sim.damage(su1, 9999)
		elif f == 118:
			world.effects.blast(kill_pos + Vector3(-1.4, -1.2, 0.8), false, 0.0)
			world.effects.combat_vfx.spawn_smoke_screen(kill_pos + Vector3(-1.2, -0.6, 0.6), 1.4)
		await host.call("tick_record_frame", "s10_sam_intercept", f, total)


static func _s11_drone_ew(host: SceneTree, main: Node) -> void:
	# WHY: 51.5-55 s Temperate drones + Krasukha EW dome over a scarred meadow (zero pumpjacks).
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 111, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var mid := Vector2i(60, 46)
	var ew: Entity = sim.spawn_unit("ew_truck", 1, host.call("walkable", sim, mid))
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, mid + Vector2i(-3, 2)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, mid + Vector2i(3, 2)))
	var cram: Entity = host.call("place_clear", sim, "point_defense", 0, mid + Vector2i(-7, -2))
	ew.facing = Vector2i(-600, 800)
	t90.facing = Vector2i(-Fx.ONE, 200)
	pan.facing = Vector2i(-700, 700)
	SimEw.toggle_deploy(sim, ew)
	var reaper: Entity = sim.spawn_unit("reaper", 0, mid + Vector2i(-4, -1))
	reaper.facing = Vector2i(Fx.ONE, 150)
	var g_ids: Array[int] = []
	for i: int in 5:
		var g: Entity = sim.spawn_unit("geran", 1, mid + Vector2i(2 + (i % 3) * 2, -3 + i))
		g.facing = Vector2i(-Fx.ONE, 120)
		g_ids.append(g.id)
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, g_ids, mid + Vector2i(-7, -2)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, [reaper.id], mid + Vector2i(4, 1)))
	await host.call("warmup_sim", game, 5)

	var ew_w := WorldSpace.to_world(ew.pos)
	host.call(
		"seed_battle_scars",
		world,
		[[ew_w + Vector3(-5.0, 0.0, 4.0), 5.2], [ew_w + Vector3(5.5, 0.0, -3.2), 4.4]],
		[["ifv", ew_w + Vector3(-5.5, 0.0, 4.2), 1.4]],
		[[ew_w + Vector3(-5.2, 0.0, 4.0), 1.2]]
	)
	cam.set_spectator(true)
	cam.camera.fov = 42.0
	var keep: Array[Entity] = [ew, t90, pan, cram, reaper]
	var total := 210
	host.call("begin_shot", "s11_drone_ew", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var ang := lerpf(-0.55, 0.38, su)
		var dist := lerpf(16.0, 11.5, su)
		var focus := ew_w + Vector3(lerpf(-1.0, 0.8, su), lerpf(3.4, 2.5, su), 0.0)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(5.6, 2.8, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 24 or f == 66 or f == 110:
			world.effects.fire_shot(
				WorldSpace.to_world(cram.pos),
				ew_w + Vector3(1.8, 5.8, -0.6),
				5.8,
				EntityDef.Warhead.BULLET,
				0.5,
				1.6,
				Vector3.INF,
				0
			)
		elif f == 84:
			world.effects.blast(ew_w + Vector3(1.6, 5.8, -0.5), false, 0.0)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s11_drone_ew", f, total)


static func _s12_blackhawk_hotdrop(host: SceneTree, main: Node) -> void:
	# WHY: 55-59 s kept & polished Frame 9 — Temperate UH-60 hot-drop, shifted off central oil wells!
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 112, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	# WHY: LZ at (36, 46) is clear of oil wells and foreground boulders from frame 0.
	var lz := Vector2i(36, 46)
	var hawk: Entity = host.call(
		"spawn_loaded_heli", sim, 0, lz + Vector2i(-8, 4), Vector2i(Fx.ONE, -300)
	)
	var abrams: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, lz + Vector2i(-5, 4))
	)
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, lz + Vector2i(-4, -3)))
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, lz + Vector2i(10, -2)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, lz + Vector2i(11, 3)))
	var ru_rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, lz + Vector2i(8, 2))
	)
	abrams.facing = Vector2i(Fx.ONE, -150)
	t90.facing = Vector2i(-Fx.ONE, 150)
	sim.issue(Command.make(Command.Type.HOT_DROP, 0, [hawk.id], lz))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, [abrams.id, brad.id], lz + Vector2i(8, 0)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, [t90.id, ru_rif.id], lz + Vector2i(-4, 1)))
	var aa := Command.make(Command.Type.ATTACK, 1, [pan.id])
	aa.target_id = hawk.id
	sim.issue(aa)
	var lz_w := WorldSpace.cell_center(lz)
	await host.call("warmup_sim", game, 24)
	host.call(
		"seed_battle_scars",
		world,
		[[lz_w + Vector3(5.4, 0.0, -3.2), 5.0]],
		[["t90m", lz_w + Vector3(6.8, 0.0, -4.0), 2.5]],
		[[lz_w + Vector3(3.0, 0.0, -2.0), 1.25]]
	)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var keep: Array[Entity] = [hawk, abrams, brad, t90, pan]
	var total := 240
	host.call("begin_shot", "s12_blackhawk_hotdrop", total)
	for f: int in total:
		Engine.time_scale = 0.55 if f >= 80 and f <= 165 else 1.0
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var hp := WorldSpace.lerp_world(hawk.prev_pos, hawk.pos, game.alpha)
		var focus := hp.lerp(lz_w, 0.32) + Vector3(0.3, 1.5, 0.0)
		var ang := lerpf(0.22, -0.34, su)
		var dist := lerpf(6.8, 5.0, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(1.75, 0.95, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		world.effects.rotor_wash.pulse(hawk.id, hp, 1.35)
		if f == 24 or f == 104:
			world.effects.combat_vfx.spawn_flares(
				hp + Vector3(0.0, 2.5, 0.0), Vector3(1.0, 0.0, -0.2)
			)
		elif f == 52:
			world.effects.fire_shot(
				WorldSpace.to_world(pan.pos),
				hp + Vector3(0.5, 2.3, -0.4),
				2.3,
				EntityDef.Warhead.MISSILE,
				0.6,
				1.3,
				Vector3.INF,
				1
			)
		elif f == 138:
			host.call("grounded_impact", world, lz_w + Vector3(6.2, 0.0, -2.2), false)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s12_blackhawk_hotdrop", f, total)


static func _s13_infantry_close(host: SceneTree, main: Node) -> void:
	# WHY: 59-62.5 s eye-level infantry + Bradley close fidelity (MakeHuman/Grab3D SSS heads + M4).
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 113, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(33, 58)
	var rif1: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, zone + Vector2i(-1, 0))
	)
	var jav: Entity = sim.spawn_unit(
		"rocket_soldier", 0, host.call("walkable", sim, zone + Vector2i(-2, 2))
	)
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, zone + Vector2i(-4, -1)))
	var ru_rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, zone + Vector2i(7, -1))
	)
	var ru_bmp: Entity = sim.spawn_unit(
		"ifv", 1, host.call("walkable", sim, zone + Vector2i(9, -2))
	)
	for u: Entity in [rif1, jav, brad]:
		u.facing = Vector2i(Fx.ONE, -180)
	ru_rif.facing = Vector2i(-Fx.ONE, 180)
	ru_bmp.facing = Vector2i(-Fx.ONE, 180)
	sim.issue(
		Command.make(
			Command.Type.ATTACK_MOVE, 0, [rif1.id, jav.id, brad.id], zone + Vector2i(6, -1)
		)
	)
	sim.issue(
		Command.make(Command.Type.ATTACK_MOVE, 1, [ru_rif.id, ru_bmp.id], zone + Vector2i(-3, 1))
	)
	await host.call("warmup_sim", game, 10)

	var z_w := WorldSpace.cell_center(zone)
	host.call(
		"seed_battle_scars",
		world,
		[[z_w + Vector3(3.6, 0.0, -3.2), 5.2], [z_w + Vector3(-1.8, 0.0, 3.8), 3.8]],
		[["t90m", z_w + Vector3(4.2, 0.0, -3.6), 2.2]],
		[[z_w + Vector3(5.0, 0.0, -3.4), 1.15]]
	)
	await host.call("step_frames", 10)

	cam.set_spectator(true)
	cam.camera.fov = 34.0
	var keep: Array[Entity] = [rif1, jav, brad]
	var total := 210
	host.call("begin_shot", "s13_infantry_close", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var rp := WorldSpace.lerp_world(rif1.prev_pos, rif1.pos, game.alpha)
		var focus := rp + Vector3(lerpf(0.3, 1.1, su), 1.05, lerpf(0.0, -0.4, su))
		var ang := lerpf(0.46, 0.14, su)
		var dist := lerpf(4.6, 5.6, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(1.05, 1.12, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 124 and not ru_bmp.dead:
			host.call("grounded_impact", world, WorldSpace.to_world(ru_bmp.pos), true)
			sim.damage(ru_bmp, 9999)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s13_infantry_close", f, total)


static func _s14_tank_crest(host: SceneTree, main: Node) -> void:
	# WHY: 62.5-65.5 s unobstructed close Abrams hero orbit & 120mm kill on a Russian T-90M.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 114, false)
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(62, 54)
	var ab: Entity = sim.spawn_unit("abrams", 0, host.call("walkable", sim, zone + Vector2i(-2, 1)))
	var ab2: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, zone + Vector2i(-5, 3))
	)
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, zone + Vector2i(6, -3)))
	ab.vet_rank = 2
	ab.facing = Vector2i(900, -440)
	ab2.facing = Vector2i(900, -440)
	t90.facing = Vector2i(-900, 440)
	sim.issue(Command.make(Command.Type.MOVE, 0, [ab.id, ab2.id], zone + Vector2i(1, -1)))
	await host.call("warmup_sim", game, 8)

	var z_w := WorldSpace.cell_center(zone)
	var t90_w := WorldSpace.to_world(t90.pos)
	host.call(
		"seed_battle_scars",
		world,
		[[z_w + Vector3(2.8, 0.0, 2.2), 4.8], [z_w + Vector3(-2.6, 0.0, -3.5), 4.2]],
		[],
		[[z_w + Vector3(4.5, 0.0, -4.5), 1.1]]
	)
	await host.call("step_frames", 8)

	cam.set_spectator(true)
	cam.camera.fov = 36.0
	var total := 180
	host.call("begin_shot", "s14_tank_crest", total)
	for f: int in total:
		Engine.time_scale = 0.48 if f >= 84 and f <= 148 else 1.0
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var cur_ab := WorldSpace.lerp_world(ab.prev_pos, ab.pos, game.alpha)
		var focus := cur_ab + Vector3(lerpf(0.6, 1.8, su), 1.15, lerpf(0.0, -0.6, su))
		var ang := lerpf(0.45, -0.32, su)
		var dist := lerpf(5.0, 6.2, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(1.05, 0.92, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 46:
			var aim_cmd := Command.make(Command.Type.ATTACK, 0, [ab.id])
			aim_cmd.target_id = t90.id
			sim.issue(aim_cmd)
		elif f == 82:
			world.effects.fire_shot(
				cur_ab, t90_w, 0.9, EntityDef.Warhead.ARMOR_PIERCING, 1.5, 1.25, Vector3.INF, 0
			)
		elif f == 92:
			host.call("grounded_impact", world, t90_w, true)
			if not t90.dead:
				sim.damage(t90, 9999)
		host.call("keep_alive", [ab, ab2] as Array[Entity])
		await host.call("tick_record_frame", "s14_tank_crest", f, total)
