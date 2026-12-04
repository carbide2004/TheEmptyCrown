extends SceneTree
## Windowed smoke: right-click, read rumors, offer a gift, parley and Ctrl+right-click combat.

var _out: String


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, reason: String) -> bool:
	if not ok:
		push_error(reason)
		quit(1)
	return ok


func _click(pos: Vector2, button: MouseButton, ctrl: bool = false, alt: bool = false) -> void:
	for down: bool in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.position = pos
		event.global_position = pos
		event.button_index = button
		event.pressed = down
		event.ctrl_pressed = ctrl
		event.alt_pressed = alt
		root.push_input(event, true)


func _press(node: Node, title: String) -> bool:
	for button: Button in node.find_children("*", "Button", true, false):
		if button.text.begins_with(title) and not button.disabled:
			_click(button.get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
			return true
	return _expect(false, "未找到可使用按钮：" + title)


func _shot(name: String) -> void:
	for _frame: int in range(10):
		await process_frame
	var path: String = _out.path_join(name + ".png")
	if root.get_texture().get_image().save_png(path) != OK:
		push_error("Cannot save " + path)
	print("saved ", path)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_out = ProjectSettings.globalize_path("res://build/_shots/lord_relations")
	DirAccess.make_dir_recursive_absolute(_out)
	var world: CampaignWorld = CampaignWorld.new()
	if not _expect(world.start_new_campaign("greystone", "松石商路巡游团", 424242), "无法启动战役"):
		return
	var lord: CampaignParty = world.get_lord("lord_aurelia_7")
	var captive: CampaignParty = world.get_lord("lord_aurelia_3")
	var cap: CampaignSettlement = world.get_kingdom_capital("greystone")
	var field: Vector2 = world.terrain.clamp_to_passable(cap.pos + Vector2(10.0, 11.0))
	lord.pos = field
	lord.is_moving = false
	lord.target_pos = field
	world.player.pos = world.terrain.clamp_to_passable(field + Vector2(0.2, 2.2))
	world.lords = [lord, captive]
	world.bandits.clear()
	world.caravans.clear()
	world.player.encounter_cooldown = 48.0
	GameSession.start_campaign_mode(world)
	change_scene_to_file("res://scenes/campaign.tscn")
	await scene_changed
	var view: CampaignView = current_scene as CampaignView
	view.hud.dismiss_callout()
	view.cam_rig.reset_to(field, 38.0)
	await process_frame
	var y: float = world.terrain.get_height(field.x, field.y) + 2.6
	var point: Vector2 = view.cam_rig.camera.unproject_position(Vector3(field.x, y, field.y))
	_click(point, MOUSE_BUTTON_RIGHT)
	await process_frame
	var spotted: CampaignParty = view._pick_friendly_party_near_screen_scored(point, 42.0).get("target", null) as CampaignParty
	if not _expect(view.hud.lord_dialogue_modal.visible, "右键未能打开会面: click %s, selected %s, gap %.2f, intent %s" % [point, spotted.id if spotted != null else "none", world.player.pos.distance_to(lord.pos), world.player.target_party_id]):
		return
	await _shot("01_lord_audience")
	if not _press(view.hud.lord_dialogue_modal, "打听"):
		return
	await _shot("02_rumors")
	if not _press(view.hud.lord_dialogue_modal, "送礼"):
		return
	if not _expect(world.lord_relations.get_relation(lord.id) > 0, "送礼未更新关系"):
		return
	await _shot("03_gift")
	if not _press(view.hud.lord_dialogue_modal, "结束"):
		return

	world.diplomacy.set_status("vassal", "greystone", world.get_current_day())
	world.diplomacy.declare_war("greystone", "aurelia", world.get_current_day(), "边境对峙")
	var captured_hero: CampaignHero = captive.get_primary_lord_hero()
	captive.respawn_timer_hours = 20.0
	world.diplomacy.captive_lords.append({"party_id": captive.id, "hero_id": captured_hero.id, "faction_id": captive.faction_id, "name_zh": captured_hero.name_zh, "level": captured_hero.level})
	_click(point, MOUSE_BUTTON_RIGHT, false, true)
	await process_frame
	if not _expect(view.hud.lord_dialogue_modal.visible, "Alt 右键未能打开敌前交涉"):
		return
	await _shot("04_hostile_parley")
	if not _press(view.hud.lord_dialogue_modal, "交换俘虏") or not _expect(world.diplomacy.captive_lords.is_empty(), "交换未释放俘虏"):
		return
	if not _press(view.hud.lord_dialogue_modal, "结束"):
		return
	world.diplomacy.make_peace("greystone", "aurelia", world.get_current_day())
	_click(point, MOUSE_BUTTON_RIGHT, true)
	await process_frame
	if not _expect(view.hud.battle_group_modal.visible and world.pending_encounter_bandit_id == lord.id, "Ctrl 右键未保留强攻"):
		return
	await _shot("05_ctrl_attack")
	quit()
