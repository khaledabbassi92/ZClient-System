class_name ChatPanel
extends Control
## Reusable chat + command console.
##
##   Enter / T   open chat           /      open with a slash ready
##   Enter       send                Esc    close
##   Up / Down   history             Tab    server-side autocomplete
##
## Anything starting with "/" is sent as a command (the server enforces permissions); anything else
## is chat. A few client-only commands (/clear /fx /volume /netsim /debug) never touch the network.
## The panel talks to the world only through Net and Bus, so it works unchanged on any screen.

signal opened
signal closed

const MAX_PARAGRAPHS := 220

var is_open: bool = false
var _log: RichTextLabel
var _input: LineEdit
var _hint: Label
var _history: Array[String] = []
var _hist_i: int = -1
var _suggestions: Array = []
var _sug_i: int = 0
var _idle: float = 0.0
var _waiting_sug: bool = false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = 18
	offset_right = 18 + 520
	offset_top = -300
	offset_bottom = -18
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 4)
	add_child(col)

	var bg := PanelContainer.new()
	bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_theme_stylebox_override("panel", HorrorTheme.box(Color(0.03, 0.02, 0.02, 0.62), HorrorTheme.RUST.darkened(0.55), 1, 2, 10, 6))
	col.add_child(bg)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.add_theme_font_size_override("normal_font_size", 14)
	_log.add_theme_font_size_override("bold_font_size", 14)
	bg.add_child(_log)

	_hint = UiKit.label("", 12, HorrorTheme.AMBER)
	_hint.visible = false
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_hint)
	_input = LineEdit.new()
	_input.placeholder_text = "say something, or /command ...   (Tab completes, Esc closes)"
	_input.visible = false
	_input.max_length = 240
	_input.text_submitted.connect(_on_submit)
	_input.gui_input.connect(_on_input_key)
	_input.text_changed.connect(func(_t): _suggestions.clear(); _hint.visible = false)
	col.add_child(_input)

	Bus.chat_line.connect(_on_chat)
	Bus.command_result.connect(_on_command_result)
	Bus.system_line.connect(_on_system)
	Bus.announcement.connect(func(actor, text): _append("[color=#d11a20]ANNOUNCEMENT[/color] [color=#d9d0bf]%s[/color] [color=#6e6355]- %s[/color]" % [UiKit.bbcode_escape(text), UiKit.bbcode_escape(actor)]))
	Bus.hive_alert.connect(func(wave, _e, warnings): _append("[color=#7fae5c]THE HIVE ADAPTS (wave %d)%s[/color]" % [wave, "".join(PackedStringArray(warnings.map(func(w): return "\n  - " + UiKit.bbcode_escape(str(w)))))]))
	Bus.autocomplete.connect(_on_autocomplete)
	Bus.chat_prefill.connect(func(t): open(t))
	Bus.run_command.connect(_run)
	_append("[color=#6e6355]-- uplink console ready. Type /help --[/color]")

func _process(delta: float) -> void:
	if is_open:
		return
	_idle += delta
	if _idle > 7.0 and modulate.a > 0.3:
		modulate.a = maxf(0.3, modulate.a - delta * 0.7)

func _touch() -> void:
	_idle = 0.0
	modulate.a = 1.0

func open(prefill: String = "") -> void:
	is_open = true
	_touch()
	_input.visible = true
	_input.text = prefill
	_input.grab_focus()
	_input.caret_column = prefill.length()
	_log.mouse_filter = Control.MOUSE_FILTER_PASS
	opened.emit()

func close() -> void:
	is_open = false
	_input.release_focus()
	_input.visible = false
	_hint.visible = false
	_suggestions.clear()
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch()
	closed.emit()

# --- input ------------------------------------------------------------------------------------
func _on_input_key(ev: InputEvent) -> void:
	if not (ev is InputEventKey) or not ev.pressed:
		return
	match ev.keycode:
		KEY_ESCAPE:
			close()
			_input.accept_event()
		KEY_UP:
			_history_step(1)
			_input.accept_event()
		KEY_DOWN:
			_history_step(-1)
			_input.accept_event()
		KEY_TAB:
			_complete()
			_input.accept_event()

func _history_step(dir: int) -> void:
	if _history.is_empty():
		return
	_hist_i = clampi(_hist_i + dir, -1, _history.size() - 1)
	_input.text = "" if _hist_i < 0 else _history[_history.size() - 1 - _hist_i]
	_input.caret_column = _input.text.length()

func _complete() -> void:
	var t := _input.text
	if not t.begins_with("/"):
		return
	if not _suggestions.is_empty():
		_sug_i = (_sug_i + 1) % _suggestions.size()
		_apply_suggestion()
		return
	_waiting_sug = true
	Net.send_autocomplete(t)

func _on_autocomplete(sugs: Array) -> void:
	if not _waiting_sug or not is_open:
		return
	_waiting_sug = false
	_suggestions = sugs
	_sug_i = 0
	if sugs.is_empty():
		_hint.text = "no completions"
		_hint.visible = true
		return
	_apply_suggestion()

func _apply_suggestion() -> void:
	var s := str(_suggestions[_sug_i])
	var cur := _input.text
	_input.text = s if s.begins_with("/") else (cur.substr(0, cur.rfind(" ") + 1) + s)
	_input.caret_column = _input.text.length()
	var names: PackedStringArray = []
	for x in _suggestions.slice(0, 8):
		names.append(str(x))
	_hint.text = "  ".join(names)
	_hint.visible = true

func _on_submit(text: String) -> void:
	var t := text.strip_edges()
	_hist_i = -1
	if t == "":
		close()
		return
	if _history.is_empty() or _history.back() != t:
		_history.append(t)
	if t.begins_with("/"):
		_run(t)
	else:
		if not Net.send_chat(t):
			_on_system("error", "not connected: message not sent")
	close()

func _run(raw: String) -> void:
	if _local_command(raw):
		return
	_append("[color=#6e6355]> %s[/color]" % UiKit.bbcode_escape(raw))
	if not Net.send_command(raw):
		_on_system("error", "not connected: command not sent")

## Client-only commands. Returns true if handled.
func _local_command(raw: String) -> bool:
	var parts := raw.split(" ", false)
	if parts.is_empty():
		return false
	match parts[0].to_lower():
		"/clear":
			_log.clear()
		"/debug":
			Cfg.show_debug = not Cfg.show_debug
			Bus.settings_changed.emit()
		"/fx":
			Cfg.fx_quality = clampi(int(parts[1]) if parts.size() > 1 else 2, 0, 2)
			Bus.settings_changed.emit()
			_on_system("info", "screen effects quality = %d" % Cfg.fx_quality)
		"/volume":
			Cfg.master_volume = clampf(float(parts[1]) / 100.0 if parts.size() > 1 else 0.9, 0.0, 1.0)
			Bus.settings_changed.emit()
			_on_system("info", "master volume = %d%%" % roundi(Cfg.master_volume * 100.0))
		"/netsim":
			Cfg.netsim_latency_ms = float(parts[1]) if parts.size() > 1 else 0.0
			Cfg.netsim_jitter_ms = float(parts[2]) if parts.size() > 2 else 0.0
			_on_system("warn", "simulating %.0f ms +%.0f ms jitter on every packet (dev tool)" % [Cfg.netsim_latency_ms, Cfg.netsim_jitter_ms])
		_:
			return false
	return true

# --- output -----------------------------------------------------------------------------------
func _stamp() -> String:
	var t := Time.get_time_dict_from_system()
	return "[color=#4f463c]%02d:%02d[/color] " % [t.hour, t.minute]

func _append(bb: String) -> void:
	_log.append_text(_stamp() + bb + "\n")
	while _log.get_paragraph_count() > MAX_PARAGRAPHS:
		_log.remove_paragraph(0)
	_touch()

func _on_chat(sender: String, primary: String, staff: String, text: String) -> void:
	var tags := ""
	if staff != "":
		tags += "[color=#ff4d4d]%s[/color] " % UiKit.bbcode_escape(staff)
	if primary != "":
		tags += "[color=#d6a23a]%s[/color] " % UiKit.bbcode_escape(primary)
	_append("%s[b][color=#e8dfcf]%s[/color][/b][color=#6e6355]:[/color] %s" % [tags, UiKit.bbcode_escape(sender), UiKit.bbcode_escape(text)])

func _on_command_result(_ok: bool, lines: Array) -> void:
	for l in lines:
		_append("[color=#d6a23a]| %s[/color]" % UiKit.bbcode_escape(str(l)))

func _on_system(kind: String, text: String) -> void:
	var color := "#8a8070"
	match kind:
		"error": color = "#ff6b6b"
		"warn": color = "#d6a23a"
	_append("[color=%s]%s %s[/color]" % [color, "!" if kind != "info" else "-", UiKit.bbcode_escape(text)])
