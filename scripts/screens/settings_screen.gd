extends Screen
## Settings apply live and persist on change.

func _build() -> void:
	var col := centered_panel(560)
	col.add_child(UiKit.label("SETTINGS", 30, HorrorTheme.BLOOD_HI))
	_slider(col, "MASTER VOLUME", 0.0, 1.0, Cfg.master_volume, func(v): Cfg.master_volume = v)
	_slider(col, "MUSIC / AMBIENCE", 0.0, 1.0, Cfg.music_volume, func(v): Cfg.music_volume = v)
	_slider(col, "EFFECTS", 0.0, 1.0, Cfg.sfx_volume, func(v): Cfg.sfx_volume = v)
	_slider(col, "MOUSE SENSITIVITY", 0.0005, 0.008, Cfg.mouse_sens, func(v): Cfg.mouse_sens = v)
	_slider(col, "EXTRA SMOOTHING (ms)", 0.0, 150.0, Cfg.interp_extra_ms, func(v): Cfg.interp_extra_ms = v)
	_option(col, "SCREEN EFFECTS", ["Off (fastest)", "Light", "Full"], Cfg.fx_quality, func(i): Cfg.fx_quality = i)
	var fps_values := [30, 60, 120, 144, 0]
	var fps_idx := maxi(0, fps_values.find(Cfg.max_fps))
	_option(col, "FPS LIMIT", ["30", "60", "120", "144", "Unlimited"], fps_idx, func(i): Cfg.max_fps = fps_values[i])
	_check(col, "Show network debug (F3)", Cfg.show_debug, func(b): Cfg.show_debug = b)
	_check(col, "Fullscreen", Cfg.fullscreen, func(b): Cfg.fullscreen = b)
	col.add_child(UiKit.button("BACK", func(): goto("menu"), Vector2(160, 40)))

func _changed() -> void:
	Cfg.apply_runtime()
	Cfg.save_settings()
	Bus.settings_changed.emit()

func _row(col: VBoxContainer, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := UiKit.label(text, 14, HorrorTheme.DIM)
	l.custom_minimum_size = Vector2(230, 0)
	row.add_child(l)
	col.add_child(row)
	return row

func _slider(col: VBoxContainer, text: String, lo: float, hi: float, value: float, setter: Callable) -> void:
	var row := _row(col, text)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = (hi - lo) / 100.0
	s.value = value
	s.custom_minimum_size = Vector2(240, 24)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(v): setter.call(v); _changed())
	row.add_child(s)

func _option(col: VBoxContainer, text: String, items: Array, selected: int, setter: Callable) -> void:
	var row := _row(col, text)
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	o.selected = selected
	o.custom_minimum_size = Vector2(240, 34)
	o.item_selected.connect(func(i): setter.call(i); _changed())
	row.add_child(o)

func _check(col: VBoxContainer, text: String, on: bool, setter: Callable) -> void:
	var c := CheckBox.new()
	c.text = text
	c.button_pressed = on
	c.toggled.connect(func(b): setter.call(b); _changed())
	col.add_child(c)
