class_name BattleSetup
extends RefCounted
## Clean entry contract for launching any Calardia tactical battle.
## Designed to accept data from a future Mount & Blade style World Map, custom skirmish, or Siege Assault.

const COLOR_CONTRAST_THRESHOLD: float = 0.32
const HERALDRY_PALETTE: Array[Dictionary] = [
	{"hex": "#2E6899", "name_zh": "皇家蓝"},
	{"hex": "#9E2A2B", "name_zh": "绯红"},
	{"hex": "#2D6E48", "name_zh": "翡翠绿"},
	{"hex": "#C8942E", "name_zh": "古金"},
	{"hex": "#6B3C73", "name_zh": "帝紫"},
	{"hex": "#C96A2B", "name_zh": "琥珀橙"},
	{"hex": "#2F7A78", "name_zh": "海青"},
	{"hex": "#4B5666", "name_zh": "玄铁"},
	{"hex": "#B8B09C", "name_zh": "象牙银"},
	{"hex": "#7B243B", "name_zh": "酒红"},
]
const HIGH_CONTRAST_FALLBACKS: Array[String] = [
	"#C84332",
	"#2C7A5B",
	"#2F6CA3",
	"#C48A2C",
	"#7A3F82",
]

var _syncing_seed: bool = false
var terrain_seed: int = 104729:
	set(v):
		terrain_seed = v
		if not _syncing_seed and scene_params != null:
			_syncing_seed = true
			scene_params.seed = v
			_syncing_seed = false
var scene_params: BattleSceneParams = BattleSceneParams.new():
	set(v):
		scene_params = v
		if not _syncing_seed and scene_params != null:
			_syncing_seed = true
			terrain_seed = scene_params.seed
			_syncing_seed = false
var team_factions: Dictionary = {
	0: "aurelia",
	1: "greystone",
}
## Optional per-team heraldry colors: team_id (int) -> {"primary": String, "secondary": String}
var team_colors: Dictionary = {}
## Optional party/army display names shown on BattleHUD top bar & result modal (falls back to faction name when empty)
var team_display_names: Dictionary = {}
## Array of Dictionaries with keys:
## team: int (0 = player, 1 = AI/enemy)
## unit_id: String
## count: int
## is_commander: bool
## start_pos: Vector2
## facing: Vector2
## formation_id: String (optional, defaults by unit role)
var squads: Array[Dictionary] = []
## Queued mid-battle reinforcement waves per team:
## reinforcement_waves[team] is an Array of waves; each wave is Array[Dictionary] of squad spec dicts
## matching `setup.squads` format.
var reinforcement_waves: Dictionary = {0: [], 1: []}
## Optional campaign skill/perk battle bonuses per team: team_id (int) -> Dictionary
var team_modifiers: Dictionary = {}
## Configured maximum simultaneous soldiers on the battlefield (200..1200).
var battle_size_limit: int = 600


func is_siege() -> bool:
	return scene_params != null and scene_params.is_siege()


func to_dict() -> Dictionary:
	var params_dict: Dictionary = {}
	if scene_params != null:
		params_dict = {
			"seed": scene_params.seed,
			"battle_mode": scene_params.battle_mode,
			"biome": scene_params.biome,
			"ruggedness": scene_params.ruggedness,
			"forest_density": scene_params.forest_density,
			"has_river": scene_params.has_river,
			"battle_template_id": scene_params.battle_template_id,
			"village_attacker_team": scene_params.village_attacker_team,
			"siege_tier": scene_params.siege_tier,
			"team0_ai_tier": scene_params.team0_ai_tier,
			"team1_ai_tier": scene_params.team1_ai_tier,
			"team0_ai_takeover_tier": scene_params.team0_ai_takeover_tier,
			"team0_ai_lock_reason_zh": scene_params.team0_ai_lock_reason_zh,
			"team0_ai_commander_hint_zh": scene_params.team0_ai_commander_hint_zh,
		}
	var squads_out: Array[Dictionary] = []
	for sp: Dictionary in squads:
		squads_out.append(_serialize_squad_spec(sp))
	var waves_out: Dictionary = {}
	for t_key: Variant in reinforcement_waves.keys():
		var t_arr_out: Array = []
		var raw_waves: Variant = reinforcement_waves[t_key]
		if raw_waves is Array:
			for w_var: Variant in raw_waves as Array:
				if w_var is Array:
					var w_out: Array[Dictionary] = []
					for sp_var: Variant in w_var as Array:
						if sp_var is Dictionary:
							w_out.append(_serialize_squad_spec(sp_var as Dictionary))
					t_arr_out.append(w_out)
		waves_out[str(t_key)] = t_arr_out
	return {
		"terrain_seed": terrain_seed,
		"scene_params": params_dict,
		"team_factions": team_factions.duplicate(true),
		"team_colors": team_colors.duplicate(true),
		"team_display_names": team_display_names.duplicate(true),
		"squads": squads_out,
		"reinforcement_waves": waves_out,
		"team_modifiers": team_modifiers.duplicate(true),
		"battle_size_limit": clampi(battle_size_limit, 200, 1200),
	}


static func from_dict(d: Dictionary) -> BattleSetup:
	var setup: BattleSetup = BattleSetup.new()
	setup.battle_size_limit = clampi(int(d.get("battle_size_limit", 600)), 200, 1200)
	var p_raw: Variant = d.get("scene_params", {})
	var params: BattleSceneParams = BattleSceneParams.create_field_default(int(d.get("terrain_seed", 104729)))
	if p_raw is Dictionary and not (p_raw as Dictionary).is_empty():
		var pd: Dictionary = p_raw as Dictionary
		params.seed = int(pd.get("seed", params.seed))
		params.battle_mode = String(pd.get("battle_mode", params.battle_mode))
		params.biome = String(pd.get("biome", params.biome))
		params.ruggedness = clampf(float(pd.get("ruggedness", params.ruggedness)), 0.0, 1.0)
		params.forest_density = clampf(float(pd.get("forest_density", params.forest_density)), 0.0, 1.0)
		params.has_river = bool(pd.get("has_river", params.has_river))
		params.battle_template_id = String(pd.get("battle_template_id", ""))
		params.village_attacker_team = int(pd.get("village_attacker_team", 0))
		params.siege_tier = clampi(int(pd.get("siege_tier", 2)), 1, 2)
		params.team0_ai_tier = clampi(int(pd.get("team0_ai_tier", 0)), 0, 5)
		params.team1_ai_tier = clampi(int(pd.get("team1_ai_tier", 3)), 1, 5)
		params.team0_ai_takeover_tier = clampi(int(pd.get("team0_ai_takeover_tier", 4)), 0, 5)
		params.team0_ai_lock_reason_zh = String(pd.get("team0_ai_lock_reason_zh", ""))
		params.team0_ai_commander_hint_zh = String(pd.get("team0_ai_commander_hint_zh", ""))
	setup.scene_params = params
	setup.terrain_seed = int(d.get("terrain_seed", params.seed))

	setup.team_factions = _restore_int_key_dict(d.get("team_factions", {0: "aurelia", 1: "greystone"}))
	setup.team_colors = _restore_int_key_dict(d.get("team_colors", {}))
	setup.team_display_names = _restore_int_key_dict(d.get("team_display_names", {}))
	setup.team_modifiers = _restore_int_key_dict(d.get("team_modifiers", {}))

	var raw_squads: Variant = d.get("squads", [])
	if raw_squads is Array:
		for sp_var: Variant in raw_squads as Array:
			if sp_var is Dictionary:
				setup.squads.append(_deserialize_squad_spec(sp_var as Dictionary))

	setup.reinforcement_waves = {0: [], 1: []}
	var raw_waves_dict: Variant = d.get("reinforcement_waves", {})
	if raw_waves_dict is Dictionary:
		for k_var: Variant in (raw_waves_dict as Dictionary).keys():
			var team_k: int = int(k_var)
			var w_list: Variant = (raw_waves_dict as Dictionary)[k_var]
			if w_list is Array:
				for w_var: Variant in w_list as Array:
					if w_var is Array:
						var wave_specs: Array[Dictionary] = []
						for sp_var: Variant in w_var as Array:
							if sp_var is Dictionary:
								wave_specs.append(_deserialize_squad_spec(sp_var as Dictionary))
						if not wave_specs.is_empty():
							setup.add_reinforcement_wave(team_k, wave_specs)
	return setup


static func _restore_int_key_dict(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	for k: Variant in (raw as Dictionary).keys():
		var val: Variant = (raw as Dictionary)[k]
		var copy_val: Variant = val.duplicate(true) if (val is Dictionary or val is Array) else val
		out[int(k)] = copy_val
	return out


static func _serialize_squad_spec(spec: Dictionary) -> Dictionary:
	var out: Dictionary = spec.duplicate(true)
	var sp: Variant = out.get("start_pos", Vector2.ZERO)
	if sp is Vector2:
		var v: Vector2 = sp as Vector2
		out["start_pos"] = [v.x, v.y]
	var fc: Variant = out.get("facing", Vector2(0.0, -1.0))
	if fc is Vector2:
		var fv: Vector2 = fc as Vector2
		out["facing"] = [fv.x, fv.y]
	return out


static func _deserialize_squad_spec(spec: Dictionary) -> Dictionary:
	var out: Dictionary = spec.duplicate(true)
	out["team"] = int(out.get("team", 0))
	out["count"] = int(out.get("count", 0))
	var sp: Variant = out.get("start_pos", Vector2.ZERO)
	if sp is Array and (sp as Array).size() >= 2:
		var arr: Array = sp as Array
		out["start_pos"] = Vector2(float(arr[0]), float(arr[1]))
	elif not (sp is Vector2):
		out["start_pos"] = Vector2.ZERO
	var fc: Variant = out.get("facing", Vector2(0.0, -1.0 if int(out["team"]) == 0 else 1.0))
	if fc is Array and (fc as Array).size() >= 2:
		var farr: Array = fc as Array
		out["facing"] = Vector2(float(farr[0]), float(farr[1]))
	elif not (fc is Vector2):
		out["facing"] = Vector2(0.0, -1.0 if int(out["team"]) == 0 else 1.0)
	return out


static func split_squad_spec(spec: Dictionary, take_count: int) -> Dictionary:
	var total: int = maxi(0, int(spec.get("count", 0)))
	var take: int = clampi(take_count, 0, total)
	var head: Dictionary = spec.duplicate(true)
	var tail: Dictionary = spec.duplicate(true)
	tail["is_commander"] = false
	var raw_comp: Variant = spec.get("composition", [])
	if raw_comp is Array and (raw_comp as Array).size() >= 2:
		var comp: Array = raw_comp as Array
		var comp_total: int = 0
		for mc_v: Variant in comp:
			if mc_v is Dictionary:
				comp_total += maxi(0, int((mc_v as Dictionary).get("count", 0)))
		var eff_take: int = clampi(take, 0, comp_total)
		var scale: float = float(eff_take) / float(maxi(1, comp_total))
		var running: int = 0
		var assigned_head: int = 0
		var head_comp: Array[Dictionary] = []
		var tail_comp: Array[Dictionary] = []
		for mc_v: Variant in comp:
			if not (mc_v is Dictionary):
				continue
			var mc: Dictionary = mc_v as Dictionary
			var m_uid: String = String(mc.get("unit_id", ""))
			var m_cnt: int = maxi(0, int(mc.get("count", 0)))
			if m_uid.is_empty() or m_cnt <= 0:
				continue
			running += m_cnt
			var quota: int = clampi(roundi(float(running) * scale), assigned_head, eff_take)
			var take_m: int = clampi(quota - assigned_head, 0, m_cnt)
			var left_after: int = comp_total - running
			if assigned_head + take_m + left_after < eff_take:
				take_m = mini(m_cnt, eff_take - assigned_head - left_after)
			assigned_head += take_m
			var over_m: int = m_cnt - take_m
			if take_m > 0:
				head_comp.append({"unit_id": m_uid, "count": take_m})
			if over_m > 0:
				tail_comp.append({"unit_id": m_uid, "count": over_m})
		_apply_composition_to_spec(head, head_comp)
		_apply_composition_to_spec(tail, tail_comp)
	else:
		head["count"] = take
		tail["count"] = maxi(0, total - take)
	return {"head": head, "tail": tail}


static func _apply_composition_to_spec(spec: Dictionary, comp: Array[Dictionary]) -> void:
	var total: int = 0
	var dom_uid: String = String(spec.get("unit_id", ""))
	var dom_cnt: int = -1
	for mc: Dictionary in comp:
		var m_cnt: int = int(mc.get("count", 0))
		total += m_cnt
		if m_cnt > dom_cnt:
			dom_cnt = m_cnt
			dom_uid = String(mc.get("unit_id", dom_uid))
	spec["count"] = total
	spec["unit_id"] = dom_uid
	if comp.size() >= 2:
		spec["composition"] = comp
	else:
		spec.erase("composition")


static func chunk_reinforcement_specs(specs: Array[Dictionary], max_per_wave: int = 140) -> Array:
	var wave_cap: int = maxi(20, max_per_wave)
	var waves: Array = []
	var cur_wave: Array[Dictionary] = []
	var cur_count: int = 0
	for raw_sp: Dictionary in specs:
		var pending: Dictionary = raw_sp.duplicate(true)
		pending["is_commander"] = false
		while int(pending.get("count", 0)) > 0:
			var p_cnt: int = int(pending.get("count", 0))
			var room: int = wave_cap - cur_count
			if p_cnt <= room:
				cur_wave.append(pending)
				cur_count += p_cnt
				break
			elif cur_count > 0 and p_cnt <= wave_cap:
				waves.append(cur_wave)
				cur_wave = []
				cur_count = 0
				cur_wave.append(pending)
				cur_count = p_cnt
				break
			else:
				if room <= 0:
					waves.append(cur_wave)
					cur_wave = []
					cur_count = 0
					room = wave_cap
				var split_res: Dictionary = split_squad_spec(pending, room)
				var head_sp: Dictionary = split_res["head"] as Dictionary
				if int(head_sp.get("count", 0)) > 0:
					cur_wave.append(head_sp)
					cur_count += int(head_sp.get("count", 0))
				waves.append(cur_wave)
				cur_wave = []
				cur_count = 0
				pending = split_res["tail"] as Dictionary
	if not cur_wave.is_empty():
		waves.append(cur_wave)
	return waves


static func apply_battle_size_waves(
	setup: BattleSetup,
	size_limit: int,
	tac_shift: float = 0.0,
	max_per_wave: int = 140
) -> void:
	if setup == null:
		return
	var limit: int = clampi(size_limit, 200, 1200)
	setup.battle_size_limit = limit
	if setup.squads.is_empty():
		return

	var t0_total: int = 0
	var t1_total: int = 0
	for spec: Dictionary in setup.squads:
		var team: int = int(spec.get("team", 0))
		var is_h: bool = bool(spec.get("is_hero", false)) or not String(spec.get("hero_id", "")).is_empty()
		var cnt: int = maxi(1, int(spec.get("count", 1))) if is_h else maxi(0, int(spec.get("count", 0)))
		if team == 0:
			t0_total += cnt
		elif team == 1:
			t1_total += cnt
	if t0_total + t1_total <= limit:
		return

	var t0_cap: int = 0
	var t1_cap: int = 0
	if t0_total > 0 and t1_total > 0:
		var t0_ratio: float = clampf(float(t0_total) / float(t0_total + t1_total) + tac_shift, 0.25, 0.75)
		t0_cap = clampi(roundi(float(limit) * t0_ratio), 1, t0_total)
		t1_cap = clampi(limit - t0_cap, 1, t1_total)
		if t0_cap + t1_cap < limit:
			t0_cap = mini(t0_total, limit - t1_cap)
	else:
		t0_cap = mini(t0_total, limit)
		t1_cap = mini(t1_total, limit)

	var team_caps: Dictionary = {0: t0_cap, 1: t1_cap}
	var new_squads: Array[Dictionary] = []
	for team: int in [0, 1]:
		var team_specs: Array[Dictionary] = []
		for spec: Dictionary in setup.squads:
			if int(spec.get("team", 0)) == team:
				team_specs.append(spec)
		if team_specs.is_empty():
			continue
		var cap: int = int(team_caps[team])
		var team_sum: int = t0_total if team == 0 else t1_total
		if team_sum <= cap:
			for sp: Dictionary in team_specs:
				new_squads.append(sp)
			continue

		var kept_by_idx: Dictionary = {}
		var overflow_specs: Array[Dictionary] = []
		var remaining: int = cap

		for i: int in range(team_specs.size()):
			var sp: Dictionary = team_specs[i]
			var is_h: bool = bool(sp.get("is_hero", false)) or not String(sp.get("hero_id", "")).is_empty()
			if is_h:
				var cnt: int = maxi(1, int(sp.get("count", 1)))
				kept_by_idx[i] = sp.duplicate(true)
				remaining = maxi(0, remaining - cnt)

		for i: int in range(team_specs.size()):
			if kept_by_idx.has(i):
				continue
			var sp: Dictionary = team_specs[i]
			if not bool(sp.get("is_commander", false)):
				continue
			var cnt: int = maxi(0, int(sp.get("count", 0)))
			if cnt <= 0:
				continue
			var take: int = mini(cnt, maxi(1, remaining))
			if take >= cnt:
				kept_by_idx[i] = sp.duplicate(true)
				remaining = maxi(0, remaining - cnt)
			else:
				var split_res: Dictionary = split_squad_spec(sp, take)
				kept_by_idx[i] = split_res["head"] as Dictionary
				overflow_specs.append(split_res["tail"] as Dictionary)
				remaining = maxi(0, remaining - take)

		for i: int in range(team_specs.size()):
			if kept_by_idx.has(i):
				continue
			var sp: Dictionary = team_specs[i]
			var cnt: int = maxi(0, int(sp.get("count", 0)))
			if cnt <= 0:
				continue
			if remaining <= 0:
				var ov_full: Dictionary = sp.duplicate(true)
				ov_full["is_commander"] = false
				overflow_specs.append(ov_full)
			elif cnt <= remaining:
				kept_by_idx[i] = sp.duplicate(true)
				remaining -= cnt
			else:
				var split_res: Dictionary = split_squad_spec(sp, remaining)
				kept_by_idx[i] = split_res["head"] as Dictionary
				overflow_specs.append(split_res["tail"] as Dictionary)
				remaining = 0

		for i: int in range(team_specs.size()):
			if kept_by_idx.has(i):
				new_squads.append(kept_by_idx[i] as Dictionary)

		if not overflow_specs.is_empty():
			for wave_var: Variant in chunk_reinforcement_specs(overflow_specs, max_per_wave):
				setup.add_reinforcement_wave(team, wave_var as Array[Dictionary])

	setup.squads = new_squads


func add_reinforcement_wave(team: int, wave_specs: Array[Dictionary]) -> void:
	if wave_specs.is_empty():
		return
	if not reinforcement_waves.has(team):
		reinforcement_waves[team] = []
	var cleaned_wave: Array[Dictionary] = []
	for raw_spec: Dictionary in wave_specs:
		if raw_spec.is_empty():
			continue
		var spec: Dictionary = raw_spec.duplicate(true)
		spec["team"] = int(spec.get("team", team))
		var raw_facing: Variant = spec.get("facing", Vector2(0.0, -1.0 if team == 0 else 1.0))
		var f_vec: Vector2 = raw_facing as Vector2 if raw_facing is Vector2 else Vector2(0.0, -1.0 if team == 0 else 1.0)
		spec["facing"] = f_vec.normalized() if f_vec.length_squared() > 0.0001 else Vector2(0.0, -1.0 if team == 0 else 1.0)
		cleaned_wave.append(spec)
	if not cleaned_wave.is_empty():
		(reinforcement_waves[team] as Array).append(cleaned_wave)


func add_squad(
	team: int,
	unit_id: String,
	count: int,
	start_pos: Vector2,
	facing: Vector2,
	is_commander: bool = false,
	formation_id: String = "",
	unit_def_override: Dictionary = {},
	hero_id: String = "",
	start_hp_ratio: float = 1.0,
	is_allied_ai: bool = false,
	owner_party_id: String = "",
	composition: Array[Dictionary] = []
) -> void:
	var rec: Dictionary = {
		"team": team,
		"unit_id": unit_id,
		"count": count,
		"is_commander": is_commander,
		"start_pos": start_pos,
		"facing": facing.normalized() if facing.length_squared() > 0.0001 else Vector2(0.0, -1.0),
		"formation_id": formation_id,
		"is_allied_ai": is_allied_ai,
		"owner_party_id": owner_party_id,
	}
	if not unit_def_override.is_empty():
		rec["unit_def_override"] = unit_def_override.duplicate(true)
	if not hero_id.is_empty():
		rec["hero_id"] = hero_id
		rec["is_hero"] = true
		rec["start_hp_ratio"] = clampf(start_hp_ratio, 0.10, 1.0)
	if composition.size() >= 2:
		var clean_comp: Array[Dictionary] = []
		for mc in composition:
			if mc is Dictionary:
				var m_uid: String = String((mc as Dictionary).get("unit_id", ""))
				var m_cnt: int = int((mc as Dictionary).get("count", 0))
				if not m_uid.is_empty() and m_cnt > 0:
					clean_comp.append({"unit_id": m_uid, "count": m_cnt})
		if clean_comp.size() >= 2:
			rec["composition"] = clean_comp
	squads.append(rec)


static func create_from_params(p_params: BattleSceneParams) -> BattleSetup:
	var params: BattleSceneParams = p_params.duplicate_params() if p_params != null else BattleSceneParams.create_field_default()
	if params.battle_mode == "siege":
		return _create_siege_assault(params)
	return _create_seeded_field_skirmish(params)


static func _create_siege_assault(params: BattleSceneParams) -> BattleSetup:
	## Clean 4-Ladder Siege Assault (116 Aurelia infantry/crossbows vs 104 Greystone castle defenders).
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = params.seed
	setup.scene_params = params.duplicate_params()
	setup.team_factions = {
		0: "aurelia",
		1: "greystone",
	}

	var layout: SiegeLayout = SiegeLayout.for_params(params)
	var attacker: Array[Vector2] = layout.get_deployment_slots(0, "demo")
	var defender: Array[Vector2] = layout.get_deployment_slots(1, "demo")

	# Team 0: Aurelia Attackers (116 total — all infantry & crossbows, no stranded cavalry)
	# 1x Commander Shield Sergeants (20, center-west)
	setup.add_squad(0, "aurelia_sergeant", 20, attacker[0], Vector2(0.0, -1.0), true, "shield_wall")
	# 2x Shield Sergeants (24 each, West & East wings aligned with West/East Ladders)
	setup.add_squad(0, "aurelia_sergeant", 24, attacker[1], Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(0, "aurelia_sergeant", 24, attacker[2], Vector2(0.0, -1.0), false, "shield_wall")
	# 1x Vanguard Levy Infantry (24, fast ladder raisers)
	setup.add_squad(0, "aurelia_levy", 24, attacker[3], Vector2(0.0, -1.0), false, "line")
	# 1x Crossbowmen (24, behind wooden arrow barricades suppressing wall archers)
	setup.add_squad(0, "aurelia_crossbowman", 24, attacker[4], Vector2(0.0, -1.0), false, "loose")

	# Team 1: Greystone Castle Defenders (104 total)
	# 2x Sharpshooters (16 each) on West & East battlements behind crenellations
	setup.add_squad(1, "greystone_sharpshooter", 16, defender[0], Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_sharpshooter", 16, defender[1], Vector2(0.0, 1.0), false, "line")
	# 2x Shield Sergeants (20 each) holding West & East ladder landing zones on battlements
	setup.add_squad(1, "greystone_sergeant", 20, defender[2], Vector2(0.0, 1.0), true, "shield_wall")
	setup.add_squad(1, "greystone_sergeant", 20, defender[3], Vector2(0.0, 1.0), false, "shield_wall")
	# 2x Pikemen (16 each) holding the inner stairs & Courtyard Keep Flag
	setup.add_squad(1, "greystone_pikeman", 16, defender[4], Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_pikeman", 16, defender[5], Vector2(0.0, 1.0), false, "line")

	return setup


static func _create_seeded_field_skirmish(params: BattleSceneParams) -> BattleSetup:
	## Classic 112v112 Aurelia vs Greystone field skirmish cleanly adapted to any seeded terrain/river.
	var setup: BattleSetup = create_mvp_skirmish(params.seed)
	setup.scene_params = params.duplicate_params()

	var probe_terrain: TerrainHeightField = TerrainHeightField.new(params.seed, params)
	for i in range(setup.squads.size()):
		var spec: Dictionary = setup.squads[i]
		var pos: Vector2 = spec["start_pos"] as Vector2
		var team: int = int(spec["team"])
		spec["start_pos"] = find_valid_field_spawn(probe_terrain, pos, team)
		setup.squads[i] = spec

	return setup


static func find_valid_field_spawn(
	terrain: TerrainHeightField,
	desired: Vector2,
	team: int = 0,
	z_min_override: float = -INF,
	z_max_override: float = INF
) -> Vector2:
	var clamped: Vector2 = terrain.clamp_position(desired, 7.0)
	if not terrain.is_in_water(clamped.x, clamped.y) and terrain.get_slope(clamped.x, clamped.y) <= 0.52:
		return clamped

	var best_pos: Vector2 = clamped
	var best_score: float = INF
	var z_min: float = z_min_override
	var z_max: float = z_max_override
	if is_inf(z_min) or is_inf(z_max):
		if terrain.village_layout != null:
			var is_south_side: bool = (team == terrain.village_layout.attacker_team)
			z_min = 10.0 if is_south_side else -58.0
			z_max = 58.0 if is_south_side else -10.0
		elif desired.y >= 0.0:
			z_min = 10.0
			z_max = 58.0
		else:
			z_min = -58.0
			z_max = -10.0
	for r_step in range(1, 7):
		var rad: float = float(r_step) * 3.0
		for a_idx in range(12):
			var ang: float = TAU * float(a_idx) / 12.0
			var cand: Vector2 = terrain.clamp_position(clamped + Vector2(cos(ang), sin(ang)) * rad, 7.0)
			if cand.y < z_min or cand.y > z_max:
				continue
			if terrain.is_in_water(cand.x, cand.y):
				continue
			var slope: float = terrain.get_slope(cand.x, cand.y)
			var score: float = cand.distance_to(clamped) + maxf(0.0, slope - 0.35) * 28.0
			if score < best_score:
				best_score = score
				best_pos = cand
		if best_score < rad + 1.5:
			break
	return best_pos


static func create_mvp_skirmish(seed_value: int = 104729) -> BattleSetup:
	## Classic Calardia Vertical Slice Battle (~112 vs ~112):
	## Team 0 (Player - Kingdom of Aurelia): Commander Knight Bodyguard, 2 Shield Sergeants,
	## 1 Levy Infantry, 1 Crossbowmen, 1 Heavy Knights Wing.
	## Team 1 (AI - Greystone Republic): 2 Shield Sergeants, 2 Pikemen, 2 Heavy Sharpshooters on ridge.
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_value
	setup.scene_params = BattleSceneParams.create_field_default(seed_value)
	setup.team_factions = {
		0: "aurelia",
		1: "greystone",
	}

	# Team 0: Aurelia (South side, facing North: Vector2(0, -1))
	setup.add_squad(0, "aurelia_knight", 10, Vector2(0.0, 42.0), Vector2(0.0, -1.0), true, "wedge")
	setup.add_squad(0, "aurelia_sergeant", 24, Vector2(-12.0, 26.0), Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(0, "aurelia_sergeant", 24, Vector2(12.0, 26.0), Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(0, "aurelia_levy", 24, Vector2(-31.0, 29.0), Vector2(0.0, -1.0), false, "line")
	setup.add_squad(0, "aurelia_crossbowman", 18, Vector2(22.0, 35.0), Vector2(0.0, -1.0), false, "loose")
	setup.add_squad(0, "aurelia_knight", 12, Vector2(36.0, 31.0), Vector2(0.0, -1.0), false, "wedge")

	# Team 1: Greystone (North ridge, facing South: Vector2(0, 1))
	setup.add_squad(1, "greystone_sergeant", 22, Vector2(-12.0, -23.0), Vector2(0.0, 1.0), true, "shield_wall")
	setup.add_squad(1, "greystone_sergeant", 22, Vector2(12.0, -23.0), Vector2(0.0, 1.0), false, "shield_wall")
	setup.add_squad(1, "greystone_pikeman", 18, Vector2(-31.0, -25.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_pikeman", 18, Vector2(31.0, -25.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(-15.0, -34.0), Vector2(0.0, 1.0), false, "loose")
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(15.0, -34.0), Vector2(0.0, 1.0), false, "loose")

	return setup


static func create_default_faction_roster(
	registry: DataRegistry,
	faction_id: String,
	is_siege: bool = false
) -> Array[Dictionary]:
	## Builds a distinct, authentic 5-6 squad army preset for each of the 6 kingdoms from units.json.
	var roster: Array[Dictionary] = []
	var preset_specs: Array = _get_curated_faction_preset(faction_id, is_siege)
	if not preset_specs.is_empty():
		var valid_all: bool = true
		for spec_var in preset_specs:
			var spec: Array = spec_var as Array
			var udef: Dictionary = registry.get_unit(String(spec[0]))
			if udef.is_empty():
				valid_all = false
				break
			roster.append(_make_roster_entry(udef, int(spec[1]), bool(spec[2])))
		if valid_all and not roster.is_empty():
			return roster
		roster.clear()

	# Generic fallback for any custom/modded faction
	var fac_units: Array[Dictionary] = registry.get_units_by_faction(faction_id)
	if fac_units.is_empty():
		return roster

	var best_shield: Dictionary = _pick_best_unit(fac_units, ["shield_infantry"], false)
	var best_pike: Dictionary = _pick_best_unit(fac_units, ["pikeman"], false)
	var best_ranged_foot: Dictionary = _pick_best_unit(fac_units, ["crossbowman", "archer"], false)
	var best_ranged_any: Dictionary = _pick_best_unit(fac_units, ["crossbowman", "archer", "horse_archer"], true)
	var best_cav: Dictionary = _pick_best_unit(fac_units, ["heavy_cavalry"], true)
	var best_horse_arch: Dictionary = _pick_best_unit(fac_units, ["horse_archer"], true)
	var best_levy: Dictionary = _pick_best_unit(fac_units, ["levy"], false)
	var fallback_foot: Dictionary = best_shield if not best_shield.is_empty() else (best_pike if not best_pike.is_empty() else (best_levy if not best_levy.is_empty() else fac_units[fac_units.size() - 1]))

	if is_siege:
		var cmd_u: Dictionary = fallback_foot
		var line_u: Dictionary = best_shield if not best_shield.is_empty() else fallback_foot
		var spec_u: Dictionary = best_pike if not best_pike.is_empty() else (best_levy if not best_levy.is_empty() else line_u)
		var rng_u: Dictionary = best_ranged_foot if not best_ranged_foot.is_empty() else (best_ranged_any if not best_ranged_any.is_empty() else line_u)
		roster.append(_make_roster_entry(cmd_u, 20, true))
		roster.append(_make_roster_entry(line_u, 22, false))
		roster.append(_make_roster_entry(spec_u, 20, false))
		roster.append(_make_roster_entry(rng_u, 18, false))
		roster.append(_make_roster_entry(rng_u if not best_ranged_foot.is_empty() else line_u, 18, false))
		return roster

	var cmd_field: Dictionary = best_cav if not best_cav.is_empty() else fallback_foot
	var front_a: Dictionary = best_shield if not best_shield.is_empty() else (best_cav if not best_cav.is_empty() else fallback_foot)
	var front_b: Dictionary = best_pike if not best_pike.is_empty() else front_a
	var ranged_u: Dictionary = best_ranged_any if not best_ranged_any.is_empty() else front_a
	var flank_u: Dictionary = best_cav if not best_cav.is_empty() else (best_horse_arch if not best_horse_arch.is_empty() else front_b)
	var support_u: Dictionary = best_levy if not best_levy.is_empty() else ranged_u

	roster.append(_make_roster_entry(cmd_field, -1, true))
	roster.append(_make_roster_entry(front_a, -1, false))
	roster.append(_make_roster_entry(front_b, -1, false))
	roster.append(_make_roster_entry(support_u, -1, false))
	roster.append(_make_roster_entry(ranged_u, -1, false))
	roster.append(_make_roster_entry(flank_u, -1, false))
	return roster


static func _get_curated_faction_preset(faction_id: String, is_siege: bool) -> Array:
	## Distinct Warband-authentic army rosters for each of the 6 Calardia kingdoms.
	## Each entry: [unit_id, count, is_commander]
	if is_siege:
		match faction_id:
			"aurelia":
				return [
					["aurelia_sergeant", 20, true],
					["aurelia_sergeant", 22, false],
					["aurelia_infantry", 22, false],
					["aurelia_levy", 24, false],
					["aurelia_crossbowman", 20, false],
				]
			"greystone":
				return [
					["greystone_sergeant", 20, true],
					["greystone_sergeant", 20, false],
					["greystone_pikeman", 20, false],
					["greystone_sharpshooter", 18, false],
					["greystone_sharpshooter", 18, false],
				]
			"valgard":
				return [
					["valgard_huscarl", 20, true],
					["valgard_huscarl", 20, false],
					["valgard_veteran", 22, false],
					["valgard_warrior", 24, false],
					["valgard_veteran_archer", 18, false],
				]
			"frostmarch":
				return [
					["frostmarch_guard", 20, true],
					["frostmarch_guard", 20, false],
					["frostmarch_infantry", 20, false],
					["frostmarch_marksman", 18, false],
					["frostmarch_longbowman", 18, false],
				]
			"ashland":
				return [
					["ashland_tribesman", 24, true],
					["ashland_tribesman", 24, false],
					["ashland_tribesman", 24, false],
					["ashland_veteran_horse_archer", 16, false],
					["ashland_horse_archer", 16, false],
				]
			"solari":
				return [
					["solari_guard", 20, true],
					["solari_guard", 20, false],
					["solari_infantry", 22, false],
					["solari_skirmisher", 18, false],
					["solari_master_archer", 18, false],
				]
		return []

	match faction_id:
		"aurelia":
			return [
				["aurelia_knight", 10, true],
				["aurelia_sergeant", 22, false],
				["aurelia_sergeant", 22, false],
				["aurelia_footman", 22, false],
				["aurelia_crossbowman", 18, false],
				["aurelia_knight", 12, false],
			]
		"greystone":
			return [
				["greystone_sergeant", 20, true],
				["greystone_sergeant", 20, false],
				["greystone_pikeman", 20, false],
				["greystone_halberdier", 20, false],
				["greystone_sharpshooter", 16, false],
				["greystone_veteran_crossbowman", 16, false],
			]
		"valgard":
			return [
				["valgard_huscarl", 16, true],
				["valgard_huscarl", 18, false],
				["valgard_veteran", 20, false],
				["valgard_warrior", 22, false],
				["valgard_archer", 16, false],
				["valgard_veteran_archer", 16, false],
			]
		"frostmarch":
			return [
				["frostmarch_knight", 10, true],
				["frostmarch_guard", 20, false],
				["frostmarch_guard", 20, false],
				["frostmarch_infantry", 20, false],
				["frostmarch_marksman", 18, false],
				["frostmarch_longbowman", 18, false],
			]
		"ashland":
			return [
				["ashland_lancer", 14, true],
				["ashland_lancer", 14, false],
				["ashland_steppe_lancer", 16, false],
				["ashland_veteran_horse_archer", 15, false],
				["ashland_veteran_horse_archer", 15, false],
				["ashland_horse_archer", 16, false],
			]
		"solari":
			return [
				["solari_mamluke", 10, true],
				["solari_mamluke", 12, false],
				["solari_guard", 20, false],
				["solari_infantry", 20, false],
				["solari_skirmisher", 16, false],
				["solari_master_archer", 16, false],
			]
	return []


static func create_custom_battle(
	registry: DataRegistry,
	p_params: BattleSceneParams,
	team0_faction: String,
	team0_roster: Array[Dictionary],
	team1_faction: String,
	team1_roster: Array[Dictionary],
	size_limit: int = 600
) -> BattleSetup:
	## Builds a ready-to-run BattleSetup from player-selected factions & squad rosters for Field or Siege mode.
	var params: BattleSceneParams = p_params.duplicate_params() if p_params != null else BattleSceneParams.create_field_default()
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = params.seed
	setup.scene_params = params
	setup.team_factions = {
		0: team0_faction,
		1: team1_faction,
	}

	var r0: Array[Dictionary] = team0_roster if not team0_roster.is_empty() else create_default_faction_roster(registry, team0_faction, params.is_siege())
	var r1: Array[Dictionary] = team1_roster if not team1_roster.is_empty() else create_default_faction_roster(registry, team1_faction, params.is_siege())

	if params.is_siege():
		var layout: SiegeLayout = SiegeLayout.for_params(params)
		_deploy_custom_siege_team(setup, registry, layout, 0, r0)
		_deploy_custom_siege_team(setup, registry, layout, 1, r1)
	else:
		var probe_terrain: TerrainHeightField = TerrainHeightField.new(params.seed, params)
		_deploy_custom_field_team(setup, registry, probe_terrain, 0, r0)
		_deploy_custom_field_team(setup, registry, probe_terrain, 1, r1)

	apply_battle_size_waves(setup, size_limit, 0.0, 140)
	return setup


static func _deploy_custom_field_team(
	setup: BattleSetup,
	registry: DataRegistry,
	terrain: TerrainHeightField,
	team: int,
	roster: Array[Dictionary]
) -> void:
	var facing: Vector2 = Vector2(0.0, -1.0 if team == 0 else 1.0)
	var sign_z: float = 1.0 if team == 0 else -1.0
	var melee: Array[Dictionary] = []
	var ranged: Array[Dictionary] = []
	var cav: Array[Dictionary] = []
	var horse_archers: Array[Dictionary] = []
	var has_cmd: bool = false

	for entry in roster:
		var uid: String = String(entry.get("unit_id", ""))
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		var raw_comp_cf: Array[Dictionary] = []
		if entry.has("composition") and entry["composition"] is Array:
			for mc in entry["composition"] as Array:
				if mc is Dictionary:
					var m_uid: String = String((mc as Dictionary).get("unit_id", ""))
					var m_cnt: int = int((mc as Dictionary).get("count", 0))
					if not m_uid.is_empty() and m_cnt > 0 and not registry.get_unit(m_uid).is_empty():
						raw_comp_cf.append({"unit_id": m_uid, "count": m_cnt})
		var item: Dictionary = {
			"unit_id": uid,
			"count": clampi(int(entry.get("count", int(udef.get("default_squad_size", 18)))), 4, 80 if raw_comp_cf.size() >= 2 else 40),
			"is_commander": bool(entry.get("is_commander", false)),
			"udef": udef,
			"composition": raw_comp_cf,
		}
		if bool(item["is_commander"]):
			has_cmd = true
		var is_mnt: bool = bool(udef.get("mounted", false))
		var is_rng: bool = int(udef.get("ammo", 0)) > 0
		if is_mnt and is_rng:
			horse_archers.append(item)
		elif is_mnt:
			cav.append(item)
		elif is_rng:
			ranged.append(item)
		else:
			melee.append(item)

	if not has_cmd:
		if not melee.is_empty():
			melee[0]["is_commander"] = true
		elif not cav.is_empty():
			cav[0]["is_commander"] = true
		elif not horse_archers.is_empty():
			horse_archers[0]["is_commander"] = true
		elif not ranged.is_empty():
			ranged[0]["is_commander"] = true

	if melee.is_empty() and ranged.is_empty():
		# All-mounted nomad horde (e.g., Ashland Khanate): vanguard horse archers ahead, lancers behind across center
		_place_line_group(setup, terrain, team, horse_archers, 24.0 * sign_z, 22.0, facing)
		_place_line_group(setup, terrain, team, cav, 36.0 * sign_z, 22.0, facing)
	else:
		# Place frontline melee across center, foot ranged behind, cavalry on wings, horse archers on forward flanks
		_place_line_group(setup, terrain, team, melee, 26.0 * sign_z, 17.5, facing)
		_place_line_group(setup, terrain, team, ranged, 35.0 * sign_z, 20.0, facing)
		for i in range(cav.size()):
			var c_item: Dictionary = cav[i]
			var side: float = 1.0 if (i % 2 == 0) else -1.0
			var wing_x: float = side * (32.0 + float(i / 2) * 10.0)
			var wing_z: float = (33.0 + (7.0 if bool(c_item["is_commander"]) else 0.0)) * sign_z
			var pos: Vector2 = find_valid_field_spawn(terrain, Vector2(wing_x, wing_z), team)
			setup.add_squad(team, String(c_item["unit_id"]), int(c_item["count"]), pos, facing, bool(c_item["is_commander"]), "", {}, "", 1.0, false, "", c_item.get("composition", []) as Array[Dictionary])
		for j in range(horse_archers.size()):
			var ha_item: Dictionary = horse_archers[j]
			var side_ha: float = -1.0 if (j % 2 == 0) else 1.0
			var wing_x_ha: float = side_ha * (34.0 + float(j / 2) * 11.0)
			var wing_z_ha: float = 23.0 * sign_z
			var pos_ha: Vector2 = find_valid_field_spawn(terrain, Vector2(wing_x_ha, wing_z_ha), team)
			setup.add_squad(team, String(ha_item["unit_id"]), int(ha_item["count"]), pos_ha, facing, bool(ha_item["is_commander"]), "", {}, "", 1.0, false, "", ha_item.get("composition", []) as Array[Dictionary])


static func _place_line_group(
	setup: BattleSetup,
	terrain: TerrainHeightField,
	team: int,
	group: Array[Dictionary],
	base_z: float,
	spacing_x: float,
	facing: Vector2
) -> void:
	var n: int = group.size()
	for i in range(n):
		var item: Dictionary = group[i]
		var x: float = (float(i) - float(n - 1) * 0.5) * spacing_x
		var pos: Vector2 = find_valid_field_spawn(terrain, Vector2(x, base_z), team)
		setup.add_squad(team, String(item["unit_id"]), int(item["count"]), pos, facing, bool(item["is_commander"]), "", {}, "", 1.0, false, "", item.get("composition", []) as Array[Dictionary])


static func _deploy_custom_siege_team(
	setup: BattleSetup,
	registry: DataRegistry,
	layout: SiegeLayout,
	team: int,
	roster: Array[Dictionary]
) -> void:
	var facing: Vector2 = Vector2(0.0, -1.0 if team == 0 else 1.0)
	var melee: Array[Dictionary] = []
	var ranged: Array[Dictionary] = []
	var mounted_units: Array[Dictionary] = []
	var has_cmd: bool = false

	for entry in roster:
		var uid: String = String(entry.get("unit_id", ""))
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		var raw_comp_cf: Array[Dictionary] = []
		if entry.has("composition") and entry["composition"] is Array:
			for mc in entry["composition"] as Array:
				if mc is Dictionary:
					var m_uid: String = String((mc as Dictionary).get("unit_id", ""))
					var m_cnt: int = int((mc as Dictionary).get("count", 0))
					if not m_uid.is_empty() and m_cnt > 0 and not registry.get_unit(m_uid).is_empty():
						raw_comp_cf.append({"unit_id": m_uid, "count": m_cnt})
		var item: Dictionary = {
			"unit_id": uid,
			"count": clampi(int(entry.get("count", int(udef.get("default_squad_size", 18)))), 4, 80 if raw_comp_cf.size() >= 2 else 40),
			"is_commander": bool(entry.get("is_commander", false)),
			"udef": udef,
			"composition": raw_comp_cf,
		}
		if bool(item["is_commander"]):
			has_cmd = true
		if bool(udef.get("mounted", false)):
			mounted_units.append(item)
		elif int(udef.get("ammo", 0)) > 0:
			ranged.append(item)
		else:
			melee.append(item)

	if not has_cmd:
		if not melee.is_empty():
			melee[0]["is_commander"] = true
		elif not mounted_units.is_empty():
			mounted_units[0]["is_commander"] = true
		elif not ranged.is_empty():
			ranged[0]["is_commander"] = true

	if team == 0:
		var att_melee_slots: Array[Vector2] = layout.get_deployment_slots(0, "melee")
		var att_ranged_slots: Array[Vector2] = layout.get_deployment_slots(0, "ranged")
		var att_mounted_slots: Array[Vector2] = layout.get_deployment_slots(0, "mounted")
		for i in range(melee.size()):
			var it: Dictionary = melee[i]
			setup.add_squad(0, String(it["unit_id"]), int(it["count"]), _siege_slot_pos(layout, att_melee_slots, i, true), facing, bool(it["is_commander"]), "", {}, "", 1.0, false, "", it.get("composition", []) as Array[Dictionary])
		for j in range(ranged.size()):
			var it_r: Dictionary = ranged[j]
			setup.add_squad(0, String(it_r["unit_id"]), int(it_r["count"]), _siege_slot_pos(layout, att_ranged_slots, j, true), facing, bool(it_r["is_commander"]), "loose", {}, "", 1.0, false, "", it_r.get("composition", []) as Array[Dictionary])
		for k in range(mounted_units.size()):
			var it_c: Dictionary = mounted_units[k]
			setup.add_squad(0, String(it_c["unit_id"]), int(it_c["count"]), _siege_slot_pos(layout, att_mounted_slots, k, true), facing, bool(it_c["is_commander"]), "", {}, "", 1.0, false, "", it_c.get("composition", []) as Array[Dictionary])
	else:
		var def_ranged_slots: Array[Vector2] = layout.get_deployment_slots(1, "ranged")
		var def_melee_slots: Array[Vector2] = layout.get_deployment_slots(1, "melee")
		var def_mounted_slots: Array[Vector2] = layout.get_deployment_slots(1, "mounted")
		for j in range(ranged.size()):
			var it_r: Dictionary = ranged[j]
			setup.add_squad(1, String(it_r["unit_id"]), int(it_r["count"]), _siege_slot_pos(layout, def_ranged_slots, j, false), facing, bool(it_r["is_commander"]), "line", {}, "", 1.0, false, "", it_r.get("composition", []) as Array[Dictionary])
		for i in range(melee.size()):
			var it_m: Dictionary = melee[i]
			setup.add_squad(1, String(it_m["unit_id"]), int(it_m["count"]), _siege_slot_pos(layout, def_melee_slots, i, false), facing, bool(it_m["is_commander"]), "", {}, "", 1.0, false, "", it_m.get("composition", []) as Array[Dictionary])
		for k in range(mounted_units.size()):
			var it_mc: Dictionary = mounted_units[k]
			setup.add_squad(1, String(it_mc["unit_id"]), int(it_mc["count"]), _siege_slot_pos(layout, def_mounted_slots, k, false), facing, bool(it_mc["is_commander"]), "", {}, "", 1.0, false, "", it_mc.get("composition", []) as Array[Dictionary])


static func _siege_slot_pos(layout: SiegeLayout, slots: Array[Vector2], idx: int, is_attacker: bool) -> Vector2:
	## Deterministic stagger when more than slots.size() squads share a siege role (SIM-10).
	var base: Vector2 = slots[idx % slots.size()]
	var overflow: int = idx / slots.size()
	if overflow <= 0:
		return base
	var lat_step: float = (4.5 if (idx % 2 == 0) else -4.5) * float(overflow)
	var depth_step: float = (4.5 if is_attacker else -3.5) * float(overflow)
	var max_x: float = layout.wall_half_width - 8.0
	return Vector2(clampf(base.x + lat_step, -max_x, max_x), clampf(base.y + depth_step, layout.rear_wall_front_z + 6.0, layout.approach_min_z + 40.0))


static func create_campaign_battle(
	registry: DataRegistry,
	p_params: BattleSceneParams,
	team0_faction: String,
	team0_groups: Array[Dictionary],
	team1_faction: String,
	team1_groups: Array[Dictionary],
	auto_assign_commander: bool = false
) -> BattleSetup:
	## Builds a BattleSetup directly from overworld campaign battle groups (including Romance Hero units).
	## Preserves exact soldier counts (>= 1, never inflates small squads) and player-selected formations.
	var params: BattleSceneParams = p_params.duplicate_params() if p_params != null else BattleSceneParams.create_field_default()
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = params.seed
	setup.scene_params = params
	setup.team_factions = {
		0: team0_faction,
		1: team1_faction,
	}
	if params.is_siege():
		var layout: SiegeLayout = SiegeLayout.for_params(params)
		_deploy_campaign_siege_team(setup, registry, layout, 0, team0_groups, auto_assign_commander)
		_deploy_campaign_siege_team(setup, registry, layout, 1, team1_groups, auto_assign_commander)
	else:
		var probe_terrain: TerrainHeightField = TerrainHeightField.new(params.seed, params)
		_deploy_campaign_field_team(setup, registry, probe_terrain, 0, team0_groups, auto_assign_commander)
		_deploy_campaign_field_team(setup, registry, probe_terrain, 1, team1_groups, auto_assign_commander)
	return setup


static func _deploy_campaign_siege_team(
	setup: BattleSetup,
	registry: DataRegistry,
	layout: SiegeLayout,
	team: int,
	roster: Array[Dictionary],
	auto_assign_commander: bool = false
) -> void:
	## Campaign siege deployer (SIM-16): preserves exact player squad ordering ([1]..[9]), headcounts (>= 1),
	## hero overrides, allied AI flags, and chosen formations while placing attackers outside the wall and
	## defenders on ramparts/courtyard.
	var facing: Vector2 = Vector2(0.0, -1.0 if team == 0 else 1.0)
	var ordered: Array[Dictionary] = []
	var melee_idxs: Array[int] = []
	var ranged_idxs: Array[int] = []
	var mounted_idxs: Array[int] = []
	var hero_idxs: Array[int] = []
	var has_cmd: bool = false

	for entry in roster:
		var uid: String = String(entry.get("unit_id", ""))
		var udef_override: Dictionary = entry.get("unit_def_override", {}) as Dictionary
		var is_hero_entry: bool = bool(entry.get("is_hero", false)) or not udef_override.is_empty()
		var udef: Dictionary = udef_override if not udef_override.is_empty() else registry.get_unit(uid)
		var cnt: int = 1 if is_hero_entry else int(entry.get("count", 0))
		if udef.is_empty() or cnt <= 0:
			continue
		var idx: int = ordered.size()
		var is_mnt: bool = bool(udef.get("mounted", false))
		var is_rng: bool = int(udef.get("ammo", 0)) > 0
		var form_id: String = String(entry.get("formation_id", ""))
		if form_id.is_empty() and is_rng and not is_mnt:
			form_id = "loose" if team == 0 else "line"
		var raw_comp: Array[Dictionary] = []
		if not is_hero_entry and entry.has("composition") and entry["composition"] is Array:
			for mc in entry["composition"] as Array:
				if mc is Dictionary:
					var m_uid: String = String((mc as Dictionary).get("unit_id", ""))
					var m_cnt: int = int((mc as Dictionary).get("count", 0))
					if not m_uid.is_empty() and m_cnt > 0 and not registry.get_unit(m_uid).is_empty():
						raw_comp.append({"unit_id": m_uid, "count": m_cnt})
		var item: Dictionary = {
			"unit_id": uid,
			"count": maxi(1, cnt),
			"is_commander": bool(entry.get("is_commander", false)),
			"formation_id": form_id,
			"unit_def_override": udef_override,
			"hero_id": String(entry.get("hero_id", "")),
			"start_hp_ratio": float(entry.get("start_hp_ratio", 1.0)),
			"is_allied_ai": bool(entry.get("is_allied_ai", false)),
			"owner_party_id": String(entry.get("owner_party_id", "")),
			"composition": raw_comp,
		}
		if bool(item["is_commander"]):
			has_cmd = true
		ordered.append(item)
		if is_hero_entry:
			hero_idxs.append(idx)
		if is_mnt:
			mounted_idxs.append(idx)
		elif is_rng:
			ranged_idxs.append(idx)
		else:
			melee_idxs.append(idx)

	if ordered.is_empty():
		return

	if not has_cmd and auto_assign_commander:
		if not hero_idxs.is_empty():
			ordered[hero_idxs[0]]["is_commander"] = true
		elif not melee_idxs.is_empty():
			ordered[melee_idxs[0]]["is_commander"] = true
		elif not mounted_idxs.is_empty():
			ordered[mounted_idxs[0]]["is_commander"] = true
		else:
			ordered[0]["is_commander"] = true

	var melee_slots: Array[Vector2] = layout.get_deployment_slots(team, "melee")
	var ranged_slots: Array[Vector2] = layout.get_deployment_slots(team, "ranged")
	var mounted_slots: Array[Vector2] = layout.get_deployment_slots(team, "mounted")
	for i in range(melee_idxs.size()):
		ordered[melee_idxs[i]]["start_pos"] = _siege_slot_pos(layout, melee_slots, i, team == 0)
	for i in range(ranged_idxs.size()):
		ordered[ranged_idxs[i]]["start_pos"] = _siege_slot_pos(layout, ranged_slots, i, team == 0)
	for i in range(mounted_idxs.size()):
		ordered[mounted_idxs[i]]["start_pos"] = _siege_slot_pos(layout, mounted_slots, i, team == 0)

	for item in ordered:
		setup.add_squad(
			team,
			String(item["unit_id"]),
			int(item["count"]),
			item["start_pos"] as Vector2,
			facing,
			bool(item["is_commander"]),
			String(item["formation_id"]),
			item["unit_def_override"] as Dictionary,
			String(item["hero_id"]),
			float(item["start_hp_ratio"]),
			bool(item["is_allied_ai"]),
			String(item["owner_party_id"]),
			item.get("composition", []) as Array[Dictionary]
		)


static func _deploy_campaign_field_team(
	setup: BattleSetup,
	registry: DataRegistry,
	terrain: TerrainHeightField,
	team: int,
	roster: Array[Dictionary],
	auto_assign_commander: bool = false
) -> void:
	## Preserves exact player-configured order (Heroes + Regular Squads -> hotkeys [1]..[9])
	## while assigning tactical battlefield spawn coordinates by unit role and preserving exact headcounts.
	var facing: Vector2 = Vector2(0.0, -1.0 if team == 0 else 1.0)
	var sign_z: float = 1.0 if team == 0 else -1.0
	var ordered: Array[Dictionary] = []
	var hero_idxs: Array[int] = []
	var melee_idxs: Array[int] = []
	var ranged_idxs: Array[int] = []
	var cav_idxs: Array[int] = []
	var ha_idxs: Array[int] = []
	var allied_idxs: Array[int] = []
	var has_cmd: bool = false

	for entry in roster:
		var uid: String = String(entry.get("unit_id", ""))
		var udef_override: Dictionary = entry.get("unit_def_override", {}) as Dictionary
		var is_hero_entry: bool = bool(entry.get("is_hero", false)) or not udef_override.is_empty()
		var udef: Dictionary = udef_override if not udef_override.is_empty() else registry.get_unit(uid)
		var cnt: int = 1 if is_hero_entry else int(entry.get("count", 0))
		if udef.is_empty() or cnt <= 0:
			continue
		var idx: int = ordered.size()
		var is_ally_ai: bool = bool(entry.get("is_allied_ai", false))
		var raw_comp_f: Array[Dictionary] = []
		if not is_hero_entry and entry.has("composition") and entry["composition"] is Array:
			for mc in entry["composition"] as Array:
				if mc is Dictionary:
					var m_uid: String = String((mc as Dictionary).get("unit_id", ""))
					var m_cnt: int = int((mc as Dictionary).get("count", 0))
					if not m_uid.is_empty() and m_cnt > 0 and not registry.get_unit(m_uid).is_empty():
						raw_comp_f.append({"unit_id": m_uid, "count": m_cnt})
		var item: Dictionary = {
			"unit_id": uid,
			"count": maxi(1, cnt),
			"is_commander": bool(entry.get("is_commander", false)),
			"formation_id": String(entry.get("formation_id", "")),
			"start_pos": Vector2(0.0, 26.0 * sign_z),
			"udef": udef,
			"unit_def_override": udef_override,
			"hero_id": String(entry.get("hero_id", "")),
			"start_hp_ratio": float(entry.get("start_hp_ratio", 1.0)),
			"is_hero": is_hero_entry,
			"is_allied_ai": is_ally_ai,
			"owner_party_id": String(entry.get("owner_party_id", "")),
			"composition": raw_comp_f,
		}
		if bool(item["is_commander"]):
			has_cmd = true
		ordered.append(item)

		if is_ally_ai:
			allied_idxs.append(idx)
			continue

		if is_hero_entry:
			hero_idxs.append(idx)
			continue

		var is_mnt: bool = bool(udef.get("mounted", false))
		var is_rng: bool = int(udef.get("ammo", 0)) > 0
		if is_mnt and is_rng:
			ha_idxs.append(idx)
		elif is_mnt:
			cav_idxs.append(idx)
		elif is_rng:
			ranged_idxs.append(idx)
		else:
			melee_idxs.append(idx)

	if ordered.is_empty():
		return

	if not has_cmd and auto_assign_commander:
		if not hero_idxs.is_empty():
			ordered[hero_idxs[0]]["is_commander"] = true
		elif not melee_idxs.is_empty():
			ordered[melee_idxs[0]]["is_commander"] = true
		elif not cav_idxs.is_empty():
			ordered[cav_idxs[0]]["is_commander"] = true
		elif not ha_idxs.is_empty():
			ordered[ha_idxs[0]]["is_commander"] = true
		else:
			ordered[0]["is_commander"] = true

	if not hero_idxs.is_empty():
		_assign_campaign_line_positions(ordered, hero_idxs, terrain, team, 29.5 * sign_z, 8.5)

	if melee_idxs.is_empty() and ranged_idxs.is_empty():
		_assign_campaign_line_positions(ordered, ha_idxs, terrain, team, 24.0 * sign_z, 21.0)
		_assign_campaign_line_positions(ordered, cav_idxs, terrain, team, 35.0 * sign_z, 21.0)
	else:
		_assign_campaign_line_positions(ordered, melee_idxs, terrain, team, 25.0 * sign_z, 17.0)
		_assign_campaign_line_positions(ordered, ranged_idxs, terrain, team, 34.0 * sign_z, 19.0)
		for i in range(cav_idxs.size()):
			var c_item: Dictionary = ordered[cav_idxs[i]]
			var side: float = 1.0 if (i % 2 == 0) else -1.0
			var wing_x: float = side * (31.0 + float(i / 2) * 10.0)
			var wing_z: float = (32.0 + (6.0 if bool(c_item["is_commander"]) else 0.0)) * sign_z
			c_item["start_pos"] = find_valid_field_spawn(terrain, Vector2(wing_x, wing_z), team)
		for j in range(ha_idxs.size()):
			var ha_item: Dictionary = ordered[ha_idxs[j]]
			var side_ha: float = -1.0 if (j % 2 == 0) else 1.0
			var wing_x_ha: float = side_ha * (33.0 + float(j / 2) * 10.0)
			var wing_z_ha: float = 23.0 * sign_z
			ha_item["start_pos"] = find_valid_field_spawn(terrain, Vector2(wing_x_ha, wing_z_ha), team)

	# Place allied reinforcement squads neatly on the right/forward flank so they form up alongside player
	if not allied_idxs.is_empty():
		var an: int = allied_idxs.size()
		for ai in range(an):
			var a_item: Dictionary = ordered[allied_idxs[ai]]
			var row: int = ai / 3
			var col: int = ai % 3
			var ax: float = 26.0 + float(col) * 12.0
			var az: float = (19.0 + float(row) * 9.5) * sign_z
			a_item["start_pos"] = find_valid_field_spawn(terrain, Vector2(ax, az), team)

	if terrain.village_layout != null:
		var layout: VillageLayout = terrain.village_layout
		facing = Vector2.UP if team == layout.attacker_team else Vector2.DOWN
		for i in range(ordered.size()):
			ordered[i]["start_pos"] = layout.deploy_pos(team, i)

	# Emit squads in the EXACT player-configured order so hotkeys [1]..[9] never scramble
	for item in ordered:
		setup.add_squad(
			team,
			String(item["unit_id"]),
			int(item["count"]),
			item["start_pos"] as Vector2,
			facing,
			bool(item["is_commander"]),
			String(item["formation_id"]),
			item["unit_def_override"] as Dictionary,
			String(item["hero_id"]),
			float(item["start_hp_ratio"]),
			bool(item["is_allied_ai"]),
			String(item["owner_party_id"]),
			item.get("composition", []) as Array[Dictionary]
		)


static func _assign_campaign_line_positions(
	ordered: Array[Dictionary],
	indices: Array[int],
	terrain: TerrainHeightField,
	team: int,
	base_z: float,
	spacing_x: float
) -> void:
	var n: int = indices.size()
	for i in range(n):
		var x: float = (float(i) - float(n - 1) * 0.5) * spacing_x
		ordered[indices[i]]["start_pos"] = find_valid_field_spawn(terrain, Vector2(x, base_z), team)


static func _pick_best_unit(units_list: Array[Dictionary], roles: Array[String], allow_mounted: bool) -> Dictionary:
	var best: Dictionary = {}
	var best_tier: int = -1
	for u in units_list:
		if not allow_mounted and bool(u.get("mounted", false)):
			continue
		if not roles.has(String(u.get("role", ""))):
			continue
		var t: int = int(u.get("tier", 1))
		if t > best_tier:
			best_tier = t
			best = u
	return best


const TUTORIAL_BATTLE_PATH: String = "res://data/tutorial_battle.json"


## Staged battle tutorial config (see data/tutorial_battle.json). Empty dictionary on failure.
static func load_tutorial_battle_config() -> Dictionary:
	var f: FileAccess = FileAccess.open(TUTORIAL_BATTLE_PATH, FileAccess.READ)
	if f == null:
		push_error("BattleSetup: cannot open %s" % TUTORIAL_BATTLE_PATH)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("BattleSetup: invalid JSON in %s" % TUTORIAL_BATTLE_PATH)
		return {}
	return parsed as Dictionary


static func create_tutorial_battle(registry: DataRegistry = null) -> BattleSetup:
	## Staged beginner battle: only the player's combined-arms band is placed at the start.
	## Enemy squads arrive step by step (TutorialDirector spawns them from data/tutorial_battle.json).
	var cfg: Dictionary = load_tutorial_battle_config()
	var params: BattleSceneParams = BattleSceneParams.create_field_default(int(cfg.get("terrain_seed", 202601)))
	params.biome = String(cfg.get("biome", "temperate"))
	params.ruggedness = float(cfg.get("ruggedness", 0.55))
	params.forest_density = float(cfg.get("forest_density", 0.2))
	params.has_river = false
	params.team0_ai_tier = 0
	params.team1_ai_tier = int(cfg.get("enemy_ai_tier", 1))

	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = params.seed
	setup.scene_params = params
	setup.team_factions = {
		0: String(cfg.get("player_faction", "aurelia")),
		1: String(cfg.get("enemy_faction", "ashland")),
	}
	setup.team_display_names = {
		0: String(cfg.get("player_name_zh", "新手演练队")),
		1: String(cfg.get("enemy_name_zh", "阿什兰劫掠队")),
	}

	var probe_terrain: TerrainHeightField = TerrainHeightField.new(params.seed, params)
	for sp_var in cfg.get("player_squads", []) as Array:
		var sp: Dictionary = sp_var as Dictionary
		var uid: String = String(sp.get("unit_id", ""))
		if registry != null and not registry.has_unit(uid):
			continue
		var pa: Array = sp.get("pos", [0.0, 32.0]) as Array
		var pos: Vector2 = find_valid_field_spawn(probe_terrain, Vector2(float(pa[0]), float(pa[1])), 0)
		setup.add_squad(0, uid, int(sp.get("count", 16)), pos, Vector2(0.0, -1.0), bool(sp.get("commander", false)), String(sp.get("formation", "line")))
	return setup


static func _make_roster_entry(unit_def: Dictionary, count_override: int, is_commander: bool) -> Dictionary:
	var cnt: int = count_override if count_override > 0 else int(unit_def.get("default_squad_size", 18))
	return {
		"unit_id": String(unit_def.get("id", "")),
		"count": cnt,
		"is_commander": is_commander,
	}


static func normalize_color_hex(raw: String) -> String:
	var s: String = raw.strip_edges()
	if s.begins_with("#"):
		s = s.substr(1)
	if s.length() != 6:
		return ""
	for i in range(6):
		var c: int = s.unicode_at(i)
		var is_digit: bool = c >= 48 and c <= 57
		var is_upper: bool = c >= 65 and c <= 70
		var is_lower: bool = c >= 97 and c <= 102
		if not (is_digit or is_upper or is_lower):
			return ""
	return "#" + s.to_upper()


static func derive_secondary_hex(primary_hex: String) -> String:
	var norm: String = normalize_color_hex(primary_hex)
	if norm.is_empty():
		return "#D4A338"
	var base: Color = Color.from_string(norm, Color(0.83, 0.64, 0.22))
	return "#" + base.lightened(0.35).to_html(false).to_upper()


static func get_heraldry_color_name_zh(hex: String) -> String:
	var norm: String = normalize_color_hex(hex)
	if norm.is_empty():
		return "自定义"
	for entry: Dictionary in HERALDRY_PALETTE:
		if String(entry.get("hex", "")).to_upper() == norm:
			return String(entry.get("name_zh", norm))
	return norm


static func color_perceptual_distance(a: Color, b: Color) -> float:
	## Redmean weighted Euclidean RGB distance. Threshold COLOR_CONTRAST_THRESHOLD (0.32) cleanly separates
	## similar hues (e.g. Crimson vs Burgundy, Azure vs Valgard Blue) while preserving distinct medieval pairings.
	var rmean: float = (a.r + b.r) * 0.5
	var dr: float = a.r - b.r
	var dg: float = a.g - b.g
	var db: float = a.b - b.b
	return sqrt((2.0 + rmean) * dr * dr + 4.0 * dg * dg + (3.0 - rmean) * db * db)


static func resolve_team_colors(registry: DataRegistry, setup: BattleSetup) -> Dictionary:
	## Pure sim-safe team battle color resolver with Anti-Collision Contrast Guarantee.
	## Preserves Team 0's color (player's warband/faction banner) and shifts Team 1 if primaries collide.
	var default_pri: Dictionary = {
		0: Color(0.62, 0.16, 0.17),
		1: Color(0.18, 0.35, 0.24),
	}
	var default_sec: Dictionary = {
		0: Color(0.83, 0.64, 0.22),
		1: Color(0.75, 0.82, 0.78),
	}
	var resolved: Dictionary = {}
	for t: int in [0, 1]:
		var fid: String = "aurelia" if t == 0 else "greystone"
		if setup != null:
			fid = String(setup.team_factions.get(t, fid))
		var fdef: Dictionary = registry.get_faction(fid) if registry != null else {}
		var pri: Color = Color.from_string(String(fdef.get("primary_color", "")), default_pri[t] as Color)
		var sec: Color = Color.from_string(String(fdef.get("secondary_color", "")), default_sec[t] as Color)
		if setup != null and setup.team_colors.has(t) and setup.team_colors[t] is Dictionary:
			var tc: Dictionary = setup.team_colors[t] as Dictionary
			var pri_hex: String = normalize_color_hex(String(tc.get("primary", "")))
			var sec_hex: String = normalize_color_hex(String(tc.get("secondary", "")))
			if not pri_hex.is_empty():
				pri = Color.from_string(pri_hex, pri)
				if sec_hex.is_empty():
					sec = pri.lightened(0.35)
			if not sec_hex.is_empty():
				sec = Color.from_string(sec_hex, sec)
		resolved[t] = {"primary": pri, "secondary": sec}

	var c0_dict: Dictionary = resolved[0] as Dictionary
	var c1_dict: Dictionary = resolved[1] as Dictionary
	var c0_pri: Color = c0_dict["primary"] as Color
	var c1_pri: Color = c1_dict["primary"] as Color
	var c1_sec: Color = c1_dict["secondary"] as Color

	if color_perceptual_distance(c0_pri, c1_pri) < COLOR_CONTRAST_THRESHOLD:
		# Team 0 (player) color is preserved untouched; shift Team 1 to a crisp high-contrast alternative.
		if color_perceptual_distance(c0_pri, c1_sec) >= COLOR_CONTRAST_THRESHOLD:
			c1_dict["primary"] = c1_sec
			c1_dict["secondary"] = c1_sec.lightened(0.25)
		else:
			var best_col: Color = Color.from_string(HIGH_CONTRAST_FALLBACKS[0], Color(0.78, 0.26, 0.20))
			var best_dist: float = -1.0
			for cand_hex: String in HIGH_CONTRAST_FALLBACKS:
				var cand: Color = Color.from_string(cand_hex, best_col)
				var d: float = color_perceptual_distance(c0_pri, cand)
				if d > best_dist:
					best_dist = d
					best_col = cand
			c1_dict["primary"] = best_col
			c1_dict["secondary"] = best_col.lightened(0.32)

	return resolved
