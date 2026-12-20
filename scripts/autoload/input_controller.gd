extends Node
## Central owner of gameplay/menu mode, input locks, window focus and mouse capture.

enum Mode { MENU, GAMEPLAY }

signal state_changed(gameplay_active: bool, mouse_captured: bool, reasons: Array[String])

const LOCK_CHAT: StringName = &"chat"
const LOCK_PAUSE: StringName = &"pause"

var mode: Mode = Mode.MENU
var _locks: Dictionary = {}
var _window_focused: bool = false
var _suppress_fire_until_release: bool = false
var _last_signature: String = ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var win: Window = get_window()
	if win != null:
		_window_focused = win.has_focus()
		if not win.focus_entered.is_connected(_on_window_focus_entered):
			win.focus_entered.connect(_on_window_focus_entered)
		if not win.focus_exited.is_connected(_on_window_focus_exited):
			win.focus_exited.connect(_on_window_focus_exited)
	_sync_mouse_mode()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_on_window_focus_exited()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_on_window_focus_entered()

func _on_window_focus_entered() -> void:
	_window_focused = true
	_sync_mouse_mode()

func _on_window_focus_exited() -> void:
	_window_focused = false
	_suppress_fire_until_release = false
	_sync_mouse_mode()

func set_scene_mode(new_mode: Mode) -> void:
	mode = new_mode
	_locks.clear()
	_suppress_fire_until_release = false
	if new_mode == Mode.MENU:
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.gui_release_focus()
	_sync_mouse_mode()

func acquire_lock(reason: StringName) -> void:
	if _locks.has(reason):
		return
	_locks[reason] = true
	_suppress_fire_until_release = false
	_sync_mouse_mode()

func release_lock(reason: StringName) -> void:
	if not _locks.has(reason):
		return
	_locks.erase(reason)
	if _locks.is_empty():
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.gui_release_focus()
		if Input.is_action_pressed("fire"):
			_suppress_fire_until_release = true
	_sync_mouse_mode()

func clear_locks() -> void:
	if _locks.is_empty():
		return
	_locks.clear()
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.gui_release_focus()
	if Input.is_action_pressed("fire"):
		_suppress_fire_until_release = true
	_sync_mouse_mode()

func has_lock(reason: StringName) -> bool:
	return _locks.has(reason)

func is_locked() -> bool:
	return not _locks.is_empty()

func is_gameplay_active() -> bool:
	return mode == Mode.GAMEPLAY and _locks.is_empty() and _window_focused and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func is_look_active() -> bool:
	return is_gameplay_active()

func can_fire() -> bool:
	if not is_gameplay_active():
		return false
	if _suppress_fire_until_release:
		if Input.is_action_pressed("fire"):
			return false
		_suppress_fire_until_release = false
	return true

func request_capture(from_left_click: bool = false) -> void:
	if mode != Mode.GAMEPLAY or not _locks.is_empty() or not _window_focused:
		return
	if from_left_click:
		_suppress_fire_until_release = true
	_sync_mouse_mode(true)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			_suppress_fire_until_release = false
		elif mode == Mode.GAMEPLAY and _locks.is_empty() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			_window_focused = true
			request_capture(true)
			get_viewport().set_input_as_handled()

func _sync_mouse_mode(force_capture: bool = false) -> void:
	var wants_capture: bool = mode == Mode.GAMEPLAY and _locks.is_empty() and _window_focused
	var target_mode: Input.MouseMode = Input.MOUSE_MODE_CAPTURED if wants_capture else Input.MOUSE_MODE_VISIBLE
	if force_capture or Input.mouse_mode != target_mode:
		Input.mouse_mode = target_mode

	var reasons: Array[String] = []
	for key in _locks.keys():
		reasons.append(String(key))
	if not _window_focused:
		reasons.append("unfocused")
	var captured: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var active: bool = is_gameplay_active()
	var signature: String = "%d|%s|%s|%s" % [mode, active, captured, ",".join(reasons)]
	if signature != _last_signature:
		_last_signature = signature
		if OS.is_debug_build():
			print("[InputController] mode=%s active=%s captured=%s reasons=[%s]" % [
				Mode.keys()[mode], active, captured, ", ".join(reasons)
			])
		state_changed.emit(active, captured, reasons)
