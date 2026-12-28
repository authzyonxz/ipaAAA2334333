#!/usr/bin/env python3
"""task-78 — previews ANTES × DEPOIS de BYPASS e CONTA (redesign 1.2.7).

Gera:
  Design/Mockups/ex-bypass-{desconectada,conectada,conectando,preparo,indisponivel,erro}-task78-iphone.png
  Design/Mockups/ex-conta-{,,aviso-,atualizando-}task78-iphone.png
  Design/Mockups/ex-bypass-task78-ipad.png / ex-conta-task78-ipad.png
  Design/Mockups/task78-bypass-antes-depois.png
  Design/Mockups/task78-conta-antes-depois.png
  Design/Mockups/task78-ipad-antes-depois.png

Os mockups "depois" refletem a implementação real em EXBypassViewController.m /
EXAccountViewController.m (mesmos textos, estados, cartões e métricas).
"""
from __future__ import annotations

import os

HERE = os.path.dirname(os.path.abspath(__file__))
MOCK = os.path.join(os.path.dirname(HERE), "Mockups")
TAB = "bypass"

# ---------------------------------------------------------------------------
# icons (24-unit stroke icons; monochrome currentColor)
# ---------------------------------------------------------------------------
_ICON_PATHS = {
    "power": '<path d="M12 3v8.5"/><path d="M7.4 6.3a8 8 0 1 0 9.2 0"/>',
    "check": '<path d="m5 12.5 4.5 4.5L19 7"/>',
    "shield": '<path d="M12 2.6 19.5 5.4v6.1c0 4.3-3.1 7.6-7.5 9.5-4.4-1.9-7.5-5.2-7.5-9.5V5.4Z"/>',
    "shield-check": '<path d="M12 2.6 19.5 5.4v6.1c0 4.3-3.1 7.6-7.5 9.5-4.4-1.9-7.5-5.2-7.5-9.5V5.4Z"/><path d="m8.6 11.7 2.4 2.4 4.4-4.6"/>',
    "wifi": '<path d="M3.2 9.1a13.5 13.5 0 0 1 17.6 0"/><path d="M6.2 12.5a9 9 0 0 1 11.6 0"/><path d="M9.2 15.8a4.6 4.6 0 0 1 5.6 0"/><circle cx="12" cy="19.2" r="1.05" fill="currentColor" stroke="none"/>',
    "clock": '<circle cx="12" cy="12" r="8.6"/><path d="M12 7.2V12l3.3 2.1"/>',
    "lock": '<rect x="4.5" y="10.4" width="15" height="10.2" rx="2.4"/><path d="M8.2 10.4V7.6a3.8 3.8 0 0 1 7.6 0v2.8"/>',
    "info": '<circle cx="12" cy="12" r="8.8"/><path d="M12 10.8v5.6"/><circle cx="12" cy="7.7" r=".9" fill="currentColor" stroke="none"/>',
    "arrow-right": '<path d="M4.5 12h15M13.5 6l6 6-6 6"/>',
    "chevron": '<path d="m9 5.5 6.5 6.5L9 18.5"/>',
    "copy": '<rect x="8.5" y="8.5" width="11.5" height="12" rx="2.6"/><path d="M15.5 8.5V6.2a2 2 0 0 0-2-2H6.3a2 2 0 0 0-2 2v8.6a2 2 0 0 0 2 2h2.2"/>',
    "key": '<circle cx="8.2" cy="15.8" r="3.6"/><path d="m10.8 13.2 8-8M15.8 8.2l2.6 2.6M18.2 5.8l1.8 1.8"/>',
    "iphone": '<rect x="6.8" y="2.6" width="10.4" height="18.8" rx="2.8"/><path d="M10.4 5.4h3.2M11 18.4h2"/>',
    "sparkles": '<path d="m11 4 1.8 4.9L17.8 11l-5 2.1L11 18l-1.8-4.9L4.2 11l5-2.1Z"/><path d="m18.3 3.4.7 1.9 1.9.7-1.9.7-.7 1.9-.7-1.9-1.9-.7 1.9-.7Z"/>',
    "folder": '<path d="M3.5 7.2a2 2 0 0 1 2-2h4.1l2 2.3h6.9a2 2 0 0 1 2 2v7.7a2 2 0 0 1-2 2H5.5a2 2 0 0 1-2-2Z"/>',
    "refresh": '<path d="M20 12a8 8 0 1 1-2.35-5.65"/><path d="M20 4v5h-5"/>',
    "minus": '<path d="M5.5 12h13"/>',
    "plus": '<path d="M12 5.5v13M5.5 12h13"/>',
    "xmark": '<path d="m6.5 6.5 11 11M17.5 6.5l-11 11"/>',
    "alert": '<path d="M12 3.2 22 20.3H2Z"/><path d="M12 9.4v4.8M12 17.2v.2"/>',
    "arrow-up": '<path d="M12 19V5M6 11l6-6 6 6"/>',
    "house": '<path d="M3.5 10.6 12 4l8.5 6.6V20a1 1 0 0 1-1 1h-5v-6h-5v6h-5a1 1 0 0 1-1-1Z"/>',
    "person": '<circle cx="12" cy="8.2" r="3.5"/><path d="M4.8 20c.6-3.6 3.4-5.7 7.2-5.7s6.6 2.1 7.2 5.7"/>',
}
CROSSHAIR_SVG = ('<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="#fff" stroke-width="1.65" '
                 'stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="7.8"/>'
                 '<circle cx="12" cy="12" r="1.5" fill="#fff" stroke="none"/>'
                 '<path d="M12 1.1v3.4M12 19.5v3.4M1.1 12h3.4M19.5 12h3.4"/></svg>')
ANTENNA_SVG = ('<svg viewBox="0 0 24 24" width="24" height="24" fill="none" stroke="#fff" stroke-width="1.65" '
               'stroke-linecap="round" stroke-linejoin="round"><path d="M12 20.2V7.4"/>'
               '<path d="M12 19.2L8.5 22.2M12 19.2L15.5 22.2"/><path d="M9.3 20.8H14.7"/>'
               '<circle cx="12" cy="6.4" r="1.35" fill="#fff" stroke="none"/>'
               '<path d="M14.95 3.55a4.1 4.1 0 0 1 0 5.70M9.05 3.55a4.1 4.1 0 0 0 0 5.70"/>'
               '<path d="M17.32 1.26a7.4 7.4 0 0 1 0 10.28M6.68 1.26a7.4 7.4 0 0 0 0 10.28"/></svg>')


def ic(name: str, size: int = 16, sw: float = 1.8) -> str:
    return (f'<svg class="ic" viewBox="0 0 24 24" width="{size}" height="{size}" fill="none" stroke="currentColor" '
            f'stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round">{_ICON_PATHS[name]}</svg>')


# ---------------------------------------------------------------------------
# shared CSS
# ---------------------------------------------------------------------------
CSS = r'''
  * { box-sizing: border-box; }
  html, body { margin: 0; }
  body { background: #050505; color: #fff; font-family: "Segoe UI", -apple-system, system-ui, sans-serif; }
  .phone { position: relative; width: 390px; overflow: hidden;
           background: radial-gradient(125% 60% at 50% 0%, #101010 0%, #080808 46%, #030303 100%); }
  .phone:before { content: ""; position: absolute; inset: 0; pointer-events: none;
                  background: radial-gradient(62% 34% at 86% 13%, rgba(255,255,255,.075), transparent 70%),
                              radial-gradient(50% 30% at 8% 42%, rgba(255,255,255,.035), transparent 72%),
                              radial-gradient(80% 36% at 50% 100%, rgba(255,255,255,.04), transparent 72%); }
  .phone.ipad { width: 834px; }
  .status { position: relative; height: 47px; display: flex; align-items: flex-end; justify-content: space-between;
            padding: 0 26px 6px; font-size: 12.5px; font-weight: 600; }
  .status .r { display: flex; gap: 6px; align-items: center; opacity: .9; font-size: 11px; letter-spacing: .5px; }
  .screen { position: relative; padding: 0 16px 118px; }
  .ipad .screen { padding: 0 24px 118px; }
  .col { width: 100%; }
  .ipad .col { max-width: 786px; margin: 0 auto; }
  .topbar { height: 44px; display: flex; align-items: center; gap: 8px; }
  .word { font-size: 15px; font-weight: 800; letter-spacing: 3.2px; white-space: nowrap; }
  .sp { flex: 1; }
  .pill { height: 27px; display: inline-flex; align-items: center; gap: 6px; border: 1px solid rgba(255,255,255,.20);
          border-radius: 999px; padding: 0 11px; font-size: 10.5px; font-weight: 700; letter-spacing: 1.25px; color: #fff; }
  .pill .dot { width: 6px; height: 6px; border-radius: 50%; background: #fff; }
  .refresh { width: 36px; height: 36px; border-radius: 50%; display: grid; place-items: center;
             border: 1px solid rgba(255,255,255,.12); background: rgba(255,255,255,.03); color: #fff; }
  .refresh.loading .icon-refresh { animation: spin 1.1s linear infinite; }
  @keyframes spin { to { transform: rotate(360deg); } }
  .eyebrow { display: flex; align-items: center; gap: 8px; margin-top: 14px; font-family: ui-monospace, Consolas, monospace;
             font-size: 10.5px; font-weight: 600; letter-spacing: 2.05px; color: rgba(255,255,255,.55); }
  .eyebrow i { width: 16px; height: 1px; background: rgba(255,255,255,.34); display: inline-block; }
  h1 { margin: 8px 0 8px; font-size: 31px; line-height: 1.1; font-weight: 700; letter-spacing: -.5px; }
  .lead { margin: 0 0 16px; font-size: 13.5px; line-height: 1.42; color: rgba(255,255,255,.66); }

  /* cards */
  .card { position: relative; border-radius: 22px; border: 1px solid rgba(255,255,255,.12);
          background: radial-gradient(120% 100% at 0% 0%, rgba(255,255,255,.055), transparent 58%),
                      linear-gradient(180deg, rgba(24,24,24,.96), rgba(10,10,10,.985));
          box-shadow: 0 12px 30px rgba(0,0,0,.35);
          padding: 15px; margin-top: 10px; }
  .hero { position: relative; border-radius: 26px; border: 1px solid rgba(255,255,255,.20);
          background: radial-gradient(130% 130% at 0% 0%, rgba(255,255,255,.14), transparent 56%),
                      linear-gradient(180deg, rgba(31,31,31,.985), rgba(9,9,9,.99));
          box-shadow: 0 18px 44px rgba(0,0,0,.55), 0 1px 0 rgba(255,255,255,.06) inset;
          padding: 17px; margin-top: 10px; overflow: hidden; }
  .hero.connected { border-color: rgba(255,255,255,.34); box-shadow: 0 18px 46px rgba(0,0,0,.55), 0 0 0 1px rgba(255,255,255,.06), 0 10px 30px rgba(255,255,255,.07); }
  .hero-head { display: flex; gap: 13px; align-items: flex-start; position: relative; z-index: 1; }
  .hero-tile { width: 58px; height: 58px; flex: none; border-radius: 18px; display: grid; place-items: center;
               border: 1px solid rgba(255,255,255,.18);
               background: radial-gradient(circle at 34% 26%, rgba(255,255,255,.18), rgba(255,255,255,.035) 66%); color: #fff; }
  .hero.connected .hero-tile { background: #fff; color: #050505; border-color: #fff;
                               box-shadow: 0 0 0 4px rgba(255,255,255,.08), 0 8px 22px rgba(0,0,0,.4); }
  .hero-text { flex: 1; min-width: 0; }
  .kicker-row { display: flex; align-items: center; gap: 8px; margin-top: 1px; }
  .kicker { font-family: ui-monospace, Consolas, monospace; font-size: 9.5px; font-weight: 700; letter-spacing: 1.7px; color: rgba(255,255,255,.52); }
  .hero-title { margin-top: 5px; font-size: 22px; line-height: 1.16; font-weight: 700; letter-spacing: -.25px; }
  .hero-detail { margin-top: 4px; font-size: 12.5px; line-height: 1.38; color: rgba(255,255,255,.66); }
  .watermark { position: absolute; right: -16px; bottom: -22px; color: #fff; opacity: .045; pointer-events: none; }
  .hero-divider { height: 1px; background: rgba(255,255,255,.10); margin: 15px 0 13px; position: relative; z-index: 1; }
  .svc-head { display: flex; align-items: center; gap: 7px; }
  .svc-head .ic { color: rgba(255,255,255,.56); }
  .svc-desc { margin-top: 4px; font-size: 12px; line-height: 1.4; color: rgba(255,255,255,.62); }
  .badge { display: inline-flex; align-items: center; gap: 5px; height: 23px; padding: 0 9px; border-radius: 999px;
           font-family: ui-monospace, Consolas, monospace; font-size: 9px; font-weight: 700; letter-spacing: 1.05px; white-space: nowrap; }
  .badge.outline { border: 1px solid rgba(255,255,255,.24); color: #fff; }
  .badge.solid { background: #fff; color: #050505; border: 1px solid #fff; }
  .badge.muted { background: rgba(255,255,255,.06); border: 1px solid rgba(255,255,255,.14); color: rgba(255,255,255,.55); }
  .badge.busy { border: 1px solid rgba(255,255,255,.42); color: #fff; }
  .spinner { width: 12px; height: 12px; border-radius: 50%; border: 1.6px solid rgba(255,255,255,.22); border-top-color: #fff; display: inline-block; animation: spin 1s linear infinite; }
  .badge.busy .spinner { width: 10px; height: 10px; border-width: 1.4px; }
  .badge.solid .spinner { border-color: rgba(0,0,0,.2); border-top-color: #050505; }

  /* buttons */
  .cta { margin-top: 10px; width: 100%; height: 54px; border-radius: 27px; display: flex; align-items: center; justify-content: center; gap: 8px;
         font-size: 16px; font-weight: 600; letter-spacing: .2px; }
  .cta.primary { background: #fff; color: #050505; box-shadow: 0 8px 22px rgba(0,0,0,.35); }
  .cta.destructive { background: #ff453a; color: #050505; box-shadow: 0 8px 22px rgba(255,69,58,.16); }
  .cta.disabled { background: rgba(255,255,255,.16); color: rgba(255,255,255,.45); box-shadow: none; }
  .cta.loading { background: rgba(255,255,255,.92); color: #050505; opacity: .82; }
  .cta .spinner { width: 15px; height: 15px; border-width: 1.8px; border-color: rgba(0,0,0,.16); border-top-color: #050505; }
  .cta.destructive .spinner { border-color: rgba(0,0,0,.2); border-top-color: #050505; }
  .btn { height: 52px; border-radius: 26px; padding: 0 18px; display: inline-flex; align-items: center; justify-content: center; gap: 8px;
         font-size: 15px; font-weight: 600; letter-spacing: .15px; }
  .btn.full { width: 100%; }
  .btn.secondary { background: rgba(255,255,255,.075); border: 1px solid rgba(255,255,255,.18); color: #fff; }
  .btn.outline { background: rgba(255,255,255,.035); border: 1px solid rgba(255,255,255,.20); color: #fff; }
  .btn.quiet { color: rgba(255,255,255,.70); }
  .btn.disabled { opacity: .38; }
  .btn.compact { height: 44px; padding: 0 14px; font-size: 14px; }
  .btn.primary { background: #fff; color: #050505; }

  /* notice */
  .notice { display: flex; gap: 9px; align-items: flex-start; padding: 11px 12px; border-radius: 16px; margin-top: 10px;
            border: 1px solid rgba(255,255,255,.16); background: rgba(255,255,255,.05); font-size: 12px; line-height: 1.4; }
  .notice .ic { flex: none; margin-top: 1px; }
  .notice.error { border-color: rgba(255,255,255,.26); background: rgba(255,255,255,.075); }
  .notice .nt { font-weight: 600; color: #fff; }
  .notice .nm { color: rgba(255,255,255,.68); margin-top: 1px; }
  .notice .na { margin-left: auto; flex: none; color: #fff; font-weight: 600; font-size: 11.5px; padding: 2px 0 2px 8px; }
  .notice.attention { border-color: rgba(255,255,255,.28); background: rgba(255,255,255,.085); }

  /* card heads */
  .card-head { display: flex; align-items: center; gap: 9px; }
  .head-icon { width: 30px; height: 30px; border-radius: 10px; display: grid; place-items: center; flex: none;
               background: rgba(255,255,255,.07); border: 1px solid rgba(255,255,255,.13); color: rgba(255,255,255,.86); }
  .section-label { font-family: ui-monospace, Consolas, monospace; font-size: 10px; font-weight: 700; letter-spacing: 1.6px; color: rgba(255,255,255,.72); }

  /* hours */
  .hours-row { display: grid; grid-template-columns: 46px 1fr 46px; align-items: center; gap: 8px; margin-top: 14px; }
  .round-btn { width: 46px; height: 46px; border-radius: 50%; display: grid; place-items: center; color: #fff;
               border: 1px solid rgba(255,255,255,.22); background: radial-gradient(circle at 35% 28%, rgba(255,255,255,.10), rgba(255,255,255,.03)); box-shadow: 0 4px 12px rgba(0,0,0,.3); }
  .round-btn.dim { opacity: .32; }
  .hours-value { display: flex; align-items: baseline; justify-content: center; gap: 4px; }
  .hours-value .num { font-family: ui-monospace, Consolas, monospace; font-size: 42px; font-weight: 700; line-height: 1; letter-spacing: -1px; }
  .hours-value .unit { font-size: 17px; font-weight: 500; color: rgba(255,255,255,.62); }
  .presets { display: flex; gap: 6px; justify-content: space-between; margin-top: 13px; }
  .preset { flex: 1; height: 40px; border-radius: 20px; display: grid; place-items: center; font-size: 12.5px; font-weight: 600;
            border: 1px solid rgba(255,255,255,.14); color: rgba(255,255,255,.66); background: rgba(255,255,255,.025); }
  .preset.sel { background: #fff; color: #050505; border-color: #fff; font-weight: 700; }
  .hours-foot { display: flex; align-items: center; justify-content: space-between; gap: 8px; margin-top: 12px; font-size: 11.5px; color: rgba(255,255,255,.50); }
  .save-state { font-family: ui-monospace, Consolas, monospace; font-size: 10px; letter-spacing: .2px; color: rgba(255,255,255,.68); white-space: nowrap; }

  /* how-to */
  .step { display: flex; gap: 11px; align-items: flex-start; }
  .step-num { width: 28px; height: 28px; border-radius: 9px; flex: none; display: grid; place-items: center;
              border: 1px solid rgba(255,255,255,.24); background: rgba(255,255,255,.05); font-family: ui-monospace, Consolas, monospace; font-size: 11px; font-weight: 700; margin-top: 1px; }
  .step-body { flex: 1; min-width: 0; }
  .step-title { font-size: 15.5px; font-weight: 600; line-height: 1.24; }
  .step-sub { margin-top: 3px; font-size: 12.5px; line-height: 1.4; color: rgba(255,255,255,.66); }
  .note { display: flex; gap: 6px; align-items: flex-start; margin-top: 8px; font-size: 11.5px; line-height: 1.42; color: rgba(255,255,255,.50); }
  .note .ic { flex: none; margin-top: 1px; color: rgba(255,255,255,.48); }
  .step-divider { height: 1px; background: rgba(255,255,255,.08); margin: 14px 0 14px 39px; }
  .step .btn { margin-top: 12px; }
  .step .notice { margin-top: 8px; }
  .inline-hint { display: flex; align-items: center; gap: 6px; margin-top: 10px; font-size: 11.5px; color: rgba(255,255,255,.48); }
  .help-wrap { display: flex; justify-content: center; margin-top: 14px; }
  .help-btn { height: 44px; padding: 0 18px; display: inline-flex; align-items: center; gap: 7px; border-radius: 22px;
              border: 1px solid rgba(255,255,255,.14); color: rgba(255,255,255,.78); font-size: 14px; font-weight: 500; background: rgba(255,255,255,.025); }
  .trust { display: flex; align-items: center; justify-content: center; gap: 6px; margin-top: 13px; font-size: 11.5px; color: rgba(255,255,255,.46); text-align: center; }
  .trust .ic { flex: none; }
  .microfoot { text-align: center; margin-top: 10px; font-family: ui-monospace, Consolas, monospace; font-size: 9px; letter-spacing: 1.4px; color: rgba(255,255,255,.30); }

  /* tab bar */
  .tabbar { position: absolute; left: 50%; transform: translateX(-50%); bottom: 11px; width: 336px; height: 58px; border-radius: 29px;
            border: 1px solid rgba(255,255,255,.12); background: linear-gradient(180deg, rgba(25,25,25,.985), rgba(9,9,9,.99));
            display: flex; align-items: center; justify-content: center; gap: 4px; z-index: 5; }
  .tab { width: 106px; height: 44px; border-radius: 22px; display: flex; align-items: center; justify-content: center; gap: 6px;
         font-size: 10.5px; font-weight: 600; letter-spacing: .4px; color: rgba(255,255,255,.5); }
  .tab.sel { background: #fff; color: #050505; }

  /* account */
  .lic-key { display: flex; align-items: center; gap: 8px; margin-top: 10px; padding: 10px 12px; border-radius: 17px;
             border: 1px solid rgba(255,255,255,.11); background: linear-gradient(180deg, rgba(255,255,255,.055), rgba(255,255,255,.02)); }
  .lic-key .key-txt { flex: 1; min-width: 0; font-family: ui-monospace, Consolas, monospace; font-size: 20px; font-weight: 700; letter-spacing: .6px; white-space: nowrap; }
  .lic-key .copy-btn { flex: none; height: 40px; border-radius: 20px; padding: 0 12px; display: inline-flex; align-items: center; gap: 6px;
                        background: #fff; color: #050505; font-size: 12.5px; font-weight: 700; }
  .key-hint { margin-top: 5px; font-size: 11px; color: rgba(255,255,255,.44); }
  .lic-metrics { display: flex; align-items: flex-end; gap: 12px; margin-top: 12px; }
  .lic-main { flex: 1; min-width: 0; }
  .lic-stat { font-size: 29px; font-weight: 800; letter-spacing: -.3px; line-height: 1.08; }
  .lic-plan { margin-top: 5px; font-size: 11.5px; color: rgba(255,255,255,.52); line-height: 1.35; }
  .lic-exp { flex: none; text-align: right; }
  .lic-exp .cap { font-family: ui-monospace, Consolas, monospace; font-size: 9px; font-weight: 700; letter-spacing: 1.2px; color: rgba(255,255,255,.48); }
  .lic-exp .date { margin-top: 4px; font-family: ui-monospace, Consolas, monospace; font-size: 12.5px; font-weight: 600; }
  .lic-exp .time { margin-top: 2px; font-family: ui-monospace, Consolas, monospace; font-size: 10.5px; color: rgba(255,255,255,.48); }
  .progress { height: 6px; border-radius: 3px; background: rgba(255,255,255,.10); margin-top: 11px; position: relative; overflow: hidden; }
  .progress i { display: block; height: 100%; width: 97%; border-radius: 3px; background: #fff; box-shadow: 0 0 10px rgba(255,255,255,.45); }
  .lic-meta { display: flex; justify-content: space-between; gap: 8px; margin-top: 8px; font-family: ui-monospace, Consolas, monospace; font-size: 9.5px; color: rgba(255,255,255,.48); }
  .lic-meta .pct { color: rgba(255,255,255,.72); }
  .divider { height: 1px; background: rgba(255,255,255,.09); margin: 14px 0; }
  .active-row { display: flex; align-items: center; gap: 12px; margin-top: 13px; }
  .fn-tile { width: 52px; height: 52px; flex: none; border-radius: 16px; display: grid; place-items: center; border: 1px solid rgba(255,255,255,.34);
             background: radial-gradient(circle at 34% 28%, rgba(255,255,255,.16), rgba(255,255,255,.03) 64%); }
  .fn-name { font-size: 18px; font-weight: 700; line-height: 1.2; }
  .fn-sub { margin-top: 3px; font-size: 11.5px; color: rgba(255,255,255,.52); }
  .active-row .btn { margin: 0; }
  .dev-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 6px; margin-top: 10px; }
  .dev-tile { padding: 9px 11px; border-radius: 14px; border: 1px solid rgba(255,255,255,.09); background: rgba(255,255,255,.032); min-width: 0; }
  .dev-cap { font-family: ui-monospace, Consolas, monospace; font-size: 8.5px; font-weight: 700; letter-spacing: 1.15px; color: rgba(255,255,255,.44); }
  .dev-val { margin-top: 4px; font-size: 14px; font-weight: 600; line-height: 1.25; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .dev-sub { margin-top: 2px; font-family: ui-monospace, Consolas, monospace; font-size: 9.5px; color: rgba(255,255,255,.45); }
  .compat-lead { display: flex; align-items: center; gap: 11px; margin-top: 13px; }
  .compat-orb { width: 42px; height: 42px; border-radius: 50%; flex: none; display: grid; place-items: center;
                border: 1px solid rgba(255,255,255,.22); background: rgba(255,255,255,.05); color: #fff; }
  .compat-title { font-size: 14.5px; font-weight: 600; }
  .compat-sub { margin-top: 2px; font-size: 11.5px; line-height: 1.35; color: rgba(255,255,255,.52); }
  .kv { margin-top: 4px; }
  .kv-row { display: flex; align-items: flex-start; gap: 10px; padding: 7px 0; border-top: 1px solid rgba(255,255,255,.065); }
  .kv-k { font-size: 11.5px; color: rgba(255,255,255,.52); padding-top: 1px; }
  .kv-vwrap { margin-left: auto; text-align: right; min-width: 0; }
  .kv-v { font-size: 12.5px; font-weight: 600; line-height: 1.3; }
  .kv-d { margin-top: 1px; font-family: ui-monospace, Consolas, monospace; font-size: 9.5px; color: rgba(255,255,255,.44); word-break: break-word; }
  .diag-box { margin-top: 10px; padding: 10px 11px; border-radius: 14px; border: 1px solid rgba(255,255,255,.08); background: rgba(255,255,255,.028);
              font-family: ui-monospace, Consolas, monospace; font-size: 9.5px; line-height: 1.56; color: rgba(255,255,255,.56); white-space: pre-wrap; word-break: break-word; }
  .diag-actions { display: flex; justify-content: flex-start; margin-top: 10px; }
  .logout { margin-top: 14px; }
  .footer { text-align: center; margin-top: 13px; }
  .footer .f1 { font-family: ui-monospace, Consolas, monospace; font-size: 9.5px; letter-spacing: 1.0px; color: rgba(255,255,255,.42); text-transform: uppercase; }
  .footer .f2 { display: flex; align-items: center; justify-content: center; gap: 5px; margin-top: 6px; font-size: 11px; color: rgba(255,255,255,.44); }
  .ipad .lic-metrics { margin-top: 12px; }
'''

TABBAR = (
    '<div class="tabbar">'
    f'<div class="tab{" sel" if TAB == "home" else ""}">{ic("house", 15)}<span>Início</span></div>'
    f'<div class="tab{" sel" if TAB == "bypass" else ""}">{ic("clock", 15)}<span>BYPASS</span></div>'
    f'<div class="tab{" sel" if TAB == "account" else ""}">{ic("person", 15)}<span>Conta</span></div>'
    '</div>'
)


def status_bar() -> str:
    return '<div class="status"><span>9:41</span><span class="r">●●● 5G ▰</span></div>'


def topbar(pill: str, dot: bool, refresh_loading: bool = False) -> str:
    return (
        '<div class="topbar"><div class="word">EXTERNAL IOS</div><div class="sp"></div>'
        f'<div class="pill">{"<i class=dot></i>" if dot else ""}<span>{pill}</span></div>'
        f'<div class="refresh{" loading" if refresh_loading else ""}"><span class="icon-refresh">{ic("refresh", 17)}</span></div>'
        '</div>'
    )


def page_head(eyebrow: str, title: str, lead: str) -> str:
    return (f'<div class="eyebrow"><i></i><span>{eyebrow}</span></div>'
            f'<h1>{title}</h1><p class="lead">{lead}</p>')


def badge(text: str, kind: str = "outline", spin: bool = False) -> str:
    sp = '<span class="spinner"></span>' if spin else ''
    return f'<span class="badge {kind}">{sp}{text}</span>'


# ---------------------------------------------------------------------------
# BYPASS after — 6 states
# ---------------------------------------------------------------------------
def bypass_after(state: str = "disconnected", ipad: bool = False) -> str:
    h, svc_badge, svc_kind, svc_desc, svc_spin = 2, "ATIVO", "outline", "Serviço disponível. O atraso é aplicado enquanto a VPN estiver conectada.", False
    save_state = "✓ Salvo"
    title, detail, hero_badge, hero_kind, hero_spin = "VPN desconectada", "Toque em Conectar para ligar a VPN do BYPASS.", "DESCONECTADA", "outline", False
    tile = ic("power", 26, 1.7)
    hero_cls = ""
    cta_cls, cta_html = "primary", f'{ic("power", 17)}<span>Conectar</span>'
    notice = ""
    cert_disabled = False
    how_btn = True

    if state == "connected":
        title, detail, hero_badge, hero_kind = "VPN conectada", "A VPN do BYPASS está ligada. Histórico atrasado em 2 h.", "CONECTADA", "solid"
        tile = ic("shield-check", 27, 1.7)
        hero_cls = " connected"
        cta_cls, cta_html = "destructive", f'{ic("power", 17)}<span>Desconectar</span>'
        how_btn = False
    elif state == "connecting":
        title, detail, hero_badge, hero_kind, hero_spin = "Conectando VPN…", "Aguardando o iPhone concluir a conexão.", "CONECTANDO", "busy", True
        tile = '<span class="spinner" style="width:24px;height:24px;border-width:2.2px"></span>'
        cta_cls, cta_html = "loading", '<span class="spinner"></span><span>Conectando…</span>'
        how_btn = False
    elif state == "preparing":
        svc_badge, svc_kind, svc_desc = "EM PREPARAÇÃO", "muted", "O serviço novo ainda não está disponível."
        save_state = "Salvo neste aparelho"
        cta_cls, cta_html = "disabled", f'{ic("power", 17)}<span>Conectar</span>'
        cert_disabled = True
        how_btn = False
    elif state == "offline":
        svc_badge, svc_kind = "INDISPONÍVEL", "outline"
        svc_desc = "Não foi possível falar com o serviço. Toque em atualizar para tentar de novo."
    elif state == "error":
        cta_cls, cta_html = "disabled", f'{ic("power", 17)}<span>Conectar</span>'
        notice = ('<div class="notice error">' + ic("alert", 15) + '<div><div class="nt">Token do BYPASS ausente</div>'
                  '<div class="nm">O serviço exige autenticação do app. Configure o token do BYPASS para conectar a VPN.</div></div></div>')
        how_btn = False

    service = (
        '<div class="svc-head">' + ic("wifi", 14) + '<span class="kicker">SERVIÇO</span><span class="sp"></span>'
        + badge(svc_badge, svc_kind, svc_spin) + '</div>'
        f'<div class="svc-desc">{svc_desc}</div>'
    )

    hero = (
        f'<section class="hero{hero_cls}">'
        f'<div class="hero-head"><div class="hero-tile">{tile}</div>'
        f'<div class="hero-text"><div class="kicker-row"><span class="kicker">VPN DO BYPASS</span><span class="sp"></span>{badge(hero_badge, hero_kind, hero_spin)}</div>'
        f'<div class="hero-title">{title}</div><div class="hero-detail">{detail}</div></div>'
        f'<div class="watermark">{ic("shield-check", 150, 1.0)}</div></div>'
        f'<div class="hero-divider"></div>{service}</section>'
    )

    presets = "".join(f'<span class="preset{" sel" if p == 2 else ""}">{p} h</span>' for p in (2, 6, 12, 24, 48))
    hours = (
        '<section class="card">'
        f'<div class="card-head"><div class="head-icon">{ic("clock", 15)}</div><span class="section-label">HORAS DE ATRASO</span><span class="sp"></span></div>'
        f'<div class="hours-row"><div class="round-btn">{ic("minus", 18, 2)}</div>'
        f'<div class="hours-value"><span class="num">2</span><span class="unit">h</span></div>'
        f'<div class="round-btn">{ic("plus", 18, 2)}</div></div>'
        f'<div class="presets">{presets}</div>'
        f'<div class="hours-foot"><span>Entre 1 e 48 horas · padrão 2 h</span><span class="save-state">{save_state}</span></div>'
        '</section>'
    )

    cert_btn = (f'<div class="btn secondary full{" disabled" if cert_disabled else ""}">{ic("shield-check", 16)}<span>Baixar certificado</span></div>')
    step2_btn = (f'<div class="btn outline full">{ic("power", 15)}<span>Conectar VPN</span></div>' if how_btn else "")
    how = (
        '<section class="card">'
        f'<div class="card-head"><div class="head-icon">{ic("info", 15)}</div><span class="section-label">COMO ATIVAR</span><span class="sp"></span>{badge("2 PASSOS", "outline")}</div>'
        '<div style="height:14px"></div>'
        f'<div class="step"><div class="step-num">1</div><div class="step-body">'
        '<div class="step-title">Baixar certificado</div>'
        '<div class="step-sub">Um único perfil com as duas CAs raiz do BYPASS.</div>'
        f'<div class="note">{ic("info", 13)}<span>Depois de instalar, ative a confiança total para as duas CAs em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.</span></div>'
        f'{cert_btn}</div></div>'
        '<div class="step-divider"></div>'
        f'<div class="step"><div class="step-num">2</div><div class="step-body">'
        '<div class="step-title">Conectar VPN</div>'
        '<div class="step-sub">O app cria e liga a VPN IKEv2 sozinho. Não é preciso instalar perfil de VPN no Safari.</div>'
        f'<div class="note">{ic("lock", 13)}<span>A VPN é criada e ligada pelo app — o certificado é um perfil separado.</span></div>'
        f'{step2_btn}</div></div>'
        '</section>'
    )

    help_html = f'<div class="help-wrap"><div class="help-btn">{ic("info", 15)}<span>Ajuda</span></div></div>'
    trust = f'<div class="trust">{ic("lock", 13)}<span>O ajuste vale apenas para o histórico de login do Free Fire.</span></div>'
    micro = '<div class="microfoot">EXTERNAL IOS · BYPASS</div>'

    body = (
        f'<div class="phone{" ipad" if ipad else ""}">{status_bar()}'
        f'<div class="screen"><div class="col"{(" style=\"max-width:640px;margin:0 auto\"" if ipad else "")}>'
        + topbar("BYPASS", True) + page_head("HISTÓRICO DE LOGIN", "BYPASS HISTÓRICO",
                                             "Atrase a hora do histórico de login no Free Fire e escolha por quantas horas.")
        + hero
        + f'<div class="cta {cta_cls}">{cta_html}</div>'
        + notice + hours + how + help_html + trust + micro
        + '</div></div>' + TABBAR + '</div>'
    )
    return BODY_TEMPLATE(body, tab="bypass")


def BODY_TEMPLATE(inner: str, tab: str) -> str:
    global TAB
    TAB = tab
    # tab bar constant uses TAB at call time; rebuild here for correctness
    tb = (
        '<div class="tabbar">'
        f'<div class="tab">' + ic("house", 15) + '<span>Início</span></div>'
        f'<div class="tab{" sel" if tab == "bypass" else ""}">' + ic("clock", 15) + '<span>BYPASS</span></div>'
        f'<div class="tab{" sel" if tab == "account" else ""}">' + ic("person", 15) + '<span>Conta</span></div>'
        '</div>'
    )
    # replace the empty placeholder tabbar emitted in callers
    return ('<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><style>' + CSS +
            '</style></head><body>' + inner.replace('<div class="tabbar"></div>', tb) + '</body></html>')


# ---------------------------------------------------------------------------
# CONTA after — normal / warning / refreshing
# ---------------------------------------------------------------------------
def conta_after(variant: str = "normal", ipad: bool = False) -> str:
    warning = ""
    compat_title, compat_sub, compat_badge, compat_badge_kind, compat_icon = (
        "Ambiente compatível", "Rota de acesso detectada e ativa neste dispositivo.", "COMPATÍVEL", "outline", "shield-check")
    route_v, route_d = "Worse Query", "worse_query"
    carrier_btn = ""
    sync_notice = ""
    refresh_loading = False
    if variant == "warning":
        warning = ('<div class="notice attention">' + ic("alert", 15) +
                   '<div><div class="nt">Aviso</div><div class="nm">Não foi possível preparar o acesso kernel. Toque em Ativar acesso kernel para tentar de novo.</div></div>'
                   '<span class="na">Dispensar</span></div>')
        compat_title, compat_sub, compat_badge, compat_badge_kind, compat_icon = (
            "Acesso kernel inativo", "Ative o acesso para liberar o container do Free Fire nesta abertura do app.", "KERNEL INATIVO", "outline", "power")
        route_v, route_d = "Kernel", "kernel · iOS 17.3.1"
        carrier_btn = f'<div class="btn primary full" style="margin-top:12px">{ic("power", 16)}<span>Ativar acesso kernel</span></div>'
    elif variant == "loading":
        refresh_loading = True
        sync_notice = ('<div class="notice" style="margin-top:0">' + ic("refresh", 15) +
                       '<div><div class="nt">Atualizando dados…</div><div class="nm">Buscando o estado mais recente da sua conta.</div></div></div>')

    key_block = (
        '<div class="lic-key"><span class="key-txt">ABCD-EFGH-IJKL</span>'
        f'<span class="copy-btn">{ic("copy", 14)}<span>Copiar</span></span></div>'
        '<div class="key-hint">Sua key do PROXY REMOTE · toque para copiar</div>'
    )

    lic = (
        '<section class="hero">'
        f'<div class="card-head"><div class="head-icon">{ic("key", 15)}</div><span class="section-label">LICENÇA</span><span class="sp"></span>{badge("ATIVA", "solid")}</div>'
        + key_block +
        '<div class="lic-metrics"><div class="lic-main"><div class="lic-stat">6 dias restantes</div>'
        '<div class="lic-plan">Plano de 7 dias · ativada em 18/12/2026</div></div>'
        '<div class="lic-exp"><div class="cap">VÁLIDA ATÉ</div><div class="date">25/12/2026</div><div class="time">14:32</div></div></div>'
        '<div class="progress"><i></i></div>'
        '<div class="lic-meta"><span>Ativada em 18/12/2026 · 14:32</span><span class="pct">97% restante</span></div>'
        '</section>'
    )

    active = (
        '<section class="card">'
        f'<div class="card-head"><div class="head-icon">{ic("sparkles", 15)}</div><span class="section-label">FUNÇÃO ATIVA</span></div>'
        f'<div class="active-row"><div class="fn-tile">{CROSSHAIR_SVG}</div>'
        '<div style="flex:1;min-width:0"><div class="fn-name">HS ALTO</div><div class="fn-sub">Injetada · asset v1.0.0-mock</div></div>'
        f'<div class="btn outline compact">Trocar {ic("chevron", 11, 2.1)}</div></div>'
        '</section>'
    )

    device = (
        '<section class="card">'
        f'<div class="card-head"><div class="head-icon">{ic("iphone", 15)}</div><span class="section-label">DISPOSITIVO</span></div>'
        '<div class="dev-grid">'
        '<div class="dev-tile"><div class="dev-cap">MODELO</div><div class="dev-val">iPhone 14 Pro</div></div>'
        '<div class="dev-tile"><div class="dev-cap">IDENTIFICADOR</div><div class="dev-val">iPhone15,2</div></div>'
        '<div class="dev-tile"><div class="dev-cap">IOS</div><div class="dev-val">17.3.1</div><div class="dev-sub">build 21D61</div></div>'
        '<div class="dev-tile"><div class="dev-cap">APLICATIVO</div><div class="dev-val">1.2.7</div><div class="dev-sub">build 21</div></div>'
        '</div></section>'
    )

    kv_rows = "".join(
        f'<div class="kv-row"><span class="kv-k">{k}</span><span class="kv-vwrap"><div class="kv-v">{v}</div><div class="kv-d">{d}</div></span></div>'
        for k, v, d in (
            ("Rota de acesso", route_v, route_d),
            ("iOS mínimo", "15.0", ""),
            ("Jogo", "Free Fire", "com.dts.freefireth"),
            ("Alvo", "assetindexer", "avatar/assetindexer"),
            ("Servidor", "proxyios.online", "https://proxyios.online"),
        ))

    compat = (
        '<section class="card">'
        f'<div class="card-head"><div class="head-icon">{ic("shield-check", 15)}</div><span class="section-label">COMPATIBILIDADE</span><span class="sp"></span>{badge(compat_badge, compat_badge_kind)}</div>'
        f'<div class="compat-lead"><div class="compat-orb">{ic(compat_icon, 19)}</div>'
        f'<div><div class="compat-title">{compat_title}</div><div class="compat-sub">{compat_sub}</div></div></div>'
        + carrier_btn + f'<div class="kv">{kv_rows}</div>' + '</section>'
    )

    diag_text = ("worse_query · iOS 17.3.1 · pronto\nBackup do container: concluído · 42 arquivos\n"
                 "Produto: EXTERNAL - IOS · Proteção AES-256-GCM")
    if variant == "warning":
        diag_text = ("kernel · iOS 17.3.1 · aguardando ativação\nKernel: estado=inativo · aguarde o acesso\n"
                     "Produto: EXTERNAL - IOS · Proteção AES-256-GCM")
    diag = (
        '<section class="card">'
        f'<div class="card-head"><div class="head-icon">{ic("info", 15)}</div><span class="section-label">DIAGNÓSTICO</span></div>'
        f'<div class="diag-box">{diag_text}</div>'
        f'<div class="diag-actions"><div class="btn outline compact">{ic("copy", 14)}<span>Copiar diagnóstico</span></div></div>'
        '</section>'
    )

    logout = f'<div class="logout"><div class="btn secondary full">{ic("power", 17)}<span>Sair</span></div></div>'
    footer = ('<div class="footer"><div class="f1">EXTERNAL IOS 1.2.7 (21) · MOTOR WQ FILES · GPL-3.0</div>'
              f'<div class="f2">{ic("lock", 12)}<span>Token e key protegidos no Keychain</span></div></div>')

    head = topbar("ATIVA", True, refresh_loading)
    head += page_head("CONTA", "Conta", "Licença, dispositivo e rota de acesso em um só lugar.")
    if ipad:
        # two columns: left [licença, compatibilidade], right [função, dispositivo, diagnóstico]
        left = '<div style="flex:1;min-width:0">' + lic + compat + '</div>'
        right = '<div style="flex:1;min-width:0">' + active + device + diag + '</div>'
        grid = '<div style="display:flex;gap:14px;align-items:flex-start;margin-top:12px">' + left + right + '</div>'
        body_inner = head + warning + sync_notice + grid + logout + footer
    else:
        body_inner = head + warning + sync_notice + lic + active + device + compat + diag + logout + footer
    body = f'<div class="phone{" ipad" if ipad else ""}">{status_bar()}<div class="screen"><div class="col">{body_inner}</div></div><div class="tabbar"></div></div>'
    return BODY_TEMPLATE(body, tab="account")


BODY_TEMPLATE_PLACEHOLDER = None
TAB = "bypass"


# ---------------------------------------------------------------------------
# sheets
# ---------------------------------------------------------------------------
SHEET_CSS = r'''
  * { box-sizing: border-box; }
  html, body { margin: 0; background: #050505; color: #fff; font-family: "Segoe UI", -apple-system, system-ui, sans-serif; }
  .wrap { width: 1440px; padding: 26px 30px 22px; }
  .head { display: flex; justify-content: space-between; align-items: flex-end; border-bottom: 1px solid rgba(255,255,255,.12); padding-bottom: 13px; margin-bottom: 6px; }
  .kicker { font-size: 11px; letter-spacing: 2.2px; color: rgba(255,255,255,.46); text-transform: uppercase; margin-bottom: 5px; font-family: ui-monospace, Consolas, monospace; }
  .title { font-size: 24px; font-weight: 700; letter-spacing: 5px; }
  .meta { font-family: ui-monospace, Consolas, monospace; font-size: 10px; color: rgba(255,255,255,.48); text-align: right; line-height: 1.75; }
  h2 { font-size: 11px; letter-spacing: 2.1px; color: rgba(255,255,255,.62); font-weight: 600; margin: 16px 0 8px; font-family: ui-monospace, Consolas, monospace; }
  .row { display: flex; gap: 12px; align-items: flex-start; justify-content: center; }
  .row.one .cell { flex: none; width: 340px; }
  .row.two { gap: 24px; }
  .row.two .cell { flex: none; width: 334px; }
  .row.four { flex-wrap: wrap; gap: 14px; }
  .row.four .cell { flex: none; width: 380px; }
  .cell { flex: 1; min-width: 0; }
  .cell img { display: block; width: 100%; height: auto; border-radius: 16px; border: 1px solid rgba(255,255,255,.10); }
  .cap { font-size: 10px; color: rgba(255,255,255,.54); margin-top: 6px; text-align: center; line-height: 1.4; }
  .cap b { color: rgba(255,255,255,.86); font-weight: 600; }
  .foot { display: flex; justify-content: space-between; margin-top: 14px; font-family: ui-monospace, Consolas, monospace; font-size: 9.5px; color: rgba(255,255,255,.38); }
'''


def sheet(title: str, subtitle: str, rows: list[tuple[str, list[tuple[str, str, str]]]]) -> str:
    """rows: list of (heading, [(image_path, caption, sub), ...])."""
    body = (f'<div class="wrap"><div class="head"><div><div class="kicker">{subtitle}</div><div class="title">{title}</div></div>'
            '<div class="meta">EXTERNAL IOS · task-78 · redesign BYPASS + CONTA<br>'
            'linguagem do Início/notificações · preto &amp; branco · cartões 22–26 pt · ícones 15–27 pt<br>'
            'iphone 390 pt · ipad 834 pt · Reduce Motion + VoiceOver · nenhum dado/ação removido</div></div>')
    for heading, cells in rows:
        cls = " one" if len(cells) == 1 else (" two" if len(cells) == 2 else (" four" if len(cells) == 4 else ""))
        body += f'<h2>{heading}</h2><div class="row{cls}">'
        for img, cap, sub in cells:
            body += (f'<div class="cell"><img src="../Mockups/{img}"><div class="cap"><b>{cap}</b>{("<br>" + sub) if sub else ""}</div></div>')
        body += '</div>'
    body += ('<div class="foot"><span>task-78 · EXBypassViewController + EXAccountViewController · preview estático (HTML/CSS) · 1.2.7 (bump do lead)</span>'
             '<span>antes: mockups 1.2.0–1.2.7 preservados em Design/Mockups/</span></div></div>')
    return ('<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>' + title + '</title><style>' +
            SHEET_CSS + '</style></head><body>' + body + '</body></html>')


BYPASS_AFTER_STATES = [
    ("desconectada", "disconnected", "VPN desconectada · serviço ativo"),
    ("conectada", "connected", "VPN conectada · Desconectar em vermelho"),
    ("conectando", "connecting", "conectando · spinner + CTA loading"),
    ("preparo", "preparing", "serviço em preparação · fallback local"),
    ("indisponivel", "offline", "serviço indisponível · VPN independente"),
    ("erro", "error", "erro inline · token ausente"),
]
BYPASS_BEFORE = [
    ("ex-bypass-iphone.png", "desconectada", ""),
    ("ex-bypass-conectada-iphone.png", "conectada", ""),
    ("ex-bypass-conectando-iphone.png", "conectando", ""),
    ("ex-bypass-preparo-iphone.png", "preparo", ""),
    ("ex-bypass-indisponivel-iphone.png", "indisponível", ""),
    ("ex-bypass-iphone.png", "erro (estado base)", ""),
]
CONTA_AFTER_STATES = [
    ("ex-conta-task78-iphone.png", "normal", "licença hero · cartões limpos"),
    ("ex-conta-aviso-task78-iphone.png", "aviso / kernel inativo", "EXNoticeView + CTA de acesso"),
    ("ex-conta-atualizando-task78-iphone.png", "atualizando", "loading inline + refresh"),
]


def main():
    from playwright.sync_api import sync_playwright

    os.makedirs(MOCK, exist_ok=True)
    files = {}
    for name, state, _cap in BYPASS_AFTER_STATES:
        files[f"ex-bypass-{name}-task78-iphone"] = bypass_after(state, ipad=False)
    files["ex-conta-task78-iphone"] = conta_after("normal", ipad=False)
    files["ex-conta-aviso-task78-iphone"] = conta_after("warning", ipad=False)
    files["ex-conta-atualizando-task78-iphone"] = conta_after("loading", ipad=False)
    files["ex-bypass-task78-ipad"] = bypass_after("disconnected", ipad=True)
    files["ex-conta-task78-ipad"] = conta_after("normal", ipad=True)

    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        for name, html in files.items():
            path = os.path.join(MOCK, name + ".png")
            vw = 834 if name.endswith("ipad") else 390
            ctx = b.new_context(viewport={"width": vw, "height": 900}, device_scale_factor=2)
            pg = ctx.new_page()
            pg.set_content(html, wait_until="load")
            pg.wait_for_timeout(150)
            pg.screenshot(path=path, full_page=True)
            ctx.close()
            print("wrote", path)

        # sheets -------------------------------------------------------------
        def render_sheet(html: str, name: str, min_h: int = 900):
            hp = os.path.join(HERE, name + ".html")
            with open(hp, "w", encoding="utf-8") as f:
                f.write(html)
            ctx = b.new_context(viewport={"width": 1440, "height": min_h}, device_scale_factor=1)
            pg = ctx.new_page()
            pg.goto("file:///" + hp.replace("\\", "/"), wait_until="load")
            pg.wait_for_timeout(320)
            hh = pg.evaluate("document.documentElement.scrollHeight")
            pg.set_viewport_size({"width": 1440, "height": max(hh, min_h)})
            pg.wait_for_timeout(220)
            out = os.path.join(MOCK, name + ".png")
            pg.screenshot(path=out, full_page=True)
            ctx.close()
            print("wrote", out)

        after_b = [(f"ex-bypass-{n}-task78-iphone.png", cap, sub) for n, _st, cap, sub in
                   [(a, b_, c, d) for a, b_, c, d in [(x[0], x[1], x[2], "") for x in BYPASS_AFTER_STATES]]]
        # simplify: use BYPASS_AFTER_STATES (name, state, cap)
        after_cells = [(f"ex-bypass-{name}-task78-iphone.png", cap, "") for name, _state, cap in BYPASS_AFTER_STATES]
        render_sheet(sheet("BYPASS — ANTES × DEPOIS", "EXTERNAL IOS · task-78 · 1.2.7",
                           [("ANTES — 1.2.0–1.2.7 · 6 cartões, 5 blocos de eyebrow, CTA escondido no passo 2", BYPASS_BEFORE),
                            ("DEPOIS — hero VPN+SERVIÇO, CTA no topo, horas com presets, 2 passos limpos, ícones novos", after_cells)]),
                     "task78-bypass-antes-depois")

        render_sheet(sheet("CONTA — ANTES × DEPOIS", "EXTERNAL IOS · task-78 · 1.2.7",
                           [("ANTES — 1.2.0–1.2.7 (4 cartões, diagnóstico misturado à compatibilidade)  ×  DEPOIS — licença hero, função com glifo, dispositivo em tiles, compatibilidade, diagnóstico, Sair", [("ex-conta-iphone.png", "antes · Conta", "licença/função/dispositivo/compatibilidade + Sair"), ("ex-conta-task78-iphone.png", "depois · Conta", "5 cartões + Sair · rodapé discreto")])]),
                     "task78-conta-antes-depois")
        render_sheet(sheet("CONTA — ESTADOS", "EXTERNAL IOS · task-78 · 1.2.7",
                           [("DEPOIS — aviso (EXNoticeView + CTA de acesso) e carregando (notice com spinner)", [("ex-conta-aviso-task78-iphone.png", "aviso · kernel inativo", "warning + Ativar acesso kernel"), ("ex-conta-atualizando-task78-iphone.png", "atualizando", "loading inline + refresh")])]),
                     "task78-conta-estados")
        render_sheet(sheet("iPad — ANTES × DEPOIS", "EXTERNAL IOS · task-78 · 1.2.7",
                           [("ANTES — 1.2.0–1.2.7", [("ex-bypass-ipad.png", "BYPASS iPad", ""), ("ex-conta-ipad.png", "Conta iPad", "")]),
                            ("DEPOIS — coluna 640 pt no BYPASS · Conta com licença hero + 2 colunas + rodapé", [("ex-bypass-task78-ipad.png", "BYPASS iPad", ""),
                                        ("ex-conta-task78-ipad.png", "Conta iPad", "")])]),
                     "task78-ipad-antes-depois")
        b.close()


if __name__ == "__main__":
    main()
