class_name CampaignSettlement
extends RefCounted
## Pure headless-safe state for a Calardia overworld settlement (Town, Castle, or Village).
## v0.10.0: Villages replenish T1 faction recruits; Towns run a dynamic supply/demand 3-category market
## (Food, Trade Goods incl. alcohol, Mounts & Pack Animals), Tavern companions/mercenaries (with higher
## cavalry hire costs), prisoner ransom, inn rest, and mercenary bounties.

var id: String = ""
var name_zh: String = ""
var name_en: String = ""
var kind: String = "village" # "town" | "castle" | "village"
var faction_id: String = "aurelia"
var owner_lord_id: String = ""
var bound_to: String = "" # Villages follow their parent town or castle when it changes hands.
var last_capture_day: int = -1
var pos: Vector2 = Vector2.ZERO
var prosperity: float = 1.0
var battle_template: String = ""
var region_zh: String = ""
var description_zh: String = ""
## Town local notable from worldbuilding bible: {"name_zh": String, "role_zh": String, "rumor_zh": String}
var notable: Dictionary = {}

# Village recruit pool
var recruits_unit_id: String = ""
var recruits_available: int = 0
var recruits_max: int = 18
var recruit_cost: int = 18

# Fortified settlement garrison; troop stacks use the CampaignParty format.
var garrison_troops: Array[Dictionary] = []
var garrison_last_weekly_wage: int = 0

# Settlement dungeon (troop prisoners & captive lords) and siege granary food buffer.
## [{"unit_id": String, "count": int}]
var garrison_prisoners: Array[Dictionary] = []
## [{"lord_id": String, "name_zh": String, "faction_id": String, "level": int, "day": int}]
var dungeon_lords: Array[Dictionary] = []
var food_store: float = 0.0
var food_store_max: float = 0.0

# Projects and completed buildings belong to the settlement; workshops are player investments.
var completed_buildings: Array[String] = []
var building_queue: Array[Dictionary] = []
var workshop_id: String = ""
var workshop_last_profit: int = 0

# Town dynamic market & tavern stock
## item_id -> int current stock in town market
var market_stock: Dictionary = {}
## item_id -> int equilibrium/target stock for this town's regional economy
var market_target_stock: Dictionary = {}
var _market_culture: String = ""
## Tavern mercenaries: [{"unit_id": String, "count": int, "cost_per_unit": int}]
var tavern_mercenaries: Array[Dictionary] = []
## Named Tavern NPC Heroes waiting for hire in this town
var tavern_companions: Array[CampaignHero] = []
## Available bandit bounty in this town: {} if none or already taken
var offered_bounty: Dictionary = {}
## Campaign hour until which this village lies burned after a raid (no recruits, no quests, cannot be raided again).
var raided_until_hour: float = 0.0


static func create_from_spec(
	spec: Dictionary,
	registry: DataRegistry,
	rules: Dictionary,
	catalog: ItemCatalog,
	rng: RandomNumberGenerator
) -> CampaignSettlement:
	var s: CampaignSettlement = CampaignSettlement.new()
	s.id = String(spec.get("id", ""))
	s.name_zh = String(spec.get("name_zh", s.id))
	s.name_en = String(spec.get("name_en", s.id))
	s.kind = String(spec.get("kind", "village"))
	s.faction_id = String(spec.get("faction_id", "aurelia"))
	s._market_culture = registry.faction_culture(s.faction_id)
	s.owner_lord_id = String(spec.get("owner_lord_id", ""))
	s.bound_to = String(spec.get("bound_to", ""))
	s.battle_template = String(spec.get("battle_template", ""))
	s.pos = Vector2(float(spec.get("x", 0.0)), float(spec.get("z", 0.0)))
	s.prosperity = float(spec.get("prosperity", 1.0))
	s.region_zh = String(spec.get("region_zh", ""))
	s.description_zh = String(spec.get("description_zh", ""))
	var nt: Variant = spec.get("notable", {})
	s.notable = (nt as Dictionary).duplicate(true) if nt is Dictionary else {}

	s.recruit_cost = int(rules.get("village_recruit_cost", 18))
	s.recruits_unit_id = _find_faction_t1_unit(registry, s.faction_id)
	var rec_udef: Dictionary = registry.get_unit(s.recruits_unit_id)
	var rec_tier: int = int(rec_udef.get("tier", 1))
	if rec_tier >= 3:
		# Crownlands villages recruit T3 Royal Guards at fair tier-scaled cost (never T3 for 18g!)
		var hire_tbl: Dictionary = rules.get("tavern_hire_costs", {}) as Dictionary
		s.recruit_cost = maxi(s.recruit_cost, int(round(float(hire_tbl.get(str(rec_tier), 95)) * 0.78)))
	if s.kind == "village":
		if rec_tier >= 3:
			s.recruits_max = rng.randi_range(8, 12)
			s.recruits_available = rng.randi_range(4, s.recruits_max)
		else:
			s.recruits_max = rng.randi_range(14, 22)
			s.recruits_available = rng.randi_range(8, s.recruits_max)
	elif s.kind == "town":
		s.restock_town(registry, catalog, rng, true, rules)
	return s


func resolve_battle_template(terrain: CampaignTerrain) -> void:
	if battle_template.is_empty():
		battle_template = BattleSceneParams.create_for_settlement(self, terrain).battle_template_id


func get_garrison_total() -> int:
	var total: int = 0
	for stack in garrison_troops:
		total += int(stack["count"])
	return total


func change_faction(registry: DataRegistry, new_faction: String) -> void:
	faction_id = new_faction
	_market_culture = registry.faction_culture(new_faction)
	recruits_unit_id = _find_faction_t1_unit(registry, new_faction)


func get_garrison_ready() -> int:
	var ready: int = 0
	for stack in garrison_troops:
		ready += int(stack["count"]) - int(stack.get("wounded", 0))
	return ready


func get_prisoner_total() -> int:
	var total: int = 0
	for pr in garrison_prisoners:
		total += maxi(0, int(pr.get("count", 0)))
	return total


func add_dungeon_prisoners(unit_id: String, count: int, cap: int) -> int:
	if unit_id.is_empty() or count <= 0 or cap <= 0:
		return 0
	var room: int = maxi(0, cap - get_prisoner_total())
	var add_n: int = mini(count, room)
	if add_n <= 0:
		return 0
	for i in range(garrison_prisoners.size()):
		if String(garrison_prisoners[i].get("unit_id", "")) == unit_id:
			garrison_prisoners[i]["count"] = int(garrison_prisoners[i].get("count", 0)) + add_n
			return add_n
	garrison_prisoners.append({"unit_id": unit_id, "count": add_n})
	return add_n


func remove_dungeon_prisoners(unit_id: String, count: int) -> int:
	if unit_id.is_empty() or count <= 0:
		return 0
	for i in range(garrison_prisoners.size()):
		if String(garrison_prisoners[i].get("unit_id", "")) != unit_id:
			continue
		var cur_c: int = int(garrison_prisoners[i].get("count", 0))
		var rem: int = mini(count, cur_c)
		var left: int = cur_c - rem
		if left <= 0:
			garrison_prisoners.remove_at(i)
		else:
			garrison_prisoners[i]["count"] = left
		return rem
	return 0


func add_dungeon_lord(entry: Dictionary) -> void:
	var lid: String = String(entry.get("lord_id", ""))
	if lid.is_empty():
		return
	var clean: Dictionary = {
		"lord_id": lid,
		"name_zh": String(entry.get("name_zh", lid)),
		"faction_id": String(entry.get("faction_id", "")),
		"level": maxi(1, int(entry.get("level", 1))),
		"day": int(entry.get("day", 1)),
	}
	for i in range(dungeon_lords.size()):
		if String(dungeon_lords[i].get("lord_id", "")) == lid:
			dungeon_lords[i] = clean
			return
	dungeon_lords.append(clean)


func remove_dungeon_lord(lord_id: String) -> Dictionary:
	if lord_id.is_empty():
		return {}
	for i in range(dungeon_lords.size()):
		if String(dungeon_lords[i].get("lord_id", "")) == lord_id:
			var removed: Dictionary = dungeon_lords[i]
			dungeon_lords.remove_at(i)
			return removed
	return {}


func restock_daily(registry: DataRegistry, catalog: ItemCatalog, rng: RandomNumberGenerator, rules: Dictionary = {}) -> void:
	if kind == "village":
		var add_n: int = rng.randi_range(3, 6)
		recruits_available = mini(recruits_max, recruits_available + add_n)
	elif kind == "town":
		restock_town(registry, catalog, rng, false, rules)


func restock_town(
	registry: DataRegistry,
	catalog: ItemCatalog,
	rng: RandomNumberGenerator,
	full_reset: bool,
	rules: Dictionary = {}
) -> void:
	if catalog != null and catalog.is_loaded():
		var is_neutral_hub: bool = (faction_id == "crownlands" or faction_id == "whitegull")
		var culture: String = registry.faction_culture(faction_id)
		for item in catalog.items_list:
			var iid: String = String(item.get("id", ""))
			var cat: String = String(item.get("category", "food"))
			var producers: Array = item.get("producer_factions", []) as Array
			var consumers: Array = item.get("consumer_factions", []) as Array
			var is_prod: bool = producers.has(culture)
			var is_cons: bool = consumers.has(culture)

			var target: int = int(market_target_stock.get(iid, 0))
			if full_reset or target <= 0:
				if is_neutral_hub:
					# Open neutral entrepots (Caelis & Whitegull) stock rich cross-continental supply
					if cat == "food":
						target = rng.randi_range(10, 15)
					elif cat == "trade":
						target = rng.randi_range(9, 14) if faction_id == "whitegull" else rng.randi_range(8, 12)
					else:
						target = rng.randi_range(5, 8)
				elif cat == "food":
					target = rng.randi_range(13, 19) if is_prod else (rng.randi_range(4, 7) if is_cons else rng.randi_range(8, 12))
				elif cat == "trade":
					target = rng.randi_range(12, 18) if is_prod else (rng.randi_range(2, 5) if is_cons else rng.randi_range(6, 10))
				else: # mount
					var sub: String = String(item.get("subkind", "pack"))
					if sub == "warhorse":
						target = rng.randi_range(4, 7) if is_prod else (rng.randi_range(1, 2) if is_cons else rng.randi_range(2, 4))
					else:
						target = rng.randi_range(6, 10) if is_prod else (rng.randi_range(2, 4) if is_cons else rng.randi_range(3, 6))
				target = maxi(1, int(round(float(target) * clampf(prosperity, 0.85, 1.25))))
				market_target_stock[iid] = target

			if full_reset or not market_stock.has(iid):
				var init_jitter: int = rng.randi_range(-1, 0) if is_cons else rng.randi_range(-1, 2)
				market_stock[iid] = maxi(1, target + init_jitter)
			else:
				# Drift gradually toward regional equilibrium stock (local production & consumption)
				var cur: int = int(market_stock.get(iid, 0))
				var step: int = rng.randi_range(1, 3) if cat != "mount" else 1
				if cur < target:
					market_stock[iid] = mini(target, cur + step)
				elif cur > target:
					market_stock[iid] = maxi(target, cur - step)

	# Refresh tavern mercenaries when empty or on full reset:
	# - Major kingdoms: 1 local regional troop (T2-T3) + up to 2 Free Mercenaries (T2-T4)
	# - Caelis (crownlands): 1 Crownlands Halberdier (T3-T4) + 1 random 6-kingdom troop (T2-T3) + 2 Free Mercenaries
	# - Whitegull (free port): 1 coastal kingdom troop (Aurelia/Valgard/Frostmarch T2-T3) + 3 Free Mercenaries
	if full_reset or tavern_mercenaries.is_empty():
		tavern_mercenaries.clear()
		var hire_costs: Dictionary = rules.get("tavern_hire_costs", {}) as Dictionary
		var cav_hire_mult: float = float(rules.get("cavalry_tavern_hire_mult", 1.45))

		if faction_id == "crownlands":
			var crown_pool: Array[Dictionary] = []
			for cu in registry.get_units_by_faction("crownlands"):
				var ct: int = int(cu.get("tier", 3))
				if ct == 3 or ct == 4:
					crown_pool.append(cu)
			if not crown_pool.is_empty():
				_append_tavern_offer(crown_pool[rng.randi_range(0, crown_pool.size() - 1)], hire_costs, cav_hire_mult, rng)
			var major_fids: Array[String] = registry.get_all_faction_ids(false)
			if not major_fids.is_empty():
				var pick_f: String = major_fids[rng.randi_range(0, major_fids.size() - 1)]
				var mix_pool: Array[Dictionary] = []
				for mu2 in registry.get_units_by_faction(pick_f):
					var t2: int = int(mu2.get("tier", 1))
					if t2 == 2 or t2 == 3:
						mix_pool.append(mu2)
				if not mix_pool.is_empty():
					_append_tavern_offer(mix_pool[rng.randi_range(0, mix_pool.size() - 1)], hire_costs, cav_hire_mult, rng)
		elif faction_id == "whitegull":
			var port_fids: Array[String] = ["aurelia", "valgard", "frostmarch"]
			var pick_pf: String = port_fids[rng.randi_range(0, port_fids.size() - 1)]
			var p_pool: Array[Dictionary] = []
			for pu in registry.get_units_by_faction(pick_pf):
				var pt: int = int(pu.get("tier", 1))
				if pt == 2 or pt == 3:
					p_pool.append(pu)
			if not p_pool.is_empty():
				_append_tavern_offer(p_pool[rng.randi_range(0, p_pool.size() - 1)], hire_costs, cav_hire_mult, rng)
		else:
			var local_pool: Array[Dictionary] = []
			for u in registry.get_units_by_faction(faction_id):
				var t: int = int(u.get("tier", 1))
				if t == 2 or t == 3:
					local_pool.append(u)
			if not local_pool.is_empty():
				var lidx: int = rng.randi_range(0, local_pool.size() - 1)
				_append_tavern_offer(local_pool[lidx], hire_costs, cav_hire_mult, rng)

		var merc_pool: Array[Dictionary] = []
		for mu in registry.get_units_by_faction("mercenaries"):
			var mt: int = int(mu.get("tier", 2))
			if mt >= 2 and mt <= 4:
				merc_pool.append(mu)
		var want_mercs: int = 3 if faction_id == "whitegull" else 2
		var merc_picks: int = mini(want_mercs, merc_pool.size())
		for _mi in range(merc_picks):
			var midx: int = rng.randi_range(0, merc_pool.size() - 1)
			var mudef: Dictionary = merc_pool[midx]
			merc_pool.remove_at(midx)
			_append_tavern_offer(mudef, hire_costs, cav_hire_mult, rng)


func _append_tavern_offer(udef: Dictionary, hire_costs: Dictionary, cav_hire_mult: float, rng: RandomNumberGenerator) -> void:
	var tier: int = int(udef.get("tier", 2))
	var default_cost: int = maxi(25, int(udef.get("wage", 8)) * 7)
	var cost_u: float = float(hire_costs.get(str(tier), default_cost))
	if bool(udef.get("mounted", false)):
		cost_u *= cav_hire_mult
	var min_cnt: int = 2 if tier >= 4 else 3
	var max_cnt: int = 4 if tier >= 4 else 6
	tavern_mercenaries.append({
		"unit_id": String(udef.get("id", "")),
		"count": rng.randi_range(min_cnt, max_cnt),
		"cost_per_unit": maxi(20, int(round(cost_u))),
	})


func get_market_stock(item_id: String) -> int:
	return maxi(0, int(market_stock.get(item_id, 0)))


func get_market_target_stock(item_id: String, fallback: int = 8) -> int:
	return maxi(1, int(market_target_stock.get(item_id, fallback)))


func get_item_local_price_float(item_spec: Dictionary, catalog: ItemCatalog, stock_override: int = -1) -> float:
	## Dynamic regional + supply/demand unit price before buy/sell spread & Trade skill.
	var iid: String = String(item_spec.get("id", ""))
	var base_p: float = float(item_spec.get("base_price", 30))
	var irules: Dictionary = catalog.rules if catalog != null else {}

	var producers: Array = item_spec.get("producer_factions", []) as Array
	var consumers: Array = item_spec.get("consumer_factions", []) as Array
	var regional_mult: float = 1.0
	var culture: String = faction_id if _market_culture.is_empty() else _market_culture
	if producers.has(culture):
		regional_mult = float(irules.get("market_producer_price_mult", 0.78))
	elif consumers.has(culture):
		regional_mult = float(irules.get("market_consumer_price_mult", 1.24))

	var target: int = maxi(1, int(market_target_stock.get(iid, 8)))
	var cur_stock: int = stock_override if stock_override >= 0 else get_market_stock(iid)
	var stock_ratio: float = float(cur_stock) / float(target)
	var sensitivity: float = float(irules.get("market_stock_price_sensitivity", 0.36))
	var min_m: float = float(irules.get("market_price_mult_min", 0.65))
	var max_m: float = float(irules.get("market_price_mult_max", 1.62))
	var supply_mult: float = clampf(1.0 + (1.0 - stock_ratio) * sensitivity, min_m, max_m)
	var prosp_mult: float = clampf(1.04 - (prosperity - 1.0) * 0.16, 0.94, 1.08)
	return maxf(6.0, base_p * regional_mult * supply_mult * prosp_mult)


func get_item_buy_price(item_spec: Dictionary, catalog: ItemCatalog, mods: Dictionary = {}, stock_override: int = -1) -> int:
	var irules: Dictionary = catalog.rules if catalog != null else {}
	var local_p: float = get_item_local_price_float(item_spec, catalog, stock_override)
	var buy_spread: float = float(irules.get("market_buy_spread_base", 1.06))
	var trade_buy_mult: float = clampf(float(mods.get("buy_price_mult", 1.0)), 0.72, 1.05)
	return maxi(5, int(round(local_p * buy_spread * trade_buy_mult)))


func get_item_sell_price(item_spec: Dictionary, catalog: ItemCatalog, mods: Dictionary = {}, stock_override: int = -1) -> int:
	## Marginal sell price for adding 1 unit into town stock (S -> S + 1).
	## Evaluated at post-sale stock (S + 1) so buying from S+1 -> S and selling back S -> S+1
	## always compares against the exact same stock slot, making same-town arbitrage mathematically impossible.
	var iid: String = String(item_spec.get("id", ""))
	var cur_stock: int = stock_override if stock_override >= 0 else get_market_stock(iid)
	var post_sale_stock: int = cur_stock + 1
	var irules: Dictionary = catalog.rules if catalog != null else {}
	var local_p: float = get_item_local_price_float(item_spec, catalog, post_sale_stock)
	var sell_spread: float = float(irules.get("market_sell_spread_base", 0.84))
	var trade_sell_mult: float = float(mods.get("sell_price_mult", 1.0))
	var cat: String = String(item_spec.get("category", "food"))
	if cat == "trade" or cat == "mount":
		trade_sell_mult *= float(mods.get("trade_sell_bonus_mult", 1.0))
	var raw_sell: int = maxi(4, int(round(local_p * sell_spread * trade_sell_mult)))
	# Never allow selling a unit back into slot (S+1) to exceed the buy price of slot (S+1)
	var buy_p: int = get_item_buy_price(item_spec, catalog, mods, post_sale_stock)
	return mini(raw_sell, maxi(4, buy_p - 1))


func get_price_hint(item_spec: Dictionary, catalog: ItemCatalog, is_buying: bool, mods: Dictionary = {}) -> Dictionary:
	var hint_lv: int = int(mods.get("price_hint_level", 0))
	var base_p: float = maxf(1.0, float(item_spec.get("base_price", 30)))
	var price: int = get_item_buy_price(item_spec, catalog, mods) if is_buying else get_item_sell_price(item_spec, catalog, mods)
	var pct_diff: int = int(round(((float(price) - base_p) / base_p) * 100.0))

	if hint_lv <= 0:
		return {"show": false, "tier": "neutral", "pct_diff": pct_diff, "label_zh": ""}

	var tier: String = "neutral"
	if is_buying:
		if float(price) <= base_p * 0.90:
			tier = "good"
		elif float(price) >= base_p * 1.12:
			tier = "bad"
	else:
		if float(price) >= base_p * 1.05:
			tier = "good"
		elif float(price) <= base_p * 0.82:
			tier = "bad"

	var label: String = ""
	if hint_lv >= 2:
		var sign_s: String = "+" if pct_diff > 0 else ""
		var tag_s: String = ""
		if is_buying:
			tag_s = "低价" if tier == "good" else ("偏贵" if tier == "bad" else "平价")
		else:
			tag_s = "高收" if tier == "good" else ("压价" if tier == "bad" else "平价")
		label = "%s %s%d%%" % [tag_s, sign_s, pct_diff]
	else:
		if is_buying:
			label = "低价" if tier == "good" else ("偏贵" if tier == "bad" else "平价")
		else:
			label = "高收" if tier == "good" else ("压价" if tier == "bad" else "平价")

	return {
		"show": true,
		"tier": tier,
		"pct_diff": pct_diff,
		"label_zh": label,
	}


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
		"schema_version": 4,
		"id": id,
		"name_zh": name_zh,
		"name_en": name_en,
		"kind": kind,
		"faction_id": faction_id,
		"owner_lord_id": owner_lord_id,
		"bound_to": bound_to,
		"last_capture_day": last_capture_day,
		"battle_template": battle_template,
		"garrison_troops": garrison_troops.duplicate(true),
		"garrison_last_weekly_wage": garrison_last_weekly_wage,
		"garrison_prisoners": garrison_prisoners.duplicate(true),
		"dungeon_lords": dungeon_lords.duplicate(true),
		"food_store": food_store,
		"food_store_max": food_store_max,
		"completed_buildings": completed_buildings.duplicate(),
		"building_queue": building_queue.duplicate(true),
		"workshop_id": workshop_id,
		"workshop_last_profit": workshop_last_profit,
		"pos": [pos.x, pos.y],
		"prosperity": prosperity,
		"region_zh": region_zh,
		"description_zh": description_zh,
		"notable": notable.duplicate(true),
		"recruits_unit_id": recruits_unit_id,
		"recruits_available": recruits_available,
		"recruits_max": recruits_max,
		"recruit_cost": recruit_cost,
		"market_stock": market_stock.duplicate(true),
		"market_target_stock": market_target_stock.duplicate(true),
		"tavern_mercenaries": tavern_mercenaries.duplicate(true),
		"tavern_companions": comp_arr,
		"offered_bounty": offered_bounty.duplicate(true),
		"raided_until_hour": raided_until_hour,
	}


static func from_dict(d: Dictionary, registry: DataRegistry = null) -> CampaignSettlement:
	var s: CampaignSettlement = CampaignSettlement.new()
	s.id = String(d.get("id", ""))
	s.name_zh = String(d.get("name_zh", s.id))
	s.name_en = String(d.get("name_en", s.id))
	s.kind = String(d.get("kind", "village"))
	s.faction_id = String(d.get("faction_id", "aurelia"))
	if registry != null:
		s._market_culture = registry.faction_culture(s.faction_id)
	s.owner_lord_id = String(d.get("owner_lord_id", ""))
	s.bound_to = String(d.get("bound_to", ""))
	s.last_capture_day = int(d.get("last_capture_day", -1))
	s.battle_template = String(d.get("battle_template", ""))
	s.garrison_troops = CampaignParty.troop_stacks_from_dict(d.get("garrison_troops", []) as Array)
	s.garrison_last_weekly_wage = int(d.get("garrison_last_weekly_wage", 0))
	s.garrison_prisoners.clear()
	for gp_var in (d.get("garrison_prisoners", []) as Array):
		if gp_var is Dictionary:
			var gp: Dictionary = gp_var as Dictionary
			var gp_uid: String = String(gp.get("unit_id", ""))
			var gp_cnt: int = int(gp.get("count", 0))
			if not gp_uid.is_empty() and gp_cnt > 0:
				s.garrison_prisoners.append({"unit_id": gp_uid, "count": gp_cnt})
	s.dungeon_lords.clear()
	for dl_var in (d.get("dungeon_lords", []) as Array):
		if dl_var is Dictionary:
			s.add_dungeon_lord(dl_var as Dictionary)
	s.food_store = maxf(0.0, float(d.get("food_store", 0.0)))
	s.food_store_max = maxf(0.0, float(d.get("food_store_max", 0.0)))
	for id: Variant in d.get("completed_buildings", []):
		if id is String and not id.is_empty() and not s.completed_buildings.has(id):
			s.completed_buildings.append(id)
	for row: Variant in d.get("building_queue", []):
		if row is Dictionary and not String(row.get("building_id", "")).is_empty():
			s.building_queue.append({"building_id": String(row["building_id"]), "days_left": maxi(1, int(row.get("days_left", 1)))})
	s.workshop_id = String(d.get("workshop_id", "")) if s.kind == "town" else ""
	s.workshop_last_profit = maxi(0, int(d.get("workshop_last_profit", 0)))
	var pos_arr: Array = d.get("pos", [0.0, 0.0]) as Array
	if pos_arr.size() >= 2:
		s.pos = Vector2(float(pos_arr[0]), float(pos_arr[1]))
	s.prosperity = float(d.get("prosperity", 1.0))
	s.region_zh = String(d.get("region_zh", ""))
	s.description_zh = String(d.get("description_zh", ""))
	var nt_d: Variant = d.get("notable", {})
	s.notable = (nt_d as Dictionary).duplicate(true) if nt_d is Dictionary else {}
	s.recruits_unit_id = String(d.get("recruits_unit_id", ""))
	s.recruits_available = int(d.get("recruits_available", 0))
	s.recruits_max = int(d.get("recruits_max", 9))
	s.recruit_cost = int(d.get("recruit_cost", 18))
	s.raided_until_hour = maxf(0.0, float(d.get("raided_until_hour", 0.0)))

	s.market_stock.clear()
	if d.has("market_stock") and d["market_stock"] is Dictionary:
		var ms: Dictionary = d["market_stock"] as Dictionary
		for k in ms.keys():
			var item_id: String = ItemCatalog.resolve_legacy_item_id(String(k))
			s.market_stock[item_id] = int(s.market_stock.get(item_id, 0)) + maxi(0, int(ms[k]))
	elif d.has("market_food_stock") and d["market_food_stock"] is Dictionary:
		# Legacy v0.9 save fallback (will be top-filled with full 3-category market on CampaignWorld load)
		var mfs: Dictionary = d["market_food_stock"] as Dictionary
		for k in mfs.keys():
			var item_id: String = ItemCatalog.resolve_legacy_item_id(String(k))
			s.market_stock[item_id] = int(s.market_stock.get(item_id, 0)) + maxi(0, int(mfs[k]))

	s.market_target_stock.clear()
	if d.has("market_target_stock") and d["market_target_stock"] is Dictionary:
		var mts: Dictionary = d["market_target_stock"] as Dictionary
		for k in mts.keys():
			var item_id: String = ItemCatalog.resolve_legacy_item_id(String(k))
			s.market_target_stock[item_id] = int(s.market_target_stock.get(item_id, 0)) + maxi(1, int(mts[k]))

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
