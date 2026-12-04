extends SceneTree

var _size: Vector2i = Vector2i(1280, 720)
var _out: String


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--size="):
			var xy: PackedStringArray = arg.trim_prefix("--size=").split("x")
			_size = Vector2i(int(xy[0]), int(xy[1]))
	_run()


func _press(scope: Node, text: String) -> bool:
	for node in scope.find_children("*", "Button", true, false):
		var button: Button = node as Button
		if button.is_visible_in_tree() and button.text == text and not button.disabled:
			button.pressed.emit()
			return true
	printerr("Unavailable button: " + text)
	return false


func _shot(scope: Control, panel_name: String, name: String) -> bool:
	for _i in range(7):
		await process_frame
	if scope != null:
		var panel: Control = scope.find_child(panel_name, true, false) as Control if not panel_name.is_empty() else scope.get("_modal_panel") as Control
		if not panel.is_visible_in_tree() or not root.get_visible_rect().grow(2.0).encloses(panel.get_global_rect()):
			printerr("Panel outside viewport: ", name)
			return false
	var image: Image = root.get_texture().get_image()
	if image == null or image.is_empty() or image.get_size() != _size:
		printerr("Incorrect viewport size: ", image.get_size())
		return false
	var file: String = "%s/%s.png" % [_out, name]
	if image.save_png(file) != OK:
		printerr("Unable to save ", file)
		return false
	print("Captured ", file)
	return true


func _flag_matches(view: CampaignView, seat: CampaignSettlement, flag: Color) -> bool:
	var record: Dictionary = view.map_mesh.settlement_nodes[seat.id]
	if String(record["faction_id"]) != CampaignCrown.REALM_ID:
		return false
	var token: Node3D = record["root"]
	for node in token.find_children("*", "MeshInstance3D", true, false):
		var model: MeshInstance3D = node as MeshInstance3D
		var mat: ShaderMaterial = model.material_override as ShaderMaterial
		if mat == null:
			continue
		var tex: Texture2D = mat.get_shader_parameter("banner_tex") as Texture2D
		if tex != null:
			return tex.get_image().get_pixel(1, 1).is_equal_approx(Color.hex(flag.to_rgba32()))
	return false


func _verified() -> bool:
	for _i in range(2):
		await process_frame
	root.size = _size
	_out = ProjectSettings.globalize_path("res://build/_shots/crown/%dx%d" % [_size.x, _size.y])
	DirAccess.make_dir_recursive_absolute(_out)
	var world: CampaignWorld = CampaignWorld.new()
	if not world.start_new_campaign("aurelia", "青潮自由军", 424242):
		return false
	world.diplomacy.player_status = "vassal"
	world.diplomacy.player_liege = "aurelia"
	var town: CampaignSettlement = world.get_kingdom_capital("aurelia")
	world.conquest.grant_player_fief(world, town)
	var castle: CampaignSettlement = null
	for site in world.settlements:
		if site.kind == "castle" and site.faction_id == "aurelia":
			castle = site
			world.conquest.grant_player_fief(world, site)
			break
	var companion: CampaignHero = null
	for site in world.settlements:
		if not site.tavern_companions.is_empty():
			companion = site.tavern_companions.pop_front()
			world.player.heroes.append(companion)
			break
	if not is_instance_valid(companion) or castle == null:
		return false
	world.player.pos = town.pos
	world.player.get_player_hero().battles_fought = 37
	world.campaign_hours = 24.0 * 90.0 + 8.0
	world.last_daily_tick_day = 90
	world.last_payroll_day = 84
	world.time_paused = true
	GameSession.start_campaign_mode(world)
	GameSession.has_saved_camera = false
	change_scene_to_file("res://scenes/campaign.tscn")
	for _i in range(10):
		await process_frame
	var view: CampaignView = current_scene as CampaignView
	var kingdom: CampaignKingdomModal = view.hud.kingdom_modal
	view.hud.dismiss_callout()
	kingdom.open_modal(world)
	if not _press(kingdom, "王冠"):
		return false
	var country: LineEdit = kingdom.find_child("CrownRealmName", true, false) as LineEdit
	var picker: ColorPickerButton = kingdom.find_child("CrownFlagColor", true, false) as ColorPickerButton
	country.text = "青潮王国"
	var color: Color = Color("#1D8EC7")
	picker.color = color
	if not await _shot(kingdom, "", "founding") or not _press(kingdom, "宣布独立"):
		return false
	if world.diplomacy.player_status != "king" or not world.diplomacy.is_at_war("aurelia", CampaignCrown.REALM_ID) or not _flag_matches(view, town, color):
		printerr("Foundation or banner failed")
		return false
	if not await _shot(kingdom, "", "royal_court"):
		return false
	var holding: OptionButton = kingdom.find_child("CrownHolding", true, false) as OptionButton
	for index in range(holding.item_count):
		if String(holding.get_item_metadata(index)) == castle.id:
			holding.select(index)
			break
	if not _press(kingdom, "授予封地") or castle.owner_lord_id != "vassal_" + companion.id:
		printerr("Fief grant failed")
		return false
	if not await _shot(kingdom, "", "fief_granted"):
		return false
	var aurelia: Button = kingdom.find_child("CrownDiplomacy_aurelia", true, false) as Button
	if aurelia == null or not aurelia.disabled:
		return false
	var diplomacy_rules: Dictionary = world.diplomacy.cfg("diplomacy")
	world.campaign_hours += float(diplomacy_rules["min_war_days"]) * 24.0
	world.player.gold = maxi(world.player.gold, int(diplomacy_rules["royal_peace_base_tribute"]))
	kingdom._refresh()
	aurelia = kingdom.find_child("CrownDiplomacy_aurelia", true, false) as Button
	var valgard: Button = kingdom.find_child("CrownDiplomacy_valgard", true, false) as Button
	if aurelia == null or aurelia.disabled or aurelia.text != "签署停战" or valgard == null or valgard.disabled:
		return false
	aurelia.pressed.emit()
	if world.diplomacy.is_at_war("aurelia", CampaignCrown.REALM_ID):
		return false
	valgard = kingdom.find_child("CrownDiplomacy_valgard", true, false) as Button
	valgard.pressed.emit()
	if not world.diplomacy.is_at_war("valgard", CampaignCrown.REALM_ID) or not await _shot(kingdom, "", "diplomacy"):
		return false
	kingdom.close_modal()

	var lord: CampaignParty = null
	for candidate in world.lords:
		if candidate.faction_id == "greystone" and candidate != world.get_kingdom_ruler(candidate.faction_id) and candidate.is_active_on_map():
			lord = candidate
			break
	if lord == null:
		return false
	lord.pos = world.player.pos
	world.lord_relations.change_relation(lord.id, 100)
	var dialogue: CampaignLordDialogueModal = view.hud.lord_dialogue_modal
	dialogue.open_for_lord(world, lord, view.get("_unit_textures"))
	if not await _shot(null, "", "invite") or not _press(dialogue, "邀其归顺") or lord.faction_id != CampaignCrown.REALM_ID:
		printerr("Recruitment failed")
		return false
	dialogue.close_modal()
	view.cam_rig.reset_to(town.pos, 19.0)
	if not await _shot(null, "", "flag_on_map"):
		return false

	world.crown.data["endings"]["unify"]["town_share"] = 0.01
	world.crown.check_ending(world)
	if world.crown.ending.get("id", "") != "unify" or not await _shot(view.hud.ending_modal, "EndingCard", "ending"):
		return false
	if not _press(view.hud.ending_modal, "继续战役") or not world.crown.ending_seen:
		return false
	world.time_paused = false
	world.set_waiting_in_camp(true)
	var previous_hour: float = world.campaign_hours
	if not await _shot(null, "", "continue"):
		return false
	return not view.hud.ending_modal.visible and world.campaign_hours > previous_hour


func _run() -> void:
	var verified: bool = await _verified()
	print("Crown UI capture: ", "PASS" if verified else "FAIL")
	quit(0 if verified else 1)
