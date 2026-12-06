extends SceneTree
## Headless verification for Player Custom Color, Battle Power Bar Team Colors,
## and Anti-Collision Faction Color Contrast Guarantee.

var _failed: int = 0


func _initialize() -> void:
	_test_palette_and_hex_helpers()
	_test_new_campaign_custom_color_and_roundtrip()
	_test_set_player_banner_color_free_and_king()
	_test_resolve_team_colors_and_anti_collision()
	_test_campaign_battle_launchers_propagate_player_color()
	print("Player colors summary: %d failed" % _failed)
	quit(0 if _failed == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		_failed += 1
		printerr("FAIL: ", label)


func _test_palette_and_hex_helpers() -> void:
	_check(BattleSetup.HERALDRY_PALETTE.size() >= 8, "Curated heraldry palette has at least 8 colors")
	var all_valid: bool = true
	for entry: Dictionary in BattleSetup.HERALDRY_PALETTE:
		var hex: String = String(entry.get("hex", ""))
		var name_zh: String = String(entry.get("name_zh", ""))
		if BattleSetup.normalize_color_hex(hex) != hex or name_zh.is_empty():
			all_valid = false
	_check(all_valid, "Every curated heraldry swatch has normalized #RRGGBB hex and Chinese name")
	_check(BattleSetup.normalize_color_hex("2e6899") == "#2E6899", "normalize_color_hex normalizes bare lowercase hex")
	_check(BattleSetup.normalize_color_hex("  #9e2a2b ") == "#9E2A2B", "normalize_color_hex trims and uppercases hex")
	_check(BattleSetup.normalize_color_hex("not_a_color") == "", "normalize_color_hex rejects invalid string")
	_check(BattleSetup.normalize_color_hex("#12345") == "", "normalize_color_hex rejects non-6-digit hex")
	_check(BattleSetup.get_heraldry_color_name_zh("#2E6899") == "皇家蓝", "get_heraldry_color_name_zh resolves curated name")
	_check(BattleSetup.get_heraldry_color_name_zh("#3F8587") == "#3F8587", "get_heraldry_color_name_zh falls back to hex for custom colors")


func _test_new_campaign_custom_color_and_roundtrip() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()

	# Backwards-compatible default (no player_color_hex)
	var cw_default: CampaignWorld = CampaignWorld.new()
	_check(cw_default.start_new_campaign("aurelia", "默认战团", 7101, reg), "start_new_campaign works with 4 args")
	var aurelia_sec: String = String(reg.get_faction("aurelia").get("secondary_color", "#D4A338"))
	_check(cw_default.player.color_hex == aurelia_sec, "Default start_new_campaign preserves origin faction secondary color")

	# Custom player_color_hex
	var cw: CampaignWorld = CampaignWorld.new()
	_check(cw.start_new_campaign("aurelia", "苍蓝骑士团", 7102, reg, "#2e6899"), "start_new_campaign accepts custom player_color_hex")
	_check(cw.player.color_hex == "#2E6899", "Custom player_color_hex is normalized and stored on player party")

	# JSON save/load round-trip
	var snap: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(loaded.load_from_dict(snap, reg) and loaded.player.color_hex == "#2E6899", "Custom player.color_hex survives save/load round-trip")


func _test_set_player_banner_color_free_and_king() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "碧绿自由团", 7201, reg, "#2E6899")

	# Spawn a player-owned free caravan
	var town: CampaignSettlement = cw.get_kingdom_capital("aurelia")
	var caravan: CampaignParty = CampaignParty.new()
	caravan.id = "caravan_player_color_test"
	caravan.kind = "caravan"
	caravan.owner = cw.player.id
	caravan.faction_id = cw.fief_economy.caravan_faction(cw)
	caravan.color_hex = cw.fief_economy.caravan_color(cw)
	caravan.pos = town.pos
	cw.caravans.append(caravan)
	_check(caravan.color_hex == "#2E6899", "Free player caravan inherits player banner color")

	# Reject invalid hex
	var bad_res: Dictionary = cw.set_player_banner_color("xyz")
	_check(not bool(bad_res.get("ok", true)) and cw.player.color_hex == "#2E6899", "set_player_banner_color rejects invalid hex without mutating state")

	# Change banner color while free
	var ok_free: Dictionary = cw.set_player_banner_color("#2D6E48")
	_check(bool(ok_free.get("ok", false)) and cw.player.color_hex == "#2D6E48" and caravan.color_hex == "#2D6E48",
		"set_player_banner_color updates free player party and owned caravans")

	# Found a kingdom and test set_player_banner_color as king
	cw.player.renown = 300
	cw.faction_relations["aurelia"] = 50
	cw.swear_vassal_oath("aurelia")
	var fort: CampaignSettlement = cw.get_settlement("frostmarch_keep_2")
	cw.transfer_settlement(fort.id, "aurelia", cw.player.id)
	var found_res: Dictionary = cw.crown.found(cw, "翠峰王国", Color("#2D6E48"))
	_check(bool(found_res.get("ok", false)) and cw.diplomacy.player_status == "king", "Kingdom founded for royal banner color test")

	# Grant a companion fief so we have a player-kingdom lord
	var comp: CampaignHero = CampaignHero.create_from_template(cw.companion_templates[0] as Dictionary)
	cw.player.heroes.append(comp)
	var grant_res: Dictionary = cw.crown.grant_companion_fief(cw, comp.id, fort.id)
	var vassal: CampaignParty = cw.get_lord("vassal_" + comp.id)
	_check(bool(grant_res.get("ok", false)) and vassal != null, "Companion lord created under player kingdom")

	# Change banner color as king
	var ok_king: Dictionary = cw.set_player_banner_color("#6B3C73")
	var realm_def: Dictionary = cw.registry.get_faction(CampaignCrown.REALM_ID)
	_check(
		bool(ok_king.get("ok", false))
		and cw.player.color_hex == "#6B3C73"
		and String(cw.crown.faction.get("primary_color", "")) == "#6B3C73"
		and String(realm_def.get("primary_color", "")) == "#6B3C73"
		and vassal.color_hex == "#6B3C73"
		and caravan.color_hex == "#6B3C73",
		"set_player_banner_color as king syncs player, crown faction, runtime registry, vassal lords, and caravans"
	)

	# Save/load as king preserves updated royal color
	var snap: Dictionary = JSON.parse_string(JSON.stringify(cw.to_dict())) as Dictionary
	var loaded: CampaignWorld = CampaignWorld.new()
	_check(
		loaded.load_from_dict(snap, reg)
		and loaded.player.color_hex == "#6B3C73"
		and String(loaded.registry.get_faction(CampaignCrown.REALM_ID).get("primary_color", "")) == "#6B3C73",
		"Updated king banner color survives save/load round-trip"
	)


func _test_resolve_team_colors_and_anti_collision() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()

	# 1. Distinct factions preserve original colors
	var setup_distinct: BattleSetup = BattleSetup.new()
	setup_distinct.team_factions = {0: "aurelia", 1: "greystone"}
	var res_distinct: Dictionary = BattleSetup.resolve_team_colors(reg, setup_distinct)
	var c0_d: Color = (res_distinct[0] as Dictionary)["primary"] as Color
	var c1_d: Color = (res_distinct[1] as Dictionary)["primary"] as Color
	_check(
		c0_d.is_equal_approx(Color.from_string("#9E2A2B", Color.RED))
		and c1_d.is_equal_approx(Color.from_string("#2D5A3D", Color.GREEN)),
		"Distinct factions preserve both primary colors untouched"
	)

	# 2. Custom Team 0 color with distinct Team 1 preserves both
	var setup_custom: BattleSetup = BattleSetup.new()
	setup_custom.team_factions = {0: "aurelia", 1: "greystone"}
	setup_custom.team_colors[0] = {"primary": "#2E6899", "secondary": BattleSetup.derive_secondary_hex("#2E6899")}
	var res_custom: Dictionary = BattleSetup.resolve_team_colors(reg, setup_custom)
	_check(
		((res_custom[0] as Dictionary)["primary"] as Color).is_equal_approx(Color.from_string("#2E6899", Color.BLUE))
		and ((res_custom[1] as Dictionary)["primary"] as Color).is_equal_approx(Color.from_string("#2D5A3D", Color.GREEN)),
		"Custom Team 0 color is respected alongside distinct Team 1"
	)

	# 3. Same-faction civil war across all 6 kingdoms triggers anti-collision while preserving Team 0
	var all_civil_ok: bool = true
	for fid: String in reg.get_all_faction_ids():
		var s_civ: BattleSetup = BattleSetup.new()
		s_civ.team_factions = {0: fid, 1: fid}
		var rc: Dictionary = BattleSetup.resolve_team_colors(reg, s_civ)
		var expected_0: Color = Color.from_string(String(reg.get_faction(fid)["primary_color"]), Color.WHITE)
		var p0: Color = (rc[0] as Dictionary)["primary"] as Color
		var p1: Color = (rc[1] as Dictionary)["primary"] as Color
		var dist: float = BattleSetup.color_perceptual_distance(p0, p1)
		if not p0.is_equal_approx(expected_0) or dist < BattleSetup.COLOR_CONTRAST_THRESHOLD:
			all_civil_ok = false
			printerr("  Civil war contrast failed for ", fid, " dist=", dist)
	_check(all_civil_ok, "All 6 same-faction civil wars preserve Team 0 and shift Team 1 above contrast threshold")

	# 4. Near-color collisions (player custom color close to enemy faction primary)
	var near_cases: Array[Array] = [
		["#9E2A2B", "aurelia"],   # Crimson vs Aurelia
		["#7B243B", "aurelia"],   # Burgundy vs Aurelia
		["#2E6899", "valgard"],   # Royal Azure vs Valgard Frost Blue
		["#2D6E48", "greystone"], # Emerald vs Greystone Forest Green
		["#6B3C73", "frostmarch"],# Imperial Plum vs Frostmarch Plum
		["#C96A2B", "solari"],    # Burnt Amber vs Solari Ochre
	]
	var all_near_ok: bool = true
	for pair: Array in near_cases:
		var p_hex: String = String(pair[0])
		var e_fid: String = String(pair[1])
		var s_near: BattleSetup = BattleSetup.new()
		s_near.team_factions = {0: "aurelia", 1: e_fid}
		s_near.team_colors[0] = {"primary": p_hex, "secondary": BattleSetup.derive_secondary_hex(p_hex)}
		var rn: Dictionary = BattleSetup.resolve_team_colors(reg, s_near)
		var p0: Color = (rn[0] as Dictionary)["primary"] as Color
		var p1: Color = (rn[1] as Dictionary)["primary"] as Color
		var dist: float = BattleSetup.color_perceptual_distance(p0, p1)
		if not p0.is_equal_approx(Color.from_string(p_hex, Color.WHITE)) or dist < BattleSetup.COLOR_CONTRAST_THRESHOLD:
			all_near_ok = false
			printerr("  Near-color contrast failed for ", p_hex, " vs ", e_fid, " dist=", dist)
	_check(all_near_ok, "Near-color custom player banners preserve Team 0 and shift Team 1 to high contrast")

	# 5. Identical custom color where Team 1 secondary also collides falls back cleanly to curated high-contrast list
	var s_both: BattleSetup = BattleSetup.new()
	s_both.team_factions = {0: "greystone", 1: "greystone"}
	s_both.team_colors[0] = {"primary": "#4B5666", "secondary": "#4B5666"}
	s_both.team_colors[1] = {"primary": "#4B5666", "secondary": "#4A525A"}
	var r_both: Dictionary = BattleSetup.resolve_team_colors(reg, s_both)
	var b0: Color = (r_both[0] as Dictionary)["primary"] as Color
	var b1: Color = (r_both[1] as Dictionary)["primary"] as Color
	_check(
		b0.is_equal_approx(Color.from_string("#4B5666", Color.GRAY))
		and BattleSetup.color_perceptual_distance(b0, b1) >= BattleSetup.COLOR_CONTRAST_THRESHOLD,
		"Fallback high-contrast list resolves collisions even when Team 1 secondary is also too similar"
	)


func _test_campaign_battle_launchers_propagate_player_color() -> void:
	var reg: DataRegistry = DataRegistry.new()
	reg.load_all()
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "海青战团", 7301, reg, "#2F7A78")

	# 1. prepare_encounter_battle
	var foe: CampaignParty = cw.bandits[0]
	foe.pos = cw.player.pos + Vector2(1.0, 0.0)
	cw.pending_encounter_bandit_id = foe.id
	var enc_setup: BattleSetup = cw.prepare_encounter_battle(foe.id, cw.player.battle_groups_pref)
	_check(
		enc_setup != null
		and enc_setup.team_colors.has(0)
		and String((enc_setup.team_colors[0] as Dictionary).get("primary", "")) == "#2F7A78",
		"prepare_encounter_battle propagates player.color_hex into BattleSetup.team_colors[0]"
	)
	cw.active_battle_context.clear()
	cw.pending_encounter_bandit_id = ""

	# 2. prepare_join_battle
	var ally_lord: CampaignParty = null
	var enemy_lord: CampaignParty = null
	for l: CampaignParty in cw.lords:
		if l.faction_id == "aurelia" and ally_lord == null:
			ally_lord = l
		elif l.faction_id == "greystone" and enemy_lord == null:
			enemy_lord = l
	if ally_lord != null and enemy_lord != null:
		ally_lord.pos = cw.player.pos + Vector2(1.5, 0.0)
		enemy_lord.pos = cw.player.pos + Vector2(2.0, 0.0)
		var ob: OverworldBattle = OverworldBattle.new()
		ob.id = "ob_color_test"
		ob.pos = ally_lord.pos
		ob.side_a_ids = [ally_lord.id]
		ob.side_b_ids = [enemy_lord.id]
		ally_lord.active_battle_id = ob.id
		enemy_lord.active_battle_id = ob.id
		cw.overworld_battles.append(ob)
		cw.pending_join_battle_id = ob.id
		cw.join_side_override = "a"
		var join_setup: BattleSetup = cw.prepare_join_battle(ob.id, cw.player.battle_groups_pref)
		_check(
			join_setup != null
			and join_setup.team_colors.has(0)
			and String((join_setup.team_colors[0] as Dictionary).get("primary", "")) == "#2F7A78",
			"prepare_join_battle propagates player.color_hex into BattleSetup.team_colors[0]"
		)
		cw.active_battle_context.clear()
		cw.pending_join_battle_id = ""
		cw.join_side_override = ""
		ally_lord.active_battle_id = ""
		enemy_lord.active_battle_id = ""
		cw.overworld_battles.erase(ob)
	else:
		_check(false, "Could not locate lords for prepare_join_battle test")

	# 3. prepare_siege_assault (CampaignSieges.prepare_assault)
	cw.player.add_troops("aurelia_levy", 25)
	cw.diplomacy.set_status("vassal", "aurelia", cw.get_current_day())
	var target_fort: CampaignSettlement = cw.get_kingdom_capital("frostmarch")
	if target_fort != null:
		cw.diplomacy.declare_war("aurelia", target_fort.faction_id, cw.get_current_day(), "旗帜色测试")
		cw.player.pos = target_fort.pos
		cw.lords.clear()
		var start_siege: Dictionary = cw.sieges.start(cw, target_fort.id)
		var siege_id: String = String(start_siege.get("siege_id", ""))
		if not siege_id.is_empty():
			var s_dict: Dictionary = cw.sieges.get_by_id(siege_id)
			s_dict["prep_progress"] = float(s_dict.get("prep_hours", 24.0))
			s_dict["state"] = "assault_ready"
			var siege_setup: BattleSetup = cw.prepare_siege_assault(siege_id)
			_check(
				siege_setup != null
				and siege_setup.team_colors.has(0)
				and String((siege_setup.team_colors[0] as Dictionary).get("primary", "")) == "#2F7A78",
				"CampaignSieges.prepare_assault propagates player.color_hex into BattleSetup.team_colors[0]"
			)
		else:
			_check(false, "Could not start player siege for prepare_assault test: " + str(start_siege))
	else:
		_check(false, "Could not locate enemy castle for prepare_assault test")
