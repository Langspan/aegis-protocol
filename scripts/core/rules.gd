## Every unit and building in the game, plus the damage table.
## Balance lives here; GAME_BIBLE.md explains the intent behind the numbers.
class_name Rules
extends RefCounted

const TICKS_PER_SECOND := 15
const FACTIONS: Array[String] = ["usa", "russia"]
const FACTION_NAMES := {"usa": "United States", "russia": "Russia"}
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


static func damage_percent(warhead: EntityDef.Warhead, armor: EntityDef.Armor) -> int:
	var row: Array = DAMAGE_TABLE.get(warhead, [0, 0, 0, 0, 0])
	return row[armor]


## Defs a faction may build from a producer, in sidebar order.
static func buildable_for(faction: String, producer: String) -> Array[EntityDef]:
	var out: Array[EntityDef] = []
	for id in all_ids():
		var def := get_def(id)
		if def.produced_by == producer and (def.faction == "" or def.faction == faction):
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
	_structures()
	_defenses()
	_infantry()
	_vehicles()
	_aircraft()
	RulesSpecials.register(_defs)
	RulesSupport.register(_defs)
	RulesStrikes.register(_defs)
	RulesWeapons.attach(_defs)
	RulesStrikes.attach_weapons(_defs)
	SimFog.apply_sight_ranges(_defs)


static func _add(id: String, display_name: String, description: String) -> EntityDef:
	var def := EntityDef.new()
	def.id = id
	def.display_name = display_name
	def.description = description
	_defs[id] = def
	return def


static func _building(id: String, display_name: String, cost: int, seconds: int) -> EntityDef:
	var def := _add(id, display_name, "")
	def.kind = EntityDef.Kind.BUILDING
	def.category = EntityDef.Category.STRUCTURE
	def.armor = EntityDef.Armor.STRUCTURE
	def.cost = cost
	def.build_ticks = seconds * TICKS_PER_SECOND
	def.produced_by = "construction_yard"
	def.sight = 6
	return def


static func _structures() -> void:
	var yard := _building("construction_yard", "Construction Yard", 0, 0)
	yard.description = "Builds every other structure. Lose it and its MCVs and you lose."
	yard.produced_by = ""
	yard.max_hp = 1500
	yard.power = 10
	yard.footprint = Vector2i(3, 3)
	var plant := _building("power_plant", "Power Plant", 300, 8)
	plant.description = "Makes power. Low power slows production and shuts off radar."
	plant.max_hp = 400
	plant.power = 100
	plant.footprint = Vector2i(2, 2)
	plant.requires = ["construction_yard"]
	var refinery := _building("refinery", "Refinery", 2000, 18)
	refinery.description = "Turns crude oil into credits. Can place beside explored oil to expand."
	refinery.max_hp = 900
	refinery.power = -40
	refinery.footprint = Vector2i(3, 3)
	refinery.requires = ["power_plant"]
	refinery.free_unit = "tanker"
	var barracks := _building("barracks", "Barracks", 400, 10)
	barracks.description = "Trains infantry."
	barracks.max_hp = 500
	barracks.power = -20
	barracks.footprint = Vector2i(2, 2)
	barracks.requires = ["power_plant"]
	var factory := _building("war_factory", "War Factory", 2000, 18)
	factory.description = "Builds vehicles and drones."
	factory.max_hp = 1000
	factory.power = -30
	factory.footprint = Vector2i(3, 3)
	factory.requires = ["refinery"]
	var radar := _building("radar", "Radar Station", 1000, 12)
	radar.description = "Turns on the minimap while power is OK. Unlocks advanced units."
	radar.max_hp = 600
	radar.power = -40
	radar.footprint = Vector2i(2, 2)
	radar.requires = ["refinery"]
	radar.gives_radar = true
	radar.sight = 10
	var turret := _building("guard_turret", "Guard Turret", 550, 8)
	turret.description = "Automatic cannon that defends the base."
	turret.max_hp = 500
	turret.power = -20
	turret.requires = ["barracks"]
	turret.damage = 40
	turret.warhead = EntityDef.Warhead.ARMOR_PIERCING
	turret.weapon_range = 6000
	turret.reload_ticks = 20
	turret.sight = 7
	var airfield := _building("airfield", "Airfield", 1500, 15)
	airfield.description = "Parks and rearms up to two strike jets."
	airfield.max_hp = 900
	airfield.power = -40
	airfield.footprint = Vector2i(4, 4)
	airfield.requires = ["radar"]
	airfield.docks = 2


static func _defenses() -> void:
	var wall := _building("wall", "Wall", 50, 1)
	wall.description = "Cheap barrier that blocks ground units. Tanks can blast through it."
	wall.max_hp = 250
	wall.sight = 2
	wall.requires = ["construction_yard"]
	_names(wall, "HESCO Barrier", "Concrete Barrier")
	var bunker := _building("bunker", "Anti-Tank Bunker", 750, 10)
	bunker.description = "Fortified anti-tank missile bunker. Punishes enemy armor."
	bunker.max_hp = 850
	bunker.power = -20
	bunker.footprint = Vector2i(2, 2)
	bunker.requires = ["barracks"]
	bunker.sight = 8
	_weapon(bunker, 95, EntityDef.Warhead.MISSILE, 7500, 25)
	_names(bunker, "Javelin Bunker", "Kornet Bunker")
	var ciws := _building("point_defense", "Point Defense", 500, 7)
	ciws.description = "Short-range rapid-fire anti-air gun. Shreds drones and nearby aircraft."
	ciws.max_hp = 450
	ciws.power = -20
	ciws.requires = ["barracks"]
	ciws.sight = 8
	ciws.hits_air = true
	ciws.hits_ground = false
	_weapon(ciws, 18, EntityDef.Warhead.HIGH_EXPLOSIVE, 7000, 5)
	_names(ciws, "C-RAM (Phalanx)", "Tor-M2")
	var sam := _building("sam_site", "SAM Battery", 1200, 12)
	sam.description = "Long-range surface-to-air missile battery. Cannot hit ground targets."
	sam.max_hp = 650
	sam.power = -40
	sam.footprint = Vector2i(2, 2)
	sam.requires = ["tech_center"]
	sam.sight = 14
	sam.hits_air = true
	sam.hits_ground = false
	_weapon(sam, 110, EntityDef.Warhead.MISSILE, 14000, 28)
	_names(sam, "Patriot Battery", "S-400 Triumf")


static func _unit(id: String, display_name: String, cost: int, seconds: int) -> EntityDef:
	var def := _add(id, display_name, "")
	def.cost = cost
	def.build_ticks = seconds * TICKS_PER_SECOND
	return def


static func _infantry() -> void:
	for def: EntityDef in [
		_unit("rifleman", "Rifle Squad", 100, 4),
		_unit("rocket_soldier", "Rocket Team", 300, 6),
		_unit("engineer", "Engineer", 500, 7),
		_unit("aa_soldier", "Anti-Air Team", 400, 7),
	]:
		def.category = EntityDef.Category.INFANTRY
		def.produced_by = "barracks"
		def.requires = ["barracks"]
		def.speed = 55
		def.radius = 180
	var rifle := get_def("rifleman")
	rifle.description = "Cheap and quick. Strong against infantry and drones."
	rifle.max_hp = 50
	_weapon(rifle, 12, EntityDef.Warhead.BULLET, 4500, 12)
	rifle.hits_air = true
	var rocket := get_def("rocket_soldier")
	rocket.description = "Anti-tank and anti-air missiles. Weak against infantry."
	rocket.max_hp = 45
	_weapon(rocket, 55, EntityDef.Warhead.MISSILE, 5500, 30)
	rocket.hits_air = true
	var aa := get_def("aa_soldier")
	aa.description = "Shoulder-fired anti-air missiles. Can't hit ground targets."
	aa.max_hp = 45
	_weapon(aa, 70, EntityDef.Warhead.MISSILE, 7000, 40)
	aa.hits_air = true
	aa.hits_ground = false
	_names(rifle, "Rifle Squad (M4)", "Motor Rifle Squad (AK-12)")
	_names(rocket, "Javelin Team", "Kornet Team")
	_names(aa, "Stinger Team", "Igla Team")
	var engineer := get_def("engineer")
	engineer.description = "Captures enemy buildings or fully repairs your own."
	engineer.max_hp = 25
	engineer.is_engineer = true
	_names(engineer, "Combat Engineer", "Sapper")


static func _vehicles() -> void:
	var harvester := _unit("tanker", "Fuel Tanker", 1400, 12)
	harvester.description = "Pumps crude at oil wells and hauls it to a Refinery."
	harvester.is_harvester = true
	harvester.max_hp = 600
	harvester.speed = 80
	var mcv := _unit("mcv", "Mobile Construction Vehicle", 2000, 18)
	mcv.description = "Deploys into a Construction Yard (D key) to establish a forward base."
	mcv.deploys_to = "construction_yard"
	mcv.max_hp = 700
	mcv.speed = 65
	mcv.requires = ["war_factory"]
	var scout := _unit("scout_car", "Scout Car", 400, 5)
	scout.description = "Fast armored car with a machine gun. Sees far; good for scouting and raids."
	scout.armor = EntityDef.Armor.LIGHT
	scout.max_hp = 220
	scout.speed = 160
	scout.sight = 9
	_weapon(scout, 14, EntityDef.Warhead.BULLET, 4500, 8)
	_names(scout, "JLTV", "Tigr-M")
	var ifv := _unit("ifv", "IFV", 550, 7)
	ifv.description = "Fast autocannon vehicle. Good vs infantry and light armor; loses to tanks."
	ifv.armor = EntityDef.Armor.LIGHT
	ifv.max_hp = 300
	ifv.speed = 135
	ifv.sight = 6
	_weapon(ifv, 18, EntityDef.Warhead.HIGH_EXPLOSIVE, 5000, 10)
	_names(ifv, "M2 Bradley", "BMP-3")
	var abrams := _unit("abrams", "M1A2 Abrams", 800, 10)
	abrams.faction = "usa"
	abrams.description = "US main battle tank: fast, with an accurate 120 mm gun."
	abrams.max_hp = 500
	abrams.speed = 115
	abrams.requires = ["war_factory", "radar"]
	_weapon(abrams, 62, EntityDef.Warhead.ARMOR_PIERCING, 5000, 20)
	var t90 := _unit("t90m", "T-90M Proryv", 1000, 12)
	t90.faction = "russia"
	t90.description = "Russian main battle tank: slower, heavily armored, hard-hitting 125 mm gun."
	t90.max_hp = 620
	t90.speed = 80
	t90.requires = ["war_factory", "radar"]
	_weapon(t90, 84, EntityDef.Warhead.ARMOR_PIERCING, 5000, 30)
	var drone := _unit("reaper", "MQ-9 Reaper", 600, 8)
	drone.faction = "usa"
	drone.category = EntityDef.Category.AIRCRAFT
	drone.description = (
		"Armed recon drone with Hellfire missiles."
		+ " Only rifles, rockets and air defense can hit it."
	)
	drone.armor = EntityDef.Armor.AIR
	drone.max_hp = 140
	drone.speed = 190
	drone.sight = 8
	drone.requires = ["war_factory", "radar"]
	_weapon(drone, 22, EntityDef.Warhead.MISSILE, 4000, 18)
	var flak := _unit("pantsir", "Pantsir-S1", 650, 8)
	flak.faction = "russia"
	flak.description = "Air defense: radar-guided cannons and missiles. Also shreds infantry."
	flak.armor = EntityDef.Armor.LIGHT
	flak.max_hp = 320
	flak.speed = 105
	_weapon(flak, 16, EntityDef.Warhead.HIGH_EXPLOSIVE, 6500, 8)
	flak.hits_air = true
	var mshorad := _unit("mshorad", "M-SHORAD Stryker", 650, 8)
	mshorad.faction = "usa"
	mshorad.description = "US mobile air defense: autocannon and Stingers. Hits jets and drones."
	mshorad.armor = EntityDef.Armor.LIGHT
	mshorad.max_hp = 290
	mshorad.speed = 120
	mshorad.sight = 7
	_weapon(mshorad, 16, EntityDef.Warhead.HIGH_EXPLOSIVE, 7000, 8)
	mshorad.hits_air = true
	var himars := _unit("rocket_artillery", "M142 HIMARS", 1200, 14)
	himars.description = "Long-range precision rockets. Huge range and splash; minimum range."
	_arty(himars, "usa", 240, 105, 4000, 1600)
	_weapon(himars, 130, EntityDef.Warhead.HIGH_EXPLOSIVE, 16000, 75)
	var msta := _unit("howitzer", "2S19 Msta-S", 1150, 14)
	msta.description = "Self-propelled howitzer. Long-range heavy shells with wide splash."
	_arty(msta, "russia", 340, 75, 4000, 2000)
	_weapon(msta, 140, EntityDef.Warhead.HIGH_EXPLOSIVE, 15000, 80)
	var tos1 := _unit("tos1", "TOS-1A Solntsepyok", 1350, 15)
	tos1.description = "Thermobaric rockets. Shorter range, huge blast vs infantry and bases."
	_arty(tos1, "russia", 440, 70, 3000, 3000)
	tos1.armor = EntityDef.Armor.HEAVY
	tos1.requires = ["war_factory", "tech_center"]
	_weapon(tos1, 175, EntityDef.Warhead.HIGH_EXPLOSIVE, 8000, 90)
	var ids := ["tanker", "mcv", "scout_car", "ifv", "abrams", "t90m", "reaper"]
	ids.append_array(["mshorad", "pantsir", "rocket_artillery", "howitzer", "tos1"])
	for id: String in ids:
		var def := get_def(id)
		if def.category == EntityDef.Category.INFANTRY:
			def.category = EntityDef.Category.VEHICLE
		if def.armor == EntityDef.Armor.NONE:
			def.armor = EntityDef.Armor.HEAVY
		def.produced_by = "war_factory"
		if def.requires.is_empty():
			def.requires = ["war_factory"]
		def.radius = 450


static func _aircraft() -> void:
	var f35 := _unit("f35", "F-35A Lightning II", 1650, 14)
	f35.faction = "usa"
	f35.description = (
		"Stealth strike jet. Right-click a ground target: it bombs it twice and flies"
		+ " home to rearm. Air defense must get close to lock on."
	)
	f35.max_hp = 260
	f35.speed = 420
	f35.stealth = true
	f35.max_ammo = 2
	_weapon(f35, 220, EntityDef.Warhead.BOMB, 1000, 1)
	var su34 := _unit("su34", "Su-34 Fullback", 1550, 14)
	su34.faction = "russia"
	su34.description = (
		"Armored strike jet with three bombs per sortie. Right-click a ground target;"
		+ " it flies home to rearm."
	)
	su34.max_hp = 400
	su34.speed = 360
	su34.max_ammo = 3
	_weapon(su34, 160, EntityDef.Warhead.BOMB, 1000, 1)
	for def: EntityDef in [f35, su34]:
		def.category = EntityDef.Category.AIRCRAFT
		def.armor = EntityDef.Armor.AIR
		def.produced_by = "airfield"
		def.requires = ["airfield"]
		def.splash = 1500
		def.sight = 7
		def.radius = 450
	RulesHelis.register(_defs)


static func _names(def: EntityDef, usa: String, russia: String) -> void:
	def.names_by_faction = {"usa": usa, "russia": russia}


static func _weapon(
	def: EntityDef, damage: int, warhead: EntityDef.Warhead, weapon_range: int, reload: int
) -> void:
	def.damage = damage
	def.warhead = warhead
	def.weapon_range = weapon_range
	def.reload_ticks = reload


static func _arty(def: EntityDef, side: String, hp: int, spd: int, min_r: int, blast: int) -> void:
	def.faction = side
	def.armor = EntityDef.Armor.LIGHT
	def.max_hp = hp
	def.speed = spd
	def.sight = 7
	def.min_range = min_r
	def.splash = blast
	def.requires = ["war_factory", "radar"]
