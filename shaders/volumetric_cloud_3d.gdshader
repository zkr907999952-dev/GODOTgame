shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
#include "res://shaders/cloud_field.gdshaderinc"
varying float fade;
varying vec3 view_ray;

void vertex(){
	vec3 offset = MODEL_MATRIX[3].xyz-CAMERA_POSITION_WORLD;
	float dist = length(offset);
	float width = length(MODEL_MATRIX[0].xyz);
	fade = smoothstep(.1,.56,dist/width)*(1.-smoothstep(740.,1090.,dist));
	view_ray = offset;
	MODELVIEW_MATRIX = VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0]*width,
		INV_VIEW_MATRIX[1]*length(MODEL_MATRIX[1].xyz),INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
}

void fragment(){
	vec2 p = UV*2.-1.;
	float edge = min(length(p+vec2(.38,-.16))-.44,length(p-vec2(.39,.14))-.4);
	edge = min(edge,length(p+vec2(.04,.12))-.61);
	float billow = noise2d(p*5.+wind_time*.023+view_ray.y*.03);
	float body = 1.-smoothstep(-.34,.14,edge+.25*(billow-.5));
	float mu = dot(normalize(view_ray),sun_dir);
	ALBEDO = mix(vec3(.28,.45,.68),solar*1.25,clamp(.94-UV.y+.24*billow,0.,1.))
		+solar*.067*phase_sun(mu)*(1.-body);
	ALPHA = body*fade*(.46+.28*billow);
}
