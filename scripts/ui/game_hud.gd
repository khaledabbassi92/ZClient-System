extends CanvasLayer
## Ground-up red & black minimal survival-horror HUD and 4-item Pause Menu.
## Uses explicit anchor_* + offset_* everywhere so elements stay cleanly pinned
## on any resolution, and forces MOUSE_FILTER_IGNORE on all HUD overlays so
## mouse look is never blocked when zombies are nearby.

enum PauseView { ROOT, SETTINGS, CONTROLS }
enum SettingsCategory { AUDIO, DISPLAY, CONTROLS, GAMEPLAY }

const AUDIO_BUSES: Array[String] = ["Master", "HorrorAmbience", "Heartbeat", "Weapons", "DiegeticSFX", "Comms"]

const COL_TEXT := Color(0.93, 0.91, 0.88, 1.0)
const COL_MUTED := Color(0.62, 0.58, 0.57, 1.0)
const COL_DIM := Color(0.45, 0.41, 0.41, 1.0)
const COL_RED := Color(0.84, 0.14, 0.16, 1.0)
const COL_RED_BRIGHT := Color(0.98, 0.22, 0.24, 1.0)
const COL_HEADSHOT := Color(0.94, 0.82, 0.52, 1.0)
const COL_PANEL := Color(0.032, 0.022, 0.025, 0.96)
const COL_SURFACE := Color(0.075, 0.040, 0.045, 0.98)
const COL_BORDER := Color(0.36, 0.12, 0.13, 0.92)

var _crt_overlay: ColorRect
var _crt_mat: ShaderMaterial
var _vig_rect: ColorRect
var _vignette_mat: ShaderMaterial
var _crosshair_arms: Array[ColorRect] = []
var _crosshair_dot: ColorRect
var _wave_label: Label
var _players_label: Label
var _event_label: Label
var _alert_label: Label
var _toast_label: Label
var _crate_prompt: Label
var _hp_label: Label
var _cash_label: Label
var _hp_bar_fill: ColorRect
var _weapon_label: Label
var _weapon_slot_label: Label
var _downed_label: Label

# Pause nodes
var _pause_backdrop: ColorRect
var _pause_panel: PanelContainer
var _pause_root_box: VBoxContainer
var _pause_settings_box: VBoxContainer
var _pause_controls_box: VBoxContainer
var _settings_cat_buttons: Dictionary = {}
var _settings_cat_panels: Dictionary = {}
var _diag_server_lbl: Label
var _diag_tick_lbl: Label
var _diag_rtt_lbl: Label
var _diag_entities_lbl: Label
var _fov_val_label: Label
var _sens_val_label: Label
var _drift_val_label: Label
var _blend_val_label: Label
var _settings_status_label: Label

var _hit_flash: float = 0.0
var _hit_headshot: bool = false
var _damage_pulse: float = 0.0
var _alert_timer: float = 0.0
var _toast_timer: float = 0.0
var _toast_color: Color = COL_TEXT
var _interference_pulse: float = 0.0
var _flicker_time: float = 0.0
var _hp_ratio: float = 1.0
var _nearest_zombie: float = 999.0
var _current_rtt: int = 0
var _last_tick: int = 0
var _last_alive_zombies: int = 0
var _last_alive_players: int = 0
var _pause_open: bool = false
var _pause_view: PauseView = PauseView.ROOT
var _local_player: CharacterBody3D = null

func _ready() -> void:
	_build_hud()
	_build_pause_menu()
	GameEventBus.world_snapshot_received.connect(_on_snapshot)
	GameEventBus.combat_result_received.connect(_on_combat_result)
	GameEventBus.hive_alert_received.connect(_on_hive_alert)
	GameEventBus.local_player_damaged.connect(_on_damaged)
	GameEventBus.local_player_weapon_changed.connect(_on_weapon_changed)
	GameEventBus.threat_proximity_changed.connect(_on_threat)
	GameEventBus.rtt_updated.connect(_on_rtt_updated)
	GameEventBus.kicked.connect(_on_kicked)
	GameEventBus.wallet_updated.connect(_on_wallet_updated)
	GameEventBus.loot_dropped.connect(_on_loot_dropped)
	GameEventBus.death_summary_received.connect(_on_death_summary)
	GameEventBus.crate_claimed.connect(_on_crate_claimed)
	GameEventBus.nearest_crate_changed.connect(_on_nearest_crate_changed)
	GameEventBus.server_error_received.connect(_on_server_error)
	GameEventBus.connection_state_changed.connect(_on_connection_state_changed)
	_on_wallet_updated(ZServerClient.banked_cash, ZServerClient.carried_cash, 0, 0, "init")

	var arena_root := get_parent().get_node_or_null("WorldEntities") as Node3D
	var player := get_parent().get_node_or_null("LocalPlayer") as CharacterBody3D
	_local_player = player
	if arena_root != null and player != null:
		WorldSyncManager.register_world(arena_root, player)

func is_pause_open() -> bool:
	return _pause_open

func _build_hud() -> void:
	# Full-screen CRT overlay (mouse-safe)
	_crt_overlay = ColorRect.new()
	_crt_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crt_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_crt_mat = ShaderMaterial.new()
	_crt_mat.shader = load("res://shaders/horror_crt.gdshader")
	_crt_overlay.material = _crt_mat
	_crt_overlay.visible = AppConfig.enable_crt_overlay
	add_child(_crt_overlay)

	# Full-screen reactive damage/proximity vignette (mouse-safe)
	_vig_rect = ColorRect.new()
	_vig_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vig_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette_mat = ShaderMaterial.new()
	_vignette_mat.shader = load("res://shaders/damage_vignette.gdshader")
	_vig_rect.material = _vignette_mat
	add_child(_vig_rect)

	# Small crisp crosshair anchored directly at viewport center
	var ch := Control.new()
	ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch.anchor_left = 0.5
	ch.anchor_right = 0.5
	ch.anchor_top = 0.5
	ch.anchor_bottom = 0.5
	ch.offset_left = 0.0
	ch.offset_right = 0.0
	ch.offset_top = 0.0
	ch.offset_bottom = 0.0
	add_child(ch)

	_crosshair_dot = ColorRect.new()
	_crosshair_dot.color = Color(0.95, 0.92, 0.88, 0.72)
	_crosshair_dot.offset_left = -1.0
	_crosshair_dot.offset_top = -1.0
	_crosshair_dot.offset_right = 1.0
	_crosshair_dot.offset_bottom = 1.0
	_crosshair_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ch.add_child(_crosshair_dot)

	for spec in [
		[-1.0, -10.0, 1.0, -5.0],
		[-1.0, 5.0, 1.0, 10.0],
		[-10.0, -1.0, -5.0, 1.0],
		[5.0, -1.0, 10.0, 1.0],
	]:
		var arm := ColorRect.new()
		arm.offset_left = spec[0]
		arm.offset_top = spec[1]
		arm.offset_right = spec[2]
		arm.offset_bottom = spec[3]
		arm.color = Color(0.95, 0.92, 0.88, 0.34)
		arm.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ch.add_child(arm)
		_crosshair_arms.append(arm)

	# Top-left: wave + player count only (no tick rate / no ping)
	_wave_label = Label.new()
	_wave_label.anchor_left = 0.0
	_wave_label.anchor_top = 0.0
	_wave_label.offset_left = 24.0
	_wave_label.offset_top = 20.0
	_wave_label.offset_right = 320.0
	_wave_label.offset_bottom = 44.0
	_wave_label.add_theme_font_size_override("font_size", 17)
	_wave_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_wave_label.add_theme_constant_override("shadow_offset_y", 1)
	_wave_label.modulate = COL_TEXT
	_wave_label.text = "WAVE 0"
	_wave_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_wave_label)

	_players_label = Label.new()
	_players_label.anchor_left = 0.0
	_players_label.anchor_top = 0.0
	_players_label.offset_left = 24.0
	_players_label.offset_top = 44.0
	_players_label.offset_right = 240.0
	_players_label.offset_bottom = 64.0
	_players_label.add_theme_font_size_override("font_size", 12)
	_players_label.modulate = COL_MUTED
	_players_label.text = "1 player"
	_players_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_players_label)

	# Contextual event / Hive mutation / Safe Zone line (only visible when active)
	_event_label = Label.new()
	_event_label.anchor_left = 0.0
	_event_label.anchor_top = 0.0
	_event_label.offset_left = 24.0
	_event_label.offset_top = 64.0
	_event_label.offset_right = 460.0
	_event_label.offset_bottom = 86.0
	_event_label.add_theme_font_size_override("font_size", 11)
	_event_label.modulate = Color(0.95, 0.42, 0.36, 0.92)
	_event_label.text = ""
	_event_label.visible = false
	_event_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_event_label)

	# Top-center: atmospheric Hive Mind alert
	_alert_label = Label.new()
	_alert_label.anchor_left = 0.5
	_alert_label.anchor_right = 0.5
	_alert_label.anchor_top = 0.0
	_alert_label.offset_left = -300.0
	_alert_label.offset_right = 300.0
	_alert_label.offset_top = 22.0
	_alert_label.offset_bottom = 86.0
	_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_alert_label.add_theme_font_size_override("font_size", 15)
	_alert_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	_alert_label.add_theme_constant_override("shadow_offset_y", 1)
	_alert_label.modulate = Color(COL_RED_BRIGHT.r, COL_RED_BRIGHT.g, COL_RED_BRIGHT.b, 0.0)
	_alert_label.text = ""
	_alert_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_alert_label)

	# Top-right transient toast for XP, loot drops, crate claims, and death summary
	_toast_label = Label.new()
	_toast_label.anchor_left = 1.0
	_toast_label.anchor_right = 1.0
	_toast_label.anchor_top = 0.0
	_toast_label.offset_left = -360.0
	_toast_label.offset_right = -24.0
	_toast_label.offset_top = 24.0
	_toast_label.offset_bottom = 86.0
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.add_theme_font_size_override("font_size", 13)
	_toast_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	_toast_label.add_theme_constant_override("shadow_offset_y", 1)
	_toast_label.modulate = Color(1, 1, 1, 0)
	_toast_label.text = ""
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_label)

	# Bottom-left: HP readout + crimson hairline bar (Chat sits cleanly ABOVE at offset_bottom = -96)
	_hp_label = Label.new()
	_hp_label.anchor_left = 0.0
	_hp_label.anchor_top = 1.0
	_hp_label.anchor_bottom = 1.0
	_hp_label.offset_left = 24.0
	_hp_label.offset_right = 220.0
	_hp_label.offset_top = -72.0
	_hp_label.offset_bottom = -34.0
	_hp_label.add_theme_font_size_override("font_size", 28)
	_hp_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	_hp_label.add_theme_constant_override("shadow_offset_y", 1)
	_hp_label.modulate = COL_TEXT
	_hp_label.text = "100 HP"
	_hp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_label)

	var bar_bg := ColorRect.new()
	bar_bg.anchor_left = 0.0
	bar_bg.anchor_top = 1.0
	bar_bg.anchor_bottom = 1.0
	bar_bg.offset_left = 24.0
	bar_bg.offset_right = 154.0
	bar_bg.offset_top = -32.0
	bar_bg.offset_bottom = -28.0
	bar_bg.color = Color(0.28, 0.10, 0.11, 0.65)
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar_bg)

	_hp_bar_fill = ColorRect.new()
	_hp_bar_fill.anchor_left = 0.0
	_hp_bar_fill.anchor_top = 1.0
	_hp_bar_fill.anchor_bottom = 1.0
	_hp_bar_fill.offset_left = 24.0
	_hp_bar_fill.offset_right = 154.0
	_hp_bar_fill.offset_top = -32.0
	_hp_bar_fill.offset_bottom = -28.0
	_hp_bar_fill.color = COL_RED_BRIGHT
	_hp_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bar_fill)

	_cash_label = Label.new()
	_cash_label.anchor_left = 0.0
	_cash_label.anchor_top = 1.0
	_cash_label.anchor_bottom = 1.0
	_cash_label.offset_left = 170.0
	_cash_label.offset_right = 510.0
	_cash_label.offset_top = -54.0
	_cash_label.offset_bottom = -30.0
	_cash_label.add_theme_font_size_override("font_size", 12)
	_cash_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	_cash_label.add_theme_constant_override("shadow_offset_y", 1)
	_cash_label.modulate = Color(0.84, 0.72, 0.48, 0.88)
	_cash_label.text = "$0 carried · $0 bank"
	_cash_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_cash_label)

	# Bottom-right: active weapon only (protocol v1 omits ammo)
	_weapon_label = Label.new()
	_weapon_label.anchor_left = 1.0
	_weapon_label.anchor_right = 1.0
	_weapon_label.anchor_top = 1.0
	_weapon_label.anchor_bottom = 1.0
	_weapon_label.offset_left = -244.0
	_weapon_label.offset_right = -24.0
	_weapon_label.offset_top = -64.0
	_weapon_label.offset_bottom = -36.0
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_label.add_theme_font_size_override("font_size", 20)
	_weapon_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	_weapon_label.add_theme_constant_override("shadow_offset_y", 1)
	_weapon_label.modulate = COL_TEXT
	_weapon_label.text = "MK18"
	_weapon_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_weapon_label)

	_weapon_slot_label = Label.new()
	_weapon_slot_label.anchor_left = 1.0
	_weapon_slot_label.anchor_right = 1.0
	_weapon_slot_label.anchor_top = 1.0
	_weapon_slot_label.anchor_bottom = 1.0
	_weapon_slot_label.offset_left = -244.0
	_weapon_slot_label.offset_right = -24.0
	_weapon_slot_label.offset_top = -36.0
	_weapon_slot_label.offset_bottom = -18.0
	_weapon_slot_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_weapon_slot_label.add_theme_font_size_override("font_size", 11)
	_weapon_slot_label.modulate = COL_MUTED
	_weapon_slot_label.text = "2 / 5"
	_weapon_slot_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_weapon_slot_label)

	# Quiet bottom-center keybind hint
	var hint := Label.new()
	hint.anchor_left = 0.5
	hint.anchor_right = 0.5
	hint.anchor_top = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = -180.0
	hint.offset_right = 180.0
	hint.offset_top = -30.0
	hint.offset_bottom = -12.0
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 11)
	hint.modulate = Color(0.58, 0.52, 0.52, 0.55)
	hint.text = "T Chat   ·   / Command   ·   B Sector   ·   Esc Pause"
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hint)

	# Contextual supply crate prompt below crosshair
	_crate_prompt = Label.new()
	_crate_prompt.visible = false
	_crate_prompt.anchor_left = 0.5
	_crate_prompt.anchor_right = 0.5
	_crate_prompt.anchor_top = 0.5
	_crate_prompt.anchor_bottom = 0.5
	_crate_prompt.offset_left = -180.0
	_crate_prompt.offset_right = 180.0
	_crate_prompt.offset_top = 80.0
	_crate_prompt.offset_bottom = 104.0
	_crate_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crate_prompt.add_theme_font_size_override("font_size", 13)
	_crate_prompt.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.95))
	_crate_prompt.add_theme_constant_override("shadow_offset_y", 1)
	_crate_prompt.modulate = Color(1.0, 0.84, 0.48, 0.96)
	_crate_prompt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crate_prompt)

	# Downed indicator centered below crosshair
	_downed_label = Label.new()
	_downed_label.visible = false
	_downed_label.anchor_left = 0.5
	_downed_label.anchor_right = 0.5
	_downed_label.anchor_top = 0.5
	_downed_label.anchor_bottom = 0.5
	_downed_label.offset_left = -220.0
	_downed_label.offset_right = 220.0
	_downed_label.offset_top = 42.0
	_downed_label.offset_bottom = 74.0
	_downed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_downed_label.add_theme_font_size_override("font_size", 18)
	_downed_label.modulate = COL_RED_BRIGHT
	_downed_label.text = "DOWNED — AWAITING WAVE RESET"
	_downed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_downed_label)

func _build_pause_menu() -> void:
	_pause_backdrop = ColorRect.new()
	_pause_backdrop.visible = false
	_pause_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_backdrop.color = Color(0.015, 0.008, 0.010, 0.72)
	_pause_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_pause_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_backdrop.add_child(center)

	_pause_panel = PanelContainer.new()
	_pause_panel.custom_minimum_size = Vector2(320, 0)
	_pause_panel.add_theme_stylebox_override("panel", _make_style(COL_PANEL, COL_BORDER, 2, 24))
	center.add_child(_pause_panel)

	var stack := VBoxContainer.new()
	_pause_panel.add_child(stack)

	# Strictly 4 options: Resume, Settings, Controls, Disconnect
	_pause_root_box = VBoxContainer.new()
	_pause_root_box.add_theme_constant_override("separation", 8)
	stack.add_child(_pause_root_box)

	var heading := Label.new()
	heading.text = "PAUSED"
	heading.add_theme_font_size_override("font_size", 22)
	heading.modulate = COL_RED_BRIGHT
	_pause_root_box.add_child(heading)
	_pause_root_box.add_child(_make_hairline())

	_pause_root_box.add_child(_make_pause_button("RESUME", func(): _set_pause_open(false), false))
	_pause_root_box.add_child(_make_pause_button("SETTINGS", func(): _show_pause_view(PauseView.SETTINGS), false))
	_pause_root_box.add_child(_make_pause_button("CONTROLS", func(): _show_pause_view(PauseView.CONTROLS), false))
	_pause_root_box.add_child(_make_pause_button("DISCONNECT", _disconnect_to_menu, true))

	_pause_settings_box = _build_pause_settings()
	_pause_settings_box.visible = false
	stack.add_child(_pause_settings_box)

	_pause_controls_box = _build_pause_controls()
	_pause_controls_box.visible = false
	stack.add_child(_pause_controls_box)

func _build_pause_settings() -> VBoxContainer:
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(460, 0)
	root.add_theme_constant_override("separation", 12)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "SETTINGS"
	title.add_theme_font_size_override("font_size", 18)
	title.modulate = COL_RED_BRIGHT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var back_btn := Button.new()
	back_btn.text = "BACK"
	back_btn.custom_minimum_size = Vector2(78, 30)
	_style_ghost_btn(back_btn)
	back_btn.pressed.connect(func(): _show_pause_view(PauseView.ROOT))
	header.add_child(back_btn)
	root.add_child(header)

	var cat_row := HBoxContainer.new()
	cat_row.add_theme_constant_override("separation", 6)
	root.add_child(cat_row)
	for entry in [
		[SettingsCategory.AUDIO, "AUDIO"],
		[SettingsCategory.DISPLAY, "DISPLAY"],
		[SettingsCategory.CONTROLS, "CONTROLS"],
		[SettingsCategory.GAMEPLAY, "GAMEPLAY"],
	]:
		var cid: SettingsCategory = entry[0]
		var btn := Button.new()
		btn.text = entry[1]
		btn.custom_minimum_size = Vector2(92, 30)
		btn.pressed.connect(func(): _switch_settings_category(cid))
		_settings_cat_buttons[cid] = btn
		cat_row.add_child(btn)

	root.add_child(_make_hairline())

	var stack := MarginContainer.new()
	stack.custom_minimum_size = Vector2(0, 200)
	root.add_child(stack)

	var audio_col := VBoxContainer.new()
	audio_col.add_theme_constant_override("separation", 8)
	for bus_name in AUDIO_BUSES:
		var bname: String = bus_name
		var cur: float = float(AppConfig.bus_gains.get(bname, 0.8))
		var vref: Array = []
		var pair := _add_slider_row(audio_col, _format_bus_label(bname), 0.0, 1.0, 0.02, cur, func(v):
			AppConfig.set_bus_gain(bname, v)
			if not vref.is_empty():
				vref[0].text = "%d%%" % int(round(v * 100.0))
		)
		vref.append(pair[1])
		pair[1].text = "%d%%" % int(round(cur * 100.0))
	_settings_cat_panels[SettingsCategory.AUDIO] = audio_col
	stack.add_child(audio_col)

	var disp_col := VBoxContainer.new()
	disp_col.add_theme_constant_override("separation", 12)
	var fov_pair := _add_slider_row(disp_col, "Field of View", 60.0, 110.0, 1.0, AppConfig.default_fov, func(v):
		AppConfig.default_fov = v
		_fov_val_label.text = "%d°" % int(round(v))
		if is_instance_valid(_local_player):
			var cam := _local_player.get_node_or_null("HeadSocket/FPCamera") as Camera3D
			if cam != null:
				cam.fov = v
	)
	_fov_val_label = fov_pair[1]
	_fov_val_label.text = "%d°" % int(round(AppConfig.default_fov))

	var crt_chk := CheckButton.new()
	crt_chk.text = "Film Grain & Red CRT Overlay"
	crt_chk.button_pressed = AppConfig.enable_crt_overlay
	crt_chk.toggled.connect(func(enabled):
		AppConfig.enable_crt_overlay = enabled
		if _crt_overlay != null:
			_crt_overlay.visible = enabled
	)
	disp_col.add_child(crt_chk)
	_settings_cat_panels[SettingsCategory.DISPLAY] = disp_col
	stack.add_child(disp_col)

	var ctrl_col := VBoxContainer.new()
	ctrl_col.add_theme_constant_override("separation", 12)
	var sens_pair := _add_slider_row(ctrl_col, "Mouse Sensitivity", 0.0005, 0.006, 0.0001, AppConfig.mouse_sensitivity, func(v):
		AppConfig.mouse_sensitivity = v
		_sens_val_label.text = "%.4f" % v
	)
	_sens_val_label = sens_pair[1]
	_sens_val_label.text = "%.4f" % AppConfig.mouse_sensitivity
	_settings_cat_panels[SettingsCategory.CONTROLS] = ctrl_col
	stack.add_child(ctrl_col)

	var game_col := VBoxContainer.new()
	game_col.add_theme_constant_override("separation", 10)
	var drift_pair := _add_slider_row(game_col, "Drift Snap Threshold", 0.5, 8.0, 0.25, AppConfig.drift_snap_threshold, func(v):
		AppConfig.drift_snap_threshold = v
		_drift_val_label.text = "%.2f m" % v
	)
	_drift_val_label = drift_pair[1]
	_drift_val_label.text = "%.2f m" % AppConfig.drift_snap_threshold

	var blend_pair := _add_slider_row(game_col, "Remote Blend Factor", 0.0, 0.6, 0.05, AppConfig.remote_blend_factor, func(v):
		AppConfig.remote_blend_factor = v
		_blend_val_label.text = "%.2f" % v
	)
	_blend_val_label = blend_pair[1]
	_blend_val_label.text = "%.2f" % AppConfig.remote_blend_factor

	game_col.add_child(_make_hairline())
	var diag_cap := Label.new()
	diag_cap.text = "DIAGNOSTICS"
	diag_cap.add_theme_font_size_override("font_size", 10)
	diag_cap.modulate = COL_DIM
	game_col.add_child(diag_cap)

	_diag_server_lbl = _make_diag_row(game_col, "Server")
	_diag_tick_lbl = _make_diag_row(game_col, "Tick")
	_diag_rtt_lbl = _make_diag_row(game_col, "Latency")
	_diag_entities_lbl = _make_diag_row(game_col, "Entities")
	_settings_cat_panels[SettingsCategory.GAMEPLAY] = game_col
	stack.add_child(game_col)

	root.add_child(_make_hairline())
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	var save_btn := Button.new()
	save_btn.text = "SAVE"
	save_btn.custom_minimum_size = Vector2(96, 32)
	_style_ghost_btn(save_btn)
	save_btn.pressed.connect(func():
		AppConfig.save_settings()
		_settings_status_label.text = "Saved."
	)
	footer.add_child(save_btn)

	_settings_status_label = Label.new()
	_settings_status_label.text = ""
	_settings_status_label.add_theme_font_size_override("font_size", 12)
	_settings_status_label.modulate = COL_MUTED
	_settings_status_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	footer.add_child(_settings_status_label)
	root.add_child(footer)

	_switch_settings_category(SettingsCategory.AUDIO)
	return root

func _build_pause_controls() -> VBoxContainer:
	var root := VBoxContainer.new()
	root.custom_minimum_size = Vector2(400, 0)
	root.add_theme_constant_override("separation", 10)

	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "CONTROLS"
	title.add_theme_font_size_override("font_size", 18)
	title.modulate = COL_RED_BRIGHT
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var back_btn := Button.new()
	back_btn.text = "BACK"
	back_btn.custom_minimum_size = Vector2(78, 30)
	_style_ghost_btn(back_btn)
	back_btn.pressed.connect(func(): _show_pause_view(PauseView.ROOT))
	header.add_child(back_btn)
	root.add_child(header)
	root.add_child(_make_hairline())

	for entry in [
		["Move", "W A S D / Arrows"],
		["Sprint / Jump", "Shift / Space"],
		["Fire / Melee", "Left Mouse"],
		["Weapons", "1 – 5"],
		["Radio Chat", "T"],
		["Commands", "/"],
		["Autocomplete", "Tab"],
		["Claim Crate", "E"],
		["Sector Terminal", "B"],
		["Mouse Lock Toggle", "F2"],
		["Pause", "Esc"],
	]:
		var row := HBoxContainer.new()
		var act := Label.new()
		act.text = entry[0]
		act.custom_minimum_size = Vector2(160, 0)
		act.add_theme_font_size_override("font_size", 13)
		act.modulate = COL_TEXT
		row.add_child(act)
		var keys := Label.new()
		keys.text = entry[1]
		keys.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		keys.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		keys.add_theme_font_size_override("font_size", 12)
		keys.modulate = Color(0.95, 0.36, 0.36)
		row.add_child(keys)
		root.add_child(row)

	return root

func _make_pause_button(label_txt: String, cb: Callable, is_danger: bool) -> Button:
	var btn := Button.new()
	btn.text = label_txt
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(0, 42)
	btn.add_theme_stylebox_override("normal", _make_style(Color(0, 0, 0, 0), Color(0.24, 0.08, 0.09, 0.7), 2, 14))
	var hover_bg := Color(0.56, 0.10, 0.12, 0.85) if is_danger else COL_SURFACE
	btn.add_theme_stylebox_override("hover", _make_style(hover_bg, COL_RED_BRIGHT, 2, 14))
	btn.modulate = Color(0.98, 0.42, 0.42) if is_danger else COL_TEXT
	btn.pressed.connect(cb)
	return btn

func _make_diag_row(parent: VBoxContainer, caption: String) -> Label:
	var row := HBoxContainer.new()
	var cap := Label.new()
	cap.text = caption
	cap.custom_minimum_size = Vector2(120, 0)
	cap.add_theme_font_size_override("font_size", 12)
	cap.modulate = COL_DIM
	row.add_child(cap)
	var val := Label.new()
	val.text = "—"
	val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.add_theme_font_size_override("font_size", 12)
	val.modulate = COL_MUTED
	row.add_child(val)
	parent.add_child(row)
	return val

func _switch_settings_category(cat: SettingsCategory) -> void:
	for key in _settings_cat_panels.keys():
		_settings_cat_panels[key].visible = (key == cat)
	for key in _settings_cat_buttons.keys():
		var btn: Button = _settings_cat_buttons[key]
		if key == cat:
			btn.add_theme_stylebox_override("normal", _make_style(COL_SURFACE, COL_RED, 2, 8))
			btn.add_theme_stylebox_override("hover", _make_style(COL_SURFACE, COL_RED_BRIGHT, 2, 8))
			btn.modulate = COL_TEXT
		else:
			btn.add_theme_stylebox_override("normal", _make_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 2, 8))
			btn.add_theme_stylebox_override("hover", _make_style(COL_SURFACE, COL_BORDER, 2, 8))
			btn.modulate = COL_MUTED
	if cat == SettingsCategory.GAMEPLAY:
		_refresh_diagnostics()

func _refresh_diagnostics() -> void:
	if _diag_server_lbl == null:
		return
	var sid: String = ZServerClient.current_server_id if ZServerClient.current_server_id != "" else "ZSERVER"
	_diag_server_lbl.text = "%s (%d Hz)" % [sid, ZServerClient.tick_rate_hz]
	_diag_tick_lbl.text = "%d" % _last_tick
	_diag_rtt_lbl.text = "%d ms" % _current_rtt
	_diag_entities_lbl.text = "%d players · %d hostiles" % [_last_alive_players, _last_alive_zombies]

func _add_slider_row(parent: VBoxContainer, label_txt: String, min_v: float, max_v: float, step_v: float, initial_v: float, on_change: Callable) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var lbl := Label.new()
	lbl.text = label_txt
	lbl.custom_minimum_size = Vector2(146, 0)
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.modulate = COL_TEXT
	row.add_child(lbl)

	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value = initial_v
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.value_changed.connect(on_change)
	row.add_child(sl)

	var val_lbl := Label.new()
	val_lbl.custom_minimum_size = Vector2(58, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", 11)
	val_lbl.modulate = Color(0.95, 0.36, 0.36)
	row.add_child(val_lbl)
	parent.add_child(row)
	return [sl, val_lbl]

func _format_bus_label(bus_name: String) -> String:
	match bus_name:
		"HorrorAmbience": return "Ambience"
		"DiegeticSFX": return "Effects"
		_: return bus_name

func _make_hairline() -> ColorRect:
	var r := ColorRect.new()
	r.color = COL_BORDER
	r.custom_minimum_size = Vector2(0, 1)
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r

func _make_style(bg: Color, border: Color, radius: int, pad: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1 if border.a > 0.01 else 0)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = mini(pad, 10)
	s.content_margin_bottom = mini(pad, 10)
	return s

func _style_ghost_btn(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", _make_style(Color(0, 0, 0, 0), COL_BORDER, 2, 8))
	btn.add_theme_stylebox_override("hover", _make_style(COL_SURFACE, COL_RED, 2, 8))
	btn.modulate = COL_MUTED

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_menu"):
		var term := get_parent().get_node_or_null("SectorTerminal")
		if term != null and bool(term.get("is_open")):
			return
		if _pause_open and _pause_view != PauseView.ROOT:
			_show_pause_view(PauseView.ROOT)
		else:
			_set_pause_open(not _pause_open)

func _show_pause_view(view: PauseView) -> void:
	_pause_view = view
	_pause_root_box.visible = (view == PauseView.ROOT)
	_pause_settings_box.visible = (view == PauseView.SETTINGS)
	_pause_controls_box.visible = (view == PauseView.CONTROLS)
	_settings_status_label.text = ""
	if view == PauseView.SETTINGS:
		_refresh_diagnostics()

func _set_pause_open(open: bool) -> void:
	_pause_open = open
	_pause_backdrop.visible = open
	_pause_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP if open else Control.MOUSE_FILTER_IGNORE
	if open:
		_show_pause_view(PauseView.ROOT)
	if is_instance_valid(_local_player) and _local_player.has_method("set_pause_blocked"):
		_local_player.call("set_pause_blocked", open)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	if not open:
		AppConfig.save_settings()

func _disconnect_to_menu() -> void:
	AppConfig.save_settings()
	WorldSyncManager.clear_entities()
	ZServerClient.disconnect_ws(true)
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")

func _process(delta: float) -> void:
	_flicker_time += delta
	_hit_flash = maxf(0.0, _hit_flash - delta * 5.2)
	_damage_pulse = maxf(0.0, _damage_pulse - delta * 2.0)
	_interference_pulse = maxf(0.0, _interference_pulse - delta * 0.9)

	var hit_col: Color = COL_HEADSHOT if _hit_headshot else COL_RED_BRIGHT
	for arm in _crosshair_arms:
		arm.color = Color(0.95, 0.92, 0.88, 0.34).lerp(hit_col, _hit_flash * 0.92)
		arm.color.a = lerpf(0.34, 0.95, _hit_flash)
	_crosshair_dot.color = Color(0.95, 0.92, 0.88, 0.72).lerp(hit_col, _hit_flash)

	if _alert_timer > 0.0:
		_alert_timer -= delta
		var fade_in: float = minf(1.0, (8.5 - _alert_timer) * 3.0)
		var fade_out: float = minf(1.0, _alert_timer * 0.8)
		var flicker: float = 0.74 + 0.26 * sin(_flicker_time * 47.0) if _interference_pulse > 0.15 else 1.0
		_alert_label.modulate = Color(COL_RED_BRIGHT.r, 0.74, 0.72, clampf(minf(fade_in, fade_out) * flicker, 0.0, 0.96))
		if _alert_timer <= 0.0:
			_alert_label.text = ""
			_alert_label.modulate.a = 0.0

	if _toast_timer > 0.0:
		_toast_timer -= delta
		var t_alpha: float = clampf(minf(1.0, _toast_timer * 1.1), 0.0, 0.96)
		_toast_label.modulate = Color(_toast_color.r, _toast_color.g, _toast_color.b, t_alpha)
		if _toast_timer <= 0.0:
			_toast_label.text = ""
			_toast_label.modulate.a = 0.0

	var low_hp: float = clampf((1.0 - _hp_ratio) * 0.75, 0.0, 0.75)
	var prox: float = clampf(1.0 - (_nearest_zombie / 14.0), 0.0, 0.40)
	var inter: float = clampf(maxf(_interference_pulse * 0.75, _damage_pulse * 0.35), 0.0, 0.85)
	_vignette_mat.set_shader_parameter("intensity", clampf(maxf(_damage_pulse, low_hp * 0.8 + prox * 0.32), 0.0, 0.90))
	_vignette_mat.set_shader_parameter("interference", inter)
	if _crt_mat != null and _crt_overlay.visible:
		_crt_mat.set_shader_parameter("interference", inter * 0.6)

func _on_snapshot(snap: Dictionary) -> void:
	_last_tick = int(snap.get("tick", 0))
	_last_alive_zombies = int(snap.get("alive_zombies", 0))
	_last_alive_players = int(snap.get("alive_players", 0))

	var open_sector: bool = bool(snap.get("open_sector_mode", false))
	var safe_zone: bool = bool(snap.get("safe_zone", false))
	var threat: int = int(snap.get("threat_level", snap.get("wave_number", 0)))
	var wave: int = int(snap.get("wave_number", 0))
	var phase_raw: String = String(snap.get("phase", "lobby")).to_lower()
	var remaining: int = int(ceil(maxf(0.0, float(snap.get("phase_remaining_secs", 0.0)))))
	if safe_zone:
		_wave_label.text = "SAFE ZONE"
	elif open_sector:
		_wave_label.text = "THREAT %d · OPEN SECTOR" % maxi(1, threat)
	elif phase_raw == "intermission" and remaining > 0:
		_wave_label.text = "WAVE %d · INTERMISSION %ds" % [wave, remaining]
	elif phase_raw == "lobby":
		_wave_label.text = "WAVE %d · LOBBY" % wave
	elif phase_raw == "active_wave" or phase_raw == "active":
		_wave_label.text = "WAVE %d" % wave
	else:
		_wave_label.text = "WAVE %d · %s" % [wave, phase_raw.replace("_", " ").to_upper()]

	_players_label.text = "%d player" % _last_alive_players if _last_alive_players == 1 else "%d players" % _last_alive_players

	var meta_parts: Array[String] = []
	if safe_zone:
		meta_parts.append("TRADING OUTPOST")
	elif open_sector and snap.get("extract_zone") is Dictionary and is_instance_valid(_local_player):
		var ex_d: Dictionary = snap["extract_zone"]
		var ex_p := Vector3(float(ex_d.get("x", 0.0)), 0.0, float(ex_d.get("z", 0.0)))
		var ex_dist: int = int(round(_local_player.global_position.distance_to(ex_p)))
		meta_parts.append("EXTRACT %dm" % ex_dist)
	var ev: Variant = snap.get("active_event", null)
	if ev is Dictionary and String(ev.get("codename", "")) != "":
		meta_parts.append(String(ev.get("codename", "")).to_upper())
	var muts: Variant = snap.get("active_mutations", [])
	if muts is Array and not muts.is_empty():
		meta_parts.append("MUTATIONS: %s" % ", ".join(PackedStringArray(muts)))
	for p in snap.get("players", []):
		if p is Dictionary and String(p.get("account_id", "")) == ZServerClient.account_id:
			var filter_until: int = int(p.get("bio_filter_until_ms", 0))
			var approx_sim_ms: int = int(round(float(_last_tick) * 1000.0 / maxf(1.0, float(ZServerClient.tick_rate_hz))))
			if filter_until > approx_sim_ms:
				var rem_filter_s: int = int(ceil(float(filter_until - approx_sim_ms) / 1000.0))
				meta_parts.append("BIO FILTER %ds" % rem_filter_s)
			var hp: float = maxf(0.0, float(p.get("hp", 100.0)))
			var max_hp: float = maxf(1.0, float(p.get("max_hp", 100.0)))
			var ratio: float = clampf(hp / max_hp, 0.0, 1.0)
			var alive: bool = bool(p.get("alive", true))
			_hp_label.text = "%d HP" % int(round(hp)) if alive else "DOWNED"
			var critical: bool = (hp <= 30.0 or not alive)
			_hp_label.modulate = COL_RED_BRIGHT if critical else COL_TEXT
			_hp_bar_fill.offset_right = 24.0 + 130.0 * (ratio if alive else 0.0)
			_hp_bar_fill.color = COL_RED_BRIGHT if critical else COL_RED
			_downed_label.visible = not alive
			_downed_label.text = "DOWNED — [R] RESPAWN" if open_sector else "DOWNED — [R] OR WAVE RESET"
	_event_label.visible = not meta_parts.is_empty()
	_event_label.text = "  ·  ".join(meta_parts)

	if _pause_open and _pause_view == PauseView.SETTINGS:
		_refresh_diagnostics()

func _show_toast(msg: String, col: Color, dur: float = 3.8) -> void:
	_toast_label.text = msg
	_toast_color = col
	_toast_timer = dur

func _on_combat_result(hit: Dictionary, xp: Variant) -> void:
	if String(hit.get("shooter_id", "")) != ZServerClient.account_id:
		return
	_hit_flash = 1.0
	_hit_headshot = bool(hit.get("headshot", false))
	if xp is Dictionary:
		var gained: int = int(xp.get("granted_xp", 0))
		var leveled: bool = bool(xp.get("leveled_up", false))
		if leveled:
			_show_toast("LEVEL %d REACHED  (+%d XP)" % [int(xp.get("new_level", 1)), gained], COL_HEADSHOT, 4.5)
		elif gained > 0:
			_show_toast("+%d XP" % gained, COL_TEXT, 2.2)

func _on_wallet_updated(banked: int, carried: int, _db: int, _dc: int, _reason: String) -> void:
	if _cash_label != null:
		var risk_suffix: String = ""
		var zone_kind: String = String(ZServerClient.current_sector.get("zone_kind", ""))
		var loss_pct: float = float(ZServerClient.current_sector.get("death_carried_loss_pct", 0.0))
		if carried > 0 and loss_pct > 0.0 and zone_kind != "safe_zone":
			var at_risk: int = int(round(float(carried) * loss_pct))
			if at_risk > 0:
				risk_suffix = " (-$%d risk)" % at_risk
		_cash_label.text = "$%d carried%s · $%d bank" % [carried, risk_suffix, banked]

func _on_loot_dropped(_item_id: String, display_name: String, qty: int, cash: int, bag_full: bool) -> void:
	if bag_full:
		_show_toast("BAG FULL — missed %dx %s" % [qty, display_name], COL_RED_BRIGHT, 4.5)
	else:
		var extra: String = "  +$%d" % cash if cash > 0 else ""
		_show_toast("+%dx %s%s" % [qty, display_name, extra], COL_HEADSHOT, 4.0)

func _on_death_summary(_mode: String, carried_lost: int, repair_fee: int, items_lost: Array, dur_lost: int) -> void:
	var items_txt: String = " · -%d bag stack(s)" % items_lost.size() if not items_lost.is_empty() else ""
	var note: String = "DOWNED · -$%d carried%s · -%d dur" % [carried_lost, items_txt, dur_lost]
	if repair_fee > 0:
		note = "DOWNED · -$%d repair · -%d dur" % [repair_fee, dur_lost]
	_show_toast(note, COL_RED_BRIGHT, 5.5)

func _on_crate_claimed(cid: int, cash: int, item_id: Variant, qty: int) -> void:
	var extra: String = " · +%dx %s" % [qty, String(item_id)] if item_id != null and String(item_id) != "" else ""
	_show_toast("CRATE #%d: +$%d%s" % [cid, cash, extra], COL_HEADSHOT, 4.5)

func _on_nearest_crate_changed(info: Dictionary) -> void:
	if info.is_empty():
		_crate_prompt.visible = false
	else:
		_crate_prompt.visible = true
		var cdist: int = int(round(float(info.get("dist", 0.0))))
		_crate_prompt.text = "[E] CLAIM SUPPLY CRATE #%d · T%d · %dm" % [int(info.get("crate_id", 0)), int(info.get("tier", 1)), cdist]

func _on_damaged(_new_hp: float, _max_hp: float, _delta: float) -> void:
	_damage_pulse = 0.88

func _on_threat(nearest_dist: float, hp_ratio: float, _phase: String) -> void:
	_nearest_zombie = nearest_dist
	_hp_ratio = hp_ratio

func _on_rtt_updated(ms: int) -> void:
	_current_rtt = ms
	if _pause_open and _pause_view == PauseView.SETTINGS:
		_refresh_diagnostics()

func _on_weapon_changed(weapon_id: String) -> void:
	var w: Dictionary = ZServerCatalog.get_weapon(weapon_id)
	var unlocked: bool = ZServerCatalog.is_weapon_unlocked(weapon_id, ZServerClient.get_player_level(), ZServerClient.get_unlocked_weapons())
	_weapon_label.text = String(w.get("short", weapon_id))
	_weapon_label.modulate = COL_TEXT if unlocked else COL_MUTED
	var idx: int = ZServerCatalog.WEAPON_ORDER.find(weapon_id)
	var slot_txt: String = "%d / %d" % [idx + 1, ZServerCatalog.WEAPON_ORDER.size()] if idx >= 0 else ""
	_weapon_slot_label.text = slot_txt if unlocked else "%s · LVL %d" % [slot_txt, int(w.get("unlock_level", 1))]

func _on_hive_alert(wave: int, event_name: Variant, warnings: Array) -> void:
	var parts: Array[String] = []
	if event_name != null and String(event_name) != "":
		parts.append("WAVE %d — %s" % [wave, String(event_name).to_upper()])
	for w in warnings:
		var txt: String = String(w).strip_edges()
		if txt != "":
			parts.append(txt)
	if not parts.is_empty():
		_alert_label.text = "\n".join(parts)
		_alert_timer = 8.5
		_interference_pulse = 0.85

func _on_server_error(msg: String) -> void:
	_show_toast(msg, COL_RED_BRIGHT, 4.0)

func _on_connection_state_changed(conn_state: String, detail: String) -> void:
	if conn_state == "reconnecting":
		_show_toast("Reconnecting: %s" % detail, COL_RED_BRIGHT, 4.5)
	elif conn_state == "connected":
		_show_toast("Connected: %s" % detail, COL_TEXT, 2.5)

func _on_kicked(_reason: String) -> void:
	WorldSyncManager.clear_entities()
	get_tree().change_scene_to_file("res://scenes/main_menu.tscn")
