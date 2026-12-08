extends SceneTree
## Headless verification for the automated gameplay showcase (SC1 battle reel + SC2 campaign map):
## data/showcase.json schema and playlists, battle fixtures build and fight (casualties on both sides
## within 10s of shot time), pre-roll determinism, AI-vs-AI shot trajectory determinism plus the tactical
## behaviour each AI shot is tagged with, campaign fixtures F1/F2 (key state + determinism), every
## campaign shot played headless through ShowcaseCampaignShot (anchors resolve, actions take effect),
## and the showcase_mode user:// write guards (settings, saves, autosave, hint & tutorial prefs).

const SIM_SECONDS: float = 10.0
## Tactical-AI segment: both armies commanded by the tier-5 BattleAI, no scripted orders.
const AI_SHOTS: Array[String] = ["S13", "S14", "S15"]
const BATTLE_PLAYLIST: Array[String] = ["S01", "S02", "S10", "S11", "S12", "S13", "S14", "S15", "S19"]
const FULL_PLAYLIST: Array[String] = ["S01", "S02", "S03", "S04", "S05", "S06", "S07", "S10", "S11", "S12", "S13", "S14", "S15", "S19"]
const CAMPAIGN_DT: float = 1.0 / 60.0

var _passed: int = 0
var _failed: int = 0
var _registry: DataRegistry
var _pending_data: Dictionary = {}


func _initialize() -> void:
	print("=== Showcase (SC1 + SC2) Test ===")
	_registry = DataRegistry.new()
	_check("DataRegistry loads", _registry.load_all())
	var data: Dictionary = ShowcaseDirector.load_showcase_data()
	_check("showcase.json loads", not data.is_empty())
	_test_schema(data)
	_test_battle_fixtures(data)
	_test_determinism(data)
	_test_ai_shots(data)
	_test_settings_guard()
	_test_save_guards()
	_test_campaign_fixtures(data)
	# Campaign shots host the real campaign scene: run them once the tree is processing frames.
	_pending_data = data


func _process(_delta: float) -> bool:
	if _pending_data.is_empty():
		return false
	var data: Dictionary = _pending_data
	_pending_data = {}
	_test_campaign_shots(data)
	print("\nSUMMARY: %d / %d PASSED (%d FAILED)" % [_passed, _passed + _failed, _failed])
	quit(0 if _failed == 0 else 1)
	return true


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
	ids.assign(BATTLE_PLAYLIST)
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
		if kind == "campaign":
			_validate_campaign_shot(shot, fixture, errors)
			continue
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
		var prev_st: float = -INF
		for sp_var in shot.get("speed", []) as Array:
			var sp: Dictionary = sp_var as Dictionary
			var st: float = float(sp.get("t", -1.0))
			var sx: float = float(sp.get("x", 0.0))
			if st < prev_st or st < 0.0 or st >= dur or sx <= 0.0 or sx > 4.0:
				errors.append("%s bad speed key %s" % [sid, str(sp)])
			prev_st = st
	for fid_var in fixtures.keys():
		var fx: Dictionary = fixtures[fid_var] as Dictionary
		if String(fx.get("kind", "battle")) == "campaign":
			for op_var in fx.get("setup", []) as Array:
				var fop: String = String((op_var as Dictionary).get("op", ""))
				if not ShowcaseFixtures.VALID_OPS.has(fop):
					errors.append("%s bad setup op '%s'" % [String(fid_var), fop])
			continue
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
	var unique: Dictionary = {}
	for sid: String in seen:
		unique[sid] = true
	_check("Shot ids unique", unique.size() == seen.size(), str(seen))
	var battle: Array[String] = _ids(ShowcaseDirector.resolve_playlist(data, "battle"))
	var full: Array[String] = _ids(ShowcaseDirector.resolve_playlist(data, "full"))
	_check("Playlist 'battle' is the SC1 reel in order", battle == ids, str(battle))
	var full_ids: Array[String] = []
	full_ids.assign(FULL_PLAYLIST)
	_check("Playlist 'full' = SC1 reel with S03-S07 after S02", full == full_ids, str(full))
	var lists: Dictionary = data.get("playlists", {}) as Dictionary
	for pl_name_var in lists.keys():
		var listed: Array = lists[pl_name_var] as Array
		_check("Playlist '%s' ids all exist" % String(pl_name_var),
			ShowcaseDirector.resolve_playlist(data, String(pl_name_var)).size() == listed.size())
	_check("Default playlist is 'full'", ShowcaseDirector.DEFAULT_PLAYLIST == "full")
	var total: float = ShowcaseDirector.total_duration(ShowcaseDirector.resolve_playlist(data, "battle"))
	_check("Battle reel length 95-115s", total >= 95.0 and total <= 115.0, "total=%.1f" % total)
	var total_full: float = ShowcaseDirector.total_duration(ShowcaseDirector.resolve_playlist(data, "full"))
	_check("Full reel length 140-180s", total_full >= 140.0 and total_full <= 180.0, "total=%.1f" % total_full)
	for fid: String in ["B1", "B2", "B3", "B4", "B7", "B8", "B9", "F1", "F2"]:
		_check("Fixture %s defined" % fid, fixtures.has(fid))
	for s_var in shots:
		var shot: Dictionary = s_var as Dictionary
		var sid: String = String(shot.get("id", ""))
		if not AI_SHOTS.has(sid):
			continue
		var fx: Dictionary = fixtures.get(String(shot.get("fixture", "")), {}) as Dictionary
		_check("%s is AI vs AI (tier 5 both sides, no scripted actions)" % sid,
			(shot.get("actions", []) as Array).is_empty() and int(fx.get("team0_ai", 0)) == 5 and int(fx.get("team1_ai", 0)) == 5)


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
		if AI_SHOTS.has(sid):
			# AI-vs-AI: a pure missile duel (S15) can be one-sided early on; the fight must still start.
			_check("%s fighting starts within %.0fs" % [sid, SIM_SECONDS], alive0 < init0 or alive1 < init1,
				"t0 %d/%d t1 %d/%d" % [alive0, init0, alive1, init1])
		else:
			_check("%s both sides take casualties within %.0fs" % [sid, SIM_SECONDS], alive0 < init0 and alive1 < init1,
				"t0 %d/%d t1 %d/%d" % [alive0, init0, alive1, init1])
		if shot.has("slowmo") and not (shot.get("slowmo", {}) as Dictionary).has("fallback_t"):
			_check("%s slow-mo charge impact lands in shot" % sid, first_impact >= 0.0)
	for fid: String in ["B1", "B2", "B3", "B4", "B7", "B8", "B9"]:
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


# ---------------------------------------------------------------------------
# AI-vs-AI shots: the whole window is driven by BattleAI alone, so the trajectory must be
# reproducible and the behaviour each shot's tag names must actually happen inside the window.
# ---------------------------------------------------------------------------

## Sim seconds a shot covers after its pre-roll (fast-forward keys stretch it; slow-mo is ignored).
static func _shot_sim_seconds(shot: Dictionary) -> float:
	var keys: Array = shot.get("speed", []) as Array
	var dur: float = float(shot.get("duration", 0.0))
	var dt: float = 1.0 / 60.0
	var sim_t: float = 0.0
	var t: float = 0.0
	while t < dur:
		sim_t += ShowcaseBattleCamera.speed_at(keys, t) * dt
		t += dt
	return sim_t


## Runs the shot window headless; samples every squad centroid each 0.5 sim seconds and feeds
## `rec` with the shot's behaviour probe.
func _run_ai_shot(data: Dictionary, shot: Dictionary, rec: Dictionary) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	var prep: ShowcaseBattlePrep = _prepare(data, shot)
	if prep == null:
		return out
	var w: BattleWorld = prep.world
	var sid: String = String(shot.get("id", ""))
	var steps: int = int(round(_shot_sim_seconds(shot) / BattleView.FIXED_SIM_DT))
	for i in range(steps):
		if i % 15 == 0:
			for sq in w.squads:
				out.append(sq.get_centroid())
			_probe_ai(sid, w, rec)
		w.step(BattleView.FIXED_SIM_DT)
		w.clear_visual_events()
	return out


func _test_ai_shots(data: Dictionary) -> void:
	for shot in _battle_shots(data):
		var sid: String = String(shot.get("id", ""))
		if not AI_SHOTS.has(sid):
			continue
		var rec_a: Dictionary = {}
		var rec_b: Dictionary = {}
		var a: PackedVector2Array = _run_ai_shot(data, shot, rec_a)
		var b: PackedVector2Array = _run_ai_shot(data, shot, rec_b)
		var same: bool = a.size() == b.size() and a.size() > 0
		for i in range(mini(a.size(), b.size())):
			if not a[i].is_equal_approx(b[i]):
				same = false
				break
		_check("%s AI trajectory deterministic (%d samples)" % [sid, a.size()], same)
		_check_ai_behaviour(sid, rec_a)


func _probe_ai(sid: String, w: BattleWorld, rec: Dictionary) -> void:
	if sid == "S13":
		# The horse-archer squad the camera tracks keeps riding and is never broken;
		# the knights that chase it get close, then break.
		var ha: SquadSim = ShowcaseBattlePrep.resolve_squad(w, "team0:squad:2")
		var knight: SquadSim = ShowcaseBattlePrep.resolve_squad(w, "team1:squad:0")
		var hp: Vector2 = ha.get_centroid()
		if rec.has("ha_last"):
			rec["ha_path"] = float(rec.get("ha_path", 0.0)) + (rec["ha_last"] as Vector2).distance_to(hp)
		rec["ha_last"] = hp
		rec["ha_min_alive"] = mini(int(rec.get("ha_min_alive", 9999)), ha.get_alive_count())
		if ha.order == SquadSim.Order.ROUTING:
			rec["ha_routed"] = true
		if knight.get_centroid().distance_to(hp) < 30.0:
			rec["knight_chased"] = true
		if knight.order == SquadSim.Order.ROUTING:
			rec["knight_routed"] = true
	elif sid == "S14":
		# Heavy cavalry takes the flank route (cav_phase "flank"), then is in melee with crossbowmen.
		var ai: BattleAI = w.ai_controllers.get(0, null) as BattleAI
		for ref: String in ["team0:squad:0", "team0:squad:1"]:
			var cav: SquadSim = ShowcaseBattlePrep.resolve_squad(w, ref)
			if String(ai.get_squad_state(cav.id).get("cav_phase", "")) == "flank":
				rec["flank"] = true
			var tgt: SquadSim = w.get_squad(cav.target_squad_id)
			if rec.has("flank") and cav.engaged_in_melee and tgt != null and tgt.team == 1 and tgt.is_ranged():
				rec["hit_ranged"] = true
	elif sid == "S15":
		# Two or more archer squads share a focus target; focused squads break; the enemy keeps shield wall.
		var counts: Dictionary = {}
		for sq in w.squads:
			if sq.team == 0 and sq.is_ranged() and sq.focus_target_squad_id >= 0:
				counts[sq.focus_target_squad_id] = int(counts.get(sq.focus_target_squad_id, 0)) + 1
		var focused: Dictionary = rec.get("focused", {}) as Dictionary
		for tid: int in counts.keys():
			if int(counts[tid]) >= 2:
				focused[tid] = true
		rec["focused"] = focused
		var broke: Dictionary = rec.get("focused_broke", {}) as Dictionary
		for sq in w.squads:
			if sq.team != 1:
				continue
			if sq.formation_id == "shield_wall" and sq.order != SquadSim.Order.ROUTING:
				rec["shield_wall"] = true
			if sq.order == SquadSim.Order.ROUTING and focused.has(sq.id):
				broke[sq.id] = true
		rec["focused_broke"] = broke


func _check_ai_behaviour(sid: String, rec: Dictionary) -> void:
	print("  [%s AI] %s" % [sid, str(rec)])
	if sid == "S13":
		_check("S13 tracked horse archers keep riding (>150m) unbroken",
			float(rec.get("ha_path", 0.0)) > 150.0 and not bool(rec.get("ha_routed", false)) and int(rec.get("ha_min_alive", 0)) >= 35)
		_check("S13 pursuing knights close in, then break",
			bool(rec.get("knight_chased", false)) and bool(rec.get("knight_routed", false)))
	elif sid == "S14":
		_check("S14 cavalry flanks, then hits the crossbowmen", bool(rec.get("flank", false)) and bool(rec.get("hit_ranged", false)))
	elif sid == "S15":
		_check("S15 archers focus fire and break >= 2 focused squads", (rec.get("focused_broke", {}) as Dictionary).size() >= 2)
		_check("S15 enemy advances in shield wall", bool(rec.get("shield_wall", false)))


# ---------------------------------------------------------------------------
# SC2: campaign map shots
# ---------------------------------------------------------------------------

static func _ids(shot_list: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for s in shot_list:
		out.append(String(s.get("id", "")))
	return out


func _validate_campaign_shot(shot: Dictionary, fixture: Dictionary, errors: Array[String]) -> void:
	var sid: String = String(shot.get("id", ""))
	var dur: float = float(shot.get("duration", 0.0))
	if String(fixture.get("kind", "")) != "campaign":
		errors.append("%s campaign shot on non-campaign fixture" % sid)
	var actions: Array = shot.get("actions", []) as Array
	if actions.is_empty():
		errors.append("%s campaign shot without actions" % sid)
	for a_var in actions:
		var a: Dictionary = a_var as Dictionary
		var op: String = String(a.get("op", ""))
		if not ShowcaseCampaignShot.VALID_OPS.has(op):
			errors.append("%s bad campaign op '%s'" % [sid, op])
		var t: float = float(a.get("t", -1.0))
		if t < 0.0 or t >= dur:
			errors.append("%s action t=%.2f outside [0, duration)" % [sid, t])
		if not ShowcaseCampaignShot.VALID_WAITS.has(String(a.get("wait_for", ""))):
			errors.append("%s bad wait_for '%s'" % [sid, String(a.get("wait_for", ""))])
		if (op == "press" or op == "select_option") and String(a.get("anchor", "")).is_empty():
			errors.append("%s %s without anchor" % [sid, op])
		if op == "click" and not ["left", "right", "alt_left"].has(String(a.get("button", "left"))):
			errors.append("%s bad click button" % sid)
		if op == "close_modal" and not ShowcaseCampaignShot.VALID_MODALS.has(String(a.get("modal", ""))):
			errors.append("%s bad modal" % sid)
	if not ["left", "left_high", "right"].has(String(shot.get("tag_pos", "left"))):
		errors.append("%s bad tag_pos" % sid)


func _build_fixture(data: Dictionary, fid: String) -> CampaignWorld:
	var errs: Array[String] = []
	var fx: Dictionary = (data.get("fixtures", {}) as Dictionary).get(fid, {}) as Dictionary
	var w: CampaignWorld = ShowcaseFixtures.build(fx, _registry, errs)
	_check("Fixture %s setup ops all succeed" % fid, w != null and errs.is_empty(), "; ".join(errs))
	return w


func _test_campaign_fixtures(data: Dictionary) -> void:
	var f1: CampaignWorld = _build_fixture(data, "F1")
	if f1 != null:
		var town: CampaignSettlement = f1.get_settlement("aurelia_capital")
		var vil: CampaignSettlement = f1.get_settlement("aurelia_vil_3")
		var p: CampaignParty = f1.player
		_check("F1 day 1, idle, no pending interaction", f1.get_current_day() == 1 and not p.is_moving
			and f1.pending_settlement_id.is_empty() and f1.pending_encounter_bandit_id.is_empty())
		_check("F1 player between capital and Windmill village",
			p.pos.distance_to(town.pos) < 12.0 and p.pos.distance_to(vil.pos) < 20.0, str(p.pos))
		var b: CampaignParty = f1.get_bandit("showcase_bandit")
		_check("F1 weak bandit spawned nearby", b != null and b.pos.distance_to(p.pos) < 25.0
			and b.get_combat_strength(f1.registry, f1.hero_rules) < p.get_combat_strength(f1.registry, f1.hero_rules) * 0.5)
		var others: int = 0
		for ob in f1.bandits:
			if ob.id != "showcase_bandit" and ob.pos.distance_to(p.pos) < 60.0:
				others += 1
		_check("F1 no other bandits around the player", others == 0, "others=%d" % others)
		_check("F1 village has volunteers to recruit", vil.recruits_available >= 10, "avail=%d" % vil.recruits_available)
	var f2: CampaignWorld = _build_fixture(data, "F2")
	if f2 != null:
		var p2: CampaignParty = f2.player
		var troops: int = p2.get_total_troops()
		_check("F2 ~70 mixed troops within party limit", troops >= 65 and troops <= 75
			and p2.troops.size() >= 5 and troops <= p2.get_party_limit(f2.rules, f2.get_player_modifiers()), "troops=%d" % troops)
		_check("F2 militia can upgrade", p2.get_upgradable_count("aurelia_militia", f2.registry, f2.rules) >= 3)
		var qm: CampaignHero = p2.get_role_holder("quartermaster")
		_check("F2 two companions, one with a role", p2.get_living_heroes().size() == 3 and qm != null and qm.id == "comp_tariq")
		var h: CampaignHero = p2.get_player_hero()
		_check("F2 hero has spendable points and an open perk", h.attribute_points > 0 and h.focus_points > 0
			and h.get_unclaimed_perk_count(f2.skill_data) > 0, "lv=%d attr=%d focus=%d" % [h.level, h.attribute_points, h.focus_points])
		_check("F2 gold 3000", p2.gold == 3000)
		_check("F2 setup leaves no event-log noise", f2.event_log.size() == 1, str(f2.event_log.size()))
	# Determinism: same fixture twice -> same world, also after simulated time.
	for fid: String in ["F1", "F2"]:
		var a: CampaignWorld = _build_fixture(data, fid)
		var b2: CampaignWorld = _build_fixture(data, fid)
		if a == null or b2 == null:
			continue
		a.set_waiting_in_camp(true)
		b2.set_waiting_in_camp(true)
		for i in range(240):
			a.step(CAMPAIGN_DT)
			b2.step(CAMPAIGN_DT)
		var same: bool = a.player.pos.is_equal_approx(b2.player.pos) and a.player.get_total_troops() == b2.player.get_total_troops()
		var lords_a: Vector2 = Vector2.ZERO
		var lords_b: Vector2 = Vector2.ZERO
		for l in a.lords:
			lords_a += l.pos
		for l in b2.lords:
			lords_b += l.pos
		_check("%s deterministic (player, troops, lords after 4s)" % fid, same and lords_a.is_equal_approx(lords_b),
			"%s vs %s" % [str(lords_a), str(lords_b)])


## Snapshot of every user:// file (path -> modified time) to prove showcase runs never write there.
static func _user_snapshot() -> Dictionary:
	var out: Dictionary = {}
	_snap_dir("user://", out)
	return out


static func _snap_dir(dir_path: String, out: Dictionary) -> void:
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		return
	for f: String in d.get_files():
		var fp: String = dir_path.path_join(f)
		out[fp] = FileAccess.get_modified_time(fp)
	for sub: String in d.get_directories():
		if sub != "logs" and sub != "shader_cache" and sub != "vulkan":
			_snap_dir(dir_path.path_join(sub), out)


static func _same_files(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for k in a.keys():
		if not b.has(k) or int(b[k]) != int(a[k]):
			return false
	return true


func _test_save_guards() -> void:
	var prev: bool = GameSession.showcase_mode
	var before: Dictionary = _user_snapshot()
	GameSession.showcase_mode = true
	var w: CampaignWorld = CampaignWorld.new()
	w.start_new_campaign("aurelia", "守卫测试", 7, _registry)
	var probe: String = "user://showcase_guard_probe.json"
	var r_slot: Dictionary = CampaignSaveStore.save_world_to_slot(w, "slot_1")
	var r_file: Dictionary = CampaignSaveStore.save_world_to_file(w, CampaignWorld.DEFAULT_SAVE_PATH)
	var r_atomic: Dictionary = CampaignSaveStore.write_json_atomic(probe, {"x": 1})
	var r_del: bool = CampaignSaveStore.delete_slot("autosave")
	var r_hint: bool = HintPrefsStore.save_prefs(HintPrefsStore.default_prefs())
	var r_tut: bool = TutorialState.new().save_prefs()
	GameSession.showcase_mode = prev
	var after: Dictionary = _user_snapshot()
	_check("showcase_mode blocks save writes (slot/file/atomic/delete)", not bool(r_slot.get("ok", true))
		and not bool(r_file.get("ok", true)) and not bool(r_atomic.get("ok", true)) and not r_del)
	_check("showcase_mode blocks hint & tutorial prefs writes", not r_hint and not r_tut)
	_check("showcase_mode leaves user:// untouched", _same_files(before, after) and not FileAccess.file_exists(probe),
		"%d files before, %d after" % [before.size(), after.size()])


## Plays every campaign shot headless (manual fixed-step frames) and checks the actions take effect.
func _test_campaign_shots(data: Dictionary) -> void:
	var prev: bool = GameSession.showcase_mode
	GameSession.showcase_mode = true
	var before: Dictionary = _user_snapshot()
	var overlay: ShowcaseOverlay = ShowcaseOverlay.new()
	root.add_child(overlay)
	var fixtures: Dictionary = data.get("fixtures", {}) as Dictionary
	for s_var in data.get("shots", []) as Array:
		var shot: Dictionary = s_var as Dictionary
		if String(shot.get("kind", "")) != "campaign":
			continue
		var sid: String = String(shot.get("id", ""))
		var cs: ShowcaseCampaignShot = ShowcaseCampaignShot.begin(self, shot,
			fixtures.get(String(shot.get("fixture", "")), {}) as Dictionary, _registry, overlay)
		_check("%s campaign shot starts" % sid, cs != null)
		if cs == null:
			continue
		var w: CampaignWorld = cs.world
		var troops0: int = w.player.get_total_troops()
		var hours0: float = w.campaign_hours
		var t: float = 0.0
		var dur: float = float(shot.get("duration", 1.0))
		while t < dur:
			t += CAMPAIGN_DT
			cs.update(t, CAMPAIGN_DT)
			cs.map._process(CAMPAIGN_DT)
		print("  [%s] %s" % [sid, " | ".join(cs.performed)])
		_check("%s no unresolved anchors / failed actions" % sid, cs.errors.is_empty(), "; ".join(cs.errors))
		var expected: int = 0
		for a_var in shot.get("actions", []) as Array:
			var a: Dictionary = a_var as Dictionary
			var op: String = String(a.get("op", ""))
			if op != "wait" and op != "cursor_hide":
				expected += int(a.get("repeat", 1)) if op == "press" else 1
		_check("%s performed all %d actions" % [sid, expected], cs.performed.size() == expected, "%d performed" % cs.performed.size())
		match sid:
			"S03":
				_check("S03 time flows on the map while camping", w.campaign_hours > hours0 + 20.0,
					"%.1f -> %.1f h" % [hours0, w.campaign_hours])
			"S04":
				_check("S04 recruited village volunteers", w.player.get_total_troops() >= troops0 + 10,
					"%d -> %d" % [troops0, w.player.get_total_troops()])
				_check("S04 left the village", not cs.hud.settlement_modal.visible)
			"S05":
				_check("S05 caught the bandit into the encounter panel",
					w.pending_encounter_bandit_id == "showcase_bandit" and cs.hud.battle_group_modal.visible)
			"S06":
				var fm: Dictionary = w.player.get_troop_stack("aurelia_footman")
				_check("S06 upgraded militia to footmen", int(fm.get("count", 0)) == 15, str(fm))
				_check("S06 opened the troop tree in the encyclopedia", cs.hud.encyclopedia_modal.visible)
			"S07":
				var h: CampaignHero = w.player.get_player_hero()
				_check("S07 spent attribute point and picked a perk",
					h.get_attribute("vigor") == 3 and h.get_selected_perk("prowess", 25) == "prowess_25_b")
				var scout: CampaignHero = w.player.get_role_holder("scout")
				_check("S07 appointed Verena as scout", scout != null and scout.id == "comp_verena")
		cs.end()
	overlay.queue_free()
	GameSession.showcase_mode = prev
	_check("Campaign shots never write user://", _same_files(before, _user_snapshot()))
