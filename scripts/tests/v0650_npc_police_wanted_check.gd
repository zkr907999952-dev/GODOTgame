extends SceneTree

const Agent = preload("res://scripts/npc/npc_agent.gd")
const Settings = preload("res://scripts/game_settings.gd")
var sp := preload("res://scripts/npc/npc_spawner.gd").new()
var police := sp.police
var map := preload("res://scripts/map_view.gd").new()
var settings := Settings.new()
var fails := 0

class Target extends CharacterBody3D:
	var health := CharacterHealth.new()

	func apply_damage(amount: float, info: Dictionary) -> void:
		health.apply_damage(amount, info)

var target := Target.new()


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		fails += 1
		push_error("FAIL " + label)


func build_streets() -> void:
	var g := sp.graph
	g.zones = []
	for i in 12:
		var dir := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 12.)
		for distance in [0., 100.]:
			var pos: Vector3 = dir * distance
			g._cells.get_or_add(g._cell(pos), []).append(g.positions.size())
			g.positions.append(pos)
			g._links.append(PackedInt32Array([2*i + (1 if distance == 0. else 0)]))
			g._kinds.append("sidewalk")


func check_settings() -> void:
	var saved := Settings.new()
	var values := {"police_rate":3., "police_spread":6., "police_delay":1.2,
		"police_damage":10, "police_reserve":30, "police_cap":4, "police_interval":7.,
		"wanted_radius":80, "wanted_cooldown":10., "wanted_shrink":4.}
	var hud := preload("res://scripts/hud.gd").new()
	hud._npc_box = VBoxContainer.new()
	root.add_child(hud._npc_box)
	hud.add_child(hud.numeric_input)
	hud.add_child(hud.pair_menu)
	hud.pair_menu.setup(hud)
	hud._build_npc_controls(settings)
	for group in ["npc_watch", "npc_recruitment"]:
		check(hud._core_groups.has(group) and not hud._core_groups[group].visible, "collapsed " + group)
	var sliders := {}
	for child in hud._npc_box.find_children("*", "HSlider", true, false):
		if child is HSlider and child.has_meta("numeric_setting"):
			sliders[str(child.get_meta("numeric_setting").key)] = child
	for key: String in values:
		var slider := sliders.get("set_npc_" + key) as HSlider
		check(slider != null, "numeric metadata " + key)
		if slider:
			slider.value = values[key]
	check(police.rate == 3. and police.damage == 10 and police.reserve == 30 and police.cap == 4
		and police.radius == 80 and police.cooldown == 10. and police.shrink == 4., "live settings")
	settings.set_npc_police(false)
	settings.set_npc_wanted_map(false)
	saved.load_cfg()
	check(not saved.npc_police and not saved.npc_wanted_map, "persistent toggles")
	for key: String in values:
		check(saved.get("npc_" + key) == values[key], "persistent " + key)
	hud._npc_box.free()
	hud.free()
	saved.clock.free()
	saved.free()


func run() -> void:
	var existed := FileAccess.file_exists(Settings.PATH)
	var original := FileAccess.get_file_as_bytes(Settings.PATH) if existed else PackedByteArray()
	root.add_child(map)
	root.add_child(sp)
	sp.set_physics_process(false)
	root.add_child(target)
	target.add_child(target.health)
	target.health.max_hp = 1000
	target.health.reset(1000)
	target.collision_layer = 2
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.position.y = 1.
	target.add_child(shape)
	var ground := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(floor_shape)
	root.add_child(ground)
	sp.setup(target, map)
	sp.rng.seed = 650
	build_streets()
	settings.changed.connect(police.configure.bind(settings))
	police.configure(settings)
	await physics_frame
	await physics_frame
	check(police.enabled and police.show_map and police.cap == 6, "defaults")
	for preset in ["female:police_f", "female:police_f2", "male:Police"]:
		check(Agent.police_identity("", {"preset":preset}), preset)
	check(sp._place("female", Vector3.BACK*5, 0, "police", false).ok, "place officer")
	check(sp._place("male", Vector3.RIGHT*2, 0, "worker", false).ok, "place victim")
	var cop := sp.agents[0]
	var victim := sp.agents[1]
	check(cop.hp == 100 and cop.on_duty and cop.reserve == 60 and cop.magazine == 15, "loadout")
	await physics_frame
	await physics_frame
	cop.flee(target.position)
	cop.surrender(target.position)
	check(cop.state == Agent.State.IDLE, "resists panic")
	victim.apply_damage(1., {"attacker":ground})
	check(police.remaining == 0., "non-player")
	cop.rotation.y = PI
	victim.apply_damage(1., {"attacker":target})
	check(police.remaining == 0., "unseen")
	cop.rotation.y = 0.
	victim.apply_damage(12., {"attacker":target, "kind":"punch"})
	check(police.remaining == 90. and police.center == victim.position, "crime origin")
	check(cop.drawn and cop.pistol.visible and cop.pistol.get_parent().bone_name == "hand_r", "hand attachment")
	map.open(Vector3.ZERO, target.position)
	check(map._ring.visible and map._ring.scale.x == 90. and map._vis_half().y >= 90., "map ring")
	var color: Color = map._ring.mesh.material.albedo_color
	map._flash.timeout.emit()
	check(map._ring.mesh.material.albedo_color != color, "flash")
	settings.set_npc_wanted_map(false)
	check(not map._ring.visible and police.remaining > 0., "display only")
	settings.set_npc_wanted_map(true)
	map.close()
	check(not map._ring.visible and map._flash.is_stopped(), "closed")
	police.center = Vector3.RIGHT*110.
	police.outside = 18.
	police.tick(.1, target.position)
	check(not cop.drawn and police.center == target.position and police.outside == 0., "outside officer reports only")
	sp.set_reactions(false, false)
	sp._sense(.1, target.position)
	check(cop.drawn, "inside engages independently of panic")
	check(police.cone(0.) == 4. and police.cone(25.) == 8., "spread")
	sp.auto_enabled = false
	var previous := -100
	var shots := 0
	var pauses := 0
	for frame in 500:
		cop.advance_animation(.1)
		var ammo := cop.magazine
		var hp := target.health.hp
		police.tick(.1, target.position)
		if cop.magazine < ammo:
			shots += 1
			check(frame >= 7 and frame - previous >= 5, "reaction and rate")
			if frame - previous >= 15 and previous >= 0:
				check(frame - previous <= 25, "burst pause")
				pauses += 1
			check(hp - target.health.hp in [0.,8.], "damage")
			previous = frame
		if cop.reload_left > 0.:
			break
	check(shots == 15 and pauses >= 4 and target.health.hp < 1000, "bursts hit player")
	for i in 19:
		cop.advance_animation(.1)
		police.tick(.1, target.position)
	check(cop.magazine == 0 and cop.reserve == 60, "reload blocks fire")
	police.tick(.1, target.position)
	check(cop.reserve == 45 and cop.magazine >= 14, "reload transfer")
	cop.magazine = 0
	cop.reserve = 0
	police.tick(.1, target.position)
	check(cop.state == Agent.State.FLEE and not cop.drawn, "empty retreat")
	cop.end_reaction()
	cop.magazine = 1
	cop.apply_damage(69., {})
	check(cop.state != Agent.State.FLEE, "31 hp")
	cop.apply_damage(1., {})
	check(cop.state == Agent.State.FLEE, "30 hp")
	sp.auto_enabled = true
	sp.population_cap = 7
	check(sp._place("male", Vector3.RIGHT * 50., 0, "worker", false).ok, "distant civilian")
	police.spawn_time = 0.
	police.tick(7.9, target.position)
	check(sp.agents.size() == 3, "spawn delay")
	for i in 6:
		police.tick(8., target.position)
	check(police.count_officers() == 6 and sp.agents.size() == 7, "six cap")
	for a in sp.agents:
		if a.reinforcement:
			check(is_equal_approx(a.position.length(), 90.) and a.lod != Agent.LOD.NEAR, "walkable edge")
	target.position = Vector3.RIGHT*150.
	police.tick(15., target.position)
	check(police.remaining == 90., "grace")
	police.tick(5., target.position)
	check(police.remaining == 60., "shrinking")
	police.tick(10., target.position)
	check(police.remaining == 0. and map._wanted_radius == 0., "expired")
	target.position = Vector3.ZERO
	cop.rotation.y = 0.
	var gun := preload("res://scripts/weapons/ballistics.gd").new()
	root.add_child(gun)
	gun.decals_enabled = false
	gun.shooter = target
	gun._apply_combat_hit({"id":"pistol"}, victim, victim.position + Vector3.UP, Vector3.RIGHT,
		victim, {"part":"head"})
	gun.free()
	check(victim.is_dead() and police.remaining == 90., "lethal witness")
	police.reset()
	check(sp._place("female", Vector3.LEFT * 2, 0, "worker", false).ok, "vehicle victim")
	var struck := sp.agents.back() as Agent
	struck.vehicle_hit(Vector3.RIGHT * 6., 1., target)
	check(police.remaining == 90. and police.center == struck.position, "vehicle witness")
	settings.set_npc_police_cap(1)
	check(cop.on_duty and not sp.agents[2].on_duty, "lower cap live")
	settings.set_npc_police(false)
	check(police.remaining == 0. and not cop.on_duty, "disabled")
	sp.clear_all()
	var reused := sp._acquire()
	check(reused == cop and not reused.officer and not reused.drawn and not reused.pistol
		and reused.hp == 100. and reused.reserve == 60 and reused.reload_left == 0., "pool reset")
	check_settings()
	if existed:
		var file := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		file.store_buffer(original)
		file.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	settings.clock.free()
	settings.free()
	sp.free()
	map.free()
	target.free()
	ground.free()
	print("v0650_npc_police_wanted_check: fails=", fails)
	quit(int(fails > 0))
