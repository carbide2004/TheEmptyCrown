extends SceneTree
## Battle withdrawal anti-exploit (Bannerlord-style): you cannot walk off the field while in contact, and
## withdrawing does not end the map encounter -- a pursuing enemy must be fought or bought off with a rearguard.
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --path . -s res://tests/test_battle_withdraw.gd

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
		_check("DataRegistry loads", false)
		quit(1)
		return
	_test_sim_withdraw_gate()
	_test_withdraw_keeps_encounter()
	_test_weak_enemy_lets_you_go()
	_test_helpless_after_withdraw()
	print("")
	print("SUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)


func _field(squads_spec: Array[Dictionary]) -> BattleWorld:
	var setup: BattleSetup = BattleSetup.new()
	setup.terrain_seed = 777
	setup.scene_params.ruggedness = 0.0
	setup.scene_params.forest_density = 0.0
	setup.scene_params.has_river = false
	setup.team_factions = {0: "aurelia", 1: "greystone"}
	setup.squads = squads_spec
	var w: BattleWorld = BattleWorld.new()
	w.initialize(setup, _reg, false)
	for sq in w.squads:
		sq.refresh_cache()
	return w


func _test_sim_withdraw_gate() -> void:
	var far: BattleWorld = _field([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 8, "start_pos": Vector2(0.0, 40.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 8, "start_pos": Vector2(0.0, -40.0), "facing": Vector2(0.0, 1.0)},
	])
	_check("Withdrawal allowed while the armies are apart", far.get_withdraw_block_reason(0).is_empty(), far.get_withdraw_block_reason(0))
	var near: BattleWorld = _field([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 8, "start_pos": Vector2(0.0, 4.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 8, "start_pos": Vector2(0.0, -4.0), "facing": Vector2(0.0, 1.0)},
	])
	_check("Withdrawal blocked with the enemy within reach", not near.get_withdraw_block_reason(0).is_empty())
	near.squads[1].rout_triggered = true
	near.squads[1].order = SquadSim.Order.ROUTING
	_check("A routing enemy does not pin the player down", near.get_withdraw_block_reason(0).is_empty())
	var melee: BattleWorld = _field([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 8, "start_pos": Vector2(0.0, 40.0), "facing": Vector2(0.0, -1.0)},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 8, "start_pos": Vector2(0.0, -40.0), "facing": Vector2(0.0, 1.0)},
	])
	melee.squads[0].engaged_in_melee = true
	_check("Withdrawal blocked while in melee", not melee.get_withdraw_block_reason(0).is_empty())
	var ally: BattleWorld = _field([
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 8, "start_pos": Vector2(0.0, 40.0), "facing": Vector2(0.0, -1.0)},
		{"team": 0, "unit_id": "aurelia_sergeant", "count": 8, "start_pos": Vector2(0.0, -36.0), "facing": Vector2(0.0, -1.0), "is_allied_ai": true},
		{"team": 1, "unit_id": "greystone_pikeman", "count": 8, "start_pos": Vector2(0.0, -40.0), "facing": Vector2(0.0, 1.0)},
	])
	_check("Engaged allied-AI squads do not block the player's withdrawal", ally.get_withdraw_block_reason(0).is_empty())


func _strong_bandit(cw: CampaignWorld) -> CampaignParty:
	var b: CampaignParty = cw.bandits[0]
	b.add_troops(String(b.troops[0]["unit_id"]), 40)
	b.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.0, 0.0))
	return b


func _instant_withdraw(cw: CampaignWorld, b: CampaignParty) -> Dictionary:
	cw.pending_encounter_bandit_id = b.id
	var setup: BattleSetup = cw.prepare_encounter_battle(b.id, cw.get_initial_battle_groups_for_player())
	var bw: BattleWorld = BattleWorld.new()
	bw.initialize(setup, cw.registry, true)
	return cw.apply_battle_result(bw.build_result(), true)


func _test_withdraw_keeps_encounter() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "撤退漏洞团", 515151, _reg)
	var b: CampaignParty = _strong_bandit(cw)
	var troops0: int = cw.player.get_total_troops()
	var deb: Dictionary = _instant_withdraw(cw, b)
	_check("Withdrawing from a stronger enemy keeps the encounter pending", cw.pending_encounter_bandit_id == b.id)
	_check("Debrief warns that the enemy is still on us", bool(deb.get("still_engaged", false)))
	var r: Dictionary = cw.attempt_retreat_from_encounter(b.id)
	_check("The free map retreat roll is no longer available", not bool(r.get("ok", true)) and bool(r.get("caught", false)))
	var rg: Dictionary = cw.retreat_with_rearguard(b.id)
	_check("Escaping now costs a rearguard", bool(rg.get("ok", false)) and int(rg.get("lost", 0)) > 0 and cw.player.get_total_troops() < troops0,
		"lost=%d troops %d->%d" % [int(rg.get("lost", 0)), troops0, cw.player.get_total_troops()])
	_check("Encounter cleared after the rearguard", cw.pending_encounter_bandit_id.is_empty())


func _test_weak_enemy_lets_you_go() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "撤退放行团", 525252, _reg)
	cw.player.add_troops("aurelia_levy", 40)
	var b: CampaignParty = cw.bandits[0]
	while b.get_total_troops() > 2:
		b.remove_troops(String(b.troops[0]["unit_id"]), 1, false)
	b.pos = cw.terrain.clamp_to_passable(cw.player.pos + Vector2(1.0, 0.0))
	var deb: Dictionary = _instant_withdraw(cw, b)
	_check("A much weaker enemy does not pursue: withdrawal ends the encounter", cw.pending_encounter_bandit_id.is_empty() and not bool(deb.get("still_engaged", true)))


func _test_helpless_after_withdraw() -> void:
	var cw: CampaignWorld = CampaignWorld.new()
	cw.start_new_campaign("aurelia", "无兵突围团", 535353, _reg)
	var b: CampaignParty = _strong_bandit(cw)
	cw.pending_encounter_bandit_id = b.id
	cw.retreat_failed_bandit_id = b.id
	for st in cw.player.troops:
		st["wounded"] = int(st["count"])
	var r: Dictionary = cw.attempt_retreat_from_encounter(b.id)
	_check("With no healthy troops a caught warband can still scatter (never soft-locked)", bool(r.get("ok", false)) and bool(r.get("helpless", false)) and cw.pending_encounter_bandit_id.is_empty())
