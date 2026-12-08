extends SceneTree
## Headless verification for the automated gameplay showcase (SC1 battle reel):
## data/showcase.json schema, battle fixtures B1-B4 build and fight (casualties on both sides within
## 10s of shot time), pre-roll determinism, and the showcase_mode user:// write guard.

const SIM_SECONDS: float = 10.0

var _passed: int = 0
var _failed: int = 0
var _registry: DataRegistry


func _initialize() -> void:
	print("=== Showcase (SC1) Test ===")
	_registry = DataRegistry.new()
	_check("DataRegistry loads", _registry.load_all())
	var data: Dictionary = ShowcaseDirector.load_showcase_data()
	_check("showcase.json loads", not data.is_empty())
	_test_schema(data)
	_test_battle_fixtures(data)
	_test_determinism(data)
	_test_settings_guard()
	print("\nSUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)


func _check(name: String, cond: bool, msg: String = "") -> void:
	if cond:
		_passed += 1
		print("[PASS] %s" % name)
	else:
		_failed += 1
		printerr("[FAIL] %s -- %s" % [name, msg])


static func _team_squad_count(fixture: Dictionary, team: int) -> int:
	var n: int = 0
	for s_var in fixture.get("squads", []) as Array:
		if int((s_var as Dictionary).get("team", 0)) == team:
			n += 1
	return n


static func _ref_ok(fixture: Dictionary, ref: String) -> bool:
	if not ShowcaseBattlePrep.is_valid_squad_ref(ref):
		return false
	var parts: PackedStringArray = ref.split(":")
	return int(parts[2]) < _team_squad_count(fixture, int(parts[0].substr(4)))


func _test_schema(data: Dictionary) -> void:
	var shots: Array = data.get("shots", []) as Array
	var fixtures: Dictionary = data.get("fixtures", {}) as Dictionary
	var moods: Dictionary = data.get("moods", {}) as Dictionary
	var ids: Array[String] = []
	for sid: String in ["S01", "S02", "S10", "S11", "S12", "S19"]:
		ids.append(sid)
	var seen: Array[String] = []
	var errors: Array[String] = []
	for s_var in shots:
		var shot: Dictionary = s_var as Dictionary
		var sid: String = String(shot.get("id", ""))
		seen.append(sid)
		var kind: String = String(shot.get("kind", ""))
		var dur: float = float(shot.get("duration", 0.0))
		if not ShowcaseDirector.VALID_KINDS.has(kind):
			errors.append("%s bad kind '%s'" % [sid, kind])
		if dur <= 0.0:
			errors.append("%s bad duration" % sid)
		if not ShowcaseDirector.VALID_TRANSITIONS.has(String(shot.get("transition", "cut"))):
			errors.append("%s bad transition" % sid)
		if shot.has("tag_zh") and float(shot.get("tag_at", 0.0)) >= dur:
			errors.append("%s tag_at beyond duration" % sid)
		if kind == "title":
			var card: Dictionary = shot.get("card", {}) as Dictionary
			if String(card.get("title_zh", "")).is_empty():
				errors.append("%s title card missing title_zh" % sid)
			continue
		var fid: String = String(shot.get("fixture", ""))
		if not fixtures.has(fid):
			errors.append("%s unknown fixture '%s'" % [sid, fid])
			continue
		var fixture: Dictionary = fixtures[fid] as Dictionary
		var mood: String = String(shot.get("mood", ""))
		if not mood.is_empty() and not moods.has(mood):
			errors.append("%s unknown mood '%s'" % [sid, mood])
		for a_var in shot.get("actions", []) as Array:
			var a: Dictionary = a_var as Dictionary
			if not ShowcaseBattlePrep.VALID_OPS.has(String(a.get("op", ""))):
				errors.append("%s bad op '%s'" % [sid, String(a.get("op", ""))])
			var t: float = float(a.get("t", 0.0))
			if t >= dur or t < -float(shot.get("prewarm_seconds", 0.0)) - 0.001:
				errors.append("%s action t=%.2f outside [-prewarm, duration)" % [sid, t])
			if String(a.get("op", "")) == "skill":
				if not ShowcaseBattlePrep.VALID_SKILLS.has(String(a.get("skill", ""))) or not [0, 1].has(int(a.get("team", -1))):
					errors.append("%s bad skill action %s" % [sid, str(a)])
				continue
			if not ShowcaseBattlePrep.VALID_CMDS.has(String(a.get("cmd", ""))):
				errors.append("%s bad cmd '%s'" % [sid, String(a.get("cmd", ""))])
			var refs: Array = a.get("squads", []) as Array
			if a.has("squad"):
				refs = [a.get("squad")]
			if refs.is_empty():
				errors.append("%s action without squads" % sid)
			for r_var in refs:
				if not _ref_ok(fixture, String(r_var)):
					errors.append("%s bad squad ref '%s'" % [sid, String(r_var)])
			if a.has("target") and not _ref_ok(fixture, String(a.get("target"))):
				errors.append("%s bad target ref '%s'" % [sid, String(a.get("target"))])
		var cam: Array = shot.get("camera", []) as Array
		if cam.is_empty():
			errors.append("%s has no camera keys" % sid)
		for k_var in cam:
			var k: Dictionary = k_var as Dictionary
			var target: String = String(k.get("target", "contact"))
			if not ShowcaseBattleCamera.is_valid_target(target):
				errors.append("%s bad camera target '%s'" % [sid, target])
			elif target.contains(":") and not _ref_ok(fixture, target):
				errors.append("%s camera target out of range '%s'" % [sid, target])
			if float(k.get("t", 0.0)) >= dur:
				errors.append("%s camera key beyond duration" % sid)
	for fid_var in fixtures.keys():
		var fx: Dictionary = fixtures[fid_var] as Dictionary
		var facs: Array = fx.get("factions", []) as Array
		for f_var in facs:
			if _registry.get_faction(String(f_var)).is_empty():
				errors.append("%s unknown faction '%s'" % [String(fid_var), String(f_var)])
		for s_var in fx.get("squads", []) as Array:
			var sq: Dictionary = s_var as Dictionary
			if _registry.get_unit(String(sq.get("unit", ""))).is_empty():
				errors.append("%s unknown unit '%s'" % [String(fid_var), String(sq.get("unit", ""))])
			var form: String = String(sq.get("formation", ""))
			if not form.is_empty() and _registry.get_formation(form).is_empty():
				errors.append("%s unknown formation '%s'" % [String(fid_var), form])
		_check("Fixture %s has both teams" % String(fid_var), _team_squad_count(fx, 0) > 0 and _team_squad_count(fx, 1) > 0)
	_check("Showcase schema valid", errors.is_empty(), "; ".join(errors))
	_check("SC1 shots present in order", seen == ids, str(seen))
	var total: float = ShowcaseDirector.total_duration(shots)
	_check("SC1 reel length 60-75s", total >= 60.0 and total <= 75.0, "total=%.1f" % total)
	for fid: String in ["B1", "B2", "B3", "B4"]:
		_check("Fixture %s defined" % fid, fixtures.has(fid))


func _battle_shots(data: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s_var in data.get("shots", []) as Array:
		var shot: Dictionary = s_var as Dictionary
		if String(shot.get("kind", "")) == "battle":
			out.append(shot)
	return out


func _prepare(data: Dictionary, shot: Dictionary) -> ShowcaseBattlePrep:
	var fixtures: Dictionary = data.get("fixtures", {}) as Dictionary
	var fid: String = String(shot.get("fixture", ""))
	return ShowcaseBattlePrep.prepare(fid, fixtures.get(fid, {}) as Dictionary, shot.get("actions", []) as Array,
		float(shot.get("prewarm_seconds", 0.0)), _registry, false)


func _test_battle_fixtures(data: Dictionary) -> void:
	var covered: Dictionary = {}
	for shot in _battle_shots(data):
		var sid: String = String(shot.get("id", ""))
		var prep: ShowcaseBattlePrep = _prepare(data, shot)
		_check("%s fixture %s builds" % [sid, String(shot.get("fixture", ""))], prep != null and prep.world != null)
		if prep == null:
			continue
		covered[prep.fixture_id] = true
		var w: BattleWorld = prep.world
		var init0: int = w.get_team_initial_count(0)
		var init1: int = w.get_team_initial_count(1)
		var first_impact: float = -1.0
		var t: float = 0.0
		var steps: int = int(round(SIM_SECONDS / BattleView.FIXED_SIM_DT))
		for i in range(steps):
			prep.issue_due(t)
			w.step(BattleView.FIXED_SIM_DT)
			if first_impact < 0.0 and not w.recent_charge_impacts.is_empty():
				first_impact = t
			w.clear_visual_events()
			t += BattleView.FIXED_SIM_DT
		var alive0: int = w.get_team_alive_count(0)
		var alive1: int = w.get_team_alive_count(1)
		var routed1: int = 0
		for sq in w.squads:
			if sq.team == 1 and sq.order == SquadSim.Order.ROUTING:
				routed1 += 1
		print("  [%s/%s] t0 %d->%d | t1 %d->%d | first_charge_impact=%.2fs | team1 routing squads=%d" % [
			sid, prep.fixture_id, init0, alive0, init1, alive1, first_impact, routed1])
		_check("%s both sides take casualties within %.0fs" % [sid, SIM_SECONDS], alive0 < init0 and alive1 < init1,
			"t0 %d/%d t1 %d/%d" % [alive0, init0, alive1, init1])
		if shot.has("slowmo") and not (shot.get("slowmo", {}) as Dictionary).has("fallback_t"):
			_check("%s slow-mo charge impact lands in shot" % sid, first_impact >= 0.0)
	for fid: String in ["B1", "B2", "B3", "B4"]:
		_check("Fixture %s exercised by a shot" % fid, covered.has(fid))


func _test_determinism(data: Dictionary) -> void:
	for shot in _battle_shots(data):
		var sid: String = String(shot.get("id", ""))
		var a: ShowcaseBattlePrep = _prepare(data, shot)
		var b: ShowcaseBattlePrep = _prepare(data, shot)
		if a == null or b == null:
			_check("%s determinism prep" % sid, false)
			continue
		var same: bool = a.world.get_team_alive_count(0) == b.world.get_team_alive_count(0) \
			and a.world.get_team_alive_count(1) == b.world.get_team_alive_count(1)
		var ca: Vector2 = Vector2.ZERO
		var cb: Vector2 = Vector2.ZERO
		for sq in a.world.squads:
			ca += sq.get_centroid()
		for sq in b.world.squads:
			cb += sq.get_centroid()
		_check("%s pre-roll deterministic" % sid, same and ca.is_equal_approx(cb), "%s vs %s" % [str(ca), str(cb)])


func _test_settings_guard() -> void:
	var path: String = GameSettings.SETTINGS_PATH
	var before: int = FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else -1
	var prev: bool = GameSession.showcase_mode
	GameSession.showcase_mode = true
	GameSettings.save()
	GameSession.showcase_mode = prev
	var after: int = FileAccess.get_modified_time(path) if FileAccess.file_exists(path) else -1
	_check("showcase_mode never writes user:// settings", before == after)
