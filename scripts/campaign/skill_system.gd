class_name SkillSystem
extends RefCounted
## Pure headless-safe Bannerlord-inspired 6-Attribute x 12-Skill, Focus, Learning Rate,
## Milestone Perk & Party Role calculator for Calardia v0.10.0.
## Zero dependencies on Godot visual/UI/Audio nodes.

const SKILLS_DATA_PATH: String = "res://data/skills.json"

const ATTRIBUTE_IDS: Array[String] = [
	"vigor",
	"control",
	"endurance",
	"cunning",
	"social",
	"intelligence",
]

const SKILL_IDS: Array[String] = [
	"prowess",
	"infantry_tactics",
	"riding_combat",
	"ranged_command",
	"drill",
	"engineering",
	"scouting",
	"tactics",
	"leadership",
	"trade",
	"steward",
	"medicine",
]

const SKILL_TO_ATTRIBUTE: Dictionary = {
	"prowess": "vigor",
	"infantry_tactics": "vigor",
	"riding_combat": "control",
	"ranged_command": "control",
	"drill": "endurance",
	"engineering": "endurance",
	"scouting": "cunning",
	"tactics": "cunning",
	"leadership": "social",
	"trade": "social",
	"steward": "intelligence",
	"medicine": "intelligence",
}

const PARTY_ROLE_TO_SKILL: Dictionary = {
	"scout": "scouting",
	"quartermaster": "steward",
	"surgeon": "medicine",
	"engineer": "engineering",
}

const SKILL_TO_PARTY_ROLE: Dictionary = {
	"scouting": "scout",
	"steward": "quartermaster",
	"medicine": "surgeon",
	"engineering": "engineer",
}

const PERK_TIERS: Array[int] = [25, 50, 75]


static func load_skill_data(path: String = SKILLS_DATA_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("SkillSystem: Missing JSON file at %s" % path)
		return {}
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("SkillSystem: Failed to open %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		return parsed as Dictionary
	push_error("SkillSystem: Invalid JSON root in %s" % path)
	return {}


static func get_skill_def(skill_data: Dictionary, skill_id: String) -> Dictionary:
	var skills: Dictionary = skill_data.get("skills", {}) as Dictionary
	if skills.has(skill_id):
		return skills[skill_id] as Dictionary
	return {}


static func get_attribute_def(skill_data: Dictionary, attr_id: String) -> Dictionary:
	for a_var in (skill_data.get("attributes", []) as Array):
		if a_var is Dictionary and String((a_var as Dictionary).get("id", "")) == attr_id:
			return a_var as Dictionary
	return {}


static func get_party_role_def(skill_data: Dictionary, role_id: String) -> Dictionary:
	for r_var in (skill_data.get("party_roles", []) as Array):
		if r_var is Dictionary and String((r_var as Dictionary).get("id", "")) == role_id:
			return r_var as Dictionary
	return {}


static func get_skill_name_zh(skill_data: Dictionary, skill_id: String) -> String:
	var sdef: Dictionary = get_skill_def(skill_data, skill_id)
	return String(sdef.get("name_zh", skill_id))


static func get_attribute_for_skill(skill_id: String) -> String:
	return String(SKILL_TO_ATTRIBUTE.get(skill_id, "vigor"))


static func get_soft_cap(attr_val: int, focus_val: int, skill_rules: Dictionary = {}) -> float:
	var max_sk: float = float(skill_rules.get("max_skill_level", 100))
	var base_l: float = float(skill_rules.get("learning_limit_base", 8.0))
	var per_a: float = float(skill_rules.get("learning_limit_per_attr", 8.0))
	var per_f: float = float(skill_rules.get("learning_limit_per_focus", 12.0))
	return clampf(base_l + float(maxi(1, attr_val)) * per_a + float(maxi(0, focus_val)) * per_f, 0.0, max_sk)


static func get_hard_cap(attr_val: int, focus_val: int, skill_rules: Dictionary = {}) -> float:
	var max_sk: float = float(skill_rules.get("max_skill_level", 100))
	var over_soft: float = float(skill_rules.get("learning_hard_cap_over_soft", 15.0))
	return minf(max_sk, get_soft_cap(attr_val, focus_val, skill_rules) + over_soft)


static func get_learning_rate(attr_val: int, focus_val: int, skill_lv: int, skill_rules: Dictionary = {}) -> float:
	var max_sk: int = int(skill_rules.get("max_skill_level", 100))
	if skill_lv >= max_sk:
		return 0.0
	var base_r: float = float(skill_rules.get("learning_rate_base", 0.65))
	var per_a: float = float(skill_rules.get("learning_rate_per_attr", 0.45))
	var per_f: float = float(skill_rules.get("learning_rate_per_focus", 1.15))
	var rate: float = base_r + float(maxi(0, attr_val - 1)) * per_a + float(maxi(0, focus_val)) * per_f
	var soft_cap: float = get_soft_cap(attr_val, focus_val, skill_rules)
	if float(skill_lv) < soft_cap:
		return rate
	var over_soft: float = maxf(1.0, float(skill_rules.get("learning_hard_cap_over_soft", 15.0)))
	var excess: float = float(skill_lv) - soft_cap
	if excess >= over_soft:
		return 0.0
	var decay: float = 1.0 - (excess / over_soft)
	return maxf(0.05, rate * decay)


static func get_xp_for_next_skill_level(skill_lv: int, skill_rules: Dictionary = {}) -> float:
	var max_sk: int = int(skill_rules.get("max_skill_level", 100))
	if skill_lv >= max_sk:
		return 0.0
	var base_xp: float = float(skill_rules.get("skill_xp_base", 24.0))
	var per_lv: float = float(skill_rules.get("skill_xp_per_level", 4.5))
	return base_xp + float(maxi(0, skill_lv)) * per_lv


static func compute_party_modifiers(party: Variant, skill_data: Dictionary = {}) -> Dictionary:
	## Computes all aggregated overworld, economy, logistics, and battlefield modifiers
	## from the party's leader, assigned Party Role specialists, and combat heroes.
	var leader: CampaignHero = null
	var living: Array[CampaignHero] = []
	if party != null:
		leader = party.get_player_hero()
		living = party.get_living_heroes()
		if leader == null and not living.is_empty():
			leader = living[0]

	var scout_h: CampaignHero = party.get_role_holder("scout") if party != null else leader
	var qm_h: CampaignHero = party.get_role_holder("quartermaster") if party != null else leader
	var surg_h: CampaignHero = party.get_role_holder("surgeon") if party != null else leader
	var eng_h: CampaignHero = party.get_role_holder("engineer") if party != null else leader

	# Army combat captain & party command skills take the highest skilled living hero in party (CMP-01)
	var inf_h: CampaignHero = _best_hero_for_skill(living, "infantry_tactics", leader)
	var rid_h: CampaignHero = _best_hero_for_skill(living, "riding_combat", leader)
	var rng_h: CampaignHero = _best_hero_for_skill(living, "ranged_command", leader)
	var drl_h: CampaignHero = _best_hero_for_skill(living, "drill", leader)
	var tac_h: CampaignHero = _best_hero_for_skill(living, "tactics", leader)
	var ldr_h: CampaignHero = _best_hero_for_skill(living, "leadership", leader)
	var trd_h: CampaignHero = _best_hero_for_skill(living, "trade", leader)

	var sk_inf: int = inf_h.get_skill("infantry_tactics") if inf_h != null else 0
	var sk_rid: int = rid_h.get_skill("riding_combat") if rid_h != null else 0
	var sk_rng: int = rng_h.get_skill("ranged_command") if rng_h != null else 0
	var sk_drl: int = drl_h.get_skill("drill") if drl_h != null else 0
	var sk_eng: int = eng_h.get_skill("engineering") if eng_h != null else 0
	var sk_sct: int = scout_h.get_skill("scouting") if scout_h != null else 0
	var sk_tac: int = tac_h.get_skill("tactics") if tac_h != null else 0
	var sk_ldr: int = ldr_h.get_skill("leadership") if ldr_h != null else 0
	var sk_trd: int = trd_h.get_skill("trade") if trd_h != null else 0
	var sk_stw: int = qm_h.get_skill("steward") if qm_h != null else 0
	var sk_med: int = surg_h.get_skill("medicine") if surg_h != null else 0

	# --- Overworld & Scouting ---
	var vision_bonus: float = float(sk_sct) * 0.25
	var map_speed_flat: float = float(sk_sct) * 0.008
	var terrain_slow_red: float = clampf(float(sk_sct) * 0.0045, 0.0, 0.55)
	var mountain_forest_red: float = 0.0
	var snow_desert_red: float = 0.0
	var cav_map_speed_mult: float = 1.0
	var retreat_escape_bonus: float = 0.0
	if _h_has(scout_h, "sct_25_a"):
		mountain_forest_red += 0.35
	if _h_has(scout_h, "sct_25_b"):
		map_speed_flat += 0.40
	if _h_has(scout_h, "sct_50_a"):
		vision_bonus += 8.0
		retreat_escape_bonus += 0.45
	if _h_has(scout_h, "sct_50_b"):
		snow_desert_red += 0.50
	if _h_has(scout_h, "sct_75_a"):
		map_speed_flat += 0.55
	if _h_has(scout_h, "sct_75_b"):
		vision_bonus += 10.0
	if _h_has(rid_h, "rid_25_a"):
		cav_map_speed_mult += 0.15
	if _h_has(rid_h, "rid_75_a"):
		map_speed_flat += 0.35

	# --- Logistics, Party Limit, Food, Weight ---
	var party_limit_bonus: int = int(floor(float(sk_ldr) * 0.65 + float(sk_stw) * 0.75))
	var prisoner_limit_bonus: int = 0
	var wage_discount: float = clampf(float(sk_ldr) * 0.0025, 0.0, 0.25)
	var food_consumption_mult: float = clampf(1.0 - float(sk_stw) * 0.0025, 0.65, 1.0)
	var food_variety_morale_mult: float = 1.0 + float(sk_stw) * 0.005
	var carry_weight_bonus: float = float(sk_stw) * 4.0
	var overweight_penalty_mult: float = 1.0
	var morale_target_bonus: float = float(sk_ldr) * 0.10
	var morale_cap_bonus: float = float(sk_ldr) * 0.06
	var payroll_morale_bonus: float = 2.0
	var renown_gain_mult: float = 1.0
	var recruit_cost_mult: float = 1.0

	if _h_has(ldr_h, "ldr_25_a"):
		morale_target_bonus += 6.0
	if _h_has(ldr_h, "ldr_25_b"):
		party_limit_bonus += 12
		recruit_cost_mult *= 0.90
	if _h_has(ldr_h, "ldr_50_a"):
		wage_discount += 0.12
		payroll_morale_bonus = 4.0
	if _h_has(ldr_h, "ldr_75_a"):
		party_limit_bonus += 25
		renown_gain_mult += 0.25
	if _h_has(ldr_h, "ldr_75_b"):
		morale_cap_bonus += 6.0

	if _h_has(qm_h, "stw_25_a"):
		food_consumption_mult *= 0.88
	if _h_has(qm_h, "stw_25_b"):
		food_variety_morale_mult += 0.25
	if _h_has(qm_h, "stw_50_a"):
		carry_weight_bonus += 120.0
		overweight_penalty_mult *= 0.50
	if _h_has(qm_h, "stw_50_b"):
		party_limit_bonus += 20
		prisoner_limit_bonus += 4
	if _h_has(qm_h, "stw_75_a"):
		food_consumption_mult *= 0.85
		wage_discount += 0.08
	if _h_has(qm_h, "stw_75_b"):
		party_limit_bonus += 35
		carry_weight_bonus += 200.0

	# --- Trade & Economy ---
	var buy_price_mult: float = clampf(1.0 - float(sk_trd) * 0.0015, 0.78, 1.0)
	var sell_price_mult: float = clampf(1.0 + float(sk_trd) * 0.0015, 1.0, 1.35)
	var trade_sell_bonus_mult: float = 1.0
	var price_hint_level: int = 0
	if sk_trd >= 40:
		price_hint_level = 2
	elif sk_trd >= 15:
		price_hint_level = 1
	var ransom_mult: float = 1.0
	var bounty_gold_mult: float = 1.0
	var victory_gold_mult: float = 1.0
	var trade_xp_mult: float = 1.0

	if _h_has(trd_h, "trd_25_a"):
		price_hint_level = maxi(price_hint_level, 2)
		buy_price_mult *= 0.96
	if _h_has(trd_h, "trd_25_b"):
		trade_sell_bonus_mult *= 1.08
	if _h_has(trd_h, "trd_50_a"):
		buy_price_mult *= 0.93
	if _h_has(trd_h, "trd_50_b"):
		ransom_mult *= 1.20
		bounty_gold_mult *= 1.12
	if _h_has(trd_h, "trd_75_a"):
		buy_price_mult *= 0.94
		sell_price_mult *= 1.10
		trade_xp_mult *= 1.25
	if _h_has(trd_h, "trd_75_b"):
		bounty_gold_mult *= 1.15
		victory_gold_mult *= 1.15
		wage_discount += 0.06

	wage_discount = clampf(wage_discount, 0.0, 0.48)
	food_consumption_mult = clampf(food_consumption_mult, 0.50, 1.0)

	# --- Drill (Training & Upgrade Costs) ---
	var daily_train_xp_t12: float = float(sk_drl) * 0.55
	var daily_train_xp_t34: float = 0.0
	var camp_train_mult: float = 1.25
	var upgrade_cost_mult: float = clampf(1.0 - float(sk_drl) * 0.0025, 0.70, 1.0)
	var cavalry_upgrade_discount_mult: float = 1.0
	var recruit_start_xp: int = 0
	var battle_troop_xp_mult: float = 1.0
	var battle_cavalry_xp_mult: float = 1.0

	if _h_has(drl_h, "drl_25_a"):
		daily_train_xp_t12 += 12.0
	if _h_has(drl_h, "drl_25_b"):
		upgrade_cost_mult *= 0.88
	if _h_has(drl_h, "drl_50_a"):
		daily_train_xp_t34 = float(sk_drl) * 0.35 + 6.0
		camp_train_mult = 1.75
	if _h_has(drl_h, "drl_50_b"):
		cavalry_upgrade_discount_mult *= 0.82
		battle_cavalry_xp_mult *= 1.15
	if _h_has(drl_h, "drl_75_a"):
		daily_train_xp_t12 *= 1.50
		daily_train_xp_t34 *= 1.50
		recruit_start_xp += 45
	if _h_has(drl_h, "drl_75_b"):
		battle_troop_xp_mult *= 1.25

	# --- Engineering & Medicine ---
	var wound_save_bonus: float = float(sk_med) * 0.0028
	var wound_save_cap: float = 0.82
	var troop_heal_mult: float = 1.0 + float(sk_med) * 0.008
	var camp_heal_mult: float = 1.0 + float(sk_eng) * 0.0035
	var hero_heal_mult: float = 1.0 + float(sk_med) * 0.008
	var town_rest_hero_mult: float = 1.0 + float(sk_eng) * 0.0035
	var town_rest_cost_mult: float = clampf(1.0 - float(sk_eng) * 0.003, 0.55, 1.0)
	var camp_food_mult: float = 1.0
	var companion_kia_mult: float = 1.0
	var prisoner_capture_bonus: float = 0.0
	var siege_ladder_speed_mult: float = 1.0 + float(sk_eng) * 0.0045
	var siege_attack_mult: float = 1.0
	var siege_morale_mult: float = 1.0
	var rest_morale_bonus: float = 0.0

	if _h_has(surg_h, "med_25_a"):
		wound_save_bonus += 0.06
	if _h_has(surg_h, "med_25_b"):
		troop_heal_mult *= 1.35
	if _h_has(surg_h, "med_50_a"):
		hero_heal_mult *= 1.35
	if _h_has(surg_h, "med_50_b"):
		wound_save_bonus += 0.07
		prisoner_capture_bonus += 0.06
	if _h_has(surg_h, "med_75_a"):
		companion_kia_mult *= 0.50
		troop_heal_mult *= 1.50
	if _h_has(surg_h, "med_75_b"):
		wound_save_cap = 0.88

	if _h_has(eng_h, "eng_25_a"):
		camp_heal_mult *= 1.35
		town_rest_cost_mult *= 0.80
	if _h_has(eng_h, "eng_25_b"):
		siege_ladder_speed_mult *= 1.18
	if _h_has(eng_h, "eng_50_a"):
		rest_morale_bonus += 3.5
	if _h_has(eng_h, "eng_50_b"):
		siege_attack_mult *= 1.12
		siege_morale_mult *= 1.12
	if _h_has(eng_h, "eng_75_a"):
		camp_food_mult *= 0.75
		town_rest_hero_mult *= 1.35
	if _h_has(eng_h, "eng_75_b"):
		siege_ladder_speed_mult *= 1.30

	# --- Tactics ---
	var max_battle_squads_bonus: int = 0
	var auto_resolve_power_mult: float = 1.0 + float(sk_tac) * 0.0025
	var auto_resolve_loss_mult: float = clampf(1.0 - float(sk_tac) * 0.0025, 0.65, 1.0)
	var retreat_loss_mult: float = clampf(1.0 - float(sk_tac) * 0.0035, 0.45, 1.0)
	if _h_has(tac_h, "tac_25_a"):
		retreat_loss_mult *= 0.70
	if _h_has(tac_h, "tac_25_b"):
		auto_resolve_power_mult *= 1.12
		auto_resolve_loss_mult *= 0.88
	if _h_has(tac_h, "tac_50_a"):
		max_battle_squads_bonus += 1
	if _h_has(tac_h, "tac_75_a"):
		max_battle_squads_bonus += 1
	if _h_has(tac_h, "tac_75_b"):
		auto_resolve_power_mult *= 1.18
		auto_resolve_loss_mult *= 0.82
		victory_gold_mult *= 1.15

	# --- Army Tactical Battle Bonuses (wired into BattleSetup -> BattleWorld) ---
	var inf_hp_mult: float = 1.0 + float(sk_inf) * 0.0018
	var inf_armor_mult: float = 1.0 + float(sk_inf) * 0.0015
	var inf_dmg_mult: float = 1.0 + float(sk_inf) * 0.0015
	var inf_ap_add: float = 0.0
	var inf_shield_add: float = 0.0
	var inf_morale_add: float = 0.0
	var pike_anti_cav_mult: float = 1.0 + float(sk_inf) * 0.002
	var inf_charge_mult: float = 1.0
	if _h_has(inf_h, "inf_25_a"):
		inf_shield_add += 0.06
		inf_armor_mult *= 1.06
	if _h_has(inf_h, "inf_25_b"):
		pike_anti_cav_mult *= 1.15
		inf_dmg_mult *= 1.06
	if _h_has(inf_h, "inf_50_a"):
		inf_morale_add += 8.0
	if _h_has(inf_h, "inf_50_b"):
		inf_ap_add += 0.06
		inf_dmg_mult *= 1.08
	if _h_has(inf_h, "inf_75_a"):
		inf_hp_mult *= 1.12
		inf_armor_mult *= 1.10
	if _h_has(inf_h, "inf_75_b"):
		inf_dmg_mult *= 1.12
		inf_charge_mult *= 1.20

	var cav_speed_mult: float = 1.0 + float(sk_rid) * 0.0012
	var cav_charge_mult: float = 1.0 + float(sk_rid) * 0.0025
	var cav_dmg_mult: float = 1.0 + float(sk_rid) * 0.0012
	var cav_armor_mult: float = 1.0
	var cav_ap_add: float = 0.0
	var cav_mass_mult: float = 1.0
	var ha_reload_mult: float = 1.0
	var ha_acc_add: float = 0.0
	if _h_has(rid_h, "rid_25_a"):
		cav_speed_mult *= 1.06
	if _h_has(rid_h, "rid_25_b"):
		cav_charge_mult *= 1.15
		cav_mass_mult *= 1.10
	if _h_has(rid_h, "rid_50_a"):
		ha_reload_mult *= 0.90
		ha_acc_add += 0.06
	if _h_has(rid_h, "rid_50_b"):
		cav_armor_mult *= 1.10
		cav_ap_add += 0.06
	if _h_has(rid_h, "rid_75_a"):
		cav_speed_mult *= 1.08
	if _h_has(rid_h, "rid_75_b"):
		cav_charge_mult *= 1.22
		cav_dmg_mult *= 1.10

	var rng_acc_add: float = float(sk_rng) * 0.0015
	var rng_reload_mult: float = clampf(1.0 - float(sk_rng) * 0.0015, 0.72, 1.0)
	var rng_ammo_add: int = int(floor(float(sk_rng) * 0.08))
	var thrown_ammo_add: int = 0
	var rng_dmg_mult: float = 1.0
	var rng_ap_add: float = 0.0
	var rng_high_ground_mult: float = 1.0 + float(sk_rng) * 0.0015
	if _h_has(rng_h, "rng_25_a"):
		rng_ammo_add += 4
		thrown_ammo_add += 1
	if _h_has(rng_h, "rng_25_b"):
		rng_acc_add += 0.06
		rng_reload_mult *= 0.94
	if _h_has(rng_h, "rng_50_a"):
		rng_ap_add += 0.07
		rng_dmg_mult *= 1.06
	if _h_has(rng_h, "rng_50_b"):
		rng_high_ground_mult *= 1.15
	if _h_has(rng_h, "rng_75_a"):
		rng_reload_mult *= 0.88
		rng_ammo_add += 6
	if _h_has(rng_h, "rng_75_b"):
		rng_dmg_mult *= 1.14
		rng_acc_add += 0.08

	var army_morale_add: float = 0.0
	var army_speed_mult: float = 1.0
	var army_armor_mult: float = 1.0
	var army_hp_mult: float = 1.0
	var commander_aura_add: float = 0.0
	var tac_perk_h: CampaignHero = tac_h if tac_h != null else leader
	var ldr_perk_h: CampaignHero = ldr_h if ldr_h != null else leader
	if _h_has(scout_h, "sct_75_b"):
		army_morale_add += 6.0
	if _h_has(tac_perk_h, "tac_50_b"):
		army_morale_add += 6.0
		army_speed_mult *= 1.05
	if _h_has(ldr_perk_h, "ldr_25_a"):
		army_morale_add += 5.0
	if _h_has(ldr_perk_h, "ldr_50_b"):
		commander_aura_add += 8.0
	if _h_has(ldr_perk_h, "ldr_75_b"):
		army_morale_add += 10.0
	if _h_has(eng_h, "eng_50_a"):
		army_armor_mult *= 1.04
	if _h_has(surg_h, "med_75_b"):
		army_hp_mult *= 1.06

	var battle_bonuses: Dictionary = {
		"infantry_hp_mult": inf_hp_mult,
		"infantry_armor_mult": inf_armor_mult,
		"infantry_damage_mult": inf_dmg_mult,
		"infantry_ap_add": inf_ap_add,
		"infantry_shield_add": inf_shield_add,
		"infantry_morale_add": inf_morale_add,
		"pike_anti_cav_mult": pike_anti_cav_mult,
		"infantry_charge_mult": inf_charge_mult,
		"cavalry_speed_mult": cav_speed_mult,
		"cavalry_charge_mult": cav_charge_mult,
		"cavalry_damage_mult": cav_dmg_mult,
		"cavalry_armor_mult": cav_armor_mult,
		"cavalry_ap_add": cav_ap_add,
		"cavalry_mass_mult": cav_mass_mult,
		"horse_archer_reload_mult": ha_reload_mult,
		"horse_archer_acc_add": ha_acc_add,
		"ranged_acc_add": rng_acc_add,
		"ranged_reload_mult": rng_reload_mult,
		"ranged_ammo_add": rng_ammo_add,
		"thrown_ammo_add": thrown_ammo_add,
		"ranged_damage_mult": rng_dmg_mult,
		"ranged_ap_add": rng_ap_add,
		"ranged_high_ground_mult": rng_high_ground_mult,
		"army_morale_add": army_morale_add,
		"army_speed_mult": army_speed_mult,
		"army_armor_mult": army_armor_mult,
		"army_hp_mult": army_hp_mult,
		"commander_aura_add": commander_aura_add,
		"siege_ladder_speed_mult": siege_ladder_speed_mult,
		"siege_attack_mult": siege_attack_mult,
		"siege_morale_mult": siege_morale_mult,
	}

	return {
		"skills": {
			"infantry_tactics": sk_inf,
			"riding_combat": sk_rid,
			"ranged_command": sk_rng,
			"drill": sk_drl,
			"engineering": sk_eng,
			"scouting": sk_sct,
			"tactics": sk_tac,
			"leadership": sk_ldr,
			"trade": sk_trd,
			"steward": sk_stw,
			"medicine": sk_med,
		},
		"vision_bonus": vision_bonus,
		"map_speed_flat": map_speed_flat,
		"terrain_slowdown_reduction": terrain_slow_red,
		"mountain_forest_reduction": mountain_forest_red,
		"snow_desert_reduction": snow_desert_red,
		"cavalry_map_speed_mult": cav_map_speed_mult,
		"retreat_escape_bonus": retreat_escape_bonus,
		"party_limit_bonus": party_limit_bonus,
		"prisoner_limit_bonus": prisoner_limit_bonus,
		"wage_discount": wage_discount,
		"food_consumption_mult": food_consumption_mult,
		"food_variety_morale_mult": food_variety_morale_mult,
		"carry_weight_bonus": carry_weight_bonus,
		"overweight_penalty_mult": overweight_penalty_mult,
		"morale_target_bonus": morale_target_bonus,
		"morale_cap_bonus": morale_cap_bonus,
		"payroll_morale_bonus": payroll_morale_bonus,
		"renown_gain_mult": renown_gain_mult,
		"recruit_cost_mult": recruit_cost_mult,
		"buy_price_mult": buy_price_mult,
		"sell_price_mult": sell_price_mult,
		"trade_sell_bonus_mult": trade_sell_bonus_mult,
		"price_hint_level": price_hint_level,
		"ransom_mult": ransom_mult,
		"bounty_gold_mult": bounty_gold_mult,
		"victory_gold_mult": victory_gold_mult,
		"trade_xp_mult": trade_xp_mult,
		"daily_train_xp_t12": daily_train_xp_t12,
		"daily_train_xp_t34": daily_train_xp_t34,
		"camp_train_mult": camp_train_mult,
		"upgrade_cost_mult": upgrade_cost_mult,
		"cavalry_upgrade_discount_mult": cavalry_upgrade_discount_mult,
		"recruit_start_xp": recruit_start_xp,
		"battle_troop_xp_mult": battle_troop_xp_mult,
		"battle_cavalry_xp_mult": battle_cavalry_xp_mult,
		"wound_save_bonus": wound_save_bonus,
		"wound_save_cap": wound_save_cap,
		"troop_heal_mult": troop_heal_mult,
		"camp_heal_mult": camp_heal_mult,
		"hero_heal_mult": hero_heal_mult,
		"town_rest_hero_mult": town_rest_hero_mult,
		"town_rest_cost_mult": town_rest_cost_mult,
		"camp_food_mult": camp_food_mult,
		"companion_kia_mult": companion_kia_mult,
		"prisoner_capture_bonus": prisoner_capture_bonus,
		"siege_ladder_speed_mult": siege_ladder_speed_mult,
		"siege_attack_mult": siege_attack_mult,
		"siege_morale_mult": siege_morale_mult,
		"rest_morale_bonus": rest_morale_bonus,
		"max_battle_squads_bonus": max_battle_squads_bonus,
		"auto_resolve_power_mult": auto_resolve_power_mult,
		"auto_resolve_loss_mult": auto_resolve_loss_mult,
		"retreat_loss_mult": retreat_loss_mult,
		"battle_bonuses": battle_bonuses,
	}


static func get_ai_takeover_unlock_info(tactics_level: int, skill_rules: Dictionary = {}) -> Dictionary:
	## Data-driven commander Tactics -> Battle AI takeover tier mapping (20->T2, 40->T3, 65->T4, 82->T5).
	var raw_tbl: Variant = skill_rules.get("ai_takeover_tactics_thresholds", {})
	var pairs: Array[Dictionary] = []
	if raw_tbl is Dictionary and not (raw_tbl as Dictionary).is_empty():
		var tbl: Dictionary = raw_tbl as Dictionary
		for tk_var in tbl.keys():
			var tier_v: int = clampi(int(String(tk_var)), 1, 5)
			var req_v: int = maxi(0, int(tbl[tk_var]))
			pairs.append({"tier": tier_v, "req": req_v})
	else:
		pairs = [
			{"tier": 2, "req": 20},
			{"tier": 3, "req": 40},
			{"tier": 4, "req": 65},
			{"tier": 5, "req": 82},
		]
	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra: int = int(a["req"])
		var rb: int = int(b["req"])
		if ra != rb:
			return ra < rb
		return int(a["tier"]) < int(b["tier"])
	)

	var lv: int = maxi(0, tactics_level)
	var min_unlock_lv: int = int(pairs[0]["req"]) if not pairs.is_empty() else 20
	var unlocked_tier: int = 0
	var next_tier: int = 0
	var next_req_lv: int = 0
	for pair in pairs:
		var t_i: int = int(pair["tier"])
		var r_i: int = int(pair["req"])
		if lv >= r_i:
			unlocked_tier = maxi(unlocked_tier, t_i)
		elif next_tier == 0:
			next_tier = t_i
			next_req_lv = r_i

	return {
		"skill_id": String(skill_rules.get("ai_takeover_skill_id", "tactics")),
		"skill_level": lv,
		"tier": unlocked_tier,
		"unlocked": unlocked_tier > 0,
		"min_unlock_level": min_unlock_lv,
		"next_tier": next_tier,
		"next_req_level": next_req_lv,
	}


static func _h_has(h: CampaignHero, perk_id: String) -> bool:
	return h != null and h.alive and h.has_perk(perk_id)


static func _best_hero_for_skill(living: Array[CampaignHero], skill_id: String, fallback: CampaignHero) -> CampaignHero:
	var best: CampaignHero = fallback
	var best_val: int = best.get_skill(skill_id) if best != null else -1
	for h in living:
		var v: int = h.get_skill(skill_id)
		if v > best_val:
			best_val = v
			best = h
	return best


static func get_active_skill_provider(party: Variant, skill_id: String) -> Dictionary:
	## Describes how `skill_id` applies to the party and which living hero currently provides it.
	## mode: "personal" | "role" | "highest"
	if skill_id == "prowess":
		return {"mode": "personal", "role_id": "", "role_name_zh": "", "hero": null}
	const ROLE_BY_SKILL: Dictionary = {
		"scouting": {"id": "scout", "name_zh": "斥候"},
		"steward": {"id": "quartermaster", "name_zh": "军需官"},
		"medicine": {"id": "surgeon", "name_zh": "军医"},
		"engineering": {"id": "engineer", "name_zh": "工兵官"},
	}
	var leader: CampaignHero = party.get_player_hero() if party != null else null
	var living: Array[CampaignHero] = party.get_living_heroes() if party != null else []
	if leader == null and not living.is_empty():
		leader = living[0]
	if ROLE_BY_SKILL.has(skill_id):
		var rinfo: Dictionary = ROLE_BY_SKILL[skill_id] as Dictionary
		var rid: String = String(rinfo["id"])
		var holder: CampaignHero = party.get_role_holder(rid) if party != null else leader
		return {
			"mode": "role",
			"role_id": rid,
			"role_name_zh": String(rinfo["name_zh"]),
			"hero": holder,
		}
	var best_h: CampaignHero = _best_hero_for_skill(living, skill_id, leader)
	return {
		"mode": "highest",
		"role_id": "",
		"role_name_zh": "",
		"hero": best_h,
	}
