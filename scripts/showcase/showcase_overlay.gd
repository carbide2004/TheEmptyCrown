class_name ShowcaseOverlay
extends CanvasLayer
## Top-most showcase overlay: feature tag (bottom-left), title cards and the black fade curtain.
## Title typography mirrors the 2D prologue title card (spaced Noto Serif SC, antique gold, ink outline).

const FONT_BODY_PATH: String = "res://assets/fonts/NotoSerifSC-SemiBold.ttf"
const GOLD: Color = Color(0.86, 0.70, 0.40)
const TITLE_GOLD: Color = Color(0.93, 0.78, 0.46)
const PARCHMENT: Color = Color(0.95, 0.91, 0.82)
const TAG_FADE: float = 0.55

var _root: Control
var _tag_box: HBoxContainer
var _tag_bar: ColorRect
var _tag_label: Label
var _tag_sub: Label
var _tag_alpha: float = 0.0
var _tag_target: float = 0.0
## "left" (default, bottom-left), "left_high" (bottom-left, raised above the campaign HUD log/buttons)
## or "right" (bottom-right, raised above the campaign HUD status bar).
var _tag_side: String = "left"

var _title_root: Control
var _title_box: VBoxContainer
var _emblem: TextureRect
var _title_zh: Label
var _title_en: Label
var _rule_l: ColorRect
var _rule_r: ColorRect
var _subtitle: Label
var _footer: Label

var _speed_box: HBoxContainer
var _speed_label: Label
var _speed_alpha: float = 0.0
var _speed_target: float = 0.0

var _fade: ColorRect
var _key_hint: KeyHint
## Virtual mouse cursor (campaign shots); drawn above HUD and tags, below the fade curtain.
var cursor: ShowcaseCursor
## Root content-scale factor (window px per canvas unit). Campaign shots render the game UI on its
## 1600x900 design canvas (1.2x at 1080p); the overlay root is counter-scaled so tags keep their
## 1080p layout and size in every shot. Cursor coordinates are in overlay (video pixel) space.
var canvas_factor: float = 1.0
var _font_bold: Font
var _font_body: Font


func _ready() -> void:
	layer = 30
	_font_bold = UITheme.font_bold()
	_font_body = load(FONT_BODY_PATH) as Font
	if _font_body == null:
		_font_body = _font_bold
	_build()


func _build() -> void:
	_root = Control.new()
	_root.name = "ShowcaseOverlayRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	# --- Title card ---------------------------------------------------------
	# Title cards sit below the director's grade layer (20) so they get the same paper grain & vignette.
	var title_layer: CanvasLayer = CanvasLayer.new()
	title_layer.name = "TitleLayer"
	title_layer.layer = 15
	add_child(title_layer)
	_title_root = Control.new()
	_title_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_title_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_root.visible = false
	title_layer.add_child(_title_root)
	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.075, 0.058, 0.044, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_root.add_child(bg)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_root.add_child(center)
	_title_box = VBoxContainer.new()
	_title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_box.add_theme_constant_override("separation", 14)
	_title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_title_box)

	_emblem = UITheme.make_crown_emblem(Vector2(150.0, 138.0))
	_title_box.add_child(_emblem)
	_title_zh = _make_label(_settings(_spaced(_font_bold, 16), 104, TITLE_GOLD, 10), _title_box)
	var en_row: HBoxContainer = HBoxContainer.new()
	en_row.alignment = BoxContainer.ALIGNMENT_CENTER
	en_row.add_theme_constant_override("separation", 22)
	en_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_box.add_child(en_row)
	_rule_l = _make_rule()
	en_row.add_child(_rule_l)
	_title_en = _make_label(_settings(_spaced(_font_body, 10), 22, Color(0.86, 0.80, 0.66), 4), en_row)
	_rule_r = _make_rule()
	en_row.add_child(_rule_r)
	var gap: Control = Control.new()
	gap.custom_minimum_size = Vector2(0.0, 18.0)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_title_box.add_child(gap)
	_subtitle = _make_label(_settings(_spaced(_font_bold, 8), 34, PARCHMENT, 5), _title_box)
	_footer = _make_label(_settings(_spaced(_font_body, 4), 24, GOLD, 4), _title_box)

	# --- Feature tag (bottom-left) ------------------------------------------
	_tag_box = HBoxContainer.new()
	_tag_box.add_theme_constant_override("separation", 16)
	_tag_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tag_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_tag_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_tag_box.offset_left = 72.0
	_tag_box.offset_bottom = -78.0
	_tag_box.modulate.a = 0.0
	_root.add_child(_tag_box)
	_tag_bar = ColorRect.new()
	_tag_bar.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.95)
	_tag_bar.custom_minimum_size = Vector2(5.0, 46.0)
	_tag_bar.size_flags_vertical = Control.SIZE_FILL
	_tag_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tag_box.add_child(_tag_bar)
	var tag_lines: VBoxContainer = VBoxContainer.new()
	tag_lines.add_theme_constant_override("separation", 2)
	tag_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tag_box.add_child(tag_lines)
	# Optional sequence-level line above the feature tag (e.g. "both sides AI-commanded").
	_tag_sub = UITheme.make_label("", 26, GOLD)
	_tag_sub.label_settings = _settings(_spaced(_font_bold, 6), 26, GOLD, 5)
	_tag_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tag_sub.visible = false
	tag_lines.add_child(_tag_sub)
	_tag_label = UITheme.make_label("", 44, PARCHMENT)
	_tag_label.label_settings = _settings(_spaced(_font_bold, 4), 44, PARCHMENT, 7)
	_tag_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag_lines.add_child(_tag_label)

	# --- Fast-forward badge (top-right): two drawn chevrons + "×N" ------------
	_speed_box = HBoxContainer.new()
	_speed_box.add_theme_constant_override("separation", 10)
	_speed_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_box.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_speed_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_speed_box.offset_right = -72.0
	_speed_box.offset_top = 64.0
	_speed_box.modulate.a = 0.0
	_root.add_child(_speed_box)
	var arrows: FastForwardIcon = FastForwardIcon.new()
	arrows.color = PARCHMENT
	arrows.custom_minimum_size = Vector2(46.0, 30.0)
	arrows.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_box.add_child(arrows)
	_speed_label = UITheme.make_label("", 38, PARCHMENT)
	_speed_label.label_settings = _settings(_spaced(_font_bold, 2), 38, PARCHMENT, 6)
	_speed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_box.add_child(_speed_label)

	# --- Hotkey hint (keycap + caption), shown when a scripted shot "presses" a key ---
	_key_hint = KeyHint.new()
	_key_hint.name = "KeyHint"
	_key_hint.font = _font_bold
	_key_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_key_hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_key_hint)

	# --- Fade curtain (above everything) ------------------------------------
	_fade = ColorRect.new()
	_fade.name = "FadeCurtain"
	_fade.color = Color(0.0, 0.0, 0.0, 1.0)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)

	cursor = ShowcaseCursor.new()
	cursor.name = "ShowcaseCursor"
	_root.add_child(cursor)
	_root.move_child(cursor, _fade.get_index())


func _make_rule() -> ColorRect:
	var r: ColorRect = ColorRect.new()
	r.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.82)
	r.custom_minimum_size = Vector2(220.0, 2.0)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


func _make_label(ls: LabelSettings, parent: Control) -> Label:
	var l: Label = UITheme.make_label("", ls.font_size, ls.font_color)
	l.label_settings = ls
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


static func _settings(font: Font, font_size: int, color: Color, outline: int = 0) -> LabelSettings:
	var ls: LabelSettings = LabelSettings.new()
	ls.font = font
	ls.font_size = font_size
	ls.font_color = color
	if outline > 0:
		ls.outline_size = outline
		ls.outline_color = Color(0.04, 0.03, 0.02, 0.88)
	ls.shadow_color = Color(0.0, 0.0, 0.0, 0.72)
	ls.shadow_size = 8
	ls.shadow_offset = Vector2(0.0, 2.0)
	return ls


static func _spaced(base: Font, spacing: int) -> FontVariation:
	var fv: FontVariation = FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = spacing
	return fv


# =========================================================================
# Public API
# =========================================================================

func set_canvas_factor(f: float) -> void:
	canvas_factor = maxf(0.1, f)
	if is_equal_approx(canvas_factor, 1.0):
		_root.scale = Vector2.ONE
		_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		return
	_root.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_root.position = Vector2.ZERO
	_root.size = Vector2(get_tree().root.size)
	_root.scale = Vector2.ONE / canvas_factor


func set_fade(alpha: float) -> void:
	_fade.color.a = clampf(alpha, 0.0, 1.0)


func get_fade() -> float:
	return _fade.color.a


func show_tag(text: String, sub: String = "", side: String = "left") -> void:
	_tag_side = side
	_tag_label.text = text
	_tag_sub.text = sub
	_tag_sub.visible = not sub.is_empty()
	_tag_target = 1.0 if not text.is_empty() else 0.0


func hide_tag(immediate: bool = false) -> void:
	_tag_target = 0.0
	if immediate:
		_tag_alpha = 0.0
		_tag_box.modulate.a = 0.0


func get_tag_text() -> String:
	return _tag_label.text if _tag_target > 0.0 else ""


## Fast-forward badge: shown while the shot's sim speed multiplier is clearly above 1x.
func set_speed_badge(multiplier: float, label: String = "") -> void:
	if multiplier >= 1.25:
		_speed_target = 1.0
		_speed_label.text = label if not label.is_empty() else "×%d" % maxi(2, roundi(multiplier))
	else:
		_speed_target = 0.0


## Keycap hint (e.g. "F2" + "盾墙阵") that pops in, holds ~1.6 s and fades; a new key replaces it.
func show_key_hint(key: String, caption: String = "") -> void:
	_key_hint.show_key(key, caption)


func get_key_hint_text() -> String:
	return _key_hint.key if _key_hint.age < KeyHint.HOLD + KeyHint.FADE else ""


func get_speed_badge_visible() -> bool:
	return _speed_target > 0.0


func show_title(card: Dictionary) -> void:
	_title_root.visible = true
	_title_zh.text = String(card.get("title_zh", "空  冕"))
	_title_en.text = String(card.get("title_en", "THE EMPTY CROWN"))
	_subtitle.text = String(card.get("subtitle", ""))
	_subtitle.visible = not _subtitle.text.is_empty()
	_footer.text = String(card.get("footer", ""))
	_footer.visible = not _footer.text.is_empty()
	update_title(0.0)


func hide_title() -> void:
	_title_root.visible = false


func is_title_visible() -> bool:
	return _title_root.visible


## Staggered title-card reveal (t = seconds since the card appeared).
func update_title(t: float) -> void:
	if not _title_root.visible:
		return
	_emblem.modulate.a = smoothstep(0.05, 0.9, t)
	_title_zh.modulate.a = smoothstep(0.25, 1.2, t)
	var ea: float = smoothstep(0.7, 1.6, t)
	_title_en.modulate.a = ea
	_rule_l.modulate.a = ea
	_rule_r.modulate.a = ea
	_subtitle.modulate.a = smoothstep(1.2, 2.0, t)
	_footer.modulate.a = smoothstep(1.6, 2.4, t)


func update_overlay(delta: float) -> void:
	if not is_equal_approx(_tag_alpha, _tag_target):
		var step_v: float = delta / TAG_FADE
		_tag_alpha = move_toward(_tag_alpha, _tag_target, step_v)
	# Tag reveal (same for every shot): the gold bar grows up first, the text eases in from the side
	# (ease-out slide), the optional sequence line settles a beat later; hiding runs it in reverse.
	var a: float = _tag_alpha
	_tag_box.modulate.a = smoothstep(0.0, 0.35, a)
	_tag_bar.pivot_offset = Vector2(0.0, _tag_bar.size.y)
	_tag_bar.scale = Vector2(1.0, smoothstep(0.0, 0.6, a))
	_tag_label.modulate.a = smoothstep(0.2, 1.0, a)
	_tag_sub.modulate.a = smoothstep(0.4, 1.0, a)
	var slide: float = 24.0 * pow(1.0 - a, 3.0)
	if _tag_side == "right":
		_tag_box.position = Vector2(_root.size.x - _tag_box.size.x - 72.0 + slide, _root.size.y - 120.0 - _tag_box.size.y)
	else:
		_tag_box.position.x = 72.0 - slide
		var lift: float = 78.0
		if _tag_side == "left_high":
			lift = 150.0
		elif _tag_side == "left_dock":
			lift = 282.0 # above the battle HUD's squad-card dock
		_tag_box.position.y = _root.size.y - lift - _tag_box.size.y
	if not is_equal_approx(_speed_alpha, _speed_target):
		_speed_alpha = move_toward(_speed_alpha, _speed_target, delta / 0.25)
	_speed_box.modulate.a = _speed_alpha
	_key_hint.advance(delta)
	cursor.update_cursor(delta)


## Bottom-centre keycap: a pressed-in key face with the key name, plus a caption to its right.
class KeyHint extends Control:
	const HOLD: float = 1.6
	const FADE: float = 0.4
	const POP: float = 0.16
	var font: Font
	var key: String = ""
	var caption: String = ""
	var age: float = 99.0

	func show_key(p_key: String, p_caption: String) -> void:
		key = p_key
		caption = p_caption
		age = 0.0
		queue_redraw()

	func advance(delta: float) -> void:
		if age > HOLD + FADE + 0.1:
			return
		age += delta
		queue_redraw()

	func _draw() -> void:
		if key.is_empty() or font == null or age > HOLD + FADE:
			return
		var a: float = clampf(age / 0.12, 0.0, 1.0) * (1.0 - clampf((age - HOLD) / FADE, 0.0, 1.0))
		# Key travels down a few px while "pressed" (first POP seconds), then springs back.
		var press: float = sin(clampf(age / POP, 0.0, 1.0) * PI)
		var ks: int = 40
		var cs: int = 34
		var key_w: float = maxf(86.0, font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, ks).x + 44.0)
		var key_h: float = 78.0
		var cap_w: float = font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, cs).x if not caption.is_empty() else 0.0
		var total: float = key_w + (24.0 + cap_w if cap_w > 0.0 else 0.0)
		var origin: Vector2 = Vector2((size.x - total) * 0.5, size.y * 0.60)
		var depth: float = 9.0
		var face_y: float = origin.y + press * (depth - 2.0)
		var base: StyleBoxFlat = StyleBoxFlat.new()
		base.bg_color = Color(0.20, 0.15, 0.10, 0.95 * a)
		base.set_corner_radius_all(12)
		base.anti_aliasing = true
		draw_style_box(base, Rect2(Vector2(origin.x, origin.y + depth), Vector2(key_w, key_h)))
		var face: StyleBoxFlat = StyleBoxFlat.new()
		face.bg_color = Color(0.95, 0.91, 0.82, 0.97 * a)
		face.border_color = Color(0.86, 0.70, 0.40, a)
		face.set_border_width_all(3)
		face.set_corner_radius_all(12)
		face.anti_aliasing = true
		draw_style_box(face, Rect2(Vector2(origin.x, face_y), Vector2(key_w, key_h)))
		var tw: float = font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, ks).x
		draw_string(font, Vector2(origin.x + (key_w - tw) * 0.5, face_y + key_h * 0.5 + ks * 0.36), key,
			HORIZONTAL_ALIGNMENT_LEFT, -1, ks, Color(0.10, 0.07, 0.05, a))
		if cap_w > 0.0:
			var cp: Vector2 = Vector2(origin.x + key_w + 24.0, origin.y + key_h * 0.5 + cs * 0.38 + depth * 0.5)
			draw_string_outline(font, cp, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, cs, 8, Color(0.05, 0.04, 0.03, 0.85 * a))
			draw_string(font, cp, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, cs, Color(0.95, 0.91, 0.82, a))


## Two filled chevrons (fast-forward), drawn so the badge does not depend on font glyph coverage.
class FastForwardIcon extends Control:
	var color: Color = Color.WHITE

	func _draw() -> void:
		var w: float = size.x * 0.5
		var h: float = size.y
		var ink: Color = Color(0.05, 0.04, 0.03, 0.85)
		for i in range(2):
			var x0: float = float(i) * w
			var pts: PackedVector2Array = PackedVector2Array([Vector2(x0, 0.0), Vector2(x0 + w, h * 0.5), Vector2(x0, h)])
			draw_colored_polygon(pts, color)
			var outline: PackedVector2Array = pts.duplicate()
			outline.append(pts[0])
			draw_polyline(outline, ink, 2.5, true)
