shader_type canvas_item;

// Two-layer zero-bleed living hand-painted title screen shader for The Empty Crown.
//   TEXTURE      = assets/ui/main_menu_bg_clean.jpg (100% rigid background: sky, castle, knight, horse)
//   cloth_layer  = assets/ui/main_menu_bg_cloth_layer.png (RGBA cutout: warlord banner + crimson cloak ONLY)
//   motion_mask  = assets/ui/main_menu_bg_motion_mask.png
//                  R = banner wind amplitude (0 at lance pole -> 1 at tail tips)
//                  G = cloak wind amplitude (0 at shoulder -> 1 at tattered hem)
//                  B = valley mist drift zone
//                  A = crepuscular sunbeam shimmer zone
// Because ONLY `cloth_layer` is UV-displaced while `TEXTURE` stays strictly unwarped,
// the sky, clouds, lance pole, armor, and horse legs NEVER distort or bend!

uniform sampler2D cloth_layer : source_color, filter_linear, repeat_disable;
uniform sampler2D motion_mask : filter_linear, repeat_disable;
uniform float anim_time = 0.0;
uniform vec2 parallax_offset = vec2(0.0, 0.0);
uniform float wind_strength : hint_range(0.0, 2.0) = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		v += amp * vnoise(p);
		p = p * 2.03 + vec2(17.1, 31.7);
		amp *= 0.5;
	}
	return v;
}

float torch_glow(vec2 uv, vec2 pos, float radius, float t, float seed) {
	vec2 d = (uv - pos) * vec2(1.78, 1.0);
	float dist = length(d);
	if (dist > radius * 2.5) {
		return 0.0;
	}
	float flick = 0.72
		+ 0.18 * sin(t * 9.2 + seed * 6.1)
		+ 0.12 * sin(t * 15.7 + seed * 11.3)
		+ 0.08 * cos(t * 23.1 + seed * 3.7);
	float core = exp(-pow(dist / radius, 2.0) * 3.2);
	return core * clamp(flick, 0.45, 1.25);
}

void fragment() {
	float t = anim_time;

	// 1. Subtle parallax + very gentle breathing zoom (applies uniformly to both layers -> zero seam)
	vec2 focus = vec2(0.62, 0.44);
	float zoom = 1.016 + 0.004 * sin(t * 0.40);
	vec2 base_uv = (UV - focus) / zoom + focus + parallax_offset;
	base_uv = clamp(base_uv, vec2(0.002), vec2(0.998));

	// 2. Sample 100% UNWARPED static background (sky, castle, lance, knight, horse stay rock-solid!)
	vec4 bg_col = texture(TEXTURE, base_uv);
	vec4 mask = texture(motion_mask, base_uv);

	// 3. Drifting highland valley mist (Blue channel) on background layer
	if (mask.b > 0.005) {
		float m1 = fbm(vec2(base_uv.x * 5.5 - t * 0.042, base_uv.y * 8.5 + sin(t * 0.25) * 0.08));
		float m2 = fbm(vec2(base_uv.x * 9.2 - t * 0.072 + 4.3, base_uv.y * 12.0 - t * 0.012));
		float mist_density = smoothstep(0.32, 0.78, m1 * 0.62 + m2 * 0.38);
		bg_col.rgb = mix(bg_col.rgb, vec3(0.68, 0.73, 0.76), mist_density * mask.b * 0.16);
	}

	// 4. Breathing crepuscular golden sunbeams (Alpha channel) on background layer
	if (mask.a > 0.005) {
		float ray_axis = base_uv.x * 0.84 + base_uv.y * 0.54;
		float r1 = sin(ray_axis * 42.0 - t * 0.55) * 0.5 + 0.5;
		float r2 = sin(ray_axis * 74.0 + t * 0.38 + 2.1) * 0.5 + 0.5;
		float ray_pulse = 0.65 + 0.35 * sin(t * 0.62);
		float rays = pow(r1 * 0.65 + r2 * 0.35, 2.0) * ray_pulse * mask.a;
		bg_col.rgb += vec3(1.0, 0.82, 0.48) * rays * 0.125;
	}

	// 5. Marching warband flickering torches along the valley road
	float tg = 0.0;
	tg += torch_glow(base_uv, vec2(0.487, 0.786), 0.018, t, 1.0) * 1.00;
	tg += torch_glow(base_uv, vec2(0.587, 0.762), 0.015, t, 2.3) * 0.88;
	tg += torch_glow(base_uv, vec2(0.535, 0.723), 0.012, t, 3.7) * 0.65;
	tg += torch_glow(base_uv, vec2(0.545, 0.735), 0.011, t, 4.9) * 0.55;
	tg += torch_glow(base_uv, vec2(0.565, 0.748), 0.011, t, 6.2) * 0.55;
	tg += torch_glow(base_uv, vec2(0.512, 0.710), 0.010, t, 7.5) * 0.48;
	bg_col.rgb += vec3(1.0, 0.58, 0.18) * tg * 0.36;

	// 6. Independent Cloth Overlay Layer (ONLY banner & crimson cloak UV-displaced!)
	float gust = (0.82 + 0.24 * sin(t * 0.78) + 0.12 * sin(t * 1.87 + 1.1)) * wind_strength;

	// Banner travelling wave (pinned strictly at lance pole where mask.r == 0)
	float b_amp = mask.r;
	float b_phase1 = base_uv.x * 26.0 - t * 4.2 + base_uv.y * 5.0;
	float b_phase2 = base_uv.x * 52.0 - t * 7.4 - base_uv.y * 12.0;
	vec2 banner_disp = vec2(
		(cos(b_phase1) * 0.0020 + cos(b_phase2) * 0.0008),
		(sin(b_phase1) * 0.0085 + sin(b_phase2) * 0.0032)
	) * b_amp * gust;
	float banner_fold = (cos(b_phase1) * 0.65 + cos(b_phase2) * 0.35) * b_amp * gust;

	// Warlord crimson cloak billow (pinned strictly at shoulder where mask.g == 0)
	float c_amp = mask.g;
	float c_phase1 = base_uv.y * 17.0 - base_uv.x * 10.0 - t * 2.75;
	float c_phase2 = base_uv.y * 34.0 - base_uv.x * 18.0 - t * 4.9;
	vec2 cloak_disp = vec2(
		(sin(c_phase1) * 0.0062 + sin(c_phase2) * 0.0022),
		(cos(c_phase1) * 0.0022 + sin(c_phase2) * 0.0010)
	) * c_amp * gust;
	float cloak_fold = (cos(c_phase1) * 0.7 + cos(c_phase2) * 0.3) * c_amp * gust;

	vec2 cloth_uv = clamp(base_uv - banner_disp - cloak_disp, vec2(0.001), vec2(0.999));
	vec4 cloth_col = texture(cloth_layer, cloth_uv);

	// Subtle soft shadow cast by the swaying lower cloak onto the misty valley & ground behind it
	if (c_amp > 0.05) {
		float sh_a = texture(cloth_layer, clamp(cloth_uv - vec2(0.004, 0.004), vec2(0.001), vec2(0.999))).a;
		bg_col.rgb *= (1.0 - sh_a * c_amp * 0.16);
	}

	// Dynamic cloth-fold lighting so ripples catch golden sunlight
	vec3 lit_cloth = cloth_col.rgb * (1.0 + banner_fold * 0.10 + cloak_fold * 0.08);
	vec3 final_rgb = mix(bg_col.rgb, lit_cloth, cloth_col.a);

	COLOR = vec4(final_rgb, 1.0);
}
