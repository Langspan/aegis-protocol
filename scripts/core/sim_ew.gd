## Electronic warfare (Krasukha EW): jams nearby enemy drones so they lose
## control and return home, and blinds enemy radar/minimap within range while deployed.
class_name SimEw
extends RefCounted

const JAM_DURATION := 45


static func toggle_deploy(sim: Sim, u: Entity) -> void:
	if u.def.ew_radius <= 0:
		return
	u.deployed = not u.deployed
	if u.deployed:
		u.order = Entity.Order.IDLE
		u.target_id = -1
		u.path.clear()
	var ev := {
		"type": "ew_deployed",
		"id": u.id,
		"player": u.owner,
		"deployed": u.deployed,
		"pos": u.pos,
	}
	sim.events.append(ev)


static func is_jammed(e: Entity) -> bool:
	return e != null and e.jammed_ticks > 0


## True when a deployed enemy EW vehicle covers `pos` (hides dots on viewer's minimap).
static func is_blinded_for(sim: Sim, viewer: int, pos: Vector2i) -> bool:
	if viewer < 0 or viewer >= sim.players.size():
		return false
	for e: Entity in sim.entities.values():
		if e.dead or not e.deployed or e.def.ew_radius <= 0:
			continue
		if not sim.are_enemies(viewer, e.owner):
			continue
		var r := e.def.ew_radius
		if Fx.dist_sq(e.pos, pos) <= r * r:
			return true
	return false


## True when every Radar Station owned by `player` lies inside a deployed enemy EW dome.
static func is_radar_jammed(sim: Sim, player: int) -> bool:
	if player < 0 or player >= sim.players.size():
		return false
	var radars := 0
	for b: Entity in sim.buildings_of(player):
		if b.def.gives_radar:
			radars += 1
			if not is_blinded_for(sim, player, b.pos):
				return false
	return radars > 0


static func has_working_radar(sim: Sim, player: int) -> bool:
	if player < 0 or player >= sim.players.size():
		return false
	return sim.players[player].has_radar() and not is_radar_jammed(sim, player)


static func step(sim: Sim) -> void:
	var jammers: Array[Entity] = []
	for e: Entity in sim.entities.values():
		if e.dead:
			continue
		if e.jammed_ticks > 0:
			e.jammed_ticks -= 1
		if e.deployed and e.def.ew_radius > 0:
			jammers.append(e)
	if jammers.is_empty():
		return
	for u: Entity in sim.entities.values():
		if u.dead or not u.def.is_drone():
			continue
		var jammer := _covering_jammer(sim, jammers, u)
		if jammer != null:
			_apply_drone_jam(sim, u, jammer)


static func _covering_jammer(sim: Sim, jammers: Array[Entity], drone: Entity) -> Entity:
	for ew: Entity in jammers:
		if not sim.are_enemies(ew.owner, drone.owner):
			continue
		var r := ew.def.ew_radius
		if Fx.dist_sq(ew.pos, drone.pos) <= r * r:
			return ew
	return null


static func _apply_drone_jam(sim: Sim, drone: Entity, jammer: Entity) -> void:
	var fresh := drone.jammed_ticks <= 0
	drone.jammed_ticks = JAM_DURATION
	drone.target_id = -1
	drone.engaged = false
	var home := _home_cell(sim, drone.owner)
	drone.order = Entity.Order.MOVE
	drone.goal = home
	drone.path = SimMovement.plan(sim, drone, home)
	if fresh:
		var ev := {
			"type": "drone_jammed",
			"id": drone.id,
			"player": drone.owner,
			"by": jammer.owner,
			"pos": drone.pos,
		}
		sim.events.append(ev)


static func _home_cell(sim: Sim, player: int) -> Vector2i:
	for b: Entity in sim.buildings_of(player):
		if b.def.id == "construction_yard":
			return b.center_cell()
	return sim.players[player].start_cell
