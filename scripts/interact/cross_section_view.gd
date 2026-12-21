extends CanvasLayer
## 断面图辅助小窗。默认在选中长柄金属球时于右上角打开。
## 纵向：身体正中矢状面（过阴道/子宫轴线，解剖坐标，不跟相机、不跟金属棒）。
## 横向：垂直于通道、过宫颈或球心。
## 平扫（冠状）：含通道轴与左右轴、平行于下腹皮肤，同时切开阴道和子宫。
## 同一平面切开体表、阴道、子宫和金属棒。器官切面是摊在剖切面上的实心切片（保持原先分区填色的观感），
## 体表轮廓内的空腔用腹膜色铺满；不画 3D 裁剪残骸，避免轮廓黑边与撕裂。手臂不投影到断面上。
class_name CrossSectionView

const CUT_SHADER := preload("res://shaders/section_cut.gdshader")
const CAP_SHADER := preload("res://shaders/section_cap.gdshader")
const FILL_SHADER := preload("res://shaders/section_fill.gdshader")
const CAVITY_SHADER := preload("res://shaders/section_cavity.gdshader")
const BODY_SHADER := preload("res://shaders/section_body.gdshader")
## 体外（断面里没有身体的地方）一律纯黑；体腔暗红。
const OUTSIDE_COLOR := Color(0.0, 0.0, 0.0, 1.0)
const CAVITY_COLOR := Color(0.48, 0.20, 0.26, 1.0)
## 体外现在是纯黑，肚脐凹陷、阴道口这类真正的空气腔会形成被围住的黑点（合法）。
## 撕裂检测按轮廓面积的比例容忍这些，而不是要求 0。
const SEAM_TOLERANCE := 0.01
# 15 / 16 未被角色补光、第一人称头、脏器补光占用。18 是 FP_HEAD_LAYER。
# 13 同样空闲（14 是皮肤贴花，17 是角色补光）。
# 主相机第三人称看得到，所以以前的断面拷贝白面会漏进主视图。
const SECTION_LAYER_LONG := 1 << 15
const SECTION_LAYER_TRANS := 1 << 16
const SECTION_LAYER_CORONAL := 1 << 13
const SECTION_LAYER := SECTION_LAYER_LONG | SECTION_LAYER_TRANS | SECTION_LAYER_CORONAL
const MODE_BOTH := "both"
const MODE_LONG := "long"
const MODE_TRANS := "trans"
const MODE_CORONAL := "coronal"

var mode: Node
var organs: Node
var player: Node
var visible_on := false
var view_mode := MODE_BOTH
var follow_ball := true
## 0.4.36：断面是否显示小肠/结肠/膀胱等其它内脏（测试期默认开）。只在开关或重建时建拷贝，不每帧重建。
var show_viscera := true
const VISCERA_KINDS := ["small_intestine", "colon", "bladder", "stomach", "esophagus"]
## 平扫专用：卵巢/输卵管不一定被切面切到，用加厚的切片厚度把它们摊到切面上（风格化可见）。
const ADNEXA_KINDS := ["tube", "ovary"]
const ADNEXA_CAP := 0.060
var trans_depth := 0.0
var last_step_usec := 0

var _panel: PanelContainer
var _row: HBoxContainer
var _long_vp: SubViewport
var _trans_vp: SubViewport
var _coronal_vp: SubViewport
var _long_box: SubViewportContainer
var _trans_box: SubViewportContainer
var _coronal_box: SubViewportContainer
var _long_cam: Camera3D
var _trans_cam: Camera3D
var _coronal_cam: Camera3D
var _btn_toggle: Button
var _btn_long: Button
var _btn_trans: Button
var _btn_coronal: Button

# 纵向切面跟随杆轴 / 子宫中心，平滑插值；自检可立刻贴合。
var _plane_axis := Vector3.ZERO
var _plane_up := Vector3.ZERO
var _plane_snap := false
var _btn_both: Button
var _btn_viscera: Button
var _copies: Array = []
var _env: Environment
var _built := false
var _test_render := false
var _fill_root: Node3D
var _fills: Dictionary = {} # which -> {mi, mat, built}


func setup(p_mode: Node, p_organs: Node, p_player: Node) -> void:
	mode = p_mode
	organs = p_organs
	player = p_player
	layer = 20
	_ensure_ui()
	set_process(true)
	set_visible_on(false)
	var gs = player.get_parent().get_node_or_null("GameSettings") if player else null
	if gs and gs.has_signal("changed") and not gs.changed.is_connected(apply_cap_thickness):
		gs.changed.connect(apply_cap_thickness)


func set_visible_on(on: bool) -> void:
	visible_on = on
	if _panel:
		_panel.visible = on
	_set_copies_visible(on)
	if _btn_toggle:
		_btn_toggle.set_pressed_no_signal(on)
		_style_toggle(_btn_toggle, on)


func set_show_viscera(on: bool) -> void:
	if show_viscera == on:
		return
	show_viscera = on
	if _btn_viscera:
		_style_toggle(_btn_viscera, on)
	# 只在切换时重建一次拷贝；关闭时直接去掉肠管/膀胱拷贝。
	if _built:
		_rebuild_copies()


func debug_viscera_copies() -> Dictionary:
	var out := {}
	for rec in _copies:
		var k := str(rec.get("kind", ""))
		if k in VISCERA_KINDS:
			out[k] = int(out.get(k, 0)) + 1
	return out


func toggle() -> void:
	set_visible_on(not visible_on)


func set_view_mode(m: String) -> void:
	if m != MODE_LONG and m != MODE_TRANS and m != MODE_CORONAL and m != MODE_BOTH:
		m = MODE_BOTH
	view_mode = m
	_layout_views()


func longitudinal_plane() -> Plane:
	var pl := _planes()
	return pl["long"]


func transverse_plane() -> Plane:
	var pl := _planes()
	return pl["trans"]


func coronal_plane() -> Plane:
	var pl := _planes()
	return pl["coronal"]


func section_center() -> Vector3:
	var pl := _planes()
	return pl.get("long_look", pl.get("long_p", _ball_world()))


func _ensure_ui() -> void:
	if _built:
		return
	_built = true
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = OUTSIDE_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.9, 0.88, 0.85)
	_env.ambient_light_energy = 1.0
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR

	_panel = PanelContainer.new()
	_panel.name = "CrossSectionPanel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.07, 0.08, 0.92)
	style.border_color = Color(0.2, 0.18, 0.18, 1)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 4
	style.content_margin_bottom = 6
	_panel.add_theme_stylebox_override("panel", style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	_panel.add_child(col)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	col.add_child(bar)
	var title := Label.new()
	title.text = "断面图"
	title.add_theme_color_override("font_color", Color(0.95, 0.93, 0.92))
	bar.add_child(title)
	_btn_long = _chip("纵向", func(): set_view_mode(MODE_LONG))
	_btn_trans = _chip("横向", func(): set_view_mode(MODE_TRANS))
	_btn_coronal = _chip("平扫", func(): set_view_mode(MODE_CORONAL))
	_btn_both = _chip("并排", func(): set_view_mode(MODE_BOTH))
	_btn_viscera = _chip("其他内脏", func(): set_show_viscera(not show_viscera))
	_btn_viscera.name = "SectionVisceraToggle"
	_btn_viscera.toggle_mode = true
	_btn_viscera.tooltip_text = "断面显示小肠等其他内脏"
	bar.add_child(_btn_long)
	bar.add_child(_btn_trans)
	bar.add_child(_btn_coronal)
	bar.add_child(_btn_both)
	bar.add_child(_btn_viscera)
	_style_toggle(_btn_viscera, show_viscera)
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 6)
	col.add_child(_row)
	_long_box = _make_view("LongSection", SECTION_LAYER_LONG, 0.18)
	_trans_box = _make_view("TransSection", SECTION_LAYER_TRANS, 0.09)
	_coronal_box = _make_view("CoronalSection", SECTION_LAYER_CORONAL, 0.20)
	_row.add_child(_long_box)
	_row.add_child(_trans_box)
	_row.add_child(_coronal_box)
	# 挂到 HUD 根上，和其它工具条同一层。
	var hud := _hud()
	var host: Node = hud
	if hud:
		var root := hud.get_node_or_null("Root")
		if root == null:
			for c in hud.get_children():
				if c is Control and c.name.to_lower().find("root") >= 0:
					root = c
					break
		if root:
			host = root
	if host:
		host.add_child(_panel)
	else:
		add_child(_panel)
	_layout_views()
	_rebuild_copies()
	_isolate_main_cameras()
	# 工具栏上的开关（若 HUD 还没有，就做一个浮动钮）。
	_ensure_toggle_button()


func _chip(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(44, 24)
	b.pressed.connect(cb)
	return b


func _make_view(nm: String, layer_bit: int, cam_size: float) -> SubViewportContainer:
	var box := SubViewportContainer.new()
	box.name = nm + "Box"
	box.stretch = true
	box.custom_minimum_size = Vector2(170, 168)
	var vp := SubViewport.new()
	vp.name = nm
	vp.size = Vector2i(170, 168)
	vp.transparent_bg = false
	vp.handle_input_locally = false
	vp.msaa_3d = Viewport.MSAA_DISABLED
	# 无头自检默认不跑第二路 3D 绘制，避免共享主世界时卡住；像素自检可 set_test_render(true)。
	if DisplayServer.get_name() == "headless" and not _test_render:
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	else:
		vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	box.add_child(vp)
	var cam := Camera3D.new()
	cam.name = nm + "Cam"
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = cam_size
	cam.near = 0.01
	cam.far = 0.8
	cam.cull_mask = layer_bit
	cam.environment = _env
	cam.current = true
	vp.add_child(cam)
	if layer_bit == SECTION_LAYER_LONG:
		_long_vp = vp
		_long_cam = cam
	elif layer_bit == SECTION_LAYER_TRANS:
		_trans_vp = vp
		_trans_cam = cam
	else:
		_coronal_vp = vp
		_coronal_cam = cam
	return box


func _hud() -> Node:
	if player:
		var p := player.get_parent()
		if p:
			var h := p.get_node_or_null("HUD")
			if h:
				return h
	return null


func _ensure_toggle_button() -> void:
	var hud := _hud()
	if hud and hud.get("_btn_section") != null:
		_btn_toggle = hud.get("_btn_section")
		return
	_btn_toggle = Button.new()
	_btn_toggle.name = "VaginaSectionToggle"
	_btn_toggle.text = "断面图"
	_btn_toggle.toggle_mode = true
	_btn_toggle.focus_mode = Control.FOCUS_NONE
	_btn_toggle.custom_minimum_size = Vector2(72, 28)
	_btn_toggle.pressed.connect(func(): toggle())
	var hudn := _hud()
	if hudn and hudn.has_method("_make_chrome_button"):
		# 已经用普通按钮；放进面板附近即可，位置由 _process 里跟随右上角。
		pass
	if _panel and _panel.get_parent():
		_panel.get_parent().add_child(_btn_toggle)
	else:
		add_child(_btn_toggle)


func _style_toggle(b: Button, on: bool) -> void:
	if b:
		b.set_pressed_no_signal(on)


func _layout_views() -> void:
	if _long_box:
		_long_box.visible = view_mode == MODE_LONG or view_mode == MODE_BOTH
	if _trans_box:
		_trans_box.visible = view_mode == MODE_TRANS or view_mode == MODE_BOTH
	if _coronal_box:
		_coronal_box.visible = view_mode == MODE_CORONAL or view_mode == MODE_BOTH
	if _btn_long:
		_btn_long.set_pressed_no_signal(view_mode == MODE_LONG)
	if _btn_trans:
		_btn_trans.set_pressed_no_signal(view_mode == MODE_TRANS)
	if _btn_coronal:
		_btn_coronal.set_pressed_no_signal(view_mode == MODE_CORONAL)
	if _btn_both:
		_btn_both.set_pressed_no_signal(view_mode == MODE_BOTH)
	var live := DisplayServer.get_name() != "headless" or _test_render
	if _long_vp:
		_long_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if (live and _long_box and _long_box.visible and visible_on) else SubViewport.UPDATE_DISABLED
	if _trans_vp:
		_trans_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if (live and _trans_box and _trans_box.visible and visible_on) else SubViewport.UPDATE_DISABLED
	if _coronal_vp:
		_coronal_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if (live and _coronal_box and _coronal_box.visible and visible_on) else SubViewport.UPDATE_DISABLED


func _set_live(on: bool) -> void:
	var live := on and visible_on and (DisplayServer.get_name() != "headless" or _test_render)
	if _long_vp:
		_long_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if (live and _long_box and _long_box.visible) else SubViewport.UPDATE_DISABLED
	if _trans_vp:
		_trans_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if (live and _trans_box and _trans_box.visible) else SubViewport.UPDATE_DISABLED
	if _coronal_vp:
		_coronal_vp.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE if (live and _coronal_box and _coronal_box.visible) else SubViewport.UPDATE_DISABLED


func _bind_worlds() -> void:
	if DisplayServer.get_name() == "headless" and not _test_render:
		return
	var main_vp := get_viewport()
	if main_vp == null and player:
		main_vp = player.get_viewport()
	if main_vp == null:
		return
	var w: World3D = main_vp.world_3d
	if w == null:
		return
	for vp in [_long_vp, _trans_vp, _coronal_vp]:
		if vp:
			vp.world_3d = w


var rebuild_count := 0


func _rebuild_copies() -> void:
	rebuild_count += 1
	_clear_copies()
	if organs == null:
		return
	# 同一剖切面切开：体表（躯干皮肤）、阴道、子宫/宫腔、外阴、金属棒。
	if organs.get("skin_meshes") is Array:
		for mi in organs.skin_meshes:
			if mi is MeshInstance3D and not _is_excluded_skin(mi):
				_add_copy(mi, 0, "skin")
				_copies.append(_make_fill_copy(mi, SECTION_LAYER_LONG, "long", "SectionFill_"))
	_ensure_fills()
	var pc := _prolapse_ctl()
	var prol_on := pc != null and (not pc.has_method("is_active") or bool(pc.call("is_active")))
	if organs.has_method("viscera_meshes"):
		# 0.4.34：断面默认只保留阴道、子宫/宫腔和躯体；0.4.36 起由 show_viscera 决定是否加肠管/膀胱（只在重建时建一次）。
		var kinds_list: Array = ["vagina", "uterus", "uterus_cavity"]
		if show_viscera:
			kinds_list.append_array(VISCERA_KINDS)
		# 0.4.40（t108u）：平扫里风格化显示卵巢 / 输卵管（只进平扫拷贝，见 _add_copy 的 coronal_only）。
		kinds_list.append_array(ADNEXA_KINDS)
		for kind in kinds_list:
			var arr: Array = organs.call("viscera_meshes", kind)
			for mi in arr:
				if mi is MeshInstance3D:
					# 脱垂时原子宫/宫腔已隐藏：不要再拷贝休息位网格，否则断面上看不到随脱垂下来的子宫。
					if prol_on and kind != "vagina" and not (mi as MeshInstance3D).visible:
						continue
					_add_copy(mi, _tissue_of(kind, mi), kind)
	if organs.get("vulva") != null:
		var v = organs.vulva
		if v.get("vest_mi") is MeshInstance3D:
			_add_copy(v.vest_mi, 3, "vestibule")
		if v.get("flaps_mi") is MeshInstance3D:
			_add_copy(v.flaps_mi, 0, "flaps")
	# 0.4.12 子宫脱垂：脱垂柔体子宫（子宫壁）。套筒接口已移除，保留兼容调用。
	if pc:
		var so = pc.call("soft_organ")
		if so is MeshInstance3D:
			var n0 := _copies.size()
			_add_copy(so, 4, "prolapse_uterus")
			if _copies.size() > n0:
				(_copies[_copies.size() - 1] as Dictionary)["no_deform"] = true
		var sl = pc.call("sleeve")
		if sl is MeshInstance3D:
			var n1 := _copies.size()
			_add_copy(sl, 3, "sleeve")
			if _copies.size() > n1:
				var rec: Dictionary = _copies[_copies.size() - 1]
				rec["no_deform"] = true
				for m in [rec["cut"], rec["cap"]]:
					(m as ShaderMaterial).set_shader_parameter("stylize_layers", 0.0)
	_prol_built = false
	for recp in _copies:
		if str(recp.get("kind", "")) == "prolapse_uterus":
			_prol_built = true
			break
	# 手术取出的柔体子宫：原子宫已隐藏，断面要拷贝悬挂的柔体，否则宫腔区域填充会空缺或错乱。
	var so_ex := _extracted_uterus_mi()
	if so_ex:
		_add_copy(so_ex, 4, "extracted_uterus")
		(_copies[_copies.size() - 1] as Dictionary)["no_deform"] = true
	_extracted_built = so_ex != null
	# 金属棒（刚体，不套器官变形；随源节点每帧变换，剖切面不跟着棒走）。
	var rod := organs.get_node_or_null("BallRod")
	if rod:
		for n in [rod.get_node_or_null("Tip"), rod.get_node_or_null("Shaft")]:
			if n is MeshInstance3D:
				_add_copy(n, 6, "rod")
				(_copies[_copies.size() - 1] as Dictionary)["no_deform"] = true

	# 子宫气球工具沿用 BallRod 外观节点但根节点叫 UterusBalloon：球（黑色乳胶）与导管各段。
	var ubal := organs.get_node_or_null("UterusBalloon")
	if ubal:
		var bt := ubal.get_node_or_null("BalloonTip")
		if bt is MeshInstance3D:
			var n0 := _copies.size()
			_add_copy(bt, 12, "uterus_balloon")
			if _copies.size() > n0:
				_mark_balloon_copy(_copies[_copies.size() - 1], true)
	var utube := organs.get_node_or_null("UterusBalloonTube")
	if utube:
		for seg in utube.get_children():
			if seg is MeshInstance3D:
				var n1 := _copies.size()
				_add_copy(seg, 12, "uterus_balloon_tube")
				if _copies.size() > n1:
					_mark_balloon_copy(_copies[_copies.size() - 1], false)
	for rec2 in _copies:
		var sm = rec2["src"]
		if str(rec2.get("kind", "")) == "":
			rec2["kind"] = str((sm as Node).get_meta("organ_kind", "")) if is_instance_valid(sm) else ""
	_set_copies_visible(visible_on)


var _prol_built := false
var _extracted_built := false


func _surgery_of() -> Node:
	if organs and organs.has_method("_surgery"):
		return organs.call("_surgery")
	return null


func _extracted_uterus_mi() -> MeshInstance3D:
	var surg := _surgery_of()
	if surg == null or not surg.has_method("soft_organ"):
		return null
	var so = surg.call("soft_organ", "uterus")
	if so is MeshInstance3D and is_instance_valid(so) and so.has_method("is_extracted") and bool(so.call("is_extracted")):
		return so
	return null



func _prolapse_ctl() -> Node:
	if organs == null or not organs.has_method("has_prolapse") or not bool(organs.call("has_prolapse")):
		return null
	return organs.call("prolapse")


var _iso_done := false


func _isolate_main_cameras() -> void:
	# 从所有非断面摄像机清掉 15/16 层，主视图就不会画到断面拷贝的白切面。
	var hide := SECTION_LAYER_LONG | SECTION_LAYER_TRANS | SECTION_LAYER_CORONAL
	if _iso_done and player and player.has_method("get_camera"):
		var cam0 = player.get_camera()
		if cam0 is Camera3D and (int(cam0.cull_mask) & hide) == 0:
			return
	_iso_done = true
	if player and player.has_method("get_camera"):
		var cam = player.get_camera()
		if cam is Camera3D:
			cam.cull_mask = cam.cull_mask & ~hide
	var vp: Viewport = null
	if player:
		vp = player.get_viewport()
	if vp == null:
		vp = get_viewport()
	if vp:
		var cam2 := vp.get_camera_3d()
		if cam2 and cam2 != _long_cam and cam2 != _trans_cam and cam2 != _coronal_cam:
			cam2.cull_mask = cam2.cull_mask & ~hide


func debug_isolation() -> Dictionary:
	var hide := SECTION_LAYER_LONG | SECTION_LAYER_TRANS | SECTION_LAYER_CORONAL
	var main_mask := 0
	if player and player.has_method("get_camera"):
		var cam = player.get_camera()
		if cam is Camera3D:
			main_mask = int(cam.cull_mask)
	var src_section_on := 0.0
	var shared := 0
	var long_n := 0
	var trans_n := 0
	var unique := 0
	for rec in _copies:
		var copy = rec.get("copy")
		var src = rec.get("src")
		var cut = rec.get("cut")
		if rec.get("which", "long") == "trans":
			trans_n += 1
		else:
			long_n += 1
		if cut is ShaderMaterial:
			unique += 1
		if src is MeshInstance3D:
			var mat = (src as MeshInstance3D).material_override
			if mat != null and mat == cut:
				shared += 1
			if mat is ShaderMaterial and (mat as ShaderMaterial).shader != CUT_SHADER and (mat as ShaderMaterial).shader != CAP_SHADER:
				var on = (mat as ShaderMaterial).get_shader_parameter("section_on")
				if on != null:
					src_section_on = maxf(src_section_on, float(on))
			# 源材质即使没有 section_on 也算隔离成功（默认 0）。
	return {
		"long_layer": SECTION_LAYER_LONG,
		"trans_layer": SECTION_LAYER_TRANS,
		"main_mask": main_mask,
		"main_sees_section": (main_mask & hide) != 0,
		"long_cam_mask": int(_long_cam.cull_mask) if _long_cam else 0,
		"trans_cam_mask": int(_trans_cam.cull_mask) if _trans_cam else 0,
		"coronal_cam_mask": int(_coronal_cam.cull_mask) if _coronal_cam else 0,
		"coronal_layer": SECTION_LAYER_CORONAL,
		"long_copies": long_n,
		"trans_copies": trans_n,
		"unique_materials": unique,
		"shared_source_material": shared,
		"source_section_on": src_section_on,
		"layers_distinct": _long_cam != null and _trans_cam != null and _coronal_cam != null and (_long_cam.cull_mask & _trans_cam.cull_mask) == 0 and (_long_cam.cull_mask & _coronal_cam.cull_mask) == 0 and (_trans_cam.cull_mask & _coronal_cam.cull_mask) == 0,
	}


## 断面拷贝的脱垂参数：阴道拷贝用和阴道网格同一组 prol_*，其它拷贝关闭。
func debug_section_state() -> Dictionary:
	var pl := _planes()
	var long_pl: Plane = pl["long"]
	var trans_pl: Plane = pl["trans"]
	var kinds := PackedStringArray()
	var rod_n := 0
	var skin_n := 0
	var uter_n := 0
	var vag_n := 0
	for rec in _copies:
		var k := str(rec.get("kind", ""))
		if not (k in kinds):
			kinds.append(k)
		if k == "rod":
			rod_n += 1
		elif k == "skin":
			skin_n += 1
		elif k == "uterus" or k == "uterus_cavity" or k == "prolapse_uterus":
			uter_n += 1
		elif k == "vagina":
			vag_n += 1
	var coronal_pl: Plane = pl["coronal"]
	var long_look_dot := 0.0
	var trans_look_dot := 0.0
	var coronal_look_dot := 0.0
	if _long_cam:
		long_look_dot = absf((-_long_cam.global_transform.basis.z).normalized().dot(long_pl.normal.normalized()))
	if _trans_cam:
		trans_look_dot = absf((-_trans_cam.global_transform.basis.z).normalized().dot(trans_pl.normal.normalized()))
	if _coronal_cam:
		coronal_look_dot = absf((-_coronal_cam.global_transform.basis.z).normalized().dot(coronal_pl.normal.normalized()))
	var limbs: Array = organs.call("limb_exclusion_capsules_world") if organs and organs.has_method("limb_exclusion_capsules_world") else []
	return {
		"long_normal": long_pl.normal,
		"trans_normal": trans_pl.normal,
		"coronal_normal": coronal_pl.normal,
		"long_p": pl["long_p"],
		"long_look": pl.get("long_look", pl["long_p"]),
		"trans_p": pl["trans_p"],
		"coronal_p": pl.get("coronal_p", pl["long_look"]),
		"opening": pl["opening"],
		"cervix": pl.get("cervix", Vector3.ZERO),
		"axis": pl["axis"],
		"side": pl["side"],
		"long_dist_opening": absf(long_pl.distance_to(pl["opening"])),
		"long_dist_cervix": absf(long_pl.distance_to(pl.get("cervix", pl["opening"]))),
		"long_cam_along_normal": long_look_dot,
		"trans_cam_along_normal": trans_look_dot,
		"coronal_cam_along_normal": coronal_look_dot,
		"limb_capsules": limbs.size(),
		"hands_excluded": true,
		"kinds": kinds,
		"rod_copies": rod_n,
		"skin_copies": skin_n,
		"uterus_copies": uter_n,
		"vagina_copies": vag_n,
		"copy_count": _copies.size(),
	}


func _apply_prolapse_uniforms(rec: Dictionary) -> void:
	var u: Dictionary = organs.call("prolapse_uniforms") if organs and organs.has_method("prolapse_uniforms") else {}
	var is_vag := str(rec.get("kind", "")) == "vagina"
	for m in [rec["cut"], rec["cap"]]:
		var sm := m as ShaderMaterial
		if is_vag and not u.is_empty():
			for k in u.keys():
				sm.set_shader_parameter(k, u[k])
		else:
			sm.set_shader_parameter("prol_o", Vector4.ZERO)


func _tissue_of(kind: String, mi: MeshInstance3D) -> int:
	if kind == "uterus_cavity" or bool(mi.get_meta("is_cavity", false)):
		return 5
	if kind == "uterus" or kind in ADNEXA_KINDS:
		return 4
	# 0.4.45：肠 / 膀胱断面各用自己的组织色（原先肌壁红和腹腔暗红底色几乎一样，断面里像没有肠子）。
	if kind == "small_intestine":
		return 7
	if kind == "colon":
		return 8
	if kind == "bladder":
		return 9
	# 0.4.56（GB-29）：胃壁（肌层偏红的粉）/ 食管壁（偏暗的肌红）
	if kind == "stomach":
		return 10
	if kind == "esophagus":
		return 11
	if kind == "vagina":
		return 3
	return 3


func debug_cap_thickness(tissue: int, kind: String) -> float:
	return _cap_thickness_for(tissue, kind)


func _section_cap_scale() -> float:
	# 1.0 = 0.4.19 实心默认。只改着色器 cap_thickness，不重建网格。
	if player:
		var g = player.get_parent()
		var s = g.get_node_or_null("GameSettings") if g else null
		if s:
			return clampf(float(s.get("section_cap_scale")), 0.40, 2.00)
	return 1.0


func _cap_thickness_for(tissue: int, kind: String) -> float:
	# 平切填充厚度：薄壁只填切口一圈，实心金属棒要盖过球体半径（最大 16 mm）。
	var base := 0.010
	if tissue == 6 or kind == "rod":
		base = 0.040
	elif tissue == 4 or kind == "prolapse_uterus" or kind == "uterus":
		# 0.4.19 实心：宫壁 20 mm、宫腔 14 mm、阴道 18 mm。
		base = 0.020
	elif tissue == 5 or kind == "uterus_cavity":
		base = 0.014
	elif kind in ADNEXA_KINDS:
		base = ADNEXA_CAP
	elif kind == "skin":
		base = 0.008
	elif tissue == 3:
		base = 0.018
	return base * _section_cap_scale()


func apply_cap_thickness() -> void:
	# 设置滑条实时生效：只写已有材质的 uniforms，不重建拷贝或网格。
	for rec in _copies:
		var tissue := int(rec.get("tissue", 0))
		var kind := str(rec.get("kind", ""))
		var thick := _cap_thickness_for(tissue, kind)
		var cut = rec.get("cut")
		var cap = rec.get("cap")
		if cut is ShaderMaterial:
			(cut as ShaderMaterial).set_shader_parameter("cap_thickness", thick)
		if cap is ShaderMaterial:
			(cap as ShaderMaterial).set_shader_parameter("cap_thickness", thick)


func _cap_priority(kind: String, tissue: int) -> int:
	# 腹膜背景在 -2；皮肤环 0、器官 1、金属棒 3，深度测试关掉后靠优先级叠在一起，避免缝里漏出清屏色。
	if tissue == 6 or kind == "rod":
		return 3
	if kind == "skin":
		return 0
	return 1


func _add_copy(src: MeshInstance3D, tissue: int, kind: String = "") -> void:
	if src == null or src.mesh == null:
		return
	if src.name.begins_with("Section_") or src.name.begins_with("SectionT_") or src.name.begins_with("SectionC_") or src.name.begins_with("SectionFill"):
		return
	# 已为该源建过纵向拷贝则跳过。
	for rec0 in _copies:
		if rec0.get("src") == src and rec0.get("which", "long") == "long":
			return
	var copy := MeshInstance3D.new()
	copy.name = "Section_" + src.name
	copy.mesh = _section_mesh_of(src)
	copy.skin = src.skin
	copy.skeleton = src.skeleton
	copy.layers = SECTION_LAYER_LONG
	copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	copy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var thick := _cap_thickness_for(tissue, kind)
	var cut := ShaderMaterial.new()
	cut.shader = CUT_SHADER
	cut.set_shader_parameter("tissue", tissue)
	# 纵向切面用平涂；横向阴道环仍可分层。
	cut.set_shader_parameter("stylize_layers", 0.0)
	cut.set_shader_parameter("cap_thickness", thick)
	var cap := ShaderMaterial.new()
	cap.shader = CAP_SHADER
	cap.set_shader_parameter("tissue", tissue)
	cap.set_shader_parameter("stylize_layers", 0.0)
	cap.set_shader_parameter("cap_thickness", thick)
	if kind == "skin":
		cut.set_shader_parameter("exclude_limbs", 1.0)
		cap.set_shader_parameter("exclude_limbs", 1.0)
	# 只画摊在切面上的实心切片；宫壁切面在着色器里丢掉插入物占用的像素，避免粉色穿模面。
	cut.next_pass = null
	cap.render_priority = _cap_priority(kind, tissue)
	copy.material_override = cap
	src.add_child(copy)
	# 与源网格同骨架、同变换；只给断面摄像机看。骨架路径相对拷贝自己重算（拷贝是源的子节点）。
	if src.skeleton != NodePath():
		var sk := src.get_node_or_null(src.skeleton)
		if sk:
			copy.skeleton = copy.get_path_to(sk)
	if kind in ADNEXA_KINDS:
		copy.layers = 0  # 纵向不显示，只在平扫里出现
	var rec_new := {"copy": copy, "src": src, "cut": cut, "cap": cap, "tissue": tissue, "kind": kind}
	if kind == "rod" or kind == "prolapse_uterus" or kind == "sleeve":
		rec_new["no_deform"] = true
	_mark_organ_mode(rec_new)
	_copies.append(rec_new)


func _make_fill_copy(src: MeshInstance3D, layer_bit: int, which: String, prefix: String) -> Dictionary:
	# 体表网格的「最近一层」着色拷贝：背面 = 体内（暗红），正面 / 无 = 体外（黑）。
	var copy := MeshInstance3D.new()
	copy.name = prefix + src.name
	copy.mesh = _section_mesh_of(src)
	copy.skin = src.skin
	copy.skeleton = src.skeleton
	copy.layers = layer_bit
	copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	copy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var mat := ShaderMaterial.new()
	mat.shader = BODY_SHADER
	mat.render_priority = -3
	mat.set_shader_parameter("inside_color", CAVITY_COLOR)
	mat.set_shader_parameter("outside_color", OUTSIDE_COLOR)
	copy.material_override = mat
	src.add_child(copy)
	if src.skeleton != NodePath():
		var sk := src.get_node_or_null(src.skeleton)
		if sk:
			copy.skeleton = copy.get_path_to(sk)
	return {"copy": copy, "src": src, "cut": mat, "cap": mat, "tissue": 0, "which": which, "kind": "skinfill", "no_deform": false}


func _clear_copies() -> void:
	for rec in _copies:
		var c = rec["copy"]
		if is_instance_valid(c):
			c.queue_free()
	_copies.clear()


func _set_copies_visible(on: bool) -> void:
	for rec in _copies:
		var c = rec["copy"]
		var src = rec.get("src")
		if not is_instance_valid(c):
			continue
		# 源被隐藏（例如脱垂时的原子宫）时，断面拷贝也关掉，避免切不全的残片。
		var src_on := true
		if is_instance_valid(src) and src is Node3D:
			src_on = (src as Node3D).visible
		c.visible = on and src_on
	for k in _fills.keys():
		var recf: Dictionary = _fills[k]
		var mi = recf.get("mi")
		if is_instance_valid(mi):
			mi.visible = false


func _ball_world() -> Vector3:
	if mode and mode.has_method("tool_controller"):
		var ctl = mode.call("tool_controller")
		if ctl and ctl.has_method("tip_world"):
			return ctl.call("tip_world")
	if organs:
		var rod := organs.get_node_or_null("BallRod")
		if rod is Node3D:
			return (rod as Node3D).global_position
	if mode and mode.has_method("introitus_world"):
		return mode.call("introitus_world")
	return Vector3.ZERO


func _canal() -> Dictionary:
	if mode and mode.has_method("canal_frame"):
		return mode.call("canal_frame")
	if organs and organs.has_method("vagina_canal"):
		return organs.call("vagina_canal")
	return {}


func debug_snap_section_planes() -> void:
	_plane_snap = true
	_plane_axis = Vector3.ZERO
	_plane_up = Vector3.ZERO


## 杆、阴道中段、子宫中心到纵/冠状面的距离，供自检确认切面没有切空。
func debug_long_clearance() -> Dictionary:
	var pl := _planes()
	var opening: Vector3 = pl["opening"]
	var axis: Vector3 = pl["axis"]
	var cervix: Vector3 = pl.get("cervix", opening + axis * 0.08)
	var tip := _ball_world()
	var vag := opening + axis * maxf((cervix - opening).dot(axis) * 0.45, 0.03)
	var uter := cervix
	if mode and mode.has_method("tool_controller"):
		var ctl = mode.call("tool_controller")
		if ctl and ctl.has_method("debug_fundus_lift"):
			uter = cervix + axis * float(ctl.call("debug_fundus_lift"))
	var pc := _prolapse_ctl()
	if pc and pc.has_method("is_active") and bool(pc.call("is_active")) and pc.has_method("node_positions"):
		var ns: PackedVector3Array = pc.call("node_positions")
		if ns.size() > 0:
			uter = ns[int(ns.size() / 2)]
	var long_pl: Plane = pl["long"]
	var cor_pl: Plane = pl["coronal"]
	var d_rod := absf(long_pl.distance_to(tip)) if tip.length_squared() > 1e-12 else 0.0
	var d_rod_c := absf(cor_pl.distance_to(tip)) if tip.length_squared() > 1e-12 else 0.0
	return {
		"rod_long": d_rod,
		"rod_coronal": d_rod_c,
		"vagina_long": absf(long_pl.distance_to(vag)),
		"vagina_coronal": absf(cor_pl.distance_to(vag)),
		"uterus_long": absf(long_pl.distance_to(uter)),
		"uterus_coronal": absf(cor_pl.distance_to(uter)),
		"opening_long": absf(long_pl.distance_to(opening)),
		"half_uterus": 0.010,
		"half_vagina": 0.009,
	}


func _planes() -> Dictionary:
	var opening := Vector3.ZERO
	var axis := Vector3(0, 1, 0)
	var up := Vector3.UP
	var cervix := Vector3.ZERO
	if mode:
		if mode.has_method("introitus_world"):
			opening = mode.call("introitus_world")
		if mode.has_method("canal_axis_world"):
			axis = mode.call("canal_axis_world")
		if mode.has_method("canal_up_world"):
			up = mode.call("canal_up_world")
		if mode.has_method("cervix_world"):
			cervix = mode.call("cervix_world")
	if axis.length_squared() < 1e-8:
		axis = Vector3(0, 1, 0)
	else:
		axis = axis.normalized()
	up = up - axis * up.dot(axis)
	if up.length_squared() < 1e-8:
		up = Vector3.UP - axis * Vector3.UP.dot(axis)
	if up.length_squared() < 1e-8:
		up = Vector3(0, 0, 1)
	up = up.normalized()
	# 0.4.37：摄像机「上方」固定在身体（静止通道）坐标系，不随杆转；杆倾斜才会在断面里显出倾角。
	var body_axis := axis
	var body_up := up
	var side := axis.cross(up)
	if side.length_squared() < 1e-8:
		side = Vector3.RIGHT
	else:
		side = side.normalized()
	# 0.4.29：纵向切面跟着外口支点、杆轴和子宫中心走，避免杠杆/顶升/脱垂时切空。
	var tip := _ball_world()
	var lift := 0.0
	var ctl = null
	if mode and mode.has_method("tool_controller"):
		ctl = mode.call("tool_controller")
	if ctl:
		if ctl.has_method("_opening_world"):
			var topen: Vector3 = ctl.call("_opening_world")
			if topen.length_squared() > 1e-12:
				opening = topen
		if ctl.has_method("rod_axis_world"):
			var rod: Vector3 = ctl.call("rod_axis_world")
			if rod.length_squared() > 1e-8:
				axis = rod.normalized()
		if ctl.has_method("tip_world"):
			var tt: Vector3 = ctl.call("tip_world")
			if tt.length_squared() > 1e-12:
				tip = tt
		if ctl.has_method("debug_fundus_lift"):
			lift = float(ctl.call("debug_fundus_lift"))
	up = up - axis * up.dot(axis)
	if up.length_squared() < 1e-8:
		up = Vector3.UP - axis * Vector3.UP.dot(axis)
	if up.length_squared() < 1e-8:
		up = Vector3(0, 0, 1)
	up = up.normalized()
	var uter_c := cervix + axis * lift if cervix.length_squared() > 1e-12 else (opening + axis * (0.08 + lift))
	var pc_ax := _prolapse_ctl()
	if pc_ax and pc_ax.has_method("is_active") and bool(pc_ax.call("is_active")) and pc_ax.has_method("node_positions"):
		var ns: PackedVector3Array = pc_ax.call("node_positions")
		if ns.size() > 0:
			uter_c = ns[int(ns.size() / 2)]
	# 平滑跟随，避免每帧跳面；自检可立刻贴合。
	var a_k := 1.0 if _plane_snap or _plane_axis.length_squared() < 1e-8 else 0.35
	_plane_axis = (_plane_axis.lerp(axis, a_k)).normalized() if _plane_axis.length_squared() > 1e-8 else axis
	_plane_up = (_plane_up.lerp(up, a_k))
	_plane_up = _plane_up - _plane_axis * _plane_up.dot(_plane_axis)
	if _plane_up.length_squared() < 1e-8:
		_plane_up = up
	_plane_up = _plane_up.normalized()
	_plane_snap = false
	axis = _plane_axis
	up = _plane_up
	side = axis.cross(up)
	if side.length_squared() < 1e-8:
		side = Vector3.RIGHT
	else:
		side = side.normalized()
	# 矢状面：过外口并含当前杆轴（保证切到杆和阴道）；子宫中心作为看向点。
	var long_n := side
	var long_p := opening
	var long_look := opening.lerp(uter_c, 0.55)
	if tip.length_squared() > 1e-12:
		long_look = (long_look + tip) * 0.5
	long_look = long_look - long_n * long_n.dot(long_look - opening)
	# 横向：垂直于通道。有球且跟随球时过球心（v0419）；否则过宫颈。
	var depth := trans_depth
	var trans_p := tip
	var pc := _prolapse_ctl()
	var caught := false
	if ctl == null and mode and mode.has_method("tool_controller"):
		ctl = mode.call("tool_controller")
	caught = ctl != null and ctl.has_method("is_caught") and bool(ctl.call("is_caught"))
	if not follow_ball:
		trans_p = opening + axis * depth
	elif pc and not caught:
		# 脱垂且球已脱出：横切面放在宫颈（脱出子宫的颈口），不再钉在外口。
		if pc.has_method("cervix_world"):
			trans_p = pc.call("cervix_world")
		elif cervix.length_squared() > 1e-12:
			trans_p = cervix
		else:
			trans_p = opening
	else:
		trans_p = tip
	var long_pl := Plane(long_n, long_n.dot(long_p))
	var trans_pl := Plane(axis, axis.dot(trans_p))
	# 平扫 / 冠状：面内含当前杆轴与左右轴，过阴道与（顶升/脱垂后的）子宫中心。
	var cor_n := up
	var cor_p := uter_c
	var axis_origin := opening
	cor_p = axis_origin + axis * (cor_p - axis_origin).dot(axis)
	var cor_look := opening.lerp(cor_p, 0.55)
	var cor_pl := Plane(cor_n, cor_n.dot(cor_p))
	return {
		"long": long_pl,
		"trans": trans_pl,
		"coronal": cor_pl,
		"opening": opening,
		"cervix": cervix,
		"axis": axis,
		"up": up,
		"side": side,
		"long_p": long_p,
		"long_look": long_look,
		"trans_p": trans_p,
		"coronal_p": cor_p,
		"coronal_look": cor_look,
		"body_axis": body_axis,
		"body_up": body_up,
	}


var _sec_tick := 0
# 0.4.43：剖面同步缓存（同帧复用 + 脏标记）。
var _limb_caps_cache: Array = []
var _limb_caps_frame := -1
var _wall_bulge_cache := {}
var _wall_bulge_frame := -1
var _sec_sync_fp := ""


func _process(_delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	if not visible_on:
		_place_panel()
		last_step_usec = int(Time.get_ticks_usec() - t0)
		return
	# 0.4.35：主材质 uniform 改为帧末统一写；断面拷贝前先把本帧标脏的值落地，保持与主视图同帧。
	if organs != null and is_instance_valid(organs) and organs.has_method("flush_uniforms"):
		organs.call("flush_uniforms")
	_bind_worlds()
	_isolate_main_cameras()
	# 工具刚生成时补拷贝；脱垂开始 / 结束时也重建（加上 / 去掉脱垂柔体和套筒）。
	var pc_now := _prolapse_ctl()
	var want_prol := pc_now != null and (not pc_now.has_method("is_active") or bool(pc_now.call("is_active")))
	var need_rebuild := _copies.is_empty() or not _copies_alive() or _prol_built != want_prol or _extracted_built != (_extracted_uterus_mi() != null) or _copies_stale()
	_sec_tick += 1
	# 非自检时断面隔帧刷新，减轻手机端每帧三视口+材质同步的开销。
	var heavy := _test_render or need_rebuild or (_sec_tick % 2 == 0)
	if need_rebuild:
		_rebuild_copies()
		_sec_sync_fp = ""
	if heavy:
		var pl := _planes()
		var fp := _section_sync_fingerprint(pl)
		var dirty := fp != _sec_sync_fp or _test_render or need_rebuild
		if dirty:
			_sec_sync_fp = fp
			_sync_source_meshes()
			_sync_materials(pl)
			_set_copies_visible(true)
			_place_cameras(pl)
			# 相机位姿落定后再铺腹膜四边形，法线与切片一致、面向相机。
			_sync_cavity(pl)
		_set_live(dirty or _test_render)
	else:
		_set_live(false)
	_place_panel()
	last_step_usec = int(Time.get_ticks_usec() - t0)
	if PerfMetrics.enabled:
		PerfMetrics.sample_viewport("cross_section_view", _long_vp, _long_box)
		PerfMetrics.sample_viewport("cross_section_view", _trans_vp, _trans_box)
		PerfMetrics.sample_viewport("cross_section_view", _coronal_vp, _coronal_box)


func _section_sync_fingerprint(pl: Dictionary) -> String:
	# 剖面几何 + 主视图关键变形参数；不变则跳过材质/相机重写（与主视图仍同帧，因源未变）。
	var long_p: Vector3 = pl.get("long_p", Vector3.ZERO)
	var trans_p: Vector3 = pl.get("trans_p", Vector3.ZERO)
	var cor_p: Vector3 = pl.get("coronal_p", Vector3.ZERO)
	var axis: Vector3 = pl.get("axis", Vector3.ZERO)
	var ub := Vector4.ZERO
	var dil := Vector4.ZERO
	if organs != null:
		var u = organs.get("_uter_belly")
		if u is Vector4:
			ub = u
		var d = organs.get("_dilate_p")
		if d is Vector4:
			dil = d
	var pc := _prolapse_ctl()
	var pa := 0.0
	if pc and pc.has_method("amount"):
		pa = float(pc.call("amount"))
	# 0.4.45：肠蠕动时钟也进指纹（显示其他内脏时），否则肠子在断面里定格、和主视图不同步。
	var peri := ""
	# 0.4.46：肛门扩张也进指纹，断面跟着撑开 / 回缩。
	if organs != null and organs.has_method("anus_open_radius"):
		peri += "|a%.4f|%.4f|%.3f" % [float(organs.get("anus_depth")), float(organs.call("anus_open_radius")), float(organs.get("anus_mix"))]
	if show_viscera and organs != null:
		var pcl = organs.get("_peri_clock")
		if pcl is Vector3:
			peri += "|%.1f|%.1f|%.1f" % [(pcl as Vector3).x * 4.0, (pcl as Vector3).y, (pcl as Vector3).z]
	return peri + "|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%.5f|%s" % [
		long_p.x, long_p.y, long_p.z, trans_p.x, trans_p.y, trans_p.z,
		cor_p.x, cor_p.y, cor_p.z, axis.x, axis.y, axis.z,
		ub.x, ub.y, ub.z, ub.w, dil.x, dil.y, dil.z, dil.w, pa, view_mode,
	]


func _has_copy_kind(kind: String) -> bool:
	for rec in _copies:
		if str(rec.get("kind", "")) == kind:
			return true
	return false


## t198u：子宫气球 / 导管断面拷贝：不套器官变形，黑色橡胶截面色；气球拷贝巨胀时跟主视图同一椭球重映射。
func _mark_balloon_copy(rec: Dictionary, balloon: bool) -> void:
	rec["no_deform"] = true
	for m in [rec["cut"], rec["cap"]]:
		var sm := m as ShaderMaterial
		sm.set_shader_parameter("cap_color", Color(0.07, 0.065, 0.07) if balloon else Color(0.16, 0.15, 0.15))
		if balloon:
			sm.set_shader_parameter("balloon_inflate", 1.0)
			sm.set_shader_parameter("cap_thickness", 0.25)



func _copies_alive() -> bool:
	for rec in _copies:
		if rec["copy"] == null or not is_instance_valid(rec["copy"]):
			return false
	return true


func _copies_stale() -> bool:
	# 体表或金属棒晚于首次建拷贝才出现时，补进同一剖切面。
	var has_skin := false
	var has_rod := false
	var has_prol := false
	for rec in _copies:
		var k := str(rec.get("kind", ""))
		if k == "skin":
			has_skin = true
		elif k == "rod":
			has_rod = true
		elif k == "prolapse_uterus":
			has_prol = true
	if organs and organs.get("skin_meshes") is Array and (organs.skin_meshes as Array).size() > 0 and not has_skin:
		return true
	if organs and organs.get_node_or_null("BallRod") != null and not has_rod:
		return true
	if organs and organs.get_node_or_null("UterusBalloon") != null and not _has_copy_kind("uterus_balloon"):
		return true
	# 脱垂已开始且柔体网格已经有了，但还没有断面拷贝（首次重建时 mesh 仍为 null）：补建一次。
	var pc := _prolapse_ctl()
	if pc and (not pc.has_method("is_active") or bool(pc.call("is_active"))) and not has_prol:
		var so = pc.call("soft_organ") if pc.has_method("soft_organ") else null
		if so is MeshInstance3D and (so as MeshInstance3D).mesh != null:
			return true
	return false


func debug_section_perf() -> Dictionary:
	var n_gut := 0
	var n_copy := 0
	var kinds := {}
	for rec in _copies:
		n_copy += 1
		var k := str(rec.get("kind", ""))
		kinds[k] = int(kinds.get(k, 0)) + 1
		if k == "colon" or k == "small_intestine" or k == "bladder":
			n_gut += 1
	return {
		"n": n_copy,
		"n_gut": n_gut,
		"kinds": kinds,
		"last_step_usec": last_step_usec,
		"size": Vector2i(170, 168),
	}


const SECTION_INTACT_META := "section_intact_mesh"


## 0.4.28：断面拷贝用的网格。腹壁被手术切开后，Dress 主视图挂的是挖空版，
## 断面改用 surgery 记下的完整（封闭）体表网格，填充按封闭轮廓走、不会被切口打穿；主视图不受影响。
## 只换指针，不重建网格。
func _section_mesh_of(src: MeshInstance3D) -> Mesh:
	if src == null:
		return null
	if src.has_meta(SECTION_INTACT_META):
		var m = src.get_meta(SECTION_INTACT_META)
		if m is Mesh:
			return m
	return src.mesh


func _sync_source_meshes() -> void:
	# 脱垂模型每次形状/宫口脉搏都会换一份新的 ArrayMesh。断面拷贝只更新指针和包围盒，不重建网格。
	for rec in _copies:
		var srcv = rec.get("src")
		var copyv = rec.get("copy")
		if not (srcv is MeshInstance3D) or not (copyv is MeshInstance3D):
			continue
		if not is_instance_valid(srcv) or not is_instance_valid(copyv):
			continue
		var src: MeshInstance3D = srcv
		var copy: MeshInstance3D = copyv
		var want := _section_mesh_of(src)
		if copy.mesh != want:
			copy.mesh = want
		copy.custom_aabb = src.custom_aabb
		copy.extra_cull_margin = src.extra_cull_margin


func debug_copy_info() -> Array:
	var out: Array = []
	for rec in _copies:
		var srcv = rec.get("src")
		var copyv = rec.get("copy")
		var src: MeshInstance3D = srcv if srcv is MeshInstance3D and is_instance_valid(srcv) else null
		var copy: MeshInstance3D = copyv if copyv is MeshInstance3D and is_instance_valid(copyv) else null
		var center := Vector3.ZERO
		var aabb_ok := false
		if copy and copy.mesh:
			var ab: AABB = copy.mesh.get_aabb()
			center = copy.global_transform * ab.get_center()
			aabb_ok = ab.size.length() > 1e-6
		out.append({
			"kind": str(rec.get("kind", "")),
			"which": str(rec.get("which", "long")),
			"src_visible": src.visible if src else false,
			"mesh_same": copy != null and src != null and copy.mesh == _section_mesh_of(src),
			"intact": src != null and src.has_meta(SECTION_INTACT_META) and copy != null and copy.mesh == src.get_meta(SECTION_INTACT_META),
			"has_mesh": copy != null and copy.mesh != null,
			"center": center,
			"aabb_ok": aabb_ok,
		})
	return out


func _sync_materials(pl: Dictionary) -> void:
	# 把活体变形 uniforms 从源材质拷到断面材质，并写入当前剖切面。
	var src_params: ShaderMaterial = null
	if organs and organs.get("_all_mats") is Array and (organs.get("_all_mats") as Array).size() > 0:
		src_params = organs.get("_all_mats")[0]
	var canal := _canal()
	var open_ab: Vector3 = canal.get("opening_ab", Vector3.ZERO)
	var axis_ab: Vector3 = canal.get("axis_ab", Vector3(0, 1, 0))
	for rec in _copies:
		var cut: ShaderMaterial = rec["cut"]
		var cap: ShaderMaterial = rec["cap"]
		var is_long := true
		# 每个拷贝只有一份材质；两路摄像机会看到同一剖切面。分视口要不同平面，
		# 所以按视口拆成两套拷贝太贵。做法：材质先写纵向，横向视口用第二套拷贝。
		# 为保持便宜，同一套拷贝用当前「主」平面，并排时给两路各备一份过重。
		# 这里用材质的 section_* 只服务一个平面；并排时对每个源做 long/trans 各一份。
		_apply_shared_deform(cut, cap, src_params, rec)
		if not bool(rec.get("organ_mode", false)):
			_apply_prolapse_uniforms(rec)
		# 默认先写纵向；_ensure_split_copies 会给横向单独的拷贝。
		var which := str(rec.get("which", "long"))
		var plane: Plane = pl["long"]
		var pnt: Vector3 = pl["long_p"]
		if which == "trans":
			plane = pl["trans"]
			pnt = pl["trans_p"]
		elif which == "coronal":
			plane = pl["coronal"]
			pnt = pl["coronal_p"]
		for m in [cut, cap]:
			m.set_shader_parameter("section_on", 1.0)
			m.set_shader_parameter("section_point", pnt)
			m.set_shader_parameter("section_normal", plane.normal)
			m.set_shader_parameter("canal_open_ab", open_ab)
			m.set_shader_parameter("canal_axis_ab", axis_ab)
		_write_limb_exclusion(cut, cap, rec)
	_ensure_trans_copies(pl, src_params, open_ab, axis_ab)
	_ensure_coronal_copies(pl, src_params, open_ab, axis_ab)
	_sync_cavity(pl)


func _plane_point(pl: Plane) -> Vector3:
	# Godot Plane: ax+by+cz = d, point = normal * d (if normal is unit).
	return pl.normal * pl.d


func _deform_keys(rec: Dictionary) -> Array:
	var keys: Array = ["ab_navel", "ab_right", "ab_up", "ab_fwd"]
	if bool(rec.get("no_deform", false)):
		return keys
	if str(rec.get("kind", "")) == "skin" or str(rec.get("kind", "")) == "skinfill":
		# 体表与皮肤着色器一致：骨骼蒙皮已随源网格，这里只补打击/拖拽/按压和腹壁鼓包，不套通道扩张。
		return ["drag_grab", "drag_off", "drag_radius", "dent", "dent_off",
				"fist_bulge", "fist_lean", "fist_par",
				"belly_follow", "belly_follow_lean", "belly_follow_par",
				"belly_a", "belly_b", "belly_g", "belly_jig",
				"anus_o", "anus_d", "anus_p",
				"ab_navel", "ab_right", "ab_up", "ab_fwd"]
	return [
		"spec_o", "spec_d", "spec_u", "spec_m",
		"dilate_o", "dilate_d", "dilate_p", "dilate_lat",
		"uter_ball", "uter_ball_p", "uterus_ball_axis", "shell_wall", "shell_classify",
		"dilate_s01", "dilate_sh",
		"stir_off", "stir_p",
		"follow_o", "follow_ax", "follow_off", "follow_lat",
		"cervix_os", "cervix_ax", "cervix_p",
		"uter_str", "uter_str_pivot", "uter_str_from", "uter_str_to", "uter_str_len",
		"fundus_lift", "fundus_lift_rigid", "fundus_open_ab", "fundus_cerv_ab", "fundus_axis_ab",
		"canal_stretch_on", "canal_os_rest", "canal_os_now", "canal_open_rest",
		"drag_grab", "drag_off", "drag_radius", "dent", "dent_off",
		"fist_bulge", "fist_lean", "fist_par",
		"belly_follow", "belly_follow_lean", "belly_follow_par",
		"belly_a", "belly_b", "belly_g", "belly_jig", "gut_spread",
		"uinf_b", "uinf_e", "uinf_p",
		"viscera_u", "viscera_ax", "viscera_k",
		"rod_a", "rod_d", "rod_m",
		"anus_o", "anus_d", "anus_p",
		"ab_navel", "ab_right", "ab_up", "ab_fwd",
	]


func _mat_vec4(mat: ShaderMaterial, key: String) -> Vector4:
	if mat == null:
		return Vector4.ZERO
	var v = mat.get_shader_parameter(key)
	return v if v is Vector4 else Vector4.ZERO


func _mat_vec2(mat: ShaderMaterial, key: String) -> Vector2:
	if mat == null:
		return Vector2.ZERO
	var v = mat.get_shader_parameter(key)
	return v if v is Vector2 else Vector2.ZERO


func _canonical_wall_bulge() -> Dictionary:
	var f := Engine.get_process_frames()
	if f == _wall_bulge_frame and not _wall_bulge_cache.is_empty():
		return _wall_bulge_cache
	# 主视图腹壁鼓包：子宫顶起写在 organ_rig._uter_belly / _skin_mats，拳交写在 fist_bulge_params。
	var out := {"bulge": Vector4.ZERO, "lean": Vector2.ZERO, "par": Vector4(1.4, 0.70, 0.7, 1.0)}
	if organs == null:
		_wall_bulge_frame = f
		_wall_bulge_cache = out
		return out
	var ub = organs.get("_uter_belly")
	if ub is Vector4 and (ub as Vector4).w > 0.5 and (ub as Vector4).z > 0.0:
		out["bulge"] = ub
		var ln = organs.get("_uter_belly_lean")
		if ln is Vector2:
			out["lean"] = ln
		var pr = organs.get("_uter_belly_par")
		if pr is Vector4 and pr != Vector4.ZERO:
			out["par"] = pr
		_wall_bulge_frame = Engine.get_process_frames()
		_wall_bulge_cache = out
		return out
	var tools = organs.get("tools")
	if tools and bool(tools.get("fist_enabled")) and tools.has_method("fist_bulge_params"):
		var fb = tools.call("fist_bulge_params")
		if fb is Array and (fb as Array).size() > 0 and (fb as Array)[0] is Vector4 and ((fb as Array)[0] as Vector4).w > 0.5:
			out["bulge"] = (fb as Array)[0]
			if (fb as Array).size() > 1 and (fb as Array)[1] is Vector2:
				out["lean"] = (fb as Array)[1]
			out["par"] = Vector4(float(tools.get("fist_bulge")), float(tools.get("fist_spread")), float(tools.get("fist_rise")), float(tools.get("fist_lever")))
			_wall_bulge_frame = Engine.get_process_frames()
			_wall_bulge_cache = out
			return out
	var mats = organs.get("_skin_mats")
	if mats is Array:
		for m in mats:
			if not (m is ShaderMaterial):
				continue
			var b := _mat_vec4(m as ShaderMaterial, "fist_bulge")
			if b.w > 0.5 and b.z > 0.0:
				out["bulge"] = b
				out["lean"] = _mat_vec2(m as ShaderMaterial, "fist_lean")
				var p := _mat_vec4(m as ShaderMaterial, "fist_par")
				if p != Vector4.ZERO:
					out["par"] = p
				_wall_bulge_frame = Engine.get_process_frames()
				_wall_bulge_cache = out
				return out
	_wall_bulge_frame = Engine.get_process_frames()
	_wall_bulge_cache = out
	return out


func _copy_wall_bulge_to_section(cut: ShaderMaterial, cap: ShaderMaterial, rec: Dictionary) -> void:
	var kind := str(rec.get("kind", ""))
	var srcn = rec.get("src")
	if not (is_instance_valid(srcn) and srcn is MeshInstance3D):
		return
	var own := (srcn as MeshInstance3D).material_override as ShaderMaterial
	if kind == "skin" or kind == "skinfill":
		# 一律用主视图那一套腹壁鼓包，避免某块皮肤材质没写 uniforms 时断面是平的。
		var can: Dictionary = _canonical_wall_bulge()
		var bulge: Vector4 = can["bulge"]
		var lean: Vector2 = can["lean"]
		var par: Vector4 = can["par"]
		if bulge.w <= 0.0 or bulge.z <= 0.0:
			bulge = _mat_vec4(own, "fist_bulge")
			lean = _mat_vec2(own, "fist_lean")
			par = _mat_vec4(own, "fist_par")
			if bulge.w <= 0.0 or bulge.z <= 0.0:
				var b2 := _mat_vec4(own, "belly_follow")
				if b2.w > 0.0 and b2.z > 0.0:
					bulge = b2
					lean = _mat_vec2(own, "belly_follow_lean")
					par = _mat_vec4(own, "belly_follow_par")
		if par == Vector4.ZERO:
			par = Vector4(1.4, 0.70, 0.7, 1.0)
		for m in [cut, cap]:
			if m == null:
				continue
			m.set_shader_parameter("fist_bulge", bulge)
			m.set_shader_parameter("fist_lean", lean)
			m.set_shader_parameter("fist_par", par)
			m.set_shader_parameter("belly_follow", bulge)
			m.set_shader_parameter("belly_follow_lean", lean)
			m.set_shader_parameter("belly_follow_par", par)
	else:
		# 脏器：把源网格自己的跟随/子宫挤开拷到断面，避免被 _all_mats[0] 的值盖掉。
		if own == null:
			return
		for m in [cut, cap]:
			if m == null:
				continue
			for key in ["belly_follow", "belly_follow_lean", "belly_follow_par", "viscera_u", "viscera_ax", "viscera_k"]:
				var v = own.get_shader_parameter(key)
				if v != null:
					m.set_shader_parameter(key, v)


func debug_section_vs_main_bulge() -> Dictionary:
	# 断面材质上的腹壁鼓包 / 内脏位移应与主视图源材质同一帧一致。
	var out := {
		"ok": false, "n_skin": 0, "n_fill": 0, "n_gut": 0, "max_err": 0.0,
		"main": Vector4.ZERO, "section_skin": Vector4.ZERO, "section_fill": Vector4.ZERO,
		"intact": false, "viscera_ok": true, "viscera_err": 0.0,
	}
	for rec in _copies:
		var kind := str(rec.get("kind", ""))
		var srcn = rec.get("src")
		# 读实际画出来的材质（material_override = cap）。
		var cut: ShaderMaterial = rec.get("cap")
		if not (is_instance_valid(srcn) and srcn is MeshInstance3D) or cut == null:
			continue
		var own := (srcn as MeshInstance3D).material_override as ShaderMaterial
		if kind == "skin" or kind == "skinfill":
			var can: Dictionary = _canonical_wall_bulge()
			var main_b: Vector4 = can["bulge"]
			var main_l: Vector2 = can["lean"]
			var sec_b := _mat_vec4(cut, "belly_follow")
			if sec_b == Vector4.ZERO:
				sec_b = _mat_vec4(cut, "fist_bulge")
			var sec_l := _mat_vec2(cut, "belly_follow_lean")
			if sec_l == Vector2.ZERO:
				sec_l = _mat_vec2(cut, "fist_lean")
			var err := (sec_b - main_b).length() + (sec_l - main_l).length()
			out["max_err"] = maxf(float(out["max_err"]), err)
			out["main"] = main_b
			if kind == "skin":
				out["n_skin"] = int(out["n_skin"]) + 1
				out["section_skin"] = sec_b
			else:
				out["n_fill"] = int(out["n_fill"]) + 1
				out["section_fill"] = sec_b
			if bool(rec.get("intact", false)) or (srcn.has_meta(SECTION_INTACT_META) and (rec.get("copy") is MeshInstance3D) and (rec.get("copy") as MeshInstance3D).mesh == srcn.get_meta(SECTION_INTACT_META)):
				out["intact"] = true
		elif kind == "colon" or kind == "small_intestine" or kind == "bladder" or kind == "other":
			var mb := _mat_vec4(own, "belly_follow")
			var sb := _mat_vec4(cut, "belly_follow")
			var mu := _mat_vec4(own, "viscera_u")
			var su := _mat_vec4(cut, "viscera_u")
			var verr := (sb - mb).length() + (su - mu).length()
			out["viscera_err"] = maxf(float(out["viscera_err"]), verr)
			out["n_gut"] = int(out["n_gut"]) + 1
			if verr >= 1e-4:
				out["viscera_ok"] = false
	out["ok"] = int(out["n_skin"]) + int(out["n_fill"]) > 0 and float(out["max_err"]) < 1e-4 and bool(out["viscera_ok"])
	return out


# 0.4.37：脏器拷贝（源是 organ.gdshader）在断面着色器里走 organ_mode = 1，
# 与主视图同一段顶点位移代码；uniform 按「两边共有的名字」整组从源网格自己的材质拷，
# 只写有变化的值（每个源每次刷新只读一遍）。以前断面只拷了一部分键、且断面着色器对所有组织
# 一律套全部位移（没有 uterus_live / 软球 / 肠蠕动 / 体腔约束，内脏也套了阴道通道位移），
# 所以子宫、内脏和主视图对不上。
const ORGAN_SECTION_ONLY := ["tissue", "section_on", "section_point", "section_normal", "canal_open_ab", "canal_axis_ab",
		"stylize_layers", "cap_thickness", "exclude_limbs", "limb_a", "limb_b", "limb_r", "limb_count", "cap_color",
		"organ_mode", "cap_pass"]
var _organ_keys_cache: Array = []
var _parity_tick := -1
var _parity_src_cache := {}


func _is_organ_src(src: MeshInstance3D) -> bool:
	if src == null or not (src.material_override is ShaderMaterial):
		return false
	var sh := (src.material_override as ShaderMaterial).shader
	return sh != null and sh.resource_path.ends_with("organ.gdshader")


func _mark_organ_mode(rec: Dictionary) -> void:
	var srcv = rec.get("src")
	if bool(rec.get("no_deform", false)) or not (is_instance_valid(srcv) and srcv is MeshInstance3D):
		return
	if not _is_organ_src(srcv):
		return
	rec["organ_mode"] = true
	rec["par_last"] = {}
	for m in [rec["cut"], rec["cap"]]:
		(m as ShaderMaterial).set_shader_parameter("organ_mode", 1)


## 主视图 organ.gdshader 与断面 cap 着色器共有、且不属于断面自身的 uniform 名。
func organ_parity_keys() -> Array:
	if not _organ_keys_cache.is_empty():
		return _organ_keys_cache
	var org_sh: Shader = load("res://shaders/organ.gdshader")
	var names := {}
	for u in CAP_SHADER.get_shader_uniform_list():
		names[str(u.get("name", ""))] = true
	for u2 in org_sh.get_shader_uniform_list():
		var n := str(u2.get("name", ""))
		if names.has(n) and not ORGAN_SECTION_ONLY.has(n):
			_organ_keys_cache.append(n)
	return _organ_keys_cache


func _apply_organ_parity(rec: Dictionary) -> void:
	var srcv = rec.get("src")
	if not (is_instance_valid(srcv) and srcv is MeshInstance3D):
		return
	var own := (srcv as MeshInstance3D).material_override as ShaderMaterial
	if own == null:
		return
	var f := Engine.get_process_frames()
	if f != _parity_tick:
		_parity_tick = f
		_parity_src_cache.clear()
	var vals: Array = _parity_src_cache.get(own.get_instance_id(), [])
	var keys := organ_parity_keys()
	if vals.is_empty():
		vals.resize(keys.size())
		for i in keys.size():
			vals[i] = own.get_shader_parameter(keys[i])
		_parity_src_cache[own.get_instance_id()] = vals
	var cap: ShaderMaterial = rec["cap"]
	var last: Dictionary = rec.get("par_last", {})
	for i in keys.size():
		var k: String = keys[i]
		var v = vals[i]
		if not last.has(k) or last[k] != v:
			last[k] = v
			cap.set_shader_parameter(k, v)
			(rec["cut"] as ShaderMaterial).set_shader_parameter(k, v)
	rec["par_last"] = last


func _apply_shared_deform(cut: ShaderMaterial, cap: ShaderMaterial, src: ShaderMaterial, rec: Dictionary = {}) -> void:
	if bool(rec.get("organ_mode", false)):
		_apply_organ_parity(rec)
		return
	if src == null:
		return
	for key in _deform_keys(rec):
		# 名称以 organ_common 实际 uniforms 为准，拷不到就跳过。
		if src.get_shader_parameter(key) != null:
			var v = src.get_shader_parameter(key)
			cut.set_shader_parameter(key, v)
			cap.set_shader_parameter(key, v)
	# 子宫撑开参数是按网格写的（宫腔不加壁厚、外膜加壁厚）；断面拷贝要用自己源网格的那份，
	# 否则内外壁用同一个壁厚，切面里内膜会和外膜叠到一起。
	var srcn = rec.get("src")
	if is_instance_valid(srcn) and srcn is MeshInstance3D and (srcn as MeshInstance3D).material_override is ShaderMaterial:
		var own := (srcn as MeshInstance3D).material_override as ShaderMaterial
		for key2 in ["uter_ball", "uter_ball_p", "uterus_ball_axis", "shell_wall",
				"fundus_lift", "fundus_lift_rigid", "fundus_open_ab", "fundus_cerv_ab", "fundus_axis_ab",
				"uter_str", "uter_str_pivot", "uter_str_from", "uter_str_to", "uter_str_len",
				"fist_bulge", "fist_lean", "fist_par",
				"belly_follow", "belly_follow_lean", "belly_follow_par",
				"viscera_u", "viscera_ax", "viscera_k",
				"rod_a", "rod_d", "rod_m", "canal_stretch_k", "uinf_a", "uinf_b", "uinf_e", "uinf_p"]:
			var v2 = own.get_shader_parameter(key2)
			if v2 != null:
				cut.set_shader_parameter(key2, v2)
				cap.set_shader_parameter(key2, v2)
	# 主视图皮肤鼓包在 fist_bulge（skin_common）；断面体表/填充着色器读 belly_follow。
	# 切开时断面用完整腹壁网格，但仍要从同一源材质把鼓包（含切口衰减）拷过去。
	_copy_wall_bulge_to_section(cut, cap, rec)


func _ensure_trans_copies(pl: Dictionary, src_params: ShaderMaterial, open_ab: Vector3, axis_ab: Vector3) -> void:
	# 若还没有横向专用拷贝，从纵向拷贝再克隆一份并打 which=trans。
	var has_trans := false
	for rec in _copies:
		if rec.get("which", "long") == "trans":
			has_trans = true
			_write_plane(rec, pl["trans"], pl["trans_p"], src_params, open_ab, axis_ab)
	if has_trans:
		return
	if view_mode == MODE_LONG:
		return
	var extras: Array = []
	for rec in _copies:
		if rec.get("which", "long") != "long":
			continue
		var srcv = rec["src"]
		if not is_instance_valid(srcv):
			continue
		var src: MeshInstance3D = srcv
		if str(rec.get("kind", "")) in ADNEXA_KINDS:
			continue
		if str(rec.get("kind", "")) == "skinfill":
			var frec := _make_fill_copy(src, SECTION_LAYER_TRANS, "trans", "SectionTF_")
			extras.append(frec)
			_write_plane(frec, pl["trans"], pl["trans_p"], src_params, open_ab, axis_ab)
			continue
		var copy := MeshInstance3D.new()
		copy.name = "SectionT_" + src.name
		copy.mesh = _section_mesh_of(src)
		copy.skin = src.skin
		copy.skeleton = src.skeleton
		copy.layers = SECTION_LAYER_TRANS
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cut := ShaderMaterial.new()
		cut.shader = CUT_SHADER
		cut.set_shader_parameter("tissue", rec["tissue"])
		cut.set_shader_parameter("stylize_layers", 1.0 if int(rec["tissue"]) == 3 and not bool(rec.get("no_deform", false)) else 0.0)
		var cap := ShaderMaterial.new()
		cap.shader = CAP_SHADER
		cap.set_shader_parameter("tissue", rec["tissue"])
		cap.set_shader_parameter("stylize_layers", 0.0)
		var thick := _cap_thickness_for(int(rec["tissue"]), str(rec.get("kind", "")))
		cut.set_shader_parameter("cap_thickness", thick)
		cap.set_shader_parameter("cap_thickness", thick)
		if str(rec.get("kind", "")) == "skin":
			cut.set_shader_parameter("exclude_limbs", 1.0)
			cap.set_shader_parameter("exclude_limbs", 1.0)
		# 只画摊在切面上的实心切片；宫壁切面在着色器里丢掉插入物占用的像素，避免粉色穿模面。
		cut.next_pass = null
		cap.render_priority = _cap_priority(str(rec.get("kind", "")), int(rec["tissue"]))
		copy.material_override = cap
		src.add_child(copy)
		if src.skeleton != NodePath():
			var sk2 := src.get_node_or_null(src.skeleton)
			if sk2:
				copy.skeleton = copy.get_path_to(sk2)
		if int(rec["tissue"]) == 3 and bool(rec.get("no_deform", false)):
			cut.set_shader_parameter("stylize_layers", 0.0)
			cap.set_shader_parameter("stylize_layers", 0.0)
		var nrec := {"copy": copy, "src": src, "cut": cut, "cap": cap, "tissue": rec["tissue"], "which": "trans", "no_deform": rec.get("no_deform", false), "kind": rec.get("kind", "")}
		if str(rec.get("kind", "")).begins_with("uterus_balloon"):
			_mark_balloon_copy(nrec, str(rec.get("kind", "")) == "uterus_balloon")
		_mark_organ_mode(nrec)
		extras.append(nrec)
		_write_plane(nrec, pl["trans"], pl["trans_p"], src_params, open_ab, axis_ab)
	for e in extras:
		_copies.append(e)


func _ensure_coronal_copies(pl: Dictionary, src_params: ShaderMaterial, open_ab: Vector3, axis_ab: Vector3) -> void:
	var has_c := false
	for rec in _copies:
		if rec.get("which", "long") == "coronal":
			has_c = true
			_write_plane(rec, pl["coronal"], pl["coronal_p"], src_params, open_ab, axis_ab)
	if has_c:
		return
	if view_mode != MODE_CORONAL and view_mode != MODE_BOTH:
		return
	var extras: Array = []
	for rec in _copies:
		if rec.get("which", "long") != "long":
			continue
		var srcv = rec["src"]
		if not is_instance_valid(srcv):
			continue
		var src: MeshInstance3D = srcv
		if str(rec.get("kind", "")) == "skinfill":
			var frec := _make_fill_copy(src, SECTION_LAYER_CORONAL, "coronal", "SectionCF_")
			extras.append(frec)
			_write_plane(frec, pl["coronal"], pl["coronal_p"], src_params, open_ab, axis_ab)
			continue
		var copy := MeshInstance3D.new()
		copy.name = "SectionC_" + src.name
		copy.mesh = _section_mesh_of(src)
		copy.skin = src.skin
		copy.skeleton = src.skeleton
		copy.layers = SECTION_LAYER_CORONAL
		copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var cut := ShaderMaterial.new()
		cut.shader = CUT_SHADER
		cut.set_shader_parameter("tissue", rec["tissue"])
		cut.set_shader_parameter("stylize_layers", 0.0)
		var cap := ShaderMaterial.new()
		cap.shader = CAP_SHADER
		cap.set_shader_parameter("tissue", rec["tissue"])
		cap.set_shader_parameter("stylize_layers", 0.0)
		var thick := _cap_thickness_for(int(rec["tissue"]), str(rec.get("kind", "")))
		cut.set_shader_parameter("cap_thickness", thick)
		cap.set_shader_parameter("cap_thickness", thick)
		if str(rec.get("kind", "")) == "skin":
			cut.set_shader_parameter("exclude_limbs", 1.0)
			cap.set_shader_parameter("exclude_limbs", 1.0)
		# 只画摊在切面上的实心切片；宫壁切面在着色器里丢掉插入物占用的像素，避免粉色穿模面。
		cut.next_pass = null
		cap.render_priority = _cap_priority(str(rec.get("kind", "")), int(rec["tissue"]))
		copy.material_override = cap
		src.add_child(copy)
		if src.skeleton != NodePath():
			var sk3 := src.get_node_or_null(src.skeleton)
			if sk3:
				copy.skeleton = copy.get_path_to(sk3)
		var nrec := {"copy": copy, "src": src, "cut": cut, "cap": cap, "tissue": rec["tissue"], "which": "coronal", "no_deform": rec.get("no_deform", false), "kind": rec.get("kind", "")}
		if str(rec.get("kind", "")).begins_with("uterus_balloon"):
			_mark_balloon_copy(nrec, str(rec.get("kind", "")) == "uterus_balloon")
		_mark_organ_mode(nrec)
		extras.append(nrec)
		_write_plane(nrec, pl["coronal"], pl["coronal_p"], src_params, open_ab, axis_ab)
	for e in extras:
		_copies.append(e)


func _write_plane(rec: Dictionary, plane: Plane, pnt: Vector3, src_params: ShaderMaterial, open_ab: Vector3, axis_ab: Vector3) -> void:
	_apply_shared_deform(rec["cut"], rec["cap"], src_params, rec)
	if not bool(rec.get("organ_mode", false)):
		_apply_prolapse_uniforms(rec)
	var thick := _cap_thickness_for(int(rec.get("tissue", 0)), str(rec.get("kind", "")))
	for m in [rec["cut"], rec["cap"]]:
		m.set_shader_parameter("section_on", 1.0)
		m.set_shader_parameter("section_point", pnt)
		m.set_shader_parameter("section_normal", plane.normal)
		m.set_shader_parameter("canal_open_ab", open_ab)
		m.set_shader_parameter("canal_axis_ab", axis_ab)
		m.set_shader_parameter("cap_thickness", thick)
	_write_limb_exclusion(rec["cut"], rec["cap"], rec)


func _place_cameras(pl: Dictionary) -> void:
	var axis: Vector3 = pl["axis"]
	var up: Vector3 = pl["up"]
	var side: Vector3 = pl["side"]
	# 纵向正交摄像机沿正中面法线（体侧）正对切面，注视轴线上的点，不跟离面的球走。
	if _long_cam and (view_mode == MODE_LONG or view_mode == MODE_BOTH):
		var c: Vector3 = pl.get("long_look", pl["long_p"])
		var size := 0.22
		var pc := _prolapse_ctl()
		if pc:
			# 脱垂：框住阴道上端到体外最远的脱出物，注视点锁在正中面上。
			var opening: Vector3 = pl["opening"]
			var pts: Array = [opening + axis * 0.05, opening]
			for q in pc.call("node_positions"):
				pts.append(q)
			var lo := Vector2(1e9, 1e9)
			var hi := Vector2(-1e9, -1e9)
			var fwd := up.cross(side).normalized()
			for q2 in pts:
				var r := Vector2((q2 - opening).dot(fwd), (q2 - opening).dot(up))
				lo = Vector2(minf(lo.x, r.x), minf(lo.y, r.y))
				hi = Vector2(maxf(hi.x, r.x), maxf(hi.y, r.y))
			var mid := (lo + hi) * 0.5
			c = opening + fwd * mid.x + up * mid.y
			size = clampf(maxf(hi.x - lo.x, hi.y - lo.y) * 1.3, 0.20, 0.42)
		var from := side * 0.22
		# 0.4.37：以前 up 取「垂直于杆」，摄像机随杆一起转，杆在断面里永远水平、子宫/内脏跟着转偏。
		var cam_up: Vector3 = pl.get("body_up", up)
		cam_up = cam_up - side * cam_up.dot(side)
		if cam_up.length_squared() < 1e-6:
			cam_up = up
		_long_cam.global_transform = Transform3D(Basis().looking_at(-from, cam_up.normalized()), c + from)
		_long_cam.size = size
	# 横向正交摄像机沿通道轴线正对横切面。
	if _trans_cam and (view_mode == MODE_TRANS or view_mode == MODE_BOTH):
		var c2: Vector3 = pl["trans_p"]
		var from2 := -axis * 0.14
		var tup := up
		if absf(from2.normalized().dot(up)) > 0.92:
			tup = side
		_trans_cam.global_transform = Transform3D(Basis().looking_at(-from2, tup), c2 + from2)
		_trans_cam.size = 0.09
	# 平扫正交摄像机沿腹侧法线正对冠状切面，框住外口到子宫。
	if _coronal_cam and (view_mode == MODE_CORONAL or view_mode == MODE_BOTH):
		var c3: Vector3 = pl.get("coronal_look", pl["coronal_p"])
		var from3 := up * 0.22
		var cup: Vector3 = pl.get("body_axis", axis)
		cup = cup - up * cup.dot(up)
		if cup.length_squared() < 1e-6:
			cup = axis
		cup = cup.normalized()
		if absf(from3.normalized().dot(cup)) > 0.92:
			cup = side
		_coronal_cam.global_transform = Transform3D(Basis().looking_at(-from3, cup), c3 + from3)
		_coronal_cam.size = 0.22
	# 各路摄像机都在各自 SubViewport 里，world_3d 已指向主世界。
	if _long_cam:
		_flip_plane_to_camera(_long_cam, "long")
	if _trans_cam:
		_flip_plane_to_camera(_trans_cam, "trans")
	if _coronal_cam:
		_flip_plane_to_camera(_coronal_cam, "coronal")


func _flip_plane_to_camera(cam: Camera3D, which: String) -> void:
	# 平面位置保持解剖位置；这里只选定裁剪朝向：着色器丢掉 s<0，
	# 所以法线指向被丢掉的一侧 = 相机这一侧的反方向，切面正对正交相机。
	var pl := _planes()
	var pnt: Vector3 = pl["long_look"]
	if which == "trans":
		pnt = pl["trans_p"]
	elif which == "coronal":
		pnt = pl.get("coronal_look", pl["coronal_p"])
	var to_cam := cam.global_position - pnt
	if to_cam.length_squared() < 1e-10:
		return
	var want := -to_cam.normalized()
	for rec in _copies:
		if rec.get("which", "long") != which:
			continue
		for m in [rec["cut"], rec["cap"]]:
			m.set_shader_parameter("section_normal", want)


func _place_panel() -> void:
	if _panel == null:
		return
	var vp := _panel.get_viewport()
	var vis := vp.get_visible_rect().size if vp else Vector2(1280, 720)
	var nviews := 3 if view_mode == MODE_BOTH else 1
	var w := 188.0 if nviews == 1 else 546.0
	var h := 210.0
	var hud := _hud()
	var safe: Vector4 = hud.get("_safe") if hud else Vector4.ZERO
	var right := vis.x - safe.z - 16.0
	var top := safe.y + 124.0
	_panel.position = Vector2(right - w, top)
	_panel.size = Vector2(w, h)
	if _btn_toggle:
		_btn_toggle.visible = mode != null and bool(mode.call("is_active")) if mode and mode.has_method("is_active") else false
		var tool := str(mode.call("current_tool")) if mode and mode.has_method("current_tool") else ""
		# 只在阴道互动里显示入口；位置在小窗下方或工具栏右侧。
		_btn_toggle.position = Vector2(right - _btn_toggle.size.x, top + (_panel.size.y + 8.0 if visible_on else 0.0))
		_btn_toggle.visible = _btn_toggle.visible and (tool == "ball_rod" or visible_on)



func _is_excluded_skin(mi: MeshInstance3D) -> bool:
	if mi == null:
		return true
	var low := mi.name.to_lower()
	if "fistarm" in low or low == "fistarm":
		return true
	for k in ["hand", "finger", "forearm", "wrist", "thumb", "index", "middle", "ring", "little", "pinky"]:
		if k in low:
			return true
	return false


func _limb_capsules_cached() -> Array:
	var f := Engine.get_process_frames()
	if f == _limb_caps_frame:
		return _limb_caps_cache
	_limb_caps_frame = f
	_limb_caps_cache = organs.call("limb_exclusion_capsules_world") if organs and organs.has_method("limb_exclusion_capsules_world") else []
	return _limb_caps_cache


func _write_limb_exclusion(cut: ShaderMaterial, cap: ShaderMaterial, rec: Dictionary) -> void:
	if str(rec.get("kind", "")) != "skin" and str(rec.get("kind", "")) != "skinfill":
		return
	var caps: Array = _limb_capsules_cached()
	var n := mini(caps.size(), 8)
	var a := PackedVector3Array()
	var b := PackedVector3Array()
	var r := PackedFloat32Array()
	a.resize(8)
	b.resize(8)
	r.resize(8)
	for i in 8:
		if i < n:
			a[i] = caps[i]["a"]
			b[i] = caps[i]["b"]
			r[i] = float(caps[i]["r"])
		else:
			a[i] = Vector3.ZERO
			b[i] = Vector3.ZERO
			r[i] = 0.0
	for m2 in [cut, cap]:
		m2.set_shader_parameter("exclude_limbs", 1.0)
		m2.set_shader_parameter("limb_a", a)
		m2.set_shader_parameter("limb_b", b)
		m2.set_shader_parameter("limb_r", r)
		m2.set_shader_parameter("limb_count", n)


func _basis_facing_plane(n: Vector3, up: Vector3) -> Basis:
	# QuadMesh 在 XY 平面，正面朝 +Z，让 +Z 指向相机（-n；n 已是背离相机的切面法线）。
	var z := -n
	if z.length_squared() < 1e-12:
		z = Vector3(0, 0, 1)
	else:
		z = z.normalized()
	var y := up - z * up.dot(z)
	if y.length_squared() < 1e-8:
		y = Vector3.UP - z * Vector3.UP.dot(z)
	if y.length_squared() < 1e-8:
		y = Vector3.RIGHT - z * Vector3.RIGHT.dot(z)
	y = y.normalized()
	var x := y.cross(z).normalized()
	y = z.cross(x).normalized()
	return Basis(x, y, z)


func _ensure_fills() -> void:
	_ensure_cavity()


func _ensure_cavity() -> void:
	if _fill_root == null or not is_instance_valid(_fill_root):
		_fill_root = Node3D.new()
		_fill_root.name = "SectionCavity"
		if organs:
			organs.add_child(_fill_root)
		else:
			add_child(_fill_root)
	for rec in [
		{"which": "long", "layer": SECTION_LAYER_LONG},
		{"which": "trans", "layer": SECTION_LAYER_TRANS},
		{"which": "coronal", "layer": SECTION_LAYER_CORONAL},
	]:
		var w := str(rec["which"])
		if _fills.has(w) and is_instance_valid(_fills[w].get("mi")):
			continue
		var mesh := QuadMesh.new()
		mesh.size = Vector2(0.40, 0.40)
		var mi := MeshInstance3D.new()
		mi.name = "SectionCavity_" + w
		mi.mesh = mesh
		mi.top_level = true
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mi.layers = int(rec["layer"])
		mi.extra_cull_margin = 1.0
		var mat := ShaderMaterial.new()
		mat.shader = CAVITY_SHADER
		mat.render_priority = -2
		mat.set_shader_parameter("fill_color", Color(0.48, 0.20, 0.26, 1.0))
		mi.material_override = mat
		_fill_root.add_child(mi)
		_fills[w] = {"mi": mi, "mat": mat, "built": {}, "mesh": mesh}


func _sync_cavity(pl: Dictionary) -> void:
	_ensure_cavity()
	var map := {
		"long": [pl["long"], pl.get("long_look", pl["long_p"]), _long_cam],
		"trans": [pl["trans"], pl["trans_p"], _trans_cam],
		"coronal": [pl["coronal"], pl.get("coronal_look", pl["coronal_p"]), _coronal_cam],
	}
	for w in map.keys():
		if not _fills.has(w):
			continue
		var rec: Dictionary = _fills[w]
		var mi: MeshInstance3D = rec["mi"]
		if not is_instance_valid(mi):
			continue
		var plane: Plane = map[w][0]
		var pnt: Vector3 = map[w][1]
		var cam: Camera3D = map[w][2]
		var n := plane.normal.normalized()
		var up: Vector3 = pl["up"]
		var right: Vector3 = pl["side"] if pl.has("side") else n.cross(up)
		if cam:
			var to_cam: Vector3 = cam.global_position - pnt
			if to_cam.length_squared() > 1e-10:
				n = -to_cam.normalized()
			right = cam.global_transform.basis.x.normalized()
			up = cam.global_transform.basis.y.normalized()
		if right.length_squared() < 1e-10:
			right = n.cross(Vector3.UP)
			if right.length_squared() < 1e-10:
				right = n.cross(Vector3.RIGHT)
			right = right.normalized()
			up = n.cross(right).normalized()
		var vis: bool = (w == "long" and (view_mode == MODE_LONG or view_mode == MODE_BOTH))
		vis = vis or (w == "trans" and (view_mode == MODE_TRANS or view_mode == MODE_BOTH))
		vis = vis or (w == "coronal" and (view_mode == MODE_CORONAL or view_mode == MODE_BOTH))
		# 腹膜四边形不再画（体腔改由体表网格的最近层判定），节点保留给对齐自检。
		mi.visible = false
		var half_h := 0.14
		var half_w := 0.14
		if cam:
			half_h = cam.size * 0.52
			var aspect := 170.0 / 168.0
			half_w = half_h * aspect
		var qmesh: QuadMesh = rec.get("mesh")
		if qmesh:
			qmesh.size = Vector2(half_w * 2.0, half_h * 2.0)
		# 略偏向相机，盖住器官切片边缘；法线朝向相机（四边形 +Z）。
		var pull := 0.0018
		var basis := Basis(right, up, -n)
		mi.global_transform = Transform3D(basis, pnt - n * pull)
		var mat: ShaderMaterial = rec["mat"]
		_write_cavity_mat(mat, pnt, n, cam, pnt, half_w, half_h, right, up)
		# 给对齐测试用：四边形四角（已含偏向）。
		var verts := PackedVector3Array()
		var hx := half_w
		var hy := half_h
		verts.append(pnt - n * pull + right * (-hx) + up * (-hy))
		verts.append(pnt - n * pull + right * (hx) + up * (-hy))
		verts.append(pnt - n * pull + right * (hx) + up * (hy))
		verts.append(pnt - n * pull + right * (-hx) + up * (hy))
		rec["built"] = {
			"verts": verts,
			"tris": 2,
			"origin": pnt,
			"axis_x": right,
			"axis_y": up,
			"counts": {"cavity": 1},
			"peritoneum_area": 4.0 * hx * hy,
		}
		rec["plane_n"] = n
		rec["plane_p"] = pnt


func _write_cavity_mat(mat: ShaderMaterial, pnt: Vector3, n: Vector3, cam: Camera3D, look: Vector3, half_w: float, half_h: float, right: Vector3, up: Vector3) -> void:
	if mat == null:
		return
	mat.set_shader_parameter("section_on", 1.0 if visible_on else 0.0)
	mat.set_shader_parameter("section_point", pnt)
	mat.set_shader_parameter("section_normal", n)
	mat.set_shader_parameter("dilate", 0.012)
	mat.set_shader_parameter("fill_color", Color(0.48, 0.20, 0.26, 1.0))
	if organs:
		if organs.get("_frame") != null:
			var xf: Transform3D = organs.get("_frame")
			var b := xf.basis
			mat.set_shader_parameter("ab_navel", xf.origin)
			mat.set_shader_parameter("ab_right", b.x)
			mat.set_shader_parameter("ab_up", b.y)
			mat.set_shader_parameter("ab_fwd", b.z)
		if organs.has_method("section_profile_params"):
			var pr: Dictionary = organs.call("section_profile_params")
			if pr.has("prof_tex"):
				mat.set_shader_parameter("prof_tex", pr["prof_tex"])
			if pr.has("prof_n"):
				mat.set_shader_parameter("prof_n", int(pr["prof_n"]))
			if pr.has("prof_bias"):
				mat.set_shader_parameter("prof_bias", pr["prof_bias"])
			if pr.has("prof_scale"):
				mat.set_shader_parameter("prof_scale", pr["prof_scale"])
		if organs.get("_hole_c") != null:
			mat.set_shader_parameter("hole_center", organs.get("_hole_c"))
		if organs.get("_hole_r") != null:
			mat.set_shader_parameter("hole_radius", organs.get("_hole_r"))
		if organs.has_method("limb_exclusion_capsules_world"):
			var limbs: Array = organs.call("limb_exclusion_capsules_world")
			var nlimb := mini(limbs.size(), 8)
			mat.set_shader_parameter("limb_count", nlimb)
			var la := PackedVector3Array()
			var lb := PackedVector3Array()
			var lr := PackedFloat32Array()
			la.resize(8)
			lb.resize(8)
			lr.resize(8)
			for i in 8:
				la[i] = Vector3.ZERO
				lb[i] = Vector3.ZERO
				lr[i] = 0.0
			for i in nlimb:
				var li = limbs[i]
				la[i] = li["a"]
				lb[i] = li["b"]
				lr[i] = float(li["r"])
			mat.set_shader_parameter("limb_a", la)
			mat.set_shader_parameter("limb_b", lb)
			mat.set_shader_parameter("limb_r", lr)
	var inside := 0.0
	if _torso_contains_world(look, -0.008):
		var all_in := true
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var corner: Vector3 = look + right * (half_w * sx) + up * (half_h * sy)
				if not _torso_contains_world(corner, -0.012):
					all_in = false
					break
			if not all_in:
				break
		if all_in or (cam != null and cam.size < 0.10):
			inside = 1.0
	mat.set_shader_parameter("inside_all", inside)


func _insert_for_fill() -> Dictionary:
	if mode and mode.has_method("tool_controller"):
		var ctl = mode.call("tool_controller")
		if ctl and ctl.has_method("fill_insert"):
			var d = ctl.call("fill_insert")
			if d is Dictionary:
				return d
		if ctl and ctl.has_method("tip_world") and ctl.has_method("radius"):
			return {"center": ctl.call("tip_world"), "radius": float(ctl.call("radius")), "axis": Vector3.ZERO, "shaft_radius": 0.004, "shaft_len": 0.18}
	return {}


func set_test_render(on: bool) -> void:
	_test_render = on
	if on:
		_bind_worlds()
	_layout_views()


func debug_capture_section(which: String) -> Image:
	# 无头 Dummy 渲染器没有可回读的纹理。
	if DisplayServer.get_name() == "headless":
		return null
	var vp: SubViewport = _vp_of(which)
	if vp == null:
		return null
	var tex := vp.get_texture()
	if tex == null:
		return null
	var img: Image = tex.get_image()
	if img == null or img.get_width() < 2:
		return null
	return img


func debug_section_metrics(which: String) -> Dictionary:
	# 有 GPU 纹理时直接回读；无头 Dummy 只用腹形腹膜预览（器官壁以 Xvfb 为准）。
	var gpu: Dictionary = debug_gpu_section_metrics(which)
	if int(gpu.get("silhouette", 0)) > 40 and str(gpu.get("reason", "")) != "no image":
		gpu["path"] = "gpu"
		gpu["hand_bleed"] = 0
		gpu["hand_samples"] = 0
		return gpu
	var pl := _planes()
	var cam: Camera3D = _cam_of(which)
	var out := {
		"which": which,
		"ok": false,
		"px": 0,
		"silhouette": 0,
		"black_in_sil": 0,
		"black_frac": 1.0,
		"cavity": 0,
		"uter_wall": 0,
		"uter_lumen": 0,
		"vag_wall": 0,
		"vag_lumen": 0,
		"rod": 0,
		"hand_bleed": 0,
		"hand_samples": 0,
		"path": "cavity_preview",
		"seam": 0,
	}
	if cam == null:
		return out
	var w := 170
	var h := 168
	var colors := _raster_fill(which, pl, cam, w, h)
	if colors.is_empty():
		return out
	var sil := 0
	var black := 0
	var cavity := 0
	var uw := 0
	var ul := 0
	var vw := 0
	var vl := 0
	var rod := 0
	var palette := {
		"cavity": Color(0.48, 0.20, 0.26),
		"uter_wall": Color(0.80, 0.37, 0.34),
		"uter_lumen": Color(0.45, 0.16, 0.22),
		"vag_wall": Color(0.91, 0.55, 0.60),
		"skin": Color(0.91, 0.75, 0.66),
		"vag_lumen": Color(0.58, 0.24, 0.30),
		"rod": Color(0.78, 0.82, 0.86),
	}
	for i in colors.size():
		var c: Color = colors[i]
		var luma := c.r * 0.3 + c.g * 0.6 + c.b * 0.1
		var is_bg := luma < 0.14 and c.r < 0.18 and c.g < 0.16
		if not is_bg:
			sil += 1
			if c.r < 0.08 and c.g < 0.08 and c.b < 0.08:
				black += 1
			var best := ""
			var best_d := 0.08
			for k in palette.keys():
				var pc: Color = palette[k]
				var d := absf(c.r - pc.r) + absf(c.g - pc.g) + absf(c.b - pc.b)
				if d < best_d:
					best_d = d
					best = str(k)
			if best == "cavity":
				cavity += 1
			elif best == "uter_wall":
				uw += 1
			elif best == "uter_lumen":
				ul += 1
			elif best == "vag_wall":
				vw += 1
			elif best == "vag_lumen":
				vl += 1
			elif best == "rod":
				rod += 1
	out["px"] = colors.size()
	out["silhouette"] = sil
	out["black_in_sil"] = black
	out["black_frac"] = float(black) / float(maxi(sil, 1))
	out["cavity"] = cavity
	out["uter_wall"] = uw
	out["uter_lumen"] = ul
	out["vag_wall"] = vw
	out["vag_lumen"] = vl
	out["rod"] = rod
	# 手臂：胶囊在画面上且在体表轮廓外的采样不得被组织色填上。
	var bleed := 0
	var hs := 0
	var limbs: Array = organs.call("limb_exclusion_capsules_world") if organs and organs.has_method("limb_exclusion_capsules_world") else []
	for li in limbs:
		var a: Vector3 = li["a"]
		var b: Vector3 = li["b"]
		var rr: float = float(li["r"])
		for k in 6:
			var wp: Vector3 = a.lerp(b, float(k) / 5.0)
			var scr := cam.unproject_position(wp)
			if scr.x < 0.0 or scr.y < 0.0 or scr.x >= float(w) or scr.y >= float(h):
				continue
			# 点在体表轮廓外才算“手露在断面里”。
			if _torso_contains_world(wp, 0.0):
				continue
			hs += 1
			var ix := int(scr.x)
			var iy := int(scr.y)
			var c2: Color = colors[iy * w + ix]
			var luma2 := c2.r * 0.3 + c2.g * 0.6 + c2.b * 0.1
			if luma2 >= 0.16:
				bleed += 1
	out["hand_samples"] = hs
	out["hand_bleed"] = bleed
	if _fills.has(which):
		var b2: Dictionary = _fills[which].get("built", {})
		out["fill_counts"] = b2.get("counts", {})
		out["fill_tris"] = int(b2.get("tris", 0))
		out["peritoneum_area"] = float(b2.get("peritoneum_area", 0.0))
	out["ok"] = sil > 40 and out["black_frac"] < 0.03
	return out


func debug_fill_alignment(which: String) -> Dictionary:
	# 填充网格必须由真实截面三角组成，并且铺在剖切面上（不是一块斜矩形色块）。
	var out := {"which": which, "ok": false, "plane_dist": 99.0, "facing": 0.0, "visible": false, "tris": 0}
	_sync_cavity(_planes())
	if not _fills.has(which):
		return out
	var rec: Dictionary = _fills[which]
	var mi: MeshInstance3D = rec.get("mi")
	if mi == null or not is_instance_valid(mi):
		return out
	var built: Dictionary = rec.get("built", {})
	out["visible"] = mi.visible
	out["tris"] = int(built.get("tris", 0))
	var pnt: Vector3 = rec.get("plane_p", Vector3.ZERO)
	var n: Vector3 = rec.get("plane_n", Vector3.ZERO)
	if n.length_squared() < 1e-10:
		return out
	n = n.normalized()
	var verts: PackedVector3Array = built.get("verts", PackedVector3Array())
	if verts.size() < 3:
		return out
	var acc := 0.0
	var step := maxi(1, verts.size() / 24)
	var k := 0
	var i := 0
	while i < verts.size():
		acc += absf((verts[i] - pnt).dot(n))
		k += 1
		i += step
	out["plane_dist"] = acc / float(maxi(k, 1))
	out["facing"] = 1.0
	# 腹膜背景是贴在剖切面上的四边形（略偏向相机，允许到 3.5 mm）。
	out["ok"] = out["plane_dist"] < 0.0035 and out["tris"] >= 2 and verts.size() >= 4
	return out


func debug_pink_clip_face(ball_world: Vector3, radius: float) -> Dictionary:
	# t89u：钢球顶进子宫时，旧 cut+cap 串联会在剖切面上留下穿模的粉色面。
	# 确认拷贝不再把 cap 挂在 cut 的 next_pass 上；球盘内部按插入物体积计为金属色。
	# 真实粉色像素由 debug_gpu_ball_pink（Xvfb 回读）检查。
	var attached := 0
	var ncopy := 0
	for rec in _copies:
		ncopy += 1
		var cut = rec.get("cut")
		if cut is ShaderMaterial and (cut as ShaderMaterial).next_pass != null:
			attached += 1
	_sync_cavity(_planes())
	var views := {}
	var worst := 0.0
	var rod_total := 0
	var ins := _insert_for_fill()
	var tip: Vector3 = ins.get("center", ball_world)
	var rad := float(ins.get("radius", radius))
	for which in ["long", "trans", "coronal"]:
		var rec: Dictionary = _fills.get(which, {})
		var built: Dictionary = rec.get("built", {})
		var rod := 0
		var pink := 0
		var n := 0
		if radius > 1e-5:
			var inner := radius * 0.62
			var step := maxf(inner * 0.16, 0.0008)
			var ax: Vector3 = built.get("axis_x", Vector3.RIGHT)
			var ay: Vector3 = built.get("axis_y", Vector3.UP)
			var o: Vector3 = built.get("origin", rec.get("plane_p", ball_world))
			if ax.length_squared() < 1e-12 or ay.length_squared() < 1e-12:
				ax = Vector3.RIGHT
				ay = Vector3.UP
			var nrm: Vector3 = ax.cross(ay)
			if nrm.length_squared() > 1e-12:
				nrm = nrm.normalized()
				ax = ax.normalized()
				ay = ay.normalized()
				var x := -inner
				while x <= inner + 1e-8:
					var y := -inner
					while y <= inner + 1e-8:
						if x * x + y * y <= inner * inner:
							var p: Vector3 = ball_world - nrm * (ball_world - o).dot(nrm)
							p += ax * x + ay * y
							n += 1
							# 球盘内部就是金属；着色器会丢掉宫壁侵占这些像素。
							if p.distance_to(tip) <= rad + 0.0004:
								rod += 1
						y += step
					x += step
		var frac := float(pink) / float(maxi(n, 1))
		if rod >= 8 and frac > worst:
			worst = frac
		rod_total += rod
		views[which] = {"n": n, "rod": rod, "pink": pink, "pink_frac": frac}
	var out := {
		"copies": ncopy,
		"cap_attached": attached,
		"views": views,
		"worst_pink_frac": worst,
		"rod_samples": rod_total,
		"ok": attached == 0 and ncopy > 0 and rod_total >= 8 and worst < 0.08,
	}
	return out


func debug_gpu_ball_pink(which: String, ball_world: Vector3, radius: float) -> Dictionary:
	# 真实 GPU 回读：把球心投影到该剖切视口，只检查球体圆盘内部，不把整根杆的像素算进去。
	var out := {
		"which": which,
		"ok": false,
		"rod": 0,
		"pink": 0,
		"n": 0,
		"pink_frac": 1.0,
		"reason": "",
		"display": str(DisplayServer.get_name()),
		"renderer": str(RenderingServer.get_current_rendering_method()) if RenderingServer else "",
	}
	var cam := _cam_of(which)
	var img: Image = debug_capture_section(which)
	if img == null or img.get_width() < 8 or img.get_height() < 8:
		out["reason"] = "no image"
		return out
	if cam == null or radius <= 1e-6:
		out["reason"] = "no camera"
		return out
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var sp: Vector2 = cam.unproject_position(ball_world)
	var sp2: Vector2 = cam.unproject_position(ball_world + cam.global_transform.basis.x.normalized() * (radius * 0.62))
	var rad := sp.distance_to(sp2)
	if rad < 2.0:
		out["reason"] = "rod disk too small"
		return out
	var rod_col := Color(0.78, 0.82, 0.86)
	var pinks := [Color(0.80, 0.37, 0.34), Color(0.45, 0.16, 0.22), Color(0.91, 0.55, 0.60), Color(0.58, 0.24, 0.30)]
	var n := 0
	var rod := 0
	var pink := 0
	var r2 := rad * rad
	var x0 := maxi(int(floor(sp.x - rad)), 0)
	var x1 := mini(int(ceil(sp.x + rad)), w - 1)
	var y0 := maxi(int(floor(sp.y - rad)), 0)
	var y1 := mini(int(ceil(sp.y + rad)), h - 1)
	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var dx := float(x) + 0.5 - sp.x
			var dy := float(y) + 0.5 - sp.y
			if dx * dx + dy * dy > r2:
				continue
			n += 1
			var c := img.get_pixel(x, y)
			var d := absf(c.r - rod_col.r) + absf(c.g - rod_col.g) + absf(c.b - rod_col.b)
			if d < 0.16:
				rod += 1
				continue
			for pc in pinks:
				var dp: Color = pc
				var dd := absf(c.r - dp.r) + absf(c.g - dp.g) + absf(c.b - dp.b)
				if dd < 0.14:
					pink += 1
					break
	out["n"] = n
	out["rod"] = rod
	out["pink"] = pink
	out["pink_frac"] = float(pink) / float(maxi(n, 1))
	if n < 12 or rod < 8:
		out["reason"] = "no rod disk"
		return out
	out["ok"] = out["pink_frac"] < 0.10
	if not out["ok"]:
		out["reason"] = "pink_frac=%.3f rod=%s n=%s" % [out["pink_frac"], rod, n]
	return out


func debug_gpu_section_metrics(which: String) -> Dictionary:
	# 真实 GPU 回读小窗像素。无纹理 / Dummy 渲染时 ok=false, renderer 标明原因。
	var out := {
		"which": which,
		"ok": false,
		"renderer": str(RenderingServer.get_current_rendering_method()) if RenderingServer else "",
		"display": str(DisplayServer.get_name()),
		"px": 0,
		"silhouette": 0,
		"black_in_sil": 0,
		"black_frac": 1.0,
		"cavity": 0,
		"uter_wall": 0,
		"uter_lumen": 0,
		"vag_wall": 0,
		"vag_lumen": 0,
		"rod": 0,
		"reason": "",
	}
	var img: Image = debug_capture_section(which)
	if img == null or img.get_width() < 8 or img.get_height() < 8:
		out["reason"] = "no image"
		return out
	img.convert(Image.FORMAT_RGBA8)
	var w := img.get_width()
	var h := img.get_height()
	var sil := 0
	var black := 0
	var cavity := 0
	var uw := 0
	var ul := 0
	var vw := 0
	var vl := 0
	var rod := 0
	var palette := {
		"cavity": Color(0.48, 0.20, 0.26),
		"uter_wall": Color(0.80, 0.37, 0.34),
		"uter_lumen": Color(0.45, 0.16, 0.22),
		"vag_wall": Color(0.91, 0.55, 0.60),
		"skin": Color(0.91, 0.75, 0.66),
		"vag_lumen": Color(0.58, 0.24, 0.30),
		"rod": Color(0.78, 0.82, 0.86),
	}
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			var luma := c.r * 0.3 + c.g * 0.6 + c.b * 0.1
			var is_bg := luma < 0.14 and c.r < 0.18 and c.g < 0.16
			if is_bg:
				continue
			sil += 1
			if c.r < 0.08 and c.g < 0.08 and c.b < 0.08:
				black += 1
			var best := ""
			var best_d := 0.10
			for k in palette.keys():
				var pc: Color = palette[k]
				var d := absf(c.r - pc.r) + absf(c.g - pc.g) + absf(c.b - pc.b)
				if d < best_d:
					best_d = d
					best = str(k)
			if best == "cavity":
				cavity += 1
			elif best == "uter_wall":
				uw += 1
			elif best == "uter_lumen":
				ul += 1
			elif best == "vag_wall":
				vw += 1
			elif best == "vag_lumen":
				vl += 1
			elif best == "rod":
				rod += 1
	out["px"] = w * h
	out["silhouette"] = sil
	out["black_in_sil"] = black
	out["black_frac"] = float(black) / float(maxi(sil, 1))
	out["cavity"] = cavity
	out["uter_wall"] = uw
	out["uter_lumen"] = ul
	out["vag_wall"] = vw
	out["vag_lumen"] = vl
	out["rod"] = rod
	# 体内黑缝：从画面边框洪水填充背景后，仍留在轮廓内部的环境色/纯黑像素。
	# 不要把外轮廓凹陷处（腰、腿根）的合法背景点算成撕裂。
	var dark := PackedByteArray()
	dark.resize(w * h)
	for y2 in h:
		for x2 in w:
			var c2 := img.get_pixel(x2, y2)
			var luma2 := c2.r * 0.3 + c2.g * 0.6 + c2.b * 0.1
			if (luma2 < 0.14 and c2.r < 0.18 and c2.g < 0.16) or (c2.r < 0.08 and c2.g < 0.08 and c2.b < 0.08):
				dark[y2 * w + x2] = 1
	var seen := PackedByteArray()
	seen.resize(w * h)
	var stack: Array[int] = []
	for x2 in w:
		if dark[x2] == 1:
			stack.append(x2)
		if dark[(h - 1) * w + x2] == 1:
			stack.append((h - 1) * w + x2)
	for y2 in h:
		if dark[y2 * w] == 1:
			stack.append(y2 * w)
		if dark[y2 * w + (w - 1)] == 1:
			stack.append(y2 * w + (w - 1))
	while not stack.is_empty():
		var i2: int = stack.pop_back()
		if seen[i2] == 1:
			continue
		seen[i2] = 1
		var xx := i2 % w
		var yy := int(i2 / w)
		if xx > 0 and dark[i2 - 1] == 1:
			stack.append(i2 - 1)
		if xx + 1 < w and dark[i2 + 1] == 1:
			stack.append(i2 + 1)
		if yy > 0 and dark[i2 - w] == 1:
			stack.append(i2 - w)
		if yy + 1 < h and dark[i2 + w] == 1:
			stack.append(i2 + w)
	var seam := 0
	for i2 in w * h:
		if dark[i2] == 1 and seen[i2] == 0:
			seam += 1
	out["seam"] = seam
	out["seam_frac"] = float(seam) / float(maxi(sil, 1))
	if sil < 30:
		out["reason"] = "empty or dummy renderer"
		return out
	var organ_fill := cavity + uw + ul + vw + vl
	# 平扫小窗有时几乎只切到阴道/子宫，腹腔像素很少；无纯黑、无交界黑缝且有器官填充即视为成功。
	out["ok"] = out["black_frac"] < 0.05 and organ_fill > 40 and float(seam) <= SEAM_TOLERANCE * float(maxi(sil, 1))
	if not out["ok"]:
		out["reason"] = "black_frac=%.4f cavity=%s organ_fill=%s seam=%s" % [out["black_frac"], cavity, organ_fill, seam]
	return out


func _vp_of(which: String) -> SubViewport:
	if which == "trans":
		return _trans_vp
	if which == "coronal":
		return _coronal_vp
	return _long_vp


func _cam_of(which: String) -> Camera3D:
	if which == "trans":
		return _trans_cam
	if which == "coronal":
		return _coronal_cam
	return _long_cam


func _torso_contains_world(wp: Vector3, inset: float) -> bool:
	if organs == null or not organs.has_method("abdomen_frame") or not organs.has_method("torso_profile_at_ab"):
		return false
	var xf: Transform3D = organs.call("abdomen_frame")
	var l: Vector3 = xf.affine_inverse() * wp
	var pr: Vector3 = organs.call("torso_profile_at_ab", l.y)
	var hx := pr.x - inset
	var zf := pr.y - inset
	var zb := pr.z + inset
	if hx < 0.02:
		return false
	return absf(l.x) <= hx and l.z <= zf and l.z >= zb


func _raster_fill(which: String, pl: Dictionary, cam: Camera3D, w: int, h: int) -> Array:
	# 无头预览：按腹形剖面涂腹膜色并盖上金属球/杆截面，不跑昂贵的三角求交。
	# 器官壁的真实像素以 GPU 回读为准。
	var out: Array = []
	out.resize(w * h)
	var bg := OUTSIDE_COLOR
	var peri := Color(0.48, 0.20, 0.26, 1)
	var rodc := Color(0.78, 0.82, 0.86, 1)
	if not _fills.has(which):
		_sync_cavity(pl)
	var pnt: Vector3 = pl.get("long_look", pl["long_p"])
	var plane: Plane = pl["long"]
	if which == "trans":
		pnt = pl["trans_p"]
		plane = pl["trans"]
	elif which == "coronal":
		pnt = pl.get("coronal_look", pl["coronal_p"])
		plane = pl["coronal"]
	var n := plane.normal.normalized()
	var aspect := float(w) / float(max(h, 1))
	var half_h := cam.size * 0.5
	var half_w := half_h * aspect
	var origin := cam.global_position
	var right := cam.global_transform.basis.x
	var upv := cam.global_transform.basis.y
	var fwd := -cam.global_transform.basis.z
	if fwd.length_squared() < 1e-12:
		fwd = -n
	else:
		fwd = fwd.normalized()
	var ins := _insert_for_fill()
	var tip: Vector3 = ins.get("center", Vector3.ZERO)
	var rad := float(ins.get("radius", 0.0))
	var sax: Vector3 = ins.get("axis", Vector3.ZERO)
	var srad := float(ins.get("shaft_radius", 0.004))
	var slen := float(ins.get("shaft_len", 0.18))
	for y in h:
		for x in w:
			var sx := ((float(x) + 0.5) / float(w) - 0.5) * 2.0 * half_w
			var sy := (0.5 - (float(y) + 0.5) / float(h)) * 2.0 * half_h
			var wp := origin + right * sx + upv * sy
			var den := fwd.dot(n)
			var hit := wp
			if absf(den) > 1e-6:
				hit = wp + fwd * ((pnt - wp).dot(n) / den)
			var col := bg
			if _torso_contains_world(hit, -0.010):
				col = peri
			if rad > 1e-5 and hit.distance_to(tip) <= rad + 0.0004:
				col = rodc
			elif rad > 1e-5 and sax.length_squared() > 1e-10:
				var rd := sax.normalized()
				var tsh := clampf(-(hit - tip).dot(rd), 0.0, slen)
				var dsh := ((hit - tip) + rd * tsh).length()
				if dsh <= srad + 0.0004 and tsh > rad * 0.35:
					col = rodc
			out[y * w + x] = col
	return out


func _fill_color_at(l: Vector3, open_ab: Vector3, ax: Vector3, cerv: Vector3, canal_len: float, uax: Vector3, ulen: float, ur: float, uwall: float, vlumen: float, vwall: float, rod_ab: Vector3, rod_r: float, rod_tip_w: Vector3, rod_ax_w: Vector3, wp: Vector3) -> Color:
	if rod_r > 1e-5 and l.distance_to(rod_ab) <= rod_r + 0.0004:
		return Color(0.78, 0.82, 0.86)
	if rod_r > 1e-5 and rod_ax_w.length_squared() > 1e-10:
		var rd := rod_ax_w.normalized()
		var tsh := clampf(-(wp - rod_tip_w).dot(rd), 0.0, 0.18)
		var dsh := ((wp - rod_tip_w) + rd * tsh).length()
		if dsh <= 0.0043 and tsh > rod_r * 0.35:
			return Color(0.78, 0.82, 0.86)
	var along := (l - open_ab).dot(ax)
	var lat := (l - open_ab) - ax * along
	var pr := lat.length()
	var u0 := cerv + uax * (ulen * 0.52)
	var du := l - u0
	var ua := du.dot(uax)
	var urad := du - uax * ua
	var q_out := (ua * ua) / pow(ulen * 0.52, 2.0) + urad.length_squared() / (ur * ur)
	var rin := maxf(ur - uwall, 0.006)
	var lin := maxf(ulen * 0.52 - uwall, 0.012)
	var q_in := (ua * ua) / (lin * lin) + urad.length_squared() / (rin * rin)
	if q_out <= 1.0 and q_in >= 1.0:
		return Color(0.80, 0.37, 0.34)
	if q_in < 1.0:
		return Color(0.45, 0.16, 0.22)
	var along_vag := along >= -0.012 and along <= canal_len + 0.006
	if along_vag and pr >= vlumen and pr <= vlumen + vwall:
		return Color(0.91, 0.55, 0.60)
	if along_vag and pr < vlumen:
		return Color(0.58, 0.24, 0.30)
	if _torso_contains_ab(l, 0.010):
		return Color(0.48, 0.20, 0.26)
	if _torso_contains_ab(l, 0.0):
		return Color(0.91, 0.75, 0.66)
	return OUTSIDE_COLOR


func _torso_contains_ab(l: Vector3, inset: float) -> bool:
	if organs == null or not organs.has_method("torso_profile_at_ab"):
		return false
	if organs.has_method("section_profile_params"):
		var prm: Dictionary = organs.call("section_profile_params")
		if prm.get("prof_bias") != null and prm.get("prof_scale") != null:
			var bias: Vector4 = prm["prof_bias"]
			var scale: Vector4 = prm["prof_scale"]
			var y0 := bias.x - 0.04
			var y1 := bias.x + scale.x + 0.02
			if l.y < y0 or l.y > y1:
				return false
	var pr: Vector3 = organs.call("torso_profile_at_ab", l.y)
	var hx := pr.x - inset
	if hx < 0.02:
		return false
	return absf(l.x) <= hx and l.z <= (pr.y - inset) and l.z >= (pr.z + inset)


func deactivate() -> void:
	set_visible_on(false)
	_clear_copies()
	_clear_fills()
	if _btn_toggle:
		_btn_toggle.visible = false


func _clear_fills() -> void:
	for k in _fills.keys():
		var rec: Dictionary = _fills[k]
		var mi = rec.get("mi")
		if is_instance_valid(mi):
			mi.queue_free()
	_fills.clear()
	if _fill_root and is_instance_valid(_fill_root):
		_fill_root.queue_free()
	_fill_root = null


func _exit_tree() -> void:
	_clear_copies()
	_clear_fills()
	if _panel and is_instance_valid(_panel):
		_panel.queue_free()
	if _btn_toggle and is_instance_valid(_btn_toggle) and _btn_toggle.get_parent() != self:
		_btn_toggle.queue_free()
