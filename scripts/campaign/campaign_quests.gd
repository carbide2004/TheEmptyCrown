class_name CampaignQuests
extends RefCounted
## Pure headless-safe quest system: Bannerlord-style side quests ("issues") offered by town notables,
## village headmen and kingdom lords, plus the main storyline "空冕：护冕之路".
## Templates and tuning live in data/quests.json. Rewards and side effects go through CampaignWorld.

const DATA_PATH: String = "res://data/quests.json"
const MAX_HISTORY: int = 20

var data: Dictionary = {}
var offers: Dictionary = {} # settlement_id -> quest Dictionary (not yet accepted)
var active: Array[Dictionary] = []
var history: Array[Dictionary] = [] # {"title_zh", "result": "done"|"failed"|"abandoned", "day"}
var next_seq: int = 1
var last_refresh_day: int = -999
var completed_count: int = 0
var main_stage: int = 0
var main_flags: Dictionary = {} # e.g. {"letter": true, "presented_to": "aurelia"}


func load_data() -> bool:
	if not data.is_empty():
		return true
	if not FileAccess.file_exists(DATA_PATH):
		push_error("CampaignQuests: missing %s" % DATA_PATH)
		return false
	var f: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_error("CampaignQuests: invalid JSON in %s" % DATA_PATH)
		return false
	data = parsed as Dictionary
	return true


func reset() -> void:
	offers.clear()
	active.clear()
	history.clear()
	next_seq = 1
	last_refresh_day = -999
	completed_count = 0
	main_stage = 0
	main_flags.clear()


func rules() -> Dictionary:
	return data.get("rules", {}) as Dictionary


func templates() -> Dictionary:
	return data.get("templates", {}) as Dictionary


func main_cfg() -> Dictionary:
	return data.get("main_story", {}) as Dictionary


func main_stages() -> Array:
	return main_cfg().get("stages", []) as Array


func is_main_done() -> bool:
	return main_stage >= main_stages().size()


func get_active(quest_id: String) -> Dictionary:
	for q in active:
		if String(q.get("id", "")) == quest_id:
			return q
	return {}


func get_offer(settlement_id: String) -> Dictionary:
	return offers.get(settlement_id, {}) as Dictionary


# ---------------------------------------------------------------------------
# Offer generation
# ---------------------------------------------------------------------------

func refresh_offers(world: CampaignWorld, day: int, force: bool = false) -> void:
	if not force and day - last_refresh_day < int(rules().get("offer_refresh_days", 5)):
		return
	last_refresh_day = day
	offers.clear()
	for s in world.settlements:
		var chance: float = float(rules().get("offer_chance_%s" % s.kind, 0.5))
		if world.rng.randf() >= chance:
			continue
		var q: Dictionary = _generate_offer(world, s, day)
		if not q.is_empty():
			offers[s.id] = q


func _generate_offer(world: CampaignWorld, s: CampaignSettlement, day: int) -> Dictionary:
	var dip: CampaignDiplomacy = world.diplomacy
	var eligible: Array[String] = []
	for t_id in templates().keys():
		var t: Dictionary = templates()[t_id] as Dictionary
		if not (t.get("giver_kinds", []) as Array).has(s.kind):
			continue
		if bool(t.get("requires_kingdom", false)) and not dip.is_kingdom(s.faction_id):
			continue
		if bool(t.get("requires_liege", false)):
			if dip.player_liege != s.faction_id or dip.get_enemies(s.faction_id).is_empty():
				continue
		if world.is_faction_hostile_to_player(s.faction_id):
			continue
		eligible.append(String(t_id))
	if eligible.is_empty():
		return {}
	var t_id2: String = eligible[world.rng.randi_range(0, eligible.size() - 1)]
	return _build_quest(world, t_id2, s, day)


func _rand_range_arr(world: CampaignWorld, arr_v: Variant, fallback: int) -> int:
	var arr: Array = arr_v as Array if arr_v is Array else []
	if arr.size() >= 2:
		return world.rng.randi_range(int(arr[0]), int(arr[1]))
	return fallback


func _giver_name(s: CampaignSettlement, lord: CampaignParty) -> String:
	if lord != null:
		var lh: CampaignHero = lord.get_primary_lord_hero()
		if lh != null:
			return lh.name_zh
	if s.kind == "town" and not s.notable.is_empty():
		return String(s.notable.get("name_zh", "城中名士"))
	if s.kind == "village":
		return "%s村长" % s.name_zh
	return "%s守将" % s.name_zh


func _build_quest(world: CampaignWorld, t_id: String, s: CampaignSettlement, day: int) -> Dictionary:
	var t: Dictionary = templates()[t_id] as Dictionary
	var giver: CampaignParty = world.find_lord_for_settlement(s) if s.kind == "castle" or t_id.begins_with("lord_") or t_id.begins_with("war_") else null
	var q: Dictionary = {
		"id": "q_%d" % next_seq,
		"type": t_id,
		"giver_settlement_id": s.id,
		"giver_faction_id": s.faction_id,
		"giver_name_zh": _giver_name(s, giver),
		"giver_lord_id": giver.id if giver != null else "",
		"target_settlement_id": s.id,
		"days": int(t.get("days", 10)),
		"deadline_day": 0,
		"progress": 0,
		"qty": 1,
		"reward_gold": 0,
		"reward_renown": int(t.get("reward_renown", 0)),
		"reward_relation": int(t.get("reward_relation", 0)),
	}
	next_seq += 1
	var fill: Dictionary = {"giver": String(q["giver_name_zh"]), "settlement": s.name_zh}
	match t_id:
		"deliver_goods", "village_supplies":
			var items: Array = t.get("items", []) as Array
			if items.is_empty():
				return {}
			var item_id: String = String(items[world.rng.randi_range(0, items.size() - 1)])
			var spec: Dictionary = world.item_catalog.get_item(item_id)
			if spec.is_empty():
				return {}
			var qty: int = _rand_range_arr(world, t.get("qty", [3, 5]), 3)
			q["item_id"] = item_id
			q["qty"] = qty
			q["reward_gold"] = int(round(float(spec.get("base_price", 40)) * float(qty) * float(t.get("reward_price_mult", 1.6))))
			fill["item"] = String(spec.get("name_zh", item_id))
			fill["qty"] = str(qty)
		"bandit_lair":
			q["reward_gold"] = _rand_range_arr(world, t.get("reward_gold", [260, 420]), 300)
			var tmpl: Dictionary = world.pick_bandit_template_for_region(s.faction_id)
			if tmpl.is_empty():
				return {}
			q["bandit_template_id"] = String(tmpl.get("id", ""))
			fill["bandit"] = String(tmpl.get("name_zh", "盗匪"))
		"lord_recruits":
			var qty_r: int = _rand_range_arr(world, t.get("qty", [4, 8]), 5)
			q["qty"] = qty_r
			q["min_tier"] = int(t.get("min_tier", 2))
			q["reward_gold"] = qty_r * int(t.get("reward_gold_per_soldier", 70))
			fill["qty"] = str(qty_r)
			fill["tier"] = "T%d" % int(q["min_tier"])
		"lord_prisoners":
			var qty_p: int = _rand_range_arr(world, t.get("qty", [4, 7]), 5)
			q["qty"] = qty_p
			q["reward_gold"] = qty_p * int(t.get("reward_gold_per_prisoner", 55))
			fill["qty"] = str(qty_p)
		"war_raid", "war_hunt_lord":
			var enemies: Array[String] = world.diplomacy.get_enemies(s.faction_id)
			if enemies.is_empty():
				return {}
			var enemy: String = enemies[world.rng.randi_range(0, enemies.size() - 1)]
			q["enemy_faction_id"] = enemy
			q["qty"] = _rand_range_arr(world, t.get("qty", [1, 2]), 1)
			q["reward_gold"] = _rand_range_arr(world, t.get("reward_gold", [500, 800]), 600)
			fill["enemy"] = String(world.registry.get_faction(enemy).get("name_zh", enemy))
			fill["qty"] = str(int(q["qty"]))
		_:
			return {}
	q["title_zh"] = _fill(String(t.get("title_zh", "委托")), fill)
	q["desc_zh"] = _fill(String(t.get("desc_zh", "")), fill)
	return q


static func _fill(text: String, fill: Dictionary) -> String:
	var out: String = text
	for k in fill.keys():
		out = out.replace("{%s}" % String(k), String(fill[k]))
	return out


# ---------------------------------------------------------------------------
# Accept / turn in / abandon
# ---------------------------------------------------------------------------

func accept(world: CampaignWorld, settlement_id: String, day: int) -> Dictionary:
	var q: Dictionary = get_offer(settlement_id)
	if q.is_empty():
		return {"ok": false, "reason": "这里暂时没有委托"}
	if not _quest_is_valid(world, q):
		offers.erase(settlement_id)
		return {"ok": false, "reason": "局势有变，这项委托已失效"}
	if active.size() >= int(rules().get("max_active", 3)):
		return {"ok": false, "reason": "同时最多接取 %d 个委托" % int(rules().get("max_active", 3))}
	q = q.duplicate(true)
	q["deadline_day"] = day + int(q.get("days", 10))
	q["accepted_day"] = day
	if String(q["type"]) == "bandit_lair":
		var s: CampaignSettlement = world.get_settlement(settlement_id)
		var b: CampaignParty = world.spawn_quest_bandits(String(q.get("bandit_template_id", "")), s, q)
		if b == null:
			return {"ok": false, "reason": "匪帮行踪不明，稍后再来"}
		q["party_id"] = b.id
	offers.erase(settlement_id)
	active.append(q)
	world.hints.notify("quest_accepted", {"title": String(q["title_zh"]), "days": str(int(q["days"]))}, world)
	world._log_event("接取委托「%s」：%s（%d 天内）" % [String(q["title_zh"]), String(q["desc_zh"]), int(q["days"])], "info")
	return {"ok": true, "quest": q}


func abandon(world: CampaignWorld, quest_id: String, day: int) -> Dictionary:
	var q: Dictionary = get_active(quest_id)
	if q.is_empty():
		return {"ok": false, "reason": "没有这个委托"}
	_finish(world, q, "abandoned", day)
	return {"ok": true}


func check_turn_in(world: CampaignWorld, q: Dictionary, settlement_id: String) -> Dictionary:
	## Delivery-style quests are handed in at the giver settlement. Returns {"ok", "reason"}.
	if String(q.get("target_settlement_id", "")) != settlement_id:
		return {"ok": false, "reason": "需要回到 %s 交付" % _settlement_name(world, String(q.get("target_settlement_id", "")))}
	var site: CampaignSettlement = world.get_settlement(settlement_id)
	if site == null or site.faction_id != String(q.get("giver_faction_id", "")) or world.is_faction_hostile_to_player(site.faction_id):
		return {"ok": false, "reason": "原委托方已离开此地，或与你处于敌对状态"}
	var p: CampaignParty = world.player
	match String(q.get("type", "")):
		"deliver_goods", "village_supplies":
			var have: int = p.get_item_count(String(q.get("item_id", "")))
			if have < int(q["qty"]):
				return {"ok": false, "reason": "还差 %d 份" % (int(q["qty"]) - have)}
			return {"ok": true}
		"lord_recruits":
			var n: int = _count_ready_troops_min_tier(world, int(q.get("min_tier", 2)))
			if n < int(q["qty"]):
				return {"ok": false, "reason": "合格老兵 %d/%d" % [n, int(q["qty"])]}
			return {"ok": true}
		"lord_prisoners":
			if p.get_total_prisoners() < int(q["qty"]):
				return {"ok": false, "reason": "俘虏 %d/%d" % [p.get_total_prisoners(), int(q["qty"])]}
			return {"ok": true}
	return {"ok": false, "reason": "这个委托会在达成目标时自动完成"}


func turn_in(world: CampaignWorld, quest_id: String, settlement_id: String, day: int) -> Dictionary:
	var q: Dictionary = get_active(quest_id)
	if q.is_empty():
		return {"ok": false, "reason": "没有这个委托"}
	var chk: Dictionary = check_turn_in(world, q, settlement_id)
	if not bool(chk.get("ok", false)):
		return chk
	var p: CampaignParty = world.player
	match String(q["type"]):
		"deliver_goods", "village_supplies":
			p.remove_item(String(q["item_id"]), int(q["qty"]))
		"lord_recruits":
			_remove_ready_troops_min_tier(world, int(q.get("min_tier", 2)), int(q["qty"]))
		"lord_prisoners":
			_remove_prisoners(p, int(q["qty"]))
	return _finish(world, q, "done", day)


func _finish(world: CampaignWorld, q: Dictionary, result: String, day: int) -> Dictionary:
	for i in range(active.size() - 1, -1, -1):
		if String(active[i].get("id", "")) == String(q.get("id", "")):
			active.remove_at(i)
	var title: String = String(q.get("title_zh", "委托"))
	var fid: String = String(q.get("giver_faction_id", ""))
	var out: Dictionary = {"ok": true, "result": result}
	if result == "done":
		completed_count += 1
		world.lord_relations.note_quest(String(q.get("giver_lord_id", "")))
		var gold: int = int(q.get("reward_gold", 0))
		var ren: int = int(q.get("reward_renown", 0))
		var rel: int = int(q.get("reward_relation", 0))
		world.player.gold += gold
		world.player.renown += ren
		if rel != 0 and not fid.is_empty():
			world.change_faction_relation(fid, rel)
		world._log_event("委托完成「%s」：+%d 第纳尔、声望 +%d%s。" % [
			title, gold, ren, ("、关系 +%d" % rel) if rel > 0 else ""
		], "gold")
		var qtype: String = String(q.get("type", ""))
		world._grant_party_skill_xp("leadership", 10.0 + float(ren) * 0.45)
		if qtype == "deliver_goods":
			world._grant_party_skill_xp("trade", 8.0)
			world._grant_skill_xp_with_log(world.player.get_role_holder("quartermaster"), "steward", 6.0)
		elif qtype == "village_supplies":
			world._grant_skill_xp_with_log(world.player.get_role_holder("quartermaster"), "steward", 8.0)
		else:
			world._grant_party_skill_xp("tactics", 8.0)
		var ph: CampaignHero = world.player.get_player_hero()
		if ph != null and ph.alive:
			var q_lv_up: int = ph.add_xp(45, world.hero_rules)
			if q_lv_up > 0:
				world._log_event("%s 升至 Lv.%d！获得专注点%s（按 C 分配）！" % [
					ph.name_zh, ph.level,
					"与属性点" if ph.attribute_points > 0 else "",
				], "gold")
		out["gold"] = gold
		out["renown"] = ren
	elif result == "failed":
		var pen: int = int(rules().get("fail_relation_penalty", 6))
		if not fid.is_empty():
			world.change_faction_relation(fid, -pen)
		world._log_event("委托失败「%s」：期限已过，关系 -%d。" % [title, pen], "warn")
	elif result == "lapsed":
		world._log_event("局势有变，委托「%s」作废。" % title, "info")
	else:
		world._log_event("放弃了委托「%s」。" % title, "info")
	if not String(q.get("party_id", "")).is_empty() and result != "done":
		world.despawn_quest_party(String(q["party_id"]))
	history.append({"title_zh": title, "result": result, "day": day})
	while history.size() > MAX_HISTORY:
		history.remove_at(0)
	return out


static func _settlement_name(world: CampaignWorld, sid: String) -> String:
	var s: CampaignSettlement = world.get_settlement(sid)
	return s.name_zh if s != null else sid


func _count_ready_troops_min_tier(world: CampaignWorld, min_tier: int) -> int:
	var n: int = 0
	for st in world.player.troops:
		var udef: Dictionary = world.registry.get_unit(String(st.get("unit_id", "")))
		if int(udef.get("tier", 1)) >= min_tier:
			n += maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
	return n


func _remove_ready_troops_min_tier(world: CampaignWorld, min_tier: int, count: int) -> void:
	## Hands over the lowest qualifying tier first.
	var cands: Array[Dictionary] = []
	for st in world.player.troops:
		var uid: String = String(st.get("unit_id", ""))
		var tier: int = int(world.registry.get_unit(uid).get("tier", 1))
		if tier >= min_tier:
			cands.append({"uid": uid, "tier": tier})
	cands.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["tier"]) < int(y["tier"]))
	var left: int = count
	for c in cands:
		if left <= 0:
			break
		var ready: int = world.player.get_ready_count_for(String(c["uid"]))
		left -= world.player.remove_troops(String(c["uid"]), mini(ready, left), true)


static func _remove_prisoners(p: CampaignParty, count: int) -> void:
	var left: int = count
	for i in range(p.prisoners.size() - 1, -1, -1):
		if left <= 0:
			break
		var c: int = int(p.prisoners[i].get("count", 0))
		var take: int = mini(c, left)
		left -= take
		if c - take <= 0:
			p.prisoners.remove_at(i)
		else:
			p.prisoners[i]["count"] = c - take


# ---------------------------------------------------------------------------
# Progress hooks (called by CampaignWorld)
# ---------------------------------------------------------------------------

func cancel_invalid(world: CampaignWorld, day: int) -> void:
	for sid: String in offers.keys():
		if not _quest_is_valid(world, offers[sid] as Dictionary):
			offers.erase(sid)
	for q: Dictionary in active.duplicate():
		if not _quest_is_valid(world, q):
			_finish(world, q, "lapsed", day)


func _quest_is_valid(world: CampaignWorld, quest: Dictionary) -> bool:
	var giver: String = String(quest.get("giver_faction_id", ""))
	var site: CampaignSettlement = world.get_settlement(String(quest.get("giver_settlement_id", quest.get("target_settlement_id", ""))))
	if site == null or site.faction_id != giver or world.is_faction_hostile_to_player(giver):
		return false
	if String(quest.get("type", "")) in ["war_raid", "war_hunt_lord"]:
		return world.diplomacy.player_liege == giver and world.diplomacy.is_at_war(giver, String(quest.get("enemy_faction_id", "")))
	return true


func on_kingdom_extinct(world: CampaignWorld, fid: String, day: int) -> void:
	for sid: String in offers.keys():
		if _references_kingdom(offers[sid] as Dictionary, fid):
			offers.erase(sid)
	for q: Dictionary in active.duplicate():
		if _references_kingdom(q, fid):
			_finish(world, q, "lapsed", day)


func _references_kingdom(quest: Dictionary, fid: String) -> bool:
	return String(quest.get("giver_faction_id", "")) == fid or String(quest.get("enemy_faction_id", "")) == fid


func on_party_defeated(world: CampaignWorld, party_id: String, kind: String, faction_id: String, day: int) -> void:
	for q in active.duplicate():
		match String(q.get("type", "")):
			"bandit_lair":
				if String(q.get("party_id", "")) == party_id:
					if not _quest_is_valid(world, q):
						_finish(world, q, "lapsed", day)
					else:
						_finish(world, q, "done", day)
			"war_hunt_lord":
				if kind == "lord" and faction_id == String(q.get("enemy_faction_id", "")):
					_bump(world, q, day)
	if _current_stage_kind() == "defeat_courier" and party_id == String((main_cfg().get("courier", {}) as Dictionary).get("party_id", "")):
		main_flags["letter"] = true
		advance_main(world, day)


func on_village_raided(world: CampaignWorld, village_faction: String, day: int) -> void:
	for q in active.duplicate():
		if String(q.get("type", "")) == "war_raid" and village_faction == String(q.get("enemy_faction_id", "")):
			_bump(world, q, day)


func _bump(world: CampaignWorld, q: Dictionary, day: int) -> void:
	if not _quest_is_valid(world, q):
		_finish(world, q, "lapsed", day)
		return
	q["progress"] = int(q.get("progress", 0)) + 1
	if int(q["progress"]) >= int(q.get("qty", 1)):
		_finish(world, q, "done", day)
	else:
		world._log_event("委托进度「%s」：%d/%d" % [String(q["title_zh"]), int(q["progress"]), int(q["qty"])], "info")


func on_settlement_entered(world: CampaignWorld, settlement_id: String, day: int) -> void:
	if _current_stage_kind() == "visit" and settlement_id == String(current_stage().get("settlement_id", "")):
		advance_main(world, day)


func daily_tick(world: CampaignWorld, day: int) -> void:
	cancel_invalid(world, day)
	for q in active.duplicate():
		if day > int(q.get("deadline_day", day)):
			_finish(world, q, "failed", day)
		elif String(q.get("type", "")) == "bandit_lair" and world.get_bandit(String(q.get("party_id", ""))) == null:
			# Someone else wiped them out first
			for i in range(active.size() - 1, -1, -1):
				if String(active[i].get("id", "")) == String(q.get("id", "")):
					active.remove_at(i)
			history.append({"title_zh": String(q["title_zh"]), "result": "failed", "day": day})
			world._log_event("委托「%s」：匪帮已被他人剿灭，委托作废。" % String(q["title_zh"]), "info")
	check_main_progress(world, day)
	refresh_offers(world, day)


# ---------------------------------------------------------------------------
# Main storyline
# ---------------------------------------------------------------------------

func current_stage() -> Dictionary:
	var st: Array = main_stages()
	return (st[main_stage] as Dictionary) if main_stage < st.size() else {}


func _current_stage_kind() -> String:
	return String(current_stage().get("kind", ""))


func stage_goal_zh(st: Dictionary) -> String:
	return String(st.get("goal_zh", "")).replace("{renown}", str(int(st.get("renown", 0))))


func check_main_progress(world: CampaignWorld, day: int) -> void:
	var st: Dictionary = current_stage()
	if st.is_empty():
		return
	match String(st.get("kind", "")):
		"renown":
			if world.player.renown >= int(st.get("renown", 50)):
				advance_main(world, day)
		"vassal_renown":
			if world.diplomacy.has_fief_rights() and world.player.renown >= int(st.get("renown", 300)):
				advance_main(world, day)
		"defeat_courier":
			world.ensure_story_courier()


func advance_main(world: CampaignWorld, day: int) -> void:
	var st: Dictionary = current_stage()
	if st.is_empty():
		return
	var ren: int = int(st.get("reward_renown", 0))
	if ren > 0:
		world.player.renown += ren
	var rel_all: int = int(st.get("reward_relation_all", 0))
	if rel_all != 0:
		for k in world.diplomacy.kingdoms:
			if world.diplomacy.is_kingdom(k):
				world.change_faction_relation(k, rel_all)
	world._log_event("【主线·%s】%s" % [String(st.get("title_zh", "")), String(st.get("done_zh", ""))], "gold")
	main_stage += 1
	world.crown.check_ending(world)
	var nxt: Dictionary = current_stage()
	if not nxt.is_empty():
		world._log_event("【主线】新目标：%s" % stage_goal_zh(nxt), "gold")
		check_main_progress(world, day)


func can_present_letter_at(world: CampaignWorld, s: CampaignSettlement) -> bool:
	return _current_stage_kind() == "present" and bool(main_flags.get("letter", false)) \
		and s != null and s.kind == "town" and s.faction_id != CampaignCrown.REALM_ID and world.diplomacy.is_kingdom(s.faction_id) \
		and world.get_kingdom_capital(s.faction_id) == s


func present_letter(world: CampaignWorld, s: CampaignSettlement, day: int) -> Dictionary:
	if not can_present_letter_at(world, s):
		return {"ok": false, "reason": "只能在王国都城呈交密函"}
	var st: Dictionary = current_stage()
	var fid: String = s.faction_id
	main_flags["presented_to"] = fid
	main_flags["letter"] = false
	world.player.gold += int(st.get("reward_gold", 1200))
	world.change_faction_relation(fid, int(st.get("reward_relation", 30)))
	var fname: String = String(world.registry.get_faction(fid).get("name_zh", fid))
	var extra: String = ""
	if fid == "aurelia" and world.diplomacy.is_kingdom("frostmarch"):
		if world.diplomacy.declare_war("aurelia", "frostmarch", day, "密函坐实霜原旧贵族涉案"):
			world.announce_war("aurelia", "frostmarch", "密函坐实霜原旧贵族涉案")
		extra = "奥德里克王拍案而起，誓向霜原讨还血债。"
	elif fid == "frostmarch" and world.diplomacy.is_kingdom("aurelia"):
		world.change_faction_relation("aurelia", -10)
		if world.diplomacy.is_at_war("aurelia", "frostmarch"):
			var res: Dictionary = world.diplomacy.make_peace("aurelia", "frostmarch", day)
			if not res.is_empty():
				world.announce_peace("aurelia", "frostmarch", res)
		extra = "雅罗米尔大公连夜清洗旧贵族，并遣使向奥瑞恩自证清白。"
	else:
		extra = "%s的君主将密函收入密匣——这将成为日后会盟时的筹码。" % fname
	world._log_event("你把密函呈交给%s。%s" % [fname, extra], "gold")
	advance_main(world, day)
	return {"ok": true, "faction_id": fid, "text_zh": extra}


func to_dict() -> Dictionary:
	return {
		"offers": offers.duplicate(true),
		"active": active.duplicate(true),
		"history": history.duplicate(true),
		"next_seq": next_seq,
		"last_refresh_day": last_refresh_day,
		"completed_count": completed_count,
		"main_stage": main_stage,
		"main_flags": main_flags.duplicate(true),
	}


func load_from_dict(d: Dictionary) -> void:
	reset()
	if d.is_empty():
		return
	var od: Dictionary = d.get("offers", {}) as Dictionary
	for k in od.keys():
		if od[k] is Dictionary:
			offers[String(k)] = (od[k] as Dictionary).duplicate(true)
	for q in (d.get("active", []) as Array):
		if q is Dictionary:
			active.append((q as Dictionary).duplicate(true))
	for h in (d.get("history", []) as Array):
		if h is Dictionary:
			history.append((h as Dictionary).duplicate(true))
	next_seq = maxi(1, int(d.get("next_seq", 1)))
	last_refresh_day = int(d.get("last_refresh_day", -999))
	completed_count = maxi(0, int(d.get("completed_count", 0)))
	main_stage = clampi(int(d.get("main_stage", 0)), 0, main_stages().size())
	main_flags = (d.get("main_flags", {}) as Dictionary).duplicate(true)
