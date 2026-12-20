## Helipad and Attack Helicopter definitions, registered by Rules.
class_name RulesHelis
extends RefCounted


static func register(defs: Dictionary[String, EntityDef]) -> void:
	_helipad(defs)
	_attack_heli(defs)


static func _helipad(defs: Dictionary[String, EntityDef]) -> void:
	var pad := EntityDef.new()
	pad.id = "helipad"
	pad.display_name = "Helipad"
	pad.description = "Builds, parks and rearms one attack helicopter."
	pad.kind = EntityDef.Kind.BUILDING
	pad.category = EntityDef.Category.STRUCTURE
	pad.armor = EntityDef.Armor.STRUCTURE
	pad.cost = 1000
	pad.build_ticks = 12 * Rules.TICKS_PER_SECOND
	pad.produced_by = "construction_yard"
	pad.sight = 6
	pad.max_hp = 700
	pad.power = -30
	pad.footprint = Vector2i(3, 3)
	pad.requires = ["radar"]
	pad.docks = 1
	defs[pad.id] = pad


static func _attack_heli(defs: Dictionary[String, EntityDef]) -> void:
	var heli := EntityDef.new()
	heli.id = "attack_heli"
	heli.display_name = "Attack Helicopter"
	heli.names_by_faction = {"usa": "AH-64 Apache", "russia": "Ka-52 Alligator"}
	heli.description = (
		"Hovering tank hunter with 8 anti-armor missiles. Flies over obstacles;"
		+ " returns to its Helipad to rearm when empty."
	)
	heli.category = EntityDef.Category.AIRCRAFT
	heli.armor = EntityDef.Armor.AIR
	heli.cost = 1100
	heli.build_ticks = 12 * Rules.TICKS_PER_SECOND
	heli.produced_by = "helipad"
	heli.requires = ["helipad"]
	heli.max_hp = 260
	heli.speed = 170
	heli.hovers = true
	heli.max_ammo = 8
	heli.sight = 7
	heli.radius = 450
	heli.damage = 95
	heli.warhead = EntityDef.Warhead.MISSILE
	heli.weapon_range = 5000
	heli.reload_ticks = 18
	defs[heli.id] = heli
