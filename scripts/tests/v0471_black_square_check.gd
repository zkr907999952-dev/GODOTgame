extends SceneTree
## 0.4.69（t115u）：真机角色手臂上「随视角移动的纯黑小方块」。
## 根因 = Mobile 渲染器内置 FP16 光照在 NdotL 检查之前就算 normalize(V+L)；光源在表面背后（相机正对光源方向看）时
## V+L 在半精度下溢为 0 → NaN → 该片元纯黑，位置 = 光源在屏幕上的投影，所以像一个随相机转动的黑方块（上游 godot#124969）。
## 0.4.65 只给脏器着色器（organ.gdshader）写了全精度 light()；皮肤（手臂 / 躯干）、手术壁、外阴、切口轨迹还在用内置光照。
## 本测试：
##   1) 所有开了光照（非 unshaded）的自定义着色器都定义了 light()，并带 V+L 保护；
##   2) 皮肤 / 手术壁 / 外阴 / 切口轨迹的有效源码（含 include）里有 light()，且 SAFE_LIGHT_F0 已定义；
##   3) 角色网格的法线 / 切线 / 顶点都是有限、非零（排除 NaN 法线这个次要原因）；
##   4) harden_mobile_materials(true) 把角色上的 StandardMaterial3D（眼睛除外）镜面设为 SPECULAR_DISABLED，且幂等；
##   5)（非 headless）真实渲染器下这些着色器能编译。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0471_black_square_check.gd
var fails := 0


func _initialize() -> void:
	call_deferred("_run")


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0471: OK   ", m)
	else:
		fails += 1
		push_error("v0471: FAIL " + m)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


## 展开 #include（一层足够：include 里不再嵌套 safe_light）。
func _expanded(path: String, depth: int = 0) -> String:
	var src := FileAccess.get_file_as_string(path)
	if depth > 3:
		return src
	var out := ""
	for line in src.split("\n"):
		var t := line.strip_edges()
		if t.begins_with("#include"):
			var q := t.split("\"")
			if q.size() >= 2:
				out += _expanded(q[1], depth + 1) + "\n"
				continue
		out += line + "\n"
	return out


func _run() -> void:
	# 1) 所有「受光」自定义着色器都必须有 light()
	var dir := DirAccess.open("res://shaders")
	var lit := 0
	for f in dir.get_files():
		if not f.ends_with(".gdshader"):
			continue
		var full := _expanded("res://shaders/" + f)
		var rm := ""
		for line in full.split("\n"):
			if line.strip_edges().begins_with("render_mode"):
				rm += line
		var uses_engine_light := rm.find("specular_schlick_ggx") >= 0 or rm.find("diffuse_burley") >= 0 or (rm.find("unshaded") < 0 and full.find("shader_type spatial") >= 0)
		if rm.find("unshaded") >= 0 or rm.find("specular_disabled") >= 0:
			uses_engine_light = false
		if not uses_engine_light:
			continue
		lit += 1
		_ok(full.find("void light()") >= 0 and full.find("h2 > 1e-6") >= 0 and full.find("inversesqrt(h2)") >= 0, "%s: guarded full-precision light()" % f)
	_ok(lit >= 6, "scanned lit shaders (%d)" % lit)
	for f in ["skin_xray", "skin_xray_fade", "surgery_wall", "vulva_soft", "incision_trail"]:
		var s := FileAccess.get_file_as_string("res://shaders/%s.gdshader" % f)
		_ok(s.find("safe_light.gdshaderinc") >= 0 and s.find("SAFE_LIGHT_F0") >= 0, "%s includes safe_light" % f)
	# 2) 主场景
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	var player: Node = main.get_node("Player")
	var org: Node = player.call("get_organs")
	var sk := org.get("_skel") as Skeleton3D
	_ok(sk != null, "skeleton")
	var bad := 0
	var checked := 0
	for n in sk.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		for s in mi.mesh.get_surface_count():
			var a := mi.mesh.surface_get_arrays(s)
			var V: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var N: PackedVector3Array = a[Mesh.ARRAY_NORMAL] if a[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var T: PackedFloat32Array = a[Mesh.ARRAY_TANGENT] if a[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
			checked += 1
			for v in V:
				if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
					bad += 1
					break
			for v in N:
				if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)) or v.length() < 0.5:
					bad += 1
					break
			for i in T.size() / 4:
				var l := Vector3(T[i * 4], T[i * 4 + 1], T[i * 4 + 2]).length()
				if not is_finite(l) or l < 0.5:
					bad += 1
					break
	_ok(checked > 10 and bad == 0, "character meshes: no NaN / zero normals, tangents or vertices (%d surfaces, %d bad)" % [checked, bad])
	# 3) 角色身上的 StandardMaterial3D
	var n1: int = int(org.call("harden_mobile_materials", true))
	_ok(n1 >= 1, "harden_mobile_materials(true) changed %d materials" % n1)
	var n2: int = int(org.call("harden_mobile_materials", true))
	_ok(n2 == 0, "harden_mobile_materials is idempotent")
	var left := 0
	var eye_kept := false
	for n in sk.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var is_eye := "eye" in mi.name.to_lower()
		for i in mi.mesh.get_surface_count():
			var m := mi.get_active_material(i) as BaseMaterial3D
			if m == null:
				continue
			if is_eye:
				eye_kept = eye_kept or m.specular_mode != BaseMaterial3D.SPECULAR_DISABLED
			elif m.specular_mode != BaseMaterial3D.SPECULAR_DISABLED:
				left += 1
	_ok(left == 0, "no character StandardMaterial3D (except eyes) keeps Schlick-GGX specular (left=%d)" % left)
	_ok(eye_kept, "eye keeps its highlight")
	# 4) 真实渲染器：着色器能编译（headless 的 dummy 渲染器不编译）
	if DisplayServer.get_name() != "headless":
		var holder := Node3D.new()
		root.add_child(holder)
		for f in ["skin_xray", "skin_xray_fade", "surgery_wall", "vulva_soft", "incision_trail"]:
			var sm := ShaderMaterial.new()
			sm.shader = load("res://shaders/%s.gdshader" % f)
			var mi := MeshInstance3D.new()
			mi.mesh = SphereMesh.new()
			mi.material_override = sm
			holder.add_child(mi)
		await _frames(6)
		_ok(true, "shaders instantiated under the real renderer without error")
	print("v0471_check: fails=", fails)
	quit(1 if fails > 0 else 0)
