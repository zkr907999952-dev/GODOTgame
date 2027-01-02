shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled;

uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform highp vec4 corner_levels;
uniform vec3 underwater_blue;
uniform float density;
uniform float depth_tint;
uniform float global_fade;
uniform float meniscus_strength = 1.;
uniform float clock;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1., 1.);
}

void fragment() {
	highp vec2 ndc = SCREEN_UV * 2. - 1.;
	// Reverse Z near plane is 1 on both renderers. Its distance is in the projection.
	highp vec4 near_view = INV_PROJECTION_MATRIX * vec4(ndc, 1., 1.);
	highp vec3 near_world = (INV_VIEW_MATRIX * vec4(near_view.xyz / near_view.w, 1.)).xyz;
	highp vec2 rows = mix(corner_levels.xz, corner_levels.yw, SCREEN_UV.x);
	// Camera3D.project_position samples the top row first.
	highp float signed_h = near_world.y - mix(rows.x, rows.y, 1. - SCREEN_UV.y);
	highp float pixel = max(fwidth(signed_h), .0000001);
	highp float h = signed_h / pixel;
	vec3 colour = vec3(0.);
	float opacity = 0.;
	if (signed_h < 0. && global_fade < 1.) {
		highp float raw = textureLod(scene_depth, SCREEN_UV, 0.).r;
		highp vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, mix(CLIP_SPACE_FAR, 1., raw), 1.);
		highp vec3 travel = mat3(INV_VIEW_MATRIX) * (view.xyz / max(.00001, view.w));
		float absorption = depth_tint * (0.24 + .055 * min(30., max(0., -travel.y)));
		float distance_m = length(travel);
		// Keep nearby geometry readable and restore full extinction in the distance.
		float extinction = (distance_m * density + absorption) * mix(.35, 1., smoothstep(2., 15., distance_m));
		opacity = 1. - exp(-extinction * (1. - global_fade));
		colour = underwater_blue * mix(vec3(1.), vec3(.5, .78, .67), min(1., absorption));
	}
	if (abs(h) < 5. && meniscus_strength > 0.) {
		float edge = h + 1.05 * sin(46. * SCREEN_UV.x + 2. * clock) + .45 * sin(113. * SCREEN_UV.x - clock);
		float glint = 1. - smoothstep(.55, 1.95, abs(edge - .7));
		float lip = 1. - smoothstep(.45, 1.65, abs(edge + 1.75));
		float line = min(1., (.94 * glint + .92 * lip) * meniscus_strength);
		vec3 rim = mix(vec3(.002, .035, .055), vec3(.72, .98, 1.), glint);
		colour = mix(colour * opacity, rim, line);
		opacity = mix(opacity, 1., line);
		colour /= max(.00001, opacity);
	}
	ALBEDO = colour;
	ALPHA = opacity;
}
