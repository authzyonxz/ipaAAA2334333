#!/usr/bin/env python3
"""EXTERNAL IOS — gerador dos ícones do app (task-20, design).

Desenha o ícone 1024×1024 do zero (Pillow + numpy, sem fontes externas):
fundo preto com halo, retícula/órbita branca, monograma geométrico "EX",
partículas e brilhos. Gera:
  icons/AppIcon1024.png        (default, RGB)
  icons/AppIcon1024-dark.png   (iOS 18 dark, RGB)
  icons/AppIcon1024-tinted.png (iOS 18 tinted, L = luminância)
  Design/Icon/AppIcon-master-1024.png (cópia do default)
Uso (da raiz do repo):  python3 external-ios/Design/Icon/generate_app_icons.py
Requer Pillow e numpy. Determinístico (seed fixa).
"""
from __future__ import annotations

import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ICONS = os.path.join(ROOT, "icons")
SIZE = 1024
SS = 3  # supersampling da geometria
W = SIZE * SS

# ---------------------------------------------------------------------------
# Geometria (coordenadas em 1024)
# ---------------------------------------------------------------------------
C = 512.0
RING_R = 332.0
RING_W = 15.0
TICK_IN, TICK_OUT, TICK_W = 354.0, 400.0, 16.0
ORBIT_R = 446.0

# Monograma "EX" (barras geométricas, altura 300, traço 62)
EX_TOP, EX_BOT, EX_T = 362.0, 662.0, 62.0
E_X0, E_X1 = 266.0, 480.0
E_MID_X1 = 448.0
X_L, X_R = 527.0, 757.0
X_TOP, X_BOT = 392.0, 632.0
EX_RADIUS = 8.0


def _px(v: float) -> int:
    return int(round(v * SS))


def draw_geometry() -> Image.Image:
    """Máscara L (3072) com anel, ticks, órbita, monograma e brilhos."""
    im = Image.new("L", (W, W), 0)
    d = ImageDraw.Draw(im)

    # Órbita externa fina + pontos cardeais
    d.ellipse([_px(C - ORBIT_R), _px(C - ORBIT_R), _px(C + ORBIT_R), _px(C + ORBIT_R)], outline=70, width=_px(3))
    for ang in (45, 135, 225, 315):
        a = math.radians(ang)
        x, y = C + ORBIT_R * math.cos(a), C - ORBIT_R * math.sin(a)
        d.ellipse([_px(x - 5), _px(y - 5), _px(x + 5), _px(y + 5)], fill=150)

    # Anel principal
    d.ellipse([_px(C - RING_R), _px(C - RING_R), _px(C + RING_R), _px(C + RING_R)], outline=255, width=_px(RING_W))

    # Ticks cardeais (fora do anel, pontas arredondadas)
    for (x0, y0, x1, y1) in (
        (C, C - TICK_IN, C, C - TICK_OUT),
        (C, C + TICK_IN, C, C + TICK_OUT),
        (C - TICK_IN, C, C - TICK_OUT, C),
        (C + TICK_IN, C, C + TICK_OUT, C),
    ):
        d.line([_px(x0), _px(y0), _px(x1), _px(y1)], fill=255, width=_px(TICK_W))
        for (px_, py_) in ((x0, y0), (x1, y1)):
            r = TICK_W / 2
            d.ellipse([_px(px_ - r), _px(py_ - r), _px(px_ + r), _px(py_ + r)], fill=255)

    # Monograma E
    def bar(x0, y0, x1, y1, r=EX_RADIUS):
        d.rounded_rectangle([_px(x0), _px(y0), _px(x1), _px(y1)], radius=_px(r), fill=255)

    bar(E_X0, EX_TOP, E_X0 + EX_T, EX_BOT)                  # espinha
    bar(E_X0, EX_TOP, E_X1, EX_TOP + EX_T)                  # topo
    bar(E_X0, (EX_TOP + EX_BOT) / 2 - EX_T / 2, E_MID_X1, (EX_TOP + EX_BOT) / 2 + EX_T / 2)  # meio
    bar(E_X0, EX_BOT - EX_T, E_X1, EX_BOT)                  # base

    # Monograma X (duas diagonais com pontas arredondadas)
    for (x0, y0, x1, y1) in ((X_L, X_TOP, X_R, X_BOT), (X_R, X_TOP, X_L, X_BOT)):
        d.line([_px(x0), _px(y0), _px(x1), _px(y1)], fill=255, width=_px(EX_T))
        r = EX_T / 2
        for (px_, py_) in ((x0, y0), (x1, y1)):
            d.ellipse([_px(px_ - r), _px(py_ - r), _px(px_ + r), _px(py_ + r)], fill=255)

    # Brilhos de 4 pontas (canto superior direito e inferior esquerdo)
    def sparkle(cx, cy, long_r, short_r=None):
        sr = short_r if short_r is not None else long_r * 0.18
        pts = [
            (cx, cy - long_r), (cx + sr, cy - sr), (cx + long_r, cy), (cx + sr, cy + sr),
            (cx, cy + long_r), (cx - sr, cy + sr), (cx - long_r, cy), (cx - sr, cy - sr),
        ]
        d.polygon([(_px(x), _px(y)) for x, y in pts], fill=255)

    sparkle(772, 252, 34, 6.0)
    sparkle(226, 756, 17, 3.2)
    # mini pontos de brilho
    for (x, y, r) in ((748, 208, 2.6), (802, 286, 2.0), (202, 714, 2.0), (252, 792, 1.8)):
        d.ellipse([_px(x - r), _px(y - r), _px(x + r), _px(y + r)], fill=220)

    return im.resize((SIZE, SIZE), Image.LANCZOS)


def background(glow: float, seed: int) -> np.ndarray:
    """Fundo RGB float 1024: preto + halo radial + vinheta."""
    yy, xx = np.mgrid[0:SIZE, 0:SIZE].astype(np.float32) + 0.5
    r = np.hypot(xx - C, yy - C)
    t = yy / SIZE
    base = (7.0 - 4.0 * t)[..., None] * np.ones((1, 1, 3), dtype=np.float32)

    halo_top = np.exp(-(((xx - 512.0) / 480.0) ** 2 + ((yy - 360.0) / 430.0) ** 2))
    halo_center = np.exp(-(r / 410.0) ** 2)
    halo = (glow * 0.72 * halo_top + glow * 0.42 * halo_center)[..., None]
    vign = 1.0 - 0.32 * np.clip((r - 420.0) / 360.0, 0.0, 1.0) ** 1.5
    bg = (base + halo) * vign[..., None]
    return np.clip(bg, 0, 255).astype(np.float32)


def particle_layer(seed: int, dust_n: int, bokeh_n: int, line_n: int) -> np.ndarray:
    """Camada aditiva RGB (0..255) com poeira, bokeh e linhas de constelação."""
    rng = random.Random(seed)
    layer = np.zeros((SIZE, SIZE, 3), dtype=np.float32)

    def blob(cx, cy, sigma, alpha):
        rad = int(sigma * 3.2) + 2
        x0, x1 = max(0, int(cx) - rad), min(SIZE, int(cx) + rad + 1)
        y0, y1 = max(0, int(cy) - rad), min(SIZE, int(cy) + rad + 1)
        if x0 >= x1 or y0 >= y1:
            return
        gy, gx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        g = np.exp(-(((gx + 0.5 - cx) ** 2 + (gy + 0.5 - cy) ** 2) / (2.0 * sigma * sigma)))
        layer[y0:y1, x0:x1, :] += (g * alpha)[..., None] * 255.0

    # Poeira: fora da área do monograma; alguns pontos internos bem discretos
    dust = []
    tries = 0
    while len(dust) < dust_n and tries < 4000:
        tries += 1
        x, y = rng.uniform(34, SIZE - 34), rng.uniform(34, SIZE - 34)
        rr = math.hypot(x - C, y - C)
        if 238 < x < 788 and 326 < y < 696:
            continue
        if rr < 190 and rng.random() < 0.85:
            continue
        if rr > 500 and rng.random() < 0.45:
            continue
        dust.append((x, y, rng.uniform(0.9, 3.1), rng.uniform(0.16, 0.72)))

    # Estrelas distantes: pequenas e nítidas
    for (x, y, rad, alpha) in dust:
        blob(x, y, rad, alpha)

    # Bokeh: manchas grandes e suaves
    for _ in range(bokeh_n):
        for _try in range(50):
            x, y = rng.uniform(60, SIZE - 60), rng.uniform(60, SIZE - 60)
            if 250 < x < 780 and 340 < y < 684:
                continue
            break
        blob(x, y, rng.uniform(6.0, 17.0), rng.uniform(0.045, 0.105))

    # Constelações: linhas finas entre poeiras próximas
    if line_n > 0 and len(dust) > 3:
        lines = Image.new("L", (SIZE * 2, SIZE * 2), 0)
        ld = ImageDraw.Draw(lines)
        pairs = []
        for i in range(len(dust)):
            for j in range(i + 1, len(dust)):
                dx, dy = dust[i][0] - dust[j][0], dust[i][1] - dust[j][1]
                d = math.hypot(dx, dy)
                if 46 < d < 118 and dust[i][2] < 2.7 and dust[j][2] < 2.7:
                    pairs.append((d, i, j))
        pairs.sort()
        used = {}
        chosen = 0
        for (d, i, j) in pairs:
            if used.get(i, 0) >= 2 or used.get(j, 0) >= 2:
                continue
            used[i] = used.get(i, 0) + 1
            used[j] = used.get(j, 0) + 1
            a = int(255 * 0.11 * (1.0 - d / 138.0) + 10)
            ld.line([dust[i][0] * 2, dust[i][1] * 2, dust[j][0] * 2, dust[j][1] * 2], fill=a, width=2)
            chosen += 1
            if chosen >= line_n:
                break
        lines = lines.resize((SIZE, SIZE), Image.LANCZOS).filter(ImageFilter.GaussianBlur(0.35))
        la = np.asarray(lines, dtype=np.float32) / 255.0
        layer += la[..., None] * 255.0 * 0.62

    return layer


def render(mode: str = "default") -> Image.Image:
    if mode == "dark":
        seed, dust_n, bokeh_n, line_n, glow = 2812, 58, 10, 7, 9.0
        geom_strength, glow_strength, ring_alpha = 1.0, 0.52, 0.80
        bg = background(glow, seed) * 0.62
    else:
        seed, dust_n, bokeh_n, line_n, glow = 1408, 46, 8, 5, 15.0
        geom_strength, glow_strength, ring_alpha = 1.0, 0.42, 0.88
        bg = background(glow, seed)

    geom = np.asarray(draw_geometry(), dtype=np.float32) / 255.0
    glow_soft = np.asarray(
        Image.fromarray((geom * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(24)), dtype=np.float32
    ) / 255.0
    glow_tight = np.asarray(
        Image.fromarray((geom * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(7)), dtype=np.float32
    ) / 255.0

    img = bg.copy()
    img += glow_soft[..., None] * 255.0 * 0.30 * glow_strength
    img += glow_tight[..., None] * 255.0 * 0.16 * glow_strength
    # geometria branca (o anel/órbita entram com alpha um pouco menor via máscara própria? tudo junto)
    img = img * (1.0 - geom[..., None] * geom_strength) + 255.0 * geom[..., None] * geom_strength
    img += particle_layer(seed, dust_n, bokeh_n, line_n)
    img = np.clip(img, 0, 255)

    out = Image.fromarray(np.round(img).astype(np.uint8), "RGB")
    if mode == "tinted":
        g = ImageOps.grayscale(out)
        # fundo vira preto puro; brilho e partículas viram cinzas; marca fica branca
        arr = np.asarray(g, dtype=np.float32)
        arr = np.clip((arr - 8.0) * (255.0 / 244.0), 0, 255)
        out = Image.fromarray(np.round(arr).astype(np.uint8), "L")
    return out


def main():
    os.makedirs(ICONS, exist_ok=True)
    os.makedirs(HERE, exist_ok=True)
    default = render("default")
    dark = render("dark")
    tinted = render("tinted")

    # default/dark: RGB (sem alpha, full-bleed). tinted: L (iOS aplica o tint na luminância).
    default.save(os.path.join(ICONS, "AppIcon1024.png"), optimize=True)
    dark.save(os.path.join(ICONS, "AppIcon1024-dark.png"), optimize=True)
    tinted.save(os.path.join(ICONS, "AppIcon1024-tinted.png"), optimize=True)
    default.save(os.path.join(HERE, "AppIcon-master-1024.png"), optimize=True)
    print("wrote:", os.path.join(ICONS, "AppIcon1024.png"), default.size, default.mode)
    print("wrote:", os.path.join(ICONS, "AppIcon1024-dark.png"), dark.size, dark.mode)
    print("wrote:", os.path.join(ICONS, "AppIcon1024-tinted.png"), tinted.size, tinted.mode)


if __name__ == "__main__":
    main()
