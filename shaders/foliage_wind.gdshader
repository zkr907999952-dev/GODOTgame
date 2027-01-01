shader_type spatial;
render_mode cull_disabled, world_vertex_coords, diffuse_burley, specular_schlick_ggx;
global uniform vec4 street_style;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D leaf_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 leaf_region;
uniform bool palm;
uniform float wind_gain = 1.;
uniform vec2 wind_dir = vec2(1., 0.);
uniform float wind_time = 0.;
uniform float sway : hint_range(0., 0.3) = 0.155;
uniform float flutter : hint_range(0., 0.05) = 0.019;
uniform vec3 sun_dir = vec3(0., 1., 0.);
uniform vec3 solar = vec3(1.);
uniform float transmission : hint_range(0., 1.) = 0.58;

varying vec3 rest_world;
varying float weight;
varying flat float foliage;

void vertex() {
	rest_world = VERTEX;
	foliage = float(all(greaterThanEqual(UV, leaf_region.xy)) && all(lessThanEqual(UV, leaf_region.zw)));
	// Several trees per mesh. The two root rows in city_4 are V=0 and V=.021.
	weight = palm ? smoothstep(.025, 1., UV.y) : smoothstep(.49, 1.65, VERTEX.y);
	if (foliage > .5) {
		float along = dot(VERTEX.xz, wind_dir);
		float wave = wind_time * 1.57 - along * .30;
		float gust = .56 * sin(wave) + .31 * sin(.59 * wave + VERTEX.z * .16) + .13 * sin(2.3 * wave);
		float ripple = sin(6.8 * wind_time - along * 2.8 + VERTEX.y * 1.9);
		float bend = wind_gain * weight * (palm ? 1. : .18);
		VERTEX.xz += wind_dir * bend * (sway * (.25 + gust) + flutter * ripple);
		VERTEX.y += bend * (.32 * sway * gust + flutter * ripple);
	}
}

void fragment() {
	vec3 n = FRONT_FACING ? NORMAL : -NORMAL;
	ALPHA_SCISSOR_THRESHOLD = .39;
	ALPHA = 1.;
	ROUGHNESS = .84;
	if (foliage < .5) {
		ALBEDO = texture(atlas, UV).rgb;
	} else {
		vec2 coord;
		if (palm) {
			// Across the folded blade U=.51..99, rachis U=.75. Never wrap the root onto the tip.
			coord = vec2(clamp((UV.x - .75) * 2.18 + .5, .002, .998), clamp(UV.y, .002, .998));
			// The coarse 2x3 strips cannot resolve individual pinnae in the vertex stage.
			float t = wind_time * 8.1 - rest_world.x * 1.4;
			coord.y += wind_gain * flutter * .30 * weight * abs(coord.x - .5) * sin(t + UV.y * 87.);
		} else {
			// Use a constant leaf size on long walls, bevels and top faces.
			vec3 axis = abs(cross(dFdx(rest_world), dFdy(rest_world)));
			coord = (axis.y > max(axis.x,axis.z) ? rest_world.xz :
				vec2(axis.x > axis.z ? rest_world.z : rest_world.x, rest_world.y)) * .81;
		}
		vec4 leaf = texture(leaf_tex, coord);
		// Preserve coverage of narrow pinnae as mip levels merge.
		float far_mask = smoothstep(12., 65., length(VERTEX));
		ALPHA_SCISSOR_THRESHOLD = mix(.39, palm ? .20 : .46, far_mask);
		ALPHA = leaf.a;
		if (palm) {
			// Even the coarsest mip must taper toward the tip.
			ALPHA *= 1. - smoothstep(.46, .50, abs(coord.x - .5) + .44 * smoothstep(.56, 1., UV.y));
		}
		float vein = smoothstep(.16, .44, leaf.g);
		vec2 relief = clamp(vec2(dFdx(leaf.g), dFdy(leaf.g)), vec2(-.1), vec2(.1));
		n = normalize(n - vec3(relief, 0.) * 1.25);
		float occlusion = mix(.71, 1., weight);
		ALBEDO = leaf.rgb * occlusion * (1. + street_style.y *
			mix(vec3(-.14,.08,-.1), vec3(.23,.37,.07), vein * weight));
		AO = occlusion;
		ROUGHNESS = mix(.75, .42, vein);
		vec3 toward_sun = mat3(VIEW_MATRIX) * sun_dir;
		float through = pow(max(0., dot(-VIEW, toward_sun)), 3.);
		float back = max(0., -dot(n, toward_sun));
		float rib = palm ? 1. - smoothstep(.004, .019, abs(coord.x - .5)) : 0.;
		float thin = (1. - .76 * rib) * (1. - .49 * vein);
		EMISSION = solar * vec3(.49, .70, .077) * transmission * thin * occlusion
			* (.14 + .86 * through) * (.17 + .83 * back);
	}
	NORMAL = n;
}
