extends SceneTree
## Headless Sandbox Progression & Balance Overhaul Verification Suite.
## Verifies:
##  1. Lv.1 Solo Protagonist vs 6 outlaw_looter in BattleWorld -> Protagonist WINS
##  2. Lv.1 Solo Protagonist vs 16 forest_bandits in BattleWorld -> Protagonist LOSES
##  3. Grown Romance Protagonist (Lv.15, prowess=75, riding=65) vs 16 outlaw_brigand -> Grown Protagonist WINS
##  4. Apex Bandit Boss (boss_forest_king / boss_sea_reaver) vs Average Lord (85-95 men) -> Bandit Boss WINS
##  5. Apex Bandit Boss vs King (lord_aurelia_1, 195 men) -> King WINS
##  6. Map Speed Size Gradient (solo mounted hero > 15 foot > 50 foot > 120 mixed lord > 220 royal army)
##     AND get_map_speed == get_map_speed_fast parity across all cases
##  7. Penniless Incapacitated Free Town Recovery (0 gold + 0 ready troops + gravely wounded hero)

const DT: float = 0.05
const MAX_SIM_TIME: float = 240.0

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=== Calardia Sandbox Progression & Balance Verification Suite ===")
	var reg: DataRegistry = DataRegistry.new()
	if not reg.load_all():
		printerr("[FATAL] DataRegistry failed to load")
		quit(1)
		return

	var cw: CampaignWorld = CampaignWorld.new()
	if not cw.start_new_campaign("aurelia", "演义校验团", 202612, reg):
		printerr("[FATAL] CampaignWorld failed to start")
		quit(1)
		return

	_test_1_lv1_hero_vs_6_looters(cw)
	_test_2_lv1_hero_vs_16_forest_bandits(cw)
	_test_3_grown_hero_vs_16_brigands(cw)
	_test_4_apex_boss_vs_average_lord(cw)
	_test_5_apex_boss_vs_king(cw)
	_test_6_map_speed_gradient_and_fast_parity(cw)
	_test_7_penniless_free_town_recovery(reg)

	print("=== SUMMARY: test_balance_progression: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s%s" % [label, (" -- " + detail) if not detail.is_empty() else ""])
	else:
		_failed += 1
		printerr("[FAIL] %s%s" % [label, (" -- " + detail) if not detail.is_empty() else ""])


func _make_hero_entry(cw: CampaignWorld, hero: CampaignHero, is_commander: bool = true) -> Dictionary:
	var h_udef: Dictionary = hero.to_battle_unit_def(cw.registry, cw.hero_rules, 0.0)
	return {
		"unit_id": String(h_udef["id"]),
		"count": 1,
		"is_commander": is_commander,
		"formation_id": "line",
		"is_hero": true,
		"hero_id": hero.id,
		"start_hp_ratio": 1.0,
		"unit_def_override": h_udef,
	}


func _build_party_entries(cw: CampaignWorld, party: CampaignParty, max_groups: int = 6) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var has_cmd: bool = false
	for h in party.get_living_heroes():
		entries.append(_make_hero_entry(cw, h, not has_cmd))
		has_cmd = true
	var groups: Array[Dictionary] = party.build_default_battle_groups(cw.registry, max_groups)
	for g in groups:
		var g_dup: Dictionary = g.duplicate(true)
		g_dup["is_commander"] = not has_cmd
		has_cmd = true
		entries.append(g_dup)
	return entries


func _run_battle(
	cw: CampaignWorld,
	seed_val: int,
	t0_faction: String,
	t0_entries: Array[Dictionary],
	t1_faction: String,
	t1_entries: Array[Dictionary],
	t0_ai_tier: int = 4,
	t1_ai_tier: int = 4
) -> Dictionary:
	var params: BattleSceneParams = BattleSceneParams.create_field_default(seed_val)
	params.ruggedness = 0.25
	params.forest_density = 0.08
	params.has_river = false
	params.team0_ai_tier = t0_ai_tier
	params.team1_ai_tier = t1_ai_tier
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		cw.registry, params, t0_faction, t0_entries, t1_faction, t1_entries, false
	)
	var bw: BattleWorld = BattleWorld.new()
	if not bw.initialize(setup, cw.registry, true):
		return {"ok": false, "winner": -1}
	var steps: int = int(MAX_SIM_TIME / DT)
	for _i in range(steps):
		bw.step(DT)
		bw.clear_visual_events()
		if bw.battle_over:
			break
	var res: BattleResult = bw.build_result()
	var t0: Dictionary = res.team_totals[0] as Dictionary
	var t1: Dictionary = res.team_totals[1] as Dictionary
	return {
		"ok": true,
		"winner": res.winner_team,
		"elapsed": res.elapsed_time,
		"t0_surv": int(t0["survivors"]),
		"t0_cas": int(t0["casualties"]),
		"t0_kills": int(t0["kills"]),
		"t1_surv": int(t1["survivors"]),
		"t1_cas": int(t1["casualties"]),
		"t1_kills": int(t1["kills"]),
	}


func _find_boss_template(cw: CampaignWorld, boss_id: String) -> Dictionary:
	for bt_var in cw.bandit_boss_templates:
		var bt: Dictionary = bt_var as Dictionary
		if String(bt.get("id", "")) == boss_id:
			return bt
	return {}


func _build_boss_party(cw: CampaignWorld, boss_id: String, use_mid_retinue: bool = true) -> CampaignParty:
	var tmpl: Dictionary = _find_boss_template(cw, boss_id)
	var p: CampaignParty = CampaignParty.new()
	p.id = "test_" + boss_id
	p.kind = "bandit"
	p.faction_id = "outlaws"
	p.ai_tier = int(tmpl.get("ai_tier", 4))
	var bh: CampaignHero = CampaignHero.create_from_template(tmpl, true)
	p.heroes.append(bh)
	for r_var in (tmpl.get("boss_retinue", []) as Array):
		var r: Dictionary = r_var as Dictionary
		var lo: int = int(r.get("min", 10))
		var hi: int = int(r.get("max", 14))
		var cnt: int = (lo + hi) / 2 if use_mid_retinue else hi
		p.add_troops(String(r.get("unit_id", "")), cnt)
	return p


func _test_1_lv1_hero_vs_6_looters(cw: CampaignWorld) -> void:
	var ph: CampaignHero = CampaignHero.create_player_hero("新晋佣兵", "aurelia", cw.hero_data)
	var t0: Array[Dictionary] = [_make_hero_entry(cw, ph, true)]
	var t1: Array[Dictionary] = [{"unit_id": "outlaw_looter", "count": 6, "formation_id": "line", "is_commander": true}]
	var out: Dictionary = _run_battle(cw, 41001, "aurelia", t0, "outlaws", t1, 4, 2)
	var h_str: float = ph.get_combat_strength(cw.hero_rules)
	var looter_6_str: float = DataRegistry.estimate_troop_strength(cw.registry.get_unit("outlaw_looter"), 6)
	_check(
		bool(out.get("ok", false)) and int(out["winner"]) == 0,
		"Battle 1: Lv.1 Solo Protagonist defeats 6 outlaw_looter",
		"winner=%d t=%.1fs hero_kills=%d looter_surv=%d str=%.0f vs %.0f" % [
			int(out["winner"]), float(out.get("elapsed", 0.0)), int(out.get("t0_kills", 0)),
			int(out.get("t1_surv", 0)), h_str, looter_6_str
		]
	)


func _test_2_lv1_hero_vs_16_forest_bandits(cw: CampaignWorld) -> void:
	var ph: CampaignHero = CampaignHero.create_player_hero("新晋佣兵", "aurelia", cw.hero_data)
	var t0: Array[Dictionary] = [_make_hero_entry(cw, ph, true)]
	var t1: Array[Dictionary] = [
		{"unit_id": "outlaw_forest_poacher", "count": 8, "formation_id": "loose", "is_commander": false},
		{"unit_id": "outlaw_forest_bandit", "count": 8, "formation_id": "loose", "is_commander": true},
	]
	var out: Dictionary = _run_battle(cw, 41002, "aurelia", t0, "outlaws", t1, 4, 2)
	_check(
		bool(out.get("ok", false)) and int(out["winner"]) == 1,
		"Battle 2: Lv.1 Solo Protagonist loses to 16 forest_bandits",
		"winner=%d t=%.1fs hero_kills=%d bandit_surv=%d" % [
			int(out["winner"]), float(out.get("elapsed", 0.0)), int(out.get("t0_kills", 0)), int(out.get("t1_surv", 0))
		]
	)


func _test_3_grown_hero_vs_16_brigands(cw: CampaignWorld) -> void:
	var ph: CampaignHero = CampaignHero.create_player_hero("百战名将", "aurelia", cw.hero_data)
	ph.level = 15
	ph.skills["prowess"] = 75
	ph.skills["riding_combat"] = 65
	ph.select_perk("prowess", 25, "prowess_25_a", cw.skill_data)
	ph.select_perk("prowess", 50, "prowess_50_b", cw.skill_data)
	ph.select_perk("prowess", 75, "prowess_75_b", cw.skill_data)
	var udef: Dictionary = ph.to_battle_unit_def(cw.registry, cw.hero_rules, 0.0)
	var t0: Array[Dictionary] = [_make_hero_entry(cw, ph, true)]
	var t1: Array[Dictionary] = [{"unit_id": "outlaw_brigand", "count": 16, "formation_id": "shield_wall", "is_commander": true}]
	var out: Dictionary = _run_battle(cw, 41003, "aurelia", t0, "outlaws", t1, 4, 3)
	_check(
		bool(out.get("ok", false)) and int(out["winner"]) == 0,
		"Battle 3: Grown Romance Hero (Lv.15, prowess=75) defeats 16 T2 outlaw_brigand",
		"winner=%d t=%.1fs spd=%.2f hp=%.0f cleave=%d kills=%d brigand_surv=%d" % [
			int(out["winner"]), float(out.get("elapsed", 0.0)), float(udef["move_speed"]),
			float(udef["hp"]), int(udef["cleave_targets"]), int(out.get("t0_kills", 0)), int(out.get("t1_surv", 0))
		]
	)


func _test_4_apex_boss_vs_average_lord(cw: CampaignWorld) -> void:
	var boss_fk: CampaignParty = _build_boss_party(cw, "boss_forest_king")
	var boss_sr: CampaignParty = _build_boss_party(cw, "boss_sea_reaver")
	var avg_lord_a: CampaignParty = cw.get_lord("lord_aurelia_7")
	var avg_lord_b: CampaignParty = cw.get_lord("lord_aurelia_5")

	var fk_str: float = boss_fk.get_combat_strength(cw.registry, cw.hero_rules)
	var sr_str: float = boss_sr.get_combat_strength(cw.registry, cw.hero_rules)
	var la_str: float = avg_lord_a.get_combat_strength(cw.registry, cw.hero_rules)
	var lb_str: float = avg_lord_b.get_combat_strength(cw.registry, cw.hero_rules)

	_check(
		fk_str > la_str and sr_str > lb_str,
		"Overworld Strength: Apex Outlaw Warlords outrank average 85-95 man lords",
		"fk=%.0f(%d) > aur7=%.0f(%d) | sr=%.0f(%d) > aur5=%.0f(%d)" % [
			fk_str, boss_fk.get_total_troops(), la_str, avg_lord_a.get_total_troops(),
			sr_str, boss_sr.get_total_troops(), lb_str, avg_lord_b.get_total_troops()
		]
	)

	var out_fk: Dictionary = _run_battle(
		cw, 41004,
		"outlaws", _build_party_entries(cw, boss_fk),
		avg_lord_a.faction_id, _build_party_entries(cw, avg_lord_a),
		boss_fk.ai_tier, avg_lord_a.ai_tier
	)
	_check(
		bool(out_fk.get("ok", false)) and int(out_fk["winner"]) == 0,
		"Battle 4a: Apex Boss (boss_forest_king) defeats average lord (lord_aurelia_7)",
		"winner=%d t=%.1fs boss_surv=%d lord_surv=%d" % [
			int(out_fk["winner"]), float(out_fk.get("elapsed", 0.0)), int(out_fk.get("t0_surv", 0)), int(out_fk.get("t1_surv", 0))
		]
	)

	var out_sr: Dictionary = _run_battle(
		cw, 41005,
		"outlaws", _build_party_entries(cw, boss_sr),
		avg_lord_b.faction_id, _build_party_entries(cw, avg_lord_b),
		boss_sr.ai_tier, avg_lord_b.ai_tier
	)
	_check(
		bool(out_sr.get("ok", false)) and int(out_sr["winner"]) == 0,
		"Battle 4b: Apex Boss (boss_sea_reaver) defeats average lord (lord_aurelia_5)",
		"winner=%d t=%.1fs boss_surv=%d lord_surv=%d" % [
			int(out_sr["winner"]), float(out_sr.get("elapsed", 0.0)), int(out_sr.get("t0_surv", 0)), int(out_sr.get("t1_surv", 0))
		]
	)


func _test_5_apex_boss_vs_king(cw: CampaignWorld) -> void:
	var boss_fk: CampaignParty = _build_boss_party(cw, "boss_forest_king")
	var king: CampaignParty = cw.get_lord("lord_aurelia_1")
	var fk_str: float = boss_fk.get_combat_strength(cw.registry, cw.hero_rules)
	var king_str: float = king.get_combat_strength(cw.registry, cw.hero_rules)
	_check(
		king_str > fk_str,
		"Overworld Strength: Sovereign King outranks Apex Outlaw Warlord",
		"king=%.0f(%d) > fk=%.0f(%d)" % [king_str, king.get_total_troops(), fk_str, boss_fk.get_total_troops()]
	)
	var out_k: Dictionary = _run_battle(
		cw, 41006,
		"outlaws", _build_party_entries(cw, boss_fk),
		king.faction_id, _build_party_entries(cw, king),
		boss_fk.ai_tier, king.ai_tier
	)
	_check(
		bool(out_k.get("ok", false)) and int(out_k["winner"]) == 1,
		"Battle 5: Sovereign King (lord_aurelia_1, 195 men) defeats Apex Bandit Boss",
		"winner=%d t=%.1fs boss_surv=%d king_surv=%d" % [
			int(out_k["winner"]), float(out_k.get("elapsed", 0.0)), int(out_k.get("t0_surv", 0)), int(out_k.get("t1_surv", 0))
		]
	)


func _test_6_map_speed_gradient_and_fast_parity(cw: CampaignWorld) -> void:
	var reg: DataRegistry = cw.registry
	var rules: Dictionary = cw.rules

	# 1. Solo mounted hero
	var p_solo: CampaignParty = CampaignParty.new()
	p_solo.kind = "player"
	p_solo.heroes.append(CampaignHero.create_player_hero("独行侠", "aurelia", cw.hero_data))

	# 2. 15-man foot band
	var p_15: CampaignParty = CampaignParty.new()
	p_15.kind = "player"
	p_15.add_troops("aurelia_footman", 15)

	# 3. 50-man foot band
	var p_50: CampaignParty = CampaignParty.new()
	p_50.kind = "player"
	p_50.add_troops("aurelia_footman", 50)

	# 4. 120-man mixed lord (~30% cav + mounted lord hero)
	var p_120: CampaignParty = CampaignParty.new()
	p_120.kind = "lord"
	p_120.heroes.append(CampaignHero.create_player_hero("领主", "aurelia", cw.hero_data))
	p_120.add_troops("aurelia_footman", 84)
	p_120.add_troops("aurelia_man_at_arms", 36)

	# 5. 220-man royal army (~30% cav + mounted king hero)
	var p_220: CampaignParty = CampaignParty.new()
	p_220.kind = "lord"
	p_220.heroes.append(CampaignHero.create_player_hero("国王", "aurelia", cw.hero_data))
	p_220.add_troops("aurelia_footman", 154)
	p_220.add_troops("aurelia_knight", 66)

	var cases: Array[CampaignParty] = [p_solo, p_15, p_50, p_120, p_220]
	var spds: Array[float] = []
	var parity_ok: bool = true
	for cp in cases:
		var s_full: float = cp.get_map_speed(reg, 1.0, cw.item_catalog, {}, {}, rules)
		var s_fast: float = cp.get_map_speed_fast(cw, 1.0, cw.item_catalog)
		if absf(s_full - s_fast) > 0.0001:
			parity_ok = false
		spds.append(s_full)

	_check(
		parity_ok,
		"Map Speed Parity: get_map_speed == get_map_speed_fast across all army sizes",
		"speeds=[%.2f, %.2f, %.2f, %.2f, %.2f]" % [spds[0], spds[1], spds[2], spds[3], spds[4]]
	)
	_check(
		spds[0] > spds[1] and spds[1] > spds[2] and spds[2] > spds[3] and spds[3] > spds[4],
		"Map Speed Gradient: solo_mounted_hero > 15_foot > 50_foot > 120_mixed_lord > 220_royal_army",
		"solo=%.2f > 15f=%.2f > 50f=%.2f > 120m=%.2f > 220r=%.2f" % [spds[0], spds[1], spds[2], spds[3], spds[4]]
	)


func _test_7_penniless_free_town_recovery(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "落魄重伤团", 41007, reg)
	var town: CampaignSettlement = cw.get_settlement("aurelia_capital")
	cw.player.pos = town.pos
	cw.player.gold = 0
	cw.player.troops.clear()
	var ph: CampaignHero = cw.player.get_player_hero()
	ph.resilient = false
	ph.wounded_days = 4.0
	ph.hp_ratio = 0.25

	_check(
		not cw.player.has_combat_capable_forces() and cw.is_free_charity_rest_eligible(),
		"Charity Rest Eligible: 0 gold + 0 ready troops + gravely wounded protagonist"
	)

	var res: Dictionary = cw.start_resting_in_town(town.id)
	_check(
		bool(res.get("ok", false)) and cw.resting_settlement_id == town.id,
		"Charity Rest Start: penniless incapacitated player can rest in friendly town for free",
		str(res)
	)

	# Simulate up to 7 days of free town rest
	cw.time_speed = 2.5
	for _step in range(260):
		cw.step(0.1)
		if cw.player.has_combat_capable_forces():
			break

	_check(
		cw.player.has_combat_capable_forces() and ph.resilient and ph.wounded_days <= 0.01 and cw.player.gold == 0,
		"Charity Rest Recovery: protagonist recovers Resilience for 0 gold and regains combat capability",
		"ready=%s resilient=%s wd=%.2f gold=%d resting=%s" % [
			str(cw.player.has_combat_capable_forces()), str(ph.resilient), ph.wounded_days, cw.player.gold, cw.resting_settlement_id
		]
	)
