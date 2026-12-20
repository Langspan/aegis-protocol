## Central registry for audio buses, sound paths, cooldowns, gain trims and radio keys.
class_name AudioCatalog
extends RefCounted

const BUS_MASTER := &"Master"
const BUS_MUSIC := &"Music"
const BUS_MUSIC_DUCK := &"MusicDuck"
const BUS_SFX := &"SFX"
const BUS_WEAPONS := &"Weapons"
const BUS_EXPLOSIONS := &"Explosions"
const BUS_AMBIENCE := &"Ambience"
const BUS_UI := &"UI"
const BUS_RADIO := &"Radio"
const BUS_UNIT_VOICE := &"UnitVoice"

const MIN_SLIDER_DB := -40.0
const MAX_SLIDER_DB := 0.0

const SLIDER_BUSES: Array[StringName] = [
	BUS_MASTER,
	BUS_MUSIC,
	BUS_SFX,
	BUS_WEAPONS,
	BUS_EXPLOSIONS,
	BUS_AMBIENCE,
	BUS_UI,
	BUS_RADIO,
	BUS_UNIT_VOICE,
]

const REQUIRED_BUSES: Array[StringName] = [
	BUS_MASTER,
	BUS_MUSIC,
	BUS_MUSIC_DUCK,
	BUS_SFX,
	BUS_WEAPONS,
	BUS_EXPLOSIONS,
	BUS_AMBIENCE,
	BUS_UI,
	BUS_RADIO,
	BUS_UNIT_VOICE,
]

const SOUNDS: Dictionary[String, String] = {
	"shot": "res://assets/sounds/shot_cannon.ogg",
	"shot_rifle": "res://assets/sounds/shot_rifle.ogg",
	"shot_mg": "res://assets/sounds/shot_mg.ogg",
	"explosion": "res://assets/sounds/explosion.ogg",
	"place": "res://assets/sounds/building_place.ogg",
	"click": "res://assets/sounds/ui_click.ogg",
	"ack": "res://assets/sounds/unit_ack.ogg",
	"complete": "res://assets/sounds/construction_complete.ogg",
	"jet": "res://assets/sounds/jet_roar.ogg",
	"missile": "res://assets/sounds/missile_launch.wav",
	"bomb": "res://assets/sounds/bomb_explosion.wav",
	"rotor": "res://assets/sounds/rotor_loop.wav",
	"alarm": "res://assets/sounds/alarm_warning.ogg",
	"music_menu": "res://assets/sounds/music_menu.ogg",
	"music_calm": "res://assets/sounds/music_calm.ogg",
	"music_combat": "res://assets/sounds/music_combat.ogg",
	"ambience_desert_wind": "res://assets/sounds/ambience_desert_wind.ogg",
	"ambience_temperate_wind": "res://assets/sounds/ambience_temperate_wind.ogg",
	"ambience_temperate_birds": "res://assets/sounds/ambience_temperate_birds.ogg",
	"ambience_distant_artillery": "res://assets/sounds/ambience_distant_artillery.ogg",
	"ambience_distant_small_arms": "res://assets/sounds/ambience_distant_small_arms.ogg",
	"radio_us_select": "res://assets/sounds/radio_us_select.ogg",
	"radio_us_move": "res://assets/sounds/radio_us_move.ogg",
	"radio_us_attack": "res://assets/sounds/radio_us_attack.ogg",
	"radio_ru_select": "res://assets/sounds/radio_ru_select.ogg",
	"radio_ru_move": "res://assets/sounds/radio_ru_move.ogg",
	"radio_ru_attack": "res://assets/sounds/radio_ru_attack.ogg",
	"radio_base_under_attack": "res://assets/sounds/radio_base_under_attack.ogg",
	"radio_construction_complete": "res://assets/sounds/radio_construction_complete.ogg",
	"radio_superweapon_alert": "res://assets/sounds/radio_superweapon_alert.ogg",
}

const BUS_BY_KEY: Dictionary[String, StringName] = {
	"shot": BUS_WEAPONS,
	"shot_rifle": BUS_WEAPONS,
	"shot_mg": BUS_WEAPONS,
	"missile": BUS_WEAPONS,
	"jet": BUS_WEAPONS,
	"rotor": BUS_WEAPONS,
	"explosion": BUS_EXPLOSIONS,
	"bomb": BUS_EXPLOSIONS,
	"place": BUS_UI,
	"click": BUS_UI,
	"ack": BUS_RADIO,
	"complete": BUS_RADIO,
	"alarm": BUS_RADIO,
	"music_menu": BUS_MUSIC_DUCK,
	"music_calm": BUS_MUSIC_DUCK,
	"music_combat": BUS_MUSIC_DUCK,
	"ambience_desert_wind": BUS_AMBIENCE,
	"ambience_temperate_wind": BUS_AMBIENCE,
	"ambience_temperate_birds": BUS_AMBIENCE,
	"ambience_distant_artillery": BUS_AMBIENCE,
	"ambience_distant_small_arms": BUS_AMBIENCE,
	"radio_us_select": BUS_RADIO,
	"radio_us_move": BUS_RADIO,
	"radio_us_attack": BUS_RADIO,
	"radio_ru_select": BUS_RADIO,
	"radio_ru_move": BUS_RADIO,
	"radio_ru_attack": BUS_RADIO,
	"radio_base_under_attack": BUS_RADIO,
	"radio_construction_complete": BUS_RADIO,
	"radio_superweapon_alert": BUS_RADIO,
}

const COOLDOWNS: Dictionary[String, float] = {
	"shot_rifle": 0.055,
	"shot_mg": 0.075,
	"shot": 0.080,
	"missile": 0.110,
	"explosion": 0.085,
	"bomb": 0.120,
	"jet": 0.450,
	"click": 0.040,
	"place": 0.080,
	"ack": 0.350,
	"complete": 1.000,
	"alarm": 3.000,
	"radio_ack": 0.350,
	"radio_base_under_attack": 10.000,
	"radio_construction_complete": 1.200,
	"radio_superweapon_alert": 3.500,
}

const BASE_DB_BY_KEY: Dictionary[String, float] = {
	"shot_rifle": -9.5,
	"shot_mg": -8.5,
	"shot": -6.5,
	"missile": -6.5,
	"explosion": -5.0,
	"bomb": -3.0,
	"jet": -7.5,
	"place": -6.0,
	"click": -7.5,
	"ack": -6.0,
	"complete": -5.0,
	"alarm": -4.0,
	"radio_us_select": -5.5,
	"radio_us_move": -5.0,
	"radio_us_attack": -4.5,
	"radio_ru_select": -5.5,
	"radio_ru_move": -5.0,
	"radio_ru_attack": -4.5,
	"radio_base_under_attack": -2.5,
	"radio_construction_complete": -4.0,
	"radio_superweapon_alert": -2.0,
}

const VOICE_DURATION_EST: Dictionary[String, float] = {
	"shot_rifle": 0.40,
	"shot_mg": 0.40,
	"shot": 0.65,
	"missile": 0.90,
	"explosion": 1.10,
	"bomb": 1.40,
	"jet": 1.80,
	"place": 0.45,
	"click": 0.12,
	"ack": 0.18,
	"complete": 0.50,
	"alarm": 1.40,
}


## Returns the resource path for a registered audio key, or "" if unknown.
static func path_for(key: String) -> String:
	return str(SOUNDS.get(key, ""))


## Returns the target AudioServer bus for a sound key.
static func bus_for(key: String) -> StringName:
	return BUS_BY_KEY.get(key, BUS_SFX) as StringName


## Returns the minimum seconds between consecutive triggers of `key`.
static func cooldown_for(key: String) -> float:
	return float(COOLDOWNS.get(key, 0.05))


## Returns the default clip gain trim in dB for `key`.
static func base_db_for(key: String) -> float:
	return float(BASE_DB_BY_KEY.get(key, -6.0))


## Returns estimated playback length in seconds for voice-cap accounting.
static func voice_duration_for(key: String) -> float:
	return float(VOICE_DURATION_EST.get(key, 0.45))


## Resolves the faction-specific radio acknowledgement sound key for select/move/attack.
static func radio_ack_key(faction: String, kind: String) -> String:
	var base := Rules.base_faction_of(faction)
	var prefix := "radio_ru" if (base == "russia" or base == "iran") else "radio_us"
	match kind:
		"select":
			return "%s_select" % prefix
		"attack":
			return "%s_attack" % prefix
		_:
			return "%s_move" % prefix


## Picks a distinct weapon sound key from warhead type and heavy-cannon flag.
static func weapon_key_for(warhead: EntityDef.Warhead, is_heavy: bool = false) -> String:
	match warhead:
		EntityDef.Warhead.MISSILE:
			return "missile"
		EntityDef.Warhead.BULLET:
			return "shot_mg" if is_heavy else "shot_rifle"
		_:
			return "shot"


## Returns a human-friendly slider label for an audio bus name.
static func bus_display_name(bus_name: StringName) -> String:
	if bus_name == BUS_UNIT_VOICE:
		return "Unit voices"
	return str(bus_name)


## Sets an audio bus volume in dB, muting cleanly at or below MIN_SLIDER_DB.
static func set_bus_db(bus_name: StringName, db: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	var clamped := clampf(db, MIN_SLIDER_DB, MAX_SLIDER_DB)
	var muted := clamped <= MIN_SLIDER_DB + 0.05
	AudioServer.set_bus_mute(idx, muted)
	if not muted:
		AudioServer.set_bus_volume_db(idx, clamped)


## Returns a bus's current volume in dB (or MIN_SLIDER_DB if muted/missing).
static func get_bus_db(bus_name: StringName) -> float:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1 or AudioServer.is_bus_mute(idx):
		return MIN_SLIDER_DB
	return clampf(AudioServer.get_bus_volume_db(idx), MIN_SLIDER_DB, MAX_SLIDER_DB)
