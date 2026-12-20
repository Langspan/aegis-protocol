## Armor ratings, realistic multi-weapon loadouts, and penetration math.
class_name RulesWeapons
extends RefCounted

## Warhead effectiveness by target class (separate from armor penetration).
## Armor order: NONE, LIGHT, HEAVY, STRUCTURE, AIR.
const WARHEAD_PROFILE := {
	EntityDef.Warhead.BULLET: [100, 100, 100, 100, 60],
	EntityDef.Warhead.ARMOR_PIERCING: [35, 100, 100, 70, 0],
	EntityDef.Warhead.HIGH_EXPLOSIVE: [90, 90, 90, 85, 100],
	EntityDef.Warhead.MISSILE: [30, 100, 100, 60, 100],
	EntityDef.Warhead.BOMB: [100, 100, 70, 100, 0],
}

const ARMOR_VALUES := {
	"construction_yard": 45,
	"power_plant": 35,
	"refinery": 35,
	"barracks": 35,
	"war_factory": 35,
	"radar": 35,
	"airfield": 35,
	"helipad": 35,
	"repair_depot": 35,
	"tech_center": 35,
	"wall": 55,
	"guard_turret": 60,
	"bunker": 75,
	"point_defense": 60,
	"sam_site": 60,
	"rifleman": 0,
	"rocket_soldier": 0,
	"aa_soldier": 0,
	"engineer": 0,
	"sniper": 0,
	"delta": 5,
	"spetsnaz": 5,
	"tanker": 35,
	"mcv": 60,
	"scout_car": 25,
	"ifv": 45,
	"abrams": 100,
	"t90m": 115,
	"pantsir": 30,
	"mshorad": 35,
	"rocket_artillery": 15,
	"howitzer": 30,
	"tos1": 80,
	"reaper": 5,
	"attack_heli": 20,
	"transport_heli": 15,
	"f35": 10,
	"su34": 25,
}


## Percent of base damage that gets through `armor_value` given `penetration`.
static func penetration_percent(penetration: int, armor_value: int) -> int:
	if armor_value <= 0 or penetration >= armor_value:
		return 100
	if penetration <= 0:
		return 0
	var ratio := Fx.div(penetration * 100, armor_value)
	if ratio < 20:
		return 0
	return Fx.div(ratio * ratio, 100)


## Final integer damage a weapon deals to `target` (0 if penetration is too low).
static func damage_for_weapon(
	weapon: WeaponDef, target: EntityDef, tuning_pct: int = 100, armor_bonus: int = 0
) -> int:
	var pen_pct := penetration_percent(weapon.penetration, target.armor_value + armor_bonus)
	if pen_pct <= 0:
		return 0
	var row: Array = WARHEAD_PROFILE.get(weapon.warhead, [100, 100, 100, 100, 100])
	var prof_pct: int = row[target.armor]
	if prof_pct <= 0:
		return 0
	var combined := Fx.div(pen_pct * prof_pct, 100)
	var amount := Fx.div(weapon.damage * combined * tuning_pct, 10000)
	return maxi(amount, 1) if combined >= 10 else amount


## Attaches armor values and realistic multi-weapon loadouts to every def in Rules.
static func attach(defs: Dictionary[String, EntityDef]) -> void:
	for id: String in defs:
		var def: EntityDef = defs[id]
		def.armor_value = int(ARMOR_VALUES.get(id, _default_armor(def)))
	_defenses(defs)
	_infantry(defs)
	_vehicles(defs)
	_aircraft(defs)
	for id: String in defs:
		var def: EntityDef = defs[id]
		if def.weapons.is_empty() and def.damage > 0 and def.weapon_range > 0:
			_fallback_weapon(def)


static func _default_armor(def: EntityDef) -> int:
	match def.armor:
		EntityDef.Armor.NONE:
			return 0
		EntityDef.Armor.LIGHT:
			return 30
		EntityDef.Armor.HEAVY:
			return 95
		EntityDef.Armor.STRUCTURE:
			return 50
		EntityDef.Armor.AIR:
			return 15
	return 0


static func _defenses(defs: Dictionary[String, EntityDef]) -> void:
	var turret: EntityDef = defs.get("guard_turret")
	if turret != null:
		var gun := _w(
			"57 mm Autocannon", 40, 110, EntityDef.Warhead.ARMOR_PIERCING, 6000, 20, 1, 0, 4, 60
		)
		_fnames(gun, "57 mm Mk 110", "57 mm AU-220M")
		var mg := _w("7.62 mm Coax MG", 6, 12, EntityDef.Warhead.BULLET, 5500, 16, 3, 2, 3, 60)
		_fnames(mg, "M240C 7.62 mm", "PKT 7.62 mm")
		_set_weapons(turret, [gun, mg])
	var bunker: EntityDef = defs.get("bunker")
	if bunker != null:
		var atgm := _w("ATGM Launcher", 95, 150, EntityDef.Warhead.MISSILE, 7500, 25, 1, 0, 5, 80)
		_fnames(atgm, "FGM-148 Javelin", "9M133 Kornet ATGM")
		var mg := _w("7.62 mm MG", 6, 12, EntityDef.Warhead.BULLET, 5500, 14, 3, 2, 3, 75)
		_fnames(mg, "M240B 7.62 mm", "PKP Pecheneg 7.62 mm")
		_set_weapons(bunker, [atgm, mg])
	var ciws: EntityDef = defs.get("point_defense")
	if ciws != null:
		var aa := _w(
			"Point Defense AA", 12, 45, EntityDef.Warhead.HIGH_EXPLOSIVE, 7000, 8, 3, 1, 2, 0
		)
		_fnames(aa, "20 mm M61A1 Vulcan", "9M331 Tor-M2 SAM")
		aa.hits_ground = false
		aa.hits_air = true
		_set_weapons(ciws, [aa])
	var sam: EntityDef = defs.get("sam_site")
	if sam != null:
		var missile := _w(
			"Long-Range SAM", 110, 140, EntityDef.Warhead.MISSILE, 14000, 28, 1, 0, 6, 0
		)
		_fnames(missile, "MIM-104 Patriot", "48N6 S-400 SAM")
		missile.hits_ground = false
		missile.hits_air = true
		_set_weapons(sam, [missile])


static func _infantry(defs: Dictionary[String, EntityDef]) -> void:
	var rifle: EntityDef = defs.get("rifleman")
	if rifle != null:
		var carbine := _w("Service Rifle", 4, 12, EntityDef.Warhead.BULLET, 4500, 12, 2, 2, 3, 40)
		_fnames(carbine, "M4A1 5.56 mm", "AK-12 5.45 mm")
		carbine.hits_air = true
		var lmg := _w("Squad LMG", 3, 14, EntityDef.Warhead.BULLET, 4800, 18, 3, 2, 4, 80)
		_fnames(lmg, "M249 SAW", "RPK-16 LMG")
		_set_weapons(rifle, [carbine, lmg])
	var rocket: EntityDef = defs.get("rocket_soldier")
	if rocket != null:
		var atgm := _w("ATGM", 55, 145, EntityDef.Warhead.MISSILE, 5500, 30, 1, 0, 6, 50)
		_fnames(atgm, "FGM-148 Javelin", "9M133 Kornet ATGM")
		atgm.hits_air = true
		var carbine := _w("Carbine", 3, 10, EntityDef.Warhead.BULLET, 3500, 16, 2, 2, 4, 20)
		_fnames(carbine, "M4 Carbine", "AKS-74U")
		_set_weapons(rocket, [atgm, carbine])
	var aa: EntityDef = defs.get("aa_soldier")
	if aa != null:
		var manpad := _w("MANPADS", 70, 90, EntityDef.Warhead.MISSILE, 7000, 40, 1, 0, 5, 0)
		_fnames(manpad, "FIM-92 Stinger", "9K38 Igla-S")
		manpad.hits_ground = false
		manpad.hits_air = true
		_set_weapons(aa, [manpad])
	var sniper: EntityDef = defs.get("sniper")
	if sniper != null:
		var bolt := _w("Sniper Rifle", 35, 22, EntityDef.Warhead.BULLET, 9500, 28, 1, 0, 5, 180)
		_fnames(bolt, "M2010 ESR .300 WM", "SV-98 7.62 mm")
		_set_weapons(sniper, [bolt])
	var delta: EntityDef = defs.get("delta")
	if delta != null:
		var carbine := _w("HK416 5.56 mm", 9, 16, EntityDef.Warhead.BULLET, 5000, 10, 3, 1, 2, 55)
		_set_weapons(delta, [carbine])
	var spetsnaz: EntityDef = defs.get("spetsnaz")
	if spetsnaz != null:
		var val := _w("AS Val 9x39 mm", 7, 18, EntityDef.Warhead.BULLET, 4500, 10, 3, 1, 2, 50)
		_set_weapons(spetsnaz, [val])


static func _vehicles(defs: Dictionary[String, EntityDef]) -> void:
	var scout: EntityDef = defs.get("scout_car")
	if scout != null:
		var hmg := _w("Heavy MG", 7, 28, EntityDef.Warhead.BULLET, 4500, 10, 3, 2, 3, 100)
		_fnames(hmg, "M2 .50 cal", "Kord 12.7 mm")
		_set_weapons(scout, [hmg])
	var ifv: EntityDef = defs.get("ifv")
	if ifv != null:
		var ac := _w("Autocannon", 9, 55, EntityDef.Warhead.HIGH_EXPLOSIVE, 5000, 12, 3, 2, 3, 115)
		_fnames(ac, "25 mm M242 Bushmaster", "2A42 30 mm")
		var coax := _w("Coaxial MG", 4, 12, EntityDef.Warhead.BULLET, 4500, 14, 3, 2, 3, 85)
		_fnames(coax, "M240C 7.62 mm", "PKT 7.62 mm")
		var atgm := _w("IFV ATGM", 55, 130, EntityDef.Warhead.MISSILE, 5500, 85, 1, 0, 12, 40)
		_fnames(atgm, "BGM-71 TOW", "9M117 Bastion ATGM")
		_set_weapons(ifv, [ac, coax, atgm])
	var abrams: EntityDef = defs.get("abrams")
	if abrams != null:
		var main := _w(
			"120 mm M256", 62, 130, EntityDef.Warhead.ARMOR_PIERCING, 5000, 20, 1, 0, 4, 90
		)
		var hmg := _w("M2 .50 cal", 6, 28, EntityDef.Warhead.BULLET, 4500, 15, 3, 2, 3, 100)
		_set_weapons(abrams, [main, hmg])
	var t90: EntityDef = defs.get("t90m")
	if t90 != null:
		var main := _w(
			"125 mm 2A46M-5", 84, 135, EntityDef.Warhead.ARMOR_PIERCING, 5000, 30, 1, 0, 5, 110
		)
		var hmg := _w("Kord 12.7 mm", 6, 28, EntityDef.Warhead.BULLET, 4500, 15, 3, 2, 3, 100)
		_set_weapons(t90, [main, hmg])
	var pantsir: EntityDef = defs.get("pantsir")
	if pantsir != null:
		var ac := _w("2A38M 30 mm", 8, 45, EntityDef.Warhead.HIGH_EXPLOSIVE, 6500, 10, 3, 1, 2, 95)
		ac.hits_air = true
		var sam := _w("57E6 SAM", 45, 90, EntityDef.Warhead.MISSILE, 8000, 42, 1, 0, 6, 0)
		sam.hits_ground = false
		sam.hits_air = true
		_set_weapons(pantsir, [ac, sam])
	var mshorad: EntityDef = defs.get("mshorad")
	if mshorad != null:
		var ac := _w("30 mm XM914", 8, 45, EntityDef.Warhead.HIGH_EXPLOSIVE, 7000, 10, 3, 1, 2, 95)
		ac.hits_air = true
		var sam := _w("FIM-92 Stinger Pod", 45, 90, EntityDef.Warhead.MISSILE, 8000, 42, 1, 0, 6, 0)
		sam.hits_ground = false
		sam.hits_air = true
		_set_weapons(mshorad, [ac, sam])
	_artillery(defs)


static func _artillery(defs: Dictionary[String, EntityDef]) -> void:
	var himars: EntityDef = defs.get("rocket_artillery")
	if himars != null:
		var m31 := _w(
			"M31 GMLRS 227 mm", 130, 85, EntityDef.Warhead.HIGH_EXPLOSIVE, 16000, 75, 1, 0, 10, 380
		)
		m31.min_range = 4000
		m31.splash = 1600
		_set_weapons(himars, [m31])
	var msta: EntityDef = defs.get("howitzer")
	if msta != null:
		var gun := _w(
			"2A64 152 mm Howitzer",
			140,
			80,
			EntityDef.Warhead.HIGH_EXPLOSIVE,
			15000,
			80,
			1,
			0,
			12,
			420
		)
		gun.min_range = 4000
		gun.splash = 2000
		_set_weapons(msta, [gun])
	var tos1: EntityDef = defs.get("tos1")
	if tos1 != null:
		var thermo := _w(
			"220 mm Thermobaric", 175, 65, EntityDef.Warhead.HIGH_EXPLOSIVE, 8000, 90, 1, 0, 10, 600
		)
		thermo.min_range = 3000
		thermo.splash = 3000
		_set_weapons(tos1, [thermo])


static func _aircraft(defs: Dictionary[String, EntityDef]) -> void:
	var reaper: EntityDef = defs.get("reaper")
	if reaper != null:
		var hellfire := _w(
			"AGM-114 Hellfire", 22, 130, EntityDef.Warhead.MISSILE, 4000, 18, 1, 0, 4, 70
		)
		_set_weapons(reaper, [hellfire])
	var heli: EntityDef = defs.get("attack_heli")
	if heli != null:
		var atgm := _w("ATGM", 95, 150, EntityDef.Warhead.MISSILE, 5000, 18, 1, 0, 4, 80)
		_fnames(atgm, "AGM-114L Hellfire", "9K121 Vikhr ATGM")
		atgm.uses_ammo = true
		var cannon := _w(
			"30 mm Cannon", 8, 40, EntityDef.Warhead.HIGH_EXPLOSIVE, 4500, 12, 3, 2, 3, 95
		)
		_fnames(cannon, "30 mm M230 Chain Gun", "30 mm 2A42")
		_set_weapons(heli, [atgm, cannon])
	var f35: EntityDef = defs.get("f35")
	if f35 != null:
		var bomb := _w("GBU-39 / JDAM", 220, 120, EntityDef.Warhead.BOMB, 1000, 1, 1, 0, 0, 500)
		bomb.splash = 1500
		bomb.uses_ammo = true
		_set_weapons(f35, [bomb])
	var su34: EntityDef = defs.get("su34")
	if su34 != null:
		var bomb := _w("FAB-500 UMPK", 160, 115, EntityDef.Warhead.BOMB, 1000, 1, 1, 0, 0, 450)
		bomb.splash = 1500
		bomb.uses_ammo = true
		_set_weapons(su34, [bomb])


static func _fallback_weapon(def: EntityDef) -> void:
	var pen := 100
	match def.warhead:
		EntityDef.Warhead.BULLET:
			pen = 15
		EntityDef.Warhead.HIGH_EXPLOSIVE:
			pen = 55
		EntityDef.Warhead.ARMOR_PIERCING, EntityDef.Warhead.MISSILE:
			pen = 130
		EntityDef.Warhead.BOMB:
			pen = 120
	var w := _w(def.display_name, def.damage, pen, def.warhead, def.weapon_range, def.reload_ticks)
	w.min_range = def.min_range
	w.splash = def.splash
	w.hits_ground = def.hits_ground
	w.hits_air = def.hits_air
	w.uses_ammo = def.max_ammo > 0
	def.add_weapon(w)


static func _set_weapons(def: EntityDef, list: Array[WeaponDef]) -> void:
	def.weapons.clear()
	for w: WeaponDef in list:
		def.add_weapon(w)


static func _fnames(w: WeaponDef, usa: String, russia: String) -> void:
	w.names_by_faction = {"usa": usa, "russia": russia}


static func _w(
	weapon_name: String,
	dmg: int,
	pen: int,
	warhead: EntityDef.Warhead,
	rng: int,
	reload: int,
	burst: int = 1,
	burst_ticks: int = 0,
	aim: int = 0,
	supp: int = 0
) -> WeaponDef:
	var w := WeaponDef.new()
	w.name = weapon_name
	w.damage = dmg
	w.penetration = pen
	w.warhead = warhead
	w.weapon_range = rng
	w.reload_ticks = reload
	w.burst = burst
	w.burst_ticks = burst_ticks
	w.aim_ticks = aim
	w.suppression = supp
	return w
