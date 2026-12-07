extends SceneTree
## Regression suite verifying all v0.18.2 audit fixes (P0-1..P0-5, P1-1..P1-10).

var _passed: int = 0
var _failed: int = 0
var _ran: bool = false


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("[FAIL] %s%s" % [label, (" — " + detail) if not detail.is_empty() else ""])


func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()

	_test_p0_1_siege_reinforcement_guard(reg)
	_test_p0_2_granary_and_workshop_grain_health()
	_test_p0_3_tutorial_promotion_and_save_guard()
	_test_p1_1_battle_audio_does_not_mute_master()
	_test_p1_2_multi_save_custom_crown_and_guards()
	_test_p1_3_companion_battlefield_perks()
	_test_p1_4_custom_battle_size_limit(reg)
	_test_p1_5_spatial_separation_symmetry()
	_test_p1_6_mixed_thrown_weapons(reg)
	_test_p1_9_encyclopedia_dungeon_captive()
	_test_v0185_settings_audio_multisave_and_battle_esc(reg)

	print("=== test_v0182_audit_regressions: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
	return true


func _test_p0_1_siege_reinforcement_guard(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "攻城增援回归团", 18201)
	cw.set_battle_size_limit(600)
	var fort: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	cw.diplomacy.declare_war("aurelia", "frostmarch", cw.get_current_day(), "攻城增援验证")
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	cw.lords.clear()
	cw.player.troops.clear()
	cw.player.add_troops("aurelia_sergeant", 90)
	cw.player.pos = fort.pos
	fort.garrison_troops = [
		{"unit_id": "frostmarch_recruit", "count": 200, "wounded": 0, "xp": 0},
		{"unit_id": "frostmarch_longbowman", "count": 100, "wounded": 0, "xp": 0},
	]
	var s_res: Dictionary = cw.sieges.start(cw, fort.id)
	var sid: String = String(s_res.get("siege_id", ""))
	var siege: Dictionary = cw.sieges.get_by_id(sid)
	siege["state"] = "assault_ready"
	var setup: BattleSetup = cw.prepare_siege_assault(sid)
	_check(setup != null and setup.is_siege(), "P0-1: Siege setup built cleanly")
	if setup == null:
		return
	var waves_before: int = (setup.reinforcement_waves.get(1, []) as Array).size()
	_check(waves_before >= 1, "P0-1: Defender reinforcement waves queued", "waves=%d" % waves_before)
	var bw: BattleWorld = BattleWorld.new()
	bw.initialize(setup, reg)
	var initial_count: int = bw.all_soldiers.size()
	# Step 10 ticks (~0.33s) and 5 seconds (150 ticks): defender waves must NOT dump on tick 1
	bw.step(1.0 / 30.0)
	_check(bw.all_soldiers.size() == initial_count,
		"P0-1: Tick 1 does not dump siege defender reinforcement waves",
		"init=%d after_t1=%d" % [initial_count, bw.all_soldiers.size()])
	for _i: int in range(150):
		bw.step(1.0 / 30.0)
	_check(bw.all_soldiers.size() == initial_count,
		"P0-1: 5s into siege without heavy defender casualties does not prematurely dump reserves",
		"init=%d after_5s=%d" % [initial_count, bw.all_soldiers.size()])


func _test_p0_2_granary_and_workshop_grain_health() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "粮仓工坊回归团", 18202)
	var town: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	_check(town != null, "P0-2: Aurelia capital found")
	if town == null:
		return
	# Buy a bakery workshop in the capital (requires grain > 50% target)
	cw.player.pos = town.pos
	cw.player.gold = 20000
	var buy_res: Dictionary = cw.fief_economy.buy_workshop(cw, town, "bakery")
	_check(bool(buy_res.get("ok", false)), "P0-2: Bought bakery workshop in capital", str(buy_res))
	# Simulate 15 days of peacetime daily economy + garrison granary refills + lord trade
	var prev_day: int = cw.get_current_day()
	var productive_days: int = 0
	var days_simulated: int = 0
	for _step: int in range(3600):
		cw.waiting_in_camp = true
		cw.player.encounter_cooldown = 10.0
		cw.step(0.1)
		var cur_day: int = cw.get_current_day()
		if cur_day != prev_day:
			prev_day = cur_day
			days_simulated += 1
			var grain_now: int = int(town.market_stock.get("grain", 0))
			var grain_tgt: int = town.get_market_target_stock("grain", 8)
			if grain_now * 2 >= grain_tgt:
				productive_days += 1
			if days_simulated >= 15:
				break
	var final_grain: int = int(town.market_stock.get("grain", 0))
	var final_tgt: int = town.get_market_target_stock("grain", 8)
	_check(final_grain > 0 and final_grain * 2 >= final_tgt,
		"P0-2: Capital grain market stays >= 50%% target after 15 days",
		"grain=%d target=%d" % [final_grain, final_tgt])
	_check(productive_days >= 12,
		"P0-2: Bakery workshop stays supplied across 15 days",
		"productive_days=%d/15" % productive_days)
	_check(town.food_store > 0.0,
		"P0-2: Capital granary remains stocked in peacetime",
		"food_store=%.1f" % town.food_store)


func _test_p0_3_tutorial_promotion_and_save_guard() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_tutorial_campaign()
	_check(cw.is_tutorial_campaign and not cw.diplomacy.enabled,
		"P0-3: Tutorial campaign starts with diplomacy disabled")
	var blocked_res: Dictionary = CampaignSaveStore.save_world_to_slot(cw, "slot_5", "unpromoted")
	_check(not bool(blocked_res.get("ok", true)),
		"P0-3: Unpromoted tutorial campaign is rejected by CampaignSaveStore.save_world_to_slot")
	var prev: Dictionary = cw.promote_tutorial_to_formal()
	_check(not cw.is_tutorial_campaign and cw.diplomacy.enabled,
		"P0-3: promote_tutorial_to_formal enables diplomacy and clears tutorial flag")
	cw.rollback_tutorial_promotion(prev)
	_check(cw.is_tutorial_campaign and not cw.diplomacy.enabled,
		"P0-3: rollback_tutorial_promotion cleanly restores tutorial state")
	cw.promote_tutorial_to_formal()
	var ok_res: Dictionary = CampaignSaveStore.save_world_to_slot(cw, "slot_5", "promoted")
	_check(bool(ok_res.get("ok", false)), "P0-3: Promoted campaign saves cleanly to slot_5")
	CampaignSaveStore.delete_slot("slot_5")


func _test_p1_1_battle_audio_does_not_mute_master() -> void:
	AudioServer.set_bus_mute(0, false)
	var bav: BattleAudioView = BattleAudioView.new()
	bav.set_muted(true)
	_check(bav.is_muted(), "P1-1: BattleAudioView reports local muted=true")
	_check(not AudioServer.is_bus_mute(0), "P1-1: BattleAudioView.set_muted(true) does NOT mute global Master bus 0")
	bav.set_muted(false)
	bav.free()


func _test_p1_2_multi_save_custom_crown_and_guards() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "空冕测试团", 18204)
	# Establish custom player kingdom name
	cw.crown.faction = {"id": CampaignCrown.REALM_ID, "name_zh": "铁冠新朝"}
	cw.diplomacy.set_status("king", CampaignCrown.REALM_ID, cw.get_current_day())
	var save_res: Dictionary = CampaignSaveStore.save_world_to_slot(cw, "slot_4", "自立存档")
	_check(bool(save_res.get("ok", false)), "P1-2: Saved custom kingdom to slot_4")
	var info: Dictionary = CampaignSaveStore.peek_slot_info("slot_4", cw.registry)
	_check(String(info.get("standing_zh", "")).contains("铁冠新朝"),
		"P1-2: peek_slot_info displays custom kingdom name from crown.faction.name_zh",
		"standing=%s" % String(info.get("standing_zh", "")))
	# Invalid slot ID must never map to autosave or delete autosave
	_check(CampaignSaveStore.get_slot_path("nonexistent_slot").is_empty(),
		"P1-2: Invalid slot_id returns empty path (never falls back to autosave)")
	_check(not CampaignSaveStore.delete_slot("nonexistent_slot"),
		"P1-2: delete_slot rejects invalid slot_id cleanly")
	CampaignSaveStore.delete_slot("slot_4")


func _test_p1_3_companion_battlefield_perks() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "同伴专精回归团", 18205)
	var leader: CampaignHero = cw.player.get_player_hero()
	leader.skills["tactics"] = 10
	leader.skills["leadership"] = 10
	leader.selected_perks.clear()
	var comp: CampaignHero = CampaignHero.new()
	comp.id = "comp_audit_test"
	comp.name_zh = "老兵参谋"
	comp.alive = true
	comp.hp_ratio = 1.0
	comp.skills["tactics"] = 60
	comp.skills["leadership"] = 80
	comp.selected_perks = {
		"tactics": {"50": "tac_50_b"},
		"leadership": {"25": "ldr_25_a", "50": "ldr_50_b", "75": "ldr_75_b"},
	}
	cw.player.heroes.append(comp)
	cw.player.party_roles["tactician"] = comp.id
	var mods: Dictionary = cw.get_player_modifiers()
	var bb: Dictionary = mods.get("battle_bonuses", {}) as Dictionary
	_check(float(bb.get("army_speed_mult", 1.0)) > 1.01,
		"P1-3: Companion tac_50_b grants army_speed_mult", str(bb.get("army_speed_mult", 1.0)))
	_check(float(bb.get("army_morale_add", 0.0)) >= 20.5,
		"P1-3: Companion tac_50_b + ldr_25_a + ldr_75_b grant army_morale_add (+21)", str(bb.get("army_morale_add", 0.0)))
	_check(float(bb.get("commander_aura_add", 0.0)) >= 7.5,
		"P1-3: Companion ldr_50_b grants commander_aura_add (+8)", str(bb.get("commander_aura_add", 0.0)))


func _test_p1_4_custom_battle_size_limit(reg: DataRegistry) -> void:
	var params: BattleSceneParams = BattleSceneParams.create_field_default()
	params.seed = 18206
	var t0_roster: Array[Dictionary] = []
	var t1_roster: Array[Dictionary] = []
	for _i: int in range(7):
		t0_roster.append({"unit_id": "aurelia_levy", "count": 40, "formation_id": "line"})
		t1_roster.append({"unit_id": "valgard_recruit", "count": 40, "formation_id": "line"})
	var setup: BattleSetup = BattleSetup.create_custom_battle(reg, params, "aurelia", t0_roster, "valgard", t1_roster, 400)
	var init_cnt: int = 0
	for sp: Dictionary in setup.squads:
		init_cnt += int(sp.get("count", 0))
	var wave_cnt: int = 0
	for t: int in [0, 1]:
		for w: Variant in (setup.reinforcement_waves.get(t, []) as Array):
			for sp: Dictionary in (w as Array):
				wave_cnt += int(sp.get("count", 0))
	_check(setup.battle_size_limit == 400 and init_cnt == 400 and wave_cnt == 160,
		"P1-4: Custom battle respects size_limit=400 and splits excess into reinforcement waves",
		"limit=%d init=%d wave=%d" % [setup.battle_size_limit, init_cnt, wave_cnt])


func _test_p1_5_spatial_separation_symmetry() -> void:
	var grid: SpatialHashGrid = SpatialHashGrid.new()
	var soldiers: Array[SoldierSim] = []
	for i: int in range(32):
		var s: SoldierSim = SoldierSim.new()
		s.id = i + 1
		s.team = 0 if i < 16 else 1
		s.alive = true
		s.cached_radius = 0.42
		s.pos = Vector2(float(i % 4) * 0.15, float(i / 4) * 0.15)
		soldiers.append(s)
	grid.rebuild(soldiers)
	var high_id_s: SoldierSim = soldiers[31]
	var sep: Vector2 = grid.compute_separation(high_id_s)
	_check(sep.length() > 0.01,
		"P1-5: High-ID soldier (>16 in dense clump) still receives non-zero separation force",
		"sep_len=%.4f" % sep.length())


func _test_p1_6_mixed_thrown_weapons(reg: DataRegistry) -> void:
	var axe_def: Dictionary = reg.get_unit("valgard_huscarl")
	var jav_def: Dictionary = reg.get_unit("solari_skirmisher")
	var s_axe: SoldierSim = SoldierSim.new()
	s_axe.cache_from_def(axe_def)
	var s_jav: SoldierSim = SoldierSim.new()
	s_jav.cache_from_def(jav_def)
	_check(s_axe.cached_thrown_kind == "throwing_axe" and s_jav.cached_thrown_kind == "javelin",
		"P1-6: Per-soldier cached_thrown_kind distinguishes throwing_axe vs javelin",
		"axe=%s jav=%s" % [s_axe.cached_thrown_kind, s_jav.cached_thrown_kind])


func _test_p1_9_encyclopedia_dungeon_captive() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "百科地牢回归团", 18207)
	var town: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	var foe: CampaignParty = cw.get_lord("lord_frostmarch_1")
	_check(town != null and foe != null, "P1-9: Town and foe lord found")
	if town == null or foe == null:
		return
	var hero: CampaignHero = foe.get_primary_lord_hero()
	town.add_dungeon_lord({
		"lord_id": foe.id,
		"name_zh": hero.name_zh if hero != null else foe.name_zh,
		"faction_id": foe.faction_id,
		"captured_day": cw.get_current_day(),
	})
	foe.respawn_timer_hours = 999.0
	var enc: CampaignEncyclopedia = CampaignEncyclopedia.new()
	enc.configure(cw.registry)
	var entry: Dictionary = enc.get_page("hero:" + foe.id, cw)
	var status_str: String = String(entry.get("subtitle", "")) + " " + str(entry.get("sections", []))
	_check(status_str.contains("被俘") or status_str.contains("地牢"),
		"P1-9: Encyclopedia reports dungeon-imprisoned lord as captured", status_str)


func _test_v0185_settings_audio_multisave_and_battle_esc(reg: DataRegistry) -> void:
	# 1. BattleAudioView continuous loops respect GameSettings.sfx_volume == 0 and sfx_muted == true
	var prev_sfx_vol: float = GameSettings.sfx_volume
	var prev_sfx_muted: bool = GameSettings.sfx_muted
	var bav: BattleAudioView = BattleAudioView.new()
	root.add_child(bav)
	GameSettings.set_sfx_muted(false, self)
	GameSettings.set_sfx_volume(0.0, self)
	bav.start_battle("field", false)
	bav.update_continuous(null, 30.0, false, 0.05)
	var amb_silent_at_zero: bool = bav._amb_player != null and bav._amb_player.volume_db <= -79.0
	var hooves_silent_at_zero: bool = bav._hooves_player != null and bav._hooves_player.volume_db <= -79.0
	GameSettings.set_sfx_volume(0.85, self)
	bav.update_continuous(null, 30.0, false, 0.25)
	var amb_audible_restored: bool = bav._amb_player != null and bav._amb_player.volume_db > -60.0
	GameSettings.set_sfx_muted(true, self)
	bav.update_continuous(null, 30.0, false, 0.05)
	var amb_silent_on_sfx_mute: bool = bav._amb_player != null and bav._amb_player.volume_db <= -79.0
	_check(amb_silent_at_zero and hooves_silent_at_zero and amb_audible_restored and amb_silent_on_sfx_mute,
		"v0.18.5: BattleAudioView continuous loops follow GameSettings.sfx_volume & sfx_muted",
		"zero_amb=%s zero_hoof=%s restored=%s mute=%s" % [str(amb_silent_at_zero), str(hooves_silent_at_zero), str(amb_audible_restored), str(amb_silent_on_sfx_mute)])
	bav.queue_free()
	GameSettings.set_sfx_muted(prev_sfx_muted, self)
	GameSettings.set_sfx_volume(prev_sfx_vol, self)

	# 2. Battle size limit stays unified between GameSession, GameSettings, and CampaignPauseMenuModal
	var prev_bsz: int = GameSession.get_battle_size_limit()
	var cw_bsz: CampaignWorld = CampaignWorld.new()
	cw_bsz.start_new_campaign("aurelia", "规模统一团", 18501, reg)
	cw_bsz.set_battle_size_limit(400)
	GameSettings.set_battle_size_limit(800, self)
	var pm: CampaignPauseMenuModal = CampaignPauseMenuModal.new()
	root.add_child(pm)
	pm.open_modal(cw_bsz)
	_check(GameSettings.battle_size_limit == 800 and cw_bsz.get_battle_size_limit() == 800,
		"v0.18.5: CampaignPauseMenuModal preserves GameSettings battle_size_limit instead of reverting to stale campaign value",
		"gs=%d cw=%d" % [GameSettings.battle_size_limit, cw_bsz.get_battle_size_limit()])
	pm.queue_free()
	GameSettings.set_battle_size_limit(prev_bsz, self)

	# 3. Tutorial campaign can open CampaignSaveLoadModal directly from Save/Load menu
	var tut_cw: CampaignWorld = CampaignWorld.new()
	tut_cw.start_tutorial_campaign(reg)
	GameSession.start_campaign_mode(tut_cw)
	var camp_packed: PackedScene = load("res://scenes/campaign.tscn") as PackedScene
	var cv: CampaignView = camp_packed.instantiate() as CampaignView
	root.add_child(cv)
	cv._on_save_load_modal_requested()
	var modal_opened_in_tut: bool = cv.hud.save_load_modal.visible and not cv.hud.is_save_confirm_open()
	var tut_notice_shown: bool = cv.hud.save_load_modal._lbl_tutorial_notice != null and cv.hud.save_load_modal._lbl_tutorial_notice.visible
	_check(modal_opened_in_tut and tut_notice_shown,
		"v0.18.5: Tutorial campaign opens multi-slot Save/Load modal with tutorial notice",
		"opened=%s notice=%s" % [str(modal_opened_in_tut), str(tut_notice_shown)])
	cv.queue_free()

	# 4. BattleView Esc opens BattleSettingsModal (pausing) and Esc closes (restoring pause state)
	GameSession.start_skirmish_mode()
	var bat_packed: PackedScene = load("res://scenes/battle.tscn") as PackedScene
	var bv: BattleView = bat_packed.instantiate() as BattleView
	root.add_child(bv)
	if bv.hud.is_pre_battle_open():
		bv.hud.close_pre_battle()
		bv._on_pre_battle_cancelled()
	bv.paused = false
	bv.selected_squad_ids.clear()
	if bv.hud.is_help_open():
		bv.hud.toggle_help()
	var k_esc: InputEventKey = InputEventKey.new()
	k_esc.physical_keycode = KEY_ESCAPE
	k_esc.keycode = KEY_ESCAPE
	k_esc.pressed = true
	bv._unhandled_input(k_esc)
	var settings_opened_and_paused: bool = bv.hud.is_settings_open() and bv.paused
	bv._unhandled_input(k_esc)
	var settings_closed_and_resumed: bool = (not bv.hud.is_settings_open()) and (not bv.paused)
	_check(settings_opened_and_paused and settings_closed_and_resumed,
		"v0.18.5: BattleView Esc opens/closes unified Settings modal and pauses/resumes battle",
		"open=%s close=%s" % [str(settings_opened_and_paused), str(settings_closed_and_resumed)])
	bv.queue_free()
