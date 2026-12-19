extends Node3D
## Procedural Quarantine Yard 04 test arena.
## High-contrast silhouettes, exponential horror fog, and simple cover blocks
## for immediate multiplayer capsule testing.

var _flicker_lights: Array[OmniLight3D] = []
var _flicker_time: float = 0.0

func _ready() -> void:
	_setup_environment()
	_build_floor_and_bounds()
	_build_cover_blocks()
	_build_lights()

func _setup_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.025, 0.03, 0.04)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.11, 0.14, 0.19)
	env.ambient_light_energy = 0.65
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.06, 0.08)
	env.fog_density = 0.032
	env.tonemap_mode = Environment.TONE_MAPPER_ACES

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

func _build_floor_and_bounds() -> void:
	# 64m x 64m containment concrete floor with crisp tactical grid shader-free contrast
	_add_static_box(Vector3(0, -0.5, 0), Vector3(64, 1, 64), Color(0.09, 0.10, 0.12))

	# Subtle grid markers every 8 meters for visual velocity feedback
	var line_mat := StandardMaterial3D.new()
	line_mat.albedo_color = Color(0.16, 0.19, 0.24)
	for i in range(-3, 4):
		var pos: float = float(i) * 8.0
		var mx := MeshInstance3D.new()
		var bx := BoxMesh.new()
		bx.size = Vector3(62, 0.015, 0.08)
		mx.mesh = bx
		mx.position = Vector3(0, 0.008, pos)
		mx.material_override = line_mat
		add_child(mx)

		var mz := MeshInstance3D.new()
		var bz := BoxMesh.new()
		bz.size = Vector3(0.08, 0.015, 62)
		mz.mesh = bz
		mz.position = Vector3(pos, 0.008, 0)
		mz.material_override = line_mat
		add_child(mz)

	# Perimeter containment walls
	var wall_col := Color(0.065, 0.072, 0.09)
	_add_static_box(Vector3(0, 2.5, -32), Vector3(66, 5, 1.5), wall_col)
	_add_static_box(Vector3(0, 2.5, 32), Vector3(66, 5, 1.5), wall_col)
	_add_static_box(Vector3(-32, 2.5, 0), Vector3(1.5, 5, 66), wall_col)
	_add_static_box(Vector3(32, 2.5, 0), Vector3(1.5, 5, 66), wall_col)

func _build_cover_blocks() -> void:
	var col := Color(0.14, 0.15, 0.18)
	var positions: Array[Vector3] = [
		Vector3(-9, 1.0, -8),
		Vector3(10, 1.0, -7),
		Vector3(-12, 1.0, 9),
		Vector3(11, 1.0, 10),
		Vector3(0, 0.75, -16),
		Vector3(0, 0.75, 15),
	]
	for p in positions:
		_add_static_box(p, Vector3(4.2, p.y * 2.0, 1.3), col)

func _build_lights() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -32, 0)
	sun.light_color = Color(0.62, 0.72, 0.88)
	sun.light_energy = 0.55
	sun.shadow_enabled = true
	add_child(sun)

	var beacons: Array[Vector3] = [
		Vector3(-14, 4.8, -14),
		Vector3(14, 4.8, -14),
		Vector3(-14, 4.8, 14),
		Vector3(14, 4.8, 14),
		Vector3(0, 5.2, 0),
	]
	for i in range(beacons.size()):
		var l := OmniLight3D.new()
		l.position = beacons[i]
		l.light_color = Color(0.95, 0.22, 0.16) if i < 4 else Color(0.92, 0.84, 0.72)
		l.light_energy = 1.9 if i < 4 else 1.4
		l.omni_range = 18.0
		add_child(l)
		_flicker_lights.append(l)

func _process(delta: float) -> void:
	_flicker_time += delta
	for i in range(_flicker_lights.size()):
		var l: OmniLight3D = _flicker_lights[i]
		if i == 0 or i == 3:
			var wave: float = sin(_flicker_time * (5.2 + i * 2.1)) * cos(_flicker_time * 13.7)
			l.light_energy = 0.35 if wave > 0.78 else 1.9
		elif i == 4:
			l.light_energy = 1.35 + sin(_flicker_time * 2.4) * 0.12

func _add_static_box(center: Vector3, size: Vector3, color: Color) -> void:
	var body := StaticBody3D.new()
	body.position = center
	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh_inst.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.88
	mesh_inst.material_override = mat
	body.add_child(mesh_inst)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	add_child(body)
