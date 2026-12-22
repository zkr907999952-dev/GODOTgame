"""Blender 4.5 -b --factory-startup --python-exit-code 1 -P tools/build_melee_clips.py
Task-space retarget. Preserve source stroke curves while replacing root travel,
contact direction and bend planes for the short arms and fixed first-person eye.
"""
import json
import os
import subprocess
from pathlib import Path
import bpy
from mathutils.geometry import intersect_point_line
import numpy as np
from mathutils import Quaternion as Q, Vector as V

# From the repository root, prefix the command above with
# MELEE_WORK=/path/to/audit MELEE_SRC=/path/to/sources to override either path.
wip = Path('/workspace/notes/wip')
work = Path(os.getenv('MELEE_WORK', wip/'melee_audit'))
work.mkdir(parents=True, exist_ok=True)
src = Path(os.getenv('MELEE_SRC', wip/'gb118/sources'))
folder = Path('assets/characters/tifa')
scene = bpy.context.scene
bpy.ops.import_scene.gltf(filepath=str((folder/'Tifa_Web_Skinned.glb').resolve()))
rig = next(o for o in scene.objects if o.type == 'ARMATURE')
names = list(json.loads((folder/'loco-clips.json').read_text())['clips']['dance1']['bones'])
chain = [b for b in rig.data.bones if b.name in names + ['C_Spine_d','C_Head_a']]
rest = {}
for b in chain:
    x,y,z = rig.matrix_world @ b.head_local
    rest[b.name] = V((x,z,-y))


def sample(obj, frames, joints):
    data = []
    for i in frames:
        scene.frame_set(i)
        data.append([tuple(obj.matrix_world @ obj.pose.bones[j].head) for j in joints])
    return np.array(data)


def punches(lib, actions, side):
    path = src/f'humanoid/com.humanoid.clips/Models/UAL{lib}_Standard.fbx'
    bpy.ops.import_scene.fbx(filepath=str(path))
    obj = next(o for o in bpy.context.selected_objects if o.type == 'ARMATURE')
    parts = []
    for name in actions:
        a = next(a for a in bpy.data.actions if a.name.endswith('|'+name))
        obj.animation_data.action = a
        obj.animation_data.action_slot = a.slots[0]
        parts.append(sample(obj, range(1,int(a.frame_range.y)+1), ['pelvis','hand_'+side]))
    p = np.concatenate(parts)
    # FBX faces +Y, left is -X. Mirror the right hook into the left guard.
    return (p[:,1]-p[:,0])*[-1 if side=='l' or lib==1 else 1,1,1]


def kick(name, seconds, sign):
    path = src/f'cmu/bvh/{name}.bvh'
    bpy.ops.import_anim.bvh(filepath=str(path), axis_forward='-Z', axis_up='Y')
    obj = bpy.context.object
    center = round(seconds*120)+2
    p = sample(obj, range(max(2,center-57),center+58),
               ['LeftUpLeg','LeftFoot','RightUpLeg','RightFoot'])
    i = 0 if p[:,1,2].max()>p[:,3,2].max() else 2
    leg = p[:,i+1]-p[:,i]
    # Align peak horizontal reach with +Z. Reflect lateral sweep if needed.
    forward = leg[leg[:,2].argmax(),:2].copy()
    forward /= np.linalg.norm(forward)
    lateral = np.array([-forward[1],forward[0]]) * (sign if i==0 else -sign)
    print(name, 'source leg', i, 'height range', np.ptp(leg[:,2]))
    return np.column_stack((leg[:,:2]@lateral,leg[:,:2]@forward,leg[:,2]))


jab = punches(1,['Punch_Jab'],'l')
cross = punches(1,['Punch_Cross'],'r')
hook = punches(2,['Melee_Hook','Melee_Hook_Rec'],'r')
roundhouse = kick('135_07',1,-1)
front = kick('144_05',4.8,1)
# name, source, duration, contact center, side, trajectory
specs = [
 ('punch_jab_l','UAL1 Punch_Jab',.46,.18,1,jab),
 ('punch_cross_r','UAL1 Punch_Cross',.54,.22,-1,cross),
 ('punch_hook_l','UAL2 Melee_Hook + Melee_Hook_Rec mirrored',.62,.26,1,hook),
 ('punch_uppercut_r','UAL1 Punch_Cross rising adaptation',.58,.25,-1,cross),
 ('kick_roundhouse_r','CMU 135_07',.82,.38,-1,roundhouse),
 ('kick_front_l','CMU 144_05',.78,.36,1,front),
 ('kick_spin_axe','CMU 135_07 axe adaptation',.98,.50,-1,roundhouse)]


def fk(p):
    pos, rot = {}, {}
    for b in chain:
        k = b.name
        parent = b.parent.name if b.parent else None
        r = rot.get(parent,Q())
        pos[k] = pos[parent]+r@(rest[k]-rest[parent]) if parent else rest[k]
        rot[k] = r@p.get(k,Q())
    return pos,rot


def solve(p, keys, target, pole, end):
    a,b,c = keys
    pos,rot = fk(p)
    v = target-pos[a]
    u = v.normalized()
    l,m = (rest[b]-rest[a]).length,(rest[c]-rest[b]).length
    d = min(v.length,l+m-.0006)
    t = (d*d+l*l-m*m)/(2*d)
    elbow = u*t+(pole-u*pole.dot(u)).normalized()*(max(0,l*l-t*t)**.5)
    upper = (rest[b]-rest[a]).rotation_difference(elbow)
    lower = (rest[c]-rest[b]).rotation_difference(u*d-elbow)
    p[a] = rot[a].inverted()@upper
    p[b] = upper.inverted()@lower
    p[c] = lower.inverted()@end


def smooth(x):
    x = min(1,max(0,x))
    return x*x*(3-2*x)


def pose(spec,t):
    name,_,dur,hit,s,data = spec
    foot = name.startswith('kick')
    phase = (t-hit)/(hit if t<hit else dur-hit)
    # Warp around actual maximum reach, preserving lateral drift and elevation.
    curve = data[:,2 if foot else 1]
    peak = curve.argmax()
    i = np.interp(phase,[-1,0,1],[0,peak,len(data)-1])
    x,z,y = [np.interp(i,range(len(data)),col) for col in data.T]
    amp = np.ptp(curve)
    stroke = ((y if foot else z)-curve.min())/amp
    arc = smooth(1-abs(phase))
    w = arc*(.55+.45*stroke)
    drift = (x-data[peak,0])/amp*w
    hook_l = 'hook' in name
    rising = 'uppercut' in name
    axe = 'axe' in name
    yaw = -s*w*(.95 if axe else .42 if foot else .68)
    hip = yaw*(.84 if axe else 1) if foot else 0
    p = {}
    X,Y = (1,0,0),(0,1,0)
    p['C_Hip_a'] = Q(Y,hip)
    for k in 'abc':
        p['C_Spine_'+k] = Q(Y,(yaw-hip)/3)@Q(X,(.23+(.12 if not foot else -.16)*w)/3)
    p['C_Neck_a'] = Q(Y,-yaw*.65)@Q(X,-.16)
    for prefix,h in [('L_',1),('R_',-1)]:
        active = s==h
        a = w if active and not foot else 0
        p[prefix+'Shoulder_a'] = Q(Y,-h*(.44+.37*a))
        target = V((h*.154,1.397,.475))
        target.x += -.118*h*a + .10*drift*active*(not foot)
        target.y += (.07+.10*(y-data[peak,2])/amp)*a
        target.z += .23*a
        if foot:
            # Follow the ribcage through the turn. Open the kicking-side
            # shoulder before sweeping back, keeping the elbow outside the ribs.
            swing = active and 'front' not in name
            p[prefix+'Shoulder_a'] = Q(Y,-h*(.44-(.82 if swing else .13)*arc))
            pos,rot = fk(p)
            offset = V((h*.15,.095,.295))
            if swing:
                offset = V((h*.31,-.205,-.175))
            elif active:
                offset += V((h*.04,-.075,-.035))
            target.z += .012
            target = target.lerp(pos['C_Spine_d']+rot['C_Spine_d']@offset,arc)
            if swing:
                target.x += h*.15*arc*(1-arc)
            pole = rot['C_Spine_d']@V((h*.65,-1,-.42))
            if swing:
                pole = rot["C_Spine_d"]@V((h*1.25,-.65,-1.6))
        elif not active:
            target.z -= .095*arc
            target.x += h*.045*arc
        if active and hook_l:
            target.x += -.36*phase*arc-.08*a
            target.z -= .15*a
        if active and rising:
            target.y += .085*a-.27*smooth(1-abs(phase+.4)*2.55)
            target.z -= .14*a
        hand = (rest[prefix+'Hand_a']-rest[prefix+'Forearm_a']).rotation_difference(
            V((-.12*h,.32+(.6 if rising else -.3)*a,1)))
        solve(p,[prefix+k+'_a' for k in ('UpperArm','Forearm','Hand')],target,
              pole if foot else V((h*(.5+1.7*a*hook_l),-1,-.25)),hand)
        if foot:
            p[prefix+'Hand_a'] = Q()
            ankle = rest[prefix+'Foot_a'].copy()
            lift = 0
            if active:
                sweep = 'roundhouse' in name
                lift = w*(2.20 if axe else 2.06 if not sweep else 1.94)
                if axe:
                    lift += .36*smooth(1-abs(phase+.21)*4)-.37*smooth(1-abs(phase-.14)*5)
                side = h*(.12*arc+(1.0 if axe else 1.35 if sweep else .19)*arc*(-phase))+.16*drift
                reach = .805-.019*w-.19*arc*abs(phase)*2
                ankle = fk(p)[0][prefix+'UpperLeg_a'] + Q(Y,side)@Q(X,-lift)@V((0,-reach,0))
                ankle = rest[prefix+'Foot_a'].lerp(ankle,smooth(arc*4))
            solve(p,[prefix+k+'_a' for k in ('UpperLeg','Foreleg','Foot')],ankle,
                  Q(X,-lift)@V((h*.25,0,1)),Q(X,-lift*.58))
    return p


clips = {}
frames = work/'audit_frames'
frames.mkdir(exist_ok=True)
report = []
for spec in specs:
    name,source,dur,hit,s,_ = spec
    foot = name.startswith('kick')
    side = 'L_' if s==1 else 'R_'
    width = .05 if foot else .04
    n = round(dur*60)+1
    tracks = {k:[] for k in names}
    clips[name] = dict(source=source,dur=dur,n=n,stride=0,fmt='quat',hipY=[0]*n,
        bones=tracks,loop=False,events=dict(limb=side+('Foot' if foot else 'Hand'),
        hit=[round(hit-width,2),round(hit+width,2)],cancel=[round(dur*.72,3),dur]))
    if not foot:
        # Keep full source sampling density. Runtime warps the stroke around apex.
        length,frame = [(.30,7),(.36,8),(.38,9),(.37,8)][len(clips)-1]
        apex = frame/60
        clips[name].update(dur=length)
        clips[name]['events'].update(apex=apex, contact=hit/dur,
            hit=[apex-.030,apex+.055],cancel=[round(length*.64,3),length])
    prev = {}
    metrics = []
    poses = [pose(spec,t) for t in np.linspace(0,dur,n)]
    for i,raw in enumerate(poses):
        p = raw.copy()
        # Symmetric smoothing around fast elbow extension, pin guard endpoints.
        if 0 < i < n-1:
            for k,q in raw.items():
                if 'Leg' in k or 'Foreleg' in k or 'Foot' in k or 'Hip' in k:
                    continue
                neighbors = [poses[min(n-1,max(0,i+j))][k] for j in range(-3,4)]
                aligned = [list(v if q.dot(v)>0 else -v) for v in neighbors]
                p[k] = Q(np.average(aligned,axis=0,weights=[1,3,6,8,6,3,1])).normalized()
        pos,r = fk(p)
        steps = {}
        for k in names:
            q = p.get(k,Q()).normalized()
            if k in prev and q.dot(prev[k]) < 0:
                q.negate()
            steps[k] = np.degrees(prev.get(k,q).rotation_difference(q).angle)
            prev[k] = q
            tracks[k].append([round(v,7) for v in (q.x,q.y,q.z,q.w)])
        # Include FP_PUSH_IDLE + FP_BACK_IDLE in the eye relative to the rig.
        eye = V((0,1.54,.2+.028+.02))
        support = ('R_' if s==1 else 'L_')+'Foot_a'
        ankle = pos[side+'Foot_a']
        knee = pos[support[0]+'_Foreleg_a']
        _,u = intersect_point_line(ankle,pos[support],knee)
        shin_gap = (ankle-pos[support].lerp(knee,min(1,max(0,u)))).length
        for h in ['L_','R_']:
            hand = pos[h+'Hand_a']
            fist = hand+r[h+'Hand_a']@(rest[h+'Hand_a']-rest[h+'Forearm_a']).normalized()*.078
            metrics.append([(hand-eye).length,(hand-pos['C_Head_a']).length,
                (hand-pos['C_Spine_d']).length,(pos['L_Foot_a']-pos['R_Foot_a']).length,
                (pos[support]-rest[support]).length,max(steps.values()),steps['C_Neck_a'],fist.z-eye.z,
                min((hand-pos[k+"_Foot_a"]).length for k in "LR"),shin_gap,(fist-eye).length])
        if i in [0,round(hit*40),round(hit*60),round((hit+dur)*30)]:
            lines = [(list(pos[b.parent.name]),list(pos[b.name]),b.name[0]) for b in chain if b.parent]
            (frames/f'{name}_{i:02}.json').write_text(json.dumps(lines))
    a = np.array(metrics)
    err = max(abs(np.linalg.norm(q)-1) for track in tracks.values() for q in track)
    assert err < 1e-5 and a[:,5].max() < 25 and a[:,6].max() < 5
    assert a[:,4].max() < .002 and a[:,9].min() > .10
    assert a[:,[0,1,2,8,10]].min() > .12 and .30 <= a[0,7] <= .6
    report.append(f'{name} min wrist-eye/head/chest, ankle gap (m) {a.min(0)[:4]} '
                  f'max support drift, step/neck deg {a.max(0)[4:7]} guard depth {a[0,7]:.3f} min wrist-ankle {a[:,8].min():.3f} '
                  f'min ankle-shin {a[:,9].min():.3f} min fist-eye {a[:,10].min():.3f} norm error {err:.2g}')
(work/'melee_audit.txt').write_text('\n'.join(report)+'\n')
subprocess.run(['python3','-c','''
import json,glob
from PIL import Image,ImageDraw
for path in glob.glob("*.json"):
    im=Image.new("RGB",(400,300),"#182032")
    draw=ImageDraw.Draw(im)
    for a,b,h in json.load(open(path)):
        for j in [0,2]:
            draw.line([(100+j*90+130*v[j],270-140*v[1]) for v in (a,b)],
                      {"L":"cyan","R":"orange","C":"white"}[h],5)
    im.save(path.replace(".json",".png"))
'''],cwd=frames,check=True)
(folder/'melee-clips.json').write_text(json.dumps(dict(
    source='Quaternius UAL1/2 Standard CC0; Carnegie Mellon University Motion Capture Database. Event times in seconds.',
    clips=clips),separators=(',',':'))+'\n')
