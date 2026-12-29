extends RefCounted

const Data = preload("contact_data.gd")
const DIGITS = ["Thumb","Index","Middle","Ring","Pinky"]


static func fist() -> Dictionary:
	var grip := {"Thumb":{"wrap":true,"curl":.91,"opposition":1.09,"splay":-.14}}
	for digit in ["Index","Middle","Ring","Pinky"]:
		grip[digit] = {"curl":1.,"closed":true}
	return grip


static func pad(sk: Skeleton3D, bone: String) -> Vector3:
	var a: Array = Data.PADS[bone]
	return sk.get_bone_global_pose(sk.find_bone(bone)) * Vector3(a[0],a[1],a[2])


static func pose(sk: Skeleton3D, side: String, controls: Dictionary, weight: float) -> void:
	var mirror := 1.0 if side == "L_" else -1.0
	for digit in DIGITS:
		var c: Dictionary = controls.get(digit,{})
		for link in ["a","b","c"]:
			var i := sk.find_bone(side+digit+"_"+link)
			var rest := sk.get_bone_rest(i).basis.get_rotation_quaternion()
			var bend := clampf(c.get("curl",0),0,1) * (1.35 if link=="b" else .9)
			if link=="a":
				bend = c.get("base_bend",bend)
			if c.get("closed",false):
				bend = 1.63 if link=="b" else (1.35 if link=="a" else 1.13)
			var q := Quaternion(Vector3(-.55,0,.835*mirror).normalized(),bend)
			if link == "a":
				q = Quaternion(Vector3.RIGHT,clampf(c.get("splay",0),-.45,.45))*q
				if digit == "Thumb":
					q = Quaternion(Vector3(0,.7,.714).normalized(),mirror*clampf(c.get("opposition",0),0,1.1))*q
			sk.set_bone_pose_rotation(i,sk.get_bone_pose_rotation(i).slerp(rest*q,weight))

	if controls.get("Index",{}).get("paired",false):
		var bases := []
		var rays := []
		for digit in ["Index","Middle"]:
			var root := sk.find_bone(side+digit+"_a")
			var base := sk.get_bone_global_pose(root).origin
			bases.append(base)
			rays.append(pad(sk,side+digit+"_c")-base)
		var axis: Vector3 = (rays[0]+rays[1]).normalized()
		var gap: Vector3 = (bases[0]-bases[1]).slide(axis)
		for j in 2:
			var root := sk.find_bone(side+("Index_a" if j==0 else "Middle_a"))
			var aim: Vector3 = axis*rays[j].length()+gap.normalized()*(.016-gap.length())*(.5-j)
			var rot := Quaternion(rays[j].normalized(),aim.normalized())
			var parent := sk.get_bone_global_pose(sk.get_bone_parent(root)).basis.orthonormalized()
			var q := (parent.inverse()*Basis(rot)*parent).get_rotation_quaternion()
			sk.set_bone_pose_rotation(root,Quaternion.IDENTITY.slerp(q,weight)*sk.get_bone_pose_rotation(root))

	if controls.get("Thumb",{}).get("wrap",false):
		# Rotate the already flexed chain at the saddle joint towards the two knuckles.
		var root := sk.find_bone(side+"Thumb_a")
		var inv := sk.get_bone_global_pose(root).affine_inverse()
		var tip := inv*pad(sk,side+"Thumb_c")
		var target := Vector3.ZERO
		for digit in ["Index","Middle"]:
			target += inv*sk.get_bone_global_pose(sk.find_bone(side+digit+"_b")).origin*.5
		var turn := Quaternion(tip.normalized(),target.normalized())
		sk.set_bone_pose_rotation(root,sk.get_bone_pose_rotation(root)*Quaternion.IDENTITY.slerp(turn,weight))


static func refine(sk: Skeleton3D, side: String, digit: String, world: Vector3, weight: float) -> void:
	var target := sk.to_local(world)
	var prefix := side+digit+"_"
	for iteration in 3:
		for link in ["c","b","a"]:
			var i := sk.find_bone(prefix+link)
			var inv := sk.get_bone_global_pose(i).affine_inverse()
			var a: Vector3 = inv*pad(sk,prefix+"c")
			var b := inv*target
			if a.distance_to(b)<.0003 or b.length_squared()<1e-10:
				return
			var delta := Quaternion(a.normalized(),b.normalized())
			var step := minf(1,.09/maxf(delta.get_angle(),.00001))*weight
			sk.set_bone_pose_rotation(i,sk.get_bone_pose_rotation(i)*Quaternion.IDENTITY.slerp(delta,step))
