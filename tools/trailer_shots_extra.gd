## Act III Part 1 shot choreography (28-48 s: Bridge Assault, Ridge Push, HIMARS, Arty & F-35).
## Every shot runs on default High preset with real sim weapons, zero fake blasts or overlays.
extends RefCounted

const ACTS_SHOTS := preload("res://tools/trailer_shots_acts.gd")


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
	# WHY: Commander-to-Bridge Beats 3-4 (Commit -> Consequence) from exact s04 cut tick.
	var ctx: Dictionary = host.call(
		"start_match", main, "temperate", "crossroads", ACTS_SHOTS.BRIDGE_SEED, false
	)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	# WHY: apply CINEMATIC_CAPTURE before frame 0 so hard cut starts 100% clean.
	OverlayPolicy.set_capture_mode(OverlayPolicy.Mode.CINEMATIC_CAPTURE, false)
	var story: Dictionary = ACTS_SHOTS.setup_bridge_story(host, sim)
	var keep: Array[Entity] = story["us_entities"] as Array[Entity]

	# WHY: advance exact same ticks and issue exact same order as s04 for true continuity.
	game.paused = true
	for _w: int in ACTS_SHOTS.BRIDGE_WARMUP_TICKS:
		game.step_once()
	for t: int in ACTS_SHOTS.BRIDGE_CUT_TICKS:
		if t == ACTS_SHOTS.BRIDGE_ORDER_OFFSET_TICKS:
			ACTS_SHOTS.issue_bridge_story_order(sim, story)
		game.step_once()
	game.paused = false
	await host.call("step_frames", 2)
	print("BRIDGE_STORY_S05_START tick=%d" % sim.tick)

	var br_w := WorldSpace.cell_center(ACTS_SHOTS.BRIDGE_CELL)
	cam.set_spectator(true)
	cam.camera.fov = 36.0
	var total := 300
	host.call("begin_shot", "s05_bridge_assault", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		# WHY: East-bank low three-quarter view preserves left-to-right (S->N) crossing & bridge edge.
		var eye := br_w + Vector3(lerpf(14.0, 12.5, su), lerpf(4.8, 3.8, su), lerpf(8.5, -1.5, su))
		var focus := br_w + Vector3(lerpf(-0.8, -0.4, su), 1.35, lerpf(3.2, -5.2, su))
		cam.spectator.set_pose(cam, eye, focus)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s05_bridge_assault", f, total, sim)


static func _s06_armor_ridge_mid(host: SceneTree, main: Node) -> void:
	# WHY: 33-37 s mid-tactical combined-arms push with real sim combat & kills (no fake blasts).
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 106, false)
	var game: Game = ctx["game"]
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
		"t90m", 1, host.call("walkable", sim, pass_c + Vector2i(5, -2))
	)
	var ru_t2: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, pass_c + Vector2i(7, 0))
	)
	var ru_bmp: Entity = sim.spawn_unit(
		"ifv", 1, host.call("walkable", sim, pass_c + Vector2i(4, -4))
	)
	ru_bmp.hp = 90
	ru_t1.hp = 160
	for r: Entity in [ru_t1, ru_t2, ru_bmp]:
		r.facing = Vector2i(-900, 420)
		ru_ids.append(r.id)
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 0, us_ids, pass_c + Vector2i(8, -3)))
	sim.issue(Command.make(Command.Type.ATTACK_MOVE, 1, ru_ids, pass_c + Vector2i(-4, 3)))
	await host.call("warmup_sim", game, 14)

	var p_w := WorldSpace.cell_center(pass_c)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 240
	host.call("begin_shot", "s06_armor_ridge_mid", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var focus := p_w + Vector3(lerpf(-3.5, 4.5, su), 1.3, lerpf(2.8, -1.8, su))
		var dist := lerpf(20.5, 14.5, su)
		var ang := lerpf(0.52, 0.14, su)
		var eye := focus + Vector3(sin(ang) * dist, lerpf(10.8, 6.4, su), cos(ang) * dist)
		cam.spectator.set_pose(cam, eye, focus)
		host.call("keep_alive", keep)
		await host.call("tick_record_frame", "s06_armor_ridge_mid", f, total, sim)


static func _s07_himars_barrage(host: SceneTree, main: Node) -> void:
	# WHY: 37-41 s close low Temperate HIMARS ripple launch driven by real sim GMLRS orders.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 107, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var base := Vector2i(58, 57)
	var h1: Entity = sim.spawn_unit("rocket_artillery", 0, host.call("walkable", sim, base))
	var h2: Entity = sim.spawn_unit(
		"rocket_artillery", 0, host.call("walkable", sim, base + Vector2i(3, -2))
	)
	var h3: Entity = sim.spawn_unit(
		"rocket_artillery", 0, host.call("walkable", sim, base + Vector2i(-2, -3))
	)
	var jltv: Entity = sim.spawn_unit(
		"scout_car", 0, host.call("walkable", sim, base + Vector2i(-3, 2))
	)
	var target: Entity = sim.spawn_unit(
		"t90m", 1, host.call("walkable", sim, base + Vector2i(11, -10))
	)
	for u: Entity in [h1, h2, h3]:
		u.facing = Vector2i(740, -670)
	jltv.facing = Vector2i(780, -620)
	await host.call("warmup_sim", game, 4)

	var p1 := WorldSpace.to_world(h1.pos)
	cam.set_spectator(true)
	cam.camera.fov = 35.0
	var total := 240
	host.call("begin_shot", "s07_himars_barrage", total)
	for f: int in total:
		var u := float(f) / float(total - 1)
		var su: float = host.call("smooth", u)
		var tilt_u: float = host.call("smooth", clampf((u - 0.62) / 0.36, 0.0, 1.0))
		var eye := p1 + Vector3(lerpf(-4.2, -5.6, su), lerpf(1.70, 2.25, su), lerpf(5.8, 7.0, su))
		var look := (
			p1
			+ Vector3(
				lerpf(0.9, 3.0, tilt_u) + lerpf(0.0, 0.6, su),
				lerpf(1.65, 2.85, tilt_u),
				lerpf(-0.6, -2.8, tilt_u)
			)
		)
		cam.spectator.set_pose(cam, eye, look)
		if f == 4:
			var c1 := Command.make(Command.Type.ATTACK, 0, [h1.id])
			c1.target_id = target.id
			sim.issue(c1)
		elif f == 34:
			var c2 := Command.make(Command.Type.ATTACK, 0, [h2.id])
			c2.target_id = target.id
			sim.issue(c2)
		elif f == 66:
			var c3 := Command.make(Command.Type.ATTACK, 0, [h3.id])
			c3.target_id = target.id
			sim.issue(c3)
		host.call("keep_alive", [target] as Array[Entity])
		await host.call("tick_record_frame", "s07_himars_barrage", f, total, sim)


static func _s08_arty_impact(host: SceneTree, main: Node) -> void:
	# WHY: 41-44.5 s real arcing HIMARS & M109A7 Paladin impacts destroying a Russian armor column.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "crossroads", 108, false)
	var game: Game = ctx["game"]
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
	t1.hp = 120
	bmp.hp = 100
	t2.hp = 160
	for u: Entity in [t1, t2, bmp, rif]:
		u.facing = Vector2i(-800, 500)
	sim.issue(Command.make(Command.Type.MOVE, 1, [t1.id, t2.id, bmp.id], zone + Vector2i(-6, 4)))

	# WHY: real US HIMARS + Paladin battery 11 cells SW fires along the same vector as s07.
	var bat := zone + Vector2i(-9, 8)
	var h1: Entity = sim.spawn_unit("rocket_artillery", 0, host.call("walkable", sim, bat))
	var h2: Entity = sim.spawn_unit(
		"rocket_artillery", 0, host.call("walkable", sim, bat + Vector2i(-2, 1))
	)
	var pal: Entity = sim.spawn_unit("m109a7", 0, host.call("walkable", sim, bat + Vector2i(1, 2)))
	for a: Entity in [h1, h2, pal]:
		a.facing = Vector2i(740, -670)
	var c1 := Command.make(Command.Type.ATTACK, 0, [h1.id])
	c1.target_id = t1.id
	sim.issue(c1)
	await host.call("warmup_sim", game, 6)

	var z_w := WorldSpace.cell_center(zone)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 210
	host.call("begin_shot", "s08_arty_impact", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var focus := z_w + Vector3(lerpf(-1.0, 2.0, su), lerpf(1.5, 1.2, su), lerpf(0.8, -0.5, su))
		var eye := (
			focus + Vector3(lerpf(-10.5, -8.2, su), lerpf(6.0, 3.8, su), lerpf(10.5, 8.2, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		if f == 12 and not bmp.dead:
			var c2 := Command.make(Command.Type.ATTACK, 0, [h2.id])
			c2.target_id = bmp.id
			sim.issue(c2)
		elif f == 34 and not t2.dead:
			var c3 := Command.make(Command.Type.ATTACK, 0, [pal.id])
			c3.target_id = t2.id
			sim.issue(c3)
		await host.call("tick_record_frame", "s08_arty_impact", f, total, sim)


static func _s09_f35_run(host: SceneTree, main: Node) -> void:
	# WHY: 44.5-48 s Jet Pass #1 — anchored on oil_terminal tanks/flare landmark so speed reads.
	var ctx: Dictionary = host.call("start_match", main, "temperate", "oil_terminal", 109, false)
	var game: Game = ctx["game"]
	var cam: RtsCamera = ctx["cam"]
	var sim: Sim = game.sim
	host.call("clear_sim", sim)
	host.call("place_clear", sim, "construction_yard", 1, Vector2i(83, 12))

	var af: Entity = host.call("place_clear", sim, "airfield", 0, Vector2i(22, 41))
	var dep: Entity = host.call("place_clear", sim, "war_factory", 1, Vector2i(50, 41))
	host.call("place_clear", sim, "power_plant", 1, Vector2i(55, 41))
	var t90: Entity = sim.spawn_unit("t90m", 1, host.call("walkable", sim, Vector2i(49, 44)))
	var pan: Entity = sim.spawn_unit("pantsir", 1, host.call("walkable", sim, Vector2i(53, 44)))
	# WHY: damaged depot ensures the twin real F-35 bombs (220 dmg each) destroy it into ruins.
	dep.hp = 360
	t90.facing = Vector2i(-Fx.ONE, 0)
	pan.facing = Vector2i(-Fx.ONE, 0)
	var f1: Entity = sim.spawn_unit("f35", 0, Vector2i(36, 41))
	var f2: Entity = sim.spawn_unit("f35", 0, Vector2i(31, 42))
	for j: Entity in [f1, f2]:
		j.home_id = af.id
		j.ammo = 2
		j.facing = Vector2i(Fx.ONE, 0)
		j.air_state = Entity.AirState.OUTBOUND
		j.target_id = dep.id
		j.order = Entity.Order.ATTACK
	await host.call("warmup_sim", game, 2)

	# WHY: anchor camera on the oil storage tanks & flare landmark (52,34)/(56,35) without chasing.
	var target_w := WorldSpace.to_world(dep.pos)
	cam.set_spectator(true)
	cam.camera.fov = 38.0
	var total := 210
	host.call("begin_shot", "s09_f35_run", total)
	for f: int in total:
		var su: float = host.call("smooth", float(f) / float(total - 1))
		var eye := (
			target_w + Vector3(lerpf(-10.0, -7.5, su), lerpf(4.4, 4.8, su), lerpf(19.5, 18.0, su))
		)
		var focus := (
			target_w + Vector3(lerpf(-3.2, 3.0, su), lerpf(3.2, 2.0, su), lerpf(-2.0, -1.5, su))
		)
		cam.spectator.set_pose(cam, eye, focus)
		await host.call("tick_record_frame", "s09_f35_run", f, total, sim)
