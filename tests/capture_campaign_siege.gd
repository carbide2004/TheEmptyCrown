extends SceneTree
## Windowed visual walkthrough. Run with isolated user data: the battle return autosaves.
## godot --path . -s tests/capture_campaign_siege.gd -- --out=build/_shots/campaign_siege --size=1280x720

var _out: String = "build/_shots/campaign_siege"
var _size: Vector2i = Vector2i(1280, 720)
var _allied: bool = false
var _defense: bool = false


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.trim_prefix("--out=")
		elif arg.begins_with("--size="):
			var dims: PackedStringArray = arg.trim_prefix("--size=").split("x")
			_size = Vector2i(int(dims[0]), int(dims[1]))
		elif arg == "--allied":
			_allied = true
		elif arg == "--defense":
			_defense = true
	_run.call_deferred()


func _expect(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition


func _click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	for down in [true, false]:
		var event: InputEventMouseButton = InputEventMouseButton.new()
		event.position = pos
		event.button_index = button
		event.pressed = bool(down)
		root.push_input(event, true)


func _press(scope: Node, caption: String) -> bool:
	for node in scope.find_children("*", "Button", true, false):
		var button: Button = node as Button
		if button.text == caption and button.is_visible_in_tree() and not button.disabled:
			_click(button.get_global_rect().get_center())
			return true
	return _expect(false, "未找到可用按钮：" + caption)


func _shot(name: String) -> void:
	for _i in range(12):
		await process_frame
	var path: String = "%s/%s.png" % [_out, name]
	root.get_texture().get_image().save_png(path)
	print("saved ", path)


func _advance_to(cw: CampaignWorld, siege: Dictionary, progress: float) -> void:
	for _i in range(240):
		if cw.sieges.progress_ratio(siege) >= progress or siege["state"] != "camp":
			break
		cw.step(0.1)


func _capture_conquest(cw: CampaignWorld, view: CampaignView) -> bool:
	var village: CampaignSettlement = cw.get_settlement("frostmarch_vil_2")
	var fort: CampaignSettlement = cw.get_settlement(village.bound_to)
	var attacker: String = cw.diplomacy.player_liege
	var defender: String = fort.faction_id
	view.cam_rig.reset_to(fort.pos.lerp(village.pos, 0.5), 44.0)
	var y: float = cw.terrain.get_height(village.pos.x, village.pos.y) + 2.4
	root.warp_mouse(view.cam_rig.camera.unproject_position(Vector3(village.pos.x, y, village.pos.y)))
	await create_timer(0.3).timeout
	await _shot("10_fief_before_transfer")

	var captured: Dictionary = cw.transfer_settlement(fort.id, attacker, cw.player.id, "player_siege")
	view.map_mesh.refresh_settlement_badges(cw)
	view.hud.refresh_hud(cw, view.cam_rig.focus_xz)
	if not _expect(bool(captured["ok"]) and village.faction_id == attacker and village.owner_lord_id == cw.player.id, "城堡与隶属村庄未一同授予玩家"):
		return false
	var markers: Dictionary = view.map_mesh.settlement_nodes
	if not _expect(markers[fort.id]["faction_id"] == attacker and markers[village.id]["faction_id"] == attacker, "城堡与村庄的大地图模型未一同改色"):
		return false
	await create_timer(0.3).timeout
	await _shot("11_fief_after_transfer")

	# Move the remaining towns and forts through the same public transfer path to exercise elimination.
	for settlement in cw.settlements:
		if settlement.kind != "village" and settlement.faction_id == defender:
			cw.transfer_settlement(settlement.id, attacker)
	view.map_mesh.refresh_settlement_badges(cw)
	view.hud.refresh_hud(cw, view.cam_rig.focus_xz)
	if not _expect(cw.diplomacy.is_extinct(defender), "最后一座城池易主后王国未灭亡"):
		return false
	if not _press(view.hud, "王国 (K)"):
		return false
	await _shot("12_realms_and_fief_income")
	view.hud.kingdom_modal.close_modal()
	view.cam_rig.reset_to(Vector2(62.0, -110.0), 120.0)
	await _shot("13_map_after_elimination")
	return true


func _capture_allied_siege(cw: CampaignWorld, view: CampaignView, fort: CampaignSettlement, approach: Vector3) -> void:
	var leader: CampaignParty
	for lord in cw.lords:
		if lord.faction_id == cw.diplomacy.player_liege and lord.is_active_on_map():
			leader = lord
			break
	if not _expect(leader != null, "没有可用的友方领主"):
		return
	leader.add_troops("aurelia_sergeant", 26)
	leader.pos = fort.pos + Vector2(10.0, -4.0)
	var parties: Array[String] = [leader.id]
	var siege: Dictionary = cw.sieges.start_ai_march(cw, fort.id, parties.duplicate())
	if not _expect(not siege.is_empty(), "AI 领主未能发动围城"):
		return
	await _shot("01_allies_marching")
	leader.pos = fort.pos + Vector2(1.4, 0.0)
	cw.sieges.step(cw, 2.0)
	if not _expect(siege["state"] == "camp", "AI 领主没有扎营"):
		return
	await _shot("02_allies_preparing_without_player")
	_click(view.cam_rig.camera.unproject_position(approach), MOUSE_BUTTON_RIGHT)
	await _shot("03_join_allied_siege")
	if not _press(view.hud.settlement_modal, "加入围城") or not _expect(cw.sieges.get_player_siege(cw) == siege, "加入围城未登记玩家"):
		return
	cw.time_speed = 2.5
	_advance_to(cw, siege, 1.0)
	await _shot("04_allied_assault_ready")
	if not _press(view.hud, "发起总攻"):
		return
	await _shot("05_allied_deployment")
	if not _press(view.hud.battle_group_modal, "亲自率军 · 登城！"):
		return
	await scene_changed
	var battle: BattleView = current_scene as BattleView
	if not _expect(battle != null and battle.current_params.is_siege(), "联军未切入战术攻城"):
		return
	battle.paused = true
	battle.rts_camera.reset_to_overview(Vector2(0.0, -6.0), 66.0)
	await _shot("06_allied_tactical_siege")
	if not _press(battle.hud, "撤退回大地图") or not _press(battle.hud, "确认撤退？"):
		return
	await scene_changed
	if not _expect(siege["state"] == "lifted", "联军总攻撤退后未解除围城"):
		return
	view.hud.close_debrief()
	view.hud.dismiss_callout()

	# AI calls off a lost assault. Start a fresh operation to verify the other choice.
	leader.pos = fort.pos + Vector2(1.4, 0.0)
	siege = cw.sieges.start_ai_march(cw, fort.id, parties)
	cw.sieges.step(cw, 1.0)
	_click(view.cam_rig.camera.unproject_position(approach), MOUSE_BUTTON_RIGHT)
	await _shot("07_rejoin_new_operation")
	if not _press(view.hud.settlement_modal, "加入围城"):
		return
	_advance_to(cw, siege, 1.0)
	await process_frame
	view.hud.refresh_hud(cw, view.cam_rig.focus_xz)
	if not _press(view.hud, "自动结算"):
		return
	if not _expect(view.hud.is_debrief_open() and fort.owner_lord_id == leader.id, "联军没有攻陷据点并交给领队"):
		return
	await _shot("08_allied_victory")
	view.hud.close_debrief()
	root.warp_mouse(view.cam_rig.camera.unproject_position(approach))
	await create_timer(0.3).timeout
	await _shot("09_allied_conquest_map")
	quit(0)


func _run() -> void:
	root.size = _size
	_out = ProjectSettings.globalize_path("res://" + _out)
	DirAccess.make_dir_recursive_absolute(_out)
	var cw: CampaignWorld = CampaignWorld.new()
	if not _expect(cw.start_new_campaign("aurelia", "金狮远征队", 424242), "新战役未能启动"):
		return
	cw.player.renown = 220
	cw.faction_relations["aurelia"] = 45
	cw.swear_vassal_oath("aurelia")
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "北境边关争端")
	cw.player.add_troops("aurelia_sergeant", 40)
	cw.player.add_troops("aurelia_marksman", 36)
	cw.player.battle_groups_pref = cw.player.build_default_battle_groups(cw.registry, cw.get_max_battle_squads())
	cw.player.encounter_cooldown = 72.0
	for lord in cw.lords:
		lord.encounter_cooldown = 72.0

	var fort: CampaignSettlement = cw.get_settlement("frostmarch_keep_1")
	if _defense:
		for candidate: CampaignSettlement in cw.settlements:
			if candidate.kind == "castle" and candidate.faction_id == "aurelia":
				fort = candidate
				break
		var attacker: CampaignParty = cw.get_lord("lord_frostmarch_1")
		var defense: Dictionary = cw.sieges.start_ai_march(cw, fort.id, [attacker.id])
		if not _expect(not defense.is_empty(), "未能创建友方城堡遭围场景"):
			return
	var initial_faction: String = fort.faction_id
	cw.player.pos = fort.pos + Vector2(0.5, 2.6)
	GameSession.start_campaign_mode(cw)
	change_scene_to_file("res://scenes/campaign.tscn")
	await scene_changed
	var view: CampaignView = current_scene as CampaignView
	view.hud.dismiss_callout()
	view.cam_rig.reset_to(fort.pos, 42.0)
	var y: float = cw.terrain.get_height(fort.pos.x, fort.pos.y) + 4.0
	var approach: Vector3 = Vector3(fort.pos.x, y, fort.pos.y)
	if _allied:
		await _capture_allied_siege(cw, view, fort, approach)
		return
	_click(view.cam_rig.camera.unproject_position(approach), MOUSE_BUTTON_RIGHT)
	if _defense:
		await process_frame
		if not _press(view.hud.settlement_modal, "查看围城战况"):
			return
		await _shot("friendly_fort_under_siege")
		quit(0)
		return
	await _shot("01_settlement_siege_choice")
	if not _press(view.hud.settlement_modal, "扎营围城"):
		return
	var siege: Dictionary = cw.sieges.get_player_siege(cw)
	if not _expect(not siege.is_empty(), "扎营按钮未发起围城"):
		return
	cw.time_speed = 2.5
	_advance_to(cw, siege, 0.48)
	await _shot("02_campaign_camp_preparing")
	_advance_to(cw, siege, 1.0)
	await _shot("03_campaign_assault_ready")
	if not _press(view.hud, "发起总攻"):
		return
	await _shot("04_siege_deployment")
	if not _press(view.hud.battle_group_modal, "调整编组…"):
		return
	await _shot("05_siege_edit_deployment")
	if not _press(view.hud.battle_group_modal, "亲自率军 · 登城！"):
		return
	await scene_changed
	var battle: BattleView = current_scene as BattleView
	if not _expect(battle != null and battle.current_params.is_siege() and GameSession.pending_siege_id == siege["id"], "总攻未进入对应的 3D 攻城战"):
		return
	battle.paused = true
	battle.rts_camera.reset_to_overview(Vector2(0.0, -6.0), 66.0)
	await _shot("06_tactical_siege")
	if not _press(battle.hud, "撤退回大地图") or not _press(battle.hud, "确认撤退？"):
		return
	await scene_changed
	if not _expect(current_scene == view and view.hud.is_debrief_open() and siege["state"] == "camp", "攻城撤退后未回到原战役场景及营地"):
		return
	await _shot("07_retreat_debrief")
	view.hud.close_debrief()

	_advance_to(cw, siege, 1.0)
	await process_frame
	view.hud.refresh_hud(cw, view.cam_rig.focus_xz)
	if not _press(view.hud, "自动结算"):
		return
	if not _expect(view.hud.is_debrief_open() and fort.faction_id != initial_faction, "自动总攻未结算或据点未易主"):
		return
	await _shot("08_capture_debrief")
	view.hud.close_debrief()
	var miniature: Dictionary = view.map_mesh.settlement_nodes[fort.id] as Dictionary
	if not _expect(miniature["faction_id"] == fort.faction_id, "地图据点旗帜未跟随易主"):
		return
	root.warp_mouse(view.cam_rig.camera.unproject_position(Vector3(fort.pos.x, y, fort.pos.y)))
	await create_timer(0.3).timeout
	await _shot("09_captured_settlement")
	if not await _capture_conquest(cw, view):
		return
	quit(0)
