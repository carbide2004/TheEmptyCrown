class_name CampaignWorld
extends RefCounted
## Pure headless-safe Mount & Blade Warband-inspired overworld campaign simulation for Calardia.
## Zero dependencies on Godot visual/UI/Audio nodes.
## Manages 6-kingdom continental map, Warband time flow, 36 settlements, roaming bandit AI,
## mercenary economy (wages, food, morale, loot, ransom, bounties), pre-battle grouping bridge, and JSON save/load.

const CAMPAIGN_DATA_PATH: String = "res://data/campaign_world.json"
const HERO_DATA_PATH: String = "res://data/heroes.json"
const DEFAULT_SAVE_PATH: String = "user://calardia_campaign_save.json"
const HOURS_PER_REAL_SECOND: float = 1.65
const MAX_EVENT_LOG: int = 40

var registry: DataRegistry
var terrain: CampaignTerrain = CampaignTerrain.new()
var campaign_data: Dictionary = {}
var rules: Dictionary = {}
var hero_data: Dictionary = {}
var hero_rules: Dictionary = {}
var companion_templates: Array = []
var bandit_boss_templates: Array = []
var food_catalog: Array = []
var bandit_templates: Array = []

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var world_seed: int = 420619
var is_tutorial_campaign: bool = false

# World clock (Warband style: starts Day 1, 08:00)
var campaign_hours: float = 8.0
var last_daily_tick_day: int = 0
var last_payroll_day: int = 0
var time_paused: bool = false
var time_speed: float = 1.0 # 1.0 or 2.5
var waiting_in_camp: bool = false
var resting_settlement_id: String = ""
var _rest_hours_accum: float = 0.0

# Entities
var player: CampaignParty = null
var settlements: Array[CampaignSettlement] = []
var settlement_by_id: Dictionary = {} # id -> CampaignSettlement
var bandits: Array[CampaignParty] = []
var _next_bandit_seq: int = 1

# Mercenary Bounty Contract (one active contract at a time)
## {} or {"id", "issuer_settlement_id", "issuer_name_zh", "target_faction", "target_label_zh", "required", "progress", "reward_gold", "reward_renown"}
var active_bounty: Dictionary = {}

# Pending UI triggers (consumed by CampaignView)
var pending_encounter_bandit_id: String = ""
var pending_settlement_id: String = ""
var active_battle_context: Dictionary = {}
var last_debrief: Dictionary = {}

# Campaign event ticker
## Array of {"day": int, "hour": int, "text": String, "tone": String}
var event_log: Array[Dictionary] = []


func load_static_data(p_registry: DataRegistry = null) -> bool:
	if p_registry != null and p_registry.is_loaded():
		registry = p_registry
	else:
		registry = DataRegistry.new()
		if not registry.load_all():
			push_error("CampaignWorld: Failed to load DataRegistry.")
			return false

	if not FileAccess.file_exists(CAMPAIGN_DATA_PATH):
		push_error("CampaignWorld: Missing %s" % CAMPAIGN_DATA_PATH)
		return false
	var f: FileAccess = FileAccess.open(CAMPAIGN_DATA_PATH, FileAccess.READ)
	if f == null:
		push_error("CampaignWorld: Failed to open %s" % CAMPAIGN_DATA_PATH)
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		push_error("CampaignWorld: Invalid JSON root in %s" % CAMPAIGN_DATA_PATH)
		return false

	campaign_data = parsed as Dictionary
	rules = campaign_data.get("rules", {}) as Dictionary
	food_catalog = campaign_data.get("food_catalog", []) as Array
	bandit_templates = campaign_data.get("bandit_templates", []) as Array

	if FileAccess.file_exists(HERO_DATA_PATH):
		var hf: FileAccess = FileAccess.open(HERO_DATA_PATH, FileAccess.READ)
		if hf != null:
			var h_parsed: Variant = JSON.parse_string(hf.get_as_text())
			hf.close()
			if h_parsed is Dictionary:
				hero_data = h_parsed as Dictionary
				hero_rules = hero_data.get("hero_rules", {}) as Dictionary
				companion_templates = hero_data.get("tavern_companions", []) as Array
				bandit_boss_templates = hero_data.get("bandit_bosses", []) as Array
	return true


func start_new_campaign(
	start_faction_id: String = "aurelia",
	company_name_zh: String = "卡拉迪亚自由佣兵团",
	p_seed: int = 420619,
	p_registry: DataRegistry = null
) -> bool:
	if not load_static_data(p_registry):
		return false

	world_seed = p_seed
	is_tutorial_campaign = false
	rng = RandomNumberGenerator.new()
	rng.seed = world_seed

	campaign_hours = 8.0
	last_daily_tick_day = 0
	last_payroll_day = 0
	time_paused = false
	time_speed = 1.0
	waiting_in_camp = false
	resting_settlement_id = ""
	_rest_hours_accum = 0.0
	pending_encounter_bandit_id = ""
	pending_settlement_id = ""
	active_battle_context.clear()
	last_debrief.clear()
	active_bounty.clear()
	event_log.clear()
	_next_bandit_seq = 1

	# Build settlements & terrain pads
	settlements.clear()
	settlement_by_id.clear()
	var pad_positions: Array[Vector2] = []
	var s_specs: Array = campaign_data.get("settlements", []) as Array
	for spec_var in s_specs:
		var spec: Dictionary = spec_var as Dictionary
		var s: CampaignSettlement = CampaignSettlement.create_from_spec(spec, registry, rules, food_catalog, rng)
		settlements.append(s)
		settlement_by_id[s.id] = s
		pad_positions.append(s.pos)

	terrain.configure(campaign_data.get("map_bounds", {}) as Dictionary, pad_positions)

	# Generate initial mercenary bounty at each town & populate unique tavern NPC companions
	for s in settlements:
		if s.kind == "town":
			s.offered_bounty = _generate_town_bounty(s)
	_populate_tavern_companions()

	# Create player party near chosen kingdom's capital town
	var valid_fid: String = start_faction_id if registry.factions.has(start_faction_id) else "aurelia"
	var start_town: CampaignSettlement = _find_faction_town(valid_fid)
	var start_pos: Vector2 = start_town.pos + Vector2(0.0, 5.5) if start_town != null else Vector2(-30.0, 7.5)
	start_pos = terrain.clamp_to_passable(start_pos)

	var fdef: Dictionary = registry.get_faction(valid_fid)
	player = CampaignParty.new()
	player.id = "player"
	player.name_zh = company_name_zh if not company_name_zh.strip_edges().is_empty() else "卡拉迪亚自由佣兵团"
	player.kind = "player"
	player.faction_id = valid_fid
	player.color_hex = String(fdef.get("secondary_color", "#D4A338"))
	player.pos = start_pos
	player.target_pos = start_pos
	player.home_pos = start_pos
	player.gold = int(rules.get("starting_gold", 650))
	player.renown = int(rules.get("starting_renown", 10))
	player.morale = 74.0

	# Create Lv.1 mounted protagonist Hero (starts near regular soldier strength, levels up in combat)
	var p_hero: CampaignHero = CampaignHero.create_player_hero("主角·团长", valid_fid, hero_data)
	player.heroes.append(p_hero)
	player.battle_heroes_pref = [p_hero.id]
	player.battle_commander_hero_id = p_hero.id

	var retinues: Dictionary = campaign_data.get("starting_retinues", {}) as Dictionary
	var start_list: Array = retinues.get(valid_fid, retinues.get("aurelia", [])) as Array
	for item_var in start_list:
		var item: Dictionary = item_var as Dictionary
		player.add_troops(String(item.get("unit_id", "")), int(item.get("count", 5)))

	# Give starter varied rations (~12 days of food)
	player.add_food("grain", 24.0)
	player.add_food("bread", 18.0)
	player.add_food("dried_meat", 14.0)
	player.battle_groups_pref = player.build_default_battle_groups(registry, get_max_battle_squads())

	# Populate roaming bandit parties across all 6 kingdoms
	bandits.clear()
	_replenish_bandits(true)

	var town_label: String = start_town.name_zh if start_town != null else "卡拉迪亚"
	_log_event("佣兵团「%s」在 %s 扬旗启程！主角策马领军，可在城镇酒馆结识同伴英雄、清剿盗匪。" % [player.name_zh, town_label], "gold")
	return true


func start_tutorial_campaign(p_registry: DataRegistry = null) -> bool:
	## Starts a curated beginner Aurelia campaign with a nearby weak training bandit band
	## so new players can smoothly learn overworld controls, settlement visits, party upgrades, and 3D combat.
	if not start_new_campaign("aurelia", "晨曦新兵佣兵团", 202601, p_registry):
		return false
	is_tutorial_campaign = true

	# Ensure a beginner-friendly training bandit party sits nearby on passable land
	var spawn_pos: Vector2 = terrain.clamp_to_passable(player.pos + Vector2(12.0, 6.0))
	for a_idx in range(12):
		var ang: float = TAU * float(a_idx) / 12.0
		var cand: Vector2 = player.pos + Vector2(cos(ang), sin(ang)) * 13.5
		if not terrain.is_in_sea(cand.x, cand.y):
			var clamped: Vector2 = terrain.clamp_to_passable(cand)
			if clamped.distance_to(player.pos) >= 9.0:
				spawn_pos = clamped
				break

	var tb: CampaignParty = CampaignParty.new()
	tb.id = "tutorial_bandits"
	tb.name_zh = "河畔流寇（新手演练）"
	tb.kind = "bandit"
	tb.template_id = "looters"
	tb.faction_id = "aurelia"
	tb.color_hex = "#8C7456"
	tb.ai_tier = 1
	tb.loot_mult = 1.25
	tb.pos = spawn_pos
	tb.home_pos = spawn_pos
	tb.patrol_radius = 6.0
	tb.target_pos = spawn_pos
	tb.ai_rethink_timer = 5.0
	if registry.has_unit("aurelia_levy"):
		tb.add_troops("aurelia_levy", 7)
	if registry.has_unit("greystone_tribesman"):
		tb.add_troops("greystone_tribesman", 3)
	if tb.get_total_troops() > 0:
		bandits.insert(0, tb)

	_log_event("新手演练启动！跟随右上角指引熟悉沙盘行军、进城补给与 3D 战场指挥。", "gold")
	return true


func find_nearest_settlement(from_pos: Vector2, prefer_town: bool = true) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = INF
	for s in settlements:
		if prefer_town and s.kind != "town":
			continue
		var d: float = s.pos.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = s
	if best == null and prefer_town:
		return find_nearest_settlement(from_pos, false)
	return best


func find_nearest_weak_bandit(from_pos: Vector2) -> CampaignParty:
	for b in bandits:
		if b.id == "tutorial_bandits":
			return b
	var p_str: float = player.get_combat_strength(registry, hero_rules) if player != null else 100.0
	var best_weak: CampaignParty = null
	var best_weak_d: float = INF
	var best_any: CampaignParty = null
	var best_any_d: float = INF
	for b in bandits:
		var d: float = b.pos.distance_to(from_pos)
		if d < best_any_d:
			best_any_d = d
			best_any = b
		if b.get_combat_strength(registry, hero_rules) <= p_str * 1.1 and d < best_weak_d:
			best_weak_d = d
			best_weak = b
	return best_weak if best_weak != null else best_any


func get_max_battle_squads() -> int:
	return clampi(int(rules.get("max_battle_squads", 6)), 1, 8)


func get_max_deployed_heroes() -> int:
	return clampi(int(hero_rules.get("max_deployed_heroes", 3)), 1, 3)


func get_current_day() -> int:
	return int(floor(campaign_hours / 24.0)) + 1


func get_current_hour_of_day() -> float:
	return fmod(campaign_hours, 24.0)


func get_days_until_payroll() -> int:
	var interval: int = maxi(1, int(rules.get("payroll_interval_days", 7)))
	var elapsed_days: int = int(floor(campaign_hours / 24.0))
	var next_pay_day: int = ((last_payroll_day / interval) + 1) * interval
	return maxi(1, next_pay_day - elapsed_days)


func is_time_flowing() -> bool:
	if player == null or time_paused:
		return false
	if not pending_encounter_bandit_id.is_empty() or not pending_settlement_id.is_empty():
		return false
	return player.is_moving or waiting_in_camp or (not resting_settlement_id.is_empty())


func get_time_status_zh() -> String:
	if not pending_encounter_bandit_id.is_empty():
		return "遭遇敌军"
	if not pending_settlement_id.is_empty():
		return "驻足定居点"
	if time_paused:
		return "手动暂停"
	if not resting_settlement_id.is_empty():
		return "城内休养中"
	if waiting_in_camp:
		return "扎营休整中"
	if player != null and player.is_moving:
		return "行军推进中 (%.1fx)" % time_speed
	return "原地静止（时间暂停）"


func order_move_to(world_xz: Vector2) -> void:
	if player == null:
		return
	waiting_in_camp = false
	resting_settlement_id = ""
	pending_settlement_id = ""
	var clamped: Vector2 = terrain.clamp_to_passable(world_xz)
	player.target_pos = clamped
	player.target_party_id = ""
	player.target_settlement_id = ""
	player.is_moving = player.pos.distance_to(clamped) > 0.6


func order_interact_settlement(settlement_id: String) -> void:
	if player == null or not settlement_by_id.has(settlement_id):
		return
	var s: CampaignSettlement = settlement_by_id[settlement_id] as CampaignSettlement
	waiting_in_camp = false
	resting_settlement_id = ""
	var interact_r: float = float(rules.get("settlement_interact_radius", 4.2))
	if player.pos.distance_to(s.pos) <= interact_r:
		stop_player()
		pending_settlement_id = s.id
		return
	player.target_pos = s.pos
	player.target_settlement_id = s.id
	player.target_party_id = ""
	player.is_moving = true


func order_intercept_bandit(bandit_id: String) -> void:
	if player == null:
		return
	var b: CampaignParty = get_bandit(bandit_id)
	if b == null:
		return
	waiting_in_camp = false
	resting_settlement_id = ""
	pending_settlement_id = ""
	player.target_party_id = bandit_id
	player.target_settlement_id = ""
	player.target_pos = b.pos
	player.is_moving = true


func stop_player() -> void:
	if player == null:
		return
	player.is_moving = false
	player.target_pos = player.pos
	player.target_party_id = ""
	player.target_settlement_id = ""


func set_waiting_in_camp(enabled: bool) -> void:
	waiting_in_camp = enabled
	if enabled:
		stop_player()
		resting_settlement_id = ""


func start_resting_in_town(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇旅店休整"}
	if player.get_wounded_troops() <= 0 and not player.has_any_wounded_hero() and player.morale >= 88.0:
		return {"ok": false, "reason": "全军士兵与英雄均状态完好，无需住店休养"}
	var cost: int = int(rules.get("town_rest_cost_per_day", 25))
	if player.gold < cost:
		return {"ok": false, "reason": "旅店住宿费不足（需要 %d 第纳尔/天）" % cost}
	stop_player()
	waiting_in_camp = false
	pending_settlement_id = ""
	resting_settlement_id = settlement_id
	_rest_hours_accum = 0.0
	_log_event("战团入住 %s 旅店休养伤员与英雄（%d 第纳尔/天）。" % [s.name_zh, cost], "info")
	return {"ok": true}


func stop_resting() -> void:
	resting_settlement_id = ""
	_rest_hours_accum = 0.0


func step(real_dt: float) -> void:
	if real_dt <= 0.0 or not is_time_flowing():
		return
	var clamped_dt: float = minf(real_dt, 0.10)
	var dh: float = clamped_dt * HOURS_PER_REAL_SECOND * time_speed
	campaign_hours += dh

	# Decrement encounter cooldowns
	player.encounter_cooldown = maxf(0.0, player.encounter_cooldown - dh)
	for b in bandits:
		b.encounter_cooldown = maxf(0.0, b.encounter_cooldown - dh)

	# 1. Step Player Movement
	if player.is_moving:
		_step_player_movement(dh)

	# 2. Step Town Rest healing timer
	if not resting_settlement_id.is_empty():
		_step_town_rest(dh)

	# 3. Step Roaming Bandit AI & Encounter Detection
	_step_bandits(dh)

	# 4. Daily & Weekly Ticks
	var cur_day_index: int = int(floor(campaign_hours / 24.0))
	while last_daily_tick_day < cur_day_index:
		last_daily_tick_day += 1
		_process_daily_tick(last_daily_tick_day)


func _step_player_movement(dh: float) -> void:
	# Track moving target party if intercepting
	if not player.target_party_id.is_empty():
		var tgt_b: CampaignParty = get_bandit(player.target_party_id)
		if tgt_b == null:
			stop_player()
			return
		player.target_pos = tgt_b.pos

	var feat: Dictionary = terrain.get_terrain_features(player.pos.x, player.pos.y)
	var spd: float = player.get_map_speed(registry, float(feat["move_speed_mult"]))
	var move_dist: float = spd * dh
	var to_tgt: Vector2 = player.target_pos - player.pos
	var dist: float = to_tgt.length()

	if not player.target_settlement_id.is_empty():
		var interact_r: float = float(rules.get("settlement_interact_radius", 4.2))
		if dist <= interact_r:
			var sid: String = player.target_settlement_id
			stop_player()
			pending_settlement_id = sid
			return

	if dist <= maxf(0.45, move_dist):
		if terrain.is_passable(player.target_pos.x, player.target_pos.y):
			player.pos = player.target_pos
		if player.target_party_id.is_empty():
			stop_player()
		return

	var dir: Vector2 = to_tgt / dist
	player.facing = dir
	var next_pos: Vector2 = _move_with_terrain_slide(player.pos, dir, move_dist)
	if next_pos.distance_squared_to(player.pos) < 0.0004:
		stop_player()
	else:
		player.pos = next_pos


func _step_town_rest(dh: float) -> void:
	_rest_hours_accum += dh
	if _rest_hours_accum < 24.0:
		return
	_rest_hours_accum -= 24.0
	var s: CampaignSettlement = get_settlement(resting_settlement_id)
	var cost: int = int(rules.get("town_rest_cost_per_day", 25))
	if player.gold < cost:
		_log_event("旅店资金不足，战团结束在 %s 的休养。" % (s.name_zh if s != null else "城镇"), "warn")
		resting_settlement_id = ""
		return
	player.gold -= cost
	var med_bonus: int = player.get_best_medicine()
	var healed: int = player.heal_wounded(4 + med_bonus + player.get_wounded_troops() / 2)
	# Town rest gives an extra day of accelerated Romance Hero wound recovery
	var g_stat: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	var med_spd: float = 1.0 + float(med_bonus) * float(g_stat.get("medicine_hero_heal_speed", 0.18))
	for h in player.heroes:
		if h.tick_daily_recovery(1.2 * med_spd):
			_log_event("%s 伤势痊愈，恢复了演义韧性！" % h.name_zh, "gold")
	player.morale = clampf(player.morale + 5.5, 0.0, 100.0)
	if healed > 0:
		_log_event("在 %s 休养一日（-%d 第纳尔），%d 名伤员痊愈归队。" % [s.name_zh if s != null else "城镇", cost, healed], "good")
	if player.get_wounded_troops() == 0 and not player.has_any_wounded_hero() and player.morale >= 88.0:
		_log_event("全军士兵与英雄均已痊愈，战团整装待发！", "gold")
		resting_settlement_id = ""


func _step_bandits(dh: float) -> void:
	var vision_r: float = float(rules.get("bandit_vision_radius", 24.0))
	var enc_r: float = float(rules.get("encounter_radius", 3.4))
	var player_str: float = maxf(10.0, player.get_combat_strength(registry, hero_rules))
	var player_safe: bool = (not resting_settlement_id.is_empty()) or (not pending_settlement_id.is_empty())

	for b in bandits:
		var to_player: Vector2 = player.pos - b.pos
		var d_player: float = to_player.length()

		# Check encounter contact first
		if not player_safe and d_player <= enc_r and player.encounter_cooldown <= 0.0 and b.encounter_cooldown <= 0.0:
			stop_player()
			waiting_in_camp = false
			pending_encounter_bandit_id = b.id
			return

		# Decide bandit AI state (Chase weaker / Flee stronger / Patrol)
		# Keep the beginner training bandit patrolling calmly near camp so new players can reliably intercept it.
		var is_tut_bandit: bool = (b.id == "tutorial_bandits")
		var b_str: float = b.get_combat_strength(registry, hero_rules)
		if is_tut_bandit:
			b.ai_state = "patrol"
		elif not player_safe and d_player <= vision_r and b.encounter_cooldown <= 0.0:
			if b_str >= player_str * 1.06:
				b.ai_state = "chase"
				b.target_pos = player.pos
			elif player_str >= b_str * 1.22:
				b.ai_state = "flee"
				var away: Vector2 = (b.pos - player.pos).normalized() if d_player > 0.01 else Vector2(1.0, 0.0)
				b.target_pos = terrain.clamp_to_passable(b.pos + away * 18.0)
			else:
				b.ai_state = "patrol"
		else:
			b.ai_state = "patrol"

		b.ai_rethink_timer -= dh
		if b.ai_state == "patrol":
			if b.ai_rethink_timer <= 0.0 or b.pos.distance_to(b.target_pos) < 1.8:
				b.ai_rethink_timer = rng.randf_range(5.0, 14.0)
				b.target_pos = _pick_passable_point_near(b.home_pos, b.patrol_radius)

		# Move bandit
		var b_feat: Dictionary = terrain.get_terrain_features(b.pos.x, b.pos.y)
		var b_spd: float = b.get_map_speed(registry, float(b_feat["move_speed_mult"]))
		if is_tut_bandit:
			b_spd *= 0.45
		elif b.ai_state == "patrol":
			b_spd *= 0.62
		var to_b_tgt: Vector2 = b.target_pos - b.pos
		var d_tgt: float = to_b_tgt.length()
		if d_tgt > 0.35:
			var b_dir: Vector2 = to_b_tgt / d_tgt
			b.facing = b_dir
			b.is_moving = true
			b.pos = _move_with_terrain_slide(b.pos, b_dir, minf(d_tgt, b_spd * dh))
		else:
			b.is_moving = false


func _process_daily_tick(day_idx: int) -> void:
	# 1. Food consumption & morale update
	var food_need: float = player.get_daily_food_need(rules)
	var fed: bool = player.consume_food(food_need)
	if fed:
		var variety_bonus: float = player.get_food_morale_bonus(food_catalog)
		var target_morale: float = clampf(54.0 + variety_bonus * 2.2 + minf(12.0, float(player.renown) * 0.15), 40.0, 96.0)
		player.morale = clampf(move_toward(player.morale, target_morale, 3.5), 0.0, 100.0)
	else:
		player.morale = maxf(5.0, player.morale - 11.0)
		_log_event("⚠ 战团断粮！士气大跌，请尽快前往城镇市场购置口粮！", "danger")
		if player.morale <= 22.0 and player.get_total_troops() > 3:
			var deserted: String = _desert_one_troop()
			if not deserted.is_empty():
				_log_event("⚠ 饥饿难耐，1 名 %s 逃离了战团！" % deserted, "danger")

	# 2. Natural wounded recovery (regular troops + Romance Heroes)
	var med_lvl: int = player.get_best_medicine()
	var g_stat: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	var med_hero_mult: float = 1.0 + float(med_lvl) * float(g_stat.get("medicine_hero_heal_speed", 0.18))
	var camp_hero_mult: float = (1.45 if waiting_in_camp else 1.0) * med_hero_mult
	for h in player.heroes:
		if h.tick_daily_recovery(camp_hero_mult):
			_log_event("%s 伤势痊愈，重新恢复了演义韧性！" % h.name_zh, "gold")

	if resting_settlement_id.is_empty() and player.get_wounded_troops() > 0:
		var heal_n: int = (3 + med_lvl + player.get_wounded_troops() / 3) if waiting_in_camp else (1 + med_lvl / 2 + player.get_wounded_troops() / 5)
		var healed: int = player.heal_wounded(heal_n)
		if healed > 0:
			_log_event("行军途中 %d 名伤员恢复战力。" % healed, "good")

	# 3. Settlement daily restock
	for s in settlements:
		s.restock_daily(registry, food_catalog, rng, rules)
		if s.kind == "town" and s.offered_bounty.is_empty():
			if active_bounty.is_empty() or String(active_bounty.get("issuer_settlement_id", "")) != s.id:
				s.offered_bounty = _generate_town_bounty(s)

	# 4. Replenish roaming bandits gently
	_replenish_bandits(false)

	# 5. Weekly payroll check (every 7 days)
	var interval: int = maxi(1, int(rules.get("payroll_interval_days", 7)))
	if day_idx > 0 and (day_idx - last_payroll_day) >= interval:
		last_payroll_day = day_idx
		_process_weekly_payroll()


func _process_weekly_payroll() -> void:
	var wage: int = player.get_weekly_wage(registry, hero_rules)
	if wage <= 0:
		return
	if player.gold >= wage:
		player.gold -= wage
		player.morale = clampf(player.morale + 2.0, 0.0, 100.0)
		_log_event("周薪发放日：支付了 %d 第纳尔军饷（剩余 %d 第纳尔）。" % [wage, player.gold], "gold")
	else:
		var paid: int = player.gold
		var shortfall: int = wage - paid
		player.gold = 0
		player.morale = maxf(5.0, player.morale - 15.0)
		_log_event("⚠ 军饷拖欠！仅支付 %d / %d 第纳尔（欠 %d），全军士气骤降！" % [paid, wage, shortfall], "danger")
		if player.morale <= 30.0 and player.get_total_troops() > 4:
			var deserted: String = _desert_one_troop()
			if not deserted.is_empty():
				_log_event("⚠ 因拖欠军饷，1 名 %s 弃队离去！" % deserted, "danger")


func _desert_one_troop() -> String:
	if player.troops.is_empty():
		return ""
	var idx: int = rng.randi_range(0, player.troops.size() - 1)
	var uid: String = String(player.troops[idx].get("unit_id", ""))
	var udef: Dictionary = registry.get_unit(uid)
	player.remove_troops(uid, 1, false)
	return String(udef.get("name_zh", uid))


# =========================================================================
# Settlement Interactions (Village Recruitment, Town Market/Tavern/Bounty)
# =========================================================================

func get_settlement(settlement_id: String) -> CampaignSettlement:
	if settlement_by_id.has(settlement_id):
		return settlement_by_id[settlement_id] as CampaignSettlement
	return null


func get_bandit(bandit_id: String) -> CampaignParty:
	for b in bandits:
		if b.id == bandit_id:
			return b
	return null


func recruit_from_village(settlement_id: String, requested_count: int) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "village":
		return {"ok": false, "reason": "无效村庄"}
	if requested_count <= 0 or s.recruits_available <= 0:
		return {"ok": false, "reason": "当前没有可招募的乡勇"}

	var cap: int = player.get_party_limit(rules, hero_rules)
	var space: int = maxi(0, cap - player.get_total_troops())
	if space <= 0:
		return {"ok": false, "reason": "部队人数已达上限（%d/%d），提升声望可扩编" % [player.get_total_troops(), cap]}

	var cost_u: int = maxi(1, s.recruit_cost)
	var afford: int = player.gold / cost_u
	if afford <= 0:
		return {"ok": false, "reason": "第纳尔不足（每人需要 %d）" % cost_u}

	var do_n: int = mini(requested_count, mini(s.recruits_available, mini(space, afford)))
	s.recruits_available -= do_n
	player.gold -= do_n * cost_u
	player.add_troops(s.recruits_unit_id, do_n)
	var udef: Dictionary = registry.get_unit(s.recruits_unit_id)
	var uname: String = String(udef.get("name_zh", s.recruits_unit_id))
	_log_event("在 %s 招募了 %d 名 %s（-%d 第纳尔）。" % [s.name_zh, do_n, uname, do_n * cost_u], "good")
	return {"ok": true, "recruited": do_n, "gold_spent": do_n * cost_u, "unit_name_zh": uname}


func buy_food_from_town(settlement_id: String, food_id: String, packs: int = 1) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇市场购买口粮"}
	if packs <= 0:
		return {"ok": false, "reason": "购买数量无效"}
	var stock: int = int(s.market_food_stock.get(food_id, 0))
	if stock <= 0:
		return {"ok": false, "reason": "该粮食物资已售罄"}
	var spec: Dictionary = _find_food_spec(food_id)
	if spec.is_empty():
		return {"ok": false, "reason": "未知口粮类型"}

	var unit_price: int = s.get_food_price(spec)
	var do_n: int = mini(packs, mini(stock, player.gold / unit_price))
	if do_n <= 0:
		return {"ok": false, "reason": "第纳尔不足（单价 %d）" % unit_price}

	s.market_food_stock[food_id] = stock - do_n
	player.gold -= do_n * unit_price
	var added_rations: float = float(spec.get("rations", 14.0)) * float(do_n)
	player.add_food(food_id, added_rations)
	_log_event("在 %s 购入 %d 份 %s（-%d 第纳尔）。" % [s.name_zh, do_n, String(spec.get("name_zh", food_id)), do_n * unit_price], "info")
	return {"ok": true, "bought": do_n, "gold_spent": do_n * unit_price}


func sell_all_loot_at_town(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇市场出售战利品"}
	var val: int = player.get_total_loot_value()
	if val <= 0:
		return {"ok": false, "reason": "行囊中没有可出售的战利品"}
	var item_cnt: int = 0
	for it in player.loot_items:
		item_cnt += int(it.get("count", 0))
	player.loot_items.clear()
	player.gold += val
	_log_event("在 %s 售出 %d 件战利品，入账 +%d 第纳尔。" % [s.name_zh, item_cnt, val], "gold")
	return {"ok": true, "gold_earned": val, "items_sold": item_cnt}


func ransom_all_prisoners_at_town(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇酒馆赎卖俘虏"}
	var p_total: int = player.get_total_prisoners()
	if p_total <= 0:
		return {"ok": false, "reason": "当前没有押解的俘虏"}

	var gold_sum: int = player.get_total_prisoner_ransom(registry, rules)
	player.prisoners.clear()
	player.gold += gold_sum
	_log_event("在 %s 将 %d 名俘虏交给赎金经纪人，获得 +%d 第纳尔。" % [s.name_zh, p_total, gold_sum], "gold")
	return {"ok": true, "prisoners_sold": p_total, "gold_earned": gold_sum}


func hire_tavern_mercenary(settlement_id: String, offer_index: int, count: int) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇酒馆雇佣佣兵"}
	if offer_index < 0 or offer_index >= s.tavern_mercenaries.size():
		return {"ok": false, "reason": "佣兵名额已失效"}

	var offer: Dictionary = s.tavern_mercenaries[offer_index]
	var avail: int = int(offer.get("count", 0))
	var cost_u: int = maxi(1, int(offer.get("cost_per_unit", 65)))
	var space: int = maxi(0, player.get_party_limit(rules, hero_rules) - player.get_total_troops())
	if space <= 0:
		return {"ok": false, "reason": "部队人数已达上限"}
	var do_n: int = mini(count, mini(avail, mini(space, player.gold / cost_u)))
	if do_n <= 0:
		return {"ok": false, "reason": "第纳尔不足（每人 %d）" % cost_u}

	var uid: String = String(offer.get("unit_id", ""))
	player.gold -= do_n * cost_u
	player.add_troops(uid, do_n)
	offer["count"] = avail - do_n
	if int(offer["count"]) <= 0:
		s.tavern_mercenaries.remove_at(offer_index)
	else:
		s.tavern_mercenaries[offer_index] = offer

	var udef: Dictionary = registry.get_unit(uid)
	var uname: String = String(udef.get("name_zh", uid))
	_log_event("在 %s 酒馆雇佣了 %d 名 %s（-%d 第纳尔）。" % [s.name_zh, do_n, uname, do_n * cost_u], "good")
	return {"ok": true, "hired": do_n, "gold_spent": do_n * cost_u, "unit_name_zh": uname}


func hire_tavern_companion(settlement_id: String, hero_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇酒馆招募英雄同伴"}
	var found_idx: int = -1
	for i in range(s.tavern_companions.size()):
		if s.tavern_companions[i].id == hero_id:
			found_idx = i
			break
	if found_idx < 0:
		return {"ok": false, "reason": "该酒馆同伴已离开"}
	var h: CampaignHero = s.tavern_companions[found_idx]
	if player.gold < h.hire_cost:
		return {"ok": false, "reason": "第纳尔不足（招募费 %d 第纳尔）" % h.hire_cost}
	player.gold -= h.hire_cost
	s.tavern_companions.remove_at(found_idx)
	player.heroes.append(h)
	# Auto-add to deployed hero preference if under cap
	if player.battle_heroes_pref.size() < get_max_deployed_heroes() and not player.battle_heroes_pref.has(h.id):
		player.battle_heroes_pref.append(h.id)
	_log_event("%s（%s，Lv.%d）在 %s 酒馆加入了战团（-%d 第纳尔）！" % [h.name_zh, h.title_zh, h.level, s.name_zh, h.hire_cost], "gold")
	return {"ok": true, "hero_name_zh": h.name_zh, "gold_spent": h.hire_cost}


func dismiss_companion(hero_id: String) -> Dictionary:
	for i in range(player.heroes.size()):
		var h: CampaignHero = player.heroes[i]
		if h.id != hero_id:
			continue
		if h.is_player:
			return {"ok": false, "reason": "无法解雇主角本人"}
		player.heroes.remove_at(i)
		player.battle_heroes_pref.erase(hero_id)
		if player.battle_commander_hero_id == hero_id:
			var ph: CampaignHero = player.get_player_hero()
			player.battle_commander_hero_id = ph.id if ph != null else ""
		# Return living companion to their home kingdom town tavern
		if h.alive:
			var home_town: CampaignSettlement = _find_faction_town(h.faction_id)
			if home_town != null:
				home_town.tavern_companions.append(h)
		_log_event("已与同伴 %s 分道扬镳。" % h.name_zh, "info")
		return {"ok": true, "hero_name_zh": h.name_zh}
	return {"ok": false, "reason": "未找到该同伴"}


func spend_hero_stat_point(hero_id: String, stat_name: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	var h: CampaignHero = player.get_hero(hero_id)
	if h == null or not h.alive:
		return {"ok": false, "reason": "英雄不可用"}
	if not h.spend_stat_point(stat_name):
		return {"ok": false, "reason": "可用属性点不足"}
	return {"ok": true, "hero_name_zh": h.name_zh, "stat": stat_name}


func accept_town_bounty(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "无效城镇"}
	if not active_bounty.is_empty():
		return {"ok": false, "reason": "你已有正在执行中的清剿悬赏令"}
	if s.offered_bounty.is_empty():
		s.offered_bounty = _generate_town_bounty(s)
	active_bounty = s.offered_bounty.duplicate(true)
	s.offered_bounty.clear()
	_log_event("接取悬赏：%s 委托清剿 %d 股%s（赏金 %d 第纳尔）。" % [
		s.name_zh,
		int(active_bounty["required"]),
		String(active_bounty["target_label_zh"]),
		int(active_bounty["reward_gold"]),
	], "gold")
	return {"ok": true, "bounty": active_bounty.duplicate(true)}


func turn_in_bounty(settlement_id: String) -> Dictionary:
	if active_bounty.is_empty():
		return {"ok": false, "reason": "当前无悬赏令"}
	if String(active_bounty.get("issuer_settlement_id", "")) != settlement_id:
		return {"ok": false, "reason": "请返回发布城镇「%s」领取赏金" % String(active_bounty.get("issuer_name_zh", ""))}
	if int(active_bounty.get("progress", 0)) < int(active_bounty.get("required", 1)):
		return {"ok": false, "reason": "尚未完成清剿目标"}

	var reward_g: int = int(active_bounty.get("reward_gold", 300))
	var reward_r: int = int(active_bounty.get("reward_renown", 12))
	player.gold += reward_g
	player.renown += reward_r
	player.morale = clampf(player.morale + 5.0, 0.0, 100.0)
	var issuer_name: String = String(active_bounty.get("issuer_name_zh", "城镇"))
	active_bounty.clear()

	var s: CampaignSettlement = get_settlement(settlement_id)
	if s != null:
		s.offered_bounty = _generate_town_bounty(s)
	_log_event("完成 %s 悬赏令！获得 +%d 第纳尔，+%d 声望！" % [issuer_name, reward_g, reward_r], "gold")
	return {"ok": true, "gold_earned": reward_g, "renown_earned": reward_r}


# =========================================================================
# Encounter, Free Battle Grouping & Tactical Battle Bridge
# =========================================================================

func get_encounter_terrain_preview() -> Dictionary:
	if player == null:
		return {}
	return terrain.get_terrain_features(player.pos.x, player.pos.y)


func get_initial_battle_groups_for_player() -> Array[Dictionary]:
	if player == null:
		return []
	var max_sq: int = get_max_battle_squads()
	if not player.battle_groups_pref.is_empty():
		var sanitized: Array[Dictionary] = player.validate_battle_groups(player.battle_groups_pref, registry, max_sq)
		if not sanitized.is_empty():
			return sanitized
	return player.build_default_battle_groups(registry, max_sq)


func get_initial_battle_heroes_for_player() -> Dictionary:
	if player == null:
		return {"hero_ids": [], "commander_id": ""}
	var max_h: int = get_max_deployed_heroes()
	if not player.battle_heroes_pref.is_empty():
		var sanitized: Dictionary = player.validate_deployed_heroes(player.battle_heroes_pref, player.battle_commander_hero_id, max_h)
		var h_ids: Array[String] = sanitized["hero_ids"] as Array[String]
		if not h_ids.is_empty():
			return sanitized
	return player.build_default_deployed_heroes(max_h)


func attempt_retreat_from_encounter(bandit_id: String) -> Dictionary:
	var b: CampaignParty = get_bandit(bandit_id)
	pending_encounter_bandit_id = ""
	if b == null:
		return {"ok": true, "cost_gold": 0}

	var p_spd: float = player.get_map_speed(registry)
	var b_spd: float = b.get_map_speed(registry)
	var away: Vector2 = (player.pos - b.pos).normalized() if player.pos.distance_to(b.pos) > 0.05 else Vector2(0.0, 1.0)
	player.pos = terrain.clamp_to_passable(player.pos + away * 3.8)
	b.pos = terrain.clamp_to_passable(b.pos - away * 2.5)
	player.encounter_cooldown = 3.8
	b.encounter_cooldown = 4.2
	stop_player()

	var toll: int = 0
	if b_spd > p_spd:
		toll = mini(player.gold, 35)
		player.gold -= toll
		player.morale = maxf(10.0, player.morale - 4.0)
		_log_event("舍弃部分辎重（-%d 第纳尔）摆脱了 %s 的追击。" % [toll, b.name_zh], "warn")
	else:
		player.morale = maxf(10.0, player.morale - 1.5)
		_log_event("凭借更高机动成功甩开了 %s。" % b.name_zh, "info")
	return {"ok": true, "cost_gold": toll}


func prepare_encounter_battle(
	bandit_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	var b: CampaignParty = get_bandit(bandit_id)
	if b == null or player == null:
		return null

	var max_sq: int = get_max_battle_squads()
	var max_h: int = get_max_deployed_heroes()
	var valid_p_groups: Array[Dictionary] = player.validate_battle_groups(player_groups_raw, registry, max_sq)
	if valid_p_groups.is_empty() and player_groups_raw.is_empty() and not use_explicit_heroes:
		valid_p_groups = player.build_default_battle_groups(registry, max_sq)

	var hero_sel: Dictionary
	if use_explicit_heroes:
		hero_sel = player.validate_deployed_heroes(deployed_hero_ids_raw, commander_hero_id_raw, max_h)
	elif not deployed_hero_ids_raw.is_empty():
		hero_sel = player.validate_deployed_heroes(deployed_hero_ids_raw, commander_hero_id_raw, max_h)
	else:
		hero_sel = get_initial_battle_heroes_for_player()

	var valid_hero_ids: Array[String] = hero_sel["hero_ids"] as Array[String]
	var cmd_hero_id: String = String(hero_sel["commander_id"])

	# Must deploy at least 1 hero or 1 regular squad
	if valid_p_groups.is_empty() and valid_hero_ids.is_empty():
		return null

	player.battle_groups_pref = valid_p_groups.duplicate(true)
	player.battle_heroes_pref = valid_hero_ids.duplicate()
	player.battle_commander_hero_id = cmd_hero_id

	# Build team 0 combined entries: Deployed Heroes first (one designated commander), then Regular Squads (no fake star)
	var team0_entries: Array[Dictionary] = []
	var deploy_w_hp: float = float(hero_rules.get("wounded_deploy_hp_ratio", 0.45))
	for hid in valid_hero_ids:
		var h: CampaignHero = player.get_hero(hid)
		if h == null or not h.alive:
			continue
		var h_udef: Dictionary = h.to_battle_unit_def(registry, hero_rules)
		var start_hp_r: float = clampf(h.hp_ratio, 0.25, deploy_w_hp) if not h.resilient else clampf(h.hp_ratio, 0.35, 1.0)
		team0_entries.append({
			"unit_id": String(h_udef["id"]),
			"count": 1,
			"is_commander": (h.id == cmd_hero_id),
			"formation_id": "line",
			"is_hero": true,
			"hero_id": h.id,
			"start_hp_ratio": start_hp_r,
			"unit_def_override": h_udef,
		})
	for g in valid_p_groups:
		var reg_entry: Dictionary = g.duplicate(true)
		# Romance mode: Heroes replace starred regular squads in campaign battles
		reg_entry["is_commander"] = false
		team0_entries.append(reg_entry)

	# Build team 1 entries: Rare Bandit Boss hero (if any) + regular bandit squads
	var enemy_groups: Array[Dictionary] = b.build_default_battle_groups(registry, max_sq)
	var team1_entries: Array[Dictionary] = []
	for bh in b.heroes:
		if not bh.alive:
			continue
		var b_udef: Dictionary = bh.to_battle_unit_def(registry, hero_rules)
		team1_entries.append({
			"unit_id": String(b_udef["id"]),
			"count": 1,
			"is_commander": true,
			"formation_id": "line",
			"is_hero": true,
			"hero_id": bh.id,
			"start_hp_ratio": clampf(bh.hp_ratio, 0.35, 1.0),
			"unit_def_override": b_udef,
		})
		break
	for eg in enemy_groups:
		var e_entry: Dictionary = eg.duplicate(true)
		e_entry["is_commander"] = false
		team1_entries.append(e_entry)
	if team1_entries.is_empty():
		return null

	var params: BattleSceneParams = terrain.build_battle_scene_params(player.pos, b.ai_tier)
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		registry,
		params,
		player.faction_id,
		team0_entries,
		b.faction_id,
		team1_entries,
		false
	)

	active_battle_context = {
		"bandit_id": b.id,
		"bandit_name_zh": b.name_zh,
		"bandit_template_id": b.template_id,
		"bandit_region_faction": b.faction_id,
		"bandit_loot_mult": b.loot_mult,
		"bandit_strength": b.get_combat_strength(registry, hero_rules),
		"player_strength": player.get_combat_strength(registry, hero_rules),
		"player_groups": valid_p_groups.duplicate(true),
		"player_heroes": valid_hero_ids.duplicate(),
		"commander_hero_id": cmd_hero_id,
		"enemy_groups": enemy_groups.duplicate(true),
		"biome": params.biome,
	}
	return setup


func apply_battle_result(result: BattleResult, player_retreated: bool = false) -> Dictionary:
	## Preserve settlement order: heroes, regular troops, then enemy/rewards/regrouping.
	var ctx: Dictionary = active_battle_context.duplicate(true)
	active_battle_context.clear()
	pending_encounter_bandit_id = ""
	stop_player()
	if result == null:
		return {}

	var bandit_party: CampaignParty = get_bandit(String(ctx.get("bandit_id", "")))
	var player_won: bool = result.winner_team == 0 and not player_retreated
	var squads: Dictionary = _aggregate_battle_squads(result)
	var heroes: Dictionary = _apply_hero_battle_results(squads["player_heroes"] as Array[Dictionary], player_won, player_retreated)
	var losses: Dictionary = _apply_troop_battle_results(squads["player_units"] as Dictionary, bandit_party, player_won, player_retreated)
	var aftermath: Dictionary = _apply_enemy_battle_results(ctx, squads, losses, bandit_party, player_won, player_retreated)
	last_debrief = {
		"victory": player_won,
		"retreated": player_retreated,
		"regrouped": aftermath["regrouped"],
		"regroup_town_zh": aftermath["regroup_town_zh"],
		"enemy_name_zh": String(ctx.get("bandit_name_zh", "盗匪")),
		"player_killed": losses["killed"],
		"player_wounded": losses["wounded"],
		"player_captured": losses["captured"],
		"player_deserted": losses["deserted"],
		"rescued_troops": aftermath["rescued_troops"],
		"enemy_casualties": squads["enemy_casualties"],
		"xp_total": int(heroes["xp"]) + int(losses["xp"]),
		"gold_loot": aftermath["gold_loot"],
		"loot_value": aftermath["loot_value"],
		"prisoners_captured": aftermath["prisoners_captured"],
		"renown_gain": aftermath["renown_gain"],
		"bounty_msg": aftermath["bounty_msg"],
		"has_upgrades": player.has_any_upgradable_troops(registry, rules) or player.has_any_hero_stat_points(),
		"has_hero_points": player.has_any_hero_stat_points(),
		"hero_reports": heroes["reports"],
		"per_unit": losses["per_unit"],
	}
	return last_debrief


static func _aggregate_battle_squads(result: BattleResult) -> Dictionary:
	var enemy_casualties_total: int = 0
	# Aggregate regular squads and hero squads separately
	var p_by_unit: Dictionary = {} # uid -> {deployed, casualties, routed, kills, xp}
	var e_by_unit: Dictionary = {} # uid -> {initial, casualties}
	var p_hero_res: Array[Dictionary] = []
	var e_hero_res: Array[Dictionary] = []

	for sq_res in result.squad_results:
		var team: int = int(sq_res.get("team", 0))
		var is_h: bool = bool(sq_res.get("is_hero", false)) or not String(sq_res.get("hero_id", "")).is_empty()
		if is_h:
			if team == 0:
				p_hero_res.append(sq_res)
			elif team == 1:
				e_hero_res.append(sq_res)
				enemy_casualties_total += int(sq_res.get("casualties", 0))
			continue

		var uid: String = String(sq_res.get("unit_id", ""))
		var init_c: int = int(sq_res.get("initial", 0))
		var cas_c: int = clampi(int(sq_res.get("casualties", 0)), 0, init_c)
		var routed_c: int = clampi(int(sq_res.get("routed", 0)), 0, maxi(0, init_c - cas_c))
		var kills_c: int = int(sq_res.get("kills", 0))
		var xp_c: int = int(sq_res.get("xp", 0))

		if team == 0:
			var rec: Dictionary = p_by_unit.get(uid, {"deployed": 0, "casualties": 0, "routed": 0, "kills": 0, "xp": 0}) as Dictionary
			rec["deployed"] = int(rec["deployed"]) + init_c
			rec["casualties"] = int(rec["casualties"]) + cas_c
			rec["routed"] = int(rec["routed"]) + routed_c
			rec["kills"] = int(rec["kills"]) + kills_c
			rec["xp"] = int(rec["xp"]) + xp_c
			p_by_unit[uid] = rec
		elif team == 1:
			var erec: Dictionary = e_by_unit.get(uid, {"initial": 0, "casualties": 0}) as Dictionary
			erec["initial"] = int(erec["initial"]) + init_c
			erec["casualties"] = int(erec["casualties"]) + cas_c
			e_by_unit[uid] = erec
			enemy_casualties_total += cas_c
	return {
		"player_units": p_by_unit, "enemy_units": e_by_unit,
		"player_heroes": p_hero_res, "enemy_heroes": e_hero_res,
		"enemy_casualties": enemy_casualties_total,
	}


func _apply_hero_battle_results(p_hero_res: Array[Dictionary], player_won: bool, player_retreated: bool) -> Dictionary:
	var total_xp: int = 0
	var hero_reports: Array[Dictionary] = []
	# 1. Resolve Romance Hero outcomes (XP, Level-up, Resilience Wounded vs Lethal Peril; Heroes NEVER get captured by bandits)
	for hres in p_hero_res:
		var hid: String = String(hres.get("hero_id", ""))
		var h: CampaignHero = player.get_hero(hid)
		if h == null:
			continue
		var h_kills: int = int(hres.get("kills", 0))
		var h_ko: bool = int(hres.get("casualties", 0)) > 0
		var hp_rem: float = float(hres.get("hp_remaining", h.get_computed_max_hp(hero_rules)))
		var hp_max: float = maxf(1.0, float(hres.get("max_hp", h.get_computed_max_hp(hero_rules))))

		h.battles_fought += 1
		h.total_kills += h_kills

		# Prevent instant-retreat free XP exploit for heroes too
		var h_xp: int = 0
		if player_retreated:
			h_xp = h_kills * 28
		elif player_won:
			h_xp = h_kills * 32 + 55
		elif h_kills > 0 or h_ko:
			h_xp = h_kills * 24 + 20

		var outcome: String = "survived"
		var died_flag: bool = false
		var w_days: float = 0.0
		if h_ko:
			var ko_res: Dictionary = h.apply_knockout(hero_rules, rng)
			outcome = String(ko_res.get("outcome", "wounded"))
			died_flag = bool(ko_res.get("died", false))
			w_days = float(ko_res.get("wounded_days", 0.0))
			if died_flag:
				player.battle_heroes_pref.erase(h.id)
				if player.battle_commander_hero_id == h.id:
					var ph_f: CampaignHero = player.get_player_hero()
					player.battle_commander_hero_id = ph_f.id if ph_f != null else ""
				_log_event("噩耗！同伴 %s 在重伤无韧性状态下强行出战，力竭战死沙场！" % h.name_zh, "danger")
			else:
				_log_event("%s 在战场上重伤撤离（需休养约 %d 天恢复韧性）。" % [h.name_zh, maxi(1, int(ceil(w_days)))], "warn")
		else:
			h.hp_ratio = clampf(hp_rem / hp_max, 0.20, 1.0)

		var lv_up: int = 0
		if h.alive and h_xp > 0:
			lv_up = h.add_xp(h_xp, hero_rules)
			total_xp += h_xp
			if lv_up > 0:
				_log_event("%s 升至 Lv.%d！获得 %d 点可分配属性点！" % [h.name_zh, h.level, lv_up], "gold")

		hero_reports.append({
			"hero_id": h.id,
			"name_zh": h.name_zh,
			"is_player": h.is_player,
			"level": h.level,
			"kills": h_kills,
			"xp": h_xp,
			"levels_gained": lv_up,
			"outcome": outcome, # "survived" | "wounded" | "gravely_wounded" | "killed"
			"died": died_flag,
			"wounded_days": w_days,
			"hp_ratio": h.hp_ratio,
			"resilient": h.resilient,
		})

	# Remove permanently dead NPC companions from active hero list
	for hi in range(player.heroes.size() - 1, -1, -1):
		if not player.heroes[hi].alive and not player.heroes[hi].is_player:
			player.heroes.remove_at(hi)
	return {"reports": hero_reports, "xp": total_xp}


func _apply_troop_battle_results(
	p_by_unit: Dictionary, bandit_party: CampaignParty, player_won: bool, player_retreated: bool
) -> Dictionary:
	var total_killed: int = 0
	var total_wounded: int = 0
	var total_captured_by_enemy: int = 0
	var total_deserted: int = 0
	var total_xp: int = 0
	var per_unit_report: Array[Dictionary] = []
	# 2. Apply player regular soldier casualties, XP, AND post-defeat/retreat capture & desertion!
	var g_stat: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	var med_save_bonus: float = minf(0.24, float(player.get_best_medicine()) * float(g_stat.get("medicine_wound_save", 0.03)))
	var defeated_flag: bool = (not player_won and not player_retreated)
	var deployed_by_unit: Dictionary = {}

	for uid_var in p_by_unit.keys():
		var uid: String = String(uid_var)
		var rec: Dictionary = p_by_unit[uid] as Dictionary
		var udef: Dictionary = registry.get_unit(uid)
		var dep_n: int = int(rec["deployed"])
		var cas: int = int(rec["casualties"])
		var routed_n: int = int(rec["routed"])
		var kills_u: int = int(rec["kills"])
		var tier_u: int = int(udef.get("tier", 1))
		deployed_by_unit[uid] = dep_n

		# Prevent instant-retreat free XP exploit
		var xp_gain: int = int(rec["xp"])
		if player_retreated:
			xp_gain = kills_u * (20 + tier_u * 4)
		elif not player_won and kills_u <= 0 and cas <= 0:
			xp_gain = 0

		var armor: float = float(udef.get("armor", 10.0))
		var base_wound_c: float = (0.36 if defeated_flag else 0.48) + armor * 0.0045 + med_save_bonus
		var wound_chance: float = clampf(base_wound_c, 0.34, 0.80)

		var wounded_n: int = 0
		var killed_n: int = 0
		for _k in range(cas):
			if rng.randf() < wound_chance:
				wounded_n += 1
			else:
				killed_n += 1

		# Ensure we never kill/wound more than actual ready count in stack
		var ready_now: int = player.get_ready_count_for(uid)
		var clamped_total_loss: int = mini(cas, ready_now)
		if clamped_total_loss < cas:
			wounded_n = mini(wounded_n, clamped_total_loss)
			killed_n = clamped_total_loss - wounded_n

		if killed_n > 0:
			player.remove_troops(uid, killed_n, true)
		if wounded_n > 0:
			player.wound_troops(uid, wounded_n)

		# Post-Defeat / Post-Retreat Capture & Desertion for non-casualty survivors!
		var captured_u: int = 0
		var deserted_u: int = 0
		var surv_deployed: int = maxi(0, dep_n - cas)
		var avail_for_loss: int = mini(surv_deployed, player.get_ready_count_for(uid))
		if defeated_flag and avail_for_loss > 0:
			# On defeat, surviving soldiers don't walk home free: ~45% captured, ~25% scattered, ~30% break out wounded
			var breakout_wounded: int = 0
			for _s_i in range(avail_for_loss):
				var r_f: float = rng.randf()
				if r_f < 0.45:
					captured_u += 1
				elif r_f < 0.70:
					deserted_u += 1
				elif r_f < 0.86:
					breakout_wounded += 1
			if captured_u + deserted_u > 0:
				player.remove_troops(uid, captured_u + deserted_u, true)
			if captured_u > 0 and bandit_party != null:
				bandit_party.add_prisoners(uid, captured_u, 40)
			if breakout_wounded > 0:
				wounded_n += player.wound_troops(uid, breakout_wounded)
		elif player_retreated and avail_for_loss > 0:
			# Disciplined unrouted survivors mostly escape; routed stragglers risk pursuit capture
			var routed_pool: int = mini(routed_n, avail_for_loss)
			for _r_i in range(routed_pool):
				var rr: float = rng.randf()
				if rr < 0.25:
					captured_u += 1
				elif rr < 0.40:
					deserted_u += 1
			if captured_u + deserted_u > 0:
				player.remove_troops(uid, captured_u + deserted_u, true)
			if captured_u > 0 and bandit_party != null:
				bandit_party.add_prisoners(uid, captured_u, 40)

		if xp_gain > 0:
			player.add_xp(uid, xp_gain)

		total_killed += killed_n
		total_wounded += wounded_n
		total_captured_by_enemy += captured_u
		total_deserted += deserted_u
		total_xp += xp_gain
		per_unit_report.append({
			"unit_id": uid,
			"name_zh": String(udef.get("name_zh", uid)),
			"deployed": dep_n,
			"killed": killed_n,
			"wounded": wounded_n,
			"captured": captured_u,
			"deserted": deserted_u,
			"kills": kills_u,
			"xp": xp_gain,
		})

	# On full defeat, even wounded/reserve regular soldiers in camp risk capture when baggage train is overrun
	if defeated_flag:
		var snapshot_troops: Array[Dictionary] = player.troops.duplicate(true)
		for st in snapshot_troops:
			var r_uid: String = String(st.get("unit_id", ""))
			var cur_cnt: int = int(st.get("count", 0))
			var dep_cnt: int = int(deployed_by_unit.get(r_uid, 0))
			var camp_cnt: int = maxi(0, cur_cnt - maxi(0, dep_cnt - int(p_by_unit.get(r_uid, {}).get("casualties", 0))))
			if camp_cnt <= 0:
				continue
			var camp_cap: int = 0
			var camp_des: int = 0
			for _ci in range(camp_cnt):
				var rc: float = rng.randf()
				if rc < 0.30:
					camp_cap += 1
				elif rc < 0.48:
					camp_des += 1
			if camp_cap + camp_des > 0:
				player.remove_troops(r_uid, camp_cap + camp_des, false)
				total_captured_by_enemy += camp_cap
				total_deserted += camp_des
				if camp_cap > 0 and bandit_party != null:
					bandit_party.add_prisoners(r_uid, camp_cap, 40)
	return {
		"killed": total_killed, "wounded": total_wounded,
		"captured": total_captured_by_enemy, "deserted": total_deserted,
		"xp": total_xp, "per_unit": per_unit_report,
	}


func _apply_enemy_battle_results(
	ctx: Dictionary, squads: Dictionary, losses: Dictionary, bandit_party: CampaignParty,
	player_won: bool, player_retreated: bool
) -> Dictionary:
	var bandit_id: String = String(ctx.get("bandit_id", ""))
	var bandit_name: String = String(ctx.get("bandit_name_zh", "盗匪"))
	var e_by_unit: Dictionary = squads["enemy_units"] as Dictionary
	var e_hero_res: Array[Dictionary] = squads["enemy_heroes"] as Array[Dictionary]
	var total_killed: int = int(losses["killed"])
	var total_wounded: int = int(losses["wounded"])
	var total_captured_by_enemy: int = int(losses["captured"])
	var total_deserted: int = int(losses["deserted"])
	# 3. Apply enemy side results
	var gold_loot: int = 0
	var loot_value_added: int = 0
	var captured_prisoners: int = 0
	var rescued_troops: int = 0
	var renown_gain: int = 0
	var bounty_msg: String = ""
	var regrouped: bool = false
	var regroup_town_zh: String = ""

	if player_won:
		var l_mult: float = float(ctx.get("bandit_loot_mult", 1.0))
		var enemy_tier_sum: int = 0
		var enemy_count_sum: int = 0
		var max_pris: int = player.get_prisoner_limit(rules)

		for e_uid_var in e_by_unit.keys():
			var e_uid: String = String(e_uid_var)
			var erec: Dictionary = e_by_unit[e_uid] as Dictionary
			var e_init: int = int(erec["initial"])
			var e_udef: Dictionary = registry.get_unit(e_uid)
			var e_tier: int = int(e_udef.get("tier", 1))
			enemy_tier_sum += e_tier * e_init
			enemy_count_sum += e_init

			var cap_n: int = 0
			for _m in range(e_init):
				if rng.randf() < 0.28:
					cap_n += 1
			if cap_n > 0:
				captured_prisoners += player.add_prisoners(e_uid, cap_n, max_pris)

		# Bonus loot/renown if we defeated a rare Bandit Boss Hero!
		var boss_bonus_gold: int = 0
		var boss_bonus_renown: int = 0
		if not e_hero_res.is_empty():
			boss_bonus_gold = 140
			boss_bonus_renown = 8

		# Rescue any captive soldiers held by the defeated bandit party (including our own previously captured troops!)
		if bandit_party != null and not bandit_party.prisoners.is_empty():
			var p_cap: int = player.get_party_limit(rules, hero_rules)
			for pr in bandit_party.prisoners:
				var pr_uid: String = String(pr.get("unit_id", ""))
				var pr_cnt: int = int(pr.get("count", 0))
				var free_slots: int = maxi(0, p_cap - player.get_total_troops())
				var rescue_n: int = mini(pr_cnt, free_slots)
				if rescue_n > 0:
					player.add_troops(pr_uid, rescue_n, 0, 0)
					rescued_troops += rescue_n
			bandit_party.prisoners.clear()

		gold_loot = int(round((28.0 + float(enemy_tier_sum) * 5.5) * l_mult)) + boss_bonus_gold
		player.gold += gold_loot

		var spoils_total: int = int(round((45.0 + float(enemy_tier_sum) * 9.0) * l_mult)) + boss_bonus_gold
		var spoil_packs: int = clampi(1 + enemy_count_sum / 8, 1, 4)
		var val_per_pack: int = maxi(18, spoils_total / spoil_packs)
		var spoil_names: Array[String] = ["缴获铁剑与圆盾", "盗匪皮甲与箭囊", "战马鞍具与干粮", "劫掠银器包裹"]
		for sp_i in range(spoil_packs):
			var s_name: String = spoil_names[sp_i % spoil_names.size()]
			player.add_loot(s_name, val_per_pack, 1)
			loot_value_added += val_per_pack

		var ratio: float = float(ctx.get("bandit_strength", 100.0)) / maxf(40.0, float(ctx.get("player_strength", 100.0)))
		renown_gain = clampi(int(round(3.0 + ratio * 5.0)) + boss_bonus_renown, 2, 22)
		player.renown += renown_gain
		player.morale = clampf(player.morale + 6.5, 0.0, 100.0)

		_remove_bandit_by_id(bandit_id)

		bounty_msg = _check_bounty_progress(
			String(ctx.get("bandit_region_faction", "")),
			String(ctx.get("bandit_template_id", ""))
		)

		var rescue_tag: String = ("，解救被俘士兵 %d 人" % rescued_troops) if rescued_troops > 0 else ""
		_log_event("战胜 %s！缴获 %d 金 + 战利品 %d，俘虏 %d 人%s，声望 +%d。" % [
			bandit_name, gold_loot, loot_value_added, captured_prisoners, rescue_tag, renown_gain
		], "gold")
	else:
		# Update surviving bandit party
		if bandit_party != null:
			for e_uid_var in e_by_unit.keys():
				var e_uid: String = String(e_uid_var)
				var erec: Dictionary = e_by_unit[e_uid] as Dictionary
				var e_cas: int = int(erec["casualties"])
				if e_cas > 0:
					bandit_party.remove_troops(e_uid, e_cas, true)
			for eh_res in e_hero_res:
				if int(eh_res.get("casualties", 0)) > 0:
					var eh_id: String = String(eh_res.get("hero_id", ""))
					for bi in range(bandit_party.heroes.size() - 1, -1, -1):
						if bandit_party.heroes[bi].id == eh_id:
							bandit_party.heroes.remove_at(bi)
			if bandit_party.get_total_troops() <= 0 and bandit_party.get_living_heroes().is_empty():
				_remove_bandit_by_id(bandit_id)
				bandit_party = null
			else:
				bandit_party.encounter_cooldown = 5.0

		player.encounter_cooldown = 4.8
		player.morale = maxf(8.0, player.morale - (4.5 if player_retreated else 11.0))

		# Romance Mode Protagonist Escape & Regroup (Never captured & dragged around like Warband!)
		if player.get_total_troops() <= 0:
			regrouped = true
			var safe_town: CampaignSettlement = _find_nearest_town(player.pos)
			if safe_town != null:
				regroup_town_zh = safe_town.name_zh
				player.pos = terrain.clamp_to_passable(safe_town.pos + Vector2(0.0, 5.0))
				player.target_pos = player.pos
			var t1_uid: String = CampaignSettlement._find_faction_t1_unit(registry, player.faction_id)
			player.add_troops(t1_uid, 4, 2, 0)
			player.gold = maxi(player.gold, 120)
			_log_event("战团溃败，主帅率英雄突围脱险，在 %s 附近收拢 4 名残部重整旗鼓（%d 人被敌俘虏）。" % [
				regroup_town_zh if not regroup_town_zh.is_empty() else "附近城镇",
				total_captured_by_enemy,
			], "danger")
		else:
			if bandit_party != null:
				var sep: Vector2 = (player.pos - bandit_party.pos).normalized() if player.pos.distance_to(bandit_party.pos) > 0.05 else Vector2(0.0, 1.0)
				player.pos = terrain.clamp_to_passable(player.pos + sep * 3.2)
				player.target_pos = player.pos
				bandit_party.pos = terrain.clamp_to_passable(bandit_party.pos - sep * 2.4)
			var loss_extra: String = ""
			if total_captured_by_enemy > 0 or total_deserted > 0:
				loss_extra = "，被俘 %d、逃散 %d" % [total_captured_by_enemy, total_deserted]
			_log_event("%s：与 %s 交战阵亡 %d、负伤 %d%s。" % [
				"撤出战场" if player_retreated else "战败突围",
				bandit_name, total_killed, total_wounded, loss_extra
			], "warn")
	return {
		"gold_loot": gold_loot, "loot_value": loot_value_added, "prisoners_captured": captured_prisoners,
		"rescued_troops": rescued_troops, "renown_gain": renown_gain, "bounty_msg": bounty_msg,
		"regrouped": regrouped, "regroup_town_zh": regroup_town_zh,
	}


func resolve_auto_battle(
	bandit_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	## Fast "坐镇指挥" auto-resolve using the exact same BattleResult -> apply_battle_result pipeline.
	var setup: BattleSetup = prepare_encounter_battle(
		bandit_id,
		player_groups_raw,
		deployed_hero_ids_raw,
		commander_hero_id_raw,
		use_explicit_heroes
	)
	if setup == null:
		return {}

	var p_power: float = 0.0
	var e_power: float = 0.0
	for spec in setup.squads:
		var team: int = int(spec["team"])
		var is_h: bool = bool(spec.get("is_hero", false))
		var udef: Dictionary = spec.get("unit_def_override", {}) as Dictionary
		if udef.is_empty():
			udef = registry.get_unit(String(spec["unit_id"]))
		var cnt: int = int(spec["count"])
		var pw: float = 0.0
		if is_h:
			pw = CampaignHero.estimate_combat_strength(
				float(udef.get("hp", 100.0)), float(udef.get("attack_damage", 16.0)), float(udef.get("armor", 12.0)),
				int(udef.get("cleave_targets", 0)), bool(udef.get("mounted", false)), float(spec.get("start_hp_ratio", 1.0))
			)
		else:
			pw = DataRegistry.estimate_troop_strength(udef, cnt)
		if team == 0:
			p_power += pw
		else:
			e_power += pw

	var roll_p: float = p_power * rng.randf_range(0.88, 1.12) * clampf(0.85 + player.morale * 0.003, 0.75, 1.15)
	var roll_e: float = e_power * rng.randf_range(0.88, 1.12)
	var p_wins: bool = roll_p >= roll_e

	var res: BattleResult = BattleResult.new()
	res.finished = true
	res.winner_team = 0 if p_wins else 1
	res.elapsed_time = rng.randf_range(22.0, 58.0)
	res.team_factions = setup.team_factions.duplicate(true)

	var loss_ratio_p: float = clampf((roll_e / maxf(1.0, roll_p)) * 0.34, 0.04, 0.58) if p_wins else clampf(0.55 + (1.0 - roll_p / maxf(1.0, roll_e)) * 0.35, 0.55, 0.92)
	var loss_ratio_e: float = 1.0 if p_wins else clampf((roll_p / maxf(1.0, roll_e)) * 0.52, 0.12, 0.75)

	var sq_id: int = 1
	for spec in setup.squads:
		var team: int = int(spec["team"])
		var uid: String = String(spec["unit_id"])
		var is_h: bool = bool(spec.get("is_hero", false))
		var hid: String = String(spec.get("hero_id", ""))
		var udef: Dictionary = spec.get("unit_def_override", {}) as Dictionary
		if udef.is_empty():
			udef = registry.get_unit(uid)
		var cnt: int = int(spec["count"])
		var tier: int = int(udef.get("tier", 1))
		var lr: float = loss_ratio_p if team == 0 else loss_ratio_e
		var cas: int = 0
		var kills: int = 0
		var hp_rem: float = float(udef.get("hp", 100.0))
		var max_hp: float = maxf(1.0, hp_rem)
		if is_h:
			var start_r: float = float(spec.get("start_hp_ratio", 1.0))
			var ko_prob: float = clampf(lr * (0.45 if p_wins else 0.85) / maxf(0.35, start_r), 0.05, 0.85)
			if p_wins and team == 1:
				ko_prob = 1.0
			if rng.randf() < ko_prob:
				cas = 1
				hp_rem = 0.0
			else:
				cas = 0
				hp_rem = maxf(max_hp * 0.25, max_hp * start_r * rng.randf_range(0.52, 0.92))
			kills = rng.randi_range(1, maxi(2, int(round(float(tier) * 1.5)))) if ((team == 0) == p_wins) else rng.randi_range(0, 2)
		else:
			cas = clampi(int(round(float(cnt) * lr * rng.randf_range(0.75, 1.25))), 0, cnt)
			if p_wins and team == 1:
				cas = cnt
			kills = int(round(float(cnt) * (0.85 if (team == 0 and p_wins) else 0.35)))
		var surv: int = cnt - cas
		var xp: int = kills * (24 + tier * 5) + surv * 8 + (65 if ((team == 0) == p_wins) else 20)
		var sq_entry: Dictionary = {
			"squad_id": sq_id,
			"team": team,
			"unit_id": uid,
			"name_zh": String(udef.get("name_zh", uid)),
			"initial": cnt,
			"survivors": surv,
			"casualties": cas,
			"routed": (surv if ((team == 0 and not p_wins) or (team == 1 and p_wins)) else 0),
			"kills": kills,
			"xp": xp,
			"is_commander": bool(spec.get("is_commander", false)),
			"is_hero": is_h,
			"hero_id": hid,
		}
		if is_h:
			sq_entry["hp_remaining"] = hp_rem
			sq_entry["max_hp"] = max_hp
		res.squad_results.append(sq_entry)
		sq_id += 1

	return apply_battle_result(res, false)


# =========================================================================
# JSON Save / Load
# =========================================================================

func to_dict() -> Dictionary:
	var s_arr: Array = []
	for s in settlements:
		s_arr.append(s.to_dict())
	var b_arr: Array = []
	for b in bandits:
		b_arr.append(b.to_dict())
	return {
		"schema_version": 1,
		"world_seed": world_seed,
		"campaign_hours": campaign_hours,
		"last_daily_tick_day": last_daily_tick_day,
		"last_payroll_day": last_payroll_day,
		"time_speed": time_speed,
		"next_bandit_seq": _next_bandit_seq,
		"player": player.to_dict() if player != null else {},
		"settlements": s_arr,
		"bandits": b_arr,
		"active_bounty": active_bounty.duplicate(true),
		"event_log": event_log.duplicate(true),
	}


func load_from_dict(d: Dictionary, p_registry: DataRegistry = null) -> bool:
	if not load_static_data(p_registry):
		return false
	world_seed = int(d.get("world_seed", 420619))
	rng = RandomNumberGenerator.new()
	rng.seed = world_seed + int(d.get("campaign_hours", 8.0) * 10.0)

	campaign_hours = float(d.get("campaign_hours", 8.0))
	last_daily_tick_day = int(d.get("last_daily_tick_day", int(floor(campaign_hours / 24.0))))
	last_payroll_day = int(d.get("last_payroll_day", 0))
	time_speed = clampf(float(d.get("time_speed", 1.0)), 1.0, 2.5)
	time_paused = false
	waiting_in_camp = false
	resting_settlement_id = ""
	pending_encounter_bandit_id = ""
	pending_settlement_id = ""
	active_battle_context.clear()
	_next_bandit_seq = int(d.get("next_bandit_seq", 100))

	settlements.clear()
	settlement_by_id.clear()
	var pads: Array[Vector2] = []
	for s_var in (d.get("settlements", []) as Array):
		var s: CampaignSettlement = CampaignSettlement.from_dict(s_var as Dictionary)
		settlements.append(s)
		settlement_by_id[s.id] = s
		pads.append(s.pos)
	terrain.configure(campaign_data.get("map_bounds", {}) as Dictionary, pads)

	var p_dict: Dictionary = d.get("player", {}) as Dictionary
	if p_dict.is_empty():
		return false
	player = CampaignParty.from_dict(p_dict)
	player.is_moving = false
	# Backward-compatibility migration for pre-v0.9.5 saves without Hero roster
	if player.get_player_hero() == null:
		var ph_mig: CampaignHero = CampaignHero.create_player_hero("主角·团长", player.faction_id, hero_data)
		player.heroes.insert(0, ph_mig)
		if player.battle_heroes_pref.is_empty():
			player.battle_heroes_pref = [ph_mig.id]
		if player.battle_commander_hero_id.is_empty():
			player.battle_commander_hero_id = ph_mig.id
	var any_tavern_comp: bool = false
	for s_chk in settlements:
		if not s_chk.tavern_companions.is_empty():
			any_tavern_comp = true
			break
	if not any_tavern_comp and player.heroes.size() <= 1:
		_populate_tavern_companions()

	bandits.clear()
	for b_var in (d.get("bandits", []) as Array):
		bandits.append(CampaignParty.from_dict(b_var as Dictionary))

	var ab: Variant = d.get("active_bounty", {})
	active_bounty = (ab as Dictionary).duplicate(true) if ab is Dictionary else {}

	event_log.clear()
	for ev_var in (d.get("event_log", []) as Array):
		if ev_var is Dictionary:
			event_log.append((ev_var as Dictionary).duplicate(true))
	return true


func save_to_file(path: String = DEFAULT_SAVE_PATH) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("CampaignWorld: Failed to open save file for writing: %s" % path)
		return false
	f.store_string(JSON.stringify(to_dict(), "  "))
	f.close()
	_log_event("战役进度已保存。", "info")
	return true


func load_from_file(path: String = DEFAULT_SAVE_PATH, p_registry: DataRegistry = null) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return false
	return load_from_dict(parsed as Dictionary, p_registry)


static func has_save_file(path: String = DEFAULT_SAVE_PATH) -> bool:
	return FileAccess.file_exists(path)


# =========================================================================
# Internal Helpers
# =========================================================================

func _move_with_terrain_slide(pos: Vector2, dir: Vector2, step_dist: float) -> Vector2:
	var cand: Vector2 = pos + dir * step_dist
	if terrain.is_passable(cand.x, cand.y):
		return cand
	# Try gentle angular slides around coastal bays / steep peaks
	for deg in [25.0, -25.0, 52.0, -52.0, 82.0, -82.0]:
		var rot_dir: Vector2 = dir.rotated(deg_to_rad(deg))
		var alt: Vector2 = pos + rot_dir * (step_dist * 0.85)
		if terrain.is_passable(alt.x, alt.y):
			return alt
	return pos


func _pick_passable_point_near(center: Vector2, radius: float, min_dist_from_player: float = 0.0) -> Vector2:
	for _attempt in range(28):
		var ang: float = rng.randf_range(0.0, TAU)
		var r: float = sqrt(rng.randf()) * radius
		var cand: Vector2 = center + Vector2(cos(ang), sin(ang)) * r
		if not terrain.is_passable(cand.x, cand.y):
			continue
		if min_dist_from_player > 0.0 and player != null and cand.distance_to(player.pos) < min_dist_from_player:
			continue
		return cand
	return terrain.clamp_to_passable(center)


func _replenish_bandits(initial_fill: bool) -> void:
	var max_total: int = int(rules.get("max_bandits_on_map", 22))
	var spawned_this_tick: int = 0
	for tmpl_var in bandit_templates:
		var tmpl: Dictionary = tmpl_var as Dictionary
		var tid: String = String(tmpl.get("id", ""))
		var want: int = int(tmpl.get("target_count", 3))
		var cur: int = 0
		for b in bandits:
			if b.template_id == tid:
				cur += 1
		while cur < want and bandits.size() < max_total:
			var b: CampaignParty = _spawn_bandit_from_template(tmpl)
			if b != null:
				bandits.append(b)
				cur += 1
				spawned_this_tick += 1
				if not initial_fill and spawned_this_tick >= 2:
					return
			else:
				break


func _spawn_bandit_from_template(tmpl: Dictionary) -> CampaignParty:
	var center_arr: Array = tmpl.get("spawn_center", [0.0, 0.0]) as Array
	var center: Vector2 = Vector2(float(center_arr[0]), float(center_arr[1])) if center_arr.size() >= 2 else Vector2.ZERO
	var spawn_r: float = float(tmpl.get("spawn_radius", 26.0))
	var spawn_pos: Vector2 = _pick_passable_point_near(center, spawn_r, 17.0)

	var b: CampaignParty = CampaignParty.new()
	b.id = "bandit_%d" % _next_bandit_seq
	_next_bandit_seq += 1
	b.name_zh = String(tmpl.get("name_zh", "强盗"))
	b.kind = "bandit"
	b.template_id = String(tmpl.get("id", "looters"))
	b.faction_id = String(tmpl.get("region_faction", "aurelia"))
	b.color_hex = String(tmpl.get("color_hex", "#7D6B5D"))
	b.ai_tier = int(tmpl.get("ai_tier", 2))
	b.loot_mult = float(tmpl.get("loot_mult", 1.0))
	b.pos = spawn_pos
	b.home_pos = center
	b.patrol_radius = float(tmpl.get("patrol_radius", 22.0))
	b.target_pos = _pick_passable_point_near(center, b.patrol_radius)
	b.ai_rethink_timer = rng.randf_range(3.0, 10.0)

	var pool: Array = tmpl.get("troop_pool", []) as Array
	for entry_var in pool:
		var entry: Dictionary = entry_var as Dictionary
		var uid: String = String(entry.get("unit_id", ""))
		if not registry.has_unit(uid):
			continue
		var lo: int = int(entry.get("min", 4))
		var hi: int = int(entry.get("max", 8))
		b.add_troops(uid, rng.randi_range(lo, maxi(lo, hi)))

	if b.get_total_troops() <= 0:
		return null

	# Rare Bandit Boss Hero: only a tiny fraction of bandit bands (~14%, capped at <=2 on entire map) carry a Hero boss
	var max_bosses: int = int(hero_rules.get("max_bandit_bosses_on_map", 2))
	var boss_chance: float = float(hero_rules.get("bandit_boss_spawn_chance", 0.14))
	if not bandit_boss_templates.is_empty() and _count_bandit_bosses_on_map() < max_bosses and b.get_total_troops() >= 12:
		if rng.randf() < boss_chance:
			var boss_tmpl: Dictionary = _pick_bandit_boss_template(b.faction_id)
			if not boss_tmpl.is_empty():
				var boss_h: CampaignHero = CampaignHero.create_from_template(boss_tmpl, true, "boss_%s_%d" % [b.id, _next_bandit_seq])
				b.heroes.append(boss_h)
				b.name_zh = "【匪首】%s" % b.name_zh
				b.loot_mult *= 1.35
	return b


func _count_bandit_bosses_on_map() -> int:
	var n: int = 0
	for b in bandits:
		if not b.get_living_heroes().is_empty():
			n += 1
	return n


func _pick_bandit_boss_template(region_faction: String) -> Dictionary:
	var matches: Array[Dictionary] = []
	for tmpl_var in bandit_boss_templates:
		var tmpl: Dictionary = tmpl_var as Dictionary
		var regs: Array = tmpl.get("region_factions", []) as Array
		if regs.has(region_faction):
			matches.append(tmpl)
	if not matches.is_empty():
		return matches[rng.randi_range(0, matches.size() - 1)]
	if not bandit_boss_templates.is_empty():
		return bandit_boss_templates[rng.randi_range(0, bandit_boss_templates.size() - 1)] as Dictionary
	return {}


func _populate_tavern_companions() -> void:
	var towns: Array[CampaignSettlement] = []
	for s in settlements:
		if s.kind == "town":
			s.tavern_companions.clear()
			towns.append(s)
	if towns.is_empty():
		return
	var town_idx: int = 0
	for tmpl_var in companion_templates:
		var tmpl: Dictionary = tmpl_var as Dictionary
		var h: CampaignHero = CampaignHero.create_from_template(tmpl, false)
		var target_town: CampaignSettlement = _find_faction_town(h.faction_id)
		if target_town == null:
			target_town = towns[town_idx % towns.size()]
		target_town.tavern_companions.append(h)
		town_idx += 1


func _remove_bandit_by_id(bandit_id: String) -> void:
	for i in range(bandits.size() - 1, -1, -1):
		if bandits[i].id == bandit_id:
			bandits.remove_at(i)
			return


func _find_faction_town(fid: String) -> CampaignSettlement:
	for s in settlements:
		if s.kind == "town" and s.faction_id == fid:
			return s
	return settlements[0] if not settlements.is_empty() else null


func _find_nearest_town(from_pos: Vector2) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = INF
	for s in settlements:
		if s.kind != "town":
			continue
		var d: float = s.pos.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = s
	return best


func _find_food_spec(food_id: String) -> Dictionary:
	for item_var in food_catalog:
		var item: Dictionary = item_var as Dictionary
		if String(item.get("id", "")) == food_id:
			return item
	return {}


func _generate_town_bounty(town: CampaignSettlement) -> Dictionary:
	var fdef: Dictionary = registry.get_faction(town.faction_id)
	var fname: String = String(fdef.get("name_zh", town.faction_id))
	var req_n: int = rng.randi_range(2, 3)
	var reward_g: int = 240 + req_n * 110
	var reward_r: int = 8 + req_n * 4
	return {
		"issuer_settlement_id": town.id,
		"issuer_name_zh": town.name_zh,
		"target_faction": town.faction_id,
		"target_label_zh": "%s境内盗匪" % fname,
		"required": req_n,
		"progress": 0,
		"reward_gold": reward_g,
		"reward_renown": reward_r,
	}


func _check_bounty_progress(bandit_region_faction: String, _bandit_template_id: String) -> String:
	if active_bounty.is_empty():
		return ""
	var tgt_fac: String = String(active_bounty.get("target_faction", ""))
	if tgt_fac.is_empty() or tgt_fac == bandit_region_faction:
		var prog: int = int(active_bounty.get("progress", 0)) + 1
		var req: int = int(active_bounty.get("required", 2))
		active_bounty["progress"] = mini(prog, req)
		if int(active_bounty["progress"]) >= req:
			return "悬赏目标已达成（%d/%d）！可返回 %s 领取 %d 第纳尔赏金！" % [
				req, req, String(active_bounty["issuer_name_zh"]), int(active_bounty["reward_gold"])
			]
		return "悬赏进度更新：%d / %d" % [int(active_bounty["progress"]), req]
	return ""


func _log_event(text: String, tone: String = "info") -> void:
	event_log.append({
		"day": get_current_day(),
		"hour": int(floor(get_current_hour_of_day())),
		"text": text,
		"tone": tone,
	})
	while event_log.size() > MAX_EVENT_LOG:
		event_log.remove_at(0)
