## Act III Part 2 (48-55 s) and Act IV Close-Ups (55-65.5 s) shot choreography.
## Every shot uses default High preset, shared WorldLook, real sim units/weapons, and zero fakes.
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
	# WHY: 48-51.5 s real Patriot SAM battery & M-SHORAD intercepting incoming Russian Su-34 jets.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 110, false)
	var game: Game = ctx["game"]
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
	var su1: Entity = sim.spawn_unit("su34", 1, zone + Vector2i(12, -6))
	var su2: Entity = sim.spawn_unit("su34", 1, zone + Vector2i(16, -3))
	# WHY: damaged lead Su-34 guarantees real Patriot SAM volley shoots it down cleanly mid-air.
	su1.hp = 180
	for j: Entity in [su1, su2]:
		j.ammo = 3
		j.facing = Vector2i(-880, 460)
		j.air_state = Entity.AirState.OUTBOUND
		j.target_id = sam1.id
		j.order = Entity.Order.ATTACK
	var cmd1 := Command.make(Command.Type.ATTACK, 0, [sam1.id, sam2.id, msh.id])
	cmd1.target_id = su1.id
	sim.issue(cmd1)
	await host.call("warmup_sim", game, 2)

	var sam_w := WorldSpace.to_world(sam1.pos)
	cam.set_spectator(true)
	cam.camera.fov = 30.0
	var total := 210
	host.call("begin_shot", "s10_sam_intercept", total)
	var kill_pos := sam_w + Vector3(11.0, 6.2, -5.5)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		if not su1.dead:
			kill_pos = (
				WorldSpace.lerp_world(su1.prev_pos, su1.pos, game.alpha) + Vector3(0.0, 6.2, 0.0)
			)
		var base_f := sam_w + Vector3(1.8, 2.2, -0.5)
		var focus := base_f.lerp(kill_pos, smoothstep(0.10, 0.52, u))
		var eye := (
			sam_w + Vector3(lerpf(-8.6, -5.6, su), lerpf(1.85, 2.65, su), lerpf(9.6, 8.4, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		host.call("keep_alive", [sam1, sam2, msh] as Array[Entity])
		await host.call("tick_record_frame", "s10_sam_intercept", f, total, sim)


static func _s11_drone_ew(host: SceneTree, main: Node) -> void:
	# WHY: 51.5-55 s clean cinematic drone/C-RAM battle (EW cyan tactical dome hidden cleanly).
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 111, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var mid := Vector2i(60, 46)
	var ew: Entity = sim.spawn_unit("ew_truck", 1, host.call("walkable", sim, mid))
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, mid + Vector2i(-3, 2)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, mid + Vector2i(3, 2)))
	var cram: Entity = host.call("place_clear", sim, "point_defense", 0, mid + Vector2i(-6, -1))
	var msh: Entity = sim.spawn_unit(
		"mshorad", 0, host.call("walkable", sim, mid + Vector2i(-6, 2))
	)
	ew.facing = Vector2i(-600, 800)
	t90.facing = Vector2i(-Fx.ONE, 200)
	pan.facing = Vector2i(-700, 700)
	msh.facing = Vector2i(Fx.ONE, -120)
	SimEw.toggle_deploy(sim, ew)
	var reaper: Entity = sim.spawn_unit("reaper", 0, mid + Vector2i(-5, -2))
	reaper.facing = Vector2i(Fx.ONE, 150)
	var g_ids: Array[int] = []
	for i: int in 5:
		var g: Entity = sim.spawn_unit("geran", 1, mid + Vector2i(1 + (i % 3) * 2, -3 + i))
		g.facing = Vector2i(-Fx.ONE, 120)
		g_ids.append(g.id)
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, g_ids, mid + Vector2i(-6, -1)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, [reaper.id], mid + Vector2i(3, 1)))
	await host.call("warmup_sim", game, 5)

	var ew_w := WorldSpace.to_world(ew.pos)
	cam.set_spectator(true)
	cam.camera.fov = 40.0
	var keep: Array[Entity] = [ew, t90, pan, cram, msh, reaper]
	var total := 210
	host.call("begin_shot", "s11_drone_ew", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var ang := lerpf(-0.52, 0.34, su)
		var dist := lerpf(16.5, 12.2, su)
		var focus := ew_w + Vector3(lerpf(-2.0, 0.6, su), lerpf(3.2, 2.4, su), 0.0)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(5.4, 3.0, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s11_drone_ew", f, total, sim)


static func _s12_blackhawk_hotdrop(host: SceneTree, main: Node) -> void:
	# WHY: 55-59 s real UH-60 low pass, natural rotor wash, staggered cabin exit & first sprint steps.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 112, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var lz := Vector2i(36, 46)
	var hawk: Entity = host.call(
		"spawn_loaded_heli", sim, 0, lz + Vector2i(-6, 2), Vector2i(Fx.ONE, -250)
	)
	var abrams: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, lz + Vector2i(-5, 4))
	)
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, lz + Vector2i(-5, 3)))
	var ru_rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, lz + Vector2i(9, -1))
	)
	abrams.facing = Vector2i(Fx.ONE, -150)
	brad.facing = Vector2i(Fx.ONE, -100)
	ru_rif.facing = Vector2i(-Fx.ONE, 150)
	sim.issue(Command.make(Command.Type.HOT_DROP, 0, [hawk.id], lz))
	sim.issue(Command.make(Command.Type.MOVE, 0, [abrams.id, brad.id], lz + Vector2i(-3, 3)))
	# WHY: warm up to low approach right before flare, hover, staggered door exit & sprint out.
	await host.call("warmup_sim", game, 22)

	var lz_w := WorldSpace.cell_center(lz)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var keep: Array[Entity] = [hawk, abrams, brad, ru_rif]
	var dropped_sq: Entity = null
	var ordered_sprint := false
	var total := 240
	host.call("begin_shot", "s12_blackhawk_hotdrop", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var hp := WorldSpace.lerp_world(hawk.prev_pos, hawk.pos, game.alpha)
		# WHY: once the real HOT_DROP unloads the rifle squad, issue real move so first steps read.
		if not ordered_sprint and hawk.passengers.is_empty():
			for e: Entity in sim.entities.values():
				if e.owner == 0 and e.def.id == "rifleman" and not e.dead:
					dropped_sq = e
					ordered_sprint = true
					sim.issue(
						Command.make(Command.Type.ATTACK_MOVE, 0, [e.id], lz + Vector2i(6, -1))
					)
					break
		var target_pt := (
			WorldSpace.lerp_world(dropped_sq.prev_pos, dropped_sq.pos, game.alpha)
			if dropped_sq != null and not dropped_sq.dead
			else hp.lerp(lz_w, 0.45)
		)
		var focus := target_pt + Vector3(0.4, lerpf(1.65, 1.10, su), 0.0)
		var ang := lerpf(0.24, -0.26, su)
		var dist := lerpf(8.0, 6.2, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(2.35, 1.65, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s12_blackhawk_hotdrop", f, total, sim)


static func _s13_infantry_close(host: SceneTree, main: Node) -> void:
	# WHY: 59-62.5 s eye-level moving US Rifle Squad & Javelin Team with grounded strides & real kill.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 113, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(33, 58)
	var rif1: Entity = sim.spawn_unit(
		"rifleman", 0, host.call("walkable", sim, zone + Vector2i(-2, 0))
	)
	var jav: Entity = sim.spawn_unit(
		"rocket_soldier", 0, host.call("walkable", sim, zone + Vector2i(-3, 2))
	)
	var brad: Entity = sim.spawn_unit("ifv", 0, host.call("walkable", sim, zone + Vector2i(-5, -2)))
	var ru_rif: Entity = sim.spawn_unit(
		"rifleman", 1, host.call("walkable", sim, zone + Vector2i(6, -1))
	)
	var ru_bmp: Entity = sim.spawn_unit(
		"ifv", 1, host.call("walkable", sim, zone + Vector2i(7, -2))
	)
	# WHY: damaged BMP-3 ensures the real Javelin ATGM arrival destroys it cleanly on impact.
	ru_bmp.hp = 50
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
		Command.make(Command.Type.ATTACK_MOVE, 1, [ru_rif.id, ru_bmp.id], zone + Vector2i(-2, 1))
	)
	await host.call("warmup_sim", game, 8)

	cam.set_spectator(true)
	cam.camera.fov = 34.0
	var keep: Array[Entity] = [rif1, jav, brad]
	var total := 210
	host.call("begin_shot", "s13_infantry_close", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var rp := WorldSpace.lerp_world(rif1.prev_pos, rif1.pos, game.alpha)
		var focus := rp + Vector3(lerpf(0.6, 2.2, su), 1.05, lerpf(0.0, -0.5, su))
		var ang := lerpf(0.46, 0.16, su)
		var dist := lerpf(5.0, 6.0, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(1.25, 1.35, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s13_infantry_close", f, total, sim)


static func _s14_tank_crest(host: SceneTree, main: Node) -> void:
	# WHY: 62.5-65.5 s close hero Abrams front-quarter dolly with real 120mm shot & T-90M kill.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 114, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var zone := Vector2i(62, 54)
	var ab: Entity = sim.spawn_unit("abrams", 0, host.call("walkable", sim, zone + Vector2i(-2, 1)))
	var ab2: Entity = sim.spawn_unit(
		"abrams", 0, host.call("walkable", sim, zone + Vector2i(-5, 3))
	)
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, zone + Vector2i(3, -1)))
	ab.vet_rank = 2
	ab.facing = Vector2i(900, -440)
	ab2.facing = Vector2i(900, -440)
	t90.facing = Vector2i(-900, 440)
	t90.hp = 55
	sim.issue(Command.make(Command.Type.MOVE, 0, [ab.id, ab2.id], zone + Vector2i(0, 0)))
	await host.call("warmup_sim", game, 6)

	var t90_w := WorldSpace.to_world(t90.pos)
	cam.set_spectator(true)
	cam.camera.fov = 35.0
	var total := 180
	host.call("begin_shot", "s14_tank_crest", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var cur_ab := WorldSpace.lerp_world(ab.prev_pos, ab.pos, game.alpha)
		# WHY: leave generous room ahead of barrel so muzzle flash, tracer, and T-90M stay framed.
		var focus := cur_ab.lerp(t90_w, lerpf(0.28, 0.50, su)) + Vector3(0.0, 1.10, 0.0)
		var eye := cur_ab + Vector3(lerpf(1.6, 3.2, su), lerpf(1.65, 1.45, su), lerpf(6.8, 6.2, su))
		cam.spectator.set_pose(cam, eye, focus)
		if f == 24:
			var aim_cmd := Command.make(Command.Type.ATTACK, 0, [ab.id])
			aim_cmd.target_id = t90.id
			sim.issue(aim_cmd)
		host.call("keep_alive", [ab, ab2] as Array[Entity])
		await host.call("tick_record_frame", "s14_tank_crest", f, total, sim)
