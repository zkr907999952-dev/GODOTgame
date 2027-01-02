extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
const Reef := preload("res://scripts/reef_scatter.gd")
var fails := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		print("FAIL ",label)


func placement(water: Ocean):
	var reef := water.reef
	check(reef.population == reef.generate(water,215),"seed 215")
	var occupied: Array[Vector3] = []
	for k in Reef.TYPES.size():
		var limits: Vector4 = Reef.LIMITS[k]
		var sample := 0
		for entry in reef.population[k]:
			var t: Transform3D = entry[1]
			var p := t.origin
			var xz := Vector2(p.x,p.z)
			var depth := Ocean.SEA-p.y
			var slope := rad_to_deg(acos(reef.normal_at(water,xz).y))
			check(is_equal_approx(water._bed_height(p.x,p.z),p.y) and depth >= limits.x and depth <= limits.y and slope >= limits.z and slope <= limits.w,"habitat")
			check(not water.city_pools.at(p.x,p.z) and not reef.reserved(xz) and Reef.Spawn.zone_at(p)>=2,"navigation")
			check(depth-Reef.HEIGHT[k]*t.basis.y.length() >= Reef.CLEARANCE,"storm trough")
			var radius: float = Reef.RADIUS[k]*t.basis.y.length()
			for other in occupied:
				if xz.distance_to(Vector2(other.x,other.y))+.0001 < radius+other.z:
					check(false,"overlap")
					break
			occupied.append(Vector3(p.x,p.z,radius))
			if Reef.SHOWCASE.has_point(xz):
				sample += 1
				check(absf(p.x+160.)>=11.2,"open water")
		check(sample>0,"showcase "+Reef.TYPES[k])
		print(Reef.TYPES[k]," sample=",sample," world=",reef.population[k].size())
	check(water.sand.get_shader_parameter("coast_sand") != null and water.sand.get_shader_parameter("reef_rock") != null,"bed maps")


func run():
	var backup := ConfigFile.new()
	var saved := backup.load(Settings.PATH)==OK
	var old := ConfigFile.new()
	old.set_value("graphics","quality_preset",Settings.Quality.LOW)
	old.save(Settings.PATH)
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 18:
		await physics_frame
	var water: Ocean = game.get_node("City/OceanWaterSystem")
	var reef := water.reef
	var cfg: Node = game.settings
	check(cfg.core_value("graphics_reef_count")==72. and cfg.core_value("graphics_reef_sway")==.5,"old low")
	check(reef.get_child(0).visibility_range_end==24., "migrated tier applied on bind")
	placement(water)
	var batches := reef.batches.keys()
	for tier in 4:
		cfg.apply_quality_preset(tier)
		var totals := [0,0,0]
		var triangles := 0
		for node: MultiMeshInstance3D in batches:
			var kind: int = reef.batches[node].x
			var mm := node.multimesh
			check(node.layers==1 and node.cast_shadow==0 and node.extra_cull_margin>=.39,"render flags")
			check(node.visibility_range_end==[24.,32.,45.,55.][tier] and node.lod_bias<=1.,"LOD")
			totals[0 if kind<4 else (1 if kind<6 else 2)] += mm.visible_instance_count
			triangles += mm.visible_instance_count*mm.mesh.get_faces().size()/3
		print("tier ",tier," totals=",totals," tris=",triangles)
		check(totals==[[72,24,24],[180,60,48],[360,120,72],[600,200,96]][tier],"quota")
		check(reef.anchors.anemone.size()>0 and reef.anchors.coral.size()>0,"hosts")
		check(reef.batches.keys()==batches,"reuse")
	cfg.set_numeric_input_mode(true)
	var edits := {"graphics_reef_count":137.,"graphics_reef_sway":1.35}
	for key in edits:
		var control: Control = game._hud._core_controls[key]
		check(control.get_meta("numeric_setting",{}).get("key")==key and control.get_node("NumericInputTap").visible,"赋值 "+key)
		game._hud.numeric_input._apply_range(edits[key],control)
	cfg.set_core_value(false,"graphics_reef_enabled")
	check(not reef.visible and reef.anchors.anemone.is_empty(),"disable")
	cfg.load_cfg()
	for key in edits:
		check(is_equal_approx(cfg.core_value(key),edits[key]),"reload "+key)
	check(not cfg.core_value("graphics_reef_enabled") and cfg.quality_preset==Settings.Quality.CUSTOM,"custom")
	check(cfg._core_normalize("graphics_reef_count",800.)==600. and cfg._core_normalize("graphics_reef_sway",-1.)==0.,"clamp")
	game.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("gb215_reef_check: fails=",fails)
	quit(int(fails>0))
