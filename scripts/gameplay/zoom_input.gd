## Turns mouse-wheel clicks and trackpad gestures into camera zoom steps.
## WHY: a Mac trackpad sends pinch (magnify) and two-finger scroll (pan) gestures, never
## mouse-wheel buttons, so wheel-only zoom did nothing on a laptop (playtest 2026-12-19).
class_name ZoomInput
extends RefCounted


## Multiplier for the zoom distance (< 1 zooms in, > 1 zooms out); 1.0 for any other event.
static func step(event: InputEvent, wheel_step: float) -> float:
	var button := event as InputEventMouseButton
	if button != null and button.pressed:
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			return 1.0 / wheel_step
		if button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			return wheel_step
	var pinch := event as InputEventMagnifyGesture
	if pinch != null and pinch.factor > 0.0:
		return clampf(1.0 / pinch.factor, 0.72, 1.38)
	var pan := event as InputEventPanGesture
	if pan != null and pan.delta.y != 0.0:
		return clampf(pow(wheel_step, pan.delta.y * 0.5), 0.72, 1.38)
	return 1.0


## Screen-edge pan direction from the last viewport mouse motion, or ZERO if unseen/outside.
static func edge_pan(mouse: Vector2, size: Vector2, margin: float) -> Vector2:
	if not Rect2(Vector2.ZERO, size).has_point(mouse):
		return Vector2.ZERO
	return Vector2(
		float(mouse.x > size.x - margin) - float(mouse.x < margin),
		float(mouse.y > size.y - margin) - float(mouse.y < margin)
	)
