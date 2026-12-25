// Shared by the surface shaders: weathering from procedural noise, water caustics, and the rim light round people.
// The noise pictures come from Look (look.gd), the globals from World._apply_mood.

global uniform vec4 rim_light;   // rgb: the colour of the light on the edges, already multiplied by its strength (linear)
global uniform vec4 sun_ray;     // xyz: towards the sun, w: how much sunlight there is (0..1)
global uniform vec4 sun_tint;    // rgb: the colour of the sunlight (linear)

vec3 to_space(vec3 linear_col) {   // the Compatibility renderer (web) wants sRGB out of a fragment shader
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return pow(max(linear_col, vec3(0.0)), vec3(1.0 / 2.2));
#else
	return linear_col;
#endif
}

vec3 to_linear(vec3 shader_col) {   // the way back; BACKLIGHT is linear in both renderers
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return pow(max(shader_col, vec3(0.0)), vec3(2.2));
#else
	return shader_col;
#endif
}

// Glows are chosen by eye, as they should look on the screen; this makes them the same in both renderers.
vec3 glow_space(vec3 seen) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	return seen;
#else
	return pow(max(seen, vec3(0.0)), vec3(2.2));
#endif
}

// Big soft stains, small dirt, rain streaks and a grubby foot on walls: no two square metres of a repeating texture
// look the same any more. `col` is linear.
void weather(sampler2D grit, vec3 p, vec3 n, float amount, inout vec3 col, inout float rough) {
	bool wall = abs(n.y) < 0.6;
	vec2 q = wall ? vec2(p.x + p.z, p.y) : p.xz;
	float big = texture(grit, q * 0.041).r;
	float small = texture(grit, q * 0.19 + 0.37).r;
	float v = (big * 0.6 + small * 0.4 - 0.5) * 2.0;
	col *= 1.0 + v * 0.42 * amount;
	col *= mix(vec3(1.0), mix(vec3(0.93, 0.99, 1.05), vec3(1.06, 1.0, 0.92), big), amount);
	rough = clamp(rough - v * 0.22 * amount, 0.05, 1.0);
	if (wall) {
		float streak = smoothstep(0.52, 0.8, texture(grit, vec2(q.x * 0.33, p.y * 0.018)).r);
		float foot = smoothstep(1.1, 0.0, p.y + (small - 0.5) * 1.2);
		col *= 1.0 - amount * (0.3 * streak + 0.28 * foot);
	}
}

// The dancing net of light under and next to water: two moving copies of a cell pattern, bright where both are.
float caustics(sampler2D cells, vec2 p, float t) {
	float a = texture(cells, p + vec2(t * 0.021, t * 0.013)).r;
	float b = texture(cells, p * 1.27 + vec2(-t * 0.017, t * 0.019) + 0.43).r;
	float net = clamp(min(a, b) * 1.15, 0.0, 1.0);
	return pow(net, 9.0) * 2.2 + net * net * 0.12;
}

// Fresnel: the edge of a figure catches the light, more so on the side of the sun and from above.
vec3 rim(vec3 n, vec3 v, vec3 n_world) {
	float f = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.0);
	float side = 0.35 + 0.65 * smoothstep(-0.3, 0.8, dot(n_world, sun_ray.xyz));
	return glow_space(min(rim_light.rgb * f * side, vec3(1.0)) * smoothstep(-0.5, 0.4, n_world.y));
}
