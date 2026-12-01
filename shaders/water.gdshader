shader_type spatial;
// Sea surface: two scrolling noise normal maps, Fresnel tint and a sharp sun glint.
render_mode cull_disabled;

uniform vec4 deep_color : source_color = vec4(0.04, 0.18, 0.32, 1.0);
uniform vec4 shallow_color : source_color = vec4(0.10, 0.35, 0.48, 1.0);
uniform sampler2D normal_a : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_b : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float scale = 0.004;
uniform float speed = 0.02;
uniform float bias = -3.0;

void vertex() {
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float d = max(-v.z, 0.0);
	v.xyz *= clamp(1.0 - bias * 6.0e-7 * d, 0.5, 1.5);
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	vec2 uv = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz * scale;
	vec3 n1 = texture(normal_a, uv + vec2(TIME * speed, TIME * speed * 0.6)).rgb;
	vec3 n2 = texture(normal_b, uv * 1.7 - vec2(TIME * speed * 0.8, -TIME * speed * 0.3)).rgb;
	NORMAL_MAP = normalize(mix(n1, n2, 0.5));
	NORMAL_MAP_DEPTH = 0.6;
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO = mix(deep_color.rgb, shallow_color.rgb, fres * 0.6);
	ROUGHNESS = 0.06;
	METALLIC = 0.15;
	SPECULAR = 0.9;
}
