## Wires the match together: Game (sim clock), WorldView (3D), camera and UI.
extends Node3D

var _last_choice: Array = ["accord", 5, 7, false]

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
	input.setup(game, world, rts_camera)
	sidebar.setup(game, input, rts_camera)
	hud.setup(game, input)
	debug_menu.setup(game)
	start_menu.start_requested.connect(start)
	hud.play_again.connect(_show_menu)
	sidebar.visible = false


func start(faction: String, aggression: int, map_seed: int, spectate: bool) -> void:
	_last_choice = [faction, aggression, map_seed, spectate]
	game.tuning.ai_aggression = aggression
	game.start_match(map_seed, faction, spectate)
	var map := game.sim.map
	rts_camera.bounds = Rect2(
		0, 0, map.width * WorldSpace.CELL_SIZE, map.height * WorldSpace.CELL_SIZE
	)
	rts_camera.focus(WorldSpace.cell_center(game.local_state().start_cell) + Vector3(4, 0, -4))
	start_menu.visible = false
	sidebar.visible = true
	input.select([])


func _show_menu() -> void:
	start_menu.visible = true
