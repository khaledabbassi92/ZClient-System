extends Node
## Central, persisted configuration. Everything tunable lives here so no other file contains
## magic numbers. Override from the command line (after `--`):
##   --server=host:port        (default 127.0.0.1:8090)
##   --netsim=120,40           (artificial latency,jitter in ms: test sync under bad networks)

const CLIENT_VERSION := 1
const SETTINGS_PATH := "user://aegis_client.cfg"

# --- connection -------------------------------------------------------------------------------
var host: String = "127.0.0.1:8090"
var use_tls: bool = false

# --- network budget (the server allows 30 msgs/s per account across ALL message types) --------
var send_rate: float = 26.0          # sustained msgs/s we allow ourselves (headroom under 30)
var send_burst: float = 30.0
var move_send_hz: float = 20.0       # = server tick rate; also suppressed when idle
var move_epsilon: float = 0.03       # min position change (units) worth sending
var aim_epsilon_deg: float = 2.0
var ping_interval_s: float = 2.0

# --- synchronization ----------------------------------------------------------------------------
var interp_extra_ms: float = 0.0     # manual extra interpolation delay (0 = fully automatic)
var max_extrapolate_ms: float = 120.0
var remote_smooth_tau: float = 0.04  # seconds per stage (2 stages) of low-pass on REMOTE PLAYERS; 0 = off
var reconcile_soft_dist: float = 3.0  # divergence that triggers a smooth correction
var reconcile_hard_dist: float = 9.0  # server rejects moves >12u away: resync before that
var cull_distance: float = 140.0

# --- gameplay feel (movement is client-side predicted; the server validates) ------------------
var walk_speed: float = 6.0
var sprint_speed: float = 9.0

# --- user settings ------------------------------------------------------------------------------
var master_volume: float = 0.9
var music_volume: float = 0.8
var sfx_volume: float = 0.9
var fx_quality: int = 2              # 0 = off, 1 = light vignette, 2 = full post effect
var mouse_sens: float = 0.0025
var max_fps: int = 120
var show_debug: bool = false
var fullscreen: bool = false
var last_username: String = ""

# --- developer tools ----------------------------------------------------------------------------
var netsim_latency_ms: float = 0.0
var netsim_jitter_ms: float = 0.0

func _ready() -> void:
	load_settings()
	_parse_cmdline()
	apply_runtime()

func http_base() -> String:
	return ("https://" if use_tls else "http://") + host

func ws_url() -> String:
	return ("wss://" if use_tls else "ws://") + host + "/ws"

func _parse_cmdline() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--server="):
			host = arg.substr(9)
		elif arg.begins_with("--netsim="):
			var parts := arg.substr(9).split(",")
			netsim_latency_ms = float(parts[0])
			netsim_jitter_ms = float(parts[1]) if parts.size() > 1 else 0.0

func apply_runtime() -> void:
	Engine.max_fps = max_fps
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(
			DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)

func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) != OK:
		return
	host = cf.get_value("net", "host", host)
	last_username = cf.get_value("net", "last_username", last_username)
	master_volume = cf.get_value("audio", "master", master_volume)
	music_volume = cf.get_value("audio", "music", music_volume)
	sfx_volume = cf.get_value("audio", "sfx", sfx_volume)
	fx_quality = cf.get_value("video", "fx_quality", fx_quality)
	max_fps = cf.get_value("video", "max_fps", max_fps)
	fullscreen = cf.get_value("video", "fullscreen", fullscreen)
	mouse_sens = cf.get_value("input", "mouse_sens", mouse_sens)
	show_debug = cf.get_value("ui", "show_debug", show_debug)
	interp_extra_ms = cf.get_value("net", "interp_extra_ms", interp_extra_ms)

func save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("net", "host", host)
	cf.set_value("net", "last_username", last_username)
	cf.set_value("net", "interp_extra_ms", interp_extra_ms)
	cf.set_value("audio", "master", master_volume)
	cf.set_value("audio", "music", music_volume)
	cf.set_value("audio", "sfx", sfx_volume)
	cf.set_value("video", "fx_quality", fx_quality)
	cf.set_value("video", "max_fps", max_fps)
	cf.set_value("video", "fullscreen", fullscreen)
	cf.set_value("input", "mouse_sens", mouse_sens)
	cf.set_value("ui", "show_debug", show_debug)
	cf.save(SETTINGS_PATH)
