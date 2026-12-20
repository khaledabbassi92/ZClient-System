extends CanvasLayer
## Horror quarantine radio log & executable command console.
## Press T to chat, / to run server commands, Tab for live server autocomplete,
## and Up/Down to cycle sent command history.

var is_open: bool = false
var _log: RichTextLabel
var _chat_input: LineEdit
var _panel: PanelContainer
var _suggest_label: Label

var _history: Array[String] = []
var _history_idx: int = -1
var _suggestions: Array = []

func _ready() -> void:
	_build_ui()
	GameEventBus.chat_received.connect(_on_chat)
	GameEventBus.announcement_received.connect(_on_announcement)
	GameEventBus.hive_alert_received.connect(_on_hive_alert)
	GameEventBus.command_result_received.connect(_on_command_result)
	GameEventBus.autocomplete_received.connect(_on_autocomplete)
	GameEventBus.server_error_received.connect(_on_error)
	_append("[color=#7c8798]Radio link online. Press T to talk or / to run commands (Tab autocompletes).[/color]")

func _exit_tree() -> void:
	if is_open:
		_release_chat_state()

func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_panel.position = Vector2(24, -310)
	_panel.custom_minimum_size = Vector2(490, 236)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.048, 0.065, 0.72)
	style.border_color = Color(0.22, 0.26, 0.34, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	_panel.add_theme_stylebox_override("panel", style)
	add_child(_panel)

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 6)
	_panel.add_child(col)

	_log = RichTextLabel.new()
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("normal_font_size", 12)
	col.add_child(_log)

	_suggest_label = Label.new()
	_suggest_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_suggest_label.visible = false
	_suggest_label.add_theme_font_size_override("font_size", 11)
	_suggest_label.modulate = Color(0.95, 0.68, 0.24)
	col.add_child(_suggest_label)

	_chat_input = LineEdit.new()
	_chat_input.visible = false
	_chat_input.placeholder_text = "Message or /command (Tab autocomplete, Enter send, Esc close)"
	_chat_input.text_submitted.connect(_on_submit)
	_chat_input.gui_input.connect(_on_input_key)
	_chat_input.focus_exited.connect(_on_focus_exited)
	col.add_child(_chat_input)

func _input(event: InputEvent) -> void:
	if is_open and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_chat()
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if is_open or InputController.has_lock(InputController.LOCK_PAUSE):
		return
	if event.is_action_pressed("chat_open"):
		_open_chat("")
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("command_open"):
		_open_chat("/")
		get_viewport().set_input_as_handled()

func _open_chat(prefill: String) -> void:
	is_open = true
	_chat_input.visible = true
	_chat_input.text = prefill
	_chat_input.caret_column = prefill.length()
	InputController.acquire_lock(InputController.LOCK_CHAT)
	GameEventBus.chat_focus_changed.emit(true)
	_chat_input.grab_focus()

func close_chat() -> void:
	if not is_open:
		return
	_release_chat_state()

func _release_chat_state() -> void:
	is_open = false
	_chat_input.visible = false
	_suggest_label.visible = false
	if is_instance_valid(_chat_input) and _chat_input.has_focus():
		_chat_input.release_focus()
	InputController.release_lock(InputController.LOCK_CHAT)
	GameEventBus.chat_focus_changed.emit(false)

func _on_focus_exited() -> void:
	call_deferred("_check_lost_focus")

func _check_lost_focus() -> void:
	if is_open and is_instance_valid(_chat_input) and not _chat_input.has_focus():
		close_chat()

func _on_input_key(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	match event.keycode:
		KEY_ESCAPE:
			close_chat()
			get_viewport().set_input_as_handled()
		KEY_TAB:
			var txt: String = _chat_input.text
			if txt.begins_with("/"):
				ZServerClient.request_autocomplete(txt)
			get_viewport().set_input_as_handled()
		KEY_UP:
			if not _history.is_empty():
				_history_idx = clampi(_history_idx + 1, 0, _history.size() - 1)
				_chat_input.text = _history[_history_idx]
				_chat_input.caret_column = _chat_input.text.length()
			get_viewport().set_input_as_handled()
		KEY_DOWN:
			if _history_idx > 0:
				_history_idx -= 1
				_chat_input.text = _history[_history_idx]
				_chat_input.caret_column = _chat_input.text.length()
			else:
				_history_idx = -1
				_chat_input.text = ""
			get_viewport().set_input_as_handled()

func _on_submit(raw: String) -> void:
	var txt: String = raw.strip_edges()
	if not txt.is_empty():
		_history.push_front(txt)
		if _history.size() > 30:
			_history.pop_back()
		_history_idx = -1
		ZServerClient.send_chat(txt)
	_close_chat()

func _on_autocomplete(suggestions: Array) -> void:
	_suggestions = suggestions
	if suggestions.is_empty():
		_suggest_label.visible = false
		return
	if suggestions.size() == 1:
		_chat_input.text = String(suggestions[0])
		_chat_input.caret_column = _chat_input.text.length()
		_suggest_label.visible = false
	else:
		_suggest_label.visible = true
		var preview: Array[String] = []
		for i in range(mini(6, suggestions.size())):
			preview.append(String(suggestions[i]))
		_suggest_label.text = "Suggestions: " + "  ·  ".join(preview)

static func _esc(text: String) -> String:
	return text.replace("[", "[lb]")

func _on_chat(sender: String, primary_tag: Variant, staff_tag: Variant, msg: String) -> void:
	var tags: String = ""
	if staff_tag != null and String(staff_tag) != "":
		tags += "[color=#ef4444][lb]%s][/color] " % _esc(String(staff_tag))
	if primary_tag != null and String(primary_tag) != "":
		tags += "[color=#d97706][lb]%s][/color] " % _esc(String(primary_tag))
	_append("%s[b]%s[/b]: %s" % [tags, _esc(sender), _esc(msg)])

func _on_announcement(actor: String, msg: String) -> void:
	_append("[color=#f59e0b][b]BROADCAST (%s):[/b] %s[/color]" % [_esc(actor), _esc(msg)])

func _on_hive_alert(wave: int, event_name: Variant, warnings: Array) -> void:
	if event_name != null and String(event_name) != "":
		_append("[color=#dc2626][b]WAVE %d EVENT:[/b] %s[/color]" % [wave, _esc(String(event_name))])
	for w in warnings:
		_append("[color=#d97706]%s[/color]" % _esc(String(w)))

func _on_command_result(output: Dictionary) -> void:
	var ok: bool = bool(output.get("ok", true))
	var dry: bool = bool(output.get("dry_run", false))
	var col: String = "#f59e0b" if dry else ("#34d399" if ok else "#f87171")
	for line in output.get("lines", []):
		_append("[color=%s]%s[/color]" % [col, _esc(String(line))])

func _on_error(msg: String) -> void:
	_append("[color=#f87171]ERROR: %s[/color]" % _esc(msg))

func _append(bbcode: String) -> void:
	_log.append_text(bbcode + "\n")
