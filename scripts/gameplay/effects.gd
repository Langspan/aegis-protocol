## Pooled combat visuals and sounds for sim events: dual-scale explosions, preset-capped
## impact/muzzle lights, smoke columns, persistent marks, tracers, and wrecks.
class_name Effects
extends Node3D

const SMALL_BLAST_POOL := 16
const BIG_BLAST_POOL := 10
const MAX_EXPLOSION_SMOKE := 3
const MAX_ACTIVE_SPARKS := 56
const LIGHT_POOL := ImpactFx.LIGHT_POOL
const MUZZLE_LIGHT_T_CUTOFF := 0.5

var rotor_wash := RotorWashFx.new()
var combat_vfx := CombatVfx.new()
var impact_fx := ImpactFx.new()
var audio: AudioManager
var _assets: VfxAssets
var _atmosphere: BattleAtmosphere
var _small_blasts: Array[ExplosionFx] = []
var _big_blasts: Array[ExplosionFx] = []
var _projectiles := ProjectileFx.new()
var _wreckage := WreckageFx.new()
var _marks := BattlefieldMarks.new()
var _players: Array[AudioStreamPlayer] = []
var _streams: Dictionary[String, AudioStream] = {}
var _initialized := false


func _ready() -> void:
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
		[impact_fx, "ImpactFx"],
		[rotor_wash, "RotorWash"],
		[combat_vfx, "CombatVfx"],
	]
	for pair: Array in subs:
		var n := pair[0] as Node3D
		n.name = str(pair[1])
		add_child(n)
		n.call("setup", assets)
	for spec: Array in [
		[_small_blasts, SMALL_BLAST_POOL, false], [_big_blasts, BIG_BLAST_POOL, true]
	]:
		for i: int in int(spec[1]):
			var fx := ExplosionFx.new()
			fx.setup(assets, bool(spec[2]))
			add_child(fx)
			(spec[0] as Array[ExplosionFx]).append(fx)


func set_atmosphere(atmo: BattleAtmosphere) -> void:
	_atmosphere = atmo


func clear_all() -> void:
	for fx in _all_blasts():
		fx.reset_idle()
	for sub: Node in [_projectiles, impact_fx, _wreckage, _marks, rotor_wash, combat_vfx]:
		sub.call("clear_all")
	DamageFire.clear_smoke_budget()


func _process(_delta: float) -> void:
	if _assets != null and get_viewport() != null and get_viewport().get_camera_3d() != null:
		_assets.update_smoke_for_camera_height(get_viewport().get_camera_3d().global_position.y)


func sync_presentation() -> void:
	for fx: ExplosionFx in _all_blasts():
		fx.sync_presentation()
	rotor_wash.sync_presentation()
	combat_vfx.sync_presentation()
	_marks.enforce_preset_caps()
	impact_fx.enforce_caps()
	if _assets != null:
		_assets.sync_presentation_smoke(Presentation.vfx_smoke_opacity(), Presentation.blend_t())


func play_sound(key: String) -> void:
	if audio != null:
		audio.play_sfx_2d(key)
		return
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


func bomb(at: Vector3, surface_kind: CombatSurface.Kind = CombatSurface.Kind.SAND) -> void:
	_trigger_pool(_big_blasts, at, 1.20, true, surface_kind)
	impact_fx.spawn_core(at + Vector3.UP * 0.65, 1.65, 0.095)
	impact_fx.flash_light(at + Vector3.UP * 1.1, 4.4, 11.0, 0.30, false)
	_wreckage.add_scorch(at, 8.2)
	_marks.spawn_debris_burst(at, _debris_count(9, 3), 1.2, surface_kind, Vector3.ZERO, at.y)
	_add_haze(at, 0.24)
	_shake_camera(at, 0.92)
	_ring_blasts(at, 2, 2.2, 0.95, surface_kind, false)
	_play_sound_3d("bomb", at)
	if audio != null:
		audio.report_combat_event(at, 2.2)


func strike_impact(
	at: Vector3, is_super: bool, surface_kind: CombatSurface.Kind = CombatSurface.Kind.CONCRETE
) -> void:
	_trigger_pool(_big_blasts, at, 1.85 if is_super else 1.38, true, surface_kind)
	impact_fx.spawn_core(
		at + Vector3.UP * 1.0, 2.4 if is_super else 1.8, 0.11 if is_super else 0.095
	)
	impact_fx.flash_light(
		at + Vector3.UP * 1.8, 7.2 if is_super else 5.0, 19.0 if is_super else 14.0, 0.45, false
	)
	_wreckage.add_scorch(at, 15.5 if is_super else 10.0)
	_marks.spawn_debris_burst(
		at, _debris_count(12 if is_super else 9, 4), 1.42, surface_kind, Vector3.ZERO, at.y
	)
	_add_haze(at, 0.45 if is_super else 0.30)
	_shake_camera(at, 1.45 if is_super else 1.05)
	_ring_blasts(at, 6 if is_super else 3, 4.4 if is_super else 2.6, 1.15, surface_kind, is_super)
	_play_sound_3d("bomb", at)
	if is_super:
		_play_sound_3d("explosion", at)
	if audio != null:
		audio.report_combat_event(at, 4.0 if is_super else 2.6)


func _ring_blasts(
	at: Vector3,
	count: int,
	radius: float,
	scale_mul: float,
	surface_kind: CombatSurface.Kind,
	alt_big: bool
) -> void:
	for i: int in count:
		var angle := TAU * float(i) / float(count) + randf() * 0.5
		var off := Vector3(cos(angle), 0.0, sin(angle)) * radius
		var pool := _big_blasts if alt_big and i % 2 == 0 else _small_blasts
		_trigger_pool(pool, at + off, scale_mul, false, surface_kind, Vector3.ZERO, 0.0)


func blast(
	at: Vector3,
	big: bool,
	shake_strength := -1.0,
	surface_kind: CombatSurface.Kind = CombatSurface.Kind.SAND,
	travel_dir: Vector3 = Vector3.ZERO,
	scorch_diameter := -1.0
) -> void:
	if big:
		_trigger_pool(_big_blasts, at, 1.0, true, surface_kind, travel_dir)
		impact_fx.spawn_core(at + Vector3.UP * 0.55, 1.35, 0.088)
		impact_fx.flash_light(at + Vector3.UP * 0.9, 3.2, 9.0, 0.24, false)
		var shake := shake_strength if shake_strength >= 0.0 else 0.48
		if shake > 0.0:
			_shake_camera(at, shake)
		if at.y < 1.8:
			var sc_d := scorch_diameter if scorch_diameter > 0.0 else 4.8
			_wreckage.add_scorch(at, sc_d)
			_marks.spawn_debris_burst(at, _debris_count(8, 3), 1.08, surface_kind, travel_dir, at.y)
		_add_haze(at, 0.16)
	else:
		_trigger_pool(_small_blasts, at, 0.8, true, surface_kind, travel_dir)
		impact_fx.spawn_core(at + Vector3.UP * 0.35, 0.85, 0.075)
		if Presentation.blend_t() < 0.75:
			impact_fx.flash_light(at + Vector3.UP * 0.6, 2.0, 6.0, 0.14, false)
		if at.y < 1.8:
			_marks.spawn_debris_burst(at, _debris_count(5, 1), 0.82, surface_kind, travel_dir, at.y)
		_add_haze(at, 0.06)
	_play_sound_3d("explosion", at)
	if audio != null:
		audio.report_combat_event(at, 1.5 if big else 0.7)


func scorch(at: Vector3, diameter: float) -> void:
	_wreckage.add_scorch(at, diameter)


func wreck(def: EntityDef, at: Vector3, yaw: float) -> void:
	_wreckage.add_wreck(def, at, yaw)


func record_vehicle_track(
	entity_id: int,
	world_pos: Vector3,
	yaw: float,
	width := 1.35,
	surface_kind: CombatSurface.Kind = CombatSurface.Kind.SAND
) -> void:
	if not CombatSurface.allows_track_marks(surface_kind):
		return
	_marks.record_vehicle_track(entity_id, world_pos, yaw, width)


func wreckage() -> WreckageFx:
	return _wreckage


func marks() -> BattlefieldMarks:
	return _marks


func _on_heli_crash_impact(def: EntityDef, at: Vector3, yaw: float) -> void:
	blast(at, true, 0.72, CombatSurface.Kind.ARMOR)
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
	owner_id: int = 0,
	heavy_bullet: bool = false,
	hit_ctx: Dictionary = {}
) -> void:
	var show_muzzle := bool(hit_ctx.get("show_muzzle", true))
	var has_muzzle := muzzle_world != Vector3.INF
	var origin := muzzle_world if has_muzzle else from + Vector3.UP * maxf(shooter_h, 0.55)
	var impact := to + Vector3.UP * maxf(target_h + 0.45, 0.45)
	var travel_dir := (impact - origin).normalized()
	var hit_payload := ImpactFx.make_hit_payload(impact, to, travel_dir, warhead, target_h, hit_ctx)
	var on_hit := ImpactFx.handle_projectile_hit.bind(self, hit_payload)
	_projectiles.spawn_shot(
		origin, impact, warhead, 0.0 if has_muzzle else barrel_offset, owner_id, on_hit, show_muzzle
	)
	var heavy := (
		warhead == EntityDef.Warhead.ARMOR_PIERCING or warhead == EntityDef.Warhead.HIGH_EXPLOSIVE
	)
	if show_muzzle:
		combat_vfx.spawn_muzzle_smoke(origin, impact - origin, heavy)
		var t := Presentation.blend_t()
		if t < MUZZLE_LIGHT_T_CUTOFF:
			var close_w := 1.0 - smoothstep(0.0, MUZZLE_LIGHT_T_CUTOFF, t)
			var energy := (3.8 if warhead == EntityDef.Warhead.ARMOR_PIERCING else 2.2) * close_w
			impact_fx.flash_light(origin, energy, 7.0, 0.10, true)
	var sfx_key := AudioCatalog.weapon_key_for(warhead, heavy_bullet)
	_play_sound_3d(sfx_key, origin)
	if audio != null:
		audio.report_combat_event(origin, 0.50 if heavy else 0.28)


func artillery_shot(
	from: Vector3,
	to: Vector3,
	big: bool,
	exact_origin := false,
	surface_kind: CombatSurface.Kind = CombatSurface.Kind.SAND,
	show_muzzle: bool = true
) -> void:
	var origin := from if exact_origin else from + Vector3.UP * 1.0
	var impact := to + Vector3.UP * 0.2
	var travel_dir := (impact - origin).normalized()
	if show_muzzle:
		var t := Presentation.blend_t()
		if t < MUZZLE_LIGHT_T_CUTOFF:
			impact_fx.flash_light(
				origin, 4.2 * (1.0 - smoothstep(0.0, MUZZLE_LIGHT_T_CUTOFF, t)), 8.5, 0.13, true
			)
		combat_vfx.spawn_muzzle_smoke(origin, impact - origin, true)
	_projectiles.spawn_artillery(
		origin, impact, _on_artillery_hit.bind(to, big, surface_kind, travel_dir), show_muzzle
	)
	_play_sound_3d("missile", origin)
	if audio != null:
		audio.report_combat_event(origin, 0.90)


func active_explosion_smoke_count() -> int:
	var count := 0
	for fx: ExplosionFx in _all_blasts():
		count += int(fx.is_smoking())
	return count


func active_particle_count() -> int:
	var total := rotor_wash.active_particle_count() + combat_vfx.active_particle_count()
	for fx: ExplosionFx in _all_blasts():
		total += fx.active_particle_count()
	if _atmosphere != null:
		total += _atmosphere.active_haze_particles() + _atmosphere.active_dust_particles()
	return total


func active_muzzle_light_count() -> int:
	return impact_fx.active_muzzle_light_count()


func active_shimmer_count() -> int:
	var count := 0
	for fx: ExplosionFx in _all_blasts():
		count += int(fx.is_shimmer_visible())
	return count


func _all_blasts() -> Array[ExplosionFx]:
	var out: Array[ExplosionFx] = _big_blasts.duplicate()
	out.append_array(_small_blasts)
	return out


func _debris_count(close_n: int, strategic_n: int) -> int:
	var base := lerpf(float(close_n), float(strategic_n), Presentation.blend_t())
	return int(roundf(base * float(GraphicsSettings.vfx_caps()["fragment_scale"])))


func _add_haze(at: Vector3, amount: float) -> void:
	if _atmosphere != null:
		_atmosphere.add_battle_haze(at, amount)


func _play_sound_3d(key: String, at: Vector3, is_combat: bool = true) -> void:
	if audio != null:
		audio.play_sfx_3d(key, at, 0.06, is_combat)


## Triggers a pooled small explosion for projectile contact (called by ImpactFx).
func trigger_impact_blast(
	at: Vector3, s: float, smoke: bool, surf: CombatSurface.Kind, dir: Vector3
) -> void:
	_trigger_pool(_small_blasts, at, s, smoke, surf, dir)


func _on_artillery_hit(to: Vector3, big: bool, surf: CombatSurface.Kind, dir: Vector3) -> void:
	# WHY: pass custom scorch_diameter into blast() so artillery leaves one crater & debris burst.
	blast(to, true, 0.68 if big else 0.42, surf, dir, 6.8 if big else 4.4)
	_add_haze(to, 0.16 if big else 0.08)


func _cap_explosion_smoke() -> void:
	var cap := GraphicsSettings.max_explosion_smoke()
	var active: Array[ExplosionFx] = []
	for fx: ExplosionFx in _all_blasts():
		if fx.is_smoking():
			active.append(fx)
	if active.size() < cap:
		return
	active.sort_custom(func(a: ExplosionFx, b: ExplosionFx) -> bool: return a.age > b.age)
	for i: int in mini(active.size() - cap + 1, active.size()):
		active[i].stop_smoke()


func _trigger_pool(
	pool: Array[ExplosionFx],
	at: Vector3,
	scale_mul: float,
	emit_smoke := true,
	surface_kind: CombatSurface.Kind = CombatSurface.Kind.SAND,
	travel_dir: Vector3 = Vector3.ZERO,
	spark_mul := 1.0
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
	var active_sparks := 0
	for fx: ExplosionFx in _all_blasts():
		active_sparks += fx.active_spark_count()
	var cap := maxf(float(MAX_ACTIVE_SPARKS) * GraphicsSettings.vfx_scale(), 16.0)
	var room := clampf(1.0 - float(active_sparks) / cap, 0.0, 1.0)
	best.trigger(at, scale_mul, emit_smoke, surface_kind, travel_dir, spark_mul * room)


func _shake_camera(at: Vector3, strength: float) -> void:
	if get_viewport() != null and get_viewport().get_camera_3d() != null:
		var rts := get_viewport().get_camera_3d().get_parent() as RtsCamera
		if rts != null:
			rts.shake(at, strength)
