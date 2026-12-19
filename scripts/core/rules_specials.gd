## Tier 3 Tech Center and infantry specialist definitions, registered by Rules.
class_name RulesSpecials
extends RefCounted


static func register(defs: Dictionary[String, EntityDef]) -> void:
	_tech_center(defs)
	_special_infantry(defs)


static func _tech_center(defs: Dictionary[String, EntityDef]) -> void:
	var tech := EntityDef.new()
	tech.id = "tech_center"
	tech.display_name = "Tech Center"
	tech.description = "Tier 3 research hub. Unlocks SAM batteries and special forces."
	tech.kind = EntityDef.Kind.BUILDING
	tech.category = EntityDef.Category.STRUCTURE
	tech.armor = EntityDef.Armor.STRUCTURE
	tech.cost = 2000
	tech.build_ticks = 18 * Rules.TICKS_PER_SECOND
	tech.produced_by = "construction_yard"
	tech.sight = 6
	tech.max_hp = 800
	tech.power = -60
	tech.footprint = Vector2i(3, 3)
	tech.requires = ["radar", "war_factory"]
	defs[tech.id] = tech


static func _special_infantry(defs: Dictionary[String, EntityDef]) -> void:
	var sniper := _infantry("sniper", "Sniper Team", 500, 8, 40, 50)
	sniper.description = "Long-range anti-infantry marksmen. Weak against vehicles."
	sniper.sight = 10
	sniper.requires = ["barracks", "radar"]
	sniper.names_by_faction = {"usa": "Sniper Team (M2010)", "russia": "Sniper Team (SV-98)"}
	_weapon(sniper, 35, EntityDef.Warhead.BULLET, 9500, 28)
	defs[sniper.id] = sniper
	var delta := _infantry("delta", "Delta Operators", 1000, 12, 90, 75)
	delta.faction = "usa"
	delta.description = "US commando. Right-click an enemy building to plant demolition charges."
	delta.sight = 7
	delta.requires = ["barracks", "tech_center"]
	delta.is_demolition = true
	_weapon(delta, 24, EntityDef.Warhead.BULLET, 5000, 10)
	defs[delta.id] = delta
	var spetsnaz := _infantry("spetsnaz", "Spetsnaz", 1000, 12, 90, 75)
	spetsnaz.faction = "russia"
	spetsnaz.description = (
		"Russian infiltrator. Right-click a Power Plant to black it out,"
		+ " or a Refinery to steal half its credits."
	)
	spetsnaz.sight = 7
	spetsnaz.requires = ["barracks", "tech_center"]
	spetsnaz.is_infiltrator = true
	_weapon(spetsnaz, 20, EntityDef.Warhead.BULLET, 4500, 10)
	defs[spetsnaz.id] = spetsnaz


static func _infantry(
	id: String, display_name: String, cost: int, seconds: int, hp: int, speed: int
) -> EntityDef:
	var def := EntityDef.new()
	def.id = id
	def.display_name = display_name
	def.category = EntityDef.Category.INFANTRY
	def.produced_by = "barracks"
	def.cost = cost
	def.build_ticks = seconds * Rules.TICKS_PER_SECOND
	def.max_hp = hp
	def.speed = speed
	def.radius = 180
	return def


static func _weapon(
	def: EntityDef, damage: int, warhead: EntityDef.Warhead, weapon_range: int, reload: int
) -> void:
	def.damage = damage
	def.warhead = warhead
	def.weapon_range = weapon_range
	def.reload_ticks = reload
