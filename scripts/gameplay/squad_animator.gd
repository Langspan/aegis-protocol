## Animates an infantry squad: Run/Idle_Gun/Shoot/Death, muzzle flashes, and HP casualties.
class_name SquadAnimator
extends RefCounted

enum AnimState { NONE, IDLE, RUN, SHOOT, SUPPRESSED, DEAD }

const SHOOT_HOLD_TIME := 0.45
const AIM_HOLD_TIME := 0.55
const FLASH_LIFE := 0.09
const DEATH_VISIBLE_TIME := 2.4
const DEATH_MOVE_HIDE_TIME := 0.35
const BLEND_MOVE := 0.12
const BLEND_SHOOT := 0.05

## Default weapon prop role per infantry unit (faction-specific overrides via weapon_role_for).
const WEAPON_PROP_BY_DEF := InfantryWeapons.WEAPON_PROP_BY_DEF
## Loose asymmetric tactical formation offsets for 6-soldier rifle squads.
const RIFLE_SQUAD_OFFSETS: Array[Vector3] = [
	Vector3(-0.08, 0.0, -0.64),
	Vector3(-0.84, 0.0, -0.22),
	Vector3(0.76, 0.0, -0.06),
	Vector3(-1.18, 0.0, 0.42),
	Vector3(0.14, 0.0, 0.56),
	Vector3(1.14, 0.0, 0.62),
]
## Loose asymmetric formation offsets for 3-soldier specialist / weapons teams.
const TEAM_SQUAD_OFFSETS: Array[Vector3] = [
	Vector3(-0.06, 0.0, -0.52),
	Vector3(-0.74, 0.0, 0.34),
	Vector3(0.68, 0.0, 0.48),
]
const SPEED_VARIATION := 0.08
const POSITION_JITTER := 0.22
const HEADING_JITTER_RAD := 0.16
const STRIDE_YAW_SWAY := 0.055
const STRIDE_LAT_SWAY := 0.032
const STRATEGIC_ANIM_LOD_ZOOM := 26.0
const STRATEGIC_ANIM_STRIDE := 3

var _soldiers: Array[Dictionary] = []
var _entity_id := 0
var _alive_count := 0
var _aim_timer := 0.0
var _shot_cursor := 0
var _run_clock := 0.0
var _last_muzzle_pos := Vector3.INF
var _last_stride_ratio := 1.0
var _anim_frame := 0
var _anim_accum := 0.0
var _anim_manual := false
var _view_active := true


## Individual soldier formation offsets for an infantry def (6 rifles, 3 teams, 1 engineer).
static func offsets_for(def: EntityDef) -> Array[Vector3]:
	if def.is_engineer:
		return [Vector3.ZERO]
	var key := def.base_def_id if def.base_def_id != "" else def.id
	if key == "rifleman" or key == "basij_militia" or key == "irgc_infantry":
		return RIFLE_SQUAD_OFFSETS
	return TEAM_SQUAD_OFFSETS


## Attaches a weapon prop to a soldier's right hand bone, compensating for armature scale.
static func attach_weapon(
	soldier: Node3D, prop: Node3D, prop_role: String, entry: Dictionary
) -> void:
	SquadDeployFx.attach_weapon(soldier, prop, prop_role, entry)


## Faction- and role-specific weapon manifest role for one soldier in a squad.
static func weapon_role_for(def_id: String, fac: String, idx: int, sz: int) -> String:
	return InfantryWeapons.role_for(def_id, fac, idx, sz)


## Returns the single shared 1K PBR atlas material used by all 11 infantry weapons.
static func shared_weapon_material() -> StandardMaterial3D:
	return InfantryWeapons.shared_material()


## Releases cached library state (for test cleanup).
static func clear_cache() -> void:
	SquadDeployFx.clear_cache()
	InfantryWeapons.clear_cache()
	InfantryMaterials.clear_cache()


## Number of standing soldiers for the given HP out of `max_hp` (1 soldier drops per 1/N HP).
static func desired_alive_count(hp: int, max_hp: int, total: int) -> int:
	if total <= 0 or hp <= 0:
		return 0
	return clampi(ceili(float(hp) * float(total) / float(maxi(max_hp, 1))), 1, total)


func setup(entity: Entity, model: Node3D, vfx_assets: VfxAssets = null) -> void:
	_soldiers.clear()
	_entity_id = entity.id
	_aim_timer = 0.0
	_shot_cursor = 0
	_run_clock = 0.0
	_last_stride_ratio = 1.0
	_anim_frame = 0
	_anim_accum = 0.0
	_anim_manual = false
	_view_active = true
	var fac := entity.def.faction
	if fac == "":
		fac = "russia" if entity.owner == 1 else "usa"
	var nodes: Array[Node3D] = []
	for child: Node in model.get_children():
		if child is Node3D:
			nodes.append(child as Node3D)
	var total := maxi(nodes.size(), 1)
	var base_rot := _hash01(entity.id * 97 + 13)
	for idx: int in nodes.size():
		_soldiers.append(
			SquadDeployFx.build_soldier_entry(
				nodes[idx], entity.id, idx, total, base_rot, fac, vfx_assets
			)
		)
	_alive_count = _soldiers.size()
	_sync_casualties(entity, true)
	for entry: Dictionary in _soldiers:
		if bool(entry["alive"]):
			_set_state(entry, AnimState.IDLE, true)


func total_soldiers() -> int:
	return _soldiers.size()


func alive_soldier_count() -> int:
	return _alive_count


func visible_soldier_count() -> int:
	var count := 0
	for entry: Dictionary in _soldiers:
		count += 1 if (entry["node"] as Node3D).visible else 0
	return count


## Returns seeded per-soldier variation (`phase_frac`, `speed_scale`, `yaw_jitter`, `base_pos`).
func soldier_variation(idx: int) -> Dictionary:
	return _soldiers[idx] if idx >= 0 and idx < _soldiers.size() else {}


func muzzle_world_pos() -> Vector3:
	return _last_muzzle_pos


## Begins a pure-view staggered exit-to-formation deployment from a transport's exit point.
func begin_unload_exit(
	squad_origin: Vector3,
	squad_yaw: float,
	carrier_pos: Vector3,
	carrier_alt: float,
	carrier_yaw: float,
	is_heli: bool
) -> void:
	SquadDeployFx.begin(
		_soldiers, squad_origin, squad_yaw, carrier_pos, carrier_alt, carrier_yaw, is_heli
	)
	for entry: Dictionary in _soldiers:
		if bool(entry["alive"]) and bool(entry.get("deploy_active", false)):
			_set_state(entry, AnimState.RUN, true, 1.0)


## True while any soldier is still completing the exit-to-formation deployment transition.
func is_deploying() -> bool:
	for entry: Dictionary in _soldiers:
		if bool(entry["alive"]) and bool(entry.get("deploy_active", false)):
			return true
	return false


## Last computed ground-stride speed ratio (1.0 at full run speed, scaled down when slowed).
func stride_speed_ratio() -> float:
	return _last_stride_ratio


## Pauses soldier AnimationPlayers while the squad is hidden under fog of war (zero skinning CPU).
func set_view_active(active: bool) -> void:
	if active == _view_active:
		return
	_view_active = active
	SquadDeployFx.set_players_active(_soldiers, active)


## True when strategic-zoom animation LOD (staggered manual stepping) is currently active.
func is_strategic_anim_lod() -> bool:
	return _anim_manual


func update(entity: Entity, delta: float) -> void:
	_sync_casualties(entity, false)
	var use_manual := Presentation.zoom() >= STRATEGIC_ANIM_LOD_ZOOM and not is_deploying()
	_sync_anim_lod(use_manual, delta)
	var step_dist := Fx.dist(entity.prev_pos, entity.pos)
	var walking := not entity.engaged and step_dist > 2
	var suppressed := entity.is_suppressed()
	var step_mps := (
		float(step_dist) * float(Rules.TICKS_PER_SECOND) * WorldSpace.CELL_SIZE / float(Fx.ONE)
	)
	var norm_mps := maxf(
		(
			float(entity.def.speed)
			* float(Rules.TICKS_PER_SECOND)
			* WorldSpace.CELL_SIZE
			/ float(Fx.ONE)
		),
		0.8
	)
	var stride_ratio := clampf(step_mps / norm_mps, 0.45, 1.0) if walking else 1.0
	_last_stride_ratio = stride_ratio
	_run_clock += delta * stride_ratio if walking else 0.0
	_aim_timer = maxf(_aim_timer - delta, 0.0)
	for entry: Dictionary in _soldiers:
		var node := entry["node"] as Node3D
		var flash := entry["flash"] as MeshInstance3D
		var ft := maxf(float(entry["flash_timer"]) - delta, 0.0)
		entry["flash_timer"] = ft
		if ft <= 0.0 and flash != null and flash.visible:
			flash.visible = false
		if not bool(entry["alive"]):
			if node.visible:
				var age := float(entry["death_age"]) + delta
				entry["death_age"] = age
				if age >= DEATH_VISIBLE_TIME or (walking and age >= DEATH_MOVE_HIDE_TIME):
					node.visible = false
					var dead_ap := entry["player"] as AnimationPlayer
					if dead_ap != null:
						dead_ap.active = false
			continue
		var st := maxf(float(entry.get("shoot_timer", 0.0)) - delta, 0.0)
		entry["shoot_timer"] = st
		if SquadDeployFx.step_soldier(entry, delta, st > 0.0):
			_set_state(entry, AnimState.RUN, false, 1.05)
			_advance_phase(entry, delta)
			continue
		var wanted := AnimState.IDLE
		if walking:
			wanted = AnimState.RUN
		elif st > 0.0:
			wanted = AnimState.SHOOT
		elif _aim_timer > 0.0 or suppressed:
			wanted = AnimState.SUPPRESSED
		var bp := entry["base_pos"] as Vector3
		var byaw := float(entry["base_yaw"])
		var ty := bp.y - 0.14 if (suppressed and not walking) else bp.y
		if walking:
			var ph := _run_clock * float(entry["sway_freq"]) + float(entry["phase_frac"]) * TAU
			var ox := sin(ph) * STRIDE_LAT_SWAY
			var oz := cos(ph * 0.5) * (STRIDE_LAT_SWAY * 0.7)
			node.position = Vector3(bp.x + ox, ty, bp.z + oz)
			node.rotation.y = byaw + sin(ph) * STRIDE_YAW_SWAY
		else:
			node.position = Vector3(bp.x, ty, bp.z)
			node.rotation.y = lerp_angle(node.rotation.y, byaw, clampf(delta * 8.0, 0.0, 1.0))
		_set_state(entry, wanted, false, stride_ratio if wanted == AnimState.RUN else 1.0)
		if wanted == AnimState.RUN:
			_advance_phase(entry, delta)


## Plays independent per-soldier firing & aiming poses and sparks weapon muzzle flashes.
func on_shot() -> void:
	_aim_timer = AIM_HOLD_TIME
	if _alive_count <= 0:
		return
	var shooters := mini(3, _alive_count)
	for k: int in shooters:
		var idx := (_shot_cursor + k) % _alive_count
		var entry := _soldiers[idx]
		if not bool(entry["alive"]):
			continue
		entry["shoot_timer"] = SHOOT_HOLD_TIME * lerpf(0.86, 1.14, float(entry["phase_frac"]))
		_set_state(entry, AnimState.SHOOT, true, 1.0)
		var ap := entry["player"] as AnimationPlayer
		if ap != null:
			ap.advance(float(entry["shot_delay"]))
		if k < 2:
			var flash := entry["flash"] as MeshInstance3D
			if flash != null:
				flash.visible = true
				flash.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
				entry["flash_timer"] = FLASH_LIFE
		if k == 0:
			var muzzle := entry["muzzle"] as Node3D
			var node := entry["node"] as Node3D
			if muzzle != null and muzzle.is_inside_tree():
				var pos := muzzle.global_position
				# WHY: ensure first-frame tracer starts at shoulder rifle height even if pose just snapped.
				pos.y = maxf(pos.y, node.global_position.y + 0.72)
				_last_muzzle_pos = pos
	_shot_cursor = (_shot_cursor + 1) % maxi(_alive_count, 1)


func _sync_casualties(entity: Entity, immediate: bool) -> void:
	var target := desired_alive_count(
		0 if entity.dead else entity.hp, entity.def.max_hp, _soldiers.size()
	)
	if target == _alive_count:
		return
	if target < _alive_count:
		for i: int in range(target, _alive_count):
			var entry := _soldiers[i]
			entry["alive"] = false
			entry["death_age"] = 0.0
			var flash := entry["flash"] as MeshInstance3D
			if flash != null:
				flash.visible = false
			var death_anim := str((entry["anims"] as Dictionary).get("death", ""))
			if immediate or death_anim == "":
				(entry["node"] as Node3D).visible = false
				entry["state"] = AnimState.DEAD
				if entry["player"] != null:
					(entry["player"] as AnimationPlayer).active = false
			else:
				_set_state(entry, AnimState.DEAD, true)
	else:
		for i: int in range(_alive_count, target):
			var entry := _soldiers[i]
			entry["alive"] = true
			entry["death_age"] = 0.0
			(entry["node"] as Node3D).visible = true
			if entry["player"] != null:
				(entry["player"] as AnimationPlayer).active = _view_active
			_set_state(entry, AnimState.IDLE, true)
	_alive_count = target


func _sync_anim_lod(use_manual: bool, delta: float) -> void:
	if use_manual != _anim_manual:
		_anim_manual = use_manual
		_anim_accum = 0.0
		SquadDeployFx.set_players_manual(_soldiers, use_manual)
	if not _anim_manual or not _view_active:
		return
	_anim_accum += delta
	_anim_frame += 1
	# WHY: staggered 3-frame stepping at >= 26 m cuts 200-unit skinning CPU ~66% with smooth stride.
	if (_anim_frame + _entity_id) % STRATEGIC_ANIM_STRIDE != 0:
		return
	var step_dt := _anim_accum
	_anim_accum = 0.0
	SquadDeployFx.advance_players(_soldiers, step_dt)


func _advance_phase(entry: Dictionary, delta: float) -> void:
	var ap := entry["player"] as AnimationPlayer
	if ap == null or ap.current_animation == "":
		return
	var anim := ap.get_animation(ap.current_animation)
	if anim != null and anim.length > 0.05:
		entry["anim_phase"] = fmod(
			float(entry["anim_phase"]) + delta * ap.speed_scale / anim.length, 1.0
		)


func _set_state(
	entry: Dictionary, state: AnimState, restart: bool, stride_ratio: float = 1.0
) -> void:
	var ap := entry["player"] as AnimationPlayer
	var prev_state := int(entry["state"])
	var rate := 1.0 if state == AnimState.DEAD else float(entry["speed_scale"]) * stride_ratio
	if not restart and prev_state == state:
		if ap != null and state == AnimState.RUN:
			ap.speed_scale = rate
		return
	entry["state"] = state
	if ap == null:
		return
	var anims: Dictionary = entry["anims"]
	var keys := ["idle", "idle", "run", "shoot", "aim", "death"]
	var anim_name := str(anims.get(keys[clampi(int(state), 0, keys.size() - 1)], ""))
	if anim_name == "":
		anim_name = str(anims.get("idle", ""))
	if anim_name == "":
		return
	if restart and state == AnimState.SHOOT:
		ap.stop()
	ap.speed_scale = rate
	var blend := (
		0.0
		if prev_state == AnimState.NONE
		else (BLEND_SHOOT if state == AnimState.SHOOT else BLEND_MOVE)
	)
	ap.play(anim_name, blend)
	# WHY: restore each soldier's continuous seeded phase so stop/turn/restart never lockstep.
	if state != AnimState.DEAD and state != AnimState.SHOOT:
		var anim := ap.get_animation(anim_name)
		if anim != null and anim.length > 0.05:
			ap.seek(fmod(float(entry["anim_phase"]) * anim.length, anim.length), true)


static func _hash01(n: int) -> float:
	var x := absi((n * 1103515245 + 12345) & 0x7fffffff)
	return float(x % 10000) / 10000.0
