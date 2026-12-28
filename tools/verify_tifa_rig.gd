## godot --headless --path . -s res://tools/verify_tifa_rig.gd
extends SceneTree

var fails := 0


func _initialize() -> void:
	var model := (load("res://scenes/characters/tifa.tscn") as PackedScene).instantiate()
	var sk: Skeleton3D = model.find_children("*","Skeleton3D",true,false)[0]
	for side in ["L_", "R_"]:
		var twist := sk.find_bone(side + "ForearmTwist")
		_check(twist >= 0 and sk.get_bone_parent(twist) == sk.find_bone(side + "Forearm_a"), side + "twist")
	var speech := ["jawOpen", "mouthClose", "mouthFunnel", "mouthPucker"]
	for vowel in ["aa", "ee", "ih", "oh", "oo", "fv", "mbp"]:
		speech.append("viseme_" + vowel)
	var eyes := ["browInnerUp", "cheekPuff"]
	var feet := []
	for side in ["Left", "Right"]:
		for action in ["Smile", "Frown", "Press", "Stretch", "UpperUp", "LowerDown"]:
			speech.append("mouth" + action + side)
		for action in ["eyeBlink", "eyeSquint", "eyeWide", "eyeLookDown", "eyeLookUp",
				"browDown", "browOuterUp", "cheekSquint"]:
			eyes.append(action + side)
		for action in ["footToeCurl", "footToeSpread", "footToeUp", "footArch"]:
			feet.append(action + side)
	var meshes := {}
	for pair in [["Head_0", eyes + speech], ["Mouth_0", speech], ["Skin_0", feet]]:
		var mesh := model.find_child("*" + pair[0], true, false) as MeshInstance3D
		if mesh == null:
			print("Missing ", pair[0])
			fails += 1
			continue
		meshes[pair[0]] = mesh
		print(mesh.name, " keys=", mesh.get_blend_shape_count())
		for key in pair[1]:
			if mesh.find_blend_shape_by_name(key) < 0:
				print("Missing ", key)
				fails += 1
	if not fails:
		var face := FaceExpression.new()
		_check(face.setup(model.find_children("*","Skeleton3D",true,false)[0]), "FaceExpression setup")
		face.micro_enabled = false
		_geometry(meshes.Head_0, meshes.Mouth_0, speech, face)
		# Hand vertices are part of the outfit in this GLB.
		_hands(face, model.find_child("*PurpleDress_0", true, false))
	model.free()
	print("verify_tifa_rig: fails=", fails)
	quit(int(fails > 0))


func _check(ok: bool, message: String) -> void:
	if not ok:
		fails += 1
		push_error(message)


# Work in mm, with deltas even when the importer stores absolute targets.
func _surface(mi: MeshInstance3D, head_rest := PackedVector3Array()) -> Dictionary:
	var arrays := mi.mesh.surface_get_arrays(0)
	var rest: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var shapes := mi.mesh.surface_get_blend_shape_arrays(0)
	var deltas := {}
	for i in shapes.size():
		var d: PackedVector3Array = shapes[i][Mesh.ARRAY_VERTEX]
		for j in d.size():
			if mi.mesh.blend_shape_mode == Mesh.BLEND_SHAPE_MODE_NORMALIZED:
				d[j] -= rest[j]
			d[j] *= 1000
		deltas[String(mi.mesh.get_blend_shape_name(i))] = d
	# Classify the folded lip sheets from bind weights, independent of
	# current height and of the shape keys being tested.
	var labels := PackedInt32Array()
	for i in rest.size():
		rest[i] *= 1000
		var vote := 0.0
		for j in range(4*i, 4*i+4):
			var bone := String(mi.skin.get_bind_name(arrays[Mesh.ARRAY_BONES][j]))
			var w: float = arrays[Mesh.ARRAY_WEIGHTS][j]
			if "Ulip" in bone or "Uteeth" in bone:
				vote += w
			elif "Dlip" in bone or "Dteeth" in bone:
				vote -= w
		labels.append(int(signf(vote)))
	var all_edges := {}
	var edges := {}
	var sheets := []
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var upper := {}
	var lower := {}
	var triangles := []
	var top := []
	var bottom := []
	var tips := [-1,-1]
	var oral := mi.name.ends_with("Mouth_0")
	var islands := {}
	if oral:
		islands = _oral_islands(indices,rest,head_rest,labels)
	else:
		for i in rest.size():
			var p := rest[i]
			if absf(p.x)<4 and absf(p.y-1483)<6 and labels[i]!=0:
				var side := 0 if labels[i]>0 else 1
				if tips[side]<0 or p.z>rest[tips[side]].z:
					tips[side] = i
		_check(not tips.has(-1),"Missing lip tips")
	for i in range(0, indices.size(), 3):
		var a := indices[i]
		var b := indices[i+1]
		var c := indices[i+2]
		var tri := Vector3i(a,b,c)
		var is_upper := labels[a]>=0 and labels[b]>=0 and labels[c]>=0
		var is_lower := labels[a]<=0 and labels[b]<=0 and labels[c]<=0
		var local := _near_lip(rest[a]) and _near_lip(rest[b]) and _near_lip(rest[c])
		for e in [Vector2i(a,b),Vector2i(b,c),Vector2i(c,a)]:
			var length := rest[e.x].distance_to(rest[e.y])
			if length > .001:
				var edge := Vector2i(mini(e.x,e.y),maxi(e.x,e.y))
				all_edges[edge] = length
				if local:
					edges[edge] = length
		if oral and maxf(rest[a].z,maxf(rest[b].z,rest[c].z))>90:
			for e in [Vector2i(a,b),Vector2i(b,c),Vector2i(c,a)]:
				if islands.upper.ids.has(a):
					upper[e] = true
				if islands.lower.ids.has(a):
					lower[e] = true
		if not local:
			continue
		if not oral:
			triangles.append(tri)
			if maxf(absf(rest[a].x),maxf(absf(rest[b].x),absf(rest[c].x)))<20:
				for e in [Vector2i(a,b),Vector2i(b,c),Vector2i(c,a)]:
					if is_upper:
						upper[e] = true
					if is_lower:
						lower[e] = true
			if mini(labels[a],mini(labels[b],labels[c]))>0:
				top.append(tri)
			if maxi(labels[a],maxi(labels[b],labels[c]))<0:
				bottom.append(tri)
		if labels[a] != 0 and labels[a] == labels[b] and labels[b] == labels[c]:
			sheets.append(Vector4i(a,b,c,labels[a]))
	_check(not edges.is_empty(), "Missing mouth edges")
	return {"rest":rest, "delta":deltas, "edges":edges, "sheets":sheets, "labels":labels,
		"all_edges":all_edges,"islands":islands,
		"triangles":triangles,"top":top,"bottom":bottom,"upper":upper.keys(),"lower":lower.keys(),"tips":tips}


# Follow triangle indices, since the importer can reorder vertices and the
# lining can coincide with a tooth without being part of the same shell.
func _oral_islands(indices: PackedInt32Array, rest: PackedVector3Array,
		head_rest: PackedVector3Array, labels: PackedInt32Array) -> Dictionary:
	var neighbors := []
	for i in rest.size():
		neighbors.append([])
	for i in range(0,indices.size(),3):
		for k in 3:
			neighbors[indices[i+k]].append(indices[i+(k+1)%3])
	var expected := {"upper":633,"lower":655,"tongue":164,"lining":84}
	var islands := {}
	for part in expected:
		islands[part] = {"ids":{}, "tris":[]}
	var parts := {}
	for seed in rest.size():
		if parts.has(seed):
			continue
		var ids := {seed:true}
		var stack := [seed]
		var attached := false
		while not stack.is_empty():
			var i: int = stack.pop_back()
			if head_rest.has(rest[i]):
				attached = true
			for j in neighbors[i]:
				if not ids.has(j):
					ids[j] = true
					stack.append(j)
		var part: String = "lining" if attached else {0:"tongue",1:"upper",-1:"lower"}[labels[seed]]
		_check(ids.size()==expected[part] and islands[part].ids.is_empty(),
				"Mouth island %s vertices=%d" % [part,ids.size()])
		islands[part].ids = ids
		for i in ids:
			parts[i] = part
	for i in range(0,indices.size(),3):
		islands[parts[indices[i]]].tris.append(Vector3i(indices[i],indices[i+1],indices[i+2]))
	for part in expected:
		_check(not islands[part].tris.is_empty(),"Missing "+part)
	return islands


func _near_lip(p: Vector3) -> bool:
	return absf(p.x) < 26 and absf(p.y-1483) < 10 and p.z > 98


func _pose(surface: Dictionary, weights: Dictionary) -> PackedVector3Array:
	var p: PackedVector3Array = surface.rest.duplicate()
	for key in weights:
		if not surface.delta.has(key) or weights[key] == 0:
			continue # cheek and eye channels are head-only
		var d: PackedVector3Array = surface.delta[key]
		for i in p.size():
			p[i] += d[i] * weights[key]
	return p


func _stretch(surface: Dictionary, p: PackedVector3Array, full := false) -> float:
	var peak := 0.0
	var edges: Dictionary = surface.all_edges if full else surface.edges
	for e in edges:
		peak = maxf(peak, p[e.x].distance_to(p[e.y]) / edges[e])
	return peak


# Rasterize both sheets onto the same 0.5 mm XZ grid. Compare the lowest
# upper surface with the highest lower one, including the hidden fold.
func _seam(sheets: Array, p: PackedVector3Array) -> Vector4:
	var upper := {}
	var lower := {}
	for t in sheets:
		var a := p[t.x]
		var b := p[t.y]
		var c := p[t.z]
		var u := Vector2(b.x-a.x,b.z-a.z)
		var v := Vector2(c.x-a.x,c.z-a.z)
		var det := u.cross(v)
		if absf(det) < 0.00001:
			continue
		for x in range(ceili(2*minf(a.x,minf(b.x,c.x))), floori(2*maxf(a.x,maxf(b.x,c.x)))+1):
			for z in range(ceili(2*minf(a.z,minf(b.z,c.z))), floori(2*maxf(a.z,maxf(b.z,c.z)))+1):
				var offset := Vector2(x*.5-a.x,z*.5-a.z)
				var s := offset.cross(v)/det
				var r := u.cross(offset)/det
				if s < 0 or r < 0 or s+r > 1:
					continue
				var y := a.y + s*(b.y-a.y) + r*(c.y-a.y)
				var cell := Vector2i(x,z)
				if t.w > 0:
					upper[cell] = minf(upper.get(cell,INF),y)
				else:
					lower[cell] = maxf(lower.get(cell,-INF),y)
	var minimum := INF
	var center := INF
	var samples := 0
	var crossings := 0
	for cell in upper:
		if lower.has(cell):
			var gap: float = upper[cell]-lower[cell]
			minimum = minf(minimum,gap)
			if absi(cell.x) <= 6:
				center = minf(center,gap)
			samples += 1
			if gap <= 0:
				crossings += 1
	return Vector4(minimum,center,samples,crossings)


func _nearest(points: PackedVector3Array, target: Vector3) -> int:
	var index := -1
	var best := INF
	for i in points.size():
		var d := points[i].distance_squared_to(target)
		if d < best:
			best = d
			index = i
	_check(best < 1.0, "Missing lip landmark near " + str(target))
	return index


# Independent controls must not drag the opposite sheet. On the lining,
# use the two attachment rows, since the teeth are separate rigid shells.
func _isolation(head: Dictionary, mouth: Dictionary, joins: Array) -> void:
	var leaks := 0
	var counts := Vector2i.ZERO
	for side in ["Left","Right"]:
		for pair in [["UpperUp",-1],["LowerDown",1]]:
			var key: String = "mouth" + pair[0] + side
			for i in head.rest.size():
				if head.labels[i] == pair[1] and _near_lip(head.rest[i]):
					counts.x += 1
					if head.delta[key][i].length() > .001:
						leaks += 1
			for join in joins:
				var p: Vector3 = mouth.rest[join.y]
				if absf(p.x) < 16 and signf(p.y-1483) == pair[1]:
					counts.y += 1
					if mouth.delta[key][join.y].length() > .001:
						leaks += 1
	print("opposite_lip_checks(head,mouth)=",counts," leaks=",leaks)
	_check(counts.x > 100 and counts.y > 20 and leaks == 0, "Cross-lip motion")


func _profile(head: Dictionary, mouth: Dictionary) -> void:
	var raised := _pose(head, {"mouthUpperUpLeft":1,"mouthUpperUpRight":1})
	var inner := _pose(mouth, {"mouthUpperUpLeft":1,"mouthUpperUpRight":1})
	var points: PackedVector3Array = head.rest
	# Outer upper vermilion, centre through both peaks to the commissures.
	for side in [-1,1]:
		var profile := PackedFloat32Array()
		var slope := 0.0
		var last := 0.0
		for anchor in [Vector3(0,1484.5,125.8),Vector3(3.2,1485,125.2),Vector3(6.2,1485,123.7),
				Vector3(8.8,1484.8,122),Vector3(11.4,1484.2,120),Vector3(13.2,1483.7,118.5),
				Vector3(14.6,1483.4,117.3),Vector3(16.6,1483.3,115.8)]:
			var i := _nearest(points,Vector3(anchor.x*side,anchor.y,anchor.z))
			var dy := raised[i].y-points[i].y
			if not profile.is_empty():
				slope = maxf(slope,absf(dy-profile[-1])/absf(points[i].x-last))
			profile.append(dy)
			last = points[i].x
		var inside := PackedFloat32Array()
		for anchor in [Vector3(0,1489.55,115.38),Vector3(5,1489.62,114.65),Vector3(14,1490.1,111.15)]:
			var i := _nearest(mouth.rest,Vector3(anchor.x*side,anchor.y,anchor.z))
			inside.append(inner[i].y-mouth.rest[i].y)
		_check(inside[0] > 0 and inside[1] > inside[0]+.15 and inside[2] < inside[0], "Lining profile")
		print("upper side=%d lift_mm=%s max_slope=%.5f lining_mm=%s" % [side,profile,slope,inside])
		_check(profile[0] > 1 and profile[2] > profile[0]+0.25 and profile[2] < 3.2
				and profile[-1] < profile[2]-.5 and slope < .55, "Upper lip gradient/bow")


func _runtime_poses(face: FaceExpression, poses: Dictionary) -> void:
	for id in ["smile","frown","pain","pant","panic","surprise"]:
		face.clear_expression()
		face.set_expression(id)
		for frame in 20:
			face.update(0.1)
		poses["runtime_"+id] = face._applied.duplicate()
		face.set_lip_curve(-1 if id in ["pain","frown"] else 1)
		face.set_upper_lip(1)
		for jaw in [0.5,0.75,0.85,1.0]:
			face.set_mouth_open(jaw)
			for frame in 20:
				face.update(0.1)
			poses["sliders_%s_%s" % [id,jaw]] = face._applied.duplicate()
	# Sample both the fully open stress case and the neutral preview with upper lift.
	for mode in ["open","neutral"]:
		if mode == "neutral":
			face.clear_expression()
			face.set_upper_lip(1)
			for frame in 20:
				face.update(0.1)
		for id in face.list_visemes():
			face.set_viseme(id)
			poses[mode+"_upper_"+id] = face._applied.duplicate()
		face.play_sentence()
		for i in 34:
			face.update(0.1)
			poses["%s_sentence_%d" % [mode,i]] = face._applied.duplicate()
	face.clear_expression()

	for frame in 20:
		face.update(0.1)
	# Include the calibrated previews in the same strain and collision checks.
	for id in ["oh","oo"]:
		face.set_viseme(id)
		poses["viseme_"+id+"_preview"] = face._applied.duplicate()
	face.clear_expression()

# Sample a vertical section of the frontal silhouette. Upper sheets use
# the minimum Y, lower sheets the maximum. Include the hidden folds.
func _margin(points: PackedVector3Array, edges: Array, x: float, sign_y: int) -> float:
	var best := INF
	for e in edges:
		var a := points[e.x]
		var b := points[e.y]
		if x < minf(a.x,b.x) or x > maxf(a.x,b.x) or a.x == b.x:
			continue
		best = minf(best,sign_y*lerpf(a.y,b.y,(x-a.x)/(b.x-a.x)))
	return best*sign_y


# Locate both ends of the connected aperture at 0.1 mm resolution. Sample
# through both endpoints at ~0.5 mm, independent of local vertex density.
func _contour(head: Dictionary, h: PackedVector3Array, name: String, preview := false) -> Vector4:
	var ends := Vector2.ZERO
	var height := 0.0
	var area := 0.0
	var perimeter := 0.0
	for side in [-1,1]:
		var previous := Vector2.ZERO
		for step in range(251):
			var x: float = side*step*.1
			var top := _margin(h,head.upper,x,1)
			var bottom := _margin(h,head.lower,x,-1)
			if not is_finite(top-bottom) or top <= bottom:
				break
			ends[0 if side<0 else 1] = x
			height = maxf(height,top-bottom)
			if step:
				area += .05*(top-bottom+previous.x-previous.y)
				perimeter += Vector2(.1,top-previous.x).length()+Vector2(.1,bottom-previous.y).length()
			previous = Vector2(top,bottom)
		perimeter += previous.x-previous.y
	var width := ends.y-ends.x
	var count := roundi(width/.5)
	_check(ends.x < -3 and ends.y > 3 and ends.x > -25 and ends.y < 25,name+" missing corners")
	if count<2:
		return Vector4.ZERO
	var dx := width/count
	var slope := Vector2.ZERO
	var kink := Vector2.ZERO
	var last := Vector2.ZERO
	var derivative := Vector2.ZERO
	for i in range(count+1):
		var x := lerpf(ends.x,ends.y,float(i)/count)
		var rim := Vector2(_margin(h,head.upper,x,1),_margin(h,head.lower,x,-1))
		var d := (rim-last)/dx
		if i>0:
			slope = slope.max(d.abs())
		if i>1:
			kink = kink.max((d-derivative).abs()/dx)
		last = rim
		derivative = d
	print("%s ends=%s max_slope(U,L)=%s max_kink_per_mm(U,L)=%s" % [name,ends,slope,kink])
	if "smile" in name.to_lower():
		_check(ends.x < -19 and ends.y > 19,name+" clipped smile")
		_check(slope.x<.4 and slope.y<.35 and kink.x<.75 and kink.y<.5,name+" smile rim step")
		return Vector4(width,height,0,0)
	_check(slope.x<2.2 and slope.y<1.9 and kink.x<1.4 and kink.y<1.0,name+" rounded rim step")
	var aspect := height/maxf(width,.001)
	var circle := 4*PI*area/maxf(perimeter*perimeter,.001)
	var dz := Vector2.ZERO
	for i in 2:
		var j: int = head.tips[i]
		dz[i] = h[j].z-head.rest[j].z
	print("%s width=%.3f height=%.3f H/W=%.6f circularity=%.6f upper/lower_dz_mm=%s" %
			[name,width,height,aspect,circle,dz])
	if preview:
		_check(circle>.47 and aspect>.23 and minf(dz.x,dz.y)>3.0 and maxf(dz.x,dz.y)<4.1,
			name+" softened rounding and protrusion")
	else:
		_check(circle>.72 and minf(dz.x,dz.y)>5, name+" lip rounding and protrusion")
	if name.begins_with("viseme") and not preview:
		_check(aspect>.85 and aspect<1.1 and circle>.88, name+" aperture")
	return Vector4(width,height,dz.x,dz.y)


func _round_lips(head: Dictionary, mouth: Dictionary, h: PackedVector3Array,
		m: PackedVector3Array, name: String) -> Vector4:
	var preview := name.ends_with("_preview")
	var shape := _contour(head,h,name,preview)
	var offset := _margin(h,head.upper,0,1)-_margin(m,mouth.upper,0,1)
	_check(offset >= -1 and offset <= .1, name+" upper lip relative to incisors mm="+str(offset))
	for side in [-1,1]:
		var i := _nearest(head.rest,Vector3(side*19.8,1483.2,113.5))
		var corner: float = side*h[i].x
		# A contracted aperture must reach the commissure, and stay open
		# near its flanks instead of tapering into a horizontal slit.
		var x: float = .8*side*corner
		var gap := _margin(h,head.upper,x,1)-_margin(h,head.lower,x,-1)
		var corner_limit := .65 if preview else .35
		_check(corner < corner_limit*absf(head.rest[i].x) and absf(corner-shape.x*.5)<.5
				and gap>.2*shape.y, name+" slit wing at "+str(h[i])+" gap="+str(gap))
	print(name," incisal_offset_mm=",offset)
	return shape


func _exposure(head: Dictionary, mouth: Dictionary, h: PackedVector3Array, m: PackedVector3Array, name: String) -> void:
	var upper := 0.0
	var lower := 0.0
	var raw := 0.0
	for j in 8:
		var x := j-3.5
		var top := _margin(h,head.upper,x,1)
		var bottom := _margin(h,head.lower,x,-1)
		var u := _margin(m,mouth.upper,x,1)
		var d := _margin(m,mouth.lower,x,-1)
		_check(is_finite(top-bottom+u-d),name+" missing incisor or rim")
		# The upper incisors are anterior to the lowers in this rig.
		upper += maxf(0,top-maxf(bottom,u))/8
		var visible := maxf(0,minf(top,minf(u,d))-bottom)
		_check(visible<=.01,name+" lower teeth exposed at "+str(x))
		lower += visible/8
		raw += maxf(0,d-bottom)/8
	print("%s exposed_mm upper=%.6f lower=%.6f lower_before_overlap=%.6f" % [name,upper,lower,raw])
	_check(upper>=1.5 and upper<=2.6 and upper>raw and raw>=lower,name+" incisor exposure")


# Jaw-space articulation in mm (tip lift, advance, dorsum lift). FV
# follows the small hinge excursion, MBP seals the lips at resting occlusion.
const JAW := {"jawOpen":1.0,"viseme_aa":.91,"viseme_ee":.16,"viseme_ih":.36,
	"viseme_oh":.36,"viseme_oo":.19,"viseme_fv":.06,"viseme_mbp":0.0}
const TONGUE := {"viseme_aa":Vector3(-.55,0,-.35),"viseme_ee":Vector3(1.65,.85,1),
	"viseme_ih":Vector3(1.2,.55,.75),"viseme_oh":Vector3(-.35,-2.6,.65),
	"viseme_oo":Vector3(-.2,-3.1,.9)}


func _linkage(mouth: Dictionary) -> void:
	var pivot := Vector3(0,1500,18)
	var peak := Vector3.ZERO
	# Only duplicate positions on the same shell must share motion.
	for part in mouth.islands:
		var first := {}
		for i in mouth.islands[part].ids:
			var point: Vector3 = mouth.rest[i]
			if first.has(point):
				for key in mouth.delta:
					_check(mouth.delta[key][i]==mouth.delta[key][first[point]],part+" UV seam "+key)
			else:
				first[point] = i
	for key in mouth.delta:
		var angle: float = .17*JAW.get(key,0.0)
		var target: Vector3 = TONGUE.get(key,Vector3.ZERO)
		var delta: PackedVector3Array = mouth.delta[key]
		var error := Vector3.ZERO
		for i in mouth.islands.upper.ids:
			error.x = maxf(error.x,delta[i].length())
		for i in mouth.islands.lower.ids:
			var p: Vector3 = mouth.rest[i]-pivot
			error.y = maxf(error.y,(p+delta[i]).distance_to(p.rotated(Vector3.RIGHT,angle)))
		for i in mouth.islands.tongue.ids:
			var p: Vector3 = mouth.rest[i]-pivot
			var blade := smoothstep(77,106,mouth.rest[i].z)
			var arch := smoothstep(62,86,mouth.rest[i].z)*(1-blade)
			var actual := (p+delta[i]).rotated(Vector3.RIGHT,-angle)-p
			var expected := Vector3(0,target.x*blade+target.z*arch,target.y*(blade+.55*arch))
			error.z = maxf(error.z,actual.distance_to(expected))
		_check(error.x==0 and error.y<.001 and error.z<.001,key+" arch/tongue errors "+str(error))
		peak = peak.max(error)
	print("Mouth_0 max_error_mm(upper,hinge,tongue)=",peak)


# Bin triangle boxes into 4 mm cells. Check each overlapping pair once,
# in the first common cell, with segment tests in both directions.
func _bins(p: PackedVector3Array, triangles: Array) -> Dictionary:
	var bins := {}
	for t in triangles:
		var box := _triangle_box(p,t).grow(.0001)
		var lo := Vector3i((box.position/4).floor())
		var hi := Vector3i((box.end/4).floor())
		var entry := [t,box,lo]
		for x in range(lo.x,hi.x+1):
			for y in range(lo.y,hi.y+1):
				for z in range(lo.z,hi.z+1):
					var cell := Vector3i(x,y,z)
					if not bins.has(cell):
						bins[cell] = []
					bins[cell].append(entry)
	return bins


func _hits(p: PackedVector3Array, first: Dictionary, q: PackedVector3Array, second: Dictionary) -> int:
	var count := 0
	for cell in first:
		if not second.has(cell):
			continue
		for a in first[cell]:
			for b in second[cell]:
				if not a[1].intersects(b[1]) or a[2].max(b[2])!=cell:
					continue
				var t: Vector3i = a[0]
				var u: Vector3i = b[0]
				for k in 3:
					if Geometry3D.segment_intersects_triangle(p[t[(k+2)%3]],p[t[k]],q[u.x],q[u.y],q[u.z]) != null or \
							Geometry3D.segment_intersects_triangle(q[u[(k+2)%3]],q[u[k]],p[t.x],p[t.y],p[t.z]) != null:
						count += 1
						break
	return count


func _collision(head: Dictionary, mouth: Dictionary, h: PackedVector3Array,
		m: PackedVector3Array, name: String) -> Vector4i:
	var lips := _bins(h,head.triangles)
	var upper := _bins(m,mouth.islands.upper.tris)
	var lower := _bins(m,mouth.islands.lower.tris)
	var tongue := _bins(m,mouth.islands.tongue.tris)
	var hits := Vector4i(_hits(h,_bins(h,head.top),h,_bins(h,head.bottom)),
			_hits(h,lips,m,upper)+_hits(h,lips,m,lower),_hits(m,upper,m,lower),
			_hits(m,tongue,m,upper)+_hits(m,tongue,m,lower)+_hits(m,tongue,h,lips))
	_check(hits==Vector4i.ZERO,
			"%s lip/lip, lip/teeth, teeth/teeth, tongue/teeth+lip=%s" % [name,hits])
	return hits


func _geometry(head_mi: MeshInstance3D, mouth_mi: MeshInstance3D, speech: Array, face: FaceExpression) -> void:
	var head := _surface(head_mi)
	var mouth := _surface(mouth_mi,head.rest)
	var hr: PackedVector3Array = head.rest
	var mr: PackedVector3Array = mouth.rest
	var first := {}
	var splits := []
	for i in hr.size():
		if first.has(hr[i]):
			splits.append(Vector2i(first[hr[i]],i))
		else:
			first[hr[i]] = i
	_check(not splits.is_empty() and not head.top.is_empty() and not head.bottom.is_empty()
			and not mouth.upper.is_empty() and not mouth.lower.is_empty(), "Missing UV splits or collision triangles")
	# Mouth_0 contains teeth, tongue and lining. Its actual lip attachments
	# are coincident with Head_0 at rest. Match by position, never export ID.
	var joins := []
	for i in mr.size():
		var j := hr.find(mr[i])
		if j >= 0:
			joins.append(Vector2i(j,i))
	_check(joins.size() == 40, "Expected 40 lining attachments, found %d" % joins.size())
	_linkage(mouth)
	_isolation(head,mouth,joins)
	_profile(head,mouth)
	var left := _nearest(hr,Vector3(19.8,1483.2,113.5))
	var right := _nearest(hr,Vector3(-19.8,1483.2,113.5))
	var smile := {"mouthSmileLeft":1,"mouthSmileRight":1,"cheekSquintLeft":.65,"cheekSquintRight":.65,
			"eyeSquintLeft":.24,"eyeSquintRight":.24,"browOuterUpLeft":.15,"browOuterUpRight":.15}
	var poses := {"rest":{}, "smile":smile.merged({"jawOpen":.045}),
		"open_smile":smile.merged({"jawOpen":1}),
		"frown":{"mouthFrownLeft":.46,"mouthFrownRight":.46,"mouthPressLeft":.32,"mouthPressRight":.32},
		"pain":{"mouthFrownLeft":.35,"mouthFrownRight":.35,"jawOpen":.21,"cheekSquintLeft":.53,"cheekSquintRight":.53},
		"pant":{"mouthFunnel":.27,"jawOpen":.59,"cheekPuff":.12},
		"surprise":{"mouthFunnel":.32,"jawOpen":.74}}
	for action in ["Smile","Frown","Press","Stretch","UpperUp","LowerDown"]:
		var base: String = "mouth" + action
		poses[base] = {base+"Left":1,base+"Right":1}
	for key in speech:
		poses[key] = {key:1}
		if key.begins_with("viseme_"):
			poses["smile+"+key] = smile.merged({key:1})
	_runtime_poses(face,poses)
	var lining_top := _nearest(mr,Vector3(0,1489.55,115.38))
	var lining_bottom := _nearest(mr,Vector3(0,1477.14,112.41))
	var lining_min := INF
	var peak := Vector3.ZERO
	var sync := 0.0
	var split_error := 0.0
	var minimum := INF
	var center := INF
	var samples := 0
	var crossings := 0
	var hits := Vector4i.ZERO
	var rounded := {}
	for name in poses:
		var h := _pose(head,poses[name])
		var m := _pose(mouth,poses[name])
		if name in ["smile","runtime_smile","mouthSmile"]:
			_exposure(head,mouth,h,m,name)
			_contour(head,h,name)
		var round_pose: bool = name in ["viseme_oh","viseme_oo","mouthFunnel","mouthPucker","viseme_oh_preview","viseme_oo_preview"]
		if round_pose:
			rounded[name] = _round_lips(head,mouth,h,m,name)
		hits += _collision(head,mouth,h,m,name)
		lining_min = minf(lining_min,m[lining_top].y-m[lining_bottom].y)
		for pair in joins:
			sync = maxf(sync,h[pair.x].distance_to(m[pair.y]))
		for pair in splits:
			split_error = maxf(split_error,h[pair.x].distance_to(h[pair.y]))
		var seam := _seam(head.sheets,h)
		_check(seam.x > 0 and is_finite(seam.y) and seam.z > 100, "Seam %s %s" % [name,seam])
		minimum = minf(minimum,seam.x)
		center = minf(center,seam.y)
		samples += int(seam.z)
		crossings += int(seam.w)
		var full: bool = round_pose or name in ["mouthSmile","open_smile","runtime_smile"]
		var ratio := Vector3(_stretch(head,h,full),_stretch(mouth,m,full),(h[left].x-h[right].x)/(hr[left].x-hr[right].x))
		peak = peak.max(ratio)
		# Local edge strain near a hinge differs from whole-mouth widening.
		var limit := 1.4 if name == "smile" else 1.8
		if round_pose or name=="mouthSmile":
			_check(maxf(ratio.x,ratio.y)<=1.35,"Full edge stretch "+name+" "+str(ratio))
		if name=="runtime_smile":
			# The full head includes squinting eyelids. Also bound the lip region separately.
			var lip_peak := maxf(_stretch(head,h),_stretch(mouth,m))
			print("runtime_smile lip_stretch=",lip_peak)
			_check(lip_peak<=1.35,"Runtime smile lip stretch")
		_check(ratio.x < limit and ratio.y < limit and ratio.z < 1.26, "Stretch %s %s" % [name,ratio])
		if full or name in ["rest","smile","jawOpen"]:
			print(name, " min_gap_mm=",seam.x," center_mm=",seam.y," stretch(head,mouth,width)=",ratio)
		if name == "smile":
			_check(seam.y > 1 and ratio.z > 1.05 and h[left].y-hr[left].y > 1.5
					and h[right].y-hr[right].y > 1.5, "Smile lift/separation")
		if name == "jawOpen":
			_check(seam.y > 12, "Jaw excursion")
	var oh: Vector4 = rounded.viseme_oh
	var oo: Vector4 = rounded.viseme_oo
	_check(oo.x<oh.x and oo.y<oh.y and oo.z>oh.z and oo.w>oh.w, "OO size and protrusion")
	print("triangle intersections lip/lip, lip/teeth, teeth/teeth, tongue/teeth+lip=",hits)
	print("poses=%d samples=%d crossings=%d min_gap_mm=%.6f center_min_mm=%.6f" % [poses.size(),samples,crossings,minimum,center])
	print("lining_center_min_mm=%.6f" % lining_min)
	_check(lining_min > 0, "Lining inversion")
	print("joins=%d max_error_mm=%.6f peak_stretch(head,mouth,width)=%s" % [joins.size(),sync,peak])
	print("head_uv_splits=%d max_error_mm=%.6f" % [splits.size(),split_error])
	_check(split_error == 0, "Head UV seam separation")
	_check(sync == 0 and center > .1 and crossings == 0, "Lip seam or lining alignment")


# Skin the imported hand with the actual runtime pose and inverse binds.
# Use the two free thumb segments. The root shares the thenar/web with the palm.
func _hands(face: FaceExpression, mesh: MeshInstance3D) -> void:
	var rig := face.skeleton
	var arrays := mesh.mesh.surface_get_arrays(0)
	var rest: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var skin := mesh.skin
	var joints := PackedInt32Array()
	for i in skin.get_bind_count():
		joints.append(rig.find_bone(skin.get_bind_name(i)))
	for side in ["L","R"]:
		var groups := {"Thumb":[], "Index":[], "Middle":[], "Hand":[]}
		var labels := {}
		for i in rest.size():
			var best := 4*i
			for j in range(best+1,best+4):
				if weights[j] > weights[best]:
					best = j
			var bone := String(skin.get_bind_name(bones[best]))
			if bone.begins_with(side+"_") and bone != side+"_Thumb_a":
				var part := bone.get_slice("_",1)
				if groups.has(part):
					labels[i] = part
		for i in range(0, indices.size(), 3):
			var t := Vector3i(indices[i], indices[i+1], indices[i+2])
			if labels.has(t.x) and labels[t.x] == labels.get(t.y) and labels[t.x] == labels.get(t.z):
				groups[labels[t.x]].append(t)
		var samples := []
		for id in face.list_hand_poses():
			samples.append([id,24,0.1])
		var transition_min := INF
		for path in [["relax","fist"],["fist","ok"],["ok","fist"]]:
			samples.append([path[0],24,0.1])
			for i in 18:
				samples.append([path[1],1,0.025])
		for sample in samples:
			var pose: String = sample[0]
			face.set_hand_pose(pose)
			for frame in sample[1]:
				face.update(sample[2])
			var transforms := []
			for i in joints.size():
				var joint := joints[i]
				var xf := skin.get_bind_pose(i)
				# Off-tree global pose caches can remain at rest. Compose local poses explicitly.
				while joint >= 0:
					xf = rig.get_bone_pose(joint) * xf
					joint = rig.get_bone_parent(joint)
				transforms.append(xf)
			var p := PackedVector3Array()
			p.resize(rest.size())
			for i in labels:
				var point := Vector3.ZERO
				for j in range(i*4,i*4+4):
					point += (transforms[bones[j]] * rest[i]) * weights[j]
				p[i] = 1000 * point
			var gap := Vector3(_clearance(p,groups.Thumb,groups.Index),
				_clearance(p,groups.Thumb,groups.Middle),_clearance(p,groups.Thumb,groups.Hand))
			var minimum := gap[gap.min_axis_index()]
			if sample[1] == 1:
				transition_min = minf(transition_min,minimum)
			else:
				print("%s %s thumb clearance_mm=%.6f index/middle/palm=%s" % [side,pose,minimum,gap])
				if pose in ["fist","ok"]:
					_check(gap.x < 4, side+" "+pose+" opposition")
			_check(gap.is_finite() and minimum > 0, side+" thumb contact toward "+pose)
		print("%s transition_min_mm=%.6f" % [side,transition_min])


func _triangle_box(p: PackedVector3Array, t: Vector3i) -> AABB:
	return AABB(p[t.x],Vector3.ZERO).expand(p[t.y]).expand(p[t.z])


func _clearance(p: PackedVector3Array, thumb: Array, other: Array) -> float:
	var best := INF
	var boxes := []
	for t in other:
		boxes.append(_triangle_box(p,t))
	for t in thumb:
		var box := _triangle_box(p,t)
		for i in other.size():
			if is_finite(best) and not box.grow(best).intersects(boxes[i]):
				continue
			var u: Vector3i = other[i]
			var a := [p[t.x],p[t.y],p[t.z]]
			var b := [p[u.x],p[u.y],p[u.z]]
			# Check piercing before measuring both vertex/face and edge/edge minima.
			for j in 3:
				if Geometry3D.segment_intersects_triangle(a[j-1],a[j],b[0],b[1],b[2]) != null or 						Geometry3D.segment_intersects_triangle(b[j-1],b[j],a[0],a[1],a[2]) != null:
					return 0
				best = minf(best,minf(_face_gap(a[j],b),_face_gap(b[j],a)))
				for k in 3:
					var pair := Geometry3D.get_closest_points_between_segments(a[j-1],a[j],b[(k+2)%3],b[k])
					best = minf(best,pair[0].distance_to(pair[1]))
	return best


func _face_gap(point: Vector3, tri: Array) -> float:
	var plane := Plane(tri[0],tri[1],tri[2])
	var bary := Geometry3D.get_triangle_barycentric_coords(plane.project(point),tri[0],tri[1],tri[2])
	if bary.is_zero_approx() or bary[bary.min_axis_index()] < 0:
		return INF
	return absf(plane.distance_to(point))
