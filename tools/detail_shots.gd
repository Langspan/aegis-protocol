## Renders close-up detail shots proving turret aiming, gun recoil, weapon props,
## animated 6-man rifle squads, muzzle flashes, and per-HP soldier casualties.
## Usage: godot --path . -s res://tools/detail_shots.gd -- <out_dir> [width] [height]
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir := args[0] if args.size() > 0 else OS.get_user_data_dir()
	DirAccess.make_dir_recursive_absolute(out_dir)
	var width := int(args[1]) if args.size() > 1 else 1600
	var height := int(args[2]) if args.size() > 2 else 900
	root.size = Vector2i(width, height)
	var main: Node = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await _frames(3)
	var cam := Camera3D.new()
	cam.fov = 34.0
	cam.far = 350.0
	main.add_child(cam)
	await _shot_tank_turret_firing(main, cam, out_dir)
	await _shot_ifv_and_t90m(main, cam, out_dir)
	await _shot_rifle_squad_firing(main, cam, out_dir)
	await _shot_squad_casualties(main, cam, out_dir)
	main.queue_free()
	await _frames(2)
	ModelLibrary.clear_cache()
	quit()


func _shot_tank_turret_firing(main: Node, cam: Camera3D, out_dir: String) -> void:
	var ctx := await _fresh_stage(main, cam)
	var game: Game = ctx["game"]
	var sim: Sim = ctx["sim"]
	var world: WorldView = ctx["world"]
	var center := _find_open_patch(sim)
	var abrams := sim.spawn_unit("abrams", 0, center)
	abrams.facing = Vector2i(0, -1000)
	var t90 := sim.spawn_unit("t90m", 1, center + Vector2i(4, -1))
	t90.facing = Vector2i(0, 1000)
	await _frames(2)
	_issue_attack(sim, 0, abrams, t90, 40)
	_issue_attack(sim, 1, t90, abrams, 40)
	game.step_once()
	# WHY: let turrets slew ~75 deg onto their flanking targets while hulls keep spawn facing.
	await _wait_seconds(0.75)
	_arm_instant_shot(abrams)
	game.step_once()
	var av := world.view_of(abrams.id)
	var tv := world.view_of(t90.id)
	var pos := av.position
	var tpos := tv.position
	_aim(cam, pos + Vector3(-2.3, 1.85, 3.4), pos.lerp(tpos, 0.32) + Vector3(0.0, 0.85, 0.0))
	await _frames(1)
	await _capture(out_dir.path_join("01_tank_turret_firing.png"))


func _shot_ifv_and_t90m(main: Node, cam: Camera3D, out_dir: String) -> void:
	var ctx := await _fresh_stage(main, cam)
	var game: Game = ctx["game"]
	var sim: Sim = ctx["sim"]
	var world: WorldView = ctx["world"]
	var center := _find_open_patch(sim)
	var ifv := sim.spawn_unit("ifv", 0, center)
	ifv.facing = Vector2i(0, -1000)
	var t90 := sim.spawn_unit("t90m", 1, center + Vector2i(3, 1))
	t90.facing = Vector2i(0, 1000)
	await _frames(2)
	_issue_attack(sim, 0, ifv, t90, 40)
	_issue_attack(sim, 1, t90, ifv, 40)
	game.step_once()
	await _wait_seconds(0.75)
	_arm_instant_shot(ifv)
	_arm_instant_shot(t90)
	game.step_once()
	var iv := world.view_of(ifv.id)
	var tv := world.view_of(t90.id)
	var mid := (iv.position + tv.position) * 0.5
	_aim(cam, mid + Vector3(-1.2, 2.25, 5.8), mid + Vector3(0.0, 0.75, 0.0))
	await _frames(1)
	await _capture(out_dir.path_join("02_ifv_and_t90m_turrets.png"))


func _shot_rifle_squad_firing(main: Node, cam: Camera3D, out_dir: String) -> void:
	var ctx := await _fresh_stage(main, cam)
	var game: Game = ctx["game"]
	var sim: Sim = ctx["sim"]
	var world: WorldView = ctx["world"]
	var center := _find_open_patch(sim)
	var rifles := sim.spawn_unit("rifleman", 0, center)
	rifles.facing = Vector2i(1000, -300)
	var rockets := sim.spawn_unit("rocket_soldier", 0, center + Vector2i(-1, 2))
	rockets.facing = Vector2i(1000, -300)
	var target := sim.spawn_unit("rifleman", 1, center + Vector2i(3, -1))
	target.facing = Vector2i(-1000, 300)
	await _frames(2)
	_issue_attack(sim, 0, rifles, target, 40)
	_issue_attack(sim, 0, rockets, target, 40)
	game.step_once()
	await _frames(2)
	_arm_instant_shot(rifles)
	_arm_instant_shot(rockets)
	game.step_once()
	var rv := world.view_of(rifles.id)
	var pos := rv.position
	_aim(cam, pos + Vector3(0.4, 1.3, 3.2), pos + Vector3(0.2, 0.6, 0.05))
	await _frames(1)
	await _capture(out_dir.path_join("03_rifle_squad_firing.png"))


func _shot_squad_casualties(main: Node, cam: Camera3D, out_dir: String) -> void:
	var ctx := await _fresh_stage(main, cam)
	var game: Game = ctx["game"]
	var sim: Sim = ctx["sim"]
	var world: WorldView = ctx["world"]
	var center := _find_open_patch(sim)
	var rifles := sim.spawn_unit("rifleman", 0, center)
	rifles.facing = Vector2i(1000, 0)
	var enemy := sim.spawn_unit("abrams", 1, center + Vector2i(4, 0))
	enemy.facing = Vector2i(-1000, 0)
	await _frames(2)
	_issue_attack(sim, 0, rifles, enemy, 40)
	game.step_once()
	# WHY: drop squad HP to 50% and wait ~1.1 s so 3 fallen soldiers collapse onto the ground.
	rifles.hp = Fx.div(rifles.def.max_hp, 2)
	await _wait_seconds(1.1)
	_arm_instant_shot(rifles)
	game.step_once()
	var rv := world.view_of(rifles.id)
	var pos := rv.position
	_aim(cam, pos + Vector3(-0.2, 1.55, 3.2), pos + Vector3(0.1, 0.42, 0.0))
	await _frames(1)
	await _capture(out_dir.path_join("04_squad_casualties.png"))


func _fresh_stage(main: Node, cam: Camera3D) -> Dictionary:
	main.start("usa", 0, 7, true)
	var game: Game = main.get_node("Game")
	var world: WorldView = main.get_node("WorldView")
	var ui: CanvasLayer = main.get_node("UI")
	game.paused = true
	ui.visible = false
	cam.current = true
	return {"game": game, "sim": game.sim, "world": world}


func _find_open_patch(sim: Sim) -> Vector2i:
	for cy: int in range(18, 46):
		for cx: int in range(18, 46):
			var ok := true
			for dy: int in range(-4, 6):
				for dx: int in range(-4, 7):
					var c := Vector2i(cx + dx, cy + dy)
					if not sim.map.is_passable(c) or sim.map.oil_at(c) > 0:
						ok = false
						break
				if not ok:
					break
			if ok:
				return Vector2i(cx, cy)
	return Vector2i(24, 38)


func _issue_attack(sim: Sim, player: int, attacker: Entity, target: Entity, delay: int) -> void:
	var cmd := Command.make(Command.Type.ATTACK, player, [attacker.id])
	cmd.target_id = target.id
	sim.issue(cmd)
	attacker.cooldown = delay
	for ws: WeaponState in attacker.weapon_states:
		ws.cooldown = delay


func _arm_instant_shot(e: Entity) -> void:
	e.cooldown = 0
	for ws: WeaponState in e.weapon_states:
		ws.cooldown = 0
		ws.aim_left = 0


func _aim(cam: Camera3D, from: Vector3, to: Vector3) -> void:
	cam.look_at_from_position(from, to, Vector3.UP)


func _wait_seconds(seconds: float) -> void:
	await create_timer(seconds).timeout


func _frames(count: int) -> void:
	for i: int in count:
		await process_frame


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(path)
	print("saved ", path)
