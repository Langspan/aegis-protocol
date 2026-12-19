## Standalone vehicle prefab root: applies shared PBR materials and LOD visibility ranges.
class_name VehiclePrefab
extends Node3D

@export var role: String = ""


func _ready() -> void:
	if role != "":
		VehicleMaterials.setup_prefab(self, role)
