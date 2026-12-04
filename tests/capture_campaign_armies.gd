extends SceneTree
## Windowed smoke for the Bannerlord-style army invitation, upkeep and following lords.

var _out: String


func _initialize() -> void:
	_run.call_deferred()


func _expect(ok: bool, message: String) -> bool:
	if not ok:
		push_error(message)
		quit(1)
	return ok


func _press(node: Node, caption: String) -> bool:
	for button: Button in node.find_children("*", "Button", true, false):
		if not button.text.begins_with(caption) or button.disabled:
			continue
		for down: bool in [true, false]:
			var click: InputEventMouseButton = InputEventMouseButton.new()
			click.position = button.get_global_rect().get_center()
			click.button_index = MOUSE_BUTTON_LEFT
			click.pressed = down
			root.push_input(click, true)
		return true
	return _expect(false, "未找到可用按钮：" + caption)


func _shot(name: String) -> void:
	for _frame: int in range(8):
		await process_frame
	var path: String = _out.path_join(name + ".png")
	if root.get_texture().get_image().save_png(path) == OK:
		print("saved ", path)
	else:
		_expect(false, "无法保存 " + path)


func _run() -> void:
	root.size = Vector2i(1280, 720)
	_out = ProjectSettings.globalize_path("res://build/_shots/campaign_armies")
	DirAccess.make_dir_recursive_absolute(_out)
	var world: CampaignWorld = CampaignWorld.new()
	if not _expect(world.start_new_campaign("aurelia", "河谷远征军", 424242), "无法启动战役"):
		return
	world.diplomacy.set_status("vassal", "aurelia", world.get_current_day())
	world.player.renown = 285
	world.armies.influence = 60
	world.welcome_shown = true
	var field: Vector2 = world.terrain.clamp_to_passable(world.get_kingdom_capital("aurelia").pos + Vector2(8.0, 9.0))
	world.player.pos = field
	var allies: Array[CampaignParty] = []
	for i: int in range(2, 6):
		var lord: CampaignParty = world.get_lord("lord_aurelia_%d" % i)
		lord.pos = world.terrain.clamp_to_passable(field + Vector2((i - 2) * 3.0, i - 2))
		lord.target_pos = lord.pos
		world.lord_relations.change_relation(lord.id, 90 if i < 4 else 20)
		allies.append(lord)
	world.lords = allies
	world.caravans.clear()
	world.bandits = [world.bandits[0]]
	world.bandits[0].pos = world.terrain.clamp_to_passable(field + Vector2(2.5, -1.0))
	GameSession.start_campaign_mode(world)
	change_scene_to_file("res://scenes/campaign.tscn")
	await scene_changed
	var view: CampaignView = current_scene as CampaignView
	view.cam_rig.reset_to(field, 39.0)
	var key: InputEventKey = InputEventKey.new()
	key.keycode = KEY_K
	key.pressed = true
	root.push_input(key, true)
	await process_frame
	var modal: CampaignKingdomModal = view.hud.kingdom_modal
	if not _press(modal, "军团"):
		return
	await _shot("01_army_invites")
	if not _press(modal, "召集 ·") or not _expect(world.armies.is_assigned(allies[0].id), "最近的领主未完成召集"):
		return
	await process_frame
	if not _press(modal, "召集 ·") or not _expect(world.armies.is_assigned(allies[1].id), "第二位领主未完成召集"):
		return
	await _shot("02_army_roster")
	if not _press(modal, "关闭"):
		return
	world.order_intercept_bandit(world.bandits[0].id)
	await process_frame
	if not _expect(view.hud.battle_group_modal.visible, "未能进入军团战前界面"):
		return
	await _shot("03_army_deployment")
	quit()
