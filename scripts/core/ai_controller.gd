## A simple skirmish opponent. It only acts by returning Commands, exactly
## like a human player, so it can never cheat on the rules and it runs
## identically on every machine in a future lockstep match.
class_name AiController
extends RefCounted

const BUILD_ORDER: Array[String] = [
	"power_plant",
	"refinery",
	"barracks",
	"power_plant",
	"war_factory",
	"radar",
	"guard_turret",
	"power_plant",
	"refinery",
	"guard_turret",
	"power_plant",
	"war_factory",
]
const DEFEND_RADIUS := 14
const MAX_HARVESTERS := 4
const MIN_RING := 3
const MAX_RING := 14

var player_id: int = 0
var attacking: bool = false


func _init(id: int) -> void:
	player_id = id


func think(sim: Sim) -> Array[Command]:
	var cmds: Array[Command] = []
	var p := sim.players[player_id]
	_deploy_mcv(sim, p, cmds)
	_build_structures(sim, p, cmds)
	_train_units(sim, p, cmds)
	_command_army(sim, p, cmds)
	return cmds


func _deploy_mcv(sim: Sim, p: PlayerState, cmds: Array[Command]) -> void:
	if p.owned.get("construction_yard", 0) > 0:
		return
	for u in sim.units_of(player_id):
		if u.def.deploys_to != "":
			cmds.append(Command.make(Command.Type.DEPLOY, player_id, [u.id]))
			return


func _build_structures(sim: Sim, p: PlayerState, cmds: Array[Command]) -> void:
	if p.ready_structure != "":
		var spot := find_spot(sim, Rules.get_def(p.ready_structure))
		if spot != Pathing.NO_CELL:
			var place := Command.make(Command.Type.PLACE, player_id, [], spot)
			place.def_id = p.ready_structure
			cmds.append(place)
		return
	if not p.queue(EntityDef.Category.STRUCTURE).is_empty():
		return
	var next := _next_structure(p)
	if next != "":
		cmds.append(_queue(next))


func _next_structure(p: PlayerState) -> String:
	if p.power_made - p.power_used < 20 and p.owned.get("construction_yard", 0) > 0:
		return "power_plant"
	var seen := {}
	for id in BUILD_ORDER:
		seen[id] = seen.get(id, 0) + 1
		if p.owned.get(id, 0) < seen[id] and p.meets_requirements(Rules.get_def(id)):
			return id
	return ""


func _train_units(sim: Sim, p: PlayerState, cmds: Array[Command]) -> void:
	var reserve := 600 if p.owned.get("war_factory", 0) == 0 else 0
	if p.queue(EntityDef.Category.INFANTRY).size() < 2 and p.credits > reserve + 100:
		var roll := sim.rng.randi_range(0, 2)
		var infantry := "rocket_soldier" if roll == 0 else "rifleman"
		if p.meets_requirements(Rules.get_def(infantry)):
			cmds.append(_queue(infantry))
	if p.queue(EntityDef.Category.VEHICLE).size() >= 2 or p.owned.get("war_factory", 0) == 0:
		return
	var harvesters := 0
	for u in sim.units_of(player_id):
		harvesters += 1 if u.def.is_harvester else 0
	var refineries: int = p.owned.get("refinery", 0)
	if harvesters < mini(refineries + 1, MAX_HARVESTERS):
		cmds.append(_queue("harvester"))
		return
	cmds.append(_queue(_pick_vehicle(sim, p)))


func _pick_vehicle(sim: Sim, p: PlayerState) -> String:
	var options: Array[String] = []
	for def in Rules.buildable_for(p.faction, "war_factory"):
		if def.has_weapon() and p.meets_requirements(def):
			options.append(def.id)
	if options.is_empty():
		return "harvester"
	options.sort()
	var main_tank := "sabre_tank" if p.faction == "accord" else "bison_tank"
	if sim.rng.randi_range(0, 2) > 0 and options.has(main_tank):
		return main_tank
	return options[sim.rng.randi_range(0, options.size() - 1)]


func _command_army(sim: Sim, p: PlayerState, cmds: Array[Command]) -> void:
	var army: Array[int] = []
	var idle: Array[int] = []
	for u in sim.units_of(player_id):
		if u.def.has_weapon():
			army.append(u.id)
			if u.order == Entity.Order.IDLE:
				idle.append(u.id)
	var threat := _threat_near_base(sim, p)
	if threat != Pathing.NO_CELL and not attacking:
		if not idle.is_empty():
			cmds.append(Command.make(Command.Type.ATTACK_MOVE, player_id, idle, threat))
		return
	var aggression := sim.tuning.ai_aggression
	var wave := 14 - aggression
	if aggression > 0 and army.size() >= wave:
		attacking = true
	elif army.size() <= Fx.div(wave, 3):
		attacking = false
	if attacking and not idle.is_empty():
		var target := _enemy_target(sim)
		if target != Pathing.NO_CELL:
			cmds.append(Command.make(Command.Type.ATTACK_MOVE, player_id, idle, target))


func _threat_near_base(sim: Sim, p: PlayerState) -> Vector2i:
	var base := _base_cell(sim, p)
	for e: Entity in sim.entities.values():
		if e.dead or e.is_building() or not sim.are_enemies(player_id, e.owner):
			continue
		if Fx.dist_sq(e.center_cell(), base) <= DEFEND_RADIUS * DEFEND_RADIUS:
			return e.center_cell()
	return Pathing.NO_CELL


func _enemy_target(sim: Sim) -> Vector2i:
	var best := Pathing.NO_CELL
	for e: Entity in sim.entities.values():
		if e.dead or not sim.are_enemies(player_id, e.owner):
			continue
		if e.def.id == "construction_yard" or e.def.deploys_to != "":
			return e.center_cell()
		if best == Pathing.NO_CELL and e.is_building():
			best = e.center_cell()
	return best


func _base_cell(sim: Sim, p: PlayerState) -> Vector2i:
	for b in sim.buildings_of(player_id):
		if b.def.id == "construction_yard":
			return b.center_cell()
	return p.start_cell


## A free spot near the base, leaving a one-cell lane around every building.
func find_spot(sim: Sim, def: EntityDef) -> Vector2i:
	var p := sim.players[player_id]
	var center := _base_cell(sim, p)
	if def.id == "refinery":
		var ore := SimHarvest.nearest_ore(sim, center)
		if ore != Pathing.NO_CELL:
			center = Vector2i(Fx.div(center.x + ore.x, 2), Fx.div(center.y + ore.y, 2))
	var own := sim.buildings_of(player_id)
	for r in range(MIN_RING, MAX_RING):
		for c in Pathing.ring(center, r):
			if sim.pathing.can_place(def, c, own) and _has_lane(sim, def, c):
				return c
	return Pathing.NO_CELL


func _has_lane(sim: Sim, def: EntityDef, cell: Vector2i) -> bool:
	var area := Rect2i(cell, def.footprint).grow(1)
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var c := Vector2i(x, y)
			if sim.pathing.building_at.has(c) or sim.map.ore_at(c) > 0:
				return false
	return true


func _queue(def_id: String) -> Command:
	var cmd := Command.make(Command.Type.QUEUE, player_id)
	cmd.def_id = def_id
	return cmd
