extends SceneTree
## Headless verification for the 2D animated campaign prologue cutscene system
## (scenes/campaign_intro_2d.tscn + data/campaign_intro_2d.json + assets/shaders/intro_2d_plate.gdshader):
## schema & 10-shot plate textures, shader compilation, particle presets & transitions,
## new-campaign vs replay placeholder substitution, seek / next_shot / skip_all, and full playback.

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	print("=== Campaign Intro 2D Cutscene Test ===")
	_test_data_and_assets()
	_test_shader_and_particles()
	_test_new_campaign_playback()
	_test_replay_seek_next_and_skip()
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


func _test_data_and_assets() -> void:
	var data: Dictionary = CampaignIntro2DView.load_intro_data()
	_check("Intro 2D JSON loads (schema v1)", not data.is_empty() and int(data.get("schema_version", 0)) == 1)
	var shots: Array = data.get("shots", []) as Array
	_check("Intro 2D defines 10 shots", shots.size() == 10, "shots=%d" % shots.size())

	var image_dir: String = String(data.get("image_dir", "res://assets/cinematic_2d/"))
	var bad_plates: Array[String] = []
	var bad_schema: Array[String] = []
	var valid_transitions: Array[String] = ["fade", "crossfade", "ink_wipe", "burn_flash", "smash_cut"]
	for i: int in range(shots.size()):
		var shot: Dictionary = shots[i] as Dictionary
		var sid: String = String(shot.get("id", ""))
		var img_file: String = String(shot.get("image", ""))
		if sid.is_empty() or img_file.is_empty():
			bad_schema.append("shot#%d missing id/image" % i)
		var trans: String = String(shot.get("transition", ""))
		if not valid_transitions.has(trans):
			bad_schema.append("%s invalid transition '%s'" % [sid, trans])
		var fx: Dictionary = shot.get("fx", {}) as Dictionary
		var preset: String = String(fx.get("particles", ""))
		if not CampaignIntro2DView.Intro2DParticles.VALID_PRESETS.has(preset):
			bad_schema.append("%s invalid particle preset '%s'" % [sid, preset])
		var lines_zh: Array = shot.get("lines", []) as Array
		var lines_en: Array = shot.get("lines_en", []) as Array
		if lines_zh.is_empty() or lines_zh.size() != lines_en.size():
			bad_schema.append("%s zh/en line count mismatch (%d vs %d)" % [sid, lines_zh.size(), lines_en.size()])
		var tex: Texture2D = ViewAssetUtils.load_texture(image_dir + img_file)
		if tex == null or tex.get_width() < 1280 or tex.get_height() < 720:
			bad_plates.append("%s (%s)" % [sid, img_file])
	_check("All 10 shot schemas (transitions, particles, lines) valid", bad_schema.is_empty(), ", ".join(bad_schema))
	_check("All 10 2D plates load cleanly (>=1280x720)", bad_plates.is_empty(), ", ".join(bad_plates))

	# Verify all BGM, ambience, SFX, and VO mp3 files exist and load with positive duration.
	var audio_dir: String = String(data.get("audio_dir", "res://assets/audio/cinematic_2d/"))
	var missing_audio: Array[String] = []
	var checked_ids: Dictionary = {}
	for i: int in range(shots.size()):
		var shot: Dictionary = shots[i] as Dictionary
		var sid: String = String(shot.get("id", ""))
		var audio_ids: Array[String] = []
		var bgm_id: String = String(shot.get("bgm", ""))
		if not bgm_id.is_empty():
			audio_ids.append(bgm_id)
		var amb_id: String = String(shot.get("ambience", ""))
		if not amb_id.is_empty():
			audio_ids.append(amb_id)
		for sfx_var: Variant in shot.get("sfx", []) as Array:
			var sfx_id: String = String((sfx_var as Dictionary).get("id", ""))
			if not sfx_id.is_empty():
				audio_ids.append(sfx_id)
		var lines_en: Array = shot.get("lines_en", []) as Array
		for li: int in range(lines_en.size()):
			audio_ids.append("vo_%s_%d" % [sid, li])
		for aid: String in audio_ids:
			if checked_ids.has(aid):
				continue
			checked_ids[aid] = true
			var apath: String = audio_dir + aid + ".mp3"
			if not FileAccess.file_exists(apath):
				missing_audio.append(aid)
				continue
			var st: AudioStream = load(apath) as AudioStream
			if st == null or st.get_length() <= 0.1:
				missing_audio.append("%s(bad_stream)" % aid)
	_check("All 35 ElevenLabs BGM/Amb/SFX/VO audio files load cleanly", checked_ids.size() == 35 and missing_audio.is_empty(), "checked=%d missing=%s" % [checked_ids.size(), ", ".join(missing_audio)])


func _test_shader_and_particles() -> void:
	var shader: Shader = load(CampaignIntro2DView.PLATE_SHADER_PATH) as Shader
	_check("Plate shader loads cleanly", shader != null and not shader.code.is_empty())
	if shader != null:
		var mat: ShaderMaterial = ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("candle_flicker", 0.25)
		mat.set_shader_parameter("heat_shimmer", 0.20)
		mat.set_shader_parameter("wind_wave", 0.15)
		mat.set_shader_parameter("wipe_mode", 1)
		mat.set_shader_parameter("wipe_progress", 0.5)
		_check("Plate ShaderMaterial accepts uniform parameters", is_equal_approx(float(mat.get_shader_parameter("wipe_progress")), 0.5))

	var particles: CampaignIntro2DView.Intro2DParticles = CampaignIntro2DView.Intro2DParticles.new()
	root.add_child(particles)
	var all_ok: bool = true
	for preset: String in CampaignIntro2DView.Intro2DParticles.VALID_PRESETS:
		particles.set_preset(preset, false)
		if particles.get_preset() != preset:
			all_ok = false
		for _step_i: int in range(6):
			particles.step(0.05)
	_check("All 9 atmospheric particle presets step without error", all_ok)
	particles.queue_free()


func _make_intro() -> CampaignIntro2DView:
	var packed: PackedScene = load("res://scenes/campaign_intro_2d.tscn") as PackedScene
	var iv: CampaignIntro2DView = packed.instantiate() as CampaignIntro2DView
	iv.change_scene_on_finish = false
	root.add_child(iv)
	return iv


func _test_new_campaign_playback() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "金狮铁卫团", 778899)
	GameSession.start_campaign_mode(cw)
	GameSession.intro_replay = false
	var iv: CampaignIntro2DView = _make_intro()
	_check("Intro 2D view instantiates with 10 cuts", iv != null and iv.cuts.size() == 10, "cuts=%d" % (iv.cuts.size() if iv != null else -1))
	if iv == null:
		return
	_check("New campaign binds active CampaignWorld", iv.campaign == cw)

	# Verify placeholder substitution & departure subtitle for new campaign
	var dep: Dictionary = iv.cuts[iv.cuts.size() - 1]
	_check("Last shot is departure type", String(dep.get("type", "")) == "departure")
	_check("Departure place uses player company name", String(dep.get("place", "")) == "金狮铁卫团", "place=%s" % String(dep.get("place", "")))
	var dep_sub: String = String(dep.get("sub", ""))
	_check("Departure sub shows starting kingdom & town", dep_sub.begins_with("自奥瑞恩王国") and dep_sub.ends_with("启程"), "sub=%s" % dep_sub)
	var dep_sched: Array = dep.get("schedule", []) as Array
	var first_line: String = String((dep_sched[0] as Dictionary).get("zh", "")) if not dep_sched.is_empty() else ""
	_check("Departure narration substitutes town name (no raw placeholder)", first_line.find("{town_or_gate}") == -1 and first_line.find("{company_or_default}") == -1, first_line)

	# Verify full timeline playback traverses all 10 shots (all transition modes) and emits finished
	var emitted: Array[bool] = [false]
	iv.finished.connect(func() -> void: emitted[0] = true)
	var seen: Dictionary = {}
	var steps: int = 0
	while not iv.is_finished() and steps < 8000:
		iv.advance_time(1.0 / 20.0)
		seen[iv.current_cut_index()] = true
		steps += 1
	_check("Full playback reaches end and emits finished", iv.is_finished() and emitted[0], "steps=%d" % steps)
	_check("Every one of the 10 cuts played", seen.size() == 10, "seen=%d" % seen.size())
	iv.queue_free()


func _test_replay_seek_next_and_skip() -> void:
	GameSession.intro_replay = true
	var iv: CampaignIntro2DView = _make_intro()
	_check("Replay mode retains all 10 cuts", iv.cuts.size() == 10, "cuts=%d" % iv.cuts.size())

	var dep: Dictionary = iv.cuts[iv.cuts.size() - 1]
	_check("Replay departure falls back to 无名佣兵团", String(dep.get("place", "")) == "无名佣兵团", "place=%s" % String(dep.get("place", "")))
	var dep_sched: Array = dep.get("schedule", []) as Array
	var first_line: String = String((dep_sched[0] as Dictionary).get("zh", "")) if not dep_sched.is_empty() else ""
	_check("Replay narration falls back to 城外", first_line.find("城外") != -1 and first_line.find("{town_or_gate}") == -1, first_line)
	_check("Replay departure omits campaign sub", String(dep.get("sub", "")).is_empty(), "sub=%s" % String(dep.get("sub", "")))

	# Test seek across key shots (ink_wipe, burn_flash, smash_cut, title, departure)
	iv.seek(5, 2.2)
	_check("seek jumps directly to shot 5 (south_brazier)", iv.current_cut_index() == 5, "idx=%d" % iv.current_cut_index())
	iv.advance_time(0.2)
	iv.seek(8, 1.5)
	_check("seek jumps directly to shot 8 (title)", iv.current_cut_index() == 8, "idx=%d" % iv.current_cut_index())
	iv.seek(0, 1.0)
	_check("seek returns to shot 0", iv.current_cut_index() == 0)

	# Test next_shot
	iv.next_shot()
	iv.advance_time(0.35)
	_check("next_shot advances from 0 to 1", iv.current_cut_index() == 1, "idx=%d" % iv.current_cut_index())
	iv.next_shot()
	iv.advance_time(0.35)
	_check("second next_shot advances to 2", iv.current_cut_index() == 2, "idx=%d" % iv.current_cut_index())

	# Test skip_all
	var emitted: Array[bool] = [false]
	iv.finished.connect(func() -> void: emitted[0] = true)
	iv.skip_all()
	for _i: int in range(40):
		iv.advance_time(0.05)
	_check("skip_all finishes prologue and emits finished", iv.is_finished() and emitted[0])
	_check("Replay flag is cleared after finishing", not GameSession.intro_replay)
	iv.queue_free()
