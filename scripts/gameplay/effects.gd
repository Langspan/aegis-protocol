## Pooled combat visuals and sounds for sim events: dual-scale particle explosions,
## lingering smoke columns, close-only muzzle lights, persistent marks, tracers and wrecks.
class_name Effects
extends Node3D

const SMALL_BLAST_POOL := 16
const BIG_BLAST_POOL := 10
const MAX_EXPLOSION_SMOKE := 3
const LIGHT_POOL := 8
const MAX_SHOT_SOUNDS_PER_SEC := 8
const VOICES := 12
const MUZZLE_LIGHT_T_CUTOFF := 0.5

var rotor_wash := RotorWashFx.new()
var combat_vfx := CombatVfx.new()
var _assets: VfxAssets
var _atmosphere: BattleAtmosphere
var _small_blasts: Array[ExplosionFx] = []
var _big_blasts: Array[ExplosionFx] = []
var _lights: Array[Dictionary] = []
var _light_cursor := 0
var _projectiles := ProjectileFx.new()
var _wreckage := WreckageFx.new()
var _marks := BattlefieldMarks.new()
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
	var subs: Array[Array] = [
		[_wreckage, "Wreckage"],
		[_marks, "BattlefieldMarks"],
		[_projectiles, "Projectiles"],
		[rotor_wash, "RotorWash"],
		[combat_vfx, "CombatVfx"],
	]
	for pair: Array in subs:
		var n := pair[0] as Node3D
		n.name = str(pair[1])
		add_child(n)
		n.call("setup", assets)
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
		_lights.append({"light": light, "age": 1.0, "life": 0.3, "peak": 4.0, "is_muzzle": false})


func set_atmosphere(atmo: BattleAtmosphere) -> void:
	_atmosphere = atmo


func clear_all() -> void:
	for fx in _all_blasts():
		fx.reset_idle()
	for entry in _lights:
		var light: OmniLight3D = entry["light"]
		light.visible = false
		light.light_energy = 0.0
		entry["age"] = 1.0
		entry["is_muzzle"] = false
	for sub: Node in [_projectiles, _wreckage, _marks, rotor_wash, combat_vfx]:
		sub.call("clear_all")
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
			entry["is_muzzle"] = false
			continue
		var remain := 1.0 - age / life
		light.light_energy = float(entry["peak"]) * remain * remain


func sync_presentation() -> void:
	for fx: ExplosionFx in _all_blasts():
		fx.sync_presentation()
	rotor_wash.sync_presentation()
	combat_vfx.sync_presentation()
	if _assets != null:
		var alpha_mul := Presentation.vfx_smoke_opacity()
		_assets.smoke_mat.albedo_color.a = clampf(VfxAssets.SMOKE_ALPHA_CINE * alpha_mul, 0.12, 1.0)
		var shade := lerpf(0.28, 0.48, Presentation.blend_t())
		var dark_a := clampf(VfxAssets.DARK_SMOKE_ALPHA_CINE * alpha_mul, 0.14, 1.0)
		_assets.dark_smoke_mat.albedo_color = Color(shade, shade * 0.96, shade * 0.92, dark_a)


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


func bomb(at: Vector3) -> void:
	_trigger_pool(_big_blasts, at, 1.25)
	_flash_light(at + Vector3.UP * 1.1, 4.4, 11.0, 0.32, false)
	_wreckage.add_scorch(at, 8.2)
	_marks.spawn_debris_burst(at, _debris_count(12, 3), 1.2)
	_add_haze(at, 0.24)
	_shake_camera(at, 0.92)
	for i in 2:
		var angle := TAU * float(i) / 2.0 + randf() * 1.4
		var off := Vector3(cos(angle), 0.0, sin(angle)) * randf_range(1.6, 2.8)
		_trigger_pool(_small_blasts, at + off, 1.05, false)
	play_sound("bomb")


func strike_impact(at: Vector3, is_super: bool) -> void:
	_trigger_pool(_big_blasts, at, 2.0 if is_super else 1.45)
	_flash_light(
		at + Vector3.UP * 1.8, 7.5 if is_super else 5.2, 20.0 if is_super else 14.0, 0.5, false
	)
	_wreckage.add_scorch(at, 15.5 if is_super else 10.0)
	_marks.spawn_debris_burst(at, _debris_count(16 if is_super else 12, 4), 1.45)
	_add_haze(at, 0.45 if is_super else 0.30)
	_shake_camera(at, 1.45 if is_super else 1.05)
	var ring_n := 6 if is_super else 3
	var radius := 4.4 if is_super else 2.6
	for i: int in ring_n:
		var angle := TAU * float(i) / float(ring_n) + randf() * 0.4
		var off := Vector3(cos(angle), 0.0, sin(angle)) * radius
		var pool := _big_blasts if is_super and i % 2 == 0 else _small_blasts
		_trigger_pool(pool, at + off, 1.2, false)
	play_sound("bomb")
	if is_super:
		play_sound("explosion")


func blast(at: Vector3, big: bool, shake_strength := -1.0) -> void:
	if big:
		_trigger_pool(_big_blasts, at, 1.0)
		_flash_light(at + Vector3.UP * 0.9, 3.2, 9.0, 0.26, false)
		var shake := shake_strength if shake_strength >= 0.0 else 0.48
		if shake > 0.0:
			_shake_camera(at, shake)
		if at.y < 1.0:
			_wreckage.add_scorch(at, 4.8)
			_marks.spawn_debris_burst(at, _debris_count(10, 2), 1.05)
		_add_haze(at, 0.16)
	else:
		_trigger_pool(_small_blasts, at, 0.8)
		if Presentation.blend_t() < 0.65:
			_flash_light(at + Vector3.UP * 0.6, 1.8, 5.5, 0.15, false)
		if at.y < 1.0:
			_marks.spawn_debris_burst(at, _debris_count(5, 0), 0.78)
		_add_haze(at, 0.06)
	play_sound("explosion")


func scorch(at: Vector3, diameter: float) -> void:
	_wreckage.add_scorch(at, diameter)


func wreck(def: EntityDef, at: Vector3, yaw: float) -> void:
	_wreckage.add_wreck(def, at, yaw)


func record_vehicle_track(entity_id: int, world_pos: Vector3, yaw: float, width := 1.35) -> void:
	_marks.record_vehicle_track(entity_id, world_pos, yaw, width)


func wreckage() -> WreckageFx:
	return _wreckage


func marks() -> BattlefieldMarks:
	return _marks


func _on_heli_crash_impact(def: EntityDef, at: Vector3, yaw: float) -> void:
	blast(at, true, 0.72)
	scorch(at, 6.4)
	wreck(def, at, yaw)


func fire_shot(
	from: Vector3,
	to: Vector3,
	target_h: float,
	warhead: EntityDef.Warhead = EntityDef.Warhead.BULLET,
	barrel_offset: float = 0.5,
	shooter_h: float = 0.65,
	muzzle_world: Vector3 = Vector3.INF,
	owner_id: int = 0
) -> void:
	var has_muzzle := muzzle_world != Vector3.INF
	var origin := muzzle_world if has_muzzle else from + Vector3.UP * maxf(shooter_h, 0.55)
	var impact := to + Vector3.UP * maxf(target_h + 0.45, 0.45)
	_projectiles.spawn_shot(origin, impact, warhead, 0.0 if has_muzzle else barrel_offset, owner_id)
	var heavy := (
		warhead == EntityDef.Warhead.ARMOR_PIERCING or warhead == EntityDef.Warhead.HIGH_EXPLOSIVE
	)
	combat_vfx.spawn_muzzle_smoke(origin, impact - origin, heavy)
	var t := Presentation.blend_t()
	if t < MUZZLE_LIGHT_T_CUTOFF:
		var close_w := 1.0 - smoothstep(0.0, MUZZLE_LIGHT_T_CUTOFF, t)
		var energy := (4.2 if warhead == EntityDef.Warhead.ARMOR_PIERCING else 2.4) * close_w
		_flash_light(origin, energy, 7.5, 0.11, true)
	if warhead != EntityDef.Warhead.BULLET and target_h < 1.2:
		var ground_hit := Vector3(to.x, 0.0, to.z)
		if warhead == EntityDef.Warhead.HIGH_EXPLOSIVE or warhead == EntityDef.Warhead.MISSILE:
			_trigger_pool(_small_blasts, ground_hit, 0.55, false)
			_wreckage.add_scorch(ground_hit, 1.8)
			_marks.spawn_debris_burst(ground_hit, _debris_count(4, 1), 0.72)
		elif t < MUZZLE_LIGHT_T_CUTOFF:
			_trigger_pool(_small_blasts, ground_hit, 0.42, false)
			_marks.spawn_debris_burst(ground_hit, 3, 0.68)
			_wreckage.add_scorch(ground_hit, 1.1)
	_play_throttled_shot("missile" if warhead == EntityDef.Warhead.MISSILE else "shot")


func artillery_shot(from: Vector3, to: Vector3, big: bool, exact_origin := false) -> void:
	var origin := from if exact_origin else from + Vector3.UP * 1.0
	var impact := to + Vector3.UP * 0.2
	var t := Presentation.blend_t()
	if t < MUZZLE_LIGHT_T_CUTOFF:
		_flash_light(
			origin, 4.5 * (1.0 - smoothstep(0.0, MUZZLE_LIGHT_T_CUTOFF, t)), 9.0, 0.14, true
		)
	_projectiles.spawn_artillery(origin, impact, _on_artillery_hit.bind(to, big))
	combat_vfx.spawn_muzzle_smoke(origin, impact - origin, true)
	_play_throttled_shot("missile")


func active_explosion_smoke_count() -> int:
	var count := 0
	for fx: ExplosionFx in _all_blasts():
		if fx.is_smoking():
			count += 1
	return count


func active_particle_count() -> int:
	var total := rotor_wash.active_particle_count() + combat_vfx.active_particle_count()
	for fx: ExplosionFx in _all_blasts():
		total += fx.active_particle_count()
	if _atmosphere != null:
		total += _atmosphere.active_haze_particles() + _atmosphere.active_dust_particles()
	return total


func active_muzzle_light_count() -> int:
	var count := 0
	for entry: Dictionary in _lights:
		if (entry["light"] as OmniLight3D).visible and bool(entry["is_muzzle"]):
			count += 1
	return count


func active_shimmer_count() -> int:
	var count := 0
	for fx: ExplosionFx in _all_blasts():
		if fx.is_shimmer_visible():
			count += 1
	return count


func _all_blasts() -> Array[ExplosionFx]:
	var out: Array[ExplosionFx] = []
	out.append_array(_big_blasts)
	out.append_array(_small_blasts)
	return out


func _debris_count(close_n: int, strategic_n: int) -> int:
	return int(roundf(lerpf(float(close_n), float(strategic_n), Presentation.blend_t())))


func _add_haze(at: Vector3, amount: float) -> void:
	if _atmosphere != null:
		_atmosphere.add_battle_haze(at, amount)


func _play_throttled_shot(sfx_key: String) -> void:
	if _shot_budget >= 1.0:
		_shot_budget -= 1.0
		play_sound(sfx_key)


func _on_artillery_hit(to: Vector3, big: bool) -> void:
	blast(to, true, 0.68 if big else 0.42)
	_marks.spawn_debris_burst(to, _debris_count(14 if big else 9, 3), 1.28 if big else 1.0)
	_add_haze(to, 0.24 if big else 0.14)
	scorch(to, 6.8 if big else 4.4)


func _sync_smoke_to_camera() -> void:
	if _assets != null and get_viewport() != null and get_viewport().get_camera_3d() != null:
		_assets.update_smoke_for_camera_height(get_viewport().get_camera_3d().global_position.y)


func _cap_explosion_smoke() -> void:
	var active: Array[ExplosionFx] = []
	for fx: ExplosionFx in _all_blasts():
		if fx.is_smoking():
			active.append(fx)
	if active.size() < MAX_EXPLOSION_SMOKE:
		return
	active.sort_custom(func(a: ExplosionFx, b: ExplosionFx) -> bool: return a.age > b.age)
	for i: int in mini(active.size() - MAX_EXPLOSION_SMOKE + 1, active.size()):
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


func _flash_light(at: Vector3, energy: float, rng: float, life: float, is_muzzle: bool) -> void:
	if _lights.is_empty():
		return
	var entry := _lights[_light_cursor]
	_light_cursor = (_light_cursor + 1) % _lights.size()
	var light: OmniLight3D = entry["light"]
	light.position = at
	light.light_energy = energy
	light.omni_range = rng
	light.visible = true
	entry["age"] = 0.0
	entry["life"] = life
	entry["peak"] = energy
	entry["is_muzzle"] = is_muzzle


func _shake_camera(at: Vector3, strength: float) -> void:
	if get_viewport() != null and get_viewport().get_camera_3d() != null:
		var rts := get_viewport().get_camera_3d().get_parent() as RtsCamera
		if rts != null:
			rts.shake(at, strength)
