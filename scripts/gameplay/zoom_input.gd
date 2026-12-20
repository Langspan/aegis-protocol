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
		return 1.0 / pinch.factor
	var pan := event as InputEventPanGesture
	if pan != null and pan.delta.y != 0.0:
		return pow(wheel_step, pan.delta.y * 0.5)
	return 1.0
