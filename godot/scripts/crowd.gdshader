// The public (crowd.glb, World's Street): all copies of a person in one draw call, brought to life here. They sway and
// look round, now and then someone hops, and everybody jumps while `cheer` is up (you knocked someone off his bike).
shader_type spatial;
#include "res://scripts/look.gdshaderinc"

uniform float t = 0.0;
uniform float cheer = 0.0;
uniform float hop = 1.0;      // 1 standing, 0 on a chair

void vertex() {
	float ph = INSTANCE_CUSTOM.r * 6.283;
	float mood = INSTANCE_CUSTOM.g;
	float own = smoothstep(0.75, 1.0, sin(t * 0.35 + ph * 3.0)) * 0.4;     // excited all by themselves
	float k = clamp(cheer * (0.35 + mood) + own, 0.0, 1.0);
	float jump = abs(sin(t * (5.5 + 2.0 * mood) + ph)) * k;
	float up = clamp((VERTEX.y - 0.25) * 0.9, 0.0, 1.0);
	float yaw = sin(t * 0.45 + ph * 2.0) * 0.28 * up;                    // look round, from the hips up
	float c = cos(yaw);
	float s = sin(yaw);
	VERTEX.xz = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xz;
	NORMAL.xz = mat2(vec2(c, s), vec2(-s, c)) * NORMAL.xz;
	VERTEX.x += sin(t * 1.3 + ph) * 0.03 * up * up;
	VERTEX.y += jump * mix(0.05 * up, 0.24, hop);
}

void fragment() {
	ALBEDO = COLOR.rgb;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = pow(ALBEDO, vec3(1.0 / 2.2));   // the vertex colours are linear, that renderer (web) works in sRGB
#endif
	ROUGHNESS = 0.75;
	vec3 n = normalize(NORMAL);
	BACKLIGHT = to_linear(ALBEDO) * vec3(0.3, 0.16, 0.12);
	EMISSION = rim(n, VIEW, (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz) * 0.8;
	SPECULAR = 0.3;
}
