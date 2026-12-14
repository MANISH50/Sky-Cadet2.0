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
// SkyCadet 2.0: photo-scanned ground layers from the Core art pack (0 grass, 1 meadow,
// 2 forest floor, 3 dirt, 4 rock, 5 cliff, 6 gravel, 7 sand). Without the pack (use_art
// false) the shader draws exactly the built-in look above.
uniform bool use_art = false;
uniform int detail = 2;           // graphics level 0 Lite .. 3 Ultra
uniform sampler2DArray layer_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray layer_nrah : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wpos;
varying vec3 wnorm;
varying float vdist;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

// The mean colour of a layer (its smallest mipmap), so a photo can be re-tinted to any
// field colour without changing the land-use pattern.
vec3 layer_mean(float i) {
	return max(textureLod(layer_albedo, vec3(0.5, 0.5, i), 12.0).rgb, vec3(0.02));
}

vec3 photo_ground(vec3 col, vec3 base, float layer, float forest_k) {
	// Land type from the built-in colours: forest (dark green), rock (grey), snow, beach.
	float green = smoothstep(0.02, 0.08, base.g - base.r);
	float grey = 1.0 - green;
	float snow = smoothstep(0.75, 0.88, base.b);
	float beach = smoothstep(0.05, 0.12, base.r - base.b) * (1.0 - green) * (1.0 - snow) * step(wpos.y, 40.0);
	float slope = 1.0 - clamp(wnorm.y, 0.0, 1.0);
	float rock_k = clamp(grey * (1.0 - beach) * (1.0 - snow) + smoothstep(0.12, 0.3, slope), 0.0, 1.0);
	float li = layer;
	li = mix(li, 2.0, step(0.5, forest_k));
	li = mix(li, 7.0, step(0.5, beach));
	li = mix(li, slope > 0.32 ? 5.0 : 4.0, step(0.5, max(rock_k, snow)));
	// Two scales: 7 m tiles near, 45 m tiles blended in so the repeat never shows.
	vec4 a = texture(layer_albedo, vec3(wpos.xz * 0.14, li));
	vec4 b = texture(layer_albedo, vec3(wpos.xz * 0.022 + 0.37, li));
	vec3 photo = mix(a.rgb, b.rgb, 0.35 + 0.35 * smoothstep(60.0, 600.0, vdist));
	vec3 ratio = photo / layer_mean(li);
	// Far away: the field colours with the photo's light and shade. Near: the photo itself,
	// gently tinted towards the field colour so neighbouring fields still differ.
	float macro_far = texture(noise_tex, wpos.xz * 0.0045).r;
	vec3 far_col = col * clamp(ratio, vec3(0.55), vec3(1.6)) * mix(1.06, 0.9, macro_far);
	// Near: the field colour carries the photo's detail with more contrast, plus big soft
	// patches (dry, lush, worn) so a wide lawn is never one flat green.
	float macro = texture(noise_tex, wpos.xz * 0.0045).r * 0.6 + texture(noise_tex, wpos.xz * 0.019 + 0.5).r * 0.4;
	vec3 patchy = mix(vec3(1.08, 1.04, 0.86), vec3(0.86, 0.95, 0.88), macro);
	vec3 near_col = col * patchy * clamp(pow(ratio, vec3(1.35)), vec3(0.35), vec3(2.0));
	if (snow > 0.0) {
		near_col = mix(near_col, vec3(0.92, 0.94, 0.97) * (0.75 + 0.25 * dot(ratio, vec3(0.33))), snow);
		far_col = mix(far_col, near_col, snow);
	}
	float k_near = 1.0 - smoothstep(250.0, 2200.0, vdist);
	vec3 outc = mix(far_col, near_col, k_near);
	// Fade the detail out with distance (it would only shimmer).
	return mix(outc, col, smoothstep(4500.0, 9000.0, vdist));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	float d = max(-v.z, 0.0);
	vdist = d;
	v.xyz *= clamp(1.0 - bias * 6.0e-7 * d, 0.5, 1.5);
	POSITION = PROJECTION_MATRIX * v;
}

void fragment() {
	vec3 base = COLOR.rgb * tint.rgb;
	float coarse = texture(noise_tex, wpos.xz * 0.0011).r;
	float fine = texture(noise_tex, wpos.xz * 0.045).r;
	vec3 col = base;
	float layer = 0.0;              // the photo layer this pixel uses (SkyCadet 2.0)
	float forest_k = 0.0;
	// Fields only on green, lowish land.
	float green = smoothstep(0.02, 0.08, base.g - base.r) * (1.0 - smoothstep(250.0, 500.0, wpos.y));
	if (fields > 0.5 && green > 0.01) {
		// The field grid. With the art pack it turns, stretches and bends from area to area
		// (about 2.4 km each) so the farmland never reads as one big chessboard.
		vec2 fp = wpos.xz / field_size;
		if (use_art) {
			vec2 region = floor(wpos.xz / 2400.0);
			float ra = (hash(region) - 0.5) * 1.1;
			vec2 q = wpos.xz + (texture(noise_tex, wpos.xz * 0.00035).rg - 0.5) * 520.0;
			q = mat2(vec2(cos(ra), sin(ra)), vec2(-sin(ra), cos(ra))) * q;
			fp = q / (field_size * vec2(0.6 + 0.9 * hash(region + 7.1), 0.5 + 0.6 * hash(region + 3.3)));
		}
		vec2 cell = floor(fp);
		float h = hash(cell);
		vec3 crop = base;
		if (h < 0.2) { crop = vec3(0.5, 0.43, 0.16); layer = 1.0; }          // wheat
		else if (h < 0.35) { crop = vec3(0.32, 0.22, 0.13); layer = 3.0; }   // ploughed soil
		else if (h < 0.7) crop = base * vec3(0.95, 1.05, 0.8);
		else crop = base * 0.72;
		vec2 f = fract(fp);
		float edge = step(f.x, 0.025) + step(f.y, 0.025);
		crop = mix(crop, vec3(0.12, 0.22, 0.1), clamp(edge, 0.0, 1.0));   // hedges
		// Forest patches from the coarse noise.
		forest_k = smoothstep(0.6, 0.68, coarse);
		crop = mix(crop, vec3(0.07, 0.17, 0.06), forest_k);
		col = mix(base, crop, green);
		forest_k *= green;
	}
	if (stripes > 0.0) {
		col *= 0.9 + 0.12 * step(0.5, fract(wpos.x / stripes));
	}
	col *= 0.8 + 0.25 * fine;
	if (use_art && vdist < 9000.0) {
		col = photo_ground(col, base, layer, forest_k);
	}
	ALBEDO = col;
	ROUGHNESS = 1.0;
}
