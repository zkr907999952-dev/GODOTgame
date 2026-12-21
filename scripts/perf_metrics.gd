class_name PerfMetrics
extends RefCounted
## snapshot() keys (integer counters):
## timings[module] = {usec, calls, frames}. Frames are distinct process frames
## with a timed call, shared by all instances (including physics substeps).
## Timed modules: endoscope, surgery, gut_rope, adnexa_chain,
## surgery_flap_verlet, organ_rig, soft_secondary, soft_loco. Timings are inclusive.
## mesh[module] = {rebuilds, new_meshes, clears, surface_adds} for gut_rope,
## adnexa_chain and surgery_flap_verlet. A rebuild is one surface submission.
## viewport_refreshes[module] = eligible viewport-frames, including in headless
## (endoscope_mode and cross_section_view, the latter summed across 3 viewports).
## characters = {active, visible}: in-tree player/clones and their visibility
## in the scene tree, sampled on snapshot while enabled and frozen while disabled.
## reset() clears the counters and last character sample, keeping the enable state.

const TIMING_KEYS := [
	"endoscope", "surgery", "gut_rope", "adnexa_chain",
	"surgery_flap_verlet", "organ_rig", "soft_secondary", "soft_loco",
]
const MESH_KEYS := ["gut_rope", "adnexa_chain", "surgery_flap_verlet"]

static var enabled := false
static var _timings := {}
static var _last_frame := {}
static var _mesh := {}
static var _viewport_refreshes := {}
static var _characters := {"active": 0, "visible": 0}


static func set_enabled(on: bool) -> void:
	if on and _timings.is_empty():
		reset()
	if not on and enabled:
		_sample_characters()
	enabled = on


static func is_enabled() -> bool:
	return enabled


static func reset() -> void:
	_timings.clear()
	_last_frame.clear()
	for key in TIMING_KEYS:
		_timings[key] = {"usec": 0, "calls": 0, "frames": 0}
	_mesh.clear()
	for key in MESH_KEYS:
		_mesh[key] = {"rebuilds": 0, "new_meshes": 0, "clears": 0, "surface_adds": 0}
	_viewport_refreshes = {"endoscope_mode": 0, "cross_section_view": 0}
	_characters = {"active": 0, "visible": 0}


static func snapshot() -> Dictionary:
	if _timings.is_empty():
		reset()
	if enabled:
		_sample_characters()
	return {
		"timings": _timings.duplicate(true),
		"mesh": _mesh.duplicate(true),
		"viewport_refreshes": _viewport_refreshes.duplicate(),
		"characters": _characters.duplicate(),
	}


static func finish_timing(key: String, started: int) -> void:
	var elapsed := Time.get_ticks_usec() - started
	var counts: Dictionary = _timings[key]
	counts["usec"] += elapsed
	counts["calls"] += 1
	var frame := Engine.get_process_frames()
	if _last_frame.get(key, -1) != frame:
		_last_frame[key] = frame
		counts["frames"] += 1


static func count_mesh(key: String, operation: String) -> void:
	var counts: Dictionary = _mesh[key]
	counts[operation] += 1
	if operation == "surface_adds":
		counts["rebuilds"] += 1


static func sample_viewport(key: String, viewport: SubViewport, consumer: Control = null) -> void:
	if viewport == null:
		return
	match viewport.render_target_update_mode:
		SubViewport.UPDATE_ALWAYS, SubViewport.UPDATE_ONCE:
			_viewport_refreshes[key] += 1
		SubViewport.UPDATE_WHEN_VISIBLE, SubViewport.UPDATE_WHEN_PARENT_VISIBLE:
			if consumer != null and consumer.is_visible_in_tree():
				_viewport_refreshes[key] += 1


static func _sample_characters() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var active := 0
	var visible := 0
	if tree:
		# The player and CloneDoll register in health_body on ready.
		for body in tree.get_nodes_in_group("health_body"):
			if body is Node3D and not body.is_queued_for_deletion():
				active += 1
				if body.is_visible_in_tree():
					visible += 1
	_characters = {"active": active, "visible": visible}
