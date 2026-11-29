class_name CampaignSettlementModal
extends Control
## Settlement interaction modal for Villages (T1 recruitment), Towns (Market, Loot Sale,
## Prisoner Ransom, Tavern Mercenaries, Rest/Heal, Mercenary Bounties), and Castles.

signal closed()
signal state_changed()
signal rest_started(settlement_id: String)

var _campaign: CampaignWorld = null
var _settlement: CampaignSettlement = null
var _unit_textures: Dictionary = {}

var _lbl_title: Label
var _lbl_subtitle: Label
var _lbl_feedback: Label
var _body_container: VBoxContainer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	_build_ui()


func open_for_settlement(campaign: CampaignWorld, settlement: CampaignSettlement, unit_textures: Dictionary) -> void:
	_campaign = campaign
	_settlement = settlement
	_unit_textures = unit_textures
	_lbl_feedback.text = ""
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
	modal.custom_minimum_size = Vector2(1080.0, 620.0)
	modal.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 3, 6, 16.0, 14.0))
	center.add_child(modal)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	modal.add_child(vb)

	var header: HBoxContainer = HBoxContainer.new()
	vb.add_child(header)
	_lbl_title = UITheme.make_label("定居点", 24, UITheme.GOLD)
	_lbl_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_lbl_title)

	var btn_leave: Button = UITheme.make_button("离开定居点 (Esc)", Vector2(150.0, 36.0), 13)
	btn_leave.pressed.connect(close_modal)
	header.add_child(btn_leave)

	_lbl_subtitle = UITheme.make_label("", 13, UITheme.TEXT_DIM)
	_lbl_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_lbl_subtitle)

	_lbl_feedback = UITheme.make_label("", 13, Color(0.96, 0.84, 0.36))
	vb.add_child(_lbl_feedback)

	vb.add_child(HSeparator.new())

	_body_container = VBoxContainer.new()
	_body_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body_container.add_theme_constant_override("separation", 10)
	vb.add_child(_body_container)


func _refresh() -> void:
	if _campaign == null or _settlement == null:
		return
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	var fdef: Dictionary = _campaign.registry.get_faction(s.faction_id)
	var fname: String = String(fdef.get("name_zh", s.faction_id))
	var kind_zh: String = "大城镇" if s.kind == "town" else ("要塞城堡" if s.kind == "castle" else "村庄")
	var icon: String = "🏰 " if s.kind == "town" else ("🛡 " if s.kind == "castle" else "🏡 ")

	_lbl_title.text = "%s%s（%s · %s）" % [icon, s.name_zh, kind_zh, fname]
	_lbl_subtitle.text = "%s   |   我方第纳尔：%d   ·   兵力：%d/%d（伤 %d）   ·   英雄：%d 人   ·   剩余口粮：%.1f 天" % [
		s.description_zh,
		p.gold,
		p.get_total_troops(), p.get_party_limit(_campaign.rules, _campaign.hero_rules), p.get_wounded_troops(),
		p.get_living_heroes().size(),
		p.get_food_days_remaining(_campaign.rules),
	]

	for ch in _body_container.get_children():
		ch.queue_free()

	if s.kind == "village":
		_build_village_body()
	elif s.kind == "town":
		_build_town_body()
	else:
		_build_castle_body()


func _build_village_body() -> void:
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player
	var udef: Dictionary = _campaign.registry.get_unit(s.recruits_unit_id)

	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD, 2, 6, 16.0, 14.0))
	_body_container.add_child(card)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	card.add_child(hb)

	var thumb: TextureRect = TextureRect.new()
	thumb.custom_minimum_size = Vector2(92.0, 92.0)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	if _unit_textures.has(s.recruits_unit_id):
		thumb.texture = _unit_textures[s.recruits_unit_id] as Texture2D
	hb.add_child(thumb)

	var info_vb: VBoxContainer = VBoxContainer.new()
	info_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_vb.add_theme_constant_override("separation", 6)
	hb.add_child(info_vb)

	info_vb.add_child(UITheme.make_label(
		"招募志愿兵：T1 %s（当前可招：%d / %d 人）" % [
			String(udef.get("name_zh", s.recruits_unit_id)),
			s.recruits_available,
			s.recruits_max,
		],
		18, UITheme.GOLD
	))
	info_vb.add_child(UITheme.make_label(
		"招募费：%d 第纳尔/人   |   周薪：%d 第纳尔/人   |   HP %.0f · 甲 %.0f · 攻 %.0f" % [
			s.recruit_cost,
			int(udef.get("wage", 4)),
			float(udef.get("hp", 72.0)),
			float(udef.get("armor", 6.0)),
			float(udef.get("attack_damage", 13.0)),
		],
		13, UITheme.TEXT_MAIN
	))
	info_vb.add_child(UITheme.make_label(
		"提示：每日村庄都会补充新的志愿兵。通过作战获取经验后可在「部队管理 (P)」沿王国兵种树自由转职进阶。",
		12, UITheme.TEXT_DIM
	))

	var btn_vb: VBoxContainer = VBoxContainer.new()
	btn_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_vb.add_theme_constant_override("separation", 8)
	hb.add_child(btn_vb)

	var btn_r1: Button = UITheme.make_button("招募 1 人（%d 第纳尔）" % s.recruit_cost, Vector2(190.0, 38.0), 14)
	btn_r1.disabled = (s.recruits_available <= 0 or p.gold < s.recruit_cost or p.get_total_troops() >= p.get_party_limit(_campaign.rules))
	btn_r1.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.recruit_from_village(s.id, 1)
		_lbl_feedback.text = ("✅ 招募了 %d 名 %s！" % [int(res["recruited"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", ""))
		state_changed.emit()
		_refresh()
	)
	btn_vb.add_child(btn_r1)

	var max_possible: int = mini(s.recruits_available, mini(maxi(0, p.get_party_limit(_campaign.rules) - p.get_total_troops()), p.gold / maxi(1, s.recruit_cost)))
	var btn_all: Button = UITheme.make_button("全部招募（%d 人 · %d 第纳尔）" % [max_possible, max_possible * s.recruit_cost], Vector2(190.0, 38.0), 13)
	btn_all.disabled = (max_possible <= 0)
	btn_all.add_theme_color_override("font_color", UITheme.GOLD)
	btn_all.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.recruit_from_village(s.id, s.recruits_available)
		_lbl_feedback.text = ("✅ 招募了 %d 名 %s！" % [int(res["recruited"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", ""))
		state_changed.emit()
		_refresh()
	)
	btn_vb.add_child(btn_all)


func _build_town_body() -> void:
	var s: CampaignSettlement = _settlement
	var p: CampaignParty = _campaign.player

	var cols: HBoxContainer = HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 12)
	_body_container.add_child(cols)

	# Column 1: Market (Food + Sell Loot)
	var c1: PanelContainer = PanelContainer.new()
	c1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c1.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 10.0, 10.0))
	cols.add_child(c1)

	var c1_vb: VBoxContainer = VBoxContainer.new()
	c1_vb.add_theme_constant_override("separation", 7)
	c1.add_child(c1_vb)
	c1_vb.add_child(UITheme.make_label("🍞 城镇市场 · 补给与战利品", 15, UITheme.GOLD))

	var loot_val: int = p.get_total_loot_value()
	var btn_sell_loot: Button = UITheme.make_button(
		"💰 出售全部战利品（+%d 第纳尔）" % loot_val if loot_val > 0 else "💰 暂无可出售战利品",
		Vector2(0.0, 38.0), 13
	)
	btn_sell_loot.disabled = (loot_val <= 0)
	if loot_val > 0:
		btn_sell_loot.add_theme_color_override("font_color", UITheme.GOLD)
	btn_sell_loot.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.sell_all_loot_at_town(s.id)
		_lbl_feedback.text = ("💰 售出 %d 件战利品，入账 +%d 第纳尔！" % [int(res["items_sold"]), int(res["gold_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", ""))
		state_changed.emit()
		_refresh()
	)
	c1_vb.add_child(btn_sell_loot)
	c1_vb.add_child(HSeparator.new())
	c1_vb.add_child(UITheme.make_label("购买多种口粮可叠加部队士气加成：", 11, UITheme.TEXT_DIM))

	for item_var in _campaign.food_catalog:
		var spec: Dictionary = item_var as Dictionary
		var fid: String = String(spec.get("id", ""))
		var stock: int = int(s.market_food_stock.get(fid, 0))
		var price: int = s.get_food_price(spec)
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		c1_vb.add_child(row)

		var lbl_f: Label = UITheme.make_label(
			"%s（%.0f份 · 士气+%.1f · 余%d）" % [String(spec.get("name_zh", fid)), float(spec.get("rations", 14.0)), float(spec.get("morale_bonus", 1.0)), stock],
			12, UITheme.TEXT_MAIN
		)
		lbl_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl_f)

		var btn_buy: Button = UITheme.make_button("买 %d金" % price, Vector2(74.0, 28.0), 12)
		btn_buy.disabled = (stock <= 0 or p.gold < price)
		btn_buy.pressed.connect(func() -> void:
			var res: Dictionary = _campaign.buy_food_from_town(s.id, fid, 1)
			_lbl_feedback.text = ("🍞 购入 1 份 %s（-%d 第纳尔）。" % [String(spec.get("name_zh", fid)), int(res["gold_spent"])]) if bool(res.get("ok", false)) else String(res.get("reason", ""))
			state_changed.emit()
			_refresh()
		)
		row.add_child(btn_buy)

	# Column 2: Tavern (Ransom Prisoners, Hire Mercenaries, Rest/Heal)
	var c2: PanelContainer = PanelContainer.new()
	c2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c2.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 10.0, 10.0))
	cols.add_child(c2)

	var c2_vb: VBoxContainer = VBoxContainer.new()
	c2_vb.add_theme_constant_override("separation", 8)
	c2.add_child(c2_vb)
	c2_vb.add_child(UITheme.make_label("🍺 城镇酒馆 · 赎俘、佣兵与休养", 15, UITheme.GOLD))

	var pris_n: int = p.get_total_prisoners()
	var pris_val: int = p.get_total_prisoner_ransom(_campaign.registry, _campaign.rules)
	var btn_ransom: Button = UITheme.make_button(
		"⛓ 赎卖全部俘虏（%d 人 · +%d 第纳尔）" % [pris_n, pris_val] if pris_n > 0 else "⛓ 当前无押解俘虏",
		Vector2(0.0, 36.0), 13
	)
	btn_ransom.disabled = (pris_n <= 0)
	if pris_n > 0:
		btn_ransom.add_theme_color_override("font_color", UITheme.GOLD)
	btn_ransom.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.ransom_all_prisoners_at_town(s.id)
		_lbl_feedback.text = ("⛓ 赎卖 %d 名俘虏，获得 +%d 第纳尔！" % [int(res["prisoners_sold"]), int(res["gold_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", ""))
		state_changed.emit()
		_refresh()
	)
	c2_vb.add_child(btn_ransom)

	var rest_cost: int = int(_campaign.rules.get("town_rest_cost_per_day", 25))
	var needs_rest: bool = (p.get_wounded_troops() > 0 or p.has_any_wounded_hero() or p.morale < 88.0)
	var btn_rest: Button = UITheme.make_button(
		("🛏 旅店休养伤员与英雄（%d 第纳尔/天 · 加速恢复韧性）" % rest_cost) if needs_rest else "🛏 全员士兵与英雄健康（无需休养）",
		Vector2(0.0, 36.0), 12
	)
	btn_rest.disabled = (not needs_rest or p.gold < rest_cost)
	btn_rest.pressed.connect(func() -> void:
		var res: Dictionary = _campaign.start_resting_in_town(s.id)
		if bool(res.get("ok", false)):
			visible = false
			rest_started.emit(s.id)
		else:
			_lbl_feedback.text = String(res.get("reason", ""))
	)
	c2_vb.add_child(btn_rest)

	c2_vb.add_child(HSeparator.new())
	c2_vb.add_child(UITheme.make_label("🌟 酒馆知名同伴（英雄单位 · 可练级加点）：", 13, UITheme.GOLD))
	if s.tavern_companions.is_empty():
		c2_vb.add_child(UITheme.make_label("本城酒馆目前暂无可招募的英雄同伴，可走访其他王国都城。", 11, UITheme.TEXT_DIM))
	else:
		for ch_hero in s.tavern_companions:
			var h_box: PanelContainer = PanelContainer.new()
			h_box.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_ROW, UITheme.BORDER_MUTED, 1, 4, 6.0, 5.0))
			c2_vb.add_child(h_box)
			var h_hb: HBoxContainer = HBoxContainer.new()
			h_hb.add_theme_constant_override("separation", 6)
			h_box.add_child(h_hb)

			var h_vb: VBoxContainer = VBoxContainer.new()
			h_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			h_vb.add_theme_constant_override("separation", 1)
			h_hb.add_child(h_vb)
			h_vb.add_child(UITheme.make_label(
				"%s · %s (Lv.%d · %s)" % [ch_hero.name_zh, ch_hero.title_zh, ch_hero.level, "骑乘" if ch_hero.mounted else "步战"],
				12, UITheme.GOLD
			))
			h_vb.add_child(UITheme.make_label(
				"体%d 武%d 统%d 医%d · 周薪%d金" % [ch_hero.vigor, ch_hero.martial, ch_hero.leadership, ch_hero.medicine, ch_hero.weekly_wage],
				10, UITheme.TEXT_DIM
			))

			var hid_c: String = ch_hero.id
			var btn_hire_h: Button = UITheme.make_button("招募(%d金)" % ch_hero.hire_cost, Vector2(90.0, 30.0), 11)
			btn_hire_h.disabled = (p.gold < ch_hero.hire_cost)
			if not btn_hire_h.disabled:
				btn_hire_h.add_theme_color_override("font_color", Color(0.62, 0.96, 0.62))
			btn_hire_h.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.hire_tavern_companion(s.id, hid_c)
				_lbl_feedback.text = ("🌟 英雄同伴 %s 已加入战团！" % String(res["hero_name_zh"])) if bool(res.get("ok", false)) else String(res.get("reason", ""))
				state_changed.emit()
				_refresh()
			)
			h_hb.add_child(btn_hire_h)

	c2_vb.add_child(HSeparator.new())
	c2_vb.add_child(UITheme.make_label("⚔ 酒馆待雇佣兵：", 13, UITheme.GOLD))
	if s.tavern_mercenaries.is_empty():
		c2_vb.add_child(UITheme.make_label("今日酒馆暂无待雇佣兵，明日再来查看。", 12, UITheme.TEXT_DIM))
	else:
		for i in range(s.tavern_mercenaries.size()):
			var offer: Dictionary = s.tavern_mercenaries[i]
			var uid: String = String(offer.get("unit_id", ""))
			var cnt: int = int(offer.get("count", 0))
			var cost_u: int = int(offer.get("cost_per_unit", 65))
			var udef: Dictionary = _campaign.registry.get_unit(uid)
			var mrow: HBoxContainer = HBoxContainer.new()
			mrow.add_theme_constant_override("separation", 6)
			c2_vb.add_child(mrow)

			var mlbl: Label = UITheme.make_label("T%d %s ×%d" % [int(udef.get("tier", 2)), String(udef.get("name_zh", uid)), cnt], 12, UITheme.TEXT_MAIN)
			mlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			mrow.add_child(mlbl)

			var idx_cap: int = i
			var btn_h1: Button = UITheme.make_button("雇1(%d金)" % cost_u, Vector2(88.0, 28.0), 11)
			btn_h1.disabled = (p.gold < cost_u or p.get_total_troops() >= p.get_party_limit(_campaign.rules, _campaign.hero_rules))
			btn_h1.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.hire_tavern_mercenary(s.id, idx_cap, 1)
				_lbl_feedback.text = ("⚔ 雇佣了 %d 名 %s！" % [int(res["hired"]), String(res["unit_name_zh"])]) if bool(res.get("ok", false)) else String(res.get("reason", ""))
				state_changed.emit()
				_refresh()
			)
			mrow.add_child(btn_h1)

	# Column 3: Mercenary Guild Bounty Contract
	var c3: PanelContainer = PanelContainer.new()
	c3.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c3.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.GOLD, 1, 5, 10.0, 10.0))
	cols.add_child(c3)

	var c3_vb: VBoxContainer = VBoxContainer.new()
	c3_vb.add_theme_constant_override("separation", 8)
	c3.add_child(c3_vb)
	c3_vb.add_child(UITheme.make_label("📜 佣兵行会 · 清剿悬赏令", 15, UITheme.GOLD))

	var ab: Dictionary = _campaign.active_bounty
	if not ab.is_empty():
		var is_issuer: bool = (String(ab.get("issuer_settlement_id", "")) == s.id)
		var done: bool = int(ab.get("progress", 0)) >= int(ab.get("required", 1))
		var binfo: Label = UITheme.make_label(
			"当前进行中悬赏：\n发布城：%s\n清剿目标：%s\n进度：%d / %d\n赏金：%d 第纳尔 + %d 声望" % [
				String(ab.get("issuer_name_zh", "")),
				String(ab.get("target_label_zh", "盗匪")),
				int(ab.get("progress", 0)),
				int(ab.get("required", 2)),
				int(ab.get("reward_gold", 0)),
				int(ab.get("reward_renown", 0)),
			],
			13, UITheme.TEXT_MAIN
		)
		binfo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c3_vb.add_child(binfo)

		if is_issuer and done:
			var btn_claim: Button = UITheme.make_button("🏆 交付悬赏 · 领取赏金！", Vector2(0.0, 42.0), 14)
			btn_claim.add_theme_color_override("font_color", UITheme.GOLD)
			btn_claim.pressed.connect(func() -> void:
				var res: Dictionary = _campaign.turn_in_bounty(s.id)
				_lbl_feedback.text = ("🏆 悬赏交付！获得 +%d 第纳尔，+%d 声望！" % [int(res["gold_earned"]), int(res["renown_earned"])]) if bool(res.get("ok", false)) else String(res.get("reason", ""))
				state_changed.emit()
				_refresh()
			)
			c3_vb.add_child(btn_claim)
		else:
			c3_vb.add_child(UITheme.make_label(
				"已达成！请返回 %s 领取赏金。" % String(ab.get("issuer_name_zh", "")) if done else "在大地图击溃目标区域盗匪即可推进进度。",
				12, UITheme.TEXT_DIM
			))
	elif not s.offered_bounty.is_empty():
		var ob: Dictionary = s.offered_bounty
		var oinfo: Label = UITheme.make_label(
			"城镇长官发布了一份佣兵清剿委托：\n\n目标：击溃 %d 股%s\n报酬：%d 第纳尔 + %d 声望\n\n完成委托可快速积累军费并提升佣兵团声望上限。" % [
				int(ob.get("required", 2)),
				String(ob.get("target_label_zh", "盗匪")),
				int(ob.get("reward_gold", 400)),
				int(ob.get("reward_renown", 14)),
			],
			13, UITheme.TEXT_MAIN
		)
		oinfo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		c3_vb.add_child(oinfo)

		var btn_accept: Button = UITheme.make_button("📜 接取悬赏令", Vector2(0.0, 42.0), 14)
		btn_accept.add_theme_color_override("font_color", UITheme.GOLD)
		btn_accept.pressed.connect(func() -> void:
			var res: Dictionary = _campaign.accept_town_bounty(s.id)
			_lbl_feedback.text = "📜 已接取 %s 的清剿悬赏令！" % s.name_zh if bool(res.get("ok", false)) else String(res.get("reason", ""))
			state_changed.emit()
			_refresh()
		)
		c3_vb.add_child(btn_accept)
	else:
		c3_vb.add_child(UITheme.make_label("今日行会暂无新的悬赏委托，次日将刷新。", 12, UITheme.TEXT_DIM))


func _build_castle_body() -> void:
	var s: CampaignSettlement = _settlement
	var fdef: Dictionary = _campaign.registry.get_faction(s.faction_id)
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 2, 6, 16.0, 14.0))
	_body_container.add_child(card)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	card.add_child(vb)
	vb.add_child(UITheme.make_label("🛡 军事要塞 — %s" % s.name_zh, 18, UITheme.GOLD))
	var desc: Label = UITheme.make_label(
		"所属势力：%s\n\n%s\n\n目前你的佣兵团尚未宣誓效忠王国或攻打城堡。请先通过清剿盗匪、完成城镇悬赏、扩充高阶精锐战团来积累声望与军费；后续版本将开放封臣效忠与云梯攻城夺堡。" % [
			String(fdef.get("name_zh", s.faction_id)),
			String(fdef.get("description_zh", "")),
		],
		14, UITheme.TEXT_MAIN
	)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(desc)
