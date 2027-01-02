extends SceneTree

const Settings := preload("res://scripts/game_settings.gd")
const Ocean := preload("res://scripts/ocean_water_system.gd")
var fails := 0


func _initialize():
	run.call_deferred()


func check(ok: bool, label: String):
	if not ok:
		fails += 1
		print("FAIL ",label)


func optics(w: Ocean, cam: Camera3D):
	var prev := 0.
	var depths := [0.,3.,10.,12.,40.,80.,100.,160.]
	var ranges := [60.,57.408,48.,47.745185,28.,18.,17.0625,12.]
	for i in depths.size():
		w.fade = 1.
		w._update_underwater(cam,depths[i])
		var density := cam.environment.fog_density
		check(is_equal_approx(density,2.303/ranges[i]) and density>prev,"fog "+str(depths[i]))
		check(is_equal_approx(w.water.get_shader_parameter("underwater_density"),density),"underside")
		check(is_equal_approx(cam.environment.fog_sky_affect,1.),"full sky fog")
		check(w.horizon_mat.get_shader_parameter("submerged") and is_equal_approx(w.horizon_mat.get_shader_parameter("underwater_density"),density)
			and w.horizon_mat.get_shader_parameter("underwater_blue")==w.water.get_shader_parameter("underwater_blue"),"horizon transmission")
		check((w.beam_mat.get_shader_parameter("shaft_strength")>0.)==(depths[i]<80.),"shaft cutoff")
		check(w.beams.visible==(depths[i]<80.),"beam visibility")
		prev = density
	var tint: Vector3 = w.overlay.material.get_shader_parameter("transmission")
	check(tint.is_equal_approx(Vector3(.30,.52,.74)),"deep tint")
	w.daylight = 0.
	w._process(.25)
	check(not w.shafts.visible and not w.beams.visible,"night")
	w.daylight = 1.


func run():
	var backup := ConfigFile.new()
	var saved := backup.load(Settings.PATH)==OK
	var old := ConfigFile.new()
	old.set_value("graphics","quality_preset",Settings.Quality.LOW)
	old.set_value("core","graphics_ocean_deep",6.)
	old.save(Settings.PATH)
	var game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 18:
		await physics_frame
	var w: Ocean = game.get_node("City/OceanWaterSystem")
	var cfg: Node = game.settings
	check(not cfg.core_value("graphics_marine_particles") and cfg.core_value("graphics_marine_snow_count")==0.,"old low")
	check(cfg.core_value("graphics_ocean_waterline") and cfg.core_value("graphics_ocean_meniscus")==1., "legacy waterline defaults")
	check(Settings.CORE_SETTINGS.graphics_ocean_meniscus.slice(2)==[1.,0.,2.,.05], "meniscus range")
	check(w.get_node("Waterline")==w.waterline and w.waterline.mesh is QuadMesh and w.waterline.material_override==w.split_mat, "split quad")
	check(w.water.get_shader_parameter("opaque_depth")==6.,"old threshold")
	check(Settings.CORE_SETTINGS.graphics_ocean_deep[2]==12.,"new threshold")
	var surface := w.water.shader.code
	check("smoothstep(clear_depth, opaque_depth, path)" in surface and "water_column(min(depth_m,path))" in surface,"independent absorption")
	for mat in [w.split_mat,w.particle_mat,w.fish.material,w.reef.materials[0],w.reef.materials[3],w.light_pass,w.beam_mat,w.water,w.horizon_mat,w.sand]:
		check(not mat.shader.get_shader_uniform_list().is_empty(),"shader "+mat.shader.resource_path)
	var cam := Camera3D.new()
	game.add_child(cam)
	cam.make_current()
	cam.global_position = Vector3(-160,-8,344)
	var base := Environment.new()
	cam.environment = base
	w.daylight = 1.
	w.set_sun(Vector3.UP,Vector3.ONE)
	w.wind_power = 0.
	w.rain_power = 0.
	var mm := w.particles.multimesh
	check(w.particles.layers==1 and w.particles.cast_shadow==0,"particle layer")
	var rays := w.beams.multimesh
	var ribbon := rays.mesh
	check(w.get_node("GodRays")==w.beams and ribbon is QuadMesh and rays.instance_count==81,"beam batch")
	check(w.shafts.mesh.subdivide_width==0 and w.shafts.mesh.subdivide_depth==0,"projection quad")
	for tier in 4:
		cfg.apply_quality_preset(tier)
		w._process(.25)
		check(mm==w.particles.multimesh and mm.visible_instance_count==[0,60,136,240][tier],"pool reuse")
		check(w.particles.visible==(tier>0),"particle visibility")
		if tier>0:
			check(w.particle_mat.get_shader_parameter("snow_count")==[0,48,112,192][tier],"snow")
		var params: Vector4 = w.fish.material.get_shader_parameter("reef_optics")
		check(params==w.reef.materials[0].get_shader_parameter("reef_optics") and (params.z>0.)==(tier==1),"reef caustics")
		check((w.light_pass.get_shader_parameter("caustics_strength")>0.)==(tier>=2),"projection")
		check(not w.fish.pos.is_empty() and not w.reef.anchors.coral.is_empty(),"fish hosts")
		check(w.shafts.visible==(tier>=2) and w.beams.visible==(tier>=2),"preset visibility")
		check(w.beams.multimesh==rays and rays.visible_instance_count==[25,25,49,81][tier],"beam budget")
	var tide := w.tide_offset
	w.tide_offset += .37
	cam.global_position.x += 3.1
	w._update_underwater(cam,8.)
	check(is_equal_approx(w.beam_mat.get_shader_parameter("surface_y"),w.live_sea_level),"beam tide")
	check(is_equal_approx(w.light_pass.get_shader_parameter("surface_y"),w.live_sea_level),"projection tide")
	check(w.beams.multimesh==rays and rays.mesh==ribbon,"reuse after movement")
	cam.global_position.x -= 3.1
	w.tide_offset = tide
	optics(w,cam)
	check(not w.waterline.visible,"deep split hidden")
	var local_y := w.get_water_height_at(cam.global_position)
	for offset in [.2, -.2, -.02, 0., .02]:
		cam.global_position.y = local_y + offset
		w._update_view(0.)
		check(w.waterline.visible,"near split "+str(offset))
		if offset == 0.:
			check(w.submerged and w.fade==0. and not w.overlay.visible and cam.environment.fog_density==0., "split hysteresis and clear air")
	check(not w.submerged,"surfaced")
	cfg.set_core_value(false,"graphics_ocean_waterline")
	w._update_view(0.)
	check(not w.waterline.visible,"disable split")
	cfg.set_core_value(true,"graphics_ocean_waterline")
	cam.global_position.y = -8.
	w._process(.25)
	var fluid := preload("res://scripts/surgery/water_suspension.gd").new()
	var city := game.get_node("City") as Node3D
	var was_visible := city.visible
	city.show()
	var anchor := Vector3(1100,w.live_sea_level-.5,1100)
	check(w.is_visible_in_tree() and w.get_water_height_at(anchor)>anchor.y,"active ocean")
	fluid.sample(w,anchor,1./60.)
	check(fluid.immersion>0. and fluid.immersion<.2,"smooth entry")
	for i in 90:
		fluid.sample(w,anchor,1./60.)
	check(fluid.gravity_scale<.02 and fluid.retention<.95 and fluid.drift.length()>0.,"suspension")
	cfg.set_core_value(false,"organ_water_suspension")
	for i in 120:
		fluid.sample(w,anchor,1./60.)
	check(fluid.gravity_scale==1. and fluid.retention==1. and fluid.drift==Vector3.ZERO,"dry recovery")
	cfg.set_core_value(true,"organ_water_suspension")
	fluid.sample(w,anchor,1./60.)
	for i in 120:
		fluid.sample(w,anchor+Vector3.UP,1./60.)
	check(fluid.immersion==0.,"exit water")
	city.visible = was_visible
	w._process(.25)
	for point in [Vector2(1100,1100),Vector2(-1550,1200),Vector2(-1600,-1250),Vector2(1100,-1200)]:
		var depth := Ocean.SEA-w._bed_height(point.x,point.y)
		print("far depth ",point," = ",depth)
		check(absf(depth-160.)<.1,"deep basin "+str(point))
	var apron := w.get_node("SeabedApron") as MeshInstance3D
	check(apron.get_aabb().size.x>5000. and apron.material_override==w.sand,"continuous outer bed")
	for node in game.get_node("City/Model").find_children("*","MeshInstance3D",true,false):
		if node.visible and node.mesh:
			var box: AABB = node.global_transform*node.get_aabb()
			if box.position.y<Ocean.SEA and maxf(box.size.x,box.size.z)>1200.:
				print("large submerged model ",node.name," ",box)
	cam.global_position = Vector3(1100,-100,1100)
	w._process(.25)
	check(not w.shafts.visible and w.horizon_mat.get_shader_parameter("submerged"),"deep ocean projection idle")
	cam.global_position = Vector3(-160,-8,344)
	var other := Camera3D.new()
	game.add_child(other)
	other.make_current()
	other.global_position = w.city_pools.basins[0].frame.origin - Vector3.UP*.4
	w._process(.25)
	check(not w.waterline.visible and cam.environment==base and w.camera==other and not w.particles.visible,"switch to pool")
	check(w.light_pass.get_shader_parameter("pool_view")==true and is_equal_approx(other.environment.fog_density,2.303*(1.+.9*smoothstep(0.,9.,.4))/60.),"pool optics")
	cam.make_current()
	w._process(.25)
	check(other.environment==null and w.particles.visible,"restore sea")
	cfg.set_numeric_input_mode(true)
	var edits := {"graphics_ocean_meniscus":1.35,"organ_water_drag":7.5,"organ_water_buoyancy":.96,"graphics_underwater_shaft_quality":2.,"graphics_marine_snow_count":37.,"graphics_marine_bubble_count":9.,"graphics_underwater_depth_tint":.65,"graphics_ocean_deep":8.2}
	for key in edits:
		var control: Control = game._hud._core_controls[key]
		check(control.get_meta("numeric_setting",{}).get("key")==key and control.get_node("NumericInputTap").visible,"赋值 "+key)
		game._hud.numeric_input._apply_range(edits[key],control)
		check(cfg._core_normalize(key,500.)==Settings.CORE_SETTINGS[key][4],"upper bound")
	w._process(.25)
	check(is_equal_approx(w.split_mat.get_shader_parameter("meniscus_strength"),1.35),"meniscus uniform")
	check(mm.visible_instance_count==46,"manual counts")
	cfg.load_cfg()
	for key in edits:
		check(is_equal_approx(cfg.core_value(key),edits[key]),"reload "+key)
	check(cfg.quality_preset==Settings.Quality.CUSTOM,"custom")
	cfg.set_core_value(false,"graphics_marine_particles")
	w._process(.25)
	check(mm.visible_instance_count==0 and not w.particles.visible,"toggle")
	cfg.apply_quality_preset(2)
	w._process(.25)
	check(mm.visible_instance_count==136,"preset reset")
	cam.global_position.y = 2.
	w._process(.25)
	check(not w.horizon_mat.get_shader_parameter("submerged"),"air horizon")
	check(not w.waterline.visible and mm.visible_instance_count==0 and cam.environment==base and w.camera==null,"air cleanup")
	game.free()
	old.set_value("graphics","quality_preset",Settings.Quality.CUSTOM)
	old.set_value("core","graphics_ocean_deep_bed",false)
	old.set_value("core","graphics_ocean_deep",8.2)
	old.save(Settings.PATH)
	game = load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	for i in 18:
		await physics_frame
	w = game.get_node("City/OceanWaterSystem")
	check(not w.deep_bed and w.reef.materials.is_empty() and w.fish.pos.is_empty(),"legacy bed")
	check(game.settings.core_value("graphics_marine_snow_count")==112. and is_equal_approx(w.water.get_shader_parameter("opaque_depth"),8.2),"old custom")
	cam = Camera3D.new()
	game.add_child(cam)
	cam.global_position = Vector3(500,-6,100)
	cam.make_current()
	w._process(.25)
	check(w.particles.visible and w.overlay.visible,"legacy optics")
	game.free()
	if saved:
		backup.save(Settings.PATH)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("gb215_underwater_check: fails=",fails)
	quit(int(fails>0))
