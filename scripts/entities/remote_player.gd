extends Node3D
## Pooled remote operator capsule with explicit sockets for future 3D models & animations.

var _target_pos: Vector3 = Vector3.ZERO
var _target_aim: Vector3 = Vector3.FORWARD
var _initialized: bool = false

var _visual_mount: Node3D
var _body_mat: StandardMaterial3D
var _name_label: Label3D
var _anim_bridge: AnimationBridge

func _ready() -> void:
	_build_capsule_placeholder()

func _build_capsule_placeholder() -> void:
	_visual_mount = Node3D.new()
	_visual_mount.name = "VisualMount"
	add_child(_visual_mount)

	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.38
	cap.height = 1.8
	body.mesh = cap
	body.position = Vector3(0, 0.9, 0)

	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(0.22, 0.62, 0.85)
	_body_mat.roughness = 0.55
	_body_mat.emission_enabled = true
	_body_mat.emission = Color(0.12, 0.45, 0.68)
	_body_mat.emission_energy_multiplier = 0.25
	body.material_override = _body_mat
	_visual_mount.add_child(body)

	var visor := MeshInstance3D.new()
	var vmesh := BoxMesh.new()
	vmesh.size = Vector3(0.42, 0.14, 0.22)
	visor.mesh = vmesh
	visor.position = Vector3(0, 1.5, -0.32)
	var vmat := StandardMaterial3D.new()
	vmat.albedo_color = Color(0.95, 0.97, 1.0)
	vmat.emission_enabled = true
	vmat.emission = Color(0.55, 0.85, 1.0)
	vmat.emission_energy_multiplier = 0.8
	visor.material_override = vmat
	_visual_mount.add_child(visor)

	_name_label = Label3D.new()
	_name_label.position = Vector3(0, 2.15, 0)
	_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_label.font_size = 34
	_name_label.outline_size = 8
	_name_label.modulate = Color(0.92, 0.95, 1.0)
	add_child(_name_label)

	_anim_bridge = AnimationBridge.new()
	_anim_bridge.name = "AnimationBridge"
	add_child(_anim_bridge)
	_anim_bridge.setup(_visual_mount, _body_mat)

func apply_snapshot(p: Dictionary, blend_factor: float) -> void:
	var pos_dict: Variant = p.get("position", {})
	if pos_dict is Dictionary:
		_target_pos = Vector3(float(pos_dict.get("x", 0.0)), float(pos_dict.get("y", 0.0)), float(pos_dict.get("z", 0.0)))
	var aim_dict: Variant = p.get("aim_dir", {})
	if aim_dict is Dictionary:
		_target_aim = Vector3(float(aim_dict.get("x", 0.0)), 0.0, float(aim_dict.get("z", -1.0))).normalized()

	var uname: String = String(p.get("username", "operator"))
	var hp: int = int(round(float(p.get("hp", 100.0))))
	var alive: bool = bool(p.get("alive", true))
	_name_label.text = "%s  %dHP" % [uname, hp] if alive else "%s  DOWN" % uname
	_body_mat.albedo_color = Color(0.22, 0.62, 0.85) if alive else Color(0.32, 0.34, 0.38)

	if not _initialized or blend_factor <= 0.001:
		global_position = _target_pos
		_initialized = true
	else:
		global_position = global_position.lerp(_target_pos, clampf(blend_factor, 0.0, 1.0))

	if is_inside_tree() and _target_aim.length_squared() > 0.01:
		look_at(global_position + _target_aim, Vector3.UP)
