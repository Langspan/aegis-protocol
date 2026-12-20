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
	"airfield",
	"guard_turret",
	"power_plant",
	"refinery",
	"tech_center",
	"guard_turret",
	"power_plant",
	"war_factory",
]
const STRIKE_PRIORITY: Array[String] = [
	"power_plant", "refinery", "radar", "war_factory", "construction_yard"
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
	AiHelis.command(sim, player_id, _base_cell(sim, p), cmds)
	_command_army(sim, p, cmds)
	AiPlanner.command_scouts(sim, player_id, _base_cell(sim, p), cmds)
	_command_jets(sim, cmds)
	AiSpecials.command(sim, player_id, _strike_target(sim), cmds)
	AiStrikes.command(sim, player_id, _strike_target(sim), _base_cell(sim, p), cmds)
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
	var next := _next_structure(sim, p)
	if next != "":
		cmds.append(_queue(next))


func _next_structure(sim: Sim, p: PlayerState) -> String:
	var econ := AiPlanner.next_economy_structure(sim, player_id, p)
	if econ != "":
		return econ
	var defense := _reactive_defense(sim, p)
	if defense != "":
		return defense
	var heli_bld := AiHelis.next_structure(p)
	if heli_bld != "":
		return heli_bld
	var seen := {}
	for id in BUILD_ORDER:
		seen[id] = seen.get(id, 0) + 1
		if p.owned.get(id, 0) < seen[id] and p.meets_requirements(Rules.get_def(id)):
			return id
	return AiStrikes.next_structure(sim, player_id, p)


func _reactive_defense(sim: Sim, p: PlayerState) -> String:
	if p.owned.get("airfield", 0) == 0:
		return ""
	if (
		_enemy_has_air(sim)
		and p.owned.get("sam_site", 0) < 1
		and p.meets_requirements(Rules.get_def("sam_site"))
	):
		return "sam_site"
	if (
		_enemy_has_armor(sim)
		and p.owned.get("bunker", 0) < 2
		and p.meets_requirements(Rules.get_def("bunker"))
	):
		return "bunker"
	return ""


func _enemy_has_armor(sim: Sim) -> bool:
	for e: Entity in sim.entities.values():
		if (
			not e.dead
			and not e.is_building()
			and e.def.armor == EntityDef.Armor.HEAVY
			and e.def.has_weapon()
			and sim.are_enemies(player_id, e.owner)
			and sim.fog.is_entity_visible(player_id, e, sim)
		):
			return true
	return false


func _train_units(sim: Sim, p: PlayerState, cmds: Array[Command]) -> void:
	if AiPlanner.rescue_economy(sim, player_id, p, cmds):
		return
	var reserve := 600 if p.owned.get("war_factory", 0) == 0 else 0
	if p.queue(EntityDef.Category.INFANTRY).size() < 2 and p.credits > reserve + 100:
		var infantry := AiSpecials.pick_infantry(sim, p, player_id, _enemy_has_air(sim))
		if p.meets_requirements(Rules.get_def(infantry)):
			cmds.append(_queue(infantry))
	_train_jet(sim, p, cmds)
	AiHelis.train(sim, player_id, p, cmds)
	var harvesters := 0
	for u in sim.units_of(player_id):
		harvesters += 1 if u.def.is_harvester else 0
	if harvesters == 0 and _rescue_economy(p, cmds):
		return
	if p.queue(EntityDef.Category.VEHICLE).size() >= 2 or p.owned.get("war_factory", 0) == 0:
		return
	var refineries: int = p.owned.get("refinery", 0)
	if harvesters < mini(refineries + 1, MAX_HARVESTERS):
		cmds.append(_queue("tanker"))
		return
	cmds.append(_queue(_pick_vehicle(sim, p)))


func _enemy_has_air(sim: Sim) -> bool:
	for e: Entity in sim.entities.values():
		if (
			not e.dead
			and e.def.is_air()
			and sim.are_enemies(player_id, e.owner)
			and sim.fog.is_entity_visible(player_id, e, sim)
		):
			return true
	for entry: Dictionary in sim.fog.known_for(player_id).values():
		var did := str(entry.get("def", ""))
		if did == "airfield" or did == "helipad":
			return true
	return false


func _pick_vehicle(sim: Sim, p: PlayerState) -> String:
	var special := AiStrikes.pick_vehicle(sim, player_id, p)
	if special != "":
		return special
	var options: Array[String] = []
	var artillery: Array[String] = []
	var has_radar: bool = int(p.owned.get("radar", 0)) > 0
	var arty_count := _count_artillery(sim, p)
	for def in Rules.buildable_for(p.faction, "war_factory"):
		if not def.has_weapon() or def.is_kamikaze or not p.meets_requirements(def):
			continue
		if def.min_range > 0:
			if has_radar and arty_count < 2:
				artillery.append(def.id)
		else:
			options.append(def.id)
	if options.is_empty():
		return "tanker"
	options.sort()
	artillery.sort()
	if (
		sim.tick > 0
		and sim.fog.known_for(player_id).is_empty()
		and options.has("scout_car")
		and AiPlanner.count_vehicle(sim, player_id, p, "scout_car") == 0
		and sim.rng.randi_range(0, 1) == 0
	):
		return "scout_car"
	var aa := "mshorad" if p.faction == "usa" else "pantsir"
	if _enemy_has_air(sim) and options.has(aa) and sim.rng.randi_range(0, 3) == 0:
		return aa
	if not artillery.is_empty() and sim.rng.randi_range(0, 4) == 0:
		return artillery[sim.rng.randi_range(0, artillery.size() - 1)]
	var main_tank := "abrams" if p.faction == "usa" else "t90m"
	var roll := sim.rng.randi_range(0, 4)
	var choice := options[sim.rng.randi_range(0, options.size() - 1)]
	if roll < 3 and options.has(main_tank):
		choice = main_tank
	elif roll == 3 and options.has("ifv"):
		choice = "ifv"
	return choice


func _count_artillery(sim: Sim, p: PlayerState) -> int:
	var count := 0
	for u in sim.units_of(player_id):
		if u.def.min_range > 0:
			count += 1
	for id: String in p.queue(EntityDef.Category.VEHICLE):
		if Rules.get_def(id).min_range > 0:
			count += 1
	return count


func _command_army(sim: Sim, p: PlayerState, cmds: Array[Command]) -> void:
	var army: Array[int] = []
	var idle: Array[int] = []
	for u in sim.units_of(player_id):
		if u.def.is_demolition or u.def.is_infiltrator or u.def.is_kamikaze:
			continue
		if u.def.has_weapon() and not u.def.is_jet() and not u.def.is_super_bomber:
			if u.def.is_heli():
				continue
			army.append(u.id)
			if u.order == Entity.Order.IDLE:
				idle.append(u.id)
	var threat := _threat_near_base(sim, p)
	var base := _base_cell(sim, p)
	var base_under_attack := threat != Pathing.NO_CELL and Fx.dist_sq(threat, base) <= 100
	if threat != Pathing.NO_CELL and (not attacking or base_under_attack):
		if not idle.is_empty():
			cmds.append(Command.make(Command.Type.ATTACK_MOVE, player_id, idle, threat))
		return
	var aggression := sim.tuning.ai_aggression
	var wave := 14 - aggression
	var stalled := army.size() > 0 and AiPlanner.is_stalled(sim, player_id, p)
	if aggression > 0 and (army.size() >= wave or stalled):
		attacking = true
	elif army.size() <= Fx.div(wave, 3) and not stalled:
		attacking = false
	if attacking and not idle.is_empty():
		var target := _enemy_target(sim)
		if target == Pathing.NO_CELL:
			target = sim.fog.next_scout_cell(sim, player_id, _base_cell(sim, p), true)
		if target != Pathing.NO_CELL:
			cmds.append(Command.make(Command.Type.ATTACK_MOVE, player_id, idle, target))


## With no tankers left, nothing pays for the queued tanks: cancel them
## (refunding what was paid) and build a tanker instead.
func _rescue_economy(p: PlayerState, cmds: Array[Command]) -> bool:
	var q := p.queue(EntityDef.Category.VEHICLE)
	if p.owned.get("war_factory", 0) == 0 or q.has("tanker"):
		return false
	for id: String in q:
		var cancel := Command.make(Command.Type.CANCEL, player_id)
		cancel.def_id = id
		cmds.append(cancel)
	cmds.append(_queue("tanker"))
	return true


func _train_jet(sim: Sim, p: PlayerState, cmds: Array[Command]) -> void:
	if AiHelis.needs_heli(sim, player_id, p):
		return
	var queued := SimEconomy.queued_for(p.queue(EntityDef.Category.AIRCRAFT), "airfield")
	if p.owned.get("airfield", 0) == 0 or SimAir.free_docks(sim, player_id, queued) <= 0:
		return
	for def in Rules.buildable_for(p.faction, "airfield"):
		if def.is_jet():
			cmds.append(_queue(def.id))
			return


## Ready jets strike the enemy's power, then its economy, then anything.
func _command_jets(sim: Sim, cmds: Array[Command]) -> void:
	if sim.tuning.ai_aggression <= 0:
		return
	var ready: Array[int] = []
	for u in sim.units_of(player_id):
		if u.def.is_jet() and u.air_state == Entity.AirState.DOCKED and u.ammo >= u.def.max_ammo:
			ready.append(u.id)
	if ready.is_empty():
		return
	var target := _strike_target(sim)
	if target != null:
		var cmd := Command.make(Command.Type.ATTACK, player_id, ready)
		cmd.target_id = target.id
		cmds.append(cmd)


func _strike_target(sim: Sim) -> Entity:
	var best: Entity = null
	var best_rank := 99
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or not e.is_building()
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_known(player_id, e, sim)
		):
			continue
		var rank := STRIKE_PRIORITY.find(e.def.id)
		rank = STRIKE_PRIORITY.size() if rank < 0 else rank
		if rank < best_rank:
			best = e
			best_rank = rank
	return best


func _threat_near_base(sim: Sim, p: PlayerState) -> Vector2i:
	var base := _base_cell(sim, p)
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or e.is_building()
			or e.def.is_jet()
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_visible(player_id, e, sim)
		):
			continue
		if Fx.dist_sq(e.center_cell(), base) <= DEFEND_RADIUS * DEFEND_RADIUS:
			return e.center_cell()
	return Pathing.NO_CELL


func _enemy_target(sim: Sim) -> Vector2i:
	var known := sim.fog.known_for(player_id)
	var best := Pathing.NO_CELL
	for entry: Dictionary in known.values():
		var cell: Vector2i = entry["cell"]
		if str(entry.get("def", "")) == "construction_yard":
			return cell
		if best == Pathing.NO_CELL:
			best = cell
	if best != Pathing.NO_CELL:
		return best
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_visible(player_id, e, sim)
		):
			continue
		if e.def.deploys_to != "":
			return e.center_cell()
		if best == Pathing.NO_CELL:
			best = e.center_cell()
	return best


func _base_cell(sim: Sim, p: PlayerState) -> Vector2i:
	for b in sim.buildings_of(player_id):
		if b.def.id == "construction_yard":
			return b.center_cell()
	return p.start_cell


## A free spot near the base, leaving a one-cell lane around every building.
func find_spot(sim: Sim, def: EntityDef) -> Vector2i:
	return AiPlanner.find_spot(sim, player_id, def, _base_cell(sim, sim.players[player_id]))


func _has_lane(sim: Sim, def: EntityDef, cell: Vector2i) -> bool:
	var area := Rect2i(cell, def.footprint).grow(1)
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			var c := Vector2i(x, y)
			if sim.pathing.building_at.has(c) or sim.map.oil_at(c) > 0:
				return false
	return true


func _queue(def_id: String) -> Command:
	var cmd := Command.make(Command.Type.QUEUE, player_id)
	cmd.def_id = def_id
	return cmd
