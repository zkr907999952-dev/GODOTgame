shader_type spatial;
// t146u：无线内窥镜显示器屏幕——不受光（unshaded，不涉及任何灯光管线），同一个鱼眼函数。
render_mode unshaded, shadows_disabled, cull_back;
#include "res://shaders/probe_fisheye.gdshaderinc"

uniform sampler2D probe_tex : source_color, filter_linear, repeat_disable;
uniform bool screen_on = false;
uniform float strength = 0.10;

void fragment() {
	if (screen_on) {
		vec2 ts = vec2(textureSize(probe_tex, 0));
		float aspect = ts.y > 0.5 ? ts.x / ts.y : 1.0;
		float m = 1.0;
		vec2 uv = probe_fisheye_uv(UV, strength, aspect, m);
		ALBEDO = texture(probe_tex, uv).rgb * m;
	} else {
		ALBEDO = vec3(0.0);
	}
}
