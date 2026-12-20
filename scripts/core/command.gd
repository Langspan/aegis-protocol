## One player order. Everything a player (human or AI) does goes through
## Commands, so a future lockstep server only has to share this list.
class_name Command
extends RefCounted

enum Type {
	MOVE,
	ATTACK,
	ATTACK_MOVE,
	STOP,
	DEPLOY,
	HARVEST,
	QUEUE,
	CANCEL,
	PLACE,
	SET_RALLY,
	BOARD,
	UNLOAD,
	SELL,
	REPAIR,
	STRIKE,
	HOT_DROP,
}

var type: Type = Type.MOVE
var player: int = 0
var tick: int = 0
var unit_ids: Array[int] = []
var target_id: int = -1
var cell := Vector2i.ZERO
var def_id: String = ""


static func make(
	command_type: Type, player_id: int, ids: Array[int] = [], target_cell := Vector2i.ZERO
) -> Command:
	var cmd := Command.new()
	cmd.type = command_type
	cmd.player = player_id
	cmd.unit_ids = ids.duplicate()
	cmd.cell = target_cell
	return cmd


func to_dict() -> Dictionary:
	return {
		"type": int(type),
		"player": player,
		"tick": tick,
		"units": unit_ids,
		"target": target_id,
		"cell": [cell.x, cell.y],
		"def": def_id,
	}


static func from_dict(d: Dictionary) -> Command:
	var cmd := Command.new()
	cmd.type = clampi(int(d.get("type", 0)), 0, Type.size() - 1) as Type
	cmd.player = int(d.get("player", 0))
	cmd.tick = int(d.get("tick", 0))
	for id: Variant in d.get("units", []):
		cmd.unit_ids.append(int(id))
	cmd.target_id = int(d.get("target", -1))
	var c: Array = d.get("cell", [0, 0])
	cmd.cell = Vector2i(int(c[0]), int(c[1]))
	cmd.def_id = str(d.get("def", ""))
	return cmd
