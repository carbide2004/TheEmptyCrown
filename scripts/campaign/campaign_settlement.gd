class_name CampaignSettlement
extends RefCounted
## Pure headless-safe state for a Calardia overworld settlement (Town, Castle, or Village).
## Villages replenish T1 faction recruits; Towns offer food markets, loot sales, prisoner ransoms,
## tavern mercenary hires, resting/healing, and mercenary bandit-clearing bounties.

var id: String = ""
var name_zh: String = ""
var name_en: String = ""
var kind: String = "village" # "town" | "castle" | "village"
var faction_id: String = "aurelia"
var pos: Vector2 = Vector2.ZERO
var prosperity: float = 1.0
var description_zh: String = ""

# Village recruit pool
var recruits_unit_id: String = ""
var recruits_available: int = 0
var recruits_max: int = 9
var recruit_cost: int = 18

# Town market & tavern stock
## food_id -> available packs
var market_food_stock: Dictionary = {}
## Tavern mercenaries: [{"unit_id": String, "count": int, "cost_per_unit": int}]
var tavern_mercenaries: Array[Dictionary] = []
## Named Tavern NPC Heroes waiting for hire in this town
var tavern_companions: Array[CampaignHero] = []
## Available bandit bounty in this town: {} if none or already taken
var offered_bounty: Dictionary = {}


static func create_from_spec(
	spec: Dictionary,
	registry: DataRegistry,
	rules: Dictionary,
	food_catalog: Array,
	rng: RandomNumberGenerator
) -> CampaignSettlement:
	var s: CampaignSettlement = CampaignSettlement.new()
	s.id = String(spec.get("id", ""))
	s.name_zh = String(spec.get("name_zh", s.id))
	s.name_en = String(spec.get("name_en", s.id))
	s.kind = String(spec.get("kind", "village"))
	s.faction_id = String(spec.get("faction_id", "aurelia"))
	s.pos = Vector2(float(spec.get("x", 0.0)), float(spec.get("z", 0.0)))
	s.prosperity = float(spec.get("prosperity", 1.0))
	s.description_zh = String(spec.get("description_zh", ""))

	s.recruit_cost = int(rules.get("village_recruit_cost", 18))
	s.recruits_unit_id = _find_faction_t1_unit(registry, s.faction_id)
	if s.kind == "village":
		s.recruits_max = rng.randi_range(7, 11)
		s.recruits_available = rng.randi_range(4, s.recruits_max)
	elif s.kind == "town":
		s.restock_town(registry, food_catalog, rng, true, rules)
	return s


func restock_daily(registry: DataRegistry, food_catalog: Array, rng: RandomNumberGenerator, rules: Dictionary = {}) -> void:
	if kind == "village":
		var add_n: int = rng.randi_range(1, 3)
		recruits_available = mini(recruits_max, recruits_available + add_n)
	elif kind == "town":
		restock_town(registry, food_catalog, rng, false, rules)


func restock_town(
	registry: DataRegistry,
	food_catalog: Array,
	rng: RandomNumberGenerator,
	full_reset: bool,
	rules: Dictionary = {}
) -> void:
	for item_var in food_catalog:
		var item: Dictionary = item_var as Dictionary
		var fid: String = String(item.get("id", ""))
		if full_reset:
			market_food_stock[fid] = rng.randi_range(4, 7)
		else:
			var cur: int = int(market_food_stock.get(fid, 0))
			market_food_stock[fid] = mini(8, cur + rng.randi_range(1, 2))

	# Refresh tavern mercenaries when empty or on full reset
	if full_reset or tavern_mercenaries.is_empty():
		tavern_mercenaries.clear()
		var hire_costs: Dictionary = rules.get("tavern_hire_costs", {}) as Dictionary
		var fac_units: Array[Dictionary] = registry.get_units_by_faction(faction_id)
		var mid_units: Array[Dictionary] = []
		for u in fac_units:
			var t: int = int(u.get("tier", 1))
			if t == 2 or t == 3:
				mid_units.append(u)
		if not mid_units.is_empty():
			var picks: int = mini(2, mid_units.size())
			for i in range(picks):
				var idx: int = rng.randi_range(0, mid_units.size() - 1)
				var udef: Dictionary = mid_units[idx]
				mid_units.remove_at(idx)
				var tier: int = int(udef.get("tier", 2))
				var default_cost: int = maxi(25, int(udef.get("wage", 8)) * 7)
				var cost_u: int = int(hire_costs.get(str(tier), default_cost))
				tavern_mercenaries.append({
					"unit_id": String(udef.get("id", "")),
					"count": rng.randi_range(3, 6),
					"cost_per_unit": cost_u,
				})


func get_food_price(item_spec: Dictionary) -> int:
	var base_p: float = float(item_spec.get("price", 30))
	# Higher prosperity = slightly more plentiful/competitive market
	var mult: float = clampf(1.12 - (prosperity - 0.9) * 0.35, 0.85, 1.18)
	return maxi(10, int(round(base_p * mult)))


static func _find_faction_t1_unit(registry: DataRegistry, fid: String) -> String:
	var units: Array[Dictionary] = registry.get_units_by_faction(fid)
	for u in units:
		if int(u.get("tier", 1)) == 1:
			return String(u.get("id", ""))
	if not units.is_empty():
		return String(units[0].get("id", ""))
	return "aurelia_levy"


func to_dict() -> Dictionary:
	var comp_arr: Array = []
	for h in tavern_companions:
		comp_arr.append(h.to_dict())
	return {
		"id": id,
		"name_zh": name_zh,
		"name_en": name_en,
		"kind": kind,
		"faction_id": faction_id,
		"pos": [pos.x, pos.y],
		"prosperity": prosperity,
		"description_zh": description_zh,
		"recruits_unit_id": recruits_unit_id,
		"recruits_available": recruits_available,
		"recruits_max": recruits_max,
		"recruit_cost": recruit_cost,
		"market_food_stock": market_food_stock.duplicate(true),
		"tavern_mercenaries": tavern_mercenaries.duplicate(true),
		"tavern_companions": comp_arr,
		"offered_bounty": offered_bounty.duplicate(true),
	}


static func from_dict(d: Dictionary) -> CampaignSettlement:
	var s: CampaignSettlement = CampaignSettlement.new()
	s.id = String(d.get("id", ""))
	s.name_zh = String(d.get("name_zh", s.id))
	s.name_en = String(d.get("name_en", s.id))
	s.kind = String(d.get("kind", "village"))
	s.faction_id = String(d.get("faction_id", "aurelia"))
	var pos_arr: Array = d.get("pos", [0.0, 0.0]) as Array
	if pos_arr.size() >= 2:
		s.pos = Vector2(float(pos_arr[0]), float(pos_arr[1]))
	s.prosperity = float(d.get("prosperity", 1.0))
	s.description_zh = String(d.get("description_zh", ""))
	s.recruits_unit_id = String(d.get("recruits_unit_id", ""))
	s.recruits_available = int(d.get("recruits_available", 0))
	s.recruits_max = int(d.get("recruits_max", 9))
	s.recruit_cost = int(d.get("recruit_cost", 18))

	s.market_food_stock.clear()
	var mfs: Dictionary = d.get("market_food_stock", {}) as Dictionary
	for k in mfs.keys():
		s.market_food_stock[String(k)] = int(mfs[k])

	s.tavern_mercenaries.clear()
	for m_var in (d.get("tavern_mercenaries", []) as Array):
		var m: Dictionary = m_var as Dictionary
		if int(m.get("count", 0)) > 0:
			s.tavern_mercenaries.append({
				"unit_id": String(m.get("unit_id", "")),
				"count": int(m.get("count", 0)),
				"cost_per_unit": int(m.get("cost_per_unit", 60)),
			})

	s.tavern_companions.clear()
	for hc_var in (d.get("tavern_companions", []) as Array):
		if hc_var is Dictionary:
			s.tavern_companions.append(CampaignHero.from_dict(hc_var as Dictionary))

	var ob: Variant = d.get("offered_bounty", {})
	s.offered_bounty = (ob as Dictionary).duplicate(true) if ob is Dictionary else {}
	return s
