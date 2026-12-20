## 3D view for incoming support/superweapon missiles, target warning reticles,
## B-2 bomb-line preview, and deployed Krasukha EW jamming domes. Read-only on Sim.
class_name StrikeFx
extends Node3D

var _assets: VfxAssets
var _missiles: Dictionary[int, Node3D] = {}
var _reticles: Dictionary[int, MeshInstance3D] = {}
var _ew_rings: Dictionary[int, MeshInstance3D] = {}
var _preview: Node3D
var _preview_ring: MeshInstance3D
var _preview_line: MeshInstance3D
var _missile_scene: PackedScene
var _tomahawk_scene: PackedScene
var _pulse := 0.0


func setup(assets: VfxAssets) -> void:
	_assets = assets
	var manifest := ModelLibrary.manifest()
	var entry: Dictionary = manifest.get("missile", {})
	var path := str(entry.get("path", ""))
	if path != "" and ResourceLoader.exists(path):
		_missile_scene = load(path)
	var tom_entry: Dictionary = manifest.get("tomahawk", {})
	var tom_path := str(tom_entry.get("path", ""))
	if tom_path != "" and ResourceLoader.exists(tom_path):
		_tomahawk_scene = load(tom_path)
	_build_preview()


func clear_all() -> void:
	for n: Node3D in _missiles.values():
		n.queue_free()
	_missiles.clear()
	for r: MeshInstance3D in _reticles.values():
		r.queue_free()
	_reticles.clear()
	for ring: MeshInstance3D in _ew_rings.values():
		ring.queue_free()
	_ew_rings.clear()
	hide_preview()


func show_preview(power_id: String, target_cell: Vector2i, sim: Sim, player: int) -> void:
	if _preview == null:
		return
	var at := WorldSpace.cell_center(target_cell)
	_preview.position = at + Vector3.UP * 0.12
	_preview.visible = true
	var radius := 6.0 if (power_id == "iskander" or power_id == "shahab3") else 3.4
	if power_id == "b2_strike":
		radius = 2.8
	var torus := _preview_ring.mesh as TorusMesh
	torus.outer_radius = radius * WorldSpace.CELL_SIZE
	torus.inner_radius = maxf(torus.outer_radius - 0.35, 0.2)
	_preview_line.visible = power_id == "b2_strike"
	if power_id == "b2_strike" and sim != null:
		var base := WorldSpace.cell_center(sim.players[player].start_cell)
		for b: Entity in sim.buildings_of(player):
			if b.def.id == "strategic_us":
				base = WorldSpace.to_world(b.pos)
				break
		var dir := at - base
		dir.y = 0.0
		if dir.length_squared() > 0.01:
			_preview_line.rotation.y = atan2(-dir.x, -dir.z)


func hide_preview() -> void:
	if _preview != null:
		_preview.visible = false


func update_from(sim: Sim, alpha: float, delta: float) -> void:
	_pulse += delta * 5.0
	_sync_missiles(sim, alpha)
	_sync_ew_rings(sim)


func _sync_missiles(sim: Sim, alpha: float) -> void:
	var seen := {}
	for s: Dictionary in sim.strikes:
		var id := int(s["id"])
		seen[id] = true
		var node: Node3D = _missiles.get(id)
		if node == null:
			node = _create_missile(str(s["power"]))
			add_child(node)
			_missiles[id] = node
			var ret := _create_reticle(bool(s["superweapon"]))
			ret.position = WorldSpace.to_world(s["target"], 0.14)
			add_child(ret)
			_reticles[id] = ret
		_position_missile(node, s, alpha)
		var r: MeshInstance3D = _reticles[id]
		var scale_p := 1.0 + 0.12 * sin(_pulse)
		r.scale = Vector3(scale_p, 1.0, scale_p)
	for id: int in _missiles.keys():
		if not seen.has(id):
			_missiles[id].queue_free()
			_missiles.erase(id)
			if _reticles.has(id):
				_reticles[id].queue_free()
				_reticles.erase(id)


func _position_missile(node: Node3D, s: Dictionary, alpha: float) -> void:
	var total := maxf(float(s["total_ticks"]), 1.0)
	var t := clampf((float(s["elapsed"]) - 1.0 + alpha) / total, 0.0, 1.0)
	var next_t := minf(t + 0.04, 1.0)
	var power := str(s["power"])
	var pos := WorldSpace.lerp_world(s["prev_pos"], s["pos"], alpha)
	pos.y = _missile_height(power, t)
	var target_w := WorldSpace.to_world(s["target"])
	var origin_w := WorldSpace.to_world(s["origin"])
	var next_pos := origin_w.lerp(target_w, next_t)
	next_pos.y = _missile_height(power, next_t)
	var dir := next_pos - pos
	if dir.length_squared() > 0.0001:
		var up := Vector3.UP if absf(dir.normalized().y) < 0.96 else Vector3.RIGHT
		node.look_at_from_position(pos, pos + dir, up)
	else:
		node.position = pos


static func _missile_height(power: String, t: float) -> float:
	match power:
		"iskander", "shahab3":
			return 1.2 + sin(t * PI) * 26.0
		"kinzhal", "qiam_strike":
			return lerpf(24.0, 0.3, pow(t, 1.2))
		_:
			var cruise := 5.2
			return cruise if t < 0.82 else lerpf(cruise, 0.3, (t - 0.82) / 0.18)


func _create_missile(power: String) -> Node3D:
	var root := Node3D.new()
	var body := Node3D.new()
	var scale_len := 4.4 if power == "iskander" else (2.7 if power == "kinzhal" else 2.8)
	if power == "tomahawk" and _tomahawk_scene != null:
		var tm := _tomahawk_scene.instantiate() as Node3D
		tm.rotation.y = PI
		tm.scale = Vector3.ONE * (scale_len / 5.56)
		body.add_child(tm)
	elif _missile_scene != null:
		var m := _missile_scene.instantiate() as Node3D
		m.rotation.x = -PI / 2.0
		m.scale = Vector3.ONE * (scale_len / 5.0)
		body.add_child(m)
	else:
		var cyl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.12
		cm.bottom_radius = 0.24
		cm.height = scale_len
		cyl.mesh = cm
		cyl.rotation.x = -PI / 2.0
		cyl.material_override = ModelLibrary.flat(Color(0.82, 0.82, 0.78))
		body.add_child(cyl)
	root.add_child(body)
	var flame := MeshInstance3D.new()
	var fm := SphereMesh.new()
	fm.radius = 0.42 if power == "iskander" else 0.28
	fm.height = 1.6 if power == "iskander" else 1.0
	flame.mesh = fm
	flame.rotation.x = PI / 2.0
	flame.position = Vector3(0.0, 0.0, scale_len * 0.52)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(1.0, 0.78, 0.28)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.6, 0.15) if power != "kinzhal" else Color(1.0, 0.85, 0.55)
	fmat.emission_energy_multiplier = 4.5
	flame.material_override = fmat
	root.add_child(flame)
	if _assets != null:
		root.add_child(_make_plume(power))
	return root


func _make_plume(power: String) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINT
	pm.direction = Vector3(0.0, 0.3, 1.0)
	pm.spread = 18.0
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 1.1
	pm.gravity = Vector3(0.2, 0.4, 0.0)
	pm.scale_min = 1.1 if power == "iskander" else 0.65
	pm.scale_max = 1.8 if power == "iskander" else 1.05
	var cols: Array[Color] = [
		Color(1.0, 0.85, 0.55, 0.9),
		Color(0.92, 0.9, 0.88, 0.65),
		Color(0.8, 0.78, 0.76, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.2, 1.0], cols)
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = _assets.quad_mesh
	p.material_override = _assets.missile_trail_mat
	p.amount = 72
	p.lifetime = 2.0
	p.local_coords = false
	p.emitting = true
	p.visibility_aabb = AABB(Vector3(-40.0, -10.0, -40.0), Vector3(80.0, 45.0, 80.0))
	return p


func _create_reticle(is_super: bool) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var torus := TorusMesh.new()
	var outer := 11.0 if is_super else 5.8
	torus.outer_radius = outer
	torus.inner_radius = outer - 0.35
	m.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.18, 0.14, 0.72)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.2, 0.12)
	mat.emission_energy_multiplier = 2.0
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material_override = mat
	return m


func _sync_ew_rings(sim: Sim) -> void:
	var seen := {}
	for e: Entity in sim.entities.values():
		if e.dead or not e.deployed or e.def.ew_radius <= 0:
			continue
		seen[e.id] = true
		var ring: MeshInstance3D = _ew_rings.get(e.id)
		if ring == null:
			ring = _create_ew_ring(float(e.def.ew_radius) / Fx.ONE * WorldSpace.CELL_SIZE)
			add_child(ring)
			_ew_rings[e.id] = ring
		ring.position = WorldSpace.to_world(e.pos, 0.12)
		var pulse_s := 1.0 + 0.015 * sin(_pulse * 0.8)
		ring.scale = Vector3(pulse_s, 1.0, pulse_s)
	for id: int in _ew_rings.keys():
		if not seen.has(id):
			_ew_rings[id].queue_free()
			_ew_rings.erase(id)


func _create_ew_ring(radius: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.outer_radius = radius
	torus.inner_radius = maxf(radius - 0.3, 0.2)
	m.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.88, 1.0, 0.45)
	mat.emission_enabled = true
	mat.emission = Color(0.2, 0.8, 1.0)
	mat.emission_energy_multiplier = 1.6
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.material_override = mat
	return m


func _build_preview() -> void:
	_preview = Node3D.new()
	_preview.visible = false
	_preview_ring = _create_reticle(false)
	_preview.add_child(_preview_ring)
	_preview_line = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.45, 0.08, 18.0)
	_preview_line.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.45, 0.15, 0.65)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.4, 0.1)
	mat.emission_energy_multiplier = 1.8
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_preview_line.material_override = mat
	_preview.add_child(_preview_line)
	add_child(_preview)
