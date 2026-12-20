extends Control
## Aegis Quarantine Full Main Menu.
## Multi-panel Containment Terminal with Deploy (Sign In / Register), Servers browser,
## Settings (FOV, sensitivity, sync tuning, CRT overlay, 6-bus audio mixer), Controls, and Quit.

enum MenuTab { PLAY, SERVERS, SETTINGS, CONTROLS }

const MIN_PASSWORD_LEN: int = 8

var _mode_register: bool = false
var _active_tab: MenuTab = MenuTab.PLAY
var _tab_buttons: Dictionary = {}
var _tab_panels: Dictionary = {}

# Shared status & overlay
var _health_label: Label
var _health_dot: ColorRect
var _crt_overlay: ColorRect = null

# Play tab controls
var _url_input: LineEdit
var _user_input: LineEdit
var _pass_input: LineEdit
var _status_label: Label
var _deploy_btn: Button
var _mode_btn: Button
var _play_shards_box: VBoxContainer

# Servers tab controls
var _servers_list_box: VBoxContainer
var _servers_url_input: LineEdit
var _servers_summary_label: Label

# Settings tab controls
var _fov_slider: HSlider
var _fov_val_label: Label
var _sens_slider: HSlider
var _sens_val_label: Label
var _drift_slider: HSlider
var _drift_val_label: Label
var _blend_slider: HSlider
var _blend_val_label: Label
var _crt_toggle: CheckButton
var _bus_sliders: Dictionary = {}
var _settings_status: Label

func _ready() -> void:
	InputController.set_scene_mode(InputController.Mode.MENU)
	_build_ui()
	_switch_tab(MenuTab.PLAY)
	GameEventBus.health_checked.connect(_on_health_checked)
	GameEventBus.servers_listed.connect(_on_servers_listed)
	GameEventBus.auth_failed.connect(_on_auth_failed)
	GameEventBus.connection_state_changed.connect(_on_conn_state)
	GameEventBus.auth_succeeded.connect(_on_auth_succeeded)
	_refresh_discovery()

func _build_ui() -> void:
	# Deep containment backdrop
	var bg := ColorRect.new()
	bg.color = Color(0.028, 0.032, 0.044)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# Subtle top accent bar
	var top_bar := ColorRect.new()
	top_bar.color = Color(0.86, 0.15, 0.15, 0.85)
	top_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_bar.custom_minimum_size = Vector2(0, 3)
	add_child(top_bar)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 42)
	margin.add_theme_constant_override("margin_right", 42)
	margin.add_theme_constant_override("margin_top", 34)
	margin.add_theme_constant_override("margin_bottom", 30)
	add_child(margin)

	var root_row := HBoxContainer.new()
	root_row.add_theme_constant_override("separation", 28)
	root_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(root_row)

	root_row.add_child(_build_sidebar())

	var content_frame := _make_panel(Color(0.055, 0.065, 0.088, 0.96), Color(0.18, 0.22, 0.3), 28)
	content_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_row.add_child(content_frame)

	var stack := MarginContainer.new()
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_frame.add_child(stack)

	_tab_panels[MenuTab.PLAY] = _build_play_tab()
	_tab_panels[MenuTab.SERVERS] = _build_servers_tab()
	_tab_panels[MenuTab.SETTINGS] = _build_settings_tab()
	_tab_panels[MenuTab.CONTROLS] = _build_controls_tab()

	for panel in _tab_panels.values():
		stack.add_child(panel)

	# CRT overlay (always created so Settings toggle updates immediately)
	_crt_overlay = ColorRect.new()
	_crt_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crt_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	var smat := ShaderMaterial.new()
	smat.shader = load("res://shaders/horror_crt.gdshader")
	_crt_overlay.material = smat
	_crt_overlay.visible = AppConfig.enable_crt_overlay
	add_child(_crt_overlay)

func _build_sidebar() -> Control:
	var rail := VBoxContainer.new()
	rail.custom_minimum_size = Vector2(270, 0)
	rail.add_theme_constant_override("separation", 10)

	var kicker := Label.new()
	kicker.text = "AEGIS QUARANTINE"
	kicker.add_theme_font_size_override("font_size", 11)
	kicker.modulate = Color(0.92, 0.24, 0.2)
	rail.add_child(kicker)

	var title := Label.new()
	title.text = "ZServer Field Client"
	title.add_theme_font_size_override("font_size", 26)
	rail.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Outbreak Survival · Protocol v%d" % AppConfig.client_version
	subtitle.add_theme_font_size_override("font_size", 12)
	subtitle.modulate = Color(0.55, 0.62, 0.72)
	rail.add_child(subtitle)

	var status_card := _make_panel(Color(0.055, 0.065, 0.088, 0.9), Color(0.18, 0.22, 0.3), 12)
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 10)
	status_card.add_child(status_row)

	_health_dot = ColorRect.new()
	_health_dot.custom_minimum_size = Vector2(9, 9)
	_health_dot.color = Color(0.95, 0.68, 0.16)
	_health_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_row.add_child(_health_dot)

	_health_label = Label.new()
	_health_label.text = "Checking server..."
	_health_label.add_theme_font_size_override("font_size", 11)
	_health_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_health_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_health_label.modulate = Color(0.72, 0.78, 0.86)
	status_row.add_child(_health_label)
	rail.add_child(status_card)

	var spacer_top := Control.new()
	spacer_top.custom_minimum_size = Vector2(0, 12)
	rail.add_child(spacer_top)

	var nav_items: Array = [
		[MenuTab.PLAY, "Play & Deploy"],
		[MenuTab.SERVERS, "Servers"],
		[MenuTab.SETTINGS, "Settings & Audio"],
		[MenuTab.CONTROLS, "Controls"],
	]
	for item in nav_items:
		var tab_id: MenuTab = item[0]
		var label_txt: String = item[1]
		var btn := Button.new()
		btn.text = label_txt
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 44)
		btn.pressed.connect(func(): _switch_tab(tab_id))
		_tab_buttons[tab_id] = btn
		rail.add_child(btn)

	var flex := Control.new()
	flex.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rail.add_child(flex)

	rail.add_child(HSeparator.new())

	if OS.get_name() != "Web":
		var quit_btn := Button.new()
		quit_btn.text = "Quit to Desktop"
		quit_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		quit_btn.custom_minimum_size = Vector2(0, 40)
		quit_btn.add_theme_stylebox_override("normal", _make_style(Color(0.08, 0.085, 0.11), Color(0.24, 0.27, 0.34), 6, 14))
		quit_btn.add_theme_stylebox_override("hover", _make_style(Color(0.28, 0.09, 0.09), Color(0.72, 0.22, 0.2), 6, 14))
		quit_btn.pressed.connect(func(): get_tree().quit())
		rail.add_child(quit_btn)

	var footer := Label.new()
	footer.text = "Godot 4.3+ · Ready for ZServer-Engine"
	footer.add_theme_font_size_override("font_size", 11)
	footer.modulate = Color(0.42, 0.48, 0.56)
	rail.add_child(footer)

	return rail

func _build_play_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 14)
	scroll.add_child(col)

	col.add_child(_make_heading("Deploy to Quarantine Zone", "Sign in with an existing operator account or register a new one to join the live wave."))
	col.add_child(HSeparator.new())

	col.add_child(_make_caption("Server HTTP Endpoint"))
	var url_row := HBoxContainer.new()
	url_row.add_theme_constant_override("separation", 8)
	_url_input = LineEdit.new()
	_url_input.text = AppConfig.server_http_url
	_url_input.placeholder_text = "http://127.0.0.1:8090"
	_url_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_url_input.custom_minimum_size = Vector2(0, 40)
	_url_input.text_submitted.connect(func(_t): _apply_endpoint_and_refresh(_url_input.text))
	url_row.add_child(_url_input)

	var ping_btn := Button.new()
	ping_btn.text = "Ping Server"
	ping_btn.custom_minimum_size = Vector2(124, 40)
	ping_btn.pressed.connect(func(): _apply_endpoint_and_refresh(_url_input.text))
	url_row.add_child(ping_btn)
	col.add_child(url_row)

	col.add_child(_make_caption("Operator Username"))
	_user_input = LineEdit.new()
	_user_input.placeholder_text = "e.g. operative_01"
	_user_input.custom_minimum_size = Vector2(0, 40)
	col.add_child(_user_input)

	col.add_child(_make_caption("Access Passphrase"))
	_pass_input = LineEdit.new()
	_pass_input.secret = true
	_pass_input.placeholder_text = "Minimum %d characters" % MIN_PASSWORD_LEN
	_pass_input.custom_minimum_size = Vector2(0, 40)
	_pass_input.text_submitted.connect(func(_t): _on_deploy_pressed())
	col.add_child(_pass_input)

	_status_label = Label.new()
	_status_label.text = ""
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.modulate = Color(0.95, 0.6, 0.18)
	col.add_child(_status_label)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	_deploy_btn = Button.new()
	_deploy_btn.text = "Sign In & Deploy"
	_deploy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deploy_btn.custom_minimum_size = Vector2(0, 46)
	_deploy_btn.add_theme_stylebox_override("normal", _make_style(Color(0.84, 0.16, 0.16), Color(0.95, 0.3, 0.25), 6, 16))
	_deploy_btn.add_theme_stylebox_override("hover", _make_style(Color(0.94, 0.22, 0.2), Color(1.0, 0.42, 0.36), 6, 16))
	_deploy_btn.pressed.connect(_on_deploy_pressed)
	btn_row.add_child(_deploy_btn)

	_mode_btn = Button.new()
	_mode_btn.text = "New Account"
	_mode_btn.custom_minimum_size = Vector2(150, 46)
	_mode_btn.pressed.connect(_toggle_mode)
	btn_row.add_child(_mode_btn)
	col.add_child(btn_row)

	col.add_child(HSeparator.new())
	col.add_child(_make_caption("Discovered Shards"))
	_play_shards_box = VBoxContainer.new()
	_play_shards_box.add_theme_constant_override("separation", 6)
	col.add_child(_play_shards_box)

	return scroll

func _build_servers_tab() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 14)

	col.add_child(_make_heading("Server & Shard Directory", "Discover online ZServer-Engine instances and switch your active gateway endpoint."))
	col.add_child(HSeparator.new())

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	_servers_url_input = LineEdit.new()
	_servers_url_input.text = AppConfig.server_http_url
	_servers_url_input.placeholder_text = "http://127.0.0.1:8090"
	_servers_url_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_servers_url_input.custom_minimum_size = Vector2(0, 38)
	_servers_url_input.text_submitted.connect(func(_t): _apply_endpoint_and_refresh(_servers_url_input.text))
	bar.add_child(_servers_url_input)

	var refresh_btn := Button.new()
	refresh_btn.text = "Refresh Shards"
	refresh_btn.custom_minimum_size = Vector2(138, 38)
	refresh_btn.pressed.connect(func(): _apply_endpoint_and_refresh(_servers_url_input.text))
	bar.add_child(refresh_btn)
	col.add_child(bar)

	_servers_summary_label = Label.new()
	_servers_summary_label.text = "Querying server directory..."
	_servers_summary_label.add_theme_font_size_override("font_size", 12)
	_servers_summary_label.modulate = Color(0.62, 0.68, 0.78)
	col.add_child(_servers_summary_label)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)

	_servers_list_box = VBoxContainer.new()
	_servers_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_servers_list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_servers_list_box)

	return col

func _build_settings_tab() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 12)
	scroll.add_child(col)

	col.add_child(_make_heading("Settings & Audio Mixer", "Changes persist to user://client_settings.cfg and apply immediately when deploying."))
	col.add_child(HSeparator.new())

	col.add_child(_make_caption("Camera & Input"))
	var fov_pair := _add_slider_row(col, "Field of View", 60.0, 110.0, 1.0, AppConfig.default_fov, func(v):
		AppConfig.default_fov = v
		_fov_val_label.text = "%d°" % int(round(v))
	)
	_fov_slider = fov_pair[0]
	_fov_val_label = fov_pair[1]
	_fov_val_label.text = "%d°" % int(round(AppConfig.default_fov))

	var sens_pair := _add_slider_row(col, "Mouse Sensitivity", 0.0005, 0.006, 0.0001, AppConfig.mouse_sensitivity, func(v):
		AppConfig.mouse_sensitivity = v
		_sens_val_label.text = "%.4f" % v
	)
	_sens_slider = sens_pair[0]
	_sens_val_label = sens_pair[1]
	_sens_val_label.text = "%.4f" % AppConfig.mouse_sensitivity

	_crt_toggle = CheckButton.new()
	_crt_toggle.text = "Enable Retro CRT Overlay"
	_crt_toggle.button_pressed = AppConfig.enable_crt_overlay
	_crt_toggle.toggled.connect(func(enabled):
		AppConfig.enable_crt_overlay = enabled
		if _crt_overlay != null:
			_crt_overlay.visible = enabled
	)
	col.add_child(_crt_toggle)

	col.add_child(HSeparator.new())
	col.add_child(_make_caption("Network Sync Tuning"))
	var drift_pair := _add_slider_row(col, "Drift Snap Threshold", 0.5, 8.0, 0.25, AppConfig.drift_snap_threshold, func(v):
		AppConfig.drift_snap_threshold = v
		_drift_val_label.text = "%.2f m" % v
	)
	_drift_slider = drift_pair[0]
	_drift_val_label = drift_pair[1]
	_drift_val_label.text = "%.2f m" % AppConfig.drift_snap_threshold

	var blend_pair := _add_slider_row(col, "Remote Blend Factor", 0.0, 0.6, 0.05, AppConfig.remote_blend_factor, func(v):
		AppConfig.remote_blend_factor = v
		_blend_val_label.text = "%.2f" % v
	)
	_blend_slider = blend_pair[0]
	_blend_val_label = blend_pair[1]
	_blend_val_label.text = "%.2f" % AppConfig.remote_blend_factor

	col.add_child(HSeparator.new())
	col.add_child(_make_caption("Procedural Audio Mixer"))
	for bus_name in ["Master", "HorrorAmbience", "Heartbeat", "Weapons", "DiegeticSFX", "Comms"]:
		var bname: String = bus_name
		var cur_gain: float = float(AppConfig.bus_gains.get(bname, 0.8))
		var val_lbl_ref: Array = []
		var pair := _add_slider_row(col, bname, 0.0, 1.0, 0.02, cur_gain, func(v):
			AppConfig.set_bus_gain(bname, v)
			if not val_lbl_ref.is_empty():
				val_lbl_ref[0].text = "%d%%" % int(round(v * 100.0))
		)
		val_lbl_ref.append(pair[1])
		pair[1].text = "%d%%" % int(round(cur_gain * 100.0))
		_bus_sliders[bname] = [pair[0], pair[1]]

	var action_row := HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 10)
	var save_btn := Button.new()
	save_btn.text = "Save Settings"
	save_btn.custom_minimum_size = Vector2(150, 40)
	save_btn.add_theme_stylebox_override("normal", _make_style(Color(0.12, 0.52, 0.34), Color(0.2, 0.72, 0.48), 6, 14))
	save_btn.pressed.connect(func():
		AppConfig.save_settings()
		_settings_status.text = "Settings saved."
		HorrorAudio.play_cue("cmd_ok", "Comms", -6.0, 0.02)
	)
	action_row.add_child(save_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset Defaults"
	reset_btn.custom_minimum_size = Vector2(150, 40)
	reset_btn.pressed.connect(_reset_default_settings)
	action_row.add_child(reset_btn)

	_settings_status = Label.new()
	_settings_status.text = ""
	_settings_status.add_theme_font_size_override("font_size", 12)
	_settings_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_settings_status.modulate = Color(0.26, 0.84, 0.52)
	action_row.add_child(_settings_status)
	col.add_child(action_row)

	return scroll

func _build_controls_tab() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 12)

	col.add_child(_make_heading("Field Controls", "Default bindings registered at startup by AppConfig."))
	col.add_child(HSeparator.new())

	var bindings: Array = [
		["Move / Strafe", "W A S D  or  Arrow Keys"],
		["Sprint", "Shift"],
		["Jump", "Space"],
		["Fire / Melee", "Left Mouse Button"],
		["Switch Weapons", "1 M9  ·  2 MK18  ·  3 M24  ·  4 M320  ·  5 K-Bar"],
		["Open Radio Chat", "T"],
		["Open Command Prompt", "/"],
		["Command Autocomplete", "Tab (inside chat/command input)"],
		["Command History", "Up / Down Arrows"],
		["Pause & Audio Mixer", "Esc"],
	]
	for entry in bindings:
		var card := _make_panel(Color(0.04, 0.048, 0.068, 0.9), Color(0.14, 0.17, 0.24), 10)
		var row := HBoxContainer.new()
		card.add_child(row)
		var act := Label.new()
		act.text = entry[0]
		act.custom_minimum_size = Vector2(220, 0)
		act.add_theme_font_size_override("font_size", 13)
		row.add_child(act)
		var keys := Label.new()
		keys.text = entry[1]
		keys.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		keys.add_theme_font_size_override("font_size", 12)
		keys.modulate = Color(0.95, 0.68, 0.24)
		row.add_child(keys)
		col.add_child(card)

	return col

func _switch_tab(tab: MenuTab) -> void:
	_active_tab = tab
	for key in _tab_panels.keys():
		_tab_panels[key].visible = (key == tab)
	for key in _tab_buttons.keys():
		var btn: Button = _tab_buttons[key]
		if key == tab:
			btn.add_theme_stylebox_override("normal", _make_style(Color(0.14, 0.17, 0.24), Color(0.86, 0.2, 0.18), 6, 14))
			btn.add_theme_stylebox_override("hover", _make_style(Color(0.16, 0.2, 0.28), Color(0.92, 0.26, 0.22), 6, 14))
			btn.modulate = Color(1.0, 1.0, 1.0)
		else:
			btn.add_theme_stylebox_override("normal", _make_style(Color(0.06, 0.07, 0.095), Color(0.16, 0.2, 0.27), 6, 14))
			btn.add_theme_stylebox_override("hover", _make_style(Color(0.1, 0.12, 0.17), Color(0.26, 0.3, 0.4), 6, 14))
			btn.modulate = Color(0.75, 0.8, 0.88)

func _add_slider_row(parent: VBoxContainer, label_txt: String, min_v: float, max_v: float, step_v: float, initial_v: float, on_change: Callable) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.custom_minimum_size = Vector2(180, 0)
	lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(lbl)

	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value = initial_v
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.value_changed.connect(on_change)
	row.add_child(sl)

	var val_lbl := Label.new()
	val_lbl.custom_minimum_size = Vector2(72, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", 12)
	val_lbl.modulate = Color(0.72, 0.78, 0.86)
	row.add_child(val_lbl)

	parent.add_child(row)
	return [sl, val_lbl]

func _reset_default_settings() -> void:
	AppConfig.default_fov = 78.0
	AppConfig.mouse_sensitivity = 0.0022
	AppConfig.drift_snap_threshold = 2.50
	AppConfig.remote_blend_factor = 0.00
	AppConfig.enable_crt_overlay = true
	var default_gains := {
		"Master": 0.85,
		"HorrorAmbience": 0.55,
		"Heartbeat": 0.72,
		"Weapons": 0.82,
		"DiegeticSFX": 0.78,
		"Comms": 0.65,
	}
	_fov_slider.value = AppConfig.default_fov
	_sens_slider.value = AppConfig.mouse_sensitivity
	_drift_slider.value = AppConfig.drift_snap_threshold
	_blend_slider.value = AppConfig.remote_blend_factor
	_crt_toggle.button_pressed = true
	for bname in default_gains.keys():
		var g: float = float(default_gains[bname])
		AppConfig.set_bus_gain(bname, g)
		if _bus_sliders.has(bname):
			_bus_sliders[bname][0].value = g
	AppConfig.save_settings()
	_settings_status.text = "Restored defaults."
	HorrorAudio.play_cue("cmd_ok", "Comms", -6.0, 0.02)

func _make_heading(title_txt: String, sub_txt: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var h := Label.new()
	h.text = title_txt
	h.add_theme_font_size_override("font_size", 22)
	box.add_child(h)
	var sub := Label.new()
	sub.text = sub_txt
	sub.add_theme_font_size_override("font_size", 12)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.modulate = Color(0.58, 0.65, 0.75)
	box.add_child(sub)
	return box

func _make_caption(txt: String) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 12)
	l.modulate = Color(0.68, 0.74, 0.84)
	return l

func _make_style(bg: Color, border: Color, radius: int, pad: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = pad
	style.content_margin_right = pad
	style.content_margin_top = mini(pad, 14)
	style.content_margin_bottom = mini(pad, 14)
	return style

func _make_panel(bg: Color, border: Color, pad: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _make_style(bg, border, 8, pad))
	return panel

func _toggle_mode() -> void:
	_mode_register = not _mode_register
	_deploy_btn.text = "Register & Deploy" if _mode_register else "Sign In & Deploy"
	_mode_btn.text = "Use Existing" if _mode_register else "New Account"
	_status_label.text = ""

func _apply_endpoint_and_refresh(raw_url: String) -> void:
	var clean: String = raw_url.strip_edges().trim_suffix("/")
	if clean == "":
		clean = "http://127.0.0.1:8090"
	AppConfig.server_http_url = clean
	AppConfig.server_ws_url = AppConfig.derive_ws_url(clean)
	_url_input.text = clean
	_servers_url_input.text = clean
	AppConfig.save_settings()
	_refresh_discovery()

func _refresh_discovery() -> void:
	_health_dot.color = Color(0.95, 0.68, 0.16)
	_health_label.text = "Checking %s ..." % AppConfig.server_http_url
	ZServerClient.check_health()
	ZServerClient.fetch_servers()

func _on_deploy_pressed() -> void:
	var u: String = _user_input.text.strip_edges()
	var p: String = _pass_input.text
	if u.is_empty():
		_status_label.text = "Enter an operator username."
		HorrorAudio.play_cue("cmd_err", "Comms", -6.0, 0.02)
		return
	if p.length() < MIN_PASSWORD_LEN:
		_status_label.text = "Passphrase must be at least %d characters." % MIN_PASSWORD_LEN
		HorrorAudio.play_cue("cmd_err", "Comms", -6.0, 0.02)
		return
	var clean_url: String = _url_input.text.strip_edges().trim_suffix("/")
	if clean_url.is_empty():
		_status_label.text = "Enter a valid server URL (e.g. http://127.0.0.1:8090)."
		HorrorAudio.play_cue("cmd_err", "Comms", -6.0, 0.02)
		return
	AppConfig.server_http_url = clean_url
	AppConfig.server_ws_url = AppConfig.derive_ws_url(AppConfig.server_http_url)
	AppConfig.save_settings()
	_deploy_btn.disabled = true
	_status_label.text = "Authenticating..."
	HorrorAudio.play_cue("radio_static", "Comms", -9.0, 0.05)
	if _mode_register:
		ZServerClient.register_account(u, p)
	else:
		ZServerClient.login_account(u, p)

func _on_health_checked(ok: bool, info: Dictionary) -> void:
	if ok:
		_health_dot.color = Color(0.18, 0.82, 0.45)
		_health_label.modulate = Color(0.45, 0.9, 0.62)
		_health_label.text = "Online · %s\nWave %d · %d players · %d zombies" % [
			String(info.get("server_id", "shard")),
			int(info.get("wave", 0)),
			int(info.get("players", 0)),
			int(info.get("zombies", 0)),
		]
	else:
		_health_dot.color = Color(0.92, 0.28, 0.26)
		_health_label.modulate = Color(0.94, 0.48, 0.46)
		_health_label.text = "Server unreachable\nRun: cargo run -p zs-server"

func _on_servers_listed(servers: Array) -> void:
	for c in _play_shards_box.get_children():
		c.queue_free()
	for c in _servers_list_box.get_children():
		c.queue_free()

	if servers.is_empty():
		_servers_summary_label.text = "No shards returned from %s." % AppConfig.server_http_url
		var empty_lbl := Label.new()
		empty_lbl.text = "No active shards discovered."
		empty_lbl.add_theme_font_size_override("font_size", 12)
		empty_lbl.modulate = Color(0.5, 0.56, 0.66)
		_play_shards_box.add_child(empty_lbl)
		return

	_servers_summary_label.text = "%d shard(s) online from %s." % [servers.size(), AppConfig.server_http_url]
	for s in servers:
		if not (s is Dictionary):
			continue
		var sid: String = String(s.get("server_id", "shard"))
		var dname: String = String(s.get("display_name", sid))
		var region: String = String(s.get("region", "default"))
		var mode: String = String(s.get("mode", "survival"))
		var cur_p: int = int(s.get("current_players", 0))
		var max_p: int = int(s.get("max_players", 32))

		# Compact chip in Play tab
		var compact := Label.new()
		compact.text = "• %s  —  %s  (%d/%d)" % [sid, dname, cur_p, max_p]
		compact.add_theme_font_size_override("font_size", 12)
		compact.modulate = Color(0.72, 0.78, 0.86)
		_play_shards_box.add_child(compact)

		# Detailed card in Servers tab
		var card := _make_panel(Color(0.04, 0.048, 0.068, 0.92), Color(0.16, 0.2, 0.28), 12)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)

		var meta := VBoxContainer.new()
		meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var name_lbl := Label.new()
		name_lbl.text = "%s (%s)" % [dname, sid]
		name_lbl.add_theme_font_size_override("font_size", 13)
		meta.add_child(name_lbl)
		var sub_lbl := Label.new()
		sub_lbl.text = "Region: %s  ·  Mode: %s  ·  Players: %d/%d" % [region, mode, cur_p, max_p]
		sub_lbl.add_theme_font_size_override("font_size", 11)
		sub_lbl.modulate = Color(0.58, 0.65, 0.75)
		meta.add_child(sub_lbl)
		row.add_child(meta)

		var select_btn := Button.new()
		select_btn.text = "Select"
		select_btn.custom_minimum_size = Vector2(96, 36)
		select_btn.pressed.connect(func():
			AppConfig.default_shard_id = sid
			_switch_tab(MenuTab.PLAY)
		)
		row.add_child(select_btn)
		_servers_list_box.add_child(card)

func _on_conn_state(state_name: String, detail: String) -> void:
	_status_label.text = "%s: %s" % [state_name.capitalize(), detail]

func _on_auth_failed(reason: String) -> void:
	_deploy_btn.disabled = false
	_status_label.text = reason
	HorrorAudio.play_cue("cmd_err", "Comms", -5.0, 0.02)

func _on_auth_succeeded(_card: Dictionary, _server_id: String, _hz: int, _resumed: bool) -> void:
	HorrorAudio.play_cue("cmd_ok", "Comms", -5.0, 0.02)
	get_tree().change_scene_to_file("res://scenes/game_world.tscn")
