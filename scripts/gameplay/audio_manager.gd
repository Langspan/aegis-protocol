## Central RTS audio system: 3D/2D pooled SFX with throttling and 4-80 m attenuation,
## faction radio tones/alerts, plus AudioAtmosphere for adaptive music, ducking and ambience.
class_name AudioManager
extends Node3D

const VOICES_3D := 14
const VOICES_2D := 8
const MAX_ACTIVE_VOICES := 18
const MAX_COMBAT_SOUNDS_PER_SEC := 14.0
const COMBAT_BURST_CAP := 3.0
const MAX_AUDIBLE_DIST := 130.0
const COMBAT_CAMERA_RADIUS := 78.0

## 3D attenuation tuned for the 4-80 m RTS camera (louder & crisper close up, soft at overview).
const UNIT_SIZE_3D := 18.0
const MAX_DIST_3D := 135.0
const PANNING_3D := 0.85
const FILTER_CUTOFF_CLOSE := 9500.0
const FILTER_CUTOFF_STRATEGIC := 4800.0
const FILTER_DB_3D := -14.0

var unit_voice := UnitVoice.new()
var _atmosphere := AudioAtmosphere.new()
var _players_3d: Array[AudioStreamPlayer3D] = []
var _players_2d: Array[AudioStreamPlayer] = []
var _voice_end_3d: PackedFloat64Array = PackedFloat64Array()
var _voice_end_2d: PackedFloat64Array = PackedFloat64Array()
var _cursor_3d := 0
var _cursor_2d := 0
var _radio_ack_player: AudioStreamPlayer
var _radio_alert_player: AudioStreamPlayer

var _streams: Dictionary[String, AudioStream] = {}
var _last_played: Dictionary[String, float] = {}
var _combat_budget := COMBAT_BURST_CAP
var _clock := 0.0
var _camera_focus := Vector3.ZERO
var _has_camera_focus := false
var _headless := false


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	_init_pools()
	_radio_ack_player = AudioStreamPlayer.new()
	_radio_ack_player.bus = AudioCatalog.BUS_RADIO
	add_child(_radio_ack_player)
	_radio_alert_player = AudioStreamPlayer.new()
	_radio_alert_player.bus = AudioCatalog.BUS_RADIO
	add_child(_radio_alert_player)
	_atmosphere.name = "AudioAtmosphere"
	add_child(_atmosphere)
	_atmosphere.setup(_stream_for, _headless)
	unit_voice.name = "UnitVoice"
	add_child(unit_voice)
	unit_voice.setup(_headless)


func _exit_tree() -> void:
	for p: AudioStreamPlayer3D in _players_3d:
		p.stop()
		p.stream = null
	for p: AudioStreamPlayer in _players_2d:
		p.stop()
		p.stream = null
	for p: AudioStreamPlayer in [_radio_ack_player, _radio_alert_player]:
		if p != null:
			p.stop()
			p.stream = null
	_streams.clear()


func _process(delta: float) -> void:
	_update_camera_focus()
	step(delta)


## Advances timers, rate budget, adaptive music, ambience and ducking by `delta` seconds.
func step(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	_clock += dt
	_combat_budget = minf(_combat_budget + dt * MAX_COMBAT_SOUNDS_PER_SEC, COMBAT_BURST_CAP)
	_atmosphere.step(dt)
	unit_voice.step(dt)


## Resets match-scoped combat state when a new match begins.
func reset_match(biome: String = "desert") -> void:
	_last_played.clear()
	_combat_budget = COMBAT_BURST_CAP
	_atmosphere.reset_match(biome)
	unit_voice.reset_match()


## Switches between menu music and in-match adaptive calm/combat music.
func set_menu_mode(in_menu: bool) -> void:
	_atmosphere.set_menu_mode(in_menu)


## Sets the active biome ("desert" or "temperate") for the ambient wind/birds bed.
func set_biome(biome: String) -> void:
	_atmosphere.set_biome(biome)


## Records a combat event at `world_pos` to drive adaptive music and distant battle ambience.
func report_combat_event(world_pos: Vector3, weight: float, is_own_base_hit: bool = false) -> void:
	var dx := world_pos.x - _camera_focus.x
	var dz := world_pos.z - _camera_focus.z
	var near_cam := not _has_camera_focus or Vector2(dx, dz).length() <= COMBAT_CAMERA_RADIUS
	_atmosphere.add_combat(weight, near_cam, is_own_base_hit)
	if is_own_base_hit:
		play_radio_alert("base_under_attack")


## Plays a positional 3D SFX at `world_pos` if cooldown, rate budget, distance and voice cap allow.
func play_sfx_3d(
	key: String, world_pos: Vector3, pitch_jitter: float = 0.06, is_combat: bool = true
) -> bool:
	if _has_camera_focus and _camera_distance_to(world_pos) > MAX_AUDIBLE_DIST:
		return false
	if not _can_trigger(key, is_combat):
		return false
	var slot := _acquire_slot_3d()
	if slot < 0:
		return false
	var stream := _stream_for(key, false)
	if stream == null:
		return false
	_mark_triggered(key, is_combat)
	_voice_end_3d[slot] = _clock + AudioCatalog.voice_duration_for(key)
	var bus := AudioCatalog.bus_for(key)
	var p := _players_3d[slot]
	p.bus = bus
	p.global_position = world_pos
	var close_w := 1.0 - Presentation.blend_t()
	p.volume_db = AudioCatalog.base_db_for(key) + close_w * 2.5
	p.attenuation_filter_cutoff_hz = lerpf(FILTER_CUTOFF_STRATEGIC, FILTER_CUTOFF_CLOSE, close_w)
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter) if pitch_jitter > 0.0 else 1.0
	p.stream = stream
	if not _headless:
		p.play()
	if bus == AudioCatalog.BUS_EXPLOSIONS:
		trigger_duck(0.55 if key == "bomb" else 0.40)
		unit_voice.trigger_explosion_duck(0.65 if key == "bomb" else 0.45)
	return true


## Plays a non-positional 2D sound (UI, global alerts, aircraft passes) on its assigned bus.
func play_sfx_2d(key: String, pitch_jitter: float = 0.0) -> bool:
	var bus := AudioCatalog.bus_for(key)
	var is_combat := bus == AudioCatalog.BUS_WEAPONS or bus == AudioCatalog.BUS_EXPLOSIONS
	if not _can_trigger(key, is_combat):
		return false
	var slot := _acquire_slot_2d()
	if slot < 0:
		return false
	var stream := _stream_for(key, false)
	if stream == null:
		return false
	_mark_triggered(key, is_combat)
	_voice_end_2d[slot] = _clock + AudioCatalog.voice_duration_for(key)
	var p := _players_2d[slot]
	p.bus = bus
	p.volume_db = AudioCatalog.base_db_for(key)
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter) if pitch_jitter > 0.0 else 1.0
	p.stream = stream
	if not _headless:
		p.play()
	if bus == AudioCatalog.BUS_EXPLOSIONS:
		trigger_duck(0.55 if key == "bomb" else 0.40)
		unit_voice.trigger_explosion_duck(0.65 if key == "bomb" else 0.45)
	elif bus == AudioCatalog.BUS_RADIO:
		trigger_duck(0.45)
	return true


## Plays a faction-distinct radio tone (no voices) on select, move or attack; throttled.
func play_radio_ack(faction: String, kind: String) -> bool:
	var cd := AudioCatalog.cooldown_for("radio_ack")
	if _clock - float(_last_played.get("radio_ack", -99.0)) < cd:
		return false
	var key := AudioCatalog.radio_ack_key(faction, kind)
	var stream := _stream_for(key, false)
	if stream == null:
		return false
	_last_played["radio_ack"] = _clock
	if _radio_ack_player != null:
		_radio_ack_player.bus = AudioCatalog.BUS_RADIO
		_radio_ack_player.volume_db = AudioCatalog.base_db_for(key)
		_radio_ack_player.pitch_scale = randf_range(0.98, 1.02)
		_radio_ack_player.stream = stream
		if not _headless:
			_radio_ack_player.stop()
			_radio_ack_player.play()
	trigger_duck(0.32)
	return true


## Plays a local player's faction radio acknowledgement for UI/input orders if not spectating.
func play_order_ack(game: Game, kind: String) -> void:
	if game != null and game.is_running() and not game.spectating:
		play_radio_ack(game.local_state().faction, kind)


## Plays a priority radio alert ("base_under_attack", "construction_complete", "superweapon").
func play_radio_alert(kind: String) -> bool:
	var key := "radio_construction_complete"
	var duck_sec := 0.45
	if kind == "base_under_attack":
		key = "radio_base_under_attack"
		duck_sec = 0.72
	elif kind == "superweapon":
		key = "radio_superweapon_alert"
		duck_sec = 0.95
	if _clock - float(_last_played.get(key, -99.0)) < AudioCatalog.cooldown_for(key):
		return false
	var stream := _stream_for(key, false)
	if stream == null:
		return false
	_last_played[key] = _clock
	if _radio_alert_player != null:
		_radio_alert_player.bus = AudioCatalog.BUS_RADIO
		_radio_alert_player.volume_db = AudioCatalog.base_db_for(key)
		_radio_alert_player.stream = stream
		if not _headless:
			_radio_alert_player.stop()
			_radio_alert_player.play()
	trigger_duck(duck_sec)
	return true


## Triggers smooth ~6 dB music ducking on MusicDuck for `hold_sec` seconds.
func trigger_duck(hold_sec: float) -> void:
	_atmosphere.trigger_duck(hold_sec)


## Overrides the camera focus point (used by tests or when camera is unbound).
func set_camera_focus_for_test(world_pos: Vector3) -> void:
	_camera_focus = world_pos
	_has_camera_focus = true


func music_state() -> AudioAtmosphere.MusicState:
	return _atmosphere.music_state()


func active_music_key() -> String:
	return _atmosphere.active_music_key()


func combat_intensity() -> float:
	return _atmosphere.combat_intensity()


func battle_bed_intensity() -> float:
	return _atmosphere.battle_bed_intensity()


func current_duck_db() -> float:
	return _atmosphere.current_duck_db()


func ambience_gains_db() -> Dictionary[String, float]:
	return _atmosphere.ambience_gains_db()


## Number of currently active pooled 3D + 2D SFX voices.
func active_voice_count() -> int:
	var count := 0
	for i: int in _voice_end_3d.size():
		if _voice_end_3d[i] > _clock:
			count += 1
	for i: int in _voice_end_2d.size():
		if _voice_end_2d[i] > _clock:
			count += 1
	return count


## Returns the 3D SFX pool so tests can verify attenuation parameters.
func players_3d() -> Array[AudioStreamPlayer3D]:
	return _players_3d


func _init_pools() -> void:
	_voice_end_3d.resize(VOICES_3D)
	for i: int in VOICES_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = AudioCatalog.BUS_WEAPONS
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = UNIT_SIZE_3D
		p.max_distance = MAX_DIST_3D
		p.max_db = 0.0
		p.panning_strength = PANNING_3D
		p.attenuation_filter_cutoff_hz = FILTER_CUTOFF_STRATEGIC
		p.attenuation_filter_db = FILTER_DB_3D
		p.area_mask = 0
		add_child(p)
		_players_3d.append(p)
		_voice_end_3d[i] = -1.0
	_voice_end_2d.resize(VOICES_2D)
	for i: int in VOICES_2D:
		var p2 := AudioStreamPlayer.new()
		p2.bus = AudioCatalog.BUS_UI
		add_child(p2)
		_players_2d.append(p2)
		_voice_end_2d[i] = -1.0


func _stream_for(key: String, force_loop: bool) -> AudioStream:
	if _streams.has(key):
		return _streams[key]
	var path := AudioCatalog.path_for(key)
	if path == "" or not ResourceLoader.exists(path):
		_streams[key] = null
		return null
	var stream := load(path) as AudioStream
	if force_loop and stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_streams[key] = stream
	return stream


func _can_trigger(key: String, is_combat: bool) -> bool:
	if _clock - float(_last_played.get(key, -99.0)) < AudioCatalog.cooldown_for(key):
		return false
	if is_combat and _combat_budget < 1.0:
		return false
	return active_voice_count() < MAX_ACTIVE_VOICES


func _mark_triggered(key: String, is_combat: bool) -> void:
	_last_played[key] = _clock
	if is_combat:
		_combat_budget = maxf(_combat_budget - 1.0, 0.0)


func _acquire_slot_3d() -> int:
	for i: int in VOICES_3D:
		var idx := (_cursor_3d + i) % VOICES_3D
		if _voice_end_3d[idx] <= _clock and not _players_3d[idx].playing:
			_cursor_3d = (idx + 1) % VOICES_3D
			return idx
	return -1


func _acquire_slot_2d() -> int:
	for i: int in VOICES_2D:
		var idx := (_cursor_2d + i) % VOICES_2D
		if _voice_end_2d[idx] <= _clock and not _players_2d[idx].playing:
			_cursor_2d = (idx + 1) % VOICES_2D
			return idx
	return -1


func _update_camera_focus() -> void:
	var vp := get_viewport()
	if vp == null or vp.get_camera_3d() == null:
		return
	var cam := vp.get_camera_3d()
	var origin := cam.global_position
	var fwd := -cam.global_transform.basis.z
	if absf(fwd.y) > 0.05:
		var t := clampf(-origin.y / fwd.y, 0.0, 160.0)
		_camera_focus = origin + fwd * t
	else:
		_camera_focus = Vector3(origin.x, 0.0, origin.z)
	_has_camera_focus = true


func _camera_distance_to(world_pos: Vector3) -> float:
	var vp := get_viewport()
	if vp != null and vp.get_camera_3d() != null:
		return vp.get_camera_3d().global_position.distance_to(world_pos)
	return _camera_focus.distance_to(world_pos)
