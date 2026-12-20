## Live-tunable match numbers, all integers so the sim stays deterministic.
## The debug menu builds a slider per field. In multiplayer these become
## match settings agreed before the game starts.
class_name SimTuning
extends Resource

@export_range(1000, 20000) var starting_credits: int = 5000
@export_range(25, 400) var income_percent: int = 100
@export_range(25, 400) var build_speed_percent: int = 100
@export_range(25, 400) var damage_percent: int = 100
@export_range(0, 10) var ai_aggression: int = 5
@export_range(0, 3) var starting_units: int = 2
@export_range(0, 1) var oil_seeps: int = 0
## Enemy AI personality ("auto", "rush", "boom", "tech", "turtle").
var ai_personality: String = "auto"
## Optional per-player personality overrides (index -> personality id).
var ai_personalities: Array[String] = []
## AI difficulty ("easy", "normal", "hard", or "" to infer from ai_aggression).
var ai_difficulty: String = ""
## Optional per-player starting credits overrides (empty = use starting_credits for all).
var player_starting_credits: Array[int] = []
## Optional per-player allowed Rules def id lists (empty entry = unrestricted skirmish roster).
var player_allowed_defs: Array[Array] = []
