class_name CampaignBattleRewards
extends RefCounted
## Player battle-victory rewards: the defeated side's purse (direct gold), battlefield spoils (extra
## goods drawn only from the existing item catalog: regional trade goods, food rations, mounts) and the
## join-battle aid gift. Every number lives in data/campaign_world.json -> rules.battle_rewards.

const SPOIL_CATEGORIES: Array[String] = ["trade", "food", "mount"]


static func cfg(rules: Dictionary, section: String = "") -> Dictionary:
	var root: Dictionary = rules.get("battle_rewards", {}) as Dictionary
	if section.is_empty():
		return root
	return root.get(section, {}) as Dictionary


## Direct gold taken from the defeated side's purse.
static func purse_gold(rules: Dictionary, enemy_tier_sum: int, loot_mult: float, has_boss: bool, loot_share: float, gold_mult: float) -> int:
	var c: Dictionary = cfg(rules, "purse")
	var boss: float = float(c.get("boss_bonus", 130)) if has_boss else 0.0
	var raw: float = ((float(c.get("base", 30.0)) + float(enemy_tier_sum) * float(c.get("per_tier", 4.0))) * loot_mult + boss) * loot_share
	return maxi(int(c.get("min_gold", 10)), int(round(raw * gold_mult)))


## Base-price value of the battlefield spoils (before the items are rolled).
static func spoils_budget(rules: Dictionary, defeated_tier_sum: int, loot_mult: float, loot_share: float, gold_mult: float) -> float:
	if defeated_tier_sum <= 0:
		return 0.0
	var c: Dictionary = cfg(rules, "spoils")
	var raw: float = float(c.get("base", 15.0)) + float(defeated_tier_sum) * float(c.get("per_tier", 5.5))
	return maxf(0.0, raw * loot_mult * loot_share * gold_mult)


static func aid_bonus_gold(rules: Dictionary, has_caravan: bool, has_lord: bool, gold_mult: float) -> int:
	var c: Dictionary = cfg(rules, "aid_bonus")
	var raw: float = (float(c.get("caravan_gold", 90)) if has_caravan else 0.0) + (float(c.get("lord_gold", 70)) if has_lord else 0.0)
	return maxi(int(c.get("min_gold", 40)), int(round(raw * gold_mult)))


static func aid_bonus_renown(rules: Dictionary, has_caravan: bool, has_lord: bool, renown_mult: float) -> int:
	var c: Dictionary = cfg(rules, "aid_bonus")
	var raw: float = (float(c.get("caravan_renown", 5.0)) if has_caravan else 0.0) + (float(c.get("lord_renown", 7.0)) if has_lord else 0.0)
	return maxi(int(c.get("min_renown", 3)), int(round(raw * renown_mult)))


static func aid_morale(rules: Dictionary) -> float:
	return float(cfg(rules, "aid_bonus").get("morale", 4.0))


static func victory_renown(rules: Dictionary, strength_ratio: float, has_boss: bool, loot_share: float, renown_mult: float) -> int:
	var c: Dictionary = cfg(rules, "renown")
	var boss: float = float(c.get("boss_bonus", 8.0)) if has_boss else 0.0
	var raw: float = (float(c.get("base", 3.0)) + strength_ratio * float(c.get("per_strength_ratio", 5.0)) + boss * loot_share) * renown_mult
	return clampi(int(round(raw)), int(c.get("min", 2)), int(c.get("max", 28)))


static func victory_morale(rules: Dictionary) -> float:
	return float(cfg(rules).get("victory_morale", 6.5))


static func prisoner_capture_chance(rules: Dictionary, bonus: float) -> float:
	var c: Dictionary = cfg(rules, "prisoner_capture")
	return clampf(float(c.get("base_chance", 0.28)) + bonus, float(c.get("min_chance", 0.20)), float(c.get("max_chance", 0.55)))


static func inventory_capture_chance(rules: Dictionary, loot_share: float) -> float:
	var c: Dictionary = cfg(rules, "inventory_capture")
	return clampf(float(c.get("per_loot_share", 0.75)) * loot_share + float(c.get("base", 0.15)), float(c.get("min", 0.40)), float(c.get("max", 0.85)))


## Fills a base-price budget with existing catalog items and returns item_id -> count.
## category_weights are value shares: each step tops up the category furthest below its share.
## Trade goods and rations come from the region's producers (CampaignNpcSim regional pickers); riding
## mounts only when the defeated side had riders, pack mules otherwise at mule_chance. Items never push
## the total past the budget except the final ration pack, kept with probability leftover / price, so
## the expected value equals the budget and the overshoot is at most one item.
static func roll_spoils(world: CampaignWorld, budget: float, region_faction: String, mounted_defeated: int) -> Dictionary:
	var out: Dictionary = {}
	if world == null or world.item_catalog == null or not world.item_catalog.is_loaded() or budget <= 0.0:
		return out
	var catalog: ItemCatalog = world.item_catalog
	var c: Dictionary = cfg(world.rules, "spoils")
	var weights: Dictionary = c.get("category_weights", {}) as Dictionary
	var horse_id: String = String(c.get("riding_mount_id", "riding_horse"))
	var mule_id: String = String(c.get("pack_mount_id", "pack_mule"))
	var p_horse: float = 0.0
	if mounted_defeated > 0 and catalog.has_item(horse_id):
		p_horse = clampf(float(mounted_defeated) * float(c.get("horse_chance_per_mounted", 0.06)), 0.0, float(c.get("horse_chance_max", 0.85)))
	var p_mule: float = clampf(float(c.get("mule_chance", 0.35)), 0.0, 1.0) if catalog.has_item(mule_id) else 0.0
	var attempts: int = maxi(1, int(c.get("pick_attempts", 3)))
	var max_items: int = maxi(1, int(c.get("max_items", 120)))
	var mule_p: float = item_price(catalog, mule_id)
	var horse_p: float = item_price(catalog, horse_id)

	var weight_sum: float = 0.0
	for cat: String in SPOIL_CATEGORIES:
		weight_sum += maxf(0.0, float(weights.get(cat, 0.0)))
	if weight_sum <= 0.0:
		return out
	var target: Dictionary = {}
	var used: Dictionary = {}
	for cat: String in SPOIL_CATEGORIES:
		var w: float = maxf(0.0, float(weights.get(cat, 0.0)))
		if w <= 0.0:
			continue
		if cat == "mount" and (p_horse + p_mule <= 0.0 or mule_p <= 0.0):
			continue
		if cat != "mount" and catalog.get_items_by_category(cat).is_empty():
			continue
		target[cat] = budget * w / weight_sum
		used[cat] = 0.0

	var remaining: float = budget
	var n_items: int = 0
	var guard: int = max_items * 4 + 16
	while remaining > 0.0 and n_items < max_items and not target.is_empty() and guard > 0:
		guard -= 1
		var cat: String = _most_behind_category(target, used)
		if cat.is_empty():
			break
		var iid: String = ""
		if cat == "mount":
			# One roll per mount "slot"; a slot smaller than a mule scales the odds down so the
			# expected mount value tracks the mount share instead of jumping to a whole animal.
			var slot_scale: float = clampf((float(target[cat]) - float(used[cat])) / mule_p, 0.0, 1.0)
			var roll: float = world.rng.randf()
			if roll < p_horse * slot_scale:
				iid = horse_id
			elif roll < (p_horse + (1.0 - p_horse) * p_mule) * slot_scale:
				iid = mule_id
			if iid.is_empty():
				used[cat] = float(used[cat]) + mule_p
				continue
			if iid == horse_id and horse_p > remaining and p_mule > 0.0:
				iid = mule_id
			if item_price(catalog, iid) > remaining:
				target.erase(cat)
				used.erase(cat)
				continue
		else:
			iid = _pick_regional_fitting(world, cat, region_faction, remaining, attempts)
			if iid.is_empty():
				target.erase(cat)
				used.erase(cat)
				continue
		var price: float = item_price(catalog, iid)
		out[iid] = int(out.get(iid, 0)) + 1
		used[cat] = float(used[cat]) + price
		remaining -= price
		n_items += 1

	if remaining > 0.0 and n_items < max_items:
		var tail_id: String = world.npc_sim._pick_regional_food_id(world, region_faction)
		var tail_p: float = item_price(catalog, tail_id)
		if tail_p > 0.0 and world.rng.randf() < remaining / tail_p:
			out[tail_id] = int(out.get(tail_id, 0)) + 1
	return out


static func item_price(catalog: ItemCatalog, item_id: String) -> float:
	if catalog == null or item_id.is_empty():
		return 0.0
	return maxf(0.0, float(catalog.get_item(item_id).get("base_price", 0.0)))


static func items_base_value(catalog: ItemCatalog, item_counts: Dictionary) -> int:
	var total: float = 0.0
	for iid_var in item_counts.keys():
		total += item_price(catalog, String(iid_var)) * float(maxi(0, int(item_counts[iid_var])))
	return int(round(total))


## Rough proceeds at an average market: base price x the standard sell spread (no regional/stock effects).
static func estimate_sale_value(catalog: ItemCatalog, item_counts: Dictionary) -> int:
	if catalog == null:
		return 0
	var spread: float = float(catalog.rules.get("market_sell_spread_base", 0.86))
	return int(round(float(items_base_value(catalog, item_counts)) * spread))


static func _most_behind_category(target: Dictionary, used: Dictionary) -> String:
	## Trade/food may run past their share (they absorb leftovers); mounts never exceed theirs.
	var best: String = ""
	var best_gap: float = -INF
	for cat: String in SPOIL_CATEGORIES:
		if not target.has(cat):
			continue
		var gap: float = float(target[cat]) - float(used[cat])
		if cat == "mount" and gap <= 0.0:
			continue
		if gap > best_gap:
			best_gap = gap
			best = cat
	return best


static func _pick_regional_fitting(world: CampaignWorld, cat: String, region_faction: String, remaining: float, attempts: int) -> String:
	for _a in range(attempts):
		var iid: String = world.npc_sim._pick_regional_trade_id(world, region_faction) if cat == "trade" \
			else world.npc_sim._pick_regional_food_id(world, region_faction)
		if iid.is_empty():
			return ""
		if item_price(world.item_catalog, iid) <= remaining:
			return iid
	return ""
