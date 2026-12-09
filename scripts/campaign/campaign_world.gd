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
var last_bailout_day: int = -999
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
var retreat_failed_bandit_id: String = "" # saved with encounter: the enemy already caught us in this encounter
var encounter_initiator: String = "player" # "player" or "ai" (skip aggression penalty when AI ambushed player)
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
var npc_sim: CampaignNpcSim = CampaignNpcSim.new()
var overworld_battle_sim: CampaignOverworldBattles = CampaignOverworldBattles.new()
var encounter_bridge: CampaignEncounterBridge = CampaignEncounterBridge.new()
var kingdom_ops: CampaignKingdomOps = CampaignKingdomOps.new()
var hints: CampaignHints = CampaignHints.new()
var _last_hint_eval_hour: int = -1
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
	if registry != null and not registry.hints_data.is_empty():
		hints.setup(registry.hints_data)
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
	last_bailout_day = -999
	time_paused = false
	time_speed = 1.0
	waiting_in_camp = false
	resting_settlement_id = ""
	_rest_hours_accum = 0.0
	_scout_travel_accum = 0.0
	pending_encounter_bandit_id = ""
	retreat_failed_bandit_id = ""
	encounter_initiator = "player"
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
	hints.reset_campaign_state()
	_last_hint_eval_hour = int(floor(campaign_hours))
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
	_log_event("「%s」自%s出发。各国尚未开战，商队与流寇往来大道。" % [player.name_zh, town_label], "gold")
	return true


func start_tutorial_campaign(p_registry: DataRegistry = null) -> bool:
	if not start_new_campaign("aurelia", "晨曦新兵佣兵团", 202601, p_registry):
		return false
	is_tutorial_campaign = true
	diplomacy.enabled = false
	_spawn_tutorial_bandit_near_player()
	_log_event("新手演练开始。按右上角指引熟悉大地图行军、进城补给与战场指挥。", "gold")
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
	if player == null or not player.has_combat_capable_forces():
		return {"ok": false, "reason": "战团无可战兵力且将领均在重伤休养，请先回城休整"}
	if p.kind == "bandit" or p.kind == "militia":
		return {"ok": true, "hostile": true}
	if is_tutorial_campaign:
		return {"ok": false, "reason": "演练模式中不能攻击王国部队"}
	if is_party_hostile_to_player(p):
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
		encounter_initiator = "player"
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
	if player == null or not player.has_combat_capable_forces():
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


func is_free_charity_rest_eligible() -> bool:
	return player != null and not player.has_combat_capable_forces() and player.gold < get_effective_town_rest_cost()


func start_resting_in_town(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇旅店休整"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇拒绝接待你的战团"}
	if player.get_wounded_troops() <= 0 and not player.has_any_wounded_hero() and player.morale >= 88.0:
		return {"ok": false, "reason": "全军士兵与英雄均状态完好，无需住店休养"}
	var cost: int = get_effective_town_rest_cost()
	var free_charity: bool = is_free_charity_rest_eligible()
	if not free_charity and player.gold < cost:
		return {"ok": false, "reason": "旅店住宿费不足（需要 %d 第纳尔/天）" % cost}
	stop_player()
	waiting_in_camp = false
	pending_settlement_id = ""
	resting_settlement_id = settlement_id
	_rest_hours_accum = 0.0
	if free_charity:
		_log_event("城中救济院免费收留了身无分文且重伤的战团休养。", "info")
	else:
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

	var cur_hour_int: int = int(floor(campaign_hours))
	if cur_hour_int > _last_hint_eval_hour:
		_last_hint_eval_hour = cur_hour_int
		hints.evaluate_state(self)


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
					encounter_initiator = "player"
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
	var spd: float = player.get_map_speed(registry, float(feat["move_speed_mult"]), item_catalog, mods, feat, rules)
	var move_dist: float = spd * dh
	if not player.target_settlement_id.is_empty():
		var interact_r: float = float(rules.get("settlement_interact_radius", 4.2))
		if _is_directly_reachable(player.pos, player.target_pos, interact_r):
			var sid: String = player.target_settlement_id
			stop_player()
			pending_settlement_id = sid
			if bool(sieges.start_check(self, sid).get("ok", false)):
				var fort_s: CampaignSettlement = get_settlement(sid)
				if fort_s != null:
					hints.notify("siege_available", {"settlement": fort_s.name_zh, "settlement_id": fort_s.id}, self)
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
			_grant_skill_xp_with_log(scout_h, "scouting", chunks * 7.0)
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
			encounter_initiator = "player"
			return
	if not player.target_settlement_id.is_empty():
		var arr_s: CampaignSettlement = get_settlement(player.target_settlement_id)
		if arr_s != null and _is_directly_reachable(player.pos, arr_s.pos, float(rules.get("settlement_interact_radius", 4.2))):
			var arr_sid: String = arr_s.id
			stop_player()
			pending_settlement_id = arr_sid
			if bool(sieges.start_check(self, arr_sid).get("ok", false)):
				hints.notify("siege_available", {"settlement": arr_s.name_zh, "settlement_id": arr_s.id}, self)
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
	var free_charity: bool = is_free_charity_rest_eligible()
	if not free_charity:
		if player.gold < cost:
			_log_event("旅店资金不足，战团结束在 %s 的休养。" % (s.name_zh if s != null else "城镇"), "warn")
			resting_settlement_id = ""
			return
		player.gold -= cost

	var troop_heal_m: float = float(mods.get("troop_heal_mult", 1.0))
	var raw_heal: int = int(round((4.0 + float(player.get_wounded_troops()) * 0.5) * troop_heal_m))
	var healed: int = player.heal_wounded(maxi(1, raw_heal))
	var charity_mult: float = 0.85 if free_charity else 1.0
	var hero_mult: float = 1.25 * charity_mult * float(mods.get("hero_heal_mult", 1.0)) * float(mods.get("town_rest_hero_mult", 1.0))
	var any_hero_healed: bool = false
	for h in player.heroes:
		if h.is_wounded():
			any_hero_healed = true
		if h.tick_daily_recovery(hero_mult):
			_log_event("%s 已伤愈归阵。" % h.name_zh, "gold")

	# Learn-by-doing Medicine & Engineering XP
	if healed > 0 or any_hero_healed:
		_grant_skill_xp_with_log(player.get_role_holder("surgeon"), "medicine", 5.5 + float(healed) * 1.8)
	_grant_skill_xp_with_log(player.get_role_holder("engineer"), "engineering", 4.5)

	var morale_cap: float = get_player_morale_cap(mods)
	var rest_m_gain: float = 5.5 + float(mods.get("rest_morale_bonus", 0.0))
	player.morale = clampf(player.morale + rest_m_gain, 0.0, morale_cap)
	if healed > 0:
		if free_charity:
			_log_event("在 %s 救济院免费休养一日，%d 名伤员痊愈归队。" % [s.name_zh if s != null else "城镇", healed], "good")
		else:
			_log_event("在 %s 休养一日（-%d 第纳尔），%d 名伤员痊愈归队。" % [s.name_zh if s != null else "城镇", cost, healed], "good")
	if player.get_wounded_troops() == 0 and not player.has_any_wounded_hero() and player.morale >= 88.0:
		_log_event("全军伤势已愈，可以启程。", "gold")
		resting_settlement_id = ""
	elif free_charity and player.has_combat_capable_forces() and player.gold < cost:
		_log_event("伤势稍复，战团离开 %s 救济院。" % (s.name_zh if s != null else "城镇"), "gold")
		resting_settlement_id = ""


func _lord_needs_replenish(lord: CampaignParty) -> bool:
	return npc_sim._lord_needs_replenish(self, lord)


func _set_lord_navigation_intent(lord: CampaignParty, state: String, settlement_id: String = "", party_id: String = "") -> bool:
	return npc_sim._set_lord_navigation_intent(self, lord, state, settlement_id, party_id)


func _set_lord_replenish_target(lord: CampaignParty) -> CampaignSettlement:
	return npc_sim._set_lord_replenish_target(self, lord)


func _step_lords(dh: float) -> void:
	npc_sim._step_lords(self, dh)


func _step_caravans(dh: float) -> void:
	npc_sim._step_caravans(self, dh)


func caravan_sell_cargo_at_town(caravan: CampaignParty, town: CampaignSettlement) -> Dictionary:
	return npc_sim.caravan_sell_cargo_at_town(self, caravan, town)


func caravan_buy_cargo_at_town(caravan: CampaignParty, town: CampaignSettlement) -> Dictionary:
	return npc_sim.caravan_buy_cargo_at_town(self, caravan, town)


func _step_bandits(dh: float) -> void:
	npc_sim._step_bandits(self, dh)


# =========================================================================
# Overworld AI-vs-AI Battles (Off-Screen / Real-Time Background Resolution)
# =========================================================================

func start_overworld_battle(side_a_party: CampaignParty, side_b_party: CampaignParty) -> OverworldBattle:
	return overworld_battle_sim.start_overworld_battle(self, side_a_party, side_b_party)


func _join_party_to_overworld_battle(ob: OverworldBattle, party: CampaignParty, side: String) -> void:
	overworld_battle_sim._join_party_to_overworld_battle(self, ob, party, side)


func _step_overworld_battles(dh: float) -> void:
	overworld_battle_sim._step_overworld_battles(self, dh)


func _prune_stale_battle_parties(ob: OverworldBattle) -> void:
	overworld_battle_sim._prune_stale_battle_parties(self, ob)


func _finalize_overworld_battle(ob: OverworldBattle) -> void:
	overworld_battle_sim._finalize_overworld_battle(self, ob)


func _finish_npc_battle_defeat(party: CampaignParty, victor: CampaignParty, hero_already_ko: bool = false) -> Array[Dictionary]:
	return overworld_battle_sim._finish_npc_battle_defeat(self, party, victor, hero_already_ko)


func clear_lord_campaign_operations(lord_id: String) -> void:
	overworld_battle_sim.clear_lord_campaign_operations(self, lord_id)


func _defeat_lord(lord: CampaignParty, hero_already_ko: bool = false) -> void:
	overworld_battle_sim._defeat_lord(self, lord, hero_already_ko)


func _remove_overworld_battle_by_id(battle_id: String) -> void:
	overworld_battle_sim._remove_overworld_battle_by_id(self, battle_id)


func _process_daily_tick(day_idx: int) -> void:
	hints.on_new_day()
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
		_log_event("⚠ 战团断粮，士气大跌，需尽快到城镇补粮。", "danger")
		if player.morale <= 22.0 and player.get_total_troops() > 3:
			var deserted: String = _desert_one_troop()
			if not deserted.is_empty():
				_log_event("⚠ 断粮已久，1 名 %s 弃队逃走。" % deserted, "danger")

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
			player.clamp_troop_xp(uid, registry, rules)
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
				_log_event("%s 已伤愈归阵。" % h.name_zh, "gold")

		if player.get_wounded_troops() > 0:
			var t_mult: float = float(mods.get("troop_heal_mult", 1.0))
			if waiting_in_camp:
				t_mult *= float(mods.get("camp_heal_mult", 1.0))
			var base_h: float = (3.0 + float(player.get_wounded_troops()) * 0.34) if waiting_in_camp else (1.2 + float(player.get_wounded_troops()) * 0.20)
			var healed: int = player.heal_wounded(maxi(1, int(round(base_h * t_mult))))
			if healed > 0:
				_grant_skill_xp_with_log(player.get_role_holder("surgeon"), "medicine", 3.5 + float(healed) * 1.8)
				_log_event("行军途中 %d 名伤员恢复战力。" % healed, "good")
		elif any_wounded_h:
			_grant_skill_xp_with_log(player.get_role_holder("surgeon"), "medicine", 4.0)

	if waiting_in_camp:
		_grant_skill_xp_with_log(player.get_role_holder("engineer"), "engineering", 4.5)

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
			l.consume_food(npc_sim._get_lord_daily_food_need(self, l), item_catalog)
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
				npc_sim._auto_upgrade_lord_troops(self, l, 2)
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
				var forage_id: String = npc_sim._pick_regional_food_id(self, b.faction_id)
				if not forage_id.is_empty():
					b.add_item(forage_id, 1)

	# 6. Daily over-cap attrition, wage arrears settlement & weekly payroll check (every 7 days)
	_process_daily_party_over_cap(mods)
	_process_daily_wage_arrears(mods)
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


func _process_daily_party_over_cap(mods: Dictionary) -> void:
	if player == null:
		return
	var limit: int = player.get_party_limit(rules, mods)
	var total: int = player.get_total_troops()
	var excess: int = total - limit
	if excess <= 0:
		return
	var cfg: Dictionary = rules.get("party_over_cap", {}) as Dictionary
	var per_troop_pen: float = float(cfg.get("daily_morale_penalty_per_troop", 0.6))
	var max_pen: float = float(cfg.get("daily_morale_penalty_max", 12.0))
	var morale_floor: float = float(cfg.get("morale_floor", 10.0))
	var morale_pen: float = minf(max_pen, float(excess) * per_troop_pen)
	player.morale = _morale_after_penalty(morale_pen, morale_floor)
	var ratio: float = float(cfg.get("daily_desert_ratio", 0.15))
	var min_des: int = maxi(1, int(cfg.get("min_desert_per_day", 1)))
	var max_des: int = maxi(min_des, int(cfg.get("max_desert_per_day", 6)))
	var want_desert: int = clampi(ceili(float(excess) * ratio), min_des, mini(max_des, excess))
	var deserted_n: int = 0
	var last_name: String = ""
	for _i in range(want_desert):
		var dname: String = _desert_one_troop()
		if dname.is_empty():
			break
		deserted_n += 1
		last_name = dname
	if deserted_n > 0:
		_log_event("⚠ 战团超编（%d/%d），士气 -%.1f，%d 名士兵（含 %s）离队。" % [
			total, limit, morale_pen, deserted_n, last_name
		], "danger")
	else:
		_log_event("⚠ 战团超编（%d/%d），全军士气 -%.1f。" % [total, limit, morale_pen], "warn")


func _process_daily_wage_arrears(mods: Dictionary) -> void:
	if player == null or player.wage_arrears <= 0:
		return
	var acfg: Dictionary = rules.get("payroll_arrears", {}) as Dictionary
	if player.gold > 0:
		var repay: int = mini(player.gold, player.wage_arrears)
		player.gold -= repay
		player.wage_arrears -= repay
		if player.wage_arrears <= 0:
			player.wage_arrears = 0
			_log_event("已补清全部拖欠军饷（-%d 第纳尔），军心渐稳。" % repay, "gold")
			return
		_log_event("已先行偿还部分欠饷 -%d 第纳尔（仍欠 %d 第纳尔）。" % [repay, player.wage_arrears], "warn")
	var daily_pen: float = float(acfg.get("daily_morale_penalty", 4.5))
	var morale_floor: float = float(acfg.get("morale_floor", 5.0))
	player.morale = _morale_after_penalty(daily_pen, morale_floor)
	var min_troops: int = int(acfg.get("desert_min_troops", 4))
	var total_troops: int = player.get_total_troops()
	var removable: int = maxi(0, total_troops - min_troops)
	if removable > 0:
		var ref_wage: int = maxi(100, player.get_weekly_wage(registry, rules, mods) + garrison.player_weekly_wage(self))
		var weeks_owed: float = float(player.wage_arrears) / float(ref_wage)
		var ratio_per_wk: float = float(acfg.get("daily_desert_ratio_per_week_owed", 0.08))
		var max_daily: int = maxi(1, int(acfg.get("daily_desert_max", 4)))
		var want_desert: int = clampi(ceili(float(total_troops) * ratio_per_wk * weeks_owed), 1, mini(max_daily, removable))
		var deserted_n: int = 0
		var last_name: String = ""
		for _i in range(want_desert):
			var dname: String = _desert_one_troop()
			if dname.is_empty():
				break
			deserted_n += 1
			last_name = dname
		if deserted_n > 0:
			_log_event("⚠ 仍欠饷 %d 第纳尔，士气下滑，%d 名士兵（含 %s）逃离。" % [player.wage_arrears, deserted_n, last_name], "danger")
			return
	_log_event("⚠ 仍欠饷 %d 第纳尔，全军士气持续下滑。" % player.wage_arrears, "danger")


func _process_weekly_payroll() -> void:
	armies.weekly_income(self)
	fief_economy.weekly_tick(self)
	_process_kingdom_payroll()
	garrison.record_weekly_payroll(self)
	var mods: Dictionary = get_player_modifiers()
	var acfg: Dictionary = rules.get("payroll_arrears", {}) as Dictionary
	var wage: int = player.get_weekly_wage(registry, rules, mods) + garrison.player_weekly_wage(self)
	var prev_arrears: int = maxi(0, player.wage_arrears)
	var total_due: int = wage + prev_arrears
	if total_due <= 0:
		return
	var morale_cap: float = get_player_morale_cap(mods)
	if player.gold >= total_due:
		player.gold -= total_due
		player.wage_arrears = 0
		player.morale = clampf(player.morale + float(mods.get("payroll_morale_bonus", 2.0)), 0.0, morale_cap)
		_grant_skill_xp_with_log(player.get_role_holder("quartermaster"), "steward", 5.0)
		if prev_arrears > 0:
			_log_event("周薪发放日：结清本周军饷 %d 与旧欠 %d（合计 %d 第纳尔，剩余 %d 第纳尔）。" % [wage, prev_arrears, total_due, player.gold], "gold")
		else:
			_log_event("周薪发放日：支付了 %d 第纳尔军饷（剩余 %d 第纳尔）。" % [wage, player.gold], "gold")
	else:
		var paid: int = maxi(0, player.gold)
		var shortfall: int = total_due - paid
		player.gold = 0
		player.wage_arrears = shortfall
		var pen: float = float(acfg.get("weekly_shortfall_morale_penalty", 15.0))
		var morale_floor: float = float(acfg.get("morale_floor", 5.0))
		player.morale = _morale_after_penalty(pen, morale_floor)
		_log_event("⚠ 军饷不足，仅支付 %d / %d 第纳尔（累计欠饷 %d），士气骤降。" % [paid, total_due, shortfall], "danger")
		var min_troops: int = int(acfg.get("desert_min_troops", 4))
		if player.morale <= 30.0 and player.get_total_troops() > min_troops:
			var deserted: String = _desert_one_troop()
			if not deserted.is_empty():
				_log_event("⚠ 因欠饷，1 名 %s 弃队离去。" % deserted, "danger")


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


func undo_hero_attribute_point(hero_id: String, attr_id: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	var h: CampaignHero = player.get_hero(hero_id)
	if h == null or not h.alive:
		return {"ok": false, "reason": "英雄不可用"}
	if not h.undo_attribute_point(attr_id, skill_rules):
		return {"ok": false, "reason": "无法撤销该属性点"}
	var adef: Dictionary = SkillSystem.get_attribute_def(skill_data, attr_id)
	return {"ok": true, "hero_name_zh": h.name_zh, "attr_id": attr_id, "attr_name_zh": String(adef.get("name_zh", attr_id))}


func undo_hero_focus_point(hero_id: String, skill_id: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	var h: CampaignHero = player.get_hero(hero_id)
	if h == null or not h.alive:
		return {"ok": false, "reason": "英雄不可用"}
	if not h.undo_focus_point(skill_id, skill_rules):
		return {"ok": false, "reason": "无法撤销该专注点"}
	return {"ok": true, "hero_name_zh": h.name_zh, "skill_id": skill_id, "skill_name_zh": SkillSystem.get_skill_name_zh(skill_data, skill_id)}


func undo_hero_perk(hero_id: String, skill_id: String, tier: int, perk_id: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	var h: CampaignHero = player.get_hero(hero_id)
	if h == null or not h.alive:
		return {"ok": false, "reason": "英雄不可用"}
	if not h.undo_perk(skill_id, tier, perk_id):
		return {"ok": false, "reason": "无法撤销该专精"}
	return {"ok": true, "hero_name_zh": h.name_zh, "skill_id": skill_id, "tier": tier, "perk_id": perk_id}


func preview_party_limit_after_role(role_id: String, hero_id: String) -> int:
	if player == null:
		return 0
	var prev_roles: Dictionary = player.party_roles.duplicate(true)
	var changed: bool = player.set_party_role(role_id, hero_id)
	var lim: int = player.get_party_limit(rules, get_player_modifiers())
	if changed:
		player.party_roles = prev_roles
	return lim


func preview_party_limit_after_dismiss_companion(hero_id: String) -> int:
	if player == null:
		return 0
	var idx: int = -1
	for i in range(player.heroes.size()):
		if player.heroes[i].id == hero_id:
			idx = i
			break
	if idx < 0 or player.heroes[idx].is_player:
		return player.get_party_limit(rules, get_player_modifiers())
	var saved_hero: CampaignHero = player.heroes[idx]
	var prev_roles: Dictionary = player.party_roles.duplicate(true)
	player.heroes.remove_at(idx)
	player.clear_roles_for_hero(hero_id)
	var lim: int = player.get_party_limit(rules, get_player_modifiers())
	player.heroes.insert(idx, saved_hero)
	player.party_roles = prev_roles
	return lim


func assign_party_role(role_id: String, hero_id: String) -> Dictionary:
	if player == null:
		return {"ok": false, "reason": "无有效战团"}
	if not player.set_party_role(role_id, hero_id):
		return {"ok": false, "reason": "无效职务或英雄不可用"}
	var rdef: Dictionary = SkillSystem.get_party_role_def(skill_data, role_id)
	var holder: CampaignHero = player.get_role_holder(role_id)
	var new_limit: int = player.get_party_limit(rules, get_player_modifiers())
	var cur_troops: int = player.get_total_troops()
	var warn_zh: String = ""
	if cur_troops > new_limit:
		warn_zh = "⚠ 编制上限已降至 %d（当前 %d 人，超编 %d 人），每日扣士气并出现逃兵。" % [
			new_limit, cur_troops, cur_troops - new_limit
		]
	return {
		"ok": true,
		"role_id": role_id,
		"role_name_zh": String(rdef.get("name_zh", role_id)),
		"holder_name_zh": holder.name_zh if holder != null else "团长",
		"new_party_limit": new_limit,
		"over_cap_warning_zh": warn_zh,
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
				perk_note = "（已解锁 Lv.%d 专精，按 C 选择）" % t
		_log_event("%s 的「%s」升至 %d 级。%s" % [hero.name_zh, sname, new_lv, perk_note], "good")
	if h_g > 0:
		_log_event("%s 升至 Lv.%d，获得专注点%s（按 C 分配）。" % [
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
	player.clamp_troop_xp(s.recruits_unit_id, registry, rules)
	player.add_troops(s.recruits_unit_id, do_n, 0, start_xp)
	player.clamp_troop_xp(s.recruits_unit_id, registry, rules)
	_grant_party_skill_xp("leadership", float(do_n) * 1.4)

	var udef: Dictionary = registry.get_unit(s.recruits_unit_id)
	var uname: String = String(udef.get("name_zh", s.recruits_unit_id))
	hints.record_activity("last_recruit_day", get_current_day())
	_log_event("在 %s 招募了 %d 名 %s（-%d 第纳尔）。" % [s.name_zh, do_n, uname, do_n * cost_u], "good")
	return {"ok": true, "recruited": do_n, "gold_spent": do_n * cost_u, "unit_name_zh": uname}


func buy_item_from_town(settlement_id: String, item_id: String, requested_count: int = 1) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇市场购买物资"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇禁止你的战团进入市场交易"}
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


func sell_item_to_town(settlement_id: String, item_id: String, requested_count: int = 1, log_event: bool = true) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇市场出售物资"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇禁止你的战团进入市场交易"}
	if requested_count <= 0:
		return {"ok": false, "reason": "出售数量无效"}
	var spec: Dictionary = item_catalog.get_item(item_id)
	if spec.is_empty():
		return {"ok": false, "reason": "未知物品"}
	var owned: int = player.get_item_count(item_id)
	if owned <= 0:
		return {"ok": false, "reason": "行囊中没有该物品"}
	if player.is_item_locked(item_id):
		return {"ok": false, "reason": "该物品已锁定，请先解锁再出售"}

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
	if log_event:
		_log_event("在 %s 售出 %d 份 %s（+%d 第纳尔）。" % [s.name_zh, sold, iname, total_earned], "gold")
	return {"ok": true, "sold": sold, "gold_earned": total_earned, "profit": int(round(total_profit)), "item_name_zh": iname}


func preview_sell_unlocked_trade_goods(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town" or player == null or item_catalog == null or is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "total_gold": 0, "total_count": 0, "kind_count": 0, "locked_kinds": 0, "locked_count": 0}
	var mods: Dictionary = get_player_modifiers()
	var total_gold: int = 0
	var total_count: int = 0
	var kind_count: int = 0
	var locked_kinds: int = 0
	var locked_count: int = 0
	for spec: Dictionary in item_catalog.get_items_by_category("trade"):
		var iid: String = String(spec.get("id", ""))
		var owned: int = player.get_item_count(iid)
		if owned <= 0:
			continue
		if player.is_item_locked(iid):
			locked_kinds += 1
			locked_count += owned
			continue
		kind_count += 1
		total_count += owned
		var sim_stock: int = s.get_market_stock(iid)
		for _i in range(owned):
			total_gold += s.get_item_sell_price(spec, item_catalog, mods, sim_stock)
			sim_stock += 1
	return {
		"ok": true,
		"total_gold": total_gold,
		"total_count": total_count,
		"kind_count": kind_count,
		"locked_kinds": locked_kinds,
		"locked_count": locked_count,
	}


func sell_all_unlocked_trade_goods(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇市场出售商货"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇禁止你的战团进入市场交易"}
	var total_sold: int = 0
	var total_gold: int = 0
	var kind_count: int = 0
	var skipped_locked: int = 0
	for spec: Dictionary in item_catalog.get_items_by_category("trade"):
		var iid: String = String(spec.get("id", ""))
		var owned: int = player.get_item_count(iid)
		if owned <= 0:
			continue
		if player.is_item_locked(iid):
			skipped_locked += 1
			continue
		var res: Dictionary = sell_item_to_town(settlement_id, iid, owned, false)
		if bool(res.get("ok", false)):
			total_sold += int(res.get("sold", 0))
			total_gold += int(res.get("gold_earned", 0))
			kind_count += 1
	if total_sold <= 0:
		var why: String = "所有商货均已锁定，请先解锁再出售。" if skipped_locked > 0 else "行囊中暂无可出售的商货。"
		return {"ok": false, "reason": why, "sold": 0, "gold_earned": 0, "kind_count": 0, "skipped_locked": skipped_locked}
	_log_event("在 %s 一键售出 %d 种共 %d 份商货（+%d 第纳尔）。" % [s.name_zh, kind_count, total_sold, total_gold], "gold")
	return {
		"ok": true,
		"sold": total_sold,
		"gold_earned": total_gold,
		"kind_count": kind_count,
		"skipped_locked": skipped_locked,
	}


func buy_food_from_town(settlement_id: String, food_id: String, packs: int = 1) -> Dictionary:
	return buy_item_from_town(settlement_id, food_id, packs)


func ransom_all_prisoners_at_town(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇酒馆赎卖俘虏"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇拒绝接待你的战团，无法赎卖俘虏"}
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
	player.clamp_troop_xp(unit_id, registry, rules)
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
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇戒备森严，无法在酒馆募兵"}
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
	player.clamp_troop_xp(uid, registry, rules)
	player.add_troops(uid, do_n, 0, start_xp)
	player.clamp_troop_xp(uid, registry, rules)
	offer["count"] = avail - do_n
	if int(offer["count"]) <= 0:
		s.tavern_mercenaries.remove_at(offer_index)
	else:
		s.tavern_mercenaries[offer_index] = offer

	_grant_party_skill_xp("leadership", float(do_n) * 2.0)
	var udef: Dictionary = registry.get_unit(uid)
	var uname: String = String(udef.get("name_zh", uid))
	hints.record_activity("last_recruit_day", get_current_day())
	_log_event("在 %s 酒馆雇佣了 %d 名 %s（-%d 第纳尔）。" % [s.name_zh, do_n, uname, do_n * cost_u], "good")
	return {"ok": true, "hired": do_n, "gold_spent": do_n * cost_u, "unit_name_zh": uname}


func hire_tavern_companion(settlement_id: String, hero_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "只能在城镇酒馆招募英雄同伴"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇戒备森严，无法在酒馆招募同伴"}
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
	_log_event("%s（%s，Lv.%d）在 %s 酒馆入队（-%d 第纳尔），按 C 可任命职务。" % [
		h.name_zh, h.title_zh, h.level, s.name_zh, h.hire_cost
	], "gold")
	hints.notify("companion_hired", {"name": h.name_zh, "title": h.title_zh}, self)
	if not h.ally_id.is_empty():
		var ally_h: CampaignHero = player.get_hero(h.ally_id)
		if ally_h != null and ally_h.alive:
			_log_event("同伴和睦：%s 与 %s 相处融洽，士气目标 +3。" % [h.name_zh, ally_h.name_zh], "good")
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
		var new_limit: int = player.get_party_limit(rules, get_player_modifiers())
		var cur_troops: int = player.get_total_troops()
		var warn_zh: String = ""
		if cur_troops > new_limit:
			warn_zh = "⚠ 编制上限已降至 %d（当前 %d 人，超编 %d 人），每日扣士气并出现逃兵。" % [
				new_limit, cur_troops, cur_troops - new_limit
			]
		return {"ok": true, "hero_name_zh": h.name_zh, "new_party_limit": new_limit, "over_cap_warning_zh": warn_zh}
	return {"ok": false, "reason": "未找到该同伴"}


func accept_town_bounty(settlement_id: String) -> Dictionary:
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "无效城镇"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇不会向你发布悬赏委托"}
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
	var s: CampaignSettlement = get_settlement(settlement_id)
	if s == null or s.kind != "town":
		return {"ok": false, "reason": "无效城镇"}
	if is_faction_hostile_to_player(s.faction_id):
		return {"ok": false, "reason": "敌对城镇拒绝兑付悬赏赏金"}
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

	s.offered_bounty = _generate_town_bounty(s)
	_log_event("交付 %s 悬赏，获得 %d 第纳尔、%d 声望。" % [issuer_name, reward_g, reward_r], "gold")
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
	return encounter_bridge.get_encounter_terrain_preview(self, at_pos_override)


func get_initial_battle_groups_for_player() -> Array[Dictionary]:
	return encounter_bridge.get_initial_battle_groups_for_player(self)


func get_initial_battle_heroes_for_player() -> Dictionary:
	return encounter_bridge.get_initial_battle_heroes_for_player(self)


func get_retreat_preview(bandit_id: String) -> Dictionary:
	return encounter_bridge.get_retreat_preview(self, bandit_id)


func attempt_retreat_from_encounter(bandit_id: String) -> Dictionary:
	return encounter_bridge.attempt_retreat_from_encounter(self, bandit_id)


func retreat_with_rearguard(bandit_id: String) -> Dictionary:
	return encounter_bridge.retreat_with_rearguard(self, bandit_id)


func _break_away_from(b: CampaignParty) -> void:
	encounter_bridge._break_away_from(self, b)


func _prepare_player_battle_entries(
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String],
	commander_hero_id_raw: String,
	use_explicit_heroes: bool,
	battle_bonuses: Dictionary
) -> Dictionary:
	return encounter_bridge._prepare_player_battle_entries(self, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes, battle_bonuses)


func prepare_encounter_battle(
	bandit_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	return encounter_bridge.prepare_encounter_battle(self, bandit_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)


func get_commander_ai_takeover_info(commander_hero_id: String = "", strict_deployed: bool = false) -> Dictionary:
	return encounter_bridge.get_commander_ai_takeover_info(self, commander_hero_id, strict_deployed)


func _apply_commander_ai_takeover_to_params(params: BattleSceneParams, cmd_hero_id: String) -> void:
	encounter_bridge._apply_commander_ai_takeover_to_params(self, params, cmd_hero_id)


func prepare_join_battle(
	battle_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	return encounter_bridge.prepare_join_battle(self, battle_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)


func resolve_auto_join_battle(
	battle_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	return encounter_bridge.resolve_auto_join_battle(self, battle_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)


func apply_battle_result(result: BattleResult, player_retreated: bool = false) -> Dictionary:
	return encounter_bridge.apply_battle_result(self, result, player_retreated)


static func _aggregate_battle_squads(result: BattleResult) -> Dictionary:
	return CampaignEncounterBridge._aggregate_battle_squads(result)


func _award_battle_command_skill_xp(
	ctx: Dictionary,
	squads: Dictionary,
	losses: Dictionary,
	player_won: bool,
	player_retreated: bool
) -> void:
	encounter_bridge._award_battle_command_skill_xp(self, ctx, squads, losses, player_won, player_retreated)


func resolve_auto_battle(
	bandit_id: String,
	player_groups_raw: Array[Dictionary],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	return encounter_bridge.resolve_auto_battle(self, bandit_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)


func prepare_siege_assault(
	siege_id: String,
	player_groups_raw: Array[Dictionary] = [],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> BattleSetup:
	return encounter_bridge.prepare_siege_assault(self, siege_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)


func resolve_auto_siege(
	siege_id: String,
	player_groups_raw: Array[Dictionary] = [],
	deployed_hero_ids_raw: Array[String] = [],
	commander_hero_id_raw: String = "",
	use_explicit_heroes: bool = false
) -> Dictionary:
	return encounter_bridge.resolve_auto_siege(self, siege_id, player_groups_raw, deployed_hero_ids_raw, commander_hero_id_raw, use_explicit_heroes)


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
	npc_sim._spawn_kingdom_lords(self)


func _create_lord_from_spec(spec: Dictionary) -> CampaignParty:
	return npc_sim._create_lord_from_spec(self, spec)


func _spawn_kingdom_caravans() -> void:
	npc_sim._spawn_kingdom_caravans(self)


func _create_caravan_from_spec(spec: Dictionary, start_gold: int) -> CampaignParty:
	return npc_sim._create_caravan_from_spec(self, spec, start_gold)


func _replenish_lord_troops(lord: CampaignParty) -> void:
	npc_sim._replenish_lord_troops(self, lord)


func _find_nearest_faction_settlement(fid: String, from_pos: Vector2, fallback_id: String = "", prefer_town: bool = false) -> CampaignSettlement:
	return npc_sim._find_nearest_faction_settlement(self, fid, from_pos, fallback_id, prefer_town)


func _pick_lord_patrol_target(lord: CampaignParty) -> Vector2:
	return npc_sim._pick_lord_patrol_target(self, lord)


func _replenish_bandits(initial_fill: bool) -> void:
	npc_sim._replenish_bandits(self, initial_fill)


func _seed_npc_party_supplies(party: CampaignParty, is_boss: bool = false) -> void:
	npc_sim._seed_npc_party_supplies(self, party, is_boss)


func format_party_inventory_preview(party: CampaignParty, max_show: int = 3) -> String:
	return encounter_bridge.format_party_inventory_preview(self, party, max_show)


func _populate_tavern_companions() -> void:
	npc_sim._populate_tavern_companions(self)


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
			return "悬赏目标已完成（%d/%d），可回 %s 领取 %d 第纳尔赏金。" % [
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


func is_party_hostile_to_player(p: CampaignParty) -> bool:
	return kingdom_ops.is_party_hostile_to_player(self, p)


func is_faction_hostile_to_player(fid: String) -> bool:
	return kingdom_ops.is_faction_hostile_to_player(self, fid)


func get_kingdom_capital(fid: String) -> CampaignSettlement:
	return kingdom_ops.get_kingdom_capital(self, fid)


func get_kingdom_ruler(fid: String) -> CampaignParty:
	return kingdom_ops.get_kingdom_ruler(self, fid)


func find_lord_for_settlement(s: CampaignSettlement) -> CampaignParty:
	return kingdom_ops.find_lord_for_settlement(self, s)


func get_kingdom_strengths() -> Dictionary:
	return kingdom_ops.get_kingdom_strengths(self)


func get_kingdom_overview() -> Array[Dictionary]:
	return kingdom_ops.get_kingdom_overview(self)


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
	kingdom_ops.announce_war(self, aggressor, defender, why_zh)


func announce_peace(a: String, b: String, res: Dictionary) -> void:
	kingdom_ops.announce_peace(self, a, b, res)


func _process_kingdom_daily() -> void:
	kingdom_ops._process_kingdom_daily(self)


func get_standing_weekly_income() -> Dictionary:
	return kingdom_ops.get_standing_weekly_income(self)


func _process_kingdom_payroll() -> void:
	kingdom_ops._process_kingdom_payroll(self)


# ---------------------------------------------------------------------------
# Player standing ladder
# ---------------------------------------------------------------------------

func get_rank_check(rank: String, fid: String) -> Dictionary:
	return kingdom_ops.get_rank_check(self, rank, fid)


func set_player_banner_color(hex: String) -> Dictionary:
	return kingdom_ops.set_player_banner_color(self, hex)


func apply_player_battle_colors(setup: BattleSetup) -> void:
	kingdom_ops.apply_player_battle_colors(self, setup)


func sync_player_caravan_allegiance() -> void:
	kingdom_ops.sync_player_caravan_allegiance(self)


func sign_mercenary_contract(fid: String) -> Dictionary:
	return kingdom_ops.sign_mercenary_contract(self, fid)


func end_mercenary_contract() -> Dictionary:
	return kingdom_ops.end_mercenary_contract(self)


func swear_vassal_oath(fid: String) -> Dictionary:
	return kingdom_ops.swear_vassal_oath(self, fid)


func renounce_vassal() -> Dictionary:
	return kingdom_ops.renounce_vassal(self)


func _pay_out_merit() -> void:
	kingdom_ops._pay_out_merit(self)


func _add_merit(pts: int, why_zh: String) -> void:
	kingdom_ops._add_merit(self, pts, why_zh)


func _on_player_attacked_party(p: CampaignParty) -> void:
	kingdom_ops._on_player_attacked_party(self, p)


func _defeat_party_after_player_battle(p: CampaignParty) -> void:
	kingdom_ops._defeat_party_after_player_battle(self, p)


# ---------------------------------------------------------------------------
# Captive lords
# ---------------------------------------------------------------------------

func get_captive_ransom(idx: int) -> int:
	return kingdom_ops.get_captive_ransom(self, idx)


func _free_captive(idx: int, respawn_hours: float, escaped: bool = false) -> Dictionary:
	return kingdom_ops._free_captive(self, idx, respawn_hours, escaped)


func ransom_captive_lord(idx: int) -> Dictionary:
	return kingdom_ops.ransom_captive_lord(self, idx)


func release_captive_lord(idx: int) -> Dictionary:
	return kingdom_ops.release_captive_lord(self, idx)


# ---------------------------------------------------------------------------
# Village raids
# ---------------------------------------------------------------------------

func is_settlement_raided(s: CampaignSettlement) -> bool:
	return kingdom_ops.is_settlement_raided(self, s)


func get_raid_check(settlement_id: String) -> Dictionary:
	return kingdom_ops.get_raid_check(self, settlement_id)


func start_village_raid(settlement_id: String) -> Dictionary:
	return kingdom_ops.start_village_raid(self, settlement_id)


func build_village_militia(s: CampaignSettlement) -> CampaignParty:
	return kingdom_ops.build_village_militia(self, s)


func apply_village_raid_damage(s: CampaignSettlement, attacker_faction: String, raider_id: String = "") -> void:
	kingdom_ops.apply_village_raid_damage(self, s, attacker_faction, raider_id)


func get_join_side_info(ob: OverworldBattle) -> Dictionary:
	return overworld_battle_sim.get_join_side_info(self, ob)


# ---------------------------------------------------------------------------
# Quest support (CampaignQuests calls these)
# ---------------------------------------------------------------------------

func notify_settlement_entered(settlement_id: String) -> void:
	kingdom_ops.notify_settlement_entered(self, settlement_id)


func pick_bandit_template_for_region(fid: String) -> Dictionary:
	return kingdom_ops.pick_bandit_template_for_region(self, fid)


func spawn_quest_bandits(template_id: String, near: CampaignSettlement, q: Dictionary) -> CampaignParty:
	return kingdom_ops.spawn_quest_bandits(self, template_id, near, q)


func despawn_quest_party(party_id: String) -> void:
	kingdom_ops.despawn_quest_party(self, party_id)


func ensure_story_courier() -> CampaignParty:
	return kingdom_ops.ensure_story_courier(self)


func sanitize_kingdom_state() -> void:
	kingdom_ops.sanitize_kingdom_state(self)
