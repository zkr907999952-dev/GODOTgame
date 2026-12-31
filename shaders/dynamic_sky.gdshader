shader_type sky;
#define COAST_SKY
#include "res://shaders/cloud_field.gdshaderinc"
global uniform float city_night_glow;
global uniform vec4 coast_flash;
global uniform bool coast_low;
global uniform vec3 coast_zenith;
global uniform vec3 coast_horizon;
global uniform vec3 coast_glow;
global uniform vec3 coast_solar;
global uniform vec3 coast_key_dir;
global uniform vec3 coast_cloud_top;
global uniform vec3 coast_cloud_base;
uniform bool compatibility_sky = false;
uniform float sun_halo = 1.;
uniform float moon_size = 2.5;
uniform float moon_gain = 1.25;
uniform float star_gain = 1.35;
uniform float star_pulse = 1.;
uniform vec3 zenith;
uniform vec3 air_horizon;
uniform vec3 air_glow;
uniform vec3 key_dir;

// Three overlapping projections fade out before their edges. Cell positions
// remain fixed in equatorial space. Only scintillation uses real time.
vec3 star_field(vec2 p, float low, float t, float pixel){
	vec2 cell = floor(p);
	float seed = hash_cell(cell);
	vec2 offset = fract(seed*vec2(134.7,79.3))*.68+.16;
	float r = length(fract(p)-offset);
	float size = max(.034,pixel*.58);
	float flux = pow(seed,24.)*.015/(size*size);
	float phase = t*(1.7+fract(seed*35.)*3.)+seed*917.;
	float pulse = 1.+star_pulse*(.1+.23*low)*(sin(phase)+.36*sin(phase*2.31));
	return mix(vec3(.52,.73,1.),vec3(1.,.78,.56),fract(seed*83.))*
		flux*pulse*exp(-r*r/(size*size));
}

vec3 galaxy(vec3 d,float t,float pixel){
	vec3 pole = vec3(0.,.422618,-.906308);
	float a = coast_sun.w;
	vec3 s = d*cos(a)+cross(pole,d)*sin(a)+pole*dot(pole,d)*(1.-cos(a));
	vec3 w = smoothstep(vec3(.38),vec3(.88),abs(s));
	w /= max(.001,w.x+w.y+w.z);
	vec3 stars = star_field(s.xy*126.,1.-d.y,t,pixel*126.)*w.z
		+star_field(s.yz*126.+42.,1.-d.y,t,pixel*126.)*w.x
		+star_field(s.zx*126.-82.,1.-d.y,t,pixel*126.)*w.y;
	float lat = dot(s,normalize(vec3(.63,.37,.68)));
	vec2 p = vec2(dot(s,vec3(.73,0.,-.68)),s.y)*6.;
	float dust = noise2d(p)*.52+noise2d(turn*p*3.)*.31+noise2d(p*12.)*.17;
	float band = exp(-abs(lat)*7.)*(.35+dust)*
		(1.-.84*exp(-abs(lat+.15*(dust-.5))*48.));
	return stars+mix(vec3(.024,.038,.086),vec3(.14,.106,.09),dust)*band*dust;
}

void sky(){
	vec3 d = EYEDIR;
	vec3 sun_dir = coast_sun.xyz;
	float mu = clamp(dot(d,sun_dir),-1.,1.);
	float y = clamp(d.y,0.,1.);
	float altitude = AT_CUBEMAP_PASS ? 0. : coast_eye.y;
	vec3 top_color = AT_CUBEMAP_PASS ? zenith : coast_zenith;
	vec3 haze = AT_CUBEMAP_PASS ? air_horizon : coast_horizon;
	vec3 glow = AT_CUBEMAP_PASS ? air_glow : coast_glow;
	vec3 direct = AT_CUBEMAP_PASS ? solar : coast_solar;
	vec3 key = AT_CUBEMAP_PASS ? key_dir : coast_key_dir;
	vec3 air = top_color*(1.-.45*smoothstep(100.,1400.,altitude));
	air = mix(air,haze*vec3(.32,.69,1.08),pow(1.-y,2.))*(.88+.12*mu*mu);
	air = mix(air,haze,exp(-10.*abs(d.y)));
	air = mix(air,haze*vec3(.22,.26,.27),smoothstep(.0,.32,-d.y));
	air += glow*exp(-6.*abs(d.y))*(.07+pow(max(0.,mu),4.));
	// Include the dome in sky radiance as well as the visible sky.
	float elevation = abs(d.y);
	vec3 sodium = vec3(1., .323, .061) * .095 * exp(-10. * elevation);
	vec3 urban_haze = vec3(.024, .016, .049) * (1. - smoothstep(.06, .87, elevation));
	float night = 1.-smoothstep(-.25,0.,sun_dir.y);
	air += night * mix(vec3(.055,.079,.145),vec3(.009,.017,.048),smoothstep(0.,.85,elevation));
	air += city_night_glow * (sodium + urban_haze);
	float forward = phase_sun(dot(d,key));
	air += direct*.016*forward;
	if(!AT_CUBEMAP_PASS){
		// Lift the visible sRGB sky without increasing diffuse radiance.
		if(compatibility_sky) air += night * vec3(.018,.035,.065);
		vec3 ambient_air = air;
		float pixel = max(.00006,length(fwidth(d))*.7);
		float r = length(d-sun_dir);
		vec3 disk = mix(vec3(1.,.22,.045),vec3(1.,.94,.8),smoothstep(.0,.36,sun_dir.y));
		air += disk*smoothstep(-.005,.003,d.y)*smoothstep(-.03,0.,sun_dir.y)*
			(sun_halo*(2.8*exp(-58.*r)+.52*exp(-11.*r))+9.*(1.-smoothstep(.00463-pixel,.00463+pixel,r)));
		vec3 moon = coast_moon.xyz;
		float mr = length(d-moon);
		float radius = .006*moon_size;
		float above = smoothstep(-.005,.02,d.y);
		if(star_gain>0. && coast_moon.w>.001 && y>.0){
			air += galaxy(d,coast_eye.w,pixel)*star_gain/(1.+city_night_glow*(1.4-y))*coast_moon.w*smoothstep(.01,.26,y);
		}
		if(moon_gain>0. && above>0. && mr<.55){
			vec3 tangent = (d-moon*dot(d,moon))/radius;
			vec3 normal = tangent-moon*sqrt(max(0.,1.-dot(tangent,tangent)));
			float lit = smoothstep(-.045,.045,dot(normal,sun_dir));
			float face = .74+.26*noise2d(tangent.xy*5.);
			float mask = (1.-smoothstep(radius-pixel,radius+pixel,mr))*above;
			air = mix(air,haze*.3+moon_gain*face*(vec3(.27,.34,.49)+vec3(1.65,1.7,1.76)*lit),mask);
			air += moon_gain*vec3(.18,.25,.42)*exp(-23.*mr)*above*(.65-.35*dot(moon,sun_dir));
		}
		float veil = smoothstep(.68,1.,cloud_layer.z)*(1.-smoothstep(cloud_layer.x,cloud_layer.x+cloud_layer.y,altitude));
		air = mix(air,ambient_air,veil);
		vec2 eye = coast_eye.xz;
		vec2 c = (eye+d.xz*max(0.,1800.-altitude)/max(.04,y)
			+vec2(coast_drift.y,-coast_drift.x)*1.2)*vec2(.001,.006);
		air = mix(air,coast_cloud_top,.16*smoothstep(0.,.25,cloud_layer.z)*smoothstep(.08,.4,y)*smoothstep(.69,.89,
			.7*noise2d(c)+.3*noise2d(turn*c*2.732)));
		vec2 segment = cloud_interval(altitude,d.y);
		float start = segment.x, span = segment.y;
		float trans = 1.;
		vec3 light = vec3(0.);
		if(span>0. && start<9000.){
			float steps = coast_low ? 4. : 6.;
			for(int i=0;i<6;i++){
				if(float(i)>=steps) break;
				float t = start+(float(i)+.5)*span/steps;
				float h = altitude+t*d.y;
				float n = density(eye+t*d.xz,h);
				float extinction = n*cloud_layer.w*mix(1.,.24,night);
				float opacity = 1.-exp(-extinction*span*.024/steps);
				float z = (h-cloud_layer.x)/cloud_layer.y;
				float shade = exp(-extinction*(1.-z)*cloud_layer.y*.006);
				vec3 lit_cloud = mix(coast_cloud_base,coast_cloud_top,smoothstep(-.06,.66,z)*.62+.38*shade);
				light += trans*opacity*(lit_cloud+direct*.12*forward*shade*(1.-n));
				trans *= 1.-opacity;
			}
		}
		float pulse = max(0.,dot(d,coast_flash.xyz));
		light += vec3(.58,.74,1.)*coast_flash.w*(1.-trans)*pow(pulse,12.);
		air = mix(air,air*trans+light,cloud_fade(segment,d.y));
	}
	COLOR = air;
}
