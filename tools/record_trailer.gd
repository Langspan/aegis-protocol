## Scripted 90-second launch trailer capture tool for Aegis Protocol (1920x1080 @ 60 fps).
## Stages each shot deterministically with fixed seeds, real sim units/buildings, eased Camera3D
## paths, and slow motion on impacts, designed to run under Godot Movie Maker (--write-movie).
## Usage:
##   godot --path . --fixed-fps 60 --write-movie <out.avi> -s res://tools/record_trailer.gd \
##     -- <shot_id> [review_dir] [font_dir]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const CARDS_SCRIPT := preload("res://tools/trailer_cards.gd")
const ACTS_SHOTS := preload("res://tools/trailer_shots_acts.gd")
const COMBAT_SHOTS := preload("res://tools/trailer_shots_combat.gd")
const EXTRA_SHOTS := preload("res://tools/trailer_shots_extra.gd")
const CLIMAX_SHOTS := preload("res://tools/trailer_shots_climax.gd")
const VIEWPORT_SIZE := Vector2i(1920, 1080)
const FPS := 60.0

var _review_dir := ""
var _font_dir := ""
var _frames_drawn := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var shot_id := args[0] if args.size() > 0 else "s01_cold_open"
	if args.size() > 1 and args[1] != "-":
		_review_dir = args[1]
		DirAccess.make_dir_recursive_absolute(_review_dir)
	if args.size() > 2 and args[2] != "-":
		_font_dir = args[2]

	# WHY: master trailer audio is mixed with music + layered game SFX in post.
	AudioServer.set_bus_mute(0, true)
	root.size = VIEWPORT_SIZE
	if _is_card(shot_id):
		await _record_card(shot_id)
	else:
		var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
		root.add_child(main)
		await step_frames(2)
		var handled := await _dispatch_shot(main, shot_id)
		if not handled:
			push_error("record_trailer: unknown shot_id '%s'" % shot_id)
		main.queue_free()
		await step_frames(2)
		UiTheme.clear_cache()
		WorldLook.clear_refs()
		ModelLibrary.clear_cache()
	Engine.time_scale = 1.0
	quit()


func _dispatch_shot(main: Node, shot_id: String) -> bool:
	if await ACTS_SHOTS.run_shot(self, main, shot_id):
		return true
	if await COMBAT_SHOTS.run_shot(self, main, shot_id):
		return true
	if await EXTRA_SHOTS.run_shot(self, main, shot_id):
		return true
	return await CLIMAX_SHOTS.run_shot(self, main, shot_id)


func _is_card(shot_id: String) -> bool:
	return (
		shot_id
		in [
			"c01_world_at_war",
			"c02_build_harvest",
			"c03_combined_arms",
			"c04_strategic_strike",
			"s16_title_card",
			"s16_social_title",
		]
	)


func _record_card(shot_id: String) -> void:
	var dur := 6.0 if shot_id.begins_with("s16_") else 1.5
	var total := int(roundf(dur * FPS))
	var card: Control = CARDS_SCRIPT.new()
	root.add_child(card)
	card.configure(shot_id, dur, _font_dir)
	await step_frames(2)
	begin_shot(shot_id, total)
	for f: int in total:
		card.set_time(float(f) / FPS)
		await tick_record_frame(shot_id, f, total)
	card.queue_free()
	await step_frames(1)


## Starts a deterministic match with clean camera and optional HUD visibility.
func start_match(
	main: Node, biome: String, map_id: String, map_seed: int, show_hud: bool
) -> Dictionary:
	main.call("start", "usa", 0, map_seed, false, "auto", biome, AiDifficulty.NORMAL, map_id)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var cam: RtsCamera = main.get_node("RtsCamera")
	var sidebar: Sidebar = main.get_node("UI/Sidebar")
	var hud: Hud = main.get_node("UI/Hud")
	var pi: PlayerInput = main.get_node("UI/PlayerInput")
	game.fog_enabled = false
	game.spectating = false
	game.local_player = 0
	game.speed = 1.0
	game.paused = false
	cam.cancel_fly_in()
	cam.edge_scroll = false
	cam.set_spectator(false)
	cam.set_cinematic(false)
	cam.set_yaw_deg(0.0, true)
	cam.set_zoom(RtsCamera.DEFAULT_ZOOM, true)
	sidebar.visible = show_hud
	hud.visible = show_hud
	pi.visible = show_hud
	pi.select([])
	return {"game": game, "world": world, "cam": cam, "sidebar": sidebar, "hud": hud, "pi": pi}


## Clears all entities and resets match win/defeat flags cleanly.
func clear_sim(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		e.dead = true
	sim.step()
	for p: PlayerState in sim.players:
		p.defeated = false
	sim.winner = -1


## Places a building at `cell` or nearest clear footprint within radius 7.
func place_clear(sim: Sim, def_id: String, owner: int, cell: Vector2i) -> Entity:
	var sz: Vector2i = Rules.get_def(def_id).footprint
	if _footprint_clear(sim, cell, sz):
		return sim.spawn_building(def_id, owner, cell)
	for r: int in range(1, 8):
		for dy: int in range(-r, r + 1):
			for dx: int in range(-r, r + 1):
				var c := cell + Vector2i(dx, dy)
				if _footprint_clear(sim, c, sz):
					return sim.spawn_building(def_id, owner, c)
	return sim.spawn_building(def_id, owner, cell)


## Spawns a transport helicopter already loaded with a rifle squad for HOT_DROP shots.
func spawn_loaded_heli(sim: Sim, owner: int, cell: Vector2i, facing: Vector2i) -> Entity:
	var heli := sim.spawn_unit("transport_heli", owner, cell)
	heli.facing = facing
	var sq := sim.spawn_unit("rifleman", owner, cell)
	sq.facing = Vector2i(Fx.ONE if owner == 0 else -Fx.ONE, 0)
	heli.passengers.append(sq)
	sim.entities.erase(sq.id)
	return heli


## Returns nearest walkable cell for ground placement.
func walkable(sim: Sim, cell: Vector2i) -> Vector2i:
	var w := sim.pathing.nearest_walkable(cell)
	return w if w != Pathing.NO_CELL else cell


## Returns oil well cells near `center` within square `radius`.
func wells_near(map: MapData, center: Vector2i, radius: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dy: int in range(-radius, radius + 1):
		for dx: int in range(-radius, radius + 1):
			var c := center + Vector2i(dx, dy)
			if map.is_well(c):
				out.append(c)
	return out


## Steps the sim deterministically before opening the camera recording window.
func warmup_sim(game: Game, ticks: int) -> void:
	game.paused = true
	for i: int in ticks:
		game.step_once()
	game.paused = false
	await step_frames(3)


## Keeps featured actor entities above 40% HP so choreography plays to completion.
func keep_alive(actors: Array[Entity]) -> void:
	for ent: Entity in actors:
		if ent != null and not ent.dead:
			var floor_hp := Fx.div(ent.def.max_hp * 2, 5)
			if ent.hp < floor_hp:
				ent.hp = floor_hp


## Logs exact Movie Maker start frame metadata for frame-accurate ffmpeg trimming.
func begin_shot(shot_id: String, frame_count: int) -> void:
	print(
		(
			'TRAILER_CLIP_META {"shot":"%s","start_frame":%d,"frames":%d,"fps":60}'
			% [shot_id, _frames_drawn, frame_count]
		)
	)


## Advances one recorded Movie Maker frame and writes 4 inspection PNGs if `review_dir` is set.
func tick_record_frame(shot_id: String, frame_idx: int, total_frames: int) -> void:
	await process_frame
	_frames_drawn += 1
	if _review_dir == "":
		return
	var marks := [
		0,
		Fx.div(total_frames, 3),
		Fx.div(total_frames * 2, 3),
		maxi(total_frames - 2, 0),
	]
	var tags: Array[String] = ["00", "33", "66", "95"]
	for m_idx: int in marks.size():
		if frame_idx == marks[m_idx]:
			await RenderingServer.frame_post_draw
			var out_p := _review_dir.path_join("%s_%s.png" % [shot_id, tags[m_idx]])
			root.get_texture().get_image().save_png(out_p)
			break


## Advances `n` rendered frames while keeping the Movie Maker frame counter accurate.
func step_frames(n: int) -> void:
	for i: int in n:
		await process_frame
		_frames_drawn += 1


## Smooth cubic ease-in-out helper.
func smooth(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func _footprint_clear(sim: Sim, origin: Vector2i, sz: Vector2i) -> bool:
	for dy: int in sz.y:
		for dx: int in sz.x:
			var c := origin + Vector2i(dx, dy)
			if not sim.map.is_passable(c) or sim.pathing.building_at.has(c):
				return false
	return true
