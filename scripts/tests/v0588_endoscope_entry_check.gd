extends SceneTree
const Clearance = preload("res://scripts/tests/scope_clearance.gd")
const Rig = preload("res://scripts/organs/organ_rig.gd")
var fails := 0
const UPPER_LIP := 2178 # Head_0 中线两唇缘
const LOWER_LIP := 300
var em
var o
var sk: Skeleton3D

func _initialize():
	_run.call_deferred()

func check(ok: bool, label: String):
	if not ok:
		fails += 1
		push_error("FAIL " + label)

func mesh(suffix: String) -> MeshInstance3D:
	for c in sk.get_children():
		if str(c.name).ends_with(suffix):
			return c
	return null

func skin(mi: MeshInstance3D) -> PackedVector3Array:
	var a := mi.mesh.surface_get_arrays(0)
	var v: PackedVector3Array = a[0]
	var base := v.duplicate()
	var shapes := mi.mesh.surface_get_blend_shape_arrays(0)
	for k in shapes.size():
		var w := mi.get_blend_shape_value(k)
		if w != 0:
			for i in v.size():
				v[i] += (shapes[k][0][i] - base[i]) * w
	var transforms := []
	for k in mi.skin.get_bind_count():
		var bone := sk.find_bone(mi.skin.get_bind_name(k))
		transforms.append(o._skel_world_xf() * sk.get_bone_global_pose(bone) * mi.skin.get_bind_pose(k))
	for i in v.size():
		var p := Vector3.ZERO
		var total := 0.0
		for j in range(i*4,i*4+4):
			var w: float = a[Mesh.ARRAY_WEIGHTS][j]
			if w > 0:
				p += (transforms[a[Mesh.ARRAY_BONES][j]] as Transform3D) * v[i] * w
				total += w
		v[i] = p / total
	return v

# Shader draws two rings per control interval.
func line() -> PackedVector3Array:
	var pts = em.tube_points()
	var out := PackedVector3Array()
	for i in em.NPTS_PATH:
		out.append(Vector3(pts[i].x, pts[i].y, pts[i].z))
	var rings := PackedVector3Array()
	for i in out.size()-1:
		rings.append(out[i])
		rings.append(out[i].cubic_interpolate(out[i+1],out[maxi(i-1,0)],out[mini(i+2,out.size()-1)],0.5))
	rings.append(out[-1])
	return rings

func crossing(center: Vector3, axis: Vector3) -> Vector2:
	var pts := line()
	var best := Vector2(INF,INF)
	for i in range(1,pts.size()):
		var a := pts[i-1]-center
		var b := pts[i]-center
		var x := a.dot(axis)
		var y := b.dot(axis)
		if x*y <= 0 and absf(x-y)>1e-7:
			var r := a.lerp(b,x/(x-y)).length()*1000
			if r < best.x:
				best = Vector2(r,rad_to_deg(acos(clampf(absf((a-b).normalized().dot(axis)),0,1))))
	return best

func clearance(mi: MeshInstance3D, v: PackedVector3Array, center: Vector3) -> float:
	var ids = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX]
	var best := 0.02
	var near := Vector3.ZERO
	var samples := line()
	for i in range(-20,111):
		var s: float = em.path.entry_s+i*0.001 if em.site == "mouth" else em.path.exit_s-i*0.001
		samples.append(em.path.position_at(s))
	for i in range(0,ids.size(),3):
		var a := v[ids[i]]
		var b := v[ids[i+1]]
		var c := v[ids[i+2]]
		if a.distance_to(center)>0.13:
			continue
		var rad := maxf(a.distance_to(b),a.distance_to(c))
		for p in samples:
			if p.distance_to(a) > rad+best:
				continue
			var d := Clearance._tri_dist(p,a,b,c)
			if d < best:
				best = d
				near = p
	print(mi.name," min mm ",best*1000," at ", head().affine_inverse()*near)
	return best

func head() -> Transform3D:
	var i := sk.find_bone("C_Head_a")
	return o._skel_world_xf()*sk.get_bone_global_pose(i)*sk.get_bone_global_rest(i).affine_inverse()

func lips(label: String):
	var mi := mesh("Head_0")
	var v := skin(mi)
	var gap := (v[UPPER_LIP]-v[LOWER_LIP]).dot(head().basis.y)*1000
	var jaw := mi.get_blend_shape_value(mi.find_blend_shape_by_name("jawOpen"))
	print(label," gap mm=",gap," jaw=",jaw)
	check(gap>16 and jaw>0.999,label)
	return v

func oral(label: String):
	check(em.enter("mouth"),"enter mouth")
	em.advance(0.13)
	for i in 90:
		await process_frame
		if em.depth > em.path.entry_s - 0.012:
			check(em.mouth_open >= 0.999, "open before lip contact")
		if em.depth >= em.path.entry_s:
			break
	check(em.depth>=em.path.entry_s,"reached")
	lips(label+" arrival")
	em.set_depth_now(0.17)
	await process_frame
	var v = lips(label+" inside")
	var center = (v[UPPER_LIP]+v[LOWER_LIP])*0.5
	var hit := crossing(center,head().basis.z)
	print(label," oral mm/deg ",hit)
	check(hit.x<1,"oral offset")
	check(clearance(mesh("Head_0"),v,center)>=0.0049,"lips")
	var mi := mesh("Mouth_0")
	check(clearance(mi,skin(mi),center)>=0.0049,"teeth/tongue")
	em.set_depth_now(em.path.exit_s+0.04)
	check(crossing(center,head().basis.z).x<1,"long oral shaft")
	check(clearance(mi,skin(mi),center)>=0.0049,"long shaft teeth/tongue")
	em.exit()
	for i in 12: await process_frame
	lips(label+" held")
	check(em.resume(),"resume")
	em.set_depth_now(em.path.entry_s+0.01)
	em.advance(-0.05)
	for i in 30:
		await process_frame
		if em.depth <= em.path.entry_s:
			break
	lips(label+" retract")
	em.force_off()

func anal(label: String):
	check(em.enter("anus"),"enter anus")
	em.set_depth_now(0.19)
	await process_frame
	var mi := mesh("PurpleDress_0")
	var v := skin(mi)
	var base = mi.mesh.surface_get_arrays(0)[0]
	var center := Vector3.ZERO
	var count := 0
	for i in v.size():
		if base[i].distance_to(o.ANUS_REST)<0.003:
			center += v[i]
			count += 1
	check(count >= 2,"paired anal landmarks")
	center /= maxi(1,count)
	var hip := sk.find_bone("C_Hip_a")
	var xf: Transform3D = o._skel_world_xf()*sk.get_bone_global_pose(hip)*sk.get_bone_global_rest(hip).affine_inverse()
	var axis: Vector3 = xf.basis * (o.ANUS_AXIS_TO-o.ANUS_REST).normalized()
	var hit := crossing(center,axis)
	var radial: float = (o.anus_world()-center).cross(axis).length()
	check(radial<0.001,"anal dilation alignment")
	check(o.anus_instant_radius()-radial>0.0049,"dilated rim clearance")
	var approach := INF
	for p in v:
		var d: Vector3 = p-center
		if d.dot(axis)<-0.020 and d.dot(axis)>-0.050:
			approach = minf(approach,d.cross(axis).length())
	print(label," outer skin clearance mm ",approach*1000)
	check(approach>0.0049,"outer skin")
	print(label," ring ",count," local ",xf.affine_inverse()*center," mm/deg ",hit," dilation radial mm ",radial*1000)
	check(hit.x<1 and hit.y<3,"anal crossing")
	for i in range(-30,36,5):
		var t = em.path.tangent_at(em.path.entry_s+i*0.001,0.003)
		check(t.dot(axis)>0.995,"anal tangent "+str(i))
	em.set_depth_now(em.path.exit_s+0.05)
	var face = lips(label+" reverse")
	var mouth = (face[UPPER_LIP]+face[LOWER_LIP])*0.5
	check(crossing(mouth,head().basis.z).x<1,"reverse lips")
	var mi_oral := mesh("Mouth_0")
	check(clearance(mi_oral,skin(mi_oral),mouth)>=0.0049,"reverse teeth/tongue")
	check(crossing(center,axis).x<1,"long anal shaft")
	em.force_off()

func _run():
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	for i in 25: await process_frame
	var player = main.get_node("Player")
	em = player.get_endoscope()
	o = player.get_organs()
	sk = o._skel
	await oral("standing")
	await anal("standing")
	main.spawn_clone(player.global_position+Vector3(1.2,0,0))
	for i in 10: await process_frame
	var clone = main.get_clones()[0]
	o = clone.get_organs()
	sk = o._skel
	var on_bed := false
	for bed in main.vehicle_system.vehicles:
		if main.vehicle_system.kind_of(bed) == "exam_bed":
			on_bed = clone.place_on_exam_bed(bed)
			break
	check(on_bed,"bed")
	Rig.belly_test_ratio = 1.0
	o.belly_snap()
	for i in 20: await process_frame
	check(o.belly_ratio>0.99,"belly inflated")
	o.face_expression.set_expression("pain")
	check(em.set_target(clone),"target")
	await oral("bed pain clone")
	check(em.set_target(clone),"target")
	await anal("bed inflated clone")
	Rig.belly_test_ratio = 0
	print("v0588_endoscope_entry_check: fails=",fails)
	quit(int(fails>0))
