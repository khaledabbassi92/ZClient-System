extends Screen
## Identify yourself: log in, register, or (once, on a fresh server) claim the Overseer account.

var _user: LineEdit
var _pass: LineEdit
var _host: LineEdit
var _status: Label
var _buttons: Array[Button] = []
var _claim_btn: Button

func _build() -> void:
	var col := centered_panel(480)
	var title := GlitchLabel.new()
	title.text = "IDENTIFY YOURSELF"
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", HorrorTheme.BLOOD_HI)
	col.add_child(title)
	col.add_child(UiKit.label(Session.server_name if Session.server_name != "" else "UNKNOWN SECTOR", 14, HorrorTheme.DIM))
	col.add_child(UiKit.spacer(6))
	_user = UiKit.line_edit("operative callsign", false, Cfg.last_username)
	_pass = UiKit.line_edit("passphrase", true)
	col.add_child(_user)
	col.add_child(_pass)
	_status = UiKit.label("", 14, HorrorTheme.AMBER)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 40)
	col.add_child(_status)
	var login := UiKit.button("ENTER THE QUARANTINE ZONE", _on_login)
	var reg := UiKit.button("REGISTER NEW OPERATIVE", _on_register)
	_claim_btn = UiKit.button("CLAIM OVERSEER  (first-time setup)", _on_claim)
	_claim_btn.visible = Session.bootstrap_open
	_buttons = [login, reg, _claim_btn]
	for b in _buttons:
		col.add_child(b)
	col.add_child(UiKit.spacer(4))
	var row := HBoxContainer.new()
	row.add_child(UiKit.label("server ", 13, HorrorTheme.DIM))
	_host = UiKit.line_edit("host:port", false, Cfg.host)
	_host.custom_minimum_size = Vector2(220, 30)
	_host.text_submitted.connect(func(_t): _apply_host())
	_host.focus_exited.connect(_apply_host)
	row.add_child(_host)
	col.add_child(row)
	col.add_child(UiKit.label("callsign: 3-24 letters/digits/_/-   passphrase: 8+ characters", 12, HorrorTheme.DIM))
	_pass.text_submitted.connect(func(_t): _on_login())
	_user.text_submitted.connect(func(_t): _pass.grab_focus())
	(_pass if Cfg.last_username != "" else _user).grab_focus.call_deferred()

func _apply_host() -> void:
	var h := _host.text.strip_edges()
	if h != "" and h != Cfg.host:
		Cfg.host = h
		Cfg.save_settings()
		var r := await Session.server_status()
		if is_inside_tree():
			_claim_btn.visible = Session.bootstrap_open
			_set_status(("Server reachable: " + Session.server_name) if r.ok else str(r.error), r.ok)

func _set_status(text: String, ok: bool = false) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", HorrorTheme.SICK if ok else Color("ff8a80"))

func _busy(b: bool) -> void:
	for btn in _buttons:
		btn.disabled = b
	_user.editable = not b
	_pass.editable = not b

func _credentials() -> Array:
	return [_user.text.strip_edges(), _pass.text]

func _do(kind: String) -> void:
	var c := _credentials()
	if c[0] == "" or c[1] == "":
		_set_status("Enter a callsign and passphrase.")
		HorrorAudio.play_ui("creak", -14.0)
		return
	_busy(true)
	_set_status("Authenticating ...", true)
	var r: Dictionary
	match kind:
		"register":
			r = await Session.register(c[0], c[1])
		"claim":
			r = await Session.claim_overseer(c[0], c[1])
		_:
			r = await Session.login(c[0], c[1])
	if not is_inside_tree():
		return
	_busy(false)
	if r.ok:
		HorrorAudio.play_ui("stinger", -12.0)
		goto("menu")
	else:
		_set_status(str(r.error))
		HorrorAudio.play_ui("creak", -12.0)
		_pass.text = ""
		_pass.grab_focus()

func _on_login() -> void:
	_do("login")

func _on_register() -> void:
	_do("register")

func _on_claim() -> void:
	_do("claim")
