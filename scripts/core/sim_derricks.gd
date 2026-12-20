## Neutral capturable oil derricks: mirrored map spawning, steady passive income, and AI capture.
class_name SimDerricks
extends RefCounted

const NEUTRAL := -1
const INCOME_AMOUNT := 30
const INCOME_TICKS := 30


## Spawns mirrored neutral oil derricks placed by MapData.
static func spawn_map_derricks(sim: Sim) -> void:
	for cell: Vector2i in sim.map.derricks:
		sim.spawn_building("oil_derrick", NEUTRAL, cell)


## Grants steady passive credits to players who own captured oil derricks.
static func step_income(sim: Sim) -> void:
	if sim.tick <= 0:
		return
	for e: Entity in sim.entities.values():
		if e.dead or not e.is_building() or e.owner < 0 or e.owner >= sim.players.size():
			continue
		if e.def.income_amount <= 0 or e.def.income_ticks <= 0:
			continue
		if sim.tick % e.def.income_ticks != 0:
			continue
		var p := sim.players[e.owner]
		if not p.defeated:
			p.credits += e.def.income_amount


## True when the AI should train an engineer to capture an unowned oil derrick.
static func ai_wants_engineer(sim: Sim, p: PlayerState, pid: int) -> bool:
	if p.owned.get("barracks", 0) == 0 or p.owned.get("refinery", 0) == 0:
		return false
	if p.credits < 500 or _count_engineers(sim, p, pid) > 0:
		return false
	return _best_derrick(sim, pid, p.start_cell) != null


## Sends idle AI engineers to capture the nearest neutral or enemy oil derrick.
static func ai_command_engineers(sim: Sim, pid: int, cmds: Array[Command]) -> void:
	for u: Entity in sim.units_of(pid):
		if not u.def.is_engineer or u.order != Entity.Order.IDLE:
			continue
		var target := _best_derrick(sim, pid, u.center_cell())
		if target == null:
			continue
		var cmd := Command.make(Command.Type.ATTACK, pid, [u.id])
		cmd.target_id = target.id
		cmds.append(cmd)


static func _count_engineers(sim: Sim, p: PlayerState, pid: int) -> int:
	var count := 0
	for u: Entity in sim.units_of(pid):
		if u.def.is_engineer:
			count += 1
	for id: String in p.queue(EntityDef.Category.INFANTRY):
		if id == "engineer":
			count += 1
	return count


static func _best_derrick(sim: Sim, pid: int, from_cell: Vector2i) -> Entity:
	var best: Entity = null
	var best_score := 0
	for e: Entity in sim.entities.values():
		if e.dead or e.def.id != "oil_derrick" or e.owner == pid:
			continue
		# WHY: taking a player's derrick is an attack; Easy/Normal hold it back like other attacks.
		if e.owner != NEUTRAL and not AiDifficulty.can_attack(sim):
			continue
		var dist_sq := Fx.dist_sq(from_cell, e.center_cell())
		# WHY: strongly prefer uncontested neutral derricks over enemy-held ones.
		var score := dist_sq + (0 if e.owner == NEUTRAL else 4000)
		if best == null or score < best_score:
			best = e
			best_score = score
	return best
