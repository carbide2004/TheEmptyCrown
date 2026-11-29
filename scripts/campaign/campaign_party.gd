class_name CampaignParty
extends RefCounted
## Pure headless-safe simulation state for an overworld party (Player Mercenary Band or Roaming Bandit Party).
## Tracks troop stacks (count, wounded, XP), prisoners, rations, loot, gold, morale, renown, and battle grouping preferences.

var id: String = ""
var name_zh: String = ""
var kind: String = "player" # "player" | "bandit"
var faction_id: String = "aurelia"
var template_id: String = ""
var color_hex: String = "#D4A338"
var ai_tier: int = 2
var loot_mult: float = 1.0

# Overworld kinematics
var pos: Vector2 = Vector2.ZERO
var facing: Vector2 = Vector2(0.0, 1.0)
var target_pos: Vector2 = Vector2.ZERO
var target_party_id: String = ""
var target_settlement_id: String = ""
var is_moving: bool = false
var ai_state: String = "patrol" # "patrol" | "chase" | "flee"
var home_pos: Vector2 = Vector2.ZERO
var patrol_radius: float = 22.0
var ai_rethink_timer: float = 0.0
var encounter_cooldown: float = 0.0

# Troop, hero & prisoner rosters
## Romance Heroes in party (Player protagonist + hired Tavern NPCs; rare bandit boss for bandits)
var heroes: Array[CampaignHero] = []
## Each entry: {"unit_id": String, "count": int, "wounded": int, "xp": int}
var troops: Array[Dictionary] = []
## Each entry: {"unit_id": String, "count": int}
var prisoners: Array[Dictionary] = []

# Player mercenary economy & progression
var gold: int = 650
var morale: float = 72.0
var renown: int = 10
## Food stock by item id (from campaign_world.json food_catalog): item_id -> float remaining rations
var food_inventory: Dictionary = {}
## Battle loot bags waiting to be sold in towns: [{"name_zh": String, "value": int, "count": int}]
var loot_items: Array[Dictionary] = []
## Saved pre-battle grouping preference: [{"unit_id": String, "count": int, "formation_id": String, "is_commander": bool}]
var battle_groups_pref: Array[Dictionary] = []
## Saved pre-battle deployed hero IDs (max 3) & chosen battle commander hero ID
var battle_heroes_pref: Array[String] = []
var battle_commander_hero_id: String = ""


func get_total_troops() -> int:
	var n: int = 0
	for st in troops:
		n += int(st.get("count", 0))
	return n


func get_wounded_troops() -> int:
	var n: int = 0
	for st in troops:
		n += clampi(int(st.get("wounded", 0)), 0, int(st.get("count", 0)))
	return n


func get_ready_troops() -> int:
	return maxi(0, get_total_troops() - get_wounded_troops())


func get_ready_count_for(unit_id: String) -> int:
	for st in troops:
		if String(st.get("unit_id", "")) == unit_id:
			return maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
	return 0


func get_total_prisoners() -> int:
	var n: int = 0
	for pr in prisoners:
		n += int(pr.get("count", 0))
	return n


func get_total_prisoner_ransom(registry: DataRegistry, rules: Dictionary) -> int:
	var ransom_tbl: Dictionary = rules.get("ransom_by_tier", {}) as Dictionary
	var gold_sum: int = 0
	for pr in prisoners:
		var uid: String = String(pr.get("unit_id", ""))
		var cnt: int = int(pr.get("count", 0))
		var udef: Dictionary = registry.get_unit(uid)
		var tier_k: String = str(int(udef.get("tier", 1)))
		gold_sum += int(ransom_tbl.get(tier_k, 35)) * cnt
	return gold_sum


func get_party_limit(rules: Dictionary, hero_rules: Dictionary = {}) -> int:
	var base_lim: int = int(rules.get("base_party_limit", 28))
	var per_slot: int = maxi(1, int(rules.get("renown_per_extra_slot", 4)))
	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	var lead_cap: int = int(g.get("leadership_party_cap", 4))
	return base_lim + (renown / per_slot) + get_best_leadership() * lead_cap


func get_hero(hero_id: String) -> CampaignHero:
	for h in heroes:
		if h.id == hero_id:
			return h
	return null


func get_living_heroes() -> Array[CampaignHero]:
	var out: Array[CampaignHero] = []
	for h in heroes:
		if h.alive:
			out.append(h)
	return out


func get_player_hero() -> CampaignHero:
	for h in heroes:
		if h.is_player:
			return h
	return null


func has_any_wounded_hero() -> bool:
	for h in heroes:
		if h.alive and (not h.resilient or h.wounded_days > 0.01 or h.hp_ratio < 0.99):
			return true
	return false


func has_any_hero_stat_points() -> bool:
	for h in heroes:
		if h.alive and h.stat_points > 0:
			return true
	return false


func get_best_leadership() -> int:
	var best: int = 0
	for h in heroes:
		if h.alive and h.leadership > best:
			best = h.leadership
	return best


func get_best_medicine() -> int:
	var best: int = 0
	for h in heroes:
		if h.alive and h.medicine > best:
			best = h.medicine
	return best


func get_prisoner_limit(rules: Dictionary) -> int:
	var base_p: int = int(rules.get("base_prisoner_limit", 12))
	return base_p + (renown / 15)


func get_troop_stack(unit_id: String) -> Dictionary:
	for st in troops:
		if String(st.get("unit_id", "")) == unit_id:
			return st
	return {}


func add_troops(unit_id: String, count: int, wounded: int = 0, xp: int = 0) -> void:
	if unit_id.is_empty() or count <= 0:
		return
	var clamped_w: int = clampi(wounded, 0, count)
	for st in troops:
		if String(st.get("unit_id", "")) == unit_id:
			st["count"] = int(st.get("count", 0)) + count
			st["wounded"] = clampi(int(st.get("wounded", 0)) + clamped_w, 0, int(st["count"]))
			st["xp"] = maxi(0, int(st.get("xp", 0)) + xp)
			return
	troops.append({
		"unit_id": unit_id,
		"count": count,
		"wounded": clamped_w,
		"xp": maxi(0, xp),
	})


func remove_troops(unit_id: String, count: int, prefer_healthy: bool = false) -> int:
	if count <= 0:
		return 0
	for i in range(troops.size()):
		var st: Dictionary = troops[i]
		if String(st.get("unit_id", "")) != unit_id:
			continue
		var cur_c: int = int(st.get("count", 0))
		var cur_w: int = clampi(int(st.get("wounded", 0)), 0, cur_c)
		var rem: int = mini(count, cur_c)
		var new_c: int = cur_c - rem
		var new_w: int = cur_w
		if prefer_healthy:
			new_w = mini(cur_w, new_c)
		else:
			# Remove wounded first when dismissing/deserting
			var w_removed: int = mini(cur_w, rem)
			new_w = mini(cur_w - w_removed, new_c)
		if new_c <= 0:
			troops.remove_at(i)
		else:
			st["count"] = new_c
			st["wounded"] = clampi(new_w, 0, new_c)
			troops[i] = st
		return rem
	return 0


func add_xp(unit_id: String, amount: int) -> void:
	if amount <= 0:
		return
	for i in range(troops.size()):
		if String(troops[i].get("unit_id", "")) == unit_id:
			troops[i]["xp"] = int(troops[i].get("xp", 0)) + amount
			return


func add_prisoners(unit_id: String, count: int, max_prisoners: int) -> int:
	if unit_id.is_empty() or count <= 0:
		return 0
	var room: int = maxi(0, max_prisoners - get_total_prisoners())
	var add_n: int = mini(count, room)
	if add_n <= 0:
		return 0
	for i in range(prisoners.size()):
		if String(prisoners[i].get("unit_id", "")) == unit_id:
			prisoners[i]["count"] = int(prisoners[i].get("count", 0)) + add_n
			return add_n
	prisoners.append({"unit_id": unit_id, "count": add_n})
	return add_n


func add_loot(item_name_zh: String, unit_value: int, count: int = 1) -> void:
	if count <= 0 or unit_value <= 0:
		return
	for i in range(loot_items.size()):
		if String(loot_items[i].get("name_zh", "")) == item_name_zh and int(loot_items[i].get("value", 0)) == unit_value:
			loot_items[i]["count"] = int(loot_items[i].get("count", 0)) + count
			return
	loot_items.append({
		"name_zh": item_name_zh,
		"value": unit_value,
		"count": count,
	})


func get_total_loot_value() -> int:
	var total: int = 0
	for item in loot_items:
		total += int(item.get("value", 0)) * int(item.get("count", 0))
	return total


func get_total_food_rations() -> float:
	var total: float = 0.0
	for k in food_inventory.keys():
		total += maxf(0.0, float(food_inventory[k]))
	return total


func get_food_variety_count() -> int:
	var n: int = 0
	for k in food_inventory.keys():
		if float(food_inventory[k]) >= 0.25:
			n += 1
	return n


func get_food_morale_bonus(food_catalog: Array) -> float:
	var bonus: float = 0.0
	for item_var in food_catalog:
		var item: Dictionary = item_var as Dictionary
		var fid: String = String(item.get("id", ""))
		if float(food_inventory.get(fid, 0.0)) >= 0.25:
			bonus += float(item.get("morale_bonus", 1.0))
	return bonus


func add_food(food_id: String, rations: float) -> void:
	if food_id.is_empty() or rations <= 0.0:
		return
	food_inventory[food_id] = maxf(0.0, float(food_inventory.get(food_id, 0.0))) + rations


func consume_food(amount: float) -> bool:
	## Consumes food evenly across available food types so variety persists naturally.
	## Returns true if party was fully fed, false if starving.
	if amount <= 0.0001:
		return true
	var avail_keys: Array[String] = []
	var total: float = 0.0
	for k in food_inventory.keys():
		var val: float = float(food_inventory[k])
		if val > 0.001:
			avail_keys.append(String(k))
			total += val
	if total <= 0.001:
		food_inventory.clear()
		return false

	var ratio: float = minf(1.0, amount / total)
	for k in avail_keys:
		var remain: float = float(food_inventory[k]) * (1.0 - ratio)
		if remain < 0.05:
			food_inventory.erase(k)
		else:
			food_inventory[k] = remain
	return total >= amount - 0.001


func get_daily_food_need(rules: Dictionary) -> float:
	var per_man: float = float(rules.get("food_per_soldier_per_day", 0.22))
	# Commander + active soldiers
	return maxf(0.5, float(get_total_troops() + 1) * per_man)


func get_food_days_remaining(rules: Dictionary) -> float:
	var daily: float = get_daily_food_need(rules)
	if daily <= 0.001:
		return 99.0
	return get_total_food_rations() / daily


func get_weekly_wage(registry: DataRegistry, hero_rules: Dictionary = {}) -> int:
	var total: int = 0
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		var cnt: int = int(st.get("count", 0))
		var udef: Dictionary = registry.get_unit(uid)
		total += int(udef.get("wage", 5)) * cnt
	for h in heroes:
		if h.alive and not h.is_player:
			total += h.weekly_wage
	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	var disc_per: float = float(g.get("leadership_wage_discount", 0.03))
	var discount: float = clampf(float(get_best_leadership()) * disc_per, 0.0, 0.30)
	return maxi(0, int(round(float(total) * (1.0 - discount))))


func get_combat_strength(registry: DataRegistry, hero_rules: Dictionary = {}) -> float:
	## Weighted power estimate used by bandit chase/flee AI and encounter UI.
	var total: float = 0.0
	for st in troops:
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready <= 0:
			continue
		var udef: Dictionary = registry.get_unit(String(st.get("unit_id", "")))
		var tier: float = float(udef.get("tier", 1))
		var mounted_bonus: float = 1.28 if bool(udef.get("mounted", false)) else 1.0
		total += float(ready) * (8.0 + tier * tier * 4.5) * mounted_bonus
	for h in heroes:
		if h.alive:
			total += h.get_combat_strength(hero_rules)
	return total


func get_map_speed(registry: DataRegistry, terrain_mult: float = 1.0) -> float:
	## Warband-inspired map travel speed (world units per campaign hour):
	## Higher cavalry share = faster; larger party & prisoners = slightly slower.
	var total: int = get_total_troops()
	var mounted_n: int = 0
	for st in troops:
		var udef: Dictionary = registry.get_unit(String(st.get("unit_id", "")))
		if bool(udef.get("mounted", false)):
			mounted_n += int(st.get("count", 0))
	var cav_ratio: float = float(mounted_n) / float(maxi(1, total))
	var base_spd: float = 5.6 + cav_ratio * 2.2
	var size_penalty: float = clampf(float(total) * 0.028, 0.0, 1.45)
	var prisoner_penalty: float = clampf(float(get_total_prisoners()) * 0.045, 0.0, 0.85)
	var wounded_ratio: float = float(get_wounded_troops()) / float(maxi(1, total))
	var wound_penalty: float = wounded_ratio * 0.75
	var morale_bonus: float = clampf((morale - 50.0) * 0.014, -0.45, 0.65)
	if kind == "bandit":
		# Slight tuning so small bandits are catchable by agile mercenary bands
		base_spd *= 0.94
	return maxf(2.6, (base_spd - size_penalty - prisoner_penalty - wound_penalty + morale_bonus) * terrain_mult)


func get_leader_unit_id(registry: DataRegistry) -> String:
	var ph: CampaignHero = get_player_hero()
	if ph != null and ph.alive and not ph.sprite_unit_id.is_empty():
		return ph.sprite_unit_id
	for h in heroes:
		if h.alive and not h.sprite_unit_id.is_empty():
			return h.sprite_unit_id
	var best_uid: String = ""
	var best_score: int = -1
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		var score: int = int(udef.get("tier", 1)) * 100 + (30 if bool(udef.get("mounted", false)) else 0) + int(st.get("count", 0))
		if score > best_score:
			best_score = score
			best_uid = uid
	if best_uid.is_empty():
		var fac_units: Array[Dictionary] = registry.get_units_by_faction(faction_id)
		if not fac_units.is_empty():
			return String(fac_units[0].get("id", "aurelia_levy"))
		return "aurelia_levy"
	return best_uid


func get_upgradable_count(unit_id: String, registry: DataRegistry, rules: Dictionary) -> int:
	var st: Dictionary = get_troop_stack(unit_id)
	if st.is_empty():
		return 0
	var udef: Dictionary = registry.get_unit(unit_id)
	var upgrades: Array = udef.get("upgrade_to", []) as Array
	if upgrades.is_empty():
		return 0
	var tier_key: String = str(int(udef.get("tier", 1)))
	var thresholds: Dictionary = rules.get("xp_upgrade_thresholds", {}) as Dictionary
	var xp_req: int = maxi(1, int(thresholds.get(tier_key, 100)))
	var xp_pool: int = int(st.get("xp", 0))
	var cnt: int = int(st.get("count", 0))
	return mini(cnt, xp_pool / xp_req)


func get_upgrade_gold_cost(unit_id: String, registry: DataRegistry, rules: Dictionary) -> int:
	var udef: Dictionary = registry.get_unit(unit_id)
	var tier_key: String = str(int(udef.get("tier", 1)))
	var costs: Dictionary = rules.get("upgrade_gold_costs", {}) as Dictionary
	return int(costs.get(tier_key, 25))


func has_any_upgradable_troops(registry: DataRegistry, rules: Dictionary) -> bool:
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		if get_upgradable_count(uid, registry, rules) > 0:
			var cost: int = get_upgrade_gold_cost(uid, registry, rules)
			if gold >= cost:
				return true
	return false


func upgrade_troop(
	from_unit_id: String,
	to_unit_id: String,
	requested_count: int,
	registry: DataRegistry,
	rules: Dictionary
) -> Dictionary:
	## Upgrades up to requested_count troops along a valid units.json upgrade_to branch.
	if requested_count <= 0:
		return {"ok": false, "reason": "数量无效"}
	var udef: Dictionary = registry.get_unit(from_unit_id)
	var target_def: Dictionary = registry.get_unit(to_unit_id)
	if udef.is_empty() or target_def.is_empty():
		return {"ok": false, "reason": "未知兵种"}
	var upgrades: Array = udef.get("upgrade_to", []) as Array
	if not upgrades.has(to_unit_id):
		return {"ok": false, "reason": "非有效进阶分支"}

	var can_n: int = get_upgradable_count(from_unit_id, registry, rules)
	if can_n <= 0:
		return {"ok": false, "reason": "经验不足"}

	var gold_per: int = get_upgrade_gold_cost(from_unit_id, registry, rules)
	var afford_n: int = gold / gold_per if gold_per > 0 else requested_count
	if afford_n <= 0:
		return {"ok": false, "reason": "第纳尔不足（需要 %d）" % gold_per}

	var do_n: int = mini(requested_count, mini(can_n, afford_n))
	var tier_key: String = str(int(udef.get("tier", 1)))
	var thresholds: Dictionary = rules.get("xp_upgrade_thresholds", {}) as Dictionary
	var xp_req: int = maxi(1, int(thresholds.get(tier_key, 100)))

	# Deduct from source stack
	var transferred_wounded: int = 0
	for i in range(troops.size()):
		var st: Dictionary = troops[i]
		if String(st.get("unit_id", "")) != from_unit_id:
			continue
		var cur_c: int = int(st.get("count", 0))
		var cur_w: int = clampi(int(st.get("wounded", 0)), 0, cur_c)
		var new_c: int = cur_c - do_n
		# Keep wounded with remaining troops first; spill over only if necessary
		if cur_w > new_c:
			transferred_wounded = cur_w - new_c
			cur_w = new_c
		var new_xp: int = maxi(0, int(st.get("xp", 0)) - do_n * xp_req)
		if new_c <= 0:
			troops.remove_at(i)
		else:
			st["count"] = new_c
			st["wounded"] = cur_w
			st["xp"] = new_xp
			troops[i] = st
		break

	gold -= do_n * gold_per
	add_troops(to_unit_id, do_n, transferred_wounded, 0)
	_sync_battle_groups_after_upgrade(from_unit_id, to_unit_id, do_n, registry, rules)
	return {
		"ok": true,
		"upgraded": do_n,
		"gold_spent": do_n * gold_per,
		"to_name_zh": String(target_def.get("name_zh", to_unit_id)),
	}


func _sync_battle_groups_after_upgrade(
	from_unit_id: String,
	to_unit_id: String,
	upgraded_count: int,
	registry: DataRegistry,
	rules: Dictionary
) -> void:
	## Keeps saved pre-battle grouping preferences in sync when troops promote along a branch,
	## so newly upgraded veterans are not silently dropped into reserve on the next encounter.
	if battle_groups_pref.is_empty() or upgraded_count <= 0:
		return
	var max_sq: int = clampi(int(rules.get("max_battle_squads", 6)), 1, 8)
	var target_def: Dictionary = registry.get_unit(to_unit_id)
	var target_form: String = _default_formation_for(target_def)
	var from_ready_left: int = get_ready_count_for(from_unit_id)

	var from_indices: Array[int] = []
	var to_idx: int = -1
	for i in range(battle_groups_pref.size()):
		var uid: String = String(battle_groups_pref[i].get("unit_id", ""))
		if uid == from_unit_id:
			from_indices.append(i)
		elif uid == to_unit_id and to_idx < 0:
			to_idx = i

	if from_indices.is_empty():
		return

	if from_ready_left <= 0:
		# Entire source stack was promoted: transfer its squad slot(s) directly to the upgraded unit
		for idx in from_indices:
			battle_groups_pref[idx]["unit_id"] = to_unit_id
			battle_groups_pref[idx]["formation_id"] = target_form
		battle_groups_pref = validate_battle_groups(battle_groups_pref, registry, max_sq)
		return

	# Partial promotion: trim excess from source groups and route promoted ready troops to target group
	var cur_from_assigned: int = 0
	for idx in from_indices:
		cur_from_assigned += int(battle_groups_pref[idx].get("count", 0))
	var excess: int = maxi(0, cur_from_assigned - from_ready_left)
	for j in range(from_indices.size() - 1, -1, -1):
		if excess <= 0:
			break
		var idx: int = from_indices[j]
		var cnt: int = int(battle_groups_pref[idx].get("count", 0))
		var trim: int = mini(cnt, excess)
		battle_groups_pref[idx]["count"] = cnt - trim
		excess -= trim

	var add_ready: int = mini(upgraded_count, get_ready_count_for(to_unit_id))
	if add_ready > 0:
		if to_idx >= 0:
			battle_groups_pref[to_idx]["count"] = int(battle_groups_pref[to_idx].get("count", 0)) + add_ready
		elif battle_groups_pref.size() < max_sq:
			battle_groups_pref.append({
				"unit_id": to_unit_id,
				"count": add_ready,
				"formation_id": target_form,
				"is_commander": false,
			})
	battle_groups_pref = validate_battle_groups(battle_groups_pref, registry, max_sq)


func heal_wounded(heal_budget: int) -> int:
	if heal_budget <= 0:
		return 0
	var healed_total: int = 0
	# Heal higher-tier or earlier stacks first
	for i in range(troops.size()):
		if healed_total >= heal_budget:
			break
		var w: int = int(troops[i].get("wounded", 0))
		if w <= 0:
			continue
		var h_n: int = mini(w, heal_budget - healed_total)
		troops[i]["wounded"] = w - h_n
		healed_total += h_n
	return healed_total


func build_default_battle_groups(registry: DataRegistry, max_squads: int = 6) -> Array[Dictionary]:
	## Builds a smart tactical battle grouping (<= max_squads) from ready troops.
	var candidates: Array[Dictionary] = []
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready <= 0:
			continue
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		var power: float = float(ready) * (6.0 + float(udef.get("tier", 1)) * 5.0) * (1.25 if bool(udef.get("mounted", false)) else 1.0)
		candidates.append({
			"unit_id": uid,
			"count": ready,
			"power": power,
			"tier": int(udef.get("tier", 1)),
			"udef": udef,
		})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["power"]) > float(b["power"])
	)

	var groups: Array[Dictionary] = []
	for i in range(mini(candidates.size(), max_squads)):
		var c: Dictionary = candidates[i]
		groups.append({
			"unit_id": String(c["unit_id"]),
			"count": int(c["count"]),
			"formation_id": _default_formation_for(c["udef"] as Dictionary),
			"is_commander": (i == 0),
		})

	# If we have spare squad slots and a single squad is large (>= 20), split it into two flanking squads
	while groups.size() < max_squads:
		var split_idx: int = -1
		var max_cnt: int = 19
		for i in range(groups.size()):
			var cnt: int = int(groups[i]["count"])
			if cnt > max_cnt:
				max_cnt = cnt
				split_idx = i
		if split_idx < 0:
			break
		var orig: Dictionary = groups[split_idx]
		var total_c: int = int(orig["count"])
		var half_a: int = (total_c + 1) / 2
		var half_b: int = total_c - half_a
		orig["count"] = half_a
		groups[split_idx] = orig
		groups.append({
			"unit_id": String(orig["unit_id"]),
			"count": half_b,
			"formation_id": String(orig["formation_id"]),
			"is_commander": false,
		})

	return groups


func validate_battle_groups(
	raw_groups: Array[Dictionary],
	registry: DataRegistry,
	max_squads: int = 6
) -> Array[Dictionary]:
	## Sanitizes player-configured battle squads against actual healthy troop pool and squad cap.
	var remaining: Dictionary = {}
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready > 0:
			remaining[uid] = ready

	var out: Array[Dictionary] = []
	var has_cmd: bool = false
	for g in raw_groups:
		if out.size() >= max_squads:
			break
		var uid: String = String(g.get("unit_id", ""))
		var avail: int = int(remaining.get(uid, 0))
		if avail <= 0:
			continue
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		var want: int = int(g.get("count", avail))
		var take: int = clampi(want, 0, avail)
		if take <= 0:
			continue
		remaining[uid] = avail - take
		var fid: String = String(g.get("formation_id", ""))
		if fid.is_empty() or not registry.formations.has(fid):
			fid = _default_formation_for(udef)
		var is_cmd: bool = bool(g.get("is_commander", false)) and (not has_cmd)
		if is_cmd:
			has_cmd = true
		out.append({
			"unit_id": uid,
			"count": take,
			"formation_id": fid,
			"is_commander": is_cmd,
		})

	if not out.is_empty() and not has_cmd and get_living_heroes().is_empty():
		out[0]["is_commander"] = true
	return out


func build_default_deployed_heroes(max_heroes: int = 3) -> Dictionary:
	## Defaults to deploying up to max_heroes living heroes (preferring healthy ones first).
	var chosen: Array[String] = []
	var living: Array[CampaignHero] = get_living_heroes()
	# Prefer healthy heroes first so wounded companions aren't risked automatically
	for h in living:
		if chosen.size() >= max_heroes:
			break
		if h.resilient:
			chosen.append(h.id)
	# If player hero is wounded and no healthy heroes exist, keep player hero unselected by default unless no troops either
	if chosen.is_empty() and get_ready_troops() <= 0 and not living.is_empty():
		chosen.append(living[0].id)
	var cmd_id: String = ""
	if not chosen.is_empty():
		var ph: CampaignHero = get_player_hero()
		if ph != null and chosen.has(ph.id):
			cmd_id = ph.id
		else:
			cmd_id = chosen[0]
	return {
		"hero_ids": chosen,
		"commander_id": cmd_id,
	}


func validate_deployed_heroes(
	raw_hero_ids: Array[String],
	raw_commander_id: String,
	max_heroes: int = 3
) -> Dictionary:
	var valid_ids: Array[String] = []
	for hid in raw_hero_ids:
		if valid_ids.size() >= max_heroes:
			break
		if valid_ids.has(hid):
			continue
		var h: CampaignHero = get_hero(hid)
		if h != null and h.alive:
			valid_ids.append(hid)
	var cmd_id: String = raw_commander_id if valid_ids.has(raw_commander_id) else ""
	if cmd_id.is_empty() and not valid_ids.is_empty():
		var ph: CampaignHero = get_player_hero()
		cmd_id = ph.id if (ph != null and valid_ids.has(ph.id)) else valid_ids[0]
	return {
		"hero_ids": valid_ids,
		"commander_id": cmd_id,
	}


static func _default_formation_for(unit_def: Dictionary) -> String:
	if bool(unit_def.get("mounted", false)):
		return "loose" if int(unit_def.get("ammo", 0)) > 0 else "wedge"
	if int(unit_def.get("ammo", 0)) > 0:
		return "loose"
	if float(unit_def.get("shield_block_front", 0.0)) >= 0.45:
		return "shield_wall"
	return "line"


func to_dict() -> Dictionary:
	var h_arr: Array = []
	for h in heroes:
		h_arr.append(h.to_dict())
	return {
		"id": id,
		"name_zh": name_zh,
		"kind": kind,
		"faction_id": faction_id,
		"template_id": template_id,
		"color_hex": color_hex,
		"ai_tier": ai_tier,
		"loot_mult": loot_mult,
		"pos": [pos.x, pos.y],
		"facing": [facing.x, facing.y],
		"target_pos": [target_pos.x, target_pos.y],
		"target_party_id": target_party_id,
		"target_settlement_id": target_settlement_id,
		"is_moving": is_moving,
		"ai_state": ai_state,
		"home_pos": [home_pos.x, home_pos.y],
		"patrol_radius": patrol_radius,
		"encounter_cooldown": encounter_cooldown,
		"heroes": h_arr,
		"troops": troops.duplicate(true),
		"prisoners": prisoners.duplicate(true),
		"gold": gold,
		"morale": morale,
		"renown": renown,
		"food_inventory": food_inventory.duplicate(true),
		"loot_items": loot_items.duplicate(true),
		"battle_groups_pref": battle_groups_pref.duplicate(true),
		"battle_heroes_pref": battle_heroes_pref.duplicate(),
		"battle_commander_hero_id": battle_commander_hero_id,
	}


static func from_dict(d: Dictionary) -> CampaignParty:
	var p: CampaignParty = CampaignParty.new()
	p.id = String(d.get("id", ""))
	p.name_zh = String(d.get("name_zh", ""))
	p.kind = String(d.get("kind", "bandit"))
	p.faction_id = String(d.get("faction_id", "aurelia"))
	p.template_id = String(d.get("template_id", ""))
	p.color_hex = String(d.get("color_hex", "#D4A338"))
	p.ai_tier = int(d.get("ai_tier", 2))
	p.loot_mult = float(d.get("loot_mult", 1.0))

	var pos_arr: Array = d.get("pos", [0.0, 0.0]) as Array
	if pos_arr.size() >= 2:
		p.pos = Vector2(float(pos_arr[0]), float(pos_arr[1]))
	var face_arr: Array = d.get("facing", [0.0, 1.0]) as Array
	if face_arr.size() >= 2:
		p.facing = Vector2(float(face_arr[0]), float(face_arr[1]))
	var tgt_arr: Array = d.get("target_pos", [p.pos.x, p.pos.y]) as Array
	if tgt_arr.size() >= 2:
		p.target_pos = Vector2(float(tgt_arr[0]), float(tgt_arr[1]))
	var home_arr: Array = d.get("home_pos", [p.pos.x, p.pos.y]) as Array
	if home_arr.size() >= 2:
		p.home_pos = Vector2(float(home_arr[0]), float(home_arr[1]))

	p.target_party_id = String(d.get("target_party_id", ""))
	p.target_settlement_id = String(d.get("target_settlement_id", ""))
	p.is_moving = bool(d.get("is_moving", false))
	p.ai_state = String(d.get("ai_state", "patrol"))
	p.patrol_radius = float(d.get("patrol_radius", 22.0))
	p.encounter_cooldown = float(d.get("encounter_cooldown", 0.0))

	p.heroes.clear()
	for h_var in (d.get("heroes", []) as Array):
		if h_var is Dictionary:
			p.heroes.append(CampaignHero.from_dict(h_var as Dictionary))

	p.troops.clear()
	for st_var in (d.get("troops", []) as Array):
		var st: Dictionary = st_var as Dictionary
		var cnt: int = int(st.get("count", 0))
		if cnt > 0:
			p.troops.append({
				"unit_id": String(st.get("unit_id", "")),
				"count": cnt,
				"wounded": clampi(int(st.get("wounded", 0)), 0, cnt),
				"xp": maxi(0, int(st.get("xp", 0))),
			})

	p.prisoners.clear()
	for pr_var in (d.get("prisoners", []) as Array):
		var pr: Dictionary = pr_var as Dictionary
		var pcnt: int = int(pr.get("count", 0))
		if pcnt > 0:
			p.prisoners.append({
				"unit_id": String(pr.get("unit_id", "")),
				"count": pcnt,
			})

	p.gold = int(d.get("gold", 650))
	p.morale = clampf(float(d.get("morale", 72.0)), 0.0, 100.0)
	p.renown = maxi(0, int(d.get("renown", 10)))

	p.food_inventory.clear()
	var fi: Dictionary = d.get("food_inventory", {}) as Dictionary
	for k in fi.keys():
		p.food_inventory[String(k)] = maxf(0.0, float(fi[k]))

	p.loot_items.clear()
	for li_var in (d.get("loot_items", []) as Array):
		var li: Dictionary = li_var as Dictionary
		p.loot_items.append({
			"name_zh": String(li.get("name_zh", "战利品")),
			"value": int(li.get("value", 10)),
			"count": int(li.get("count", 1)),
		})

	p.battle_groups_pref.clear()
	for bg_var in (d.get("battle_groups_pref", []) as Array):
		var bg: Dictionary = bg_var as Dictionary
		p.battle_groups_pref.append({
			"unit_id": String(bg.get("unit_id", "")),
			"count": int(bg.get("count", 1)),
			"formation_id": String(bg.get("formation_id", "line")),
			"is_commander": bool(bg.get("is_commander", false)),
		})
	p.battle_heroes_pref.clear()
	for hid_var in (d.get("battle_heroes_pref", []) as Array):
		p.battle_heroes_pref.append(String(hid_var))
	p.battle_commander_hero_id = String(d.get("battle_commander_hero_id", ""))
	return p
