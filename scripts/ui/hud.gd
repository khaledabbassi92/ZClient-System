class_name Hud
extends Control
## In-game heads-up display. Purely reactive: it listens to Bus/WorldSync, owns no game state.

var _hp_bar: ProgressBar
var _hp_label: Label
var _level_label: Label
var _wave_label: Label
var _timer_label: Label
var _net_label: Label
var _weapon_label: Label
var _kills_label: Label
var _banner: RichTextLabel
var _hive: Label
var _death: Control
var _death_label: Label
var _scoreboard: PanelContainer
var _score_text: RichTextLabel
var _damage_flash: ColorRect
var _crosshair: Crosshair
var _kills: int = 0
var _damage: float = 0.0
var _banner_tween: Tween = null
var _hive_tween: Tween = null
var _acc: float = 0.0
var player: LocalPlayer = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	# damage vignette
	_damage_flash = ColorRect.new()
	_damage_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_flash.color = Color(0.7, 0.0, 0.02, 0.0)
	add_child(_damage_flash)

	_crosshair = Crosshair.new()
	add_child(_crosshair)

	# top-left: vitals
	var vit := PanelContainer.new()
	vit.position = Vector2(18, 16)
	vit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vit.add_theme_stylebox_override("panel", HorrorTheme.box(Color(0.04, 0.025, 0.025, 0.72), HorrorTheme.RUST.darkened(0.5), 1, 2, 12, 8))
	add_child(vit)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	vit.add_child(vb)
	_level_label = UiKit.label("", 14, HorrorTheme.DIM)
	vb.add_child(_level_label)
	_hp_bar = ProgressBar.new()
	_hp_bar.custom_minimum_size = Vector2(240, 18)
	_hp_bar.show_percentage = false
	_hp_bar.max_value = 100
	vb.add_child(_hp_bar)
	_hp_label = UiKit.label("", 13)
	vb.add_child(_hp_label)
	_kills_label = UiKit.label("", 13, HorrorTheme.DIM)
	vb.add_child(_kills_label)

	# top-centre: wave
	var wv := VBoxContainer.new()
	wv.set_anchors_preset(Control.PRESET_CENTER_TOP)
	wv.position = Vector2(-160, 14)
	wv.custom_minimum_size = Vector2(320, 0)
	wv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(wv)
	_wave_label = UiKit.label("", 22, HorrorTheme.BLOOD_HI)
	_wave_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wv.add_child(_wave_label)
	_timer_label = UiKit.label("", 14, HorrorTheme.DIM)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wv.add_child(_timer_label)

	# top-right: link quality
	_net_label = UiKit.label("", 13, HorrorTheme.SICK)
	_net_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_net_label.position = Vector2(-190, 16)
	_net_label.custom_minimum_size = Vector2(170, 0)
	_net_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_net_label)

	# bottom-right: weapon
	_weapon_label = UiKit.label("", 15, HorrorTheme.AMBER)
	_weapon_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapon_label.position = Vector2(-330, -64)
	_weapon_label.custom_minimum_size = Vector2(310, 0)
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_weapon_label)

	# announcement + hive alert
	_banner = RichTextLabel.new()
	_banner.bbcode_enabled = true
	_banner.fit_content = true
	_banner.scroll_active = false
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.position = Vector2(-330, 96)
	_banner.custom_minimum_size = Vector2(660, 0)
	_banner.add_theme_font_size_override("normal_font_size", 22)
	_banner.visible = false
	add_child(_banner)
	_hive = UiKit.label("", 15, HorrorTheme.SICK)
	_hive.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hive.position = Vector2(-330, 170)
	_hive.custom_minimum_size = Vector2(660, 0)
	_hive.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hive.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hive.modulate.a = 0.0
	add_child(_hive)

	# death overlay
	_death = ColorRect.new()
	(_death as ColorRect).color = Color(0.12, 0.0, 0.0, 0.55)
	_death.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death.visible = false
	add_child(_death)
	_death_label = UiKit.label("", 30, HorrorTheme.BLOOD_HI)
	_death_label.set_anchors_preset(Control.PRESET_CENTER)
	_death_label.position = Vector2(-300, -40)
	_death_label.custom_minimum_size = Vector2(600, 0)
	_death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death.add_child(_death_label)

	# scoreboard (hold Tab)
	_scoreboard = PanelContainer.new()
	_scoreboard.set_anchors_preset(Control.PRESET_CENTER)
	_scoreboard.position = Vector2(-220, -150)
	_scoreboard.custom_minimum_size = Vector2(440, 0)
	_scoreboard.visible = false
	_scoreboard.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_text = RichTextLabel.new()
	_score_text.bbcode_enabled = true
	_score_text.fit_content = true
	_score_text.scroll_active = false
	_score_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scoreboard.add_child(_score_text)
	add_child(_scoreboard)

	Bus.wave_changed.connect(_on_wave)
	Bus.local_hp_changed.connect(_on_hp)
	Bus.local_alive_changed.connect(_on_alive)
	Bus.combat_result.connect(_on_combat)
	Bus.announcement.connect(_on_announcement)
	Bus.hive_alert.connect(_on_hive)
	Bus.local_fired.connect(func(_w): _crosshair.kick())

func _process(delta: float) -> void:
	_scoreboard.visible = Input.is_action_pressed("scoreboard")
	_acc += delta
	if _acc < 0.25:
		return
	_acc = 0.0
	_update_slow()

func _update_slow() -> void:
	var me: EntState = WorldSync.me
	var s: Snap = WorldSync.latest
	if me != null:
		_level_label.text = "%s   LVL %d" % [Session.username, me.level]
		_hp_bar.max_value = me.max_hp
		_hp_bar.value = me.hp
		_hp_label.text = "%d / %d" % [roundi(me.hp), roundi(me.max_hp)]
	_kills_label.text = "kills %d   damage %d" % [_kills, roundi(_damage)]
	if s != null:
		_timer_label.text = "%s  %ds   |   %d hostile   %d alive" % [s.phase.replace("_", " ").to_upper(), roundi(s.phase_remaining), s.alive_zombies, s.alive_players]
		if _death.visible:
			_death_label.text = "YOU ARE DOWN\nrevival at next wave  (%ds)" % roundi(s.phase_remaining)
	var rtt := Net.rtt_ms
	var col := HorrorTheme.SICK if rtt < 80 else (HorrorTheme.AMBER if rtt < 160 else Color("ff6b6b"))
	_net_label.add_theme_color_override("font_color", col)
	_net_label.text = "LINK %dms  %s" % [roundi(rtt), "OK" if Net.is_online() else "LOST"]
	var wname := "-"
	if player != null:
		wname = str(Session.weapon_info(player.weapon_id).get("display_name", player.weapon_id))
		var keys := ""
		for i in range(mini(player.weapon_list().size(), 5)):
			keys += "[%d]" % (i + 1)
		wname += "   " + keys
	_weapon_label.text = wname
	if _scoreboard.visible and s != null:
		var t := "[color=#8a8070]OPERATIVES[/color]\n"
		var names: Array = []
		for k in s.players:
			names.append(s.players[k])
		names.sort_custom(func(a, b): return a.level > b.level)
		for p in names:
			var down := "" if p.alive else " [color=#d11a20](down)[/color]"
			t += "%-18s LVL %-3d HP %3d%s\n" % [UiKit.bbcode_escape(p.name), p.level, roundi(p.hp), down]
		_score_text.text = t

func _on_wave(wave: int, phase: String, _rem: float) -> void:
	match phase:
		"active_wave": _wave_label.text = "WAVE %d  //  CONTAINMENT BREACH" % wave
		"intermission": _wave_label.text = "WAVE %d CLEARED" % wave
		_: _wave_label.text = "STANDBY"
	if phase == "active_wave":
		var tw := create_tween()
		tw.tween_property(_wave_label, "modulate", Color(1.6, 0.4, 0.4), 0.1)
		tw.tween_property(_wave_label, "modulate", Color.WHITE, 0.6)

func _on_hp(hp: float, max_hp: float, delta: float) -> void:
	if delta < -0.5:
		_damage_flash.color.a = clampf(0.25 + (-delta / max_hp) * 1.4, 0.25, 0.75)
		var tw := create_tween()
		tw.tween_property(_damage_flash, "color:a", 0.0, 0.45)
	var frac := hp / maxf(1.0, max_hp)
	_hp_bar.add_theme_stylebox_override("fill", HorrorTheme.box(
			HorrorTheme.BLOOD_HI if frac < 0.35 else HorrorTheme.BLOOD, Color.TRANSPARENT, 0, 1, 0, 0))

func _on_alive(alive: bool) -> void:
	_death.visible = not alive

func _on_combat(hit: Dictionary, _xp: Variant) -> void:
	_crosshair.hit(bool(hit.get("killed", false)))
	_damage += float(hit.get("damage_dealt", 0.0))
	if bool(hit.get("killed", false)):
		_kills += 1

func _on_announcement(actor: String, text: String) -> void:
	_banner.text = "[center][color=#d11a20]ANNOUNCEMENT[/color]  [color=#d9d0bf]%s[/color]\n[color=#8a8070]- %s[/color][/center]" % [
			UiKit.bbcode_escape(text), UiKit.bbcode_escape(actor)]
	_banner.visible = true
	_banner.visible_ratio = 0.0
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner, "visible_ratio", 1.0, 1.1)
	_banner_tween.tween_interval(5.0)
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 1.0)
	_banner_tween.tween_callback(func(): _banner.visible = false; _banner.modulate.a = 1.0)

func _on_hive(wave: int, event: Variant, warnings: Array) -> void:
	var lines := "THE HIVE ADAPTS  (wave %d)" % wave
	if event != null and str(event) != "":
		lines += "\n" + str(event).to_upper()
	for w in warnings:
		lines += "\n" + str(w)
	_hive.text = lines
	if _hive_tween != null and _hive_tween.is_valid():
		_hive_tween.kill()
	_hive_tween = create_tween()
	_hive_tween.tween_property(_hive, "modulate:a", 1.0, 0.2)
	_hive_tween.tween_interval(6.0)
	_hive_tween.tween_property(_hive, "modulate:a", 0.0, 1.5)
