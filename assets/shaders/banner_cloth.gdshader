shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
// Wind-blown cloth for cinematic banners. The mesh is a subdivided plane with UV.y = 0 at the
// fastened edge (top crossbar for hanging banners). Displacement grows away from that edge.

uniform sampler2D banner_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float wave_amp = 0.22;
uniform float wave_freq = 2.6;
uniform float wave_speed = 2.2;
uniform float flutter = 0.06;
uniform float phase = 0.0;
uniform float swing = 0.10; // sideways sway of the free end
uniform float alpha_cut = 0.45;
uniform float wind_strength = 1.0;

varying float v_shade;

void vertex() {
	float t = TIME * wave_speed + phase;
	float free_end = pow(UV.y, 1.3);
	float w = sin(UV.y * wave_freq * 6.2831 - t) * wave_amp
		+ sin(UV.x * 9.0 + UV.y * 7.0 - t * 2.3) * flutter;
	VERTEX.z += w * free_end * wind_strength;
	VERTEX.x += sin(t * 0.6) * swing * free_end * wind_strength;
	// Folds catch the light: darken the troughs.
	v_shade = 0.78 + 0.22 * cos(UV.y * wave_freq * 6.2831 - t);
}

void fragment() {
	vec4 c = texture(banner_tex, UV);
	if (c.a < alpha_cut) {
		discard;
	}
	ALBEDO = c.rgb * mix(1.0, v_shade, 0.6);
	ROUGHNESS = 0.92;
	SPECULAR = 0.15;
	BACKLIGHT = c.rgb * 0.35;
}
