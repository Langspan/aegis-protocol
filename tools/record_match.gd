## Records a progress video of an AI-vs-AI match: base building, oil, the first big fight
## (RTS view and the C cinematic follow camera), air strikes and the end of the match.
## Run with Godot's Movie Maker so time advances exactly 1/30 s per frame:
##   godot --path . --write-movie <dir>/frame.png --fixed-fps 30 --resolution 1280x720 \
##     -s res://tools/record_match.gd -- [seed]
## then: ffmpeg -framerate 30 -i <dir>/frame%08d.png -pix_fmt yuv420p progress.mp4
extends SceneTree

const MAIN_SCENE := "res://scenes/main.tscn"
const FPS := 30

var _main: Node
var _game: Game
var _cam: RtsCamera


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var map_seed := int(args[0]) if args.size() > 0 else 7
	_main = (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(_main)
	await _frames(2)
	_main.call("start", "usa", 5, map_seed, true)
	_game = _main.get_node("Game")
	_cam = _main.get_node("RtsCamera")
	_cam.zoom = RtsCamera.DEFAULT_ZOOM

	_fast_forward_to(1200)
	_cam.focus(_base_center(0))
	await _seconds(7.0)

	_fast_forward_to(2400)
	_cam.focus(_base_center(1))
	await _seconds(6.0)

	_fast_forward_until_fight(9000)
	await _watch_fight(10.0)
	await _cinematic_follow(9.0)
	await _watch_fight(8.0)

	_fast_forward_until_fight(_game.sim.tick + 3000)
	await _watch_fight(8.0)
	await _cinematic_follow(7.0)

	var guard := 0
	while _game.sim.winner < 0 and guard < 30000:
		_game.paused = true
		_game.step_once()
		guard += 1
		if guard % 900 == 0:
			_game.paused = false
			_cam.focus(_fight_center())
			await _seconds(3.0)
	_game.paused = false
	_cam.focus(_fight_center())
	await _seconds(5.0)
	quit()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _seconds(s: float) -> void:
	await _frames(int(s * FPS))


func _fast_forward_to(tick: int) -> void:
	_game.paused = true
	while _game.sim.tick < tick and _game.sim.winner < 0:
		_game.step_once()
	_game.paused = false


func _fast_forward_until_fight(max_tick: int) -> void:
	_game.paused = true
	while _game.sim.tick < max_tick and _game.sim.winner < 0:
		_game.step_once()
		if _game.sim.tick % 15 == 0 and _fight_size() >= 6:
			break
	_game.paused = false


func _watch_fight(s: float) -> void:
	var steps := int(s)
	for i in steps:
		_cam.focus(_fight_center())
		await _seconds(1.0)


func _cinematic_follow(s: float) -> void:
	var ids: Array[int] = []
	var center := _fight_center()
	for e: Entity in _game.sim.entities.values():
		if e.dead or e.is_building() or not e.def.has_weapon():
			continue
		if WorldSpace.to_world(e.pos).distance_to(center) < 14.0:
			ids.append(e.id)
		if ids.size() >= 4:
			break
	if ids.is_empty():
		await _seconds(s)
		return
	_cam.set_follow_ids(ids)
	_cam.set_cinematic(true)
	await _seconds(s)
	_cam.set_cinematic(false)


func _base_center(player: int) -> Vector3:
	var sum := Vector3.ZERO
	var n := 0
	for b in _game.sim.buildings_of(player):
		sum += WorldSpace.to_world(b.pos)
		n += 1
	return sum / maxf(1.0, float(n))


## The midpoint of the closest pair of armed enemy units, weighted toward bigger crowds.
func _fight_center() -> Vector3:
	var best := INF
	var spot := _base_center(1)
	var units: Array[Entity] = []
	for e: Entity in _game.sim.entities.values():
		if not e.dead and not e.is_building() and e.def.has_weapon() and not e.def.is_air():
			units.append(e)
	for a in units:
		for b in units:
			if a.owner >= b.owner or not _game.sim.are_enemies(a.owner, b.owner):
				continue
			var d := WorldSpace.to_world(a.pos).distance_to(WorldSpace.to_world(b.pos))
			if d < best:
				best = d
				spot = (WorldSpace.to_world(a.pos) + WorldSpace.to_world(b.pos)) * 0.5
	return spot


func _fight_size() -> int:
	var center := _fight_center()
	var n := 0
	for e: Entity in _game.sim.entities.values():
		if e.dead or e.is_building() or not e.def.has_weapon():
			continue
		if WorldSpace.to_world(e.pos).distance_to(center) < 12.0:
			n += 1
	return n
