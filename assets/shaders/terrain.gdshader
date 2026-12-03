shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Hand-painted medieval terrain shader for Calardia.
// Samples dual-scale rotated grass/mud/rock painterly textures + baked seamless noise,
// supports 5 biomes (temperate, highland, snow, steppe, desert), dramatic slope cliff exposure,
// elevation-graded lighting, subtle 2.5m hand-inked contours, and wet riverbanks.

uniform sampler2D grass_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D mud_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D rock_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;

uniform int biome_id = 0; // 0=temperate, 1=highland, 2=snow, 3=steppe, 4=desert
uniform float arena_half_size = 75.0;
uniform float has_river = 0.0;
uniform float water_level = -1.6;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 sample_dual(sampler2D tex, vec2 uv_a, vec2 uv_b, float blend_w) {
	vec3 a = texture(tex, uv_a).rgb;
	vec3 b = texture(tex, uv_b).rgb;
	return mix(a, b, blend_w);
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float h = v_world_pos.y;
	float slope = 1.0 - clamp(v_world_normal.y, 0.0, 1.0);

	// Baked seamless noise lookups (macro variation + fine painterly breakup)
	vec3 n_macro = texture(noise_tex, wp * 0.015).rgb;
	vec3 n_detail = texture(noise_tex, vec2(wp.x * 0.072 + wp.y * 0.028, wp.y * 0.058 - wp.x * 0.024)).rgb;
	float macro_n = n_macro.r;
	float mid_n = n_macro.g;
	float detail_n = n_detail.r;

	// Dual-scale 37-degree rotated UV sampling eliminates visible tiling across 150x150m
	mat2 rot37 = mat2(vec2(0.7986355, 0.6018150), vec2(-0.6018150, 0.7986355));
	vec2 uv_a = wp * 0.085;
	vec2 uv_b = (rot37 * wp) * 0.036;
	float tile_blend = smoothstep(0.22, 0.78, macro_n);

	vec3 grass_raw = sample_dual(grass_tex, uv_a, uv_b, tile_blend);
	vec3 mud_raw = sample_dual(mud_tex, uv_a * 0.95, uv_b * 1.05, tile_blend);

	// Biome color grading & surface tuning
	vec3 grass_col = grass_raw;
	vec3 mud_col = mud_raw;
	vec3 rock_tint = vec3(0.92, 0.95, 0.90);
	float rock_slope_lo = 0.065;
	float rock_slope_hi = 0.19;
	float rock_strength = 0.92;
	float contour_strength = 0.105;

	if (biome_id == 0) {
		// Temperate: warm muted olive grass, earthy valley mud, craggy mossy slate cliffs
		grass_col = mix(grass_raw * vec3(0.95, 0.98, 0.86), grass_raw * vec3(1.10, 1.02, 0.80), smoothstep(0.32, 0.74, macro_n));
		// Sun-dried highland grass tint on high crests
		float dry_ridge = smoothstep(4.5, 11.5, h + (macro_n - 0.5) * 2.2);
		grass_col = mix(grass_col, grass_col * vec3(1.14, 1.04, 0.82), dry_ridge * 0.52);
		mud_col = mud_raw * vec3(0.92, 0.86, 0.76);
		rock_tint = vec3(0.92, 0.95, 0.90);
	} else if (biome_id == 1) {
		// Highland: deeper cool emerald-moss tint, dark wet mud, strong exposed rocky slopes
		grass_col = mix(grass_raw * vec3(0.72, 0.94, 0.78), grass_raw * vec3(0.84, 0.98, 0.76), smoothstep(0.28, 0.72, macro_n));
		mud_col = mud_raw * vec3(0.70, 0.68, 0.63);
		rock_tint = vec3(0.84, 0.88, 0.90);
		rock_slope_lo = 0.052;
		rock_slope_hi = 0.165;
		rock_strength = 0.96;
		contour_strength = 0.12;
	} else if (biome_id == 2) {
		// Snow: crisp snow-blanketed hills blended over painterly grass brushwork + dark ink slate cliffs + frosty mud valleys
		float brush_lum = dot(grass_raw, vec3(0.33, 0.45, 0.22));
		vec3 snow_base = vec3(0.84, 0.88, 0.91) * (0.86 + brush_lum * 0.28 + (detail_n - 0.5) * 0.09);
		float snow_cover = smoothstep(0.18, 0.62, 0.56 + (macro_n - 0.5) * 0.35 + clamp(h * 0.04, -0.15, 0.30));
		grass_col = mix(grass_raw * vec3(0.68, 0.74, 0.72), snow_base, clamp(snow_cover, 0.45, 0.95));
		mud_col = mix(mud_raw * vec3(0.68, 0.72, 0.77), vec3(0.70, 0.75, 0.80), 0.28);
		rock_tint = vec3(0.64, 0.69, 0.76);
		rock_slope_lo = 0.062;
		rock_slope_hi = 0.185;
		rock_strength = 0.95;
		contour_strength = 0.125;
	} else if (biome_id == 3) {
		// Steppe: sun-baked dry ochre-gold grass, warm terracotta dirt, dusty sandstone cliffs
		float g_lum = dot(grass_raw, vec3(0.35, 0.48, 0.17));
		vec3 ochre = vec3(0.66, 0.54, 0.31) * (0.72 + g_lum * 0.68);
		grass_col = mix(grass_raw * vec3(1.18, 1.00, 0.62), ochre, 0.52 + (macro_n - 0.5) * 0.25);
		mud_col = mud_raw * vec3(1.16, 0.82, 0.58);
		rock_tint = vec3(1.14, 0.98, 0.76);
		rock_slope_lo = 0.065;
		rock_slope_hi = 0.19;
		rock_strength = 0.90;
	} else {
		// Desert (biome_id == 4): wind-sculpted golden sand dunes, warm terracotta-ochre wadis, sandstone mesas
		float sand_lum = dot(grass_raw, vec3(0.34, 0.46, 0.20));
		float ripple = sin(wp.x * 1.15 + wp.y * 0.42 + macro_n * 6.0) * 0.032;
		vec3 dune_gold = vec3(0.84, 0.70, 0.44) * (0.86 + sand_lum * 0.32 + ripple);
		vec3 dune_bright = vec3(0.92, 0.81, 0.56) * (0.88 + detail_n * 0.18 + ripple);
		float crest_sand = smoothstep(1.5, 10.0, h + (macro_n - 0.5) * 2.6);
		grass_col = mix(dune_gold, dune_bright, crest_sand * 0.65);
		mud_col = mix(mud_raw * vec3(1.18, 0.90, 0.58), vec3(0.76, 0.58, 0.36), 0.45);
		rock_tint = vec3(1.22, 0.94, 0.66);
		rock_slope_lo = 0.078;
		rock_slope_hi = 0.22;
		rock_strength = 0.92;
		contour_strength = 0.095;
	}

	// Base valley mud & worn dirt patches
	float valley_mask = smoothstep(0.85, -1.55, h + (mid_n - 0.5) * 1.1);
	float dirt_patch = smoothstep(0.60, 0.82, mid_n) * 0.42;
	float mud_blend = clamp(valley_mask * 0.84 + dirt_patch, 0.0, 0.88);
	vec3 col = mix(grass_col, mud_col, mud_blend);

	// Wet muddy banks along optional fordable river
	float wet_mask = 0.0;
	if (has_river > 0.5) {
		float dist_wl = abs(h - water_level);
		float bank_zone = 1.0 - smoothstep(0.15, 1.45, dist_wl);
		float submerged = smoothstep(water_level + 0.25, water_level - 0.55, h);
		wet_mask = clamp(max(bank_zone * 0.85, submerged), 0.0, 1.0);
		vec3 wet_mud = mud_col * (0.58 - submerged * 0.14);
		col = mix(col, wet_mud, wet_mask * 0.90);
	}

	// Steep escarpment rock exposure (skip dual rock_tex reads on flat ground)
	float rock_mask = smoothstep(rock_slope_lo, rock_slope_hi, slope + (mid_n - 0.5) * 0.032);
	if (rock_mask > 0.001) {
		vec3 rock_col = sample_dual(rock_tex, uv_a * 1.08, uv_b * 0.92, tile_blend) * rock_tint;
		col = mix(col, rock_col, rock_mask * rock_strength);
	}

	// Height-graded atmospheric lighting tint: darken low valleys gently, brighten high sunlit ridge crests
	float low_valley_shade = smoothstep(1.5, -2.6, h);
	float high_crest_lit = smoothstep(6.5, 14.8, h);
	col *= mix(1.0, 0.85, low_valley_shade);
	vec3 crest_tint = (biome_id == 2) ? vec3(1.08, 1.10, 1.13) : vec3(1.13, 1.10, 1.04);
	col *= mix(vec3(1.0), crest_tint, high_crest_lit);

	// Crisp screen-space antialiased hand-inked contour lines every 2.5m of elevation (h * 0.4)
	float hc = h * 0.4;
	float fw = max(fwidth(hc), 0.0001);
	float contour_phase = abs(fract(hc + 0.5) - 0.5);
	float contour_line = 1.0 - smoothstep(0.0, max(0.034, fw * 1.35), contour_phase);
	float contour_vis = smoothstep(-0.8, 1.2, h) * (1.0 - wet_mask * 0.8);
	col *= (1.0 - contour_line * contour_strength * contour_vis);

	// Subtle painterly light/dark dabbing variation
	float brush_grain = (detail_n - 0.5) * 0.10;
	col *= (1.0 + brush_grain);

	// Soft atmospheric vignette near the outer edge of the 150x150m battlefield
	float edge_dist = max(abs(wp.x), abs(wp.y));
	float border_fade = smoothstep(arena_half_size - 9.0, arena_half_size - 1.5, edge_dist);
	col = mix(col, col * 0.64, border_fade);

	ALBEDO = col;
	float base_rough = mix(0.93, 0.78, rock_mask);
	ROUGHNESS = mix(base_rough, 0.36, wet_mask);
	METALLIC = 0.0;
	SPECULAR = mix(0.12, 0.32, wet_mask);
}
