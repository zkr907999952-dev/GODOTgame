shader_type canvas_item;
uniform sampler2D scene : hint_screen_texture, filter_linear, repeat_disable;
uniform float strength;
void fragment(){
	vec2 offset = sin(SCREEN_UV.yx*32.+TIME*2.+sin(SCREEN_UV*16.-TIME))*.0012;
	vec3 c = textureLod(scene,SCREEN_UV+offset*strength,0.).rgb;
	COLOR = vec4(mix(c,c*vec3(.76,.95,1.04)+vec3(.01,.054,.115),strength),1.);
}
