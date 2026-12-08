shader_type canvas_item;
// Living 2D painted plate shader for the Campaign Prologue ("The Empty Crown").
// Combines organic candle/fire flicker, rising heat shimmer, gentle upper-frame wind wave,
// split-tone grading, painterly vignette, parchment paper grain, and shader-driven transitions
// (0 = alpha fade, 1 = organic ink-brush diagonal FBM wipe, 2 = warm fiery burn-flash dissolve).

uniform float candle_flicker : hint_range(0.0, 1.0) = 0.0;
uniform float heat_shimmer : hint_range(0.0, 1.0) = 0.0;
uniform float wind_wave : hint_range(0.0, 1.0) = 0.0;

uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float tint_amount : hint_range(0.0, 1.0) = 0.0;
uniform float saturation : hint_range(0.0, 2.0) = 1.0;
uniform float contrast : hint_range(0.5, 2.0) = 1.08;
uniform float vignette : hint_range(0.0, 1.5) = 0.55;

uniform sampler2D paper_tex : repeat_enable, filter_linear;
uniform float paper_amount : hint_range(0.0, 1.0) = 0.09;
uniform float grain_amount : hint_range(0.0, 0.25) = 0.028;
uniform float time_sec = 0.0;
uniform vec2 aspect = vec2(1.7778, 1.0);

uniform float wipe_progress : hint_range(0.0, 1.0) = 1.0;
uniform int wipe_mode = 0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 grad2(vec2 p) {
	p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
	return -1.0 + 2.0 * fract(sin(p) * 43758.5453123);
}

float gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = dot(grad2(i + vec2(0.0, 0.0)), f - vec2(0.0, 0.0));
	float b = dot(grad2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
	float c = dot(grad2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
	float d = dot(grad2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 0.5 + 0.5;
}

float fbm(vec2 p) {
	const mat2 rot = mat2(vec2(0.80, -0.60), vec2(0.60, 0.80));
	float v = 0.0;
	float amp = 0.52;
	for (int i = 0; i < 4; i++) {
		v += amp * gnoise(p);
		p = rot * p * 2.07 + vec2(13.7, 29.3);
		amp *= 0.48;
	}
	return v;
}

void fragment() {
	vec2 uv = UV;
	float t = time_sec;

	// 1. Gentle banner / sky / mist horizontal wind ripple weighted toward upper half of frame
	if (wind_wave > 0.001) {
		float upper_mask = smoothstep(0.68, 0.10, uv.y);
		float gust = 0.82 + 0.18 * sin(t * 0.72 + uv.x * 1.6);
		float w1 = sin(uv.y * 13.0 + uv.x * 4.2 - t * 1.85);
		float w2 = sin(uv.y * 27.0 - uv.x * 7.5 - t * 3.15);
		vec2 w_off = vec2(w1 * 0.0032 + w2 * 0.0011, (w1 * 0.0010 - w2 * 0.0005)) * wind_wave * upper_mask * gust;
		uv += w_off;
	}

	// 2. Subtle vertical rising heat shimmer distortion (steppe dusk & desert brazier)
	if (heat_shimmer > 0.001) {
		float heat_mask = smoothstep(0.04, 0.82, uv.y) * (1.0 - smoothstep(0.92, 1.0, uv.y) * 0.4);
		float h1 = sin(uv.y * 34.0 + t * 5.2 + uv.x * 9.5);
		float h2 = cos(uv.y * 58.0 + t * 8.4 - uv.x * 14.0);
		vec2 h_off = vec2(h1 * 0.0024 + h2 * 0.0010, (h1 * 0.0008 + h2 * 0.0005)) * heat_shimmer * heat_mask;
		uv += h_off;
	}

	uv = clamp(uv, vec2(0.001), vec2(0.999));
	vec4 tex = texture(TEXTURE, uv);
	vec3 col = tex.rgb;

	// 3. Organic multi-sine candle / fire / sword-glint warm flicker weighted toward warm & bright pixels
	if (candle_flicker > 0.001) {
		float flick = 0.50
			+ 0.23 * sin(t * 6.9)
			+ 0.15 * sin(t * 13.7 + 1.45)
			+ 0.09 * cos(t * 22.3 + 2.8)
			+ 0.05 * sin(t * 33.1 + 0.6);
		float spatial = 0.88 + 0.12 * sin((uv.x * 3.4 - uv.y * 2.1) + t * 4.3);
		float luma_raw = dot(col, vec3(0.299, 0.587, 0.114));
		float warmth = clamp((col.r - col.b) * 1.45 + max(col.r - col.g * 0.65, 0.0) * 0.55, 0.0, 1.0);
		float hot_mask = smoothstep(0.26, 0.86, luma_raw) * (0.32 + 0.68 * warmth);
		float warm_mid = smoothstep(0.08, 0.52, luma_raw) * warmth;
		float pulse = clamp(flick * spatial, 0.15, 1.15);
		col += vec3(1.0, 0.64, 0.24) * (hot_mask * 0.36 + warm_mid * 0.14) * pulse * candle_flicker;
		col *= 1.0 + (pulse - 0.50) * (0.16 + hot_mask * 0.26) * candle_flicker;
	}

	// 4. Saturation & contrast grading
	float luma = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(luma), col, saturation);
	col = max((col - vec3(0.5)) * contrast + vec3(0.5), vec3(0.0));

	// 5. Split-tone atmospheric tint (preserves inky shadows, tints midtones/highlights)
	if (tint_amount > 0.001) {
		float lum2 = dot(col, vec3(0.299, 0.587, 0.114));
		vec3 tinted = col * mix(vec3(1.0), tint.rgb * 1.06, smoothstep(0.05, 0.78, lum2));
		col = mix(col, tinted, tint_amount);
	}

	// 6. Painterly elliptical vignette (slightly heavier near bottom for subtitle legibility)
	vec2 q = (UV - vec2(0.5, 0.47)) * vec2(1.90, 2.06);
	float vig = smoothstep(0.54, 1.48, length(q));
	col *= 1.0 - vig * vignette * 0.85;

	// 7. Parchment paper fibre & subtle animated film grain
	if (paper_amount > 0.001) {
		vec3 paper = texture(paper_tex, UV * aspect * 1.55).rgb;
		col *= mix(vec3(1.0), paper * 1.10, paper_amount);
	}
	if (grain_amount > 0.001) {
		float lum_g = clamp(dot(col, vec3(0.299, 0.587, 0.114)), 0.0, 1.0);
		float n = hash21(floor(FRAGCOORD.xy * 0.75) + vec2(fract(t * 0.37) * 61.0, fract(t * 0.23) * 17.0)) - 0.5;
		col += n * grain_amount * (1.0 - lum_g * 0.55);
	}

	// 8. Transition dissolve modes (wipe_progress: 0.0 = hidden, 1.0 = fully revealed)
	float out_alpha = 1.0;
	if (wipe_progress < 0.999) {
		float p = clamp(wipe_progress, 0.0, 1.0);
		if (wipe_mode == 1) {
			// Organic ink-brush diagonal FBM wipe
			float diag = UV.x * 0.78 + UV.y * 0.22;
			float brush = fbm(UV * vec2(5.4, 4.0) + vec2(1.7, 3.1));
			float field = diag * 0.68 + brush * 0.32;
			float edge = mix(-0.18, 1.18, p);
			out_alpha = 1.0 - smoothstep(edge - 0.14, edge + 0.06, field);
			float ink_seam = smoothstep(edge - 0.18, edge - 0.04, field) * (1.0 - smoothstep(edge - 0.04, edge + 0.06, field));
			float seam_fade = 1.0 - smoothstep(0.86, 1.0, p);
			col = mix(col, col * vec3(0.16, 0.13, 0.11), ink_seam * 0.58 * seam_fade);
		} else if (wipe_mode == 2) {
			// Warm fiery burn-flash dissolve
			float burn_n = fbm(UV * vec2(5.8, 4.8) + vec2(4.2, 1.9));
			float radial = clamp(length((UV - vec2(0.5, 0.5)) * vec2(1.12, 0.92)), 0.0, 1.0);
			float bfield = burn_n * 0.58 + radial * 0.42;
			float bedge = mix(-0.20, 1.20, p);
			out_alpha = 1.0 - smoothstep(bedge - 0.15, bedge + 0.05, bfield);
			float ember_seam = smoothstep(bedge - 0.22, bedge - 0.04, bfield) * (1.0 - smoothstep(bedge - 0.04, bedge + 0.07, bfield));
			float flash = sin(p * 3.14159265);
			col += vec3(1.0, 0.50, 0.10) * ember_seam * 1.25;
			col += vec3(1.0, 0.80, 0.44) * flash * 0.26;
		} else {
			// Smooth alpha crossfade
			out_alpha = p;
		}
	}

	COLOR = vec4(clamp(col, vec3(0.0), vec3(1.5)), out_alpha * tex.a * COLOR.a);
}
