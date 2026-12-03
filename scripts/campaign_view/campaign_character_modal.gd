class_name CampaignCharacterModal
extends Control
## Bannerlord-inspired Character Sheet, 6-Attribute x 12-Skill Matrix, Focus Allocation,
## 3-Tier Milestone Perk Picker (Lv.25/50/75), and Party Role Assignment modal (Hotkey C).

signal closed()
signal character_changed()
signal open_party_requested()

var _campaign: CampaignWorld = null
var _unit_textures: Dictionary = {}
var _selected_hero_id: String = ""
var _selected_skill_id: String = "prowess"

var _modal_panel: PanelContainer
var _lbl_summary: Label
var _lbl_feedback: Label
var _hero_list_vbox: VBoxContainer
var _roles_vbox: VBoxContainer
var _skills_vbox: VBoxContainer
var _detail_vbox: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_modal(campaign: CampaignWorld, unit_textures: Dictionary, focus_hero_id: String = "") -> void:
	_campaign = campaign
	_unit_textures = unit_textures
	_lbl_feedback.text = ""
	if not focus_hero_id.is_empty():
		_selected_hero_id = focus_hero_id
	elif _selected_hero_id.is_empty() and campaign != null and campaign.player != null:
		var ph: CampaignHero = campaign.player.get_player_hero()
		_selected_hero_id = ph.id if ph != null else ""
	if _modal_panel != null and is_inside_tree():
		var vp: Vector2 = get_viewport().get_visible_rect().size
		_modal_panel.custom_minimum_size = Vector2(minf(1320.0, maxf(920.0, vp.x - 32.0)), minf(740.0, maxf(580.0, vp.y - 32.0)))
	_refresh()
	visible = true


func close_modal() -> void:
	visible = false
	closed.emit()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.03, 0.03, 0.74)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	_modal_panel = modal
	modal.custom_minimum_size = Vector2(1320.0, 740.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 6, 14.0, 12.0))
	center.add_child(modal)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 8)
	modal.add_child(main_vb)

	# Header
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	main_vb.add_child(header)
	var title: Label = UITheme.make_label("角色属性 · 十二技能树与战团职务", 22, UITheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var btn_party: Button = UITheme.make_button("部队与行囊 (P)", Vector2(138.0, 34.0), 13)
	btn_party.add_theme_color_override("font_color", UITheme.GOLD)
	btn_party.pressed.connect(func() -> void:
		visible = false
		open_party_requested.emit()
	)
	header.add_child(btn_party)

	var btn_close: Button = UITheme.make_button("关闭 (C / Esc)", Vector2(132.0, 34.0), 13)
	btn_close.pressed.connect(close_modal)
	header.add_child(btn_close)

	_lbl_summary = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	main_vb.add_child(_lbl_summary)

	_lbl_feedback = UITheme.make_label("", 13, Color(0.96, 0.84, 0.36))
	main_vb.add_child(_lbl_feedback)

	main_vb.add_child(HSeparator.new())

	# 3-Column body: Left (Heroes + Party Roles), Center (6 Attributes x 12 Skills), Right (Selected Skill & Perks)
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	main_vb.add_child(cols)

	# Left Column
	var left_vb: VBoxContainer = VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_stretch_ratio = 0.92
	left_vb.add_theme_constant_override("separation", 6)
	cols.add_child(left_vb)

	left_vb.add_child(UITheme.make_label("★ 英雄名单（主角与同伴）", 14, UITheme.GOLD))
	var h_scroll: ScrollContainer = ScrollContainer.new()
	h_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	h_scroll.size_flags_stretch_ratio = 1.1
	left_vb.add_child(h_scroll)
	_hero_list_vbox = VBoxContainer.new()
	_hero_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_list_vbox.add_theme_constant_override("separation", 5)
	h_scroll.add_child(_hero_list_vbox)

	left_vb.add_child(HSeparator.new())
	left_vb.add_child(UITheme.make_label("战团职务任命（对应同伴技能生效）", 14, UITheme.GOLD))
	var r_scroll: ScrollContainer = ScrollContainer.new()
	r_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	r_scroll.size_flags_stretch_ratio = 0.95
	left_vb.add_child(r_scroll)
	_roles_vbox = VBoxContainer.new()
	_roles_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roles_vbox.add_theme_constant_override("separation", 6)
	r_scroll.add_child(_roles_vbox)

	cols.add_child(VSeparator.new())

	# Center Column
	var center_vb: VBoxContainer = VBoxContainer.new()
	center_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_vb.size_flags_stretch_ratio = 1.65
	center_vb.add_theme_constant_override("separation", 6)
	cols.add_child(center_vb)
	center_vb.add_child(UITheme.make_label("六大属性与十二项技能（点击技能查看并选择 Lv.25 / 50 / 75 专精）", 14, UITheme.GOLD))

	var s_scroll: ScrollContainer = ScrollContainer.new()
	s_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center_vb.add_child(s_scroll)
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
	right_vb.add_child(UITheme.make_label("技能详情与里程碑专精", 14, UITheme.GOLD))

	var d_scroll: ScrollContainer = ScrollContainer.new()
	d_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(d_scroll)
	_detail_vbox = VBoxContainer.new()
	_detail_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_vbox.add_theme_constant_override("separation", 8)
	d_scroll.add_child(_detail_vbox)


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
		_lbl_summary.text = "当前暂无可用英雄。"
		return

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
			rel_suffix = "   |   " + " · ".join(rp)
	_lbl_summary.text = (
		"当前角色：%s（%s） Lv.%d [%s]   |   可用属性点：%d（每3级+1）   |   可用专注点：%d（每级+1）   |   待选专精：%d   |   "
		+ "个人战力：血%.0f · 甲%.0f · 攻%.0f · 顺劈+%d%s"
	) % [
		sel_hero.name_zh, sel_hero.title_zh, sel_hero.level, xp_s,
		sel_hero.attribute_points, sel_hero.focus_points, unclaimed,
		sel_hero.get_computed_max_hp(_campaign.hero_rules),
		sel_hero.get_computed_armor(_campaign.hero_rules),
		sel_hero.get_computed_attack(_campaign.hero_rules),
		sel_hero.get_cleave_targets(_campaign.hero_rules),
		rel_suffix,
	]

	_build_hero_selector(living, sel_hero)
	_build_party_roles(p, living)
	_build_attribute_skill_matrix(sel_hero)
	_build_skill_detail_and_perks(sel_hero)


func _build_hero_selector(living: Array[CampaignHero], sel_hero: CampaignHero) -> void:
	for h in living:
		var is_sel: bool = (h.id == sel_hero.id)
		var pending: bool = h.has_unspent_points(_campaign.skill_data)
		var border_c: Color = UITheme.GOLD if is_sel else (Color(0.54, 0.94, 0.56) if pending else UITheme.BORDER_MUTED)
		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_panel_style(
			Color(0.22, 0.18, 0.13, 0.96) if is_sel else UITheme.BG_ROW,
			border_c, 2 if is_sel else 1, 5, 7.0, 5.0
		))
		_hero_list_vbox.add_child(card)

		var hb: HBoxContainer = HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		card.add_child(hb)

		var thumb: TextureRect = TextureRect.new()
		thumb.custom_minimum_size = Vector2(34.0, 34.0)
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
			badge += " 技!%d" % up_p
		vb.add_child(UITheme.make_label(
			"%s%s Lv.%d" % ["★ " if h.is_player else "", h.name_zh, h.level],
			12, UITheme.GOLD if h.is_player else UITheme.TEXT_MAIN
		))
		vb.add_child(UITheme.make_label(
			badge.strip_edges() if not badge.is_empty() else h.get_top_skills_summary(_campaign.skill_data, 2),
			10, Color(0.58, 0.96, 0.56) if pending else UITheme.TEXT_DIM
		))

		var hid_cap: String = h.id
		var btn_pick: Button = UITheme.make_button("查看" if not is_sel else "当前", Vector2(46.0, 28.0), 11)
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
		row.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 4, 7.0, 5.0))
		_roles_vbox.add_child(row)

		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 3)
		row.add_child(vb)

		var top_hb: HBoxContainer = HBoxContainer.new()
		vb.add_child(top_hb)
		var lbl_r: Label = UITheme.make_label("%s（%s %d级）" % [rname, sk_name, holder_lv], 12, UITheme.GOLD)
		lbl_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_hb.add_child(lbl_r)

		var opt: OptionButton = OptionButton.new()
		opt.focus_mode = Control.FOCUS_NONE
		opt.add_theme_font_size_override("font_size", 11)
		var ids: Array[String] = [""]
		var ph_lv: int = ph.get_skill(sk_id) if ph != null else 0
		opt.add_item("默认：主角兼任 (%s%d)" % [sk_name, ph_lv])
		var assigned_id: String = String(p.party_roles.get(rid, ""))
		var sel_idx: int = 0
		for h in living:
			if h.is_player:
				continue
			ids.append(h.id)
			opt.add_item("%s (%s%d)" % [h.name_zh, sk_name, h.get_skill(sk_id)])
			if h.id == assigned_id:
				sel_idx = ids.size() - 1
		opt.selected = sel_idx
		var rid_cap: String = rid
		var ids_cap: Array[String] = ids
		opt.item_selected.connect(func(idx: int) -> void:
			if idx >= 0 and idx < ids_cap.size():
				var res: Dictionary = _campaign.assign_party_role(rid_cap, ids_cap[idx])
				if bool(res.get("ok", false)):
					_lbl_feedback.text = "已任命 %s 担任战团「%s」！" % [String(res["holder_name_zh"]), String(res["role_name_zh"])]
					character_changed.emit()
					_refresh()
		)
		vb.add_child(opt)


func _build_attribute_skill_matrix(h: CampaignHero) -> void:
	var srules: Dictionary = _campaign.skill_rules
	for a_var in (_campaign.skill_data.get("attributes", []) as Array):
		var adef: Dictionary = a_var as Dictionary
		var aid: String = String(adef.get("id", ""))
		var aname: String = String(adef.get("name_zh", aid))
		var aval: int = h.get_attribute(aid)

		var card: PanelContainer = PanelContainer.new()
		card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 9.0, 6.0))
		_skills_vbox.add_child(card)

		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 5)
		card.add_child(vb)

		# Attribute Header Row
		var ahb: HBoxContainer = HBoxContainer.new()
		ahb.add_theme_constant_override("separation", 8)
		vb.add_child(ahb)

		var albl: Label = UITheme.make_label("【%s】 %d / 10" % [aname, aval], 14, UITheme.GOLD)
		ahb.add_child(albl)
		var adesc: Label = UITheme.make_label(String(adef.get("desc_zh", "")), 11, UITheme.TEXT_DIM)
		adesc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		adesc.clip_text = true
		ahb.add_child(adesc)

		if h.attribute_points > 0 and aval < 10:
			var aid_cap: String = aid
			var hid_cap: String = h.id
			var btn_a: Button = UITheme.make_button("+1 属性", Vector2(76.0, 25.0), 11)
			btn_a.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56))
			btn_a.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.spend_hero_attribute_point(hid_cap, aid_cap)
				if bool(res.get("ok", false)):
					_lbl_feedback.text = "%s 的「%s」提升 +1！" % [String(res["hero_name_zh"]), String(res["attr_name_zh"])]
					character_changed.emit()
					_refresh()
			)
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
	var bcol: Color = UITheme.GOLD if is_sel else (Color(0.54, 0.94, 0.56) if unclaimed_here else Color(0.32, 0.27, 0.20, 0.85))
	row.add_theme_stylebox_override("panel", UITheme.make_panel_style(
		Color(0.24, 0.19, 0.14, 0.96) if is_sel else UITheme.BG_ROW,
		bcol, 2 if (is_sel or unclaimed_here) else 1, 4, 8.0, 5.0
	))
	parent.add_child(row)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	row.add_child(hb)

	var sid_cap: String = sid
	var btn_name: Button = UITheme.make_button(
		"%s%s %d" % ["★ " if unclaimed_here else "", sname, slv],
		Vector2(106.0, 28.0), 12
	)
	btn_name.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56) if unclaimed_here else (UITheme.GOLD if is_sel else UITheme.TEXT_MAIN))
	btn_name.pressed.connect(func() -> void:
		_selected_skill_id = sid_cap
		_refresh()
	)
	hb.add_child(btn_name)

	# Visual skill progress bar (0..100) + soft cap/rate readout
	var bar_vb: VBoxContainer = VBoxContainer.new()
	bar_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_vb.add_theme_constant_override("separation", 2)
	hb.add_child(bar_vb)

	var pb: ProgressBar = ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 100.0
	pb.value = float(slv)
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0.0, 10.0)
	pb.add_theme_stylebox_override("background", UITheme.make_bar_bg())
	var fill_col: Color = Color(0.52, 0.82, 0.44) if lrate >= 1.5 else (Color(0.84, 0.72, 0.36) if lrate > 0.05 else Color(0.60, 0.42, 0.36))
	pb.add_theme_stylebox_override("fill", UITheme.make_bar_fill(fill_col))
	bar_vb.add_child(pb)

	var rate_txt: String = "×%.1f" % lrate if lrate > 0.01 else "已达上限"
	bar_vb.add_child(UITheme.make_label(
		"软上限 %.0f · 学习倍率 %s%s" % [soft_cap, rate_txt, " · 有待选专精!" if unclaimed_here else ""],
		10, Color(0.58, 0.96, 0.56) if unclaimed_here else UITheme.TEXT_DIM
	))

	# Focus pips (0..5)
	var pips: String = ""
	for pi in range(5):
		pips += "◆" if pi < foc else "◇"
	var lbl_foc: Label = UITheme.make_label(pips, 12, UITheme.GOLD if foc > 0 else UITheme.TEXT_DIM)
	lbl_foc.custom_minimum_size = Vector2(68.0, 0.0)
	lbl_foc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hb.add_child(lbl_foc)

	var hid_cap: String = h.id
	var btn_foc: Button = UITheme.make_button("+专注", Vector2(56.0, 26.0), 11)
	btn_foc.disabled = (h.focus_points <= 0 or foc >= 5)
	if not btn_foc.disabled:
		btn_foc.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56))
	btn_foc.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.spend_hero_focus_point(hid_cap, sid_cap)
		if bool(res.get("ok", false)):
			_lbl_feedback.text = "%s 在「%s」投入了 1 点专注！" % [String(res["hero_name_zh"]), String(res["skill_name_zh"])]
			character_changed.emit()
			_refresh()
	)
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
	head_card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD, 1, 5, 10.0, 8.0))
	_detail_vbox.add_child(head_card)

	var hvb: VBoxContainer = VBoxContainer.new()
	hvb.add_theme_constant_override("separation", 4)
	head_card.add_child(hvb)

	hvb.add_child(UITheme.make_label(
		"%s  Lv.%d / 100（归属：%s %d · 专注 %d/5）" % [
			String(sdef.get("name_zh", sid)), slv, String(adef.get("name_zh", aid)), aval, foc
		],
		15, UITheme.GOLD
	))
	var xp_str: String = "已满级" if req_xp <= 0.0 else "%.0f / %.0f XP" % [cur_xp, req_xp]
	hvb.add_child(UITheme.make_label(
		"当前经验：%s   |   学习软上限：%.0f（硬上限 %.0f）   |   学习倍率：×%.2f" % [xp_str, soft_cap, hard_cap, lrate],
		11, Color(0.76, 0.90, 0.72) if lrate > 0.05 else Color(0.95, 0.56, 0.44)
	))

	var desc_l: Label = UITheme.make_label(String(sdef.get("desc_zh", "")), 12, UITheme.TEXT_MAIN)
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hvb.add_child(desc_l)

	var train_l: Label = UITheme.make_label("实战成长途径：" + String(sdef.get("train_hint_zh", "")), 11, UITheme.TEXT_DIM)
	train_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hvb.add_child(train_l)

	# 3 Milestone Perk Tiers (Lv.25 / Lv.50 / Lv.75, 2 choices each)
	var perks_tbl: Dictionary = sdef.get("perks", {}) as Dictionary
	for tier in SkillSystem.PERK_TIERS:
		var opts: Array = perks_tbl.get(str(tier), []) as Array
		if opts.is_empty():
			continue
		var chosen_id: String = h.get_selected_perk(sid, tier)
		var unlocked: bool = slv >= tier
		var tier_status: String = "已选定" if not chosen_id.is_empty() else ("★ 已解锁！二选一" if unlocked else "需技能达到 %d 级解锁" % tier)
		var tier_col: Color = UITheme.GOLD if not chosen_id.is_empty() else (Color(0.58, 0.96, 0.56) if unlocked else UITheme.TEXT_DIM)
		_detail_vbox.add_child(UITheme.make_label("Lv.%d 里程碑专精 — %s" % [tier, tier_status], 13, tier_col))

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
			var pbg: Color = Color(0.24, 0.20, 0.13, 0.96) if is_picked else (UITheme.BG_ROW if not is_locked_out else Color(0.11, 0.10, 0.09, 0.80))
			pcard.add_theme_stylebox_override("panel", UITheme.make_panel_style(pbg, pborder, 2 if is_picked else 1, 5, 8.0, 6.0))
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
				var btn_pick: Button = UITheme.make_button("选择此专精", Vector2(0.0, 28.0), 11)
				btn_pick.add_theme_color_override("font_color", Color(0.58, 0.96, 0.56))
				btn_pick.pressed.connect(func() -> void:
					var res: Dictionary = _campaign.select_hero_perk(hid_c, sid_c, tier_c, pid_c)
					if bool(res.get("ok", false)):
						_lbl_feedback.text = "%s 习得了专精「%s」！" % [String(res["hero_name_zh"]), pname]
						character_changed.emit()
						_refresh()
				)
				pvb.add_child(btn_pick)
