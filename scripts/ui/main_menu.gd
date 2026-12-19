extends Control
## Horror Containment Terminal Main Menu.
## Connects to ZServer-Engine HTTP health/shard discovery, handles register/login,
## and deploys seamlessly into the Quarantine Yard scene once WS auth succeeds.

var _mode_register: bool = false
var _url_input: LineEdit
var _user_input: LineEdit
var _pass_input: LineEdit
var _status_label: Label
var _health_label: Label
var _deploy_btn: Button
var _mode_btn: Button
var _shard_list: RichTextLabel

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	GameEventBus.health_checked.connect(_on_health_checked)
	GameEventBus.servers_listed.connect(_on_servers_listed)
	GameEventBus.auth_failed.connect(_on_auth_failed)
	GameEventBus.connection_state_changed.connect(_on_conn_state)
	GameEventBus.auth_succeeded.connect(_on_auth_succeeded)
	ZServerClient.check_health()
	ZServerClient.fetch_servers()

func _build_ui() -> void:
	# Deep dark containment backdrop
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.04, 0.052)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	# Centered terminal frame
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(460, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.065, 0.075, 0.1, 0.96)
	style.border_color = Color(0.22, 0.25, 0.32)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 30
	style.content_margin_right = 30
	style.content_margin_top = 28
	style.content_margin_bottom = 28
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	panel.add_child(col)

	var kicker := Label.new()
	kicker.text = "AEGIS QUARANTINE  ·  CONTAINMENT TERMINAL"
	kicker.add_theme_font_size_override("font_size", 11)
	kicker.modulate = Color(0.86, 0.18, 0.18)
	col.add_child(kicker)

	var title := Label.new()
	title.text = "ZServer Field Client"
	title.add_theme_font_size_override("font_size", 28)
	col.add_child(title)

	_health_label = Label.new()
	_health_label.text = "Checking central server..."
	_health_label.add_theme_font_size_override("font_size", 12)
	_health_label.modulate = Color(0.58, 0.64, 0.72)
	col.add_child(_health_label)

	var sep := HSeparator.new()
	col.add_child(sep)

	col.add_child(_make_caption("Server HTTP Endpoint"))
	_url_input = LineEdit.new()
	_url_input.text = AppConfig.server_http_url
	_url_input.placeholder_text = "http://127.0.0.1:8090"
	_url_input.text_submitted.connect(func(_t): _refresh_discovery())
	col.add_child(_url_input)

	col.add_child(_make_caption("Operator Username"))
	_user_input = LineEdit.new()
	_user_input.placeholder_text = "e.g. operative_01"
	col.add_child(_user_input)

	col.add_child(_make_caption("Access Passphrase"))
	_pass_input = LineEdit.new()
	_pass_input.secret = true
	_pass_input.placeholder_text = "Minimum 6 characters"
	_pass_input.text_submitted.connect(func(_t): _on_deploy_pressed())
	col.add_child(_pass_input)

	_status_label = Label.new()
	_status_label.text = ""
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.modulate = Color(0.95, 0.58, 0.16)
	col.add_child(_status_label)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	col.add_child(btn_row)

	_deploy_btn = Button.new()
	_deploy_btn.text = "Sign In & Deploy"
	_deploy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deploy_btn.custom_minimum_size = Vector2(0, 42)
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color(0.86, 0.15, 0.15)
	bstyle.set_corner_radius_all(6)
	_deploy_btn.add_theme_stylebox_override("normal", bstyle)
	_deploy_btn.pressed.connect(_on_deploy_pressed)
	btn_row.add_child(_deploy_btn)

	_mode_btn = Button.new()
	_mode_btn.text = "New Account"
	_mode_btn.custom_minimum_size = Vector2(126, 42)
	_mode_btn.pressed.connect(_toggle_mode)
	btn_row.add_child(_mode_btn)

	var probe_btn := Button.new()
	probe_btn.text = "Ping Server"
	probe_btn.pressed.connect(_refresh_discovery)
	col.add_child(probe_btn)

	_shard_list = RichTextLabel.new()
	_shard_list.bbcode_enabled = true
	_shard_list.fit_content = true
	_shard_list.custom_minimum_size = Vector2(0, 48)
	_shard_list.add_theme_font_size_override("normal_font_size", 12)
	_shard_list.modulate = Color(0.7, 0.75, 0.82)
	col.add_child(_shard_list)

	# Optional subtle CRT overlay shader
	if AppConfig.enable_crt_overlay:
		var crt := ColorRect.new()
		crt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		crt.set_anchors_preset(Control.PRESET_FULL_RECT)
		var smat := ShaderMaterial.new()
		smat.shader = load("res://shaders/horror_crt.gdshader")
		crt.material = smat
		add_child(crt)

func _make_caption(txt: String) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 12)
	l.modulate = Color(0.62, 0.68, 0.76)
	return l

func _toggle_mode() -> void:
	_mode_register = not _mode_register
	_deploy_btn.text = "Register & Deploy" if _mode_register else "Sign In & Deploy"
	_mode_btn.text = "Use Existing" if _mode_register else "New Account"
	_status_label.text = ""

func _refresh_discovery() -> void:
	AppConfig.server_http_url = _url_input.text.strip_edges().trim_suffix("/")
	AppConfig.server_ws_url = AppConfig.derive_ws_url(AppConfig.server_http_url)
	AppConfig.save_settings()
	_health_label.text = "Checking %s ..." % AppConfig.server_http_url
	ZServerClient.check_health()
	ZServerClient.fetch_servers()

func _on_deploy_pressed() -> void:
	var u: String = _user_input.text.strip_edges()
	var p: String = _pass_input.text
	if u.is_empty() or p.length() < 4:
		_status_label.text = "Enter a username and passphrase."
		HorrorAudio.play_cue("cmd_err", "Comms", -6.0, 0.02)
		return
	AppConfig.server_http_url = _url_input.text.strip_edges().trim_suffix("/")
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
		_health_label.modulate = Color(0.16, 0.76, 0.42)
		_health_label.text = "Online · %s · Wave %d · %d players · %d zombies" % [
			String(info.get("server_id", "shard")),
			int(info.get("wave", 0)),
			int(info.get("players", 0)),
			int(info.get("zombies", 0)),
		]
	else:
		_health_label.modulate = Color(0.92, 0.35, 0.35)
		_health_label.text = "Server unreachable. Run: cargo run -p zs-server"

func _on_servers_listed(servers: Array) -> void:
	if servers.is_empty():
		_shard_list.text = ""
		return
	var lines: Array[String] = ["[b]Discovered Shards[/b]"]
	for s in servers:
		if s is Dictionary:
			lines.append("• %s  —  %s" % [String(s.get("server_id", "shard")), String(s.get("display_name", ""))])
	_shard_list.text = "\n".join(lines)

func _on_conn_state(state_name: String, detail: String) -> void:
	_status_label.text = "%s: %s" % [state_name.capitalize(), detail]

func _on_auth_failed(reason: String) -> void:
	_deploy_btn.disabled = false
	_status_label.text = reason
	HorrorAudio.play_cue("cmd_err", "Comms", -5.0, 0.02)

func _on_auth_succeeded(_card: Dictionary, _server_id: String, _hz: int, _resumed: bool) -> void:
	HorrorAudio.play_cue("cmd_ok", "Comms", -5.0, 0.02)
	get_tree().change_scene_to_file("res://scenes/game_world.tscn")
