## AI building, training, deployment and targeting for support powers,
## Tier-4 superweapons, Geran-2 swarms and Krasukha EW trucks.
class_name AiStrikes
extends RefCounted

const SUPER_TARGETS: Array[String] = [
	"strategic_us",
	"strategic_ru",
	"strategic_ir",
	"construction_yard",
	"war_factory",
	"refinery",
	"airfield",
	"power_plant",
]


## Picks Tier-4 strategic structures or anti-drone point defense for the AI.
static func next_structure(sim: Sim, player_id: int, p: PlayerState, style: String = "") -> String:
	var base := Rules.base_faction_of(p.faction)
	var super_id := (
		"strategic_us" if base == "usa" else ("strategic_ir" if base == "iran" else "strategic_ru")
	)
	var resolved := style if style != "" else p.ai_personality
	var tech_focus := AiPersonality.normalize(resolved) == AiPersonality.TECH
	var econ_ok := (
		int(p.owned.get("refinery", 0)) >= 2 or p.credits >= (1600 if tech_focus else 2800)
	)
	if (
		int(p.owned.get("tech_center", 0)) > 0
		and int(p.owned.get("airfield", 0)) > 0
		and int(p.owned.get(super_id, 0)) == 0
		and econ_ok
		and p.meets_requirements(Rules.get_def(super_id))
	):
		return super_id
	if (
		_enemy_has_drones_or_super(sim, player_id)
		and int(p.owned.get("point_defense", 0)) < 1
		and int(p.owned.get("airfield", 0)) > 0
		and p.meets_requirements(Rules.get_def("point_defense"))
	):
		return "point_defense"
	return ""


static func pick_vehicle(sim: Sim, player_id: int, p: PlayerState) -> String:
	var base := Rules.base_faction_of(p.faction)
	var extra := _pick_extra_special(sim, player_id, p, base)
	if extra != "":
		return extra
	if base == "iran":
		var want_sh := (
			int(p.owned.get("radar", 0)) > 0
			and _count_def(sim, player_id, p, "shahed136") < 6
			and sim.rng.randi_range(0, 3) == 0
		)
		return "shahed136" if want_sh else ""
	if base != "russia":
		return ""
	if (
		int(p.owned.get("tech_center", 0)) > 0
		and _count_def(sim, player_id, p, "ew_truck") == 0
		and p.credits >= 1200
		and _wants_ew(sim, player_id)
		and sim.rng.randi_range(0, 3) == 0
	):
		return Rules.resolve_def_id(p.faction, "ew_truck")
	if (
		int(p.owned.get("radar", 0)) > 0
		and _count_def(sim, player_id, p, "geran") < 5
		and sim.rng.randi_range(0, 4) == 0
	):
		return "geran"
	return ""


static func command(
	sim: Sim, player_id: int, strike_target: Entity, base_cell: Vector2i, cmds: Array[Command]
) -> void:
	if sim.tuning.ai_aggression <= 0:
		return
	if AiDifficulty.can_use_strikes(sim):
		_fire_powers(sim, player_id, cmds)
	if AiDifficulty.can_air_strike(sim):
		_command_gerans(sim, player_id, strike_target, base_cell, cmds)
	_command_ew(sim, player_id, base_cell, cmds)


static func _fire_powers(sim: Sim, player_id: int, cmds: Array[Command]) -> void:
	var p := sim.players[player_id]
	for pid: String in RulesStrikes.powers_for(p.faction):
		if not SimStrikes.is_ready(sim, player_id, pid):
			continue
		var target := _strike_cell(sim, player_id)
		if target == Pathing.NO_CELL:
			continue
		var cmd := Command.make(Command.Type.STRIKE, player_id, [], target)
		cmd.def_id = pid
		cmds.append(cmd)


static func _command_gerans(
	sim: Sim, player_id: int, strike_target: Entity, base_cell: Vector2i, cmds: Array[Command]
) -> void:
	if strike_target == null:
		_scout_gerans(sim, player_id, base_cell, cmds)
		return
	var idle: Array[int] = []
	for u: Entity in sim.units_of(player_id):
		if u.def.is_kamikaze and u.order == Entity.Order.IDLE and not SimEw.is_jammed(u):
			idle.append(u.id)
	if idle.is_empty():
		return
	var cmd := Command.make(Command.Type.ATTACK, player_id, idle)
	cmd.target_id = strike_target.id
	cmds.append(cmd)


static func _scout_gerans(
	sim: Sim, player_id: int, base_cell: Vector2i, cmds: Array[Command]
) -> void:
	var scouts: Array[int] = []
	for u: Entity in sim.units_of(player_id):
		if u.def.is_kamikaze and u.order == Entity.Order.IDLE and not SimEw.is_jammed(u):
			scouts.append(u.id)
	if scouts.is_empty():
		return
	var recon := sim.fog.next_scout_cell(sim, player_id, base_cell, true)
	if recon != Pathing.NO_CELL:
		cmds.append(Command.make(Command.Type.ATTACK_MOVE, player_id, scouts, recon))


static func _command_ew(
	sim: Sim, player_id: int, base_cell: Vector2i, cmds: Array[Command]
) -> void:
	var center := Vector2i(Fx.div(sim.map.width, 2), Fx.div(sim.map.height, 2))
	var toward := center - base_cell
	var post := base_cell + Vector2i(signi(toward.x) * 8, signi(toward.y) * 8)
	post = post.clamp(Vector2i(2, 2), Vector2i(sim.map.width - 3, sim.map.height - 3))
	for u: Entity in sim.units_of(player_id):
		if u.def.ew_radius <= 0:
			continue
		if u.deployed:
			continue
		if Fx.dist_sq(u.center_cell(), post) <= 9:
			cmds.append(Command.make(Command.Type.DEPLOY, player_id, [u.id]))
		elif u.order == Entity.Order.IDLE:
			cmds.append(Command.make(Command.Type.MOVE, player_id, [u.id], post))


static func _strike_cell(sim: Sim, player_id: int) -> Vector2i:
	var best_cell := Pathing.NO_CELL
	var best_rank := 99
	for entry: Dictionary in sim.fog.known_for(player_id).values():
		var did := str(entry.get("def", ""))
		var rank := SUPER_TARGETS.find(did)
		rank = SUPER_TARGETS.size() if rank < 0 else rank
		if rank < best_rank:
			var c: Vector2i = entry["cell"]
			var def := Rules.get_def(did)
			var half := (
				Vector2i(Fx.div(def.footprint.x, 2), Fx.div(def.footprint.y, 2))
				if def != null
				else Vector2i.ZERO
			)
			best_cell = c + half
			best_rank = rank
	if best_cell != Pathing.NO_CELL:
		return best_cell
	for e: Entity in sim.entities.values():
		if (
			not e.dead
			and not e.def.is_air()
			and sim.are_enemies(player_id, e.owner)
			and sim.fog.is_entity_visible(player_id, e, sim)
		):
			return e.center_cell()
	return Pathing.NO_CELL


static func _count_def(sim: Sim, player_id: int, p: PlayerState, def_id: String) -> int:
	var total := 0
	for u: Entity in sim.units_of(player_id):
		if u.def.id == def_id:
			total += 1
	for qid: String in p.queue(EntityDef.Category.VEHICLE):
		if qid == def_id:
			total += maxi(Rules.get_def(def_id).batch_size, 1)
	return total


static func _wants_ew(sim: Sim, player_id: int) -> bool:
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_known(player_id, e, sim)
		):
			continue
		if e.def.is_drone() or e.def.gives_radar:
			return true
	return false


static func _enemy_has_drones_or_super(sim: Sim, player_id: int) -> bool:
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_known(player_id, e, sim)
		):
			continue
		if e.def.is_drone() or e.def.id == "strategic_us":
			return true
	return false


static func _pick_extra_special(sim: Sim, player_id: int, p: PlayerState, base: String) -> String:
	if int(p.owned.get("tech_center", 0)) == 0:
		return ""
	if base == "usa":
		if _count_def(sim, player_id, p, "switchblade600") < 4 and sim.rng.randi_range(0, 4) == 0:
			return "switchblade600"
	elif base == "iran":
		if _count_def(sim, player_id, p, "arash2") < 3 and sim.rng.randi_range(0, 4) == 0:
			return "arash2"
	elif base == "russia":
		if _count_def(sim, player_id, p, "lancet3") < 4 and sim.rng.randi_range(0, 4) == 0:
			return "lancet3"
	return ""
