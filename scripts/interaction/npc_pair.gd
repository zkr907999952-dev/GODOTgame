extends RefCounted
## Simplified pair playback. Neither participant enters the clone contact solvers.
const Agent = preload("res://scripts/npc/npc_agent.gd")
const Clips = preload("pair_clip_player.gd")
const CLIPS := {
	"mutual_caress_1":"mutual_caress_1",
	"pair_finger_navel":"dagger_belly", "pair_dagger_belly":"dagger_belly",
	"pair_stomp_belly":"stomp_belly",
	"pair_belly_strike_1":"pair_belly_strike_1",
	"pair_belly_strike_2":"pair_belly_strike_2",
	"pair_belly_strike_3":"pair_belly_strike_3",
}

var npc: Agent
var hero: Node
var skeleton: Skeleton3D
var base := {}
var output := {}
var prop: MeshInstance3D
var lift := 0.
var role: String
var prefix: String


func _init(core) -> void:
	npc = core.partner
	hero = core._host.player
	role = "A" if npc == core.actor else "B"
	prefix = CLIPS[core.interaction_id]
	npc.update_lod(0.)
	npc.pair_active = true
	npc.velocity = Vector3.ZERO
	if not npc.player.has_animation_library("pair"):
		npc.player.add_animation_library("pair",load("res://assets/npc/anim/npc_pair.res"))
	hero.get_loco().pair_render_pose = true
	skeleton = hero.get_skeleton()
	for bone in core.registry[core.interaction_id].config.clip.A.bones:
		base[skeleton.find_bone(bone)] = null
	if core.interaction_id == "pair_dagger_belly":
		prop = MeshInstance3D.new()
		prop.mesh = preload("../organs/prop_meshes.gd").bayonet_mesh(false)
		prop.hide()
		core.actor.add_child(prop)


func restore() -> void:
	if is_instance_valid(skeleton):
		for i in output:
			if skeleton.get_bone_pose(i).is_equal_approx(output[i]):
				skeleton.set_bone_pose(i,base[i])
	output.clear()


func clear() -> void:
	restore()
	if is_instance_valid(prop):
		prop.hide()
		prop.queue_free()
	if is_instance_valid(hero):
		hero.get_loco().pair_render_pose = false
	if is_instance_valid(npc):
		npc.pair_active = false
		if npc.player and not npc.is_dead() and npc.recovery == Agent.Recovery.NONE:
			npc.advance_animation(0.)


func focus(blend: float, delta: float) -> void:
	hero.pair_framing = blend
	hero.pair_focus = (npc.global_position-hero._base_origin())*.5 + Vector3.UP
	if hero.first_person:
		hero.update_pair_eye(npc.global_position+Vector3.UP*1.45)
	else:
		hero.update_pair_orbit(delta)


func play(core, clip: Dictionary, framing: float, delta: float) -> void:
	var stage := "loop"
	if is_same(clip,core._config.enter):
		stage = "enter"
	elif is_same(clip,core._config.exit):
		stage = "exit"
	var key := "pair/"+prefix+"_"+stage+"_"+role
	if npc.player.current_animation != key:
		npc.player.play(key)
	npc.player.seek(core.phase*npc.player.current_animation_length,true)
	restore()
	for i in base:
		base[i] = skeleton.get_bone_pose(i)
	Clips.apply(hero,clip.B if role=="A" else clip.A,core.phase,core.weight,stage=="loop")
	var other: Skeleton3D = npc.character.get_node("Skeleton3D")
	# Several source loops leave the elbows fixed for clone IK. Add a
	# shoulder/elbow swing in skeleton space without tracking skin points.
	if prefix == "stomp_belly":
		# Hold the last bend through the exit blend, even if stopped mid-lift.
		if stage=="loop":
			lift = smoothstep(0.,.31,core.phase)-smoothstep(.34,.54,core.phase)
		stomp_leg(other if role=="A" else skeleton,role=="A",core.weight)
	else:
		var swing := sin(core.phase*TAU) if stage=="loop" else 0.
		arms(other,true,swing,core.weight)
		arms(skeleton,false,swing,core.weight)
	if prop:
		var sk := other if role=="A" else skeleton
		var wrist := sk.find_bone("hand_r" if role=="A" else "R_Hand_a")
		var grip := sk.to_global(sk.get_bone_global_pose(wrist).origin)
		var forward := sk.global_basis.z.normalized()
		prop.global_transform = Transform3D(Basis.looking_at(Vector3.UP,forward),grip-forward*.052)
		prop.visible = core.weight>.35
	for i in base:
		output[i] = skeleton.get_bone_pose(i)
	focus(framing,delta)


# Pitch the two links independently in skeleton space and keep the baked
# ankle orientation. No receiver targets or contact solve.
func stomp_leg(sk: Skeleton3D, kit: bool, weight: float) -> void:
	var thigh := sk.find_bone("thigh_r" if kit else "R_UpperLeg_a")
	var shin := sk.find_bone("calf_r" if kit else "R_Foreleg_a")
	var foot := sk.find_bone("foot_r" if kit else "R_Foot_a")
	var sole := sk.get_bone_global_pose(foot).basis
	aim(sk,thigh,shin,Vector3.DOWN.rotated(Vector3.RIGHT,-.52-1.22*lift),weight)
	aim(sk,shin,foot,Vector3.DOWN.rotated(Vector3.RIGHT,.13+.27*lift),weight)
	var ankle := sk.get_bone_global_pose(foot)
	ankle.basis = sole
	sk.set_bone_global_pose(foot,ankle)


func arms(sk: Skeleton3D, kit: bool, swing: float, weight: float) -> void:
	for right in [true,false]:
		var side := "r" if right else "l"
		var tag := "R_" if right else "L_"
		var upper := sk.find_bone("upperarm_"+side if kit else tag+"UpperArm_a")
		var lower := sk.find_bone("lowerarm_"+side if kit else tag+"Forearm_a")
		var wrist := sk.find_bone("hand_"+side if kit else tag+"Hand_a")
		var reach := swing * (.17 if right else -.10)
		var low: bool = right and (prefix=="mutual_caress_1" or (prefix=="dagger_belly" and kit==(role=="A")))
		aim(sk,upper,lower,Vector3(-.13 if right else .13,-.8 if low else -.55,.52+reach),weight)
		aim(sk,lower,wrist,Vector3(.28 if right else -.28,-.18+reach if low else .52+reach,1.),weight)


func aim(sk: Skeleton3D, bone: int, child: int, direction: Vector3, weight: float) -> void:
	var pose := sk.get_bone_global_pose(bone)
	var axis := pose.origin.direction_to(sk.get_bone_global_pose(child).origin)
	var rotation := Quaternion.IDENTITY.slerp(Quaternion(axis,direction.normalized()),weight)
	pose.basis = Basis(rotation)*pose.basis
	sk.set_bone_global_pose(bone,pose)
