extends RefCounted

const NAMES := ["晴天","多云阴天","小雨","雷阵雨","暴风雨","下雪"]
# Coverage, extinction, base, depth, bearing, speed, precipitation, sight range,
# direct transmission, gust amplitude, snow share, wet target, strike min/max, °C.
const PRESETS := [
	[.25,1.,140.,340.,19.,5.,0.,3400.,1.,0.,0.,0.,0.,0.,23.],
	[.78,1.2,130.,410.,45.,6.,0.,2300.,.5,.11,0.,0.,0.,0.,16.],
	[.92,1.5,105.,440.,70.,4.,.28,950.,.21,.13,0.,.67,0.,0.,12.],
	[.86,1.9,120.,620.,345.,10.,.6,720.,.28,.32,0.,.9,10.,26.,19.],
	[1.,2.4,80.,750.,310.,18.,1.,360.,.055,.2,0.,1.,6.,15.,17.],
	[.95,1.3,125.,390.,95.,3.,.48,620.,.24,.18,1.,.12,0.,0.,-3.]]
const LIMITS := [[0,1],[.1,3],[50,600],[100,900],[0,360],[0,24],[0,1],[180,5000],[0,1],[0,.4],[0,1],[0,1],[0,60],[0,60],[-30,50]]
const NEXT := [[1],[0,0,2,2,3],[1,1,3],[2,2,4,1],[3,2],[1,1,2]]
var current := preload("res://scripts/environment_state.gd").Weather.new()
var automatic := true
var flashes := true
var minutes := 45.
var duration := 45.
var progress := 1.
var dwell := 180.
var source := 0
var target := 0
var start := PRESETS[0].duplicate()
var goal := PRESETS[0].duplicate()
var sample := PRESETS[0].duplicate()
var phase := 0.
var rng := RandomNumberGenerator.new()


func _init():
	rng.randomize()
	_apply()


func status() -> String:
	var mode := "自动" if automatic else "手动"
	if progress >= 1.:
		return mode+" · "+NAMES[target]
	return "%s · %s → %s %d%%" % [mode,NAMES[source],NAMES[target],progress*100.]


func select(index: int, instant := false, auto := false):
	automatic = auto
	start = sample.duplicate()
	start[6] = current.precipitation
	source = target
	target = index
	goal = PRESETS[index].duplicate()
	duration = rng.randf_range(30,90) if auto else minutes
	progress = 1. if instant else 0.
	dwell = rng.randf_range(120,300)
	_blend()


func override_value(i: int, value: float):
	automatic = false
	if progress < 1.:
		goal = sample.duplicate()
		goal[6] = current.precipitation
		progress = 1.
	goal[i] = clampf(value,LIMITS[i][0],LIMITS[i][1])
	if i == 6 and goal[10]<.5:
		goal[11] = clampf(goal[6]*2.4,0.,1.)
	_blend()


func advance(dt: float, speed: float):
	phase = fmod(phase+dt,TAU*100.)
	if progress < 1.:
		var rate := speed if automatic else maxf(1.,speed)
		progress = minf(1.,progress+dt*minf(.2,rate/duration))
		_blend()
	elif automatic and speed > 0.:
		dwell -= dt*speed
		if dwell <= 0.:
			var choices: Array = NEXT[target]
			var cold_front := target == 1 and rng.randf() < .18
			select(5 if cold_front else choices[rng.randi_range(0,choices.size()-1)],false,true)
	if progress >= 1.:
		_apply()
	var wet := float(sample[11])*smoothstep(0.,.22,current.precipitation)
	current.wetness = move_toward(current.wetness,wet,dt*(.065 if wet>current.wetness else .009))


func _blend():
	var clearing: bool = goal[6] < start[6]
	var early := smoothstep(0.,.76,progress)
	var late := smoothstep(.29,1.,progress)
	for i in sample.size():
		var t := late if clearing else early
		if i == 6 or i == 11:
			t = early if clearing else late
		elif i == 7 or i == 10:
			t = smoothstep(.1,.9,progress)
		sample[i] = lerpf(start[i],goal[i],t)
	sample[4] = fposmod(rad_to_deg(lerp_angle(deg_to_rad(start[4]),deg_to_rad(goal[4]),late if clearing else early)),360.)
	_apply()


func _apply():
	current.coverage = sample[0]
	current.density = sample[1]
	current.base = sample[2]
	current.thickness = sample[3]
	current.wind = Vector2.from_angle(deg_to_rad(sample[4]))*sample[5]
	current.gust = 1.+sample[9]*(.65*sin(phase*1.3)+.35*sin(phase*.53))
	current.precipitation = sample[6]
	if target == 3 and goal[6] == .6:
		current.precipitation = lerpf(current.precipitation,.6+.25*sin(phase*.32),smoothstep(.55,1.,progress))
	current.visibility = sample[7]
	current.direct = sample[8]
	current.snow_fraction = sample[10]
	current.lightning_interval = Vector2(sample[12],sample[13]) if sample[12]>=6. else Vector2.ZERO
	current.temperature = sample[14]


func write_config(cfg: ConfigFile):
	for key in ["automatic","flashes","target","source","minutes","duration","progress","dwell","start","goal","phase"]:
		cfg.set_value("weather",key,get(key))
	cfg.set_value("weather","wetness",current.wetness)
	cfg.set_value("weather","rng",rng.state)


func _number(cfg: ConfigFile,key: String,fallback: float,lo: float,hi: float) -> float:
	var v = cfg.get_value("weather",key,fallback)
	return clampf(v,lo,hi) if (v is float or v is int) and is_finite(v) else fallback


func read_config(cfg: ConfigFile):
	automatic = not is_same(cfg.get_value("weather","automatic",true),false)
	flashes = not is_same(cfg.get_value("weather","flashes",true),false)
	target = int(_number(cfg,"target",0,0,5))
	source = int(_number(cfg,"source",0,0,5))
	minutes = _number(cfg,"minutes",45,5,90)
	duration = _number(cfg,"duration",45,5,90)
	progress = _number(cfg,"progress",1,0,1)
	dwell = _number(cfg,"dwell",180,0,300)
	phase = _number(cfg,"phase",0,0,TAU*100.)
	current.wetness = _number(cfg,"wetness",0,0,1)
	var saved = cfg.get_value("weather","rng",rng.state)
	if saved is int:
		rng.state = saved
	for key in ["start","goal"]:
		var values: Array = PRESETS[source if key=="start" else target].duplicate()
		var raw = cfg.get_value("weather",key,[])
		if raw is Array and raw.size()==values.size():
			for i in values.size():
				var v = raw[i]
				if (v is float or v is int) and is_finite(v):
					values[i] = clampf(v,LIMITS[i][0],LIMITS[i][1])
		set(key,values)
	_blend()
