extends SceneTree
## Opt-in render benchmark: godot --path . -s tests/benchmark_scene_performance.gd -- --hold=2.0 --verify-reuse
## --map-only measures resting map frame time at two zoom levels with VSync disabled.
## --intro-only enters the replay from the actual main menu and measures its first frame and cuts.
## Use the same display settings for comparisons. This campaign never autosaves.

const CAMPAIGN: String = "res://scenes/campaign.tscn"
const INTRO: String = "res://scenes/campaign_intro_2d.tscn"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var hold_seconds: float = 1.5
	var map_only: bool = false
	var intro_only: bool = false
	var verify_reuse: bool = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hold="):
			hold_seconds = maxf(0.2, arg.trim_prefix("--hold=").to_float())
		elif arg == "--map-only":
			map_only = true
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		elif arg == "--verify-reuse":
			verify_reuse = true
		elif arg == "--intro-only":
			intro_only = true

	if intro_only:
		change_scene_to_file("res://scenes/main_menu.tscn")
		await scene_changed
		for _i in range(60):
			await process_frame
		await _sample_intro(hold_seconds)
		return

	var campaign: CampaignWorld = CampaignWorld.new()
	if not campaign.start_new_campaign("frostmarch", "Performance probe", 778899):
		quit(1)
		return
	campaign.is_tutorial_campaign = true
	GameSession.start_campaign_mode(campaign)
	var start_us: int = Time.get_ticks_usec()
	change_scene_to_file(CAMPAIGN)
	await scene_changed
	print("campaign_initial_ms=%.2f" % _ms_since(start_us))
	if map_only:
		var map: CampaignView = current_scene as CampaignView
		campaign.time_paused = true
		await _sample_map(map, "near", campaign.player.pos, 54.0)
		await _sample_map(map, "overview", Vector2.ZERO, CampaignCamera.MAX_DISTANCE)
		GameSession.clear_all()
		quit()
		return

	for i in range(2):
		var map: CampaignView = current_scene as CampaignView
		var mesh_id: int = map.map_mesh.get_instance_id()
		map.cam_rig.reset_to(campaign.player.pos, 50.0, 0.35, 9.5)
		var enemy: CampaignParty = campaign.bandits[i]
		map._on_encounter_fight(enemy.id, campaign.get_initial_battle_groups_for_player())
		await scene_changed
		var battle: BattleView = current_scene as BattleView
		if verify_reuse and (not is_instance_valid(map) or map.is_inside_tree()):
			push_error("Campaign map should stay detached during the battle.")
			quit(1)
			return
		await process_frame
		start_us = Time.get_ticks_usec()
		battle._on_retreat_to_campaign()
		await scene_changed
		var returned: CampaignView = current_scene as CampaignView
		var reused: bool = returned.map_mesh.get_instance_id() == mesh_id
		print("campaign_return_%d_ms=%.2f reused_map=%s" % [i + 1, _ms_since(start_us), reused])
		if (verify_reuse and not reused) or not returned.hud.is_debrief_open() or GameSession.mode != "campaign" \
				or not returned.cam_rig.camera.is_current() or not is_equal_approx(returned.cam_rig.pitch_offset_deg, 9.5):
			push_error("Battle return failed map reuse, debrief, session, or camera verification.")
			quit(1)
			return
		returned.hud.close_debrief()

	await _sample_intro(hold_seconds)


func _sample_intro(hold_seconds: float) -> void:
	var start_us: int = Time.get_ticks_usec()
	var menu: MainMenuView = current_scene as MainMenuView
	if menu != null:
		menu._on_watch_intro()
	else:
		GameSession.intro_replay = true
		change_scene_to_file(INTRO)
	await scene_changed
	var intro: CampaignIntro2DView = current_scene as CampaignIntro2DView
	intro.change_scene_on_finish = false
	print("intro_initial_ms=%.2f" % _ms_since(start_us))
	var frames: Array[float] = []
	var cuts_seen: int = 1
	var index: int = 0
	var previous_us: int = Time.get_ticks_usec()
	var cut_started_us: int = previous_us
	var requested_next: bool = false
	while not intro.is_finished():
		await process_frame
		var now_us: int = Time.get_ticks_usec()
		var frame_ms: float = float(now_us - previous_us) / 1000.0
		previous_us = now_us
		if cuts_seen == 1 and frames.is_empty():
			print("intro_first_frame_ms=%.2f" % frame_ms)
		if index != intro.current_cut_index():
			_print_frame_stats(String(intro.cuts[index]["id"]), frames)
			index = intro.current_cut_index()
			print("intro_cut=%s switch_frame_ms=%.2f" % [intro.cuts[index]["id"], frame_ms])
			cut_started_us = now_us
			requested_next = false
			cuts_seen += 1
			frames.clear()
		else:
			frames.append(frame_ms)
		if not requested_next and _ms_since(cut_started_us) >= hold_seconds * 1000.0:
			requested_next = true
			intro.next_shot()
	_print_frame_stats(String(intro.cuts[index]["id"]), frames)
	print("intro_cuts_seen=%d" % cuts_seen)
	GameSession.clear_all()
	quit(0 if cuts_seen == intro.cuts.size() else 1)


static func _ms_since(start_us: int) -> float:
	return float(Time.get_ticks_usec() - start_us) / 1000.0


func _sample_map(map: CampaignView, label: String, focus: Vector2, distance: float) -> void:
	map.cam_rig.reset_to(focus, distance)
	for _i in range(60):
		await process_frame
	var frames: Array[float] = []
	var start_us: int = Time.get_ticks_usec()
	for _i in range(180):
		await process_frame
		frames.append(_ms_since(start_us))
		start_us = Time.get_ticks_usec()
	_print_frame_stats("map_" + label, frames)
	print("map_%s_visible_triangles=%d shadow_triangles=%d visible_draws=%d shadow_draws=%d" % [
		label,
		root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
		root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
		root.get_render_info(Viewport.RENDER_INFO_TYPE_SHADOW, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
	])


static func _print_frame_stats(cut_id: String, frames: Array[float]) -> void:
	if frames.is_empty():
		return
	frames.sort()
	print("frames=%s n=%d median_ms=%.2f p95_ms=%.2f max_ms=%.2f" % [
		cut_id, frames.size(), frames[frames.size() / 2], frames[int((frames.size() - 1) * 0.95)], frames.back(),
	])
