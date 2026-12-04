extends SceneTree
## Captures the main campaign UI states for interaction/UX review (needs a window: run WITHOUT --headless).
##   godot --path . -s tests/capture_campaign_ui.gd -- [--out=build/_shots/ui] [--size=1600x900]
## Shots include town/castle garrisons, garrison transfer and the map hover card.

var _args: Dictionary = {}
var _out: String = ""


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a).trim_prefix("--")
		var eq: int = s.find("=")
		_args[s if eq < 0 else s.substr(0, eq)] = "1" if eq < 0 else s.substr(eq + 1)
	_run()


func _shot(name: String) -> void:
	for _k in range(12):
		await process_frame
	var path: String = "%s/%s.png" % [_out, name]
	root.get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)


func _nearest(cw: CampaignWorld, kind: String) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var bd: float = INF
	for st in cw.settlements:
		if st.kind == kind and st.pos.distance_squared_to(cw.player.pos) < bd:
			bd = st.pos.distance_squared_to(cw.player.pos)
			best = st
	return best


func _find_button(scope: Node, caption: String) -> Button:
	for node in scope.find_children("*", "Button", true, false):
		var button: Button = node as Button
		if button.text == caption:
			return button
	return null


func _press_button(scope: Node, caption: String) -> bool:
	var button: Button = _find_button(scope, caption)
	if button == null or button.disabled:
		push_error("Button unavailable: " + caption)
		return false
	button.pressed.emit()
	return true


func _capture_garrison_hover(cw: CampaignWorld, s: CampaignSettlement, view: CampaignView, shot: String) -> bool:
	view.cam_rig.reset_to(s.pos, 42.0)
	for _i in range(4):
		await process_frame
	var y: float = cw.terrain.get_height(s.pos.x, s.pos.y) + 4.0
	root.warp_mouse(view.cam_rig.camera.unproject_position(Vector3(s.pos.x, y, s.pos.y)))
	await create_timer(0.3).timeout
	var hover: PanelContainer = view.hud.find_child("SettlementHover", true, false) as PanelContainer
	if not hover.visible:
		push_error("Garrison map hover did not appear at " + s.id)
		return false
	await _shot(shot)
	return true


func _capture_garrison(cw: CampaignWorld, cap: CampaignSettlement, view: CampaignView, tex: Dictionary) -> bool:
	var modal: CampaignSettlementModal = view.hud.settlement_modal
	var previous_pos: Vector2 = cw.player.pos
	var previous_focus: Vector2 = view.cam_rig.focus_xz
	var previous_distance: float = view.cam_rig.distance
	var previous_yaw: float = view.cam_rig.yaw_rad
	var previous_pitch: float = view.cam_rig.pitch_offset_deg
	var previous_owner: String = cap.owner_lord_id
	cap.owner_lord_id = cw.player.id
	cw.player.pos = cap.pos
	view.hud.dismiss_callout()
	if not await _capture_garrison_hover(cw, cap, view, "garrison_map_hover"):
		return false

	modal.open_for_settlement(cw, cap, tex)
	if not _press_button(modal, "驻军"):
		return false
	await _shot("garrison_town")
	var before: int = cap.get_garrison_total()
	if not _press_button(modal, "存入 1") or cap.get_garrison_total() != before + 1:
		push_error("Garrison deposit button did not transfer a soldier.")
		return false
	await _shot("garrison_after_deposit")
	if not _press_button(modal, "取出 1") or cap.get_garrison_total() != before:
		push_error("Garrison withdraw button did not transfer a soldier.")
		return false
	await _shot("garrison_after_withdraw")
	modal.close_modal()
	cap.owner_lord_id = previous_owner

	for s in cw.settlements:
		if s.kind == "castle" and cw.is_faction_hostile_to_player(s.faction_id):
			cw.player.pos = s.pos
			if not await _capture_garrison_hover(cw, s, view, "garrison_hostile_map_hover"):
				return false
			modal.open_for_settlement(cw, s, tex)
			if not _press_button(modal, "驻军"):
				return false
			await _shot("garrison_hostile_castle")
			modal.close_modal()
			break
	cw.player.pos = previous_pos
	view.cam_rig.reset_to(previous_focus, previous_distance, previous_yaw, previous_pitch)
	return true


func _run() -> void:
	await process_frame
	var size_s: PackedStringArray = String(_args.get("size", "1600x900")).split("x")
	root.get_window().size = Vector2i(int(size_s[0]), int(size_s[1]))
	_out = ProjectSettings.globalize_path("res://" + String(_args.get("out", "build/_shots/ui")))
	DirAccess.make_dir_recursive_absolute(_out)
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "穹下自由佣兵团", 424242)
	# Give the party some history so modals show realistic content
	cw.player.add_troops("aurelia_levy", 6, 2, 260)
	cw.player.add_prisoners("outlaw_looter", 4, 40)
	GameSession.start_campaign_mode(cw)
	GameSession.has_saved_camera = false
	change_scene_to_file("res://scenes/campaign.tscn")
	for _i in range(8):
		await process_frame
	var cv: Node = current_scene
	var hud: CampaignHUD = cv.get("hud") as CampaignHUD
	var tex: Dictionary = cv.get("_unit_textures") as Dictionary
	cw.time_paused = true
	await _shot("hud")

	for kind in ["town", "village", "castle"]:
		var s: CampaignSettlement = _nearest(cw, kind)
		if s != null:
			hud.settlement_modal.open_for_settlement(cw, s, tex)
			await _shot(kind)
			hud.settlement_modal.close_modal()

	var b: CampaignParty = cw.find_nearest_weak_bandit(cw.player.pos)
	if b != null:
		hud.battle_group_modal.open_encounter(cw, b, tex)
		await _shot("encounter")
		hud.battle_group_modal.close_modal()

	hud.party_modal.open_modal(cw, tex)
	await _shot("party")
	hud.party_modal.close_modal()
	hud.character_modal.open_modal(cw, tex)
	await _shot("character")
	hud.character_modal.close_modal()

	if b != null:
		var deb: Dictionary = cw.resolve_auto_battle(b.id, cw.get_initial_battle_groups_for_player())
		hud.show_post_battle_debrief(deb)
		await _shot("debrief")
		hud.close_debrief()

	# Kingdom wars: vassal of Aurelia at war with Frostmarch, a captive lord, quests, a hostile lord & a raid target
	cw.diplomacy.declare_war("aurelia", "frostmarch", 2, "奥德里克王指控霜原毒杀先王赫里克")
	cw.announce_war("aurelia", "frostmarch", "奥德里克王指控霜原毒杀先王赫里克")
	cw.diplomacy.declare_war("greystone", "valgard", 3, "北海渔场争端")
	cw.announce_war("greystone", "valgard", "北海渔场争端")
	cw.player.renown = 220
	cw.faction_relations["aurelia"] = 45
	cw.swear_vassal_oath("aurelia")
	var f_lord: CampaignParty = null
	var f_lord2: CampaignParty = null
	for l in cw.lords:
		if l.faction_id == "frostmarch":
			if f_lord == null:
				f_lord = l
			elif f_lord2 == null:
				f_lord2 = l
	cw.diplomacy.data["captivity"]["base_capture_chance"] = 1.0
	cw._defeat_party_after_player_battle(f_lord2)
	for sid in cw.quests.offers.keys().slice(0, 2):
		cw.quests.accept(cw, String(sid), cw.get_current_day())
	hud.kingdom_modal.open_modal(cw, CampaignKingdomModal.TAB_REALM)
	await _shot("kingdom")
	hud.kingdom_modal.open_modal(cw, CampaignKingdomModal.TAB_JOURNAL)
	await _shot("journal")
	hud.kingdom_modal.close_modal()
	var cap: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	hud.settlement_modal.open_for_settlement(cw, cap, tex)
	hud.settlement_modal.set("_town_tab", "court")
	hud.settlement_modal.call("_refresh")
	await _shot("town_court")
	hud.settlement_modal.close_modal()
	if not await _capture_garrison(cw, cap, cv as CampaignView, tex):
		quit(1)
		return
	var fv: CampaignSettlement = null
	for st in cw.settlements:
		if st.kind == "village" and st.faction_id == "frostmarch":
			fv = st
			break
	hud.settlement_modal.open_for_settlement(cw, fv, tex)
	await _shot("village_raid")
	hud.settlement_modal.close_modal()
	f_lord.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(2.0, 0.0))
	hud.battle_group_modal.open_encounter(cw, f_lord, tex)
	await _shot("encounter_lord")
	hud.battle_group_modal.close_modal()
	var g_lord: CampaignParty = null
	var v_lord: CampaignParty = null
	for l2 in cw.lords:
		if l2.faction_id == "greystone" and g_lord == null and l2.is_active_on_map():
			g_lord = l2
		if l2.faction_id == "valgard" and v_lord == null and l2.is_active_on_map():
			v_lord = l2
	g_lord.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(-3.0, 1.0))
	v_lord.pos = g_lord.pos
	var ob: OverworldBattle = cw.start_overworld_battle(g_lord, v_lord)
	if ob != null:
		hud.battle_group_modal.open_join_battle(cw, ob, tex)
		await _shot("join_choose_side")
		hud.battle_group_modal.close_modal()
	hud.refresh_hud(cw, cw.player.pos)
	await _shot("hud_war")
	quit(0)
