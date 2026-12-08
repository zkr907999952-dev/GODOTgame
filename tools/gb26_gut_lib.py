#!/usr/bin/env python3
"""GB-26：肠道几何工具（焊接拓扑、测地 along、中心线）。"""
import heapq
import numpy as np

ANUS = np.array([0.0005, 0.9045, -0.002])


def weld(pos, q=0.0002):
    k = np.round(pos / q).astype(np.int64)
    _, wid = np.unique(k, axis=0, return_inverse=True)
    wid = wid.ravel()
    n = wid.max() + 1
    wp = np.zeros((n, 3)); cnt = np.zeros(n)
    np.add.at(wp, wid, pos); np.add.at(cnt, wid, 1)
    return wid, wp / cnt[:, None]


def topo(F, n):
    F = F[(F[:, 0] != F[:, 1]) & (F[:, 1] != F[:, 2]) & (F[:, 0] != F[:, 2])]
    e = np.sort(np.concatenate([F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]), 1)
    u, c = np.unique(e, axis=0, return_counts=True)
    par = np.arange(n)
    def fd(x):
        r = x
        while par[r] != r:
            r = par[r]
        while par[x] != r:
            par[x], x = r, par[x]
        return r
    for x, y in u:
        rx, ry = fd(x), fd(y)
        if rx != ry:
            par[rx] = ry
    roots = np.array([fd(x) for x in range(n)])
    return F, u, c, roots


def dijkstra(adj, srcs, n):
    dist = np.full(n, 1e12)
    h = []
    for s in srcs:
        dist[s] = 0.0; h.append((0.0, s))
    heapq.heapify(h)
    while h:
        d, v = heapq.heappop(h)
        if d > dist[v]:
            continue
        for u, w in adj[v]:
            nd = d + w
            if nd < dist[u]:
                dist[u] = nd; heapq.heappush(h, (nd, u))
    return dist


def adjacency(u, P, n):
    adj = [[] for _ in range(n)]
    w = np.linalg.norm(P[u[:, 0]] - P[u[:, 1]], axis=1)
    for (a, b), ww in zip(u.tolist(), w.tolist()):
        adj[a].append((b, ww)); adj[b].append((a, ww))
    return adj


def centerline(P, dist, verts, step=0.004):
    """测地距离分箱求环心。返回 (s 测地值, 中心点, 环半径中位数)。"""
    d = dist[verts]
    L = d.max()
    nb = max(8, int(L / step))
    b = np.clip((d / L * nb).astype(int), 0, nb - 1)
    C = []; S = []; R = []
    for k in range(nb):
        m = verts[b == k]
        if len(m) < 4:
            continue
        c = P[m].mean(0)
        C.append(c); S.append(dist[m].mean()); R.append(np.median(np.linalg.norm(P[m] - c, axis=1)))
    return np.array(S), np.array(C), np.array(R)
