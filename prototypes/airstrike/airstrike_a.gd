## Variant A: airfield sorties. Two F-35s live at your airfield; send each one
## out, it bombs, comes home and rearms. Lost jets stay lost.
extends AirSandbox

enum State { READY, OUTBOUND, RETURNING, REARMING, LOST }

const REARM_SECONDS := 8.0
const PADS: Array[Vector3] = [Vector3(14, 0, 98), Vector3(22, 0, 98)]
const BOMBS_PER_SORTIE := 2

var _state: Array[State] = []
var _rearm: Array[float] = []
var _selected := 0


func _ready() -> void:
	super()
	var apron := MeshInstance3D.new()
	var slab := BoxMesh.new()
	slab.size = Vector3(26, 0.1, 14)
	apron.mesh = slab
	apron.material_override = ModelLibrary.flat(Color(0.5, 0.5, 0.48))
	apron.position = Vector3(18, 0.05, 100)
	add_child(apron)
	for i in PADS.size():
		var jet := spawn_jet(PADS[i], PI / 4.0)
		_park(jet, i)
		jet.bombs_away.connect(_on_bombs_away.bind(i))
		jet.goal_reached.connect(_on_home.bind(i))
		_state.append(State.READY)
		_rearm.append(0.0)
	rts_camera.focus(Vector3(50, 0, 70))


func _unhandled_input(event: InputEvent) -> void:
	var left: Variant = ground_click(event, MOUSE_BUTTON_LEFT)
	if left is Vector3:
		for i in jets.size():
			if not jets[i].dead and jets[i].global_position.distance_to(left) < 5.0:
				_selected = i
	var right: Variant = ground_click(event, MOUSE_BUTTON_RIGHT)
	if right is Vector3 and _state[_selected] == State.READY:
		var jet := jets[_selected]
		jet.speed = AirSandbox.JET_SPEED
		jet.altitude = AirJet.CRUISE_ALT
		jet.attack(right, BOMBS_PER_SORTIE)
		_state[_selected] = State.OUTBOUND
		say("Jet %d: sortie launched" % (_selected + 1))


func _process(delta: float) -> void:
	super(delta)
	var lines: Array[String] = [
		"VARIANT A: AIRFIELD SORTIES  (stealth %s)" % ("ON" if stealth else "OFF")
	]
	lines.append("Left-click a parked jet to select, right-click a target to send it.")
	lines.append("S: stealth on/off   Tab: SAM rings   R: reset")
	for i in jets.size():
		if jets[i].dead and _state[i] != State.LOST:
			_state[i] = State.LOST
		if _state[i] == State.REARMING:
			_rearm[i] -= delta
			if _rearm[i] <= 0.0:
				_state[i] = State.READY
		var mark := ">" if i == _selected else " "
		var extra := " %.0fs" % _rearm[i] if _state[i] == State.REARMING else ""
		lines.append("%s Jet %d: %s%s" % [mark, i + 1, State.keys()[_state[i]], extra])
	hud.text = "\n".join(lines)


func _on_bombs_away(i: int) -> void:
	_state[i] = State.RETURNING
	jets[i].fly_to(PADS[i])


func _on_home(i: int) -> void:
	if _state[i] != State.RETURNING:
		return
	_park(jets[i], i)
	_state[i] = State.REARMING
	_rearm[i] = REARM_SECONDS
	say("Jet %d landed, rearming" % (i + 1))


func _park(jet: AirJet, i: int) -> void:
	jet.speed = 0.0
	jet.altitude = 0.4
	jet.global_position = PADS[i] + Vector3.UP * 0.4
	jet.heading = PI * 0.75
