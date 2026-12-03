extends SceneTree
## Round 1 Audit Regression Suite:
## - CMP-11 + UX-01: Atomic save writes, .bak rotation & recovery, tutorial slot isolation, overwrite confirmation
## - CMP-04: Auto-resolve squad-splitting invariance, enemy-capped kills, no 0.05 hero KO floor on lopsided wins
## - SIM-12: Shared reachable formation slots + 30Hz boundary/wall MOVE -> HOLD & Shift-queue advancement
## - SIM-19: Siege ladder completion respects explicit stop / re-order at 30Hz
## - VIEW-09: Custom battle Result Modal -> Pre-Battle -> Cancel restores Result Modal + (R)/(B)/(M) shortcuts
## - VIEW-02: LMB/RMB/MMB drags released over HUD or interrupted never stick
## - PERF-04: Main Menu renders UI immediately on Frame 1 and defers/caches lightweight 3D backdrop

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	print("=== Calardia Round 1 Audit Regression Suite ===")
	_test_cmp11_atomic_backup_and_recovery()
	_test_cmp11_ux01_tutorial_isolation_and_overwrite_confirm()
	_test_cmp04_auto_resolve_split_invariance_and_lopsided_ko()
	_test_sim12_reachable_slots_and_shift_queue_30hz()
	_test_sim19_siege_ladder_stop_respected_30hz()
	_test_view09_and_view02_result_modal_and_mouse_drags()
	_test_perf04_main_menu_fast_first_frame_and_cache()
	print("\nSUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	GameSession.clear_all()
	quit(0 if _failed == 0 else 1)
	return true


func _check(name: String, cond: bool, msg: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % name)
	else:
		_failed += 1
		printerr("[FAIL] %s -- %s" % [name, msg])


func _test_cmp11_atomic_backup_and_recovery() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()
	var save_path: String = "user://r1_atomic_test_save.json"
	var bak_path: String = CampaignSaveStore.get_backup_path(save_path)
	var tmp_path: String = CampaignSaveStore.get_temp_path(save_path)

	# Clean any previous artifacts in isolated user://
	for p in [save_path, bak_path, tmp_path]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))

	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "原子存档团", 314159, reg)
	cw.player.gold = 1111
	var ok1: bool = cw.save_to_file(save_path)
	_check(
		"CMP-11: First atomic save writes main file cleanly with no stray .tmp",
		ok1 and FileAccess.file_exists(save_path) and not FileAccess.file_exists(tmp_path),
		"ok1=%s main=%s tmp=%s" % [str(ok1), str(FileAccess.file_exists(save_path)), str(FileAccess.file_exists(tmp_path))]
	)

	# Second save with updated gold -> previous (1111) rotates into .bak
	cw.player.gold = 2222
	var ok2: bool = cw.save_to_file(save_path)
	_check(
		"CMP-11: Second save rotates previous save to .bak",
		ok2 and FileAccess.file_exists(save_path) and FileAccess.file_exists(bak_path) and not FileAccess.file_exists(tmp_path),
		"ok2=%s bak=%s tmp=%s" % [str(ok2), str(FileAccess.file_exists(bak_path)), str(FileAccess.file_exists(tmp_path))]
	)

	# Corrupt main save -> load_from_file must recover previous 1111 gold from .bak
	var cf: FileAccess = FileAccess.open(save_path, FileAccess.WRITE)
	cf.store_string("{ \"broken_json\": ")
	cf.close()

	var cw_rec: CampaignWorld = CampaignWorld.new()
	var rec_ok: bool = cw_rec.load_from_file(save_path, reg)
	_check(
		"CMP-11: Corrupted main save recovers automatically from .bak",
		rec_ok and cw_rec.last_load_recovered_from_backup and cw_rec.player.gold == 1111,
		"rec_ok=%s flag=%s gold=%d" % [str(rec_ok), str(cw_rec.last_load_recovered_from_backup), cw_rec.player.gold if cw_rec.player != null else -1]
	)

	# Saving over a corrupted main save must NEVER clobber the still-valid .bak with corrupt bytes!
	cw_rec.player.gold = 3333
	var ok_over_corrupt: bool = cw_rec.save_to_file(save_path)
	var bak_after_corrupt_dict: Dictionary = CampaignSaveStore._read_json_dict(bak_path)
	var bak_gold_preserved: int = int((bak_after_corrupt_dict.get("player", {}) as Dictionary).get("gold", -1))
	_check(
		"CMP-11: Saving over corrupted main save preserves valid .bak (never copies corrupt bytes into .bak)",
		ok_over_corrupt and bak_gold_preserved == 1111,
		"ok=%s bak_gold=%d" % [str(ok_over_corrupt), bak_gold_preserved]
	)

	# Read-only main save failure must leave BOTH main save (3333) AND existing .bak (1111) intact with no stray temps
	var abs_save: String = ProjectSettings.globalize_path(save_path)
	var ro_err: Error = FileAccess.set_read_only_attribute(abs_save, true)
	if ro_err == OK:
		cw_rec.player.gold = 4444
		var ro_save_ok: bool = cw_rec.save_to_file(save_path)
		FileAccess.set_read_only_attribute(abs_save, false)
		var main_after_ro: Dictionary = CampaignSaveStore._read_json_dict(save_path)
		var bak_after_ro: Dictionary = CampaignSaveStore._read_json_dict(bak_path)
		var main_ro_gold: int = int((main_after_ro.get("player", {}) as Dictionary).get("gold", -1))
		var bak_ro_gold: int = int((bak_after_ro.get("player", {}) as Dictionary).get("gold", -1))
		var no_stray_tmps: bool = not FileAccess.file_exists(tmp_path) and not FileAccess.file_exists(bak_path + ".tmp")
		_check(
			"CMP-11: Read-only target save fails cleanly without touching existing main save or .bak",
			(not ro_save_ok) and not cw_rec.last_save_error.is_empty() and main_ro_gold == 3333 and bak_ro_gold == 1111 and no_stray_tmps,
			"ro_ok=%s err=%s main=%d bak=%d clean=%s" % [str(ro_save_ok), cw_rec.last_save_error, main_ro_gold, bak_ro_gold, str(no_stray_tmps)]
		)

	# Missing main save with existing .bak -> has_save_file=true and recovery succeeds
	DirAccess.remove_absolute(abs_save)
	var cw_rec2: CampaignWorld = CampaignWorld.new()
	var has_bak: bool = CampaignWorld.has_save_file(save_path)
	var rec2_ok: bool = cw_rec2.load_from_file(save_path, reg)
	_check(
		"CMP-11: Missing main save falls back to .bak cleanly",
		has_bak and rec2_ok and cw_rec2.last_load_recovered_from_backup and cw_rec2.player.gold == 1111,
		"has=%s rec2=%s gold=%d" % [str(has_bak), str(rec2_ok), cw_rec2.player.gold if cw_rec2.player != null else -1]
	)

	# Failed write to nonexistent directory reports error and leaves no corruption
	var bad_ok: bool = cw.save_to_file("res://__r1_nonexistent_dir__/bad.json")
	_check(
		"CMP-11: Failed save returns false and populates last_save_error",
		(not bad_ok) and not cw.last_save_error.is_empty(),
		"bad_ok=%s err=%s" % [str(bad_ok), cw.last_save_error]
	)


func _test_cmp11_ux01_tutorial_isolation_and_overwrite_confirm() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()

	# Clean default & tutorial slots in isolated user://
	for p in [
		CampaignWorld.DEFAULT_SAVE_PATH,
		CampaignSaveStore.get_backup_path(CampaignWorld.DEFAULT_SAVE_PATH),
		CampaignWorld.TUTORIAL_SAVE_PATH,
		CampaignSaveStore.get_backup_path(CampaignWorld.TUTORIAL_SAVE_PATH),
	]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))

	# 1. Create a formal campaign save (gold = 7777)
	var formal_cw: CampaignWorld = CampaignWorld.new()
	formal_cw.start_new_campaign("valgard", "正式远征军", 777111, reg)
	formal_cw.player.gold = 7777
	_check("UX-01: Formal save created in isolated user://", formal_cw.save_to_file(CampaignWorld.DEFAULT_SAVE_PATH))

	# 2. MainMenuView New Campaign click MUST open overwrite confirmation instead of overwriting
	var mm_packed: PackedScene = load("res://scenes/main_menu.tscn") as PackedScene
	var mm: MainMenuView = mm_packed.instantiate() as MainMenuView
	root.add_child(mm)
	mm._open_new_campaign_panel()
	mm._on_launch_new_campaign()
	var confirm_shown: bool = mm._overwrite_confirm_card.visible and not mm._new_campaign_card.visible
	var k_esc: InputEventKey = InputEventKey.new()
	k_esc.keycode = KEY_ESCAPE
	k_esc.pressed = true
	mm._unhandled_input(k_esc)
	var esc_cancelled: bool = (not mm._overwrite_confirm_card.visible) and mm._new_campaign_card.visible
	var verify_formal: CampaignWorld = CampaignWorld.new()
	var formal_intact: bool = verify_formal.load_from_file(CampaignWorld.DEFAULT_SAVE_PATH, reg) and verify_formal.player.gold == 7777
	_check(
		"UX-01: MainMenu New Campaign prompts overwrite confirmation & ESC cancels without overwriting formal save",
		confirm_shown and esc_cancelled and formal_intact,
		"confirm=%s esc=%s intact=%s" % [str(confirm_shown), str(esc_cancelled), str(formal_intact)]
	)
	mm.queue_free()

	# 3. Tutorial F5 save opens confirmation modal; choosing isolated slot writes TUTORIAL_SAVE_PATH and leaves formal save intact
	var tut_cw: CampaignWorld = CampaignWorld.new()
	tut_cw.start_tutorial_campaign(reg)
	tut_cw.player.gold = 999
	GameSession.start_campaign_mode(tut_cw)
	var camp_packed: PackedScene = load("res://scenes/campaign.tscn") as PackedScene
	var cv: CampaignView = camp_packed.instantiate() as CampaignView
	root.add_child(cv)
	cv._on_save_requested()
	var tut_confirm_open: bool = cv.hud.is_save_confirm_open()
	cv._on_tutorial_save_slot_confirmed()
	cv.hud.close_tutorial_save_confirm()

	var formal_after: CampaignWorld = CampaignWorld.new()
	var formal_still_7777: bool = formal_after.load_from_file(CampaignWorld.DEFAULT_SAVE_PATH, reg) and formal_after.player.gold == 7777
	var tut_reloaded: CampaignWorld = CampaignWorld.new()
	var tut_slot_ok: bool = tut_reloaded.load_from_file(CampaignWorld.TUTORIAL_SAVE_PATH, reg) and tut_reloaded.is_tutorial_campaign and tut_reloaded.player.gold == 999
	_check(
		"CMP-11 + UX-01: Tutorial F5 opens confirm & isolated slot saves tutorial without touching formal save",
		tut_confirm_open and cv.campaign.is_tutorial_campaign and formal_still_7777 and tut_slot_ok,
		"confirm=%s mem_tut=%s formal_ok=%s tut_ok=%s" % [str(tut_confirm_open), str(cv.campaign.is_tutorial_campaign), str(formal_still_7777), str(tut_slot_ok)]
	)
	cv.queue_free()

	# 4. MainMenu Continue button ignores in-memory tutorial campaign when no formal disk save exists
	for p in [CampaignWorld.DEFAULT_SAVE_PATH, CampaignSaveStore.get_backup_path(CampaignWorld.DEFAULT_SAVE_PATH)]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	GameSession.start_campaign_mode(tut_cw)
	var mm2: MainMenuView = mm_packed.instantiate() as MainMenuView
	root.add_child(mm2)
	_check(
		"UX-01: MainMenu Continue ignores in-memory tutorial campaign when no formal save exists",
		mm2._btn_continue.disabled and mm2._btn_continue_tutorial.visible,
		"continue_disabled=%s tut_resume_vis=%s" % [str(mm2._btn_continue.disabled), str(mm2._btn_continue_tutorial.visible)]
	)
	mm2.queue_free()


func _test_cmp04_auto_resolve_split_invariance_and_lopsided_ko() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()

	# Build 3 setups with identical troops (6 aurelia_levy vs 4 bandit levies) under 1x6, 2x3, and 6x1 splits
	var splits: Array[Array] = [[6], [3, 3], [1, 1, 1, 1, 1, 1]]
	var stats: Array[Dictionary] = []
	for sp in splits:
		var setup: BattleSetup = BattleSetup.new()
		setup.team_factions = {0: "aurelia", 1: "outlaws"}
		for idx in range(sp.size()):
			setup.squads.append({
				"team": 0,
				"unit_id": "aurelia_levy",
				"count": int(sp[idx]),
				"formation_id": "line",
				"is_commander": (idx == 0),
			})
		setup.squads.append({
			"team": 1,
			"unit_id": "outlaw_raider",
			"count": 4,
			"formation_id": "line",
			"is_commander": true,
		})
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = 20261203
		var res: BattleResult = CampaignAutoResolver.simulate(setup, reg, {}, 65.0, rng)
		var p_cas: int = 0
		var p_kills: int = 0
		var p_xp: int = 0
		var e_cas: int = 0
		for sqr in res.squad_results:
			if int(sqr["team"]) == 0:
				p_cas += int(sqr["casualties"])
				p_kills += int(sqr["kills"])
				p_xp += int(sqr["xp"])
			else:
				e_cas += int(sqr["casualties"])
		stats.append({
			"winner": res.winner_team,
			"p_cas": p_cas,
			"p_kills": p_kills,
			"p_xp": p_xp,
			"e_cas": e_cas,
		})

	var s0: Dictionary = stats[0]
	var s1: Dictionary = stats[1]
	var s2: Dictionary = stats[2]
	var identical: bool = (
		s0["winner"] == s1["winner"] and s0["winner"] == s2["winner"]
		and s0["p_cas"] == s1["p_cas"] and s0["p_cas"] == s2["p_cas"]
		and s0["p_kills"] == s1["p_kills"] and s0["p_kills"] == s2["p_kills"]
		and s0["p_xp"] == s1["p_xp"] and s0["p_xp"] == s2["p_xp"]
		and s0["e_cas"] == s1["e_cas"] and s0["e_cas"] == s2["e_cas"]
	)
	_check(
		"CMP-04: Splitting 6 levies (1x6 vs 2x3 vs 6x1) yields identical casualties, kills, and XP",
		identical and int(s0["p_cas"]) > 0,
		"1x6=%s 2x3=%s 6x1=%s" % [str(s0), str(s1), str(s2)]
	)

	# Lopsided battle: 60 knights + low-HP hero vs 8 bandits across 50 seeds -> kills == 8, ZERO hero KOs
	var lopsided_setup: BattleSetup = BattleSetup.new()
	lopsided_setup.team_factions = {0: "aurelia", 1: "outlaws"}
	lopsided_setup.squads.append({
		"team": 0,
		"unit_id": "aurelia_knight",
		"count": 1,
		"formation_id": "line",
		"is_commander": true,
		"is_hero": true,
		"hero_id": "hero_player",
		"start_hp_ratio": 0.40,
	})
	lopsided_setup.squads.append({
		"team": 0,
		"unit_id": "aurelia_knight",
		"count": 60,
		"formation_id": "wedge",
		"is_commander": false,
	})
	lopsided_setup.squads.append({
		"team": 1,
		"unit_id": "outlaw_raider",
		"count": 8,
		"formation_id": "line",
		"is_commander": true,
	})

	var max_kills_seen: int = 0
	var hero_kos: int = 0
	for seed_i in range(50):
		var rng_l: RandomNumberGenerator = RandomNumberGenerator.new()
		rng_l.seed = 9000 + seed_i
		var r_l: BattleResult = CampaignAutoResolver.simulate(lopsided_setup, reg, {}, 75.0, rng_l)
		var tk: int = 0
		for sqr in r_l.squad_results:
			if int(sqr["team"]) == 0:
				tk += int(sqr["kills"])
				if bool(sqr.get("is_hero", false)) and int(sqr["casualties"]) > 0:
					hero_kos += 1
		max_kills_seen = maxi(max_kills_seen, tk)
	_check(
		"CMP-04: 60 knights vs 8 bandits caps kills to actual enemy casualties (<=8) and causes 0 lopsided hero KOs across 50 seeds",
		max_kills_seen == 8 and hero_kos == 0,
		"max_kills=%d hero_kos=%d" % [max_kills_seen, hero_kos]
	)

	# Mixed-tier + Hero + Allied AI split invariance (previously vulnerable to Hamilton remainder splitting paradox)
	var mixed_invariant: bool = true
	var mixed_mismatch_detail: String = ""
	for seed_m in range(10):
		var setup_merged: BattleSetup = BattleSetup.new()
		setup_merged.team_factions = {0: "aurelia", 1: "outlaws"}
		setup_merged.squads = [
			{"team": 0, "unit_id": "aurelia_knight", "count": 1, "formation_id": "line", "is_commander": true, "is_hero": true, "hero_id": "hero_player", "start_hp_ratio": 1.0, "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_levy", "count": 6, "formation_id": "line", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_knight", "count": 6, "formation_id": "wedge", "owner_party_id": "player"},
			{"team": 0, "unit_id": "greystone_pikeman", "count": 6, "formation_id": "line", "is_allied_ai": true, "owner_party_id": "lord_ally"},
			{"team": 1, "unit_id": "outlaw_raider", "count": 10, "formation_id": "line", "is_commander": true},
		]
		var setup_split: BattleSetup = BattleSetup.new()
		setup_split.team_factions = {0: "aurelia", 1: "outlaws"}
		# Reversed order + knights split 6x1 + levies split 2x3
		setup_split.squads = [
			{"team": 0, "unit_id": "greystone_pikeman", "count": 6, "formation_id": "line", "is_allied_ai": true, "owner_party_id": "lord_ally"},
			{"team": 0, "unit_id": "aurelia_knight", "count": 1, "formation_id": "wedge", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_knight", "count": 1, "formation_id": "wedge", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_knight", "count": 1, "formation_id": "wedge", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_levy", "count": 3, "formation_id": "line", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_knight", "count": 1, "formation_id": "wedge", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_knight", "count": 1, "formation_id": "wedge", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_knight", "count": 1, "formation_id": "wedge", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_levy", "count": 3, "formation_id": "line", "owner_party_id": "player"},
			{"team": 0, "unit_id": "aurelia_knight", "count": 1, "formation_id": "line", "is_commander": true, "is_hero": true, "hero_id": "hero_player", "start_hp_ratio": 1.0, "owner_party_id": "player"},
			{"team": 1, "unit_id": "outlaw_raider", "count": 10, "formation_id": "line", "is_commander": true},
		]
		var rng_a: RandomNumberGenerator = RandomNumberGenerator.new()
		rng_a.seed = 44000 + seed_m
		var res_a: BattleResult = CampaignAutoResolver.simulate(setup_merged, reg, {}, 65.0, rng_a)
		var rng_b: RandomNumberGenerator = RandomNumberGenerator.new()
		rng_b.seed = 44000 + seed_m
		var res_b: BattleResult = CampaignAutoResolver.simulate(setup_split, reg, {}, 65.0, rng_b)

		var agg_a: Dictionary = _aggregate_result_by_pool(res_a)
		var agg_b: Dictionary = _aggregate_result_by_pool(res_b)
		if res_a.winner_team != res_b.winner_team or agg_a != agg_b:
			mixed_invariant = false
			mixed_mismatch_detail = "seed=%d a=%s b=%s" % [44000 + seed_m, str(agg_a), str(agg_b)]
			break
	_check(
		"CMP-04: Mixed-tier + Hero + Allied AI auto-resolve is strictly invariant per unit pool under arbitrary splitting & reordering",
		mixed_invariant,
		mixed_mismatch_detail
	)


func _aggregate_result_by_pool(res: BattleResult) -> Dictionary:
	var out: Dictionary = {}
	for sqr in res.squad_results:
		var key: String = "%d|%d|%s|%d|%s|%s" % [
			int(sqr["team"]),
			1 if bool(sqr.get("is_allied_ai", false)) else 0,
			String(sqr.get("owner_party_id", "")),
			1 if bool(sqr.get("is_hero", false)) else 0,
			String(sqr.get("hero_id", "")),
			String(sqr["unit_id"]),
		]
		if not out.has(key):
			out[key] = [0, 0, 0] # [cas, kills, xp]
		var arr: Array = out[key] as Array
		arr[0] = int(arr[0]) + int(sqr["casualties"])
		arr[1] = int(arr[1]) + int(sqr["kills"])
		arr[2] = int(arr[2]) + int(sqr["xp"])
	return out


func _test_sim12_reachable_slots_and_shift_queue_30hz() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()

	# 1. Field boundary 36-man wide line + Shift-queued second waypoint at 30Hz
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = 424242
	setup.scene_params = BattleSceneParams.create_field_default(424242)
	setup.scene_params.team0_ai_tier = 0
	setup.scene_params.team1_ai_tier = 0
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	setup.squads = [
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 36, "start_pos": Vector2(48.0, 22.0), "facing": Vector2(0.0, -1.0), "formation_id": "line", "is_commander": true},
		{"team": 1, "unit_id": "greystone_sharpshooter", "count": 12, "start_pos": Vector2(-55.0, -55.0), "facing": Vector2(0.0, 1.0), "formation_id": "line", "is_commander": true},
	]
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, reg)
	world.enable_ai_for_team(0, false)
	world.enable_ai_for_team(1, false)

	var sq: SquadSim = world.squads[0]
	var clamp_lim: float = TerrainHeightField.HALF_SIZE - 2.5
	# Order 36-man wide line right onto the right map border, then Shift-queue a move back inward
	sq.issue_move(Vector2(clamp_lim, 22.0), Vector2(0.0, -1.0), 18)
	var all_slots_in_bounds: bool = true
	for s in sq.soldiers:
		if absf(s.target_slot.x) > clamp_lim + 0.05 or absf(s.target_slot.y) > clamp_lim + 0.05:
			all_slots_in_bounds = false
			break
	sq.queue_move(Vector2(25.0, 22.0), Vector2(0.0, -1.0), 12)

	var dt: float = 1.0 / 30.0
	var reached_final_hold: bool = false
	for _tick in range(30 * 30): # up to 30s at 30Hz (previously stalled >80s)
		world.step(dt)
		if sq.order_queue.is_empty() and sq.order == SquadSim.Order.HOLD and sq.get_centroid().distance_to(Vector2(25.0, 22.0)) < 4.0:
			reached_final_hold = true
			break
	_check(
		"SIM-12: 36-man wide line at map border keeps slots in-bounds and executes Shift-queued order cleanly at 30Hz",
		all_slots_in_bounds and reached_final_hold,
		"in_bounds=%s reached=%s order=%d queue=%d centroid=%s" % [str(all_slots_in_bounds), str(reached_final_hold), sq.order, sq.order_queue.size(), str(sq.get_centroid())]
	)

	# 2. Siege front curtain wall order settles cleanly to HOLD at 30Hz
	var s_setup: BattleSetup = BattleSetup.new()
	s_setup.terrain_seed = 778899
	s_setup.scene_params = BattleSceneParams.create_siege_default(778899)
	s_setup.scene_params.team0_ai_tier = 0
	s_setup.scene_params.team1_ai_tier = 0
	s_setup.team_factions = {0: "aurelia", 1: "greystone"}
	s_setup.squads = [
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 24, "start_pos": Vector2(-20.0, 2.0), "facing": Vector2(0.0, -1.0), "formation_id": "line", "is_commander": true},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 12, "start_pos": Vector2(0.0, -34.0), "facing": Vector2(0.0, 1.0), "formation_id": "line", "is_commander": true},
	]
	var sw: BattleWorld = BattleWorld.new()
	sw.initialize(s_setup, reg)
	sw.enable_ai_for_team(0, false)
	sw.enable_ai_for_team(1, false)
	var wall_sq: SquadSim = sw.squads[0]
	wall_sq.issue_move(Vector2(-20.0, -14.2), Vector2(0.0, -1.0), 12)
	var settled_wall: bool = false
	for _tick in range(30 * 25):
		sw.step(dt)
		if wall_sq.order == SquadSim.Order.HOLD:
			settled_wall = true
			break
	_check(
		"SIM-12: Infantry ordered against siege curtain wall projects reachable slots and settles to HOLD at 30Hz",
		settled_wall,
		"order=%d centroid=%s" % [wall_sq.order, str(wall_sq.get_centroid())]
	)

	# 3. Deep wedge & mounted cavalry against sealed gatehouse (0, -18) must NOT tunnel into courtyard,
	#    and FormationGizmoView drag preview slots must match 1:1 with committed sq.issue_move() slots.
	var wedge_def: Dictionary = reg.get_formation("wedge")
	var gate_slots: Array[Vector2] = SquadSim.compute_reachable_slots(
		Vector2(0.0, -17.5), Vector2(0.0, -1.0), 4, wedge_def, 24, false, sw.terrain, sw.siege_layout
	)
	var cav_wall_slots: Array[Vector2] = SquadSim.compute_reachable_slots(
		Vector2(-20.0, -14.2), Vector2(0.0, -1.0), 3, wedge_def, 18, true, sw.terrain, sw.siege_layout
	)
	var zero_wall_tunneling: bool = true
	for gp in gate_slots:
		if gp.y < -14.85:
			zero_wall_tunneling = false
			break
	for cp in cav_wall_slots:
		if cp.y < -14.85:
			zero_wall_tunneling = false
			break

	var gizmo: FormationGizmoView = FormationGizmoView.new()
	var drag_plan: Array[Dictionary] = gizmo.compute_drag_plan(sw, [wall_sq], Vector2(-28.0, -14.2), Vector2(-12.0, -14.2), false)
	var preview_slots: Array[Vector2] = drag_plan[0]["slots"] as Array[Vector2]
	wall_sq.issue_move(drag_plan[0]["center"] as Vector2, drag_plan[0]["facing"] as Vector2, int(drag_plan[0]["columns"]))
	var max_preview_err: float = 0.0
	for si in range(mini(preview_slots.size(), wall_sq.soldiers.size())):
		max_preview_err = maxf(max_preview_err, preview_slots[si].distance_to(wall_sq.soldiers[si].target_slot))
	gizmo.free()

	_check(
		"SIM-12: Deep wedge/cavalry never tunnel into siege courtyard and drag preview matches committed slots 1:1",
		zero_wall_tunneling and max_preview_err < 0.01,
		"no_tunnel=%s max_preview_err=%.4f" % [str(zero_wall_tunneling), max_preview_err]
	)


func _test_sim19_siege_ladder_stop_respected_30hz() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = 191919
	setup.scene_params = BattleSceneParams.create_siege_default(191919)
	setup.scene_params.team0_ai_tier = 0
	setup.scene_params.team1_ai_tier = 0
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	setup.squads = [
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 12, "start_pos": Vector2(-23.0, -9.5), "facing": Vector2(0.0, -1.0), "formation_id": "line", "is_commander": true},
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 12, "start_pos": Vector2(-21.5, -8.5), "facing": Vector2(0.0, -1.0), "formation_id": "line", "is_commander": false},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 12, "start_pos": Vector2(20.0, -34.0), "facing": Vector2(0.0, 1.0), "formation_id": "line", "is_commander": true},
	]
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, reg)
	world.enable_ai_for_team(0, false)
	world.enable_ai_for_team(1, false)

	var sq_stop: SquadSim = world.squads[0]
	var sq_climb: SquadSim = world.squads[1]
	var west_lad: SiegeEngineSim = world.siege_engines[0]
	world.command_squad_to_engine(sq_stop.id, west_lad.id)
	world.command_squad_to_engine(sq_climb.id, west_lad.id)

	var intent_set: bool = (sq_stop.pending_ladder_engine_id == west_lad.id) and (sq_climb.pending_ladder_engine_id == west_lad.id)
	var dt: float = 1.0 / 30.0
	var stopped_issued: bool = false
	for _tick in range(30 * 10):
		world.step(dt)
		if not stopped_issued and west_lad.raised_progress >= 0.35 and west_lad.raised_progress < 0.90:
			sq_stop.issue_hold()
			stopped_issued = true
		if west_lad.is_ladder_raised():
			break

	var stop_respected: bool = (
		stopped_issued
		and west_lad.is_ladder_raised()
		and sq_stop.order == SquadSim.Order.HOLD
		and sq_stop.target_pos.y > -14.5
		and sq_stop.pending_ladder_engine_id == -1
	)
	var climber_dispatched: bool = (
		sq_climb.order == SquadSim.Order.MOVE
		and is_equal_approx(sq_climb.target_pos.y, world.siege_layout.wall_center_z)
	)
	_check(
		"SIM-19: Ladder completion callback respects explicit stop (issue_hold) while dispatching active climbing squad at 30Hz",
		intent_set and stop_respected and climber_dispatched,
		"intent=%s stop_ok=%s climb_ok=%s stop_ord=%d stop_tgt=%s climb_ord=%d climb_tgt=%s" % [
			str(intent_set), str(stop_respected), str(climber_dispatched),
			sq_stop.order, str(sq_stop.target_pos), sq_climb.order, str(sq_climb.target_pos),
		]
	)


func _test_view09_and_view02_result_modal_and_mouse_drags() -> void:
	GameSession.start_skirmish_mode()
	var battle_packed: PackedScene = load("res://scenes/battle.tscn") as PackedScene
	var bv: BattleView = battle_packed.instantiate() as BattleView
	root.add_child(bv)

	# Close initial PreBattlePanel so we enter live skirmish
	bv.hud.close_pre_battle()
	bv._on_pre_battle_cancelled()

	# VIEW-02: LMB box-select drag motion & release via _input() (as when dragged/released over HUD) clears drag state
	var lmb_dn: InputEventMouseButton = InputEventMouseButton.new()
	lmb_dn.button_index = MOUSE_BUTTON_LEFT
	lmb_dn.pressed = true
	lmb_dn.position = Vector2(200.0, 200.0)
	bv._unhandled_input(lmb_dn)
	var lmb_mv: InputEventMouseMotion = InputEventMouseMotion.new()
	lmb_mv.position = Vector2(260.0, 260.0)
	bv._input(lmb_mv)
	var lmb_drag_started: bool = bv._lmb_down and bv._lmb_dragging
	var lmb_up: InputEventMouseButton = InputEventMouseButton.new()
	lmb_up.button_index = MOUSE_BUTTON_LEFT
	lmb_up.pressed = false
	lmb_up.position = Vector2(260.0, 260.0)
	bv._input(lmb_up)
	var lmb_cleared: bool = (not bv._lmb_down) and (not bv._lmb_dragging)

	# VIEW-02: RMB formation drag released via _input() clears drag state cleanly
	if not bv.world.squads.is_empty():
		bv.selected_squad_ids = [bv.world.squads[0].id]
	bv._rmb_down = true
	bv._rmb_dragging = true
	bv._rmb_start_ground = Vector2(0.0, 15.0)
	bv._rmb_current_ground = Vector2(10.0, 15.0)
	var rmb_up: InputEventMouseButton = InputEventMouseButton.new()
	rmb_up.button_index = MOUSE_BUTTON_RIGHT
	rmb_up.pressed = false
	bv._input(rmb_up)
	var rmb_cleared: bool = (not bv._rmb_down) and (not bv._rmb_dragging)

	# VIEW-02: MMB camera rotation released via RTSCamera._input() clears rotation flag
	var mmb_dn: InputEventMouseButton = InputEventMouseButton.new()
	mmb_dn.button_index = MOUSE_BUTTON_MIDDLE
	mmb_dn.pressed = true
	bv.rts_camera._unhandled_input(mmb_dn)
	var mmb_started: bool = bv.rts_camera._is_rotating_mmb
	var mmb_up: InputEventMouseButton = InputEventMouseButton.new()
	mmb_up.button_index = MOUSE_BUTTON_MIDDLE
	mmb_up.pressed = false
	bv.rts_camera._input(mmb_up)
	var mmb_cleared: bool = not bv.rts_camera._is_rotating_mmb

	# VIEW-02: Opening pre-battle setup mid-drag cancels all active drags
	bv._lmb_down = true
	bv._rmb_down = true
	bv.rts_camera._is_rotating_mmb = true
	bv._open_pre_battle_setup(true)
	var modal_cancelled_drags: bool = (not bv._lmb_down) and (not bv._rmb_down) and (not bv.rts_camera._is_rotating_mmb)
	bv.hud.close_pre_battle()
	bv._on_pre_battle_cancelled()

	_check(
		"VIEW-02: LMB/RMB/MMB drags release cleanly over HUD via _input() and cancel on modal open",
		lmb_drag_started and lmb_cleared and rmb_cleared and mmb_started and mmb_cleared and modal_cancelled_drags,
		"lmb=%s/%s rmb=%s mmb=%s/%s modal=%s" % [str(lmb_drag_started), str(lmb_cleared), str(rmb_cleared), str(mmb_started), str(mmb_cleared), str(modal_cancelled_drags)]
	)

	# VIEW-09: Force battle_over -> Result Modal opens -> (M) mutes, (B) opens setup -> Cancel restores Result Modal -> (R) restarts
	bv.world.battle_over = true
	bv.world.winner_team = 0
	bv._process(0.016)
	var result_opened: bool = bv.hud.is_result_modal_open()

	var mute_before: bool = AudioServer.is_bus_mute(0)
	var k_m: InputEventKey = InputEventKey.new()
	k_m.physical_keycode = KEY_M
	k_m.pressed = true
	bv._unhandled_input(k_m)
	var mute_toggled: bool = AudioServer.is_bus_mute(0) != mute_before
	bv._unhandled_input(k_m) # restore mute state

	var k_b: InputEventKey = InputEventKey.new()
	k_b.physical_keycode = KEY_B
	k_b.pressed = true
	bv._unhandled_input(k_b)
	var setup_opened_from_result: bool = bv.hud.is_pre_battle_open() and not bv.hud.is_result_modal_open()

	var k_esc: InputEventKey = InputEventKey.new()
	k_esc.physical_keycode = KEY_ESCAPE
	k_esc.pressed = true
	bv._unhandled_input(k_esc)
	var result_restored_esc: bool = (not bv.hud.is_pre_battle_open()) and bv.hud.is_result_modal_open()

	# Also verify button-driven Result -> Pre-Battle -> Cancel button -> Restore -> Pre-Battle -> Start Battle
	bv.hud.setup_requested.emit()
	var setup_via_btn: bool = bv.hud.is_pre_battle_open() and not bv.hud.is_result_modal_open()
	bv.hud._pre_battle_panel._btn_cancel.pressed.emit()
	var result_restored_btn: bool = (not bv.hud.is_pre_battle_open()) and bv.hud.is_result_modal_open()

	bv.hud.setup_requested.emit()
	bv.hud._pre_battle_panel._on_start_pressed()
	var started_from_setup: bool = (not bv.hud.is_pre_battle_open()) and (not bv.hud.is_result_modal_open()) and (not bv.world.battle_over)

	# Force battle_over again to verify (R) shortcut on Result Modal
	bv.world.battle_over = true
	bv.world.winner_team = 0
	bv._process(0.016)
	var k_r: InputEventKey = InputEventKey.new()
	k_r.physical_keycode = KEY_R
	k_r.pressed = true
	bv._unhandled_input(k_r)
	var restarted_ok: bool = (not bv.world.battle_over) and (not bv.hud.is_result_modal_open())

	_check(
		"VIEW-09: Custom battle Result Modal supports (M)/(B)/(R), Setup->Cancel (ESC & button) restores Result, Setup->Start launches battle",
		result_opened and mute_toggled and setup_opened_from_result and result_restored_esc and setup_via_btn and result_restored_btn and started_from_setup and restarted_ok,
		"open=%s mute=%s b=%s esc=%s btn=%s restore_btn=%s start=%s r=%s" % [
			str(result_opened), str(mute_toggled), str(setup_opened_from_result),
			str(result_restored_esc), str(setup_via_btn), str(result_restored_btn), str(started_from_setup), str(restarted_ok),
		]
	)
	bv.queue_free()


func _test_perf04_main_menu_fast_first_frame_and_cache() -> void:
	var mm_packed: PackedScene = load("res://scenes/main_menu.tscn") as PackedScene
	var t0: int = Time.get_ticks_msec()
	var mm1: MainMenuView = mm_packed.instantiate() as MainMenuView
	root.add_child(mm1)
	var ready_ms: int = Time.get_ticks_msec() - t0
	var ui_immediate: bool = mm1._menu_card != null and mm1._menu_card.visible and mm1._map_mesh == null

	var t_bg0: int = Time.get_ticks_msec()
	mm1._process(0.016)
	mm1._process(0.016)
	var cold_bg_ms: int = Time.get_ticks_msec() - t_bg0
	var bg_built: bool = mm1._map_mesh != null and mm1._map_mesh.get_child_count() > 0
	mm1.queue_free()

	# Second MainMenu entry (returning from campaign/battle) should hit static cache
	var t_ret0: int = Time.get_ticks_msec()
	var mm2: MainMenuView = mm_packed.instantiate() as MainMenuView
	root.add_child(mm2)
	mm2._process(0.016)
	mm2._process(0.016)
	var warm_total_ms: int = Time.get_ticks_msec() - t_ret0
	var warm_bg_built: bool = mm2._map_mesh != null and mm2._map_mesh.get_child_count() > 0
	mm2.queue_free()

	_check(
		"PERF-04: MainMenu shows UI immediately (<500ms), defers lightweight backdrop (%dms cold -> %dms warm cached)" % [cold_bg_ms, warm_total_ms],
		ui_immediate and ready_ms < 500 and bg_built and warm_bg_built and warm_total_ms < 500,
		"ready=%dms cold_bg=%dms warm=%dms ui_imm=%s bg=%s warm_bg=%s" % [ready_ms, cold_bg_ms, warm_total_ms, str(ui_immediate), str(bg_built), str(warm_bg_built)]
	)
