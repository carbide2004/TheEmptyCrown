extends SceneTree
## UI screenshot tool (needs a rendering window, so run WITHOUT --headless).
## Usage:
##   godot --path . -s tests/ui_screenshot.gd -- --which=battle_tut --out=build/_shots/x.png
##        [--frames=120] [--step=0] [--size=1600x900] [--unpause]
##   --which: menu | battle_tut | campaign_tut
##   --step:  jump the active tutorial to this step index before capturing
##   --finish: (battle) mark the battle tutorial won and fire the "tutorial finished" flow
##   --orders: (battle) select the first two player squads and give them queued move/attack
##             orders, to preview selection rings and route markers

var _args: Dictionary = {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a)
		if s.begins_with("--"):
			s = s.substr(2)
			var eq: int = s.find("=")
			if eq < 0:
				_args[s] = "1"
			else:
				_args[s.substr(0, eq)] = s.substr(eq + 1)
	_run()


func _run() -> void:
	await process_frame
	var size_s: PackedStringArray = String(_args.get("size", "1600x900")).split("x")
	if size_s.size() == 2:
		root.get_window().size = Vector2i(int(size_s[0]), int(size_s[1]))
	var which: String = String(_args.get("which", "menu"))
	var step: int = int(_args.get("step", "-1"))
	match which:
		"battle_tut":
			GameSession.start_tutorial_skirmish_mode()
			if step >= 0:
				GameSession.tutorial.step_index = step
			change_scene_to_file("res://scenes/battle.tscn")
		"campaign_tut":
			var reg: DataRegistry = DataRegistry.new()
			reg.load_all()
			var cw: CampaignWorld = CampaignWorld.new()
			cw.start_tutorial_campaign(reg)
			GameSession.tutorial.start_full_tutorial()
			if step >= 0:
				GameSession.tutorial.step_index = step
			if _args.has("orders"):
				cw.player.target_pos = cw.player.pos + Vector2(40.0, -26.0)
				cw.player.is_moving = true
			GameSession.start_campaign_mode(cw)
			change_scene_to_file("res://scenes/campaign.tscn")
		_:
			change_scene_to_file("res://scenes/main_menu.tscn")
	var frames: int = int(_args.get("frames", "120"))
	for _i in range(frames):
		await process_frame
	if _args.has("orders"):
		var bv: Node = current_scene
		var w: BattleWorld = bv.get("world") as BattleWorld
		if w != null:
			var ids: Array[int] = []
			var enemy_id: int = -1
			for sq in w.squads:
				if sq.team == 0 and ids.size() < 2:
					ids.append(sq.id)
				elif sq.team == 1 and enemy_id < 0:
					enemy_id = sq.id
			for k in range(ids.size()):
				var sq: SquadSim = w.get_squad(ids[k])
				var c: Vector2 = sq.get_centroid()
				var fwd: Vector2 = Vector2(0.0, -1.0) if c.y > 0.0 else Vector2(0.0, 1.0)
				sq.issue_move(c + fwd * 14.0 + Vector2(6.0 - 12.0 * k, 0.0), fwd)
				sq.queue_move(c + fwd * 24.0 + Vector2(14.0 - 28.0 * k, 0.0), fwd)
				if k == 0 and enemy_id >= 0:
					sq.queue_attack(enemy_id)
			bv.set("selected_squad_ids", ids)
		for _i in range(20):
			await process_frame
	if _args.has("debug"):
		var dw: BattleWorld = current_scene.get("world") as BattleWorld if current_scene != null else null
		if dw != null:
			for dsq in dw.squads:
				print("SQ ", dsq.team, " ", dsq.unit_id, " ", dsq.get_centroid(), " order=", dsq.order, " alive=", dsq.get_alive_count())
			var cam: RTSCamera = current_scene.get("rts_camera") as RTSCamera
			print("CAM focus=", cam.focus_xz, " dist=", cam.distance, " yaw=", cam.yaw_rad)
		var tp: Node = root.find_child("TutorialGuidePanel", true, false)
		if tp != null:
			print("TP visible=", (tp as Control).visible, " vis_tree=", (tp as Control).is_visible_in_tree(), " rect=", (tp as Control).get_global_rect())
			var card: Control = tp.find_child("TutorialCard", true, false) as Control
			if card != null:
				print("CARD visible=", card.visible, " rect=", card.get_global_rect(), " active=", GameSession.tutorial.active, " track=", GameSession.tutorial.track, " collapsed=", GameSession.tutorial.collapsed)
	if _args.has("finish"):
		GameSession.tutorial.report_action("battle_victory")
		current_scene.call("_on_tutorial_finished", "battle")
		var hud: Node = current_scene.get("hud")
		if hud != null:
			(hud.get("tutorial_panel") as TutorialGuidePanel).refresh()
		for _i in range(40):
			await process_frame
	var out: String = String(_args.get("out", "build/_shots/shot.png"))
	if not out.is_absolute_path():
		out = ProjectSettings.globalize_path("res://" + out)
	root.get_viewport().get_texture().get_image().save_png(out)
	print("SHOT ", out)
	quit(0)
