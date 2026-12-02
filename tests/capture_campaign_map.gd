extends SceneTree
## Renders stills of the campaign overworld for visual QA (needs a window: run WITHOUT --headless).
##   godot --path . -s tests/capture_campaign_map.gd -- --out=build/_shots/map [--size=1600x900] [--hud]
## Each view is [focus_x, focus_z, distance, yaw_deg, pitch_offset_deg].
## --settlements=town,castle,village  also shoots a close-up of the nearest settlement of each kind.

const VIEWS: Array = [
	["overview", 0.0, 0.0, 270.0, 0.0, 0.0],
	["start", -1.0, -1.0, 54.0, 0.0, 0.0],
	["mountains", -32.0, -96.0, 70.0, 30.0, -6.0],
	["coast_west", -150.0, 20.0, 80.0, -40.0, -4.0],
	["snow_north", 60.0, -120.0, 90.0, 15.0, -2.0],
	["desert_south", 40.0, 120.0, 90.0, 200.0, -2.0],
	["town_close", 0.0, 0.0, 26.0, 25.0, -10.0],
]

var _args: Dictionary = {}


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s: String = String(a).trim_prefix("--")
		var eq: int = s.find("=")
		_args[s if eq < 0 else s.substr(0, eq)] = "1" if eq < 0 else s.substr(eq + 1)
	_run()


func _run() -> void:
	await process_frame
	var size_s: PackedStringArray = String(_args.get("size", "1600x900")).split("x")
	root.get_window().size = Vector2i(int(size_s[0]), int(size_s[1]))
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign(String(_args.get("faction", "aurelia")), "穹下自由佣兵团", 424242)
	GameSession.start_campaign_mode(cw)
	GameSession.has_saved_camera = false
	change_scene_to_file("res://scenes/campaign.tscn")
	for _i in range(6):
		await process_frame
	var cv: Node = current_scene
	var rig: CampaignCamera = cv.get("cam_rig") as CampaignCamera
	if not _args.has("hud"):
		for ch in cv.get_children():
			if ch is CanvasLayer:
				(ch as CanvasLayer).visible = false
	var out_dir: String = String(_args.get("out", "build/_shots/map"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_dir))
	var only: PackedStringArray = String(_args.get("views", "")).split(",", false)
	for v_var in VIEWS:
		var v: Array = v_var as Array
		if not only.is_empty() and not only.has(String(v[0])):
			continue
		var focus: Vector2 = Vector2(float(v[1]), float(v[2]))
		if String(v[0]) == "start" or String(v[0]) == "town_close":
			focus = cw.player.pos if String(v[0]) == "start" else _nearest_town(cw)
		rig.reset_to(focus, float(v[3]), deg_to_rad(float(v[4])), float(v[5]))
		for _k in range(20):
			await process_frame
		var img: Image = root.get_viewport().get_texture().get_image()
		var path: String = "res://%s/%s.png" % [out_dir, String(v[0])]
		img.save_png(ProjectSettings.globalize_path(path))
		print("saved ", path)
	for kind in String(_args.get("settlements", "")).split(",", false):
		var best: CampaignSettlement = null
		var bd: float = INF
		for st in cw.settlements:
			if st.kind == kind and st.pos.distance_squared_to(cw.player.pos) < bd:
				bd = st.pos.distance_squared_to(cw.player.pos)
				best = st
		if best == null:
			continue
		rig.reset_to(best.pos, 22.0, deg_to_rad(35.0), -12.0)
		for _k in range(20):
			await process_frame
		var path2: String = "res://%s/close_%s.png" % [out_dir, kind]
		root.get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(path2))
		print("saved ", path2)
	quit(0)


func _nearest_town(cw: CampaignWorld) -> Vector2:
	var best: Vector2 = cw.player.pos
	var bd: float = INF
	for s in cw.settlements:
		if s.kind == "town" and s.pos.distance_squared_to(cw.player.pos) < bd:
			bd = s.pos.distance_squared_to(cw.player.pos)
			best = s.pos
	return best
