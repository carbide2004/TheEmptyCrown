extends SceneTree
## Renders the automated gameplay showcase (data/showcase.json) under Godot 4 Movie Maker:
##   --write-movie <out.avi> --fixed-fps 60 -s res://tools/render_showcase_movie.gd
##   [-- --playlist=full|battle --shot=S11 --max-seconds=3]   (--shot overrides --playlist)
## The ShowcaseDirector lives on root so it survives scene changes; quits after a 0.6s black tail.

var _director: ShowcaseDirector
var _elapsed: float = 0.0
var _max_seconds: float = -1.0
var _tail_remaining: float = -1.0
var _last_shot: String = ""
## Frames left before quitting: music is stopped and the director freed first, so the audio server
## releases the BGM playback and no detached view is orphaned (clean exit, no leaked resources).
var _quit_frames: int = -1


func _initialize() -> void:
	var shot: String = ""
	var playlist: String = ShowcaseDirector.DEFAULT_PLAYLIST
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--max-seconds="):
			_max_seconds = arg.trim_prefix("--max-seconds=").to_float()
		elif arg.begins_with("--shot="):
			shot = arg.trim_prefix("--shot=").strip_edges()
		elif arg.begins_with("--playlist="):
			playlist = arg.trim_prefix("--playlist=").strip_edges()

	GameSession.showcase_mode = true
	_director = ShowcaseDirector.new()
	_director.name = "ShowcaseDirector"
	_director.shot_filter = shot
	_director.playlist = playlist
	_director.finished.connect(_on_finished)
	root.add_child(_director)
	print("[RenderShowcase] Started | viewport=%s | playlist=%s | shot=%s" % [str(root.size), playlist, shot if not shot.is_empty() else "<all>"])


func _process(delta: float) -> bool:
	if _quit_frames >= 0:
		_quit_frames -= 1
		if _quit_frames < 0:
			quit(0)
			return true
		return false
	_elapsed += delta
	if _director != null:
		var sid: String = _director.current_shot_id()
		if sid != _last_shot and not sid.is_empty():
			_last_shot = sid
			print("[RenderShowcase] t=%.2fs shot=%s" % [_elapsed, sid])
	if _max_seconds > 0.0 and _elapsed >= _max_seconds:
		print("[RenderShowcase] Reached --max-seconds=%.2f, stopping." % _max_seconds)
		_begin_quit()
		return false
	if _tail_remaining >= 0.0:
		_tail_remaining -= delta
		if _tail_remaining <= 0.0:
			print("[RenderShowcase] Complete | total_time=%.2fs" % _elapsed)
			_begin_quit()
			return false
	return false


func _begin_quit() -> void:
	var bgm: Node = root.get_node_or_null("BgmManager")
	if bgm != null:
		bgm.call("stop_bgm", 0.0)
	if _director != null:
		_director.shutdown()
		_director.queue_free()
		_director = null
	_quit_frames = 2


func _on_finished() -> void:
	if not _director.campaign_errors.is_empty():
		printerr("[RenderShowcase] %d campaign shot error(s):\n  %s" % [_director.campaign_errors.size(), "\n  ".join(_director.campaign_errors)])
	# Keep 0.6s of clean black at the end so video players don't clip the fade-out.
	_tail_remaining = 0.6
