shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled;
#include "res://shaders/underwater_caustics.gdshaderinc"
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform float shaft_strength;
uniform float caustics_strength;
uniform float surface_y;
uniform float clock;
uniform vec3 to_sun;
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
	vec3 dir = travel / max(.001,dist);

	vec3 light = vec3(0.);
	if (caustics_strength > 0.) {
		float footprint = length(fwidth(hit.xz));
		if (dist < 30. && surface_y-hit.y < 24.) {
			float band = caustic_light(hit.xz,surface_y-hit.y,footprint,clock,caustics_strength,detail,pool_view);
			light += vec3(.48,.82,.93) * band * (1.-smoothstep(6.,30.,dist));
		}
	}
	if (shaft_strength > 0. && dir.y > -.75) {
		// Parallel rays converge on the apparent sun inside Snell's window.
		vec3 axis = -refract(-to_sun,vec3(0.,1.,0.),.75);
		float alignment = smoothstep(-.24,.98,dot(axis,dir));
		float path = min(dist,max(0.,surface_y-CAMERA_POSITION_WORLD.y)/max(.01,dir.y));
		float scatter = smoothstep(0.,4.,path) * (1.-smoothstep(.1,.75,-dir.y));
		if (alignment*scatter > .001) {
			vec3 across = cross(axis,dir);
			// Angular coordinates keep shafts anchored to the sun during turns.
			vec2 fan = across.xz / max(.19,length(across));
			vec2 uv = fan*.21 + clock*vec2(.007,-.004);
			float beams = textureLod(caustic_tex,uv,2.6).r;
			if(detail >= 3) beams += .54*textureLod(caustic_tex,uv.yx*.62-clock*.008,1.8).r;
			if(detail >= 4) beams += .23*textureLod(caustic_tex,uv*1.31,1.).r;
			if (!pool_view) beams = smoothstep(.22,.68,beams);
			light += vec3(.39,.8,1.) * shaft_strength * alignment * scatter * (.05+.32*max(0.,beams));
		}
	}
	ALBEDO = light;
	ALPHA = 1.;
}
