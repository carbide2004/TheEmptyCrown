extends SceneTree
## Kingdom wars, diplomacy, player standing ladder, hostile interactions & quests (v0.12).
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/test_kingdom_wars.gd

var _passed: int = 0
var _failed: int = 0
var _reg: DataRegistry = null


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		print("[FAIL] %s :: %s" % [label, detail])


func _run() -> void:
	_reg = DataRegistry.new()
	if not _reg.load_all():
		_check("DataRegistry loads", false)
		quit(1)
		return
	_test_data_and_borders()
	_test_opening_war_and_long_run_diplomacy()
	_test_lord_war_ai_battle()
	_test_mercenary_contract()
	_test_vassal_capture_and_ransom()
	_test_neutral_attack_penalty()
	_test_village_raid()
	_test_join_side_choice()
	_test_side_quests()
	_test_stale_quests()
	_test_main_story()
	_test_save_round_trip()
	_test_tutorial_has_no_wars()
	_test_real_auto_resolve_vs_lord()
	print("")
	print("SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)


func _new_world(seed_val: int) -> CampaignWorld:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "王国测试团", seed_val, _reg)
	return cw


func _set_day(cw: CampaignWorld, day: int) -> void:
	cw.campaign_hours = float(day - 1) * 24.0 + 9.0


func _first_lord(cw: CampaignWorld, fid: String) -> CampaignParty:
	for l in cw.lords:
		if l.faction_id == fid and l.is_active_on_map():
			return l
	return null


func _first_village(cw: CampaignWorld, fid: String) -> CampaignSettlement:
	for s in cw.settlements:
		if s.kind == "village" and s.faction_id == fid:
			return s
	return null


func _fake_victory(setup: BattleSetup) -> BattleResult:
	## Team 0 wins: every team-1 squad is wiped, team 0 loses nobody.
	var res: BattleResult = BattleResult.new()
	res.finished = true
	res.winner_team = 0
	res.elapsed_time = 40.0
	var sq_id: int = 1
	for sq in setup.squads:
		var team: int = int(sq.get("team", 0))
		var n: int = int(sq.get("count", 1))
		var hid: String = String(sq.get("hero_id", ""))
		res.squad_results.append({
			"squad_id": sq_id, "team": team, "unit_id": String(sq.get("unit_id", "")), "name_zh": "",
			"initial": n, "survivors": n if team == 0 else 0, "casualties": 0 if team == 0 else n,
			"routed": 0, "kills": 1, "xp": 20, "is_commander": bool(sq.get("is_commander", false)),
			"is_hero": not hid.is_empty(), "hero_id": hid, "hp_remaining": 100.0, "max_hp": 100.0,
			"is_allied_ai": bool(sq.get("is_allied_ai", false)), "owner_party_id": String(sq.get("owner_party_id", "")),
		})
		sq_id += 1
	return res


func _beef_up_player(cw: CampaignWorld) -> void:
	cw.player.add_troops("aurelia_levy", 30)


# ---------------------------------------------------------------------------

func _test_data_and_borders() -> void:
	var cw: CampaignWorld = _new_world(7001)
	_check("Diplomacy data: 6 kingdoms", cw.diplomacy.kingdoms.size() == 6, str(cw.diplomacy.kingdoms))
	_check("Quest data loads templates & 7 main stages", cw.quests.templates().size() >= 7 and cw.quests.main_stages().size() == 7)
	_check("Borders computed between kingdoms", cw.diplomacy.borders.size() >= 5, str(cw.diplomacy.borders))
	var caps: Dictionary = {"aurelia": "aurelia_capital", "greystone": "greystone_city", "valgard": "valgard_harbor",
		"frostmarch": "frostmarch_citadel", "ashland": "ashland_ordu", "solari": "solari_oasis"}
	var all_ok: bool = true
	for k in caps.keys():
		var c: CampaignSettlement = cw.get_kingdom_capital(String(k))
		if c == null or c.id != String(caps[k]):
			all_ok = false
	_check("get_kingdom_capital resolves each realm's capital", all_ok)
	_check("Kingdoms start at peace", cw.diplomacy.wars.is_empty())
	_check("Initial quest offers generated", cw.quests.offers.size() >= 20, "offers=%d" % cw.quests.offers.size())


func _test_opening_war_and_long_run_diplomacy() -> void:
	var cw: CampaignWorld = _new_world(7002)
	_set_day(cw, 2)
	cw._process_kingdom_daily()
	_check("Opening war: Aurelia vs Frostmarch on day 2", cw.diplomacy.is_at_war("aurelia", "frostmarch"))
	var has_log: bool = false
	for e in cw.event_log:
		if String(e.get("text", "")).contains("宣战"):
			has_log = true
	_check("War declaration appears in the event log", has_log)
	_check("War declaration appears in the war log", not cw.diplomacy.war_log.is_empty())

	var wars_seen: int = 0
	var peaces_seen: int = 0
	var max_wars_ok: bool = true
	var truce_ok: bool = true
	var strengths: Dictionary = cw.get_kingdom_strengths()
	for day in range(3, 260):
		var evs: Array[Dictionary] = cw.diplomacy.evaluate(cw.rng, day, strengths)
		for ev in evs:
			if String(ev["kind"]) == "war":
				wars_seen += 1
			else:
				peaces_seen += 1
		for k in cw.diplomacy.kingdoms:
			if cw.diplomacy.count_wars(k) > 2:
				max_wars_ok = false
		for key in cw.diplomacy.truces.keys():
			if int(cw.diplomacy.truces[key]) > day and cw.diplomacy.wars.has(key):
				truce_ok = false
	_check("Long run: new wars are declared (%d)" % wars_seen, wars_seen >= 3)
	_check("Long run: peace is made (%d)" % peaces_seen, peaces_seen >= 2)
	_check("No kingdom exceeds max simultaneous wars", max_wars_ok)
	_check("No war breaks an active truce", truce_ok)


func _test_lord_war_ai_battle() -> void:
	var cw: CampaignWorld = _new_world(7003)
	cw.diplomacy.declare_war("aurelia", "frostmarch", 1, "test")
	var a: CampaignParty = _first_lord(cw, "aurelia")
	var f: CampaignParty = _first_lord(cw, "frostmarch")
	a.add_troops("aurelia_levy", 40) # clearly stronger
	var spot: Vector2 = cw.terrain.clamp_to_passable(Vector2(0.0, 0.0))
	a.pos = spot
	f.pos = cw.terrain.clamp_to_passable(spot + Vector2(2.0, 0.0))
	a.encounter_cooldown = 0.0
	f.encounter_cooldown = 0.0
	a.rest_timer_hours = 0.0
	f.rest_timer_hours = 0.0
	a.ai_state = "patrol"
	cw.player.pos = cw.terrain.clamp_to_passable(Vector2(300.0, 300.0))
	for _i in range(6):
		cw._step_lords(0.05)
		if a.is_in_overworld_battle():
			break
	_check("Warring lords engage each other on the map", a.is_in_overworld_battle() and a.active_battle_id == f.active_battle_id,
		"a=%s f=%s" % [a.active_battle_id, f.active_battle_id])
	var ob: OverworldBattle = cw.get_overworld_battle(a.active_battle_id)
	var guard: int = 0
	while ob != null and cw.get_overworld_battle(ob.id) != null and guard < 200:
		cw._step_overworld_battles(1.0)
		guard += 1
	_check("Kingdom battle resolves", cw.get_overworld_battle(ob.id if ob != null else "") == null)
	var score: int = cw.diplomacy.get_score_for("aurelia", "frostmarch") + cw.diplomacy.get_score_for("frostmarch", "aurelia")
	_check("War score recorded after the lord battle", score > 0, "score=%d" % score)
	var loser_down: bool = (a.respawn_timer_hours > 0.0) != (f.respawn_timer_hours > 0.0)
	_check("Exactly one lord was defeated (respawning)", loser_down, "a=%.1f f=%.1f" % [a.respawn_timer_hours, f.respawn_timer_hours])


func _test_mercenary_contract() -> void:
	var cw: CampaignWorld = _new_world(7004)
	cw.diplomacy.declare_war("aurelia", "frostmarch", 1, "test")
	cw.player.renown = 10
	_check("Mercenary contract needs renown", not bool(cw.get_rank_check("mercenary", "aurelia").get("ok", true)))
	_check("Peaceful realm does not hire mercenaries", not bool(cw.get_rank_check("mercenary", "valgard").get("ok", true)))
	cw.player.renown = 60
	var r: Dictionary = cw.sign_mercenary_contract("aurelia")
	_check("Sign mercenary contract with Aurelia", bool(r.get("ok", false)) and cw.diplomacy.player_status == "mercenary", str(r))
	var f: CampaignParty = _first_lord(cw, "frostmarch")
	_check("Enemy lords are hostile to a mercenary", cw.is_party_hostile_to_player(f))
	_check("Own-side lords are not hostile", not cw.is_party_hostile_to_player(_first_lord(cw, "aurelia")))
	var merc_chk: Dictionary = cw.get_intercept_check(f.id)
	_check("Mercenary can actively intercept warring enemy lords (without fief rights)",
		bool(merc_chk.get("ok", false)) and bool(merc_chk.get("hostile", false)) and not cw.diplomacy.has_fief_rights(), str(merc_chk))
	cw.diplomacy.merit = 10
	var g0: int = cw.player.gold
	cw._process_kingdom_payroll()
	_check("Weekly mercenary pay + merit gold arrives", cw.player.gold > g0 + 60 and cw.diplomacy.merit == 0, "gained=%d" % (cw.player.gold - g0))
	var end_r: Dictionary = cw.end_mercenary_contract()
	_check("Contract can be cancelled at any time", bool(end_r.get("ok", false)) and cw.diplomacy.player_status == "free")


func _test_vassal_capture_and_ransom() -> void:
	var cw: CampaignWorld = _new_world(7005)
	cw.diplomacy.declare_war("aurelia", "frostmarch", 1, "test")
	cw.player.renown = 200
	cw.faction_relations["aurelia"] = 45
	var lim0: int = cw.player.get_party_limit(cw.rules, cw.get_player_modifiers())
	var r: Dictionary = cw.swear_vassal_oath("aurelia")
	_check("Swear fealty as a vassal", bool(r.get("ok", false)) and cw.diplomacy.player_status == "vassal", str(r))
	var fief: CampaignSettlement = cw.get_settlement(cw.diplomacy.fief_ids[0] if not cw.diplomacy.fief_ids.is_empty() else "")
	_check("Vassal receives an Aurelian village fief", fief != null and fief.faction_id == "aurelia" and fief.kind == "village")
	_check("Vassal party-size bonus applies", cw.player.get_party_limit(cw.rules, cw.get_player_modifiers()) >= lim0 + 12)

	_beef_up_player(cw)
	var f: CampaignParty = _first_lord(cw, "frostmarch")
	f.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.0, 0.0))
	var chk: Dictionary = cw.get_intercept_check(f.id)
	_check("Vassal may intercept an enemy lord", bool(chk.get("ok", false)) and bool(chk.get("hostile", false)), str(chk))
	var ord: Dictionary = cw.order_intercept_party(f.id)
	_check("Intercept order engages the adjacent lord", bool(ord.get("ok", false)) and cw.pending_encounter_bandit_id == f.id, str(ord))
	cw.diplomacy.data["captivity"]["base_capture_chance"] = 1.0
	var setup: BattleSetup = cw.prepare_encounter_battle(f.id, cw.get_initial_battle_groups_for_player())
	_check("Encounter battle setup vs a lord", setup != null)
	if setup == null:
		return
	var deb: Dictionary = cw.apply_battle_result(_fake_victory(setup), false)
	_check("Defeated lord leaves the map", f.respawn_timer_hours > 0.0)
	_check("Lord captured as a prisoner", cw.diplomacy.is_lord_captive(f.id) and cw.diplomacy.captive_lords.size() == 1)
	_check("Debrief carries kingdom notes", (deb.get("kingdom_notes", []) as Array).size() >= 1, str(deb.get("kingdom_notes", [])))
	_check("War merit awarded", cw.diplomacy.merit > 0, "merit=%d" % cw.diplomacy.merit)
	var t0: float = f.respawn_timer_hours
	cw._step_lords(5.0)
	_check("Captive lord's respawn is frozen", is_equal_approx(f.respawn_timer_hours, t0))
	var g0: int = cw.player.gold
	var ransom: int = cw.get_captive_ransom(0)
	var rr: Dictionary = cw.ransom_captive_lord(0)
	_check("Ransom pays gold (vassal multiplier)", bool(rr.get("ok", false)) and cw.player.gold == g0 + ransom and ransom >= 600, "ransom=%d" % ransom)
	_check("Ransomed lord will return home", not cw.diplomacy.is_lord_captive(f.id) and f.respawn_timer_hours <= 40.0)
	# Release path
	var f2: CampaignParty = null
	for l in cw.lords:
		if l.faction_id == "frostmarch" and l != f and l.is_active_on_map():
			f2 = l
			break
	cw._defeat_party_after_player_battle(f2)
	var rel0: int = cw.get_faction_relation("frostmarch")
	var rl: Dictionary = cw.release_captive_lord(0)
	_check("Releasing a captive lord improves relation", bool(rl.get("ok", false)) and cw.get_faction_relation("frostmarch") > rel0)
	cw._defeat_party_after_player_battle(f2)
	_check("Generic lord defeat is idempotent", cw.diplomacy.captive_lords.size() == 0)


func _test_neutral_attack_penalty() -> void:
	var cw: CampaignWorld = _new_world(7006)
	_beef_up_player(cw)
	var g: CampaignParty = _first_lord(cw, "greystone")
	g.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.0, 0.0))
	var chk: Dictionary = cw.get_intercept_check(g.id)
	_check("Neutral lord needs a forced attack", bool(chk.get("needs_force", false)))
	var r0: Dictionary = cw.order_intercept_party(g.id)
	_check("Plain right-click does not attack a neutral", cw.pending_encounter_bandit_id.is_empty() and bool(r0.get("needs_force", false)))
	cw.order_intercept_party(g.id, true)
	_check("Forced attack engages the neutral lord", cw.pending_encounter_bandit_id == g.id)
	var rel0: int = cw.get_faction_relation("greystone")
	var hostile_rel: int = int(cw.diplomacy.cfg("player_hostility").get("hostile_relation", -30))
	var expected_rel: int = mini(rel0 - 25, hostile_rel)
	var setup: BattleSetup = cw.prepare_encounter_battle(g.id, cw.get_initial_battle_groups_for_player())
	cw.prepare_encounter_battle(g.id, cw.get_initial_battle_groups_for_player()) # re-prepare must not double-penalize
	_check("Attacking a neutral immediately turns them hostile once", cw.get_faction_relation("greystone") == expected_rel and cw.is_faction_hostile_to_player("greystone"), "rel=%d" % cw.get_faction_relation("greystone"))
	if setup != null:
		cw.apply_battle_result(_fake_victory(setup), false)
	_check("Free company beating a lord does not capture (vassal perk)", cw.diplomacy.captive_lords.is_empty() and g.respawn_timer_hours > 0.0)
	# Vassal attacking a peaceful third kingdom turns them hostile to the player without dragging the liege into war
	cw.diplomacy.declare_war("aurelia", "frostmarch", 1, "t")
	cw.player.renown = 200
	cw.faction_relations["aurelia"] = 45
	cw.swear_vassal_oath("aurelia")
	_check("Cannot target own liege's lords", not bool(cw.get_intercept_check(_first_lord(cw, "aurelia").id).get("ok", true)))
	var third_lord: CampaignParty = _first_lord(cw, "solari")
	if third_lord != null:
		third_lord.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.0, 0.0))
		cw.faction_relations["solari"] = 0
		cw._on_player_attacked_party(third_lord)
		_check("Vassal attacking a third kingdom turns them hostile personally without starting a liege war",
			cw.is_faction_hostile_to_player("solari") and not cw.diplomacy.is_at_war("aurelia", "solari"),
			"rel=%d war=%s" % [cw.get_faction_relation("solari"), str(cw.diplomacy.is_at_war("aurelia", "solari"))])


func _test_village_raid() -> void:
	var cw: CampaignWorld = _new_world(7007)
	cw.diplomacy.declare_war("aurelia", "frostmarch", 1, "test")
	cw.player.renown = 200
	cw.faction_relations["aurelia"] = 45
	cw.swear_vassal_oath("aurelia")
	_beef_up_player(cw)
	var v: CampaignSettlement = _first_village(cw, "frostmarch")
	var friendly_v: CampaignSettlement = _first_village(cw, "greystone")
	_check("Cannot raid a neutral village", not bool(cw.get_raid_check(friendly_v.id).get("ok", true)))
	var chk: Dictionary = cw.get_raid_check(v.id)
	_check("Can raid an enemy village", bool(chk.get("ok", false)), str(chk))
	var r: Dictionary = cw.start_village_raid(v.id)
	var mid: String = String(r.get("party_id", ""))
	_check("Raid raises militia as an encounter", bool(r.get("ok", false)) and cw.pending_encounter_bandit_id == mid and cw.get_ai_party(mid).kind == "militia")
	var g0: int = cw.player.gold
	var p0: float = v.prosperity
	var setup: BattleSetup = cw.prepare_encounter_battle(mid, cw.get_initial_battle_groups_for_player())
	_check("Militia battle setup", setup != null)
	if setup == null:
		return
	cw.apply_battle_result(_fake_victory(setup), false)
	_check("Raid loot gold", cw.player.gold > g0 + 100, "gain=%d" % (cw.player.gold - g0))
	_check("Village marked raided & poorer", cw.is_settlement_raided(v) and v.prosperity < p0)
	_check("Militia party removed", cw.get_ai_party(mid) == null)
	_check("Raided village cannot be raided or recruit", not bool(cw.get_raid_check(v.id).get("ok", true)) and not bool(cw.recruit_from_village(v.id, 1).get("ok", true)))
	_check("Raid adds war score", cw.diplomacy.get_score_for("aurelia", "frostmarch") > 0)
	# Retreat from a raid removes the levy
	var v2: CampaignSettlement = null
	for s in cw.settlements:
		if s.kind == "village" and s.faction_id == "frostmarch" and s != v:
			v2 = s
			break
	var r2: Dictionary = cw.start_village_raid(v2.id)
	cw.attempt_retreat_from_encounter(String(r2.get("party_id", "")))
	_check("Calling off a raid dismisses the militia", cw.get_ai_party(String(r2.get("party_id", ""))) == null and cw.pending_encounter_bandit_id.is_empty())


func _test_join_side_choice() -> void:
	var cw: CampaignWorld = _new_world(7008)
	cw.diplomacy.declare_war("aurelia", "frostmarch", 1, "test")
	cw.player.renown = 80
	cw.sign_mercenary_contract("aurelia")
	_beef_up_player(cw)
	var a: CampaignParty = _first_lord(cw, "aurelia")
	var f: CampaignParty = _first_lord(cw, "frostmarch")
	var spot: Vector2 = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(2.0, 0.0))
	a.pos = spot
	f.pos = spot
	var ob: OverworldBattle = cw.start_overworld_battle(f, a) # enemy is side A, our liege on side B
	var info: Dictionary = cw.get_join_side_info(ob)
	_check("Auto side choice puts the player with the liege (side B)", String(info.get("side", "")) == "b", str(info))
	var setup: BattleSetup = cw.prepare_join_battle(ob.id, cw.get_initial_battle_groups_for_player())
	_check("Join battle setup on side B", setup != null and String(cw.active_battle_context.get("player_side", "")) == "b")
	if setup != null:
		var allies: Array = cw.active_battle_context.get("ally_ids", []) as Array
		_check("Liege lord fights as our ally", allies.has(a.id) and (cw.active_battle_context.get("enemy_ids", []) as Array).has(f.id))
		cw.apply_battle_result(_fake_victory(setup), false)
		_check("Enemy lord defeated after joined battle", f.respawn_timer_hours > 0.0 and cw.get_overworld_battle(ob.id) == null)
		_check("Joined-battle merit for the liege", cw.diplomacy.total_merit > 0)
	# Neutral vs neutral needs a choice
	var cw2: CampaignWorld = _new_world(7009)
	cw2.diplomacy.declare_war("greystone", "valgard", 1, "test")
	var g: CampaignParty = _first_lord(cw2, "greystone")
	var vl: CampaignParty = _first_lord(cw2, "valgard")
	var ob2: OverworldBattle = cw2.start_overworld_battle(g, vl)
	_check("Neutral war battle asks the player to pick a side", bool(cw2.get_join_side_info(ob2).get("needs_choice", false)))


func _test_side_quests() -> void:
	var cw: CampaignWorld = _new_world(7010)
	# Find a delivery offer
	var q_sid: String = ""
	for sid in cw.quests.offers.keys():
		var t: String = String((cw.quests.offers[sid] as Dictionary).get("type", ""))
		if t == "deliver_goods" or t == "village_supplies":
			q_sid = String(sid)
			break
	_check("A delivery quest is on offer", not q_sid.is_empty())
	if not q_sid.is_empty():
		var acc: Dictionary = cw.quests.accept(cw, q_sid, cw.get_current_day())
		var q: Dictionary = acc.get("quest", {}) as Dictionary
		_check("Accept delivery quest", bool(acc.get("ok", false)) and cw.quests.active.size() == 1)
		var early: Dictionary = cw.quests.turn_in(cw, String(q["id"]), q_sid, cw.get_current_day())
		_check("Cannot turn in without the goods", not bool(early.get("ok", true)))
		cw.player.add_item(String(q["item_id"]), int(q["qty"]))
		var g0: int = cw.player.gold
		var done: Dictionary = cw.quests.turn_in(cw, String(q["id"]), q_sid, cw.get_current_day())
		_check("Delivery quest pays out", bool(done.get("ok", false)) and cw.player.gold == g0 + int(q["reward_gold"]) and cw.quests.active.is_empty())
	# Bandit lair
	var lair_s: CampaignSettlement = null
	for s in cw.settlements:
		if s.kind == "village":
			lair_s = s
			break
	cw.quests.offers[lair_s.id] = cw.quests._build_quest(cw, "bandit_lair", lair_s, cw.get_current_day())
	var acc2: Dictionary = cw.quests.accept(cw, lair_s.id, cw.get_current_day())
	var lq: Dictionary = acc2.get("quest", {}) as Dictionary
	var lair: CampaignParty = cw.get_bandit(String(lq.get("party_id", "")))
	_check("Bandit-lair quest spawns a marked party", lair != null and lair.template_id.begins_with("quest_"))
	var g1: int = cw.player.gold
	cw._defeat_party_after_player_battle(lair)
	_check("Defeating the lair completes the quest", cw.quests.active.is_empty() and cw.player.gold > g1)
	# Timeout
	var any_sid: String = String(cw.quests.offers.keys()[0]) if not cw.quests.offers.is_empty() else ""
	if not any_sid.is_empty():
		cw.quests.accept(cw, any_sid, cw.get_current_day())
		var rel_f: String = String((cw.quests.active[0] as Dictionary).get("giver_faction_id", ""))
		var rel0: int = cw.get_faction_relation(rel_f)
		cw.quests.daily_tick(cw, cw.get_current_day() + 40)
		_check("Expired quest fails with a relation penalty", cw.quests.active.is_empty() and cw.get_faction_relation(rel_f) < rel0)
	# Liege-only war quests
	var gate_ok: bool = true
	for sid2 in cw.quests.offers.keys():
		var t2: String = String((cw.quests.offers[sid2] as Dictionary).get("type", ""))
		if t2.begins_with("war_"):
			gate_ok = false
	_check("War quests are not offered to a free company", gate_ok)


func _test_stale_quests() -> void:
	var cw: CampaignWorld = _new_world(7014)
	var quests: CampaignQuests = cw.quests
	var giver: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	var day: int = cw.get_current_day()
	var delivery: Dictionary = quests._build_quest(cw, "deliver_goods", giver, day)
	quests.offers[giver.id] = delivery
	var accepted: Dictionary = quests.accept(cw, giver.id, day)
	_check("Delivery is accepted before conquest", bool(accepted["ok"]))
	cw.player.add_item(String(delivery["item_id"]), int(delivery["qty"]))
	quests.offers[giver.id] = delivery.duplicate(true)
	var captured: Dictionary = cw.transfer_settlement(giver.id, "frostmarch")
	_check("Conquest immediately removes stale quest and offer", bool(captured["ok"])
		and quests.get_active(String(delivery["id"])).is_empty() and not quests.offers.has(giver.id))
	_check("Conquered town cannot accept the former owner's delivery", not bool(quests.check_turn_in(cw, delivery, giver.id)["ok"])
		and cw.player.get_item_count(String(delivery["item_id"])) >= int(delivery["qty"]))

	cw.diplomacy.set_status("vassal", "aurelia", day)
	cw.diplomacy.declare_war("aurelia", "greystone", day, "测试委托")
	var fort: CampaignSettlement = cw.get_settlement("aurelia_keep_1")
	var other: CampaignSettlement = cw.get_settlement("aurelia_keep_2")
	quests.offers[fort.id] = quests._build_quest(cw, "war_raid", fort, day)
	quests.offers[fort.id]["enemy_faction_id"] = "greystone"
	var order: Dictionary = quests.accept(cw, fort.id, day)
	quests.offers[other.id] = quests._build_quest(cw, "war_hunt_lord", other, day)
	quests.offers[other.id]["enemy_faction_id"] = "greystone"
	var terms: Dictionary = cw.diplomacy.make_peace("aurelia", "greystone", day)
	cw.announce_peace("aurelia", "greystone", terms)
	_check("Peace cancels accepted raid missions and offered hunt missions", bool(order["ok"]) and quests.active.is_empty()
		and not quests.offers.has(other.id) and String(quests.history.back()["result"]) == "lapsed")


func _test_main_story() -> void:
	var cw: CampaignWorld = _new_world(7011)
	cw.player.renown = 60
	cw.quests.check_main_progress(cw, cw.get_current_day())
	_check("Main story: renown stage completes", cw.quests.main_stage == 1)
	cw.notify_settlement_entered("caelis_capital")
	_check("Main story: chancellor summons", cw.quests.main_stage == 2)
	cw.notify_settlement_entered("whitegull_port")
	_check("Main story: whitegull lead -> courier stage", cw.quests.main_stage == 3)
	var courier: CampaignParty = cw.get_bandit("story_blackfeather")
	_check("Black-feather courier spawned with its boss", courier != null and not courier.heroes.is_empty())
	_beef_up_player(cw)
	courier.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.0, 0.0))
	var setup: BattleSetup = cw.prepare_encounter_battle(courier.id, cw.get_initial_battle_groups_for_player())
	if setup != null:
		cw.apply_battle_result(_fake_victory(setup), false)
	_check("Defeating the courier yields the letter", cw.quests.main_stage == 4 and bool(cw.quests.main_flags.get("letter", false)))
	var fcap: CampaignSettlement = cw.get_kingdom_capital("greystone")
	var g0: int = cw.player.gold
	var pr: Dictionary = cw.quests.present_letter(cw, fcap, cw.get_current_day())
	_check("Present the letter at a capital", bool(pr.get("ok", false)) and cw.quests.main_stage == 5 and cw.player.gold >= g0 + 1200)
	_check("Not presentable twice", not cw.quests.can_present_letter_at(cw, fcap))


func _test_save_round_trip() -> void:
	var cw: CampaignWorld = _new_world(7012)
	cw.diplomacy.declare_war("aurelia", "frostmarch", 1, "test")
	cw.player.renown = 200
	cw.faction_relations["aurelia"] = 45
	cw.swear_vassal_oath("aurelia")
	var f: CampaignParty = _first_lord(cw, "frostmarch")
	cw.diplomacy.data["captivity"]["base_capture_chance"] = 1.0
	cw._defeat_party_after_player_battle(f)
	var v: CampaignSettlement = _first_village(cw, "frostmarch")
	v.raided_until_hour = cw.campaign_hours + 50.0
	var any_sid: String = String(cw.quests.offers.keys()[0])
	cw.quests.accept(cw, any_sid, cw.get_current_day())
	cw.quests.main_stage = 2
	var d: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var cw2: CampaignWorld = CampaignWorld.new()
	var ok: bool = cw2.load_from_dict(d, _reg)
	_check("Save round-trip loads", ok)
	_check("Wars survive save/load", cw2.diplomacy.is_at_war("aurelia", "frostmarch"))
	_check("Vassal standing survives save/load", cw2.diplomacy.player_status == "vassal" and cw2.diplomacy.player_liege == "aurelia" and cw2.diplomacy.fief_ids == cw.diplomacy.fief_ids)
	_check("Captive lord survives save/load", cw2.diplomacy.is_lord_captive(f.id) and cw2.get_lord(f.id).respawn_timer_hours > 0.0)
	_check("Raid state survives save/load", cw2.is_settlement_raided(cw2.get_settlement(v.id)))
	_check("Quests survive save/load", cw2.quests.active.size() == 1 and cw2.quests.main_stage == 2)
	_check("Borders recomputed after load", not cw2.diplomacy.borders.is_empty())
	_check("Welcome tip pending on a brand-new campaign", not _new_world(7014).welcome_shown)
	cw.welcome_shown = true
	var d3: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var cw3: CampaignWorld = CampaignWorld.new()
	cw3.load_from_dict(d3, _reg)
	_check("Welcome tip stays dismissed after save/load", cw3.welcome_shown)
	d3.erase("welcome_shown")
	var cw4: CampaignWorld = CampaignWorld.new()
	cw4.load_from_dict(d3, _reg)
	_check("Pre-v0.12 saves do not replay the welcome tip", cw4.welcome_shown)


func _test_tutorial_has_no_wars() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_tutorial_campaign(_reg)
	_set_day(cw, 9)
	cw._process_kingdom_daily()
	_check("Tutorial campaign stays at peace", cw.diplomacy.wars.is_empty())
	_check("Tutorial: lords never hostile", not cw.is_party_hostile_to_player(_first_lord(cw, "frostmarch")))


func _test_real_auto_resolve_vs_lord() -> void:
	## Full CampaignAutoResolver pipeline against a hostile lord (no faked BattleResult).
	var cw: CampaignWorld = _new_world(7013)
	cw.diplomacy.declare_war("aurelia", "frostmarch", 1, "test")
	cw.player.renown = 200
	cw.faction_relations["aurelia"] = 45
	cw.swear_vassal_oath("aurelia")
	cw.player.add_troops("aurelia_levy", 60)
	var f: CampaignParty = _first_lord(cw, "frostmarch")
	f.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.0, 0.0))
	cw.order_intercept_party(f.id)
	var deb: Dictionary = cw.resolve_auto_battle(f.id, cw.get_initial_battle_groups_for_player())
	_check("Auto-resolve vs a lord produces a debrief", not deb.is_empty())
	var won: bool = bool(deb.get("victory", false))
	_check("Lord battle outcome is consistent (won -> lord down; lost -> lord stays)",
		(won and f.respawn_timer_hours > 0.0) or (not won and f.respawn_timer_hours <= 0.0),
		"won=%s respawn=%.1f" % [str(won), f.respawn_timer_hours])
	_check("Encounter state cleared after battle", cw.pending_encounter_bandit_id.is_empty() and cw.intercept_target_id.is_empty())
	var lh: CampaignHero = f.get_primary_lord_hero()
	_check("Lord hero is never deleted by battle results", lh != null and lh.is_lord)
