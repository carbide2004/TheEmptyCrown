class_name CampaignWorld
extends RefCounted
## Pure headless-safe Mount & Blade-inspired overworld campaign simulation for Calardia (v0.10.0).
## Zero dependencies on Godot visual/UI/Audio nodes.
## Manages 6-kingdom continental map, Warband time flow, 36 settlements with dynamic supply/demand
## 3-category markets (Food / Trade Goods incl. alcohol / Mounts), Bannerlord 6x12 Attribute/Skill/Focus/Perk
## & Party Role progression, roaming bandit AI, direct victory gold, pre-battle grouping bridge, and JSON save/load.

const CAMPAIGN_DATA_PATH: String = "res://data/campaign_world.json"
const HERO_DATA_PATH: String = "res://data/heroes.json"
const DEFAULT_SAVE_PATH: String = CampaignSaveStore.DEFAULT_SAVE_PATH
const TUTORIAL_SAVE_PATH: String = CampaignSaveStore.TUTORIAL_SAVE_PATH
const LEGACY_SAVE_PATH: String = CampaignSaveStore.LEGACY_SAVE_PATH
const CURRENT_SAVE_SCHEMA_VERSION: int = CampaignSaveStore.CURRENT_SAVE_SCHEMA_VERSION
const HOURS_PER_REAL_SECOND: float = 1.65
const MAX_EVENT_LOG: int = 40

var registry: DataRegistry
var terrain: CampaignTerrain = CampaignTerrain.new()
var item_catalog: ItemCatalog = ItemCatalog.new()
var campaign_data: Dictionary = {}
var rules: Dictionary = {}
var hero_data: Dictionary = {}
var hero_rules: Dictionary = {}
var skill_data: Dictionary = {}
var skill_rules: Dictionary = {}
var companion_templates: Array = []
var bandit_boss_templates: Array = []
var lord_templates: Array = []
var neutral_dignitaries: Array = []
var bandit_templates: Array = []
var caravan_templates: Array = []

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var world_seed: int = 420619
var is_tutorial_campaign: bool = false
var battle_size_limit: int = 600
var _battle_size_overridden: bool = false

# World clock (Warband style: starts Day 1, 08:00)
var campaign_hours: float = 8.0
var last_daily_tick_day: int = 0
var last_payroll_day: int = 0
var time_paused: bool = false
var time_speed: float = 1.0 # 1.0 or 2.5
var waiting_in_camp: bool = false
var resting_settlement_id: String = ""
var _rest_hours_accum: float = 0.0
var _scout_travel_accum: float = 0.0

# Entities
var player: CampaignParty = null
var settlements: Array[CampaignSettlement] = []
var settlement_by_id: Dictionary = {} # id -> CampaignSettlement
var bandits: Array[CampaignParty] = []
var bandit_by_id: Dictionary = {} # id -> CampaignParty
var lords: Array[CampaignParty] = []
var lord_by_id: Dictionary = {} # id -> CampaignParty
var caravans: Array[CampaignParty] = []
var caravan_by_id: Dictionary = {} # id -> CampaignParty
var overworld_battles: Array[OverworldBattle] = []
var faction_relations: Dictionary = {} # faction_id -> int
var _next_bandit_seq: int = 1
var _next_obattle_seq: int = 1

# Mercenary Bounty Contract (one active contract at a time)
var active_bounty: Dictionary = {}

# Pending UI triggers (consumed by CampaignView)
var pending_encounter_bandit_id: String = ""
var retreat_failed_bandit_id: String = "" # transient: the enemy already caught us in this encounter
var pending_join_battle_id: String = ""
var pending_settlement_id: String = ""
var active_battle_context: Dictionary = {}
var last_debrief: Dictionary = {}

# Campaign event ticker
var event_log: Array[Dictionary] = []
var intel: CampaignIntel = CampaignIntel.new()
var chronicle: CampaignChronicle = CampaignChronicle.new()
var encyclopedia_rules: Dictionary = {}
var encyclopedia_bookmarks: Array[String] = []
var _encyclopedia: CampaignEncyclopedia

# Kingdom wars, diplomacy, player standing (free -> mercenary -> vassal) & quests
var diplomacy: CampaignDiplomacy = CampaignDiplomacy.new()
var quests: CampaignQuests = CampaignQuests.new()
var garrison: CampaignGarrison = CampaignGarrison.new()
var sieges: CampaignSieges = CampaignSieges.new()
var conquest: CampaignConquest = CampaignConquest.new()
var war_ai: CampaignWarAI = CampaignWarAI.new()
var village_raids: CampaignVillageRaids = CampaignVillageRaids.new()
var armies: CampaignArmies = CampaignArmies.new()
var lord_relations: CampaignLordRelations = CampaignLordRelations.new()
var fief_economy: CampaignFiefEconomy = CampaignFiefEconomy.new()
var crown: CampaignCrown = CampaignCrown.new()
var welcome_shown: bool = false # the one-time map welcome tip has been shown for this campaign
var intercept_target_id: String = "" # lord / caravan the player ordered to attack (bandits are always attackable)
var _aggression_applied_for: String = "" # transient: party id whose attack penalty was already applied this encounter
var _battle_notes: Array[String] = [] # transient: kingdom/quest notes for the current debrief
var join_side_override: String = "" # transient: "a" / "b" chosen in the join modal for neutral-vs-neutral battles

# Save / Load diagnostics (populated by CampaignSaveStore)
var last_save_error: String = ""
var last_load_source: String = ""
var last_load_recovered_from_backup: bool = false


func load_static_data(p_registry: DataRegistry = null) -> bool:
	if p_registry != null and p_registry.is_loaded():
		registry = p_registry.static_source()
	else:
		registry = DataRegistry.new()
		if not registry.load_all():
			push_error("CampaignWorld: Failed to load DataRegistry.")
			return false

	if not item_catalog.is_loaded():
		if not item_catalog.load_from_file():
			push_error("CampaignWorld: Failed to load ItemCatalog.")
			return false

	skill_data = SkillSystem.load_skill_data()
	if skill_data.is_empty():
		push_error("CampaignWorld: Failed to load SkillSystem data.")
		return false
	skill_rules = skill_data.get("rules", {}) as Dictionary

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
	encyclopedia_rules = DataRegistry._load_json_dict("res://data/encyclopedia.json").get("rules", {}) as Dictionary
	rules = campaign_data.get("rules", {}) as Dictionary
	if not _battle_size_overridden:
		battle_size_limit = clampi(int(rules.get("default_battle_size", 600)), 200, 1200)
	bandit_templates = campaign_data.get("bandit_templates", []) as Array
	caravan_templates = campaign_data.get("caravan_templates", []) as Array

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
				lord_templates = hero_data.get("kingdom_lords", []) as Array
				neutral_dignitaries = hero_data.get("neutral_dignitaries", []) as Array
	if not diplomacy.load_data():
		return false
	if not quests.load_data():
		return false
	return lord_relations.load_data(lord_templates) and fief_economy.load_data() and crown.load_data()


func get_settlement_dignitaries(settlement_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d_var in neutral_dignitaries:
		if d_var is Dictionary and String((d_var as Dictionary).get("settlement_id", "")) == settlement_id:
			out.append(d_var as Dictionary)
	return out


func get_companion_name_by_id(comp_id: String) -> String:
	if comp_id.is_empty():
		return ""
	for tmpl_var in companion_templates:
		if tmpl_var is Dictionary and String((tmpl_var as Dictionary).get("id", "")) == comp_id:
			return String((tmpl_var as Dictionary).get("name_zh", comp_id))
	return comp_id


func get_player_modifiers() -> Dictionary:
	var mods: Dictionary = SkillSystem.compute_party_modifiers(player, skill_data)
	if diplomacy.has_fief_rights():
		mods["party_limit_bonus"] = int(mods.get("party_limit_bonus", 0)) + int(diplomacy.rank_cfg("vassal").get("party_limit_bonus", 12))
	return mods


func start_new_campaign(
	start_faction_id: String = "aurelia",
	company_name_zh: String = "穹下自由佣兵团",
	p_seed: int = 420619,
	p_registry: DataRegistry = null,
	player_color_hex: String = ""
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
	_scout_travel_accum = 0.0
	pending_encounter_bandit_id = ""
	retreat_failed_bandit_id = ""
	pending_join_battle_id = ""
	pending_settlement_id = ""
	active_battle_context.clear()
	last_debrief.clear()
	active_bounty.clear()
	event_log.clear()
	reset_encyclopedia_state()
	overworld_battles.clear()
	crown.reset()
	diplomacy.kingdoms.erase(CampaignCrown.REALM_ID)
	diplomacy.reset_for_new_campaign()
	diplomacy.enabled = true
	quests.reset()
	lord_relations.reset()
	sieges.reset()
	war_ai.reset()
	village_raids.reset()
	armies.reset()
	intercept_target_id = ""
	_aggression_applied_for = ""
	join_side_override = ""
	welcome_shown = false
	faction_relations.clear()
	for fid_var in registry.get_all_faction_ids():
		faction_relations[String(fid_var)] = 0
	_next_bandit_seq = 1
	_next_obattle_seq = 1

	# Build settlements & terrain pads
	settlements.clear()
	settlement_by_id.clear()
	var pad_positions: Array[Vector2] = []
	var s_specs: Array = campaign_data.get("settlements", []) as Array
	for spec_var in s_specs:
		var spec: Dictionary = spec_var as Dictionary
		var s: CampaignSettlement = CampaignSettlement.create_from_spec(spec, registry, rules, item_catalog, rng)
		settlements.append(s)
		settlement_by_id[s.id] = s
		pad_positions.append(s.pos)
	garrison.init_garrisons(self)

	terrain.configure(campaign_data.get("map_bounds", {}) as Dictionary, pad_positions)
	for s: CampaignSettlement in settlements:
		s.resolve_battle_template(terrain)

	# Generate initial mercenary bounty at each town & populate unique tavern NPC companions
	for s in settlements:
		if s.kind == "town":
			s.offered_bounty = _generate_town_bounty(s)
	_populate_tavern_companions()

	# Create player party near chosen kingdom's capital town
	var major_fids: Array[String] = registry.get_all_faction_ids()
	var valid_fid: String = start_faction_id if major_fids.has(start_faction_id) else "aurelia"
	var start_town: CampaignSettlement = _find_faction_town(valid_fid)
	var start_pos: Vector2 = start_town.pos + Vector2(0.0, 5.5) if start_town != null else Vector2(-30.0, 7.5)
	start_pos = terrain.clamp_to_passable(start_pos)

	var fdef: Dictionary = registry.get_faction(valid_fid)
	player = CampaignParty.new()
	player.id = "player"
	player.name_zh = company_name_zh if not company_name_zh.strip_edges().is_empty() else "穹下自由佣兵团"
	player.kind = "player"
	player.faction_id = valid_fid
	var norm_color: String = BattleSetup.normalize_color_hex(player_color_hex)
	player.color_hex = norm_color if not norm_color.is_empty() else String(fdef.get("secondary_color", "#D4A338"))
	player.pos = start_pos
	player.target_pos = start_pos
	player.home_pos = start_pos
	player.gold = int(rules.get("starting_gold", 650))
	player.renown = int(rules.get("starting_renown", 10))
	player.morale = 74.0

	# Create Lv.1 mounted protagonist Hero
	var p_hero: CampaignHero = CampaignHero.create_player_hero("主角·团长", valid_fid, hero_data)
	player.heroes.append(p_hero)
	player.battle_heroes_pref = [p_hero.id]
	player.battle_commander_hero_id = p_hero.id

	var retinues: Dictionary = campaign_data.get("starting_retinues", {}) as Dictionary
	var start_list: Array = retinues.get(valid_fid, retinues.get("aurelia", [])) as Array
	for item_var in start_list:
		var item: Dictionary = item_var as Dictionary
		player.add_troops(String(item.get("unit_id", "")), int(item.get("count", 5)))

	# Starter varied non-alcoholic food rations (~13 days across 3 food varieties) + 1 pack mule
	player.add_item("grain", 2)
	player.add_item("bread", 1)
	player.add_item("dried_meat", 1)
	player.add_item("pack_mule", 1)
	player.battle_groups_pref = player.build_default_battle_groups(registry, get_max_battle_squads())

	# Populate roaming bandit parties, six-kingdom Lord armies, and cross-town Caravans
	bandits.clear()
	bandit_by_id.clear()
	_replenish_bandits(true)
	_spawn_kingdom_lords()
	_spawn_kingdom_caravans()
	rebuild_party_indexes()
	conquest.initialize_owners(self)
	diplomacy.compute_borders(settlements)
	quests.refresh_offers(self, get_current_day(), true)

	var town_label: String = start_town.name_zh if start_town != null else "穹下大陆"
	_log_event("佣兵团「%s」在 %s 扬旗启程！六国领主巡狩四方，跨城商队络绎不绝，随时可追匪护商、介入助战。" % [player.name_zh, town_label], "gold")
	return true


func start_tutorial_campaign(p_registry: DataRegistry = null) -> bool:
	if not start_new_campaign("aurelia", "晨曦新兵佣兵团", 202601, p_registry):
		return false
	is_tutorial_campaign = true
	diplomacy.enabled = false
	_spawn_tutorial_bandit_near_player()
	_log_event("新手演练启动！跟随右上角指引熟悉沙盘行军、进城补给与 3D 战场指挥。", "gold")
	return true


func promote_tutorial_to_formal() -> Dictionary:
	var prev: Dictionary = {
		"is_tutorial_campaign": is_tutorial_campaign,
		"diplomacy_enabled": diplomacy.enabled if diplomacy != null else true,
	}
	is_tutorial_campaign = false
	if diplomacy != null:
		diplomacy.enabled = true
	return prev


func rollback_tutorial_promotion(prev_state: Dictionary) -> void:
	is_tutorial_campaign = bool(prev_state.get("is_tutorial_campaign", false))
	if diplomacy != null:
		diplomacy.enabled = bool(prev_state.get("diplomacy_enabled", true))


func _spawn_tutorial_bandit_near_player(existing_party: CampaignParty = null) -> CampaignParty:
	if player == null:
		return null
	for b_existing in bandits:
		if b_existing.id == "tutorial_bandits":
			return b_existing

	var spawn_pos: Vector2 = terrain.clamp_to_passable(player.pos + Vector2(12.0, 6.0))
	var found_spot: bool = false
	for rad in [13.5, 10.5, 17.0, 8.5]:
		for a_idx in range(12):
			var ang: float = TAU * float(a_idx) / 12.0
			var cand: Vector2 = player.pos + Vector2(cos(ang), sin(ang)) * rad
			if terrain.is_passable(cand.x, cand.y) and terrain.is_segment_clear(player.pos, cand) and not terrain.find_path(player.pos, cand).is_empty():
				spawn_pos = cand
				found_spot = true
				break
		if found_spot:
			break
	if not found_spot:
		var best_path_len: float = INF
		for rad in [13.5, 10.5, 17.0, 8.5, 22.0]:
			for a_idx in range(12):
				var ang: float = TAU * float(a_idx) / 12.0
				var cand: Vector2 = player.pos + Vector2(cos(ang), sin(ang)) * rad
				if terrain.is_in_sea(cand.x, cand.y):
					continue
				var clamped: Vector2 = terrain.clamp_to_passable(cand)
				if not terrain.is_passable(clamped.x, clamped.y) or clamped.distance_to(player.pos) < 6.0:
					continue
				var path: Array[Vector2] = terrain.find_path(player.pos, clamped)
				if path.is_empty():
					continue
				var plen: float = 0.0
				var prev: Vector2 = player.pos
				for wp in path:
					plen += prev.distance_to(wp)
					prev = wp
				if plen < best_path_len:
					best_path_len = plen
					spawn_pos = clamped
					found_spot = true

	var tb: CampaignParty
	if existing_party != null and existing_party.get_ready_troops() > 0:
		tb = existing_party
		tb.id = "tutorial_bandits"
		tb.kind = "bandit"
	else:
		tb = CampaignParty.new()
		tb.id = "tutorial_bandits"
		tb.name_zh = "河畔流寇（新手演练）"
		tb.kind = "bandit"
		tb.template_id = "looters"
		tb.faction_id = "aurelia"
		tb.color_hex = "#8C7456"
		tb.ai_tier = 1
		tb.loot_mult = 1.25
		if registry.has_unit("aurelia_levy"):
			tb.add_troops("aurelia_levy", 7)
		if registry.has_unit("greystone_tribesman"):
			tb.add_troops("greystone_tribesman", 3)

	tb.pos = spawn_pos
	tb.home_pos = spawn_pos
	tb.patrol_radius = 6.0
	tb.target_pos = spawn_pos
	tb.target_party_id = ""
	tb.target_settlement_id = ""
	tb.target_battle_id = ""
	tb.active_battle_id = ""
	tb.ai_state = "patrol"
	tb.is_moving = false
	tb.nav_path.clear()
	tb.ai_rethink_timer = 5.0
	tb.respawn_timer_hours = 0.0
	tb.rest_timer_hours = 0.0
	tb.encounter_cooldown = 0.0
	if tb.get_total_troops() > 0:
		bandits.insert(0, tb)
		bandit_by_id[tb.id] = tb
		return tb
	return null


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
	var base_max: int = int(rules.get("max_battle_squads", 6))
	var mods: Dictionary = get_player_modifiers()
	return clampi(base_max + int(mods.get("max_battle_squads_bonus", 0)), 1, 8)


func set_battle_size_limit(limit: int) -> void:
	battle_size_limit = clampi(limit, 200, 1200)
	_battle_size_overridden = true


func get_battle_size_limit() -> int:
	if battle_size_limit > 0:
		return clampi(battle_size_limit, 200, 1200)
	return clampi(int(rules.get("default_battle_size", 600)), 200, 1200)


func _apply_battle_size_and_reinforcements(setup: BattleSetup, is_siege: bool = false, size_limit_override: int = -1) -> void:
	if setup == null or setup.squads.is_empty():
		return
	var limit: int = clampi(size_limit_override, 200, 1200) if size_limit_override > 0 else get_battle_size_limit()
	var tac_shift: float = 0.0
	if player != null and not is_siege:
		var mods: Dictionary = get_player_modifiers()
		var skills_d: Dictionary = mods.get("skills", {}) as Dictionary
		var tac_lv: int = int(skills_d.get("tactics", 0))
		tac_shift = clampf(float(tac_lv) * 0.0008, 0.0, 0.08)
	setup.battle_size_limit = limit
	BattleSetup.apply_battle_size_waves(setup, limit, tac_shift, 140)


func get_nearby_battle_participants(target_party: CampaignParty) -> Dictionary:
	if target_party == null:
		return {"ok": false, "reason_zh": "找不到目标部队。"}
	return lord_relations._nearby_check(self, target_party.id)


func get_settlement_display_name(settlement_id: String) -> String:
	return CampaignQuests._settlement_name(self, settlement_id)


func dismiss_player_troops(unit_id: String, count: int) -> int:
	if player == null or unit_id.is_empty() or count <= 0:
		return 0
	var max_removable: int = maxi(0, player.get_total_troops() - 1)
	var req: int = mini(count, max_removable)
	if req <= 0:
		return 0
	var removed: int = player.remove_troops(unit_id, req, false)
	if removed <= 0:
		return 0
	if not player.battle_groups_pref.is_empty() and registry != null:
		player.battle_groups_pref = player.validate_battle_groups(player.battle_groups_pref, registry, get_max_battle_squads())
	if sieges != null:
		sieges.validate_player_camp(self)
	var u_name: String = String(registry.get_unit(unit_id).get("name_zh", unit_id)) if registry != null else unit_id
	_log_event("已遣散 %s ×%d。" % [u_name, removed], "info")
	return removed


func get_max_deployed_heroes() -> int:
	return clampi(int(hero_rules.get("max_deployed_heroes", 3)), 1, 3)


func get_player_vision_radius(mods_override: Dictionary = {}) -> float:
	var base_v: float = float(rules.get("player_vision_radius", 38.0))
	var mods: Dictionary = mods_override if not mods_override.is_empty() else get_player_modifiers()
	return base_v + float(mods.get("vision_bonus", 0.0))


func is_bandit_spotted(b: CampaignParty, vision_radius_override: float = -1.0) -> bool:
	return is_party_spotted(b, vision_radius_override)


func is_party_spotted(p: CampaignParty, vision_radius_override: float = -1.0) -> bool:
	if p == null or p.respawn_timer_hours > 0.001:
		return false
	if p.id == "tutorial_bandits" or player == null:
		return true
	var vision_r: float = vision_radius_override if vision_radius_override >= 0.0 else get_player_vision_radius()
	return player.pos.distance_to(p.pos) <= vision_r


func is_battle_spotted(ob: OverworldBattle, vision_radius_override: float = -1.0) -> bool:
	if ob == null or player == null:
		return false
	if player.target_battle_id == ob.id:
		return true
	var spot_mult: float = float(rules.get("ai_battle_spot_mult", 1.35))
	var vision_r: float = vision_radius_override if vision_radius_override >= 0.0 else get_player_vision_radius()
	return player.pos.distance_to(ob.pos) <= vision_r * spot_mult


func get_faction_relation(faction_id: String) -> int:
	return int(faction_relations.get(faction_id, 0))


func change_faction_relation(faction_id: String, delta: int) -> int:
	if faction_id.is_empty():
		return 0
	var next_v: int = clampi(get_faction_relation(faction_id) + delta, -100, 100)
	faction_relations[faction_id] = next_v
	return next_v


func get_player_morale_cap(mods: Dictionary = {}) -> float:
	var m: Dictionary = mods if not mods.is_empty() else get_player_modifiers()
	return clampf(96.0 + float(m.get("morale_cap_bonus", 0.0)), 96.0, 115.0)


func _morale_after_penalty(amount: float, floor_value: float) -> float:
	## Applies a morale penalty that stops at floor_value, without ever RAISING morale that is already below it.
	return maxf(player.morale - amount, minf(player.morale, floor_value))


func get_current_day() -> int:
	return int(floor(campaign_hours / 24.0)) + 1


func get_current_hour_of_day() -> float:
	return fmod(campaign_hours, 24.0)


func get_days_until_payroll() -> int:
	var interval: int = maxi(1, int(rules.get("payroll_interval_days", 7)))
	var elapsed_days: int = int(floor(campaign_hours / 24.0))
	var next_pay_day: int = last_payroll_day + interval
	return maxi(1, next_pay_day - elapsed_days)


func is_time_flowing() -> bool:
	if player == null or time_paused:
		return false
	if not pending_encounter_bandit_id.is_empty() or not pending_join_battle_id.is_empty() or not pending_settlement_id.is_empty() or not lord_relations.pending_lord_id.is_empty():
		return false
	return player.is_moving or waiting_in_camp or not resting_settlement_id.is_empty() \
		or String(sieges.get_player_siege(self).get("state", "")) == "camp"


func get_time_status_zh() -> String:
	if not pending_join_battle_id.is_empty():
		return "战场介入"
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
	if player != null:
		match String(sieges.get_player_siege(self).get("state", "")):
			"camp": return "围城备战中"
			"assault_ready": return "云梯就绪"
	return "原地静止（时间暂停）"


func order_move_to(world_xz: Vector2) -> void:
	if player == null:
		return
	time_paused = false
	waiting_in_camp = false
	resting_settlement_id = ""
	pending_settlement_id = ""
	intercept_target_id = ""
	lord_relations.approach_id = ""
	var clamped: Vector2 = terrain.clamp_to_passable(world_xz)
	player.target_pos = clamped
	player.target_party_id = ""
	player.target_settlement_id = ""
	player.target_battle_id = ""
	player.nav_path = terrain.find_path(player.pos, clamped)
	player.nav_repath_timer = 4.0
	player.is_moving = (not player.nav_path.is_empty()) and player.pos.distance_to(clamped) > 0.6


func order_interact_settlement(settlement_id: String) -> void:
	if player == null or not settlement_by_id.has(settlement_id):
		return
	var s: CampaignSettlement = settlement_by_id[settlement_id] as CampaignSettlement
	time_paused = false
	waiting_in_camp = false
	resting_settlement_id = ""
	intercept_target_id = ""
	lord_relations.approach_id = ""
	var interact_r: float = float(rules.get("settlement_interact_radius", 4.2))
	if _is_directly_reachable(player.pos, s.pos, interact_r):
		stop_player()
		pending_settlement_id = s.id
		return
	player.target_pos = s.pos
	player.target_settlement_id = s.id
	player.target_party_id = ""
	player.target_battle_id = ""
	player.nav_path = terrain.find_path(player.pos, s.pos)
	player.nav_repath_timer = 4.0
	player.is_moving = true


func order_intercept_bandit(bandit_id: String) -> void:
	order_intercept_party(bandit_id, true)


func get_intercept_check(party_id: String) -> Dictionary:
	## Can the player attack this map party? {"ok", "hostile", "needs_force", "penalty", "reason"}.
	## Bandits / hostile kingdoms: always. Neutral lords & caravans: only with an explicit forced attack
	## (relation penalty; the faction may turn hostile). Own liege / own side: never.
	var p: CampaignParty = get_ai_party(party_id)
	if p == null or not p.is_active_on_map():
		return {"ok": false, "reason": "目标已不在地图上"}
	if p.is_player_caravan():
		return {"ok": false, "reason": "不能攻击自己的商队"}
	if p.kind == "bandit" or p.kind == "militia":
		return {"ok": true, "hostile": true}
	if is_tutorial_campaign:
		return {"ok": false, "reason": "演练模式中不能攻击王国部队"}
	if is_party_hostile_to_player(p):
		if _is_war_hostility_only(p.faction_id) and not diplomacy.has_fief_rights():
			return {"ok": false, "reason": "雇佣兵只随军助战：宣誓成为封臣后才能主动截击敌国领主与商队"}
		return {"ok": true, "hostile": true}
	if not diplomacy.player_liege.is_empty() and p.faction_id == diplomacy.player_liege:
		return {"ok": false, "reason": "不能攻击自己效忠的王国"}
	var ph: Dictionary = diplomacy.cfg("player_hostility")
	var pen: int = int(ph.get("attack_neutral_relation_penalty", 25))
	var hostile_rel: int = int(ph.get("hostile_relation", -30))
	var fname: String = String(registry.get_faction(p.faction_id).get("name_zh", p.faction_id))
	var reason_txt: String = "%s与你并无战事：强行攻击将使该国立刻视你为敌（关系 -%d，至少降至 %d）" % [fname, pen, hostile_rel]
	if diplomacy.player_status == "king" and diplomacy.is_kingdom(p.faction_id):
		reason_txt = "%s与你的王国并无战事：强行攻击将立即触发全面战争（关系降至敌对）" % fname
	return {
		"ok": true, "hostile": false, "needs_force": true, "penalty": pen,
		"reason": reason_txt,
	}


func order_intercept_party(party_id: String, force: bool = false) -> Dictionary:
	## Right-click attack order on a bandit / hostile lord / caravan (Ctrl+right-click = force on neutrals).
	if player == null:
		return {"ok": false}
	var chk: Dictionary = get_intercept_check(party_id)
	if not bool(chk.get("ok", false)):
		return chk
	if bool(chk.get("needs_force", false)) and not force:
		return chk
	var b: CampaignParty = get_ai_party(party_id)
	if b.is_in_overworld_battle():
		order_join_overworld_battle(b.active_battle_id)
		return {"ok": true, "joined_battle": true}
	intercept_target_id = b.id if b.kind != "bandit" else ""
	lord_relations.approach_id = ""
	time_paused = false
	waiting_in_camp = false
	resting_settlement_id = ""
	pending_settlement_id = ""
	var enc_r: float = float(rules.get("encounter_radius", 3.4))
	if _is_directly_reachable(player.pos, b.pos, enc_r):
		stop_player()
		pending_encounter_bandit_id = b.id
		return {"ok": true, "engaged": true}
	player.target_party_id = b.id
	player.target_settlement_id = ""
	player.target_battle_id = ""
	player.target_pos = b.pos
	if terrain.is_segment_clear(player.pos, b.pos):
		player.nav_path = [b.pos]
	else:
		player.nav_path = terrain.find_path(player.pos, b.pos)
	player.nav_repath_timer = 0.35
	player.is_moving = true
	return {"ok": true}


func order_follow_party(party_id: String) -> void:
	## Follows a friendly Lord or Caravan on the overworld map (Mount & Blade style escort/tracking).
	if player == null:
		return
	var tgt: CampaignParty = get_ai_party(party_id)
	if tgt == null or not tgt.is_active_on_map():
		return
	if tgt.kind == "bandit" or tgt.kind == "militia":
		order_intercept_party(party_id)
		return
	if tgt.is_in_overworld_battle():
		order_join_overworld_battle(tgt.active_battle_id)
		return
	_follow_nearby_party(tgt)


func order_talk_to_lord(lord_id: String) -> Dictionary:
	var check: Dictionary = lord_relations.approach_check(self, lord_id)
	if not bool(check["ok"]):
		return check
	var lord: CampaignParty = get_lord(lord_id)
	_follow_nearby_party(lord)
	lord_relations.approach_id = lord.id
	return {"ok": true, "arrived": lord_relations.try_arrival(self, lord)}


func _follow_nearby_party(tgt: CampaignParty) -> void:
	time_paused = false
	waiting_in_camp = false
	resting_settlement_id = ""
	pending_settlement_id = ""
	intercept_target_id = ""
	lord_relations.approach_id = ""
	player.target_party_id = tgt.id
	player.target_settlement_id = ""
	player.target_battle_id = ""
	player.target_pos = tgt.pos
	if terrain.is_segment_clear(player.pos, tgt.pos):
		player.nav_path = [tgt.pos]
	else:
		player.nav_path = terrain.find_path(player.pos, tgt.pos)
	player.nav_repath_timer = 0.45
	player.is_moving = true


func order_join_overworld_battle(battle_id: String) -> void:
	if player == null:
		return
	var ob: OverworldBattle = get_overworld_battle(battle_id)
	if ob == null:
		return
	time_paused = false
	waiting_in_camp = false
	resting_settlement_id = ""
	pending_settlement_id = ""
	intercept_target_id = ""
	lord_relations.approach_id = ""
	var join_r: float = float(rules.get("ai_battle_join_radius", 4.4))
	if _is_directly_reachable(player.pos, ob.pos, join_r):
		stop_player()
		pending_join_battle_id = ob.id
		return
	player.target_battle_id = ob.id
	player.target_party_id = ""
	player.target_settlement_id = ""
	player.target_pos = ob.pos
	player.nav_path = terrain.find_path(player.pos, ob.pos)
	player.nav_repath_timer = 2.0
	player.is_moving = true


func decline_join_overworld_battle(battle_id: String) -> Dictionary:
	pending_join_battle_id = ""
	join_side_override = ""
	stop_player()
	if player == null:
		return {"ok": true}
	player.encounter_cooldown = 2.6
	var ob: OverworldBattle = get_overworld_battle(battle_id)
	if ob != null:
		var sep: Vector2 = (player.pos - ob.pos).normalized() if player.pos.distance_to(ob.pos) > 0.05 else Vector2(0.0, 1.0)
		player.pos = _step_safely_from(player.pos, sep, 2.8)
		player.target_pos = player.pos
	_log_event("战团选择旁观，暂不介入前方交战。", "info")
	return {"ok": true}


func stop_player() -> void:
	if player == null:
		return
	player.is_moving = false
	player.target_pos = player.pos
	player.target_party_id = ""
	player.target_settlement_id = ""
	player.target_battle_id = ""
	player.nav_path.clear()
	lord_relations.approach_id = ""


func set_waiting_in_camp(enabled: bool) -> void:
	waiting_in_camp = enabled
	if enabled:
		stop_player()
		resting_settlement_id = ""


func get_effective_town_rest_cost() -> int:
	var base_cost: float = float(rules.get("town_rest_cost_per_day", 25))
	var mods: Dictionary = get_player_modifiers()
	return maxi(8, int(round(base_cost * float(mods.get("town_rest_cost_mult", 1.0)))))


func start_resting_in_town(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇旅店休整"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇拒绝接待你的战团"}
	if player.get_wounded_troops() <= 0 and not player.has_any_wounded_hero() and player.morale >= 88.0:
		return {"ok": false, "reason": "全军士兵与英雄均状态完好，无需住店休养"}
	var cost: int = get_effective_town_rest_cost()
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
	if real_dt <= 0.0 or player == null:
		return
	if not is_time_flowing():
		sieges.validate_player_camp(self)
		return
	var clamped_dt: float = minf(real_dt, 0.10)
	var dh: float = clamped_dt * HOURS_PER_REAL_SECOND * time_speed
	campaign_hours += dh

	player.encounter_cooldown = maxf(0.0, player.encounter_cooldown - dh)
	for b in bandits:
		b.encounter_cooldown = maxf(0.0, b.encounter_cooldown - dh)
	for l in lords:
		l.encounter_cooldown = maxf(0.0, l.encounter_cooldown - dh)
	for c in caravans:
		c.encounter_cooldown = maxf(0.0, c.encounter_cooldown - dh)
		if c.is_player_caravan() and c.ai_state != "exile" and not c.is_in_overworld_battle():
			c.faction_id = fief_economy.caravan_faction(self)

	if player.is_moving:
		_step_player_movement(dh)
	sieges.step(self, dh)
	village_raids.offer_nearby(self)
	if not pending_join_battle_id.is_empty() or not pending_settlement_id.is_empty() or not pending_encounter_bandit_id.is_empty() or not lord_relations.pending_lord_id.is_empty():
		return

	if not resting_settlement_id.is_empty():
		_step_town_rest(dh)

	_step_overworld_battles(dh)
	if not pending_join_battle_id.is_empty():
		return

	_step_lords(dh)
	village_raids.offer_nearby(self)
	if not pending_encounter_bandit_id.is_empty():
		return
	_step_caravans(dh)
	_step_bandits(dh)

	# Keep single-segment direct pursuit route tip pixel-locked to the target party after NPCs move this tick
	if player.is_moving and not player.target_party_id.is_empty() and player.nav_path.size() == 1:
		var live_tgt: CampaignParty = get_ai_party(player.target_party_id)
		if live_tgt != null and live_tgt.is_active_on_map() and terrain.is_segment_clear(player.pos, live_tgt.pos):
			player.target_pos = live_tgt.pos
			player.nav_path[0] = live_tgt.pos

	var cur_day_index: int = int(floor(campaign_hours / 24.0))
	while last_daily_tick_day < cur_day_index:
		last_daily_tick_day += 1
		_process_daily_tick(last_daily_tick_day)


func _step_player_movement(dh: float) -> void:
	if not player.target_battle_id.is_empty():
		var tgt_ob: OverworldBattle = get_overworld_battle(player.target_battle_id)
		if tgt_ob == null:
			stop_player()
			_log_event("前方战事已分出胜负。", "info")
			return
		player.target_pos = tgt_ob.pos
		var join_r: float = float(rules.get("ai_battle_join_radius", 4.4))
		if _is_directly_reachable(player.pos, tgt_ob.pos, join_r):
			stop_player()
			pending_join_battle_id = tgt_ob.id
			return

	var chasing_party: CampaignParty = null
	var following_friendly: bool = false
	if not player.target_party_id.is_empty():
		chasing_party = get_ai_party(player.target_party_id)
		if chasing_party == null or not chasing_party.is_active_on_map():
			stop_player()
			return
		if chasing_party.is_in_overworld_battle():
			player.target_battle_id = chasing_party.active_battle_id
			player.target_party_id = ""
			player.target_pos = chasing_party.pos
			chasing_party = null
		else:
			player.target_pos = chasing_party.pos
			if lord_relations.try_arrival(self, chasing_party):
				return
			if _is_attack_target(chasing_party):
				var enc_r_pre: float = float(rules.get("encounter_radius", 3.4))
				if _is_directly_reachable(player.pos, chasing_party.pos, enc_r_pre):
					var bid_pre: String = chasing_party.id
					stop_player()
					pending_encounter_bandit_id = bid_pre
					return
			else:
				following_friendly = true
				# Escort distance: pace the friendly party without colliding on top of it
				if _is_directly_reachable(player.pos, chasing_party.pos, 3.4):
					player.nav_path.clear()
					if chasing_party.rest_timer_hours > 0.0:
						stop_player()
					return

	var feat: Dictionary = terrain.get_terrain_features(player.pos.x, player.pos.y)
	var mods: Dictionary = get_player_modifiers()
	var spd: float = player.get_map_speed(registry, float(feat["move_speed_mult"]), item_catalog, mods, feat)
	var move_dist: float = spd * dh
	if not player.target_settlement_id.is_empty():
		var interact_r: float = float(rules.get("settlement_interact_radius", 4.2))
		if _is_directly_reachable(player.pos, player.target_pos, interact_r):
			var sid: String = player.target_settlement_id
			stop_player()
			pending_settlement_id = sid
			return

	var moved_dist: float = 0.0
	if _is_directly_reachable(player.pos, player.target_pos, maxf(0.45, move_dist)):
		moved_dist = player.pos.distance_to(player.target_pos)
		player.pos = player.target_pos
		if player.target_party_id.is_empty() and player.target_battle_id.is_empty():
			stop_player()
	elif chasing_party != null and terrain.is_segment_clear(player.pos, player.target_pos):
		# Direct dynamic pursuit: steer straight toward the moving target every tick so both movement
		# and the route preview continuously track it instead of lagging behind stale waypoints.
		var to_tgt: Vector2 = player.target_pos - player.pos
		var d_tgt: float = to_tgt.length()
		var desired_step: float = minf(move_dist, maxf(0.0, d_tgt - (3.0 if following_friendly else 0.0)))
		if desired_step > 0.001 and d_tgt > 0.001:
			var dir_c: Vector2 = to_tgt / d_tgt
			player.facing = dir_c
			var next_c: Vector2 = _move_with_terrain_slide(player.pos, dir_c, desired_step)
			moved_dist = next_c.distance_to(player.pos)
			player.pos = next_c
		player.nav_path = [player.target_pos]
		player.nav_repath_timer = 0.35
	else:
		var repath_int: float = 0.35 if chasing_party != null else 4.0
		var repath_drift: float = 1.6 if chasing_party != null else 4.2
		moved_dist = _move_party_along_path(player, player.target_pos, move_dist, repath_int, dh, repath_drift)
		var stall_eps: float = minf(0.015, move_dist * 0.25)
		if moved_dist < stall_eps and chasing_party == null:
			stop_player()

	# Learn-by-doing Scouting (and Mounted travel Riding) XP while marching
	if moved_dist > 0.01:
		var rough_mult: float = 1.55 if float(feat["move_speed_mult"]) < 0.94 else 1.0
		_scout_travel_accum += moved_dist * rough_mult
		if _scout_travel_accum >= 14.0:
			var chunks: float = floor(_scout_travel_accum / 14.0)
			_scout_travel_accum -= chunks * 14.0
			var scout_h: CampaignHero = player.get_role_holder("scout")
			_grant_skill_xp_with_log(scout_h, "scouting", chunks * 4.2)
			var ph: CampaignHero = player.get_player_hero()
			if ph != null and ph.alive and ph.mounted:
				_grant_skill_xp_with_log(ph, "riding_combat", chunks * 1.4)

	# Post-step arrival check so reaching an ordered battle, bandit, or settlement triggers on this exact tick
	if not player.target_battle_id.is_empty():
		var arr_ob: OverworldBattle = get_overworld_battle(player.target_battle_id)
		if arr_ob != null and _is_directly_reachable(player.pos, arr_ob.pos, float(rules.get("ai_battle_join_radius", 4.4))):
			stop_player()
			pending_join_battle_id = arr_ob.id
			return
	if chasing_party != null and lord_relations.try_arrival(self, chasing_party):
		return
	if chasing_party != null and _is_attack_target(chasing_party):
		var enc_r_post: float = float(rules.get("encounter_radius", 3.4))
		if _is_directly_reachable(player.pos, chasing_party.pos, enc_r_post):
			var bid_post: String = chasing_party.id
			stop_player()
			pending_encounter_bandit_id = bid_post
			return
	if not player.target_settlement_id.is_empty():
		var arr_s: CampaignSettlement = get_settlement(player.target_settlement_id)
		if arr_s != null and _is_directly_reachable(player.pos, arr_s.pos, float(rules.get("settlement_interact_radius", 4.2))):
			var arr_sid: String = arr_s.id
			stop_player()
			pending_settlement_id = arr_sid
			return


func _is_attack_target(p: CampaignParty) -> bool:
	return p != null and (p.kind == "bandit" or p.kind == "militia" or (not intercept_target_id.is_empty() and p.id == intercept_target_id))


func stop_hostile_town_rest(town: CampaignSettlement) -> bool:
	if resting_settlement_id != town.id or not is_faction_hostile_to_player(town.faction_id):
		return false
	stop_resting()
	var away: Vector2 = town.pos.direction_to(player.pos)
	var distance: float = float(rules["settlement_interact_radius"]) + 2.0
	player.pos = _step_safely_from(town.pos, away, distance)
	stop_player()
	player.encounter_cooldown = maxf(player.encounter_cooldown, 4.8)
	_log_event("%s现已敌对，战团撤出城外，结束休养。" % town.name_zh, "warn")
	return true


func _step_town_rest(dh: float) -> void:
	var s: CampaignSettlement = get_settlement(resting_settlement_id)
	if s == null or stop_hostile_town_rest(s):
		stop_resting()
		return
	_rest_hours_accum += dh
	if _rest_hours_accum < 24.0:
		return
	_rest_hours_accum -= 24.0
	var mods: Dictionary = get_player_modifiers()
	var cost: int = get_effective_town_rest_cost()
	if player.gold < cost:
		_log_event("旅店资金不足，战团结束在 %s 的休养。" % (s.name_zh if s != null else "城镇"), "warn")
		resting_settlement_id = ""
		return
	player.gold -= cost

	var troop_heal_m: float = float(mods.get("troop_heal_mult", 1.0))
	var raw_heal: int = int(round((4.0 + float(player.get_wounded_troops()) * 0.5) * troop_heal_m))
	var healed: int = player.heal_wounded(maxi(1, raw_heal))
	var hero_mult: float = 1.25 * float(mods.get("hero_heal_mult", 1.0)) * float(mods.get("town_rest_hero_mult", 1.0))
	var any_hero_healed: bool = false
	for h in player.heroes:
		if h.is_wounded():
			any_hero_healed = true
		if h.tick_daily_recovery(hero_mult):
			_log_event("%s 伤势痊愈，恢复了演义韧性！" % h.name_zh, "gold")

	# Learn-by-doing Medicine & Engineering XP
	if healed > 0 or any_hero_healed:
		_grant_skill_xp_with_log(player.get_role_holder("surgeon"), "medicine", 4.5 + float(healed) * 1.5)
	_grant_skill_xp_with_log(player.get_role_holder("engineer"), "engineering", 4.0)

	var morale_cap: float = get_player_morale_cap(mods)
	var rest_m_gain: float = 5.5 + float(mods.get("rest_morale_bonus", 0.0))
	player.morale = clampf(player.morale + rest_m_gain, 0.0, morale_cap)
	if healed > 0:
		_log_event("在 %s 休养一日（-%d 第纳尔），%d 名伤员痊愈归队。" % [s.name_zh if s != null else "城镇", cost, healed], "good")
	if player.get_wounded_troops() == 0 and not player.has_any_wounded_hero() and player.morale >= 88.0:
		_log_event("全军士兵与英雄均已痊愈，战团整装待发！", "gold")
		resting_settlement_id = ""


func _get_lord_daily_food_need(lord: CampaignParty) -> float:
	if lord == null:
		return 0.4
	return maxf(0.4, lord.get_daily_food_need(rules) * 0.65)


func _get_lord_food_days_remaining(lord: CampaignParty) -> float:
	if lord == null:
		return 99.0
	var daily: float = _get_lord_daily_food_need(lord)
	if daily <= 0.001:
		return 99.0
	return lord.get_total_food_rations(item_catalog) / daily


func _lord_needs_replenish(lord: CampaignParty) -> bool:
	# Once returning, stay committed until _replenish_lord_troops finishes the town stop.
	if lord.ai_state == "replenish":
		return true
	var replenish_ratio: float = float(rules.get("lord_replenish_ratio", 0.68))
	var lord_hero: CampaignHero = lord.get_primary_lord_hero()
	var ready: int = lord.get_ready_troops()
	return (
		ready < maxi(12, int(round(float(lord.target_troop_count) * replenish_ratio)))
		or (lord_hero != null and lord_hero.is_wounded() and ready < int(round(float(lord.target_troop_count) * 0.82)))
		or _get_lord_food_days_remaining(lord) < 2.0
	)


func _set_lord_navigation_intent(lord: CampaignParty, state: String, settlement_id: String = "", party_id: String = "") -> bool:
	if lord.ai_state == state and lord.target_settlement_id == settlement_id and lord.target_party_id == party_id:
		return false
	lord.ai_state = state
	lord.target_settlement_id = settlement_id
	lord.target_party_id = party_id
	lord.nav_path.clear()
	lord.nav_repath_timer = 0.0
	return true


func _set_lord_replenish_target(lord: CampaignParty) -> CampaignSettlement:
	var low_food: bool = _get_lord_food_days_remaining(lord) < 2.0
	var town: CampaignSettlement = get_settlement(lord.target_settlement_id)
	if town == null or town.faction_id != lord.faction_id or town.kind == "village" or (low_food and town.kind != "town"):
		town = _find_nearest_faction_settlement(lord.faction_id, lord.pos, lord.home_settlement_id, low_food)
	if town != null:
		village_raids.cancel_lord(self, lord.id)
		_set_lord_navigation_intent(lord, "replenish", town.id)
		lord.target_pos = town.pos
	return town


func _step_lords(dh: float) -> void:
	var vision_r: float = float(rules.get("lord_vision_radius", 20.0))
	var vision_r2: float = vision_r * vision_r
	var enc_r: float = float(rules.get("encounter_radius", 3.4))
	var bandit_str_cache: Dictionary = {}

	var player_safe: bool = (not resting_settlement_id.is_empty()) or (not pending_settlement_id.is_empty())
	var player_str: float = -1.0
	var war_str_cache: Dictionary = {}
	var player_vision: float = get_player_vision_radius()

	var dungeon_lord_set: Dictionary = {}
	for s_d in settlements:
		for dl_entry in s_d.dungeon_lords:
			var dl_id: String = String(dl_entry.get("lord_id", ""))
			if not dl_id.is_empty():
				dungeon_lord_set[dl_id] = true

	for l in lords:
		intel.observe_lord(self, l, player_vision)
		if l.ai_state == "exile":
			continue
		if l.respawn_timer_hours > 0.0:
			if diplomacy.is_lord_captive(l.id) or dungeon_lord_set.has(l.id):
				continue # held for ransom in player camp or a settlement dungeon
			l.respawn_timer_hours = maxf(0.0, l.respawn_timer_hours - dh)
			if l.respawn_timer_hours <= 0.0:
				_respawn_lord_at_home(l)
			continue

		if l.is_in_overworld_battle():
			_set_lord_navigation_intent(l, "battle")
			l.is_moving = false
			continue
		if war_ai.step_lord(self, l, dh) or village_raids.step_lord(self, l, dh):
			continue
		if armies.step_lord(self, l, dh):
			continue

		# Resting & recruiting at own faction settlement
		if l.rest_timer_hours > 0.0:
			l.rest_timer_hours = maxf(0.0, l.rest_timer_hours - dh)
			_set_lord_navigation_intent(l, "replenish", l.target_settlement_id)
			l.is_moving = false
			if l.rest_timer_hours <= 0.0:
				_replenish_lord_troops(l)
			continue

		if _lord_needs_replenish(l):
			var home_s: CampaignSettlement = _set_lord_replenish_target(l)
			if home_s != null and _is_directly_reachable(l.pos, home_s.pos, float(rules.get("settlement_interact_radius", 4.2))):
				l.rest_timer_hours = 10.0
				l.is_moving = false
				l.nav_path.clear()
				l.nav_repath_timer = 0.0
				continue
		else:
			l.ai_scan_cooldown_hours = maxf(0.0, l.ai_scan_cooldown_hours - dh)
			var keep_tracked_hunt: bool = false
			if l.ai_scan_cooldown_hours > 0.0 and l.ai_state == "hunt" and not l.target_party_id.is_empty():
				if l.encounter_cooldown > 0.0:
					l.ai_scan_cooldown_hours = 0.0
				elif l.target_party_id == "player":
					if not player_safe and player.encounter_cooldown <= 0.0 and lord_relations.approach_id != l.id \
						and is_party_hostile_to_player(l) and l.pos.distance_squared_to(player.pos) <= vision_r2 * 1.32:
						l.target_pos = player.pos
						keep_tracked_hunt = true
						if _is_directly_reachable(l.pos, player.pos, enc_r):
							stop_player()
							waiting_in_camp = false
							pending_encounter_bandit_id = l.id
							sieges.note_lord_attack(self, l)
							_log_event("⚠ %s 向我军发起攻击！" % l.name_zh, "danger")
							return
					else:
						l.ai_scan_cooldown_hours = 0.0
				else:
					var cur_t: CampaignParty = get_ai_party(l.target_party_id)
					var valid_t: bool = cur_t != null and cur_t.is_active_on_map() and cur_t.encounter_cooldown <= 0.0 \
						and l.pos.distance_squared_to(cur_t.pos) <= vision_r2 * 1.32
					if valid_t and cur_t.kind != "bandit":
						valid_t = diplomacy.is_at_war(l.faction_id, cur_t.faction_id)
					if valid_t and l.restrict_to_home_realm and cur_t.kind == "bandit" and cur_t.pos.distance_to(l.home_pos) > l.patrol_radius + 8.0:
						valid_t = false
					if valid_t:
						l.target_pos = cur_t.pos
						keep_tracked_hunt = true
						if _is_directly_reachable(l.pos, cur_t.pos, enc_r):
							if cur_t.is_in_overworld_battle():
								var existing_ob: OverworldBattle = get_overworld_battle(cur_t.active_battle_id)
								if existing_ob != null:
									var tgt_side: String = _overworld_side_of(existing_ob, cur_t.id)
									if not tgt_side.is_empty():
										_join_party_to_overworld_battle(existing_ob, l, "b" if tgt_side == "a" else "a")
							else:
								var ob_new: OverworldBattle = start_overworld_battle(l, cur_t)
								if ob_new != null and cur_t.kind != "bandit" and diplomacy.is_at_war(l.faction_id, cur_t.faction_id):
									_on_war_battle_started(l, cur_t, ob_new)
							continue
					else:
						l.ai_scan_cooldown_hours = 0.0

			if l.ai_scan_cooldown_hours <= 0.0:
				l.ai_scan_cooldown_hours = 0.25
				# Hunt nearby bandits (respecting home-realm guard for Crownlands Halberdiers!)
				var l_str: float = -1.0
				var best_b: CampaignParty = null
				var best_score: float = INF
				for b in bandits:
					if b.id == "tutorial_bandits" or not b.is_active_on_map() or _is_protected_npc_party(b):
						continue
					if b.encounter_cooldown > 0.0:
						continue
					if l.restrict_to_home_realm and b.pos.distance_to(l.home_pos) > l.patrol_radius + 8.0:
						continue
					var d2_b: float = l.pos.distance_squared_to(b.pos)
					if d2_b > vision_r2:
						continue
					var d_b: float = sqrt(d2_b)
					if b.faction_id != l.faction_id and not b.is_in_overworld_battle() and l.target_party_id != b.id and d_b > vision_r * 0.70:
						continue
					if l_str < 0.0:
						l_str = l.get_combat_strength(registry, hero_rules)
					var b_str: float = 0.0
					if bandit_str_cache.has(b.id):
						b_str = float(bandit_str_cache[b.id])
					else:
						b_str = b.get_combat_strength(registry, hero_rules)
						bandit_str_cache[b.id] = b_str
					if l_str < b_str * 0.85:
						continue
					# Prefer bandits inside own realm or currently raiding a caravan
					var score: float = d_b
					if b.faction_id == l.faction_id:
						score *= 0.78
					if b.is_in_overworld_battle():
						var ob_chk: OverworldBattle = get_overworld_battle(b.active_battle_id)
						if ob_chk != null and ob_chk.side_a_ids.size() <= 1:
							score *= 0.72
						else:
							continue
					if score < best_score:
						best_score = score
						best_b = b

				# Kingdom war: enemy lords & caravans compete with bandits for the lord's attention
				if l.encounter_cooldown <= 0.0 and diplomacy.is_kingdom(l.faction_id) and diplomacy.count_wars(l.faction_id) > 0:
					if l_str < 0.0:
						l_str = l.get_combat_strength(registry, hero_rules)
					for other_list in [lords, caravans]:
						for o in (other_list as Array[CampaignParty]):
							if o == l or not o.is_active_on_map() or o.encounter_cooldown > 0.0:
								continue
							if not diplomacy.is_at_war(l.faction_id, o.faction_id):
								continue
							var d2_o: float = l.pos.distance_squared_to(o.pos)
							if d2_o > vision_r2:
								continue
							var o_str: float = 0.0
							if war_str_cache.has(o.id):
								o_str = float(war_str_cache[o.id])
							else:
								o_str = o.get_combat_strength(registry, hero_rules)
								war_str_cache[o.id] = o_str
							if o.is_in_overworld_battle():
								var ob_o: OverworldBattle = get_overworld_battle(o.active_battle_id)
								var o_side: String = _overworld_side_of(ob_o, o.id)
								if ob_o == null or o_side.is_empty():
									continue
								# Never side with bandits just to hit a rival lord who is clearing them
								if bool(_side_attitude(ob_o.side_b_ids if o_side == "a" else ob_o.side_a_ids)["bandit"]):
									continue
							elif l_str < o_str * (0.8 if o.kind == "lord" else 0.6):
								continue
							var score_o: float = sqrt(d2_o) * (0.62 if o.kind == "caravan" else 0.7)
							if score_o < best_score:
								best_score = score_o
								best_b = o
					# A hostile player warband is fair game too
					if not player_safe and player.encounter_cooldown <= 0.0 and lord_relations.approach_id != l.id and is_party_hostile_to_player(l):
						var d2_p: float = l.pos.distance_squared_to(player.pos)
						if d2_p <= vision_r2:
							if player_str < 0.0:
								player_str = maxf(10.0, player.get_combat_strength(registry, hero_rules))
							if l_str >= player_str * 1.05 and sqrt(d2_p) * 0.66 < best_score:
								best_b = null
								best_score = sqrt(d2_p) * 0.66
								_set_lord_navigation_intent(l, "hunt", "", "player")
								l.target_pos = player.pos
								if _is_directly_reachable(l.pos, player.pos, enc_r):
									stop_player()
									waiting_in_camp = false
									pending_encounter_bandit_id = l.id
									sieges.note_lord_attack(self, l)
									_log_event("⚠ %s 向我军发起攻击！" % l.name_zh, "danger")
									return

				if l.target_party_id == "player" and best_b == null and best_score < INF:
					pass # keep chasing the player (target_pos already set above)
				elif best_b != null and l.encounter_cooldown <= 0.0:
					_set_lord_navigation_intent(l, "hunt", "", best_b.id)
					l.target_pos = best_b.pos
					if _is_directly_reachable(l.pos, best_b.pos, enc_r):
						if best_b.is_in_overworld_battle():
							var existing_ob: OverworldBattle = get_overworld_battle(best_b.active_battle_id)
							if existing_ob != null:
								var tgt_side: String = _overworld_side_of(existing_ob, best_b.id)
								if not tgt_side.is_empty():
									_join_party_to_overworld_battle(existing_ob, l, "b" if tgt_side == "a" else "a")
						else:
							var ob_new: OverworldBattle = start_overworld_battle(l, best_b)
							if ob_new != null and best_b.kind != "bandit" and diplomacy.is_at_war(l.faction_id, best_b.faction_id):
								_on_war_battle_started(l, best_b, ob_new)
						continue
				else:
					var changed: bool = _set_lord_navigation_intent(l, "patrol")
					l.ai_rethink_timer -= dh
					if changed or l.ai_rethink_timer <= 0.0 or l.pos.distance_to(l.target_pos) < 2.2:
						l.ai_rethink_timer = rng.randf_range(6.0, 14.0)
						l.target_pos = _pick_lord_patrol_target(l)
						l.nav_path.clear()
						l.nav_repath_timer = 0.0
			elif not keep_tracked_hunt:
				var changed_p: bool = _set_lord_navigation_intent(l, "patrol")
				l.ai_rethink_timer -= dh
				if changed_p or l.ai_rethink_timer <= 0.0 or l.pos.distance_to(l.target_pos) < 2.2:
					l.ai_rethink_timer = rng.randf_range(6.0, 14.0)
					l.target_pos = _pick_lord_patrol_target(l)
					l.nav_path.clear()
					l.nav_repath_timer = 0.0

		var l_spd_mult: float = terrain.get_move_speed_mult(l.pos.x, l.pos.y)
		var l_spd: float = l.get_map_speed_fast(self, l_spd_mult)
		if l.ai_state == "patrol":
			l_spd *= 0.78
		elif l.ai_state == "hunt":
			l_spd *= 1.15
		var d_tgt: float = l.pos.distance_to(l.target_pos)
		if d_tgt > 0.45:
			var repath_i: float = 2.0 if l.ai_state == "hunt" else 7.0
			var moved: float = _move_party_along_path(l, l.target_pos, minf(d_tgt, l_spd * dh), repath_i, dh)
			l.is_moving = moved > 0.01
		else:
			l.is_moving = false


func _step_caravans(dh: float) -> void:
	var vision_r: float = float(rules.get("caravan_vision_radius", 21.0))
	var vision_r2: float = vision_r * vision_r
	var interact_r: float = float(rules.get("settlement_interact_radius", 4.2))
	var rest_h: float = float(rules.get("caravan_rest_hours", 6.0))
	var bandit_str_cache: Dictionary = {}

	for c in caravans:
		if c.ai_state == "exile":
			continue
		if c.respawn_timer_hours > 0.0:
			c.respawn_timer_hours = maxf(0.0, c.respawn_timer_hours - dh)
			if c.respawn_timer_hours <= 0.0:
				_respawn_caravan_at_home(c)
			continue

		if c.is_in_overworld_battle():
			c.ai_state = "battle"
			c.is_moving = false
			continue

		var owned: bool = c.is_player_caravan()
		if c.rest_timer_hours > 0.0:
			c.rest_timer_hours = maxf(0.0, c.rest_timer_hours - dh)
			c.ai_state = "rest"
			c.is_moving = false
			if c.rest_timer_hours <= 0.0:
				var cur_town: CampaignSettlement = get_settlement(c.caravan_origin_id)
				if not owned and (cur_town == null or cur_town.kind != "town"):
					cur_town = _find_nearest_town(c.pos)
				if cur_town != null and (not owned or fief_economy.caravan_can_visit(self, cur_town)):
					caravan_buy_cargo_at_town(c, cur_town)
			continue

		var dest_town: CampaignSettlement = get_settlement(c.caravan_dest_id)
		if owned and not fief_economy.caravan_can_visit(self, dest_town):
			# When the route closes, move the real cargo to a safe market instead of trading at a distance.
			dest_town = fief_economy.nearest_caravan_town(self, c.pos)
			if dest_town != null and dest_town.id == c.caravan_origin_id \
				and _is_directly_reachable(c.pos, dest_town.pos, interact_r):
				caravan_buy_cargo_at_town(c, dest_town)
				continue
			c.caravan_dest_id = dest_town.id if dest_town != null else ""
			c.target_settlement_id = c.caravan_dest_id
			c.nav_path.clear()
		elif not owned and (dest_town == null or dest_town.kind != "town"):
			var near_t: CampaignSettlement = _find_nearest_town(c.pos)
			if near_t != null:
				c.caravan_origin_id = near_t.id
				caravan_buy_cargo_at_town(c, near_t)
				dest_town = get_settlement(c.caravan_dest_id)
		if dest_town == null:
			c.is_moving = false
			continue

		# Check for arriving at destination town
		if _is_directly_reachable(c.pos, dest_town.pos, interact_r):
			caravan_sell_cargo_at_town(c, dest_town)
			c.caravan_origin_id = dest_town.id
			c.caravan_dest_id = ""
			c.target_settlement_id = ""
			c.nav_path.clear()
			c.rest_timer_hours = rest_h
			c.ai_state = "rest"
			c.is_moving = false
			continue

		# Flee from stronger bandits spotted nearby (throttled perception scan at 0.25h)
		c.ai_scan_cooldown_hours = maxf(0.0, c.ai_scan_cooldown_hours - dh)
		var prev_c_state: String = c.ai_state
		var handled_tracked_c: bool = false
		if c.ai_scan_cooldown_hours > 0.0:
			if c.ai_state == "flee" and not c.target_party_id.is_empty():
				var cur_threat: CampaignParty = player if c.target_party_id == "player" else get_ai_party(c.target_party_id)
				var threat_ok: bool = false
				if cur_threat == player:
					threat_ok = resting_settlement_id.is_empty() and pending_settlement_id.is_empty() \
						and is_party_hostile_to_player(c) and c.pos.distance_squared_to(player.pos) < vision_r2
				elif cur_threat != null:
					threat_ok = cur_threat.is_active_on_map() and not cur_threat.is_in_overworld_battle() \
						and cur_threat.encounter_cooldown <= 0.0 and c.pos.distance_squared_to(cur_threat.pos) < vision_r2
				if threat_ok:
					var td_cur: float = c.pos.distance_to(cur_threat.pos)
					var away_cur: Vector2 = (c.pos - cur_threat.pos).normalized() if td_cur > 0.05 else Vector2(1.0, 0.0)
					c.target_pos = terrain.clamp_to_passable(c.pos + away_cur * 16.0)
					handled_tracked_c = true
				else:
					c.target_party_id = ""
					c.ai_scan_cooldown_hours = 0.0
			else:
				c.ai_state = "trade"
				c.target_pos = dest_town.pos
				handled_tracked_c = true

		if not handled_tracked_c:
			c.ai_scan_cooldown_hours = 0.25
			var c_str: float = -1.0
			var threat_b: CampaignParty = null
			var threat_d: float = vision_r
			for b in bandits:
				if b.id == "tutorial_bandits" or b.is_in_overworld_battle() or not b.is_active_on_map():
					continue
				if b.encounter_cooldown > 0.0:
					continue
				var d2_b: float = c.pos.distance_squared_to(b.pos)
				if d2_b >= vision_r2:
					continue
				var d_b: float = sqrt(d2_b)
				if d_b >= threat_d:
					continue
				if c_str < 0.0:
					c_str = c.get_combat_strength(registry, hero_rules)
				var b_str: float = 0.0
				if bandit_str_cache.has(b.id):
					b_str = float(bandit_str_cache[b.id])
				else:
					b_str = b.get_combat_strength(registry, hero_rules)
					bandit_str_cache[b.id] = b_str
				if b_str >= c_str * 0.88:
					threat_d = d_b
					threat_b = b
			# Kingdom war: enemy lords hunt caravans, so they run (a hostile player warband too)
			if diplomacy.count_wars(c.faction_id) > 0:
				for l in lords:
					if not l.is_active_on_map() or l.is_in_overworld_battle() or not diplomacy.is_at_war(c.faction_id, l.faction_id):
						continue
					var d_l: float = c.pos.distance_to(l.pos)
					if d_l < threat_d * 0.9:
						threat_d = d_l
						threat_b = l
			if (resting_settlement_id.is_empty() and pending_settlement_id.is_empty()) and is_party_hostile_to_player(c):
				var d_pl: float = c.pos.distance_to(player.pos)
				if d_pl < minf(threat_d, vision_r * 0.8):
					threat_d = d_pl
					threat_b = player

			if threat_b != null:
				c.ai_state = "flee"
				c.target_party_id = threat_b.id
				var away: Vector2 = (c.pos - threat_b.pos).normalized() if threat_d > 0.05 else Vector2(1.0, 0.0)
				c.target_pos = terrain.clamp_to_passable(c.pos + away * 16.0)
			else:
				c.ai_state = "trade"
				c.target_party_id = ""
				c.target_pos = dest_town.pos
		if c.ai_state != prev_c_state:
			c.nav_path.clear()
			c.nav_repath_timer = 0.0

		var c_spd_mult: float = terrain.get_move_speed_mult(c.pos.x, c.pos.y)
		var c_spd: float = c.get_map_speed_fast(self, c_spd_mult, item_catalog)
		if c.ai_state == "flee":
			c_spd *= 1.08
		var d_tgt: float = c.pos.distance_to(c.target_pos)
		if d_tgt > 0.4:
			var repath_i: float = 1.5 if c.ai_state == "flee" else 10.0
			var moved: float = _move_party_along_path(c, c.target_pos, minf(d_tgt, c_spd * dh), repath_i, dh)
			c.is_moving = moved > 0.01
		else:
			c.is_moving = false


func caravan_sell_cargo_at_town(caravan: CampaignParty, town: CampaignSettlement) -> Dictionary:
	## Genuinely delivers caravan cargo into town market_stock, lowering local prices & earning profit.
	if caravan == null or town == null or town.kind != "town" or item_catalog == null:
		return {"ok": false, "sold_units": 0, "gold_earned": 0, "profit": 0}
	if caravan.is_player_caravan() and not fief_economy.caravan_can_visit(self, town):
		return {"ok": false, "sold_units": 0, "gold_earned": 0, "profit": 0}
	var sold_units: int = 0
	var gold_earned: int = 0
	var total_cost_basis: float = 0.0
	var sold_names: PackedStringArray = PackedStringArray()

	var inv_keys: Array = caravan.inventory.keys()
	for iid_var in inv_keys:
		var iid: String = String(iid_var)
		var spec: Dictionary = item_catalog.get_item(iid)
		if spec.is_empty() or String(spec.get("category", "")) == "mount":
			continue
		var qty: int = caravan.get_item_count(iid)
		if qty <= 0:
			continue
		var base_p: float = float(spec.get("base_price", 30))
		var avg_c: float = caravan.get_item_avg_cost(iid, base_p)
		var stock: int = town.get_market_stock(iid)
		for _k in range(qty):
			var local_p: float = town.get_item_local_price_float(spec, item_catalog, stock + 1)
			var unit_p: int = maxi(5, int(round(local_p * 0.94)))
			gold_earned += unit_p
			stock += 1
			town.market_stock[iid] = stock
		total_cost_basis += avg_c * float(qty)
		sold_units += qty
		caravan.remove_item(iid, qty)
		if sold_names.size() < 2:
			sold_names.append(String(spec.get("name_zh", iid)))

	var profit: int = int(round(float(gold_earned) - total_cost_basis))
	if caravan.is_player_caravan():
		fief_economy.settle_caravan_sale(self, caravan, town, gold_earned, profit)
	else:
		caravan.gold = clampi(caravan.gold + gold_earned, 200, 6000)
	caravan.caravan_last_profit = profit
	if sold_units > 0:
		caravan.caravan_trips_completed += 1
		if is_party_spotted(caravan) or caravan.caravan_trips_completed <= 1:
			var goods_s: String = "、".join(sold_names)
			_log_event("商队动态：%s 抵达 %s 卸货 %d 份（%s等），带动当地市价回落。" % [
				caravan.name_zh, town.name_zh, sold_units, goods_s
			], "info")
	return {"ok": true, "sold_units": sold_units, "gold_earned": gold_earned, "profit": profit}


func caravan_buy_cargo_at_town(caravan: CampaignParty, town: CampaignSettlement) -> Dictionary:
	## Genuinely buys abundant/cheap regional goods from town market_stock and picks the most profitable destination town.
	if caravan == null or town == null or town.kind != "town" or item_catalog == null:
		return {"ok": false, "bought_units": 0, "gold_spent": 0, "dest_town_id": ""}

	var owned: bool = caravan.is_player_caravan()
	if owned and not fief_economy.caravan_can_visit(self, town):
		return {"ok": false, "bought_units": 0, "gold_spent": 0, "dest_town_id": ""}

	var destinations: Array[CampaignSettlement] = []
	for candidate: CampaignSettlement in settlements:
		if candidate.kind == "town" and candidate != town and (not owned or fief_economy.caravan_can_visit(self, candidate)):
			destinations.append(candidate)
	if owned and destinations.is_empty():
		caravan.caravan_dest_id = ""
		caravan.target_settlement_id = ""
		caravan.is_moving = false
		return {"ok": true, "bought_units": 0, "gold_spent": 0, "dest_town_id": ""}

	# Replenish wounded/missing escort guards while in town
	caravan.heal_wounded(caravan.get_wounded_troops())
	var missing_g: int = maxi(0, caravan.target_troop_count - caravan.get_total_troops())
	if missing_g > 0 and not caravan.lord_retinue_pool.is_empty():
		var hire_n: int = mini(missing_g, maxi(2, caravan.gold / 90))
		if owned:
			var cost: int = int(fief_economy.caravan_rules(self)["guard_hire_cost"])
			hire_n = mini(hire_n, maxi(0, caravan.gold - int(fief_economy.caravan_rules(self)["guard_cash_reserve"])) / cost)
			caravan.gold -= hire_n * cost
		else:
			caravan.gold = maxi(350, caravan.gold - hire_n * 35)
		_add_weighted_troops_from_pool(caravan, caravan.lord_retinue_pool, hire_n)

	# Rank locally abundant / producer items (trade goods preferred, plus surplus food)
	var candidates: Array[Dictionary] = []
	for item in item_catalog.items_list:
		var iid: String = String(item.get("id", ""))
		var cat: String = String(item.get("category", "food"))
		if cat == "mount":
			continue
		var stock: int = town.get_market_stock(iid)
		if stock < 4:
			continue
		var target_s: int = maxi(1, int(town.market_target_stock.get(iid, 8)))
		var producers: Array = item.get("producer_factions", []) as Array
		var is_prod: bool = producers.has(registry.faction_culture(town.faction_id))
		var base_p: float = maxf(1.0, float(item.get("base_price", 30)))
		var local_p: float = town.get_item_local_price_float(item, item_catalog, stock)
		var score: float = (float(stock) / float(target_s)) * (base_p / maxf(1.0, local_p))
		if is_prod:
			score *= 1.45
		if cat == "trade":
			score *= 1.25
		if caravan.preferred_goods.has(iid):
			score *= 1.22
		candidates.append({"id": iid, "spec": item, "score": score})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"])
	)

	var budget: int = maxi(180, int(round(float(caravan.gold) * 0.68)))
	var max_units: int = 12
	var bought_total: int = 0
	var spent_total: int = 0

	for cand in candidates:
		if bought_total >= max_units or budget < 18:
			break
		var iid: String = String(cand["id"])
		var spec: Dictionary = cand["spec"] as Dictionary
		var stock: int = town.get_market_stock(iid)
		var max_take: int = mini(4, mini(max_units - bought_total, maxi(0, stock - 2)))
		var bought_i: int = 0
		var spent_i: int = 0
		for _u in range(max_take):
			var local_p: float = town.get_item_local_price_float(spec, item_catalog, stock)
			var unit_p: int = maxi(5, int(round(local_p * 0.98)))
			if unit_p > budget or unit_p > caravan.gold:
				break
			caravan.gold -= unit_p
			budget -= unit_p
			spent_i += unit_p
			stock -= 1
			town.market_stock[iid] = stock
			bought_i += 1
		if bought_i > 0:
			caravan.record_item_purchase(iid, bought_i, spent_i, float(spec.get("base_price", 30)))
			caravan.add_item(iid, bought_i)
			bought_total += bought_i
			spent_total += spent_i

	# Choose best destination town among the other kingdom towns
	var best_town: CampaignSettlement = null
	var best_val: float = -INF
	for s: CampaignSettlement in destinations:
		var est_val: float = 0.0
		for iid_var in caravan.inventory.keys():
			var iid: String = String(iid_var)
			var spec: Dictionary = item_catalog.get_item(iid)
			if spec.is_empty() or String(spec.get("category", "")) == "mount":
				continue
			var cnt: int = caravan.get_item_count(iid)
			if cnt <= 0:
				continue
			est_val += s.get_item_local_price_float(spec, item_catalog) * float(cnt)
		# Small distance & variety modulation so caravans visit neighboring & cross-kingdom towns organically
		var dist_f: float = town.pos.distance_to(s.pos)
		var score_t: float = est_val * rng.randf_range(0.92, 1.08) - dist_f * 0.42
		if score_t > best_val:
			best_val = score_t
			best_town = s

	if best_town != null:
		caravan.caravan_origin_id = town.id
		caravan.caravan_dest_id = best_town.id
		caravan.target_settlement_id = best_town.id
		caravan.target_pos = best_town.pos
		caravan.nav_path.clear()
		caravan.ai_state = "trade"
	_top_up_caravan_travel_rations(caravan)

	return {
		"ok": true,
		"bought_units": bought_total,
		"gold_spent": spent_total,
		"dest_town_id": best_town.id if best_town != null else "",
	}


func _step_bandits(dh: float) -> void:
	var vision_r: float = float(rules.get("bandit_vision_radius", 24.0))
	var enc_r: float = float(rules.get("encounter_radius", 3.4))
	var player_str: float = maxf(10.0, player.get_combat_strength(registry, hero_rules))
	var player_safe: bool = (not resting_settlement_id.is_empty()) or (not pending_settlement_id.is_empty())
	var lord_str_cache: Dictionary = {}
	var caravan_str_cache: Dictionary = {}

	for b in bandits:
		if b.kind == "militia":
			b.is_moving = false
			continue # village levy raised against a raid: holds the village, no roaming AI
		if b.is_in_overworld_battle():
			b.ai_state = "battle"
			b.is_moving = false
			continue

		var to_player: Vector2 = player.pos - b.pos
		var d_player: float = to_player.length()

		var is_ordered_bandit: bool = (player.target_party_id == b.id)
		if not player_safe and (is_ordered_bandit or (player.encounter_cooldown <= 0.0 and b.encounter_cooldown <= 0.0)) and _is_directly_reachable(b.pos, player.pos, enc_r):
			stop_player()
			waiting_in_camp = false
			pending_encounter_bandit_id = b.id
			return

		var prev_b_state: String = b.ai_state
		var is_tut_bandit: bool = (b.id == "tutorial_bandits")
		b.ai_scan_cooldown_hours = maxf(0.0, b.ai_scan_cooldown_hours - dh)
		var b_str: float = -1.0
		var reacted_to_player: bool = false
		if is_tut_bandit:
			b.ai_state = "patrol"
			b.target_party_id = ""
		elif not player_safe and d_player <= vision_r and b.encounter_cooldown <= 0.0:
			b_str = b.get_combat_strength(registry, hero_rules)
			if b_str >= player_str * 1.06:
				b.ai_state = "chase"
				b.target_party_id = "player"
				b.target_pos = player.pos
				reacted_to_player = true
			elif player_str >= b_str * 1.22:
				b.ai_state = "flee"
				b.target_party_id = "player"
				var away: Vector2 = (b.pos - player.pos).normalized() if d_player > 0.01 else Vector2(1.0, 0.0)
				b.target_pos = terrain.clamp_to_passable(b.pos + away * 18.0)
				reacted_to_player = true
			else:
				if b.target_party_id == "player":
					b.target_party_id = ""
					b.ai_state = "patrol"
		elif b.target_party_id == "player":
			b.target_party_id = ""
			b.ai_state = "patrol"
			b.ai_scan_cooldown_hours = 0.0

		# Secondary overworld AI awareness (O(L+C) lord/caravan scan throttled to 0.25h)
		if not is_tut_bandit and not reacted_to_player:
			if b.encounter_cooldown > 0.0:
				b.ai_state = "patrol"
				b.target_party_id = ""
			else:
				var handled_tracked_b: bool = false
				if b.ai_scan_cooldown_hours > 0.0:
					if (b.ai_state == "chase" or b.ai_state == "flee") and not b.target_party_id.is_empty():
						var cur_t: CampaignParty = get_ai_party(b.target_party_id)
						var valid_bt: bool = cur_t != null and cur_t.is_active_on_map() and not cur_t.is_in_overworld_battle() and cur_t.rest_timer_hours <= 0.0
						if valid_bt and b.ai_state == "chase":
							valid_bt = cur_t.encounter_cooldown <= 0.0 and b.pos.distance_squared_to(cur_t.pos) <= vision_r * vision_r * 0.85
							if valid_bt:
								b.target_pos = cur_t.pos
								handled_tracked_b = true
								if _is_directly_reachable(b.pos, cur_t.pos, enc_r):
									start_overworld_battle(cur_t, b)
									continue
						elif valid_bt and b.ai_state == "flee":
							valid_bt = b.pos.distance_squared_to(cur_t.pos) <= vision_r * vision_r
							if valid_bt:
								var dl_cur: float = b.pos.distance_to(cur_t.pos)
								var away_t: Vector2 = (b.pos - cur_t.pos).normalized() if dl_cur > 0.05 else Vector2(1.0, 0.0)
								b.target_pos = terrain.clamp_to_passable(b.pos + away_t * 18.0)
								handled_tracked_b = true
						if not valid_bt:
							b.target_party_id = ""
							b.ai_state = "patrol"
							b.ai_scan_cooldown_hours = 0.0
					else:
						handled_tracked_b = true

				if not handled_tracked_b:
					b.ai_scan_cooldown_hours = 0.25
					if b_str < 0.0:
						b_str = b.get_combat_strength(registry, hero_rules)
					var scary_lord: CampaignParty = null
					var scary_d: float = vision_r * 0.85
					var scary_d2: float = scary_d * scary_d
					for l in lords:
						if not l.is_active_on_map() or l.is_in_overworld_battle() or l.rest_timer_hours > 0.0:
							continue
						var dl2: float = b.pos.distance_squared_to(l.pos)
						if dl2 >= scary_d2:
							continue
						var dl: float = sqrt(dl2)
						if not lord_str_cache.has(l.id):
							lord_str_cache[l.id] = l.get_combat_strength(registry, hero_rules)
						if dl < scary_d and float(lord_str_cache[l.id]) >= b_str * 1.15:
							scary_d = dl
							scary_d2 = dl2
							scary_lord = l
					if scary_lord != null:
						b.ai_state = "flee"
						b.target_party_id = scary_lord.id
						var away_l: Vector2 = (b.pos - scary_lord.pos).normalized() if scary_d > 0.05 else Vector2(1.0, 0.0)
						b.target_pos = terrain.clamp_to_passable(b.pos + away_l * 18.0)
					else:
						var prey_c: CampaignParty = null
						var prey_d: float = vision_r * 0.78
						var prey_d2: float = prey_d * prey_d
						for c in caravans:
							if not c.is_active_on_map() or c.is_in_overworld_battle() or c.rest_timer_hours > 0.0:
								continue
							if c.encounter_cooldown > 0.0:
								continue
							var dc2: float = b.pos.distance_squared_to(c.pos)
							if dc2 >= prey_d2:
								continue
							var dc: float = sqrt(dc2)
							if not caravan_str_cache.has(c.id):
								caravan_str_cache[c.id] = c.get_combat_strength(registry, hero_rules)
							if dc < prey_d and b_str >= float(caravan_str_cache[c.id]) * 1.04:
								prey_d = dc
								prey_d2 = dc2
								prey_c = c
						if prey_c != null:
							b.ai_state = "chase"
							b.target_party_id = prey_c.id
							b.target_pos = prey_c.pos
							if _is_directly_reachable(b.pos, prey_c.pos, enc_r):
								start_overworld_battle(prey_c, b)
								continue
						else:
							b.ai_state = "patrol"
							b.target_party_id = ""

		if b.ai_state != prev_b_state:
			b.nav_path.clear()
			b.nav_repath_timer = 0.0

		b.ai_rethink_timer -= dh
		if b.ai_state == "patrol":
			if b.ai_rethink_timer <= 0.0 or b.pos.distance_to(b.target_pos) < 1.8:
				b.ai_rethink_timer = rng.randf_range(5.0, 14.0)
				b.target_pos = _pick_passable_point_near(b.home_pos, b.patrol_radius)
				b.nav_path.clear()

		var b_spd_mult: float = terrain.get_move_speed_mult(b.pos.x, b.pos.y)
		var b_spd: float = b.get_map_speed_fast(self, b_spd_mult)
		if is_tut_bandit:
			b_spd *= 0.45
		elif b.ai_state == "patrol":
			b_spd *= 0.62
		var d_tgt: float = b.pos.distance_to(b.target_pos)
		if d_tgt > 0.35:
			var repath_i: float = 1.6 if (b.ai_state == "chase" or b.ai_state == "flee") else 7.0
			var moved: float = _move_party_along_path(b, b.target_pos, minf(d_tgt, b_spd * dh), repath_i, dh)
			b.is_moving = moved > 0.01
		else:
			b.is_moving = false


# =========================================================================
# Overworld AI-vs-AI Battles (Off-Screen / Real-Time Background Resolution)
# =========================================================================

func start_overworld_battle(side_a_party: CampaignParty, side_b_party: CampaignParty) -> OverworldBattle:
	if side_a_party == null or side_b_party == null:
		return null
	if side_a_party.is_in_overworld_battle() or side_b_party.is_in_overworld_battle():
		return null
	var ob: OverworldBattle = OverworldBattle.new()
	ob.id = "obattle_%d" % _next_obattle_seq
	_next_obattle_seq += 1
	ob.pos = terrain.clamp_to_passable((side_a_party.pos + side_b_party.pos) * 0.5)
	ob.started_hour = campaign_hours
	ob.max_rounds = int(rules.get("ai_battle_max_rounds", 8))
	ob.add_party(side_a_party.id, "a")
	ob.add_party(side_b_party.id, "b")
	ob.side_a_initial_troops = side_a_party.get_ready_troops() + side_a_party.get_living_heroes().size()
	ob.side_b_initial_troops = side_b_party.get_ready_troops() + side_b_party.get_living_heroes().size()
	ob.label_zh = "%s vs %s" % [side_a_party.name_zh, side_b_party.name_zh]

	side_a_party.active_battle_id = ob.id
	if side_a_party.kind == "lord":
		village_raids.cancel_lord(self, side_a_party.id)
		_set_lord_navigation_intent(side_a_party, "battle")
	else:
		side_a_party.ai_state = "battle"
	side_a_party.is_moving = false
	side_a_party.pos = terrain.clamp_to_passable(ob.pos + Vector2(-0.9, 0.0))

	side_b_party.active_battle_id = ob.id
	if side_b_party.kind == "lord":
		village_raids.cancel_lord(self, side_b_party.id)
	side_b_party.ai_state = "battle"
	side_b_party.is_moving = false
	side_b_party.pos = terrain.clamp_to_passable(ob.pos + Vector2(0.9, 0.0))

	overworld_battles.append(ob)
	armies.add_nearby_support(self, ob, side_a_party, "a")
	armies.add_nearby_support(self, ob, side_b_party, "b")
	if is_battle_spotted(ob) or side_a_party.kind == "caravan":
		_log_event("⚠ %s 与 %s 爆发激战！可右键前往助战。" % [side_a_party.name_zh, side_b_party.name_zh], "warn")
	return ob


func _join_party_to_overworld_battle(ob: OverworldBattle, party: CampaignParty, side: String) -> void:
	if ob == null or party == null or party.is_in_overworld_battle():
		return
	ob.add_party(party.id, side)
	party.active_battle_id = ob.id
	if party.kind == "lord":
		village_raids.cancel_lord(self, party.id)
		_set_lord_navigation_intent(party, "battle")
	else:
		party.ai_state = "battle"
	party.is_moving = false
	party.pos = terrain.clamp_to_passable(ob.pos + Vector2(-1.2 if side == "a" else 1.2, 0.7))
	if side == "a":
		ob.side_a_initial_troops += party.get_ready_troops() + party.get_living_heroes().size()
	else:
		ob.side_b_initial_troops += party.get_ready_troops() + party.get_living_heroes().size()
	if is_battle_spotted(ob):
		_log_event("战报：%s 驰援加入 %s 的战斗！" % [party.name_zh, ob.label_zh], "info")


func _step_overworld_battles(dh: float) -> void:
	var round_h: float = maxf(0.5, float(rules.get("ai_battle_round_hours", 3.0)))
	var player_safe: bool = (not resting_settlement_id.is_empty()) or (not pending_settlement_id.is_empty())

	for i in range(overworld_battles.size() - 1, -1, -1):
		var ob: OverworldBattle = overworld_battles[i]
		_prune_stale_battle_parties(ob)
		if ob.side_a_ids.is_empty() or ob.side_b_ids.is_empty():
			_finalize_overworld_battle(ob)
			continue

		# Check if player marched into this active battle (explicit target_battle_id ignores encounter_cooldown)
		if not player_safe:
			var is_ordered_ob: bool = (player.target_battle_id == ob.id)
			if is_ordered_ob or (player.encounter_cooldown <= 0.0 and sieges.can_interrupt_player_for_battle(self, ob)):
				var trigger_r: float = float(rules.get("ai_battle_join_radius", 4.4)) if is_ordered_ob else 2.5
				if _is_directly_reachable(player.pos, ob.pos, trigger_r):
					stop_player()
					waiting_in_camp = false
					pending_join_battle_id = ob.id
					return

		ob.elapsed_hours += dh
		ob.round_accum += dh
		var ended: bool = false
		while ob.round_accum >= round_h and not ended:
			ob.round_accum -= round_h
			ended = _tick_overworld_battle_round(ob)
		if ended:
			_finalize_overworld_battle(ob)


func _prune_stale_battle_parties(ob: OverworldBattle) -> void:
	for ai in range(ob.side_a_ids.size() - 1, -1, -1):
		var p: CampaignParty = get_ai_party(ob.side_a_ids[ai])
		if p == null or p.respawn_timer_hours > 0.001 or p.active_battle_id != ob.id:
			ob.side_a_ids.remove_at(ai)
	for bi in range(ob.side_b_ids.size() - 1, -1, -1):
		var p: CampaignParty = get_ai_party(ob.side_b_ids[bi])
		if p == null or p.respawn_timer_hours > 0.001 or p.active_battle_id != ob.id:
			ob.side_b_ids.remove_at(bi)


func _tick_overworld_battle_round(ob: OverworldBattle) -> bool:
	var str_a: float = _get_battle_side_strength(ob.side_a_ids)
	var str_b: float = _get_battle_side_strength(ob.side_b_ids)
	if str_a <= 0.01 or str_b <= 0.01:
		return true

	ob.rounds_fought += 1
	var roll_a: float = str_a * rng.randf_range(0.84, 1.16)
	var roll_b: float = str_b * rng.randf_range(0.84, 1.16)
	var total_r: float = maxf(1.0, roll_a + roll_b)

	# Disadvantaged side takes heavier casualties each skirmish round
	var loss_frac_a: float = clampf((roll_b / total_r) * 0.42, 0.06, 0.34)
	var loss_frac_b: float = clampf((roll_a / total_r) * 0.46, 0.08, 0.38)

	ob.side_a_casualties += _apply_overworld_round_losses(ob.side_a_ids, loss_frac_a, true)
	ob.side_b_casualties += _apply_overworld_round_losses(ob.side_b_ids, loss_frac_b, false)

	var rem_a: float = _get_battle_side_strength(ob.side_a_ids)
	var rem_b: float = _get_battle_side_strength(ob.side_b_ids)
	return rem_a <= 0.01 or rem_b <= 0.01 or ob.rounds_fought >= ob.max_rounds


func _apply_overworld_round_losses(party_ids: Array[String], loss_frac: float, allow_wounding: bool) -> int:
	var total_loss: int = 0
	for pid in party_ids:
		var p: CampaignParty = get_ai_party(pid)
		if p == null:
			continue
		var ready_n: int = p.get_ready_troops()
		if ready_n > 0:
			var want_loss: int = maxi(1, int(round(float(ready_n) * loss_frac)))
			want_loss = mini(want_loss, ready_n)
			for _k in range(want_loss):
				var uid: String = _pick_random_ready_unit_id(p)
				if uid.is_empty():
					break
				if allow_wounding and rng.randf() < 0.42:
					p.wound_troops(uid, 1)
				else:
					p.remove_troops(uid, 1, true)
				total_loss += 1
		else:
			# Troops exhausted -> heroes take direct battle attrition; KO'd heroes sit at hp_ratio=0
			# and receive a single apply_knockout() when the battle finalizes (prevents multi-round repeat KO).
			for h in p.heroes:
				if not h.alive or h.hp_ratio <= 0.05:
					continue
				h.hp_ratio = maxf(0.0, h.hp_ratio - rng.randf_range(0.32, 0.58))
				if h.hp_ratio <= 0.05:
					h.hp_ratio = 0.0
					if h.is_enemy_boss:
						h.alive = false
					total_loss += 1
	return total_loss


func _finalize_overworld_battle(ob: OverworldBattle) -> void:
	var str_a: float = _get_battle_side_strength(ob.side_a_ids)
	var str_b: float = _get_battle_side_strength(ob.side_b_ids)
	var a_wins: bool = (str_b <= 0.01 and str_a > 0.01) or (str_a >= str_b and str_a > 0.01)
	if str_a <= 0.01 and str_b <= 0.01:
		a_wins = ob.side_b_ids.is_empty()
	var spotted_now: bool = is_battle_spotted(ob)

	var side_a_parties: Array[CampaignParty] = []
	for aid in ob.side_a_ids:
		var pa: CampaignParty = get_ai_party(aid)
		if pa != null:
			pa.active_battle_id = ""
			side_a_parties.append(pa)

	var side_b_parties: Array[CampaignParty] = []
	for bid in ob.side_b_ids:
		var pb: CampaignParty = get_ai_party(bid)
		if pb != null:
			pb.active_battle_id = ""
			side_b_parties.append(pb)

	var names_a: PackedStringArray = PackedStringArray()
	for pa in side_a_parties:
		names_a.append(pa.name_zh)
	var names_b: PackedStringArray = PackedStringArray()
	for pb in side_b_parties:
		names_b.append(pb.name_zh)
	var label_a: String = "、".join(names_a) if not names_a.is_empty() else "王国部队"
	var label_b: String = "、".join(names_b) if not names_b.is_empty() else "盗匪"

	var winners: Array[CampaignParty] = side_a_parties if a_wins else side_b_parties
	var losers: Array[CampaignParty] = side_b_parties if a_wins else side_a_parties
	var label_w: String = label_a if a_wins else label_b
	var label_l: String = label_b if a_wins else label_a
	var lead_w: CampaignParty = winners[0] if not winners.is_empty() else null
	var is_war_battle: bool = false
	for pl in losers:
		if lead_w != null and pl.kind != "bandit" and diplomacy.is_at_war(lead_w.faction_id, pl.faction_id):
			is_war_battle = true
			_add_war_score_for_defeat(lead_w.faction_id, pl)
		if pl.kind == "bandit" or pl.kind == "militia":
			if lead_w != null and lead_w.kind == "lord":
				_loot_party_inventory(lead_w, pl, 0.55)
				var b_uid: String = pl.get_leader_unit_id(registry)
				if not b_uid.is_empty():
					lead_w.add_prisoners(b_uid, rng.randi_range(2, 5), 30)
			_remove_bandit_by_id(pl.id)
		else:
			var stolen: Array[Dictionary] = _finish_npc_battle_defeat(pl, lead_w)
			if pl.kind == "caravan" and (lead_w == null or lead_w.kind == "bandit"):
				var raided_txt: String = ""
				var st_s: String = _format_captured_items_zh(stolen, 3)
				if not st_s.is_empty():
					raided_txt = "（劫走 %s）" % st_s
				_log_event("⚠ 商道遇袭：%s 遭 %s 劫掠覆灭%s！" % [pl.name_zh, label_w, raided_txt], "danger")
			elif pl.kind == "lord" and not is_war_battle:
				_log_event("战报：%s 败于 %s 负伤退守领地重整军马！" % [pl.name_zh, label_w], "warn")
	for pw in winners:
		_finish_npc_battle_victory(pw, 4.5 if pw.kind == "bandit" else 5.0)
		if pw.kind == "lord":
			for st in pw.troops:
				st["xp"] = int(st.get("xp", 0)) + 45
			var lh: CampaignHero = pw.get_primary_lord_hero()
			if lh != null and lh.alive:
				lh.battles_fought += 1
				if lh.hp_ratio <= 0.05:
					lh.apply_knockout(hero_rules, rng, 0.0)
				else:
					lh.add_xp(45, hero_rules)
	if is_war_battle:
		var msg: String = "⚔ 战报：%s 击溃了 %s！" % [label_w, label_l]
		diplomacy.log_event(get_current_day(), msg, "warn")
		var involves_player_side: bool = not diplomacy.player_liege.is_empty() and (
			(lead_w != null and lead_w.faction_id == diplomacy.player_liege)
			or (not losers.is_empty() and losers[0].faction_id == diplomacy.player_liege))
		if spotted_now or involves_player_side:
			_log_event(msg, "good" if (lead_w != null and lead_w.faction_id == diplomacy.player_liege) else "warn")
	elif a_wins and spotted_now:
		_log_event("战报：%s 击溃了 %s！" % [label_a, label_b], "good")

	sieges.finish_overworld_relief(self, ob, "a" if a_wins else "b")
	_remove_overworld_battle_by_id(ob.id)
	if pending_join_battle_id == ob.id:
		pending_join_battle_id = ""
	if player != null and player.target_battle_id == ob.id:
		player.target_battle_id = ""


func _finish_npc_battle_victory(party: CampaignParty, bandit_cooldown: float = 5.0) -> void:
	if party.kind == "lord" and party.get_ready_troops() <= 0:
		_defeat_lord(party)
		return
	party.active_battle_id = ""
	match party.kind:
		"lord":
			crown.note_lord_victory(party)
			party.encounter_cooldown = 12.0
			_set_lord_navigation_intent(party, "patrol")
			party.ai_rethink_timer = 0.0
		"caravan":
			party.encounter_cooldown = 5.0
			_ensure_surviving_caravan_escort(party)
			party.ai_state = "trade"
		"bandit":
			party.encounter_cooldown = bandit_cooldown
			party.ai_state = "patrol"


func _finish_npc_battle_defeat(party: CampaignParty, victor: CampaignParty, hero_already_ko: bool = false) -> Array[Dictionary]:
	var stolen: Array[Dictionary] = []
	if party.kind == "caravan":
		if victor != null:
			var cap_n: int = mini(6, maxi(2, party.get_total_troops()))
			var g_uid: String = party.get_leader_unit_id(registry)
			victor.add_prisoners(g_uid, cap_n, 35)
			victor.loot_mult = minf(2.4, victor.loot_mult + 0.35)
			stolen = _loot_party_inventory(victor, party, 0.72)
		_defeat_caravan(party)
	elif party.kind == "lord":
		if victor != null:
			_loot_party_inventory(victor, party, 0.45)
			if victor.kind == "lord":
				var l_uid: String = party.get_leader_unit_id(registry)
				if not l_uid.is_empty():
					victor.add_prisoners(l_uid, rng.randi_range(4, 9), 30)
		_defeat_lord(party, hero_already_ko)
	return stolen


func _ensure_surviving_caravan_escort(caravan: CampaignParty) -> void:
	## Keeps a victorious/rescued caravan active & visible on the map with at least 1 wounded escort so it can limp to town.
	if caravan == null or caravan.kind != "caravan" or caravan.get_total_troops() > 0:
		return
	var g_uid: String = caravan.get_leader_unit_id(registry)
	if not g_uid.is_empty():
		caravan.add_troops(g_uid, 1, 1, 0)


func clear_lord_campaign_operations(lord_id: String) -> void:
	village_raids.cancel_lord(self, lord_id)
	sieges.detach_lord(self, lord_id)
	armies.detach_lord(self, lord_id)


func _defeat_lord(lord: CampaignParty, hero_already_ko: bool = false) -> void:
	if lord == null or lord.respawn_timer_hours > 0.001:
		return
	clear_lord_campaign_operations(lord.id)
	lord.active_battle_id = ""
	lord.troops.clear()
	lord.prisoners.clear()
	lord.is_moving = false
	_set_lord_navigation_intent(lord, "replenish")
	lord.respawn_timer_hours = float(rules.get("lord_respawn_hours", 60.0))
	var lh: CampaignHero = lord.get_primary_lord_hero()
	if lh != null and not hero_already_ko:
		lh.apply_knockout(hero_rules, rng, 0.0)
	var home_s: CampaignSettlement = get_settlement(lord.home_settlement_id)
	if home_s == null:
		home_s = _find_faction_town(lord.faction_id)
	if home_s != null:
		lord.pos = home_s.pos
		lord.target_pos = home_s.pos


func _defeat_caravan(caravan: CampaignParty) -> void:
	if caravan == null:
		return
	caravan.active_battle_id = ""
	caravan.troops.clear()
	caravan.inventory.clear()
	caravan.inventory_avg_cost.clear()
	caravan.is_moving = false
	if caravan.is_player_caravan():
		fief_economy.retire_caravan(self, caravan)
		return
	caravan.ai_state = "rest"
	caravan.respawn_timer_hours = float(rules.get("caravan_respawn_hours", 72.0))
	var home_s: CampaignSettlement = get_settlement(caravan.home_settlement_id)
	if home_s == null:
		home_s = _find_faction_town(caravan.faction_id)
	if home_s != null:
		caravan.pos = home_s.pos
		caravan.target_pos = home_s.pos


func _get_battle_side_strength(party_ids: Array[String]) -> float:
	var total: float = 0.0
	for pid in party_ids:
		var p: CampaignParty = get_ai_party(pid)
		if p == null or p.respawn_timer_hours > 0.001:
			continue
		for st in p.troops:
			var ready: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
			if ready <= 0:
				continue
			var udef: Dictionary = registry.get_unit(String(st.get("unit_id", "")))
			total += DataRegistry.estimate_troop_strength(udef, ready)
		for h in p.heroes:
			if h.alive and h.hp_ratio > 0.05:
				total += h.get_combat_strength(hero_rules)
	return total


func _pick_random_ready_unit_id(p: CampaignParty) -> String:
	var ready_uids: Array[String] = []
	for st in p.troops:
		var uid: String = String(st.get("unit_id", ""))
		if int(st.get("count", 0)) - int(st.get("wounded", 0)) > 0:
			ready_uids.append(uid)
	if ready_uids.is_empty():
		return ""
	return ready_uids[rng.randi_range(0, ready_uids.size() - 1)]


func _remove_overworld_battle_by_id(battle_id: String) -> void:
	for i in range(overworld_battles.size() - 1, -1, -1):
		if overworld_battles[i].id == battle_id:
			overworld_battles.remove_at(i)
			return


func _process_daily_tick(day_idx: int) -> void:
	var mods: Dictionary = get_player_modifiers()
	var camping: bool = waiting_in_camp or not sieges.get_player_siege(self).is_empty()

	# 1. Food consumption & Bannerlord food-variety morale update
	var food_need: float = player.get_daily_food_need(rules, mods, camping)
	var varieties_before: int = player.get_food_variety_count(item_catalog)
	var variety_bonus: float = player.get_food_morale_bonus(item_catalog, mods)
	var fed: bool = player.consume_food(food_need, item_catalog)
	var morale_cap: float = get_player_morale_cap(mods)
	var comp_rel: Dictionary = player.get_companion_relationship_summary()
	var comp_morale_delta: float = float(comp_rel.get("morale_delta", 0.0))
	if fed:
		var camp_morale_extra: float = float(mods.get("rest_morale_bonus", 0.0)) if waiting_in_camp else 0.0
		var target_morale: float = clampf(
			52.0 + variety_bonus * 1.9 + minf(12.0, float(player.renown) * 0.15) + float(mods.get("morale_target_bonus", 0.0)) + camp_morale_extra + comp_morale_delta,
			40.0,
			morale_cap
		)
		var step_m: float = 3.8 + (camp_morale_extra * 0.5)
		player.morale = clampf(move_toward(player.morale, target_morale, step_m), 0.0, morale_cap)
		# Learn-by-doing Steward XP for feeding a varied army
		if varieties_before >= 2:
			_grant_skill_xp_with_log(player.get_role_holder("quartermaster"), "steward", 3.5 + float(varieties_before) * 1.6)
		if player.morale >= 68.0 and player.get_total_troops() >= 8:
			_grant_party_skill_xp("leadership", 2.8)
	else:
		player.morale = _morale_after_penalty(11.0, 5.0)
		_log_event("⚠ 战团断粮！士气大跌，请尽快前往城镇市场购置军粮！", "danger")
		if player.morale <= 22.0 and player.get_total_troops() > 3:
			var deserted: String = _desert_one_troop()
			if not deserted.is_empty():
				_log_event("⚠ 饥饿难耐，1 名 %s 逃离了战团！" % deserted, "danger")

	# 2. Daily passive troop training from Drill skill (操练)
	var train_t12: float = float(mods.get("daily_train_xp_t12", 0.0))
	var train_t34: float = float(mods.get("daily_train_xp_t34", 0.0))
	if waiting_in_camp:
		var camp_tm: float = float(mods.get("camp_train_mult", 1.25))
		train_t12 *= camp_tm
		train_t34 *= camp_tm
	var total_drilled_xp: int = 0
	for st in player.troops:
		var uid: String = String(st.get("unit_id", ""))
		var udef: Dictionary = registry.get_unit(uid)
		var upgrades: Array = udef.get("upgrade_to", []) as Array
		if upgrades.is_empty():
			continue
		var tier: int = int(udef.get("tier", 1))
		var ready_n: int = maxi(0, int(st.get("count", 0)) - int(st.get("wounded", 0)))
		if ready_n <= 0:
			continue
		var xp_per_man: float = train_t12 if tier <= 2 else (train_t34 if tier <= 4 else 0.0)
		var add_tr_xp: int = int(floor(xp_per_man * float(ready_n)))
		if add_tr_xp > 0:
			st["xp"] = int(st.get("xp", 0)) + add_tr_xp
			total_drilled_xp += add_tr_xp
	if total_drilled_xp > 0:
		_grant_party_skill_xp("drill", clampf(2.0 + float(total_drilled_xp) * 0.025, 2.0, 12.0))

	# 3. Natural wounded recovery (regular troops + Romance Heroes; skipped when town inn handles healing, CMP-02)
	if resting_settlement_id.is_empty():
		var hero_heal_m: float = float(mods.get("hero_heal_mult", 1.0))
		var camp_hero_mult: float = (1.45 if waiting_in_camp else 1.0) * hero_heal_m
		var any_wounded_h: bool = false
		for h in player.heroes:
			if h.is_wounded() or h.hp_ratio < 0.999:
				any_wounded_h = true
			if h.tick_daily_recovery(camp_hero_mult):
				_log_event("%s 伤势痊愈，重新恢复了演义韧性！" % h.name_zh, "gold")

		if player.get_wounded_troops() > 0:
			var t_mult: float = float(mods.get("troop_heal_mult", 1.0))
			if waiting_in_camp:
				t_mult *= float(mods.get("camp_heal_mult", 1.0))
			var base_h: float = (3.0 + float(player.get_wounded_troops()) * 0.34) if waiting_in_camp else (1.2 + float(player.get_wounded_troops()) * 0.20)
			var healed: int = player.heal_wounded(maxi(1, int(round(base_h * t_mult))))
			if healed > 0:
				_grant_skill_xp_with_log(player.get_role_holder("surgeon"), "medicine", 2.5 + float(healed) * 1.4)
				_log_event("行军途中 %d 名伤员恢复战力。" % healed, "good")
		elif any_wounded_h:
			_grant_skill_xp_with_log(player.get_role_holder("surgeon"), "medicine", 3.0)

	if waiting_in_camp:
		_grant_skill_xp_with_log(player.get_role_holder("engineer"), "engineering", 3.2)

	# 4. Settlement daily restock (drifts market stocks back toward regional equilibrium) & tavern companion healing
	for s in settlements:
		s.restock_daily(registry, item_catalog, rng, rules)
		for tc in s.tavern_companions:
			tc.tick_daily_recovery(1.25)
		if s.kind == "town" and s.offered_bounty.is_empty():
			if active_bounty.is_empty() or String(active_bounty.get("issuer_settlement_id", "")) != s.id:
				s.offered_bounty = _generate_town_bounty(s)
	sieges.validate_player_camp(self)
	fief_economy.daily_tick(self)
	garrison.daily_tick(self, day_idx)
	sieges.daily_tick(self)

	# 5. Replenish roaming bandits gently, maintain real NPC supplies & heal active Lords/Caravans
	_replenish_bandits(false)
	for l in lords:
		if l.ai_state != "exile" and l.respawn_timer_hours <= 0.0 and not l.is_in_overworld_battle():
			l.consume_food(_get_lord_daily_food_need(l), item_catalog)
			if not armies.is_assigned(l.id) and not war_ai.has_mission(l.id) and _lord_needs_replenish(l):
				_set_lord_replenish_target(l)
			if l.get_wounded_troops() > 0:
				l.heal_wounded(maxi(1, int(ceil(float(l.get_wounded_troops()) * 0.35))))
			for lh in l.heroes:
				lh.tick_daily_recovery(1.1)
			# Gentle passive veteran progression for patrolling Lords
			for st in l.troops:
				st["xp"] = int(st.get("xp", 0)) + 18
			if l.has_any_upgradable_troops(registry, rules):
				_auto_upgrade_lord_troops(l, 2)
	for c in caravans:
		if c.ai_state != "exile" and c.respawn_timer_hours <= 0.0 and not c.is_in_overworld_battle():
			c.consume_food(c.get_daily_food_need(rules), item_catalog)
			if c.get_wounded_troops() > 0:
				c.heal_wounded(maxi(1, int(ceil(float(c.get_wounded_troops()) * 0.40))))
	for b in bandits:
		if b.is_active_on_map() and not b.is_in_overworld_battle():
			b.consume_food(b.get_daily_food_need(rules), item_catalog)
			# Bandits forage a local staple ration when completely dry so raiding bands stay active
			if b.get_total_food_rations(item_catalog) < 0.5:
				var forage_id: String = _pick_regional_food_id(b.faction_id)
				if not forage_id.is_empty():
					b.add_item(forage_id, 1)

	# 6. Weekly payroll check (every 7 days)
	var interval: int = maxi(1, int(rules.get("payroll_interval_days", 7)))
	if day_idx > 0 and (day_idx - last_payroll_day) >= interval:
		last_payroll_day = day_idx
		_process_weekly_payroll()

	# 7. Kingdom diplomacy (war / peace), captive lords, contracts, quests
	conquest.daily_tick(self)
	_process_kingdom_daily()
	armies.daily_tick(self)
	war_ai.daily_tick(self)
	village_raids.daily_tick(self)


func _process_weekly_payroll() -> void:
	armies.weekly_income(self)
	fief_economy.weekly_tick(self)
	_process_kingdom_payroll()
	garrison.record_weekly_payroll(self)
	var mods: Dictionary = get_player_modifiers()
	var wage: int = player.get_weekly_wage(registry, rules, mods) + garrison.player_weekly_wage(self)
	if wage <= 0:
		return
	var morale_cap: float = get_player_morale_cap(mods)
	if player.gold >= wage:
		player.gold -= wage
		player.morale = clampf(player.morale + float(mods.get("payroll_morale_bonus", 2.0)), 0.0, morale_cap)
		_grant_skill_xp_with_log(player.get_role_holder("quartermaster"), "steward", 5.0)
		_log_event("周薪发放日：支付了 %d 第纳尔军饷（剩余 %d 第纳尔）。" % [wage, player.gold], "gold")
	else:
		var paid: int = player.gold
		var shortfall: int = wage - paid
		player.gold = 0
		player.morale = _morale_after_penalty(15.0, 5.0)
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
# Hero Progression, Party Roles & Troop Upgrade Actions
# =========================================================================

func spend_hero_attribute_point(hero_id: String, attr_id: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	var h: CampaignHero = player.get_hero(hero_id)
	if h == null or not h.alive:
		return {"ok": false, "reason": "英雄不可用"}
	if not h.spend_attribute_point(attr_id, skill_rules):
		return {"ok": false, "reason": "可用属性点不足或已达上限"}
	var adef: Dictionary = SkillSystem.get_attribute_def(skill_data, attr_id)
	return {"ok": true, "hero_name_zh": h.name_zh, "attr_id": attr_id, "attr_name_zh": String(adef.get("name_zh", attr_id))}


func spend_hero_focus_point(hero_id: String, skill_id: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	var h: CampaignHero = player.get_hero(hero_id)
	if h == null or not h.alive:
		return {"ok": false, "reason": "英雄不可用"}
	if not h.spend_focus_point(skill_id, skill_rules):
		return {"ok": false, "reason": "可用专注点不足或该技能专注已满(5/5)"}
	return {"ok": true, "hero_name_zh": h.name_zh, "skill_id": skill_id, "skill_name_zh": SkillSystem.get_skill_name_zh(skill_data, skill_id)}


func select_hero_perk(hero_id: String, skill_id: String, tier: int, perk_id: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	var h: CampaignHero = player.get_hero(hero_id)
	if h == null or not h.alive:
		return {"ok": false, "reason": "英雄不可用"}
	if not h.select_perk(skill_id, tier, perk_id, skill_data):
		return {"ok": false, "reason": "未达到专精等级条件或该档位已选择"}
	return {"ok": true, "hero_name_zh": h.name_zh, "skill_id": skill_id, "tier": tier, "perk_id": perk_id}


func assign_party_role(role_id: String, hero_id: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	if not player.set_party_role(role_id, hero_id):
		return {"ok": false, "reason": "无效职务或英雄不可用"}
	var rdef: Dictionary = SkillSystem.get_party_role_def(skill_data, role_id)
	var holder: CampaignHero = player.get_role_holder(role_id)
	return {
		"ok": true,
		"role_id": role_id,
		"role_name_zh": String(rdef.get("name_zh", role_id)),
		"holder_name_zh": holder.name_zh if holder != null else "团长",
	}


func upgrade_player_troop(from_unit_id: String, to_unit_id: String, requested_count: int) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	var mods: Dictionary = get_player_modifiers()
	var res: Dictionary = player.upgrade_troop(
		from_unit_id, to_unit_id, requested_count, registry, rules, mods, get_max_battle_squads()
	)
	if bool(res.get("ok", false)):
		var up_n: int = int(res.get("upgraded", 0))
		_grant_party_skill_xp("drill", float(up_n) * 3.5)
	return res


func _grant_party_skill_xp(skill_id: String, raw_xp: float) -> void:
	## Awards learn-by-doing XP to the party leader AND the highest-skilled specialist companion (CMP-01).
	if player == null or raw_xp <= 0.0:
		return
	var leader: CampaignHero = player.get_player_hero()
	_grant_skill_xp_with_log(leader, skill_id, raw_xp)
	var living: Array[CampaignHero] = player.get_living_heroes()
	var cap: CampaignHero = SkillSystem._best_hero_for_skill(living, skill_id, leader)
	if cap != null and cap != leader:
		_grant_skill_xp_with_log(cap, skill_id, raw_xp)


func _grant_skill_xp_with_log(hero: CampaignHero, skill_id: String, raw_xp: float) -> Dictionary:
	if hero == null or not hero.alive or raw_xp <= 0.0:
		return {"effective_xp": 0.0, "skill_levels_gained": 0, "hero_levels_gained": 0}
	var res: Dictionary = hero.add_skill_xp(skill_id, raw_xp, skill_data, hero_rules)
	var sk_g: int = int(res.get("skill_levels_gained", 0))
	var h_g: int = int(res.get("hero_levels_gained", 0))
	if sk_g > 0:
		var sname: String = SkillSystem.get_skill_name_zh(skill_data, skill_id)
		var new_lv: int = hero.get_skill(skill_id)
		var perk_note: String = ""
		for t in SkillSystem.PERK_TIERS:
			if new_lv >= t and (new_lv - sk_g) < t:
				perk_note = "（已解锁 Lv.%d 专精，按 C 选择！）" % t
		_log_event("%s 的「%s」提升至 %d 级！%s" % [hero.name_zh, sname, new_lv, perk_note], "good")
	if h_g > 0:
		_log_event("%s 升至 Lv.%d！获得专注点%s（按 C 分配）！" % [
			hero.name_zh, hero.level,
			"与属性点" if hero.attribute_points > 0 else "",
		], "gold")
	return res


# =========================================================================
# Settlement Interactions (Village, Unified 3-Category Dynamic Market, Tavern, Bounty)
# =========================================================================

func get_settlement(settlement_id: String) -> CampaignSettlement:
	if settlement_by_id.has(settlement_id):
		return settlement_by_id[settlement_id] as CampaignSettlement
	return null


func transfer_settlement(settlement_id: String, new_faction: String, new_owner_lord_id: String = "", cause: String = "siege") -> Dictionary:
	var result: Dictionary = conquest.transfer_settlement(self, settlement_id, new_faction, new_owner_lord_id, cause)
	if bool(result["ok"]):
		crown.check_ending(self)
	return result


func get_settlement_owner_name(settlement: CampaignSettlement) -> String:
	return conquest.owner_name(self, settlement)


func rebuild_lord_index() -> void:
	lord_by_id.clear()
	for l in lords:
		if l != null and not l.id.is_empty():
			lord_by_id[l.id] = l


func rebuild_party_indexes() -> void:
	bandit_by_id.clear()
	for b in bandits:
		if b != null and not b.id.is_empty():
			bandit_by_id[b.id] = b
	rebuild_lord_index()
	caravan_by_id.clear()
	for c in caravans:
		if c != null and not c.id.is_empty():
			caravan_by_id[c.id] = c


func get_bandit(bandit_id: String) -> CampaignParty:
	if bandit_id.is_empty():
		return null
	if bandit_by_id.size() != bandits.size():
		bandit_by_id.clear()
		for b in bandits:
			if b != null and not b.id.is_empty():
				bandit_by_id[b.id] = b
	var cached: Variant = bandit_by_id.get(bandit_id, null)
	if cached is CampaignParty and (cached as CampaignParty).id == bandit_id:
		return cached as CampaignParty
	for b in bandits:
		if b.id == bandit_id:
			bandit_by_id[b.id] = b
			return b
	return null


func get_lord(lord_id: String) -> CampaignParty:
	if lord_id.is_empty():
		return null
	if lord_by_id.size() != lords.size():
		rebuild_lord_index()
	var cached: Variant = lord_by_id.get(lord_id, null)
	if cached is CampaignParty and (cached as CampaignParty).id == lord_id:
		return cached as CampaignParty
	for l in lords:
		if l.id == lord_id:
			rebuild_lord_index()
			return l
	return null


func get_caravan(caravan_id: String) -> CampaignParty:
	if caravan_id.is_empty():
		return null
	if caravan_by_id.size() != caravans.size():
		caravan_by_id.clear()
		for c in caravans:
			if c != null and not c.id.is_empty():
				caravan_by_id[c.id] = c
	var cached: Variant = caravan_by_id.get(caravan_id, null)
	if cached is CampaignParty and (cached as CampaignParty).id == caravan_id:
		return cached as CampaignParty
	for c in caravans:
		if c.id == caravan_id:
			caravan_by_id[c.id] = c
			return c
	return null


func get_ai_party(party_id: String) -> CampaignParty:
	if party_id.is_empty():
		return null
	var l: CampaignParty = get_lord(party_id)
	if l != null:
		return l
	var b: CampaignParty = get_bandit(party_id)
	if b != null:
		return b
	return get_caravan(party_id)


func get_overworld_battle(battle_id: String) -> OverworldBattle:
	for ob in overworld_battles:
		if ob.id == battle_id:
			return ob
	return null


func get_effective_village_recruit_cost(s: CampaignSettlement) -> int:
	var mods: Dictionary = get_player_modifiers()
	return maxi(6, int(round(float(s.recruit_cost) * float(mods.get("recruit_cost_mult", 1.0)))))


func recruit_from_village(settlement_id: String, requested_count: int) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "village":
		return {"ok": false, "reason": "无效村庄"}
	if is_settlement_raided(s):
		return {"ok": false, "reason": "村庄刚遭劫掠，青壮逃散，暂时无人应募"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对王国的村民不会为你效力"}
	if requested_count <= 0 or s.recruits_available <= 0:
		return {"ok": false, "reason": "当前没有可招募的乡勇"}

	var mods: Dictionary = get_player_modifiers()
	var cap: int = player.get_party_limit(rules, mods)
	var space: int = maxi(0, cap - player.get_total_troops())
	if space <= 0:
		return {"ok": false, "reason": "部队人数已达上限（%d/%d），提升声望、统御或管理可扩编" % [player.get_total_troops(), cap]}

	var cost_u: int = get_effective_village_recruit_cost(s)
	var afford: int = player.gold / cost_u
	if afford <= 0:
		return {"ok": false, "reason": "第纳尔不足（每人需要 %d）" % cost_u}

	var do_n: int = mini(requested_count, mini(s.recruits_available, mini(space, afford)))
	s.recruits_available -= do_n
	player.gold -= do_n * cost_u
	var start_xp: int = int(mods.get("recruit_start_xp", 0)) * do_n
	player.add_troops(s.recruits_unit_id, do_n, 0, start_xp)
	_grant_party_skill_xp("leadership", float(do_n) * 1.4)

	var udef: Dictionary = registry.get_unit(s.recruits_unit_id)
	var uname: String = String(udef.get("name_zh", s.recruits_unit_id))
	_log_event("在 %s 招募了 %d 名 %s（-%d 第纳尔）。" % [s.name_zh, do_n, uname, do_n * cost_u], "good")
	return {"ok": true, "recruited": do_n, "gold_spent": do_n * cost_u, "unit_name_zh": uname}


func buy_item_from_town(settlement_id: String, item_id: String, requested_count: int = 1) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇市场购买物资"}
	if requested_count <= 0:
		return {"ok": false, "reason": "购买数量无效"}
	var spec: Dictionary = item_catalog.get_item(item_id)
	if spec.is_empty():
		return {"ok": false, "reason": "未知物品"}
	var stock: int = s.get_market_stock(item_id)
	if stock <= 0:
		return {"ok": false, "reason": "该物资在当地已售罄"}

	var mods: Dictionary = get_player_modifiers()
	var bought: int = 0
	var total_cost: int = 0
	var base_p: float = float(spec.get("base_price", 30))
	var limit: int = mini(requested_count, stock)

	for _i in range(limit):
		var unit_p: int = s.get_item_buy_price(spec, item_catalog, mods, stock)
		if player.gold < unit_p:
			break
		player.gold -= unit_p
		total_cost += unit_p
		stock -= 1
		s.market_stock[item_id] = stock
		bought += 1

	if bought <= 0:
		var first_p: int = s.get_item_buy_price(spec, item_catalog, mods)
		return {"ok": false, "reason": "第纳尔不足（单价 %d）" % first_p}

	player.record_item_purchase(item_id, bought, total_cost, base_p)
	player.add_item(item_id, bought)

	var iname: String = String(spec.get("name_zh", item_id))
	_log_event("在 %s 购入 %d 份 %s（-%d 第纳尔）。" % [s.name_zh, bought, iname, total_cost], "info")
	return {"ok": true, "bought": bought, "gold_spent": total_cost, "item_name_zh": iname}


func sell_item_to_town(settlement_id: String, item_id: String, requested_count: int = 1) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇市场出售物资"}
	if requested_count <= 0:
		return {"ok": false, "reason": "出售数量无效"}
	var spec: Dictionary = item_catalog.get_item(item_id)
	if spec.is_empty():
		return {"ok": false, "reason": "未知物品"}
	var owned: int = player.get_item_count(item_id)
	if owned <= 0:
		return {"ok": false, "reason": "行囊中没有该物品"}

	var mods: Dictionary = get_player_modifiers()
	var stock: int = s.get_market_stock(item_id)
	var sold: int = mini(requested_count, owned)
	var total_earned: int = 0
	var base_p: float = float(spec.get("base_price", 30))
	var avg_cost: float = player.get_item_avg_cost(item_id, base_p)
	var profit_score: float = 0.0
	var total_profit: float = 0.0

	for _i in range(sold):
		var unit_p: int = s.get_item_sell_price(spec, item_catalog, mods, stock)
		total_earned += unit_p
		stock += 1
		s.market_stock[item_id] = stock
		var unit_profit: float = float(unit_p) - avg_cost
		if unit_profit > 0.0:
			total_profit += unit_profit
			profit_score += unit_profit * 0.35 + 1.8

	player.remove_item(item_id, sold)
	player.gold += total_earned
	if profit_score > 0.0:
		var cat: String = String(spec.get("category", "food"))
		var cat_mult: float = 1.35 if cat == "trade" else (1.10 if cat == "mount" else 0.85)
		var xp_mult: float = float(mods.get("trade_xp_mult", 1.0)) * cat_mult
		_grant_party_skill_xp("trade", profit_score * xp_mult)

	var iname: String = String(spec.get("name_zh", item_id))
	_log_event("在 %s 售出 %d 份 %s（+%d 第纳尔）。" % [s.name_zh, sold, iname, total_earned], "gold")
	return {"ok": true, "sold": sold, "gold_earned": total_earned, "profit": int(round(total_profit)), "item_name_zh": iname}


func buy_food_from_town(settlement_id: String, food_id: String, packs: int = 1) -> Dictionary:
	return buy_item_from_town(settlement_id, food_id, packs)


func ransom_all_prisoners_at_town(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇酒馆赎卖俘虏"}
	var p_total: int = player.get_total_prisoners()
	if p_total <= 0:
		return {"ok": false, "reason": "当前没有押解的俘虏"}

	var mods: Dictionary = get_player_modifiers()
	var gold_sum: int = player.get_total_prisoner_ransom(registry, rules, mods)
	player.prisoners.clear()
	player.gold += gold_sum
	_log_event("在 %s 将 %d 名俘虏交给赎金经纪人，获得 +%d 第纳尔。" % [s.name_zh, p_total, gold_sum], "gold")
	return {"ok": true, "prisoners_sold": p_total, "gold_earned": gold_sum}


func recruit_prisoner_troop(unit_id: String, requested_count: int = 1) -> Dictionary:
	## Mount & Blade 1 style prisoner recruitment: converts captured enemies (incl. outlaws) into warband troops.
	if player == null or requested_count <= 0:
		return {"ok": false, "reason": "无效的招降数量"}
	var stack_idx: int = -1
	for i in range(player.prisoners.size()):
		if String(player.prisoners[i].get("unit_id", "")) == unit_id:
			stack_idx = i
			break
	if stack_idx < 0:
		return {"ok": false, "reason": "俘虏队列中没有该兵种"}
	var avail: int = int(player.prisoners[stack_idx].get("count", 0))
	if avail <= 0:
		return {"ok": false, "reason": "该兵种俘虏数量不足"}
	var mods: Dictionary = get_player_modifiers()
	var cap: int = player.get_party_limit(rules, mods)
	var free_slots: int = maxi(0, cap - player.get_total_troops())
	if free_slots <= 0:
		return {"ok": false, "reason": "部队人数已达上限（%d/%d）" % [player.get_total_troops(), cap]}
	var actual: int = mini(requested_count, mini(avail, free_slots))
	var rem: int = avail - actual
	if rem <= 0:
		player.prisoners.remove_at(stack_idx)
	else:
		player.prisoners[stack_idx]["count"] = rem
	player.add_troops(unit_id, actual)
	var morale_hit: float = 2.0 * float(actual)
	# Recruiting never pushes morale below 10, but must not RAISE already-low morale either,
	# and respects the skill-boosted morale cap instead of a flat 100.
	player.morale = minf(_morale_after_penalty(morale_hit, 10.0), get_player_morale_cap(mods))
	var udef: Dictionary = registry.get_unit(unit_id)
	var uname: String = String(udef.get("name_zh", unit_id))
	_log_event("招降了 %d 名俘虏 %s 加入战团（士气 -%.0f）。" % [actual, uname, morale_hit], "info")
	return {"ok": true, "unit_id": unit_id, "recruited": actual, "morale_penalty": morale_hit}


func hire_tavern_mercenary(settlement_id: String, offer_index: int, count: int) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇酒馆雇佣佣兵"}
	if count <= 0:
		return {"ok": false, "reason": "雇佣数量无效"}
	if offer_index < 0 or offer_index >= s.tavern_mercenaries.size():
		return {"ok": false, "reason": "佣兵名额已失效"}

	var mods: Dictionary = get_player_modifiers()
	var offer: Dictionary = s.tavern_mercenaries[offer_index]
	var avail: int = int(offer.get("count", 0))
	var cost_u: int = maxi(10, int(round(float(offer.get("cost_per_unit", 65)) * float(mods.get("recruit_cost_mult", 1.0)))))
	var space: int = maxi(0, player.get_party_limit(rules, mods) - player.get_total_troops())
	if space <= 0:
		return {"ok": false, "reason": "部队人数已达上限"}
	var do_n: int = mini(count, mini(avail, mini(space, player.gold / cost_u)))
	if do_n <= 0:
		return {"ok": false, "reason": "第纳尔不足（每人 %d）" % cost_u}

	var uid: String = String(offer.get("unit_id", ""))
	player.gold -= do_n * cost_u
	var start_xp: int = int(mods.get("recruit_start_xp", 0)) * do_n
	player.add_troops(uid, do_n, 0, start_xp)
	offer["count"] = avail - do_n
	if int(offer["count"]) <= 0:
		s.tavern_mercenaries.remove_at(offer_index)
	else:
		s.tavern_mercenaries[offer_index] = offer

	_grant_party_skill_xp("leadership", float(do_n) * 2.0)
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
	if player.battle_heroes_pref.size() < get_max_deployed_heroes() and not player.battle_heroes_pref.has(h.id):
		player.battle_heroes_pref.append(h.id)
	_log_event("%s（%s，Lv.%d）在 %s 酒馆加入了战团（-%d 第纳尔）！可按 C 任命为斥候/军需官/医官/工程师。" % [
		h.name_zh, h.title_zh, h.level, s.name_zh, h.hire_cost
	], "gold")
	if not h.ally_id.is_empty():
		var ally_h: CampaignHero = player.get_hero(h.ally_id)
		if ally_h != null and ally_h.alive:
			_log_event("同伴契合：%s 与 %s 志同道合，营地士气目标 +3！" % [h.name_zh, ally_h.name_zh], "good")
	if not h.rival_id.is_empty():
		var rival_h: CampaignHero = player.get_hero(h.rival_id)
		if rival_h != null and rival_h.alive:
			_log_event("同伴摩擦：%s 与 %s 立场宿怨已久，同营共处令士气目标 -3.5。" % [h.name_zh, rival_h.name_zh], "warn")
	return {"ok": true, "hero_name_zh": h.name_zh, "gold_spent": h.hire_cost}


func dismiss_companion(hero_id: String) -> Dictionary:
	for i in range(player.heroes.size()):
		var h: CampaignHero = player.heroes[i]
		if h.id != hero_id:
			continue
		if h.is_player:
			return {"ok": false, "reason": "无法解雇主角本人"}
		player.heroes.remove_at(i)
		player.clear_roles_for_hero(hero_id)
		player.battle_heroes_pref.erase(hero_id)
		if player.battle_commander_hero_id == hero_id:
			var ph: CampaignHero = player.get_player_hero()
			player.battle_commander_hero_id = ph.id if ph != null else ""
		if h.alive:
			var home_town: CampaignSettlement = get_settlement(h.home_town_id) if not h.home_town_id.is_empty() else null
			if home_town == null or home_town.kind != "town":
				home_town = _find_faction_town(h.faction_id)
			if home_town != null:
				home_town.tavern_companions.append(h)
		_log_event("已与同伴 %s 分道扬镳。" % h.name_zh, "info")
		return {"ok": true, "hero_name_zh": h.name_zh}
	return {"ok": false, "reason": "未找到该同伴"}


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

	var mods: Dictionary = get_player_modifiers()
	var reward_g: int = int(round(float(active_bounty.get("reward_gold", 300)) * float(mods.get("bounty_gold_mult", 1.0))))
	var reward_r: int = int(round(float(active_bounty.get("reward_renown", 12)) * float(mods.get("renown_gain_mult", 1.0))))
	var morale_cap: float = get_player_morale_cap(mods)
	player.gold += reward_g
	player.renown += reward_r
	player.morale = clampf(player.morale + 5.0, 0.0, morale_cap)
	_grant_party_skill_xp("leadership", 12.0)

	var issuer_name: String = String(active_bounty.get("issuer_name_zh", "城镇"))
	active_bounty.clear()

	var s: CampaignSettlement = get_settlement(settlement_id)
	if s != null:
		s.offered_bounty = _generate_town_bounty(s)
	_log_event("完成 %s 悬赏令！获得 +%d 第纳尔，+%d 声望！" % [issuer_name, reward_g, reward_r], "gold")
	return {"ok": true, "gold_earned": reward_g, "renown_earned": reward_r}


func abandon_bounty() -> Dictionary:
	## Allows the player to drop an active regional bounty so they are never locked out of local bounties (UX-06).
	if active_bounty.is_empty():
		return {"ok": false, "reason": "当前无正在执行的悬赏令"}
	var issuer_id: String = String(active_bounty.get("issuer_settlement_id", ""))
	var issuer_name: String = String(active_bounty.get("issuer_name_zh", "城镇"))
	active_bounty.clear()
	var s: CampaignSettlement = get_settlement(issuer_id)
	if s != null and s.kind == "town" and s.offered_bounty.is_empty():
		s.offered_bounty = _generate_town_bounty(s)
	_log_event("已放弃 %s 的清剿悬赏令。" % issuer_name, "warn")
	return {"ok": true, "issuer_name_zh": issuer_name}


# =========================================================================
# Encounter, Free Battle Grouping & Tactical Battle Bridge
# =========================================================================

func get_encounter_terrain_preview(at_pos_override: Variant = null) -> Dictionary:
	if at_pos_override is Vector2:
		var p: Vector2 = at_pos_override as Vector2
		return terrain.get_terrain_features(p.x, p.y)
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


func get_retreat_preview(bandit_id: String) -> Dictionary:
	## What a retreat from this encounter would look like (UI preview + the roll in attempt_retreat_from_encounter).
	## Keys: pursuit (enemy gives chase), chance (0..1), faster (we out-run them), caught (already failed once),
	## helpless (nothing fit to fight), rearguard_n / can_rearguard (troops a rearguard would cost).
	var b: CampaignParty = get_ai_party(bandit_id)
	if b == null or player == null:
		return {"pursuit": false, "chance": 1.0, "faster": true, "caught": false, "helpless": false, "rearguard_n": 0, "can_rearguard": false}
	var rr: Dictionary = rules.get("retreat", {}) as Dictionary
	var mods: Dictionary = get_player_modifiers()
	var feat: Dictionary = terrain.get_terrain_features(player.pos.x, player.pos.y)
	var p_spd: float = player.get_map_speed(registry, float(feat["move_speed_mult"]), item_catalog, mods, feat) + float(mods.get("retreat_escape_bonus", 0.0))
	var b_spd: float = maxf(0.1, b.get_map_speed(registry, float(feat["move_speed_mult"])))
	var p_str: float = player.get_combat_strength(registry, hero_rules)
	var b_str: float = b.get_combat_strength(registry, hero_rules)
	var pursuit: bool = b_str >= p_str * float(rr.get("no_pursuit_strength_ratio", 0.7)) and b.kind != "militia"
	var men: int = player.get_ready_troops() + player.get_living_heroes().size()
	var chance: float = float(rr.get("base_chance", 0.5)) 		+ (p_spd / b_spd - 1.0) * float(rr.get("speed_weight", 1.6)) 		+ float(feat.get("forest_density", 0.0)) * float(rr.get("forest_bonus", 0.25)) 		- float(men) / 10.0 * float(rr.get("size_penalty_per_10", 0.03))
	chance = clampf(chance, float(rr.get("min_chance", 0.12)), float(rr.get("max_chance", 0.95)))
	if not pursuit:
		chance = 1.0
	var enemy_men: int = b.get_total_troops() + b.get_living_heroes().size()
	var rg_n: int = maxi(int(rr.get("rearguard_min", 2)), int(ceil(float(enemy_men) * float(rr.get("rearguard_ratio", 0.25)))))
	var ready: int = player.get_ready_troops()
	# No healthy soldiers: heroes alone cannot hold a line, so the warband scatters instead of being caught.
	var helpless: bool = ready <= 0
	return {
		"pursuit": pursuit,
		"chance": chance,
		"faster": p_spd >= b_spd,
		"caught": retreat_failed_bandit_id == bandit_id,
		"helpless": helpless,
		"rearguard_n": mini(rg_n, ready),
		"can_rearguard": ready > 0,
	}


func attempt_retreat_from_encounter(bandit_id: String) -> Dictionary:
	## One retreat attempt per encounter. On failure the encounter stays pending (the enemy caught up):
	## the player must fight or leave a rearguard (retreat_with_rearguard).
	if village_raids.decline(self, bandit_id):
		return {"ok": true, "cost_gold": 0}
	var b: CampaignParty = get_ai_party(bandit_id)
	if b == null:
		pending_encounter_bandit_id = ""
		retreat_failed_bandit_id = ""
		return {"ok": true, "cost_gold": 0}
	var pv: Dictionary = get_retreat_preview(bandit_id)
	var rr: Dictionary = rules.get("retreat", {}) as Dictionary
	if bool(pv["caught"]) and not bool(pv["helpless"]):
		pending_encounter_bandit_id = bandit_id
		return {"ok": false, "caught": true, "reason": "已被敌军咬住，无法再次撤退"}

	if bool(pv["helpless"]):
		# Nothing fit to fight: scatter and abandon baggage rather than surrender.
		var g_loss: int = int(round(float(player.gold) * float(rr.get("helpless_gold_loss_ratio", 0.2))))
		player.gold -= g_loss
		var lost: Array[Dictionary] = _loot_party_inventory(b, player, float(rr.get("helpless_item_loss_prob", 0.35)), 1, true)
		player.morale = _morale_after_penalty(6.0, 10.0)
		_break_away_from(b)
		_log_event("战团无力迎战，丢下辎重四散突围（-%d 第纳尔%s）。" % [g_loss, ("，失落 %s" % _format_captured_items_zh(lost, 3)) if not lost.is_empty() else ""], "danger")
		return {"ok": true, "cost_gold": g_loss, "helpless": true}

	if bool(pv["pursuit"]) and rng.randf() >= float(pv["chance"]):
		retreat_failed_bandit_id = bandit_id
		pending_encounter_bandit_id = bandit_id
		player.morale = _morale_after_penalty(2.0, 10.0)
		_log_event("撤退失败！%s 紧追不舍，已咬住我军后队。" % b.name_zh, "danger")
		return {"ok": false, "caught": true, "chance": float(pv["chance"]), "reason": "撤退失败，被敌军追上"}

	var toll: int = 0
	if not bool(pv["pursuit"]):
		_log_event("%s 自知不敌，未敢追击，战团从容离开。" % b.name_zh, "info")
	elif not bool(pv["faster"]):
		toll = mini(player.gold, int(rr.get("slower_toll_gold", 35)))
		player.gold -= toll
		player.morale = _morale_after_penalty(4.0, 10.0)
		_log_event("舍弃部分辎重（-%d 第纳尔）摆脱了 %s 的追击。" % [toll, b.name_zh], "warn")
	else:
		player.morale = _morale_after_penalty(1.5, 10.0)
		_grant_skill_xp_with_log(player.get_role_holder("scout"), "scouting", 4.0)
		_log_event("凭借更高机动成功甩开了 %s。" % b.name_zh, "info")
	_break_away_from(b)
	return {"ok": true, "cost_gold": toll}


func retreat_with_rearguard(bandit_id: String) -> Dictionary:
	## Leave the cheapest ready troops behind to hold the enemy (they are captured) so the rest escape for sure.
	var b: CampaignParty = get_ai_party(bandit_id)
	if b == null:
		pending_encounter_bandit_id = ""
		retreat_failed_bandit_id = ""
		return {"ok": true, "lost": 0}
	var pv: Dictionary = get_retreat_preview(bandit_id)
	if not bool(pv["can_rearguard"]):
		return {"ok": false, "reason": "没有可以断后的健康士兵"}
	var need: int = int(pv["rearguard_n"])
	# Cheapest first: lowest tier, then lowest wage
	var order: Array[Dictionary] = []
	for st in player.troops:
		var uid: String = String(st.get("unit_id", ""))
		var ready_n: int = player.get_ready_count_for(uid)
		if ready_n <= 0:
			continue
		var udef: Dictionary = registry.get_unit(uid)
		order.append({"uid": uid, "ready": ready_n, "key": int(udef.get("tier", 1)) * 1000 + CampaignParty.get_unit_weekly_wage(udef, rules)})
	order.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["key"]) < int(y["key"]))
	var lost: int = 0
	var parts: PackedStringArray = PackedStringArray()
	for o in order:
		if lost >= need:
			break
		var uid2: String = String(o["uid"])
		var take: int = mini(int(o["ready"]), need - lost)
		var removed: int = player.remove_troops(uid2, take, true)
		if removed > 0:
			b.add_prisoners(uid2, removed, 40)
			lost += removed
			parts.append("%s ×%d" % [String(registry.get_unit(uid2).get("name_zh", uid2)), removed])
	var rr: Dictionary = rules.get("retreat", {}) as Dictionary
	player.morale = _morale_after_penalty(float(rr.get("rearguard_morale_penalty", 6.0)), 5.0)
	_break_away_from(b)
	_log_event("留下 %s 断后，主力脱离了 %s 的追击（断后者被俘）。" % ["、".join(parts), b.name_zh], "warn")
	return {"ok": true, "lost": lost}


func _break_away_from(b: CampaignParty) -> void:
	sieges.finish_relief(self, b.id, false)
	pending_encounter_bandit_id = ""
	retreat_failed_bandit_id = ""
	_aggression_applied_for = ""
	intercept_target_id = ""
	if b.kind == "militia":
		_remove_bandit_by_id(b.id) # raid called off: the levy goes home
		player.encounter_cooldown = 2.0
		stop_player()
		return
	var away: Vector2 = (player.pos - b.pos).normalized() if player.pos.distance_to(b.pos) > 0.05 else Vector2(0.0, 1.0)
	player.pos = _step_safely_from(player.pos, away, 3.8)
	b.pos = _step_safely_from(b.pos, -away, 2.5)
	player.encounter_cooldown = 3.8
	b.encounter_cooldown = 4.2
	stop_player()


func _prepare_player_battle_entries(
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String],
	commander_hero_id_raw: String,
	use_explicit_heroes: bool,
	battle_bonuses: Dictionary
) -> Dictionary:
	var max_sq: int = get_max_battle_squads()
	var max_h: int = get_max_deployed_heroes()
	var valid_p_groups: Array[Dictionary] = player.validate_battle_groups(player_groups_raw, registry, max_sq)
	if valid_p_groups.is_empty() and player_groups_raw.is_empty() and not use_explicit_heroes:
		valid_p_groups = player.build_default_battle_groups(registry, max_sq)

	var hero_sel: Dictionary
	if use_explicit_heroes or not deployed_hero_ids_raw.is_empty():
		hero_sel = player.validate_deployed_heroes(deployed_hero_ids_raw, commander_hero_id_raw, max_h)
	else:
		hero_sel = get_initial_battle_heroes_for_player()

	var valid_hero_ids: Array[String] = hero_sel["hero_ids"] as Array[String]
	var cmd_hero_id: String = String(hero_sel["commander_id"])

	if valid_p_groups.is_empty() and valid_hero_ids.is_empty():
		return {}

	player.battle_groups_pref = valid_p_groups.duplicate(true)
	player.battle_heroes_pref = valid_hero_ids.duplicate()
	player.battle_commander_hero_id = cmd_hero_id

	var team0_entries: Array[Dictionary] = []
	var extra_aura: float = float(battle_bonuses.get("commander_aura_add", 0.0))
	for hid in valid_hero_ids:
		var h: CampaignHero = player.get_hero(hid)
		if h == null or not h.alive:
			continue
		var h_udef: Dictionary = h.to_battle_unit_def(registry, hero_rules, extra_aura)
		var start_hp_r: float = h.get_deploy_start_hp_ratio(hero_rules)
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
	var has_hero_cmd: bool = not cmd_hero_id.is_empty()
	for gi in range(valid_p_groups.size()):
		var reg_entry: Dictionary = valid_p_groups[gi].duplicate(true)
		reg_entry["is_commander"] = (not has_hero_cmd and gi == 0)
		team0_entries.append(reg_entry)

	return {
		"groups": valid_p_groups,
		"hero_ids": valid_hero_ids,
		"commander_id": cmd_hero_id,
		"entries": team0_entries,
	}


func prepare_encounter_battle(
	bandit_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	var b: CampaignParty = get_ai_party(bandit_id)
	if b == null or player == null or not b.is_active_on_map():
		return null
	var mods: Dictionary = get_player_modifiers()
	var battle_bonuses: Dictionary = mods.get("battle_bonuses", {}) as Dictionary
	var player_entries: Dictionary = _prepare_player_battle_entries(
		player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes, battle_bonuses
	)
	if player_entries.is_empty():
		return null
	var valid_p_groups: Array[Dictionary] = player_entries["groups"] as Array[Dictionary]
	var valid_hero_ids: Array[String] = player_entries["hero_ids"] as Array[String]
	var cmd_hero_id: String = String(player_entries["commander_id"])
	var team0_entries: Array[Dictionary] = player_entries["entries"] as Array[Dictionary]

	var enemy_groups: Array[Dictionary] = b.build_default_battle_groups(registry, 6)
	var team1_entries: Array[Dictionary] = []
	for bh in b.heroes:
		if not bh.alive or bh.hp_ratio <= 0.05:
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
	var enemy_support: Array[CampaignParty] = []
	if armies.army_for_party(b.id) != armies.get_player_army(self):
		enemy_support = armies.nearby_lords(self, b, b.pos)
	if not enemy_support.is_empty():
		enemy_support.push_front(b)
		team1_entries = armies.build_entries(self, enemy_support, get_max_battle_squads(), false)
	if team1_entries.is_empty():
		return null

	if _aggression_applied_for != b.id:
		_aggression_applied_for = b.id
		_on_player_attacked_party(b)

	var ally_support: Array[CampaignParty] = armies.nearby_lords(self, player, player.pos)
	if not ally_support.is_empty():
		armies.reserve_player_slots(self, team0_entries, ally_support.size())
		team0_entries.append_array(armies.build_entries(self, ally_support, get_max_battle_squads() - armies.regular_squads(team0_entries), true))

	var defense: CampaignSettlement = village_raids.defense_village(self, b.id)
	var params: BattleSceneParams = terrain.build_battle_scene_params(player.pos, b.ai_tier)
	if defense != null:
		params = BattleSceneParams.create_for_settlement(defense, terrain)
		params.village_attacker_team = 1
		params.team1_ai_tier = b.ai_tier
		for militia: Dictionary in build_village_militia(defense).build_default_battle_groups(registry):
			militia["is_allied_ai"] = true
			militia["owner_party_id"] = defense.id
			team0_entries.append(militia)
	if b.kind == "militia":
		var village: CampaignSettlement = get_settlement(b.home_settlement_id)
		if village != null:
			params = BattleSceneParams.create_for_settlement(village, terrain)
			params.team1_ai_tier = b.ai_tier
	_apply_commander_ai_takeover_to_params(params, cmd_hero_id)
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		registry,
		params,
		player.faction_id,
		team0_entries,
		b.faction_id,
		team1_entries,
		false
	)
	setup.team_modifiers[0] = battle_bonuses.duplicate(true)
	apply_player_battle_colors(setup)
	setup.team_display_names = {
		0: player.name_zh,
		1: b.name_zh,
	}
	_apply_battle_size_and_reinforcements(setup, false)

	active_battle_context = {
		"mode": "encounter",
		"army_battle": not ally_support.is_empty() or not enemy_support.is_empty(),
		"army_field_enemy": not enemy_support.is_empty(),
		"bandit_id": b.id,
		"village_defense": defense != null,
		"bandit_name_zh": b.name_zh,
		"bandit_template_id": b.template_id,
		"bandit_region_faction": b.faction_id,
		"bandit_loot_mult": b.loot_mult,
		"bandit_strength": b.get_combat_strength(registry, hero_rules),
		"enemy_kind": b.kind,
		"player_strength": player.get_combat_strength(registry, hero_rules),
		"player_groups": valid_p_groups.duplicate(true),
		"player_heroes": valid_hero_ids.duplicate(),
		"commander_hero_id": cmd_hero_id,
		"enemy_groups": enemy_groups.duplicate(true),
		"biome": params.biome,
	}
	return setup


func get_commander_ai_takeover_info(commander_hero_id: String = "", strict_deployed: bool = false) -> Dictionary:
	## Computes the Battle AI takeover unlock tier for the chosen battle commander's Tactics skill.
	## Data-driven thresholds live in data/skills.json (default: 25->T2, 50->T3, 75->T4, 90->T5).
	var cmd_hero: CampaignHero = null
	if player != null:
		if not commander_hero_id.is_empty():
			var h_req: CampaignHero = player.get_hero(commander_hero_id)
			if h_req != null and h_req.alive:
				cmd_hero = h_req
		elif not strict_deployed:
			if not player.battle_commander_hero_id.is_empty():
				var h_pref: CampaignHero = player.get_hero(player.battle_commander_hero_id)
				if h_pref != null and h_pref.alive:
					cmd_hero = h_pref
			if cmd_hero == null:
				var h_pl: CampaignHero = player.get_player_hero()
				if h_pl != null and h_pl.alive:
					cmd_hero = h_pl

	var tactics_lv: int = cmd_hero.get_skill("tactics") if cmd_hero != null else 0
	var info: Dictionary = SkillSystem.get_ai_takeover_unlock_info(tactics_lv, skill_rules)
	var tier: int = int(info.get("tier", 0))
	var min_req: int = int(info.get("min_unlock_level", 25))
	var next_tier: int = int(info.get("next_tier", 0))
	var next_req: int = int(info.get("next_req_level", 0))
	var tutorial_override: bool = false
	if is_tutorial_campaign and tier == 0:
		tier = 2
		tutorial_override = true
		info["tier"] = tier
		info["unlocked"] = true

	var tier_label: String = ""
	if tier > 0 and registry != null:
		var prof: Dictionary = registry.get_ai_profile_by_tier(tier)
		tier_label = String(prof.get("name_zh", "T%d" % tier))
	elif tier > 0:
		tier_label = "T%d" % tier

	var next_tier_label: String = ""
	if next_tier > 0 and registry != null:
		var nprof: Dictionary = registry.get_ai_profile_by_tier(next_tier)
		next_tier_label = String(nprof.get("name_zh", "T%d" % next_tier))
	elif next_tier > 0:
		next_tier_label = "T%d" % next_tier

	var cmd_name: String = cmd_hero.name_zh if cmd_hero != null else ""
	var lock_reason: String = ""
	var summary: String = ""
	if tier <= 0:
		if cmd_hero == null:
			lock_reason = "本场未派出战场主帅（需派出战术 ≥ Lv.%d 的主帅解锁）" % min_req
			summary = "未派主帅 · AI接管：未解锁（需战术 Lv.%d）" % min_req
		else:
			lock_reason = "主帅「%s」战术 Lv.%d，需达到 Lv.%d 解锁战场 AI 接管" % [cmd_name, tactics_lv, min_req]
			summary = "主帅「%s」战术 Lv.%d · AI接管：未解锁（需 Lv.%d）" % [cmd_name, tactics_lv, min_req]
	elif tutorial_override:
		summary = "新手演练临时开放 AI接管：%s（正式战役需主帅战术 Lv.%d 解锁）" % [tier_label, min_req]
	else:
		var next_s: String = ("（Lv.%d 升至 %s）" % [next_req, next_tier_label]) if next_tier > 0 else "（已满级）"
		summary = "主帅「%s」战术 Lv.%d · AI接管：%s%s" % [cmd_name, tactics_lv, tier_label, next_s]

	info["commander_name_zh"] = cmd_name
	info["tier_label_zh"] = tier_label
	info["next_tier_label_zh"] = next_tier_label
	info["lock_reason_zh"] = lock_reason
	info["summary_zh"] = summary
	info["tutorial_override"] = tutorial_override
	return info


func _apply_commander_ai_takeover_to_params(params: BattleSceneParams, cmd_hero_id: String) -> void:
	if params == null:
		return
	var info: Dictionary = get_commander_ai_takeover_info(cmd_hero_id, true)
	params.team0_ai_takeover_tier = clampi(int(info.get("tier", 0)), 0, 5)
	params.team0_ai_lock_reason_zh = String(info.get("lock_reason_zh", ""))
	params.team0_ai_commander_hint_zh = String(info.get("summary_zh", ""))


func prepare_join_battle(
	battle_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	## Prepares a 3D tactical battle (or auto-resolve setup) where the player intervenes on Side A
	## alongside active Allied Lords / Caravans against Side B Bandits.
	var ob: OverworldBattle = get_overworld_battle(battle_id)
	if ob == null or player == null:
		return null
	_prune_stale_battle_parties(ob)
	if ob.side_a_ids.is_empty() or ob.side_b_ids.is_empty():
		return null
	# Which side does the player fight on? (kingdom wars can put the player's friends on side B)
	var join_info: Dictionary = get_join_side_info(ob)
	var my_side: String = String(join_info.get("side", ""))
	if my_side.is_empty():
		my_side = join_side_override if (join_side_override == "a" or join_side_override == "b") else ""
	if my_side.is_empty():
		if not bool(join_info.get("can_join", true)):
			return null
		my_side = "a"
	var my_ids: Array[String] = ob.side_a_ids if my_side == "a" else ob.side_b_ids
	var foe_ids: Array[String] = ob.side_b_ids if my_side == "a" else ob.side_a_ids

	var mods: Dictionary = get_player_modifiers()
	var battle_bonuses: Dictionary = mods.get("battle_bonuses", {}) as Dictionary
	var player_entries: Dictionary = _prepare_player_battle_entries(
		player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes, battle_bonuses
	)
	if player_entries.is_empty():
		return null
	var has_deployable_foe: bool = false
	for bid_chk in foe_ids:
		var en_chk: CampaignParty = get_ai_party(bid_chk)
		if en_chk == null or not en_chk.is_active_on_map():
			continue
		if en_chk.get_ready_troops() > 0:
			has_deployable_foe = true
			break
		for eh_chk in en_chk.heroes:
			if eh_chk.alive and eh_chk.hp_ratio > 0.05:
				has_deployable_foe = true
				break
		if has_deployable_foe:
			break
	if not has_deployable_foe:
		return null
	if _aggression_applied_for != ob.id:
		_aggression_applied_for = ob.id
		var hit_factions: Dictionary = {}
		for fid_p in foe_ids:
			var fp: CampaignParty = get_ai_party(fid_p)
			if fp != null and not hit_factions.has(fp.faction_id):
				hit_factions[fp.faction_id] = true
				_on_player_attacked_party(fp)
	var valid_p_groups: Array[Dictionary] = player_entries["groups"] as Array[Dictionary]
	var valid_hero_ids: Array[String] = player_entries["hero_ids"] as Array[String]
	var cmd_hero_id: String = String(player_entries["commander_id"])
	var team0_entries: Array[Dictionary] = player_entries["entries"] as Array[Dictionary]
	# Player entries stay first to preserve hotkeys [1]..[N].
	for entry in team0_entries:
		entry["is_allied_ai"] = false
		entry["owner_party_id"] = "player"
	armies.add_nearby_support(self, ob, player, my_side)
	var army_battle: bool = armies.contains_members(my_ids) or armies.contains_members(foe_ids)
	var army_allies: Array[CampaignParty] = []
	var army_enemies: Array[CampaignParty] = []

	# Team 0 Allies (AI-controlled): Side A Lords / Caravans
	var ally_ids: Array[String] = []
	var ally_names: PackedStringArray = PackedStringArray()
	var ally_faction_id: String = ""
	var ally_factions: Dictionary = {} # faction_id -> {"has_caravan": bool, "has_lord": bool}
	var has_caravan_ally: bool = false
	var has_lord_ally: bool = false
	var ally_strength: float = 0.0
	var ally_squad_budget: int = 5
	for aid in my_ids:
		var ally: CampaignParty = get_ai_party(aid)
		if ally == null or not ally.is_active_on_map():
			continue
		ally_ids.append(ally.id)
		ally_names.append(ally.name_zh)
		if ally_faction_id.is_empty():
			ally_faction_id = ally.faction_id
		if not ally_factions.has(ally.faction_id):
			ally_factions[ally.faction_id] = {"has_caravan": false, "has_lord": false}
		var af_rec: Dictionary = ally_factions[ally.faction_id] as Dictionary
		if ally.kind == "caravan":
			has_caravan_ally = true
			af_rec["has_caravan"] = true
		elif ally.kind == "lord":
			has_lord_ally = true
			af_rec["has_lord"] = true
		ally_factions[ally.faction_id] = af_rec
		ally_strength += ally.get_combat_strength(registry, hero_rules)
		if army_battle:
			army_allies.append(ally)
			continue
		for ah in ally.heroes:
			if not ah.alive or ah.hp_ratio <= 0.05:
				continue
			var a_udef: Dictionary = ah.to_battle_unit_def(registry, hero_rules)
			team0_entries.append({
				"unit_id": String(a_udef["id"]),
				"count": 1,
				"is_commander": false,
				"formation_id": "line",
				"is_hero": true,
				"hero_id": ah.id,
				"start_hp_ratio": clampf(ah.hp_ratio, 0.35, 1.0),
				"unit_def_override": a_udef,
				"is_allied_ai": true,
				"owner_party_id": ally.id,
			})
			break
		var a_cap: int = maxi(1, mini(4, ally_squad_budget))
		var a_groups: Array[Dictionary] = ally.build_default_battle_groups(registry, a_cap)
		for ag in a_groups:
			var a_entry: Dictionary = ag.duplicate(true)
			a_entry["is_commander"] = false
			a_entry["is_allied_ai"] = true
			a_entry["owner_party_id"] = ally.id
			team0_entries.append(a_entry)
		ally_squad_budget = maxi(1, ally_squad_budget - a_groups.size())

	# Team 1 Enemies: Side B Bandits
	var team1_entries: Array[Dictionary] = []
	var enemy_ids: Array[String] = []
	var enemy_names: PackedStringArray = PackedStringArray()
	var primary_enemy: CampaignParty = null
	var enemy_strength: float = 0.0
	var max_enemy_ai_tier: int = 2
	var enemy_loot_mult: float = 1.0
	for bid in foe_ids:
		var en: CampaignParty = get_ai_party(bid)
		if en == null or not en.is_active_on_map():
			continue
		if primary_enemy == null:
			primary_enemy = en
		enemy_ids.append(en.id)
		enemy_names.append(en.name_zh)
		enemy_strength += en.get_combat_strength(registry, hero_rules)
		max_enemy_ai_tier = maxi(max_enemy_ai_tier, en.ai_tier)
		enemy_loot_mult = maxf(enemy_loot_mult, en.loot_mult)
		if army_battle:
			army_enemies.append(en)
			continue
		for eh in en.heroes:
			if not eh.alive or eh.hp_ratio <= 0.05:
				continue
			var e_udef: Dictionary = eh.to_battle_unit_def(registry, hero_rules)
			team1_entries.append({
				"unit_id": String(e_udef["id"]),
				"count": 1,
				"is_commander": (team1_entries.is_empty()),
				"formation_id": "line",
				"is_hero": true,
				"hero_id": eh.id,
				"start_hp_ratio": clampf(eh.hp_ratio, 0.35, 1.0),
				"unit_def_override": e_udef,
				"is_allied_ai": false,
				"owner_party_id": en.id,
			})
			break
		var e_groups: Array[Dictionary] = en.build_default_battle_groups(registry, 5)
		for eg in e_groups:
			var e_entry: Dictionary = eg.duplicate(true)
			e_entry["is_commander"] = false
			e_entry["is_allied_ai"] = false
			e_entry["owner_party_id"] = en.id
			team1_entries.append(e_entry)

	if army_battle:
		armies.reserve_player_slots(self, team0_entries, army_allies.size())
		team0_entries.append_array(armies.build_entries(self, army_allies, get_max_battle_squads() - armies.regular_squads(team0_entries), true))
		team1_entries = armies.build_entries(self, army_enemies, get_max_battle_squads(), false)
	if team1_entries.is_empty() or primary_enemy == null:
		return null

	var params: BattleSceneParams = terrain.build_battle_scene_params(ob.pos, max_enemy_ai_tier)
	_apply_commander_ai_takeover_to_params(params, cmd_hero_id)
	var setup: BattleSetup = BattleSetup.create_campaign_battle(
		registry,
		params,
		player.faction_id,
		team0_entries,
		primary_enemy.faction_id,
		team1_entries,
		false
	)
	setup.team_modifiers[0] = battle_bonuses.duplicate(true)
	apply_player_battle_colors(setup)
	var t0_disp: String = player.name_zh
	if ally_names.size() == 1:
		t0_disp = "%s · %s" % [player.name_zh, ally_names[0]]
	elif ally_names.size() > 1:
		t0_disp = "%s 等联军" % player.name_zh
	var t1_disp: String = primary_enemy.name_zh if enemy_names.size() <= 1 else ("%s 等%d部" % [enemy_names[0], enemy_names.size()])
	setup.team_display_names = {
		0: t0_disp,
		1: t1_disp,
	}
	_apply_battle_size_and_reinforcements(setup, false)

	active_battle_context = {
		"mode": "join_battle",
		"army_battle": army_battle,
		"overworld_battle_id": ob.id,
		"player_side": my_side,
		"enemy_kind": primary_enemy.kind,
		"bandit_id": primary_enemy.id,
		"bandit_name_zh": "、".join(enemy_names),
		"bandit_template_id": primary_enemy.template_id,
		"bandit_region_faction": primary_enemy.faction_id,
		"bandit_loot_mult": enemy_loot_mult,
		"bandit_strength": enemy_strength,
		"player_strength": player.get_combat_strength(registry, hero_rules),
		"ally_ids": ally_ids,
		"enemy_ids": enemy_ids,
		"ally_name_zh": "、".join(ally_names),
		"ally_faction_id": ally_faction_id,
		"ally_factions": ally_factions.duplicate(true),
		"ally_strength": ally_strength,
		"has_caravan_ally": has_caravan_ally,
		"has_lord_ally": has_lord_ally,
		"player_groups": valid_p_groups.duplicate(true),
		"player_heroes": valid_hero_ids.duplicate(),
		"commander_hero_id": cmd_hero_id,
		"biome": params.biome,
	}
	return setup


func resolve_auto_join_battle(
	battle_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	## Auto-resolve for player intervention in an active OverworldBattle using the shared BattleResult pipeline.
	var setup: BattleSetup = prepare_join_battle(
		battle_id,
		player_groups_raw,
		deployed_hero_ids_raw,
		commander_hero_id_raw,
		use_explicit_heroes
	)
	if setup == null:
		return {}
	return _execute_auto_resolve_setup(setup)


func apply_battle_result(result: BattleResult, player_retreated: bool = false) -> Dictionary:
	var ctx: Dictionary = active_battle_context.duplicate(true)
	active_battle_context.clear()
	pending_encounter_bandit_id = ""
	pending_join_battle_id = ""
	retreat_failed_bandit_id = ""
	stop_player()
	if result == null:
		return {}
	crown.battle_count += 1

	var is_join_battle: bool = (String(ctx.get("mode", "encounter")) == "join_battle")
	var defending_village: bool = bool(ctx.get("village_defense", false))
	var defense_village: CampaignSettlement = village_raids.defense_village(self, String(ctx["bandit_id"])) if defending_village else null
	var siege_id: String = String(ctx.get("siege_id", ""))
	var army_battle: bool = bool(ctx.get("army_battle", false))
	var mods: Dictionary = get_player_modifiers()
	var bandit_party: CampaignParty = get_ai_party(String(ctx.get("bandit_id", "")))
	_battle_notes.clear()
	var player_won: bool = result.winner_team == 0 and not player_retreated
	var effective_retreat: bool = player_retreated or (result.winner_team == -1)
	var squads: Dictionary = _aggregate_battle_squads(result)
	var heroes_res: Dictionary = _apply_hero_battle_results(squads["player_heroes"] as Array[Dictionary], player_won, effective_retreat, mods)
	var losses: Dictionary = _apply_troop_battle_results(squads["player_units"] as Dictionary, bandit_party, player_won, effective_retreat, mods, army_battle)
	if siege_id.is_empty():
		sieges.finish_relief(self, String(ctx.get("bandit_id", "")), player_won)
	var aftermath: Dictionary = _apply_enemy_battle_results(ctx, squads, losses, bandit_party, player_won, effective_retreat, mods)
	var siege_ally_casualties: int = 0
	if not siege_id.is_empty():
		siege_ally_casualties = sieges.finish_assault(self, siege_id, squads, player_won)
	if defending_village:
		village_raids.finish_player_defense(self, String(ctx["bandit_id"]), player_won, defense_village)
	var ally_aftermath: Dictionary = {}
	if is_join_battle:
		ally_aftermath = _apply_allied_join_battle_aftermath(ctx, squads, player_won, effective_retreat, mods)
	elif army_battle and siege_id.is_empty():
		ally_aftermath["ally_casualties"] = armies.apply_field_allies(self, squads, player_won)
	lord_relations.note_battle(self, squads, player_won, effective_retreat, not siege_id.is_empty())

	# Learn-by-doing Army Command & Tactics skill XP from battle outcomes
	_award_battle_command_skill_xp(ctx, squads, losses, player_won, effective_retreat)
	_cleanup_raid_militia()
	_aggression_applied_for = ""
	intercept_target_id = ""
	join_side_override = ""

	# Bannerlord rule: walking off the battlefield does not end the encounter. The enemy is still on the map
	# next to us, so the player must fight on or buy the escape with a rearguard (no free "attack, then
	# instantly withdraw" escape). Casualties suffered before the withdrawal stay applied.
	var still_engaged: bool = false
	if effective_retreat and not is_join_battle and not defending_village and not bool(aftermath["regrouped"]):
		var foe: CampaignParty = get_ai_party(String(ctx.get("bandit_id", "")))
		if foe != null and foe.is_active_on_map() and foe.kind != "militia" and not foe.is_in_overworld_battle():
			var pv: Dictionary = get_retreat_preview(foe.id)
			if bool(pv.get("pursuit", false)) and not bool(pv.get("helpless", false)):
				still_engaged = true
				pending_encounter_bandit_id = foe.id
				retreat_failed_bandit_id = foe.id
				_aggression_applied_for = foe.id # no second attack penalty for the same fight
				foe.pos = terrain.clamp_to_passable(player.pos + (foe.pos - player.pos).normalized() * 3.6) if foe.pos.distance_to(player.pos) > 0.05 else foe.pos
				_log_event("撤出战场，但 %s 紧追不舍：必须再战，或留下断后部队才能脱身。" % foe.name_zh, "danger")
			else:
				_log_event("%s 无意追击，战团撤出战场。" % foe.name_zh, "info")

	var mods_after: Dictionary = get_player_modifiers()
	last_debrief = {
		"victory": player_won,
		"retreated": effective_retreat,
		"regrouped": aftermath["regrouped"],
		"regroup_town_zh": aftermath["regroup_town_zh"],
		"enemy_name_zh": String(ctx.get("bandit_name_zh", "盗匪")),
		"player_killed": losses["killed"],
		"player_wounded": losses["wounded"],
		"player_captured": losses["captured"],
		"player_deserted": losses["deserted"],
		"rescued_troops": aftermath["rescued_troops"],
		"enemy_casualties": squads["enemy_casualties"],
		"xp_total": int(heroes_res["xp"]) + int(losses["xp"]),
		"gold_loot": int(aftermath["gold_loot"]) + int(ally_aftermath.get("aid_bonus_gold", 0)),
		"captured_items": aftermath.get("captured_items", []),
		"lost_items": aftermath.get("lost_items", []),
		"prisoners_captured": aftermath["prisoners_captured"],
		"renown_gain": int(aftermath["renown_gain"]) + int(ally_aftermath.get("aid_bonus_renown", 0)),
		"bounty_msg": aftermath["bounty_msg"],
		"has_upgrades": player.has_any_upgradable_troops(registry, rules, mods_after),
		"has_hero_points": player.has_any_hero_progression_pending(skill_data),
		"hero_reports": heroes_res["reports"],
		"per_unit": losses["per_unit"],
		"is_allied_battle": is_join_battle,
		"siege_id": siege_id,
		"ally_name_zh": String(ctx.get("ally_name_zh", "")),
		"ally_casualties": siege_ally_casualties + int(ally_aftermath.get("ally_casualties", 0)),
		"aid_bonus_gold": int(ally_aftermath.get("aid_bonus_gold", 0)),
		"aid_bonus_renown": int(ally_aftermath.get("aid_bonus_renown", 0)),
		"aid_relation_gain": int(ally_aftermath.get("aid_relation_gain", 0)),
		"aid_faction_name_zh": String(ally_aftermath.get("aid_faction_name_zh", "")),
		"aid_msg_zh": String(ally_aftermath.get("aid_msg_zh", "")),
		"kingdom_notes": _battle_notes.duplicate(),
		"still_engaged": still_engaged,
	}
	crown.check_ending(self)
	return last_debrief


func _apply_allied_join_battle_aftermath(
	ctx: Dictionary,
	squads: Dictionary,
	player_won: bool,
	player_retreated: bool,
	mods: Dictionary
) -> Dictionary:
	var ob_id: String = String(ctx.get("overworld_battle_id", ""))
	var ob: OverworldBattle = get_overworld_battle(ob_id)
	var ally_ids: Array = ctx.get("ally_ids", []) as Array
	var enemy_ids: Array = ctx.get("enemy_ids", []) as Array
	var ally_units_by_party: Dictionary = squads.get("ally_units_by_party", {}) as Dictionary
	var ally_heroes_by_party: Dictionary = squads.get("ally_heroes_by_party", {}) as Dictionary

	var total_ally_casualties: int = 0
	var ally_hero_ko_map: Dictionary = {} # party_id -> bool (prevents double apply_knockout on combined defeat)
	for aid_var in ally_ids:
		var aid: String = String(aid_var)
		var ally: CampaignParty = get_ai_party(aid)
		if ally == null:
			continue
		var a_units: Dictionary = ally_units_by_party.get(aid, {}) as Dictionary
		for uid_var in a_units.keys():
			var uid: String = String(uid_var)
			var cas_n: int = int((a_units[uid_var] as Dictionary).get("casualties", 0))
			if cas_n <= 0:
				continue
			total_ally_casualties += cas_n
			var wound_n: int = int(round(float(cas_n) * 0.45)) if player_won else int(round(float(cas_n) * 0.25))
			var kill_n: int = maxi(0, cas_n - wound_n)
			if kill_n > 0:
				ally.remove_troops(uid, kill_n, true)
			if wound_n > 0:
				ally.wound_troops(uid, wound_n)

		var a_heroes: Array = ally_heroes_by_party.get(aid, []) as Array
		for ah_var in a_heroes:
			var ah_res: Dictionary = ah_var as Dictionary
			var ah: CampaignHero = ally.get_hero(String(ah_res.get("hero_id", "")))
			if ah == null:
				continue
			ah.battles_fought += 1
			ah.total_kills += int(ah_res.get("kills", 0))
			if int(ah_res.get("casualties", 0)) > 0:
				if player_retreated:
					# Defer apply_knockout to _finalize_overworld_battle so KO'd heroes neither count as strength nor get knocked out twice
					ah.hp_ratio = 0.0
				else:
					ah.apply_knockout(hero_rules, rng, 0.0)
					ally_hero_ko_map[aid] = true
			else:
				var hp_m: float = maxf(1.0, float(ah_res.get("max_hp", ah.get_computed_max_hp(hero_rules))))
				var hp_r: float = float(ah_res.get("hp_remaining", hp_m))
				ah.hp_ratio = clampf(hp_r / hp_m, 0.25, 1.0)
				if player_won:
					ah.add_xp(45 + int(ah_res.get("kills", 0)) * 20, hero_rules)

	var aid_bonus_gold: int = 0
	var aid_bonus_renown: int = 0
	var aid_rel_gain: int = 0
	var ally_fid: String = String(ctx.get("ally_faction_id", ""))
	var fdef: Dictionary = registry.get_faction(ally_fid)
	var ally_fac_zh: String = String(fdef.get("name_zh", ally_fid))
	var aid_msg_zh: String = ""

	if player_won:
		for aid_var in ally_ids:
			var ally: CampaignParty = get_ai_party(String(aid_var))
			if ally == null:
				continue
			if ally.kind == "lord" and ally.get_ready_troops() <= 0:
				_defeat_lord(ally, bool(ally_hero_ko_map.get(ally.id, false)))
			else:
				_finish_npc_battle_victory(ally)
		if ob != null:
			sieges.finish_overworld_relief(self, ob, String(ctx.get("player_side", "a")))
			_remove_overworld_battle_by_id(ob.id)

		var has_car: bool = bool(ctx.get("has_caravan_ally", false))
		var has_lord: bool = bool(ctx.get("has_lord_ally", false))
		var raw_aid_g: float = (180.0 if has_car else 0.0) + (140.0 if has_lord else 0.0)
		var raw_aid_r: float = (5.0 if has_car else 0.0) + (7.0 if has_lord else 0.0)
		aid_bonus_gold = maxi(80, int(round(raw_aid_g * float(mods.get("victory_gold_mult", 1.0)))))
		aid_bonus_renown = maxi(3, int(round(raw_aid_r * float(mods.get("renown_gain_mult", 1.0)))))

		player.gold += aid_bonus_gold
		player.renown += aid_bonus_renown

		# Award relation to EVERY distinct aided faction according to its own aided caravans/lords
		var ally_factions_map: Dictionary = ctx.get("ally_factions", {}) as Dictionary
		if ally_factions_map.is_empty() and not ally_fid.is_empty():
			ally_factions_map = {ally_fid: {"has_caravan": has_car, "has_lord": has_lord}}
		var rel_notes: PackedStringArray = PackedStringArray()
		for fid_var in ally_factions_map.keys():
			var fid_s: String = String(fid_var)
			if fid_s.is_empty():
				continue
			var af_info: Dictionary = ally_factions_map[fid_var] as Dictionary
			var rel_delta: int = (8 if bool(af_info.get("has_caravan", false)) else 0) + (6 if bool(af_info.get("has_lord", false)) else 0)
			if rel_delta <= 0:
				continue
			var new_r: int = change_faction_relation(fid_s, rel_delta)
			aid_rel_gain += rel_delta
			var fname_s: String = String(registry.get_faction(fid_s).get("name_zh", fid_s))
			rel_notes.append("「%s」+%d（当前 %d）" % [fname_s, rel_delta, new_r])

		if not diplomacy.player_liege.is_empty() and ally_factions_map.has(diplomacy.player_liege):
			var m_pts: int = int(diplomacy.cfg("merit").get("join_battle_won", 6))
			_add_merit(m_pts, "随%s军作战获胜" % String(registry.get_faction(diplomacy.player_liege).get("name_zh", "")))
		var morale_cap: float = get_player_morale_cap(mods)
		player.morale = clampf(player.morale + 4.0, 0.0, morale_cap)
		_grant_party_skill_xp("leadership", 10.0)
		if has_car:
			_grant_party_skill_xp("trade", 8.0)

		var ally_label: String = String(ctx.get("ally_name_zh", "友军"))
		var kind_txt: String = "成功解围商队" if has_car else "驰援王国领主获胜"
		var rel_summary: String = ("，关系 " + "、".join(rel_notes)) if not rel_notes.is_empty() else ""
		aid_msg_zh = "%s（%s）！获赠谢礼 +%d 第纳尔、声望 +%d%s！" % [
			kind_txt, ally_label, aid_bonus_gold, aid_bonus_renown, rel_summary
		]
		_log_event("★ 助战建功：%s" % aid_msg_zh, "gold")
	elif player_retreated:
		# Player pulled out: keep the OverworldBattle alive if both sides still stand, else finalize it cleanly
		for aid: String in ally_ids:
			var ally: CampaignParty = get_lord(aid)
			if ally != null and ally.get_ready_troops() <= 0:
				_defeat_lord(ally)
		var ob_still_open: bool = false
		if ob != null:
			_prune_stale_battle_parties(ob)
			if ob.side_a_ids.is_empty() or ob.side_b_ids.is_empty() or _get_battle_side_strength(ob.side_a_ids) <= 0.01 or _get_battle_side_strength(ob.side_b_ids) <= 0.01:
				_finalize_overworld_battle(ob)
			else:
				ob_still_open = true
		aid_msg_zh = "战团撤出混战，友军仍在原地与敌周旋。" if ob_still_open else "战团撤出后，前方战局随即分出胜负。"
	else:
		# Combined defeat: preserve surviving bandits & award caravan raid spoils consistently
		var lead_enemy: CampaignParty = null
		for eid_var in enemy_ids:
			var en: CampaignParty = get_ai_party(String(eid_var))
			if en != null and en.is_active_on_map():
				if lead_enemy == null:
					lead_enemy = en
				_finish_npc_battle_victory(en)
		for aid_var in ally_ids:
			var aid_s: String = String(aid_var)
			var ally: CampaignParty = get_ai_party(aid_s)
			if ally == null:
				continue
			_finish_npc_battle_defeat(ally, lead_enemy, bool(ally_hero_ko_map.get(aid_s, false)))
		if ob != null:
			sieges.finish_overworld_relief(self, ob, "b" if String(ctx.get("player_side", "a")) == "a" else "a")
			_remove_overworld_battle_by_id(ob.id)
		aid_msg_zh = "联军失利，友军被迫溃退重整。"

	return {
		"ally_casualties": total_ally_casualties,
		"aid_bonus_gold": aid_bonus_gold,
		"aid_bonus_renown": aid_bonus_renown,
		"aid_relation_gain": aid_rel_gain,
		"aid_faction_name_zh": ally_fac_zh,
		"aid_msg_zh": aid_msg_zh,
	}


static func _aggregate_battle_squads(result: BattleResult) -> Dictionary:
	var enemy_casualties_total: int = 0
	var p_by_unit: Dictionary = {}
	var e_by_unit: Dictionary = {}
	var e_units_by_party: Dictionary = {}
	var p_hero_res: Array[Dictionary] = []
	var e_hero_res: Array[Dictionary] = []
	var e_heroes_by_party: Dictionary = {}
	var ally_units_by_party: Dictionary = {}
	var ally_heroes_by_party: Dictionary = {}

	for sq_res in result.squad_results:
		var team: int = int(sq_res.get("team", 0))
		var is_ally: bool = bool(sq_res.get("is_allied_ai", false))
		var owner_pid: String = String(sq_res.get("owner_party_id", ""))
		var is_h: bool = bool(sq_res.get("is_hero", false)) or not String(sq_res.get("hero_id", "")).is_empty()
		if is_h:
			if team == 0:
				if is_ally:
					if not ally_heroes_by_party.has(owner_pid):
						ally_heroes_by_party[owner_pid] = []
					(ally_heroes_by_party[owner_pid] as Array).append(sq_res)
				else:
					p_hero_res.append(sq_res)
			elif team == 1:
				e_hero_res.append(sq_res)
				if not owner_pid.is_empty():
					if not e_heroes_by_party.has(owner_pid):
						e_heroes_by_party[owner_pid] = []
					(e_heroes_by_party[owner_pid] as Array).append(sq_res)
				enemy_casualties_total += int(sq_res.get("casualties", 0))
			continue

		var uid: String = String(sq_res.get("unit_id", ""))
		var init_c: int = int(sq_res.get("initial", 0))
		var cas_c: int = clampi(int(sq_res.get("casualties", 0)), 0, init_c)
		var routed_c: int = clampi(int(sq_res.get("routed", 0)), 0, maxi(0, init_c - cas_c))
		var kills_c: int = int(sq_res.get("kills", 0))
		var xp_c: int = int(sq_res.get("xp", 0))

		if team == 0:
			if is_ally:
				if not ally_units_by_party.has(owner_pid):
					ally_units_by_party[owner_pid] = {}
				var pmap: Dictionary = ally_units_by_party[owner_pid] as Dictionary
				var arec: Dictionary = pmap.get(uid, {"deployed": 0, "casualties": 0, "kills": 0}) as Dictionary
				arec["deployed"] = int(arec["deployed"]) + init_c
				arec["casualties"] = int(arec["casualties"]) + cas_c
				arec["kills"] = int(arec["kills"]) + kills_c
				pmap[uid] = arec
				ally_units_by_party[owner_pid] = pmap
			else:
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
			if not owner_pid.is_empty():
				if not e_units_by_party.has(owner_pid):
					e_units_by_party[owner_pid] = {}
				var emap: Dictionary = e_units_by_party[owner_pid] as Dictionary
				var eprec: Dictionary = emap.get(uid, {"initial": 0, "casualties": 0}) as Dictionary
				eprec["initial"] = int(eprec["initial"]) + init_c
				eprec["casualties"] = int(eprec["casualties"]) + cas_c
				emap[uid] = eprec
				e_units_by_party[owner_pid] = emap
			enemy_casualties_total += cas_c
	return {
		"player_units": p_by_unit, "enemy_units": e_by_unit,
		"enemy_units_by_party": e_units_by_party,
		"player_heroes": p_hero_res, "enemy_heroes": e_hero_res,
		"enemy_heroes_by_party": e_heroes_by_party,
		"ally_units_by_party": ally_units_by_party,
		"ally_heroes_by_party": ally_heroes_by_party,
		"enemy_casualties": enemy_casualties_total,
	}


func _apply_hero_battle_results(
	p_hero_res: Array[Dictionary],
	player_won: bool,
	player_retreated: bool,
	mods: Dictionary
) -> Dictionary:
	var total_xp: int = 0
	var hero_reports: Array[Dictionary] = []
	var kia_mult: float = float(mods.get("companion_kia_mult", 1.0))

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
			var ko_res: Dictionary = h.apply_knockout(hero_rules, rng, kia_mult)
			outcome = String(ko_res.get("outcome", "wounded"))
			died_flag = bool(ko_res.get("died", false))
			w_days = float(ko_res.get("wounded_days", 0.0))
			if died_flag:
				player.clear_roles_for_hero(h.id)
				player.battle_heroes_pref.erase(h.id)
				if player.battle_commander_hero_id == h.id:
					var ph_f: CampaignHero = player.get_player_hero()
					player.battle_commander_hero_id = ph_f.id if ph_f != null else ""
				record_chronicle("hero_died", "%s在战场上力竭阵亡。" % h.name_zh,
					["hero:" + h.id, chronicle_party_ref(player.id)])
				_log_event("噩耗！同伴 %s 在重伤无韧性状态下强行出战，力竭战死沙场！" % h.name_zh, "danger")
			else:
				_log_event("%s 在战场上重伤撤离（需休养约 %d 天恢复韧性）。" % [h.name_zh, maxi(1, int(ceil(w_days)))], "warn")
		else:
			h.hp_ratio = clampf(hp_rem / hp_max, 0.20, 1.0)

		var base_lv_up: int = 0
		var skill_lv_up: int = 0
		if h.alive and h_xp > 0:
			base_lv_up = h.add_xp(h_xp, hero_rules)
			total_xp += h_xp
			# Learn-by-doing personal combat skill XP (Prowess / Riding / Ranged)
			var is_ranged_h: bool = (h.role == "archer" or h.role == "crossbowman" or h.role == "horse_archer")
			var combat_raw: float = float(h_kills) * 14.0 + (12.0 if player_won else (6.0 if not player_retreated else 0.0))
			if combat_raw > 0.0:
				var r_prow: Dictionary = _grant_skill_xp_with_log(h, "prowess", combat_raw * (0.65 if is_ranged_h else 1.0))
				skill_lv_up += int(r_prow.get("hero_levels_gained", 0))
				if h.mounted:
					var r_rid: Dictionary = _grant_skill_xp_with_log(h, "riding_combat", combat_raw * 0.55)
					skill_lv_up += int(r_rid.get("hero_levels_gained", 0))
				if is_ranged_h:
					var r_rng: Dictionary = _grant_skill_xp_with_log(h, "ranged_command", combat_raw * 0.85)
					skill_lv_up += int(r_rng.get("hero_levels_gained", 0))
			if base_lv_up > 0:
				_log_event("%s 升至 Lv.%d！获得专注点%s（按 C 分配）！" % [
					h.name_zh, h.level,
					"与属性点" if h.attribute_points > 0 else "",
				], "gold")
		var lv_up: int = base_lv_up + skill_lv_up

		hero_reports.append({
			"hero_id": h.id,
			"name_zh": h.name_zh,
			"is_player": h.is_player,
			"level": h.level,
			"kills": h_kills,
			"xp": h_xp,
			"levels_gained": lv_up,
			"outcome": outcome,
			"died": died_flag,
			"wounded_days": w_days,
			"hp_ratio": h.hp_ratio,
			"resilient": h.resilient,
		})

	for hi in range(player.heroes.size() - 1, -1, -1):
		if not player.heroes[hi].alive and not player.heroes[hi].is_player:
			player.clear_roles_for_hero(player.heroes[hi].id)
			player.heroes.remove_at(hi)
	return {"reports": hero_reports, "xp": total_xp}


func _apply_troop_battle_results(
	p_by_unit: Dictionary,
	bandit_party: CampaignParty,
	player_won: bool,
	player_retreated: bool,
	mods: Dictionary,
	protect_reserves: bool = false
) -> Dictionary:
	var total_killed: int = 0
	var total_wounded: int = 0
	var total_captured_by_enemy: int = 0
	var total_deserted: int = 0
	var total_xp: int = 0
	var per_unit_report: Array[Dictionary] = []

	var med_save_bonus: float = float(mods.get("wound_save_bonus", 0.0))
	var med_save_cap: float = float(mods.get("wound_save_cap", 0.82))
	var retreat_loss_mult: float = float(mods.get("retreat_loss_mult", 1.0))
	var troop_xp_mult: float = float(mods.get("battle_troop_xp_mult", 1.0))
	var cav_xp_mult: float = float(mods.get("battle_cavalry_xp_mult", 1.0))
	var defeated_flag: bool = (not player_won and not player_retreated)
	## Troops left in camp (never deployed), measured BEFORE any battle losses are applied, so the
	## camp-overrun roll on defeat never re-rolls battle-wounded survivors nor miscounts breakout losses.
	var camp_by_unit: Dictionary = {}

	for uid_var in p_by_unit.keys():
		var uid: String = String(uid_var)
		var rec: Dictionary = p_by_unit[uid] as Dictionary
		var udef: Dictionary = registry.get_unit(uid)
		var dep_n: int = int(rec["deployed"])
		var cas: int = int(rec["casualties"])
		var routed_n: int = int(rec["routed"])
		var kills_u: int = int(rec["kills"])
		var tier_u: int = int(udef.get("tier", 1))
		camp_by_unit[uid] = maxi(0, int(player.get_troop_stack(uid).get("count", 0)) - dep_n)

		var xp_gain: int = int(rec["xp"])
		if player_retreated:
			xp_gain = kills_u * (20 + tier_u * 4)
		elif not player_won and kills_u <= 0 and cas <= 0:
			xp_gain = 0
		if xp_gain > 0:
			var eff_xp_m: float = troop_xp_mult * (cav_xp_mult if bool(udef.get("mounted", false)) else 1.0)
			xp_gain = maxi(1, int(round(float(xp_gain) * eff_xp_m)))

		var armor: float = float(udef.get("armor", 10.0))
		var base_wound_c: float = (0.36 if defeated_flag else 0.48) + armor * 0.0045 + med_save_bonus
		var wound_chance: float = clampf(base_wound_c, 0.34, med_save_cap)

		var wounded_n: int = 0
		var killed_n: int = 0
		for _k in range(cas):
			if rng.randf() < wound_chance:
				wounded_n += 1
			else:
				killed_n += 1

		var ready_now: int = player.get_ready_count_for(uid)
		var clamped_total_loss: int = mini(cas, ready_now)
		if clamped_total_loss < cas:
			wounded_n = mini(wounded_n, clamped_total_loss)
			killed_n = clamped_total_loss - wounded_n

		if killed_n > 0:
			player.remove_troops(uid, killed_n, true)
		if wounded_n > 0:
			player.wound_troops(uid, wounded_n)

		var captured_u: int = 0
		var deserted_u: int = 0
		var surv_deployed: int = maxi(0, dep_n - cas)
		var avail_for_loss: int = mini(surv_deployed, player.get_ready_count_for(uid))
		if defeated_flag and avail_for_loss > 0:
			var cap_p: float = 0.45 * retreat_loss_mult
			var des_p: float = 0.25 * retreat_loss_mult
			var breakout_wounded: int = 0
			for _s_i in range(avail_for_loss):
				var r_f: float = rng.randf()
				if r_f < cap_p:
					captured_u += 1
				elif r_f < cap_p + des_p:
					deserted_u += 1
				elif r_f < cap_p + des_p + 0.16:
					breakout_wounded += 1
			if captured_u + deserted_u > 0:
				player.remove_troops(uid, captured_u + deserted_u, true)
			if captured_u > 0 and bandit_party != null:
				bandit_party.add_prisoners(uid, captured_u, 40)
			if breakout_wounded > 0:
				wounded_n += player.wound_troops(uid, breakout_wounded)
		elif player_retreated and avail_for_loss > 0:
			var routed_pool: int = mini(routed_n, avail_for_loss)
			var r_cap_p: float = 0.25 * retreat_loss_mult
			var r_des_p: float = 0.15 * retreat_loss_mult
			for _r_i in range(routed_pool):
				var rr: float = rng.randf()
				if rr < r_cap_p:
					captured_u += 1
				elif rr < r_cap_p + r_des_p:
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

	if defeated_flag and not protect_reserves:
		var snapshot_troops: Array[Dictionary] = player.troops.duplicate(true)
		var camp_cap_p: float = 0.30 * retreat_loss_mult
		var camp_des_p: float = 0.18 * retreat_loss_mult
		for st in snapshot_troops:
			var r_uid: String = String(st.get("unit_id", ""))
			var cur_cnt: int = int(st.get("count", 0))
			var camp_cnt: int = mini(cur_cnt, int(camp_by_unit.get(r_uid, cur_cnt)))
			if camp_cnt <= 0:
				continue
			var camp_cap: int = 0
			var camp_des: int = 0
			for _ci in range(camp_cnt):
				var rc: float = rng.randf()
				if rc < camp_cap_p:
					camp_cap += 1
				elif rc < camp_cap_p + camp_des_p:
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
	ctx: Dictionary,
	squads: Dictionary,
	losses: Dictionary,
	bandit_party: CampaignParty,
	player_won: bool,
	player_retreated: bool,
	mods: Dictionary
) -> Dictionary:
	var is_join_battle: bool = (String(ctx.get("mode", "encounter")) == "join_battle")
	var bandit_id: String = String(ctx.get("bandit_id", ""))
	var bandit_name: String = String(ctx.get("bandit_name_zh", "盗匪"))
	var e_by_unit: Dictionary = squads["enemy_units"] as Dictionary
	var e_units_by_party: Dictionary = squads.get("enemy_units_by_party", {}) as Dictionary
	var e_hero_res: Array[Dictionary] = squads["enemy_heroes"] as Array[Dictionary]
	var e_heroes_by_party: Dictionary = squads.get("enemy_heroes_by_party", {}) as Dictionary
	var total_killed: int = int(losses["killed"])
	var total_wounded: int = int(losses["wounded"])
	var total_captured_by_enemy: int = int(losses["captured"])
	var total_deserted: int = int(losses["deserted"])

	var gold_loot: int = 0
	var captured_prisoners: int = 0
	var rescued_troops: int = 0
	var renown_gain: int = 0
	var bounty_msg: String = ""
	var regrouped: bool = false
	var regroup_town_zh: String = ""
	var captured_items: Array[Dictionary] = []
	var lost_items: Array[Dictionary] = []

	if player_won:
		var l_mult: float = float(ctx.get("bandit_loot_mult", 1.0))
		var enemy_tier_sum: int = 0
		var max_pris: int = player.get_prisoner_limit(rules, mods)
		var cap_chance: float = clampf(0.28 + float(mods.get("prisoner_capture_bonus", 0.0)), 0.20, 0.55)

		for e_uid_var in e_by_unit.keys():
			var e_uid: String = String(e_uid_var)
			var erec: Dictionary = e_by_unit[e_uid] as Dictionary
			var e_init: int = int(erec["initial"])
			var e_udef: Dictionary = registry.get_unit(e_uid)
			var e_tier: int = int(e_udef.get("tier", 1))
			enemy_tier_sum += e_tier * e_init

			var cap_n: int = 0
			for _m in range(int(erec["casualties"]) if bool(ctx.get("army_field_enemy", false)) else e_init):
				if rng.randf() < cap_chance:
					cap_n += 1
			if cap_n > 0:
				captured_prisoners += player.add_prisoners(e_uid, cap_n, max_pris)

		var boss_bonus_gold: int = 0
		var boss_bonus_renown: int = 0
		if not e_hero_res.is_empty():
			boss_bonus_gold = 260
			boss_bonus_renown = 8

		var defeated: Array[CampaignParty] = []
		if bool(ctx.get("army_field_enemy", false)):
			for ep: CampaignParty in armies.field_enemy_parties(self, squads):
				defeated.append(ep)
			if bandit_party != null and bandit_party.get_ready_troops() == 0 and not defeated.has(bandit_party):
				defeated.append(bandit_party)
		elif is_join_battle:
			for eid: String in (ctx.get("enemy_ids", []) as Array):
				var ep: CampaignParty = get_ai_party(eid)
				if ep != null:
					defeated.append(ep)
		elif bandit_party != null:
			defeated.append(bandit_party)

		var p_cap: int = player.get_party_limit(rules, mods)
		for ep in defeated:
			if ep.prisoners.is_empty():
				continue
			for pr in ep.prisoners:
				var pr_uid: String = String(pr.get("unit_id", ""))
				var pr_cnt: int = int(pr.get("count", 0))
				var free_slots: int = maxi(0, p_cap - player.get_total_troops())
				var rescue_n: int = mini(pr_cnt, free_slots)
				if rescue_n > 0:
					player.add_troops(pr_uid, rescue_n, 0, 0)
					rescued_troops += rescue_n
			ep.prisoners.clear()

		# v0.10.0+: Battle victory awards direct gold; in allied join battles share spoils fairly with allies
		var p_str_ctx: float = maxf(40.0, float(ctx.get("player_strength", 100.0)))
		var ally_str_ctx: float = maxf(0.0, float(ctx.get("ally_strength", 0.0))) if is_join_battle else 0.0
		var combined_str: float = maxf(40.0, p_str_ctx + ally_str_ctx)
		var loot_share: float = clampf(p_str_ctx / combined_str, 0.30, 1.0) if is_join_battle else 1.0
		var raw_victory_gold: float = ((72.0 + float(enemy_tier_sum) * 14.5) * l_mult + float(boss_bonus_gold)) * loot_share
		gold_loot = maxi(25, int(round(raw_victory_gold * float(mods.get("victory_gold_mult", 1.0)))))
		player.gold += gold_loot

		var ratio: float = float(ctx.get("bandit_strength", 100.0)) / combined_str
		var raw_renown: float = (3.0 + ratio * 5.0 + float(boss_bonus_renown) * loot_share) * float(mods.get("renown_gain_mult", 1.0))
		renown_gain = clampi(int(round(raw_renown)), 2, 28)
		player.renown += renown_gain
		var morale_cap: float = get_player_morale_cap(mods)
		player.morale = clampf(player.morale + 6.5, 0.0, morale_cap)

		var item_capture_prob: float = clampf(0.75 * loot_share + 0.15, 0.40, 0.85)
		var captured_map: Dictionary = {} # item_id -> int
		for ep in defeated:
			var got_ep: Array[Dictionary] = _loot_party_inventory(player, ep, item_capture_prob)
			for g_it in got_ep:
				var gid: String = String(g_it.get("item_id", ""))
				captured_map[gid] = int(captured_map.get(gid, 0)) + int(g_it.get("count", 0))
		captured_items = _build_item_summary_array(captured_map)

		for ep: CampaignParty in defeated:
			var was_bandit: bool = ep.kind == "bandit"
			_defeat_party_after_player_battle(ep)
			if was_bandit:
				var progress: String = _check_bounty_progress(ep.faction_id, ep.template_id)
				if not progress.is_empty():
					bounty_msg = progress

		var rescue_tag: String = ("，解救被俘士兵 %d 人" % rescued_troops) if rescued_troops > 0 else ""
		var items_s: String = _format_captured_items_zh(captured_items, 4)
		var items_tag: String = ("，缴获物资 %s" % items_s) if not items_s.is_empty() else ""
		_log_event("战胜 %s！直接缴获 +%d 第纳尔%s，俘虏 %d 人%s，声望 +%d。" % [
			bandit_name, gold_loot, items_tag, captured_prisoners, rescue_tag, renown_gain
		], "gold")
	else:
		if is_join_battle:
			var enemy_ids_arr: Array = ctx.get("enemy_ids", []) as Array
			for eid_var in enemy_ids_arr:
				var eid_s: String = String(eid_var)
				var ep: CampaignParty = get_ai_party(eid_s)
				if ep == null:
					continue
				var ep_units: Dictionary = e_units_by_party.get(eid_s, {}) as Dictionary
				for e_uid_var in ep_units.keys():
					var e_uid: String = String(e_uid_var)
					var e_cas: int = int((ep_units[e_uid_var] as Dictionary).get("casualties", 0))
					if e_cas > 0:
						ep.remove_troops(e_uid, e_cas, true)
				for eh_var in (e_heroes_by_party.get(eid_s, []) as Array):
					var eh_res: Dictionary = eh_var as Dictionary
					var eh_id: String = String(eh_res.get("hero_id", ""))
					if int(eh_res.get("casualties", 0)) > 0 and ep.kind != "bandit":
						var ko_h: CampaignHero = ep.get_hero(eh_id)
						if ko_h != null:
							ko_h.hp_ratio = 0.0
					elif int(eh_res.get("casualties", 0)) > 0:
						var removed_boss: bool = false
						for bi in range(ep.heroes.size() - 1, -1, -1):
							if ep.heroes[bi].id == eh_id:
								ep.heroes.remove_at(bi)
								removed_boss = true
						if removed_boss and ep.heroes.is_empty():
							ep.name_zh = ep.name_zh.replace("【匪首】", "")
							ep.loot_mult = maxf(1.0, ep.loot_mult / 1.35)
					else:
						var eh_obj: CampaignHero = ep.get_hero(eh_id)
						if eh_obj != null:
							var eh_max: float = maxf(1.0, float(eh_res.get("max_hp", eh_obj.get_computed_max_hp(hero_rules))))
							var eh_rem: float = float(eh_res.get("hp_remaining", eh_max))
							eh_obj.hp_ratio = clampf(eh_rem / eh_max, 0.20, 1.0)
				if ep.kind != "bandit" and ep.get_ready_troops() <= 0:
					_finish_npc_battle_defeat(ep, null, false)
					if ep == bandit_party:
						bandit_party = null
				elif ep.get_total_troops() <= 0 and ep.get_living_heroes().is_empty():
					_remove_bandit_by_id(eid_s)
					if ep == bandit_party:
						bandit_party = null
				elif not player_retreated:
					ep.encounter_cooldown = 5.0
		elif bool(ctx.get("army_field_enemy", false)):
			var enemies: Array[CampaignParty] = armies.field_enemy_parties(self, squads)
			armies.apply_field_enemies(self, squads)
			var surviving_lead: CampaignParty = null
			for ep: CampaignParty in enemies:
				if ep.is_active_on_map():
					ep.encounter_cooldown = 5.0
					if surviving_lead == null or ep == bandit_party:
						surviving_lead = ep
			bandit_party = surviving_lead
		elif bandit_party != null:
			for e_uid_var in e_by_unit.keys():
				var e_uid: String = String(e_uid_var)
				var erec: Dictionary = e_by_unit[e_uid] as Dictionary
				var e_cas: int = int(erec["casualties"])
				if e_cas > 0:
					bandit_party.remove_troops(e_uid, e_cas, true)
			for eh_res in e_hero_res:
				var eh_id: String = String(eh_res.get("hero_id", ""))
				if int(eh_res.get("casualties", 0)) > 0 and bandit_party.kind != "bandit":
					var ko_h2: CampaignHero = bandit_party.get_hero(eh_id)
					if ko_h2 != null:
						ko_h2.hp_ratio = 0.0
				elif int(eh_res.get("casualties", 0)) > 0:
					var removed_boss: bool = false
					for bi in range(bandit_party.heroes.size() - 1, -1, -1):
						if bandit_party.heroes[bi].id == eh_id:
							bandit_party.heroes.remove_at(bi)
							removed_boss = true
					if removed_boss and bandit_party.heroes.is_empty():
						bandit_party.name_zh = bandit_party.name_zh.replace("【匪首】", "")
						bandit_party.loot_mult = maxf(1.0, bandit_party.loot_mult / 1.35)
				else:
					var eh_obj: CampaignHero = bandit_party.get_hero(eh_id)
					if eh_obj != null:
						var eh_max: float = maxf(1.0, float(eh_res.get("max_hp", eh_obj.get_computed_max_hp(hero_rules))))
						var eh_rem: float = float(eh_res.get("hp_remaining", eh_max))
						eh_obj.hp_ratio = clampf(eh_rem / eh_max, 0.20, 1.0)
			if bandit_party.kind != "bandit" and bandit_party.kind != "militia" and bandit_party.get_ready_troops() <= 0:
				_finish_npc_battle_defeat(bandit_party, null, false)
				bandit_party = null
			elif bandit_party.get_total_troops() <= 0 and bandit_party.get_living_heroes().is_empty():
				_remove_bandit_by_id(bandit_id)
				bandit_party = null
			else:
				bandit_party.encounter_cooldown = 5.0

		player.encounter_cooldown = 4.8
		player.morale = _morale_after_penalty((4.5 if player_retreated else 11.0), 8.0)

		# On full defeat (not orderly retreat), victorious bandit loots a portion of baggage food/trade goods
		if not player_retreated and bandit_party != null:
			lost_items = _loot_party_inventory(bandit_party, player, 0.25, 1, true)

		if player.get_total_troops() <= 0:
			regrouped = true
			var safe_town: CampaignSettlement = _find_nearest_town(player.pos, true)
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
			if is_join_battle:
				var ob_ref: OverworldBattle = get_overworld_battle(String(ctx.get("overworld_battle_id", "")))
				var anchor: Vector2 = ob_ref.pos if ob_ref != null else (bandit_party.pos if bandit_party != null else player.pos)
				var sep_j: Vector2 = (player.pos - anchor).normalized() if player.pos.distance_to(anchor) > 0.05 else Vector2(0.0, 1.0)
				player.pos = terrain.clamp_to_passable(anchor + sep_j * 3.8)
				player.target_pos = player.pos
			elif bandit_party != null:
				var sep: Vector2 = (player.pos - bandit_party.pos).normalized() if player.pos.distance_to(bandit_party.pos) > 0.05 else Vector2(0.0, 1.0)
				player.pos = terrain.clamp_to_passable(player.pos + sep * 3.2)
				player.target_pos = player.pos
				bandit_party.pos = terrain.clamp_to_passable(bandit_party.pos - sep * 2.4)
			var loss_extra: String = ""
			if total_captured_by_enemy > 0 or total_deserted > 0:
				loss_extra = "，被俘 %d、逃散 %d" % [total_captured_by_enemy, total_deserted]
			var lost_s: String = _format_captured_items_zh(lost_items, 3)
			if not lost_s.is_empty():
				loss_extra += "，被劫物资 %s" % lost_s
			_log_event("%s：与 %s 交战阵亡 %d、负伤 %d%s。" % [
				"撤出战场" if player_retreated else "战败突围",
				bandit_name, total_killed, total_wounded, loss_extra
			], "warn")
	return {
		"gold_loot": gold_loot, "prisoners_captured": captured_prisoners,
		"rescued_troops": rescued_troops, "renown_gain": renown_gain, "bounty_msg": bounty_msg,
		"regrouped": regrouped, "regroup_town_zh": regroup_town_zh,
		"captured_items": captured_items, "lost_items": lost_items,
	}


func _award_battle_command_skill_xp(
	ctx: Dictionary,
	squads: Dictionary,
	losses: Dictionary,
	player_won: bool,
	player_retreated: bool
) -> void:
	var leader: CampaignHero = player.get_player_hero()
	var living: Array[CampaignHero] = player.get_living_heroes()
	var p_by_unit: Dictionary = squads["player_units"] as Dictionary
	var inf_kills: int = 0
	var cav_kills: int = 0
	var rng_kills: int = 0
	for uid_var in p_by_unit.keys():
		var uid: String = String(uid_var)
		var udef: Dictionary = registry.get_unit(uid)
		var kills_u: int = int((p_by_unit[uid] as Dictionary).get("kills", 0))
		if kills_u <= 0:
			continue
		var role: String = String(udef.get("role", ""))
		if bool(udef.get("mounted", false)):
			cav_kills += kills_u
		if int(udef.get("ammo", 0)) > 0 or int(udef.get("thrown_ammo", 0)) > 0:
			rng_kills += kills_u
		if role == "levy" or role == "shield_infantry" or role == "pikeman":
			inf_kills += kills_u

	if inf_kills > 0:
		var inf_xp: float = float(inf_kills) * 2.6
		_grant_skill_xp_with_log(leader, "infantry_tactics", inf_xp)
		var inf_cap: CampaignHero = SkillSystem._best_hero_for_skill(living, "infantry_tactics", leader)
		if inf_cap != null and inf_cap != leader:
			_grant_skill_xp_with_log(inf_cap, "infantry_tactics", inf_xp)
	if cav_kills > 0:
		var cav_xp: float = float(cav_kills) * 2.6
		_grant_skill_xp_with_log(leader, "riding_combat", cav_xp)
		var rid_cap: CampaignHero = SkillSystem._best_hero_for_skill(living, "riding_combat", leader)
		if rid_cap != null and rid_cap != leader:
			_grant_skill_xp_with_log(rid_cap, "riding_combat", cav_xp)
	if rng_kills > 0:
		var rng_xp: float = float(rng_kills) * 2.6
		_grant_skill_xp_with_log(leader, "ranged_command", rng_xp)
		var rng_cap: CampaignHero = SkillSystem._best_hero_for_skill(living, "ranged_command", leader)
		if rng_cap != null and rng_cap != leader:
			_grant_skill_xp_with_log(rng_cap, "ranged_command", rng_xp)

	var total_e_cas: int = int(squads.get("enemy_casualties", 0))
	var b_str: float = float(ctx.get("bandit_strength", 100.0))
	var ally_str_xp: float = maxf(0.0, float(ctx.get("ally_strength", 0.0))) if String(ctx.get("mode", "encounter")) == "join_battle" else 0.0
	var p_str: float = maxf(40.0, float(ctx.get("player_strength", 100.0)) + ally_str_xp)
	var outnumbered_mult: float = clampf(b_str / p_str, 0.75, 2.2)
	if player_won:
		_grant_party_skill_xp("tactics", (10.0 + float(total_e_cas) * 0.9) * outnumbered_mult)
		_grant_party_skill_xp("leadership", 8.0 + float(total_e_cas) * 0.6)
	elif player_retreated and total_e_cas > 0:
		_grant_party_skill_xp("tactics", 3.5 + float(total_e_cas) * 0.4)
	elif total_e_cas > 0:
		_grant_party_skill_xp("tactics", 5.0 + float(total_e_cas) * 0.5)

	var saved_wounded: int = int(losses.get("wounded", 0))
	if saved_wounded > 0:
		_grant_skill_xp_with_log(player.get_role_holder("surgeon"), "medicine", float(saved_wounded) * 3.8)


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
	return _execute_auto_resolve_setup(setup)


func prepare_siege_assault(
	siege_id: String,
	player_groups_raw: Array[Dictionary] = [],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	return sieges.prepare_assault(self, siege_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)


func resolve_auto_siege(
	siege_id: String,
	player_groups_raw: Array[Dictionary] = [],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	var setup: BattleSetup = prepare_siege_assault(siege_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)
	if setup == null:
		return {}
	var target: CampaignSettlement = get_settlement(String(sieges.get_by_id(siege_id).get("settlement_id", "")))
	return _execute_auto_resolve_setup(setup, sieges.auto_resolve_defender_mult(self, target))


func _execute_auto_resolve_setup(setup: BattleSetup, defender_mult: float = 1.0) -> Dictionary:
	var res: BattleResult = CampaignAutoResolver.simulate(
		setup,
		registry,
		get_player_modifiers(),
		player.morale if player != null else 60.0,
		rng,
		defender_mult
	)
	return apply_battle_result(res, false)


# =========================================================================
# JSON Save / Load (Delegated to CampaignSaveStore)
# =========================================================================

func to_dict() -> Dictionary:
	return CampaignSaveStore.serialize_world(self)


func load_from_dict(d: Dictionary, p_registry: DataRegistry = null) -> bool:
	return CampaignSaveStore.deserialize_world(self, d, p_registry)


func save_to_file(path: String = DEFAULT_SAVE_PATH) -> bool:
	var res: Dictionary = CampaignSaveStore.save_world_to_file(self, path)
	if not bool(res.get("ok", false)):
		push_error("CampaignWorld: Failed to save %s (%s)" % [path, String(res.get("error", "unknown"))])
		return false
	return true


func load_from_file(path: String = DEFAULT_SAVE_PATH, p_registry: DataRegistry = null) -> bool:
	return CampaignSaveStore.load_world_from_file(self, path, p_registry)


static func has_save_file(path: String = DEFAULT_SAVE_PATH) -> bool:
	return CampaignSaveStore.has_save_file(path)

# =========================================================================
# Internal Helpers
# =========================================================================

func _is_directly_reachable(a: Vector2, b: Vector2, radius: float) -> bool:
	return a.distance_to(b) <= radius and terrain.is_segment_clear(a, b)


func _step_safely_from(origin: Vector2, dir: Vector2, dist: float) -> Vector2:
	## Moves away from a point without ever teleporting across a blocking river or mountain wall.
	var d_n: Vector2 = dir.normalized() if dir.length_squared() > 0.0001 else Vector2(0.0, 1.0)
	var moved: Vector2 = _move_with_terrain_slide(origin, d_n, dist)
	if moved.distance_to(origin) > 0.35:
		return moved
	# If boxed directly against a riverbank or cliff, try perpendicular bank-slide directions
	for alt_ang in [PI * 0.5, -PI * 0.5, PI * 0.75, -PI * 0.75]:
		var alt: Vector2 = _move_with_terrain_slide(origin, d_n.rotated(alt_ang), dist * 0.75)
		if alt.distance_to(origin) > 0.35:
			return alt
	return origin if terrain.is_passable(origin.x, origin.y) else terrain.clamp_to_passable(origin)


func _move_party_along_path(
	party: CampaignParty,
	dest: Vector2,
	max_step: float,
	repath_interval: float,
	dh: float,
	repath_drift_threshold: float = 4.2
) -> float:
	## Advances any campaign party along its AStarGrid2D route around mountain ridges & across bridges.
	if party == null or max_step <= 0.0001:
		return 0.0
	var start_pos: Vector2 = party.pos
	# A saved position can start just inside a blocked cell. Recover it before following a route.
	if not terrain.is_passable(start_pos.x, start_pos.y):
		var recovered: Vector2 = terrain.clamp_to_passable(start_pos)
		if not terrain.is_passable(recovered.x, recovered.y):
			return 0.0
		party.pos = recovered
		party.nav_path.clear()
		party.nav_repath_timer = 0.0
		return start_pos.distance_to(recovered)
	var direct_dist: float = start_pos.distance_to(dest)
	if direct_dist <= 0.35:
		party.nav_path.clear()
		return 0.0

	party.nav_repath_timer = maxf(0.0, party.nav_repath_timer - dh)

	# Fast direct move when target is close & line-of-sight is completely passable (no river/ridge in between)
	if party.nav_path.is_empty() and direct_dist <= 22.0 and terrain.is_segment_clear(start_pos, dest):
		var dir_d: Vector2 = (dest - start_pos) / direct_dist
		party.facing = dir_d
		var next_d: Vector2 = _move_with_terrain_slide(start_pos, dir_d, minf(direct_dist, max_step))
		party.pos = next_d
		return next_d.distance_to(start_pos)

	var need_repath: bool = false
	if party.nav_path.is_empty():
		# Only throttle retries when a previous find_path failed (handled via nav_repath_timer <= 0)
		need_repath = party.nav_repath_timer <= 0.0
	else:
		var path_end: Vector2 = party.nav_path[party.nav_path.size() - 1]
		if path_end.distance_to(dest) > repath_drift_threshold and party.nav_repath_timer <= 0.0:
			need_repath = true

	if need_repath:
		party.nav_path = terrain.find_path(start_pos, dest)
		party.nav_repath_timer = repath_interval if not party.nav_path.is_empty() else 1.8

	if party.nav_path.is_empty():
		# Fallback slide if destination was momentarily blocked
		var dir_f: Vector2 = (dest - start_pos) / direct_dist
		party.facing = dir_f
		var alt_p: Vector2 = _move_with_terrain_slide(start_pos, dir_f, minf(direct_dist, max_step))
		party.pos = alt_p
		return alt_p.distance_to(start_pos)

	var remaining: float = max_step
	var guard_iters: int = 0
	var did_inline_repath: bool = false
	while remaining > 0.0001 and not party.nav_path.is_empty() and guard_iters < 10:
		guard_iters += 1
		var wp: Vector2 = party.nav_path[0]
		var to_wp: Vector2 = wp - party.pos
		var d_wp: float = to_wp.length()
		if d_wp <= 0.45:
			party.nav_path.remove_at(0)
			if party.nav_path.is_empty() and party.pos.distance_to(dest) > 0.45 and not did_inline_repath:
				did_inline_repath = true
				party.nav_path = terrain.find_path(party.pos, dest)
				party.nav_repath_timer = repath_interval if not party.nav_path.is_empty() else 1.8
			continue
		var step_d: float = minf(remaining, d_wp)
		var dir_w: Vector2 = to_wp / d_wp
		party.facing = dir_w
		var cand: Vector2 = party.pos + dir_w * step_d
		if terrain.is_segment_clear(party.pos, cand):
			party.pos = cand
			remaining -= step_d
			if step_d >= d_wp - 0.05:
				party.nav_path.remove_at(0)
		else:
			var slide_p: Vector2 = _move_with_terrain_slide(party.pos, dir_w, step_d)
			var slide_d: float = slide_p.distance_to(party.pos)
			if slide_d > minf(0.02, step_d * 0.2):
				party.pos = slide_p
				remaining -= slide_d
			elif not did_inline_repath:
				did_inline_repath = true
				party.nav_path = terrain.find_path(party.pos, dest)
				party.nav_repath_timer = repath_interval if not party.nav_path.is_empty() else 1.8
			else:
				party.nav_path.clear()
				party.nav_repath_timer = 1.8
				break

	if party.nav_path.is_empty():
		party.nav_repath_timer = 0.0
	return party.pos.distance_to(start_pos)


func _move_with_terrain_slide(pos: Vector2, dir: Vector2, step_dist: float) -> Vector2:
	var cand: Vector2 = pos + dir * step_dist
	if terrain.is_segment_clear(pos, cand):
		return cand
	for deg in [25.0, -25.0, 52.0, -52.0, 82.0, -82.0]:
		var rot_dir: Vector2 = dir.rotated(deg_to_rad(deg))
		var alt: Vector2 = pos + rot_dir * (step_dist * 0.85)
		if terrain.is_segment_clear(pos, alt):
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


func _spawn_kingdom_lords() -> void:
	lords.clear()
	lord_by_id.clear()
	for spec_var in lord_templates:
		if not (spec_var is Dictionary):
			continue
		var created_l: CampaignParty = _create_lord_from_spec(spec_var as Dictionary)
		lords.append(created_l)
		lord_by_id[created_l.id] = created_l


func _create_lord_from_spec(spec: Dictionary) -> CampaignParty:
	var fid: String = String(spec.get("faction_id", "aurelia"))
	var fdef: Dictionary = registry.get_faction(fid)
	var home_sid: String = String(spec.get("home_settlement_id", ""))
	var home_s: CampaignSettlement = get_settlement(home_sid)
	if home_s == null:
		home_s = _find_faction_town(fid)
	var home_pos: Vector2 = home_s.pos if home_s != null else Vector2.ZERO
	# Offset slightly from player spawn so Test 6 & fresh start never collide immediately
	var spawn_pos: Vector2 = _pick_passable_point_near(home_pos, 11.0, 15.0)

	var l: CampaignParty = CampaignParty.new()
	l.id = String(spec.get("id", "lord_%s" % fid))
	l.name_zh = "%s的部队" % String(spec.get("name_zh", "领主"))
	l.kind = "lord"
	l.template_id = l.id
	l.faction_id = fid
	l.color_hex = String(fdef.get("primary_color", "#D4A338"))
	l.ai_tier = clampi(int(spec.get("ai_tier", 3)), 2, 5)
	l.pos = spawn_pos
	l.home_pos = home_pos
	l.home_settlement_id = home_s.id if home_s != null else ""
	l.patrol_radius = float(spec.get("patrol_radius", 32.0))
	l.target_troop_count = maxi(24, int(spec.get("target_troops", 40)))
	l.restrict_to_home_realm = bool(spec.get("restrict_to_home_realm", false))
	l.ai_state = "patrol"
	l.ai_rethink_timer = rng.randf_range(3.0, 9.0)
	l.target_pos = _pick_lord_patrol_target(l)
	l.gold = maxi(2400, l.target_troop_count * 24)

	var lh: CampaignHero = CampaignHero.create_lord_hero(spec)
	l.heroes.append(lh)
	l.renown = crown.initial_lord_renown(lh)

	l.lord_retinue_pool.clear()
	for rp_var in (spec.get("retinue_pool", []) as Array):
		if rp_var is Dictionary:
			l.lord_retinue_pool.append((rp_var as Dictionary).duplicate(true))
	_add_weighted_troops_from_pool(l, l.lord_retinue_pool, l.target_troop_count)
	_seed_npc_party_supplies(l)
	return l


func _spawn_kingdom_caravans() -> void:
	caravans.clear()
	caravan_by_id.clear()
	var start_gold: int = int(rules.get("caravan_starting_gold", 1200))
	for spec_var in caravan_templates:
		if not (spec_var is Dictionary):
			continue
		var created_c: CampaignParty = _create_caravan_from_spec(spec_var as Dictionary, start_gold)
		caravans.append(created_c)
		caravan_by_id[created_c.id] = created_c


func _create_caravan_from_spec(spec: Dictionary, start_gold: int) -> CampaignParty:
	var fid: String = String(spec.get("faction_id", "aurelia"))
	var home_sid: String = String(spec.get("home_settlement_id", ""))
	var home_s: CampaignSettlement = get_settlement(home_sid)
	if home_s == null:
		home_s = _find_faction_town(fid)
	var home_pos: Vector2 = home_s.pos if home_s != null else Vector2.ZERO
	var spawn_pos: Vector2 = terrain.clamp_to_passable(home_pos + Vector2(2.6, -2.2))

	var c: CampaignParty = CampaignParty.new()
	c.id = String(spec.get("id", "caravan_%s" % fid))
	c.name_zh = String(spec.get("name_zh", "王国商队"))
	c.kind = "caravan"
	c.template_id = c.id
	c.faction_id = fid
	c.color_hex = String(spec.get("color_hex", "#D9B46A"))
	c.ai_tier = int(spec.get("ai_tier", 2))
	c.pos = spawn_pos
	c.home_pos = home_pos
	c.home_settlement_id = home_s.id if home_s != null else ""
	c.caravan_origin_id = c.home_settlement_id
	c.target_troop_count = maxi(10, int(spec.get("target_guards", 14)))
	c.gold = start_gold
	c.ai_state = "rest"
	# Brief initial loading rest so fresh-start market snapshots remain untouched until time flows
	c.rest_timer_hours = rng.randf_range(1.5, 4.5)
	c.target_pos = spawn_pos

	var pack_n: int = maxi(2, int(spec.get("pack_animals", 4)))
	if item_catalog.has_item("pack_mule"):
		c.add_item("pack_mule", pack_n)

	c.lord_retinue_pool.clear()
	for gp_var in (spec.get("guard_pool", []) as Array):
		if gp_var is Dictionary:
			c.lord_retinue_pool.append((gp_var as Dictionary).duplicate(true))
	c.preferred_goods.clear()
	for pg_var in (spec.get("preferred_goods", []) as Array):
		c.preferred_goods.append(String(pg_var))
	_add_weighted_troops_from_pool(c, c.lord_retinue_pool, c.target_troop_count)
	_top_up_caravan_travel_rations(c)
	return c


func _replenish_lord_troops(lord: CampaignParty) -> void:
	if lord == null:
		return
	var visit_s: CampaignSettlement = get_settlement(lord.target_settlement_id)
	if visit_s == null or visit_s.faction_id != lord.faction_id or visit_s.kind == "village":
		visit_s = _find_nearest_faction_settlement(lord.faction_id, lord.pos, lord.home_settlement_id)
	lord.heal_wounded(lord.get_wounded_troops())
	for lh in lord.heroes:
		lh.tick_daily_recovery(2.2)
	var need: int = maxi(0, lord.target_troop_count - lord.get_total_troops())
	if need > 0:
		var recruit_n: int = mini(need, maxi(6, int(ceil(float(need) * 0.70))))
		_add_weighted_troops_from_pool(lord, lord.lord_retinue_pool, recruit_n)
	if visit_s != null and visit_s.faction_id == lord.faction_id:
		garrison.transfer_npc_prisoners(self, lord, visit_s)
	_lord_trade_and_resupply(lord, visit_s)
	_set_lord_navigation_intent(lord, "patrol")
	lord.target_pos = _pick_lord_patrol_target(lord)


func _lord_trade_and_resupply(lord: CampaignParty, visit_s: CampaignSettlement) -> void:
	if lord == null or item_catalog == null or not item_catalog.is_loaded():
		return
	var daily_need: float = _get_lord_daily_food_need(lord)
	if visit_s != null and visit_s.kind == "town" and visit_s.faction_id == lord.faction_id:
		# 1. Sell non-food war loot into the town market
		for iid_var in lord.inventory.keys().duplicate():
			var iid: String = String(iid_var)
			var qty: int = lord.get_item_count(iid)
			if qty <= 0:
				continue
			var spec: Dictionary = item_catalog.get_item(iid)
			var cat: String = String(spec.get("category", ""))
			var sell_qty: int = 0
			if cat == "trade":
				sell_qty = qty
			elif cat == "mount":
				var keep_n: int = 2 if iid == "pack_mule" else (1 if iid == "riding_horse" else 0)
				sell_qty = maxi(0, qty - keep_n)
			for _sq in range(sell_qty):
				var sell_p: int = visit_s.get_item_sell_price(spec, item_catalog)
				visit_s.market_stock[iid] = visit_s.get_market_stock(iid) + 1
				lord.remove_item(iid, 1)
				lord.gold += sell_p

		# 2. Modest feudal stipend only if nearly bankrupt so lords can keep participating in the economy
		if lord.gold < 250:
			lord.gold += maxi(450, lord.target_troop_count * 6)

		# 3. Buy real food from the town market up to ~12 days of rations
		var target_rations: float = 12.0 * daily_need
		var cur_rations: float = lord.get_total_food_rations(item_catalog)
		var guard_buys: int = 0
		while cur_rations < target_rations and guard_buys < 40:
			guard_buys += 1
			var best_fid: String = ""
			var best_price: int = 999999
			var best_rations: float = 14.0
			for fspec in item_catalog.get_food_items():
				var fid: String = String(fspec.get("id", ""))
				var target_s: int = visit_s.get_market_target_stock(fid, 8)
				var keep_floor: int = maxi(2, ceili(float(target_s) * 0.55))
				if visit_s.get_market_stock(fid) <= keep_floor:
					continue
				var buy_p: int = visit_s.get_item_buy_price(fspec, item_catalog)
				if buy_p <= lord.gold and buy_p < best_price:
					best_price = buy_p
					best_fid = fid
					best_rations = maxf(1.0, float(fspec.get("rations", 14.0)))
			if best_fid.is_empty():
				break
			lord.gold -= best_price
			visit_s.market_stock[best_fid] = maxi(0, visit_s.get_market_stock(best_fid) - 1)
			lord.add_item(best_fid, 1)
			cur_rations += best_rations

		# Emergency fallback only if town market had almost no food so lords never deadlock
		if cur_rations < 3.0 * daily_need:
			var need_em: float = 4.0 * daily_need - cur_rations
			var em_fid: String = _pick_regional_food_id(lord.faction_id)
			if not em_fid.is_empty() and need_em > 0.1:
				lord.add_food_rations(em_fid, need_em, item_catalog)
	elif visit_s != null and visit_s.kind == "castle" and visit_s.faction_id == lord.faction_id:
		garrison.ensure_granary(self, visit_s)
		var min_reserve: float = visit_s.food_store_max * 0.40
		var cur_rations: float = lord.get_total_food_rations(item_catalog)
		var target_rations: float = 8.0 * daily_need
		if visit_s.food_store > min_reserve and cur_rations < target_rations:
			var take_r: float = minf(visit_s.food_store - min_reserve, target_rations - cur_rations)
			if take_r > 0.5:
				visit_s.food_store = maxf(0.0, visit_s.food_store - take_r)
				var rfid: String = _pick_regional_food_id(lord.faction_id)
				if not rfid.is_empty():
					lord.add_food_rations(rfid, take_r, item_catalog)
					cur_rations += take_r
		if cur_rations < 3.0 * daily_need:
			var need_em: float = 4.0 * daily_need - cur_rations
			var em_fid: String = _pick_regional_food_id(lord.faction_id)
			if not em_fid.is_empty() and need_em > 0.1:
				lord.add_food_rations(em_fid, need_em, item_catalog)
	else:
		_seed_npc_party_supplies(lord)
		return

	var msum: Dictionary = lord.get_mount_summary(registry, item_catalog)
	var cur_pack: int = int(msum.get("pack_count", 0))
	if cur_pack < 2 and item_catalog.has_item("pack_mule"):
		lord.add_item("pack_mule", 2 - cur_pack)
	if int(msum.get("total_riding", 0)) < 1 and item_catalog.has_item("riding_horse"):
		lord.add_item("riding_horse", 1)


func _respawn_lord_at_home(lord: CampaignParty) -> void:
	if lord == null:
		return
	lord.respawn_timer_hours = 0.0
	lord.active_battle_id = ""
	var home_s: CampaignSettlement = get_settlement(lord.home_settlement_id)
	if home_s == null:
		home_s = _find_faction_town(lord.faction_id)
	var base_p: Vector2 = home_s.pos if home_s != null else lord.home_pos
	lord.pos = _pick_passable_point_near(base_p, 8.0, 10.0)
	lord.troops.clear()
	lord.inventory.clear()
	lord.food_partial_rations.clear()
	for lh in lord.heroes:
		lh.alive = true
		lh.resilient = true
		lh.wounded_days = 0.0
		lh.hp_ratio = 1.0
	var start_n: int = maxi(18, int(round(float(lord.target_troop_count) * 0.78)))
	_add_weighted_troops_from_pool(lord, lord.lord_retinue_pool, start_n)
	_seed_npc_party_supplies(lord)
	_set_lord_navigation_intent(lord, "patrol")
	lord.target_pos = _pick_lord_patrol_target(lord)
	_log_event("领主动态：%s 重整旗鼓，率 %d 人重新出征巡防！" % [lord.name_zh, lord.get_total_troops()], "info")


func _respawn_caravan_at_home(caravan: CampaignParty) -> void:
	if caravan == null:
		return
	caravan.respawn_timer_hours = 0.0
	caravan.active_battle_id = ""
	var home_s: CampaignSettlement = get_settlement(caravan.home_settlement_id)
	if home_s == null:
		home_s = _find_faction_town(caravan.faction_id)
	var base_p: Vector2 = home_s.pos if home_s != null else caravan.home_pos
	caravan.pos = terrain.clamp_to_passable(base_p + Vector2(2.6, -2.2))
	caravan.caravan_origin_id = home_s.id if home_s != null else ""
	caravan.caravan_dest_id = ""
	caravan.gold = int(rules.get("caravan_starting_gold", 1200))
	caravan.troops.clear()
	caravan.inventory.clear()
	caravan.inventory_avg_cost.clear()
	caravan.food_partial_rations.clear()
	if item_catalog.has_item("pack_mule"):
		caravan.add_item("pack_mule", 4)
	_add_weighted_troops_from_pool(caravan, caravan.lord_retinue_pool, caravan.target_troop_count)
	_top_up_caravan_travel_rations(caravan)
	caravan.rest_timer_hours = 2.0
	caravan.ai_state = "rest"
	_log_event("商道重开：%s 在 %s 整备完毕，即将再度启程！" % [
		caravan.name_zh, home_s.name_zh if home_s != null else "主城"
	], "info")


func _auto_upgrade_lord_troops(lord: CampaignParty, max_upgrades: int) -> void:
	var left: int = max_upgrades
	for st in lord.troops.duplicate(true):
		if left <= 0:
			break
		var uid: String = String(st.get("unit_id", ""))
		var can_n: int = lord.get_upgradable_count(uid, registry, rules)
		if can_n <= 0:
			continue
		var udef: Dictionary = registry.get_unit(uid)
		var ups: Array = udef.get("upgrade_to", []) as Array
		if ups.is_empty():
			continue
		var pick_to: String = String(ups[rng.randi_range(0, ups.size() - 1)])
		var do_n: int = mini(left, can_n)
		lord.gold = maxi(lord.gold, 500)
		var res: Dictionary = lord.upgrade_troop(uid, pick_to, do_n, registry, rules)
		if bool(res.get("ok", false)):
			left -= int(res.get("upgraded", 0))


func _add_weighted_troops_from_pool(party: CampaignParty, pool: Array[Dictionary], total_count: int) -> void:
	if party == null or total_count <= 0:
		return
	var valid_pool: Array[Dictionary] = []
	var weight_sum: int = 0
	for entry in pool:
		var uid: String = String(entry.get("unit_id", ""))
		var w: int = maxi(1, int(entry.get("weight", 1)))
		if registry.has_unit(uid):
			valid_pool.append({"unit_id": uid, "weight": w})
			weight_sum += w
	if valid_pool.is_empty():
		var t1: String = CampaignSettlement._find_faction_t1_unit(registry, party.faction_id)
		party.add_troops(t1, total_count)
		return
	for _i in range(total_count):
		var roll: int = rng.randi_range(1, weight_sum)
		var acc: int = 0
		for vp in valid_pool:
			acc += int(vp["weight"])
			if roll <= acc:
				party.add_troops(String(vp["unit_id"]), 1)
				break


func _find_nearest_faction_settlement(fid: String, from_pos: Vector2, fallback_id: String = "", prefer_town: bool = false) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = INF
	var best_town: CampaignSettlement = null
	var best_town_d: float = INF
	for s in settlements:
		if s.faction_id != fid or s.kind == "village":
			continue
		var d: float = s.pos.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = s
		if prefer_town and s.kind == "town" and d < best_town_d:
			best_town_d = d
			best_town = s
	if prefer_town and best_town != null:
		return best_town
	if best != null:
		return best
	var fallback: CampaignSettlement = get_settlement(fallback_id)
	return fallback if fallback != null and fallback.faction_id == fid and fallback.kind != "village" else null


func _pick_lord_patrol_target(lord: CampaignParty) -> Vector2:
	var own_s: Array[CampaignSettlement] = []
	for s in settlements:
		if s.faction_id == lord.faction_id:
			own_s.append(s)
	if not own_s.is_empty() and rng.randf() < 0.65:
		var chosen: CampaignSettlement = own_s[rng.randi_range(0, own_s.size() - 1)]
		return _pick_passable_point_near(chosen.pos, 10.0)
	return _pick_passable_point_near(lord.home_pos, lord.patrol_radius)


func _replenish_bandits(initial_fill: bool) -> void:
	var max_total: int = int(rules.get("max_bandits_on_map", 22))
	var base_daily_cap: int = maxi(2, int(rules.get("daily_bandit_respawn_cap", 3)))
	var daily_cap: int = base_daily_cap + 2 if bandits.size() < int(max_total * 0.55) else base_daily_cap
	var spawned_this_tick: int = 0
	var tmpl_n: int = bandit_templates.size()
	if tmpl_n <= 0:
		return
	var start_idx: int = 0 if initial_fill else (last_daily_tick_day % tmpl_n)
	for step_i in range(tmpl_n):
		var tmpl: Dictionary = bandit_templates[(start_idx + step_i) % tmpl_n] as Dictionary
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
				bandit_by_id[b.id] = b
				cur += 1
				spawned_this_tick += 1
				if not initial_fill and spawned_this_tick >= daily_cap:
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

	var max_bosses: int = int(hero_rules.get("max_bandit_bosses_on_map", 4))
	var boss_chance: float = float(hero_rules.get("bandit_boss_spawn_chance", 0.14))
	if not bandit_boss_templates.is_empty() and _count_bandit_bosses_on_map() < max_bosses and b.get_total_troops() >= 12:
		if rng.randf() < boss_chance:
			var boss_tmpl: Dictionary = _pick_bandit_boss_template(b.faction_id, b.template_id)
			if not boss_tmpl.is_empty():
				var boss_h: CampaignHero = CampaignHero.create_from_template(boss_tmpl, true, "boss_%s_%d" % [b.id, _next_bandit_seq])
				b.heroes.append(boss_h)
				b.name_zh = "【匪首】%s" % b.name_zh
				b.loot_mult *= 1.35
	_seed_npc_party_supplies(b, not b.heroes.is_empty())
	return b


# =========================================================================
# NPC Party Supplies & Real Post-Battle Inventory Looting
# =========================================================================

func _pick_regional_food_id(region_faction: String) -> String:
	if item_catalog == null or not item_catalog.is_loaded():
		return ""
	var matches: Array[String] = []
	var all_food: Array[String] = []
	for fspec in item_catalog.get_food_items():
		var fid: String = String(fspec.get("id", ""))
		if fid.is_empty():
			continue
		all_food.append(fid)
		var prods: Array = fspec.get("producer_factions", []) as Array
		if prods.has(registry.faction_culture(region_faction)):
			matches.append(fid)
	if not matches.is_empty():
		return matches[rng.randi_range(0, matches.size() - 1)]
	if not all_food.is_empty():
		return all_food[rng.randi_range(0, all_food.size() - 1)]
	return ""


func _pick_regional_trade_id(region_faction: String) -> String:
	if item_catalog == null or not item_catalog.is_loaded():
		return ""
	var matches: Array[String] = []
	var all_trade: Array[String] = []
	for tspec in item_catalog.get_items_by_category("trade"):
		var tid: String = String(tspec.get("id", ""))
		if tid.is_empty():
			continue
		all_trade.append(tid)
		var prods: Array = tspec.get("producer_factions", []) as Array
		if prods.has(registry.faction_culture(region_faction)):
			matches.append(tid)
	if not matches.is_empty():
		return matches[rng.randi_range(0, matches.size() - 1)]
	if not all_trade.is_empty():
		return all_trade[rng.randi_range(0, all_trade.size() - 1)]
	return ""


func _top_up_caravan_travel_rations(caravan: CampaignParty) -> void:
	## Keeps open travel rations on caravans without polluting sellable cargo counts.
	if caravan == null or item_catalog == null or not item_catalog.has_item("grain"):
		return
	var cur_open: float = float(caravan.food_partial_rations.get("grain", 0.0))
	if cur_open < 12.0:
		caravan.food_partial_rations["grain"] = 14.0


func _seed_npc_party_supplies(party: CampaignParty, is_boss: bool = false) -> void:
	## Gives every NPC party real food, regional goods, and mounts matching its role & faction.
	if party == null or item_catalog == null or not item_catalog.is_loaded():
		return
	var fid: String = party.faction_id
	var troops_n: int = party.get_total_troops()

	if party.kind == "lord":
		# Lords carry ~12 days of varied regional military rations + baggage animals
		var target_days: float = 12.0
		var daily_need: float = _get_lord_daily_food_need(party)
		var cur_rations: float = party.get_total_food_rations(item_catalog)
		var need_rations: float = maxf(0.0, target_days * daily_need - cur_rations)
		var packs_needed: int = mini(24, int(ceil(need_rations / 15.0)))
		for _p in range(packs_needed):
			var food_id: String = _pick_regional_food_id(fid)
			if not food_id.is_empty():
				party.add_item(food_id, 1)
		var msum: Dictionary = party.get_mount_summary(registry, item_catalog)
		var cur_pack: int = int(msum.get("pack_count", 0))
		if cur_pack < 2 and item_catalog.has_item("pack_mule"):
			party.add_item("pack_mule", 2 - cur_pack)
		if int(msum.get("total_riding", 0)) < 1 and item_catalog.has_item("riding_horse"):
			party.add_item("riding_horse", 1)
		return

	if party.kind == "bandit":
		# Regional food packs scaled to band size (1-3 packs)
		var food_packs: int = clampi(1 + troops_n / 10, 1, 3) + (1 if is_boss else 0)
		for _f in range(food_packs):
			var food_id: String = _pick_regional_food_id(fid)
			if not food_id.is_empty():
				party.add_item(food_id, 1)
		# Stolen trade goods (always on bosses or high-loot bands; ~48% on regular raiders)
		var trade_chance: float = 1.0 if (is_boss or party.loot_mult >= 1.25) else 0.48
		if rng.randf() < trade_chance:
			var trade_id: String = _pick_regional_trade_id(fid)
			if not trade_id.is_empty():
				var t_qty: int = rng.randi_range(1, 3 if is_boss else 2)
				party.add_item(trade_id, t_qty)
		# Mounts / pack animals (mounted steppe/desert raiders or larger bands/bosses)
		var has_mounted_troops: bool = false
		for st in party.troops:
			var udef: Dictionary = registry.get_unit(String(st.get("unit_id", "")))
			if bool(udef.get("mounted", false)):
				has_mounted_troops = true
				break
		if has_mounted_troops and (is_boss or rng.randf() < 0.45):
			if item_catalog.has_item("riding_horse"):
				party.add_item("riding_horse", 1)
		elif (is_boss or troops_n >= 12) and rng.randf() < 0.35 and item_catalog.has_item("pack_mule"):
			party.add_item("pack_mule", 1)


func _loot_party_inventory(
	winner: CampaignParty,
	loser: CampaignParty,
	capture_prob: float,
	preserve_min_food: int = 0,
	exclude_mounts: bool = false
) -> Array[Dictionary]:
	## Transfers real surviving items from loser.inventory to winner.inventory.
	## Preserves base_price cost basis on player so looted items never break Trade XP anti-exploit.
	if winner == null or loser == null or item_catalog == null or loser.inventory.is_empty():
		return []
	var prob: float = clampf(capture_prob, 0.0, 1.0)
	var food_left: int = 0
	if preserve_min_food > 0:
		for fid_var in loser.inventory.keys():
			var fspec: Dictionary = item_catalog.get_item(String(fid_var))
			if String(fspec.get("category", "")) == "food":
				food_left += loser.get_item_count(String(fid_var))

	var taken_map: Dictionary = {} # item_id -> int
	var keys_snap: Array = loser.inventory.keys()
	for iid_var in keys_snap:
		var iid: String = String(iid_var)
		var spec: Dictionary = item_catalog.get_item(iid)
		if spec.is_empty():
			continue
		var cat: String = String(spec.get("category", ""))
		if exclude_mounts and cat == "mount":
			continue
		var qty: int = loser.get_item_count(iid)
		if qty <= 0:
			continue
		var taken: int = 0
		for _u in range(qty):
			if cat == "food" and preserve_min_food > 0 and (food_left - taken) <= preserve_min_food:
				break
			if rng.randf() < prob:
				taken += 1
		if taken <= 0:
			continue
		var removed: int = loser.remove_item(iid, taken)
		if removed <= 0:
			continue
		if cat == "food":
			food_left = maxi(0, food_left - removed)
		if winner == player:
			var base_p: float = float(spec.get("base_price", 30))
			winner.record_item_purchase(iid, removed, int(round(base_p * float(removed))), base_p)
		winner.add_item(iid, removed)
		taken_map[iid] = int(taken_map.get(iid, 0)) + removed

	return _build_item_summary_array(taken_map)


func _build_item_summary_array(item_counts: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if item_catalog == null:
		return out
	# Keep stable order: trade goods -> mounts -> food
	var cat_order: Dictionary = {"trade": 0, "mount": 1, "food": 2}
	for iid_var in item_counts.keys():
		var iid: String = String(iid_var)
		var cnt: int = int(item_counts[iid])
		if cnt <= 0:
			continue
		var spec: Dictionary = item_catalog.get_item(iid)
		if spec.is_empty():
			continue
		out.append({
			"item_id": iid,
			"name_zh": String(spec.get("name_zh", iid)),
			"category": String(spec.get("category", "food")),
			"count": cnt,
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var oa: int = int(cat_order.get(String(a["category"]), 9))
		var ob: int = int(cat_order.get(String(b["category"]), 9))
		if oa != ob:
			return oa < ob
		return int(a["count"]) > int(b["count"])
	)
	return out


func _format_captured_items_zh(items: Array[Dictionary], max_show: int = 4) -> String:
	if items.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	var lim: int = mini(max_show, items.size())
	for i in range(lim):
		var it: Dictionary = items[i]
		parts.append("%s ×%d" % [String(it.get("name_zh", it.get("item_id", ""))), int(it.get("count", 0))])
	if items.size() > lim:
		parts.append("等%d种" % items.size())
	return "、".join(parts)


func format_party_inventory_preview(party: CampaignParty, max_show: int = 3) -> String:
	if party == null or party.inventory.is_empty():
		return ""
	return _format_captured_items_zh(_build_item_summary_array(party.inventory), max_show)


func _count_bandit_bosses_on_map() -> int:
	var n: int = 0
	for b in bandits:
		if not b.get_living_heroes().is_empty():
			n += 1
	return n


func _pick_bandit_boss_template(region_faction: String, bandit_template_id: String = "") -> Dictionary:
	if not bandit_template_id.is_empty():
		var exact_matches: Array[Dictionary] = []
		for tmpl_var in bandit_boss_templates:
			var tmpl: Dictionary = tmpl_var as Dictionary
			var bts: Array = tmpl.get("bandit_templates", []) as Array
			if bts.has(bandit_template_id):
				exact_matches.append(tmpl)
		if not exact_matches.is_empty():
			return exact_matches[rng.randi_range(0, exact_matches.size() - 1)]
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
		var target_town: CampaignSettlement = null
		if not h.home_town_id.is_empty():
			var ht: CampaignSettlement = get_settlement(h.home_town_id)
			if ht != null and ht.kind == "town":
				target_town = ht
		if target_town == null:
			target_town = _find_faction_town(h.faction_id)
		if target_town == null:
			target_town = towns[town_idx % towns.size()]
		target_town.tavern_companions.append(h)
		town_idx += 1


func _remove_bandit_by_id(bandit_id: String) -> void:
	bandit_by_id.erase(bandit_id)
	for i in range(bandits.size() - 1, -1, -1):
		if bandits[i].id == bandit_id:
			bandits.remove_at(i)
			return


func _find_faction_town(fid: String) -> CampaignSettlement:
	for s in settlements:
		if s.kind == "town" and s.faction_id == fid:
			return s
	return settlements[0] if not settlements.is_empty() else null


func _find_nearest_town(from_pos: Vector2, accessible_only: bool = false) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = INF
	for s in settlements:
		if s.kind != "town" or (accessible_only and is_faction_hostile_to_player(s.faction_id)):
			continue
		var d: float = s.pos.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = s
	return best


func _generate_town_bounty(town: CampaignSettlement) -> Dictionary:
	var fdef: Dictionary = registry.get_faction(town.faction_id)
	var fname: String = String(fdef.get("name_zh", town.faction_id))
	var req_n: int = rng.randi_range(2, 3)
	var reward_g: int = 240 + req_n * 110
	var reward_r: int = 8 + req_n * 4
	var tgt_fac: String = town.faction_id
	var tgt_lbl: String = "%s境内盗匪" % fname
	if town.faction_id == "whitegull":
		tgt_fac = ""
		tgt_lbl = "沿海与商道流寇盗匪"
	return {
		"issuer_settlement_id": town.id,
		"issuer_name_zh": town.name_zh,
		"target_faction": tgt_fac,
		"target_label_zh": tgt_lbl,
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
			var payout_g: int = int(round(float(active_bounty["reward_gold"]) * float(get_player_modifiers().get("bounty_gold_mult", 1.0))))
			return "悬赏目标已达成（%d/%d）！可返回 %s 领取 %d 第纳尔赏金！" % [
				req, req, String(active_bounty["issuer_name_zh"]), payout_g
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


# =========================================================================
# Kingdom Wars, Diplomacy, Player Standing, Captive Lords, Raids & Quests
# (tuning: data/diplomacy.json, data/quests.json)
# =========================================================================

func _overworld_side_of(ob: OverworldBattle, party_id: String) -> String:
	if ob == null:
		return ""
	if ob.side_a_ids.has(party_id):
		return "a"
	if ob.side_b_ids.has(party_id):
		return "b"
	return ""


func _is_protected_npc_party(b: CampaignParty) -> bool:
	## Parties the map AI must leave alone so player quests stay completable.
	return b.kind == "militia" or b.template_id == "story_courier" or b.template_id.begins_with("quest_")


func is_party_hostile_to_player(p: CampaignParty) -> bool:
	if p == null or p.kind == "player" or p.is_player_caravan():
		return false
	if p.kind == "bandit" or p.kind == "militia":
		return true
	if is_tutorial_campaign:
		return false
	return diplomacy.is_faction_hostile_to_player(p.faction_id, get_faction_relation(p.faction_id), get_current_day())


func is_faction_hostile_to_player(fid: String) -> bool:
	return not is_tutorial_campaign and diplomacy.is_faction_hostile_to_player(fid, get_faction_relation(fid), get_current_day())


func _is_war_hostility_only(fid: String) -> bool:
	## True when the faction is hostile purely because it is at war with the player's liege (no personal feud).
	var hostile_rel: int = int(diplomacy.cfg("player_hostility").get("hostile_relation", -30))
	return get_faction_relation(fid) > hostile_rel and not diplomacy.player_liege.is_empty() \
		and diplomacy.is_at_war(diplomacy.player_liege, fid)


func get_kingdom_capital(fid: String) -> CampaignSettlement:
	if fid == CampaignCrown.REALM_ID:
		return crown.capital(self)
	for spec: Dictionary in (campaign_data.get("settlements", []) as Array):
		if String(spec["kind"]) == "town" and String(spec["faction_id"]) == fid:
			var original: CampaignSettlement = get_settlement(String(spec["id"]))
			if original != null and original.faction_id == fid:
				return original
			break
	var seat: CampaignSettlement = null
	for s in settlements:
		if s.kind == "town" and s.faction_id == fid and (seat == null or s.prosperity > seat.prosperity):
			seat = s
	return seat


func get_kingdom_ruler(fid: String) -> CampaignParty:
	if fid == CampaignCrown.REALM_ID:
		return null
	for spec: Dictionary in lord_templates:
		if String(spec["faction_id"]) == fid:
			var ruler: CampaignParty = get_lord(String(spec["id"]))
			if ruler != null and ruler.faction_id == fid and ruler.ai_state != "exile":
				return ruler
			break
	for lord in lords:
		if lord.faction_id == fid and lord.ai_state != "exile":
			return lord
	return null


func find_lord_for_settlement(s: CampaignSettlement) -> CampaignParty:
	if s == null:
		return null
	var owner: CampaignParty = get_lord(s.owner_lord_id)
	if owner != null and owner.faction_id == s.faction_id and owner.ai_state != "exile":
		return owner
	var nearest: CampaignParty = null
	var best_distance: float = INF
	for l in lords:
		if l.faction_id != s.faction_id or l.ai_state == "exile":
			continue
		if l.home_settlement_id == s.id:
			return l
		var d2: float = l.home_pos.distance_squared_to(s.pos)
		if d2 < best_distance:
			nearest = l
			best_distance = d2
	return nearest


func get_kingdom_strengths() -> Dictionary:
	var out: Dictionary = {}
	for k in diplomacy.kingdoms:
		out[k] = 0.0
	for l in lords:
		if out.has(l.faction_id) and l.is_active_on_map():
			out[l.faction_id] = float(out[l.faction_id]) + l.get_combat_strength(registry, hero_rules)
	if player != null and out.has(diplomacy.player_liege):
		var liege: String = diplomacy.player_liege
		out[liege] = float(out[liege]) + player.get_combat_strength(registry, hero_rules)
	return out


func get_kingdom_overview() -> Array[Dictionary]:
	## UI rows for the kingdom panel: relation, wars, strength, lords on the field.
	var strengths: Dictionary = get_kingdom_strengths()
	var out: Array[Dictionary] = []
	var day: int = get_current_day()
	for k in diplomacy.kingdoms:
		var fdef: Dictionary = registry.get_faction(k)
		var town_count: int = 0
		var castle_count: int = 0
		for s in settlements:
			if s.faction_id == k:
				town_count += int(s.kind == "town")
				castle_count += int(s.kind == "castle")
		var active_lords: int = 0
		var total_lords: int = 0
		for l in lords:
			if l.faction_id == k:
				total_lords += 1
				if l.is_active_on_map():
					active_lords += 1
		var wars_zh: PackedStringArray = PackedStringArray()
		for e in diplomacy.get_enemies(k):
			var w: Dictionary = diplomacy.get_war(k, e)
			wars_zh.append("%s（%d 天，战绩 %d:%d）" % [
				String(registry.get_faction(e).get("name_zh", e)), maxi(0, day - int(w.get("start_day", day))),
				diplomacy.get_score_for(k, e), diplomacy.get_score_for(e, k),
			])
		out.append({
			"faction_id": k,
			"name_zh": String(fdef.get("name_zh", k)),
			"color": String(fdef.get("primary_color", "#888888")),
			"relation": get_faction_relation(k),
			"hostile": is_faction_hostile_to_player(k),
			"strength": float(strengths.get(k, 0.0)),
			"lords_active": active_lords,
			"lords_total": total_lords,
			"settlement_count": town_count + castle_count,
			"town_count": town_count,
			"castle_count": castle_count,
			"extinct": diplomacy.is_extinct(k),
			"wars_zh": wars_zh,
			"is_liege": k == diplomacy.player_liege,
		})
	return out


func reset_encyclopedia_state() -> void:
	intel.reset(encyclopedia_rules)
	chronicle.reset(encyclopedia_rules)
	encyclopedia_bookmarks.clear()
	_encyclopedia = null


func get_encyclopedia() -> CampaignEncyclopedia:
	if _encyclopedia == null:
		_encyclopedia = CampaignEncyclopedia.new()
		_encyclopedia.configure(registry)
	return _encyclopedia


func is_encyclopedia_ref(key: String) -> bool:
	return get_encyclopedia().has_entry(key, self)


func toggle_encyclopedia_bookmark(key: String) -> bool:
	if key.begins_with("chronicle:") or not is_encyclopedia_ref(key):
		return false
	if encyclopedia_bookmarks.has(key):
		encyclopedia_bookmarks.erase(key)
		return false
	encyclopedia_bookmarks.append(key)
	return true


func restore_encyclopedia_bookmarks(saved: Variant) -> void:
	encyclopedia_bookmarks.clear()
	if not saved is Array:
		return
	for key: Variant in saved:
		if key is String and not key.begins_with("chronicle:") \
			and not encyclopedia_bookmarks.has(key) and is_encyclopedia_ref(key):
			encyclopedia_bookmarks.append(key)


func chronicle_party_ref(party_id: String) -> String:
	var hero: CampaignHero = null
	if player != null and party_id == player.id:
		hero = player.get_player_hero()
	else:
		var lord: CampaignParty = get_lord(party_id)
		if lord != null:
			hero = lord.get_primary_lord_hero()
	return "hero:" + hero.id if hero != null else ""


func record_chronicle(kind: String, message: String, refs: Array[String], details: Dictionary = {}) -> void:
	chronicle.record(get_current_day(), kind, message, refs, details)


func announce_war(aggressor: String, defender: String, why_zh: String) -> void:
	quests.cancel_invalid(self, get_current_day())
	var an: String = String(registry.get_faction(aggressor).get("name_zh", aggressor))
	var dn: String = String(registry.get_faction(defender).get("name_zh", defender))
	var msg: String = "⚔ %s向%s宣战！（%s）" % [an, dn, why_zh if not why_zh.is_empty() else "边境摩擦"]
	diplomacy.log_event(get_current_day(), msg, "danger")
	record_chronicle("war_declared", msg, ["kingdom:" + aggressor, "kingdom:" + defender])
	var liege: String = diplomacy.player_liege
	if liege == aggressor or liege == defender:
		var foe_n: String = dn if liege == aggressor else an
		msg += " 你效忠的王国已与%s开战，其领主与商队现为你的敌人。" % foe_n
	_log_event(msg, "danger")


func announce_peace(a: String, b: String, res: Dictionary) -> void:
	sieges.cancel_between(self, a, b)
	garrison.release_dungeon_lords_on_peace(self, a, b)
	village_raids.cancel_invalid(self)
	quests.cancel_invalid(self, get_current_day())
	var an: String = String(registry.get_faction(a).get("name_zh", a))
	var bn: String = String(registry.get_faction(b).get("name_zh", b))
	var payer: String = String(res.get("payer", ""))
	var tribute: int = int(res.get("tribute", 0))
	var tail: String = ""
	if tribute > 0 and not payer.is_empty():
		tail = "，%s赔付 %d 第纳尔" % [String(registry.get_faction(payer).get("name_zh", payer)), tribute]
	var msg: String = "☮ %s与%s议和停战%s。" % [an, bn, tail]
	diplomacy.log_event(get_current_day(), msg, "good")
	_log_event(msg, "good")
	record_chronicle("peace_signed", msg, ["kingdom:" + a, "kingdom:" + b])


func _add_war_score_for_defeat(winner_fid: String, loser: CampaignParty) -> void:
	if loser == null or not diplomacy.is_at_war(winner_fid, loser.faction_id):
		return
	var dc: Dictionary = diplomacy.cfg("diplomacy")
	var pts: int = int(dc.get("score_lord_defeated", 10)) if loser.kind == "lord" else int(dc.get("score_caravan_defeated", 4))
	diplomacy.add_war_score(winner_fid, loser.faction_id, pts)


func _on_war_battle_started(attacker: CampaignParty, defender: CampaignParty, ob: OverworldBattle) -> void:
	ob.label_zh = "⚔ %s vs %s" % [attacker.name_zh, defender.name_zh]
	var liege: String = diplomacy.player_liege
	if not liege.is_empty() and (attacker.faction_id == liege or defender.faction_id == liege) and not is_battle_spotted(ob):
		_log_event("战报：%s 与 %s 在远方交锋。" % [attacker.name_zh, defender.name_zh], "info")


func _process_kingdom_daily() -> void:
	var day: int = get_current_day()
	if diplomacy.enabled:
		var events: Array[Dictionary] = diplomacy.evaluate(rng, day, get_kingdom_strengths())
		for ev in events:
			if String(ev.get("kind", "")) == "war":
				announce_war(String(ev["a"]), String(ev["b"]), String(ev.get("why_zh", "")))
			else:
				announce_peace(String(ev["a"]), String(ev["b"]), ev)

	# Captive lords may slip away
	var esc_p: float = float(diplomacy.cfg("captivity").get("daily_escape_chance", 0.025))
	for i in range(diplomacy.captive_lords.size() - 1, -1, -1):
		if rng.randf() < esc_p:
			var c: Dictionary = diplomacy.captive_lords[i]
			_free_captive(i, 30.0, true)
			_log_event("被俘的 %s 趁夜色逃出了营地！" % String(c.get("name_zh", "领主")), "warn")

	# Standing upkeep: served days, contract renewal
	if diplomacy.player_status != "free" and not diplomacy.player_liege.is_empty():
		var lg: String = diplomacy.player_liege
		diplomacy.served_days[lg] = int(diplomacy.served_days.get(lg, 0)) + 1
		if diplomacy.player_status == "mercenary" and day >= diplomacy.contract_until_day:
			diplomacy.contract_until_day = day + int(diplomacy.rank_cfg("mercenary").get("contract_days", 30))
			_log_event("与%s的雇佣合同自动续约 %d 天。" % [
				String(registry.get_faction(lg).get("name_zh", lg)), int(diplomacy.rank_cfg("mercenary").get("contract_days", 30))
			], "info")

	quests.daily_tick(self, day)
	crown.check_ending(self)


func get_standing_weekly_income() -> Dictionary:
	## Preview of next payday's mercenary pay / fief income (UI + payroll).
	var out: Dictionary = {"pay": 0, "fief": 0, "merit_gold": 0, "garrison_wage": garrison.player_weekly_wage(self)}
	if diplomacy.player_status == "mercenary":
		var mc: Dictionary = diplomacy.rank_cfg("mercenary")
		out["pay"] = int(mc.get("weekly_base_pay", 60)) + int(mc.get("weekly_pay_per_soldier", 6)) * player.get_total_troops()
		out["merit_gold"] = diplomacy.merit * int(mc.get("merit_gold_per_point", 4))
	elif diplomacy.has_fief_rights():
		for sid in diplomacy.fief_ids:
			out["fief"] = int(out["fief"]) + fief_economy.fief_tax(self, get_settlement(sid))
		out["merit_gold"] = diplomacy.merit * int(diplomacy.rank_cfg("mercenary").get("merit_gold_per_point", 4))
	return out


func _process_kingdom_payroll() -> void:
	if diplomacy.player_status == "free":
		return
	var inc: Dictionary = get_standing_weekly_income()
	var total: int = int(inc["pay"]) + int(inc["fief"]) + int(inc["merit_gold"])
	if total <= 0:
		return
	player.gold += total
	var parts: PackedStringArray = PackedStringArray()
	if int(inc["pay"]) > 0:
		parts.append("军饷 %d" % int(inc["pay"]))
	if int(inc["fief"]) > 0:
		parts.append("封地收入 %d" % int(inc["fief"]))
	if int(inc["merit_gold"]) > 0:
		parts.append("战功赏金 %d（%d 点）" % [int(inc["merit_gold"]), diplomacy.merit])
	diplomacy.merit = 0
	_log_event("%s发放：%s，共 +%d 第纳尔。" % [
		String(registry.get_faction(diplomacy.player_liege).get("name_zh", "")), "、".join(parts), total
	], "gold")


# ---------------------------------------------------------------------------
# Player standing ladder
# ---------------------------------------------------------------------------

func get_rank_check(rank: String, fid: String) -> Dictionary:
	## {"ok", "reason"} for joining fid as "mercenary" or swearing fealty as "vassal".
	if is_tutorial_campaign:
		return {"ok": false, "reason": "演练模式中不可效忠王国"}
	if not diplomacy.is_kingdom(fid):
		return {"ok": false, "reason": "只有六大王国招募佣兵与封臣"}
	var fname: String = String(registry.get_faction(fid).get("name_zh", fid))
	var rel: int = get_faction_relation(fid)
	var rc: Dictionary = diplomacy.rank_cfg(rank)
	if diplomacy.has_fief_rights():
		return {"ok": false, "reason": "你已有封地或王国。"}
	if rank == "mercenary":
		if diplomacy.player_status == "mercenary":
			return {"ok": false, "reason": "已与%s签有雇佣合同" % String(registry.get_faction(diplomacy.player_liege).get("name_zh", ""))}
		if player.renown < int(rc.get("min_renown", 40)):
			return {"ok": false, "reason": "声望不足（%d/%d）" % [player.renown, int(rc.get("min_renown", 40))]}
		if rel < int(rc.get("min_relation", -10)):
			return {"ok": false, "reason": "与%s关系太差（%d）" % [fname, rel]}
		if bool(rc.get("requires_war", true)) and diplomacy.get_enemies(fid).is_empty():
			return {"ok": false, "reason": "%s眼下没有战事，不雇佣兵" % fname}
		return {"ok": true}
	if rank == "vassal":
		if diplomacy.player_status == "mercenary" and diplomacy.player_liege != fid:
			return {"ok": false, "reason": "需先解除与%s的雇佣合同" % String(registry.get_faction(diplomacy.player_liege).get("name_zh", ""))}
		if player.renown < int(rc.get("min_renown", 150)):
			return {"ok": false, "reason": "声望不足（%d/%d）" % [player.renown, int(rc.get("min_renown", 150))]}
		if rel < int(rc.get("min_relation", 20)):
			return {"ok": false, "reason": "与%s关系不足（%d/%d）" % [fname, rel, int(rc.get("min_relation", 20))]}
		var alt: Array = rc.get("min_days_served_or_relation", [14, 40]) as Array
		var need_days: int = int(alt[0]) if alt.size() > 0 else 14
		var alt_rel: int = int(alt[1]) if alt.size() > 1 else 40
		var served: int = int(diplomacy.served_days.get(fid, 0))
		if served < need_days and rel < alt_rel:
			return {"ok": false, "reason": "需为%s效力满 %d 天（当前 %d），或关系达到 %d" % [fname, need_days, served, alt_rel]}
		return {"ok": true}
	return {"ok": false, "reason": "未知身份"}


func set_player_banner_color(hex: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason_zh": "尚未初始化玩家战团。"}
	var norm_hex: String = BattleSetup.normalize_color_hex(hex)
	if norm_hex.is_empty():
		return {"ok": false, "reason_zh": "无效的旗帜颜色代码。"}
	player.color_hex = norm_hex
	if diplomacy.player_status == "king" and not crown.faction.is_empty():
		crown.faction["primary_color"] = norm_hex
		crown.faction["secondary_color"] = BattleSetup.derive_secondary_hex(norm_hex)
		crown._install_faction(self)
		for lord: CampaignParty in lords:
			if lord.faction_id == CampaignCrown.REALM_ID:
				lord.color_hex = norm_hex
	sync_player_caravan_allegiance()
	return {"ok": true, "color_hex": norm_hex, "message_zh": "战团旗帜色已更新。"}


func apply_player_battle_colors(setup: BattleSetup) -> void:
	if setup == null or player == null:
		return
	var pri_hex: String = BattleSetup.normalize_color_hex(player.color_hex)
	if pri_hex.is_empty():
		return
	setup.team_colors[0] = {
		"primary": pri_hex,
		"secondary": BattleSetup.derive_secondary_hex(pri_hex),
	}


func sync_player_caravan_allegiance() -> void:
	var faction: String = fief_economy.caravan_faction(self)
	var color: String = fief_economy.caravan_color(self)
	for caravan: CampaignParty in caravans:
		if caravan.is_player_caravan():
			caravan.faction_id = faction
			caravan.color_hex = color


func sign_mercenary_contract(fid: String) -> Dictionary:
	var chk: Dictionary = get_rank_check("mercenary", fid)
	if not bool(chk.get("ok", false)):
		return chk
	var day: int = get_current_day()
	diplomacy.set_status("mercenary", fid, day)
	sync_player_caravan_allegiance()
	sieges.validate_player_camp(self)
	quests.cancel_invalid(self, day)
	diplomacy.contract_until_day = day + int(diplomacy.rank_cfg("mercenary").get("contract_days", 30))
	var enemies: PackedStringArray = PackedStringArray()
	for e in diplomacy.get_enemies(fid):
		enemies.append(String(registry.get_faction(e).get("name_zh", e)))
	_log_event("与%s签订雇佣合同！按周领取军饷与战功赏金。当前敌国：%s。" % [
		String(registry.get_faction(fid).get("name_zh", fid)), "、".join(enemies) if not enemies.is_empty() else "无"
	], "gold")
	return {"ok": true}


func end_mercenary_contract() -> Dictionary:
	if diplomacy.player_status != "mercenary":
		return {"ok": false, "reason": "当前没有雇佣合同"}
	var fid: String = diplomacy.player_liege
	var pen: int = int(diplomacy.rank_cfg("mercenary").get("cancel_relation_penalty", 5))
	var early: bool = get_current_day() < diplomacy.contract_until_day
	_pay_out_merit()
	diplomacy.set_status("free", "", get_current_day())
	sync_player_caravan_allegiance()
	sieges.validate_player_camp(self)
	if early and pen > 0:
		change_faction_relation(fid, -pen)
	quests.cancel_invalid(self, get_current_day())
	_log_event("解除了与%s的雇佣合同%s。" % [String(registry.get_faction(fid).get("name_zh", fid)), ("（提前解约，关系 -%d）" % pen) if early else ""], "info")
	return {"ok": true}


func swear_vassal_oath(fid: String) -> Dictionary:
	var chk: Dictionary = get_rank_check("vassal", fid)
	if not bool(chk.get("ok", false)):
		return chk
	var day: int = get_current_day()
	_pay_out_merit()
	diplomacy.set_status("vassal", fid, day)
	sync_player_caravan_allegiance()
	sieges.validate_player_camp(self)
	quests.cancel_invalid(self, day)
	# Fief: the healthiest village of the realm, nearest the capital
	var cap: CampaignSettlement = get_kingdom_capital(fid)
	var best: CampaignSettlement = null
	var best_d: float = INF
	for s in settlements:
		if s.faction_id != fid or s.kind != "village":
			continue
		var d: float = s.pos.distance_to(cap.pos) if cap != null else 0.0
		if d < best_d:
			best_d = d
			best = s
	if best != null:
		conquest.grant_player_fief(self, best)
	var fname: String = String(registry.get_faction(fid).get("name_zh", fid))
	_log_event("★ 你向%s宣誓效忠，成为王国封臣！受封采邑「%s」，可主动截击敌国领主与商队、俘虏敌国领主。" % [
		fname, best.name_zh if best != null else "（无）"
	], "gold")
	return {"ok": true, "fief": best.id if best != null else ""}


func renounce_vassal() -> Dictionary:
	if diplomacy.player_status != "vassal":
		return {"ok": false, "reason": "你不是封臣"}
	var fid: String = diplomacy.player_liege
	var pen: int = int(diplomacy.rank_cfg("vassal").get("renounce_relation_penalty", 20))
	_pay_out_merit()
	armies.disband_player(self)
	conquest.release_player_fiefs(self)
	diplomacy.set_status("free", "", get_current_day())
	sync_player_caravan_allegiance()
	sieges.validate_player_camp(self)
	change_faction_relation(fid, -pen)
	quests.cancel_invalid(self, get_current_day())
	_log_event("你背弃誓言，交还采邑，脱离了%s（关系 -%d）。" % [String(registry.get_faction(fid).get("name_zh", fid)), pen], "warn")
	return {"ok": true}


func _pay_out_merit() -> void:
	if diplomacy.merit <= 0:
		return
	var g: int = diplomacy.merit * int(diplomacy.rank_cfg("mercenary").get("merit_gold_per_point", 4))
	player.gold += g
	_log_event("结清未发放的战功赏金 +%d 第纳尔。" % g, "gold")
	diplomacy.merit = 0


func _add_merit(pts: int, why_zh: String) -> void:
	if pts <= 0 or diplomacy.player_status == "free":
		return
	diplomacy.merit += pts
	diplomacy.total_merit += pts
	armies.add_merit(self, pts)
	_battle_notes.append("%s，战功 +%d" % [why_zh, pts])


func _on_player_attacked_party(p: CampaignParty) -> void:
	## Attacking a non-hostile lord/caravan immediately turns that faction hostile to the player;
	## attacking as an independent king starts a formal kingdom war; striking your own liege breaks the oath.
	if p == null or p.kind == "bandit" or p.kind == "militia" or is_tutorial_campaign:
		return
	var fid: String = p.faction_id
	var day: int = get_current_day()
	var ph: Dictionary = diplomacy.cfg("player_hostility")
	var hostile_rel: int = int(ph.get("hostile_relation", -30))
	var fname: String = String(registry.get_faction(fid).get("name_zh", fid))
	var king_starts_war: bool = diplomacy.player_status == "king" and diplomacy.is_kingdom(fid) \
		and fid != diplomacy.player_liege and not diplomacy.is_at_war(diplomacy.player_liege, fid)
	var already_hostile: bool = is_party_hostile_to_player(p)
	if already_hostile and not king_starts_war:
		return
	if fid == diplomacy.player_liege:
		var bpen: int = int(ph.get("betray_liege_relation_penalty", 40))
		armies.disband_player(self)
		conquest.release_player_fiefs(self)
		diplomacy.set_status("free", "", day)
		sync_player_caravan_allegiance()
		sieges.validate_player_camp(self)
		var b_now: int = change_faction_relation(fid, -bpen)
		if b_now > hostile_rel:
			change_faction_relation(fid, hostile_rel - b_now)
		quests.cancel_invalid(self, day)
		_log_event("⚠ 你对自己效忠的%s拔剑相向！誓约破裂，该国已视你为敌。" % fname, "danger")
		return
	var pen: int = int(ph.get("attack_neutral_relation_penalty", 25))
	var now_rel: int = get_faction_relation(fid)
	if not already_hostile:
		now_rel = change_faction_relation(fid, -pen)
		if now_rel > hostile_rel:
			now_rel = change_faction_relation(fid, hostile_rel - now_rel)
	if king_starts_war:
		var war_why: String = "背弃停战协定" if diplomacy.truce_days_left(diplomacy.player_liege, fid, day) > 0 else "不宣而战"
		if diplomacy.declare_war(diplomacy.player_liege, fid, day, war_why):
			announce_war(diplomacy.player_liege, fid, war_why)
	quests.cancel_invalid(self, day)
	var tail_zh: String = "，双方已正式开战" if king_starts_war else ("，该国已视你为敌" if is_faction_hostile_to_player(fid) else "")
	_log_event("⚠ 你攻击了%s的%s，关系降至 %d%s。" % [fname, p.name_zh, now_rel, tail_zh], "danger")


func _defeat_party_after_player_battle(p: CampaignParty) -> void:
	## The player beat this map party. Idempotent: a party already defeated / removed is skipped.
	if p == null:
		return
	var day: int = get_current_day()
	var fid: String = p.faction_id
	var mc: Dictionary = diplomacy.cfg("merit")
	match p.kind:
		"bandit":
			quests.on_party_defeated(self, p.id, "bandit", fid, day)
			_remove_bandit_by_id(p.id)
		"militia":
			_complete_village_raid(p)
			_remove_bandit_by_id(p.id)
		"lord":
			if p.respawn_timer_hours > 0.001:
				return
			var at_war: bool = not diplomacy.player_liege.is_empty() and diplomacy.is_at_war(diplomacy.player_liege, fid)
			var lh: CampaignHero = p.get_primary_lord_hero()
			var captured: bool = false
			if diplomacy.has_fief_rights() and lh != null and diplomacy.is_kingdom(fid):
				var cc: Dictionary = diplomacy.cfg("captivity")
				var chance: float = float(cc.get("base_capture_chance", 0.4)) + float(cc.get("vassal_capture_bonus", 0.15))
				captured = rng.randf() < chance
			lord_relations.note_defeated(p.id, captured)
			_defeat_lord(p, false)
			player.renown += 4
			if at_war:
				diplomacy.add_war_score(diplomacy.player_liege, fid, int(diplomacy.cfg("diplomacy").get("score_lord_defeated", 10)))
				_add_merit(int(mc.get("lord_defeated", 12)), "击败敌国领主 %s" % p.name_zh)
			if captured:
				diplomacy.captive_lords.append({
					"party_id": p.id, "hero_id": lh.id, "name_zh": lh.name_zh,
					"faction_id": fid, "level": lh.level, "day": day,
				})
				if at_war:
					diplomacy.add_war_score(diplomacy.player_liege, fid, int(diplomacy.cfg("diplomacy").get("score_lord_captured", 8)))
					_add_merit(int(mc.get("lord_captured", 10)), "俘获 %s" % lh.name_zh)
				_battle_notes.append("俘获了 %s！可在「王国」面板索取赎金（约 %d 第纳尔）或释放以换取好感。" % [lh.name_zh, get_captive_ransom(diplomacy.captive_lords.size() - 1)])
				_log_event("★ 俘获敌国领主 %s！" % lh.name_zh, "gold")
				record_chronicle("hero_captured", "战团俘获了%s。" % lh.name_zh,
					["hero:" + lh.id, chronicle_party_ref(player.id), "kingdom:" + fid])
			else:
				_battle_notes.append("%s 负伤败走，退回领地重整。" % p.name_zh)
			quests.on_party_defeated(self, p.id, "lord", fid, day)
		"caravan":
			if p.respawn_timer_hours > 0.001:
				return
			_defeat_caravan(p)
			if not diplomacy.player_liege.is_empty() and diplomacy.is_at_war(diplomacy.player_liege, fid):
				diplomacy.add_war_score(diplomacy.player_liege, fid, int(diplomacy.cfg("diplomacy").get("score_caravan_defeated", 4)))
				_add_merit(int(mc.get("caravan_defeated", 5)), "劫掠敌国商队 %s" % p.name_zh)
			_battle_notes.append("%s 溃散，货物尽归你手。" % p.name_zh)
			quests.on_party_defeated(self, p.id, "caravan", fid, day)


# ---------------------------------------------------------------------------
# Captive lords
# ---------------------------------------------------------------------------

func get_captive_ransom(idx: int) -> int:
	if idx < 0 or idx >= diplomacy.captive_lords.size():
		return 0
	var c: Dictionary = diplomacy.captive_lords[idx]
	var cc: Dictionary = diplomacy.cfg("captivity")
	var base: float = float(cc.get("ransom_gold_base", 400)) + float(cc.get("ransom_gold_per_level", 70)) * float(int(c.get("level", 1)))
	if diplomacy.has_fief_rights():
		base *= float(diplomacy.rank_cfg("vassal").get("lord_ransom_mult", 1.5))
	return int(round(base))


func _free_captive(idx: int, respawn_hours: float, escaped: bool = false) -> Dictionary:
	if idx < 0 or idx >= diplomacy.captive_lords.size():
		return {}
	var c: Dictionary = diplomacy.captive_lords[idx]
	diplomacy.captive_lords.remove_at(idx)
	var lord: CampaignParty = get_lord(String(c.get("party_id", "")))
	if lord != null:
		lord.respawn_timer_hours = maxf(1.0, respawn_hours)
		var note_zh: String = "%s趁夜逃脱了战团的拘押。" if escaped else "%s离开战团的拘押，获准回国。"
		record_chronicle("hero_released", note_zh % String(c.get("name_zh", lord.name_zh)),
			[chronicle_party_ref(lord.id), chronicle_party_ref(player.id), "kingdom:" + lord.faction_id])
	return c


func ransom_captive_lord(idx: int) -> Dictionary:
	if idx < 0 or idx >= diplomacy.captive_lords.size():
		return {"ok": false, "reason": "没有这名俘虏"}
	var gold: int = get_captive_ransom(idx)
	var c: Dictionary = _free_captive(idx, 36.0)
	var fid: String = String(c.get("faction_id", ""))
	var pen: int = int(diplomacy.cfg("player_hostility").get("ransom_lord_relation_penalty", 4))
	player.gold += gold
	if pen > 0:
		change_faction_relation(fid, -pen)
	_log_event("%s 的家族付清赎金 %d 第纳尔，领主被护送回国（关系 -%d）。" % [String(c.get("name_zh", "")), gold, pen], "gold")
	return {"ok": true, "gold": gold}


func release_captive_lord(idx: int) -> Dictionary:
	if idx < 0 or idx >= diplomacy.captive_lords.size():
		return {"ok": false, "reason": "没有这名俘虏"}
	var c: Dictionary = _free_captive(idx, 12.0)
	lord_relations.note_released(String(c["party_id"]))
	var fid: String = String(c.get("faction_id", ""))
	var gain: int = int(diplomacy.cfg("player_hostility").get("release_lord_relation_gain", 12))
	var now_rel: int = change_faction_relation(fid, gain)
	player.renown += 3
	_log_event("你以礼释放了 %s，%s上下感念你的骑士风度（关系 +%d → %d，声望 +3）。" % [
		String(c.get("name_zh", "")), String(registry.get_faction(fid).get("name_zh", fid)), gain, now_rel
	], "good")
	return {"ok": true, "relation": now_rel}


# ---------------------------------------------------------------------------
# Village raids
# ---------------------------------------------------------------------------

func is_settlement_raided(s: CampaignSettlement) -> bool:
	return s != null and s.raided_until_hour > campaign_hours


func get_raid_check(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "village":
		return {"ok": false, "reason": "只能劫掠村庄"}
	if is_tutorial_campaign:
		return {"ok": false, "reason": "演练模式中不可劫掠"}
	if is_settlement_raided(s):
		return {"ok": false, "reason": "这里刚被洗劫过，已无可抢之物"}
	if not is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "只能劫掠敌对王国的村庄"}
	if _is_war_hostility_only(s.faction_id) and diplomacy.player_status == "free":
		return {"ok": false, "reason": "需要效忠的王国与之交战"}
	if player.get_ready_troops() < 4:
		return {"ok": false, "reason": "至少需要 4 名健康士兵"}
	return {"ok": true, "militia": _village_militia_count(s)}


func _village_militia_count(s: CampaignSettlement) -> int:
	var rc: Dictionary = diplomacy.cfg("raid")
	return int(rc["militia_base"]) + roundi(float(rc["militia_per_prosperity"]) * s.prosperity)


func start_village_raid(settlement_id: String) -> Dictionary:
	## Raises the village militia as an encounter; beating it completes the raid (_complete_village_raid).
	var chk: Dictionary = get_raid_check(settlement_id)
	if not bool(chk.get("ok", false)):
		return chk
	var s: CampaignSettlement = get_settlement(settlement_id)
	_cleanup_raid_militia()
	var m: CampaignParty = build_village_militia(s)
	if m.get_total_troops() <= 0:
		return {"ok": false, "reason": "村庄无人防守（数据缺失）"}
	bandits.append(m)
	bandit_by_id[m.id] = m
	pending_settlement_id = ""
	stop_player()
	pending_encounter_bandit_id = m.id
	_aggression_applied_for = m.id
	_log_event("你下令劫掠 %s！%d 名民兵抄起草叉列阵抵抗。" % [s.name_zh, m.get_total_troops()], "danger")
	return {"ok": true, "party_id": m.id}


func build_village_militia(s: CampaignSettlement) -> CampaignParty:
	var m: CampaignParty = CampaignParty.new()
	m.id = "militia_%s" % s.id
	m.name_zh = "%s民兵" % s.name_zh
	m.kind = "militia"
	m.template_id = "village_militia"
	m.faction_id = s.faction_id
	m.color_hex = String(registry.get_faction(s.faction_id).get("primary_color", "#7D6B5D"))
	m.ai_tier = 1
	m.home_settlement_id = s.id
	m.pos = terrain.clamp_to_passable(s.pos + Vector2(1.6, 0.0))
	m.home_pos = m.pos
	m.target_pos = m.pos
	m.patrol_radius = 0.0
	var n: int = _village_militia_count(s)
	var t1: String = s.recruits_unit_id if registry.has_unit(s.recruits_unit_id) else CampaignSettlement._find_faction_t1_unit(registry, s.faction_id)
	var t0: String = CampaignSettlement._find_faction_t1_unit(registry, s.faction_id)
	if registry.has_unit(t1):
		m.add_troops(t1, maxi(1, n - n / 3))
	if registry.has_unit(t0):
		m.add_troops(t0, maxi(1, n / 3))
	return m


func _complete_village_raid(m: CampaignParty) -> void:
	var s: CampaignSettlement = get_settlement(m.home_settlement_id)
	if s == null:
		return
	var rc: Dictionary = diplomacy.cfg("raid")
	var loot: int = int(round(float(rc.get("loot_gold_base", 140)) + float(rc.get("loot_gold_per_prosperity", 120)) * s.prosperity))
	player.gold += loot
	var packs_arr: Array = rc.get("loot_food_packs", [2, 5]) as Array
	var packs: int = rng.randi_range(int(packs_arr[0]), int(packs_arr[1])) if packs_arr.size() >= 2 else 3
	var food_id: String = _pick_regional_food_id(s.faction_id)
	if not food_id.is_empty():
		player.add_item(food_id, packs)
	apply_village_raid_damage(s, diplomacy.player_liege, player.id)
	var pen: int = int(diplomacy.cfg("player_hostility").get("raid_relation_penalty", 10))
	change_faction_relation(s.faction_id, -pen)
	if not diplomacy.player_liege.is_empty() and diplomacy.is_at_war(diplomacy.player_liege, s.faction_id):
		_add_merit(int(diplomacy.cfg("merit").get("village_raided", 4)), "焚掠 %s" % s.name_zh)
	quests.on_village_raided(self, s.faction_id, get_current_day())
	var food_name: String = String(item_catalog.get_item(food_id).get("name_zh", food_id)) if not food_id.is_empty() else ""
	var msg: String = "劫掠 %s 得手：+%d 第纳尔%s，关系 -%d。" % [s.name_zh, loot, ("、%s ×%d" % [food_name, packs]) if not food_name.is_empty() else "", pen]
	_battle_notes.append(msg)
	_log_event(msg, "warn")


func apply_village_raid_damage(s: CampaignSettlement, attacker_faction: String, raider_id: String = "") -> void:
	var rc: Dictionary = diplomacy.cfg("raid")
	s.raided_until_hour = campaign_hours + float(rc["raided_hours"])
	s.prosperity = maxf(0.3, s.prosperity * (1.0 - float(rc["prosperity_loss"])))
	s.recruits_available = 0
	var refs: Array[String] = ["settlement:" + s.id, "kingdom:" + s.faction_id, chronicle_party_ref(raider_id)]
	if not attacker_faction.is_empty():
		refs.append("kingdom:" + attacker_faction)
	record_chronicle("village_raided", "%s遭到劫掠。" % s.name_zh, refs)
	if diplomacy.is_at_war(attacker_faction, s.faction_id):
		diplomacy.add_war_score(attacker_faction, s.faction_id, int(diplomacy.cfg("diplomacy").get("score_village_raided", 3)))


func _cleanup_raid_militia() -> void:
	for i in range(bandits.size() - 1, -1, -1):
		if bandits[i].kind == "militia" and bandits[i].id != pending_encounter_bandit_id:
			bandit_by_id.erase(bandits[i].id)
			bandits.remove_at(i)


# ---------------------------------------------------------------------------
# Overworld battle side choice for the player
# ---------------------------------------------------------------------------

func _side_attitude(ids: Array[String]) -> Dictionary:
	var hostile: bool = false
	var friendly: bool = false
	var bandit: bool = false
	for pid in ids:
		var p: CampaignParty = get_ai_party(pid)
		if p == null:
			continue
		if p.kind == "bandit" or p.kind == "militia":
			bandit = true
		if is_party_hostile_to_player(p):
			hostile = true
		elif not diplomacy.player_liege.is_empty() and p.faction_id == diplomacy.player_liege:
			friendly = true
	return {"hostile": hostile, "friendly": friendly, "bandit": bandit}


func _side_label(ids: Array[String]) -> String:
	var names: PackedStringArray = PackedStringArray()
	for pid in ids:
		var p: CampaignParty = get_ai_party(pid)
		if p != null:
			names.append(p.name_zh)
	return "、".join(names)


func get_join_side_info(ob: OverworldBattle) -> Dictionary:
	## {"side": "a"|"b"|"" (auto choice), "can_join", "needs_choice", "label_a", "label_b", "reason"}
	var info: Dictionary = {"side": "", "can_join": true, "needs_choice": false, "reason": ""}
	if ob == null:
		info["can_join"] = false
		return info
	info["label_a"] = _side_label(ob.side_a_ids)
	info["label_b"] = _side_label(ob.side_b_ids)
	var att_a: Dictionary = _side_attitude(ob.side_a_ids)
	var att_b: Dictionary = _side_attitude(ob.side_b_ids)
	var ha: bool = bool(att_a["hostile"])
	var hb: bool = bool(att_b["hostile"])
	if bool(att_a["bandit"]) and bool(att_b["bandit"]):
		info["can_join"] = false
		info["reason"] = "两伙盗匪火并，与你无关"
	elif ha and hb:
		# Both sides hate us: help whoever is not bandits, else stay out
		if bool(att_b["bandit"]):
			info["side"] = "a" if not bool(att_a["bandit"]) and not ha else ""
		info["can_join"] = not String(info["side"]).is_empty()
		if not bool(info["can_join"]):
			info["reason"] = "交战双方都与你为敌"
	elif hb:
		info["side"] = "a"
	elif ha:
		info["side"] = "b"
	elif bool(att_a["friendly"]) != bool(att_b["friendly"]):
		info["side"] = "a" if bool(att_a["friendly"]) else "b"
	else:
		info["needs_choice"] = true
	return info


# ---------------------------------------------------------------------------
# Quest support (CampaignQuests calls these)
# ---------------------------------------------------------------------------

func notify_settlement_entered(settlement_id: String) -> void:
	var site: CampaignSettlement = get_settlement(settlement_id)
	if site != null and not is_faction_hostile_to_player(site.faction_id):
		intel.record_settlement_intel(self, site)
	quests.on_settlement_entered(self, settlement_id, get_current_day())


func pick_bandit_template_for_region(fid: String) -> Dictionary:
	var matches: Array[Dictionary] = []
	for t_var in bandit_templates:
		var t: Dictionary = t_var as Dictionary
		if String(t.get("region_faction", "")) == fid:
			matches.append(t)
	if matches.is_empty():
		for t_var2 in bandit_templates:
			matches.append(t_var2 as Dictionary)
	if matches.is_empty():
		return {}
	return matches[rng.randi_range(0, matches.size() - 1)]


func spawn_quest_bandits(template_id: String, near: CampaignSettlement, q: Dictionary) -> CampaignParty:
	if near == null:
		return null
	var tmpl: Dictionary = {}
	for t_var in bandit_templates:
		if String((t_var as Dictionary).get("id", "")) == template_id:
			tmpl = (t_var as Dictionary).duplicate(true)
	if tmpl.is_empty():
		return null
	var qt: Dictionary = quests.templates().get(String(q.get("type", "bandit_lair")), {}) as Dictionary
	var dist_arr: Array = qt.get("spawn_distance", [10.0, 18.0]) as Array
	var dist: float = rng.randf_range(float(dist_arr[0]), float(dist_arr[1])) if dist_arr.size() >= 2 else 14.0
	var ang: float = rng.randf_range(0.0, TAU)
	var spot: Vector2 = terrain.clamp_to_passable(near.pos + Vector2(cos(ang), sin(ang)) * dist)
	tmpl["spawn_center"] = [spot.x, spot.y]
	tmpl["spawn_radius"] = 3.0
	tmpl["patrol_radius"] = 6.0
	var b: CampaignParty = _spawn_bandit_from_template(tmpl)
	if b == null:
		return null
	b.template_id = "quest_%s" % template_id
	b.pos = _pick_passable_point_near(spot, 3.0)
	b.home_pos = spot
	b.name_zh = "【委托】%s" % b.name_zh
	b.encounter_cooldown = 2.0
	bandits.append(b)
	bandit_by_id[b.id] = b
	return b


func despawn_quest_party(party_id: String) -> void:
	var b: CampaignParty = get_bandit(party_id)
	if b != null and not b.is_in_overworld_battle() and pending_encounter_bandit_id != party_id:
		_remove_bandit_by_id(party_id)


func ensure_story_courier() -> CampaignParty:
	var cc: Dictionary = quests.main_cfg().get("courier", {}) as Dictionary
	var pid: String = String(cc.get("party_id", "story_blackfeather"))
	var existing: CampaignParty = get_bandit(pid)
	if existing != null:
		return existing
	var center_arr: Array = cc.get("center", [30.0, -48.0]) as Array
	var center: Vector2 = Vector2(float(center_arr[0]), float(center_arr[1])) if center_arr.size() >= 2 else Vector2.ZERO
	var b: CampaignParty = CampaignParty.new()
	b.id = pid
	b.name_zh = String(cc.get("name_zh", "黑羽密使"))
	b.kind = "bandit"
	b.template_id = "story_courier"
	b.faction_id = "crownlands" if registry.get_all_faction_ids().has("crownlands") else "outlaws"
	b.color_hex = "#2B2B33"
	b.ai_tier = 3
	b.loot_mult = 1.6
	b.home_pos = terrain.clamp_to_passable(center)
	b.patrol_radius = float(cc.get("radius", 10.0))
	b.pos = _pick_passable_point_near(b.home_pos, b.patrol_radius * 0.5)
	b.target_pos = b.pos
	for t_var in (cc.get("troops", []) as Array):
		var t: Dictionary = t_var as Dictionary
		if registry.has_unit(String(t.get("unit_id", ""))):
			b.add_troops(String(t["unit_id"]), int(t.get("count", 1)))
	var boss_id: String = String(cc.get("boss_template_id", ""))
	for bt_var in bandit_boss_templates:
		if String((bt_var as Dictionary).get("id", "")) == boss_id:
			b.heroes.append(CampaignHero.create_from_template(bt_var as Dictionary, true, "boss_%s" % pid))
			break
	if b.get_total_troops() <= 0:
		return null
	_seed_npc_party_supplies(b, true)
	bandits.append(b)
	bandit_by_id[b.id] = b
	return b


func sanitize_kingdom_state() -> void:
	## Post-load consistency: captive lords must exist & stay off the map; fief must belong to the liege.
	for i in range(diplomacy.captive_lords.size() - 1, -1, -1):
		var c: Dictionary = diplomacy.captive_lords[i]
		var lord: CampaignParty = get_lord(String(c.get("party_id", "")))
		if lord == null or diplomacy.is_extinct(lord.faction_id) or lord.ai_state == "exile":
			diplomacy.captive_lords.remove_at(i)
		elif lord.respawn_timer_hours <= 0.001:
			lord.respawn_timer_hours = float(rules.get("lord_respawn_hours", 60.0))
			lord.troops.clear()
	for site_d: CampaignSettlement in settlements:
		garrison.ensure_granary(self, site_d)
		for j in range(site_d.dungeon_lords.size() - 1, -1, -1):
			var dl: Dictionary = site_d.dungeon_lords[j]
			var dlord: CampaignParty = get_lord(String(dl.get("lord_id", "")))
			if dlord == null or diplomacy.is_extinct(dlord.faction_id) or dlord.ai_state == "exile":
				site_d.dungeon_lords.remove_at(j)
			elif dlord.respawn_timer_hours <= 0.001:
				dlord.respawn_timer_hours = float(rules.get("lord_respawn_hours", 60.0))
				dlord.troops.clear()
	var liege: String = diplomacy.player_liege if diplomacy.has_fief_rights() else ""
	for sid: String in diplomacy.fief_ids.duplicate():
		var fief: CampaignSettlement = get_settlement(sid)
		if fief == null or liege.is_empty() or fief.faction_id != liege:
			diplomacy.fief_ids.erase(sid)
	# Old betrayal saves could lose the list but retain direct ownership on settlement records.
	for site: CampaignSettlement in settlements:
		if site.owner_lord_id == player.id and (liege.is_empty() or site.faction_id != liege):
			site.owner_lord_id = ""
			site.building_queue.clear()
	if get_ai_party(intercept_target_id) == null:
		intercept_target_id = ""
	for i in range(bandits.size() - 1, -1, -1):
		if bandits[i].kind == "militia" and bandits[i].id != pending_encounter_bandit_id:
			bandit_by_id.erase(bandits[i].id)
			bandits.remove_at(i)
