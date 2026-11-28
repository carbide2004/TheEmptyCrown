class_name BattleSetup
extends RefCounted
## Clean entry contract for launching any Calardia tactical battle.
## Designed to accept data from a future Mount & Blade style World Map, custom skirmish, or Siege Assault.

var terrain_seed: int = 104729
var scene_params: BattleSceneParams = BattleSceneParams.new()
var team_factions: Dictionary = {
	0: "aurelia",
	1: "greystone",
}
## Array of Dictionaries with keys:
## team: int (0 = player, 1 = AI/enemy)
## unit_id: String
## count: int
## is_commander: bool
## start_pos: Vector2
## facing: Vector2
## formation_id: String (optional, defaults by unit role)
var squads: Array[Dictionary] = []


func add_squad(
	team: int,
	unit_id: String,
	count: int,
	start_pos: Vector2,
	facing: Vector2,
	is_commander: bool = false,
	formation_id: String = ""
) -> void:
	squads.append({
		"team": team,
		"unit_id": unit_id,
		"count": count,
		"is_commander": is_commander,
		"start_pos": start_pos,
		"facing": facing.normalized() if facing.length_squared() > 0.0001 else Vector2(0.0, -1.0),
		"formation_id": formation_id,
	})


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

	# Team 0: Aurelia Attackers (116 total — all infantry & crossbows, no stranded cavalry)
	# 1x Commander Shield Sergeants (20, center-west)
	setup.add_squad(0, "aurelia_sergeant", 20, Vector2(-10.0, 11.5), Vector2(0.0, -1.0), true, "shield_wall")
	# 2x Shield Sergeants (24 each, West & East wings aligned with West/East Ladders)
	setup.add_squad(0, "aurelia_sergeant", 24, Vector2(-20.0, 6.0), Vector2(0.0, -1.0), false, "shield_wall")
	setup.add_squad(0, "aurelia_sergeant", 24, Vector2(20.0, 6.0), Vector2(0.0, -1.0), false, "shield_wall")
	# 1x Vanguard Levy Infantry (24, fast ladder raisers)
	setup.add_squad(0, "aurelia_levy", 24, Vector2(6.0, 4.0), Vector2(0.0, -1.0), false, "line")
	# 1x Crossbowmen (24, behind wooden arrow barricades suppressing wall archers)
	setup.add_squad(0, "aurelia_crossbowman", 24, Vector2(0.0, 13.5), Vector2(0.0, -1.0), false, "loose")

	# Team 1: Greystone Castle Defenders (104 total)
	# 2x Sharpshooters (16 each) on West & East battlements behind crenellations
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(-11.5, -18.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(11.5, -18.0), Vector2(0.0, 1.0), false, "line")
	# 2x Shield Sergeants (20 each) holding West & East ladder landing zones on battlements
	setup.add_squad(1, "greystone_sergeant", 20, Vector2(-20.0, -18.0), Vector2(0.0, 1.0), true, "shield_wall")
	setup.add_squad(1, "greystone_sergeant", 20, Vector2(20.0, -18.0), Vector2(0.0, 1.0), false, "shield_wall")
	# 2x Pikemen (16 each) holding the inner stairs & Courtyard Keep Flag
	setup.add_squad(1, "greystone_pikeman", 16, Vector2(0.0, -28.0), Vector2(0.0, 1.0), false, "line")
	setup.add_squad(1, "greystone_pikeman", 16, Vector2(0.0, -34.5), Vector2(0.0, 1.0), false, "line")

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
		spec["start_pos"] = _find_valid_field_spawn(probe_terrain, pos, team)
		setup.squads[i] = spec

	return setup


static func _find_valid_field_spawn(terrain: TerrainHeightField, desired: Vector2, team: int) -> Vector2:
	var clamped: Vector2 = terrain.clamp_position(desired, 7.0)
	if not terrain.is_in_water(clamped.x, clamped.y) and terrain.get_slope(clamped.x, clamped.y) <= 0.52:
		return clamped

	var best_pos: Vector2 = clamped
	var best_score: float = INF
	var z_min: float = 10.0 if team == 0 else -58.0
	var z_max: float = 58.0 if team == 0 else -10.0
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
	## Builds an authentic, balanced 5-6 squad army preset for any of the 6 factions from units.json.
	var roster: Array[Dictionary] = []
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
		# Siege preset favors foot infantry + ranged so units can climb/defend the 4 ladders cleanly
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

	# Field preset: Commander + 2 Frontline + 1 Specialist/Levy + 1-2 Ranged + 1 Cavalry wing (if faction has cav)
	var cmd_field: Dictionary = best_cav if not best_cav.is_empty() else fallback_foot
	var front_a: Dictionary = best_shield if not best_shield.is_empty() else (best_cav if not best_cav.is_empty() else fallback_foot)
	var front_b: Dictionary = best_pike if not best_pike.is_empty() else front_a
	var ranged_u: Dictionary = best_ranged_any if not best_ranged_any.is_empty() else front_a
	var flank_u: Dictionary = best_cav if not best_cav.is_empty() else (best_horse_arch if not best_horse_arch.is_empty() else front_b)
	var support_u: Dictionary = best_levy if (not best_levy.is_empty() and faction_id == "aurelia") else ranged_u

	roster.append(_make_roster_entry(cmd_field, -1, true))
	roster.append(_make_roster_entry(front_a, -1, false))
	roster.append(_make_roster_entry(front_b, -1, false))
	roster.append(_make_roster_entry(support_u, -1, false))
	roster.append(_make_roster_entry(ranged_u, -1, false))
	roster.append(_make_roster_entry(flank_u, -1, false))
	return roster


static func create_custom_battle(
	registry: DataRegistry,
	p_params: BattleSceneParams,
	team0_faction: String,
	team0_roster: Array[Dictionary],
	team1_faction: String,
	team1_roster: Array[Dictionary]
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
	var probe_terrain: TerrainHeightField = TerrainHeightField.new(params.seed, params)

	if params.is_siege():
		_deploy_custom_siege_team(setup, registry, 0, r0)
		_deploy_custom_siege_team(setup, registry, 1, r1)
	else:
		_deploy_custom_field_team(setup, registry, probe_terrain, 0, r0)
		_deploy_custom_field_team(setup, registry, probe_terrain, 1, r1)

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
	var has_cmd: bool = false

	for entry in roster:
		var uid: String = String(entry.get("unit_id", ""))
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		var item: Dictionary = {
			"unit_id": uid,
			"count": clampi(int(entry.get("count", int(udef.get("default_squad_size", 18)))), 4, 40),
			"is_commander": bool(entry.get("is_commander", false)),
			"udef": udef,
		}
		if bool(item["is_commander"]):
			has_cmd = true
		if bool(udef.get("mounted", false)):
			cav.append(item)
		elif int(udef.get("ammo", 0)) > 0:
			ranged.append(item)
		else:
			melee.append(item)

	if not has_cmd:
		if not melee.is_empty():
			melee[0]["is_commander"] = true
		elif not cav.is_empty():
			cav[0]["is_commander"] = true
		elif not ranged.is_empty():
			ranged[0]["is_commander"] = true

	# Place frontline melee across center, ranged behind, cavalry on wings
	_place_line_group(setup, terrain, team, melee, 26.0 * sign_z, 17.5, facing)
	_place_line_group(setup, terrain, team, ranged, 35.0 * sign_z, 20.0, facing)
	for i in range(cav.size()):
		var c_item: Dictionary = cav[i]
		var side: float = 1.0 if (i % 2 == 0) else -1.0
		var wing_x: float = side * (32.0 + float(i / 2) * 10.0)
		var wing_z: float = (33.0 + (7.0 if bool(c_item["is_commander"]) else 0.0)) * sign_z
		var pos: Vector2 = _find_valid_field_spawn(terrain, Vector2(wing_x, wing_z), team)
		setup.add_squad(team, String(c_item["unit_id"]), int(c_item["count"]), pos, facing, bool(c_item["is_commander"]))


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
		var pos: Vector2 = _find_valid_field_spawn(terrain, Vector2(x, base_z), team)
		setup.add_squad(team, String(item["unit_id"]), int(item["count"]), pos, facing, bool(item["is_commander"]))


static func _deploy_custom_siege_team(
	setup: BattleSetup,
	registry: DataRegistry,
	team: int,
	roster: Array[Dictionary]
) -> void:
	var facing: Vector2 = Vector2(0.0, -1.0 if team == 0 else 1.0)
	var melee: Array[Dictionary] = []
	var ranged: Array[Dictionary] = []
	var has_cmd: bool = false

	for entry in roster:
		var uid: String = String(entry.get("unit_id", ""))
		var udef: Dictionary = registry.get_unit(uid)
		if udef.is_empty():
			continue
		var item: Dictionary = {
			"unit_id": uid,
			"count": clampi(int(entry.get("count", int(udef.get("default_squad_size", 18)))), 4, 40),
			"is_commander": bool(entry.get("is_commander", false)),
			"udef": udef,
		}
		if bool(item["is_commander"]):
			has_cmd = true
		if int(udef.get("ammo", 0)) > 0 and not bool(udef.get("mounted", false)):
			ranged.append(item)
		else:
			melee.append(item)

	if not has_cmd:
		if not melee.is_empty():
			melee[0]["is_commander"] = true
		elif not ranged.is_empty():
			ranged[0]["is_commander"] = true

	if team == 0:
		var att_melee_slots: Array[Vector2] = [
			Vector2(-20.0, 6.0), Vector2(20.0, 6.0), Vector2(-10.0, 11.5),
			Vector2(10.0, 11.5), Vector2(-28.0, 14.0), Vector2(28.0, 14.0),
		]
		var att_ranged_slots: Array[Vector2] = [
			Vector2(0.0, 14.0), Vector2(-14.0, 16.5), Vector2(14.0, 16.5),
			Vector2(-24.0, 19.0), Vector2(24.0, 19.0), Vector2(0.0, 21.0),
		]
		for i in range(melee.size()):
			var it: Dictionary = melee[i]
			setup.add_squad(0, String(it["unit_id"]), int(it["count"]), att_melee_slots[mini(i, att_melee_slots.size() - 1)], facing, bool(it["is_commander"]))
		for j in range(ranged.size()):
			var it_r: Dictionary = ranged[j]
			setup.add_squad(0, String(it_r["unit_id"]), int(it_r["count"]), att_ranged_slots[mini(j, att_ranged_slots.size() - 1)], facing, bool(it_r["is_commander"]), "loose")
	else:
		var def_ranged_slots: Array[Vector2] = [
			Vector2(-11.5, -18.0), Vector2(11.5, -18.0), Vector2(-31.0, -18.0),
			Vector2(31.0, -18.0), Vector2(-8.0, -29.0), Vector2(8.0, -29.0),
		]
		var def_melee_slots: Array[Vector2] = [
			Vector2(-20.0, -18.0), Vector2(20.0, -18.0), Vector2(0.0, -28.0),
			Vector2(0.0, -34.5), Vector2(-14.0, -32.0), Vector2(14.0, -32.0),
		]
		for j in range(ranged.size()):
			var it_r: Dictionary = ranged[j]
			setup.add_squad(1, String(it_r["unit_id"]), int(it_r["count"]), def_ranged_slots[mini(j, def_ranged_slots.size() - 1)], facing, bool(it_r["is_commander"]), "line")
		for i in range(melee.size()):
			var it_m: Dictionary = melee[i]
			var mounted_m: bool = bool((it_m["udef"] as Dictionary).get("mounted", false))
			# Keep mounted defenders safely inside courtyard instead of battlements
			var slot_idx: int = mini(i + (2 if mounted_m else 0), def_melee_slots.size() - 1)
			setup.add_squad(1, String(it_m["unit_id"]), int(it_m["count"]), def_melee_slots[slot_idx], facing, bool(it_m["is_commander"]))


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


static func _make_roster_entry(unit_def: Dictionary, count_override: int, is_commander: bool) -> Dictionary:
	var cnt: int = count_override if count_override > 0 else int(unit_def.get("default_squad_size", 18))
	return {
		"unit_id": String(unit_def.get("id", "")),
		"count": cnt,
		"is_commander": is_commander,
	}
