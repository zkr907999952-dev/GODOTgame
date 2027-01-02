#include "res://shaders/underwater_caustics.gdshaderinc"
global uniform vec3 coast_water;
// Clock, tide level, unprojected caustic strength and ocean detail.
uniform vec4 reef_optics;

void reef_light(vec3 p, float dist, inout vec3 color, inout vec3 glow) {
	float depth = reef_optics.y-p.y;
	float boost = .06*(1.-smoothstep(2.,8.,dist))*smoothstep(0.,.45,depth);
	color = max(vec3(0.),mix(color,vec3(dot(color,vec3(.213,.715,.072))),-boost));
	float light = caustic_light(p.xz,depth,length(fwidth(p.xz)),reef_optics.x,reef_optics.z,int(reef_optics.w),false);
	glow += coast_water*vec3(.62,.88,.8)*light*(1.-smoothstep(6.,30.,dist));
}
