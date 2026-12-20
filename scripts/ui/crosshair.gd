class_name Crosshair
extends Control
## Crosshair + hit marker, drawn with primitives (no textures). Redraws only when it changes.

var spread: float = 0.0          # grows briefly when firing
var hit_alpha: float = 0.0
var hit_kill: bool = false
var _hit_tween: Tween = null

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func kick() -> void:
	spread = 8.0
	queue_redraw()

func hit(killed: bool) -> void:
	hit_alpha = 1.0
	hit_kill = killed
	if _hit_tween != null and _hit_tween.is_valid():
		_hit_tween.kill()
	_hit_tween = create_tween()
	_hit_tween.tween_property(self, "hit_alpha", 0.0, 0.28)
	queue_redraw()

func _process(delta: float) -> void:
	if spread > 0.0 or hit_alpha > 0.0:
		spread = maxf(0.0, spread - delta * 40.0)
		queue_redraw()

func _draw() -> void:
	var c := size * 0.5
	var col := Color(0.85, 0.8, 0.7, 0.85)
	var g := 7.0 + spread
	for dir in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		draw_line(c + dir * g, c + dir * (g + 7.0), col, 2.0)
	draw_circle(c, 1.6, Color(0.9, 0.2, 0.15, 0.9))
	if hit_alpha > 0.01:
		var hc := Color(1.0, 0.2, 0.15, hit_alpha) if hit_kill else Color(1.0, 1.0, 1.0, hit_alpha)
		for d in [Vector2(1, 1), Vector2(1, -1), Vector2(-1, 1), Vector2(-1, -1)]:
			draw_line(c + d * 9.0, c + d * 17.0, hc, 3.0 if hit_kill else 2.0)
