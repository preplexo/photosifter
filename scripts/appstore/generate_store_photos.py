"""Draws the artwork used as the photo library in the App Store screenshots.

Usage: uv run --with numpy --with pillow scripts/appstore/generate_store_photos.py <output-dir>
"""

import sys
from datetime import datetime, timedelta
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

WIDTH, HEIGHT = 1536, 2048
EXIF_IFD = 0x8769
DATE_TIME = 0x0132
DATE_ORIGINAL = 0x9003
DATE_DIGITIZED = 0x9004


def gradient(stops):
    ys = np.linspace(0, 1, HEIGHT)
    points = [s[0] for s in stops]
    channels = [np.interp(ys, points, [s[1][c] for s in stops]) for c in range(3)]
    return np.repeat(np.stack(channels, axis=1)[:, None, :], WIDTH, axis=1)


def glow(img, cx, cy, radius, color, strength):
    yy, xx = np.mgrid[0:HEIGHT, 0:WIDTH]
    d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
    a = np.exp(-((d / radius) ** 2)) * strength
    return img + (np.array(color) - img) * a[..., None]


def disc(img, cx, cy, radius, color):
    yy, xx = np.mgrid[0:HEIGHT, 0:WIDTH]
    a = np.clip(radius - np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2), 0, 1.5) / 1.5
    return img + (np.array(color) - img) * a[..., None]


def ridge(seed, base, amp, rough, shift, octaves=6):
    r = np.random.default_rng(seed)
    xs = np.arange(WIDTH) + shift
    y = np.zeros(WIDTH)
    for o in range(octaves):
        f = rough * 2**o
        y += np.sin(xs / WIDTH * f * 2 * np.pi + r.uniform(0, 6.28)) * amp / 1.9**o * r.uniform(0.6, 1)
    return base + y


def layer(img, line, top, bottom, depth=500):
    yy = np.arange(HEIGHT)[:, None]
    a = np.clip(yy - line[None, :], 0, 1.5) / 1.5
    t = np.clip((yy - line[None, :]) / depth, 0, 1)[..., None]
    c = np.array(top) * (1 - t) + np.array(bottom) * t
    return img + (c - img) * a[..., None]


def mountains(v):
    s = v * 26
    img = gradient([(0, (38, 44, 96)), (0.3, (150, 84, 134)), (0.52, (255, 158, 104)), (0.65, (255, 214, 150)), (1, (255, 214, 150))])
    img = glow(img, 980 - s, 1090, 520, (255, 236, 180), 0.9)
    img = disc(img, 980 - s, 1090, 84, (255, 250, 226))
    for i, (b, a, top, bot) in enumerate([
        (1130, 120, (196, 120, 138), (232, 160, 140)),
        (1290, 130, (134, 78, 122), (190, 110, 128)),
        (1480, 120, (76, 50, 98), (120, 70, 108)),
        (1690, 90, (30, 26, 58), (12, 12, 30)),
    ]):
        img = layer(img, ridge(11 + i, b, a, 0.9 + i * 0.35, s * (1 + i)), top, bot)
    return img


def water(img, horizon, cx, top, bottom, shine, seed, width=170):
    yy, xx = np.mgrid[0:HEIGHT, 0:WIDTH]
    t = np.clip((yy - horizon) / (HEIGHT - horizon), 0, 1)
    sea = np.array(top) * (1 - t[..., None]) + np.array(bottom) * t[..., None]
    freq = 26 / (0.06 + t)
    r = np.random.default_rng(seed)
    wave = np.sin(yy / HEIGHT * freq * 6 + np.sin(xx / 90 + r.uniform(0, 6)) * 1.4 + np.sin(xx / 37) * 0.7)
    spread = width * (0.35 + 1.7 * t)
    path = np.exp(-(((xx - cx) / spread) ** 2)) * np.clip(wave * 0.6 + 0.45, 0, 1)
    sea = sea * (1 + 0.06 * wave[..., None])
    sea = sea + (np.array(shine) - sea) * (path * 0.85)[..., None]
    return np.where((yy >= horizon)[..., None], sea, img)


def beach(v):
    s = v * 30
    img = gradient([(0, (28, 92, 150)), (0.28, (92, 160, 190)), (0.46, (255, 196, 150)), (0.52, (255, 146, 104)), (1, (255, 146, 104))])
    img = glow(img, 700 + s, 960, 440, (255, 240, 190), 0.95)
    img = disc(img, 700 + s, 960, 96, (255, 252, 232))
    img = water(img, 1050, 700 + s, (214, 132, 112), (18, 70, 108), (255, 236, 190), 3)
    line = ridge(5, 1790, 40, 0.5, s * 2, 4)
    img = layer(img, line - 26, (240, 236, 226), (240, 236, 226))
    return layer(img, line, (206, 160, 116), (150, 108, 78), 260)


def lake(v):
    s = v * 24
    top = gradient([(0, (54, 128, 204)), (0.5, (196, 226, 240)), (1, (196, 226, 240))])
    for i, (b, a, t, m) in enumerate([
        (720, 170, (236, 242, 248), (120, 146, 172)),
        (900, 90, (74, 112, 118), (50, 88, 86)),
        (1010, 36, (34, 78, 60), (20, 56, 44)),
    ]):
        top = layer(top, ridge(31 + i, b, a, 1.2 + i, s * (i + 1), 7), t, m, 260)
    horizon = 1090
    img = top.copy()
    flip = top[horizon - (HEIGHT - horizon):horizon][::-1]
    xx = np.arange(WIDTH)
    for row in range(HEIGHT - horizon):
        wobble = (np.sin(row / 5.0) * (1 + row / 90)).astype(int)
        img[horizon + row] = flip[row][np.clip(xx + wobble, 0, WIDTH - 1)] * 0.78 + np.array((10, 44, 66)) * 0.22
    return layer(img, ridge(44, 1900, 36, 2.2, s * 3, 5), (52, 84, 44), (24, 44, 26), 180)


def city(v):
    s = v * 22
    img = gradient([(0, (8, 12, 40)), (0.45, (46, 34, 92)), (0.7, (196, 82, 120)), (1, (196, 82, 120))])
    img = disc(glow(img, 1140 - s, 420, 260, (220, 220, 255), 0.4), 1140 - s, 420, 70, (246, 244, 232))
    out = Image.fromarray(np.uint8(np.clip(img, 0, 255)))
    for depth, (color, low, high, lit) in enumerate([((66, 42, 96), 760, 1060, 0.18), ((36, 28, 66), 940, 1280, 0.34), ((14, 14, 34), 1200, 1560, 0.46)]):
        r = np.random.default_rng(70 + depth)
        d = ImageDraw.Draw(out)
        x = -200 - s * (depth + 1)
        while x < WIDTH:
            w, h = int(r.integers(120, 240)), int(r.integers(low, high))
            d.rectangle((x, h, x + w, HEIGHT), fill=color)
            if r.random() < 0.3:
                d.line((x + w / 2, h - 90, x + w / 2, h), fill=color, width=6)
            for wy in range(h + 26, HEIGHT, 44):
                for wx in range(x + 18, x + w - 24, 34):
                    if r.random() < lit:
                        d.rectangle((wx, wy, wx + 14, wy + 22), fill=[(255, 214, 132), (255, 178, 96), (180, 214, 255)][int(r.integers(0, 3))])
            x += w + int(r.integers(-10, 26))
    return np.asarray(out).astype(float)


def forest(v):
    s = v * 28
    img = gradient([(0, (214, 232, 214)), (0.5, (246, 238, 200)), (1, (150, 186, 150))])
    img = glow(img, 520 + s, 560, 560, (255, 250, 214), 0.9)
    out = Image.fromarray(np.uint8(np.clip(img, 0, 255)))
    for depth in range(5):
        r = np.random.default_rng(90 + depth)
        k = depth / 4
        color = tuple(int(a * (1 - k) + b * k) for a, b in zip((164, 196, 164), (12, 40, 30)))
        d = ImageDraw.Draw(out)
        base, x = 1080 + depth * 230, -160 - s * (depth + 1) * 0.7
        while x < WIDTH + 160:
            h = int(r.integers(460, 760) * (0.7 + 0.35 * depth / 2))
            w = h * 0.3
            for tier in range(8):
                y0 = base - h + tier * h / 9
                half = w * (tier + 1.4) / 9
                d.polygon([(x, y0 - h / 14), (x - half, y0 + h / 6), (x + half, y0 + h / 6)], fill=color)
            x += int(r.integers(90, 210) * (0.7 + 0.25 * depth))
        d.rectangle((0, base - 40, WIDTH, HEIGHT), fill=color)
        if depth < 4:
            out = out.filter(ImageFilter.GaussianBlur(2.4 - depth * 0.6))
            fog = np.asarray(out).astype(float)
            yy = np.arange(HEIGHT)[:, None, None]
            a = np.clip((yy - base + 420) / 520, 0, 1) * 0.42
            out = Image.fromarray(np.uint8(np.clip(fog + (np.array((226, 236, 214)) - fog) * a, 0, 255)))
    return np.asarray(out).astype(float)


def balloon(v):
    s = v * 34
    img = gradient([(0, (84, 164, 226)), (0.55, (204, 232, 244)), (0.75, (255, 226, 188)), (1, (255, 226, 188))])
    for i, (b, a, t, m) in enumerate([(1560, 60, (188, 168, 150), (214, 190, 160)), (1700, 60, (168, 120, 88), (190, 140, 100)), (1860, 40, (112, 74, 54), (80, 52, 40))]):
        img = layer(img, ridge(120 + i, b, a, 1 + i * 0.6, s * (i + 1)), t, m)
    out = Image.fromarray(np.uint8(np.clip(img, 0, 255)))
    d = ImageDraw.Draw(out)
    fleet = [(760 + s, 700 - s, 300, ((232, 72, 74), (250, 238, 214))), (1240 - s // 2, 1130 + s // 2, 110, ((250, 176, 52), (62, 96, 160))), (300 + s // 3, 1240 - s // 2, 84, ((74, 166, 140), (250, 238, 214)))]
    for cx, cy, rad, colors in fleet:
        for i in range(9):
            half = rad * np.cos(i / 9 * np.pi / 2)
            d.ellipse((cx - half, cy - rad, cx + half, cy + rad), fill=colors[i % 2])
        d.polygon([(cx - rad * 0.72, cy + rad * 0.7), (cx + rad * 0.72, cy + rad * 0.7), (cx + rad * 0.16, cy + rad * 1.32), (cx - rad * 0.16, cy + rad * 1.32)], fill=colors[0])
        for side in (-1, 1):
            d.line((cx + side * rad * 0.15, cy + rad * 1.3, cx + side * rad * 0.12, cy + rad * 1.56), fill=(70, 50, 40), width=max(2, rad // 60))
        d.rounded_rectangle((cx - rad * 0.15, cy + rad * 1.55, cx + rad * 0.15, cy + rad * 1.78), rad * 0.04, fill=(122, 80, 46))
    return np.asarray(out).astype(float)


def aurora(v):
    s = v * 40
    img = gradient([(0, (6, 12, 34)), (0.6, (16, 48, 72)), (1, (20, 60, 80))])
    r = np.random.default_rng(140)
    for _ in range(420):
        x, y, b = int(r.integers(0, WIDTH)), int(r.integers(0, 1300)), r.uniform(80, 220)
        img[y:y + 3, x:x + 3] += b
    xx = np.arange(WIDTH)
    yy = np.arange(HEIGHT)[:, None]
    for i, color in enumerate([(70, 255, 170), (90, 230, 200), (170, 110, 255)]):
        edge = 820 - i * 170 + 130 * np.sin((xx + s * (i + 1)) / 300 + i) + 50 * np.sin((xx + s) / 110 + i * 2)
        d = edge[None, :] - yy
        a = np.where(d > 0, np.exp(-d / 330), np.exp(d / 34)) * (0.55 + 0.25 * np.sin((xx + s * 2) / 23 + i))[None, :]
        img = img + np.array(color) * (a * 0.62)[..., None]
    img = layer(img, ridge(150, 1420, 150, 1.1, s, 7), (22, 40, 62), (10, 20, 36))
    return layer(img, ridge(153, 1720, 50, 2, s * 2, 5), (206, 224, 238), (120, 150, 180), 400)


def coffee(v):
    s = v * 16
    yy, xx = np.mgrid[0:HEIGHT, 0:WIDTH]
    grain = np.sin(yy / 13 + np.sin(xx / 210 + yy / 700) * 5) * 7 + np.sin(yy / 4.3 + np.sin(xx / 160) * 3) * 3
    img = np.array((150, 98, 62)) + grain[..., None] * np.array((1, 0.8, 0.6))
    cx, cy = 768 + s, 1030 - s
    img = glow(img, cx + 60, cy + 80, 640, (52, 30, 20), 0.75)
    for rad, col in [(560, (238, 234, 226)), (520, (250, 247, 240)), (392, (214, 208, 198)), (384, (252, 250, 245)), (346, (112, 62, 34)), (330, (164, 98, 54))]:
        img = disc(img, cx, cy, rad, col)
    x, y = (xx - cx) / 210, (cy - yy + 10) / 210
    for scale, col in [(1.0, (246, 226, 196)), (0.72, (164, 98, 54)), (0.5, (246, 226, 196))]:
        a, b = x / scale, y / scale
        heart = (a**2 + b**2 - 1) ** 3 - a**2 * b**3 < 0
        img = np.where(heart[..., None], np.array(col, float), img)
    return img


SCENES = [
    ("mountains", mountains, 5, "2026-11-21 16:52:00"),
    ("beach", beach, 4, "2026-10-18 18:11:00"),
    ("balloon", balloon, 6, "2026-10-03 07:24:00"),
    ("lake", lake, 4, "2026-09-12 10:40:00"),
    ("city", city, 3, "2026-08-29 21:05:00"),
    ("forest", forest, 5, "2026-08-08 08:32:00"),
    ("aurora", aurora, 4, "2026-07-19 23:48:00"),
    ("coffee", coffee, 3, "2026-06-27 09:15:00"),
]


def save(img, path, when, seed):
    noise = np.random.default_rng(seed).normal(0, 3.2, (HEIGHT, WIDTH, 1))
    out = Image.fromarray(np.uint8(np.clip(img + noise, 0, 255)))
    stamp = when.strftime("%Y:%m:%d %H:%M:%S")
    exif = Image.Exif()
    exif[DATE_TIME] = stamp
    exif.get_ifd(EXIF_IFD).update({DATE_ORIGINAL: stamp, DATE_DIGITIZED: stamp})
    out.save(path, quality=93, exif=exif)


def main():
    folder = Path(sys.argv[1])
    folder.mkdir(parents=True, exist_ok=True)
    for name, draw, count, start in SCENES:
        first = datetime.fromisoformat(start)
        for v in range(count):
            exposure = 1 + 0.05 * np.sin(v * 1.9)
            save(draw(v) * exposure, folder / f"{name}-{v + 1}.jpg", first + timedelta(seconds=3 * v), v)


main()
