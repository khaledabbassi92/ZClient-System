extends Node
## Application root: screen router with fade transitions, plus global overlays (post effect,
## toasts, debug). Screens never reference each other; they emit Bus.goto_screen.

const SCREENS := {
	"boot": preload("res://scripts/screens/boot_screen.gd"),
	"login": preload("res://scripts/screens/login_screen.gd"),
	"menu": preload("res://scripts/screens/menu_screen.gd"),
	"servers": preload("res://scripts/screens/servers_screen.gd"),
	"profile": preload("res://scripts/screens/profile_screen.gd"),
	"settings": preload("res://scripts/screens/settings_screen.gd"),
	"game": preload("res://scripts/screens/game_screen.gd"),
}

var fx: FxOverlay
var _screen: Control = null
var _fade: ColorRect
var _fade_layer: CanvasLayer
var _switching: bool = false
var _pending: Array = []
var current_id: String = ""

func _ready() -> void:
	InputSetup.register()
	fx = FxOverlay.new()
	add_child(fx)
	add_child(ToastLayer.new())
	add_child(DebugOverlay.new())
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 95
	add_child(_fade_layer)
	_fade = ColorRect.new()
	_fade.color = Color.BLACK
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_layer.add_child(_fade)
	add_child(ServerEvents.new())
	Bus.fx_danger.connect(func(d, ds): fx.set_danger(d, ds))
	Bus.goto_screen.connect(_on_goto)
	Bus.kicked.connect(_on_kicked)
	Bus.net_error.connect(func(m): Bus.toast.emit(m, "warn"))
	Bus.net_state_changed.connect(_on_net_state)
	_on_goto("boot", {})

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_debug"):
		Cfg.show_debug = not Cfg.show_debug
		Cfg.save_settings()
		Bus.settings_changed.emit()

func _on_net_state(s: int) -> void:
	if s == Net.State.ONLINE and Net.stats["reconnects"] > 0 and current_id == "game":
		Bus.toast.emit("Signal restored.", "ok")

func _on_kicked(reason: String) -> void:
	Net.disconnect_game()
	Bus.toast.emit("Removed from the sector: " + reason, "error")
	_on_goto("menu", {})

func _on_goto(screen_id: String, p_args: Dictionary) -> void:
	_pending.append([screen_id, p_args])
	if not _switching:
		_run_switches()

func _run_switches() -> void:
	_switching = true
	while not _pending.is_empty():
		var job: Array = _pending.pop_back()
		_pending.clear()                      # only the latest request matters
		await _switch(job[0], job[1])
	_switching = false

func _switch(screen_id: String, p_args: Dictionary) -> void:
	if not SCREENS.has(screen_id):
		push_error("unknown screen: " + screen_id)
		return
	if _screen != null:
		var t := create_tween()
		t.tween_property(_fade, "color:a", 1.0, 0.16)
		await t.finished
		_screen.on_exit()
		_screen.queue_free()
		_screen = null
	else:
		_fade.color.a = 1.0
	# menus don't need 120 fps: cap them (saves battery/CPU), the game uses the user's limit
	Engine.max_fps = Cfg.max_fps if screen_id == "game" else (60 if Cfg.max_fps == 0 or Cfg.max_fps > 60 else Cfg.max_fps)
	if screen_id != "game":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		fx.set_danger(0.0, 0.0)
	var scr: Control = SCREENS[screen_id].new()
	scr.args = p_args
	add_child(scr)
	move_child(scr, 0)
	_screen = scr
	current_id = screen_id
	var t2 := create_tween()
	t2.tween_property(_fade, "color:a", 0.0, 0.22)
	await t2.finished
