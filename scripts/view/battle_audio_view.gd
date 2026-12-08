class_name BattleAudioView
extends Node3D
## Pure presentation-layer 3D/2D battlefield audio manager for Calardia.
## Loads `.ogg` / `.mp3` (e.g. ElevenLabs Sound Effects) or `.wav` from `res://assets/audio/`.
## Features 3D distance attenuation, pooled players, per-category throttle anti-clipping,
## random pitch variation, dynamic biome wind, and cavalry hoofbeat intensity mixing.

const AUDIO_DIR: String = "res://assets/audio/"
const POOL_3D_SIZE: int = 14
const POOL_2D_SIZE: int = 6

const SOUND_VARIANTS: Dictionary = {
	"melee_steel": ["melee_steel_01", "melee_steel_02", "melee_steel_03"],
	"melee_shield": ["melee_shield_01", "melee_shield_02", "melee_shield_03"],
	"arrow_hit_shield": ["arrow_hit_shield", "melee_shield_01"],
	"arrow_hit_flesh": ["arrow_hit_flesh", "melee_shield_02"],
	"ranged_bow": ["ranged_bow_01", "ranged_bow_02"],
	"ranged_crossbow": ["ranged_crossbow", "ranged_crossbow_02"],
	"ranged_throw": ["ranged_throw"],
	"charge_impact": ["charge_impact", "charge_impact_02"],
	"pike_brace_counter": ["pike_brace_counter"],
	"ladder_raise": ["ladder_raise"],
	"gate_ram_hit": ["gate_ram_hit"],
	"gate_break": ["gate_break"],
	"siege_wall_captured": ["siege_wall_captured"],
	# The generated skill_battle_buff.mp3 came out as a shrill synthetic tone (70% of its energy at 0.7-2.5 kHz);
	# reuse the warm bronze start horn until a better take is generated.
	"skill_battle_buff": ["horn_start"],
	"cmd_move": ["cmd_move"],
	"cmd_attack": ["cmd_attack"],
	"cmd_formation": ["cmd_formation"],
	"horn_start": ["horn_start"],
	"horn_rally": ["horn_rally"],
	"rout_drum": ["rout_drum"],
	"battle_victory": ["battle_victory"],
	"battle_defeat": ["battle_defeat"],
	"voice_cmd_move": ["voice_cmd_move_01", "voice_cmd_move_02"],
	"voice_cmd_attack": ["voice_cmd_attack_01", "voice_cmd_attack_02"],
	"voice_cmd_formation": ["voice_cmd_formation"],
	"voice_warcry": ["voice_warcry_01", "voice_warcry_02"],
	"voice_grunt": ["voice_grunt_01", "voice_grunt_02"],
}

const LOOP_KEYS: Array[String] = [
	"amb_wind_field",
	"amb_wind_snow",
	"amb_wind_desert",
	"loop_hooves",
	"loop_melee_crowd",
]

const COOLDOWN_MS: Dictionary = {
	"melee_steel": 65,
	"melee_shield": 80,
	"arrow_hit_shield": 75,
	"arrow_hit_flesh": 85,
	"ranged_bow": 75,
	"ranged_crossbow": 90,
	"ranged_throw": 85,
	"charge_impact": 260,
	"pike_brace_counter": 280,
	"ladder_raise": 260,
	"gate_ram_hit": 900,
	"gate_break": 1200,
	"siege_wall_captured": 1800,
	"skill_battle_buff": 1200,
	"rout_drum": 1400,
	"horn_rally": 2600,
	"cmd_move": 70,
	"cmd_attack": 90,
	"cmd_formation": 90,
	"voice_cmd_move": 2400,
	"voice_cmd_attack": 2800,
	"voice_cmd_formation": 2400,
	"voice_warcry": 3600,
	"voice_grunt": 1100,
}

var muted: bool = false

var _streams: Dictionary = {} # base_name -> AudioStream
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _pool_2d: Array[AudioStreamPlayer] = []
var _next_3d: int = 0
var _next_2d: int = 0

var _amb_player: AudioStreamPlayer
var _hooves_player: AudioStreamPlayer
var _melee_crowd_player: AudioStreamPlayer
var _voice_cmd_player: AudioStreamPlayer
var _pending_voice_timer: float = 0.0
var _pending_voice_stream: AudioStream = null
var _pending_voice_db: float = -7.0
var _pending_voice_pitch: float = 1.0
var _voice_fade_in: float = 1.0
var _voice_target_db: float = -7.0
var _current_amb_key: String = ""
var _hooves_level: float = 0.0
var _melee_crowd_level: float = 0.0
var _intensity_scan_timer: float = 0.0
var _cached_gallopers: int = 0
var _cached_melee_fighters: int = 0
var _last_play_ms: Dictionary = {} # category -> int
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	muted = false
	_rng.randomize()
	_preload_all_streams()
	_build_pools()


func _exit_tree() -> void:
	if _amb_player != null:
		_amb_player.stop()
		_amb_player.stream = null
	if _hooves_player != null:
		_hooves_player.stop()
		_hooves_player.stream = null
	if _melee_crowd_player != null:
		_melee_crowd_player.stop()
		_melee_crowd_player.stream = null
	if _voice_cmd_player != null:
		_voice_cmd_player.stop()
		_voice_cmd_player.stream = null
	_pending_voice_stream = null
	for p3 in _pool_3d:
		p3.stop()
		p3.stream = null
	for p2 in _pool_2d:
		p2.stop()
		p2.stream = null
	_streams.clear()


func is_muted() -> bool:
	return muted


func _is_sfx_silenced() -> bool:
	return muted or not GameSettings.is_sfx_audible()


func set_muted(value: bool) -> void:
	if muted == value:
		return
	muted = value
	_apply_local_mute_state()


func toggle_mute() -> bool:
	muted = not muted
	_apply_local_mute_state()
	return muted


func _apply_local_mute_state() -> void:
	if muted:
		if _amb_player != null:
			_amb_player.volume_db = -80.0
			_amb_player.stream_paused = true
		if _hooves_player != null:
			_hooves_player.volume_db = -80.0
			_hooves_player.stream_paused = true
		if _melee_crowd_player != null:
			_melee_crowd_player.volume_db = -80.0
			_melee_crowd_player.stream_paused = true
		if _voice_cmd_player != null:
			_voice_cmd_player.stop()
		_pending_voice_stream = null
		_pending_voice_timer = 0.0
		for p3 in _pool_3d:
			if p3.playing:
				p3.stop()
		for p2 in _pool_2d:
			if p2.playing:
				p2.stop()
		_hooves_level = 0.0
		_melee_crowd_level = 0.0
		_cached_gallopers = 0
		_cached_melee_fighters = 0
	else:
		if _amb_player != null:
			_amb_player.stream_paused = false
		if _hooves_player != null:
			_hooves_player.stream_paused = false
		if _melee_crowd_player != null:
			_melee_crowd_player.stream_paused = false


func start_battle(biome: String, play_horn: bool = true) -> void:
	var amb_key: String = "amb_wind_field"
	if biome == "snow":
		amb_key = "amb_wind_snow"
	elif biome == "desert":
		amb_key = "amb_wind_desert"

	var silenced: bool = _is_sfx_silenced()
	var sfx_db: float = GameSettings.get_sfx_volume_db_offset()
	if amb_key != _current_amb_key or not _amb_player.playing:
		_current_amb_key = amb_key
		var st: AudioStream = _streams.get(amb_key, null) as AudioStream
		if st != null:
			_amb_player.stream = st
			_amb_player.volume_db = -80.0 if silenced else maxf(-80.0, -17.0 + sfx_db)
			_amb_player.play()
			_amb_player.stream_paused = muted

	var hst: AudioStream = _streams.get("loop_hooves", null) as AudioStream
	if hst != null and not _hooves_player.playing:
		_hooves_player.stream = hst
		_hooves_player.volume_db = -80.0 if silenced else maxf(-80.0, -48.0 + sfx_db)
		_hooves_player.play()
		_hooves_player.stream_paused = muted
	_hooves_level = 0.0

	var cst: AudioStream = _streams.get("loop_melee_crowd", null) as AudioStream
	if cst != null and not _melee_crowd_player.playing:
		_melee_crowd_player.stream = cst
		_melee_crowd_player.volume_db = -80.0 if silenced else maxf(-80.0, -48.0 + sfx_db)
		_melee_crowd_player.play()
		_melee_crowd_player.stream_paused = muted
	_melee_crowd_level = 0.0

	if play_horn:
		play_2d("horn_start", -7.5, 0.03)


func play_command(kind: String) -> void:
	match kind:
		"move":
			play_2d("cmd_move", -11.0, 0.06)
			_queue_command_voice("voice_cmd_move", -7.5, 0.03)
		"attack":
			play_2d("cmd_attack", -8.5, 0.05)
			_queue_command_voice("voice_cmd_attack", -5.8, 0.03)
		"formation":
			play_2d("cmd_formation", -10.5, 0.06)
			_queue_command_voice("voice_cmd_formation", -7.2, 0.03)


func _queue_command_voice(category: String, base_db: float, pitch_jitter: float) -> void:
	if _is_sfx_silenced():
		return
	if _voice_cmd_player == null or _voice_cmd_player.playing or _pending_voice_stream != null:
		return
	if not _can_trigger(category):
		return
	var st: AudioStream = _pick_variant_stream(category)
	if st == null:
		return
	# Slight 75ms delay after command drum + soft 35ms ramp-in eliminates any abrupt burst/pop
	_pending_voice_stream = st
	_pending_voice_db = base_db
	_pending_voice_pitch = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	_pending_voice_timer = 0.075


func play_battle_end(victory: bool) -> void:
	play_2d("battle_victory" if victory else "battle_defeat", -6.0, 0.02)


func consume_world_events(world: BattleWorld) -> void:
	if world == null or muted:
		return

	# 1. Melee steel clashes, shield blocks & ranged impact foley (throttled per category)
	for hit in world.recent_melee_hits:
		var pos: Vector3 = hit["pos"] as Vector3
		var blocked: bool = bool(hit.get("blocked", false))
		var canopy: bool = bool(hit.get("canopy_blocked", false))
		var is_ranged_hit: bool = bool(hit.get("ranged", false))
		var heavy: bool = bool(hit.get("heavy", false))
		if canopy:
			continue
		if is_ranged_hit:
			# Distinct arrow/bolt impact foley on wooden shields vs padded armor/flesh
			if blocked:
				play_3d("arrow_hit_shield", pos, -7.5, 0.10)
			else:
				play_3d("arrow_hit_flesh", pos, -9.5 if heavy else -11.0, 0.10)
		elif blocked:
			play_3d("melee_shield", pos, -5.0 if heavy else -7.5, 0.10)
		else:
			play_3d("melee_steel", pos, -8.5 if heavy else -10.5, 0.10)
			if heavy and _rng.randf() < 0.35:
				play_3d("voice_grunt", pos, -10.0, 0.08)

	# 2. Ranged volleys (bows, crossbows, throwing axes & javelins)
	for shot in world.recent_ranged_shots:
		var spos: Vector3 = shot["pos"] as Vector3
		var kind: String = String(shot.get("kind", "arrow"))
		match kind:
			"bolt":
				play_3d("ranged_crossbow", spos, -7.0, 0.08)
			"throwing_axe", "javelin":
				play_3d("ranged_throw", spos, -6.0, 0.10)
			_:
				play_3d("ranged_bow", spos, -8.0, 0.09)

	# 3. Cavalry charge shock impacts (or braced pike counter-impales) & battle cries
	for ch in world.recent_charge_impacts:
		var cpos: Vector3 = ch["pos"] as Vector3
		var countered: bool = bool(ch.get("countered", false))
		var shock: float = float(ch.get("shock", 18.0))
		if countered:
			if _streams.has("pike_brace_counter"):
				play_3d("pike_brace_counter", cpos, -4.5, 0.08)
			else:
				play_3d("melee_steel", cpos, -3.5, 0.08)
				play_3d("melee_shield", cpos, -4.5, 0.08)
		else:
			var db: float = clampf(-8.5 + (shock - 18.0) * 0.12, -10.0, -4.5)
			play_3d("charge_impact", cpos, db, 0.08)
			play_3d("voice_warcry", cpos, -10.0, 0.06)

	# 4. Siege ladder slam / gate battering / gate breach / wall capture & commander skills
	for sev in world.recent_siege_events:
		var etype: String = String(sev.get("type", ""))
		var spos_s: Vector3 = sev.get("pos", Vector3.ZERO) as Vector3
		if etype == "ladder_raised":
			play_3d("ladder_raise", spos_s, -3.5, 0.06)
			play_3d("voice_warcry", spos_s, -9.0, 0.06)
		elif etype == "ladder_pushed":
			play_3d("ladder_raise", spos_s, -3.5, 0.06)
		elif etype == "gate_hit":
			play_3d("gate_ram_hit", spos_s, -5.5, 0.08)
		elif etype == "gate_breached" or etype == "village_barricade_broken":
			if spos_s.length_squared() > 0.01:
				play_3d("gate_break", spos_s, -3.5, 0.05)
			else:
				play_2d("gate_break", -7.5, 0.04)
		elif etype == "wall_taken":
			play_2d("siege_wall_captured", -8.5, 0.03)

	for sk in world.recent_skill_events:
		var sk_team: int = int(sk.get("team", 0))
		play_2d("skill_battle_buff", -10.0 if sk_team == 0 else -15.0, 0.04)

	# 5. Squad routs & rallies
	for rout in world.recent_rout_events:
		var is_ally: bool = int(rout.get("team", 0)) == 0
		play_2d("rout_drum", -13.0 if is_ally else -17.0, 0.05)

	for rev in world.recent_rally_events:
		var is_ally: bool = int(rev.get("team", 0)) == 0
		play_2d("horn_rally", -24.0 if is_ally else -28.0, 0.04)
		play_3d("voice_warcry", rev.get("pos", Vector3.ZERO) as Vector3, -9.0 if is_ally else -12.0, 0.06)


func update_continuous(world: BattleWorld, cam_dist: float, paused: bool, dt: float) -> void:
	if _is_sfx_silenced():
		_cached_gallopers = 0
		_cached_melee_fighters = 0
		_hooves_level = 0.0
		_melee_crowd_level = 0.0
		if _amb_player != null:
			_amb_player.volume_db = -80.0
		if _hooves_player != null:
			_hooves_player.volume_db = -80.0
		if _melee_crowd_player != null:
			_melee_crowd_player.volume_db = -80.0
		if _voice_cmd_player != null and _voice_cmd_player.playing:
			_voice_cmd_player.stop()
		_pending_voice_stream = null
		return

	var sfx_db: float = GameSettings.get_sfx_volume_db_offset()

	# Ambient wind softens gently when zoomed in close, swells slightly at high RTS overview
	if _amb_player != null and _amb_player.playing:
		var zoom_t: float = clampf((cam_dist - 15.0) / 53.0, 0.0, 1.0)
		var target_amb_db: float = lerpf(-21.0, -14.5, zoom_t)
		if paused:
			target_amb_db -= 5.0
		target_amb_db = maxf(-80.0, target_amb_db + sfx_db)
		_amb_player.volume_db = lerpf(_amb_player.volume_db, target_amb_db, minf(1.0, dt * 4.0))

	# Dynamic cavalry gallop & melee combat crowd loops (throttled to 10Hz scan, skipped when paused/muted)
	if world == null or paused or world.battle_over:
		_cached_gallopers = 0
		_cached_melee_fighters = 0
	else:
		_intensity_scan_timer -= dt
		if _intensity_scan_timer <= 0.0:
			_intensity_scan_timer = 0.10
			var g_cnt: int = 0
			var m_cnt: int = 0
			for s in world.all_soldiers:
				if not s.alive or s.exited_map:
					continue
				if s.mounted and s.vel.length_squared() > 30.0:
					g_cnt += 1
				if s.in_melee:
					m_cnt += 1
			_cached_gallopers = g_cnt
			_cached_melee_fighters = m_cnt
	var gallopers: int = _cached_gallopers
	var melee_fighters: int = _cached_melee_fighters

	var zoom_atten: float = lerpf(1.0, 0.45, clampf((cam_dist - 15.0) / 53.0, 0.0, 1.0))
	if _hooves_player != null and _hooves_player.playing:
		var target_lvl: float = clampf(float(gallopers) / 20.0, 0.0, 1.0) * zoom_atten
		_hooves_level = lerpf(_hooves_level, target_lvl, minf(1.0, dt * 4.5))
		var base_hooves: float = -48.0 if _hooves_level < 0.02 else lerpf(-28.0, -13.0, _hooves_level)
		_hooves_player.volume_db = maxf(-80.0, base_hooves + sfx_db)

	if _melee_crowd_player != null and _melee_crowd_player.playing:
		var target_crowd: float = clampf(float(melee_fighters) / 36.0, 0.0, 1.0) * lerpf(1.0, 0.55, clampf((cam_dist - 15.0) / 53.0, 0.0, 1.0))
		_melee_crowd_level = lerpf(_melee_crowd_level, target_crowd, minf(1.0, dt * 3.5))
		var base_crowd: float = -48.0 if _melee_crowd_level < 0.02 else lerpf(-24.0, -8.5, _melee_crowd_level)
		_melee_crowd_player.volume_db = maxf(-80.0, base_crowd + sfx_db)

	# Trigger queued command voice after brief drum-separation delay, then smooth 35ms fade-in
	if _pending_voice_stream != null and _voice_cmd_player != null:
		_pending_voice_timer -= dt
		if _pending_voice_timer <= 0.0:
			_voice_cmd_player.stream = _pending_voice_stream
			_voice_cmd_player.pitch_scale = _pending_voice_pitch
			_voice_target_db = maxf(-80.0, _pending_voice_db + sfx_db)
			_voice_fade_in = 0.0
			_voice_cmd_player.volume_db = minf(-30.0, _voice_target_db)
			_voice_cmd_player.play()
			_pending_voice_stream = null
	if _voice_cmd_player != null and _voice_cmd_player.playing and _voice_fade_in < 1.0:
		_voice_fade_in = minf(1.0, _voice_fade_in + dt / 0.035)
		_voice_cmd_player.volume_db = lerpf(minf(-30.0, _voice_target_db), _voice_target_db, _voice_fade_in)


func play_3d(category: String, world_pos: Vector3, base_db: float = -6.0, pitch_jitter: float = 0.08) -> void:
	if _is_sfx_silenced():
		return
	if not _can_trigger(category):
		return
	var stream: AudioStream = _pick_variant_stream(category)
	if stream == null or _pool_3d.is_empty():
		return
	var p: AudioStreamPlayer3D = null
	var n3: int = _pool_3d.size()
	for i in range(n3):
		var cand: AudioStreamPlayer3D = _pool_3d[(_next_3d + i) % n3]
		if not cand.playing:
			p = cand
			_next_3d = (_next_3d + i + 1) % n3
			break
	if p == null:
		p = _pool_3d[_next_3d]
		_next_3d = (_next_3d + 1) % n3
	p.global_position = world_pos
	p.stream = stream
	p.volume_db = base_db + GameSettings.get_sfx_volume_db_offset() + _rng.randf_range(-1.5, 1.0)
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	p.play()


func play_2d(category: String, base_db: float = -8.0, pitch_jitter: float = 0.04) -> void:
	if _is_sfx_silenced():
		return
	if not _can_trigger(category):
		return
	var stream: AudioStream = _pick_variant_stream(category)
	if stream == null or _pool_2d.is_empty():
		return
	var p: AudioStreamPlayer = null
	var n2: int = _pool_2d.size()
	for i in range(n2):
		var cand: AudioStreamPlayer = _pool_2d[(_next_2d + i) % n2]
		if not cand.playing:
			p = cand
			_next_2d = (_next_2d + i + 1) % n2
			break
	if p == null:
		p = _pool_2d[_next_2d]
		_next_2d = (_next_2d + 1) % n2
	p.stream = stream
	p.volume_db = base_db + GameSettings.get_sfx_volume_db_offset() + _rng.randf_range(-0.8, 0.8)
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	p.play()


func _can_trigger(category: String) -> bool:
	var cd: int = int(COOLDOWN_MS.get(category, 60))
	var now: int = Time.get_ticks_msec()
	var prev: int = int(_last_play_ms.get(category, -99999))
	if now - prev < cd:
		return false
	_last_play_ms[category] = now
	return true


func _pick_variant_stream(category: String) -> AudioStream:
	var list_var: Variant = SOUND_VARIANTS.get(category, null)
	if list_var == null:
		return _streams.get(category, null) as AudioStream
	var arr: Array = list_var as Array
	if arr.is_empty():
		return null
	var key: String = String(arr[_rng.randi_range(0, arr.size() - 1)])
	return _streams.get(key, null) as AudioStream


func _preload_all_streams() -> void:
	_streams.clear()
	for key in LOOP_KEYS:
		var st: AudioStream = _load_audio_asset(key, true)
		if st != null:
			_streams[key] = st
	for arr_var in SOUND_VARIANTS.values():
		for key_var in (arr_var as Array):
			var key: String = String(key_var)
			if _streams.has(key):
				continue
			var st: AudioStream = _load_audio_asset(key, false)
			if st != null:
				_streams[key] = st


func _load_audio_asset(base_name: String, looping: bool) -> AudioStream:
	# Priority: `.ogg` > `.mp3` (ElevenLabs direct download) > `.wav` (baseline pack)
	for ext in [".ogg", ".mp3", ".wav"]:
		var res_path: String = AUDIO_DIR + base_name + ext
		var st: AudioStream = null
		if ResourceLoader.exists(res_path):
			st = ResourceLoader.load(res_path) as AudioStream
		if st == null:
			var abs_path: String = ProjectSettings.globalize_path(res_path)
			if FileAccess.file_exists(abs_path):
				if ext == ".wav":
					st = AudioStreamWAV.load_from_file(abs_path)
				elif ext == ".ogg":
					st = AudioStreamOggVorbis.load_from_file(abs_path)
				elif ext == ".mp3":
					st = AudioStreamMP3.load_from_file(abs_path)
		if st != null:
			if looping:
				_configure_loop(st)
			return st
	return null


func _configure_loop(st: AudioStream) -> void:
	if st is AudioStreamWAV:
		var wav: AudioStreamWAV = st as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		var bytes_per_sample: int = 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
		var ch: int = 2 if wav.stereo else 1
		wav.loop_end = maxi(1, wav.data.size() / maxi(1, bytes_per_sample * ch))
	elif st is AudioStreamOggVorbis:
		(st as AudioStreamOggVorbis).loop = true
	elif st is AudioStreamMP3:
		(st as AudioStreamMP3).loop = true


func _build_pools() -> void:
	_amb_player = AudioStreamPlayer.new()
	_amb_player.name = "AmbientWindPlayer"
	add_child(_amb_player)

	_hooves_player = AudioStreamPlayer.new()
	_hooves_player.name = "CavalryHoovesPlayer"
	add_child(_hooves_player)

	_melee_crowd_player = AudioStreamPlayer.new()
	_melee_crowd_player.name = "MeleeCrowdPlayer"
	add_child(_melee_crowd_player)

	_voice_cmd_player = AudioStreamPlayer.new()
	_voice_cmd_player.name = "CommandVoicePlayer"
	add_child(_voice_cmd_player)

	for i in range(POOL_3D_SIZE):
		var p3: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
		p3.name = "SFX3D_%d" % i
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.unit_size = 18.0
		p3.max_distance = 115.0
		p3.attenuation_filter_cutoff_hz = 4800.0
		add_child(p3)
		_pool_3d.append(p3)

	for j in range(POOL_2D_SIZE):
		var p2: AudioStreamPlayer = AudioStreamPlayer.new()
		p2.name = "SFX2D_%d" % j
		add_child(p2)
		_pool_2d.append(p2)
