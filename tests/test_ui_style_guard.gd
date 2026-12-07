extends SceneTree
## Automated Medieval UI Style & Tactile Feel Guard.
## Runs in `-Mode fast` to prevent future edits from drifting back into generic flat/rounded-rect
## SaaS UI or introducing visual/layout regressions across `scripts/view/` and `scripts/campaign_view/`.

const UI_DIRS: Array[String] = [
	"res://scripts/view",
	"res://scripts/campaign_view",
]

# Only tiny square progress-bar fills are allowed to allocate StyleBoxFlat.
# Every panel, modal, card, badge, tab, tooltip, or button MUST use UITheme / PaintedPanelStyle.
const STYLEBOX_FLAT_ALLOWLIST: Dictionary = {
	"res://scripts/view/ui_theme.gd": 2,
	"res://scripts/view/battle_hud.gd": 1,
}

var _failures: Array[String] = []
var _checks: int = 0


func _init() -> void:
	_run_static_source_checks()
	_run_runtime_theme_checks()
	_run_tactile_margin_checks()

	if _failures.is_empty():
		print("[UI_STYLE_GUARD] PASS (%d checks passed)" % _checks)
		quit(0)
	else:
		for msg: String in _failures:
			push_error("[UI_STYLE_GUARD] FAIL: %s" % msg)
		print("[UI_STYLE_GUARD] FAILED (%d failures / %d checks)" % [_failures.size(), _checks])
		quit(1)


func _expect(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)


func _strip_comment(line: String) -> String:
	var in_single: bool = false
	var in_double: bool = false
	var escaped: bool = false
	for i: int in range(line.length()):
		var ch: String = line.substr(i, 1)
		if escaped:
			escaped = false
			continue
		if ch == "\\":
			escaped = true
			continue
		if ch == "'" and not in_double:
			in_single = not in_single
		elif ch == "\"" and not in_single:
			in_double = not in_double
		elif ch == "#" and not in_single and not in_double:
			return line.substr(0, i)
	return line


func _collect_gd_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var da: DirAccess = DirAccess.open(dir_path)
	if da == null:
		return out
	da.list_dir_begin()
	while true:
		var entry: String = da.get_next()
		if entry == "":
			break
		if entry.begins_with("."):
			continue
		var full: String = dir_path + "/" + entry
		if da.current_is_dir():
			out.append_array(_collect_gd_files(full))
		elif entry.ends_with(".gd"):
			out.append(full)
	da.list_dir_end()
	out.sort()
	return out


func _run_static_source_checks() -> void:
	var files: Array[String] = []
	for d: String in UI_DIRS:
		files.append_array(_collect_gd_files(d))
	_expect(files.size() >= 35, "Expected >=35 UI scripts across scripts/view & scripts/campaign_view, found %d" % files.size())

	var corner_hits: Array[String] = []
	var flat_counts: Dictionary = {}
	var bad_rid_uv: Array[String] = []
	var master_mute_hits: Array[String] = []

	for path: String in files:
		var txt: String = FileAccess.get_file_as_string(path)
		var lines: PackedStringArray = txt.split("\n")
		for idx: int in range(lines.size()):
			var code: String = _strip_comment(lines[idx])
			if code.strip_edges().is_empty():
				continue
			if code.find("corner_radius") != -1:
				corner_hits.append("%s:%d" % [path, idx + 1])
			if code.find("StyleBoxFlat.new") != -1:
				flat_counts[path] = int(flat_counts.get(path, 0)) + 1
			if path.ends_with("painted_panel_style.gd") and code.find("to_canvas_item.get_id") != -1:
				bad_rid_uv.append("%s:%d" % [path, idx + 1])
			if path.ends_with("battle_audio_view.gd") and code.find("set_bus_mute(0") != -1:
				master_mute_hits.append("%s:%d" % [path, idx + 1])

	_expect(
		corner_hits.is_empty(),
		"Forbidden rounded-rectangle `corner_radius` in UI scripts (use UITheme/PaintedPanelStyle chamfered frames instead): %s" % ", ".join(corner_hits)
	)

	var flat_violations: Array[String] = []
	for path: String in flat_counts.keys():
		var count: int = int(flat_counts[path])
		var max_allowed: int = int(STYLEBOX_FLAT_ALLOWLIST.get(path, 0))
		if count > max_allowed:
			flat_violations.append("%s (found %d, max %d)" % [path, count, max_allowed])
	_expect(
		flat_violations.is_empty(),
		"Unauthorized StyleBoxFlat.new() in UI scripts (use UITheme.make_panel_style / make_card_style / make_pill_style / make_stat_chip instead): %s" % ", ".join(flat_violations)
	)

	_expect(
		bad_rid_uv.is_empty(),
		"PaintedPanelStyle must not hash volatile to_canvas_item.get_id() (causes sibling wood-grain UV flicker): %s" % ", ".join(bad_rid_uv)
	)
	_expect(
		master_mute_hits.is_empty(),
		"BattleAudioView must not mute Master bus 0 (breaks BGM): %s" % ", ".join(master_mute_hits)
	)


func _run_runtime_theme_checks() -> void:
	var th: Theme = UITheme.get_global_theme()
	_expect(th != null, "UITheme.get_global_theme() returned null")
	if th == null:
		return

	# CheckBox: both unchecked and checked icons must exist and unchecked must have visible border pixels.
	var cb_unchecked: Texture2D = th.get_icon("unchecked", "CheckBox")
	var cb_checked: Texture2D = th.get_icon("checked", "CheckBox")
	_expect(cb_unchecked != null and cb_checked != null, "Global theme missing CheckBox checked/unchecked textures")
	if cb_unchecked != null:
		var img: Image = cb_unchecked.get_image()
		var opaque_border_px: int = 0
		if img != null:
			var w: int = img.get_width()
			var h: int = img.get_height()
			for x: int in range(w):
				if img.get_pixel(x, 1).a > 0.5:
					opaque_border_px += 1
				if img.get_pixel(x, maxi(0, h - 2)).a > 0.5:
					opaque_border_px += 1
		_expect(opaque_border_px >= 16, "Unchecked CheckBox frame must have visible forged border pixels (found %d)" % opaque_border_px)

	# CheckBox pressed StyleBox must match normal (no unwanted box around checked text) and hover must keep identical margins.
	var cb_n: StyleBox = th.get_stylebox("normal", "CheckBox")
	var cb_p: StyleBox = th.get_stylebox("pressed", "CheckBox")
	var cb_h: StyleBox = th.get_stylebox("hover", "CheckBox")
	_expect(cb_n == cb_p, "CheckBox pressed StyleBox must match normal so toggled checkboxes don't box the text label")
	if cb_n != null and cb_h != null:
		_expect(
			is_equal_approx(cb_n.content_margin_left, cb_h.content_margin_left)
			and is_equal_approx(cb_n.content_margin_right, cb_h.content_margin_right)
			and is_equal_approx(cb_n.content_margin_top, cb_h.content_margin_top)
			and is_equal_approx(cb_n.content_margin_bottom, cb_h.content_margin_bottom),
			"CheckBox normal vs hover content margins must match exactly (zero hover shift)"
		)

	# Required medieval global theme entries must be PaintedPanelStyle (never StyleBoxFlat).
	var style_checks: Array = [
		["normal", "OptionButton"],
		["hover", "OptionButton"],
		["panel", "PopupMenu"],
		["hover", "PopupMenu"],
		["normal", "LineEdit"],
		["focus", "LineEdit"],
		["slider", "HSlider"],
		["scroll", "VScrollBar"],
		["grabber", "VScrollBar"],
		["scroll", "HScrollBar"],
		["grabber", "HScrollBar"],
		["panel", "TooltipPanel"],
		["normal", "Button"],
	]
	for pair: Variant in style_checks:
		var arr: Array = pair as Array
		var name_key: String = String(arr[0])
		var type_key: String = String(arr[1])
		var sb: StyleBox = th.get_stylebox(name_key, type_key)
		_expect(sb != null and not (sb is StyleBoxFlat), "Global theme %s.%s must be a medieval StyleBox (got %s)" % [type_key, name_key, str(sb)])

	# Core UITheme factories must produce medieval painted/textured boxes, never StyleBoxFlat.
	var s_panel: StyleBox = UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD)
	var s_card: StyleBox = UITheme.make_card_style()
	var s_pill: StyleBox = UITheme.make_pill_style()
	var s_btn: StyleBox = UITheme.make_button_style()
	_expect(s_panel is PaintedPanelStyle, "UITheme.make_panel_style() must return PaintedPanelStyle")
	_expect(s_card is PaintedPanelStyle, "UITheme.make_card_style() must return PaintedPanelStyle")
	_expect(s_pill is PaintedPanelStyle, "UITheme.make_pill_style() must return PaintedPanelStyle")
	_expect(s_btn is PaintedPanelStyle, "UITheme.make_button_style() must return PaintedPanelStyle")


func _run_tactile_margin_checks() -> void:
	# Menu nav button normal/hover/pressed must keep identical left/right margins (zero horizontal jitter).
	var nav_btn: Button = UITheme.make_menu_nav_button("测试按钮")
	var n_sb: StyleBox = nav_btn.get_theme_stylebox("normal")
	var h_sb: StyleBox = nav_btn.get_theme_stylebox("hover")
	var p_sb: StyleBox = nav_btn.get_theme_stylebox("pressed")
	_expect(n_sb != null and h_sb != null and p_sb != null, "make_menu_nav_button missing normal/hover/pressed StyleBoxes")
	if n_sb != null and h_sb != null and p_sb != null:
		_expect(
			is_equal_approx(n_sb.content_margin_left, h_sb.content_margin_left)
			and is_equal_approx(n_sb.content_margin_left, p_sb.content_margin_left),
			"Menu nav button left margin must stay identical across normal/hover/pressed"
		)
	nav_btn.free()
