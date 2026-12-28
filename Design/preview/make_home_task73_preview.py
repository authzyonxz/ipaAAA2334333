#!/usr/bin/env python3
"""task-73 — folha de prova da Home nova (SOMENTE HS × HS + ANTENA).

Gera `home-task73-preview.html` (aqui) e `../Mockups/home-grupos-task73-preview.png`
(1400 px, fundo escuro) com 3 quadros de iPhone 390×844:

  A) SOMENTE HS (default) — HS ALTO ativa (4 cards com a mira minimalista).
  B) HS + ANTENA — HS ALTO + ANTENA ativa (4 cards com a antena de transmissão,
     SEM mira).
  C) HS + ANTENA visível com a ativa no OUTRO grupo — ponto no segmento
     SOMENTE HS + aviso "Função ativa em SOMENTE HS" / "Ver grupo".

Revisão 2 (feedback do usuário): cards SEM descrição (só nome + estado + switch),
ícones novos (mira minimalista / antena-only).

É um mock estático (HTML/CSS/SVG) para revisão visual; a implementação real é
UIKit (`EXHomeViewController.m` + `EXFunctionCardView.m`). O ícone é lido dos
SVGs novos de `Design/Icons/svg/` (mesma geometria do Core Graphics).
"""
from __future__ import annotations

import os

HERE = os.path.dirname(os.path.abspath(__file__))
ICONS = os.path.join(os.path.dirname(HERE), "Icons", "svg")
OUT_HTML = os.path.join(HERE, "home-task73-preview.html")
OUT_PNG = os.path.join(os.path.dirname(HERE), "Mockups", "home-grupos-task73-preview.png")

HS = [
    ("ext_hs_alto", "HS ALTO", "Mira de cabeça precisa para tiros à distância."),
    ("ext_hs_pescoco", "HS PESCOÇO", "Mira de pescoço para confrontos próximos."),
    ("ext_hs_peito", "HS PEITO", "Mira de peito para combate corpo a corpo."),
    ("ext_bala_magica", "BALA MÁGICA", "Mira mágica com rastreamento em estrela."),
]
ANTENA = [
    ("ext_hs_alto_antena", "HS ALTO + ANTENA", "Mira de cabeça com antena de rastreamento."),
    ("ext_hs_pescoco_antena", "HS PESCOÇO + ANTENA", "Mira de pescoço com antena de rastreamento."),
    ("ext_hs_peito_antena", "HS PEITO + ANTENA", "Mira de peito com antena de rastreamento."),
    ("ext_bala_magica_antena", "BALA MÁGICA + ANTENA", "Bala mágica com antena de rastreamento."),
]


def svg(fid: str) -> str:
    with open(os.path.join(ICONS, fid + ".svg"), encoding="utf-8") as f:
        t = f.read()
    return t.replace('width="64" height="64"', 'width="28" height="28"')


def card(fn, active=False, has_antena=False):
    fid, name = fn[0], fn[1]
    state = (
        '<span class="badge solid"><i class="dot"></i>ATIVA</span>'
        '<span class="note">Injetada</span>'
        if active
        else '<span class="badge"><i class="dot"></i>DISPONÍVEL</span>'
    )
    cls = "card active" if active else "card"
    switch = '<span class="sw on"></span>' if active else '<span class="sw"></span>'
    return f'''<article class="{cls}">
      <div class="tile">{svg(fid)}</div>
      <div class="txt">
        <div class="name">{name}</div>
        <div class="state">{state}</div>
      </div>
      {switch}
    </article>'''


def frame(label, subtitle, group, active_id, active_group, active_name, notice=False):
    """group: 0 SOMENTE HS, 1 HS + ANTENA."""
    items = HS if group == 0 else ANTENA
    cards = "".join(card(fn, active=(fn[0] == active_id)) for fn in items)
    dot_hs = '<i class="adot" style="left:calc(50% + 43px);top:50%;transform:translateY(-50%)"></i>' \
        if active_group == 0 else ""
    dot_an = '<i class="adot" style="left:calc(50% + 60px);top:50%;transform:translateY(-50%)"></i>' \
        if active_group == 1 else ""
    ind = 'left:4px;' if group == 0 else 'left:calc(50% + 2px);'
    sel_hs = " sel" if group == 0 else ""
    sel_an = " sel" if group == 1 else ""
    notice_html = ""
    if notice:
        notice_html = f'''<div class="notice">
          <div class="nic"><i class="ndot"></i></div>
          <div class="ntxt"><div class="ntitle">Função ativa em SOMENTE HS</div>
          <div class="nmsg">{active_name} está ativa. Toque para ver esse grupo.</div></div>
          <div class="naction">Ver grupo</div>
        </div>'''
    body = "".join([cards]) if not notice else cards
    return f'''<section class="frame">
      <div class="flabel"><b>{label}</b><span>{subtitle}</span></div>
      <div class="phone">
        <div class="topbar">
          <div class="word">EXTERNAL IOS</div><div class="sp"></div>
          <div class="pill"><i class="pdot"></i>ATIVA</div>
          <div class="refresh"><svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="#fff" stroke-width="1.7" stroke-linecap="round"><path d="M20 12a8 8 0 1 1-2.3-5.6"/><path d="M20 4v5h-5"/></svg></div>
        </div>
        <div class="eyebrow"><span>FUNÇÕES EXTERNAS</span><i></i></div>
        <h1>Escolha sua função</h1>
        <div class="hint"><svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="rgba(255,255,255,.52)" stroke-width="1.8"><circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5v.5"/></svg>Feche o Free Fire antes de ativar.</div>
        <div class="seg"><div class="ind" style="{ind}"></div>
          <div class="segbtn{sel_hs}">SOMENTE HS{dot_hs}</div>
          <div class="segbtn{sel_an}">HS + ANTENA{dot_an}</div>
        </div>
        {notice_html}
        <div class="cards">{body}</div>
        <div class="trust"><svg viewBox="0 0 24 24" width="11" height="11" fill="#fff" opacity=".52"><path d="M12 2a4 4 0 0 0-4 4v3H7a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h10a1 1 0 0 0 1-1V10a1 1 0 0 0-1-1h-1V6a4 4 0 0 0-4-4Zm-2 7V6a2 2 0 1 1 4 0v3h-4Z"/></svg>O arquivo original do Free Fire é preservado e restaurado ao desativar.</div>
        <div class="tabbar"><div class="tab sel">⌂ <span>Início</span></div><div class="tab">◷ <span>BYPASS</span></div><div class="tab">◯ <span>Conta</span></div></div>
      </div>
    </section>'''


HTML = '''<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<title>EXTERNAL IOS — Início task-73</title>
<style>
  :root { --fg:#fff; --sec:rgba(255,255,255,.68); --ter:rgba(255,255,255,.52); --line:rgba(255,255,255,.12); }
  * { box-sizing:border-box; }
  html,body { margin:0; background:#050505; color:var(--fg); font-family:"Segoe UI",-apple-system,system-ui,sans-serif; }
  .wrap { width:1400px; padding:30px 34px 26px; }
  .head { display:flex; justify-content:space-between; align-items:flex-end; border-bottom:1px solid var(--line); padding-bottom:16px; margin-bottom:20px; }
  .kicker { font-size:11px; letter-spacing:2.2px; color:var(--ter); text-transform:uppercase; margin-bottom:6px; }
  .title { font-size:24px; font-weight:700; letter-spacing:5.5px; }
  .meta { font-family:ui-monospace,Consolas,monospace; font-size:11px; color:var(--ter); text-align:right; line-height:1.7; }
  .row { display:flex; gap:22px; align-items:flex-start; }
  .flabel { display:flex; justify-content:space-between; gap:10px; font-size:11px; color:var(--ter); margin:0 2px 8px; letter-spacing:.3px; white-space:nowrap; }
  .flabel b { color:#fff; font-size:12px; letter-spacing:.4px; }
  .phone { width:390px; background:radial-gradient(120% 80% at 50% 0%, #0c0c0c 0%, #050505 55%, #020202 100%); border:1px solid rgba(255,255,255,.10); border-radius:38px; padding:20px 16px 0; overflow:hidden; box-shadow:0 30px 80px -40px rgba(255,255,255,.18); }
  .topbar { height:44px; display:flex; align-items:center; gap:8px; }
  .word { font-size:15px; font-weight:700; letter-spacing:3.2px; white-space:nowrap; }
  .sp { flex:1; }
  .pill { height:26px; display:flex; align-items:center; gap:6px; border:1px solid rgba(255,255,255,.22); border-radius:999px; padding:0 10px; font-size:10.5px; font-weight:700; letter-spacing:1.2px; }
  .pdot { width:6px; height:6px; border-radius:50%; background:#fff; }
  .refresh { width:32px; height:32px; display:grid; place-items:center; border-radius:50%; border:1px solid rgba(255,255,255,.12); }
  .eyebrow { display:flex; align-items:center; gap:8px; margin-top:14px; font-size:11px; font-weight:600; letter-spacing:2.1px; color:rgba(255,255,255,.52); }
  .eyebrow i { flex:1; height:1px; background:rgba(255,255,255,.10); }
  h1 { margin:8px 0 8px; font-size:31px; line-height:1.12; font-weight:700; letter-spacing:-.4px; }
  .hint { display:flex; align-items:center; gap:5px; font-size:12.5px; color:rgba(255,255,255,.52); margin-bottom:14px; }
  .seg { position:relative; height:48px; display:flex; padding:4px; border-radius:24px; background:rgba(255,255,255,.055); border:1px solid rgba(255,255,255,.16); }
  .seg .ind { position:absolute; top:4px; bottom:4px; width:calc(50% - 6px); border-radius:20px; background:#fff; box-shadow:0 3px 7px rgba(0,0,0,.28); }
  .segbtn { flex:1; position:relative; z-index:1; display:flex; align-items:center; justify-content:center; font-size:12.5px; font-weight:600; letter-spacing:.9px; color:rgba(255,255,255,.68); }
  .segbtn.sel { color:#050505; }
  .adot { position:absolute; width:6px; height:6px; border-radius:50%; background:#fff; }
  .segbtn.sel .adot { background:#050505; }
  .cards { display:flex; flex-direction:column; gap:12px; margin-top:14px; }
  .card { position:relative; display:flex; gap:14px; padding:16px; border-radius:22px; border:1px solid rgba(255,255,255,.10); background:radial-gradient(120% 130% at 0% 0%, rgba(255,255,255,.05), transparent 55%), linear-gradient(180deg, rgba(20,20,20,.94), rgba(10,10,10,.96)); }
  .card.active { border-color:rgba(255,255,255,.55); box-shadow:0 0 0 1px rgba(255,255,255,.08), 0 22px 50px -32px rgba(255,255,255,.4); }
  .tile { width:52px; height:52px; flex:none; border-radius:16px; border:1px solid rgba(255,255,255,.16); background:radial-gradient(circle at 36% 28%, rgba(255,255,255,.17), rgba(255,255,255,.03) 62%); display:grid; place-items:center; }
  .card.active .tile { border-color:rgba(255,255,255,.5); background:radial-gradient(circle at 36% 28%, rgba(255,255,255,.26), rgba(255,255,255,.05) 62%); }
  .txt { flex:1; min-width:0; padding-right:60px; }
  .name { font-size:17.5px; line-height:1.24; font-weight:600; letter-spacing:.1px; }
  .state { display:flex; align-items:center; gap:8px; margin-top:10px; }
  .badge { display:inline-flex; align-items:center; gap:5px; height:20px; padding:0 8px; border-radius:999px; border:1px solid rgba(255,255,255,.22); font-size:9.5px; font-weight:700; letter-spacing:1px; }
  .badge.solid { background:#fff; color:#050505; border-color:#fff; }
  .dot { width:5px; height:5px; border-radius:50%; background:currentColor; }
  .note { font-size:10.5px; color:rgba(255,255,255,.52); }
  .sw { position:absolute; right:12px; top:50%; transform:translateY(-50%); width:52px; height:32px; border-radius:16px; background:rgba(255,255,255,.12); border:1px solid rgba(255,255,255,.2); }
  .sw:after { content:""; position:absolute; top:3px; left:3px; width:24px; height:24px; border-radius:50%; background:#fff; }
  .sw.on { background:#fff; }
  .sw.on:after { left:23px; background:#050505; }
  .notice { display:flex; align-items:center; gap:10px; margin-top:12px; padding:10px 12px; border-radius:16px; border:1px solid rgba(255,255,255,.12); background:rgba(255,255,255,.04); }
  .nic { width:32px; height:32px; flex:none; border-radius:50%; display:grid; place-items:center; background:rgba(255,255,255,.06); border:1px solid rgba(255,255,255,.10); }
  .ndot { width:7px; height:7px; border-radius:50%; background:#fff; }
  .ntxt { flex:1; min-width:0; }
  .ntitle { font-size:12.5px; font-weight:600; }
  .nmsg { font-size:11.5px; color:rgba(255,255,255,.52); margin-top:2px; line-height:1.3; }
  .naction { flex:none; font-size:11px; font-weight:700; letter-spacing:.6px; padding:8px 10px; border-radius:999px; border:1px solid rgba(255,255,255,.22); color:#fff; }
  .trust { display:flex; gap:5px; justify-content:center; align-items:flex-start; text-align:center; font-size:11.5px; line-height:1.3; color:rgba(255,255,255,.52); margin:16px 4px 10px; }
  .tabbar { height:64px; margin:0 -16px; border-top:1px solid rgba(255,255,255,.08); background:rgba(8,8,8,.94); display:flex; align-items:center; justify-content:center; gap:4px; border-radius:0 0 38px 38px; }
  .tab { width:106px; height:44px; border-radius:22px; display:flex; align-items:center; justify-content:center; gap:5px; font-size:10.5px; font-weight:600; letter-spacing:.4px; color:rgba(255,255,255,.5); }
  .tab.sel { background:#fff; color:#050505; }
  .foot { display:flex; justify-content:space-between; margin-top:20px; font-size:11px; color:rgba(255,255,255,.46); font-family:ui-monospace,Consolas,monospace; }
</style></head><body><div class="wrap">
  <div class="head"><div><div class="kicker">EXTERNAL IOS · Início · task-73</div><div class="title">SOMENTE HS × HS + ANTENA</div></div>
  <div class="meta">mesma aba Início · separador inline · sem nova aba<br>SOMENTE HS: mira minimalista · HS + ANTENA: antena de transmissão (sem mira)<br>cards sem descrição (só nome + estado) · mock estático 390 px · P&B</div></div>
  <div class="row">{frames}</div>
  <div class="foot"><span>Pílula do segmento desliza (mola 0,32 s) · cards entram em fade+slide (0,30 s, cascata 0,035 s) · “Ver grupo” troca e rola até a ativa · sem descrição nos cards</span>
  <span>EXTERNAL IOS 1.2.4 (20) · task-73</span></div>
</div></body></html>'''


def main():
    frames = "".join([
        frame("A · SOMENTE HS (default)", "mira minimalista · HS ALTO ativa",
              0, "ext_hs_alto", 0, "HS ALTO", notice=False),
        frame("B · HS + ANTENA", "antena (sem mira) · HS ALTO + ANTENA ativa",
              1, "ext_hs_alto_antena", 1, "HS ALTO + ANTENA", notice=False),
        frame("C · ativa no outro grupo", "HS + ANTENA visível · ativa em SOMENTE HS",
              1, None, 0, "HS ALTO", notice=True),
    ])
    with open(OUT_HTML, "w", encoding="utf-8") as f:
        f.write(HTML.replace("{frames}", frames))

    from playwright.sync_api import sync_playwright

    html = "file:///" + OUT_HTML.replace("\\", "/")
    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        ctx = b.new_context(viewport={"width": 1400, "height": 900}, device_scale_factor=1)
        pg = ctx.new_page()
        pg.goto(html, wait_until="networkidle")
        pg.wait_for_timeout(250)
        h = pg.evaluate("document.documentElement.scrollHeight")
        ctx.close()
        ctx = b.new_context(viewport={"width": 1400, "height": h}, device_scale_factor=1)
        pg = ctx.new_page()
        pg.goto(html, wait_until="networkidle")
        pg.wait_for_timeout(250)
        pg.screenshot(path=OUT_PNG, full_page=True)
        b.close()
    print("wrote", OUT_HTML, "and", OUT_PNG)


if __name__ == "__main__":
    main()
