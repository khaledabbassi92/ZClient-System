extends Screen
## The in-game screen: world + HUD + chat + staff console + pause menu + connection overlay.
## It only wires reusable parts together and manages mouse capture / input routing.

var world: WorldView
var hud: Hud
var chat: ChatPanel
var admin: AdminPanel
var pause: PanelContainer
var overlay: ColorRect
var overlay_label: Label
var _danger_acc: float = 0.0
var _hp_frac: float = 1.0
var _alive: bool = true

func use_backdrop() -> bool:
	return false

func _build() -> void:
	HorrorAudio.set_context("game")
	world = WorldView.new()
	add_child(world)
	hud = Hud.new()
	hud.player = world.local_player
	add_child(hud)
	chat = ChatPanel.new()
	add_child(chat)
	chat.opened.connect(_update_mouse)
	chat.closed.connect(_update_mouse)
	admin = AdminPanel.new() if Session.is_staff else null
	if admin != null:
		add_child(admin)
	_build_pause()
	_build_overlay()

	Bus.net_state_changed.connect(_on_net_state)
	Bus.local_alive_changed.connect(func(a): _alive = a)
	Bus.local_hp_changed.connect(func(hp, mx, _d): _hp_frac = hp / maxf(1.0, mx))
	Bus.authenticated.connect(func(_m): Bus.toast.emit("Uplink established.", "ok"))

	if not Net.is_online():
		Net.connect_game(Session.token)
	_on_net_state(Net.state)
	_update_mouse()

func _build_pause() -> void:
	pause = PanelContainer.new()
	pause.visible = false
	pause.set_anchors_preset(Control.PRESET_CENTER)
	pause.position = Vector2(-170, -150)
	pause.custom_minimum_size = Vector2(340, 0)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	pause.add_child(col)
	col.add_child(UiKit.label("SIGNAL PAUSED", 24, HorrorTheme.BLOOD_HI))
	col.add_child(UiKit.label("the world does not wait for you", 12, HorrorTheme.DIM))
	col.add_child(UiKit.button("RESUME", _toggle_pause))
	if Session.is_staff:
		col.add_child(UiKit.button("STAFF CONSOLE (F10)", func(): _toggle_pause(); _toggle_admin()))
	col.add_child(UiKit.button("LEAVE SECTOR", func(): goto("menu")))
	col.add_child(UiKit.button("EXIT GAME", func(): get_tree().quit()))
	add_child(pause)

func _build_overlay() -> void:
	overlay = ColorRect.new()
	overlay.color = Color(0.02, 0.0, 0.0, 0.86)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_label = UiKit.label("", 22, HorrorTheme.AMBER)
	overlay_label.set_anchors_preset(Control.PRESET_CENTER)
	overlay_label.position = Vector2(-300, -50)
	overlay_label.custom_minimum_size = Vector2(600, 0)
	overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay.add_child(overlay_label)
	var leave := UiKit.button("ABANDON", func(): goto("menu"), Vector2(180, 40))
	leave.set_anchors_preset(Control.PRESET_CENTER)
	leave.position = Vector2(-90, 40)
	overlay.add_child(leave)
	add_child(overlay)

func _on_net_state(s: int) -> void:
	overlay.visible = s != Net.State.ONLINE
	match s:
		Net.State.CONNECTING, Net.State.AUTHENTICATING:
			overlay_label.text = "ESTABLISHING UPLINK ..."
		Net.State.RECONNECTING:
			overlay_label.text = "SIGNAL LOST\nreconnecting (attempt %d) ..." % maxi(1, Net.stats["reconnects"])
		Net.State.FAILED:
			overlay_label.text = "UPLINK REFUSED"
		Net.State.OFFLINE:
			overlay_label.text = "OFFLINE"
	_update_mouse()

func _toggle_pause() -> void:
	pause.visible = not pause.visible
	_update_mouse()

func _toggle_admin() -> void:
	if admin != null:
		admin.toggle()
		_update_mouse()

func _update_mouse() -> void:
	var free_mouse := chat.is_open or pause.visible or overlay.visible or (admin != null and admin.visible)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if free_mouse else Input.MOUSE_MODE_CAPTURED
	if world != null and world.local_player != null:
		world.local_player.input_enabled = not free_mouse

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		if chat.is_open:
			chat.close()
		elif admin != null and admin.visible:
			_toggle_admin()
		else:
			_toggle_pause()
		get_viewport().set_input_as_handled()
	elif chat.is_open or pause.visible:
		return
	elif event.is_action_pressed("chat_command"):
		chat.open("/")
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("chat_open"):
		chat.open()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_admin"):
		_toggle_admin()

func _process(delta: float) -> void:
	# screen-effect intensity from health and nearby threat (5 Hz is plenty)
	_danger_acc += delta
	if _danger_acc >= 0.2:
		_danger_acc = 0.0
		var hp_danger := clampf((0.5 - _hp_frac) / 0.5, 0.0, 1.0) * 0.9
		var d := maxf(hp_danger, HorrorAudio.threat * 0.5)
		var desat := (hp_danger * 0.55) + (0.0 if _alive else 0.85)
		Bus.fx_danger.emit(d, desat)

func on_exit() -> void:
	Net.disconnect_game()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	HorrorAudio.set_context("menu")
	Bus.fx_danger.emit(0.0, 0.0)
