extends SceneTree
## Headless Automated Verification Suite for Calardia v0.4.0 Combat Mechanics:
## 1. Stamina / Fatigue (drain, armor weight, recovery, combat/speed/charge/morale impact)
## 2. Forest & Snow Terrain Effects (determinism, cavalry forest debuff, canopy cover, snow speed/fatigue)
## 3. Routing Rally & Shatter (natural rally, pursuit suppression, commander Q-skill rally, shatter caps)
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . --script res://tests/test_v040_mechanics.gd

const DT: float = 0.05

var _registry: DataRegistry
var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []


func _init() -> void:
	print("=========================================================================")
	print("  CALARDIA v0.4.0 MECHANICS TEST SUITE (STAMINA / FOREST & SNOW / RALLY)")
	print("=========================================================================")

	_registry = DataRegistry.new()
	if not _registry.load_all():
		printerr("[FATAL] Failed to load DataRegistry!")
		quit(1)
		return

	_test_1_stamina_drain_armor_and_recovery()
	_test_2_fatigue_combat_and_charge_penalties()
	_test_3_forest_terrain_effects()
	_test_4_snow_terrain_effects()
	_test_5_routing_rally_and_shatter()
	_test_6_integrated_snow_forest_river_skirmish()
	_test_7_edge_case_regressions()

	print("\n=========================================================================")
	print("  SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	if not _failures.is_empty():
		print("  FAILURES:")
		for f: String in _failures:
			print("    - %s" % f)
	print("=========================================================================")
	quit(0 if _failed == 0 else 1)


func _record(label: String, ok: bool, detail: String) -> void:
	if ok:
		_passed += 1
		print("[PASS] %s -- %s" % [label, detail])
	else:
		_failed += 1
		_failures.append("%s: %s" % [label, detail])
		printerr("[FAIL] %s -- %s" % [label, detail])


func _make_flat_params(seed_val: int = 104729, biome_id: String = "temperate") -> BattleSceneParams:
	var p: BattleSceneParams = BattleSceneParams.create_field_default(seed_val)
	p.biome = biome_id
	p.ruggedness = 0.0
	p.forest_density = 0.0
	p.has_river = false
	return p


# ------------------------------------------------------------------------------
# Test 1: Stamina Drain, Heavy Armor Load, Idle Recovery & Commander Hold Boost
# ------------------------------------------------------------------------------
func _test_1_stamina_drain_armor_and_recovery() -> void:
	print("\n--- Test 1: Stamina Drain, Armor Weight & Recovery ---")
	var setup: BattleSetup = BattleSetup.new()
	setup.scene_params = _make_flat_params(104729, "temperate")
	setup.terrain_seed = 104729
	# Three Team 0 squads moving across flat ground: Charging Knights, Marching Heavy Sergeants, Marching Light Levies
	setup.add_squad(0, "aurelia_knight", 6, Vector2(-24.0, 42.0), Vector2(0.0, -1.0), true, "wedge")
	setup.add_squad(0, "aurelia_sergeant", 8, Vector2(0.0, 42.0), Vector2(0.0, -1.0), false, "line")
	setup.add_squad(0, "aurelia_levy", 8, Vector2(24.0, 42.0), Vector2(0.0, -1.0), false, "line")
	# Far-away enemy anchor so battle stays active
	setup.add_squad(1, "greystone_sergeant", 8, Vector2(0.0, -58.0), Vector2(0.0, 1.0), false, "line")

	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)
	var sq_cav: SquadSim = world.squads[0]
	var sq_hvy: SquadSim = world.squads[1]
	var sq_lgt: SquadSim = world.squads[2]
	var sq_enemy: SquadSim = world.squads[3]

	sq_cav.issue_attack(sq_enemy.id, true)
	sq_hvy.issue_move(Vector2(0.0, -35.0), Vector2(0.0, -1.0))
	sq_lgt.issue_move(Vector2(24.0, -35.0), Vector2(0.0, -1.0))

	# Simulate 6.0s of movement / charging
	for _i in range(120):
		world.step(DT)

	var stam_cav: float = sq_cav.get_average_stamina()
	var stam_hvy: float = sq_hvy.get_average_stamina()
	var stam_lgt: float = sq_lgt.get_average_stamina()

	# Now set heavy sergeants to low stamina (20.0) and HOLD to rest for 8.0s
	for s in sq_hvy.soldiers:
		s.stamina = 20.0
	sq_hvy.issue_hold()
	sq_cav.issue_hold()
	sq_lgt.issue_hold()
	for _i in range(160):
		world.step(DT)
	var stam_after_rest: float = sq_hvy.get_average_stamina()

	# Test Commander [Q] Hold second-wind (+12 stamina) & immediate cache refresh
	for s in sq_lgt.soldiers:
		s.stamina = 40.0
	sq_lgt.refresh_cache()
	var triggered: bool = world.trigger_commander_skill(0, "hold")
	var stam_after_hold_skill: float = sq_lgt.get_average_stamina()

	var ok: bool = (
		stam_cav < 72.0
		and stam_cav < stam_hvy - 10.0
		and stam_hvy < stam_lgt - 0.8
		and stam_after_rest >= 58.0
		and triggered
		and stam_after_hold_skill >= 51.5
	)
	_record(
		"Test 1 (Stamina Drain & Recovery)",
		ok,
		"6s drain: cav=%.1f < hvy=%.1f < lgt=%.1f | 8s rest: 20->%.1f | Q-hold: 40->%.1f" % [
			stam_cav, stam_hvy, stam_lgt, stam_after_rest, stam_after_hold_skill
		]
	)


# ------------------------------------------------------------------------------
# Test 2: Fatigue Penalties on Speed, Charge Momentum, Melee Combat & Morale
# ------------------------------------------------------------------------------
func _test_2_fatigue_combat_and_charge_penalties() -> void:
	print("\n--- Test 2: Fatigue Combat, Charge & Morale Penalties ---")
	# 2A: Fresh vs Exhausted Cavalry charge speed & momentum cap
	var s_cav: BattleSetup = BattleSetup.new()
	s_cav.scene_params = _make_flat_params(104729, "temperate")
	s_cav.add_squad(0, "aurelia_knight", 4, Vector2(-12.0, 35.0), Vector2(0.0, -1.0), false, "wedge")
	s_cav.add_squad(0, "aurelia_knight", 4, Vector2(12.0, 35.0), Vector2(0.0, -1.0), false, "wedge")
	s_cav.add_squad(1, "greystone_sergeant", 8, Vector2(0.0, -58.0), Vector2(0.0, 1.0), false, "line")

	var w_cav: BattleWorld = BattleWorld.new()
	w_cav.initialize(s_cav, _registry, false)
	var fresh_cav: SquadSim = w_cav.squads[0]
	var exh_cav: SquadSim = w_cav.squads[1]
	for s in exh_cav.soldiers:
		s.stamina = 0.0
	fresh_cav.issue_move(Vector2(-12.0, -30.0), Vector2(0.0, -1.0))
	exh_cav.issue_move(Vector2(12.0, -30.0), Vector2(0.0, -1.0))

	var peak_fresh_mom: float = 0.0
	var peak_exh_mom: float = 0.0
	var fresh_spd_sum: float = 0.0
	var exh_spd_sum: float = 0.0
	for _i in range(50):
		w_cav.step(DT)
		# Keep exhausted cav pinned at 0 stamina to isolate tier-4 fatigue behavior
		for s in exh_cav.soldiers:
			s.stamina = 0.0
		peak_fresh_mom = maxf(peak_fresh_mom, fresh_cav.soldiers[0].charge_momentum)
		peak_exh_mom = maxf(peak_exh_mom, exh_cav.soldiers[0].charge_momentum)
		fresh_spd_sum += fresh_cav.soldiers[0].vel.length()
		exh_spd_sum += exh_cav.soldiers[0].vel.length()

	# 2B: Mirror 16v16 melee duel — Fresh Aurelia Sergeants vs Exhausted Aurelia Sergeants
	var s_duel: BattleSetup = BattleSetup.new()
	s_duel.scene_params = _make_flat_params(104729, "temperate")
	s_duel.team_factions = {0: "aurelia", 1: "aurelia"}
	s_duel.add_squad(0, "aurelia_sergeant", 16, Vector2(0.0, 6.0), Vector2(0.0, -1.0), false, "line")
	s_duel.add_squad(1, "aurelia_sergeant", 16, Vector2(0.0, -6.0), Vector2(0.0, 1.0), false, "line")

	var w_duel: BattleWorld = BattleWorld.new()
	w_duel.initialize(s_duel, _registry, false)
	var fresh_inf: SquadSim = w_duel.squads[0]
	var exh_inf: SquadSim = w_duel.squads[1]
	for s in exh_inf.soldiers:
		s.stamina = 0.0
	fresh_inf.issue_attack(exh_inf.id, false, true)
	exh_inf.issue_attack(fresh_inf.id, false, true)

	for _i in range(1800):
		w_duel.step(DT)
		w_duel.clear_visual_events()
		if fresh_inf.order == SquadSim.Order.HOLD and exh_inf.get_alive_count() > 0:
			fresh_inf.issue_attack(exh_inf.id, false, true)
		if w_duel.battle_over:
			break

	var ok: bool = (
		exh_spd_sum < fresh_spd_sum * 0.72
		and peak_exh_mom <= 0.46
		and peak_fresh_mom >= 0.85
		and w_duel.battle_over
		and w_duel.winner_team == 0
		and fresh_inf.get_alive_count() >= 10
	)
	_record(
		"Test 2 (Fatigue Penalties)",
		ok,
		"cav_spd=%.1f vs %.1f, mom=%.2f vs %.2f | duel winner=T%d (fresh_alive=%d/16)" % [
			exh_spd_sum / 50.0, fresh_spd_sum / 50.0, peak_exh_mom, peak_fresh_mom,
			w_duel.winner_team, fresh_inf.get_alive_count()
		]
	)


# ------------------------------------------------------------------------------
# Test 3: Forest Terrain Effects (Determinism, Cav Penalty, Canopy Cover)
# ------------------------------------------------------------------------------
func _test_3_forest_terrain_effects() -> void:
	print("\n--- Test 3: Forest Terrain Effects ---")
	# 3A: Determinism & density=0 vs density=0.70
	var p_zero: BattleSceneParams = BattleSceneParams.create_field_default(424242)
	p_zero.forest_density = 0.0
	var tf_zero: TerrainHeightField = TerrainHeightField.new(p_zero.seed, p_zero)

	var p_dense: BattleSceneParams = BattleSceneParams.create_field_default(424242)
	p_dense.forest_density = 0.70
	p_dense.has_river = true
	var tf_dense_a: TerrainHeightField = TerrainHeightField.new(p_dense.seed, p_dense)
	var tf_dense_b: TerrainHeightField = TerrainHeightField.new(p_dense.seed, p_dense)

	var zones_match: bool = (tf_dense_a.forest_zones.size() == tf_dense_b.forest_zones.size())
	var river_overlap: bool = false
	for i in range(tf_dense_a.forest_zones.size()):
		var za: Dictionary = tf_dense_a.forest_zones[i]
		var zb: Dictionary = tf_dense_b.forest_zones[i]
		if (za["center"] as Vector2).distance_to(zb["center"] as Vector2) > 0.001:
			zones_match = false
		var zc: Vector2 = za["center"] as Vector2
		if tf_dense_a.is_in_water(zc.x, zc.y):
			river_overlap = true

	# 3B: Cavalry vs Infantry speed & charge momentum in Forest vs Open Ground
	var w_open: BattleWorld = _build_corridor_world("temperate", false)
	var w_wood: BattleWorld = _build_corridor_world("temperate", true)
	var open_cav_spd: float = 0.0
	var wood_cav_spd: float = 0.0
	var open_inf_spd: float = 0.0
	var wood_inf_spd: float = 0.0
	var open_cav_mom: float = 0.0
	var wood_cav_mom: float = 0.0
	for _i in range(45):
		w_open.step(DT)
		w_wood.step(DT)
		open_cav_spd += w_open.squads[0].soldiers[0].vel.length()
		wood_cav_spd += w_wood.squads[0].soldiers[0].vel.length()
		open_inf_spd += w_open.squads[1].soldiers[0].vel.length()
		wood_inf_spd += w_wood.squads[1].soldiers[0].vel.length()
		open_cav_mom = maxf(open_cav_mom, w_open.squads[0].soldiers[0].charge_momentum)
		wood_cav_mom = maxf(wood_cav_mom, w_wood.squads[0].soldiers[0].charge_momentum)

	# 3C: Ranged Canopy Cover — Crossbow volley vs Infantry in Forest vs Open Ground
	var open_volley: Dictionary = _run_volley_forest_test(false)
	var wood_volley: Dictionary = _run_volley_forest_test(true)

	var cav_ratio: float = wood_cav_spd / maxf(0.01, open_cav_spd)
	var inf_ratio: float = wood_inf_spd / maxf(0.01, open_inf_spd)
	var dmg_ratio: float = float(wood_volley["dmg"]) / maxf(1.0, float(open_volley["dmg"]))

	var ok: bool = (
		tf_zero.forest_zones.is_empty()
		and tf_dense_a.forest_zones.size() >= 4
		and zones_match
		and not river_overlap
		and cav_ratio <= 0.72
		and inf_ratio >= 0.84
		and inf_ratio > cav_ratio + 0.14
		and wood_cav_mom <= 0.46
		and open_cav_mom >= 0.85
		and int(wood_volley["canopy_blocked"]) >= 12
		and dmg_ratio <= 0.72
	)
	_record(
		"Test 3 (Forest Terrain Effects)",
		ok,
		"zones(0=%d, 0.7=%d), cav_spd=%.0f%% (mom=%.2f vs %.2f), inf_spd=%.0f%% | volley_dmg=%.0f/%.0f (%.0f%%), canopy_blk=%d" % [
			tf_zero.forest_zones.size(), tf_dense_a.forest_zones.size(),
			cav_ratio * 100.0, wood_cav_mom, open_cav_mom, inf_ratio * 100.0,
			float(wood_volley["dmg"]), float(open_volley["dmg"]), dmg_ratio * 100.0,
			int(wood_volley["canopy_blocked"])
		]
	)


func _build_corridor_world(biome_id: String, with_forest: bool) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.new()
	setup.scene_params = _make_flat_params(104729, biome_id)
	setup.terrain_seed = 104729
	setup.add_squad(0, "aurelia_knight", 4, Vector2(-10.0, 20.0), Vector2(0.0, -1.0), false, "wedge")
	setup.add_squad(0, "aurelia_sergeant", 6, Vector2(10.0, 20.0), Vector2(0.0, -1.0), false, "line")
	setup.add_squad(1, "greystone_sergeant", 6, Vector2(0.0, -60.0), Vector2(0.0, 1.0), false, "line")

	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)
	if with_forest:
		world.terrain.add_forest_zone(Vector2(0.0, 5.0), 34.0, 1.0)
	world.squads[0].issue_move(Vector2(-10.0, -25.0), Vector2(0.0, -1.0))
	world.squads[1].issue_move(Vector2(10.0, -25.0), Vector2(0.0, -1.0))
	return world


func _run_volley_forest_test(defender_in_forest: bool) -> Dictionary:
	var setup: BattleSetup = BattleSetup.new()
	setup.scene_params = _make_flat_params(104729, "temperate")
	setup.terrain_seed = 104729
	setup.add_squad(0, "aurelia_sergeant", 20, Vector2(0.0, 0.0), Vector2(0.0, -1.0), false, "line")
	setup.add_squad(1, "greystone_sharpshooter", 16, Vector2(0.0, -30.0), Vector2(0.0, 1.0), false, "loose")

	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)
	if defender_in_forest:
		world.terrain.add_forest_zone(Vector2(0.0, 0.0), 16.0, 1.0)

	var def_sq: SquadSim = world.squads[0]
	def_sq.issue_hold()
	world.squads[1].issue_hold()

	var init_hp: float = _sum_hp(def_sq)
	var canopy_blocked: int = 0
	for _i in range(900): # 45s
		world.step(DT)
		for ev in world.recent_melee_hits:
			if bool(ev.get("canopy_blocked", false)):
				canopy_blocked += 1
		world.clear_visual_events()
		if world.battle_over:
			break

	return {
		"dmg": init_hp - _sum_hp(def_sq),
		"canopy_blocked": canopy_blocked,
	}


# ------------------------------------------------------------------------------
# Test 4: Snow Terrain Effects (Speed, Charge Cap, Extra Fatigue, Water Exclusion)
# ------------------------------------------------------------------------------
func _test_4_snow_terrain_effects() -> void:
	print("\n--- Test 4: Snow Terrain Effects ---")
	var w_temp: BattleWorld = _build_corridor_world("temperate", false)
	var w_snow: BattleWorld = _build_corridor_world("snow", false)

	var temp_cav_spd: float = 0.0
	var snow_cav_spd: float = 0.0
	var temp_inf_spd: float = 0.0
	var snow_inf_spd: float = 0.0
	var temp_cav_mom: float = 0.0
	var snow_cav_mom: float = 0.0
	for _i in range(70): # 3.5s
		w_temp.step(DT)
		w_snow.step(DT)
		temp_cav_spd += w_temp.squads[0].soldiers[0].vel.length()
		snow_cav_spd += w_snow.squads[0].soldiers[0].vel.length()
		temp_inf_spd += w_temp.squads[1].soldiers[0].vel.length()
		snow_inf_spd += w_snow.squads[1].soldiers[0].vel.length()
		temp_cav_mom = maxf(temp_cav_mom, w_temp.squads[0].soldiers[0].charge_momentum)
		snow_cav_mom = maxf(snow_cav_mom, w_snow.squads[0].soldiers[0].charge_momentum)

	var temp_cav_stam: float = w_temp.squads[0].get_average_stamina()
	var snow_cav_stam: float = w_snow.squads[0].get_average_stamina()

	# Compare idle rest recovery in Snow vs Temperate
	for s in w_temp.squads[1].soldiers:
		s.stamina = 30.0
	for s in w_snow.squads[1].soldiers:
		s.stamina = 30.0
	w_temp.squads[1].issue_hold()
	w_snow.squads[1].issue_hold()
	for _i in range(100): # 5.0s rest
		w_temp.step(DT)
		w_snow.step(DT)
	var temp_rec_stam: float = w_temp.squads[1].get_average_stamina()
	var snow_rec_stam: float = w_snow.squads[1].get_average_stamina()

	# Edge case: River tile inside Snow biome should NOT double-count snow!
	var p_river_snow: BattleSceneParams = BattleSceneParams.create_field_default(104729)
	p_river_snow.biome = "snow"
	p_river_snow.has_river = true
	var tf_rs: TerrainHeightField = TerrainHeightField.new(p_river_snow.seed, p_river_snow)
	var rz: float = tf_rs.river_center_z(0.0)
	var water_excludes_snow: bool = (tf_rs.is_in_water(0.0, rz) and not tf_rs.is_in_snow(0.0, rz) and tf_rs.is_in_snow(0.0, 35.0))

	var cav_ratio: float = snow_cav_spd / maxf(0.01, temp_cav_spd)
	var inf_ratio: float = snow_inf_spd / maxf(0.01, temp_inf_spd)

	var ok: bool = (
		cav_ratio <= 0.80
		and inf_ratio <= 0.89
		and cav_ratio < inf_ratio
		and snow_cav_mom <= 0.82
		and temp_cav_mom >= 0.88
		and snow_cav_stam < temp_cav_stam - 3.0
		and snow_rec_stam < temp_rec_stam - 4.0
		and water_excludes_snow
	)
	_record(
		"Test 4 (Snow Terrain Effects)",
		ok,
		"cav_spd=%.0f%% (mom=%.2f vs %.2f), inf_spd=%.0f%% | stam_after_move=%.1f vs %.1f | rest=%.1f vs %.1f | water_excl=%s" % [
			cav_ratio * 100.0, snow_cav_mom, temp_cav_mom, inf_ratio * 100.0,
			snow_cav_stam, temp_cav_stam, snow_rec_stam, temp_rec_stam, str(water_excludes_snow)
		]
	)


# ------------------------------------------------------------------------------
# Test 5: Routing Rally (Natural, Pursuit Prevention, Q-Skill Boost, Shatter)
# ------------------------------------------------------------------------------
func _test_5_routing_rally_and_shatter() -> void:
	print("\n--- Test 5: Routing Rally & Shatter Edge Cases ---")
	# 5A: Natural Rally when safe from pursuit
	var w_nat: BattleWorld = _build_rally_world(Vector2(0.0, -30.0))
	var sq_nat: SquadSim = w_nat.squads[0]
	_force_rout(sq_nat)
	var nat_rallied_ev: bool = false
	var nat_rally_time: float = -1.0
	for _i in range(260): # up to 13s
		w_nat.step(DT)
		for rev in w_nat.recent_rally_events:
			if int(rev.get("squad_id", -1)) == sq_nat.id:
				nat_rallied_ev = true
				nat_rally_time = w_nat.elapsed_time
		w_nat.clear_visual_events()
		if sq_nat.order != SquadSim.Order.ROUTING:
			break
	var nat_ok: bool = (nat_rallied_ev and sq_nat.order == SquadSim.Order.HOLD and sq_nat.rally_count == 1 and not sq_nat.soldiers[0].routing)

	# 5B: Pursuit Suppression — enemy knight pursuing within 10m prevents rally!
	var w_pursue: BattleWorld = _build_rally_world(Vector2(0.0, -30.0))
	var sq_flee: SquadSim = w_pursue.squads[0]
	var sq_chase: SquadSim = w_pursue.squads[2]
	# Place pursuing cavalry right behind the fleeing squad (6m north)
	for s in sq_chase.soldiers:
		s.pos = Vector2(s.pos.x, sq_flee.get_centroid().y - 6.0)
	sq_chase.refresh_cache()
	_force_rout(sq_flee)
	sq_chase.issue_attack(sq_flee.id, true, true)
	for _i in range(180): # 9s of active pursuit
		w_pursue.step(DT)
		w_pursue.clear_visual_events()
		if w_pursue.battle_over:
			break
	var pursue_ok: bool = (sq_flee.rally_count == 0 and sq_flee.order == SquadSim.Order.ROUTING)

	# 5C: Commander [Q] Hold Skill dramatically accelerates rally!
	var w_cmd: BattleWorld = _build_rally_world(Vector2(0.0, -35.0))
	var sq_cmd_rout: SquadSim = w_cmd.squads[0]
	_force_rout(sq_cmd_rout)
	w_cmd.trigger_commander_skill(0, "hold")
	var cmd_rally_time: float = -1.0
	for _i in range(120): # up to 6s
		w_cmd.step(DT)
		if sq_cmd_rout.order != SquadSim.Order.ROUTING:
			cmd_rally_time = w_cmd.elapsed_time
			break
	var cmd_ok: bool = (cmd_rally_time > 0.0 and cmd_rally_time < nat_rally_time and sq_cmd_rout.rally_count == 1)

	# 5C-ii: Sticky pursue_routing clears once a pursued routing target rallies back to fighting
	var sq_enemy_obs: SquadSim = w_cmd.squads[2]
	sq_enemy_obs.issue_attack(sq_cmd_rout.id, false, true)
	w_cmd.step(DT)
	var pursue_cleared_on_rally: bool = (not sq_enemy_obs.pursue_routing)

	# 5D-i: Second-Rout Shatter (cannot rally twice — prevents infinite rally loops!)
	# Force sq_nat (which already rallied once, rout_count == 1) to break a second time
	sq_nat.morale = 5.0
	sq_nat.shock_penalty = 40.0
	for _i in range(160): # 8s
		w_nat.step(DT)
		w_nat.clear_visual_events()
	var second_rout_shattered: bool = (sq_nat.rout_count == 2 and sq_nat.shattered and sq_nat.order == SquadSim.Order.ROUTING and sq_nat.rally_count == 1)

	# 5D-ii: Low-Strength (<25% alive) Instant Shatter
	var w_low: BattleWorld = _build_rally_world(Vector2(0.0, -35.0))
	var sq_low: SquadSim = w_low.squads[0]
	# Kill 13 out of 16 soldiers -> 3/16 = 18.75% < 25%
	for i in range(13):
		sq_low.soldiers[i].alive = false
		sq_low.soldiers[i].hp = 0.0
	sq_low.refresh_cache()
	sq_low.morale = 8.0
	for _i in range(80): # 4s
		w_low.step(DT)
		if _i == 2:
			w_low.trigger_commander_skill(0, "hold")
	var low_shattered: bool = (sq_low.shattered and sq_low.order == SquadSim.Order.ROUTING and sq_low.rally_count == 0)

	var ok: bool = (nat_ok and pursue_ok and cmd_ok and pursue_cleared_on_rally and second_rout_shattered and low_shattered)
	_record(
		"Test 5 (Routing Rally & Shatter)",
		ok,
		"nat=%s@%.1fs | pursue_blk=%s | Q_rally=%s@%.1fs | clr_pursue=%s | 2nd_shatter=%s | low_shatter=%s" % [
			str(nat_ok), nat_rally_time, str(pursue_ok), str(cmd_ok), cmd_rally_time,
			str(pursue_cleared_on_rally), str(second_rout_shattered), str(low_shattered)
		]
	)


func _build_rally_world(enemy_pos: Vector2) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.new()
	setup.scene_params = _make_flat_params(104729, "temperate")
	setup.terrain_seed = 104729
	# Squad 0: Sergeants to test routing/rallying
	setup.add_squad(0, "aurelia_sergeant", 16, Vector2(0.0, 5.0), Vector2(0.0, -1.0), false, "line")
	# Squad 1: Living Friendly Commander nearby (keeps battle alive + provides aura)
	setup.add_squad(0, "aurelia_knight", 8, Vector2(14.0, 12.0), Vector2(0.0, -1.0), true, "wedge")
	# Squad 2: Enemy squad
	setup.add_squad(1, "aurelia_knight", 10, enemy_pos, Vector2(0.0, 1.0), false, "wedge")

	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, false)
	world.squads[1].issue_hold()
	world.squads[2].issue_hold()
	return world


func _force_rout(sq: SquadSim) -> void:
	sq.morale = 10.0
	sq.order = SquadSim.Order.ROUTING
	sq.rout_triggered = true
	sq.rout_count += 1
	sq.rout_elapsed = 0.0
	sq.shattered = false
	for s in sq.soldiers:
		if s.alive:
			s.routing = true


# ------------------------------------------------------------------------------
# Test 6: Integrated Snow + Dense Forest + River 112v112 Skirmish Stress Test
# ------------------------------------------------------------------------------
func _test_6_integrated_snow_forest_river_skirmish() -> void:
	print("\n--- Test 6: Integrated v0.4.0 Snow + Forest + River 112v112 Skirmish ---")
	var params: BattleSceneParams = BattleSceneParams.create_field_default(778899)
	params.biome = "snow"
	params.forest_density = 0.80
	params.has_river = true
	params.ruggedness = 0.65

	var setup: BattleSetup = BattleSetup.create_from_params(params)
	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, true)
	world.enable_ai_for_team(0, true)

	var nan_count: int = 0
	var min_observed_stamina: float = 100.0
	var total_rallies: int = 0
	var steps: int = 0
	while not world.battle_over and steps < 3600:
		world.step(DT)
		steps += 1
		total_rallies += world.recent_rally_events.size()
		world.clear_visual_events()
		for sq in world.squads:
			if sq.get_alive_count() > 0:
				min_observed_stamina = minf(min_observed_stamina, sq.get_average_stamina())
		for s in world.all_soldiers:
			if is_nan(s.pos.x) or is_nan(s.pos.y) or is_nan(s.stamina):
				nan_count += 1

	var res: BattleResult = world.build_result()
	var ok: bool = (
		world.battle_over
		and (res.winner_team == 0 or res.winner_team == 1)
		and nan_count == 0
		and world.terrain.forest_zones.size() >= 4
		and min_observed_stamina < 65.0
	)
	_record(
		"Test 6 (Integrated Snow/Forest/River)",
		ok,
		"done=%s (%.1fs, winner=T%d), zones=%d, min_stam=%.1f, rallies=%d, nans=%d" % [
			str(world.battle_over), res.elapsed_time, res.winner_team,
			world.terrain.forest_zones.size(), min_observed_stamina, total_rallies, nan_count
		]
	)


# ------------------------------------------------------------------------------
# Test 7: Edge-Case Regressions (Ranged Pursuit, Siege Wall Rally, Partial Exit, AI Stalemate)
# ------------------------------------------------------------------------------
func _test_7_edge_case_regressions() -> void:
	print("\n--- Test 7: Edge-Case Regressions ---")
	# 7A: Ranged squad explicitly ordered to pursue a routing enemy must fire bolts
	var s_rp: BattleSetup = BattleSetup.new()
	s_rp.scene_params = _make_flat_params(104729, "temperate")
	s_rp.add_squad(0, "aurelia_crossbowman", 16, Vector2(0.0, 20.0), Vector2(0.0, -1.0), true, "loose")
	s_rp.add_squad(1, "greystone_sergeant", 16, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "line")
	s_rp.add_squad(1, "greystone_sergeant", 8, Vector2(60.0, -60.0), Vector2(0.0, 1.0), false, "line")
	var w_rp: BattleWorld = BattleWorld.new()
	w_rp.initialize(s_rp, _registry, false)
	var xbow: SquadSim = w_rp.squads[0]
	var rout_e: SquadSim = w_rp.squads[1]
	_force_rout(rout_e)
	rout_e.shattered = true
	var init_ammo: int = 0
	for s in xbow.soldiers:
		init_ammo += s.ammo
	xbow.issue_attack(rout_e.id, false, true)
	for _i in range(100):
		w_rp.step(DT)
	var end_ammo: int = 0
	for s in xbow.soldiers:
		end_ammo += s.ammo
	var bolts_fired: int = init_ammo - end_ammo

	# 7B: Siege solid curtain wall blocks pursuit suppression (defender on rampart rallies)
	var p_wall: BattleSceneParams = BattleSceneParams.create_siege_default(104729)
	var s_wall: BattleSetup = BattleSetup.new()
	s_wall.scene_params = p_wall
	s_wall.terrain_seed = p_wall.seed
	s_wall.add_squad(0, "aurelia_sergeant", 16, Vector2(-35.0, -11.0), Vector2(0.0, -1.0), true, "line")
	s_wall.add_squad(1, "greystone_sergeant", 16, Vector2(-35.0, -18.0), Vector2(0.0, 1.0), true, "line")
	s_wall.add_squad(1, "greystone_pikeman", 10, Vector2(0.0, -34.0), Vector2(0.0, 1.0), false, "line")
	var w_wall: BattleWorld = BattleWorld.new()
	w_wall.initialize(s_wall, _registry, false)
	var def_wall: SquadSim = w_wall.squads[1]
	_force_rout(def_wall)
	for _i in range(160):
		w_wall.step(DT)
	var wall_rallied: bool = (def_wall.rally_count == 1 and def_wall.order == SquadSim.Order.HOLD)

	# 7C: Partial map-exit before rally (BattleResult, has_ammo, get_commander_position)
	var s_pe: BattleSetup = BattleSetup.new()
	s_pe.scene_params = _make_flat_params(104729, "temperate")
	s_pe.add_squad(0, "aurelia_crossbowman", 16, Vector2(0.0, 35.0), Vector2(0.0, -1.0), true, "line")
	s_pe.add_squad(0, "aurelia_sergeant", 8, Vector2(15.0, 30.0), Vector2(0.0, -1.0), false, "line")
	s_pe.add_squad(1, "greystone_sergeant", 8, Vector2(0.0, -50.0), Vector2(0.0, 1.0), false, "line")
	var w_pe: BattleWorld = BattleWorld.new()
	w_pe.initialize(s_pe, _registry, false)
	var sq_pe: SquadSim = w_pe.squads[0]
	_force_rout(sq_pe)
	for i in range(16):
		if i < 6:
			sq_pe.soldiers[i].pos = Vector2(0.0, 76.0)
			sq_pe.soldiers[i].exited_map = true
			sq_pe.soldiers[i].ammo = 20
		else:
			sq_pe.soldiers[i].ammo = 0
	sq_pe.morale = 30.0
	sq_pe.refresh_cache()
	for _i in range(120):
		w_pe.step(DT)
		if sq_pe.order != SquadSim.Order.ROUTING:
			break
	var res_pe: BattleResult = w_pe.build_result()
	var sq_pe_res: Dictionary = res_pe.squad_results[0]
	var partial_exit_ok: bool = (
		sq_pe.rally_count == 1
		and sq_pe.get_alive_count() == 10
		and int(sq_pe_res["routed"]) == 6
		and int(sq_pe_res["survivors"]) == 16
		and not sq_pe.has_ammo()
		and absf(sq_pe.get_commander_position().y) < 70.0
	)

	# 7D: Previously stalemating AI-vs-AI river+forest skirmish (seed=202604) converges cleanly
	var p_ai: BattleSceneParams = BattleSceneParams.create_field_default(202604)
	p_ai.biome = "temperate"
	p_ai.forest_density = 0.45
	p_ai.has_river = true
	var w_ai: BattleWorld = BattleWorld.new()
	w_ai.initialize(BattleSetup.create_from_params(p_ai), _registry, true)
	w_ai.enable_ai_for_team(0, true)
	var ai_steps: int = 0
	while not w_ai.battle_over and ai_steps < 3600:
		w_ai.step(DT)
		ai_steps += 1
		w_ai.clear_visual_events()

	var ok: bool = (bolts_fired >= 12 and wall_rallied and partial_exit_ok and w_ai.battle_over)
	_record(
		"Test 7 (Edge-Case Regressions)",
		ok,
		"ranged_pursue_bolts=%d | siege_wall_rally=%s | partial_exit=%s | ai_202604=%s@%.1fs" % [
			bolts_fired, str(wall_rallied), str(partial_exit_ok), str(w_ai.battle_over), w_ai.elapsed_time
		]
	)


func _sum_hp(sq: SquadSim) -> float:
	var total: float = 0.0
	for s in sq.soldiers:
		if s.alive:
			total += s.hp
	return total
