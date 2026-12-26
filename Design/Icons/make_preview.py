#!/usr/bin/env python3
"""Gera Design/Icons/preview.html + function-icons-preview.png (folha de prova das 8 artes)."""
from __future__ import annotations

import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MANIFEST = os.path.join(HERE, "manifest.json")

HTML_HEAD = """<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>EXTERNAL IOS — arte das 8 funções</title>
<style>
  :root { --bg:#050505; --fg:#fff; --sec:rgba(255,255,255,.68); --ter:rgba(255,255,255,.46); --line:rgba(255,255,255,.12); --mono: ui-monospace, "Cascadia Mono", Consolas, monospace; }
  * { box-sizing: border-box; }
  html, body { margin:0; background:var(--bg); color:var(--fg); font-family: "Segoe UI", -apple-system, system-ui, sans-serif; }
  .wrap { width: 1400px; padding: 34px 40px 30px; position: relative; }
  .head { display:flex; justify-content:space-between; align-items:flex-end; border-bottom:1px solid var(--line); padding-bottom: 18px; margin-bottom: 22px; }
  .word { font-size: 24px; font-weight: 700; letter-spacing: 5.5px; }
  .kicker { font-size: 11px; letter-spacing: 2.2px; color: var(--ter); text-transform: uppercase; margin-bottom: 7px; }
  .meta { font-family: var(--mono); font-size: 11px; color: var(--ter); text-align: right; line-height: 1.7; }
  .grid { display:grid; grid-template-columns: repeat(4, 1fr); gap: 14px; }
  .card { border:1px solid var(--line); border-radius: 22px; padding: 18px 18px 16px; background: radial-gradient(120% 130% at 0% 0%, rgba(255,255,255,.06), transparent 55%), linear-gradient(180deg, #111 0%, #090909 100%); }
  .card.active { border-color: rgba(255,255,255,.55); box-shadow: 0 0 0 1px rgba(255,255,255,.08), 0 22px 50px -32px rgba(255,255,255,.35); }
  .tile { width: 72px; height: 72px; border-radius: 22px; border:1px solid rgba(255,255,255,.24); background: radial-gradient(circle at 36% 28%, rgba(255,255,255,.18), rgba(255,255,255,.03) 62%); display:grid; place-items:center; margin-bottom: 14px; }
  .tile img { width: 38px; height: 38px; }
  .card.active .tile { border-color: rgba(255,255,255,.55); box-shadow: 0 0 28px -10px rgba(255,255,255,.55); }
  .grp { display:inline-block; font-family: var(--mono); font-size: 9.5px; letter-spacing: 1.1px; text-transform: uppercase; color: var(--ter); border: 1px solid var(--line); border-radius: 999px; padding: 3px 8px; margin-bottom: 8px; }
  .name { font-size: 17px; font-weight: 600; letter-spacing: .3px; }
  .id { font-family: var(--mono); font-size: 11px; color: var(--ter); margin-top: 3px; }
  .sizes { display:flex; align-items:center; gap: 14px; margin-top: 14px; padding-top: 12px; border-top: 1px solid rgba(255,255,255,.08); }
  .sizes img { display:block; }
  .sizes span { font-family: var(--mono); font-size: 10px; color: var(--ter); }
  .sizes .s { display:flex; align-items:center; gap: 6px; }
  .foot { display:flex; justify-content:space-between; margin-top: 22px; font-family: var(--mono); font-size: 11px; color: var(--ter); }
  .swatches { display:flex; gap: 10px; align-items:center; }
  .sw { width: 13px; height: 13px; border-radius: 50%; border: 1px solid rgba(255,255,255,.28); }
</style></head><body><div class="wrap">"""


def build_html():
    with open(MANIFEST, encoding="utf-8") as f:
        m = json.load(f)
    cards = []
    for i, fn in enumerate(m["functions"]):
        fid = fn["id"]
        active = " active" if fid == "ext_hs_alto" else ""
        grp = "SOMENTE HS" if fn.get("group") == "hs" else "HS + ANTENA"
        cards.append(
            f'<article class="card{active}">'
            f'<div class="tile"><img src="svg/{fid}.svg" alt=""></div>'
            f'<div class="grp">{grp}</div>'
            f'<div class="name">{fn["name"]}</div>'
            f'<div class="id">{fid}</div>'
            f'<div class="sizes">'
            f'<div class="s"><img src="svg/{fid}.svg" width="34" height="34" alt=""><span>34</span></div>'
            f'<div class="s"><img src="svg/{fid}.svg" width="28" height="28" alt=""><span>28</span></div>'
            f'<div class="s"><img src="svg/{fid}.svg" width="22" height="22" alt=""><span>22</span></div>'
            f'</div></article>'
        )
    body = (
        '<div class="head"><div><div class="kicker">EXTERNAL IOS · arte das funções · task-73 · rev. 2</div>'
        '<div class="word">MIRA &amp; ANTENA</div></div>'
        '<div class="meta">8 ícones · 2 grupos · SVG 24×24 · traço 1.65 · branco<br>PNG 64 / 128 / 192 px (@1x/@2x/@3x)<br>monocromático · sem CDN</div></div>'
        '<div class="grid">' + "".join(cards) + "</div>"
        '<div class="foot"><span>SOMENTE HS: mira minimalista (anel + 4 ticks + ponto), mesmo ícone nas 4 funções · HS + ANTENA: antena de transmissão (torre + ondas), sem mira — mesmo ícone nas 4 funções</span>'
        '<div class="swatches"><span>#FFFFFF</span><span class="sw" style="background:#fff"></span>'
        '<span>rgba(255,255,255,.68)</span><span class="sw" style="background:rgba(255,255,255,.68)"></span>'
        '<span>#050505</span><span class="sw" style="background:#050505"></span></div></div>'
        "</div></body></html>"
    )
    with open(os.path.join(HERE, "preview.html"), "w", encoding="utf-8") as f:
        f.write(HTML_HEAD + body)
    print("wrote preview.html")


def screenshot():
    from playwright.sync_api import sync_playwright

    html = "file:///" + os.path.join(HERE, "preview.html").replace("\\", "/")
    out = os.path.join(os.path.dirname(HERE), "Mockups", "function-icons-preview.png")
    tmp = os.environ.get("TMPDIR") or os.environ.get("TEMP") or HERE
    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        ctx = b.new_context(viewport={"width": 1400, "height": 900}, device_scale_factor=1)
        pg = ctx.new_page()
        pg.goto(html, wait_until="networkidle")
        pg.wait_for_timeout(300)
        h = pg.evaluate("document.documentElement.scrollHeight")
        ctx.close()
        ctx = b.new_context(viewport={"width": 1400, "height": h}, device_scale_factor=1)
        pg = ctx.new_page()
        pg.goto(html, wait_until="networkidle")
        pg.wait_for_timeout(300)
        pg.screenshot(path=out, full_page=True)
        b.close()
    print("wrote", out)


if __name__ == "__main__":
    build_html()
    if "--html-only" not in sys.argv:
        screenshot()
