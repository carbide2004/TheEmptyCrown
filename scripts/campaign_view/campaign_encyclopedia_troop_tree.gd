class_name CampaignEncyclopediaTroopTree
extends Control
## Pure view: lays out model-provided troop nodes by tier, then paints the upgrade links behind them.

signal entry_selected(key: String)

const PAD: float = 10.0
const HEAD: float = 28.0
const NODE_SIZE: Vector2 = Vector2(151.0, 37.0)
const COLUMN_GAP: float = 31.0
const ROW_GAP: float = 11.0

var _positions: Dictionary[String, Rect2] = {}
var _highlighted: Dictionary[String, bool] = {}
var _edges: Array[Dictionary] = []


func setup(tree: Dictionary) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_positions.clear()
	_highlighted.clear()
	_edges.clear()
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	var tier_rows: Dictionary[int, Array] = {}
	var rows: Array = tree.get("nodes", []) as Array
	for row: Dictionary in rows:
		var tier: int = int(row.get("tier", 1))
		if not tier_rows.has(tier):
			tier_rows[tier] = []
		tier_rows[tier].append(row)
	var tiers: Array[int] = []
	tiers.assign(tier_rows.keys())
	tiers.sort()
	for edge: Dictionary in (tree.get("edges", []) as Array):
		_edges.append(edge)
	var tallest: int = 0
	for tier: int in tiers:
		tallest = maxi(tallest, tier_rows[tier].size())
	for column: int in range(tiers.size()):
		var tier: int = tiers[column]
		var x: float = PAD + column * (NODE_SIZE.x + COLUMN_GAP)
		var heading: Label = UITheme.make_label("%d 阶" % tier, 14, UITheme.TEXT_DIM)
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.position = Vector2(x, PAD)
		heading.size.x = NODE_SIZE.x
		heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(heading)
		var entries: Array = tier_rows[tier]
		if column > 0:
			# Preserve the order among siblings, but align families with their nearest predecessor.
			entries.sort_custom(_predecessor_above)
		var offset_y: float = float(tallest - entries.size()) * (NODE_SIZE.y + ROW_GAP) * 0.5
		for index: int in range(entries.size()):
			var row: Dictionary = entries[index]
			_add_node(row, Vector2(x, PAD + HEAD + offset_y + index * (NODE_SIZE.y + ROW_GAP)))
	custom_minimum_size = Vector2(
		PAD * 2.0 + tiers.size() * NODE_SIZE.x + maxi(0, tiers.size() - 1) * COLUMN_GAP,
		PAD * 2.0 + HEAD + tallest * NODE_SIZE.y + maxi(0, tallest - 1) * ROW_GAP)
	queue_redraw()


func _predecessor_above(first: Dictionary, second: Dictionary) -> bool:
	var a: float = _parent_center(String(first.get("key", "")))
	var b: float = _parent_center(String(second.get("key", "")))
	if not is_equal_approx(a, b):
		return a < b
	return String(first.get("key", "")) < String(second.get("key", ""))


func _parent_center(key: String) -> float:
	var total: float = 0.0
	var count: int = 0
	for edge: Dictionary in _edges:
		var parent: String = String(edge.get("from", ""))
		if String(edge.get("to", "")) == key and _positions.has(parent):
			total += _positions[parent].get_center().y
			count += 1
	return total / count if count > 0 else 0.0


func _add_node(row: Dictionary, pos: Vector2) -> void:
	var key: String = String(row.get("key", ""))
	var title: String = String(row.get("title", key))
	var button: Button = UITheme.make_button(title, NODE_SIZE, 14)
	button.name = "EncyclopediaTreeNode"
	button.set_meta("entry_key", key)
	button.position = pos
	button.size = NODE_SIZE
	button.clip_text = true
	button.tooltip_text = title
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(func() -> void: entry_selected.emit(key))
	add_child(button)
	_positions[key] = Rect2(pos, NODE_SIZE)
	if bool(row.get("highlighted", false)):
		_highlighted[key] = true
		UITheme.apply_button_tint(button, Color(0.35, 0.27, 0.15, 0.98), UITheme.GOLD, 2, 8.0, 4.0)
		button.add_theme_color_override("font_color", UITheme.GOLD)
		button.tooltip_text = "%s（当前条目）" % title


func _draw() -> void:
	for edge: Dictionary in _edges:
		var parent: String = String(edge.get("from", ""))
		var child: String = String(edge.get("to", ""))
		if not _positions.has(parent) or not _positions.has(child):
			continue
		var start: Vector2 = _positions[parent].get_center() + Vector2(NODE_SIZE.x / 2.0, 0.0)
		var dest: Vector2 = _positions[child].get_center() - Vector2(NODE_SIZE.x / 2.0, 0.0)
		var bend: float = start.x + minf(COLUMN_GAP / 2.0, (dest.x - start.x) / 2.0)
		var color: Color = UITheme.GOLD if _highlighted.has(parent) or _highlighted.has(child) else UITheme.TEXT_DIM
		draw_polyline(PackedVector2Array([start, Vector2(bend, start.y), Vector2(bend, dest.y), dest]), color, 2.0, true)
		draw_line(dest - Vector2(5.0, 3.0), dest, color, 1.5, true)
		draw_line(dest - Vector2(5.0, -3.0), dest, color, 1.5, true)
