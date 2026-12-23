// Polished-cartoon surface: a real PBR texture set (Poly Haven, CC0) for detail - mortar, grain, chips,
// roughness and normals - recoloured to the square's cartoon palette: albedo = target * (texture / its own
// average), with the texture's contrast eased a little so it stays bright and toy-like.
// Optional baked AO atlas on UV2 (blender/bake_ao.py).
shader_type spatial;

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

void fragment() {
	vec2 uv = UV * uv_scale;
	vec3 photo = texture(albedo_tex, uv).rgb;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	photo = pow(photo, vec3(2.2));   // that renderer (web) works in sRGB, this recolouring is linear: there and back
#endif
	vec3 rel = photo / max(tex_avg, vec3(0.002));
	rel = mix(vec3(1.0), rel, contrast);
	ALBEDO = clamp(target * rel, 0.0, 1.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALBEDO = pow(ALBEDO, vec3(1.0 / 2.2));
#endif
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	vec3 arm = texture(arm_tex, uv).rgb;
	ROUGHNESS = clamp(arm.g * rough_mul, 0.05, 1.0);
	METALLIC = metal;
	float baked = mix(1.0, texture(ao_tex, UV2).r, ao_amount);
	AO = baked * mix(1.0, arm.r, 0.6);
	AO_LIGHT_AFFECT = ao_light_affect;
}
