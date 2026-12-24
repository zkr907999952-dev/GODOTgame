shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_never;
uniform sampler2D scene : hint_screen_texture,filter_linear,repeat_disable;
uniform vec3 sun_dir = vec3(0.,1.,0.);
uniform vec3 solar = vec3(1.);
instance uniform float depth = 2.;
varying vec2 p;
void vertex(){
	p=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;
}
void fragment(){
	vec2 ripple=.026*sin(p*4.+TIME*1.3+cos(p.yx*3.-TIME))+.012*cos(p.yx*9.+TIME*2.);
	vec3 n=normalize(vec3(ripple.x,1.,ripple.y));
	vec3 eye=mat3(INV_VIEW_MATRIX)*VIEW;
	float c=abs(dot(n,eye));
	float f=.02+.98*pow(1.-min(1.,c),5.);
	vec3 sky=mix(vec3(.82,.96,1.),vec3(.12,.52,.96),abs(reflect(-eye,n).y));
	vec3 reflected=reflect(-eye,n);
	sky+=solar*pow(max(dot(reflected,sun_dir),0.),180.);
	vec2 floor_hit=p+reflected.xz*depth/max(.06,-reflected.y);
	vec2 grid=abs(fract(floor_hit*5.)-.5);
	vec3 internal=mix(vec3(.02,.33,.42),vec3(.46,.78,.85),smoothstep(.455,.49,max(grid.x,grid.y)));
	vec3 refracted=texture(scene,SCREEN_UV+ripple*.22).rgb;
	vec3 water=mix(refracted,vec3(.015,.84,.91),.24);
	ALBEDO=FRONT_FACING?mix(water,sky,f):mix(internal,refracted,smoothstep(.65,.67,c));
	ALPHA=.97;
}
