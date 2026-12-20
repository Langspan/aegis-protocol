## Loads deterministic integer unit and building definitions from JSON files under data/units/.
## Keeps Rules data-driven for modding while rejecting malformed files with clear error messages.
class_name RulesLoader
extends RefCounted

const UNITS_DIR := "res://data/units"
const ROSTER_FILES: Array[String] = [
	"shared.json",
	"usa.json",
	"russia.json",
	"iran.json",
	"poland.json",
	"ukraine.json",
	"china.json",
	"uk.json",
	"france.json",
	"germany.json",
	"turkey.json",
	"india.json",
	"north_korea.json",
	"belarus.json",
]

const KIND_MAP := {"unit": EntityDef.Kind.UNIT, "building": EntityDef.Kind.BUILDING}
const CATEGORY_MAP := {
	"structure": EntityDef.Category.STRUCTURE,
	"infantry": EntityDef.Category.INFANTRY,
	"vehicle": EntityDef.Category.VEHICLE,
	"aircraft": EntityDef.Category.AIRCRAFT,
}
const ARMOR_MAP := {
	"none": EntityDef.Armor.NONE,
	"light": EntityDef.Armor.LIGHT,
	"heavy": EntityDef.Armor.HEAVY,
	"structure": EntityDef.Armor.STRUCTURE,
	"air": EntityDef.Armor.AIR,
}
const WARHEAD_MAP := {
	"none": EntityDef.Warhead.NONE,
	"bullet": EntityDef.Warhead.BULLET,
	"armor_piercing": EntityDef.Warhead.ARMOR_PIERCING,
	"high_explosive": EntityDef.Warhead.HIGH_EXPLOSIVE,
	"missile": EntityDef.Warhead.MISSILE,
	"bomb": EntityDef.Warhead.BOMB,
}
const BOOL_FLAGS_CSV := (
	"is_harvester,is_engineer,is_demolition,is_infiltrator,gives_radar,"
	+ "hovers,stealth,is_repair_depot,is_kamikaze,is_super_bomber"
)
const INT_PROPS: Array[Array] = [
	["cost", 0],
	["max_hp", 1],
	["armor_value", 0],
	["speed", 0],
	["sight", 0],
	["power", -10000],
	["radius", 1],
	["max_ammo", 0],
	["docks", 0],
	["carry_capacity", 0],
	["batch_size", 1],
	["ew_radius", 0],
	["income_amount", 0],
	["income_ticks", 0],
]


## Loads the built-in roster files in deterministic order.
static func load_default() -> Dictionary:
	var paths: Array[String] = []
	for fname: String in ROSTER_FILES:
		paths.append("%s/%s" % [UNITS_DIR, fname])
	return load_files(paths)


## Loads and validates an ordered list of unit JSON files into integer EntityDef structures.
static func load_files(paths: Array[String]) -> Dictionary:
	var defs: Dictionary = {}
	var factions: Dictionary = {}
	var errs: Array[String] = []
	for path: String in paths:
		if not FileAccess.file_exists(path):
			errs.append("Unit data file not found: %s" % path)
			continue
		_parse_file_text(FileAccess.get_file_as_string(path), path, defs, factions, errs)
	return {"ok": errs.is_empty(), "error": "; ".join(errs), "defs": defs, "factions": factions}


## Parses and validates one JSON string against optional base defs (useful for tests and mods).
static func load_from_json(
	raw: String, source_name: String = "<memory>", base_defs: Dictionary = {}
) -> Dictionary:
	var defs: Dictionary = base_defs.duplicate()
	var factions: Dictionary = {}
	var errs: Array[String] = []
	_parse_file_text(raw, source_name, defs, factions, errs)
	return {"ok": errs.is_empty(), "error": "; ".join(errs), "defs": defs, "factions": factions}


static func _parse_file_text(
	raw: String, source: String, defs: Dictionary, factions: Dictionary, errs: Array[String]
) -> void:
	var parser := JSON.new()
	if parser.parse(raw) != OK:
		errs.append(
			(
				"Invalid JSON in %s (line %d): %s"
				% [source, parser.get_error_line(), parser.get_error_message()]
			)
		)
		return
	if not (parser.data is Dictionary):
		errs.append("Root JSON value in %s must be an object" % source)
		return
	var root := parser.data as Dictionary
	var file_faction := str(root.get("faction", ""))
	if root.has("faction_info"):
		_parse_faction_info(root["faction_info"], file_faction, source, factions, errs)
	if root.has("shared_names"):
		_apply_shared_names(root["shared_names"], file_faction, source, defs, errs)
	if root.has("shared_weapon_names"):
		_apply_shared_weapon_names(root["shared_weapon_names"], file_faction, source, defs, errs)
	if not root.has("units") or not (root["units"] is Array):
		errs.append("Missing 'units' array in %s" % source)
		return
	var units: Array = root["units"] as Array
	for idx: int in units.size():
		if not (units[idx] is Dictionary):
			errs.append("Unit #%d in %s must be an object" % [idx, source])
			continue
		_parse_unit(units[idx] as Dictionary, idx, file_faction, source, defs, errs)


static func _parse_faction_info(
	raw_v: Variant, file_faction: String, source: String, factions: Dictionary, errs: Array[String]
) -> void:
	if not (raw_v is Dictionary):
		errs.append("'faction_info' in %s must be an object" % source)
		return
	var raw := raw_v as Dictionary
	var fid := str(raw.get("id", file_faction))
	var fname := str(raw.get("name", ""))
	if fid == "" or fname == "":
		errs.append("'faction_info' in %s requires non-empty 'id' and 'name'" % source)
		return
	var replaces: Dictionary = {}
	if raw.get("replaces") is Dictionary:
		for k: Variant in raw["replaces"] as Dictionary:
			replaces[str(k)] = str((raw["replaces"] as Dictionary)[k])
	var excludes: Dictionary = {}
	if raw.get("excludes") is Array:
		for ex_v: Variant in raw["excludes"] as Array:
			excludes[str(ex_v)] = true
	for base_id: String in replaces:
		excludes[base_id] = true
	factions[fid] = {
		"id": fid,
		"name": fname,
		"base_faction": str(raw.get("base_faction", fid)),
		"skirmish": bool(raw.get("skirmish", false)),
		"replaces": replaces,
		"excludes": excludes,
	}


static func _apply_shared_names(
	raw_v: Variant, faction: String, source: String, defs: Dictionary, errs: Array[String]
) -> void:
	if not (raw_v is Dictionary) or faction == "":
		errs.append("'shared_names' in %s requires a faction and object map" % source)
		return
	var raw := raw_v as Dictionary
	for did_v: Variant in raw:
		var target := defs.get(str(did_v)) as EntityDef
		if target == null:
			errs.append("'shared_names' in %s references unknown def '%s'" % [source, str(did_v)])
		else:
			target.names_by_faction[faction] = str(raw[did_v])


static func _apply_shared_weapon_names(
	raw_v: Variant, faction: String, source: String, defs: Dictionary, errs: Array[String]
) -> void:
	if not (raw_v is Dictionary) or faction == "":
		errs.append("'shared_weapon_names' in %s requires a faction and object map" % source)
		return
	var raw := raw_v as Dictionary
	for did_v: Variant in raw:
		var target := defs.get(str(did_v)) as EntityDef
		if target == null:
			errs.append(
				"'shared_weapon_names' in %s references unknown def '%s'" % [source, str(did_v)]
			)
			continue
		if raw[did_v] is Dictionary:
			var wmap := raw[did_v] as Dictionary
			for widx_v: Variant in wmap:
				var wi := int(str(widx_v))
				if wi >= 0 and wi < target.weapons.size():
					target.weapons[wi].names_by_faction[faction] = str(wmap[widx_v])


static func _parse_unit(
	d: Dictionary,
	idx: int,
	file_faction: String,
	source: String,
	defs: Dictionary,
	errs: Array[String]
) -> void:
	var id := str(d.get("id", ""))
	if id == "":
		errs.append("Unit #%d in %s missing non-empty 'id'" % [idx, source])
		return
	if defs.has(id):
		errs.append("Duplicate unit id '%s' in %s" % [id, source])
		return
	var ctx := "'%s' in %s" % [id, source]
	var def := _init_def(d, id, file_faction, ctx, defs, errs)
	if def == null:
		return
	_apply_fields(def, d, file_faction, ctx, errs)
	_apply_weapons(def, d, ctx, errs)
	defs[id] = def


static func _init_def(
	d: Dictionary,
	id: String,
	file_faction: String,
	ctx: String,
	defs: Dictionary,
	errs: Array[String]
) -> EntityDef:
	var ext := str(d.get("extends", ""))
	if ext != "":
		var parent := defs.get(ext) as EntityDef
		if parent == null:
			errs.append("%s extends unknown def '%s'" % [ctx, ext])
			return null
		var clone := parent.duplicate_def()
		clone.id = id
		clone.base_def_id = ext
		clone.names_by_faction = {}
		clone.faction = file_faction
		return clone
	if str(d.get("display_name", "")) == "":
		errs.append("%s missing required 'display_name'" % ctx)
	if not d.has("max_hp"):
		errs.append("%s missing required 'max_hp'" % ctx)
	var def := EntityDef.new()
	def.id = id
	def.faction = file_faction
	return def


static func _apply_fields(
	def: EntityDef, d: Dictionary, file_faction: String, ctx: String, errs: Array[String]
) -> void:
	for sk: String in ["display_name", "description", "produced_by", "deploys_to", "free_unit"]:
		if d.has(sk):
			def.set(sk, str(d[sk]))
	if d.has("faction"):
		def.faction = str(d["faction"])
	elif def.faction == "" and file_faction != "":
		def.faction = file_faction
	if d.has("names_by_faction"):
		if d["names_by_faction"] is Dictionary:
			for k: Variant in d["names_by_faction"] as Dictionary:
				def.names_by_faction[str(k)] = str((d["names_by_faction"] as Dictionary)[k])
		else:
			errs.append("%s: 'names_by_faction' must be an object" % ctx)
	if d.has("kind"):
		def.kind = _parse_enum(d["kind"], KIND_MAP, def.kind, "kind", ctx, errs)
	if d.has("category"):
		def.category = _parse_enum(d["category"], CATEGORY_MAP, def.category, "category", ctx, errs)
	if d.has("armor"):
		def.armor = _parse_enum(d["armor"], ARMOR_MAP, def.armor, "armor", ctx, errs)
	if d.has("requires"):
		def.requires = _parse_string_array(d["requires"], "requires", ctx, errs)
	if d.has("build_ticks"):
		def.build_ticks = _parse_int(d, "build_ticks", def.build_ticks, 0, ctx, errs)
	elif d.has("build_seconds"):
		def.build_ticks = _parse_int(d, "build_seconds", 0, 0, ctx, errs) * Rules.TICKS_PER_SECOND
	for spec: Array in INT_PROPS:
		var key := str(spec[0])
		if d.has(key):
			def.set(key, _parse_int(d, key, int(def.get(key)), int(spec[1]), ctx, errs))
	for flag: String in BOOL_FLAGS_CSV.split(","):
		if d.has(flag):
			def.set(flag, bool(d[flag]))
	if d.has("footprint"):
		var fp: Variant = d["footprint"]
		if fp is Array and (fp as Array).size() == 2:
			var arr := fp as Array
			var fx := _parse_int({"x": arr[0]}, "x", 1, 1, ctx + ".footprint", errs)
			var fy := _parse_int({"y": arr[1]}, "y", 1, 1, ctx + ".footprint", errs)
			def.footprint = Vector2i(fx, fy)
		else:
			errs.append("%s: 'footprint' must be [w, h]" % ctx)


static func _apply_weapons(def: EntityDef, d: Dictionary, ctx: String, errs: Array[String]) -> void:
	if not d.has("weapons"):
		return
	if not (d["weapons"] is Array):
		errs.append("%s: 'weapons' must be an array" % ctx)
		return
	def.weapons.clear()
	def.damage = 0
	def.warhead = EntityDef.Warhead.NONE
	def.weapon_range = 0
	def.min_range = 0
	def.reload_ticks = 15
	def.splash = 0
	def.hits_ground = true
	def.hits_air = false
	var list := d["weapons"] as Array
	for wi: int in list.size():
		if not (list[wi] is Dictionary):
			errs.append("%s: weapon #%d must be an object" % [ctx, wi])
			continue
		def.add_weapon(_parse_weapon(list[wi] as Dictionary, "%s.weapons[%d]" % [ctx, wi], errs))


static func _parse_weapon(wd: Dictionary, ctx: String, errs: Array[String]) -> WeaponDef:
	var w := WeaponDef.new()
	w.name = str(wd.get("name", ""))
	if w.name == "":
		errs.append("%s: weapon missing 'name'" % ctx)
	if wd.has("names_by_faction"):
		if wd["names_by_faction"] is Dictionary:
			for k: Variant in wd["names_by_faction"] as Dictionary:
				w.names_by_faction[str(k)] = str((wd["names_by_faction"] as Dictionary)[k])
		else:
			errs.append("%s: 'names_by_faction' must be an object" % ctx)
	w.damage = _parse_int(wd, "damage", 0, 0, ctx, errs)
	w.penetration = _parse_int(wd, "penetration", 0, 0, ctx, errs)
	if wd.has("warhead"):
		w.warhead = _parse_enum(wd["warhead"], WARHEAD_MAP, w.warhead, "warhead", ctx, errs)
	else:
		errs.append("%s: weapon missing 'warhead'" % ctx)
	w.weapon_range = _parse_int(wd, "range" if wd.has("range") else "weapon_range", 0, 0, ctx, errs)
	w.min_range = _parse_int(wd, "min_range", 0, 0, ctx, errs)
	w.reload_ticks = _parse_int(wd, "reload_ticks", 15, 1, ctx, errs)
	w.burst = _parse_int(wd, "burst", 1, 1, ctx, errs)
	w.burst_ticks = _parse_int(wd, "burst_ticks", 0, 0, ctx, errs)
	w.aim_ticks = _parse_int(wd, "aim_ticks", 0, 0, ctx, errs)
	w.splash = _parse_int(wd, "splash", 0, 0, ctx, errs)
	w.hits_ground = bool(wd.get("hits_ground", true))
	w.hits_air = bool(wd.get("hits_air", false))
	w.suppression = _parse_int(wd, "suppression", 0, 0, ctx, errs)
	w.uses_ammo = bool(wd.get("uses_ammo", false))
	return w


static func _parse_int(
	d: Dictionary, key: String, fallback: int, min_val: int, ctx: String, errs: Array[String]
) -> int:
	if not d.has(key):
		return fallback
	var v: Variant = d[key]
	var iv := fallback
	if typeof(v) == TYPE_INT:
		iv = int(v)
	elif typeof(v) == TYPE_FLOAT:
		iv = int(v)
		if iv != v:
			errs.append("%s: '%s' must be a whole integer, got %s" % [ctx, key, str(v)])
			return fallback
	else:
		errs.append("%s: '%s' must be an integer, got %s" % [ctx, key, str(v)])
		return fallback
	if iv < min_val:
		errs.append("%s: '%s' must be >= %d, got %d" % [ctx, key, min_val, iv])
		return fallback
	return iv


static func _parse_enum(
	raw: Variant, mapping: Dictionary, fallback: int, key: String, ctx: String, errs: Array[String]
) -> int:
	var s := str(raw).to_lower()
	if mapping.has(s):
		return int(mapping[s])
	errs.append("%s: unknown %s '%s'" % [ctx, key, str(raw)])
	return fallback


static func _parse_string_array(
	raw: Variant, key: String, ctx: String, errs: Array[String]
) -> Array[String]:
	var out: Array[String] = []
	if not (raw is Array):
		errs.append("%s: '%s' must be an array" % [ctx, key])
		return out
	for v: Variant in raw as Array:
		out.append(str(v))
	return out
