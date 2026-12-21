## Wires the match together: Game (sim clock), WorldView (3D), camera and UI.
extends Node3D

var campaign_screen: CampaignScreen
var _last_choice: Array = [
	"usa", 5, 7, false, "auto", "desert", AiDifficulty.NORMAL, MapData.MAP_RANDOM
]
var _campaign_battle: Dictionary = {}

@onready var game: Game = $Game
@onready var world: WorldView = $WorldView
@onready var rts_camera: RtsCamera = $RtsCamera
@onready var input: PlayerInput = $UI/PlayerInput
@onready var sidebar: Sidebar = $UI/Sidebar
@onready var hud: Hud = $UI/Hud
@onready var start_menu: StartMenu = $UI/StartMenu
@onready var debug_menu: DebugMenu = $UI/DebugMenu


func _ready() -> void:
	GraphicsSettings.load_from_save()
	GraphicsSettings.bind_viewport(get_viewport())
	var env: WorldEnvironment = $WorldEnvironment
	WorldLook.apply(env.environment, $Sun)
	world.bind(game)
	rts_camera.bind(game)
	input.setup(game, world, rts_camera)
	sidebar.setup(game, input, rts_camera)
	hud.setup(game, input)
	debug_menu.setup(game)
	start_menu.start_requested.connect(start)
	start_menu.new_campaign_requested.connect(open_new_campaign)
	start_menu.continue_campaign_requested.connect(open_continue_campaign)
	hud.play_again.connect(_on_hud_return)
	campaign_screen = CampaignScreen.new()
	campaign_screen.visible = false
	campaign_screen.battle_requested.connect(start_campaign_battle)
	campaign_screen.return_to_menu_requested.connect(_show_menu)
	$UI.add_child(campaign_screen)
	$UI.move_child(campaign_screen, start_menu.get_index())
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
	map_id: String = MapData.MAP_RANDOM,
	enemy_faction: String = ""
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
	GraphicsSettings.bind_viewport(get_viewport())
	var env: WorldEnvironment = $WorldEnvironment
	WorldLook.apply(env.environment, $Sun, biome)
	if _campaign_battle.is_empty():
		game.tuning.player_starting_credits.clear()
		game.tuning.player_allowed_defs.clear()
		hud.set_return_label("PLAY AGAIN")
	else:
		hud.set_return_label("RETURN TO CAMPAIGN")
	game.tuning.ai_aggression = aggression
	game.tuning.ai_personality = personality
	game.tuning.ai_difficulty = resolved_diff
	game.start_match(map_seed, faction, spectate, biome, resolved_map, enemy_faction)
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
	campaign_screen.visible = false
	OverlayPolicy.clear_override()
	sidebar.visible = OverlayPolicy.is_enabled(OverlayPolicy.LAYER_SCREEN_WIDGETS)
	hud.visible = true
	input.select([])


## Opens the Campaign map screen with a fresh Fronts campaign.
func open_new_campaign(campaign_seed: int = 303) -> void:
	_campaign_battle.clear()
	game.stop_match()
	world.audio.set_menu_mode(true)
	start_menu.visible = false
	sidebar.visible = false
	hud.visible = false
	campaign_screen.visible = true
	campaign_screen.start_new(campaign_seed)


## Opens the Campaign map screen by loading the saved campaign from SaveStore.
func open_continue_campaign() -> void:
	if not campaign_screen.load_saved():
		open_new_campaign()
		return
	_campaign_battle.clear()
	game.stop_match()
	world.audio.set_menu_mode(true)
	start_menu.visible = false
	sidebar.visible = false
	hud.visible = false
	campaign_screen.visible = true


## Launches a real-time Aegis battle from a CampaignBattle setup dictionary.
func start_campaign_battle(setup: Dictionary) -> void:
	if setup.is_empty():
		return
	_campaign_battle = setup
	game.tuning.player_starting_credits = [
		int(setup.get("player_credits", 5000)),
		int(setup.get("enemy_credits", 5000)),
	]
	game.tuning.player_allowed_defs = [
		setup.get("player_allowed_defs", []) as Array,
		setup.get("enemy_allowed_defs", []) as Array,
	]
	start(
		str(setup.get("player_faction", "usa")),
		int(setup.get("aggression", 5)),
		int(setup.get("map_seed", 7)),
		false,
		str(setup.get("personality", "auto")),
		str(setup.get("biome", "desert")),
		str(setup.get("difficulty", AiDifficulty.NORMAL)),
		str(setup.get("map_id", MapData.MAP_RANDOM)),
		str(setup.get("enemy_faction", ""))
	)


## Applies the active battle's outcome back to CampaignSim and returns to the campaign map.
func finish_campaign_battle() -> Dictionary:
	if _campaign_battle.is_empty() or not game.is_running():
		return {}
	var res := CampaignBattle.evaluate_battle_result(game.sim, game.local_player, _campaign_battle)
	_campaign_battle.clear()
	game.tuning.player_starting_credits.clear()
	game.tuning.player_allowed_defs.clear()
	game.stop_match()
	world.audio.set_menu_mode(true)
	sidebar.visible = false
	hud.visible = false
	campaign_screen.visible = true
	campaign_screen.apply_battle_result(res)
	return res


func _on_hud_return() -> void:
	if not _campaign_battle.is_empty():
		finish_campaign_battle()
		return
	_show_menu()


func _local_mcv_world(fallback: Vector3) -> Vector3:
	for u in game.sim.units_of(game.local_player):
		if u.def.deploys_to != "":
			return WorldSpace.to_world(u.pos)
	return fallback


func _show_menu() -> void:
	_campaign_battle.clear()
	game.stop_match()
	world.audio.set_menu_mode(true)
	start_menu.visible = true
	campaign_screen.visible = false
	sidebar.visible = false
	hud.visible = false
	start_menu.refresh_campaign_buttons()
