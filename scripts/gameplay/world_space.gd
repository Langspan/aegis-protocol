## Converts between sim positions (integer milli-cells) and the 3D world.
class_name WorldSpace
extends RefCounted

const CELL_SIZE := 2.0
const PLAYER_COLORS: Array[Color] = [Color(0.2, 0.55, 1.0), Color(0.95, 0.3, 0.2)]
const NEUTRAL_COLOR := Color(0.86, 0.78, 0.42)


static func to_world(pos: Vector2i, height := 0.0) -> Vector3:
	var scale := CELL_SIZE / Fx.ONE
	return Vector3(pos.x * scale, height, pos.y * scale)


static func lerp_world(from: Vector2i, to: Vector2i, alpha: float) -> Vector3:
	return to_world(from).lerp(to_world(to), alpha)


static func to_sim(world: Vector3) -> Vector2i:
	return Vector2i(roundi(world.x / CELL_SIZE * Fx.ONE), roundi(world.z / CELL_SIZE * Fx.ONE))


static func to_cell(world: Vector3) -> Vector2i:
	return Vector2i(floori(world.x / CELL_SIZE), floori(world.z / CELL_SIZE))


static func cell_center(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL_SIZE, 0.0, (cell.y + 0.5) * CELL_SIZE)


static func yaw_for(facing: Vector2i) -> float:
	return atan2(-float(facing.x), -float(facing.y))


static func player_color(player: int) -> Color:
	if player < 0:
		return NEUTRAL_COLOR
	return PLAYER_COLORS[player % PLAYER_COLORS.size()]
