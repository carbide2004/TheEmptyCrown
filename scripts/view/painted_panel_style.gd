class_name PaintedPanelStyle
extends StyleBox
## Hand-painted medieval UI panel & button StyleBox used across every HUD, menu, and modal via UITheme.
## Combines a hand-painted dark oak/leather backing surface (tinted by bg_color) with 9-slice
## hand-painted forged iron/gold/timber frames, illuminated parchment scrolls, and hammered button plaques.

const WOOD_SURFACE_PATH: String = "res://assets/ui/ui_wood_surface.png"
const GRAIN_PATH: String = "res://assets/ui/ui_grain.png"
const PARCHMENT_PATH: String = "res://assets/ui/ui_parchment.png"
const FRAME_ORNATE_PATH: String = "res://assets/ui/ui_frame_ornate.png"
const FRAME_WOOD_PATH: String = "res://assets/ui/ui_frame_wood.png"
const FRAME_PARCHMENT_PATH: String = "res://assets/ui/ui_frame_parchment.png"
const BUTTON_PLAQUE_PATH: String = "res://assets/ui/ui_button_plaque.png"
const INK: Color = Color(0.045, 0.035, 0.025, 1.0)

static var _wood_surface_tex: Texture2D = null
static var _parchment_tile_tex: Texture2D = null
static var _frame_ornate_tex: Texture2D = null
static var _frame_wood_tex: Texture2D = null
static var _frame_parchment_tex: Texture2D = null
static var _button_plaque_tex: Texture2D = null
static var _textures_loaded: bool = false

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
## Corner cut size in pixels (used for fallback and interior fill clip).
var chamfer: float = 3.0
## Draw the ornate forged-iron & tarnished-gold 9-slice frame (used for prominent modals & menus).
var rivets: bool = false
## Allow the forged timber-and-iron 9-slice frame (disable for slim inner list rows to keep hierarchy clean).
var framed: bool = true
## Use the illuminated medieval parchment surface (light document panels).
var parchment: bool = false
## Use the hammered iron-and-leather horizontal button plaque texture.
var button_plaque: bool = false
## Tint applied directly to the button plaque texture (normal / hover / pressed / disabled).
var button_tint: Color = Color(1.0, 0.97, 0.92, 0.98)
## Inner edge darkening strength (0..1).
var vignette: float = 1.0
## Pressed / inset look: shadow at the top instead of a highlight.
var inset: bool = false
## Optional wrought-gold / faction top inlay strip drawn inside the ink border (for HUD wings & headers).
var top_trim_color: Color = Color(0.0, 0.0, 0.0, 0.0)
## Optional left heraldic stripe drawn inside the wood surface (for faction/save/troop cards & active nav).
var accent_bar_color: Color = Color(0.0, 0.0, 0.0, 0.0)
var accent_bar_width: float = 0.0


static func _ensure_textures() -> void:
	if _textures_loaded:
		return
	_textures_loaded = true
	if ResourceLoader.exists(WOOD_SURFACE_PATH):
		_wood_surface_tex = load(WOOD_SURFACE_PATH) as Texture2D
	if _wood_surface_tex == null and ResourceLoader.exists(GRAIN_PATH):
		_wood_surface_tex = load(GRAIN_PATH) as Texture2D
	if ResourceLoader.exists(PARCHMENT_PATH):
		_parchment_tile_tex = load(PARCHMENT_PATH) as Texture2D
	if ResourceLoader.exists(FRAME_ORNATE_PATH):
		_frame_ornate_tex = load(FRAME_ORNATE_PATH) as Texture2D
	if ResourceLoader.exists(FRAME_WOOD_PATH):
		_frame_wood_tex = load(FRAME_WOOD_PATH) as Texture2D
	if ResourceLoader.exists(FRAME_PARCHMENT_PATH):
		_frame_parchment_tex = load(FRAME_PARCHMENT_PATH) as Texture2D
	if ResourceLoader.exists(BUTTON_PLAQUE_PATH):
		_button_plaque_tex = load(BUTTON_PLAQUE_PATH) as Texture2D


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
	_ensure_textures()
	var rs := RenderingServer
	var a: float = bg_color.a

	# Mode 1: Hammered iron & oiled leather horizontal button plaque (wide buttons >= 56px)
	if button_plaque and _button_plaque_tex != null and rect.size.x >= 56.0 and rect.size.y >= 20.0:
		var bsize: Vector2 = _button_plaque_tex.get_size()
		var tint: Color = button_tint
		rs.canvas_item_add_nine_patch(
			to_canvas_item,
			rect,
			Rect2(Vector2.ZERO, bsize),
			_button_plaque_tex.get_rid(),
			Vector2(28.0, 10.0),
			Vector2(28.0, 10.0),
			RenderingServer.NINE_PATCH_STRETCH,
			RenderingServer.NINE_PATCH_STRETCH,
			true,
			tint
		)
		if inset and rect.size.y > 12.0:
			var top_y: float = rect.position.y + 4.0
			rs.canvas_item_add_line(
				to_canvas_item,
				Vector2(rect.position.x + 8.0, top_y),
				Vector2(rect.end.x - 8.0, top_y),
				Color(0.0, 0.0, 0.0, 0.36 * tint.a),
				2.5,
				true
			)
		return

	# Mode 2: Illuminated hand-painted medieval parchment document scroll
	if parchment and border_width >= 2 and _frame_parchment_tex != null and rect.size.x >= 80.0 and rect.size.y >= 64.0:
		var psize: Vector2 = _frame_parchment_tex.get_size()
		rs.canvas_item_add_nine_patch(
			to_canvas_item,
			rect,
			Rect2(Vector2.ZERO, psize),
			_frame_parchment_tex.get_rid(),
			Vector2(30.0, 30.0),
			Vector2(30.0, 30.0),
			RenderingServer.NINE_PATCH_STRETCH,
			RenderingServer.NINE_PATCH_STRETCH,
			true,
			bg_color
		)
		return

	# Mode 3: Textured interior fill (hand-painted smoked oak/leather or parchment sub-card)
	# Clear 3-tier visual hierarchy:
	#   L1 (ornate iron & gold): major modals & menus (rivets == true, >= 110x88)
	#   L2 (forged oak & iron corners): HUD main containers, panels, cards, large buttons (>= 96x40, framed == true)
	#   L3 (clean hand-painted pure wood): compact buttons & toolbars (<96w or <40h) & slim list rows
	var use_ornate: bool = (not parchment) and rivets and _frame_ornate_tex != null and rect.size.x >= 110.0 and rect.size.y >= 88.0
	var is_compact_wood: bool = (not framed) or rect.size.y < 40.0 or rect.size.x < 96.0
	var use_wood_frame: bool = (not parchment) and (not use_ornate) and (not is_compact_wood) and _frame_wood_tex != null
	var fill_inset: float = 4.0 if use_ornate else (2.5 if use_wood_frame else 0.0)
	var fill_rect: Rect2 = rect.grow(-fill_inset) if (rect.size.x > fill_inset * 2.0 + 4.0 and rect.size.y > fill_inset * 2.0 + 4.0) else rect
	var pts: PackedVector2Array = _chamfer_points(fill_rect, 2.0 if (use_ornate or use_wood_frame) else chamfer)

	var surf_tex: Texture2D = _parchment_tile_tex if parchment else _wood_surface_tex
	var span: Vector2 = Vector2(maxf(512.0, fill_rect.size.x), maxf(512.0, fill_rect.size.y))
	var id_hash: int = int(to_canvas_item.get_id())
	var hx: float = float((id_hash * 73) & 511)
	var hy: float = float((id_hash * 151) & 511)
	var off: Vector2 = Vector2(
		fposmod(fill_rect.position.x * 0.37 + hx, maxf(1.0, 512.0 - minf(fill_rect.size.x, 511.0))),
		fposmod(fill_rect.position.y * 0.61 + hy, maxf(1.0, 512.0 - minf(fill_rect.size.y, 511.0)))
	)
	if fill_rect.size.x >= 512.0:
		off.x = 0.0
	if fill_rect.size.y >= 512.0:
		off.y = 0.0
	var uvs: PackedVector2Array = PackedVector2Array()
	for p in pts:
		uvs.append((p - fill_rect.position + off) / span)
	# ui_wood_surface averages ~0.776 luminance, so lift bg_color by 1.28 to preserve exact value & contrast.
	# ui_parchment averages ~0.82 warm tan, so lift slightly on compact sub-cards to keep dark ink ultra-legible.
	var lift: float = 1.14 if parchment else 1.28
	var fill: Color = Color(minf(1.0, bg_color.r * lift), minf(1.0, bg_color.g * lift), minf(1.0, bg_color.b * lift), a)
	var cols: PackedColorArray = PackedColorArray()
	cols.resize(pts.size())
	cols.fill(fill)
	if surf_tex != null:
		rs.canvas_item_add_polygon(to_canvas_item, pts, cols, uvs, surf_tex.get_rid())
	else:
		rs.canvas_item_add_polygon(to_canvas_item, pts, cols)

	# Inner burnished vignette for painted depth (kept light on compact parchment sub-cards so dark ink stays crisp)
	if vignette > 0.0 and not (parchment and fill_rect.size.y < 80.0):
		var rings: Array[Array] = [[1.5, 0.28], [4.0, 0.16], [7.5, 0.08]]
		for ring in rings:
			var inset_px: float = float(ring[0])
			var rr: Rect2 = fill_rect.grow(-inset_px)
			if rr.size.x < 4.0 or rr.size.y < 4.0:
				continue
			var shade: Color = Color(0.0, 0.0, 0.0, float(ring[1]) * vignette * a)
			if parchment:
				shade = Color(0.36, 0.24, 0.10, float(ring[1]) * vignette * 0.45 * a)
			rs.canvas_item_add_polyline(to_canvas_item, _closed(_chamfer_points(rr, 1.5)), PackedColorArray([shade]), 3.0, true)

	# Mode 3A: Ornate wrought-iron & antique-gold 9-slice modal frame
	if use_ornate:
		if accent_bar_color.a > 0.01 and accent_bar_width > 0.5 and fill_rect.size.y > 10.0:
			_draw_accent_bar(rs, to_canvas_item, fill_rect, a)
		if top_trim_color.a > 0.01 and fill_rect.size.x > 16.0:
			_draw_top_trim(rs, to_canvas_item, fill_rect, a)
		var fsize: Vector2 = _frame_ornate_tex.get_size()
		var frame_tint: Color = Color(1.06, 1.02, 0.96, minf(1.0, a * 1.06)).lerp(
			Color(border_color.r + 0.22, border_color.g + 0.20, border_color.b + 0.18, minf(1.0, a * 1.06)),
			0.18
		)
		rs.canvas_item_add_nine_patch(
			to_canvas_item,
			rect.grow(2.0),
			Rect2(Vector2.ZERO, fsize),
			_frame_ornate_tex.get_rid(),
			Vector2(38.0, 38.0),
			Vector2(38.0, 38.0),
			RenderingServer.NINE_PATCH_STRETCH,
			RenderingServer.NINE_PATCH_STRETCH,
			false,
			frame_tint
		)
		return

	# Mode 3B: Standard weathered oak & forged-iron 9-slice HUD panel frame
	if use_wood_frame:
		if accent_bar_color.a > 0.01 and accent_bar_width > 0.5 and fill_rect.size.y > 10.0:
			_draw_accent_bar(rs, to_canvas_item, fill_rect, a)
		if top_trim_color.a > 0.01 and fill_rect.size.x > 16.0:
			_draw_top_trim(rs, to_canvas_item, fill_rect, a)
		var wsize: Vector2 = _frame_wood_tex.get_size()
		var w_tint: Color = Color(1.04, 1.00, 0.95, minf(1.0, a * 1.05))
		if border_width >= 2:
			w_tint = w_tint.lerp(Color(minf(1.18, border_color.r + 0.32), minf(1.15, border_color.g + 0.30), minf(1.12, border_color.b + 0.26), w_tint.a), 0.20)
		elif border_color.r > 0.50 or border_color.g > 0.42:
			# Restrained warm firelight lift on hover without shifting border hue harshly
			w_tint = Color(1.10, 1.05, 0.98, w_tint.a)
		rs.canvas_item_add_nine_patch(
			to_canvas_item,
			rect,
			Rect2(Vector2.ZERO, wsize),
			_frame_wood_tex.get_rid(),
			Vector2(20.0, 20.0),
			Vector2(20.0, 20.0),
			RenderingServer.NINE_PATCH_STRETCH,
			RenderingServer.NINE_PATCH_STRETCH,
			false,
			w_tint
		)
		# Crisp inner accent fillet ONLY for explicitly accented cards/selected borders (border_width >= 2),
		# never popping in abruptly on standard border_w == 1 button hover.
		if border_width >= 2 and rect.size.x > 16.0 and rect.size.y > 16.0:
			var ar: Rect2 = rect.grow(-4.5)
			if ar.size.x > 4.0 and ar.size.y > 4.0:
				var acc_col: Color = Color(border_color.r, border_color.g, border_color.b, 0.46 * a)
				rs.canvas_item_add_polyline(to_canvas_item, _closed(_chamfer_points(ar, 1.5)), PackedColorArray([acc_col]), 1.2, true)
		if inset and rect.size.y > 12.0:
			rs.canvas_item_add_line(
				to_canvas_item,
				Vector2(rect.position.x + 5.0, rect.position.y + 4.0),
				Vector2(rect.end.x - 5.0, rect.position.y + 4.0),
				Color(0.0, 0.0, 0.0, 0.38 * a),
				2.5,
				true
			)
		return

	# L3 Pure Wood / Compact Parchment Sub-Card: hand-painted wood surface + warm carved rim + crisp ink outline
	if accent_bar_color.a > 0.01 and accent_bar_width > 0.5 and fill_rect.size.y > 8.0:
		_draw_accent_bar(rs, to_canvas_item, fill_rect, a)
	if top_trim_color.a > 0.01 and fill_rect.size.x > 14.0:
		_draw_top_trim(rs, to_canvas_item, fill_rect, a)
	if not parchment and rect.size.y > 10.0:
		var bevel_y: float = rect.position.y + 2.5
		var bevel_col: Color = Color(0.0, 0.0, 0.0, 0.36 * a) if inset else Color(1.0, 0.90, 0.72, 0.14 * a)
		rs.canvas_item_add_line(
			to_canvas_item,
			Vector2(rect.position.x + chamfer + 2.0, bevel_y),
			Vector2(rect.end.x - chamfer - 2.0, bevel_y),
			bevel_col,
			1.5 if not inset else 2.5,
			true
		)
	var outline_a: float = minf(1.0, a * 1.1)
	rs.canvas_item_add_polyline(to_canvas_item, _closed(_chamfer_points(rect.grow(-0.8), chamfer)), PackedColorArray([Color(INK, outline_a)]), 1.8, true)
	if border_width > 0 and border_color.a > 0.01:
		var bw: float = minf(2.0, float(border_width) * 1.15)
		var tr: Rect2 = rect.grow(-(1.8 + bw * 0.5))
		var trim: Color = border_color.lerp(Color(0.46, 0.35, 0.22, border_color.a), 0.32).darkened(0.06)
		rs.canvas_item_add_polyline(to_canvas_item, _closed(_chamfer_points(tr, maxf(0.0, chamfer - 0.8))), PackedColorArray([trim]), bw, true)


func _draw_accent_bar(rs: Object, to_canvas_item: RID, r: Rect2, alpha_scale: float) -> void:
	var bw: float = clampf(accent_bar_width, 2.0, minf(8.0, r.size.x * 0.25))
	var pad_y: float = maxf(2.0, chamfer + 1.0)
	if r.size.y <= pad_y * 2.0 + 2.0:
		pad_y = 1.5
	var bx: float = r.position.x + 2.0
	var bar_rect: Rect2 = Rect2(bx, r.position.y + pad_y, bw, r.size.y - pad_y * 2.0)
	var col: Color = Color(accent_bar_color.r, accent_bar_color.g, accent_bar_color.b, accent_bar_color.a * minf(1.0, alpha_scale + 0.08))
	rs.canvas_item_add_rect(to_canvas_item, bar_rect, col)
	rs.canvas_item_add_line(
		to_canvas_item,
		Vector2(bar_rect.end.x + 0.5, bar_rect.position.y),
		Vector2(bar_rect.end.x + 0.5, bar_rect.end.y),
		Color(INK, 0.85 * col.a),
		1.2,
		true
	)


func _draw_top_trim(rs: Object, to_canvas_item: RID, r: Rect2, alpha_scale: float) -> void:
	var pad_x: float = maxf(3.0, chamfer + 2.0)
	if r.size.x <= pad_x * 2.0 + 4.0:
		return
	var ty: float = r.position.y + 2.0
	var col: Color = Color(top_trim_color.r, top_trim_color.g, top_trim_color.b, top_trim_color.a * minf(1.0, alpha_scale + 0.08))
	rs.canvas_item_add_line(
		to_canvas_item,
		Vector2(r.position.x + pad_x, ty),
		Vector2(r.end.x - pad_x, ty),
		col,
		2.2,
		true
	)
	rs.canvas_item_add_line(
		to_canvas_item,
		Vector2(r.position.x + pad_x, ty + 1.8),
		Vector2(r.end.x - pad_x, ty + 1.8),
		Color(INK, 0.78 * col.a),
		1.1,
		true
	)
	# Subtle forged brass corner rivets flanking the inlaid top strip.
	if r.size.x >= 72.0:
		var rivet_col: Color = col.lightened(0.18)
		var l_pt: Vector2 = Vector2(r.position.x + pad_x + 2.0, ty + 1.0)
		var r_pt: Vector2 = Vector2(r.end.x - pad_x - 2.0, ty + 1.0)
		rs.canvas_item_add_circle(to_canvas_item, l_pt, 2.2, Color(INK, 0.9 * col.a))
		rs.canvas_item_add_circle(to_canvas_item, l_pt, 1.4, rivet_col)
		rs.canvas_item_add_circle(to_canvas_item, r_pt, 2.2, Color(INK, 0.9 * col.a))
		rs.canvas_item_add_circle(to_canvas_item, r_pt, 1.4, rivet_col)
