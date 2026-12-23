shader_type sky;
#include "res://shaders/cloud_field.gdshaderinc"

void sky(){
	vec3 d = EYEDIR;
	float mu = clamp(dot(d,sun_dir),-1.,1.);
	float high = smoothstep(100.,1400.,camera_altitude);
	float y = max(d.y,0.);
	vec3 zenith = mix(vec3(.048,.24,.61),vec3(.012,.055,.26),high);
	vec3 air = mix(zenith,vec3(.29,.62,1.),pow(1.-y,2.))*(.88+.12*mu*mu);
	air = mix(air,vec3(.94,.82,.66),exp(-10.*abs(d.y)));
	air = mix(air,vec3(.18,.24,.27),smoothstep(.0,.32,-d.y));
	air += solar*.016*phase_sun(mu);
	if(!AT_CUBEMAP_PASS){
		float r = length(d-sun_dir);
		air += solar*(1.8*exp(-75.*r)+9.*(1.-smoothstep(.005,.006,r))*
			(.55+.45*sqrt(max(0.,1.-r*r/.000036))));
		vec2 c = (eye_xz+d.xz*max(0.,1800.-camera_altitude)/max(.04,y)
			+vec2(2.,-6.)*wind_time)*vec2(.001,.006);
		air = mix(air,vec3(1.),.32*smoothstep(.08,.4,y)*smoothstep(.48,.86,
			.7*noise2d(c)+.3*noise2d(c*3.)));
		float slope = max(.025,abs(d.y));
		float start = max(0.,(d.y>0.?140.-camera_altitude:camera_altitude-480.)/slope);
		float span = min(950.,(d.y>0.?480.-camera_altitude:camera_altitude-140.)/slope-start);
		float trans = 1.;
		vec3 light = vec3(0.);
		if(span>0. && start<9000.){
			for(int i=0;i<6;i++){
				float t = start+(float(i)+.5)*span/6.;
				float h = camera_altitude+t*d.y;
				float n = density(eye_xz+t*d.xz,h);
				float a = 1.-exp(-n*span*.002);
				float shade = exp(-n*(480.-h)*.006);
				vec3 lit = mix(vec3(.24,.4,.62),vec3(1.18,1.14,1.09)*solar,
					smoothstep(125.,465.,h)*.62+.38*shade);
				light += trans*a*(lit+solar*.085*phase_sun(mu)*shade*(1.-n));
				trans *= 1.-a;
			}
		}
		air = mix(air,air*trans+light,smoothstep(.025,.16,abs(d.y))*(1.-smoothstep(3500.,9000.,start)));
	}
	COLOR = air;
}
