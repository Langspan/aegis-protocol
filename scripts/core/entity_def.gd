## Static stats for one kind of unit or building. Built once by Rules.
class_name EntityDef
extends RefCounted

enum Kind { UNIT, BUILDING }
enum Category { STRUCTURE, INFANTRY, VEHICLE, AIRCRAFT }
enum Armor { NONE, LIGHT, HEAVY, STRUCTURE, AIR }
enum Warhead { NONE, BULLET, ARMOR_PIERCING, HIGH_EXPLOSIVE, MISSILE, BOMB }

var id: String
## Base def id when this unit is a national variant loaded via JSON "extends".
var base_def_id: String = ""
var display_name: String
## Faction id -> the name that side uses (e.g. "Stinger Team" / "Igla Team").
var names_by_faction: Dictionary[String, String] = {}
var description: String
var kind: Kind = Kind.UNIT
var category: Category = Category.INFANTRY
## Empty means both factions can build it.
var faction: String = ""
var cost: int = 0
var build_ticks: int = 150
var max_hp: int = 100
var armor: Armor = Armor.NONE
## Numeric armor rating compared against weapon penetration (0 for infantry, ~100 for MBTs).
var armor_value: int = 0
## Weapons mounted on this unit or defense. Weapon 0 mirrors the legacy single-weapon fields.
var weapons: Array[WeaponDef] = []
## Milli-cells per tick.
var speed: int = 0
## In cells.
var sight: int = 5
## In milli-cells.
var weapon_range: int = 0
## Minimum firing range in milli-cells (0 means no minimum).
var min_range: int = 0
var damage: int = 0
var warhead: Warhead = Warhead.NONE
var reload_ticks: int = 15
var hits_ground: bool = true
var hits_air: bool = false
## Positive produces power, negative consumes it.
var power: int = 0
var footprint := Vector2i.ONE
var requires: Array[String] = []
var produced_by: String = ""
var is_harvester: bool = false
var is_engineer: bool = false
## Plants a timed demolition charge on an enemy building (destroys it after a short fuse).
var is_demolition: bool = false
## Infiltrates an enemy power plant (blackout) or refinery (credit theft).
var is_infiltrator: bool = false
var deploys_to: String = ""
var gives_radar: bool = false
var free_unit: String = ""
## Collision radius for units, milli-cells.
var radius: int = 300
## Bombs a jet or missiles a helicopter carries per sortie.
var max_ammo: int = 0
## Hovers freely over terrain like a helicopter and rearms at a helipad.
var hovers: bool = false
## Bomb blast radius, milli-cells.
var splash: int = 0
## Enemy air defense must be twice as close to lock on.
var stealth: bool = false
## How many aircraft an airfield or helipad can park and rearm.
var docks: int = 0
## How many infantry squads this vehicle or helicopter can carry.
var carry_capacity: int = 0
## Repairs friendly vehicles parked on or beside this building.
var is_repair_depot: bool = false
## How many units spawn when one production finishes (5 for Geran-2 swarm).
var batch_size: int = 1
## Explodes on impact with a ground target (one-way attack drone).
var is_kamikaze: bool = false
## Electronic warfare jamming radius in milli-cells when deployed (0 if none).
var ew_radius: int = 0
## Strategic stealth bomber spawned by a superweapon run across a target line.
var is_super_bomber: bool = false
## Steady credits granted every income_ticks while owned by a player (neutral oil derrick).
var income_amount: int = 0
var income_ticks: int = 0


func name_for(side: String) -> String:
	if names_by_faction.has(side):
		return names_by_faction[side]
	var base := Rules.base_faction_of(side)
	if base != side and names_by_faction.has(base):
		return names_by_faction[base]
	return display_name


## Registers a weapon and keeps legacy single-weapon fields synced with weapon 0.
func add_weapon(w: WeaponDef) -> void:
	weapons.append(w)
	if weapons.size() == 1:
		damage = w.damage
		warhead = w.warhead
		weapon_range = w.weapon_range
		min_range = w.min_range
		reload_ticks = w.reload_ticks
		splash = w.splash
		hits_ground = w.hits_ground
		hits_air = w.hits_air
	else:
		hits_ground = hits_ground or w.hits_ground
		hits_air = hits_air or w.hits_air


func max_weapon_range() -> int:
	var best := weapon_range
	for w: WeaponDef in weapons:
		if w.weapon_range > best:
			best = w.weapon_range
	return best


func has_weapon() -> bool:
	return not weapons.is_empty() or (damage > 0 and weapon_range > 0)


func is_building() -> bool:
	return kind == Kind.BUILDING


func is_jet() -> bool:
	return max_ammo > 0 and not hovers and not is_super_bomber


func is_drone() -> bool:
	return is_air() and not is_jet() and not hovers and not is_super_bomber


func is_heli() -> bool:
	return hovers


func is_air() -> bool:
	return category == Category.AIRCRAFT


func can_hit(target: EntityDef) -> bool:
	if not has_weapon():
		return false
	if not weapons.is_empty():
		for w: WeaponDef in weapons:
			if w.can_hit(target):
				return true
		return false
	return hits_air if target.is_air() else hits_ground


## Returns a deep copy of this def for national variant inheritance via JSON "extends".
func duplicate_def() -> EntityDef:
	var c := EntityDef.new()
	c.id = id
	c.base_def_id = base_def_id
	c.display_name = display_name
	c.names_by_faction = names_by_faction.duplicate()
	c.description = description
	c.kind = kind
	c.category = category
	c.faction = faction
	c.cost = cost
	c.build_ticks = build_ticks
	c.max_hp = max_hp
	c.armor = armor
	c.armor_value = armor_value
	c.speed = speed
	c.sight = sight
	c.power = power
	c.footprint = footprint
	c.requires = requires.duplicate()
	c.produced_by = produced_by
	c.is_harvester = is_harvester
	c.is_engineer = is_engineer
	c.is_demolition = is_demolition
	c.is_infiltrator = is_infiltrator
	c.deploys_to = deploys_to
	c.gives_radar = gives_radar
	c.free_unit = free_unit
	c.radius = radius
	c.max_ammo = max_ammo
	c.hovers = hovers
	c.stealth = stealth
	c.docks = docks
	c.carry_capacity = carry_capacity
	c.is_repair_depot = is_repair_depot
	c.batch_size = batch_size
	c.is_kamikaze = is_kamikaze
	c.ew_radius = ew_radius
	c.is_super_bomber = is_super_bomber
	c.income_amount = income_amount
	c.income_ticks = income_ticks
	for w: WeaponDef in weapons:
		c.add_weapon(w.duplicate_weapon())
	return c
