class_name CampaignHints
extends RefCounted
## Pure headless-safe Just-in-Time Contextual Hints simulation engine.
## Zero Control / Node / UI dependencies. Reads all definitions, thresholds,
## labels, and copy templates from data/hints.json.

const DATA_PATH: String = "res://data/hints.json"
const MAX_RECENT_SHOWN: int = 5

const VALID_ACTION_TYPES: Array[String] = [
	"open_encyclopedia",
	"focus_nearest",
	"focus_settlement",
	"open_party",
	"open_character",
	"open_quests",
	"open_kingdom",
	"none",
]

const SUPPORTED_EVENT_TRIGGERS: Array[String] = [
	"prisoners_gained",
	"battle_returned",
	"quest_accepted",
	"companion_hired",
	"lord_dialogue_opened",
	"faction_war_involving_player",
	"siege_available",
	"fief_granted",
	"village_raided_seen",
]

const SUPPORTED_UI_TRIGGERS: Array[String] = [
	"settlement_village",
	"tavern",
	"market",
]

const SUPPORTED_STATE_TRIGGERS: Array[String] = [
	"prisoners_heavy",
	"troops_low",
	"speed_slow",
	"overweight",
	"food_low",
	"payday_short",
	"morale_low",
	"upgrade_ready",
	"levelup_points",
	"strong_enemy_chasing",
	"roles_unassigned",
	"renown_contract",
	"alt_click_encyclopedia",
	"camp_speedup",
	"save_reminder",
]

var defs: Array[Dictionary] = []
var _def_by_id: Dictionary = {}
var rules: Dictionary = {}
var speed_labels: Dictionary = {}
var micro_hints: Dictionary = {}

# Global user preferences (loaded/saved via HintPrefsStore)
var seen: Dictionary = {} # hint_id -> int (day_shown) or true
var muted_groups: Dictionary = {} # group_id -> true
var enabled: bool = true

# Per-session queue & throttling (not persisted)
var _queue: Array[Dictionary] = []
var _enqueued_ids: Dictionary = {}
var _shown_today: int = 0
var _last_shown_ms: int = -1000000
var _enqueue_seq: int = 0
var _tutorial_completed_steps: Dictionary = {}
var _recent_shown: Array[Dictionary] = []

# Per-campaign activity trackers (persisted in campaign save via to_dict/load_from_dict)
var last_recruit_day: int = -1
var opened_encyclopedia: bool = false
var manual_saved: bool = false
var last_shown_day: Dictionary = {} # hint_id -> int day (tracks repeat_cooldown_days)

# Transient overworld idle tracker (fed by view layer, not persisted)
var idle_not_camping_sec: float = 0.0


static func get_supported_triggers() -> Array[String]:
	var out: Array[String] = []
	out.append_array(SUPPORTED_EVENT_TRIGGERS)
	out.append_array(SUPPORTED_UI_TRIGGERS)
	out.append_array(SUPPORTED_STATE_TRIGGERS)
	return out


func setup(p_defs: Dictionary) -> void:
	defs.clear()
	_def_by_id.clear()
	rules = (p_defs.get("rules", {}) as Dictionary).duplicate(true) if p_defs.get("rules") is Dictionary else {}
	speed_labels = (p_defs.get("speed_labels", {}) as Dictionary).duplicate(true) if p_defs.get("speed_labels") is Dictionary else {}
	micro_hints = (p_defs.get("micro_hints", {}) as Dictionary).duplicate(true) if p_defs.get("micro_hints") is Dictionary else {}

	var raw_hints: Variant = p_defs.get("hints", [])
	if raw_hints is Array:
		for item: Variant in (raw_hints as Array):
			if item is Dictionary:
				var hd: Dictionary = (item as Dictionary).duplicate(true)
				var hid: String = String(hd.get("id", ""))
				if not hid.is_empty():
					defs.append(hd)
					_def_by_id[hid] = hd

	_queue.clear()
	_enqueued_ids.clear()
	_recent_shown.clear()
	_shown_today = 0
	_last_shown_ms = -1000000
	_enqueue_seq = 0
	idle_not_camping_sec = 0.0
	if not _tutorial_completed_steps.is_empty():
		sync_tutorial_steps(_tutorial_completed_steps)


func reset_campaign_state() -> void:
	## Resets per-campaign runtime & activity state while preserving global user prefs (enabled/seen/muted_groups).
	_queue.clear()
	_enqueued_ids.clear()
	_recent_shown.clear()
	_shown_today = 0
	_last_shown_ms = -1000000
	_enqueue_seq = 0
	last_recruit_day = -1
	opened_encyclopedia = false
	manual_saved = false
	last_shown_day.clear()
	idle_not_camping_sec = 0.0


func apply_prefs(prefs: Dictionary) -> void:
	var clean: Dictionary = HintPrefsStore.sanitize_prefs(prefs)
	enabled = bool(clean.get("enabled", true))
	seen = (clean.get("seen", {}) as Dictionary).duplicate(true)
	muted_groups = (clean.get("muted_groups", {}) as Dictionary).duplicate(true)
	_prune_ineligible_queue()


func export_prefs() -> Dictionary:
	return {
		"enabled": enabled,
		"seen": seen.duplicate(true),
		"muted_groups": muted_groups.duplicate(true),
	}


func get_rule_float(key: String, default_val: float) -> float:
	if rules.has(key):
		return float(rules[key])
	return default_val


func get_rule_int(key: String, default_val: int) -> int:
	if rules.has(key):
		return int(rules[key])
	return default_val


func get_speed_labels() -> Dictionary:
	return speed_labels


func get_micro_hint(key: String, ctx: Dictionary = {}) -> String:
	var tpl: String = String(micro_hints.get(key, ""))
	if tpl.is_empty():
		return ""
	return _fill_template(tpl, ctx)


func get_recent_shown() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item: Dictionary in _recent_shown:
		out.append(item.duplicate(true))
	return out


func get_queue_size() -> int:
	return _queue.size()


func is_queued(hint_id: String) -> bool:
	for entry: Dictionary in _queue:
		if String(entry.get("id", "")) == hint_id:
			return true
	return false


func record_activity(key: String, value: Variant = true) -> void:
	match key:
		"last_recruit_day":
			last_recruit_day = int(value)
		"opened_encyclopedia":
			opened_encyclopedia = bool(value)
		"manual_saved":
			manual_saved = bool(value)
		"idle_not_camping_sec":
			idle_not_camping_sec = maxf(0.0, float(value))


func sync_tutorial_steps(completed_steps: Dictionary) -> void:
	_tutorial_completed_steps = completed_steps.duplicate(true)
	for def: Dictionary in defs:
		var sup_step: String = String(def.get("suppress_if_tutorial_step", ""))
		if not sup_step.is_empty() and bool(_tutorial_completed_steps.get(sup_step, false)):
			var hid: String = String(def.get("id", ""))
			if not seen.has(hid):
				seen[hid] = true
			_remove_from_queue(hid)
			_enqueued_ids.erase(hid)


func notify(event_name: String, ctx: Dictionary = {}, world: Variant = null) -> void:
	if not enabled or event_name.is_empty():
		return
	for def: Dictionary in defs:
		if String(def.get("kind", "")) != "event":
			continue
		if String(def.get("trigger", "")) != event_name:
			continue
		if not _is_eligible(def, world):
			continue
		var params: Dictionary = def.get("params", {}) as Dictionary if def.get("params") is Dictionary else {}
		if not _check_event_params(event_name, ctx, params):
			continue
		_enqueue(def, ctx)


func notify_ui(panel: String, ctx: Dictionary = {}, world: Variant = null) -> void:
	if not enabled or panel.is_empty():
		return
	for def: Dictionary in defs:
		if String(def.get("kind", "")) != "ui":
			continue
		if String(def.get("trigger", "")) != panel:
			continue
		if not _is_eligible(def, world):
			continue
		_enqueue(def, ctx)


func evaluate_state(world: Variant) -> void:
	if not enabled or world == null:
		return
	var cw: CampaignWorld = world as CampaignWorld
	if cw == null or cw.player == null:
		return
	# min_day_for_state_hints = 1 skips Day 1 (elapsed_days == 0, campaign_hours < 24.0)
	var min_elapsed: int = get_rule_int("min_day_for_state_hints", 1)
	var elapsed_days: int = int(floor(cw.campaign_hours / 24.0))
	if elapsed_days < min_elapsed:
		return

	for def: Dictionary in defs:
		if String(def.get("kind", "")) != "state":
			continue
		if not _is_eligible(def, cw):
			continue
		var trigger: String = String(def.get("trigger", ""))
		var params: Dictionary = def.get("params", {}) as Dictionary if def.get("params") is Dictionary else {}
		var ctx: Dictionary = _eval_state_trigger(trigger, cw, params)
		if not ctx.is_empty():
			_enqueue(def, ctx)


func pop_ready(now_ms: int, context: String, world: Variant, tutorial_active: bool = false) -> Dictionary:
	if not enabled or tutorial_active or context.is_empty():
		return {}
	var max_day: int = get_rule_int("max_per_game_day", 3)
	if _shown_today >= max_day:
		return {}
	var cd_ms: int = int(round(get_rule_float("global_cooldown_sec", 40.0) * 1000.0))
	if now_ms - _last_shown_ms < cd_ms:
		return {}
	if _queue.is_empty():
		return {}

	var cw: CampaignWorld = world as CampaignWorld if world is CampaignWorld else null

	# Refresh effective priorities (in case tutorial step demoted a hint) and sort descending
	for entry: Dictionary in _queue:
		var eid: String = String(entry.get("id", ""))
		var def_opt: Dictionary = _def_by_id.get(eid, {}) as Dictionary
		if not def_opt.is_empty():
			entry["priority"] = _effective_priority(def_opt)
	_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: int = int(a.get("priority", 0))
		var pb: int = int(b.get("priority", 0))
		if pa != pb:
			return pa > pb
		return int(a.get("enqueued_seq", 0)) < int(b.get("enqueued_seq", 0))
	)

	var idx: int = 0
	while idx < _queue.size():
		var entry: Dictionary = _queue[idx]
		var hid: String = String(entry.get("id", ""))
		var def: Dictionary = _def_by_id.get(hid, {}) as Dictionary
		if def.is_empty() or not _is_eligible_for_pop(def, cw):
			_queue.remove_at(idx)
			_enqueued_ids.erase(hid)
			continue

		var e_ctx: String = String(entry.get("context", "map"))
		if e_ctx != "any" and e_ctx != context:
			idx += 1
			continue

		if not _still_valid(entry, def, cw):
			_queue.remove_at(idx)
			_enqueued_ids.erase(hid)
			continue

		_queue.remove_at(idx)
		_last_shown_ms = now_ms
		_shown_today += 1
		var cur_day: int = cw.get_current_day() if cw != null else 1
		last_shown_day[hid] = cur_day
		_record_recent(entry, cur_day)
		return entry.duplicate(true)

	return {}


func dismiss(id: String, day: int = 1) -> void:
	if id.is_empty():
		return
	_remove_from_queue(id)
	_enqueued_ids.erase(id)
	last_shown_day[id] = day
	var def: Dictionary = _def_by_id.get(id, {}) as Dictionary
	if def.is_empty() or bool(def.get("once", true)):
		seen[id] = day


func mute(group: String) -> void:
	if group.is_empty():
		return
	muted_groups[group] = true
	for i: int in range(_queue.size() - 1, -1, -1):
		var entry: Dictionary = _queue[i]
		if String(entry.get("group", "")) == group:
			var hid: String = String(entry.get("id", ""))
			_queue.remove_at(i)
			_enqueued_ids.erase(hid)


func reset_all() -> void:
	seen.clear()
	muted_groups.clear()
	last_shown_day.clear()
	_tutorial_completed_steps.clear()
	_queue.clear()
	_enqueued_ids.clear()
	_recent_shown.clear()
	_shown_today = 0
	_last_shown_ms = -1000000
	_enqueue_seq = 0


func on_new_day() -> void:
	_shown_today = 0


func to_dict() -> Dictionary:
	## Persists only per-campaign activity trackers (global prefs live in HintPrefsStore).
	return {
		"last_recruit_day": last_recruit_day,
		"opened_encyclopedia": opened_encyclopedia,
		"manual_saved": manual_saved,
		"last_shown_day": last_shown_day.duplicate(true),
	}


func load_from_dict(d: Dictionary) -> void:
	## Restores per-campaign activity trackers; clears unshown queue without marking seen.
	_queue.clear()
	_enqueued_ids.clear()
	_recent_shown.clear()
	_shown_today = 0
	_last_shown_ms = -1000000
	idle_not_camping_sec = 0.0
	if d.is_empty():
		last_recruit_day = -1
		opened_encyclopedia = false
		manual_saved = false
		last_shown_day.clear()
		return
	last_recruit_day = int(d.get("last_recruit_day", -1))
	opened_encyclopedia = bool(d.get("opened_encyclopedia", false))
	manual_saved = bool(d.get("manual_saved", false))
	last_shown_day.clear()
	var lsd_var: Variant = d.get("last_shown_day", {})
	if lsd_var is Dictionary:
		var lsd: Dictionary = lsd_var as Dictionary
		for k_var: Variant in lsd.keys():
			var k: String = String(k_var)
			if not k.is_empty():
				last_shown_day[k] = int(lsd[k_var])


# =========================================================================
# Speed Breakdown Tooltip Formatter (Pure Static Function)
# =========================================================================

static func format_speed_breakdown(
	breakdown: Dictionary,
	labels: Dictionary,
	terrain_name: String = "",
	cav_pct: int = -1,
	foot_mounts: int = 0,
	morale_val: int = -1,
	troop_count: int = 0,
	prisoner_count: int = 0
) -> String:
	var lines: PackedStringArray = PackedStringArray()
	var total: float = float(breakdown.get("total", 0.0))
	var header_tpl: String = String(labels.get("header", "行军速度 {total}"))
	lines.append(header_tpl.replace("{total}", "%.1f" % total))

	# Positive contributions
	var base_v: float = float(breakdown.get("base", 0.0))
	if absf(base_v) >= 0.05:
		lines.append("  %s  +%.1f" % [String(labels.get("base", "基础")), base_v])

	var cav_v: float = float(breakdown.get("cavalry_bonus", 0.0))
	if cav_v >= 0.05:
		var cav_lbl: String = String(labels.get("cavalry_bonus", "骑兵比例 ({pct}%)")).replace("{pct}", str(cav_pct)) if cav_pct >= 0 else String(labels.get("cavalry_bonus_plain", "骑兵比例"))
		lines.append("  %s  +%.1f" % [cav_lbl, cav_v])

	var foot_v: float = float(breakdown.get("foot_mount_bonus", 0.0))
	if foot_v >= 0.05:
		var foot_lbl: String = String(labels.get("foot_mount_bonus", "步兵骑乘 ({count} 匹)")).replace("{count}", str(foot_mounts)) if foot_mounts > 0 else String(labels.get("foot_mount_bonus_plain", "步兵骑乘"))
		lines.append("  %s  +%.1f" % [foot_lbl, foot_v])

	var scout_v: float = float(breakdown.get("scouting_bonus", 0.0))
	if scout_v >= 0.05:
		lines.append("  %s  +%.1f" % [String(labels.get("scouting_bonus", "向导技能")), scout_v])

	var morale_v: float = float(breakdown.get("morale_bonus", 0.0))
	if morale_v >= 0.05:
		var mor_lbl: String = String(labels.get("morale_bonus", "士气 {morale}")).replace("{morale}", str(morale_val)) if morale_val >= 0 else String(labels.get("morale_bonus_plain", "士气"))
		lines.append("  %s  +%.1f" % [mor_lbl, morale_v])

	# Negative drags
	var neg_rows: Array[Dictionary] = []
	if morale_v <= -0.05:
		var mor_neg_lbl: String = String(labels.get("morale_bonus", "士气 {morale}")).replace("{morale}", str(morale_val)) if morale_val >= 0 else String(labels.get("morale_bonus_plain", "士气"))
		neg_rows.append({"label": mor_neg_lbl, "mag": absf(morale_v)})

	var size_p: float = float(breakdown.get("size_penalty", 0.0))
	if size_p >= 0.05:
		var size_lbl: String = String(labels.get("size_penalty", "兵力 {count} 人")).replace("{count}", str(troop_count)) if troop_count > 0 else String(labels.get("size_penalty_plain", "兵力规模"))
		neg_rows.append({"label": size_lbl, "mag": size_p})

	var pris_p: float = float(breakdown.get("prisoner_penalty", 0.0))
	if pris_p >= 0.05:
		var pris_lbl: String = String(labels.get("prisoner_penalty", "俘虏 {count} 人")).replace("{count}", str(prisoner_count)) if prisoner_count > 0 else String(labels.get("prisoner_penalty_plain", "俘虏拖累"))
		neg_rows.append({"label": pris_lbl, "mag": pris_p})

	var wound_p: float = float(breakdown.get("wound_penalty", 0.0))
	if wound_p >= 0.05:
		neg_rows.append({"label": String(labels.get("wound_penalty", "伤员")), "mag": wound_p})

	var over_p: float = float(breakdown.get("overweight_penalty", 0.0))
	if over_p >= 0.05:
		neg_rows.append({"label": String(labels.get("overweight_penalty", "超重")), "mag": over_p})

	var herd_p: float = float(breakdown.get("herd_penalty", 0.0))
	if herd_p >= 0.05:
		neg_rows.append({"label": String(labels.get("herd_penalty", "牲口群")), "mag": herd_p})

	var terrain_m: float = float(breakdown.get("terrain_mult", 1.0))
	var has_terrain: bool = absf(terrain_m - 1.0) >= 0.005

	if not neg_rows.is_empty() or has_terrain:
		lines.append("  %s" % String(labels.get("separator", "─────────────")))

	var worst_idx: int = -1
	var worst_mag: float = 0.0
	for i: int in range(neg_rows.size()):
		var mag: float = float(neg_rows[i]["mag"])
		if mag > worst_mag:
			worst_mag = mag
			worst_idx = i

	var worst_tag: String = String(labels.get("worst_drag_tag", "← 最大拖累"))
	for i: int in range(neg_rows.size()):
		var row: Dictionary = neg_rows[i]
		var suffix: String = ("   %s" % worst_tag) if i == worst_idx else ""
		lines.append("  %s  -%.1f%s" % [String(row["label"]), float(row["mag"]), suffix])

	if has_terrain:
		var t_lbl: String = String(labels.get("terrain_mult", "地形：{terrain}")).replace("{terrain}", terrain_name) if not terrain_name.is_empty() else String(labels.get("terrain_mult_plain", "地形修正"))
		lines.append("  %s  ×%.2f" % [t_lbl, terrain_m])

	var footer: String = String(labels.get("footer", "详见百科：战团职务与负重"))
	if not footer.is_empty():
		lines.append(footer)

	return "\n".join(lines)


# =========================================================================
# Internal Eligibility, Enqueue, Re-validation & State Evaluators
# =========================================================================

func _effective_priority(def: Dictionary) -> int:
	var demote_step: String = String(def.get("demote_priority_if_tutorial_step", ""))
	if not demote_step.is_empty() and bool(_tutorial_completed_steps.get(demote_step, false)):
		return int(def.get("demoted_priority", 20))
	return int(def.get("priority", 50))


func _is_eligible(def: Dictionary, world: Variant) -> bool:
	var hid: String = String(def.get("id", ""))
	if _enqueued_ids.has(hid):
		return false
	return _is_eligible_for_pop(def, world)


func _is_eligible_for_pop(def: Dictionary, world: Variant) -> bool:
	if not enabled:
		return false
	var hid: String = String(def.get("id", ""))
	var grp: String = String(def.get("group", ""))
	if hid.is_empty() or muted_groups.has(grp):
		return false
	var cw: CampaignWorld = world as CampaignWorld if world is CampaignWorld else null
	if bool(def.get("skip_in_tutorial_campaign", false)) and cw != null and cw.is_tutorial_campaign:
		return false
	var sup_step: String = String(def.get("suppress_if_tutorial_step", ""))
	if not sup_step.is_empty() and bool(_tutorial_completed_steps.get(sup_step, false)):
		return false
	if bool(def.get("once", true)):
		if seen.has(hid):
			return false
	else:
		var cd_days: int = int(def.get("repeat_cooldown_days", 0))
		if cd_days > 0 and cw != null:
			var cur_day: int = cw.get_current_day()
			if last_shown_day.has(hid) and (cur_day - int(last_shown_day[hid])) < cd_days:
				return false
	return true


func _check_event_params(event_name: String, ctx: Dictionary, params: Dictionary) -> bool:
	match event_name:
		"prisoners_gained":
			return int(ctx.get("count", 0)) > 0
		"battle_returned":
			var min_ratio: float = float(params.get("min_wounded_ratio", 0.25))
			var wounded_n: int = int(ctx.get("n", 0))
			var ratio: float = float(ctx.get("wounded_ratio", 0.0))
			return wounded_n > 0 and ratio >= min_ratio
		_:
			return true


func _enqueue(def: Dictionary, ctx: Dictionary) -> void:
	var hid: String = String(def.get("id", ""))
	if hid.is_empty() or _enqueued_ids.has(hid):
		return
	var entry: Dictionary = _build_entry(def, ctx)
	_enqueue_seq += 1
	entry["enqueued_seq"] = _enqueue_seq
	_queue.append(entry)
	_enqueued_ids[hid] = true


func _build_entry(def: Dictionary, ctx: Dictionary) -> Dictionary:
	var action_raw: Dictionary = (def.get("action", {}) as Dictionary).duplicate(true) if def.get("action") is Dictionary else {"type": "none", "arg": "", "label_zh": ""}
	action_raw["arg"] = _fill_template(String(action_raw.get("arg", "")), ctx)
	action_raw["label_zh"] = _fill_template(String(action_raw.get("label_zh", "")), ctx)
	var title_str: String = _fill_template(String(def.get("title_zh", "")), ctx)
	var text_str: String = _fill_template(String(def.get("text_zh", "")), ctx)
	return {
		"id": String(def.get("id", "")),
		"group": String(def.get("group", "")),
		"kind": String(def.get("kind", "")),
		"trigger": String(def.get("trigger", "")),
		"priority": _effective_priority(def),
		"title": title_str,
		"title_zh": title_str,
		"text": text_str,
		"text_zh": text_str,
		"concept": String(def.get("concept", "")),
		"action": action_raw,
		"highlight": String(def.get("highlight", "")),
		"context": String(def.get("context", "map")),
		"pause": bool(def.get("pause", false)),
		"once": bool(def.get("once", true)),
	}


func _still_valid(entry: Dictionary, def: Dictionary, world: CampaignWorld) -> bool:
	var kind: String = String(def.get("kind", ""))
	if kind == "state":
		if world == null or world.player == null:
			return true
		var trigger: String = String(def.get("trigger", ""))
		var params: Dictionary = def.get("params", {}) as Dictionary if def.get("params") is Dictionary else {}
		var fresh_ctx: Dictionary = _eval_state_trigger(trigger, world, params)
		if fresh_ctx.is_empty():
			return false
		# Refresh dynamic placeholders with current values
		var refreshed: Dictionary = _build_entry(def, fresh_ctx)
		entry["title"] = refreshed["title"]
		entry["title_zh"] = refreshed["title_zh"]
		entry["text"] = refreshed["text"]
		entry["text_zh"] = refreshed["text_zh"]
		entry["action"] = refreshed["action"]
		return true
	elif kind == "event" and world != null and world.player != null:
		var trigger: String = String(def.get("trigger", ""))
		if trigger == "prisoners_gained" and world.player.get_total_prisoners() <= 0:
			return false
		if trigger == "battle_returned" and world.player.get_wounded_troops() <= 0:
			return false
	return true


func _remove_from_queue(hid: String) -> void:
	for i: int in range(_queue.size() - 1, -1, -1):
		if String(_queue[i].get("id", "")) == hid:
			_queue.remove_at(i)


func _prune_ineligible_queue() -> void:
	for i: int in range(_queue.size() - 1, -1, -1):
		var hid: String = String(_queue[i].get("id", ""))
		var def: Dictionary = _def_by_id.get(hid, {}) as Dictionary
		if def.is_empty() or not _is_eligible_for_pop(def, null):
			_queue.remove_at(i)
			_enqueued_ids.erase(hid)


func _record_recent(entry: Dictionary, day: int) -> void:
	var hid: String = String(entry.get("id", ""))
	for i: int in range(_recent_shown.size() - 1, -1, -1):
		if String(_recent_shown[i].get("id", "")) == hid:
			_recent_shown.remove_at(i)
	_recent_shown.push_front({
		"id": hid,
		"title_zh": String(entry.get("title_zh", "")),
		"concept": String(entry.get("concept", "")),
		"day": day,
	})
	while _recent_shown.size() > MAX_RECENT_SHOWN:
		_recent_shown.pop_back()


static func _fill_template(tpl: String, ctx: Dictionary) -> String:
	if tpl.is_empty() or ctx.is_empty():
		return tpl
	var out: String = tpl
	for k_var: Variant in ctx.keys():
		var token: String = "{%s}" % String(k_var)
		if out.find(token) != -1:
			out = out.replace(token, str(ctx[k_var]))
	return out


func _eval_state_trigger(trigger: String, world: CampaignWorld, params: Dictionary) -> Dictionary:
	match trigger:
		"prisoners_heavy":
			return _st_prisoners_heavy(world, params)
		"troops_low":
			return _st_troops_low(world, params)
		"speed_slow":
			return _st_speed_slow(world, params)
		"overweight":
			return _st_overweight(world, params)
		"food_low":
			return _st_food_low(world, params)
		"payday_short":
			return _st_payday_short(world, params)
		"morale_low":
			return _st_morale_low(world, params)
		"upgrade_ready":
			return _st_upgrade_ready(world, params)
		"levelup_points":
			return _st_levelup_points(world, params)
		"strong_enemy_chasing":
			return _st_strong_enemy_chasing(world, params)
		"roles_unassigned":
			return _st_roles_unassigned(world, params)
		"renown_contract":
			return _st_renown_contract(world, params)
		"alt_click_encyclopedia":
			return _st_alt_click_encyclopedia(world, params)
		"camp_speedup":
			return _st_camp_speedup(world, params)
		"save_reminder":
			return _st_save_reminder(world, params)
		_:
			return {}


func _find_nearest_friendly_settlement(world: CampaignWorld, kind: String) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = INF
	var fallback: CampaignSettlement = null
	var fb_d: float = INF
	for s: CampaignSettlement in world.settlements:
		if s.kind != kind:
			continue
		var d: float = s.pos.distance_squared_to(world.player.pos)
		if d < fb_d:
			fb_d = d
			fallback = s
		if not world.is_faction_hostile_to_player(s.faction_id) and d < best_d:
			best_d = d
			best = s
	return best if best != null else fallback


func _find_nearest_recruit_village(world: CampaignWorld) -> CampaignSettlement:
	var best: CampaignSettlement = null
	var best_d: float = INF
	for s: CampaignSettlement in world.settlements:
		if s.kind != "village" or s.recruits_available <= 0:
			continue
		if world.is_settlement_raided(s) or world.is_faction_hostile_to_player(s.faction_id):
			continue
		var d: float = s.pos.distance_squared_to(world.player.pos)
		if d < best_d:
			best_d = d
			best = s
	return best


func _get_player_speed_breakdown(world: CampaignWorld) -> Dictionary:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var feat: Dictionary = world.terrain.get_terrain_features(p.pos.x, p.pos.y)
	return p.get_map_speed_breakdown(
		world.registry,
		float(feat.get("move_speed_mult", 1.0)),
		world.item_catalog,
		mods,
		feat,
		world.rules
	)


func _st_prisoners_heavy(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var p: CampaignParty = world.player
	var count: int = p.get_total_prisoners()
	if count <= 0:
		return {}
	var mods: Dictionary = world.get_player_modifiers()
	var limit: int = maxi(1, p.get_prisoner_limit(world.rules, mods))
	var bd: Dictionary = _get_player_speed_breakdown(world)
	var pen: float = float(bd.get("prisoner_penalty", 0.0))
	var cap_ratio: float = float(params.get("capacity_ratio", 0.7))
	var min_pen: float = float(params.get("min_penalty", 0.5))
	if float(count) < float(limit) * cap_ratio and pen < min_pen:
		return {}
	var town: CampaignSettlement = _find_nearest_friendly_settlement(world, "town")
	return {
		"pen": "%.1f" % pen,
		"town": town.name_zh if town != null else "附近城镇",
		"count": str(count),
	}


func _st_troops_low(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var day: int = world.get_current_day()
	if day < int(params.get("min_day", 2)):
		return {}
	var p: CampaignParty = world.player
	var ready: int = p.get_ready_troops()
	if ready >= int(params.get("max_ready_troops", 12)):
		return {}
	var no_rec_days: int = int(params.get("no_recruit_days", 7))
	if last_recruit_day >= 0 and (day - last_recruit_day) < no_rec_days:
		return {}
	var village: CampaignSettlement = _find_nearest_recruit_village(world)
	if village == null:
		return {}
	var cost_u: int = world.get_effective_village_recruit_cost(village)
	var min_aff: int = int(params.get("min_recruits_affordable", 5))
	if p.gold < cost_u * min_aff:
		return {}
	return {
		"n": str(ready),
		"village": village.name_zh,
		"village_id": village.id,
	}


func _st_speed_slow(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var bd: Dictionary = _get_player_speed_breakdown(world)
	var terrain_m: float = float(bd.get("terrain_mult", 1.0))
	var unburdened_pre: float = (
		float(bd.get("base", 5.6))
		+ float(bd.get("cavalry_bonus", 0.0))
		+ float(bd.get("foot_mount_bonus", 0.0))
		+ float(bd.get("scouting_bonus", 0.0))
		+ maxf(0.0, float(bd.get("morale_bonus", 0.0)))
		- float(bd.get("size_penalty", 0.0))
	)
	var unburdened: float = maxf(CampaignParty.MAP_SPEED_MIN_SPEED, unburdened_pre * terrain_m)
	var cur_spd: float = float(bd.get("total", 0.0))
	var ratio_thr: float = float(params.get("ratio_threshold", 0.75))
	if cur_spd >= unburdened * ratio_thr:
		return {}

	var drags: Dictionary = {
		"prisoner_penalty": float(bd.get("prisoner_penalty", 0.0)),
		"wound_penalty": float(bd.get("wound_penalty", 0.0)),
		"overweight_penalty": float(bd.get("overweight_penalty", 0.0)),
		"herd_penalty": float(bd.get("herd_penalty", 0.0)),
		"morale_penalty": maxf(0.0, -float(bd.get("morale_bonus", 0.0))),
	}
	var worst_key: String = ""
	var worst_val: float = 0.0
	for k_var: Variant in drags.keys():
		var k: String = String(k_var)
		var v: float = float(drags[k])
		if v > worst_val:
			worst_val = v
			worst_key = k
	if worst_val < float(params.get("min_drag", 0.5)) or worst_key.is_empty():
		return {}

	var cause_map: Dictionary = speed_labels.get("cause_names", {}) as Dictionary if speed_labels.get("cause_names") is Dictionary else {}
	var cause_zh: String = String(cause_map.get(worst_key, worst_key))
	return {
		"cause": cause_zh,
		"value": "%.1f" % worst_val,
	}


func _st_overweight(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var bd: Dictionary = _get_player_speed_breakdown(world)
	var pen: float = float(bd.get("overweight_penalty", 0.0))
	if pen < float(params.get("min_penalty", 0.01)):
		return {}
	return {"pen": "%.1f" % pen}


func _st_food_low(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var p: CampaignParty = world.player
	var rations: float = p.get_total_food_rations(world.item_catalog)
	if rations <= 0.01:
		return {}
	var mods: Dictionary = world.get_player_modifiers()
	var camping: bool = world.waiting_in_camp or not world.sieges.get_player_siege(world).is_empty()
	var days_left: float = p.get_food_days_remaining(world.rules, world.item_catalog, mods, camping)
	if days_left >= float(params.get("max_days", 2.0)):
		return {}
	var town: CampaignSettlement = _find_nearest_friendly_settlement(world, "town")
	return {
		"days": "%.1f" % days_left,
		"town": town.name_zh if town != null else "附近城镇",
	}


func _st_payday_short(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var days_left: int = world.get_days_until_payroll()
	if days_left > int(params.get("max_days", 2)):
		return {}
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var wage: int = p.get_weekly_wage(world.registry, world.rules, mods) + world.garrison.player_weekly_wage(world)
	if wage <= 0 or p.gold >= wage:
		return {}
	return {
		"days": str(days_left),
		"wage": str(wage),
		"gold": str(p.gold),
	}


func _st_morale_low(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var p: CampaignParty = world.player
	if p.morale >= float(params.get("max_morale", 40.0)):
		return {}
	return {"morale": "%d" % int(round(p.morale))}


func _st_upgrade_ready(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var total_up: int = 0
	for st: Dictionary in p.troops:
		var uid: String = String(st.get("unit_id", ""))
		var can_n: int = p.get_upgradable_count(uid, world.registry, world.rules)
		if can_n <= 0:
			continue
		var udef: Dictionary = world.registry.get_unit(uid)
		var upgrades: Array = udef.get("upgrade_to", []) as Array
		var affordable: bool = false
		for target_var: Variant in upgrades:
			if p.gold >= p.get_upgrade_gold_cost(uid, world.registry, world.rules, String(target_var), mods):
				affordable = true
				break
		if affordable:
			total_up += can_n
	if total_up < int(params.get("min_count", 1)):
		return {}
	return {"n": str(total_up)}


func _st_levelup_points(world: CampaignWorld, _params: Dictionary) -> Dictionary:
	var ph: CampaignHero = world.player.get_player_hero()
	if ph == null or not ph.alive:
		return {}
	var pts: int = ph.attribute_points + ph.focus_points
	if pts <= 0:
		return {}
	return {"n": str(pts), "level": str(ph.level)}


func _st_strong_enemy_chasing(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var p: CampaignParty = world.player
	var p_str: float = maxf(1.0, p.get_combat_strength(world.registry, world.hero_rules))
	var ratio_req: float = float(params.get("min_strength_ratio", 2.0))
	var max_dist: float = float(params.get("max_distance", 16.0))
	for group_list: Array in [world.bandits, world.lords]:
		for foe_var: Variant in group_list:
			var foe: CampaignParty = foe_var as CampaignParty
			if foe == null or not foe.is_active_on_map() or foe.is_in_overworld_battle():
				continue
			if not world.is_party_hostile_to_player(foe):
				continue
			var chasing: bool = (foe.ai_state == "chase") or (foe.target_party_id == p.id)
			if not chasing:
				continue
			if p.pos.distance_to(foe.pos) > max_dist:
				continue
			var foe_str: float = foe.get_combat_strength(world.registry, world.hero_rules)
			if foe_str >= p_str * ratio_req:
				return {"enemy": foe.name_zh}
	return {}


func _st_roles_unassigned(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var day: int = world.get_current_day()
	if day < int(params.get("min_day", 5)):
		return {}
	var p: CampaignParty = world.player
	var comp_n: int = 0
	for h: CampaignHero in p.heroes:
		if h.alive and not h.is_player:
			comp_n += 1
	if comp_n < int(params.get("min_companions", 1)):
		return {}
	for rid_var: Variant in p.party_roles.keys():
		if not String(p.party_roles[rid_var]).is_empty():
			return {}
	return {"n": str(comp_n)}


func _st_renown_contract(world: CampaignWorld, _params: Dictionary) -> Dictionary:
	if world.is_tutorial_campaign or not world.diplomacy.enabled:
		return {}
	if world.diplomacy.player_status != "free":
		return {}
	var min_renown: int = int(world.diplomacy.rank_cfg("mercenary").get("min_renown", 40))
	if world.player.renown < min_renown:
		return {}
	return {"renown": str(world.player.renown)}


func _st_alt_click_encyclopedia(world: CampaignWorld, params: Dictionary) -> Dictionary:
	if opened_encyclopedia:
		return {}
	var day: int = world.get_current_day()
	if day < int(params.get("min_day", 3)):
		return {}
	return {"day": str(day)}


func _st_camp_speedup(world: CampaignWorld, params: Dictionary) -> Dictionary:
	var req_sec: float = float(params.get("idle_sec", get_rule_float("camp_idle_sec", 30.0)))
	if idle_not_camping_sec < req_sec:
		return {}
	if world.waiting_in_camp or world.player.is_moving or not world.resting_settlement_id.is_empty():
		return {}
	return {"sec": "%d" % int(round(idle_not_camping_sec))}


func _st_save_reminder(world: CampaignWorld, params: Dictionary) -> Dictionary:
	if manual_saved:
		return {}
	var day: int = world.get_current_day()
	if day < int(params.get("min_day", 5)):
		return {}
	return {"day": str(day)}
