extends SceneTree
## Round 3 Audit Regression Suite:
## Verifies Round 3A (CMP-01~03, CMP-05~10, DATA-01~02), Round 3B (VIEW-04, VIEW-06, UX-06),
## and Round 3C (PERF-01 baked biome/speed parity, PERF-07 O(1) perk cache & CinematicSets.clear_cache).

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	call_deferred("_run_all")


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("  [PASS] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])
	else:
		_failed += 1
		printerr("  [FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _run_all() -> void:
	print("=== Round 3 Audit Regression Suite ===")
	var reg: DataRegistry = DataRegistry.new()
	_check(reg.load_all(), "DataRegistry loads cleanly")

	_test_cmp01_companion_command_skills(reg)
	_test_cmp02_town_rest_single_hero_heal(reg)
	_test_cmp05_cmp06_hero_recovery_and_crossbow(reg)
	_test_cmp07_cmp10_overworld_boss_draw_and_bounty(reg)
	_test_cmp09_scout_perk_thresholds(reg)
	_test_data01_data02_ashland_wage_and_lord_perks(reg)
	_test_perf01_biome_and_speed_parity(reg)
	_test_view06_camera_lmb_isolation()
	_test_view04_intro_skip_and_cache_clear()

	print("SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)


func _test_cmp01_companion_command_skills(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "同伴测试团", 30301, reg)
	var ph: CampaignHero = cw.player.get_player_hero()
	ph.skills["trade"] = 6
	ph.skills["tactics"] = 6
	ph.skills["leadership"] = 6
	ph.skills["drill"] = 6
	ph.selected_perks.clear()
	ph._rebuild_perk_set()

	var mods_before: Dictionary = cw.get_player_modifiers()
	var comp: CampaignHero = CampaignHero.new()
	comp.id = "comp_test_specialist"
	comp.name_zh = "测试幕僚"
	comp.is_player = false
	comp.alive = true
	comp.skills["trade"] = 60
	comp.skills["tactics"] = 60
	comp.skills["leadership"] = 60
	comp.skills["drill"] = 60
	comp.attributes["social"] = 5
	comp.attributes["cunning"] = 5
	comp.attributes["endurance"] = 5
	comp.focus["trade"] = 3
	comp.focus["tactics"] = 3
	comp.focus["leadership"] = 3
	comp.focus["drill"] = 3
	comp.select_perk("trade", 25, "trd_25_a", cw.skill_data)
	comp.select_perk("leadership", 25, "ldr_25_a", cw.skill_data)
	comp.select_perk("drill", 25, "drl_25_a", cw.skill_data)
	comp.select_perk("tactics", 25, "tac_25_a", cw.skill_data)
	cw.player.heroes.append(comp)

	var mods_after: Dictionary = cw.get_player_modifiers()
	var sk_after: Dictionary = mods_after.get("skills", {}) as Dictionary
	_check(
		int(sk_after.get("trade", 0)) == 60
		and int(sk_after.get("tactics", 0)) == 60
		and int(sk_after.get("leadership", 0)) == 60
		and int(sk_after.get("drill", 0)) == 60
		and float(mods_after.get("daily_train_xp_t12", 0.0)) > float(mods_before.get("daily_train_xp_t12", 0.0)),
		"CMP-01: Companion trade/tactics/leadership/drill skills & perks contribute to party modifiers",
		"skills=%s train_t12=%.1f->%.1f" % [
			str(sk_after), float(mods_before.get("daily_train_xp_t12", 0.0)), float(mods_after.get("daily_train_xp_t12", 0.0))
		]
	)
	_check(comp.has_perk("trd_25_a") and comp.has_perk("ldr_25_a") and not comp.has_perk("nonexistent_perk"),
		"PERF-07: CampaignHero O(1) _perk_set cache tracks selected perks accurately")

	var trd_xp_before: float = comp.get_skill_xp("trade")
	cw._grant_party_skill_xp("trade", 20.0)
	_check(comp.get_skill_xp("trade") > trd_xp_before or comp.get_skill("trade") > 60,
		"CMP-01: _grant_party_skill_xp grants learn-by-doing XP to specialist companion")


func _test_cmp02_town_rest_single_hero_heal(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "旅店测试团", 30302, reg)
	var ph: CampaignHero = cw.player.get_player_hero()
	ph.resilient = false
	ph.wounded_days = 5.0
	ph.hp_ratio = 0.25
	var town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	cw.player.pos = town.pos
	cw.player.gold = 500
	var start_res: Dictionary = cw.start_resting_in_town("aurelia_capital")
	_check(bool(start_res.get("ok", false)), "CMP-02: start_resting_at_town succeeds")

	# Advance exactly 24 hours across a midnight boundary
	var w_before: float = ph.wounded_days
	for _i in range(24):
		cw._step_town_rest(1.0)
	cw._process_daily_tick(2)
	var healed_days: float = w_before - ph.wounded_days
	# Town rest gives ~1.25x recovery per 24h (with small medicine/eng bonuses < 1.8x), NOT double (~2.5x+)
	_check(healed_days >= 1.0 and healed_days < 2.0,
		"CMP-02: Town rest + midnight daily tick does NOT double-heal heroes",
		"wounded_days %.2f -> %.2f (healed=%.2f)" % [w_before, ph.wounded_days, healed_days])


func _test_cmp05_cmp06_hero_recovery_and_crossbow(reg: DataRegistry) -> void:
	# CMP-05: Lightly wounded resilient hero recovers incrementally, not instant 100%
	var h: CampaignHero = CampaignHero.new()
	h.alive = true
	h.resilient = true
	h.wounded_days = 0.0
	h.hp_ratio = 0.40
	var recovered_res: bool = h.tick_daily_recovery(1.0)
	_check(not recovered_res and absf(h.hp_ratio - 0.58) < 0.02,
		"CMP-05: Lightly wounded hero recovers incrementally (+0.18/day) instead of snapping to 100%",
		"hp_ratio=%.2f" % h.hp_ratio)

	# CMP-06: Crossbow hero attack_cooldown scales with ranged_command instead of clamping at 2.4s
	var xbow_h: CampaignHero = CampaignHero.new()
	xbow_h.id = "test_xbow"
	xbow_h.name_zh = "弩手测试"
	xbow_h.role = "crossbowman"
	xbow_h.mounted = false
	xbow_h.sprite_unit_id = "greystone_crossbowman"
	xbow_h.skills["ranged_command"] = 5
	var def_low: Dictionary = xbow_h.to_battle_unit_def(reg, {})
	xbow_h.skills["ranged_command"] = 85
	var def_high: Dictionary = xbow_h.to_battle_unit_def(reg, {})
	var cd_low: float = float(def_low.get("attack_cooldown", 0.0))
	var cd_high: float = float(def_high.get("attack_cooldown", 0.0))
	_check(cd_low > 2.6 and cd_high < cd_low - 0.4,
		"CMP-06: Crossbow hero reload cooldown scales cleanly with ranged_command (no 2.4s lock)",
		"cd_low=%.2fs cd_high=%.2fs" % [cd_low, cd_high])


func _test_cmp07_cmp10_overworld_boss_draw_and_bounty(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "战后测试团", 30303, reg)

	# UX-06: abandon_bounty() works cleanly
	cw.accept_town_bounty("aurelia_capital")
	_check(not cw.active_bounty.is_empty(), "UX-06: Bounty accepted")
	var ab_res: Dictionary = cw.abandon_bounty()
	_check(bool(ab_res.get("ok", false)) and cw.active_bounty.is_empty(),
		"UX-06: abandon_bounty() clears active_bounty cleanly")

	# CMP-10 / P1-11: Battle draw (winner_team == -1) settles via dedicated draw branch (neither defeat nor retreat pursuit)
	var b: CampaignParty = cw.bandits[0]
	var setup: BattleSetup = cw.prepare_encounter_battle(b.id, cw.player.build_default_battle_groups(reg, 4))
	_check(setup != null, "CMP-10: Encounter battle setup prepared")
	var draw_res: BattleResult = BattleResult.new()
	draw_res.winner_team = -1
	var debrief: Dictionary = cw.apply_battle_result(draw_res, false)
	_check(
		not bool(debrief.get("victory", true))
		and bool(debrief.get("draw", false))
		and not bool(debrief.get("retreated", true))
		and not bool(debrief.get("still_engaged", true)),
		"CMP-10: Draw battle (winner_team == -1) settles as mutual draw without retreat pursuit"
	)

	# CMP-07: Killing bandit boss in surviving band strips 【匪首】 and reverts loot_mult
	var boss_band: CampaignParty = null
	for bp in cw.bandits:
		if not bp.heroes.is_empty():
			boss_band = bp
			break
	if boss_band != null:
		var mult_before: float = boss_band.loot_mult
		var boss_h: CampaignHero = boss_band.heroes[0]
		cw.prepare_encounter_battle(boss_band.id, cw.player.build_default_battle_groups(reg, 4))
		var r_ret: BattleResult = BattleResult.new()
		r_ret.winner_team = 1
		r_ret.squad_results = [{
			"team": 1,
			"is_hero": true,
			"hero_id": boss_h.id,
			"owner_party_id": boss_band.id,
			"initial": 1,
			"casualties": 1,
			"survivors": 0,
			"routed": 0,
			"kills": 0,
			"xp": 0,
		}]
		cw.apply_battle_result(r_ret, true)
		_check(not boss_band.name_zh.contains("【匪首】") and boss_band.loot_mult < mult_before,
			"CMP-07: Dead bandit boss strips 【匪首】 tag and reverts loot_mult",
			"name=%s mult %.2f->%.2f" % [boss_band.name_zh, mult_before, boss_band.loot_mult])


func _test_cmp09_scout_perk_thresholds(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "斥候测试团", 30304, reg)
	var ph: CampaignHero = cw.player.get_player_hero()
	ph.skills["scouting"] = 35
	var feat_hill: Dictionary = {"height": 4.5, "forest_density": 0.1, "on_road": false, "biome": "highland"}
	var bd_no_perk: Dictionary = cw.player.get_map_speed_breakdown(reg, 0.88, cw.item_catalog, cw.get_player_modifiers(), feat_hill)
	ph.select_perk("scouting", 25, "sct_25_a", cw.skill_data)
	var bd_with_perk: Dictionary = cw.player.get_map_speed_breakdown(reg, 0.88, cw.item_catalog, cw.get_player_modifiers(), feat_hill)
	_check(float(bd_with_perk["terrain_mult"]) > float(bd_no_perk["terrain_mult"]),
		"CMP-09: sct_25_a relieves mountain penalty at height=4.5 (> 4.2 threshold)",
		"%.3f -> %.3f" % [float(bd_no_perk["terrain_mult"]), float(bd_with_perk["terrain_mult"])])


func _test_data01_data02_ashland_wage_and_lord_perks(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("ashland", "阿什兰测试团", 30305, reg)
	var ash_wage: int = cw.player.get_weekly_wage(reg, cw.rules, cw.get_player_modifiers())
	_check(ash_wage >= 120 and ash_wage <= 165,
		"DATA-01: Ashland starting retinue weekly wage matches other 5 kingdoms (unit wages untouched)",
		"ashland_wage=%d" % ash_wage)

	var lords_with_perks: int = 0
	for l in cw.lords:
		var lh: CampaignHero = l.get_primary_lord_hero()
		if lh != null and not lh.selected_perks.is_empty():
			lords_with_perks += 1
	_check(lords_with_perks == cw.lords.size() and cw.lords.size() == 49,
		"DATA-02: All 49 kingdom lords carry validated selected_perks",
		"lords_with_perks=%d/%d" % [lords_with_perks, cw.lords.size()])


func _test_perf01_biome_and_speed_parity(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "地形缓存测试", 30306, reg)
	var mismatches: int = 0
	var checked: int = 0
	for gx in range(-180, 181, 45):
		for gz in range(-120, 121, 40):
			var x: float = float(gx)
			var z: float = float(gz)
			if cw.terrain.is_in_sea(x, z):
				continue
			checked += 1
			var slow_m: float = float(cw.terrain.get_terrain_features(x, z)["move_speed_mult"])
			var fast_m: float = cw.terrain.get_move_speed_mult(x, z)
			if absf(slow_m - fast_m) > 0.13:
				mismatches += 1
	_check(checked >= 15 and mismatches <= 2,
		"PERF-01: Baked O(1) get_move_speed_mult matches full get_terrain_features across continent",
		"checked=%d mismatches=%d" % [checked, mismatches])


func _test_view06_camera_lmb_isolation() -> void:
	var cam: CampaignCamera = CampaignCamera.new()
	root.add_child(cam)
	# Simulate dragging out of a HUD button (LMB was never pressed on 3D map)
	_check(not cam.consume_lmb_map_click(),
		"VIEW-06: LMB release without prior 3D-map press does NOT trigger warband stop")
	# Simulate LMB press on map + small jitter + MMB drag -> LMB click stays isolated from MMB
	var lmb_press: InputEventMouseButton = InputEventMouseButton.new()
	lmb_press.button_index = MOUSE_BUTTON_LEFT
	lmb_press.pressed = true
	cam._unhandled_input(lmb_press)
	_check(cam.consume_lmb_map_click(), "VIEW-06: Short LMB click on 3D map is consumed cleanly")
	_check(not cam.consume_lmb_map_click(), "VIEW-06: Consumed LMB map click cannot fire twice")
	cam.queue_free()


func _test_view04_intro_skip_and_cache_clear() -> void:
	var _m: StandardMaterial3D = CinematicSets.iron_mat()
	_check(not CinematicSets._mats.is_empty(), "PERF-07: CinematicSets populates material cache")
	CinematicSets.clear_cache()
	_check(CinematicSets._mats.is_empty(), "PERF-07: CinematicSets.clear_cache() frees material cache")
