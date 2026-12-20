extends Screen
## Terminal-style start-up: loads the procedural audio on a background thread, probes the server,
## then continues. If the server is unreachable it keeps retrying and says why.

var _log: RichTextLabel
var _bar: ProgressBar
var _retry_at: float = 0.0
var _probing: bool = false
var _finished: bool = false

func _build() -> void:
	var col := centered_panel(640)
	var title := GlitchLabel.new()
	title.text = "AEGIS QUARANTINE"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", HorrorTheme.BLOOD_HI)
	col.add_child(title)
	col.add_child(UiKit.label("CLIENT v%d  //  SECTOR UPLINK" % Cfg.CLIENT_VERSION, 13, HorrorTheme.DIM))
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.custom_minimum_size = Vector2(0, 190)
	_log.scroll_following = true
	_log.add_theme_color_override("default_color", HorrorTheme.SICK)
	col.add_child(_log)
	_bar = ProgressBar.new()
	_bar.max_value = 1.0
	_bar.custom_minimum_size = Vector2(0, 14)
	_bar.show_percentage = false
	col.add_child(_bar)
	say("> BOOT SEQUENCE INITIATED")
	say("> SYNTHESISING AMBIENT SIGNAL BANK ...")
	_probe()

func say(line: String) -> void:
	_log.append_text(line + "\n")

func _process(delta: float) -> void:
	if _finished:
		return
	_bar.value = lerpf(_bar.value, HorrorAudio.progress if not HorrorAudio.is_ready else 1.0, 0.2)
	if not _probing and _retry_at > 0.0:
		_retry_at -= delta
		if _retry_at <= 0.0:
			_probe()

func _probe() -> void:
	_probing = true
	say("> PROBING %s ..." % Cfg.host)
	var r := await Session.server_status()
	if not is_inside_tree():
		return
	_probing = false
	if not r.ok:
		say("[color=#ff6b6b]> NO SIGNAL: %s[/color]" % UiKit.bbcode_escape(str(r.error)))
		say("> RETRYING IN 3s ...")
		_retry_at = 3.0
		return
	say("> LINK ESTABLISHED: [color=#d9d0bf]%s[/color]" % UiKit.bbcode_escape(Session.server_name))
	while not HorrorAudio.is_ready:
		await get_tree().process_frame
		if not is_inside_tree():
			return
	say("> SIGNAL BANK READY")
	_finished = true
	await get_tree().create_timer(0.5).timeout
	if is_inside_tree():
		goto("login")
