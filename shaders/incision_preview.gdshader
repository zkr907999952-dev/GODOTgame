// t202u（0.4.98）手术切割预览虚线 / 控制点手柄：unshaded 纯色，顶点与切口涂鸦同一套贴皮变形（含球形膨腹 + jiggle），
// 腹部膨胀 / 回落 / 晃动时跟着体表走，不会卡进腹壁。脚本 _make_dash 用 albedo_color 区分虚线（红）与手柄（黄）。
shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, shadows_disabled;

#include "res://shaders/organ_common.gdshaderinc"
#include "res://shaders/organ_common_extra.gdshaderinc"
#include "res://shaders/surgery_pull.gdshaderinc"
#include "res://shaders/incision_surface.gdshaderinc"

uniform vec4 albedo_color : source_color = vec4(0.95, 0.15, 0.12, 0.92);
// 虚线网格自带体表法线，抬 2 mm；手柄是八面体（法线是面法线），lift = 0 只做位移。
uniform float surface_lift = 0.0020;

void vertex() {
	VERTEX = incision_surface_vertex(VERTEX, NORMAL, MODEL_MATRIX, surface_lift);
}

void fragment() {
	ALBEDO = albedo_color.rgb;
	ALPHA = albedo_color.a;
}
