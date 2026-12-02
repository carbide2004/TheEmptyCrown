shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_lambert_wrap, specular_disabled;
// Overworld road ribbon. UV.x = metres along the road, UV.y = 0..1 across.
// Trunk roads get a cobbled crown; tracks are rutted dirt. Edges feather into the grass.

uniform vec4 dirt_color : source_color = vec4(0.50, 0.43, 0.33, 1.0);
uniform vec4 stone_color : source_color = vec4(0.56, 0.54, 0.49, 1.0);
uniform float cobbled = 0.0;
uniform float opacity = 0.9;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void fragment() {
	float across = abs(UV.y - 0.5) * 2.0;
	float n = vnoise(vec2(UV.x * 0.9, UV.y * 4.0));
	vec3 col = dirt_color.rgb * (0.86 + 0.24 * n);
	// Wheel ruts
	float rut = 1.0 - smoothstep(0.0, 0.09, abs(across - 0.42));
	col *= 1.0 - rut * 0.14 * (1.0 - cobbled);
	if (cobbled > 0.5) {
		// Irregular cobbles on the crown of the road
		vec2 cp = vec2(UV.x * 2.6, UV.y * 4.0);
		vec2 cell = floor(cp + vec2(floor(cp.y) * 0.5, 0.0));
		vec2 f = fract(cp + vec2(floor(cp.y) * 0.5, 0.0)) - 0.5;
		float stone = 1.0 - smoothstep(0.32, 0.48, max(abs(f.x), abs(f.y)));
		vec3 sc = stone_color.rgb * (0.86 + 0.2 * hash(cell));
		col = mix(col * 0.9, sc, stone * 0.7 * (1.0 - smoothstep(0.5, 0.85, across)));
	}
	ALBEDO = col;
	ROUGHNESS = 0.95;
	float edge = 1.0 - smoothstep(0.62 + n * 0.2, 1.0, across);
	ALPHA = edge * opacity;
}
