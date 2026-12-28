#!/usr/bin/env python3
"""Exporta Design/Icons/<id>.png, <id>@2x.png, <id>@3x.png (64/128/192 px, fundo transparente).
Requer Playwright + Chrome do sistema. Uso: python3 export_pngs.py
"""
from __future__ import annotations

import json
import os

from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__))
SVG_DIR = os.path.join(HERE, "svg")


def main():
    with open(os.path.join(HERE, "manifest.json"), encoding="utf-8") as f:
        manifest = json.load(f)

    with sync_playwright() as p:
        browser = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        for dpr, suffix in ((1, ""), (2, "@2x"), (3, "@3x")):
            ctx = browser.new_context(viewport={"width": 64, "height": 64}, device_scale_factor=dpr)
            page = ctx.new_page()
            for fn in manifest["functions"]:
                fid = fn["id"]
                with open(os.path.join(SVG_DIR, fid + ".svg"), encoding="utf-8") as f:
                    svg = f.read()
                html = (
                    '<!doctype html><html><head><meta charset="utf-8"><style>'
                    "html,body{margin:0;padding:0;background:transparent;width:64px;height:64px;overflow:hidden}"
                    "svg{display:block;width:64px;height:64px}"
                    "</style></head><body>" + svg + "</body></html>"
                )
                page.set_content(html, wait_until="load")
                page.wait_for_timeout(60)
                out = os.path.join(HERE, fid + suffix + ".png")
                page.screenshot(path=out, omit_background=True)
            ctx.close()
        browser.close()

    # sanidade
    from PIL import Image

    for fn in manifest["functions"]:
        for suffix, px in (("", 64), ("@2x", 128), ("@3x", 192)):
            path = os.path.join(HERE, fn["id"] + suffix + ".png")
            im = Image.open(path)
            assert im.size == (px, px), (path, im.size)
            assert im.mode == "RGBA", (path, im.mode)
            assert im.getpixel((0, 0))[3] == 0, (path, "canto deveria ser transparente")
    print("exported", len(manifest["functions"]) * 3, "PNGs (64/128/192, RGBA)")


if __name__ == "__main__":
    main()
