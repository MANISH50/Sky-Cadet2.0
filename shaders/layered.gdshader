shader_type spatial;
// Flat ground layer (runway, taxiway, apron, markings, road paint) with a depth offset that
// grows with distance squared, so stacked flat surfaces never flicker or vanish far away
// (depth-buffer precision falls off with distance). Screen position is unchanged: the vertex
// only slides along the view ray. bias > 0 = drawn in front of layers with a lower bias.
render_mode cull_disabled;

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float use_tex = 0.0;
uniform float tex_scale = 0.25;
uniform float use_color = 0.0;
uniform float bias = 1.0;
uniform float roughness_v = 0.9;
uniform float emission_v = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float d = max(-v.z, 0.0);
	v.xyz *= clamp(1.0 - bias * 6.0e-7 * d, 0.5, 1.5);
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	vec3 c = albedo.rgb;
	if (use_color > 0.5) {
		c *= COLOR.rgb;
	}
	if (use_tex > 0.5) {
		c *= texture(tex, wpos.xz * tex_scale).rgb;
	}
	ALBEDO = c;
	ROUGHNESS = roughness_v;
	EMISSION = c * emission_v;
}
