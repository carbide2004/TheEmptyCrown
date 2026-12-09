class_name CampaignPartyModal
extends Control
## Bannerlord-style Party Management, Branching Troop Upgrade Tree, Prisoner Roster,
## and Unified 3-Category Strategic Inventory (Food / Trade Goods / Mounts & Pack Animals) modal.

signal closed()
signal party_changed()
signal open_character_requested(hero_id: String)
signal encyclopedia_requested(entry_key: String)
signal screen_switch_requested(tab_id: String)
signal anchor_registered(anchor_id: String, ctrl: Control)

var _campaign: CampaignWorld = null
var _first_enabled_upgrade_btn: Button = null
var _first_any_upgrade_btn: Button = null
var _unit_textures: Dictionary = {}
var _inv_filter_cat: String = "all" # "all" | "food" | "trade" | "mount"
var _right_tab: String = "inventory" # "inventory" | "prisoners"
var _troop_sort_mode: String = "" # "" | "tier" | "role"
var _troop_sort_desc: bool = true
var _dismiss_armed_hero_id: String = ""

var _modal_panel: PanelContainer
var _top_nav: CampaignTopNav
var _banner_crest: ColorRect
var _lbl_warband_name: Label
var _lbl_banner_color: Label
var _color_buttons: Dictionary = {}
var _stat_labels: Dictionary = {} # key -> Label
var _lbl_feedback: Label
var _hero_scroll: ScrollContainer
var _troop_scroll: ScrollContainer
var _sup_scroll: ScrollContainer
var _pris_scroll: ScrollContainer
var _heroes_vbox: VBoxContainer
var _troops_vbox: VBoxContainer
var _btn_tab_inv: Button
var _btn_tab_pris: Button
var _btn_sort_tier: Button
var _btn_sort_role: Button
var _inv_pane: VBoxContainer
var _pris_pane: VBoxContainer
var _inv_tabs_hbox: HBoxContainer
var _supplies_vbox: VBoxContainer
var _prisoners_vbox: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_modal(campaign: CampaignWorld, unit_textures: Dictionary) -> void:
	_campaign = campaign
	_unit_textures = unit_textures
	_dismiss_armed_hero_id = ""
	_set_feedback("")
	if _modal_panel != null and is_inside_tree():
		var vp: Vector2 = get_viewport().get_visible_rect().size
		_modal_panel.custom_minimum_size = CampaignTopNav.compute_shell_size(vp)
	if _top_nav != null:
		_top_nav.set_active_tab(CampaignTopNav.TAB_PARTY)
	_refresh()
	visible = true


func close_modal() -> void:
	visible = false
	closed.emit()


func set_nav_badges(party_badge: bool, char_badge: bool) -> void:
	if _top_nav == null:
		return
	_top_nav.set_badge(CampaignTopNav.TAB_PARTY, party_badge, Color(0.36, 0.88, 0.50, 1.0))
	_top_nav.set_badge(CampaignTopNav.TAB_CHARACTER, char_badge, UITheme.GOLD.lightened(0.18))


func _set_feedback(text: String) -> void:
	if _lbl_feedback == null:
		return
	_lbl_feedback.text = text
	_lbl_feedback.visible = not text.is_empty()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.035, 0.028, 0.022, 0.78)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	_modal_panel = modal
	modal.custom_minimum_size = Vector2(1380.0, 800.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 4, 0.0, 0.0))
	center.add_child(modal)

	var shell_vb: VBoxContainer = VBoxContainer.new()
	shell_vb.add_theme_constant_override("separation", 0)
	modal.add_child(shell_vb)

	# Unified Bannerlord Top Navigation Ribbon
	_top_nav = CampaignTopNav.new()
	_top_nav.set_active_tab(CampaignTopNav.TAB_PARTY)
	_top_nav.tab_selected.connect(func(tid: String) -> void: screen_switch_requested.emit(tid))
	_top_nav.close_requested.connect(close_modal)
	shell_vb.add_child(_top_nav)

	var body_pad: MarginContainer = MarginContainer.new()
	body_pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_pad.add_theme_constant_override("margin_left", 16)
	body_pad.add_theme_constant_override("margin_right", 16)
	body_pad.add_theme_constant_override("margin_top", 10)
	body_pad.add_theme_constant_override("margin_bottom", 12)
	shell_vb.add_child(body_pad)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 9)
	body_pad.add_child(main_vb)

	# Sleek Bannerlord Warband Identity Bar (Crest + Stat Capsules + Compact 10-Swatch Heraldry Pill)
	_build_identity_bar(main_vb)

	# Compact toast feedback line (hidden when empty)
	_lbl_feedback = UITheme.make_label("", 12, Color(0.98, 0.84, 0.38))
	_lbl_feedback.visible = false
	main_vb.add_child(_lbl_feedback)

	# Two columns: Left (Heroes + Troops/Upgrades), Right (2-Tab Strategic Inventory / Prisoners & Bounty)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	main_vb.add_child(cols)

	# Left column
	var left_vb: VBoxContainer = VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_stretch_ratio = 1.55
	left_vb.add_theme_constant_override("separation", 7)
	cols.add_child(left_vb)

	var hero_hdr: HBoxContainer = HBoxContainer.new()
	hero_hdr.add_theme_constant_override("separation", 8)
	left_vb.add_child(hero_hdr)
	var lbl_h_title: Label = UITheme.make_label("将领与同伴", 14, UITheme.GOLD)
	lbl_h_title.tooltip_text = "主角与同伴不占兵力上限，点「技能树」可加点或任命职务"
	hero_hdr.add_child(lbl_h_title)
	var lbl_h_hint: Label = UITheme.make_label("不占编制 · 点「技能树」加点或任命职务", 11, UITheme.TEXT_DIM)
	lbl_h_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_hdr.add_child(lbl_h_hint)

	_hero_scroll = ScrollContainer.new()
	_hero_scroll.custom_minimum_size = Vector2(0.0, 128.0)
	_hero_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vb.add_child(_hero_scroll)
	_heroes_vbox = VBoxContainer.new()
	_heroes_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heroes_vbox.add_theme_constant_override("separation", 5)
	_hero_scroll.add_child(_heroes_vbox)

	var troop_hdr: HBoxContainer = HBoxContainer.new()
	troop_hdr.add_theme_constant_override("separation", 6)
	left_vb.add_child(troop_hdr)
	var lbl_t_title: Label = UITheme.make_label("常规部曲与分支进阶", 14, UITheme.GOLD)
	lbl_t_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_t_title.tooltip_text = "进阶快捷键：左键 +1 · Shift +5 · Ctrl 全升"
	troop_hdr.add_child(lbl_t_title)

	_btn_sort_tier = UITheme.make_button("按等级", Vector2(72.0, 24.0), 11)
	_btn_sort_tier.tooltip_text = "按兵种阶位排序（再次点击切换高阶在前 / 低阶在前）"
	_btn_sort_tier.pressed.connect(func() -> void:
		_apply_troop_sort("tier")
	)
	troop_hdr.add_child(_btn_sort_tier)

	_btn_sort_role = UITheme.make_button("按种类", Vector2(72.0, 24.0), 11)
	_btn_sort_role.tooltip_text = "按兵种定位排序（盾步 / 长枪 / 突击 / 远程 / 重骑 / 弓骑，再次点击反转）"
	_btn_sort_role.pressed.connect(func() -> void:
		_apply_troop_sort("role")
	)
	troop_hdr.add_child(_btn_sort_role)

	troop_hdr.add_child(UITheme.make_label("Shift+5 · Ctrl全升", 11, UITheme.TEXT_DIM))

	var troop_scroll: ScrollContainer = ScrollContainer.new()
	troop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	troop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_vb.add_child(troop_scroll)
	_troop_scroll = troop_scroll
	_troops_vbox = VBoxContainer.new()
	_troops_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_troops_vbox.add_theme_constant_override("separation", 6)
	troop_scroll.add_child(_troops_vbox)

	cols.add_child(VSeparator.new())

	# Right column: Clean 2-tab switcher giving FULL height to either Inventory or Prisoners & Bounty
	var right_vb: VBoxContainer = VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vb.size_flags_stretch_ratio = 1.15
	right_vb.add_theme_constant_override("separation", 8)
	cols.add_child(right_vb)

	var tab_bar: HBoxContainer = HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 6)
	right_vb.add_child(tab_bar)

	_btn_tab_inv = UITheme.make_icon_button("food", "战略行囊", Vector2(124.0, 32.0), 13, 14.0, UITheme.GOLD)
	_btn_tab_inv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_tab_inv.pressed.connect(func() -> void:
		_right_tab = "inventory"
		_refresh_right_tab_state()
	)
	tab_bar.add_child(_btn_tab_inv)

	_btn_tab_pris = UITheme.make_icon_button("troops", "押解俘虏与悬赏", Vector2(146.0, 32.0), 13, 14.0, UITheme.GOLD)
	_btn_tab_pris.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_tab_pris.pressed.connect(func() -> void:
		_right_tab = "prisoners"
		_refresh_right_tab_state()
	)
	tab_bar.add_child(_btn_tab_pris)

	# Tab 1 Pane: Strategic Inventory
	_inv_pane = VBoxContainer.new()
	_inv_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_inv_pane.add_theme_constant_override("separation", 7)
	right_vb.add_child(_inv_pane)

	_inv_tabs_hbox = HBoxContainer.new()
	_inv_tabs_hbox.add_theme_constant_override("separation", 6)
	_inv_pane.add_child(_inv_tabs_hbox)

	var sup_scroll: ScrollContainer = ScrollContainer.new()
	sup_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sup_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_inv_pane.add_child(sup_scroll)
	_sup_scroll = sup_scroll
	_supplies_vbox = VBoxContainer.new()
	_supplies_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_supplies_vbox.add_theme_constant_override("separation", 5)
	sup_scroll.add_child(_supplies_vbox)

	# Tab 2 Pane: Prisoners & Bounty
	_pris_pane = VBoxContainer.new()
	_pris_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pris_pane.add_theme_constant_override("separation", 6)
	_pris_pane.visible = false
	right_vb.add_child(_pris_pane)

	var pris_scroll: ScrollContainer = ScrollContainer.new()
	pris_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pris_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pris_pane.add_child(pris_scroll)
	_pris_scroll = pris_scroll
	_prisoners_vbox = VBoxContainer.new()
	_prisoners_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prisoners_vbox.add_theme_constant_override("separation", 6)
	pris_scroll.add_child(_prisoners_vbox)


func _build_identity_bar(parent: VBoxContainer) -> void:
	var bar: PanelContainer = PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.make_card_style(Color(0.130, 0.108, 0.086, 0.94), UITheme.BORDER_MUTED, 2, 12.0, 7.0, UITheme.GOLD, 4.0))
	parent.add_child(bar)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	bar.add_child(hb)

	# Left: Heraldic Banner Crest + Warband Name
	var crest_frame: PanelContainer = PanelContainer.new()
	crest_frame.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.08, 0.068, 0.056, 0.96), UITheme.GOLD, 2, 2, 2.0, 2.0))
	hb.add_child(crest_frame)
	_banner_crest = ColorRect.new()
	_banner_crest.custom_minimum_size = Vector2(20.0, 24.0)
	_banner_crest.color = UITheme.GOLD
	crest_frame.add_child(_banner_crest)

	var name_vb: VBoxContainer = VBoxContainer.new()
	name_vb.add_theme_constant_override("separation", 0)
	hb.add_child(name_vb)
	_lbl_warband_name = UITheme.make_label("", 15, UITheme.GOLD)
	name_vb.add_child(_lbl_warband_name)
	_lbl_banner_color = UITheme.make_label("", 10, UITheme.TEXT_DIM)
	name_vb.add_child(_lbl_banner_color)

	hb.add_child(VSeparator.new())

	# Center: Compact Icon Stat Capsules
	var stats_hb: HBoxContainer = HBoxContainer.new()
	stats_hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_hb.add_theme_constant_override("separation", 6)
	hb.add_child(stats_hb)

	var capsule_specs: Array[Array] = [
		["gold", "gold", Color(0.95, 0.78, 0.34)],
		["troops", "troops", UITheme.TEXT_MAIN],
		["weight", "weight", UITheme.TEXT_MAIN],
		["morale", "morale", Color(0.76, 0.88, 0.62)],
		["renown", "crown", UITheme.GOLD],
		["wage", "save", UITheme.TEXT_DIM],
		["speed", "fast", Color(0.76, 0.86, 0.94)],
	]
	_stat_labels.clear()
	for spec: Array in capsule_specs:
		var sid: String = String(spec[0])
		var icon_id: String = String(spec[1])
		var tint: Color = spec[2] as Color
		var cap: PanelContainer = PanelContainer.new()
		cap.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.095, 0.080, 0.065, 0.92), UITheme.BORDER_MUTED, 7.0, 3.0))
		stats_hb.add_child(cap)
		var chb: HBoxContainer = UITheme.make_stat_chip(icon_id, "—", tint, UITheme.TEXT_MAIN, 12, 13.0)
		cap.add_child(chb)
		_stat_labels[sid] = chb.get_meta("chip_label") as Label

	# Right: Sleek 10-Swatch Heraldry Gem Pill (always visible & 1-click accessible for test_player_colors)
	var swatch_pill: PanelContainer = PanelContainer.new()
	swatch_pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.08, 0.068, 0.055, 0.90), Color(0.42, 0.34, 0.23, 0.72), 7.0, 4.0))
	hb.add_child(swatch_pill)

	var sw_hb: HBoxContainer = HBoxContainer.new()
	sw_hb.add_theme_constant_override("separation", 4)
	swatch_pill.add_child(sw_hb)
	var sw_lbl: Label = UITheme.make_label("旗色", 11, UITheme.TEXT_DIM)
	sw_hb.add_child(sw_lbl)

	_color_buttons.clear()
	for entry: Dictionary in BattleSetup.HERALDRY_PALETTE:
		var hex_str: String = String(entry["hex"])
		var name_zh: String = String(entry["name_zh"])
		var sw_btn: Button = UITheme.make_button("", Vector2(22.0, 20.0), 10)
		sw_btn.name = "PartyColorSwatch_" + hex_str.substr(1)
		sw_btn.tooltip_text = "切换战团旗帜色：%s (%s)" % [name_zh, hex_str]
		var hex_cap: String = hex_str
		sw_btn.pressed.connect(func() -> void: _on_select_banner_color(hex_cap))
		sw_hb.add_child(sw_btn)
		_color_buttons[hex_str] = sw_btn


func _style_right_tab(btn: Button, active: bool) -> void:
	UITheme.apply_tab_style(btn, active, UITheme.GOLD, 10.0, 5.0)


func _refresh_right_tab_state() -> void:
	var is_inv: bool = (_right_tab == "inventory")
	if _inv_pane != null:
		_inv_pane.visible = is_inv
	if _pris_pane != null:
		_pris_pane.visible = not is_inv
	_style_right_tab(_btn_tab_inv, is_inv)
	_style_right_tab(_btn_tab_pris, not is_inv)


func _set_capsule(key: String, text: String, tip: String, col: Color = UITheme.TEXT_MAIN) -> void:
	if not _stat_labels.has(key):
		return
	var lbl: Label = _stat_labels[key] as Label
	lbl.text = text
	lbl.add_theme_color_override("font_color", col)
	var parent_cap: Control = lbl.get_parent().get_parent() as Control
	if parent_cap != null:
		parent_cap.tooltip_text = tip


func _refresh() -> void:
	if _campaign == null or _campaign.player == null:
		return
	var p: CampaignParty = _campaign.player
	var reg: DataRegistry = _campaign.registry
	var rules: Dictionary = _campaign.rules
	var mods: Dictionary = _campaign.get_player_modifiers()
	var cat: ItemCatalog = _campaign.item_catalog
	var used_w: float = p.get_inventory_weight(cat)
	var max_w: float = p.get_carry_capacity(cat, mods)
	var over_w: bool = used_w > max_w + 0.01
	var spd_info: Dictionary = CampaignHUD.build_speed_tooltip_info(_campaign, p, mods)
	var spd: float = float(spd_info.get("total", 5.0))
	var spd_tip: String = String(spd_info.get("tooltip", "当前大地图行军速度：%.1f" % spd))
	var total_t: int = p.get_total_troops()
	var lim_t: int = p.get_party_limit(rules, mods)
	var wnd_t: int = p.get_wounded_troops()
	var wage: int = p.get_weekly_wage(reg, rules, mods)

	_lbl_warband_name.text = p.name_zh
	_set_capsule("gold", "%d" % p.gold, "第纳尔（金币）：%d" % p.gold, Color(0.98, 0.86, 0.48))
	var over_cap: bool = total_t > lim_t
	_set_capsule(
		"troops",
		"%d/%d%s%s" % [total_t, lim_t, (" (伤%d)" % wnd_t) if wnd_t > 0 else "", " ⚠超编" if over_cap else ""],
		"战团兵力：%d / %d（伤兵 %d）%s" % [total_t, lim_t, wnd_t, "\n⚠ 已超编，每日扣士气并出现逃兵。" if over_cap else ""],
		Color(0.98, 0.44, 0.36) if over_cap else (Color(0.98, 0.78, 0.42) if wnd_t > 0 else UITheme.TEXT_MAIN)
	)
	_set_capsule(
		"weight",
		"%.0f/%.0f" % [used_w, max_w],
		"行囊负重：%.0f / %.0f%s" % [used_w, max_w, "\n⚠ 已超重，拖慢行军速度。" if over_w else ""],
		Color(0.98, 0.46, 0.38) if over_w else UITheme.TEXT_MAIN
	)
	_set_capsule(
		"morale",
		"%.0f" % p.morale,
		"战团士气：%.0f" % p.morale,
		Color(0.98, 0.46, 0.38) if p.morale < 30.0 else (Color(0.98, 0.74, 0.36) if p.morale < 50.0 else UITheme.TEXT_MAIN)
	)
	_set_capsule("renown", "%d" % p.renown, "战团声望：%d" % p.renown, UITheme.GOLD)
	_set_capsule("wage", "周薪%d" % wage, "战团常规周薪：%d 第纳尔" % wage, Color(0.98, 0.46, 0.38) if wage > p.gold else UITheme.TEXT_DIM)
	_set_capsule("speed", "%.1f" % spd, spd_tip, UITheme.TEXT_MAIN)

	_refresh_banner_color_row()

	var pris_cnt: int = p.get_total_prisoners()
	var bounty_done: bool = (not _campaign.active_bounty.is_empty()) and int(_campaign.active_bounty.get("progress", 0)) >= int(_campaign.active_bounty.get("required", 1))
	var pris_tab_txt: String = "俘虏与悬赏"
	if pris_cnt > 0:
		pris_tab_txt += " (%d)" % pris_cnt
	if bounty_done:
		pris_tab_txt += " ★"
	UITheme.set_icon_button_state(_btn_tab_pris, pris_tab_txt, "troops")
	_refresh_right_tab_state()

	var saved_hero_v: int = _hero_scroll.scroll_vertical if _hero_scroll != null else 0
	var saved_troop_v: int = _troop_scroll.scroll_vertical if _troop_scroll != null else 0
	var saved_sup_v: int = _sup_scroll.scroll_vertical if _sup_scroll != null else 0
	var saved_pris_v: int = _pris_scroll.scroll_vertical if _pris_scroll != null else 0

	for ch in _heroes_vbox.get_children():
		_heroes_vbox.remove_child(ch)
		ch.queue_free()
	for ch in _troops_vbox.get_children():
		_troops_vbox.remove_child(ch)
		ch.queue_free()
	for ch in _inv_tabs_hbox.get_children():
		_inv_tabs_hbox.remove_child(ch)
		ch.queue_free()
	for ch in _supplies_vbox.get_children():
		_supplies_vbox.remove_child(ch)
		ch.queue_free()
	for ch in _prisoners_vbox.get_children():
		_prisoners_vbox.remove_child(ch)
		ch.queue_free()

	# Hero rows (adaptive scroll height so early-game single-hero warbands have extra room for troops)
	var living_heroes: Array[CampaignHero] = p.get_living_heroes()
	if _hero_scroll != null:
		_hero_scroll.custom_minimum_size = Vector2(0.0, clampf(float(maxi(1, living_heroes.size())) * 62.0 + 12.0, 74.0, 162.0))
	if living_heroes.is_empty():
		_heroes_vbox.add_child(UITheme.make_label("暂无英雄在队。", 13, UITheme.TEXT_DIM))
	else:
		for h in living_heroes:
			_add_hero_row(h)

	# Troop rows
	_first_enabled_upgrade_btn = null
	_first_any_upgrade_btn = null
	if p.troops.is_empty():
		_troops_vbox.add_child(UITheme.make_label("战团暂无士兵，可前往附近村庄招募。", 14, UITheme.TEXT_DIM))
	else:
		for st in p.troops:
			_add_troop_row(st, mods)
	var up_anchor: Control = _first_enabled_upgrade_btn if _first_enabled_upgrade_btn != null else _first_any_upgrade_btn
	anchor_registered.emit("party.upgrade_button", up_anchor)

	# Inventory Category Filter Pills
	var tab_specs: Array[Array] = [
		["all", "全部"],
		["food", "军粮"],
		["trade", "特产"],
		["mount", "坐骑"],
	]
	for ts in tab_specs:
		var tid: String = String(ts[0])
		var active: bool = (_inv_filter_cat == tid)
		var btn_t: Button = UITheme.make_button(String(ts[1]), Vector2(68.0, 26.0), 12)
		UITheme.apply_tab_style(btn_t, active, UITheme.GOLD, 10.0, 3.0)
		btn_t.pressed.connect(func() -> void:
			_inv_filter_cat = tid
			_refresh()
		)
		_inv_tabs_hbox.add_child(btn_t)

	_populate_inventory_panel(p, reg, rules, cat, mods)
	_populate_prisoners_and_bounty(p, reg, rules, mods)

	var can_up: bool = p.has_any_upgradable_troops(reg, rules, mods)
	var has_h_pts: bool = p.has_any_hero_progression_pending(_campaign.skill_data)
	set_nav_badges(can_up, has_h_pts)
	_refresh_sort_buttons()

	if _hero_scroll != null:
		_hero_scroll.set_deferred("scroll_vertical", saved_hero_v)
	if _troop_scroll != null:
		_troop_scroll.set_deferred("scroll_vertical", saved_troop_v)
	if _sup_scroll != null:
		_sup_scroll.set_deferred("scroll_vertical", saved_sup_v)
	if _pris_scroll != null:
		_pris_scroll.set_deferred("scroll_vertical", saved_pris_v)


func _apply_troop_sort(mode: String) -> void:
	if _campaign == null or _campaign.player == null:
		return
	if _troop_sort_mode == mode:
		_troop_sort_desc = not _troop_sort_desc
	else:
		_troop_sort_mode = mode
		_troop_sort_desc = true
	_campaign.player.sort_troops(_campaign.registry, _troop_sort_mode, _troop_sort_desc)
	var dir_s: String = ("高阶优先" if _troop_sort_desc else "低阶优先") if mode == "tier" else ("步→远→骑" if _troop_sort_desc else "骑→远→步")
	_set_feedback("已按%s整理部队（%s）。" % ["等级" if mode == "tier" else "种类", dir_s])
	party_changed.emit()
	_refresh()


func _refresh_sort_buttons() -> void:
	var has_multi: bool = _campaign != null and _campaign.player != null and _campaign.player.troops.size() > 1
	if _btn_sort_tier != null:
		_btn_sort_tier.disabled = not has_multi
		var on_t: bool = (_troop_sort_mode == "tier")
		_btn_sort_tier.text = ("按等级↓" if _troop_sort_desc else "按等级↑") if on_t else "按等级"
		UITheme.apply_tab_style(_btn_sort_tier, on_t, UITheme.GOLD, 6.0, 2.0)
	if _btn_sort_role != null:
		_btn_sort_role.disabled = not has_multi
		var on_r: bool = (_troop_sort_mode == "role")
		_btn_sort_role.text = ("按种类↓" if _troop_sort_desc else "按种类↑") if on_r else "按种类"
		UITheme.apply_tab_style(_btn_sort_role, on_r, UITheme.GOLD, 6.0, 2.0)


func _populate_inventory_panel(
	p: CampaignParty,
	reg: DataRegistry,
	rules: Dictionary,
	cat: ItemCatalog,
	mods: Dictionary
) -> void:
	# Logistics Overview Card
	var used_w: float = p.get_inventory_weight(cat)
	var max_w: float = p.get_carry_capacity(cat, mods)
	var over_w: bool = used_w > max_w + 0.01
	var days_left: float = p.get_food_days_remaining(rules, cat, mods, _campaign.waiting_in_camp)
	var varieties: int = p.get_food_variety_count(cat)
	var food_morale: float = p.get_food_morale_bonus(cat, mods)
	var mnt: Dictionary = p.get_mount_summary(reg, cat)

	var info_card: PanelContainer = PanelContainer.new()
	info_card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, Color(0.95, 0.44, 0.36) if over_w else UITheme.BORDER_MUTED, 2 if over_w else 1, 10.0, 7.0, UITheme.ACCENT_BAD if over_w else UITheme.GOLD.darkened(0.20), 3.5))
	_supplies_vbox.add_child(info_card)
	var ivb: VBoxContainer = VBoxContainer.new()
	ivb.add_theme_constant_override("separation", 3)
	info_card.add_child(ivb)

	ivb.add_child(UITheme.make_label(
		"军粮余量：约 %.1f 天  ·  %d 种军粮（士气 +%.1f）" % [days_left, varieties, food_morale],
		12, Color(0.66, 0.90, 0.62) if days_left >= 4.0 else Color(0.98, 0.48, 0.36)
	))
	ivb.add_child(UITheme.make_label(
		"战团负重：%.0f / %.0f%s" % [used_w, max_w, "  ⚠ 已超重，行军减速" if over_w else ""],
		12, Color(0.98, 0.46, 0.38) if over_w else UITheme.TEXT_MAIN
	))
	var herd_warn: String = ("  ⚠ 畜群过多(-%.2f速)" % float(mnt["herd_penalty"])) if float(mnt["herd_penalty"]) > 0.01 else ""
	ivb.add_child(UITheme.make_label(
		"牲口坐骑：骡子 %d · 马 %d（步兵代步 %d/%d +%.2f速 · 负重+%.0f）%s" % [
			int(mnt["pack_count"]), int(mnt["total_riding"]),
			int(mnt["mounted_foot_soldiers"]), int(mnt["foot_soldiers"]),
			float(mnt["foot_speed_bonus"]), float(mnt["carry_bonus"]), herd_warn,
		],
		11, Color(0.98, 0.72, 0.36) if not herd_warn.is_empty() else UITheme.TEXT_DIM
	))

	# Item Rows filtered by selected category
	var shown: int = 0
	for spec in cat.get_items_by_category(_inv_filter_cat):
		var iid: String = String(spec.get("id", ""))
		var icat: String = String(spec.get("category", "food"))
		var qty: int = p.get_item_count(iid)
		var partial: float = float(p.food_partial_rations.get(iid, 0.0)) if icat == "food" else 0.0
		if qty <= 0 and partial < 0.1:
			continue
		shown += 1

		var row: PanelContainer = PanelContainer.new()
		row.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 9.0, 5.0))
		_supplies_vbox.add_child(row)

		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		row.add_child(hb)

		var cat_tag: String = ItemCatalog.get_subkind_label_zh(String(spec.get("subkind", "")))
		var qty_txt: String = "×%d" % qty
		if icat == "food" and partial >= 0.1:
			qty_txt = "×%d (+%.0f份)" % [qty, partial]

		var left_vb: VBoxContainer = VBoxContainer.new()
		left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left_vb.add_theme_constant_override("separation", 1)
		hb.add_child(left_vb)

		left_vb.add_child(UITheme.make_label("[%s] %s  %s" % [cat_tag, String(spec.get("name_zh", iid)), qty_txt], 12, UITheme.TEXT_MAIN))
		var sub_info: String = ""
		if icat == "food":
			sub_info = "共 %.1f 份口粮 · 士气 +%.1f · 均价 %d 金 · 单重 %.0f" % [
				p.get_food_rations_for(iid, cat), float(spec.get("morale_bonus", 1.0)),
				int(spec.get("base_price", 20)), float(spec.get("weight", 8.0))
			]
		elif icat == "trade":
			sub_info = "大陆均价 %d 金 · 单重 %.1f · 至稀缺王国城镇高价售出" % [
				int(spec.get("base_price", 80)), float(spec.get("weight", 8.0))
			]
		else:
			var ride_s: String = "可代步(步兵加速)" if bool(spec.get("riding_bonus", false)) else "纯负重驮畜"
			sub_info = "负重 +%.0f/头 · %s · 均价 %d 金" % [
				float(spec.get("carry_bonus", 0.0)), ride_s, int(spec.get("base_price", 100))
			]
		left_vb.add_child(UITheme.make_label(sub_info, 11, Color(0.76, 0.72, 0.64)))

	if shown == 0:
		_supplies_vbox.add_child(UITheme.make_label("此分类下行囊为空，可在六国城镇市场采购军粮、特产与坐骑。", 12, UITheme.TEXT_DIM))


func _populate_prisoners_and_bounty(p: CampaignParty, reg: DataRegistry, rules: Dictionary, mods: Dictionary) -> void:
	var pris_card: PanelContainer = PanelContainer.new()
	pris_card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 10.0, 8.0))
	_prisoners_vbox.add_child(pris_card)
	var pvb: VBoxContainer = VBoxContainer.new()
	pvb.add_theme_constant_override("separation", 5)
	pris_card.add_child(pvb)

	if p.prisoners.is_empty():
		pvb.add_child(UITheme.make_label("押解俘虏：0 / %d" % p.get_prisoner_limit(rules, mods), 13, UITheme.GOLD))
		pvb.add_child(UITheme.make_label("暂无俘虏（战胜敌军或盗匪后有概率俘获，可招降或至城镇赎卖）。", 12, UITheme.TEXT_DIM))
	else:
		var total_val: int = p.get_total_prisoner_ransom(reg, rules, mods)
		pvb.add_child(UITheme.make_label("押解俘虏：%d / %d（总赎金估价 +%d 金）" % [
			p.get_total_prisoners(), p.get_prisoner_limit(rules, mods), total_val
		], 13, UITheme.GOLD))
		if total_val > 0:
			var pris_micro: String = _campaign.hints.get_micro_hint("prisoners_ransom", {"value": str(total_val)})
			if not pris_micro.is_empty():
				var pm_lbl: Label = UITheme.make_label(pris_micro, 11, UITheme.TEXT_DIM)
				pm_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				pvb.add_child(pm_lbl)
		for pr in p.prisoners:
			var uid: String = String(pr.get("unit_id", ""))
			var cnt: int = int(pr.get("count", 0))
			var udef: Dictionary = reg.get_unit(uid)
			var pr_row: PanelContainer = PanelContainer.new()
			pr_row.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 8.0, 4.0))
			pvb.add_child(pr_row)
			var phb: HBoxContainer = HBoxContainer.new()
			phb.add_theme_constant_override("separation", 6)
			pr_row.add_child(phb)
			var plbl: Label = UITheme.make_label("%s ×%d" % [String(udef.get("name_zh", uid)), cnt], 12, UITheme.TEXT_MAIN)
			plbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			phb.add_child(plbl)
			var btn_rec: Button = UITheme.make_button("招降", Vector2(56.0, 24.0), 11)
			btn_rec.disabled = p.get_total_troops() >= p.get_party_limit(rules, mods)
			btn_rec.tooltip_text = "招降俘虏加入战团（每名士气 -2；Shift×5 / Ctrl全部）"
			var uid_cap: String = uid
			var cnt_cap: int = cnt
			btn_rec.pressed.connect(func() -> void:
				var req: int = 1
				if Input.is_key_pressed(KEY_CTRL):
					req = cnt_cap
				elif Input.is_key_pressed(KEY_SHIFT):
					req = mini(5, cnt_cap)
				var res: Dictionary = _campaign.recruit_prisoner_troop(uid_cap, req)
				if bool(res.get("ok", false)):
					_set_feedback("已招降 %d 名 %s 加入战团（士气 -%.0f）。" % [
						int(res.get("recruited", 0)), String(udef.get("name_zh", uid_cap)), float(res.get("morale_penalty", 0.0))
					])
				else:
					_set_feedback(String(res.get("reason", "招降失败")))
				party_changed.emit()
				_refresh()
			)
			phb.add_child(btn_rec)

	var bounty_card: PanelContainer = PanelContainer.new()
	var b_done: bool = (not _campaign.active_bounty.is_empty()) and int(_campaign.active_bounty.get("progress", 0)) >= int(_campaign.active_bounty.get("required", 1))
	bounty_card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.GOLD if b_done else UITheme.BORDER_MUTED, 2 if b_done else 1, 10.0, 8.0, UITheme.GOLD if b_done else Color(0.0, 0.0, 0.0, 0.0), 4.0))
	_prisoners_vbox.add_child(bounty_card)
	var bvb: VBoxContainer = VBoxContainer.new()
	bvb.add_theme_constant_override("separation", 4)
	bounty_card.add_child(bvb)

	bvb.add_child(UITheme.make_label("当前佣兵悬赏令", 13, UITheme.GOLD))
	if _campaign.active_bounty.is_empty():
		bvb.add_child(UITheme.make_label("尚未接取悬赏（可前往六国任意城镇酒馆接取）。", 12, UITheme.TEXT_DIM))
	else:
		var b: Dictionary = _campaign.active_bounty
		var lbl_b: Label = UITheme.make_label(
			"发布城镇：%s  ·  目标：%s（%d / %d）\n悬赏：%d 第纳尔 + %d 声望%s" % [
				String(b.get("issuer_name_zh", "")),
				String(b.get("target_label_zh", "盗匪")),
				int(b.get("progress", 0)), int(b.get("required", 2)),
				int(b.get("reward_gold", 0)), int(b.get("reward_renown", 0)),
				"\n已完成，返回发布城镇即可领取赏金。" if b_done else "",
			],
			12, Color(0.98, 0.88, 0.42) if b_done else UITheme.TEXT_MAIN
		)
		lbl_b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bvb.add_child(lbl_b)


func _add_hero_row(h: CampaignHero) -> void:
	var hr: Dictionary = _campaign.hero_rules
	var pending: bool = h.has_unspent_points(_campaign.skill_data)
	var row: PanelContainer = PanelContainer.new()
	var border_c: Color = UITheme.GOLD if h.is_player else (Color(0.50, 0.90, 0.54) if pending else UITheme.BORDER_MUTED)
	var bg_c: Color = Color(0.185, 0.152, 0.112, 0.96) if h.is_player else UITheme.BG_ROW
	var acc_c: Color = UITheme.GOLD if h.is_player else (Color(0.50, 0.90, 0.54) if pending else UITheme.BORDER_MUTED)
	row.add_theme_stylebox_override("panel", UITheme.make_card_style(bg_c, border_c, 1, 9.0, 5.0, acc_c, 4.0))
	_heroes_vbox.add_child(row)

	var top_hb: HBoxContainer = HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 8)
	row.add_child(top_hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(36.0, 36.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(h.sprite_unit_id):
		thumb.texture = _unit_textures[h.sprite_unit_id] as Texture2D
	top_hb.add_child(thumb)

	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 2)
	top_hb.add_child(info_vb)

	var mnt_s: String = "骑乘" if h.mounted else "步战"
	var role_zh: String = String(UITheme.ROLE_LABELS_ZH.get(h.role, "武将"))
	var status_col: Color = Color(0.58, 0.92, 0.58) if h.resilient else Color(0.98, 0.46, 0.36)
	var assigned_roles: Array[String] = _campaign.player.get_hero_assigned_roles(h.id)
	var role_tags: PackedStringArray = PackedStringArray()
	for rid in assigned_roles:
		var rdef: Dictionary = SkillSystem.get_party_role_def(_campaign.skill_data, rid)
		role_tags.append(String(rdef.get("name_zh", rid)))
	var party_role_str: String = (" [%s]" % "/".join(role_tags)) if not role_tags.is_empty() else ""

	var title_hb: HBoxContainer = HBoxContainer.new()
	title_hb.add_theme_constant_override("separation", 6)
	info_vb.add_child(title_hb)
	title_hb.add_child(UITheme.make_label(
		"%s%s Lv.%d · %s · %s%s" % ["★ " if h.is_player else "", h.name_zh, h.level, mnt_s, role_zh, party_role_str],
		13, UITheme.GOLD if h.is_player else UITheme.TEXT_MAIN
	))
	title_hb.add_child(UITheme.make_label("[%s]" % h.get_status_label_zh(), 11, status_col))

	var wage_s: String = "主角免薪" if h.is_player else ("周薪 %d" % h.weekly_wage)
	info_vb.add_child(UITheme.make_label(
		"血%.0f 甲%.0f 攻%.0f | 专长：%s | 击杀%d · %s" % [
			h.get_computed_max_hp(hr), h.get_computed_armor(hr), h.get_computed_attack(hr),
			h.get_top_skills_summary(_campaign.skill_data, 3), h.total_kills, wage_s,
		],
		11, Color(0.76, 0.72, 0.64)
	))

	var hid_cap: String = h.id
	var btn_sk: Button = UITheme.make_button("可加点" if pending else "技能树", Vector2(74.0, 27.0), 11)
	if pending:
		btn_sk.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56))
	btn_sk.pressed.connect(func() -> void:
		_dismiss_armed_hero_id = ""
		visible = false
		open_character_requested.emit(hid_cap)
	)
	top_hb.add_child(btn_sk)

	if not h.is_player:
		var is_armed: bool = (_dismiss_armed_hero_id == hid_cap)
		var proj_lim: int = _campaign.preview_party_limit_after_dismiss_companion(hid_cap)
		var cur_troops_n: int = _campaign.player.get_total_troops()
		var drops_over_cap: bool = cur_troops_n > proj_lim
		var btn_dis: Button = UITheme.make_button("确认离队?" if is_armed else "离队", Vector2(72.0 if is_armed else 46.0, 27.0), 11)
		if is_armed:
			btn_dis.add_theme_color_override("font_color", Color(0.98, 0.44, 0.38))
		var cap_tip: String = ("\n⚠ 遣散后编制上限降至 %d（当前 %d 人，超编将每日扣士气并逃兵）" % [proj_lim, cur_troops_n]) if drops_over_cap else ""
		btn_dis.tooltip_text = ("再次点击确认遣散（同伴将返回常驻城镇酒馆）" if is_armed else "遣散同伴返回酒馆（需二次确认）") + cap_tip
		btn_dis.pressed.connect(func() -> void:
			if _dismiss_armed_hero_id != hid_cap:
				_dismiss_armed_hero_id = hid_cap
				var arm_lim: int = _campaign.preview_party_limit_after_dismiss_companion(hid_cap)
				var arm_troops: int = _campaign.player.get_total_troops()
				if arm_troops > arm_lim:
					_set_feedback("⚠ 遣散 %s 后编制上限降至 %d（当前 %d 人，超编 %d 人，每日扣士气并逃兵）。再次点击「确认离队?」确认。" % [
						h.name_zh, arm_lim, arm_troops, arm_troops - arm_lim
					])
				else:
					_set_feedback("再次点击「确认离队?」将遣散 %s 返回其常驻城镇酒馆。" % h.name_zh)
				_refresh()
				return
			_dismiss_armed_hero_id = ""
			var res: Dictionary = _campaign.dismiss_companion(hid_cap)
			if bool(res.get("ok", false)):
				var warn_s: String = String(res.get("over_cap_warning_zh", ""))
				_set_feedback(("已辞别同伴 %s。%s" % [String(res.get("hero_name_zh", "")), warn_s]) if not warn_s.is_empty() else ("已辞别同伴 %s。" % String(res.get("hero_name_zh", ""))))
			else:
				_set_feedback(String(res.get("reason", "")))
			party_changed.emit()
			_refresh()
		)
		top_hb.add_child(btn_dis)
		if is_armed and drops_over_cap:
			var dis_warn: Label = UITheme.make_label(
				"⚠ 遣散 %s 后编制上限将降至 %d（当前 %d 人，每日将扣士气并逃兵）" % [h.name_zh, proj_lim, cur_troops_n],
				11, Color(0.98, 0.50, 0.38)
			)
			dis_warn.name = "OverCapDismissWarning"
			dis_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info_vb.add_child(dis_warn)


func _add_troop_row(st: Dictionary, mods: Dictionary) -> void:
	var p: CampaignParty = _campaign.player
	var reg: DataRegistry = _campaign.registry
	var rules: Dictionary = _campaign.rules

	var uid: String = String(st.get("unit_id", ""))
	var cnt: int = int(st.get("count", 0))
	var wnd: int = int(st.get("wounded", 0))
	var ready: int = maxi(0, cnt - wnd)
	var xp: int = int(st.get("xp", 0))
	var udef: Dictionary = reg.get_unit(uid)
	var tier: int = int(udef.get("tier", 1))
	var role_zh: String = String(UITheme.ROLE_LABELS_ZH.get(String(udef.get("role", "")), "步兵"))
	var eff_wage: int = CampaignParty.get_unit_weekly_wage(udef, rules)
	var fdef: Dictionary = reg.get_faction(String(udef.get("faction", "aurelia")))
	var fcol: Color = Color.from_string(String(fdef.get("primary_color", "#9E2A2B")), UITheme.GOLD)
	var upgrades: Array = udef.get("upgrade_to", []) as Array
	var can_up: int = p.get_upgradable_count(uid, reg, rules) if not upgrades.is_empty() else 0

	var row: PanelContainer = PanelContainer.new()
	var row_bg: Color = Color(0.195, 0.162, 0.118, 0.96) if can_up > 0 else UITheme.BG_ROW
	var row_border: Color = UITheme.GOLD if can_up > 0 else UITheme.BORDER_MUTED
	row.add_theme_stylebox_override("panel", UITheme.make_card_style(row_bg, row_border, 1, 9.0, 6.0, fcol, 4.5))
	_troops_vbox.add_child(row)

	var outer_vb: VBoxContainer = VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 5)
	row.add_child(outer_vb)

	var top_hb: HBoxContainer = HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 9)
	outer_vb.add_child(top_hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(40.0, 40.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(uid):
		thumb.texture = _unit_textures[uid] as Texture2D
	top_hb.add_child(thumb)

	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 2)
	top_hb.add_child(info_vb)

	var mnt_tag: String = " · 骑兵" if bool(udef.get("mounted", false)) else ""
	var title_str: String = "T%d %s [%s%s]  —  可战 %d / 共 %d%s" % [
		tier, String(udef.get("name_zh", uid)), role_zh, mnt_tag,
		ready, cnt, ("（伤 %d）" % wnd) if wnd > 0 else "",
	]
	info_vb.add_child(UITheme.make_label(title_str, 13, UITheme.TEXT_MAIN))

	var thresholds: Dictionary = rules.get("xp_upgrade_thresholds", {}) as Dictionary
	var xp_req: int = int(thresholds.get(str(tier), 0))
	var xp_text: String = "满阶精锐" if upgrades.is_empty() else ("经验 %d（晋升需 %d）" % [xp, xp_req])
	info_vb.add_child(UITheme.make_label(
		"血%.0f · 甲%.0f · 伤%.0f · 周薪%d金  |  %s" % [
			float(udef.get("hp", 80.0)), float(udef.get("armor", 8.0)), float(udef.get("attack_damage", 14.0)),
			eff_wage, xp_text,
		],
		11, UITheme.TEXT_DIM
	))

	if not udef.is_empty():
		var encyclopedia: Button = UITheme.make_button("图鉴", Vector2(56.0, 24.0), 11)
		encyclopedia.name = "TroopEncyclopedia_" + uid
		encyclopedia.set_meta("anchor_id", "party.encyclopedia:%s" % uid)
		encyclopedia.tooltip_text = "在百科中查看此兵种树与属性详情"
		encyclopedia.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		encyclopedia.pressed.connect(func() -> void: encyclopedia_requested.emit("unit:" + uid))
		top_hb.add_child(encyclopedia)

	# Quiet double-click dismiss button
	var btn_dismiss: Button = UITheme.make_button("遣散", Vector2(48.0, 24.0), 11)
	btn_dismiss.flat = true
	btn_dismiss.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	btn_dismiss.tooltip_text = "遣散 1 名（再次点击确认）"
	btn_dismiss.disabled = p.get_total_troops() <= 1
	btn_dismiss.pressed.connect(func() -> void:
		if not bool(btn_dismiss.get_meta("armed", false)):
			btn_dismiss.set_meta("armed", true)
			btn_dismiss.text = "确认？"
			btn_dismiss.add_theme_color_override("font_color", UITheme.ACCENT_BAD)
			return
		var removed: int = _campaign.dismiss_player_troops(uid, 1)
		if removed > 0:
			_set_feedback("已遣散 %d 名 %s。" % [removed, String(udef.get("name_zh", uid))])
		else:
			_set_feedback("无法遣散最后一名士兵。")
		party_changed.emit()
		_refresh()
	)
	top_hb.add_child(btn_dismiss)

	if not upgrades.is_empty():
		var up_hb: HBoxContainer = HBoxContainer.new()
		up_hb.add_theme_constant_override("separation", 8)
		outer_vb.add_child(up_hb)

		var badge: Label = UITheme.make_label(
			("⬆ 可进阶 %d 人：" % can_up) if can_up > 0 else "进阶分支：",
			11, Color(0.54, 0.94, 0.56) if can_up > 0 else UITheme.TEXT_DIM
		)
		up_hb.add_child(badge)

		for target_var in upgrades:
			var target_id: String = String(target_var)
			var tdef: Dictionary = reg.get_unit(target_id)
			var trole: String = String(UITheme.ROLE_LABELS_ZH.get(String(tdef.get("role", "")), ""))
			var gold_cost: int = p.get_upgrade_gold_cost(uid, reg, rules, target_id, mods)
			var tlabel: String = "→ %s [%s] (%d金)" % [String(tdef.get("name_zh", target_id)), trole, gold_cost]
			var btn_up: Button = UITheme.make_button(tlabel, Vector2(196.0, 28.0), 12)
			btn_up.tooltip_text = "左键点击：晋升 1 人（%d 第纳尔）\nShift + 点击：晋升 5 人\nCtrl + 点击：全部晋升" % gold_cost
			btn_up.disabled = (can_up <= 0 or p.gold < gold_cost)
			if not btn_up.disabled:
				UITheme.apply_button_plaque(btn_up, Color(0.86, 1.06, 0.82, 0.98), Color(0.54, 0.88, 0.52), 10.0, 3.0)
				btn_up.add_theme_color_override("font_color", Color(0.84, 1.0, 0.80))
			btn_up.pressed.connect(func() -> void:
				var req_count: int = resolve_upgrade_batch_count(
					can_up,
					Input.is_key_pressed(KEY_CTRL),
					Input.is_key_pressed(KEY_SHIFT)
				)
				var res: Dictionary = _campaign.upgrade_player_troop(uid, target_id, req_count)
				if bool(res.get("ok", false)):
					var up_n: int = int(res["upgraded"])
					_set_feedback("已将 %d 名士兵进阶为 %s（-%d 第纳尔）。" % [up_n, String(res["to_name_zh"]), int(res["gold_spent"])])
					party_changed.emit()
					_refresh()
				else:
					_set_feedback(String(res.get("reason", "晋升失败")))
			)
			btn_up.set_meta("anchor_id", "party.upgrade:%s:%s" % [uid, target_id])
			up_hb.add_child(btn_up)
			if _first_any_upgrade_btn == null:
				_first_any_upgrade_btn = btn_up
			if _first_enabled_upgrade_btn == null and not btn_up.disabled:
				_first_enabled_upgrade_btn = btn_up


static func resolve_upgrade_batch_count(can_up: int, ctrl_held: bool, shift_held: bool) -> int:
	## Mount & Blade style upgrade/trade quantity modifier:
	## Ctrl + Click -> all; Shift + Click -> up to 5; plain Click -> 1.
	if can_up <= 0:
		return 0
	if ctrl_held:
		return can_up
	if shift_held:
		return mini(5, can_up)
	return 1


func _refresh_banner_color_row() -> void:
	if _campaign == null or _campaign.player == null:
		return
	var cur_hex: String = BattleSetup.normalize_color_hex(_campaign.player.color_hex)
	var col: Color = Color.from_string(cur_hex, UITheme.GOLD)
	if _banner_crest != null:
		_banner_crest.color = col
	for k in _color_buttons.keys():
		var k_str: String = String(k)
		var btn: Button = _color_buttons[k] as Button
		UITheme.style_color_swatch(btn, k_str, k_str == cur_hex)
	if _lbl_banner_color != null:
		_lbl_banner_color.text = "旗色 · " + BattleSetup.get_heraldry_color_name_zh(cur_hex)
		_lbl_banner_color.add_theme_color_override("font_color", col.lightened(0.35))


func _on_select_banner_color(hex: String) -> void:
	if _campaign == null:
		return
	var res: Dictionary = _campaign.set_player_banner_color(hex)
	if bool(res.get("ok", false)):
		var cname: String = BattleSetup.get_heraldry_color_name_zh(String(res.get("color_hex", hex)))
		var scope_tag: String = "王国与战团旗帜色" if _campaign.diplomacy.player_status == "king" else "战团旗帜色"
		_set_feedback("已将%s更改为「%s」。" % [scope_tag, cname])
		_refresh_banner_color_row()
		party_changed.emit()
	else:
		_set_feedback(String(res.get("reason_zh", "旗帜色修改失败。")))
