class_name PlaytestBot
extends RefCounted
## Headless "playtest bot": plays the early campaign core loop like a reasonable human through ONLY the
## public CampaignWorld entry points the campaign UI uses (map orders, settlement menus, the encounter
## panel's 「坐镇指挥 · 自动结算」 auto-resolve, quests, rest, contracts/fealty), and records pacing metrics.
## Decisions run on game-time ticks; each adopted plan is logged with the reason it was chosen.
## Never saves: it does not call any save/prefs path (the runner also sets GameSession.showcase_mode).

const ROLE_SLOTS: Array[String] = ["quartermaster", "surgeon", "scout", "engineer"]
const THREAT_CHECK_HOURS: float = 0.5
const MAX_PROMPTS_PER_HOUR: int = 40
const TACTICAL_DT: float = 0.05
const TACTICAL_MAX_SIM_SECONDS: float = 900.0

var world: CampaignWorld
var persona: PlaytestPersona
var metrics: PlaytestMetrics = PlaytestMetrics.new()
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## "auto" = the encounter panel's auto-resolve button; "tactical" = real BattleWorld with the player's
## side under AI takeover (where the NPC tactical AI difficulty setting applies).
var battle_mode: String = "auto"
var tactical_player_tier: int = 3
var verbose: bool = false

var plan: Dictionary = {}
var _last_decision_hour: float = -999.0
var _blacklist: Dictionary = {} # party/settlement/battle id -> until campaign hour
var _talked_lords: Dictionary = {}
var _last_log_ref: Variant = null
var _last_hist_ref: Variant = null
var _stuck_pos: Vector2 = Vector2.ZERO
var _stuck_hour: float = 0.0
var _last_threat_check: float = -999.0
var _prompt_hour: int = -1
var _prompt_count: int = 0
var _cur_day: int = 1
var _anchor: Vector2 = Vector2.ZERO
var _end_hours: float = 0.0
var _step_dt: float = 0.1
var _purpose_block: Dictionary = {} # "settlement_id|purpose" -> until campaign hour (visited, don't loop back)
var _same_hour_mark: float = -1.0
var _same_hour_decisions: int = 0
var _quest_types: Dictionary = {} # quest title -> type (history entries only keep the title)
var _danger_key: String = ""
var _danger_cache: Array[CampaignParty] = []


func setup(p_world: CampaignWorld, p_persona: PlaytestPersona, seed_val: int) -> void:
	world = p_world
	persona = p_persona
	rng.seed = seed_val * 7919 + persona.id.hash()
	_step_dt = clampf(persona.f("step_real_dt", 0.1), 0.01, 0.1)
	world.time_speed = clampf(persona.f("time_speed", 2.5), 1.0, 2.5)
	metrics.start_gold = world.player.gold
	_anchor = world.player.pos
	_cur_day = world.get_current_day()
	_stuck_pos = world.player.pos
	_stuck_hour = world.campaign_hours
	if not world.event_log.is_empty():
		_last_log_ref = world.event_log.back()
	_sync_world_log()
	_check_state_milestones()


# =========================================================================
# Main loop
# =========================================================================

func run(days: int) -> Dictionary:
	_end_hours = float(maxi(1, days)) * 24.0
	var guard: int = 0
	var max_iter: int = int(_end_hours / maxf(0.01, _step_dt * 1.65 * world.time_speed)) * 6 + 5000
	while world.campaign_hours < _end_hours:
		guard += 1
		if guard > max_iter:
			_anomaly("loop_guard", "main loop exceeded %d iterations without reaching the end hour" % max_iter)
			break
		if _handle_prompts():
			continue
		if world.campaign_hours - _last_threat_check >= THREAT_CHECK_HOURS:
			_last_threat_check = world.campaign_hours
			if _threat_needs_reaction():
				_last_decision_hour = -999.0
		if _needs_decision():
			_decide()
			if _has_pending():
				continue
		if not world.is_time_flowing():
			_fallback_wait("no order left time flowing")
			if not world.is_time_flowing():
				_anomaly("time_frozen", "time does not flow even after camping; aborting run")
				break
		_step_time()
	_close_days(true)
	return {"days": days, "end_day": world.get_current_day(), "end_hours": world.campaign_hours}


func _has_pending() -> bool:
	return not world.pending_encounter_bandit_id.is_empty() or not world.pending_join_battle_id.is_empty() \
		or not world.pending_settlement_id.is_empty() or not world.lord_relations.pending_lord_id.is_empty()


func _step_time() -> void:
	var pre: Dictionary = _ledger_snapshot()
	var cat: String = _time_category()
	var h0: float = world.campaign_hours
	var troops0: int = world.player.get_total_troops()
	world.step(_step_dt)
	var dh: float = world.campaign_hours - h0
	metrics.add_time(cat, dh)
	_attribute_step_gold(pre)
	var troops1: int = world.player.get_total_troops()
	if troops1 < troops0:
		var lost: int = troops0 - troops1
		metrics.bump("desertions", lost)
		metrics.milestone("first_desertion", _day(), world.campaign_hours, "%d left (morale %.0f, arrears %d)" % [lost, world.player.morale, world.player.wage_arrears])
	_sync_world_log()
	_sync_quest_history()
	_check_state_milestones()
	_stuck_check()
	_close_days(false)


func _time_category() -> String:
	if not world.resting_settlement_id.is_empty():
		# Hiding at an inn with nobody to heal is evasion, not recovery.
		if bool(plan.get("shelter", false)) and world.player.get_wounded_troops() == 0 and not world.player.has_any_wounded_hero():
			return "evading"
		return "resting"
	if world.waiting_in_camp:
		return String(plan.get("cat", "idle")) if String(plan.get("kind", "")) == "camp" else "idle"
	if world.player.is_moving:
		return String(plan.get("cat", "travel"))
	return "idle"


func _close_days(final: bool) -> void:
	var now_day: int = world.get_current_day()
	while _cur_day < now_day:
		metrics.close_day(_state_row(_cur_day))
		_cur_day += 1
	if final and world.campaign_hours < _end_hours - 0.001:
		var partial: Dictionary = _state_row(_cur_day)
		partial["partial_day"] = 1
		metrics.close_day(partial)


# =========================================================================
# Gold attribution for time passing (payroll, arrears, inn, contract pay, fiefs)
# =========================================================================

func _ledger_snapshot() -> Dictionary:
	var standing: Dictionary = world.get_standing_weekly_income()
	return {
		"gold": world.player.gold,
		"arrears": world.player.wage_arrears,
		"payroll_day": world.last_payroll_day,
		"merit_gold": int(standing.get("merit_gold", 0)),
		"fief": int(standing.get("fief", 0)),
		"resting": world.resting_settlement_id,
		"rest_accum": world._rest_hours_accum,
		"rest_cost": world.get_effective_town_rest_cost() if not world.resting_settlement_id.is_empty() else 0,
		"free_charity": world.is_free_charity_rest_eligible(),
	}


func _attribute_step_gold(pre: Dictionary) -> void:
	var delta: int = world.player.gold - int(pre["gold"])
	var contract: int = 0
	var fief: int = 0
	var wages_due: int = int(pre["arrears"])
	if world.last_payroll_day != int(pre["payroll_day"]):
		if world.diplomacy.player_status == "mercenary":
			var mc: Dictionary = world.diplomacy.rank_cfg("mercenary")
			contract = int(mc.get("weekly_base_pay", 60)) + int(mc.get("weekly_pay_per_soldier", 6)) * world.player.get_total_troops()
		if world.diplomacy.player_status != "free":
			contract += int(pre["merit_gold"])
			fief = int(pre["fief"])
		wages_due += world.player.get_weekly_wage(world.registry, world.rules, world.get_player_modifiers()) + world.garrison.player_weekly_wage(world)
	var wages_paid: int = maxi(0, wages_due - world.player.wage_arrears)
	var rest_paid: int = 0
	if not String(pre["resting"]).is_empty() and world._rest_hours_accum < float(pre["rest_accum"]) - 0.0001:
		if not bool(pre["free_charity"]) and int(pre["gold"]) >= int(pre["rest_cost"]):
			rest_paid = int(pre["rest_cost"])
	metrics.add_income("contract", contract)
	metrics.add_income("fiefs", fief)
	metrics.add_expense("wages", wages_paid)
	metrics.add_expense("rest", rest_paid)
	var residual: int = delta - (contract + fief - wages_paid - rest_paid)
	metrics.book(residual, "other", "other")
	if world.player.wage_arrears > int(pre["arrears"]):
		metrics.bump("payroll_shortfalls")
		metrics.milestone("first_payroll_shortfall", _day(), world.campaign_hours, "arrears %d, gold %d" % [world.player.wage_arrears, world.player.gold])


# =========================================================================
# Pending prompts (exactly what the campaign view pops up)
# =========================================================================

func _handle_prompts() -> bool:
	if not _has_pending():
		return false
	var hr: int = int(floor(world.campaign_hours))
	if hr != _prompt_hour:
		_prompt_hour = hr
		_prompt_count = 0
	_prompt_count += 1
	if _prompt_count > MAX_PROMPTS_PER_HOUR:
		_anomaly("prompt_loop", "more than %d prompts within one game hour (encounter=%s join=%s settlement=%s lord=%s); clearing" % [
			MAX_PROMPTS_PER_HOUR, world.pending_encounter_bandit_id, world.pending_join_battle_id,
			world.pending_settlement_id, world.lord_relations.pending_lord_id])
		world.pending_encounter_bandit_id = ""
		world.retreat_failed_bandit_id = ""
		world.pending_join_battle_id = ""
		world.pending_settlement_id = ""
		world.lord_relations.pending_lord_id = ""
		world.player.encounter_cooldown = maxf(world.player.encounter_cooldown, 3.0)
		_clear_plan()
		return true
	# Same priority order as CampaignView._check_pending_campaign_triggers().
	if not world.pending_join_battle_id.is_empty():
		_handle_join_prompt()
	elif not world.pending_encounter_bandit_id.is_empty():
		_handle_encounter_prompt()
	elif not world.lord_relations.pending_lord_id.is_empty():
		_handle_lord_prompt()
	elif not world.pending_settlement_id.is_empty():
		_handle_settlement_prompt()
	_sync_world_log()
	_sync_quest_history()
	_check_state_milestones()
	return true


func _handle_encounter_prompt() -> void:
	var bid: String = world.pending_encounter_bandit_id
	var b: CampaignParty = world.get_ai_party(bid)
	if b == null:
		world.pending_encounter_bandit_id = ""
		return
	var odds: Dictionary = _encounter_odds(b)
	var ratio: float = float(odds["ratio"])
	var ambushed: bool = world.encounter_initiator == "ai"
	var caught: bool = world.retreat_failed_bandit_id == bid
	var helpless: bool = not world.player.has_combat_capable_forces()
	var need: float = persona.f("defend_ratio", 1.0)
	var why: String = ""
	if not ambushed:
		need = minf(persona.f("defend_ratio", 1.0), _attack_ratio_for(b) * 0.8)
	if caught:
		need = persona.f("caught_fight_ratio", 0.6)
	var fight: bool = ratio >= need and not helpless
	why = "%s %s (%d men): odds %.2f (ours %.0f vs %.0f), need %.2f%s" % [
		"ambushed by" if ambushed else "engaging", b.name_zh, b.get_total_troops() + b.get_living_heroes().size(),
		ratio, float(odds["ours"]), float(odds["theirs"]), need, " [already caught]" if caught else ""]
	if ambushed and not caught:
		metrics.bump("ambushed")
	if not ambushed and not caught:
		metrics.bump("hunts_caught")
	if fight:
		_log("battle_decision", "fight: " + why)
		_fight_encounter(bid, b, odds, ambushed)
		return
	var g0: int = world.player.gold
	if caught and not helpless:
		var rg: Dictionary = world.retreat_with_rearguard(bid)
		metrics.book(world.player.gold - g0, "other", "other")
		metrics.bump("rearguards")
		_log("battle_decision", "rearguard (lost %d): %s" % [int(rg.get("lost", 0)), why])
		_clear_plan()
		return
	var res: Dictionary = world.attempt_retreat_from_encounter(bid)
	metrics.book(world.player.gold - g0, "other", "other")
	if bool(res.get("ok", false)):
		metrics.bump("escapes")
		_log("battle_decision", "retreat ok (toll %d): %s" % [int(res.get("cost_gold", 0)), why])
		_blacklist_id(bid, 6.0)
		_clear_plan()
	else:
		_log("battle_decision", "retreat FAILED, caught: %s" % why)


func _fight_encounter(bid: String, b: CampaignParty, odds: Dictionary, ambushed: bool) -> void:
	var groups: Array[Dictionary] = world.get_initial_battle_groups_for_player()
	var h_init: Dictionary = world.get_initial_battle_heroes_for_player()
	var hero_ids: Array[String] = (h_init["hero_ids"] as Array[String]).duplicate()
	var cmd_id: String = String(h_init.get("commander_id", ""))
	var use_explicit: bool = not hero_ids.is_empty() or not cmd_id.is_empty() or not groups.is_empty()
	var pre: Dictionary = _battle_pre(b)
	var debrief: Dictionary = {}
	if battle_mode == "tactical":
		var setup: BattleSetup = world.prepare_encounter_battle(bid, groups, hero_ids, cmd_id, use_explicit)
		debrief = _resolve_tactical(setup)
	else:
		debrief = world.resolve_auto_battle(bid, groups, hero_ids, cmd_id, use_explicit)
	if debrief.is_empty():
		# Mirrors CampaignView._on_encounter_auto_resolve's failure branch, then backs off like a player would.
		_anomaly("battle_not_resolved", "resolve returned no debrief vs %s (ready troops %d, ready heroes %d)" % [
			b.name_zh, world.player.get_ready_troops(), world.player.get_ready_heroes().size()])
		if world.get_ai_party(bid) == null:
			world.pending_encounter_bandit_id = ""
		else:
			var g0: int = world.player.gold
			world.attempt_retreat_from_encounter(bid)
			if world.pending_encounter_bandit_id == bid:
				world.retreat_with_rearguard(bid)
			metrics.book(world.player.gold - g0, "other", "other")
		_clear_plan()
		return
	_record_battle(debrief, pre, b.kind, false, ambushed, float(odds["ratio"]))
	if not bool(debrief.get("still_engaged", false)):
		_clear_plan()


func _handle_join_prompt() -> void:
	var obid: String = world.pending_join_battle_id
	var ob: OverworldBattle = world.get_overworld_battle(obid)
	if ob == null:
		world.pending_join_battle_id = ""
		return
	world.join_side_override = ""
	var info: Dictionary = world.get_join_side_info(ob)
	var side: String = String(info.get("side", ""))
	if bool(info.get("needs_choice", false)):
		side = _pick_join_side(ob)
		world.join_side_override = side
	var odds: Dictionary = _join_odds(ob, side)
	var ok: bool = persona.b("join_battles", true) and bool(info.get("can_join", false)) and not side.is_empty() \
		and float(odds["ratio"]) >= persona.f("join_ratio", 1.2) and world.player.has_combat_capable_forces()
	var why: String = "%s: side %s, odds %.2f (ours+allies %.0f vs %.0f)%s" % [
		ob.label_zh, side, float(odds["ratio"]), float(odds["ours"]), float(odds["theirs"]),
		"" if bool(info.get("can_join", false)) else " - " + String(info.get("reason", ""))]
	if not ok:
		world.decline_join_overworld_battle(obid)
		_blacklist_id(obid, 12.0)
		_log("battle_decision", "decline join: " + why)
		_clear_plan()
		return
	_log("battle_decision", "join: " + why)
	var groups: Array[Dictionary] = world.get_initial_battle_groups_for_player()
	var h_init: Dictionary = world.get_initial_battle_heroes_for_player()
	var hero_ids: Array[String] = (h_init["hero_ids"] as Array[String]).duplicate()
	var cmd_id: String = String(h_init.get("commander_id", ""))
	var use_explicit: bool = not hero_ids.is_empty() or not cmd_id.is_empty() or not groups.is_empty()
	var pre: Dictionary = _battle_pre(null)
	var debrief: Dictionary = {}
	if battle_mode == "tactical":
		debrief = _resolve_tactical(world.prepare_join_battle(obid, groups, hero_ids, cmd_id, use_explicit))
	else:
		debrief = world.resolve_auto_join_battle(obid, groups, hero_ids, cmd_id, use_explicit)
	if debrief.is_empty():
		_anomaly("join_not_resolved", "join auto-resolve returned no debrief for %s" % ob.label_zh)
		if world.get_overworld_battle(obid) == null or world.pending_join_battle_id == obid:
			world.pending_join_battle_id = ""
		_blacklist_id(obid, 12.0)
		_clear_plan()
		return
	metrics.bump("joined_battles")
	_record_battle(debrief, pre, "join", true, false, float(odds["ratio"]))
	_clear_plan()


func _pick_join_side(ob: OverworldBattle) -> String:
	## Neutral-vs-neutral fight: help our liege / home culture, else whoever has a caravan or lord, else stay out.
	var home: String = world.diplomacy.player_liege if not world.diplomacy.player_liege.is_empty() else world.player.faction_id
	for pid: String in ob.side_a_ids:
		var p: CampaignParty = world.get_ai_party(pid)
		if p != null and p.faction_id == home:
			return "a"
	for pid2: String in ob.side_b_ids:
		var p2: CampaignParty = world.get_ai_party(pid2)
		if p2 != null and p2.faction_id == home:
			return "b"
	return ""


func _handle_lord_prompt() -> void:
	var lid: String = world.lord_relations.pending_lord_id
	world.lord_relations.pending_lord_id = ""
	var lord: CampaignParty = world.get_lord(lid)
	if lord == null or not lord.is_active_on_map():
		return
	_talked_lords[lid] = true
	metrics.bump("lords_talked")
	var hero: CampaignHero = lord.get_primary_lord_hero()
	var lname: String = hero.name_zh if hero != null else lord.name_zh
	metrics.milestone("first_lord_talk", _day(), world.campaign_hours, lname)
	var r: Dictionary = world.lord_relations.rumor(world, lid)
	var note: String = "rumors %s" % ("ok" if bool(r.get("ok", false)) else String(r.get("reason_zh", "denied")))
	if persona.b("gift_lords", false):
		var g0: int = world.player.gold
		var gr: Dictionary = world.lord_relations.give_gift(world, lid)
		metrics.book(world.player.gold - g0, "other", "gifts")
		note += ", gift %s" % ("ok" if bool(gr.get("ok", false)) else "refused")
	_log("action", "talked to lord %s (%s): %s" % [lname, lord.faction_id, note])
	_clear_plan()


func _handle_settlement_prompt() -> void:
	var sid: String = world.pending_settlement_id
	world.pending_settlement_id = ""
	var s: CampaignSettlement = world.get_settlement(sid)
	if s == null:
		return
	world.notify_settlement_entered(s.id)
	metrics.bump("settlement_visits")
	var purpose: String = String(plan.get("purpose", "")) if String(plan.get("sid", "")) == sid else "passing"
	_blacklist_id("%s|%s" % [sid, purpose], 6.0)
	_visit_settlement(s, purpose)
	if world.resting_settlement_id.is_empty():
		_clear_plan()


# =========================================================================
# Battles
# =========================================================================

func _battle_pre(enemy: CampaignParty) -> Dictionary:
	return {
		"gold": world.player.gold,
		"quests_done": world.quests.completed_count,
		"troops": world.player.get_total_troops(),
		"enemy_n": (enemy.get_total_troops() + enemy.get_living_heroes().size()) if enemy != null else 0,
		"our_n": world.player.get_ready_troops() + world.player.get_ready_heroes().size(),
	}


func _record_battle(debrief: Dictionary, pre: Dictionary, enemy_kind: String, joined: bool, ambushed: bool, ratio: float) -> void:
	var d: int = _day()
	var h: float = world.campaign_hours
	var won: bool = bool(debrief.get("victory", false))
	var retreated: bool = bool(debrief.get("retreated", false))
	var draw: bool = bool(debrief.get("draw", false))
	metrics.bump("battles")
	if won:
		metrics.bump("wins")
	elif draw:
		metrics.bump("draws")
	elif retreated:
		metrics.bump("retreats")
	else:
		metrics.bump("losses")
	var killed: int = int(debrief.get("player_killed", 0))
	var wounded: int = int(debrief.get("player_wounded", 0))
	var captured: int = int(debrief.get("player_captured", 0))
	var deserted: int = int(debrief.get("player_deserted", 0))
	metrics.bump("killed", killed)
	metrics.bump("wounded_in_battle", wounded)
	metrics.bump("captured_by_enemy", captured)
	metrics.bump("fled_in_battle", deserted)
	metrics.bump("prisoners_taken", int(debrief.get("prisoners_captured", 0)))
	# Gold: victory/aid loot is battle loot; anything else positive came from a quest/bounty finishing in the fight.
	var delta: int = world.player.gold - int(pre["gold"])
	var loot: int = maxi(0, int(debrief.get("gold_loot", 0)))
	var loot_booked: int = mini(loot, maxi(0, delta)) if delta > 0 else 0
	metrics.add_income("battle_loot", loot_booked)
	metrics.loot_by_kind[enemy_kind] = int(metrics.loot_by_kind.get(enemy_kind, 0)) + loot_booked
	metrics.battles_by_kind[enemy_kind] = int(metrics.battles_by_kind.get(enemy_kind, 0)) + 1
	var rest: int = delta - loot_booked
	if rest > 0 and world.quests.completed_count > int(pre["quests_done"]):
		metrics.add_income("quests", rest)
	else:
		metrics.book(rest, "other", "other")
	metrics.milestone("first_battle", d, h, "vs %s" % String(debrief.get("enemy_name_zh", "")))
	if won:
		metrics.milestone("first_win", d, h, String(debrief.get("enemy_name_zh", "")))
	elif retreated:
		metrics.milestone("first_retreat", d, h, String(debrief.get("enemy_name_zh", "")))
	elif not draw:
		metrics.milestone("first_loss", d, h, String(debrief.get("enemy_name_zh", "")))
	for hr_var: Variant in (debrief.get("hero_reports", []) as Array):
		var hr: Dictionary = hr_var as Dictionary
		if bool(hr.get("is_player", false)) and String(hr.get("outcome", "survived")) != "survived":
			metrics.bump("hero_knockouts")
			metrics.milestone("first_hero_knockout", d, h, "%s (%.1f days)" % [String(hr.get("outcome", "")), float(hr.get("wounded_days", 0.0))])
	if bool(debrief.get("regrouped", false)):
		metrics.bump("routed")
		metrics.milestone("first_rout", d, h, "regrouped at %s" % String(debrief.get("regroup_town_zh", "")))
	var result: String = "WIN" if won else ("DRAW" if draw else ("RETREAT" if retreated else "LOSS"))
	metrics.event(d, h, "battle", "%s %s%s vs %s (%s, %d men; us %d) odds %.2f: killed %d wounded %d captured %d fled %d, prisoners +%d, gold %+d (loot %d), renown +%d" % [
		result, "joined " if joined else "", "ambush" if ambushed else "", String(debrief.get("enemy_name_zh", "")),
		enemy_kind, int(pre["enemy_n"]), int(pre["our_n"]), ratio, killed, wounded, captured, deserted,
		int(debrief.get("prisoners_captured", 0)), delta, loot, int(debrief.get("renown_gain", 0))], {
		"result": result, "enemy_kind": enemy_kind, "joined": joined, "ambushed": ambushed, "odds": snappedf(ratio, 0.01),
		"killed": killed, "wounded": wounded, "captured": captured, "gold_delta": delta, "renown": int(debrief.get("renown_gain", 0)),
	})
	_manage_party()


func _resolve_tactical(setup: BattleSetup) -> Dictionary:
	## "亲自指挥" + AI takeover: the real tactical sim with our side AI-commanded at the commander's unlocked
	## takeover tier (or tactical_player_tier when takeover is still locked), enemy at the difficulty-resolved tier.
	if setup == null:
		return {}
	var params: BattleSceneParams = setup.scene_params
	if params != null:
		params.team0_ai_tier = params.team0_ai_takeover_tier if params.team0_ai_takeover_tier > 0 else clampi(tactical_player_tier, 1, 5)
	var bw: BattleWorld = BattleWorld.new()
	if not bw.initialize(setup, world.registry, true):
		_anomaly("tactical_init_failed", "BattleWorld.initialize failed")
		return {}
	var t: float = 0.0
	while t < TACTICAL_MAX_SIM_SECONDS and not bw.battle_over:
		bw.step(TACTICAL_DT)
		bw.clear_visual_events()
		t += TACTICAL_DT
	if not bw.battle_over:
		_anomaly("tactical_timeout", "tactical battle not over after %.0f sim seconds" % TACTICAL_MAX_SIM_SECONDS)
	return world.apply_battle_result(bw.build_result(), false)


# =========================================================================
# Decisions
# =========================================================================

func _needs_decision() -> bool:
	if plan.is_empty():
		return true
	if world.campaign_hours - _last_decision_hour >= persona.f("decision_interval_hours", 2.0):
		return true
	match String(plan.get("kind", "")):
		"camp":
			return world.campaign_hours >= float(plan.get("until", 0.0)) or not world.waiting_in_camp
		"rest_town":
			return world.resting_settlement_id.is_empty()
		_:
			return not world.player.is_moving
	return false


func _decide() -> void:
	_last_decision_hour = world.campaign_hours
	metrics.bump("decisions")
	if absf(world.campaign_hours - _same_hour_mark) < 0.0001:
		_same_hour_decisions += 1
	else:
		_same_hour_mark = world.campaign_hours
		_same_hour_decisions = 1
	if _same_hour_decisions > 10:
		_anomaly("decision_loop", "%d decisions without game time passing (last plan %s: %s)" % [
			_same_hour_decisions, String(plan.get("kind", "")), String(plan.get("reason", ""))])
		_same_hour_decisions = 0
		_fallback_wait("decision loop guard")
		return
	_manage_party()
	var urgent: Dictionary = _urgent_plan()
	if not urgent.is_empty():
		_adopt(urgent)
		return
	if _keep_current_plan():
		return
	_adopt(_choose_plan())


func _keep_current_plan() -> bool:
	if plan.is_empty():
		return false
	match String(plan.get("kind", "")):
		"rest_town":
			return _keep_resting()
		"talk":
			if world.player.is_moving and world.campaign_hours - float(plan.get("start", 0.0)) > 6.0:
				_log("give_up", "lord kept moving; stop following")
				_blacklist_id(String(plan.get("lid", "")), 48.0)
				world.stop_player()
				return false
			return world.player.is_moving
		"goto", "evade":
			if not world.player.is_moving:
				return false
			var s: CampaignSettlement = world.get_settlement(String(plan.get("sid", "")))
			if s == null or world.is_faction_hostile_to_player(s.faction_id):
				return false
			var purpose: String = String(plan.get("purpose", ""))
			if purpose != "evade" and purpose != "rest" and purpose != "shelter" and purpose != "food" and _threatened_pos(s.pos):
				_log("give_up", "%s: way to %s is now blocked by %s" % [purpose, s.name_zh, _danger_parties()[0].name_zh])
				return false
			return true
		"hunt":
			return _hunt_still_valid()
		"join":
			return world.player.is_moving and world.get_overworld_battle(String(plan.get("obid", ""))) != null
		"camp":
			# Healing camps are commitments; idle camps are re-evaluated so new targets get noticed.
			return String(plan.get("cat", "")) == "resting" and world.waiting_in_camp and world.campaign_hours < float(plan.get("until", 0.0)) \
				and world.player.get_wounded_troops() > 0
	return false


func _keep_resting() -> bool:
	## Inn stays: heal everyone, shelter while a party we must avoid prowls nearby, top up very low morale;
	## then leave like a player would (the game itself only ends the stay at full health AND morale >= 88).
	if world.resting_settlement_id.is_empty():
		return false
	var p: CampaignParty = world.player
	if p.get_wounded_troops() > 0 or p.has_any_wounded_hero():
		return true
	var rested: float = world.campaign_hours - float(plan.get("start", world.campaign_hours))
	var dangers: Array[CampaignParty] = _danger_parties()
	if bool(plan.get("shelter", false)) and not dangers.is_empty() and rested < persona.f("shelter_max_hours", 24.0):
		return true
	if p.morale < persona.f("inn_leave_morale", 50.0) and rested < persona.f("inn_morale_max_hours", 72.0):
		return true
	world.stop_resting()
	if bool(plan.get("shelter", false)) and not dangers.is_empty():
		# Sat it out once already: next time move on (another town, or take the risk) instead of camping here for days.
		_blacklist_id("shelter:" + String(plan.get("sid", "")), persona.f("shelter_cooldown_hours", 24.0))
	_log("action", "leave the inn after %.1f h (wounded 0, morale %.0f%s)" % [rested, p.morale,
		(", %s still nearby" % dangers[0].name_zh) if not dangers.is_empty() else ""])
	return false


func _hunt_still_valid() -> bool:
	var pid: String = String(plan.get("pid", ""))
	var p: CampaignParty = world.get_ai_party(pid)
	if p == null or not p.is_active_on_map() or not world.player.is_moving:
		return false
	if p.is_in_overworld_battle():
		return false
	var chased: float = world.campaign_hours - float(plan.get("start", world.campaign_hours))
	var dist: float = world.player.pos.distance_to(p.pos)
	if chased > persona.f("max_chase_hours", 14.0):
		_log("give_up", "gave up chasing %s after %.1f h (distance %.1f)" % [p.name_zh, chased, dist])
		metrics.bump("chases_abandoned")
		_blacklist_id(pid, persona.f("give_up_target_hours", 24.0))
		return false
	# A player sees within a few hours whether the gap is closing; a target as fast as us is not worth the day.
	var chk_h: float = float(plan.get("chk_h", plan.get("start", world.campaign_hours)))
	if world.campaign_hours - chk_h >= persona.f("chase_check_hours", 3.0):
		var chk_d: float = float(plan.get("chk_d", dist + 999.0))
		if dist > chk_d * persona.f("chase_min_closing", 0.85) and dist > 6.0:
			_log("give_up", "not closing in on %s (%.1f -> %.1f in %.1f h)" % [p.name_zh, chk_d, dist, world.campaign_hours - chk_h])
			metrics.bump("chases_abandoned")
			_blacklist_id(pid, persona.f("give_up_target_hours", 24.0) * (0.25 if bool(plan.get("quest", false)) else 1.0))
			return false
		plan["chk_h"] = world.campaign_hours
		plan["chk_d"] = dist
	if dist > persona.f("hunt_radius", 40.0) * 1.6 and not bool(plan.get("quest", false)):
		_log("give_up", "%s escaped beyond pursuit range" % p.name_zh)
		metrics.bump("chases_abandoned")
		_blacklist_id(pid, persona.f("give_up_target_hours", 24.0) * 0.5)
		return false
	var ratio: float = _our_strength() / maxf(1.0, _party_strength(p))
	if ratio < _attack_ratio_for(p) * 0.8:
		_log("give_up", "%s now too strong (odds %.2f)" % [p.name_zh, ratio])
		_blacklist_id(pid, 12.0)
		return false
	return true


func _urgent_plan() -> Dictionary:
	var p: CampaignParty = world.player
	var c: Dictionary = {}
	# Resting at an inn is already the safe/healing choice (bandits cannot reach us); _keep_resting decides when to leave.
	if not world.resting_settlement_id.is_empty():
		return {}
	# 1. Nothing left that can fight: heal in a town (charity inn when broke) or in camp.
	if not p.has_combat_capable_forces():
		var heal_town: CampaignSettlement = _nearest_settlement(["town"])
		if heal_town == null:
			heal_town = _nearest_settlement(["town"], Callable(), false)
		c = _goto_plan(heal_town, "rest", "no combat-capable troops or heroes: heal in town", "travel")
		if c.is_empty():
			c = _camp_plan(12.0, "resting", "no combat-capable forces (inn not available): camp to heal")
		return c
	# 2. A stronger hostile party is hunting us.
	var threat: CampaignParty = _current_threat()
	if threat != null and String(plan.get("kind", "")) != "evade" and String(plan.get("kind", "")) != "rest_town":
		# An inn we may use is the real refuge (resting parties cannot be attacked); a castle only pauses the chase.
		var haven: CampaignSettlement = _shelter_town(threat)
		if haven == null:
			haven = _safe_haven_from(threat)
		# Already at the haven: menus pause time but cannot hide us, so carry on (the encounter panel decides).
		if haven != null and world.player.pos.distance_to(haven.pos) > float(world.rules.get("settlement_interact_radius", 4.2)) * 1.6:
			c = {"kind": "evade", "sid": haven.id, "purpose": "evade", "cat": "evading", "id": "evade:" + haven.id,
				"reason": "evade %s (%d men, odds %.2f) chasing us -> %s" % [threat.name_zh, threat.get_total_troops(),
				_our_strength() / maxf(1.0, _party_strength(threat)), haven.name_zh]}
			return c
	# 3. About to starve.
	var food_days: float = p.get_food_days_remaining(world.rules, world.item_catalog, world.get_player_modifiers())
	if food_days < persona.f("food_min_days", 3.0) and String(plan.get("purpose", "")) != "food":
		var food_town: CampaignSettlement = _nearest_settlement(["town"], func(s: CampaignSettlement) -> bool: return _town_sells_food(s))
		if food_town == null:
			food_town = _nearest_settlement(["town"], func(s: CampaignSettlement) -> bool: return _town_sells_food(s), false)
		c = _goto_plan(food_town, "food",
			"food for %.1f days < %.1f: resupply" % [food_days, persona.f("food_min_days", 3.0)], "travel")
		if not c.is_empty():
			return c
	return {}


func _choose_plan() -> Dictionary:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var total: int = p.get_total_troops()
	var wounded: int = p.get_wounded_troops()
	var c: Dictionary = {}
	# Heal when badly hurt.
	var wounded_ratio: float = float(wounded) / float(maxi(1, total))
	var ph: CampaignHero = p.get_player_hero()
	var hero_hurt: bool = persona.b("hero_rest_if_wounded", true) and ph != null and ph.is_gravely_wounded()
	if (wounded_ratio >= persona.f("rest_wounded_ratio", 0.4) and wounded >= 3) or hero_hurt:
		var why: String = "%d/%d wounded (%.0f%%)%s" % [wounded, total, wounded_ratio * 100.0, ", commander gravely wounded" if hero_hurt else ""]
		if persona.b("rest_in_town", true) and p.gold >= world.get_effective_town_rest_cost() * 2:
			c = _goto_plan(_nearest_settlement(["town"]), "rest", why + ": rest at an inn", "travel")
		if c.is_empty():
			c = _camp_plan(8.0, "resting", why + ": camp to heal")
		return c
	# Bounty ready to cash in.
	if not world.active_bounty.is_empty() and int(world.active_bounty.get("progress", 0)) >= int(world.active_bounty.get("required", 1)):
		var bs: CampaignSettlement = world.get_settlement(String(world.active_bounty.get("issuer_settlement_id", "")))
		if bs != null and not world.is_faction_hostile_to_player(bs.faction_id):
			c = _goto_plan(bs, "bounty", "bounty complete: collect %d gold at %s" % [int(world.active_bounty.get("reward_gold", 0)), bs.name_zh], "travel")
			if not c.is_empty():
				return c
	# Quests ready to hand in.
	for q: Dictionary in world.quests.active:
		var qs: CampaignSettlement = world.get_settlement(String(q.get("target_settlement_id", "")))
		if qs != null and bool(world.quests.check_turn_in(world, q, qs.id).get("ok", false)):
			c = _goto_plan(qs, "quest", "quest \"%s\" ready to hand in at %s" % [String(q.get("title_zh", "")), qs.name_zh], "travel")
			if not c.is_empty():
				return c
	# Contract / fealty.
	c = _court_plan()
	if not c.is_empty():
		return c
	# Sell prisoners when the column is full enough.
	var pris: int = p.get_total_prisoners()
	var pris_cap: int = p.get_prisoner_limit(world.rules, mods)
	if persona.s("prisoner_policy", "ransom") == "ransom" and pris >= mini(persona.i("ransom_min_prisoners", 6), maxi(1, pris_cap - 1)) and not _prisoners_reserved_for_quest():
		c = _goto_plan(_nearest_settlement(["town"]), "ransom", "%d prisoners (cap %d): ransom them" % [pris, pris_cap], "travel")
		if not c.is_empty():
			return c
	# Loot to sell.
	var loot_val: int = _loot_value()
	if loot_val >= persona.i("loot_sell_min_value", 120) and (loot_val >= 400 or p.gold < _gold_reserve()):
		c = _goto_plan(_nearest_settlement(["town"]), "sell", "carrying ~%d gold of loot: sell it" % loot_val, "travel")
		if not c.is_empty():
			return c
	# Recruit up to the persona's target size.
	c = _recruit_plan()
	if not c.is_empty():
		return c
	# Delivery quest shopping.
	c = _quest_shopping_plan()
	if not c.is_empty():
		return c
	# Main story errands.
	c = _story_plan()
	if not c.is_empty():
		return c
	# Fight something.
	if p.get_ready_troops() >= persona.i("min_ready_troops_to_hunt", 8) or not _can_afford_recruits():
		c = _hunt_plan()
		if not c.is_empty():
			return c
	# Say hello to a lord nearby.
	c = _talk_plan()
	if not c.is_empty():
		return c
	# Pick up work at a nearby town if we have no bounty/quests.
	if world.active_bounty.is_empty() and persona.b("take_bounties", true) and world.quests.active.is_empty():
		var tb: CampaignSettlement = _nearest_settlement(["town"], func(s: CampaignSettlement) -> bool: return not s.offered_bounty.is_empty())
		if tb != null and world.player.pos.distance_to(tb.pos) <= persona.f("patrol_radius", 45.0) * 1.2:
			c = _goto_plan(tb, "work", "no target and no contract work: look for a bounty at %s" % tb.name_zh, "travel")
			if not c.is_empty():
				return c
	# A party we must avoid prowls nearby: hole up at an inn, or at least keep away from it, rather than idle in its path.
	c = _shelter_plan()
	if not c.is_empty():
		return c
	# Nothing useful: wander looking for bandits or wait in camp.
	if rng.randf() < persona.f("search_patrol_chance", 0.6) and p.has_combat_capable_forces():
		var pos: Vector2 = _patrol_point()
		return {"kind": "patrol", "pos": pos, "cat": "searching", "reason": "no beatable target in sight: patrol (%.0f,%.0f)" % [pos.x, pos.y], "id": "patrol"}
	return _camp_plan(persona.f("idle_camp_hours", 4.0), "idle", "nothing useful to do: wait in camp")


func _shelter_plan() -> Dictionary:
	var dangers: Array[CampaignParty] = _danger_parties()
	if dangers.is_empty():
		return {}
	var d0: CampaignParty = dangers[0]
	var t: CampaignSettlement = _shelter_town(d0)
	if t != null:
		var c: Dictionary = _goto_plan(t, "shelter", "%s (%d men) prowls %.0f away: shelter at the %s inn until it leaves" % [
			d0.name_zh, d0.get_total_troops(), world.player.pos.distance_to(d0.pos), t.name_zh], "evading")
		if not c.is_empty():
			return c
	var away: Vector2 = world.player.pos - _danger_centroid(dangers)
	if away.length() < 0.01:
		away = Vector2.RIGHT
	var target: Vector2 = world.terrain.clamp_to_passable(world.player.pos + away.normalized() * 28.0)
	if target.distance_to(world.player.pos) < 6.0:
		return {}
	return {"kind": "patrol", "pos": target, "cat": "evading", "id": "keep_away",
		"reason": "keep away from %s (%d men, %.0f away): no inn to shelter in" % [d0.name_zh, d0.get_total_troops(), world.player.pos.distance_to(d0.pos)]}


func _shelter_town(threat: CampaignParty) -> CampaignSettlement:
	## A town whose inn we may use (cooldown not spent), preferring ones away from the threat; null when none within reach.
	if not persona.b("shelter_in_town", true):
		return null
	var away: Vector2 = (world.player.pos - threat.pos).normalized() if threat != null else Vector2.ZERO
	var best: CampaignSettlement = null
	var best_score: float = INF
	for s: CampaignSettlement in world.settlements:
		if not _can_rest_at(s) or _is_blacklisted("shelter:" + s.id) or _is_blacklisted(s.id + "|shelter"):
			continue
		var to_s: Vector2 = s.pos - world.player.pos
		var d: float = to_s.length()
		if d > persona.f("shelter_max_distance", 60.0):
			continue
		var dot: float = away.dot(to_s.normalized()) if d > 0.01 and away != Vector2.ZERO else 1.0
		var score: float = d * (1.6 - dot * 0.6)
		if score < best_score:
			best_score = score
			best = s
	return best


func _can_rest_at(s: CampaignSettlement) -> bool:
	var p: CampaignParty = world.player
	if s.kind != "town" or world.is_faction_hostile_to_player(s.faction_id):
		return false
	if p.get_wounded_troops() <= 0 and not p.has_any_wounded_hero() and p.morale >= 88.0:
		return false
	return world.is_free_charity_rest_eligible() or p.gold >= world.get_effective_town_rest_cost() * 2


func _town_sells_food(s: CampaignSettlement) -> bool:
	for spec: Dictionary in world.item_catalog.get_food_items():
		if s.get_market_stock(String(spec.get("id", ""))) > 0:
			return true
	return false


func _court_plan() -> Dictionary:
	var dip: CampaignDiplomacy = world.diplomacy
	var home: String = world.player.faction_id
	if persona.b("swear_vassal", true) and not dip.has_fief_rights():
		var cands: Array[String] = []
		if not dip.player_liege.is_empty():
			cands.append(dip.player_liege)
		if not cands.has(home):
			cands.append(home)
		for fid: String in cands:
			if bool(world.get_rank_check("vassal", fid).get("ok", false)):
				var s: CampaignSettlement = _nearest_settlement(["town", "castle"], func(x: CampaignSettlement) -> bool: return x.faction_id == fid)
				if s != null:
					return _goto_plan(s, "vassal", "eligible to swear fealty to %s (renown %d, relation %d)" % [fid, world.player.renown, world.get_faction_relation(fid)], "travel")
	if persona.b("sign_mercenary_contract", true) and dip.player_status == "free":
		var order: Array[String] = [home]
		for k: String in dip.kingdoms:
			if dip.is_kingdom(k) and not order.has(k):
				order.append(k)
		for fid2: String in order:
			if bool(world.get_rank_check("mercenary", fid2).get("ok", false)):
				var s2: CampaignSettlement = _nearest_settlement(["town", "castle"], func(x: CampaignSettlement) -> bool: return x.faction_id == fid2)
				if s2 != null and world.player.pos.distance_to(s2.pos) <= 160.0:
					return _goto_plan(s2, "contract", "eligible for a mercenary contract with %s (renown %d, at war with %s)" % [
						fid2, world.player.renown, ",".join(dip.get_enemies(fid2))], "travel")
	return {}


func _recruit_plan() -> Dictionary:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var limit: int = p.get_party_limit(world.rules, mods)
	var want: int = int(floor(float(limit) * persona.f("target_party_fill", 0.85)))
	var need: int = want - p.get_total_troops()
	if need < persona.i("recruit_min_batch", 3):
		return {}
	if not _can_afford_recruits():
		return {}
	var best: CampaignSettlement = null
	var best_score: float = -INF
	for s: CampaignSettlement in world.settlements:
		if s.kind != "village" or _is_blacklisted(s.id) or world.is_faction_hostile_to_player(s.faction_id) or world.is_settlement_raided(s):
			continue
		if s.recruits_available < mini(need, persona.i("recruit_min_batch", 3)):
			continue
		if _threatened_pos(s.pos):
			continue
		var d: float = p.pos.distance_to(s.pos)
		var score: float = float(mini(s.recruits_available, need)) * 6.0 - d
		if score > best_score:
			best_score = score
			best = s
	if best == null:
		if persona.b("hire_tavern_mercs", false) and p.gold >= persona.i("tavern_merc_gold_floor", 1000):
			var tm: CampaignSettlement = _nearest_settlement(["town"], func(s: CampaignSettlement) -> bool: return not s.tavern_mercenaries.is_empty())
			if tm != null:
				return _goto_plan(tm, "mercs", "%d below target size %d, no village volunteers nearby: hire tavern mercenaries" % [need, want], "travel")
		return {}
	return _goto_plan(best, "recruit", "%d troops below target %d/%d: recruit %d volunteers at %s (%.0f away)" % [
		need, want, limit, best.recruits_available, best.name_zh, p.pos.distance_to(best.pos)], "travel")


func _quest_shopping_plan() -> Dictionary:
	for q: Dictionary in world.quests.active:
		var t: String = String(q.get("type", ""))
		if t != "deliver_goods" and t != "village_supplies":
			continue
		var item: String = String(q.get("item_id", ""))
		var missing: int = int(q.get("qty", 1)) - world.player.get_item_count(item)
		if missing <= 0:
			continue
		var s: CampaignSettlement = _nearest_settlement(["town"], func(x: CampaignSettlement) -> bool: return x.get_market_stock(item) >= missing)
		if s != null:
			return _goto_plan(s, "shop", "quest \"%s\" needs %d more %s: buy at %s" % [String(q.get("title_zh", "")), missing, item, s.name_zh], "travel")
	return {}


func _story_plan() -> Dictionary:
	if not persona.b("story_visit", false):
		return {}
	var st: Dictionary = world.quests.current_stage()
	match String(st.get("kind", "")):
		"visit":
			var s: CampaignSettlement = world.get_settlement(String(st.get("settlement_id", "")))
			if s != null and not world.is_faction_hostile_to_player(s.faction_id):
				return _goto_plan(s, "story", "main story: %s" % String(st.get("title_zh", "")), "travel")
		"present":
			var cap: CampaignSettlement = world.get_kingdom_capital(world.player.faction_id)
			if cap != null and world.quests.can_present_letter_at(world, cap):
				return _goto_plan(cap, "story", "main story: present the letter at %s" % cap.name_zh, "travel")
	return {}


func _hunt_plan() -> Dictionary:
	var p: CampaignParty = world.player
	var ours: float = _our_strength()
	var radius: float = persona.f("hunt_radius", 40.0)
	var bounty_fac: String = String(world.active_bounty.get("target_faction", "__none__")) if not world.active_bounty.is_empty() else "__none__"
	var quest_targets: Dictionary = {}
	for q: Dictionary in world.quests.active:
		if not String(q.get("party_id", "")).is_empty():
			quest_targets[String(q["party_id"])] = String(q.get("title_zh", ""))
	var story_id: String = ""
	if persona.b("story_visit", false) and String(world.quests.current_stage().get("kind", "")) == "defeat_courier":
		story_id = String((world.quests.main_cfg().get("courier", {}) as Dictionary).get("party_id", ""))
	var best: Dictionary = {}
	var best_score: float = -INF
	var cands: Array[CampaignParty] = []
	cands.append_array(world.bandits)
	if persona.b("hunt_hostile_lords", false):
		cands.append_array(world.lords)
	for c: CampaignParty in cands:
		if c == null or c.kind == "militia" or c.id == "tutorial_bandits" or not c.is_active_on_map() or _is_blacklisted(c.id):
			continue
		var is_quest: bool = quest_targets.has(c.id) or c.id == story_id
		if c.kind == "lord" and not world.is_party_hostile_to_player(c):
			continue
		if not is_quest and not world.is_party_spotted(c):
			continue
		var d: float = p.pos.distance_to(c.pos)
		if d > (radius * 2.5 if is_quest else radius):
			continue
		if c.is_in_overworld_battle():
			continue
		var theirs: float = maxf(1.0, _party_strength(c))
		var ratio: float = ours / theirs
		if ratio < _attack_ratio_for(c):
			continue
		var value: float = 72.0 + _tier_sum(c) * 14.5 + float(c.get_living_heroes().size()) * 260.0
		if c.faction_id == bounty_fac or (bounty_fac.is_empty() and c.kind == "bandit"):
			value += 250.0
		if is_quest:
			value += 500.0
		var score: float = value / (d + 8.0)
		if score > best_score:
			best_score = score
			var why: String = "%s %s (%d men, odds %.2f, %.0f away)%s%s" % [
				"hunt quest target" if is_quest else ("attack hostile lord" if c.kind == "lord" else "hunt"),
				c.name_zh, c.get_total_troops() + c.get_living_heroes().size(), ratio, d,
				" [bounty region]" if c.faction_id == bounty_fac else "", (" [" + String(quest_targets.get(c.id, "story")) + "]") if is_quest else ""]
			best = {"kind": "hunt", "pid": c.id, "cat": "hunting", "reason": why, "id": "hunt:" + c.id, "quest": is_quest, "score": score}
	# Overworld battles we could tip.
	if persona.b("join_battles", true):
		for ob: OverworldBattle in world.overworld_battles:
			if _is_blacklisted(ob.id) or not world.is_battle_spotted(ob):
				continue
			var d2: float = p.pos.distance_to(ob.pos)
			if d2 > radius:
				continue
			var info: Dictionary = world.get_join_side_info(ob)
			var side: String = String(info.get("side", ""))
			if bool(info.get("needs_choice", false)):
				side = _pick_join_side(ob)
			if not bool(info.get("can_join", false)) or side.is_empty():
				continue
			var jo: Dictionary = _join_odds(ob, side)
			if float(jo["ratio"]) < persona.f("join_ratio", 1.2) * 1.1:
				continue
			var score2: float = (320.0 + float(jo["theirs"]) * 0.8) / (d2 + 8.0)
			if score2 > best_score:
				best_score = score2
				best = {"kind": "join", "obid": ob.id, "cat": "hunting", "id": "join:" + ob.id,
					"reason": "join battle %s on side %s (odds %.2f, %.0f away)" % [ob.label_zh, side, float(jo["ratio"]), d2]}
	return best


func _talk_plan() -> Dictionary:
	if _talked_lords.size() >= persona.i("talk_to_lords_max", 0):
		return {}
	var r: float = persona.f("lord_talk_radius", 0.0)
	for l: CampaignParty in world.lords:
		if _talked_lords.has(l.id) or _is_blacklisted(l.id) or not l.is_active_on_map() or l.is_in_overworld_battle():
			continue
		if world.is_party_hostile_to_player(l) or world.player.pos.distance_to(l.pos) > r:
			continue
		if not bool(world.lord_relations.approach_check(world, l.id).get("ok", false)):
			continue
		var h: CampaignHero = l.get_primary_lord_hero()
		return {"kind": "talk", "lid": l.id, "cat": "travel", "id": "talk:" + l.id,
			"reason": "curious: go talk to lord %s (%s) %.0f away" % [h.name_zh if h != null else l.name_zh, l.faction_id, world.player.pos.distance_to(l.pos)]}
	return {}


func _goto_plan(s: CampaignSettlement, purpose: String, reason: String, cat: String) -> Dictionary:
	## Empty when we just visited this settlement for the same purpose (prevents zero-time loops).
	if s == null or _is_blacklisted("%s|%s" % [s.id, purpose]):
		return {}
	if purpose != "rest" and purpose != "shelter" and purpose != "food" and _threatened_pos(s.pos):
		return {}
	return {"kind": "goto", "sid": s.id, "purpose": purpose, "cat": cat, "reason": reason, "id": "goto:%s:%s" % [s.id, purpose]}


func _camp_plan(hours: float, cat: String, reason: String) -> Dictionary:
	return {"kind": "camp", "hours": hours, "cat": cat, "reason": reason, "id": "camp:" + cat}


func _adopt(new_plan: Dictionary) -> void:
	if new_plan.is_empty():
		return
	var same: bool = String(new_plan.get("id", "?")) == String(plan.get("id", "!"))
	var kind: String = String(new_plan.get("kind", ""))
	if same and kind != "camp" and kind != "patrol" and (world.player.is_moving or world.waiting_in_camp):
		return
	if same and kind == "patrol" and world.player.is_moving:
		return
	plan = new_plan.duplicate(true)
	plan["start"] = world.campaign_hours
	metrics.decision_kinds[kind] = int(metrics.decision_kinds.get(kind, 0)) + 1
	if not same and kind == "hunt":
		metrics.bump("hunts_started")
	if not same:
		_log("decision", "%s: %s" % [kind, String(plan.get("reason", ""))], {"plan": kind, "cat": String(plan.get("cat", ""))})
	if kind == "patrol" or (kind == "camp" and String(plan.get("cat", "")) == "idle"):
		metrics.event(_day(), world.campaign_hours, "idle_decision", String(plan.get("reason", "")))
	match kind:
		"goto", "evade":
			world.order_interact_settlement(String(plan["sid"]))
		"hunt":
			var tgt: CampaignParty = world.get_ai_party(String(plan["pid"]))
			plan["chk_h"] = world.campaign_hours
			plan["chk_d"] = world.player.pos.distance_to(tgt.pos) if tgt != null else 0.0
			var r: Dictionary = world.order_intercept_party(String(plan["pid"]), false)
			if not bool(r.get("ok", false)) or bool(r.get("needs_force", false)):
				_log("order_failed", "intercept refused: %s" % String(r.get("reason", "")))
				_blacklist_id(String(plan["pid"]), 6.0)
		"join":
			world.order_join_overworld_battle(String(plan["obid"]))
		"talk":
			var tr: Dictionary = world.order_talk_to_lord(String(plan["lid"]))
			if not bool(tr.get("ok", false)):
				_blacklist_id(String(plan["lid"]), 24.0)
		"patrol":
			world.order_move_to(plan["pos"] as Vector2)
		"camp":
			world.set_waiting_in_camp(true)
			plan["until"] = world.campaign_hours + float(plan.get("hours", 4.0))
	_stuck_pos = world.player.pos
	_stuck_hour = world.campaign_hours
	if kind != "camp" and not world.player.is_moving and not _has_pending():
		var target: String = String(plan.get("sid", plan.get("pid", plan.get("obid", plan.get("lid", "")))))
		_log("order_failed", "%s order did not start moving (target %s)" % [kind, target])
		if not target.is_empty():
			_blacklist_id(target, 6.0)
		_fallback_wait("order produced no movement")


func _fallback_wait(why: String) -> void:
	plan = _camp_plan(1.0, "idle", why)
	plan["start"] = world.campaign_hours
	plan["until"] = world.campaign_hours + 1.0
	world.set_waiting_in_camp(true)


func _clear_plan() -> void:
	plan = {}
	_last_decision_hour = -999.0


# =========================================================================
# Settlement menus
# =========================================================================

func _visit_settlement(s: CampaignSettlement, purpose: String) -> void:
	var notes: PackedStringArray = PackedStringArray()
	if world.is_faction_hostile_to_player(s.faction_id):
		_log("action", "arrived at hostile %s; nothing to do" % s.name_zh)
		return
	_turn_in_quests(s, notes)
	if s.kind == "town":
		_town_bounty(s, notes)
		if world.quests.can_present_letter_at(world, s) and persona.b("story_visit", false):
			var g_l: int = world.player.gold
			var lr: Dictionary = world.quests.present_letter(world, s, world.get_current_day())
			metrics.book(world.player.gold - g_l, "quests", "other")
			notes.append("presented letter (%s)" % str(lr.get("ok", false)))
		_sell_loot(s, notes)
		_ransom_prisoners(s, notes, purpose == "ransom")
		_buy_food(s, notes)
		_buy_quest_goods(s, notes)
	if s.kind != "village":
		_court_actions(s, notes)
	_accept_quest(s, notes)
	if s.kind == "village":
		_recruit_village(s, notes)
	if s.kind == "town":
		_hire_companion(s, notes)
		_hire_mercs(s, notes)
	_manage_party()
	if s.kind == "town" and _should_rest_here(s, purpose):
		var g0: int = world.player.gold
		var rr: Dictionary = world.start_resting_in_town(s.id)
		metrics.book(world.player.gold - g0, "other", "rest")
		if bool(rr.get("ok", false)):
			var dangers: Array[CampaignParty] = _danger_parties()
			plan = {"kind": "rest_town", "sid": s.id, "cat": "resting", "id": "rest:" + s.id, "start": world.campaign_hours,
				"shelter": not dangers.is_empty(),
				"reason": "rest at %s inn (%d wounded, hero %s, morale %.0f%s)" % [s.name_zh, world.player.get_wounded_troops(),
				"wounded" if world.player.has_any_wounded_hero() else "ok", world.player.morale,
				(", sheltering from %s" % dangers[0].name_zh) if not dangers.is_empty() else ""]}
			metrics.decision_kinds["rest_town"] = int(metrics.decision_kinds.get("rest_town", 0)) + 1
			if bool(plan["shelter"]):
				metrics.bump("shelter_stays")
			_log("decision", "rest_town: " + String(plan["reason"]), {"plan": "rest_town", "cat": "resting"})
		else:
			notes.append("rest refused: %s" % String(rr.get("reason", "")))
	_log("visit", "%s %s [%s]: %s" % [s.kind, s.name_zh, purpose, "; ".join(notes) if not notes.is_empty() else "nothing done"])


func _should_rest_here(s: CampaignSettlement, purpose: String) -> bool:
	var p: CampaignParty = world.player
	if purpose == "rest":
		return true
	if (purpose == "evade" or purpose == "shelter") and persona.b("shelter_in_town", true) and not _danger_parties().is_empty() \
		and not _is_blacklisted("shelter:" + s.id):
		return true
	if not persona.b("rest_in_town", true):
		return false
	var wounded: int = p.get_wounded_troops()
	var ratio: float = float(wounded) / float(maxi(1, p.get_total_troops()))
	if ratio >= persona.f("rest_wounded_ratio", 0.4) * 0.6 and wounded >= 3:
		return true
	return purpose == "evade" and (wounded > 0 or p.has_any_wounded_hero())


func _turn_in_quests(s: CampaignSettlement, notes: PackedStringArray) -> void:
	for q: Dictionary in world.quests.active.duplicate():
		if String(q.get("target_settlement_id", "")) != s.id:
			continue
		if not bool(world.quests.check_turn_in(world, q, s.id).get("ok", false)):
			continue
		var g0: int = world.player.gold
		var r: Dictionary = world.quests.turn_in(world, String(q["id"]), s.id, world.get_current_day())
		metrics.book(world.player.gold - g0, "quests", "other")
		if bool(r.get("ok", false)):
			notes.append("handed in \"%s\" +%d" % [String(q.get("title_zh", "")), world.player.gold - g0])


func _town_bounty(s: CampaignSettlement, notes: PackedStringArray) -> void:
	if not world.active_bounty.is_empty() and String(world.active_bounty.get("issuer_settlement_id", "")) == s.id \
		and int(world.active_bounty.get("progress", 0)) >= int(world.active_bounty.get("required", 1)):
		var g0: int = world.player.gold
		var r: Dictionary = world.turn_in_bounty(s.id)
		metrics.book(world.player.gold - g0, "quests", "other")
		if bool(r.get("ok", false)):
			metrics.bump("bounties_done")
			metrics.milestone("first_bounty_done", _day(), world.campaign_hours, "+%d gold" % int(r.get("gold_earned", 0)))
			notes.append("bounty paid +%d" % int(r.get("gold_earned", 0)))
	if world.active_bounty.is_empty() and persona.b("take_bounties", true) and not s.offered_bounty.is_empty():
		var r2: Dictionary = world.accept_town_bounty(s.id)
		if bool(r2.get("ok", false)):
			metrics.bump("bounties_taken")
			notes.append("took bounty (%d parties, %d gold)" % [int(world.active_bounty.get("required", 0)), int(world.active_bounty.get("reward_gold", 0))])


func _sell_loot(s: CampaignSettlement, notes: PackedStringArray) -> void:
	var reserved: Dictionary = _quest_reserved_items()
	var earned: int = 0
	for iid_var: Variant in world.player.inventory.keys().duplicate():
		var iid: String = String(iid_var)
		var spec: Dictionary = world.item_catalog.get_item(iid)
		var cat: String = String(spec.get("category", ""))
		var cnt: int = world.player.get_item_count(iid) - int(reserved.get(iid, 0))
		if cnt <= 0:
			continue
		var sell_n: int = 0
		if cat == "trade":
			sell_n = cnt
		elif cat == "mount":
			var ms: Dictionary = world.player.get_mount_summary(world.registry, world.item_catalog)
			sell_n = mini(cnt, int(ms.get("herd_excess", 0)))
		if sell_n <= 0:
			continue
		var g0: int = world.player.gold
		var r: Dictionary = world.sell_item_to_town(s.id, iid, sell_n)
		metrics.book(world.player.gold - g0, "trade", "other")
		if bool(r.get("ok", false)):
			earned += world.player.gold - g0
	if earned > 0:
		notes.append("sold loot +%d" % earned)


func _ransom_prisoners(s: CampaignSettlement, notes: PackedStringArray, force: bool) -> void:
	var p: CampaignParty = world.player
	if p.get_total_prisoners() <= 0 or _prisoners_reserved_for_quest():
		return
	var policy: String = persona.s("prisoner_policy", "ransom")
	var cap: int = p.get_prisoner_limit(world.rules, world.get_player_modifiers())
	if policy != "ransom" and not force and p.get_total_prisoners() < cap - 2:
		return
	var g0: int = world.player.gold
	var r: Dictionary = world.ransom_all_prisoners_at_town(s.id)
	metrics.book(world.player.gold - g0, "ransom", "other")
	if bool(r.get("ok", false)):
		notes.append("ransomed %d prisoners +%d" % [int(r.get("prisoners_sold", 0)), int(r.get("gold_earned", 0))])


func _buy_food(s: CampaignSettlement, notes: PackedStringArray) -> void:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var daily: float = p.get_daily_food_need(world.rules, mods, false)
	var have: float = p.get_total_food_rations(world.item_catalog)
	var target_days: float = persona.f("food_buy_days", 10.0)
	if have >= daily * maxf(persona.f("food_min_days", 3.0) + 2.0, target_days * 0.6):
		return
	var need: float = daily * target_days - have
	var foods: Array[Dictionary] = []
	for spec: Dictionary in world.item_catalog.get_food_items():
		var fid: String = String(spec.get("id", ""))
		var stock: int = s.get_market_stock(fid)
		if stock <= 0:
			continue
		var per_ration: float = float(s.get_item_buy_price(spec, world.item_catalog, mods)) / maxf(1.0, float(spec.get("rations", 14.0)))
		foods.append({"id": fid, "spec": spec, "ppr": per_ration, "stock": stock})
	if foods.is_empty():
		notes.append("no food on sale")
		return
	foods.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["ppr"]) < float(b["ppr"]))
	var kinds: int = mini(maxi(1, persona.i("food_variety", 3)), foods.size())
	var spent: int = 0
	var bought_n: int = 0
	for k: int in range(kinds):
		var f: Dictionary = foods[k]
		var share: float = need / float(kinds)
		var packs: int = clampi(int(ceil(share / maxf(1.0, float((f["spec"] as Dictionary).get("rations", 14.0))))), 1, int(f["stock"]))
		var g0: int = world.player.gold
		var r: Dictionary = world.buy_item_from_town(s.id, String(f["id"]), packs)
		metrics.book(world.player.gold - g0, "other", "food")
		if bool(r.get("ok", false)):
			spent += g0 - world.player.gold
			bought_n += int(r.get("bought", 0))
	if bought_n > 0:
		notes.append("bought %d food packs -%d" % [bought_n, spent])


func _buy_quest_goods(s: CampaignSettlement, notes: PackedStringArray) -> void:
	for q: Dictionary in world.quests.active:
		var t: String = String(q.get("type", ""))
		if t != "deliver_goods" and t != "village_supplies":
			continue
		var item: String = String(q.get("item_id", ""))
		var missing: int = int(q.get("qty", 1)) - world.player.get_item_count(item)
		if missing <= 0 or s.get_market_stock(item) <= 0:
			continue
		var g0: int = world.player.gold
		var r: Dictionary = world.buy_item_from_town(s.id, item, missing)
		metrics.book(world.player.gold - g0, "other", "food" if t == "village_supplies" else "other")
		if bool(r.get("ok", false)):
			notes.append("bought %d %s for quest -%d" % [int(r.get("bought", 0)), item, g0 - world.player.gold])


func _court_actions(s: CampaignSettlement, notes: PackedStringArray) -> void:
	var dip: CampaignDiplomacy = world.diplomacy
	if not dip.is_kingdom(s.faction_id):
		return
	if persona.b("swear_vassal", true) and not dip.has_fief_rights() and bool(world.get_rank_check("vassal", s.faction_id).get("ok", false)):
		if dip.player_status == "free" or dip.player_liege == s.faction_id:
			var g0: int = world.player.gold
			var r: Dictionary = world.swear_vassal_oath(s.faction_id)
			metrics.book(world.player.gold - g0, "contract", "other")
			if bool(r.get("ok", false)):
				notes.append("swore fealty to %s, fief %s" % [s.faction_id, String(r.get("fief", ""))])
				return
	if persona.b("sign_mercenary_contract", true) and dip.player_status == "free" and bool(world.get_rank_check("mercenary", s.faction_id).get("ok", false)):
		var r2: Dictionary = world.sign_mercenary_contract(s.faction_id)
		if bool(r2.get("ok", false)):
			notes.append("signed mercenary contract with %s" % s.faction_id)


func _accept_quest(s: CampaignSettlement, notes: PackedStringArray) -> void:
	var offer: Dictionary = world.quests.get_offer(s.id)
	if offer.is_empty() or world.is_faction_hostile_to_player(s.faction_id):
		return
	if world.quests.active.size() >= int(world.quests.rules().get("max_active", 3)):
		return
	var t: String = String(offer.get("type", ""))
	if not persona.strings("quest_types").has(t):
		return
	var days: int = maxi(1, int(offer.get("days", 10)))
	if float(offer.get("reward_gold", 0)) / float(days) < persona.f("quest_min_reward_per_day", 10.0) and int(offer.get("reward_renown", 0)) < 8:
		return
	var p: CampaignParty = world.player
	match t:
		"deliver_goods", "village_supplies":
			var spec: Dictionary = world.item_catalog.get_item(String(offer.get("item_id", "")))
			var est_cost: int = int(float(spec.get("base_price", 50)) * float(int(offer.get("qty", 1))) * 1.15)
			if est_cost >= int(offer.get("reward_gold", 0)) or p.gold < est_cost + _gold_reserve():
				return
		"lord_recruits":
			var spare: int = 0
			for st: Dictionary in p.troops:
				if int(world.registry.get_unit(String(st.get("unit_id", ""))).get("tier", 1)) >= int(offer.get("min_tier", 2)):
					spare += maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
			if spare < int(offer.get("qty", 4)) + 6:
				return
		"lord_prisoners":
			if p.get_total_prisoners() < int(offer.get("qty", 4)) and persona.s("prisoner_policy", "ransom") == "recruit":
				return
	var r: Dictionary = world.quests.accept(world, s.id, world.get_current_day())
	if bool(r.get("ok", false)):
		metrics.bump("quests_taken")
		metrics.milestone("first_quest_taken", _day(), world.campaign_hours, String(offer.get("title_zh", "")))
		_quest_types[String(offer.get("title_zh", ""))] = t
		notes.append("accepted quest \"%s\" (%s, %d gold)" % [String(offer.get("title_zh", "")), t, int(offer.get("reward_gold", 0))])


func _recruit_village(s: CampaignSettlement, notes: PackedStringArray) -> void:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var limit: int = p.get_party_limit(world.rules, mods)
	var want: int = int(floor(float(limit) * persona.f("target_party_fill", 0.85)))
	var need: int = mini(want - p.get_total_troops(), s.recruits_available)
	if need <= 0:
		return
	var cost_u: int = world.get_effective_village_recruit_cost(s)
	var udef: Dictionary = world.registry.get_unit(s.recruits_unit_id)
	var unit_wage: int = CampaignParty.get_unit_weekly_wage(udef, world.rules)
	var afford: int = 0
	for n: int in range(need, 0, -1):
		var reserve_after: int = maxi(persona.i("min_gold_reserve", 150), int(persona.f("gold_reserve_weeks", 2.0) * float(_weekly_wage() + unit_wage * n)))
		if p.gold - n * cost_u >= reserve_after:
			afford = n
			break
	if afford <= 0:
		notes.append("can't afford volunteers (gold %d, %d each)" % [p.gold, cost_u])
		_blacklist_id(s.id, 24.0)
		return
	var g0: int = p.gold
	var r: Dictionary = world.recruit_from_village(s.id, afford)
	metrics.book(p.gold - g0, "other", "recruiting")
	if bool(r.get("ok", false)):
		metrics.bump("recruited", int(r.get("recruited", 0)))
		notes.append("recruited %d %s -%d" % [int(r.get("recruited", 0)), String(r.get("unit_name_zh", "")), g0 - p.gold])
	else:
		notes.append("recruit refused: %s" % String(r.get("reason", "")))


func _hire_mercs(s: CampaignSettlement, notes: PackedStringArray) -> void:
	if not persona.b("hire_tavern_mercs", false) or s.tavern_mercenaries.is_empty():
		return
	var p: CampaignParty = world.player
	if p.gold < persona.i("tavern_merc_gold_floor", 1000):
		return
	var mods: Dictionary = world.get_player_modifiers()
	var want: int = int(floor(float(p.get_party_limit(world.rules, mods)) * persona.f("target_party_fill", 0.85)))
	for idx: int in range(s.tavern_mercenaries.size() - 1, -1, -1):
		var need: int = want - p.get_total_troops()
		if need <= 0:
			break
		var offer: Dictionary = s.tavern_mercenaries[idx]
		var cost_u: int = maxi(10, int(round(float(offer.get("cost_per_unit", 65)) * float(mods.get("recruit_cost_mult", 1.0)))))
		var budget: int = p.gold - _gold_reserve()
		var n: int = mini(need, mini(int(offer.get("count", 0)), budget / maxi(1, cost_u)))
		if n <= 0:
			continue
		var g0: int = p.gold
		var r: Dictionary = world.hire_tavern_mercenary(s.id, idx, n)
		metrics.book(p.gold - g0, "other", "recruiting")
		if bool(r.get("ok", false)):
			metrics.bump("hired_mercs", int(r.get("hired", 0)))
			notes.append("hired %d %s -%d" % [int(r.get("hired", 0)), String(r.get("unit_name_zh", "")), g0 - p.gold])


func _hire_companion(s: CampaignSettlement, notes: PackedStringArray) -> void:
	var p: CampaignParty = world.player
	if p.heroes.size() - 1 >= persona.i("hire_companions_max", 0) or s.tavern_companions.is_empty():
		return
	var best: CampaignHero = null
	for h: CampaignHero in s.tavern_companions:
		if h.alive and p.gold >= h.hire_cost + persona.i("companion_gold_floor", 900) and (best == null or h.level > best.level):
			best = h
	if best == null:
		return
	var g0: int = p.gold
	var r: Dictionary = world.hire_tavern_companion(s.id, best.id)
	metrics.book(p.gold - g0, "other", "companions")
	if bool(r.get("ok", false)):
		notes.append("hired companion %s -%d" % [best.name_zh, g0 - p.gold])
		_assign_roles()


# =========================================================================
# Instant party management (party / character screens)
# =========================================================================

func _manage_party() -> void:
	_spend_hero_points()
	_assign_roles()
	_payroll_triage()
	_upgrade_troops()
	_recruit_prisoners()


func _payroll_triage() -> void:
	## Broke with wages in arrears: a player sends the cheapest soldiers home instead of watching the army desert.
	var p: CampaignParty = world.player
	if not persona.b("dismiss_when_broke", true) or p.wage_arrears <= 0 or _is_blacklisted("triage"):
		return
	if p.gold >= _weekly_wage() / 2:
		return
	# Only the field army's wage reacts to dismissals (garrison pay is separate), so aim at that.
	var wage0: int = _party_wage()
	var target_wage: int = int(float(wage0) * persona.f("triage_wage_keep", 0.7))
	var floor_troops: int = persona.i("min_ready_troops_to_hunt", 8)
	var dismissed: int = 0
	var guard: int = 0
	while _party_wage() > target_wage and p.get_total_troops() > floor_troops and guard < 200:
		guard += 1
		var best_uid: String = ""
		var best_tier: int = 99
		var best_n: int = 0
		for st: Dictionary in p.troops:
			var n: int = int(st.get("count", 0))
			if n <= 0:
				continue
			var uid: String = String(st.get("unit_id", ""))
			var tier: int = int(world.registry.get_unit(uid).get("tier", 1))
			if tier < best_tier:
				best_tier = tier
				best_uid = uid
				best_n = n
		if best_uid.is_empty():
			break
		var removed: int = world.dismiss_player_troops(best_uid, mini(5, mini(best_n, p.get_total_troops() - floor_troops)))
		if removed <= 0:
			break
		dismissed += removed
	_blacklist_id("triage", 72.0)
	if dismissed > 0:
		metrics.bump("dismissed", dismissed)
		_log("action", "payroll triage: dismissed %d cheapest troops (gold %d, arrears %d, weekly wage %d -> %d)" % [
			dismissed, p.gold, p.wage_arrears, wage0, _party_wage()])


func _spend_hero_points() -> void:
	var max_attr: int = int(world.skill_rules.get("max_attribute", 10))
	var max_focus: int = int(world.skill_rules.get("max_focus", 5))
	var skills_tbl: Dictionary = world.skill_data.get("skills", {}) as Dictionary
	var perk_idx: int = persona.i("perk_option_index", 0)
	for h: CampaignHero in world.player.get_living_heroes():
		var guard: int = 0
		while h.attribute_points > 0 and guard < 20:
			guard += 1
			var spent: bool = false
			for a: String in persona.strings("attribute_priority"):
				if h.get_attribute(a) < max_attr and bool(world.spend_hero_attribute_point(h.id, a).get("ok", false)):
					spent = true
					break
			if not spent:
				break
		guard = 0
		while h.focus_points > 0 and guard < 20:
			guard += 1
			var spent_f: bool = false
			for sk: String in persona.strings("focus_priority"):
				if h.get_focus(sk) < max_focus and bool(world.spend_hero_focus_point(h.id, sk).get("ok", false)):
					spent_f = true
					break
			if not spent_f:
				break
		for sid: String in SkillSystem.SKILL_IDS:
			var lv: int = h.get_skill(sid)
			var perks_tbl: Dictionary = (skills_tbl.get(sid, {}) as Dictionary).get("perks", {}) as Dictionary
			for tier: int in SkillSystem.PERK_TIERS:
				if lv < tier or not h.get_selected_perk(sid, tier).is_empty():
					continue
				var opts: Array = perks_tbl.get(str(tier), []) as Array
				if opts.is_empty():
					continue
				var pick: Dictionary = opts[clampi(perk_idx, 0, opts.size() - 1)] as Dictionary
				world.select_hero_perk(h.id, sid, tier, String(pick.get("id", "")))


func _assign_roles() -> void:
	var p: CampaignParty = world.player
	var living: Array[CampaignHero] = p.get_living_heroes()
	if living.size() < 2:
		return
	for role: String in ROLE_SLOTS:
		var skill: String = String(SkillSystem.PARTY_ROLE_TO_SKILL.get(role, ""))
		var cur: CampaignHero = p.get_role_holder(role)
		var best: CampaignHero = cur
		for h: CampaignHero in living:
			if best == null or h.get_skill(skill) > best.get_skill(skill):
				best = h
		if best == null or best == cur:
			continue
		var lim_now: int = p.get_party_limit(world.rules, world.get_player_modifiers())
		if world.preview_party_limit_after_role(role, best.id) < lim_now:
			continue
		if bool(world.assign_party_role(role, best.id).get("ok", false)):
			_log("action", "assigned %s as %s (%s %d)" % [best.name_zh, role, skill, best.get_skill(skill)])


func _upgrade_troops() -> void:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var reserve: int = maxi(persona.i("min_gold_reserve", 150), int(persona.f("upgrade_reserve_weeks", 1.5) * float(_weekly_wage())))
	var stacks: Array[Dictionary] = []
	for st: Dictionary in p.troops:
		var uid: String = String(st.get("unit_id", ""))
		if p.get_upgradable_count(uid, world.registry, world.rules) > 0:
			stacks.append({"uid": uid, "tier": int(world.registry.get_unit(uid).get("tier", 1))})
	stacks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["tier"]) > int(b["tier"]))
	for e: Dictionary in stacks:
		var uid2: String = String(e["uid"])
		var can: int = p.get_upgradable_count(uid2, world.registry, world.rules)
		if can <= 0:
			continue
		var target: String = _pick_upgrade_target(uid2)
		if target.is_empty():
			continue
		var cost: int = p.get_upgrade_gold_cost(uid2, world.registry, world.rules, target, mods)
		var n: int = mini(can, (p.gold - reserve) / maxi(1, cost))
		if n <= 0:
			continue
		var g0: int = p.gold
		var r: Dictionary = world.upgrade_player_troop(uid2, target, n)
		metrics.book(p.gold - g0, "other", "upgrades")
		if bool(r.get("ok", false)):
			var up_n: int = int(r.get("upgraded", 0))
			metrics.bump("upgraded", up_n)
			var to_tier: int = int(world.registry.get_unit(target).get("tier", 1))
			metrics.milestone("first_upgrade", _day(), world.campaign_hours, "%s -> %s" % [uid2, target])
			if to_tier >= 3:
				metrics.milestone("first_upgrade_t%d" % to_tier, _day(), world.campaign_hours, "%d x %s" % [up_n, target])
			_log("action", "upgraded %d %s -> %s (T%d) -%d" % [up_n, uid2, target, to_tier, g0 - p.gold])


func _pick_upgrade_target(uid: String) -> String:
	var ups: Array = world.registry.get_unit(uid).get("upgrade_to", []) as Array
	if ups.is_empty():
		return ""
	if ups.size() == 1:
		return String(ups[0])
	var weights: Dictionary = persona.dict("upgrade_role_weights")
	var role_counts: Dictionary = {}
	var total: int = maxi(1, world.player.get_total_troops())
	if persona.b("upgrade_balance_roles", false):
		for st: Dictionary in world.player.troops:
			var r: String = String(world.registry.get_unit(String(st.get("unit_id", ""))).get("role", ""))
			role_counts[r] = int(role_counts.get(r, 0)) + int(st.get("count", 0))
	var best: String = ""
	var best_w: float = -INF
	for t_var: Variant in ups:
		var t: String = String(t_var)
		var role: String = String(world.registry.get_unit(t).get("role", ""))
		var w: float = float(weights.get(role, 1.0))
		if persona.b("upgrade_balance_roles", false):
			w *= 1.0 - 0.7 * float(role_counts.get(role, 0)) / float(total)
		w += rng.randf() * 0.05
		if w > best_w:
			best_w = w
			best = t
	return best


func _recruit_prisoners() -> void:
	if persona.s("prisoner_policy", "ransom") != "recruit":
		return
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var want: int = int(floor(float(p.get_party_limit(world.rules, mods)) * persona.f("target_party_fill", 1.0)))
	for pr: Dictionary in p.prisoners.duplicate():
		var space: int = want - p.get_total_troops()
		var morale_room: int = int((p.morale - 55.0) / 2.0)
		var n: int = mini(int(pr.get("count", 0)), mini(space, morale_room))
		if n <= 0:
			return
		var uid: String = String(pr.get("unit_id", ""))
		var r: Dictionary = world.recruit_prisoner_troop(uid, n)
		if bool(r.get("ok", false)):
			metrics.bump("recruited_prisoners", int(r.get("recruited", 0)))
			_log("action", "recruited %d prisoners (%s), morale now %.0f" % [int(r.get("recruited", 0)), uid, p.morale])


# =========================================================================
# Helpers
# =========================================================================

func _our_strength() -> float:
	var total: float = 0.0
	for st: Dictionary in world.player.troops:
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready > 0:
			total += DataRegistry.estimate_troop_strength(world.registry.get_unit(String(st.get("unit_id", ""))), ready)
	for h: CampaignHero in world.player.get_ready_heroes():
		total += h.get_combat_strength(world.hero_rules)
	return total


func _party_strength(p: CampaignParty) -> float:
	return p.get_combat_strength(world.registry, world.hero_rules)


func _encounter_odds(b: CampaignParty) -> Dictionary:
	## Same inputs as the encounter panel's odds bar (deployed strength + escorts vs enemy + its nearby allies).
	var enemy_sup: Array[CampaignParty] = []
	var b_army: Dictionary = world.armies.army_for_party(b.id)
	var same_army: bool = (not b_army.is_empty()) and b_army == world.armies.get_player_army(world)
	if b.kind != "militia" and not same_army:
		enemy_sup = world.armies.nearby_battle_allies(world, b, [world.player], b.pos)
	var foes: Array[CampaignParty] = [b]
	foes.append_array(enemy_sup)
	var escort: Array[CampaignParty] = world.armies.nearby_battle_allies(world, world.player, foes, world.player.pos)
	var ours: float = _our_strength()
	for e: CampaignParty in escort:
		ours += _party_strength(e)
	var theirs: float = _party_strength(b)
	for es: CampaignParty in enemy_sup:
		theirs += _party_strength(es)
	return {"ours": ours, "theirs": theirs, "ratio": ours / maxf(1.0, theirs)}


func _join_odds(ob: OverworldBattle, side: String) -> Dictionary:
	var mine: Array[String] = ob.side_b_ids if side == "b" else ob.side_a_ids
	var foes: Array[String] = ob.side_a_ids if side == "b" else ob.side_b_ids
	var ours: float = _our_strength()
	for pid: String in mine:
		var p: CampaignParty = world.get_ai_party(pid)
		if p != null and p.is_active_on_map():
			ours += _party_strength(p)
	var theirs: float = 0.0
	for pid2: String in foes:
		var e: CampaignParty = world.get_ai_party(pid2)
		if e != null and e.is_active_on_map():
			theirs += _party_strength(e)
	return {"ours": ours, "theirs": theirs, "ratio": ours / maxf(1.0, theirs)}


func _attack_ratio_for(p: CampaignParty) -> float:
	if p != null and p.kind == "lord":
		return persona.f("hostile_lord_attack_ratio", 1.8)
	return persona.f("attack_ratio", 1.4)


func _tier_sum(p: CampaignParty) -> float:
	var n: float = 0.0
	for st: Dictionary in p.troops:
		n += float(int(world.registry.get_unit(String(st.get("unit_id", ""))).get("tier", 1)) * int(st.get("count", 0)))
	return n


func _current_threat() -> CampaignParty:
	var ours: float = maxf(1.0, _our_strength())
	var thr: float = persona.f("evade_threat_ratio", 1.0)
	var best: CampaignParty = null
	var best_d: float = 22.0
	var cands: Array[CampaignParty] = []
	cands.append_array(world.bandits)
	cands.append_array(world.lords)
	for c: CampaignParty in cands:
		if c == null or not c.is_active_on_map() or c.is_in_overworld_battle() or c.target_party_id != "player":
			continue
		if c.ai_state != "chase" and c.ai_state != "hunt":
			continue
		if c.kind != "bandit" and not world.is_party_hostile_to_player(c):
			continue
		var d: float = world.player.pos.distance_to(c.pos)
		if d >= best_d:
			continue
		if ours / maxf(1.0, _party_strength(c)) < thr:
			best = c
			best_d = d
	return best


func _threat_needs_reaction() -> bool:
	var k: String = String(plan.get("kind", ""))
	if k == "evade" or k == "rest_town" or not world.resting_settlement_id.is_empty():
		return false
	return _current_threat() != null


func _safe_haven_from(threat: CampaignParty) -> CampaignSettlement:
	var away: Vector2 = (world.player.pos - threat.pos).normalized()
	var best: CampaignSettlement = null
	var best_score: float = INF
	for s: CampaignSettlement in world.settlements:
		if s.kind == "village" or world.is_faction_hostile_to_player(s.faction_id):
			continue
		var to_s: Vector2 = s.pos - world.player.pos
		var d: float = to_s.length()
		var dot: float = away.dot(to_s.normalized()) if d > 0.01 else 1.0
		var score: float = d * (1.6 - dot * 0.6)
		if s.kind != "town":
			score *= 1.4 # a castle only pauses the chase; a town inn lets us sit it out
		if score < best_score:
			best_score = score
			best = s
	return best


func _danger_parties() -> Array[CampaignParty]:
	## Hostile parties near us that the game would send after us (strength >= 1.06x ours, the bandit chase rule) and
	## that this persona would rather not fight (our odds below evade_threat_ratio). Nearest first; cached per state.
	var key: String = "%.3f|%d|%d" % [world.campaign_hours, world.player.get_ready_troops(), world.player.get_ready_heroes().size()]
	if key == _danger_key:
		return _danger_cache
	_danger_key = key
	_danger_cache = []
	var vision: float = float(world.rules.get("bandit_vision_radius", 24.0)) * 1.25
	var player_str: float = maxf(10.0, world.player.get_combat_strength(world.registry, world.hero_rules))
	var ours: float = maxf(1.0, _our_strength())
	var thr: float = persona.f("evade_threat_ratio", 1.0)
	var cands: Array[CampaignParty] = []
	cands.append_array(world.bandits)
	cands.append_array(world.lords)
	var dists: Dictionary = {}
	for c: CampaignParty in cands:
		if c == null or c.kind == "militia" or c.id == "tutorial_bandits" or not c.is_active_on_map() or c.is_in_overworld_battle():
			continue
		if c.kind != "bandit" and not world.is_party_hostile_to_player(c):
			continue
		var d: float = world.player.pos.distance_to(c.pos)
		if d > vision:
			continue
		var cs: float = _party_strength(c)
		if cs < player_str * 1.06 or ours / maxf(1.0, cs) >= thr:
			continue
		dists[c.id] = d
		_danger_cache.append(c)
	_danger_cache.sort_custom(func(a: CampaignParty, b: CampaignParty) -> bool: return float(dists[a.id]) < float(dists[b.id]))
	return _danger_cache


func _danger_centroid(dangers: Array[CampaignParty]) -> Vector2:
	var acc: Vector2 = Vector2.ZERO
	for c: CampaignParty in dangers:
		acc += c.pos
	return acc / float(maxi(1, dangers.size()))


func _threatened_pos(dest: Vector2) -> bool:
	## True when a party we must avoid sits near the destination or across the way there. While one is actively
	## chasing us close by, every errand counts as threatened (only evading/sheltering makes sense then).
	var dangers: Array[CampaignParty] = _danger_parties()
	if dangers.is_empty():
		return false
	var from: Vector2 = world.player.pos
	var seg: Vector2 = dest - from
	var seg_len2: float = seg.length_squared()
	for c: CampaignParty in dangers:
		if c.target_party_id == "player" and (c.ai_state == "chase" or c.ai_state == "hunt") and c.pos.distance_to(from) < 22.0:
			return true
		if c.pos.distance_to(dest) < 16.0:
			return true
		if seg_len2 < 0.01:
			continue
		var t: float = clampf((c.pos - from).dot(seg) / seg_len2, 0.0, 1.0)
		var closest: Vector2 = from + seg * t
		if closest.distance_to(c.pos) < 10.0 and seg.normalized().dot((c.pos - from).normalized()) > 0.2:
			return true
	return false


func _nearest_settlement(kinds: Array[String], filter: Callable = Callable(), avoid_danger: bool = true) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = INF
	for s: CampaignSettlement in world.settlements:
		if not kinds.has(s.kind) or _is_blacklisted(s.id) or world.is_faction_hostile_to_player(s.faction_id):
			continue
		if filter.is_valid() and not bool(filter.call(s)):
			continue
		if avoid_danger and _threatened_pos(s.pos):
			continue
		var d: float = world.player.pos.distance_to(s.pos)
		if d < best_d:
			best_d = d
			best = s
	return best


func _patrol_point() -> Vector2:
	var anchor: Vector2 = _anchor
	if not world.active_bounty.is_empty():
		var bs: CampaignSettlement = world.get_settlement(String(world.active_bounty.get("issuer_settlement_id", "")))
		if bs != null:
			anchor = bs.pos
	var r: float = persona.f("patrol_radius", 45.0)
	for _i: int in range(8):
		var ang: float = rng.randf() * TAU
		var cand: Vector2 = anchor + Vector2(cos(ang), sin(ang)) * rng.randf_range(r * 0.3, r)
		cand = world.terrain.clamp_to_passable(cand)
		if cand.distance_to(world.player.pos) >= 10.0 and not _threatened_pos(cand):
			return cand
	return world.terrain.clamp_to_passable(anchor)


func _party_wage() -> int:
	return world.player.get_weekly_wage(world.registry, world.rules, world.get_player_modifiers())


func _weekly_wage() -> int:
	return world.player.get_weekly_wage(world.registry, world.rules, world.get_player_modifiers()) + world.garrison.player_weekly_wage(world)


func _gold_reserve() -> int:
	return maxi(persona.i("min_gold_reserve", 150), int(persona.f("gold_reserve_weeks", 2.0) * float(_weekly_wage())))


func _can_afford_recruits() -> bool:
	var cost: int = int(world.rules.get("village_recruit_cost", 18))
	return world.player.gold - _gold_reserve() >= cost * persona.i("recruit_min_batch", 3)


func _loot_value() -> int:
	var reserved: Dictionary = _quest_reserved_items()
	var v: int = 0
	for iid_var: Variant in world.player.inventory.keys():
		var iid: String = String(iid_var)
		var spec: Dictionary = world.item_catalog.get_item(iid)
		if String(spec.get("category", "")) == "trade":
			v += int(float(spec.get("base_price", 0)) * 0.8) * maxi(0, world.player.get_item_count(iid) - int(reserved.get(iid, 0)))
	return v


func _quest_reserved_items() -> Dictionary:
	var out: Dictionary = {}
	for q: Dictionary in world.quests.active:
		var t: String = String(q.get("type", ""))
		if t == "deliver_goods" or t == "village_supplies":
			var iid: String = String(q.get("item_id", ""))
			out[iid] = int(out.get(iid, 0)) + int(q.get("qty", 0))
	return out


func _prisoners_reserved_for_quest() -> bool:
	for q: Dictionary in world.quests.active:
		if String(q.get("type", "")) == "lord_prisoners":
			return true
	return false


func _blacklist_id(id: String, hours: float) -> void:
	if not id.is_empty():
		_blacklist[id] = world.campaign_hours + hours


func _is_blacklisted(id: String) -> bool:
	return _blacklist.has(id) and world.campaign_hours < float(_blacklist[id])


func _stuck_check() -> void:
	if not world.player.is_moving:
		_stuck_pos = world.player.pos
		_stuck_hour = world.campaign_hours
		return
	if world.campaign_hours - _stuck_hour < persona.f("stuck_window_hours", 8.0):
		return
	var moved: float = world.player.pos.distance_to(_stuck_pos)
	if moved < persona.f("stuck_min_progress", 1.5):
		metrics.bump("stuck_events")
		var target: String = String(plan.get("sid", plan.get("pid", plan.get("obid", plan.get("lid", "")))))
		_anomaly("stuck", "moving for %.1f h but only %.2f units progress at (%.1f, %.1f), plan %s -> %s" % [
			world.campaign_hours - _stuck_hour, moved, world.player.pos.x, world.player.pos.y, String(plan.get("kind", "")), target],
			{"pos": [snappedf(world.player.pos.x, 0.01), snappedf(world.player.pos.y, 0.01)], "plan": String(plan.get("kind", "")), "target": target,
			"target_pos": [snappedf(world.player.target_pos.x, 0.01), snappedf(world.player.target_pos.y, 0.01)]})
		if not target.is_empty():
			_blacklist_id(target, 24.0)
		world.stop_player()
		_clear_plan()
	_stuck_pos = world.player.pos
	_stuck_hour = world.campaign_hours


func _check_state_milestones() -> void:
	var p: CampaignParty = world.player
	var d: int = _day()
	var h: float = world.campaign_hours
	var total: int = p.get_total_troops()
	for n: int in [20, 50, 100]:
		if total >= n:
			metrics.milestone("troops_%d" % n, d, h, "%d troops" % total)
	var max_tier: int = 0
	for st: Dictionary in p.troops:
		max_tier = maxi(max_tier, int(world.registry.get_unit(String(st.get("unit_id", ""))).get("tier", 1)))
	for t: int in range(2, max_tier + 1):
		metrics.milestone("has_t%d" % t, d, h)
	for r: int in [50, 100, 150]:
		if p.renown >= r:
			metrics.milestone("renown_%d" % r, d, h, "renown %d" % p.renown)
	var ph: CampaignHero = p.get_player_hero()
	if ph != null:
		for lv: int in [5, 10]:
			if ph.level >= lv:
				metrics.milestone("hero_level_%d" % lv, d, h)
	for g: int in [1000, 3000]:
		if p.gold >= g:
			metrics.milestone("gold_%d" % g, d, h)
	var dip: CampaignDiplomacy = world.diplomacy
	if dip.player_status == "mercenary" or dip.player_status == "vassal":
		metrics.milestone("mercenary_contract" if dip.player_status == "mercenary" else "vassal", d, h, dip.player_liege)
	if dip.player_status == "vassal":
		metrics.milestone("vassal", d, h, dip.player_liege)
	if not dip.fief_ids.is_empty():
		metrics.milestone("first_fief", d, h, ",".join(dip.fief_ids))


func _sync_world_log() -> void:
	var elog: Array[Dictionary] = world.event_log
	if elog.is_empty():
		return
	var start: int = 0
	if _last_log_ref != null:
		for i: int in range(elog.size() - 1, -1, -1):
			if is_same(elog[i], _last_log_ref):
				start = i + 1
				break
	for i2: int in range(start, elog.size()):
		var e: Dictionary = elog[i2]
		metrics.event(int(e.get("day", 0)), world.campaign_hours, "world", String(e.get("text", "")), {"tone": String(e.get("tone", ""))})
	_last_log_ref = elog.back()


func _sync_quest_history() -> void:
	var hist: Array[Dictionary] = world.quests.history
	if hist.is_empty():
		return
	var start: int = 0
	if _last_hist_ref != null:
		for i: int in range(hist.size() - 1, -1, -1):
			if is_same(hist[i], _last_hist_ref):
				start = i + 1
				break
	for i2: int in range(start, hist.size()):
		var e: Dictionary = hist[i2]
		var res: String = String(e.get("result", ""))
		var qtype: String = String(_quest_types.get(String(e.get("title_zh", "")), "story"))
		var qo: Dictionary = metrics.quest_outcomes.get(qtype, {}) as Dictionary
		qo[res] = int(qo.get(res, 0)) + 1
		metrics.quest_outcomes[qtype] = qo
		if res == "done":
			metrics.bump("quests_done")
			metrics.milestone("first_quest_done", _day(), world.campaign_hours, String(e.get("title_zh", "")))
		elif res == "failed":
			metrics.bump("quests_failed")
		metrics.event(_day(), world.campaign_hours, "quest", "%s: %s (%s)" % [res, String(e.get("title_zh", "")), qtype], {"result": res, "qtype": qtype})
	_last_hist_ref = hist.back()


func _state_row(day: int) -> Dictionary:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var tiers: Array[int] = [0, 0, 0, 0, 0, 0]
	for st: Dictionary in p.troops:
		var t: int = clampi(int(world.registry.get_unit(String(st.get("unit_id", ""))).get("tier", 1)), 1, 5)
		tiers[t] += int(st.get("count", 0))
	var ph: CampaignHero = p.get_player_hero()
	var dip: CampaignDiplomacy = world.diplomacy
	return {
		"day": day,
		"gold": p.gold,
		"weekly_wage": _weekly_wage(),
		"arrears": p.wage_arrears,
		"troops": p.get_total_troops(),
		"t1": tiers[1], "t2": tiers[2], "t3": tiers[3], "t4": tiers[4], "t5": tiers[5],
		"wounded": p.get_wounded_troops(),
		"party_limit": p.get_party_limit(world.rules, mods),
		"prisoners": p.get_total_prisoners(),
		"morale": snappedf(p.morale, 0.1),
		"food_days": snappedf(p.get_food_days_remaining(world.rules, world.item_catalog, mods), 0.1),
		"strength": snappedf(_our_strength(), 0.1),
		"hero_level": ph.level if ph != null else 0,
		"hero_xp": ph.xp if ph != null else 0,
		"hero_wounded": 1 if ph != null and ph.is_gravely_wounded() else 0,
		"renown": p.renown,
		"status": dip.player_status,
		"liege": dip.player_liege,
		"liege_relation": world.get_faction_relation(dip.player_liege) if not dip.player_liege.is_empty() else 0,
		"home_relation": world.get_faction_relation(p.faction_id),
		"fiefs": dip.fief_ids.size(),
		"companions": maxi(0, p.heroes.size() - 1),
		"active_quests": world.quests.active.size(),
		"bounty_active": 0 if world.active_bounty.is_empty() else 1,
		"main_stage": world.quests.main_stage,
	}


func _day() -> int:
	return world.get_current_day()


func _log(kind: String, text: String, extra: Dictionary = {}) -> void:
	metrics.event(_day(), world.campaign_hours, kind, text, extra)
	if verbose:
		print("[D%02d %05.1fh] %-15s %s" % [_day(), fmod(world.campaign_hours, 24.0), kind, text])


func _anomaly(kind: String, text: String, extra: Dictionary = {}) -> void:
	metrics.anomaly(_day(), world.campaign_hours, kind, text, extra)
	if verbose:
		print("[D%02d] ANOMALY %s: %s" % [_day(), kind, text])
