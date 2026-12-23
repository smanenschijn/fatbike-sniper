// Leaves drifting down over the square: snowfall.gdshader's trick (no particle system, wraps round the camera), but
// these are lit cards that tumble as they fall.
shader_type spatial;
render_mode cull_disabled, shadows_disabled;

uniform float t = 0.0;
uniform vec3 box = vec3(36.0, 14.0, 36.0);
uniform vec3 eye;
uniform vec3 col_a : source_color = vec3(0.86, 0.42, 0.08);
uniform vec3 col_b : source_color = vec3(0.92, 0.7, 0.16);
varying vec3 col;

void vertex() {
	vec3 b = INSTANCE_CUSTOM.xyz;
	float w = INSTANCE_CUSTOM.w;
	vec3 p = b * box + vec3(0.55, -(0.45 + 0.35 * w), 0.15) * t;
	p.x += sin(t * (0.9 + w) + b.z * 40.0) * 0.6;
	p.z += cos(t * (0.7 + w) + b.x * 40.0) * 0.5;
	vec3 lo = vec3(eye.x - box.x * 0.5, 0.0, eye.z - box.z * 0.5);
	p = lo + mod(p - lo, box);
	float d = length(p - eye);
	float a = t * (1.5 + 2.0 * w) + b.x * 30.0;
	float e = t * (1.1 + w) + b.y * 30.0;
	vec3 u = vec3(cos(a), sin(a) * 0.7, sin(a) * 0.7);
	vec3 v = normalize(cross(u, vec3(sin(e), cos(e), 0.35)));
	float s = (0.045 + 0.035 * w) * smoothstep(1.2, 2.5, d);
	VERTEX = p + (u * VERTEX.x * 0.6 + v * VERTEX.y) * s;
	NORMAL = normalize(cross(u, v));
	col = mix(col_a, col_b, fract(w * 7.0));
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	if (abs(q.x) > (1.0 - q.y * q.y) * (0.95 - 0.3 * q.y)) discard;
	ALBEDO = col * (0.85 + 0.3 * smoothstep(0.08, 0.0, abs(q.x)));
	BACKLIGHT = col * 0.5;
	ROUGHNESS = 0.7;
}
