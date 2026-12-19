## Builds small matches for tests.
class_name SimHelpers
extends RefCounted


static func new_match(map_seed: int = 7, ai_flags: Array[bool] = [false, true]) -> Sim:
	var sim := Sim.new()
	sim.setup(map_seed, ["accord", "bastion"], ai_flags)
	return sim


static func run(sim: Sim, ticks: int) -> void:
	for i in ticks:
		sim.step()


static func issue(sim: Sim, cmd: Command) -> void:
	sim.issue(cmd)
	sim.step()


static func first_unit(sim: Sim, player: int, def_id: String) -> Entity:
	for u in sim.units_of(player):
		if u.def.id == def_id:
			return u
	return null


static func first_building(sim: Sim, player: int, def_id: String) -> Entity:
	for b in sim.buildings_of(player):
		if b.def.id == def_id:
			return b
	return null


static func deploy_mcv(sim: Sim, player: int) -> Entity:
	var mcv := first_unit(sim, player, "mcv")
	issue(sim, Command.make(Command.Type.DEPLOY, player, [mcv.id]))
	return first_building(sim, player, "construction_yard")


## Queues and places a structure next to the player's base, cheating on time.
static func build(sim: Sim, player: int, def_id: String) -> Entity:
	var cmd := Command.make(Command.Type.QUEUE, player)
	cmd.def_id = def_id
	issue(sim, cmd)
	var guard := 0
	while sim.players[player].ready_structure != def_id and guard < 5000:
		sim.step()
		guard += 1
	var ai := AiController.new(player)
	var place := Command.make(
		Command.Type.PLACE, player, [], ai.find_spot(sim, Rules.get_def(def_id))
	)
	place.def_id = def_id
	issue(sim, place)
	return first_building(sim, player, def_id)
