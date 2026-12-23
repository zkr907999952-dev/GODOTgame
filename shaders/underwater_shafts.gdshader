shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
void fragment(){
	float x = UV.x*32.+UV.y*4.+TIME*.36;
	float ray = .5+.5*sin(x+sin(x*1.7-TIME*.51));
	ALBEDO = vec3(.42,.94,1.);
	ALPHA = .13*ray*ray*sin(UV.x*3.14159)*pow(1.-UV.y,2.);
}
