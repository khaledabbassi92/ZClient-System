extends CanvasLayer
## Minimal diegetic horror HUD with crosshair hit ticks, wave/HP/RTT readout,
## weapon strip, Hive Mind mutation banner, and reactive radial damage vignette.

var _hp_label: Label
var _wave_label: Label
var _meta_label: Label
var _alert_label: Label
var _weapon_label: Label
var _downed_label: Label
var _crosshair_hit: ColorRect
var _vignette_mat: ShaderMaterial
var _pause_panel: PanelContainer

var _hit_flash: float = 0.0
var _damage_pulse: float = 0.0
var _alert_timer: float = 0.0
var _hp_ratio: float = 1.0
var _nearest_zombie: float = 999.0
var _current_rtt: int = 0
var _pause_open: bool = false

func _ready() -> void:
	_build_hud()
	_build_pause_menu()
	GameEventBus.world_snapshot_received.connect(_on_snapshot)
	GameEventBus.combat_result_received.connect(_on_combat_result)
	GameEventBus.hive_alert_received.connect(_on_hive_alert)
	GameEventBus.local_player_damaged.connect(_on_damaged)
	GameEventBus.local_player_weapon_changed.connect(_on_weapon_changed)
	GameEventBus.threat_proximity_changed.connect(_on_threat)
	GameEventBus.rtt_updated.connect(func(ms): _current_rtt = ms)
	GameEventBus.kicked.connect(_on_kicked)

	var arena_root := get_parent().get_node_or_null("WorldEntities") as Node3D
	var player := get_parent().get_node_or_null("LocalPlayer") as CharacterBody3D
	if arena_root != null and player != null:
		WorldSyncManager.register_world(arena_root, player)

func _build_hud() -> void:
	# Reactive damage/proximity vignette
	var vig := ColorRect.new()
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vig.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = load("res://shaders/damage_vignette.gdshader")
	vig.material = _vignette_mat
	add_child(vig)

	# Crisp crosshair
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(4, 4)
	dot.color = Color(0.95, 0.96, 0.98, 0.85)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(dot)

	_crosshair_hit = ColorRect.new()
	_crosshair_hit.custom_minimum_size = Vector2(18, 18)
	_crosshair_hit.color = Color(0.95, 0.25, 0.2, 0.0)
	_crosshair_hit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_crosshair_hit)

	# Top-left wave readout
	_wave_label = Label.new()
	_wave_label.position = Vector2(24, 18)
	_wave_label.add_theme_font_size_override("font_size", 18)
	_wave_label.text = "WAVE 0  ·  LOBBY"
	add_child(_wave_label)

	_meta_label = Label.new()
	_meta_label.position = Vector2(24, 44)
	_meta_label.add_theme_font_size_override("font_size", 12)
	_meta_label.modulate = Color(0.65, 0.72, 0.8)
	_meta_label.text = "Zombies: 0  ·  Players: 1  ·  0 ms"
	add_child(_meta_label)

	# Top-center Hive Mind mutation warning
	_alert_label = Label.new()
	_alert_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alert_label.position = Vector2(-280, 20)
	_alert_label.custom_minimum_size = Vector2(560, 0)
	_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_alert_label.add_theme_font_size_override("font_size", 14)
	_alert_label.modulate = Color(0.96, 0.62, 0.12)
	_alert_label.text = ""
	add_child(_alert_label)

	# Bottom-left HP
	_hp_label = Label.new()
	_hp_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hp_label.position = Vector2(24, -56)
	_hp_label.add_theme_font_size_override("font_size", 28)
	_hp_label.text = "100 HP"
	add_child(_hp_label)

	# Bottom-right active weapon
	_weapon_label = Label.new()
	_weapon_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_weapon_label.position = Vector2(-290, -48)
	_weapon_label.custom_minimum_size = Vector2(266, 0)
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_label.add_theme_font_size_override("font_size", 15)
	_weapon_label.text = "MK18 Containment Carbine  [1-5]"
	add_child(_weapon_label)

	# Center-bottom downed banner
	_downed_label = Label.new()
	_downed_label.visible = false
	_downed_label.set_anchors_preset(Control.PRESET_CENTER)
	_downed_label.position = Vector2(-240, 38)
	_downed_label.custom_minimum_size = Vector2(480, 0)
	_downed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_downed_label.add_theme_font_size_override("font_size", 18)
	_downed_label.modulate = Color(0.96, 0.28, 0.24)
	_downed_label.text = "OPERATOR DOWNED — AWAITING WAVE RESET"
	add_child(_downed_label)

func _build_pause_menu() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.visible = false
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pause_panel.position = Vector2(-170, -140)
	_pause_panel.custom_minimum_size = Vector2(340, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.095, 0.96)
	style.border_color = Color(0.24, 0.28, 0.36)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	_pause_panel.add_theme_stylebox_override("panel", style)
	add_child(_pause_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	_pause_panel.add_child(col)

	var heading := Label.new()
	heading.text = "Field Menu & Audio Mixer"
	heading.add_theme_font_size_override("font_size", 18)
	col.add_child(heading)

	for bus_name in ["Master", "HorrorAmbience", "Heartbeat", "Weapons", "DiegeticSFX", "Comms"]:
		var row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.text = bus_name
		lbl.custom_minimum_size = Vector2(126, 0)
		lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(lbl)

		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.02
		sl.value = float(AppConfig.bus_gains.get(bus_name, 0.8))
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bname: String = bus_name
		sl.value_changed.connect(func(v): AppConfig.set_bus_gain(bname, v))
		row.add_child(sl)
		col.add_child(row)

	var resume_btn := Button.new()
	resume_btn.text = "Resume"
	resume_btn.pressed.connect(_toggle_pause)
	col.add_child(resume_btn)

	var quit_btn := Button.new()
	quit_btn.text = "Disconnect to Terminal"
	quit_btn.pressed.connect(_disconnect_to_menu)
	col.add_child(quit_btn)

func _exit_tree() -> void:
	if _pause_open:
		InputController.release_lock(InputController.LOCK_PAUSE)

func _unhandled_input(event: InputEvent) -> void:
	if InputController.has_lock(InputController.LOCK_CHAT):
		return
	if event.is_action_pressed("toggle_menu"):
		_toggle_pause()
		get_viewport().set_input_as_handled()

func _toggle_pause() -> void:
	_pause_open = not _pause_open
	_pause_panel.visible = _pause_open
	if _pause_open:
		InputController.acquire_lock(InputController.LOCK_PAUSE)
	else:
		InputController.release_lock(InputController.LOCK_PAUSE)
		get_viewport().gui_release_focus()
		AppConfig.save_settings()

func _disconnect_to_menu() -> void:
	_pause_open = false
	InputController.set_scene_mode(InputController.Mode.MENU)
	AppConfig.save_settings()
	WorldSyncManager.clear_entities()
	ZServerClient.disconnect_ws()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func _process(delta: float) -> void:
	_hit_flash = maxf(0.0, _hit_flash - delta * 5.0)
	_damage_pulse = maxf(0.0, _damage_pulse - delta * 2.2)
	_crosshair_hit.color.a = _hit_flash * 0.7
	if _alert_timer > 0.0:
		_alert_timer -= delta
		if _alert_timer <= 0.0:
			_alert_label.text = ""

	var low_hp: float = clampf((1.0 - _hp_ratio) * 0.75, 0.0, 0.75)
	var prox: float = clampf(1.0 - (_nearest_zombie / 14.0), 0.0, 0.45)
	_vignette_mat.set_shader_parameter("intensity", clampf(maxf(_damage_pulse, low_hp * 0.8 + prox * 0.35), 0.0, 0.95))

func _on_snapshot(snap: Dictionary) -> void:
	var wave: int = int(snap.get("wave_number", 0))
	var phase_raw: String = String(snap.get("phase", "lobby")).to_lower()
	var phase: String = phase_raw.replace("_", " ").to_upper()
	var remaining: int = int(ceil(maxf(0.0, float(snap.get("phase_remaining_secs", 0.0)))))
	if phase_raw == "intermission" and remaining > 0:
		_wave_label.text = "WAVE %d  ·  INTERMISSION (%ds)" % [wave, remaining]
	else:
		_wave_label.text = "WAVE %d  ·  %s" % [wave, phase]
	_meta_label.text = "Zombies: %d  ·  Players: %d  ·  %d ms  ·  Tick %d" % [
		int(snap.get("alive_zombies", 0)),
		int(snap.get("alive_players", 0)),
		_current_rtt,
		int(snap.get("tick", 0)),
	]
	for p in snap.get("players", []):
		if p is Dictionary and String(p.get("account_id", "")) == ZServerClient.account_id:
			var hp: int = int(round(float(p.get("hp", 100.0))))
			var alive: bool = bool(p.get("alive", true))
			_hp_label.text = "%d HP" % hp if alive else "DOWNED"
			_hp_label.modulate = Color(0.95, 0.25, 0.25) if (hp <= 30 or not alive) else Color(0.95, 0.96, 0.98)
			_downed_label.visible = not alive

func _on_combat_result(hit: Dictionary, _xp: Variant) -> void:
	if String(hit.get("shooter_id", "")) != ZServerClient.account_id:
		return
	_hit_flash = 1.0
	_crosshair_hit.color = Color(1.0, 0.85, 0.25, 0.9) if bool(hit.get("headshot", false)) else Color(0.96, 0.24, 0.24, 0.85)

func _on_damaged(_new_hp: float, _max_hp: float, _delta: float) -> void:
	_damage_pulse = 0.88

func _on_threat(nearest_dist: float, hp_ratio: float, _phase: String) -> void:
	_nearest_zombie = nearest_dist
	_hp_ratio = hp_ratio

func _on_weapon_changed(weapon_id: String) -> void:
	var w: Dictionary = ZServerCatalog.get_weapon(weapon_id)
	_weapon_label.text = "%s  [1-5]" % String(w.get("display_name", weapon_id))

func _on_hive_alert(wave: int, event_name: Variant, warnings: Array) -> void:
	var parts: Array[String] = []
	if event_name != null and String(event_name) != "":
		parts.append("WAVE %d EVENT: %s" % [wave, String(event_name)])
	for w in warnings:
		var txt: String = String(w).strip_edges()
		if txt != "":
			parts.append(txt)
	if not parts.is_empty():
		_alert_label.text = "\n".join(parts)
		_alert_timer = 8.5

func _on_kicked(_reason: String) -> void:
	_pause_open = false
	InputController.set_scene_mode(InputController.Mode.MENU)
	WorldSyncManager.clear_entities()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
