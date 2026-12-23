"""Blender 4.5.18 -b --factory-startup -P tools/build_swim_clips.py -- FBX_DIR
Append --arms-only to preserve all clips except standIdle and swimBreast.
SoftLoco rest frame and retarget math follow build_melee_clips (+Y up, +Z forward).
"""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Quaternion as Q, Vector as V

folder = Path('assets/characters/tifa')
inputs = Path(sys.argv[sys.argv.index('--')+1])
path = folder/'loco-clips.json'
original = path.read_text()
loco = json.loads(original)
# Refuse to reformat any existing data if the library format changes.
assert original == json.dumps(loco, separators=(',', ':'))+'\n'
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=str((folder/'Tifa_Web_Skinned.glb').resolve()))
rig = next(o for o in scene.objects if o.type == 'ARMATURE')
scene.render.fps = 60
basis = Matrix.Rotation(-math.pi/2, 3, 'X')
bones = rig.data.bones
rest = {b.name: basis @ (rig.matrix_world @ b.head_local) for b in bones}
mapping = dict(C_Hip_a='Hips', C_Spine_a='Spine', C_Spine_b='Spine1',
               C_Spine_c='Spine2', C_Neck_a='Neck')
for side in ('Left','Right'):
    for dst,src in zip('Shoulder UpperArm Forearm Hand UpperLeg Foreleg Foot'.split(),
                       'Shoulder Arm ForeArm Hand UpLeg Leg Foot'.split()):
        mapping[side[0]+'_'+dst+'_a'] = side+src
chain = [b for b in bones if b.name in mapping or b.name=='C_Spine_d']


def fk(p):
    pos, rot = {}, {}
    for b in chain:
        k = b.name
        parent = b.parent.name if b.parent else None
        r = rot.get(parent,Q())
        pos[k] = pos[parent]+r@(rest[k]-rest[parent]) if parent else rest[k]
        rot[k] = r@p.get(k,Q())
    return pos,rot


def retarget(obj, mirror):
    transform = Matrix.Diagonal((-1,1,1)) @ basis if mirror else basis
    world = transform @ obj.matrix_world.to_3x3()
    global_q = {}
    pose = {}
    for bone in chain:
        k = bone.name
        parent = global_q.get(bone.parent.name if bone.parent else '',Q())
        if k not in mapping:
            global_q[k] = parent
            continue
        name = mapping[k]
        if mirror:
            name = name.replace('Left','Temp').replace('Right','Left').replace('Temp','Right')
        b = obj.pose.bones['mixamorig:'+name]
        # Cancel the FBX rest basis before converting absolute rotations
        # into parent-local SoftLoco deltas. Reflections cancel in the product.
        bind = world @ b.bone.matrix_local.to_3x3()
        q = (world @ b.matrix.to_3x3() @ bind.inverted()).to_quaternion()
        # Transfer swing onto the target link while preserving axial roll.
        if any(s in k for s in ('UpperArm','Forearm','UpperLeg','Foreleg')):
            child = next(c for c in bone.children if c.name in mapping)
            direction = world @ (b.tail-b.head)
            q = (q @ (rest[child.name]-rest[k])).rotation_difference(direction) @ q
        if 'Foot' in k:
            toe = obj.pose.bones["mixamorig:"+name.replace("Foot","ToeBase")]
            link = world @ (toe.head-b.head)
            q = (q @ V((0,-.13,.12))).rotation_difference(link) @ q
        global_q[k] = q
        pose[k] = parent.inverted() @ q
    return pose


X, Y, Z = V((1,0,0)), V((0,1,0)), V((0,0,1))
N = 40


def crawl(p, side, h, t):
    # In chest coordinates Y points ahead, Z points down. Keep elbow
    # outside the wrist, leading it during recovery above the water.
    upper = side+'UpperArm_a'
    fore = side+'Forearm_a'
    hand = side+'Hand_a'
    shoulder = side+'Shoulder_a'
    p[shoulder] = Q(Z,.62*h*max(0,math.cos(t)) + .12*h*min(0,math.cos(t)))
    t -= .43*math.sin(2*t)
    reach = max(0, math.cos(t))**2
    elbow = V((h*(.29-.23*math.sin(t)-.025*reach), math.cos(t), .86*math.sin(t)+.30*reach))
    wrist = V((-.09*h-.43*h*reach, math.cos(t-.32), .83*math.sin(t)+.39-.15*reach))
    a = (rest[fore]-rest[upper]).rotation_difference(elbow)
    b = (rest[hand]-rest[fore]).rotation_difference(wrist)
    p[upper] = p[shoulder].inverted() @ a
    p[fore] = a.inverted() @ b
    p[hand] = Q(Y,h*(.12+.19*math.sin(t-.4)))


def frame(axis, normal):
    x = axis.normalized()
    z = x.cross(normal).normalized()
    return Matrix((x,z.cross(x),z)).transposed().to_quaternion()


def arms(p, side, h, t, idle=False):
    u,f,w = [side+k+'_a' for k in ('UpperArm','Forearm','Hand')]
    parent = fk(p)[1][side+'Shoulder_a']
    if idle:
        upper = V((h*.28,-1,-.05))
        lower = V((h*.17,-1,.31+.035*math.sin(t)))
        palm = V((-h,0,.12))
    else:
        # Upper and lower link directions, then palm normal in world axes.
        keys = [
            (.02,-.04,1, -.10,-.09,1, .18,-1,0),
            (.05,-.04,1, -.10,-.09,1, .23,-1,0),
            (.55,-.02,.9, .49,-.24,.9, .85,-1,-.6),
            (1,.02,.32, .31,-.78,.51, .55,-.5,-1),
            (.91,-.22,-.26, -.53,-.72,.19, .12,-.32,-1),
            (.54,-.64,-.25, -.59,-.24,.7, -.35,-1,-.7),
            (.32,-.66,.48, -.37,.13,1, -.44,-1,0),
            (.09,-.24,1, -.15,.03,1, -.18,-1,0)]
        i = (t-.35*math.sin(t))*len(keys)/math.tau
        a,b = int(i), (int(i)+1)%len(keys)
        data = np.array(keys[a])*(1-i%1)+np.array(keys[b])*(i%1)
        data[::3] *= h
        upper,lower,palm = map(V,np.split(data,3))
    fingers = rest[side+'Middle_a']-rest[w]
    inward = h*fingers.cross(rest[side+'Index_a']-rest[side+'Pinky_a'])
    target = frame(lower,palm)
    fore = target @ frame(rest[w]-rest[f],inward).inverted()
    arm = (rest[f]-rest[u]).rotation_difference(upper)
    p[u] = parent.inverted() @ arm
    p[f] = arm.inverted() @ fore
    flex = .024*math.sin(t-.3) if idle else .075*math.sin(t-.6)
    p[w] = fore.inverted() @ Q(target @ Z, flex) @ target @ frame(fingers,inward).inverted()


def idle_arms():
    clip = loco['clips']['standIdle']
    for i in range(clip['n']):
        tracks = clip['bones']
        p = {k:Q((w,x,y,z)) for k,v in tracks.items() for x,y,z,w in [v[i]]}
        for side,h in [('L_',1),('R_',-1)]:
            arms(p,side,h,math.tau*i/clip['n'],True)
            for link in ('UpperArm','Forearm','Hand'):
                k = side+link+'_a'
                q = p[k].normalized()
                tracks[k][i] = [round(x,7) for x in (q.x,q.y,q.z,q.w)]


def sculpt(obj, name, t):
    p = retarget(obj,False)
    tread = name == 'swimTread'
    free = name == 'swimFreestyle'
    if not tread:
        mirrored = retarget(obj,True)
        p = {k:q.slerp(mirrored[k],.5) for k,q in p.items()}
        p['C_Spine_a'] = Q(X,-.09) @ p['C_Spine_a']
    roll = (.19 if free else .045 if tread else .012)*math.sin(t)
    p['C_Hip_a'] = Q(Z,roll) @ p['C_Hip_a']
    p['C_Spine_c'] = Q(Y,roll if free else -roll*.6) @ p['C_Spine_c']
    for side,h in [('L_',1),('R_',-1)]:
        phase = t if h > 0 else t+math.pi
        if free:
            crawl(p,side,h,phase)
            # The underwater capture actually has a bilateral kick. Narrow
            # its spread and layer three flutter beats per arm revolution.
            for link,amp,lag in [('UpperLeg',.21,0),('Foreleg',.24,-1),('Foot',.12,-1.5)]:
                k = side+link+'_a'
                p[k] = Q(X,amp*math.sin(3*phase+lag)) @ Q().slerp(p[k],.28)
        else:
            k = side+'Shoulder_a'
            p[k] = Q(Z,h*.033*math.sin(t)) @ p[k]
            # Scull near the surface, opening the elbows before the catch.
            # Solve in world space so chest pitch doesn't bury the wrists.
            u, f, w = [side+link+'_a' for link in ('UpperArm','Forearm','Hand')]
            angle = t + (.23*h if tread else 0)
            spread = (.5-.5*math.cos(angle))**(1.2 if tread else 2.6)
            if not tread:
                p[k] = Q(Z,h*.50*(1-spread)) @ p[k]
                arms(p,side,h,t)
                continue
            p[w] = Q(Y,h*.13*math.sin(t-.5)) @ Q(X,.09)
            elbow = V((h*(.125+.65*spread), .11-.45*spread, 1-.93*spread))
            wrist = V((h*(-.10+.53*spread+.09*math.sin(angle)), .085*math.sin(angle)+.04, 1-.50*spread))
            parent = fk(p)[1][k]
            a = (rest[f]-rest[u]).rotation_difference(elbow)
            b = (rest[w]-rest[f]).rotation_difference(wrist)
            p[u] = parent.inverted() @ a
            p[f] = a.inverted() @ b
    return p


def encode_loop(seq):
    """Rotate to a quiet seam, normalize, and encode SoftLoco XYZW keys."""
    def step(i):
        return max(2*math.acos(min(1,abs(q.normalized().dot(seq[i-1][k].normalized()))))
                   for k,q in seq[i].items())
    cut = min(range(N),key=step)
    seq[:] = seq[cut:]+seq[:cut]
    positions = [fk(p)[0] for p in seq]
    tracks = {k:[] for k in mapping}
    for i,p in enumerate(seq):
        for k,q in p.items():
            q.normalize()
            if i and q.dot(seq[i-1][k]) < 0:
                q.negate()
            tracks[k].append([round(x,7) for x in (q.x,q.y,q.z,q.w)])
    err = max(abs(math.hypot(*q)-1) for track in tracks.values() for q in track)
    assert len(tracks)==19 and 'C_Head_a' not in tracks and err<1e-5
    assert all(len(track)==N for track in tracks.values()) and step(0)<.24
    return tracks, err, step(0), max(map(step,range(N))), positions


def build(name,file,start,end,duration):
    bpy.ops.import_scene.fbx(filepath=str(inputs/(file+'.fbx')))
    obj = next(o for o in bpy.context.selected_objects if o.type=='ARMATURE')
    first,last = obj.animation_data.action.frame_range
    assert first <= start < end <= last and scene.render.fps == 60
    seq = []
    for i in range(N):
        frame = start+(end-start)*i/N
        scene.frame_set(int(frame),subframe=frame%1)
        seq.append(sculpt(obj,name,math.tau*i/N))
    # Circular filter and phase rotation put the wrap in a low-speed glide.
    for iteration in range(11 if name == "swimFreestyle" else 5):
        seq = [{k:q.slerp(seq[i-1][k].slerp(seq[(i+1)%N][k],.5),.5)
                if iteration < 5 or "Arm" in k or "Forearm" in k else q
                for k,q in p.items()} for i,p in enumerate(seq)]
    tracks, err, _, max_step, pos = encode_loop(seq)
    if name != 'swimFreestyle':
        gaps = []
        for i in range(2*N):
            sample = {}
            for k,track in tracks.items():
                def decode(j):
                    x,y,z,w = track[j%N]
                    return Q((w,x,y,z)).normalized()
                sample[k] = decode(i//2).slerp(decode(i//2+1), .5*(i%2))
            joints = fk(sample)[0]
            l,r = joints['L_Hand_a'], joints['R_Hand_a']
            gaps.append(((l-r).length, l.x-r.x, min(h*joints[s+'_'+b+'_a'].x
                         for s,h in [('L',1),('R',-1)] for b in ('UpperArm','Forearm','Hand'))))
        distance, width, side_margin = np.min(gaps, axis=0)
        print(name, distance, width, side_margin)
        assert distance >= (.26 if name == 'swimTread' else .18) and width > .12 and side_margin > .06
    def signal(side,link,axis):
        return np.array([(p[side+'_'+link+'_a']-p['C_Hip_a'])[axis] for p in pos])
    def corr(link,axis):
        return np.corrcoef(*(signal(s,link,axis) for s in 'LR'))[0,1]
    hand_corr, foot_corr = corr('Hand',2), corr('Foot',1)
    rise = np.mean([p['C_Neck_a'].y-p['C_Hip_a'].y for p in pos])
    if name == 'swimTread':
        assert rise > .33 and abs(foot_corr) < .6
    elif name == 'swimBreast':
        assert rise < .2 and hand_corr > .98 and foot_corr > .98
    else:
        assert rise < .2 and hand_corr < -.95 and foot_corr < -.7
    # Measure the actual serialized orientations, independent of sign.
    def wrap(track):
        a,b = track[0],track[-1]
        dot = abs(sum(x*y for x,y in zip(a,b))) / (math.hypot(*a)*math.hypot(*b))
        return 2*math.acos(min(1,dot))
    seam = max(map(wrap,tracks.values()))
    assert seam < .24 and max_step < .45
    print(f'{name} {first:g}..{last:g} trim={start}:{end} {len(tracks)}x{N} '
          f'err={err:.9g} wrap={seam:.9f} maxStep={max_step:.5f} '
          f'handZcorr={hand_corr:.4f} footYcorr={foot_corr:.4f} '
          f'footYrange={np.ptp(signal("L","Foot",1)):.4f} '
          f'neckRise={rise:.4f}')
    # Waterline is 1.18 m above capsule base. Keep the neck near it.
    hip = [round(1.22-p['C_Neck_a'].y,6) for p in pos]
    loco['clips'][name] = dict(n=N,dur=duration,source='Mixamo '+file,fmt='quat',bones=tracks,hipY=hip)


if __name__ == '__main__':
    idle_arms()
    if '--arms-only' not in sys.argv:
        build('swimTread','Treading_Water',1,181,3.)
    # Both hands recover at 76. The subsequent left reach is the pool grab.
    build('swimBreast','Swimming_To_Edge',1,76,1.65)
    if '--arms-only' not in sys.argv:
        build('swimFreestyle','Swimming',1,272,1.32)
    path.write_text(json.dumps(loco,allow_nan=False,separators=(',',':'))+'\n')
