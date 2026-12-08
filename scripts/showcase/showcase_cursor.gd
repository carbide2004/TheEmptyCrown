class_name ShowcaseCursor
extends Control
## Virtual mouse cursor for the automated showcase (plan §3.5): the viewer sees where the "player"
## points and clicks. Moves on an eased, slightly arced path (0.35-0.6 s), plays a press pulse plus an
## expanding ripple on click, and shows which button / modifier is used (left, right, Alt, Ctrl).
## Purely visual: the director performs the real call once the cursor has arrived.

const INK: Color = Color(0.06, 0.045, 0.03, 0.95)
const FILL: Color = Color(0.97, 0.94, 0.86, 1.0)
const LEFT_RIPPLE: Color = Color(0.98, 0.86, 0.52, 1.0)
const RIGHT_RIPPLE: Color = Color(0.96, 0.56, 0.36, 1.0)
const CHIP_BG: Color = Color(0.10, 0.08, 0.06, 0.88)
const CHIP_FG: Color = Color(0.95, 0.88, 0.70, 1.0)
const SCALE: float = 1.55
const RIPPLE_SECONDS: float = 0.55
const PRESS_SECONDS: float = 0.22

## Current tip position (screen px).
var tip: Vector2 = Vector2(-200.0, -200.0)

var _alpha: float = 0.0
var _alpha_target: float = 0.0
var _from: Vector2 = Vector2.ZERO
var _to: Vector2 = Vector2.ZERO
var _move_t: float = 1.0
var _move_dur: float = 0.0
var _arc: float = 0.0
var _press_t: float = 99.0
var _button: String = "left"
var _ripples: Array[Dictionary] = [] # {pos, age, color}
var _chip_text: String = ""
var _chip_alpha: float = 0.0
var _font: Font
## Button held down for a drag ("" = none): keeps the press tint + mouse glyph and records a trail.
var _held: String = ""
var _trail: PackedVector2Array = PackedVector2Array()
var _trail_alpha: float = 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UITheme.font_bold()


## Standard travel time for a hop of `dist` px (clamped to the 0.35-0.6 s window).
static func travel_seconds(dist: float) -> float:
	return clampf(0.35 + dist / 2600.0, 0.35, 0.6)


func set_shown(shown: bool, immediate: bool = false) -> void:
	_alpha_target = 1.0 if shown else 0.0
	if immediate:
		_alpha = _alpha_target
	queue_redraw()


func is_shown() -> bool:
	return _alpha_target > 0.0


## Places the cursor without animation.
func warp(p: Vector2) -> void:
	tip = p
	_from = p
	_to = p
	_move_t = 1.0
	_move_dur = 0.0
	queue_redraw()


## Starts an eased flight to `target`; returns its duration.
func fly_to(target: Vector2, duration: float = -1.0) -> float:
	_from = tip
	_to = target
	var dist: float = _from.distance_to(_to)
	_move_dur = duration if duration > 0.0 else travel_seconds(dist)
	_move_t = 0.0
	# Alternate the bow direction by travel direction so paths do not all curve the same way.
	_arc = clampf(dist * 0.12, 0.0, 70.0) * (1.0 if _to.x >= _from.x else -1.0)
	return _move_dur


## Keeps an in-flight (or settled) cursor homing on a moving target (map parties, scrolling UI).
func retarget(target: Vector2) -> void:
	if _move_t >= 1.0:
		tip = target
		_to = target
		_from = target
	else:
		_to = target


## Straight, eased drag move (no bow) used while a button is held.
func drag_to(target: Vector2, duration: float) -> float:
	_from = tip
	_to = target
	_move_dur = maxf(0.05, duration)
	_move_t = 0.0
	_arc = 0.0
	return _move_dur


## Presses and holds `button` ("left" | "right") at the tip; release() lets go.
func hold(button: String) -> void:
	_button = button
	_held = button
	_press_t = 0.0
	_trail = PackedVector2Array([tip])
	_trail_alpha = 1.0
	_ripples.append({"pos": tip, "age": 0.0, "color": RIGHT_RIPPLE if button == "right" else LEFT_RIPPLE})


func release() -> void:
	if _held.is_empty():
		return
	_ripples.append({"pos": tip, "age": 0.0, "color": RIGHT_RIPPLE if _held == "right" else LEFT_RIPPLE})
	_held = ""
	_press_t = 0.0


func is_held() -> bool:
	return not _held.is_empty()


func is_moving() -> bool:
	return _move_t < 1.0


## Click feedback at the current tip. button: "left" | "right" | "alt_left"; modifier chip optional.
func click(button: String = "left", modifier: String = "") -> void:
	_button = button
	_press_t = 0.0
	var col: Color = RIGHT_RIPPLE if button == "right" else LEFT_RIPPLE
	_ripples.append({"pos": tip, "age": 0.0, "color": col})
	var chip: String = modifier
	if button == "alt_left":
		chip = "Alt"
	if not chip.is_empty():
		show_chip(chip)


func show_chip(text: String) -> void:
	_chip_text = text
	_chip_alpha = 1.0


func update_cursor(delta: float) -> void:
	_alpha = move_toward(_alpha, _alpha_target, delta / 0.25)
	if _move_t < 1.0:
		_move_t = minf(1.0, _move_t + delta / maxf(0.001, _move_dur))
		var e: float = _ease(_move_t)
		var mid: Vector2 = (_from + _to) * 0.5
		var dir: Vector2 = (_to - _from)
		var normal: Vector2 = Vector2(-dir.y, dir.x).normalized() if dir.length() > 0.01 else Vector2.ZERO
		var ctrl: Vector2 = mid + normal * _arc
		# Quadratic bezier through an offset control point -> gentle arc instead of a robotic line.
		tip = _from.lerp(ctrl, e).lerp(ctrl.lerp(_to, e), e)
	if not _held.is_empty():
		_press_t = minf(_press_t + delta, PRESS_SECONDS * 0.5)
		if _trail.is_empty() or _trail[_trail.size() - 1].distance_to(tip) > 3.0:
			_trail.append(tip)
	else:
		_press_t += delta
		_trail_alpha = move_toward(_trail_alpha, 0.0, delta / 0.5)
	for r in _ripples:
		r["age"] = float(r["age"]) + delta
	_ripples = _ripples.filter(func(r: Dictionary) -> bool: return float(r["age"]) < RIPPLE_SECONDS)
	if _press_t > 0.9:
		_chip_alpha = move_toward(_chip_alpha, 0.0, delta / 0.3)
	queue_redraw()


static func _ease(t: float) -> float:
	# smootherstep: zero velocity at both ends.
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


func _draw() -> void:
	if _alpha <= 0.001:
		return
	for r in _ripples:
		var k: float = float(r["age"]) / RIPPLE_SECONDS
		var rc: Color = r["color"] as Color
		rc.a = (1.0 - k) * 0.9 * _alpha
		draw_arc(r["pos"] as Vector2, lerpf(6.0, 46.0, k), 0.0, TAU, 40, rc, lerpf(5.0, 1.5, k), true)
		var rc2: Color = rc
		rc2.a *= 0.5
		draw_arc(r["pos"] as Vector2, lerpf(2.0, 26.0, k), 0.0, TAU, 32, rc2, 2.0, true)

	# Right-drag trail (the formation line being drawn); left drags show the game's own selection box.
	if _trail.size() >= 2 and _trail_alpha > 0.01 and _button == "right":
		var tc: Color = RIGHT_RIPPLE
		tc.a = 0.75 * _trail_alpha * _alpha
		draw_polyline(_trail, Color(0.0, 0.0, 0.0, 0.35 * _trail_alpha * _alpha), 7.0, true)
		draw_polyline(_trail, tc, 3.5, true)
	var press: float = 0.0
	if not _held.is_empty():
		press = 1.0
	elif _press_t < PRESS_SECONDS:
		press = sin(_press_t / PRESS_SECONDS * PI)
	var s: float = SCALE * (1.0 - 0.16 * press)
	var pts: PackedVector2Array = PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(0.0, 21.0), Vector2(5.0, 16.5), Vector2(8.6, 24.5),
		Vector2(12.0, 23.0), Vector2(8.6, 15.2), Vector2(15.0, 15.2),
	])
	var shadow: PackedVector2Array = PackedVector2Array()
	var shape: PackedVector2Array = PackedVector2Array()
	for p in pts:
		shape.append(tip + p * s)
		shadow.append(tip + p * s + Vector2(3.0, 4.0))
	draw_colored_polygon(shadow, Color(0.0, 0.0, 0.0, 0.35 * _alpha))
	var fill: Color = FILL
	if press > 0.0:
		fill = FILL.lerp(RIGHT_RIPPLE if _button == "right" else LEFT_RIPPLE, press * 0.7)
	fill.a = _alpha
	draw_colored_polygon(shape, fill)
	var outline: PackedVector2Array = shape.duplicate()
	outline.append(shape[0])
	var ink: Color = INK
	ink.a *= _alpha
	draw_polyline(outline, ink, 2.2, true)

	# Mouse glyph (which button) while pressing / just after.
	if not _held.is_empty():
		_draw_mouse_glyph(tip + Vector2(30.0, 30.0), _alpha)
	elif _press_t < 0.8:
		var ga: float = _alpha * clampf(1.0 - (_press_t - 0.5) / 0.3, 0.0, 1.0)
		_draw_mouse_glyph(tip + Vector2(30.0, 30.0), ga)

	if _chip_alpha > 0.01 and not _chip_text.is_empty() and _font != null:
		var fs: int = 22
		var tw: float = _font.get_string_size(_chip_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var origin: Vector2 = tip + Vector2(58.0, 30.0)
		var rect: Rect2 = Rect2(origin, Vector2(tw + 22.0, 34.0))
		var a: float = _chip_alpha * _alpha
		draw_rect(rect, Color(CHIP_BG.r, CHIP_BG.g, CHIP_BG.b, CHIP_BG.a * a), true)
		draw_rect(rect, Color(LEFT_RIPPLE.r, LEFT_RIPPLE.g, LEFT_RIPPLE.b, 0.9 * a), false, 2.0)
		draw_string(_font, origin + Vector2(11.0, 25.0), _chip_text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs,
			Color(CHIP_FG.r, CHIP_FG.g, CHIP_FG.b, a))


func _draw_mouse_glyph(c: Vector2, a: float) -> void:
	if a <= 0.01:
		return
	var w: float = 24.0
	var h: float = 34.0
	var r: int = 11
	var body: StyleBoxFlat = StyleBoxFlat.new()
	body.bg_color = Color(CHIP_BG.r, CHIP_BG.g, CHIP_BG.b, 0.9 * a)
	body.border_color = Color(FILL.r, FILL.g, FILL.b, 0.9 * a)
	body.set_border_width_all(2)
	body.set_corner_radius_all(r)
	body.anti_aliasing = true
	draw_style_box(body, Rect2(c, Vector2(w, h)))
	var right: bool = _button == "right"
	var btn: StyleBoxFlat = StyleBoxFlat.new()
	var hi: Color = RIGHT_RIPPLE if right else LEFT_RIPPLE
	btn.bg_color = Color(hi.r, hi.g, hi.b, a)
	btn.anti_aliasing = true
	if right:
		btn.corner_radius_top_right = r - 2
	else:
		btn.corner_radius_top_left = r - 2
	var bw: float = w * 0.5 - 2.0
	var bh: float = h * 0.42 - 2.0
	var bx: float = c.x + (w * 0.5 if right else 2.0)
	draw_style_box(btn, Rect2(Vector2(bx, c.y + 2.0), Vector2(bw, bh)))
	var ink: Color = Color(FILL.r, FILL.g, FILL.b, 0.8 * a)
	draw_line(c + Vector2(w * 0.5, 2.0), c + Vector2(w * 0.5, h * 0.42), ink, 1.5)
	draw_line(c + Vector2(2.0, h * 0.42), c + Vector2(w - 2.0, h * 0.42), ink, 1.5)
