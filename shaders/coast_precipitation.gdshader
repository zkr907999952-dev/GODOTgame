shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform bool snow;
uniform float elapsed;
uniform vec2 displacement;
uniform vec2 wind;
uniform float light_level;
uniform float ceiling;
varying float fade;

void vertex(){
	// A toroidal world volume. Only the boundary follows the camera.
	float seed = INSTANCE_CUSTOM.w;
	vec3 extent = vec3(20.,14.,20.);
	vec3 p = INSTANCE_CUSTOM.xyz * extent;
	p.xz += displacement;
	p.y -= elapsed * (snow ? 1.+floor(seed*10.)*.1 : 12.+floor(seed*50.)*.1);
	if(snow) p.xz += .38*sin(vec2(36.,47.)*(TAU/140.)*elapsed+seed*127.);
	vec3 local = mod(p-CAMERA_POSITION_WORLD+extent*.5,extent)-extent*.5;
	float dist = length(local);
	fade = (1.-step(.1,distance(MODEL_MATRIX[3].xyz,CAMERA_POSITION_WORLD)))*smoothstep(.38,1.4,dist)*(1.-smoothstep(7.,10.,dist))
		*(1.-smoothstep(ceiling-4.,ceiling,CAMERA_POSITION_WORLD.y+local.y));
	vec3 v = mat3(VIEW_MATRIX)*local;
	vec2 velocity = (mat3(VIEW_MATRIX)*vec3(wind.x,-14.,wind.y)).xy;
	vec2 axis = velocity/max(.01,length(velocity));
	vec2 offset = snow ? VERTEX.xy*(.028+.046*seed)
		: vec2(axis.y,-axis.x)*VERTEX.x*.014+axis*VERTEX.y*min(.44,length(velocity)*.019);
	POSITION = PROJECTION_MATRIX*vec4(v+vec3(offset,0.),1.);
}
void fragment(){
	vec2 q = UV*2.-1.;
	float mask = 1.-smoothstep(.14,1.,dot(q,q));
	ALBEDO = vec3(.76,.87,1.)*light_level;
	ALPHA = fade*mask*(snow ? .88 : .36);
}
