extends SceneTree
## Renders the 2D hand-painted prologue ("冬至颁历 / The Empty Crown") cleanly
## under Godot 4 Movie Maker (--write-movie <out.avi> --fixed-fps 30 --resolution 1920x1080).
## Hides the corner skip prompt and quits automatically with a brief black tail when finished.

var _intro: CampaignIntro2DView
var _elapsed: float = 0.0
var _max_seconds: float = -1.0
var _tail_remaining: float = -1.0
var _last_cut: int = -1


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--max-seconds="):
			_max_seconds = arg.trim_prefix("--max-seconds=").to_float()

	GameSession.intro_replay = true
	var packed: PackedScene = load("res://scenes/campaign_intro_2d.tscn") as PackedScene
	if packed == null:
		push_error("Failed to load res://scenes/campaign_intro_2d.tscn")
		quit(1)
		return

	_intro = packed.instantiate() as CampaignIntro2DView
	_intro.change_scene_on_finish = false
	_intro.show_skip_prompt = false
	_intro.set_anchors_preset(Control.PRESET_FULL_RECT)
	_intro.finished.connect(_on_intro_finished)
	root.add_child(_intro)
	print("[RenderIntro2D] Started | viewport=%s | cuts=%d" % [str(root.size), _intro.cuts.size()])


func _process(delta: float) -> bool:
	_elapsed += delta
	if _intro != null:
		var idx: int = _intro.current_cut_index()
		if idx != _last_cut and idx >= 0 and idx < _intro.cuts.size():
			_last_cut = idx
			print("[RenderIntro2D] t=%.2fs cut=%d/%d (%s)" % [
				_elapsed, idx + 1, _intro.cuts.size(), String(_intro.cuts[idx].get("id", ""))
			])
	if _max_seconds > 0.0 and _elapsed >= _max_seconds:
		print("[RenderIntro2D] Reached --max-seconds=%.2f, stopping." % _max_seconds)
		quit(0)
		return true
	if _tail_remaining >= 0.0:
		_tail_remaining -= delta
		if _tail_remaining <= 0.0:
			print("[RenderIntro2D] Complete | total_sim_time=%.2fs" % _elapsed)
			quit(0)
			return true
	return false


func _on_intro_finished() -> void:
	# Keep 0.6s of clean black silence at the end so video players don't clip the fade-out.
	_tail_remaining = 0.6
