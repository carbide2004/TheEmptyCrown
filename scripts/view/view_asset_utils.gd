class_name ViewAssetUtils
extends RefCounted
## Cached texture loading & procedural soft contact shadow texture shared across 2.5D view layers.

static var _texture_cache: Dictionary = {} # res_path -> Texture2D
static var _soft_shadow_tex: ImageTexture = null


static func load_texture(res_path: String) -> Texture2D:
	if res_path.is_empty():
		return null
	if _texture_cache.has(res_path):
		return _texture_cache[res_path] as Texture2D

	var loaded: Texture2D = null
	if ResourceLoader.exists(res_path):
		loaded = ResourceLoader.load(res_path) as Texture2D
	if loaded == null:
		var abs_path: String = ProjectSettings.globalize_path(res_path)
		if FileAccess.file_exists(abs_path):
			var img: Image = Image.new()
			if img.load(abs_path) == OK:
				loaded = ImageTexture.create_from_image(img)
	if loaded != null:
		_texture_cache[res_path] = loaded
	return loaded


static func get_soft_shadow_texture() -> ImageTexture:
	if _soft_shadow_tex != null:
		return _soft_shadow_tex
	var size: int = 64
	var img: Image = Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half: float = float(size - 1) * 0.5
	for y in range(size):
		for x in range(size):
			var dx: float = (float(x) - half) / half
			var dy: float = (float(y) - half) / half
			var r: float = sqrt(dx * dx + dy * dy)
			var a: float = clampf(1.0 - r * r, 0.0, 1.0)
			img.set_pixel(x, y, Color(0.03, 0.03, 0.02, a * a * 0.56))
	_soft_shadow_tex = ImageTexture.create_from_image(img)
	return _soft_shadow_tex
