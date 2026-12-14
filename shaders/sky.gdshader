// Forked from RotorCadet (MANISH50/Helicopter-Stimulator) shaders/sky.gdshader.
// SkyCadet 2.0: the sun direction is a uniform (the game's sun light never sets below 3
// degrees, so its direction cannot drive night skies).
// Sky: single-scattering atmosphere (Rayleigh + Mie), drifting cumulus and cirrus layers,
// sun disc and stars. The heavy atmosphere maths runs at quarter resolution and the clouds
// at half resolution (cheap on phones); the full-resolution pass only combines them.
shader_type sky;
render_mode use_quarter_res_pass;

uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform float coverage : hint_range(0.0, 1.0) = 0.42;   // 0 clear .. 1 overcast
uniform float cloud_alt = 1700.0;
uniform vec2 cloud_wind = vec2(3.0, 1.2);
uniform float cirrus = 0.5;
uniform float exposure = 1.0;
uniform float sun_size = 0.9995;
uniform float stars = 0.0;                    // 0 day .. 1 night
uniform vec3 ground_col : source_color = vec3(0.18, 0.2, 0.18);
uniform float haze = 1.0;                     // more Mie haze (humid days)
uniform vec3 sun_dir = vec3(0.0, 0.7, -0.7);  // towards the sun (world space)
uniform vec3 horizon_haze : source_color = vec3(0.72, 0.8, 0.9);   // matches the distance fog
uniform float horizon_mix = 0.0;              // how much the horizon fades into that haze

const float R_E = 6360e3;
const float R_A = 6420e3;
const vec3 BETA_R = vec3(5.8e-6, 13.5e-6, 33.1e-6);
const float BETA_M = 21e-6;
const float H_R = 8000.0;
const float H_M = 1200.0;
const float G_M = 0.76;

float air_mass(float cos_z) {
	// Kasten-Young: how much air a ray crosses compared with straight up.
	float z = degrees(acos(clamp(cos_z, -1.0, 1.0)));
	return 1.0 / max(cos_z + 0.50572 * pow(max(96.07995 - z, 0.1), -1.6364), 0.01);
}

vec3 atmosphere(vec3 rd, vec3 sun, float sun_e) {
	vec3 ro = vec3(0.0, R_E + 300.0, 0.0);
	float b = dot(ro, rd);
	float c = dot(ro, ro) - R_A * R_A;
	float t_max = -b + sqrt(max(b * b - c, 0.0));
	// Looking below the horizon: stop at the ground.
	float cg = dot(ro, ro) - R_E * R_E;
	float dg = b * b - cg;
	if (dg > 0.0 && -b - sqrt(dg) > 0.0) {
		t_max = -b - sqrt(dg);
	}
	float mu = dot(rd, sun);
	float pr = 3.0 / (16.0 * PI) * (1.0 + mu * mu);
	float gm = G_M;
	float pm = 3.0 / (8.0 * PI) * ((1.0 - gm * gm) * (1.0 + mu * mu)) / ((2.0 + gm * gm) * pow(max(1.0 + gm * gm - 2.0 * gm * mu, 1e-4), 1.5));
	const int N = 8;
	float seg = t_max / float(N);
	vec3 sum_r = vec3(0.0);
	vec3 sum_m = vec3(0.0);
	float od_r = 0.0;
	float od_m = 0.0;
	float bm = BETA_M * haze;
	for (int i = 0; i < N; i++) {
		vec3 p = ro + rd * (seg * (float(i) + 0.5));
		float h = length(p) - R_E;
		float hr = exp(-h / H_R) * seg;
		float hm = exp(-h / H_M) * seg;
		od_r += hr;
		od_m += hm;
		float am = air_mass(dot(normalize(p), sun));
		float sr = H_R * exp(-h / H_R) * am;
		float sm = H_M * exp(-h / H_M) * am;
		vec3 tau = BETA_R * (od_r + sr) + bm * 1.1 * (od_m + sm);
		vec3 tr = exp(-tau);
		sum_r += hr * tr;
		sum_m += hm * tr;
	}
	return sun_e * (sum_r * BETA_R * pr + sum_m * bm * pm);
}

// Sunlight colour after crossing the air (also used for the clouds).
vec3 sun_transmit(vec3 sun) {
	float am = air_mass(sun.y);
	return exp(-(BETA_R * H_R + BETA_M * haze * 1.1 * H_M) * am);
}

float cloud_density(vec2 p) {
	float n = texture(cloud_noise, p * 0.00011).r * 0.62;
	n += texture(cloud_noise, p * 0.00037 + 0.31).r * 0.27;
	n += texture(cloud_noise, p * 0.0012 + 0.77).r * 0.11;
	return smoothstep(1.0 - coverage, 1.0 - coverage + 0.28, n);
}

vec4 clouds(vec3 rd, vec3 cam, vec3 sun, vec3 sky_col, vec3 sun_col) {
	if (rd.y < 0.015) {
		return vec4(0.0);
	}
	// Curved layer: farther clouds sit lower, so they meet the horizon naturally.
	float t = (cloud_alt - cam.y) / (rd.y + 0.035);
	vec2 p = cam.xz + rd.xz * t + cloud_wind * TIME * 6.0;
	float d = cloud_density(p);
	vec4 res = vec4(0.0);
	if (d > 0.001) {
		float d2 = cloud_density(p + sun.xz * 320.0);
		float light = exp(-d2 * 2.4);
		float powder = 1.0 - exp(-d * 3.0);
		vec3 lit = sun_col * (0.35 + 1.25 * light * powder);
		vec3 amb = sky_col * 0.9 + vec3(0.06);
		vec3 col = mix(amb * 0.55, lit + amb * 0.35, light);
		// Silver lining towards the sun.
		col += sun_col * pow(max(dot(rd, sun), 0.0), 12.0) * (1.0 - d) * 1.5;
		float fade = smoothstep(0.015, 0.12, rd.y);
		res = vec4(col, d * fade);
	}
	// Thin high cirrus.
	if (cirrus > 0.0) {
		float tc = 8500.0 / (rd.y + 0.02);
		vec2 q = rd.xz * tc * vec2(1.0, 0.35) + cloud_wind * TIME * 14.0;
		float c = texture(cloud_noise, q * 0.00004).r;
		c = smoothstep(0.55, 0.9, c) * cirrus * 0.55 * smoothstep(0.02, 0.2, rd.y);
		vec3 ccol = sun_col * 1.1 + sky_col * 0.4;
		res.rgb = mix(ccol, res.rgb, res.a);
		res.a = res.a + c * (1.0 - res.a);
	}
	return res;
}

float hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 sun = normalize(sun_dir);
	float sun_e = 22.0 * exposure;
	vec3 rd = EYEDIR;
	if (AT_CUBEMAP_PASS) {
		vec3 sk = atmosphere(vec3(rd.x, max(rd.y, 0.02), rd.z), sun, sun_e);
		vec3 sc = sun_transmit(sun) * 2.4;
		vec4 cl = clouds(rd, POSITION, sun, sk, sc);
		vec3 col = mix(sk, cl.rgb, cl.a);
		if (rd.y < 0.0) {
			col = mix(col, ground_col * max(sun.y, 0.05) * 1.5, smoothstep(0.0, -0.15, rd.y));
		}
		COLOR = col;
	} else if (AT_QUARTER_RES_PASS) {
		// The smooth sky colour (cheap at low resolution). Rays just above the horizon
		// use a minimum angle: single scattering alone would turn the horizon dark.
		COLOR = atmosphere(vec3(rd.x, max(rd.y, 0.035), rd.z), sun, sun_e);
	} else {
		vec3 col = QUARTER_RES_COLOR.rgb;
		// Sun disc, dimmed and reddened by the air.
		float sd = dot(rd, sun);
		vec3 st = sun_transmit(sun);
		float disc = smoothstep(sun_size, sun_size + 0.0003, sd);
		col += st * disc * 40.0 * exposure * smoothstep(-0.02, 0.02, rd.y);
		// Stars on a clear night.
		if (stars > 0.0 && rd.y > 0.0) {
			vec3 cell = floor(rd * 300.0);
			float s = hash(cell);
			float tw = 0.7 + 0.3 * sin(TIME * 3.0 + s * 40.0);
			col += vec3(step(0.9975, s) * tw * stars * 1.2) * smoothstep(0.0, 0.2, rd.y);
		}
		// Clouds at full resolution (the low-resolution sky passes are cubemaps and would
		// look blocky).
		vec4 cl = clouds(rd, POSITION, sun, QUARTER_RES_COLOR.rgb, st * 2.4);
		col = mix(col, cl.rgb, cl.a);
		col = mix(col, horizon_haze * exposure * 2.4, horizon_mix * (1.0 - smoothstep(0.0, 0.14, rd.y)));
		if (rd.y < 0.0) {
			col = mix(col, ground_col * max(sun.y, 0.05) * 1.5, smoothstep(0.0, -0.2, rd.y));
		}
		COLOR = col;
	}
}
