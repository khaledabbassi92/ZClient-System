extends CharacterBody3D
## First-person capsule rig with instant local responsiveness,
## throttled 20 Hz move_intent emission, and headshot-aware aim raycast.

const WALK_SPEED: float = 5.4
const SPRINT_SPEED: float = 8.4
const JUMP_VELOCITY: float = 5.0
const GRAVITY: float = 14.5

var current_weapon_id: String = ""
var is_alive: bool = true
var input_blocked: bool = false
var _chat_blocked: bool = false
var _pause_blocked: bool = false

var _yaw: float = 0.0
var _pitch: float = 0.0
var _fire_cooldown: float = 0.0
var _send_accum: float = 0.0
var _last_sent_pos: Vector3 = Vector3(999, 999, 999)
var _last_sent_aim: Vector3 = Vector3.ZERO
var _bob_time: float = 0.0
var _step_accum: float = 0.0
var _recoil_pitch: float = 0.0

var _camera: Camera3D
var _head_pivot: Node3D
var _muzzle_light: OmniLight3D
var _viewmodel: MeshInstance3D

func _ready() -> void:
	current_weapon_id = AppConfig.default_weapon_id
	_build_rig()
	GameEventBus.chat_focus_changed.connect(_on_chat_focus_changed)
	GameEventBus.local_player_weapon_changed.emit(current_weapon_id)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _build_rig() -> void:
	# Capsule body collision (never deleted when swapping visuals)
	var col := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.8
	col.shape = shape
	col.position = Vector3(0, 0.9, 0)
	add_child(col)

	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadSocket"
	_head_pivot.position = Vector3(0, 1.56, 0)
	add_child(_head_pivot)

	_camera = Camera3D.new()
	_camera.name = "FPCamera"
	_camera.fov = AppConfig.default_fov
	_camera.near = 0.05
	_head_pivot.add_child(_camera)

	# Placeholder block weapon rig inside VisualMount so real arms/guns drop right in
	var mount := Node3D.new()
	mount.name = "VisualMount"
	_camera.add_child(mount)

	_viewmodel = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.09, 0.11, 0.44)
	_viewmodel.mesh = box
	_viewmodel.position = Vector3(0.24, -0.22, -0.38)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.14, 0.16, 0.2)
	mat.metallic = 0.55
	mat.roughness = 0.42
	_viewmodel.material_override = mat
	mount.add_child(_viewmodel)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleSocket"
	_muzzle_light.position = Vector3(0.24, -0.18, -0.68)
	_muzzle_light.light_color = Color(1.0, 0.72, 0.32)
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 7.0
	mount.add_child(_muzzle_light)

func _on_chat_focus_changed(is_open: bool) -> void:
	_chat_blocked = is_open
	_sync_input_lock()

func set_pause_blocked(paused: bool) -> void:
	_pause_blocked = paused
	_sync_input_lock()

func _sync_input_lock() -> void:
	input_blocked = _chat_blocked or _pause_blocked
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if input_blocked else Input.MOUSE_MODE_CAPTURED

func set_alive_state(alive: bool) -> void:
	is_alive = alive

func select_weapon(weapon_id: String) -> void:
	if ZServerCatalog.WEAPONS.has(weapon_id) and weapon_id != current_weapon_id:
		current_weapon_id = weapon_id
		GameEventBus.local_player_weapon_changed.emit(current_weapon_id)

func _unhandled_input(event: InputEvent) -> void:
	if input_blocked:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		_yaw -= event.relative.x * AppConfig.mouse_sensitivity
		_pitch = clampf(_pitch - event.relative.y * AppConfig.mouse_sensitivity, -1.42, 1.42)
		rotation.y = _yaw
		_head_pivot.rotation.x = _pitch + _recoil_pitch

	for i in range(ZServerCatalog.WEAPON_ORDER.size()):
		if event.is_action_pressed("weapon_%d" % (i + 1)):
			select_weapon(ZServerCatalog.WEAPON_ORDER[i])

func _physics_process(delta: float) -> void:
	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)
	_recoil_pitch = lerpf(_recoil_pitch, 0.0, minf(1.0, delta * 14.0))
	_muzzle_light.light_energy = maxf(0.0, _muzzle_light.light_energy - delta * 26.0)
	_viewmodel.position.z = lerpf(_viewmodel.position.z, -0.38, minf(1.0, delta * 16.0))
	_head_pivot.rotation.x = _pitch + _recoil_pitch

	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	var sprinting: bool = false
	if is_alive and not input_blocked and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var inp: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		sprinting = Input.is_action_pressed("sprint") and inp.y < -0.1
		var spd: float = SPRINT_SPEED if sprinting else WALK_SPEED
		var move_dir: Vector3 = (transform.basis * Vector3(inp.x, 0.0, inp.y)).normalized()
		if move_dir.length_squared() > 0.001:
			velocity.x = move_dir.x * spd
			velocity.z = move_dir.z * spd
		else:
			velocity.x = move_toward(velocity.x, 0.0, spd * delta * 10.0)
			velocity.z = move_toward(velocity.z, 0.0, spd * delta * 10.0)

		if Input.is_action_just_pressed("jump") and is_on_floor():
			velocity.y = JUMP_VELOCITY

		if Input.is_action_pressed("fire") and _fire_cooldown <= 0.0:
			_fire_weapon()
	else:
		velocity.x = move_toward(velocity.x, 0.0, 22.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 22.0 * delta)

	move_and_slide()

	# Simple camera bob & footstep audio triggers
	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horiz_speed > 0.6:
		_bob_time += delta * (12.5 if sprinting else 8.8)
		_head_pivot.position.y = 1.56 + sin(_bob_time) * (0.045 if sprinting else 0.025)
		_step_accum += delta * horiz_speed
		if _step_accum >= (2.15 if sprinting else 1.85):
			_step_accum = 0.0
			GameEventBus.local_player_stepped.emit(sprinting)
	else:
		_head_pivot.position.y = lerpf(_head_pivot.position.y, 1.56, minf(1.0, delta * 10.0))

	# Throttled 20 Hz network emit — skips redundant packets when stationary
	_send_accum += delta
	var interval: float = 1.0 / maxf(1.0, AppConfig.move_send_hz)
	if _send_accum >= interval:
		_send_accum = 0.0
		var aim_dir: Vector3 = -_camera.global_transform.basis.z.normalized()
		if is_alive and (global_position.distance_squared_to(_last_sent_pos) > 0.0009 or aim_dir.dot(_last_sent_aim) < 0.9992):
			_last_sent_pos = global_position
			_last_sent_aim = aim_dir
			ZServerClient.send_move_intent(global_position, aim_dir)

func _fire_weapon() -> void:
	var w: Dictionary = ZServerCatalog.get_weapon(current_weapon_id)
	_fire_cooldown = float(w.get("fire_interval_ms", 200)) / 1000.0
	var max_range: float = float(w.get("max_range", 50.0))
	_recoil_pitch += float(w.get("recoil", 0.015))
	_viewmodel.position.z = -0.29
	if current_weapon_id != "COMBAT_KNIFE":
		_muzzle_light.light_energy = 4.2

	var origin: Vector3 = _camera.global_position
	var aim_dir: Vector3 = -_camera.global_transform.basis.z.normalized()
	var query := PhysicsRayQueryParameters3D.create(origin, origin + aim_dir * max_range)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	query.exclude = [get_rid()]

	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	var target_id: int = 0
	var claim_headshot: bool = false

	if not hit.is_empty():
		var col: Object = hit.get("collider")
		if col is Node:
			if col.has_meta("entity_id"):
				target_id = int(col.get_meta("entity_id"))
			if col.has_meta("hit_zone") and String(col.get_meta("hit_zone")) == "head":
				claim_headshot = true

	GameEventBus.local_player_fired.emit(current_weapon_id, _muzzle_light.global_position)
	if target_id > 0:
		ZServerClient.send_fire_intent(current_weapon_id, aim_dir, target_id, claim_headshot)
