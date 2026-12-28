"""Bake paired SoftLoco tracks with Python 3 or Blender --background --python."""
import json
import math
from pathlib import Path

folder = Path(__file__).resolve().parents[1] / "assets/characters/tifa"
idle = json.loads((folder / "loco-clips.json").read_text())["clips"]["standIdle"]["bones"]
assert len(idle) == 19 and "C_Head_a" not in idle


def bake(stage, role, duration):
    loop = stage == "loop"
    n = 60 if loop else 16
    tracks = {name: [] for name in idle}
    heights = []
    for i in range(n):
        t = i / (n if loop else n - 1)
        k = 1 if loop else (t if stage == "enter" else 1 - t)
        phase = math.tau * (t if loop else 0) + role * 1.3
        sway = math.sin(phase)
        breath = math.sin(phase + .42)
        heights.append(round(.001 * k * breath, 7))
        for name, frames in idle.items():
            # Counter-rotate the thighs to keep the stance planted.
            pitch = roll = 0
            if name == "C_Hip_a":
                roll = .012 * sway
            elif "UpperLeg" in name:
                roll = -.012 * sway
            elif "Spine" in name:
                pitch = .023 + .005 * breath
                roll = -.006 * sway
            elif "Neck" in name:
                pitch = -.055
            elif "Shoulder" in name:
                pitch = -.08 + .02 * breath
            elif "UpperArm" in name:
                pitch = -.6
            elif "Forearm" in name:
                pitch = -.49
            x, y, z, w = frames[0]
            c, s = math.cos(k * pitch / 2), math.sin(k * pitch / 2)
            x, y, z, w = c*x+s*w, c*y-s*z, c*z+s*y, c*w-s*x
            c, s = math.cos(k * roll / 2), math.sin(k * roll / 2)
            q = c*x-s*y, c*y+s*x, c*z+s*w, c*w-s*z
            tracks[name].append([round(v / math.hypot(*q), 8) for v in q])
    return dict(n=n, dur=duration, bones=tracks, hipY=heights)


pairs = {}
for stage, duration in (("enter", .48), ("loop", 3.2), ("exit", .44)):
    pairs["mutual_caress_1_" + stage] = dict(
        A=bake(stage, 0, duration), B=bake(stage, 1, duration),
        offset=[0, 0, .43], yaw=math.pi, dur=duration)
(folder / "pair-clips.json").write_text(json.dumps(pairs, separators=(",", ":")) + "\n")
