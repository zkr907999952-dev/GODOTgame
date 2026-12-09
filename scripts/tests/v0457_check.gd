extends "res://scripts/tests/v0451_check.gd"
## 0.4.57 GB-32.1：肠子/切面纯黑斑。
##   godot --headless --path . -s res://scripts/tests/v0457_check.gd

const LightingRig = preload("res://scripts/lighting_rig.gd")


func _run() -> void:
	await _boot()
	_check_sun_bias()
	_check_organ_shader()
	_check_wall_shader()
	await _enter_bed()
	s = player.call("get_surgery")
	s.call("enter_surgery")
	await _frames(4)
	await _open_wound()
	_check_flap_no_receive()
	_check_organ_cast_off()
	print("v0457: fails=", fails)
	quit(1 if fails > 0 else 0)


func _boot() -> void:
	root.size = Vector2i(640, 480)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(20)
	await _phys(2)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get("HUD")


func _check_sun_bias() -> void:
	var lr: Node = main.get_node_or_null("Lighting")
	if lr == null:
		lr = main.find_child("Lighting", true, false)
	_ok(lr != null, "lighting rig")
	if lr == null:
		return
	var sun := lr.find_child("Sun", true, false) as DirectionalLight3D
	_ok(sun != null and sun.shadow_enabled, "sun exists")
	var mobile: bool = LightingRig.is_mobile_shadow()
	var want_b: float = LightingRig.SUN_BIAS_MOBILE if mobile else LightingRig.SUN_BIAS
	var want_n: float = LightingRig.SUN_NORMAL_BIAS_MOBILE if mobile else LightingRig.SUN_NORMAL_BIAS
	_ok(is_equal_approx(sun.shadow_bias, want_b), "sun bias %s" % str(sun.shadow_bias))
	_ok(is_equal_approx(sun.shadow_normal_bias, want_n), "sun normal bias %s" % str(sun.shadow_normal_bias))
	var key := lr.find_child("Key", true, false) as DirectionalLight3D
	var kb: float = LightingRig.KEY_BIAS_MOBILE if mobile else LightingRig.KEY_BIAS
	var kn: float = LightingRig.KEY_NORMAL_BIAS_MOBILE if mobile else LightingRig.KEY_NORMAL_BIAS
	_ok(key != null and is_equal_approx(key.shadow_bias, kb) and is_equal_approx(key.shadow_normal_bias, kn), "room key bias untouched by sun fix")


func _check_organ_shader() -> void:
	var sh: Shader = load("res://shaders/organ.gdshader")
	_ok(sh != null, "organ shader loads")
	var src := sh.code if sh else ""
	_ok(src.find("n2 > 1e-8") >= 0 or src.find("0.4.57") >= 0, "organ NORMAL sanitize present")
	_ok(src.find("EMISSION = max(EMISSION, c * 0.03)") >= 0, "organ emission floor present")
	_ok(src.find("shadows_disabled") >= 0, "organ still shadows_disabled")


func _check_wall_shader() -> void:
	var sh: Shader = load("res://shaders/surgery_wall.gdshader")
	_ok(sh != null, "wall shader loads")
	var src := sh.code if sh else ""
	_ok(src.find("EMISSION = c * 0.035") >= 0, "wall emission floor present")
	_ok(src.find("shadows_disabled") >= 0, "wall still shadows_disabled")


func _check_flap_no_receive() -> void:
	var mats: Array = s.call("flap_surface_materials") if s.has_method("flap_surface_materials") else []
	_ok(mats.size() >= 1, "flap materials exist after peel (%d)" % mats.size())
	var found := false
	for m in mats:
		if m is StandardMaterial3D:
			found = true
			_ok(bool((m as StandardMaterial3D).disable_receive_shadows), "flap skin disable_receive_shadows")
	if mats.size() >= 1 and not found:
		# single-surface flap may be cut-only shader material
		_ok(mats[0] is ShaderMaterial, "flap cut-only uses shader mat")


func _check_organ_cast_off() -> void:
	var rig: Node = _organ_rig()
	var n_off := 0
	var n_gut := 0
	for mi in rig.get("organ_meshes"):
		var m := mi as MeshInstance3D
		var kind := str(m.get_meta("organ_kind", ""))
		if kind == "small_intestine" or kind == "colon":
			n_gut += 1
			if m.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				n_off += 1
	_ok(n_gut >= 1 and n_off == n_gut, "gut meshes cast_shadow OFF (%d/%d)" % [n_off, n_gut])
