## Animates an infantry squad: Run/Idle_Gun/Shoot/Death, muzzle flashes, and HP casualties.
class_name SquadAnimator
extends RefCounted

enum AnimState { NONE, IDLE, RUN, SHOOT, SUPPRESSED, DEAD }

const SHOOT_HOLD_TIME := 0.45
const FLASH_LIFE := 0.09
const DEATH_VISIBLE_TIME := 2.4
const DEATH_MOVE_HIDE_TIME := 0.35

## Weapon prop attached to each infantry unit's right hand bone.
const WEAPON_PROP_BY_DEF := {
	"rifleman": "lowpoly_rifle_prop",
	"rocket_soldier": "rocket_launcher_prop",
	"aa_soldier": "aa_launcher_prop",
	"sniper": "sniper_rifle_prop",
	"delta": "lowpoly_carbine_prop",
	"spetsnaz": "lowpoly_rifle_prop",
}
## Loose tactical formation offsets for 6-soldier rifle squads.
const RIFLE_SQUAD_OFFSETS: Array[Vector3] = [
	Vector3(0.0, 0.0, -0.52),
	Vector3(-0.68, 0.0, -0.14),
	Vector3(0.68, 0.0, -0.14),
	Vector3(-1.02, 0.0, 0.44),
	Vector3(0.06, 0.0, 0.38),
	Vector3(1.02, 0.0, 0.46),
]
## Loose formation offsets for 3-soldier specialist / weapons teams.
const TEAM_SQUAD_OFFSETS: Array[Vector3] = [
	Vector3(0.0, 0.0, -0.44),
	Vector3(-0.62, 0.0, 0.36),
	Vector3(0.62, 0.0, 0.36),
]

static var _configured_libs: Dictionary[int, bool] = {}

var _soldiers: Array[Dictionary] = []
var _alive_count := 0
var _shoot_timer := 0.0
var _shot_cursor := 0
var _last_muzzle_pos := Vector3.INF


## Individual soldier formation offsets for an infantry def (6 rifles, 3 teams, 1 engineer).
static func offsets_for(def: EntityDef) -> Array[Vector3]:
	if def.is_engineer:
		return [Vector3.ZERO]
	if def.id == "rifleman":
		return RIFLE_SQUAD_OFFSETS
	return TEAM_SQUAD_OFFSETS


## Attaches a weapon prop to a soldier's right hand bone, compensating for armature scale.
static func attach_weapon(
	soldier: Node3D, prop: Node3D, prop_role: String, entry: Dictionary
) -> void:
	var holder := _build_weapon_holder(prop, prop_role, entry)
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
	for candidate: String in ["Wrist.R", "Hand_R", "RightHand"]:
		if skel.find_bone(candidate) >= 0:
			return candidate
	return ""


static func _ancestor_scale(node: Node3D, stop_at: Node3D) -> float:
	var total := 1.0
	var cur: Node = node
	while cur != null and cur != stop_at:
		if cur is Node3D:
			total *= (cur as Node3D).scale.x
		cur = cur.get_parent()
	return total


static func _build_weapon_holder(prop: Node3D, prop_role: String, entry: Dictionary) -> Node3D:
	var holder := Node3D.new()
	holder.name = "WeaponHolder"
	var forward := str(entry.get("forward", "+z"))
	if forward == "+x":
		# WHY: map prop +X (barrel) -> bone +Y (aim forward), prop +Y (sights) -> bone -X (up).
		prop.basis = Basis(Vector3(0.0, 1.0, 0.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0))
	else:
		# WHY: map prop +Z (barrel) -> bone +Y (aim forward), prop +Y (sights) -> bone -X (up).
		prop.basis = Basis(Vector3(0.0, 0.0, -1.0), Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0))
	var muzzle := Node3D.new()
	muzzle.name = "Muzzle"
	match prop_role:
		"lowpoly_rifle_prop":
			prop.basis = prop.basis.scaled(Vector3.ONE * 0.84)
			prop.position = Vector3(0.06, -0.09, 0.0)
			muzzle.position = Vector3(-0.08, 0.62, 0.0)
		"lowpoly_carbine_prop":
			prop.basis = prop.basis.scaled(Vector3.ONE * 0.86)
			prop.position = Vector3(0.04, 0.16, 0.0)
			muzzle.position = Vector3(-0.04, 0.50, 0.0)
		"sniper_rifle_prop":
			prop.basis = prop.basis.scaled(Vector3.ONE * 0.86)
			prop.position = Vector3(0.04, 0.16, 0.0)
			muzzle.position = Vector3(-0.08, 0.74, 0.0)
		"aa_launcher_prop":
			prop.basis = prop.basis.scaled(Vector3.ONE * 0.90)
			prop.position = Vector3(-0.08, 0.10, -0.04)
			muzzle.position = Vector3(-0.14, 0.78, -0.04)
		"rocket_launcher_prop":
			prop.basis = prop.basis.scaled(Vector3.ONE * 0.32)
			prop.position = Vector3(-0.06, 0.08, -0.04)
			muzzle.position = Vector3(-0.06, 0.58, -0.04)
		_:
			prop.position = Vector3(0.04, 0.10, 0.0)
			muzzle.position = Vector3(-0.04, 0.60, 0.0)
	for ch: Node in prop.find_children("*", "GeometryInstance3D", true, false):
		(ch as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if prop is GeometryInstance3D:
		(prop as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(prop)
	holder.add_child(muzzle)
	return holder


## Releases cached library state (for test cleanup).
static func clear_cache() -> void:
	_configured_libs.clear()
	InfantryMaterials.clear_cache()


## Number of standing soldiers for the given HP out of `max_hp` (1 soldier drops per 1/N HP).
static func desired_alive_count(hp: int, max_hp: int, total: int) -> int:
	if total <= 0 or hp <= 0:
		return 0
	var safe_max := maxi(max_hp, 1)
	return clampi(ceili(float(hp) * float(total) / float(safe_max)), 1, total)


func setup(entity: Entity, model: Node3D, vfx_assets: VfxAssets = null) -> void:
	_soldiers.clear()
	_shoot_timer = 0.0
	_shot_cursor = 0
	var idx := 0
	var fac := entity.def.faction
	if fac == "":
		fac = "russia" if entity.owner == 1 else "usa"
	for child: Node in model.get_children():
		var soldier := child as Node3D
		if soldier == null:
			continue
		InfantryMaterials.apply_to_soldier(soldier, fac, entity.id * 13 + idx)
		var ap := soldier.find_child("AnimationPlayer", true, false) as AnimationPlayer
		var muzzle := soldier.find_child("Muzzle", true, false) as Node3D
		var entry := {
			"node": soldier,
			"base_y": soldier.position.y,
			"player": ap,
			"anims": _resolve_anims(ap),
			"muzzle": muzzle,
			"flash": _attach_flash(soldier, muzzle, vfx_assets),
			"flash_timer": 0.0,
			"alive": true,
			"death_age": 0.0,
			"state": AnimState.NONE,
			"phase": float(entity.id * 7 + idx * 3) * 0.13,
		}
		_soldiers.append(entry)
		idx += 1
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
		if (entry["node"] as Node3D).visible:
			count += 1
	return count


func muzzle_world_pos() -> Vector3:
	return _last_muzzle_pos


func update(entity: Entity, delta: float) -> void:
	_sync_casualties(entity, false)
	var walking := not entity.engaged and Fx.dist_sq(entity.prev_pos, entity.pos) > 4
	var suppressed := entity.is_suppressed()
	if _shoot_timer > 0.0:
		_shoot_timer = maxf(_shoot_timer - delta, 0.0)
	for entry: Dictionary in _soldiers:
		var node := entry["node"] as Node3D
		var flash := entry["flash"] as MeshInstance3D
		var ft := float(entry["flash_timer"])
		if ft > 0.0:
			ft = maxf(ft - delta, 0.0)
			entry["flash_timer"] = ft
			if ft <= 0.0 and flash != null:
				flash.visible = false
		if not bool(entry["alive"]):
			if node.visible:
				var age := float(entry["death_age"]) + delta
				entry["death_age"] = age
				if age >= DEATH_VISIBLE_TIME or (walking and age >= DEATH_MOVE_HIDE_TIME):
					node.visible = false
			continue
		var base_y := float(entry["base_y"])
		node.position.y = base_y - 0.14 if (suppressed and not walking) else base_y
		var wanted := AnimState.IDLE
		if walking:
			wanted = AnimState.RUN
		elif _shoot_timer > 0.0:
			wanted = AnimState.SHOOT
		elif suppressed:
			wanted = AnimState.SUPPRESSED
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
				ap.advance(0.06)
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
	ap.play(anim_name)
	if restart and state != AnimState.DEAD and state != AnimState.SHOOT:
		var anim := ap.get_animation(anim_name)
		if anim != null and anim.length > 0.05:
			ap.seek(fmod(float(entry["phase"]), anim.length), true)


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


## Configures loop modes once per shared AnimationLibrary so 200+ soldiers share animations.
static func _configure_shared_library(ap: AnimationPlayer) -> void:
	var lib := ap.get_animation_library("")
	if lib == null:
		return
	var lid := lib.get_instance_id()
	if _configured_libs.has(lid):
		return
	_configured_libs[lid] = true
	for anim_name: StringName in lib.get_animation_list():
		var anim := lib.get_animation(anim_name)
		if anim == null:
			continue
		var low := String(anim_name).to_lower()
		anim.loop_mode = Animation.LOOP_NONE if low.contains("death") else Animation.LOOP_LINEAR


static func _pick(names: PackedStringArray, candidates: Array[String]) -> String:
	for want: String in candidates:
		for n: String in names:
			var tail := n.get_slice("|", n.get_slice_count("|") - 1).to_lower()
			if tail == want:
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
