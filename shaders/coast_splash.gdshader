shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float age;
uniform float brightness;
void fragment(){
	float ring = abs(length(UV-.5)-.43*age);
	ALBEDO = vec3(.7,.83,1.)*brightness;
	ALPHA = (1.-smoothstep(.012,.065,ring))*.6*(1.-age);
}
