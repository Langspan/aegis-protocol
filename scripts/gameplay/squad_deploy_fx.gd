## Pure-view exit-to-formation deployment kinematics for infantry squads unloading
## from transport helicopters (cabin drop + sprint) or IFVs (rear-ramp sprint).
class_name SquadDeployFx
extends RefCounted

const HELI_STAGGER_SEC := 0.055
const HELI_EXIT_DUR := 0.42
const HELI_DROP_FRAC := 0.28
const IFV_STAGGER_SEC := 0.045
const IFV_EXIT_DUR := 0.38

static var _configured_libs: Dictionary[int, bool] = {}


## Releases cached animation library configuration state.
static func clear_cache() -> void:
	_configured_libs.clear()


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
			holder.scale = Vector3.ONE / maxf(_ancestor_scale(skel, soldier), 0.001)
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


## Resolves Idle/Aim/Run/Shoot/Death clip names and ensures looping modes on shared libs.
static func resolve_anims(ap: AnimationPlayer) -> Dictionary:
	if ap == null:
		return {}
	var lib := ap.get_animation_library("")
	if lib != null and not _configured_libs.has(lib.get_instance_id()):
		_configured_libs[lib.get_instance_id()] = true
		for anim_name: StringName in lib.get_animation_list():
			var anim := lib.get_animation(anim_name)
			if anim != null:
				var is_death := String(anim_name).to_lower().contains("death")
				anim.loop_mode = Animation.LOOP_NONE if is_death else Animation.LOOP_LINEAR
	var names := ap.get_animation_list()
	return {
		"idle": _pick(names, ["idle_gun", "idle_neutral", "idle"]),
		"aim": _pick(names, ["idle_gun_pointing", "idle_gun", "idle"]),
		"run": _pick(names, ["run", "walk"]),
		"shoot": _pick(names, ["idle_gun_shoot", "gun_shoot", "idle_gun_pointing", "idle"]),
		"death": _pick(names, ["death"]),
	}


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


## Attaches a reusable muzzle-flash quad to the soldier's weapon muzzle node.
static func attach_flash(soldier: Node3D, muzzle: Node3D, vfx_assets: VfxAssets) -> MeshInstance3D:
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


## Configures staggered exit-to-formation start offsets on `soldiers` inside squad local space.
static func begin(
	soldiers: Array[Dictionary],
	squad_origin: Vector3,
	squad_yaw: float,
	carrier_pos: Vector3,
	carrier_alt: float,
	carrier_yaw: float,
	is_heli: bool
) -> void:
	var inv_rot := Basis(Vector3.UP, -squad_yaw)
	var c_fwd := Vector3(-sin(carrier_yaw), 0.0, -cos(carrier_yaw))
	var c_right := Vector3(cos(carrier_yaw), 0.0, -sin(carrier_yaw))
	var stagger := HELI_STAGGER_SEC if is_heli else IFV_STAGGER_SEC
	var dur := HELI_EXIT_DUR if is_heli else IFV_EXIT_DUR
	var drop_y := clampf(carrier_alt - 0.12, 0.35, 1.55) if is_heli else 0.0
	for idx: int in soldiers.size():
		var entry: Dictionary = soldiers[idx]
		if not bool(entry["alive"]):
			continue
		var world_exit := carrier_pos
		if is_heli:
			var side := -1.0 if idx % 2 == 0 else 1.0
			var door_z := lerpf(-0.22, 0.22, float(idx % 3) / 2.0)
			world_exit = carrier_pos + c_right * (side * 0.52) + c_fwd * door_z
			world_exit.y = drop_y
		else:
			var lane := (float(idx % 3) - 1.0) * 0.28
			world_exit = carrier_pos - c_fwd * 1.45 + c_right * lane
			world_exit.y = 0.0
		var local_start := inv_rot * (world_exit - squad_origin)
		local_start.y = drop_y
		var bp := entry["base_pos"] as Vector3
		var ground_release := Vector3(local_start.x, bp.y, local_start.z)
		if is_heli:
			var out_dir := Vector3(bp.x - local_start.x, 0.0, bp.z - local_start.z)
			if out_dir.length_squared() > 0.01:
				ground_release += out_dir.normalized() * 0.35
		entry["deploy_active"] = true
		entry["deploy_heli"] = is_heli
		entry["deploy_elapsed"] = 0.0
		entry["deploy_delay"] = float(idx) * stagger
		entry["deploy_dur"] = dur
		entry["deploy_start"] = local_start
		entry["deploy_ground"] = ground_release
		var node := entry["node"] as Node3D
		node.position = local_start
		# WHY: soldier 0 exits immediately on tick 0 so the squad is visible as soon as targetable.
		node.visible = idx == 0


## Steps one soldier's exit-to-formation motion; returns true while still deploying.
static func step_soldier(entry: Dictionary, delta: float, firing_now: bool) -> bool:
	if not bool(entry.get("deploy_active", false)):
		return false
	var node := entry["node"] as Node3D
	var bp := entry["base_pos"] as Vector3
	var elapsed := float(entry["deploy_elapsed"]) + delta
	entry["deploy_elapsed"] = elapsed
	var delay := float(entry["deploy_delay"])
	var dur := maxf(float(entry["deploy_dur"]), 0.05)
	if elapsed < delay:
		if firing_now:
			entry["deploy_elapsed"] = delay
			elapsed = delay
		else:
			node.visible = false
			node.position = entry["deploy_start"] as Vector3
			return true
	node.visible = true
	var u := clampf((elapsed - delay) / dur, 0.0, 1.0)
	var start_p := entry["deploy_start"] as Vector3
	var ground_p := entry["deploy_ground"] as Vector3
	var is_heli := bool(entry["deploy_heli"])
	var cur := bp
	if is_heli and u < HELI_DROP_FRAC:
		var du := u / HELI_DROP_FRAC
		var ease_y := 1.0 - (1.0 - du) * (1.0 - du)
		cur = Vector3(
			lerpf(start_p.x, ground_p.x, du),
			lerpf(start_p.y, ground_p.y, ease_y),
			lerpf(start_p.z, ground_p.z, du)
		)
	else:
		var su := (u - HELI_DROP_FRAC) / (1.0 - HELI_DROP_FRAC) if is_heli else u
		var ease_s := su * (2.0 - su)
		cur = ground_p.lerp(bp, ease_s)
	node.position = cur
	var run_vec := Vector2(bp.x - cur.x, bp.z - cur.z)
	if run_vec.length_squared() > 0.01:
		var out_yaw := atan2(-run_vec.x, -run_vec.y)
		node.rotation.y = lerp_angle(node.rotation.y, out_yaw, clampf(delta * 14.0, 0.0, 1.0))
	if u >= 1.0:
		entry["deploy_active"] = false
		node.position = bp
		return false
	return true


## Connects a sim "unloaded" event in WorldView to the squad's exit-to-formation animation.
static func on_unloaded(world: WorldView, ev: Dictionary, viewer: int) -> void:
	var uid := int(ev.get("id", -1))
	var cid := int(ev.get("carrier", -1))
	var u := world.game.sim.get_entity(uid)
	if u == null or u.def.category != EntityDef.Category.INFANTRY:
		return
	if viewer >= 0 and not world.game.sim.fog.is_entity_visible(viewer, u, world.game.sim):
		return
	var u_view := world.ensure_view(u)
	var c_ent := world.game.sim.get_entity(cid)
	var c_view := world.view_of(cid)
	var c_pos := (
		c_view.position
		if c_view != null
		else (WorldSpace.to_world(c_ent.pos) if c_ent != null else u_view.position)
	)
	var is_heli := c_ent != null and c_ent.def.is_heli()
	var c_alt := (
		c_view.model.position.y
		if is_heli and c_view != null and c_view.model != null
		else (HeliAnimator.LOW_HOVER_ALT if is_heli else 0.0)
	)
	var c_yaw := (
		c_view.rotation.y
		if c_view != null
		else (WorldSpace.yaw_for(c_ent.facing) if c_ent != null else u_view.rotation.y)
	)
	u_view.begin_unload_exit(c_pos, c_alt, c_yaw, is_heli)


## Sets AnimationPlayer.active across all soldiers (pausing fog-hidden or dead soldiers).
static func set_players_active(soldiers: Array[Dictionary], active: bool) -> void:
	for entry: Dictionary in soldiers:
		var ap := entry["player"] as AnimationPlayer
		if ap != null:
			ap.active = active and (entry["node"] as Node3D).visible


## Switches soldier AnimationPlayers between MANUAL (strategic LOD) and IDLE callback modes.
static func set_players_manual(soldiers: Array[Dictionary], use_manual: bool) -> void:
	var mode := (
		AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		if use_manual
		else AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE
	)
	for entry: Dictionary in soldiers:
		var ap := entry["player"] as AnimationPlayer
		if ap != null:
			ap.callback_mode_process = mode


## Manually advances active soldier AnimationPlayers by `step_dt` for staggered strategic LOD.
static func advance_players(soldiers: Array[Dictionary], step_dt: float) -> void:
	for entry: Dictionary in soldiers:
		var ap := entry["player"] as AnimationPlayer
		if ap != null and ap.active and ap.is_playing():
			ap.advance(step_dt)


## Builds one seeded soldier entry dictionary with stratified phase/speed/position jitter.
static func build_soldier_entry(
	soldier: Node3D,
	entity_id: int,
	idx: int,
	total: int,
	base_rot: float,
	fac: String,
	vfx_assets: VfxAssets
) -> Dictionary:
	var sid := entity_id * 13 + idx
	InfantryMaterials.apply_to_soldier(soldier, fac, sid)
	var ap := soldier.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var muzzle := soldier.find_child("Muzzle", true, false) as Node3D
	var r_phase := _hash01(sid * 19 + 5)
	var r_spd := _hash01(sid * 37 + 11)
	var phase_frac := fmod(base_rot + (float(idx) + 0.18 + r_phase * 0.64) / float(total), 1.0)
	var slot := (idx + (absi(entity_id) % total)) % total
	var spd := (
		1.0
		+ (
			((float(slot) + 0.2 + r_spd * 0.6) / float(total) * 2.0 - 1.0)
			* SquadAnimator.SPEED_VARIATION
		)
	)
	var yaw_j := (_hash01(sid * 53 + 17) - 0.5) * 2.0 * SquadAnimator.HEADING_JITTER_RAD
	var base_yaw := soldier.rotation.y + yaw_j
	if total > 1:
		soldier.position += Vector3(
			(_hash01(sid * 71 + 23) - 0.5) * 2.0 * SquadAnimator.POSITION_JITTER,
			0.0,
			(_hash01(sid * 89 + 29) - 0.5) * 2.0 * SquadAnimator.POSITION_JITTER
		)
	soldier.rotation.y = base_yaw
	return {
		"node": soldier,
		"base_pos": soldier.position,
		"base_yaw": base_yaw,
		"yaw_jitter": yaw_j,
		"player": ap,
		"anims": resolve_anims(ap),
		"muzzle": muzzle,
		"flash": attach_flash(soldier, muzzle, vfx_assets),
		"flash_timer": 0.0,
		"alive": true,
		"death_age": 0.0,
		"state": SquadAnimator.AnimState.NONE,
		"phase_frac": phase_frac,
		"anim_phase": phase_frac,
		"speed_scale": spd,
		"sway_freq": 5.4 + r_spd * 1.4,
		"shot_delay": 0.02 + r_phase * 0.08,
		"shoot_timer": 0.0,
		"deploy_active": false,
	}


static func _hash01(n: int) -> float:
	var x := absi((n * 1103515245 + 12345) & 0x7fffffff)
	return float(x % 10000) / 10000.0
