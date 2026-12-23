// Leaf clusters stuck all over the round tree crowns (World.add_leaves): cards in a MultiMesh, lit with the crown's
// own soft normal so the tree keeps its cartoon shape, moving a little in the wind.
shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 colour : source_color = vec3(0.3, 0.5, 0.2);
varying vec3 tint;
varying vec3 up_n;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float w = sin(TIME * 1.7 + at.x * 0.9 + at.z * 0.7) * 0.6 + sin(TIME * 3.9 + at.y * 2.1 + at.x) * 0.4;
	VERTEX.xy += vec2(w, w * 0.5) * 0.035 * (UV.y < 0.5 ? 1.0 : 0.25);
	tint = INSTANCE_CUSTOM.rgb;
	up_n = INSTANCE_CUSTOM.rgb;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec4 t = texture(leaf_tex, UV);
	if (t.a < 0.45) discard;
	float shade = tint.r;
	vec3 c = colour * (0.62 + 0.75 * shade);
	c = mix(c, c * vec3(1.35, 1.12, 0.55), tint.g * 0.45);
	ALBEDO = c * (0.55 + 0.6 * t.g);
	if (!FRONT_FACING) NORMAL = -NORMAL;
	BACKLIGHT = c * 0.55;
	ROUGHNESS = 0.75;
	SPECULAR = 0.25;
}
