class_name TutorialHighlightOverlay
extends Control
## Draws tutorial attention marks over HUD controls: a pulsing antique-gold frame with an ink
## outline around each target, plus a bobbing brushed arrow pointing at it. Purely visual
## (ignores the mouse); targets are re-measured every frame so layout changes are followed.

const FRAME_PAD: float = 5.0

var _targets: Array[Control] = []
var _time: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_targets(targets: Array[Control]) -> void:
	_targets = targets
	queue_redraw()


func _process(delta: float) -> void:
	if _targets.is_empty():
		return
	_time += delta
	queue_redraw()


func _draw() -> void:
	var pulse: float = 0.5 + 0.5 * sin(_time * 4.2)
	var bob: float = sin(_time * 5.0) * 5.0
	var view_h: float = get_viewport_rect().size.y
	var ink: Color = Color(0.05, 0.035, 0.02, 0.85)
	var gold: Color = UITheme.GOLD.lerp(Color(1.0, 0.9, 0.6), pulse * 0.6)
	for c in _targets:
		if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
			continue
		var r: Rect2 = c.get_global_rect().grow(FRAME_PAD + pulse * 2.0)
		# Soft outer glow, ink outline, then the gold frame.
		for i in range(3):
			draw_rect(r.grow(3.0 + float(i) * 3.0), Color(gold, (0.22 - float(i) * 0.07) * (0.5 + pulse * 0.5)), false, 3.0)
		draw_rect(r.grow(2.0), ink, false, 2.0)
		draw_rect(r, Color(gold, 0.8 + 0.2 * pulse), false, 3.0)
		# Arrow only where there is open space above the target (not over the top bar or the
		# stacked bottom command panel, where it would cover other buttons).
		if r.position.y < 70.0 or r.position.y > view_h * 0.7:
			continue
		_draw_arrow(Vector2(r.get_center().x, r.position.y - 6.0 + bob), 1.0, Color(gold, 1.0), ink)


func _draw_arrow(tip: Vector2, dir_y: float, fill: Color, ink: Color) -> void:
	var w: float = 13.0
	var h: float = 18.0
	var pts: PackedVector2Array = PackedVector2Array([
		tip,
		tip + Vector2(-w, -h * dir_y),
		tip + Vector2(-w * 0.38, -h * dir_y),
		tip + Vector2(-w * 0.38, -(h + 14.0) * dir_y),
		tip + Vector2(w * 0.38, -(h + 14.0) * dir_y),
		tip + Vector2(w * 0.38, -h * dir_y),
		tip + Vector2(w, -h * dir_y),
	])
	draw_colored_polygon(pts, fill)
	var outline: PackedVector2Array = pts.duplicate()
	outline.append(pts[0])
	draw_polyline(outline, ink, 2.0, true)
