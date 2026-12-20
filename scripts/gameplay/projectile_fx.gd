## Pooled muzzle flashes, luminous tracers and smoking missile/rocket trails.
class_name ProjectileFx
extends Node3D

const MUZZLE_POOL := 24
const TRACER_POOL := 48
const MISSILE_POOL := 20
const MISSILE_TRAIL_HOLD := 4.2

var _assets: VfxAssets
var _muzzles: Array[Dictionary] = []
var _muzzle_cursor := 0
var _tracers: Array[Dictionary] = []
var _tracer_cursor := 0
var _missiles: Array[Dictionary] = []
var _missile_cursor := 0


func setup(assets: VfxAssets) -> void:
	_assets = assets
	for i in MUZZLE_POOL:
		var m := MeshInstance3D.new()
		m.mesh = assets.muzzle_mesh
		m.material_override = assets.muzzle_mat
		m.visible = false
		add_child(m)
		_muzzles.append({"node": m, "age": 1.0, "life": 0.08, "base_scale": 1.0})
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
		var trail := _make_missile_trail(assets)
		root.add_child(trail)
		add_child(root)
		var missile_entry: Dictionary = {
			"root": root,
			"head": head,
			"trail": trail,
			"active": false,
			"flying": false,
			"start": Vector3.ZERO,
			"end": Vector3.ZERO,
			"arc": 1.0,
			"age": 0.0,
			"flight": 0.35,
			"on_hit": Callable(),
		}
		_missiles.append(missile_entry)


func clear_all() -> void:
	for entry in _muzzles:
		(entry["node"] as MeshInstance3D).visible = false
		entry["age"] = 1.0
	for entry in _tracers:
		(entry["node"] as MeshInstance3D).visible = false
		entry["active"] = false
	for entry in _missiles:
		(entry["root"] as Node3D).visible = false
		(entry["trail"] as GPUParticles3D).emitting = false
		entry["active"] = false
		entry["flying"] = false


func spawn_shot(
	start: Vector3,
	end: Vector3,
	warhead: EntityDef.Warhead,
	muzzle_offset: float,
	owner_id: int = 0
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
		_spawn_muzzle(muzzle, 1.1, 0.11)
		_spawn_missile(muzzle, end, dist, clampf(dist * 0.14, 0.45, 2.8), Callable())
		return
	var is_ap := warhead == EntityDef.Warhead.ARMOR_PIERCING
	var is_he := warhead == EntityDef.Warhead.HIGH_EXPLOSIVE
	var flash_scale := 1.75 if is_ap else (1.25 if is_he else 0.62)
	_spawn_muzzle(muzzle, flash_scale, 0.12 if is_ap else 0.08)
	_spawn_tracer(muzzle, end, dist, warhead, owner_id)


## High parabolic smoking rocket/shell arc for artillery, calling `on_hit` on impact.
func spawn_artillery(start: Vector3, end: Vector3, on_hit: Callable) -> void:
	if _assets == null:
		return
	var dist := start.distance_to(end)
	if dist < 0.05:
		return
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
	entry["life"] = life
	entry["base_scale"] = base_scale


func _spawn_tracer(
	start: Vector3, end: Vector3, dist: float, warhead: EntityDef.Warhead, owner_id: int = 0
) -> void:
	var entry := _tracers[_tracer_cursor]
	_tracer_cursor = (_tracer_cursor + 1) % _tracers.size()
	var node: MeshInstance3D = entry["node"]
	var speed := 62.0
	var width := 0.85
	var bolt_len := 2.9
	if warhead == EntityDef.Warhead.ARMOR_PIERCING:
		node.material_override = _assets.tracer_ap_mat
		speed = 50.0
		width = 1.75
		bolt_len = 4.4
	elif warhead == EntityDef.Warhead.HIGH_EXPLOSIVE:
		node.material_override = _assets.tracer_red_mat if owner_id == 1 else _assets.tracer_he_mat
		speed = 56.0
		width = 1.35
		bolt_len = 3.4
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
	node.visible = true
	_position_tracer(entry)


func _spawn_missile(
	start: Vector3, end: Vector3, dist: float, arc: float, on_hit: Callable, flight_override := -1.0
) -> void:
	var entry := _missiles[_missile_cursor]
	_missile_cursor = (_missile_cursor + 1) % _missiles.size()
	var root: Node3D = entry["root"]
	var head: MeshInstance3D = entry["head"]
	var trail: GPUParticles3D = entry["trail"]
	root.position = start
	root.visible = true
	head.visible = true
	trail.emitting = false
	trail.restart()
	trail.emitting = true
	entry["active"] = true
	entry["flying"] = true
	entry["start"] = start
	entry["end"] = end
	entry["arc"] = arc
	entry["age"] = 0.0
	var default_flight := clampf(dist / 24.0, 0.22, 0.55)
	entry["flight"] = flight_override if flight_override > 0.0 else default_flight
	entry["on_hit"] = on_hit


func _process(delta: float) -> void:
	_step_muzzles(delta)
	_step_tracers(delta)
	_step_missiles(delta)


func _step_muzzles(delta: float) -> void:
	for entry in _muzzles:
		var node: MeshInstance3D = entry["node"]
		if not node.visible:
			continue
		var age: float = float(entry["age"]) + delta
		var life: float = float(entry["life"])
		entry["age"] = age
		if age >= life:
			node.visible = false
			continue
		var t := age / life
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
			_spawn_muzzle(entry["end"], float(entry["width"]) * 0.55, 0.06)
			continue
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
	for entry in _missiles:
		if not bool(entry["active"]):
			continue
		var age: float = float(entry["age"]) + delta
		entry["age"] = age
		var flight: float = float(entry["flight"])
		var root: Node3D = entry["root"]
		var head: MeshInstance3D = entry["head"]
		var trail: GPUParticles3D = entry["trail"]
		if bool(entry["flying"]):
			var t := clampf(age / flight, 0.0, 1.0)
			var start: Vector3 = entry["start"]
			var end: Vector3 = entry["end"]
			var arc: float = float(entry["arc"])
			var pos := start.lerp(end, t) + Vector3.UP * (sin(t * PI) * arc)
			var next_t := minf(t + 0.05, 1.0)
			var next_pos := start.lerp(end, next_t) + Vector3.UP * (sin(next_t * PI) * arc)
			var dir := next_pos - pos
			if dir.length_squared() > 0.0001:
				var up := Vector3.UP if absf(dir.normalized().y) < 0.96 else Vector3.RIGHT
				root.look_at_from_position(pos, pos + dir, up)
			else:
				root.position = pos
			if t >= 1.0:
				entry["flying"] = false
				head.visible = false
				trail.emitting = false
				var cb: Callable = entry["on_hit"]
				if cb.is_valid():
					cb.call()
				else:
					_spawn_muzzle(end, 1.6, 0.12)
		elif age >= flight + MISSILE_TRAIL_HOLD:
			entry["active"] = false
			root.visible = false


func _make_missile_trail(assets: VfxAssets) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	pm.direction = Vector3(0.1, 0.4, 0.05)
	pm.spread = 25.0
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.75
	pm.gravity = Vector3(0.45, 0.35, 0.2)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -25.0
	pm.angular_velocity_max = 25.0
	pm.scale_min = 0.56
	pm.scale_max = 0.96
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.45), Vector2(0.28, 1.25), Vector2(1.0, 2.45)]
	)
	var trail_cols: Array[Color] = [
		Color(1.0, 0.95, 0.84, 0.0),
		Color(0.94, 0.94, 0.96, 0.88),
		Color(0.86, 0.87, 0.90, 0.58),
		Color(0.80, 0.82, 0.85, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.08, 0.68, 1.0], trail_cols)
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = assets.quad_mesh
	p.material_override = assets.missile_trail_mat
	p.amount = 64
	p.lifetime = 3.8
	p.local_coords = false
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-30.0, -8.0, -30.0), Vector3(60.0, 30.0, 60.0))
	return p
