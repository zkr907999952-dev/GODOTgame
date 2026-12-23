"""Blender 4.5.18 -b --factory-startup -P tools/build_crouch_prone_clips.py -- FBX_DIR"""
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_swim_clips import (N, Q, X, Y, Z, basis, bones, chain, encode_loop, fk, inputs,
                              loco, path, rest, retarget, scene)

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


def skin_floor(p):
    pos,rot = fk(p)
    row = [(*rot[k].to_matrix()[1],pos[k].y) for k in index]
    return float((weights @ np.array(row,dtype=np.float32).ravel()).min())


def build(name, file, neutral=None):
    bpy.ops.import_scene.fbx(filepath=str(inputs/(file+'.fbx')))
    obj = next(o for o in bpy.context.selected_objects if o.type == 'ARMATURE')
    first, last = obj.animation_data.action.frame_range
    assert scene.render.fps == 60 and first < last
    seq = []
    idle = name.endswith('Idle')
    for i in range(N):
        frame = neutral or first+(last-first)*i/N
        scene.frame_set(int(frame), subframe=frame%1)
        p = retarget(obj, False)
        t = math.tau*i/N
        sway = (.012 if idle else .035)*math.sin(t)
        p['C_Hip_a'] = Q(Z,sway) @ p['C_Hip_a']
        p['C_Spine_c'] = Q(Z,-.65*sway) @ Q(X,.014*math.sin(t-.4)) @ p['C_Spine_c']
        for side,h in [('L_',1),('R_',-1)]:
            for link,axis,angle in [('Shoulder',Z,.016*math.sin(t-.6)),
                                    ('Hand',Y,(.026 if idle else .07)*math.sin(t-1.1))]:
                k = side+link+'_a'
                p[k] = Q(axis,h*angle) @ p[k]
        seq.append(p)
    for _ in range(4):
        seq = [{k:q.slerp(seq[i-1][k].slerp(seq[(i+1)%N][k],.5),.5)
                for k,q in p.items()} for i,p in enumerate(seq)]
    tracks, err, seam, max_step, _ = encode_loop(seq)
    hip = [round(.009-skin_floor(p),6) for p in seq]
    # Include the last-to-first interpolation, where support can change sides.
    gap = min(skin_floor({k:seq[i-1][k].slerp(q,.5) for k,q in p.items()})
              + .5*(hip[i-1]+hip[i]) for i,p in enumerate(seq))
    print(name, 'minimum mid-frame skin clearance',gap)
    assert gap > 0
    print(name, 'wrap', seam, 'max', max_step, 'error', err, 'hip', min(hip), max(hip))
    assert seam < math.radians(10) and max_step < .45
    loco['clips'][name].update(n=N,dur=4.8 if neutral else (last-first)/60,
                              source='Mixamo '+file,fmt='quat',bones=tracks,hipY=hip)


build('crouchWalk','Crouch_Walk_Forward')
build('crouchIdle','Crouching_Idle')
build('proneWalk','Crawl_Forward')
loco['clips']['crawl'] = loco['clips']['proneWalk']
# Mid-transfer with hands and knees close to level fore/aft.
build('proneIdle','Crawl_Forward',neutral=69)
path.write_text(json.dumps(loco,allow_nan=False,separators=(',',':'))+'\n')
