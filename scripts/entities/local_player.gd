extends CharacterBody3D
## Ground-up first-person controller built to eliminate mouse lockups.
## Uses _input() for mouse look (never blocked by Area3D picking or HUD labels),
## disables viewport physics_object_picking so nearby zombies never hijack input,
## and cleanly re-captures the mouse after scene transitions or focus changes.

const WALK_SPEED: float = 5.4
const SPRINT_SPEED: float = 8.4
const JUMP_VELOCITY: float = 5.0
const GRAVITY: float = 14.5

var current_weapon_id: String = ""
var is_alive: bool = true
var input_blocked: bool = false
var _chat_blocked: bool = false
var _pause_blocked: bool = false
var _terminal_blocked: bool = false
var _move_speed_mult: float = 1.0
var _last_server_weapon: String = ""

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
	# Critical fix: prevent Area3D zombie hitboxes from eating mouse motion/clicks
	var vp := get_viewport()
	if vp != null:
		vp.physics_object_picking = false
	_build_rig()
	GameEventBus.chat_focus_changed.connect(_on_chat_focus_changed)
	GameEventBus.terminal_focus_changed.connect(_on_terminal_focus_changed)
	GameEventBus.local_player_weapon_changed.emit(current_weapon_id)
	# Defer mouse capture until the scene transition settles
	call_deferred("_sync_input_lock")

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN:
		call_deferred("_sync_input_lock")

func _build_rig() -> void:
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

	var mount := Node3D.new()
	mount.name = "VisualMount"
	_camera.add_child(mount)

	_viewmodel = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.085, 0.105, 0.44)
	_viewmodel.mesh = box
	_viewmodel.position = Vector3(0.24, -0.22, -0.38)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.09, 0.09, 0.10)
	mat.metallic = 0.55
	mat.roughness = 0.42
	_viewmodel.material_override = mat
	mount.add_child(_viewmodel)

	_muzzle_light = OmniLight3D.new()
	_muzzle_light.name = "MuzzleSocket"
	_muzzle_light.position = Vector3(0.24, -0.18, -0.68)
	_muzzle_light.light_color = Color(1.0, 0.55, 0.24)
	_muzzle_light.light_energy = 0.0
	_muzzle_light.omni_range = 6.5
	mount.add_child(_muzzle_light)

func _on_chat_focus_changed(is_open: bool) -> void:
	_chat_blocked = is_open
	_sync_input_lock()

func _on_terminal_focus_changed(is_open: bool) -> void:
	_terminal_blocked = is_open
	_sync_input_lock()

func set_pause_blocked(paused: bool) -> void:
	_pause_blocked = paused
	_sync_input_lock()

func _sync_input_lock() -> void:
	input_blocked = _chat_blocked or _pause_blocked or _terminal_blocked
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if input_blocked else Input.MOUSE_MODE_CAPTURED

func set_alive_state(alive: bool) -> void:
	is_alive = alive

func set_move_speed_multiplier(mult: float) -> void:
	_move_speed_mult = clampf(mult, 0.5, 1.25)

func notify_server_snap(pos: Vector3) -> void:
	_last_sent_pos = pos

func apply_server_weapon(weapon_id: String) -> void:
	if weapon_id == "" or weapon_id == _last_server_weapon:
		return
	_last_server_weapon = weapon_id
	if ZServerCatalog.WEAPONS.has(weapon_id) and weapon_id != current_weapon_id:
		current_weapon_id = weapon_id
		GameEventBus.local_player_weapon_changed.emit(current_weapon_id)

func select_weapon(weapon_id: String) -> void:
	if not ZServerCatalog.WEAPONS.has(weapon_id) or weapon_id == current_weapon_id:
		return
	var w: Dictionary = ZServerCatalog.get_weapon(weapon_id)
	var unlocked: bool = ZServerCatalog.is_weapon_unlocked(
		weapon_id,
		ZServerClient.get_player_level(),
		ZServerClient.get_unlocked_weapons()
	)
	if not unlocked:
		GameEventBus.server_error_received.emit("%s unlocks at level %d." % [String(w.get("short", weapon_id)), int(w.get("unlock_level", 1))])
		return
	current_weapon_id = weapon_id
	GameEventBus.local_player_weapon_changed.emit(current_weapon_id)

func _input(event: InputEvent) -> void:
	if input_blocked:
		return

	# Re-capture mouse immediately on any left click if focus slipped
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
			return

	# Always process mouse look directly in _input so zombies/Area3Ds can never eat it.
	# Player can still look around while downed so the mouse never feels frozen.
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * AppConfig.mouse_sensitivity
		_pitch = clampf(_pitch - event.relative.y * AppConfig.mouse_sensitivity, -1.42, 1.42)
		rotation.y = _yaw
		if _head_pivot != null:
			_head_pivot.rotation.x = _pitch + _recoil_pitch
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F2:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
			return
		if not is_alive and event.is_action_pressed("respawn"):
			ZServerClient.send_command("/respawn")
			get_viewport().set_input_as_handled()
			return
		if is_alive and event.is_action_pressed("interact_crate"):
			if WorldSyncManager.claim_nearest_crate():
				get_viewport().set_input_as_handled()
			return
		for i in range(ZServerCatalog.WEAPON_ORDER.size()):
			if event.is_action_pressed("weapon_%d" % (i + 1)):
				select_weapon(ZServerCatalog.WEAPON_ORDER[i])
				return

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
		var spd: float = (SPRINT_SPEED if sprinting else WALK_SPEED) * _move_speed_mult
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

	# Throttled 20 Hz move_intent matching ZServer-Engine protocol v1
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
	if not is_alive:
		return
	var snap: Dictionary = WorldSyncManager.get_latest_snapshot()
	if bool(snap.get("safe_zone", false)):
		return
	var w: Dictionary = ZServerCatalog.get_weapon(current_weapon_id)
	# Small +15ms cushion prevents discrete 20Hz server tick jitter rejections on full-auto.
	_fire_cooldown = (float(w.get("fire_interval_ms", 200)) + 15.0) / 1000.0
	var max_range: float = float(w.get("max_range", 50.0))
	_recoil_pitch += float(w.get("recoil", 0.015))
	_viewmodel.position.z = -0.29
	if current_weapon_id != "COMBAT_KNIFE":
		_muzzle_light.light_energy = 4.0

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
		# ZServer-Engine validates fire cones and headshots against horizontal (y=0) entity vectors.
		var server_aim := Vector3(aim_dir.x, 0.0, aim_dir.z)
		server_aim = server_aim.normalized() if server_aim.length_squared() > 0.0001 else aim_dir
		ZServerClient.send_fire_intent(current_weapon_id, server_aim, target_id, claim_headshot)
