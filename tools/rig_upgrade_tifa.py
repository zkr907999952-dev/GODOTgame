"""Blender 4.5: blender -b --python-exit-code 1 -P tools/rig_upgrade_tifa.py -- [--input ... --output ...].

Work in glTF coordinates, millimetres. Export morphs through Blender, then
transplant by original vertex ID so no bind matrix, UV seam or image is recoded.
"""
import argparse
import json
from pathlib import Path
import struct
import sys
import tempfile

import bpy
import numpy as np

SOURCE = '/workspace/notes/wip/gb75/Tifa_Web_Skinned.0.4.112.orig.glb'
DEST = Path(__file__).resolve().parents[1] / 'assets/characters/tifa/Tifa_Web_Skinned.glb'
SIDES = [(1, 'Left', 'L_'), (-1, 'Right', 'R_')]


class GLB:
    def __init__(self, path):
        raw = Path(path).read_bytes()
        n = struct.unpack_from('<I', raw, 12)[0]
        self.doc = json.loads(raw[20:20+n])
        self.data = bytearray(raw[28+n:])
        self.meshes = self.doc['meshes']

    def array(self, index):
        a = self.doc['accessors'][index]
        v = self.doc['bufferViews'][a['bufferView']]
        offset = v.get('byteOffset', 0) + a.get('byteOffset', 0)
        dtype = {5121:'B', 5123:'H', 5125:'I', 5126:'f'}[a['componentType']]
        width = dict(VEC3=3, VEC4=4, VEC2=2, SCALAR=1, MAT4=16)[a['type']]
        return np.frombuffer(self.data, dtype, width*a['count'], offset).reshape(-1, width)

    def view(self, array):
        views = self.doc['bufferViews']
        views.append(dict(buffer=0, byteOffset=len(self.data), byteLength=array.nbytes))
        self.data.extend(array.tobytes())
        self.data.extend(bytes(-len(self.data) % 4))
        return len(views)-1

    def morph(self, delta, position):
        delta = delta.astype('<f4')
        delta[np.abs(delta) < 1e-6] = 0
        ids = np.flatnonzero(delta.any(axis=1)).astype('<u2')
        a = dict(componentType=5126, count=len(delta), type='VEC3')
        if position:
            a.update(min=delta.min(0).tolist(), max=delta.max(0).tolist())
        if len(ids) and len(ids)*14 < len(delta)*12:
            a['sparse'] = dict(count=len(ids), indices=dict(bufferView=self.view(ids), componentType=5123),
                               values=dict(bufferView=self.view(delta[ids])))
        else:
            a['bufferView'] = self.view(delta)
        self.doc['accessors'].append(a)
        return len(self.doc['accessors'])-1

    def save(self, path):
        self.doc['buffers'][0]['byteLength'] = len(self.data)
        meta = json.dumps(self.doc, separators=(',', ':')).encode()
        meta += b' ' * (-len(meta) % 4)
        header = struct.pack('<4sIII4s', b'glTF', 2, 28+len(meta)+len(self.data), len(meta), b'JSON')
        Path(path).write_bytes(header + meta + struct.pack('<I4s', len(self.data), b'BIN\0') + self.data)


def ramp(x, low, high):
    t = np.clip((x-low)/(high-low), 0, 1)
    return t*t*(3-2*t)


def vec(x=0, y=0, z=0):
    return np.stack(np.broadcast_arrays(x, y, z), axis=-1)


def arc(p, cy, cz, angle):
    y, z = p[:, 1]-cy, p[:, 2]-cz
    c, s = np.cos(angle)-1, np.sin(angle)
    return vec(0, c*y-s*z, s*y+c*z)


class Surface:
    def __init__(self, glb, index):
        self.mesh = glb.meshes[index]
        self.prim = self.mesh['primitives'][0]
        assert 'targets' not in self.prim, 'Use the original 0.4.112 source'
        attr = {k:glb.array(v) for k,v in self.prim['attributes'].items()}
        self.tri = glb.array(self.prim['indices']).reshape(-1,3)
        self.base = attr['POSITION']
        self.p = self.base.astype(float)*1000
        self.j, self.w = attr['JOINTS_0'], attr['WEIGHTS_0']
        self.names = [glb.doc['nodes'][i]['name'] for i in glb.doc['skins'][0]['joints']]
        self.keys = {}

    def influence(self, token):
        return (np.array([token in n for n in self.names])[self.j]*self.w).sum(1)

    def bind(self, mask, **weights):
        self.j[mask] = 0
        self.w[mask] = 0
        for i,(name,value) in enumerate(weights.items()):
            self.j[mask,i] = self.names.index(name)
            self.w[mask,i] = np.broadcast_to(value, mask.shape)[mask]
        assert np.allclose(self.w[mask].sum(1), 1)

    def stage(self):
        obj = bpy.data.objects[self.mesh['name']]
        assert len(obj.data.vertices) == len(self.p)
        def coords(p):
            return np.ascontiguousarray(p[:, [0,2,1]] * [.001,-.001,.001], dtype='f').ravel()
        original = np.empty(self.p.size, dtype='f')
        obj.data.vertices.foreach_get('co', original)
        assert np.allclose(original, coords(self.base*1000), atol=1e-6)
        self.base[:] = self.p/1000
        obj.data.vertices.foreach_set('co', coords(self.p))
        obj.data.attributes.new('_vid','FLOAT','POINT').data.foreach_set('value', np.arange(len(self.p),dtype='f'))
        obj.shape_key_add(name='Basis')
        for name,d in self.keys.items():
            obj.shape_key_add(name=name, from_mix=False).data.foreach_set('co',coords(self.p+d))
        obj.select_set(True)
        print(self.mesh['name'], len(self.p), *self.keys)


def feet(m):
    x,y,z = m.p.T
    for sign,side,prefix in SIDES:
        half = sign*x > 0
        ankle = ramp(y-.25*z, 167, 63)
        toe = ramp(z, 83, 133)
        m.bind(half & (ankle>0), **{prefix+'Foreleg_a':1-ankle, prefix+'Foot_a':ankle*(1-toe),
                                    prefix+'Toe_a':ankle*toe})
        for name in ['Foot_a','Toe_a']:
            w = m.influence(prefix+name)
            print(prefix+name, 'weighted', (w>0).sum(), 'partial', ((w>0)&(w<1)).sum(), w.max())
        for name,angle in [('Curl', .32), ('Up', -.30)]:
            m.keys['footToe'+name+side] = arc(m.p,17,112,angle*toe*half*ankle)
        m.keys['footToeSpread'+side] = vec(.16*(x-sign*80)*toe*ankle*half)
        m.keys['footArch'+side] = vec(0, 5*half*ankle*ramp(y,80,12)*ramp(z,-35,47)*ramp(z,119,47))
    print('foot peaks mm', {k:round(float(np.linalg.norm(v,axis=1).max()),3) for k,v in m.keys.items()})


JAW = dict(aa=.91, ee=.16, ih=.36, oh=.65, oo=.28, fv=.06, mbp=0)


def speech(m, oral):
    x,y,z = m.p.T
    a = abs(x)
    # Original connected shells: mandibular teeth, maxillary teeth, tongue, lining.
    if oral:
        i = np.arange(len(x))
        lower, upper, tongue = i<655, (i>=655)&(i<1288), (i>=1288)&(i<1452)
        m.bind(lower, C_Dteeth=1)
        m.bind(upper, C_Uteeth=1)
        tip = ramp(z,72,105)
        m.bind(tongue, C_Tongroot=1-tip, C_Tongtip=tip)
        jaw = np.where(i>=1452, ramp(y,1490,1478), (lower|tongue).astype(float))
        m.bind(i>=1452, C_Dteeth=jaw, C_Uteeth=1-jaw)
    else:
        dl,ul = m.influence('Dlip'),m.influence('Ulip')
        # Distinguish overlapping inner lips using original rig labels and distance from the commissures.
        low = (dl>ul)&(dl>.12)
        high = (ul>=dl)&(ul>.12)
        jaw = ramp(y,1492,1457)*ramp(z,12,82)
        jaw = np.where(low, np.maximum(jaw,ramp(a,24,10)),jaw)
        # Weld UV splits for the hinge solve only. Otherwise the two copies of
        # an inner rim vertex get different neighbourhoods and open a crack.
        _, weld = np.unique(m.p, axis=0, return_inverse=True)
        weld = weld.ravel()
        edges = np.vstack([m.tri[:,[0,1]],m.tri[:,[1,2]],m.tri[:,[2,0]]])
        edges_with_reverse = np.concatenate([edges,edges[:,::-1]])
        src = weld[edges_with_reverse[:,0]]
        degree = np.maximum(1,np.bincount(src))
        free = (a>11)&(y>1458)&(y<1493)&(z>42)&~high
        for _ in range(8):
            mean = np.bincount(src,jaw[edges_with_reverse[:,1]])/degree
            jaw[free] = .45*jaw[free]+.55*mean[weld[free]]
            jaw[high] = 0
        jaw[high | (y>=1493)] = 0
        m.bind(low & (a<15), C_Dlip=ramp(z,114,123), C_Dlipin=ramp(z,123,114))
        m.bind(high & (a<15) & (y<1492), C_Ulip=ramp(z,115,124), C_Ulipin=ramp(z,124,115))
        # Fade legacy downward bone translations out of the upper cheek.
        drop = np.array([any(t in n for t in ('Dlip','Chin','Gonion')) for n in m.names])[m.j]
        fade = ramp(y,1470,1492)*ramp(a,18,30)
        affected = drop.any(1)&(fade>0)
        m.w[affected] *= (1-drop*fade[:,None])[affected]
        empty = affected & (m.w.sum(1)<1e-5)
        m.bind(empty, C_Head_a=1)
        m.w[affected] /= m.w[affected].sum(1,keepdims=True)
        chin = (y<1472)&(z>70)&(a<36)&~low
        mix = ramp(y,1472,1454)*ramp(a,36,18)
        m.bind(chin, C_Chin=mix, C_Head_a=1-mix)
        # The closed sculpt actually intersects inside the vermilion. Separate
        # the two surfaces in depth bands following the curved dental arch.
        # Use the original bone labels, never height, to tell the sheets apart.
        depth = z + .020*a*a
        margin = ramp(depth,113.8,118)*ramp(depth,131,125)*ramp(abs(y-1483),6,1)
        sheet = np.sign(ul-dl)*ramp(a,19.95,17.8)
        y += .66*sheet*margin
        # Spread opening across the width of the fold and towards the gums.
        band = ramp(a,34,20)*ramp(z,88,100)*ramp(abs(y-1483),17,3)
        shared = ramp(y,1508,1458)
        fold = ramp(a,19.5,5)
        target = shared*(1-fold) + low*fold
        target += (1-target)*.48*ramp(y,1491,1472)*ramp(z,118,106)
        jaw += band*(target-jaw)

    def hinge(f):
        return arc(m.p,1500,18,.17*f*jaw)
    m.keys['jawOpen'] = hinge(1)
    if oral:
        assert not hinge(1)[upper].any()
        # Only the jaw moves rigid parts. The lining is stitched below.
        for name in ('Close','Funnel','Pucker'):
            m.keys['mouth'+name] = np.zeros_like(m.p)
        for _,side,_ in SIDES:
            for name in ('Smile','Frown','Press','Stretch','UpperUp','LowerDown'):
                m.keys['mouth'+name+side] = np.zeros_like(m.p)
        for name,f in JAW.items():
            m.keys['viseme_'+name] = hinge(f)
        return

    lip = ramp(depth,103,118)*ramp(a,38,20)*ramp(abs(y-1483),18,4)
    lip *= 1 - .45*ramp(abs(y-1483),2,7)*ramp(depth,119,111)
    up = lip*high*ramp(a,19.4,15)*ramp(y,1498,1487)
    down = lip*low*ramp(a,19.4,15)
    lift = up*(.74 + .26*np.exp(-((a-5)/3.6)**2))
    squeeze = (down-up)*(.10+.62*ramp(abs(y-1483),1,5))
    seal = vec(0,squeeze,.35*lip*ramp(a,23,6))
    m.keys.update(mouthClose=seal, mouthFunnel=None, mouthPucker=None)
    # Independent controls share an arch-shaped support through the fold.
    # Keep the outer cushions mobile all the way to the nasolabial crease.
    face = ramp(depth,93,114)*ramp(a,44,20)*ramp(abs(y-1483),22,5)
    arch = face*ramp(a,20,10)
    raise_lip = arch*high*(.83+.17*np.exp(-((a-5)/3.6)**2))*ramp(y,1501,1487)
    evert = ramp(depth,114,125)
    for sign,side,_ in SIDES:
        half = ramp(sign*x,-9,9)
        corner = ramp(sign*x,2,20)*face
        cheek = ramp(sign*x,12,27)*ramp(a,50,27)*ramp(abs(y-1492),20,5)*ramp(z,83,110)
        edge = ramp(sign*x,-1,20)*lip
        smile = vec(1.95*sign*corner*ramp(depth,105,120),
            (2.72*corner+.92*cheek)*ramp(depth,105,120)+half*(3.78*raise_lip+1.68*arch*low),
            -.48*corner+half*(.72*raise_lip+1.12*arch*low)+.32*cheek)
        for name,d in dict(Smile=smile, Frown=vec(sign*.85*edge,-2.4*edge),
                           Press=vec(0,.8*squeeze*half,-.55*half*lip*ramp(depth,116,123)),
                           Stretch=vec(sign*2.7*edge,.28*half*lift,-.3*edge),
                           UpperUp=vec(0,3.1*raise_lip,.85*raise_lip*evert)*half[:,None],
                           LowerDown=vec(0,-2.8*down*half)).items():
            m.keys['mouth'+name+side] = d
    grin = m.keys['mouthSmileLeft']+m.keys['mouthSmileRight']
    stretch = m.keys['mouthStretchLeft']+m.keys['mouthStretchRight']
    m.keys['viseme_aa'] = hinge(JAW['aa'])+vec(-.08*x*face,1.62*raise_lip,.65*raise_lip*evert+.82*face)
    m.keys['viseme_ee'] = hinge(JAW['ee'])+.8*grin+.44*stretch
    m.keys['viseme_ih'] = hinge(JAW['ih'])+.38*stretch+vec(0,1.22*raise_lip,.34*raise_lip*evert)
    m.keys['viseme_fv'] = hinge(JAW['fv'])+vec(0,1.98*raise_lip+1.46*down,.52*raise_lip*evert-(.28+2.6*evert)*down)
    # Roll the two cushions inward around the contact line.
    m.keys['viseme_mbp'] = seal+vec(0,-.24*(depth-120)*lip*ramp(a,17,11),-.85*lip*evert)

    def round_lips(f, width, height, forward, mid):
        # Draw the modiolus inward. Ease the horizontal compression into the cheek.
        support = ramp(a,54,20)*ramp(abs(y-1483),32,6)*ramp(z,97,119)
        angle = np.minimum(a/18,1)*np.pi/2
        dx = np.sign(x)*(width*np.sin(angle) - .88*np.minimum(a,18))
        dx = np.clip(dx,-14,14)
        # Rotate the vermilion around the aperture, blending into the jaw below.
        # The lower fold recedes sooner in depth. Shorten its projected
        # radius so both contours meet without leaving a lateral slit.
        radius = width+np.where(low,1.85,2.3)
        arc_y = height*np.sqrt(np.maximum(0,1-((x+dx*support)/radius)**2))
        split = np.sign(ul-dl)
        opening = mid + split*arc_y - .75*high*ramp(a,0,5)*ramp(a,12,6)
        d = hinge(f)
        fold = ramp(abs(y-1483),19,4)*ramp(z,95,117)*ramp(a,32,18)
        d[:,0] = dx*support
        d[:,1] += (opening-d[:,1])*fold
        d[:,2] += (forward*(.99+.075*ramp(depth,115,121)*ramp(depth,130,122))-d[:,2])*fold
        d[:,1] -= (.28+.042*height)*(z-113)*ramp(a,11,15)*fold
        return d
    m.keys['viseme_oh'] = round_lips(JAW['oh'],6.1,7.85,6,-5.65)
    m.keys['viseme_oo'] = round_lips(JAW['oo'],3.1,5.45,8,-2.9)
    m.keys['mouthFunnel'] = round_lips(0,5.8,4.35,5.9,-1.75)
    m.keys['mouthPucker'] = round_lips(0,3.4,2.6,8,-.8)

    # Preserve target order across both meshes and existing animation tracks.
    for name in JAW:
        key = 'viseme_'+name
        m.keys[key] = m.keys.pop(key)


def stitch_lining(head, mouth):
    # 40 vertices on the head boundary, 38 on the dental arches. The six
    # cheek vertices between them retain the interpolated hinge.
    for surface, count in [(head,40), (mouth,38)]:
        other = surface.p if surface is head else mouth.p[:1452]
        i,j = np.where(np.linalg.norm(mouth.p[1452:,None]-other,axis=2)<.001)
        assert len(np.unique(i)) == count
        for name,d in mouth.keys.items():
            d[1452+i] = surface.keys[name][j]


def limit_strain(h,m):
    # Weld UV duplicates and the oral seam for the strain solve.
    points,index=np.unique(np.vstack((h.p,m.p)),axis=0,return_inverse=True)
    index=index.ravel()
    tri=index[np.vstack((h.tri.astype(int),m.tri+len(h.p)))]
    x,y,z=points.T
    region=(abs(x)<50)&(abs(y-1483)<32)&(z>84)
    t=tri[region[tri].any(1)]
    i,j = edges(t).T
    rest=np.linalg.norm(points[i]-points[j],axis=1)
    free=np.ones(len(points))
    free[index[len(h.p):len(h.p)+1452]]=0
    def delta(k):
        d=np.zeros_like(points)
        d[index]=np.vstack((h.keys[k],m.keys[k]))
        return d

    def limit(p,ratio):
        # Project overstretched edges, averaging corrections at shared vertices.
        # Rigid teeth and tongue stay pinned to their posed positions.
        for _ in range(64):
            v=p[j]-p[i]
            length=np.linalg.norm(v,axis=1)
            active=length>ratio*rest+.00001
            if not active.any(): break
            a,b=i[active],j[active]
            shift=v[active]*(1-ratio*rest[active]/length[active])[:,None]
            change=np.zeros_like(p)
            np.add.at(change,a,shift)
            np.add.at(change,b,-shift)
            degree=np.bincount(np.r_[a,b],minlength=len(p))
            p+=change*(free/(1+degree))[:,None]
        return p-points

    # Reserve enough travel for additive smiles at full jaw excursion.
    smile=delta("mouthSmileLeft")+delta("mouthSmileRight")
    for k in ["jawOpen","viseme_aa"]:
        d=delta(k)
        smile=limit(points+smile+d,1.735)-d

    def assign(k,d):
        # The back of the two dental arches has coincident vertices on
        # different rigid shells. Never copy a welded value to those rows.
        h.keys[k] = d[index[:len(h.p)]]
        lining = index[len(h.p)+1452:]
        movable = free[lining].astype(bool)
        m.keys[k][1452:][movable] = d[lining[movable]]
    correction=smile-delta('mouthSmileLeft')-delta('mouthSmileRight')
    for sign,side,_ in SIDES:
        k='mouthSmile'+side
        assign(k,delta(k)+correction*ramp(sign*x,-9,9)[:,None])
    for k in ['viseme_oh','viseme_oo','mouthPucker','mouthFunnel']:
        d=limit(points+delta(k),1.52)
        assign(k,limit(points+smile+d,1.72)-smile)


def eyes(m, eye):
    spheres = {}
    x,y,z = m.p.T
    a = abs(x)
    ul,dl,brow = [m.influence(n) for n in ('Ulid','Dlid','Brow')]
    for sign,side,prefix in SIDES:
        points = eye.p[sign*eye.p[:,0]>0]
        center = np.linalg.lstsq(np.c_[2*points,np.ones(len(points))],
                                 (points**2).sum(1),rcond=None)[0][:3]
        radii = np.linalg.norm(points-center,axis=1)
        radius = radii.max()
        print(side,'sphere',center,'mean/max',radii.mean(),radius,'apex',points[:,2].max()-center[2])
        spheres[side] = center,radius
        half = sign*x>0
        upper = half*(ul>dl)*(ul>.1)
        lower = half*(dl>=ul)*(dl>.1)
        rim = upper & (ul>.7)&(z>113)&(y<1548)
        # Redistribute the lid margin along the existing A-E chain.
        for token,mask,knots in [('Ulid',upper & (ul>.65),[18,22,32,39,43]),
                                 ('Dlid',lower & (dl>.65),[22,30,39]),
                                 ('Brow',half & (brow>.7),[15,27,47])]:
            for i,(left,right) in enumerate(zip(knots,knots[1:])):
                region = mask.copy()
                if i: region &= a>=left
                if i+2<len(knots): region &= a<right
                f = ramp(a,left,right)
                names = [prefix+token+'_'+c for c in 'ABCDE'[i:i+2]]
                m.bind(region, **{names[0]:1-f,names[1]:f})
        # A flat forward bound across the swept strip protects linear interpolation,
        # including the deepest point of the chord between open and closed.
        dx = x-center[0]
        zone = half & (z>98)&(abs(y-center[1])<20)&(abs(dx)<18)
        gap = np.linalg.norm(m.p-center,axis=1)-radius
        print('original min mm',gap[upper|lower].min())
        aperture = ramp(a,16,27)*ramp(a,44,32)
        up = half*ramp(ul,.03,.82)*aperture
        down = half*ramp(dl,.03,.85)*aperture
        arch = half*ramp(brow,.02,.85)
        sweep = -10.2*up+1.25*down-.52*arch
        # Convex sphere lies behind its tangent plane. Use a separate plane per
        # vertex to keep the open lid thin while accommodating the full sweep.
        dy = y-center[1]
        mid = dy+.5*sweep
        depth = np.sqrt(np.maximum(1,(radius+.22)**2-dx*dx-mid*mid))
        valid = zone & (dx*dx+mid*mid<(radius+.22)**2-1)
        def protect(d):
            bound = center[2]+depth-mid*(dy+d[:,1]-mid)/depth
            d[valid,2] = np.maximum(d[valid,2],bound[valid]-z[valid])
            return d
        z[:] += protect(np.zeros_like(m.p))[:,2]
        cheek = half*ramp(z,75,110)*ramp(abs(y-1517),26,5)*ramp(a,16,32)*ramp(a,62,41)
        for name,d in dict(eyeBlink=vec(0,sweep,.65*up),
                           eyeSquint=vec(0,-2.5*up+3*down-arch,.6*down),
                           eyeWide=vec(0,2.4*up-1.2*down+.7*arch),
                           eyeLookDown=vec(0,-3.7*up-1.3*down),
                           eyeLookUp=vec(0,2.7*up+1.1*down),
                           browDown=vec(-sign*arch,-2.6*arch),
                           browOuterUp=vec(0,4*arch*ramp(a,20,43)),
                           cheekSquint=vec(0,2.7*cheek+down,1.6*cheek)).items():
            m.keys[name+side]=protect(d)
        d=m.keys['eyeBlink'+side]
        rel=m.p-center
        t=np.clip(-(rel*d).sum(1)/np.maximum(1e-12,(d*d).sum(1)),0,1)
        for f in [0,.5,1,t[:,None]]:
            clearance=np.linalg.norm(rel+f*d,axis=1)-radius
            print('lid/rim clearance',clearance[upper|lower].min(),clearance[rim].min())
            assert clearance[upper|lower].min()>=0
        print('rim/brow dy',d[rim,1].min(),d[arch>.75,1].mean())
    m.keys['browInnerUp']=vec(0,3.7*ramp(a,34,12)*brow)
    # Cheek keys are head-only. Keep them off the oral lining attachments.
    lining = ramp(a,31,24.5)*ramp(z,117,108)*ramp(abs(y-1484),15,8)
    for side in ('Left','Right'):
        m.keys['cheekSquint'+side] *= (1-lining[:,None])
    puff=(1-lining)*ramp(abs(y-1497),30,9)*ramp(a,18,35)*ramp(a,61,45)*ramp(z,60,95)
    m.keys['cheekPuff']=vec(np.sign(x)*4*puff,0,3*puff)
    return spheres


def strand_anchors(hair, head):
    # The .001 material also contains detached facial strands. Classify whole
    # islands, never individual tips of the long scalp strands.
    labels = np.arange(len(hair.p))
    while True:
        previous = labels.copy()
        for a,b in zip(hair.tri.T, np.roll(hair.tri,1,axis=1).T):
            np.minimum.at(labels,a,labels[b])
            np.minimum.at(labels,b,labels[a])
        labels = labels[labels]
        if np.array_equal(labels,previous):
            break
    lo = np.full_like(hair.p,np.inf)
    hi = np.full_like(hair.p,-np.inf)
    np.minimum.at(lo,labels,hair.p)
    np.maximum.at(hi,labels,hair.p)
    facial = np.isfinite(lo[:,0])&(lo[:,0]>-62)&(hi[:,0]<62)&(lo[:,2]>85)&(lo[:,1]>1520)&(hi[:,1]<1570)
    # Find the root of each island by distance to the original lid/brow surface.
    # Include the lower rim so its short strands never close with the upper lid.
    candidates = np.flatnonzero(facial[labels])
    regions = [head.influence(n)>.7 for n in ('Ulid','Dlid','Brow')]
    landmarks = np.flatnonzero(np.logical_or.reduce(regions))
    kinds = np.argmax(regions,axis=0)
    best = np.full(len(labels),np.inf)
    nearest = np.zeros(len(labels),int)
    for ids in np.array_split(candidates,64):
        dist = np.linalg.norm(hair.p[ids,None]-head.p[landmarks],axis=2)
        nearest[ids] = landmarks[dist.argmin(1)]
        best[ids] = dist.min(1)
    roots = np.full(len(labels),-1)
    for i in candidates:
        j = labels[i]
        if roots[j]<0 or best[i]<best[roots[j]]:
            roots[j] = i
    groups = []
    for k,region in enumerate(regions):
        islands = np.flatnonzero(facial & (kinds[nearest[roots]]==k) &
                                 (best[roots] < (4 if k==2 else 8)))
        root = roots[islands]
        ids = np.flatnonzero(np.isin(labels,islands))
        group = np.searchsorted(islands,labels[ids])
        # Interpolate the four closest landmarks at the root. Carry the whole
        # filament with it to preserve its length, curl and normals.
        ref = np.flatnonzero(region)
        dist = np.linalg.norm(hair.p[root,None]-head.p[ref],axis=2)
        order = np.argsort(dist,axis=1)[:,:4]
        weights = 1/(.04+np.take_along_axis(dist,order,axis=1)**2)
        weights /= weights.sum(1,keepdims=True)
        print(('upper','lower','brow')[k],len(root),'roots',len(ids),'vertices')
        assert np.allclose(hair.influence('C_Head_a')[ids],1)
        groups.append((ids,group,root,ref[order],weights))
    assert len(groups[0][0])+len(groups[1][0])==14088 and len(groups[2][0])==596
    return groups


def closest_time(p,d):
    return np.clip(-(p*d).sum(1)/np.maximum(1e-12,(d*d).sum(1)),0,1)[:,None]


def filaments(hair,head,original,groups,spheres):
    for k,(ids,group,roots,ref,w) in enumerate(groups):
        def transfer(delta):
            return (delta[ref]*w[:,:,None]).sum(1)
        hair.p[ids] += transfer(head.p-original)[group]
        for name,d in head.keys.items():
            if name.startswith(('eye','brow')):
                if name not in hair.keys:
                    hair.keys[name] = np.zeros_like(hair.p)
                hair.keys[name][ids] = transfer(d)[group]
        if k==2:
            continue
        # Minimal forward shift per strand for the entire linear blink chord.
        shift = np.zeros(len(roots))
        for sign,side,_ in SIDES:
            center,radius = spheres[side]
            mask = sign*hair.p[ids,0]>0
            p = hair.p[ids[mask]]-center
            d = hair.keys['eyeBlink'+side][ids[mask]]
            low,high = np.zeros(len(p)),np.full(len(p),10.)
            for _ in range(20):
                mid = (low+high)/2
                q = p+vec(0,0,mid)
                inside = np.linalg.norm(q+closest_time(q,d)*d,axis=1)<radius+.22
                low,high = np.where(inside,mid,low),np.where(inside,high,mid)
            np.maximum.at(shift,group[mask],np.where(low>0,high,0))
        hair.p[ids,2] += shift[group]


def verify_filaments(path,hair,head,groups,spheres):
    out = GLB(path)
    mesh = out.meshes[5]
    prim = mesh['primitives'][0]
    p = out.array(prim['attributes']['POSITION'])
    assert np.array_equal(p,hair.base)
    p = p.astype(float)*1000
    keys = {}
    for name,target in zip(mesh['extras']['targetNames'],prim['targets']):
        a = out.doc['accessors'][target['POSITION']]
        if 'sparse' in a:
            def read(part,dtype):
                v = out.doc['bufferViews'][a['sparse'][part]['bufferView']]
                return np.frombuffer(out.data,dtype,v['byteLength']//np.dtype(dtype).itemsize,v['byteOffset'])
            d = np.zeros_like(p)
            d[read('indices','<u2')] = read('values','<f4').reshape(-1,3)
        else:
            d = out.array(target['POSITION']).astype(float)
        keys[name] = d*1000
        assert np.allclose(keys[name],hair.keys[name],atol=.001)
    lashes = np.r_[groups[0][0],groups[1][0]]
    brows = groups[2][0]
    for sign,side,_ in SIDES:
        center,radius = spheres[side]
        ids = lashes[sign*p[lashes,0]>0]
        rel = p[ids]-center
        name = 'eyeBlink'+side
        d = keys[name][ids]
        gaps = [np.linalg.norm(rel+t*d,axis=1).min()-radius for t in (0,.5,1,closest_time(rel,d))]
        print(side,'lash clearance mm 0/.5/1/continuous',gaps)
        assert min(gaps)>=.2
        _,_,roots,ref,w = groups[0]
        expected = (head.keys[name][ref]*w[:,:,None]).sum(1)
        err = np.linalg.norm(keys[name][roots]-expected,axis=1).max()
        print(side,'upper root max tracking error mm',err,'peak drop',-keys[name][roots,1].min())
        assert err<.002 and keys[name][roots,1].min()<-10
        for name in ('browDown'+side,'browOuterUp'+side,'browInnerUp'):
            dy = keys[name][brows[sign*p[brows,0]>0],1]
            if 'Down' in name:
                dy = -dy
            print(side,name,'mean/peak mm',dy.mean(),dy.max())
            assert dy.mean()>.3 and dy.max()>2


def edges(tri):
    return np.unique(np.sort(tri[:,[0,1,1,2,2,0]].reshape(-1,2)),axis=0)


def profile(p, pairs, xs, sign):
    """Lowest upper or highest lower edge in frontal projection."""
    a,b = p[pairs[:,0]],p[pairs[:,1]]
    dx = b[:,0]-a[:,0]
    t = (xs[:,None]-a[:,0])/np.where(dx==0,1e-10,dx)
    ys = a[:,1]+t*(b[:,1]-a[:,1])
    return sign*np.min(np.where((t>=0)&(t<=1),sign*ys,np.inf),axis=1)


def mouth_metrics(head, mouth, poses):
    x,y,z = head.p.T
    vote = np.sign(head.influence('Ulip')-head.influence('Dlip'))
    region = (abs(x)<20)&(abs(y-1483)<10)&(z>98)
    tri = head.tri[region[head.tri].all(1)]
    rims = [edges(tri[(vote[tri]*s>=0).all(1)]) for s in (1,-1)]
    teeth = [edges(mouth.tri[(mouth.tri.min(1)>=lo)&(mouth.tri.max(1)<hi)])
             for lo,hi in [(655,1288),(0,655)]]
    tips = [np.argmax(np.where((abs(x)<4)&(abs(y-1483)<6)&(vote==s),z,-np.inf)) for s in (1,-1)]
    rounded = {}
    for name in ['smile','runtime_smile','viseme_oh','viseme_oo','mouthPucker','mouthFunnel']:
        p,q = [m.p+sum(w*m.keys[k] for k,w in poses[name].items()) for m in (head,mouth)]
        if 'smile' in name:
            # Eight sections across the central incisors. The maxillary row
            # sits in front, so subtract its overlap from visible lower enamel.
            xs = np.arange(-3.5,4)
            top,bottom = [profile(p,e,xs,s) for e,s in zip(rims,(1,-1))]
            upper,lower = [profile(q,e,xs,s) for e,s in zip(teeth,(1,-1))]
            exposed = np.maximum(0,top-np.maximum(upper,bottom)).mean()
            below = np.maximum(0,np.minimum(np.minimum(upper,lower),top)-bottom).mean()
            raw = np.maximum(0,lower-bottom).mean()
            print(name,'upper/lower visible mm, lower before overlap',exposed,below,raw)
            assert exposed > 1.5 and exposed > raw >= below
            continue
        # Trace the connected opening containing the midline, in 0.1 mm sections.
        xs = np.arange(-200,201)*.1
        top,bottom = [profile(p,e,xs,s) for e,s in zip(rims,(1,-1))]
        closed = (top<=bottom)|~np.isfinite(top-bottom)
        assert not closed[200] and closed[0] and closed[-1]
        start = 201-np.argmax(closed[200::-1])
        end = 200+np.argmax(closed[200:])
        top,bottom = top[start:end],bottom[start:end]
        width = (len(top)-1)*.1
        gap = top-bottom
        perimeter = gap[0]+gap[-1]+sum(np.hypot(np.diff(r),.1).sum() for r in (top,bottom))
        area = .1*(gap.sum()-.5*(gap[0]+gap[-1]))
        aspect,circle = gap.max()/width,4*np.pi*area/perimeter**2
        advance = p[tips,2]-z[tips]
        print(name,'width height H/W circularity upper/lower dz',width,gap.max(),aspect,circle,advance)
        assert min(advance)>5 and circle>.72
        if name.startswith('viseme'):
            assert .85<aspect<1.1 and circle>.88
            rounded[name] = width,advance
    assert rounded['viseme_oo'][0]<rounded['viseme_oh'][0]
    assert (rounded['viseme_oo'][1]>rounded['viseme_oh'][1]).all()


def check_mouth(head, mouth):
    from mathutils.bvhtree import BVHTree
    # A coincidence across independent rigid shells is not a UV seam.
    # Check duplicates within each shell and the 40 actual lip attachments.
    for surface,section in [(head,slice(None)), (mouth,slice(655)), (mouth,slice(655,1288)),
                            (mouth,slice(1288,1452)), (mouth,slice(1452,None))]:
        _,first,inv = np.unique(surface.p[section],axis=0,return_index=True,return_inverse=True)
        for key in mouth.keys:
            d = surface.keys[key][section]
            assert np.allclose(d,d[first[inv.ravel()]],atol=1e-8,rtol=0), ('UV seam',key)
    i,j = np.where(np.linalg.norm(mouth.p[1452:,None]-head.p,axis=2)<.001)
    for key,d in mouth.keys.items():
        assert np.array_equal(d[1452+i],head.keys[key][j]), ('lining',key)
        amount = JAW.get(key.removeprefix('viseme_'),float(key=='jawOpen'))
        rigid_delta = arc(mouth.p[:1452],1500,18,.17*amount)
        rigid_delta[655:1288] = 0
        assert np.allclose(d[:1452],rigid_delta,atol=1e-8), ('rigid arches',key)
    print('UV and oral seam offset 0 mm, rigid arches verified')
    rigid = mouth.tri[mouth.tri.max(1)<1452]
    x,y,z = head.p.T
    region = (abs(x)<25)&(z>95)&(abs(y-1483)<13)
    lips = head.tri[region[head.tri].all(1)]
    _, weld = np.unique(head.p,axis=0,return_inverse=True)
    corners = [set(row) for row in weld.ravel()[lips]]
    poses = {k:{k:1} for k in mouth.keys}
    smile = dict(mouthSmileLeft=1,mouthSmileRight=1)
    poses.update(rest={}, smile=dict(smile,jawOpen=.045),
                 open_smile=dict(smile,jawOpen=1),
                 frown=dict(mouthFrownLeft=.46,mouthFrownRight=.46,
                            mouthPressLeft=.32,mouthPressRight=.32),
                 surprise=dict(jawOpen=.74,mouthFunnel=.32))
    for name in mouth.keys:
        if name.startswith('viseme_'):
            poses['smile+'+name] = {**smile,name:1}
    poses['runtime_smile'] = dict(mouthSmileLeft=.88,mouthSmileRight=.88,jawOpen=.045,
                                  mouthUpperUpLeft=.1,mouthUpperUpRight=.1)
    mouth_metrics(head,mouth,poses)
    samples = 0
    for name,weights in poses.items():
        for t in (.25,.5,.75,1):
            def pose(m):
                return m.p + sum(t*w*m.keys[k] for k,w in weights.items())
            p = pose(head)
            skin = BVHTree.FromPolygons(p,head.tri,all_triangles=True)
            if name=='viseme_fv' and t==1:
                front = mouth.p[655:1288]
                tips = front[(abs(front[:,0])<4)&(front[:,1]<1483.5)&(front[:,2]>114)]
                gaps = [skin.find_nearest(point)[3] for point in tips]
                print('FV upper incisor to lip gap mm',min(gaps),max(gaps))
                assert 0 < min(gaps) <= max(gaps) < .4
            teeth = BVHTree.FromPolygons(pose(mouth),rigid,all_triangles=True)
            assert not skin.overlap(teeth), ('teeth/tongue',name,t)
            tree = BVHTree.FromPolygons(p,lips,all_triangles=True)
            hits = [(i,j) for i,j in tree.overlap(tree) if corners[i].isdisjoint(corners[j])]
            assert not hits, ('lip self-intersection',name,t,hits[:3])
            samples += 1
    print('lip/dental intersections 0, samples',samples)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--input',default=SOURCE,type=Path)
    parser.add_argument('--output',default=DEST,type=Path)
    args=parser.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    assert args.input.resolve()!=args.output.resolve()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(args.input.resolve()))
    bpy.ops.object.select_all(action='DESELECT')
    src=GLB(args.input)
    skin,eye,head,mouth=[Surface(src,i) for i in (1,2,4,6)]
    hair = Surface(src,5)
    original = head.p.copy()
    groups = strand_anchors(hair,head)
    spheres = eyes(head,eye)
    filaments(hair,head,original,groups,spheres)
    before_lips = head.p.copy()
    speech(head,False)
    changed = (head.p != before_lips).any(1)
    lip_ring = np.unique(head.tri[changed[head.tri].any(1)])
    speech(mouth,True)
    stitch_lining(head,mouth)
    limit_strain(head,mouth)
    check_mouth(head,mouth)
    feet(skin)
    # Whole-island translations preserve normals. Write sparse POSITION
    # directly to avoid Blender splitting the original hair vertices.
    affected = np.concatenate([g[0] for g in groups])
    hair.base[affected] = hair.p[affected]/1000
    surfaces=[head,mouth,skin]
    for m in surfaces:
        m.stage()
    for obj in bpy.context.scene.objects:
        if obj.type=='ARMATURE':
            obj.select_set(True)
    with tempfile.TemporaryDirectory(dir=args.output.parent) as folder:
        path=Path(folder)/'morphs.glb'
        bpy.ops.export_scene.gltf(filepath=str(path.resolve()),use_selection=True, export_materials='NONE',
                                  export_attributes=True,export_animations=False,export_skins=True,
                                  export_morph=True,export_morph_normal=True,export_try_sparse_sk=False)
        exported=GLB(path)
    # Copy before appending because the base arrays are memory views.
    src.data=bytearray(src.data)
    for m in surfaces:
        mesh=next(v for v in exported.meshes if v['name']==m.mesh['name'])
        prim=mesh['primitives'][0]
        ids=exported.array(prim['attributes']['_VID']).ravel().astype(int)
        order=np.argsort(ids)
        assert np.array_equal(ids[order],np.arange(len(m.p)))
        if m is head:
            # Reuse the new basis normals only on faces touched by the lip correction.
            normals = src.array(m.prim['attributes']['NORMAL'])
            normals[lip_ring] = exported.array(prim['attributes']['NORMAL'])[order[lip_ring]]
            del normals  # Release the buffer view before appending sparse morphs.
        assert mesh['extras']['targetNames']==list(m.keys)
        m.mesh['extras']=mesh['extras']
        m.mesh['weights']=[0.0]*len(m.keys)
        m.prim['targets']=[]
        for d,target in zip(m.keys.values(),prim['targets']):
            assert np.allclose(exported.array(target['POSITION'])[order]*1000,d,atol=.001)
            m.prim['targets'].append({k:src.morph(exported.array(target[k])[order],k=='POSITION')
                                      for k in ('POSITION','NORMAL')})
    hair.mesh.setdefault('extras',{})['targetNames'] = list(hair.keys)
    hair.mesh['weights'] = [0.0]*len(hair.keys)
    hair.prim['targets'] = [dict(POSITION=src.morph(d/1000,True)) for d in hair.keys.values()]
    src.save(args.output)
    verify_filaments(args.output,hair,head,groups,spheres)
    print('bytes',args.output.stat().st_size)


if __name__=='__main__':
    main()
