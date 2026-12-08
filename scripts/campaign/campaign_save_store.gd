class_name CampaignSaveStore
extends RefCounted
## Pure headless-safe campaign serialization, schema migration, atomic save writes,
## previous-version (.bak) backup rotation, and fallback recovery.

const DEFAULT_SAVE_PATH: String = "user://empty_crown_campaign_save.json"
const TUTORIAL_SAVE_PATH: String = "user://empty_crown_tutorial_save.json"
const LEGACY_SAVE_PATH: String = "user://calardia_campaign_save.json"
const AUTO_SLOT_ID: String = "autosave"
const MANUAL_SLOT_COUNT: int = 5
const ALL_FORMAL_SLOT_IDS: Array[String] = ["autosave", "slot_1", "slot_2", "slot_3", "slot_4", "slot_5"]
const SLOT_IDS: Array[String] = ["autosave", "slot_1", "slot_2", "slot_3", "slot_4", "slot_5", "tutorial"]
const WORLD_EXPANSION_SCHEMA_VERSION: int = 4
const CURRENT_SAVE_SCHEMA_VERSION: int = 12


static func get_backup_path(path: String) -> String:
	return path + ".bak"


static func get_temp_path(path: String) -> String:
	return path + ".tmp"


static func is_valid_slot_id(slot_id: String) -> bool:
	return SLOT_IDS.has(slot_id)


static func get_slot_path(slot_id: String) -> String:
	if slot_id == AUTO_SLOT_ID:
		return DEFAULT_SAVE_PATH
	if slot_id == "tutorial":
		return TUTORIAL_SAVE_PATH
	if slot_id.begins_with("slot_"):
		var suffix: String = slot_id.substr(5)
		if suffix.is_valid_int():
			var idx: int = int(suffix)
			if idx >= 1 and idx <= MANUAL_SLOT_COUNT:
				return "user://empty_crown_save_slot_%d.json" % idx
	return ""


static func get_slot_title_zh(slot_id: String) -> String:
	if slot_id == AUTO_SLOT_ID:
		return "自动 / 快速存档 (F5)"
	if slot_id == "tutorial":
		return "独立教程存档槽"
	if slot_id.begins_with("slot_"):
		var suffix: String = slot_id.substr(5)
		if suffix.is_valid_int():
			var idx: int = int(suffix)
			if idx >= 1 and idx <= MANUAL_SLOT_COUNT:
				return "手动存档槽 %d" % idx
	return "未知存档槽"


static func _infer_slot_id_from_path(path: String) -> String:
	if path == DEFAULT_SAVE_PATH:
		return AUTO_SLOT_ID
	if path == TUTORIAL_SAVE_PATH:
		return "tutorial"
	for idx: int in range(1, MANUAL_SLOT_COUNT + 1):
		if path == "user://empty_crown_save_slot_%d.json" % idx:
			return "slot_%d" % idx
	return ""


static func _build_save_meta(world: CampaignWorld, slot_id: String, note_zh: String = "") -> Dictionary:
	var p: CampaignParty = world.player
	var mods: Dictionary = world.get_player_modifiers()
	var party_lim: int = p.get_party_limit(world.rules, mods)
	var standing: String = "自由佣兵团"
	if world.diplomacy != null and world.registry != null:
		if world.diplomacy.player_status == "king" and world.diplomacy.player_liege == CampaignCrown.REALM_ID and world.crown != null:
			standing = "%s君主" % _extract_crown_realm_name({"faction": world.crown.faction})
		else:
			standing = world.diplomacy.get_status_label_zh(world.registry)
	return {
		"slot_id": slot_id,
		"note_zh": note_zh.strip_edges(),
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"saved_at_text": Time.get_datetime_string_from_system(false, true),
		"warband_name": p.name_zh,
		"faction_id": p.faction_id,
		"color_hex": p.color_hex,
		"day": world.get_current_day(),
		"gold": p.gold,
		"troops": p.get_total_troops(),
		"party_limit": party_lim,
		"renown": p.renown,
		"standing_zh": standing,
	}


static func has_save_file(path: String = DEFAULT_SAVE_PATH) -> bool:
	if path.is_empty():
		return false
	for cand: String in _candidate_load_paths(path):
		if FileAccess.file_exists(cand):
			return true
	return false


static func has_slot(slot_id: String) -> bool:
	if not is_valid_slot_id(slot_id):
		return false
	return has_save_file(get_slot_path(slot_id))


static func has_any_formal_save() -> bool:
	for slot_id: String in ALL_FORMAL_SLOT_IDS:
		if has_save_file(get_slot_path(slot_id)):
			return true
	return false


static func _extract_crown_realm_name(crown_d: Dictionary) -> String:
	var fac_v: Variant = crown_d.get("faction", {})
	if fac_v is Dictionary:
		var name_from_fac: String = String((fac_v as Dictionary).get("name_zh", "")).strip_edges()
		if not name_from_fac.is_empty():
			return name_from_fac
	var legacy_name: String = String(crown_d.get("realm_name_zh", "")).strip_edges()
	if not legacy_name.is_empty():
		return legacy_name
	return "玩家王国"


static func _derive_legacy_standing_zh(dip: Dictionary, crown_d: Dictionary, registry: DataRegistry) -> String:
	var status: String = String(dip.get("player_status", "free"))
	var liege: String = String(dip.get("player_liege", ""))
	if status == "free" or liege.is_empty():
		return "自由佣兵团"
	var fname: String = liege
	if liege == CampaignCrown.REALM_ID:
		fname = _extract_crown_realm_name(crown_d)
	elif registry != null:
		fname = String(registry.get_faction(liege).get("name_zh", liege))
	if status == "king":
		return "%s君主" % fname
	return "%s%s" % [fname, "封臣" if status == "vassal" else "雇佣兵"]


static func _get_slot_modified_time(path: String) -> int:
	if path.is_empty():
		return 0
	for cand: String in _candidate_load_paths(path):
		if FileAccess.file_exists(cand):
			return int(FileAccess.get_modified_time(cand))
	return 0


static func peek_slot_info(slot_id: String, registry: DataRegistry = null) -> Dictionary:
	var valid_slot: bool = is_valid_slot_id(slot_id)
	var path: String = get_slot_path(slot_id) if valid_slot else ""
	var has_backup: bool = (not path.is_empty()) and FileAccess.file_exists(get_backup_path(path))
	var info: Dictionary = {
		"slot_id": slot_id,
		"path": path,
		"title_zh": get_slot_title_zh(slot_id),
		"exists": false,
		"has_backup": has_backup,
		"warband_name": "",
		"faction_id": "",
		"faction_name_zh": "",
		"color_hex": "#D4A338",
		"day": 0,
		"gold": 0,
		"troops": 0,
		"party_limit": 0,
		"renown": 0,
		"standing_zh": "",
		"saved_at_unix": 0,
		"saved_at_text": "",
		"note_zh": "",
		"source_path": "",
		"source_mtime": 0,
		"file_mtime": 0,
		"recovered_from_backup": false,
	}
	if not valid_slot or path.is_empty():
		return info
	var parsed: Dictionary = {}
	var source_path: String = ""
	for cand: String in _candidate_load_paths(path):
		if not FileAccess.file_exists(cand):
			continue
		var d: Dictionary = _read_json_dict(cand)
		if d.is_empty():
			continue
		var cand_player: Variant = d.get("player", null)
		if not (cand_player is Dictionary) or (cand_player as Dictionary).is_empty():
			continue
		parsed = d
		source_path = cand
		break
	if parsed.is_empty():
		return info

	var meta: Dictionary = parsed.get("save_meta", {}) as Dictionary if parsed.get("save_meta") is Dictionary else {}
	var pd: Dictionary = parsed.get("player", {}) as Dictionary if parsed.get("player") is Dictionary else {}
	var dip: Dictionary = parsed.get("diplomacy", {}) as Dictionary if parsed.get("diplomacy") is Dictionary else {}
	var crown_d: Dictionary = parsed.get("crown", {}) as Dictionary if parsed.get("crown") is Dictionary else {}

	var fac_id: String = String(meta.get("faction_id", pd.get("faction_id", "aurelia")))
	var fac_name_zh: String = fac_id
	if fac_id == CampaignCrown.REALM_ID:
		fac_name_zh = _extract_crown_realm_name(crown_d)
	elif registry != null and not fac_id.is_empty():
		fac_name_zh = String(registry.get_faction(fac_id).get("name_zh", fac_id))

	var troops_total: int = 0
	if meta.has("troops"):
		troops_total = int(meta.get("troops", 0))
	else:
		var t_arr: Array = pd.get("troops", []) as Array if pd.get("troops") is Array else []
		for st_var: Variant in t_arr:
			if st_var is Dictionary:
				troops_total += int((st_var as Dictionary).get("count", 0))

	var hours: float = float(parsed.get("campaign_hours", 8.0))
	var fallback_day: int = maxi(1, int(floor(hours / 24.0)) + 1)
	var standing_zh: String = String(meta.get("standing_zh", ""))
	if standing_zh.is_empty():
		standing_zh = _derive_legacy_standing_zh(dip, crown_d, registry)

	var source_mtime: int = int(FileAccess.get_modified_time(source_path)) if not source_path.is_empty() else 0
	var saved_unix: int = int(meta.get("saved_at_unix", 0))
	var saved_text: String = String(meta.get("saved_at_text", ""))
	if saved_text.is_empty() and source_mtime > 0:
		saved_text = Time.get_datetime_string_from_unix_time(source_mtime, true)

	info["exists"] = true
	info["warband_name"] = String(meta.get("warband_name", pd.get("name_zh", "自由佣兵团")))
	info["faction_id"] = fac_id
	info["faction_name_zh"] = fac_name_zh
	info["color_hex"] = String(meta.get("color_hex", pd.get("color_hex", "#D4A338")))
	info["day"] = int(meta.get("day", fallback_day))
	info["gold"] = int(meta.get("gold", pd.get("gold", 0)))
	info["troops"] = troops_total
	info["party_limit"] = int(meta.get("party_limit", 0))
	info["renown"] = int(meta.get("renown", pd.get("renown", 0)))
	info["standing_zh"] = standing_zh
	info["saved_at_unix"] = saved_unix
	info["saved_at_text"] = saved_text
	info["note_zh"] = String(meta.get("note_zh", ""))
	info["source_path"] = source_path
	info["source_mtime"] = source_mtime
	info["file_mtime"] = source_mtime
	info["recovered_from_backup"] = source_path.ends_with(".bak")
	return info


static func list_formal_slots(registry: DataRegistry = null) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot_id: String in ALL_FORMAL_SLOT_IDS:
		out.append(peek_slot_info(slot_id, registry))
	return out


static func find_most_recent_slot(registry: DataRegistry = null) -> Dictionary:
	var best: Dictionary = {}
	var best_primary_ts: int = -1
	var best_mod_ts: int = -1
	for info: Dictionary in list_formal_slots(registry):
		if not bool(info.get("exists", false)):
			continue
		var slot_id: String = String(info.get("slot_id", ""))
		var meta_ts: int = int(info.get("saved_at_unix", 0))
		var mod_ts: int = int(info.get("source_mtime", info.get("file_mtime", 0)))
		if mod_ts <= 0:
			mod_ts = _get_slot_modified_time(String(info.get("path", "")))
		var primary_ts: int = meta_ts if meta_ts > 0 else mod_ts
		var is_better: bool = false
		if best.is_empty():
			is_better = true
		elif primary_ts > best_primary_ts:
			is_better = true
		elif primary_ts == best_primary_ts:
			if mod_ts > best_mod_ts:
				is_better = true
			elif mod_ts == best_mod_ts and slot_id == AUTO_SLOT_ID:
				is_better = true
		if is_better:
			best = info
			best_primary_ts = primary_ts
			best_mod_ts = mod_ts
	return best


static func delete_slot(slot_id: String) -> bool:
	if GameSession.showcase_mode:
		_showcase_blocked("delete_slot(%s)" % slot_id, "")
		return false
	if not is_valid_slot_id(slot_id):
		return false
	var path: String = get_slot_path(slot_id)
	if path.is_empty():
		return false
	var targets: Array[String] = [
		path,
		get_backup_path(path),
		get_temp_path(path),
		get_backup_path(path) + ".tmp",
	]
	if slot_id == AUTO_SLOT_ID:
		targets.append(LEGACY_SAVE_PATH)
		targets.append(get_backup_path(LEGACY_SAVE_PATH))
		targets.append(get_temp_path(LEGACY_SAVE_PATH))
	var removed_any: bool = false
	for p: String in targets:
		var abs_p: String = ProjectSettings.globalize_path(p)
		if FileAccess.file_exists(abs_p):
			if DirAccess.remove_absolute(abs_p) == OK:
				removed_any = true
	return removed_any


## Automated showcase renders (GameSession.showcase_mode) must never touch the author's saves.
static func _showcase_blocked(what: String, path: String) -> Dictionary:
	push_warning("CampaignSaveStore: %s skipped in showcase mode (no user:// writes)." % what)
	return {"ok": false, "error": "showcase_mode", "path": path, "backup_path": get_backup_path(path) if not path.is_empty() else ""}


static func serialize_world(world: CampaignWorld) -> Dictionary:
	var s_arr: Array = []
	for s in world.settlements:
		s_arr.append(s.to_dict())
	var b_arr: Array = []
	for b in world.bandits:
		b_arr.append(b.to_dict())
	var l_arr: Array = []
	for l in world.lords:
		l_arr.append(l.to_dict())
	var c_arr: Array = []
	for c in world.caravans:
		c_arr.append(c.to_dict())
	var ob_arr: Array = []
	for ob in world.overworld_battles:
		ob_arr.append(ob.to_dict())
	return {
		"schema_version": CURRENT_SAVE_SCHEMA_VERSION,
		"is_tutorial_campaign": world.is_tutorial_campaign,
		"map_half_x": world.terrain.half_x,
		"map_half_z": world.terrain.half_z,
		"world_seed": world.world_seed,
		"campaign_hours": world.campaign_hours,
		"last_daily_tick_day": world.last_daily_tick_day,
		"last_payroll_day": world.last_payroll_day,
		"last_bailout_day": world.last_bailout_day,
		"time_speed": world.time_speed,
		"next_bandit_seq": world._next_bandit_seq,
		"next_obattle_seq": world._next_obattle_seq,
		"player": world.player.to_dict() if world.player != null else {},
		"settlements": s_arr,
		"bandits": b_arr,
		"lords": l_arr,
		"caravans": c_arr,
		"overworld_battles": ob_arr,
		"faction_relations": world.faction_relations.duplicate(true),
		"active_bounty": world.active_bounty.duplicate(true),
		"event_log": world.event_log.duplicate(true),
		"campaign_intel": world.intel.to_dict(),
		"campaign_chronicle": world.chronicle.to_dict(),
		"encyclopedia_bookmarks": world.encyclopedia_bookmarks.duplicate(),
		"diplomacy": world.diplomacy.to_dict(),
		"quests": world.quests.to_dict(),
		"lord_relations": world.lord_relations.to_dict(),
		"village_raids": world.village_raids.to_dict(),
		"armies": world.armies.to_dict(),
		"crown": world.crown.to_dict(),
		"sieges": world.sieges.to_dict(),
		"intercept_target_id": world.intercept_target_id,
		"pending_encounter_bandit_id": world.pending_encounter_bandit_id,
		"retreat_failed_bandit_id": world.retreat_failed_bandit_id,
		"encounter_initiator": world.encounter_initiator if (not world.pending_encounter_bandit_id.is_empty() or not world.retreat_failed_bandit_id.is_empty()) else "player",
		"welcome_shown": world.welcome_shown,
		"hints_state": world.hints.to_dict(),
	}


static func save_world_to_slot(world: CampaignWorld, slot_id: String, note_zh: String = "") -> Dictionary:
	## Writes campaign JSON atomically into one of the named save slots with rich Bannerlord metadata.
	if GameSession.showcase_mode:
		return _showcase_blocked("save_world_to_slot(%s)" % slot_id, get_slot_path(slot_id))
	if world != null:
		world.last_save_error = ""
	if not is_valid_slot_id(slot_id):
		var err_invalid: String = "无效的存档槽位：%s" % slot_id
		if world != null:
			world.last_save_error = err_invalid
		return {"ok": false, "error": err_invalid, "path": "", "backup_path": "", "slot_id": slot_id}
	var path: String = get_slot_path(slot_id)
	if world == null or world.player == null:
		var err_init: String = "战团状态未初始化"
		if world != null:
			world.last_save_error = err_init
		return {"ok": false, "error": err_init, "path": path, "backup_path": get_backup_path(path), "slot_id": slot_id}
	if world.is_tutorial_campaign and slot_id != "tutorial":
		world.last_save_error = "教程战役需先转为正式战役才可写入存档槽"
		return {"ok": false, "error": world.last_save_error, "path": path, "backup_path": get_backup_path(path), "slot_id": slot_id}

	var payload: Dictionary = serialize_world(world)
	payload["save_meta"] = _build_save_meta(world, slot_id, note_zh)
	var write_res: Dictionary = write_json_atomic(path, payload)
	write_res["slot_id"] = slot_id
	if not bool(write_res.get("ok", false)):
		world.last_save_error = String(write_res.get("error", "写入失败"))
		return write_res
	world._log_event("战役进度已保存至「%s」。" % get_slot_title_zh(slot_id), "info")
	return write_res


static func load_world_from_slot(
	world: CampaignWorld,
	slot_id: String,
	p_registry: DataRegistry = null
) -> bool:
	if world == null or not is_valid_slot_id(slot_id):
		return false
	var path: String = get_slot_path(slot_id)
	if path.is_empty():
		return false
	return load_world_from_file(world, path, p_registry)


static func save_world_to_file(world: CampaignWorld, path: String = DEFAULT_SAVE_PATH) -> Dictionary:
	## Writes campaign JSON atomically via a verified .tmp file and rotates the previous save to .bak.
	if GameSession.showcase_mode:
		return _showcase_blocked("save_world_to_file", path)
	world.last_save_error = ""
	if world.player == null:
		world.last_save_error = "战团状态未初始化"
		return {"ok": false, "error": world.last_save_error, "path": path, "backup_path": get_backup_path(path)}

	var payload: Dictionary = serialize_world(world)
	payload["save_meta"] = _build_save_meta(world, _infer_slot_id_from_path(path), "")
	var write_res: Dictionary = write_json_atomic(path, payload)
	if not bool(write_res.get("ok", false)):
		world.last_save_error = String(write_res.get("error", "写入失败"))
		return write_res
	world._log_event("战役进度已保存。", "info")
	return write_res


static func write_json_atomic(path: String, payload: Dictionary) -> Dictionary:
	if GameSession.showcase_mode:
		return _showcase_blocked("write_json_atomic", path)
	var backup_path: String = get_backup_path(path)
	var tmp_path: String = get_temp_path(path)
	var abs_path: String = ProjectSettings.globalize_path(path)
	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path)
	var abs_bak: String = ProjectSettings.globalize_path(backup_path)

	if path.begins_with("user://"):
		var user_dir: String = abs_path.get_base_dir()
		if not DirAccess.dir_exists_absolute(user_dir):
			var mk_err: Error = DirAccess.make_dir_recursive_absolute(user_dir)
			if mk_err != OK:
				return {"ok": false, "error": "无法创建存档目录 (err=%d)" % mk_err, "path": path, "backup_path": backup_path}
	else:
		var parent_dir: String = abs_path.get_base_dir()
		if not parent_dir.is_empty() and not DirAccess.dir_exists_absolute(parent_dir):
			return {"ok": false, "error": "存档目录不存在：%s" % parent_dir, "path": path, "backup_path": backup_path}

	var json_text: String = JSON.stringify(payload, "  ")
	if json_text.is_empty():
		return {"ok": false, "error": "JSON 序列化结果为空", "path": path, "backup_path": backup_path}

	# 1. Write complete JSON into temporary file first
	var wf: FileAccess = FileAccess.open(tmp_path, FileAccess.WRITE)
	if wf == null:
		return {"ok": false, "error": "无法打开临时存档文件：%s" % tmp_path, "path": path, "backup_path": backup_path}
	wf.store_string(json_text)
	wf.flush()
	var w_err: Error = wf.get_error()
	wf.close()
	if w_err != OK:
		_remove_if_exists(abs_tmp)
		return {"ok": false, "error": "写入临时存档失败 (err=%d)" % w_err, "path": path, "backup_path": backup_path}

	# 2. Verify temporary file is readable & valid JSON Dictionary before touching main save
	var vf: FileAccess = FileAccess.open(tmp_path, FileAccess.READ)
	if vf == null:
		_remove_if_exists(abs_tmp)
		return {"ok": false, "error": "临时存档校验读取失败", "path": path, "backup_path": backup_path}
	var verify_text: String = vf.get_as_text()
	vf.close()
	var verify_parsed: Variant = JSON.parse_string(verify_text)
	if not (verify_parsed is Dictionary) or (verify_parsed as Dictionary).is_empty():
		_remove_if_exists(abs_tmp)
		return {"ok": false, "error": "临时存档内容校验失败（可能磁盘空间不足）", "path": path, "backup_path": backup_path}

	# 3. Stage a copy of the existing main save ONLY if it is valid JSON (never clobber a good .bak with corrupt bytes)
	var had_prev_main: bool = FileAccess.file_exists(abs_path)
	var abs_bak_tmp: String = abs_bak + ".tmp"
	var bak_staged: bool = false
	if had_prev_main and not _read_json_dict(abs_path).is_empty():
		_remove_if_exists(abs_bak_tmp)
		var copy_err: Error = DirAccess.copy_absolute(abs_path, abs_bak_tmp)
		if copy_err != OK:
			_remove_if_exists(abs_bak_tmp)
			_remove_if_exists(abs_tmp)
			return {"ok": false, "error": "备份旧存档失败 (err=%d)" % copy_err, "path": path, "backup_path": backup_path}
		bak_staged = true

	# 4. Atomically replace main save with verified .tmp (leaves existing main & .bak untouched on failure)
	var ren_err: Error = DirAccess.rename_absolute(abs_tmp, abs_path)
	if ren_err != OK:
		_remove_if_exists(abs_tmp)
		if bak_staged:
			_remove_if_exists(abs_bak_tmp)
		return {"ok": false, "error": "提交新存档失败 (err=%d)" % ren_err, "path": path, "backup_path": backup_path}

	# 5. Promote staged previous valid save -> .bak atomically
	var backup_created: bool = false
	if bak_staged:
		var bak_ren_err: Error = DirAccess.rename_absolute(abs_bak_tmp, abs_bak)
		if bak_ren_err == OK:
			backup_created = true
		else:
			_remove_if_exists(abs_bak_tmp)

	return {"ok": true, "error": "", "path": path, "backup_path": backup_path, "backup_created": backup_created}


static func load_world_from_file(
	world: CampaignWorld,
	path: String = DEFAULT_SAVE_PATH,
	p_registry: DataRegistry = null
) -> bool:
	world.last_load_source = ""
	world.last_load_recovered_from_backup = false

	var candidates: Array[String] = _candidate_load_paths(path)
	for idx in range(candidates.size()):
		var cand: String = candidates[idx]
		if not FileAccess.file_exists(cand):
			continue
		var parsed_dict: Dictionary = _read_json_dict(cand)
		if parsed_dict.is_empty():
			continue
		if deserialize_world(world, parsed_dict, p_registry):
			world.last_load_source = cand
			var is_backup: bool = cand.ends_with(".bak")
			world.last_load_recovered_from_backup = is_backup
			if is_backup:
				world._log_event("主存档损坏或缺失，已自动从上一版备份 (.bak) 恢复战役进度。", "warn")
			return true
	return false


static func deserialize_world(
	world: CampaignWorld,
	d: Dictionary,
	p_registry: DataRegistry = null
) -> bool:
	if not world.load_static_data(p_registry):
		return false
	world.reset_encyclopedia_state()
	world.diplomacy.kingdoms.erase(CampaignCrown.REALM_ID)
	world.crown.load_from_dict(world, d.get("crown", {}) as Dictionary)
	world.world_seed = int(d.get("world_seed", 420619))
	world.rng = RandomNumberGenerator.new()
	world.rng.seed = world.world_seed + int(d.get("campaign_hours", 8.0) * 10.0)

	var save_ver: int = int(d.get("schema_version", 1))
	world.campaign_hours = float(d.get("campaign_hours", 8.0))
	world.last_daily_tick_day = int(d.get("last_daily_tick_day", int(floor(world.campaign_hours / 24.0))))
	world.last_payroll_day = int(d.get("last_payroll_day", 0))
	world.last_bailout_day = int(d.get("last_bailout_day", -999))
	world.time_speed = clampf(float(d.get("time_speed", 1.0)), 1.0, 2.5)
	world.time_paused = false
	world.waiting_in_camp = false
	world.resting_settlement_id = ""
	world._scout_travel_accum = 0.0
	world.pending_encounter_bandit_id = ""
	world.retreat_failed_bandit_id = ""
	world.encounter_initiator = "player"
	world.pending_join_battle_id = ""
	world.pending_settlement_id = ""
	world.active_battle_context.clear()
	world._next_bandit_seq = int(d.get("next_bandit_seq", 100))
	world._next_obattle_seq = int(d.get("next_obattle_seq", 1))

	var saved_s_arr: Array = d.get("settlements", []) as Array
	var canon_s_specs: Array = world.campaign_data.get("settlements", []) as Array
	var needs_v011_migration: bool = save_ver < WORLD_EXPANSION_SCHEMA_VERSION or (saved_s_arr.size() < canon_s_specs.size())
	var coords_shifted: bool = false
	var old_pos_by_sid: Dictionary = {}

	world.settlements.clear()
	world.settlement_by_id.clear()
	var pads: Array[Vector2] = []

	if needs_v011_migration and not canon_s_specs.is_empty():
		var saved_s_by_id: Dictionary = {}
		for s_var in saved_s_arr:
			if s_var is Dictionary:
				var sd: Dictionary = s_var as Dictionary
				var sid: String = String(sd.get("id", ""))
				if not sid.is_empty():
					saved_s_by_id[sid] = CampaignSettlement.from_dict(sd, world.registry)
					old_pos_by_sid[sid] = (saved_s_by_id[sid] as CampaignSettlement).pos
		if saved_s_arr.size() < canon_s_specs.size():
			coords_shifted = true
		if d.has("map_half_x") and float(d.get("map_half_x", 240.0)) < 200.0:
			coords_shifted = true
		for spec_var in canon_s_specs:
			var spec: Dictionary = spec_var as Dictionary
			var sid: String = String(spec.get("id", ""))
			var canon_pos: Vector2 = Vector2(float(spec.get("x", 0.0)), float(spec.get("z", 0.0)))
			var s: CampaignSettlement
			if saved_s_by_id.has(sid):
				s = saved_s_by_id[sid] as CampaignSettlement
				if s.pos.distance_to(canon_pos) > 10.0:
					coords_shifted = true
				s.pos = canon_pos
				s.name_zh = String(spec.get("name_zh", s.name_zh))
				s.name_en = String(spec.get("name_en", s.name_en))
				s.kind = String(spec.get("kind", s.kind))
				s.faction_id = String(spec.get("faction_id", s.faction_id))
				s.region_zh = String(spec.get("region_zh", s.region_zh))
				s.description_zh = String(spec.get("description_zh", s.description_zh))
				var nt_v: Variant = spec.get("notable", {})
				if nt_v is Dictionary and not (nt_v as Dictionary).is_empty():
					s.notable = (nt_v as Dictionary).duplicate(true)
				if s.kind == "town" and s.market_target_stock.is_empty():
					s.restock_town(world.registry, world.item_catalog, world.rng, true, world.rules)
			else:
				s = CampaignSettlement.create_from_spec(spec, world.registry, world.rules, world.item_catalog, world.rng)
				if s.kind == "town":
					s.offered_bounty = world._generate_town_bounty(s)
			world.settlements.append(s)
			world.settlement_by_id[s.id] = s
			pads.append(s.pos)
	else:
		for s_var in saved_s_arr:
			var s: CampaignSettlement = CampaignSettlement.from_dict(s_var as Dictionary, world.registry)
			if s.kind == "town" and s.market_target_stock.is_empty():
				s.restock_town(world.registry, world.item_catalog, world.rng, true, world.rules)
			world.settlements.append(s)
			world.settlement_by_id[s.id] = s
			pads.append(s.pos)

	# A saved empty roster is a valid garrison; only generate for settlements without a roster field.
	var saved_garrisons: Dictionary = {}
	for s_var in saved_s_arr:
		if s_var is Dictionary and (s_var as Dictionary).has("garrison_troops"):
			saved_garrisons[String((s_var as Dictionary).get("id", ""))] = true
	for s in world.settlements:
		if not saved_garrisons.has(s.id):
			world.garrison.init_garrison(world, s)
	world.terrain.configure(world.campaign_data.get("map_bounds", {}) as Dictionary, pads)
	var authored_templates: Dictionary = {}
	for spec: Dictionary in canon_s_specs:
		if spec.has("battle_template"):
			authored_templates[String(spec["id"])] = String(spec["battle_template"])
	for s: CampaignSettlement in world.settlements:
		if s.battle_template.is_empty():
			s.battle_template = String(authored_templates.get(s.id, ""))
			s.resolve_battle_template(world.terrain)

	var p_dict: Dictionary = d.get("player", {}) as Dictionary
	if p_dict.is_empty():
		return false
	world.player = CampaignParty.from_dict(p_dict)
	if not d.has("crown") and world.player.get_player_hero() != null:
		world.crown.battle_count = world.player.get_player_hero().battles_fought
	world.stop_player()

	# Smooth migration for pre-v0.11.0 135x100 coordinates -> 480x350 passable terrain
	if coords_shifted:
		var best_old_sid: String = ""
		var best_old_d: float = 28.0
		for old_sid_var in old_pos_by_sid.keys():
			var old_sid: String = String(old_sid_var)
			var old_p: Vector2 = old_pos_by_sid[old_sid] as Vector2
			var d_old: float = world.player.pos.distance_to(old_p)
			if d_old < best_old_d and world.settlement_by_id.has(old_sid):
				best_old_d = d_old
				best_old_sid = old_sid
		if not best_old_sid.is_empty():
			var new_anchor: CampaignSettlement = world.settlement_by_id[best_old_sid] as CampaignSettlement
			var rel_off: Vector2 = (world.player.pos - (old_pos_by_sid[best_old_sid] as Vector2)).limit_length(12.0)
			world.player.pos = world.terrain.clamp_to_passable(new_anchor.pos + rel_off)
		else:
			var scaled_p: Vector2 = Vector2(world.player.pos.x * (world.terrain.half_x / 135.0), world.player.pos.y * (world.terrain.half_z / 100.0))
			world.player.pos = world.terrain.clamp_to_passable(scaled_p)
		var nearest_conn_s: CampaignSettlement = world.find_nearest_settlement(world.player.pos, false)
		if nearest_conn_s != null and world.terrain.find_path(world.player.pos, nearest_conn_s.pos).is_empty():
			world.player.pos = world.terrain.clamp_to_passable(nearest_conn_s.pos)
		world.player.target_pos = world.player.pos
		world.player.target_party_id = ""
		world.player.target_settlement_id = ""
		world.player.target_battle_id = ""
		world.player.nav_path.clear()
	elif not world.terrain.is_passable(world.player.pos.x, world.player.pos.y):
		world.player.pos = world.terrain.clamp_to_passable(world.player.pos)
		world.player.target_pos = world.player.pos

	# Smooth migration for pre-v0.9.5 saves without Hero roster
	if world.player.get_player_hero() == null:
		var ph_mig: CampaignHero = CampaignHero.create_player_hero("主角·团长", world.player.faction_id, world.hero_data)
		world.player.heroes.insert(0, ph_mig)
		if world.player.battle_heroes_pref.is_empty():
			world.player.battle_heroes_pref = [ph_mig.id]
		if world.player.battle_commander_hero_id.is_empty():
			world.player.battle_commander_hero_id = ph_mig.id

	# Smooth migration for pre-v0.10.0 food_inventory -> unified inventory & food_partial_rations
	if not world.player._legacy_food_inventory.is_empty():
		for fid_var in world.player._legacy_food_inventory.keys():
			var fid: String = String(fid_var)
			var amt: float = float(world.player._legacy_food_inventory[fid_var])
			if fid == "spiced_wine":
				var packs: int = maxi(1, int(round(amt / 12.0)))
				world.player.add_item(ItemCatalog.resolve_legacy_item_id(fid), packs)
			elif world.item_catalog.has_item(fid):
				world.player.add_food_rations(fid, amt, world.item_catalog)
		world.player._legacy_food_inventory.clear()

	# Smooth migration for pre-v0.10.0 loot_items -> direct gold
	if world.player._legacy_loot_gold > 0:
		world.player.gold += world.player._legacy_loot_gold
		world._log_event("旧版存档迁移：原行囊战利品已自动折算为 +%d 第纳尔。" % world.player._legacy_loot_gold, "gold")
		world.player._legacy_loot_gold = 0

	# Smooth migration for v0.11.0 companion renames, ally/rival links & 16-companion tavern roster
	if needs_v011_migration:
		_migrate_companions_v011(world)

	# Validate Party Roles against living heroes
	for rid_var in world.player.party_roles.keys():
		var rid: String = String(rid_var)
		var hid: String = String(world.player.party_roles[rid])
		if not hid.is_empty():
			var rh: CampaignHero = world.player.get_hero(hid)
			if rh == null or not rh.alive:
				world.player.party_roles[rid] = ""

	var any_tavern_comp: bool = false
	for s_chk in world.settlements:
		if not s_chk.tavern_companions.is_empty():
			any_tavern_comp = true
			break
	if save_ver < 2 and not any_tavern_comp and world.player.heroes.size() <= 1:
		world._populate_tavern_companions()

	var saved_b_arr: Array = d.get("bandits", []) as Array
	var saved_tutorial_bandit_dict: Dictionary = {}
	for b_scan_var in saved_b_arr:
		if b_scan_var is Dictionary and String((b_scan_var as Dictionary).get("id", "")) == "tutorial_bandits":
			saved_tutorial_bandit_dict = b_scan_var as Dictionary
			break
	world.is_tutorial_campaign = bool(d.get("is_tutorial_campaign", not saved_tutorial_bandit_dict.is_empty()))

	world.bandits.clear()
	if coords_shifted:
		world._replenish_bandits(true)
		if world.is_tutorial_campaign or not saved_tutorial_bandit_dict.is_empty():
			var preserved_tb: CampaignParty = CampaignParty.from_dict(saved_tutorial_bandit_dict) if not saved_tutorial_bandit_dict.is_empty() else null
			world._spawn_tutorial_bandit_near_player(preserved_tb)
	else:
		for b_var in saved_b_arr:
			var bp: CampaignParty = CampaignParty.from_dict(b_var as Dictionary)
			if not world.terrain.is_passable(bp.pos.x, bp.pos.y):
				bp.pos = world.terrain.clamp_to_passable(bp.pos)
				bp.target_pos = bp.pos
			world.bandits.append(bp)

	# v0.10.1+ Living Continent restore + seamless migration from older saves
	world.lords.clear()
	var migrated_living: bool = false
	var migrated_v011_world: bool = false
	if d.has("lords") and d["lords"] is Array and not (d["lords"] as Array).is_empty():
		for l_var in (d["lords"] as Array):
			if l_var is Dictionary:
				world.lords.append(CampaignParty.from_dict(l_var as Dictionary))
		if needs_v011_migration and (world.lords.size() < world.lord_templates.size() or coords_shifted):
			_migrate_lords_v011(world, coords_shifted)
			migrated_v011_world = true
	else:
		world._spawn_kingdom_lords()
		migrated_living = true
	if not d.has("crown"):
		for lord: CampaignParty in world.lords:
			var hero: CampaignHero = lord.get_primary_lord_hero()
			if hero != null:
				lord.renown = maxi(lord.renown, world.crown.initial_lord_renown(hero))

	world.caravans.clear()
	if d.has("caravans") and d["caravans"] is Array and not (d["caravans"] as Array).is_empty():
		for c_var in (d["caravans"] as Array):
			if c_var is Dictionary:
				world.caravans.append(CampaignParty.from_dict(c_var as Dictionary))
		if needs_v011_migration and (world.caravans.size() < world.caravan_templates.size() or coords_shifted):
			_migrate_caravans_v011(world, coords_shifted)
			migrated_v011_world = true
	else:
		world._spawn_kingdom_caravans()
		migrated_living = true

	world.rebuild_party_indexes()

	world.overworld_battles.clear()
	var valid_ob_map: Dictionary = {}
	if not coords_shifted and d.has("overworld_battles") and d["overworld_battles"] is Array:
		for ob_var in (d["overworld_battles"] as Array):
			if ob_var is Dictionary:
				var ob: OverworldBattle = OverworldBattle.from_dict(ob_var as Dictionary)
				world._prune_stale_battle_parties(ob)
				if not ob.side_a_ids.is_empty() and not ob.side_b_ids.is_empty():
					world.overworld_battles.append(ob)
					valid_ob_map[ob.id] = ob

	# Backfill supplies for pre-inventory NPC parties loaded from older saves
	for l_chk in world.lords:
		if l_chk.is_active_on_map() and l_chk.inventory.is_empty() and l_chk.food_partial_rations.is_empty():
			world._seed_npc_party_supplies(l_chk)
	for b_chk in world.bandits:
		if b_chk.is_active_on_map() and b_chk.inventory.is_empty() and b_chk.food_partial_rations.is_empty():
			world._seed_npc_party_supplies(b_chk, not b_chk.heroes.is_empty())

	# Reconcile any orphaned active_battle_id / target_battle_id references
	for p_list in [world.lords, world.caravans, world.bandits]:
		for p in (p_list as Array[CampaignParty]):
			if not p.active_battle_id.is_empty():
				var ref_ob: OverworldBattle = valid_ob_map.get(p.active_battle_id, null) as OverworldBattle
				if ref_ob == null or not ref_ob.has_party(p.id):
					p.active_battle_id = ""
					p.ai_state = "trade" if p.kind == "caravan" else "patrol"
	if not world.player.target_battle_id.is_empty() and not valid_ob_map.has(world.player.target_battle_id):
		world.player.target_battle_id = ""

	world.faction_relations.clear()
	for fid_var in world.registry.get_all_faction_ids():
		world.faction_relations[String(fid_var)] = 0
	if d.has("faction_relations") and d["faction_relations"] is Dictionary:
		var fr_d: Dictionary = d["faction_relations"] as Dictionary
		for fk in fr_d.keys():
			world.faction_relations[String(fk)] = clampi(int(fr_d[fk]), -100, 100)

	var ab: Variant = d.get("active_bounty", {})
	world.active_bounty = (ab as Dictionary).duplicate(true) if ab is Dictionary else {}

	world.event_log.clear()
	for ev_var in (d.get("event_log", []) as Array):
		if ev_var is Dictionary:
			world.event_log.append((ev_var as Dictionary).duplicate(true))

	# Kingdom diplomacy, player standing & quests (absent in pre-v0.12 saves -> fresh state, opening war still fires)
	world.diplomacy.load_from_dict(d.get("diplomacy", {}) as Dictionary if d.get("diplomacy", {}) is Dictionary else {})
	world.diplomacy.enabled = not world.is_tutorial_campaign
	world.quests.load_from_dict(d.get("quests", {}) as Dictionary if d.get("quests", {}) is Dictionary else {})
	world.lord_relations.load_from_dict(d.get("lord_relations", {}) as Dictionary)
	world.armies.load_from_dict(d.get("armies", {}) as Dictionary if d.get("armies", {}) is Dictionary else {})
	world.war_ai.reset()
	world.village_raids.reset()
	_restore_village_bindings(world, canon_s_specs)
	world.diplomacy.compute_borders(world.settlements)
	world.intercept_target_id = String(d.get("intercept_target_id", ""))
	world.welcome_shown = bool(d.get("welcome_shown", true)) # older saves: the player has already been on the map
	world.sanitize_kingdom_state()
	world.sync_player_caravan_allegiance()
	world.conquest.initialize_owners(world)
	world.sieges.load_from_dict(world, d.get("sieges", {}) as Dictionary if d.get("sieges", {}) is Dictionary else {})
	world.armies.sanitize_loaded(world)
	world.sieges.restore_player_relief(world)
	world.war_ai.restore_missions(world)
	world.village_raids.load_from_dict(world, d.get("village_raids", {}) as Dictionary)
	var saved_pending_enc: String = String(d.get("pending_encounter_bandit_id", ""))
	var saved_retreat_failed: String = String(d.get("retreat_failed_bandit_id", ""))
	var saved_enc_init: String = String(d.get("encounter_initiator", "player"))
	if not coords_shifted and world.player != null:
		var enc_id: String = saved_pending_enc if not saved_pending_enc.is_empty() else saved_retreat_failed
		if world.pending_encounter_bandit_id.is_empty() and not enc_id.is_empty():
			var foe: CampaignParty = world.get_ai_party(enc_id)
			var max_enc_dist: float = maxf(float(world.rules.get("encounter_radius", 3.4)) * 2.5, 8.5)
			if foe != null and foe.is_active_on_map() and not foe.is_in_overworld_battle() \
					and world.player.pos.distance_to(foe.pos) <= max_enc_dist:
				world.pending_encounter_bandit_id = foe.id
				world.encounter_initiator = "ai" if saved_enc_init == "ai" else "player"
				if saved_retreat_failed == foe.id:
					world.retreat_failed_bandit_id = foe.id
		elif not world.pending_encounter_bandit_id.is_empty():
			if saved_retreat_failed == world.pending_encounter_bandit_id:
				world.retreat_failed_bandit_id = saved_retreat_failed
			if saved_enc_init == "ai":
				world.encounter_initiator = "ai"
	world.conquest.daily_tick(world)
	world.quests.cancel_invalid(world, world.get_current_day())
	world.intel.load_from_dict(world, d.get("campaign_intel"), world.encyclopedia_rules)
	world.chronicle.load_from_dict(d.get("campaign_chronicle"), world.encyclopedia_rules, world.is_encyclopedia_ref)
	world.restore_encyclopedia_bookmarks(d.get("encyclopedia_bookmarks"))
	var hs_var: Variant = d.get("hints_state", {})
	world.hints.load_from_dict(hs_var as Dictionary if hs_var is Dictionary else {})
	world._last_hint_eval_hour = int(floor(world.campaign_hours))
	if migrated_living:
		world._log_event("旧版存档已平滑升级：六国领主大军与跨城商队已启程驰骋穹下大陆！", "gold")
	elif coords_shifted or migrated_v011_world:
		world._log_event("旧版存档已升级至 v0.11.0 完整穹下大陆：102 座据点、49 位领主、16 位同伴与山河隘口已全面开放！", "gold")
	return true


static func _restore_village_bindings(world: CampaignWorld, specs: Array) -> void:
	for spec: Dictionary in specs:
		if not spec.has("bound_to"):
			continue
		var village: CampaignSettlement = world.get_settlement(String(spec["id"]))
		if village == null or not village.bound_to.is_empty():
			continue
		village.bound_to = String(spec["bound_to"])
		var fort: CampaignSettlement = world.get_settlement(village.bound_to)
		if fort != null and village.faction_id != fort.faction_id:
			# A pre-conquest campaign could already have taken this fort without transferring its villages.
			if world.diplomacy.fief_ids.has(village.id) or village.owner_lord_id == world.player.id:
				var alternative: CampaignSettlement = world._find_nearest_faction_settlement(village.faction_id, village.pos)
				if alternative != null:
					village.bound_to = alternative.id
					continue
				world._log_event("「%s」失去所属王国最后的城池，原封地权利终止。" % village.name_zh, "warn")
			village.change_faction(world.registry, fort.faction_id)
			village.owner_lord_id = ""
			world.quests.offers.erase(village.id)


static func _candidate_load_paths(path: String) -> Array[String]:
	var out: Array[String] = [path, get_backup_path(path)]
	if path == DEFAULT_SAVE_PATH:
		out.append(LEGACY_SAVE_PATH)
		out.append(get_backup_path(LEGACY_SAVE_PATH))
	return out


static func _read_json_dict(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var text: String = f.get_as_text()
	f.close()
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {}
	return parsed as Dictionary


static func _remove_if_exists(abs_path: String) -> void:
	if FileAccess.file_exists(abs_path):
		DirAccess.remove_absolute(abs_path)


static func _migrate_companions_v011(world: CampaignWorld) -> void:
	const LEGACY_COMP_REMAP: Dictionary = {
		"comp_roland": "comp_godefroi",
		"comp_temur": "comp_sukhe",
	}
	var spec_by_id: Dictionary = {}
	for tmpl_var in world.companion_templates:
		if tmpl_var is Dictionary:
			var td: Dictionary = tmpl_var as Dictionary
			spec_by_id[String(td.get("id", ""))] = td

	var owned_ids: Dictionary = {}
	for h in world.player.heroes:
		if h.is_player:
			continue
		var was_renamed: bool = false
		if LEGACY_COMP_REMAP.has(h.id):
			var old_id: String = h.id
			var new_id: String = String(LEGACY_COMP_REMAP[old_id])
			h.id = new_id
			was_renamed = true
			for role_k in world.player.party_roles.keys():
				if String(world.player.party_roles[role_k]) == old_id:
					world.player.party_roles[role_k] = new_id
			for bi in range(world.player.battle_heroes_pref.size()):
				if world.player.battle_heroes_pref[bi] == old_id:
					world.player.battle_heroes_pref[bi] = new_id
			if world.player.battle_commander_hero_id == old_id:
				world.player.battle_commander_hero_id = new_id
		if spec_by_id.has(h.id):
			var spec: Dictionary = spec_by_id[h.id] as Dictionary
			if was_renamed:
				h.name_zh = String(spec.get("name_zh", h.name_zh))
				h.title_zh = String(spec.get("title_zh", h.title_zh))
				h.bio_zh = String(spec.get("bio_zh", h.bio_zh))
			h.clan_zh = String(spec.get("clan_zh", h.clan_zh))
			h.home_town_id = String(spec.get("home_town_id", h.home_town_id))
			h.ally_id = String(spec.get("ally_id", h.ally_id))
			h.rival_id = String(spec.get("rival_id", h.rival_id))
		owned_ids[h.id] = true

	var placed_ids: Dictionary = {}
	var towns: Array[CampaignSettlement] = []
	for s in world.settlements:
		if s.kind != "town":
			continue
		towns.append(s)
		var kept: Array[CampaignHero] = []
		for ch in s.tavern_companions:
			var cid: String = ch.id
			var remapped: bool = false
			if LEGACY_COMP_REMAP.has(cid):
				cid = String(LEGACY_COMP_REMAP[cid])
				ch.id = cid
				remapped = true
			if owned_ids.has(cid) or placed_ids.has(cid) or not spec_by_id.has(cid):
				continue
			var cspec: Dictionary = spec_by_id[cid] as Dictionary
			if remapped:
				ch.name_zh = String(cspec.get("name_zh", ch.name_zh))
				ch.title_zh = String(cspec.get("title_zh", ch.title_zh))
				ch.bio_zh = String(cspec.get("bio_zh", ch.bio_zh))
			ch.clan_zh = String(cspec.get("clan_zh", ch.clan_zh))
			ch.home_town_id = String(cspec.get("home_town_id", ch.home_town_id))
			ch.ally_id = String(cspec.get("ally_id", ch.ally_id))
			ch.rival_id = String(cspec.get("rival_id", ch.rival_id))
			kept.append(ch)
			placed_ids[cid] = true
		s.tavern_companions = kept

	if towns.is_empty():
		return
	var tidx: int = 0
	for tmpl_var in world.companion_templates:
		if not (tmpl_var is Dictionary):
			continue
		var tmpl: Dictionary = tmpl_var as Dictionary
		var cid: String = String(tmpl.get("id", ""))
		if cid.is_empty() or owned_ids.has(cid) or placed_ids.has(cid):
			continue
		var nh: CampaignHero = CampaignHero.create_from_template(tmpl, false)
		var target_town: CampaignSettlement = null
		if not nh.home_town_id.is_empty():
			var ht: CampaignSettlement = world.get_settlement(nh.home_town_id)
			if ht != null and ht.kind == "town":
				target_town = ht
		if target_town == null:
			target_town = world._find_faction_town(nh.faction_id)
		if target_town == null:
			target_town = towns[tidx % towns.size()]
		target_town.tavern_companions.append(nh)
		placed_ids[cid] = true
		tidx += 1


static func _migrate_lords_v011(world: CampaignWorld, relocate: bool) -> void:
	var existing_by_id: Dictionary = {}
	for l in world.lords:
		existing_by_id[l.id] = l
	var rebuilt: Array[CampaignParty] = []
	for spec_var in world.lord_templates:
		if not (spec_var is Dictionary):
			continue
		var spec: Dictionary = spec_var as Dictionary
		var lid: String = String(spec.get("id", ""))
		if existing_by_id.has(lid):
			var ex: CampaignParty = existing_by_id[lid] as CampaignParty
			var fid: String = String(spec.get("faction_id", ex.faction_id))
			var home_s: CampaignSettlement = world.get_settlement(String(spec.get("home_settlement_id", ex.home_settlement_id)))
			if home_s == null:
				home_s = world._find_faction_town(fid)
			ex.name_zh = "%s的部队" % String(spec.get("name_zh", "领主"))
			ex.faction_id = fid
			ex.home_settlement_id = home_s.id if home_s != null else ex.home_settlement_id
			ex.home_pos = home_s.pos if home_s != null else ex.home_pos
			ex.patrol_radius = float(spec.get("patrol_radius", ex.patrol_radius))
			ex.target_troop_count = maxi(24, int(spec.get("target_troops", ex.target_troop_count)))
			ex.restrict_to_home_realm = bool(spec.get("restrict_to_home_realm", false))
			var lh: CampaignHero = ex.get_primary_lord_hero()
			if lh != null:
				lh.name_zh = String(spec.get("name_zh", lh.name_zh))
				lh.title_zh = String(spec.get("title_zh", lh.title_zh))
				lh.clan_zh = String(spec.get("clan_zh", lh.clan_zh))
				lh.bio_zh = String(spec.get("bio_zh", lh.bio_zh))
			if relocate or not world.terrain.is_passable(ex.pos.x, ex.pos.y):
				ex.pos = world._pick_passable_point_near(ex.home_pos, 11.0, 15.0)
				ex.target_pos = world._pick_lord_patrol_target(ex)
				ex.target_party_id = ""
				ex.target_settlement_id = ""
				ex.target_battle_id = ""
				ex.nav_path.clear()
				ex.active_battle_id = ""
				if ex.respawn_timer_hours <= 0.0 and ex.rest_timer_hours <= 0.0:
					ex.ai_state = "patrol"
			rebuilt.append(ex)
		else:
			rebuilt.append(world._create_lord_from_spec(spec))
	world.lords = rebuilt


static func _migrate_caravans_v011(world: CampaignWorld, relocate: bool) -> void:
	var existing_by_id: Dictionary = {}
	for c in world.caravans:
		existing_by_id[c.id] = c
	var start_gold: int = int(world.rules.get("caravan_starting_gold", 1200))
	var rebuilt: Array[CampaignParty] = []
	for spec_var in world.caravan_templates:
		if not (spec_var is Dictionary):
			continue
		var spec: Dictionary = spec_var as Dictionary
		var cid: String = String(spec.get("id", ""))
		if existing_by_id.has(cid):
			var ex: CampaignParty = existing_by_id[cid] as CampaignParty
			var fid: String = String(spec.get("faction_id", ex.faction_id))
			var home_s: CampaignSettlement = world.get_settlement(String(spec.get("home_settlement_id", ex.home_settlement_id)))
			if home_s == null:
				home_s = world._find_faction_town(fid)
			ex.name_zh = String(spec.get("name_zh", ex.name_zh))
			ex.faction_id = fid
			ex.home_settlement_id = home_s.id if home_s != null else ex.home_settlement_id
			ex.home_pos = home_s.pos if home_s != null else ex.home_pos
			ex.preferred_goods.clear()
			for pg_var in (spec.get("preferred_goods", []) as Array):
				ex.preferred_goods.append(String(pg_var))
			if relocate or not world.terrain.is_passable(ex.pos.x, ex.pos.y):
				ex.pos = world.terrain.clamp_to_passable(ex.home_pos + Vector2(2.6, -2.2))
				ex.target_pos = ex.pos
				ex.caravan_origin_id = ex.home_settlement_id
				ex.caravan_dest_id = ""
				ex.nav_path.clear()
				ex.active_battle_id = ""
				ex.ai_state = "rest"
				ex.rest_timer_hours = world.rng.randf_range(1.5, 4.0)
			rebuilt.append(ex)
		else:
			rebuilt.append(world._create_caravan_from_spec(spec, start_gold))
	world.caravans = rebuilt
