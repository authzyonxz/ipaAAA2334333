#!/usr/bin/env python3
"""Wireframe anotado do Login minimalista (task-34) → Design/Mockups/ex-login-minimal-wireframe.png.
Coordenadas em pt (390×844). Uso: python3 make_login_wireframe.py
"""
from __future__ import annotations
import os
from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "Mockups", "ex-login-minimal-wireframe.png")

HTML = r"""<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><style>
* { box-sizing: border-box; margin: 0; padding: 0; }
html, body { background: #0b0b0b; color: #fff; font-family: "Segoe UI", system-ui, sans-serif; }
.wrap { position: relative; width: 1400px; height: 1260px; overflow: hidden; background: radial-gradient(70% 60% at 20% 0%, #151515, #0b0b0b 70%); }
.head { position: absolute; left: 52px; top: 34px; }
.head .k { font: 10px ui-monospace, Consolas, monospace; letter-spacing: 2.4px; color: rgba(255,255,255,.45); margin-bottom: 7px; }
.head h1 { font-size: 28px; font-weight: 700; letter-spacing: .3px; }
.head p { margin-top: 6px; font-size: 12.5px; color: rgba(255,255,255,.55); }
.meta { position: absolute; right: 52px; top: 40px; text-align: right; font: 11px ui-monospace, Consolas, monospace; line-height: 1.7; color: rgba(255,255,255,.42); }
.phone { position: absolute; left: 58px; top: 116px; width: 390px; height: 844px; border-radius: 40px; border: 1px solid rgba(255,255,255,.28); background: #070707; }
.safetop { position: absolute; left: 1px; top: 1px; width: 388px; height: 47px; background: rgba(255,255,255,.035); border-bottom: 1px dashed rgba(255,255,255,.10); border-radius: 39px 39px 0 0; }
.safebot { position: absolute; left: 1px; bottom: 1px; width: 388px; height: 34px; background: rgba(255,255,255,.035); border-top: 1px dashed rgba(255,255,255,.10); border-radius: 0 0 39px 39px; }
.sl { position: absolute; left: 10px; font: 9px ui-monospace, Consolas, monospace; color: rgba(255,255,255,.4); letter-spacing: .4px; }
.wordmark { position: absolute; left: 0; width: 390px; top: 77px; text-align: center; font-size: 24px; font-weight: 700; letter-spacing: 5.5px; text-indent: 5.5px; text-shadow: 0 0 18px rgba(255,255,255,.25); }
.stage { position: absolute; left: 20px; top: 106px; height: 704px; width: 2px; border-left: 1px dashed rgba(255,255,255,.28); }
.stage::before, .stage::after { content: ""; position: absolute; left: -4px; width: 10px; height: 1px; background: rgba(255,255,255,.5); }
.stage::before { top: 0; } .stage::after { bottom: 0; }
.centerline { position: absolute; left: 0; width: 390px; top: 458px; border-top: 1px dashed rgba(255,255,255,.38); }
.centerline span { position: absolute; right: 8px; top: -16px; font: 9px ui-monospace, Consolas, monospace; color: rgba(255,255,255,.62); background: #0b0b0b; padding: 1px 5px; }
.card { position: absolute; left: 16px; top: 347px; width: 358px; height: 222px; border-radius: 28px; border: 1.5px solid rgba(255,255,255,.62); background: rgba(255,255,255,.045); box-shadow: 0 22px 50px -28px #000; }
.card .dim { position: absolute; left: 20px; top: -22px; font: 9px ui-monospace, Consolas, monospace; color: rgba(255,255,255,.66); letter-spacing: .3px; }
.h1 { position: absolute; left: 24px; right: 24px; top: 24px; height: 34px; display: flex; align-items: center; justify-content: center; font-size: 28px; font-weight: 700; letter-spacing: -.3px; }
.field { position: absolute; left: 24px; top: 76px; width: 310px; height: 56px; border-radius: 16px; border: 1px dashed rgba(255,255,255,.5); background: rgba(0,0,0,.35); display: flex; align-items: center; padding-left: 16px; font: 600 17px ui-monospace, Consolas, monospace; letter-spacing: 1.2px; color: rgba(255,255,255,.55); gap: 10px; }
.field .kico { width: 18px; height: 18px; border-radius: 50%; border: 1.5px solid rgba(255,255,255,.55); position: relative; }
.field .kico::after { content: ""; position: absolute; left: 8px; top: 8px; width: 12px; height: 1.5px; background: rgba(255,255,255,.55); transform: rotate(45deg); transform-origin: left; }
.btn { position: absolute; left: 24px; top: 144px; width: 310px; height: 54px; border-radius: 27px; background: #fff; color: #050505; display: flex; align-items: center; justify-content: center; gap: 8px; font-size: 16px; font-weight: 600; }
.dimr { position: absolute; font: 9px ui-monospace, Consolas, monospace; color: rgba(255,255,255,.6); white-space: nowrap; }
.dimr::before { content: ""; position: absolute; height: 1px; background: rgba(255,255,255,.32); }
/* anotações à direita do phone */
.anno { position: absolute; left: 478px; font: 10px ui-monospace, Consolas, monospace; color: rgba(255,255,255,.68); line-height: 1.55; }
.anno b { color: #fff; font-weight: 600; }
.anno .t { color: rgba(255,255,255,.4); }
.anno::before { content: ""; position: absolute; left: -30px; top: 7px; width: 24px; height: 1px; background: rgba(255,255,255,.28); }
/* painel direito */
.panel { position: absolute; left: 800px; top: 116px; width: 552px; }
.sec { margin-bottom: 17px; }
.sec h2 { font: 10px ui-monospace, Consolas, monospace; letter-spacing: 2px; color: rgba(255,255,255,.45); margin-bottom: 8px; }
.sec p, .sec li { font-size: 12.5px; line-height: 1.55; color: rgba(255,255,255,.72); }\n.sec p { margin-bottom: 4px; }
.sec b { color: #fff; font-weight: 600; }
.sec ul { list-style: none; }
.sec li { padding-left: 14px; position: relative; }
.sec li::before { content: "—"; position: absolute; left: 0; color: rgba(255,255,255,.35); }
table { border-collapse: collapse; width: 100%; }
td { padding: 4px 0; border-bottom: 1px solid rgba(255,255,255,.07); font-size: 12px; vertical-align: top; }
td:first-child { width: 190px; color: rgba(255,255,255,.55); }
td:last-child { color: rgba(255,255,255,.9); }
td code { font-family: ui-monospace, Consolas, monospace; font-size: 11px; }
.two { display: block; }
.two .sec { flex: none; }
.note { margin-top: 4px; padding: 9px 11px; border: 1px solid rgba(255,255,255,.16); border-radius: 10px; font-size: 11.5px; line-height: 1.5; color: rgba(255,255,255,.66); background: rgba(255,255,255,.03); }
.note b { color: #fff; }
.foot { position: absolute; left: 52px; bottom: 24px; font: 10px ui-monospace, Consolas, monospace; color: rgba(255,255,255,.32); letter-spacing: .3px; }
</style></head><body><div class="wrap">
<div class="head"><div class="k">EXTERNAL IOS · TASK-34 · WIREFRAME DE MEDIDAS</div><h1>LOGIN MINIMALISTA</h1><p>Wordmark no topo + card da key centralizado na vertical. Só “Entre com sua key”, campo e botão.</p></div>
<div class="meta">390 × 844 pt (iPhone 13/14)<br>iPhone 16 (393×852): safe top 59 → card ≈357–579<br>medidas em pt · EXTheme/EXTextStyle</div>
<div class="phone">
  <div class="safetop"></div><div class="sl" style="top:18px">safe top 47</div>
  <div class="safebot"></div><div class="sl" style="bottom:11px">safe bottom 34</div>
  <div class="wordmark">EXTERNAL IOS</div>
  <div class="stage"></div>
  <div class="centerline"></div>
  <div class="card">
    <span class="dim">card 358 × 222 · centerY 458 → top 347 / bottom 569</span>
    <div class="h1">Entre com sua key</div>
    <div class="field"><span class="kico"></span>XXXX-XXXX-XXXX</div>
    <div class="btn">Entrar <span style="font-size:18px">→</span></div>
  </div>
</div>
<div class="anno" style="top: 128px"><span class="t">top</span> = safeTop + <b>30</b> → y 77<br><b>wordmark</b> 24 pt heavy · h≈29 · centerX</div>
<div class="anno" style="top: 262px"><b>stage</b> = brand.bottom (106) → safe.bottom (810)<br>h = 704 · <b>centerY = 458</b><br>card.centerY = stage.centerY</div>
<div class="anno" style="top: 406px">card <b>358 × 222</b> · x 16..374<br>raio <b>28</b> · padding <b>24</b><br><span class="t">(373–569 com borda; mock 2x: 345–570)</span></div>
<div class="anno" style="top: 492px">heading <b>28 bold</b> · center · h 34<br>gap heading→campo <b>18</b></div>
<div class="anno" style="top: 586px">campo <b>56</b> · raio 16 · ícone key 18<br>texto mono 17 semibold</div>
<div class="anno" style="top: 680px">gap campo→botão <b>12</b><br>botão <b>54</b> · raio 27 · “Entrar →”</div>
<div class="anno" style="top: 760px">bottom padding <b>24</b> · nada abaixo do card<br><span class="t">sem footer, sem nota, sem secure row</span></div>
<div class="anno" style="top: 866px">guardas: card.top ≥ 106 + <b>24</b> · card.bottom ≤ 810 − <b>24</b><br>com erro: card ≈ 290 e re-centraliza</div>

<div class="panel">
  <div class="sec"><h2>ESTRUTURA (topo → base)</h2>
    <ul>
      <li><b>Wordmark</b> <code>EXTERNAL IOS</code> — 24 heavy branco, centrado, top = safeTop + 30 (iPad: +56). Sem eyebrow/rule.</li>
      <li><b>Card</b> — <code>EXSurfaceStyleLoginCard</code>: raio 28, padding 24, borda .14, gradiente/glass atuais. Largura <b>358</b> (iPad 430).</li>
      <li><b>Heading</b> <code>Entre com sua key</code> — 28 bold, branco, centralizado, 1 linha, <code>.header</code>.</li>
      <li><b>Campo da key</b> — o existente (56 pt, raio 16, key icon 18, placeholder mono 17) sem label acima.</li>
      <li><b>Erro inline</b> (condicional) — mesmo <code>_errorView</code>, abaixo do campo, entre campo e botão.</li>
      <li><b>Botão</b> <code>Entrar →</code> — primário atual 54 pt, raio 27, loading “Entrando…”.</li>
    </ul>
    <div class="note"><b>Removidos:</b> eyebrow “ACESSO LICENCIADO”, “Acesse sua licença”, lead, “KEY DE ACESSO”/“12 caracteres”, secure row (cadeado/Keychain), “Ainda não tem uma key…”, footer/versão. (Versão/build ficam na Conta.)</div>
  </div>
  <div class="two">
    <div class="sec"><h2>MEDIDAS</h2>
      <table>
        <tr><td>Wordmark topo / altura</td><td>safeTop + <b>30</b> · h≈29 (iPhone 13/14 y 77–106)</td></tr>
        <tr><td>Stage (centralização)</td><td>brand.bottom → safe.bottom = <b>704</b>; centerY <b>458</b></td></tr>
        <tr><td>Card</td><td><b>358 × 222</b> · raio 28 · padding 24</td></tr>
        <tr><td>Heading</td><td>28 bold · h 34 · centro · gap <b>18</b></td></tr>
        <tr><td>Campo</td><td><b>56</b> · gap <b>12</b> ao botão</td></tr>
        <tr><td>Botão “Entrar →”</td><td><b>54</b> · raio 27</td></tr>
        <tr><td>Erro inline</td><td>margin-top <b>10</b> · ~54–58 h · gap <b>12</b> ao botão → card ≈ <b>290</b></td></tr>
        <tr><td>iPad / regular</td><td>card <b>430</b> · brandTop <b>56</b> · mesma stage/centerY</td></tr>
        <tr><td>360×800</td><td>card 328 (margem 16) · conteúdo 280 → heading cabe</td></tr>
      </table>
    </div>
    <div class="sec"><h2>ESTADOS & A11Y</h2>
      <ul>
        <li><b>Foco:</b> borda .58 + anel branco .08 (atual); teclado sobe → stage encolhe e o card sobe centrado; scroll libera se faltar espaço.</li>
        <li><b>Erro:</b> campo borda .50 + anel; banner inline “Key inválida…” entre campo e botão; card cresce e re-centraliza; anunciar (alert).</li>
        <li><b>Loading:</b> botão 54 “Entrando…” + spinner; campo desabilitado.</li>
        <li><b>Voz:</b> wordmark → heading (<code>.header</code>, alvo do screenChanged) → campo (“Key de acesso”; hint “Digite os 12 caracteres…”) → botão “Entrar”.</li>
        <li><b>Alvos:</b> campo 56, botão 54, raio 16/27. Contraste 20:1 título; placeholder .52 ≈ 5,7:1.</li>
        <li><b>Nada mais:</b> sem footer/nota; o tester não deve esperar “Ainda não tem uma key…” no Login.</li>
      </ul>
    </div>
  </div>
  <div class="sec"><h2>INÍCIO (task-34) — sem o lead</h2>
    <p>Remover a linha “Uma função ativa por vez. Feche o Free Fire antes de ativar, trocar ou desativar.”; <code>pagehead</code> = eyebrow + título. <b>Micro-hint de segurança</b> (recomendado, 1 linha, não o parágrafo): <code>ⓘ Feche o Free Fire antes de ativar.</code> — 12 pt, branco .52, ícone 12, gap 5, margin-top 6 depois do título. Spacing: eyebrow→título 8 · título→hint 6 · pagehead→acess banner <b>16</b>. Pagehead ≈ 84 pt (antes ≈108–124) → ganha ~24–40 pt. Sem hint: pagehead ≈ 60 pt e spacing 16. O resto (topbar, access banner, 8 cards, trust note, tab bar) fica igual. Ver <code>ex-home-minimal-iphone.png</code>.</p>
  </div>
</div>
<div class="foot">EXTERNAL IOS · task-34 · wireframe de apoio (design) · arquivos: Design/Mockups/ex-login-minimal-iphone.png · ex-login-minimal-erro-iphone.png · ex-home-minimal-iphone.png · preview HTML: Design/preview/external-ios-preview.html</div>
</div></body></html>"""


def main():
    tmp = os.path.join(os.path.dirname(HERE), "external-ios-preview.html")
    html_path = os.path.join(HERE, "login-minimal-wireframe.html")
    with open(html_path, "w", encoding="utf-8") as f:
        f.write(HTML)
    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        pg = b.new_page(viewport={"width": 1400, "height": 1280}, device_scale_factor=1)
        pg.goto("file:///" + html_path.replace("\\", "/"), wait_until="networkidle")
        pg.wait_for_timeout(400)
        pg.screenshot(path=OUT, full_page=True)
        b.close()
    print("wrote", OUT)


if __name__ == "__main__":
    main()
