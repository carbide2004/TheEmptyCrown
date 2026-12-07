class_name CampaignGarrison
extends RefCounted
## Fort rosters, reinforcement, payroll, and transfers between a visiting player and the garrison.


const GRANARY_FOOD_PRIORITY: Array[String] = [
	"grain",
	"bread",
	"smoked_fish",
	"cheese",
	"dates",
	"dried_meat",
	"cured_venison",
	"olive_oil",
	"honey_oats",
]
const DUNGEON_LORD_DAILY_ESCAPE_CHANCE: float = 0.04


func init_garrisons(world: CampaignWorld) -> void:
	for settlement in world.settlements:
		init_garrison(world, settlement)


func init_garrison(world: CampaignWorld, settlement: CampaignSettlement) -> void:
	var sizes: Dictionary = _rules(world)["initial"] as Dictionary
	if not sizes.has(settlement.kind):
		return
	var initial: Array = sizes[settlement.kind] as Array
	# Generate missing legacy rosters without advancing the world's random stream.
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = world.world_seed + settlement.id.hash()
	settlement.garrison_troops.clear()
	_add_recruits(world, settlement, rng.randi_range(int(initial[0]), int(initial[1])), rng)
	init_granary(world, settlement, 1.0)


func reseed(world: CampaignWorld, settlement: CampaignSettlement, count: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world.world_seed, settlement.id, settlement.faction_id])
	settlement.garrison_troops.clear()
	settlement.garrison_last_weekly_wage = 0
	_add_recruits(world, settlement, count, rng)
	init_granary(world, settlement, 0.55)


func capacity(world: CampaignWorld, settlement: CampaignSettlement) -> int:
	var base: int = int((_rules(world)["cap"] as Dictionary).get(settlement.kind, 0))
	return base + int(world.fief_economy.building_effect(settlement, "garrison_cap")) if base > 0 else 0


func prisoner_capacity(world: CampaignWorld, settlement: CampaignSettlement) -> int:
	if settlement == null:
		return 0
	var p_caps: Dictionary = _rules(world).get("prisoner_cap", {"town": 90, "castle": 50}) as Dictionary
	return maxi(0, int(p_caps.get(settlement.kind, 0)))


func init_granary(world: CampaignWorld, settlement: CampaignSettlement, fill_ratio: float = 1.0) -> void:
	if settlement == null or capacity(world, settlement) <= 0:
		if settlement != null:
			settlement.food_store = 0.0
			settlement.food_store_max = 0.0
		return
	var max_store: float = _compute_granary_max(world, settlement)
	settlement.food_store_max = max_store
	settlement.food_store = clampf(max_store * fill_ratio, 0.0, max_store)


func ensure_granary(world: CampaignWorld, settlement: CampaignSettlement) -> void:
	if settlement == null or capacity(world, settlement) <= 0:
		return
	var expected_max: float = _compute_granary_max(world, settlement)
	if settlement.food_store_max <= 0.01:
		settlement.food_store_max = expected_max
		settlement.food_store = expected_max
	else:
		settlement.food_store_max = expected_max
		settlement.food_store = clampf(settlement.food_store, 0.0, settlement.food_store_max)


func get_daily_garrison_food_need(world: CampaignWorld, settlement: CampaignSettlement) -> float:
	if settlement == null or capacity(world, settlement) <= 0:
		return 0.0
	var per_man: float = float(world.rules.get("food_per_soldier_per_day", 0.22))
	var scfg: Dictionary = _siege_rules(world)
	var food_mult: float = float(scfg.get("garrison_food_mult", 0.45))
	return maxf(0.5, float(settlement.get_garrison_total()) * per_man * food_mult)


func get_granary_days(world: CampaignWorld, settlement: CampaignSettlement) -> float:
	if settlement == null or capacity(world, settlement) <= 0:
		return 0.0
	ensure_granary(world, settlement)
	var daily: float = get_daily_garrison_food_need(world, settlement)
	if daily <= 0.001:
		return 99.0
	return settlement.food_store / daily


func daily_tick(world: CampaignWorld, day: int) -> void:
	var cfg: Dictionary = _rules(world)
	var regen: Dictionary = cfg["daily_regen"] as Dictionary
	var heal_ratio: float = float(cfg["daily_heal_ratio"])
	var regen_ratio: float = float(cfg["regen_cap_ratio"])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world.world_seed, day])
	for settlement in world.settlements:
		var cap: int = capacity(world, settlement)
		for stack in settlement.garrison_troops:
			var wounded: int = int(stack["wounded"])
			stack["wounded"] = wounded - ceili(float(wounded) * heal_ratio)
		if cap > 0:
			ensure_granary(world, settlement)
			var daily_need: float = get_daily_garrison_food_need(world, settlement)
			var besieged: bool = world.sieges.blocks_reinforcement(settlement.id)
			settlement.food_store = maxf(0.0, settlement.food_store - daily_need)
			if not besieged:
				_refill_granary_daily(world, settlement, daily_need)
			_tick_dungeon_escapes(world, settlement, rng)
		if world.sieges.blocks_reinforcement(settlement.id):
			continue
		var room: int = floori(float(cap) * regen_ratio) - settlement.get_garrison_total()
		if room <= 0:
			continue
		if world.player != null and settlement.owner_lord_id == world.player.id:
			_add_player_paid_recruits(world, settlement, room, cfg)
		else:
			var count: int = mini(room, int(regen.get(settlement.kind, 0)))
			if count > 0:
				_add_recruits(world, settlement, count, rng)


func weekly_wage(world: CampaignWorld, settlement: CampaignSettlement) -> int:
	var total: int = 0
	for stack in settlement.garrison_troops:
		var unit: Dictionary = world.registry.get_unit(String(stack["unit_id"]))
		total += CampaignParty.get_unit_weekly_wage(unit, world.rules) * int(stack["count"])
	return roundi(float(total) * float(_rules(world)["wage_mult"]))


func player_weekly_wage(world: CampaignWorld) -> int:
	var player_wage: int = 0
	for settlement in world.settlements:
		if settlement.owner_lord_id == world.player.id:
			player_wage += weekly_wage(world, settlement)
	return player_wage


func record_weekly_payroll(world: CampaignWorld) -> void:
	for settlement in world.settlements:
		if capacity(world, settlement) > 0:
			settlement.garrison_last_weekly_wage = weekly_wage(world, settlement)


func transfer_check(world: CampaignWorld, settlement: CampaignSettlement) -> Dictionary:
	if settlement == null or capacity(world, settlement) <= 0:
		return _denied("这里没有驻军。")
	if world.player == null:
		return _denied("战团尚未成立。")
	if settlement.owner_lord_id != world.player.id:
		return _denied("只能在自己直辖的城镇或城堡存取驻军。")
	if not world._is_directly_reachable(world.player.pos, settlement.pos, float(world.rules["settlement_interact_radius"])):
		return _denied("到达据点后才能存取驻军。")
	return {"ok": true, "reason_zh": ""}


func deposit(world: CampaignWorld, settlement_id: String, unit_id: String, count: int) -> Dictionary:
	return _transfer(world, world.get_settlement(settlement_id), unit_id, count, true)


func withdraw(world: CampaignWorld, settlement_id: String, unit_id: String, count: int) -> Dictionary:
	return _transfer(world, world.get_settlement(settlement_id), unit_id, count, false)


func deposit_prisoner(world: CampaignWorld, settlement_id: String, unit_id: String, count: int) -> Dictionary:
	var settlement: CampaignSettlement = world.get_settlement(settlement_id)
	var check: Dictionary = transfer_check(world, settlement)
	if not bool(check["ok"]):
		return check
	var cap: int = prisoner_capacity(world, settlement)
	if cap <= 0:
		return _denied("这里没有地牢。")
	if count <= 0:
		return _denied("转移俘虏数量无效。")
	var avail: int = 0
	for pr in world.player.prisoners:
		if String(pr.get("unit_id", "")) == unit_id:
			avail = int(pr.get("count", 0))
			break
	if count > avail:
		return _denied("随军该兵种俘虏不足。")
	if settlement.get_prisoner_total() + count > cap:
		return _denied("地牢空间不足。")
	var removed: int = world.player.remove_prisoners(unit_id, count)
	var added: int = settlement.add_dungeon_prisoners(unit_id, removed, cap)
	return {"ok": true, "reason_zh": "", "count": added}


func withdraw_prisoner(world: CampaignWorld, settlement_id: String, unit_id: String, count: int) -> Dictionary:
	var settlement: CampaignSettlement = world.get_settlement(settlement_id)
	var check: Dictionary = transfer_check(world, settlement)
	if not bool(check["ok"]):
		return check
	if count <= 0:
		return _denied("提取俘虏数量无效。")
	var avail: int = 0
	for pr in settlement.garrison_prisoners:
		if String(pr.get("unit_id", "")) == unit_id:
			avail = int(pr.get("count", 0))
			break
	if count > avail:
		return _denied("地牢中该兵种俘虏不足。")
	var p_limit: int = world.player.get_prisoner_limit(world.rules, world.get_player_modifiers())
	if world.player.get_total_prisoners() + count > p_limit:
		return _denied("战团俘虏押解上限不足。")
	var removed: int = settlement.remove_dungeon_prisoners(unit_id, count)
	var added: int = world.player.add_prisoners(unit_id, removed, p_limit)
	return {"ok": true, "reason_zh": "", "count": added}


func deposit_captive_lord(world: CampaignWorld, settlement_id: String, captive_idx: int) -> Dictionary:
	var settlement: CampaignSettlement = world.get_settlement(settlement_id)
	var check: Dictionary = transfer_check(world, settlement)
	if not bool(check["ok"]):
		return check
	if prisoner_capacity(world, settlement) <= 0:
		return _denied("这里没有地牢。")
	if captive_idx < 0 or captive_idx >= world.diplomacy.captive_lords.size():
		return _denied("找不到该被俘领主。")
	var c: Dictionary = world.diplomacy.captive_lords[captive_idx]
	world.diplomacy.captive_lords.remove_at(captive_idx)
	settlement.add_dungeon_lord({
		"lord_id": String(c.get("party_id", "")),
		"name_zh": String(c.get("name_zh", "领主")),
		"faction_id": String(c.get("faction_id", "")),
		"level": int(c.get("level", 1)),
		"day": int(c.get("day", world.get_current_day())),
	})
	world._log_event("已将俘虏领主 %s 关押至%s地牢。" % [String(c.get("name_zh", "领主")), settlement.name_zh], "info")
	return {"ok": true, "reason_zh": ""}


func withdraw_captive_lord(world: CampaignWorld, settlement_id: String, lord_id: String) -> Dictionary:
	var settlement: CampaignSettlement = world.get_settlement(settlement_id)
	var check: Dictionary = transfer_check(world, settlement)
	if not bool(check["ok"]):
		return check
	var removed: Dictionary = settlement.remove_dungeon_lord(lord_id)
	if removed.is_empty():
		return _denied("地牢中没有该领主。")
	var lord: CampaignParty = world.get_lord(lord_id)
	var lh: CampaignHero = lord.get_primary_lord_hero() if lord != null else null
	world.diplomacy.captive_lords.append({
		"party_id": lord_id,
		"hero_id": lh.id if lh != null else "",
		"name_zh": String(removed.get("name_zh", lord_id)),
		"faction_id": String(removed.get("faction_id", "")),
		"level": int(removed.get("level", 1)),
		"day": int(removed.get("day", world.get_current_day())),
	})
	return {"ok": true, "reason_zh": ""}


func transfer_npc_prisoners(world: CampaignWorld, party: CampaignParty, settlement: CampaignSettlement) -> int:
	if party == null or settlement == null or party.faction_id != settlement.faction_id:
		return 0
	var cap: int = prisoner_capacity(world, settlement)
	if cap <= 0 or party.prisoners.is_empty():
		return 0
	var ransom_tbl: Dictionary = world.rules.get("ransom_by_tier", {}) as Dictionary
	var deposited_total: int = 0
	var gold_earned: int = 0
	for pr in party.prisoners.duplicate(true):
		var uid: String = String(pr.get("unit_id", ""))
		var cnt: int = int(pr.get("count", 0))
		if uid.is_empty() or cnt <= 0:
			continue
		var udef: Dictionary = world.registry.get_unit(uid)
		var tier_k: String = str(int(udef.get("tier", 1)))
		var ransom_u: int = int(ransom_tbl.get(tier_k, 35))
		var deposited: int = settlement.add_dungeon_prisoners(uid, cnt, cap)
		if deposited > 0:
			party.remove_prisoners(uid, deposited)
			deposited_total += deposited
			gold_earned += maxi(1, int(round(float(ransom_u) * 0.65))) * deposited
		var excess: int = cnt - deposited
		if excess > 0 and settlement.kind == "town":
			party.remove_prisoners(uid, excess)
			gold_earned += maxi(1, int(round(float(ransom_u) * 0.50))) * excess
	if gold_earned > 0:
		party.gold += gold_earned
	return deposited_total


func liberate_dungeon(world: CampaignWorld, settlement: CampaignSettlement, victor_faction: String, victor_is_player: bool) -> Dictionary:
	var freed_troops: int = 0
	var recruited_troops: int = 0
	var freed_lords: Array[String] = []
	if settlement == null:
		return {"freed_troops": 0, "recruited_troops": 0, "freed_lords": freed_lords}
	var stacks: Array[Dictionary] = settlement.garrison_prisoners.duplicate(true)
	var captives: Array[Dictionary] = settlement.dungeon_lords.duplicate(true)
	settlement.garrison_prisoners.clear()
	settlement.dungeon_lords.clear()

	if victor_is_player and world.player != null:
		var p_limit: int = world.player.get_party_limit(world.rules, world.get_player_modifiers())
		for pr in stacks:
			var uid: String = String(pr.get("unit_id", ""))
			var cnt: int = int(pr.get("count", 0))
			if uid.is_empty() or cnt <= 0:
				continue
			freed_troops += cnt
			var room: int = maxi(0, p_limit - world.player.get_total_troops())
			var take: int = mini(cnt, room)
			if take > 0:
				world.player.add_troops(uid, take)
				recruited_troops += take
	else:
		var owner_lord: CampaignParty = world.get_lord(settlement.owner_lord_id)
		var g_cap: int = capacity(world, settlement)
		for pr in stacks:
			var uid: String = String(pr.get("unit_id", ""))
			var cnt: int = int(pr.get("count", 0))
			if uid.is_empty() or cnt <= 0:
				continue
			freed_troops += cnt
			var portion: int = maxi(1, int(round(float(cnt) * 0.5)))
			if owner_lord != null and owner_lord.faction_id == victor_faction and owner_lord.is_active_on_map():
				var lord_room: int = maxi(0, owner_lord.target_troop_count - owner_lord.get_total_troops())
				var to_lord: int = mini(portion, lord_room)
				if to_lord > 0:
					owner_lord.add_troops(uid, to_lord)
					portion -= to_lord
					recruited_troops += to_lord
			if portion > 0 and g_cap > 0:
				var g_room: int = maxi(0, g_cap - settlement.get_garrison_total())
				var to_garrison: int = mini(portion, g_room)
				if to_garrison > 0:
					CampaignParty.add_to_troop_stacks(settlement.garrison_troops, uid, to_garrison)
					recruited_troops += to_garrison

	for entry in captives:
		var lid: String = String(entry.get("lord_id", ""))
		var lname: String = String(entry.get("name_zh", lid))
		var lfid: String = String(entry.get("faction_id", ""))
		freed_lords.append(lname)
		var lord: CampaignParty = world.get_lord(lid)
		if lord != null and lord.ai_state != "exile":
			if lord.respawn_timer_hours > 0.0:
				lord.respawn_timer_hours = minf(lord.respawn_timer_hours, 12.0)
			elif lord.get_total_troops() <= 0:
				lord.respawn_timer_hours = 12.0
		if victor_is_player:
			if not world.is_faction_hostile_to_player(lfid):
				world.lord_relations.change_relation(lid, 15)
				world._log_event("★ 破狱解救！你释放了被囚于%s地牢的 %s，情谊大增（领主关系 +15）！" % [settlement.name_zh, lname], "gold")
			else:
				world._log_event("攻克%s地牢，释放了敌方囚犯 %s。" % [settlement.name_zh, lname], "info")
	if victor_is_player and freed_troops > 0:
		world._log_event("攻克%s地牢，解救了 %d 名被囚士兵（%d 名编入战团）！" % [settlement.name_zh, freed_troops, recruited_troops], "good")
	return {
		"freed_troops": freed_troops,
		"recruited_troops": recruited_troops,
		"freed_lords": freed_lords,
	}


func is_lord_in_any_dungeon(world: CampaignWorld, lord_id: String) -> bool:
	if lord_id.is_empty():
		return false
	for settlement in world.settlements:
		for entry in settlement.dungeon_lords:
			if String(entry.get("lord_id", "")) == lord_id:
				return true
	return false


func release_dungeon_lords_on_peace(world: CampaignWorld, faction_a: String, faction_b: String) -> int:
	var released: int = 0
	for settlement in world.settlements:
		if settlement.dungeon_lords.is_empty():
			continue
		var partner: String = ""
		if settlement.faction_id == faction_a:
			partner = faction_b
		elif settlement.faction_id == faction_b:
			partner = faction_a
		else:
			continue
		for i in range(settlement.dungeon_lords.size() - 1, -1, -1):
			var entry: Dictionary = settlement.dungeon_lords[i]
			if String(entry.get("faction_id", "")) != partner:
				continue
			settlement.dungeon_lords.remove_at(i)
			released += 1
			var lid: String = String(entry.get("lord_id", ""))
			var lname: String = String(entry.get("name_zh", lid))
			var lord: CampaignParty = world.get_lord(lid)
			if lord != null and lord.ai_state != "exile":
				lord.respawn_timer_hours = minf(lord.respawn_timer_hours, 12.0) if lord.respawn_timer_hours > 0.0 else 12.0
			world._log_event("和约生效：%s 从%s地牢获释归国。" % [lname, settlement.name_zh], "info")
	return released


func can_inspect(world: CampaignWorld, settlement: CampaignSettlement) -> bool:
	return capacity(world, settlement) > 0 and not world.is_faction_hostile_to_player(settlement.faction_id)


func can_estimate_exact(world: CampaignWorld, settlement: CampaignSettlement) -> bool:
	if capacity(world, settlement) <= 0:
		return false
	var scout: CampaignHero = world.player.get_role_holder("scout") if world.player != null else null
	var cfg: Dictionary = _rules(world)
	return can_inspect(world, settlement) or (scout != null and scout.get_skill("scouting") >= int(cfg["intel_scouting_min"]))


func intel_text(world: CampaignWorld, settlement: CampaignSettlement) -> String:
	var cap: int = capacity(world, settlement)
	if cap <= 0:
		return ""
	var count: int = settlement.get_garrison_total()
	var cfg: Dictionary = _rules(world)
	if can_estimate_exact(world, settlement):
		return "驻军 约 %d 人" % count
	var ratio: float = float(count) / float(cap)
	var bands: Array = cfg["intel_tier_ratios"] as Array
	return "驻军：" + ("少" if ratio < float(bands[0]) else ("中" if ratio < float(bands[1]) else "多"))


func _transfer(world: CampaignWorld, settlement: CampaignSettlement, unit_id: String, count: int, is_deposit: bool) -> Dictionary:
	var check: Dictionary = transfer_check(world, settlement)
	if not bool(check["ok"]):
		return check
	var source: Array[Dictionary] = world.player.troops if is_deposit else settlement.garrison_troops
	var target: Array[Dictionary] = settlement.garrison_troops if is_deposit else world.player.troops
	var stack: Dictionary = CampaignParty.find_troop_stack(source, unit_id)
	var available: int = int(stack.get("count", 0))
	if count <= 0 or count > available:
		return _denied("可转移的该兵种人数不足。")
	if is_deposit and settlement.get_garrison_total() + count > capacity(world, settlement):
		return _denied("驻军空间不足。")
	if not is_deposit and world.player.get_total_troops() + count > world.player.get_party_limit(world.rules, world.get_player_modifiers()):
		return _denied("战团空间不足。")
	var wounded: int = mini(count, int(stack["wounded"]))
	var old_xp: int = maxi(0, int(stack["xp"]))
	var xp: int = floori(float(old_xp) * float(count) / float(available))
	CampaignParty.remove_from_troop_stacks(source, unit_id, count)
	if available > count:
		var remaining_stack: Dictionary = CampaignParty.find_troop_stack(source, unit_id)
		if not remaining_stack.is_empty():
			remaining_stack["xp"] = maxi(0, old_xp - xp)
	CampaignParty.add_to_troop_stacks(target, unit_id, count, wounded, xp)
	return {"ok": true, "reason_zh": "", "count": count}


func _add_player_paid_recruits(world: CampaignWorld, settlement: CampaignSettlement, room: int, cfg: Dictionary) -> void:
	if world.player == null or room <= 0 or world.player.wage_arrears > 0:
		return
	var p_regen: Dictionary = cfg.get("player_daily_regen", {"town": 2, "castle": 1}) as Dictionary
	var max_daily: int = int(p_regen.get(settlement.kind, 0))
	if max_daily <= 0:
		return
	var base_cost: int = int(world.rules.get("village_recruit_cost", 18))
	var cost_mult: float = float(cfg.get("player_regen_cost_mult", 1.0))
	var unit_cost: int = maxi(1, roundi(float(base_cost) * cost_mult))
	var min_reserve: int = maxi(0, int(cfg.get("player_regen_min_gold_reserve", 200)))
	var spare_gold: int = maxi(0, world.player.gold - min_reserve)
	var afford: int = spare_gold / unit_cost
	var count: int = mini(room, mini(max_daily, afford))
	if count <= 0:
		return
	var roster_factions: Dictionary = cfg.get("roster_factions", {}) as Dictionary
	var faction: String = String(roster_factions.get(settlement.faction_id, settlement.faction_id))
	var t1_uid: String = CampaignSettlement._find_faction_t1_unit(world.registry, faction)
	if t1_uid.is_empty():
		t1_uid = settlement.recruits_unit_id
	if t1_uid.is_empty():
		return
	world.player.gold -= count * unit_cost
	CampaignParty.add_to_troop_stacks(settlement.garrison_troops, t1_uid, count)


func _add_recruits(world: CampaignWorld, settlement: CampaignSettlement, count: int, rng: RandomNumberGenerator) -> void:
	var cfg: Dictionary = _rules(world)
	var roster_factions: Dictionary = cfg["roster_factions"] as Dictionary
	var faction: String = String(roster_factions.get(settlement.faction_id, settlement.faction_id))
	var units: Array[Dictionary] = world.registry.get_units_by_faction(faction)
	var tier_weights: Dictionary = cfg["tier_weights"] as Dictionary
	var pools: Dictionary = {}
	for unit in units:
		var tier: int = int(unit["tier"])
		if float(tier_weights.get(str(tier), 0.0)) > 0.0:
			var pool: Array = pools.get_or_add(tier, []) as Array
			pool.append(String(unit["id"]))
	if pools.is_empty():
		CampaignParty.add_to_troop_stacks(settlement.garrison_troops, settlement.recruits_unit_id, count)
		return
	var tiers: Array = pools.keys()
	var weights: PackedFloat32Array = PackedFloat32Array()
	for tier in tiers:
		weights.append(float(tier_weights[str(tier)]))
	for i in range(count):
		var pool: Array = pools[tiers[rng.rand_weighted(weights)]] as Array
		var unit_id: String = String(pool[rng.randi_range(0, pool.size() - 1)])
		CampaignParty.add_to_troop_stacks(settlement.garrison_troops, unit_id, 1)


func _compute_granary_max(world: CampaignWorld, settlement: CampaignSettlement) -> float:
	var per_man: float = float(world.rules.get("food_per_soldier_per_day", 0.22))
	var scfg: Dictionary = _siege_rules(world)
	var food_mult: float = float(scfg.get("garrison_food_mult", 0.45))
	var days_tbl: Dictionary = scfg.get("initial_granary_days", {"town": 16.0, "castle": 12.0}) as Dictionary
	var init_days: float = float(days_tbl.get(settlement.kind, 12.0))
	return maxf(20.0, float(capacity(world, settlement)) * per_man * food_mult * init_days)


func _refill_granary_daily(world: CampaignWorld, settlement: CampaignSettlement, daily_need: float) -> void:
	var deficit: float = settlement.food_store_max - settlement.food_store
	if deficit <= 0.05:
		return
	if settlement.kind == "town":
		if world.item_catalog != null and world.item_catalog.is_loaded():
			var max_daily_pull: float = minf(deficit, maxf(daily_need * 2.5, 45.0))
			var pulled: float = 0.0
			for fid in GRANARY_FOOD_PRIORITY:
				var room: float = max_daily_pull - pulled
				if room <= 0.05:
					break
				var stock: int = settlement.get_market_stock(fid)
				var target_stock: int = settlement.get_market_target_stock(fid, 8)
				var keep_stock: int = maxi(2, ceili(float(target_stock) * 0.55))
				var surplus: int = stock - keep_stock
				if surplus <= 0:
					continue
				var spec: Dictionary = world.item_catalog.get_item(fid)
				var pack_rations: float = maxf(1.0, float(spec.get("rations", 14.0)))
				if room < pack_rations:
					continue
				var want_packs: int = mini(surplus, floori(room / pack_rations))
				if want_packs <= 0:
					continue
				settlement.market_stock[fid] = stock - want_packs
				var gained: float = float(want_packs) * pack_rations
				pulled += gained
				settlement.food_store = minf(settlement.food_store_max, settlement.food_store + gained)
		var remaining_deficit: float = settlement.food_store_max - settlement.food_store
		if remaining_deficit > 0.05:
			var total_bound: int = 0
			var unraided_bound: int = 0
			for v in world.settlements:
				if v.kind == "village" and v.bound_to == settlement.id:
					total_bound += 1
					if not world.is_settlement_raided(v):
						unraided_bound += 1
			var rural_supply: float = 0.0
			if total_bound > 0:
				if unraided_bound > 0:
					var intact_ratio: float = float(unraided_bound) / float(total_bound)
					rural_supply = minf(remaining_deficit, daily_need * 1.15 * intact_ratio)
			else:
				rural_supply = minf(remaining_deficit, daily_need * 1.10)
			if rural_supply > 0.0:
				settlement.food_store = minf(settlement.food_store_max, settlement.food_store + rural_supply)
	elif settlement.kind == "castle":
		var total_bound: int = 0
		var unraided_bound: int = 0
		for v in world.settlements:
			if v.kind == "village" and v.bound_to == settlement.id:
				total_bound += 1
				if not world.is_settlement_raided(v):
					unraided_bound += 1
		if total_bound > 0:
			if unraided_bound > 0:
				var delivery: float = float(unraided_bound) * maxf(daily_need * 1.15, 22.0)
				settlement.food_store = minf(settlement.food_store_max, settlement.food_store + delivery)
		else:
			# Isolated border fortress with no bound villages draws steady supply if faction holds an unbesieged town.
			var has_supply_town: bool = false
			for s in world.settlements:
				if s.kind == "town" and s.faction_id == settlement.faction_id and not world.sieges.blocks_reinforcement(s.id):
					has_supply_town = true
					break
			if has_supply_town:
				settlement.food_store = minf(settlement.food_store_max, settlement.food_store + maxf(daily_need * 1.15, 18.0))


func _tick_dungeon_escapes(world: CampaignWorld, settlement: CampaignSettlement, rng: RandomNumberGenerator) -> void:
	if settlement.dungeon_lords.is_empty():
		return
	for i in range(settlement.dungeon_lords.size() - 1, -1, -1):
		if rng.randf() < DUNGEON_LORD_DAILY_ESCAPE_CHANCE:
			var entry: Dictionary = settlement.dungeon_lords[i]
			settlement.dungeon_lords.remove_at(i)
			var lid: String = String(entry.get("lord_id", ""))
			var lname: String = String(entry.get("name_zh", lid))
			var lord: CampaignParty = world.get_lord(lid)
			if lord != null and lord.ai_state != "exile":
				lord.respawn_timer_hours = 24.0
			if settlement.owner_lord_id == world.player.id or settlement.faction_id == world.diplomacy.player_liege:
				world._log_event("地牢越狱！被关押在%s的 %s 趁夜逃脱了！" % [settlement.name_zh, lname], "warn")


func _rules(world: CampaignWorld) -> Dictionary:
	return world.rules["garrison"] as Dictionary


func _siege_rules(world: CampaignWorld) -> Dictionary:
	return world.rules.get("siege", {}) as Dictionary


func _denied(reason: String) -> Dictionary:
	return {"ok": false, "reason_zh": reason}
