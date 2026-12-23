// The frozen canal (DE ELFBIKETOCHT): dark clear ice with skate scratches, cracks that lie deeper than the surface
// (parallax), frost clouds, blown snow along the quays, a real mirror image from Winter's reflection camera, and up
// to three holes ("wakken") that rockets blow in it: black rippling water with a rim of crushed ice.
shader_type spatial;

uniform sampler2D detail_tex : hint_default_black, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D refl_tex : source_color, hint_default_black, filter_linear, repeat_disable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform float ao_amount = 0.0;
uniform mat4 refl_vp;            // view-projection of the mirrored camera
uniform float mirror = 0.0;      // 1: refl_tex is live, 0: only the sky's reflection (web)
uniform vec4 holes[3];           // x, z, radius, strength
uniform float t = 0.0;
uniform vec3 deep : source_color = vec3(0.035, 0.12, 0.17);
uniform vec3 frost : source_color = vec3(0.55, 0.72, 0.82);

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float inside(vec2 p, vec2 lo, vec2 hi) {   // distance to the nearest edge of a rectangle, < 0 outside
	vec2 d = min(p - lo, hi - p);
	return min(d.x, d.y);
}

void fragment() {
	vec2 p = wp.xz;
	vec3 view_w = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 det = texture(detail_tex, p * 0.075).rgb;
	float big = texture(detail_tex, p * 0.017 + 0.31).b;
	vec2 par = view_w.xz / max(view_w.y, 0.12);
	float crack = texture(detail_tex, (p - par * 0.10) * 0.052).g;
	float crack2 = texture(detail_tex, (p - par * 0.32) * 0.047 + 0.5).g;   // the same crack plane, further down
	float cloud = smoothstep(0.42, 0.78, mix(big, det.b, 0.45));

	// snow blown against the quays and in loose drifts
	float e = inside(p, vec2(-26.0, -24.0), vec2(26.0, 9.3));
	e = max(e, inside(p, vec2(-8.0, -140.0), vec2(8.0, 0.0)));
	e = max(e, inside(p, vec2(-80.0, -9.0), vec2(80.0, 3.0)));
	float snow = 1.0 - smoothstep(0.0, 1.9, e - det.b * 1.6 + 0.3);
	snow = max(snow, smoothstep(0.66, 0.78, big * 0.7 + det.b * 0.38) * 0.75);

	// holes
	float hole = 0.0;
	float rim = 0.0;
	for (int i = 0; i < 3; i++) {
		vec2 q = p - holes[i].xy;
		float a = atan(q.y, q.x);
		float jag = 1.0 + 0.13 * sin(a * 5.0 + holes[i].x) + 0.08 * sin(a * 11.0 + holes[i].y * 3.0);
		float r = length(q) / max(holes[i].z * jag, 0.001);
		float k = holes[i].w;
		hole = max(hole, (1.0 - smoothstep(0.97, 1.0, r)) * step(0.01, k));
		rim = max(rim, smoothstep(0.96, 1.02, r) * (1.0 - smoothstep(1.05, 1.75, r + det.b * 0.35)) * step(0.01, k));
		float star = pow(abs(sin(a * 3.5 + holes[i].x)), 60.0) * (1.0 - smoothstep(1.4, 3.6, r));
		rim = max(rim, star * step(0.01, k) * step(1.0, r));
	}

	vec3 ice = mix(deep, frost, cloud * 0.42);
	ice += vec3(0.5, 0.72, 0.8) * (crack * 0.42 + crack2 * 0.16);
	ice = mix(ice, vec3(0.82, 0.9, 0.96), det.r * 0.5);
	snow = max(snow, rim);
	ice = mix(ice, vec3(0.86, 0.91, 0.97), snow);
	ice = mix(ice, vec3(0.004, 0.018, 0.026), hole);
	ALBEDO = ice;

	vec2 wob = (vec2(det.b, big) - 0.5) * 0.02 + det.r * 0.004;
	vec2 rip = vec2(sin(p.x * 9.0 + t * 3.1) + sin(p.y * 13.0 - t * 2.3), sin(p.y * 10.0 + t * 2.7) + sin(p.x * 14.0 + t * 1.9)) * 0.012;
	wob = mix(wob, rip, hole);
	float fres = 0.10 + 0.9 * pow(1.0 - clamp(view_w.y, 0.0, 1.0), 3.2);
	float keep = (1.0 - snow * 0.94) * (1.0 - cloud * 0.35 * (1.0 - hole)) * (1.0 - det.r * 0.4);
	if (mirror > 0.0) {
		vec4 c = refl_vp * vec4(wp, 1.0);
		vec2 uv = c.xy / c.w * 0.5 + 0.5;
		uv = vec2(uv.x, 1.0 - uv.y) + wob;
		float blur = mix(0.004 + 0.016 * cloud, 0.002, hole);
		vec3 rc = texture(refl_tex, uv).rgb * 0.34;
		rc += texture(refl_tex, uv + vec2(0.0007, blur)).rgb * 0.22;
		rc += texture(refl_tex, uv - vec2(0.0007, blur)).rgb * 0.22;
		rc += texture(refl_tex, uv + vec2(-0.001, blur * 2.3)).rgb * 0.11;
		rc += texture(refl_tex, uv - vec2(-0.001, blur * 2.3)).rgb * 0.11;
		rc *= 1.0 + 1.6 * smoothstep(0.55, 1.0, max(rc.r, max(rc.g, rc.b)));   // lamps were clipped at white: give them back
		EMISSION = rc * fres * keep * mirror;
		SPECULAR = 0.15;
	} else {
		SPECULAR = mix(0.75, 0.1, snow);
	}
	ALBEDO *= mix(1.0, 1.0 - fres * 0.75, keep);
	ROUGHNESS = mix(mix(0.16, 0.42, cloud), 0.9, snow);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(wob.x * 2.0, 0.0, wob.y * 2.0, 0.0)).xyz);
	AO = mix(1.0, texture(ao_tex, UV2).r, ao_amount);
	AO_LIGHT_AFFECT = 0.3;
}
