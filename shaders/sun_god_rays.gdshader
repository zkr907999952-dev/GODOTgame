shader_type canvas_item;
render_mode unshaded, blend_add;
#include "res://shaders/cloud_field.gdshaderinc"
uniform vec2 sun_uv;
uniform float strength;
uniform vec3 forward_dir;
uniform vec3 right_span;
uniform vec3 up_span;
varying float visibility_sun;

void vertex(){
	visibility_sun = 0.;
	if(strength > 0.) {
		float optical = 0.;
		vec2 segment = cloud_interval(camera_altitude,sun_dir.y);
		for(int i=0;i<6;i++){
			float t = segment.x+(float(i)+.5)*segment.y/6.;
			optical += density(eye_xz+t*sun_dir.xz,camera_altitude+t*sun_dir.y);
		}
		visibility_sun = mix(1.,exp(-.004*cloud_layer.w*max(0.,segment.y)*optical),cloud_fade(segment,sun_dir.y));
	}
}

float ghost(vec2 p,float r){
	return (1.-smoothstep(r*.78,r,length(p)))*(.3+.7*smoothstep(0.,r,length(p)));
}

void fragment(){
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y/SCREEN_PIXEL_SIZE.x,1.);
	vec2 p = (UV-sun_uv)*aspect;
	float r = length(p);
	vec3 result = cloud_base*cloud_immersion*(.48+dot(UV-.5,UV-.5));
	if(strength>0. && visibility_sun>.001){
		float gaps = 0.;
		for(int i=0;i<4;i++){
			vec2 s = mix(UV,sun_uv,.18+.19*float(i))-.5;
			vec3 ray = forward_dir+s.x*right_span-s.y*up_span;
			float h = cloud_layer.x+.38*cloud_layer.y;
			float t = (h-camera_altitude)/max(.08,ray.y);
			gaps += density(eye_xz+ray.xz*t,h);
		}
		float shafts = smoothstep(0.,.65,gaps)*exp(-.92*gaps)*.135*exp(-2.6*r)*(1.-smoothstep(.62,1.,(camera_altitude-cloud_layer.x)/cloud_layer.y));
		vec2 axis = (.5-sun_uv)*aspect;
		// Avoid undefined atan(0,0) at the optical centre on mobile.
		float c = p.x/max(r,.0001);
		float triple = c*(4.*c*c-3.);
		float spike = pow(clamp(abs(2.*triple*triple-1.),0.,1.),28.)*.16;
		float glow = (.46+spike)*exp(-14.*r)+.13*exp(-170.*abs(p.y)-6.*r);
		vec3 ghosts = vec3(.06,.13,.14)*ghost(p-axis*1.54,.046)
			+vec3(.11,.054,.023)*ghost(p-axis*2.23,.098);
		result += strength*visibility_sun*(solar*(shafts+glow)+ghosts);
	}
	if(!any(greaterThan(result,vec3(0.)))) discard;
	COLOR = vec4(max(result,vec3(0.)),1.);
}
