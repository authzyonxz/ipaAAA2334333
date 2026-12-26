#!/usr/bin/env python3
"""Gera Design/Icon/AppIcon-preview.png (folha de prova do ícone: 1024→40px, default/dark/tinted)."""
import math
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ICONS = os.path.join(ROOT, "icons")
FONT_B = r"C:\Windows\Fonts\segoeuib.ttf"
FONT_R = r"C:\Windows\Fonts\segoeui.ttf"
FONT_SB = r"C:\Windows\Fonts\seguisb.ttf"
FONT_M = r"C:\Windows\Fonts\consola.ttf"


def font(path, size):
    return ImageFont.truetype(path, size)


def tracked(draw, xy, text, fnt, fill, tracking=0.0):
    x, y = xy
    for ch in text:
        draw.text((x, y), ch, font=fnt, fill=fill)
        x += draw.textlength(ch, font=fnt) + tracking
    return x


def rounded_icon(path, size, radius_ratio=0.2237):
    im = Image.open(path).convert("RGB").resize((size, size), Image.LANCZOS)
    mask = Image.new("L", (size * 4, size * 4), 0)
    d = ImageDraw.Draw(mask)
    r = int(size * radius_ratio * 4)
    d.rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=r, fill=255)
    mask = mask.resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(im, (0, 0), mask)
    return out


def main():
    W, H = 1400, 840
    bg = Image.new("RGB", (W, H), (5, 5, 5))
    # halo radial sutil
    glow = Image.new("RGB", (W, H), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([-260, -420, 760, 600], fill=(17, 17, 17))
    glow = glow.filter(ImageFilter.GaussianBlur(180))
    bg = Image.blend(bg, Image.new("RGB", (W, H), (5, 5, 5)), 0.0)
    import numpy as np
    arr = np.clip(np.asarray(bg, dtype=np.float32) + np.asarray(glow, dtype=np.float32), 0, 255).astype("uint8")
    img = Image.fromarray(arr, "RGB").convert("RGBA")
    d = ImageDraw.Draw(img)

    # big icon
    big = rounded_icon(os.path.join(ICONS, "AppIcon1024.png"), 380)
    img.alpha_composite(big, (74, 90))

    # text block right
    x = 528
    tracked(d, (x, 84), "EXTERNAL IOS", font(FONT_B, 42), (255, 255, 255), 9.5)
    d.text((x + 2, 146), "App icon  ·  master 1024 × 1024", font=font(FONT_M, 19), fill=(150, 150, 150))
    d.line([(x, 200), (x + 760, 200)], fill=(38, 38, 38), width=1)
    d.text((x + 2, 228), "Leitura em tamanhos reais", font=font(FONT_SB, 20), fill=(225, 225, 225))
    sizes = [(180, "180 pt"), (120, "120 pt"), (64, "64 pt"), (44, "44 pt"), (29, "29 pt")]
    cx = x
    for s, label in sizes:
        icon = rounded_icon(os.path.join(ICONS, "AppIcon1024.png"), s)
        img.alpha_composite(icon, (cx, 480 - s))
        d.text((cx, 494), label, font=font(FONT_M, 15), fill=(150, 150, 150))
        cx += s + 26
    d.line([(x, 552), (x + 760, 552)], fill=(38, 38, 38), width=1)

    d.text((x + 2, 578), "Aparências iOS 18", font=font(FONT_SB, 20), fill=(225, 225, 225))
    apps = [("default", "AppIcon1024.png"), ("dark", "AppIcon1024-dark.png"), ("tinted", "AppIcon1024-tinted.png")]
    cx = x
    for label, fn in apps:
        icon = rounded_icon(os.path.join(ICONS, fn), 112)
        img.alpha_composite(icon, (cx, 624))
        d.text((cx, 748), label, font=font(FONT_M, 16), fill=(150, 150, 150))
        cx += 112 + 34

    d.text((x + 2, 796), "Marca: monograma EX + retícula/órbita + partículas brancas. Sem cores.", font=font(FONT_R, 17), fill=(120, 120, 120))

    # caption bottom-left
    d.text((76, 512), "EXTERNAL IOS", font=font(FONT_SB, 18), fill=(210, 210, 210))
    tracked(d, (76, 540), "PREMIUM DARK  ·  MONOCHROME", font(FONT_M, 12), (120, 120, 120), 1.6)
    d.text((76, 790), "external-ios/Design/Icon  ·  task-20", font=font(FONT_M, 13), fill=(90, 90, 90))

    img.convert("RGB").save(os.path.join(HERE, "AppIcon-preview.png"), optimize=True)
    print("wrote", os.path.join(HERE, "AppIcon-preview.png"))


if __name__ == "__main__":
    main()
