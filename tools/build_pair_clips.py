"""Bake paired SoftLoco tracks with Python 3 or Blender --background --python."""
import json
import math
from pathlib import Path

folder = Path(__file__).resolve().parents[1] / "assets/characters/tifa"
idle = json.loads((folder / "loco-clips.json").read_text())["clips"]["standIdle"]["bones"]
assert len(idle) == 19 and "C_Head_a" not in idle


def bake(stage, role, duration, navel=False):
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
            if not navel:
                lower = name.startswith("R_" if role == 0 else "L_")
                sign = 1 if role == 0 else -1
                if name == "C_Hip_a":
                    pitch = -.89
                elif "UpperLeg" in name:
                    pitch = .89
                    roll += .15 if name.startswith("L_") else -.15
                elif name == "C_Spine_a":
                    pitch = 1.24
                    roll = sign*.29
                elif "Shoulder" in name and lower:
                    roll = sign*.46
                elif "Neck" in name:
                    pitch = -.21
                    roll = -sign*.29
            else:
                # Press from the pelvis, counter-rotate the thighs and arch on release.
                cycle = math.tau*t if loop else 0
                press = .5 - .5*math.cos(cycle)
                tilt = .015 + (.145 if role else .052)*press
                roll = 0
                if name == "C_Hip_a":
                    pitch = tilt
                elif "UpperLeg" in name:
                    pitch = -tilt
                elif "Spine" in name:
                    pitch = (-.012-.031*press+.006*math.sin(cycle)) if role else .013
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
        offset=[0, 0, .38], yaw=math.pi, dur=duration)

# Absolute sagittal angles in the bind frame. Positive X tips the torso
# forward and carries the shin backward. Convert to parent-local deltas.
# hip height, pelvis, torso, thigh, shin, spread, foot, arm pitch, arm roll
poses = [
    ([.681, .43, 1.53, -.99, .65, .22, 0, -.24, -.55],
     [.568, .68, 1.13, -1.02, .94, .20, 0, -.4, -.58], [.08, 0, -.566], 0),
    ([.165, -1.28, -.72, -2.45, -.99, -.87, 0, 1.09, -.61],
     [.37, 1.51, 2.05, -.75, 1.48, .18, 2.31, -.25, -.56], [-.035, 0, .67], math.pi),
    ([.444, 1.37, 1.73, -.12, 1.52, .48, 2.22, -.05, -.67],
     [.41, 1.03, 1.23, -.55, 1.49, .045, 2.34, -.38, -.5], [0, 0, -.59], 0),
]


def rotation(x, z=0):
    c, s = math.cos(x/2), math.sin(x/2)
    a, b = math.cos(z/2), math.sin(z/2)
    return s*a, s*b, c*b, c*a


def relative(parent, child):
    x, y, z, w = parent
    a, b, c, d = child
    return [round(v, 8) for v in (w*a-x*d-y*c+z*b, w*b-y*d-z*a+x*c,
                                   w*c-z*d-x*b+y*a, w*d+x*a+y*b+z*c)]


def supported(pose, stage, duration, *, lumbar=None, neck_pitch=None):
    height, pelvis, torso, thigh, shin, spread, foot, arm, roll = pose
    loop = stage == "loop"
    n = 60 if loop else 20
    tracks = {key: [] for key in idle}
    heights = []
    for i in range(n):
        t = i/(n if loop else n-1)
        k = 1 if loop else (t if stage == "enter" else 1-t)
        wave = math.sin(math.tau*t) if loop else 0
        heights.append(round(k*(height-.94511+.003*wave), 7))
        hip = rotation(k*(pelvis+.012*wave))
        tracks["C_Hip_a"].append(relative(rotation(0), hip))
        spine = hip
        for j, link in enumerate("abc", 1):
            angle = pelvis+(torso-pelvis)*j/3
            if lumbar and j < 3:
                angle = lumbar[j-1]
            nxt = rotation(k*(angle+.014*wave))
            tracks["C_Spine_"+link].append(relative(spine, nxt))
            spine = nxt
        neck = neck_pitch if neck_pitch is not None else torso*.58
        tracks["C_Neck_a"].append(relative(spine, rotation(k*neck)))
        for side, sign in (("L_", 1), ("R_", -1)):
            upper = rotation(k*thigh, k*sign*spread)
            lower = rotation(k*shin, k*sign*spread*.35)
            reach = rotation(k*arm, k*sign*roll)
            for bone, parent, child in (
                    ("UpperLeg", hip, upper), ("Foreleg", upper, lower),
                    ("Foot", lower, rotation(k*foot)), ("Shoulder", spine, spine),
                    ("UpperArm", spine, reach), ("Forearm", reach, reach), ("Hand", reach, reach)):
                tracks[side+bone+"_a"].append(relative(parent, child))
    return dict(n=n, dur=duration, hipY=heights, bones=tracks)


for number, (a, b, offset, yaw) in enumerate(poses, 1):
    for stage, duration in (("enter", .72), ("loop", 1.65), ("exit", .62)):
        pairs[f"pair_fisting_{number}_{stage}"] = dict(
            # Roll the pelvis under the lumbar curve and lift the partner's gaze.
            A=supported(a, stage, duration, lumbar=(-1.99, -1.18) if number == 2 else None),
            B=supported(b, stage, duration, neck_pitch=.22 if number == 2 else None),
            offset=offset, yaw=yaw, dur=duration)
for stage, duration in (("enter", .64), ("loop", 1.52), ("exit", .52)):
    pairs["dagger_belly_" + stage] = dict(
        A=bake(stage, 0, duration, True), B=bake(stage, 1, duration, True),
        offset=[0, 0, .494], yaw=math.pi, dur=duration)


def stomp(stage, duration, supine):
    # Spread in the body's coronal plane before reclining onto the floor.
    def spread(pitch, roll):
        x, y, z, w = rotation(pitch, roll)
        return x, -y, z, w

    clip = supported([.935, 0, .12, 0, 0, 0, 0, -.25, -.38], stage, duration)
    tracks = clip["bones"]
    for i in range(clip["n"]):
        t = i / clip["n"] if stage == "loop" else 0
        impact = math.exp(-((t-.54)/.049)**2)
        load = math.exp(-((t-.63)/.16)**2)
        # The player already blends the overlay on entry and release.
        if not supine:
            clip["hipY"][i] = -.018 - .055*load
            tracks["C_Spine_a"][i] = rotation(.078 + .095*load)
            tracks["C_Neck_a"][i] = rotation(.49)
            continue
        down = -math.pi/2
        bounce = .001*math.sin(math.tau*t) - .002*impact
        clip["hipY"][i] = -.829 + bounce
        # Counter hip motion using the vertical travel per radian at 56 degrees.
        settle = bounce / .45
        hip = rotation(down)
        tracks["C_Hip_a"][i] = hip
        parent = hip
        for link, angle in zip("abc", [-.12, -.15, -.08]):
            child = rotation(down + angle + .044*impact)
            tracks["C_Spine_"+link][i] = relative(parent, child)
            parent = child
        tracks["C_Neck_a"][i] = relative(parent, rotation(down+.34))
        for side, sign in (("L_", 1), ("R_", -1)):
            roll = sign * math.radians(56)
            upper = spread(down+.102+settle, roll)
            lower = spread(down+.059+settle, roll)
            # Drop the outstretched wrists to the floor around the shoulder.
            x, y, z, w = spread(down, sign*1.06)
            c, s = math.cos(.018), -sign*math.sin(.018)
            arm = (c*x-s*y, c*y+s*x, c*z+s*w, c*w-s*z)
            for bone, base, goal in (
                    ("UpperLeg", hip, upper), ("Foreleg", upper, lower),
                    ("Foot", lower, spread(down+.24, roll)),
                    ("Shoulder", parent, parent), ("UpperArm", parent, arm),
                    ("Forearm", arm, arm), ("Hand", arm, arm)):
                tracks[side+bone+"_a"][i] = relative(base, goal)
    return clip


for stage, duration in (("enter", .79), ("loop", 1.58), ("exit", .72)):
    pairs["stomp_belly_"+stage] = dict(
        A=stomp(stage, duration, False), B=stomp(stage, duration, True),
        # Place the standing leg between the outstretched thigh and arm.
        offset=[.205, 0, .405], yaw=math.pi/2, dur=duration)

(folder / "pair-clips.json").write_text(json.dumps(pairs, separators=(",", ":")) + "\n")
