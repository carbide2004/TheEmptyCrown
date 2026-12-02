extends SceneTree
## Renders stills of the campaign prologue for visual QA (needs a window: run WITHOUT --headless).
##   godot --path . -s tests/capture_intro.gd -- --out=build/_shots/intro [--at=0.62] [--cuts=0,3,7] [--size=1600x900]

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
	GameSession.intro_replay = false
	var iv: CampaignIntroView = (load("res://scenes/campaign_intro.tscn") as PackedScene).instantiate() as CampaignIntroView
	iv.change_scene_on_finish = false
	root.add_child(iv)
	iv.set_process(false)
	var out_dir: String = String(_args.get("out", "build/_shots/intro"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_dir))
	var fracs: PackedStringArray = String(_args.get("at", "0.62")).split(",")
	var only: PackedStringArray = String(_args.get("cuts", "")).split(",", false)
	for i in range(iv.cuts.size()):
		if not only.is_empty() and not only.has(str(i)):
			continue
		for f_s in fracs:
			var dur: float = float(iv.cuts[i].get("duration", 1.0))
			iv.seek(i, dur * float(f_s))
			for _k in range(12):
				await process_frame
			iv.seek(i, dur * float(f_s))
			await process_frame
			await process_frame
			var img: Image = root.get_viewport().get_texture().get_image()
			var path: String = "res://%s/cut%02d_%s_%s.png" % [out_dir, i, String(iv.cuts[i].get("id", "")), f_s]
			img.save_png(ProjectSettings.globalize_path(path))
			print("saved ", path)
	quit(0)
