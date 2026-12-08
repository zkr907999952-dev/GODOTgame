#!/usr/bin/env python3
"""GB-29：胃 / 食管的无缝平铺贴图（程序化自制，无外部素材）。浆膜粉 + 细小血管 + 轻微斑驳；法线由高度场求得。"""
import numpy as np
from PIL import Image

N = 256
rng = np.random.default_rng(29)


def noise(scale, seed):
    r = np.random.default_rng(seed)
    f = np.fft.fftfreq(N)[:, None] ** 2 + np.fft.fftfreq(N)[None, :] ** 2
    amp = np.exp(-f * (N / scale) ** 2)
    ph = np.fft.ifft2(np.fft.fft2(r.normal(size=(N, N))) * amp).real
    return (ph - ph.mean()) / (ph.std() + 1e-9)


def ridges(scale, seed):
    n = noise(scale, seed)
    return np.clip(1.0 - np.abs(n) * 3.2, 0, 1) ** 3


def make(name, base, vessel_col, vessel_k, mott_k, bump_k):
    h = 0.6 * noise(6, 1) + 0.3 * noise(18, 2) + 0.1 * noise(48, 3)
    v = np.maximum(ridges(4, 11), ridges(9, 12) * 0.5) ** 1.5 * vessel_k
    m = noise(10, 21) * mott_k
    col = np.array(base, float)[None, None, :] * (1.0 + 0.06 * m[..., None])
    col = col * (1 - v[..., None]) + np.array(vessel_col, float)[None, None, :] * v[..., None]
    img = np.clip(col * 255, 0, 255).astype(np.uint8)
    Image.fromarray(img, 'RGB').save('assets/organs/%s_tile_albedo.png' % name)
    hh = h * bump_k + v * 0.6
    gx = (np.roll(hh, -1, 1) - np.roll(hh, 1, 1)) * 0.5
    gy = (np.roll(hh, -1, 0) - np.roll(hh, 1, 0)) * 0.5
    nrm = np.stack([-gx, -gy, np.ones_like(hh)], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    Image.fromarray(((nrm * 0.5 + 0.5) * 255).astype(np.uint8), 'RGB').save('assets/organs/%s_tile_normal.png' % name)


# 胃浆膜：淡粉肉色，胃网膜血管偏暗红
make('stomach', (0.96, 0.64, 0.58), (0.76, 0.28, 0.30), 0.30, 0.45, 0.30)
# 食管外膜：略偏米粉、纵行肌纹不明显
make('esophagus', (0.94, 0.62, 0.57), (0.78, 0.36, 0.36), 0.15, 0.40, 0.22)
