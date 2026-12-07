extends SceneTree
## Randomized campaign play-test: drives the real CampaignWorld API (travel, encounters, auto-battles,
## retreats, settlement trade/recruit/upgrade, rest, save/load) and checks state invariants after
## every action. Headless:
##   godot --headless --path . -s tests/fuzz_campaign_invariants.gd -- [--seeds=3] [--actions=400]

var _fails: Array[String] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _stats: Dictionary = {}


func _initialize() -> void:
	var args: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		var s: String = String(a).trim_prefix("--")
		var eq: int = s.find("=")
		if eq > 0:
			args[s.substr(0, eq)] = s.substr(eq + 1)
	var seeds: int = int(args.get("seeds", "3"))
	var actions: int = int(args.get("actions", "400"))
	var seed_index: int = int(args.get("seed-index", "-1"))
	var factions: Array[String] = ["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari"]
	var t0: int = Time.get_ticks_msec()
	var ran_seeds: int = 0
	if seed_index >= 0:
		_run_seed(1000 + seed_index * 7919, factions[seed_index % factions.size()], actions)
		ran_seeds = 1
	else:
		for si in range(seeds):
			_run_seed(1000 + si * 7919, factions[si % factions.size()], actions)
		ran_seeds = seeds
	print("[fuzz] stats ", _stats)
	print("[fuzz] %d seeds x %d actions in %.1fs, %d invariant failures" % [ran_seeds, actions, (Time.get_ticks_msec() - t0) / 1000.0, _fails.size()])
	for f in _fails.slice(0, 40):
		print("  FAIL ", f)
	quit(0 if _fails.is_empty() else 1)


func _bump(k: String) -> void:
	_stats[k] = int(_stats.get(k, 0)) + 1


func _run_seed(seed: int, faction: String, n_actions: int) -> void:
	_rng.seed = seed
	var cw: CampaignWorld = CampaignWorld.new()
	if not cw.start_new_campaign(faction, "测试团", seed):
		_fails.append("seed %d: start_new_campaign failed" % seed)
		return
	cw.player.gold += 4000 # enough to exercise trade / recruit / upgrade paths
	var hints_shown_count: int = 0
	var hint_clock_ms: int = 100000
	for i in range(n_actions):
		var tag: String = "seed %d act %d" % [seed, i]
		var act: String = _do_random_action(cw)
		_spend_hero_progression(cw)
		hint_clock_ms += 45000
		var popped_hint: Dictionary = cw.hints.pop_ready(hint_clock_ms, "map", cw, false)
		if not popped_hint.is_empty():
			hints_shown_count += 1
			_bump("hints_shown")
			cw.hints.dismiss(String(popped_hint.get("id", "")), cw.get_current_day())
		_check(cw, "%s [%s]" % [tag, act])
		if i % 50 == 49:
			_check_roundtrip(cw, tag)
		if cw.player.troops.is_empty() and cw.player.gold < 100:
			cw.player.gold += 1500 # keep the run alive after a wipe
	var max_day_cap: int = maxi(1, cw.get_current_day()) * cw.hints.get_rule_int("max_per_game_day", 3)
	if hints_shown_count > max_day_cap:
		_fails.append("seed %d: hints shown %d exceeded days(%d) * max_per_game_day (%d)" % [seed, hints_shown_count, cw.get_current_day(), max_day_cap])


func _do_random_action(cw: CampaignWorld) -> String:
	# Resolve any pending prompt first, exactly as the view would.
	if cw.pending_encounter_bandit_id != "":
		var bid: String = cw.pending_encounter_bandit_id
		if _rng.randf() < 0.25:
			var r: Dictionary = cw.attempt_retreat_from_encounter(bid)
			_bump("retreat_" + str(bool(r.get("ok", false))))
			if cw.pending_encounter_bandit_id == bid and not bool(r.get("ok", false)):
				if _rng.randf() < 0.5 and bool(cw.retreat_with_rearguard(bid).get("ok", false)):
					_bump("rearguard")
				else:
					cw.resolve_auto_battle(bid, [] as Array[Dictionary])
					_bump("fight_after_failed_retreat")
			return "retreat"
		var res: Dictionary = cw.resolve_auto_battle(bid, cw.get_initial_battle_groups_for_player())
		_bump("auto_battle")
		if cw.pending_encounter_bandit_id == bid:
			cw.attempt_retreat_from_encounter(bid)
			if cw.pending_encounter_bandit_id == bid:
				cw.pending_encounter_bandit_id = ""
				cw.retreat_failed_bandit_id = ""
				cw.encounter_initiator = "player"
			_bump("auto_battle_left_pending")
		return "auto_battle " + str(res.get("outcome", res.get("winner", "?")))
	if cw.pending_join_battle_id != "":
		var obid: String = cw.pending_join_battle_id
		if _rng.randf() < 0.5:
			cw.decline_join_overworld_battle(obid)
			_bump("join_declined")
		else:
			cw.resolve_auto_join_battle(obid, cw.get_initial_battle_groups_for_player())
			_bump("join_fought")
		if cw.pending_join_battle_id == obid:
			cw.pending_join_battle_id = ""
		return "join"
	if cw.pending_settlement_id != "":
		var sid: String = cw.pending_settlement_id
		cw.pending_settlement_id = ""
		return _settlement_actions(cw, cw.get_settlement(sid))

	var roll: float = _rng.randf()
	if roll < 0.35:
		var s: CampaignSettlement = cw.settlements[_rng.randi_range(0, cw.settlements.size() - 1)]
		cw.order_interact_settlement(s.id)
		_advance(cw, 60.0)
		return "travel_settlement"
	elif roll < 0.55:
		var b: CampaignParty = cw.find_nearest_weak_bandit(cw.player.pos)
		if b != null:
			cw.order_intercept_bandit(b.id)
			_advance(cw, 40.0)
			return "hunt_bandit"
		return "no_bandit"
	elif roll < 0.7:
		var p: Vector2 = cw.player.pos + Vector2(_rng.randf_range(-60, 60), _rng.randf_range(-60, 60))
		cw.order_move_to(p)
		_advance(cw, 20.0)
		return "wander"
	elif roll < 0.8:
		cw.set_waiting_in_camp(true)
		_advance(cw, 15.0)
		cw.set_waiting_in_camp(false)
		return "camp"
	elif roll < 0.86:
		return _upgrade_some(cw)
	elif roll < 0.92:
		return _kingdom_action(cw)
	else:
		# Prisoner recruitment from the field
		if not cw.player.prisoners.is_empty():
			var pr: Dictionary = cw.player.prisoners[_rng.randi_range(0, cw.player.prisoners.size() - 1)]
			var r: Dictionary = cw.recruit_prisoner_troop(String(pr.get("unit_id", "")), _rng.randi_range(1, 6))
			_bump("prisoner_recruit_" + str(bool(r.get("ok", false))))
		return "prisoner_recruit"


func _kingdom_action(cw: CampaignWorld) -> String:
	## Exercises the standing ladder, hostile intercepts, raids, captives & quests.
	var dip: CampaignDiplomacy = cw.diplomacy
	var k: String = dip.kingdoms[_rng.randi_range(0, dip.kingdoms.size() - 1)]
	var r: float = _rng.randf()
	if r < 0.2:
		cw.player.renown = maxi(cw.player.renown, 60)
		var res: Dictionary = cw.sign_mercenary_contract(k)
		_bump("merc_sign_" + str(bool(res.get("ok", false))))
		return "merc_sign"
	elif r < 0.32:
		cw.player.renown = maxi(cw.player.renown, 200)
		cw.change_faction_relation(k, 50)
		if dip.player_status == "mercenary" and dip.player_liege != k:
			cw.end_mercenary_contract()
		var res2: Dictionary = cw.swear_vassal_oath(k)
		_bump("vassal_" + str(bool(res2.get("ok", false))))
		return "vassal"
	elif r < 0.55:
		# Attack the nearest hostile lord / caravan (or force a neutral one now and then)
		var best: CampaignParty = null
		var best_d: float = INF
		for p in cw.lords + cw.caravans:
			if not p.is_active_on_map() or p.is_in_overworld_battle():
				continue
			var d: float = p.pos.distance_to(cw.player.pos)
			if d < best_d:
				best_d = d
				best = p
		if best != null:
			var force: bool = _rng.randf() < 0.3
			var ir: Dictionary = cw.order_intercept_party(best.id, force)
			_bump("intercept_" + str(bool(ir.get("ok", false)) and not bool(ir.get("needs_force", false))))
			_advance(cw, 30.0)
		return "intercept"
	elif r < 0.7:
		for s in cw.settlements:
			if s.kind == "village" and bool(cw.get_raid_check(s.id).get("ok", false)):
				cw.player.pos = cw.terrain.clamp_to_passable(s.pos + Vector2(0.0, 3.0))
				var rr: Dictionary = cw.start_village_raid(s.id)
				_bump("raid_" + str(bool(rr.get("ok", false))))
				return "raid"
		return "no_raid"
	elif r < 0.8:
		if not dip.captive_lords.is_empty():
			if _rng.randf() < 0.5:
				cw.ransom_captive_lord(0)
				_bump("ransom")
			else:
				cw.release_captive_lord(0)
				_bump("release")
		return "captive"
	elif r < 0.9:
		var sids: Array = cw.quests.offers.keys()
		if not sids.is_empty():
			var qr: Dictionary = cw.quests.accept(cw, String(sids[_rng.randi_range(0, sids.size() - 1)]), cw.get_current_day())
			_bump("quest_accept_" + str(bool(qr.get("ok", false))))
		return "quest"
	else:
		if dip.player_status == "mercenary":
			cw.end_mercenary_contract()
		elif dip.player_status == "vassal":
			cw.renounce_vassal()
		return "leave_liege"


func _advance(cw: CampaignWorld, max_real_s: float) -> void:
	var t: float = 0.0
	while t < max_real_s:
		if not cw.is_time_flowing():
			break
		cw.step(0.1)
		t += 0.1
		if cw.pending_encounter_bandit_id != "" or cw.pending_join_battle_id != "" or cw.pending_settlement_id != "":
			break
		if not cw.player.is_moving and not cw.waiting_in_camp and cw.resting_settlement_id == "":
			break


func _upgrade_some(cw: CampaignWorld) -> String:
	for st in cw.player.troops.duplicate():
		var uid: String = String(st.get("unit_id", ""))
		var ups: Array = cw.registry.get_unit(uid).get("upgrade_to", []) as Array
		if ups.is_empty():
			continue
		var r: Dictionary = cw.upgrade_player_troop(uid, String(ups[_rng.randi_range(0, ups.size() - 1)]), _rng.randi_range(1, 10))
		if bool(r.get("ok", false)):
			_bump("upgrade_ok")
			return "upgrade"
	return "upgrade_none"


func _settlement_actions(cw: CampaignWorld, s: CampaignSettlement) -> String:
	if s == null:
		return "settlement_null"
	_bump("visit_" + s.kind)
	var p: CampaignParty = cw.player
	for _k in range(_rng.randi_range(1, 4)):
		var r: float = _rng.randf()
		if s.kind == "village" and r < 0.5:
			cw.recruit_from_village(s.id, _rng.randi_range(1, 8))
			_bump("recruit_village")
		elif s.kind == "town" and r < 0.3 and not s.market_stock.is_empty():
			var keys: Array = s.market_stock.keys()
			cw.buy_item_from_town(s.id, String(keys[_rng.randi_range(0, keys.size() - 1)]), _rng.randi_range(1, 5))
			_bump("buy")
		elif s.kind == "town" and r < 0.5 and not p.inventory.is_empty():
			var ik: Array = p.inventory.keys()
			cw.sell_item_to_town(s.id, String(ik[_rng.randi_range(0, ik.size() - 1)]), _rng.randi_range(1, 5))
			_bump("sell")
		elif s.kind == "town" and r < 0.6 and not s.tavern_mercenaries.is_empty():
			cw.hire_tavern_mercenary(s.id, _rng.randi_range(0, s.tavern_mercenaries.size() - 1), _rng.randi_range(1, 10))
			_bump("merc")
		elif s.kind == "town" and r < 0.68 and not s.tavern_companions.is_empty():
			var h: CampaignHero = s.tavern_companions[0]
			if bool(cw.hire_tavern_companion(s.id, h.id).get("ok", false)):
				_bump("companion_hired")
		elif s.kind == "town" and r < 0.76:
			cw.ransom_all_prisoners_at_town(s.id)
			_bump("ransom")
		elif s.kind == "town" and r < 0.84:
			if cw.active_bounty.is_empty():
				cw.accept_town_bounty(s.id)
			else:
				cw.turn_in_bounty(s.id)
			_bump("bounty")
		elif s.kind == "town" and r < 0.9:
			if bool(cw.start_resting_in_town(s.id).get("ok", false)):
				_bump("rest")
				_advance(cw, 10.0)
				cw.stop_resting()
		elif r < 0.95 and p.heroes.size() > 1 and _rng.randf() < 0.3:
			var hh: CampaignHero = p.heroes[p.heroes.size() - 1]
			if not hh.is_player:
				cw.dismiss_companion(hh.id)
				_bump("dismiss")
	return "settlement_" + s.kind


func _spend_hero_progression(cw: CampaignWorld) -> void:
	## Randomly spends unspent hero attribute/focus points, picks unlocked perks, and rotates roles.
	var living: Array[CampaignHero] = cw.player.get_living_heroes()
	var skills_tbl: Dictionary = cw.skill_data.get("skills", {}) as Dictionary
	for h in living:
		while h.attribute_points > 0:
			var aid: String = SkillSystem.ATTRIBUTE_IDS[_rng.randi_range(0, SkillSystem.ATTRIBUTE_IDS.size() - 1)]
			if h.get_attribute(aid) >= int(cw.skill_rules.get("max_attribute", 10)):
				break
			if bool(cw.spend_hero_attribute_point(h.id, aid).get("ok", false)):
				_bump("spend_attr")
			else:
				break
		while h.focus_points > 0:
			var sid: String = SkillSystem.SKILL_IDS[_rng.randi_range(0, SkillSystem.SKILL_IDS.size() - 1)]
			if h.get_focus(sid) >= int(cw.skill_rules.get("max_focus", 5)):
				break
			if bool(cw.spend_hero_focus_point(h.id, sid).get("ok", false)):
				_bump("spend_focus")
			else:
				break
		for sid in SkillSystem.SKILL_IDS:
			var lv: int = h.get_skill(sid)
			var perks_tbl: Dictionary = (skills_tbl.get(sid, {}) as Dictionary).get("perks", {}) as Dictionary
			for tier in SkillSystem.PERK_TIERS:
				if lv >= tier and h.get_selected_perk(sid, tier).is_empty():
					var opts: Array = perks_tbl.get(str(tier), []) as Array
					if not opts.is_empty():
						var pick: Dictionary = opts[_rng.randi_range(0, opts.size() - 1)] as Dictionary
						var pid: String = String(pick.get("id", ""))
						if not pid.is_empty() and bool(cw.select_hero_perk(h.id, sid, tier, pid).get("ok", false)):
							_bump("select_perk")
	if living.size() > 1 and _rng.randf() < 0.08:
		var roles: Array = SkillSystem.PARTY_ROLE_TO_SKILL.keys()
		var rid: String = String(roles[_rng.randi_range(0, roles.size() - 1)])
		var chosen: CampaignHero = living[_rng.randi_range(0, living.size() - 1)]
		if bool(cw.assign_party_role(rid, chosen.id).get("ok", false)):
			_bump("assign_role")


func _check(cw: CampaignWorld, tag: String) -> void:
	var p: CampaignParty = cw.player
	if p.gold < 0:
		_fails.append("%s gold<0 (%d)" % [tag, p.gold])
	var cap: float = cw.get_player_morale_cap()
	if p.morale < -0.001 or p.morale > cap + 0.001:
		_fails.append("%s morale %.2f outside [0,%.1f]" % [tag, p.morale, cap])
	var seen: Dictionary = {}
	var total: int = 0
	for st in p.troops:
		var uid: String = String(st.get("unit_id", ""))
		var c: int = int(st.get("count", 0))
		var w: int = int(st.get("wounded", 0))
		total += c
		if c <= 0 or w < 0 or w > c or int(st.get("xp", 0)) < 0:
			_fails.append("%s bad stack %s" % [tag, str(st)])
		if cw.registry.get_unit(uid).is_empty():
			_fails.append("%s unknown unit %s" % [tag, uid])
		if seen.has(uid):
			_fails.append("%s duplicate stack %s" % [tag, uid])
		seen[uid] = true
	var limit: int = p.get_party_limit(cw.rules, cw.get_player_modifiers())
	if total + p.heroes.size() > limit + 1 and total > limit:
		_fails.append("%s party %d (+%d heroes) over limit %d" % [tag, total, p.heroes.size(), limit])
	for pr in p.prisoners:
		if int(pr.get("count", 0)) <= 0:
			_fails.append("%s bad prisoner %s" % [tag, str(pr)])
	for k in p.inventory.keys():
		if int(p.inventory[k]) <= 0:
			_fails.append("%s inventory %s=%s" % [tag, str(k), str(p.inventory[k])])
	var hero_ids: Dictionary = {}
	var max_hero_lv: int = int(cw.hero_rules.get("max_level", 30))
	for h in p.heroes:
		hero_ids[h.id] = true
		if h.level < 1 or h.level > max_hero_lv or h.xp < 0 or h.attribute_points < 0 or h.focus_points < 0:
			_fails.append("%s hero %s invalid progression lv=%d xp=%d attr_pts=%d foc_pts=%d" % [tag, h.id, h.level, h.xp, h.attribute_points, h.focus_points])
		for aid in SkillSystem.ATTRIBUTE_IDS:
			var av: int = h.get_attribute(aid)
			if av < 1 or av > 10:
				_fails.append("%s hero %s attr %s=%d out of range" % [tag, h.id, aid, av])
		for sid in SkillSystem.SKILL_IDS:
			var sv: int = h.get_skill(sid)
			var fv: int = h.get_focus(sid)
			if sv < 0 or sv > 100 or fv < 0 or fv > 5 or h.get_skill_xp(sid) < 0.0:
				_fails.append("%s hero %s skill %s invalid (lv=%d foc=%d xp=%.2f)" % [tag, h.id, sid, sv, fv, h.get_skill_xp(sid)])
			for tier in SkillSystem.PERK_TIERS:
				if not h.get_selected_perk(sid, tier).is_empty() and sv < tier:
					_fails.append("%s hero %s selected locked perk %s@%d (lv=%d)" % [tag, h.id, sid, tier, sv])
	if p.heroes.is_empty() or not p.heroes[0].is_player:
		_fails.append("%s player hero missing / not first" % tag)
	for role in p.party_roles.keys():
		var hid: String = String(p.party_roles[role])
		if hid != "" and not hero_ids.has(hid):
			_fails.append("%s role %s -> missing hero %s" % [tag, role, hid])
	for hid2 in p.battle_heroes_pref:
		if not hero_ids.has(hid2):
			_fails.append("%s battle_heroes_pref has missing hero %s" % [tag, hid2])
	if p.battle_commander_hero_id != "" and not hero_ids.has(p.battle_commander_hero_id):
		_fails.append("%s commander missing hero %s" % [tag, p.battle_commander_hero_id])
	for g in p.battle_groups_pref:
		for gu in (g.get("units", []) as Array) if g.has("units") else []:
			pass
	for s in cw.settlements:
		if s.recruits_available < 0:
			_fails.append("%s %s recruits %d" % [tag, s.id, s.recruits_available])
		if s.kind == "village":
			var fort: CampaignSettlement = cw.get_settlement(s.bound_to)
			if fort == null or fort.kind == "village" or s.faction_id != fort.faction_id:
				_fails.append("%s %s has an invalid village binding" % [tag, s.id])
		if s.get_garrison_total() > cw.garrison.capacity(cw, s):
			_fails.append("%s %s garrison over capacity" % [tag, s.id])
		for stack: Dictionary in s.garrison_troops:
			var count: int = int(stack["count"])
			var wounded: int = int(stack["wounded"])
			if count <= 0 or wounded < 0 or wounded > count or int(stack["xp"]) < 0:
				_fails.append("%s %s bad garrison stack %s" % [tag, s.id, str(stack)])
		for mk in s.market_stock.keys():
			if int(s.market_stock[mk]) < 0:
				_fails.append("%s %s stock %s=%d" % [tag, s.id, str(mk), int(s.market_stock[mk])])
	for party in cw.bandits + cw.lords + cw.caravans:
		for st2 in party.troops:
			var c2: int = int(st2.get("count", 0))
			var w2: int = int(st2.get("wounded", 0))
			if c2 <= 0 or w2 < 0 or w2 > c2:
				_fails.append("%s NPC %s bad stack %s" % [tag, party.id, str(st2)])
				break
		if party.gold < 0:
			_fails.append("%s NPC %s gold %d" % [tag, party.id, party.gold])
	# Kingdom / diplomacy invariants
	var dip: CampaignDiplomacy = cw.diplomacy
	for k in dip.kingdoms:
		if dip.count_wars(k) > int(dip.cfg("diplomacy").get("max_wars_per_kingdom", 2)) + 1:
			_fails.append("%s %s fights %d wars" % [tag, k, dip.count_wars(k)])
		if dip.is_at_war(k, k):
			_fails.append("%s %s at war with itself" % [tag, k])
	if dip.player_status != "free" and not dip.is_kingdom(dip.player_liege):
		_fails.append("%s status %s without a valid liege" % [tag, dip.player_status])
	if dip.player_status == "free" and not dip.player_liege.is_empty():
		_fails.append("%s free company keeps liege %s" % [tag, dip.player_liege])
	for sid: String in dip.fief_ids:
		var fief: CampaignSettlement = cw.get_settlement(sid)
		if fief == null or fief.owner_lord_id != p.id or fief.faction_id != dip.player_liege:
			_fails.append("%s invalid player fief %s" % [tag, sid])
	var cap_seen: Dictionary = {}
	for c in dip.captive_lords:
		var lp: CampaignParty = cw.get_lord(String(c.get("party_id", "")))
		if lp == null or lp.is_active_on_map():
			_fails.append("%s captive lord %s is free on the map" % [tag, str(c.get("party_id", ""))])
		if cap_seen.has(String(c.get("party_id", ""))):
			_fails.append("%s captive lord duplicated %s" % [tag, str(c.get("party_id", ""))])
		cap_seen[String(c.get("party_id", ""))] = true
	for l in cw.lords:
		if l.get_primary_lord_hero() == null:
			_fails.append("%s lord %s lost its hero" % [tag, l.id])
	if cw.quests.active.size() > int(cw.quests.rules().get("max_active", 3)):
		_fails.append("%s too many quests %d" % [tag, cw.quests.active.size()])
	for b in cw.bandits:
		if b.kind == "militia" and b.id != cw.pending_encounter_bandit_id:
			_fails.append("%s stray militia %s" % [tag, b.id])
	if not is_finite(p.pos.x) or not is_finite(p.pos.y):
		_fails.append("%s player pos NaN" % tag)
	elif not cw.terrain.is_passable(p.pos.x, p.pos.y):
		_bump("player_on_impassable")


func _check_roundtrip(cw: CampaignWorld, tag: String) -> void:
	var d1: Variant = JSON.parse_string(JSON.stringify(cw.to_dict()))
	var cw2: CampaignWorld = CampaignWorld.new()
	if not cw2.load_from_dict(d1 as Dictionary, cw.registry):
		_fails.append("%s load_from_dict failed" % tag)
		return
	var d2: Variant = JSON.parse_string(JSON.stringify(cw2.to_dict()))
	var diffs: Array[String] = []
	_diff(d1, d2, "", diffs)
	for df in diffs.slice(0, 6):
		_fails.append("%s roundtrip %s" % [tag, df])
	_bump("roundtrip")


func _diff(a: Variant, b: Variant, path: String, out: Array[String]) -> void:
	if out.size() >= 12:
		return
	if a is Dictionary and b is Dictionary:
		var da: Dictionary = a
		var db: Dictionary = b
		for k in da.keys():
			if not db.has(k):
				out.append("%s/%s missing after load (was %s)" % [path, str(k), str(da[k]).left(80)])
			else:
				_diff(da[k], db[k], "%s/%s" % [path, str(k)], out)
		for k2 in db.keys():
			if not da.has(k2):
				out.append("%s/%s added after load" % [path, str(k2)])
	elif a is Array and b is Array:
		var aa: Array = a
		var ab: Array = b
		if aa.size() != ab.size():
			out.append("%s size %d -> %d" % [path, aa.size(), ab.size()])
			return
		for i in range(aa.size()):
			_diff(aa[i], ab[i], "%s[%d]" % [path, i], out)
	elif (a is float or a is int) and (b is float or b is int):
		if absf(float(a) - float(b)) > 0.001 * maxf(1.0, absf(float(a))):
			out.append("%s %s -> %s" % [path, str(a), str(b)])
	elif str(a) != str(b):
		out.append("%s %s -> %s" % [path, str(a).left(80), str(b).left(80)])
