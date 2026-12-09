extends RefCounted
## t144u：消化道腔内黏膜的各器官参数（着色器 shaders/gut_mucosa.gdshaderinc，只在 organ.gdshader 的消化道材质里走）。
## 同一段着色器代码，器官之间只差这里写的 uniform——**不要**为某个器官在着色器里加分支（着色器预算，HANDOFF §7.14）。
## 约定：mucosa_circ = 整数 × mucosa_tile 且是 4 的倍数（微细节 / 黏液遮罩贴图绕圈平铺不接缝）；
##       纵向皱襞（mucosa_axis = 1）的 mucosa_circ / fold_period.x 必须是整数（绕一圈的皱襞数）。

const MICRO_TEX := preload("res://assets/organs/mucosa_micro.png")
## 带黏膜的器官 kind（organ_rig._classify_organ 的返回值）；其它（子宫 / 膀胱 / 输卵管 / 卵巢 / 阴道 / 其它）mucosa_on 保持 0。
const KINDS := ["small_intestine", "colon", "stomach", "esophagus"]


static func params(kind: String, classic: bool = false) -> Dictionary:
	match kind:
		"small_intestine":
			# 真实小肠：皱襞 5 → 8 mm、高 1.25 → 0.2 mm、绒毛；经典小肠网格 UV 是贴图图集 → 只出皱襞（micro = 0）
			return {
				"mucosa_mode": 0.0, "mucosa_axis": 0.0,
				"mucosa_len": 1720.0 if classic else 1862.0,
				"mucosa_circ": 35.2, "mucosa_uscale": 1.0, "mucosa_tile": 4.4,
				"mucosa_micro": 0.0 if classic else 0.7,
				"fold_period": Vector2(5.0, 8.0), "fold_height": Vector2(1.25, 0.20), "fold_cover": Vector2(1.0, 0.50),
				"fold_strength": 1.0,
				"mucosa_color": Color(0.90, 0.52, 0.45), "mucosa_wet": 0.9, "mucosa_film": 0.72,
			}
		"colon":
			# 大肠：半月襞 / 结肠袋 ≈ 2.4 cm 一道，直肠端渐低（along → 1）；细小凹坑；比小肠偏黄褐、黏液少一点
			return {
				"mucosa_mode": 0.0, "mucosa_axis": 0.0,
				"mucosa_len": 704.0,
				"mucosa_circ": 79.2, "mucosa_uscale": 1.0, "mucosa_tile": 6.6,
				"mucosa_micro": -0.35,
				"fold_period": Vector2(24.0, 24.0), "fold_height": Vector2(2.0, 0.6), "fold_cover": Vector2(1.0, 0.75),
				"fold_strength": 1.0,
				"mucosa_color": Color(0.87, 0.56, 0.49), "mucosa_wet": 0.75, "mucosa_film": 0.55,
			}
		"stomach":
			# 胃内层（UV.x ≥ 50）：纵向胃皱襞（绕一圈 12 道，胃底 / 胃体高、胃窦低）、胃小凹、很厚的黏液层
			return {
				"mucosa_mode": 1.0, "mucosa_axis": 1.0,
				"mucosa_len": 175.0,
				"mucosa_circ": 105.6, "mucosa_uscale": 0.25, "mucosa_tile": 4.4,
				"mucosa_micro": -0.5,
				"fold_period": Vector2(8.8, 8.8), "fold_height": Vector2(2.6, 0.5), "fold_cover": Vector2(1.0, 0.8),
				"fold_strength": 1.0,
				"mucosa_color": Color(0.84, 0.44, 0.40), "mucosa_wet": 0.9, "mucosa_film": 0.85,
			}
		"esophagus":
			# 食管内层：苍白偏粉、纵褶（绕一圈 8 道）、较干但有黏液
			return {
				"mucosa_mode": 1.0, "mucosa_axis": 1.0,
				"mucosa_len": 345.0,
				"mucosa_circ": 35.2, "mucosa_uscale": 1.0, "mucosa_tile": 4.4,
				"mucosa_micro": 0.2,
				"fold_period": Vector2(4.4, 4.4), "fold_height": Vector2(0.9, 0.9), "fold_cover": Vector2(1.0, 0.85),
				"fold_strength": 1.0,
				"mucosa_color": Color(0.88, 0.62, 0.60), "mucosa_wet": 0.7, "mucosa_film": 0.5,
			}
	return {}


## 把 kind 的黏膜参数写进材质；kind 不在 KINDS 里则关掉（mucosa_on = 0）。返回是否开启。
static func apply(mat: ShaderMaterial, kind: String, classic: bool = false) -> bool:
	if mat == null:
		return false
	var p := params(kind, classic)
	if p.is_empty():
		mat.set_shader_parameter("mucosa_on", 0.0)
		return false
	mat.set_shader_parameter("mucosa_on", 1.0)
	mat.set_shader_parameter("mucosa_tex", MICRO_TEX)
	for k in p:
		mat.set_shader_parameter(k, p[k])
	return true
