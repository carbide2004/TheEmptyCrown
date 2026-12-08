class_name HintPrefsStore
extends RefCounted
## Pure headless-safe global persistence for Contextual Hints user preferences
## (enabled flag, seen hint IDs, and muted hint groups).
## Stored outside campaign saves so learned tips are not repeated across new campaigns.

const DEFAULT_PATH: String = "user://empty_crown_hint_prefs.json"


static func default_prefs() -> Dictionary:
	return {
		"enabled": true,
		"seen": {},
		"muted_groups": {},
	}


static func sanitize_prefs(raw: Variant) -> Dictionary:
	var out: Dictionary = default_prefs()
	if not (raw is Dictionary):
		return out
	var d: Dictionary = raw as Dictionary
	out["enabled"] = bool(d.get("enabled", true))

	var seen_out: Dictionary = {}
	var seen_var: Variant = d.get("seen", {})
	if seen_var is Dictionary:
		var seen_d: Dictionary = seen_var as Dictionary
		for k_var: Variant in seen_d.keys():
			var k: String = String(k_var)
			if k.is_empty():
				continue
			var v: Variant = seen_d[k_var]
			if v is bool:
				if bool(v):
					seen_out[k] = true
			elif v is int or v is float:
				seen_out[k] = int(v)
			elif v != null:
				seen_out[k] = true
	out["seen"] = seen_out

	var muted_out: Dictionary = {}
	var muted_var: Variant = d.get("muted_groups", {})
	if muted_var is Dictionary:
		var muted_d: Dictionary = muted_var as Dictionary
		for g_var: Variant in muted_d.keys():
			var g: String = String(g_var)
			if not g.is_empty() and bool(muted_d[g_var]):
				muted_out[g] = true
	out["muted_groups"] = muted_out
	return out


static func load_prefs(path: String = DEFAULT_PATH) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return default_prefs()
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return default_prefs()
	var text: String = f.get_as_text()
	f.close()
	if text.strip_edges().is_empty():
		return default_prefs()
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return default_prefs()
	if not (json.data is Dictionary):
		return default_prefs()
	return sanitize_prefs(json.data)


static func save_prefs(prefs: Dictionary, path: String = DEFAULT_PATH) -> bool:
	if path.is_empty():
		return false
	if GameSession.showcase_mode:
		push_warning("HintPrefsStore: save_prefs skipped in showcase mode (no user:// writes).")
		return false
	if path.begins_with("user://"):
		var abs_dir: String = ProjectSettings.globalize_path(path).get_base_dir()
		if not abs_dir.is_empty() and not DirAccess.dir_exists_absolute(abs_dir):
			var mk_err: Error = DirAccess.make_dir_recursive_absolute(abs_dir)
			if mk_err != OK:
				return false
	var payload: Dictionary = sanitize_prefs(prefs)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(payload, "\t"))
	f.flush()
	var err: Error = f.get_error()
	f.close()
	return err == OK
