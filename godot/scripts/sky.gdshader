// Late-afternoon cartoon sky: a deep blue zenith warming to a peachy haze at the horizon, a soft sun with a
// big warm halo, and painted cumulus clouds (soft banded shading, bright gold rims on the sun side).
// Static (no TIME), so the radiance map for ambient light and reflections is only computed once.
shader_type sky;

uniform vec3 zenith : source_color = vec3(0.16, 0.44, 0.86);
uniform vec3 horizon : source_color = vec3(0.93, 0.88, 0.78);
uniform vec3 sun_glow : source_color = vec3(1.0, 0.66, 0.36);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.93, 0.82);
uniform vec3 cloud_shade : source_color = vec3(0.55, 0.58, 0.74);
uniform vec3 ground : source_color = vec3(0.42, 0.36, 0.30);
uniform float cloud_cover = 0.55;
uniform float cloud_scale = 0.55;
uniform float sun_size = 0.9995;
uniform float stars = 0.0;
uniform float aurora = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p = p * 2.07 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 s = normalize(LIGHT0_DIRECTION);
	float h = max(d.y, 0.0);
	float mu = dot(d, s);                    // 1 looking straight at the sun
	float toward = clamp(mu * 0.5 + 0.5, 0.0, 1.0);

	// gradient: blue overhead, warm haze low down, warmer still on the sun's side
	vec3 hz = mix(horizon, sun_glow, pow(toward, 3.0) * 0.6);
	vec3 col = mix(hz, zenith, pow(h, 0.38));
	col += sun_glow * pow(toward, 24.0) * 0.55 * LIGHT0_ENERGY * 0.4;    // big halo

	if (stars > 0.0 && d.y > 0.0) {
		vec3 g = d * 190.0;
		vec3 id = floor(g);
		float r = hash(id.xy + id.z * 17.3);
		float s1 = step(0.9965, r) * (1.0 - smoothstep(0.08, 0.34, length(fract(g) - 0.5)));
		col += vec3(0.8, 0.88, 1.0) * s1 * stars * smoothstep(0.08, 0.45, h) * (0.5 + 2.0 * fract(r * 977.0));
	}
	if (aurora > 0.0 && d.y > 0.02) {   // curtains of green fading to violet, high in the north
		float az = atan(d.x, -d.z);
		float curtain = 0.0;
		for (int i = 0; i < 3; i++) {
			float fi = float(i);
			float base = 0.30 + 0.10 * fi + 0.09 * sin(az * (2.2 + fi) + fi * 2.1) + 0.05 * sin(az * 5.3 + fi);
			float up = d.y - base;
			float rays = 0.45 + 0.55 * noise(vec2(az * (26.0 + 9.0 * fi), fi * 7.0));
			curtain = smoothstep(-0.025, 0.012, up) * exp(-max(up, 0.0) * 7.5) * rays * smoothstep(1.5, 0.25, abs(az - 0.25 + 0.2 * fi));
			col += mix(vec3(0.12, 0.95, 0.52), vec3(0.5, 0.22, 0.9), clamp(up * 4.0, 0.0, 1.0)) * curtain * aurora * 0.14;
		}
	}

	// painted clouds on a dome: two noise layers, soft-banded so they read as brush strokes
	vec2 uv = d.xz / (d.y + 0.18) * cloud_scale;
	float c = fbm(uv + vec2(3.1, 0.0));
	float puff = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.16, c);
	// light from the sun side: sample the noise a step toward the sun; thinner there = lit edge
	float c_sun = fbm(uv + vec2(3.1, 0.0) + s.xz * 0.12);
	float lit = clamp(0.55 + (c - c_sun) * 6.0, 0.0, 1.0);
	lit = floor(lit * 3.0 + 0.5) / 3.0 * 0.6 + lit * 0.4;             // gentle banding
	vec3 cloud = mix(cloud_shade, cloud_lit, lit);
	cloud = mix(cloud, sun_glow * 1.15, pow(toward, 6.0) * (1.0 - puff * 0.5) * 0.55);   // gold rims near the sun
	float fade = smoothstep(0.0, 0.06, d.y);                             // clouds melt into the haze at the horizon
	col = mix(col, cloud, puff * fade * 0.92);

	// sun disc (only where no thick cloud covers it)
	float disc = smoothstep(sun_size - 0.0004, sun_size, mu);
	col += vec3(1.0, 0.85, 0.6) * disc * 6.0 * (1.0 - puff * fade * 0.85);

	if (d.y < 0.0) {
		col = mix(hz * 0.9, ground, clamp(-d.y * 3.0, 0.0, 1.0));
	}
	COLOR = col;
}
