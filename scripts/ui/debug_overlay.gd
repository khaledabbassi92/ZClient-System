class_name DebugOverlay
extends CanvasLayer
## F3 network/sync inspector. Updates 4x/second, and does nothing at all while hidden.

var _label: Label
var _acc: float = 0.0
var _last_snaps: int = 0
var _last_t: float = 0.0

func _ready() -> void:
	layer = 99
	_label = Label.new()
	_label.position = Vector2(10, 40)
	_label.add_theme_font_size_override("font_size", 13)
	_label.add_theme_color_override("font_color", Color("9be37a"))
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	add_child(_label)
	Bus.settings_changed.connect(_apply)
	_apply()

func _apply() -> void:
	visible = Cfg.show_debug
	set_process(visible)

func _process(delta: float) -> void:
	_acc += delta
	if _acc < 0.25:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var snaps: int = Net.stats["snapshots"]
	var rate := float(snaps - _last_snaps) / maxf(0.001, now - _last_t) if _last_t > 0.0 else 0.0
	_last_snaps = snaps
	_last_t = now
	_acc = 0.0
	var d := WorldSync.debug_summary()
	_label.text = "fps %d   state %s\nrtt %.0f ms  jitter %.1f ms\nsnapshots %.1f/s  buffer %d  delay %.0f ms%s\nsent %d (dropped move %d, queued %d)  in %d\nentities: %d players, %d zombies\nreconciles %d   budget %.0f" % [
		Engine.get_frames_per_second(), Net.State.keys()[Net.state],
		d.rtt, d.jitter, rate, d.buffer, d.delay, "  EXTRAPOLATING" if d.extrapolating else "",
		Net.stats["msgs_out"], Net.stats["dropped_low"], Net.stats["queued_high"], Net.stats["msgs_in"],
		d.players, d.zombies, WorldSync.reconcile_count, Net.budget_available()]
