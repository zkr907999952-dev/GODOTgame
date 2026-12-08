"""0.4.66（t164u）：胃放低到横结肠正上方。
胃体下缘（脾曲侧）本来就离横结肠只剩几毫米，整体平移最多降 3 mm；所以绕胃体下缘附近的 z 轴
把胃刚性转 PHI（胃窦 / 幽门一侧往下），再整体下移 DROP：幽门降约 10 mm，贲门降约 6.5 mm，
胃体下缘基本不动、与大肠保持 ≥1.5 mm。刚体变换，法线 / 切线同样旋转，网格不变形。
食管：y < 1.25 的腹段跟胃一起变换，y 1.25→1.33 平滑过渡到原位（胸段略弯），口腔/咽不动。
用法: python3 tools/gb36_lower_stomach.py SRC_PACK SRC_ROUTE OUT_PACK OUT_ROUTE
"""
import sys, json
from pathlib import Path
import numpy as np
sys.path.insert(0, str(Path(__file__).resolve().parent))
from gb25_pack import load_pack, write_pack

PIVOT = np.array([0.052, 1.170, 0.0])
PHI = 0.12
DROP = 0.003
Y_FULL, Y_ZERO = 1.25, 1.33


def weight(y):
    t = np.clip((np.asarray(y, dtype=float) - Y_FULL) / (Y_ZERO - Y_FULL), 0.0, 1.0)
    return 1.0 - t * t * (3 - 2 * t)


def _rot(V, ang):
    c, s = np.cos(ang), np.sin(ang)
    return np.stack([V[:, 0] * c - V[:, 1] * s, V[:, 0] * s + V[:, 1] * c, V[:, 2]], 1)


def transform(P):
    P = np.asarray(P, dtype=float)
    w = weight(P[:, 1])
    ang = PHI * w
    Q = _rot(P - PIVOT, ang) + PIVOT
    Q[:, 1] -= DROP * w
    return Q, ang


def main(src_pack, src_route, out_pack, out_route):
    raw, he, ms = load_pack(src_pack)
    for m in ms:
        if m["name"] in ("Esophagus", "Stomach"):
            Q, ang = transform(m["pos"])
            n = _rot(m["nrm"].astype(float), ang)
            t = m["tan"].astype(float)
            t[:, :3] = _rot(t[:, :3], ang)
            m["pos"] = Q.astype(np.float32)
            m["nrm"] = (n / np.linalg.norm(n, axis=1, keepdims=True)).astype(np.float32)
            m["tan"] = t.astype(np.float32)
            m["dirty"] = True
    write_pack(raw, he, ms, out_pack)
    d = json.loads(Path(src_route).read_text())
    for nd in d["nodes"]:
        if nd.get("m") in ("esophagus", "stomach"):
            q, _ = transform(np.array([nd["p"]]))
            nd["p"] = [round(float(x), 5) for x in q[0]]
    Path(out_route).write_text(json.dumps(d, ensure_ascii=False, separators=(",", ":")))
    py = [nd["p"] for nd in d["nodes"] if nd.get("m") == "stomach"][-1]
    print("stomach rotated %.3f rad + drop %.1f mm; pylorus node now" % (PHI, DROP * 1000), py)


if __name__ == "__main__":
    main(*sys.argv[1:5])
