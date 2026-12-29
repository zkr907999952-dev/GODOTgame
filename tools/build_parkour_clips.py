"""Bake SoftLoco xyzw rotations in the +Z forward character frame."""
import json
import math
from pathlib import Path

folder = Path("assets/characters/tifa")
idle = json.loads((folder / "loco-clips.json").read_text())["clips"]["standIdle"]["bones"]
assert len(idle) == 19
def ramp(a, b, t):
    u = min(1, max(0, (t-a)/(b-a)))
    return u*u*(3-2*u)


clips = {}
for move, duration in zip("Vault Mantle HangIdle ShimmyL ShimmyR ClimbUp Roll".split(),
                          (.76, .96, 2.4, .84, .84, 1.12, .68)):
    tracks = {name: [] for name in idle}
    heights = []
    loop = move.startswith(("Hang", "Shimmy"))
    roll = move == "Roll"
    vault = move == "Vault"
    for i in range(41):
        t = i / (41 if loop else 40)
        wave = math.sin(math.tau * t)
        bend = .4 + .05 * wave if loop else math.sin(math.pi * t)**2
        pull = push = 0
        legs = bend
        if not loop and not roll:
            lift = .45 if move == "ClimbUp" else .32
            pull = ramp(0, lift*.6, t)*(1-ramp(lift-.12, lift+.09, t))
            push = ramp(lift-.12, lift+.09, t)*(1-ramp(lift+.13, .84, t))
            bend = .68*pull + .89*push
            legs = ramp(.05, lift+.1, t)*(1-ramp(lift+.14, .95, t))
        stride = wave * (-1 if move.endswith("L") else 1) if move.startswith("Shimmy") else .1 * wave
        heights.append(round(-(.34 if roll else .24 if vault else .14) * bend, 6))
        for name, frames in idle.items():
            side = 1 if name.startswith("L") else -1
            angle = 0
            if name == "C_Hip_a":
                angle = math.tau * t if roll else .29 * bend
            elif "Spine" in name:
                angle = (.38 if roll else .16) * bend
            elif "UpperLeg" in name:
                angle = -(1.98 if roll else 1.35 + side * .43) * legs + side * stride * .32
            elif "Foreleg" in name:
                angle = (2.22 if roll else 1.64) * legs
            elif "Foot" in name:
                angle = -.44 * legs
            elif "UpperArm" in name:
                angle = -1.6 * bend + side * stride * .25
            elif "Forearm" in name:
                angle = -.91 * bend
            if not loop and not roll:
                if "UpperArm" in name:
                    angle = -1.12*pull + .18*push
                elif "Forearm" in name:
                    angle = -.81*pull - .37*push
            x, y, z, w = frames[0]
            c, s = math.cos(angle / 2), math.sin(angle / 2)
            q = [c*x+s*w, c*y-s*z, c*z+s*y, c*w-s*x]
            tracks[name].append([round(v / math.hypot(*q), 8) for v in q])
    clips["parkour"+move] = dict(dur=duration, n=41, bones=tracks, hipY=heights)
(folder / "parkour-clips.json").write_text(json.dumps(dict(clips=clips), separators=(",", ":"))+"\n")
