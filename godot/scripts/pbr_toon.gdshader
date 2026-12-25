// Polished-cartoon surface: a real PBR texture set (Poly Haven, CC0) for detail - mortar, grain, chips,
// roughness and normals - recoloured to the square's cartoon palette: albedo = target * (texture / its own
// average), with the texture's contrast eased a little so it stays bright and toy-like.
// Optional baked AO atlas on UV2 (blender/bake_ao.py).
shader_type spatial;
#include "res://scripts/look.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D arm_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_disable;
uniform vec3 tex_avg = vec3(0.5);       // linear average colour of albedo_tex
uniform vec3 target = vec3(0.5);        // linear cartoon colour this surface should average to
uniform float contrast = 0.8;           // 1 = the photo's full contrast, 0 = flat target colour
uniform vec2 uv_scale = vec2(1.0);
uniform float normal_strength = 1.0;
uniform float rough_mul = 1.0;
uniform float metal = 0.0;
uniform float ao_amount = 0.0;          // 1 when a baked atlas is set
uniform float ao_light_affect = 0.35;
uniform sampler2D grit_tex : hint_default_black, filter_linear_mipmap, repeat_enable;   // Look.grit()
uniform float weathering = 0.0;
uniform sampler2D cells_tex : hint_default_black, filter_linear_mipmap, repeat_enable;  // Look.cells()
uniform float caustic = 0.0;             // quay walls: how bright the light off the water is ...
uniform float water_y = -0.95;           // ... and where that water stands

varying vec3 wp;
varying vec3 wn;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv = UV * uv_scale;
	vec3 photo = texture(albedo_tex, uv).rgb;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	photo = pow(photo, vec3(2.2));   // that renderer (web) works in sRGB, this recolouring is linear: there and back
#endif
	vec3 rel = photo / max(tex_avg, vec3(0.002));
	rel = mix(vec3(1.0), rel, contrast);
	vec3 arm = texture(arm_tex, uv).rgb;
	float rough = clamp(arm.g * rough_mul, 0.05, 1.0);
	vec3 col = target * rel;
	weather(grit_tex, wp, wn, weathering, col, rough);
	ALBEDO = to_space(clamp(col, 0.0, 1.0));
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = rough;
	METALLIC = metal;
	float baked = mix(1.0, texture(ao_tex, UV2).r, ao_amount);
	AO = baked * mix(1.0, arm.r, 0.6);
	AO_LIGHT_AFFECT = ao_light_affect;
	if (caustic > 0.0) {   // sunlight thrown up by the canal: quay walls, and the underside of the bridge
		float up = wp.y - water_y;
		float under = smoothstep(-0.3, -0.8, wn.y);
		vec2 q = mix(vec2(wp.x + wp.z, up * 1.7), wp.xz, under);
		float c = caustics(cells_tex, q * 0.3, TIME) * smoothstep(0.0, 0.08, up) * (1.0 - smoothstep(0.5, 1.6, up));
		vec3 seen = (col * 0.5 + 0.06) * mix(vec3(0.85, 1.0, 0.95), sun_tint.rgb, 0.4) * c * caustic * (0.25 + 0.75 * sun_ray.w);
		EMISSION = glow_space(seen);
		ALBEDO *= mix(0.62, 1.0, smoothstep(0.05, 0.3, up));   // the tide line
	}
}
