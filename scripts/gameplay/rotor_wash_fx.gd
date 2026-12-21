## Pooled radial helicopter rotor-wash dust clouds and momentum-preserving heli crashes.
## Whenever a helicopter flies below LOW_HOVER_ALT, radial billowing brown/grey dust expands
## outward from under the hull, lingers densely for ~9.5 s after liftoff, then fades over ~10 s.
class_name RotorWashFx
extends Node3D

const LOW_HOVER_ALT := 2.45
const LINGER_HOLD_SEC := 9.5
const FADE_OUT_SEC := 10.0
const ACTIVE_GRACE_SEC := 0.25
const MAX_ACTIVE_WASH := 3
const MAX_ACTIVE_CRASHES := 4
const RADIAL_PARTICLES := 22
const BILLOW_PARTICLES := 14
const STRATEGIC_RATIO := 0.28

var _assets: VfxAssets
var _washes: Array[Dictionary] = []
var _crashes: Array[Dictionary] = []
var _biome: String = "desert"


func setup(assets: VfxAssets) -> void:
	_assets = assets
	for i: int in MAX_ACTIVE_WASH:
		var root := Node3D.new()
		root.name = "RotorWash_%d" % i
		root.visible = false
		var mat := _make_wash_material(assets)
		var radial := _make_ring_emitter(assets, mat, true)
		var billow := _make_ring_emitter(assets, mat, false)
		root.add_child(radial)
		root.add_child(billow)
		add_child(root)
		var slot := {
			"id": -1,
			"root": root,
			"mat": mat,
			"radial": radial,
			"billow": billow,
			"active": false,
			"pulsed_age": 99.0,
			"liftoff_elapsed": 0.0,
			"phase": "idle",
			"opacity": 0.0,
			"intensity": 1.0,
			"surface": CombatSurface.Kind.SAND,
		}
		_washes.append(slot)


func set_biome(biome: String) -> void:
	_biome = biome
	var base := _biome_dust_color()
	for w: Dictionary in _washes:
		var mat := w["mat"] as ShaderMaterial
		if mat != null:
			var prev: Color = mat.get_shader_parameter("tint_color")
			mat.set_shader_parameter("tint_color", Color(base.r, base.g, base.b, prev.a))


func clear_all() -> void:
	for w: Dictionary in _washes:
		w["id"] = -1
		w["active"] = false
		w["phase"] = "idle"
		w["opacity"] = 0.0
		w["liftoff_elapsed"] = 0.0
		w["pulsed_age"] = 99.0
		(w["root"] as Node3D).visible = false
		(w["radial"] as GPUParticles3D).emitting = false
		(w["billow"] as GPUParticles3D).emitting = false
	for c: Dictionary in _crashes:
		var n := c["node"] as Node3D
		if is_instance_valid(n):
			n.queue_free()
	_crashes.clear()


func pulse(entity_id: int, ground_pos: Vector3, intensity := 1.0, surface_kind: int = -1) -> void:
	if _washes.is_empty():
		return
	var resolved_surf: CombatSurface.Kind = (
		(CombatSurface.Kind.SOIL if _biome == "temperate" else CombatSurface.Kind.SAND)
		if surface_kind < 0
		else (surface_kind as CombatSurface.Kind)
	)
	var slot := _find_or_alloc_slot(entity_id)
	var root := slot["root"] as Node3D
	var radial := slot["radial"] as GPUParticles3D
	var billow := slot["billow"] as GPUParticles3D
	var was_idle := not bool(slot["active"])
	slot["id"] = entity_id
	slot["active"] = true
	slot["pulsed_age"] = 0.0
	slot["liftoff_elapsed"] = 0.0
	slot["phase"] = "active"
	slot["intensity"] = clampf(intensity, 0.25, 1.4)
	slot["opacity"] = 1.0
	slot["surface"] = resolved_surf
	root.position = Vector3(ground_pos.x, ground_pos.y + 0.16, ground_pos.z)
	root.visible = true
	if was_idle:
		radial.restart()
		billow.restart()
	radial.emitting = true
	billow.emitting = true
	_sync_slot_presentation(slot)


func spawn_crash(
	def: EntityDef, world_pos: Vector3, yaw: float, velocity: Vector3, on_impact: Callable
) -> void:
	if _assets == null:
		return
	while _crashes.size() >= MAX_ACTIVE_CRASHES:
		var old: Dictionary = _crashes.pop_front()
		if is_instance_valid(old["node"] as Node3D):
			(old["node"] as Node3D).queue_free()
	var holder := Node3D.new()
	holder.name = "HeliCrash_%s" % def.id
	holder.position = world_pos
	holder.rotation = Vector3(0.0, yaw, 0.0)
	var hull := ModelLibrary.build(def)
	for child: Node in hull.find_children("*", "MeshInstance3D", true, false):
		(child as MeshInstance3D).material_override = _assets.wreck_mat
	holder.add_child(hull)
	var trail := _make_crash_smoke(_assets)
	holder.add_child(trail)
	add_child(holder)
	var horiz := Vector3(velocity.x, 0.0, velocity.z)
	if horiz.length_squared() < 1.5:
		horiz = Vector3(-sin(yaw), 0.0, -cos(yaw)) * 4.5
	var rec := {
		"node": holder,
		"trail": trail,
		"vel": Vector3(horiz.x, -0.8, horiz.z),
		"spin": Vector3(1.8, 5.4, 2.6),
		"age": 0.0,
		"impacted": false,
		"on_impact": on_impact,
		"def": def,
	}
	_crashes.append(rec)


func state_of(entity_id: int) -> Dictionary:
	for w: Dictionary in _washes:
		if int(w["id"]) == entity_id and bool(w["active"]):
			var mat := w["mat"] as ShaderMaterial
			var tint: Color = (
				mat.get_shader_parameter("tint_color") as Color if mat != null else Color.WHITE
			)
			return {
				"active": true,
				"phase": str(w["phase"]),
				"opacity": float(w["opacity"]),
				"liftoff_elapsed": float(w["liftoff_elapsed"]),
				"particles": _slot_particles(w),
				"surface": int(w.get("surface", CombatSurface.Kind.SAND)),
				"tint_color": tint,
			}
	return {
		"active": false, "phase": "idle", "opacity": 0.0, "liftoff_elapsed": 0.0, "particles": 0
	}


func active_wash_count() -> int:
	var n := 0
	for w: Dictionary in _washes:
		if bool(w["active"]):
			n += 1
	return n


func active_particle_count() -> int:
	var total := 0
	for w: Dictionary in _washes:
		if bool(w["active"]):
			total += _slot_particles(w)
	return total


func sync_presentation() -> void:
	for w: Dictionary in _washes:
		if bool(w["active"]):
			_sync_slot_presentation(w)


func _process(delta: float) -> void:
	step_wash(delta)
	_step_crashes(delta)


func step_wash(delta: float) -> void:
	for w: Dictionary in _washes:
		if not bool(w["active"]):
			continue
		var pulsed_age := float(w["pulsed_age"]) + delta
		w["pulsed_age"] = pulsed_age
		var radial := w["radial"] as GPUParticles3D
		var billow := w["billow"] as GPUParticles3D
		if pulsed_age <= ACTIVE_GRACE_SEC:
			w["phase"] = "active"
			w["liftoff_elapsed"] = 0.0
			w["opacity"] = 1.0
		else:
			var elapsed := float(w["liftoff_elapsed"]) + delta
			w["liftoff_elapsed"] = elapsed
			radial.emitting = false
			var is_water := (
				int(w.get("surface", CombatSurface.Kind.SAND)) == CombatSurface.Kind.WATER
			)
			var hold_s := 3.5 if is_water else LINGER_HOLD_SEC
			var fade_s := 4.0 if is_water else FADE_OUT_SEC
			if elapsed < hold_s:
				w["phase"] = "linger"
				w["opacity"] = lerpf(1.0, 0.88, elapsed / hold_s)
				billow.emitting = true
			elif elapsed < hold_s + fade_s:
				w["phase"] = "fade"
				var fu := (elapsed - hold_s) / fade_s
				w["opacity"] = clampf(1.0 - fu, 0.0, 1.0) * 0.88
				billow.emitting = fu < 0.35
			else:
				w["active"] = false
				w["phase"] = "idle"
				w["opacity"] = 0.0
				w["id"] = -1
				billow.emitting = false
				(w["root"] as Node3D).visible = false
				continue
		_sync_slot_presentation(w)


func _step_crashes(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for c: Dictionary in _crashes:
		var node := c["node"] as Node3D
		if not is_instance_valid(node):
			continue
		c["age"] = float(c["age"]) + delta
		if not bool(c["impacted"]):
			var vel: Vector3 = c["vel"]
			vel.y -= 14.5 * delta
			c["vel"] = vel
			node.position += vel * delta
			node.rotation += (c["spin"] as Vector3) * delta
			if node.position.y <= 0.12:
				node.position.y = 0.0
				c["impacted"] = true
				var trail := c["trail"] as GPUParticles3D
				if trail != null:
					trail.emitting = false
				var cb: Callable = c["on_impact"]
				if cb.is_valid():
					cb.call(c["def"], node.position, node.rotation.y)
				node.visible = false
			kept.append(c)
		elif float(c["age"]) < 5.0:
			kept.append(c)
		else:
			node.queue_free()
	_crashes = kept


func _find_or_alloc_slot(entity_id: int) -> Dictionary:
	for w: Dictionary in _washes:
		if int(w["id"]) == entity_id and bool(w["active"]):
			return w
	for w: Dictionary in _washes:
		if not bool(w["active"]):
			return w
	var oldest: Dictionary = _washes[0]
	for w: Dictionary in _washes:
		if float(w["liftoff_elapsed"]) > float(oldest["liftoff_elapsed"]):
			oldest = w
	return oldest


func _sync_slot_presentation(w: Dictionary) -> void:
	var zt := Presentation.zoom_t()
	var gs := GraphicsSettings.vfx_scale()
	var surf := int(w.get("surface", CombatSurface.Kind.SAND)) as CombatSurface.Kind
	var surf_w := CombatSurface.rotor_wash_strength(surf)
	var scale_r := lerpf(1.0, STRATEGIC_RATIO, zt) * gs * maxf(surf_w, 0.30)
	var op := float(w["opacity"])
	(w["radial"] as GPUParticles3D).amount_ratio = clampf(
		scale_r * float(w["intensity"]), 0.08, 1.0
	)
	(w["billow"] as GPUParticles3D).amount_ratio = clampf(scale_r * op, 0.06, 1.0)
	var base := CombatSurface.dust_color(surf, _biome)
	var alpha := clampf(lerpf(0.62, 0.28, zt) * op * surf_w, 0.0, 0.68)
	(w["mat"] as ShaderMaterial).set_shader_parameter(
		"tint_color", Color(base.r, base.g, base.b, alpha)
	)


func _slot_particles(w: Dictionary) -> int:
	var total := 0
	var radial := w["radial"] as GPUParticles3D
	var billow := w["billow"] as GPUParticles3D
	if radial != null and radial.emitting:
		total += int(roundf(float(radial.amount) * radial.amount_ratio))
	if billow != null and (billow.emitting or float(w["opacity"]) > 0.05):
		total += int(roundf(float(billow.amount) * billow.amount_ratio * float(w["opacity"])))
	return total


func _biome_dust_color() -> Color:
	return Color(0.77, 0.74, 0.68) if _biome == "temperate" else Color(0.88, 0.82, 0.71)


func _make_wash_material(assets: VfxAssets) -> ShaderMaterial:
	var c := _biome_dust_color()
	# WHY: wide aspect & low tilt spread rotor dust flat across the LZ without stacking balls.
	var mat := assets.make_billow_smoke_mat(Color(c.r, c.g, c.b, 0.54), 0.42, 0.74, 1.10, 0.34)
	mat.set_shader_parameter("puff_aspect", Vector2(2.15, 0.62))
	mat.set_shader_parameter("rotation_scale", 0.18)
	return mat


func _make_dust_emitter(
	assets: VfxAssets,
	mat: Material,
	pm: ParticleProcessMaterial,
	amount: int,
	life: float,
	span: float,
	emit_now := false
) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.process_material = pm
	p.draw_pass_1 = assets.quad_mesh
	p.material_override = mat
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.emitting = emit_now
	p.visibility_aabb = AABB(Vector3(-span, -4.0, -span), Vector3(span * 2.0, 22.0, span * 2.0))
	return p


func _make_ring_emitter(assets: VfxAssets, mat: Material, is_radial: bool) -> GPUParticles3D:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = 2.4 if is_radial else 3.6
	pm.emission_ring_inner_radius = 0.65 if is_radial else 1.10
	pm.emission_ring_height = 0.08 if is_radial else 0.16
	pm.direction = Vector3(0.0, 0.06, 0.0) if is_radial else Vector3(0.18, 0.08, 0.08)
	pm.spread = 32.0 if is_radial else 28.0
	pm.initial_velocity_min = 0.15 if is_radial else 0.12
	pm.initial_velocity_max = 0.48 if is_radial else 0.36
	pm.radial_velocity_min = 3.4 if is_radial else 0.85
	pm.radial_velocity_max = 6.8 if is_radial else 1.95
	pm.damping_min = 1.65 if is_radial else 0.55
	pm.damping_max = 2.65 if is_radial else 0.95
	pm.gravity = (
		CombatSurface.wind_drift(-0.14, 0.45) if is_radial else CombatSurface.wind_drift(0.03, 0.30)
	)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.angular_velocity_min = -18.0 if is_radial else -8.0
	pm.angular_velocity_max = 18.0 if is_radial else 8.0
	pm.anim_offset_min = 0.0
	pm.anim_offset_max = 1.0
	pm.scale_min = 2.8 if is_radial else 3.6
	pm.scale_max = 4.6 if is_radial else 5.8
	pm.scale_curve = VfxAssets.curve_tex(
		[Vector2(0.0, 0.58), Vector2(0.32, 1.16), Vector2(0.75, 1.56), Vector2(1.0, 1.92)]
	)
	var cols: Array[Color] = [
		Color(0.96, 0.95, 0.92, 0.0),
		Color(0.95, 0.93, 0.90, 0.50 if is_radial else 0.42),
		Color(0.91, 0.90, 0.87, 0.34 if is_radial else 0.28),
		Color(0.87, 0.86, 0.83, 0.0),
	]
	pm.color_ramp = VfxAssets.hdr_ramp([0.0, 0.14, 0.64, 1.0], cols)
	var amt := RADIAL_PARTICLES if is_radial else BILLOW_PARTICLES
	var life := 3.8 if is_radial else 6.4
	return _make_dust_emitter(assets, mat, pm, amt, life, 18.0 if is_radial else 22.0)


func _make_crash_smoke(assets: VfxAssets) -> GPUParticles3D:
	return _make_dust_emitter(
		assets, assets.dark_smoke_mat, VfxEjectaAssets.make_crash_smoke_pm(), 36, 2.6, 30.0, true
	)
