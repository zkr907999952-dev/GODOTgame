"""Run from project root: blender -b --factory-startup --python-exit-code 1 -P tools/refine_tifa_animations.py"""
import hashlib
import json
import math
from pathlib import Path
import bpy
import numpy as np
from mathutils import Quaternion, Vector, Euler
from mathutils.bvhtree import BVHTree

folder = Path('assets/characters/tifa')
work = Path('/workspace/notes/wip/gb86')
backup = (work / 'loco-clips.backup.json').read_bytes()
if hashlib.sha256(backup).hexdigest() != '5ee16e77c92ece8b46be35ebffc70f41a226a4e75693afef7cb8e17ed6fc86b9':
    raise ValueError('Expected the unchanged 0.4.121 backup')
source = json.loads(backup)
bpy.ops.import_scene.gltf(filepath=str((folder / 'Tifa_Web_Skinned.glb').resolve()))
scene = bpy.context.scene
rig = next(o for o in scene.objects if o.type == 'ARMATURE')
skin = next(o for o in scene.objects if '_Skin_' in o.name)
bones = rig.data.bones


def xyz(v):
    return Vector((v.x, v.z, -v.y))

rest = {b.name: xyz(rig.matrix_world @ b.head_local) for b in bones}
HIP = 'C_Hip_a'
I = Quaternion()
sides = [('L_', 1), ('R_', -1)]
chain = [b for b in bones if b.name in source['clips']['dance1']['bones'] or b.name == 'C_Spine_d']


def read(a):
    # Blender extrinsic ZYX gives the intrinsic XYZ product used by SoftLoco.
    return (Quaternion((a[3], *a[:3])).normalized() if len(a) == 4
            else Euler(a, 'ZYX').to_quaternion())


def fk(p):
    pos, rot = {}, {}
    for b in chain:
        k = b.name
        parent = b.parent.name if b.parent else None
        r = rot.get(parent, I)
        pos[k] = pos[parent] + r @ (rest[k]-rest[parent]) if parent else rest[k]
        rot[k] = r @ p.get(k, I)
    return pos, rot


def frames(c):
    return [{k: read(a[i]) for k, a in c['bones'].items()} for i in range(c['n'])]


def width(x, part):
    return x['L_'+part+'_a'].x - x['R_'+part+'_a'].x


# Partition actual triangles by dominant skin weight. Descendants (including
# fingers and breast bones) inherit their nearest animated ancestor.
def driver(k):
    while k not in rest_chain:
        k = bones[k].parent.name
    return k


rest_chain = [b.name for b in chain]
regions = {}
for obj in (skin, next(o for o in scene.objects if '_PurpleDress_' in o.name)):
    labels, points, weights = [], [], []
    for v in obj.data.vertices:
        groups = sorted(v.groups, key=lambda g: -g.weight)
        w = np.zeros(len(chain))
        for g in groups:
            w[rest_chain.index(driver(obj.vertex_groups[g.group].name))] += g.weight
        k = rest_chain[w.argmax()]
        label = ''
        if obj == skin and 'UpperLeg' in k:
            label = k[0]
        elif any(s in k for s in ('UpperArm', 'Forearm', 'Hand')):
            label = 'arm'
        elif 'Spine' in k or k == HIP:
            label = 'body'
        labels.append(label)
        points.append((*xyz(obj.matrix_world @ v.co), 1))
        weights.append(w / w.sum())
    for tag in set(labels)-{''}:
        ids = np.where(np.array(labels)==tag)[0]
        mapping = dict(zip(ids, range(len(ids))))
        faces = [tuple(mapping[j] for j in p.vertices) for p in obj.data.polygons
                 if all(j in mapping for j in p.vertices)]
        regions[tag] = np.array(points)[ids], np.array(weights)[ids], faces
        print(tag, len(ids), len(faces), flush=True)


def contacts(pos, rot):
    matrices = []
    for k in rest_chain:
        r = rot[k]
        matrices.append(np.column_stack((r.to_matrix(), pos[k] - r @ rest[k])))
    trees, samples = {}, {}
    m = np.array(matrices).reshape(len(chain), 12)
    for tag, (pts, weights, faces) in regions.items():
        vertices = np.einsum('ijk,ik->ij',(weights @ m).reshape(-1,3,4),pts)
        trees[tag] = BVHTree.FromPolygons(vertices.tolist(), faces, all_triangles=True)
        samples[tag] = vertices[::24].tolist()
    counts, gaps = [], []
    for a,b in [("L","R"),("arm","body"),("arm","L"),("arm","R")]:
        count = len(trees[a].overlap(trees[b]))
        counts.append(count)
        gaps.append(0 if count else min(trees[b].find_nearest(v)[3] for v in samples[a])*1000)
    return counts + gaps


def angle(q):
    return math.degrees(2*math.atan2(Vector(q[1:]).length, abs(q.w)))


def axis(a, v):
    return Quaternion({'X':(1,0,0),'Y':(0,1,0),'Z':(0,0,1)}[a], v)


def edit(name, c):
    seq = frames(c)
    n = len(seq)
    dance = name.startswith('dance')
    idle = name == 'standIdle'
    gait = name.startswith(('walk','run'))
    run = name.startswith('run')
    jump = name == 'jump'
    if gait:
        feet = [fk(p)[0] for p in seq]
        phase = np.angle(np.fft.rfft([x['L_Foot_a'].y-x['R_Foot_a'].y for x in feet])[1])
    result = []
    for i, p in enumerate(seq):
        a, b = seq[max(i-1,0) if jump else i-1], seq[min(i+1,n-1) if jump else (i+1)%n]
        q = {}
        for k,v in p.items():
            strength = .24 if jump else .12
            if dance:
                strength = .52 if i in (0,n-1) else 0
            q[k] = v.slerp(a[k].slerp(b[k],.5),strength)
            if 'Hand' in k:
                q[k] = q[k].slerp(I, .54 if idle else .010)
            if "Shoulder" in k and angle(v)>25:
                q[k] = q[k].slerp(I, .004)
        if dance:
            result.append(q)
            continue
        x, r = fk(q)
        if gait:
            t = math.tau*i/n + phase
            roll = -(.014 if run else .021)*math.cos(t)
            yaw = (.034 if run else .046)*math.sin(t)
            q[HIP] = axis('Z',roll) @ axis('Y',yaw) @ q[HIP]
            for k in ('C_Spine_a','C_Spine_b','C_Spine_c'):
                q[k] = axis('Y',-.57*yaw) @ axis('Z',-.41*roll) @ q[k]
        if idle:
            q[HIP] = axis('Z',.009) @ q[HIP]
            q['C_Spine_b'] = axis('Z',-.014) @ axis('X',-.018) @ q['C_Spine_b']
        for s, sign in sides:
            thigh, shin, arm = [s+k+'_a' for k in ('UpperLeg','Foreleg','UpperArm')]
            # Rotate toward the sagittal plane, respecting existing cross steps.
            inside = min(.034 if idle else .018, max(0,width(x,'Foreleg')-.15)*.21)
            if gait:
                inside = max(-.012, min(.025,(width(x,'Foreleg')-.145)*.36))
            leg = axis('Z',-sign*inside) @ r[thigh]
            q[thigh] = q[HIP].inverted() @ leg
            if idle:
                q[thigh] = axis('X',-.012) @ q[thigh]
                q[shin] = axis('X',.041) @ q[shin]
            # Correct lateral ankle error independently of the knee.
            if gait or idle:
                target = width(x,'Foot')
                if gait and not name.endswith(('Left','Right')):
                    target = max(.092, target*.88)
                elif idle:
                    target -= .041
                else:
                    target *= .96
                delta = sign*(target-width(fk(q)[0],'Foot'))*.5
                if s == "R_":
                    delta *= 2
                v = leg @ q[shin] @ (rest[s+'Foot_a']-rest[shin])
                w = v.copy()
                w.x += max(-.022,min(.022,delta))
                q[shin] = leg.inverted() @ v.rotation_difference(w) @ leg @ q[shin]
            if gait:
                q[arm] = q[arm].slerp(seq[0][arm],.045 if run else .08)
            tuck = .083 if idle else .052 if gait else .025
            q[arm] = axis('Z',-sign*tuck) @ q[arm]
            if idle or gait:
                fore = s+'Forearm_a'
                q[fore] = axis('X',-.042) @ axis('Z',sign*tuck*.86) @ q[fore]
        result.append(q)
    return result


def correct(seq, name, hits):
    # Ease out over adjacent samples of the contact window.
    mask = hits[:,:4]>0
    mask = np.column_stack((mask[:,0], mask[:,1:].any(1)))
    fade = np.maximum.reduce([np.roll(mask,i,axis=0)*w for i,w in
                              [(0,1),(-1,.82),(1,.82),(-2,.4),(2,.4),(-3,.13),(3,.13)]])
    for i,(p,(leg,arm)) in enumerate(zip(seq,fade)):
        arm *= .115 if name == "jump" else .065
        if name == "dance8":
            # At the low reach near key 7, outward swing clips the left thigh.
            arm += .087 * min(1, abs(i-7)/4)
        if name == "runBack":
            arm += .055
        leg *= .083 if name.startswith("walk") else .052
        for s,sign in sides:
            for part,delta in [('UpperLeg',leg),('UpperArm',arm)]:
                k = s+part+'_a'
                p[k] = axis('Z',sign*delta) @ p[k]


def evaluate(seq):
    return np.array([contacts(*fk(p)) for p in seq])


def encode(c, seq):
    for k, track in c['bones'].items():
        for i,p in enumerate(seq):
            q = p[k].normalized()
            vals = (*q[1:], q.w) if len(track[i]) == 4 else q.to_euler('ZYX')
            track[i] = [round(v,7) for v in vals]
            if len(track[i]) == 4:
                assert abs(np.linalg.norm(track[i])-1) < 1e-6
            assert abs(read(track[i]).magnitude-1)<1e-5
            assert abs(q.dot(read(track[i])))>.999999


def stats(name, seq, hits, refined):
    rows, abduction = [], []
    for p in seq:
        x, r = fk(p)
        lateral = r["C_Spine_d"] @ Vector((1, 0, 0))
        for prefix, sign in sides:
            arm = x[prefix+"Forearm_a"] - x[prefix+"UpperArm_a"]
            outward = arm.normalized().dot(lateral) * sign
            abduction.append(math.degrees(math.asin(np.clip(outward, -1, 1))))
        e = p[HIP].to_euler('ZYX')
        twist = (p[HIP].inverted() @ r['C_Spine_c']).to_euler('ZYX').y
        wrist = np.mean([angle(p.get(s+'Hand_a', I)) for s,_ in sides])
        if refined and 'L_Hand_a' not in p:
            wrist = math.degrees(.036 if name.startswith('prone') else .067)
        rows.append([abs(width(x,k))*100 for k in ('Foot','Foreleg','Forearm')] +
                    [wrist, math.degrees(e.z), math.degrees(e.y), math.degrees(twist)])
    rows = np.array(rows)
    rows[:,4:] = np.unwrap(rows[:,4:], period=360, axis=0)
    seam, dv = [], []
    for k,q in seq[0].items():
        a, b = seq[-1][k], seq[1][k]
        a.make_compatible(q)
        b.make_compatible(q)
        seam.append(angle(a.inverted() @ q))
        dv.append(math.degrees(((q.inverted() @ a).to_exponential_map() +
                                (q.inverted() @ b).to_exponential_map()).length))
    shift = 0
    if refined and name.startswith(('walk','run')):
        shift = 16 if name.startswith('run') else 26
    return [*rows[:,:4].mean(0), shift, *np.ptp(rows[:,4:],0), max(seam), max(dv),
            hits[:,0].sum(),hits[:,1].sum(),hits[:,2:4].sum(),hits[:,4].min(),hits[:,5:].min(), np.mean(abduction)]


report = ['''# 0.4.122 动作审计

Blender 4.5.18 读取 GLB，按父链累积角色空间 swing，逐关键帧线性蒙皮。左值来自 gb86/loco-clips.backup.json，右值来自重新编码后数据。
踝、膝、肘为左右关节 X 距离绝对值均值（cm），腕为相对静息角均值（°），无轨时计入自由手程序角。横移为满幅程序峰峰值（mm）。侧倾、偏航和胸相对髋扭转为角度极差。
缝和差速为末首最大转角及首点相邻旋转向量差（°、°/采样），反映离散控制点。运行时循环使用周期球面三次插值，jump 不循环。
腿腿、臂身、臂腿三列为相交三角形对累计数。取 Skin 大腿与 PurpleDress 上肢、躯干主权重同区三角形，BVH 检测。隙为每隔 24 点到对侧表面的最小采样距离（mm，相交记零）。
不含分区边界、插值帧、运行时待机修正、混合、IK、次级动画。横移与腕的程序值按自由动作满幅计入指标，网格检测只算片段本身。上臂外展为上臂与胸部矢状面的有符号夹角均值（°），负值表示内收。
表中侧跑和 crawl 是资源采样值，沿用现有 pick_clip 选段逻辑。差速仅比较离散控制点，实际插值速度由 v0563_check 验证。

|片段|踝|膝|肘|腕|横移|侧倾|偏航|胸扭|缝|差速|腿腿|臂身|臂腿|腿隙|臂隙|上臂外展|
|---|''' + '---|'*16]
for name,c in source['clips'].items():
    base = frames(c)
    old = evaluate(base)
    new = edit(name,c)
    correct(new,name,old)
    if name.startswith("dance"):
        y = np.array(c["hipY"])
        for _ in range(3 if name == "dance8" else 1):
            smooth = .25*(np.roll(y,1)+np.roll(y,-1))+.5*y
            y[:2], y[-2:] = smooth[:2], smooth[-2:]
        c["hipY"] = y.round(6).tolist()
    encode(c,new)
    new = frames(c)
    after = evaluate(new)
    left = stats(name,base,old,False)
    right = stats(name,new,after,True)
    row = '|' + name + '|' + '|'.join(f'{a:.2f}→{b:.2f}' if i not in (10,11,12) else
                                     f'{int(a)}→{int(b)}' for i,(a,b) in enumerate(zip(left,right)))+'|'
    assert all(x <= y for x,y in zip(right[10:13],left[10:13])), row
    report.append(row)
    print(row,flush=True)
report.append('\n站立与前进以收窄轮廓为主，横向交叉步和舞蹈优先避让。非零计数仍需复核，尤其舞蹈手臂贴身和转体。')
audit = '\n'.join(report)+'\n'
Path('docs/anim_audit.md').write_text(audit)
try:
    (work/'anim_audit.md').write_text(audit)
except OSError as err:
    print(err)
(folder/'loco-clips.json').write_text(json.dumps(source,separators=(',',':')))
