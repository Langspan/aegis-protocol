## View-side silhouette exaggeration for vehicles so classes (MBT, IFV, AA, artillery,
## rocket launchers) read distinctly from the 40 m strategic RTS camera without altering sim stats.
class_name VehicleSilhouettes
extends RefCounted

static var _role_mats: Dictionary[String, StandardMaterial3D] = {}
static var _role_meshes: Dictionary[String, Mesh] = {}


## Releases cached role silhouette materials and meshes (called from TeamVisuals.clear_cache).
static func clear_cache() -> void:
	_role_mats.clear()
	_role_meshes.clear()


## Attaches a strategic-zoom (>= 22 m) role silhouette cue for specialist infantry squads.
static func attach_infantry_role(soldier: Node3D, def_id: String) -> void:
	if def_id == "rifleman" or soldier.get_node_or_null("RoleCue") != null:
		return
	var cue := MeshInstance3D.new()
	cue.name = "RoleCue"
	cue.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# WHY: show role silhouette boost only from 22 m+ so close-up hero soldiers stay realistic.
	cue.visibility_range_begin = 22.0
	cue.visibility_range_end = 220.0
	match def_id:
		"rocket_soldier":
			cue.mesh = _role_mesh("rocket", "cyl", Vector3(0.095, 1.35, 0.0))
			cue.rotation = Vector3(PI * 0.5, 0.0, 0.0)
			cue.position = Vector3(0.24, 1.38, 0.18)
			cue.material_override = _role_material("rocket", Color(0.56, 0.48, 0.22))
		"aa_soldier":
			cue.mesh = _role_mesh("aa", "cyl", Vector3(0.09, 1.45, 0.0))
			cue.rotation = Vector3(0.72, 0.0, 0.0)
			cue.position = Vector3(0.24, 1.56, 0.14)
			cue.material_override = _role_material("aa", Color(0.78, 0.80, 0.74))
		"sniper":
			cue.mesh = _role_mesh("sniper", "box", Vector3(0.08, 0.09, 1.65))
			cue.position = Vector3(0.16, 1.12, 0.58)
			cue.material_override = _role_material("sniper", Color(0.14, 0.15, 0.14))
		"engineer":
			cue.mesh = _role_mesh("engineer", "box", Vector3(0.46, 0.48, 0.30))
			cue.position = Vector3(0.0, 1.24, -0.26)
			cue.material_override = _role_material("engineer", Color(0.95, 0.74, 0.14))
		"delta", "spetsnaz":
			cue.mesh = _role_mesh("commando", "box", Vector3(0.52, 0.44, 0.32))
			cue.position = Vector3(0.0, 1.24, -0.24)
			cue.material_override = _role_material("commando", Color(0.16, 0.18, 0.20))
		_:
			cue.free()
			return
	soldier.add_child(cue)


static func _role_mesh(key: String, kind: String, dims: Vector3) -> Mesh:
	if not _role_meshes.has(key):
		if kind == "cyl":
			var cyl := CylinderMesh.new()
			cyl.top_radius = dims.x
			cyl.bottom_radius = dims.x
			cyl.height = dims.y
			_role_meshes[key] = cyl
		else:
			var bx := BoxMesh.new()
			bx.size = dims
			_role_meshes[key] = bx
	return _role_meshes[key]


static func _role_material(key: String, col: Color) -> StandardMaterial3D:
	if not _role_mats.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = col
		mat.roughness = 0.68
		_role_mats[key] = mat
	return _role_mats[key]


## Exaggerates turret, gun, launcher and radar proportions in the view only.
static func tune(veh: Node3D, def_id: String) -> void:
	match def_id:
		"abrams", "t90m":
			_scale_parts(veh, "Hull", Vector3(1.06, 1.0, 1.04))
			_scale_parts(veh, "Gun", Vector3(1.32, 1.32, 1.28))
		"ifv":
			veh.scale *= Vector3(0.84, 1.12, 0.88)
			_scale_parts(veh, "Turret", Vector3(0.76, 0.88, 0.78))
			_scale_parts(veh, "Gun", Vector3(1.15, 1.15, 0.48))
			_attach_ifv_kit(veh)
		"pantsir":
			_scale_parts(veh, "Turret", Vector3(1.16, 1.28, 1.16))
			_attach_aa_kit(veh, false, 1.42, -0.65, 1.85)
		"mshorad":
			_scale_parts(veh, "Gun", Vector3(0.82, 0.82, 0.48))
			_scale_parts(veh, "Turret", Vector3(1.14, 1.20, 1.12))
			_attach_aa_kit(veh, true, 1.02, -0.55, 1.65)
		"howitzer":
			_scale_parts(veh, "Turret", Vector3(1.16, 1.28, 1.20))
			_scale_parts(veh, "Gun", Vector3(1.30, 1.30, 1.34))
			_tilt_guns(veh, -0.22)
		"rocket_artillery":
			_scale_parts(veh, "Turret", Vector3(1.26, 1.34, 1.26))
			_tilt_guns(veh, -0.38)
		"tos1":
			veh.scale.x *= 1.18
			_scale_parts(veh, "Turret", Vector3(1.40, 1.38, 1.16))
			_tilt_guns(veh, -0.28)


static func _scale_parts(root: Node3D, node_name: String, factor: Vector3) -> void:
	for n: Node in root.find_children(node_name, "Node3D", true, false):
		var part := n as Node3D
		if part != null:
			part.scale *= factor


static func _tilt_guns(veh: Node3D, pitch: float) -> void:
	for g: Node in veh.find_children("Gun", "Node3D", true, false):
		(g as Node3D).rotation.x = pitch


static func _local_mesh_aabb(node: Node3D) -> AABB:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return (node as MeshInstance3D).mesh.get_aabb()
	var merged := AABB()
	var found := false
	for ch: Node in node.get_children():
		var mi := ch as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var b := mi.transform * mi.mesh.get_aabb()
		merged = b if not found else merged.merge(b)
		found = true
	return merged if found else AABB(Vector3(-0.6, 0.0, -0.7), Vector3(1.2, 0.9, 1.4))


static func _attach_ifv_kit(veh: Node3D) -> void:
	# WHY: skip raw box stand-ins when the upgraded IFV GLB already ships a real TOW pod & hatches.
	if veh.find_child("IfvAtgmPod", true, false) != null:
		return
	var pod_mat := ModelLibrary.flat(Color(0.26, 0.29, 0.23))
	var hatch_mat := ModelLibrary.flat(Color(0.38, 0.39, 0.34))
	for n: Node in veh.find_children("Turret", "Node3D", true, false):
		var turret := n as Node3D
		if turret == null:
			continue
		# WHY: anchor to turret cheek height (not AABB top, which includes tall thin antennas).
		var tow := MeshInstance3D.new()
		tow.name = "IfvAtgmPod"
		var tow_mesh := BoxMesh.new()
		tow_mesh.size = Vector3(0.46, 0.44, 1.08)
		tow.mesh = tow_mesh
		tow.position = Vector3(0.92, 0.42, 0.06)
		tow.rotation.x = -0.14
		tow.material_override = pod_mat
		turret.add_child(tow)
	for h: Node in veh.find_children("Hull", "Node3D", true, false):
		var hull := h as Node3D
		if hull == null:
			continue
		var hbox := _local_mesh_aabb(hull)
		var hc := hbox.get_center()
		var hw := clampf(hbox.size.x * 0.26, 0.22, 0.55)
		var hl := clampf(hbox.size.z * 0.24, 0.38, 0.92)
		var rz := hbox.position.z + hbox.size.z * 0.24
		for sx: float in [-1.0, 1.0]:
			var hatch := MeshInstance3D.new()
			var hm := BoxMesh.new()
			hm.size = Vector3(hw, 0.10, hl)
			hatch.mesh = hm
			hatch.position = Vector3(hc.x + sx * hbox.size.x * 0.20, hbox.end.y + 0.03, rz)
			hatch.material_override = hatch_mat
			hull.add_child(hatch)


static func _attach_aa_kit(
	veh: Node3D, with_pods: bool, roof_y: float, rear_z: float, bar_w: float
) -> void:
	# WHY: skip raw box stand-ins when the upgraded AA GLB already ships a real modeled radar bar.
	if veh.find_child("AaRadarBar", true, false) != null:
		return
	var radar_mat := ModelLibrary.flat(Color(0.84, 0.85, 0.80))
	var post_mat := ModelLibrary.flat(Color(0.26, 0.28, 0.27))
	var pod_mat := ModelLibrary.flat(Color(0.22, 0.26, 0.21))
	for n: Node in veh.find_children("Turret", "Node3D", true, false):
		var turret := n as Node3D
		if turret == null:
			continue
		var post_h := 0.46
		var bar_h := clampf(bar_w * 0.18, 0.22, 0.34)
		var mast := Node3D.new()
		mast.name = "AaRadarBar"
		mast.position = Vector3(0.0, roof_y, rear_z)
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.08
		cyl.bottom_radius = 0.10
		cyl.height = post_h
		post.mesh = cyl
		post.position.y = post_h * 0.5
		post.material_override = post_mat
		mast.add_child(post)
		var bar := MeshInstance3D.new()
		var bar_mesh := BoxMesh.new()
		bar_mesh.size = Vector3(bar_w, bar_h, bar_h * 0.62)
		bar.mesh = bar_mesh
		bar.position.y = post_h + bar_h * 0.40
		bar.material_override = radar_mat
		mast.add_child(bar)
		turret.add_child(mast)
		if with_pods:
			for side: float in [-1.04, 1.04]:
				var pod := MeshInstance3D.new()
				var pod_mesh := BoxMesh.new()
				pod_mesh.size = Vector3(0.54, 0.56, 1.38)
				pod.mesh = pod_mesh
				pod.position = Vector3(side, 0.54, -0.08)
				pod.rotation.x = -0.32
				pod.material_override = pod_mat
				turret.add_child(pod)
