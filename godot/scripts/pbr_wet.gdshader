// pbr_toon.gdshader for paving after the rain: darker, with puddles that show the real mirror image (Mirror) and a
// soft streaky reflection on the wet stones in between.
//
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

uniform sampler2D puddle_tex : hint_default_black, filter_linear_mipmap, repeat_enable;   // ice_detail.png: b = soft blotches
uniform sampler2D refl_tex : source_color, hint_default_black, filter_linear, repeat_disable;
uniform mat4 refl_vp;
uniform float mirror = 0.0;
uniform float wet = 0.5;         // how wet the stones between the puddles are
uniform float puddles = 0.35;    // share of the ground under water
uniform vec3 tint : source_color = vec3(1.0);

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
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
	weather(grit_tex, wp, vec3(0.0, 1.0, 0.0), weathering, col, rough);
	ALBEDO = to_space(clamp(col, 0.0, 1.0));
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = rough;
	METALLIC = metal;
	float baked = mix(1.0, texture(ao_tex, UV2).r, ao_amount);
	AO = baked * mix(1.0, arm.r, 0.6);
	AO_LIGHT_AFFECT = ao_light_affect;

	vec3 view_w = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float n = texture(puddle_tex, wp.xz * 0.021).b * 0.65 + texture(puddle_tex, wp.xz * 0.067 + 0.37).b * 0.35;
	float lum = dot(rel, vec3(0.3333));
	float pud = smoothstep(0.0, 0.05, n - (1.0 - puddles) * 0.72 - (lum - 1.0) * 0.05);   // the joints fill up first
	float film = max(pud, wet);
	float stone = smoothstep(0.45, 1.0, lum);   // 0 in the joints
	ALBEDO *= tint * mix(1.0, 0.55, film) * mix(mix(0.45, 1.12, stone), 1.0, pud);
	NORMAL_MAP_DEPTH = normal_strength * (1.0 - pud);
	ROUGHNESS = mix(mix(ROUGHNESS, 0.38, wet), 0.05, pud);
	float fres = 0.05 + 0.95 * pow(1.0 - clamp(view_w.y, 0.0, 1.0), 3.6);
	if (mirror > 0.0) {
		vec4 c = refl_vp * vec4(wp, 1.0);
		vec2 bump = (texture(normal_tex, uv).xy - 0.5) * (1.0 - pud);
		vec2 q = c.xy / c.w * 0.5 + 0.5;
		q = vec2(q.x, 1.0 - q.y) + bump * vec2(0.02, 0.07);
		float blur = mix(0.03, 0.0015, pud);   // stones smear lights into long streaks
		vec3 rc = texture(refl_tex, q).rgb * 0.3;
		rc += texture(refl_tex, q + vec2(0.001, blur)).rgb * 0.22;
		rc += texture(refl_tex, q - vec2(0.001, blur)).rgb * 0.22;
		rc += texture(refl_tex, q + vec2(-0.0015, blur * 2.2)).rgb * 0.13;
		rc += texture(refl_tex, q - vec2(-0.0015, blur * 2.2)).rgb * 0.13;
		rc *= 1.0 + 1.4 * smoothstep(0.6, 1.0, max(rc.r, max(rc.g, rc.b)));
		float amount = fres * mix(wet * 0.62, 0.95, pud) * mix(0.35 + 0.65 * stone, 1.0, pud) * mirror;
		EMISSION = rc * amount;
		ALBEDO *= 1.0 - amount * 0.8;
		SPECULAR = 0.2;
	} else {
		SPECULAR = mix(0.5, 0.8, pud);
	}
}
