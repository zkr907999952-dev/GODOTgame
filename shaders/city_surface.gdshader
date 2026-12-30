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

vec3 sample_tile(vec2 uv) {
	return vec3(texture(normal_map,uv).rg*2.-1., texture(roughness_map,uv).r);
}

void fragment() {
	vec3 base = texture(atlas, UV).rgb * tint.rgb;
	ALBEDO = base;
	ROUGHNESS = base_roughness;
	float cavity = 0.;
	if (city_surface_pbr > .5) {
		// OpenGL green points toward decreasing V. Blend in world space.
		vec3 n = normalize(world_normal);
		vec3 w = n*n;
		w *= w;
		w /= dot(w,vec3(1.));
		vec3 p = world_pos*tile_scale;
		vec3 x = sample_tile(vec2(p.z,-p.y));
		vec3 y = sample_tile(p.xz);
		vec3 z = sample_tile(vec2(p.x,-p.y));
		vec3 bump = w.x*vec3(0.,x.y,x.x) + w.y*vec3(y.x,0.,-y.y) + w.z*vec3(z.xy,0.);
		bump -= n*dot(n,bump);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * bump * normal_strength);
		float r = dot(w,vec3(x.z,y.z,z.z));
		// Glass borrows facade relief and remaps its .55–.85 roughness.
		ROUGHNESS = roughness_range.y < .5 ? mix(roughness_range.x, roughness_range.y,
			clamp((r - .55) / .3, 0., 1.)) : clamp(r, roughness_range.x, roughness_range.y);
		cavity = min(.12, dot(bump,bump) * 1.6);
	}
	float contact = 1. - smoothstep(0.,1.2,world_pos.y);
	float dark = 1. - smoothstep(.03,.4,dot(base,vec3(.299,.587,.114)));
	AO = 1. - city_ao_strength * (.19 * contact + .11 * dark + cavity);
	AO_LIGHT_AFFECT = .55;
}
