extends SceneTree

const Geom = preload("res://scripts/surgery/surgery_geom.gd")
const Dagger = preload("res://scripts/interaction/pair_dagger_navel.gd")
var fails := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)

func inflate(rig, ratio: float) -> void:
	rig.belly_ratio = ratio
	rig._push_belly_uniforms()
	rig._uter_belly = Vector4(0,0,0.06,1) if ratio == 0 else Vector4.ZERO
	rig._uter_belly_lean = Vector2.ZERO
	rig._uter_belly_par = Vector4(1.4,1,0.7,1)
	rig._push_uterus_belly_to_skin()

func pose_check(rig, bent: int) -> void:
	var sk: Skeleton3D = rig._skel
	if bent > 0:
		for key in ["C_Spine_a","C_Spine_b","C_Spine_c"]:
			if bent == 2 and key != "C_Spine_a":
				continue
			var spine := sk.find_bone(key)
			var pose := sk.get_bone_global_pose(spine)
			pose.basis = Basis(Vector3.RIGHT,0.23 if bent == 1 else 0.42) * pose.basis
			sk.set_bone_global_pose(spine,pose)
		rig._update_frame()
		for side in ["L_", "R_"]:
			for key in ["Forearm_a", "Hand_a"]:
				var bone := sk.find_bone(side + key)
				var xf := sk.get_bone_global_pose(bone)
				xf.origin = sk.to_local(rig._frame * Vector3(0.03, 0, 0.025))
				sk.set_bone_global_pose(bone, xf)
	var samples := []
	var counts := [0,0,0,0]
	var nearest := INF
	var navel := []
	var fade := 0
	var near_arm := 0
	for mi in rig.skin_meshes:
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		var md := Geom.MeshData.new()
		md.pos = arrays[Mesh.ARRAY_VERTEX]
		md.bones = arrays[Mesh.ARRAY_BONES]
		md.weights = arrays[Mesh.ARRAY_WEIGHTS]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var mat: ShaderMaterial = mi.get_active_material(0)
		check(mat.get_shader_parameter("ab_mask_on") == 1.0, "mask enabled")
		var groups := []
		for i in mi.skin.get_bind_count():
			var name := String(sk.get_bone_name(Geom.resolve_skin_bind(mi.skin,sk,i).bone))
			groups.append(0 if "Arm" in name or "Forearm" in name else 1 if "Hand" in name else 2 if "Breast" in name else 3 if "Leg" in name else -1)
		for i in md.pos.size():
			var mask := colors[i].r
			if mask > 0 and mask < 1:
				fade += 1
			var dist := md.pos[i].distance_to(rig._navel_rest)
			if dist < nearest:
				nearest = dist
				navel = [sk.to_global(Geom.skin_vertex(md.pos[i],i,md,sk,mi.skin)),colors[i],mat]
			for k in range(i*4,i*4+4):
				var group: int = groups[md.bones[k]]
				if group < 0 or md.weights[k] <= 0:
					continue
				check(mask == 0, "excluded bone")
				counts[group] += 1
				if counts[group] % 11 == 1:
					var world := sk.to_global(Geom.skin_vertex(md.pos[i],i,md,sk,mi.skin))
					if group < 2 and world.distance_to(rig._frame.origin)<0.12:
						near_arm += 1
					samples.append([world,colors[i],mat])
				break
	check(bent==0 or near_arm>0,"arm reaches abdomen")
	check(counts.min()>0 and fade>20 and nearest<0.015 and navel[1].r>.95,"coverage")
	for ratio in [1.0,0.0]:
		inflate(rig,ratio)
		var worst := 0.0
		for v in samples:
			worst = maxf(worst,rig.masked_skin_offset(v[0],v[1],v[2]).length())
		var dz: float = rig.masked_skin_offset(navel[0],navel[1],navel[2]).dot(rig._frame.basis.z)
		print("METRIC bent=",bent," ratio=",ratio," excluded_mm=",worst*1000," navel_mm=",dz*1000," fade=",fade," counts=",counts," local=",rig._frame.affine_inverse()*navel[0])
		check(worst==0 and dz>.005,"isolation and dome")

func run() -> void:
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 10:
		await process_frame
	var rig = game._player._organs
	var surg = rig._surgery()
	var fr: Transform3D = rig.abdomen_frame()
	var blade := Dagger.new(root,true)
	var edge: Vector3 = fr.basis * Vector3(cos(0.47),sin(0.47),0)
	blade.dagger.global_basis = Basis((-fr.basis.z).cross(edge),-fr.basis.z,edge)
	var spans := Vector2.ZERO
	for i in blade.dagger.mesh.get_surface_count():
		for v in blade.dagger.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			if v.y > 0.15:
				spans = spans.max(Vector2(absf(v.x),absf(v.z)))
	print("METRIC blade half spans=",spans)
	check(spans.y > spans.x,"blade width axis")
	blade._shift = Vector2(.65,0)
	check(blade._cut(rig,{"p":fr*Vector3(.045,0,0),"n":fr.basis.z}),"dagger")
	for ratio in [1.0,0.0]:
		inflate(rig,ratio)
		var info: Dictionary = surg.inspect_latest_hole()
		if info.is_empty():
			check(false,"missing slit")
			continue
		var tangent := edge.slide(info.major.cross(info.minor)).normalized()
		var angle := rad_to_deg(acos(clampf(absf(info.major.dot(tangent)),0,1)))
		print("METRIC ratio=",ratio," slit=",info.aspect," angle=",angle," gap_mm=",info.gap_mm," motion_mm=",info.motion_mm)
		check(info.aspect>2.5 and angle<15 and info.gap_mm<1 and info.motion_mm>1,"slit and wall")
	check(rig._pierce_navel(fr.origin,-fr.basis.z),"finger")
	var ring: Dictionary = surg.inspect_latest_hole()
	print("METRIC finger=",ring.get("aspect",0))
	check(ring.get("aspect",99)<1.35,"round")
	pose_check(rig,0)
	pose_check(rig,1)
	pose_check(rig,2)
	var meshes := [surg._surgical_mi.mesh,surg._wall_mi.mesh]
	for i in 8:
		await process_frame
	var rebuilds := int(meshes[0]!=surg._surgical_mi.mesh)+int(meshes[1]!=surg._wall_mi.mesh)
	print("METRIC rebuilds=",rebuilds)
	check(rebuilds==0,"stable meshes")
	print("v0627_belly_inflate_wound_check: fails=",fails)
	quit(int(fails>0))
