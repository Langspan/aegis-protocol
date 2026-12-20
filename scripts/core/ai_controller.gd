## A simple skirmish opponent. It only acts by returning Commands, exactly
## like a human player, so it can never cheat on the rules and it runs
## identically on every machine in a future lockstep match.
class_name AiController
extends RefCounted

const STRIKE_PRIORITY: Array[String] = [
	"power_plant", "refinery", "radar", "war_factory", "construction_yard"
]
const DEFEND_RADIUS := 14
const MAX_HARVESTERS := 4
const MIN_RING := 3
const MAX_RING := 14

var player_id: int = 0
var personality: String = AiPersonality.BOOM
var attacking: bool = false
var last_wave_tick: int = -999999


func _init(id: int, style: String = "") -> void:
	player_id = id
	personality = AiPersonality.normalize(style) if style != "" else AiPersonality.BOOM


func think(sim: Sim) -> Array[Command]:
	var cmds: Array[Command] = []
	var p := sim.players[player_id]
	var home := _base_cell(sim, p)
	_deploy_mcv(sim, p, cmds)
	AiExpansion.command_mcv(sim, player_id, p, home, cmds)
	_build_structures(sim, p, cmds)
	_train_units(sim, p, cmds)
	AiHelis.command(sim, player_id, home, cmds)
	_command_army(sim, p, cmds)
	AiPlanner.command_scouts(sim, player_id, home, cmds, personality)
	_command_jets(sim, cmds)
	AiSpecials.command(sim, player_id, _strike_target(sim), cmds)
	AiStrikes.command(sim, player_id, _strike_target(sim), home, cmds)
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
	var exp_or_air := AiExpansion.next_priority_structure(
		sim, player_id, p, _base_cell(sim, p), personality
	)
	if exp_or_air != "":
		return exp_or_air
	var seen := {}
	for id: String in AiPersonality.build_order(personality):
		var resolved := Rules.resolve_def_id(p.faction, id)
		seen[resolved] = seen.get(resolved, 0) + 1
		if (
			p.owned.get(resolved, 0) < seen[resolved]
			and p.meets_requirements(Rules.get_def(resolved))
		):
			return resolved
	return AiStrikes.next_structure(sim, player_id, p)


func _reactive_defense(sim: Sim, p: PlayerState) -> String:
	if p.owned.get("airfield", 0) == 0:
		return ""
	var sam_id := Rules.resolve_def_id(p.faction, "sam_site")
	if (
		_enemy_has_air(sim)
		and p.owned.get(sam_id, 0) < 1
		and p.meets_requirements(Rules.get_def(sam_id))
	):
		return sam_id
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
	var has_factory: bool = int(p.owned.get("war_factory", 0)) > 0
	var reserve := AiPersonality.infantry_reserve(personality, has_factory)
	var inf_cap := AiPersonality.infantry_queue_cap(personality)
	if p.queue(EntityDef.Category.INFANTRY).size() < inf_cap and p.credits > reserve + 100:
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
	if p.queue(EntityDef.Category.VEHICLE).size() >= 2 or not has_factory:
		return
	var refineries: int = p.owned.get("refinery", 0)
	if harvesters < AiPersonality.target_harvesters(personality, refineries):
		cmds.append(_queue("tanker"))
		return
	if AiExpansion.wants_expansion_mcv(sim, player_id, p, _base_cell(sim, p), personality):
		cmds.append(_queue("mcv"))
		return
	var veh_reserve := AiPersonality.vehicle_reserve(personality, p)
	if veh_reserve > 0 and p.credits < veh_reserve:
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
	var arty_cap := AiPersonality.max_artillery(personality)
	for def in Rules.buildable_for(p.faction, "war_factory"):
		if not def.has_weapon() or def.is_kamikaze or not p.meets_requirements(def):
			continue
		if def.min_range > 0:
			if has_radar and arty_count < arty_cap:
				artillery.append(def.id)
		else:
			options.append(def.id)
	if options.is_empty():
		return "tanker"
	options.sort()
	artillery.sort()
	var scout_id := Rules.resolve_def_id(p.faction, "scout_car")
	if (
		sim.tick > 0
		and sim.fog.known_for(player_id).is_empty()
		and options.has(scout_id)
		and AiPlanner.count_vehicle(sim, player_id, p, scout_id) == 0
		and sim.rng.randi_range(0, 1) == 0
	):
		return scout_id
	return AiPersonality.pick_vehicle(
		sim, personality, p.faction, options, artillery, _enemy_has_air(sim)
	)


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
	if not AiDifficulty.can_attack(sim):
		attacking = false
		SimCover.nudge_idle_infantry(sim, player_id, idle, base, cmds)
		return
	var aggression := sim.tuning.ai_aggression
	var wave := AiPersonality.wave_size(personality, aggression)
	# WHY: keep late-game Turtle and Tech AIs pushing decisively so long matches never stalemate.
	if sim.tick >= 7200:
		wave = mini(wave, 8)
	var stalled := army.size() > 0 and AiPlanner.is_stalled(sim, player_id, p)
	var wave_cd := AiDifficulty.wave_cooldown_ticks(sim)
	var cd_ready := sim.tick - last_wave_tick >= wave_cd
	if aggression > 0 and cd_ready and (army.size() >= wave or stalled):
		attacking = true
	elif army.size() <= Fx.div(wave, 3) and not stalled:
		attacking = false
	if attacking and not idle.is_empty():
		var send := AiDifficulty.select_wave(sim, idle)
		if send.is_empty():
			return
		if wave_cd > 0:
			last_wave_tick = sim.tick
			attacking = false
		var target := _enemy_target(sim)
		if target != Pathing.NO_CELL:
			cmds.append(Command.make(Command.Type.ATTACK_MOVE, player_id, send, target))
		else:
			# WHY: fan out across unseen sectors when hunting hidden expansion yards in fog.
			var squads: Array = [[], [], []]
			for i: int in send.size():
				(squads[i % 3] as Array).append(send[i])
			for s_idx: int in squads.size():
				var group: Array[int] = []
				group.assign(squads[s_idx])
				if group.is_empty():
					continue
				var spot := sim.fog.next_scout_cell(sim, player_id, base, true, s_idx)
				if spot != Pathing.NO_CELL:
					cmds.append(Command.make(Command.Type.ATTACK_MOVE, player_id, group, spot))
	elif not attacking and not idle.is_empty():
		SimCover.nudge_idle_infantry(sim, player_id, idle, base, cmds)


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
	var jet_id := AiPersonality.pick_jet(sim, p)
	if jet_id != "":
		cmds.append(_queue(jet_id))


## Ready jets strike the enemy's power, then its economy, then anything.
func _command_jets(sim: Sim, cmds: Array[Command]) -> void:
	if not AiDifficulty.can_air_strike(sim):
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
	var anchors := AiExpansion.defense_anchors(sim, player_id, _base_cell(sim, p))
	var r2 := DEFEND_RADIUS * DEFEND_RADIUS
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or e.is_building()
			or e.def.is_jet()
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_visible(player_id, e, sim)
		):
			continue
		var ec := e.center_cell()
		for anchor: Vector2i in anchors:
			if Fx.dist_sq(ec, anchor) <= r2:
				return ec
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


func _queue(def_id: String) -> Command:
	var cmd := Command.make(Command.Type.QUEUE, player_id)
	cmd.def_id = def_id
	return cmd
