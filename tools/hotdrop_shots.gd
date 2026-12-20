## Repeatable scripted hot-drop + base/oil showcase capture tool (1920x1080 + 1440x900 check).
## Captures close spectator (~4 m) and strategic (~40 m) shots of the exact same scene,
## plus base/oil shots and an optional 10 s close + 10 s strategic movie (--write-movie).
## Usage:
##   godot --path . -s res://tools/hotdrop_shots.gd -- <out_dir> [before|after] [movie]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const VIEWPORT_SIZE := Vector2i(1920, 1080)
const LAPTOP_SIZE := Vector2i(1440, 900)
const FIXED_SEED := 7


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir().path_join("hotdrop_shots")
	var tag := args[1] if args.size() > 1 else "after"
	var movie_mode := args.size() > 2 and args[2] == "movie"
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = VIEWPORT_SIZE

	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)
	var biome := "temperate" if tag == "after" else "desert"
	main.call("start", "usa", 0, FIXED_SEED, true, "auto", biome)

	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var player_input: PlayerInput = main.get_node("UI/PlayerInput")
	game.fog_enabled = false
	game.spectating = false
	game.local_player = 0
	cam.cancel_fly_in()
	(main.get_node("UI/Sidebar") as Control).visible = false
	(main.get_node("UI/Hud") as Control).visible = false

	var sim: Sim = game.sim
	_clear_initial(sim)
	var patch := _find_open_patch(sim.map, 20, 16)
	var lz_a := patch + Vector2i(8, 8)
	var lz_b := patch + Vector2i(10, 5)
	var mid := patch + Vector2i(10, 8)

	# WHY: fixed unit positions and seed ensure exact BEFORE vs AFTER framing comparison.
	var hawk_a := sim.spawn_unit("transport_heli", 0, lz_a + Vector2i(-3, 3))
	var hawk_b := sim.spawn_unit("transport_heli", 0, lz_b + Vector2i(-4, 2))
	hawk_a.facing = Vector2i(Fx.ONE, -Fx.div(Fx.ONE, 2))
	hawk_b.facing = Vector2i(Fx.ONE, -Fx.div(Fx.ONE, 4))

	var sq_a := sim.spawn_unit("rifleman", 0, lz_a + Vector2i(-3, 3))
	var sq_b := sim.spawn_unit("rocket_soldier", 0, lz_b + Vector2i(-4, 2))
	sq_a.facing = Vector2i(Fx.ONE, 0)
	sq_b.facing = Vector2i(Fx.ONE, 0)
	hawk_a.passengers.append(sq_a)
	sim.entities.erase(sq_a.id)
	hawk_b.passengers.append(sq_b)
	sim.entities.erase(sq_b.id)

	var abrams_1 := sim.spawn_unit("abrams", 0, patch + Vector2i(2, 10))
	var abrams_2 := sim.spawn_unit("abrams", 0, patch + Vector2i(3, 5))
	var bradley := sim.spawn_unit("ifv", 0, patch + Vector2i(5, 12))
	var us_aa := sim.spawn_unit("mshorad", 0, patch + Vector2i(1, 8))
	var apache := sim.spawn_unit("attack_heli", 0, lz_a + Vector2i(-4, 6))
	apache.facing = Vector2i(Fx.ONE, -Fx.div(Fx.ONE, 4))
	for u: Entity in [abrams_1, abrams_2, bradley, us_aa]:
		u.facing = Vector2i(Fx.ONE, 0)

	var t90_1 := sim.spawn_unit("t90m", 1, patch + Vector2i(16, 7))
	var t90_2 := sim.spawn_unit("t90m", 1, patch + Vector2i(17, 11))
	var bmp := sim.spawn_unit("ifv", 1, patch + Vector2i(15, 4))
	var pantsir := sim.spawn_unit("pantsir", 1, patch + Vector2i(18, 8))
	var ru_rifles := sim.spawn_unit("rifleman", 1, patch + Vector2i(13, 9))
	var ru_at := sim.spawn_unit("rocket_soldier", 1, patch + Vector2i(14, 6))
	for u: Entity in [t90_1, t90_2, bmp, pantsir, ru_rifles, ru_at]:
		u.facing = Vector2i(-Fx.ONE, 0)
	sim.spawn_building("bunker", 1, patch + Vector2i(16, 2))

	sim.issue(Command.make(Command.Type.HOT_DROP, 0, [hawk_a.id], lz_a))
	sim.issue(Command.make(Command.Type.HOT_DROP, 0, [hawk_b.id], lz_b))
	sim.issue(
		Command.make(
			Command.Type.ATTACK_MOVE,
			0,
			[abrams_1.id, abrams_2.id, bradley.id],
			patch + Vector2i(15, 8)
		)
	)
	sim.issue(
		Command.make(
			Command.Type.ATTACK_MOVE, 1, [t90_1.id, t90_2.id, bmp.id, ru_rifles.id, ru_at.id], lz_a
		)
	)
	var aa_cmd := Command.make(Command.Type.ATTACK, 1, [pantsir.id])
	aa_cmd.target_id = hawk_a.id
	sim.issue(aa_cmd)

	player_input.select([hawk_a.id, abrams_1.id])
	var lz_world := WorldSpace.cell_center(lz_a)
	var mid_world := WorldSpace.cell_center(mid)
	cam.focus(mid_world)
	cam.set_zoom(40.0, true)

	if movie_mode:
		await _record_movie(game, world, cam, hawk_a, sq_a, lz_world, mid_world)
	else:
		await _capture_stills(
			{
				"game": game,
				"world": world,
				"cam": cam,
				"pi": player_input,
				"hawk_a": hawk_a,
				"hawk_b": hawk_b,
				"apache": apache,
				"abrams_1": abrams_1,
				"sq_a": sq_a,
				"t90_1": t90_1,
				"pantsir": pantsir,
				"lz_world": lz_world,
				"mid_world": mid_world,
				"out_dir": out_dir,
				"tag": tag,
			}
		)
		if tag == "after":
			await _capture_base_oil(game, world, cam, player_input, out_dir)

	main.queue_free()
	await _frames(4)
	WorldLook.clear_refs()
	ModelLibrary.clear_cache()
	print("hotdrop_shots: done (%s) -> %s" % [tag, out_dir])
	quit()


func _capture_stills(ctx: Dictionary) -> void:
	var game: Game = ctx["game"]
	var world: WorldView = ctx["world"]
	var cam: RtsCamera = ctx["cam"]
	var pi: PlayerInput = ctx["pi"]
	var hawk_a: Entity = ctx["hawk_a"]
	var hawk_b: Entity = ctx["hawk_b"]
	var sq_a: Entity = ctx["sq_a"]
	var lz_world: Vector3 = ctx["lz_world"]
	var mid_world: Vector3 = ctx["mid_world"]
	var out_dir: String = str(ctx["out_dir"])
	var tag: String = str(ctx["tag"])
	# WHY: advance until Black Hawk A is hovering low at LZ right after deploying its rifle squad.
	for i: int in 32:
		game.step_once()
		if i == 22:
			var hp_early := WorldSpace.to_world(hawk_a.pos)
			var hb_early := WorldSpace.to_world(hawk_b.pos)
			world.effects.rotor_wash.pulse(hawk_a.id, hp_early, 1.15)
			world.effects.rotor_wash.pulse(hawk_b.id, hb_early, 1.0)
			world.effects.combat_vfx.spawn_smoke_screen(mid_world + Vector3(0.4, 0.0, 0.8), 1.15)
		await _frames(1)

	if game.sim.get_entity(sq_a.id) != null:
		sq_a.hp = sq_a.def.max_hp
	var abrams_ent := ctx.get("abrams_1") as Entity
	if abrams_ent != null and not abrams_ent.dead:
		pi.select([abrams_ent.id])
	else:
		pi.select([hawk_a.id])
	var hp := WorldSpace.to_world(hawk_a.pos)
	var hb := WorldSpace.to_world(hawk_b.pos)
	var sp := (
		WorldSpace.to_world(sq_a.pos)
		if game.sim.get_entity(sq_a.id) != null
		else lz_world + Vector3(0.4, 0.0, 0.8)
	)
	var ep := WorldSpace.to_world((ctx["t90_1"] as Entity).pos)
	var ap := WorldSpace.to_world((ctx["pantsir"] as Entity).pos)

	world.effects.rotor_wash.pulse(hawk_a.id, hp, 1.15)
	world.effects.rotor_wash.pulse(hawk_b.id, hb, 1.0)
	world.effects.combat_vfx.spawn_flares(hp + Vector3(0.0, 2.2, 0.0), Vector3(1.0, 0.0, 0.0))
	world.effects.combat_vfx.spawn_flares(hb + Vector3(0.0, 2.6, 0.0), Vector3(0.8, 0.0, -0.4))
	world.effects.fire_shot(
		ap, hp + Vector3(0.0, 2.0, 0.0), 2.0, EntityDef.Warhead.MISSILE, 0.6, 1.4, Vector3.INF, 1
	)
	world.effects.fire_shot(
		ap + Vector3(0.0, 0.0, 0.8),
		hb + Vector3(0.0, 2.3, 0.0),
		2.3,
		EntityDef.Warhead.HIGH_EXPLOSIVE,
		0.6,
		1.4,
		Vector3.INF,
		1
	)
	world.effects.fire_shot(sp, ep, 0.8, EntityDef.Warhead.BULLET, 0.4, 0.9, Vector3.INF, 0)
	world.effects.fire_shot(
		ep,
		lz_world + Vector3(-2.5, 0.0, 1.8),
		0.7,
		EntityDef.Warhead.ARMOR_PIERCING,
		1.2,
		1.1,
		Vector3.INF,
		1
	)
	world.effects.blast(mid_world + Vector3(3.2, 0.0, -1.6), true, 0.0)
	world.effects.blast(lz_world + Vector3(4.2, 0.0, 2.4), false, 0.0)
	for k: int in 20:
		world.effects.rotor_wash.pulse(hawk_a.id, hp, 1.15)
		world.effects.rotor_wash.pulse(hawk_b.id, hb, 1.0)
		await process_frame
	game.paused = true

	cam.set_spectator(false)
	cam.focus(mid_world)
	cam.set_zoom(40.0, true)
	await _sync_and_save(world, pi, out_dir.path_join("%s_strategic_40m.png" % tag))

	if tag == "after":
		root.size = LAPTOP_SIZE
		await _sync_and_save(world, pi, out_dir.path_join("after_strategic_40m_1440x900.png"))
		root.size = VIEWPORT_SIZE

	var hv := world.view_of(hawk_a.id)
	var hy := hv.model.position.y if hv != null and hv.model != null else 1.35
	var focus_pt := hp.lerp(sp, 0.38) + Vector3(0.4, hy * 0.52 + 0.55, 0.0)
	var spec_pos := focus_pt + Vector3(-4.6, 2.35, 4.1)
	cam.set_spectator(true)
	cam.spectator.set_pose(cam, spec_pos, focus_pt)
	await _sync_and_save(world, pi, out_dir.path_join("%s_close_4m.png" % tag))

	if tag == "after":
		var ap_ent := ctx.get("apache") as Entity
		if ap_ent != null and not ap_ent.dead:
			var ap_pos := WorldSpace.to_world(ap_ent.pos)
			var av := world.view_of(ap_ent.id)
			var ay := av.model.position.y if av != null and av.model != null else 3.8
			var af := ap_pos + Vector3(0.0, ay + 0.35, 0.0)
			cam.spectator.set_pose(cam, af + Vector3(3.6, 1.4, 3.8), af)
			await _sync_and_save(world, pi, out_dir.path_join("after_apache_close_5m.png"))
		var hf := hp + Vector3(0.0, hy + 0.45, 0.0)
		cam.spectator.set_pose(cam, hf + Vector3(3.9, 1.35, 3.5), hf)
		await _sync_and_save(world, pi, out_dir.path_join("after_uh60_close_5m.png"))


func _capture_base_oil(
	game: Game, world: WorldView, cam: RtsCamera, pi: PlayerInput, out_dir: String
) -> void:
	var sim := game.sim
	game.paused = false
	var base := sim.players[0].start_cell
	var cy := sim.spawn_building("construction_yard", 0, base + Vector2i(-2, -2))
	for b: Entity in sim.buildings_of(0):
		if b.def.id == "construction_yard" and b != cy:
			b.dead = true
	sim.spawn_building("power_plant", 0, base + Vector2i(3, -2))
	var ref := sim.spawn_building("refinery", 0, base + Vector2i(6, -1))
	var wf := sim.spawn_building("war_factory", 0, base + Vector2i(-2, 3))
	sim.spawn_building("helipad", 0, base + Vector2i(3, 3))
	var tanker := sim.spawn_unit("tanker", 0, base + Vector2i(8, -1))
	tanker.order = Entity.Order.HARVEST
	tanker.harvest_state = Entity.HarvestState.PUMPING
	tanker.cargo = 12
	sim.spawn_unit("abrams", 0, base + Vector2i(0, 7))
	sim.spawn_unit("transport_heli", 0, base + Vector2i(4, 4))
	SimEconomy.refresh_owned(sim)
	sim.players[0].credits = 4200
	sim.players[0].queue(EntityDef.Category.VEHICLE).append("abrams")
	sim.players[0].progress[EntityDef.Category.VEHICLE] = 5500
	pi.select([wf.id, tanker.id])
	for i: int in 10:
		game.step_once()
		await _frames(1)
	game.paused = true

	var base_w := WorldSpace.to_world(ref.pos).lerp(WorldSpace.to_world(cy.pos), 0.35)
	cam.set_spectator(false)
	cam.focus(base_w)
	cam.set_zoom(40.0, true)
	await _sync_and_save(world, pi, out_dir.path_join("after_base_oil_40m.png"))

	var b_focus := WorldSpace.to_world(tanker.pos) + Vector3(0.0, 1.1, 0.0)
	cam.set_spectator(true)
	cam.spectator.set_pose(cam, b_focus + Vector3(-4.2, 1.85, 3.9), b_focus)
	await _sync_and_save(world, pi, out_dir.path_join("after_base_oil_4m.png"))


func _sync_and_save(world: WorldView, pi: PlayerInput, path: String) -> void:
	TeamVisuals.sync_presentation()
	world.effects.sync_presentation()
	world.tactical_overlay.sync_presentation()
	pi.queue_redraw()
	await _frames(10)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print(
		(
			"  captured %s  zt=%.2f  particles=%d"
			% [path, Presentation.zoom_t(), world.effects.active_particle_count()]
		)
	)


func _record_movie(
	game: Game,
	world: WorldView,
	cam: RtsCamera,
	hawk_a: Entity,
	sq_a: Entity,
	lz_world: Vector3,
	mid_world: Vector3
) -> void:
	game.paused = false
	var fps := 30
	# WHY: 10 s close spectator tracking the hot drop, followed by 10 s strategic 40 m view.
	cam.set_spectator(true)
	for f: int in 10 * fps:
		var hp := WorldSpace.to_world(hawk_a.pos) if not hawk_a.dead else lz_world
		var sp := (
			WorldSpace.to_world(sq_a.pos) if game.sim.get_entity(sq_a.id) != null else lz_world
		)
		var hv := world.view_of(hawk_a.id)
		var hy := hv.model.position.y if hv != null and hv.model != null else 1.8
		var focus_pt := hp.lerp(sp, 0.35) + Vector3(0.0, hy * 0.5 + 0.45, 0.0)
		var angle := -0.75 + float(f) / float(10 * fps) * 0.65
		var cpos := focus_pt + Vector3(cos(angle) * 4.8, 1.75, sin(angle) * 4.8)
		cam.spectator.set_pose(cam, cpos, focus_pt)
		if f == 45:
			world.effects.combat_vfx.spawn_flares(
				hp + Vector3(0.0, hy, 0.0), Vector3(1.0, 0.0, 0.0)
			)
		if f == 95:
			world.effects.combat_vfx.spawn_smoke_screen(mid_world + Vector3(1.0, 0.0, 0.6), 1.1)
		if f == 145:
			world.effects.blast(mid_world + Vector3(3.0, 0.0, -1.4), true, 0.0)
		await process_frame

	cam.set_spectator(false)
	cam.focus(mid_world)
	cam.set_zoom(40.0, true)
	for f: int in 10 * fps:
		if f == 40:
			world.effects.combat_vfx.spawn_flares(
				lz_world + Vector3(2.0, 3.0, -1.0), Vector3(1.0, 0.0, 0.0)
			)
		if f == 120:
			world.effects.blast(mid_world + Vector3(2.4, 0.0, 1.2), true, 0.0)
		await process_frame


func _clear_initial(sim: Sim) -> void:
	for p: PlayerState in sim.players:
		sim.spawn_building("construction_yard", p.id, p.start_cell + Vector2i(-2, -2))
	for e: Entity in sim.entities.values():
		if not e.is_building():
			e.dead = true
	sim.step()


func _find_open_patch(map: MapData, w: int, h: int) -> Vector2i:
	var mid_x := Fx.div(map.width - w, 2)
	var mid_y := Fx.div(map.height - h, 2)
	for radius: int in range(0, 24, 2):
		for dy: int in range(-radius, radius + 1, 2):
			for dx: int in range(-radius, radius + 1, 2):
				var o := Vector2i(mid_x + dx, mid_y + dy)
				if _is_flat_open(map, o, w, h):
					return o
	return Vector2i(mid_x, mid_y)


func _is_flat_open(map: MapData, o: Vector2i, w: int, h: int) -> bool:
	if o.x < 4 or o.y < 4 or o.x + w >= map.width - 4 or o.y + h >= map.height - 4:
		return false
	for y: int in range(o.y, o.y + h):
		for x: int in range(o.x, o.x + w):
			var c := Vector2i(x, y)
			if map.terrain_at(c) != MapData.Terrain.GROUND or map.is_well(c):
				return false
	return true


func _frames(n: int) -> void:
	for i: int in n:
		await process_frame
