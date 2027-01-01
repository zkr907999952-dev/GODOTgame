// Same world-space pattern for the material and depth-buffer projections.
float caustic_light(vec2 p, float depth, float footprint, float clock, float caustics_strength, int detail) {
	float light = 0.;
	float shallows = smoothstep(.03,.45,depth) * (1.-smoothstep(2.,10.,depth));
	if (caustics_strength > 0. && shallows > 0. && footprint < .25) {
		// Warped, intersecting wave fronts projected in world space onto the bed.
		vec2 q = p + .28*sin(p.yx*2.2+clock*vec2(.61,-.75));
		if (detail >= 3) q += .105*sin(q.yx*4.6-clock*.91);
		float bands = sin(q.x*4.+clock)+sin(q.y*4.4-clock*.81)+.65*sin(dot(q,vec2(4.,2.))+clock);
		if (detail >= 4) bands += .32*sin(dot(q,vec2(-6.,7.))-clock*1.25);
		light = 1.-smoothstep(.025,.24+footprint,abs(bands));
		light *= shallows * caustics_strength * (1.-smoothstep(.045,.25,footprint));
	}
	return light;
}
