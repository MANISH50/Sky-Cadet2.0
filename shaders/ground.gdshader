shader_type spatial;
// Terrain / grass detail: farm fields with hedges, forest patches and fine grain, so the
// ground reads clearly from the cockpit and height/speed are easy to judge.
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float field_size = 190.0;
uniform float fields = 1.0;       // 0 = no field pattern (airport grass)
uniform float stripes = 0.0;      // mowing stripe width in metres (0 = none)
uniform vec4 tint : source_color = vec4(1.0);
uniform float bias = -2.0;        // negative = pushed behind airport surfaces and roads (see layered.gdshader)

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float d = max(-v.z, 0.0);
	v.xyz *= clamp(1.0 - bias * 6.0e-7 * d, 0.5, 1.5);
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	vec3 base = COLOR.rgb * tint.rgb;
	float coarse = texture(noise_tex, wpos.xz * 0.0011).r;
	float fine = texture(noise_tex, wpos.xz * 0.045).r;
	vec3 col = base;
	// Fields only on green, lowish land.
	float green = smoothstep(0.02, 0.08, base.g - base.r) * (1.0 - smoothstep(250.0, 500.0, wpos.y));
	if (fields > 0.5 && green > 0.01) {
		vec2 cell = floor(wpos.xz / field_size);
		float h = hash(cell);
		vec3 crop = base;
		if (h < 0.2) crop = vec3(0.5, 0.43, 0.16);          // wheat
		else if (h < 0.35) crop = vec3(0.32, 0.22, 0.13);   // ploughed soil
		else if (h < 0.7) crop = base * vec3(0.95, 1.05, 0.8);
		else crop = base * 0.72;
		vec2 f = fract(wpos.xz / field_size);
		float edge = step(f.x, 0.025) + step(f.y, 0.025);
		crop = mix(crop, vec3(0.12, 0.22, 0.1), clamp(edge, 0.0, 1.0));   // hedges
		// Forest patches from the coarse noise.
		crop = mix(crop, vec3(0.07, 0.17, 0.06), smoothstep(0.6, 0.68, coarse));
		col = mix(base, crop, green);
	}
	if (stripes > 0.0) {
		col *= 0.9 + 0.12 * step(0.5, fract(wpos.x / stripes));
	}
	col *= 0.8 + 0.25 * fine;
	ALBEDO = col;
	ROUGHNESS = 1.0;
}
