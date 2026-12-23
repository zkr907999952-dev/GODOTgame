extends SceneTree

func _initialize():
	run.call_deferred()


func run():
	var city = load("res://scenes/maps/city.tscn").instantiate()
	city.build_on_ready = false
	root.add_child(city)
	var ocean = city.get_node("OceanWaterSystem")
	var faces: PackedVector3Array = ocean.get_node("Seabed").mesh.get_faces()
	var lowest := 1.
	for i in range(0, faces.size(), 3):
		var ab := faces[i + 1] - faces[i]
		var ac := faces[i + 2] - faces[i]
		lowest = minf(lowest, ac.cross(ab).normalized().y)
	var total := 0
	for count in ocean.banks.values():
		total += count
	print("coast meshes=", ocean.banks.size(), " faces=", total, " max slope=", rad_to_deg(acos(lowest)))
	var fails := int(total != 1025) + int(lowest < cos(deg_to_rad(35.)))
	print("v0598_check: fails=", fails)
	quit(int(fails > 0))
