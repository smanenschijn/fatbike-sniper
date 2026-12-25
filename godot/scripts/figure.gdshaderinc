// People and bikes: a glTF material (colour, optional texture, baked AO in the vertex colours) plus light that shines
// through the skin and a fresnel rim that lifts everyone off the background. Look.figure() makes these.
#include "res://scripts/look.gdshaderinc"

uniform vec4 colour : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap, repeat_enable;
#ifdef BUMP
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float bump = 1.0;
#endif
uniform float rough = 0.7;
uniform float metal = 0.0;
uniform float spec = 0.5;
uniform vec3 uv_scale = vec3(1.0);
uniform vec3 through = vec3(0.0);   // subsurface: what colour the light has once it has been through (black = solid)

void fragment() {
	vec3 col = colour.rgb * texture(albedo_tex, UV * uv_scale.xy).rgb * COLOR.rgb;
	ALBEDO = col;
#ifdef BUMP
	NORMAL_MAP = texture(normal_tex, UV * uv_scale.xy).rgb;
	NORMAL_MAP_DEPTH = bump;
#endif
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	vec3 n = normalize(NORMAL);
	BACKLIGHT = to_linear(col) * through;
	EMISSION = rim(n, VIEW, (INV_VIEW_MATRIX * vec4(n, 0.0)).xyz) * COLOR.r;
}
