#!/usr/bin/env python3
"""EXTERNAL IOS — assets de launch (task-20, design).

Gera EXLaunchLogo.png / @2x / @3x (360×300, 720×600, 1080×900; fundo transparente)
+ EXLaunchLogo.imageset/ + EXLaunchBackground.colorset/ para o UILaunchScreen.
Uso: python3 external-ios/Design/Launch/make_launch.py
"""
from __future__ import annotations

import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))

LOGO_HTML = """<!doctype html><html><head><meta charset="utf-8"><style>
html, body { margin: 0; padding: 0; background: transparent; }
.logo { position: relative; width: 360px; height: 300px; overflow: hidden; color: #fff;
  font-family: "Segoe UI", -apple-system, system-ui, sans-serif; }
.mark { position: absolute; left: 128px; top: 10px; width: 104px; height: 104px; }
.word { position: absolute; left: 0; right: 0; top: 136px; text-align: center; font-size: 24px; font-weight: 700;
  letter-spacing: 5.2px; text-indent: 5.2px; text-shadow: 0 0 26px rgba(255,255,255,.35); white-space: nowrap; }
.sub { position: absolute; left: 0; right: 0; top: 184px; text-align: center; font-family: ui-monospace, Consolas, monospace;
  font-size: 9px; font-weight: 600; letter-spacing: 2.6px; text-indent: 2.6px; color: rgba(255,255,255,.44); white-space: nowrap; }
</style></head><body>
<div class="logo">
  <svg class="mark" viewBox="0 0 120 120" fill="none" stroke="#FFFFFF" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
    <circle cx="60" cy="60" r="47"/>
    <path d="M60 7.5v9M60 103.5v9M7.5 60h9M103.5 60h9"/>
    <path d="M34 43v34M34 43h22M34 60h16M34 77h22" stroke-width="7"/>
    <path d="M66 43l24 34M90 43 66 77" stroke-width="7"/>
  </svg>
  <div class="word">EXTERNAL IOS</div>
  <div class="sub">ACESSO LICENCIADO</div>
  __PARTICLES__
</div>
</body></html>"""


def particle_svg() -> str:
    """Poeira branca estática (determinística) em volta da marca."""
    import random

    rng = random.Random(20261218)
    pts = []
    for _ in range(30):
        x = rng.uniform(8, 352)
        y = rng.uniform(8, 292)
        # evita a área do mark/wordmark/caption
        if 108 < x < 252 and 8 < y < 202:
            continue
        r = rng.uniform(0.5, 1.7)
        a = rng.uniform(0.14, 0.6)
        pts.append(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="{r:.2f}" fill="#fff" fill-opacity="{a:.2f}"/>')
    # algumas linhas de constelação discretas
    parts = ['<svg class="dust" width="360" height="300" viewBox="0 0 360 300" style="position:absolute;left:0;top:0" aria-hidden="true">']
    parts += pts
    parts += ['<path d="M26 58 52 44 70 62" stroke="#fff" stroke-opacity=".12" stroke-width=".7" fill="none"/>']
    parts += ['<path d="M286 222 312 206 330 232" stroke="#fff" stroke-opacity=".12" stroke-width=".7" fill="none"/>']
    parts += ['<path d="M300 44c.4 3.4 1.6 4.6 5 5-3.4.4-4.6 1.6-5 5-.4-3.4-1.6-4.6-5-5 3.4-.4 4.6-1.6 5-5Z" fill="#fff" fill-opacity=".8"/>']
    parts += ["</svg>"]
    return "".join(parts)


def write_contents():
    imageset = os.path.join(HERE, "EXLaunchLogo.imageset")
    colorset = os.path.join(HERE, "EXLaunchBackground.colorset")
    os.makedirs(imageset, exist_ok=True)
    os.makedirs(colorset, exist_ok=True)
    with open(os.path.join(imageset, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump(
            {
                "images": [
                    {"filename": "EXLaunchLogo.png", "idiom": "universal", "scale": "1x"},
                    {"filename": "EXLaunchLogo@2x.png", "idiom": "universal", "scale": "2x"},
                    {"filename": "EXLaunchLogo@3x.png", "idiom": "universal", "scale": "3x"},
                ],
                "info": {"author": "xcode", "version": 1},
            },
            f,
            indent=2,
        )
    color = {"color-space": "srgb", "components": {"alpha": "1.000", "blue": "0.020", "green": "0.020", "red": "0.020"}}
    with open(os.path.join(colorset, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump(
            {
                "colors": [
                    {"idiom": "universal", "color": color},
                    {"idiom": "universal", "appearances": [{"appearance": "luminosity", "value": "dark"}], "color": color},
                ],
                "info": {"author": "xcode", "version": 1},
            },
            f,
            indent=2,
        )
    print("wrote imageset/colorset Contents.json")


def render():
    from playwright.sync_api import sync_playwright

    html = LOGO_HTML.replace("__PARTICLES__", particle_svg())
    html_path = os.path.join(HERE, "logo.html")
    with open(html_path, "w", encoding="utf-8") as f:
        f.write(html)
    url = "file:///" + html_path.replace("\\", "/")
    imageset = os.path.join(HERE, "EXLaunchLogo.imageset")
    targets = [(1, "EXLaunchLogo.png"), (2, "EXLaunchLogo@2x.png"), (3, "EXLaunchLogo@3x.png")]
    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        for dpr, name in targets:
            ctx = b.new_context(viewport={"width": 360, "height": 300}, device_scale_factor=dpr)
            pg = ctx.new_page()
            pg.goto(url, wait_until="networkidle")
            pg.wait_for_timeout(250)
            for dest in (os.path.join(HERE, name), os.path.join(imageset, name)):
                pg.screenshot(path=dest, omit_background=True, clip={"x": 0, "y": 0, "width": 360, "height": 300})
            ctx.close()
        b.close()
    from PIL import Image

    for _, name in targets:
        im = Image.open(os.path.join(imageset, name))
        print(name, im.size, im.mode, "alpha corner:", im.getpixel((0, 0))[3] if im.mode == "RGBA" else "n/a")


if __name__ == "__main__":
    write_contents()
    render()
