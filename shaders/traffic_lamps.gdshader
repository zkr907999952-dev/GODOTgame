shader_type spatial;
render_mode shadows_disabled;

// Each lamp box has one channel index. RGBA holds head, tail, left and
// right intensities. Reverse lights use a separate bit in the blue channel.
varying vec3 lamp;

void vertex() {
	int channel = int(UV.x);
	vec4 power = INSTANCE_CUSTOM;
	float reverse_power = step(1.5, power.b);
	power.b -= 2.0 * reverse_power;
	float strength = channel == 4 ? reverse_power : power[min(channel, 3)];
	lamp = COLOR.rgb * strength;
}

void fragment() {
	if (max(max(lamp.r, lamp.g), lamp.b) < 0.001) { discard; }
	ALBEDO = vec3(0.0);
	EMISSION = lamp;
}
