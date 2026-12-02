shader_type canvas_item;
// Full-screen cinematic grade for the campaign prologue:
// warm/cold tint, soft painterly vignette, paper grain and animated film grain.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D paper_tex : repeat_enable, filter_linear;
uniform vec4 tint : source_color = vec4(1.0);
uniform float tint_amount : hint_range(0.0, 1.0) = 0.0;
uniform float vignette : hint_range(0.0, 1.5) = 0.68;
uniform float gamma : hint_range(0.5, 2.0) = 1.14;
uniform float grain : hint_range(0.0, 0.3) = 0.045;
uniform float paper : hint_range(0.0, 1.0) = 0.16;
uniform float time_seed = 0.0;
uniform vec2 aspect = vec2(1.7778, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec3 col = texture(screen_tex, SCREEN_UV).rgb;
	// Deepen the pale tabletop midtones a little (keeps highlights, richer paint).
	col = pow(max(col, vec3(0.0)), vec3(gamma));

	// Gentle split-tone: tint the midtones/highlights, keep the shadows inky.
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	vec3 tinted = col * mix(vec3(1.0), tint.rgb * 1.08, smoothstep(0.05, 0.75, lum));
	col = mix(col, tinted, tint_amount);

	// Painterly vignette (elliptical, slightly heavier at the bottom where subtitles sit).
	vec2 q = (SCREEN_UV - vec2(0.5, 0.47)) * aspect / aspect.x * 2.0;
	float v = smoothstep(0.55, 1.45, length(q));
	col *= 1.0 - v * vignette;

	// Paper fibre texture, multiplied in like ink on parchment.
	vec3 p = texture(paper_tex, SCREEN_UV * aspect * 1.6).rgb;
	col *= mix(vec3(1.0), p * 1.12, paper);

	// Animated film grain.
	float n = hash(floor(FRAGCOORD.xy * 0.75) + vec2(time_seed * 61.0, time_seed * 17.0)) - 0.5;
	col += n * grain * (1.0 - lum * 0.6);

	COLOR = vec4(col, 1.0);
}
