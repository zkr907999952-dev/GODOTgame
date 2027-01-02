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

uniform int layers = 2;
uniform vec4 wave_k;
uniform vec2 wave_phase;
uniform float swell_gain;
varying vec3 beams;

void vertex(){
	beams = vec3(0.);
	if (shaft_strength > 0.) {
		vec4 eye = INV_PROJECTION_MATRIX * vec4(VERTEX.xy,1.,1.);
		vec3 dir = normalize(mat3(INV_VIEW_MATRIX)*eye.xyz);
		vec3 axis = -refract(-to_sun,vec3(0.,1.,0.),.75);
		// Project each world-space sample back along the refracted sunlight.
		// Along axis, all samples map to the same moving surface patch.
		vec2 slope = axis.xz/max(.5,axis.y);
		vec2 base = CAMERA_POSITION_WORLD.xz + (surface_y-CAMERA_POSITION_WORLD.y)*slope;
		vec2 step_xz = dir.xz-dir.y*slope;
		vec3 ranges = vec3(2.,5.5,11.);
		for(int i=0;i<3;i++){
			if(i>=layers) break;
			vec2 p = base + step_xz*ranges[i];
			vec2 phase = vec2(dot(p,wave_k.xy),dot(p,wave_k.zw))+wave_phase;
			vec2 warp = cos(phase)*swell_gain;
			vec2 uv = .058*(p+.42*warp)+clock*vec2(.006,-.004);
			float mask = textureLod(caustic_tex,uv,1.6+float(i)*.6).r;
			beams[i] = smoothstep(.13,.55,mask*(1.+.21*(warp.x+warp.y)));
		}
		beams *= smoothstep(-.24,.98,dot(axis,dir))*(1.-smoothstep(.1,.75,-dir.y));
	}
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
	if (shaft_strength > 0.) {
		float path = min(dist,max(0.,surface_y-CAMERA_POSITION_WORLD.y)/max(.001,dir.y));
		vec3 visible = smoothstep(vec3(0.,3.,7.),vec3(2.,6.,12.),vec3(path));
		float scatter = dot(beams*visible,vec3(.52,.31,.17));
		light += vec3(.39,.8,1.) * shaft_strength * scatter * .48;
	}
	ALBEDO = light;
	ALPHA = 1.;
}
