class_name CampaignCharacterModal
extends Control
## Bannerlord-inspired Character Sheet, 6-Attribute x 12-Skill Matrix, Focus Allocation,
## 3-Tier Milestone Perk Picker (Lv.25/50/75), and Party Role Assignment modal (Hotkey C).

signal closed()
signal character_changed()
signal screen_switch_requested(tab_id: String)

var _campaign: CampaignWorld = null
var _unit_textures: Dictionary = {}
var _selected_hero_id: String = ""
var _selected_skill_id: String = "prowess"
var _session_undo_by_hero: Dictionary = {} # hero_id -> Array[Dictionary] (session-only; cleared when modal closes)

var _modal_panel: PanelContainer
var _top_nav: CampaignTopNav
var _focus_portrait: TextureRect
var _lbl_focus_name: Label
var _lbl_focus_meta: Label
var _pill_attr: PanelContainer
var _lbl_pill_attr: Label
var _pill_focus: PanelContainer
var _lbl_pill_focus: Label
var _pill_perk: PanelContainer
var _lbl_pill_perk: Label
var _btn_undo: Button
var _lbl_feedback: Label
var _left_col: VBoxContainer
var _left_sep: VSeparator
var _hero_scroll: ScrollContainer
var _roles_scroll: ScrollContainer
var _skills_scroll: ScrollContainer
var _detail_scroll: ScrollContainer
var _hero_list_vbox: VBoxContainer
var _roles_vbox: VBoxContainer
var _skills_vbox: VBoxContainer
var _detail_vbox: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	visibility_changed.connect(_on_visibility_changed)
	_build_ui()


func _on_visibility_changed() -> void:
	if not visible:
		_session_undo_by_hero.clear()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo and ke.ctrl_pressed and ke.keycode == KEY_Z:
			if undo_last_session_edit():
				get_viewport().set_input_as_handled()


func open_modal(campaign: CampaignWorld, unit_textures: Dictionary, focus_hero_id: String = "") -> void:
	_campaign = campaign
	_unit_textures = unit_textures
	_session_undo_by_hero.clear()
	_set_feedback("")
	if not focus_hero_id.is_empty():
		_selected_hero_id = focus_hero_id
	elif _selected_hero_id.is_empty() and campaign != null and campaign.player != null:
		var ph: CampaignHero = campaign.player.get_player_hero()
		_selected_hero_id = ph.id if ph != null else ""
	if _modal_panel != null and is_inside_tree():
		var vp: Vector2 = get_viewport().get_visible_rect().size
		_modal_panel.custom_minimum_size = CampaignTopNav.compute_shell_size(vp)
	if _top_nav != null:
		_top_nav.set_active_tab(CampaignTopNav.TAB_CHARACTER)
	_refresh()
	visible = true


func close_modal() -> void:
	_session_undo_by_hero.clear()
	visible = false
	closed.emit()


func get_session_undo_count(hero_id: String = "") -> int:
	var hid: String = hero_id if not hero_id.is_empty() else _selected_hero_id
	if hid.is_empty() or not _session_undo_by_hero.has(hid):
		return 0
	return (_session_undo_by_hero[hid] as Array).size()


func _push_session_undo(hero_id: String, entry: Dictionary) -> void:
	if hero_id.is_empty():
		return
	if not _session_undo_by_hero.has(hero_id):
		_session_undo_by_hero[hero_id] = [] as Array[Dictionary]
	var stack: Array = _session_undo_by_hero[hero_id] as Array
	stack.append(entry)


func undo_last_session_edit() -> bool:
	if _campaign == null or _selected_hero_id.is_empty():
		return false
	if not _session_undo_by_hero.has(_selected_hero_id):
		return false
	var stack: Array = _session_undo_by_hero[_selected_hero_id] as Array
	if stack.is_empty():
		return false
	var entry: Dictionary = stack.pop_back() as Dictionary
	var kind: String = String(entry.get("kind", ""))
	var hid: String = String(entry.get("hero_id", _selected_hero_id))
	var res: Dictionary = {"ok": false}
	match kind:
		"attr":
			res = _campaign.undo_hero_attribute_point(hid, String(entry.get("attr_id", "")))
		"focus":
			res = _campaign.undo_hero_focus_point(hid, String(entry.get("skill_id", "")))
		"perk":
			res = _campaign.undo_hero_perk(hid, String(entry.get("skill_id", "")), int(entry.get("tier", 0)), String(entry.get("perk_id", "")))
	if bool(res.get("ok", false)):
		_set_feedback("已撤销 %s 的「%s」" % [String(entry.get("hero_name_zh", "")), String(entry.get("label_zh", ""))])
		character_changed.emit()
		_refresh()
		return true
	_refresh()
	return false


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
	_top_nav.set_active_tab(CampaignTopNav.TAB_CHARACTER)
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

	# Sleek Hero Focus Bar
	_build_hero_focus_bar(main_vb)

	# 3-Column body: Left (Heroes + Party Roles), Center (6 Attributes x 12 Skills), Right (Selected Skill & Perks)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	main_vb.add_child(cols)

	# Left Column (auto-hidden when protagonist is solo and not over troop cap)
	_left_col = VBoxContainer.new()
	_left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_col.size_flags_stretch_ratio = 0.85
	_left_col.add_theme_constant_override("separation", 6)
	cols.add_child(_left_col)

	var lbl_roster: Label = UITheme.make_label("英雄名单", 14, UITheme.GOLD)
	lbl_roster.tooltip_text = "选择主角或同伴查看属性、技能与专精"
	_left_col.add_child(lbl_roster)
	var h_scroll: ScrollContainer = ScrollContainer.new()
	h_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h_scroll.size_flags_stretch_ratio = 1.05
	h_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left_col.add_child(h_scroll)
	_hero_scroll = h_scroll
	_hero_list_vbox = VBoxContainer.new()
	_hero_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_list_vbox.add_theme_constant_override("separation", 5)
	h_scroll.add_child(_hero_list_vbox)

	_left_col.add_child(HSeparator.new())
	var lbl_roles: Label = UITheme.make_label("战团职务", 14, UITheme.GOLD)
	lbl_roles.tooltip_text = "四项职务需任命生效；其余军务技能取全队最高（多人不叠加）；战前主帅的战术决定战场 AI 接管档位。"
	_left_col.add_child(lbl_roles)
	var r_scroll: ScrollContainer = ScrollContainer.new()
	r_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r_scroll.size_flags_stretch_ratio = 0.90
	r_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left_col.add_child(r_scroll)
	_roles_scroll = r_scroll
	_roles_vbox = VBoxContainer.new()
	_roles_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roles_vbox.add_theme_constant_override("separation", 4)
	r_scroll.add_child(_roles_vbox)

	_left_sep = VSeparator.new()
	cols.add_child(_left_sep)

	# Center Column
	var center_vb: VBoxContainer = VBoxContainer.new()
	center_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_vb.size_flags_stretch_ratio = 1.65
	center_vb.add_theme_constant_override("separation", 6)
	cols.add_child(center_vb)

	var mat_hdr: HBoxContainer = HBoxContainer.new()
	mat_hdr.add_theme_constant_override("separation", 8)
	center_vb.add_child(mat_hdr)
	var lbl_mat: Label = UITheme.make_label("属性与技能矩阵", 14, UITheme.GOLD)
	lbl_mat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl_mat.tooltip_text = "提升属性或专注可提高技能学习倍率与软上限"
	mat_hdr.add_child(lbl_mat)
	mat_hdr.add_child(UITheme.make_label("点击技能查看 Lv.25 / 50 / 75 专精", 11, UITheme.TEXT_DIM))

	var s_scroll: ScrollContainer = ScrollContainer.new()
	s_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	center_vb.add_child(s_scroll)
	_skills_scroll = s_scroll
	_skills_vbox = VBoxContainer.new()
	_skills_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skills_vbox.add_theme_constant_override("separation", 7)
	s_scroll.add_child(_skills_vbox)

	cols.add_child(VSeparator.new())

	# Right Column
	var right_vb: VBoxContainer = VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vb.size_flags_stretch_ratio = 1.25
	right_vb.add_theme_constant_override("separation", 6)
	cols.add_child(right_vb)
	var lbl_det: Label = UITheme.make_label("技能详情与专精", 14, UITheme.GOLD)
	lbl_det.tooltip_text = "查看当前技能的学习上限、成长途径与专精"
	right_vb.add_child(lbl_det)

	var d_scroll: ScrollContainer = ScrollContainer.new()
	d_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	d_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right_vb.add_child(d_scroll)
	_detail_scroll = d_scroll
	_detail_vbox = VBoxContainer.new()
	_detail_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_vbox.add_theme_constant_override("separation", 8)
	d_scroll.add_child(_detail_vbox)


func _build_hero_focus_bar(parent: VBoxContainer) -> void:
	var bar: PanelContainer = PanelContainer.new()
	bar.add_theme_stylebox_override("panel", UITheme.make_card_style(Color(0.130, 0.108, 0.086, 0.94), UITheme.BORDER_MUTED, 2, 12.0, 7.0, UITheme.GOLD, 4.0))
	parent.add_child(bar)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	bar.add_child(hb)

	var port_frame: PanelContainer = PanelContainer.new()
	port_frame.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.08, 0.068, 0.056, 0.96), UITheme.GOLD, 2, 2, 3.0, 3.0))
	hb.add_child(port_frame)
	_focus_portrait = TextureRect.new()
	_focus_portrait.custom_minimum_size = Vector2(36.0, 36.0)
	_focus_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_focus_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	port_frame.add_child(_focus_portrait)

	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 2)
	hb.add_child(info_vb)
	_lbl_focus_name = UITheme.make_label("", 15, UITheme.GOLD)
	info_vb.add_child(_lbl_focus_name)
	_lbl_focus_meta = UITheme.make_label("", 11, UITheme.TEXT_DIM)
	info_vb.add_child(_lbl_focus_meta)

	# 3 Point & Perk Status Pills
	_pill_attr = PanelContainer.new()
	_pill_attr.tooltip_text = "未分配属性点（每 3 级获得 1 点）"
	_lbl_pill_attr = UITheme.make_label("属性点 0", 12, UITheme.TEXT_DIM)
	_pill_attr.add_child(_lbl_pill_attr)
	hb.add_child(_pill_attr)

	_pill_focus = PanelContainer.new()
	_pill_focus.tooltip_text = "未分配专注点（每级获得 1 点）"
	_lbl_pill_focus = UITheme.make_label("专注点 0", 12, UITheme.TEXT_DIM)
	_pill_focus.add_child(_lbl_pill_focus)
	hb.add_child(_pill_focus)

	_pill_perk = PanelContainer.new()
	_pill_perk.tooltip_text = "已解锁但尚未选择的专精（Lv.25 / 50 / 75）"
	_lbl_pill_perk = UITheme.make_label("待选专精 0", 12, UITheme.TEXT_DIM)
	_pill_perk.add_child(_lbl_pill_perk)
	hb.add_child(_pill_perk)

	_btn_undo = UITheme.make_button("撤销", Vector2(88.0, 28.0), 12)
	_btn_undo.disabled = true
	_btn_undo.tooltip_text = "撤销本次打开界面内的最近一次加点（Ctrl+Z），关闭后锁定"
	_btn_undo.pressed.connect(func() -> void: undo_last_session_edit())
	hb.add_child(_btn_undo)

	_lbl_feedback = UITheme.make_label("", 12, Color(0.98, 0.86, 0.40))
	_lbl_feedback.visible = false
	hb.add_child(_lbl_feedback)


func _style_point_pill(pill: PanelContainer, lbl: Label, count: int, label_prefix: String, highlight: Color) -> void:
	lbl.text = "%s %d" % [label_prefix, count]
	if count > 0:
		pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.18, 0.22, 0.13, 0.92), highlight, 9.0, 4.0))
		lbl.add_theme_color_override("font_color", highlight)
	else:
		pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.08, 0.068, 0.056, 0.82), Color(0.30, 0.25, 0.19, 0.55), 9.0, 4.0))
		lbl.add_theme_color_override("font_color", UITheme.TEXT_DIM)


func _refresh() -> void:
	if _campaign == null or _campaign.player == null:
		return
	var p: CampaignParty = _campaign.player
	var living: Array[CampaignHero] = p.get_living_heroes()
	var sel_hero: CampaignHero = p.get_hero(_selected_hero_id)
	if sel_hero == null or not sel_hero.alive:
		sel_hero = p.get_player_hero()
		if sel_hero == null and not living.is_empty():
			sel_hero = living[0]
		_selected_hero_id = sel_hero.id if sel_hero != null else ""

	var saved_h_v: int = _hero_scroll.scroll_vertical if _hero_scroll != null else 0
	var saved_r_v: int = _roles_scroll.scroll_vertical if _roles_scroll != null else 0
	var saved_s_v: int = _skills_scroll.scroll_vertical if _skills_scroll != null else 0
	var saved_d_v: int = _detail_scroll.scroll_vertical if _detail_scroll != null else 0

	for ch in _hero_list_vbox.get_children():
		_hero_list_vbox.remove_child(ch)
		ch.queue_free()
	for ch in _roles_vbox.get_children():
		_roles_vbox.remove_child(ch)
		ch.queue_free()
	for ch in _skills_vbox.get_children():
		_skills_vbox.remove_child(ch)
		ch.queue_free()
	for ch in _detail_vbox.get_children():
		_detail_vbox.remove_child(ch)
		ch.queue_free()

	if sel_hero == null:
		_lbl_focus_name.text = "当前暂无可用英雄"
		_lbl_focus_meta.text = ""
		return

	if _unit_textures.has(sel_hero.sprite_unit_id):
		_focus_portrait.texture = _unit_textures[sel_hero.sprite_unit_id] as Texture2D
	else:
		_focus_portrait.texture = null

	var next_xp: int = sel_hero.get_xp_for_next_level(_campaign.hero_rules)
	var xp_s: String = "满级" if next_xp <= 0 else "%d / %d XP" % [sel_hero.xp, next_xp]
	var unclaimed: int = sel_hero.get_unclaimed_perk_count(_campaign.skill_data)
	var rel_suffix: String = ""
	if not sel_hero.is_player:
		var rp: Array[String] = []
		if not sel_hero.ally_id.is_empty():
			rp.append("契合:%s" % _campaign.get_companion_name_by_id(sel_hero.ally_id))
		if not sel_hero.rival_id.is_empty():
			rp.append("宿怨:%s" % _campaign.get_companion_name_by_id(sel_hero.rival_id))
		if not rp.is_empty():
			rel_suffix = "  ·  " + " / ".join(rp)

	_lbl_focus_name.text = "%s（%s）  Lv.%d  [%s]" % [sel_hero.name_zh, sel_hero.title_zh, sel_hero.level, xp_s]
	_lbl_focus_meta.text = "血%.0f · 甲%.0f · 攻%.0f · 顺劈+%d%s" % [
		sel_hero.get_computed_max_hp(_campaign.hero_rules),
		sel_hero.get_computed_armor(_campaign.hero_rules),
		sel_hero.get_computed_attack(_campaign.hero_rules),
		sel_hero.get_cleave_targets(_campaign.hero_rules),
		rel_suffix,
	]

	_style_point_pill(_pill_attr, _lbl_pill_attr, sel_hero.attribute_points, "属性点", UITheme.GOLD.lightened(0.15))
	_style_point_pill(_pill_focus, _lbl_pill_focus, sel_hero.focus_points, "专注点", Color(0.62, 0.94, 0.62))
	_style_point_pill(_pill_perk, _lbl_pill_perk, unclaimed, "待选专精", Color(0.56, 0.96, 0.56))
	_update_undo_button(sel_hero.id)

	var cur_lim: int = p.get_party_limit(_campaign.rules, _campaign.get_player_modifiers())
	var show_left_col: bool = (living.size() >= 2) or (p.get_total_troops() > cur_lim)
	if _left_col != null:
		_left_col.visible = show_left_col
	if _left_sep != null:
		_left_sep.visible = show_left_col

	_build_hero_selector(living, sel_hero)
	_build_party_roles(p, living)
	_build_attribute_skill_matrix(sel_hero)
	_build_skill_detail_and_perks(sel_hero)

	var mods: Dictionary = _campaign.get_player_modifiers()
	var can_up: bool = p.has_any_upgradable_troops(_campaign.registry, _campaign.rules, mods)
	var has_h_pts: bool = p.has_any_hero_progression_pending(_campaign.skill_data)
	set_nav_badges(can_up, has_h_pts)

	if _hero_scroll != null:
		_hero_scroll.set_deferred("scroll_vertical", saved_h_v)
	if _roles_scroll != null:
		_roles_scroll.set_deferred("scroll_vertical", saved_r_v)
	if _skills_scroll != null:
		_skills_scroll.set_deferred("scroll_vertical", saved_s_v)
	if _detail_scroll != null:
		_detail_scroll.set_deferred("scroll_vertical", saved_d_v)


func _update_undo_button(hero_id: String) -> void:
	if _btn_undo == null:
		return
	var stack: Array = _session_undo_by_hero.get(hero_id, []) as Array
	var n: int = stack.size()
	_btn_undo.disabled = (n <= 0)
	if n > 0:
		var last_e: Dictionary = stack[n - 1] as Dictionary
		_btn_undo.text = "撤销 (%d)" % n
		UITheme.apply_button_plaque(_btn_undo, Color(1.06, 0.90, 0.66, 0.98), UITheme.GOLD, 8.0, 3.0)
		_btn_undo.add_theme_color_override("font_color", Color(1.0, 0.92, 0.72))
		_btn_undo.tooltip_text = "撤销：%s（Ctrl+Z，关闭界面后锁定）" % String(last_e.get("label_zh", ""))
	else:
		_btn_undo.text = "撤销"
		UITheme.apply_button_plaque(_btn_undo, Color(0.76, 0.72, 0.66, 0.78), UITheme.BORDER_MUTED, 8.0, 3.0)
		_btn_undo.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		_btn_undo.tooltip_text = "本次尚未加点（仅可撤销当次操作，关闭后锁定）"


func _build_hero_selector(living: Array[CampaignHero], sel_hero: CampaignHero) -> void:
	for h in living:
		var is_sel: bool = (h.id == sel_hero.id)
		var pending: bool = h.has_unspent_points(_campaign.skill_data)
		var border_c: Color = UITheme.GOLD if is_sel else (Color(0.52, 0.92, 0.54) if pending else UITheme.BORDER_MUTED)
		var bg_c: Color = Color(0.22, 0.175, 0.12, 0.96) if is_sel else UITheme.BG_ROW
		var acc_c: Color = UITheme.GOLD if is_sel else (Color(0.52, 0.92, 0.54) if pending else (UITheme.GOLD.darkened(0.30) if h.is_player else Color(0.0, 0.0, 0.0, 0.0)))
		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_card_style(bg_c, border_c, 2 if is_sel else 1, 8.0, 5.0, acc_c, 4.0))
		_hero_list_vbox.add_child(card)

		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		card.add_child(hb)

		var thumb: TextureRect = TextureRect.new()
		thumb.custom_minimum_size = Vector2(32.0, 32.0)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if _unit_textures.has(h.sprite_unit_id):
			thumb.texture = _unit_textures[h.sprite_unit_id] as Texture2D
		hb.add_child(thumb)

		var vb: VBoxContainer = VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_theme_constant_override("separation", 1)
		hb.add_child(vb)

		var badge: String = ""
		if h.attribute_points > 0:
			badge += " 属+%d" % h.attribute_points
		if h.focus_points > 0:
			badge += " 专+%d" % h.focus_points
		var up_p: int = h.get_unclaimed_perk_count(_campaign.skill_data)
		if up_p > 0:
			badge += " 专精+%d" % up_p
		vb.add_child(UITheme.make_label(
			"%s%s Lv.%d" % ["★ " if h.is_player else "", h.name_zh, h.level],
			12, UITheme.GOLD if h.is_player else UITheme.TEXT_MAIN
		))
		vb.add_child(UITheme.make_label(
			badge.strip_edges() if not badge.is_empty() else h.get_top_skills_summary(_campaign.skill_data, 2),
			10, Color(0.58, 0.96, 0.56) if pending else UITheme.TEXT_DIM
		))

		var hid_cap: String = h.id
		var btn_pick: Button = UITheme.make_button("当前" if is_sel else "查看", Vector2(46.0, 26.0), 11)
		btn_pick.set_meta("anchor_id", "character.hero:%s" % h.id)
		btn_pick.disabled = is_sel
		btn_pick.pressed.connect(func() -> void:
			_selected_hero_id = hid_cap
			_refresh()
		)
		hb.add_child(btn_pick)


func _build_party_roles(p: CampaignParty, living: Array[CampaignHero]) -> void:
	var ph: CampaignHero = p.get_player_hero()
	for r_var in (_campaign.skill_data.get("party_roles", []) as Array):
		var rdef: Dictionary = r_var as Dictionary
		var rid: String = String(rdef.get("id", ""))
		var rname: String = String(rdef.get("name_zh", rid))
		var sk_id: String = String(rdef.get("skill_id", ""))
		var sk_name: String = SkillSystem.get_skill_name_zh(_campaign.skill_data, sk_id)
		var holder: CampaignHero = p.get_role_holder(rid)
		var holder_lv: int = holder.get_skill(sk_id) if holder != null else 0

		var row: PanelContainer = PanelContainer.new()
		row.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 7.0, 4.0))
		row.tooltip_text = "%s（关联「%s」· 当前生效 %d 级）" % [rname, sk_name, holder_lv]
		_roles_vbox.add_child(row)

		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 3)
		row.add_child(vb)

		var top_hb: HBoxContainer = HBoxContainer.new()
		top_hb.add_theme_constant_override("separation", 6)
		vb.add_child(top_hb)
		var lbl_r: Label = UITheme.make_label("%s" % rname, 12, UITheme.GOLD)
		lbl_r.custom_minimum_size = Vector2(46.0, 0.0)
		top_hb.add_child(lbl_r)

		var opt: OptionButton = OptionButton.new()
		opt.focus_mode = Control.FOCUS_NONE
		opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		opt.clip_text = true
		opt.add_theme_font_size_override("font_size", 11)
		var cur_troops: int = p.get_total_troops()
		var ids: Array[String] = [""]
		var ph_lv: int = ph.get_skill(sk_id) if ph != null else 0
		var default_lbl: String = "主角兼任 (%s%d)" % [sk_name, ph_lv]
		if rid == "quartermaster":
			var lim_def: int = _campaign.preview_party_limit_after_role(rid, "")
			if cur_troops > lim_def:
				default_lbl += " [⚠上限降至%d·超编]" % lim_def
		opt.add_item(default_lbl)
		var assigned_id: String = String(p.party_roles.get(rid, ""))
		var sel_idx: int = 0
		var any_option_over_cap: bool = (rid == "quartermaster" and cur_troops > _campaign.preview_party_limit_after_role(rid, ""))
		for h in living:
			if h.is_player:
				continue
			ids.append(h.id)
			var h_lbl: String = "%s (%s%d)" % [h.name_zh, sk_name, h.get_skill(sk_id)]
			if rid == "quartermaster":
				var lim_h: int = _campaign.preview_party_limit_after_role(rid, h.id)
				if cur_troops > lim_h:
					h_lbl += " [⚠上限降至%d·超编]" % lim_h
					any_option_over_cap = true
			opt.add_item(h_lbl)
			if h.id == assigned_id:
				sel_idx = ids.size() - 1
		opt.selected = sel_idx
		var rid_cap: String = rid
		var ids_cap: Array[String] = ids
		opt.item_selected.connect(func(idx: int) -> void:
			if idx >= 0 and idx < ids_cap.size():
				var res: Dictionary = _campaign.assign_party_role(rid_cap, ids_cap[idx])
				if bool(res.get("ok", false)):
					var warn_s: String = String(res.get("over_cap_warning_zh", ""))
					if not warn_s.is_empty():
						_set_feedback("已任命 %s 担任「%s」。%s" % [String(res["holder_name_zh"]), String(res["role_name_zh"]), warn_s])
					else:
						_set_feedback("已任命 %s 担任「%s」。" % [String(res["holder_name_zh"]), String(res["role_name_zh"])])
					character_changed.emit()
					_refresh()
		)
		opt.set_meta("anchor_id", "character.role:%s" % rid)
		top_hb.add_child(opt)
		if rid == "quartermaster":
			var cur_lim: int = p.get_party_limit(_campaign.rules, _campaign.get_player_modifiers())
			if cur_troops > cur_lim or any_option_over_cap:
				var qm_warn: Label = UITheme.make_label(
					("⚠ 当前已超编（%d/%d），每日扣士气并出现逃兵。" % [cur_troops, cur_lim]) if cur_troops > cur_lim
					else ("⚠ 更换低管理军需官会使编制上限低于当前兵力（%d 人），每日将扣士气并逃兵" % cur_troops),
					11, Color(0.98, 0.56, 0.40)
				)
				qm_warn.name = "OverCapRoleWarning"
				qm_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				vb.add_child(qm_warn)


func _build_attribute_skill_matrix(h: CampaignHero) -> void:
	var srules: Dictionary = _campaign.skill_rules
	for a_var in (_campaign.skill_data.get("attributes", []) as Array):
		var adef: Dictionary = a_var as Dictionary
		var aid: String = String(adef.get("id", ""))
		var aname: String = String(adef.get("name_zh", aid))
		var aval: int = h.get_attribute(aid)

		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_card_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 10.0, 7.0, UITheme.GOLD.darkened(0.18), 3.0))
		_skills_vbox.add_child(card)

		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 5)
		card.add_child(vb)

		# Attribute Header Row
		var ahb: HBoxContainer = HBoxContainer.new()
		ahb.add_theme_constant_override("separation", 8)
		vb.add_child(ahb)

		var albl: Label = UITheme.make_label("【%s】 %d / 10" % [aname, aval], 13, UITheme.GOLD)
		albl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		albl.tooltip_text = String(adef.get("desc_zh", ""))
		ahb.add_child(albl)

		if h.attribute_points > 0 and aval < 10:
			var aid_cap: String = aid
			var hid_cap: String = h.id
			var btn_a: Button = UITheme.make_button("+1 属性", Vector2(78.0, 26.0), 11)
			UITheme.apply_button_plaque(btn_a, Color(0.86, 1.06, 0.82, 0.98), Color(0.52, 0.86, 0.50), 8.0, 3.0)
			btn_a.add_theme_color_override("font_color", Color(0.82, 1.0, 0.78))
			btn_a.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.spend_hero_attribute_point(hid_cap, aid_cap)
				if bool(res.get("ok", false)):
					var hname: String = String(res["hero_name_zh"])
					var aname_res: String = String(res["attr_name_zh"])
					_push_session_undo(hid_cap, {
						"kind": "attr",
						"hero_id": hid_cap,
						"attr_id": aid_cap,
						"hero_name_zh": hname,
						"label_zh": "%s +1 属性" % aname_res,
					})
					_set_feedback("%s 的「%s」+1。" % [hname, aname_res])
					character_changed.emit()
					_refresh()
			)
			btn_a.set_meta("anchor_id", "character.attr_plus:%s" % aid)
			ahb.add_child(btn_a)

		# 2 Skills under this Attribute
		var sk_arr: Array = adef.get("skills", []) as Array
		for sk_var in sk_arr:
			var sid: String = String(sk_var)
			_add_skill_row(vb, h, sid, aval, srules)


func _add_skill_row(parent: VBoxContainer, h: CampaignHero, sid: String, aval: int, srules: Dictionary) -> void:
	var sdef: Dictionary = SkillSystem.get_skill_def(_campaign.skill_data, sid)
	var sname: String = String(sdef.get("name_zh", sid))
	var slv: int = h.get_skill(sid)
	var foc: int = h.get_focus(sid)
	var soft_cap: float = SkillSystem.get_soft_cap(aval, foc, srules)
	var lrate: float = SkillSystem.get_learning_rate(aval, foc, slv, srules)
	var is_sel: bool = (sid == _selected_skill_id)

	var unclaimed_here: bool = false
	for tier in SkillSystem.PERK_TIERS:
		if slv >= tier and h.get_selected_perk(sid, tier).is_empty():
			unclaimed_here = true
			break

	var row: PanelContainer = PanelContainer.new()
	var bcol: Color = UITheme.GOLD if is_sel else (Color(0.54, 0.94, 0.56) if unclaimed_here else UITheme.BORDER_MUTED)
	var bgc: Color = Color(0.23, 0.185, 0.125, 0.96) if is_sel else UITheme.BG_ROW
	var acc_c: Color = UITheme.GOLD if is_sel else (Color(0.54, 0.94, 0.56) if unclaimed_here else Color(0.0, 0.0, 0.0, 0.0))
	row.add_theme_stylebox_override("panel", UITheme.make_card_style(bgc, bcol, 1, 8.0, 4.0, acc_c, 3.5))
	parent.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)

	var sid_cap: String = sid
	var btn_name: Button = UITheme.make_button(
		"%s%s %d" % ["★ " if unclaimed_here else "", sname, slv],
		Vector2(104.0, 27.0), 12
	)
	btn_name.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56) if unclaimed_here else (UITheme.GOLD if is_sel else UITheme.TEXT_MAIN))
	btn_name.pressed.connect(func() -> void:
		_selected_skill_id = sid_cap
		_refresh()
	)
	btn_name.set_meta("anchor_id", "character.skill:%s" % sid)
	hb.add_child(btn_name)

	var rate_txt: String = "×%.1f" % lrate if lrate > 0.01 else "已达上限"
	row.tooltip_text = "%s Lv.%d · 软上限 %.0f · 学习倍率 %s%s" % [
		sname, slv, soft_cap, rate_txt, " · 有未选专精" if unclaimed_here else ""
	]

	# Compact single-line progress bar (details live in right panel & tooltip)
	var pb: ProgressBar = ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 100.0
	pb.value = float(slv)
	pb.show_percentage = false
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pb.custom_minimum_size = Vector2(0.0, 10.0)
	pb.add_theme_stylebox_override("background", UITheme.make_bar_bg())
	var fill_col: Color = Color(0.52, 0.82, 0.44) if lrate >= 1.5 else (Color(0.84, 0.72, 0.36) if lrate > 0.05 else Color(0.60, 0.42, 0.36))
	pb.add_theme_stylebox_override("fill", UITheme.make_bar_fill(fill_col))
	hb.add_child(pb)

	# Focus pips (0..5)
	var pips: String = ""
	for pi in range(5):
		pips += "◆" if pi < foc else "◇"
	var lbl_foc: Label = UITheme.make_label(pips, 12, UITheme.GOLD if foc > 0 else UITheme.TEXT_DIM)
	lbl_foc.custom_minimum_size = Vector2(66.0, 0.0)
	lbl_foc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl_foc.tooltip_text = "专注点：%d / 5（软上限 %.0f · 倍率 %s）" % [foc, soft_cap, rate_txt]
	hb.add_child(lbl_foc)

	if h.focus_points > 0 and foc < 5:
		var hid_cap: String = h.id
		var btn_foc: Button = UITheme.make_button("+专注", Vector2(54.0, 26.0), 11)
		btn_foc.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56))
		btn_foc.pressed.connect(func() -> void:
			var res: Dictionary = _campaign.spend_hero_focus_point(hid_cap, sid_cap)
			if bool(res.get("ok", false)):
				var hname: String = String(res["hero_name_zh"])
				var sname_res: String = String(res["skill_name_zh"])
				_push_session_undo(hid_cap, {
					"kind": "focus",
					"hero_id": hid_cap,
					"skill_id": sid_cap,
					"hero_name_zh": hname,
					"label_zh": "%s +1 专注" % sname_res,
				})
				_set_feedback("%s 在「%s」投入 1 点专注。" % [hname, sname_res])
				character_changed.emit()
				_refresh()
		)
		btn_foc.set_meta("anchor_id", "character.focus:%s" % sid)
		hb.add_child(btn_foc)


func _build_skill_detail_and_perks(h: CampaignHero) -> void:
	var sid: String = _selected_skill_id
	var sdef: Dictionary = SkillSystem.get_skill_def(_campaign.skill_data, sid)
	if sdef.is_empty():
		sid = "prowess"
		sdef = SkillSystem.get_skill_def(_campaign.skill_data, sid)

	var aid: String = SkillSystem.get_attribute_for_skill(sid)
	var adef: Dictionary = SkillSystem.get_attribute_def(_campaign.skill_data, aid)
	var slv: int = h.get_skill(sid)
	var aval: int = h.get_attribute(aid)
	var foc: int = h.get_focus(sid)
	var srules: Dictionary = _campaign.skill_rules
	var soft_cap: float = SkillSystem.get_soft_cap(aval, foc, srules)
	var hard_cap: float = SkillSystem.get_hard_cap(aval, foc, srules)
	var lrate: float = SkillSystem.get_learning_rate(aval, foc, slv, srules)
	var cur_xp: float = h.get_skill_xp(sid)
	var req_xp: float = SkillSystem.get_xp_for_next_skill_level(slv, srules)

	var head_card: PanelContainer = PanelContainer.new()
	var head_sb: PaintedPanelStyle = UITheme.make_card_style(UITheme.BG_PANEL, UITheme.GOLD, 2, 12.0, 9.0)
	head_sb.top_trim_color = UITheme.GOLD
	head_card.add_theme_stylebox_override("panel", head_sb)
	_detail_vbox.add_child(head_card)

	var hvb: VBoxContainer = VBoxContainer.new()
	hvb.add_theme_constant_override("separation", 4)
	head_card.add_child(hvb)

	hvb.add_child(UITheme.make_label(
		"%s  Lv.%d / 100（%s %d · 专注 %d/5）" % [
			String(sdef.get("name_zh", sid)), slv, String(adef.get("name_zh", aid)), aval, foc
		],
		15, UITheme.GOLD
	))
	var xp_str: String = "已满级" if req_xp <= 0.0 else "%.0f / %.0f XP" % [cur_xp, req_xp]
	hvb.add_child(UITheme.make_label(
		"经验 %s  ·  软上限 %.0f（硬上限 %.0f） ·  倍率 ×%.2f" % [xp_str, soft_cap, hard_cap, lrate],
		11, Color(0.76, 0.90, 0.72) if lrate > 0.05 else Color(0.95, 0.56, 0.44)
	))

	var desc_l: Label = UITheme.make_label(String(sdef.get("desc_zh", "")), 12, UITheme.TEXT_MAIN)
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hvb.add_child(desc_l)

	var train_l: Label = UITheme.make_label("成长途径：" + String(sdef.get("train_hint_zh", "")), 11, UITheme.TEXT_DIM)
	train_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hvb.add_child(train_l)

	var prov: Dictionary = SkillSystem.get_active_skill_provider(_campaign.player, sid)
	var prov_mode: String = String(prov.get("mode", "highest"))
	var prov_hero: CampaignHero = prov.get("hero", null) as CampaignHero
	var prov_text: String = ""
	var prov_col: Color = Color(0.68, 0.90, 0.66)
	if prov_mode == "personal":
		prov_text = "生效规则：仅影响当前角色个人战力，与队友互不叠加。"
		prov_col = UITheme.TEXT_DIM
	elif prov_mode == "role":
		var rname: String = String(prov.get("role_name_zh", "职务"))
		var hname_p: String = prov_hero.name_zh if prov_hero != null else "无"
		var hlv_p: int = prov_hero.get_skill(sid) if prov_hero != null else 0
		var is_cur_p: bool = (prov_hero != null and prov_hero.id == h.id)
		prov_text = "战团生效：仅由「%s」任职者提供（当前：%s Lv.%d%s），多人同技能与专精不叠加。" % [
			rname, hname_p, hlv_p, " · 本人" if is_cur_p else ""
		]
		prov_col = Color(0.66, 0.92, 0.66) if is_cur_p else Color(0.95, 0.78, 0.44)
	else:
		var hname_b: String = prov_hero.name_zh if prov_hero != null else "无"
		var hlv_b: int = prov_hero.get_skill(sid) if prov_hero != null else 0
		var is_cur_b: bool = (prov_hero != null and prov_hero.id == h.id)
		prov_text = "战团生效：仅取队内最高者（当前：%s Lv.%d%s），多人同技能与专精不叠加。" % [
			hname_b, hlv_b, " · 本人" if is_cur_b else ""
		]
		prov_col = Color(0.66, 0.92, 0.66) if is_cur_b else Color(0.95, 0.78, 0.44)
	var prov_l: Label = UITheme.make_label(prov_text, 11, prov_col)
	prov_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hvb.add_child(prov_l)

	# 3 Milestone Perk Tiers (Lv.25 / Lv.50 / Lv.75, 2 choices each)
	var perks_tbl: Dictionary = sdef.get("perks", {}) as Dictionary
	for tier in SkillSystem.PERK_TIERS:
		var opts: Array = perks_tbl.get(str(tier), []) as Array
		if opts.is_empty():
			continue
		var chosen_id: String = h.get_selected_perk(sid, tier)
		var unlocked: bool = slv >= tier
		var tier_status: String = "已选定" if not chosen_id.is_empty() else ("★ 已解锁 · 二选一" if unlocked else "需 Lv.%d 解锁" % tier)
		var tier_col: Color = UITheme.GOLD if not chosen_id.is_empty() else (Color(0.58, 0.96, 0.56) if unlocked else UITheme.TEXT_DIM)
		_detail_vbox.add_child(UITheme.make_label("Lv.%d 专精 — %s" % [tier, tier_status], 12, tier_col))

		var row_hb: HBoxContainer = HBoxContainer.new()
		row_hb.add_theme_constant_override("separation", 8)
		_detail_vbox.add_child(row_hb)

		for opt_var in opts:
			var pdef: Dictionary = opt_var as Dictionary
			var pid: String = String(pdef.get("id", ""))
			var pname: String = String(pdef.get("name_zh", pid))
			var pdesc: String = String(pdef.get("desc_zh", ""))
			var is_picked: bool = (chosen_id == pid)
			var is_locked_out: bool = (not chosen_id.is_empty() and not is_picked)

			var pcard: PanelContainer = PanelContainer.new()
			pcard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var pborder: Color = UITheme.GOLD if is_picked else (Color(0.54, 0.94, 0.56) if (unlocked and chosen_id.is_empty()) else UITheme.BORDER_MUTED)
			var pbg: Color = Color(0.24, 0.195, 0.125, 0.96) if is_picked else (UITheme.BG_ROW if not is_locked_out else Color(0.11, 0.095, 0.082, 0.78))
			var pacc: Color = UITheme.GOLD if is_picked else (Color(0.54, 0.94, 0.56) if (unlocked and chosen_id.is_empty()) else Color(0.0, 0.0, 0.0, 0.0))
			pcard.add_theme_stylebox_override("panel", UITheme.make_card_style(pbg, pborder, 2 if is_picked else 1, 9.0, 7.0, pacc, 3.5))
			row_hb.add_child(pcard)

			var pvb: VBoxContainer = VBoxContainer.new()
			pvb.add_theme_constant_override("separation", 4)
			pcard.add_child(pvb)

			pvb.add_child(UITheme.make_label(
				("%s ✓" % pname) if is_picked else pname,
				13, UITheme.GOLD if is_picked else (UITheme.TEXT_DIM if is_locked_out or not unlocked else UITheme.TEXT_MAIN)
			))
			var pd_lbl: Label = UITheme.make_label(pdesc, 11, UITheme.TEXT_DIM if is_locked_out else UITheme.TEXT_MAIN)
			pd_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			pd_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
			pvb.add_child(pd_lbl)

			if unlocked and chosen_id.is_empty():
				var hid_c: String = h.id
				var sid_c: String = sid
				var tier_c: int = tier
				var pid_c: String = pid
				var btn_pick: Button = UITheme.make_button("选择此专精", Vector2(0.0, 30.0), 12)
				UITheme.apply_button_plaque(btn_pick, Color(0.86, 1.06, 0.82, 0.98), Color(0.52, 0.86, 0.50), 10.0, 4.0)
				btn_pick.add_theme_color_override("font_color", Color(0.84, 1.0, 0.80))
				btn_pick.pressed.connect(func() -> void:
					var res: Dictionary = _campaign.select_hero_perk(hid_c, sid_c, tier_c, pid_c)
					if bool(res.get("ok", false)):
						var hname: String = String(res["hero_name_zh"])
						_push_session_undo(hid_c, {
							"kind": "perk",
							"hero_id": hid_c,
							"skill_id": sid_c,
							"tier": tier_c,
							"perk_id": pid_c,
							"hero_name_zh": hname,
							"label_zh": "专精·%s" % pname,
						})
						_set_feedback("%s 选定了专精「%s」。" % [hname, pname])
						character_changed.emit()
						_refresh()
				)
				btn_pick.set_meta("anchor_id", "character.perk_pick:%s" % pid)
				pvb.add_child(btn_pick)
