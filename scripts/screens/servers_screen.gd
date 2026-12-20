extends Screen
## Sector list from /api/v1/servers. With one central server you can join the one you are
## talking to; other rows are shown but locked (transfer tickets exist server-side, but cross-
## server hand-off is not wired in this client yet).

var _list: VBoxContainer

func _build() -> void:
	var col := centered_panel(760)
	col.add_child(UiKit.label("SECTORS", 30, HorrorTheme.BLOOD_HI))
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	col.add_child(_list)
	col.add_child(UiKit.button("BACK", func(): goto("menu"), Vector2(160, 40)))
	_load()

func _load() -> void:
	_list.add_child(UiKit.label("scanning sectors ...", 14, HorrorTheme.DIM))
	var r := await Session.fetch_servers()
	if not is_inside_tree():
		return
	for c in _list.get_children():
		c.queue_free()
	if not r.ok or typeof(r.data) != TYPE_ARRAY:
		_list.add_child(UiKit.label("Could not read sector list: %s" % str(r.error), 14, Color("ff8a80")))
		return
	for s in r.data:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var name := UiKit.label(str(s.get("display_name", "?")), 16)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name)
		row.add_child(UiKit.label("%s | %s" % [str(s.get("mode", "")), str(s.get("map_name", ""))], 13, HorrorTheme.DIM))
		row.add_child(UiKit.label("%d/%d" % [int(s.get("current_players", 0)), int(s.get("max_players", 0))], 15, HorrorTheme.AMBER))
		var online := str(s.get("status", "")) == "online"
		var here := str(s.get("server_id", "")) == Session.server_id
		var join := UiKit.button("JOIN" if (online and here) else ("LOCKED" if online else "OFFLINE"),
				func(): goto("game"), Vector2(110, 36))
		join.disabled = not (online and here)
		row.add_child(join)
		_list.add_child(row)
