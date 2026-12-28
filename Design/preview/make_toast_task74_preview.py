#!/usr/bin/env python3
"""task-74 — folha de prova do toast compacto e do fluxo de acesso sem duplicata.

Gera `toast-task74-preview.html` (aqui) e `../Mockups/toast-task74-preview.png`
(1400 px, fundo escuro):

  ANTES  — pill escuro 22 r, ~40 pt, 13,5 pt, bottom −14 (atrás da tab bar flutuante).
  DEPOIS — cápsula branca 32 pt, raio 16, texto 12,5 semibold, ícone 12,5,
           padding 13/6, bottom −76 (8 pt acima da tab bar).
  Variações de ícone contextual + regras de idempotência/dedupe do showToast e
  do fluxo de acesso (Início = banner + pulso, sem toast duplicado; Conta = 1 toast).

Mock estático (HTML/CSS/SVG) para revisão visual; a implementação é
`EXTheme.m` (showToast) + `EXHomeViewController.m` / `EXAccountViewController.m`.
"""
from __future__ import annotations

import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_HTML = os.path.join(HERE, "toast-task74-preview.html")
OUT_PNG = os.path.join(os.path.dirname(HERE), "Mockups", "toast-task74-preview.png")

CHECK = ('<svg viewBox="0 0 24 24" width="12.5" height="12.5" fill="none" stroke="currentColor" '
         'stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="m5 12.5 4.5 4.5L19 7"/></svg>')
REFRESH = ('<svg viewBox="0 0 24 24" width="12.5" height="12.5" fill="none" stroke="currentColor" '
           'stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M20 12a8 8 0 1 1-2.35-5.65"/>'
           '<path d="M20 3.8v5h-5"/></svg>')
COPY = ('<svg viewBox="0 0 24 24" width="12.5" height="12.5" fill="none" stroke="currentColor" '
        'stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="8.5" y="8.5" width="11" height="12" rx="2.5"/>'
        '<path d="M15.5 8.5V6a2.5 2.5 0 0 0-2.5-2.5H6A2.5 2.5 0 0 0 3.5 6v8A2.5 2.5 0 0 0 6 16.5h2.5"/></svg>')
WARN = ('<svg viewBox="0 0 24 24" width="12.5" height="12.5" fill="none" stroke="currentColor" '
        'stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3.2 22 20.3H2Z"/>'
        '<path d="M12 9.5v4.7M12 17.1v.2"/></svg>')


def capsule(icon: str, text: str, extra: str = "") -> str:
    return (f'<span class="capsule" style="{extra}">{icon}<span>{text}</span></span>')


HTML = '''<!doctype html><html lang="pt-BR"><head><meta charset="utf-8">
<title>EXTERNAL IOS — toast task-74</title>
<style>
  :root { --fg:#fff; --sec:rgba(255,255,255,.68); --ter:rgba(255,255,255,.46); --line:rgba(255,255,255,.12); }
  * { box-sizing:border-box; }
  html,body { margin:0; background:#050505; color:var(--fg); font-family:"Segoe UI",-apple-system,system-ui,sans-serif; }
  .wrap { width:1400px; padding:30px 34px 28px; }
  .head { display:flex; justify-content:space-between; align-items:flex-end; border-bottom:1px solid var(--line); padding-bottom:16px; margin-bottom:20px; }
  .kicker { font-size:11px; letter-spacing:2.2px; color:var(--ter); text-transform:uppercase; margin-bottom:6px; }
  .title { font-size:24px; font-weight:700; letter-spacing:5.5px; }
  .meta { font-family:ui-monospace,Consolas,monospace; font-size:11px; color:var(--ter); text-align:right; line-height:1.7; }
  .row { display:flex; gap:22px; }
  .panel { flex:1; min-width:0; background:radial-gradient(120% 90% at 50% 0%, #101010, #060606 70%); border:1px solid rgba(255,255,255,.10); border-radius:28px; padding:16px 18px 18px; }
  .ptitle { display:flex; justify-content:space-between; align-items:center; margin-bottom:10px; }
  .ptitle b { font-size:12px; letter-spacing:1.3px; }
  .ptitle span { font-family:ui-monospace,Consolas,monospace; font-size:10.5px; color:var(--ter); }
  .scene { position:relative; height:236px; border-radius:22px; overflow:hidden; border:1px solid rgba(255,255,255,.07); background:radial-gradient(110% 80% at 50% 0%, #0c0c0c, #040404 70%); }
  .hintline { position:absolute; top:22px; left:0; right:0; text-align:center; font-size:11.5px; color:rgba(255,255,255,.38); }
  .tabbar { position:absolute; left:50%; transform:translateX(-50%); bottom:10px; width:336px; height:58px; border-radius:29px; border:1px solid rgba(255,255,255,.12); background:linear-gradient(180deg, rgba(25,25,25,.985), rgba(9,9,9,.99)); display:flex; align-items:center; justify-content:center; gap:4px; z-index:3; }
  .tab { width:106px; height:44px; border-radius:22px; display:flex; align-items:center; justify-content:center; gap:5px; font-size:10.5px; font-weight:600; letter-spacing:.4px; color:rgba(255,255,255,.5); }
  .tab.sel { background:#fff; color:#050505; }
  .oldtoast { position:absolute; left:50%; transform:translateX(-50%); bottom:14px; height:40px; padding:0 16px; border-radius:22px; background:rgba(19,19,19,.97); border:1px solid rgba(255,255,255,.22); display:flex; align-items:center; gap:7px; font-size:13.5px; font-weight:600; z-index:4; }
  .oldtoast svg { width:14px; height:14px; }
  .newtoast { position:absolute; left:50%; transform:translateX(-50%); bottom:76px; height:32px; padding:0 13px; border-radius:16px; background:#fff; color:#050505; display:flex; align-items:center; gap:6px; font-size:12.5px; font-weight:600; box-shadow:0 6px 20px rgba(0,0,0,.5); z-index:4; white-space:nowrap; }
  .newtoast svg { width:12.5px; height:12.5px; }
  .measure { position:absolute; right:20px; bottom:86px; font-family:ui-monospace,Consolas,monospace; font-size:10px; color:rgba(255,255,255,.42); text-align:right; line-height:1.65; z-index:5; }
  .bracket { position:absolute; left:50%; transform:translateX(-50%); bottom:66px; width:1px; height:8px; background:rgba(255,255,255,.3); z-index:2; }
  .arrowlabel { position:absolute; left:20px; bottom:22px; font-family:ui-monospace,Consolas,monospace; font-size:10px; color:rgba(255,255,255,.42); line-height:1.6; }
  .cap { font-size:11px; color:var(--ter); margin-top:10px; line-height:1.5; }
  h2 { font-size:12px; letter-spacing:2px; color:rgba(255,255,255,.6); font-weight:600; margin:24px 0 12px; }
  .variants { display:flex; gap:14px; align-items:center; flex-wrap:wrap; background:#0a0a0a; border:1px solid rgba(255,255,255,.08); border-radius:20px; padding:18px 20px; }
  .capsule { display:inline-flex; align-items:center; gap:6px; height:32px; padding:0 13px; border-radius:16px; background:#fff; color:#050505; font-size:12.5px; font-weight:600; box-shadow:0 6px 20px rgba(0,0,0,.45); white-space:nowrap; }
  .capsule svg { flex:none; }
  .capsule.ghost { background:rgba(255,255,255,.08); color:#fff; border:1px solid rgba(255,255,255,.16); box-shadow:none; }
  .notes { display:flex; gap:14px; }
  .note { flex:1; background:#0a0a0a; border:1px solid rgba(255,255,255,.08); border-radius:18px; padding:14px 16px; }
  .note > b { display:block; font-size:11.5px; letter-spacing:.9px; margin-bottom:5px; }
  .note p { margin:0; font-size:11.5px; line-height:1.55; color:rgba(255,255,255,.56); }
  .note p b { display:inline; font-size:inherit; letter-spacing:0; margin:0; color:#fff; }
  .foot { display:flex; justify-content:space-between; margin-top:20px; font-family:ui-monospace,Consolas,monospace; font-size:10.5px; color:rgba(255,255,255,.4); }
</style></head><body><div class="wrap">
  <div class="head"><div><div class="kicker">EXTERNAL IOS · task-74 · 1.2.4 (20)</div><div class="title">TOAST &amp; ACESSO</div></div>
  <div class="meta">toast compacto: 32 pt · raio 16 · texto 12,5 semibold · ícone 12,5<br>acima da tab bar flutuante (−76 do safeArea) · monocromático<br>idempotente: 1 instância, dedupe 1,2 s, timer por geração</div></div>

  <div class="row">
    <section class="panel">
      <div class="ptitle"><b>ANTES</b><span>pill escuro · 22 r · ~40 pt · 13,5 pt · bottom −14</span></div>
      <div class="scene">
        <div class="hintline">tab bar flutuante 336 × 58 · bottom −10</div>
        <div class="oldtoast">''' + CHECK + '''<span>Acesso pronto</span></div>
        <div class="tabbar"><div class="tab sel">⌂ <span>Início</span></div><div class="tab">◷ <span>BYPASS</span></div><div class="tab">◯ <span>Conta</span></div></div>
      </div>
      <div class="cap">O pill escuro antigo: 22 pt de raio, ~40 pt de altura, 13,5 pt, padding 16/10 — e <b>bottom −14</b> (safeArea), atrás/sobre a tab bar flutuante. Além disso era removido/recriado a cada chamada (“some e reaparece”) e sem dedupe.</div>
    </section>
    <section class="panel">
      <div class="ptitle"><b>DEPOIS</b><span>cápsula branca · 32 pt · 16 r · 12,5 pt · bottom −76</span></div>
      <div class="scene">
        <div class="hintline">8 pt acima da tab bar · sem cobrir os botões</div>
        <div class="newtoast">''' + CHECK + '''<span>Acesso pronto</span></div>
        <div class="bracket"></div>
        <div class="measure">altura 32 · raio 16<br>padding 13 / 6 · ícone 12,5<br>shadow 0 4 10 · .30<br>fade-in 0,22 s · out 0,18 s</div>
        <div class="tabbar"><div class="tab sel">⌂ <span>Início</span></div><div class="tab">◷ <span>BYPASS</span></div><div class="tab">◯ <span>Conta</span></div></div>
      </div>
      <div class="cap">Mesmo toque, <b>uma única cápsula branca discreta</b> acima da tab bar. Some com fade de 0,18 s depois de 2,0 s; se o mesmo texto chegar de novo em até 1,2 s, o timer é renovado <b>sem remover/recriar</b>.</div>
    </section>
  </div>

  <h2>VARIAÇÕES — ÍCONE CONTEXTUAL (MESMA CÁPSULA)</h2>
  <div class="variants">
    ''' + capsule(CHECK, "Acesso pronto") + '''
    ''' + capsule(REFRESH, "Atualizado agora") + '''
    ''' + capsule(COPY, "Key copiada") + '''
    ''' + capsule(WARN, "Não foi possível abrir o Safari.") + '''
    <span class="cap" style="margin:0 0 0 4px">ícone = contexto do texto (check / refresh / copy / alerta) · 12,5 pt</span>
  </div>

  <h2>FLUXO DE ACESSO — UMA CONFIRMAÇÃO POR EVENTO</h2>
  <div class="notes">
    <div class="note"><b>INÍCIO · SEM TOAST DUPLICADO</b><p>O banner já vira “Acesso pronto” (+ tag PRONTO). O toast “Acesso pronto” que saía no completion foi <b>removido</b>; no lugar, o banner dá um pulso suave 1,015 → 1,0 (0,16 s + mola 0,26 s) e um anúncio VoiceOver — só quando <i>passa</i> a Ready.</p></div>
    <div class="note"><b>CONTA · UM ÚNICO TOAST</b><p>Conta não tem banner de acesso; no caminho do carrier o toast “Acesso pronto” continua — com guarda de 3 s (`_lastAccessReadyToastAt`), então completion repetido/toque duplo não pisca. O overlay “ACESSO ATIVADO” segue único.</p></div>
    <div class="note"><b>showToast · IDEMPOTENTE</b><p>Uma instância viva é <b>reutilizada</b>: mesma mensagem → renova o timer (sem animação); mensagem nova → troca o texto/ícone na mesma cápsula + pulso de 1,035. Geração mais nova vence o timer antigo; nunca dois pills concorrentes.</p></div>
  </div>

  <div class="foot"><span>Reduzir Movimento: sem slide/pulso/pulso de escala (só estado final) · VoiceOver: accessibilityLabel = texto + anúncio único</span><span>EXTERNAL IOS · task-74 · mock estático</span></div>
</div></body></html>'''


def main():
    with open(OUT_HTML, "w", encoding="utf-8") as f:
        f.write(HTML)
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
