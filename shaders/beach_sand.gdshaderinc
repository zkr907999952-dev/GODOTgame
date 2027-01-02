// The atlas bank and the generated tidal bed overlap on the same slope.
// Leave room for the noon key and the blue sky fill in both working spaces.
global uniform vec3 coast_solar;

vec3 beach_albedo(vec3 sand_color, bool srgb) {
	vec3 base = srgb ? sqrt(sand_color) : sand_color;
	vec3 gain = srgb ? vec3(.61,.54,.43) : vec3(.76,.69,.58);
	return base*mix(vec3(1.),gain,smoothstep(.18,.72,coast_solar.r));
}
