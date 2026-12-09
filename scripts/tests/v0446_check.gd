extends "res://scripts/tests/v0452_check.gd"
## 0.4.46 / 0.4.47 自检：重建肠管连续 + along 与路线一致（手术拉肠按 along 隐藏仍沿肠走）、
## 中心路线（顺序 / 步长 / 居中 / 接肛门）、透视显示开关、路线不重建网格、肛门撑开与弹性回缩、阴道球杆不受影响。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0446_check.gd

const ANUS_END := Vector3(0.0005, 0.9045, -0.002)
const GutRouteScript := preload("res://scripts/organs/gut_route.gd")


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	hud = main.get_node("HUD")
	if not await _enter_bed():
		print("v0446_check: fails=", fails)
		quit(1)
		return
	var org: Node = player.call("get_organs")
	_check_route_data(org)
	await _check_route_display(org)
	await _check_anus(org)
	print("v0446_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _mesh_samples(org: Node, kind: String) -> Array:
	var P := PackedVector3Array()
	var A := PackedFloat32Array()
	for mi in org.call("viscera_meshes", kind):
		var arr: Array = (mi as MeshInstance3D).mesh.surface_get_arrays(0)
		var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var C: PackedFloat32Array = arr[Mesh.ARRAY_CUSTOM0]
		for i in range(0, V.size(), 3):
			P.append(V[i])
			A.append(C[i * 4])
	return [P, A]


func _check_route_data(org: Node) -> void:
	var gr = org.call("gut_route")
	_ok(gr != null and gr.ok, "gut route loaded")
	if gr == null or not gr.ok:
		return
	var n: int = gr.node_count()
	var L: float = gr.length()
	var smax := 0.0
	var smin := 1.0
	for i in n - 1:
		var d: float = gr.P[i].distance_to(gr.P[i + 1])
		smax = maxf(smax, d)
		smin = minf(smin, d)
	print("v0446 route n=%d len=%.3f m step %.2f..%.2f mm segs=%s" % [n, L, smin * 1000.0, smax * 1000.0, str(gr.segment_names())])
	_ok(L > 1.5 and L < 4.0, "route length plausible (%.2f m)" % L)
	_ok(smax < 0.008 and smin > 0.0005, "route steps even, no jumps (%.2f..%.2f mm)" % [smin * 1000.0, smax * 1000.0])
	_ok(gr.segment_names() == GutRouteScript.SEG_ORDER, "route segments in anatomical order")
	_ok(gr.P[n - 1].distance_to(ANUS_END) < 0.003, "route ends at the (unchanged) anus attachment")
	# 居中 + along 一致：每 8 个节点，找本段肠管最近顶点（静止空间）
	var worst_c := 0.0
	var worst_a := 0.0
	var bad := 0
	var tot := 0
	for kind in ["small_intestine", "colon"]:
		var ms := _mesh_samples(org, kind)
		var P: PackedVector3Array = ms[0]
		var A: PackedFloat32Array = ms[1]
		var amin := 1.0
		var amax := 0.0
		var mono := true
		var last_a := -1.0
		for i in n:
			if gr.K[i] != kind:
				continue
			if gr.A[i] < last_a - 1e-4:
				mono = false
			last_a = gr.A[i]
			if i % 8 != 0:
				continue
			var bd := 1e9
			var ba := 0.0
			for j in P.size():
				var d2 := P[j].distance_squared_to(gr.P[i])
				if d2 < bd:
					bd = d2
					ba = A[j]
			var ratio := sqrt(bd) / maxf(gr.R[i], 1e-4)
			tot += 1
			if ratio < 0.55:
				bad += 1
			worst_c = maxf(worst_c, absf(1.0 - ratio))
			worst_a = maxf(worst_a, absf(ba - gr.A[i]))
		_ok(mono, "%s route along increases monotonically" % kind)
	print("v0446 route centre: nearest-wall/r off-centre nodes=%d/%d, along mismatch max=%.3f" % [bad, tot, worst_a])
	_ok(float(bad) / float(maxi(tot, 1)) < 0.08, "route runs through the lumen centre (%d/%d nodes near a wall)" % [bad, tot])
	# 0.4.47：小肠加粗（半径中位数 ≈ 9.5 mm，原 4.8 mm），腹腔不再显空
	var rs: Array = []
	for i in n:
		if gr.K[i] == "small_intestine":
			rs.append(gr.R[i])
	rs.sort()
	var rmed: float = float(rs[rs.size() / 2]) if not rs.is_empty() else 0.0
	_ok(rmed > 0.0055 and rmed < 0.0105, "small intestine route radius thin but not hair-like (median %.1f mm)" % (rmed * 1000.0))
	# 手术拉肠按 along 区间隐藏体内肠管：along 必须就是沿肠子的位置，隐藏才是一段连续肠管
	_ok(worst_a < 0.04, "mesh along matches route position (hide windows follow the gut, max Δ=%.3f)" % worst_a)
	var plen_c := float(org.call("gut_path_length", "colon"))
	var plen_s := float(org.call("gut_path_length", "small_intestine"))
	_ok(plen_c > 0.4 and plen_s > 0.6, "gut path lengths for pull-out (colon %.2f, SI %.2f)" % [plen_c, plen_s])
	var smp: Dictionary = gr.sample(L * 0.5)
	_ok(smp.has("pos") and smp.has("tangent") and str(smp.get("seg", "")) != "", "sample(s) returns pos / tangent / segment")


func _check_route_display(org: Node) -> void:
	var gr = org.call("gut_route")
	if gr == null or not gr.ok:
		return
	org.call("set_xray_enabled", true)
	org.call("set_xray_amount", 0.6)
	org.call("set_gut_route_enabled", true)
	await _frames(3)
	_ok(gr.is_shown(), "route shown in x-ray by default")
	var ids := []
	for mi in gr.display_meshes():
		ids.append((mi as MeshInstance3D).mesh.get_instance_id())
	await _frames(30)
	var same := true
	var k := 0
	for mi2 in gr.display_meshes():
		same = same and (mi2 as MeshInstance3D).mesh.get_instance_id() == ids[k]
		k += 1
	_ok(same, "route display mesh is not rebuilt per frame")
	# 跟随：路线材质与肠壁材质的位移 uniform 同值（蠕动时钟 / gut_eat）
	var src: MeshInstance3D = org.call("viscera_meshes", "small_intestine")[0]
	var rm: MeshInstance3D = gr.display_meshes()[0]
	var a = (src.material_override as ShaderMaterial).get_shader_parameter("peri_clock")
	var b = (rm.material_override as ShaderMaterial).get_shader_parameter("peri_clock")
	_ok(a is Vector3 and b is Vector3 and (a as Vector3).distance_to(b) < 0.05, "route shares the gut deformation uniforms (peristalsis)")
	org.call("set_gut_route_enabled", false)
	await _frames(2)
	_ok(not gr.is_shown(), "route toggle hides the route")
	org.call("set_gut_route_enabled", true)
	org.call("set_xray_enabled", false)
	await _frames(2)
	_ok(not gr.is_shown(), "route hidden when x-ray is off")
	org.call("set_xray_enabled", true)
	await _frames(2)


func _check_anus(org: Node) -> void:
	var vm: Node = player.call("get_vagina_mode")
	player.call("set_play_mode", 0)
	vm.call("enter")
	await _frames(2)
	vm.call("set_tool", "anal_ball")
	await _frames(3)
	var ctl: Node = vm.call("tool_controller")
	_ok(ctl != null and ctl.has_method("set_depth"), "anal ball tool active")
	if ctl == null:
		return
	ctl.call("set_diameter", 0.03)
	ctl.call("set_depth", 0.004)
	await _phys(10)
	var op := float(org.call("anus_open_radius"))
	var colon: MeshInstance3D = org.call("viscera_meshes", "colon")[0]
	var ap = (colon.material_override as ShaderMaterial).get_shader_parameter("anus_p")
	print("v0446 anus open=%.1f mm anus_p=%s" % [op * 1000.0, str(ap)])
	_ok(op > 0.012, "anus opens around the ball passing the sphincter (%.1f mm)" % (op * 1000.0))
	_ok(ap is Vector4 and (ap as Vector4).x > 0.9, "rectum material carries the anus dilation")
	var vag: MeshInstance3D = org.call("viscera_meshes", "vagina")[0]
	var vd = (vag.material_override as ShaderMaterial).get_shader_parameter("dilate_p")
	_ok(not (vd is Vector4) or (vd as Vector4).x < 0.001, "anal tool leaves the vagina dilation off")
	ctl.call("set_depth", 0.04)
	await _phys(40)
	var op2 := float(org.call("anus_open_radius"))
	_ok(op2 < op - 0.004 and op2 > 0.003, "after the ball passes the anus closes onto the shaft (%.1f mm)" % (op2 * 1000.0))
	ctl.call("set_depth", -0.03)
	var mn := 1.0
	for i in 60:
		await _phys(1)
		mn = minf(mn, float(org.call("anus_open_radius")))
	_ok(mn < 0.001, "anus recoils elastically after the ball leaves (%.2f mm)" % (mn * 1000.0))
	vm.call("set_tool", "ball_rod")
	await _frames(3)
	var bc: Node = vm.call("tool_controller")
	_ok(bc != null and str(bc.name) == "Tool_ball_rod" and bc.has_method("set_tilt_angles"), "vagina ball rod still selectable after the anal tool")
	_ok(float(org.get("anus_mix")) < 0.001, "switching tools clears the anal insertion")
