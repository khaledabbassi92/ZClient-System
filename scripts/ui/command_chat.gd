extends CanvasLayer
## Ground-up red & black survival-horror radio chat and command prompt.
## Uses explicit anchor_* + offset_* so the chat box is ALWAYS visible above
## the bottom-left HP readout on every resolution, never fades out of sight,
## and keeps MOUSE_FILTER_IGNORE on every node when closed so mouse look never locks.

enum ChannelFilter { ALL, CHAT, ALERTS, CMD }

const MAX_HISTORY: int = 30
const MAX_ENTRIES: int = 160

# Red & Black horror theme
const COL_BG_IDLE := Color(0.024, 0.014, 0.016, 0.62)
const COL_BG_OPEN := Color(0.020, 0.012, 0.014, 0.90)
const COL_BORDER_IDLE := Color(0.34, 0.095, 0.105, 0.72)
const COL_BORDER_OPEN := Color(0.84, 0.14, 0.16, 0.95)
const COL_BORDER_GLITCH := Color(1.0, 0.22, 0.22, 1.0)
const COL_INPUT_BG := Color(0.045, 0.022, 0.025, 0.98)
const COL_TEXT := Color(0.93, 0.90, 0.87, 0.96)
const COL_MUTED := Color(0.62, 0.54, 0.54, 0.92)
const COL_RED_ACTIVE := Color(0.96, 0.26, 0.26, 1.0)

const HEX_TIME := "#705658"
const HEX_SYSTEM := "#9e7f80"
const HEX_TAG := "#b89f96"
const HEX_STAFF := "#ff383c"
const HEX_SENDER := "#f4f0ea"
const HEX_MSG := "#e0dad4"
const HEX_BROADCAST := "#e6856c"
const HEX_HIVE := "#ff2e33"
const HEX_HIVE_WARN := "#e06c68"
const HEX_CMD_OK := "#7ac492"
const HEX_CMD_DRY := "#d6b56f"
const HEX_ERROR := "#ff4c4c"

var is_open: bool = false

var _panel: PanelContainer
var _panel_style: StyleBoxFlat
var _header_row: HBoxContainer
var _channel_buttons: Dictionary = {}
var _log: RichTextLabel
var _suggest_label: Label
var _input_row: HBoxContainer
var _mode_label: Label
var _input_edit: LineEdit
var _hint_label: Label
var _hairline: ColorRect

var _entries: Array[Dictionary] = []
var _active_filter: ChannelFilter = ChannelFilter.ALL
var _unread: Dictionary = {
	ChannelFilter.CHAT: 0,
	ChannelFilter.ALERTS: 0,
	ChannelFilter.CMD: 0,
}

var _history: Array[String] = []
var _history_idx: int = -1
var _suggestions: Array[String] = []
var _suggest_idx: int = -1
var _suggest_prefix: String = ""
var _applying_completion: bool = false
var _glitch_timer: float = 0.0
var _flicker_phase: float = 0.0

func _ready() -> void:
	layer = 2
	_build_ui()
	GameEventBus.chat_received.connect(_on_chat)
	GameEventBus.announcement_received.connect(_on_announcement)
	GameEventBus.hive_alert_received.connect(_on_hive_alert)
	GameEventBus.command_result_received.connect(_on_command_result)
	GameEventBus.autocomplete_received.connect(_on_autocomplete)
	GameEventBus.server_error_received.connect(_on_error)
	GameEventBus.loot_dropped.connect(_on_loot_dropped)
	GameEventBus.death_summary_received.connect(_on_death_summary)
	GameEventBus.crate_claimed.connect(_on_crate_claimed)
	_push_entry(
		ChannelFilter.CMD,
		"[color=%s]COMMS ONLINE — T to talk · / for commands · Tab cycles.[/color]" % HEX_SYSTEM,
		false
	)

func _build_ui() -> void:
	# Explicit bottom-left anchors & offsets: ALWAYS visible above HP bar (HP ends at -72)
	_panel_style = StyleBoxFlat.new()
	_panel_style.bg_color = COL_BG_IDLE
	_panel_style.border_color = COL_BORDER_IDLE
	_panel_style.set_border_width_all(1)
	_panel_style.border_width_left = 2
	_panel_style.set_corner_radius_all(2)
	_panel_style.content_margin_left = 10
	_panel_style.content_margin_right = 10
	_panel_style.content_margin_top = 8
	_panel_style.content_margin_bottom = 8

	_panel = PanelContainer.new()
	_panel.name = "CommsPanel"
	_panel.anchor_left = 0.0
	_panel.anchor_right = 0.0
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = 24.0
	_panel.offset_right = 468.0
	_panel.offset_top = -316.0
	_panel.offset_bottom = -96.0
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_theme_stylebox_override("panel", _panel_style)
	add_child(_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(col)

	# Header always visible so chat is unmistakably present & horror-themed
	_header_row = HBoxContainer.new()
	_header_row.add_theme_constant_override("separation", 8)
	_header_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_header_row)

	var title := Label.new()
	title.text = "COMMS · ZSERVER"
	title.add_theme_font_size_override("font_size", 10)
	title.modulate = COL_RED_ACTIVE
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_header_row.add_child(title)

	for item in [
		[ChannelFilter.ALL, "All"],
		[ChannelFilter.CHAT, "Radio"],
		[ChannelFilter.ALERTS, "Hive"],
		[ChannelFilter.CMD, "Cmd"],
	]:
		var ch_id: ChannelFilter = item[0]
		var btn := Button.new()
		btn.text = item[1]
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_theme_font_size_override("font_size", 11)
		btn.pressed.connect(func(): _set_filter(ch_id))
		_channel_buttons[ch_id] = [btn, String(item[1])]
		_header_row.add_child(btn)

	_hairline = ColorRect.new()
	_hairline.color = Color(0.58, 0.14, 0.15, 0.55)
	_hairline.custom_minimum_size = Vector2(0, 1)
	_hairline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_hairline)

	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.scroll_active = false
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("normal_font_size", 12)
	_log.add_theme_color_override("default_color", COL_TEXT)
	_log.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_log.add_theme_constant_override("shadow_offset_y", 1)
	_log.add_theme_constant_override("line_separation", 2)
	col.add_child(_log)

	_suggest_label = Label.new()
	_suggest_label.visible = false
	_suggest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_suggest_label.add_theme_font_size_override("font_size", 11)
	_suggest_label.modulate = Color(0.92, 0.72, 0.52)
	_suggest_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_suggest_label)

	_hint_label = Label.new()
	_hint_label.text = "[T] Transmit   [/] Command"
	_hint_label.add_theme_font_size_override("font_size", 10)
	_hint_label.modulate = Color(0.62, 0.48, 0.48, 0.85)
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_hint_label)

	_input_row = HBoxContainer.new()
	_input_row.visible = false
	_input_row.add_theme_constant_override("separation", 6)
	col.add_child(_input_row)

	_mode_label = Label.new()
	_mode_label.text = "RADIO ›"
	_mode_label.custom_minimum_size = Vector2(56, 0)
	_mode_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_mode_label.add_theme_font_size_override("font_size", 10)
	_mode_label.modulate = COL_RED_ACTIVE
	_input_row.add_child(_mode_label)

	_input_edit = LineEdit.new()
	_input_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input_edit.custom_minimum_size = Vector2(0, 30)
	_input_edit.placeholder_text = "Type message or /command"
	var in_style := StyleBoxFlat.new()
	in_style.bg_color = COL_INPUT_BG
	in_style.border_color = COL_BORDER_OPEN
	in_style.set_border_width_all(1)
	in_style.set_corner_radius_all(2)
	in_style.content_margin_left = 8
	in_style.content_margin_right = 8
	_input_edit.add_theme_stylebox_override("normal", in_style)
	_input_edit.add_theme_stylebox_override("focus", in_style)
	_input_edit.add_theme_color_override("font_color", COL_TEXT)
	_input_edit.add_theme_color_override("font_placeholder_color", Color(0.50, 0.42, 0.42, 0.9))
	_input_edit.add_theme_font_size_override("font_size", 12)
	_input_edit.text_submitted.connect(_on_submit)
	_input_edit.text_changed.connect(_on_input_changed)
	_input_edit.gui_input.connect(_on_input_key)
	_input_row.add_child(_input_edit)

	_update_channel_styles()

func _process(delta: float) -> void:
	_flicker_phase += delta
	if _glitch_timer > 0.0:
		_glitch_timer = maxf(0.0, _glitch_timer - delta)
		var strength: float = clampf(_glitch_timer / 0.85, 0.0, 1.0)
		var jitter_x: float = sin(_flicker_phase * 58.0) * 2.5 * strength
		_panel.offset_left = 24.0 + jitter_x
		_panel.offset_right = 468.0 + jitter_x
		_panel_style.border_color = (COL_BORDER_OPEN if is_open else COL_BORDER_IDLE).lerp(COL_BORDER_GLITCH, strength)
	else:
		_panel.offset_left = 24.0
		_panel.offset_right = 468.0
		_panel_style.border_color = _panel_style.border_color.lerp(
			COL_BORDER_OPEN if is_open else COL_BORDER_IDLE,
			minf(1.0, delta * 10.0)
		)

	_panel_style.bg_color = _panel_style.bg_color.lerp(
		COL_BG_OPEN if is_open else COL_BG_IDLE,
		minf(1.0, delta * 10.0)
	)

func _input(event: InputEvent) -> void:
	if is_open:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_close_chat()
			get_viewport().set_input_as_handled()
		return
	var hud := get_parent().get_node_or_null("GameHUD")
	if hud != null and hud.has_method("is_pause_open") and bool(hud.call("is_pause_open")):
		return
	var term := get_parent().get_node_or_null("SectorTerminal")
	if term != null and bool(term.get("is_open")):
		return
	if event.is_action_pressed("chat_open"):
		_open_chat("")
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("command_open"):
		_open_chat("/")
		get_viewport().set_input_as_handled()

func _open_chat(prefill: String) -> void:
	is_open = true
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	for pair in _channel_buttons.values():
		var btn: Button = pair[0]
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_hint_label.visible = false
	_input_row.visible = true
	_log.scroll_active = true
	_clear_suggestions()
	_input_edit.text = prefill
	_update_mode_indicator(prefill)
	_input_edit.caret_column = prefill.length()
	_input_edit.grab_focus()
	_unread[_active_filter] = 0
	_update_channel_styles()
	GameEventBus.chat_focus_changed.emit(true)

func _close_chat() -> void:
	is_open = false
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for pair in _channel_buttons.values():
		var btn: Button = pair[0]
		btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_label.visible = true
	_input_row.visible = false
	_log.scroll_active = false
	_clear_suggestions()
	_input_edit.release_focus()
	GameEventBus.chat_focus_changed.emit(false)

func _set_filter(ch: ChannelFilter) -> void:
	_active_filter = ch
	if ch == ChannelFilter.ALL:
		_unread[ChannelFilter.CHAT] = 0
		_unread[ChannelFilter.ALERTS] = 0
		_unread[ChannelFilter.CMD] = 0
	else:
		_unread[ch] = 0
	_update_channel_styles()
	_rebuild_log()
	if is_open:
		_input_edit.grab_focus()

func _update_channel_styles() -> void:
	for key in _channel_buttons.keys():
		var pair: Array = _channel_buttons[key]
		var btn: Button = pair[0]
		var base_label: String = pair[1]
		var count: int = int(_unread.get(key, 0)) if key != ChannelFilter.ALL else 0
		btn.text = "%s %d" % [base_label, count] if count > 0 else base_label
		if key == _active_filter:
			btn.modulate = COL_TEXT
		elif count > 0:
			btn.modulate = COL_RED_ACTIVE
		else:
			btn.modulate = COL_MUTED

func _on_input_changed(new_text: String) -> void:
	_update_mode_indicator(new_text)
	if not _applying_completion:
		_clear_suggestions()

func _update_mode_indicator(txt: String) -> void:
	if txt.begins_with("/"):
		_mode_label.text = "CMD ›"
		_mode_label.modulate = Color(0.95, 0.72, 0.50)
	else:
		_mode_label.text = "RADIO ›"
		_mode_label.modulate = COL_RED_ACTIVE

func _clear_suggestions() -> void:
	_suggestions.clear()
	_suggest_idx = -1
	_suggest_prefix = ""
	_suggest_label.visible = false
	_suggest_label.text = ""

func _on_input_key(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed):
		return
	match event.keycode:
		KEY_ESCAPE:
			_close_chat()
			get_viewport().set_input_as_handled()
		KEY_TAB:
			var txt: String = _input_edit.text
			if txt.begins_with("/"):
				if not _suggestions.is_empty() and (_suggest_prefix == txt or _suggestions.has(txt)):
					_suggest_idx = (_suggest_idx + 1) % _suggestions.size()
					_apply_completion(_suggestions[_suggest_idx])
				else:
					_suggest_prefix = txt
					ZServerClient.request_autocomplete(txt)
			get_viewport().set_input_as_handled()
		KEY_UP:
			if not _history.is_empty():
				_history_idx = clampi(_history_idx + 1, 0, _history.size() - 1)
				_input_edit.text = _history[_history_idx]
				_input_edit.caret_column = _input_edit.text.length()
				_update_mode_indicator(_input_edit.text)
			get_viewport().set_input_as_handled()
		KEY_DOWN:
			if _history_idx > 0:
				_history_idx -= 1
				_input_edit.text = _history[_history_idx]
				_input_edit.caret_column = _input_edit.text.length()
			else:
				_history_idx = -1
				_input_edit.text = ""
			_update_mode_indicator(_input_edit.text)
			get_viewport().set_input_as_handled()
		KEY_PAGEUP:
			_scroll_log(-90.0)
			get_viewport().set_input_as_handled()
		KEY_PAGEDOWN:
			_scroll_log(90.0)
			get_viewport().set_input_as_handled()

func _scroll_log(delta_y: float) -> void:
	var bar := _log.get_v_scroll_bar()
	if bar != null:
		bar.value = clampf(bar.value + delta_y, bar.min_value, bar.max_value)

func _apply_completion(value: String) -> void:
	_applying_completion = true
	_input_edit.text = value
	_input_edit.caret_column = value.length()
	_applying_completion = false
	_update_mode_indicator(value)
	_render_suggestions()

func _render_suggestions() -> void:
	if _suggestions.is_empty():
		_suggest_label.visible = false
		return
	var preview: Array[String] = []
	var limit: int = mini(6, _suggestions.size())
	for i in range(limit):
		var s: String = _suggestions[i]
		preview.append("[%s]" % s if i == _suggest_idx else s)
	if _suggestions.size() > limit:
		preview.append("+%d" % (_suggestions.size() - limit))
	_suggest_label.text = "  ·  ".join(preview)
	_suggest_label.visible = true

func _on_submit(raw: String) -> void:
	var txt: String = raw.strip_edges()
	if not txt.is_empty():
		if _history.is_empty() or _history[0] != txt:
			_history.push_front(txt)
			if _history.size() > MAX_HISTORY:
				_history.pop_back()
		_history_idx = -1
		ZServerClient.send_chat(txt)
	_close_chat()

func _on_autocomplete(suggestions: Array) -> void:
	_suggestions.clear()
	for s in suggestions:
		var item: String = String(s).strip_edges()
		if item != "":
			_suggestions.append(item)
	if _suggestions.is_empty():
		_suggest_label.visible = false
		return
	_suggest_idx = 0
	_apply_completion(_suggestions[0])
	if _suggestions.size() == 1:
		_suggest_label.visible = false

static func _esc(text: String) -> String:
	return text.replace("[", "[lb]")

static func _stamp() -> String:
	var t: Dictionary = Time.get_time_dict_from_system()
	return "[color=%s]%02d:%02d[/color] " % [HEX_TIME, int(t.get("hour", 0)), int(t.get("minute", 0))]

func _on_chat(sender: String, primary_tag: Variant, staff_tag: Variant, msg: String) -> void:
	var tags: String = ""
	if staff_tag != null and String(staff_tag) != "":
		tags += "[color=%s][lb]%s][/color] " % [HEX_STAFF, _esc(String(staff_tag))]
	if primary_tag != null and String(primary_tag) != "":
		tags += "[color=%s][lb]%s][/color] " % [HEX_TAG, _esc(String(primary_tag))]
	_push_entry(
		ChannelFilter.CHAT,
		"%s%s[color=%s][b]%s[/b][/color]  [color=%s]%s[/color]" % [
			_stamp(), tags, HEX_SENDER, _esc(sender), HEX_MSG, _esc(msg)
		],
		false
	)

func _on_announcement(actor: String, msg: String) -> void:
	_glitch_timer = maxf(_glitch_timer, 0.45)
	_push_entry(
		ChannelFilter.ALERTS,
		"%s[color=%s][b]%s[/b]  %s[/color]" % [_stamp(), HEX_BROADCAST, _esc(actor), _esc(msg)],
		true
	)

func _on_hive_alert(wave: int, event_name: Variant, warnings: Array) -> void:
	_glitch_timer = 0.85
	if event_name != null and String(event_name) != "":
		_push_entry(
			ChannelFilter.ALERTS,
			"%s[color=%s][b]HIVE · Wave %d[/b]  %s[/color]" % [_stamp(), HEX_HIVE, wave, _esc(String(event_name))],
			true
		)
	for w in warnings:
		var line: String = String(w).strip_edges()
		if line != "":
			_push_entry(ChannelFilter.ALERTS, "%s[color=%s]%s[/color]" % [_stamp(), HEX_HIVE_WARN, _esc(line)], true)

func _on_command_result(output: Dictionary) -> void:
	var ok: bool = bool(output.get("ok", true))
	var dry: bool = bool(output.get("dry_run", false))
	var col: String = HEX_CMD_DRY if dry else (HEX_CMD_OK if ok else HEX_ERROR)
	if not ok:
		_glitch_timer = maxf(_glitch_timer, 0.30)
	for line in output.get("lines", []):
		_push_entry(ChannelFilter.CMD, "%s[color=%s]%s[/color]" % [_stamp(), col, _esc(String(line))], not ok)

func _on_error(msg: String) -> void:
	_glitch_timer = maxf(_glitch_timer, 0.42)
	_push_entry(ChannelFilter.CMD, "%s[color=%s]Error · %s[/color]" % [_stamp(), HEX_ERROR, _esc(msg)], true)

func _on_loot_dropped(_item_id: String, display_name: String, qty: int, cash: int, bag_full: bool) -> void:
	if bag_full:
		_push_entry(ChannelFilter.ALERTS, "%s[color=%s]BAG FULL · Missed %dx %s[/color]" % [_stamp(), HEX_ERROR, qty, _esc(display_name)], true)
	else:
		var extra: String = " (+$%d)" % cash if cash > 0 else ""
		_push_entry(ChannelFilter.ALERTS, "%s[color=%s]LOOT · +%dx %s%s[/color]" % [_stamp(), HEX_CMD_DRY, qty, _esc(display_name), extra], false)

func _on_crate_claimed(cid: int, cash: int, item_id: Variant, qty: int) -> void:
	var extra: String = " · +%dx %s" % [qty, _esc(String(item_id))] if item_id != null and String(item_id) != "" else ""
	_push_entry(ChannelFilter.ALERTS, "%s[color=%s]CRATE #%d · +$%d%s[/color]" % [_stamp(), HEX_CMD_DRY, cid, cash, extra], false)

func _on_death_summary(_mode: String, carried_lost: int, repair_fee: int, _items: Array, dur_lost: int) -> void:
	_glitch_timer = maxf(_glitch_timer, 0.70)
	var line: String = "DOWNED · -$%d carried · -%d durability" % [carried_lost, dur_lost]
	if repair_fee > 0:
		line = "DOWNED · -$%d repair · -%d durability" % [repair_fee, dur_lost]
	_push_entry(ChannelFilter.ALERTS, "%s[color=%s]%s[/color]" % [_stamp(), HEX_HIVE, line], true)

func _push_entry(channel: ChannelFilter, bbcode: String, _urgent: bool) -> void:
	_entries.append({"ch": channel, "bbcode": bbcode})
	if _entries.size() > MAX_ENTRIES:
		_entries.pop_front()
	if _active_filter == ChannelFilter.ALL or _active_filter == channel:
		_log.append_text(bbcode + "\n")
	else:
		_unread[channel] = int(_unread.get(channel, 0)) + 1
		_update_channel_styles()

func _rebuild_log() -> void:
	_log.clear()
	for entry in _entries:
		if _active_filter == ChannelFilter.ALL or _active_filter == entry["ch"]:
			_log.append_text(String(entry["bbcode"]) + "\n")
