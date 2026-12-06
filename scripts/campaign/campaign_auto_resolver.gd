class_name CampaignAutoResolver
extends RefCounted
## Pure headless-safe army-level auto-resolve combat simulator for CampaignWorld.
## Computes casualties, kills, and engagement XP at the unified army level first,
## then apportions them proportionally to squad debrief rows so splitting/merging
## identical troops across squads can never arbitrage casualties, kills, or XP.


static func simulate(
	setup: BattleSetup,
	registry: DataRegistry,
	mods: Dictionary,
	player_morale: float,
	rng: RandomNumberGenerator,
	defender_power_mult: float = 1.0
) -> BattleResult:
	var tac_power_mult: float = float(mods.get("auto_resolve_power_mult", 1.0))
	var tac_loss_mult: float = float(mods.get("auto_resolve_loss_mult", 1.0))

	# Flatten any mixed-unit squads (initial + reinforcement waves) into per-unit specs so army-level
	# power, casualties, kills, XP, and debrief rows remain strictly pool-invariant and exact per unit_id.
	var all_raw_specs: Array[Dictionary] = []
	for raw_spec: Dictionary in setup.squads:
		all_raw_specs.append(raw_spec)
	if setup.reinforcement_waves is Dictionary:
		for team_k: int in [0, 1]:
			var waves: Array = setup.reinforcement_waves.get(team_k, []) as Array
			for w_var: Variant in waves:
				if w_var is Array:
					for sp_var: Variant in w_var as Array:
						if sp_var is Dictionary:
							all_raw_specs.append(sp_var as Dictionary)

	var expanded_specs: Array[Dictionary] = []
	for raw_spec: Dictionary in all_raw_specs:
		var is_h_raw: bool = bool(raw_spec.get("is_hero", false))
		var raw_comp: Variant = raw_spec.get("composition", [])
		if not is_h_raw and raw_comp is Array and (raw_comp as Array).size() >= 2:
			var dom_uid: String = String(raw_spec.get("unit_id", ""))
			var cmd_assigned: bool = false
			for mc_var in raw_comp as Array:
				if not (mc_var is Dictionary):
					continue
				var mc: Dictionary = mc_var as Dictionary
				var m_uid: String = String(mc.get("unit_id", ""))
				var m_cnt: int = int(mc.get("count", 0))
				if m_uid.is_empty() or m_cnt <= 0:
					continue
				var sub: Dictionary = raw_spec.duplicate(true)
				sub.erase("composition")
				sub["unit_id"] = m_uid
				sub["count"] = m_cnt
				var sub_cmd: bool = bool(raw_spec.get("is_commander", false)) and (m_uid == dom_uid) and not cmd_assigned
				if sub_cmd:
					cmd_assigned = true
				sub["is_commander"] = sub_cmd
				expanded_specs.append(sub)
		else:
			expanded_specs.append(raw_spec)

	var n_specs: int = expanded_specs.size()
	var spec_udefs: Array[Dictionary] = []
	var spec_powers: Array[float] = []
	var spec_teams: Array[int] = []
	var spec_counts: Array[int] = []
	var spec_is_hero: Array[bool] = []
	var spec_tiers: Array[int] = []
	spec_udefs.resize(n_specs)
	spec_powers.resize(n_specs)
	spec_teams.resize(n_specs)
	spec_counts.resize(n_specs)
	spec_is_hero.resize(n_specs)
	spec_tiers.resize(n_specs)

	var p_power: float = 0.0
	var e_power: float = 0.0
	var unit_pools_by_team: Array[Dictionary] = [{}, {}]
	for i in range(n_specs):
		var spec: Dictionary = expanded_specs[i]
		var team: int = int(spec["team"])
		var is_h: bool = bool(spec.get("is_hero", false))
		var udef: Dictionary = spec.get("unit_def_override", {}) as Dictionary
		if udef.is_empty():
			udef = registry.get_unit(String(spec["unit_id"]))
		var cnt: int = int(spec["count"])
		var pw: float = 0.0
		if is_h:
			pw = CampaignHero.estimate_combat_strength(
				float(udef.get("hp", 100.0)),
				float(udef.get("attack_damage", 16.0)),
				float(udef.get("armor", 12.0)),
				int(udef.get("cleave_targets", 0)),
				bool(udef.get("mounted", false)),
				float(spec.get("start_hp_ratio", 1.0))
			)
		else:
			pw = DataRegistry.estimate_troop_strength(udef, cnt)
		spec_udefs[i] = udef
		spec_powers[i] = maxf(0.01, pw)
		spec_teams[i] = team
		spec_counts[i] = cnt
		spec_is_hero[i] = is_h
		spec_tiers[i] = int(udef.get("tier", 1))

		var ukey: String = _make_unit_pool_key(spec, is_h)
		var pools_d: Dictionary = unit_pools_by_team[team]
		if not pools_d.has(ukey):
			pools_d[ukey] = {
				"key": ukey,
				"is_hero": is_h,
				"udef": udef,
				"tier": spec_tiers[i],
				"total_count": 0,
				"hero_power": 0.0,
				"indices": [] as Array[int],
				"counts": [] as Array[int],
				"powers": [] as Array[float],
			}
		var pool: Dictionary = pools_d[ukey] as Dictionary
		pool["total_count"] = int(pool["total_count"]) + cnt
		if is_h:
			pool["hero_power"] = float(pool["hero_power"]) + pw
		(pool["indices"] as Array[int]).append(i)
		(pool["counts"] as Array[int]).append(cnt)
		(pool["powers"] as Array[float]).append(maxf(0.01, pw))

	# Sum team power deterministically from sorted unit pools so squad splitting/reordering
	# cannot even cause floating-point summation drift.
	for team in [0, 1]:
		var pools_d: Dictionary = unit_pools_by_team[team]
		var sorted_keys: Array[String] = _sorted_string_keys(pools_d)
		var team_pw: float = 0.0
		for pk in sorted_keys:
			var pool: Dictionary = pools_d[pk] as Dictionary
			var pool_pw: float = (
				float(pool["hero_power"])
				if bool(pool["is_hero"])
				else DataRegistry.estimate_troop_strength(pool["udef"] as Dictionary, int(pool["total_count"]))
			)
			pool["total_power"] = maxf(0.01, pool_pw)
			team_pw += pool_pw
		if team == 0:
			p_power = team_pw
		else:
			e_power = team_pw

	# 1. Unified army-level outcome & loss ratios (strictly invariant to squad splitting)
	var roll_p: float = p_power * tac_power_mult * rng.randf_range(0.88, 1.12) * clampf(0.85 + player_morale * 0.003, 0.75, 1.15)
	var roll_e: float = e_power * defender_power_mult * rng.randf_range(0.88, 1.12)
	var p_wins: bool = roll_p >= roll_e

	var res: BattleResult = BattleResult.new()
	res.finished = true
	res.winner_team = 0 if p_wins else 1
	res.elapsed_time = rng.randf_range(22.0, 58.0)
	res.team_factions = setup.team_factions.duplicate(true)

	var base_loss_p: float = (
		clampf((roll_e / maxf(1.0, roll_p)) * 0.34, 0.04, 0.58)
		if p_wins
		else clampf(0.55 + (1.0 - roll_p / maxf(1.0, roll_e)) * 0.35, 0.55, 0.92)
	)
	var loss_ratio_p: float = clampf(base_loss_p * tac_loss_mult, 0.02, 0.92)
	var loss_ratio_e: float = 1.0 if p_wins else clampf((roll_p / maxf(1.0, roll_e)) * 0.52, 0.12, 0.75)

	# Single army-level casualty variance draw per side (independent of number of squads!)
	var cas_jitter_by_team: Array[float] = [
		rng.randf_range(0.85, 1.15),
		rng.randf_range(0.85, 1.15),
	]

	var cas_by_spec: Array[int] = []
	var kills_by_spec: Array[int] = []
	var hp_rem_by_spec: Array[float] = []
	var max_hp_by_spec: Array[float] = []
	var bonus_xp_by_spec: Array[int] = []
	cas_by_spec.resize(n_specs)
	kills_by_spec.resize(n_specs)
	hp_rem_by_spec.resize(n_specs)
	max_hp_by_spec.resize(n_specs)
	bonus_xp_by_spec.resize(n_specs)
	for i in range(n_specs):
		cas_by_spec[i] = 0
		kills_by_spec[i] = 0
		var hp_base: float = maxf(1.0, float(spec_udefs[i].get("hp", 100.0)))
		hp_rem_by_spec[i] = hp_base
		max_hp_by_spec[i] = hp_base
		bonus_xp_by_spec[i] = 0

	var team_total_cas: Array[int] = [0, 0]

	# 2. Army-level casualties per team: two-stage apportionment (Army -> Troop Pool -> Squads)
	# so splitting/reordering one unit type can never shift casualties onto other unit types or allies.
	for team in [0, 1]:
		var lr: float = loss_ratio_p if team == 0 else loss_ratio_e
		var team_won: bool = ((team == 0) == p_wins)

		var pools_d: Dictionary = unit_pools_by_team[team]
		var sorted_keys: Array[String] = _sorted_string_keys(pools_d)
		var troop_pool_keys: Array[String] = []
		var troop_pool_caps: Array[int] = []
		var troop_pool_weights: Array[float] = []
		var total_troops: int = 0
		var hero_indices: Array[int] = []

		for pk in sorted_keys:
			var pool: Dictionary = pools_d[pk] as Dictionary
			if bool(pool["is_hero"]):
				for h_idx in (pool["indices"] as Array[int]):
					hero_indices.append(h_idx)
			else:
				var pool_cnt: int = int(pool["total_count"])
				var tier_f: float = float(pool["tier"])
				var vuln: float = 1.0 / (0.75 + tier_f * 0.12)
				troop_pool_keys.append(pk)
				troop_pool_caps.append(pool_cnt)
				troop_pool_weights.append(float(pool_cnt) * vuln)
				total_troops += pool_cnt

		if total_troops > 0:
			var total_troop_cas: int = 0
			if p_wins and team == 1:
				total_troop_cas = total_troops
			else:
				total_troop_cas = clampi(
					int(round(float(total_troops) * lr * cas_jitter_by_team[team])),
					0,
					total_troops
				)
			var pool_cas_alloc: Array[int] = _apportion_capped(total_troop_cas, troop_pool_weights, troop_pool_caps)
			for pj in range(troop_pool_keys.size()):
				var p_cas: int = pool_cas_alloc[pj]
				if p_cas <= 0:
					continue
				var pool: Dictionary = pools_d[troop_pool_keys[pj]] as Dictionary
				var p_indices: Array[int] = pool["indices"] as Array[int]
				var p_counts: Array[int] = pool["counts"] as Array[int]
				var p_weights: Array[float] = []
				for c_val in p_counts:
					p_weights.append(float(c_val))
				var sq_cas_alloc: Array[int] = _apportion_capped(p_cas, p_weights, p_counts)
				for sj in range(p_indices.size()):
					var idx: int = p_indices[sj]
					cas_by_spec[idx] = sq_cas_alloc[sj]
					team_total_cas[team] += sq_cas_alloc[sj]

		# Sort heroes stably by hero_id + owner_party_id so hero RNG draws never depend on squad ordering
		hero_indices.sort_custom(func(a: int, b: int) -> bool:
			var ha: String = String(expanded_specs[a].get("hero_id", ""))
			var hb: String = String(expanded_specs[b].get("hero_id", ""))
			if ha != hb:
				return ha < hb
			return String(expanded_specs[a].get("owner_party_id", "")) < String(expanded_specs[b].get("owner_party_id", ""))
		)
		for idx in hero_indices:
			var spec: Dictionary = expanded_specs[idx]
			var start_r: float = float(spec.get("start_hp_ratio", 1.0))
			var max_hp: float = max_hp_by_spec[idx]
			var ko_prob: float = 0.0
			if p_wins and team == 1:
				ko_prob = 1.0
			elif team_won and lr < 0.08:
				# Lopsided victory: remove the 0.05 KO floor so overwhelming wins never randomly KO/kill heroes
				ko_prob = 0.0
			else:
				var ko_floor: float = 0.0 if team_won else 0.05
				ko_prob = clampf(lr * (0.45 if team_won else 0.85) / maxf(0.35, start_r), ko_floor, 0.85)

			if rng.randf() < ko_prob:
				cas_by_spec[idx] = 1
				hp_rem_by_spec[idx] = 0.0
				team_total_cas[team] += 1
			else:
				cas_by_spec[idx] = 0
				if team_won and lr < 0.08:
					hp_rem_by_spec[idx] = maxf(max_hp * 0.25, max_hp * start_r * rng.randf_range(0.86, 0.98))
				else:
					hp_rem_by_spec[idx] = maxf(max_hp * 0.25, max_hp * start_r * rng.randf_range(0.52, 0.92))

	# 3. Army-level kills & flat XP via two-stage pool-first apportionment (no phantom kills, no split arbitrage)
	for team in [0, 1]:
		var enemy_team: int = 1 - team
		var total_kills_available: int = team_total_cas[enemy_team]
		var pools_d: Dictionary = unit_pools_by_team[team]
		var sorted_keys: Array[String] = _sorted_string_keys(pools_d)
		if sorted_keys.is_empty():
			continue

		var pool_kill_weights: Array[float] = []
		var pool_count_weights: Array[float] = []
		for pk in sorted_keys:
			var pool: Dictionary = pools_d[pk] as Dictionary
			pool_kill_weights.append(float(pool["total_power"]))
			pool_count_weights.append(float(maxi(1, int(pool["total_count"]))))

		var pool_kills: Array[int] = _apportion_uncapped(total_kills_available, pool_kill_weights)
		var team_won: bool = ((team == 0) == p_wins)
		var army_flat_xp: int = 65 if team_won else 20
		var pool_bonus_xp: Array[int] = _apportion_uncapped(army_flat_xp, pool_count_weights)

		for pj in range(sorted_keys.size()):
			var pool: Dictionary = pools_d[sorted_keys[pj]] as Dictionary
			var p_indices: Array[int] = pool["indices"] as Array[int]
			var p_powers: Array[float] = pool["powers"] as Array[float]
			var p_counts: Array[int] = pool["counts"] as Array[int]
			var p_cnt_weights: Array[float] = []
			for c_val in p_counts:
				p_cnt_weights.append(float(maxi(1, c_val)))
			var sq_kills: Array[int] = _apportion_uncapped(pool_kills[pj], p_powers)
			var sq_bonus_xp: Array[int] = _apportion_uncapped(pool_bonus_xp[pj], p_cnt_weights)
			for sj in range(p_indices.size()):
				var idx: int = p_indices[sj]
				kills_by_spec[idx] = sq_kills[sj]
				bonus_xp_by_spec[idx] = sq_bonus_xp[sj]

	# 4. Build per-squad BattleResult debrief rows
	var sq_id: int = 1
	for i in range(n_specs):
		var spec: Dictionary = expanded_specs[i]
		var team: int = spec_teams[i]
		var uid: String = String(spec["unit_id"])
		var is_h: bool = spec_is_hero[i]
		var hid: String = String(spec.get("hero_id", ""))
		var udef: Dictionary = spec_udefs[i]
		var cnt: int = spec_counts[i]
		var tier: int = spec_tiers[i]
		var cas: int = cas_by_spec[i]
		var kills: int = kills_by_spec[i]
		var surv: int = cnt - cas
		var xp: int = kills * (24 + tier * 5) + surv * 8 + bonus_xp_by_spec[i]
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
			"is_allied_ai": bool(spec.get("is_allied_ai", false)),
			"owner_party_id": String(spec.get("owner_party_id", "")),
		}
		if is_h:
			sq_entry["hp_remaining"] = hp_rem_by_spec[i]
			sq_entry["max_hp"] = max_hp_by_spec[i]
		res.squad_results.append(sq_entry)
		sq_id += 1

	return res


static func _apportion_uncapped(total: int, weights: Array[float]) -> Array[int]:
	## Hamilton largest-remainder apportionment guaranteeing exact integer sum == total.
	var n: int = weights.size()
	var out: Array[int] = []
	out.resize(n)
	for i in range(n):
		out[i] = 0
	if total <= 0 or n == 0:
		return out

	var w_sum: float = 0.0
	for w in weights:
		w_sum += maxf(0.0, w)
	if w_sum <= 0.00001:
		w_sum = float(n)
		for i in range(n):
			weights[i] = 1.0

	var assigned: int = 0
	var remainders: Array[Dictionary] = []
	for i in range(n):
		var exact: float = float(total) * (maxf(0.0, weights[i]) / w_sum)
		var base_v: int = int(floor(exact))
		out[i] = base_v
		assigned += base_v
		remainders.append({"idx": i, "rem": exact - float(base_v)})

	remainders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra: float = float(a["rem"])
		var rb: float = float(b["rem"])
		if not is_equal_approx(ra, rb):
			return ra > rb
		return int(a["idx"]) < int(b["idx"])
	)
	var left: int = total - assigned
	for k in range(mini(left, n)):
		out[int(remainders[k]["idx"])] += 1
	return out


static func _apportion_capped(total: int, weights: Array[float], caps: Array[int]) -> Array[int]:
	## Hamilton largest-remainder apportionment honoring per-bucket upper caps with exact conservation.
	var n: int = weights.size()
	var out: Array[int] = []
	out.resize(n)
	var cap_sum: int = 0
	for i in range(n):
		out[i] = 0
		cap_sum += maxi(0, caps[i])
	var target: int = clampi(total, 0, cap_sum)
	if target <= 0 or n == 0:
		return out

	var remaining: int = target
	for _round in range(n + 2):
		if remaining <= 0:
			break
		var active_idxs: Array[int] = []
		var active_weights: Array[float] = []
		for i in range(n):
			if out[i] < caps[i]:
				active_idxs.append(i)
				active_weights.append(maxf(0.0001, weights[i]))
		if active_idxs.is_empty():
			break
		var step_alloc: Array[int] = _apportion_uncapped(remaining, active_weights)
		var overflow: int = 0
		var progressed: int = 0
		for j in range(active_idxs.size()):
			var idx: int = active_idxs[j]
			var room: int = caps[idx] - out[idx]
			var give: int = mini(room, step_alloc[j])
			out[idx] += give
			progressed += give
			if step_alloc[j] > room:
				overflow += step_alloc[j] - room
		remaining = overflow
		if progressed <= 0:
			for idx in active_idxs:
				if remaining <= 0:
					break
				if out[idx] < caps[idx]:
					out[idx] += 1
					remaining -= 1
	return out


static func _make_unit_pool_key(spec: Dictionary, is_hero: bool) -> String:
	var allied_tag: int = 1 if bool(spec.get("is_allied_ai", false)) else 0
	var owner_id: String = String(spec.get("owner_party_id", ""))
	var uid: String = String(spec.get("unit_id", ""))
	if is_hero:
		var hid: String = String(spec.get("hero_id", ""))
		return "H|%d|%s|%s|%s" % [allied_tag, owner_id, hid, uid]
	return "T|%d|%s|%s" % [allied_tag, owner_id, uid]


static func _sorted_string_keys(d: Dictionary) -> Array[String]:
	var keys: Array[String] = []
	for k in d.keys():
		keys.append(String(k))
	keys.sort()
	return keys
