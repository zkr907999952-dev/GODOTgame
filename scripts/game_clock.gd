extends Node

signal minute_changed(minute: int)
signal hour_changed(hour: int)
signal sought
signal checkpoint

var core_options: Dictionary = {}
var weather := preload("res://scripts/weather_controller.gd").new()
var day := 1
var seconds := 43200.0
var speed := 1.0
var _sample := 0
var _elapsed := 0.
var _background := false


func _number(cfg: ConfigFile, key: String, fallback: float) -> float:
	var v = cfg.get_value("time", key, fallback)
	return float(v) if (v is float or v is int) and is_finite(v) else fallback


func read_config(cfg: ConfigFile):
	weather.read_config(cfg)
	day = int(clampf(_number(cfg,"day",1),1,10000000))
	seconds = clampf(_number(cfg,"seconds",43200),0,86399.999)
	speed = clampf(_number(cfg,"speed",1),0,60)


func write_config(cfg: ConfigFile):
	weather.write_config(cfg)
	cfg.set_value("time","day",day)
	cfg.set_value("time","seconds",seconds)
	cfg.set_value("time","speed",speed)


func seek(minutes: int):
	seconds = clampi(minutes,0,1440)*60.
	if seconds >= 86400.:
		seconds = 0.
		day += 1
	_sample = 0
	sought.emit()
	checkpoint.emit()


func set_speed(value: float):
	speed = clampf(value,0,60)
	_sample = 0
	checkpoint.emit()


func advance(real_seconds: float):
	if real_seconds > 0.:
		weather.advance(real_seconds,speed)
	if speed == 0. or real_seconds <= 0. or not core_options.get("clock_progress", true):
		return
	var before := int(seconds/60.)
	seconds += real_seconds*60.*speed
	var after := int(seconds/60.)
	day += int(seconds/86400.)
	seconds = fmod(seconds,86400.)
	if minute_changed.has_connections() or hour_changed.has_connections():
		for m in range(before+1,after+1):
			minute_changed.emit(m%1440)
			if m%60 == 0:
				hour_changed.emit(int(m/60.)%24)


func _process(_delta):
	var now := Time.get_ticks_usec()
	if not _background and _sample:
		var dt := (now-_sample)*.000001
		advance(dt)
		_elapsed += dt
		if _elapsed >= 60.:
			_elapsed = 0.
			checkpoint.emit()
	_sample = now


func _notification(what):
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_background = true
		checkpoint.emit()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_background = false
		_sample = 0
	elif what == NOTIFICATION_UNPAUSED:
		_sample = 0
