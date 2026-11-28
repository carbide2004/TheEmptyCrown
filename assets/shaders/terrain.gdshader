shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Fast GPU-baked hand-painted medieval terrain shader for Calardia.
// Samples a pre-baked tileable noise texture (2 texture fetches instead of 40 per-pixel procedural hashes).

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 grass_color_a : source_color = vec3(0.33, 0.39, 0.23);
uniform vec3 grass_color_b : source_color = vec3(0.42, 0.44, 0.25);
uniform vec3 mud_color : source_color = vec3(0.36, 0.30, 0.22);
uniform vec3 rock_color : source_color = vec3(0.38, 0.39, 0.37);
uniform vec3 ridge_dry_color : source_color = vec3(0.49, 0.44, 0.29);
uniform float arena_half_size = 75.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float h = v_world_pos.y;
	float slope = 1.0 - clamp(v_world_normal.y, 0.0, 1.0);

	// 2 fast mipmapped texture lookups replace expensive multi-octave per-pixel FBM loops
	vec2 uv_macro = wp * 0.014;
	vec2 uv_detail = vec2(wp.x * 0.085 + wp.y * 0.030, wp.y * 0.055 - wp.x * 0.025);
	vec3 n_macro = texture(noise_tex, uv_macro).rgb;
	vec3 n_detail = texture(noise_tex, uv_detail).rgb;

	float macro_n = n_macro.r;
	float mid_n = n_macro.g;
	float painterly_grain = (n_detail.r * 0.6 + n_detail.g * 0.4) - 0.5;

	// Base meadow blend (weathered olive & dry gold-green)
	vec3 col = mix(grass_color_a, grass_color_b, smoothstep(0.28, 0.72, macro_n));

	// Higher ridges get sun-dried ochre meadow tint
	float ridge_mask = smoothstep(2.0, 5.2, h + (macro_n - 0.5) * 1.4);
	col = mix(col, ridge_dry_color, ridge_mask * 0.55);

	// Shallow valley floor & worn paths get muddy earth blend
	float valley_mask = smoothstep(0.35, -1.25, h + (mid_n - 0.5) * 0.9);
	float dirt_patch = smoothstep(0.58, 0.78, mid_n) * 0.45;
	col = mix(col, mud_color, clamp(valley_mask * 0.85 + dirt_patch, 0.0, 0.88));

	// Steeper slopes reveal medieval highland slate rock
	float rock_mask = smoothstep(0.055, 0.18, slope + (mid_n - 0.5) * 0.04);
	col = mix(col, rock_color, rock_mask * 0.85);

	// Subtle ink-like contour lines every 2.0m of elevation for high-ground readability
	float contour_phase = abs(fract(h * 0.5 + 0.5) - 0.5);
	float contour_line = 1.0 - smoothstep(0.0, 0.045, contour_phase);
	col *= (1.0 - contour_line * 0.055);

	// Apply hand-painted brushstroke light/dark dabbing
	col *= (1.0 + painterly_grain * 0.15);

	// Soft vignette darkening near the edge of the 150x150 battlefield
	float edge_dist = max(abs(wp.x), abs(wp.y));
	float border_fade = smoothstep(arena_half_size - 9.0, arena_half_size - 1.5, edge_dist);
	col = mix(col, col * 0.62, border_fade);

	ALBEDO = col;
	ROUGHNESS = mix(0.92, 0.78, rock_mask);
	METALLIC = 0.0;
	SPECULAR = 0.12;
}
