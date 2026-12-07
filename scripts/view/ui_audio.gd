extends Node
## Lightweight global UI button click audio (autoloaded as UIAudio).
## Plays a restrained, dry medieval wood/leather click on button presses across all scenes,
## survives scene transitions cleanly, and obeys Master bus mute automatically.

const AUDIO_DIR: String = "res://assets/audio/"
const CLICK_VARIANTS: Array[String] = ["ui_click_01", "ui_click_02"]
const POOL_SIZE: int = 3
const CLICK_COOLDOWN_MS: int = 45
const BASE_VOLUME_DB: float = -11.5
const PITCH_JITTER: float = 0.035

var _streams: Array[AudioStream] = []
var _pool: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _last_play_ms: int = -99999
var _sfx_volume_linear: float = 0.85
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_load_streams()
	_build_pool()
	var tree: SceneTree = get_tree()
	if tree != null:
		tree.node_added.connect(_on_node_added)
		if tree.root != null:
			tree.root.theme = UITheme.get_global_theme()
			_hook_subtree(tree.root)


func _exit_tree() -> void:
	var tree: SceneTree = get_tree()
	if tree != null and tree.node_added.is_connected(_on_node_added):
		tree.node_added.disconnect(_on_node_added)
	for p in _pool:
		p.stop()
		p.stream = null
	_pool.clear()
	_streams.clear()


func set_sfx_volume_linear(vol: float) -> void:
	_sfx_volume_linear = clampf(vol, 0.0, 1.0)


func get_sfx_volume_linear() -> float:
	return _sfx_volume_linear


func play_click() -> void:
	if _streams.is_empty() or _pool.is_empty() or _sfx_volume_linear <= 0.001:
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_play_ms < CLICK_COOLDOWN_MS:
		return
	_last_play_ms = now_ms

	var p: AudioStreamPlayer = _pool[_next_player]
	_next_player = (_next_player + 1) % _pool.size()
	p.stream = _streams[_rng.randi_range(0, _streams.size() - 1)]
	p.volume_db = BASE_VOLUME_DB + linear_to_db(_sfx_volume_linear) + _rng.randf_range(-0.6, 0.5)
	p.pitch_scale = 1.0 + _rng.randf_range(-PITCH_JITTER, PITCH_JITTER)
	p.play()


func _on_node_added(node: Node) -> void:
	_apply_medieval_theme(node)
	_hook_button(node)


func _hook_subtree(root: Node) -> void:
	_apply_medieval_theme(root)
	_hook_button(root)
	for child in root.get_children():
		_hook_subtree(child)


func _apply_medieval_theme(node: Node) -> void:
	if node is Control:
		var ctrl: Control = node as Control
		var parent: Node = ctrl.get_parent()
		if ctrl.theme == null and (parent == null or not (parent is Control)):
			ctrl.theme = UITheme.get_global_theme()


func _hook_button(node: Node) -> void:
	if not (node is BaseButton):
		return
	var btn: BaseButton = node as BaseButton
	if btn.has_meta("ui_audio_silent"):
		return
	var cb: Callable = _on_button_pressed.bind(btn)
	if not btn.pressed.is_connected(cb):
		btn.pressed.connect(cb)
	if btn is OptionButton:
		var opt: OptionButton = btn as OptionButton
		if not opt.item_selected.is_connected(_on_option_selected):
			opt.item_selected.connect(_on_option_selected)


func _on_button_pressed(btn: BaseButton) -> void:
	if btn != null and btn.has_meta("ui_audio_silent"):
		return
	play_click()


func _on_option_selected(_index: int) -> void:
	play_click()


func _load_streams() -> void:
	_streams.clear()
	for base_name in CLICK_VARIANTS:
		var st: AudioStream = _load_audio_asset(base_name)
		if st != null:
			_streams.append(st)


func _load_audio_asset(base_name: String) -> AudioStream:
	# Priority matches BattleAudioView (.ogg > .mp3 > .wav) for drop-in foley replacement.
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
			return st
	return null


func _build_pool() -> void:
	for i in range(POOL_SIZE):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.name = "UIClick_%d" % i
		add_child(p)
		_pool.append(p)
