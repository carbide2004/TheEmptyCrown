class_name UIIcon
extends Control
## Hand-inked medieval vector micro-icon drawn via _draw() with dark ink backing.
## Scales cleanly at any DPI without extra PNG assets.

var icon_id: String = "":
	set(v):
		if icon_id != v:
			icon_id = v
			queue_redraw()

var tint: Color = Color(0.84, 0.68, 0.38, 1.0):
	set(v):
		if tint != v:
			tint = v
			queue_redraw()

var outline_color: Color = Color(0.05, 0.04, 0.03, 0.92):
	set(v):
		if outline_color != v:
			outline_color = v
			queue_redraw()

var stroke_width: float = 1.55:
	set(v):
		if not is_equal_approx(stroke_width, v):
			stroke_width = v
			queue_redraw()


static func create(
	id: String,
	icon_size: float = 16.0,
	color: Color = Color(0.80, 0.64, 0.36, 1.0),
	outline: Color = Color(0.05, 0.04, 0.03, 0.92)
) -> UIIcon:
	var ic: UIIcon = UIIcon.new()
	ic.icon_id = id
	ic.tint = color
	ic.outline_color = outline
	ic.custom_minimum_size = Vector2(icon_size, icon_size)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return ic


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(16.0, 16.0)


func _get_box() -> Rect2:
	var s: float = minf(size.x, size.y)
	if s <= 1.0:
		s = minf(custom_minimum_size.x, custom_minimum_size.y)
	var pad: float = maxf(1.0, s * 0.08)
	var inner: float = maxf(2.0, s - pad * 2.0)
	var origin: Vector2 = Vector2((size.x - inner) * 0.5, (size.y - inner) * 0.5)
	return Rect2(origin, Vector2(inner, inner))


func _p(nx: float, ny: float, box: Rect2) -> Vector2:
	return Vector2(box.position.x + nx * box.size.x, box.position.y + ny * box.size.y)


func _ink_line(a: Vector2, b: Vector2, width: float, col: Color) -> void:
	draw_line(a + Vector2(0.0, 0.8), b + Vector2(0.0, 0.8), outline_color, width + 1.8, true)
	draw_line(a, b, outline_color, width + 1.5, true)
	draw_line(a, b, col, width, true)


func _ink_polyline(pts: PackedVector2Array, width: float, col: Color, closed: bool = false) -> void:
	var draw_pts: PackedVector2Array = pts
	if closed and pts.size() >= 2:
		draw_pts = pts.duplicate()
		draw_pts.append(pts[0])
	draw_polyline(draw_pts, outline_color, width + 1.6, true)
	draw_polyline(draw_pts, col, width, true)


func _ink_poly(pts: PackedVector2Array, fill_col: Color, rim_col: Color, rim_w: float = 1.2) -> void:
	var shadow_pts: PackedVector2Array = PackedVector2Array()
	for pt in pts:
		shadow_pts.append(pt + Vector2(0.0, 0.9))
	draw_colored_polygon(shadow_pts, outline_color)
	draw_colored_polygon(pts, fill_col)
	var closed_pts: PackedVector2Array = pts.duplicate()
	if closed_pts.size() >= 2:
		closed_pts.append(pts[0])
	draw_polyline(closed_pts, outline_color, rim_w + 1.4, true)
	draw_polyline(closed_pts, rim_col, rim_w, true)


func _ink_circle(center: Vector2, radius: float, fill_col: Color, rim_col: Color, rim_w: float = 1.2) -> void:
	draw_circle(center + Vector2(0.0, 0.8), radius + 0.9, outline_color)
	draw_circle(center, radius + 0.7, outline_color)
	draw_circle(center, radius, fill_col)
	draw_arc(center, radius, 0.0, TAU, 20, rim_col, rim_w, true)


func _draw() -> void:
	if icon_id.is_empty():
		return
	var box: Rect2 = _get_box()
	var w: float = maxf(1.1, stroke_width * (box.size.x / 16.0))
	var fill_soft: Color = Color(tint.r * 0.58, tint.g * 0.56, tint.b * 0.50, tint.a * 0.85)
	var hi: Color = tint.lightened(0.22)

	match icon_id:
		"gold":
			var c: Vector2 = _p(0.5, 0.5, box)
			var r: float = box.size.x * 0.42
			_ink_circle(c, r, tint.darkened(0.22), hi, w)
			draw_arc(c, r * 0.68, 0.0, TAU, 16, outline_color, maxf(0.9, w * 0.65), true)
			var dia: PackedVector2Array = PackedVector2Array([
				_p(0.50, 0.30, box), _p(0.66, 0.50, box), _p(0.50, 0.70, box), _p(0.34, 0.50, box)
			])
			draw_colored_polygon(dia, hi)

		"food":
			# Wheat stalk with paired golden kernels
			_ink_line(_p(0.22, 0.86, box), _p(0.76, 0.16, box), w * 0.95, tint)
			var pairs: Array[Array] = [
				[Vector2(0.68, 0.24), Vector2(0.52, 0.14), Vector2(0.84, 0.36)],
				[Vector2(0.56, 0.40), Vector2(0.38, 0.28), Vector2(0.74, 0.52)],
				[Vector2(0.44, 0.56), Vector2(0.26, 0.44), Vector2(0.62, 0.68)],
			]
			for pr: Array in pairs:
				var base_v: Vector2 = pr[0] as Vector2
				var left_v: Vector2 = pr[1] as Vector2
				var right_v: Vector2 = pr[2] as Vector2
				_ink_line(_p(base_v.x, base_v.y, box), _p(left_v.x, left_v.y, box), w * 1.15, hi)
				_ink_line(_p(base_v.x, base_v.y, box), _p(right_v.x, right_v.y, box), w * 1.15, tint)

		"troops":
			# Heater kite shield + central boss ridge
			var sh: PackedVector2Array = PackedVector2Array([
				_p(0.18, 0.14, box), _p(0.82, 0.14, box), _p(0.78, 0.54, box),
				_p(0.50, 0.90, box), _p(0.22, 0.54, box)
			])
			_ink_poly(sh, fill_soft, hi, w * 0.9)
			_ink_line(_p(0.50, 0.20, box), _p(0.50, 0.82, box), w * 0.85, hi)
			_ink_line(_p(0.26, 0.42, box), _p(0.74, 0.42, box), w * 0.75, tint)

		"morale":
			# Medieval rallying war-horn / heraldic standard pennant
			_ink_line(_p(0.22, 0.12, box), _p(0.22, 0.90, box), w, hi)
			var flag: PackedVector2Array = PackedVector2Array([
				_p(0.24, 0.16, box), _p(0.88, 0.30, box), _p(0.66, 0.42, box),
				_p(0.86, 0.54, box), _p(0.24, 0.62, box)
			])
			_ink_poly(flag, tint.darkened(0.15), hi, w * 0.8)

		"weight":
			# Medieval iron kettlebell / supply weight
			draw_arc(_p(0.50, 0.26, box), box.size.x * 0.16, PI, TAU, 12, outline_color, w + 1.5, true)
			draw_arc(_p(0.50, 0.26, box), box.size.x * 0.16, PI, TAU, 12, hi, w, true)
			var body: PackedVector2Array = PackedVector2Array([
				_p(0.30, 0.32, box), _p(0.70, 0.32, box), _p(0.84, 0.86, box), _p(0.16, 0.86, box)
			])
			_ink_poly(body, fill_soft, tint, w * 0.95)
			_ink_line(_p(0.34, 0.62, box), _p(0.66, 0.62, box), w * 0.8, hi)

		"crown":
			var cr: PackedVector2Array = PackedVector2Array([
				_p(0.14, 0.76, box), _p(0.10, 0.30, box), _p(0.32, 0.50, box),
				_p(0.50, 0.18, box), _p(0.68, 0.50, box), _p(0.90, 0.30, box),
				_p(0.86, 0.76, box)
			])
			_ink_poly(cr, tint.darkened(0.18), hi, w * 0.9)
			_ink_line(_p(0.16, 0.84, box), _p(0.84, 0.84, box), w, hi)

		"character":
			# Knight great-helm & shoulders
			var helm: PackedVector2Array = PackedVector2Array([
				_p(0.34, 0.14, box), _p(0.66, 0.14, box), _p(0.72, 0.38, box),
				_p(0.50, 0.54, box), _p(0.28, 0.38, box)
			])
			var shld: PackedVector2Array = PackedVector2Array([
				_p(0.16, 0.88, box), _p(0.22, 0.62, box), _p(0.50, 0.56, box),
				_p(0.78, 0.62, box), _p(0.84, 0.88, box)
			])
			_ink_poly(shld, fill_soft, tint, w * 0.85)
			_ink_poly(helm, tint.darkened(0.15), hi, w * 0.85)
			draw_line(_p(0.36, 0.32, box), _p(0.64, 0.32, box), outline_color, maxf(1.2, w * 0.95), true)

		"party":
			# Crossed medieval spear & heraldic warband banner
			_ink_line(_p(0.24, 0.90, box), _p(0.24, 0.12, box), w, hi)
			var ban: PackedVector2Array = PackedVector2Array([
				_p(0.26, 0.16, box), _p(0.84, 0.16, box), _p(0.84, 0.64, box),
				_p(0.55, 0.50, box), _p(0.26, 0.64, box)
			])
			_ink_poly(ban, fill_soft, hi, w * 0.9)
			_ink_line(_p(0.55, 0.24, box), _p(0.55, 0.44, box), w * 0.8, hi)

		"kingdom":
			# Battlemented castle keep
			var keep: PackedVector2Array = PackedVector2Array([
				_p(0.14, 0.86, box), _p(0.14, 0.22, box), _p(0.28, 0.22, box),
				_p(0.28, 0.34, box), _p(0.42, 0.34, box), _p(0.42, 0.22, box),
				_p(0.58, 0.22, box), _p(0.58, 0.34, box), _p(0.72, 0.34, box),
				_p(0.72, 0.22, box), _p(0.86, 0.22, box), _p(0.86, 0.86, box)
			])
			_ink_poly(keep, fill_soft, hi, w * 0.85)
			var gate: PackedVector2Array = PackedVector2Array([
				_p(0.40, 0.86, box), _p(0.40, 0.62, box), _p(0.50, 0.54, box),
				_p(0.60, 0.62, box), _p(0.60, 0.86, box)
			])
			draw_colored_polygon(gate, outline_color)

		"journal":
			# Medieval scroll with ruled ink lines
			var sc: PackedVector2Array = PackedVector2Array([
				_p(0.22, 0.14, box), _p(0.78, 0.14, box), _p(0.84, 0.22, box),
				_p(0.84, 0.86, box), _p(0.22, 0.86, box), _p(0.16, 0.78, box), _p(0.16, 0.22, box)
			])
			_ink_poly(sc, fill_soft, hi, w * 0.85)
			_ink_line(_p(0.32, 0.36, box), _p(0.68, 0.36, box), w * 0.8, hi)
			_ink_line(_p(0.32, 0.54, box), _p(0.68, 0.54, box), w * 0.8, tint)
			_ink_line(_p(0.32, 0.70, box), _p(0.56, 0.70, box), w * 0.8, tint)

		"encyclopedia":
			# Open chronicle codex
			var left_p: PackedVector2Array = PackedVector2Array([
				_p(0.10, 0.24, box), _p(0.48, 0.30, box), _p(0.48, 0.82, box), _p(0.10, 0.76, box)
			])
			var right_p: PackedVector2Array = PackedVector2Array([
				_p(0.52, 0.30, box), _p(0.90, 0.24, box), _p(0.90, 0.76, box), _p(0.52, 0.82, box)
			])
			_ink_poly(left_p, fill_soft, hi, w * 0.8)
			_ink_poly(right_p, fill_soft, hi, w * 0.8)
			_ink_line(_p(0.50, 0.26, box), _p(0.50, 0.84, box), w * 0.9, hi)

		"pause":
			var b1: PackedVector2Array = PackedVector2Array([
				_p(0.22, 0.18, box), _p(0.42, 0.18, box), _p(0.42, 0.82, box), _p(0.22, 0.82, box)
			])
			var b2: PackedVector2Array = PackedVector2Array([
				_p(0.58, 0.18, box), _p(0.78, 0.18, box), _p(0.78, 0.82, box), _p(0.58, 0.82, box)
			])
			_ink_poly(b1, tint, hi, w * 0.7)
			_ink_poly(b2, tint, hi, w * 0.7)

		"play":
			var tri: PackedVector2Array = PackedVector2Array([
				_p(0.24, 0.16, box), _p(0.84, 0.50, box), _p(0.24, 0.84, box)
			])
			_ink_poly(tri, tint, hi, w * 0.8)

		"fast":
			var t1: PackedVector2Array = PackedVector2Array([
				_p(0.12, 0.20, box), _p(0.52, 0.50, box), _p(0.12, 0.80, box)
			])
			var t2: PackedVector2Array = PackedVector2Array([
				_p(0.50, 0.20, box), _p(0.90, 0.50, box), _p(0.50, 0.80, box)
			])
			_ink_poly(t1, tint, hi, w * 0.7)
			_ink_poly(t2, tint, hi, w * 0.7)

		"camp":
			# Medieval pitched campaign tent with ridge pennant
			_ink_line(_p(0.50, 0.12, box), _p(0.50, 0.28, box), w * 0.85, hi)
			_ink_line(_p(0.50, 0.14, box), _p(0.68, 0.20, box), w * 0.85, hi)
			var tent: PackedVector2Array = PackedVector2Array([
				_p(0.50, 0.24, box), _p(0.88, 0.84, box), _p(0.12, 0.84, box)
			])
			_ink_poly(tent, fill_soft, hi, w * 0.9)
			var door: PackedVector2Array = PackedVector2Array([
				_p(0.50, 0.50, box), _p(0.64, 0.84, box), _p(0.36, 0.84, box)
			])
			draw_colored_polygon(door, outline_color)

		"focus":
			var c: Vector2 = _p(0.50, 0.50, box)
			var r: float = box.size.x * 0.28
			draw_arc(c, r, 0.0, TAU, 20, outline_color, w + 1.4, true)
			draw_arc(c, r, 0.0, TAU, 20, hi, w * 0.9, true)
			_ink_line(_p(0.50, 0.08, box), _p(0.50, 0.28, box), w * 0.9, tint)
			_ink_line(_p(0.50, 0.72, box), _p(0.50, 0.92, box), w * 0.9, tint)
			_ink_line(_p(0.08, 0.50, box), _p(0.28, 0.50, box), w * 0.9, tint)
			_ink_line(_p(0.72, 0.50, box), _p(0.92, 0.50, box), w * 0.9, tint)
			draw_circle(c, maxf(1.3, box.size.x * 0.09), hi)

		"save":
			# Wax-sealed ribbon bookmark / ledger
			var bk: PackedVector2Array = PackedVector2Array([
				_p(0.22, 0.14, box), _p(0.78, 0.14, box), _p(0.78, 0.88, box),
				_p(0.50, 0.70, box), _p(0.22, 0.88, box)
			])
			_ink_poly(bk, fill_soft, hi, w * 0.9)
			_ink_circle(_p(0.50, 0.44, box), box.size.x * 0.13, tint, hi, w * 0.7)

		"help":
			var c: Vector2 = _p(0.50, 0.50, box)
			var r: float = box.size.x * 0.40
			draw_arc(c, r, 0.0, TAU, 20, outline_color, w + 1.4, true)
			draw_arc(c, r, 0.0, TAU, 20, tint, w * 0.85, true)
			var q_pts: PackedVector2Array = PackedVector2Array([
				_p(0.36, 0.36, box), _p(0.42, 0.26, box), _p(0.58, 0.26, box),
				_p(0.64, 0.36, box), _p(0.50, 0.48, box), _p(0.50, 0.58, box)
			])
			_ink_polyline(q_pts, w * 0.95, hi, false)
			draw_circle(_p(0.50, 0.72, box), maxf(1.2, box.size.x * 0.075), hi)

		"tutorial":
			# Illuminated 4-point compass star
			var st: PackedVector2Array = PackedVector2Array([
				_p(0.50, 0.10, box), _p(0.60, 0.40, box), _p(0.90, 0.50, box), _p(0.60, 0.60, box),
				_p(0.50, 0.90, box), _p(0.40, 0.60, box), _p(0.10, 0.50, box), _p(0.40, 0.40, box)
			])
			_ink_poly(st, tint.darkened(0.10), hi, w * 0.8)

		"menu":
			_ink_line(_p(0.16, 0.26, box), _p(0.84, 0.26, box), w * 1.05, hi)
			_ink_line(_p(0.16, 0.50, box), _p(0.84, 0.50, box), w * 1.05, tint)
			_ink_line(_p(0.16, 0.74, box), _p(0.84, 0.74, box), w * 1.05, tint)

		"map":
			var mp: PackedVector2Array = PackedVector2Array([
				_p(0.10, 0.24, box), _p(0.36, 0.16, box), _p(0.64, 0.26, box), _p(0.90, 0.18, box),
				_p(0.90, 0.78, box), _p(0.64, 0.86, box), _p(0.36, 0.76, box), _p(0.10, 0.84, box)
			])
			_ink_poly(mp, fill_soft, hi, w * 0.85)
			_ink_line(_p(0.36, 0.18, box), _p(0.36, 0.75, box), w * 0.75, tint)
			_ink_line(_p(0.64, 0.27, box), _p(0.64, 0.84, box), w * 0.75, tint)

		"chevron_up":
			var cu: PackedVector2Array = PackedVector2Array([
				_p(0.18, 0.66, box), _p(0.50, 0.30, box), _p(0.82, 0.66, box)
			])
			_ink_polyline(cu, w * 1.15, hi, false)

		"chevron_down":
			var cd: PackedVector2Array = PackedVector2Array([
				_p(0.18, 0.34, box), _p(0.50, 0.70, box), _p(0.82, 0.34, box)
			])
			_ink_polyline(cd, w * 1.15, hi, false)

		"sun":
			var c: Vector2 = _p(0.50, 0.50, box)
			var r: float = box.size.x * 0.21
			for i: int in range(8):
				var ang: float = float(i) * PI * 0.25
				var dir: Vector2 = Vector2(cos(ang), sin(ang))
				_ink_line(c + dir * (r * 1.35), c + dir * (r * 2.05), w * 0.85, hi)
			_ink_circle(c, r, tint, hi, w * 0.85)

		"moon":
			var pts: PackedVector2Array = PackedVector2Array()
			var c: Vector2 = _p(0.50, 0.50, box)
			var r: float = box.size.x * 0.38
			for i: int in range(11):
				var ang: float = lerpf(-PI * 0.65, PI * 0.75, float(i) / 10.0)
				pts.append(c + Vector2(cos(ang), sin(ang)) * r)
			for i: int in range(8, -1, -1):
				var ang2: float = lerpf(-PI * 0.50, PI * 0.62, float(i) / 8.0)
				pts.append(c + Vector2(r * 0.34, -r * 0.08) + Vector2(cos(ang2), sin(ang2)) * (r * 0.72))
			_ink_poly(pts, tint, hi, w * 0.75)

		_:
			_ink_circle(_p(0.50, 0.50, box), box.size.x * 0.28, fill_soft, tint, w)
