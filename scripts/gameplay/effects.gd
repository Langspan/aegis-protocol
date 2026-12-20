## Pooled combat visuals and sounds for sim events: particle explosions,
## lingering smoke columns, light flashes, camera shake, tracers, missiles and wrecks.
class_name Effects
extends Node3D

const TRACER_LIFE := 0.12
const SMALL_BLAST_POOL := 16
const BIG_BLAST_POOL := 10
const MAX_EXPLOSION_SMOKE := 3
const LIGHT_POOL := 8
const MAX_SHOT_SOUNDS_PER_SEC := 8
const VOICES := 12

var _tracer_mat := ModelLibrary.flat(Color(1.0, 0.85, 0.4))
var _assets: VfxAssets
var _small_blasts: Array[ExplosionFx] = []
var _big_blasts: Array[ExplosionFx] = []
var _lights: Array[Dictionary] = []
var _light_cursor := 0
var _projectiles := ProjectileFx.new()
var _wreckage := WreckageFx.new()
var _players: Array[AudioStreamPlayer] = []
var _streams: Dictionary[String, AudioStream] = {}
var _shot_budget := 0.0
var _initialized := false


func _ready() -> void:
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)
	if not _initialized:
		setup(VfxAssets.new())


func setup(assets: VfxAssets) -> void:
	if _initialized:
		return
	_initialized = true
	_assets = assets
	_wreckage.name = "Wreckage"
	_projectiles.name = "Projectiles"
	add_child(_wreckage)
	add_child(_projectiles)
	_wreckage.setup(assets)
	_projectiles.setup(assets)
	for i in SMALL_BLAST_POOL:
		var fx := ExplosionFx.new()
		fx.setup(assets, false)
		add_child(fx)
		_small_blasts.append(fx)
	for i in BIG_BLAST_POOL:
		var fx := ExplosionFx.new()
		fx.setup(assets, true)
		add_child(fx)
		_big_blasts.append(fx)
	for i in LIGHT_POOL:
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.76, 0.46)
		light.light_energy = 0.0
		light.omni_range = 10.0
		light.omni_attenuation = 2.0
		light.shadow_enabled = false
		light.visible = false
		add_child(light)
		_lights.append({"light": light, "age": 1.0, "life": 0.3, "peak": 4.0})


func clear_all() -> void:
	for fx in _small_blasts:
		fx.reset_idle()
	for fx in _big_blasts:
		fx.reset_idle()
	for entry in _lights:
		var light: OmniLight3D = entry["light"]
		light.visible = false
		light.light_energy = 0.0
		entry["age"] = 1.0
	_projectiles.clear_all()
	_wreckage.clear_all()
	DamageFire.clear_smoke_budget()


func _exit_tree() -> void:
	for p in _players:
		p.stop()
		p.stream = null


func _process(delta: float) -> void:
	_shot_budget = minf(_shot_budget + delta * MAX_SHOT_SOUNDS_PER_SEC, 2.0)
	_sync_smoke_to_camera()
	for entry in _lights:
		var light: OmniLight3D = entry["light"]
		if not light.visible:
			continue
		var age: float = float(entry["age"]) + delta
		var life: float = float(entry["life"])
		entry["age"] = age
		if age >= life:
			light.visible = false
			light.light_energy = 0.0
			continue
		var remain := 1.0 - age / life
		light.light_energy = float(entry["peak"]) * remain * remain


func play_sound(key: String) -> void:
	# WHY: the headless dummy audio driver never mixes, so started streams leak at exit.
	if DisplayServer.get_name() == "headless":
		return
	if not _streams.has(key):
		var path := ModelLibrary.sound_path(key)
		_streams[key] = load(path) if path != "" and ResourceLoader.exists(path) else null
	var stream := _streams[key]
	if stream == null:
		return
	for p in _players:
		if not p.playing:
			p.stream = stream
			p.play()
			return


func shot(from: Vector3, to: Vector3, target_height: float) -> void:
	var start := from + Vector3.UP * 0.6
	var end := to + Vector3.UP * maxf(target_height, 0.4)
	var length := start.distance_to(end)
	if length < 0.01:
		return
	var tracer := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.06, 0.06, length)
	tracer.mesh = mesh
	tracer.material_override = _tracer_mat
	add_child(tracer)
	tracer.look_at_from_position((start + end) / 2.0, end, Vector3.UP)
	_fade_out(tracer, TRACER_LIFE)
	if _shot_budget >= 1.0:
		_shot_budget -= 1.0
		play_sound("shot")


## A bomb hit: one huge fireball plus a ring of smaller ones.
func bomb(at: Vector3) -> void:
	_trigger_pool(_big_blasts, at, 1.25)
	_flash_light(at + Vector3.UP * 1.1, 4.4, 11.0, 0.32)
	_wreckage.add_scorch(at, 8.2)
	_shake_camera(at, 0.92)
	for i in 2:
		var angle := TAU * float(i) / 2.0 + randf() * 1.4
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * randf_range(1.6, 2.8)
		_trigger_pool(_small_blasts, at + offset, 1.05, false)
	play_sound("bomb")


## Massive detonation for Tomahawk/Kinzhal support powers and Iskander-M superweapon.
func strike_impact(at: Vector3, is_super: bool) -> void:
	var scale_mul := 2.0 if is_super else 1.45
	_trigger_pool(_big_blasts, at, scale_mul)
	_flash_light(at + Vector3.UP * 1.8, 7.5 if is_super else 5.2, 20.0 if is_super else 14.0, 0.5)
	_wreckage.add_scorch(at, 15.5 if is_super else 10.0)
	_shake_camera(at, 1.45 if is_super else 1.05)
	var ring_count := 6 if is_super else 3
	var radius := 4.4 if is_super else 2.6
	for i: int in ring_count:
		var angle := TAU * float(i) / float(ring_count) + randf() * 0.4
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * radius
		_trigger_pool(
			_big_blasts if is_super and i % 2 == 0 else _small_blasts, at + offset, 1.2, false
		)
	play_sound("bomb")
	if is_super:
		play_sound("explosion")


func blast(at: Vector3, big: bool, shake_strength := -1.0) -> void:
	if big:
		_trigger_pool(_big_blasts, at, 1.0)
		_flash_light(at + Vector3.UP * 0.9, 3.2, 9.0, 0.26)
		var shake := shake_strength if shake_strength >= 0.0 else 0.48
		if shake > 0.0:
			_shake_camera(at, shake)
		if at.y < 1.0:
			_wreckage.add_scorch(at, 4.8)
	else:
		_trigger_pool(_small_blasts, at, 0.8)
		_flash_light(at + Vector3.UP * 0.6, 1.8, 5.5, 0.15)
	play_sound("explosion")


func scorch(at: Vector3, diameter: float) -> void:
	_wreckage.add_scorch(at, diameter)


func wreck(def: EntityDef, at: Vector3, yaw: float) -> void:
	_wreckage.add_wreck(def, at, yaw)


func wreckage() -> WreckageFx:
	return _wreckage


## Fires a muzzle flash, luminous tracer or smoking missile, and throttled audio.
func fire_shot(
	from: Vector3,
	to: Vector3,
	target_h: float,
	warhead: EntityDef.Warhead = EntityDef.Warhead.BULLET,
	barrel_offset: float = 0.5,
	shooter_h: float = 0.65,
	muzzle_world: Vector3 = Vector3.INF
) -> void:
	var has_muzzle := muzzle_world != Vector3.INF
	var origin := muzzle_world if has_muzzle else from + Vector3.UP * maxf(shooter_h, 0.55)
	var impact := to + Vector3.UP * maxf(target_h + 0.45, 0.45)
	_projectiles.spawn_shot(origin, impact, warhead, 0.0 if has_muzzle else barrel_offset)
	if warhead == EntityDef.Warhead.ARMOR_PIERCING:
		_flash_light(origin, 3.8, 7.0, 0.1)
	_play_throttled_shot("missile" if warhead == EntityDef.Warhead.MISSILE else "shot")


## High parabolic smoking shell/rocket arc for artillery, ending in a blast.
func artillery_shot(from: Vector3, to: Vector3, big: bool, exact_origin := false) -> void:
	var origin := from if exact_origin else from + Vector3.UP * 1.0
	var impact := to + Vector3.UP * 0.2
	_flash_light(origin, 4.5, 9.0, 0.14)
	_projectiles.spawn_artillery(origin, impact, _on_artillery_hit.bind(to, big))
	_play_throttled_shot("missile")


func _play_throttled_shot(sfx_key: String) -> void:
	if _shot_budget >= 1.0:
		_shot_budget -= 1.0
		play_sound(sfx_key)


func _on_artillery_hit(to: Vector3, big: bool) -> void:
	blast(to, big, 0.55 if big else 0.28)
	scorch(to, 6.2 if big else 3.8)


func _fade_out(node: Node3D, life: float) -> void:
	var tween := node.create_tween()
	tween.tween_interval(life)
	tween.tween_callback(node.queue_free)


func active_explosion_smoke_count() -> int:
	var count := 0
	for fx: ExplosionFx in _big_blasts:
		if fx.is_smoking():
			count += 1
	for fx: ExplosionFx in _small_blasts:
		if fx.is_smoking():
			count += 1
	return count


func _sync_smoke_to_camera() -> void:
	if _assets == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam != null:
		_assets.update_smoke_for_camera_height(cam.global_position.y)


func _cap_explosion_smoke() -> void:
	var active: Array[ExplosionFx] = []
	for fx: ExplosionFx in _big_blasts:
		if fx.is_smoking():
			active.append(fx)
	for fx: ExplosionFx in _small_blasts:
		if fx.is_smoking():
			active.append(fx)
	if active.size() < MAX_EXPLOSION_SMOKE:
		return
	active.sort_custom(func(a: ExplosionFx, b: ExplosionFx) -> bool: return a.age > b.age)
	var to_stop := active.size() - MAX_EXPLOSION_SMOKE + 1
	for i: int in mini(to_stop, active.size()):
		active[i].stop_smoke()


func _trigger_pool(
	pool: Array[ExplosionFx], at: Vector3, scale_mul: float, emit_smoke := true
) -> void:
	if pool.is_empty():
		return
	if emit_smoke:
		_cap_explosion_smoke()
	var best: ExplosionFx = pool[0]
	for fx in pool:
		if not fx.visible:
			best = fx
			break
		if fx.age > best.age:
			best = fx
	best.trigger(at, scale_mul, emit_smoke)


func _flash_light(at: Vector3, energy: float, light_range: float, life: float) -> void:
	if _lights.is_empty():
		return
	var entry := _lights[_light_cursor]
	_light_cursor = (_light_cursor + 1) % _lights.size()
	var light: OmniLight3D = entry["light"]
	light.position = at
	light.light_energy = energy
	light.omni_range = light_range
	light.visible = true
	entry["age"] = 0.0
	entry["life"] = life
	entry["peak"] = energy


func _shake_camera(at: Vector3, strength: float) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_3d()
	if cam == null:
		return
	var rts := cam.get_parent() as RtsCamera
	if rts != null:
		rts.shake(at, strength)
