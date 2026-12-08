extends SceneTree
## One-shot baker: instantiate the car / plane, let _ready build and trim
## convex hulls, then save them as BakedHulls resources.
##   godot --headless --path . -s res://scripts/vehicles/bake_hulls.gd

const BakedHullsScript = preload("res://scripts/vehicles/baked_hulls.gd")

const OUT := {
	"res://scenes/vehicles/car.tscn": "res://assets/vehicles/collision/car_hulls.tres",
	"res://scenes/vehicles/plane.tscn": "res://assets/vehicles/collision/plane_hulls.tres",
}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if OS.get_environment("BAKE_ONLY") == "exam_bed":
		await _bake_exam_bed()
		quit(0)
		return
	for src in OUT.keys():
		var t0 := Time.get_ticks_msec()
		var v: Node = load(src).instantiate()
		root.add_child(v)
		# Trim uses queue_free — wait a frame so dropped hulls are gone.
		await process_frame
		await process_frame
		var baked := BakedHullsScript.new()
		for c in v.get_children():
			if not (c is CollisionShape3D):
				continue
			var cs := c as CollisionShape3D
			if cs.shape == null or not (cs.shape is ConvexPolygonShape3D):
				continue
			var poly := cs.shape as ConvexPolygonShape3D
			baked.hull_names.append(cs.name)
			baked.hull_transforms.append(cs.transform)
			baked.hull_points.append(poly.points)
		var path: String = OUT[src]
		var err := ResourceSaver.save(baked, path)
		print("bake_hulls: ", src, " -> ", path, " hulls=", baked.hull_count(), " err=", err, " ms=", Time.get_ticks_msec() - t0)
		v.queue_free()
		await process_frame
	await _bake_exam_bed()
	quit(0)


## 0.4.43：检查床按网格出凸包（含不出 hull 的网格记为空点集），名字与运行时一致。
func _bake_exam_bed() -> void:
	var t0 := Time.get_ticks_msec()
	var bed: Node = load("res://scenes/vehicles/exam_bed.tscn").instantiate()
	bed.set("use_baked_hulls", false)
	root.add_child(bed)
	var baked := BakedHullsScript.new()
	var wrap: Node = bed.get("wrap")
	var i := 0
	for mi in VehicleCommon.mesh_instances(wrap):
		if VehicleCommon.is_wheelish(mi, "") or mi.mesh == null:
			continue
		var a := mi.mesh.get_aabb()
		var xf := mi.global_transform
		var wa := AABB(xf * a.get_endpoint(0), Vector3.ZERO)
		for ei in range(1, 8):
			wa = wa.expand(xf * a.get_endpoint(ei))
		var ext := wa.size
		if ext.length() < 0.04 or maxf(ext.x, maxf(ext.y, ext.z)) > 2.4:
			continue
		var nm := "hull_%d_%s" % [i, mi.name]
		i += 1
		var cs := bed.get_node_or_null(NodePath(nm)) as CollisionShape3D
		var pts := PackedVector3Array()
		if cs and cs.shape is ConvexPolygonShape3D:
			pts = (cs.shape as ConvexPolygonShape3D).points
		baked.hull_names.append(nm)
		baked.hull_transforms.append(Transform3D.IDENTITY)
		baked.hull_points.append(pts)
	var path := "res://assets/vehicles/collision/exam_bed_hulls.res"
	var err := ResourceSaver.save(baked, path)
	print("bake_hulls: exam_bed -> ", path, " hulls=", baked.hull_count(), " err=", err, " ms=", Time.get_ticks_msec() - t0)
	bed.queue_free()
	await process_frame
