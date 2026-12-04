class_name CampaignSettlementEconomyPanel
extends RefCounted
## Builds the construction and business tabs within the settlement modal.

static func build_construction(parent: VBoxContainer, world: CampaignWorld, fief: CampaignSettlement, on_action: Callable) -> void:
	var economy: CampaignFiefEconomy = world.fief_economy
	var stats: String = "繁荣度 %.2f  ·  每周税收 %d 第纳尔  ·  待办工程 %d 项" % [
		fief.prosperity, economy.fief_tax(world, fief), fief.building_queue.size()
	]
	if fief.kind != "village":
		stats += "  ·  驻军 %d/%d" % [fief.get_garrison_total(), world.garrison.capacity(world, fief)]
	parent.add_child(UITheme.make_label(stats, 16, UITheme.GOLD))
	var paused: bool = world.is_settlement_raided(fief) or not world.sieges.get_for_settlement(fief.id).is_empty()
	parent.add_child(UITheme.make_label("围城或劫掠期间，工程暂停。" if paused else "费用在下单时支付；工程按顺序施工，同一时间只建一项。", 14, UITheme.TEXT_DIM))
	var rows: VBoxContainer = _scroll_rows(parent)
	for id: String in economy.buildings:
		var spec: Dictionary = economy.buildings[id]
		if not (spec["kinds"] as Array).has(fief.kind):
			continue
		var title: String = String(spec["name_zh"])
		var detail: String = _building_effects(spec["effects"])
		var row: HBoxContainer = _row(rows, title, detail)
		if fief.completed_buildings.has(id):
			_status(row, "已完工", UITheme.ACCENT_GOOD)
			continue
		var pos: int = 0
		for index in range(fief.building_queue.size()):
			var order: Dictionary = fief.building_queue[index]
			if order["building_id"] == id:
				pos = index + 1
				var status: String = "待开工 · 第 %d 项" % pos
				if pos == 1:
					status = "%s · 剩 %d 天" % ["暂停" if paused else "施工中", int(order["days_left"])]
				_status(row, status, UITheme.GOLD)
				break
		if pos > 0:
			continue
		var check: Dictionary = economy.building_check(world, fief, id)
		var price: String = "%d 第纳尔 · %d 天" % [int(spec["cost"]), int(spec["days"])]
		_action(row, "建设", price, check, func() -> void:
			on_action.call(economy.queue_building(world, fief, id), "%s已加入建造队列。" % title)
		)


static func build_business(parent: VBoxContainer, world: CampaignWorld, town: CampaignSettlement, on_action: Callable) -> void:
	var economy: CampaignFiefEconomy = world.fief_economy
	var rows: VBoxContainer = _scroll_rows(parent)
	rows.add_child(UITheme.make_label("城镇工坊", 18, UITheme.GOLD))
	rows.add_child(UITheme.make_label("每城一间。每周从本地市场购料、销售成品；缺料或无利则停工。", 14, UITheme.TEXT_DIM))
	for id: String in economy.workshops:
		if not town.workshop_id.is_empty() and town.workshop_id != id:
			continue
		var spec: Dictionary = economy.workshops[id]
		var title: String = String(spec["name_zh"])
		var input: String = String(world.item_catalog.get_item(String(spec["input"]))["name_zh"])
		var output: String = String(world.item_catalog.get_item(String(spec["output"]))["name_zh"])
		var preview: Dictionary = economy.workshop_preview(world, town, id)
		var profit: int = int(preview["profit"])
		var detail: String = "%s → %s  ·  %s" % [input, output, ("预计周利 %d" % profit) if profit > 0 else "当前预计停工"]
		if town.workshop_id == id:
			detail += "  ·  上周结算 %d" % town.workshop_last_profit
		var row: HBoxContainer = _row(rows, title, detail)
		if town.workshop_id == id:
			_status(row, "已持有", UITheme.ACCENT_GOOD)
			continue
		var check: Dictionary = economy.workshop_check(world, town, id)
		_action(row, "购置工坊", "%d 第纳尔" % int(spec["cost"]), check, func() -> void:
			on_action.call(economy.buy_workshop(world, town, id), "已购置%s。" % title)
		)
	rows.add_child(HSeparator.new())
	var caravans: Array[CampaignParty] = economy.owned_caravans(world)
	var cfg: Dictionary = economy.caravan_rules(world)
	rows.add_child(UITheme.make_label("你的商队  %d/%d" % [caravans.size(), int(cfg["limit"])], 18, UITheme.GOLD))
	rows.add_child(UITheme.make_label("商队会跨城买卖，赚回周转金后汇来利润；若遭击溃，商队及本金一并损失。", 14, UITheme.TEXT_DIM))
	var launch: HBoxContainer = _row(rows, "组建贸易商队", "%d 名护卫  ·  %d 第纳尔周转金" % [int(cfg["guards"]), int(cfg["working_capital"])])
	_action(launch, "组建商队", "%d 第纳尔" % int(cfg["cost"]), economy.caravan_check(world, town), func() -> void:
		on_action.call(economy.launch_caravan(world, town), "商队已组建，将在备货后出发。")
	)
	for caravan in caravans:
		var from: CampaignSettlement = world.get_settlement(caravan.caravan_origin_id)
		var to: CampaignSettlement = world.get_settlement(caravan.caravan_dest_id)
		var route: String = from.name_zh if from != null else "途中"
		if to != null:
			route += " → " + to.name_zh
		var status: String = "在途"
		match caravan.ai_state:
			"battle": status = "遭遇交战"
			"flee": status = "回避威胁"
			"rest": status = "停靠整备"
		var result: String = "  ·  上一趟贸易盈亏 %+d" % caravan.caravan_last_profit if caravan.caravan_trips_completed > 0 else ""
		_status(_row(rows, caravan.name_zh, route + result), status, UITheme.GOLD)


static func _building_effects(effects: Dictionary) -> String:
	var parts: PackedStringArray = []
	for key: String in effects:
		var amount: float = float(effects[key])
		match key:
			"prosperity_growth": parts.append("每日繁荣度 +%.3f" % amount)
			"tax_mult": parts.append("周税 +%d%%" % roundi(amount * 100.0))
			"garrison_cap": parts.append("驻军上限 +%d" % int(amount))
			"siege_prep_hours_mult": parts.append("敌军围城准备时间 +%d%%" % roundi(amount * 100.0))
			"siege_defender_mult": parts.append("围城自动结算守军战力 +%d%%" % roundi(amount * 100.0))
	return "  ·  ".join(parts)


static func _scroll_rows(parent: VBoxContainer) -> VBoxContainer:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 280.0
	parent.add_child(scroll)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	scroll.add_child(rows)
	return rows


static func _row(rows: VBoxContainer, title: String, detail: String) -> HBoxContainer:
	var card: PanelContainer = PanelContainer.new()
	card.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 12.0, 7.0))
	rows.add_child(card)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	card.add_child(row)
	var summary: VBoxContainer = VBoxContainer.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(summary)
	summary.add_child(UITheme.make_label(title, 17, UITheme.TEXT_MAIN))
	var note: Label = UITheme.make_label(detail, 14, UITheme.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_child(note)
	return row


static func _status(row: HBoxContainer, status: String, color: Color) -> void:
	var label: Label = UITheme.make_label(status, 14, color)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(label)


static func _action(row: HBoxContainer, caption: String, price: String, check: Dictionary, callback: Callable) -> void:
	var details: VBoxContainer = VBoxContainer.new()
	details.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(details)
	details.add_child(UITheme.make_label(price, 14, UITheme.GOLD))
	var allowed: bool = bool(check["ok"])
	if not allowed:
		details.add_child(UITheme.make_label(String(check["reason_zh"]), 12, UITheme.TEXT_DIM))
	var button: Button = UITheme.make_button(caption, Vector2(112.0, 34.0), 14)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.disabled = not allowed
	if allowed:
		button.add_theme_color_override("font_color", UITheme.GOLD)
	button.pressed.connect(callback)
	row.add_child(button)
