## Adaptive cross-fading music, ~6 dB explosion/radio ducking and biome/combat ambient bed.
class_name AudioAtmosphere
extends Node

enum MusicState { MENU, CALM, COMBAT }

const CROSSFADE_SEC := 2.4
const MUSIC_SILENT_DB := -44.0
const MUSIC_ACTIVE_DB := -2.0
const COMBAT_ENTER_INTENSITY := 0.52
const COMBAT_EXIT_INTENSITY := 0.24
const MIN_COMBAT_HOLD_SEC := 8.0
const INTENSITY_RISE_RATE := 1.4
const INTENSITY_FALL_RATE := 0.35

const DUCK_DB := -6.0
const DUCK_ATTACK_RATE := 24.0
const DUCK_RELEASE_RATE := 3.6

const AMB_SILENT_DB := -50.0
const AMB_WIND_DB := -15.0
const AMB_BIRDS_DB := -17.0
const AMB_DISTANT_ARTY_MAX_DB := -11.0
const AMB_DISTANT_ARMS_MAX_DB := -12.0

var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_state: MusicState = MusicState.MENU
var _active_music_key: String = "music_menu"
var _fade_t := 1.0
var _combat_intensity := 0.0
var _combat_energy := 0.0
var _battle_bed_intensity := 0.0
var _onscreen_fight_energy := 0.0
var _base_attack_timer := 0.0
var _combat_hold_timer := 0.0
var _in_menu := true

var _amb_wind: AudioStreamPlayer
var _amb_birds: AudioStreamPlayer
var _amb_artillery: AudioStreamPlayer
var _amb_small_arms: AudioStreamPlayer
var _biome: String = "desert"

var _duck_hold := 0.0
var _duck_db := 0.0
var _headless := false
var _stream_loader: Callable


## Initializes music and ambient players using `stream_loader(key, loop)` from AudioManager.
func setup(stream_loader: Callable, is_headless: bool) -> void:
	_stream_loader = stream_loader
	_headless = is_headless
	_music_a = AudioStreamPlayer.new()
	_music_a.bus = AudioCatalog.BUS_MUSIC_DUCK
	_music_a.volume_db = MUSIC_ACTIVE_DB
	add_child(_music_a)
	_music_b = AudioStreamPlayer.new()
	_music_b.bus = AudioCatalog.BUS_MUSIC_DUCK
	_music_b.volume_db = MUSIC_SILENT_DB
	add_child(_music_b)
	_amb_wind = _make_amb_player("ambience_desert_wind", AMB_SILENT_DB)
	_amb_birds = _make_amb_player("ambience_temperate_birds", AMB_SILENT_DB)
	_amb_artillery = _make_amb_player("ambience_distant_artillery", AMB_SILENT_DB)
	_amb_small_arms = _make_amb_player("ambience_distant_small_arms", AMB_SILENT_DB)
	set_menu_mode(true)


func _exit_tree() -> void:
	for p: AudioStreamPlayer in [
		_music_a,
		_music_b,
		_amb_wind,
		_amb_birds,
		_amb_artillery,
		_amb_small_arms,
	]:
		if p != null:
			p.stop()
			p.stream = null
	var idx := AudioServer.get_bus_index(AudioCatalog.BUS_MUSIC_DUCK)
	if idx != -1:
		AudioServer.set_bus_volume_db(idx, 0.0)


## Advances ducking, combat intensity, music crossfade and ambience levels by `dt` seconds.
func step(dt: float) -> void:
	_step_ducking(dt)
	_step_intensity_and_music(dt)
	_step_ambience(dt)


## Resets match combat intensity and selects the biome ambient bed.
func reset_match(biome: String) -> void:
	_combat_energy = 0.0
	_combat_intensity = 0.0
	_onscreen_fight_energy = 0.0
	_battle_bed_intensity = 0.0
	_base_attack_timer = 0.0
	_combat_hold_timer = 0.0
	_duck_hold = 0.0
	set_biome(biome)
	set_menu_mode(false)


## Crossfades smoothly between menu music and calm/combat match music.
func set_menu_mode(in_menu: bool) -> void:
	_in_menu = in_menu
	if in_menu:
		_combat_energy = 0.0
		_onscreen_fight_energy = 0.0
		_base_attack_timer = 0.0
		_transition_music(MusicState.MENU)
	elif _music_state == MusicState.MENU:
		_transition_music(MusicState.CALM)


## Selects the desert or temperate ambient wind/birds bed.
func set_biome(biome: String) -> void:
	_biome = "temperate" if biome == "temperate" else "desert"
	if _amb_wind == null or not _stream_loader.is_valid():
		return
	var wind_key := "ambience_temperate_wind" if _biome == "temperate" else "ambience_desert_wind"
	var wind_stream := _stream_loader.call(wind_key, true) as AudioStream
	if _amb_wind.stream != wind_stream:
		_amb_wind.stream = wind_stream
		if not _headless and wind_stream != null:
			_amb_wind.play()
	if not _headless:
		for p: AudioStreamPlayer in [_amb_birds, _amb_artillery, _amb_small_arms]:
			if p != null and p.stream != null and not p.playing:
				p.play()


## Feeds nearby fight energy and base-under-attack spikes into adaptive music and battle beds.
func add_combat(weight: float, near_cam: bool, is_own_base_hit: bool) -> void:
	if near_cam:
		_combat_energy = minf(_combat_energy + weight, 20.0)
		_onscreen_fight_energy = minf(_onscreen_fight_energy + weight, 16.0)
	if is_own_base_hit:
		_base_attack_timer = 10.0
		_combat_energy = maxf(_combat_energy, 10.0)
		_combat_intensity = maxf(_combat_intensity, COMBAT_ENTER_INTENSITY)


## Holds ~6 dB ducking on MusicDuck for `hold_sec` seconds.
func trigger_duck(hold_sec: float) -> void:
	_duck_hold = maxf(_duck_hold, hold_sec)


func music_state() -> MusicState:
	return _music_state


func active_music_key() -> String:
	return _active_music_key


func combat_intensity() -> float:
	return _combat_intensity


func battle_bed_intensity() -> float:
	return _battle_bed_intensity


func current_duck_db() -> float:
	return _duck_db


func ambience_gains_db() -> Dictionary[String, float]:
	return {
		"wind": _amb_wind.volume_db if _amb_wind != null else AMB_SILENT_DB,
		"birds": _amb_birds.volume_db if _amb_birds != null else AMB_SILENT_DB,
		"artillery": _amb_artillery.volume_db if _amb_artillery != null else AMB_SILENT_DB,
		"small_arms": _amb_small_arms.volume_db if _amb_small_arms != null else AMB_SILENT_DB,
	}


func _make_amb_player(key: String, initial_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = AudioCatalog.BUS_AMBIENCE
	p.volume_db = initial_db
	if _stream_loader.is_valid():
		p.stream = _stream_loader.call(key, true) as AudioStream
	add_child(p)
	if not _headless and p.stream != null:
		p.play()
	return p


func _step_ducking(dt: float) -> void:
	if _duck_hold > 0.0:
		_duck_hold = maxf(_duck_hold - dt, 0.0)
	var target := DUCK_DB if _duck_hold > 0.0 else 0.0
	var rate := DUCK_ATTACK_RATE if target < _duck_db else DUCK_RELEASE_RATE
	_duck_db = lerpf(_duck_db, target, 1.0 - exp(-rate * dt))
	if absf(_duck_db) < 0.02 and target == 0.0:
		_duck_db = 0.0
	var idx := AudioServer.get_bus_index(AudioCatalog.BUS_MUSIC_DUCK)
	if idx != -1:
		AudioServer.set_bus_volume_db(idx, _duck_db)


func _step_intensity_and_music(dt: float) -> void:
	_combat_energy = maxf(_combat_energy * exp(-0.45 * dt) - 0.15 * dt, 0.0)
	_onscreen_fight_energy = maxf(_onscreen_fight_energy * exp(-0.55 * dt) - 0.12 * dt, 0.0)
	if _base_attack_timer > 0.0:
		_base_attack_timer = maxf(_base_attack_timer - dt, 0.0)
	var raw := clampf(_combat_energy / 8.0, 0.0, 1.0)
	if _base_attack_timer > 0.0:
		raw = maxf(raw, 0.90)
	var rate := INTENSITY_RISE_RATE if raw > _combat_intensity else INTENSITY_FALL_RATE
	_combat_intensity = lerpf(_combat_intensity, raw, 1.0 - exp(-rate * dt))
	var raw_bed := clampf(_onscreen_fight_energy / 6.5, 0.0, 1.0)
	_battle_bed_intensity = lerpf(_battle_bed_intensity, raw_bed, 1.0 - exp(-1.6 * dt))

	if not _in_menu:
		if _music_state == MusicState.COMBAT:
			_combat_hold_timer = maxf(_combat_hold_timer - dt, 0.0)
			if _combat_intensity <= COMBAT_EXIT_INTENSITY and _combat_hold_timer <= 0.0:
				_transition_music(MusicState.CALM)
		elif _music_state == MusicState.CALM and _combat_intensity >= COMBAT_ENTER_INTENSITY:
			_combat_hold_timer = MIN_COMBAT_HOLD_SEC
			_transition_music(MusicState.COMBAT)

	if _fade_t < 1.0:
		_fade_t = minf(_fade_t + dt / CROSSFADE_SEC, 1.0)
		var ease_in := sin(_fade_t * PI * 0.5)
		var ease_out := cos(_fade_t * PI * 0.5)
		if _music_a != null:
			_music_a.volume_db = lerpf(MUSIC_SILENT_DB, MUSIC_ACTIVE_DB, ease_in)
		if _music_b != null:
			_music_b.volume_db = lerpf(MUSIC_SILENT_DB, MUSIC_ACTIVE_DB, ease_out)
			if _fade_t >= 1.0 and _music_b.playing:
				_music_b.stop()


func _transition_music(next_state: MusicState) -> void:
	var key := "music_calm"
	if next_state == MusicState.MENU:
		key = "music_menu"
	elif next_state == MusicState.COMBAT:
		key = "music_combat"
	var same := key == _active_music_key and _music_state == next_state
	_music_state = next_state
	_active_music_key = key
	if _music_a == null or _music_b == null or not _stream_loader.is_valid():
		return
	var stream := _stream_loader.call(key, true) as AudioStream
	if same and (_music_a.playing or _headless) and _music_a.stream == stream:
		return
	var old_a := _music_a
	_music_a = _music_b
	_music_b = old_a
	_music_a.stream = stream
	_music_a.volume_db = MUSIC_SILENT_DB
	_fade_t = 0.0
	if not _headless and stream != null:
		_music_a.play()


func _step_ambience(dt: float) -> void:
	if _amb_wind == null:
		return
	var smooth := 1.0 - exp(-2.5 * dt)
	var close_boost := (1.0 - Presentation.blend_t()) * 2.5
	var wind_target := AMB_SILENT_DB if _in_menu else (AMB_WIND_DB + close_boost)
	var birds_target := AMB_SILENT_DB
	if not _in_menu and _biome == "temperate":
		birds_target = AMB_BIRDS_DB + close_boost * 0.8 - _battle_bed_intensity * 9.0
	var arty_target := AMB_SILENT_DB
	var arms_target := AMB_SILENT_DB
	if not _in_menu and _battle_bed_intensity > 0.04:
		var bed_t := clampf((_battle_bed_intensity - 0.04) / 0.96, 0.0, 1.0)
		arty_target = lerpf(-38.0, AMB_DISTANT_ARTY_MAX_DB, sqrt(bed_t))
		arms_target = lerpf(-38.0, AMB_DISTANT_ARMS_MAX_DB, sqrt(bed_t))
	_amb_wind.volume_db = lerpf(_amb_wind.volume_db, wind_target, smooth)
	_amb_birds.volume_db = lerpf(_amb_birds.volume_db, birds_target, smooth)
	_amb_artillery.volume_db = lerpf(_amb_artillery.volume_db, arty_target, smooth)
	_amb_small_arms.volume_db = lerpf(_amb_small_arms.volume_db, arms_target, smooth)
