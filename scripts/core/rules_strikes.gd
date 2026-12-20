## Faction-unique strike buildings, superweapons, Geran-2 swarms, Krasukha EW,
## and recharging support/strategic power definitions, registered by Rules.
class_name RulesStrikes
extends RefCounted

const SUPPORT_COOLDOWN := 90 * Rules.TICKS_PER_SECOND
const SUPER_COOLDOWN := 180 * Rules.TICKS_PER_SECOND

const POWERS := {
	"tomahawk":
	{
		"id": "tomahawk",
		"name": "Tomahawk Strike",
		"faction": "usa",
		"building": "radar",
		"superweapon": false,
		"cooldown": SUPPORT_COOLDOWN,
		"description": "Cruise missile strike unlocked by Radar Station. Click a target.",
	},
	"kinzhal":
	{
		"id": "kinzhal",
		"name": "Kinzhal Strike",
		"faction": "russia",
		"building": "radar",
		"superweapon": false,
		"cooldown": SUPPORT_COOLDOWN,
		"description": "Hypersonic missile strike unlocked by Radar Station. Click a target.",
	},
	"b2_strike":
	{
		"id": "b2_strike",
		"name": "B-2 Carpet Bomb",
		"faction": "usa",
		"building": "strategic_us",
		"superweapon": true,
		"cooldown": SUPER_COOLDOWN,
		"description": "Stealth B-2 Spirit carpet-bombs across a target line.",
	},
	"iskander":
	{
		"id": "iskander",
		"name": "Iskander-M",
		"faction": "russia",
		"building": "strategic_ru",
		"superweapon": true,
		"cooldown": SUPER_COOLDOWN,
		"description": "Ballistic missile strike with massive blast radius.",
	},
	"qiam_strike":
	{
		"id": "qiam_strike",
		"name": "Qiam-1 Strike",
		"faction": "iran",
		"building": "radar",
		"superweapon": false,
		"cooldown": SUPPORT_COOLDOWN,
		"description": "Tactical ballistic missile unlocked by Radar Station. Click a target.",
	},
	"shahab3":
	{
		"id": "shahab3",
		"name": "Shahab-3 Salvo",
		"faction": "iran",
		"building": "strategic_ir",
		"superweapon": true,
		"cooldown": SUPER_COOLDOWN,
		"description": "Medium-range ballistic missile strike with massive blast radius.",
	},
}

const POWERS_BY_FACTION := {
	"usa": ["tomahawk", "b2_strike"],
	"russia": ["kinzhal", "iskander"],
	"iran": ["qiam_strike", "shahab3"],
}


static func powers_for(faction: String) -> Array[String]:
	var out: Array[String] = []
	var raw: Array = POWERS_BY_FACTION.get(faction, [])
	if raw.is_empty():
		raw = POWERS_BY_FACTION.get(Rules.base_faction_of(faction), [])
	for id: Variant in raw:
		out.append(str(id))
	return out


static func power_def(power_id: String) -> Dictionary:
	return POWERS.get(power_id, {})


static func register(defs: Dictionary[String, EntityDef]) -> void:
	_strategic_buildings(defs)
	_ew_truck(defs)
	_geran(defs)
	_b2(defs)


## Sets exact armor ratings and realistic weapons after RulesWeapons.attach().
static func attach_weapons(defs: Dictionary[String, EntityDef]) -> void:
	for id: String in ["strategic_us", "strategic_ru"]:
		var b: EntityDef = defs.get(id)
		if b != null:
			b.armor_value = 50
	var ew: EntityDef = defs.get("ew_truck")
	if ew != null:
		ew.armor_value = 25
	var geran: EntityDef = defs.get("geran")
	if geran != null:
		geran.armor_value = 0
		var warhead := WeaponDef.new()
		warhead.name = "40 kg HE Warhead"
		warhead.damage = 115
		warhead.penetration = 85
		warhead.warhead = EntityDef.Warhead.HIGH_EXPLOSIVE
		warhead.weapon_range = 650
		warhead.reload_ticks = 15
		warhead.splash = 1400
		warhead.suppression = 200
		geran.weapons.clear()
		geran.add_weapon(warhead)
	var b2: EntityDef = defs.get("b2")
	if b2 != null:
		b2.armor_value = 25
		var bomb := WeaponDef.new()
		bomb.name = "GBU-31 JDAM Stick"
		bomb.damage = 360
		bomb.penetration = 140
		bomb.warhead = EntityDef.Warhead.BOMB
		bomb.weapon_range = 1000
		bomb.reload_ticks = 1
		bomb.splash = 2800
		bomb.suppression = 600
		bomb.uses_ammo = true
		b2.weapons.clear()
		b2.add_weapon(bomb)


static func _strategic_buildings(defs: Dictionary[String, EntityDef]) -> void:
	var us := EntityDef.new()
	us.id = "strategic_us"
	us.display_name = "Strategic Command"
	us.faction = "usa"
	us.description = "Tier 4 strategic hub. Unlocks the B-2 Spirit carpet-bombing superweapon."
	us.kind = EntityDef.Kind.BUILDING
	us.category = EntityDef.Category.STRUCTURE
	us.armor = EntityDef.Armor.STRUCTURE
	us.cost = 3500
	us.build_ticks = 28 * Rules.TICKS_PER_SECOND
	us.produced_by = "construction_yard"
	us.requires = ["tech_center"]
	us.max_hp = 1100
	us.power = -120
	us.footprint = Vector2i(3, 3)
	us.sight = 8
	defs[us.id] = us
	var ru := EntityDef.new()
	ru.id = "strategic_ru"
	ru.display_name = "Iskander-M Site"
	ru.faction = "russia"
	ru.description = "Tier 4 missile site. Unlocks the Iskander-M ballistic missile superweapon."
	ru.kind = EntityDef.Kind.BUILDING
	ru.category = EntityDef.Category.STRUCTURE
	ru.armor = EntityDef.Armor.STRUCTURE
	ru.cost = 3500
	ru.build_ticks = 28 * Rules.TICKS_PER_SECOND
	ru.produced_by = "construction_yard"
	ru.requires = ["tech_center"]
	ru.max_hp = 1100
	ru.power = -120
	ru.footprint = Vector2i(3, 3)
	ru.sight = 8
	defs[ru.id] = ru


static func _ew_truck(defs: Dictionary[String, EntityDef]) -> void:
	var ew := EntityDef.new()
	ew.id = "ew_truck"
	ew.display_name = "Krasukha EW"
	ew.faction = "russia"
	ew.description = (
		"Electronic warfare truck. Press D to deploy: jams nearby enemy drones"
		+ " and blinds enemy radar within range."
	)
	ew.category = EntityDef.Category.VEHICLE
	ew.armor = EntityDef.Armor.LIGHT
	ew.cost = 1100
	ew.build_ticks = 12 * Rules.TICKS_PER_SECOND
	ew.produced_by = "war_factory"
	ew.requires = ["war_factory", "tech_center"]
	ew.max_hp = 320
	ew.speed = 95
	ew.sight = 8
	ew.radius = 450
	ew.ew_radius = 12000
	defs[ew.id] = ew


static func _geran(defs: Dictionary[String, EntityDef]) -> void:
	var g := EntityDef.new()
	g.id = "geran"
	g.display_name = "Geran-2 Swarm"
	g.faction = "russia"
	g.description = (
		"Five cheap, slow one-way attack drones that explode on impact."
		+ " Vulnerable to rifles, AA and point defense."
	)
	g.category = EntityDef.Category.AIRCRAFT
	g.armor = EntityDef.Armor.AIR
	g.cost = 550
	g.build_ticks = 10 * Rules.TICKS_PER_SECOND
	g.produced_by = "war_factory"
	g.requires = ["war_factory", "radar"]
	g.max_hp = 30
	g.speed = 115
	g.sight = 7
	g.radius = 250
	g.batch_size = 5
	g.is_kamikaze = true
	g.damage = 115
	g.warhead = EntityDef.Warhead.HIGH_EXPLOSIVE
	g.weapon_range = 650
	g.splash = 1400
	g.reload_ticks = 15
	defs[g.id] = g


static func _b2(defs: Dictionary[String, EntityDef]) -> void:
	var b2 := EntityDef.new()
	b2.id = "b2"
	b2.display_name = "B-2 Spirit"
	b2.faction = "usa"
	b2.description = (
		"Stealth strategic bomber launched by Strategic Command."
		+ " Only close-in SAM batteries and point defense can lock onto it."
	)
	b2.category = EntityDef.Category.AIRCRAFT
	b2.armor = EntityDef.Armor.AIR
	b2.cost = 0
	b2.build_ticks = 1
	b2.produced_by = ""
	b2.max_hp = 550
	b2.speed = 360
	b2.sight = 10
	b2.radius = 600
	b2.stealth = true
	b2.is_super_bomber = true
	b2.max_ammo = 5
	b2.damage = 360
	b2.warhead = EntityDef.Warhead.BOMB
	b2.weapon_range = 1000
	b2.splash = 2800
	b2.reload_ticks = 1
	defs[b2.id] = b2
