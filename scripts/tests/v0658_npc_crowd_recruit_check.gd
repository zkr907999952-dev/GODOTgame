extends "res://scripts/tests/v0647_npc_damage_check.gd"

const Clones = preload("res://scripts/companion_system.gd")
const Game = preload("res://scripts/game_root.gd")
const Hud = preload("res://scripts/hud.gd")

class Host extends Node:
	var npc_spawner: Node
	func switch_map() -> void:
		pass


class ContextHud extends Hud:
	func _ready() -> void:
		set_process(false)
		add_child(numeric_input)
		var layer := Control.new()
		add_child(layer)
		_build_health_ui(layer)
		touch_ui = true

	func press(title: String) -> bool:
		_refresh_npc_context(true)
		pair_menu._layout_actions()
		for b in _npc_context.get_children():
			if b.visible and b.text == title and b.custom_minimum_size.y >= 48:
				b.pressed.emit()
				return true
		return false


class Walker extends CharacterBody3D:
	var input_locked := false
	func is_swimming() -> bool:
		return false


func run() -> void:
	hero.free()
	hero = Walker.new()
	root.add_child(hero)
	root.add_child(sp)
	root.add_child(gun)
	gun.set_physics_process(false)
	sp.setup(hero)
	sp.set_physics_process(false)
	sp.graph.load_graph()
	sp.graph._boxes.clear()
	sp.rng.seed = 658
	var host := Host.new()
	host.npc_spawner = sp
	root.add_child(host)
	var hud := ContextHud.new()
	host.add_child(hud)
	var social := sp.social
	var clones := Clones.new()
	root.add_child(clones)
	clones.player = hero
	social.clones = clones
	clones.interaction_started.connect(social.started)
	box(Vector3(0,-.1,0),Vector3(80,.2,80))
	var s := preload("res://scripts/game_settings.gd").new()
	var cfg := ConfigFile.new()
	cfg.set_value("core", "npc_watch", false)
	cfg.set_value("core", "npc_companion_max", 6.)
	s._load_core(cfg)
	check(not s.core_value("npc_watch") and s.core_value("npc_companion_max") == 6., "saved controls")
	check(s.core_value("npc_recruit_range") == 2.2 and s.core_value("npc_crowd_radius") == 25, "defaults")
	s.clock.free()
	s.free()
	var wall := box(Vector3(0,1,-4),Vector3(2,3,.2))
	var a := spawn(Vector3(0,0,-7))
	a.rotation.y = PI
	var b := spawn(Vector3(6,0,0), false)
	b.rotation.y = PI/2
	var cam := Camera3D.new()
	hero.add_child(cam)
	cam.position.y = 1.5
	await physics_frame
	check(Agent.recruit_chance("male", {}, {}) == .3 and Agent.recruit_chance("female", {}, {}) == .4, "base odds")
	check(is_equal_approx(Agent.recruit_chance("female", {"parts":["female:Crop","female:Mini"]}, {}), .7), "outfit")
	clones.interaction_started.emit("mutual_caress_1")
	social.tick(.1)
	check(not social.watching.has(a) and b.state == Agent.State.WATCH, "occlusion and witness")
	wall.free()
	await physics_frame
	sp.vision.distance = 5.
	social.started("pair_fisting_1")
	social.tick(.1)
	check(not social.watching.has(a), "vision range")
	sp.vision.distance = 30.
	social.started("pair_fisting_1")
	social.tick(.1)
	check(a.state == Agent.State.WATCH and a._direction.z > 0. and social.watching[a].slot != social.watching[b].slot, "ring")
	var before := a.position.z
	for frame in 12:
		sp._tick_agents(DT, hero.position)
	check(a.position.z > before, "walk to ring")
	b.flee(Vector3.ZERO)
	hero.position.x = 2.5
	social.tick(.1)
	check(not social.watching.has(b) and social.watching[a].anchor == hero.position, "panic and follow")
	social.tick(10.)
	social.started("mutual_caress_1")
	social.tick(.1)
	check(social.watching.has(a) and social.watching[a].left >= 20., "renewed interest")
	hero.position.x = 16.
	social.tick(.1)
	check(not social.watching.has(a), "follow limit")
	hero.position.x = 2.5
	a.look_at(hero.position)
	social.started("mutual_caress_1")
	social.tick(.1)
	check(social.watching.has(a), "new event")
	social.tick(26.)
	check(social.watching.is_empty(), "expiry")
	hero.position = Vector3.ZERO
	a.position = Vector3(0,0,-2)
	a.recruitable = true
	sp.core_options.npc_recruit = false
	social.tick(.1)
	check(not social.candidate, "recruitment disabled")
	sp.core_options.npc_recruit = true
	social.tick(.1)
	check(social.candidate == a and a.state == Agent.State.ATTEND, "attend")
	check(hud.press("招募伙伴"), "touch recruit")
	a.manual = false
	sp._trim()
	a.update_lod(50000.)
	check(a.recruited and sp.agents.has(a) and a.lod == Agent.LOD.NEAR and a.character.visible, "persistent near")
	var ticks := [0]
	a.animation_tick.connect(func(_dt): ticks[0] += 1)
	for i in 6:
		a.advance_animation(DT)
	check(ticks[0] == 6, "frame rate")
	social.tick(.1)
	check(hud.press("互动") and hud.press("交谈"), "touch menu")
	a.advance_animation(DT)
	check(a.player.current_animation == "life/talk", "interaction")
	hero.position.x = 6.
	social.tick(.1)
	check(a.state == Agent.State.FOLLOW and not a._direction.is_zero_approx(), "follow")
	social.depart()
	sp.set_city_active(false)
	hero.position.x = 15.
	social.arrive()
	check(a.is_visible_in_tree() and a.position.distance_to(hero.position) < 3. and not b.visible, "room")
	social.depart()
	sp.set_city_active(true)
	hero.position = Vector3.ZERO
	social.arrive()
	check(a.position.length() < 3., "city")
	sp.set_physics_process(false)
	a.position = Vector3(0,0,-2)
	social.tick(.1)
	check(hud.press("解除伙伴"), "touch dismiss")
	check(not a.recruited and a.state == Agent.State.WITHDRAW, "dismiss")
	a._react(3.)
	a.recruitable = false
	social.tick(.1)
	check(not social.candidate, "peaceful roll rejected")
	a.surrender(hero.position)
	a._reaction_left = .1
	social.tick(.1)
	check(a._reaction_left >= .7 and social.candidate == a, "hold surrender")
	check(hud.press("强制招募"), "touch forced recruit")
	check(a.recruited and a.state == Agent.State.FOLLOW, "force")
	a.apply_damage(200., {})
	check(not a.recruited and social.count() == 0, "death")
	sp.clear_all()
	print("v0658_npc_crowd_recruit_check: fails=", fails)
	quit(int(fails > 0))
