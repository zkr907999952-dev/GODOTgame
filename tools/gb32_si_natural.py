#!/usr/bin/env python3
"""GB-32.3 / t145u：真实模式小肠自然密铺（不用格点路径）。

做法（类物理绳索压实）：
1. 粗控制链（节距 H=12 mm，相邻转角 <= 52°）在放大 1.5 倍的腹腔里做自回避随机游走：
   跟随肠系膜根（十二指肠空肠曲 左上 -> 回盲部 右下，向前拱，扇形悬挂），
   空肠段随机扰动偏水平、回肠段偏竖直。
2. 把整个环境（大肠 / 盆腔器官 / 腹壁盒 / 十二指肠）从 1.5 倍缩回 1.0，控制链做 PBD：
   不可伸长、弯曲（隔点距离下限）、自碰（2R+间隙）、大肠 / 器官 / 腹壁、轻微重力 + 前倾，
   绳不会穿过自己，最后外轮廓贴着大肠框和腹壁。
3. 控制链 -> 均匀三次 B 样条（G2 连续，弯半径约 H/θ >= 10 mm），3 mm 重采样；接十二指肠（G1）与回盲部桥接；
   clearance_radius 在挤处局部收细，保证管壁不互穿、管半径 <= 0.95 x 弯半径。
只替换 Tunntarm 网格与 gut_route 里的 small_intestine 节点（食管 / 胃 / 大肠不动）。
用法：python3 tools/gb32_si_natural.py   （默认读 0.4.60 资源备份 GB323_SRC_PACK / GB323_SRC_ROUTE，若不存在读仓库当前资源）
"""

import sys, os, time, json
from pathlib import Path
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parent))
import gb26_rebuild_guts as g
from gb25_pack import load_pack, write_pack

_BAK = Path("/workspace/notes/wip/organs_mesh.pre_gb323.bin")
_BAKR = Path("/workspace/notes/wip/gut_route.pre_gb323.json")
_R0 = Path(__file__).resolve().parents[1]
SRC_PACK = os.environ.get("GB323_SRC_PACK", str(_BAK if _BAK.exists() else _R0 / "assets/organs/organs_mesh.bin"))
SRC_ROUTE = os.environ.get("GB323_SRC_ROUTE", str(_BAKR if _BAKR.exists() else _R0 / "assets/organs/gut_route.json"))

R, GAP, STEP = g.SI_R, g.SI_GAP, g.SPACING
H = float(os.environ.get("H", "0.012"))
THMAX = np.deg2rad(float(os.environ.get("TH", "52")))
DUO = np.array([[-0.006,1.172,0.074],[-0.022,1.170,0.064],[-0.036,1.160,0.052],[-0.042,1.140,0.047],[-0.042,1.110,0.046],[-0.038,1.083,0.045],[-0.024,1.068,0.045],[-0.004,1.066,0.045],[0.012,1.074,0.046],[0.020,1.092,0.047],[0.024,1.110,0.052]])
IC = np.array([-0.030, 0.992, 0.074])
LO = np.array([-0.082, 0.975, 0.034]); HI = np.array([0.066, 1.19, 0.0993])
CTR = 0.5*(LO+HI); NEED = 2*R+GAP

def arc_len(P): return float(np.linalg.norm(np.diff(P,axis=0),axis=1).sum())
def bend_radii(C):
    a,b,c=C[:-2],C[1:-1],C[2:]
    ab=np.linalg.norm(b-a,axis=1); bc=np.linalg.norm(c-b,axis=1); ca=np.linalg.norm(a-c,axis=1)
    ar=np.linalg.norm(np.cross(b-a,c-a),axis=1)
    return np.where(ar<1e-14,1e3,ab*bc*ca/np.maximum(2*ar,1e-14))
def self_sep(C, gap_arc=0.04):
    s=np.concatenate([[0],np.cumsum(np.linalg.norm(np.diff(C,axis=0),axis=1))])
    D=np.linalg.norm(C[:,None]-C[None],axis=2)
    return float(np.where(np.abs(s[:,None]-s[None])>gap_arc,D,9).min())
def root_curve(n=60):
    t=np.linspace(0,1,n)[:,None]; a,b=DUO[-1],IC
    mid=0.5*(a+b)+np.array([0.004,-0.010,0.020])
    return (1-t)**2*a+2*(1-t)*t*mid+t**2*b

def bspline(P, per=12):
    # uniform cubic B-spline, clamped by tripling ends
    Q=np.vstack([P[0],P[0],P,P[-1],P[-1]])
    out=[]
    for i in range(len(Q)-3):
        p0,p1,p2,p3=Q[i:i+4]
        for t in np.linspace(0,1,per,endpoint=False):
            t2,t3=t*t,t*t*t
            out.append(((1-t)**3*p0+(3*t3-6*t2+4)*p1+(-3*t3+3*t2+3*t+1)*p2+t3*p3)/6)
    out.append(P[-1]); return np.array(out)

def scale(X,s): return CTR+(X-CTR)*s

def setup():
    raw,he,ms=load_pack(SRC_PACK)
    Cc,Rc=g.colon_centerline(ms)
    obst=np.concatenate([m["pos"][::3] for m in ms if m["group"]!=0]).astype(float)
    ob=obst[::max(1,len(obst)//1500)]
    d=g.catmull(DUO,10); d,_=g.resample(d,np.full(len(d),R),STEP)
    return Cc,Rc,ob,d

def saw(rng, Lc, Cc, Rc, ob, duo, s0):
    Ccs,obs,duos=scale(Cc,s0),scale(ob,s0),scale(duo,s0); Rcs=Rc*s0
    lo,hi=scale(LO,s0),scale(HI,s0); root=scale(root_curve(80),s0)
    t=duos[-1]-duos[-4]; t/=np.linalg.norm(t)
    pts=[duos[-1].copy(), duos[-1]+t*H]
    n=int(Lc/H); fails=0
    while len(pts)-1<n and fails<5000:
        k=len(pts)-1; ph=k/n
        P=np.asarray(pts); t=P[-1]-P[-2]; t/=np.linalg.norm(t)
        tgt=root[int(ph*(len(root)-1))]+np.array([0,-0.012,0.022])*s0
        best=None;bs=-1e9
        for a in range(30):
            kick=rng.normal(size=3)*np.array([1.1-0.8*ph,0.25+1.2*ph,0.7])
            des=t+0.9*kick+(tgt-P[-1])*3.0; des/=np.linalg.norm(des)
            ang=np.arccos(np.clip(np.dot(t,des),-1,1))
            if ang>THMAX*0.8:
                ax=np.cross(t,des); ax/=np.linalg.norm(ax)+1e-12
                th=THMAX*0.8; des=t*np.cos(th)+np.cross(ax,t)*np.sin(th)
            q=P[-1]+des*H
            if np.any(q<lo+R) or np.any(q>hi-R): continue
            old=P[:-3]
            cl=np.linalg.norm(old-q,axis=1).min() if len(old) else 1
            cd=np.linalg.norm(duos[:-12]-q,axis=1).min()
            if min(cl,cd)<NEED*1.02: continue
            cc=(np.linalg.norm(Ccs-q,axis=1)-Rcs).min()
            if cc<R+GAP: continue
            if np.linalg.norm(obs-q,axis=1).min()<R+0.003: continue
            sc=min(cl,0.04)*8+min(cc,0.03)*4-np.linalg.norm(tgt-q)*3+rng.normal()*0.03
            if sc>bs: bs=sc;best=q
        if best is None:
            fails+=1
            b=min(3,len(pts)-2)
            if b>0: del pts[-b:]
            continue
        pts.append(best)
    return np.asarray(pts), len(pts)-1>=n

def compact(Pc, Cc, Rc, ob, duo, s0, iters=6000):
    C=Pc.copy(); n=len(C)
    # append IC as last fixed
    C=np.vstack([C, scale(IC,s0)[None]]); n=len(C)
    fixed=np.zeros(n,bool); fixed[:2]=True; fixed[-1]=True
    inv=(~fixed).astype(float)[:,None]; idx=np.arange(n)
    far=np.abs(idx[:,None]-idx[None])>=3
    dmin2=2*H*np.cos(THMAX/2)
    tdir=duo[-1]-duo[-4]; tdir/=np.linalg.norm(tdir)
    sh=int(iters*0.6)
    for it in range(iters):
        s=s0+(1-s0)*min(1,it/sh)
        Ccs,obs,duos=scale(Cc,s),scale(ob,s),scale(duo,s); Rcs=Rc*s
        lo,hi=scale(LO,s),scale(HI,s)
        C[0]=duos[-1]; C[1]=duos[-1]+tdir*H; C[-1]=scale(IC,s)
        D=C[:,None]-C[None]; dd=np.sqrt((D**2).sum(-1))+np.eye(n)
        ii,jj=np.nonzero(np.triu(far&(dd<NEED),1))
        if len(ii):
            dv=D[ii,jj]/dd[ii,jj][:,None]; pen=(NEED-dd[ii,jj])[:,None]*0.5
            wi=inv[ii]; wj=inv[jj]; tot=np.maximum(wi+wj,1e-9)
            np.add.at(C,ii,dv*pen*wi/tot); np.add.at(C,jj,-dv*pen*wj/tot)
        # duodenum as obstacle
        Dd=C[:,None]-duos[None,:-12]; ddd=np.sqrt((Dd**2).sum(-1)); jd=ddd.argmin(1); dmd=ddd[idx,jd]
        b=np.nonzero((dmd<NEED)&~fixed&(idx>3))[0]
        if len(b): C[b]+=Dd[b,jd[b]]/dmd[b][:,None]*(NEED-dmd[b])[:,None]
        Dc=C[:,None]-Ccs[None]; dc=np.sqrt((Dc**2).sum(-1))-Rcs[None]
        j=dc.argmin(1); dm=dc[idx,j]; b=np.nonzero((dm<R+GAP)&~fixed&(idx<n-4))[0]
        if len(b):
            dv=Dc[b,j[b]]; dv/=np.linalg.norm(dv,axis=1,keepdims=True); C[b]+=dv*(R+GAP-dm[b])[:,None]
        Do=C[:,None]-obs[None]; do=np.sqrt((Do**2).sum(-1)); jo=do.argmin(1); dmo=do[idx,jo]
        b=np.nonzero((dmo<R+0.0025)&~fixed)[0]
        if len(b): C[b]+=Do[b,jo[b]]/dmo[b][:,None]*(R+0.0025-dmo[b])[:,None]
        C=np.where(fixed[:,None],C,np.clip(C,lo+R,hi-R))
        if it<iters*0.9: C+=inv*np.array([0,-1.0,0.6])*2e-5
        for _ in range(3):
            a=C[:-2]; c=C[2:]; e=c-a; el=np.linalg.norm(e,axis=1); bad=el<dmin2
            if bad.any():
                corr=(e/np.maximum(el,1e-9)[:,None])*((dmin2-el)*0.5*bad)[:,None]
                wa=inv[:-2]; wc=inv[2:]; tot=np.maximum(wa+wc,1e-9)
                C[:-2]-=corr*wa/tot*2; C[2:]+=corr*wc/tot*2
            e=C[1:]-C[:-1]; el=np.linalg.norm(e,axis=1)
            # last edge to IC may be free length
            tgt=np.full(len(el),H); tgt[-1]=np.clip(el[-1],H*0.5,H)
            corr=e/np.maximum(el,1e-9)[:,None]*(el-tgt)[:,None]*0.5
            wa=inv[:-1]; wb=inv[1:]; tot=np.maximum(wa+wb,1e-9)
            C[:-1]+=corr*wa/tot*2; C[1:]-=corr*wb/tot*2
    return C

def finalize(Cctl, duo, Cc, Rc):
    sp=bspline(Cctl, per=16)
    full=np.vstack([duo[:-1], sp])
    full,_=g.resample(full,np.full(len(full),R),STEP)
    return full

def report(full, nd, Cc, Rc, tag):
    br=bend_radii(full); cm=float((np.linalg.norm(full[:-14,None]-Cc[None],axis=2)-Rc[None]).min())
    rr=clearance_radius(full,np.full(len(full),R),Cc,Rc)
    s=f"[{tag}] L={arc_len(full):.3f} n={len(full)} bend_min={br.min()*1000:.1f} p1={np.percentile(br,1)*1000:.1f} self={self_sep(full)*1000:.1f}(need {NEED*1000:.1f}) colon={cm*1000:.1f}"
    if rr is not None: s+=f" r_min={rr.min()*1000:.1f} r_p5={np.percentile(rr,5)*1000:.1f} r_med={np.median(rr)*1000:.1f}"
    print(s, flush=True)



def clearance_radius(C, Rr, other, other_r, gap=0.025):
    """同 gb27：半径 <= 与非相邻肠袢距离的一半 - 半个间隙，<= 0.95 x 弯半径，<= 与大肠距离 - 半个间隙。"""
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    D_ = np.linalg.norm(C[:, None, :] - C[None, :, :], axis=2)
    D_[np.abs(s[:, None] - s[None, :]) <= gap] = 9.0
    lim = 0.5 * D_.min(1) - GAP * 0.5
    for k in (1, 2, 3, 5):
        a = C[:-2 * k]; b = C[k:-k]; c = C[2 * k:]
        ab = np.linalg.norm(b - a, axis=1); bc = np.linalg.norm(c - b, axis=1); ca = np.linalg.norm(a - c, axis=1)
        area2 = np.linalg.norm(np.cross(b - a, c - a), axis=1)
        rc = ab * bc * ca / np.maximum(2 * area2, 1e-12)
        lim[k:-k] = np.minimum(lim[k:-k], 0.95 * rc)
    dco = np.linalg.norm(C[:, None, :] - other[None, :, :], axis=2) - other_r[None, :]
    lim_c = dco.min(1) - GAP * 0.5
    lim_c[s > s[-1] - 0.04] = 1.0
    out = np.clip(np.minimum(Rr, np.minimum(lim, lim_c)), 0.003, g.SI_R_MAX)
    for _ in range(6):
        sm = out.copy(); sm[1:-1] = 0.25 * out[:-2] + 0.5 * out[1:-1] + 0.25 * out[2:]
        out = np.minimum(out, sm) * 0.5 + sm * 0.5
        out = np.minimum(out, np.maximum(np.minimum(lim, lim_c), 0.003))
    return out


SEED = int(os.environ.get("GB323_SEED", "22"))
LC = 1.26
S0 = 1.5
ITERS = 6000
ROOT = Path(__file__).resolve().parents[1]


def si_names(C, s, i_ic, nd):
    def near(p): return int(np.argmin(np.linalg.norm(C[:nd + 5] - p, axis=1)))
    i_d, i_h, i_a = near(DUO[2]), near(DUO[5]), near(DUO[8])
    i_dj = nd - 1
    i_j = int(np.searchsorted(s, s[i_dj] + 0.4 * (s[i_ic] - s[i_dj])))
    out = []
    for i in range(len(C)):
        if i >= i_ic: out.append("ileocecal")
        elif i >= i_j: out.append("ileum")
        elif i >= i_dj: out.append("jejunum")
        elif i >= i_a: out.append("duodenum_ascending")
        elif i >= i_h: out.append("duodenum_horizontal")
        elif i >= i_d: out.append("duodenum_descending")
        else: out.append("duodenum_bulb")
    return out


def main():
    pack_out = ROOT / "assets/organs/organs_mesh.bin"
    route_out = ROOT / "assets/organs/gut_route.json"
    src_route = Path(SRC_ROUTE)
    Cc, Rc, ob, duo = setup()
    rng = np.random.default_rng(SEED)
    Pc, ok = saw(rng, LC, Cc, Rc, ob, duo, S0)
    print("saw", ok, len(Pc), flush=True)
    Cctl = compact(Pc, Cc, Rc, ob, duo, S0, ITERS)
    C = finalize(Cctl, duo, Cc, Rc)
    nd = len(duo) - 1
    report(C, nd, Cc, Rc, "chain")
    raw, he, ms = load_pack(SRC_PACK)
    assert ms[13]["name"].startswith("Tunntarm")
    sc = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Cc, axis=0), axis=1))])
    cand = np.where((sc > 0.025) & (sc < 0.12))[0]
    j_ic = int(cand[np.argmin(np.linalg.norm(Cc[cand] - C[-1], axis=1))])
    tip = C[-1] - C[-4]; tip /= np.linalg.norm(tip) + 1e-9
    bridge = g.catmull(np.vstack([C[-7], C[-1], C[-1] + tip * 0.008, Cc[j_ic]]), 16)[16:]
    Cs2, Rs2 = g.resample(np.vstack([C[:-1], bridge]), np.concatenate([np.full(len(C) - 1, R), np.full(len(bridge), R * 1.1)]), STEP)
    jn = int(np.argmin(np.linalg.norm(Cs2 - C[-1], axis=1)))
    a0, a1 = max(1, jn - 12), min(len(Cs2) - 2, jn + 12)
    for _ in range(25):
        Cs2[a0:a1] = 0.5 * Cs2[a0:a1] + 0.25 * (Cs2[a0 - 1:a1 - 1] + Cs2[a0 + 1:a1 + 1])
    Rs2 = clearance_radius(Cs2, np.full(len(Cs2), R), Cc, Rc)
    L2 = arc_len(Cs2); br2 = bend_radii(Cs2)
    print(f"final L={L2:.3f} bend_min={br2.min()*1000:.1f}mm r_min={Rs2.min()*1000:.1f} r_med={np.median(Rs2)*1000:.1f}", flush=True)
    assert L2 >= 1.35, L2
    ref_s, ref_sb, ref_sw = ms[13]["pos"], ms[13]["bone"], ms[13]["wt"]
    spos, sctr, suv, ssv, sidx, stv = g.tube(Cs2, Rs2, g.SI_SIDES, haustra=0.0, cap_start=True, uv_rep=0.04)
    Ls = float(ssv.max())
    g.fill_mesh(ms[13], spos, sctr, suv, ssv / Ls, sidx, ref_s, ref_sb, ref_sw, stv)
    write_pack(raw, he, ms, pack_out)
    s_si = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Cs2, axis=0), axis=1))])
    i_ic = int(np.argmin(np.abs(s_si - (s_si[-1] - arc_len(bridge)))))
    jdj = int(np.argmin(np.linalg.norm(Cs2[:len(duo) + 10] - DUO[-1], axis=1))) + 1
    names = si_names(Cs2, s_si, i_ic, jdj)
    nn = g.nearest(ref_s, Cs2)
    si_nodes = [{"p": p.round(5).tolist(), "a": round(float(s_si[i] / Ls), 5), "m": "small_intestine",
                 "seg": names[i], "r": round(float(Rs2[i]), 4),
                 "b": ref_sb[nn[i]].tolist(), "w": np.round(ref_sw[nn[i]], 4).tolist()} for i, p in enumerate(Cs2)]
    old = json.loads(src_route.read_text())
    out, done = [], False
    for n in old["nodes"]:
        if n.get("m") == "small_intestine":
            if not done:
                out.extend(si_nodes); done = True
            continue
        out.append(n)
    old["nodes"] = out
    old["si_len"] = Ls
    old["note"] = "GB-32.3 natural SI packing (rope compaction + B-spline, no lattice); upper GI / colon unchanged"
    route_out.write_text(json.dumps(old, separators=(",", ":")))
    print("DONE si_nodes", len(si_nodes), "si_len", round(Ls, 3), flush=True)


if __name__ == "__main__":
    main()
