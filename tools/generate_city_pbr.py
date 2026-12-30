"""Rebuild the shared linear-data tiles with Python 3, NumPy and Pillow."""
from pathlib import Path

import numpy as np
from PIL import Image

OUT = Path(__file__).resolve().parents[1] / "assets/maps/pbr"
SIZE = 256
rng = np.random.default_rng(643)
y, x = np.indices((SIZE, SIZE))
fy, fx = np.meshgrid(np.fft.fftfreq(SIZE), np.fft.fftfreq(SIZE), indexing="ij")


def noise(width=0, height=None):
    """Periodic Gaussian-filtered noise, with independent axis lengths."""
    if height is None:
        height = width
    spectrum = np.fft.fft2(rng.standard_normal(x.shape))
    window = np.exp(-2 * np.pi**2 * ((fx * width)**2 + (fy * height)**2))
    field = np.fft.ifft2(spectrum * window).real
    return field / field.std()


def tile(name, relief, strength, low, high):
    # Wrapped central differences, positive green points towards decreasing V.
    dx, dy = np.gradient(np.pad(relief, 1, mode="wrap"), axis=(1, 0))
    slope = np.stack((-dx, dy), axis=-1)[1:-1, 1:-1]
    slope *= .90 * strength / slope.std()
    normal = np.dstack((slope, np.ones_like(x)))
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    # Quantize slopes to keep the whole library below 700 KB.
    rgb = np.minimum(255, 4 * np.rint(32 + 32 * normal))
    # Keep roughness correlated with relief but break up uniform highlights.
    mask = np.tanh(.72 * (relief - relief.mean()) / relief.std() + .14 * noise(1.6))
    levels = np.rint((mask + 1) * 5) / 10
    a, b = np.ceil(low * 255), np.floor(high * 255)
    rough = np.rint(a + levels * (b - a))
    for suffix, data in (("normal", rgb), ("roughness", rough)):
        Image.fromarray(data.astype("uint8")).save(OUT / f"{name}_{suffix}.png", optimize=True)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    clumps = noise(6)
    blades = noise(.5, 2) * (1 + .35 * clumps) + .55 * noise(2, .6)
    tile("grass", blades + clumps, .21, .88, .98)
    dunes = noise(9) + .48 * noise(3)
    tile("sand", dunes + .16 * noise(.7), .085, .82, .95)
    seams = np.exp(-120 * noise(20)**2)
    tile("asphalt", noise(.7) + .65 * noise() - 1.8 * seams, .15, .72, .90)
    joints = np.minimum(x % 64, y % 64) == 0
    pores = np.maximum(noise(.5) - 1.25, 0)
    tile("concrete", .4 * noise(2) - pores - .55 * joints, .075, .75, .92)
    mortar = (y % 32 < 2) | ((x + 32 * (y // 32)) % 64 < 2)
    tile("facade", .25 * noise(1) + .2 * noise(7) - mortar, .105, .55, .85)
    tile("metal", noise(4, .8) + .3 * noise(2), .055, .35, .65)
    tile("wet", noise(12) + .09 * noise(2), .035, .19, .39)
    tile("frost", noise(4) + .42 * noise(1), .11, .89, .99)


if __name__ == "__main__":
    main()
