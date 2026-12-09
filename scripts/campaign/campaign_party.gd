class_name CampaignParty
extends RefCounted
## Pure headless-safe simulation state for an overworld party (Player Mercenary Band or Roaming Bandit Party).
## v0.10.0: Tracks troops, Romance heroes, Party Roles (Scout/Quartermaster/Surgeon/Engineer),
## unified strategic inventory (Food, Trade Goods, Mounts & Pack Animals — no equipment or spoils bags),
## carry capacity, herd speed mechanics, prisoners, gold, morale, renown, and battle grouping preferences.

var id: String = ""
var name_zh: String = ""
var kind: String = "player" # "player" | "bandit" | "lord" | "caravan"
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
var target_battle_id: String = ""
var is_moving: bool = false
var ai_state: String = "patrol" # "patrol" | "chase" | "flee" | "hunt" | "replenish" | "trade" | "rest" | "battle"
var home_pos: Vector2 = Vector2.ZERO
var patrol_radius: float = 22.0
var ai_rethink_timer: float = 0.0
var ai_scan_cooldown_hours: float = 0.0
var encounter_cooldown: float = 0.0
## Transient A* waypoint path (recomputed on demand, never blocks save/load)
var nav_path: Array[Vector2] = []
var nav_repath_timer: float = 0.0

# Living Continent state (v0.10.1+: Lords, Caravans & Overworld AI Battles)
var active_battle_id: String = ""
var home_settlement_id: String = ""
var target_troop_count: int = 0
var rest_timer_hours: float = 0.0
var respawn_timer_hours: float = 0.0
var owner: String = "" # "player" on privately funded caravans.
var caravan_origin_id: String = ""
var caravan_dest_id: String = ""
var caravan_last_profit: int = 0
var caravan_trips_completed: int = 0
var lord_retinue_pool: Array[Dictionary] = []
var restrict_to_home_realm: bool = false
var preferred_goods: Array[String] = []

# Troop, hero & prisoner rosters
## Romance Heroes in party (Player protagonist + hired Tavern NPCs; rare bandit boss for bandits)
var heroes: Array[CampaignHero] = []
## Party Role assignments: role_id -> hero_id (empty string = Player Leader automatically covers role)
var party_roles: Dictionary = {
	"scout": "",
	"quartermaster": "",
	"surgeon": "",
	"engineer": "",
}
## Each entry: {"unit_id": String, "count": int, "wounded": int, "xp": int}
var troops: Array[Dictionary] = []
## Each entry: {"unit_id": String, "count": int}
var prisoners: Array[Dictionary] = []

# Player mercenary economy & strategic inventory (3 categories: food / trade / mount)
var gold: int = 650
var wage_arrears: int = 0
var morale: float = 72.0
var renown: int = 10
## Unified item inventory: item_id -> int quantity (whole packs/goods/animals)
var inventory: Dictionary = {}
## Weighted average purchase cost per owned item_id -> float (for Bannerlord profit-based Trade XP & UI display)
var inventory_avg_cost: Dictionary = {}
## Opened food pack fractional ration buffer: food_item_id -> float remaining rations in open pack
var food_partial_rations: Dictionary = {}
## Locked item IDs protected from bulk-sell & accidental selling: item_id -> true
var locked_items: Dictionary = {}
## Saved pre-battle grouping preference: [{"unit_id": String, "count": int, "formation_id": String, "is_commander": bool}]
var battle_groups_pref: Array[Dictionary] = []
## Saved pre-battle deployed hero IDs (max 3) & chosen battle commander hero ID
var battle_heroes_pref: Array[String] = []
var battle_commander_hero_id: String = ""

# Transient legacy migration buffers (only populated when loading pre-v0.10.0 saves)
var _legacy_food_inventory: Dictionary = {}
var _legacy_loot_gold: int = 0


# =========================================================================
# Troop, Prisoner & Hero Queries
# =========================================================================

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


func get_total_prisoner_ransom(registry: DataRegistry, rules: Dictionary, mods: Dictionary = {}) -> int:
	var ransom_tbl: Dictionary = rules.get("ransom_by_tier", {}) as Dictionary
	var gold_sum: int = 0
	for pr in prisoners:
		var uid: String = String(pr.get("unit_id", ""))
		var cnt: int = int(pr.get("count", 0))
		var udef: Dictionary = registry.get_unit(uid)
		var tier_k: String = str(int(udef.get("tier", 1)))
		gold_sum += int(ransom_tbl.get(tier_k, 35)) * cnt
	var mult: float = float(mods.get("ransom_mult", 1.0))
	return maxi(0, int(round(float(gold_sum) * mult)))


func get_party_limit(rules: Dictionary, mods: Dictionary = {}) -> int:
	var base_lim: int = int(rules.get("base_party_limit", 36))
	var per_slot: int = maxi(1, int(rules.get("renown_per_extra_slot", 4)))
	var skill_bonus: int = int(mods.get("party_limit_bonus", 0))
	if not mods.has("party_limit_bonus"):
		# Compute directly from heroes if caller did not precompute mods
		var ldr: CampaignHero = get_player_hero()
		var qm: CampaignHero = get_role_holder("quartermaster")
		var sk_l: int = ldr.get_skill("leadership") if ldr != null else 0
		var sk_s: int = qm.get_skill("steward") if qm != null else 0
		skill_bonus = int(floor(float(sk_l) * 0.65 + float(sk_s) * 0.75))
	return base_lim + (renown / per_slot) + skill_bonus


func get_prisoner_limit(rules: Dictionary, mods: Dictionary = {}) -> int:
	var base_p: int = int(rules.get("base_prisoner_limit", 16))
	return base_p + (renown / 15) + int(mods.get("prisoner_limit_bonus", 0))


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


func get_ready_heroes() -> Array[CampaignHero]:
	var out: Array[CampaignHero] = []
	for h in heroes:
		if h.is_combat_ready():
			out.append(h)
	return out


func has_combat_capable_forces() -> bool:
	return get_ready_troops() > 0 or not get_ready_heroes().is_empty()


func get_player_hero() -> CampaignHero:
	for h in heroes:
		if h.is_player:
			return h
	return null


func get_primary_lord_hero() -> CampaignHero:
	for h in heroes:
		if h.alive and h.is_lord:
			return h
	for h in heroes:
		if h.alive:
			return h
	return null


func is_active_on_map() -> bool:
	return ai_state != "exile" and respawn_timer_hours <= 0.001 and (get_total_troops() > 0 or not get_living_heroes().is_empty())


func is_player_caravan() -> bool:
	return kind == "caravan" and owner == "player"


func is_in_overworld_battle() -> bool:
	return not active_battle_id.is_empty()


func get_total_cargo_units(catalog: ItemCatalog) -> int:
	if catalog == null:
		return 0
	var total: int = 0
	for iid_var in inventory.keys():
		var iid: String = String(iid_var)
		var spec: Dictionary = catalog.get_item(iid)
		if String(spec.get("category", "")) != "mount":
			total += maxi(0, int(inventory[iid_var]))
	return total


func has_any_wounded_hero() -> bool:
	for h in heroes:
		if h.alive and (not h.resilient or h.wounded_days > 0.01 or h.hp_ratio < 0.99):
			return true
	return false


func has_any_hero_progression_pending(skill_data: Dictionary = {}) -> bool:
	for h in heroes:
		if h.alive and h.has_unspent_points(skill_data):
			return true
	return false


func get_companion_relationship_summary() -> Dictionary:
	## Evaluates active ally (+3.0 morale) and rival (-3.5 morale) pairs among living companions.
	var living_by_id: Dictionary = {}
	for h in heroes:
		if h.alive and not h.is_player:
			living_by_id[h.id] = h
	var ally_pairs: Array[Array] = []
	var rival_pairs: Array[Array] = []
	var seen_ally: Dictionary = {}
	var seen_rival: Dictionary = {}
	for hid_var in living_by_id.keys():
		var hid: String = String(hid_var)
		var h: CampaignHero = living_by_id[hid] as CampaignHero
		if not h.ally_id.is_empty() and living_by_id.has(h.ally_id):
			var k: String = (hid + "|" + h.ally_id) if hid < h.ally_id else (h.ally_id + "|" + hid)
			if not seen_ally.has(k):
				seen_ally[k] = true
				var ah: CampaignHero = living_by_id[h.ally_id] as CampaignHero
				ally_pairs.append([h.name_zh, ah.name_zh])
		if not h.rival_id.is_empty() and living_by_id.has(h.rival_id):
			var rk: String = (hid + "|" + h.rival_id) if hid < h.rival_id else (h.rival_id + "|" + hid)
			if not seen_rival.has(rk):
				seen_rival[rk] = true
				var rh: CampaignHero = living_by_id[h.rival_id] as CampaignHero
				rival_pairs.append([h.name_zh, rh.name_zh])
	var delta: float = float(ally_pairs.size()) * 3.0 - float(rival_pairs.size()) * 3.5
	return {
		"ally_pairs": ally_pairs,
		"rival_pairs": rival_pairs,
		"morale_delta": delta,
	}


# =========================================================================
# Party Roles (Scout / Quartermaster / Surgeon / Engineer)
# =========================================================================

func set_party_role(role_id: String, hero_id: String) -> bool:
	if not SkillSystem.PARTY_ROLE_TO_SKILL.has(role_id):
		return false
	if hero_id.is_empty():
		party_roles[role_id] = ""
		return true
	var h: CampaignHero = get_hero(hero_id)
	if h == null or not h.alive:
		return false
	party_roles[role_id] = hero_id
	return true


func clear_roles_for_hero(hero_id: String) -> void:
	for rid in SkillSystem.PARTY_ROLE_TO_SKILL.keys():
		if String(party_roles.get(rid, "")) == hero_id:
			party_roles[rid] = ""


func get_role_holder(role_id: String) -> CampaignHero:
	var assigned_id: String = String(party_roles.get(role_id, ""))
	if not assigned_id.is_empty():
		var h: CampaignHero = get_hero(assigned_id)
		if h != null and h.alive:
			return h
	var ph: CampaignHero = get_player_hero()
	if ph != null and ph.alive:
		return ph
	var living: Array[CampaignHero] = get_living_heroes()
	return living[0] if not living.is_empty() else null


func get_hero_assigned_roles(hero_id: String) -> Array[String]:
	var out: Array[String] = []
	var ph: CampaignHero = get_player_hero()
	for rid_var in SkillSystem.PARTY_ROLE_TO_SKILL.keys():
		var rid: String = String(rid_var)
		var assigned: String = String(party_roles.get(rid, ""))
		if assigned == hero_id:
			out.append(rid)
		elif assigned.is_empty() and ph != null and ph.id == hero_id:
			out.append(rid)
	return out


func get_troop_stack(unit_id: String) -> Dictionary:
	return find_troop_stack(troops, unit_id)


static func find_troop_stack(stacks: Array[Dictionary], unit_id: String) -> Dictionary:
	for st in stacks:
		if String(st.get("unit_id", "")) == unit_id:
			return st
	return {}


func add_troops(unit_id: String, count: int, wounded: int = 0, xp: int = 0) -> void:
	add_to_troop_stacks(troops, unit_id, count, wounded, xp)


static func add_to_troop_stacks(stacks: Array[Dictionary], unit_id: String, count: int, wounded: int = 0, xp: int = 0) -> void:
	if unit_id.is_empty() or count <= 0:
		return
	var clamped_w: int = clampi(wounded, 0, count)
	for st in stacks:
		if String(st.get("unit_id", "")) == unit_id:
			st["count"] = int(st.get("count", 0)) + count
			st["wounded"] = clampi(int(st.get("wounded", 0)) + clamped_w, 0, int(st["count"]))
			st["xp"] = maxi(0, int(st.get("xp", 0)) + xp)
			return
	stacks.append({
		"unit_id": unit_id,
		"count": count,
		"wounded": clamped_w,
		"xp": maxi(0, xp),
	})


func remove_troops(unit_id: String, count: int, prefer_healthy: bool = false) -> int:
	return remove_from_troop_stacks(troops, unit_id, count, prefer_healthy)


static func remove_from_troop_stacks(stacks: Array[Dictionary], unit_id: String, count: int, prefer_healthy: bool = false) -> int:
	if count <= 0:
		return 0
	for i in range(stacks.size()):
		var st: Dictionary = stacks[i]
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
			var w_removed: int = mini(cur_w, rem)
			new_w = mini(cur_w - w_removed, new_c)
		if new_c <= 0:
			stacks.remove_at(i)
		else:
			var old_xp: int = maxi(0, int(st.get("xp", 0)))
			var new_xp: int = floori(float(old_xp) * float(new_c) / float(cur_c))
			st["count"] = new_c
			st["wounded"] = clampi(new_w, 0, new_c)
			st["xp"] = maxi(0, new_xp)
			stacks[i] = st
		return rem
	return 0


func wound_troops(unit_id: String, count: int) -> int:
	## Marks healthy troops wounded without changing headcount; returns the actual increase.
	if count <= 0:
		return 0
	for st in troops:
		if String(st.get("unit_id", "")) == unit_id:
			var current: int = int(st.get("wounded", 0))
			var next: int = clampi(current + count, 0, int(st.get("count", 0)))
			st["wounded"] = next
			return next - current
	return 0


static func get_unit_xp_req(unit_id: String, registry: DataRegistry, rules: Dictionary) -> int:
	if registry == null or unit_id.is_empty():
		return 0
	var udef: Dictionary = registry.get_unit(unit_id)
	if udef.is_empty():
		return 0
	var upgrades: Array = udef.get("upgrade_to", []) as Array
	if upgrades.is_empty():
		return 0
	var tier_key: String = str(int(udef.get("tier", 1)))
	var thresholds: Dictionary = rules.get("xp_upgrade_thresholds", {}) as Dictionary
	return maxi(1, int(thresholds.get(tier_key, 100)))


func clamp_troop_xp(unit_id: String, registry: DataRegistry, rules: Dictionary) -> void:
	if registry == null or unit_id.is_empty():
		return
	var xp_req: int = get_unit_xp_req(unit_id, registry, rules)
	for i in range(troops.size()):
		if String(troops[i].get("unit_id", "")) == unit_id:
			var cnt: int = maxi(0, int(troops[i].get("count", 0)))
			troops[i]["xp"] = clampi(int(troops[i].get("xp", 0)), 0, cnt * xp_req)
			return


func add_xp(unit_id: String, amount: int, registry: DataRegistry = null, rules: Dictionary = {}) -> void:
	if amount <= 0:
		return
	for i in range(troops.size()):
		if String(troops[i].get("unit_id", "")) == unit_id:
			troops[i]["xp"] = int(troops[i].get("xp", 0)) + amount
			if registry != null:
				clamp_troop_xp(unit_id, registry, rules)
			return


func add_prisoners(unit_id: String, count: int, max_prisoners: int, origin: String = "") -> int:
	if unit_id.is_empty() or count <= 0:
		return 0
	var room: int = maxi(0, max_prisoners - get_total_prisoners())
	var add_n: int = mini(count, room)
	if add_n <= 0:
		return 0
	for i in range(prisoners.size()):
		if String(prisoners[i].get("unit_id", "")) == unit_id and String(prisoners[i].get("origin", "")) == origin:
			prisoners[i]["count"] = int(prisoners[i].get("count", 0)) + add_n
			return add_n
	var row: Dictionary = {"unit_id": unit_id, "count": add_n}
	if not origin.is_empty():
		row["origin"] = origin
	prisoners.append(row)
	return add_n


func remove_prisoners(unit_id: String, count: int) -> int:
	if unit_id.is_empty() or count <= 0:
		return 0
	var remaining: int = count
	var removed_total: int = 0
	var i: int = 0
	while i < prisoners.size() and remaining > 0:
		if String(prisoners[i].get("unit_id", "")) != unit_id:
			i += 1
			continue
		var cur_c: int = int(prisoners[i].get("count", 0))
		var rem: int = mini(remaining, cur_c)
		var left: int = cur_c - rem
		remaining -= rem
		removed_total += rem
		if left <= 0:
			prisoners.remove_at(i)
		else:
			prisoners[i]["count"] = left
			i += 1
	return removed_total


# =========================================================================
# Unified Strategic Inventory: Food, Trade Goods, Mounts & Carry Weight
# =========================================================================

func get_item_count(item_id: String) -> int:
	return maxi(0, int(inventory.get(item_id, 0)))


func add_item(item_id: String, count: int) -> void:
	if item_id.is_empty() or count <= 0:
		return
	inventory[item_id] = get_item_count(item_id) + count


func remove_item(item_id: String, count: int) -> int:
	if item_id.is_empty() or count <= 0:
		return 0
	var cur: int = get_item_count(item_id)
	var rem: int = mini(cur, count)
	if rem <= 0:
		return 0
	var left: int = cur - rem
	if left <= 0:
		inventory.erase(item_id)
		inventory_avg_cost.erase(item_id)
	else:
		inventory[item_id] = left
	return rem


func record_item_purchase(item_id: String, added_qty: int, total_gold_spent: int, fallback_price: float = 30.0) -> void:
	## Updates weighted average unit acquisition cost after buying added_qty units (called BEFORE add_item).
	if item_id.is_empty() or added_qty <= 0 or total_gold_spent <= 0:
		return
	var prev_qty: int = get_item_count(item_id)
	var prev_avg: float = float(inventory_avg_cost.get(item_id, fallback_price))
	var new_qty: int = prev_qty + added_qty
	inventory_avg_cost[item_id] = (prev_avg * float(prev_qty) + float(total_gold_spent)) / float(maxi(1, new_qty))


func get_item_avg_cost(item_id: String, fallback_price: float = 30.0) -> float:
	if inventory_avg_cost.has(item_id):
		return maxf(1.0, float(inventory_avg_cost[item_id]))
	return maxf(1.0, fallback_price)


func get_inventory_weight(catalog: ItemCatalog) -> float:
	if catalog == null:
		return 0.0
	var total: float = 0.0
	for iid_var in inventory.keys():
		var iid: String = String(iid_var)
		var cnt: int = int(inventory[iid_var])
		if cnt <= 0:
			continue
		var spec: Dictionary = catalog.get_item(iid)
		total += float(spec.get("weight", 0.0)) * float(cnt)
	# Include proportional weight of opened food packs
	for fid_var in food_partial_rations.keys():
		var fid: String = String(fid_var)
		var rem_r: float = maxf(0.0, float(food_partial_rations[fid_var]))
		if rem_r <= 0.05:
			continue
		var spec: Dictionary = catalog.get_item(fid)
		var pack_r: float = maxf(1.0, float(spec.get("rations", 14.0)))
		total += float(spec.get("weight", 0.0)) * clampf(rem_r / pack_r, 0.0, 1.0)
	return total


func get_mount_summary(registry: DataRegistry, catalog: ItemCatalog) -> Dictionary:
	var pack_n: int = 0
	var riding_n: int = 0
	var warhorse_n: int = 0
	var carry_bonus: float = 0.0
	var total_animals: float = 0.0
	var riding_speed_sum: float = 0.0
	var riding_total: int = 0

	if catalog != null:
		for iid_var in inventory.keys():
			var iid: String = String(iid_var)
			var cnt: int = int(inventory[iid_var])
			if cnt <= 0:
				continue
			var spec: Dictionary = catalog.get_item(iid)
			if String(spec.get("category", "")) != "mount":
				continue
			var sub: String = String(spec.get("subkind", "pack"))
			if sub == "pack":
				pack_n += cnt
			elif sub == "warhorse":
				warhorse_n += cnt
			else:
				riding_n += cnt
			carry_bonus += float(spec.get("carry_bonus", 0.0)) * float(cnt)
			total_animals += float(spec.get("herd_weight", 1.0)) * float(cnt)
			if bool(spec.get("riding_bonus", false)):
				riding_total += cnt
				riding_speed_sum += float(spec.get("speed_bonus", 1.0)) * float(cnt)

	var total_tr: int = get_total_troops()
	var mounted_tr: int = 0
	if registry != null:
		for st in troops:
			var udef: Dictionary = registry.get_unit(String(st.get("unit_id", "")))
			if bool(udef.get("mounted", false)):
				mounted_tr += int(st.get("count", 0))
	var foot_tr: int = maxi(0, total_tr - mounted_tr)
	var mounted_foot: int = mini(foot_tr, riding_total)

	var irules: Dictionary = catalog.rules if catalog != null else {}
	var herd_limit: float = _compute_herd_limit(foot_tr, mounted_tr, get_living_heroes().size(), irules)
	var herd_excess: float = maxf(0.0, total_animals - herd_limit)
	var herd_pen: float = _compute_herd_penalty_from_excess(herd_excess, irules)
	var foot_speed_bonus: float = _compute_foot_mount_bonus(mounted_foot, total_tr, riding_total, riding_speed_sum, irules)

	return {
		"pack_count": pack_n,
		"riding_count": riding_n,
		"warhorse_count": warhorse_n,
		"total_riding": riding_total,
		"total_animals": int(round(total_animals)),
		"carry_bonus": carry_bonus,
		"foot_soldiers": foot_tr,
		"mounted_soldiers": mounted_tr,
		"mounted_foot_soldiers": mounted_foot,
		"herd_limit": int(floor(herd_limit)),
		"herd_excess": int(ceil(herd_excess)),
		"herd_penalty": herd_pen,
		"foot_speed_bonus": foot_speed_bonus,
	}


func get_carry_capacity(catalog: ItemCatalog, mods: Dictionary = {}) -> float:
	var irules: Dictionary = catalog.rules if catalog != null else {}
	var mount_carry: float = 0.0
	if catalog != null:
		for iid_var in inventory.keys():
			var cnt: int = int(inventory[iid_var])
			if cnt <= 0:
				continue
			var spec: Dictionary = catalog.get_item(String(iid_var))
			if String(spec.get("category", "")) == "mount":
				mount_carry += float(spec.get("carry_bonus", 0.0)) * float(cnt)
	var skill_c: float = float(mods.get("carry_weight_bonus", 0.0))
	return _compute_base_carry_capacity(get_total_troops(), get_living_heroes().size(), mount_carry, irules, skill_c)


func is_overweight(catalog: ItemCatalog, mods: Dictionary = {}) -> bool:
	return get_inventory_weight(catalog) > get_carry_capacity(catalog, mods) + 0.01


func get_food_rations_for(food_id: String, catalog: ItemCatalog) -> float:
	if catalog == null:
		return 0.0
	var spec: Dictionary = catalog.get_item(food_id)
	if String(spec.get("category", "")) != "food":
		return 0.0
	var pack_r: float = float(spec.get("rations", 14.0))
	var whole: int = get_item_count(food_id)
	var partial: float = maxf(0.0, float(food_partial_rations.get(food_id, 0.0)))
	return float(whole) * pack_r + partial


func get_total_food_rations(catalog: ItemCatalog) -> float:
	if catalog == null:
		return 0.0
	var total: float = 0.0
	for fspec in catalog.get_food_items():
		var fid: String = String(fspec.get("id", ""))
		total += get_food_rations_for(fid, catalog)
	return total


func get_food_variety_count(catalog: ItemCatalog) -> int:
	if catalog == null:
		return 0
	var n: int = 0
	for fspec in catalog.get_food_items():
		var fid: String = String(fspec.get("id", ""))
		if get_food_rations_for(fid, catalog) >= 0.25:
			n += 1
	return n


func get_food_morale_bonus(catalog: ItemCatalog, mods: Dictionary = {}) -> float:
	if catalog == null:
		return 0.0
	var bonus: float = 0.0
	for fspec in catalog.get_food_items():
		var fid: String = String(fspec.get("id", ""))
		if get_food_rations_for(fid, catalog) >= 0.25:
			bonus += float(fspec.get("morale_bonus", 1.0))
	var mult: float = float(mods.get("food_variety_morale_mult", 1.0))
	return bonus * mult


func add_food_rations(food_id: String, rations: float, catalog: ItemCatalog) -> void:
	## Helper that converts a ration amount into whole packs + partial buffer (useful for tests/migration).
	if catalog == null or food_id.is_empty() or rations <= 0.0:
		return
	var spec: Dictionary = catalog.get_item(food_id)
	if String(spec.get("category", "")) != "food":
		return
	var pack_r: float = maxf(1.0, float(spec.get("rations", 14.0)))
	var combined: float = maxf(0.0, float(food_partial_rations.get(food_id, 0.0))) + rations
	var whole_add: int = int(floor(combined / pack_r))
	var rem: float = combined - float(whole_add) * pack_r
	if whole_add > 0:
		add_item(food_id, whole_add)
	if rem >= 0.05:
		food_partial_rations[food_id] = rem
	else:
		food_partial_rations.erase(food_id)


func consume_food(amount: float, catalog: ItemCatalog) -> bool:
	## Consumes food proportionally across all available food varieties so Bannerlord food variety persists naturally.
	## Opens whole packs from inventory into food_partial_rations seamlessly.
	## Returns true if party was fully fed, false if starving.
	if amount <= 0.0001:
		return true
	if catalog == null:
		return false

	var avail_ids: Array[String] = []
	var avail_totals: Dictionary = {}
	var grand_total: float = 0.0
	for fspec in catalog.get_food_items():
		var fid: String = String(fspec.get("id", ""))
		var r: float = get_food_rations_for(fid, catalog)
		if r > 0.01:
			avail_ids.append(fid)
			avail_totals[fid] = r
			grand_total += r

	if grand_total <= 0.01:
		food_partial_rations.clear()
		return false

	var ratio: float = minf(1.0, amount / grand_total)
	for fid in avail_ids:
		var spec: Dictionary = catalog.get_item(fid)
		var pack_r: float = maxf(1.0, float(spec.get("rations", 14.0)))
		var cur_total: float = float(avail_totals[fid])
		var remain_total: float = maxf(0.0, cur_total * (1.0 - ratio))
		if remain_total < 0.05:
			inventory.erase(fid)
			inventory_avg_cost.erase(fid)
			food_partial_rations.erase(fid)
		else:
			var whole_packs: int = int(floor(remain_total / pack_r))
			var rem_partial: float = remain_total - float(whole_packs) * pack_r
			if whole_packs > 0:
				inventory[fid] = whole_packs
			else:
				inventory.erase(fid)
				inventory_avg_cost.erase(fid)
			if rem_partial >= 0.05:
				food_partial_rations[fid] = rem_partial
			else:
				food_partial_rations.erase(fid)

	return grand_total >= amount - 0.001


func get_daily_food_need(rules: Dictionary, mods: Dictionary = {}, is_camping: bool = false) -> float:
	var per_man: float = float(rules.get("food_per_soldier_per_day", 0.22))
	var heads: int = get_total_troops() + maxi(1, get_living_heroes().size())
	var mult: float = float(mods.get("food_consumption_mult", 1.0))
	if is_camping:
		mult *= float(mods.get("camp_food_mult", 1.0))
	return maxf(0.4, float(heads) * per_man * mult)


func get_food_days_remaining(rules: Dictionary, catalog: ItemCatalog, mods: Dictionary = {}, is_camping: bool = false) -> float:
	var daily: float = get_daily_food_need(rules, mods, is_camping)
	if daily <= 0.001:
		return 99.0
	return get_total_food_rations(catalog) / daily


# =========================================================================
# Wages, Combat Strength & Map Speed (with Cavalry Higher Upkeep & Mounts)
# =========================================================================

static func get_unit_weekly_wage(udef: Dictionary, rules: Dictionary = {}) -> int:
	var base_w: float = float(udef.get("wage", 5))
	if bool(udef.get("mounted", false)):
		var cav_mult: float = float(rules.get("cavalry_wage_mult", 1.25))
		return maxi(1, int(round(base_w * cav_mult)))
	return maxi(1, int(round(base_w)))


func get_weekly_wage(registry: DataRegistry, rules: Dictionary = {}, mods: Dictionary = {}) -> int:
	var total: int = 0
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		var cnt: int = int(st.get("count", 0))
		var udef: Dictionary = registry.get_unit(uid)
		total += get_unit_weekly_wage(udef, rules) * cnt
	for h in heroes:
		if h.alive and not h.is_player:
			total += h.weekly_wage
	var discount: float = clampf(float(mods.get("wage_discount", 0.0)), 0.0, 0.48)
	return maxi(0, int(round(float(total) * (1.0 - discount))))


func get_combat_strength(registry: DataRegistry, hero_rules: Dictionary = {}) -> float:
	## Weighted power estimate used by bandit chase/flee AI and encounter UI.
	var total: float = 0.0
	for st in troops:
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready <= 0:
			continue
		var udef: Dictionary = registry.get_unit(String(st.get("unit_id", "")))
		total += DataRegistry.estimate_troop_strength(udef, ready)
	for h in heroes:
		if h.alive:
			total += h.get_combat_strength(hero_rules)
	return total


const MAP_SPEED_BASE: float = 5.6
const MAP_SPEED_CAV_BONUS: float = 2.2
const MAP_SPEED_PRISONER_PER_HEAD: float = 0.045
const MAP_SPEED_PRISONER_MAX: float = 0.85
const MAP_SPEED_WOUND_MAX: float = 0.75
const MAP_SPEED_MORALE_SLOPE: float = 0.014
const MAP_SPEED_MORALE_MIN: float = -0.45
const MAP_SPEED_MORALE_MAX: float = 0.85
const MAP_SPEED_BANDIT_MULT: float = 0.94
const MAP_SPEED_LORD_MULT: float = 1.04
const MAP_SPEED_CARAVAN_MULT: float = 0.86
const MAP_SPEED_SIZE_PENALTY_POWER: float = 0.60
const MAP_SPEED_SIZE_PENALTY_COEFF: float = 0.15
const MAP_SPEED_SIZE_PENALTY_MAX: float = 3.30
const MAP_SPEED_MIN_SPEED: float = 1.65


static func _get_map_speed_rules(rules: Dictionary) -> Dictionary:
	if rules.has("map_speed") and rules["map_speed"] is Dictionary:
		return rules["map_speed"] as Dictionary
	return {}


static func _compute_herd_limit(foot_tr: int, mounted_tr: int, living_heroes: int, irules: Dictionary) -> float:
	var min_free: float = float(irules.get("herd_min_free_animals", 6))
	var per_foot: float = float(irules.get("herd_animals_per_footman", 2.0))
	var per_cav: float = float(irules.get("herd_animals_per_cavalry", 3.0))
	return maxf(min_free, float(foot_tr) * per_foot + float(mounted_tr) * per_cav + float(living_heroes) * 2.0)


static func _compute_herd_penalty_from_excess(herd_excess: float, irules: Dictionary) -> float:
	return clampf(
		herd_excess * float(irules.get("herd_penalty_per_excess", 0.06)),
		0.0,
		float(irules.get("herd_penalty_max", 1.6))
	)


static func _compute_foot_mount_bonus(mounted_foot: int, total_tr: int, riding_total: int, riding_speed_sum: float, irules: Dictionary) -> float:
	var max_foot_spd: float = float(irules.get("foot_mount_max_speed_bonus", 1.35))
	var avg_quality: float = (riding_speed_sum / float(riding_total)) if riding_total > 0 else 1.0
	var foot_ratio: float = float(mounted_foot) / float(maxi(1, total_tr))
	return clampf(foot_ratio * max_foot_spd * clampf(avg_quality, 0.85, 1.35), 0.0, max_foot_spd * 1.25)


static func _compute_base_carry_capacity(total_tr: int, living_heroes: int, mount_carry: float, irules: Dictionary, skill_bonus: float = 0.0) -> float:
	var base_c: float = float(irules.get("base_carry_weight", 85.0))
	var per_man: float = float(irules.get("carry_per_soldier", 12.0))
	var per_hero: float = float(irules.get("carry_per_hero", 20.0))
	return base_c + float(total_tr) * per_man + float(living_heroes) * per_hero + mount_carry + skill_bonus


static func _compute_overweight_penalty(used_w: float, max_w: float, irules: Dictionary, pen_mult: float = 1.0) -> float:
	if used_w <= max_w:
		return 0.0
	var scale: float = float(irules.get("overweight_speed_penalty_scale", 2.4))
	var cap_p: float = float(irules.get("overweight_speed_penalty_max", 2.6))
	return clampf((used_w / max_w - 1.0) * scale, 0.0, cap_p) * pen_mult


static func _compute_size_penalty(eff_total: int, ms_rules: Dictionary) -> float:
	if eff_total <= 0:
		return 0.0
	var sp_power: float = float(ms_rules.get("size_penalty_power", MAP_SPEED_SIZE_PENALTY_POWER))
	var sp_coeff: float = float(ms_rules.get("size_penalty_coeff", MAP_SPEED_SIZE_PENALTY_COEFF))
	var sp_max: float = float(ms_rules.get("size_penalty_max", MAP_SPEED_SIZE_PENALTY_MAX))
	return clampf(pow(float(eff_total), sp_power) * sp_coeff, 0.0, sp_max)


static func _finalize_map_speed(pre_terrain: float, party_kind: String, eff_terrain_mult: float, ms_rules: Dictionary) -> float:
	var adjusted: float = pre_terrain
	if party_kind == "bandit":
		adjusted *= MAP_SPEED_BANDIT_MULT
	elif party_kind == "lord":
		adjusted *= MAP_SPEED_LORD_MULT
	elif party_kind == "caravan":
		adjusted *= MAP_SPEED_CARAVAN_MULT
	var min_spd: float = float(ms_rules.get("min_speed", MAP_SPEED_MIN_SPEED))
	return maxf(min_spd, adjusted * eff_terrain_mult)


func get_map_speed_breakdown(
	registry: DataRegistry,
	terrain_mult: float = 1.0,
	catalog: ItemCatalog = null,
	mods: Dictionary = {},
	terrain_feat: Dictionary = {},
	rules: Dictionary = {}
) -> Dictionary:
	var total: int = 0
	var mounted_n: int = 0
	var wounded_n: int = 0
	for st in troops:
		var cnt_st: int = int(st.get("count", 0))
		total += cnt_st
		wounded_n += int(st.get("wounded", 0))
		if registry != null:
			var udef: Dictionary = registry.get_unit(String(st.get("unit_id", "")))
			if bool(udef.get("mounted", false)):
				mounted_n += cnt_st
	var living_heroes: int = 0
	var mounted_heroes: int = 0
	for h in heroes:
		if h.alive:
			living_heroes += 1
			if h.mounted:
				mounted_heroes += 1
	var eff_total: int = total + living_heroes
	var eff_mounted: int = mounted_n + mounted_heroes
	var cav_ratio: float = float(eff_mounted) / float(maxi(1, eff_total))
	var cav_spd_mult: float = float(mods.get("cavalry_map_speed_mult", 1.0))
	var cav_bonus: float = cav_ratio * MAP_SPEED_CAV_BONUS * cav_spd_mult
	var base_spd: float = MAP_SPEED_BASE

	var mnt_sum: Dictionary = get_mount_summary(registry, catalog)
	var foot_mount_bonus: float = float(mnt_sum["foot_speed_bonus"])
	var herd_penalty: float = float(mnt_sum["herd_penalty"])

	var ms_rules: Dictionary = _get_map_speed_rules(rules)
	var scouting_bonus: float = float(mods.get("map_speed_flat", 0.0))
	var size_penalty: float = _compute_size_penalty(eff_total, ms_rules)
	var prisoner_penalty: float = clampf(float(get_total_prisoners()) * MAP_SPEED_PRISONER_PER_HEAD, 0.0, MAP_SPEED_PRISONER_MAX)
	var wounded_ratio: float = float(wounded_n) / float(maxi(1, total))
	var wound_penalty: float = wounded_ratio * MAP_SPEED_WOUND_MAX
	var morale_bonus: float = clampf((morale - 50.0) * MAP_SPEED_MORALE_SLOPE, MAP_SPEED_MORALE_MIN, MAP_SPEED_MORALE_MAX)

	# Overweight penalty (caravans manage pack trains automatically)
	var overweight_penalty: float = 0.0
	if catalog != null and kind != "caravan":
		var used_w: float = get_inventory_weight(catalog)
		var max_w: float = maxf(1.0, get_carry_capacity(catalog, mods))
		var pen_mult: float = float(mods.get("overweight_penalty_mult", 1.0))
		overweight_penalty = _compute_overweight_penalty(used_w, max_w, catalog.rules, pen_mult)

	# Apply Scouting terrain slowdown reduction (aligned with CampaignTerrain thresholds 4.2 / 0.58, CMP-09)
	var eff_terrain_mult: float = terrain_mult
	if eff_terrain_mult < 1.0:
		var slow_red: float = float(mods.get("terrain_slowdown_reduction", 0.0))
		if not terrain_feat.is_empty():
			var biome: String = String(terrain_feat.get("biome", "temperate"))
			var on_rd: bool = bool(terrain_feat.get("on_road", false))
			if float(terrain_feat.get("height", 0.0)) > 4.2 or (float(terrain_feat.get("forest_density", 0.0)) > 0.58 and not on_rd):
				slow_red += float(mods.get("mountain_forest_reduction", 0.0))
			if biome == "snow" or biome == "desert":
				slow_red += float(mods.get("snow_desert_reduction", 0.0))
		slow_red = clampf(slow_red, 0.0, 0.85)
		eff_terrain_mult = 1.0 - (1.0 - eff_terrain_mult) * (1.0 - slow_red)

	var pre_terrain: float = (
		base_spd + cav_bonus + foot_mount_bonus + scouting_bonus + morale_bonus
		- size_penalty - prisoner_penalty - wound_penalty - overweight_penalty - herd_penalty
	)
	var final_spd: float = _finalize_map_speed(pre_terrain, kind, eff_terrain_mult, ms_rules)

	return {
		"total": final_spd,
		"base": base_spd,
		"cavalry_bonus": cav_bonus,
		"foot_mount_bonus": foot_mount_bonus,
		"scouting_bonus": scouting_bonus,
		"morale_bonus": morale_bonus,
		"size_penalty": size_penalty,
		"prisoner_penalty": prisoner_penalty,
		"wound_penalty": wound_penalty,
		"overweight_penalty": overweight_penalty,
		"herd_penalty": herd_penalty,
		"terrain_mult": eff_terrain_mult,
	}


func get_map_speed(
	registry: DataRegistry,
	terrain_mult: float = 1.0,
	catalog: ItemCatalog = null,
	mods: Dictionary = {},
	terrain_feat: Dictionary = {},
	rules: Dictionary = {}
) -> float:
	return float(get_map_speed_breakdown(registry, terrain_mult, catalog, mods, terrain_feat, rules)["total"])


func get_map_speed_fast(world: CampaignWorld, terrain_mult: float = 1.0, catalog: ItemCatalog = null) -> float:
	## Zero-allocation fast path computing the exact same speed as get_map_speed(registry, terrain_mult, catalog, {}, {}, world.rules).
	var reg: DataRegistry = world.registry if world != null else null
	var total: int = 0
	var mounted_n: int = 0
	var wounded_n: int = 0
	for st in troops:
		var cnt_st: int = int(st.get("count", 0))
		total += cnt_st
		wounded_n += int(st.get("wounded", 0))
		if reg != null:
			var udef: Dictionary = reg.get_unit(String(st.get("unit_id", "")))
			if bool(udef.get("mounted", false)):
				mounted_n += cnt_st
	var living_hero_count: int = 0
	var mounted_heroes: int = 0
	for h in heroes:
		if h.alive:
			living_hero_count += 1
			if h.mounted:
				mounted_heroes += 1
	var eff_total: int = total + living_hero_count
	var eff_mounted: int = mounted_n + mounted_heroes
	var cav_ratio: float = float(eff_mounted) / float(maxi(1, eff_total))
	var cav_bonus: float = cav_ratio * MAP_SPEED_CAV_BONUS

	var foot_mount_bonus: float = 0.0
	var herd_penalty: float = 0.0
	var overweight_penalty: float = 0.0

	if catalog != null:
		var carry_bonus: float = 0.0
		var total_animals: float = 0.0
		var riding_speed_sum: float = 0.0
		var riding_total: int = 0
		var used_w: float = 0.0
		var check_weight: bool = (kind != "caravan")
		for iid_var in inventory:
			var cnt: int = int(inventory[iid_var])
			if cnt <= 0:
				continue
			var spec: Dictionary = catalog.get_item(String(iid_var))
			if check_weight:
				used_w += float(spec.get("weight", 0.0)) * float(cnt)
			if String(spec.get("category", "")) == "mount":
				carry_bonus += float(spec.get("carry_bonus", 0.0)) * float(cnt)
				total_animals += float(spec.get("herd_weight", 1.0)) * float(cnt)
				if bool(spec.get("riding_bonus", false)):
					riding_total += cnt
					riding_speed_sum += float(spec.get("speed_bonus", 1.0)) * float(cnt)

		var foot_tr: int = maxi(0, total - mounted_n)
		var mounted_foot: int = mini(foot_tr, riding_total)
		var irules: Dictionary = catalog.rules
		var herd_limit: float = _compute_herd_limit(foot_tr, mounted_n, living_hero_count, irules)
		herd_penalty = _compute_herd_penalty_from_excess(maxf(0.0, total_animals - herd_limit), irules)
		foot_mount_bonus = _compute_foot_mount_bonus(mounted_foot, total, riding_total, riding_speed_sum, irules)

		if check_weight:
			for fid_var in food_partial_rations:
				var rem_r: float = maxf(0.0, float(food_partial_rations[fid_var]))
				if rem_r <= 0.05:
					continue
				var fspec: Dictionary = catalog.get_item(String(fid_var))
				var pack_r: float = maxf(1.0, float(fspec.get("rations", 14.0)))
				used_w += float(fspec.get("weight", 0.0)) * clampf(rem_r / pack_r, 0.0, 1.0)
			var max_w: float = maxf(1.0, _compute_base_carry_capacity(total, living_hero_count, carry_bonus, irules))
			overweight_penalty = _compute_overweight_penalty(used_w, max_w, irules)

	var ms_rules: Dictionary = _get_map_speed_rules(world.rules) if world != null else {}
	var prisoner_n: int = 0
	for pr in prisoners:
		prisoner_n += int(pr.get("count", 0))
	var size_penalty: float = _compute_size_penalty(eff_total, ms_rules)
	var prisoner_penalty: float = clampf(float(prisoner_n) * MAP_SPEED_PRISONER_PER_HEAD, 0.0, MAP_SPEED_PRISONER_MAX)
	var wounded_ratio: float = float(wounded_n) / float(maxi(1, total))
	var wound_penalty: float = wounded_ratio * MAP_SPEED_WOUND_MAX
	var morale_bonus: float = clampf((morale - 50.0) * MAP_SPEED_MORALE_SLOPE, MAP_SPEED_MORALE_MIN, MAP_SPEED_MORALE_MAX)

	var pre_terrain: float = (
		MAP_SPEED_BASE + cav_bonus + foot_mount_bonus + morale_bonus
		- size_penalty - prisoner_penalty - wound_penalty - overweight_penalty - herd_penalty
	)
	return _finalize_map_speed(pre_terrain, kind, terrain_mult, ms_rules)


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


# =========================================================================
# Branching Troop Upgrades (NO warhorse gating; Cavalry costs higher gold!)
# =========================================================================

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


func get_upgrade_gold_cost(
	unit_id: String,
	registry: DataRegistry,
	rules: Dictionary,
	to_unit_id: String = "",
	mods: Dictionary = {}
) -> int:
	var udef: Dictionary = registry.get_unit(unit_id)
	var tier_key: String = str(int(udef.get("tier", 1)))
	var costs: Dictionary = rules.get("upgrade_gold_costs", {}) as Dictionary
	var base_cost: float = float(costs.get(tier_key, 25))
	var target_mounted: bool = false
	if not to_unit_id.is_empty():
		var tdef: Dictionary = registry.get_unit(to_unit_id)
		target_mounted = bool(tdef.get("mounted", false))
	if target_mounted:
		base_cost *= float(rules.get("cavalry_upgrade_cost_mult", 1.65))
		base_cost *= float(mods.get("cavalry_upgrade_discount_mult", 1.0))
	base_cost *= float(mods.get("upgrade_cost_mult", 1.0))
	return maxi(5, int(round(base_cost)))


func has_any_upgradable_troops(registry: DataRegistry, rules: Dictionary, mods: Dictionary = {}) -> bool:
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		if get_upgradable_count(uid, registry, rules) <= 0:
			continue
		var udef: Dictionary = registry.get_unit(uid)
		var upgrades: Array = udef.get("upgrade_to", []) as Array
		for target_var in upgrades:
			var cost: int = get_upgrade_gold_cost(uid, registry, rules, String(target_var), mods)
			if gold >= cost:
				return true
	return false


func upgrade_troop(
	from_unit_id: String,
	to_unit_id: String,
	requested_count: int,
	registry: DataRegistry,
	rules: Dictionary,
	mods: Dictionary = {},
	max_battle_squads_override: int = -1
) -> Dictionary:
	## Upgrades up to requested_count troops along a valid units.json upgrade_to branch.
	## Per v0.10.0 design: Warhorses NEVER gate cavalry upgrades; mounted targets simply cost more gold.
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

	var gold_per: int = get_upgrade_gold_cost(from_unit_id, registry, rules, to_unit_id, mods)
	var afford_n: int = gold / gold_per if gold_per > 0 else requested_count
	if afford_n <= 0:
		return {"ok": false, "reason": "第纳尔不足（需要 %d）" % gold_per}

	var do_n: int = mini(requested_count, mini(can_n, afford_n))
	var tier_key: String = str(int(udef.get("tier", 1)))
	var thresholds: Dictionary = rules.get("xp_upgrade_thresholds", {}) as Dictionary
	var xp_req: int = maxi(1, int(thresholds.get(tier_key, 100)))

	var transferred_wounded: int = 0
	for i in range(troops.size()):
		var st: Dictionary = troops[i]
		if String(st.get("unit_id", "")) != from_unit_id:
			continue
		var cur_c: int = int(st.get("count", 0))
		var cur_w: int = clampi(int(st.get("wounded", 0)), 0, cur_c)
		var new_c: int = cur_c - do_n
		if cur_w > new_c:
			transferred_wounded = cur_w - new_c
			cur_w = new_c
		var new_xp: int = maxi(0, int(st.get("xp", 0)) - do_n * xp_req)
		if new_c <= 0:
			troops.remove_at(i)
		else:
			st["count"] = new_c
			st["wounded"] = cur_w
			st["xp"] = mini(new_xp, new_c * xp_req)
			troops[i] = st
		break

	gold -= do_n * gold_per
	add_troops(to_unit_id, do_n, transferred_wounded, 0)
	_sync_battle_groups_after_upgrade(from_unit_id, to_unit_id, do_n, registry, rules, max_battle_squads_override)
	return {
		"ok": true,
		"upgraded": do_n,
		"gold_spent": do_n * gold_per,
		"to_name_zh": String(target_def.get("name_zh", to_unit_id)),
		"target_mounted": bool(target_def.get("mounted", false)),
	}


func _sync_battle_groups_after_upgrade(
	from_unit_id: String,
	to_unit_id: String,
	upgraded_count: int,
	registry: DataRegistry,
	rules: Dictionary,
	max_sq_override: int = -1
) -> void:
	if battle_groups_pref.is_empty() or upgraded_count <= 0:
		return
	var max_sq: int = max_sq_override if max_sq_override > 0 else clampi(int(rules.get("max_battle_squads", 6)), 1, 8)
	var target_def: Dictionary = registry.get_unit(to_unit_id)
	var target_form: String = DataRegistry.default_formation_for(target_def)
	var from_ready_left: int = get_ready_count_for(from_unit_id)

	var from_indices: Array[int] = []
	var from_mixed_idx: int = -1
	var to_idx: int = -1
	for i in range(battle_groups_pref.size()):
		var g: Dictionary = battle_groups_pref[i]
		var members: Array[Dictionary] = get_group_members(g)
		var is_mix: bool = members.size() >= 2
		for m in members:
			var m_uid: String = String(m["unit_id"])
			if m_uid == from_unit_id:
				if not from_indices.has(i):
					from_indices.append(i)
				if is_mix and from_mixed_idx < 0:
					from_mixed_idx = i
			if m_uid == to_unit_id and to_idx < 0:
				to_idx = i

	if from_indices.is_empty():
		return

	if from_ready_left <= 0:
		for idx in from_indices:
			var g: Dictionary = battle_groups_pref[idx]
			var members: Array[Dictionary] = get_group_members(g)
			if members.size() >= 2:
				var updated_m: Array[Dictionary] = []
				for m in members:
					var mu: String = String(m["unit_id"])
					var mc: int = int(m["count"])
					updated_m.append({"unit_id": to_unit_id if mu == from_unit_id else mu, "count": mc})
				g["composition"] = updated_m
				battle_groups_pref[idx] = g
			else:
				g["unit_id"] = to_unit_id
				g["formation_id"] = target_form
				g.erase("composition")
				battle_groups_pref[idx] = g
		battle_groups_pref = validate_battle_groups(battle_groups_pref, registry, max_sq)
		return

	var cur_from_assigned: int = 0
	for idx in from_indices:
		for m in get_group_members(battle_groups_pref[idx]):
			if String(m["unit_id"]) == from_unit_id:
				cur_from_assigned += int(m["count"])
	var excess: int = maxi(0, cur_from_assigned - from_ready_left)
	for j in range(from_indices.size() - 1, -1, -1):
		if excess <= 0:
			break
		var idx: int = from_indices[j]
		var g: Dictionary = battle_groups_pref[idx]
		var members: Array[Dictionary] = get_group_members(g)
		if members.size() >= 2:
			for mi in range(members.size()):
				if String(members[mi]["unit_id"]) == from_unit_id:
					var cnt: int = int(members[mi]["count"])
					var trim: int = mini(cnt, excess)
					members[mi]["count"] = cnt - trim
					excess -= trim
			g["composition"] = members
			battle_groups_pref[idx] = g
		else:
			var cnt: int = int(g.get("count", 0))
			var trim: int = mini(cnt, excess)
			g["count"] = cnt - trim
			battle_groups_pref[idx] = g
			excess -= trim

	var add_ready: int = mini(upgraded_count, get_ready_count_for(to_unit_id))
	if add_ready > 0:
		if to_idx >= 0:
			var tg: Dictionary = battle_groups_pref[to_idx]
			var t_members: Array[Dictionary] = get_group_members(tg)
			if t_members.size() >= 2:
				for mi in range(t_members.size()):
					if String(t_members[mi]["unit_id"]) == to_unit_id:
						t_members[mi]["count"] = int(t_members[mi]["count"]) + add_ready
						break
				tg["composition"] = t_members
			else:
				tg["count"] = int(tg.get("count", 0)) + add_ready
			battle_groups_pref[to_idx] = tg
		elif from_mixed_idx >= 0:
			# Keep upgraded soldiers inside the player's mixed squad!
			var mg: Dictionary = battle_groups_pref[from_mixed_idx]
			var m_members: Array[Dictionary] = get_group_members(mg)
			m_members.append({"unit_id": to_unit_id, "count": add_ready})
			mg["composition"] = m_members
			battle_groups_pref[from_mixed_idx] = mg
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


# =========================================================================
# Pre-Battle Grouping & Hero Deployment
# =========================================================================

static func get_tactical_subrole(udef: Dictionary) -> String:
	var is_mnt: bool = bool(udef.get("mounted", false))
	var is_rng: bool = int(udef.get("ammo", 0)) > 0
	if is_mnt and is_rng:
		return "horse_archer"
	if is_mnt:
		return "cavalry"
	if is_rng:
		return "ranged"
	if float(udef.get("anti_cavalry", 1.0)) >= 1.35:
		return "pike_infantry"
	if float(udef.get("shield_block", 0.0)) >= 0.25:
		return "shield_infantry"
	return "shock_infantry"


static func _subrole_sort_order(subrole: String) -> int:
	match subrole:
		"shield_infantry": return 0
		"pike_infantry": return 1
		"shock_infantry": return 2
		"ranged": return 3
		"cavalry": return 4
		"horse_archer": return 5
		_: return 6


static func _unit_stack_power(udef: Dictionary, count: int) -> float:
	return float(count) * (6.0 + float(udef.get("tier", 1)) * 5.0) * (1.25 if bool(udef.get("mounted", false)) else 1.0)


static func _finalize_working_group(members: Array[Dictionary], registry: DataRegistry) -> Dictionary:
	var merged: Dictionary = {}
	for m in members:
		var uid: String = String(m.get("unit_id", ""))
		var cnt: int = int(m.get("count", 0))
		if uid.is_empty() or cnt <= 0:
			continue
		merged[uid] = int(merged.get(uid, 0)) + cnt
	var clean: Array[Dictionary] = []
	var total_c: int = 0
	var total_pow: float = 0.0
	var dom_uid: String = ""
	var dom_def: Dictionary = {}
	var dom_cnt: int = -1
	var dom_tier: int = -1
	for uid_key in merged.keys():
		var uid: String = String(uid_key)
		var cnt: int = int(merged[uid_key])
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty() or cnt <= 0:
			continue
		clean.append({"unit_id": uid, "count": cnt})
		total_c += cnt
		total_pow += _unit_stack_power(udef, cnt)
		var t: int = int(udef.get("tier", 1))
		if cnt > dom_cnt or (cnt == dom_cnt and t > dom_tier):
			dom_cnt = cnt
			dom_tier = t
			dom_uid = uid
			dom_def = udef
	clean.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca: int = int(a["count"])
		var cb: int = int(b["count"])
		if ca != cb:
			return ca > cb
		var ta: int = int(registry.get_unit(String(a["unit_id"])).get("tier", 1))
		var tb: int = int(registry.get_unit(String(b["unit_id"])).get("tier", 1))
		return ta > tb
	)
	var subrole: String = get_tactical_subrole(dom_def) if not dom_def.is_empty() else "shield_infantry"
	var arm: String = get_role_bucket(dom_def) if not dom_def.is_empty() else "infantry"
	return {
		"unit_id": dom_uid,
		"count": total_c,
		"power": total_pow,
		"subrole": subrole,
		"arm": arm,
		"formation_id": DataRegistry.default_formation_for(dom_def) if not dom_def.is_empty() else "line",
		"members": clean,
	}


static func _merge_affinity_rank(a: Dictionary, b: Dictionary) -> int:
	## Lower rank = better tactical match for merging two squads.
	var sa: String = String(a["subrole"])
	var sb: String = String(b["subrole"])
	if sa == sb:
		return 0
	var aa: String = String(a["arm"])
	var ab: String = String(b["arm"])
	if aa == ab:
		return 1
	if (aa == "cavalry" and ab == "horse_archer") or (aa == "horse_archer" and ab == "cavalry"):
		return 2
	if (aa == "infantry" and ab == "ranged") or (aa == "ranged" and ab == "infantry"):
		return 3
	return 4


static func _split_threshold_for_arm(arm: String, squad_count: int) -> int:
	var mono: bool = (squad_count <= 1)
	match arm:
		"cavalry", "horse_archer":
			return 18 if mono else 24
		"ranged":
			return 24 if mono else 30
		_:
			return 28 if mono else 36


static func _split_working_group(grp: Dictionary, registry: DataRegistry) -> Array[Dictionary]:
	var members: Array[Dictionary] = grp["members"] as Array[Dictionary]
	var half_a_members: Array[Dictionary] = []
	var half_b_members: Array[Dictionary] = []
	var flip_odd: bool = false
	for m in members:
		var uid: String = String(m["unit_id"])
		var cnt: int = int(m["count"])
		var a_cnt: int = cnt / 2
		var b_cnt: int = cnt - a_cnt
		if (cnt % 2) == 1:
			if not flip_odd:
				a_cnt = (cnt + 1) / 2
				b_cnt = cnt - a_cnt
			else:
				b_cnt = (cnt + 1) / 2
				a_cnt = cnt - b_cnt
			flip_odd = not flip_odd
		if a_cnt > 0:
			half_a_members.append({"unit_id": uid, "count": a_cnt})
		if b_cnt > 0:
			half_b_members.append({"unit_id": uid, "count": b_cnt})
	return [
		_finalize_working_group(half_a_members, registry),
		_finalize_working_group(half_b_members, registry),
	]


func sort_troops(registry: DataRegistry, mode: String = "tier", descending: bool = true) -> void:
	## Sorts `troops` in-place by "tier" (unit tier) or "role" (tactical arm/subrole),
	## preserving all soldier counts, wounded counts, and XP.
	if troops.size() <= 1 or registry == null:
		return
	troops.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var uid_a: String = String(a.get("unit_id", ""))
		var uid_b: String = String(b.get("unit_id", ""))
		var da: Dictionary = registry.get_unit(uid_a)
		var db: Dictionary = registry.get_unit(uid_b)
		var ta: int = int(da.get("tier", 1))
		var tb: int = int(db.get("tier", 1))
		var ra: int = _subrole_sort_order(get_tactical_subrole(da))
		var rb: int = _subrole_sort_order(get_tactical_subrole(db))
		var ca: int = int(a.get("count", 0))
		var cb: int = int(b.get("count", 0))
		if mode == "role":
			if ra != rb:
				return (ra < rb) if descending else (ra > rb)
			if ta != tb:
				return ta > tb
			if ca != cb:
				return ca > cb
			return uid_a < uid_b
		# Default: mode == "tier"
		if ta != tb:
			return (ta > tb) if descending else (ta < tb)
		if ra != rb:
			return ra < rb
		if ca != cb:
			return ca > cb
		return uid_a < uid_b
	)


func build_default_battle_groups(registry: DataRegistry, max_squads: int = 6) -> Array[Dictionary]:
	var cap: int = maxi(1, max_squads)
	var working: Array[Dictionary] = []
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready <= 0:
			continue
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		working.append(_finalize_working_group([{"unit_id": uid, "count": ready}], registry))

	if working.is_empty():
		return []

	# 1. Absorb tiny straggler stacks (<= 3 men) into a matching same-subrole or same-arm squad
	# so rescued stragglers don't waste a tactical hotkey slot.
	var absorbed: bool = true
	while absorbed and working.size() > 1:
		absorbed = false
		for i in range(working.size() - 1, -1, -1):
			var gi: Dictionary = working[i]
			if int(gi["count"]) > 3:
				continue
			var best_j: int = -1
			var best_rank: int = 99
			var best_cnt: int = -1
			for j in range(working.size()):
				if j == i:
					continue
				var gj: Dictionary = working[j]
				if String(gj["arm"]) != String(gi["arm"]):
					continue
				var rank: int = 0 if String(gj["subrole"]) == String(gi["subrole"]) else 1
				var cnt_j: int = int(gj["count"])
				if rank < best_rank or (rank == best_rank and cnt_j > best_cnt):
					best_rank = rank
					best_cnt = cnt_j
					best_j = j
			if best_j >= 0:
				var combined_m: Array[Dictionary] = []
				combined_m.append_array(working[best_j]["members"] as Array[Dictionary])
				combined_m.append_array(gi["members"] as Array[Dictionary])
				working[best_j] = _finalize_working_group(combined_m, registry)
				working.remove_at(i)
				absorbed = true
				break

	# 2. Zero-drop compression when unique stacks exceed max_squads:
	# merge the smallest pair sharing the closest tactical affinity (same subrole -> same arm -> compatible).
	while working.size() > cap:
		var best_a: int = 0
		var best_b: int = 1
		var best_rank: int = 99
		var best_sum: int = 999999
		for i in range(working.size()):
			for j in range(i + 1, working.size()):
				var rank: int = _merge_affinity_rank(working[i], working[j])
				var sum_c: int = int(working[i]["count"]) + int(working[j]["count"])
				if rank < best_rank or (rank == best_rank and sum_c < best_sum):
					best_rank = rank
					best_sum = sum_c
					best_a = i
					best_b = j
		var merged_m: Array[Dictionary] = []
		merged_m.append_array(working[best_a]["members"] as Array[Dictionary])
		merged_m.append_array(working[best_b]["members"] as Array[Dictionary])
		working[best_a] = _finalize_working_group(merged_m, registry)
		working.remove_at(best_b)

	# 3. Split genuinely oversized squads into balanced wings when spare squad slots remain.
	while working.size() < cap:
		var split_idx: int = -1
		var best_excess: int = 0
		for i in range(working.size()):
			var cnt: int = int(working[i]["count"])
			var thr: int = _split_threshold_for_arm(String(working[i]["arm"]), working.size())
			var excess: int = cnt - thr
			if excess >= 0 and (split_idx < 0 or excess > best_excess):
				best_excess = excess
				split_idx = i
		if split_idx < 0:
			break
		var halves: Array[Dictionary] = _split_working_group(working[split_idx], registry)
		working[split_idx] = halves[0]
		working.append(halves[1])

	# 4. Sort in intuitive Mount & Blade / Total War tactical hotkey order:
	# Shield Inf -> Pike Inf -> Shock Inf -> Ranged -> Heavy Cav -> Horse Archers (stronger first within role).
	working.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var oa: int = _subrole_sort_order(String(a["subrole"]))
		var ob: int = _subrole_sort_order(String(b["subrole"]))
		if oa != ob:
			return oa < ob
		return float(a["power"]) > float(b["power"])
	)

	var raw_out: Array[Dictionary] = []
	for i in range(working.size()):
		var wg: Dictionary = working[i]
		var entry: Dictionary = {
			"unit_id": String(wg["unit_id"]),
			"count": int(wg["count"]),
			"formation_id": String(wg["formation_id"]),
			"is_commander": (i == 0),
		}
		var mems: Array[Dictionary] = wg["members"] as Array[Dictionary]
		if mems.size() >= 2:
			entry["composition"] = mems
		raw_out.append(entry)

	return validate_battle_groups(raw_out, registry, cap)


func top_up_battle_groups_with_unassigned(
	existing_groups: Array[Dictionary],
	registry: DataRegistry,
	max_squads: int = 6
) -> Array[Dictionary]:
	## Preserves the player's validated battle groups while automatically adding any newly
	## recruited, rescued, or freshly healed ready soldiers so they don't silently sit in reserve.
	var cap: int = maxi(1, max_squads)
	var sanitized: Array[Dictionary] = validate_battle_groups(existing_groups, registry, cap)
	if sanitized.is_empty():
		return build_default_battle_groups(registry, cap)

	var assigned: Dictionary = {}
	for g in sanitized:
		for m in get_group_members(g):
			var uid: String = String(m["unit_id"])
			assigned[uid] = int(assigned.get(uid, 0)) + int(m["count"])

	var unassigned: Array[Dictionary] = []
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		var extra: int = ready - int(assigned.get(uid, 0))
		if extra > 0 and not registry.get_unit(uid).is_empty():
			unassigned.append({"unit_id": uid, "count": extra})

	if unassigned.is_empty():
		return sanitized

	var out: Array[Dictionary] = sanitized.duplicate(true)
	for u in unassigned:
		var uid: String = String(u["unit_id"])
		var extra: int = int(u["count"])
		var udef: Dictionary = registry.get_unit(uid)
		var u_sub: String = get_tactical_subrole(udef)
		var u_arm: String = get_role_bucket(udef)

		# 1) Prefer an existing group that already contains this exact unit_id (smallest such group)
		var exact_idx: int = -1
		var exact_cnt: int = 999999
		for i in range(out.size()):
			var has_uid: bool = false
			for m in get_group_members(out[i]):
				if String(m["unit_id"]) == uid:
					has_uid = true
					break
			if has_uid and int(out[i]["count"]) < exact_cnt:
				exact_cnt = int(out[i]["count"])
				exact_idx = i
		if exact_idx >= 0:
			var mems_e: Array[Dictionary] = get_group_members(out[exact_idx])
			mems_e.append({"unit_id": uid, "count": extra})
			var rebuilt_e: Dictionary = _finalize_working_group(mems_e, registry)
			out[exact_idx]["unit_id"] = String(rebuilt_e["unit_id"])
			out[exact_idx]["count"] = int(rebuilt_e["count"])
			var cm_e: Array[Dictionary] = rebuilt_e["members"] as Array[Dictionary]
			if cm_e.size() >= 2:
				out[exact_idx]["composition"] = cm_e
			else:
				out[exact_idx].erase("composition")
			continue

		# 2) If it's a meaningful new stack (> 3) and a free squad slot exists, give it its own slot
		if extra > 3 and out.size() < cap:
			out.append({
				"unit_id": uid,
				"count": extra,
				"formation_id": DataRegistry.default_formation_for(udef),
				"is_commander": false,
			})
			continue

		# 3) Otherwise merge into the closest tactical-affinity existing squad (same subrole -> same arm -> compatible)
		var best_idx: int = -1
		var best_rank: int = 99
		var best_cnt: int = 999999
		var dummy_u: Dictionary = {"subrole": u_sub, "arm": u_arm}
		for i in range(out.size()):
			var g_def: Dictionary = registry.get_unit(String(out[i].get("unit_id", "")))
			if g_def.is_empty():
				continue
			var dummy_g: Dictionary = {"subrole": get_tactical_subrole(g_def), "arm": get_role_bucket(g_def)}
			var rank: int = _merge_affinity_rank(dummy_u, dummy_g)
			var g_cnt: int = int(out[i]["count"])
			if rank < best_rank or (rank == best_rank and g_cnt < best_cnt):
				best_rank = rank
				best_cnt = g_cnt
				best_idx = i
		if best_idx >= 0:
			var mems_m: Array[Dictionary] = get_group_members(out[best_idx])
			mems_m.append({"unit_id": uid, "count": extra})
			var rebuilt_m: Dictionary = _finalize_working_group(mems_m, registry)
			out[best_idx]["unit_id"] = String(rebuilt_m["unit_id"])
			out[best_idx]["count"] = int(rebuilt_m["count"])
			var cm_m: Array[Dictionary] = rebuilt_m["members"] as Array[Dictionary]
			if cm_m.size() >= 2:
				out[best_idx]["composition"] = cm_m
			else:
				out[best_idx].erase("composition")
		elif out.size() < cap:
			out.append({
				"unit_id": uid,
				"count": extra,
				"formation_id": DataRegistry.default_formation_for(udef),
				"is_commander": false,
			})

	return validate_battle_groups(out, registry, cap)


static func get_group_members(g: Dictionary) -> Array[Dictionary]:
	## Returns deduplicated [{unit_id, count}] entries for either a single-unit or mixed group.
	var out: Array[Dictionary] = []
	var idx_by_uid: Dictionary = {}
	if g.has("composition") and g["composition"] is Array and not (g["composition"] as Array).is_empty():
		for mc in g["composition"] as Array:
			if not (mc is Dictionary):
				continue
			var m_uid: String = String((mc as Dictionary).get("unit_id", ""))
			var m_cnt: int = int((mc as Dictionary).get("count", 0))
			if m_uid.is_empty() or m_cnt <= 0:
				continue
			if idx_by_uid.has(m_uid):
				var ei: int = int(idx_by_uid[m_uid])
				out[ei]["count"] = int(out[ei]["count"]) + m_cnt
			else:
				idx_by_uid[m_uid] = out.size()
				out.append({"unit_id": m_uid, "count": m_cnt})
		if not out.is_empty():
			return out
	var uid: String = String(g.get("unit_id", ""))
	var cnt: int = int(g.get("count", 0))
	if not uid.is_empty() and cnt > 0:
		out.append({"unit_id": uid, "count": cnt})
	return out


static func get_role_bucket(udef: Dictionary) -> String:
	var is_mnt: bool = bool(udef.get("mounted", false))
	var is_rng: bool = int(udef.get("ammo", 0)) > 0
	if is_mnt and is_rng:
		return "horse_archer"
	if is_mnt:
		return "cavalry"
	if is_rng:
		return "ranged"
	return "infantry"


func build_role_mixed_battle_groups(registry: DataRegistry, max_squads: int = 6) -> Array[Dictionary]:
	## Groups all ready troops by tactical arm (Infantry / Ranged / Cavalry / Horse Archer),
	## combining different unit types of the same arm into unified mixed squads!
	var buckets: Dictionary = {
		"infantry": [] as Array[Dictionary],
		"ranged": [] as Array[Dictionary],
		"cavalry": [] as Array[Dictionary],
		"horse_archer": [] as Array[Dictionary],
	}
	for st in troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready <= 0:
			continue
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		var bkey: String = get_role_bucket(udef)
		(buckets[bkey] as Array[Dictionary]).append({
			"unit_id": uid,
			"count": ready,
			"tier": int(udef.get("tier", 1)),
		})

	var raw_groups: Array[Dictionary] = []
	for bkey in ["infantry", "ranged", "cavalry", "horse_archer"]:
		var arr: Array[Dictionary] = buckets[bkey] as Array[Dictionary]
		if arr.is_empty():
			continue
		arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if int(a["count"]) != int(b["count"]):
				return int(a["count"]) > int(b["count"])
			return int(a["tier"]) > int(b["tier"])
		)
		var comp: Array[Dictionary] = []
		var total_c: int = 0
		for item in arr:
			comp.append({"unit_id": String(item["unit_id"]), "count": int(item["count"])})
			total_c += int(item["count"])
		var dom_uid: String = String(comp[0]["unit_id"])
		var dom_def: Dictionary = registry.get_unit(dom_uid)
		var grp: Dictionary = {
			"unit_id": dom_uid,
			"count": total_c,
			"formation_id": DataRegistry.default_formation_for(dom_def),
			"is_commander": raw_groups.is_empty(),
		}
		if comp.size() >= 2:
			grp["composition"] = comp
		raw_groups.append(grp)

	return validate_battle_groups(raw_groups, registry, max_squads)


func validate_battle_groups(
	raw_groups: Array[Dictionary],
	registry: DataRegistry,
	max_squads: int = 6
) -> Array[Dictionary]:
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
		var raw_members: Array[Dictionary] = get_group_members(g)
		if raw_members.is_empty():
			continue
		var clean_members: Array[Dictionary] = []
		var total_take: int = 0
		var dom_uid: String = ""
		var dom_def: Dictionary = {}
		var dom_cnt: int = -1
		var dom_tier: int = -1
		for m in raw_members:
			var m_uid: String = String(m["unit_id"])
			var avail: int = int(remaining.get(m_uid, 0))
			if avail <= 0:
				continue
			var m_def: Dictionary = registry.get_unit(m_uid)
			if m_def.is_empty():
				continue
			var want: int = int(m["count"])
			var take: int = clampi(want, 0, avail)
			if take <= 0:
				continue
			remaining[m_uid] = avail - take
			clean_members.append({"unit_id": m_uid, "count": take})
			total_take += take
			var m_tier: int = int(m_def.get("tier", 1))
			if take > dom_cnt or (take == dom_cnt and m_tier > dom_tier):
				dom_cnt = take
				dom_tier = m_tier
				dom_uid = m_uid
				dom_def = m_def
		if clean_members.is_empty() or total_take <= 0:
			continue
		var fid: String = String(g.get("formation_id", ""))
		if fid.is_empty() or not registry.formations.has(fid):
			fid = DataRegistry.default_formation_for(dom_def)
		var is_cmd: bool = bool(g.get("is_commander", false)) and (not has_cmd)
		if is_cmd:
			has_cmd = true
		var entry: Dictionary = {
			"unit_id": dom_uid,
			"count": total_take,
			"formation_id": fid,
			"is_commander": is_cmd,
		}
		if clean_members.size() >= 2:
			entry["composition"] = clean_members
		out.append(entry)

	if not out.is_empty() and not has_cmd and get_living_heroes().is_empty():
		out[0]["is_commander"] = true
	return out


func build_default_deployed_heroes(max_heroes: int = 3) -> Dictionary:
	var chosen: Array[String] = []
	for h in get_ready_heroes():
		if chosen.size() >= max_heroes:
			break
		chosen.append(h.id)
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
	max_heroes: int = 3,
	allow_gravely_wounded: bool = true
) -> Dictionary:
	var can_take_wounded: bool = allow_gravely_wounded and get_ready_troops() > 0
	var valid_ids: Array[String] = []
	for hid in raw_hero_ids:
		if valid_ids.size() >= max_heroes:
			break
		if valid_ids.has(hid):
			continue
		var h: CampaignHero = get_hero(hid)
		if h != null and h.alive and (h.is_combat_ready() or can_take_wounded):
			valid_ids.append(hid)
	var cmd_id: String = raw_commander_id if valid_ids.has(raw_commander_id) else ""
	if cmd_id.is_empty() and not valid_ids.is_empty():
		var ph: CampaignHero = get_player_hero()
		cmd_id = ph.id if (ph != null and valid_ids.has(ph.id)) else valid_ids[0]
	return {
		"hero_ids": valid_ids,
		"commander_id": cmd_id,
	}


# =========================================================================
# Serialization (v2 + Legacy v1 Migration Support)
# =========================================================================

func is_item_locked(item_id: String) -> bool:
	return bool(locked_items.get(item_id, false))


func set_item_locked(item_id: String, locked: bool) -> void:
	if item_id.is_empty():
		return
	if locked:
		locked_items[item_id] = true
	else:
		locked_items.erase(item_id)


func toggle_item_locked(item_id: String) -> bool:
	var next_locked: bool = not is_item_locked(item_id)
	set_item_locked(item_id, next_locked)
	return next_locked


func to_dict() -> Dictionary:
	var h_arr: Array = []
	for h in heroes:
		h_arr.append(h.to_dict())
	return {
		"schema_version": 2,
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
		"target_battle_id": target_battle_id,
		"is_moving": is_moving,
		"ai_state": ai_state,
		"home_pos": [home_pos.x, home_pos.y],
		"patrol_radius": patrol_radius,
		"encounter_cooldown": encounter_cooldown,
		"active_battle_id": active_battle_id,
		"home_settlement_id": home_settlement_id,
		"target_troop_count": target_troop_count,
		"rest_timer_hours": rest_timer_hours,
		"respawn_timer_hours": respawn_timer_hours,
		"owner": owner,
		"caravan_origin_id": caravan_origin_id,
		"caravan_dest_id": caravan_dest_id,
		"caravan_last_profit": caravan_last_profit,
		"caravan_trips_completed": caravan_trips_completed,
		"lord_retinue_pool": lord_retinue_pool.duplicate(true),
		"restrict_to_home_realm": restrict_to_home_realm,
		"preferred_goods": preferred_goods.duplicate(),
		"heroes": h_arr,
		"party_roles": party_roles.duplicate(true),
		"troops": troops.duplicate(true),
		"prisoners": prisoners.duplicate(true),
		"gold": gold,
		"wage_arrears": wage_arrears,
		"morale": morale,
		"renown": renown,
		"inventory": inventory.duplicate(true),
		"inventory_avg_cost": inventory_avg_cost.duplicate(true),
		"food_partial_rations": food_partial_rations.duplicate(true),
		"locked_items": locked_items.duplicate(true),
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
	p.target_battle_id = String(d.get("target_battle_id", ""))
	p.is_moving = bool(d.get("is_moving", false))
	p.ai_state = String(d.get("ai_state", "patrol"))
	p.patrol_radius = float(d.get("patrol_radius", 22.0))
	p.encounter_cooldown = float(d.get("encounter_cooldown", 0.0))
	p.active_battle_id = String(d.get("active_battle_id", ""))
	p.home_settlement_id = String(d.get("home_settlement_id", ""))
	p.target_troop_count = int(d.get("target_troop_count", 0))
	p.rest_timer_hours = float(d.get("rest_timer_hours", 0.0))
	p.respawn_timer_hours = float(d.get("respawn_timer_hours", 0.0))
	p.owner = String(d.get("owner", "")) if p.kind == "caravan" else ""
	p.caravan_origin_id = String(d.get("caravan_origin_id", ""))
	p.caravan_dest_id = String(d.get("caravan_dest_id", ""))
	p.caravan_last_profit = int(d.get("caravan_last_profit", 0))
	p.caravan_trips_completed = int(d.get("caravan_trips_completed", 0))
	p.lord_retinue_pool.clear()
	for rp_var in (d.get("lord_retinue_pool", []) as Array):
		if rp_var is Dictionary:
			p.lord_retinue_pool.append((rp_var as Dictionary).duplicate(true))
	p.restrict_to_home_realm = bool(d.get("restrict_to_home_realm", false))
	p.preferred_goods.clear()
	for pg_var in (d.get("preferred_goods", []) as Array):
		p.preferred_goods.append(String(pg_var))

	p.heroes.clear()
	for h_var in (d.get("heroes", []) as Array):
		if h_var is Dictionary:
			p.heroes.append(CampaignHero.from_dict(h_var as Dictionary))

	p.party_roles = {"scout": "", "quartermaster": "", "surgeon": "", "engineer": ""}
	if d.has("party_roles") and d["party_roles"] is Dictionary:
		var pr_d: Dictionary = d["party_roles"] as Dictionary
		for rid in p.party_roles.keys():
			p.party_roles[rid] = String(pr_d.get(rid, ""))

	p.troops = troop_stacks_from_dict(d.get("troops", []) as Array)

	p.prisoners.clear()
	for pr_var in (d.get("prisoners", []) as Array):
		var pr: Dictionary = pr_var as Dictionary
		var pcnt: int = int(pr.get("count", 0))
		if pcnt > 0:
			var pr_row: Dictionary = {
				"unit_id": String(pr.get("unit_id", "")),
				"count": pcnt,
			}
			var pr_origin: String = String(pr.get("origin", ""))
			if not pr_origin.is_empty():
				pr_row["origin"] = pr_origin
			p.prisoners.append(pr_row)

	p.gold = int(d.get("gold", 650))
	p.wage_arrears = maxi(0, int(d.get("wage_arrears", 0)))
	p.morale = clampf(float(d.get("morale", 72.0)), 0.0, 120.0)
	p.renown = maxi(0, int(d.get("renown", 10)))

	var source_inventory: Dictionary = {}
	if d.get("inventory") is Dictionary:
		source_inventory = d["inventory"] as Dictionary
	p.inventory.clear()
	for k in source_inventory.keys():
		var quantity: int = int(source_inventory[k])
		if quantity > 0:
			var mapped_id: String = ItemCatalog.resolve_legacy_item_id(String(k))
			p.inventory[mapped_id] = int(p.inventory.get(mapped_id, 0)) + quantity

	p.inventory_avg_cost.clear()
	var total_cost_by_item: Dictionary = {}
	var costed_quantity_by_item: Dictionary = {}
	if d.has("inventory_avg_cost") and d["inventory_avg_cost"] is Dictionary:
		var iac_d: Dictionary = d["inventory_avg_cost"] as Dictionary
		for k in iac_d.keys():
			var quantity: int = maxi(0, int(source_inventory.get(k, 0)))
			var mapped_id: String = ItemCatalog.resolve_legacy_item_id(String(k))
			var cv: float = float(iac_d[k])
			if cv > 0.0 and quantity > 0:
				total_cost_by_item[mapped_id] = float(total_cost_by_item.get(mapped_id, 0.0)) + float(quantity) * cv
				costed_quantity_by_item[mapped_id] = int(costed_quantity_by_item.get(mapped_id, 0)) + quantity
	for mapped_id in total_cost_by_item.keys():
		p.inventory_avg_cost[mapped_id] = float(total_cost_by_item[mapped_id]) / float(costed_quantity_by_item[mapped_id])

	p.food_partial_rations.clear()
	if d.has("food_partial_rations") and d["food_partial_rations"] is Dictionary:
		var fp_d: Dictionary = d["food_partial_rations"] as Dictionary
		for k in fp_d.keys():
			var fv: float = maxf(0.0, float(fp_d[k]))
			if fv >= 0.05:
				p.food_partial_rations[String(k)] = fv

	p.locked_items.clear()
	if d.has("locked_items") and d["locked_items"] is Dictionary:
		var li_d: Dictionary = d["locked_items"] as Dictionary
		for k in li_d.keys():
			if bool(li_d[k]):
				p.locked_items[String(k)] = true

	# Capture legacy v0.9 food_inventory and loot_items for clean migration by CampaignWorld.load_from_dict
	p._legacy_food_inventory.clear()
	if d.has("food_inventory") and d["food_inventory"] is Dictionary:
		var lfi: Dictionary = d["food_inventory"] as Dictionary
		for k in lfi.keys():
			var lv: float = maxf(0.0, float(lfi[k]))
			if lv >= 0.05:
				p._legacy_food_inventory[String(k)] = lv

	p._legacy_loot_gold = 0
	if d.has("loot_items") and d["loot_items"] is Array:
		for li_var in (d["loot_items"] as Array):
			if li_var is Dictionary:
				var li: Dictionary = li_var as Dictionary
				p._legacy_loot_gold += maxi(0, int(li.get("value", 0))) * maxi(0, int(li.get("count", 1)))

	p.battle_groups_pref.clear()
	for bg_var in (d.get("battle_groups_pref", []) as Array):
		var bg: Dictionary = bg_var as Dictionary
		var bg_entry: Dictionary = {
			"unit_id": String(bg.get("unit_id", "")),
			"count": int(bg.get("count", 1)),
			"formation_id": String(bg.get("formation_id", "line")),
			"is_commander": bool(bg.get("is_commander", false)),
		}
		if bg.has("composition") and bg["composition"] is Array:
			var comp_arr: Array[Dictionary] = []
			for mc_var in bg["composition"] as Array:
				if mc_var is Dictionary:
					var mc: Dictionary = mc_var as Dictionary
					var m_uid: String = String(mc.get("unit_id", ""))
					var m_cnt: int = int(mc.get("count", 0))
					if not m_uid.is_empty() and m_cnt > 0:
						comp_arr.append({"unit_id": m_uid, "count": m_cnt})
			if comp_arr.size() >= 2:
				bg_entry["composition"] = comp_arr
		p.battle_groups_pref.append(bg_entry)
	p.battle_heroes_pref.clear()
	for hid_var in (d.get("battle_heroes_pref", []) as Array):
		p.battle_heroes_pref.append(String(hid_var))
	p.battle_commander_hero_id = String(d.get("battle_commander_hero_id", ""))
	return p


static func troop_stacks_from_dict(rows: Array) -> Array[Dictionary]:
	var stacks: Array[Dictionary] = []
	for row in rows:
		var st: Dictionary = row as Dictionary
		var count: int = int(st.get("count", 0))
		if count > 0:
			stacks.append({
				"unit_id": String(st.get("unit_id", "")),
				"count": count,
				"wounded": clampi(int(st.get("wounded", 0)), 0, count),
				"xp": maxi(0, int(st.get("xp", 0))),
			})
	return stacks
