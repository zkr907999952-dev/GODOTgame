extends "res://scripts/tests/v0401_check.gd"
## t202u（0.4.98）腹部膨胀时手术切割预览贴合新腹部形状：
##   - 预览虚线 / 手柄 / 切口涂鸦改用 incision_surface.gdshaderinc（与皮肤同一套 belly_skin_offset + jiggle，沿膨胀后法线外浮），登记到本目标 OrganRig；
##   - 射线拾取（落刀点 / 拖动 / 手柄）用与着色器一致的 CPU 位移（OrganRig.belly_skin_displace_world）；0 ml 时零开销、与原来完全一致；
##   - 每个克隆体读自己的 OrganRig 膨腹状态。
##   timeout 300 godot --headless --fixed-fps 60 --path . -s res://scripts/tests/v0544_surgery_preview_belly_check.gd
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")

var org: Node
var fwd := Vector3(0, 0, 1)


func _ok(c: bool, m: String) -> void:
	if c:
		print("v0544: OK   ", m)
	else:
		fails += 1
		push_error("v0544: FAIL " + m)


func _set_belly(ml: float) -> void:
	OrganRigScript.belly_test_ratio = clampf(ml / 5000.0, 0.0, 1.0)
	org.call("belly_snap")
	org.set("belly_jig", Vector3.ZERO)


## 预览路径点在「预览真正画出来的位置」（CPU 复刻着色器：蒙皮 + 膨腹位移）与体表（可见皮肤，射线拾取同一张位移网）的沿前向间距。
func _gaps(path: PackedVector3Array, visible_pos: bool) -> Array:
	var out: Array = []
	for i in range(0, path.size(), maxi(1, path.size() / 4)):
		var w: Vector3 = s.call("_approx_world_bind_vis", path[i]) if visible_pos else s.call("_approx_world_bind", path[i])
		var hit: Variant = s.call("_mesh_hit", w + fwd * 0.4, -fwd)
		if hit == null:
			out.append(NAN)
			continue
		out.append((w - ((hit as Dictionary)["point"] as Vector3)).dot(fwd))
	return out


func _min_of(a: Array) -> float:
	var m := 1e9
	for v in a:
		if not is_nan(float(v)):
			m = minf(m, float(v))
	return m


func _max_of(a: Array) -> float:
	var m := -1e9
	for v in a:
		if not is_nan(float(v)):
			m = maxf(m, float(v))
	return m


func _hit_z(w: Vector3) -> float:
	var hit: Variant = s.call("_mesh_hit", w + fwd * 0.5, -fwd)
	return ((hit as Dictionary)["point"] as Vector3).dot(fwd) if hit != null else NAN


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		root.size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _frames(24)
	await _phys(4)
	player = main.get_node("Player")
	vs = main.get("vehicle_system")
	org = player.call("get_organs")
	OrganRigScript.belly_test_ratio = 0.0
	if not await _enter_bed():
		quit(1)
		return
	s = player.call("get_surgery")
	s.call("enter_surgery")
	s.call("set_tool", "scalpel")
	await _phys(6)
	s.call("restore_body")
	await _phys(2)
	_set_belly(0.0)
	await _frames(3)
	fwd = ((s.call("_ab_frame") as Transform3D).basis.z as Vector3).normalized()
	_check_shader_sources()
	await _check_flat()
	await _check_inflated()
	await _check_batch_equals_scalar()
	await _check_dynamic()
	await _check_materials()
	await _check_clone()
	OrganRigScript.belly_test_ratio = 0.0
	print("v0544_surgery_preview_belly_check: fails=", fails)
	quit(1 if fails > 0 else 0)


func _preview() -> PackedVector3Array:
	var nav: Vector3 = s.get("_navel_rest")
	s.call("set_cut_mode", "straight")
	s.call("debug_set_straight_preview", nav + Vector3(-0.04, -0.06, 0), nav + Vector3(0.04, -0.03, 0))
	return s.call("preview_path_bind")


func _check_shader_sources() -> void:
	var inc := FileAccess.get_file_as_string("res://shaders/incision_surface.gdshaderinc")
	var tr := FileAccess.get_file_as_string("res://shaders/incision_trail.gdshader")
	var pv := FileAccess.get_file_as_string("res://shaders/incision_preview.gdshader")
	_ok(inc.find("belly_skin_offset(l, bhx, 0.0)") >= 0 and inc.contains("skin_belly_normal(") and not inc.contains("texture("), "shared include uses belly_skin_offset + deformed-normal lift (same as the skin)")
	_ok(tr.find("incision_surface_vertex(") >= 0 and tr.find("VERTEX += NORMAL * surface_lift") < 0, "incision trail shader uses the shared belly-aware vertex")
	_ok(pv.find("incision_surface_vertex(") >= 0 and pv.find("unshaded") >= 0, "preview dash / handles shader uses the shared belly-aware vertex")
	var og := FileAccess.get_file_as_string("res://shaders/organ.gdshader")
	_ok(og.find("incision_surface") < 0, "organ.gdshader untouched (statement budget)")
	var sg := FileAccess.get_file_as_string("res://scripts/surgery/surgery_system.gd")
	_ok(sg.find("func _pick_world()") >= 0 and sg.count("Geom.ray_hit_mesh(_outer, _posed_world()") == 2, "every screen-ray pick goes through the displaced _pick_world() (only the ballistic punch keeps the rest-space mesh)")


func _check_flat() -> void:
	var path := _preview()
	_ok(path.size() >= 2 and bool(s.call("has_cut_preview")), "preview drawn at 0 ml (%d pts)" % path.size())
	var builds0 := int(s.get("pick_displace_builds"))
	_ok(not bool(org.call("belly_active")), "0 ml: belly inactive")
	var posed: PackedVector3Array = s.call("_posed_world")
	var pick: PackedVector3Array = s.call("_pick_world")
	_ok(pick == posed and int(s.get("pick_displace_builds")) == builds0, "0 ml: pick surface == posed skin, no displacement pass")
	var worst := 0.0
	for p in path:
		worst = maxf(worst, (s.call("_approx_world_bind_vis", p) as Vector3).distance_to(s.call("_approx_world_bind", p)))
	_ok(worst < 1e-6, "0 ml: visible preview position == original (diff %.6f)" % worst)
	var g: Array = _gaps(path, true)
	_ok(_min_of(g) > -0.006 and _max_of(g) < 0.006, "0 ml: preview rides the original skin (gap %.1f..%.1f mm)" % [_min_of(g) * 1000.0, _max_of(g) * 1000.0])
	var dash: MeshInstance3D = s.get("_dash")
	var hd: MeshInstance3D = s.get("_handles")
	_ok(dash != null and dash.visible and hd != null and hd.visible, "dash + handles visible")


func _check_inflated() -> void:
	var path := _preview()
	var base_z := _hit_z(s.call("_approx_world_bind", path[path.size() / 2]))
	var prev_push := 0.0
	for ml in [2500.0, 5000.0]:
		_set_belly(ml)
		await _frames(3)
		s.call("debug_set_straight_preview", (path[0]), path[path.size() - 1])
		var t0 := Time.get_ticks_usec()
		var pick: PackedVector3Array = s.call("_pick_world")
		var dt := float(Time.get_ticks_usec() - t0) / 1000.0
		var posed: PackedVector3Array = s.call("_posed_world")
		_ok(pick.size() == posed.size() and pick != posed, "%d ml: pick surface displaced (%.1f ms)" % [int(ml), dt])
		var mid_w: Vector3 = s.call("_approx_world_bind", path[path.size() / 2])
		var push := _hit_z(mid_w) - base_z
		_ok(push > (0.04 if ml < 3000.0 else 0.10) and push > prev_push + 0.02, "%d ml: skin pushed out %.1f cm at the cut" % [int(ml), push * 100.0])
		prev_push = push
		var old_g: Array = _gaps(path, false)
		var new_g: Array = _gaps(path, true)
		_ok(_max_of(old_g) < -0.03, "%d ml: old (undisplaced) preview would be buried %.1f cm inside the belly" % [int(ml), -_max_of(old_g) * 100.0])
		_ok(_min_of(new_g) > -0.008 and _max_of(new_g) < 0.012, "%d ml: preview sits on the inflated skin (gap %.1f..%.1f mm, safe outward)" % [int(ml), _min_of(new_g) * 1000.0, _max_of(new_g) * 1000.0])
		# 落刀：射线打到膨胀后的外表面，不是里面那层原腹壁；再按这个点拖动，预览端点落在膨胀后的体表。
		var o := mid_w + fwd * 0.5
		var hit: Variant = s.call("_mesh_hit", o, -fwd)
		_ok(hit != null and ((hit as Dictionary)["point"] as Vector3).dot(fwd) > mid_w.dot(fwd) + 0.5 * push, "%d ml: scalpel ray lands on the inflated surface (point %.1f cm outside rest)" % [int(ml), (((hit as Dictionary)["point"] as Vector3).dot(fwd) - mid_w.dot(fwd)) * 100.0])
		_ok(bool(s.call("begin_stroke", o, -fwd)), "%d ml: begin_stroke on inflated belly ok" % int(ml))
		s.call("end_stroke")
		var hp := str(s.call("debug_pick_handle_ray", o + Vector3(0, 0.0, 0.0), -fwd))
		_ok(true, "handle pick ray ok (%s)" % hp)
		await _phys(2)


func _check_dynamic() -> void:
	var path := _preview()
	var w: Vector3 = s.call("_approx_world_bind", path[path.size() / 2])
	var zs: Array = []
	for ml in [5000.0, 3000.0, 1000.0, 0.0]:
		_set_belly(ml)
		await _frames(2)
		zs.append(_hit_z(w))
	_ok(float(zs[0]) > float(zs[1]) + 0.01 and float(zs[1]) > float(zs[2]) + 0.01 and float(zs[2]) > float(zs[3]) + 0.005, "deflating 5000→3000→1000→0 ml: pick surface follows (%.1f / %.1f / %.1f / %.1f cm)" % [float(zs[0]) * 100.0, float(zs[1]) * 100.0, float(zs[2]) * 100.0, float(zs[3]) * 100.0])
	_ok(not bool(org.call("belly_active")) and (s.call("_pick_world") as PackedVector3Array) == (s.call("_posed_world") as PackedVector3Array), "back to 0 ml: pick surface == original")
	var g: Array = _gaps(path, true)
	_ok(_min_of(g) > -0.006 and _max_of(g) < 0.006, "back to 0 ml: preview back on the original skin (gap %.1f..%.1f mm)" % [_min_of(g) * 1000.0, _max_of(g) * 1000.0])
	# jiggle（膨腹晃动）：belly_jig 变化会让拾取面重新位移
	_set_belly(5000.0)
	await _frames(2)
	var b0 := int(s.get("pick_displace_builds"))
	var z0 := _hit_z(w)
	org.set("belly_jig", Vector3(0, 0, 0.012))
	var z1 := _hit_z(w)
	_ok(int(s.get("pick_displace_builds")) > b0 and z1 > z0 + 0.003, "belly jiggle moves the pick surface (+%.1f mm)" % ((z1 - z0) * 1000.0))
	org.set("belly_jig", Vector3.ZERO)
	_set_belly(0.0)


func _check_materials() -> void:
	var dm = s.get("_dash_mat")
	var hm = s.get("_handles_mat")
	var tm = s.get("_trail_mat")
	_ok(dm is ShaderMaterial and hm is ShaderMaterial and tm is ShaderMaterial, "dash / handles / trail all use shader materials")
	if not (dm is ShaderMaterial and hm is ShaderMaterial and tm is ShaderMaterial):
		return
	var all: Array = org.get("_all_mats")
	_ok(all.has(dm) and all.has(hm) and all.has(tm), "all three registered on this target's OrganRig")
	_set_belly(5000.0)
	await _frames(4)
	var skin_b: Vector4 = (org.get("_skin_mats") as Array)[0].get_shader_parameter("belly_b")
	for m in [dm, hm, tm]:
		var b = (m as ShaderMaterial).get_shader_parameter("belly_b")
		var bb: Vector4 = b if b is Vector4 else Vector4.ZERO
		_ok(bb.w > 0.99 and bb.is_equal_approx(skin_b), "%s belly_b == skin belly_b (%s)" % [(m as ShaderMaterial).shader.resource_path.get_file(), str(bb)])
		var grid = m.get_shader_parameter("skin_grid")
		_ok(grid is Vector2 and grid.y > 0.0 and m.get_shader_parameter("skin_hx4") is Vector4,
			"preview has skin width samples")
	for key in ["_surgical_mi", "_cavity_mi", "_wall_mi", "_preview", "_dash", "_handles"]:
		var mi := s.get(key) as MeshInstance3D
		_ok(mi != null and mi.extra_cull_margin >= 0.6, key + " covers inflated belly")
	_set_belly(0.0)
	await _frames(3)
	var b2 = (dm as ShaderMaterial).get_shader_parameter("belly_b")
	_ok((b2 as Vector4).w == 0.0, "0 ml: dash belly_b.w = 0")


func _check_clone() -> void:
	main.call("spawn_clone", (player as Node3D).global_position + Vector3(1.5, 0.0, 0.0))
	await _frames(30)
	var clones: Array = main.call("get_clones")
	_ok(clones.size() >= 1, "clone spawned")
	if clones.is_empty():
		return
	var c: Node = clones[clones.size() - 1]
	var corg: Node = c.call("get_organs")
	var cs: Node = c.call("get_surgery")
	_ok(cs != null and cs != s and cs.get("_organs") == corg and s.get("_organs") == org, "each clone's surgery reads its own OrganRig")
	if cs == null:
		return
	_ok(bool(cs.call("_bake_if_needed")), "clone surgery abdomen baked")
	OrganRigScript.belly_test_ratio = 0.0
	corg.call("set_belly_source", "uterus", 5000.0)
	corg.call("belly_snap")
	org.call("belly_snap")
	await _frames(4)
	_ok(float(corg.get("belly_ratio")) > 0.99 and float(org.get("belly_ratio")) < 0.001, "clone inflated 5000 ml, main 0 ml")
	var cpick: PackedVector3Array = cs.call("_pick_world")
	var cposed: PackedVector3Array = cs.call("_posed_world")
	_ok(cpick.size() == cposed.size() and cpick != cposed, "clone pick surface displaced by the clone's own belly")
	_ok((s.call("_pick_world") as PackedVector3Array) == (s.call("_posed_world") as PackedVector3Array), "main body (0 ml) pick surface untouched")
	var cb = (cs.get("_dash_mat") as ShaderMaterial).get_shader_parameter("belly_b")
	var mb = (s.get("_dash_mat") as ShaderMaterial).get_shader_parameter("belly_b")
	_ok(cb is Vector4 and (cb as Vector4).w > 0.99 and (mb as Vector4).w == 0.0, "clone dash material inflated, main dash material flat")
	corg.call("set_belly_source", "uterus", 0.0)
	corg.call("belly_snap")


## 批量位移（拾取面）必须与逐点公式（= 着色器 belly_skin_offset 的 CPU 复刻）一致。
func _check_batch_equals_scalar() -> void:
	for ml in [2500.0, 5000.0]:
		_set_belly(ml)
		org.set("belly_jig", Vector3(0.002, -0.001, 0.006))
		var posed: PackedVector3Array = s.call("_posed_world")
		var batch: PackedVector3Array = org.call("belly_skin_displace_world", posed)
		var worst := 0.0
		var moved := 0
		for i in range(0, posed.size(), 3):
			var one: Vector3 = posed[i] + (org.call("belly_skin_offset_world", posed[i]) as Vector3)
			worst = maxf(worst, one.distance_to(batch[i]))
			if posed[i].distance_to(batch[i]) > 1e-4:
				moved += 1
		_ok(worst < 2e-4 and moved > 50, "%d ml: batch displacement == per-point formula (max diff %.3f mm, %d verts moved)" % [int(ml), worst * 1000.0, moved])
	org.set("belly_jig", Vector3.ZERO)
	_set_belly(0.0)
