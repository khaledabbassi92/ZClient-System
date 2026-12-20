extends Screen
## Main menu. Shows live server status (refreshed every few seconds, only while visible).

var _status: Label
var _timer: Timer

func _build() -> void:
	HorrorAudio.set_context("menu")
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "bottom", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	add_child(margin)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 40)
	margin.add_child(hb)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(left)
	left.add_child(UiKit.spacer(40))
	var title := GlitchLabel.new()
	title.text = "AEGIS\nQUARANTINE"
	title.add_theme_font_size_override("font_size", 68)
	title.add_theme_color_override("font_color", HorrorTheme.BLOOD_HI)
	left.add_child(title)
	left.add_child(UiKit.label("SECTOR-01 // CONTAINMENT BREACH IN PROGRESS", 14, HorrorTheme.DIM))
	left.add_child(UiKit.spacer(28))
	left.add_child(UiKit.button("PLAY", func(): goto("game")))
	left.add_child(UiKit.button("SECTORS", func(): goto("servers")))
	left.add_child(UiKit.button("OPERATIVE FILE", func(): goto("profile")))
	left.add_child(UiKit.button("SETTINGS", func(): goto("settings")))
	left.add_child(UiKit.button("DISCONNECT", _logout))
	left.add_child(UiKit.button("EXIT", func(): get_tree().quit()))

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(340, 0)
	hb.add_child(right)
	var panel := PanelContainer.new()
	right.add_child(panel)
	var pc := VBoxContainer.new()
	pc.add_theme_constant_override("separation", 6)
	panel.add_child(pc)
	pc.add_child(UiKit.label("OPERATIVE", 12, HorrorTheme.DIM))
	pc.add_child(UiKit.label(Session.username, 22))
	var tags := ""
	for r in Session.card.get("identity", {}).get("staff_roles", []):
		tags += str(r.get("short_tag", "[%s]" % str(r.get("rank_id", "?")))) + " "
	var primary: Variant = Session.card.get("identity", {}).get("primary_identity")
	if typeof(primary) == TYPE_DICTIONARY:
		tags += str(primary.get("short_tag", ""))
	pc.add_child(UiKit.label(tags, 14, HorrorTheme.STAFF_RED if Session.is_staff else HorrorTheme.AMBER))
	pc.add_child(UiKit.label("LEVEL %d" % Session.level(), 14, HorrorTheme.DIM))
	pc.add_child(UiKit.spacer(10))
	pc.add_child(UiKit.label("SECTOR STATUS", 12, HorrorTheme.DIM))
	_status = UiKit.label("scanning ...", 14, HorrorTheme.SICK)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pc.add_child(_status)

	_timer = Timer.new()
	_timer.wait_time = 5.0
	_timer.autostart = true
	_timer.timeout.connect(_refresh)
	add_child(_timer)
	_refresh()

func _refresh() -> void:
	var r := await Net.http(HTTPClient.METHOD_GET, "/health")
	if not is_inside_tree():
		return
	if r.ok and typeof(r.data) == TYPE_DICTIONARY:
		var d: Dictionary = r.data
		_status.text = "%s\nwave %d  |  %d operatives  |  %d hostiles" % [
			str(d.get("display_name", "?")), int(d.get("wave", 0)), int(d.get("players", 0)), int(d.get("zombies", 0))]
		_status.add_theme_color_override("font_color", HorrorTheme.SICK)
	else:
		_status.text = "NO SIGNAL"
		_status.add_theme_color_override("font_color", Color("ff6b6b"))

func _logout() -> void:
	Net.disconnect_game()
	Session.clear()
	goto("login")
