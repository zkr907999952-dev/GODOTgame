shader_type spatial;
instance uniform float level;
varying vec3 pos;
varying vec3 axis;
void vertex(){
	pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	axis=abs(NORMAL);
}
void fragment(){
	vec2 p=axis.y>.5?pos.xz:vec2(axis.x>.5?pos.z:pos.x,pos.y);
	vec2 grid=abs(fract(p*5.)-.5);
	float joint=smoothstep(.455,.49,max(grid.x,grid.y));
	float wave=sin(p.x*6.+sin(p.y*4.+TIME))+cos(p.y*7.+sin(p.x*5.-TIME));
	float light=pow(max(0.,1.-abs(wave)),6.);
	vec3 tile=mix(vec3(.045,.48,.65),vec3(.63,.94,.96),joint);
	ALBEDO=pos.y>level+.02?vec3(.85,.84,.75):tile;
	EMISSION=tile*(.18+.38*light);
	ROUGHNESS=.33;
}
