shader_type spatial;
varying vec3 p;
uniform vec3 sand = vec3(.72,.61,.42);
void vertex(){p = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
void fragment(){
	vec2 q = p.xz + .3*sin(p.zx*2.+TIME*.7);
	float bands = sin(q.x*3.+TIME)+sin(q.y*3.4-TIME*.81)+.6*sin(dot(q,vec2(4.,2.))+TIME);
	float light = 1.-smoothstep(.0,.25,abs(bands));
	ALBEDO = sand*(.92+.08*sin(q.x*13.+q.y*4.));
	EMISSION = smoothstep(4.2,5.2,-p.y) * (vec3(.32,.63,.82)*light + ALBEDO*vec3(.13,.28,.44));
}
