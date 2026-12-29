shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
#include "res://shaders/cloud_field.gdshaderinc"
varying vec3 seed;
varying float fade;
varying vec3 view_ray;

void vertex(){
	seed = INSTANCE_CUSTOM.rgb;
	vec3 offset = MODEL_MATRIX[3].xyz-CAMERA_POSITION_WORLD;
	float dist = length(offset);
	float width = length(MODEL_MATRIX[0].xyz);
	fade = smoothstep(.1,.56,dist/width)*(1.-smoothstep(1450.,2050.,dist));
	view_ray = offset;
	MODELVIEW_MATRIX = VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0]*width,
		INV_VIEW_MATRIX[1]*length(MODEL_MATRIX[1].xyz),INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
}

void fragment(){
	float a = (seed.x-.5)*.52;
	vec2 p = mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)))*(UV*2.-1.);
	p.x *= seed.y>.5 ? -1. : 1.;
	float edge = min(length(p+vec2(.38,-.16))-.44,length(p-vec2(.39,.14))-.4);
	edge = min(edge,length(p+vec2(.04,.12))-.61);
	edge = min(edge,length(p-vec2(seed.z*.46-.23,-.42))-.31);
	vec2 q = p*4.+seed.yz*71.+wind_time*.016;
	float billow = .7*noise2d(q)+.3*noise2d(turn*q*2.732);
	float body = 1.-smoothstep(-.12,.035,edge+.25*(billow-.5));
	float mu = dot(normalize(view_ray),sun_dir);
	ALBEDO = mix(cloud_base,cloud_top,clamp(.94-UV.y+.24*billow,0.,1.))
		+solar*.14*phase_sun(mu)*(1.-body);
	ALPHA = body*fade*smoothstep(0.,.25,cloud_layer.z)*clamp(cloud_layer.w,0.,1.)*(.68+.28*billow);
}
