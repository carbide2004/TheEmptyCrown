extends SceneTree
## Headless check for the campaign prologue cinematic (scenes/campaign_intro.tscn + data/campaign_intro.json):
## data integrity, anchors, timeline expansion, a full fast-forwarded playback, skip and replay mode.

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	print("=== Campaign Intro Cinematic Test ===")
	_test_data()
	_test_new_campaign_playback()
	_test_skip_and_replay()
	print("\nSUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)
	return true


func _check(name: String, cond: bool, msg: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % name)
	else:
		_failed += 1
		printerr("[FAIL] %s -- %s" % [name, msg])


func _audio_exists(id: String) -> bool:
	for dir in ["res://assets/audio/cinematic/", "res://assets/audio/"]:
		for ext in [".mp3", ".wav", ".ogg"]:
			if ResourceLoader.exists(String(dir) + id + String(ext)):
				return true
	return false


func _test_data() -> void:
	var data: Dictionary = CampaignIntroView.load_intro_data()
	_check("Intro JSON loads (schema v2)", not data.is_empty() and int(data.get("schema_version", 0)) == 2)
	var moods: Dictionary = data.get("moods", {}) as Dictionary
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()
	var bad: Array[String] = []
	for shot_var in data.get("shots", []) as Array:
		var shot: Dictionary = shot_var as Dictionary
		var sid: String = String(shot.get("id", "?"))
		if shot.has("mood") and not moods.has(String(shot["mood"])):
			bad.append("%s: mood %s" % [sid, shot["mood"]])
		var b: Dictionary = shot.get("battle", {}) as Dictionary
		for f_var in b.get("factions", []) as Array:
			if reg.get_faction(String(f_var)).is_empty():
				bad.append("%s: faction %s" % [sid, f_var])
		for s_var in b.get("squads", []) as Array:
			var uid: String = String((s_var as Dictionary).get("unit", ""))
			if reg.get_unit(uid).is_empty():
				bad.append("%s: unit %s" % [sid, uid])
		for key in ["roster0", "roster1"]:
			for e_var in b.get(key, []) as Array:
				var uid2: String = String((e_var as Array)[0])
				if reg.get_unit(uid2).is_empty():
					bad.append("%s: unit %s" % [sid, uid2])
		var nsq: int = (b.get("squads", []) as Array).size()
		for o_var in b.get("orders", []) as Array:
			var o: Dictionary = o_var as Dictionary
			if nsq > 0 and (int(o.get("squad", 0)) >= nsq or int(o.get("attack", 0)) >= nsq):
				bad.append("%s: order squad index out of range" % sid)
		for c_var in shot.get("cuts", []) as Array:
			var c: Dictionary = c_var as Dictionary
			var fid: String = String(c.get("faction", ""))
			if reg.get_faction(fid).is_empty() or reg.get_faction(String(c.get("enemy", ""))).is_empty():
				bad.append("%s: montage faction %s/%s" % [sid, fid, c.get("enemy", "")])
			if not moods.has(String(c.get("mood", ""))):
				bad.append("%s: montage mood %s" % [sid, c.get("mood", "")])
			if not _audio_exists("vo_%s_%s" % [sid, fid]):
				bad.append("%s: vo for %s" % [sid, fid])
		for i in range((shot.get("lines_en", []) as Array).size()):
			if not _audio_exists("vo_%s_%d" % [sid, i]):
				bad.append("%s: vo line %d" % [sid, i])
		for list_key in ["sfx", "impact_sfx"]:
			for s_var in shot.get(list_key, []) as Array:
				var aid: String = String((s_var as Dictionary).get("id", ""))
				if not _audio_exists(aid):
					bad.append("%s: sfx %s" % [sid, aid])
		for k in ["bed", "ambience"]:
			var aid2: String = String(shot.get(k, ""))
			if not aid2.is_empty() and not _audio_exists(aid2):
				bad.append("%s: %s %s" % [sid, k, aid2])
	_check("All intro moods / factions / units / VO / SFX resolve", bad.is_empty(), ", ".join(bad))


func _make_intro() -> CampaignIntroView:
	var packed: PackedScene = load("res://scenes/campaign_intro.tscn") as PackedScene
	var iv: CampaignIntroView = packed.instantiate() as CampaignIntroView
	iv.change_scene_on_finish = false
	root.add_child(iv)
	return iv


func _test_new_campaign_playback() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("frostmarch", "霜狼佣兵团", 778899)
	GameSession.start_campaign_mode(cw)
	GameSession.intro_replay = false
	var iv: CampaignIntroView = _make_intro()
	_check("Intro view instantiates", iv != null and iv.cuts.size() > 0)
	if iv == null:
		return
	_check("Intro uses the active campaign", iv.campaign == cw)
	# 8 shots with the 6-realm montage expanded: 7 regular + 6 montage cuts = 13.
	_check("Montage expands to six realm cuts", iv.cuts.size() == 13, "cuts=%d" % iv.cuts.size())
	var last: Dictionary = iv.cuts[iv.cuts.size() - 1]
	_check("Last cut is the player's company", String(last.get("type", "")) == "company")
	_check("Every narrated line has a VO stream", _all_lines_voiced(iv))
	var emitted: Array[bool] = [false]
	iv.finished.connect(func() -> void: emitted[0] = true)
	var seen: Dictionary = {}
	var steps: int = 0
	while not iv.is_finished() and steps < 20000:
		iv.advance_time(1.0 / 20.0)
		seen[iv.current_cut_index()] = true
		steps += 1
	_check("Full playback reaches the end and emits finished", iv.is_finished() and emitted[0], "steps=%d" % steps)
	_check("Every cut was played", seen.size() == iv.cuts.size(), "seen=%d" % seen.size())
	iv.queue_free()


func _test_skip_and_replay() -> void:
	GameSession.intro_replay = true
	var iv: CampaignIntroView = _make_intro()
	_check("Replay mode skips the company shot", iv.cuts.size() == 12, "cuts=%d" % iv.cuts.size())
	iv.advance_time(2.0)
	iv.next_shot()
	iv.advance_time(1.0)
	_check("next_shot advances to the following cut", iv.current_cut_index() == 1, "idx=%d" % iv.current_cut_index())
	iv.skip_all()
	for _i in range(40):
		iv.advance_time(0.05)
	_check("skip_all finishes the prologue", iv.is_finished())
	_check("Replay flag is cleared after finishing", not GameSession.intro_replay)
	iv.queue_free()


func _all_lines_voiced(iv: CampaignIntroView) -> bool:
	for cut in iv.cuts:
		for ln_var in cut.get("schedule", []) as Array:
			var ln: Dictionary = ln_var as Dictionary
			if not String(ln.get("en", "")).is_empty() and String(ln.get("vo", "")).is_empty():
				printerr("unvoiced: ", cut.get("id", ""), " ", ln.get("en", ""))
				return false
	return true
