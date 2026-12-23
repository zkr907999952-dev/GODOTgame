shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D ring_a;
uniform sampler2D ring_b;
uniform sampler2D mist;
uniform sampler2D foam;
uniform sampler2D crown;
uniform sampler2D drops;
uniform sampler2D sparks;
uniform float age;
uniform float height;
uniform vec2 wake;
varying flat float layer;
varying float opacity;

void vertex() {
	layer = UV2.x;
	float side = UV2.y;
	vec2 quad = UV - .5;
	float t = min(1., age * (layer >= 5. ? 1.15 : 1.45));
	float arc = 4. * t * (1. - t);
	opacity = (1. - age) * .95;
	if (layer < 2.) {
		float radius = (.28 + 3.6 * sqrt(age)) * (1. - .23 * layer);
		VERTEX = vec3(quad.x * radius, .045, quad.y * radius);
	} else {
		float scatter = layer >= 5. ? 1. : .45;
		float width = (.48 + t * scatter) * (layer == 4. ? .76 : 1.);
		float rise = height * arc * (1. - abs(side) * .29);
		float size_y = rise * (layer == 4. ? 1.65 : 1.) + .18;
		vec3 center = vec3(0., rise * (.56 + scatter * .3), 0.);
		center.xz = wake * t + vec2(side, sin(side * 4.)) * scatter * t;
		vec3 right = normalize(INV_VIEW_MATRIX[0].xyz);
		VERTEX = center + right * quad.x * width;
		VERTEX.y -= quad.y * size_y;
		opacity *= 1. - smoothstep(.38, 1., t);
		if (layer == 4. && height < .5) {
			opacity = 0.;
		}
	}
}

void fragment() {
	vec4 c;
	if (layer < .5) { c = texture(ring_a, UV); }
	else if (layer < 1.5) { c = texture(ring_b, UV); }
	else if (layer < 2.5) { c = texture(mist, UV); }
	else if (layer < 3.5) { c = texture(foam, UV); }
	else if (layer < 4.5) { c = texture(crown, UV); }
	else if (layer < 5.5) { c = texture(drops, UV); }
	else { c = texture(sparks, UV); }
	float mask = min(c.a, max(c.r, max(c.g, c.b)));
	ALBEDO = mix(vec3(.58,.9,1.), vec3(1.3), mask);
	ALPHA = smoothstep(.025, .78, mask) * opacity;
}
