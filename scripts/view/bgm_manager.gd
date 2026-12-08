extends Node
## Global dynamic background music manager (autoloaded as BgmManager).
## Drives dual AudioStreamPlayer equal-power crossfades across all game scenes,
## resolves context fallback chains, persists user mute/volume prefs, and runs
## silently without decoding large WAV assets in headless test sessions.

signal bgm_mute_changed(muted: bool)

const BGM_DIR: String = "res://assets/audio/bgm/"
const AUDIO_EXTENSIONS: Array[String] = [".ogg", ".mp3", ".wav"]
const PREFS_PATH: String = "user://empty_crown_audio_prefs.json"

const BASE_VOLUME_DB: float = -10.5
const SILENT_DB: float = -80.0
const FADE_IN_START_DB: float = -42.0
const DEFAULT_FADE_SEC: float = 1.5
const DEFAULT_VOLUME_LINEAR: float = 0.85
const SHOWCASE_GAIN_DB: float = 6.0

const CONTEXT_CHAINS: Dictionary = {
	"main_menu": ["bgm_main_menu"],
	"campaign_field": ["bgm_campaign_field"],
	"campaign_war": ["bgm_campaign_war", "bgm_campaign_field"],
	"campaign_night": ["bgm_campaign_night", "bgm_campaign_field"],
	"town_tavern": ["bgm_town_tavern", "bgm_campaign_field"],
	"village_peace": ["bgm_village_peace", "bgm_town_tavern", "bgm_campaign_field"],
	"court_diplomacy": ["bgm_court_diplomacy", "bgm_campaign_field"],
	"battle_field": ["bgm_battle_field"],
	"battle_skirmish": ["bgm_battle_skirmish", "bgm_battle_field"],
	"battle_siege": ["bgm_battle_siege", "bgm_battle_field"],
	"battle_victory": ["bgm_battle_victory", "bgm_crown_triumph", "bgm_main_menu"],
	"battle_defeat": ["bgm_battle_defeat", "bgm_campaign_field"],
	"crown_triumph": ["bgm_crown_triumph", "bgm_main_menu"],
}

var _is_headless: bool = false
var _players: Array[AudioStreamPlayer] = []
var _active_idx: int = 0

var _current_context: String = ""
var _current_track_id: String = ""
var _is_stopping: bool = false
var _muted: bool = false
var _volume_linear: float = DEFAULT_VOLUME_LINEAR

var _stream_cache: Dictionary = {} # track_id: String -> AudioStream
var _path_cache: Dictionary = {} # track_id: String -> res_path: String

# Per-player equal-power fade state (indices 0 and 1)
var _fade_active: Array[bool] = [false, false]
var _fade_is_in: Array[bool] = [false, false]
var _fade_elapsed: Array[float] = [0.0, 0.0]
var _fade_duration: Array[float] = [0.0, 0.0]
var _fade_start_weight: Array[float] = [0.0, 0.0]
var _player_weight: Array[float] = [0.0, 0.0]
## Extra music gain (dB) a showcase render applies per shot on top of SHOWCASE_GAIN_DB (showcase only).
var _showcase_extra_db: float = 0.0


func _init() -> void:
	_is_headless = (DisplayServer.get_name() == "headless")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_is_headless = (DisplayServer.get_name() == "headless")
	if not _is_headless:
		_load_prefs()
		_build_players()


func _exit_tree() -> void:
	for p: AudioStreamPlayer in _players:
		p.stop()
		p.stream = null
	_players.clear()
	_stream_cache.clear()
	_path_cache.clear()


func _process(delta: float) -> void:
	if _is_headless or _players.size() < 2:
		return
	for i: int in range(2):
		if not _fade_active[i]:
			continue
		var dur: float = _fade_duration[i]
		_fade_elapsed[i] += delta
		var u: float = 1.0 if dur <= 0.001 else clampf(_fade_elapsed[i] / dur, 0.0, 1.0)
		if _fade_is_in[i]:
			var ep_in: float = sin(u * PI * 0.5)
			_player_weight[i] = lerpf(_fade_start_weight[i], 1.0, ep_in)
			_apply_player_volume(i)
			if u >= 1.0:
				_player_weight[i] = 1.0
				_fade_active[i] = false
				_apply_player_volume(i)
		else:
			var ep_out: float = cos(u * PI * 0.5)
			_player_weight[i] = _fade_start_weight[i] * ep_out
			_apply_player_volume(i)
			if u >= 1.0:
				_player_weight[i] = 0.0
				_fade_active[i] = false
				_players[i].volume_db = SILENT_DB
				_players[i].stop()
				if i == _active_idx and _is_stopping:
					_is_stopping = false


## `start_offset` (seconds) starts a newly switched-in track part-way through (showcase renders skip
## quiet intros); the game itself always starts tracks from the top.
func play_context(context_id: String, fade_sec: float = DEFAULT_FADE_SEC, start_offset: float = 0.0) -> String:
	var resolved_track_id: String = resolve_track_id(context_id)
	if resolved_track_id.is_empty():
		return ""

	if resolved_track_id == _current_track_id and not _is_stopping:
		if _is_headless:
			_current_context = context_id
			return _current_track_id
		if _players.size() >= 2 and _players[_active_idx].playing and (not _fade_active[_active_idx] or _fade_is_in[_active_idx]):
			_current_context = context_id
			return _current_track_id

	_current_context = context_id
	_current_track_id = resolved_track_id
	_is_stopping = false

	if _is_headless:
		return _current_track_id

	if _players.size() < 2:
		_build_players()

	var stream: AudioStream = _load_track_stream(resolved_track_id)
	if stream == null:
		return ""

	var old_idx: int = _active_idx
	var new_idx: int = 1 - _active_idx
	_active_idx = new_idx

	var dur: float = maxf(0.0, fade_sec)

	# Fade out outgoing player if active
	if _players[old_idx].playing:
		if dur <= 0.001:
			_fade_active[old_idx] = false
			_player_weight[old_idx] = 0.0
			_players[old_idx].volume_db = SILENT_DB
			_players[old_idx].stop()
		else:
			_fade_active[old_idx] = true
			_fade_is_in[old_idx] = false
			_fade_elapsed[old_idx] = 0.0
			_fade_duration[old_idx] = dur
			_fade_start_weight[old_idx] = maxf(_player_weight[old_idx], 0.01)
	else:
		_fade_active[old_idx] = false
		_player_weight[old_idx] = 0.0
		_players[old_idx].volume_db = SILENT_DB

	# Start and fade in incoming player
	var in_player: AudioStreamPlayer = _players[new_idx]
	in_player.stop()
	in_player.stream = stream
	if dur <= 0.001:
		_fade_active[new_idx] = false
		_fade_is_in[new_idx] = true
		_player_weight[new_idx] = 1.0
		_apply_player_volume(new_idx)
		in_player.play(_clamped_offset(stream, start_offset))
	else:
		_fade_active[new_idx] = true
		_fade_is_in[new_idx] = true
		_fade_elapsed[new_idx] = 0.0
		_fade_duration[new_idx] = dur
		_fade_start_weight[new_idx] = 0.0
		_player_weight[new_idx] = 0.0
		_apply_player_volume(new_idx)
		in_player.play(_clamped_offset(stream, start_offset))

	return _current_track_id


static func _clamped_offset(stream: AudioStream, start_offset: float) -> float:
	if start_offset <= 0.0:
		return 0.0
	var length: float = stream.get_length()
	return fmod(start_offset, length) if length > 0.0 else 0.0


func stop_bgm(fade_sec: float = 0.8) -> void:
	_current_context = ""
	_current_track_id = ""
	if _is_headless:
		_is_stopping = false
		return

	var dur: float = maxf(0.0, fade_sec)
	if dur <= 0.001:
		_is_stopping = false
		for i: int in range(_players.size()):
			_fade_active[i] = false
			_player_weight[i] = 0.0
			_players[i].volume_db = SILENT_DB
			_players[i].stop()
		return

	var any_fading: bool = false
	for i: int in range(_players.size()):
		if _players[i].playing:
			_fade_active[i] = true
			_fade_is_in[i] = false
			_fade_elapsed[i] = 0.0
			_fade_duration[i] = dur
			_fade_start_weight[i] = maxf(_player_weight[i], 0.01)
			any_fading = true
		else:
			_fade_active[i] = false
			_player_weight[i] = 0.0
			_players[i].volume_db = SILENT_DB
	_is_stopping = any_fading


func is_bgm_muted() -> bool:
	return _muted


func set_bgm_muted(muted: bool) -> void:
	if _muted == muted:
		return
	_muted = muted
	_apply_all_volumes()
	_save_prefs()
	bgm_mute_changed.emit(_muted)


func toggle_bgm_mute() -> bool:
	set_bgm_muted(not _muted)
	return _muted


func set_bgm_volume_linear(vol: float) -> void:
	var clamped: float = clampf(vol, 0.0, 1.0)
	if is_equal_approx(_volume_linear, clamped):
		return
	_volume_linear = clamped
	_apply_all_volumes()
	_save_prefs()


func get_bgm_volume_linear() -> float:
	return _volume_linear


## Showcase renders only: per-shot music gain on top of SHOWCASE_GAIN_DB (e.g. music-only map shots).
func set_showcase_extra_gain_db(db: float) -> void:
	if is_equal_approx(db, _showcase_extra_db):
		return
	_showcase_extra_db = db
	_apply_all_volumes()


func get_current_track_id() -> String:
	return _current_track_id


func get_current_context() -> String:
	return _current_context


func resolve_track_id(context_id: String) -> String:
	var candidates: Array[String] = _get_candidate_track_ids(context_id)
	for track_id: String in candidates:
		if not _resolve_track_path(track_id).is_empty():
			return track_id
	return ""


func has_dedicated_track(context_id: String) -> bool:
	var candidates: Array[String] = _get_candidate_track_ids(context_id)
	if candidates.is_empty():
		return false
	return not _resolve_track_path(candidates[0]).is_empty()


func _get_candidate_track_ids(context_id: String) -> Array[String]:
	var out: Array[String] = []
	if CONTEXT_CHAINS.has(context_id):
		var raw_list: Array = CONTEXT_CHAINS[context_id] as Array
		for item: Variant in raw_list:
			out.append(String(item))
		return out
	if context_id.begins_with("region_"):
		out.append("bgm_" + context_id)
		out.append("bgm_campaign_field")
		return out
	if context_id.begins_with("bgm_"):
		out.append(context_id)
		return out
	if not context_id.is_empty():
		out.append("bgm_" + context_id)
	return out


func _resolve_track_path(track_id: String) -> String:
	if _path_cache.has(track_id):
		return String(_path_cache[track_id])
	for ext: String in AUDIO_EXTENSIONS:
		var res_path: String = BGM_DIR + track_id + ext
		if ResourceLoader.exists(res_path):
			_path_cache[track_id] = res_path
			return res_path
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			_path_cache[track_id] = res_path
			return res_path
	_path_cache[track_id] = ""
	return ""


func _load_track_stream(track_id: String) -> AudioStream:
	if _stream_cache.has(track_id):
		return _stream_cache[track_id] as AudioStream
	var res_path: String = _resolve_track_path(track_id)
	if res_path.is_empty():
		return null
	var st: AudioStream = null
	if ResourceLoader.exists(res_path):
		st = ResourceLoader.load(res_path) as AudioStream
	if st == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			if res_path.ends_with(".wav"):
				st = AudioStreamWAV.load_from_file(abs_path)
			elif res_path.ends_with(".ogg"):
				st = AudioStreamOggVorbis.load_from_file(abs_path)
			elif res_path.ends_with(".mp3"):
				st = AudioStreamMP3.load_from_file(abs_path)
	if st != null:
		_ensure_stream_loop(st)
		_stream_cache[track_id] = st
	return st


func _ensure_stream_loop(st: AudioStream) -> void:
	if st is AudioStreamWAV:
		var wav: AudioStreamWAV = st as AudioStreamWAV
		if wav.loop_mode != AudioStreamWAV.LOOP_FORWARD:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		if wav.loop_end <= 0 and wav.mix_rate > 0:
			var length_sec: float = wav.get_length()
			if length_sec > 0.0:
				wav.loop_begin = 0
				wav.loop_end = int(round(length_sec * float(wav.mix_rate)))
	elif st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	elif st is AudioStreamMP3:
		(st as AudioStreamMP3).loop = true


func _build_players() -> void:
	if _players.size() == 2:
		return
	for p: AudioStreamPlayer in _players:
		p.queue_free()
	_players.clear()
	for i: int in range(2):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.name = "BgmPlayer_%d" % i
		p.volume_db = SILENT_DB
		add_child(p)
		_players.append(p)
		_fade_active[i] = false
		_fade_is_in[i] = false
		_fade_elapsed[i] = 0.0
		_fade_duration[i] = 0.0
		_fade_start_weight[i] = 0.0
		_player_weight[i] = 0.0


func _apply_all_volumes() -> void:
	if _is_headless:
		return
	for i: int in range(_players.size()):
		_apply_player_volume(i)


func _apply_player_volume(idx: int) -> void:
	if idx < 0 or idx >= _players.size():
		return
	# Showcase renders ignore the player's mute/volume prefs and lift the music so it carries the trailer.
	var showcase: bool = GameSession.showcase_mode
	var vol_lin: float = DEFAULT_VOLUME_LINEAR if showcase else _volume_linear
	if (_muted and not showcase) or vol_lin <= 0.0001:
		_players[idx].volume_db = SILENT_DB
		return
	var gain_db: float = (SHOWCASE_GAIN_DB + _showcase_extra_db) if showcase else 0.0
	var max_db: float = BASE_VOLUME_DB + gain_db
	var target_lin: float = db_to_linear(max_db) * vol_lin
	var w: float = clampf(_player_weight[idx], 0.0, 1.0)
	if _fade_active[idx] and _fade_is_in[idx]:
		var start_lin: float = minf(db_to_linear(FADE_IN_START_DB), target_lin)
		var cur_lin: float = lerpf(start_lin, target_lin, w)
		_players[idx].volume_db = clampf(linear_to_db(maxf(cur_lin, 0.00001)), SILENT_DB, max_db)
	else:
		if w <= 0.0001:
			_players[idx].volume_db = SILENT_DB
		else:
			var cur_lin: float = target_lin * w
			_players[idx].volume_db = clampf(linear_to_db(maxf(cur_lin, 0.00001)), SILENT_DB, max_db)


func _load_prefs() -> void:
	if _is_headless:
		return
	# Prefer unified GameSettings file; fall back to legacy audio prefs for one-time migration.
	var src_path: String = GameSettings.SETTINGS_PATH if FileAccess.file_exists(GameSettings.SETTINGS_PATH) else PREFS_PATH
	if not FileAccess.file_exists(src_path):
		return
	var f: FileAccess = FileAccess.open(src_path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed as Dictionary
	if data.has("bgm_muted"):
		_muted = bool(data.get("bgm_muted", false))
	if data.has("bgm_volume"):
		_volume_linear = clampf(float(data.get("bgm_volume", DEFAULT_VOLUME_LINEAR)), 0.0, 1.0)


func _save_prefs() -> void:
	# Canonical persistence is owned by GameSettings (user://empty_crown_settings.json).
	return
