class_name CampaignLordDialogueModal
extends Control
## Mount & Blade II: Bannerlord-inspired bottom-stage lord audience modal.
## Leaves the live 3D map and facing armies visible above a 3-column bottom stage
## (Portrait + Faction Crest | Speech & Identity | Single-Column Dialogue Choices).

signal finished()
signal allegiance_changed()
signal encyclopedia_requested(entry_key: String)

var _campaign: CampaignWorld = null
var _lord: CampaignParty = null
var _stage_panel: PanelContainer
var _faction_bar: ColorRect
var _portrait_frame: PanelContainer
var _portrait: TextureRect
var _name: Label
var _title: Label
var _standing: Label
var _standing_icon: UIIcon
var _invite_hint: Label
var _speech: Label
var _choices: Dictionary[String, Button] = {}


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	hide()


func _make_dialogue_choice_button() -> Button:
	var btn: Button = Button.new()
	btn.custom_minimum_size = Vector2(296.0, 34.0)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.focus_mode = Control.FOCUS_ALL

	var normal_sb: StyleBoxFlat = StyleBoxFlat.new()
	normal_sb.bg_color = Color(0.11, 0.092, 0.074, 0.56)
	normal_sb.border_color = Color(0.62, 0.49, 0.30, 0.42)
	normal_sb.border_width_left = 2
	normal_sb.border_width_bottom = 1
	normal_sb.corner_radius_top_right = 3
	normal_sb.corner_radius_bottom_right = 3
	normal_sb.content_margin_left = 14.0
	normal_sb.content_margin_right = 12.0
	normal_sb.content_margin_top = 5.0
	normal_sb.content_margin_bottom = 5.0

	var hover_sb: StyleBoxFlat = StyleBoxFlat.new()
	hover_sb.bg_color = Color(0.32, 0.24, 0.12, 0.68)
	hover_sb.border_color = UITheme.GOLD
	hover_sb.border_width_left = 4
	hover_sb.border_width_bottom = 1
	hover_sb.corner_radius_top_right = 3
	hover_sb.corner_radius_bottom_right = 3
	hover_sb.content_margin_left = 16.0
	hover_sb.content_margin_right = 12.0
	hover_sb.content_margin_top = 5.0
	hover_sb.content_margin_bottom = 5.0

	var pressed_sb: StyleBoxFlat = StyleBoxFlat.new()
	pressed_sb.bg_color = Color(0.22, 0.16, 0.08, 0.84)
	pressed_sb.border_color = UITheme.GOLD.lightened(0.20)
	pressed_sb.border_width_left = 4
	pressed_sb.border_width_bottom = 1
	pressed_sb.corner_radius_top_right = 3
	pressed_sb.corner_radius_bottom_right = 3
	pressed_sb.content_margin_left = 16.0
	pressed_sb.content_margin_right = 12.0
	pressed_sb.content_margin_top = 5.0
	pressed_sb.content_margin_bottom = 5.0

	var disabled_sb: StyleBoxFlat = StyleBoxFlat.new()
	disabled_sb.bg_color = Color(0.07, 0.06, 0.05, 0.30)
	disabled_sb.border_color = Color(0.32, 0.27, 0.21, 0.24)
	disabled_sb.border_width_left = 2
	disabled_sb.border_width_bottom = 1
	disabled_sb.content_margin_left = 14.0
	disabled_sb.content_margin_right = 12.0
	disabled_sb.content_margin_top = 5.0
	disabled_sb.content_margin_bottom = 5.0

	btn.add_theme_stylebox_override("normal", normal_sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", pressed_sb)
	btn.add_theme_stylebox_override("focus", hover_sb)
	btn.add_theme_stylebox_override("disabled", disabled_sb)

	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", UITheme.TEXT_MAIN)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.94, 0.78))
	btn.add_theme_color_override("font_focus_color", Color(1.0, 0.94, 0.78))
	btn.add_theme_color_override("font_pressed_color", UITheme.GOLD)
	btn.add_theme_color_override("font_disabled_color", Color(0.46, 0.42, 0.36, 0.75))
	btn.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.015, 0.88))
	btn.add_theme_constant_override("outline_size", 2)
	return btn


func _build_ui() -> void:
	# Subtle dim so the 3D armies facing off on the campaign map remain clearly visible above
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.025, 0.02, 0.015, 0.34)
	add_child(backdrop)

	# Bottom-anchored stage wrapper
	var stage_margin: MarginContainer = MarginContainer.new()
	stage_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage_margin.add_theme_constant_override("margin_left", 24)
	stage_margin.add_theme_constant_override("margin_right", 24)
	stage_margin.add_theme_constant_override("margin_bottom", 20)
	stage_margin.add_theme_constant_override("margin_top", 24)
	stage_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage_margin)

	var bottom_align: VBoxContainer = VBoxContainer.new()
	bottom_align.alignment = BoxContainer.ALIGNMENT_END
	bottom_align.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_margin.add_child(bottom_align)

	var center_row: CenterContainer = CenterContainer.new()
	center_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_align.add_child(center_row)

	_stage_panel = PanelContainer.new()
	_stage_panel.custom_minimum_size = Vector2(1140.0, 0.0)
	_stage_panel.add_theme_stylebox_override("panel", UITheme.make_drawer_style(Color(0.072, 0.060, 0.048, 0.94), UITheme.GOLD, 18.0, 14.0))
	center_row.add_child(_stage_panel)

	var stage_hb: HBoxContainer = HBoxContainer.new()
	stage_hb.add_theme_constant_override("separation", 18)
	_stage_panel.add_child(stage_hb)

	# --- Left Portrait Column (~170px) ---
	var left_col: VBoxContainer = VBoxContainer.new()
	left_col.custom_minimum_size = Vector2(166.0, 0.0)
	left_col.add_theme_constant_override("separation", 7)
	left_col.alignment = BoxContainer.ALIGNMENT_CENTER
	stage_hb.add_child(left_col)

	_portrait_frame = PanelContainer.new()
	var pf_sb: StyleBoxFlat = StyleBoxFlat.new()
	pf_sb.bg_color = Color(0.11, 0.092, 0.074, 0.92)
	pf_sb.border_color = UITheme.BORDER_MUTED
	pf_sb.set_border_width_all(1)
	pf_sb.set_corner_radius_all(4)
	pf_sb.content_margin_left = 8.0
	pf_sb.content_margin_right = 8.0
	pf_sb.content_margin_top = 8.0
	pf_sb.content_margin_bottom = 6.0
	_portrait_frame.add_theme_stylebox_override("panel", pf_sb)
	left_col.add_child(_portrait_frame)

	_portrait = TextureRect.new()
	_portrait.custom_minimum_size = Vector2(116.0, 136.0)
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait_frame.add_child(_portrait)

	_faction_bar = ColorRect.new()
	_faction_bar.custom_minimum_size = Vector2(0.0, 4.0)
	_faction_bar.color = UITheme.GOLD
	left_col.add_child(_faction_bar)

	var encyclopedia: Button = UITheme.make_button("查看百科", Vector2(146.0, 30.0), 12)
	encyclopedia.name = "LordEncyclopediaButton"
	encyclopedia.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	encyclopedia.pressed.connect(func() -> void:
		if _lord != null:
			var hero: CampaignHero = _lord.get_primary_lord_hero()
			encyclopedia_requested.emit("hero:" + (hero.id if hero != null else _lord.id))
	)
	left_col.add_child(encyclopedia)

	# --- Center Speech & Identity Column ---
	var center_col: VBoxContainer = VBoxContainer.new()
	center_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_col.add_theme_constant_override("separation", 8)
	stage_hb.add_child(center_col)

	var id_row: HBoxContainer = HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 10)
	center_col.add_child(id_row)

	var name_vb: VBoxContainer = VBoxContainer.new()
	name_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_vb.add_theme_constant_override("separation", 2)
	id_row.add_child(name_vb)

	_name = UITheme.make_label("", 24, UITheme.GOLD)
	name_vb.add_child(_name)
	_title = UITheme.make_label("", 13, UITheme.TEXT_DIM)
	name_vb.add_child(_title)

	var standing_pill: PanelContainer = PanelContainer.new()
	standing_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	standing_pill.add_theme_stylebox_override("panel", UITheme.make_pill_style(Color(0.095, 0.080, 0.065, 0.90), UITheme.BORDER_MUTED, 10.0, 5.0))
	id_row.add_child(standing_pill)

	var st_hb: HBoxContainer = HBoxContainer.new()
	st_hb.add_theme_constant_override("separation", 6)
	standing_pill.add_child(st_hb)
	_standing_icon = UIIcon.create("morale", 14.0, UITheme.GOLD)
	st_hb.add_child(_standing_icon)
	_standing = UITheme.make_label("", 13, UITheme.TEXT_MAIN)
	st_hb.add_child(_standing)

	center_col.add_child(UITheme.make_divider(380.0, 14.0))

	var report: PanelContainer = PanelContainer.new()
	report.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var quote_sb: StyleBoxFlat = StyleBoxFlat.new()
	quote_sb.bg_color = Color(0.118, 0.098, 0.078, 0.88)
	quote_sb.border_color = UITheme.GOLD.darkened(0.22)
	quote_sb.border_width_left = 3
	quote_sb.border_width_top = 1
	quote_sb.border_width_right = 1
	quote_sb.border_width_bottom = 1
	quote_sb.set_corner_radius_all(4)
	quote_sb.content_margin_left = 16.0
	quote_sb.content_margin_right = 14.0
	quote_sb.content_margin_top = 12.0
	quote_sb.content_margin_bottom = 12.0
	report.add_theme_stylebox_override("panel", quote_sb)
	report.custom_minimum_size = Vector2(360.0, 118.0)
	center_col.add_child(report)

	_speech = UITheme.make_label("", 16, UITheme.TEXT_MAIN)
	_speech.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_speech.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speech.size_flags_vertical = Control.SIZE_EXPAND_FILL
	report.add_child(_speech)

	_invite_hint = UITheme.make_label("", 12, UITheme.TEXT_DIM)
	_invite_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	center_col.add_child(_invite_hint)

	# Vertical hairline divider
	var v_sep: ColorRect = ColorRect.new()
	v_sep.custom_minimum_size = Vector2(1.0, 0.0)
	v_sep.color = Color(0.62, 0.50, 0.32, 0.32)
	stage_hb.add_child(v_sep)

	# --- Right Dialogue Options Column (~310px, single-column Bannerlord stack) ---
	var right_col: VBoxContainer = VBoxContainer.new()
	right_col.custom_minimum_size = Vector2(310.0, 0.0)
	right_col.add_theme_constant_override("separation", 5)
	right_col.alignment = BoxContainer.ALIGNMENT_CENTER
	stage_hb.add_child(right_col)

	var opt_head: Label = UITheme.make_label("对话抉择", 11, UITheme.GOLD.darkened(0.08))
	right_col.add_child(opt_head)

	for key: String in ["rumors", "gift", "challenge", "exchange", "follow", "invite", "leave"]:
		var button: Button = _make_dialogue_choice_button()
		button.pressed.connect(_choose.bind(key))
		right_col.add_child(button)
		_choices[key] = button


func open_for_lord(campaign: CampaignWorld, lord: CampaignParty, unit_textures: Dictionary) -> void:
	_campaign = campaign
	_lord = lord
	var hero: CampaignHero = lord.get_primary_lord_hero()
	_portrait.texture = unit_textures.get(hero.sprite_unit_id, null) as Texture2D if hero != null else null
	_speech.text = campaign.lord_relations.greeting(campaign, lord)
	_refresh()
	show()
	for key: String in ["rumors", "gift", "challenge", "exchange", "follow", "invite", "leave"]:
		var btn: Button = _choices[key]
		if btn.visible and not btn.disabled:
			btn.grab_focus()
			break


func close_modal() -> void:
	hide()
	finished.emit()


func _refresh() -> void:
	var relations: CampaignLordRelations = _campaign.lord_relations
	var hero: CampaignHero = _lord.get_primary_lord_hero()
	var fdef: Dictionary = _campaign.registry.get_faction(_lord.faction_id)
	var faction_name: String = String(fdef.get("name_zh", _lord.faction_id))
	var fcol: Color = Color.from_string(String(fdef.get("primary_color", "#D4A338")), UITheme.GOLD)
	_faction_bar.color = fcol

	var vp: Vector2 = get_viewport().get_visible_rect().size if is_inside_tree() else Vector2(1280.0, 720.0)
	_stage_panel.custom_minimum_size = Vector2(minf(1160.0, maxf(760.0, vp.x - 48.0)), 0.0)
	_stage_panel.reset_size()

	_name.text = hero.name_zh if hero != null else _lord.name_zh
	_title.text = "%s · %s" % [faction_name, hero.title_zh] if hero != null else faction_name
	var trust: int = relations.get_relation(_lord.id)
	_standing.text = "关系 %+d · 可战 %d人 · 我方 %d金" % [trust, _lord.get_ready_troops(), _campaign.player.gold]
	var trust_col: Color = Color(0.89, 0.64, 0.53) if trust < 0 else Color(0.77, 0.87, 0.69)
	_standing.add_theme_color_override("font_color", trust_col)
	_standing_icon.tint = trust_col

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
