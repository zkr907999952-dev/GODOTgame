shader_type spatial;
render_mode cull_disabled, world_vertex_coords;

global uniform float city_surface_pbr;
global uniform float city_ao_strength;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.);
uniform sampler2D normal_map : filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_map : filter_linear_mipmap, repeat_enable;
uniform float base_roughness;
uniform float tile_scale;
uniform float normal_strength;
uniform vec2 roughness_range;
varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = VERTEX;
	world_normal = NORMAL;
}

void fragment() {
	vec3 base = texture(atlas, UV).rgb * tint.rgb;
	ALBEDO = base;
	ROUGHNESS = base_roughness;
	float cavity = 0.;
	if (city_surface_pbr > .5) {
		vec3 n = abs(world_normal);
		bool top = n.y >= max(n.x, n.z);
		vec3 u = n.x > n.z && !top ? vec3(0.,0.,1.) : vec3(1.,0.,0.);
		vec3 v = top ? vec3(0.,0.,1.) : vec3(0.,-1.,0.);
		vec2 uv = vec2(dot(world_pos,u), dot(world_pos,v)) * tile_scale;
		vec2 slope = texture(normal_map,uv).rg * 2. - 1.;
		vec3 bump = u * slope.x - v * slope.y;
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * bump * normal_strength);
		float r = texture(roughness_map,uv).r;
		// Glass borrows facade relief and remaps its .55–.85 roughness.
		ROUGHNESS = roughness_range.y < .5 ? mix(roughness_range.x, roughness_range.y,
			clamp((r - .55) / .3, 0., 1.)) : clamp(r, roughness_range.x, roughness_range.y);
		cavity = min(.12, dot(slope,slope) * 1.6);
	}
	float contact = 1. - smoothstep(0.,1.2,world_pos.y);
	float dark = 1. - smoothstep(.03,.4,dot(base,vec3(.299,.587,.114)));
	AO = 1. - city_ao_strength * (.19 * contact + .11 * dark + cavity);
	AO_LIGHT_AFFECT = .55;
}
