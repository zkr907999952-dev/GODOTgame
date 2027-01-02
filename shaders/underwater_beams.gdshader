shader_type spatial;
render_mode skip_vertex_transform, unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled;

uniform int grid_side = 7;
uniform float shaft_strength;
uniform float surface_y;
uniform vec3 to_sun;
uniform vec4 wave_k;
uniform vec2 wave_phase;
uniform float swell_gain;
uniform float clock;

varying vec4 profile;

vec3 cell_noise(vec2 cell) {
	vec3 p = fract(cell.xyx * vec3(.1031,.1030,.0973));
	p += dot(p,p.yxz + 33.33);
	return fract((p.xxy + p.yzz) * p.zyx);
}

void vertex() {
	vec3 axis = -refract(-to_sun,vec3(0.,1.,0.),.75);
	// Centre the surface grid above the viewed portion of the tilted shafts.
	vec3 eye = CAMERA_POSITION_WORLD;
	vec2 centre = eye.xz + axis.xz * clamp((surface_y-eye.y)/axis.y,0.,16.);
	vec2 slot = vec2(float(INSTANCE_ID % grid_side),float(INSTANCE_ID / grid_side));
	float radius = float(grid_side) * .5;
	vec2 cell = floor(centre / 3. + .5) + slot - floor(radius);
	vec3 seed = cell_noise(cell);
	vec2 anchor = (cell + .68*(seed.xy-.5))*3.;
	// A replaced cell is at least radius - .34 cells away on either side.
	float ring = 1.-smoothstep(radius-1.45,radius-.35,length(anchor-centre)/3.);
	vec2 phase = vec2(dot(anchor,wave_k.xy),dot(anchor,wave_k.zw))+wave_phase;
	vec2 ripple = sin(phase)*swell_gain;
	float pulse = sin(clock*.83 + seed.z*TAU + ripple.x-ripple.y);
	float width = .24 + .72*seed.z*seed.z;
	float span = 24.+12.*seed.x;
	vec3 top = vec3(anchor.x,surface_y,anchor.y);
	vec3 sight = eye - top + axis*(.5*span);
	vec3 lateral = cross(axis,sight);
	float offset = length(lateral);
	vec3 right = lateral/max(offset,.0001);
	float grazing = smoothstep(.1,1.2,offset);
	float gain = ring*grazing*(.28+.72*seed.y)*(.72+.28*pulse);
	profile = vec4(gain,.58+.38*pulse,.4+.12*ripple.y,.08*ripple.x);
	vec3 world = top - axis*(UV.y*span) + right*((UV.x-.5)*width);
	VERTEX = (VIEW_MATRIX * vec4(world,1.)).xyz;
}

void fragment() {
	float dist = length(VERTEX);
	float fade = smoothstep(.45,2.2,dist)*(1.-smoothstep(22.,55.,dist));
	fade *= smoothstep(0.,.018,UV.y)*(1.-smoothstep(.58,1.,UV.y));
	// Split the bright core into two lobes as the wave passes.
	float x = UV.x*2.-1.;
	x += profile.w*(1.-x*x);
	float edge = max(0.,1.-x*x);
	float split = 1.-profile.y*(1.-smoothstep(0.,profile.z,abs(x)));
	ALBEDO = vec3(.56,1.12,1.4) * shaft_strength * profile.x * fade * edge*edge*edge * split;
	ALPHA = 1.;
}
