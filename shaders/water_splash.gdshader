shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float age;
uniform float height;
void vertex(){
	if(UV.y>1.5){
		VERTEX.xz *= .25+age*1.5;
		VERTEX.y += 4.*age*(1.-age)*height*UV.x;
	}
}
void fragment(){
	float opacity = 1.;
	if(UV.y<1.5){
		float d = length(UV-.5)*2.-age*.85;
		opacity = 1.-smoothstep(.008,.044,min(abs(d),abs(d+.17)));
	}
	ALBEDO=vec3(.68,.96,1.);
	ALPHA=opacity*(1.-age)*.83;
}
