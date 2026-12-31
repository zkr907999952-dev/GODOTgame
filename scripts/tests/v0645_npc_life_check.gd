extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Spawner = preload("res://scripts/npc/npc_spawner.gd")
const Ocean = preload("res://scripts/ocean_water_system.gd")
const REQUIRED = ["sit_floor_enter","sit_floor_idle","sit_floor_exit","sit_talk",
	"lie_down","lie_idle","lie_standup","swim_idle","swim_fwd","talk_phone","talk",
	"fold_arms","look","crawl","limp_walk","hurt_walk","scared","hit_head",
	"hit_chest","hit_knockback","death","getup"]
var fails := 0

func _initialize() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL "+message)

func run() -> void:
	var spawner := Spawner.new()
	root.add_child(spawner)
	spawner.setup(Node3D.new())
	root.add_child(spawner._player)
	spawner.rng.seed = 645
	var graph := spawner.graph
	check(graph.load_graph(),"graph")
	var beach := -1
	for i in graph.positions.size():
		if graph.node_kind(i) == "beach" and graph.positions[i].y < -2. and graph.zone_at(graph.positions[i]).id.begins_with("beach_"):
			beach = i
			break
	check(beach >= 0,"beach node")
	var pos := graph.positions[beach]
	spawner._player.position = pos
	var a := spawner._acquire()
	var kind: String = graph.categories[0]
	var desc := spawner._factory.build_appearance(645,"female",kind,graph.zone_at(pos))
	a.activate(graph,spawner.rng,pos,beach,"female",kind,desc,false)
	if not a.character:
		check(false,"assembled model")
		print("v0645_npc_life_check: fails=",fails)
		quit(1)
		return
	var rig: Skeleton3D = a.character.get_node("Skeleton3D")
	var meta = JSON.parse_string(FileAccess.get_file_as_string("res://assets/npc/anim/npc_life.json")).clips
	check(rig.get_bone_count() == 53,"MPFB rig")
	for key in REQUIRED:
		check(Agent.LIFE.has_animation(key),key)
		if not Agent.LIFE.has_animation(key):
			continue
		var anim := Agent.LIFE.get_animation(key)
		check(anim.length > 0 and is_equal_approx(meta[key].length,anim.length) and
			meta[key].loop == (anim.loop_mode == Animation.LOOP_LINEAR),key+" metadata")
		check(anim.get_track_count() == 54,key+" track count")
		for i in anim.get_track_count():
			var path := anim.track_get_path(i)
			check(path.get_concatenated_names() == "Skeleton3D" and rig.find_bone(path.get_subname(0)) >= 0,key+" "+str(path))
		if key in ["sit_floor_idle","lie_idle","sit_talk","swim_fwd","swim_idle"]:
			a.player.play("life/"+key)
			for i in 12:
				a.player.seek(anim.length*i/12.,true)
				var pelvis := rig.get_bone_global_pose(rig.find_bone("pelvis")).origin.y
				var head := rig.get_bone_global_pose(rig.find_bone("head")).origin.y
				if key.begins_with("swim"):
					check(absf(head-.045)<.02,key+" surface")
					continue
				check(pelvis > .06 and pelvis < .2,key+" pelvis "+str(pelvis))
				check((head > .55 and head < .95) if key != "lie_idle" else (head > .06 and head < .26),key+" head "+str(head))
				if i % 6 == 0:
					var y := lowest_vertex(rig)+a.character.position.y
					check(y >= -.012 and y <= .045,key+" ground contact "+str(y))
				for j in rig.get_bone_count():
					check(rig.get_bone_global_pose(j).origin.y > -.035,key+" penetration "+rig.get_bone_name(j))
	check(FileAccess.get_sha256("res://assets/npc/anim/npc_loco.res") ==
		"f4d2ce19bfdf4dd40333ddb08a385e9c959c27e844419bd514d857fbc758ee36","unchanged locomotion")
	for key in ["idle","walk","run"]:
		check(a.player.get_animation(key) == Agent.LOCO.get_animation(key),key)
	a.state = Agent.State.WALK
	for i in 32:
		a._route.assign([beach])
		a._steer(.1)
		if a.activity in ["lie_down","sit_floor_enter"]:
			break
		a._finish_activity()
		a.state = Agent.State.WALK
	check(a.activity in ["lie_down","sit_floor_enter"],"beach arrival")
	for stage in [["lie_idle","sit_floor_idle"],["lie_standup","sit_floor_exit"],[""]]:
		a.advance_animation(.1)
		check(a.player.current_animation == "life/"+a.activity,"manual playback")
		a._elapsed = a._remaining+.01
		a.think()
		check(a.activity in stage,"rest stage "+a.activity)
	a.think()
	a.think()
	check(a.state == Agent.State.WALK,"route resumed")
	var b := spawner._acquire()
	b.activate(graph,spawner.rng,pos+Vector3.RIGHT*1.5,beach,"female",kind,desc,false)
	check(a.chat_with(b) and a.activity == "talk" and b.activity == "talk","paired chat")
	check(-a.basis.z.x > .99 and b.basis.z.x > .99,"face each other")
	a._next_activity()
	b.free()
	check(a.start_rest(),"second rest")
	a.update_lod(45*45)
	check(a.activity.is_empty() and not a.start_rest() and a.player.current_animation == "idle","LOD fallback")
	a.deactivate()
	spawner._pool.append(a)
	# Exercise the ocean's actual wave interpolation over a flat test bed.
	var water := Ocean.new()
	water.heights.resize(water.WIDTH*water.ROWS)
	water.heights.fill(water.SEA-3.)
	spawner._ocean = water
	check(spawner._try_swimmer(0),"swimmer spawn")
	check(a.swimmer and a.activity == "swim_idle","pool reuse")
	a._next_activity()
	check(a.activity == "swim_fwd","stroke")
	for i in 360:
		water.clock = i/60.
		a.move_tick(1./60.)
		a.think()
		check(absf(a.position.y-water.get_water_height_at(a.position)) < .01 and
			a.position.distance_to(a._anchor) <= 6.1,"swim band")
	check(Agent.too_deep(water,a.position-Vector3.UP),"reject submerged route")
	spawner.clear_all()
	check(not a.swimmer and a.activity.is_empty() and a.ocean == null,"swimmer reset")
	spawner._player.free()
	spawner.free()
	water.overlay.free()
	water.shafts.free()
	water.free()
	print("v0645_npc_life_check: fails=",fails)
	quit(int(fails > 0))

# Skin the indexed vertices of the assembled outfit at the sampled pose.
func lowest_vertex(rig: Skeleton3D) -> float:
	var low := INF
	for mesh: MeshInstance3D in rig.find_children("*","MeshInstance3D",false,false):
		var skin := mesh.skin
		var transforms: Array[Transform3D] = []
		for i in skin.get_bind_count():
			var bone := rig.find_bone(skin.get_bind_name(i))
			transforms.append(rig.get_bone_global_pose(bone)*skin.get_bind_pose(i))
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var joints: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var stride := int(float(weights.size())/vertices.size())
			var used := {}
			for index in arrays[Mesh.ARRAY_INDEX]:
				if used.has(index):
					continue
				used[index] = true
				var y := 0.
				for j in stride:
					var k: int = index*stride+j
					y += (transforms[joints[k]]*vertices[index]).y*weights[k]
				low = minf(low,y)
	return low
