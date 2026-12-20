## Drives readable 3D building activity and power status from 40 m down to 6 m:
## sliding factory/barracks doors, traversing gantry cranes, spinning radars and cooling fans,
## refinery flare flames, subtle stack exhaust plumes, and powered/unpowered lighting surfaces.
class_name BuildingAnimator
extends RefCounted

const DOOR_SLIDE_FRAC := 0.72
const DOOR_SPEED := 2.4
const CRANE_TRAVEL := 1.85
const CRANE_SPEED := 1.15
const RADAR_SPEED := 1.35
const FAN_SPEED := 6.5

var _powered := true
var _producing := false
var _sim_init := false
var _last_sim_powered := true
var _last_sim_producing := false
var _door_t := 0.0
var _crane_phase := 0.0
var _flare_phase := 0.0
var _spin_factor := 1.0
var _def_id := ""
var _model: Node3D
var _doors_l: Array[Dictionary] = []
var _doors_r: Array[Dictionary] = []
var _cranes: Array[Dictionary] = []
var _radars: Array[Node3D] = []
var _fans: Array[Node3D] = []
var _flares: Array[Node3D] = []
var _light_slots: Array[Dictionary] = []
var _smoke_emitters: Array[GPUParticles3D] = []


## Scans `model` (including its LOD1 child) for animated subparts, light slots, and stack mouths.
func setup(model: Node3D, def_id: String, vfx_assets: VfxAssets = null) -> void:
	_model = model
	_def_id = def_id
	_doors_l.clear()
	_doors_r.clear()
	_cranes.clear()
	_radars.clear()
	_fans.clear()
	_flares.clear()
	_light_slots.clear()
	_smoke_emitters.clear()
	if model == null:
		return
	for node: Node in model.find_children("*", "Node3D", true, false):
		var n3 := node as Node3D
		if n3 == null:
			continue
		var nname := n3.name
		if nname == "Door_L":
			var slide := _estimate_door_slide(n3)
			_doors_l.append({"node": n3, "base_x": n3.position.x, "slide": slide})
		elif nname == "Door_R":
			var slide := _estimate_door_slide(n3)
			_doors_r.append({"node": n3, "base_x": n3.position.x, "slide": slide})
		elif nname == "CraneBridge":
			_cranes.append({"node": n3, "base_z": n3.position.z})
		elif nname == "RadarDish":
			_radars.append(n3)
		elif nname.begins_with("Fan_"):
			_fans.append(n3)
		elif nname == "FlareFlame":
			_flares.append(n3)
		elif nname.begins_with("StackEmit_") and not _in_lod1(n3):
			_attach_stack_smoke(n3, vfx_assets)
		if n3 is MeshInstance3D:
			_collect_light_slots(n3 as MeshInstance3D)
	_apply_status_visuals()


## Hook for status overlays or sim sync: toggles lights, fans, radars, flare, and stack smoke.
func set_powered(powered: bool) -> void:
	if _powered == powered:
		return
	_powered = powered
	_apply_status_visuals()


## Hook for status overlays or sim sync: opens bay doors, drives crane, and boosts bay lights.
func set_producing(producing: bool) -> void:
	if _producing == producing:
		return
	_producing = producing
	_apply_status_visuals()


func is_powered() -> bool:
	return _powered


func is_producing() -> bool:
	return _producing


## Re-applies current powered/producing light overrides (e.g., after an owner change).
func reapply_status() -> void:
	_apply_status_visuals()


## Current normalized door opening in [0.0, 1.0].
func door_open_amount() -> float:
	return _door_t


## Current crane bridge displacement along local Z.
func crane_offset() -> float:
	return sin(_crane_phase) * CRANE_TRAVEL if _producing and _powered else 0.0


## True when this building exposes animated doors, crane, radar, fans, flare, or status lights.
func has_animated_parts() -> bool:
	return (
		not _doors_l.is_empty()
		or not _doors_r.is_empty()
		or not _cranes.is_empty()
		or not _radars.is_empty()
		or not _fans.is_empty()
		or not _flares.is_empty()
		or not _light_slots.is_empty()
	)


## Reads power and production queue state from `sim` (read-only) when sim state transitions.
func sync_from_sim(entity: Entity, sim: Sim) -> void:
	if entity == null or sim == null:
		return
	if entity.owner < 0 or entity.owner >= sim.players.size():
		return
	var player := sim.players[entity.owner]
	var low := player.low_power()
	var powered_now := not low if entity.def.power < 0 else (player.blackout_ticks <= 0)
	var producing_now := _is_entity_producing(sim, entity)
	if not _sim_init:
		_sim_init = true
		_last_sim_powered = powered_now
		_last_sim_producing = producing_now
		set_powered(powered_now)
		set_producing(producing_now)
		return
	if powered_now != _last_sim_powered:
		_last_sim_powered = powered_now
		set_powered(powered_now)
	if producing_now != _last_sim_producing:
		_last_sim_producing = producing_now
		set_producing(producing_now)


## Advances continuous building motion (doors, cranes, fans, radar dishes, flare flicker).
func update(delta: float) -> void:
	if delta <= 0.0:
		return
	var target_spin := 1.0 if _powered else 0.0
	_spin_factor = move_toward(_spin_factor, target_spin, delta * 1.8)
	if _spin_factor > 0.001:
		var radar_step := delta * RADAR_SPEED * _spin_factor
		for dish: Node3D in _radars:
			dish.rotation.y += radar_step
		var fan_boost := 1.45 if _producing else 1.0
		var fan_step := delta * FAN_SPEED * _spin_factor * fan_boost
		for fan: Node3D in _fans:
			fan.rotation.y += fan_step

	var active := _powered and _producing
	var door_target := 1.0 if active else 0.0
	_door_t = move_toward(_door_t, door_target, delta * DOOR_SPEED)
	for entry: Dictionary in _doors_l:
		var n := entry["node"] as Node3D
		n.position.x = float(entry["base_x"]) - float(entry["slide"]) * _door_t
	for entry: Dictionary in _doors_r:
		var n := entry["node"] as Node3D
		n.position.x = float(entry["base_x"]) + float(entry["slide"]) * _door_t

	if not _cranes.is_empty():
		if active:
			_crane_phase += delta * CRANE_SPEED
		var target_off := sin(_crane_phase) * CRANE_TRAVEL if active else 0.0
		for entry: Dictionary in _cranes:
			var n := entry["node"] as Node3D
			var want := float(entry["base_z"]) + target_off
			n.position.z = lerpf(n.position.z, want, clampf(delta * 4.5, 0.0, 1.0))

	if not _flares.is_empty() and _powered:
		_flare_phase += delta * 9.5
		var pulse := 0.92 + 0.18 * sin(_flare_phase) + 0.08 * sin(_flare_phase * 2.3)
		for flame: Node3D in _flares:
			flame.scale = Vector3(1.0, pulse, 1.0)


func _apply_status_visuals() -> void:
	var active := _powered and _producing
	for slot: Dictionary in _light_slots:
		var mi := slot["mi"] as MeshInstance3D
		var surf := int(slot["surface"])
		var mat_name := str(slot["mat_name"])
		var mat := BuildingMaterials.status_light_material(mat_name, _powered, active)
		if mat != null:
			mi.set_surface_override_material(surf, mat)
	for flame: Node3D in _flares:
		flame.visible = _powered
	for p: GPUParticles3D in _smoke_emitters:
		p.emitting = _powered


func _collect_light_slots(mi: MeshInstance3D) -> void:
	if mi.mesh == null:
		return
	for s: int in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s)
		if src == null:
			continue
		var raw_name := src.resource_name.get_slice(".", 0)
		var mapped := raw_name
		if raw_name == "Lamp":
			mapped = "Light_Work"
		elif raw_name == "Lamp_Red":
			mapped = "Light_Beacon"
		if BuildingMaterials.LIGHT_RECIPES.has(mapped):
			_light_slots.append({"mi": mi, "surface": s, "mat_name": mapped})


func _attach_stack_smoke(mouth: Node3D, vfx_assets: VfxAssets) -> void:
	if vfx_assets == null:
		return
	var particles := GPUParticles3D.new()
	particles.name = "StackSmoke"
	particles.amount = 10
	particles.lifetime = 2.6
	particles.randomness = 0.25
	particles.local_coords = false
	particles.visibility_aabb = AABB(Vector3(-4.0, -1.0, -4.0), Vector3(8.0, 12.0, 8.0))
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0.18, 1.0, 0.08)
	pm.spread = 14.0
	pm.gravity = Vector3(0.25, 0.35, 0.12)
	pm.initial_velocity_min = 0.75
	pm.initial_velocity_max = 1.25
	pm.scale_min = 0.35
	pm.scale_max = 1.15
	pm.color = Color(0.84, 0.82, 0.78, 0.26)
	particles.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.85, 0.85)
	quad.material = vfx_assets.smoke_mat
	particles.draw_pass_1 = quad
	particles.emitting = _powered
	mouth.add_child(particles)
	_smoke_emitters.append(particles)


func _estimate_door_slide(door: Node3D) -> float:
	if door is MeshInstance3D:
		var mi := door as MeshInstance3D
		if mi.mesh != null:
			return maxf(mi.mesh.get_aabb().size.x * DOOR_SLIDE_FRAC, 0.65)
	return 1.35


static func _in_lod1(node: Node) -> bool:
	var cur: Node = node
	while cur != null:
		if cur.name == "LOD1":
			return true
		cur = cur.get_parent()
	return false


static func _is_entity_producing(sim: Sim, entity: Entity) -> bool:
	if entity.dead or not entity.is_building():
		return false
	var p := sim.players[entity.owner]
	for cat: int in SimEconomy.QUEUES:
		var front_id := p.front(cat)
		if front_id == "":
			continue
		var front_def := Rules.get_def(front_id)
		if front_def == null or front_def.produced_by != entity.def.id:
			continue
		for b: Entity in sim.buildings_of(entity.owner):
			if b.def.id == entity.def.id:
				return b.id == entity.id
	if entity.def.id == "refinery":
		for u: Entity in sim.entities.values():
			if (
				not u.dead
				and u.owner == entity.owner
				and u.def.is_harvester
				and u.harvest_state == Entity.HarvestState.UNLOADING
			):
				return true
	return false
