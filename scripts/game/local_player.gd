class_name LocalPlayer
extends Node3D
## The player you control.
##
## Movement is PREDICTED: it is applied locally at once (zero input lag) and the resulting
## position is sent to the server ~15x/s, only when it changed. The server validates it. If the
## server disagrees for long enough (it ignored us), the Reconciler resyncs us instead of letting
## us wander off in a private universe. Shooting picks a target locally and sends one small
## message per shot; the server decides whether it hit.

signal shot(from: Vector3, to: Vector3)

var avatar: Avatar
var rig: Node3D
var cam: Camera3D
var flashlight: SpotLight3D
var input_enabled: bool = true
var yaw: float = 0.0
var pitch: float = -0.2
var velocity: Vector3 = Vector3.ZERO
var weapon_id: String = "MK18_CARBINE"
var reconciler: Reconciler = Reconciler.new()

# scripted input (automated tests / bots): bypasses keyboard & mouse, same code path otherwise
var scripted: bool = false
var scripted_move: Vector2 = Vector2.ZERO
var scripted_fire: bool = false

var _weapon_cd: float = 0.0
var _send_acc: float = 0.0
var _last_sent_pos: Vector3 = Vector3(1e9, 0, 0)
var _last_sent_aim: Vector3 = Vector3.ZERO
var _dirty: bool = false
var _synced: bool = false
var _last_tick: int = -1
var _step_dist: float = 0.0
var _smooth_to: Variant = null
var _was_alive: bool = true
var _weapon_list: Array = []

func _ready() -> void:
	avatar = Avatar.new()
	add_child(avatar)
	avatar.setup_player(Session.username, Session.account_id, true)
	rig = Node3D.new()
	rig.position = Vector3(0, 1.7, 0)
	add_child(rig)
	cam = Camera3D.new()
	cam.position = Vector3(0.95, 0.45, 4.7)
	cam.fov = 72.0
	cam.far = 220.0
	cam.current = true
	rig.add_child(cam)
	flashlight = SpotLight3D.new()
	flashlight.position = Vector3(0.95, 0.1, 3.0)
	flashlight.spot_range = 45.0
	flashlight.spot_angle = 30.0
	flashlight.spot_attenuation = 0.8
	flashlight.light_energy = 3.2
	flashlight.light_color = Color(1.0, 0.93, 0.8)
	flashlight.shadow_enabled = false
	rig.add_child(flashlight)
	_refresh_weapons()
	Bus.authenticated.connect(func(_m): _synced = false)

func _refresh_weapons() -> void:
	_weapon_list = Session.unlocked_weapons().duplicate()
	var eq := Session.equipped_weapon()
	weapon_id = eq if eq in _weapon_list else (_weapon_list[0] if not _weapon_list.is_empty() else "MK18_CARBINE")

func weapon_list() -> Array:
	return _weapon_list

func forward_flat() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))

func right_flat() -> Vector3:
	return Vector3(cos(yaw), 0.0, -sin(yaw))

func _unhandled_input(event: InputEvent) -> void:
	if scripted or not input_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * Cfg.mouse_sens
		pitch = clampf(pitch - event.relative.y * Cfg.mouse_sens, -1.1, 0.5)
	elif event.is_action_pressed("flashlight"):
		flashlight.visible = not flashlight.visible
		HorrorAudio.play_ui("ui_click", -10.0)
	else:
		for i in range(_weapon_list.size()):
			if i < 5 and event.is_action_pressed("weapon_%d" % (i + 1)):
				weapon_id = _weapon_list[i]
				HorrorAudio.play_ui("ui_click", -8.0)
				Bus.toast.emit("Weapon: " + str(Session.weapon_info(weapon_id).get("display_name", weapon_id)), "info")

func _process(dt: float) -> void:
	var me: EntState = WorldSync.me
	var alive := me.alive if me != null else true
	if me != null:
		if not _synced or (alive and not _was_alive):
			global_position = me.pos           # first sync / revive: trust the server
			velocity = Vector3.ZERO
			reconciler.clear_history()
			_synced = true
		_was_alive = alive

	var can_act := alive and input_enabled and Net.is_online() and _synced
	var move_in := Vector2.ZERO
	var sprint := false
	if can_act:
		if scripted:
			move_in = scripted_move
		else:
			move_in = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
			sprint = Input.is_action_pressed("sprint")
	var desired := (right_flat() * move_in.x + forward_flat() * -move_in.y)
	if desired.length_squared() > 1.0:
		desired = desired.normalized()
	var speed := Cfg.sprint_speed if sprint else Cfg.walk_speed
	velocity = velocity.move_toward(desired * speed, 48.0 * dt)
	var step := velocity * dt
	global_position += step
	if _smooth_to != null:
		global_position = global_position.lerp(_smooth_to, clampf(dt * 9.0, 0.0, 1.0))
		if global_position.distance_to(_smooth_to) < 0.1:
			_smooth_to = null
	if me != null:
		global_position.y = me.pos.y

	# footsteps by distance walked (not by timer): they match what you see
	_step_dist += step.length()
	var stride := 3.3 if sprint else 2.5
	if _step_dist >= stride:
		_step_dist = 0.0
		if velocity.length() > 1.0:
			HorrorAudio.play_step()

	# presentation
	rotation = Vector3.ZERO
	avatar.drive_local(velocity.length(), yaw, dt, alive)
	rig.rotation = Vector3(pitch, yaw, 0.0)

	_reconcile()
	_send_updates(dt, alive)
	_handle_fire(dt, can_act)

func _reconcile() -> void:
	var s: Snap = WorldSync.latest
	var me: EntState = WorldSync.me
	if s == null or me == null or s.tick == _last_tick:
		return
	_last_tick = s.tick
	var action := reconciler.evaluate(me.pos, float(Time.get_ticks_msec()), Net.rtt_ms, global_position, me.alive)
	if action == Reconciler.Action.HARD:
		global_position = reconciler.corrected_pos
		velocity = Vector3.ZERO
		_smooth_to = null
		WorldSync.reconcile_count += 1
	elif action == Reconciler.Action.SMOOTH:
		_smooth_to = reconciler.corrected_pos
		WorldSync.reconcile_count += 1

func _send_updates(dt: float, alive: bool) -> void:
	if not alive or not Net.is_online() or not _synced:
		return
	var aim := forward_flat()
	if global_position.distance_to(_last_sent_pos) > Cfg.move_epsilon \
			or aim.angle_to(_last_sent_aim) > deg_to_rad(Cfg.aim_epsilon_deg):
		_dirty = true
	_send_acc += dt
	if _dirty and _send_acc >= 1.0 / Cfg.move_send_hz:
		if Net.send_move(global_position, aim):
			_send_acc = 0.0
			_dirty = false
			_last_sent_pos = global_position
			_last_sent_aim = aim
			reconciler.record(float(Time.get_ticks_msec()), global_position)
		else:
			_send_acc = 1.0 / Cfg.move_send_hz   # budget exhausted: retry next frame, latest data

func _handle_fire(dt: float, can_act: bool) -> void:
	_weapon_cd = maxf(0.0, _weapon_cd - dt)
	if not can_act or _weapon_cd > 0.0:
		return
	var want := scripted_fire if scripted else Input.is_action_pressed("fire")
	if want and (scripted or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
		fire_once()

func fire_once() -> void:
	var info := Session.weapon_info(weapon_id)
	_weapon_cd = float(info.get("fire_interval_ms", 250)) / 1000.0 + 0.015
	var aim := TargetPicker.flat(forward_flat())
	var zombies: Dictionary = WorldSync.latest.zombies if WorldSync.latest != null else {}
	var view := func(id: int) -> Vector3:
		var z: EntState = zombies.get(id)
		return WorldSync.zombie_pos(id, z.pos if z != null else Vector3.ZERO)
	var t := TargetPicker.pick(global_position, aim, zombies, view, float(info.get("max_range", 40.0)))
	var muzzle := global_position + Vector3(0, 1.45, 0) + aim * 0.8
	Bus.local_fired.emit(weapon_id)
	if t.is_empty():
		shot.emit(muzzle, muzzle + aim * 30.0)
		return
	var z2: EntState = zombies[t["id"]]
	shot.emit(muzzle, z2.pos + Vector3(0, 1.2, 0))
	Net.send_fire(weapon_id, t["aim"], int(t["id"]), bool(t["headshot"]))
