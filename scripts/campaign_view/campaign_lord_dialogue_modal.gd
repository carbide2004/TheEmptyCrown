class_name CampaignLordDialogueModal
extends Control
## Brief audience at the head of a lord's band. Commands still use the map's normal orders.

signal finished()
signal allegiance_changed()
signal encyclopedia_requested(entry_key: String)

var _campaign: CampaignWorld
var _lord: CampaignParty
var _portrait: TextureRect
var _name: Label
var _title: Label
var _standing: Label
var _invite_hint: Label
var _speech: Label
var _choices: Dictionary[String, Button] = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.035, 0.028, 0.02, 0.62)
	add_child(backdrop)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(740, 0)
	panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_DARK, UITheme.GOLD, 2, 7, 22, 18))
	center.add_child(panel)
	var main: VBoxContainer = VBoxContainer.new()
	main.add_theme_constant_override("separation", 12)
	panel.add_child(main)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	main.add_child(header)
	var portrait_panel: PanelContainer = PanelContainer.new()
	portrait_panel.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 3, 3))
	header.add_child(portrait_panel)
	_portrait = TextureRect.new()
	_portrait.custom_minimum_size = Vector2(63, 76)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait_panel.add_child(_portrait)
	var identity: VBoxContainer = VBoxContainer.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(identity)
	_name = UITheme.make_label("", 24, UITheme.GOLD)
	_title = UITheme.make_label("", 14, UITheme.TEXT_DIM)
	_standing = UITheme.make_label("", 15, UITheme.TEXT_MAIN)
	identity.add_child(_name)
	identity.add_child(_title)
	identity.add_child(_standing)
	var encyclopedia: Button = UITheme.make_button("查看百科", Vector2(98.0, 30.0), 13)
	encyclopedia.name = "LordEncyclopediaButton"
	encyclopedia.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	encyclopedia.pressed.connect(func() -> void:
		var hero: CampaignHero = _lord.get_primary_lord_hero()
		encyclopedia_requested.emit("hero:" + (hero.id if hero != null else _lord.id))
	)
	header.add_child(encyclopedia)

	var report: PanelContainer = PanelContainer.new()
	report.add_theme_stylebox_override("panel", UITheme.make_panel_style(UITheme.BG_PANEL, UITheme.BORDER_MUTED, 1, 5, 13, 11))
	report.custom_minimum_size.y = 105
	main.add_child(report)
	_speech = UITheme.make_label("", 16, UITheme.TEXT_MAIN)
	_speech.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_speech.custom_minimum_size.x = 620
	report.add_child(_speech)

	var options: GridContainer = GridContainer.new()
	options.columns = 2
	options.add_theme_constant_override("h_separation", 8)
	options.add_theme_constant_override("v_separation", 8)
	main.add_child(options)
	for key: String in ["rumors", "gift", "challenge", "exchange", "follow", "invite", "leave"]:
		var button: Button = UITheme.make_button("", Vector2(0, 40), 15)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.focus_mode = Control.FOCUS_ALL
		button.pressed.connect(_choose.bind(key))
		options.add_child(button)
		_choices[key] = button
	_invite_hint = UITheme.make_label("", 13, UITheme.TEXT_DIM)
	main.add_child(_invite_hint)
	hide()


func open_for_lord(campaign: CampaignWorld, lord: CampaignParty, unit_textures: Dictionary) -> void:
	_campaign = campaign
	_lord = lord
	var hero: CampaignHero = lord.get_primary_lord_hero()
	_portrait.texture = unit_textures.get(hero.sprite_unit_id, null) as Texture2D if hero != null else null
	_speech.text = campaign.lord_relations.greeting(campaign, lord)
	_refresh()
	show()
	_choices["rumors"].grab_focus()


func close_modal() -> void:
	hide()
	finished.emit()


func _refresh() -> void:
	var relations: CampaignLordRelations = _campaign.lord_relations
	var hero: CampaignHero = _lord.get_primary_lord_hero()
	var faction_name: String = String(_campaign.registry.get_faction(_lord.faction_id).get("name_zh", _lord.faction_id))
	_name.text = hero.name_zh if hero != null else _lord.name_zh
	_title.text = "%s · %s" % [faction_name, hero.title_zh] if hero != null else faction_name
	var trust: int = relations.get_relation(_lord.id)
	_standing.text = "个人关系 %+d    ·    可战部队 %d 人    ·    我方 %d 第纳尔" % [trust, _lord.get_ready_troops(), _campaign.player.gold]
	_standing.add_theme_color_override("font_color", Color(0.89, 0.64, 0.53) if trust < 0 else Color(0.77, 0.87, 0.69))
	for key: String in _choices:
		_choices[key].text = relations.option_label(key)
		_choices[key].disabled = false
		_choices[key].tooltip_text = ""
	var contact: Dictionary = relations._nearby_check(_campaign, _lord.id)
	_set_option("rumors", contact)
	var hearing: Dictionary = relations.gift_check(_campaign, _lord.id)
	_set_option("gift", hearing)
	_set_option("challenge", relations.challenge_check(_campaign, _lord.id))
	var bargain: Dictionary = relations.exchange_check(_campaign, _lord.id)
	_set_option("exchange", bargain)
	if not bool(bargain["ok"]):
		_choices["exchange"].text = relations.option_label("exchange", {"gold": "—"})
	_choices["follow"].disabled = _campaign.is_party_hostile_to_player(_lord)
	var invite: Button = _choices["invite"]
	invite.visible = _campaign.diplomacy.player_status == "king" and _lord.faction_id != _campaign.diplomacy.player_liege
	invite.text = "邀其归顺"
	_invite_hint.hide()
	if invite.visible:
		var offer: Dictionary = relations.defection_check(_campaign, _lord.id) if bool(contact["ok"]) else contact
		_set_option("invite", offer)
		_invite_hint.text = invite.tooltip_text
		_invite_hint.visible = invite.disabled and not _invite_hint.text.is_empty()


func _set_option(key: String, offer: Dictionary) -> void:
	var button: Button = _choices[key]
	if offer.has("gold"):
		button.text = _campaign.lord_relations.option_label(key, {"gold": offer["gold"]})
	button.disabled = not bool(offer["ok"])
	button.tooltip_text = String(offer.get("reason_zh", ""))


func _choose(key: String) -> void:
	var relations: CampaignLordRelations = _campaign.lord_relations
	var result: Dictionary = {}
	match key:
		"rumors":
			result = relations.rumor(_campaign, _lord.id)
		"gift":
			result = relations.give_gift(_campaign, _lord.id)
		"challenge":
			result = relations.challenge(_campaign, _lord.id)
			if bool(result.get("fight", false)):
				close_modal()
				return
		"exchange":
			result = relations.exchange(_campaign, _lord.id)
		"follow":
			_campaign.order_follow_party(_lord.id)
			close_modal()
			return
		"invite":
			result = _campaign.crown.invite_lord(_campaign, _lord.id)
			if bool(result.get("ok", false)):
				allegiance_changed.emit()
		"leave":
			close_modal()
			return
	_speech.text = String(result.get("text_zh", result.get("message_zh", ""))) if bool(result.get("ok", false)) else String(result.get("reason_zh", ""))
	_refresh()
