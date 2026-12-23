shader_type spatial;
render_mode cull_disabled, unshaded;
uniform float clock;
varying vec3 pos;
varying float depth_m;
varying vec2 slope;
void vertex(){
	vec2 p = VERTEX.xz;
	vec2 a = vec2(dot(p,vec2(.19,.09)),dot(p,vec2(-.12,.31))) + clock*vec2(1.3,1.86);
	vec2 amp = vec2(.115,.052);
	slope = mat2(vec2(.19,.09),vec2(-.12,.31)) * (amp*cos(a));
	VERTEX.y = -4.6 + dot(amp,sin(a));
	pos = VERTEX;
	depth_m = UV.x + pos.y;
}
void fragment(){
	vec2 p = pos.xz;
	vec2 r = sin(p*2.3+clock*1.7+sin(p.yx*1.4-clock)) + .48*sin(p.yx*6.7+clock*3.2+sin(p*4.));
	vec2 g = slope + r*.043;
	vec3 n = normalize(vec3(-g.x,1.,-g.y));
	vec3 v = normalize(CAMERA_POSITION_WORLD-pos);
	float mu = abs(dot(n,v));
	float d = clamp(depth_m/7.,0.,1.);
	vec3 sea = mix(vec3(.045,.62,.54),vec3(.004,.18,.23),smoothstep(0.,.65,d));
	sea = mix(sea,vec3(.004,.055,.145),smoothstep(.55,1.,d));
	float f = .035+.92*pow(max(0.,1.-mu),4.);
	vec3 sky = vec3(.49,.78,.98);
	float sun = max(dot(reflect(-v,n),normalize(vec3(.4,.68,-.61))),0.);
	float foam = (1.-smoothstep(.08,.76,abs(depth_m))) * (.45+.25*r.x)
		+ smoothstep(.12,.17,pos.y+4.6)*smoothstep(.65,1.5,r.y)*.32;
	ALBEDO = mix(sea,sky,f)+vec3(2.8*pow(sun,340.)+.18*pow(sun,32.)+foam);
	ALPHA = clamp(.22+.52*d+f+foam,.2,.98);
	if(v.y<0.){
		float window = smoothstep(.61,.73,mu);
		ALBEDO = mix(vec3(.01,.28,.29),sky,window)+.04*r.x;
		ALPHA = .87-.56*window;
	}
}
