extends SceneTree
## Headless Automated Verification Suite for Calardia v0.6.0:
## 1. Dedicated 6-faction sprite assets & zero cross-faction placeholder borrowing
## 2. Distinct curated default rosters (Field & Siege) for all 6 factions
## 3. Ashland horse archer fire-on-the-move & Cantabrian-circle kiting AI (+ 0-ammo fallback)
## 4. Valgard throwing axes (shield-breaking spinning volleys) & Solari javelins (anti-cav skirmish)
## 5. Desert biome (determinism, dune heightfield, sparse oases, sand/heat stamina, water exclusion)
## 6. Cross-faction 6-kingdom AI-vs-AI field skirmishes across Desert / Steppe / Snow / Highland
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path "e:\Workplace_Tanhaowen\calardia" --script res://tests/test_v060_factions.gd

const DT: float = 0.05

var _registry: DataRegistry
var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []


func _init() -> void:
	print("=========================================================================")
	print("  CALARDIA v0.6.0 6-FACTION, THROWN WEAPONS, HORSE ARCHER & DESERT SUITE ")
	print("=========================================================================")

	_registry = DataRegistry.new()
	if not _registry.load_all():
		printerr("[FATAL] Failed to load DataRegistry!")
		quit(1)
		return

	_test_1_dedicated_sprites_and_files()
	_test_2_distinct_six_faction_rosters()
	_test_3_horse_archer_fire_on_move_and_kiting()
	_test_4_throwing_axes_and_javelins()
	_test_5_desert_biome_mechanics()
	_test_6_all_six_factions_cross_matchups()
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
# Test 1: Dedicated 6-Faction Sprite Coverage & On-Disk Existence
# ------------------------------------------------------------------------------
func _test_1_dedicated_sprites_and_files() -> void:
	print("\n--- Test 1: Dedicated 6-Faction Sprites & On-Disk Validation ---")
	var required_new_sprites: Array[String] = [
		"res://assets/sprites/units/valgard_huscarl.png",
		"res://assets/sprites/units/valgard_archer.png",
		"res://assets/sprites/units/frostmarch_guard.png",
		"res://assets/sprites/units/frostmarch_marksman.png",
		"res://assets/sprites/units/frostmarch_knight.png",
		"res://assets/sprites/units/ashland_horse_archer.png",
		"res://assets/sprites/units/ashland_lancer.png",
		"res://assets/sprites/units/ashland_tribesman.png",
		"res://assets/sprites/units/solari_mamluke.png",
		"res://assets/sprites/units/solari_guard.png",
		"res://assets/sprites/units/solari_master_archer.png",
	]

	var missing_files: Array[String] = []
	for sp in required_new_sprites:
		if not FileAccess.file_exists(sp):
			missing_files.append(sp)

	var cross_faction_leaks: Array[String] = []
	var missing_unit_sprites: Array[String] = []
	for uid in _registry.get_all_unit_ids():
		var u: Dictionary = _registry.get_unit(uid)
		var fid: String = String(u.get("faction", ""))
		var spath: String = String(u.get("sprite_path", ""))
		if not FileAccess.file_exists(spath):
			missing_unit_sprites.append("%s -> %s" % [uid, spath])
		if fid in ["valgard", "frostmarch", "ashland", "solari"]:
			if not spath.get_file().begins_with(fid + "_"):
				cross_faction_leaks.append("%s (%s) uses %s" % [uid, fid, spath])

	var ok: bool = missing_files.is_empty() and missing_unit_sprites.is_empty() and cross_faction_leaks.is_empty()
	_record(
		"Test 1 (Dedicated 6-Faction Sprites)",
		ok,
		"new_sprites=%d/11, missing_unit_sprites=%d, cross_faction_leaks=%d" % [
			required_new_sprites.size() - missing_files.size(),
			missing_unit_sprites.size(),
			cross_faction_leaks.size(),
		]
	)


# ------------------------------------------------------------------------------
# Test 2: Distinct Curated Default Rosters for All 6 Factions (Field & Siege)
# ------------------------------------------------------------------------------
func _test_2_distinct_six_faction_rosters() -> void:
	print("\n--- Test 2: Distinct Curated Default Rosters (All 6 Factions) ---")
	var fids: Array[String] = _registry.get_all_faction_ids()
	var signatures: Dictionary = {}
	var errors: Array[String] = []

	for fid in fids:
		for is_siege in [false, true]:
			var roster: Array[Dictionary] = BattleSetup.create_default_faction_roster(_registry, fid, is_siege)
			if roster.size() < 5 or roster.size() > 6:
				errors.append("%s (siege=%s) bad squad count %d" % [fid, str(is_siege), roster.size()])
			var cmd_count: int = 0
			var ids_list: Array[String] = []
			var mounted_cnt: int = 0
			var thrown_cnt: int = 0
			var ha_cnt: int = 0
			for entry in roster:
				var uid: String = String(entry.get("unit_id", ""))
				var udef: Dictionary = _registry.get_unit(uid)
				if udef.is_empty() or String(udef.get("faction", "")) != fid:
					errors.append("%s invalid unit %s" % [fid, uid])
					continue
				ids_list.append(uid)
				if bool(entry.get("is_commander", false)):
					cmd_count += 1
				if bool(udef.get("mounted", false)):
					mounted_cnt += 1
				if int(udef.get("thrown_ammo", 0)) > 0:
					thrown_cnt += 1
				if String(udef.get("role", "")) == "horse_archer":
					ha_cnt += 1
			if cmd_count != 1:
				errors.append("%s (siege=%s) commander count=%d" % [fid, str(is_siege), cmd_count])
			if fid == "valgard" and mounted_cnt > 0:
				errors.append("valgard should have 0 mounted units")
			if fid == "valgard" and thrown_cnt < 3:
				errors.append("valgard should feature throwing-axe infantry")
			if fid == "solari" and thrown_cnt < 2:
				errors.append("solari should feature javelin infantry/skirmishers")
			if fid == "ashland" and not is_siege and (ha_cnt < 2 or mounted_cnt < 6):
				errors.append("ashland field roster should be full-mounted horse archers + lancers")
			if not is_siege:
				var sig: String = ",".join(ids_list)
				signatures[sig] = fid

	var ok: bool = (fids.size() == 6 and signatures.size() == 6 and errors.is_empty())
	_record(
		"Test 2 (6-Faction Default Rosters)",
		ok,
		"factions=%d, unique_field_rosters=%d, errors=%s" % [fids.size(), signatures.size(), str(errors)]
	)


# ------------------------------------------------------------------------------
# Test 3: Ashland Horse Archer Fire-on-Move, Skirmish Kiting AI & 0-Ammo Fallback
# ------------------------------------------------------------------------------
func _test_3_horse_archer_fire_on_move_and_kiting() -> void:
	print("\n--- Test 3: Ashland Horse Archer Fire-on-Move & Skirmish Kiting AI ---")
	# 3A: AI Horse Archers vs Advancing Foot Infantry (must fire while moving & kite, never suicidal charge!)
	var setup: BattleSetup = BattleSetup.new()
	setup.scene_params = _make_flat_params(104729, "steppe")
	setup.terrain_seed = 104729
	setup.team_factions = {0: "aurelia", 1: "ashland"}
	setup.add_squad(0, "aurelia_sergeant", 20, Vector2(0.0, 20.0), Vector2(0.0, -1.0), false, "line")
	setup.add_squad(1, "ashland_veteran_horse_archer", 14, Vector2(0.0, -10.0), Vector2(0.0, 1.0), false, "loose")

	var world: BattleWorld = BattleWorld.new()
	world.initialize(setup, _registry, true) # Team 1 controlled by BattleAI
	var inf_sq: SquadSim = world.squads[0]
	var ha_sq: SquadSim = world.squads[1]
	inf_sq.issue_attack(ha_sq.id, false)

	var init_ha_ammo: int = _sum_ammo(ha_sq)
	var init_inf_hp: float = _sum_hp(inf_sq)
	var moving_fire_samples: int = 0
	var melee_ticks_with_ammo: int = 0
	var total_samples: int = 0
	var dist_sum: float = 0.0
	var prev_proj_count: int = 0

	for _i in range(440): # 22s of live skirmishing
		world.step(DT)
		var new_proj: int = maxi(0, world.projectiles.size() - prev_proj_count)
		prev_proj_count = world.projectiles.size()
		if new_proj > 0 and ha_sq.get_average_speed() >= 3.0:
			moving_fire_samples += new_proj
		if ha_sq.has_ammo() and ha_sq.get_fighting_count() > 0 and inf_sq.get_fighting_count() > 0:
			total_samples += 1
			dist_sum += ha_sq.get_centroid().distance_to(inf_sq.get_centroid())
			if ha_sq.engaged_in_melee:
				melee_ticks_with_ammo += 1
		world.clear_visual_events()
		if world.battle_over:
			break

	var arrows_fired: int = init_ha_ammo - _sum_ammo(ha_sq)
	var dmg_dealt: float = init_inf_hp - _sum_hp(inf_sq)
	var avg_dist: float = dist_sum / float(maxi(1, total_samples))
	var ha_alive: int = ha_sq.get_alive_count()

	# 3B: Out-of-Ammo Fallback — Horse Archers with 0 ammo must switch to melee cavalry attack (no eternal kiting!)
	var s_empty: BattleSetup = BattleSetup.new()
	s_empty.scene_params = _make_flat_params(104729, "steppe")
	s_empty.team_factions = {0: "aurelia", 1: "ashland"}
	s_empty.add_squad(0, "aurelia_levy", 16, Vector2(0.0, 12.0), Vector2(0.0, -1.0), false, "line")
	s_empty.add_squad(1, "ashland_veteran_horse_archer", 14, Vector2(0.0, -12.0), Vector2(0.0, 1.0), false, "loose")
	var w_empty: BattleWorld = BattleWorld.new()
	w_empty.initialize(s_empty, _registry, true)
	for s in w_empty.squads[1].soldiers:
		s.ammo = 0
	w_empty.squads[0].issue_hold()
	var engaged_after_empty: bool = false
	for _i in range(220): # 11s
		w_empty.step(DT)
		if w_empty.squads[1].engaged_in_melee or w_empty.squads[1].order == SquadSim.Order.CHARGE:
			engaged_after_empty = true
		if w_empty.battle_over:
			break

	# 3C: Player ATTACK_SQUAD on Horse Archers with ammo keeps standoff skirmishing instead of charging into melee
	var s_plr: BattleSetup = BattleSetup.new()
	s_plr.scene_params = _make_flat_params(104729, "steppe")
	s_plr.team_factions = {0: "ashland", 1: "aurelia"}
	s_plr.add_squad(0, "ashland_horse_archer", 12, Vector2(0.0, 26.0), Vector2(0.0, -1.0), false, "loose")
	s_plr.add_squad(1, "aurelia_sergeant", 16, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "shield_wall")
	var w_plr: BattleWorld = BattleWorld.new()
	w_plr.initialize(s_plr, _registry, false)
	w_plr.squads[1].issue_hold()
	w_plr.squads[0].issue_attack(w_plr.squads[1].id, false)
	var plr_init_ammo: int = _sum_ammo(w_plr.squads[0])
	var plr_melee_ticks: int = 0
	for _i in range(200): # 10s
		w_plr.step(DT)
		if w_plr.squads[0].engaged_in_melee:
			plr_melee_ticks += 1
	var plr_shots: int = plr_init_ammo - _sum_ammo(w_plr.squads[0])

	var ok: bool = (
		arrows_fired >= 40
		and moving_fire_samples >= 15
		and avg_dist >= 15.0
		and melee_ticks_with_ammo <= 10
		and ha_alive >= 12
		and dmg_dealt >= 250.0
		and engaged_after_empty
		and plr_shots >= 25
		and plr_melee_ticks == 0
	)
	_record(
		"Test 3 (Horse Archer Skirmish & Kiting)",
		ok,
		"fired=%d (moving_ev=%d), avg_dist=%.1fm, melee_ticks=%d, ha_alive=%d/14, dmg=%.0f | 0ammo_chg=%s | plr_skirmish=%d shots (0 melee=%s)" % [
			arrows_fired, moving_fire_samples, avg_dist, melee_ticks_with_ammo, ha_alive, dmg_dealt,
			str(engaged_after_empty), plr_shots, str(plr_melee_ticks == 0)
		]
	)


# ------------------------------------------------------------------------------
# Test 4: Valgard Throwing Axes & Solari Javelins
# ------------------------------------------------------------------------------
func _test_4_throwing_axes_and_javelins() -> void:
	print("\n--- Test 4: Valgard Throwing Axes & Solari Javelins ---")
	# 4A: Valgard Huscarls hurl spinning throwing axes while advancing against shielded Greystone Sergeants
	var s_axe: BattleSetup = BattleSetup.new()
	s_axe.scene_params = _make_flat_params(104729, "temperate")
	s_axe.team_factions = {0: "valgard", 1: "greystone"}
	s_axe.add_squad(0, "valgard_huscarl", 20, Vector2(0.0, 17.0), Vector2(0.0, -1.0), false, "line")
	s_axe.add_squad(1, "greystone_sergeant", 20, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "shield_wall")

	var w_axe: BattleWorld = BattleWorld.new()
	w_axe.initialize(s_axe, _registry, false)
	var husc: SquadSim = w_axe.squads[0]
	var gsgt: SquadSim = w_axe.squads[1]
	gsgt.issue_hold()
	husc.issue_attack(gsgt.id, false)

	var init_axes: int = _sum_thrown(husc)
	var init_gsgt_hp: float = _sum_hp(gsgt)
	var saw_spinning_axe: bool = false
	var pre_melee_dmg: float = 0.0
	var melee_started: bool = false
	for _i in range(120): # 6s
		w_axe.step(DT)
		for p in w_axe.projectiles:
			if p.kind == "throwing_axe" and p.spin_rate > 5.0 and p.shield_pen >= 0.20:
				saw_spinning_axe = true
		if not melee_started and husc.engaged_in_melee:
			melee_started = true
			pre_melee_dmg = init_gsgt_hp - _sum_hp(gsgt)
		w_axe.clear_visual_events()

	var axes_thrown: int = init_axes - _sum_thrown(husc)
	if not melee_started:
		pre_melee_dmg = init_gsgt_hp - _sum_hp(gsgt)

	# 4B: Solari Guards & Skirmishers hurl anti-cavalry javelins at Aurelia Knights within range (<=23m)
	var s_jav: BattleSetup = BattleSetup.new()
	s_jav.scene_params = _make_flat_params(104729, "desert")
	s_jav.team_factions = {0: "solari", 1: "aurelia"}
	s_jav.add_squad(0, "solari_guard", 20, Vector2(-8.0, 20.0), Vector2(0.0, -1.0), false, "shield_wall")
	s_jav.add_squad(0, "solari_skirmisher", 16, Vector2(8.0, 20.0), Vector2(0.0, -1.0), false, "loose")
	s_jav.add_squad(1, "aurelia_knight", 12, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "wedge")

	var w_jav: BattleWorld = BattleWorld.new()
	w_jav.initialize(s_jav, _registry, false)
	var sguard: SquadSim = w_jav.squads[0]
	var sskirm: SquadSim = w_jav.squads[1]
	var knights: SquadSim = w_jav.squads[2]
	sguard.issue_hold()
	sskirm.issue_hold()
	knights.issue_hold()

	var init_jav_g: int = _sum_thrown(sguard)
	var init_jav_s: int = _sum_thrown(sskirm)
	var init_k_hp: float = _sum_hp(knights)
	var saw_javelin: bool = false
	for _i in range(160): # 8s volley at ~21.5m
		w_jav.step(DT)
		for p in w_jav.projectiles:
			if p.kind == "javelin" and p.anti_cavalry_mult >= 1.30 and p.shield_pen >= 0.14:
				saw_javelin = true
		w_jav.clear_visual_events()

	var javs_thrown_g: int = init_jav_g - _sum_thrown(sguard)
	var javs_thrown_s: int = init_jav_s - _sum_thrown(sskirm)
	var jav_dmg: float = init_k_hp - _sum_hp(knights)

	# 4C: Boundary Check — Out of range (45m away) must NOT waste thrown weapons
	var s_oor: BattleSetup = BattleSetup.new()
	s_oor.scene_params = _make_flat_params(104729, "temperate")
	s_oor.add_squad(0, "valgard_huscarl", 12, Vector2(0.0, 45.0), Vector2(0.0, -1.0), false, "line")
	s_oor.add_squad(1, "greystone_sergeant", 12, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "line")
	var w_oor: BattleWorld = BattleWorld.new()
	w_oor.initialize(s_oor, _registry, false)
	w_oor.squads[0].issue_hold()
	w_oor.squads[1].issue_hold()
	var oor_before: int = _sum_thrown(w_oor.squads[0])
	for _i in range(60):
		w_oor.step(DT)
	var oor_wasted: int = oor_before - _sum_thrown(w_oor.squads[0])

	var ok: bool = (
		axes_thrown >= 15
		and saw_spinning_axe
		and pre_melee_dmg >= 120.0
		and not husc.is_ranged()
		and javs_thrown_g >= 20
		and javs_thrown_s >= 20
		and saw_javelin
		and jav_dmg >= 400.0
		and oor_wasted == 0
	)
	_record(
		"Test 4 (Throwing Axes & Javelins)",
		ok,
		"axes=%d (spin=%s, pre_melee_dmg=%.0f) | javs=(guard:%d, skirm:%d, anti_cav=%s, dmg=%.0f) | oor_wasted=%d" % [
			axes_thrown, str(saw_spinning_axe), pre_melee_dmg,
			javs_thrown_g, javs_thrown_s, str(saw_javelin), jav_dmg, oor_wasted
		]
	)


# ------------------------------------------------------------------------------
# Test 5: Desert Biome Determinism, Dunes, Sparse Oases & Heat Stamina
# ------------------------------------------------------------------------------
func _test_5_desert_biome_mechanics() -> void:
	print("\n--- Test 5: Desert Biome Mechanics & Determinism ---")
	var p_des: BattleSceneParams = BattleSceneParams.create_field_default(551122)
	p_des.biome = "desert"
	p_des.ruggedness = 0.65
	p_des.forest_density = 0.65
	p_des.has_river = true

	var tf_a: TerrainHeightField = TerrainHeightField.new(p_des.seed, p_des)
	var tf_b: TerrainHeightField = TerrainHeightField.new(p_des.seed, p_des)

	var p_temp: BattleSceneParams = p_des.duplicate_params()
	p_temp.biome = "temperate"
	var tf_temp: TerrainHeightField = TerrainHeightField.new(p_temp.seed, p_temp)

	var det_ok: bool = true
	var distinct_from_temp: int = 0
	for ix in range(-50, 51, 20):
		for iz in range(-50, 51, 20):
			var ha: float = tf_a.get_height(float(ix), float(iz))
			var hb: float = tf_b.get_height(float(ix), float(iz))
			if absf(ha - hb) > 0.0001:
				det_ok = false
			if absf(ha - tf_temp.get_height(float(ix), float(iz))) > 0.15:
				distinct_from_temp += 1

	var rz: float = tf_a.river_center_z(0.0)
	var water_excl_desert: bool = (tf_a.is_in_water(0.0, rz) and not tf_a.is_in_desert(0.0, rz) and tf_a.is_in_desert(0.0, 35.0))
	var sparse_oasis_ok: bool = (tf_a.forest_zones.size() < tf_temp.forest_zones.size())

	# Compare heavy-armor march stamina in Desert vs Temperate
	var w_des: BattleWorld = _build_march_world("desert")
	var w_tmp: BattleWorld = _build_march_world("temperate")
	for _i in range(100): # 5s
		w_des.step(DT)
		w_tmp.step(DT)
	var des_stam: float = w_des.squads[0].get_average_stamina()
	var tmp_stam: float = w_tmp.squads[0].get_average_stamina()

	# Siege in desert initializes cleanly
	var p_siege: BattleSceneParams = BattleSceneParams.create_siege_default(551122)
	p_siege.biome = "desert"
	var w_siege: BattleWorld = BattleWorld.new()
	var siege_init_ok: bool = w_siege.initialize(
		BattleSetup.create_custom_battle(_registry, p_siege, "solari", [], "valgard", []),
		_registry,
		true
	)

	var ok: bool = (
		det_ok
		and distinct_from_temp >= 20
		and water_excl_desert
		and sparse_oasis_ok
		and des_stam < tmp_stam - 2.5
		and siege_init_ok
	)
	_record(
		"Test 5 (Desert Biome)",
		ok,
		"det=%s, dune_diff=%d/36, zones=%d<%d, water_excl=%s, stam=%.1f<%.1f, desert_siege=%s" % [
			str(det_ok), distinct_from_temp, tf_a.forest_zones.size(), tf_temp.forest_zones.size(),
			str(water_excl_desert), des_stam, tmp_stam, str(siege_init_ok)
		]
	)


func _build_march_world(biome_id: String) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.new()
	setup.scene_params = _make_flat_params(104729, biome_id)
	setup.terrain_seed = 104729
	setup.add_squad(0, "aurelia_knight", 8, Vector2(0.0, 40.0), Vector2(0.0, -1.0), false, "wedge")
	setup.add_squad(1, "greystone_sergeant", 8, Vector2(0.0, -58.0), Vector2(0.0, 1.0), false, "line")
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _registry, false)
	w.squads[0].issue_move(Vector2(0.0, -30.0), Vector2(0.0, -1.0))
	return w


# ------------------------------------------------------------------------------
# Test 6: All 6 Factions Cross-Matchup AI-vs-AI Skirmishes
# ------------------------------------------------------------------------------
func _test_6_all_six_factions_cross_matchups() -> void:
	print("\n--- Test 6: All 6 Factions Cross-Matchup AI-vs-AI Skirmishes ---")
	var matchups: Array[Array] = [
		["valgard", "frostmarch", "snow", 30101, false],
		["ashland", "solari", "desert", 30202, false],
		["solari", "aurelia", "desert", 30303, true],
		["valgard", "greystone", "highland", 30404, false],
		["ashland", "frostmarch", "steppe", 30505, false],
	]

	var all_ok: bool = true
	var summaries: Array[String] = []
	for m in matchups:
		var f0: String = String(m[0])
		var f1: String = String(m[1])
		var biome_id: String = String(m[2])
		var seed_v: int = int(m[3])
		var river_flag: bool = bool(m[4])

		var params: BattleSceneParams = BattleSceneParams.create_field_default(seed_v)
		params.biome = biome_id
		params.has_river = river_flag
		params.ruggedness = 0.55
		params.forest_density = 0.40

		var setup: BattleSetup = BattleSetup.create_custom_battle(_registry, params, f0, [], f1, [])
		var world: BattleWorld = BattleWorld.new()
		if not world.initialize(setup, _registry, true):
			all_ok = false
			summaries.append("%s vs %s: INIT FAIL" % [f0, f1])
			continue
		world.enable_ai_for_team(0, true)

		var nan_count: int = 0
		var steps: int = 0
		while not world.battle_over and steps < 3600:
			world.step(DT)
			steps += 1
			world.clear_visual_events()
			if steps % 20 == 0:
				for s in world.all_soldiers:
					if is_nan(s.pos.x) or is_nan(s.pos.y) or is_nan(s.hp) or is_nan(s.stamina):
						nan_count += 1

		var res: BattleResult = world.build_result()
		var win_fac: String = String(res.team_factions.get(res.winner_team, "draw"))
		var ok_m: bool = (world.battle_over and (res.winner_team == 0 or res.winner_team == 1) and nan_count == 0)
		if not ok_m:
			all_ok = false
		print("  [%s] %s vs %s (%s%s): winner=%s in %.1fs (T0_cas=%d, T1_cas=%d, nans=%d)" % [
			"OK" if ok_m else "FAIL",
			f0, f1, biome_id, "+river" if river_flag else "",
			win_fac, res.elapsed_time,
			int((res.team_totals[0] as Dictionary)["casualties"]),
			int((res.team_totals[1] as Dictionary)["casualties"]),
			nan_count
		])
		summaries.append("%s>%s(%.0fs)" % [win_fac, f1 if res.winner_team == 0 else f0, res.elapsed_time])

	_record("Test 6 (6-Faction Cross Matchups)", all_ok, ", ".join(summaries))


# ------------------------------------------------------------------------------
# Test 7: Edge-Case Regressions (HA Charge/Siege, Dual-Weapon Cadence, Siege Safety)
# ------------------------------------------------------------------------------
func _test_7_edge_case_regressions() -> void:
	print("\n--- Test 7: v0.6.0 Edge-Case Regressions ---")
	# 7A: Explicit CHARGE on horse archers with ammo must actually close into melee
	var s_chg: BattleSetup = BattleSetup.new()
	s_chg.scene_params = _make_flat_params(104729, "steppe")
	s_chg.team_factions = {0: "ashland", 1: "aurelia"}
	s_chg.add_squad(0, "ashland_veteran_horse_archer", 12, Vector2(0.0, 22.0), Vector2(0.0, -1.0), false, "wedge")
	s_chg.add_squad(1, "aurelia_crossbowman", 16, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "loose")
	var w_chg: BattleWorld = BattleWorld.new()
	w_chg.initialize(s_chg, _registry, false)
	w_chg.squads[1].issue_hold()
	w_chg.squads[0].issue_attack(w_chg.squads[1].id, true)
	var chg_engaged: bool = false
	for _i in range(120):
		w_chg.step(DT)
		if w_chg.squads[0].engaged_in_melee:
			chg_engaged = true
			break
		w_chg.clear_visual_events()

	# 7B: solari_skirmisher dual-weapon cadence (no simultaneous bow+javelin double-dip; resumes bow after javelins)
	var s_sk: BattleSetup = BattleSetup.new()
	s_sk.scene_params = _make_flat_params(104729, "desert")
	s_sk.team_factions = {0: "solari", 1: "greystone"}
	s_sk.add_squad(0, "solari_skirmisher", 16, Vector2(0.0, 18.0), Vector2(0.0, -1.0), false, "loose")
	s_sk.add_squad(1, "greystone_sergeant", 20, Vector2(0.0, 0.0), Vector2(0.0, 1.0), false, "shield_wall")
	var w_sk: BattleWorld = BattleWorld.new()
	w_sk.initialize(s_sk, _registry, false)
	w_sk.squads[0].issue_hold()
	w_sk.squads[1].issue_hold()
	var init_bow: int = _sum_ammo(w_sk.squads[0])
	var init_jav: int = _sum_thrown(w_sk.squads[0])
	for _i in range(60): # 3.0s: javelins only, no double-dip bow arrows
		w_sk.step(DT)
		w_sk.clear_visual_events()
	var jav_3s: int = init_jav - _sum_thrown(w_sk.squads[0])
	var bow_3s: int = init_bow - _sum_ammo(w_sk.squads[0])
	for _i in range(180): # +9.0s: exhaust 4 javelins and cleanly resume bow fire
		w_sk.step(DT)
		w_sk.clear_visual_events()
	var bow_12s: int = init_bow - _sum_ammo(w_sk.squads[0])
	var dual_cadence_ok: bool = (jav_3s >= 16 and bow_3s == 0 and bow_12s >= 16)

	# 7C: Siege deployment gives distinct positions to all Ashland mounted defenders
	var ps_dep: BattleSceneParams = BattleSceneParams.create_siege_default(402)
	ps_dep.biome = "desert"
	var setup_dep: BattleSetup = BattleSetup.create_custom_battle(_registry, ps_dep, "solari", [], "ashland", [])
	var seen_t1_pos: Dictionary = {}
	var dup_t1_spawns: int = 0
	for sp in setup_dep.squads:
		if int(sp["team"]) == 1:
			var p: Vector2 = sp["start_pos"] as Vector2
			var key: String = "%.1f,%.1f" % [p.x, p.y]
			if seen_t1_pos.has(key):
				dup_t1_spawns += 1
			seen_t1_pos[key] = true

	# 7D: Zero thrown weapons while climbing vertical siege ladders
	var ps_lad: BattleSceneParams = BattleSceneParams.create_siege_default(402)
	ps_lad.biome = "desert"
	var w_lad: BattleWorld = BattleWorld.new()
	w_lad.initialize(BattleSetup.create_custom_battle(_registry, ps_lad, "valgard", [], "solari", []), _registry, true)
	w_lad.enable_ai_for_team(0, true)
	var ladder_throws: int = 0
	for _i in range(600):
		var prev_p: int = w_lad.projectiles.size()
		w_lad.step(DT)
		if w_lad.projectiles.size() > prev_p:
			for pi in range(prev_p, w_lad.projectiles.size()):
				var pr: ProjectileSim = w_lad.projectiles[pi]
				if pr.kind == "throwing_axe" or pr.kind == "javelin":
					var src_s: SoldierSim = w_lad.soldier_by_id.get(pr.source_soldier_id, null) as SoldierSim
					if src_s != null and w_lad.siege_layout.is_climbing_ladder(src_s.pos):
						ladder_throws += 1
		w_lad.clear_visual_events()
		if w_lad.battle_over:
			break

	# 7E: 0-ammo mounted-only siege attackers collapse cleanly instead of soft-locking
	var s_st: BattleSetup = BattleSetup.new()
	s_st.scene_params = BattleSceneParams.create_siege_default(401)
	s_st.team_factions = {0: "ashland", 1: "greystone"}
	s_st.add_squad(0, "ashland_veteran_horse_archer", 16, Vector2(0.0, 12.0), Vector2(0.0, -1.0), true, "loose")
	s_st.add_squad(1, "greystone_sergeant", 20, Vector2(0.0, -28.0), Vector2(0.0, 1.0), true, "shield_wall")
	var w_st: BattleWorld = BattleWorld.new()
	w_st.initialize(s_st, _registry, true)
	w_st.enable_ai_for_team(0, true)
	for s in w_st.squads[0].soldiers:
		s.ammo = 0
	var st_steps: int = 0
	while not w_st.battle_over and st_steps < 900:
		w_st.step(DT)
		st_steps += 1
		w_st.clear_visual_events()
	var siege_no_stalemate: bool = (w_st.battle_over and w_st.winner_team == 1)

	# 7F: Player horse archer ATTACK_SQUAD in siege stays south of castle wall while firing
	var ps_sh: BattleSceneParams = BattleSceneParams.create_siege_default(401)
	var w_sh: BattleWorld = BattleWorld.new()
	w_sh.initialize(BattleSetup.create_custom_battle(_registry, ps_sh, "ashland", [], "greystone", []), _registry, false)
	var ha_sh: SquadSim = null
	var wall_sh: SquadSim = null
	for sq in w_sh.squads:
		if sq.team == 0 and sq.is_horse_archer() and ha_sh == null:
			ha_sh = sq
		if sq.team == 1 and sq.is_ranged() and wall_sh == null:
			wall_sh = sq
	ha_sh.issue_attack(wall_sh.id, false)
	var sh_init_ammo: int = _sum_ammo(ha_sh)
	var sh_min_z: float = 999.0
	for _i in range(180):
		w_sh.step(DT)
		sh_min_z = minf(sh_min_z, ha_sh.get_centroid().y)
		w_sh.clear_visual_events()
	var sh_shots: int = sh_init_ammo - _sum_ammo(ha_sh)
	var siege_ha_standoff_ok: bool = (sh_shots >= 30 and sh_min_z >= 0.0)

	var ok: bool = (
		chg_engaged
		and dual_cadence_ok
		and dup_t1_spawns == 0
		and ladder_throws == 0
		and siege_no_stalemate
		and siege_ha_standoff_ok
	)
	_record(
		"Test 7 (v0.6.0 Edge-Case Regressions)",
		ok,
		"ha_chg=%s | dual(3s=%dj+%db,12s=%db) | dup_spawns=%d | ladder_throws=%d | no_stalemate=%s@%.1fs | siege_ha(shots=%d,min_z=%.1f)" % [
			str(chg_engaged), jav_3s, bow_3s, bow_12s, dup_t1_spawns, ladder_throws,
			str(siege_no_stalemate), w_st.elapsed_time, sh_shots, sh_min_z
		]
	)


func _sum_hp(sq: SquadSim) -> float:
	var total: float = 0.0
	for s in sq.soldiers:
		if s.alive:
			total += s.hp
	return total


func _sum_ammo(sq: SquadSim) -> int:
	var total: int = 0
	for s in sq.soldiers:
		if s.alive:
			total += s.ammo
	return total


func _sum_thrown(sq: SquadSim) -> int:
	var total: int = 0
	for s in sq.soldiers:
		if s.alive:
			total += s.thrown_ammo
	return total
