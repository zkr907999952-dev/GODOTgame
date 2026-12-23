extends SceneTree

# Boundary angles and the legacy two-argument input can be tested without a scene.
const Combat := preload("res://scripts/melee_combat.gd")
var face_expression = null
var fails := 0


func clear_dance() -> void:
	pass


func _initialize() -> void:
	var m := Combat.new()
	for degrees in [-17.99, -18.0, -42.0, -42.01]:
		var expected := Combat.Style.BODY
		if degrees > -18:
			expected = Combat.Style.BOXING
		elif degrees < -42:
			expected = Combat.Style.HAMMER
		for i in 4:
			var slot := i if expected == Combat.Style.BOXING else i % 2
			if not m.press(self, false, deg_to_rad(degrees)) or m.style != expected or m.current != Combat.PUNCH[slot]:
				push_error("FAIL routing at %s, slot %s" % [degrees, i])
				fails += 1
			var c: Dictionary = m._clip
			var e: Dictionary = c.events
			if not (is_equal_approx(m.windup(), c.dur * 0.25) and e.hit[0] < e.apex
					and is_equal_approx(e.hit[1]-e.apex, c.dur * 0.09)
					and is_equal_approx(e.cancel[0], c.dur * 0.59) and e.cancel[1] == c.dur):
				push_error("FAIL timing " + m.current)
				fails += 1
			m.tick(self, e.hit[1], true)
			if m.press(self, false):
				push_error("FAIL early cancel")
				fails += 1
			m.tick(self, c.dur, true)
	if not m.press(self, false) or m.style != Combat.Style.BOXING:
		push_error("FAIL legacy input")
		fails += 1
	print("v0595_check: fails=", fails)
	quit(int(fails > 0))
