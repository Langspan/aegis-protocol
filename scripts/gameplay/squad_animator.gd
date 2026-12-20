## Animates an infantry squad: Run/Idle_Gun/Shoot/Death, muzzle flashes, and HP casualties.
class_name SquadAnimator
extends RefCounted

enum AnimState { NONE, IDLE, RUN, SHOOT, SUPPRESSED, DEAD }

const SHOOT_HOLD_TIME := 0.45
const FLASH_LIFE := 0.09
const DEATH_VISIBLE_TIME := 2.4
const DEATH_MOVE_HIDE_TIME := 0.35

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

static var _configured_libs: Dictionary[int, bool] = {}

var _soldiers: Array[Dictionary] = []
var _alive_count := 0
var _shoot_timer := 0.0
var _shot_cursor := 0
var _run_clock := 0.0
var _last_muzzle_pos := Vector3.INF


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
	var holder := InfantryWeapons.build_holder(prop, prop_role, entry)
	var skels := soldier.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		var skel := skels[0] as Skeleton3D
		var bone := _find_hand_bone(skel)
		if bone != "":
			var att := BoneAttachment3D.new()
			att.name = "WeaponAttachment"
			att.bone_name = bone
			var inv_scale := 1.0 / maxf(_ancestor_scale(skel, soldier), 0.001)
			holder.scale = Vector3.ONE * inv_scale
			att.add_child(holder)
			skel.add_child(att)
			return
	holder.position = Vector3(0.15, 1.1, 0.25)
	soldier.add_child(holder)


static func _find_hand_bone(skel: Skeleton3D) -> String:
	for c: String in ["Wrist.R", "Hand_R", "RightHand"]:
		if skel.find_bone(c) >= 0:
			return c
	return ""


static func _ancestor_scale(node: Node3D, stop_at: Node3D) -> float:
	var total := 1.0
	var cur: Node = node
	while cur != null and cur != stop_at:
		total *= (cur as Node3D).scale.x if cur is Node3D else 1.0
		cur = cur.get_parent()
	return total


## Faction- and role-specific weapon manifest role for one soldier in a squad.
static func weapon_role_for(def_id: String, fac: String, idx: int, sz: int) -> String:
	return InfantryWeapons.role_for(def_id, fac, idx, sz)


## Returns the single shared 1K PBR atlas material used by all 11 infantry weapons.
static func shared_weapon_material() -> StandardMaterial3D:
	return InfantryWeapons.shared_material()


## Releases cached library state (for test cleanup).
static func clear_cache() -> void:
	_configured_libs.clear()
	InfantryWeapons.clear_cache()
	InfantryMaterials.clear_cache()


## Number of standing soldiers for the given HP out of `max_hp` (1 soldier drops per 1/N HP).
static func desired_alive_count(hp: int, max_hp: int, total: int) -> int:
	if total <= 0 or hp <= 0:
		return 0
	return clampi(ceili(float(hp) * float(total) / float(maxi(max_hp, 1))), 1, total)


func setup(entity: Entity, model: Node3D, vfx_assets: VfxAssets = null) -> void:
	_soldiers.clear()
	_shoot_timer = 0.0
	_shot_cursor = 0
	_run_clock = 0.0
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
		var soldier := nodes[idx]
		var sid := entity.id * 13 + idx
		InfantryMaterials.apply_to_soldier(soldier, fac, sid)
		var ap := soldier.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var muzzle := soldier.find_child("Muzzle", true, false) as Node3D
		var r_phase := _hash01(sid * 19 + 5)
		var r_spd := _hash01(sid * 37 + 11)
		var r_yaw := _hash01(sid * 53 + 17)
		# WHY: stratify phase & playback rate per soldier so no two squadmates run in lockstep.
		var phase_frac := fmod(base_rot + (float(idx) + 0.18 + r_phase * 0.64) / float(total), 1.0)
		var slot := (idx + (absi(entity.id) % total)) % total
		var norm := (float(slot) + 0.2 + r_spd * 0.6) / float(total) * 2.0 - 1.0
		var spd := 1.0 + norm * SPEED_VARIATION
		var yaw_j := (r_yaw - 0.5) * 2.0 * HEADING_JITTER_RAD
		var base_yaw := soldier.rotation.y + yaw_j
		if total > 1:
			var dx := (_hash01(sid * 71 + 23) - 0.5) * 2.0 * POSITION_JITTER
			var dz := (_hash01(sid * 89 + 29) - 0.5) * 2.0 * POSITION_JITTER
			soldier.position += Vector3(dx, 0.0, dz)
		soldier.rotation.y = base_yaw
		var s_entry := {
			"node": soldier,
			"base_pos": soldier.position,
			"base_yaw": base_yaw,
			"yaw_jitter": yaw_j,
			"player": ap,
			"anims": _resolve_anims(ap),
			"muzzle": muzzle,
			"flash": _attach_flash(soldier, muzzle, vfx_assets),
			"flash_timer": 0.0,
			"alive": true,
			"death_age": 0.0,
			"state": AnimState.NONE,
			"phase_frac": phase_frac,
			"speed_scale": spd,
			"sway_freq": 5.4 + r_spd * 1.4,
			"shot_delay": 0.02 + r_phase * 0.08,
		}
		_soldiers.append(s_entry)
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


func update(entity: Entity, delta: float) -> void:
	_sync_casualties(entity, false)
	var walking := not entity.engaged and Fx.dist_sq(entity.prev_pos, entity.pos) > 4
	var suppressed := entity.is_suppressed()
	_run_clock += delta if walking else 0.0
	_shoot_timer = maxf(_shoot_timer - delta, 0.0)
	var wanted := AnimState.IDLE
	if walking:
		wanted = AnimState.RUN
	elif _shoot_timer > 0.0:
		wanted = AnimState.SHOOT
	elif suppressed:
		wanted = AnimState.SUPPRESSED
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
			continue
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
		_set_state(entry, wanted, false)


## Plays firing animation on alive soldiers and sparks weapon muzzle flashes.
func on_shot() -> void:
	_shoot_timer = SHOOT_HOLD_TIME
	if _alive_count <= 0:
		return
	for i: int in _alive_count:
		var entry := _soldiers[i]
		if bool(entry["alive"]):
			_set_state(entry, AnimState.SHOOT, true)
			var ap := entry["player"] as AnimationPlayer
			if ap != null:
				ap.advance(float(entry["shot_delay"]))
	var flashes := mini(2, _alive_count)
	for k: int in flashes:
		var idx := (_shot_cursor + k) % _alive_count
		var entry := _soldiers[idx]
		if not bool(entry["alive"]):
			continue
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
			var node := entry["node"] as Node3D
			var anims: Dictionary = entry["anims"]
			var death_anim := str(anims.get("death", ""))
			if immediate or death_anim == "":
				node.visible = false
				entry["state"] = AnimState.DEAD
			else:
				_set_state(entry, AnimState.DEAD, true)
	else:
		for i: int in range(_alive_count, target):
			var entry := _soldiers[i]
			entry["alive"] = true
			entry["death_age"] = 0.0
			(entry["node"] as Node3D).visible = true
			_set_state(entry, AnimState.IDLE, true)
	_alive_count = target


func _set_state(entry: Dictionary, state: AnimState, restart: bool) -> void:
	if not restart and int(entry["state"]) == state:
		return
	entry["state"] = state
	var ap := entry["player"] as AnimationPlayer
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
	ap.speed_scale = 1.0 if state == AnimState.DEAD else float(entry["speed_scale"])
	ap.play(anim_name)
	# WHY: seek looping clips on every state entry (not only restart) so Run/Idle never lockstep.
	if state != AnimState.DEAD and state != AnimState.SHOOT:
		var anim := ap.get_animation(anim_name)
		if anim != null and anim.length > 0.05:
			ap.seek(fmod(float(entry["phase_frac"]) * anim.length, anim.length), true)


static func _hash01(n: int) -> float:
	var x := absi((n * 1103515245 + 12345) & 0x7fffffff)
	return float(x % 10000) / 10000.0


static func _resolve_anims(ap: AnimationPlayer) -> Dictionary:
	if ap == null:
		return {}
	_configure_shared_library(ap)
	var names := ap.get_animation_list()
	return {
		"idle": _pick(names, ["idle_gun", "idle_neutral", "idle"]),
		"aim": _pick(names, ["idle_gun_pointing", "idle_gun", "idle"]),
		"run": _pick(names, ["run", "walk"]),
		"shoot": _pick(names, ["idle_gun_shoot", "gun_shoot", "idle_gun_pointing", "idle"]),
		"death": _pick(names, ["death"]),
	}


static func _configure_shared_library(ap: AnimationPlayer) -> void:
	var lib := ap.get_animation_library("")
	if lib == null or _configured_libs.has(lib.get_instance_id()):
		return
	_configured_libs[lib.get_instance_id()] = true
	for anim_name: StringName in lib.get_animation_list():
		var anim := lib.get_animation(anim_name)
		if anim != null:
			var is_death := String(anim_name).to_lower().contains("death")
			anim.loop_mode = Animation.LOOP_NONE if is_death else Animation.LOOP_LINEAR


static func _pick(names: PackedStringArray, candidates: Array[String]) -> String:
	for want: String in candidates:
		for n: String in names:
			if n.get_slice("|", n.get_slice_count("|") - 1).to_lower() == want:
				return n
	for want: String in candidates:
		for n: String in names:
			if n.to_lower().contains(want):
				return n
	return ""


static func _attach_flash(soldier: Node3D, muzzle: Node3D, vfx_assets: VfxAssets) -> MeshInstance3D:
	if vfx_assets == null or vfx_assets.muzzle_mesh == null or vfx_assets.muzzle_mat == null:
		return null
	var flash := MeshInstance3D.new()
	flash.name = "MuzzleFlash"
	flash.mesh = vfx_assets.muzzle_mesh
	flash.material_override = vfx_assets.muzzle_mat
	flash.scale = Vector3.ONE * 0.45
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.visible = false
	if muzzle != null:
		muzzle.add_child(flash)
	else:
		flash.position = Vector3(0.0, 1.25, 0.6)
		soldier.add_child(flash)
	return flash
