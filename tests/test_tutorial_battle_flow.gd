extends SceneTree
## Headless end-to-end check of the staged battle tutorial (data/tutorial_battle.json):
## loads the real battle scene, walks the tutorial steps and verifies that enemies arrive
## per stage, the battle is held open until the final step, and it can then be won.
## Usage: godot --headless --path . -s tests/test_tutorial_battle_flow.gd

var _pass: int = 0
var _fail: int = 0


func _check(name: String, ok: bool) -> void:
	if ok:
		_pass += 1
		print("[PASS] ", name)
	else:
		_fail += 1
		print("[FAIL] ", name)


func _initialize() -> void:
	_run()


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


func _enemy_squads(w: BattleWorld) -> int:
	var n: int = 0
	for sq in w.squads:
		if sq.team == 1:
			n += 1
	return n


func _run() -> void:
	await process_frame
	GameSession.start_tutorial_skirmish_mode()
	change_scene_to_file("res://scenes/battle.tscn")
	await _frames(10)
	var bv: Node = current_scene
	var w: BattleWorld = bv.get("world") as BattleWorld
	var ts: TutorialState = GameSession.tutorial
	_check("battle scene loaded with a world", w != null)
	if w == null:
		_finish()
		return

	var cfg: Dictionary = BattleSetup.load_tutorial_battle_config()
	_check("tutorial config loads", not cfg.is_empty())
	_check("starts with only the player's squads", _enemy_squads(w) == 0 and w.squads.size() == (cfg.get("player_squads", []) as Array).size())
	_check("battle is held open while no enemies are present", w.hold_battle_end and not w.battle_over)
	_check("step 1 is not auto-completed by the scripted camera", not ts.is_current_step_completed())

	# Unpause and walk through the steps, counting arrivals per stage.
	bv.set("paused", false)
	var expected: int = 0
	var steps: Array[Dictionary] = TutorialState.get_battle_steps()
	var step_cfgs: Dictionary = cfg.get("steps", {}) as Dictionary
	for i in range(steps.size()):
		var sid: String = String(steps[i]["id"])
		expected += ((step_cfgs.get(sid, {}) as Dictionary).get("spawn", []) as Array).size()
		await _frames(6)
		_check("step %d (%s): %d enemy squads on the field" % [i + 1, sid, expected], _enemy_squads(w) == expected)
		if i < steps.size() - 1:
			_check("step %d: battle still held open" % (i + 1), w.hold_battle_end and not w.battle_over)
			ts.next_step()

	await _frames(6)
	_check("final step releases the battle end and enables enemy AI", (not w.hold_battle_end) and w.get_ai_difficulty(1) > 0)

	# Let a strong AI play our side to make sure the staged battle actually resolves.
	w.enable_ai_for_team(0, true, 4)
	var t0: int = Time.get_ticks_msec()
	while not w.battle_over and Time.get_ticks_msec() - t0 < 90000:
		Engine.time_scale = 4.0
		await _frames(30)
	Engine.time_scale = 1.0
	_check("staged battle resolves with a player victory (t=%.0fs)" % w.elapsed_time, w.battle_over and w.winner_team == 0)

	# Non-staged mode (e.g. Campaign Tutorial battle on arbitrary terrain) keeps HUD highlights
	# without painting hardcoded 202601 ridge ghost markers or yanking camera focus.
	var director: TutorialDirector = bv.get("tutorial_director") as TutorialDirector
	var cam: RTSCamera = bv.get("rts_camera") as RTSCamera
	var hud: BattleHUD = bv.get("hud") as BattleHUD
	if director != null and cam != null and hud != null:
		ts.start_battle_tutorial(false)
		ts.step_index = 2 # battle_drag_formation
		var cam_before: Vector2 = cam.target_focus_xz
		director.begin(bv, w, hud, cam, false)
		await _frames(4)
		_check(
			"non-staged tutorial skips hardcoded ridge ghost & camera yank",
			director._ghost_center == Vector2.INF
			and (not director._ghost_label.visible)
			and cam.target_focus_xz.distance_to(cam_before) < 0.01
			and not director._highlight_keys.is_empty()
		)
	_finish()


func _finish() -> void:
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_pass, _pass + _fail, _fail])
	quit(1 if _fail > 0 else 0)
