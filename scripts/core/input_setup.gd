class_name InputSetup
extends RefCounted
## Registers all game actions in code (rebinding-friendly, no giant project.godot blob).

static func register() -> void:
	_key("move_forward", KEY_W)
	_key("move_back", KEY_S)
	_key("move_left", KEY_A)
	_key("move_right", KEY_D)
	_key("sprint", KEY_SHIFT)
	_key("chat_open", KEY_ENTER)
	_key("chat_open", KEY_T)
	_key("chat_command", KEY_SLASH)
	_key("flashlight", KEY_F)
	_key("toggle_admin", KEY_F10)
	_key("toggle_debug", KEY_F3)
	_key("scoreboard", KEY_TAB)
	_key("pause", KEY_ESCAPE)
	for i in range(5):
		_key("weapon_%d" % (i + 1), KEY_1 + i)
	_mouse("fire", MOUSE_BUTTON_LEFT)

static func _add(action: String, ev: InputEvent) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	InputMap.action_add_event(action, ev)

static func _key(action: String, keycode: Key) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	_add(action, ev)

static func _mouse(action: String, button: MouseButton) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	_add(action, ev)
