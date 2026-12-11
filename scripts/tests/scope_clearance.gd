extends RefCounted
## t132u：内窥镜净空检测（CPU 复刻着色器里和内窥镜有关的形变，给 v0478 用）。
## 位置 = 蒙皮 + 实例变换后的静止顶点（OrganRig._posed_organ_world_step）+ 按材质当前 uniform 复刻：
##   肠管：scope_tube_push（CUSTOM0 along / rad）→ scope_line_offset → scope_sphere_offset
##   宫体 / 宫腔 / 输卵管 / 卵巢（rigid）：uterus_ball_offset → scope_sphere_offset → scope_line_offset ×2 → scope_sphere_offset
##   阴道：OrganRig.deform_offset_world(p, "vagina")（通道扩张 / 宫颈连接等，同着色器顺序）
## 没复刻的小项：蠕动（向内 ≤ 半径 × 0.3，在 scope_tube_push 之前，不影响净空）、宫体颤动（≈ 1 mm）、腹壁跟随（静止 = 0）。

const SCOPE_LINE_N := 12
static var rigid_line_passes := 2   # 同 organ_vertex.gdshaderinc rigid 分支：折线推两遍


static func _u(mat: ShaderMaterial, name: String, def):
	var v = mat.get_shader_parameter(name)
	return def if v == null else v


static func smooth_push(r: float, n: float, w: float) -> float:
	if r >= n + w:
		return 0.0
	if r <= n - w:
		return n - r
	var t := n + w - r
	return t * t / (4.0 * w)


static func _sphere(p: Vector3, sph: Vector4, sphd: Vector4, wall: float) -> Vector3:
	var R := sph.w
	if R <= 1e-5:
		return Vector3.ZERO
	R += wall
	var v := p - Vector3(sph.x, sph.y, sph.z)
	var d := v.length()
	var soft := maxf(sphd.w, 0.002)
	if d >= R + soft or d < 1e-6:
		return Vector3.ZERO
	return v / d * smooth_push(d, R, soft)


static func _line(p: Vector3, line: PackedVector4Array, wall: float) -> Vector3:
	if line.size() < 2 or line[0].w <= 0.0:
		return Vector3.ZERO
	var best := 1e9
	var dir := Vector3.ZERO
	var need := 0.0
	for i in mini(line.size(), SCOPE_LINE_N) - 1:
		var a := line[i]
		var b := line[i + 1]
		if a.w <= 0.0 or b.w <= 0.0:
			continue
		var A := Vector3(a.x, a.y, a.z)
		var ab := Vector3(b.x, b.y, b.z) - A
		var t := clampf((p - A).dot(ab) / maxf(ab.dot(ab), 1e-10), 0.0, 1.0)
		var d := p - (A + ab * t)
		var dl := d.length()
		if dl < best:
			best = dl
			dir = d
			need = lerpf(a.w, b.w, t)
	if need <= 0.0 or best < 1e-6:
		return Vector3.ZERO
	need += wall
	if best >= need + 0.003:
		return Vector3.ZERO
	return dir / best * smooth_push(best, need, 0.003)


static func _uball(p: Vector3, mat: ShaderMaterial, dil_o: Vector4) -> Vector3:
	var ub: Vector4 = _u(mat, "uter_ball", Vector4.ZERO)
	var up: Vector4 = _u(mat, "uter_ball_p", Vector4.ZERO)
	var R := ub.w
	if R <= 1e-6 or up.x <= 0.001:
		return Vector3.ZERO
	var wall := maxf(up.y, 0.0)
	var cap := up.z
	var shaft := maxf(up.w, 0.0)
	var c := Vector3(ub.x, ub.y, ub.z)
	var ax: Vector3 = _u(mat, "uterus_ball_axis", Vector3.ZERO)
	var d: Vector3
	var need := R
	if ax.length() > 1e-5 and shaft > 1e-5:
		ax = ax.normalized()
		var slen := maxf(dil_o.w, 0.0) + R
		var b := c - ax * slen
		var ab := b - c
		var t := clampf((p - c).dot(ab) / maxf(ab.dot(ab), 1e-8), 0.0, 1.0)
		d = p - (c + ab * t)
		var kball := 1.0 - smoothstep(0.0, maxf(R, 0.010), t * slen)
		need = lerpf(shaft, R, kball)
	else:
		d = p - c
	if cap > 1e-5:
		need = minf(need, cap)
	need += wall
	var dist := d.length()
	if dist < 1e-6:
		return Vector3.ZERO
	var push := smooth_push(dist, need, 0.014)
	return d / dist * push * up.x if push > 0.0 else Vector3.ZERO


## 一个脏器网格的形变后世界坐标（全部顶点，顺序同网格数组）。
static func deformed_world(organs: Node, mi: MeshInstance3D) -> PackedVector3Array:
	var base: PackedVector3Array = organs.call("_posed_organ_world_step", mi, true, 1)
	var mat := mi.material_override as ShaderMaterial
	if mat == null:
		return base
	var kind := str(mi.get_meta("organ_kind", ""))
	var fr: Transform3D = organs.get("_frame")
	var fi := fr.affine_inverse()
	var out := PackedVector3Array()
	out.resize(base.size())
	var is_gut := bool(_u(mat, "is_gut", false))
	var sph: Vector4 = _u(mat, "scope_sph", Vector4.ZERO)
	var sphd: Vector4 = _u(mat, "scope_sph_d", Vector4.ZERO)
	var line: PackedVector4Array = _u(mat, "scope_line", PackedVector4Array())
	var wall := float(_u(mat, "scope_wall", 0.0))
	if is_gut:
		var tube: Vector4 = _u(mat, "scope_tube", Vector4.ZERO)
		var c0 := PackedFloat32Array()
		if tube.w > 0.5:
			var arr: Array = mi.mesh.surface_get_arrays(0)
			if arr[Mesh.ARRAY_CUSTOM0] != null:
				c0 = arr[Mesh.ARRAY_CUSTOM0]
		var bas := mi.global_transform.basis
		for i in base.size():
			var w := base[i]
			if c0.size() >= (i + 1) * 4 and absf(tube.y) > 1e-6:
				var dm := (c0[i * 4] - tube.x) / tube.y
				var k := smoothstep(-0.012, 0.0, dm)
				var rad := Vector3(c0[i * 4 + 1], c0[i * 4 + 2], c0[i * 4 + 3])
				var rl := rad.length()
				if k > 0.0 and rl > 1e-5:
					w += bas * (rad / rl) * (smooth_push(rl, tube.z, 0.003) * k)
			var l := fi * w
			var off := Vector3.ZERO
			off += _line(l + off, line, 0.0)
			off += _sphere(l + off, sph, sphd, 0.0)
			out[i] = fr * (l + off)
		return out
	if kind == "vagina":
		for i in base.size():
			out[i] = base[i] + organs.call("deform_offset_world", base[i], "vagina")
		return out
	if kind in ["uterus", "uterus_cavity", "tube", "ovary"]:
		var is_ut := bool(_u(mat, "is_uterus", false))
		var dil_o: Vector4 = organs.get("_dilate_o")
		for i in base.size():
			var l := fi * base[i]
			var off := Vector3.ZERO
			if is_ut:
				off += organs.call("cervix_canal_offset_at", l)   # t170u：同着色器（宫体 / 宫腔也开宫颈口小通道）
				off += _uball(l + off, mat, dil_o)
			off += _sphere(l + off, sph, sphd, wall)
			if line.size() >= 2 and line[0].w > 0.0:
				var wall_os := wall * (1.0 - float(organs.call("scope_os_w_at", l)))   # t170u：同着色器
				for _k in rigid_line_passes:
					off += _line(l + off, line, wall_os)
				off += _sphere(l + off, sph, sphd, wall)
			out[i] = fr * (l + off)
		return out
	return base


static func _tri_dist(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var q := Geometry3D.get_closest_point_to_segment(p, a, b)
	var best := p.distance_to(q)
	best = minf(best, p.distance_to(Geometry3D.get_closest_point_to_segment(p, b, c)))
	best = minf(best, p.distance_to(Geometry3D.get_closest_point_to_segment(p, c, a)))
	var n := (b - a).cross(c - a)
	var nl := n.length()
	if nl < 1e-12:
		return best
	n /= nl
	var dp := (p - a).dot(n)
	var pp := p - n * dp
	# 重心坐标判断投影是否在三角形内
	var v0 := b - a
	var v1 := c - a
	var v2 := pp - a
	var d00 := v0.dot(v0)
	var d01 := v0.dot(v1)
	var d11 := v1.dot(v1)
	var d20 := v2.dot(v0)
	var d21 := v2.dot(v1)
	var den := d00 * d11 - d01 * d01
	if absf(den) < 1e-18:
		return best
	var v := (d11 * d20 - d01 * d21) / den
	var w := (d00 * d21 - d01 * d20) / den
	if v >= 0.0 and w >= 0.0 and v + w <= 1.0:
		best = minf(best, absf(dp))
	return best


static func _indices(mi: MeshInstance3D) -> PackedInt32Array:
	var arr: Array = mi.mesh.surface_get_arrays(0)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if idx.is_empty():
		var n: int = (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		for i in n:
			idx.append(i)
	return idx


## 每个查询点到这些网格（形变后）最近三角形的距离。queries = [[点, 名字], ...]；cache = {mi: [pts, idx]} 每帧重算。
## 返回 [{name, dist, mesh}]。只看离查询点 reach 以内的三角形。
static func clearance(organs: Node, meshes: Array, queries: Array, reach: float = 0.04) -> Array:
	var res: Array = []
	for q in queries:
		res.append({"name": str(q[1]), "dist": INF, "mesh": ""})
	for mi in meshes:
		var m: MeshInstance3D = mi
		if m == null or not m.is_visible_in_tree():
			continue
		var pts := deformed_world(organs, m)
		var idx := _indices(m)
		for qi in queries.size():
			var p: Vector3 = queries[qi][0]
			var r2 := reach * reach
			var best: float = res[qi]["dist"]
			for t in range(0, idx.size() - 2, 3):
				var a := pts[idx[t]]
				if a.distance_squared_to(p) > r2:
					continue
				var d := _tri_dist(p, a, pts[idx[t + 1]], pts[idx[t + 2]])
				if d < best:
					best = d
					res[qi]["mesh"] = str(m.get_meta("organ_kind", m.name))
			res[qi]["dist"] = best
	return res


## 形变后三角形相对静止的退化 / 翻转（只看 center 半径 rad 内的三角形）。返回 {n, flipped, degenerate, min_ratio}
static func tri_health(organs: Node, mi: MeshInstance3D, center: Vector3, rad: float) -> Dictionary:
	var rest: PackedVector3Array = organs.call("_posed_organ_world_step", mi, true, 1)
	var pts := deformed_world(organs, mi)
	var idx := _indices(mi)
	var n := 0
	var flipped := 0
	var degen := 0
	var min_ratio := INF
	var max_stretch := 0.0
	for t in range(0, idx.size() - 2, 3):
		var a0 := rest[idx[t]]
		if a0.distance_to(center) > rad and pts[idx[t]].distance_to(center) > rad:
			continue
		var n0 := (rest[idx[t + 1]] - a0).cross(rest[idx[t + 2]] - a0)
		var a1 := pts[idx[t]]
		var n1 := (pts[idx[t + 1]] - a1).cross(pts[idx[t + 2]] - a1)
		var ar0 := n0.length()
		if ar0 < 1e-10:
			continue
		n += 1
		for e in 3:
			var r0 := rest[idx[t + e]].distance_to(rest[idx[t + (e + 1) % 3]])
			if r0 > 1e-6:
				max_stretch = maxf(max_stretch, pts[idx[t + e]].distance_to(pts[idx[t + (e + 1) % 3]]) / r0)
		var ratio := n1.length() / ar0
		min_ratio = minf(min_ratio, ratio)
		if ratio < 0.02:
			degen += 1
		elif n0.dot(n1) < 0.0:
			flipped += 1
	return {"n": n, "flipped": flipped, "degenerate": degen, "min_ratio": min_ratio, "max_stretch": max_stretch}
