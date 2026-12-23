// Fresh snow at blue hour: soft lumpy normals, light that bleeds through (blue in the shade) and glints that
// flicker as you look around.
shader_type spatial;

uniform sampler2D detail_tex : hint_default_black, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform float ao_amount = 0.0;
uniform vec3 tint : source_color = vec3(0.90, 0.935, 0.98);

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

void fragment() {
	vec2 q = wp.xz + wp.y * vec2(0.7, 0.4);
	float a = texture(detail_tex, q * 0.31).b;
	float ax = texture(detail_tex, q * 0.31 + vec2(0.006, 0.0)).b;
	float ay = texture(detail_tex, q * 0.31 + vec2(0.0, 0.006)).b;
	vec3 bump = vec3(a - ax, 0.0, a - ay) * 2.6;
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(bump, 0.0)).xyz);
	ALBEDO = tint * (0.93 + 0.1 * a);
	float dist = length(VERTEX);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 cell = wp * 70.0;
	float h = hash(floor(cell) + floor(v * 16.0));
	float dot_ = 1.0 - smoothstep(0.15, 0.42, length(fract(cell.xz) - 0.5));
	float glint = step(0.993, h) * dot_ * (1.0 - smoothstep(3.0, 11.0, dist));
	float ao = mix(1.0, texture(ao_tex, UV2).r, ao_amount);
	EMISSION = vec3(0.008, 0.018, 0.04) * ao + vec3(0.8, 0.9, 1.0) * glint * 0.9;
	ROUGHNESS = 0.82;
	SPECULAR = 0.25;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
}
