extends SceneTree
## 0.4.54：安卓（Mobile 渲染器）室内皮肤层纹 = 主光阴影痤疮。移动端室内主光 bias / normal bias 加大，桌面不变。
## 0.4.57：室外太阳在移动端同样抬 bias（开腹切面黑斑）；桌面太阳仍为原值。
##   godot --headless --path . -s res://scripts/tests/v0454_check.gd

const LightingRig = preload("res://scripts/lighting_rig.gd")
var fails := 0


func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("v0454: OK   ", msg)
	else:
		fails += 1
		push_error("v0454: FAIL " + msg)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var rig := LightingRig.new()
	root.add_child(rig)
	await process_frame
	var key := rig.find_child("Key", true, false) as DirectionalLight3D
	var sun := rig.find_child("Sun", true, false) as DirectionalLight3D
	_ok(key != null and key.shadow_enabled, "room key light casts shadows")
	_ok(sun != null and sun.shadow_enabled, "city sun casts shadows")
	var mobile: bool = LightingRig.is_mobile_shadow()
	var want_b: float = LightingRig.KEY_BIAS_MOBILE if mobile else LightingRig.KEY_BIAS
	var want_n: float = LightingRig.KEY_NORMAL_BIAS_MOBILE if mobile else LightingRig.KEY_NORMAL_BIAS
	_ok(is_equal_approx(key.shadow_bias, want_b) and is_equal_approx(key.shadow_normal_bias, want_n), "key bias follows platform (mobile=%s)" % str(mobile))
	_ok(LightingRig.KEY_NORMAL_BIAS_MOBILE >= 2.0 and LightingRig.KEY_NORMAL_BIAS_MOBILE > LightingRig.KEY_NORMAL_BIAS, "mobile normal bias raised against shadow acne")
	_ok(is_equal_approx(LightingRig.KEY_BIAS, 0.02) and is_equal_approx(LightingRig.KEY_NORMAL_BIAS, 0.6), "desktop values unchanged")
	var sun_b: float = LightingRig.SUN_BIAS_MOBILE if mobile else LightingRig.SUN_BIAS
	var sun_n: float = LightingRig.SUN_NORMAL_BIAS_MOBILE if mobile else LightingRig.SUN_NORMAL_BIAS
	_ok(is_equal_approx(sun.shadow_bias, sun_b) and is_equal_approx(sun.shadow_normal_bias, sun_n), "sun bias follows platform (mobile=%s)" % str(mobile))
	_ok(is_equal_approx(LightingRig.SUN_BIAS, 0.03) and is_equal_approx(LightingRig.SUN_NORMAL_BIAS, 1.0), "desktop sun values unchanged")
	_ok(LightingRig.SUN_NORMAL_BIAS_MOBILE >= 2.0 and LightingRig.SUN_NORMAL_BIAS_MOBILE > LightingRig.SUN_NORMAL_BIAS, "mobile sun normal bias raised")
	_ok(key.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS and not key.shadow_blur < 1.0, "key shadow splits / blur unchanged (no extra cost)")
	print("v0454: fails=", fails)
	quit(1 if fails > 0 else 0)
