class_name MainMenuAtmosphere
extends Control
## Lightweight painterly foreground atmosphere for the Main Menu living key-art:
## drifts warm sunlit dust motes, distant highland mist wisps, and wind-carried embers
## in sync with the banner & cloak breeze without obstructing UI readability.

const MOTE_COUNT: int = 30

var _motes: Array[Dictionary] = []
var _time: float = 0.0
var _target_alpha: float = 1.0
var _current_alpha: float = 1.0
var _is_headless: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_is_headless = (DisplayServer.get_name() == "headless")
	_seed_motes()


func set_dimmed(dimmed: bool) -> void:
	_target_alpha = 0.28 if dimmed else 1.0


func _seed_motes() -> void:
	_motes.clear()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 904217
	for i: int in range(MOTE_COUNT):
		var is_ember: bool = (i % 5 == 0)
		_motes.append({
			"x": rng.randf_range(0.28, 1.04),
			"y": rng.randf_range(0.14, 0.94),
			"vx": rng.randf_range(0.016, 0.042) if is_ember else rng.randf_range(0.008, 0.024),
			"vy": rng.randf_range(-0.014, -0.004) if is_ember else rng.randf_range(-0.006, 0.003),
			"radius": rng.randf_range(1.4, 2.7) if is_ember else rng.randf_range(1.1, 2.4),
			"phase": rng.randf_range(0.0, TAU),
			"alpha": rng.randf_range(0.32, 0.68) if is_ember else rng.randf_range(0.14, 0.36),
			"ember": is_ember,
		})


func _process(delta: float) -> void:
	if _is_headless:
		return
	_time += delta
	_current_alpha = lerpf(_current_alpha, _target_alpha, clampf(delta * 5.0, 0.0, 1.0))
	var gust: float = 0.85 + 0.25 * sin(_time * 0.78) + 0.12 * sin(_time * 1.87 + 1.1)
	for m: Dictionary in _motes:
		var x: float = float(m["x"]) + float(m["vx"]) * gust * delta
		var ph: float = float(m["phase"])
		var y: float = float(m["y"]) + (float(m["vy"]) + sin(_time * 1.4 + ph) * 0.0045) * delta
		if x > 1.04:
			x = 0.26
			y = fposmod(y + 0.37, 0.82) + 0.12
		if y < 0.06:
			y = 0.92
		elif y > 0.96:
			y = 0.14
		m["x"] = x
		m["y"] = y
	queue_redraw()


func _draw() -> void:
	if _is_headless or _current_alpha <= 0.01:
		return
	var sz: Vector2 = size
	if sz.x <= 1.0 or sz.y <= 1.0:
		return
	for m: Dictionary in _motes:
		var nx: float = float(m["x"])
		var ny: float = float(m["y"])
		# Softly fade out over the left navigation curtain so text stays crisp
		var left_fade: float = clampf((nx - 0.28) / 0.18, 0.0, 1.0)
		if left_fade <= 0.01:
			continue
		var ph: float = float(m["phase"])
		var twinkle: float = 0.65 + 0.35 * sin(_time * 2.6 + ph)
		var a: float = float(m["alpha"]) * left_fade * twinkle * _current_alpha
		var pos: Vector2 = Vector2(nx * sz.x, ny * sz.y)
		var r: float = float(m["radius"])
		var is_ember: bool = bool(m["ember"])
		if is_ember:
			draw_circle(pos, r * 2.2, Color(0.96, 0.56, 0.20, a * 0.24))
			draw_circle(pos, r, Color(1.0, 0.82, 0.44, a))
		else:
			draw_circle(pos, r * 1.8, Color(0.94, 0.86, 0.66, a * 0.25))
			draw_circle(pos, r * 0.85, Color(0.98, 0.92, 0.76, a * 0.85))
