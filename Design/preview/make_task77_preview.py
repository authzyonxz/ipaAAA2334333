#!/usr/bin/env python3
"""task-77 (1.2.6) — previews das NOTIFICAÇÕES de acesso e de função.

Gera 6 mockups novos em ../Mockups/ (390×845 @2x = 780×1690, como os mockups
anteriores) e a prancha antes × depois `task77-access-modais-antes-depois.png`:

  ex-access-liberar-notif-iphone.png    intro (2 botões)
  ex-access-ativando-notif-iphone.png   spinner + barra de progresso
  ex-access-ativado-notif-iphone.png    selo check + auto-dismiss 3,2 s
  ex-access-falha-notif-iphone.png      aviso + chip ROTA ALTERNATIVA + Continuar
  ex-modal-injetado-notif-iphone.png    tile mira + selo check + INJETADO COM SUCESSO
  ex-modal-desativado-notif-iphone.png  tile antena + restore + ORIGINAL RESTAURADO

A implementação real é `EXNotificationBanner.m` (presenter/notificação),
`EXAccessViewController.m` e `EXSuccessModal.m`; este HTML é um mock estático.
"""
from __future__ import annotations

import os

HERE = os.path.dirname(os.path.abspath(__file__))
MOCKUPS = os.path.join(os.path.dirname(HERE), "Mockups")
OUT_SHEET = os.path.join(MOCKUPS, "task77-access-modais-antes-depois.png")

CHECK = ('<svg viewBox="0 0 24 24" width="{s}" height="{s}" fill="none" stroke="currentColor" stroke-width="2.7" '
         'stroke-linecap="round" stroke-linejoin="round"><path d="m5 12.5 4.5 4.5L19 7"/></svg>')
POWER = ('<svg viewBox="0 0 24 24" width="{s}" height="{s}" fill="none" stroke="currentColor" stroke-width="2" '
         'stroke-linecap="round"><path d="M12 3v8.5"/><path d="M7.4 6.3a8 8 0 1 0 9.2 0"/></svg>')
TRIANGLE = ('<svg viewBox="0 0 24 24" width="{s}" height="{s}" fill="none" stroke="currentColor" stroke-width="1.9" '
            'stroke-linecap="round" stroke-linejoin="round"><path d="M12 3.2 22 20.3H2Z"/>'
            '<path d="M12 9.5v4.7M12 17.1v.2"/></svg>')
ARROW = ('<svg viewBox="0 0 24 24" width="{s}" height="{s}" fill="none" stroke="currentColor" stroke-width="2.2" '
         'stroke-linecap="round" stroke-linejoin="round"><path d="M4.5 12h15M13.5 6l6 6-6 6"/></svg>')
RESTORE = ('<svg viewBox="0 0 24 24" width="{s}" height="{s}" fill="none" stroke="currentColor" stroke-width="2.4" '
           'stroke-linecap="round" stroke-linejoin="round"><path d="M20 12a8 8 0 1 1-2.35-5.65"/>'
           '<path d="M20 3.8v5h-5"/></svg>')
SHIELD = ('<svg viewBox="0 0 24 24" width="{s}" height="{s}" fill="none" stroke="currentColor" stroke-width="2" '
          'stroke-linecap="round" stroke-linejoin="round"><path d="M12 2.6 19.5 5.4v6.1c0 4.3-3.1 7.6-7.5 9.5-4.4-1.9-7.5-5.2-7.5-9.5V5.4Z"/>'
          '<path d="m8.6 11.7 2.4 2.4 4.4-4.6"/></svg>')
HOME_ICON = ('<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.8" '
             'stroke-linecap="round" stroke-linejoin="round"><path d="M3.5 10.6 12 4l8.5 6.6V20a1 1 0 0 1-1 1h-5v-6h-5v6h-5a1 1 0 0 1-1-1Z"/></svg>')
CLOCK_ICON = ('<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.8" '
              'stroke-linecap="round"><circle cx="12" cy="12" r="8.6"/><path d="M12 7.3V12l3.3 2"/></svg>')
PERSON_ICON = ('<svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" stroke-width="1.8" '
               'stroke-linecap="round"><circle cx="12" cy="8.2" r="3.5"/><path d="M4.8 20c.6-3.6 3.4-5.7 7.2-5.7s6.6 2.1 7.2 5.7"/></svg>')

CROSSHAIR_SVG = ('<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="#fff" stroke-width="1.65" '
                 'stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="7.8"/>'
                 '<circle cx="12" cy="12" r="1.5" fill="#fff" stroke="none"/>'
                 '<path d="M12 1.1v3.4M12 19.5v3.4M1.1 12h3.4M19.5 12h3.4"/></svg>')
ANTENNA_SVG = ('<svg viewBox="0 0 24 24" width="22" height="22" fill="none" stroke="#fff" stroke-width="1.65" '
               'stroke-linecap="round" stroke-linejoin="round"><path d="M12 20.2V7.4"/>'
               '<path d="M12 19.2L8.5 22.2M12 19.2L15.5 22.2"/><path d="M9.3 20.8H14.7"/>'
               '<circle cx="12" cy="6.4" r="1.35" fill="#fff" stroke="none"/>'
               '<path d="M14.95 3.55a4.1 4.1 0 0 1 0 5.70M9.05 3.55a4.1 4.1 0 0 0 0 5.70"/>'
               '<path d="M17.32 1.26a7.4 7.4 0 0 1 0 10.28M6.68 1.26a7.4 7.4 0 0 0 0 10.28"/></svg>')

PHONE_CSS = '''
  * { box-sizing:border-box; }
  html,body { margin:0; }
  body { background:#050505; font-family:"Segoe UI",-apple-system,system-ui,sans-serif; color:#fff; }
  .phone { position:relative; width:390px; height:845px; overflow:hidden;
           background:radial-gradient(120% 70% at 50% 0%, #101010 0%, #070707 48%, #030303 100%); }
  .phone:after { content:""; position:absolute; inset:0; pointer-events:none;
                 background:radial-gradient(80% 42% at 50% 100%, rgba(255,255,255,.045), transparent 70%); }
  .status { height:47px; display:flex; align-items:flex-end; justify-content:space-between; padding:0 26px 6px; font-size:12.5px; font-weight:600; }
  .status .r { display:flex; gap:6px; align-items:center; opacity:.9; font-size:11px; letter-spacing:.5px; }
  .topbar { height:44px; display:flex; align-items:center; gap:8px; padding:0 16px; }
  .word { font-size:15px; font-weight:700; letter-spacing:3.2px; white-space:nowrap; }
  .sp { flex:1; }
  .pillstatus { height:26px; display:flex; align-items:center; gap:6px; border:1px solid rgba(255,255,255,.22); border-radius:999px; padding:0 10px; font-size:10.5px; font-weight:700; letter-spacing:1.2px; }
  .pdot { width:6px; height:6px; border-radius:50%; background:#fff; }
  .refresh { width:32px; height:32px; display:grid; place-items:center; border-radius:50%; border:1px solid rgba(255,255,255,.12); }
  .content { padding:0 16px; }
  .eyebrow { display:flex; align-items:center; gap:8px; margin-top:14px; font-size:11px; font-weight:600; letter-spacing:2.1px; color:rgba(255,255,255,.52); }
  .eyebrow i { flex:1; height:1px; background:rgba(255,255,255,.10); }
  h1 { margin:8px 0 8px; font-size:31px; line-height:1.12; font-weight:700; letter-spacing:-.4px; }
  .hint { display:flex; align-items:center; gap:5px; font-size:12.5px; color:rgba(255,255,255,.52); margin-bottom:14px; }
  .seg { position:relative; height:48px; display:flex; padding:4px; border-radius:24px; background:rgba(255,255,255,.055); border:1px solid rgba(255,255,255,.16); }
  .seg .ind { position:absolute; top:4px; bottom:4px; left:4px; width:calc(50% - 6px); border-radius:20px; background:#fff; }
  .segbtn { flex:1; position:relative; z-index:1; display:flex; align-items:center; justify-content:center; font-size:12.5px; font-weight:600; letter-spacing:.9px; color:rgba(255,255,255,.68); }
  .segbtn.sel { color:#050505; }
  .cards { display:flex; flex-direction:column; gap:12px; margin-top:14px; }
  .card { position:relative; display:flex; gap:14px; padding:16px; border-radius:22px; border:1px solid rgba(255,255,255,.10);
          background:radial-gradient(120% 130% at 0% 0%, rgba(255,255,255,.05), transparent 55%), linear-gradient(180deg, rgba(20,20,20,.94), rgba(10,10,10,.96)); }
  .card.active { border-color:rgba(255,255,255,.55); }
  .tile { width:52px; height:52px; flex:none; border-radius:16px; border:1px solid rgba(255,255,255,.16); background:radial-gradient(circle at 36% 28%, rgba(255,255,255,.17), rgba(255,255,255,.03) 62%); display:grid; place-items:center; }
  .card .txt { flex:1; padding-right:60px; }
  .card .name { font-size:17.5px; line-height:1.24; font-weight:600; }
  .card .state { display:flex; align-items:center; gap:8px; margin-top:10px; }
  .badge { display:inline-flex; align-items:center; gap:5px; height:20px; padding:0 8px; border-radius:999px; border:1px solid rgba(255,255,255,.22); font-size:9.5px; font-weight:700; letter-spacing:1px; }
  .badge.solid { background:#fff; color:#050505; border-color:#fff; }
  .dot { width:5px; height:5px; border-radius:50%; background:currentColor; }
  .note { font-size:10.5px; color:rgba(255,255,255,.52); }
  .sw { position:absolute; right:12px; top:50%; transform:translateY(-50%); width:52px; height:32px; border-radius:16px; background:rgba(255,255,255,.12); border:1px solid rgba(255,255,255,.2); }
  .sw:after { content:""; position:absolute; top:3px; left:3px; width:24px; height:24px; border-radius:50%; background:#fff; }
  .sw.on { background:#fff; }
  .sw.on:after { left:23px; background:#050505; }
  .tabbar { position:absolute; left:50%; transform:translateX(-50%); bottom:11px; width:336px; height:58px; border-radius:29px; border:1px solid rgba(255,255,255,.12); background:linear-gradient(180deg, rgba(25,25,25,.985), rgba(9,9,9,.99)); display:flex; align-items:center; justify-content:center; gap:4px; z-index:5; }
  .tab { width:106px; height:44px; border-radius:22px; display:flex; align-items:center; justify-content:center; gap:5px; font-size:10.5px; font-weight:600; letter-spacing:.4px; color:rgba(255,255,255,.5); }
  .tab.sel { background:#fff; color:#050505; }

  /* ---- NOTIFICATION BANNER (task-77) ---- */
  .banner { position:absolute; left:12px; right:12px; top:55px; z-index:20; padding:12px 14px 14px;
            border-radius:24px; border:1px solid rgba(255,255,255,.17);
            background:radial-gradient(120% 90% at 0% 0%, rgba(255,255,255,.10), transparent 60%), linear-gradient(180deg, rgba(27,27,27,.985), rgba(9,9,9,.99));
            box-shadow:0 18px 40px rgba(0,0,0,.65), 0 2px 0 rgba(255,255,255,.04) inset; }
  .brow { display:flex; gap:10px; align-items:flex-start; }
  .glyph { width:40px; height:40px; flex:none; position:relative; display:grid; place-items:center; }
  .ring { width:34px; height:34px; border-radius:50%; border:1.4px solid rgba(255,255,255,.42); display:grid; place-items:center; }
  .ring.spin { border-color:rgba(255,255,255,.22); position:relative; }
  .ring.spin:after { content:""; position:absolute; inset:-1.4px; border-radius:50%; border:2.2px solid transparent; border-top-color:#fff; border-right-color:#fff; transform:rotate(24deg); }
  .seal { width:34px; height:34px; border-radius:50%; display:grid; place-items:center; }
  .seal.success { background:#fff; color:#050505; box-shadow:0 0 0 1.3px rgba(255,255,255,.26), 0 0 0 3px rgba(255,255,255,.05); }
  .seal.warn { background:rgba(255,255,255,.07); border:1.4px solid rgba(255,255,255,.40); color:#fff; }
  .ftile { width:37px; height:37px; border-radius:11.5px; border:1.2px solid rgba(255,255,255,.24); background:rgba(255,255,255,.10); display:grid; place-items:center; }
  .fbadge { position:absolute; right:0; bottom:0; width:18px; height:18px; border-radius:50%; background:#fff; color:#050505; display:grid; place-items:center; }
  .txt { min-width:0; flex:1; }
  .ttl { font-size:15.5px; font-weight:600; line-height:1.24; letter-spacing:.2px; }
  .msg { font-size:12.5px; line-height:1.38; color:rgba(255,255,255,.68); margin-top:3px; }
  .chip { display:inline-flex; align-items:center; gap:5px; height:22px; padding:0 9px; border-radius:999px; border:1px solid rgba(255,255,255,.22); margin-top:7px; font-size:9px; font-weight:700; letter-spacing:1.1px; color:#fff; }
  .actions { display:flex; gap:8px; align-items:center; margin-top:10px; }
  .btn { height:44px; border-radius:22px; padding:0 14px; display:inline-flex; align-items:center; gap:6px; font-size:14.5px; font-weight:600; letter-spacing:.2px; }
  .btn.primary { background:#fff; color:#050505; }
  .btn.quiet { color:rgba(255,255,255,.68); padding:0 12px; }
  .btn.outline { background:rgba(255,255,255,.10); border:1px solid rgba(255,255,255,.22); color:#fff; }
  .progresstrack { height:4px; border-radius:2px; background:rgba(255,255,255,.11); margin-top:10px; position:relative; overflow:hidden; }
  .progresstrack i { position:absolute; top:0; bottom:0; left:33%; width:34%; border-radius:2px; background:rgba(255,255,255,.94); }
  .countdown { position:absolute; left:20px; right:44%; bottom:5px; height:2px; border-radius:1px; background:rgba(255,255,255,.46); }
'''

def svg(s: str, size: int = 16) -> str:
    return s.format(s=size)


def bg_cards(active: str | None = None, antenna: bool = False) -> str:
    items = ["HS ALTO", "HS PESCOÇO", "HS PEITO"]
    rows = []
    for name in items:
        is_active = (active == name)
        badge = ('<span class="badge solid"><i class="dot"></i>ATIVA</span><span class="note">Injetada</span>'
                 if is_active else '<span class="badge"><i class="dot"></i>DISPONÍVEL</span>')
        sw = '<span class="sw on"></span>' if is_active else '<span class="sw"></span>'
        tile_icon = ANTENNA_SVG if antenna else CROSSHAIR_SVG
        rows.append(f'''<article class="card{' active' if is_active else ''}"><div class="tile">{tile_icon}</div>
          <div class="txt"><div class="name">{name}{' + ANTENA' if antenna else ''}</div>
          <div class="state">{badge}</div></div>{sw}</article>''')
    return "".join(rows)


def screen(banner_html: str, active: str | None = None, antenna: bool = False) -> str:
    return f'''<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><style>{PHONE_CSS}</style></head><body>
<div class="phone">
  <div class="status"><span>9:41</span><span class="r">●●● 5G ▰</span></div>
  <div class="topbar"><div class="word">EXTERNAL IOS</div><div class="sp"></div>
    <div class="pillstatus"><i class="pdot"></i>ATIVA</div>
    <div class="refresh"><svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="#fff" stroke-width="1.7" stroke-linecap="round"><path d="M20 12a8 8 0 1 1-2.3-5.6"/><path d="M20 4v5h-5"/></svg></div>
  </div>
  <div class="content">
    <div class="eyebrow"><span>FUNÇÕES EXTERNAS</span><i></i></div>
    <h1>Escolha sua função</h1>
    <div class="hint">{svg('<svg viewBox="0 0 24 24" width="{s}" height="{s}" fill="none" stroke="rgba(255,255,255,.52)" stroke-width="1.8"><circle cx="12" cy="12" r="9"/><path d="M12 11v6M12 7.5v.5"/></svg>', 14)}Feche o Free Fire antes de ativar.</div>
    <div class="seg"><div class="ind"></div><div class="segbtn sel">SOMENTE HS</div><div class="segbtn">HS + ANTENA</div></div>
    <div class="cards">{bg_cards(active, antenna)}</div>
  </div>
  <div class="tabbar"><div class="tab sel">{HOME_ICON}<span>Início</span></div><div class="tab">{CLOCK_ICON}<span>BYPASS</span></div><div class="tab">{PERSON_ICON}<span>Conta</span></div></div>
  {banner_html}
</div></body></html>'''


def glyph_power() -> str:
    return f'<div class="glyph"><div class="ring">{svg(POWER, 17)}</div></div>'


def glyph_spinner() -> str:
    return '<div class="glyph"><div class="ring spin"></div></div>'


def glyph_success() -> str:
    return f'<div class="glyph"><div class="seal success">{svg(CHECK, 18)}</div></div>'


def glyph_warn() -> str:
    return f'<div class="glyph"><div class="seal warn">{svg(TRIANGLE, 16)}</div></div>'


def glyph_function(antenna: bool, restore: bool) -> str:
    inner = ANTENNA_SVG if antenna else CROSSHAIR_SVG
    bad = svg(RESTORE, 10) if restore else svg(CHECK, 10)
    return f'<div class="glyph"><div class="ftile">{inner}</div><div class="fbadge">{bad}</div></div>'


def banner(title: str, msg: str, glyph: str, extra: str = "", actions: str = "", progress: bool = False,
           countdown: bool = False, chip: str = "") -> str:
    chip_html = f'<div class="chip">{chip}</div>' if chip else ""
    prog = '<div class="progresstrack"><i></i></div>' if progress else ""
    act = f'<div class="actions">{actions}</div>' if actions else ""
    count = '<div class="countdown"></div>' if countdown else ""
    return f'''<div class="banner"><div class="brow">{glyph}<div class="txt"><div class="ttl">{title}</div><div class="msg">{msg}</div>{chip_html}</div></div>{prog}{act}{count}{extra}</div>'''


def build_screens() -> dict[str, str]:
    out: dict[str, str] = {}
    out["ex-access-liberar-notif-iphone"] = screen(banner(
        "LIBERAR ACESSO", "Libere o acesso ao Free Fire para usar as funções.", glyph_power(),
        actions=(f'<span class="btn primary">{svg(POWER, 13)}Ativar acesso</span><span class="btn quiet">Agora não</span>'),
    ))
    out["ex-access-ativando-notif-iphone"] = screen(banner(
        "ATIVANDO ACESSO", "Isso pode levar alguns segundos. Mantenha o Free Fire fechado e não feche o app.",
        glyph_spinner(), progress=True,
    ))
    out["ex-access-ativado-notif-iphone"] = screen(banner(
        "ACESSO ATIVADO", "Tudo pronto. O acesso ao Free Fire está liberado.", glyph_success(), countdown=True,
    ))
    out["ex-access-falha-notif-iphone"] = screen(banner(
        "NÃO FOI POSSÍVEL ATIVAR",
        "Vamos usar o acesso alternativo. Você pode tentar de novo na próxima abertura do app.",
        glyph_warn(), chip=f'{svg(ARROW, 10)}ROTA ALTERNATIVA',
        actions=(f'<span class="btn outline">Continuar {svg(ARROW, 12)}</span>'), countdown=True,
    ))
    out["ex-modal-injetado-notif-iphone"] = screen(banner(
        "INJETADO COM SUCESSO", "HS ALTO foi injetado no Free Fire. Abra o jogo para aplicar.",
        glyph_function(False, False), countdown=True,
    ), active="HS ALTO")
    out["ex-modal-desativado-notif-iphone"] = screen(banner(
        "DESATIVADO COM SUCESSO", "O arquivo original foi restaurado. O Free Fire voltou ao estado normal.",
        glyph_function(True, True), countdown=True, chip=f'{svg(SHIELD, 11)}ORIGINAL RESTAURADO',
    ), antenna=True)
    return out


SHEET_HEAD = '''<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>task-77 — antes × depois</title>
<style>
  * { box-sizing:border-box; }
  html,body { margin:0; background:#050505; color:#fff; font-family:"Segoe UI",-apple-system,system-ui,sans-serif; }
  .wrap { width:1440px; padding:26px 30px 24px; }
  .head { display:flex; justify-content:space-between; align-items:flex-end; border-bottom:1px solid rgba(255,255,255,.12); padding-bottom:14px; margin-bottom:16px; }
  .kicker { font-size:11px; letter-spacing:2.2px; color:rgba(255,255,255,.46); text-transform:uppercase; margin-bottom:5px; }
  .title { font-size:24px; font-weight:700; letter-spacing:5.5px; }
  .meta { font-family:ui-monospace,Consolas,monospace; font-size:10.5px; color:rgba(255,255,255,.46); text-align:right; line-height:1.7; }
  h2 { font-size:11.5px; letter-spacing:2px; color:rgba(255,255,255,.62); font-weight:600; margin:18px 0 8px; }
  .row { display:flex; gap:12px; }
  .cell { width:214px; }
  .cell img { display:block; width:214px; height:auto; border-radius:18px; border:1px solid rgba(255,255,255,.10); }
  .cap { font-size:10px; color:rgba(255,255,255,.52); margin-top:6px; text-align:center; line-height:1.4; }
  .foot { display:flex; justify-content:space-between; margin-top:16px; font-family:ui-monospace,Consolas,monospace; font-size:10px; color:rgba(255,255,255,.4); }
</style></head><body><div class="wrap">
  <div class="head"><div><div class="kicker">EXTERNAL IOS · task-77 · 1.2.6 (21)</div><div class="title">ACESSO &amp; FUNÇÃO — ANTES × DEPOIS</div></div>
  <div class="meta">antes: cartão modal 326 pt, medalhão tracejado, X, FECHAR obrigatório<br>depois: notificação in-app no topo (366 pt, raio 24), sem scrim, auto-dismiss ~3,2 s<br>1 notificação visível · tap/swipe dispensa · Reduce Motion respeitado</div></div>
  <h2>ANTES — 1.2.4 (build 20) · cartões modais full-screen</h2>
  <div class="row">''' + "".join(
    f'<div class="cell"><img src="../Mockups/{src}"><div class="cap">{cap}</div></div>'
    for src, cap in (
        ("ex-access-liberar-iphone.png", "LIBERAR ACESSO"),
        ("ex-access-ativando-iphone.png", "ATIVANDO ACESSO"),
        ("ex-access-ativado-iphone.png", "ACESSO ATIVADO"),
        ("ex-access-falha-iphone.png", "NÃO FOI POSSÍVEL ATIVAR"),
        ("ex-modal-injetado-iphone.png", "INJETADO COM SUCESSO"),
        ("ex-modal-desativado-iphone.png", "DESATIVADO COM SUCESSO"),
    )) + '''</div>
  <h2>DEPOIS — 1.2.6 (build 21) · notificações no topo da Home</h2>
  <div class="row">''' + "".join(
    f'<div class="cell"><img src="../Mockups/{src}"><div class="cap">{cap}</div></div>'
    for src, cap in (
        ("ex-access-liberar-notif-iphone.png", "intro · Ativar acesso / Agora não"),
        ("ex-access-ativando-notif-iphone.png", "ativando · spinner + progresso"),
        ("ex-access-ativado-notif-iphone.png", "sucesso · auto-dismiss 3,2 s"),
        ("ex-access-falha-notif-iphone.png", "falha · ROTA ALTERNATIVA + Continuar"),
        ("ex-modal-injetado-notif-iphone.png", "função · mira + selo check"),
        ("ex-modal-desativado-notif-iphone.png", "restore · antena + ORIGINAL RESTAURADO"),
    )) + '''</div>
  <div class="foot"><span>task-77 · EXNotificationBanner (topo, 366 pt, raio 24) · EXAccessViewController + EXSuccessModal refeitos como notificação</span><span>EXTERNAL IOS 1.2.6 · preview estático</span></div>
</div></body></html>'''


def main():
    from playwright.sync_api import sync_playwright

    screens = build_screens()
    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        for name, html in screens.items():
            path = os.path.join(MOCKUPS, name + ".png")
            ctx = b.new_context(viewport={"width": 390, "height": 845}, device_scale_factor=2)
            pg = ctx.new_page()
            pg.set_content(html, wait_until="load")
            pg.wait_for_timeout(120)
            pg.screenshot(path=path)
            ctx.close()
            print("wrote", path)
        # sheet
        sheet_html = os.path.join(HERE, "task77-antes-depois.html")
        with open(sheet_html, "w", encoding="utf-8") as f:
            f.write(SHEET_HEAD)
        ctx = b.new_context(viewport={"width": 1440, "height": 900}, device_scale_factor=1)
        pg = ctx.new_page()
        pg.goto("file:///" + sheet_html.replace("\\", "/"), wait_until="load")
        pg.wait_for_timeout(300)
        h = pg.evaluate("document.documentElement.scrollHeight")
        pg.set_viewport_size({"width": 1440, "height": h})
        pg.wait_for_timeout(200)
        pg.screenshot(path=OUT_SHEET)
        ctx.close()
        b.close()
    print("wrote", OUT_SHEET)


if __name__ == "__main__":
    main()
