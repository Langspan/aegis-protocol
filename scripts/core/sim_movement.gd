## Moves units along their paths and keeps ground units from stacking.
class_name SimMovement
extends RefCounted

const NEIGHBORS: Array[Vector2i] = [
	Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)
]
const WAYPOINT_REACH := 500


## Cells to walk through to reach `cell` (air units fly straight there).
static func plan(sim: Sim, u: Entity, cell: Vector2i) -> Array[Vector2i]:
	if u.def.is_air():
		var edge := Vector2i(sim.map.width - 1, sim.map.height - 1)
		var direct: Array[Vector2i] = [cell.clamp(Vector2i.ZERO, edge)]
		return direct
	var path := sim.pathing.find_path(u.center_cell(), cell)
	if not path.is_empty() and path[0] == u.center_cell() and path.size() > 1:
		path.remove_at(0)
	return path


static func step(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.is_building() or e.dead or e.def.speed <= 0 or e.engaged:
			continue
		if e.def.is_jet() or (e.def.is_heli() and e.air_state != Entity.AirState.OUTBOUND):
			continue
		_follow_path(e)
	_separate(sim)


static func push_out_of(sim: Sim, building: Entity) -> void:
	if building.def.is_repair_depot:
		return
	var cells := {}
	for c in building.footprint_cells():
		cells[c] = true
	for e: Entity in sim.entities.values():
		if not e.is_building() and not e.def.is_air() and cells.has(e.center_cell()):
			var free := sim.pathing.nearest_walkable(e.center_cell())
			if free != Pathing.NO_CELL:
				e.pos = Fx.cell_center(free)
				e.prev_pos = e.pos
				e.path.clear()


static func _follow_path(e: Entity) -> void:
	if e.path.is_empty():
		if e.order == Entity.Order.MOVE or e.order == Entity.Order.ATTACK_MOVE:
			e.order = Entity.Order.HARVEST if e.def.is_harvester else Entity.Order.IDLE
		return
	var waypoint := Fx.cell_center(e.path[0])
	var spd := Fx.div(e.def.speed, 2) if e.is_suppressed() else e.def.speed
	var moved := Fx.step_toward(e.pos, waypoint, maxi(spd, 1))
	if moved != e.pos:
		e.facing = moved - e.pos
	e.pos = moved
	# WHY: exact equality deadlocks crowded units that separation nudges off cell center.
	if Fx.dist_sq(e.pos, waypoint) <= WAYPOINT_REACH * WAYPOINT_REACH:
		e.path.remove_at(0)


static func _separate(sim: Sim) -> void:
	var buckets: Dictionary[Vector2i, Array] = {}
	for e: Entity in sim.entities.values():
		if e.is_building() or e.dead or e.def.is_air():
			continue
		var c := e.center_cell()
		if not buckets.has(c):
			buckets[c] = []
		buckets[c].append(e)
	for cell: Vector2i in buckets:
		for offset in NEIGHBORS:
			var other_cell := cell + offset
			if not buckets.has(other_cell):
				continue
			_separate_lists(sim, buckets[cell], buckets[other_cell], offset == Vector2i.ZERO)


static func _separate_lists(sim: Sim, a: Array, b: Array, same: bool) -> void:
	for i in a.size():
		var start := i + 1 if same else 0
		for j in range(start, b.size()):
			_push_pair(sim, a[i], b[j])


static func _push_pair(sim: Sim, a: Entity, b: Entity) -> void:
	var min_dist := a.def.radius + b.def.radius
	var d_sq := Fx.dist_sq(a.pos, b.pos)
	if d_sq >= min_dist * min_dist:
		return
	var d := Fx.isqrt(d_sq)
	var delta := b.pos - a.pos
	if d == 0:
		delta = Vector2i(1, 0) if a.id < b.id else Vector2i(-1, 0)
		d = 1
	var push := Fx.div(min_dist - d, 2) + 1
	var shift := Vector2i(Fx.div(delta.x * push, d), Fx.div(delta.y * push, d))
	var a_moving := not a.path.is_empty()
	var b_moving := not b.path.is_empty()
	if a_moving == b_moving or b_moving:
		_nudge(sim, a, -shift)
	if a_moving == b_moving or a_moving:
		_nudge(sim, b, shift)


static func _nudge(sim: Sim, e: Entity, shift: Vector2i) -> void:
	var next := e.pos + shift
	if sim.pathing.is_walkable(Fx.to_cell(next)):
		e.pos = next
