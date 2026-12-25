shader_type spatial;
// Clear shallow water (the fountains): you look through the surface at a bottom with caustics on it. The bottom is
// drawn here, shifted by the angle you look at, so it needs no transparency.
#include "res://scripts/look.gdshaderinc"

uniform vec3 colour : source_color = vec3(0.1, 0.5, 0.6);
uniform sampler2D grit_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D cells_tex : filter_linear_mipmap, repeat_enable;
uniform float depth = 0.4;

varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float flat_ = smoothstep(0.6, 0.9, abs(wn.y));   // 0 on the falling jets
	vec2 e = vec2(0.012, 0.0);
	vec2 q = wp.xz * 0.45 + TIME * vec2(0.03, 0.021);
	float h = texture(grit_tex, q).r;
	vec2 slope = (vec2(texture(grit_tex, q + e).r, texture(grit_tex, q + e.yx).r) - h) * 5.0 * flat_;
	vec2 bottom = wp.xz - v.xz / max(v.y, 0.35) * depth * 0.75 + slope * 0.02;
	float c = caustics(cells_tex, bottom * 0.3, TIME) * flat_ * (0.35 + 0.65 * sun_ray.w);
	vec3 col = colour;
	ALBEDO = col * (0.5 + 0.3 * h);
	EMISSION = glow_space((colour * 0.6 + 0.25) * sun_tint.rgb * c);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(-slope.x, 0.0, -slope.y, 0.0)).xyz * 0.6);
	ROUGHNESS = 0.06;
	SPECULAR = 0.6;
}
