extends SceneTree
## t145u：张嘴时口腔内部（牙齿 + 舌头，PC0002_01_Mouth_0）必须跟着下颌 / 上唇一起动。
## 根因：Mouth_0 的 1536 个顶点 100% 蒙在 C_Dteeth / C_Uteeth / C_Tongroot / C_Tongtip 上，而张嘴只写了唇骨 → 牙齿舌头留在原地。
##   godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0490_mouth_follow_check.gd

var fails := 0
var main: Node
var em: Node
var sk: Skeleton3D
var mouth_mi: MeshInstance3D


func _initialize() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0490: OK   ", m)
	else:
		fails += 1
		push_error("v0490: FAIL " + m)


## 某个网格（蒙皮）当前帧的顶点位置（头骨局部空间，骨架空间长度 × 骨架缩放 = 米），算法同 GPU 蒙皮。
func _skinned(mi: MeshInstance3D) -> PackedVector3Array:
	var arr := mi.mesh.surface_get_arrays(0)
	var V: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var B = arr[Mesh.ARRAY_BONES]
	var W = arr[Mesh.ARRAY_WEIGHTS]
	var skin: Skin = mi.skin
	# 头骨局部空间：与角色 / 骨架的整体运动（待机动画）无关，只剩张嘴引起的变化
	var head_inv := sk.get_bone_global_pose(sk.find_bone("C_Head_a")).affine_inverse()
	var xfs: Array = []
	for bi in skin.get_bind_count():
		var bone_i := sk.find_bone(str(skin.get_bind_name(bi)))
		xfs.append(head_inv * sk.get_bone_global_pose(bone_i) * skin.get_bind_pose(bi))
	var out := PackedVector3Array()
	out.resize(V.size())
	for i in V.size():
		var acc := Vector3.ZERO
		var ws := 0.0
		for j in 4:
			var w: float = W[i * 4 + j]
			if w <= 0.0:
				continue
			acc += (xfs[B[i * 4 + j]] as Transform3D) * V[i] * w
			ws += w
		out[i] = acc / maxf(ws, 1e-6)
	return out


## 顶点按主导骨骼分组。
func _groups(mi: MeshInstance3D) -> Dictionary:
	var arr := mi.mesh.surface_get_arrays(0)
	var B = arr[Mesh.ARRAY_BONES]
	var W = arr[Mesh.ARRAY_WEIGHTS]
	var g := {}
	for i in (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		var best := 0.0
		var bn := ""
		for j in 4:
			var w: float = W[i * 4 + j]
			if w > best:
				best = w
				bn = str(mi.skin.get_bind_name(B[i * 4 + j]))
		var lst: PackedInt32Array = g.get(bn, PackedInt32Array())
		lst.append(i)
		g[bn] = lst
	return g


func _mean_y(P: PackedVector3Array, idx: PackedInt32Array) -> float:
	var a := 0.0
	for i in idx:
		a += P[i].y
	return a / maxf(float(idx.size()), 1.0)


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	var player := main.get_node("Player")
	var organs = player.call("get_organs")
	em = player.call("get_endoscope")
	sk = organs.get("_skel")
	for c in sk.get_children():
		if c is MeshInstance3D and str(c.name).ends_with("Mouth_0"):
			mouth_mi = c
	_ok(sk != null and em != null and mouth_mi != null and mouth_mi.skin != null, "skeleton, endoscope and the oral-cavity mesh (teeth + tongue) exist")
	if mouth_mi == null or em == null:
		_finish()
		return
	var grp := _groups(mouth_mi)
	# 口腔内部确实只由这四根骨骼驱动（回归点：这些骨骼不动 = 牙齿舌头不跟着张嘴）
	for bn in ["C_Dteeth", "C_Uteeth", "C_Tongtip", "C_Tongroot"]:
		_ok(grp.has(bn) and (grp[bn] as PackedInt32Array).size() > 10, "oral mesh has vertices driven by %s (%d)" % [bn, (grp[bn] as PackedInt32Array).size() if grp.has(bn) else 0])
	var rest := _skinned(mouth_mi)
	_ok(bool(em.call("enter", "mouth")), "enter endoscope (mouth)")
	await _frames(3)
	var path = em.get("path")
	em.call("set_depth_now", float(path.get("entry_s")) - 0.04)
	await _frames(4)
	var closed := _skinned(mouth_mi)
	var dmax := 0.0
	for i in rest.size():
		dmax = maxf(dmax, rest[i].distance_to(closed[i]))
	_ok(dmax < 1e-4, "mouth closed: oral mesh at rest (max move %.5f m)" % dmax)
	# 张嘴
	em.call("set_depth_now", float(path.get("entry_s")) + 0.03)
	await _frames(40)
	_ok(float(em.get("mouth_open")) > 0.99, "mouth open with the tube in the mouth")
	var open := _skinned(mouth_mi)
	var dn_t := _mean_y(open, grp["C_Dteeth"]) - _mean_y(rest, grp["C_Dteeth"])
	var up_t := _mean_y(open, grp["C_Uteeth"]) - _mean_y(rest, grp["C_Uteeth"])
	var tip_t := _mean_y(open, grp["C_Tongtip"]) - _mean_y(rest, grp["C_Tongtip"])
	var root_t := _mean_y(open, grp["C_Tongroot"]) - _mean_y(rest, grp["C_Tongroot"])
	var lip := float(em.call("mouth_bone_offset", "C_Dlip"))
	var lipu := float(em.call("mouth_bone_offset", "C_Ulip"))
	print("v0490: lower teeth dy %.4f upper teeth dy %.4f tongue tip dy %.4f root dy %.4f (lower lip %.4f, upper lip %.4f)" % [dn_t, up_t, tip_t, root_t, lip, lipu])
	_ok(dn_t < -0.0105 and absf(-dn_t - lip) < 0.0015, "lower teeth follow the jaw down with the lower lip (%.1f mm vs lip %.1f mm)" % [-dn_t * 1000.0, lip * 1000.0])
	_ok(up_t > 0.0015 and absf(up_t - lipu) < 0.0015, "upper teeth follow the upper lip up (%.1f mm vs lip %.1f mm)" % [up_t * 1000.0, lipu * 1000.0])
	_ok(tip_t < -0.006 and tip_t > dn_t - 1e-4, "tongue tip follows the jaw (%.1f mm)" % [-tip_t * 1000.0])
	_ok(root_t < -0.002 and root_t > tip_t, "tongue root follows less than the tip (%.1f mm)" % [-root_t * 1000.0])
	# 牙齿相对唇的间隙保持不变：下牙与下唇骨同步（不会出现嘴唇下去了牙齿留在原处）
	var gap0 := _mean_y(rest, grp["C_Uteeth"]) - _mean_y(rest, grp["C_Dteeth"])
	var gap1 := _mean_y(open, grp["C_Uteeth"]) - _mean_y(open, grp["C_Dteeth"])
	_ok(gap1 - gap0 > 0.012, "teeth gap widens with the mouth (%.1f → %.1f mm)" % [gap0 * 1000.0, gap1 * 1000.0])
	# 管子穿过牙缝：探头中心线到牙齿网格的最近距离（诊断；管半径 TUBE_R 3.9 mm）
	var head_xf := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("C_Head_a"))
	var s0 := float(path.get("entry_s"))
	var worst := 1e9
	var sc := absf(sk.global_transform.basis.get_scale().y)
	for k in 14:
		var pw: Vector3 = path.call("position_at", s0 + 0.004 * k)
		var pl: Vector3 = head_xf.affine_inverse() * pw
		for bn in ["C_Dteeth", "C_Uteeth"]:
			for i in grp[bn]:
				worst = minf(worst, pl.distance_to(open[i]) * sc)
	print("v0490: closest tube-centre to teeth vertex while open: %.1f mm (TUBE_R %.1f)" % [worst * 1000.0, float(em.get("TUBE_R")) * 1000.0])
	# 合嘴：回到原位
	em.call("set_depth_now", float(path.get("entry_s")) - 0.04)
	await _frames(60)
	var closed2 := _skinned(mouth_mi)
	dmax = 0.0
	for i in rest.size():
		dmax = maxf(dmax, rest[i].distance_to(closed2[i]))
	_ok(float(em.get("mouth_open")) == 0.0 and dmax < 1e-4, "mouth closes: teeth / tongue back at rest (max %.5f m)" % dmax)
	# 退出内窥镜：回到原位
	em.call("set_depth_now", float(path.get("entry_s")) + 0.03)
	await _frames(40)
	em.call("force_off")
	await _frames(3)
	var after := _skinned(mouth_mi)
	dmax = 0.0
	for i in rest.size():
		dmax = maxf(dmax, rest[i].distance_to(after[i]))
	_ok(dmax < 1e-4, "exiting the endoscope with the mouth open restores teeth / tongue (max %.5f m)" % dmax)
	_finish()


func _finish() -> void:
	print("v0490: ", "ALL OK" if fails == 0 else "%d FAIL" % fails)
	quit(1 if fails > 0 else 0)
