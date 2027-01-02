shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled;
#include "res://shaders/underwater_caustics.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float caustics_strength;
uniform float surface_y;
uniform float clock;
uniform int detail;
uniform bool pool_view;

void vertex(){
	POSITION = vec4(VERTEX.xy,1.,1.);
}

void fragment(){
	// Opaque hit in world space, including skinned characters. No colour copy.
	float raw = textureLod(scene_depth,SCREEN_UV,0.).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV*2.-1.,mix(CLIP_SPACE_FAR,1.,raw),1.);
	vec3 travel = mat3(INV_VIEW_MATRIX) * (view.xyz / max(.00001,view.w));
	vec3 hit = CAMERA_POSITION_WORLD + travel;
	float dist = length(travel);

	vec3 light = vec3(0.);
	if (caustics_strength > 0.) {
		float footprint = length(fwidth(hit.xz));
		if (dist < 30. && surface_y-hit.y < 24.) {
			float band = caustic_light(hit.xz,surface_y-hit.y,footprint,clock,caustics_strength,detail,pool_view);
			light += vec3(.48,.82,.93) * band * (1.-smoothstep(6.,30.,dist));
		}
	}
	ALBEDO = light;
	ALPHA = 1.;
}
