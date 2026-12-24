shader_type sky;
#include "res://shaders/cloud_field.gdshaderinc"

void sky(){
	vec3 d = EYEDIR;
	float mu = clamp(dot(d,sun_dir),-1.,1.);
	float high = smoothstep(100.,1400.,camera_altitude);
	float y = max(d.y,0.);
	vec3 zenith = mix(vec3(.028,.195,.69),vec3(.014,.094,.43),high);
	vec3 air = mix(zenith,vec3(.235,.63,1.08),pow(1.-y,2.))*(.88+.12*mu*mu);
	air = mix(air,vec3(.81,.905,.99),exp(-10.*abs(d.y)));
	air = mix(air,vec3(.18,.24,.27),smoothstep(.0,.32,-d.y));
	air += solar*.016*phase_sun(mu);
	if(!AT_CUBEMAP_PASS){
		float r = length(d-sun_dir);
		air += solar*(1.8*exp(-75.*r)+9.*(1.-smoothstep(.005,.006,r))*
			(.55+.45*sqrt(max(0.,1.-r*r/.000036))));
		vec2 c = (eye_xz+d.xz*max(0.,1800.-camera_altitude)/max(.04,y)
			+vec2(2.,-6.)*wind_time)*vec2(.001,.006);
		air = mix(air,vec3(1.),.16*smoothstep(.08,.4,y)*smoothstep(.69,.89,
			.7*noise2d(c)+.3*noise2d(turn*c*2.732)));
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
				float a = 1.-exp(-n*span*.004);
				float shade = exp(-n*(480.-h)*.006);
				vec3 lit = mix(vec3(.31,.49,.74),vec3(1.36,1.32,1.24)*solar,
					smoothstep(120.,365.,h)*.62+.38*shade);
				light += trans*a*(lit+solar*.12*phase_sun(mu)*shade*(1.-n));
				trans *= 1.-a;
			}
		}
		air = mix(air,air*trans+light,smoothstep(.025,.16,abs(d.y))*(1.-smoothstep(3500.,9000.,start)));
	}
	COLOR = air;
}
