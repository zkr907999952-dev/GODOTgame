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
	float footprint = length(fwidth(hit.xz));
	vec3 light = vec3(0.);
	if (caustics_strength > 0. && dist < 30.) {
		float band = caustic_light(hit.xz,surface_y-hit.y,footprint,clock,caustics_strength,detail);
		light += vec3(.48,.82,.93) * band * (1.-smoothstep(6.,30.,dist));
	}
	if (shaft_strength > 0.) {
		// Parallel rays converge on the apparent sun inside Snell's window.
		vec3 axis = -refract(-to_sun,vec3(0.,1.,0.),.75);
		vec3 across = cross(axis,dir);
		float x = dot(across,vec3(.83,.13,.56)) * 24.;
		float fan = x / max(.22,length(across));
		float phase = fan + .45*sin(fan*1.7 + clock*.47) + clock*.19;
		float beams = .5+.5*sin(phase);
		beams *= beams;
		if (detail >= 3) beams *= .65+.35*sin(phase*3.1-clock*.35);
		if (detail >= 4) beams += .11*sin(phase*6.7+clock*.81);
		float alignment = smoothstep(-.24,.98,dot(axis,dir));
		float path = min(dist,max(0.,surface_y-CAMERA_POSITION_WORLD.y)/max(.01,dir.y));
		float scatter = smoothstep(0.,4.,path) * (1.-smoothstep(.1,.75,-dir.y));
		light += vec3(.39,.8,1.) * shaft_strength * alignment * scatter * (.05+.32*max(0.,beams));
	}
	ALBEDO = light;
	ALPHA = 1.;
}
