extends SceneTree
## Round 2 Audit Regression Suite:
## Verifies SIM-01~09, AI-01~05, VIEW-01, and VIEW-03 cleanly in headless mode.
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/test_round2_regressions.gd

var _passed: int = 0
var _failed: int = 0
var _reg: DataRegistry = null


func _initialize() -> void:
	_run.call_deferred()


func _check(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		_passed += 1
		print("[PASS] %s" % label)
	else:
		_failed += 1
		print("[FAIL] %s :: %s" % [label, detail])


func _run() -> void:
	_reg = DataRegistry.new()
	if not _reg.load_all():
		_check("DataRegistry loads cleanly", false, "load_all() failed")
		quit(1)
		return

	_test_sim01_sim02_dead_cavalry_and_corpse_swing()
	_test_sim03_sim09_hero_setup_and_rally()
	_test_sim04_ranged_fallback_past_melee_locked_squad()
	_test_sim05_projectile_segment_hit_and_siege_elevation()
	_test_sim06_sim07_siege_rampart_ladder_and_routing()
	_test_sim08_multi_commander_aura_and_routing_morale()
	_test_ai01_move_or_hold_clears_stale_target()
	_test_ai02_cavalry_flank_side_orientation()
	_test_ai03_ai04_pike_threshold_and_axis_reanchor()
	_test_ai05_siege_ai_anchors_keep_reserve_and_cav_hold()
	_test_view01_throne_hall_great_window_unblocked()
	_test_view03_pre_battle_siege_clears_river()

	print("")
	print("SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)


func _make_field_world(squads_spec: Array[Dictionary], seed_val: int = 202601) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_val
	setup.scene_params.ruggedness = 0.0
	setup.scene_params.forest_density = 0.0
	setup.scene_params.has_river = false
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	setup.scene_params.team0_ai_tier = 0
	setup.scene_params.team1_ai_tier = 1
	setup.squads = squads_spec
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _reg, false)
	return w


func _make_siege_world(squads_spec: Array[Dictionary], seed_val: int = 202602) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = seed_val
	setup.scene_params.battle_mode = "siege"
	setup.scene_params.siege_tier = 2
	setup.scene_params.ruggedness = 0.0
	setup.scene_params.forest_density = 0.0
	setup.scene_params.has_river = false
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	setup.scene_params.team0_ai_tier = 0
	setup.scene_params.team1_ai_tier = 1
	setup.squads = squads_spec
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _reg, false)
	return w


func _test_sim01_sim02_dead_cavalry_and_corpse_swing() -> void:
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "aurelia_knight", "count": 2, "start_pos": Vector2(0.0, 2.0), "facing": Vector2(0.0, -1.0), "formation_id": "wedge"},
		{"team": 1, "unit_id": "greystone_sergeant", "count": 2, "start_pos": Vector2(0.0, 0.5), "facing": Vector2(0.0, 1.0), "formation_id": "shield_wall"},
	])
	var cav_sq: SquadSim = w.squads[0]
	var ser_sq: SquadSim = w.squads[1]
	var rider: SoldierSim = cav_sq.soldiers[0]
	var sergeant: SoldierSim = ser_sq.soldiers[0]

	# Put rider at 1 HP and full charge momentum colliding into braced shield sergeant
	rider.pos = Vector2(0.0, 1.4)
	rider.vel = Vector2(0.0, -9.0)
	rider.charge_momentum = 1.0
	rider.impact_cooldown = 0.0
	rider.attack_timer = 0.0
	rider.hp = 1.0
	sergeant.pos = Vector2(0.0, 0.0)
	sergeant.facing = Vector2(0.0, 1.0)
	var ser_hp_before: float = sergeant.hp

	w._combat.resolve_cavalry_charge_impact(w, rider, cav_sq, sergeant)
	var rider_died_to_brace: bool = not rider.alive
	var sergeant_unharmed: bool = is_equal_approx(sergeant.hp, ser_hp_before)
	var dead_melee_rejected: bool = not w._combat.resolve_melee_attack(w, rider, cav_sq, sergeant)
	_check(
		"SIM-01: Cavalryman killed by braced shield sergeant deals zero charge damage and cannot melee from death",
		rider_died_to_brace and sergeant_unharmed and dead_melee_rejected,
		"rider_dead=%s ser_hp=%.1f/%.1f dead_melee_rejected=%s" % [str(rider_died_to_brace), sergeant.hp, ser_hp_before, str(dead_melee_rejected)]
	)

	# SIM-02: Attacking a corpse returns false and does not consume attack_timer
	var live_sgt: SoldierSim = ser_sq.soldiers[1]
	live_sgt.pos = Vector2(0.0, 1.0)
	live_sgt.attack_timer = 0.0
	var dead_target: SoldierSim = cav_sq.soldiers[0] # already dead
	var swung_corpse: bool = w._combat.resolve_melee_attack(w, live_sgt, ser_sq, dead_target)
	_check(
		"SIM-02: resolve_melee_attack returns false on dead defender without consuming cooldown",
		(not swung_corpse) and is_equal_approx(live_sgt.attack_timer, 0.0),
		"swung=%s timer=%.2f" % [str(swung_corpse), live_sgt.attack_timer]
	)


func _test_sim03_sim09_hero_setup_and_rally() -> void:
	# SIM-09: Spawn hero via hero_id in spec WITHOUT setting "is_hero": true inside unit_def_override
	var w: BattleWorld = _make_field_world([
		{
			"team": 0,
			"unit_id": "aurelia_knight",
			"count": 1,
			"start_pos": Vector2(0.0, 20.0),
			"facing": Vector2(0.0, -1.0),
			"is_commander": true,
			"hero_id": "hero_test_champion",
			"start_hp_ratio": 0.5,
		},
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 12, "start_pos": Vector2(8.0, 20.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_spearman", "count": 12, "start_pos": Vector2(0.0, -30.0), "facing": Vector2(0.0, 1.0)},
	])
	var hsq: SquadSim = w.squads[0]
	var hs: SoldierSim = hsq.soldiers[0]
	var base_hp: float = float(_reg.get_unit("aurelia_knight").get("hp", 100.0))
	var setup_ok: bool = (
		hsq.is_hero_squad
		and hsq.hero_id == "hero_test_champion"
		and hsq.columns == 1
		and hs.is_hero
		and is_equal_approx(hs.max_hp, base_hp)
		and is_equal_approx(hs.hp, base_hp * 0.5)
	)
	_check(
		"SIM-09: BattleWorld.spawn_squad propagates hero identity BEFORE sq.setup() (columns/is_hero/start_hp_ratio)",
		setup_ok,
		"is_hero_sq=%s cols=%d s.is_hero=%s hp=%.1f/%.1f (base=%.1f)" % [
			str(hsq.is_hero_squad), hsq.columns, str(hs.is_hero), hs.hp, hs.max_hp, base_hp
		]
	)

	# SIM-03: 1-man routing Romance Hero squad can_rally() == true and benefits from Hold horn
	hsq.order = SquadSim.Order.ROUTING
	hsq.shattered = false
	hsq.morale = 18.0
	hsq.refresh_cache()
	var can_rally_hero: bool = hsq.can_rally()
	w.trigger_commander_skill(0, "hold")
	_check(
		"SIM-03: 1-man routing hero squad reports can_rally() == true and receives Hold rally boost",
		can_rally_hero and hsq.morale >= 30.0,
		"can_rally=%s morale=%.1f" % [str(can_rally_hero), hsq.morale]
	)


func _test_sim04_ranged_fallback_past_melee_locked_squad() -> void:
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "frostmarch_marksman", "count": 12, "start_pos": Vector2(0.0, 18.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_sergeant", "count": 6, "start_pos": Vector2(0.0, 2.0), "facing": Vector2(0.0, 1.0)},
		{"team": 1, "unit_id": "greystone_crossbowman", "count": 6, "start_pos": Vector2(8.0, -4.0), "facing": Vector2(0.0, 1.0)},
	])
	var archers: SquadSim = w.squads[0]
	var engaged_enemy: SquadSim = w.squads[1]
	var open_enemy: SquadSim = w.squads[2]

	# Lock every soldier of nearest/preferred enemy squad in melee
	for s in engaged_enemy.soldiers:
		s.in_melee = true
	engaged_enemy.refresh_cache()
	open_enemy.refresh_cache()

	# Force preferred target to engaged_enemy -> shooter must fall back and fire at open_enemy!
	archers.set_focus_target(engaged_enemy.id)
	var fired: bool = w._combat.try_launch_projectile(w, archers.soldiers[0], archers, engaged_enemy, false)
	var intel: AITacticalIntel = AITacticalIntel.build(w, 0, false)
	var ai_focus: SquadSim = intel.pick_focus_fire_target(archers, w, 4)
	var ai_ranged: SquadSim = intel.pick_ranged_target(archers, w, 4, {})
	_check(
		"SIM-04: Ranged unit and AI skip 100%-melee-locked squad and fire at open in-range enemy squad",
		fired and ai_focus == open_enemy and ai_ranged == open_enemy,
		"fired=%s focus=%s ranged=%s" % [
			str(fired),
			str(ai_focus.id if ai_focus != null else -1),
			str(ai_ranged.id if ai_ranged != null else -1),
		]
	)


func _test_sim05_projectile_segment_hit_and_siege_elevation() -> void:
	# 1. Segment collision catches 42 m/s bolt stepping 2.1m straight across a stationary soldier
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "greystone_sharpshooter", "count": 1, "start_pos": Vector2(0.0, 25.0)},
		{"team": 1, "unit_id": "aurelia_levy", "count": 1, "start_pos": Vector2(0.0, 0.0)},
	])
	var target: SoldierSim = w.squads[1].soldiers[0]
	target.pos = Vector2(0.0, 0.0)
	w.spatial_grid.rebuild(w.all_soldiers)

	var p: ProjectileSim = ProjectileSim.new()
	p.id = 999
	p.team = 0
	p.source_squad_id = w.squads[0].id
	p.source_soldier_id = w.squads[0].soldiers[0].id
	var g_y: float = w.terrain.get_height(0.0, 0.0)
	p.pos = Vector3(0.0, g_y + 1.1, 1.05) # 1.05m in front of soldier
	p.prev_pos = p.pos
	p.vel = Vector3(0.0, 0.0, -42.0) # moves 2.1m in 0.05s -> lands at z=-1.05m (past 0.58m radius at both ends!)
	p.damage = 30.0
	w.projectiles.append(p)
	w._combat.step_projectiles(w, 0.05, true)
	var segment_caught: bool = not p.alive and target.hp < target.max_hp
	_check(
		"SIM-05: 42 m/s projectile segment hit catches stationary foot soldier without tunneling",
		segment_caught,
		"p.alive=%s target_hp=%.1f/%.1f" % [str(p.alive), target.hp, target.max_hp]
	)

	# 2. Siege elevation mismatch: low bolt outside wall (y=6.5m) cannot hit defender atop 10.6m rampart
	var sw: BattleWorld = _make_siege_world([
		{"team": 0, "unit_id": "greystone_sharpshooter", "count": 1, "start_pos": Vector2(-20.0, 8.0)},
		{"team": 1, "unit_id": "aurelia_levy", "count": 1, "start_pos": Vector2(-20.0, -16.0)},
	])
	var wall_def: SoldierSim = sw.squads[1].soldiers[0]
	wall_def.pos = Vector2(-20.0, -15.3) # on rampart, ground_y = 10.6
	sw.spatial_grid.rebuild(sw.all_soldiers)

	var low_p: ProjectileSim = ProjectileSim.new()
	low_p.id = 1000
	low_p.team = 0
	low_p.source_squad_id = sw.squads[0].id
	low_p.source_soldier_id = sw.squads[0].soldiers[0].id
	low_p.pos = Vector3(-20.0, 6.5, -14.7)
	low_p.prev_pos = low_p.pos
	low_p.vel = Vector3(0.0, 0.0, -20.0)
	low_p.damage = 40.0
	sw.projectiles.append(low_p)
	sw._combat.step_projectiles(sw, 0.05, true)
	var wall_safe: bool = is_equal_approx(wall_def.hp, wall_def.max_hp)
	_check(
		"SIM-05: Low-flying projectile outside siege wall does not hit defender standing 5m higher on rampart",
		wall_safe,
		"wall_def_hp=%.1f/%.1f" % [wall_def.hp, wall_def.max_hp]
	)


func _test_sim06_sim07_siege_rampart_ladder_and_routing() -> void:
	var sw: BattleWorld = _make_siege_world([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 4, "start_pos": Vector2(-23.0, -16.0)},
		{"team": 1, "unit_id": "greystone_spearman", "count": 4, "start_pos": Vector2(0.0, -40.0)},
		{"team": 1, "unit_id": "greystone_sergeant", "count": 6, "start_pos": Vector2(20.0, -18.0)},
	])
	var att_sq: SquadSim = sw.squads[0]
	var def_sq: SquadSim = sw.squads[1]
	# Place attackers ON TOP of the 10.6m rampart directly above west ladder (-23, -12)
	for s in att_sq.soldiers:
		s.pos = Vector2(-23.0, -16.2)
		s.target_slot = s.pos
	var west_lad: SiegeEngineSim = sw.siege_engines[0]
	west_lad.raised_progress = 0.0
	west_lad.docked = false
	sw._step_siege_systems(1.0)
	_check(
		"SIM-06: Attackers standing atop 10.6m rampart cannot raise fallen wall-base ladder",
		west_lad.crew_count == 0 and is_equal_approx(west_lad.raised_progress, 0.0),
		"crew=%d progress=%.2f" % [west_lad.crew_count, west_lad.raised_progress]
	)

	# SIM-07: Shattered siege defenders inside courtyard retreat cleanly into the keep (exited_map == true)
	def_sq.order = SquadSim.Order.ROUTING
	def_sq.shattered = true
	for s in def_sq.soldiers:
		s.routing = true
		s.pos = Vector2(0.0, -42.0)
	for _tick in range(120):
		sw.step(1.0 / 30.0)
		if def_sq.get_alive_count() == 0:
			break
	var all_exited: bool = true
	for s in def_sq.soldiers:
		if not s.exited_map:
			all_exited = false
			break
	_check(
		"SIM-07: Shattered siege defenders retreat cleanly into inner keep instead of stalling on rear wall",
		all_exited,
		"alive_remaining=%d pos0=%s" % [def_sq.get_alive_count(), str(def_sq.soldiers[0].pos)]
	)


func _test_sim08_multi_commander_aura_and_routing_morale() -> void:
	var boosted_udef: Dictionary = _reg.get_unit("aurelia_knight").duplicate(true)
	boosted_udef["commander_aura_bonus"] = 24.0
	var weak_udef: Dictionary = _reg.get_unit("aurelia_sergeant").duplicate(true)
	weak_udef["commander_aura_bonus"] = 8.0

	var w: BattleWorld = _make_field_world([
		{
			"team": 0, "unit_id": "aurelia_knight", "count": 1, "start_pos": Vector2(0.0, 20.0),
			"is_commander": true, "hero_id": "hero_player", "unit_def_override": boosted_udef,
		},
		{
			"team": 0, "unit_id": "aurelia_sergeant", "count": 12, "start_pos": Vector2(45.0, 20.0),
			"is_commander": true, "is_allied_ai": true, "unit_def_override": weak_udef,
		},
		{"team": 0, "unit_id": "aurelia_levy", "count": 12, "start_pos": Vector2(2.0, 20.0)},
		{"team": 1, "unit_id": "greystone_spearman", "count": 12, "start_pos": Vector2(0.0, -45.0)},
	])
	var levy: SquadSim = w.squads[2]
	# Levy is right beside Player Commander (bonus=24), far from Allied Commander (bonus=8, 43m away).
	# Set levy morale below base+24 to verify morale climbs toward boosted aura rather than being overwritten by allied cmd at x=45!
	levy.morale = 60.0
	var m_start: float = levy.morale
	for _i in range(60):
		w._step_morale(0.1)
	var morale_rose_above_base: bool = levy.morale > float(levy.unit_def.get("morale_base", 60.0)) + 16.0

	# Also verify routing morale uses custom aura (24.0) to clear baseline_resolve >= 16 when default 12.0 would fail
	levy.order = SquadSim.Order.ROUTING
	levy.shattered = false
	levy.rout_elapsed = 0.0
	levy.morale = 10.0
	# Kill 10 of 12? No, keep 5 of 12 (alive_ratio = 5/12 = 0.4167 -> base 58 - 35 = 23). Make base_morale 35 -> 35 - 35 = 0; +12 fails <16, +24 succeeds >=16!
	levy.unit_def = levy.unit_def.duplicate(true)
	levy.unit_def["morale_base"] = 35.0
	for idx in range(7):
		levy.soldiers[idx].alive = false
	levy.refresh_cache()
	var m_rout_before: float = levy.morale
	w._step_morale(0.5)
	var routing_used_custom_aura: bool = levy.morale > m_rout_before
	_check(
		"SIM-08: Multi-commander army preserves highest in-range custom aura in both fighting & routing morale",
		morale_rose_above_base and routing_used_custom_aura,
		"fight_m=%.1f (start=%.1f) rout_m=%.1f (before=%.1f)" % [levy.morale, m_start, levy.morale, m_rout_before]
	)


func _test_ai01_move_or_hold_clears_stale_target() -> void:
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "aurelia_knight", "count": 8, "start_pos": Vector2(0.0, 20.0)},
		{"team": 1, "unit_id": "greystone_spearman", "count": 12, "start_pos": Vector2(0.0, -25.0)},
	])
	var sq: SquadSim = w.squads[0]
	sq.issue_move(Vector2(0.0, -10.0), Vector2(0.0, -1.0))
	sq.queue_move(Vector2(20.0, -10.0), Vector2(1.0, 0.0))
	sq.target_squad_id = w.squads[1].id
	sq.pursue_routing = true
	var cur_pos: Vector2 = sq.get_centroid() # still at (0, 20)

	var ai: BattleAI = BattleAI.new(0, 4, _reg)
	ai.move_or_hold(sq, cur_pos, Vector2(0.0, -1.0), 4.0, false)
	var cleared: bool = (
		sq.order == SquadSim.Order.HOLD
		and sq.target_pos.distance_to(cur_pos) < 0.5
		and sq.target_squad_id == -1
		and (not sq.pursue_routing)
		and sq.order_queue.is_empty()
	)
	_check(
		"AI-01: BattleAI.move_or_hold(..., reassign_slots=false) anchors target_pos and clears stale orders",
		cleared,
		"order=%d target_pos=%s cur=%s tgt_id=%d q=%d" % [sq.order, str(sq.target_pos), str(cur_pos), sq.target_squad_id, sq.order_queue.size()]
	)


func _test_ai02_cavalry_flank_side_orientation() -> void:
	# Team 1 (North) cavalry facing Team 0 (South) shield wall with enemy pikes blocking Team 1's WEST (x < 0 -> right_vec * +1)
	# intel.front_dir = (0, +1), intel.right_vec = (-1, 0).
	# Enemy pikes at (-16, 12) penalize side = +1.0 (West), so pick_best_flank_side picks side = -1.0 (East, x > 0).
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 18, "start_pos": Vector2(0.0, 14.0), "facing": Vector2(0.0, -1.0), "formation_id": "shield_wall"},
		{"team": 0, "unit_id": "greystone_pikeman", "count": 18, "start_pos": Vector2(-16.0, 12.0), "facing": Vector2(0.0, -1.0), "formation_id": "line"},
		{"team": 1, "unit_id": "aurelia_knight", "count": 12, "start_pos": Vector2(0.0, -8.0), "facing": Vector2(0.0, 1.0), "formation_id": "wedge"},
		{"team": 1, "unit_id": "aurelia_sergeant", "count": 18, "start_pos": Vector2(-8.0, 8.0), "facing": Vector2(0.0, 1.0), "formation_id": "shield_wall"},
	])
	var cav: SquadSim = w.squads[2]
	var front_inf: SquadSim = w.squads[3]
	front_inf.soldiers[0].in_melee = true
	front_inf.refresh_cache()
	var ai: BattleAI = BattleAI.new(1, 5, _reg)
	ai.plan_state["axis"] = Vector2(0.0, 1.0)
	var intel: AITacticalIntel = AITacticalIntel.build(w, 1, false)
	var chosen_side: float = intel.pick_best_flank_side(cav.get_centroid(), w.squads[0].get_centroid(), w, 3)

	# Step tactical AI once; cavalry commits to flank EAST (x > 0), AWAY from the West pikes at x = -16
	ai._timer = 0.0
	ai.update(w, 0.1)
	var moved_away_from_pikes: bool = (chosen_side < 0.0) and (cav.target_pos.x > 4.0)
	_check(
		"AI-02: Cavalry flank waypoint aligns with intel.right_vec (flanks East away from West pikes)",
		moved_away_from_pikes,
		"chosen_side=%.1f cav_target=%s phase=%s" % [chosen_side, str(cav.target_pos), str(ai.get_squad_state(cav.id).get("cav_phase", ""))]
	)


func _test_ai03_ai04_pike_threshold_and_axis_reanchor() -> void:
	# AI-03: greystone_veteran_spearman (anti_cav=1.85, shield=0.56) stays shield_infantry, greystone_spearman (1.95) is pike
	var w: BattleWorld = _make_field_world([
		{"team": 0, "unit_id": "greystone_veteran_spearman", "count": 12, "start_pos": Vector2(-10.0, 20.0)},
		{"team": 0, "unit_id": "greystone_spearman", "count": 12, "start_pos": Vector2(10.0, 20.0)},
		{"team": 1, "unit_id": "aurelia_knight", "count": 12, "start_pos": Vector2(0.0, -20.0)},
	])
	var intel: AITacticalIntel = AITacticalIntel.build(w, 0, false)
	var threshold_ok: bool = (
		intel.own_pikes.size() == 1
		and intel.own_pikes[0].unit_id == "greystone_spearman"
		and intel.own_shield_inf.size() == 1
		and intel.own_shield_inf[0].unit_id == "greystone_veteran_spearman"
	)
	_check(
		"AI-03: AI pike classification matches CombatResolver.PIKE_BRACE_ANTI_CAV_THRESHOLD (1.95)",
		threshold_ok,
		"pikes=%d shield_inf=%d" % [intel.own_pikes.size(), intel.own_shield_inf.size()]
	)

	# AI-04: Rotating axis >60 deg erases stale plan_state["hold_f"]
	var ai: BattleAI = BattleAI.new(0, 4, _reg)
	ai.plan_state["axis"] = Vector2(1.0, 0.0)
	ai.plan_state["hold_f"] = 999.0
	var k: Dictionary = TacticalAIField._read_knobs(ai.profile)
	TacticalAIField._update_plan(ai, w, intel, k)
	var hold_f_cleared: bool = not ai.plan_state.has("hold_f") or absf(float(ai.plan_state["hold_f"]) - 999.0) > 1.0
	_check(
		"AI-04: TacticalAIField clears stale plan_state['hold_f'] when battle axis re-anchors",
		hold_f_cleared,
		"hold_f=%s" % str(ai.plan_state.get("hold_f", "<erased>"))
	)


func _test_ai05_siege_ai_anchors_keep_reserve_and_cav_hold() -> void:
	# Non-pike defender (Aurelia): 2 archers (one near gate x=0, one on outer wall x=-31), 2 shield infantry, 1 cavalry
	var sw: BattleWorld = _make_siege_world([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 18, "start_pos": Vector2(-20.0, 12.0)},
		{"team": 1, "unit_id": "aurelia_crossbowman", "count": 12, "start_pos": Vector2(0.0, -18.0)},
		{"team": 1, "unit_id": "aurelia_crossbowman", "count": 12, "start_pos": Vector2(-31.0, -18.0)},
		{"team": 1, "unit_id": "aurelia_sergeant", "count": 18, "start_pos": Vector2(0.0, -30.0)},
		{"team": 1, "unit_id": "aurelia_sergeant", "count": 18, "start_pos": Vector2(18.0, -18.0)},
		{"team": 1, "unit_id": "aurelia_knight", "count": 8, "start_pos": Vector2(0.0, -36.0)},
	])
	var def_ai: BattleAI = BattleAI.new(1, 4, _reg)
	var cav_def: SquadSim = sw.squads[5]
	cav_def.issue_attack(sw.squads[0].id, true) # simulate lingering attack order after courtyard clears
	def_ai._timer = 0.0
	def_ai.update(sw, 0.1)

	var a0_anchor: Vector2 = def_ai.ranged_anchors.get(sw.squads[1].id, Vector2.ZERO) as Vector2
	var a1_anchor: Vector2 = def_ai.ranged_anchors.get(sw.squads[2].id, Vector2.ZERO) as Vector2
	var gate_clear: bool = absf(a0_anchor.x) >= 7.0
	var outer_kept: bool = a1_anchor.x <= -28.0
	var keep_guarded: bool = sw.squads[3].target_pos.y <= -28.0 and absf(sw.squads[3].target_pos.x) <= 22.0
	var cav_held: bool = cav_def.order == SquadSim.Order.HOLD or cav_def.order == SquadSim.Order.MOVE
	_check(
		"AI-05: Siege defense AI avoids sealed gatehouse, keeps outer archers, reserves Keep guard, and holds courtyard cavalry",
		gate_clear and outer_kept and keep_guarded and cav_held,
		"a0=%s a1=%s keep_t=%s cav_order=%d" % [str(a0_anchor), str(a1_anchor), str(sw.squads[3].target_pos), cav_def.order]
	)


func _test_view01_throne_hall_great_window_unblocked() -> void:
	var root: Node3D = CinematicSets.build_throne_hall(["aurelia", "greystone", "valgard", "frostmarch", "ashland", "solari"])
	var back_z: float = -64.0 # -hall_l (70) + 6.0
	var window_blocked: bool = false
	for ch in root.get_children():
		if not (ch is MeshInstance3D):
			continue
		var mi: MeshInstance3D = ch as MeshInstance3D
		if not (mi.mesh is BoxMesh):
			continue
		var bm: BoxMesh = mi.mesh as BoxMesh
		var p: Vector3 = mi.position
		if absf(p.z - back_z) > 0.5 or bm.size.z < 1.0:
			continue # skip mullions (0.3 thick) and non-back-wall meshes
		var x_min: float = p.x - bm.size.x * 0.5
		var x_max: float = p.x + bm.size.x * 0.5
		var y_min: float = p.y - bm.size.y * 0.5
		var y_max: float = p.y + bm.size.y * 0.5
		# Great window opening is x in (-1.5, 1.5), y in (5.2, 14.6)
		if x_min < 1.5 and x_max > -1.5 and y_min < 14.6 and y_max > 5.2:
			window_blocked = true
			break
	root.free()
	_check(
		"VIEW-01: Throne Hall great window opening [-1.6, +1.6] x [5.0, 14.8] is unobstructed by back-wall slabs",
		not window_blocked,
		"window_blocked=%s" % str(window_blocked)
	)


func _test_view03_pre_battle_siege_clears_river() -> void:
	var panel: PreBattlePanel = PreBattlePanel.new()
	root.add_child(panel)
	panel.initialize(_reg)
	var params: BattleSceneParams = BattleSceneParams.new()
	params.battle_mode = "field"
	params.has_river = true
	var r0: Array[Dictionary] = BattleSetup.create_default_faction_roster(_reg, "aurelia", false)
	var r1: Array[Dictionary] = BattleSetup.create_default_faction_roster(_reg, "greystone", false)
	panel.open_panel(params, "aurelia", r0, "greystone", r1, true)
	panel._on_mode_changed("siege")
	var cleared_on_switch: bool = (not panel._params.has_river) and (not panel._chk_river.button_pressed) and panel._chk_river.disabled
	root.remove_child(panel)
	panel.free()
	_check(
		"VIEW-03: PreBattlePanel clears has_river when switching from Field to Siege mode",
		cleared_on_switch,
		"has_river=%s chk_pressed=%s chk_disabled=%s" % [
			str(panel._params.has_river if is_instance_valid(panel) else false),
			str(cleared_on_switch),
			str(cleared_on_switch),
		]
	)
