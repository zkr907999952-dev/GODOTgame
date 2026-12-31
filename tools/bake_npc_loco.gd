extends SceneTree
## godot --headless --path . -s tools/bake_npc_loco.gd
## Reads GLB bind poses and imported sole geometry. NPCs face +Z.
const KIT := "/workspace/notes/wip/npc_mpfb/"
const OUT := "res://assets/npc/anim/"
const SIDES := ["l", "r"]
# Mid-plant phases and stance fractions measured in the source cycles.
# Stride from ankle travel per phase in flat support (~26 mm/walk frame,
# ~158 mm/run frame). The source walk's declared 1.489 m overstates travel.
const GAITS := {
	"idle": ["standIdle", 10.0, 0.0, 0.0, 1.0],
	"walk": ["walk", 0.8, 1.06, 0.5, 0.54],
	"run": ["run", 0.6, 2.52, 0.445, 0.26],
}
var sampler := preload("res://scripts/soft_loco.gd").new()
var rest := {}
var parents := {}
var mapping := {}
var correction := {}
var scale_y: float
var rig: Skeleton3D
var mixer: AnimationPlayer
var sole_probes: Array = []

func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var config = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/retarget_map.json"))
	var source := read_rest("res://assets/characters/tifa/Tifa_Web_Skinned.glb", {})
	var atlas := read_rest(KIT + "kit_male_v1/parts/Atlas.glb", {})
	rest = read_rest(KIT + "kit_v5/parts/Vera.glb", parents)
	for joint in config.joints:
		if not rest[joint].is_equal_approx(atlas[joint]):
			push_error("Different bind: " + joint)
			quit(1)
			return
	configure_retarget(config, source)
	var clips = JSON.parse_string(FileAccess.get_file_as_string(sampler.CLIPS_PATH)).clips
	var library := AnimationLibrary.new()
	setup_grounding(library)
	var meta := {"path": "Skeleton3D:<joint>", "forward": "+Z", "speed_scale": "idle: 1, walk/run: actual_mps / speed_mps", "clips": {}}
	for key in GAITS:
		var g: Array = GAITS[key]
		var stride: float = g[2] * leg_length("l") / (distance(source, "L_UpperLeg_a", "L_Foreleg_a") + distance(source, "L_Foreleg_a", "L_Foot_a"))
		var info := {"duration_s": g[1], "speed_mps": stride / g[1], "stance_center_l": g[3], "stance_fraction": g[4]}
		meta.clips[key] = info
		var anim := bake(config.joints, clips[g[0]], info)
		library.add_animation(key, anim)
		ground_clip(key, anim)
	rig.get_parent().free()
	sampler.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var err := ResourceSaver.save(library, OUT + "npc_loco.res", ResourceSaver.FLAG_COMPRESS)
	var file := FileAccess.open(OUT + "npc_loco.json", FileAccess.WRITE)
	if file == null or err != OK:
		quit(1)
		return
	file.store_line(JSON.stringify(meta, "\t"))
	quit()

func read_rest(path: String, hierarchy: Dictionary) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	f.seek(12)
	var length := f.get_32()
	f.get_32()
	var data = JSON.parse_string(f.get_buffer(length).get_string_from_utf8())
	var result := {}
	for i in data.scenes[0].nodes:
		visit(data.nodes, i, Transform3D.IDENTITY, "", result, hierarchy)
	return result

func visit(nodes, index, parent, parent_name, result, hierarchy):
	var node = nodes[index]
	var q = node.get("rotation", [0,0,0,1])
	var p = node.get("translation", [0,0,0])
	var s = node.get("scale", [1,1,1])
	var basis := Basis(Quaternion(q[0], q[1], q[2], q[3]).normalized())
	var world: Transform3D = parent * Transform3D(basis * Basis.from_scale(Vector3(s[0], s[1], s[2])), Vector3(p[0], p[1], p[2]))
	var id = node.get("name", "")
	hierarchy[id] = parent_name
	result[id] = world
	for child in node.get("children", []):
		visit(nodes, child, world, id, result, hierarchy)

func direction(r, a, b) -> Vector3:
	return r[a].origin.direction_to(r[b].origin)

func distance(r, a, b) -> float:
	return r[a].origin.distance_to(r[b].origin)

func leg_length(side) -> float:
	return distance(rest, "thigh_" + side, "calf_" + side) + distance(rest, "calf_" + side, "foot_" + side)

# Soft rotations already use identity bind axes. Their chain product is the
# world delta. Align limb directions (especially MPFB's bent forearms) before
# applying it, then recover full local poses from the corrected world frames.
func sample_pose(joints, clip, u) -> Dictionary:
	var sample := sampler.sample_clip(clip, u, true)
	var pose := {"Root": rest.Root}
	var delta := {"Root": Quaternion.IDENTITY}
	for j in joints:
		if j == "Root":
			continue
		var p = parents[j]
		var local: Transform3D = rest[p].affine_inverse() * rest[j]
		if j == "pelvis":
			local.origin += rest.Root.basis.inverse() * Vector3.UP * sample.hipY * scale_y
		var t: Transform3D = pose[p] * local
		if mapping.has(j):
			delta[j] = delta[p] * sample.poseQ.get(mapping[j], Quaternion.IDENTITY)
			t.basis = Basis((delta[j] * correction.get(j, Quaternion.IDENTITY)).normalized()) * rest[j].basis
		pose[j] = t
	return pose

func phase(u, side, info) -> float:
	return wrapf(u - info.stance_center_l - (0.5 if side == "r" else 0.0), -0.5, 0.5)

func foot_goal(pose, center, side, info, d) -> Transform3D:
	var j := "foot_" + str(side)
	var target: Transform3D = rest[j]
	target.origin.x = (1 if side == "l" else -1) * (0.09 if info.speed_mps == 0 else 0.065)
	target.origin.z -= d * info.speed_mps * info.duration_s
	var swing: float = absf(d) - info.stance_fraction * 0.5
	if swing <= 0:
		return target
	# Lift before releasing the horizontal lock, reverse on landing.
	var lift := smoothstep(0.0, 0.09, swing)
	var weight := smoothstep(0.016, 0.14, swing)
	var raw: Transform3D = pose[j]
	var neutral: Transform3D = center[j]
	var turn := (raw.basis * neutral.basis.inverse()).get_rotation_quaternion()
	var rotation := Quaternion.IDENTITY.slerp(turn, weight)
	target.basis = Basis(rotation) * target.basis
	var offset := raw.origin - neutral.origin
	offset.x *= 0.4
	# Fade out the planted trajectory before phase wraps. Keep heel and
	# forefoot above the floor even when the source points its toes down.
	target.origin = target.origin.lerp(Vector3(target.origin.x, rest[j].origin.y, rest[j].origin.z) + offset, weight)
	var rise := 0.0
	for z in [-0.04, 0.17]:
		var sole := Vector3(0, -rest[j].origin.y, z)
		rise = maxf(rise, -(rotation * sole).y - rest[j].origin.y)
	target.origin.y = maxf(target.origin.y, rest[j].origin.y + rise + lift * 0.025)
	return target

func prepare_legs(pose, centers, info, u):
	var goals := {}
	# Remove the source heel-height bias while preserving hip bob.
	var drop := 0.056 if info.speed_mps < 2 else 0.012
	var minimum_drop := drop
	var limits := {}
	var softness := {}
	for side in SIDES:
		var goal := foot_goal(pose, centers[side], side, info, phase(u, side, info))
		goals[side] = goal
		var v: Vector3 = pose["thigh_" + side].origin - goal.origin
		var reach := leg_length(side) - 0.006
		var need := v.y - sqrt(maxf(0, reach * reach - v.x * v.x - v.z * v.z))
		limits[side] = need
		# In flight, lift the ankle to stay in reach instead of dragging
		# the pelvis down at maximum leg extension.
		var swing: float = absf(phase(u, side, info)) - info.stance_fraction * 0.5
		softness[side] = lerpf(0.002, 0.085, smoothstep(0, 0.14, swing))
		need = lerpf(need, minimum_drop - 0.04, smoothstep(0, 0.055, swing))
		# Smooth maximum avoids a pop when support switches legs.
		drop = 0.5 * (drop + need + sqrt(pow(drop - need, 2) + 0.0004))
	return {"goals": goals, "limits": limits, "softness": softness, "drop": drop}

# Anticipate full extension instead of snapping the hips down at heel strike.
# A periodic parabolic envelope bounds the descent, including across frame 0.
func fit_legs(pose, legs, index):
	var goals: Dictionary = legs[index].goals
	var limits: Dictionary = legs[index].limits
	var drop: float = legs[index].drop
	for offset in range(-24, 25):
		var neighbor = legs[posmod(index + offset, legs.size())]
		drop = maxf(drop, neighbor.drop - 0.00009 * offset * offset)
	pose.pelvis.origin.y -= drop
	for side in SIDES:
		var a: String = "thigh_" + side
		var b: String = "calf_" + side
		var c: String = "foot_" + side
		var extra: float = limits[side] - drop
		# Blend the reach limit over a wider range during swing so the
		# knee eases out of extension before the leg folds.
		var width: float = legs[index].softness[side]
		var blend := clampf(extra + width, 0, 2 * width)
		goals[side].origin.y += blend * blend / (4 * width) + maxf(0, extra - width)
		var v: Vector3 = goals[side].origin - (pose[a].origin - Vector3.UP * drop)
		var axis := v.normalized()
		var upper := distance(rest, a, b)
		var lower := distance(rest, b, c)
		var along := (upper * upper - lower * lower + v.length_squared()) / (2 * v.length())
		var pole := Vector3.BACK.slide(axis).normalized() # knees point +Z
		var knee := axis * along + pole * sqrt(maxf(0, upper * upper - along * along))
		pose[a].basis = Basis(Quaternion(direction(pose, a, b), knee.normalized())) * pose[a].basis
		pose[b].basis = Basis(Quaternion(direction(pose, b, c), (v - knee).normalized())) * pose[b].basis
		pose[c] = goals[side]

func bake(joints, clip, info) -> Animation:
	var anim := Animation.new()
	anim.length = info.duration_s
	anim.loop_mode = Animation.LOOP_LINEAR
	for j in joints:
		anim.track_set_path(anim.add_track(Animation.TYPE_ROTATION_3D), "Skeleton3D:" + j)
	var pos := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(pos, "Skeleton3D:pelvis")
	var centers := {}
	for side in SIDES:
		centers[side] = sample_pose(joints, clip, info.stance_center_l + (0.5 if side == "r" else 0.0))
	var count := 240
	var poses := []
	var legs := []
	for i in count:
		var u := float(i) / count
		var pose := sample_pose(joints, clip, u)
		poses.append(pose)
		legs.append(prepare_legs(pose, centers, info, u))
	for i in count:
		fit_legs(poses[i], legs, i)
	for i in range(count + 1):
		var u := float(i) / count
		var pose = poses[i % count]
		for k in joints.size():
			var j = joints[k]
			var rot: Basis
			if mapping.has(j):
				rot = pose[parents[j]].basis.inverse() * pose[j].basis
			elif i == 0:
				rot = rest[j].basis if j == "Root" else rest[parents[j]].basis.inverse() * rest[j].basis
			else:
				continue
			anim.rotation_track_insert_key(k, u * anim.length, rot.get_rotation_quaternion())
		anim.position_track_insert_key(pos, u * anim.length, pose.Root.affine_inverse() * pose.pelvis.origin)
	return anim

# The same clips drive both bodies, footwear and rigged stand-ins. Measure
# how far each skinned sole can fall relative to its own rest ground offset.
func setup_grounding(library: AnimationLibrary) -> void:
	var model := Node3D.new()
	root.add_child(model)
	var scene := (load("res://assets/npc/parts/female/Vera.glb") as PackedScene).instantiate()
	rig = scene.find_child("Skeleton3D", true, false)
	rig.owner = null
	rig.reparent(model, false)
	scene.free()
	mixer = AnimationPlayer.new()
	mixer.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	model.add_child(mixer)
	mixer.add_animation_library("", library)
	var catalog: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/npc_catalog.json"))
	for part in catalog.parts.values():
		if part.min_y < 0.04 and ResourceLoader.exists(part.path):
			collect_soles(part.path, part.min_y)
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/lod/manifest.json"))
	for entry in manifest.files:
		if entry.skinned:
			collect_soles("res://assets/npc/lod/" + entry.path, entry.min_y)


func collect_soles(path: String, min_y: float) -> void:
	var scene := (load(path) as PackedScene).instantiate()
	for mesh: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var skin := mesh.skin
		var bones := PackedInt32Array()
		for i in skin.get_bind_count():
			bones.append(rig.find_bone(skin.get_bind_name(i)))
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			@warning_ignore("integer_division")
			var stride := joints.size() / vertices.size()
			for i in vertices.size():
				if vertices[i].y > 0.04:
					continue
				var binds := PackedInt32Array()
				var points := PackedVector3Array()
				var influences := PackedFloat32Array()
				for j in stride:
					var index := i * stride + j
					if weights[index] > 0.0:
						var bind := joints[index]
						binds.append(bones[bind])
						points.append(skin.get_bind_pose(bind) * vertices[i])
						influences.append(weights[index])
				sole_probes.append([binds, points, influences, maxf(0.0, -min_y)])
	scene.free()


func ground_clip(key: String, anim: Animation) -> void:
	var track := anim.find_track("Skeleton3D:pelvis", Animation.TYPE_POSITION_3D)
	var frames := anim.track_get_key_count(track) - 1
	var lifts := PackedFloat32Array()
	lifts.resize(frames)
	mixer.play(key)
	# Cover keys and midpoints. Share midpoint corrections between their two
	# neighboring keys so interpolation preserves the clearance.
	for i in frames * 2:
		mixer.seek(anim.length * i / (frames * 2), true)
		var poses: Array[Transform3D] = []
		for bone in rig.get_bone_count():
			poses.append(rig.get_bone_global_pose(bone))
		var lowest := INF
		for probe in sole_probes:
			var y: float = probe[3]
			for j in probe[0].size():
				var point: Vector3 = poses[probe[0][j]] * probe[1][j]
				y += point.y * probe[2][j]
			lowest = minf(lowest, y)
		var lift := maxf(0.0, 0.0005 - lowest)
		@warning_ignore("integer_division")
		var frame := i / 2
		lifts[frame] = maxf(lifts[frame], lift)
		if i % 2:
			var next := (frame + 1) % frames
			lifts[next] = maxf(lifts[next], lift)
	var up: Vector3 = rest.Root.basis.inverse() * Vector3.UP
	var max_lift := 0.0
	for i in range(frames + 1):
		var lift := lifts[i % frames]
		max_lift = maxf(lift, max_lift)
		var position: Vector3 = anim.track_get_key_value(track, i)
		anim.track_set_key_value(track, i, position + up * lift)
	print(key, " sole clearance correction <= ", max_lift, " m")


func configure_retarget(config: Dictionary, source: Dictionary) -> void:
	for bone in config.source_to_target:
		mapping[config.source_to_target[bone]] = bone
	scale_y = rest.pelvis.origin.y / source.C_Hip_a.origin.y
	for side in SIDES:
		for chain in [["upperarm_", "lowerarm_"], ["lowerarm_", "hand_"], ["thigh_", "calf_"], ["calf_", "foot_"]]:
			var a: String = chain[0] + side
			var b: String = chain[1] + side
			correction[a] = Quaternion(direction(rest, a, b), direction(source, mapping[a], mapping[b]))
		correction["hand_" + side] = correction["lowerarm_" + side]
