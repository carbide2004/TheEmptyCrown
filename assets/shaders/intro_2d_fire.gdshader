shader_type canvas_item;

uniform float time_sec : hint_range(0.0, 1000.0) = 0.0;
uniform float intensity : hint_range(0.0, 1.5) = 0.0;

void fragment() {
	if (intensity <= 0.005) {
		COLOR = vec4(0.0);
	} else {
		vec2 uv = UV;
		// Height from bottom (0 at brazier coals, 1 at smoke tip)
		float h = clamp(1.0 - uv.y, 0.0, 1.0);

		// Organic upward flame-lick UV distortion (stronger as flames & smoke rise)
		float wave_x = sin(h * 11.5 - time_sec * 7.8) * 0.022
			+ sin(h * 19.0 - time_sec * 12.4 + uv.x * 5.0) * 0.011;
		float wave_y = sin(uv.x * 13.0 + time_sec * 8.5) * 0.014 * h;

		// Subtle breathing vertical stretch as fire surges
		float surge = 1.0 + 0.055 * sin(time_sec * 6.8) + 0.03 * cos(time_sec * 13.7);
		vec2 warped = uv;
		warped.x = clamp(uv.x + wave_x * smoothstep(0.0, 0.25, h), 0.0, 1.0);
		warped.y = clamp(1.0 - (1.0 - uv.y) / surge + wave_y, 0.0, 1.0);

		vec4 tex = texture(TEXTURE, warped);

		// Growth reveal from bottom coals upward when intensity ramps 0 -> 1
		float grow_edge = clamp(intensity * 1.15, 0.0, 1.25);
		float grow_mask = 1.0 - smoothstep(grow_edge - 0.22, grow_edge, h);

		// Warm lively luminance flicker on bright flame pixels (leaves dark smoke natural)
		float lum = dot(tex.rgb, vec3(0.299, 0.587, 0.114));
		float warmth = clamp((tex.r - tex.b) * 1.6, 0.0, 1.0);
		float flick = 0.92 + 0.12 * sin(time_sec * 11.2 + h * 4.0) + 0.07 * cos(time_sec * 18.6);
		vec3 col = tex.rgb * mix(1.0, flick, warmth * smoothstep(0.25, 0.75, lum));

		float alpha = tex.a * grow_mask * clamp(intensity * 1.08, 0.0, 1.0);
		COLOR = vec4(col, alpha);
	}
}
