#!/usr/bin/env python3
"""t144u：黏膜微细节贴图（assets/organs/mucosa_micro.png，128×128 RGBA8，两个方向都可无缝平铺）。
被 shaders/gut_mucosa.gdshaderinc 采样（一次 3 通道 + 一次 alpha），把原来逐像素算的绒毛哈希 / 圆丘数学换成一次贴图读取：
  R, G = 表面斜率（沿 u（绕圈）/ 沿 x（沿管）），编码 v = slope / 3 + 0.5，slope ∈ [-1.5, 1.5]，圆丘峰值斜率 ≈ 1（着色器乘 mucosa_micro：正 = 绒毛 / 凸起，负 = 凹坑（胃小凹））
  B    = 高度（0..1，圆丘中心最亮，用来给绒毛尖 / 根上色）
  A    = 黏液膜遮罩（平铺的 fbm 噪声，0..1；着色器用另一个缩放再采一次打破重复）
网格：8 × 8 个六角错位的格子（偶数行偏半格，行数偶数所以上下无缝），每格一个带抖动的圆丘。
用法：python3 tools/gen_mucosa_tex.py   （确定性；然后让 Godot 导入一次生成 .import 并一起提交）
"""
import numpy as np
from PIL import Image
from pathlib import Path

N = 128
CELLS = 8
RAD = 0.44          # 圆丘半径（格）
SEED = 7
OUT = Path(__file__).resolve().parent.parent / "assets" / "organs" / "mucosa_micro.png"


def dome_field():
    rng = np.random.default_rng(SEED)
    jit = (rng.random((CELLS, CELLS, 2)) - 0.5) * 0.30
    amp = 0.75 + 0.5 * rng.random((CELLS, CELLS))
    ys, xs = np.mgrid[0:N, 0:N]
    gx = (xs + 0.5) / N * CELLS
    gy = (ys + 0.5) / N * CELLS
    h = np.zeros((N, N))
    sx = np.zeros((N, N))
    sy = np.zeros((N, N))
    best = np.full((N, N), -1.0)
    row = np.floor(gy).astype(int)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            ci = np.floor(gy).astype(int) + dy            # 行
            off = 0.5 * (ci % 2)                           # 偶数行偏半格
            cj = np.floor(gx - off).astype(int) + dx       # 列
            cx = cj + 0.5 + off + jit[ci % CELLS, cj % CELLS, 0]
            cy = ci + 0.5 + jit[ci % CELLS, cj % CELLS, 1]
            ddx = gx - cx
            ddy = gy - cy
            # 环绕的最近像像
            ddx -= CELLS * np.round(ddx / CELLS)
            ddy -= CELLS * np.round(ddy / CELLS)
            r2 = (ddx ** 2 + ddy ** 2) / (RAD * RAD)
            a = amp[ci % CELLS, cj % CELLS]
            d = np.clip(1.0 - r2, 0.0, None)
            hh = a * d ** 1.2
            # d/dgx 的解析斜率
            g = a * 1.2 * np.where(d > 0, d ** 0.2, 0.0) * (-2.0 / (RAD * RAD))
            take = hh > best
            best = np.where(take, hh, best)
            h = np.where(take, hh, h)
            sx = np.where(take, g * ddx, sx)
            sy = np.where(take, g * ddy, sy)
    return h, sx, sy


def periodic_noise(seed, cells, octaves=4):
    rng = np.random.default_rng(seed)
    out = np.zeros((N, N))
    amp = 1.0
    tot = 0.0
    ys, xs = np.mgrid[0:N, 0:N]
    for o in range(octaves):
        c = cells * (2 ** o)
        grid = rng.random((c, c))
        fx = xs / N * c
        fy = ys / N * c
        x0 = np.floor(fx).astype(int)
        y0 = np.floor(fy).astype(int)
        tx = fx - x0
        ty = fy - y0
        tx = tx * tx * (3 - 2 * tx)
        ty = ty * ty * (3 - 2 * ty)
        v00 = grid[y0 % c, x0 % c]
        v10 = grid[y0 % c, (x0 + 1) % c]
        v01 = grid[(y0 + 1) % c, x0 % c]
        v11 = grid[(y0 + 1) % c, (x0 + 1) % c]
        v = (v00 * (1 - tx) + v10 * tx) * (1 - ty) + (v01 * (1 - tx) + v11 * tx) * ty
        out += amp * v
        tot += amp
        amp *= 0.5
    return out / tot


def main():
    h, sx, sy = dome_field()
    k = max(np.abs(sx).max(), np.abs(sy).max())
    sx = sx / k          # 峰值斜率 = 1
    sy = sy / k
    n = periodic_noise(SEED + 1, 3)
    n = (n - n.min()) / (n.max() - n.min())
    n = np.clip((n - 0.5) * 2.2 + 0.5, 0.0, 1.0)      # 提对比：大片「厚膜」+ 稀疏「薄处」
    rgba = np.zeros((N, N, 4), np.uint8)
    rgba[..., 0] = np.clip((sx / 3.0 + 0.5) * 255.0 + 0.5, 0, 255)
    rgba[..., 1] = np.clip((sy / 3.0 + 0.5) * 255.0 + 0.5, 0, 255)
    rgba[..., 2] = np.clip(h / h.max() * 255.0 + 0.5, 0, 255)
    rgba[..., 3] = np.clip(n * 255.0 + 0.5, 0, 255)
    Image.fromarray(rgba, "RGBA").save(OUT, optimize=True)
    print("wrote", OUT, "slope range", sx.min(), sx.max(), sy.min(), sy.max())


if __name__ == "__main__":
    main()
