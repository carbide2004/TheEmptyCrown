class_name CampaignHero
extends RefCounted
## Pure headless-safe Romance-style Hero unit (Player protagonist, Tavern NPC companions,
## or rare Bandit Boss / future Kingdom Lords).
## Starts near regular-soldier strength at Lv.1 and levels up Mount & Blade style into an
## elite martial general, with Total War: Three Kingdoms Romance Resilience (wounded vs lethal peril).

var id: String = ""
var name_zh: String = ""
var title_zh: String = ""
var bio_zh: String = ""
var faction_id: String = "aurelia"
var role: String = "heavy_cavalry"
var mounted: bool = true
var sprite_unit_id: String = "aurelia_man_at_arms"

var is_player: bool = false
var is_enemy_boss: bool = false

# Mount & Blade style progression
var level: int = 1
var xp: int = 0
var stat_points: int = 0
var vigor: int = 1      # 体魄: HP, armor, shield
var martial: int = 1    # 武艺: attack, charge, AP, speed, limited cleave
var leadership: int = 1 # 统御: party limit, commander morale aura, wage discount
var medicine: int = 1   # 医术: troop wound-save chance, hero recovery speed

# Base stats from data/heroes.json
var base_hp: float = 74.0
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
	h.stat_points = 0
	h.vigor = int(spec.get("vigor", 1))
	h.martial = int(spec.get("martial", 1))
	h.leadership = int(spec.get("leadership", 1))
	h.medicine = int(spec.get("medicine", 1))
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
	h.bio_zh = String(spec.get("bio_zh", ""))
	h.faction_id = String(spec.get("faction_id", "aurelia"))
	h.role = String(spec.get("role", "shield_infantry"))
	h.mounted = bool(spec.get("mounted", false))
	h.sprite_unit_id = String(spec.get("sprite_unit_id", "aurelia_sergeant"))
	h.is_player = false
	h.is_enemy_boss = is_boss
	h.level = int(spec.get("level", 1))
	h.xp = 0
	h.stat_points = 0
	h.vigor = int(spec.get("vigor", 1))
	h.martial = int(spec.get("martial", 1))
	h.leadership = int(spec.get("leadership", 0))
	h.medicine = int(spec.get("medicine", 0))
	h._load_base_stats(spec)
	h.hire_cost = int(spec.get("hire_cost", 240))
	h.weekly_wage = int(spec.get("weekly_wage", 24))
	h.alive = true
	h.resilient = true
	h.wounded_days = 0.0
	h.hp_ratio = 1.0
	return h


func _load_base_stats(spec: Dictionary) -> void:
	base_hp = float(spec.get("base_hp", 74.0))
	base_armor = float(spec.get("base_armor", 8.0))
	base_attack = float(spec.get("base_attack", 13.5))
	base_charge = float(spec.get("base_charge", 9.0))
	base_speed = float(spec.get("base_speed", 6.5 if mounted else 5.0))
	base_morale = float(spec.get("base_morale", 84.0))
	base_shield = float(spec.get("base_shield", 0.22))
	base_ap = float(spec.get("base_ap", 0.14))
	base_mass = float(spec.get("base_mass", 1.75 if mounted else 1.25))


func is_wounded() -> bool:
	return (not resilient) or wounded_days > 0.01 or hp_ratio < 0.85


func get_status_label_zh() -> String:
	if not alive:
		return "已阵亡"
	if not resilient or wounded_days > 0.01:
		var days_i: int = maxi(1, int(ceil(wounded_days)))
		return "重伤(无韧性·休%d天)" % days_i
	if hp_ratio < 0.99:
		return "轻伤(%d%%)" % int(round(hp_ratio * 100.0))
	return "健康(有韧性)"


func get_xp_for_next_level(hero_rules: Dictionary) -> int:
	var max_lv: int = int(hero_rules.get("max_level", 20))
	if level >= max_lv:
		return 0
	var base_xp: int = int(hero_rules.get("xp_base", 100))
	var per_lv: int = int(hero_rules.get("xp_per_level", 75))
	return base_xp + maxi(0, level - 1) * per_lv


func add_xp(amount: int, hero_rules: Dictionary) -> int:
	if not alive or amount <= 0:
		return 0
	var max_lv: int = int(hero_rules.get("max_level", 20))
	var pts_per_lv: int = int(hero_rules.get("points_per_level", 1))
	xp += amount
	var levels_gained: int = 0
	while level < max_lv:
		var req: int = get_xp_for_next_level(hero_rules)
		if req <= 0 or xp < req:
			break
		xp -= req
		level += 1
		stat_points += pts_per_lv
		levels_gained += 1
	if level >= max_lv:
		xp = 0
	return levels_gained


func spend_stat_point(stat_name: String) -> bool:
	if not alive or stat_points <= 0:
		return false
	match stat_name:
		"vigor":
			vigor += 1
		"martial":
			martial += 1
		"leadership":
			leadership += 1
		"medicine":
			medicine += 1
		_:
			return false
	stat_points -= 1
	return true


func get_computed_max_hp(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	return base_hp + float(vigor) * float(g.get("vigor_hp", 26.0))


func get_computed_armor(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	return base_armor + float(vigor) * float(g.get("vigor_armor", 2.4))


func get_computed_attack(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	return base_attack + float(martial) * float(g.get("martial_attack", 3.1))


func get_computed_charge(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	return base_charge + float(martial) * float(g.get("martial_charge", 2.3))


func get_cleave_targets(hero_rules: Dictionary) -> int:
	if role == "archer" or role == "crossbowman" or role == "horse_archer":
		return 0
	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	var req2: int = int(g.get("martial_cleave2_req", 8))
	var req1: int = int(g.get("martial_cleave1_req", 4))
	if martial >= req2:
		return 2
	if martial >= req1:
		return 1
	return 0


func get_commander_aura_bonus(hero_rules: Dictionary) -> float:
	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	return 10.0 + float(leadership) * float(g.get("leadership_aura_bonus", 2.5))


func get_combat_strength(hero_rules: Dictionary) -> float:
	if not alive:
		return 0.0
	return estimate_combat_strength(
		get_computed_max_hp(hero_rules), get_computed_attack(hero_rules), get_computed_armor(hero_rules),
		get_cleave_targets(hero_rules), mounted, hp_ratio
	)


static func estimate_combat_strength(
	max_hp: float, attack: float, armor: float, cleave_targets: int, mounted: bool, hp_ratio: float
) -> float:
	var cleave_mult: float = 1.0 + float(cleave_targets) * 0.25
	var mnt_mult: float = 1.20 if mounted else 1.0
	var eff_hp_ratio: float = clampf(hp_ratio, 0.25, 1.0)
	return ((max_hp * 0.14 + attack * 1.15 + armor * 0.65) * cleave_mult * mnt_mult) * eff_hp_ratio


func to_battle_unit_def(registry: DataRegistry, hero_rules: Dictionary) -> Dictionary:
	## Builds a complete unit_def dictionary for BattleWorld without mutating units.json.
	var base_udef: Dictionary = registry.get_unit(sprite_unit_id).duplicate(true)
	if base_udef.is_empty():
		base_udef = registry.get_unit("aurelia_man_at_arms").duplicate(true)

	var g: Dictionary = hero_rules.get("stat_growth", {}) as Dictionary
	var shield_val: float = clampf(base_shield + float(vigor) * float(g.get("vigor_shield", 0.02)), 0.0, 0.56)
	var ap_val: float = clampf(base_ap + float(martial) * float(g.get("martial_ap", 0.015)), 0.05, 0.55)
	var spd_val: float = clampf(base_speed + float(martial) * float(g.get("martial_speed", 0.08)), 4.4, 8.8)
	var mass_val: float = base_mass + float(martial) * float(g.get("martial_mass", 0.10))
	var cleave_n: int = get_cleave_targets(hero_rules)
	var is_ranged_hero: bool = (role == "archer" or role == "crossbowman" or role == "horse_archer")

	base_udef["id"] = "hero::" + id
	base_udef["name_zh"] = "%s (Lv.%d)" % [name_zh, level]
	base_udef["name_en"] = name_zh
	base_udef["faction"] = faction_id
	base_udef["tier"] = clampi(1 + level / 3, 1, 5)
	base_udef["role"] = role
	base_udef["mounted"] = mounted
	base_udef["hp"] = get_computed_max_hp(hero_rules)
	base_udef["armor"] = get_computed_armor(hero_rules)
	base_udef["attack_damage"] = get_computed_attack(hero_rules)
	base_udef["attack_cooldown"] = clampf(1.22 - float(martial) * 0.022, 0.84, 1.28)
	base_udef["attack_range"] = float(base_udef.get("attack_range", 44.0)) if is_ranged_hero else (2.15 if mounted else 1.95)
	base_udef["move_speed"] = spd_val
	base_udef["shield_block_front"] = 0.0 if is_ranged_hero else shield_val
	base_udef["charge_bonus"] = get_computed_charge(hero_rules)
	base_udef["mass"] = mass_val
	base_udef["morale_base"] = clampf(base_morale + float(leadership) * 1.5, 78.0, 99.0)
	base_udef["armor_pierce"] = ap_val
	base_udef["default_squad_size"] = 1
	base_udef["is_hero"] = true
	base_udef["hero_id"] = id
	base_udef["hero_level"] = level
	base_udef["cleave_targets"] = cleave_n
	base_udef["cleave_mult"] = 0.62 if cleave_n >= 2 else 0.55
	base_udef["commander_aura_bonus"] = get_commander_aura_bonus(hero_rules)
	if not is_ranged_hero:
		base_udef["ammo"] = 0
		base_udef["thrown_ammo"] = 0
	else:
		base_udef["ammo"] = maxi(24, int(base_udef.get("ammo", 28)))
		base_udef["ranged_accuracy"] = clampf(0.68 + float(martial) * 0.025, 0.65, 0.94)
	return base_udef


func apply_knockout(hero_rules: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	## Total War: Three Kingdoms Romance Resilience resolution when HP hits 0 in battle.
	var base_days: float = float(hero_rules.get("base_wounded_days", 5.0))
	var extra_days: float = float(hero_rules.get("extra_wounded_days_on_repeat", 3.0))
	var deploy_w_hp: float = float(hero_rules.get("wounded_deploy_hp_ratio", 0.45))

	if resilient:
		resilient = false
		wounded_days = base_days
		hp_ratio = deploy_w_hp * 0.75
		return {
			"outcome": "wounded",
			"died": false,
			"wounded_days": wounded_days,
		}

	# Already wounded (no Resilience)!
	if is_player:
		# Protagonist never permanently dies or gets dragged captive
		wounded_days = maxf(wounded_days, base_days) + extra_days
		hp_ratio = 0.25
		return {
			"outcome": "gravely_wounded",
			"died": false,
			"wounded_days": wounded_days,
		}

	var death_p: float = float(hero_rules.get("companion_death_chance_when_wounded", 0.75))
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
	var was_wounded: bool = not resilient
	var step_days: float = maxf(0.5, recovery_mult)
	if wounded_days > 0.0:
		wounded_days = maxf(0.0, wounded_days - step_days)
	hp_ratio = minf(1.0, hp_ratio + 0.18 * step_days)
	if wounded_days <= 0.01:
		wounded_days = 0.0
		resilient = true
		hp_ratio = 1.0
		return was_wounded
	return false


func to_dict() -> Dictionary:
	return {
		"id": id,
		"name_zh": name_zh,
		"title_zh": title_zh,
		"bio_zh": bio_zh,
		"faction_id": faction_id,
		"role": role,
		"mounted": mounted,
		"sprite_unit_id": sprite_unit_id,
		"is_player": is_player,
		"is_enemy_boss": is_enemy_boss,
		"level": level,
		"xp": xp,
		"stat_points": stat_points,
		"vigor": vigor,
		"martial": martial,
		"leadership": leadership,
		"medicine": medicine,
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
	h.bio_zh = String(d.get("bio_zh", ""))
	h.faction_id = String(d.get("faction_id", "aurelia"))
	h.role = String(d.get("role", "heavy_cavalry"))
	h.mounted = bool(d.get("mounted", true))
	h.sprite_unit_id = String(d.get("sprite_unit_id", "aurelia_man_at_arms"))
	h.is_player = bool(d.get("is_player", false))
	h.is_enemy_boss = bool(d.get("is_enemy_boss", false))
	h.level = int(d.get("level", 1))
	h.xp = int(d.get("xp", 0))
	h.stat_points = int(d.get("stat_points", 0))
	h.vigor = int(d.get("vigor", 1))
	h.martial = int(d.get("martial", 1))
	h.leadership = int(d.get("leadership", 1))
	h.medicine = int(d.get("medicine", 1))
	h._load_base_stats(d)
	h.alive = bool(d.get("alive", true))
	h.resilient = bool(d.get("resilient", true))
	h.wounded_days = float(d.get("wounded_days", 0.0))
	h.hp_ratio = clampf(float(d.get("hp_ratio", 1.0)), 0.0, 1.0)
	h.hire_cost = int(d.get("hire_cost", 0))
	h.weekly_wage = int(d.get("weekly_wage", 0))
	h.battles_fought = int(d.get("battles_fought", 0))
	h.total_kills = int(d.get("total_kills", 0))
	return h
