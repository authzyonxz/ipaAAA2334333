#!/usr/bin/env python3
"""EXTERNAL IOS — fallback vetorial próprio para os SF Symbols usados na UI (task-29 hotfix).

Gera Design/UIIcons/: svg/<name>.svg, <name>.png (+@2x,@3x 64/128/192 px, branco/transparente),
manifest.json (SF Symbol -> arquivo) e ui-icons-preview.png. Sem dependência de SF Symbols:
se `[UIImage systemImageNamed:]` devolver nil (SO futuro, símbolo renomeado, weight inválido),
o app pode carregar o PNG equivalente de `UIIcons/<name>.png`.

Uso: python3 external-ios/Design/UIIcons/make_ui_icons.py
"""
from __future__ import annotations

import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SVG_DIR = os.path.join(HERE, "svg")
os.makedirs(SVG_DIR, exist_ok=True)

# name -> (svg inner, sf symbols que ele cobre)
ICONS = {
    "refresh": (
        '<path d="M20 11a8 8 0 0 0-14.7-4.4L4 8"/><path d="M4 4v4h4"/><path d="M4 13a8 8 0 0 0 14.7 4.4L20 16"/><path d="M20 20v-4h-4"/>',
        ["arrow.clockwise"],
    ),
    "restore": (
        '<path d="M4.2 12a7.8 7.8 0 1 0 2.3-5.5"/><path d="M4 4.2v4.2h4.2"/>',
        ["arrow.counterclockwise", "arrow.uturn.backward"],
    ),
    "arrow_right": (
        '<path d="M4 12h15"/><path d="m13 6 6 6-6 6"/>',
        ["arrow.right"],
    ),
    "check": ('<path d="m4.6 12.6 4.8 4.8L19.6 6.6"/>', ["checkmark"]),
    "shield_check": (
        '<path d="M12 2.8 4.6 5.7v5.6c0 4.4 3 8.1 7.4 9.9 4.4-1.8 7.4-5.5 7.4-9.9V5.7L12 2.8Z"/><path d="m8.6 12 2.3 2.3 4.6-5"/>',
        ["checkmark.shield", "checkmark.shield.fill"],
    ),
    "chevron_right": ('<path d="m9 5 7 7-7 7"/>', ["chevron.right"]),
    "dot": ('<circle cx="12" cy="12" r="4.2" fill="#FFFFFF" stroke="none"/>', ["circle.fill", "dot.fill"]),
    "copy": (
        '<rect x="8.5" y="8.5" width="11" height="12" rx="2.5"/><path d="M15.5 8.5V6.2a2.2 2.2 0 0 0-2.2-2.2H6.2A2.2 2.2 0 0 0 4 6.2v7.1a2.2 2.2 0 0 0 2.2 2.2h2.3"/>',
        ["doc.on.doc"],
    ),
    "alert": (
        '<path d="M12 3.2 2.8 19.3h18.4L12 3.2Z"/><path d="M12 9.2v4.4"/><circle cx="12" cy="16.3" r=".75" fill="#FFFFFF" stroke="none"/>',
        ["exclamationmark.triangle", "exclamationmark.triangle.fill"],
    ),
    "home": (
        '<path d="M3.2 10.5 12 3.5l8.8 7"/><path d="M5.5 9.6V20h13V9.6"/><path d="M9.8 20v-5.2h4.4V20"/>',
        ["house", "house.fill"],
    ),
    "key": (
        '<circle cx="7.4" cy="15.6" r="3.6"/><path d="m10 13 8.6-8.6"/><path d="m16.5 6.5 2.6 2.6"/><path d="m14 9 2.5 2.5"/>',
        ["key", "key.fill"],
    ),
    "lock": (
        '<rect x="5" y="10" width="14" height="10.5" rx="3"/><path d="M8.2 10V7.2a3.8 3.8 0 0 1 7.6 0V10"/>',
        ["lock", "lock.fill"],
    ),
    "user": (
        '<circle cx="12" cy="8" r="3.6"/><path d="M4.6 20.2c.7-3.6 3.5-5.7 7.4-5.7s6.7 2.1 7.4 5.7"/>',
        ["person", "person.fill"],
    ),
    "power": ('<path d="M12 3v8.2"/><path d="M7.2 6.2a7.3 7.3 0 1 0 9.6 0"/>', ["power"]),
    "xmark": ('<path d="m6 6 12 12M18 6 6 18"/>', ["xmark"]),
    "spark": (
        '<path d="M12 3.2c.5 4.6 1.8 6.2 6.4 6.9-4.6.7-5.9 2.3-6.4 6.9-.5-4.6-1.8-6.2-6.4-6.9 4.6-.7 5.9-2.3 6.4-6.9Z" fill="#FFFFFF" stroke="none"/>',
        ["sparkles"],
    ),
    "iphone": (
        '<rect x="6.5" y="2.5" width="11" height="19" rx="3"/><path d="M10.5 5.2h3"/>',
        ["iphone"],
    ),
    # task-47 (aba BYPASS): relógio para a tab/status e info para a ajuda.
    "clock": (
        '<circle cx="12" cy="12" r="8.4"/><path d="M12 7.4V12l3 2"/>',
        ["clock", "clock.arrow.circlepath"],
    ),
    "info": (
        '<circle cx="12" cy="12" r="8.4"/><path d="M12 11v5"/><circle cx="12" cy="7.8" r=".8" fill="#FFFFFF" stroke="none"/>',
        ["info.circle", "info.circle.fill"],
    ),
}

ROOT_OPEN = (
    '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24" '
    'fill="none" stroke="#FFFFFF" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round" '
    'aria-hidden="true">'
)


def write_svgs_manifest():
    sf_map = {}
    manifest = {"version": 1, "theme": "EXTERNAL IOS", "purpose": "fallback vetorial para SF Symbols", "viewBox": 24, "icons": []}
    for name, (inner, symbols) in ICONS.items():
        svg = ROOT_OPEN + inner + "</svg>"
        with open(os.path.join(SVG_DIR, name + ".svg"), "w", encoding="utf-8") as f:
            f.write(svg + "\n")
        for s in symbols:
            sf_map[s] = name
        manifest["icons"].append({"name": name, "sf": symbols, "svg": "svg/" + name + ".svg", "png": name + ".png"})
    manifest["sfToFile"] = sf_map
    with open(os.path.join(HERE, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
    print("wrote", len(ICONS), "svgs; SF mappings:", len(sf_map))


def export_and_preview():
    from playwright.sync_api import sync_playwright

    preview = os.path.join(HERE, "preview.html")
    cards = "".join(
        f'<div class="card"><div class="tile"><img src="svg/{n}.svg" width="38" height="38"></div>'
        f'<div class="nm">{n}</div><div class="sf">{", ".join(s for s in syms)}</div>'
        f'<div class="row"><img src="svg/{n}.svg" width="28" height="28"><img src="svg/{n}.svg" width="22" height="22"><img src="svg/{n}.svg" width="16" height="16"></div></div>'
        for n, (_, syms) in ICONS.items()
    )
    html = (
        '<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><style>'
        'html,body{margin:0;background:#050505;color:#fff;font-family:"Segoe UI",sans-serif}'
        '.wrap{padding:30px 36px 28px;width:1320px}'
        '.head{display:flex;justify-content:space-between;align-items:flex-end;border-bottom:1px solid rgba(255,255,255,.12);padding-bottom:14px;margin-bottom:18px}'
        '.kick{font-size:10px;letter-spacing:2.2px;color:rgba(255,255,255,.45);margin-bottom:6px}'
        '.title{font-size:23px;font-weight:700;letter-spacing:5px}'
        '.meta{font:10px ui-monospace,Consolas,monospace;color:rgba(255,255,255,.42);text-align:right;line-height:1.7}'
        '.grid{display:grid;grid-template-columns:repeat(4,1fr);gap:12px}'
        '.card{border:1px solid rgba(255,255,255,.11);border-radius:18px;padding:14px 14px 12px;background:linear-gradient(180deg,#121212,#090909)}'
        '.tile{width:60px;height:60px;border-radius:18px;border:1px solid rgba(255,255,255,.22);display:grid;place-items:center;background:radial-gradient(circle at 36% 28%,rgba(255,255,255,.16),rgba(255,255,255,.03) 62%);margin-bottom:10px}'
        '.nm{font-size:14px;font-weight:600}.sf{font:9.5px ui-monospace,Consolas,monospace;color:rgba(255,255,255,.45);margin-top:3px;min-height:24px}'
        '.row{display:flex;align-items:center;gap:12px;margin-top:8px;padding-top:8px;border-top:1px solid rgba(255,255,255,.07)}'
        '.foot{margin-top:16px;display:flex;justify-content:space-between;font:10px ui-monospace,Consolas,monospace;color:rgba(255,255,255,.42)}'
        '</style></head><body><div class="wrap"><div class="head"><div><div class="kick">EXTERNAL IOS · HOTFIX · FALLBACK DE ÍCONES</div>'
        '<div class="title">UI ICONS</div></div><div class="meta">19 glifos vetoriais próprios · branco/transparente<br>SVG 24×24 · PNG 64/128/192 (@1x/@2x/@3x)<br>substituem SF Symbols se a imagem do sistema vier nil</div></div>'
        f'<div class="grid">{cards}</div>'
        '<div class="foot"><span>Uso: [UIImage imageNamed:@"UIIcons/&lt;arquivo&gt;"] · manifest.json tem SF Symbol → arquivo</span><span>#FFFFFF · rgba(255,255,255,.52+.68) · #050505</span></div>'
        '</div></body></html>'
    )
    with open(preview, "w", encoding="utf-8") as f:
        f.write(html)

    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        # PNGs @1x/@2x/@3x transparentes
        for dpr, suffix in ((1, ""), (2, "@2x"), (3, "@3x")):
            ctx = b.new_context(viewport={"width": 64, "height": 64}, device_scale_factor=dpr)
            pg = ctx.new_page()
            for name in ICONS:
                svg = open(os.path.join(SVG_DIR, name + ".svg"), encoding="utf-8").read()
                pg.set_content(
                    '<!doctype html><html><head><meta charset="utf-8"><style>html,body{margin:0;background:transparent;width:64px;height:64px;overflow:hidden}svg{display:block;width:64px;height:64px}</style></head><body>'
                    + svg + "</body></html>", wait_until="load")
                pg.wait_for_timeout(50)
                pg.screenshot(path=os.path.join(HERE, name + suffix + ".png"), omit_background=True)
            ctx.close()
        # preview
        ctx = b.new_context(viewport={"width": 1400, "height": 1100}, device_scale_factor=1)
        pg = ctx.new_page()
        pg.goto("file:///" + preview.replace("\\", "/"), wait_until="networkidle")
        pg.wait_for_timeout(300)
        h = pg.evaluate("document.documentElement.scrollHeight")
        ctx.close()
        ctx = b.new_context(viewport={"width": 1400, "height": h}, device_scale_factor=1)
        pg = ctx.new_page()
        pg.goto("file:///" + preview.replace("\\", "/"), wait_until="networkidle")
        pg.wait_for_timeout(300)
        pg.screenshot(path=os.path.join(os.path.dirname(HERE), "Mockups", "ui-icons-preview.png"), full_page=True)
        b.close()
    from PIL import Image
    for n in ICONS:
        im = Image.open(os.path.join(HERE, n + ".png"))
        assert im.size == (64, 64) and im.mode == "RGBA" and im.getpixel((0, 0))[3] == 0, n
    print("exported", len(ICONS) * 3, "PNGs + preview")


if __name__ == "__main__":
    write_svgs_manifest()
    export_and_preview()
