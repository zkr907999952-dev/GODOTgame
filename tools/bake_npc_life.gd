extends "res://tools/bake_npc_loco.gd"
const SRC = "/workspace/notes/wip/gb188/src/"
const SIM = "kaykit/Rig_Medium_Simulation.glb"
const ADV = "kaykit/Rig_Medium_MovementAdvanced.glb"
const U1 = "ual/UAL1_Standard.gltf"
const U2 = "ual/UAL2_Standard.fbx"
const SOURCES = {
	SIM: {"sit_floor_enter":"Sit_Floor_Down", "sit_floor_idle":"Sit_Floor_Idle",
		"sit_floor_exit":"Sit_Floor_StandUp", "lie_down":"Lie_Down",
		"lie_idle":"Lie_Idle", "lie_standup":"Lie_StandUp"},
	ADV: {"crawl":"Crawling"},
	U1: {"sit_talk":"Sitting_Talking_Loop", "swim_fwd":"Swim_Fwd_Loop",
		"swim_idle":"Swim_Idle_Loop", "talk":"Idle_Talking_Loop", "look":"Idle_Loop",
		"hit_head":"Hit_Head", "hit_chest":"Hit_Chest", "death":"Death01"},
	U2: {"talk_phone":"Idle_TalkingPhone_Loop", "fold_arms":"Idle_FoldArms_Loop",
		"getup":"LayToIdle", "hit_knockback":"Hit_Knockback"}
}
const LOOPS = ["sit_floor_idle","lie_idle","sit_talk","swim_fwd","swim_idle",
	"talk","look","talk_phone","fold_arms","crawl","limp_walk","hurt_walk","scared"]
const LIMBS = ["clavicle_","upperarm_","lowerarm_","hand_","thigh_","calf_","foot_","ball_"]
var joints: Array
var library := AnimationLibrary.new()
var metadata := {}
var seated := {}
var supine := {}
var probes := {}

func run() -> void:
	rest = read_rest(KIT + "kit_v5/parts/Vera.glb", parents)
	joints = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/retarget_map.json")).joints
	collect_body()
	for path in [U2,SIM,ADV,U1]:
		var doc = FBXDocument.new() if path == U2 else GLTFDocument.new()
		var data = FBXState.new() if path == U2 else GLTFState.new()
		var err: int
		if path == U1:
			var json = FileAccess.get_file_as_string(SRC+path).replace("AnimationLibrary_Godot_Standard.bin","UAL1_Standard.bin")
			err = doc.append_from_buffer(json.to_utf8_buffer(), SRC+"ual/", data)
		else:
			err = doc.append_from_file(SRC+path, data)
		if err != OK:
			quit(1)
			return
		var scene = doc.generate_scene(data)
		root.add_child(scene)
		var sk: Skeleton3D = scene.find_children("*","Skeleton3D",true,false)[0]
		var ap: AnimationPlayer = scene.find_children("*","AnimationPlayer",true,false)[0]
		var frame := sk.global_basis.orthonormalized()
		if path == U2:
			frame = Basis(Vector3.UP,PI) * frame
		var bind := {}
		for i in sk.get_bone_count():
			bind[sk.get_bone_name(i)] = Transform3D(frame,Vector3.ZERO) * sk.get_bone_global_rest(i)
		configure(path,bind)
		for key in SOURCES[path]:
			var clip: String = SOURCES[path][key]
			ap.play(("Armature|" if path == U2 else "") + clip)
			var duration := ap.current_animation_length
			var count := ceili(duration * 30)
			var frames := []
			for i in count + 1:
				ap.seek(duration*i/count,true)
				var rotations := {}
				for j in mapping:
					var name = mapping[j]
					var basis := frame * sk.get_bone_global_pose(sk.find_bone(name)).basis
					rotations[j] = (basis * bind[name].basis.inverse()).orthonormalized()
				frames.append(rotations)
			write_clip(key,path,clip,duration,frames)
		scene.free()
	# Straight sections only, omitting calibration, turns and lead-in.
	read_bvh("limp_walk","91_24",850,1400)
	read_bvh("hurt_walk","91_26",460,940)
	read_bvh("scared","79_73",60,820)
	sampler.free()
	var result := ResourceSaver.save(library, OUT+"npc_life.res", ResourceSaver.FLAG_COMPRESS)
	var file := FileAccess.open(OUT+"npc_life.json",FileAccess.WRITE)
	file.store_line(JSON.stringify({"forward":"+Z","clips":metadata},"\t"))
	quit(result)

func configure(path, bind):
	var torso = ["pelvis","spine_01","spine_02","spine_03","neck_01","head"]
	var body = ["hips","spine","spine","chest","chest","head"]
	var arm = ["chest","upperarm","lowerarm","hand","upperleg","lowerleg","foot","toes"]
	if path == U1:
		body = ["DEF-hips","DEF-spine.001","DEF-spine.002","DEF-spine.003","DEF-neck","DEF-head"]
		arm = ["shoulder","upper_arm","forearm","hand","thigh","shin","foot","toe"]
	elif path == U2:
		body = ["pelvis","spine_01","spine_02","spine_03","neck_01","Head"]
	elif path.ends_with(".bvh"):
		body = ["Hips","LowerBack","Spine","Spine1","Neck1","Head"]
		arm = ["Shoulder","Arm","ForeArm","Hand","UpLeg","Leg","Foot","ToeBase"]
	for i in torso.size():
		mapping[torso[i]] = body[i]
	for s in SIDES:
		for i in LIMBS.size():
			var j = LIMBS[i]+s
			if path == U1:
				mapping[j] = "DEF-"+arm[i]+"."+s.to_upper()
			elif path == U2:
				mapping[j] = j
			elif path.ends_with(".bvh"):
				mapping[j] = ("Left" if s == "l" else "Right")+arm[i]
			else:
				mapping[j] = "chest" if i == 0 else arm[i]+"."+s
		for i in [1,2,4,5,6]:
			var a = LIMBS[i]+s
			var b = LIMBS[i+1]+s
			correction[a] = Basis(Quaternion(direction(rest,a,b),direction(bind,mapping[a],mapping[b])))
		correction["hand_"+s] = correction["lowerarm_"+s]
		correction["ball_"+s] = correction["foot_"+s]

# CMU BVHs have parent-first Z,Y,X Euler channels at 120 Hz.
func read_bvh(key, take, start, end):
	var path = "cmu/"+take+".bvh"
	var lines = FileAccess.get_file_as_string(SRC+path).split("\n")
	var stack := []
	var names := []
	var parent := {}
	var bind := {"":Transform3D.IDENTITY}
	var current := ""
	var frames := []
	for i in lines.size():
		var parts = lines[i].strip_edges().split(" ",false)
		if parts.is_empty():
			continue
		match parts[0]:
			"ROOT","JOINT":
				current = parts[1]
				names.append(current)
				parent[current] = "" if stack.is_empty() else stack.back()
			"End": current = ""
			"{": stack.append(current)
			"}": stack.pop_back()
			"OFFSET":
				if current != "":
					bind[current] = bind[parent[current]].translated(Vector3(float(parts[1]),float(parts[2]),float(parts[3])))
			"Frame":
				configure(path,bind)
				for f in range(start,end,4):
					var values = lines[i+1+f].split_floats(" ",false)
					var world = {"":Basis.IDENTITY if key == "scared" else Basis(Vector3.UP,PI)}
					var k := 3
					for n in names:
						var euler = Vector3(values[k+2],values[k+1],values[k])*PI/180
						world[n] = world[parent[n]] * Basis.from_euler(euler,EULER_ORDER_ZYX)
						k += 3
					var rotations := {}
					for j in mapping:
						rotations[j] = world[mapping[j]]
					frames.append(rotations)
				break
	# Short crossfade over the cut in continuous motion capture.
	for i in 10:
		for j in mapping:
			frames[-10+i][j] = frames[-10+i][j].slerp(frames[i][j],(i+1)*.1)
	frames = frames.slice(9)
	write_clip(key,path,take,(frames.size()-1)/30.0,frames)

# Thin the skin to support points in bone space, retaining the extrema
# along 26 directions per dominant bind. No geometry work at runtime.
func collect_body():
	var scene = load("res://assets/npc/parts/female/Vera.glb").instantiate()
	var points := {}
	for mesh in scene.find_children("*","MeshInstance3D",true,false):
		for surface in mesh.mesh.get_surface_count():
			var a = mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
			var indices: PackedInt32Array = a[Mesh.ARRAY_BONES]
			var stride := int(float(weights.size())/vertices.size())
			for i in vertices.size():
				var k := i*stride
				for b in range(k+1,k+stride):
					if weights[b] > weights[k]:
						k = b
				var id = indices[k]
				var j = mesh.skin.get_bind_name(id)
				if not points.has(j):
					points[j] = []
				points[j].append(mesh.skin.get_bind_pose(id)*vertices[i])
	scene.free()
	for j in points:
		probes[j] = PackedVector3Array()
		for i in 27:
			var axis = Vector3(i%3-1,floori(i/3.0)%3-1,floori(i/9.0)-1)
			var best = points[j][0]
			for point in points[j]:
				if axis.dot(point) > axis.dot(best):
					best = point
			probes[j].append(best)

func write_clip(key,path,clip,duration,frames):
	var anim := Animation.new()
	anim.length = duration
	if key in LOOPS:
		anim.loop_mode = Animation.LOOP_LINEAR
		frames[-1] = frames[0]
	for j in joints:
		anim.track_set_path(anim.add_track(Animation.TYPE_ROTATION_3D),"Skeleton3D:"+j)
	var pos := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(pos,"Skeleton3D:pelvis")
	for i in frames.size():
		var u = float(i)/(frames.size()-1)
		var pose = {"Root":rest.Root}
		var rotations = frames[i]
		for k in joints.size():
			var j = joints[k]
			var local: Transform3D = rest.Root
			if j != "Root":
				var p = parents[j]
				local = rest[p].affine_inverse()*rest[j]
				if mapping.has(j):
					var world = rotations[j]*correction.get(j,Basis.IDENTITY)*rest[j].basis
					if key == "getup" and i == 0:
						supine[j] = world
					if key.begins_with("lie_"):
						# Blend toward the supine pose from LayToIdle. The
						# short KayKit arms otherwise prop up the whole torso.
						world = world.slerp(supine[j],.9*contact_weight(key,u))
					if key.begins_with("sit_floor") and j == "calf_l":
						world = Basis(Vector3.RIGHT,-.45*contact_weight(key,u))*world
					if key == "look" and j == "head":
						world = Basis(Vector3.UP,.65*sin(TAU*u))*world
					if key == "sit_talk" and (j == "pelvis" or j.trim_suffix("_l").trim_suffix("_r") in ["thigh","calf","foot","ball"]):
						world = seated[j].basis
					local.basis = pose[p].basis.inverse()*world
				pose[j] = pose[p]*local
			if key.begins_with("sit_floor") and j.begins_with("thigh_"):
				# KayKit has very short shins. Raise the knees as weight
				# transfers to the pelvis, retaining the source ankle angle.
				var blend := contact_weight(key,u)
				var tilt := -1.02 if j == "thigh_l" else -.58
				pose[j].basis = Basis(Vector3.RIGHT,tilt*blend)*pose[j].basis
				local.basis = pose.pelvis.basis.inverse()*pose[j].basis
			if mapping.has(j) or i == 0:
				anim.rotation_track_insert_key(k,u*duration,local.basis.get_rotation_quaternion())
		if key == "sit_floor_idle" and i == 0:
			seated = pose
		var low := INF
		for j in probes:
			for point in probes[j]:
				low = minf(low,(pose[j]*point).y)
		# Allow for footwear and skin weights beyond the dominant bind.
		var lift = .011-low
		if key.begins_with("swim"):
			lift = .045-pose.head.origin.y
		if i == 0:
			print(key," pelvis/head ",pose.pelvis.origin.y+lift," ",pose.head.origin.y+lift, " foot ",pose.foot_l.origin+Vector3.UP*lift)
		anim.position_track_insert_key(pos,u*duration,rest.Root.affine_inverse()*(pose.pelvis.origin+Vector3.UP*lift))
	library.add_animation(key,anim)
	metadata[key] = {"name":key,"length":anim.length,"loop":key in LOOPS,"source_file":path,
		"source_clip":clip,"license":"CMU free" if path.ends_with(".bvh") else "CC0-1.0"}

	if key.begins_with("lie_"):
		metadata[key].support_pose = {"source_file":U2,"source_clip":"LayToIdle","license":"CC0-1.0"}
	elif key == "sit_talk":
		metadata[key].support_pose = {"source_file":SIM,"source_clip":"Sit_Floor_Idle","license":"CC0-1.0"}


func contact_weight(key,u) -> float:
	if key.ends_with("idle"):
		return 1.
	if key.ends_with("exit") or key.ends_with("standup"):
		u = 1.-u
	return smoothstep(.42,.93,u)
