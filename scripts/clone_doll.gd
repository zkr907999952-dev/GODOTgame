extends CharacterBody3D
## 分身人偶：与本体同一模型（网格 / 贴图 / 动画 JSON / 脏器网格全部共享资源），站立待机、
## 呼吸 / 眨眼 / 头发 / 胸部物理、视线跟随当前相机，并带独立的 OrganRig（透视 / 脏器 / 拖拽 / 击腹 /
## 拳交 / 刺刀都能对它单独操作，伤口和形变各自独立；显示 / 工具参数跟随本体的设置）。
## 生命值与布娃娃各自独立；被击杀后进入布娃娃且尸体不消失。

const BODY_SCENE := preload("res://assets/characters/tifa/Tifa_Web_Skinned.glb")
const SoftLocoScript := preload("res://scripts/soft_loco.gd")
const OrganRigScript := preload("res://scripts/organs/organ_rig.gd")
const SurgerySystemScript := preload("res://scripts/surgery/surgery_system.gd")
const CharacterLookScript := preload("res://scripts/character_look.gd")
const CharacterHealthScript := preload("res://scripts/character_health.gd")
const RagdollSystemScript := preload("res://scripts/ragdoll_system.gd")
const HitReactionScript := preload("res://scripts/hit_reaction.gd")
const CharacterActionsScript := preload("res://scripts/body/character_actions.gd")
const CombatDamage := preload("res://scripts/combat_damage.gd")
const CharacterHitboxesScript := preload("res://scripts/character_hitboxes.gd")
const GetupBlendScript := preload("res://scripts/getup_blend.gd")
const CHAR_LIGHT_LAYER := 1 << 17
const SEC_SYNC := ["hair_enabled", "hair_damp", "hair_inertia", "hair_gravity", "hair_wind", "blink_enabled", "blink_rate", "blink_speed", "breath_enabled", "breath_amp", "breath_speed"]

var passenger_vehicle_system: Node
var source_player: Node = null
var body: Node3D
var skeleton: Skeleton3D
var loco: Node
var organs: Node
var surgery: Node
var health: Node
var ragdoll: Node
var hit_react: Node
var actions
var body_hit: CharacterBody3D
var capsule: CollisionShape3D
var drive := Vector3.ZERO
var running := false
var autonomous := false
var gaze_offset := Vector3.ZERO
var watch_player := false
var _ledge_support := false
var _was_grounded := false
const STEP_HEIGHT := 0.3
var companion: bool = false
var spawn_map: String = "room"
var _map_visible: bool = true
var on_exam_bed: Node = null
var occupancy: String = ""
var hitboxes: Node3D
var _getup: RefCounted = null


var _sync_timer := 0.0
var _offscreen := false
var _far := false
var _simple_hair := false
var _hair_passes := {}
var _shadow_modes := {}


func _update_lod() -> void:
	var cam := get_viewport().get_camera_3d()
	if not cam:
		return
	var d := cam.global_position.distance_to(global_position + Vector3.UP)
	# 互动、受击、起身等需要连续的骨骼基姿。
	var idle: bool = organs.clone_sleeping and not (organs.clone_paired or autonomous or is_on_exam_bed()
		or actions.busy() or hit_react.is_active() or hit_react.is_covering() or is_getting_up())
	loco.idle_throttle = idle
	var simple := idle and d > (4.2 if _simple_hair else 4.7)
	if simple != _simple_hair:
		_simple_hair = simple
		for mat in _hair_passes:
			mat.next_pass = null if simple else _hair_passes[mat]
	var far := idle and d > (5.2 if _far else 5.7)
	if far != _far:
		_far = far
		for mi in _shadow_modes:
			if is_instance_valid(mi):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if far else _shadow_modes[mi]
	if loco.pose_paused and not (idle and _offscreen) and get_secondary():
		get_secondary().snap_hair_to_pose()
	loco.pose_paused = idle and _offscreen
	loco.pose_interval = 1.0 / 30.0 if idle and _far else 0.0


func _ready() -> void:
	add_to_group("wound_body")
	add_to_group("health_body")
	add_to_group("clone_dolls")
	collision_layer = 2
	collision_mask = 3
	floor_snap_length = 0.32
	floor_max_angle = deg_to_rad(46)
	var cs := CollisionShape3D.new()
	# 0.3.8：与本体一致改为胶囊；精细命中由 CharacterHitboxes（第 6 层）负责。
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.64
	cs.shape = cap
	cs.position = Vector3(0, 0.82, 0)
	add_child(cs)
	capsule = cs
	body_hit = self
	body = BODY_SCENE.instantiate() as Node3D
	body.name = "Body"
	add_child(body)
	CharacterLookScript.apply(body)
	for n in body.find_children("*", "MeshInstance3D", true, false):
		(n as MeshInstance3D).layers |= CHAR_LIGHT_LAYER
	skeleton = _find_skeleton(body)
	loco = SoftLocoScript.new()
	loco.name = "SoftLoco"
	add_child(loco)
	if skeleton == null or not loco.setup(skeleton):
		push_warning("clone: SoftLoco failed")
	organs = OrganRigScript.new()
	organs.name = "OrganRig"
	add_child(organs)
	if skeleton == null or not organs.setup(skeleton):
		push_warning("clone: organs failed")
	organs.set("secondary", loco.get("secondary"))
	organs.set("face_expression", loco.get("face_expression"))
	# 特写弹孔走与本体相同的手术腹网冲压，分身也要挂 SurgerySystem。
	surgery = SurgerySystemScript.new()
	surgery.name = "SurgerySystem"
	add_child(surgery)
	if skeleton:
		surgery.call("setup", self, skeleton, organs)
	_bind_clone_rig()
	if DisplayServer.get_name() != "headless":
		var notifier := VisibleOnScreenNotifier3D.new()
		notifier.aabb = AABB(Vector3(-1, -0.4, -1), Vector3(2, 2.6, 2))
		_offscreen = true
		notifier.screen_entered.connect(func(): _offscreen = false)
		notifier.screen_exited.connect(func(): _offscreen = true)
		add_child(notifier)
	health = CharacterHealthScript.new()
	health.name = "Health"
	add_child(health)
	health.died.connect(_on_character_died)
	ragdoll = RagdollSystemScript.new()
	ragdoll.name = "Ragdoll"
	add_child(ragdoll)
	if skeleton:
		ragdoll.call("setup", skeleton, self)
	if skeleton:
		hitboxes = CharacterHitboxesScript.new()
		hitboxes.name = "Hitboxes"
		add_child(hitboxes)
		hitboxes.call("setup", skeleton, self)
	health.revived.connect(_on_character_revived)
	hit_react = HitReactionScript.new()
	hit_react.name = "HitReaction"
	add_child(hit_react)
	if skeleton:
		hit_react.call("setup", skeleton, self)
	actions = CharacterActionsScript.new()
	_sync_from_source()
	organs.call("set_interact_mode", organs.get("interact_mode"))


## 0.4.07 附身：分身的持枪外观（离开持枪的身体时保留），以及与本体交换的身体节点。
var held_weapon: String = ""
var _held_visual: Node3D = null
const MAX_HP := 100.0


func rig_nodes() -> Dictionary:
	return {"body": body, "loco": loco, "organs": organs, "surgery": surgery,
		"ragdoll": ragdoll, "hit_react": hit_react, "hitboxes": hitboxes}


func _bind_clone_rig() -> void:
	organs.clone_surgery = surgery
	surgery.mode_changed.connect(_on_surgery_changed)
	organs.refresh_clone_sleep()
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			_shadow_modes[mi] = mi.cast_shadow
		if CharacterLookScript.is_hair_mesh(mi):
			var mat: Material = mi.get_active_material(0)
			if mat and mat.next_pass:
				_hair_passes[mat] = mat.next_pass

func _on_surgery_changed(_active: bool) -> void:
	organs.refresh_clone_sleep()


func adopt_rig(r: Dictionary) -> void:
	# 附身时旧身体交给玩家，先撤销分身专用的可见性和节流。
	surgery.mode_changed.disconnect(_on_surgery_changed)
	organs.clone_surgery = null
	organs.clone_paired = false
	organs.clone_sleeping = false
	organs._apply_organ_visibility()
	loco.idle_throttle = false
	loco.pose_paused = false
	loco.pose_interval = 0.0
	for mat in _hair_passes:
		mat.next_pass = _hair_passes[mat]
	for mi in _shadow_modes:
		if is_instance_valid(mi):
			mi.cast_shadow = _shadow_modes[mi]
	_hair_passes.clear()
	_shadow_modes.clear()
	_far = false
	_simple_hair = false
	body = r["body"]
	loco = r["loco"]
	organs = r["organs"]
	surgery = r["surgery"]
	ragdoll = r["ragdoll"]
	hit_react = r["hit_react"]
	hitboxes = r["hitboxes"]
	skeleton = _find_skeleton(body)
	if surgery:
		surgery.set("player", self)
		_bind_clone_rig()
	if ragdoll:
		ragdoll.set("_host", self)
	if hit_react:
		hit_react.set("_host", self)
	if hitboxes:
		hitboxes.set("host", self)
		for hb in hitboxes.call("bodies"):
			if is_instance_valid(hb):
				(hb as Node).set_meta("hitbox_host", self)
		hitboxes.call("set_enabled", _map_visible and not is_dead())
	_getup = null
	body.position = Vector3.ZERO
	body.rotation = Vector3.ZERO
	body.visible = true
	if loco:
		loco.set("frozen", false)
		loco.set("weapon_ik", false)
	var sec := get_secondary()
	if sec:
		sec.set("corpse_mode", false)
	if organs:
		organs.set("frozen", false)


func get_stance() -> String:
	return str(loco.get("mode")) if loco else "stand"


func set_stance(st: String, swapping := false) -> void:
	var dims := Vector2(0.3, 1.64)
	if st == "prone":
		dims = Vector2(0.21, 0.42)
	elif st == "crouch":
		dims = Vector2(0.26, 0.94)
	else:
		st = "stand"
	var cap := CapsuleShape3D.new()
	cap.radius = dims.x
	cap.height = dims.y
	if cap.height > capsule.shape.height:
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = cap
		q.transform.origin = global_position + Vector3.UP * (dims.y / 2 + 0.005)
		# 附身时原玩家的运动体可能还在旧位置。
		q.exclude = [get_rid(), source_player.get_rid()] if swapping else [get_rid()]
		q.collision_mask = 3
		if not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			return
	capsule.shape = cap
	capsule.position.y = dims.y / 2
	if loco:
		loco.set_mode(st)


func finish_relocation() -> void:
	velocity = Vector3.ZERO
	drive = Vector3.ZERO
	running = false
	_ledge_support = false
	# Jolt 的运动体会到下一物理步才抵达目标，附身当帧净空查询必须看到新位置。
	force_update_transform()
	var rid := get_rid()
	PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)
	PhysicsServer3D.body_set_mode(rid, PhysicsServer3D.BODY_MODE_KINEMATIC)
	reset_physics_interpolation()
	if hitboxes:
		hitboxes.sync()


## 留下手里那把枪的外观：挂在右手骨骼上，身体姿态冻结在持枪那一刻。
func hold_weapon_visual(id: String, scene: PackedScene, xf: Transform3D) -> void:
	drop_weapon_visual()
	held_weapon = id
	if scene == null or skeleton == null:
		return
	var att := BoneAttachment3D.new()
	att.name = "HeldWeapon"
	att.bone_name = "R_Hand_a"
	skeleton.add_child(att)
	var gun := scene.instantiate() as Node3D
	if gun:
		att.add_child(gun)
		gun.global_transform = xf
	_held_visual = att
	stow_weapon(companion)


func stow_weapon(stowed: bool) -> void:
	if held_weapon == "":
		return
	if _held_visual:
		_held_visual.visible = not stowed
	if loco and not is_dead() and not is_on_exam_bed() and not is_getting_up():
		loco.frozen = not stowed


func drop_weapon_visual() -> String:
	var id := held_weapon
	held_weapon = ""
	if _held_visual and is_instance_valid(_held_visual):
		_held_visual.queue_free()
	_held_visual = null
	if loco and not is_on_exam_bed() and not is_dead():
		loco.set("frozen", false)
	var sec := get_secondary()
	if sec and not is_dead():
		sec.set("corpse_mode", false)
	return id


func get_organs() -> Node:
	return organs


## t99u：阴道互动会话控制器在受控角色上；只有当它正以这具分身为对象时才返回（手术与互动互斥用）。
func get_vagina_mode() -> Node:
	if not is_instance_valid(source_player) or not source_player.has_method("get_vagina_mode"):
		return null
	var vm: Node = source_player.call("get_vagina_mode")
	if vm and vm.has_method("is_subject") and bool(vm.call("is_subject", self)):
		return vm
	return null


func get_surgery() -> Node:
	return surgery


func get_skeleton() -> Skeleton3D:
	return skeleton


func get_health() -> Node:
	return health


func get_hp() -> float:
	return float(health.hp) if health else 100.0


func get_max_hp() -> float:
	return float(health.max_hp) if health else 100.0


func is_dead() -> bool:
	return health != null and bool(health.dead)


func apply_damage(amount: float, info: Dictionary = {}) -> float:
	if health == null:
		return 0.0
	var taken := float(health.call("apply_damage", amount, info))
	if taken > 0.0 and not is_dead() and hit_react:
		hit_react.call("apply_from_info", info, taken)
	return taken


func apply_hit_reaction(info: Dictionary) -> void:
	if is_dead() or hit_react == null:
		return
	if hit_react.get("last_amp") > 0.0 and hit_react.is_active():
		return
	hit_react.call("apply_from_info", info, float(info.get("damage", 20.0)))


func get_actions():
	return actions


func is_ragdoll() -> bool:
	return ragdoll != null and bool(ragdoll.get("active"))


func get_hit_reaction() -> Node:
	return hit_react


func get_ragdoll() -> Node:
	return ragdoll


func get_secondary() -> RefCounted:
	return loco.get("secondary") if loco else null


func get_head_world_position() -> Vector3:
	if is_dead() and ragdoll and ragdoll.get("bones"):
		var pb = ragdoll.get("bones").get("C_Head_a")
		if pb and is_instance_valid(pb):
			return (pb as Node3D).global_position + Vector3.UP * 0.16
	if skeleton:
		var i := skeleton.find_bone("C_Head_a")
		if i >= 0:
			return (skeleton.global_transform * skeleton.get_bone_global_pose(i)).origin + Vector3.UP * 0.16
	return global_position + Vector3.UP * 1.62


func get_hitboxes() -> Node3D:
	return hitboxes


func set_map_active(on: bool) -> void:
	if not on:
		reset_swim()
	_map_visible = on
	if body_hit:
		body_hit.collision_layer = 2 if on and not is_dead() else 0
	visible = on
	if hitboxes:
		hitboxes.call("set_enabled", on and not is_dead())
	if is_dead() and ragdoll:
		ragdoll.call("set_map_frozen", not on)


func _set_pose_drivers_frozen(on: bool) -> void:
	if loco:
		loco.set("frozen", on)
	var sec := get_secondary()
	if sec:
		sec.set("corpse_mode", on)
		if on:
			sec.set("breath_enabled", false)
			sec.set("blink_enabled", false)
	if organs:
		organs.set("frozen", on)


func _on_character_died(info: Dictionary) -> void:
	if passenger_vehicle_system:
		passenger_vehicle_system.unboard(self)
	_getup = null
	if hitboxes:
		hitboxes.call("set_enabled", false)
	_set_pose_drivers_frozen(true)
	if body_hit:
		body_hit.collision_layer = 0
		for c in body_hit.get_children():
			if c is CollisionShape3D:
				(c as CollisionShape3D).disabled = true
	var dir: Vector3 = CombatDamage.vec3_of(info, ["dir"], Vector3.FORWARD)
	if dir.length_squared() < 1e-8:
		dir = Vector3.FORWARD
	else:
		dir = dir.normalized()
	var hit: Vector3 = CombatDamage.vec3_of(info, ["entry", "hit", "pos"], Vector3.ZERO)
	var par: Dictionary = info.get("par", {})
	var col = info.get("collider")
	var imp := Vector3.ZERO
	if ragdoll and ragdoll.has_method("impulse_from_ballistics") and not par.is_empty():
		imp = ragdoll.call("impulse_from_ballistics", par, dir)
	elif dir.length_squared() > 1e-8:
		imp = dir.normalized() * 6.0
	if ragdoll:
		ragdoll.call("start", imp, hit, col)
	print("clone: died, ragdoll started (", name, ")")


## 0.3.8「复原身体」：满血；尸体复活；清伤口 / 内脏损伤 / 手术切口 / 腹部弹孔。
func restore_body() -> void:
	if health == null:
		return
	if is_dead():
		health.call("revive", float(health.get("max_hp")))
	else:
		health.call("reset", float(health.get("max_hp")))
	if organs and organs.has_method("reset_interaction"):
		organs.call("reset_interaction")
	if hit_react and hit_react.has_method("clear"):
		hit_react.call("clear")
	if surgery and surgery.has_method("restore_body"):
		surgery.call("restore_body")


## 复活：布娃娃当前姿态 → 平滑过渡到蹲姿 → 站起（GetupBlend），原点移到尸体骨盆下方的地面。
func _on_character_revived() -> void:
	var snap: Array[Transform3D] = []
	if ragdoll and bool(ragdoll.get("active")) and skeleton:
		snap = GetupBlendScript.capture_world(skeleton)
	var feet := global_position
	if ragdoll and bool(ragdoll.get("active")) and ragdoll.has_method("get_pelvis_point"):
		var p: Vector3 = ragdoll.call("get_pelvis_point")
		feet = Vector3(p.x, global_position.y, p.z)
		var w3 := get_world_3d()
		if w3:
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.8, p + Vector3.DOWN * 3.0, 1)
			var hit := w3.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				feet = hit["position"]
	if ragdoll:
		if not _map_visible:
			ragdoll.call("set_map_frozen", false)
		ragdoll.call("stop")
	_set_pose_drivers_frozen(false)
	var sec := get_secondary()
	if sec:
		sec.set("breath_enabled", true)
		sec.set("blink_enabled", true)
		sec.set("hair_enabled", true)
	if body_hit:
		body_hit.collision_layer = 2
		for c in body_hit.get_children():
			if c is CollisionShape3D:
				(c as CollisionShape3D).disabled = false
	if hitboxes:
		hitboxes.call("set_enabled", _map_visible)
	if not is_on_exam_bed():
		global_position = feet
	_getup = null
	if loco:
		set_stance("crouch" if not snap.is_empty() else "stand")
		loco.call("apply_pose", 0.0, 0.0, 0.0, false, false, 0.016, 0.0)
	if not snap.is_empty() and skeleton and not is_on_exam_bed():
		_getup = GetupBlendScript.new()
		_getup.call("begin", skeleton, snap)
	finish_relocation()
	print("clone: revived (", name, ")")


func is_getting_up() -> bool:
	return _getup != null


func _tick_getup(delta: float) -> void:
	if _getup == null:
		return
	if bool(_getup.call("apply", delta)) and loco:
		set_stance("stand")
	if not bool(_getup.call("is_active")):
		_getup = null


func _find_skeleton(n: Node) -> Skeleton3D:
	if n is Skeleton3D:
		return n
	for c in n.get_children():
		var s := _find_skeleton(c)
		if s:
			return s
	return null


func _sync_from_source() -> void:
	if not is_instance_valid(source_player):
		return
	var src_org: Node = source_player.call("get_organs")
	if is_dead():
		# 死后仍跟随全局透视 / 脏器可见性，否则布娃娃尸体透视会掉。
		if src_org and organs:
			if organs.has_method("copy_xray_from"):
				organs.call("copy_xray_from", src_org)
			else:
				organs.set("xray_enabled", src_org.get("xray_enabled"))
				organs.set("xray_amount", src_org.get("xray_amount"))
			if organs.get("show_organs") != src_org.get("show_organs") and organs.has_method("set_show_organs"):
				organs.call("set_show_organs", bool(src_org.get("show_organs")))
		return
	if src_org and organs:
		organs.call("copy_settings_from", src_org)
	var ssec: RefCounted = source_player.call("get_secondary")
	var sec := get_secondary()
	if ssec and sec:
		for k in SEC_SYNC:
			sec.set(k, ssec.get(k))
		if sec.breasts and ssec.breasts:
			sec.breasts.enabled = ssec.breasts.enabled
			sec.breasts.strength = ssec.breasts.strength


func is_on_exam_bed() -> bool:
	return on_exam_bed != null and is_instance_valid(on_exam_bed)


func get_loco() -> Node:
	return loco


func place_on_exam_bed(bed: Node) -> bool:
	if bed == null or is_dead():
		return false
	if on_exam_bed and is_instance_valid(on_exam_bed) and on_exam_bed != bed:
		leave_exam_bed()
	on_exam_bed = bed
	occupancy = "exam_bed"
	if bed.has_method("set_patient"):
		bed.call("set_patient", self)
	elif bed.has_method("on_enter"):
		bed.call("on_enter", self)
	_apply_bed_pose(0.016)
	return true


func leave_exam_bed() -> void:
	var bed := on_exam_bed
	on_exam_bed = null
	occupancy = ""
	if bed and is_instance_valid(bed):
		if bed.has_method("on_exit"):
			bed.call("on_exit", self)
		elif bed.get("patient") == self:
			bed.set("patient", null)
			bed.set("occupied", false)
	if loco:
		loco.set("frozen", false)
	if skeleton:
		var ExamPose = preload("res://scripts/vehicles/exam_pose.gd")
		ExamPose.clear(skeleton)
	if has_node("Body"):
		var body: Node3D = get_node("Body")
		body.position = Vector3.ZERO
		body.rotation = Vector3.ZERO


func _vehicle_system() -> Node:
	var n: Node = get_parent()
	while n:
		if n.get("vehicle_system") != null:
			return n.get("vehicle_system")
		n = n.get_parent()
	var tree := get_tree()
	if tree:
		return tree.root.find_child("VehicleSystem", true, false)
	return null


func _apply_bed_pose(delta: float) -> void:
	if not is_on_exam_bed():
		return
	var vs := _vehicle_system()
	if vs and vs.has_method("apply_patient_pose"):
		vs.call("apply_patient_pose", self, on_exam_bed, delta)
	if actions:
		actions.step(delta, organs)
		actions.apply_pose(skeleton, organs)


func _process(delta: float) -> void:
	if loco.pair_render_pose:
		loco.apply_pose(0.,0.,0.,false,false,delta,0.)
		return
	var secondary := get_secondary()
	if not loco.pose_paused and secondary and secondary.breasts and get_tree().physics_interpolation:
		secondary.breasts.render_pose(Engine.get_physics_interpolation_fraction())


func _physics_process(delta: float) -> void:
	if passenger_vehicle_system:
		return
	_sync_timer -= delta
	var src: Node = source_player.get_organs() if is_instance_valid(source_player) else null
	if _sync_timer <= 0.0 or not organs.clone_sleeping or (src and src.interact_mode != organs.interact_mode):
		_sync_timer = 0.1
		_sync_from_source()
	elif src:
		organs.copy_xray_from(src)
	_update_lod()
	if loco.pair_render_pose:
		return
	if is_on_exam_bed() and not is_dead():
		_apply_bed_pose(delta)
		return
	if is_dead():
		if loco:
			loco.call("apply_pose", 0.0, 0.0, 0.0, false, false, delta, 0.0)
		return
	var sec := get_secondary()
	var cam := get_viewport().get_camera_3d()
	var navel_t: float = organs.call("navel_pose_t") if organs else -1.0
	if sec and cam:
		sec.call("clear_body_look")
		if navel_t >= 0.0:
			sec.call("clear_gaze")
		else:
			sec.set_gaze_target(source_player.get_head_world_position() + gaze_offset if watch_player else cam.global_position)
	if loco:
		loco.idle_locked = (surgery and surgery.is_active()) or (actions and actions.busy()) \
			or (hit_react and hit_react.is_covering()) or (organs and organs.is_dragging())
		loco.set("navel_t", navel_t)
		loco.set("navel_stir", organs.get("navel_stir_off") if organs else Vector2.ZERO)
		var speed := _move_companion(delta) if autonomous else 0.0
		var mag := clampf(speed / maxf(0.01, drive.length()), 0, 1)
		loco.apply_pose(mag, 0.0, mag, autonomous and not grounded(), running and mag > 0.4, delta, speed)
		_tick_getup(delta)
		if hit_react:
			var skip := PackedStringArray(["L_Shoulder_a", "R_Shoulder_a"])
			if swim.active:
				skip.append("C_Head_a")
			hit_react.call("apply_to_skeleton", delta, skip)
			if hit_react.has_method("apply_cover"):
				hit_react.call("apply_cover", delta)
		if actions:
			actions.step(delta, organs)
			actions.apply_pose(skeleton, organs)

var swim := preload("res://scripts/swim_motor.gd").new()


func is_swimming() -> bool:
	return swim.active


func is_underwater_diving() -> bool:
	return swim.diving


func reset_swim() -> void:
	if swim.active:
		swim.reset(loco)
		velocity = Vector3.ZERO


func grounded() -> bool:
	return is_on_floor() or _ledge_support


func _shape_r() -> float:
	return capsule.shape.radius


func _move_companion(delta: float) -> float:
	if swim.active and is_on_wall() and not source_player.is_swimming() and drive.length_squared() > .01:
		var ocean = get_tree().get_first_node_in_group("ocean_water")
		if ocean and ocean.city_pools.at(global_position.x,global_position.z) and global_position.y >= swim.surface-.1:
			reset_swim()
			velocity = drive.normalized()*4.2 + Vector3.UP*9.2
			ocean.spawn_splash(global_position,1.,"leap")
			move_and_slide()
			return velocity.length()
	if swim.probe(self, source_player.get_parent()):
		swim.active = true
		_ledge_support = false
		if get_stance() != "stand":
			set_stance("stand")
		swim.diving = source_player.is_underwater_diving() or global_position.y < swim.surface - .32
		var wish := drive.normalized()
		if not source_player.is_underwater_diving():
			wish.y = 1. if swim.diving else 0.
		if Vector2(wish.x, wish.z).length() > .01:
			rotation.y = lerp_angle(rotation.y, atan2(wish.x, wish.z), 1. - exp(-10. * delta))
		swim.steer(self, loco, wish.limit_length(), running, delta)
		move_and_slide()
		return velocity.length()
	reset_swim()
	_was_grounded = grounded()
	velocity.x = drive.x
	velocity.z = drive.z
	velocity.y = -0.1 if _was_grounded else velocity.y - 18 * delta
	var before := global_position
	if drive != Vector3.ZERO:
		rotation.y = atan2(drive.x, drive.z)
		if _was_grounded:
			_try_step_up(drive * delta)
	elif watch_player:
		var to: Vector3 = source_player.global_position - global_position
		rotation.y = rotate_toward(rotation.y, atan2(to.x, to.z), delta * 1.5)
	move_and_slide()
	_apply_ledge_support(false)
	return maxf(0, (global_position - before).dot(drive.normalized()) / delta)


# 同 player_controller 的台阶及脚底支撑，省去相机平滑。
func _try_step_up(motion: Vector3) -> bool:
	if motion.length_squared() < 1e-8:
		return false
	var xf := global_transform
	var hit := KinematicCollision3D.new()
	if not test_move(xf, motion, hit, safe_margin):
		return false  # 没被挡
	if hit.get_normal().angle_to(Vector3.UP) <= floor_max_angle:
		return false  # 可走的坡，交给 move_and_slide
	var probe := motion.normalized() * maxf(motion.length(), 0.08)
	var sy := _foot_support_y(xf.origin + probe, STEP_HEIGHT, 0.02)
	if is_nan(sy):
		return false  # 前方没有可站的台面（墙 / 悬空 / 太陡）
	var rise := sy - xf.origin.y
	if rise < 0.01 or rise > STEP_HEIGHT + 0.001:
		return false
	var lift := Vector3.UP * (rise + 0.004)
	if test_move(xf, lift, null, safe_margin):
		return false  # 头顶没空间
	if test_move(xf.translated(lift), probe, null, safe_margin):
		return false  # 抬高后仍被挡（是墙，不是台阶）
	global_position.y += rise
	return true


var _foot_disc: CylinderShape3D = null
var _foot_q: PhysicsShapeQueryParameters3D = null


## 脚底支撑面高度：在 at 上方 up 处放一块与胶囊同半径的扁圆柱，向下扫 up+down，
## 返回碰到的可站立表面的世界 y；没有 / 起点就重叠 / 太陡返回 NAN。只查世界层（1）。
func _foot_support_y(at: Vector3, up: float, down: float) -> float:
	var w3 := get_world_3d()
	if w3 == null:
		return NAN
	if _foot_disc == null:
		_foot_disc = CylinderShape3D.new()
		_foot_q = PhysicsShapeQueryParameters3D.new()
		_foot_q.shape = _foot_disc
		_foot_q.collision_mask = 1
		_foot_q.collide_with_areas = false
	_foot_disc.radius = maxf(0.08, _shape_r() - 0.01)
	_foot_disc.height = 0.04
	_foot_q.exclude = [get_rid()]
	var span := up + down
	var start := at + Vector3(0.0, up + _foot_disc.height * 0.5, 0.0)
	_foot_q.transform = Transform3D(Basis.IDENTITY, start)
	_foot_q.motion = Vector3(0.0, -span, 0.0)
	var space := w3.direct_space_state
	var r := space.cast_motion(_foot_q)
	if r.size() < 2 or float(r[0]) >= 1.0 or float(r[1]) <= 0.0:
		return NAN  # 范围内没有地面，或一开始就嵌在物体里（墙）
	var travel := span * float(r[0])
	_foot_q.transform = Transform3D(Basis.IDENTITY, start - Vector3(0.0, span * float(r[1]), 0.0))
	_foot_q.motion = Vector3.ZERO
	var info := space.get_rest_info(_foot_q)
	if not info.is_empty():
		var n: Vector3 = info.get("normal", Vector3.UP)
		if n.angle_to(Vector3.UP) > floor_max_angle + 0.02:
			return NAN
	return at.y + up - travel


## 胶囊站在台阶棱上 / 下台阶：move_and_slide 判不出地面时，用脚底支撑把角色托住或贴到下一级。
func _apply_ledge_support(jumped: bool) -> void:
	_ledge_support = false
	if is_on_floor() or jumped or velocity.y > 0.0 or not _was_grounded:
		return
	var sy := _foot_support_y(global_position, 0.25, STEP_HEIGHT)
	if is_nan(sy):
		return
	var rise := sy - global_position.y
	if rise > 0.0005 and test_move(global_transform, Vector3.UP * rise, null, safe_margin):
		return
	global_position.y = sy
	velocity.y = 0.0
	_ledge_support = true
