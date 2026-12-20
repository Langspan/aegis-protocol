## Unit selection and order confirmation voice playback: data-driven shuffle bags
## per (faction, class, kind), group representative selection, micro-order throttles,
## single active voice, explosion ducking and in-memory toggle (never touches saves).
class_name UnitVoice
extends Node

signal voice_played(entry: Dictionary)

const DATA_PATH := "res://data/audio/unit_voice.json"
const DEFAULT_SELECT_THROTTLE := 1.0
const DEFAULT_ORDER_THROTTLE := 0.7
const SHIFT_CHAIN_WINDOW_SEC := 2.5
const BASE_VOICE_DB := -4.5
const EXPLOSION_DUCK_DB := -7.5
const DUCK_ATTACK_RATE := 28.0
const DUCK_RELEASE_RATE := 4.2
const MAX_HISTORY := 256
const CLASS_PRIORITY: Array[String] = ["air", "vehicle", "infantry", "building"]

static var _enabled := true
static var _cached_catalog: Dictionary = {}

var _player: AudioStreamPlayer
var _streams: Dictionary[String, AudioStream] = {}
var _bags: Dictionary[String, Array] = {}
var _last_path: Dictionary[String, String] = {}
var _history: Array[Dictionary] = []
var _last_entry: Dictionary = {}
var _last_selected_ids: Array[int] = []
var _last_select_time := -99.0
var _last_order_time := -99.0
var _shift_chain_spoken := false
var _shift_chain_time := -99.0
var _throttle_select_sec := DEFAULT_SELECT_THROTTLE
var _throttle_order_sec := DEFAULT_ORDER_THROTTLE
var _clock := 0.0
var _explosion_duck_hold := 0.0
var _explosion_duck_db := 0.0
var _headless := false
var _rng := RandomNumberGenerator.new()


## Enables or disables unit voice playback in memory (tests never touch user saves).
static func set_enabled(on: bool) -> void:
	_enabled = on


## True when unit voice playback is enabled.
static func is_enabled() -> bool:
	return _enabled


## Loads and caches data/audio/unit_voice.json.
static func load_catalog() -> Dictionary:
	if not _cached_catalog.is_empty():
		return _cached_catalog
	if not FileAccess.file_exists(DATA_PATH):
		return {}
	var text := FileAccess.get_file_as_string(DATA_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_cached_catalog = parsed as Dictionary
	return _cached_catalog


## Maps an EntityDef to its voice class ("infantry", "vehicle", "air", "building").
static func class_for_def(def: EntityDef) -> String:
	if def == null:
		return ""
	if def.is_building():
		return "building"
	if def.is_air():
		return "air"
	if def.category == EntityDef.Category.INFANTRY:
		return "infantry"
	return "vehicle"


## Resolves a faction or national variant id to its base voice faction ("usa", "russia", "iran").
static func faction_for(faction: String) -> String:
	var base := Rules.base_faction_of(faction)
	if base == "russia" or base == "iran" or base == "usa":
		return base
	return "usa"


## Picks the single representative voice class for a selection owned by `owner`.
## Chooses the most numerous unit class, breaking ties by air > vehicle > infantry > building.
static func choose_representative_class(sim: Sim, owner: int, ids: Array[int]) -> String:
	if sim == null or ids.is_empty():
		return ""
	var unit_counts: Dictionary[String, int] = {}
	var has_building := false
	for id: int in ids:
		var e := sim.get_entity(id)
		if e == null or e.dead or e.owner != owner:
			continue
		var cls := class_for_def(e.def)
		if cls == "":
			continue
		if cls == "building":
			has_building = true
		else:
			unit_counts[cls] = int(unit_counts.get(cls, 0)) + 1
	if unit_counts.is_empty():
		return "building" if has_building else ""
	var best_cls := ""
	var best_count := -1
	for cls: String in CLASS_PRIORITY:
		var c := int(unit_counts.get(cls, 0))
		if c > best_count:
			best_count = c
			best_cls = cls
	return best_cls if best_count > 0 else ""


## Initializes the single voice AudioStreamPlayer routed to the UnitVoice bus.
func setup(is_headless: bool, rng_seed: int = 0) -> void:
	_headless = is_headless
	if rng_seed != 0:
		_rng.seed = rng_seed
	else:
		_rng.randomize()
	var cat := load_catalog()
	_throttle_select_sec = float(cat.get("throttle_select_sec", DEFAULT_SELECT_THROTTLE))
	_throttle_order_sec = float(cat.get("throttle_order_sec", DEFAULT_ORDER_THROTTLE))
	if _player == null:
		_player = AudioStreamPlayer.new()
		_player.bus = AudioCatalog.BUS_UNIT_VOICE
		_player.volume_db = BASE_VOICE_DB
		add_child(_player)


func _exit_tree() -> void:
	if _player != null:
		_player.stop()
		_player.stream = null
	_streams.clear()


## Advances voice clock and explosion ducking envelope by `dt` seconds.
func step(dt: float) -> void:
	var clamped := maxf(dt, 0.0)
	_clock += clamped
	if _player != null and not _enabled and _player.playing:
		_player.stop()
	if _explosion_duck_hold > 0.0:
		_explosion_duck_hold = maxf(_explosion_duck_hold - clamped, 0.0)
	var target := EXPLOSION_DUCK_DB if _explosion_duck_hold > 0.0 else 0.0
	var rate := DUCK_ATTACK_RATE if target < _explosion_duck_db else DUCK_RELEASE_RATE
	_explosion_duck_db = lerpf(_explosion_duck_db, target, 1.0 - exp(-rate * clamped))
	if absf(_explosion_duck_db) < 0.02 and target == 0.0:
		_explosion_duck_db = 0.0
	if _player != null:
		_player.volume_db = BASE_VOICE_DB + _explosion_duck_db


## Resets match-scoped throttles, selection state and history.
func reset_match() -> void:
	_last_selected_ids.clear()
	_last_select_time = -99.0
	_last_order_time = -99.0
	_shift_chain_spoken = false
	_shift_chain_time = -99.0
	_explosion_duck_hold = 0.0
	_explosion_duck_db = 0.0
	_history.clear()
	_last_entry.clear()
	if _player != null:
		_player.stop()
		_player.volume_db = BASE_VOICE_DB


## Ducks unit voices briefly under nearby big explosions (never the other way round).
func trigger_explosion_duck(hold_sec: float) -> void:
	_explosion_duck_hold = maxf(_explosion_duck_hold, hold_sec)


## Clears remembered selection when the player deselects everything.
func clear_selection_memory() -> void:
	_last_selected_ids.clear()


## Plays one selection acknowledgment for `ids` owned by `owner`, suppressing re-clicks < 1 s.
func play_selection(sim: Sim, owner: int, ids: Array[int], faction: String) -> bool:
	var own_ids := _sorted_own_ids(sim, owner, ids)
	if own_ids.is_empty():
		_last_selected_ids.clear()
		return false
	if not _enabled:
		_last_selected_ids = own_ids
		return false
	if own_ids == _last_selected_ids and (_clock - _last_select_time) < _throttle_select_sec:
		return false
	var cls := choose_representative_class(sim, owner, own_ids)
	if cls == "":
		return false
	var ok := _trigger_line(faction_for(faction), cls, "select")
	if ok:
		_last_selected_ids = own_ids
		_last_select_time = _clock
	return ok


## Plays one order confirmation for `ids` owned by `owner`, throttling micro-orders and shift spam.
func play_order(
	sim: Sim,
	owner: int,
	ids: Array[int],
	faction: String,
	kind: String,
	is_shift_queued: bool = false
) -> bool:
	if not _enabled:
		return false
	var own_ids := _sorted_own_ids(sim, owner, ids)
	if own_ids.is_empty():
		return false
	if not _allow_order(is_shift_queued):
		return false
	var cls := choose_representative_class(sim, owner, own_ids)
	if cls == "":
		return false
	var resolved_kind := (
		"order" if cls == "building" else (kind if kind in ["attack", "move", "order"] else "order")
	)
	var ok := _trigger_line(faction_for(faction), cls, resolved_kind)
	if ok:
		_last_order_time = _clock
		if is_shift_queued:
			_shift_chain_spoken = true
			_shift_chain_time = _clock
	return ok


## Plays a building operator acknowledgment when production is queued at a local facility.
func play_production_order(faction: String) -> bool:
	if not _enabled:
		return false
	if (_clock - _last_order_time) < _throttle_order_sec:
		return false
	var ok := _trigger_line(faction_for(faction), "building", "order")
	if ok:
		_last_order_time = _clock
		_shift_chain_spoken = false
	return ok


## Plays a local player's spoken voice line ("select", "move", "attack", "order", "production").
func play_game_voice(
	game: Game, kind: String, ids: Array[int] = [], is_shift_queued: bool = false
) -> bool:
	if game == null or not game.is_running() or game.spectating:
		return false
	var fac := game.local_state().faction
	if kind == "select":
		return play_selection(game.sim, game.local_player, ids, fac)
	if kind == "production":
		return play_production_order(fac)
	return play_order(game.sim, game.local_player, ids, fac, kind, is_shift_queued)


## Plays a line directly for `(faction, unit_class, kind)` without throttles (for tests).
func play_direct(faction: String, unit_class: String, kind: String) -> String:
	if not _enabled:
		return ""
	if _trigger_line(faction_for(faction), unit_class, kind):
		return str(_last_entry.get("path", ""))
	return ""


## Returns the most recently played voice event dictionary, or empty if none.
func last_played() -> Dictionary:
	return _last_entry.duplicate()


## Returns the timestamped voice playback history for this match.
func play_history() -> Array[Dictionary]:
	return _history.duplicate()


## Clears the recorded voice playback history.
func clear_history() -> void:
	_history.clear()
	_last_entry.clear()


## Current explosion-duck attenuation applied to the voice player in dB (<= 0).
func current_explosion_duck_db() -> float:
	return _explosion_duck_db


func _lines_for(faction: String, unit_class: String, kind: String) -> Array[String]:
	var out: Array[String] = []
	var f_map: Variant = load_catalog().get("factions", {})
	if not (f_map is Dictionary):
		return out
	var f_dict: Variant = (f_map as Dictionary).get(faction, {})
	var c_dict: Variant = (f_dict as Dictionary).get(unit_class, {}) if f_dict is Dictionary else {}
	var raw_list: Variant = (c_dict as Dictionary).get(kind, []) if c_dict is Dictionary else []
	if raw_list is Array:
		for item: Variant in raw_list:
			out.append(str(item))
	return out


func _allow_order(is_shift_queued: bool) -> bool:
	if is_shift_queued:
		if _shift_chain_spoken and (_clock - _shift_chain_time) < SHIFT_CHAIN_WINDOW_SEC:
			_shift_chain_time = _clock
			return false
		if (_clock - _last_order_time) < _throttle_order_sec:
			_shift_chain_spoken = true
			_shift_chain_time = _clock
			return false
		return true
	_shift_chain_spoken = false
	return (_clock - _last_order_time) >= _throttle_order_sec


func _trigger_line(faction: String, unit_class: String, kind: String) -> bool:
	var path := _next_from_bag(faction, unit_class, kind)
	if path == "":
		return false
	var stream := _stream_for(path)
	if stream == null:
		return false
	if _player != null:
		_player.bus = AudioCatalog.BUS_UNIT_VOICE
		_player.volume_db = BASE_VOICE_DB + _explosion_duck_db
		_player.pitch_scale = 1.0
		_player.stop()
		_player.stream = stream
		if not _headless:
			_player.play()
	var entry := {
		"time": _clock, "faction": faction, "unit_class": unit_class, "kind": kind, "path": path
	}
	_last_entry = entry
	if _history.size() >= MAX_HISTORY:
		_history.pop_front()
	_history.append(entry)
	voice_played.emit(entry)
	return true


func _next_from_bag(faction: String, unit_class: String, kind: String) -> String:
	var lines := _lines_for(faction, unit_class, kind)
	if lines.is_empty():
		return ""
	var key := "%s:%s:%s" % [faction, unit_class, kind]
	var bag: Array = _bags.get(key, [])
	if bag.is_empty():
		var count := lines.size()
		for i: int in count:
			bag.append(i)
		for i: int in range(count - 1, 0, -1):
			var j := _rng.randi_range(0, i)
			var tmp: int = bag[i]
			bag[i] = bag[j]
			bag[j] = tmp
		# WHY: pop_back() draws the tail first; swap if it matches the last played line.
		var prev_path := str(_last_path.get(key, ""))
		if count > 1 and prev_path != "" and lines[int(bag[count - 1])] == prev_path:
			var s := _rng.randi_range(0, count - 2)
			var hold: int = bag[count - 1]
			bag[count - 1] = bag[s]
			bag[s] = hold
		_bags[key] = bag
	var chosen := lines[int(bag.pop_back())]
	_last_path[key] = chosen
	return chosen


func _stream_for(path: String) -> AudioStream:
	if _streams.has(path):
		return _streams[path]
	if not ResourceLoader.exists(path):
		_streams[path] = null
		return null
	var stream := load(path) as AudioStream
	_streams[path] = stream
	return stream


func _sorted_own_ids(sim: Sim, owner: int, ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	if sim == null:
		return out
	for id: int in ids:
		var e := sim.get_entity(id)
		if e != null and not e.dead and e.owner == owner and not out.has(id):
			out.append(id)
	out.sort()
	return out
