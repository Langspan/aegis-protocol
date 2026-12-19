## Variant B: support power. One button, a cooldown, and two jets that come in
## from the map edge, bomb the area you pick, and leave.
extends AirSandbox

const COOLDOWN := 25.0
const BOMBS_EACH := 2

var _cooldown := 0.0
var _armed := false
var _button := Button.new()


func _ready() -> void:
	super()
	_button.position = Vector2(12, 300)
	_button.add_theme_font_size_override("font_size", 20)
	_button.focus_mode = Control.FOCUS_NONE
	_button.pressed.connect(func() -> void: _armed = _cooldown <= 0.0)
	hud.get_parent().add_child(_button)


func _unhandled_input(event: InputEvent) -> void:
	var left: Variant = ground_click(event, MOUSE_BUTTON_LEFT)
	if left is Vector3 and _armed:
		_armed = false
		_cooldown = COOLDOWN
		for i in 2:
			var offset := Vector3(0, 0, -3.0 + i * 6.0)
			var jet := spawn_jet(Vector3(-15, AirJet.CRUISE_ALT, left.z) + offset * 2.0, -PI / 2.0)
			jet.attack(left + offset, BOMBS_EACH)
			jet.bombs_away.connect(func() -> void: jet.fly_to(Vector3(SIZE + 40, 0, left.z)))
			jet.goal_reached.connect(_leave.bind(jet))
		say("Air strike inbound")


func _process(delta: float) -> void:
	super(delta)
	_cooldown = maxf(_cooldown - delta, 0.0)
	if _armed:
		_button.text = "Click the map to target..."
	elif _cooldown > 0.0:
		_button.text = "Air strike (%.0fs)" % _cooldown
	else:
		_button.text = "AIR STRIKE READY"
	hud.text = (
		"VARIANT B: SUPPORT POWER  (stealth %s)\n" % ("ON" if stealth else "OFF")
		+ "Click the button, then click the map. Two jets come in, bomb, and leave.\n"
		+ "S: stealth on/off   Tab: SAM rings   R: reset"
	)


func _leave(jet: AirJet) -> void:
	jets.erase(jet)
	jet.queue_free()
