extends Node
## Centralized configuration autoload.
## Values are persisted to user://client_settings.cfg when edited in-game.

const SETTINGS_PATH: String = "user://client_settings.cfg"

var server_http_url: String = "http://127.0.0.1:8090"
var server_ws_url: String = "ws://127.0.0.1:8090/ws"
var default_shard_id: String = "sector-01-alpha"
var client_version: int = 1

# Zero-overhead sync tuning
var move_send_hz: float = 20.0
var drift_snap_threshold: float = 2.50
var remote_blend_factor: float = 0.00

# First-person rig defaults
var default_fov: float = 78.0
var mouse_sensitivity: float = 0.0022
var default_weapon_id: String = "MK18_CARBINE"

# Networking resilience
var reconnect_max_backoff_secs: float = 10.0
var enable_crt_overlay: bool = true

# Procedural bus gain defaults (0.0 .. 1.0)
var bus_gains: Dictionary = {
	"Master": 0.85,
	"HorrorAmbience": 0.55,
	"Heartbeat": 0.72,
	"Weapons": 0.82,
	"DiegeticSFX": 0.78,
	"Comms": 0.65,
}

func _ready() -> void:
	_register_input_actions()
	load_settings()
	apply_all_bus_gains()

func _register_input_actions() -> void:
	_ensure_key_action("move_forward", [KEY_W, KEY_UP])
	_ensure_key_action("move_back", [KEY_S, KEY_DOWN])
	_ensure_key_action("move_left", [KEY_A, KEY_LEFT])
	_ensure_key_action("move_right", [KEY_D, KEY_RIGHT])
	_ensure_key_action("sprint", [KEY_SHIFT])
	_ensure_key_action("jump", [KEY_SPACE])
	_ensure_key_action("chat_open", [KEY_T])
	_ensure_key_action("command_open", [KEY_SLASH])
	_ensure_key_action("interact_crate", [KEY_E])
	_ensure_key_action("toggle_sector", [KEY_B])
	_ensure_key_action("respawn", [KEY_R])
	_ensure_key_action("toggle_menu", [KEY_ESCAPE])
	_ensure_key_action("weapon_1", [KEY_1])
	_ensure_key_action("weapon_2", [KEY_2])
	_ensure_key_action("weapon_3", [KEY_3])
	_ensure_key_action("weapon_4", [KEY_4])
	_ensure_key_action("weapon_5", [KEY_5])
	if not InputMap.has_action("fire"):
		InputMap.add_action("fire")
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("fire", ev)

func _ensure_key_action(action_name: String, keycodes: Array[Key]) -> void:
	if InputMap.has_action(action_name):
		return
	InputMap.add_action(action_name)
	for code in keycodes:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		InputMap.action_add_event(action_name, ev)

func set_bus_gain(bus_name: String, linear: float) -> void:
	var clamped: float = clampf(linear, 0.0, 1.0)
	bus_gains[bus_name] = clamped
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(clamped, 0.0001)))
		AudioServer.set_bus_mute(idx, clamped <= 0.001)

func apply_all_bus_gains() -> void:
	for bus_name in bus_gains.keys():
		set_bus_gain(bus_name, float(bus_gains[bus_name]))

func derive_http_url(raw_url: String) -> String:
	var clean: String = raw_url.strip_edges().trim_suffix("/")
	if clean == "":
		return "http://127.0.0.1:8090"
	if clean.begins_with("wss://"):
		clean = "https://" + clean.substr(6)
	elif clean.begins_with("ws://"):
		clean = "http://" + clean.substr(5)
	elif not clean.begins_with("http://") and not clean.begins_with("https://"):
		clean = "http://" + clean
	if clean.ends_with("/ws"):
		clean = clean.substr(0, clean.length() - 3)
	return clean.trim_suffix("/")

func derive_ws_url(http_url: String) -> String:
	var base: String = derive_http_url(http_url)
	if base.begins_with("https://"):
		return "wss://" + base.substr(8) + "/ws"
	return "ws://" + base.substr(7) + "/ws"

func is_ws_transfer_endpoint(endpoint: String) -> bool:
	var clean: String = endpoint.strip_edges()
	if clean == "":
		return false
	if clean.contains("0.0.0.0") or clean.contains("[::]"):
		return false
	return (
		clean.begins_with("http://")
		or clean.begins_with("https://")
		or clean.begins_with("ws://")
		or clean.begins_with("wss://")
	)

func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("net", "http_url", server_http_url)
	cfg.set_value("net", "ws_url", server_ws_url)
	cfg.set_value("net", "drift_snap_threshold", drift_snap_threshold)
	cfg.set_value("net", "remote_blend_factor", remote_blend_factor)
	cfg.set_value("rig", "fov", default_fov)
	cfg.set_value("rig", "sensitivity", mouse_sensitivity)
	cfg.set_value("rig", "enable_crt_overlay", enable_crt_overlay)
	for bus_name in bus_gains.keys():
		cfg.set_value("audio", bus_name, float(bus_gains[bus_name]))
	cfg.save(SETTINGS_PATH)

func load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	server_http_url = String(cfg.get_value("net", "http_url", server_http_url))
	server_ws_url = String(cfg.get_value("net", "ws_url", server_ws_url))
	drift_snap_threshold = float(cfg.get_value("net", "drift_snap_threshold", drift_snap_threshold))
	remote_blend_factor = float(cfg.get_value("net", "remote_blend_factor", remote_blend_factor))
	default_fov = float(cfg.get_value("rig", "fov", default_fov))
	mouse_sensitivity = float(cfg.get_value("rig", "sensitivity", mouse_sensitivity))
	enable_crt_overlay = bool(cfg.get_value("rig", "enable_crt_overlay", enable_crt_overlay))
	for bus_name in bus_gains.keys():
		bus_gains[bus_name] = float(cfg.get_value("audio", bus_name, bus_gains[bus_name]))
