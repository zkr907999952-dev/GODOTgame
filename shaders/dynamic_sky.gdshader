shader_type sky;
global uniform vec4 street_style;
#define COAST_SKY
#define CLOUD_DETAIL
#include "res://shaders/coast_day.gdshaderinc"
#include "res://shaders/cloud_field.gdshaderinc"
global uniform float city_night_glow;
global uniform vec4 coast_flash;
global uniform bool coast_low;
uniform float cloud_steps = 6.;
uniform float cirrus = 1.;
uniform float cloud_bank = 1.;
uniform float cumulus = 1.;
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
	air += city_night_glow * (sodium + urban_haze + street_style.z * vec3(.031,.014,.089)
		* (1. - smoothstep(.08,.66,elevation)) * (.72 + .28*d.x));
	float forward = phase_sun(dot(d,key));
	air += direct*.016*forward;
	if(!AT_CUBEMAP_PASS){
		// Grade only the visible dome. Keep fog, reflections and ambient light unchanged.
		float daylight = smoothstep(-.06,.28,sun_dir.y);
		float clear_day = daylight*smoothstep(.12,.84,direct.r);
		float grade = clear_day*sky_depth;
		if(grade>0.){
			vec3 blue = clear_gradient(y,mu,top_color,haze,altitude);
			// Compatibility writes display-space sky values directly.
				if(compatibility_sky) blue = mix(blue,sqrt(blue),vec3(.65,.43,.34));
				air = mix(air,blue+direct*.012*forward,min(1.,grade)*smoothstep(0.,.065,y));
		}
		// Lift the visible sRGB sky without increasing diffuse radiance.
		if(compatibility_sky) air += night * vec3(.018,.035,.065);
		vec3 ambient_air = air;
		float pixel = max(.00006,length(fwidth(d))*.7);
		float r = length(d-sun_dir);
		vec3 disk = mix(vec3(1.,.22,.045),vec3(1.,.94,.8),smoothstep(.0,.36,sun_dir.y));
		air += disk*smoothstep(-.005,.003,d.y)*smoothstep(-.03,0.,sun_dir.y)*
			(sun_halo*((2.8+2.*clear_day)*exp(-58.*r)+.52*exp(-11.*r))+9.*(1.-smoothstep(.00463-pixel,.00463+pixel,r)));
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
		float cover = smoothstep(0.,.25,cloud_layer.z);
		float wisps = cirrus*cover*smoothstep(.15,.48,y)*(1.-smoothstep(1450.,1800.,altitude));
		if(wisps>0.){
			vec2 c = (eye+d.xz*(1800.-altitude)/max(.08,y)
				+vec2(coast_drift.y,-coast_drift.x)*1.2)*vec2(.47,.78)/5400.;
			vec3 silk = texture(cloud_tex,c).rgb;
			float streak = .87*silk.b + .13*silk.g;
			float veil_mask = smoothstep(.57,.77,silk.r+.18*(silk.b-.5));
			if(cloud_detail >= 2) {
				streak += .14*(texture(cloud_tex,c*vec2(2.1,3.8)+silk.r*.018).b-.5);
			}
			float feather = smoothstep(.59,.86,streak)*veil_mask;
			air = mix(air,coast_cloud_top,(.14+.24*daylight)*wisps*feather);
		}
		// Sample an annulus: radial distance tracks elevation, so a column
		// of sky no longer stretches a single noise value up from the horizon.
		float belt = cloud_bank*cover*daylight*smoothstep(.025,.075,y)
			*(1.-smoothstep(.105,.18,y))*(1.-smoothstep(0.,cloud_layer.x,altitude));
		if(belt>0.){
			float height = y+altitude/6500.;
			vec2 p = (eye-coast_drift*.65)/2100.+normalize(d.xz)*(3.+height*4.);
			float group = noise2d(p*1.7);
			vec2 tuft = texture(cloud_tex,p*.24).rg-.5;
			float crest = .044+.083*group+.034*tuft.x+.014*tuft.y;
			float body = smoothstep(-.014,.016,crest-height)*smoothstep(.32,.67,group);
			vec3 bank = mix(coast_cloud_top,coast_cloud_base,smoothstep(.0,.055,crest-height));
			air = mix(air,mix(haze,bank,.63),belt*.46*body);
		}
		vec2 segment = cloud_interval(altitude,d.y);
		float start = segment.x, span = segment.y;
		float trans = 1.;
		vec3 light = vec3(0.);
		float fade = cloud_fade(segment,d.y);
		// Grazing rays skip hundreds of metres between slices. Blend these
		// into the distant bank only in fair weather below the cloud deck.
		float fair = clear_day*(1.-smoothstep(.32,.75,cloud_layer.z));
		fade *= mix(1.,smoothstep(.07,.235,y),fair*(1.-smoothstep(0.,cloud_layer.x,altitude)));
		if(cover>0. && cloud_layer.w>0. && span>0. && fade>0.){
			// Preserve the reduced night budget on phones at 75% render scale.
			float steps = coast_low && night>.5 ? min(4.,cloud_steps) : cloud_steps;
			float relief = cumulus*clear_day;
			for(int i=0;i<6;i++){
				if(float(i)>=steps || trans<.004) break;
				float t = start+(float(i)+.5)*span/steps;
				float h = altitude+t*d.y;
				vec2 pos = eye+t*d.xz;
				float field = cloud_field(pos,h);
				if(field<.50) continue;
				float z = (h-cloud_layer.x)/cloud_layer.y;
				// Keep the body continuous across slices. Only displace the
				// shoulders, with a bounded perturbation smaller than the ramp.
				vec2 uv = (pos-coast_drift+vec2(.27,-.14)*h)/1120.;
				float lod = log2(max(1.,pixel*t*.52/max(.24,abs(d.y))));
				vec2 tuft = vec2(0.);
				if(cumulus>0.) tuft = cloud_relief(uv,lod)*cumulus;
				float shoulder = 1.-smoothstep(.565,.63,field);
				float edge = field+shoulder*clamp(.044*tuft.x+.014*tuft.y,-.026,.026);
				float n = smoothstep(.544,.622,edge);
				if(n<=0.) continue;
				float extinction = n*cloud_layer.w*mix(1.,.24,night);
				float opacity = 1.-exp(-extinction*span*.024/steps);
				float thickness = extinction*(1.-z)*cloud_layer.y*.006;
				float shade = exp(-thickness);
				vec3 lit_cloud = mix(coast_cloud_base,coast_cloud_top,smoothstep(-.06,.66,z)*.62+.38*shade);
				if(relief>0.){
					float rim = 1.-smoothstep(.558,.65,edge);
					float facing = tuft.x;
					if(cloud_detail >= 2) {
						vec2 toward = (key.xz+vec2(.27,-.14)*key.y)*.032;
						facing -= textureLod(cloud_tex,uv+toward,lod).r-.5;
					}
					float sunlit = smoothstep(.13,.85,z+.23*rim+.34*facing+.15*tuft.y-.12*thickness);
					vec3 base = coast_cloud_base*vec3(.73,.76,.79)*(.88+.24*shade+.12*tuft.y);
					vec3 crown = coast_cloud_top+direct*rim*(.10+.21*max(0.,mu));
					lit_cloud = mix(lit_cloud,mix(base,crown,sunlit),min(1.,relief));
				}
				light += trans*opacity*(lit_cloud+direct*.12*forward*shade*(1.-n));
				trans *= 1.-opacity;
			}
		}
		float pulse = max(0.,dot(d,coast_flash.xyz));
		light += vec3(.58,.74,1.)*coast_flash.w*(1.-trans)*pow(pulse,12.);
		air = mix(air,air*trans+light,fade);
	}
	COLOR = air;
}
