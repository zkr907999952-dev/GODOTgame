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
	float optical = 0.;
	for(int i=0;i<6;i++){
		float h = 140.+(float(i)+.5)*340./6.;
		float t = (h-camera_altitude)/max(.05,sun_dir.y);
		optical += smoothstep(0.,50.,t)*density(eye_xz+t*sun_dir.xz,h);
	}
	visibility_sun = exp(-.68*optical/max(.25,sun_dir.y));
}

float ghost(vec2 p,float r){
	return (1.-smoothstep(r*.78,r,length(p)))*(.3+.7*smoothstep(0.,r,length(p)));
}

void fragment(){
	vec2 aspect = vec2(SCREEN_PIXEL_SIZE.y/SCREEN_PIXEL_SIZE.x,1.);
	vec2 p = (UV-sun_uv)*aspect;
	float r = length(p);
	vec3 result = vec3(.44,.53,.63)*cloud_immersion*(.48+dot(UV-.5,UV-.5));
	if(strength>0.){
		float gaps = 0.;
		for(int i=0;i<4;i++){
			vec2 s = mix(UV,sun_uv,.18+.19*float(i))-.5;
			vec3 ray = forward_dir+s.x*right_span-s.y*up_span;
			float h = camera_altitude>480.?360.:270.;
			float t = (h-camera_altitude)/max(.08,ray.y);
			gaps += density(eye_xz+ray.xz*t,h);
		}
		float shafts = smoothstep(0.,.65,gaps)*exp(-.92*gaps)*.135*exp(-2.6*r)*(1.-smoothstep(350.,480.,camera_altitude));
		vec2 axis = (.5-sun_uv)*aspect;
		float spike = pow(abs(cos(6.*atan(p.y,p.x+.00001))),28.)*.16;
		float glow = (.46+spike)*exp(-14.*r)+.13*exp(-170.*abs(p.y)-6.*r);
		vec3 ghosts = vec3(.06,.13,.14)*ghost(p-axis*1.54,.046)
			+vec3(.11,.054,.023)*ghost(p-axis*2.23,.098);
		result += strength*visibility_sun*(solar*(shafts+glow)+ghosts);
	}
	COLOR = vec4(result,1.);
}
