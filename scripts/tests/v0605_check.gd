extends "res://scripts/tests/v0603_dynamic_sky_check.gd"


# Exercise both sea materials in the same GL session as the sun-facing flight.
func verify_materials(system,ocean,cam):
	super.verify_materials(system,ocean,cam)
	var original: Transform3D = cam.transform
	cam.far = 30000.
	cam.position = Vector3(-1300,25,0)
	cam.look_at(cam.position+Vector3(-1,-.24,0))
	await frames(5)
	cam.transform = original
	await frames(16)
