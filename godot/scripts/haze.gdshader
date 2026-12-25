shader_type spatial;
// Light you can see in the air (Haze): shafts of sun between the roofs and trees, and banks of mist in the distance.
// Real volumetric fog needs a renderer that phones and browsers don't have; these are soft cards that turn towards you.
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
#include "res://scripts/look.gdshaderinc"

uniform sampler2D grit_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 mist : source_color = vec3(0.8);
uniform float shafts = 1.0;
uniform float mist_amount = 1.0;
uniform float t = 0.0;

varying float strength;
varying vec3 look;     // x: 1 = mist, y: own number, z: width in metres

void vertex() {
	float is_mist = INSTANCE_CUSTOM.r;
	float width = INSTANCE_CUSTOM.b;
	float len = INSTANCE_CUSTOM.a;
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 axis = is_mist > 0.5 ? vec3(0.0, 1.0, 0.0) : normalize(sun_ray.xyz);
	vec3 mid = at + axis * len * 0.5;
	vec3 side = normalize(cross(axis, CAMERA_POSITION_WORLD - mid) + vec3(1e-5, 0.0, 0.0));
	VERTEX = axis * (UV.y * len) + side * (UV.x - 0.5) * width;   // the instances only carry a position
	vec3 p = at + VERTEX;
	vec3 to = p - CAMERA_POSITION_WORLD;
	float d = length(to);
	look = vec3(is_mist, INSTANCE_CUSTOM.g, width);
	if (is_mist > 0.5) {
		strength = mist_amount * smoothstep(12.0, 26.0, d);
	} else {
		float toward = max(dot(to / d, normalize(sun_ray.xyz)), 0.0);   // dust scatters forwards: brightest against the sun
		strength = shafts * (0.45 + 0.9 * toward * toward) * smoothstep(3.0, 10.0, d) * (1.0 - smoothstep(45.0, 70.0, d));
	}
}

void fragment() {
	float across = sin(clamp(UV.x, 0.0, 1.0) * PI);
	float n = texture(grit_tex, vec2(UV.x * look.z * 0.05 + look.y * 7.0 + t * 0.006, UV.y * (look.x > 0.5 ? 0.12 : 0.05) + look.y)).r;
	float a;
	vec3 c;
	if (look.x > 0.5) {
		a = across * across * smoothstep(0.0, 0.25, UV.y) * smoothstep(1.0, 0.3, UV.y) * smoothstep(0.25, 0.7, n) * 0.85;
		c = mist;
	} else {
		a = across * across * smoothstep(0.0, 0.12, UV.y) * smoothstep(1.0, 0.55, UV.y) * (0.45 + 0.9 * n) * 0.3;
		c = to_space(sun_tint.rgb * 1.15);
	}
	ALBEDO = c;
	ALPHA = clamp(a * strength, 0.0, 1.0);
}
