## Per-weapon runtime combat state for one Entity. Plain integer data.
class_name WeaponState
extends RefCounted

var target_id: int = -1
var cooldown: int = 0
var burst_left: int = 0
var aim_left: int = 0
