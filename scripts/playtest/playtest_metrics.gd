class_name PlaytestMetrics
extends RefCounted
## Pacing metrics recorded by the headless playtest bot: a gold ledger by source/sink, game-time split by
## activity, cumulative counters, first-reached milestones, a per-day table, a decision/event stream and
## anomalies. Pure data plus CSV/JSON serialisation (file writes only to an explicit absolute directory).

const INCOME_CATS: Array[String] = ["battle_loot", "ransom", "trade", "quests", "contract", "fiefs", "other"]
const EXPENSE_CATS: Array[String] = ["wages", "recruiting", "upgrades", "food", "rest", "companions", "gifts", "other"]
## Game-time buckets. Battles and settlement menus take zero game time in this game, so they are counted, not timed.
const TIME_CATS: Array[String] = ["travel", "hunting", "evading", "resting", "idle", "searching"]
const COUNTER_KEYS: Array[String] = [
	"battles", "wins", "losses", "retreats", "draws", "ambushed", "escapes", "rearguards", "joined_battles",
	"killed", "wounded_in_battle", "captured_by_enemy", "fled_in_battle", "prisoners_taken", "desertions",
	"recruited", "recruited_prisoners", "hired_mercs", "upgraded", "settlement_visits", "lords_talked",
	"quests_taken", "quests_done", "quests_failed", "bounties_taken", "bounties_done", "routed",
	"hero_knockouts", "payroll_shortfalls", "dismissed", "hunts_started", "hunts_caught", "chases_abandoned", "shelter_stays", "stuck_events", "decisions",
]
## Report order for milestones (any other key is still recorded, after these).
const MILESTONE_ORDER: Array[String] = [
	"first_battle", "first_win", "first_loss", "first_retreat",
	"first_upgrade", "first_upgrade_t3", "first_upgrade_t4", "first_upgrade_t5",
	"has_t2", "has_t3", "has_t4", "has_t5",
	"troops_20", "troops_50", "troops_100",
	"renown_50", "renown_100", "renown_150", "hero_level_5", "hero_level_10",
	"first_quest_taken", "first_quest_done", "first_bounty_done",
	"first_lord_talk", "mercenary_contract", "vassal", "first_fief",
	"first_payroll_shortfall", "first_desertion", "first_hero_knockout", "first_rout",
	"gold_1000", "gold_3000",
]

var start_gold: int = 0
var income_total: Dictionary = {}
var expense_total: Dictionary = {}
var income_day: Dictionary = {}
var expense_day: Dictionary = {}
var time_total: Dictionary = {}
var time_day: Dictionary = {}
var counters: Dictionary = {}
var milestones: Dictionary = {} # key -> {"day", "hour", "detail"}
var daily_rows: Array[Dictionary] = []
var events: Array[Dictionary] = []
var anomalies: Array[Dictionary] = []
var decision_kinds: Dictionary = {} # plan kind -> count
var loot_by_kind: Dictionary = {} # enemy kind (bandit / lord / join) -> battle loot gold
var battles_by_kind: Dictionary = {} # enemy kind -> battles
var quest_outcomes: Dictionary = {} # quest type -> {result -> count}
var max_events: int = 20000


func _init() -> void:
	for c: String in INCOME_CATS:
		income_total[c] = 0
	for c: String in EXPENSE_CATS:
		expense_total[c] = 0
	for c: String in TIME_CATS:
		time_total[c] = 0.0
	for k: String in COUNTER_KEYS:
		counters[k] = 0
	_reset_day()


func _reset_day() -> void:
	income_day.clear()
	expense_day.clear()
	time_day.clear()
	for c: String in INCOME_CATS:
		income_day[c] = 0
	for c: String in EXPENSE_CATS:
		expense_day[c] = 0
	for c: String in TIME_CATS:
		time_day[c] = 0.0


func add_income(cat: String, amount: int) -> void:
	if amount <= 0:
		return
	var key: String = cat if income_total.has(cat) else "other"
	income_total[key] = int(income_total[key]) + amount
	income_day[key] = int(income_day[key]) + amount


func add_expense(cat: String, amount: int) -> void:
	if amount <= 0:
		return
	var key: String = cat if expense_total.has(cat) else "other"
	expense_total[key] = int(expense_total[key]) + amount
	expense_day[key] = int(expense_day[key]) + amount


## Books a signed gold delta: positive -> income_cat, negative -> expense_cat.
func book(delta: int, income_cat: String, expense_cat: String) -> void:
	if delta > 0:
		add_income(income_cat, delta)
	elif delta < 0:
		add_expense(expense_cat, -delta)


func add_time(cat: String, hours: float) -> void:
	if hours <= 0.0:
		return
	var key: String = cat if time_total.has(cat) else "idle"
	time_total[key] = float(time_total[key]) + hours
	time_day[key] = float(time_day[key]) + hours


func bump(key: String, n: int = 1) -> void:
	counters[key] = int(counters.get(key, 0)) + n


func counter(key: String) -> int:
	return int(counters.get(key, 0))


## Records the first time a milestone is reached; later calls are ignored. Returns true when newly reached.
func milestone(key: String, day: int, hour: float, detail: String = "") -> bool:
	if milestones.has(key):
		return false
	milestones[key] = {"day": day, "hour": snappedf(hour, 0.01), "detail": detail}
	event(day, hour, "milestone", "%s%s" % [key, (": " + detail) if not detail.is_empty() else ""], {"key": key})
	return true


func event(day: int, hour: float, kind: String, text: String, extra: Dictionary = {}) -> void:
	if events.size() >= max_events:
		return
	var e: Dictionary = {"day": day, "hour": snappedf(hour, 0.01), "kind": kind, "text": text}
	for k: Variant in extra.keys():
		e[k] = extra[k]
	events.append(e)


func anomaly(day: int, hour: float, kind: String, text: String, extra: Dictionary = {}) -> void:
	var a: Dictionary = {"day": day, "hour": snappedf(hour, 0.01), "kind": kind, "text": text}
	for k: Variant in extra.keys():
		a[k] = extra[k]
	anomalies.append(a)
	event(day, hour, "anomaly", "%s: %s" % [kind, text], extra)


func total_income() -> int:
	var n: int = 0
	for c: String in INCOME_CATS:
		n += int(income_total[c])
	return n


func total_expense() -> int:
	var n: int = 0
	for c: String in EXPENSE_CATS:
		n += int(expense_total[c])
	return n


func total_hours() -> float:
	var h: float = 0.0
	for c: String in TIME_CATS:
		h += float(time_total[c])
	return h


## Closes a day: merges the bot's state snapshot with the day's ledger and time buckets and resets them.
func close_day(state_row: Dictionary) -> Dictionary:
	var row: Dictionary = state_row.duplicate(true)
	var inc_sum: int = 0
	var exp_sum: int = 0
	for c: String in INCOME_CATS:
		row["income_" + c] = int(income_day[c])
		inc_sum += int(income_day[c])
	for c: String in EXPENSE_CATS:
		row["expense_" + c] = int(expense_day[c])
		exp_sum += int(expense_day[c])
	row["income_total"] = inc_sum
	row["expense_total"] = exp_sum
	for c: String in TIME_CATS:
		row["time_" + c] = snappedf(float(time_day[c]), 0.01)
	var th: float = total_hours()
	row["idle_share_cum"] = snappedf((float(time_total["idle"]) + float(time_total["searching"])) / th, 0.0001) if th > 0.0 else 0.0
	for k: String in COUNTER_KEYS:
		row[k] = int(counters.get(k, 0))
	daily_rows.append(row)
	_reset_day()
	return row


func ordered_milestones() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k: String in MILESTONE_ORDER:
		if milestones.has(k):
			var m: Dictionary = (milestones[k] as Dictionary).duplicate()
			m["key"] = k
			out.append(m)
	for k: Variant in milestones.keys():
		if not MILESTONE_ORDER.has(String(k)):
			var m2: Dictionary = (milestones[k] as Dictionary).duplicate()
			m2["key"] = String(k)
			out.append(m2)
	return out


func to_csv() -> String:
	if daily_rows.is_empty():
		return ""
	var cols: Array[String] = []
	for k: Variant in daily_rows[0].keys():
		cols.append(String(k))
	for r: Dictionary in daily_rows:
		for k2: Variant in r.keys():
			if not cols.has(String(k2)):
				cols.append(String(k2))
	var lines: PackedStringArray = PackedStringArray()
	lines.append(",".join(PackedStringArray(cols)))
	for r: Dictionary in daily_rows:
		var cells: PackedStringArray = PackedStringArray()
		for c: String in cols:
			cells.append(_csv_cell(r.get(c, "")))
		lines.append(",".join(cells))
	return "\n".join(lines) + "\n"


static func _csv_cell(v: Variant) -> String:
	var s: String = str(v)
	if v is float:
		s = String.num(float(v), 4)
	if s.contains(",") or s.contains("\"") or s.contains("\n"):
		return "\"%s\"" % s.replace("\"", "\"\"")
	return s


func summary_dict() -> Dictionary:
	var th: float = total_hours()
	var shares: Dictionary = {}
	for c: String in TIME_CATS:
		shares[c] = snappedf(float(time_total[c]) / th, 0.0001) if th > 0.0 else 0.0
	return {
		"start_gold": start_gold,
		"income_total": income_total.duplicate(),
		"expense_total": expense_total.duplicate(),
		"income_sum": total_income(),
		"expense_sum": total_expense(),
		"time_hours": time_total.duplicate(),
		"time_share": shares,
		"idle_share": snappedf((float(time_total["idle"]) + float(time_total["searching"])) / th, 0.0001) if th > 0.0 else 0.0,
		"counters": counters.duplicate(),
		"milestones": ordered_milestones(),
		"decision_kinds": decision_kinds.duplicate(),
		"loot_by_kind": loot_by_kind.duplicate(),
		"battles_by_kind": battles_by_kind.duplicate(),
		"quest_outcomes": quest_outcomes.duplicate(true),
		"anomalies": anomalies.duplicate(true),
	}


## Writes daily.csv, run.json and events.jsonl into an absolute OS directory (created if missing).
func write_outputs(abs_dir: String, run_info: Dictionary) -> Dictionary:
	var err: int = DirAccess.make_dir_recursive_absolute(abs_dir)
	if err != OK and not DirAccess.dir_exists_absolute(abs_dir):
		return {"ok": false, "error": "cannot create %s (%d)" % [abs_dir, err]}
	var out: Dictionary = run_info.duplicate(true)
	out["summary"] = summary_dict()
	out["daily"] = daily_rows.duplicate(true)
	var ok_csv: bool = _write_text(abs_dir.path_join("daily.csv"), to_csv())
	var ok_json: bool = _write_text(abs_dir.path_join("run.json"), JSON.stringify(out, "  ", false))
	var ev_lines: PackedStringArray = PackedStringArray()
	for e: Dictionary in events:
		ev_lines.append(JSON.stringify(e, "", false))
	var ok_ev: bool = _write_text(abs_dir.path_join("events.jsonl"), "\n".join(ev_lines) + "\n")
	return {"ok": ok_csv and ok_json and ok_ev, "dir": abs_dir}


static func _write_text(path: String, text: String) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("PlaytestMetrics: cannot write %s" % path)
		return false
	f.store_string(text)
	f.close()
	return true
