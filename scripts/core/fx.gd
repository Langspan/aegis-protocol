## Integer math for the simulation. The sim never uses floats, so every
## machine computes the exact same result (needed for lockstep multiplayer).
## Positions are in milli-cells: one map cell is ONE units wide.
class_name Fx
extends RefCounted

const ONE := 1000


static func isqrt(n: int) -> int:
	if n <= 0:
		return 0
	var x := n
	var y := (x + 1) >> 1
	while y < x:
		x = y
		y = (x + div(n, x)) >> 1
	return x


## Integer division rounding toward zero, without the integer-division warning.
static func div(a: int, b: int) -> int:
	@warning_ignore("integer_division")
	return a / b


static func dist_sq(a: Vector2i, b: Vector2i) -> int:
	var dx := a.x - b.x
	var dy := a.y - b.y
	return dx * dx + dy * dy


static func dist(a: Vector2i, b: Vector2i) -> int:
	return isqrt(dist_sq(a, b))


static func cell_center(cell: Vector2i) -> Vector2i:
	return Vector2i(cell.x * ONE + div(ONE, 2), cell.y * ONE + div(ONE, 2))


static func to_cell(pos: Vector2i) -> Vector2i:
	return Vector2i(div(pos.x - posmod(pos.x, ONE), ONE), div(pos.y - posmod(pos.y, ONE), ONE))


## Moves from `from` toward `to` by at most `step`. Returns the new position.
static func step_toward(from: Vector2i, to: Vector2i, step: int) -> Vector2i:
	var d := dist(from, to)
	if d <= step or d == 0:
		return to
	return Vector2i(
		from.x + div((to.x - from.x) * step, d), from.y + div((to.y - from.y) * step, d)
	)
