class_name CampaignDiplomacy
extends RefCounted
## Pure headless-safe kingdom diplomacy (war / truce / peace), war score, and the player's standing
## ladder (free company -> kingdom mercenary -> sworn vassal), plus captive lords.
## All tuning comes from data/diplomacy.json. CampaignWorld owns one instance and feeds it strengths,
## settlements and the RNG; this class never touches parties directly.

const DATA_PATH: String = "res://data/diplomacy.json"
const MAX_WAR_LOG: int = 40

var data: Dictionary = {}
var kingdoms: Array[String] = [] # includes extinct kingdoms for the historical overview
var extinct_kingdoms: Array[String] = []
var enabled: bool = true # false in the tutorial sandbox

# pair_key -> {"a", "b", "start_day", "score_a", "score_b", "aggressor", "why_zh", "battles"}
var wars: Dictionary = {}
var truces: Dictionary = {} # pair_key -> until_day
var grudges: Dictionary = {} # pair_key -> {"value": float, "why_zh": String}
var borders: Dictionary = {} # pair_key -> int (derived from settlement geography, not saved)
var last_eval_day: int = 0
var opening_war_done: bool = false
var war_log: Array[Dictionary] = [] # {"day", "text", "tone"}

# Player standing
var player_status: String = "free" # "free" | "mercenary" | "vassal" | "king"
var player_liege: String = ""
var contract_until_day: int = 0
var status_since_day: int = 0
var served_days: Dictionary = {} # faction_id -> days served as mercenary/vassal
var merit: int = 0 # unpaid war merit since the last payday
var total_merit: int = 0
var fief_ids: Array[String] = []
var captive_lords: Array[Dictionary] = [] # {"party_id","hero_id","name_zh","faction_id","level","day"}


func load_data() -> bool:
	if not data.is_empty():
		return true
	if not FileAccess.file_exists(DATA_PATH):
		push_error("CampaignDiplomacy: missing %s" % DATA_PATH)
		return false
	var f: FileAccess = FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_error("CampaignDiplomacy: invalid JSON in %s" % DATA_PATH)
		return false
	data = parsed as Dictionary
	kingdoms.clear()
	for k_var in (data.get("kingdoms", []) as Array):
		kingdoms.append(String(k_var))
	return true


func cfg(section: String) -> Dictionary:
	return data.get(section, {}) as Dictionary


func rank_cfg(rank: String) -> Dictionary:
	return (data.get("ranks", {}) as Dictionary).get(rank, {}) as Dictionary


func reset_for_new_campaign() -> void:
	wars.clear()
	truces.clear()
	extinct_kingdoms.clear()
	war_log.clear()
	captive_lords.clear()
	served_days.clear()
	last_eval_day = 0
	opening_war_done = false
	player_status = "free"
	player_liege = ""
	contract_until_day = 0
	status_since_day = 0
	merit = 0
	total_merit = 0
	fief_ids.clear()
	_load_grudges()


func _load_grudges() -> void:
	grudges.clear()
	for g_var in (cfg("diplomacy").get("grudges", []) as Array):
		var g: Dictionary = g_var as Dictionary
		grudges[pair_key(String(g.get("a", "")), String(g.get("b", "")))] = {
			"value": float(g.get("value", 0.0)),
			"why_zh": String(g.get("why_zh", "")),
		}


static func pair_key(a: String, b: String) -> String:
	return ("%s|%s" % [a, b]) if a < b else ("%s|%s" % [b, a])


func is_kingdom(fid: String) -> bool:
	return kingdoms.has(fid) and not is_extinct(fid)


func is_extinct(fid: String) -> bool:
	return extinct_kingdoms.has(fid)


func eliminate_kingdom(fid: String) -> void:
	extinct_kingdoms.append(fid)
	for pair: String in wars.keys():
		if pair.split("|").has(fid):
			wars.erase(pair)
	for pair: String in truces.keys():
		if pair.split("|").has(fid):
			truces.erase(pair)


func is_at_war(a: String, b: String) -> bool:
	if a.is_empty() or b.is_empty() or a == b:
		return false
	return wars.has(pair_key(a, b))


func get_war(a: String, b: String) -> Dictionary:
	return wars.get(pair_key(a, b), {}) as Dictionary


func get_enemies(fid: String) -> Array[String]:
	var out: Array[String] = []
	for k in kingdoms:
		if k != fid and is_at_war(fid, k):
			out.append(k)
	return out


func count_wars(fid: String) -> int:
	return get_enemies(fid).size()


func truce_days_left(a: String, b: String, day: int) -> int:
	return maxi(0, int(truces.get(pair_key(a, b), 0)) - day)


func compute_borders(settlements: Array[CampaignSettlement]) -> void:
	## Two kingdoms share a border when any of their settlements lie within border_distance.
	borders.clear()
	var max_d: float = float(cfg("diplomacy").get("border_distance", 95.0))
	var max_d2: float = max_d * max_d
	for i in range(settlements.size()):
		var si: CampaignSettlement = settlements[i]
		if not is_kingdom(si.faction_id):
			continue
		for j in range(i + 1, settlements.size()):
			var sj: CampaignSettlement = settlements[j]
			if sj.faction_id == si.faction_id or not is_kingdom(sj.faction_id):
				continue
			if si.pos.distance_squared_to(sj.pos) <= max_d2:
				var k: String = pair_key(si.faction_id, sj.faction_id)
				borders[k] = int(borders.get(k, 0)) + 1


func shares_border(a: String, b: String) -> bool:
	return int(borders.get(pair_key(a, b), 0)) > 0


func declare_war(aggressor: String, defender: String, day: int, why_zh: String = "") -> bool:
	if not enabled or not is_kingdom(aggressor) or not is_kingdom(defender) or aggressor == defender:
		return false
	var k: String = pair_key(aggressor, defender)
	if wars.has(k):
		return false
	wars[k] = {
		"a": aggressor, "b": defender, "start_day": day,
		"score_a": 0, "score_b": 0, "aggressor": aggressor, "why_zh": why_zh, "battles": 0,
	}
	truces.erase(k)
	return true


func make_peace(a: String, b: String, day: int) -> Dictionary:
	## Ends a war; the side behind on war score pays tribute. Returns {"payer", "receiver", "tribute"}.
	var terms: Dictionary = get_peace_terms(a, b)
	if terms.is_empty():
		return {}
	store_truce(a, b, day)
	return terms


func store_truce(a: String, b: String, day: int) -> void:
	var k: String = pair_key(a, b)
	wars.erase(k)
	truces[k] = day + int(cfg("diplomacy").get("truce_days", 24))


func get_peace_terms(a: String, b: String) -> Dictionary:
	var w: Dictionary = get_war(a, b)
	if w.is_empty():
		return {}
	var sa: int = int(w.get("score_a", 0))
	var sb: int = int(w.get("score_b", 0))
	var wa: String = String(w.get("a", a))
	var wb: String = String(w.get("b", b))
	var payer: String = wb if sa >= sb else wa
	var receiver: String = wa if payer == wb else wb
	var tribute: int = absi(sa - sb) * int(cfg("diplomacy").get("tribute_per_score_point", 6))
	return {"payer": payer, "receiver": receiver, "tribute": tribute}


func propose_royal_peace(other: String, day: int, treasury: int) -> Dictionary:
	if player_status != "king" or other == player_liege or not is_kingdom(other):
		return {"ok": false, "reason_zh": "无法向该势力提出外交决定。"}
	var war: Dictionary = get_war(player_liege, other)
	if war.is_empty():
		return {"ok": false, "reason_zh": "双方目前并未交战。"}
	var dc: Dictionary = cfg("diplomacy")
	var days_left: int = int(war["start_day"]) + int(dc["min_war_days"]) - day
	if days_left > 0:
		return {"ok": false, "reason_zh": "对方拒绝停战，至少再交战 %d 天。" % days_left}
	var behind: int = maxi(0, get_score_for(other, player_liege) - get_score_for(player_liege, other))
	var tribute: int = int(dc["royal_peace_base_tribute"]) + behind * int(dc["tribute_per_score_point"])
	if treasury < tribute:
		return {"ok": false, "tribute": tribute, "reason_zh": "缔结和约需要支付 %d 第纳尔赔款。" % tribute}
	return {"ok": true, "payer": player_liege, "receiver": other, "tribute": tribute,
		"reason_zh": "支付 %d 第纳尔，双方停战 %d 天。" % [tribute, int(dc["truce_days"])]}


func add_war_score(winner_fid: String, loser_fid: String, points: int) -> void:
	var k: String = pair_key(winner_fid, loser_fid)
	if not wars.has(k) or points <= 0:
		return
	var w: Dictionary = wars[k] as Dictionary
	if String(w.get("a", "")) == winner_fid:
		w["score_a"] = int(w.get("score_a", 0)) + points
	else:
		w["score_b"] = int(w.get("score_b", 0)) + points
	w["battles"] = int(w.get("battles", 0)) + 1
	wars[k] = w


func get_score_for(fid: String, other: String) -> int:
	var w: Dictionary = get_war(fid, other)
	if w.is_empty():
		return 0
	return int(w.get("score_a", 0)) if String(w.get("a", "")) == fid else int(w.get("score_b", 0))


func evaluate(rng: RandomNumberGenerator, day: int, strengths: Dictionary) -> Array[Dictionary]:
	## Periodic war / peace decisions. Returns events {"kind": "war"|"peace", "a", "b", ...} for the world to log.
	var events: Array[Dictionary] = []
	if not enabled:
		return events
	var dc: Dictionary = cfg("diplomacy")
	var op: Dictionary = dc.get("opening_war", {}) as Dictionary
	if not opening_war_done and not op.is_empty() and day >= int(op.get("day", 2)):
		opening_war_done = true
		var oa: String = String(op.get("a", ""))
		var ob: String = String(op.get("b", ""))
		if declare_war(oa, ob, day, String(op.get("why_zh", ""))):
			events.append({"kind": "war", "a": oa, "b": ob, "why_zh": String(op.get("why_zh", ""))})
	if day < int(dc.get("first_eval_day", 4)):
		return events
	if day - last_eval_day < int(dc.get("eval_interval_days", 3)):
		return events
	last_eval_day = day

	# 1. Peace talks for long or lopsided wars
	for k in wars.keys().duplicate():
		var w: Dictionary = wars[k] as Dictionary
		if player_status == "king" and player_liege in [w["a"], w["b"]]:
			continue
		var days_at_war: int = day - int(w.get("start_day", day))
		if days_at_war < int(dc.get("min_war_days", 18)):
			continue
		var gap: int = absi(int(w.get("score_a", 0)) - int(w.get("score_b", 0)))
		var p_peace: float = float(dc.get("base_peace_chance", 0.025)) \
			+ float(days_at_war) * float(dc.get("peace_chance_per_war_day", 0.0035)) \
			+ float(gap) * float(dc.get("peace_chance_per_score_gap", 0.0025))
		if rng.randf() < clampf(p_peace, 0.0, 0.85):
			var res: Dictionary = make_peace(String(w["a"]), String(w["b"]), day)
			if not res.is_empty():
				res["kind"] = "peace"
				res["a"] = String(w["a"])
				res["b"] = String(w["b"])
				res["days"] = days_at_war
				events.append(res)

	# 2. New wars along borders, driven by old grudges and relative strength
	var max_wars: int = int(dc.get("max_wars_per_kingdom", 2))
	var cap: float = float(dc.get("strength_ratio_cap", 1.8))
	for i in range(kingdoms.size()):
		for j in range(i + 1, kingdoms.size()):
			var a: String = kingdoms[i]
			var b: String = kingdoms[j]
			if not is_kingdom(a) or not is_kingdom(b):
				continue
			var k2: String = pair_key(a, b)
			if wars.has(k2) or int(truces.get(k2, 0)) > day or not shares_border(a, b):
				continue
			if count_wars(a) >= max_wars or count_wars(b) >= max_wars:
				continue
			var str_a: float = maxf(1.0, float(strengths.get(a, 1.0)))
			var str_b: float = maxf(1.0, float(strengths.get(b, 1.0)))
			var aggressor: String = a if str_a >= str_b else b
			var defender: String = b if aggressor == a else a
			if player_status == "king" and aggressor == player_liege:
				continue
			var ratio: float = clampf(maxf(str_a, str_b) / minf(str_a, str_b), 1.0, cap)
			var g: Dictionary = grudges.get(k2, {}) as Dictionary
			var grudge_v: float = float(g.get("value", 0.0))
			var p_war: float = (float(dc.get("base_war_chance", 0.035)) + grudge_v * float(dc.get("grudge_war_weight", 0.0016))) * sqrt(ratio)
			p_war *= pow(0.45, float(count_wars(aggressor)))
			if rng.randf() < p_war:
				var why: String = String(g.get("why_zh", ""))
				if why.is_empty():
					why = "边境摩擦"
				if declare_war(aggressor, defender, day, why):
					events.append({"kind": "war", "a": aggressor, "b": defender, "why_zh": why})
	return events


func log_event(day: int, text: String, tone: String = "info") -> void:
	war_log.append({"day": day, "text": text, "tone": tone})
	while war_log.size() > MAX_WAR_LOG:
		war_log.remove_at(0)


# ---------------------------------------------------------------------------
# Player standing
# ---------------------------------------------------------------------------

func is_faction_hostile_to_player(fid: String, relation: int, day: int) -> bool:
	if fid.is_empty():
		return false
	if not player_liege.is_empty():
		if fid == player_liege:
			return false
		if is_at_war(player_liege, fid):
			return true
		if player_status == "king" and truce_days_left(player_liege, fid, day) > 0:
			return false
	return relation <= int(cfg("player_hostility").get("hostile_relation", -30))


func is_lord_captive(party_id: String) -> bool:
	for c in captive_lords:
		if String(c.get("party_id", "")) == party_id:
			return true
	return false


func get_status_label_zh(registry: DataRegistry) -> String:
	if player_status == "free" or player_liege.is_empty():
		return "自由佣兵团"
	var fname: String = String(registry.get_faction(player_liege).get("name_zh", player_liege))
	if player_status == "king":
		return "%s君主" % fname
	return "%s%s" % [fname, "封臣" if player_status == "vassal" else "雇佣兵"]


func has_fief_rights() -> bool:
	return player_status in ["vassal", "king"]


func set_status(status: String, liege: String, day: int) -> void:
	player_status = status
	player_liege = liege if status != "free" else ""
	status_since_day = day
	if status == "free":
		contract_until_day = 0
		fief_ids.clear()
		merit = 0


func add_fief(settlement_id: String) -> void:
	if not settlement_id.is_empty() and not fief_ids.has(settlement_id):
		fief_ids.append(settlement_id)


func to_dict() -> Dictionary:
	return {
		"wars": wars.duplicate(true),
		"truces": truces.duplicate(true),
		"extinct_kingdoms": extinct_kingdoms.duplicate(),
		"last_eval_day": last_eval_day,
		"opening_war_done": opening_war_done,
		"war_log": war_log.duplicate(true),
		"player_status": player_status,
		"player_liege": player_liege,
		"contract_until_day": contract_until_day,
		"status_since_day": status_since_day,
		"served_days": served_days.duplicate(true),
		"merit": merit,
		"total_merit": total_merit,
		"fief_ids": fief_ids.duplicate(),
		"captive_lords": captive_lords.duplicate(true),
	}


func load_from_dict(d: Dictionary) -> void:
	reset_for_new_campaign()
	if d.is_empty():
		return
	for fid: String in (d.get("extinct_kingdoms", []) as Array):
		if kingdoms.has(fid):
			extinct_kingdoms.append(fid)
	for k in (d.get("wars", {}) as Dictionary).keys():
		var w: Dictionary = (d["wars"] as Dictionary)[k] as Dictionary
		var a: String = String(w.get("a", ""))
		var b: String = String(w.get("b", ""))
		if is_kingdom(a) and is_kingdom(b) and a != b:
			wars[pair_key(a, b)] = {
				"a": a, "b": b, "start_day": int(w.get("start_day", 0)),
				"score_a": int(w.get("score_a", 0)), "score_b": int(w.get("score_b", 0)),
				"aggressor": String(w.get("aggressor", a)), "why_zh": String(w.get("why_zh", "")),
				"battles": int(w.get("battles", 0)),
			}
	for key: String in (d.get("truces", {}) as Dictionary):
		var pair: PackedStringArray = key.split("|")
		if pair.size() == 2 and is_kingdom(pair[0]) and is_kingdom(pair[1]):
			truces[key] = int((d["truces"] as Dictionary)[key])
	last_eval_day = int(d.get("last_eval_day", 0))
	opening_war_done = bool(d.get("opening_war_done", false))
	for e in (d.get("war_log", []) as Array):
		if e is Dictionary:
			war_log.append((e as Dictionary).duplicate(true))
	player_status = String(d.get("player_status", "free"))
	if not ["free", "mercenary", "vassal", "king"].has(player_status):
		player_status = "free"
	player_liege = String(d.get("player_liege", ""))
	if player_status == "free" or not is_kingdom(player_liege):
		player_status = "free"
		player_liege = ""
	contract_until_day = int(d.get("contract_until_day", 0))
	status_since_day = int(d.get("status_since_day", 0))
	for k3 in (d.get("served_days", {}) as Dictionary).keys():
		served_days[String(k3)] = int((d["served_days"] as Dictionary)[k3])
	merit = maxi(0, int(d.get("merit", 0)))
	total_merit = maxi(0, int(d.get("total_merit", 0)))
	if has_fief_rights():
		for sid: String in (d.get("fief_ids", [String(d.get("fief_settlement_id", ""))]) as Array):
			add_fief(sid)
	for c in (d.get("captive_lords", []) as Array):
		if c is Dictionary:
			captive_lords.append((c as Dictionary).duplicate(true))
