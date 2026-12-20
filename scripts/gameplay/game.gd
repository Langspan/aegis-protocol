## Runs a local skirmish: owns the Sim and steps it at a fixed rate.
## The only way in is issue(Command): swap this node for a network session
## later and nothing else has to change.
class_name Game
extends Node

signal match_started
signal sim_events(events: Array[Dictionary])
signal match_over(winner: int)

const MAX_STEPS_PER_FRAME := 6
const OTHER_FACTION := {"usa": "russia", "russia": "usa", "iran": "usa"}

var sim: Sim
var tuning := SimTuning.new()
var local_player: int = 0
var spectating := false
var biome: String = "desert"
var map_id: String = MapData.MAP_RANDOM
var fog_enabled := true
var paused := false
var speed := 1.0
var alpha := 0.0
var _accumulator := 0.0


func start_match(
	map_seed: int,
	faction: String,
	spectate := false,
	map_biome: String = "desert",
	selected_map_id: String = MapData.MAP_RANDOM,
	enemy_faction: String = ""
) -> void:
	biome = map_biome if map_biome == "temperate" else "desert"
	map_id = selected_map_id if selected_map_id != "" else MapData.MAP_RANDOM
	sim = Sim.new()
	sim.tuning = tuning
	spectating = spectate
	fog_enabled = not spectate
	var opp := (
		enemy_faction
		if enemy_faction != ""
		else str(OTHER_FACTION.get(Rules.base_faction_of(faction), "russia"))
	)
	var factions: Array[String] = [faction, opp]
	sim.setup(map_seed, factions, [spectate, true], map_id)
	_accumulator = 0.0
	paused = false
	match_started.emit()


func is_running() -> bool:
	return sim != null


## Stops the active match cleanly when returning to menus or the campaign map.
func stop_match() -> void:
	sim = null
	paused = false
	_accumulator = 0.0


func local_state() -> PlayerState:
	return sim.players[local_player]


## Player id whose fog of war is rendered, or -1 when fog is disabled (spectate/debug).
func fog_viewer() -> int:
	if not is_running() or not fog_enabled:
		return -1
	return local_player


func issue(cmd: Command) -> void:
	if sim == null or spectating:
		return
	cmd.player = local_player
	sim.issue(cmd)


func step_once() -> void:
	sim.step()
	if not sim.events.is_empty():
		sim_events.emit(sim.events.duplicate())
	for e in sim.events:
		if e["type"] == "victory":
			match_over.emit(int(e["player"]))


func _process(delta: float) -> void:
	if sim == null or paused:
		return
	var step := 1.0 / Rules.TICKS_PER_SECOND
	_accumulator += delta * speed
	var steps := 0
	while _accumulator >= step and steps < MAX_STEPS_PER_FRAME:
		step_once()
		_accumulator -= step
		steps += 1
	if steps == MAX_STEPS_PER_FRAME:
		_accumulator = 0.0
	alpha = clampf(_accumulator / step, 0.0, 1.0)
