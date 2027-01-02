shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
#define CLOUD_DETAIL
#include "res://shaders/cloud_field.gdshaderinc"
uniform float cumulus = 1.;
varying vec2 light_axis;
varying vec3 seed;
varying float fade;
varying vec3 view_ray;

void vertex(){
	seed = INSTANCE_CUSTOM.rgb;
	light_axis = vec2(dot(INV_VIEW_MATRIX[0].xyz,sun_dir),-dot(INV_VIEW_MATRIX[1].xyz,sun_dir));
	vec3 offset = MODEL_MATRIX[3].xyz-CAMERA_POSITION_WORLD;
	float dist = length(offset);
	float width = length(MODEL_MATRIX[0].xyz);
	fade = smoothstep(.1,.56,dist/width)*(1.-smoothstep(1450.,2050.,dist));
	view_ray = offset;
	MODELVIEW_MATRIX = VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0]*width,
		INV_VIEW_MATRIX[1]*length(MODEL_MATRIX[1].xyz),INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
}

// Signed distance to an elliptical lobe in billboard coordinates.
float lobe(vec2 p, vec2 center, vec2 radius) {
	return (1.-length((p-center)/radius))*min(radius.x,radius.y);
}

void fragment(){
	float a = (seed.x-.5)*.22;
	mat2 rotation = mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)));
	vec2 p = rotation*(UV*2.-1.);
	float flip = seed.y>.5 ? -1. : 1.;
	p.x *= flip;
	// The base connects every turret even at maximum erosion. The top
	// grows asymmetrically and the sides taper into lower shoulders.
	float floor_lobe = lobe(p,vec2(.0,.21),vec2(.86,.39));
	float tower = lobe(p,vec2(.32*seed.z-.16,-.22),vec2(.43,.48+.14*seed.x));
	float left = lobe(p,vec2(-.44,-.025),vec2(.33,.34+.15*seed.y));
	float right = lobe(p,vec2(.46,.025),vec2(.32,.31+.18*seed.z));
	float shell = max(max(floor_lobe,tower),max(left,right));
	vec2 uv = p*vec2(.26,.15)+seed.yz*13.+wind_time*vec2(.0008,-.00023);
	float lod = log2(max(1.,length(fwidth(uv))*512.));
	vec2 tuft = cloud_relief(uv,lod);
	float billow = tuft.x+.34*tuft.y;
	float edge = shell+clamp(billow*(.09+.12*cumulus),-.095,.095);
	float body = smoothstep(-.057,.05,edge)*smoothstep(-.105,.0,shell);
	float mu = dot(normalize(view_ray),sun_dir);
	float rim = 1.-smoothstep(.0,.22,edge);
	vec2 axis = rotation*light_axis*vec2(flip,1.);
	float facing = dot(p,axis);
	if(cloud_detail >= 2) {
		vec2 toward = axis*vec2(.025,.017);
		facing += tuft.x-(textureLod(cloud_tex,uv+toward,lod).r-.5);
	}
	float lit = smoothstep(.02,.92,.42-.67*p.y+.19*rim+.32*facing+.32*billow);
	float relief = min(1.,cumulus*smoothstep(.05,.62,solar.r));
	vec3 base = cloud_base*mix(vec3(1.),vec3(.75,.76,.8),relief);
	vec3 crown = cloud_top+solar*rim*(.1+.045*phase_sun(mu));
	ALBEDO = mix(base,crown,mix(1.-UV.y,lit,relief));
	ALPHA = (1.-exp(-body*cloud_layer.w*(2.2+max(edge,0.))))*fade*smoothstep(0.,.25,cloud_layer.z);
}
