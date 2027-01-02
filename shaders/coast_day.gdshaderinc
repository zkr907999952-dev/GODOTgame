// Clear daylight shared by the visible dome and the reflected/refracted sea.
// Leave the radiance cube alone so the diffuse city lighting stays calibrated.
uniform float sky_depth = 1.;

vec3 clear_gradient(float y, float mu, vec3 top, vec3 haze, float altitude) {
	float low = 1. - clamp(y,0.,1.);
	vec3 blue = mix(top*vec3(.31,.47,.66), haze*vec3(.113,.411,.81), low*low*low);
	blue *= (1.-.45*smoothstep(100.,1400.,altitude)) * (.89+.11*mu*mu);
	blue += vec3(.086,.089,.073)*pow(max(0.,mu),6.);
	return mix(blue,haze,exp(-13.*max(y,0.))) * (1.-.32*max(0.,sky_depth-1.));
}
