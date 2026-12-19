## Static stats for a single weapon mounted on a unit or defense.
class_name WeaponDef
extends RefCounted

var name: String = ""
## Faction id -> weapon name for shared units (e.g. "25 mm M242 Bushmaster" / "2A42 30 mm").
var names_by_faction: Dictionary[String, String] = {}
var damage: int = 0
## Armor penetration rating compared against target EntityDef.armor_value.
var penetration: int = 0
var warhead: EntityDef.Warhead = EntityDef.Warhead.NONE
## Maximum firing range in milli-cells.
var weapon_range: int = 0
## Minimum firing range in milli-cells (0 means no minimum).
var min_range: int = 0
## Ticks between bursts (or single shots).
var reload_ticks: int = 15
## Shots fired per burst (>= 1).
var burst: int = 1
## Ticks between shots within a burst.
var burst_ticks: int = 0
## Ticks required to aim at a newly acquired target before firing.
var aim_ticks: int = 0
## Splash radius in milli-cells (0 means single-target).
var splash: int = 0
var hits_ground: bool = true
var hits_air: bool = false
## Suppression added to enemy infantry per hit (scale 0..Entity.SUPPRESSION_MAX).
var suppression: int = 0
## True if each shot consumes the carrier's finite ammo pool (jets, attack helis).
var uses_ammo: bool = false


func name_for(side: String) -> String:
	return names_by_faction.get(side, name)


func can_hit(target: EntityDef) -> bool:
	if damage <= 0 or weapon_range <= 0:
		return false
	return hits_air if target.is_air() else hits_ground


## Ticks for one full burst + reload cycle.
func cycle_ticks() -> int:
	return maxi(reload_ticks + maxi(burst - 1, 0) * burst_ticks, 1)
