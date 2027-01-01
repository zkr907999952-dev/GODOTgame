extends Node3D
## Short mono PCM samples, shared by all emitters. No mixer-thread scripting.
var cfg: Dictionary
var loops: Array[AudioStreamPlayer3D] = []
var effects := {}
var samples := {}
var cooldown := {}


func _sample(kind: String) -> AudioStreamWAV:
	if samples.has(kind):
		return samples[kind]
	var wav := AudioStreamWAV.new()
	wav.mix_rate = 11025
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	var count := 11025 if kind == "engine" else 3308
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 202
	var noise := 0.
	for i in count:
		var x := float(i) / count
		var t := TAU * i / wav.mix_rate
		var sample := 0.
		match kind:
			"engine":
				sample = (.42*sin(64*t) + .23*sin(128*t) + .1*sin(192*t)) * (.8 + .2*sin(16*t))
			"honk":
				sample = .38*sin(410*t) + .31*sin(495*t) + .13*sin(820*t)
			"squeal":
				sample = .46*sin(t*(1450.-340.*x) + 1.3*sin(38*t)) + .19*rng.randf_range(-1.,1.)
			"impact":
				noise = .67*noise + .33*rng.randf_range(-1.,1.)
				sample = (.51*sin(90*t) + noise) * exp(-6.*x)
		if kind != "engine":
			sample *= minf(1., minf(x*60., (1.-x)*8.))
		bytes.encode_s16(i*2, int(clampf(sample,-1.,1.)*32767.))
	wav.data = bytes
	if kind == "engine":
		wav.loop_end = count
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	samples[kind] = wav
	return wav


func _player(kind: String) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = _sample(kind)
	player.max_distance = 60.
	player.unit_size = 5.
	add_child(player)
	return player


func horn(pos: Vector3) -> void:
	effect("honk", pos)


func effect(kind: String, pos: Vector3) -> void:
	if not cfg.sound or not cfg[kind] or cfg[kind+"_gain"] <= 0.:
		return
	var now := Time.get_ticks_msec()
	if now < cooldown.get(kind, 0):
		return
	cooldown[kind] = now + (800 if kind == "honk" else 350)
	if not effects.has(kind):
		effects[kind] = _player(kind)
	var player: AudioStreamPlayer3D = effects[kind]
	player.position = pos
	player.volume_db = linear_to_db(.6 * cfg[kind+"_gain"])
	player.play()


func update(near: Array) -> void:
	var used := 0
	if cfg.sound and cfg.engine and cfg.engine_gain > 0.:
		for car in near:
			if used >= cfg.loop_cap:
				break
			if car.crashed or car.parked:
				continue
			if used == loops.size():
				loops.append(_player("engine"))
			var player := loops[used]
			var speed := clampf(car.speed / 22., 0., 1.)
			player.position = car.pose.origin
			player.pitch_scale = .83 + speed + car.model*.018
			player.volume_db = linear_to_db((.09 + speed*.09)*cfg.engine_gain)
			if not player.playing:
				player.play(used*.071)
			used += 1
	for i in range(used, loops.size()):
		if loops[i].playing:
			loops[i].stop()
	for kind in effects:
		if not cfg.sound or not cfg[kind] or cfg[kind+"_gain"] <= 0.:
			effects[kind].stop()


func clear() -> void:
	for player in loops:
		player.stop()
	for player in effects.values():
		player.stop()
	cooldown.clear()
