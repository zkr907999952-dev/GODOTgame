uniform sampler2D caustic_tex : filter_linear_mipmap, repeat_enable;

// Match bed and depth projections in world metres, including mip selection.
float caustic_light(vec2 p, float depth, float footprint, float clock, float caustics_strength, int detail, bool pool_view) {
	float shallows = smoothstep(.03,.45,depth) * (1.-(pool_view ? smoothstep(2.,10.,depth) : smoothstep(4.,24.,depth)));
	if(caustics_strength <= 0. || shallows <= 0. || footprint >= .25) return 0.;
	vec2 uv = p/5.4;
	float lod = log2(max(1.,95.*footprint));
	vec2 drift = clock*vec2(.019,-.013);
	vec2 bend = vec2(0.);
	if(detail >= 4) {
		bend = .012*(textureLod(caustic_tex,uv*.37-drift,lod).r-.22)*vec2(1.,-.72);
	}
	float flux = textureLod(caustic_tex,uv+drift+bend,lod).r;
	if(detail >= 3) {
		float second = textureLod(caustic_tex,uv.yx*1.37-drift*.84-bend,lod+.46).r;
		flux = .63*flux+.46*second+.42*flux*second;
	}
	return flux * shallows * caustics_strength * (1.-smoothstep(.045,.25,footprint));
}
