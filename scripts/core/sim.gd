## The whole match as plain data, advanced in fixed ticks. Deterministic:
## the same seed and the same Commands always give the same game. Views read
## it; players and AIs only change it through issue(Command).
class_name Sim
extends RefCounted

const AI_THINK_INTERVAL := 15

var tick: int = 0
var map: MapData
var tuning := SimTuning.new()
var pathing := Pathing.new()
var fog := SimFog.new()
var rng := RandomNumberGenerator.new()
var players: Array[PlayerState] = []
var entities: Dictionary[int, Entity] = {}
var ais: Dictionary[int, AiController] = {}
## Things that happened this tick, for the view (shots, deaths, ...).
var events: Array[Dictionary] = []
## Active incoming support-power and ballistic missiles (plain deterministic data).
var strikes: Array[Dictionary] = []
## Active transport helicopter hot-drop missions and defensive countermeasure cooldown ticks.
var transport_drops: Dictionary[int, Dictionary] = {}
var countermeasure_ticks: Dictionary[int, int] = {}
var winner: int = -1
var _pending: Array[Command] = []
var _next_id: int = 1
var _next_strike_id: int = 1


func setup(
	map_seed: int,
	factions: Array[String],
	ai_flags: Array[bool],
	map_id: String = MapData.MAP_RANDOM
) -> void:
	rng.seed = map_seed
	map = MapData.load_map(map_id, map_seed)
	pathing.setup(map)
	SimDerricks.spawn_map_derricks(self)
	for i in factions.size():
		var p := PlayerState.new()
		p.id = i
		p.team = i
		p.faction = factions[i]
		p.is_ai = ai_flags[i]
		p.credits = (
			tuning.player_starting_credits[i]
			if i < tuning.player_starting_credits.size() and tuning.player_starting_credits[i] > 0
			else tuning.starting_credits
		)
		if i < tuning.player_allowed_defs.size():
			for did_v: Variant in tuning.player_allowed_defs[i]:
				p.allowed_defs[str(did_v)] = true
		p.start_cell = map.starts[i]
		players.append(p)
		if p.is_ai:
			var style := _pick_ai_personality(map_seed, i, ai_flags)
			p.ai_personality = style
			ais[i] = AiController.new(i, style)
		spawn_unit("mcv", i, p.start_cell)
		var start_inf := Rules.resolve_def_id(p.faction, "rifleman")
		for n in tuning.starting_units:
			spawn_unit(start_inf, i, p.start_cell + Vector2i(2 + n, 2))
	fog.setup(map, players.size())
	fog.refresh(self)
	SimEconomy.refresh_owned(self)


func _pick_ai_personality(map_seed: int, player_id: int, ai_flags: Array[bool]) -> String:
	if player_id < tuning.ai_personalities.size():
		var explicit := tuning.ai_personalities[player_id]
		if AiPersonality.ALL.has(explicit):
			return explicit
	var all_ai := true
	for flag: bool in ai_flags:
		if not flag:
			all_ai = false
			break
	if AiPersonality.ALL.has(tuning.ai_personality) and (not all_ai or player_id == 1):
		return tuning.ai_personality
	return AiPersonality.from_seed(map_seed, player_id)


func issue(cmd: Command) -> void:
	cmd.tick = maxi(cmd.tick, tick)
	_pending.append(cmd)


func step() -> void:
	events.clear()
	for e: Entity in entities.values():
		e.prev_pos = e.pos
	_apply_commands()
	fog.step(self)
	var ai_interval := AiDifficulty.think_interval(AiDifficulty.effective(tuning))
	if tick % ai_interval == 0:
		for pid in ais:
			if not players[pid].defeated:
				for cmd in ais[pid].think(self):
					issue(cmd)
	SimEconomy.step(self)
	SimHarvest.step(self)
	SimAir.step(self)
	SimHeli.step(self)
	SimTransport.step(self)
	SimSupport.step(self)
	SimEw.step(self)
	SimCombat.step(self)
	SimStrikes.step(self)
	SimMovement.step(self)
	SimVeterancy.step(self)
	_remove_dead()
	SimEconomy.refresh_owned(self)
	_check_victory()
	tick += 1


func get_entity(id: int) -> Entity:
	var e: Entity = entities.get(id)
	return null if e == null or e.dead else e


func are_enemies(a: int, b: int) -> bool:
	if a < 0 or b < 0 or a >= players.size() or b >= players.size():
		return false
	return players[a].team != players[b].team


func buildings_of(player: int) -> Array[Entity]:
	var out: Array[Entity] = []
	for e: Entity in entities.values():
		if e.owner == player and e.is_building() and not e.dead:
			out.append(e)
	return out


func units_of(player: int) -> Array[Entity]:
	var out: Array[Entity] = []
	for e: Entity in entities.values():
		if e.owner == player and not e.is_building() and not e.dead:
			out.append(e)
	return out


func spawn_unit(def_id: String, owner: int, cell: Vector2i) -> Entity:
	var e := _new_entity(def_id, owner)
	var free := cell if e.def.is_air() else pathing.nearest_walkable(cell)
	e.pos = Fx.cell_center(cell if free == Pathing.NO_CELL else free)
	e.prev_pos = e.pos
	e.facing = Vector2i(0, -1) if owner == 0 else Vector2i(0, 1)
	if e.def.is_harvester:
		e.order = Entity.Order.HARVEST
	if e.def.is_heli():
		e.ammo = e.def.max_ammo
		e.air_state = Entity.AirState.OUTBOUND
	fog.reveal_entity(self, e)
	return e


func spawn_building(def_id: String, owner: int, cell: Vector2i) -> Entity:
	var e := _new_entity(def_id, owner)
	e.cell = cell
	e.pos = Vector2i(cell.x * Fx.ONE, cell.y * Fx.ONE) + e.def.footprint * Fx.div(Fx.ONE, 2)
	e.prev_pos = e.pos
	pathing.add_building(e)
	SimMovement.push_out_of(self, e)
	events.append({"type": "built", "id": e.id, "player": owner})
	fog.reveal_entity(self, e)
	if def_id == "strategic_us" or def_id == "strategic_ru" or def_id == "strategic_ir":
		var det := {
			"type": "superweapon_detected",
			"id": e.id,
			"player": owner,
			"def": def_id,
			"pos": e.pos,
		}
		events.append(det)
	return e


func next_strike_id() -> int:
	var id := _next_strike_id
	_next_strike_id += 1
	return id


func damage(target: Entity, amount: int, attacker: Entity = null) -> void:
	target.hp -= amount
	if target.hp > 0 and not target.dead:
		SimTransport.on_damaged(self, target)
	if target.hp <= 0 and not target.dead:
		target.dead = true
		(
			events
			. append(
				{
					"type": "destroyed",
					"id": target.id,
					"owner": target.owner,
					"attacker": attacker.id if attacker != null else -1,
					"pos": target.pos,
					"def": target.def.id,
				}
			)
		)
		SimVeterancy.award_kill(self, attacker, target)
		SimSupport.kill_passengers(self, target)


## A number that changes if anything in the match differs. Lockstep peers
## compare these to detect desyncs.
func state_hash() -> int:
	var parts: Array = [
		tick, map.map_id, map.total_oil(), fog.state_hash(), SimTransport.state_hash(self)
	]
	for p in players:
		var p_row := [
			p.credits,
			p.defeated,
			p.front(0),
			p.progress.get(0, 0),
			p.blackout_ticks,
			p.allowed_defs.size(),
			p.superweapons_used,
		]
		parts.append_array(p_row)
		for pid: String in RulesStrikes.powers_for(p.faction):
			parts.append(int(p.power_cooldowns.get(pid, -1)))
	for s: Dictionary in strikes:
		var sp: Vector2i = s["pos"]
		parts.append_array([int(s["id"]), sp.x, sp.y, int(s["elapsed"])])
	for id: int in entities:
		var e: Entity = entities[id]
		parts.append_array(
			[id, e.owner, e.hp, e.pos.x, e.pos.y, e.order, e.cargo, e.ammo, e.demolition_ticks]
		)
		var extra := [
			e.repairing,
			e.passengers.size(),
			e.suppression,
			e.deployed,
			e.jammed_ticks,
			e.strike_line.size(),
			e.xp,
			e.vet_rank,
		]
		parts.append_array(extra)
		for ws: WeaponState in e.weapon_states:
			parts.append_array([ws.target_id, ws.cooldown, ws.burst_left, ws.aim_left])
		for p: Entity in e.passengers:
			parts.append_array([p.id, p.hp])
	return hash(parts)


func _new_entity(def_id: String, owner: int) -> Entity:
	var e := Entity.new()
	e.id = _next_id
	_next_id += 1
	e.def = Rules.get_def(def_id)
	assert(e.def != null, "unknown def " + def_id)
	e.owner = owner
	e.hp = e.def.max_hp
	e.init_weapons()
	entities[e.id] = e
	return e


func _apply_commands() -> void:
	var later: Array[Command] = []
	for cmd in _pending:
		if cmd.tick > tick:
			later.append(cmd)
		elif cmd.player >= 0 and cmd.player < players.size() and not players[cmd.player].defeated:
			SimOrders.apply(self, cmd)
	_pending = later


func _remove_dead() -> void:
	for id: int in entities.keys():
		var e: Entity = entities[id]
		if e.dead:
			SimSupport.kill_passengers(self, e)
			if e.is_building():
				pathing.remove_building(e)
			entities.erase(id)


func _check_victory() -> void:
	if winner >= 0:
		return
	for p in players:
		if p.defeated:
			continue
		var has_mcv := false
		for u in units_of(p.id):
			has_mcv = has_mcv or u.def.deploys_to != ""
		if p.owned.get("construction_yard", 0) == 0 and not has_mcv:
			p.defeated = true
			events.append({"type": "defeated", "player": p.id})
	var alive_teams := {}
	for p in players:
		if not p.defeated:
			alive_teams[p.team] = p.id
	if alive_teams.size() == 1:
		winner = alive_teams.values()[0]
		events.append({"type": "victory", "player": winner})
