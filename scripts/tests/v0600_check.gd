extends SceneTree

const Ocean := preload("res://scripts/ocean_water_system.gd")


func _initialize():
	var ocean := Ocean.new()
	ocean.heights.resize(Ocean.WIDTH * Ocean.ROWS)
	var fails := 0
	var error := 0.
	# Forward displace a vertex, then ask the CPU for height at the shifted XZ.
	for depth in [0., .3, 1.2, 6.]:
		var low := INF
		var high := -INF
		var drift := 0.
		for frame in 1200:
			ocean.clock = frame / 60.
			# Keep the fixture depth relative to the moving sea and isolate Gerstner motion.
			var mean := Ocean.SEA + ocean.tide_offset
			var swash := .245*sin(.93*ocean.clock+.85*depth)*(1.-smoothstep(.25,2.,depth))
			var p := Vector2(360, 100)
			var grid := Vector2i((p-Ocean.ORIGIN)/Ocean.STEP)+Vector2i.ONE*Ocean.BORDER
			var index := grid.y*Ocean.WIDTH+grid.x
			for row in range(-1,2):
				for col in range(-1,2):
					ocean.heights[index+row*Ocean.WIDTH+col] = mean-depth
			var displaced := p
			var rise := 0.
			for wave: Vector4 in Ocean.WAVES:
				var k := Vector2(wave.x, wave.y)
				var phase := k.dot(p) + wave.z * ocean.clock
				var amplitude := wave.w * smoothstep(0., Ocean.SHORE, depth)
				displaced += k.normalized() * (Ocean.CHOP * amplitude * cos(phase))
				rise += amplitude * sin(phase)
			var sampled := ocean.get_water_level_at(displaced.x, displaced.y) - mean - swash
			error = maxf(error, absf(sampled - rise))
			low = minf(low, sampled)
			high = maxf(high, sampled)
			drift = maxf(drift, p.distance_to(displaced))
		print("depth=", depth, " min=", low, " max=", high, " horizontal=", drift)
		fails += int(high > Ocean.SWELL or low < -Ocean.SWELL)
		if depth == 6.:
			fails += int(high - low < .45 or drift < .12)
		if depth <= .3:
			fails += int(high - low > .03)
	print("max height error=", error)
	fails += int(error > .0001)
	# Standalone fixture never calls _build_effects to parent these nodes.
	ocean.overlay.free()
	ocean.shafts.free()
	ocean.free()
	print("v0600_check: fails=", fails)
	quit(int(fails > 0))
