class_name PaintedPanelStyle
extends StyleBox
## Hand-painted panel surface used by every HUD/menu panel and button (via UITheme).
## Draws a brush-grain textured fill tinted by bg_color, chamfered (cut) corners instead of
## rounded plastic ones, an inner edge vignette, a dark ink outline, an inset metal trim in
## border_color, and optional corner rivets. Matches the gritty painted battlefield sprites.

const GRAIN_PATH: String = "res://assets/ui/ui_grain.png"
const PARCHMENT_PATH: String = "res://assets/ui/ui_parchment.png"
const INK: Color = Color(0.045, 0.035, 0.025, 1.0)

static var _grain_tex: Texture2D = null
static var _parchment_tex: Texture2D = null

var bg_color: Color = Color(0.15, 0.12, 0.10, 0.95):
	set(v):
		bg_color = v
		emit_changed()
var border_color: Color = Color(0.55, 0.45, 0.28, 1.0):
	set(v):
		border_color = v
		emit_changed()
var border_width: int = 1:
	set(v):
		border_width = v
		emit_changed()
## Corner cut size in pixels (0 = square).
var chamfer: float = 3.0
## Draw small iron rivets in the corners (used for prominent frames).
var rivets: bool = false
## Use the parchment surface (light document panels) instead of tinted dark grain.
var parchment: bool = false
## Inner edge darkening strength (0..1).
var vignette: float = 1.0
## Pressed / inset look: shadow at the top instead of a highlight.
var inset: bool = false


static func _surface(parch: bool) -> Texture2D:
	if parch:
		if _parchment_tex == null:
			_parchment_tex = load(PARCHMENT_PATH) as Texture2D
		return _parchment_tex
	if _grain_tex == null:
		_grain_tex = load(GRAIN_PATH) as Texture2D
	return _grain_tex


static func _chamfer_points(r: Rect2, c: float) -> PackedVector2Array:
	var p: PackedVector2Array = PackedVector2Array()
	var x0: float = r.position.x
	var y0: float = r.position.y
	var x1: float = r.end.x
	var y1: float = r.end.y
	c = minf(c, minf(r.size.x, r.size.y) * 0.3)
	if c < 0.5:
		p.append_array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])
	else:
		p.append_array([
			Vector2(x0 + c, y0), Vector2(x1 - c, y0), Vector2(x1, y0 + c), Vector2(x1, y1 - c),
			Vector2(x1 - c, y1), Vector2(x0 + c, y1), Vector2(x0, y1 - c), Vector2(x0, y0 + c),
		])
	return p


static func _closed(p: PackedVector2Array) -> PackedVector2Array:
	var q: PackedVector2Array = p.duplicate()
	if q.size() > 0:
		q.append(q[0])
	return q


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if rect.size.x < 2.0 or rect.size.y < 2.0:
		return
	var rs := RenderingServer
	var a: float = bg_color.a
	var pts: PackedVector2Array = _chamfer_points(rect, chamfer)

	# 1. Textured fill. UVs map the panel into the 512px surface; panels larger than it stretch slightly.
	var tex: Texture2D = _surface(parchment)
	var span: Vector2 = Vector2(maxf(512.0, rect.size.x), maxf(512.0, rect.size.y))
	# Offset the sample window by panel identity & position so neighbouring panels at (0,0) don't look stamped.
	var id_hash: int = int(to_canvas_item.get_id())
	var hx: float = float((id_hash * 73) & 511)
	var hy: float = float((id_hash * 151) & 511)
	var off: Vector2 = Vector2(
		fposmod(rect.position.x * 0.37 + hx, maxf(1.0, 512.0 - minf(rect.size.x, 511.0))),
		fposmod(rect.position.y * 0.61 + hy, maxf(1.0, 512.0 - minf(rect.size.y, 511.0)))
	)
	if rect.size.x >= 512.0:
		off.x = 0.0
	if rect.size.y >= 512.0:
		off.y = 0.0
	var uvs: PackedVector2Array = PackedVector2Array()
	for p in pts:
		uvs.append((p - rect.position + off) / span)
	# Grain averages ~0.86, so lift dark tints slightly to keep the requested overall value.
	var lift: float = 1.0 if parchment else 1.18
	var fill: Color = Color(bg_color.r * lift, bg_color.g * lift, bg_color.b * lift, a)
	var cols: PackedColorArray = PackedColorArray()
	cols.resize(pts.size())
	cols.fill(fill)
	if tex != null:
		rs.canvas_item_add_polygon(to_canvas_item, pts, cols, uvs, tex.get_rid())
	else:
		rs.canvas_item_add_polygon(to_canvas_item, pts, cols)

	# 2. Inner vignette: nested darker rings fake the painted, burnished edge.
	if vignette > 0.0:
		var rings: Array[Array] = [[1.5, 0.30], [3.5, 0.18], [6.0, 0.10], [9.0, 0.05]]
		for ring in rings:
			var inset_px: float = float(ring[0])
			var rr: Rect2 = rect.grow(-inset_px)
			if rr.size.x < 4.0 or rr.size.y < 4.0:
				continue
			var shade: Color = Color(0.0, 0.0, 0.0, float(ring[1]) * vignette * a)
			if parchment:
				shade = Color(0.30, 0.18, 0.06, float(ring[1]) * vignette * 1.3 * a)
			rs.canvas_item_add_polyline(to_canvas_item, _closed(_chamfer_points(rr, maxf(0.0, chamfer - inset_px * 0.4))), PackedColorArray([shade]), 3.0, true)

	# 3. Bevel: soft top highlight (raised) or top shadow (pressed).
	if rect.size.y > 10.0:
		var y: float = rect.position.y + 2.5
		var x0: float = rect.position.x + chamfer + 2.0
		var x1: float = rect.end.x - chamfer - 2.0
		var bevel: Color = Color(0.0, 0.0, 0.0, 0.35 * a) if inset else Color(1.0, 0.92, 0.75, (0.10 if not parchment else 0.25) * a)
		rs.canvas_item_add_line(to_canvas_item, Vector2(x0, y), Vector2(x1, y), bevel, 1.5 if not inset else 3.0, true)

	# 4. Ink outline + metal trim.
	var outline_a: float = minf(1.0, a * 1.1)
	rs.canvas_item_add_polyline(to_canvas_item, _closed(_chamfer_points(rect.grow(-1.0), chamfer)), PackedColorArray([Color(INK, outline_a)]), 2.0, true)
	if border_width > 0 and border_color.a > 0.01:
		var bw: float = float(border_width)
		var tr: Rect2 = rect.grow(-(2.0 + bw * 0.5))
		var trim: Color = border_color
		# Painted metal is never pure: pull toward bronze and slightly darker.
		trim = trim.lerp(Color(0.52, 0.40, 0.24, trim.a), 0.25).darkened(0.08)
		rs.canvas_item_add_polyline(to_canvas_item, _closed(_chamfer_points(tr, maxf(0.0, chamfer - 1.0))), PackedColorArray([trim]), bw, true)
		if bw >= 2.0:
			# Thin dark line inside the trim so it reads as a raised strip.
			var tr2: Rect2 = tr.grow(-(bw * 0.5 + 0.75))
			rs.canvas_item_add_polyline(to_canvas_item, _closed(_chamfer_points(tr2, maxf(0.0, chamfer - 2.0))), PackedColorArray([Color(INK, 0.55 * a)]), 1.0, true)

	# 5. Corner rivets.
	if rivets and rect.size.x > 48.0 and rect.size.y > 32.0:
		var d: float = 5.0 + float(border_width)
		var corners: Array[Vector2] = [
			rect.position + Vector2(d, d), Vector2(rect.end.x - d, rect.position.y + d),
			Vector2(rect.position.x + d, rect.end.y - d), rect.end - Vector2(d, d),
		]
		var metal: Color = border_color.lerp(Color(0.45, 0.42, 0.38, 1.0), 0.5)
		for cpt in corners:
			rs.canvas_item_add_circle(to_canvas_item, cpt, 2.6, Color(INK, a))
			rs.canvas_item_add_circle(to_canvas_item, cpt, 1.7, Color(metal, a))
			rs.canvas_item_add_circle(to_canvas_item, cpt + Vector2(-0.5, -0.6), 0.7, Color(1.0, 0.95, 0.8, 0.6 * a))
