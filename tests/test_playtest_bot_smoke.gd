extends SceneTree
## Smoke test for the headless playtest bot (tools/playtest_bot.gd + scripts/playtest/):
## plays 3 in-game days with the "mercenary" persona and checks the metrics stay coherent.
##  1. Every persona in data/playtest_personas.json loads with its core knobs.
##  2. The bot reaches the end hour with one daily row per day and no loop/freeze anomalies.
##  3. Gold ledger reconciles: start + income - spending == final gold.
##  4. Time buckets add up to the game time that passed.
##  5. CSV/JSON serialisation works and keeps one row per day.
##  6. The bot made (and explained) decisions.
##  7. Nothing was written to user:// (no saves, no prefs).

const DAYS: int = 3
const SEED: int = 3
const FATAL_ANOMALIES: Array[String] = ["loop_guard", "time_frozen", "prompt_loop", "decision_loop", "battle_not_resolved", "join_not_resolved"]

var _passed: int = 0
var _failed: int = 0


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
		print("  [PASS] ", label)
	else:
		_failed += 1
		printerr("  [FAIL] ", label)


func _initialize() -> void:
	print("=== Playtest bot smoke test ===")
	var user_before: PackedStringArray = _list_user_files()

	# 1. Personas
	var ids: Array[String] = PlaytestPersona.list_ids()
	for want: String in ["mercenary", "cautious", "warlord"]:
		_check(ids.has(want), "persona '%s' is defined" % want)
	for pid: String in ids:
		var pp: PlaytestPersona = PlaytestPersona.load_persona(pid)
		_check(pp != null and pp.f("attack_ratio") > 0.0 and pp.f("target_party_fill") > 0.0 and pp.f("decision_interval_hours") > 0.0,
			"persona '%s' loads with attack_ratio/target_party_fill/defaults" % pid)
	_check(PlaytestPersona.load_persona("__nope__") == null, "unknown persona id returns null")

	# 2. Short run
	GameSession.showcase_mode = true
	var reg: DataRegistry = DataRegistry.new()
	if not reg.load_all():
		printerr("[FATAL] DataRegistry failed to load")
		quit(1)
		return
	var world: CampaignWorld = CampaignWorld.new()
	if not world.start_new_campaign("aurelia", "试玩冒烟团", SEED, reg):
		printerr("[FATAL] start_new_campaign failed")
		quit(1)
		return
	var start_hours: float = world.campaign_hours
	var bot: PlaytestBot = PlaytestBot.new()
	bot.setup(world, PlaytestPersona.load_persona("mercenary"), SEED)
	var t0: int = Time.get_ticks_msec()
	var res: Dictionary = bot.run(DAYS)
	print("  bot ran %d days in %.1f s: gold %d troops %d renown %d" % [DAYS, float(Time.get_ticks_msec() - t0) / 1000.0,
		world.player.gold, world.player.get_total_troops(), world.player.renown])
	var m: PlaytestMetrics = bot.metrics
	_check(world.campaign_hours >= float(DAYS) * 24.0 - 0.001, "reached the end hour (%.2f >= %d)" % [world.campaign_hours, DAYS * 24])
	_check(int(res.get("end_day", 0)) >= DAYS, "run() reports the end day")
	_check(m.daily_rows.size() >= DAYS, "one daily row per day (%d rows)" % m.daily_rows.size())
	var fatal: Array[String] = []
	for a: Dictionary in m.anomalies:
		if FATAL_ANOMALIES.has(String(a.get("kind", ""))):
			fatal.append("%s: %s" % [String(a["kind"]), String(a.get("text", ""))])
	_check(fatal.is_empty(), "no loop/freeze anomalies %s" % (str(fatal) if not fatal.is_empty() else ""))

	# 3. Ledger
	var expect_gold: int = m.start_gold + m.total_income() - m.total_expense()
	_check(expect_gold == world.player.gold, "gold ledger reconciles (%d + %d - %d = %d, actual %d)" % [
		m.start_gold, m.total_income(), m.total_expense(), expect_gold, world.player.gold])

	# 4. Time
	var elapsed: float = world.campaign_hours - start_hours
	_check(absf(m.total_hours() - elapsed) < 0.05, "time buckets sum to elapsed game time (%.2f vs %.2f h)" % [m.total_hours(), elapsed])

	# 5. Serialisation
	var csv: String = m.to_csv()
	var lines: PackedStringArray = csv.strip_edges().split("\n")
	_check(lines.size() == m.daily_rows.size() + 1 and lines[0].begins_with("day,gold,"), "CSV has a header and one line per day")
	_check(lines[0].contains("income_battle_loot") and lines[0].contains("expense_wages") and lines[0].contains("time_idle"),
		"CSV carries income/expense/time columns")
	var parsed: Variant = JSON.parse_string(JSON.stringify(m.summary_dict()))
	_check(parsed is Dictionary and (parsed as Dictionary).has("milestones") and (parsed as Dictionary).has("time_share"),
		"summary survives a JSON round trip")
	var row0: Dictionary = m.daily_rows[0]
	_check(int(row0.get("day", 0)) == 1 and row0.has("troops") and row0.has("renown") and row0.has("t3"), "daily row has state columns")

	# 6. Decisions
	var explained: int = 0
	for e: Dictionary in m.events:
		if String(e.get("kind", "")) == "decision" and String(e.get("text", "")).contains(":"):
			explained += 1
	_check(m.counter("decisions") > 0 and explained > 0, "bot made explained decisions (%d decisions, %d logged plans)" % [m.counter("decisions"), explained])
	_check(m.milestones.has("troops_20"), "state milestones are tracked (troops_20)")

	# 7. user://
	var user_after: PackedStringArray = _list_user_files()
	var new_files: PackedStringArray = PackedStringArray()
	for f: String in user_after:
		if not user_before.has(f) and not f.begins_with("logs/"):
			new_files.append(f)
	_check(new_files.is_empty(), "nothing written to user:// %s" % (str(new_files) if not new_files.is_empty() else ""))

	print("=== SUMMARY: test_playtest_bot_smoke: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _list_user_files() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	_walk("user://", "", out)
	return out


func _walk(base: String, rel: String, out: PackedStringArray) -> void:
	var d: DirAccess = DirAccess.open(base.path_join(rel) if not rel.is_empty() else base)
	if d == null:
		return
	for f: String in d.get_files():
		out.append(rel.path_join(f) if not rel.is_empty() else f)
	for sub: String in d.get_directories():
		_walk(base, rel.path_join(sub) if not rel.is_empty() else sub, out)
