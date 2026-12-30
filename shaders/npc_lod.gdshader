shader_type spatial;
render_mode specular_disabled;

// Linear multipliers from npc_palettes.json. Static instances share a draw.
uniform vec3 upper[12];
uniform vec3 lower[12];
uniform vec3 skin[9];
uniform bool batched = false;
instance uniform vec2 tint_ids = vec2(0.0);

varying flat vec2 ids;

void vertex() {
	ids = batched ? INSTANCE_CUSTOM.xy : tint_ids;
}

void fragment() {
	int outfit = clamp(int(ids.x), 0, 11);
	int shade = clamp(int(ids.y), 0, 8);
	int region = clamp(int(floor(UV.x * 4.0)), 0, 3);
	vec3 region_multiplier[4] = {skin[shade], upper[outfit], lower[outfit], vec3(1.0)};
	ALBEDO = COLOR.rgb * region_multiplier[region];
	ROUGHNESS = 0.85;
}
