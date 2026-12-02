shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, specular_schlick_ggx;
// Campaign overworld water. mode 0 = sea (depth from the baked terrain height map: shallow turquoise
// shelves, deep blue water, animated shoreline foam); mode 1 = river ribbon (UV.x = metres along the
// river, UV.y = 0..1 across; flowing ripples, soft banks); mode 2 = still lake (radial UV, edge foam).

uniform int mode = 0;
uniform sampler2D field_tex : filter_linear, repeat_disable;
uniform vec2 map_half = vec2(240.0, 175.0);
uniform float water_y = 0.16;
uniform vec4 shallow_color : source_color = vec4(0.36, 0.60, 0.60, 1.0);
uniform vec4 deep_color : source_color = vec4(0.10, 0.22, 0.32, 1.0);
uniform vec4 foam_color : source_color = vec4(0.90, 0.92, 0.88, 1.0);
uniform float flow_speed = 0.8;
uniform float sea_level = 0.16;

varying vec3 v_wpos;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float waves(vec2 p, float t) {
	// Long swells (smooth sines in rotated directions) + small noisy chop
	float sw = sin(dot(p, vec2(0.42, 0.25)) - t * 0.9) * 0.22 + sin(dot(p, vec2(-0.18, 0.37)) - t * 0.7) * 0.18;
	return sw + vnoise(p * 0.55 + vec2(t * 0.12, t * 0.07)) * 0.45
		+ vnoise(p * 1.4 - vec2(t * 0.18, -t * 0.1)) * 0.3
		+ vnoise(p * 3.6 + vec2(-t * 0.3, t * 0.25)) * 0.1;
}

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float t = TIME;
	vec2 p = v_wpos.xz;
	vec2 flow_p = p;
	float depth = 3.0;
	float edge = 0.0;
	if (mode == 0) {
		vec2 uv = (p + map_half) / (2.0 * map_half);
		float terrain_h = texture(field_tex, clamp(uv, 0.0, 1.0)).r;
		depth = water_y - terrain_h;
		edge = 1.0 - smoothstep(0.0, 0.55, depth);
	} else if (mode == 1) {
		flow_p = vec2(UV.x - t * flow_speed, UV.y * 3.0);
		float across = abs(UV.y - 0.5) * 2.0;
		depth = mix(1.6, 0.1, across * across);
		edge = smoothstep(0.72, 1.0, across);
	} else {
		float r = length(UV - vec2(0.5)) * 2.0;
		depth = mix(2.4, 0.1, r * r);
		edge = smoothstep(0.82, 1.0, r);
	}

	// Ripple normal from the gradient of a scrolling noise field
	float e = 0.15;
	float w0 = waves(flow_p, t);
	float wx = waves(flow_p + vec2(e, 0.0), t);
	float wz = waves(flow_p + vec2(0.0, e), t);
	vec3 n_world = normalize(vec3((w0 - wx) * 1.1, 1.0, (w0 - wz) * 1.1));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	float d01 = smoothstep(0.0, 3.0, depth);
	vec3 col = mix(shallow_color.rgb, deep_color.rgb, d01);
	// Shelf banding and caustic-ish sparkle in the shallows
	col *= 0.94 + 0.12 * vnoise(p * 0.08 + t * 0.02);
	float foam_band = 0.0;
	if (mode == 0) {
		float lap = sin(depth * 18.0 - t * 1.6 + vnoise(p * 0.7) * 4.0) * 0.5 + 0.5;
		foam_band = edge * smoothstep(0.55, 0.95, lap) + (1.0 - smoothstep(0.0, 0.12, depth));
	} else {
		foam_band = edge * (0.4 + 0.6 * vnoise(flow_p * 2.5));
	}
	foam_band = clamp(foam_band * (0.6 + 0.4 * vnoise(p * 2.2 + t * 0.3)), 0.0, 1.0);
	col = mix(col, foam_color.rgb, foam_band * 0.75);

	ALBEDO = col;
	ROUGHNESS = mix(0.06, 0.35, foam_band);
	SPECULAR = 0.55;
	METALLIC = 0.0;
	float a = mix(0.55, 0.94, d01);
	if (mode == 0) {
		a = mix(0.35, 0.94, smoothstep(0.0, 1.6, depth));
		a = max(a, foam_band * 0.9);
		if (depth < -0.05) {
			discard;
		}
	} else {
		if (mode == 1) {
			vec2 uvm = (p + map_half) / (2.0 * map_half);
			float th = texture(field_tex, clamp(uvm, 0.0, 1.0)).r;
			a *= smoothstep(sea_level - 0.9, sea_level + 0.1, th);
			a *= smoothstep(0.0, 5.0, UV.x); // springs fade in instead of a square-cut ribbon end
		}
		a = mix(a, 0.0, smoothstep(0.88, 1.0, mode == 1 ? abs(UV.y - 0.5) * 2.0 : length(UV - vec2(0.5)) * 2.0));
	}
	ALPHA = a;
}
