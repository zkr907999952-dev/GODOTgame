shader_type spatial;
uniform float clock;
uniform float sea_level = -4.6;
uniform float tide_offset;
uniform float swash_high_water = -4.6;
varying vec3 p;
uniform vec3 sand = vec3(.72,.61,.42);
void vertex(){p = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
global uniform vec3 coast_water;
void fragment(){
	vec2 q = p.xz + .3*sin(p.zx*2.+clock*.7);
	float bands = sin(q.x*3.+clock)+sin(q.y*3.4-clock*.81)+.6*sin(dot(q,vec2(4.,2.))+clock);
	float light = 1.-smoothstep(.0,.16,abs(bands));
	ALBEDO = sand*(.92+.08*sin(q.x*13.+q.y*4.));
	float depth = sea_level+tide_offset-p.y;
	float wet = 1.-smoothstep(swash_high_water-.12,swash_high_water+.17,p.y);
	ALBEDO *= 1.-.34*wet;
	ROUGHNESS = mix(.94,.18,wet);
	SPECULAR = mix(.18,.78,wet);
	EMISSION = coast_water*smoothstep(-.1,.6,depth) * (vec3(.32,.63,.82)*light + ALBEDO*vec3(.13,.28,.44));
}
