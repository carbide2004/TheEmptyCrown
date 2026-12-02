shader_type spatial;
render_mode diffuse_lambert_wrap, specular_disabled;
// Tabletop miniatures on the campaign map (trees, rocks, settlements, farmland).
// Vertex colours are authored in sRGB. COLOR.a = tint mask: masked parts take the MultiMesh per-instance
// tint (INSTANCE_CUSTOM.rgb, use_custom_data) and sway in the wind; unmasked parts keep their colour.

uniform float sway = 0.0;
uniform bool use_instance_tint = false;
uniform float stripes = 0.0; // farmland: number of furrow stripes across UV.x (0 = off)

varying vec3 v_col;
varying float v_mask;

void vertex() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	v_mask = COLOR.a;
	if (use_instance_tint) {
		c = mix(c, c * INSTANCE_CUSTOM.rgb * 1.45, COLOR.a);
	}
	v_col = c;
	if (sway > 0.0) {
		vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
		float s = sin(TIME * 1.4 + wp.x * 0.31 + wp.z * 0.23) * sway * max(VERTEX.y, 0.0) * COLOR.a;
		VERTEX.x += s;
		VERTEX.z += s * 0.6;
	}
}

void fragment() {
	vec3 col = v_col;
	if (stripes > 0.0) {
		float f = abs(fract(UV.x * stripes) - 0.5) * 2.0;
		col *= 0.86 + 0.14 * smoothstep(0.15, 0.6, f);
		// hedge / field-margin darkening
		float border = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
		col *= mix(0.72, 1.0, smoothstep(0.0, 0.06, border));
	}
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	ALBEDO = mix(vec3(lum), col, 0.8);
	ROUGHNESS = 0.9;
}
