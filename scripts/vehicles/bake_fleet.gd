extends SceneTree
## godot --headless --path . -s res://scripts/vehicles/bake_fleet.gd

func _initialize() -> void:
	for entry in preload("fleet_catalog.gd").load_entries():
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(entry.collision_data))
		var baked := BakedHulls.new()
		baked.roof = data.roof
		baked.walkable = data.walkable
		for part in data.boxes:
			var points := PackedVector3Array()
			var xf := Transform3D.IDENTITY
			if part.type == "box":
				var box := BoxShape3D.new()
				box.size = _vector(part.size)
				xf.origin = _vector(part.center)
				var bounds := AABB(-box.size / 2, box.size)
				for i in 8:
					points.append(bounds.get_endpoint(i))
				baked.shapes.append(box)
			else:
				for p in part.points:
					points.append(_vector(p))
				var hull := ConvexPolygonShape3D.new()
				hull.points = points
				baked.shapes.append(hull)
			baked.hull_names.append(part.name)
			baked.hull_points.append(points)
			baked.hull_transforms.append(xf)
		if ResourceSaver.save(baked, entry.model.get_base_dir() + "/hulls.tres") != OK:
			quit(1)
			return
	quit()


func _vector(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
