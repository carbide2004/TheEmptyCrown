extends SceneTree
## Captures the main campaign UI states for interaction/UX review (needs a window: run WITHOUT --headless).
##   godot --path . -s tests/capture_campaign_ui.gd -- [--out=build/_shots/ui] [--size=1600x900]
## Shots: hud, town, village, castle, encounter, party, character, debrief.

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
	quit(0)
