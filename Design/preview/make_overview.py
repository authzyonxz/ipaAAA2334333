#!/usr/bin/env python3
"""Compõe Design/Mockups/ex-overview.png (visão geral para o lead/report)."""
from __future__ import annotations

import os
from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
DESIGN = os.path.dirname(HERE)
MOCK = os.path.join(DESIGN, "Mockups")
ICONS = os.path.join(os.path.dirname(DESIGN), "icons")
FB = r"C:\Windows\Fonts\segoeuib.ttf"
FR = r"C:\Windows\Fonts\segoeui.ttf"
FSB = r"C:\Windows\Fonts\seguisb.ttf"
FM = r"C:\Windows\Fonts\consola.ttf"


def font(p, s):
    return ImageFont.truetype(p, s)


def tracked(draw, xy, text, fnt, fill, tracking=0.0):
    x, y = xy
    for ch in text:
        draw.text((x, y), ch, font=fnt, fill=fill)
        x += draw.textlength(ch, font=fnt) + tracking


def phone(path, height=700, crop_to_viewport=False):
    im = Image.open(path).convert("RGB")
    if crop_to_viewport:
        im = im.crop((0, 0, im.width, min(im.height, 1688)))
    w = round(im.width * height / im.height)
    im = im.resize((w, height), Image.LANCZOS).convert("RGBA")
    mask = Image.new("L", (w * 2, height * 2), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, w * 2 - 1, height * 2 - 1], radius=34, fill=255)
    mask = mask.resize((w, height), Image.LANCZOS)
    out = Image.new("RGBA", (w, height), (0, 0, 0, 0))
    out.paste(im, (0, 0), mask)
    return out


def round_icon(path, size):
    im = Image.open(path).convert("RGB").resize((size, size), Image.LANCZOS).convert("RGBA")
    m = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=int(size * 0.2237 * 4), fill=255)
    m = m.resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(im, (0, 0), m)
    return out


def main():
    W, H = 2420, 1040
    img = Image.new("RGBA", (W, H), (11, 11, 11, 255))
    d = ImageDraw.Draw(img)
    # brilho radial sutil
    import numpy as np
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    glow = np.exp(-(((xx - 360) / 780) ** 2 + ((yy - 120) / 500) ** 2)) * 16
    arr = np.clip(np.asarray(img.convert("RGB"), dtype=np.float32) + glow[..., None], 0, 255).astype("uint8")
    img = Image.fromarray(arr, "RGB").convert("RGBA")
    d = ImageDraw.Draw(img)

    tracked(d, (72, 58), "EXTERNAL IOS", font(FB, 52), (255, 255, 255), 12)
    d.text((75, 134), "Design preview  ·  preto & branco  ·  partículas brancas  ·  8 funções  ·  iPhone + iPad", font=font(FR, 22), fill=(160, 160, 160))
    d.text((W - 500, 68), "task-20  ·  design  ·  EXTERNAL IOS 1.0.0 (1)", font=font(FM, 16), fill=(120, 120, 120))
    icon = round_icon(os.path.join(ICONS, "AppIcon1024.png"), 88)
    img.alpha_composite(icon, (W - 72 - 88, 96))

    items = [
        ("ex-login-minimal-iphone.png", "LOGIN · minimalista", False),
        ("ex-home-minimal-iphone.png", "INÍCIO  ·  iPhone", True),
        ("ex-modal-injetado-iphone.png", "INJETADO COM SUCESSO", False),
        ("ex-modal-desativado-iphone.png", "DESATIVADO COM SUCESSO", False),
        ("ex-conta-iphone.png", "CONTA", True),
        ("ex-home-ipad.png", "INÍCIO  ·  iPad", False),
    ]
    h = 700
    x = 72
    y = 206
    for fn, label, crop in items:
        im = phone(os.path.join(MOCK, fn), h, crop_to_viewport=crop)
        img.alpha_composite(im, (x, y))
        # borda fina
        d.rounded_rectangle([x, y, x + im.width - 1, y + h - 1], radius=17, outline=(60, 60, 60, 255), width=1)
        d.text((x + 2, y + h + 16), label, font=font(FSB, 17), fill=(225, 225, 225))
        if fn == "ex-home-minimal-iphone.png":
            d.text((x + 2, y + h + 42), "primeira dobra · scroll com 8 cards", font=font(FM, 12), fill=(110, 110, 110))
        elif fn == "ex-conta-iphone.png":
            d.text((x + 2, y + h + 42), "primeira dobra · scroll", font=font(FM, 12), fill=(110, 110, 110))
        x += im.width + 26

    d.text((72, H - 46), "Arquivos: EXTERNAL-DESIGN.md  ·  Design/EXDesignTokens.h  ·  Design/Icons/**  ·  Design/Mockups/**  ·  Design/Icon/**  ·  Design/Launch/**",
           font=font(FM, 13), fill=(95, 95, 95))
    out = os.path.join(MOCK, "ex-overview.png")
    img.convert("RGB").save(out, optimize=True)
    print("wrote", out, img.size)


if __name__ == "__main__":
    main()
