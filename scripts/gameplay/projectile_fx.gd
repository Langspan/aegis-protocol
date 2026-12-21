## Pooled muzzle flashes, luminous tracers and smoking missile/rocket trails.
class_name ProjectileFx
extends Node3D

const MUZZLE_POOL := 24
const TRACER_POOL := 48
const MAX_VISIBLE_TRACERS := 14
const BURST_TRACER_MIN_GAP := 0.15
const BURST_TRACER_BUSY_GAP := 0.28
const MISSILE_POOL := 20
const MISSILE_TRAIL_LIFE := 1.55
const MISSILE_TRAIL_HOLD := 1.65
const MISSILE_TRAIL_MAX_PTS := 34
const MISSILE_TRAIL_STEP_DIST := 0.58
const SUBSAMPLE_DT := 0.020

var _assets: VfxAssets
var _muzzles: Array[Dictionary] = []
var _muzzle_cursor := 0
var _tracers: Array[Dictionary] = []
var _tracer_cursor := 0
var _missiles: Array[Dictionary] = []
var _missile_cursor := 0
var _fx_clock := 0.0
var _burst_times: Dictionary[int, float] = {}


func setup(assets: VfxAssets) -> void:
	_assets = assets
	for i in MUZZLE_POOL:
		var m := MeshInstance3D.new()
		m.mesh = assets.muzzle_mesh
		m.material_override = assets.muzzle_mat
		m.visible = false
		add_child(m)
		_muzzles.append({"node": m, "age": 1.0, "life": 0.08, "base_scale": 1.0, "frames": 0})
	for i in TRACER_POOL:
		var t := MeshInstance3D.new()
		t.mesh = assets.tracer_mesh
		t.material_override = assets.tracer_bullet_mat
		t.visible = false
		add_child(t)
		var tracer_entry: Dictionary = {
			"node": t,
			"active": false,
			"start": Vector3.ZERO,
			"end": Vector3.ZERO,
			"t": 1.0,
			"duration": 0.12,
			"width": 1.0,
			"bolt_len": 2.0,
			"on_hit": Callable(),
		}
		_tracers.append(tracer_entry)
	for i in MISSILE_POOL:
		var root := Node3D.new()
		root.visible = false
		var head := MeshInstance3D.new()
		head.mesh = assets.tracer_mesh
		head.material_override = assets.missile_mat
		head.scale = Vector3(1.6, 1.6, 1.1)
		root.add_child(head)
		add_child(root)
		var ribbon := ImmediateMesh.new()
		var ribbon_mi := MeshInstance3D.new()
		ribbon_mi.name = "MissileTrail_%d" % i
		ribbon_mi.mesh = ribbon
		ribbon_mi.material_override = TrailRibbon.material()
		ribbon_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(ribbon_mi)
		var missile_entry: Dictionary = {
			"root": root,
			"head": head,
			"ribbon": ribbon,
			"ribbon_node": ribbon_mi,
			"pts": [] as Array[Vector3],
			"ages": [] as Array[float],
			"active": false,
			"flying": false,
			"start": Vector3.ZERO,
			"end": Vector3.ZERO,
			"arc": 1.0,
			"age": 0.0,
			"sample_t": 0.0,
			"flight": 0.35,
			"segs": 0,
			"on_hit": Callable(),
		}
		_missiles.append(missile_entry)


func clear_all() -> void:
	for entry in _muzzles:
		(entry["node"] as MeshInstance3D).visible = false
		entry["age"] = 1.0
		entry["frames"] = 0
	for entry in _tracers:
		(entry["node"] as MeshInstance3D).visible = false
		entry["active"] = false
		entry["on_hit"] = Callable()
	_burst_times.clear()
	_fx_clock = 0.0
	for entry in _missiles:
		(entry["root"] as Node3D).visible = false
		(entry["ribbon"] as ImmediateMesh).clear_surfaces()
		(entry["pts"] as Array[Vector3]).clear()
		(entry["ages"] as Array[float]).clear()
		entry["active"] = false
		entry["flying"] = false
		entry["segs"] = 0


## Number of currently visible luminous tracer bolts in flight.
func active_visible_tracer_count() -> int:
	var count := 0
	for entry: Dictionary in _tracers:
		if bool(entry["active"]) and (entry["node"] as MeshInstance3D).visible:
			count += 1
	return count


## Total active ribbon segments across all live missile trails (used by FPS-invariance tests).
func active_missile_trail_segments() -> int:
	var total := 0
	for entry: Dictionary in _missiles:
		if bool(entry["active"]):
			total += int(entry["segs"])
	return total


## Number of distinct active missile exhaust trails (each burst/missile keeps its own ribbon).
func active_missile_trail_count() -> int:
	var count := 0
	for entry: Dictionary in _missiles:
		if bool(entry["active"]) and int(entry["segs"]) > 0:
			count += 1
	return count


## Total sampled points across active missile exhaust ribbons (capped by pool * MAX_PTS).
func active_missile_trail_points() -> int:
	var total := 0
	for entry: Dictionary in _missiles:
		if bool(entry["active"]):
			total += (entry["pts"] as Array[Vector3]).size()
	return total


func spawn_shot(
	start: Vector3,
	end: Vector3,
	warhead: EntityDef.Warhead,
	muzzle_offset: float,
	owner_id: int = 0,
	on_hit: Callable = Callable(),
	show_muzzle: bool = true
) -> void:
	if _assets == null:
		return
	var diff := end - start
	var dist := diff.length()
	if dist < 0.05:
		return
	var dir := diff / dist
	var muzzle := start + dir * minf(muzzle_offset, dist * 0.4)
	if warhead == EntityDef.Warhead.MISSILE:
		if show_muzzle:
			_spawn_muzzle(muzzle, 1.1, 0.11)
		_spawn_missile(muzzle, end, dist, clampf(dist * 0.14, 0.45, 2.8), on_hit)
		return
	var is_ap := warhead == EntityDef.Warhead.ARMOR_PIERCING
	var is_he := warhead == EntityDef.Warhead.HIGH_EXPLOSIVE
	var flash_scale := 1.25 if is_ap else (0.95 if is_he else 0.48)
	var show_tracer := _allow_visible_tracer(muzzle, warhead, owner_id)
	if show_muzzle and (is_ap or show_tracer):
		_spawn_muzzle(muzzle, flash_scale, 0.10 if is_ap else 0.07)
	_spawn_tracer(muzzle, end, dist, warhead, owner_id, on_hit, show_tracer)


## High parabolic smoking rocket/shell arc for artillery, calling `on_hit` on impact.
func spawn_artillery(
	start: Vector3, end: Vector3, on_hit: Callable, show_muzzle: bool = true
) -> void:
	if _assets == null:
		return
	var dist := start.distance_to(end)
	if dist < 0.05:
		return
	if show_muzzle:
		_spawn_muzzle(start, 1.5, 0.12)
	var peak := clampf(dist * 0.28, 3.0, 9.0)
	_spawn_missile(start, end, dist, peak, on_hit, 0.48)


func _spawn_muzzle(at: Vector3, base_scale: float, life: float) -> void:
	var entry := _muzzles[_muzzle_cursor]
	_muzzle_cursor = (_muzzle_cursor + 1) % _muzzles.size()
	var node: MeshInstance3D = entry["node"]
	node.position = at
	node.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
	node.scale = Vector3.ONE * base_scale
	node.visible = true
	entry["age"] = 0.0
	entry["life"] = maxf(life, ImpactFx.CORE_MIN_LIFE)
	entry["base_scale"] = base_scale
	entry["frames"] = 0


func _allow_visible_tracer(origin: Vector3, warhead: EntityDef.Warhead, owner_id: int) -> bool:
	# WHY: main-gun AP shots always read; rapid bullet/HE bursts thin duplicate orange tracers.
	if warhead == EntityDef.Warhead.ARMOR_PIERCING:
		return true
	var active_n := active_visible_tracer_count()
	if active_n >= MAX_VISIBLE_TRACERS:
		return false
	var key := (
		(int(roundf(origin.x * 0.5)) * 4096 + int(roundf(origin.z * 0.5))) * 16
		+ int(warhead) * 4
		+ (owner_id & 3)
	)
	var gap := BURST_TRACER_BUSY_GAP if active_n >= 7 else BURST_TRACER_MIN_GAP
	if warhead == EntityDef.Warhead.HIGH_EXPLOSIVE:
		gap *= 0.72
	if _burst_times.has(key) and _fx_clock - float(_burst_times[key]) < gap:
		return false
	if _burst_times.size() > 128:
		_burst_times.clear()
	_burst_times[key] = _fx_clock
	return true


func _spawn_tracer(
	start: Vector3,
	end: Vector3,
	dist: float,
	warhead: EntityDef.Warhead,
	owner_id: int = 0,
	on_hit: Callable = Callable(),
	show_visual: bool = true
) -> void:
	var entry := _tracers[_tracer_cursor]
	_tracer_cursor = (_tracer_cursor + 1) % _tracers.size()
	var node: MeshInstance3D = entry["node"]
	var speed := 62.0
	var width := 0.65
	var bolt_len := 2.0
	if warhead == EntityDef.Warhead.ARMOR_PIERCING:
		node.material_override = _assets.tracer_ap_mat
		speed = 50.0
		width = 1.25
		bolt_len = 3.2
	elif warhead == EntityDef.Warhead.HIGH_EXPLOSIVE:
		node.material_override = _assets.tracer_red_mat if owner_id == 1 else _assets.tracer_he_mat
		speed = 56.0
		width = 1.0
		bolt_len = 2.6
	else:
		node.material_override = (
			_assets.tracer_red_mat if owner_id == 1 else _assets.tracer_bullet_mat
		)
	entry["active"] = true
	entry["start"] = start
	entry["end"] = end
	entry["t"] = 0.0
	entry["duration"] = clampf(dist / speed, 0.09, 0.34)
	entry["width"] = width
	entry["bolt_len"] = minf(bolt_len, dist * 0.88)
	entry["on_hit"] = on_hit
	node.visible = show_visual
	if show_visual:
		_position_tracer(entry)


func _spawn_missile(
	start: Vector3, end: Vector3, dist: float, arc: float, on_hit: Callable, flight_override := -1.0
) -> void:
	var entry := _missiles[_missile_cursor]
	_missile_cursor = (_missile_cursor + 1) % _missiles.size()
	var root: Node3D = entry["root"]
	var head: MeshInstance3D = entry["head"]
	var ribbon: ImmediateMesh = entry["ribbon"]
	var pts: Array[Vector3] = entry["pts"]
	var ages: Array[float] = entry["ages"]
	root.position = start
	root.visible = true
	head.visible = true
	ribbon.clear_surfaces()
	pts.clear()
	ages.clear()
	pts.append(start)
	ages.append(0.0)
	entry["active"] = true
	entry["flying"] = true
	entry["start"] = start
	entry["end"] = end
	entry["arc"] = arc
	entry["age"] = 0.0
	entry["sample_t"] = 0.0
	entry["segs"] = 0
	var default_flight := clampf(dist / 24.0, 0.22, 0.55)
	entry["flight"] = flight_override if flight_override > 0.0 else default_flight
	entry["on_hit"] = on_hit


func _process(delta: float) -> void:
	step_fx(delta)


## Advances all pooled muzzle flashes, tracers, and continuous exhaust trails (callable in tests).
func step_fx(delta: float) -> void:
	_fx_clock += maxf(delta, 0.0)
	_step_muzzles(delta)
	_step_tracers(delta)
	_step_missiles(delta)


func _step_muzzles(delta: float) -> void:
	for entry in _muzzles:
		var node: MeshInstance3D = entry["node"]
		if not node.visible:
			continue
		var frames := int(entry["frames"]) + 1
		entry["frames"] = frames
		var age: float = float(entry["age"]) + delta
		var life: float = float(entry["life"])
		entry["age"] = age
		if age >= life and frames >= ImpactFx.CORE_MIN_FRAMES:
			node.visible = false
			continue
		var t := clampf(age / maxf(life, 0.001), 0.0, 1.0)
		var s: float = float(entry["base_scale"]) * lerpf(1.25, 0.2, t)
		node.scale = Vector3.ONE * s


func _step_tracers(delta: float) -> void:
	for entry in _tracers:
		if not bool(entry["active"]):
			continue
		var t: float = float(entry["t"]) + delta / float(entry["duration"])
		entry["t"] = t
		if t >= 1.0:
			entry["active"] = false
			(entry["node"] as MeshInstance3D).visible = false
			var cb: Callable = entry["on_hit"]
			if cb.is_valid():
				cb.call()
			else:
				_spawn_muzzle(entry["end"], float(entry["width"]) * 0.55, 0.07)
			continue
		if (entry["node"] as MeshInstance3D).visible:
			_position_tracer(entry)


func _position_tracer(entry: Dictionary) -> void:
	var node: MeshInstance3D = entry["node"]
	var start: Vector3 = entry["start"]
	var end: Vector3 = entry["end"]
	var t: float = clampf(float(entry["t"]), 0.0, 1.0)
	var pos := start.lerp(end, t)
	var look_to := end if pos.distance_squared_to(end) > 0.001 else end + (end - start)
	var up := Vector3.UP if absf((look_to - pos).normalized().y) < 0.96 else Vector3.RIGHT
	node.look_at_from_position(pos, look_to, up)
	var w: float = float(entry["width"]) * Presentation.tracer_width_scale()
	var bl: float = float(entry["bolt_len"]) * lerpf(1.0, 1.22, Presentation.zoom_t())
	node.scale = Vector3(w, w, bl)


func _step_missiles(delta: float) -> void:
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	var cam_pos := cam.global_position if cam != null else Vector3(0.0, 35.0, 35.0)
	var trail_alpha := lerpf(0.68, 0.36, Presentation.zoom_t())
	for entry in _missiles:
		if not bool(entry["active"]):
			continue
		var hit_now := TrailRibbon.step_missile_entry(
			entry,
			delta,
			cam_pos,
			trail_alpha,
			MISSILE_TRAIL_LIFE,
			MISSILE_TRAIL_HOLD,
			MISSILE_TRAIL_STEP_DIST,
			MISSILE_TRAIL_MAX_PTS,
			SUBSAMPLE_DT
		)
		if hit_now:
			var cb: Callable = entry["on_hit"]
			if cb.is_valid():
				cb.call()
			else:
				_spawn_muzzle(entry["end"], 1.6, 0.12)
