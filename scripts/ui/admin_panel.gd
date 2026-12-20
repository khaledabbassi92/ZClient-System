class_name AdminPanel
extends PanelContainer
## Staff tools. Every button just sends a normal slash command: the SERVER decides whether the
## account may run it. Hiding this panel from non-staff is a convenience, not security.
## Toggle with F10 (staff accounts only).

var _players_box: VBoxContainer
var _announce: LineEdit
var _acc: float = 0.0

func _ready() -> void:
	visible = false
	set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	custom_minimum_size = Vector2(360, 0)
	offset_left = -392
	offset_right = -16
	offset_top = -250
	offset_bottom = 250
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)
	var title := UiKit.label("STAFF CONSOLE", 20, HorrorTheme.STAFF_RED)
	col.add_child(title)
	var roles := PackedStringArray()
	for r in Session.staff_roles:
		roles.append(str(r.get("rank_id", r.get("short_tag", "?"))))
	col.add_child(UiKit.label(", ".join(roles), 12, HorrorTheme.DIM))

	col.add_child(UiKit.label("QUICK COMMANDS", 12, HorrorTheme.DIM))
	var grid := GridContainer.new()
	grid.columns = 2
	for c in ["/who", "/server info", "/wave status", "/wave start", "/rank list", "/rank tree", "/rank diagnose", "/help"]:
		var b := UiKit.button(c, func(): Bus.run_command.emit(c), Vector2(140, 30))
		b.add_theme_font_size_override("font_size", 13)
		grid.add_child(b)
	col.add_child(grid)

	col.add_child(UiKit.label("BROADCAST", 12, HorrorTheme.DIM))
	_announce = UiKit.line_edit("announcement text")
	_announce.custom_minimum_size = Vector2(0, 32)
	_announce.text_submitted.connect(func(_t): _send_announce())
	col.add_child(_announce)
	col.add_child(UiKit.button("ANNOUNCE", _send_announce, Vector2(0, 30)))

	col.add_child(UiKit.label("DIFFICULTY", 12, HorrorTheme.DIM))
	var diff := OptionButton.new()
	for d in ["containment", "hazard", "protocol_zero", "extinction"]:
		diff.add_item(d)
	diff.item_selected.connect(func(i): Bus.run_command.emit("/difficulty " + diff.get_item_text(i)))
	col.add_child(diff)

	col.add_child(UiKit.label("SPAWN HOSTILE (x1)", 12, HorrorTheme.DIM))
	var sp := OptionButton.new()
	for z in Session.zombie_ids:
		sp.add_item(str(z))
	col.add_child(sp)
	col.add_child(UiKit.button("SPAWN", func(): Bus.run_command.emit("/zombie spawn %s 1" % sp.get_item_text(sp.selected)), Vector2(0, 30)))

	col.add_child(UiKit.label("OPERATIVES ONLINE  (click: fill command)", 12, HorrorTheme.DIM))
	_players_box = VBoxContainer.new()
	col.add_child(_players_box)

func _send_announce() -> void:
	var t := _announce.text.strip_edges()
	if t != "":
		Bus.run_command.emit("/announce " + t)
		_announce.text = ""

func toggle() -> void:
	visible = not visible
	if visible:
		_refresh_players()

func _process(delta: float) -> void:
	if not visible:
		return
	_acc += delta
	if _acc > 1.0:
		_acc = 0.0
		_refresh_players()

func _refresh_players() -> void:
	for c in _players_box.get_children():
		c.queue_free()
	if WorldSync.latest == null:
		return
	for key in WorldSync.latest.players:
		var p: EntState = WorldSync.latest.players[key]
		var row := HBoxContainer.new()
		row.add_child(UiKit.label("%s  L%d" % [p.name, p.level], 13, HorrorTheme.BONE if p.alive else HorrorTheme.BLOOD_HI))
		row.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for act in ["inspect", "warn", "mute", "kick"]:
			var b := UiKit.button(act, func(): _fill(act, p.name), Vector2(0, 26))
			b.add_theme_font_size_override("font_size", 11)
			row.add_child(b)
		_players_box.add_child(row)

func _fill(action: String, player_name: String) -> void:
	match action:
		"inspect": Bus.run_command.emit("/rank inspect " + player_name)
		"warn": Bus.chat_prefill.emit("/warn %s " % player_name)
		"mute": Bus.chat_prefill.emit("/mute %s 10m " % player_name)
		"kick": Bus.chat_prefill.emit("/kick %s " % player_name)
