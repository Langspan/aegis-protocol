## Wires the match together: Game (sim clock), WorldView (3D), camera and UI.
extends Node3D

var _last_choice: Array = [
	"usa", 5, 7, false, "auto", "desert", AiDifficulty.NORMAL, MapData.MAP_RANDOM
]

@onready var game: Game = $Game
@onready var world: WorldView = $WorldView
@onready var rts_camera: RtsCamera = $RtsCamera
@onready var input: PlayerInput = $UI/PlayerInput
@onready var sidebar: Sidebar = $UI/Sidebar
@onready var hud: Hud = $UI/Hud
@onready var start_menu: StartMenu = $UI/StartMenu
@onready var debug_menu: DebugMenu = $UI/DebugMenu


func _ready() -> void:
	var env: WorldEnvironment = $WorldEnvironment
	WorldLook.apply(env.environment, $Sun)
	world.bind(game)
	rts_camera.bind(game)
	input.setup(game, world, rts_camera)
	sidebar.setup(game, input, rts_camera)
	hud.setup(game, input)
	debug_menu.setup(game)
	start_menu.start_requested.connect(start)
	hud.play_again.connect(_show_menu)
	sidebar.visible = false
	hud.visible = false


## Launches a local skirmish match with the chosen faction, difficulty, seed, style, biome and map.
func start(
	faction: String,
	aggression: int,
	map_seed: int,
	spectate: bool,
	personality: String = "auto",
	biome: String = "desert",
	difficulty: String = "",
	map_id: String = MapData.MAP_RANDOM
) -> void:
	var resolved_diff := (
		AiDifficulty.normalize(difficulty)
		if AiDifficulty.ALL.has(difficulty)
		else AiDifficulty.from_aggression(aggression)
	)
	var resolved_map := map_id if map_id != "" else MapData.MAP_RANDOM
	_last_choice = [
		faction, aggression, map_seed, spectate, personality, biome, resolved_diff, resolved_map
	]
	var env: WorldEnvironment = $WorldEnvironment
	WorldLook.apply(env.environment, $Sun, biome)
	game.tuning.ai_aggression = aggression
	game.tuning.ai_personality = personality
	game.tuning.ai_difficulty = resolved_diff
	game.start_match(map_seed, faction, spectate, biome, resolved_map)
	var map := game.sim.map
	rts_camera.bounds = Rect2(
		0, 0, map.width * WorldSpace.CELL_SIZE, map.height * WorldSpace.CELL_SIZE
	)
	var start_pos := WorldSpace.cell_center(game.local_state().start_cell)
	var focus_pos := start_pos + Vector3(4, 0, -4)
	rts_camera.focus(focus_pos)
	if not spectate and DisplayServer.get_name() != "headless":
		rts_camera.start_fly_in(_local_mcv_world(start_pos), focus_pos)
	start_menu.visible = false
	sidebar.visible = true
	hud.visible = true
	input.select([])


func _local_mcv_world(fallback: Vector3) -> Vector3:
	for u in game.sim.units_of(game.local_player):
		if u.def.deploys_to != "":
			return WorldSpace.to_world(u.pos)
	return fallback


func _show_menu() -> void:
	world.audio.set_menu_mode(true)
	start_menu.visible = true
	hud.visible = false
