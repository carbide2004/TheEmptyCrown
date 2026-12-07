class_name CampaignHero
extends RefCounted
## Pure headless-safe Romance-style Hero unit (Player protagonist, Tavern NPC companions,
## or rare Bandit Boss / future Kingdom Lords).
## v0.10.0: Bannerlord-inspired 6 Attributes (1-10) x 12 Skills (0-100), Focus (0-5),
## learn-by-doing XP with learning rate & soft cap, and 3-tier milestone Perks (Lv.25/50/75),
## while retaining Total War: Three Kingdoms Romance Resilience (wounded vs lethal peril).

var id: String = ""
var name_zh: String = ""
var title_zh: String = ""
var clan_zh: String = ""
var bio_zh: String = ""
var faction_id: String = "aurelia"
var home_town_id: String = ""
var ally_id: String = ""
var rival_id: String = ""
var role: String = "heavy_cavalry"
var mounted: bool = true
var sprite_unit_id: String = "aurelia_man_at_arms"

var is_player: bool = false
var is_enemy_boss: bool = false
var is_lord: bool = false

# Bannerlord-inspired Character Progression (v0.10.0)
var level: int = 1
var xp: int = 0
var attribute_points: int = 0
var focus_points: int = 0
var attributes: Dictionary = {}      # attr_id -> int (1..10)
var skills: Dictionary = {}          # skill_id -> int (0..100)
var skill_xp: Dictionary = {}        # skill_id -> float
var focus: Dictionary = {}           # skill_id -> int (0..5)
var selected_perks: Dictionary = {}  # skill_id -> Dictionary{"25": perk_id, "50": perk_id, "75": perk_id}

# Base stats from data/heroes.json
var base_hp: float = 76.0
var base_armor: float = 8.0
var base_attack: float = 13.5
var base_charge: float = 9.0
var base_speed: float = 6.5
var base_morale: float = 84.0
var base_shield: float = 0.22
var base_ap: float = 0.14
var base_mass: float = 1.75

# Romance Resilience & Health state
var alive: bool = true
var resilient: bool = true # Healthy heroes have 1-hit knockout protection -> wounded instead of killed
var wounded_days: float = 0.0
var hp_ratio: float = 1.0 # 0.0 .. 1.0

# Economy & career ledger
var hire_cost: int = 0
var weekly_wage: int = 0
var battles_fought: int = 0
var total_kills: int = 0


func _init() -> void:
	_ensure_all_progression_keys()


func _ensure_all_progression_keys() -> void:
	for aid in SkillSystem.ATTRIBUTE_IDS:
		if not attributes.has(aid):
			attributes[aid] = 2
		else:
			attributes[aid] = clampi(int(attributes[aid]), 1, 10)
	for sid in SkillSystem.SKILL_IDS:
		if not skills.has(sid):
			skills[sid] = 5
		else:
			skills[sid] = clampi(int(skills[sid]), 0, 100)
		if not skill_xp.has(sid):
			skill_xp[sid] = 0.0
		else:
			skill_xp[sid] = maxf(0.0, float(skill_xp[sid]))
		if not focus.has(sid):
			focus[sid] = 0
		else:
			focus[sid] = clampi(int(focus[sid]), 0, 5)


static func create_player_hero(
	company_leader_name: String,
	faction_id_in: String,
	hero_data: Dictionary
) -> CampaignHero:
	var spec: Dictionary = hero_data.get("player_defaults", {}) as Dictionary
	var h: CampaignHero = CampaignHero.new()
	h.id = String(spec.get("id", "hero_player"))
	h.name_zh = company_leader_name if not company_leader_name.strip_edges().is_empty() else "佣兵团长"
	h.title_zh = String(spec.get("title_zh", "佣兵团长"))
	h.bio_zh = String(spec.get("bio_zh", ""))
	h.faction_id = faction_id_in
	h.role = String(spec.get("role", "heavy_cavalry"))
	h.mounted = bool(spec.get("mounted", true))
	var sp_map: Dictionary = spec.get("faction_sprite_units", {}) as Dictionary
	h.sprite_unit_id = String(sp_map.get(faction_id_in, "aurelia_man_at_arms"))
	h.is_player = true
	h.is_enemy_boss = false
	h.level = int(spec.get("level", 1))
	h.xp = 0
	h.attribute_points = 0
	h.focus_points = 0
	h._load_progression_from_spec(spec)
	h._load_base_stats(spec)
	h.hire_cost = 0
	h.weekly_wage = 0
	h.alive = true
	h.resilient = true
	h.wounded_days = 0.0
	h.hp_ratio = 1.0
	return h


static func create_from_template(spec: Dictionary, is_boss: bool = false, unique_id_override: String = "") -> CampaignHero:
	var h: CampaignHero = CampaignHero.new()
	h.id = unique_id_override if not unique_id_override.is_empty() else String(spec.get("id", "hero_npc"))
	h.name_zh = String(spec.get("name_zh", "无名豪杰"))
	h.title_zh = String(spec.get("title_zh", "酒馆同伴"))
	h.clan_zh = String(spec.get("clan_zh", ""))
	h.bio_zh = String(spec.get("bio_zh", ""))
	h.faction_id = String(spec.get("faction_id", "aurelia"))
	h.home_town_id = String(spec.get("home_town_id", ""))
	h.ally_id = String(spec.get("ally_id", ""))
	h.rival_id = String(spec.get("rival_id", ""))
	h.role = String(spec.get("role", "shield_infantry"))
	h.mounted = bool(spec.get("mounted", false))
	h.sprite_unit_id = String(spec.get("sprite_unit_id", "aurelia_sergeant"))
	h.is_player = false
	h.is_enemy_boss = is_boss
	h.level = int(spec.get("level", 1))
	h.xp = 0
	h.attribute_points = 0
	h.focus_points = 0
	h._load_progression_from_spec(spec)
	h._load_base_stats(spec)
	h.hire_cost = int(spec.get("hire_cost", 240))
	h.weekly_wage = int(spec.get("weekly_wage", 24))
	h.alive = true
	h.resilient = true
	h.wounded_days = 0.0
	h.hp_ratio = 1.0
	return h


static func create_lord_hero(spec: Dictionary) -> CampaignHero:
	var h: CampaignHero = create_from_template(spec, false)
	h.is_lord = true
	h.is_player = false
	h.is_enemy_boss = false
	h.hire_cost = 0
	h.weekly_wage = 0
	return h


func _load_progression_from_spec(spec: Dictionary) -> void:
	attributes.clear()
	skills.clear()
	skill_xp.clear()
	focus.clear()
	selected_perks.clear()

	if spec.has("attributes") and spec["attributes"] is Dictionary:
		var a_dict: Dictionary = spec["attributes"] as Dictionary
		for aid in SkillSystem.ATTRIBUTE_IDS:
			attributes[aid] = clampi(int(a_dict.get(aid, 2)), 1, 10)
	if spec.has("skills") and spec["skills"] is Dictionary:
		var s_dict: Dictionary = spec["skills"] as Dictionary
		for sid in SkillSystem.SKILL_IDS:
			skills[sid] = clampi(int(s_dict.get(sid, 6)), 0, 100)
	if spec.has("focus") and spec["focus"] is Dictionary:
		var f_dict: Dictionary = spec["focus"] as Dictionary
		for sid in SkillSystem.SKILL_IDS:
			focus[sid] = clampi(int(f_dict.get(sid, 0)), 0, 5)
	if spec.has("selected_perks") and spec["selected_perks"] is Dictionary:
		var sp_dict: Dictionary = spec["selected_perks"] as Dictionary
		for sid_var in sp_dict.keys():
			var sid: String = String(sid_var)
			if sp_dict[sid_var] is Dictionary:
				selected_perks[sid] = (sp_dict[sid_var] as Dictionary).duplicate(true)
	_ensure_all_progression_keys()
	_rebuild_perk_set()


func _load_base_stats(spec: Dictionary) -> void:
	base_hp = float(spec.get("base_hp", 76.0))
	base_armor = float(spec.get("base_armor", 8.0))
	base_attack = float(spec.get("base_attack", 13.5))
	base_charge = float(spec.get("base_charge", 9.0))
	base_speed = float(spec.get("base_speed", 6.5 if mounted else 5.0))
	base_morale = float(spec.get("base_morale", 84.0))
	base_shield = float(spec.get("base_shield", 0.22))
	base_ap = float(spec.get("base_ap", 0.14))
	base_mass = float(spec.get("base_mass", 1.75 if mounted else 1.25))


# =========================================================================
# Attribute, Skill, Focus & Perk Queries / Progression
# =========================================================================

func get_attribute(attr_id: String) -> int:
	return clampi(int(attributes.get(attr_id, 2)), 1, 10)


func get_skill(skill_id: String) -> int:
	return clampi(int(skills.get(skill_id, 0)), 0, 100)


func get_focus(skill_id: String) -> int:
	return clampi(int(focus.get(skill_id, 0)), 0, 5)


func get_skill_xp(skill_id: String) -> float:
	return maxf(0.0, float(skill_xp.get(skill_id, 0.0)))


func get_selected_perk(skill_id: String, tier: int) -> String:
	if not selected_perks.has(skill_id):
		return ""
	var tmap: Dictionary = selected_perks[skill_id] as Dictionary
	return String(tmap.get(str(tier), ""))


var _perk_set: Dictionary = {} # perk_id -> true (O(1) cache of selected_perks)


func _rebuild_perk_set() -> void:
	_perk_set.clear()
	for sid_var in selected_perks.keys():
		var tmap: Dictionary = selected_perks[sid_var] as Dictionary
		for tk in tmap.keys():
			var pid: String = String(tmap[tk])
			if not pid.is_empty():
				_perk_set[pid] = true


func has_perk(perk_id: String) -> bool:
	if perk_id.is_empty():
		return false
	if _perk_set.is_empty() and not selected_perks.is_empty():
		_rebuild_perk_set()
	return _perk_set.has(perk_id)


func get_unclaimed_perk_count(skill_data: Dictionary) -> int:
	var count: int = 0
	var skills_tbl: Dictionary = skill_data.get("skills", {}) as Dictionary
	for sid in SkillSystem.SKILL_IDS:
		var lv: int = get_skill(sid)
		var sdef: Dictionary = skills_tbl.get(sid, {}) as Dictionary
		var perks_tbl: Dictionary = sdef.get("perks", {}) as Dictionary
		for tier in SkillSystem.PERK_TIERS:
			if lv >= tier and perks_tbl.has(str(tier)) and get_selected_perk(sid, tier).is_empty():
				count += 1
	return count


func has_unclaimed_perks(skill_data: Dictionary) -> bool:
	return get_unclaimed_perk_count(skill_data) > 0


func has_unspent_points(skill_data: Dictionary = {}) -> bool:
	if not alive:
		return false
	if attribute_points > 0 or focus_points > 0:
		return true
	if not skill_data.is_empty() and has_unclaimed_perks(skill_data):
		return true
	return false


func get_top_skills_summary(skill_data: Dictionary, top_n: int = 3) -> String:
	var pairs: Array[Dictionary] = []
	for sid in SkillSystem.SKILL_IDS:
		pairs.append({"id": sid, "val": get_skill(sid)})
	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["val"]) > int(b["val"])
	)
	var parts: PackedStringArray = PackedStringArray()
	for i in range(mini(top_n, pairs.size())):
		var sid: String = String(pairs[i]["id"])
		parts.append("%s%d" % [SkillSystem.get_skill_name_zh(skill_data, sid), int(pairs[i]["val"])])
	return " · ".join(parts)


func get_xp_for_next_level(hero_rules: Dictionary) -> int:
	var max_lv: int = int(hero_rules.get("max_level", 30))
	if level >= max_lv:
		return 0
	var base_xp: int = int(hero_rules.get("xp_base", 150))
	var per_lv: int = int(hero_rules.get("xp_per_level", 55))
	return base_xp + maxi(0, level - 1) * per_lv


func add_xp(amount: int, hero_rules: Dictionary) -> int:
	if not alive or amount <= 0:
		return 0
	var max_lv: int = int(hero_rules.get("max_level", 30))
	var focus_per_lv: int = int(hero_rules.get("focus_points_per_level", 1))
	var attr_every: int = maxi(1, int(hero_rules.get("attribute_point_every_n_levels", 3)))
	xp += amount
	var levels_gained: int = 0
	while level < max_lv:
		var req: int = get_xp_for_next_level(hero_rules)
		if req <= 0 or xp < req:
			break
		xp -= req
		level += 1
		focus_points += focus_per_lv
		if level % attr_every == 0:
			attribute_points += 1
		levels_gained += 1
	if level >= max_lv:
		xp = 0
	return levels_gained


func add_skill_xp(
	skill_id: String,
	raw_xp: float,
	skill_data: Dictionary,
	hero_rules: Dictionary = {}
) -> Dictionary:
	## Learn-by-doing XP: scaled by Attribute + Focus learning rate & soft cap.
	## Each skill level-up also feeds Hero Level XP (Bannerlord loop).
	if not alive or raw_xp <= 0.0 or not SkillSystem.SKILL_IDS.has(skill_id):
		return {"effective_xp": 0.0, "skill_levels_gained": 0, "hero_levels_gained": 0}
	var srules: Dictionary = skill_data.get("rules", {}) as Dictionary
	var max_sk: int = int(srules.get("max_skill_level", 100))
	var attr_id: String = SkillSystem.get_attribute_for_skill(skill_id)
	var attr_val: int = get_attribute(attr_id)
	var foc_val: int = get_focus(skill_id)
	var cur_lv: int = get_skill(skill_id)
	if cur_lv >= max_sk:
		return {"effective_xp": 0.0, "skill_levels_gained": 0, "hero_levels_gained": 0}

	var rate: float = SkillSystem.get_learning_rate(attr_val, foc_val, cur_lv, srules)
	if rate <= 0.0:
		return {"effective_xp": 0.0, "skill_levels_gained": 0, "hero_levels_gained": 0}

	var eff_xp: float = raw_xp * rate
	var cur_xp: float = get_skill_xp(skill_id) + eff_xp
	var sk_gained: int = 0
	while cur_lv < max_sk:
		var step_rate: float = SkillSystem.get_learning_rate(attr_val, foc_val, cur_lv, srules)
		if step_rate <= 0.0:
			cur_xp = 0.0
			break
		var req: float = SkillSystem.get_xp_for_next_skill_level(cur_lv, srules)
		if req <= 0.0 or cur_xp < req:
			break
		cur_xp -= req
		cur_lv += 1
		sk_gained += 1

	skills[skill_id] = cur_lv
	skill_xp[skill_id] = 0.0 if cur_lv >= max_sk else cur_xp

	var hero_lvs: int = 0
	if sk_gained > 0:
		var xp_per_sk: int = int(srules.get("hero_xp_per_skill_level", 48))
		hero_lvs = add_xp(sk_gained * xp_per_sk, hero_rules)

	return {
		"effective_xp": eff_xp,
		"skill_levels_gained": sk_gained,
		"hero_levels_gained": hero_lvs,
	}


func spend_attribute_point(attr_id: String, skill_rules: Dictionary = {}) -> bool:
	if not alive or attribute_points <= 0:
		return false
	if not SkillSystem.ATTRIBUTE_IDS.has(attr_id):
		return false
	var max_a: int = int(skill_rules.get("max_attribute", 10))
	var cur: int = get_attribute(attr_id)
	if cur >= max_a:
		return false
	attributes[attr_id] = cur + 1
	attribute_points -= 1
	return true


func spend_focus_point(skill_id: String, skill_rules: Dictionary = {}) -> bool:
	if not alive or focus_points <= 0:
		return false
	if not SkillSystem.SKILL_IDS.has(skill_id):
		return false
	var max_f: int = int(skill_rules.get("max_focus", 5))
	var cur: int = get_focus(skill_id)
	if cur >= max_f:
		return false
	focus[skill_id] = cur + 1
	focus_points -= 1
	return true


func select_perk(skill_id: String, tier: int, perk_id: String, skill_data: Dictionary) -> bool:
	if not alive or not SkillSystem.SKILL_IDS.has(skill_id):
		return false
	if get_skill(skill_id) < tier:
		return false
	if not get_selected_perk(skill_id, tier).is_empty():
		return false
	var sdef: Dictionary = SkillSystem.get_skill_def(skill_data, skill_id)
	var perks_tbl: Dictionary = sdef.get("perks", {}) as Dictionary
	var opts: Array = perks_tbl.get(str(tier), []) as Array
	var valid: bool = false
	for opt_var in opts:
		if opt_var is Dictionary and String((opt_var as Dictionary).get("id", "")) == perk_id:
			valid = true
			break
	if not valid:
		return false
	if not selected_perks.has(skill_id):
		selected_perks[skill_id] = {}
	var tmap: Dictionary = selected_perks[skill_id] as Dictionary
	tmap[str(tier)] = perk_id
	selected_perks[skill_id] = tmap
	_perk_set[perk_id] = true
	return true


func undo_attribute_point(attr_id: String, skill_rules: Dictionary = {}) -> bool:
	if not alive or not SkillSystem.ATTRIBUTE_IDS.has(attr_id):
		return false
	var min_a: int = int(skill_rules.get("min_attribute", 1))
	var cur: int = get_attribute(attr_id)
	if cur <= min_a:
		return false
	attributes[attr_id] = cur - 1
	attribute_points += 1
	return true


func undo_focus_point(skill_id: String, skill_rules: Dictionary = {}) -> bool:
	if not alive or not SkillSystem.SKILL_IDS.has(skill_id):
		return false
	var min_f: int = int(skill_rules.get("min_focus", 0))
	var cur: int = get_focus(skill_id)
	if cur <= min_f:
		return false
	focus[skill_id] = cur - 1
	focus_points += 1
	return true


func undo_perk(skill_id: String, tier: int, expected_perk_id: String) -> bool:
	if not alive or not SkillSystem.SKILL_IDS.has(skill_id) or expected_perk_id.is_empty():
		return false
	if get_selected_perk(skill_id, tier) != expected_perk_id:
		return false
	var tmap: Dictionary = selected_perks[skill_id] as Dictionary
	tmap.erase(str(tier))
	if tmap.is_empty():
		selected_perks.erase(skill_id)
	else:
		selected_perks[skill_id] = tmap
	_rebuild_perk_set()
	return true


# =========================================================================
# Romance Health & Personal Combat Stats
# =========================================================================

func is_gravely_wounded() -> bool:
	return (not resilient) or wounded_days > 0.01


func is_combat_ready() -> bool:
	return alive and resilient and wounded_days <= 0.01


func is_wounded() -> bool:
	return is_gravely_wounded() or hp_ratio < 0.85


func get_status_label_zh() -> String:
	if not alive:
		return "已阵亡"
	if not resilient or wounded_days > 0.01:
		var days_i: int = maxi(1, int(ceil(wounded_days)))
		return "重伤(无韧性·休%d天)" % days_i
	if hp_ratio < 0.99:
		return "轻伤(%d%%)" % int(round(hp_ratio * 100.0))
	return "健康(有韧性)"


func get_computed_max_hp(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("prowess_growth", {}) as Dictionary
	var p_lv: float = float(get_skill("prowess"))
	var hp: float = base_hp + p_lv * float(g.get("hp_per_lv", 5.4))
	if has_perk("prowess_25_a"):
		hp += 35.0
	if has_perk("prowess_75_a"):
		hp += 60.0
	return hp


func get_computed_armor(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("prowess_growth", {}) as Dictionary
	var p_lv: float = float(get_skill("prowess"))
	var arm: float = base_armor + p_lv * float(g.get("armor_per_lv", 0.30))
	if has_perk("prowess_25_a"):
		arm += 5.0
	if has_perk("prowess_75_a"):
		arm += 8.0
	return arm


func get_computed_attack(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("prowess_growth", {}) as Dictionary
	var is_ranged_hero: bool = (role == "archer" or role == "crossbowman" or role == "horse_archer")
	var p_lv: float = float(get_skill("prowess"))
	var r_lv: float = float(get_skill("ranged_command")) if is_ranged_hero else 0.0
	var atk: float = base_attack + p_lv * float(g.get("attack_per_lv", 0.45)) + r_lv * 0.14
	if has_perk("prowess_25_b"):
		atk += 5.0
	return atk


func get_computed_charge(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("prowess_growth", {}) as Dictionary
	var p_lv: float = float(get_skill("prowess"))
	var rid_lv: float = float(get_skill("riding_combat")) if mounted else 0.0
	var chg: float = base_charge + p_lv * float(g.get("charge_per_lv", 0.36)) + rid_lv * 0.15
	if has_perk("prowess_75_b"):
		chg += 10.0
	return chg


func get_cleave_targets(hero_rules: Dictionary) -> int:
	if role == "archer" or role == "crossbowman" or role == "horse_archer":
		return 0
	var g: Dictionary = hero_rules.get("prowess_growth", {}) as Dictionary
	var req2: int = int(g.get("cleave2_req", 45))
	var req1: int = int(g.get("cleave1_req", 10))
	var p_lv: int = get_skill("prowess")
	var n: int = 0
	if p_lv >= req2:
		n = 2
	elif p_lv >= req1:
		n = 1
	if has_perk("prowess_75_b"):
		n += 1
	return n


func get_commander_aura_bonus(hero_rules: Dictionary, extra_aura: float = 0.0) -> float:
	var g: Dictionary = hero_rules.get("prowess_growth", {}) as Dictionary
	var ldr_lv: float = float(get_skill("leadership"))
	return 10.0 + ldr_lv * float(g.get("leadership_aura_per_lv", 0.18)) + extra_aura


func get_combat_strength(hero_rules: Dictionary) -> float:
	if not alive:
		return 0.0
	return estimate_combat_strength(
		get_computed_max_hp(hero_rules),
		get_computed_attack(hero_rules),
		get_computed_armor(hero_rules),
		get_cleave_targets(hero_rules),
		mounted,
		hp_ratio
	)


static func estimate_combat_strength(
	max_hp: float, attack: float, armor: float, cleave_targets: int, p_mounted: bool, p_hp_ratio: float
) -> float:
	var cleave_mult: float = 1.0 + float(cleave_targets) * 0.25
	var mnt_mult: float = 1.20 if p_mounted else 1.0
	var eff_hp_ratio: float = clampf(p_hp_ratio, 0.25, 1.0)
	return ((max_hp * 0.14 + attack * 1.15 + armor * 0.65) * cleave_mult * mnt_mult) * eff_hp_ratio


func to_battle_unit_def(registry: DataRegistry, hero_rules: Dictionary, extra_aura: float = 0.0) -> Dictionary:
	## Builds a complete unit_def dictionary for BattleWorld without mutating units.json.
	var base_udef: Dictionary = registry.get_unit(sprite_unit_id).duplicate(true)
	if base_udef.is_empty():
		base_udef = registry.get_unit("aurelia_man_at_arms").duplicate(true)

	var g: Dictionary = hero_rules.get("prowess_growth", {}) as Dictionary
	var p_lv: float = float(get_skill("prowess"))
	var rid_lv: float = float(get_skill("riding_combat"))
	var rng_lv: float = float(get_skill("ranged_command"))
	var ldr_lv: float = float(get_skill("leadership"))

	var shield_val: float = base_shield + p_lv * float(g.get("shield_per_lv", 0.002))
	if has_perk("prowess_75_a"):
		shield_val += 0.08
	shield_val = clampf(shield_val, 0.0, 0.62)

	var ap_val: float = base_ap + p_lv * float(g.get("ap_per_lv", 0.0022))
	if has_perk("prowess_25_b"):
		ap_val += 0.06
	ap_val = clampf(ap_val, 0.05, 0.60)

	var spd_val: float = base_speed + p_lv * float(g.get("speed_per_lv", 0.008))
	if mounted:
		spd_val += rid_lv * float(g.get("riding_speed_per_lv", 0.015))
	spd_val = clampf(spd_val, 4.4, 11.2 if mounted else 6.6)

	var mass_val: float = base_mass + p_lv * float(g.get("mass_per_lv", 0.012))
	var cleave_n: int = get_cleave_targets(hero_rules)
	var cleave_m: float = 0.62 if cleave_n >= 2 else 0.55
	if has_perk("prowess_50_b"):
		cleave_m += 0.15

	var atk_cd: float = clampf(1.22 - p_lv * 0.0032, 0.80, 1.28)
	if has_perk("prowess_50_b"):
		atk_cd = maxf(0.74, atk_cd * 0.92)

	var is_ranged_hero: bool = (role == "archer" or role == "crossbowman" or role == "horse_archer")

	base_udef["id"] = "hero::" + id
	base_udef["name_zh"] = "%s (Lv.%d)" % [name_zh, level]
	base_udef["name_en"] = name_zh
	base_udef["faction"] = faction_id
	base_udef["tier"] = clampi(1 + level / 4, 1, 5)
	base_udef["role"] = role
	base_udef["mounted"] = mounted
	base_udef["hp"] = get_computed_max_hp(hero_rules)
	base_udef["armor"] = get_computed_armor(hero_rules)
	base_udef["attack_damage"] = get_computed_attack(hero_rules)
	base_udef["attack_cooldown"] = clampf(float(base_udef.get("attack_cooldown", 1.85)) * (1.0 - rng_lv * 0.002), 1.0, 4.2) if is_ranged_hero else atk_cd
	base_udef["attack_range"] = float(base_udef.get("attack_range", 44.0)) if is_ranged_hero else (2.15 if mounted else 1.95)
	base_udef["move_speed"] = spd_val
	base_udef["shield_block_front"] = 0.0 if is_ranged_hero else shield_val
	base_udef["charge_bonus"] = get_computed_charge(hero_rules)
	base_udef["mass"] = mass_val
	base_udef["morale_base"] = clampf(base_morale + ldr_lv * 0.16, 78.0, 99.0)
	base_udef["armor_pierce"] = ap_val
	base_udef["default_squad_size"] = 1
	base_udef["is_hero"] = true
	base_udef["hero_id"] = id
	base_udef["hero_level"] = level
	base_udef["cleave_targets"] = cleave_n
	base_udef["cleave_mult"] = cleave_m
	base_udef["commander_aura_bonus"] = get_commander_aura_bonus(hero_rules, extra_aura)
	if not is_ranged_hero:
		base_udef["ammo"] = 0
		base_udef["thrown_ammo"] = 0
	else:
		var h_ammo: int = maxi(24, int(base_udef.get("ammo", 28)) + int(floor(rng_lv * 0.12)))
		var h_acc: float = 0.68 + rng_lv * float(g.get("ranged_acc_per_lv", 0.0025))
		var h_cd: float = float(base_udef.get("attack_cooldown", 1.85))
		var h_dmg: float = float(base_udef["attack_damage"])
		var h_ap: float = float(base_udef["armor_pierce"])
		var h_hg: float = 1.0 + rng_lv * 0.0015
		if has_perk("rng_25_a"):
			h_ammo += 4
		if has_perk("rng_25_b"):
			h_acc += 0.06
			h_cd *= 0.94
		if has_perk("rng_50_a"):
			h_ap += 0.07
			h_dmg *= 1.06
		if has_perk("rng_50_b"):
			h_hg *= 1.15
		if has_perk("rng_75_a"):
			h_cd *= 0.88
			h_ammo += 6
		if has_perk("rng_75_b"):
			h_dmg *= 1.14
			h_acc += 0.08
		base_udef["ammo"] = h_ammo
		base_udef["ranged_accuracy"] = clampf(h_acc, 0.65, 0.98)
		base_udef["attack_cooldown"] = clampf(h_cd, 0.78, 4.2)
		base_udef["attack_damage"] = h_dmg
		base_udef["armor_pierce"] = clampf(h_ap, 0.05, 0.80)
		base_udef["ranged_high_ground_mult"] = h_hg
	return base_udef


func get_wounded_deploy_hp_floor(hero_rules: Dictionary) -> float:
	var base_r: float = float(hero_rules.get("wounded_deploy_hp_ratio", 0.45))
	if has_perk("prowess_50_a"):
		base_r += 0.15
	return clampf(base_r, 0.30, 0.75)


func get_deploy_start_hp_ratio(hero_rules: Dictionary) -> float:
	## Computes starting HP ratio for battle deployment; prowess_50_a raises the deploy HP floor by +15%.
	var bonus_floor: float = 0.15 if has_perk("prowess_50_a") else 0.0
	if resilient:
		return clampf(hp_ratio, clampf(0.35 + bonus_floor, 0.35, 0.75), 1.0)
	var wounded_ceil: float = get_wounded_deploy_hp_floor(hero_rules)
	var wounded_floor: float = clampf(0.25 + bonus_floor, 0.25, wounded_ceil)
	return clampf(hp_ratio, wounded_floor, wounded_ceil)


func apply_knockout(
	hero_rules: Dictionary,
	rng: RandomNumberGenerator,
	companion_kia_mult: float = 1.0
) -> Dictionary:
	## Total War: Three Kingdoms Romance Resilience resolution when HP hits 0 in battle.
	var day_mult: float = 0.75 if has_perk("prowess_50_a") else 1.0
	var base_days: float = float(hero_rules.get("base_wounded_days", 5.0)) * day_mult
	var extra_days: float = float(hero_rules.get("extra_wounded_days_on_repeat", 3.0)) * day_mult
	var deploy_w_hp: float = get_wounded_deploy_hp_floor(hero_rules)

	if resilient:
		resilient = false
		wounded_days = base_days
		hp_ratio = deploy_w_hp * 0.75
		return {
			"outcome": "wounded",
			"died": false,
			"wounded_days": wounded_days,
		}

	if is_player or is_lord:
		wounded_days = maxf(wounded_days, base_days) + extra_days
		hp_ratio = 0.25
		return {
			"outcome": "gravely_wounded",
			"died": false,
			"wounded_days": wounded_days,
		}

	var death_p: float = clampf(float(hero_rules.get("companion_death_chance_when_wounded", 0.75)) * companion_kia_mult, 0.05, 0.95)
	if rng.randf() < death_p:
		alive = false
		hp_ratio = 0.0
		wounded_days = 0.0
		return {
			"outcome": "killed",
			"died": true,
			"wounded_days": 0.0,
		}

	wounded_days = maxf(wounded_days, base_days) + extra_days
	hp_ratio = 0.25
	return {
		"outcome": "gravely_wounded",
		"died": false,
		"wounded_days": wounded_days,
	}


func tick_daily_recovery(recovery_mult: float = 1.0) -> bool:
	## Advances daily healing; returns true if hero fully recovered Resilience today.
	if not alive:
		return false
	var was_wounded: bool = (not resilient) or (wounded_days > 0.01)
	var step_days: float = maxf(0.5, recovery_mult)
	if wounded_days > 0.0:
		wounded_days = maxf(0.0, wounded_days - step_days)
	hp_ratio = minf(1.0, hp_ratio + 0.18 * step_days)
	if was_wounded and wounded_days <= 0.01:
		wounded_days = 0.0
		resilient = true
		hp_ratio = 1.0
		return true
	return false


func to_dict() -> Dictionary:
	return {
		"schema_version": 2,
		"id": id,
		"name_zh": name_zh,
		"title_zh": title_zh,
		"clan_zh": clan_zh,
		"bio_zh": bio_zh,
		"faction_id": faction_id,
		"home_town_id": home_town_id,
		"ally_id": ally_id,
		"rival_id": rival_id,
		"role": role,
		"mounted": mounted,
		"sprite_unit_id": sprite_unit_id,
		"is_player": is_player,
		"is_enemy_boss": is_enemy_boss,
		"is_lord": is_lord,
		"level": level,
		"xp": xp,
		"attribute_points": attribute_points,
		"focus_points": focus_points,
		"attributes": attributes.duplicate(true),
		"skills": skills.duplicate(true),
		"skill_xp": skill_xp.duplicate(true),
		"focus": focus.duplicate(true),
		"selected_perks": selected_perks.duplicate(true),
		"base_hp": base_hp,
		"base_armor": base_armor,
		"base_attack": base_attack,
		"base_charge": base_charge,
		"base_speed": base_speed,
		"base_morale": base_morale,
		"base_shield": base_shield,
		"base_ap": base_ap,
		"base_mass": base_mass,
		"alive": alive,
		"resilient": resilient,
		"wounded_days": wounded_days,
		"hp_ratio": hp_ratio,
		"hire_cost": hire_cost,
		"weekly_wage": weekly_wage,
		"battles_fought": battles_fought,
		"total_kills": total_kills,
	}


static func from_dict(d: Dictionary) -> CampaignHero:
	var h: CampaignHero = CampaignHero.new()
	h.id = String(d.get("id", "hero_unknown"))
	h.name_zh = String(d.get("name_zh", "无名英雄"))
	h.title_zh = String(d.get("title_zh", ""))
	h.clan_zh = String(d.get("clan_zh", ""))
	h.bio_zh = String(d.get("bio_zh", ""))
	h.faction_id = String(d.get("faction_id", "aurelia"))
	h.home_town_id = String(d.get("home_town_id", ""))
	h.ally_id = String(d.get("ally_id", ""))
	h.rival_id = String(d.get("rival_id", ""))
	h.role = String(d.get("role", "heavy_cavalry"))
	h.mounted = bool(d.get("mounted", true))
	h.sprite_unit_id = String(d.get("sprite_unit_id", "aurelia_man_at_arms"))
	h.is_player = bool(d.get("is_player", false))
	h.is_enemy_boss = bool(d.get("is_enemy_boss", false))
	h.is_lord = bool(d.get("is_lord", false))
	h.level = int(d.get("level", 1))
	h.xp = int(d.get("xp", 0))
	h._load_base_stats(d)
	h.alive = bool(d.get("alive", true))
	h.resilient = bool(d.get("resilient", true))
	h.wounded_days = float(d.get("wounded_days", 0.0))
	h.hp_ratio = clampf(float(d.get("hp_ratio", 1.0)), 0.0, 1.0)
	h.hire_cost = int(d.get("hire_cost", 0))
	h.weekly_wage = int(d.get("weekly_wage", 0))
	h.battles_fought = int(d.get("battles_fought", 0))
	h.total_kills = int(d.get("total_kills", 0))

	if d.has("attributes") and d["attributes"] is Dictionary and d.has("skills") and d["skills"] is Dictionary:
		h.attribute_points = int(d.get("attribute_points", 0))
		h.focus_points = int(d.get("focus_points", 0))
		h._load_progression_from_spec(d)
		if d.has("skill_xp") and d["skill_xp"] is Dictionary:
			var sxp: Dictionary = d["skill_xp"] as Dictionary
			for sid in SkillSystem.SKILL_IDS:
				h.skill_xp[sid] = maxf(0.0, float(sxp.get(sid, 0.0)))
	else:
		# Smooth migration from v0.9 4-stat hero schema (vigor/martial/leadership/medicine/stat_points)
		var old_vig: int = int(d.get("vigor", 1))
		var old_mar: int = int(d.get("martial", 1))
		var old_ldr: int = int(d.get("leadership", 1))
		var old_med: int = int(d.get("medicine", 0))
		var old_pts: int = int(d.get("stat_points", 0))

		h.attributes = {
			"vigor": clampi(1 + (old_vig + old_mar) / 2, 1, 10),
			"control": clampi(1 + old_mar / 2 + (1 if h.mounted else 0), 1, 10),
			"endurance": clampi(1 + old_vig / 2, 1, 10),
			"cunning": clampi(1 + h.level / 4, 1, 10),
			"social": clampi(1 + old_ldr, 1, 10),
			"intelligence": clampi(1 + old_med, 1, 10),
		}
		h.skills = {
			"prowess": clampi(6 + (old_vig + old_mar) * 6, 0, 100),
			"infantry_tactics": clampi(6 + old_vig * 5, 0, 100),
			"riding_combat": clampi((10 if h.mounted else 4) + old_mar * 5, 0, 100),
			"ranged_command": clampi((12 if (h.role == "archer" or h.role == "horse_archer") else 4) + old_mar * 4, 0, 100),
			"drill": clampi(6 + old_ldr * 4, 0, 100),
			"engineering": clampi(4 + old_vig * 3, 0, 100),
			"scouting": clampi(6 + h.level * 2, 0, 100),
			"tactics": clampi(6 + old_ldr * 4, 0, 100),
			"leadership": clampi(6 + old_ldr * 10, 0, 100),
			"trade": clampi(6 + old_ldr * 3, 0, 100),
			"steward": clampi(8 + old_ldr * 5 + old_med * 3, 0, 100),
			"medicine": clampi(4 + old_med * 12, 0, 100),
		}
		h.focus = {
			"prowess": clampi(old_mar / 2, 0, 5),
			"infantry_tactics": clampi(old_vig / 3, 0, 5),
			"riding_combat": clampi(old_mar / 2 if h.mounted else 0, 0, 5),
			"ranged_command": clampi(old_mar / 2 if (h.role == "archer" or h.role == "horse_archer") else 0, 0, 5),
			"drill": 0,
			"engineering": 0,
			"scouting": 0,
			"tactics": clampi(old_ldr / 2, 0, 5),
			"leadership": clampi(old_ldr, 0, 5),
			"trade": 0,
			"steward": clampi((old_ldr + old_med) / 2, 0, 5),
			"medicine": clampi(old_med, 0, 5),
		}
		h.focus_points = old_pts
		h.attribute_points = old_pts / 3
		h._ensure_all_progression_keys()
	return h
