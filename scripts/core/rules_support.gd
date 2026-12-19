## Repair Depot, Transport Helicopter and IFV transport stats, registered by Rules.
class_name RulesSupport
extends RefCounted


static func register(defs: Dictionary[String, EntityDef]) -> void:
	_repair_depot(defs)
	_transport_heli(defs)
	var ifv: EntityDef = defs.get("ifv")
	if ifv != null:
		ifv.carry_capacity = 1
		ifv.description = (
			"Fast autocannon vehicle that carries one infantry squad."
			+ " Right-click infantry to board; press D to unload."
		)


static func _repair_depot(defs: Dictionary[String, EntityDef]) -> void:
	var depot := EntityDef.new()
	depot.id = "repair_depot"
	depot.display_name = "Repair Depot"
	depot.description = "Repairs damaged friendly vehicles parked on or beside it for credits."
	depot.kind = EntityDef.Kind.BUILDING
	depot.category = EntityDef.Category.STRUCTURE
	depot.armor = EntityDef.Armor.STRUCTURE
	depot.cost = 1000
	depot.build_ticks = 12 * Rules.TICKS_PER_SECOND
	depot.produced_by = "construction_yard"
	depot.sight = 6
	depot.max_hp = 800
	depot.power = -30
	depot.footprint = Vector2i(3, 3)
	depot.requires = ["war_factory"]
	depot.is_repair_depot = true
	defs[depot.id] = depot


static func _transport_heli(defs: Dictionary[String, EntityDef]) -> void:
	var heli := EntityDef.new()
	heli.id = "transport_heli"
	heli.display_name = "Transport Helicopter"
	heli.names_by_faction = {"usa": "UH-60 Black Hawk", "russia": "Mi-8"}
	heli.description = (
		"Air transport that carries one infantry squad over any terrain."
		+ " Right-click infantry to board; press D to unload."
	)
	heli.category = EntityDef.Category.AIRCRAFT
	heli.armor = EntityDef.Armor.AIR
	heli.cost = 800
	heli.build_ticks = 10 * Rules.TICKS_PER_SECOND
	heli.produced_by = "helipad"
	heli.requires = ["helipad"]
	heli.max_hp = 300
	heli.speed = 180
	heli.hovers = true
	heli.max_ammo = 0
	heli.sight = 7
	heli.radius = 450
	heli.carry_capacity = 1
	defs[heli.id] = heli
