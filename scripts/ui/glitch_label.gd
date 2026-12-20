class_name GlitchLabel
extends Label
## A title that flickers and occasionally tears sideways, like a failing monitor.
## Cheap: one randomised timer, no per-frame work.

var _base_x: float = 0.0
var _timer: float = 1.5
var _tween: Tween = null

func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = randf_range(1.2, 4.5)
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = create_tween()
	var glitch_color := HorrorTheme.BLOOD_HI if randf() < 0.5 else Color("e8ffe0")
	_tween.tween_property(self, "position:x", position.x + randf_range(-9.0, 9.0), 0.03)
	_tween.parallel().tween_property(self, "modulate", glitch_color, 0.03)
	_tween.tween_property(self, "position:x", position.x, 0.05)
	_tween.parallel().tween_property(self, "modulate", Color.WHITE, 0.08)
	if randf() < 0.35:
		_tween.tween_property(self, "modulate:a", 0.25, 0.04)
		_tween.tween_property(self, "modulate:a", 1.0, 0.07)
