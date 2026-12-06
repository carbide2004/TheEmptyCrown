class_name CampaignCrownPanel
extends RefCounted
## Royal decisions inside the campaign's Kingdom modal.


static func build(parent: VBoxContainer, world: CampaignWorld, on_action: Callable) -> void:
	if world.diplomacy.player_status == "king":
		_build_court(parent, world, on_action)
		_build_diplomacy(parent, world, on_action)
	else:
		_build_founding(parent, world, on_action)
	if not world.crown.ending.is_empty():
		var account: VBoxContainer = _card(parent, "终局纪事")
		account.add_child(_label("第 %d 天 · %s" % [int(world.crown.ending["day"]), String(world.crown.ending["title_zh"])]))


static func _build_founding(parent: VBoxContainer, world: CampaignWorld, on_action: Callable) -> void:
	var form: VBoxContainer = _card(parent, "自立建国")
	var check: Dictionary = world.crown.founding_check(world)
	var enabled: bool = bool(check.get("ok", false))
	if not enabled:
		form.add_child(_label(String(check.get("reason_zh", "")), UITheme.TEXT_DIM))
		return
	var liege: String = world.diplomacy.player_liege
	var succession: String = "你直辖的城池与附属村庄将归入新王国。"
	if world.diplomacy.is_kingdom(liege):
		succession += "  %s将立即与你开战。" % String(world.registry.get_faction(liege).get("name_zh", liege))
	form.add_child(_label(succession))
	var row: HBoxContainer = _row(form)
	var cfg: Dictionary = world.crown.data["founding"]
	row.add_child(UITheme.make_label("国号", 15, UITheme.TEXT_MAIN))
	var realm_name: LineEdit = LineEdit.new()
	realm_name.name = "CrownRealmName"
	realm_name.max_length = int(cfg["name_max_length"])
	realm_name.placeholder_text = String(cfg["default_name_zh"])
	realm_name.text = String(cfg["default_name_zh"])
	realm_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	realm_name.add_theme_font_size_override("font_size", 16)
	row.add_child(realm_name)
	row.add_child(UITheme.make_label("旗帜颜色", 15, UITheme.TEXT_MAIN))
	var flag: ColorPickerButton = ColorPickerButton.new()
	flag.name = "CrownFlagColor"
	var default_flag_col: Color = Color.from_string(String(cfg["default_color"]), UITheme.GOLD)
	var player_flag_hex: String = BattleSetup.normalize_color_hex(world.player.color_hex) if world.player != null else ""
	flag.color = Color.from_string(player_flag_hex, default_flag_col) if not player_flag_hex.is_empty() else default_flag_col
	flag.edit_alpha = false
	flag.custom_minimum_size = Vector2(112, 35)
	flag.tooltip_text = "点击更改新王国旗帜的颜色"
	row.add_child(flag)
	var submit: Button = _button(row, "宣布独立", UITheme.GOLD)
	submit.pressed.connect(func() -> void:
		on_action.call(world.crown.found(world, realm_name.text, flag.color))
	)


static func _build_court(parent: VBoxContainer, world: CampaignWorld, on_action: Callable) -> void:
	var court: VBoxContainer = _card(parent, String(world.crown.faction.get("name_zh", "王廷")))
	var forts: Array[CampaignSettlement] = world.crown.owned_forts(world)
	var capital: CampaignSettlement = world.crown.capital(world)
	var banner: HBoxContainer = _row(court)
	var swatch: ColorRect = ColorRect.new()
	swatch.custom_minimum_size = Vector2(26, 20)
	swatch.color = Color.from_string(String(world.crown.faction.get("primary_color", "")), UITheme.GOLD)
	banner.add_child(swatch)
	banner.add_child(_label("王旗  ·  王都：%s  ·  直辖城池：%d" % [capital.name_zh if capital != null else "无", forts.size()]))
	court.add_child(HSeparator.new())
	court.add_child(UITheme.make_label("册封同伴", 16, UITheme.GOLD))
	var eligible: Array[CampaignHero] = []
	for hero in world.player.heroes:
		if hero.alive and not hero.is_player:
			eligible.append(hero)
	if eligible.is_empty() or forts.is_empty():
		court.add_child(_label("须有健在的同伴和可分封的直辖城池。", UITheme.TEXT_DIM))
	else:
		court.add_child(_label("同伴将离开战团，组建自己的领主部队。选定城池及你持有的附属村庄会一同授予。", UITheme.TEXT_DIM))
		var grant: HBoxContainer = _row(court)
		var companions: OptionButton = _options(grant, "CrownCompanion")
		for hero in eligible:
			companions.add_item(hero.name_zh)
			companions.set_item_metadata(companions.item_count - 1, hero.id)
		var holdings: OptionButton = _options(grant, "CrownHolding")
		for fort in forts:
			holdings.add_item(fort.name_zh)
			holdings.set_item_metadata(holdings.item_count - 1, fort.id)
		companions.select(0)
		holdings.select(0)
		var submit: Button = _button(grant, "授予封地", UITheme.GOLD)
		submit.pressed.connect(func() -> void:
			var hero_id: String = String(companions.get_selected_metadata())
			var fort_id: String = String(holdings.get_selected_metadata())
			on_action.call(world.crown.grant_companion_fief(world, hero_id, fort_id))
		)
	court.add_child(_label("在野外与外邦领主交谈，可邀请与你关系良好的领主归顺。", UITheme.TEXT_DIM))


static func _build_diplomacy(parent: VBoxContainer, world: CampaignWorld, on_action: Callable) -> void:
	var court: VBoxContainer = _card(parent, "对外关系")
	var dip: CampaignDiplomacy = world.diplomacy
	var home: String = dip.player_liege
	var day: int = world.get_current_day()
	for fid: String in dip.kingdoms:
		if fid == home or not dip.is_kingdom(fid):
			continue
		var faction: Dictionary = world.registry.get_faction(fid)
		var tint: Color = Color.from_string(String(faction.get("secondary_color", "")), UITheme.TEXT_MAIN)
		var war: bool = dip.is_at_war(home, fid)
		var truce: int = dip.truce_days_left(home, fid, day)
		var row: HBoxContainer = _row(court)
		row.add_child(_label("■  %s" % String(faction.get("name_zh", fid)), tint))
		var status: String = "交战中" if war else ("停战剩余 %d 天" % truce if truce > 0 else "和平")
		var state: Label = UITheme.make_label(status, 14, UITheme.ACCENT_BAD if war else UITheme.TEXT_DIM)
		state.custom_minimum_size.x = 150.0
		row.add_child(state)
		var action: Button = _button(row, "签署停战" if war else "宣战")
		action.name = "CrownDiplomacy_" + fid
		if war:
			var terms: Dictionary = dip.propose_royal_peace(fid, day, world.player.gold)
			action.disabled = not bool(terms["ok"])
			action.tooltip_text = String(terms["reason_zh"])
		elif truce > 0:
			action.disabled = true
			action.tooltip_text = "停战期结束后才可宣战"
		action.pressed.connect(func() -> void:
			on_action.call(world.crown.set_war(world, fid, not war))
		)


static func _card(parent: VBoxContainer, title: String) -> VBoxContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 14, 10))
	parent.add_child(panel)
	var list: VBoxContainer = VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	panel.add_child(list)
	list.add_child(UITheme.make_label(title, 18, UITheme.GOLD))
	return list


static func _row(parent: VBoxContainer) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	return row


static func _label(message: String, color: Color = UITheme.TEXT_MAIN) -> Label:
	var label: Label = UITheme.make_label(message, 14, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func _button(parent: HBoxContainer, title: String, color: Color = UITheme.TEXT_MAIN) -> Button:
	var button: Button = UITheme.make_button(title, Vector2(130, 34), 14)
	button.add_theme_color_override("font_color", color)
	parent.add_child(button)
	return button


static func _options(parent: HBoxContainer, node_name: String) -> OptionButton:
	var choice: OptionButton = OptionButton.new()
	choice.name = node_name
	choice.custom_minimum_size.y = 36
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.add_theme_font_size_override("font_size", 15)
	parent.add_child(choice)
	return choice
