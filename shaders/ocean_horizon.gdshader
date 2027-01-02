shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
#include "res://shaders/ocean_common.gdshaderinc"
varying vec3 pos;
void vertex(){
	VERTEX.y = sea_level+tide_offset;
	pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}
void fragment(){
	// Overlap the opaque end of Surface to cover raster precision differences.
	float footprint = length(fwidth(pos.xz));
	if(distance(pos.xz,basin_center)<1436.) discard;
	if (submerged || !FRONT_FACING || CAMERA_POSITION_WORLD.y < sea_level+tide_offset) {
		ALBEDO = outer_below(pos,CAMERA_POSITION_WORLD);
	} else {
		ALBEDO = offshore(pos,CAMERA_POSITION_WORLD,160.,footprint);
	}
}
