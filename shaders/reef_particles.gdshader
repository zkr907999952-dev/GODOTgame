shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never;
uniform int snow_count;
uniform float clock;
uniform float surface_y;
uniform vec3 water_light;
varying float opacity;
varying float bubble;

void vertex() {
	bubble = INSTANCE_ID < snow_count ? 0. : 1.;
	float speed = mix(mix(-.015,-.05,INSTANCE_CUSTOM.x),mix(.18,.45,INSTANCE_CUSTOM.x),bubble);
	float size = mix(mix(.002,.008,INSTANCE_CUSTOM.y),mix(.004,.018,INSTANCE_CUSTOM.y),bubble);
	// Wrap world positions only at the invisible outer edge.
	vec3 seed = MODEL_MATRIX[3].xyz-CAMERA_POSITION_WORLD;
	seed.y += clock*speed;
	vec3 offset = mod(seed-CAMERA_POSITION_WORLD+8.,16.)-8.;
	float d = length(offset);
	opacity = smoothstep(.3,.6,d)*(1.-smoothstep(6.,8.,d));
	opacity *= smoothstep(0.,.15,surface_y-CAMERA_POSITION_WORLD.y-offset.y);
	VERTEX = (VIEW_MATRIX*vec4(CAMERA_POSITION_WORLD+offset,1.)).xyz + VERTEX*size;
}

void fragment() {
	float r = length(UV-.5)*2.;
	float edge = 1.-smoothstep(.74,1.,r);
	ALBEDO = water_light*vec3(.75,.93,1.);
	ALPHA = opacity*edge*mix(.48*(1.-r*.7),.08+.56*smoothstep(.46,.78,r),bubble);
}
