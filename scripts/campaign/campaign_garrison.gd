class_name CampaignGarrison
extends RefCounted
## Fort rosters, reinforcement, payroll, and transfers between a visiting player and the garrison.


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


func reseed(world: CampaignWorld, settlement: CampaignSettlement, count: int) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world.world_seed, settlement.id, settlement.faction_id])
	settlement.garrison_troops.clear()
	settlement.garrison_last_weekly_wage = 0
	_add_recruits(world, settlement, count, rng)


func capacity(world: CampaignWorld, settlement: CampaignSettlement) -> int:
	var base: int = int((_rules(world)["cap"] as Dictionary).get(settlement.kind, 0))
	return base + int(world.fief_economy.building_effect(settlement, "garrison_cap")) if base > 0 else 0


func daily_tick(world: CampaignWorld, day: int) -> void:
	var cfg: Dictionary = _rules(world)
	var regen: Dictionary = cfg["daily_regen"] as Dictionary
	var heal_ratio: float = float(cfg["daily_heal_ratio"])
	var regen_ratio: float = float(cfg["regen_cap_ratio"])
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world.world_seed, day])
	for settlement in world.settlements:
		for stack in settlement.garrison_troops:
			var wounded: int = int(stack["wounded"])
			stack["wounded"] = wounded - ceili(float(wounded) * heal_ratio)
		if world.sieges.blocks_reinforcement(settlement.id):
			continue
		var room: int = floori(float(capacity(world, settlement)) * regen_ratio) - settlement.get_garrison_total()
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
	var xp: int = floori(float(int(stack["xp"])) * float(count) / float(available))
	stack["xp"] = int(stack["xp"]) - xp
	CampaignParty.remove_from_troop_stacks(source, unit_id, count)
	CampaignParty.add_to_troop_stacks(target, unit_id, count, wounded, xp)
	return {"ok": true, "reason_zh": "", "count": count}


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


func _rules(world: CampaignWorld) -> Dictionary:
	return world.rules["garrison"] as Dictionary


func _denied(reason: String) -> Dictionary:
	return {"ok": false, "reason_zh": reason}
