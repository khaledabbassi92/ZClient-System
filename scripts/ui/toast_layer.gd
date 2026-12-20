class_name ToastLayer
extends CanvasLayer
## Transient messages (errors, notices) that stack at the top centre and fade away.

var _box: VBoxContainer

func _ready() -> void:
	layer = 90
	_box = VBoxContainer.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE)
	_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_box.offset_top = 14
	_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(_box)
	Bus.toast.connect(show_toast)

func show_toast(text: String, kind: String = "info") -> void:
	if _box.get_child_count() >= 4:
		_box.get_child(0).queue_free()
	var color := HorrorTheme.BONE
	var border := HorrorTheme.RUST
	match kind:
		"error":
			color = Color("ff8a80")
			border = HorrorTheme.BLOOD_HI
		"warn":
			color = HorrorTheme.AMBER
			border = HorrorTheme.AMBER.darkened(0.3)
		"ok":
			color = HorrorTheme.SICK
			border = HorrorTheme.SICK.darkened(0.4)
	var pc := PanelContainer.new()
	pc.theme = HorrorTheme.get_theme()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_theme_stylebox_override("panel", HorrorTheme.box(Color(0.05, 0.03, 0.03, 0.94), border, 1, 2, 16, 8))
	var l := UiKit.label(text, 15, color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(l)
	_box.add_child(pc)
	pc.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(pc, "modulate:a", 1.0, 0.15)
	tw.tween_interval(3.2)
	tw.tween_property(pc, "modulate:a", 0.0, 0.6)
	tw.tween_callback(pc.queue_free)
