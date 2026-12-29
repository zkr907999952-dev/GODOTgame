"""Bake paired SoftLoco tracks with Python 3 or Blender --background --python."""
import json
import math
from pathlib import Path

folder = Path(__file__).resolve().parents[1] / "assets/characters/tifa"
idle = json.loads((folder / "loco-clips.json").read_text())["clips"]["standIdle"]["bones"]
assert len(idle) == 19 and "C_Head_a" not in idle


def rotation(x, z=0):
    c, s = math.cos(x/2), math.sin(x/2)
    a, b = math.cos(z/2), math.sin(z/2)
    return s*a, s*b, c*b, c*a


def relative(parent, child):
    x, y, z, w = parent
    a, b, c, d = child
    return [round(v, 8) for v in (w*a-x*d-y*c+z*b, w*b-y*d-z*a+x*c,
                                   w*c-z*d-x*b+y*a, w*d+x*a+y*b+z*c)]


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
        # Absolute leg rotations keep both soles in the bind ground plane.
        spread = .105 if not navel else .045
        heights.append(round(-.82856*(1-math.cos(k*spread)), 7))
        press = .5 - .5*math.cos(math.tau*t) if loop else 0
        tilt = .015 + (.145 if role else .052)*press if navel else .035
        hip = rotation(k*tilt)
        for name, frames in idle.items():
            pitch = roll = 0
            if name == "C_Hip_a":
                tracks[name].append(relative(rotation(0), hip))
                continue
            if "Leg" in name or "Foreleg" in name or "Foot" in name:
                leg = rotation(0, k*spread*(1 if name.startswith("L_") else -1))
                parent = hip if "UpperLeg" in name else leg
                tracks[name].append(relative(parent, rotation(0) if "Foot" in name else leg))
                continue
            if "Spine" in name:
                pitch = ((-.012-.031*press+.006*sway) if role else .013) if navel else .029+.004*breath
                frames = [(0,0,0,1)]
            elif "Neck" in name:
                pitch = -.055 if navel else -.10
            elif "Shoulder" in name:
                pitch = -.08 + .02 * breath
                if not navel and name.startswith("R_"):
                    roll = .33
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
        offset=[.03276, 0, .39132], yaw=math.pi, dur=duration)

# Absolute sagittal angles in the bind frame. Positive X tips the torso
# forward and carries the shin backward. Convert to parent-local deltas.
# hip height, pelvis, torso, thigh, shin, spread, foot, arm pitch, arm roll
poses = [
    ([.681, .43, 1.53, -.99, .65, .22, 0, -.24, -.55],
     [.568, .68, 1.13, -1.02, .94, .20, 0, -.4, -.58], [.08, 0, -.566], 0),
    ([.165, -1.28, -.72, -2.45, -.99, -.87, 0, 1.09, -.61],
     [.37, 1.51, 2.05, -.75, 1.48, .18, 2.31, -.25, -.56], [-.035, 0, .67], math.pi),
    ([.444, 1.37, 1.73, -.12, 1.52, .48, 2.22, -.05, -.67],
     [.41, 1.03, 1.23, -.55, 1.49, .045, 2.34, -.38, -.5], [.12, 0, -.65], 0),
]


def supported(pose, stage, duration, *, neck_pitch=None):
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
            A=supported(a, stage, duration),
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
        # Sample the same stroke in both directions. Runtime owns the timing.
        depth = 1 - abs(2*t-1) if stage == "loop" else .36
        impact = max(0., (depth-.62)/.38)
        if not supine:
            roll = -.08*(1-depth)
            lean = -.128 + .303*depth + .253*impact
            clip["hipY"][i] = 0
            tracks["C_Hip_a"][i] = rotation(0, roll)
            parent = tracks["C_Hip_a"][i]
            for link, share in zip("abc", (.38, .74, 1)):
                child = rotation(lean*share, .045*(1-depth)*share)
                tracks["C_Spine_"+link][i] = relative(parent, child)
                parent = child
            tracks["C_Neck_a"][i] = rotation(.32-.09*depth)
            for side, sign in (("L_", 1), ("R_", -1)):
                tracks[side+"UpperArm_a"][i] = rotation(-.22 + .46*depth + sign*.23*(1-depth), sign*(.78-.41*depth))
                tracks[side+"Forearm_a"][i] = rotation(-.68-.29*depth+.09*sign)
            continue
        down = -math.pi/2
        bounce = -.002*impact
        clip["hipY"][i] = -.829 + bounce
        # Counter hip motion using the vertical travel per radian at 28 degrees.
        settle = bounce / .74
        hip = rotation(down)
        tracks["C_Hip_a"][i] = hip
        parent = hip
        for link, angle in zip("abc", [-.12, -.15, -.08]):
            child = rotation(down + angle + .044*impact)
            tracks["C_Spine_"+link][i] = relative(parent, child)
            parent = child
        tracks["C_Neck_a"][i] = rotation(.27)
        for side, sign in (("L_", 1), ("R_", -1)):
            roll = sign * math.radians(28)
            upper = spread(down+.076+settle, roll)
            lower = spread(down+.029+settle, roll)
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
        offset=[.148, 0, .435], yaw=math.pi/2, dur=duration)

def strike(stage, duration, mode, receiving):
    clip = supported([.94511, 0, 0, 0, 0, 0, 0, 0, 0], stage, duration)
    tracks = clip["bones"]
    for i in range(clip["n"]):
        d = 1-abs(2*i/clip["n"]-1) if stage == "loop" else .22
        hit = max(0., (d-.65)/.35)
        if receiving:
            lift = math.sin(math.pi*hit) if mode == 3 else 0
            clip["hipY"][i] = -.018-.055*hit+.065*lift
            lean = .04 + (.04*d + .34*hit if mode == 2 else .59*hit) - .09*lift
            turn = -.09*hit
        else:
            clip["hipY"][i] = (-.235+.125*d if mode == 3 else -.09-.065*d)
            lean = .15+.21*d if mode != 3 else .42-.26*d
            turn = (-.55+.99*d) * (1.28 if mode == 2 else 1)
        parent = rotation(0)
        for bone, share in zip(("Hip_a", "Spine_a", "Spine_b", "Spine_c"), (.28, .52, .8, 1)):
            # Yaw about vertical, then pitch about the rotated lateral axis.
            x, w = math.sin(lean*share/2), math.cos(lean*share/2)
            y, c = math.sin(turn*share/2), math.cos(turn*share/2)
            child = (x*c, w*y, -x*y, w*c)
            tracks["C_"+bone][i] = relative(parent, child)
            parent = child
        tracks["C_Neck_a"][i] = relative(parent, rotation(lean*.74+.12))
    return clip


for mode, period in enumerate((.91, 1.24, 1.12), 1):
    for stage, duration in (("enter", .53), ("loop", period), ("exit", .48)):
        pairs[f"pair_belly_strike_{mode}_{stage}"] = dict(
            A=strike(stage, duration, mode, False), B=strike(stage, duration, mode, True),
            offset=[0, 0, .54 if mode == 2 else .565], yaw=math.pi, dur=duration)

(folder / "pair-clips.json").write_text(json.dumps(pairs, separators=(",", ":")) + "\n")
