shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
#include "res://shaders/ocean_common.gdshaderinc"
varying vec3 pos;
void vertex(){
	VERTEX.y = sea_level+tide_offset;
	pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment(){
	if(distance(pos.xz,basin_center)<1440.) discard;
	ALBEDO = offshore(pos,CAMERA_POSITION_WORLD);
}
