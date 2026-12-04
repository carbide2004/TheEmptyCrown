class_name ViewAssetUtils
extends RefCounted
## Cached texture loading & procedural soft contact shadow texture shared across 2.5D view layers.

static var _texture_cache: Dictionary = {} # res_path -> Texture2D
static var _soft_shadow_tex: ImageTexture = null
static var _paper_sprite_shader: Shader = null
static var _paper_billboard_y_shader: Shader = null

const _PAPER_SPRITE_SHADER_CODE: String = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.42;
instance uniform vec4 modulate_color = vec4(1.0, 1.0, 1.0, 1.0);

varying vec3 v_face_normal_view;

void vertex() {
	v_face_normal_view = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	vec4 col = tex * tint_color * modulate_color;
	ALPHA = col.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	ALBEDO = col.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	// Point normal to world-up in view space so sky ambient is uniform across 0..360 camera yaw.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void light() {
	// View-independent 2.5D upright-volume lighting:
	// Dominant upward-dome sun term keeps sprites crisp and legible even when camera orbits 180 deg
	// away from the directional light, while a subtle 14% face half-Lambert preserves 3D depth.
	float ndl_up = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float ndl_face = dot(normalize(v_face_normal_view), LIGHT) * 0.5 + 0.5;
	float wrap = mix(0.48 + ndl_up * 0.42, ndl_face, 0.14);
	DIFFUSE_LIGHT += wrap * ATTENUATION * LIGHT_COLOR / PI;
}
"""

const _PAPER_BILLBOARD_Y_SHADER_CODE: String = """
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_lambert, specular_disabled;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.42;
instance uniform vec4 modulate_color = vec4(1.0, 1.0, 1.0, 1.0);

varying vec3 v_face_normal_view;

void vertex() {
	vec3 cam_z = vec3(MAIN_CAM_INV_VIEW_MATRIX[2].x, 0.0, MAIN_CAM_INV_VIEW_MATRIX[2].z);
	float cam_z_len = length(cam_z);
	vec3 forward_z = cam_z_len > 0.0001 ? (cam_z / cam_z_len) : vec3(0.0, 0.0, 1.0);
	vec3 up_y = vec3(0.0, 1.0, 0.0);
	vec3 right_x = normalize(cross(up_y, forward_z));
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		vec4(right_x * sx, 0.0),
		vec4(up_y * sy, 0.0),
		vec4(forward_z * sz, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	v_face_normal_view = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV);
	vec4 col = tex * tint_color * modulate_color;
	ALPHA = col.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	ALBEDO = col.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
}

void light() {
	float ndl_up = clamp(dot(NORMAL, LIGHT), 0.0, 1.0);
	float ndl_face = dot(normalize(v_face_normal_view), LIGHT) * 0.5 + 0.5;
	float wrap = mix(0.48 + ndl_up * 0.42, ndl_face, 0.14);
	DIFFUSE_LIGHT += wrap * ATTENUATION * LIGHT_COLOR / PI;
}
"""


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


static func make_paper_sprite_material(
	tex: Texture2D,
	tint: Color = Color.WHITE,
	fixed_y_billboard: bool = false,
	alpha_scissor: float = 0.42
) -> ShaderMaterial:
	var shader: Shader = null
	if fixed_y_billboard:
		if _paper_billboard_y_shader == null:
			_paper_billboard_y_shader = Shader.new()
			_paper_billboard_y_shader.code = _PAPER_BILLBOARD_Y_SHADER_CODE
		shader = _paper_billboard_y_shader
	else:
		if _paper_sprite_shader == null:
			_paper_sprite_shader = Shader.new()
			_paper_sprite_shader.code = _PAPER_SPRITE_SHADER_CODE
		shader = _paper_sprite_shader
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("tint_color", tint)
	mat.set_shader_parameter("alpha_scissor", alpha_scissor)
	return mat
