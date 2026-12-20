## Every unit and building in the game, plus the damage table.
## Unit and building definitions load deterministically from data/units/*.json via RulesLoader.
## Balance lives in data/units/; GAME_BIBLE.md explains the intent behind the numbers.
class_name Rules
extends RefCounted

const TICKS_PER_SECOND := 15
const FACTIONS: Array[String] = ["usa", "russia", "iran"]
const FACTION_NAMES := {
	"usa": "United States",
	"russia": "Russia",
	"iran": "Iran",
	"poland": "Poland",
	"ukraine": "Ukraine",
	"china": "China",
	"uk": "United Kingdom",
	"france": "France",
	"germany": "Germany",
	"turkey": "Turkey",
	"india": "India",
	"north_korea": "North Korea",
	"belarus": "Belarus",
}
const OIL_BARREL_VALUE := 35
const HARVESTER_CAPACITY := 20
const BUILD_RADIUS := 4

## Percent damage by [warhead][armor]. Armor order: NONE, LIGHT, HEAVY, STRUCTURE, AIR.
const DAMAGE_TABLE := {
	EntityDef.Warhead.BULLET: [100, 50, 20, 15, 60],
	EntityDef.Warhead.ARMOR_PIERCING: [35, 90, 100, 70, 0],
	EntityDef.Warhead.HIGH_EXPLOSIVE: [90, 70, 35, 80, 100],
	EntityDef.Warhead.MISSILE: [30, 90, 100, 60, 100],
	EntityDef.Warhead.BOMB: [100, 100, 70, 100, 0],
}

static var _defs: Dictionary[String, EntityDef] = {}
static var _factions: Dictionary[String, Dictionary] = {}


static func get_def(id: String) -> EntityDef:
	if _defs.is_empty():
		_build()
	return _defs.get(id)


static func all_ids() -> Array[String]:
	if _defs.is_empty():
		_build()
	var out: Array[String] = []
	out.assign(_defs.keys())
	return out


## Reloads all unit and building definitions from disk (used by tests and modding checks).
static func reload_data() -> Dictionary:
	var res := RulesLoader.load_default()
	if bool(res["ok"]):
		_defs.clear()
		_defs.assign(res["defs"] as Dictionary)
		_factions.clear()
		_factions.assign(res["factions"] as Dictionary)
	return res


## Returns the base faction id for a nation (e.g. "poland" -> "usa", "usa" -> "usa").
static func base_faction_of(faction: String) -> String:
	if _defs.is_empty():
		_build()
	if _factions.has(faction):
		return str((_factions[faction] as Dictionary).get("base_faction", faction))
	return faction


## Returns the player-facing name for any skirmish faction or campaign nation id.
static func faction_name(faction: String) -> String:
	if _defs.is_empty():
		_build()
	if _factions.has(faction):
		return str((_factions[faction] as Dictionary).get("name", faction))
	return str(FACTION_NAMES.get(faction, faction.capitalize()))


## Returns all loaded faction and nation metadata dictionaries keyed by id.
static func all_factions() -> Dictionary[String, Dictionary]:
	if _defs.is_empty():
		_build()
	return _factions


## Maps a base def id to this nation's replacement variant id, or returns def_id unchanged.
static func resolve_def_id(faction: String, def_id: String) -> String:
	if _defs.is_empty():
		_build()
	if _factions.has(faction):
		var rep: Dictionary = (_factions[faction] as Dictionary).get("replaces", {})
		if rep.has(def_id):
			return str(rep[def_id])
	return def_id


## True when `faction` (or national variant) is allowed to build or own `def`.
static func faction_allows(faction: String, def: EntityDef) -> bool:
	if def == null:
		return false
	if _defs.is_empty():
		_build()
	if _factions.has(faction):
		var ex: Dictionary = (_factions[faction] as Dictionary).get("excludes", {})
		if ex.has(def.id):
			return false
	if def.faction == "" or def.faction == faction:
		return true
	var base := base_faction_of(faction)
	return base != faction and def.faction == base


static func damage_percent(warhead: EntityDef.Warhead, armor: EntityDef.Armor) -> int:
	var row: Array = DAMAGE_TABLE.get(warhead, [0, 0, 0, 0, 0])
	return row[armor]


## Defs a faction may build from a producer, in sidebar order.
static func buildable_for(faction: String, producer: String) -> Array[EntityDef]:
	var out: Array[EntityDef] = []
	for id: String in all_ids():
		var def := get_def(id)
		if def.produced_by == producer and faction_allows(faction, def):
			out.append(def)
	return out


static func queue_of(def: EntityDef) -> EntityDef.Category:
	if def.is_jet() or def.is_heli():
		return EntityDef.Category.AIRCRAFT
	if def.category == EntityDef.Category.AIRCRAFT:
		return EntityDef.Category.VEHICLE
	return def.category


static func is_defense(def: EntityDef) -> bool:
	return def.is_building() and (def.has_weapon() or def.id == "wall")


static func _build() -> void:
	var res := RulesLoader.load_default()
	assert(bool(res["ok"]), "Failed to load unit data: %s" % str(res["error"]))
	_defs.clear()
	_defs.assign(res["defs"] as Dictionary)
	_factions.clear()
	_factions.assign(res["factions"] as Dictionary)
