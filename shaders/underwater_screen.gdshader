shader_type canvas_item;
render_mode unshaded, blend_mul;
// Absorb red first. Multiplicative blending avoids a second screen copy.
uniform vec3 transmission = vec3(1.);
void fragment(){
	COLOR = vec4(transmission,1.);
}
