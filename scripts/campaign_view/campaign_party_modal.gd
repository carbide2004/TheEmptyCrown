class_name CampaignPartyModal
extends Control
## Mount & Blade-style Party Management, Branching Troop Upgrade Tree, Prisoner Roster,
## and Unified 3-Category Strategic Inventory (Food / Trade Goods / Mounts & Pack Animals) modal.

signal closed()
signal party_changed()
signal open_character_requested(hero_id: String)
signal encyclopedia_requested(entry_key: String)

var _campaign: CampaignWorld = null
var _unit_textures: Dictionary = {}
var _inv_filter_cat: String = "all" # "all" | "food" | "trade" | "mount"
var _dismiss_armed_hero_id: String = ""

var _modal_panel: PanelContainer
var _lbl_summary: Label
var _color_buttons: Dictionary = {}
var _lbl_banner_color: Label
var _lbl_feedback: Label
var _heroes_vbox: VBoxContainer
var _troops_vbox: VBoxContainer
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
	_lbl_feedback.text = ""
	if _modal_panel != null and is_inside_tree():
		var vp: Vector2 = get_viewport().get_visible_rect().size
		_modal_panel.custom_minimum_size = Vector2(minf(1240.0, maxf(880.0, vp.x - 36.0)), minf(710.0, maxf(560.0, vp.y - 36.0)))
	_refresh()
	visible = true


func close_modal() -> void:
	visible = false
	closed.emit()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.04, 0.03, 0.03, 0.72)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var modal: PanelContainer = PanelContainer.new()
	_modal_panel = modal
	modal.custom_minimum_size = Vector2(1240.0, 710.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 6, 14.0, 12.0))
	center.add_child(modal)

	var main_vb: VBoxContainer = VBoxContainer.new()
	main_vb.add_theme_constant_override("separation", 9)
	modal.add_child(main_vb)

	# Header
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	main_vb.add_child(header)
	var title: Label = UITheme.make_label("佣兵战团管理 · 兵种进阶与战略行囊", 22, UITheme.GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var btn_char: Button = UITheme.make_button("角色与技能树 (C)", Vector2(148.0, 34.0), 13)
	btn_char.add_theme_color_override("font_color", UITheme.GOLD)
	btn_char.pressed.connect(func() -> void:
		visible = false
		open_character_requested.emit("")
	)
	header.add_child(btn_char)

	var btn_close: Button = UITheme.make_button("关闭 (P / Esc)", Vector2(130.0, 34.0), 13)
	btn_close.pressed.connect(close_modal)
	header.add_child(btn_close)

	_lbl_summary = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	main_vb.add_child(_lbl_summary)

	var banner_row: HBoxContainer = HBoxContainer.new()
	banner_row.add_theme_constant_override("separation", 6)
	main_vb.add_child(banner_row)
	banner_row.add_child(UITheme.make_label("战团旗色：", 13, UITheme.GOLD))
	_color_buttons.clear()
	for entry: Dictionary in BattleSetup.HERALDRY_PALETTE:
		var hex_str: String = String(entry["hex"])
		var name_zh: String = String(entry["name_zh"])
		var sw_btn: Button = UITheme.make_button("", Vector2(30.0, 24.0), 11)
		sw_btn.name = "PartyColorSwatch_" + hex_str.substr(1)
		sw_btn.tooltip_text = "切换战团旗帜色：%s (%s)" % [name_zh, hex_str]
		var hex_cap: String = hex_str
		sw_btn.pressed.connect(func() -> void: _on_select_banner_color(hex_cap))
		banner_row.add_child(sw_btn)
		_color_buttons[hex_str] = sw_btn
	_lbl_banner_color = UITheme.make_label("", 12, UITheme.TEXT_MAIN)
	_lbl_banner_color.custom_minimum_size = Vector2(72.0, 0.0)
	banner_row.add_child(_lbl_banner_color)

	_lbl_feedback = UITheme.make_label("", 13, Color(0.96, 0.82, 0.36))
	_lbl_feedback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	banner_row.add_child(_lbl_feedback)

	main_vb.add_child(HSeparator.new())

	# Two columns: Left = Heroes & Troops/Upgrades, Right = Strategic Inventory (3 Categories) + Prisoners/Bounty
	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	main_vb.add_child(cols)

	# Left column
	var left_vb: VBoxContainer = VBoxContainer.new()
	left_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vb.size_flags_stretch_ratio = 1.65
	left_vb.add_theme_constant_override("separation", 6)
	cols.add_child(left_vb)

	left_vb.add_child(UITheme.make_label("★ 演义英雄 · 主角与酒馆同伴（点「技能树」分配属性/专注/专精与战团职务）", 14, UITheme.GOLD))
	var hero_scroll: ScrollContainer = ScrollContainer.new()
	hero_scroll.custom_minimum_size = Vector2(0.0, 165.0)
	left_vb.add_child(hero_scroll)
	_heroes_vbox = VBoxContainer.new()
	_heroes_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heroes_vbox.add_theme_constant_override("separation", 6)
	hero_scroll.add_child(_heroes_vbox)

	left_vb.add_child(HSeparator.new())
	left_vb.add_child(UITheme.make_label("常规部曲与分支进阶（点击 +1 · Shift+点击 +5 · Ctrl+点击 全部 · 骑兵不限战马但费饷更高）", 14, UITheme.GOLD))
	var troop_scroll: ScrollContainer = ScrollContainer.new()
	troop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_vb.add_child(troop_scroll)

	_troops_vbox = VBoxContainer.new()
	_troops_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_troops_vbox.add_theme_constant_override("separation", 6)
	troop_scroll.add_child(_troops_vbox)

	cols.add_child(VSeparator.new())

	# Right column
	var right_vb: VBoxContainer = VBoxContainer.new()
	right_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_vb.size_flags_stretch_ratio = 1.15
	right_vb.add_theme_constant_override("separation", 7)
	cols.add_child(right_vb)

	right_vb.add_child(UITheme.make_label("战略行囊 · 军粮 / 特产 / 坐骑与负重", 14, UITheme.GOLD))
	_inv_tabs_hbox = HBoxContainer.new()
	_inv_tabs_hbox.add_theme_constant_override("separation", 6)
	right_vb.add_child(_inv_tabs_hbox)

	var sup_scroll: ScrollContainer = ScrollContainer.new()
	sup_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sup_scroll.size_flags_stretch_ratio = 1.55
	right_vb.add_child(sup_scroll)
	_supplies_vbox = VBoxContainer.new()
	_supplies_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_supplies_vbox.add_theme_constant_override("separation", 5)
	sup_scroll.add_child(_supplies_vbox)

	right_vb.add_child(HSeparator.new())
	right_vb.add_child(UITheme.make_label("押解俘虏与佣兵悬赏", 14, UITheme.GOLD))
	var pris_scroll: ScrollContainer = ScrollContainer.new()
	pris_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pris_scroll.size_flags_stretch_ratio = 0.85
	right_vb.add_child(pris_scroll)
	_prisoners_vbox = VBoxContainer.new()
	_prisoners_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_prisoners_vbox.add_theme_constant_override("separation", 4)
	pris_scroll.add_child(_prisoners_vbox)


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
	var feat: Dictionary = _campaign.terrain.get_terrain_features(p.pos.x, p.pos.y)
	var spd: float = p.get_map_speed(reg, float(feat["move_speed_mult"]), cat, mods, feat)

	_lbl_summary.text = (
		"战团：%s  |  兵力：%d/%d（伤%d）  |  第纳尔：%d  |  周薪：%d  |  负重：%.0f/%.0f%s  |  行军：%.1f  |  声望：%d  |  士气：%.0f"
	) % [
		p.name_zh,
		p.get_total_troops(), p.get_party_limit(rules, mods), p.get_wounded_troops(),
		p.gold, p.get_weekly_wage(reg, rules, mods),
		used_w, max_w, " [超重!]" if used_w > max_w + 0.01 else "",
		spd, p.renown, p.morale,
	]

	_refresh_banner_color_row()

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

	# Hero rows
	var living_heroes: Array[CampaignHero] = p.get_living_heroes()
	if living_heroes.is_empty():
		_heroes_vbox.add_child(UITheme.make_label("暂无英雄在队。", 13, UITheme.TEXT_DIM))
	else:
		for h in living_heroes:
			_add_hero_row(h)

	# Troop rows
	if p.troops.is_empty():
		_troops_vbox.add_child(UITheme.make_label("当前战团暂无士兵，请前往附近村庄招募！", 14, UITheme.TEXT_DIM))
	else:
		for st in p.troops:
			_add_troop_row(st, mods)

	# Inventory Category Tabs
	var tab_specs: Array[Array] = [
		["all", "全部"],
		["food", "军粮"],
		["trade", "特产"],
		["mount", "坐骑"],
	]
	for ts in tab_specs:
		var tid: String = String(ts[0])
		var active: bool = (_inv_filter_cat == tid)
		var btn_t: Button = UITheme.make_button(String(ts[1]), Vector2(74.0, 26.0), 12)
		if active:
			btn_t.add_theme_color_override("font_color", UITheme.GOLD)
			btn_t.add_theme_stylebox_override("normal", UITheme.make_panel_style(Color(0.28, 0.22, 0.14, 0.96), UITheme.GOLD, 2, 4, 6.0, 3.0))
		btn_t.pressed.connect(func() -> void:
			_inv_filter_cat = tid
			_refresh()
		)
		_inv_tabs_hbox.add_child(btn_t)

	_populate_inventory_panel(p, reg, rules, cat, mods)
	_populate_prisoners_and_bounty(p, reg, rules, mods)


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
	info_card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, Color(0.95, 0.44, 0.36) if over_w else UITheme.BORDER_MUTED, 1, 4, 8.0, 6.0))
	_supplies_vbox.add_child(info_card)
	var ivb: VBoxContainer = VBoxContainer.new()
	ivb.add_theme_constant_override("separation", 3)
	info_card.add_child(ivb)

	ivb.add_child(UITheme.make_label(
		"军粮余量：约 %.1f 天  ·  %d 种军粮（士气 +%.1f）" % [days_left, varieties, food_morale],
		12, Color(0.66, 0.90, 0.62) if days_left >= 4.0 else Color(0.98, 0.48, 0.36)
	))
	ivb.add_child(UITheme.make_label(
		"战团负重：%.0f / %.0f%s" % [used_w, max_w, "  ⚠ 已超重，行军减速！" if over_w else ""],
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
		row.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 4, 8.0, 4.0))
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
	if p.prisoners.is_empty():
		_prisoners_vbox.add_child(UITheme.make_label("暂无俘虏（战胜盗匪后有概率俘获，可至城镇赎卖）。", 12, UITheme.TEXT_DIM))
	else:
		var total_val: int = p.get_total_prisoner_ransom(reg, rules, mods)
		_prisoners_vbox.add_child(UITheme.make_label("押解俘虏：%d / %d（总赎金估价 +%d 金）" % [
			p.get_total_prisoners(), p.get_prisoner_limit(rules, mods), total_val
		], 12, UITheme.GOLD))
		for pr in p.prisoners:
			var uid: String = String(pr.get("unit_id", ""))
			var cnt: int = int(pr.get("count", 0))
			var udef: Dictionary = reg.get_unit(uid)
			var phb: HBoxContainer = HBoxContainer.new()
			phb.add_theme_constant_override("separation", 6)
			_prisoners_vbox.add_child(phb)
			var plbl: Label = UITheme.make_label("  · %s ×%d" % [String(udef.get("name_zh", uid)), cnt], 12, UITheme.TEXT_MAIN)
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
					_lbl_feedback.text = "已招降 %d 名 %s 加入战团（士气 -%.0f）。" % [
						int(res.get("recruited", 0)), String(udef.get("name_zh", uid_cap)), float(res.get("morale_penalty", 0.0))
					]
				else:
					_lbl_feedback.text = String(res.get("reason", "招降失败"))
				party_changed.emit()
				_refresh()
			)
			phb.add_child(btn_rec)

	_prisoners_vbox.add_child(HSeparator.new())
	_prisoners_vbox.add_child(UITheme.make_label("当前佣兵悬赏令：", 13, UITheme.GOLD))
	if _campaign.active_bounty.is_empty():
		_prisoners_vbox.add_child(UITheme.make_label("  尚未接取悬赏（可前往六国任意城镇酒馆接取）", 12, UITheme.TEXT_DIM))
	else:
		var b: Dictionary = _campaign.active_bounty
		var done: bool = int(b.get("progress", 0)) >= int(b.get("required", 1))
		_prisoners_vbox.add_child(UITheme.make_label(
			"  发布城镇：%s  ·  目标：%s（%d / %d）\n  悬赏：%d 第纳尔 + %d 声望%s" % [
				String(b.get("issuer_name_zh", "")),
				String(b.get("target_label_zh", "盗匪")),
				int(b.get("progress", 0)), int(b.get("required", 2)),
				int(b.get("reward_gold", 0)), int(b.get("reward_renown", 0)),
				"\n  ★ 已达成！请返回城镇领取赏金！" if done else "",
			],
			12, Color(0.98, 0.88, 0.42) if done else UITheme.TEXT_MAIN
		))


func _add_hero_row(h: CampaignHero) -> void:
	var hr: Dictionary = _campaign.hero_rules
	var pending: bool = h.has_unspent_points(_campaign.skill_data)
	var row: PanelContainer = PanelContainer.new()
	var border_c: Color = UITheme.GOLD if h.is_player else (Color(0.54, 0.94, 0.56) if pending else UITheme.BORDER_MUTED)
	row.add_theme_stylebox_override("panel", UITheme.make_panel_style(Color(0.15, 0.13, 0.10, 0.96), border_c, 2 if (h.is_player or pending) else 1, 5, 8.0, 5.0))
	_heroes_vbox.add_child(row)

	var top_hb: HBoxContainer = HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 8)
	row.add_child(top_hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(38.0, 38.0)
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
		12, Color(0.78, 0.74, 0.66)
	))

	var hid_cap: String = h.id
	var btn_sk: Button = UITheme.make_button("技能加点!" if pending else "技能树", Vector2(76.0, 28.0), 11)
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
		var btn_dis: Button = UITheme.make_button("确认离队?" if is_armed else "离队", Vector2(72.0 if is_armed else 48.0, 28.0), 11)
		if is_armed:
			btn_dis.add_theme_color_override("font_color", Color(0.98, 0.44, 0.38))
		btn_dis.tooltip_text = "再次点击确认遣散该同伴（将返回其常驻城镇酒馆，需重新雇佣）" if is_armed else "遣散同伴返回酒馆（需二次点击确认）"
		btn_dis.pressed.connect(func() -> void:
			if _dismiss_armed_hero_id != hid_cap:
				_dismiss_armed_hero_id = hid_cap
				_lbl_feedback.text = "再次点击「确认离队?」将遣散 %s 返回其常驻城镇酒馆。" % h.name_zh
				_refresh()
				return
			_dismiss_armed_hero_id = ""
			var res: Dictionary = _campaign.dismiss_companion(hid_cap)
			_lbl_feedback.text = ("已辞别同伴 %s。" % String(res.get("hero_name_zh", ""))) if bool(res.get("ok", false)) else String(res.get("reason", ""))
			party_changed.emit()
			_refresh()
		)
		top_hb.add_child(btn_dis)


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

	var row: PanelContainer = PanelContainer.new()
	row.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 5, 8.0, 6.0))
	_troops_vbox.add_child(row)

	var outer_vb: VBoxContainer = VBoxContainer.new()
	outer_vb.add_theme_constant_override("separation", 5)
	row.add_child(outer_vb)

	var top_hb: HBoxContainer = HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 10)
	outer_vb.add_child(top_hb)

	var strip: ColorRect = ColorRect.new()
	strip.custom_minimum_size = Vector2(6.0, 42.0)
	strip.color = fcol
	top_hb.add_child(strip)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(42.0, 42.0)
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
	info_vb.add_child(UITheme.make_label(title_str, 14, UITheme.TEXT_MAIN))

	var thresholds: Dictionary = rules.get("xp_upgrade_thresholds", {}) as Dictionary
	var xp_req: int = int(thresholds.get(str(tier), 0))
	var upgrades: Array = udef.get("upgrade_to", []) as Array
	var xp_text: String = "满阶精锐" if upgrades.is_empty() else ("经验池：%d XP（每晋升 1 人需 %d XP）" % [xp, xp_req])
	info_vb.add_child(UITheme.make_label(
		"生命 %.0f · 护甲 %.0f · 伤害 %.0f · 周薪 %d金/人  |  %s" % [
			float(udef.get("hp", 80.0)), float(udef.get("armor", 8.0)), float(udef.get("attack_damage", 14.0)),
			eff_wage, xp_text,
		],
		11, UITheme.TEXT_DIM
	))

	if not udef.is_empty():
		var encyclopedia: Button = UITheme.make_button("兵种图鉴", Vector2(82.0, 24.0), 11)
		encyclopedia.name = "TroopEncyclopedia_" + uid
		encyclopedia.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		encyclopedia.pressed.connect(func() -> void: encyclopedia_requested.emit("unit:" + uid))
		top_hb.add_child(encyclopedia)

	# Destructive and rarely needed: a quiet flat button that asks for a second click.
	var btn_dismiss: Button = UITheme.make_button("遣散", Vector2(52.0, 24.0), 11)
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
		p.remove_troops(uid, 1, false)
		_lbl_feedback.text = "已遣散 1 名 %s。" % String(udef.get("name_zh", uid))
		party_changed.emit()
		_refresh()
	)
	top_hb.add_child(btn_dismiss)

	if not upgrades.is_empty():
		var can_up: int = p.get_upgradable_count(uid, reg, rules)
		var up_hb: HBoxContainer = HBoxContainer.new()
		up_hb.add_theme_constant_override("separation", 8)
		outer_vb.add_child(up_hb)

		var badge: Label = UITheme.make_label(
			("⬆ 可进阶 %d 人（Shift×5 / Ctrl全部）：" % can_up) if can_up > 0 else "进阶分支（继续作战或每日操练积累经验）：",
			12, Color(0.54, 0.94, 0.56) if can_up > 0 else UITheme.TEXT_DIM
		)
		up_hb.add_child(badge)

		for target_var in upgrades:
			var target_id: String = String(target_var)
			var tdef: Dictionary = reg.get_unit(target_id)
			var trole: String = String(UITheme.ROLE_LABELS_ZH.get(String(tdef.get("role", "")), ""))
			var gold_cost: int = p.get_upgrade_gold_cost(uid, reg, rules, target_id, mods)
			var tlabel: String = "→ %s [%s] (%d金)" % [String(tdef.get("name_zh", target_id)), trole, gold_cost]
			var btn_up: Button = UITheme.make_button(tlabel, Vector2(205.0, 28.0), 12)
			btn_up.tooltip_text = "左键点击：晋升 1 人（%d 第纳尔）\nShift + 点击：晋升 5 人\nCtrl + 点击：全部晋升" % gold_cost
			btn_up.disabled = (can_up <= 0 or p.gold < gold_cost)
			if not btn_up.disabled:
				btn_up.add_theme_color_override("font_color", Color(0.62, 0.96, 0.62))
			btn_up.pressed.connect(func() -> void:
				var req_count: int = resolve_upgrade_batch_count(
					can_up,
					Input.is_key_pressed(KEY_CTRL),
					Input.is_key_pressed(KEY_SHIFT)
				)
				var res: Dictionary = _campaign.upgrade_player_troop(uid, target_id, req_count)
				if bool(res.get("ok", false)):
					var up_n: int = int(res["upgraded"])
					var prefix: String = "批量晋升" if up_n > 1 else "晋升成功！"
					_lbl_feedback.text = "%s %d 名士兵进阶为 %s（-%d 第纳尔）。" % [prefix, up_n, String(res["to_name_zh"]), int(res["gold_spent"])]
					party_changed.emit()
					_refresh()
				else:
					_lbl_feedback.text = String(res.get("reason", "晋升失败"))
			)
			up_hb.add_child(btn_up)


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
	for k in _color_buttons.keys():
		var k_str: String = String(k)
		var btn: Button = _color_buttons[k] as Button
		UITheme.style_color_swatch(btn, k_str, k_str == cur_hex)
	if _lbl_banner_color != null:
		_lbl_banner_color.text = BattleSetup.get_heraldry_color_name_zh(cur_hex)
		var col: Color = Color.from_string(cur_hex, UITheme.GOLD)
		_lbl_banner_color.add_theme_color_override("font_color", col.lightened(0.35))


func _on_select_banner_color(hex: String) -> void:
	if _campaign == null:
		return
	var res: Dictionary = _campaign.set_player_banner_color(hex)
	if bool(res.get("ok", false)):
		var cname: String = BattleSetup.get_heraldry_color_name_zh(String(res.get("color_hex", hex)))
		var scope_tag: String = "王国与战团旗帜色" if _campaign.diplomacy.player_status == "king" else "战团旗帜色"
		_lbl_feedback.text = "已将%s更改为「%s」。" % [scope_tag, cname]
		_refresh_banner_color_row()
		party_changed.emit()
	else:
		_lbl_feedback.text = String(res.get("reason_zh", "旗帜色修改失败。"))
