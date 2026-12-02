shader_type spatial;
render_mode diffuse_lambert_wrap, specular_schlick_ggx;
// Campaign overworld terrain: painterly tabletop-diorama ground.
// Inputs are two baked world-space maps (see CampaignMapMesh._bake_map_textures):
//   biome_tex (sRGB, 2 u/px): rgb = biome base colour, a = rock tint selector (0 grey, .5 red sandstone, 1 desert ochre)
//   field_tex (float, 1 u/px): r = height, g = coast mask, b = river distance / 32, a = forest density
// Detail (mottling, grass strokes, rock strata, snow, beaches, riverbanks, contour lines) is procedural.

uniform sampler2D biome_tex : source_color, filter_linear, repeat_disable;
uniform sampler2D field_tex : filter_linear, repeat_disable;
uniform vec2 map_half = vec2(240.0, 175.0);
uniform float sea_y = 0.16;
uniform float contour_step = 1.25;
uniform float contour_strength = 0.085;

varying vec3 v_wpos;
varying vec3 v_wnrm;

vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = (v_wpos.xz + map_half) / (2.0 * map_half);
	vec4 fld = texture(field_tex, uv);
	vec4 bio = texture(biome_tex, uv);
	float h = v_wpos.y;
	float coast = fld.g;
	float rdist = fld.b * 32.0;
	float forest = fld.a;
	vec3 wn = normalize(v_wnrm);
	float slope = 1.0 - wn.y;

	vec2 p = v_wpos.xz;
	float n_lo = fbm(p * 0.045);
	float n_mid = vnoise(p * 0.32);
	float n_hi = vnoise(p * 1.7);
	// Directional "brush strokes" (painted grass)
	float strokes = vnoise(vec2(p.x * 0.55 + p.y * 0.18, p.y * 2.4 - p.x * 0.3));

	vec3 col = bio.rgb;
	// Large painterly patches: sun-dried vs lush
	float dry = smoothstep(0.52, 0.72, fbm(p * 0.018 + vec2(7.0, 3.0)));
	col = mix(col, col * vec3(1.16, 1.02, 0.74), dry * 0.65);
	col *= 0.76 + 0.38 * n_lo;
	col *= 0.90 + 0.14 * strokes + 0.07 * n_hi;
	// Mid-scale clumps (clover, darker tussocks) and fine grass texture for close zoom
	col *= 0.88 + 0.2 * n_mid;
	float tuft = vnoise(vec2(p.x * 3.1 + p.y * 1.3, p.y * 6.5));
	col *= 0.95 + 0.08 * tuft;
	// Scattered scrub / heather speckles
	vec2 rp = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * p;
	float scrub = smoothstep(0.6, 0.78, fbm(rp * 0.42 + vec2(3.1, 8.7)));
	float greenness = clamp((bio.g - max(bio.r, bio.b) * 0.92) * 6.0, 0.0, 1.0);
	col = mix(col, col * vec3(0.66, 0.70, 0.56), scrub * 0.5 * greenness);


	// Rock on steep slopes and high ground, with sediment strata
	vec3 rock_grey = lin(vec3(0.53, 0.51, 0.47));
	vec3 rock_red = lin(vec3(0.58, 0.36, 0.27));
	vec3 rock_ochre = lin(vec3(0.68, 0.53, 0.36));
	vec3 rock = bio.a < 0.25 ? rock_grey : (bio.a < 0.75 ? rock_red : rock_ochre);
	float strata = 0.82 + 0.18 * sin(h * 5.5 + n_mid * 4.0);
	rock *= strata * (0.82 + 0.3 * n_hi);
	float snowy_b = smoothstep(0.62, 0.8, dot(bio.rgb, vec3(0.299, 0.587, 0.114)));
	float rock_t = smoothstep(0.10, 0.17, slope + (n_mid - 0.5) * 0.05) + smoothstep(5.2, 8.5, h + n_lo * 1.5) * 0.55;
	rock_t *= 1.0 - snowy_b * (1.0 - smoothstep(0.2, 0.32, slope)) * 0.85;
	// Forest floor: darker, cooler, mossy (only where trees can actually grow: not on rock or snowfields)
	float snowy = smoothstep(0.62, 0.8, dot(bio.rgb, vec3(0.299, 0.587, 0.114)));
	float fst = smoothstep(0.08, 0.55, forest) * (1.0 - clamp(rock_t, 0.0, 1.0)) * (1.0 - snowy) * step(0.95, h);
	col = mix(col, col * vec3(0.64, 0.72, 0.58), fst * 0.5);
	col = mix(col, rock, clamp(rock_t, 0.0, 0.92));

	// Snow caps on high, flat-ish ground
	float snow_t = smoothstep(7.6, 9.4, h + (n_lo - 0.5) * 2.2) * smoothstep(0.55, 0.85, wn.y);
	col = mix(col, lin(vec3(0.93, 0.95, 0.98)) * (0.94 + 0.06 * n_hi), snow_t);

	// Riverbanks: lush darker green / mud right at the water
	float bank = 1.0 - smoothstep(1.4, 5.5, rdist + (n_mid - 0.5) * 1.2);
	col = mix(col, col * vec3(0.72, 0.84, 0.66), bank * 0.55 * (1.0 - snow_t));
	float mud = 1.0 - smoothstep(0.6, 2.4, rdist);
	col = mix(col, lin(vec3(0.42, 0.37, 0.28)), mud * 0.5);

	// Beaches and wet sand above the waterline
	float shore = 1.0 - smoothstep(0.35, 1.25, h + (n_mid - 0.5) * 0.35);
	vec3 sand = lin(vec3(0.80, 0.72, 0.53)) * (0.92 + 0.12 * n_hi);
	float beach_t = shore * smoothstep(0.0, 0.08, coast) * (1.0 - step(2.0, rdist) * 0.0);
	col = mix(col, sand, beach_t * 0.9);
	float wet = 1.0 - smoothstep(sea_y - 0.05, sea_y + 0.45, h);
	col *= mix(1.0, 0.72, wet);

	// Sea floor (seen through the transparent water)
	float depth = sea_y - h;
	if (depth > 0.0) {
		vec3 floor_col = mix(sand * vec3(0.78, 0.86, 0.80), lin(vec3(0.10, 0.20, 0.24)), smoothstep(0.0, 3.2, depth));
		col = mix(col, floor_col, smoothstep(0.0, 0.3, depth));
	}

	// Faint cartographic contour lines (land only)
	float hc = h / contour_step;
	float fw = max(fwidth(hc), 0.0001);
	float line = 1.0 - smoothstep(0.0, fw * 1.3, abs(fract(hc + 0.5) - 0.5));
	col *= 1.0 - line * contour_strength * smoothstep(0.4, 1.0, h) * (1.0 - snow_t * 0.6);

	// Gritty, desaturated illustration grade
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(lum), col, 0.82);
	ALBEDO = col;
	ROUGHNESS = mix(0.93, 0.55, wet * 0.8);
	SPECULAR = 0.25;
}
