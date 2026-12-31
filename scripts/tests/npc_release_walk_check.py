"""GB-199 needs a release template. The editor accepts bare free() in a preload."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
TEMPLATE = Path("/home/box/.local/share/godot/export_templates/4.7.2.stable/linux_release.x86_64")
PROBE = """extends Node

func _ready():
	run.call_deferred()

func run():
	var a = load("res://scenes/npc/pedestrian.tscn").instantiate()
	add_child(a)
	if not a.clips.has("walk") or not a.clips.has("run") or a.names.is_empty() or a.PALETTES.is_empty():
		print("FAIL npc_agent static initialization")
		get_tree().quit(1)
		return
	a.factory = a.Factory.new()
	var desc = a.factory.build_appearance(661, "female", "tourist", {})
	a.activate(a.Graph.new(), RandomNumberGenerator.new(), Vector3.ZERO, 0, "female", "tourist", desc, true)
	var rig = a.character.get_node("Skeleton3D")
	var drop = a.ClothingDrop.new()
	drop.place(a, rig, "", {"npc_drops":false})
	await get_tree().process_frame
	if is_instance_valid(drop):
		print("FAIL discarded clothing still alive")
		get_tree().quit(1)
		return
	var foot = rig.find_bone("foot_l")
	a._direction = Vector3.FORWARD
	for sync in [true, false]:
		a.core_options.npc_walk_phase_sync = sync
		for gait in ["walk", "run", "life/limp_walk"]:
			a.state = a.State.FLEE if gait == "run" else a.State.WALK
			a.velocity = a._direction * (3.2 if gait == "run" else 1.4)
			a.injury = "leg" if gait == "life/limp_walk" else ""
			a.advance_animation(.12)
			var first = rig.get_bone_global_pose(foot).origin
			var phase = a.player.current_animation_position
			a.advance_animation(.12)
			var travel = first.distance_to(rig.get_bone_global_pose(foot).origin)
			print(gait, " sync=", sync, " foot travel=", travel)
			if a.player.current_animation != gait or a.player.current_animation_position == phase or travel < .01:
				print("FAIL ", gait)
				get_tree().quit(1)
				return
	print("release walk OK")
	get_tree().quit()
"""


def main():
    # Release templates resolve the project next to the executable and ignore -s.
    with tempfile.TemporaryDirectory(dir="/workspace/notes/wip") as directory:
        work = Path(directory)
        for name in ("assets", "scripts", "scenes", "shaders", ".godot"):
            (work / name).symlink_to(ROOT / name)
        (work / "project.godot").write_text('[application]\nrun/main_scene="res://probe.tscn"\n')
        (work / "probe.tscn").write_text(
            '[gd_scene format=3]\n[ext_resource type="Script" path="res://probe.gd" id="1"]\n'
            '[node name="Probe" type="Node"]\nscript = ExtResource("1")\n')
        (work / "probe.gd").write_text(PROBE)
        exe = shutil.copy(TEMPLATE, work / "release")
        result = subprocess.run([exe, "--headless", "--quit-after", "60"], cwd=work,
                                env=dict(os.environ, HOME=directory), timeout=60, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(result.stdout)
        failed = result.returncode != 0 or "ERROR:" in result.stdout or "release walk OK" not in result.stdout
        print("npc_release_walk_check: fails=", int(failed), sep="")
        return int(failed)


if __name__ == "__main__":
    raise SystemExit(main())
