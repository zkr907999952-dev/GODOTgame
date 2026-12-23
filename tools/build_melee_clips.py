"""Rebake the two SoftLoco libraries in place from X Bot captures.

Run from project root with Blender 4.5.18:
blender -b --factory-startup --python-exit-code 1 -P tools/build_melee_clips.py -- FBX_DIR

Append --punches-only after FBX_DIR to leave locomotion and kicks untouched.
All transforms below use the character frame (+Y up, +Z forward).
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
paths = [folder / (s+'-clips.json') for s in ('loco','melee')]
loco, melee = [json.loads(p.read_text()) for p in paths]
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


# Precompute homogeneous coordinates weighted by each animated ancestor.
skin = next(o for o in scene.objects if '_Skin_' in o.name)
index = {b.name:i for i,b in enumerate(chain)}
drivers = []
for group in skin.vertex_groups:
    b = bones[group.name]
    while b.name not in index:
        b = b.parent
    drivers.append(index[b.name])
weights = np.zeros((len(skin.data.vertices),len(chain),4),dtype=np.float32)
for v in skin.data.vertices:
    point = basis @ (skin.matrix_world @ v.co)
    for g in v.groups:
        i = drivers[g.group]
        weights[v.index,i] += np.array((* (point-rest[chain[i].name]),1))*g.weight
weights = weights.reshape(len(weights),-1)


def height(p):
    pos,rot = fk(p)
    row = [(*rot[k].to_matrix()[1],pos[k].y) for k in index]
    return .005-float((weights @ np.array(row,dtype=np.float32).ravel()).min())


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


def polish(p, phase, name):
    # A 2:1 yaw/roll cycle gives the hips a figure eight.
    strength = {'walk':.045,'standIdle':.022,'crouchWalk':.025}.get(name,.012)
    roll = strength*math.sin(phase)
    twist = strength*math.sin(phase*2+.5)
    p['C_Hip_a'] = Q((0,0,1),roll) @ Q((0,1,0),twist) @ p['C_Hip_a']
    for letter in 'abc':
        k = 'C_Spine_'+letter
        p[k] = Q((0,0,1),-roll*.26) @ Q((0,1,0),-twist*.23) @ p[k]
    for side,h in [('L_',1),('R_',-1)]:
        p[side+'Shoulder_a'] = Q((0,0,1),.016*math.sin(phase-.3)) @ p[side+'Shoulder_a']
        k = side+'Hand_a'
        p[k] = Q((0,1,0),h*.065*math.sin(phase-.7)) @ Q().slerp(p[k],.45)


def combat(p, name, arc):
    kick = name.startswith('kick')
    p['C_Neck_a'] = Q().slerp(p['C_Neck_a'],.24)
    if kick:
        # Keep the guard upright enough for the first-person view.
        _,r = fk(p)
        up = r['C_Spine_d'] @ V((0,1,0))
        turn = up.rotation_difference(V((0,1,0)))
        hip = p['C_Hip_a']
        p['C_Spine_a'] = hip.inverted() @ Q().slerp(turn,.82) @ hip @ p['C_Spine_a']
    for side,h in [('L_',1),('R_',-1)]:
        key = side+'Hand_a'
        p[key] = Q().slerp(p[key],.03)
        if not kick:
            continue
        # Constrain the captured arm swing in chest space at kick contact.
        back = h<0 and name!='kick_front_l'
        a,b = side+'UpperArm_a',side+'Forearm_a'
        shoulder = side+'Shoulder_a'
        p[shoulder] = p[shoulder].slerp(Q((0,1,0),-h*(.38-(.76 if back else .1)*arc)),.95)
        pos,r = fk(p)
        chest = r['C_Spine_d']
        offset = V((h*.31,-.27,-.16)) if back else V((h*.16,.13,.27))
        v = pos['C_Spine_d']+chest@V((h*.19,.065,.34)).lerp(offset,arc)-pos[a]
        if name == 'kick_front_l':
            v.y -= .23*(1-arc)
        u = v.normalized()
        l,m = (rest[b]-rest[a]).length,(rest[key]-rest[b]).length
        d = min(v.length,l+m-.005)
        t = (d*d+l*l-m*m)/(2*d)
        pole = chest @ V((h,-.85,-1))
        elbow = u*t+(pole-u*pole.dot(u)).normalized()*math.sqrt(max(0,l*l-t*t))
        for joint,child,vec in [(a,b,elbow),(b,key,u*d-elbow)]:
            pos,r = fk(p)
            turn = (pos[child]-pos[joint]).rotation_difference(vec)
            p[joint] = p[joint] @ r[joint].inverted() @ Q().slerp(turn,.9+.09*arc) @ r[joint]


# Duration and apex frame at 60 Hz. Contact is the normalized source peak.
PUNCH_TIMING = {
    'punch_jab_l': (.48, 13), 'punch_cross_r': (.56, 16),
    'punch_hook_l': (.60, 17), 'punch_uppercut_r': (.58, 16),
}
punches_only = '--punches-only' in sys.argv


def build(name, file, start, end, peak=None, mirror=False):
    if punches_only and name not in PUNCH_TIMING:
        return
    bpy.ops.import_scene.fbx(filepath=str(inputs/(file+'.fbx')))
    obj = next(o for o in bpy.context.selected_objects if o.type=='ARMATURE')
    first, last = obj.animation_data.action.frame_range
    fps = scene.render.fps / scene.render.fps_base
    if first > start+.01 or last < end-.01:
        raise ValueError(f'{file}: expected frames {start}..{end} at {fps} Hz')
    loop = peak is None
    c = (loco if loop else melee)['clips'][name]
    if loop:
        c.update(n=40,dur=(end-start)/fps)
    else:
        e = c['events']
        if name in PUNCH_TIMING:
            dur, frame = PUNCH_TIMING[name]
            apex = frame / 60
            c['dur'] = dur
            e.update(apex=apex, contact=apex/dur, hit=[dur*.35, apex+dur*.09],
                     cancel=[dur*.59, dur])
        contact = e.get('contact',sum(e['hit'])/2/c['dur'])
    n = c['n']
    seq = []
    bob = []
    for i in range(n):
        u = i/(n if loop else n-1)
        frame = start+(end-start)*u if loop else np.interp(u,[0,contact,1],[start,peak,end])
        scene.frame_set(int(frame),subframe=float(frame%1))
        # Only Y survives. Retain airborne height on the jumping kicks.
        root = obj.matrix_world @ obj.pose.bones['mixamorig:Hips'].head
        bob.append((root.z-1.08)*.86)
        p = retarget(obj,mirror)
        if loop:
            polish(p,u*math.tau,name)
        else:
            combat(p,name,math.sin(math.pi/2*min(u/contact,(1-u)/(1-contact)))**2)
            if name == 'punch_uppercut_r' and u > contact:
                # The source follows through into a turn past the camera.
                # Ease the rising arm and torso back into the recorded guard.
                t = (u-contact)/(1-contact)
                p = {k:q.slerp(seq[0][k],t*t*(3-2*t)) for k,q in p.items()}
        seq.append(p)
    # Circular low-pass, no duplicated endpoint (SoftLoco uses phase*n).
    for _ in range(3 if loop else 1):
        seq = [{k:q.slerp(seq[i-1][k].slerp(seq[(i+1)%n][k],.5),.5)
                for k,q in p.items()} if loop or 0<i<n-1 else p for i,p in enumerate(seq)]
    tracks = {k:[] for k in mapping}
    prev = {}
    for p in seq:
        for k,q in p.items():
            q.normalize()
            if k in prev and q.dot(prev[k]) < 0:
                q.negate()
            tracks[k].append([round(x,7) for x in (q.x,q.y,q.z,q.w)])
        prev = p
    c.update(source='Mixamo '+file+(' mirrored' if mirror else ''),fmt='quat',
             bones=tracks,hipY=[round(height(p) if loop else max(height(p),y),6) for p,y in zip(seq,bob)])
    print('RESULT',name,min(c['hipY']),max(c['hipY']))


build('walk','Catwalk_Walk_Forward',1,37)
build('standIdle','Catwalk_Idle',1,601)
build('crouchWalk','Crouched_Walking',1,63)
build('proneWalk','Low_Crawl',1,57)
loco['clips']['crawl'] = loco['clips']['proneWalk']
build('punch_jab_l','Lead_Jab',17,59,30)
build('punch_cross_r','Cross_Punch',48,99,69)
build('punch_hook_l','Hook_Punch',49,98,68,True)
build('punch_uppercut_r','Uppercut',14,33,29,True)
build('kick_roundhouse_r','Mma_Kick',19,80,46)
build('kick_front_l','Kicking',34,96,69)
build('kick_spin_axe','Inside_Crescent_Kick',40,122,80)
loco['source'] = 'Mixamo; full-body quaternion and legacy swing tracks'
melee['source'] = 'Mixamo full-body retarget; events in seconds except normalized contact'
for path,data in zip(paths,[loco,melee]):
    if punches_only and data is loco:
        continue
    path.write_text(json.dumps(data, allow_nan=False, separators=(',', ':'))+'\n')
