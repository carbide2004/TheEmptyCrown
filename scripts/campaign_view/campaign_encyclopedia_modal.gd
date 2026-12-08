class_name CampaignEncyclopediaModal
extends Control
## Campaign-only encyclopedia. Pages are supplied by the read-only encyclopedia model.

signal closed()
signal screen_switch_requested(tab_id: String)

const PAGE_SIZE: int = 36
const CHRONICLE_PAGE_SIZE: int = 12
const CHRONICLE_KEY: String = "chronicle:all"
const HISTORY_LIMIT: int = 48
const RECENT_LIMIT: int = 12
const SEARCH_DELAY: float = 0.12
const LINK_COLOR: Color = Color(0.98, 0.81, 0.51)
const FILTER_CONTROLS: Dictionary = {
	"faction_id": ["势力", "EncyclopediaFilterFaction"],
	"group": ["类别", "EncyclopediaFilterGroup"],
	"status": ["状态", "EncyclopediaFilterStatus"],
	"tier": ["阶级", "EncyclopediaFilterTier"],
	"role": ["兵种定位", "EncyclopediaFilterRole"],
}

var _world: CampaignWorld
var _model: CampaignEncyclopedia
var _categories: Array[Dictionary] = []
var _entries: Array[Dictionary] = []
var _category: String = ""
var _entry_key: String = ""
var _query: String = ""
var _filters: Dictionary = {}
var _sort_by: String = "title"
var _recent_entries: Array[String] = []
var _previous_focus: WeakRef
var _list_page: int = 0
var _chronicle_page: int = 0
var _chronicle_year: int = -1
var _chronicle_kingdom: String = ""
var _back: Array[Dictionary] = []
var _forward: Array[Dictionary] = []
var _allow_management_tabs: bool = true

var _modal_panel: PanelContainer
var _top_nav: CampaignTopNav
var _search: LineEdit
var _bookmark_button: Button
var _directory_tools: GridContainer
var _search_timer: Timer
var _prev: Button
var _next: Button
var _crumb_category: Button
var _crumb_entry: Label
var _crumb_divider: Label
var _category_list: VBoxContainer
var _results: VBoxContainer
var _list_scroll: ScrollContainer
var _result_title: Label
var _pager: HBoxContainer
var _page_prev: Button
var _page_next: Button
var _page_status: Label
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	hide()
	set_process_input(false)


func open_modal(world: CampaignWorld, key: String = "", allow_management_tabs: bool = true) -> void:
	if world == null or world.registry == null:
		return
	_allow_management_tabs = allow_management_tabs
	if not visible:
		var focus: Control = get_viewport().gui_get_focus_owner()
		_previous_focus = weakref(focus) if focus != null and not is_ancestor_of(focus) else null
		if _previous_focus != null:
			focus.release_focus()
	var model: CampaignEncyclopedia = world.get_encyclopedia()
	if _world != world or _model != model:
		_world = world
		_model = model
		_back.clear()
		_forward.clear()
		_category = ""
		_entry_key = ""
		_query = ""
		_filters.clear()
		_sort_by = "title"
		_recent_entries.clear()
		_list_page = 0
		_chronicle_page = 0
		_chronicle_year = -1
		_chronicle_kingdom = ""
	_categories = _model.get_categories(_world)
	if key.is_empty():
		if _is_home():
			_refresh()
		else:
			_open_category("")
	elif not _open_page(key, false):
		_refresh()
	if _modal_panel != null and is_inside_tree():
		var vp: Vector2 = get_viewport().get_visible_rect().size
		_modal_panel.custom_minimum_size = CampaignTopNav.compute_shell_size(vp)
	if _top_nav != null:
		_top_nav.set_management_tabs_visible(_allow_management_tabs)
		_top_nav.set_active_tab(CampaignTopNav.TAB_ENCYCLOPEDIA)
	if world.player != null:
		var mods: Dictionary = world.get_player_modifiers()
		var can_up: bool = world.player.has_any_upgradable_troops(world.registry, world.rules, mods)
		var has_h_pts: bool = world.player.has_any_hero_progression_pending(world.skill_data)
		set_nav_badges(can_up, has_h_pts)
	show()
	set_process_input(true)
	_play_ui_sfx("sfx_page_turn")


func _play_ui_sfx(cue_id: String, gain_db: float = 0.0) -> void:
	var tree: SceneTree = get_tree()
	var ua: Node = tree.root.get_node_or_null("UIAudio") if (tree != null and tree.root != null) else null
	if ua != null:
		ua.call("play_sfx", cue_id, gain_db)


func set_nav_badges(party_badge: bool, char_badge: bool) -> void:
	if _top_nav == null:
		return
	_top_nav.set_badge(CampaignTopNav.TAB_PARTY, party_badge, Color(0.36, 0.88, 0.50, 1.0))
	_top_nav.set_badge(CampaignTopNav.TAB_CHARACTER, char_badge, UITheme.GOLD.lightened(0.18))


func close_modal() -> void:
	if not visible:
		return
	_search_timer.stop()
	_search.release_focus()
	set_process_input(false)
	hide()
	closed.emit()
	var previous: Control = _previous_focus.get_ref() as Control if _previous_focus != null else null
	_previous_focus = null
	if is_instance_valid(previous) and previous.is_visible_in_tree():
		previous.grab_focus()


func are_management_tabs_allowed() -> bool:
	return _allow_management_tabs


func is_text_input_focused() -> bool:
	return _search != null and _search.has_focus()


func current_entry_key() -> String:
	return _entry_key


func open_entry(key: String) -> void:
	if _open_page(key, false):
		_play_ui_sfx("sfx_page_turn")


func go_back() -> void:
	if _back.is_empty():
		return
	_forward.append(_snapshot())
	_apply_snapshot(_back.pop_back())
	_play_ui_sfx("sfx_page_turn")


func go_forward() -> void:
	if _forward.is_empty():
		return
	_back.append(_snapshot())
	_apply_snapshot(_forward.pop_back())
	_play_ui_sfx("sfx_page_turn")


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		if not key.pressed or key.echo:
			return
		if key.keycode == KEY_ESCAPE or (key.keycode == KEY_N and not is_text_input_focused()
				and not key.alt_pressed and not key.ctrl_pressed and not key.meta_pressed):
			get_viewport().set_input_as_handled()
			close_modal()
			return
		if not key.alt_pressed:
			return
		if key.keycode == KEY_LEFT:
			go_back()
		elif key.keycode == KEY_RIGHT:
			go_forward()
		else:
			return
	elif event is InputEventMouseButton:
		var mouse: InputEventMouseButton = event as InputEventMouseButton
		if not mouse.pressed:
			return
		if mouse.button_index == MOUSE_BUTTON_XBUTTON1:
			go_back()
		elif mouse.button_index == MOUSE_BUTTON_XBUTTON2:
			go_forward()
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.035, 0.028, 0.022, 0.78)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_modal_panel = PanelContainer.new()
	_modal_panel.custom_minimum_size = Vector2(1380.0, 800.0)
	_modal_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 4, 0.0, 0.0))
	center.add_child(_modal_panel)

	var shell_vb: VBoxContainer = VBoxContainer.new()
	shell_vb.add_theme_constant_override("separation", 0)
	_modal_panel.add_child(shell_vb)

	_top_nav = CampaignTopNav.new()
	_top_nav.set_active_tab(CampaignTopNav.TAB_ENCYCLOPEDIA)
	_top_nav.tab_selected.connect(func(tid: String) -> void:
		if not _allow_management_tabs and tid != CampaignTopNav.TAB_ENCYCLOPEDIA:
			return
		screen_switch_requested.emit(tid)
	)
	_top_nav.close_requested.connect(close_modal)
	shell_vb.add_child(_top_nav)

	var body_pad: MarginContainer = MarginContainer.new()
	body_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_pad.add_theme_constant_override("margin_left", 14)
	body_pad.add_theme_constant_override("margin_right", 14)
	body_pad.add_theme_constant_override("margin_top", 10)
	body_pad.add_theme_constant_override("margin_bottom", 12)
	shell_vb.add_child(body_pad)

	var shell: VBoxContainer = VBoxContainer.new()
	shell.add_theme_constant_override("separation", 9)
	body_pad.add_child(shell)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 7)
	shell.add_child(header)
	_prev = _action(header, "‹", Vector2(34, 32), go_back)
	_prev.tooltip_text = "后退 · Alt + ←"
	_next = _action(header, "›", Vector2(34, 32), go_forward)
	_next.tooltip_text = "前进 · Alt + →"

	var crumb: HBoxContainer = HBoxContainer.new()
	crumb.add_theme_constant_override("separation", 5)
	crumb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(crumb)
	_action(crumb, "首页", Vector2(56, 30), _open_category.bind(""))
	_crumb_category = _action(crumb, "", Vector2(68, 30), _open_current_category)
	_crumb_divider = UITheme.make_label("›", 15, UITheme.TEXT_DIM)
	crumb.add_child(_crumb_divider)
	_crumb_entry = UITheme.make_label("", 14, UITheme.TEXT_MAIN)
	_crumb_entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_crumb_entry.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	crumb.add_child(_crumb_entry)

	_search = LineEdit.new()
	_search.name = "EncyclopediaSearch"
	_search.placeholder_text = "搜索条目、称号或别名"
	_search.clear_button_enabled = true
	_search.custom_minimum_size = Vector2(248, 32)
	_search.add_theme_font_size_override("font_size", 14)
	_search.add_theme_color_override("font_color", UITheme.TEXT_MAIN)
	_search.add_theme_color_override("font_placeholder_color", UITheme.TEXT_DIM)
	_search.add_theme_stylebox_override("normal", UITheme.make_pill_style(Color(0.095, 0.080, 0.066, 0.95), UITheme.BORDER_MUTED, 10.0, 4.0))
	_search.add_theme_stylebox_override("focus", UITheme.make_pill_style(Color(0.115, 0.095, 0.076, 0.98), UITheme.GOLD, 10.0, 4.0))
	_search.text_changed.connect(_search_changed)
	_search.text_submitted.connect(_search_submit)
	header.add_child(_search)
	_bookmark_button = _action(header, "☆ 收藏", Vector2(86, 32), _toggle_bookmark)
	_bookmark_button.name = "EncyclopediaBookmarkToggle"
	_bookmark_button.hide()
	shell.add_child(HSeparator.new())

	var columns: HBoxContainer = HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 10)
	shell.add_child(columns)

	var catalog: VBoxContainer = _panel(columns)
	var catalog_panel: Control = catalog.get_parent() as Control
	catalog_panel.custom_minimum_size.x = 166.0
	catalog.add_child(UITheme.make_label("目录", 17, UITheme.GOLD))
	catalog.add_child(HSeparator.new())
	var catalog_scroll: ScrollContainer = _scroll(catalog)
	_category_list = _scroll_contents(catalog_scroll, 6)

	var listings: VBoxContainer = _panel(columns)
	var listings_panel: Control = listings.get_parent() as Control
	listings_panel.custom_minimum_size.x = 236.0
	listings_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	listings_panel.size_flags_stretch_ratio = 0.78
	_result_title = UITheme.make_label("", 17, UITheme.GOLD)
	_result_title.clip_text = true
	listings.add_child(_result_title)
	listings.add_child(HSeparator.new())
	_directory_tools = GridContainer.new()
	_directory_tools.name = "EncyclopediaDirectoryFilters"
	_directory_tools.columns = 2
	_directory_tools.add_theme_constant_override("h_separation", 6)
	_directory_tools.add_theme_constant_override("v_separation", 4)
	listings.add_child(_directory_tools)
	_list_scroll = _scroll(listings)
	_results = _scroll_contents(_list_scroll, 5)
	_pager = HBoxContainer.new()
	_pager.add_theme_constant_override("separation", 5)
	listings.add_child(_pager)
	_page_prev = _action(_pager, "上一页", Vector2(61, 30), _turn_list_page.bind(-1))
	_page_status = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	_page_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pager.add_child(_page_status)
	_page_next = _action(_pager, "下一页", Vector2(61, 30), _turn_list_page.bind(1))

	var article: VBoxContainer = _panel(columns, UITheme.BORDER_MUTED, 15, 10)
	var article_panel: Control = article.get_parent() as Control
	article_panel.name = "EncyclopediaArticle"
	article_panel.custom_minimum_size.x = 335.0
	article_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	article_panel.size_flags_stretch_ratio = 2.0
	_detail_scroll = _scroll(article)
	_detail_scroll.set_meta("anchor_id", "encyclopedia.detail_scroll")
	_detail = _scroll_contents(_detail_scroll, 10)

	_search_timer = Timer.new()
	_search_timer.one_shot = true
	_search_timer.timeout.connect(_refresh_results)
	add_child(_search_timer)


func _search_changed(text: String) -> void:
	_query = text
	_list_page = 0
	_search_timer.start(SEARCH_DELAY)


func _search_submit(_text: String) -> void:
	_search_timer.stop()
	_refresh_results()
	if not _entries.is_empty() and not _query.strip_edges().is_empty():
		_open_page(String(_entries[0].get("key", "")), true)
		_search.release_focus()


func _is_home() -> bool:
	return _category.is_empty() and _entry_key.is_empty() and _query.is_empty()


func _open_current_category() -> void:
	_open_category(_category)


func _open_category(id: String) -> void:
	if id == "chronicle":
		open_entry(CHRONICLE_KEY)
		return
	if _category == id and _entry_key.is_empty() and _query.is_empty():
		return
	_push_history()
	if _category != id or id.is_empty():
		_filters.clear()
		_sort_by = "title"
	_category = id
	_entry_key = ""
	_query = ""
	_list_page = 0
	_refresh()


func _open_page(key: String, keep_results: bool) -> bool:
	if _world == null or key.is_empty():
		return false
	var page: Dictionary = _get_page(key)
	if page.is_empty():
		return false
	var scroll_y: int = _list_scroll.scroll_vertical
	if _entry_key != key:
		_push_history()
	if not keep_results:
		_query = ""
		_list_page = 0
	var category: String = String(page.get("category", key.get_slice(":", 0)))
	if keep_results and _category == "bookmarks" and _query.strip_edges().is_empty():
		category = _category
	if category != _category or not keep_results:
		_filters.clear()
		if category != _category:
			_sort_by = "title"
	if not keep_results and category == "hero" and page.get("group") == "notable":
		_filters["group"] = "notable"
	_category = category
	_entry_key = key
	_remember_entry()
	_refresh(page)
	if keep_results:
		_list_scroll.set_deferred("scroll_vertical", scroll_y)
	else:
		_reveal_entry()
	return true


func _reveal_entry() -> void:
	for i in range(_entries.size()):
		if String(_entries[i].get("key", "")) == _entry_key:
			var current: int = i / PAGE_SIZE
			if current != _list_page:
				_list_page = current
				_render_rows()
			var row_index: int = i % PAGE_SIZE
			if row_index < _results.get_child_count():
				_reveal_row.call_deferred(_results.get_child(row_index))
			return


func _reveal_row(row: Control) -> void:
	if is_instance_valid(row) and _list_scroll.is_ancestor_of(row):
		_list_scroll.ensure_control_visible(row)


func _get_page(key: String) -> Dictionary:
	if key == CHRONICLE_KEY:
		return _model.get_chronicle_page(_world, _chronicle_year, _chronicle_kingdom)
	return _model.get_page(key, _world)


func _snapshot() -> Dictionary:
	return {"key": _entry_key, "category": _category, "query": _query, "page": _list_page,
		"filters": _filters.duplicate(), "sort": _sort_by,
		"chronicle_year": _chronicle_year, "chronicle_kingdom": _chronicle_kingdom, "chronicle_page": _chronicle_page}


func _push_history() -> void:
	_back.append(_snapshot())
	if _back.size() > HISTORY_LIMIT:
		_back.pop_front()
	_forward.clear()


func _apply_snapshot(snapshot: Dictionary) -> void:
	_entry_key = String(snapshot.get("key", ""))
	_category = String(snapshot.get("category", ""))
	_query = String(snapshot.get("query", ""))
	_list_page = int(snapshot.get("page", 0))
	_filters = (snapshot.get("filters", {}) as Dictionary).duplicate()
	_sort_by = String(snapshot.get("sort", "title"))
	_remember_entry()
	_chronicle_year = int(snapshot.get("chronicle_year", -1))
	_chronicle_kingdom = String(snapshot.get("chronicle_kingdom", ""))
	_chronicle_page = int(snapshot.get("chronicle_page", 0))
	_refresh()


func _refresh(page: Dictionary = {}) -> void:
	_search_timer.stop()
	if _search.text != _query:
		_search.text = _query
	var selected: Dictionary = page
	if selected.is_empty() and not _entry_key.is_empty():
		selected = _get_page(_entry_key)
		if selected.is_empty():
			_entry_key = ""
	_prev.disabled = _back.is_empty()
	_next.disabled = _forward.is_empty()
	_crumb_category.text = "›  " + _category_name(_category)
	_crumb_category.visible = not _category.is_empty()
	_crumb_divider.visible = not _entry_key.is_empty()
	_crumb_entry.text = String(selected.get("title", ""))
	_render_categories()
	_render_directory_tools()
	_refresh_results()
	_refresh_bookmark()
	_render_article(selected)


func _render_categories() -> void:
	_clear_children(_category_list)
	var home: Button = _action(_category_list, "百科首页", Vector2(0, 34), _open_category.bind(""))
	home.name = "EncyclopediaHomeCategory"
	home.alignment = HORIZONTAL_ALIGNMENT_LEFT
	UITheme.apply_tab_style(home, _category.is_empty(), UITheme.GOLD, 10.0, 5.0)
	for row in _categories:
		var id: String = String(row.get("id", ""))
		var caption: String = String(row.get("name_zh", id))
		if int(row.get("count", 0)) > 0 or id == "bookmarks":
			caption += "  %d" % int(row.get("count", 0))
		var button: Button = _action(_category_list, caption, Vector2(0, 34), _open_category.bind(id))
		if id == "bookmarks":
			button.name = "EncyclopediaBookmarksCategory"
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		UITheme.apply_tab_style(button, id == _category, UITheme.GOLD, 10.0, 5.0)


func _refresh_results() -> void:
	var phrase: String = _query.strip_edges()
	var global_search: bool = not phrase.is_empty()
	var scope: String = "" if global_search else _category
	_entries = _model.get_entries(scope, phrase, _world, {} if global_search else _filters, "title" if global_search else _sort_by)
	_result_title.text = "%s · %d" % ["全局搜索" if global_search else _category_name(scope), _entries.size()]
	_directory_tools.visible = not global_search and _directory_tools.get_child_count() > 0
	_render_rows()


func _render_rows() -> void:
	_clear_children(_results)
	_list_scroll.set_deferred("scroll_vertical", 0)
	var pages: int = maxi(1, ceili(float(_entries.size()) / float(PAGE_SIZE)))
	_list_page = clampi(_list_page, 0, pages - 1)
	_pager.visible = pages > 1
	_page_status.text = "%d / %d" % [_list_page + 1, pages]
	_page_prev.disabled = _list_page == 0
	_page_next.disabled = _list_page + 1 == pages
	if _entries.is_empty():
		var hint: String = "点条目右上角的星标，即可在这里查看。" if _category == "bookmarks" and _query.is_empty() else "未找到条目。"
		_results.add_child(_wrap(hint, 14, UITheme.TEXT_DIM))
		return
	var grouped: bool = not _query.strip_edges().is_empty()
	var last_group: String = ""
	for index in range(_list_page * PAGE_SIZE, mini(_entries.size(), (_list_page + 1) * PAGE_SIZE)):
		var entry: Dictionary = _entries[index]
		var key: String = String(entry.get("key", ""))
		var group: String = String(entry.get("category", key.get_slice(":", 0)))
		# Search results are grouped by model category; category pages preserve model sort order.
		if grouped and group != last_group:
			_results.add_child(UITheme.make_label(_category_name(group), 13, UITheme.GOLD))
			last_group = group
		var title: String = String(entry.get("title", key))
		var subtitle: String = _entry_subtitle(entry)
		var button: Button = _action(_results, title if subtitle.is_empty() else "%s\n%s" % [title, subtitle], Vector2(0, 48 if not subtitle.is_empty() else 35), _open_page.bind(key, true))
		button.name = "EncyclopediaEntry"
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.clip_text = true
		button.tooltip_text = title if subtitle.is_empty() else "%s · %s" % [title, subtitle]
		UITheme.apply_tab_style(button, key == _entry_key, UITheme.GOLD, 10.0, 5.0)


func _turn_list_page(step: int) -> void:
	_list_page += step
	_render_rows()


func _render_directory_tools() -> void:
	_clear_children(_directory_tools)
	var available: Dictionary = _model.get_filters(_category, _world)
	var sorts: Array[Dictionary] = _model.get_sorts(_category)
	if available.is_empty() and sorts.size() <= 1:
		_directory_tools.hide()
		return
	for filter: String in FILTER_CONTROLS:
		if not available.has(filter):
			continue
		var descriptor: Array = FILTER_CONTROLS[filter]
		_add_directory_option(String(descriptor[0]), String(descriptor[1]), available[filter] as Array,
			_filters.get(filter, ""), _on_directory_filter.bind(filter))
	if sorts.size() > 1:
		_add_directory_option("排序", "EncyclopediaSort", sorts, _sort_by, _on_directory_sort)
	_directory_tools.visible = _query.strip_edges().is_empty()


func _add_directory_option(label: String, node_name: String, options: Array, selected: Variant, callback: Callable) -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	_directory_tools.add_child(box)
	box.add_child(UITheme.make_label(label, 12, UITheme.TEXT_DIM))
	var choice: OptionButton = OptionButton.new()
	choice.name = node_name
	choice.fit_to_longest_item = false
	choice.clip_text = true
	choice.custom_minimum_size = Vector2(104, 30)
	choice.add_theme_font_size_override("font_size", 13)
	choice.item_selected.connect(func(index: int) -> void: callback.call(choice.get_item_metadata(index)))
	box.add_child(choice)
	for option: Dictionary in options:
		var id: Variant = option.get("id", "")
		_option_add(choice, str(option.get("title", id)), id, selected)


func _on_directory_filter(value: Variant, filter: String) -> void:
	if str(value).is_empty():
		_filters.erase(filter)
	else:
		_filters[filter] = value
	_list_page = 0
	_refresh_results()


func _on_directory_sort(value: Variant) -> void:
	_sort_by = String(value)
	_list_page = 0
	_refresh_results()


func _toggle_bookmark() -> void:
	if _entry_key.is_empty() or _world == null:
		return
	_world.toggle_encyclopedia_bookmark(_entry_key)
	_categories = _model.get_categories(_world)
	_render_categories()
	_refresh_bookmark()
	if _category == "bookmarks":
		_refresh_results()


func _refresh_bookmark() -> void:
	_bookmark_button.visible = not _entry_key.is_empty() and not _entry_key.begins_with("chronicle:") and _model.has_entry(_entry_key, _world)
	if _bookmark_button.visible:
		var saved: bool = _world.encyclopedia_bookmarks.has(_entry_key)
		_bookmark_button.text = "★ 已收藏" if saved else "☆ 收藏"
		_bookmark_button.tooltip_text = "移出收藏" if saved else "将当前条目加入收藏"


func _remember_entry() -> void:
	if _entry_key.is_empty():
		return
	_recent_entries.erase(_entry_key)
	_recent_entries.push_front(_entry_key)
	if _recent_entries.size() > RECENT_LIMIT:
		_recent_entries.pop_back()


func _entry_subtitle(entry: Dictionary) -> String:
	var display: String = String(entry.get("subtitle", ""))
	var title_text: String = String(entry.get("title", ""))
	for tag: String in ["faction_title", "status_zh"]:
		var extra: String = String(entry.get(tag, ""))
		if not extra.is_empty() and extra != title_text and not display.contains(extra):
			display += (" · " if not display.is_empty() else "") + extra
	return display


func _render_home() -> void:
	var page: Dictionary = _model.get_home_page(_world, _recent_entries)
	var cover: HBoxContainer = HBoxContainer.new()
	cover.add_theme_constant_override("separation", 14)
	_detail.add_child(cover)
	cover.add_child(UITheme.make_crown_emblem(Vector2(62, 62)))
	var heading: VBoxContainer = VBoxContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cover.add_child(heading)
	heading.add_child(_wrap(String(page.get("title", "穹下百科")), 27, UITheme.GOLD))
	heading.add_child(_wrap(String(page.get("subtitle", "查阅大陆上的人物、王国、据点与兵种。")), 15, UITheme.TEXT_DIM))
	_detail.add_child(HSeparator.new())
	for section: Dictionary in _rows(page.get("sections", [])):
		_render_section(section)
	var current_events: Array = _rows(page.get("events", []))
	if not current_events.is_empty():
		var highlights: VBoxContainer = _card(_detail, UITheme.GOLD)
		highlights.name = "EncyclopediaHomeEvents"
		var row: HBoxContainer = HBoxContainer.new()
		highlights.add_child(row)
		row.add_child(_wrap("最新战报", 17, UITheme.GOLD))
		_action(row, "查看编年史", Vector2(95, 30), open_entry.bind(CHRONICLE_KEY))
		for index: int in range(mini(5, current_events.size())):
			_render_event(highlights, current_events[index] as Dictionary)


func _render_article(page: Dictionary) -> void:
	_clear_children(_detail)
	_detail_scroll.set_deferred("scroll_vertical", 0)
	if page.is_empty():
		if _category.is_empty():
			_render_home()
			return
		var emblem: TextureRect = UITheme.make_crown_emblem(Vector2(56, 56))
		emblem.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_detail.add_child(emblem)
		var title: Label = _wrap(_category_name(_category), 26, UITheme.GOLD)
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_detail.add_child(title)
		var intro: Label = _wrap("从列表点开条目，也可使用上方搜索。", 16, UITheme.TEXT_MAIN)
		intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_detail.add_child(intro)
		return
	var heading: HBoxContainer = HBoxContainer.new()
	heading.add_theme_constant_override("separation", 15)
	_detail.add_child(heading)
	var portrait_id: String = String(page.get("portrait_unit_id", ""))
	if not portrait_id.is_empty():
		var sprite: String = String(_world.registry.get_unit(portrait_id).get("sprite_path", ""))
		var texture: Texture2D = ViewAssetUtils.load_texture(sprite) if not sprite.is_empty() else null
		if texture != null:
			var illustration: TextureRect = TextureRect.new()
			illustration.texture = texture
			illustration.custom_minimum_size = Vector2(114, 143)
			illustration.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			illustration.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			heading.add_child(illustration)
	var header: VBoxContainer = VBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_theme_constant_override("separation", 5)
	heading.add_child(header)
	header.add_child(_wrap(_category_name(String(page.get("category", _category))), 14, UITheme.TEXT_DIM))
	var color: Color = page.get("color", UITheme.GOLD) as Color
	header.add_child(_wrap(String(page.get("title", _entry_key)), 29, color.lerp(UITheme.TEXT_MAIN, 0.57)))
	var subtitle: String = String(page.get("subtitle", ""))
	if not subtitle.is_empty():
		header.add_child(_wrap(subtitle, 16, UITheme.TEXT_MAIN))
	_detail.add_child(HSeparator.new())
	if _entry_key == CHRONICLE_KEY:
		_render_chronicle(page)
		return
	var tree: Dictionary = page.get("troop_tree", {}) as Dictionary
	var stats: Array = _rows(page.get("stats", []))
	var tree_inserted: bool = false
	for section_v: Variant in _rows(page.get("sections", [])):
		if not section_v is Dictionary:
			continue
		var section: Dictionary = section_v as Dictionary
		if not stats.is_empty() and (section.get("kind") == "unit_stats" or section.get("title") == "战斗属性"):
			_render_stat_comparison(stats)
		else:
			_render_section(section)
		if not tree_inserted and not _rows(tree.get("nodes", [])).is_empty():
			_render_troop_tree(tree, String(page.get("category", _category)) == "kingdom")
			tree_inserted = true
	_render_related_events(_rows(page.get("events", [])))


func _render_chronicle(page: Dictionary) -> void:
	var toolbar: VBoxContainer = _card(_detail, UITheme.GOLD)
	toolbar.name = "EncyclopediaChronicleFilters"
	var filter_data: Dictionary = page.get("filters", {}) as Dictionary
	var filter_row: HBoxContainer = HBoxContainer.new()
	filter_row.add_theme_constant_override("separation", 8)
	toolbar.add_child(filter_row)
	var year_list: Array = _rows(filter_data.get("years", []))
	if _chronicle_year >= 0 and not year_list.has(_chronicle_year):
		_chronicle_year = -1
	filter_row.add_child(UITheme.make_label("年份", 14, UITheme.TEXT_DIM))
	var years: OptionButton = _chronicle_option(
		filter_row, "EncyclopediaChronicleYear", "全部年份", -1, _chronicle_year, _on_chronicle_year
	)
	for year: Variant in year_list:
		var number: int = int(year)
		_option_add(years, "帝历 %d 年" % number, number, _chronicle_year)
	filter_row.add_child(UITheme.make_label("王国", 14, UITheme.TEXT_DIM))
	var kingdoms: OptionButton = _chronicle_option(
		filter_row, "EncyclopediaChronicleKingdom", "全部王国", "", _chronicle_kingdom, _on_chronicle_kingdom
	)
	kingdoms.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for kingdom: Dictionary in _rows(filter_data.get("kingdoms", [])):
		var id: String = String(kingdom.get("id", ""))
		if not id.is_empty():
			_option_add(kingdoms, String(kingdom.get("title", id)), id, _chronicle_kingdom)

	var events: Array = _rows(page.get("events", []))
	var total_pages: int = maxi(1, ceili(float(events.size()) / float(CHRONICLE_PAGE_SIZE)))
	_chronicle_page = clampi(_chronicle_page, 0, total_pages - 1)
	var nav: HBoxContainer = HBoxContainer.new()
	nav.add_theme_constant_override("separation", 6)
	toolbar.add_child(nav)
	var info: Label = _wrap("共 %d 条记载" % events.size(), 14, UITheme.TEXT_MAIN)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav.add_child(info)
	if total_pages > 1:
		var previous: Button = _action(nav, "上一页", Vector2(61, 28), _turn_chronicle_page.bind(-1))
		previous.name = "EncyclopediaChroniclePrevious"
		previous.disabled = _chronicle_page == 0
		nav.add_child(UITheme.make_label("%d / %d" % [_chronicle_page + 1, total_pages], 14, UITheme.TEXT_DIM))
		var next: Button = _action(nav, "下一页", Vector2(61, 28), _turn_chronicle_page.bind(1))
		next.name = "EncyclopediaChronicleNext"
		next.disabled = _chronicle_page + 1 >= total_pages
	if events.is_empty():
		_detail.add_child(_wrap("本战役尚无记载。" if _chronicle_year < 0 and _chronicle_kingdom.is_empty() else "没有符合筛选条件的记载。", 15, UITheme.TEXT_DIM))
		return
	var first: int = _chronicle_page * CHRONICLE_PAGE_SIZE
	for index: int in range(first, mini(events.size(), first + CHRONICLE_PAGE_SIZE)):
		_render_event(_detail, events[index] as Dictionary)


func _render_related_events(events: Array) -> void:
	if events.is_empty():
		return
	var card: VBoxContainer = _card(_detail, UITheme.GOLD)
	card.name = "EncyclopediaRelatedEvents"
	var row: HBoxContainer = HBoxContainer.new()
	card.add_child(row)
	row.add_child(_wrap("相关事件", 17, UITheme.GOLD))
	var chronicle: Button = _action(row, "查看编年史", Vector2(95, 30), open_entry.bind(CHRONICLE_KEY))
	chronicle.set_meta("anchor_id", "encyclopedia.related_chronicle")
	for index: int in range(mini(10, events.size())):
		_render_event(card, events[index] as Dictionary)


func _render_event(parent: VBoxContainer, event: Dictionary) -> void:
	var card: VBoxContainer = _card(parent, UITheme.BORDER_MUTED, 10, 6, UITheme.GOLD.darkened(0.18))
	card.name = "EncyclopediaChronicleEvent"
	card.add_theme_constant_override("separation", 4)
	card.add_child(_wrap(String(event.get("date", "")), 13, UITheme.GOLD))
	card.add_child(_wrap(String(event.get("text", "")), 15, UITheme.TEXT_MAIN))
	var refs: Array = _rows(event.get("refs", []))
	if refs.is_empty():
		return
	var links: Array[Dictionary] = [{"text": "相关条目　"}]
	for ref: Dictionary in refs:
		var key: String = String(ref.get("link", ""))
		if key.is_empty():
			continue
		if links.size() > 1:
			links.append({"text": "　·　"})
		links.append({"link": key, "text": String(ref.get("text", key))})
	if links.size() > 1:
		_make_rich(card, links)


func _turn_chronicle_page(delta: int) -> void:
	_chronicle_page = maxi(0, _chronicle_page + delta)
	_refresh_chronicle()


func _on_chronicle_year(value: Variant) -> void:
	_chronicle_year = int(value)
	_chronicle_page = 0
	_refresh_chronicle()


func _on_chronicle_kingdom(value: Variant) -> void:
	_chronicle_kingdom = String(value)
	_chronicle_page = 0
	_refresh_chronicle()


func _refresh_chronicle() -> void:
	if _entry_key == CHRONICLE_KEY:
		_render_article(_get_page(CHRONICLE_KEY))


static func _chronicle_option(
	parent: HBoxContainer, option_name: String, all_text: String, all_value: Variant, selected: Variant, callback: Callable
) -> OptionButton:
	var button: OptionButton = OptionButton.new()
	button.name = option_name
	button.custom_minimum_size = Vector2(135, 34)
	button.add_theme_font_size_override("font_size", 14)
	button.item_selected.connect(func(index: int) -> void: callback.call(button.get_item_metadata(index)))
	parent.add_child(button)
	_option_add(button, all_text, all_value, selected)
	return button


static func _option_add(option: OptionButton, label: String, value: Variant, selected: Variant) -> void:
	var index: int = option.item_count
	option.add_item(label)
	option.set_item_metadata(index, value)
	if str(value) == str(selected):
		option.select(index)


func _render_troop_tree(tree: Dictionary, full_kingdom: bool) -> void:
	var card: VBoxContainer = _card(_detail, UITheme.GOLD)
	var row: HBoxContainer = HBoxContainer.new()
	card.add_child(row)
	row.add_child(_wrap("完整兵种树" if full_kingdom else "兵种谱系", 17, UITheme.GOLD))
	var board: ScrollContainer = ScrollContainer.new()
	board.name = "EncyclopediaTroopTreeScroll"
	board.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	board.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	board.follow_focus = true
	var graph: CampaignEncyclopediaTroopTree = CampaignEncyclopediaTroopTree.new()
	graph.name = "EncyclopediaTroopTree"
	graph.setup(tree)
	graph.entry_selected.connect(open_entry)
	# The detail column handles vertical scrolling. A wide tree scrolls independently left/right.
	board.custom_minimum_size.y = graph.custom_minimum_size.y + 12.0
	board.add_child(graph)
	card.add_child(board)
	if full_kingdom:
		board.hide()
		var toggle: Button = UITheme.make_button("展开兵种树", Vector2(94, 29), 13)
		toggle.name = "EncyclopediaTroopTreeToggle"
		toggle.pressed.connect(func() -> void:
			board.visible = not board.visible
			toggle.text = "收起兵种树" if board.visible else "展开兵种树"
		)
		row.add_child(toggle)


func _render_stat_comparison(stats: Array) -> void:
	var card: VBoxContainer = _card(_detail, UITheme.GOLD)
	card.name = "EncyclopediaStatComparison"
	card.add_child(_wrap("战斗属性", 17, UITheme.GOLD))
	card.add_child(_wrap("金色高于同阶均值，灰色低于均值，短线标记均值。", 13, UITheme.TEXT_DIM))
	for stat: Dictionary in stats:
		var label: String = String(stat.get("label", ""))
		var value: float = float(stat.get("value", 0.0))
		var average: float = float(stat.get("average", 0.0))
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		var name_label: Label = UITheme.make_label(label, 14, UITheme.TEXT_MAIN)
		name_label.custom_minimum_size.x = 62.0
		row.add_child(name_label)

		var fill: Color = UITheme.GOLD if value > average else Color(0.54, 0.54, 0.55)
		if is_equal_approx(value, average):
			fill = Color(0.64, 0.56, 0.46)
		var bar: ProgressBar = ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = maxf(0.001, maxf(value, average * 2.0))
		bar.value = value
		bar.custom_minimum_size = Vector2(35, 8)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background", UITheme.make_bar_bg())
		bar.add_theme_stylebox_override("fill", UITheme.make_bar_fill(fill))
		bar.tooltip_text = "%s · 同阶均值 %s" % [label, String(stat.get("average_text", _stat_number(average)))]
		row.add_child(bar)
		var mark: ColorRect = ColorRect.new()
		mark.color = Color(0.95, 0.85, 0.70, 0.85)
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fraction: float = clampf(average / bar.max_value, 0.0, 1.0)
		mark.anchor_left = fraction
		mark.anchor_right = fraction
		mark.anchor_bottom = 1.0
		mark.offset_left = -1.0
		mark.offset_right = 1.0
		bar.add_child(mark)

		var readable: Label = UITheme.make_label(String(stat.get("text", _stat_number(value))), 14, fill.lightened(0.21))
		readable.custom_minimum_size.x = 55.0
		readable.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(readable)


static func _stat_number(value: float) -> String:
	return "%.2f" % value if not is_equal_approx(value, floorf(value)) else str(int(value))


func _render_section(section: Dictionary) -> void:
	var card: VBoxContainer = _card(_detail)
	card.add_theme_constant_override("separation", 8)
	var title: String = String(section.get("title", ""))
	if not title.is_empty():
		card.add_child(_wrap(title, 17, UITheme.GOLD))
	for field_v: Variant in _rows(section.get("fields", [])):
		if not field_v is Dictionary:
			continue
		var field: Dictionary = field_v as Dictionary
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 11)
		card.add_child(row)
		var key: String = String(field.get("label", ""))
		if not key.is_empty():
			var name: Label = _wrap(key, 14, UITheme.TEXT_DIM)
			name.custom_minimum_size.x = 96
			name.size_flags_horizontal = Control.SIZE_FILL
			row.add_child(name)
		_make_rich(row, [field])
	for paragraph_v: Variant in _rows(section.get("paragraphs", [])):
		if paragraph_v is Array:
			_make_rich(card, paragraph_v as Array)


func _make_rich(parent: Container, parts: Array) -> void:
	var rich: RichTextLabel = RichTextLabel.new()
	rich.fit_content = true
	rich.scroll_active = false
	rich.selection_enabled = false
	rich.mouse_filter = Control.MOUSE_FILTER_PASS
	rich.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rich.add_theme_color_override("default_color", UITheme.TEXT_MAIN)
	rich.add_theme_font_size_override("normal_font_size", 16)
	rich.add_theme_constant_override("line_separation", 4)
	rich.meta_clicked.connect(_on_link)
	parent.add_child(rich)
	for part_v: Variant in parts:
		if not part_v is Dictionary:
			continue
		var part: Dictionary = part_v as Dictionary
		var key: String = String(part.get("link", ""))
		var text: String = String(part.get("text", ""))
		if key.is_empty():
			rich.add_text(text)
			continue
		rich.push_color(LINK_COLOR)
		rich.push_meta(key)
		rich.add_text(text)
		rich.pop()
		rich.pop()


func _on_link(target: Variant) -> void:
	open_entry(String(target))


func _category_name(id: String) -> String:
	if id.is_empty():
		return "全部条目"
	for category in _categories:
		if String(category.get("id", "")) == id:
			return String(category.get("name_zh", id))
	return id


static func _rows(payload: Variant) -> Array:
	return payload as Array if payload is Array else []


static func _panel(parent: Container, border: Color = UITheme.BORDER_MUTED, pad_x: float = 10, pad_y: float = 8) -> VBoxContainer:
	var style: PanelContainer = PanelContainer.new()
	style.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, border, 2, 4, pad_x, pad_y))
	parent.add_child(style)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	style.add_child(box)
	return box


static func _card(
	parent: Container,
	border: Color = UITheme.BORDER_MUTED,
	pad_x: float = 12.0,
	pad_y: float = 9.0,
	accent_bar: Color = Color(0.0, 0.0, 0.0, 0.0)
) -> VBoxContainer:
	var style: PanelContainer = PanelContainer.new()
	style.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, border, 1, pad_x, pad_y, accent_bar, 3.5))
	parent.add_child(style)
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	style.add_child(box)
	return box


static func _action(parent: Container, caption: String, extent: Vector2, action: Callable) -> Button:
	var button: Button = UITheme.make_button(caption, extent, 14)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


static func _scroll(parent: VBoxContainer) -> ScrollContainer:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	return scroll


static func _scroll_contents(scroll: ScrollContainer, gap: int) -> VBoxContainer:
	var content: VBoxContainer = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", gap)
	scroll.add_child(content)
	return content


static func _wrap(text: String, size: int, color: Color) -> Label:
	var label: Label = UITheme.make_label(text, size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func _clear_children(parent: Container) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
