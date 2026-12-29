shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
global uniform vec3 coast_water;
void fragment(){
	float x = UV.x*32.+UV.y*5. + .24*sin(UV.x*60.+TIME)+TIME*.36;
	float ray = .5+.5*sin(x+sin(x*1.7-TIME*.51));
	ALBEDO = coast_water*vec3(.58,.87,1.);
	ALPHA = .19*ray*ray*sin(UV.x*3.14159)*pow(1.-UV.y,2.);
}
