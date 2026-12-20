## One unit or building in the simulation. Plain data; systems change it.
class_name Entity
extends RefCounted

enum Order { IDLE, MOVE, ATTACK, ATTACK_MOVE, HARVEST, CAPTURE, DEPLOY, BOARD }
enum HarvestState { SEEK, TO_WELL, PUMPING, TO_REFINERY, UNLOADING }
enum AirState { DOCKED, OUTBOUND, PASS, RETURNING }

const SUPPRESSION_MAX := 1000
const SUPPRESSION_THRESHOLD := 500
const SUPPRESSION_DECAY := 5

var id: int = 0
var def: EntityDef
var owner: int = 0
var hp: int = 0
var pos := Vector2i.ZERO
var prev_pos := Vector2i.ZERO
var facing := Vector2i(0, 1)
var order: Order = Order.IDLE
var goal := Vector2i.ZERO
var path: Array[Vector2i] = []
var target_id: int = -1
var cooldown: int = 0
var repath_in: int = 0
var harvest_state: HarvestState = HarvestState.SEEK
var cargo: int = 0
var well_cell := Vector2i(-1, -1)
## A well this tanker could not reach last time, so it tries others first.
var skip_cell := Vector2i(-1, -1)
var work_ticks: int = 0
## Top-left cell for buildings.
var cell := Vector2i.ZERO
var rally := Vector2i(-1, -1)
var dead: bool = false
## True while firing this tick, so the unit holds still.
var engaged: bool = false
var air_state: AirState = AirState.DOCKED
var ammo: int = 0
## The airfield a jet lands at, and which parking spot (dock) it uses there.
var home_id: int = -1
var dock: int = 0
## Remaining ticks until a planted demolition charge destroys this building.
var demolition_ticks: int = 0
## Infantry squads currently riding inside this transport.
var passengers: Array[Entity] = []
## True while this building is actively self-repairing for credits.
var repairing: bool = false
## Accumulated suppression for infantry (0..SUPPRESSION_MAX). Pinned above SUPPRESSION_THRESHOLD.
var suppression: int = 0
## Independent combat state (target, cooldown, burst, aim) per weapon in def.weapons.
var weapon_states: Array[WeaponState] = []
## True while an electronic-warfare vehicle is deployed and jamming.
var deployed: bool = false
## Remaining ticks this drone is jammed (loses control and retreats home).
var jammed_ticks: int = 0
## Scheduled bomb drop coordinates (and final exit point) for a B-2 superweapon run.
var strike_line: Array[Vector2i] = []
## Combat experience earned from kills and current veterancy rank (0..3).
var xp: int = 0
var vet_rank: int = 0
var vet_heal_ticks: int = 0


func init_weapons() -> void:
	weapon_states.clear()
	for i: int in def.weapons.size():
		weapon_states.append(WeaponState.new())


func is_suppressed() -> bool:
	return def.category == EntityDef.Category.INFANTRY and suppression >= SUPPRESSION_THRESHOLD


func suppression_percent() -> int:
	return Fx.div(suppression * 100, SUPPRESSION_MAX)


func is_building() -> bool:
	return def.is_building()


func center_cell() -> Vector2i:
	return Fx.to_cell(pos)


func hp_percent() -> int:
	return Fx.div(hp * 100, maxi(def.max_hp, 1))


func footprint_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in def.footprint.y:
		for x in def.footprint.x:
			out.append(cell + Vector2i(x, y))
	return out
