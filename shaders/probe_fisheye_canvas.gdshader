shader_type canvas_item;
// t146u：HUD 探头小窗 / 全屏的轻微鱼眼。TextureRect.material = probe_fisheye.gd canvas_material()（全局共享一份）。
#define PROBE_TEXTURE TEXTURE
#include "res://shaders/probe_fisheye.gdshaderinc"

uniform float strength = 0.10;

void fragment() {
	vec2 ts = vec2(textureSize(TEXTURE, 0));
	float aspect = ts.y > 0.5 ? ts.x / ts.y : 1.0;
	float m = 1.0;
	vec2 uv = probe_fisheye_uv(UV, strength, aspect, m);
	#include "res://shaders/probe_sample.gdshaderinc"
	COLOR = vec4(color * m, 1.0);
}
