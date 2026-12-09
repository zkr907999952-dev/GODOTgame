// 0.4.69（t115u）：Mobile 渲染器 FP16 光照 NaN 的全精度、带保护的自定义 light()（与 organ.gdshader 同一套数学）。
// 根因（上游 godotengine/godot#124969）：Godot 4.5+ Mobile 的内置 light_compute() 是显式半精度，
// 且在 NdotL 检查之前就算 H = normalize(V + L)。光源位于表面「背后」（L ≈ -V，即相机正对着光源方向看过去）时
// V+L 在半精度下下溢为 0，normalize 得 NaN，高光 NaN 把整个片元打成纯黑；NaN×0 仍是 NaN，关高光 / 加自发光都救不回来。
// 表现：屏幕上光源所在位置出现一块纯黑小方块，随相机旋转移动（它在光源方向上，不是 3D 物体），落在哪个表面就黑在哪个表面。
// 用法：在 `#include` 之前 `#define SAFE_LIGHT_F0 <0.16*SPECULAR²>`（默认 0.04），着色器 render_mode 仍带 diffuse_burley / specular_schlick_ggx。
#ifndef SAFE_LIGHT_F0
#define SAFE_LIGHT_F0 0.04
#endif

void light() {
	vec3 n = NORMAL;
	vec3 l = LIGHT;
	vec3 v = VIEW;
	float ndl = dot(n, l);
	float att = ATTENUATION;
	vec3 lc = LIGHT_COLOR;
	bool ok = ndl > 0.0 && att > 0.0 && att < 1e4 && dot(lc, lc) < 1e8;
	if (ok) {
		float cndl = min(ndl, 1.0);
		float cndv = clamp(dot(n, v), 1e-4, 1.0);
		vec3 hv = v + l;
		float h2 = dot(hv, hv);
		float cldh = 0.0;
		float cndh = 0.0;
		bool spec_ok = h2 > 1e-6;
		if (spec_ok) {
			vec3 h = hv * inversesqrt(h2);
			cldh = clamp(dot(l, h), 0.0, 1.0);
			cndh = clamp(dot(n, h), 0.0, 1.0);
		}
		float r = clamp(ROUGHNESS, 0.05, 1.0);
		float fd90m1 = 2.0 * cldh * cldh * r - 0.5;
		float fv = 1.0 - cndv;
		float fl = 1.0 - cndl;
		float fdv = 1.0 + fd90m1 * fv * fv * fv * fv * fv;
		float fdl = 1.0 + fd90m1 * fl * fl * fl * fl * fl;
		vec3 dl = lc * att * ((1.0 / PI) * fdv * fdl * cndl);
		if (dot(dl, dl) >= 0.0 && dot(dl, dl) < 1e8) {
			DIFFUSE_LIGHT += dl;
		}
		if (spec_ok) {
			float a = r * r;
			float ah = cndh * a;
			float kd = a / max(1.0 - cndh * cndh + ah * ah, 1e-7);
			float D = kd * kd * (1.0 / PI);
			float G = 0.5 / max(mix(2.0 * cndl * cndv, cndl + cndv, a), 1e-5);
			float f0 = SAFE_LIGHT_F0;
			float f90 = clamp(f0 * 49.5, 0.0, 1.0);
			float lh5 = pow(1.0 - cldh, 5.0);
			float F = f0 + (f90 - f0) * lh5;
			vec3 sl = lc * att * (cndl * D * G * F * SPECULAR_AMOUNT);
			if (dot(sl, sl) >= 0.0 && dot(sl, sl) < 1e8) {
				SPECULAR_LIGHT += sl;
			}
		}
	}
}
