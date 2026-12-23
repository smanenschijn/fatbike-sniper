// Falling snow without a particle system: every flake is an instance whose place in a box around the camera follows
// from its start position and the time, wrapping round. One draw call, nothing to simulate.
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_mix, depth_draw_never, fog_disabled;

uniform float t = 0.0;
uniform vec3 box = vec3(34.0, 16.0, 34.0);
uniform vec3 eye;
uniform vec3 colour : source_color = vec3(0.86, 0.91, 1.0);
varying float fade;

void vertex() {
	vec3 b = INSTANCE_CUSTOM.xyz;
	float w = INSTANCE_CUSTOM.w;
	vec3 drift = vec3(0.35 + 0.3 * w, -(0.9 + 0.9 * w), 0.12);
	vec3 p = b * box + drift * t;
	p.x += sin(t * (0.6 + w) + b.z * 40.0) * 0.35;
	p.z += cos(t * (0.5 + w) + b.x * 40.0) * 0.3;
	vec3 lo = eye - box * 0.5;
	p = lo + mod(p - lo, box);
	float d = length(p - eye);
	fade = smoothstep(0.8, 2.2, d) * (1.0 - smoothstep(box.x * 0.36, box.x * 0.5, d));
	vec3 v = (VIEW_MATRIX * vec4(p, 1.0)).xyz;
	v.xy += VERTEX.xy * (0.022 + 0.026 * w);
	POSITION = PROJECTION_MATRIX * vec4(v, 1.0);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	ALBEDO = colour;
	ALPHA = (1.0 - smoothstep(0.25, 1.0, r)) * fade * 0.85;
}
