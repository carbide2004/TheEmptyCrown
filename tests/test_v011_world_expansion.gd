extends SceneTree
## v0.11.0 Overworld & Worldbuilding Expansion Verification Suite.
## Verifies 480x350 geography, 102 settlements, 7 landmarks, 49 lords, 4 dignitaries,
## 20 town notables, 7 caravans, 16 companions (ally/rival), 8 bandit bosses,
## 12 pure-outlaw bandit templates, real mountain/river blocking + A* pass/bridge routing,
## 100% settlement connectivity, Crownlands & Whitegull neutral rules, save/load,
## and 20-day continental ecology & performance.

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=== v0.11.0 World Expansion Verification Suite ===")
	var reg: DataRegistry = DataRegistry.new()
	if not reg.load_all():
		print("[FAIL] DataRegistry failed to load")
		quit(1)
		return

	_test_world_data_counts_and_integrity(reg)
	_test_all_settlements_passable_and_connected(reg)
	_test_mountain_and_river_blocking_and_astar_detours(reg)
	_test_river_contact_and_movement(reg)
	_test_lord_replenishment_route(reg)
	_test_navigation_cache_config(reg)
	_test_crownlands_and_whitegull_neutral_rules(reg)
	_test_companion_relationships_and_save_load(reg)
	_test_twenty_day_continent_ecology_and_perf(reg)

	print("=== v0.11.0 Summary: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(cond: bool, label: String, detail: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s%s" % [label, (" — " + detail) if detail != "" else ""])
	else:
		_failed += 1
		print("[FAIL] %s%s" % [label, (" — " + detail) if detail != "" else ""])


func _test_world_data_counts_and_integrity(reg: DataRegistry) -> void:
	var t0: int = Time.get_ticks_msec()
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "测试领主", 4242, reg)
	var dt_ms: int = Time.get_ticks_msec() - t0
	print("  [perf] start_new_campaign (cold bake): %d ms" % dt_ms)

	var t1: int = Time.get_ticks_msec()
	var cw2: CampaignWorld = CampaignWorld.new()
	cw2.start_new_campaign("aurelia", "测试领主", 4242, reg)
	var dt_cached_ms: int = Time.get_ticks_msec() - t1
	print("  [perf] start_new_campaign (cached bake): %d ms" % dt_cached_ms)
	_check(dt_cached_ms < 500, "Baked terrain cache makes subsequent campaign starts fast", "%d ms" % dt_cached_ms)

	# Bounds & geography
	_check(absf(cw.terrain.half_x - 240.0) < 0.01 and absf(cw.terrain.half_z - 175.0) < 0.01,
		"Map dimensions 480x350", "half_x=%.1f half_z=%.1f" % [cw.terrain.half_x, cw.terrain.half_z])
	_check(cw.terrain.landmarks.size() == 7, "7 outdoor historical landmarks loaded",
		"count=%d" % cw.terrain.landmarks.size())
	_check(cw.terrain.bridges.size() >= 6, "Bridges/fords loaded", "count=%d" % cw.terrain.bridges.size())
	_check(cw.terrain.roads.size() >= 18, "Curved roads loaded", "count=%d" % cw.terrain.roads.size())

	# Factions
	var all_f: Array[String] = reg.get_all_faction_ids(true)
	var major_f: Array[String] = reg.get_all_faction_ids(false)
	_check(all_f.size() == 10 and major_f.size() == 6 and all_f.has("whitegull") and all_f.has("crownlands"),
		"10 total factions (6 major + crownlands/whitegull/mercenaries/outlaws)")

	# Settlements: 102 (20 towns, 31 castles, 51 villages)
	var n_town: int = 0
	var n_castle: int = 0
	var n_village: int = 0
	var n_notables: int = 0
	var faction_counts: Dictionary = {}
	var comp_map: Dictionary = {}
	for s in cw.settlements:
		faction_counts[s.faction_id] = int(faction_counts.get(s.faction_id, 0)) + 1
		if s.kind == "town":
			n_town += 1
			if not s.notable.is_empty():
				n_notables += 1
			for h in s.tavern_companions:
				comp_map[h.id] = h
		elif s.kind == "castle":
			n_castle += 1
		elif s.kind == "village":
			n_village += 1
	_check(cw.settlements.size() == 102 and n_town == 20 and n_castle == 31 and n_village == 51,
		"102 settlements (20T / 31C / 51V)", "total=%d T=%d C=%d V=%d" % [cw.settlements.size(), n_town, n_castle, n_village])
	_check(n_notables == 20, "All 20 towns have town notables", "notables=%d" % n_notables)
	_check(int(faction_counts.get("crownlands", 0)) == 5 and int(faction_counts.get("whitegull", 0)) == 1,
		"Crownlands (5) and Whitegull (1) settlements",
		"crownlands=%d whitegull=%d" % [int(faction_counts.get("crownlands", 0)), int(faction_counts.get("whitegull", 0))])

	# 49 Lords (8 per major kingdom + 1 Crownlands Halberdier Captain)
	var lord_by_fac: Dictionary = {}
	var has_anselm: bool = false
	for l in cw.lords:
		lord_by_fac[l.faction_id] = int(lord_by_fac.get(l.faction_id, 0)) + 1
		if l.id == "lord_crownlands_1" and l.restrict_to_home_realm:
			has_anselm = true
	var six_times_eight: bool = true
	for fid in major_f:
		if int(lord_by_fac.get(fid, 0)) != 8:
			six_times_eight = false
	_check(cw.lords.size() == 49 and six_times_eight and has_anselm,
		"49 field lords (8x6 kingdoms + Crownlands Captain Anselm)",
		"total=%d counts=%s" % [cw.lords.size(), str(lord_by_fac)])

	# 4 Neutral Dignitaries
	var caelis_dig: Array[Dictionary] = cw.get_settlement_dignitaries("caelis_capital")
	var wg_dig: Array[Dictionary] = cw.get_settlement_dignitaries("whitegull_port")
	_check(cw.neutral_dignitaries.size() == 4 and caelis_dig.size() == 3 and wg_dig.size() == 1,
		"4 neutral dignitaries (3 in Caelis, 1 in Whitegull)",
		"total=%d caelis=%d wg=%d" % [cw.neutral_dignitaries.size(), caelis_dig.size(), wg_dig.size()])

	# 7 Caravans
	var has_wg_caravan: bool = false
	var ash_caravan_ok: bool = false
	for c in cw.caravans:
		if c.id == "caravan_whitegull" and c.home_settlement_id == "whitegull_port":
			has_wg_caravan = true
		if c.id == "caravan_ashland" and c.home_settlement_id == "ashland_town_3":
			ash_caravan_ok = true
	_check(cw.caravans.size() == 7 and has_wg_caravan and ash_caravan_ok,
		"7 caravans including Whitegull & Ashland (千马集)", "count=%d" % cw.caravans.size())

	# 16 Companions with symmetric ally/rival
	var sym_ok: bool = true
	for hid_var in comp_map.keys():
		var hid: String = String(hid_var)
		var h: CampaignHero = comp_map[hid]
		if h.ally_id != "":
			if not comp_map.has(h.ally_id) or (comp_map[h.ally_id] as CampaignHero).ally_id != hid:
				sym_ok = false
		if h.rival_id != "":
			if not comp_map.has(h.rival_id) or (comp_map[h.rival_id] as CampaignHero).rival_id != hid:
				sym_ok = false
	_check(comp_map.size() == 16 and sym_ok,
		"16 tavern companions with symmetric ally/rival links", "count=%d" % comp_map.size())

	# 12 Pure-outlaw bandit templates & 8 bosses
	var all_outlaws: bool = true
	var checked_units: int = 0
	for tpl_var in cw.bandit_templates:
		var tpl: Dictionary = tpl_var as Dictionary
		var pool: Array = tpl.get("troop_pool", []) as Array
		if pool.is_empty():
			all_outlaws = false
		for comp_var in pool:
			var comp: Dictionary = comp_var as Dictionary
			var u: Dictionary = reg.get_unit(String(comp.get("unit_id", "")))
			checked_units += 1
			if u.is_empty() or String(u.get("faction", "")) != "outlaws":
				all_outlaws = false
	_check(cw.bandit_templates.size() == 12 and all_outlaws and checked_units >= 24 and cw.bandit_boss_templates.size() == 8,
		"12 pure-outlaw bandit templates & 8 regional bandit bosses",
		"templates=%d checked_units=%d bosses=%d" % [cw.bandit_templates.size(), checked_units, cw.bandit_boss_templates.size()])


func _test_all_settlements_passable_and_connected(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "连通测试", 101, reg)

	var unpassable: Array[String] = []
	var unreachable: Array[String] = []
	var anchor: CampaignSettlement = cw.get_settlement("caelis_capital")
	_check(anchor != null, "Anchor settlement caelis_capital exists")
	if anchor == null:
		return

	for s in cw.settlements:
		if not cw.terrain.is_passable(s.pos.x, s.pos.y):
			unpassable.append("%s(%s)" % [s.id, cw.terrain.get_block_reason(s.pos.x, s.pos.y)])
		if s.id == anchor.id:
			continue
		var path: Array[Vector2] = cw.terrain.find_path(anchor.pos, s.pos)
		if path.is_empty() or path[path.size() - 1].distance_to(s.pos) > 4.0:
			unreachable.append("%s@(%.1f,%.1f)" % [s.id, s.pos.x, s.pos.y])

	_check(unpassable.is_empty(), "All 102 settlements are on passable terrain",
		"blocked=%s" % str(unpassable))
	_check(unreachable.is_empty(), "All 102 settlements form 1 connected A* graph from Caelis",
		"unreachable=%d %s" % [unreachable.size(), str(unreachable)])

	# Verify all 7 landmarks have real distinct non-zero coordinates, are on land, and are reachable via A*
	var lm_bad: Array[String] = []
	var lm_seen_pos: Array[Vector2] = []
	for lm_var in cw.terrain.landmarks:
		var lm: Dictionary = lm_var as Dictionary
		var lid: String = String(lm.get("id", ""))
		var pos: Vector2 = lm.get("pos", Vector2.ZERO)
		var exp_pos: Vector2 = Vector2(float(lm.get("x", 0.0)), float(lm.get("z", 0.0)))
		if pos.length() < 5.0 or pos.distance_to(exp_pos) > 0.01 or cw.terrain.is_in_sea(pos.x, pos.y):
			lm_bad.append("%s(bad_pos=%s)" % [lid, str(pos)])
			continue
		for prev_p in lm_seen_pos:
			if prev_p.distance_to(pos) < 5.0:
				lm_bad.append("%s(dup_pos)" % lid)
		lm_seen_pos.append(pos)
		var snapped: Vector2 = cw.terrain.clamp_to_passable(pos)
		var path: Array[Vector2] = cw.terrain.find_path(anchor.pos, snapped)
		if path.is_empty() or path[path.size() - 1].distance_to(snapped) > 4.0:
			lm_bad.append("%s(unreachable)" % lid)
	_check(lm_bad.is_empty() and lm_seen_pos.size() == 7,
		"All 7 outdoor landmarks have distinct land coordinates & are reachable via A*",
		"ok=%d bad=%s" % [lm_seen_pos.size(), str(lm_bad)])


func _test_mountain_and_river_blocking_and_astar_detours(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "寻路测试", 202, reg)
	var ter: CampaignTerrain = cw.terrain

	# Case 1: Eastgate Wall mountain ridge blocks direct Caelis (-4, -6) -> Eastgate Camp (86, -4)
	var caelis: Vector2 = cw.get_settlement("caelis_capital").pos
	var eastgate: Vector2 = cw.get_settlement("ashland_keep_3").pos
	var direct_clear_1: bool = ter.is_segment_clear(caelis, eastgate)
	var path_1: Array[Vector2] = ter.find_path(caelis, eastgate)
	var segs_1_clear: bool = _verify_path_segments_clear(ter, caelis, path_1)
	_check(not direct_clear_1 and not path_1.is_empty() and path_1.size() >= 2 and segs_1_clear,
		"Eastgate Wall blocks straight line Caelis->Eastgate Camp; A* detours cleanly",
		"waypoints=%d direct_clear=%s segs_clear=%s" % [path_1.size(), str(direct_clear_1), str(segs_1_clear)])

	# Case 2: Sahr River major trunk blocks direct straight crossing between Redrock & Solari Oasis
	var redrock: Vector2 = cw.get_settlement("ashland_keep_2").pos
	var oasis: Vector2 = cw.get_settlement("solari_oasis").pos
	var direct_clear_2: bool = ter.is_segment_clear(redrock, oasis)
	var path_2: Array[Vector2] = ter.find_path(redrock, oasis)
	var segs_2_clear: bool = _verify_path_segments_clear(ter, redrock, path_2)
	_check(not direct_clear_2 and not path_2.is_empty() and segs_2_clear,
		"Sahr River blocks straight line Redrock->Solari Oasis; A* routes via bridge/ford",
		"waypoints=%d direct_clear=%s segs_clear=%s" % [path_2.size(), str(direct_clear_2), str(segs_2_clear)])

	# Case 3: Caelis River blocks direct unbridged crossing (river runs along x ≈ +1 at z=52)
	var a_caelis: Vector2 = Vector2(-24.0, 52.0)
	var b_caelis: Vector2 = Vector2(20.0, 52.0)
	var direct_clear_3: bool = ter.is_segment_clear(a_caelis, b_caelis)
	var path_3: Array[Vector2] = ter.find_path(a_caelis, b_caelis)
	var segs_3_clear: bool = _verify_path_segments_clear(ter, a_caelis, path_3)
	_check(not direct_clear_3 and not path_3.is_empty() and path_3.size() >= 2 and segs_3_clear,
		"Caelis River blocks unbridged straight crossing; A* routes over bridge",
		"waypoints=%d direct_clear=%s segs_clear=%s" % [path_3.size(), str(direct_clear_3), str(segs_3_clear)])

	# Case 4: Redridge blocks direct Oathstone (-42, 74) -> Whitesand (30, 88)
	var oathstone: Vector2 = cw.get_settlement("greystone_vil_4").pos
	var whitesand: Vector2 = cw.get_settlement("solari_vil_7").pos
	var direct_clear_4: bool = ter.is_segment_clear(oathstone, whitesand)
	var path_4: Array[Vector2] = ter.find_path(oathstone, whitesand)
	var segs_4_clear: bool = _verify_path_segments_clear(ter, oathstone, path_4)
	_check(not direct_clear_4 and not path_4.is_empty() and path_4.size() >= 2 and segs_4_clear,
		"Redridge blocks straight line Oathstone->Whitesand; A* routes through Saltpass/coast",
		"waypoints=%d direct_clear=%s segs_clear=%s" % [path_4.size(), str(direct_clear_4), str(segs_4_clear)])

	# Case 5: Dragonspine blocks direct Valgard (-64, -96) -> Frostmarch (12, -96); A* detours via Cragwatch Pass
	var val_w: Vector2 = Vector2(-64.0, -96.0)
	var fro_e: Vector2 = Vector2(12.0, -96.0)
	var direct_clear_5: bool = ter.is_segment_clear(val_w, fro_e)
	var path_5: Array[Vector2] = ter.find_path(val_w, fro_e)
	var segs_5_clear: bool = _verify_path_segments_clear(ter, val_w, path_5)
	_check(not direct_clear_5 and not path_5.is_empty() and path_5.size() >= 2 and segs_5_clear,
		"Dragonspine blocks straight line Valgard->Frostmarch; A* detours via mountain pass",
		"waypoints=%d direct_clear=%s segs_clear=%s" % [path_5.size(), str(direct_clear_5), str(segs_5_clear)])

	# Case 6: Frostbrook major river blocks unbridged straight crossing (40, -64) -> (54, -46);
	# road_frost_windpass crossing at (69.2, -77.0) is bridged by bridge_sledge_ford; frostmarch_vil_3 sits cleanly on NW bank.
	var fb_n: Vector2 = Vector2(40.0, -64.0)
	var fb_s: Vector2 = Vector2(54.0, -46.0)
	var direct_clear_6: bool = ter.is_segment_clear(fb_n, fb_s)
	var path_6: Array[Vector2] = ter.find_path(fb_n, fb_s)
	var segs_6_clear: bool = _verify_path_segments_clear(ter, fb_n, path_6)
	var fv3: CampaignSettlement = cw.get_settlement("frostmarch_vil_3")
	var fv3_dry: bool = fv3 != null and ter.get_major_river_distance(fv3.pos.x, fv3.pos.y) >= 5.0
	var sledge_open: bool = ter.is_passable(69.2, -77.0) and ter.is_near_bridge(69.2, -77.0)
	var north_bank_open: bool = ter.is_passable(-1.0, -16.0)
	_check(not direct_clear_6 and not path_6.is_empty() and path_6.size() >= 2 and segs_6_clear and fv3_dry and sledge_open and north_bank_open,
		"Frostbrook blocks unbridged crossing, Sledge Ford bridges road_frost_windpass, & Icebrook sits on dry bank",
		"waypoints=%d direct_clear=%s fv3_dry=%s sledge=%s north_bank=%s" % [
			path_6.size(), str(direct_clear_6), str(fv3_dry), str(sledge_open), str(north_bank_open)
		])

	# Case 6b: All 9 3D stone bridges sit directly over river crossings & face perpendicular to river in Godot +Y rotation
	var bad_bridges: Array[String] = []
	var riv_splines: Array[Dictionary] = ter.get_river_splines()
	for br in ter.bridges:
		var bid: String = String(br.get("id", ""))
		var bp: Vector2 = Vector2(float(br.get("x", 0.0)), float(br.get("z", 0.0)))
		var ang_rad: float = deg_to_rad(float(br.get("angle_deg", 0.0)))
		var deck_dir: Vector2 = Vector2(cos(ang_rad), -sin(ang_rad))
		var best_d: float = 9999.0
		var best_rdir: Vector2 = Vector2(1.0, 0.0)
		for rs in riv_splines:
			var rpts: PackedVector2Array = rs.get("pts", PackedVector2Array())
			for ri in range(rpts.size() - 1):
				var a: Vector2 = rpts[ri]
				var b: Vector2 = rpts[ri + 1]
				var seg: Vector2 = b - a
				var l2: float = seg.length_squared()
				if l2 < 0.0001:
					continue
				var t_proj: float = clampf((bp - a).dot(seg) / l2, 0.0, 1.0)
				var cp: Vector2 = a + seg * t_proj
				var d: float = bp.distance_to(cp)
				if d < best_d:
					best_d = d
					best_rdir = seg.normalized()
		var perp_err_deg: float = rad_to_deg(asin(clampf(absf(deck_dir.dot(best_rdir)), 0.0, 1.0)))
		if best_d > 1.5 or perp_err_deg > 15.0:
			bad_bridges.append("%s(d=%.2f,err=%.1fdeg)" % [bid, best_d, perp_err_deg])
	_check(bad_bridges.is_empty() and ter.bridges.size() == 9,
		"All 9 stone bridges sit over river crossings & span perpendicular to current in Godot +Y coords",
		"count=%d bad=%s" % [ter.bridges.size(), str(bad_bridges)])

	# Case 7: Order player move across obstacle populates A* nav_path; stale-waypoint pop & high-FPS micro-steps never abort early
	cw.player.pos = caelis
	cw.order_move_to(eastgate)
	_check(cw.player.nav_path.size() >= 2, "Player order_move_to populates A* nav_path",
		"waypoints=%d" % cw.player.nav_path.size())

	cw.player.pos = caelis
	cw.order_move_to(caelis + Vector2(-8.0, 0.0))
	cw.player.nav_path = [cw.player.pos + Vector2(-0.25, 0.0)]
	cw.player.target_pos = cw.player.pos + Vector2(-8.0, 0.0)
	cw.player.is_moving = true
	cw.step(1.0 / 60.0)
	var survived_stale_wp: bool = cw.player.is_moving and cw.player.pos.distance_to(caelis) > 0.05
	cw.time_speed = 0.25
	var p_hfps0: Vector2 = cw.player.pos
	for _hi in range(30):
		cw.step(1.0 / 300.0)
	var survived_hfps: bool = cw.player.is_moving and cw.player.pos.distance_to(p_hfps0) > 0.05
	cw.time_speed = 1.0
	_check(survived_stale_wp and survived_hfps,
		"Player A* movement survives stale-waypoint pop & 300Hz slow-speed frames without premature stop",
		"stale_wp=%s hfps=%s" % [str(survived_stale_wp), str(survived_hfps)])


func _verify_path_segments_clear(ter: CampaignTerrain, start_pos: Vector2, path: Array[Vector2]) -> bool:
	if path.is_empty():
		return false
	var prev: Vector2 = ter.clamp_to_passable(start_pos)
	for wp in path:
		if not ter.is_passable(wp.x, wp.y):
			return false
		if not ter.is_segment_clear(prev, wp):
			return false
		prev = wp
	return true


func _test_river_contact_and_movement(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "隔河测试", 4242, reg)
	var near_bank: Vector2 = Vector2(86.25, -97.75)
	var far_bank: Vector2 = Vector2(86.25, -94.75)
	var gap: float = near_bank.distance_to(far_bank)
	var route: Array[Vector2] = cw.terrain.find_path(near_bank, far_bank)
	var fixture_ok: bool = gap <= 3.0 and cw.terrain.is_blocked_by_major_river(86.25, -96.25) and not cw.terrain.is_segment_clear(near_bank, far_bank) and route.size() > 1 and _verify_path_segments_clear(cw.terrain, near_bank, route)
	_check(fixture_ok, "Opposite banks are within 3m and require an A* crossing")
	if not fixture_ok:
		return

	var bandit: CampaignParty = cw.bandits[0]
	cw.bandits = [bandit]
	cw.player.pos = near_bank
	cw.player.encounter_cooldown = 0.0
	bandit.pos = far_bank
	bandit.encounter_cooldown = 0.0
	cw._step_bandits(0.0)
	_check(cw.pending_encounter_bandit_id.is_empty(), "Bandit contact does not trigger across a blocked river cell")

	var lord: CampaignParty = cw.lords[0]
	lord.pos = far_bank
	var battle: OverworldBattle = cw.start_overworld_battle(lord, bandit)
	cw.order_join_overworld_battle(battle.id)
	var join_clear: bool = cw.pending_join_battle_id.is_empty() and cw.player.is_moving
	cw._step_overworld_battles(0.0)
	join_clear = join_clear and cw.pending_join_battle_id.is_empty()
	cw._step_player_movement(0.01)
	join_clear = join_clear and cw.pending_join_battle_id.is_empty()
	for _tick in range(80):
		if not cw.player.is_moving or not cw.pending_join_battle_id.is_empty():
			break
		cw._step_player_movement(0.1)
	_check(join_clear and cw.pending_join_battle_id == battle.id,
		"Assist stays pending until the player actually marches around the river", "final_pos=%s" % str(cw.player.pos))

	var slid: Vector2 = cw._move_with_terrain_slide(near_bank, near_bank.direction_to(far_bank), gap)
	var probe: CampaignParty = CampaignParty.new()
	probe.pos = near_bank
	probe.nav_path = [far_bank]
	probe.nav_repath_timer = 7.0
	cw._move_party_along_path(probe, far_bank, gap, 1.0, 0.1)
	_check(cw.terrain.is_segment_clear(near_bank, slid) and probe.pos.distance_to(far_bank) > 0.45,
		"A long step and its slide fallback cannot skip a blocked river cell", "slide=%s, route_step=%s" % [str(slid), str(probe.pos)])
	probe.pos = near_bank.lerp(far_bank, 0.5)
	cw._move_party_along_path(probe, far_bank, 0.25, 1.0, 0.1)
	_check(cw.terrain.is_passable(probe.pos.x, probe.pos.y) and probe.nav_path.is_empty() and is_zero_approx(probe.nav_repath_timer),
		"Party starting inside a blocked edge cell recovers and discards its old route")


func _test_lord_replenishment_route(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "补给路线测试", 4242, reg)
	var lord: CampaignParty = cw.get_lord("lord_aurelia_1")
	var home: CampaignSettlement = cw.get_settlement(lord.home_settlement_id)
	var other: CampaignSettlement = cw.get_settlement("aurelia_town_2")
	cw.lords = [lord]
	cw.bandits.clear()
	cw.bandit_templates = []
	cw.caravans.clear()
	lord.troops = [{"unit_id": "aurelia_levy", "count": 20, "wounded": 0, "xp": 0}]
	lord.target_troop_count = 20
	lord.inventory.clear()
	lord.food_partial_rations.clear()
	var origin: Vector2 = home.pos + Vector2(12.0, 0.0)
	var old_waypoint: Vector2 = origin + Vector2(19.0, 0.0)
	var turned_home: bool = true
	for state: String in ["patrol", "hunt"]:
		lord.pos = origin
		lord.ai_state = state
		lord.target_party_id = "former_bandit" if state == "hunt" else ""
		lord.target_settlement_id = ""
		lord.target_pos = old_waypoint
		lord.nav_path = [old_waypoint]
		lord.nav_repath_timer = 7.0
		cw._step_lords(0.25)
		turned_home = turned_home and lord.ai_state == "replenish" and lord.target_settlement_id == home.id and lord.target_party_id.is_empty() and not lord.nav_path.has(old_waypoint) and is_zero_approx(lord.nav_repath_timer) and lord.pos.distance_to(home.pos) < origin.distance_to(home.pos)
	_check(turned_home, "Out-of-food lord discards patrol and chase paths and walks toward the supply town immediately")

	# Being moved nearer to another valid town must not cancel an ongoing resupply trip.
	lord.pos = other.pos
	cw._process_daily_tick(1)
	for _tick in range(5):
		cw._step_lords(0.1)
	_check(lord.ai_state == "replenish" and lord.target_settlement_id == home.id and lord.target_pos == home.pos and is_zero_approx(lord.rest_timer_hours),
		"Daily maintenance and AI retain the supply town even when another town is closer", "target=%s" % lord.target_settlement_id)


func _test_navigation_cache_config(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "地形缓存测试", 4242, reg)
	var pads: Array[Vector2] = []
	for s in cw.settlements:
		pads.append(s.pos)
	var bounds: Dictionary = cw.campaign_data.get("map_bounds", {}) as Dictionary
	var terrain: CampaignTerrain = CampaignTerrain.new()
	terrain.configure(bounds, pads)
	var mountain: Vector2 = Vector2(66.25, -133.75)
	var was_blocked: bool = terrain.is_blocked_by_mountain(mountain.x, mountain.y)
	var nav_cfg: Dictionary = terrain.geo_data["navigation"] as Dictionary
	var old_threshold: float = float(nav_cfg["mountain_block_env"])
	nav_cfg["mountain_block_env"] = 10000.0
	terrain.configure(bounds, pads)
	var now_open: bool = terrain.is_passable(mountain.x, mountain.y)
	nav_cfg["mountain_block_env"] = old_threshold
	terrain.configure(bounds, pads)
	_check(was_blocked and now_open and terrain.is_blocked_by_mountain(mountain.x, mountain.y),
		"Reconfiguring with a new mountain threshold invalidates the terrain cache and restoring it restores the blocker")


func _test_crownlands_and_whitegull_neutral_rules(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "中立测试", 303, reg)

	# Caelis Capital: Crownlands halberdiers + mixed faction/merc tavern recruits
	var caelis: CampaignSettlement = cw.get_settlement("caelis_capital")
	var has_crown_unit: bool = false
	for o_var in caelis.tavern_mercenaries:
		var o: Dictionary = o_var as Dictionary
		var u: Dictionary = reg.get_unit(String(o.get("unit_id", "")))
		if String(u.get("faction", "")) == "crownlands":
			has_crown_unit = true
	_check(has_crown_unit and caelis.tavern_mercenaries.size() >= 3 and caelis.market_stock.size() >= 8,
		"Caelis Capital neutral hub has Crownlands guards, mixed tavern, rich market",
		"offers=%d stock=%d" % [caelis.tavern_mercenaries.size(), caelis.market_stock.size()])

	# Whitegull Free Port: 3 mercenaries + 1 northern port troop + neutral bounty + open market
	var wg: CampaignSettlement = cw.get_settlement("whitegull_port")
	var wg_merc_cnt: int = 0
	for o_var in wg.tavern_mercenaries:
		var o: Dictionary = o_var as Dictionary
		var u: Dictionary = reg.get_unit(String(o.get("unit_id", "")))
		if String(u.get("faction", "")) == "mercenaries":
			wg_merc_cnt += 1
	var bounty_res: Dictionary = cw.accept_town_bounty("whitegull_port")
	_check(wg_merc_cnt >= 3 and wg.tavern_mercenaries.size() >= 4 and wg.market_stock.size() >= 8 and bool(bounty_res.get("ok", false)),
		"Whitegull Free Port neutral hub has 3+ mercenary offers, mixed port recruits, rich market, and open outlaw bounty",
		"offers=%d mercs=%d stock=%d bounty_ok=%s" % [wg.tavern_mercenaries.size(), wg_merc_cnt, wg.market_stock.size(), str(bounty_res.get("ok", false))])

	# Crownlands village fair T3 recruit pricing (no 18g T3 exploit!)
	var cl_vil: CampaignSettlement = cw.get_settlement("crownlands_vil_1")
	_check(cl_vil != null and cl_vil.recruits_unit_id == "crownlands_guard" and cl_vil.recruit_cost >= 75 and cl_vil.recruits_max <= 12,
		"Crownlands village recruits T3 crownlands_guard at fair price (no exploit)",
		"unit=%s cost=%d max=%d" % [cl_vil.recruits_unit_id, cl_vil.recruit_cost, cl_vil.recruits_max])

	# Anselm restricted to Crownlands realm
	var anselm: CampaignParty = cw.get_lord("lord_crownlands_1")
	_check(anselm != null and anselm.restrict_to_home_realm, "Crownlands Captain Anselm has restrict_to_home_realm=true")
	if anselm != null:
		cw.waiting_in_camp = true
		for _i in range(400):
			cw.step(0.15)
		var dist_caelis: float = anselm.pos.distance_to(caelis.pos)
		_check(dist_caelis < 75.0, "Anselm stays patrolling Crownlands vicinity over several days",
			"dist_to_caelis=%.1f" % dist_caelis)


func _test_companion_relationships_and_save_load(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "同伴测试", 404, reg)
	cw.player.gold = 9999

	# Find a companion with both ally_id and rival_id and their settlement IDs
	var hero_town: Dictionary = {} # hero_id -> settlement_id
	var hero_obj: Dictionary = {} # hero_id -> CampaignHero
	for s in cw.settlements:
		for h in s.tavern_companions:
			hero_town[h.id] = s.id
			hero_obj[h.id] = h

	var ally_a: CampaignHero = null
	var ally_b: CampaignHero = null
	var rival_b: CampaignHero = null
	for hid_var in hero_obj.keys():
		var h: CampaignHero = hero_obj[hid_var]
		if h.ally_id != "" and h.rival_id != "" and hero_obj.has(h.ally_id) and hero_obj.has(h.rival_id):
			ally_a = h
			ally_b = hero_obj[h.ally_id]
			rival_b = hero_obj[h.rival_id]
			break
	_check(ally_a != null and ally_b != null and rival_b != null,
		"Found companion with both ally and rival",
		"%s (ally=%s rival=%s)" % [ally_a.name_zh if ally_a else "?", ally_b.name_zh if ally_b else "?", rival_b.name_zh if rival_b else "?"])

	if ally_a != null and ally_b != null and rival_b != null:
		var r1: Dictionary = cw.hire_tavern_companion(String(hero_town[ally_a.id]), ally_a.id)
		var r2: Dictionary = cw.hire_tavern_companion(String(hero_town[ally_b.id]), ally_b.id)
		var sum_ally: Dictionary = cw.player.get_companion_relationship_summary()
		var ally_cnt_1: int = (sum_ally.get("ally_pairs", []) as Array).size()
		_check(bool(r1.get("ok", false)) and bool(r2.get("ok", false)) and ally_cnt_1 == 1 and float(sum_ally.get("morale_delta", 0.0)) > 2.5,
			"Hiring ally pair grants positive morale delta", str(sum_ally))
		var r3: Dictionary = cw.hire_tavern_companion(String(hero_town[rival_b.id]), rival_b.id)
		var sum_both: Dictionary = cw.player.get_companion_relationship_summary()
		var ally_cnt_2: int = (sum_both.get("ally_pairs", []) as Array).size()
		var rival_cnt_2: int = (sum_both.get("rival_pairs", []) as Array).size()
		_check(bool(r3.get("ok", false)) and ally_cnt_2 == 1 and rival_cnt_2 == 1 and float(sum_both.get("morale_delta", 0.0)) < 0.0,
			"Adding rival triggers rival penalty (-3.5 vs +3.0 => -0.5)", str(sum_both))

	# Save / Load round-trip (schema_version = 4)
	var saved: Dictionary = cw.to_dict()
	_check(int(saved.get("schema_version", 0)) == CampaignWorld.CURRENT_SAVE_SCHEMA_VERSION,
		"Save emits schema_version=%d" % CampaignWorld.CURRENT_SAVE_SCHEMA_VERSION,
		"got=%d" % int(saved.get("schema_version", 0)))
	var cw2: CampaignWorld = CampaignWorld.new()
	var ok_load: bool = cw2.load_from_dict(saved, reg)
	_check(ok_load and cw2.settlements.size() == 102 and cw2.lords.size() == 49 and cw2.caravans.size() == 7,
		"Save/load preserves 102 settlements, 49 lords, 7 caravans")
	var comp_ok: bool = cw2.player.heroes.size() == cw.player.heroes.size() and cw2.neutral_dignitaries.size() == 4
	if cw2.player.heroes.size() >= 2 and cw.player.heroes.size() >= 2:
		comp_ok = comp_ok and cw2.player.heroes[1].ally_id == cw.player.heroes[1].ally_id
	_check(comp_ok, "Save/load preserves companions ally/rival metadata & dignitaries")

	# True v0.10.3 legacy save migration test (schema_version=3, 36 settlements at old 135x100 coords,
	# 12 lords, 6 caravans, renamed companions comp_roland & comp_temur with custom progress & role)
	var leg: Dictionary = saved.duplicate(true)
	leg["schema_version"] = 3
	leg.erase("map_half_x")
	leg.erase("map_half_z")
	# Keep only 36 old settlements (excluding crownlands/whitegull/new towns) at old 135x100 coords
	var leg_s: Array = []
	for sv in (leg["settlements"] as Array):
		var sd: Dictionary = sv as Dictionary
		var sid: String = String(sd.get("id", ""))
		if sid in ["aurelia_capital", "greystone_city", "valgard_harbor", "frostmarch_citadel", "ashland_ordu", "solari_oasis"]:
			sd["pos"] = [float((sd["pos"] as Array)[0]) * 0.55, float((sd["pos"] as Array)[1]) * 0.55]
			sd["notable"] = {}
			if sid == "aurelia_capital":
				(sd["market_stock"] as Dictionary)["grain"] = 33
			leg_s.append(sd)
	leg["settlements"] = leg_s
	var leg_lords: Array = (leg["lords"] as Array).slice(0, 12)
	(leg_lords[0] as Dictionary)["ai_state"] = "hunt"
	(leg_lords[0] as Dictionary)["target_party_id"] = "bandit_old_999"
	leg["lords"] = leg_lords
	var leg_cars: Array = []
	for cv_var in (leg["caravans"] as Array):
		var cd: Dictionary = cv_var as Dictionary
		if String(cd.get("id", "")) != "caravan_whitegull":
			if String(cd.get("id", "")) == "caravan_ashland":
				cd["home_settlement_id"] = "ashland_ordu"
			cd["preferred_goods"] = []
			leg_cars.append(cd)
	leg["caravans"] = leg_cars
	# Inject legacy hired comp_roland (Lv.5, scout role) & comp_temur (Lv.4) + stale movement targets into player party
	var leg_p: Dictionary = leg["player"] as Dictionary
	leg_p["pos"] = [-52.0, -2.0] # old 135x100 coords near old aurelia_capital
	leg_p["target_party_id"] = "bandit_old_1"
	leg_p["target_settlement_id"] = "aurelia_capital"
	var leg_heroes: Array = [(leg_p["heroes"] as Array)[0]]
	var roland_d: Dictionary = {
		"id": "comp_roland", "name_zh": "罗兰爵士", "title_zh": "流亡骑士", "faction_id": "aurelia",
		"role": "heavy_cavalry", "mounted": true, "sprite_unit_id": "aurelia_knight",
		"level": 5, "xp": 720, "alive": true, "hp_ratio": 1.0,
	}
	var temur_d: Dictionary = {
		"id": "comp_temur", "name_zh": "铁木尔", "title_zh": "草原斥候", "faction_id": "ashland",
		"role": "horse_archer", "mounted": true, "sprite_unit_id": "ashland_horse_archer",
		"level": 4, "xp": 410, "alive": true, "hp_ratio": 1.0,
	}
	leg_heroes.append(roland_d)
	leg_heroes.append(temur_d)
	leg_p["heroes"] = leg_heroes
	leg_p["party_roles"] = {"scout": "comp_roland", "quartermaster": "", "surgeon": "", "engineer": ""}
	leg_p["battle_heroes_pref"] = [String((leg_heroes[0] as Dictionary)["id"]), "comp_roland"]
	leg["player"] = leg_p

	var cw_mig: CampaignWorld = CampaignWorld.new()
	var ok_mig: bool = cw_mig.load_from_dict(leg, reg)
	var mig_aur: CampaignSettlement = cw_mig.get_settlement("aurelia_capital")
	var mig_gode: CampaignHero = cw_mig.player.get_hero("comp_godefroi")
	var mig_suhe: CampaignHero = cw_mig.player.get_hero("comp_sukhe")
	var mig_anselm: CampaignParty = cw_mig.get_lord("lord_crownlands_1")
	var mig_ash_c: CampaignParty = cw_mig.get_caravan("caravan_ashland")
	var mig_wg_c: CampaignParty = cw_mig.get_caravan("caravan_whitegull")
	var mig_targets_clean: bool = (
		cw_mig.player.target_party_id.is_empty()
		and cw_mig.player.target_settlement_id.is_empty()
		and cw_mig.lords[0].target_party_id.is_empty()
		and cw_mig.lords[0].ai_state == "patrol"
	)
	var all_comp_ids: Dictionary = {}
	for ph in cw_mig.player.heroes:
		if not ph.is_player:
			all_comp_ids[ph.id] = true
	for ms in cw_mig.settlements:
		for th in ms.tavern_companions:
			all_comp_ids[th.id] = true
	_check(
		ok_mig
		and cw_mig.settlements.size() == 102
		and cw_mig.lords.size() == 49
		and cw_mig.caravans.size() == 7
		and mig_aur != null and mig_aur.get_market_stock("grain") == 33 and not mig_aur.notable.is_empty()
		and cw_mig.terrain.is_passable(cw_mig.player.pos.x, cw_mig.player.pos.y)
		and mig_targets_clean
		and mig_anselm != null and mig_anselm.restrict_to_home_realm
		and mig_ash_c != null and mig_ash_c.home_settlement_id == "ashland_town_3" and not mig_ash_c.preferred_goods.is_empty()
		and mig_wg_c != null,
		"v0.10.3 legacy save migrates cleanly to 102 settlements, 49 lords, 7 caravans, cleared stale targets & passable 480x350 coords",
		"S=%d L=%d C=%d B=%d targets_clean=%s" % [cw_mig.settlements.size(), cw_mig.lords.size(), cw_mig.caravans.size(), cw_mig.bandits.size(), str(mig_targets_clean)]
	)
	_check(
		mig_gode != null and mig_gode.level == 5 and mig_gode.xp == 720 and mig_gode.ally_id == "comp_yusuf"
		and String(cw_mig.player.party_roles.get("scout", "")) == "comp_godefroi"
		and cw_mig.player.battle_heroes_pref.has("comp_godefroi")
		and mig_suhe != null and mig_suhe.level == 4 and mig_suhe.ally_id == "comp_astrid"
		and all_comp_ids.size() == 16 and not all_comp_ids.has("comp_roland") and not all_comp_ids.has("comp_temur")
		and (not cw_mig.is_tutorial_campaign) and cw_mig.get_bandit("tutorial_bandits") == null,
		"Legacy comp_roland/comp_temur migrate to comp_godefroi/comp_sukhe keeping Lv/XP/roles + all 16 unique companions",
		"total_unique_comps=%d scout=%s" % [all_comp_ids.size(), String(cw_mig.player.party_roles.get("scout", ""))]
	)

	# Legacy tutorial campaign save migration across coords_shifted (must re-seed tutorial_bandits near relocated player)
	var cw_tut_src: CampaignWorld = CampaignWorld.new()
	cw_tut_src.start_tutorial_campaign(reg)
	var tut_leg: Dictionary = cw_tut_src.to_dict()
	tut_leg["schema_version"] = 3
	tut_leg.erase("map_half_x")
	tut_leg.erase("map_half_z")
	tut_leg.erase("is_tutorial_campaign") # pre-v0.11.0 saves did not store this flag; detect via tutorial_bandits
	var tut_leg_s: Array = []
	for sv in (tut_leg["settlements"] as Array):
		var sd: Dictionary = sv as Dictionary
		if String(sd.get("id", "")) in ["aurelia_capital", "greystone_city", "valgard_harbor"]:
			sd["pos"] = [float((sd["pos"] as Array)[0]) * 0.55, float((sd["pos"] as Array)[1]) * 0.55]
			tut_leg_s.append(sd)
	tut_leg["settlements"] = tut_leg_s
	(tut_leg["player"] as Dictionary)["pos"] = [-52.0, -2.0]

	var cw_tut_mig: CampaignWorld = CampaignWorld.new()
	var ok_tut_mig: bool = cw_tut_mig.load_from_dict(tut_leg, reg)
	var mig_tb: CampaignParty = cw_tut_mig.get_bandit("tutorial_bandits")
	var tb_dist: float = mig_tb.pos.distance_to(cw_tut_mig.player.pos) if mig_tb != null else 999.0
	var caught_mig_tb: bool = false
	if mig_tb != null:
		cw_tut_mig.order_intercept_bandit("tutorial_bandits")
		for _step_i in range(180):
			cw_tut_mig.step(0.1)
			if cw_tut_mig.pending_encounter_bandit_id == "tutorial_bandits":
				caught_mig_tb = true
				break
	_check(
		ok_tut_mig and cw_tut_mig.is_tutorial_campaign
		and mig_tb != null and mig_tb.get_total_troops() == 10
		and cw_tut_mig.terrain.is_passable(mig_tb.pos.x, mig_tb.pos.y)
		and tb_dist >= 8.0 and tb_dist <= 24.0
		and caught_mig_tb,
		"Legacy tutorial save across coords_shifted preserves tutorial_bandits near relocated player (no soft-lock)",
		"is_tut=%s tb=%s dist=%.1f caught=%s" % [str(cw_tut_mig.is_tutorial_campaign), str(mig_tb != null), tb_dist, str(caught_mig_tb)]
	)

	# Explicit is_tutorial_campaign=true with empty bandits under coords_shifted also re-seeds tutorial_bandits
	var tut_leg_flag: Dictionary = tut_leg.duplicate(true)
	tut_leg_flag["is_tutorial_campaign"] = true
	tut_leg_flag["bandits"] = []
	var cw_tut_flag: CampaignWorld = CampaignWorld.new()
	var ok_tut_flag: bool = cw_tut_flag.load_from_dict(tut_leg_flag, reg)
	var flag_tb: CampaignParty = cw_tut_flag.get_bandit("tutorial_bandits")
	_check(
		ok_tut_flag and cw_tut_flag.is_tutorial_campaign and flag_tb != null and flag_tb.get_total_troops() == 10
		and cw_tut_flag.terrain.is_passable(flag_tb.pos.x, flag_tb.pos.y),
		"Legacy save with is_tutorial_campaign=true & empty bandits re-seeds tutorial_bandits across coords_shifted",
		"tb_troops=%d" % (flag_tb.get_total_troops() if flag_tb != null else 0)
	)

	# Loading a normal save into a previously tutorial CampaignWorld resets is_tutorial_campaign to false
	var ok_reset: bool = cw_tut_flag.load_from_dict(saved, reg)
	_check(
		ok_reset and (not cw_tut_flag.is_tutorial_campaign) and cw_tut_flag.get_bandit("tutorial_bandits") == null,
		"Loading normal save onto tutorial CampaignWorld cleanly resets is_tutorial_campaign=false"
	)

	# Legacy tutorial save whose scaled coords would hit an isolated Dragonspine mountain pocket (-21.3, -93.8)
	# must snap player onto connected continental terrain AND spawn an A*-reachable, active tutorial_bandits
	var tut_pocket: Dictionary = tut_leg.duplicate(true)
	(tut_pocket["player"] as Dictionary)["pos"] = [-12.0, -53.6] # >28 from old settlements -> scales to (-21.33, -93.8)
	for b_p_var in (tut_pocket["bandits"] as Array):
		if b_p_var is Dictionary and String((b_p_var as Dictionary).get("id", "")) == "tutorial_bandits":
			(b_p_var as Dictionary)["respawn_timer_hours"] = 12.0
			(b_p_var as Dictionary)["encounter_cooldown"] = 8.0
	var cw_pocket: CampaignWorld = CampaignWorld.new()
	var ok_pocket: bool = cw_pocket.load_from_dict(tut_pocket, reg)
	var pocket_tb: CampaignParty = cw_pocket.get_bandit("tutorial_bandits")
	var pocket_caelis_path: Array[Vector2] = cw_pocket.terrain.find_path(cw_pocket.player.pos, cw_pocket.get_settlement("caelis_capital").pos)
	var pocket_tb_path: Array[Vector2] = cw_pocket.terrain.find_path(cw_pocket.player.pos, pocket_tb.pos) if pocket_tb != null else []
	var caught_pocket_tb: bool = false
	if pocket_tb != null:
		cw_pocket.order_intercept_bandit("tutorial_bandits")
		for _pi in range(200):
			cw_pocket.step(0.1)
			if cw_pocket.pending_encounter_bandit_id == "tutorial_bandits":
				caught_pocket_tb = true
				break
	_check(
		ok_pocket and cw_pocket.is_tutorial_campaign
		and not pocket_caelis_path.is_empty()
		and pocket_tb != null and pocket_tb.is_active_on_map() and pocket_tb.encounter_cooldown <= 0.001
		and not pocket_tb_path.is_empty() and caught_pocket_tb,
		"Legacy tutorial save scaling into isolated mountain pocket snaps to connected land & spawns active reachable tutorial_bandits",
		"player=%s caelis_wps=%d tb_wps=%d active=%s caught=%s" % [
			str(cw_pocket.player.pos), pocket_caelis_path.size(), pocket_tb_path.size(),
			str(pocket_tb.is_active_on_map() if pocket_tb != null else false), str(caught_pocket_tb)
		]
	)


func _test_twenty_day_continent_ecology_and_perf(reg: DataRegistry) -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "生态测试", 505, reg)
	cw.player.pos = cw.get_settlement("aurelia_capital").pos
	cw.player.gold = 9999
	cw.waiting_in_camp = true
	cw.time_speed = 2.5

	var t0: int = Time.get_ticks_msec()
	var dt: float = 0.1
	var steps: int = 0
	var min_bandits: int = 999
	var sea_violations: int = 0
	var impassable_violations: int = 0

	while cw.get_current_day() <= 20 and steps < 5000:
		cw.player.encounter_cooldown = 10.0
		cw.pending_encounter_bandit_id = ""
		cw.pending_join_battle_id = ""
		cw.step(dt)
		steps += 1
		if steps % 40 == 0:
			if cw.bandits.size() < min_bandits:
				min_bandits = cw.bandits.size()
			for l in cw.lords:
				if l.get_total_troops() > 0:
					if cw.terrain.is_in_sea(l.pos.x, l.pos.y):
						sea_violations += 1
					if not cw.terrain.is_passable(l.pos.x, l.pos.y):
						impassable_violations += 1
			for c in cw.caravans:
				if c.get_total_troops() > 0:
					if cw.terrain.is_in_sea(c.pos.x, c.pos.y):
						sea_violations += 1
					if not cw.terrain.is_passable(c.pos.x, c.pos.y):
						impassable_violations += 1
			for b in cw.bandits:
				if b.get_total_troops() > 0:
					if cw.terrain.is_in_sea(b.pos.x, b.pos.y):
						sea_violations += 1
					if not cw.terrain.is_passable(b.pos.x, b.pos.y):
						impassable_violations += 1

	var elapsed_ms: int = Time.get_ticks_msec() - t0
	var total_trips: int = 0
	for c in cw.caravans:
		total_trips += c.caravan_trips_completed

	print("  [perf] True 20-day 110-party A* simulation (%d steps, day=%d): %d ms | bandits=%d (min=%d) | caravan_trips=%d | sea=%d impassable=%d" % [
		steps, cw.get_current_day(), elapsed_ms, cw.bandits.size(), min_bandits, total_trips, sea_violations, impassable_violations
	])
	_check(cw.get_current_day() >= 20, "Simulation actually reached Day 20+", "day=%d" % cw.get_current_day())
	_check(sea_violations == 0 and impassable_violations == 0,
		"Zero parties walked into sea, blocking mountains, rivers or lakes across 20-day simulation",
		"sea=%d impassable=%d" % [sea_violations, impassable_violations])
	_check(min_bandits >= 12 and cw.bandits.size() >= 15, "Bandit population remains healthy across 20 days",
		"min=%d end=%d" % [min_bandits, cw.bandits.size()])
	_check(total_trips >= 24, "7 caravans actively complete overland A* trade trips across 20 days",
		"total_trips=%d" % total_trips)
	# Budget raised 15s -> 25s (v0.12) -> 35s (v0.18.8): subsequent systems (sieges, armies,
	# village raids, garrison ticks, contextual hints) plus 16-worker parallel CI contention add
	# headless overhead on top of the 110-party A* simulation (~14s solo, ~25.5s under full CPU load).
	_check(elapsed_ms < 35000, "True 20-day simulation runs smoothly under headless budget", "%d ms" % elapsed_ms)
