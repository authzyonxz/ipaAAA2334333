#!/usr/bin/env python3
"""EXTERNAL IOS — preview HTML + mockups PNG (task-20, design).

Gera Design/preview/external-ios-preview.html (fonte da verdade dos mockups, sem CDN)
e captura Design/Mockups/ex-*.png com Playwright/Chrome (390×844 @2x iPhone; 834×1194 @2x iPad).
Uso: python3 external-ios/Design/preview/build_preview.py [--html-only]
"""
from __future__ import annotations

import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DESIGN = os.path.dirname(HERE)
MOCKUPS = os.path.join(DESIGN, "Mockups")
ICON_SVG = "../Icons/svg/"

# ---------------------------------------------------------------------------
# Dados de exemplo (espelham os seeds reais do backend / EXModels)
# ---------------------------------------------------------------------------
FUNCTIONS = [
    ("ext_hs_alto", "HS ALTO", "Headshot alto", "active"),
    ("ext_hs_alto_antena", "HS ALTO + ANTENA", "Headshot alto + antena", "available"),
    ("ext_hs_pescoco", "HS PESCOÇO", "Headshot no pescoço", "locked:await"),
    ("ext_hs_pescoco_antena", "HS PESCOÇO + ANTENA", "Headshot no pescoço + antena", "available"),
    ("ext_hs_peito", "HS PEITO", "Headshot no peito", "locked:maintenance"),
    ("ext_hs_peito_antena", "HS PEITO + ANTENA", "Headshot no peito + antena", "locked:await"),
    ("ext_bala_magica", "BALA MÁGICA", "Bala mágica", "available"),
    ("ext_bala_magica_antena", "BALA MÁGICA + ANTENA", "Bala mágica + antena", "available"),
]

UI_PATHS = {
    "refresh": '<path d="M20 11a8 8 0 0 0-14.7-4.4L4 8"/><path d="M4 4v4h4"/><path d="M4 13a8 8 0 0 0 14.7 4.4L20 16"/><path d="M20 20v-4h-4"/>',
    "arrow-right": '<path d="M4 12h15"/><path d="m13 6 6 6-6 6"/>',
    "key": '<circle cx="7.4" cy="15.6" r="3.6"/><path d="m10 13 8.6-8.6"/><path d="m16.5 6.5 2.6 2.6"/><path d="m14 9 2.5 2.5"/>',
    "lock": '<rect x="5" y="10" width="14" height="10.5" rx="3"/><path d="M8.2 10V7.2a3.8 3.8 0 0 1 7.6 0V10"/>',
    "check": '<path d="m4.6 12.6 4.8 4.8L19.6 6.6"/>',
    "alert": '<path d="M12 3.2 2.8 19.3h18.4L12 3.2Z"/><path d="M12 9.2v4.4"/><circle cx="12" cy="16.3" r=".75" fill="currentColor" stroke="none"/>',
    "shield-check": '<path d="M12 2.8 4.6 5.7v5.6c0 4.4 3 8.1 7.4 9.9 4.4-1.8 7.4-5.5 7.4-9.9V5.7L12 2.8Z"/><path d="m8.6 12 2.3 2.3 4.6-5"/>',
    "copy": '<rect x="8.5" y="8.5" width="11" height="12" rx="2.5"/><path d="M15.5 8.5V6.2a2.2 2.2 0 0 0-2.2-2.2H6.2A2.2 2.2 0 0 0 4 6.2v7.1a2.2 2.2 0 0 0 2.2 2.2h2.3"/>',
    "home": '<path d="M3.2 10.5 12 3.5l8.8 7"/><path d="M5.5 9.6V20h13V9.6"/><path d="M9.8 20v-5.2h4.4V20"/>',
    "user": '<circle cx="12" cy="8" r="3.6"/><path d="M4.6 20.2c.7-3.6 3.5-5.7 7.4-5.7s6.7 2.1 7.4 5.7"/>',
    "xmark": '<path d="m6 6 12 12M18 6 6 18"/>',
    "chevron-right": '<path d="m9 5 7 7-7 7"/>',
    "iphone": '<rect x="6.5" y="2.5" width="11" height="19" rx="3"/><path d="M10.5 5.2h3"/>',
    "power": '<path d="M12 3v8.2"/><path d="M7.2 6.2a7.3 7.3 0 1 0 9.6 0"/>',
    "clock": '<circle cx="12" cy="12" r="8.4"/><path d="M12 7.4V12l3 2"/>',
    "spark": '<path d="M12 3.2c.5 4.6 1.8 6.2 6.4 6.9-4.6.7-5.9 2.3-6.4 6.9-.5-4.6-1.8-6.2-6.4-6.9 4.6-.7 5.9-2.3 6.4-6.9Z" fill="currentColor" stroke="none"/>',
    "wave": '<path d="M4 12c2.7 0 2.7-6 5.3-6s2.7 12 5.4 12 2.6-6 5.3-6"/>',
    "info": '<circle cx="12" cy="12" r="8.4"/><path d="M12 11v5"/><circle cx="12" cy="7.8" r=".8" fill="currentColor" stroke="none"/>',
}


def uic(name: str, size: int = 18, sw: float = 1.7) -> str:
    return (
        f'<svg class="uic" width="{size}" height="{size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
        f'stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">{UI_PATHS[name]}</svg>'
    )


def fn_icon(fid: str, size: int = 26) -> str:
    return f'<img class="fn-art" src="{ICON_SVG}{fid}.svg" width="{size}" height="{size}" alt="">'


# ---------------------------------------------------------------------------
# CSS
# ---------------------------------------------------------------------------
CSS = r"""
* { box-sizing: border-box; -webkit-font-smoothing: antialiased; }
html, body { margin: 0; background: #101010; }
body { padding: 36px 40px 70px; font-family: "Segoe UI", -apple-system, system-ui, sans-serif; }
.stage { display: flex; flex-wrap: wrap; gap: 38px; align-items: flex-start; justify-content: center; }
.device {
  position: relative; width: 390px; min-height: 844px; flex: none; overflow: hidden; isolation: isolate;
  color: #fff; font-family: "Segoe UI", -apple-system, "SF Pro Display", system-ui, sans-serif;
  --bg: #050505; --sec: rgba(255,255,255,.68); --ter: rgba(255,255,255,.52); --mut: rgba(255,255,255,.36);
  --line: rgba(255,255,255,.10); --line-2: rgba(255,255,255,.22); --line-3: rgba(255,255,255,.55);
  --mono: ui-monospace, "SF Mono", "Cascadia Mono", Consolas, monospace;
  background:
    radial-gradient(120% 70% at 50% -8%, rgba(255,255,255,.085) 0%, rgba(255,255,255,0) 58%),
    radial-gradient(70% 50% at 0% 104%, rgba(255,255,255,.036), transparent 70%), #050505;
}
.device.fixed { height: 844px; }
.device.ipad { width: 834px; min-height: 1194px; }
.device.ipad.fixed { height: 1194px; }
.fx { position: absolute; inset: 0; z-index: 0; width: 100%; height: 100%; display: block; pointer-events: none; }
.orbits { position: absolute; inset: 0; z-index: 1; pointer-events: none; overflow: hidden; }
.orbit { position: absolute; border-radius: 50%; border: 1px solid rgba(255,255,255,.05); }
.orbit.b { border-color: rgba(255,255,255,.032); }
.content { position: relative; z-index: 2; display: flex; flex-direction: column; min-height: 844px; }
.device.ipad .content { min-height: 1194px; }
.device.fixed .content { height: 100%; }
.grow { flex: 1 1 auto; }
.pad { padding: 0 16px; }
.ipad .pad { padding: 0 24px; }
.inner { width: 100%; max-width: 980px; margin: 0 auto; }

/* status bar (só maquete; no app é o sistema) */
.statusbar { height: 47px; flex: none; display: flex; align-items: flex-end; justify-content: space-between; padding: 0 24px 7px; font-size: 14px; font-weight: 600; letter-spacing: .1px; }
.ipad .statusbar { height: 26px; padding: 0 20px 5px; }
.sb-r { display: flex; align-items: center; gap: 6px; }
.sb-r svg { display: block; }

/* topbar */
.topbar { height: 44px; flex: none; display: flex; align-items: center; justify-content: space-between; gap: 10px; }
.brand { font-size: 15px; font-weight: 700; letter-spacing: 3.2px; white-space: nowrap; }
.brand--login { font-size: 24px; letter-spacing: 5.2px; text-shadow: 0 0 30px rgba(255,255,255,.28); }
.top-actions { display: flex; align-items: center; gap: 8px; }
.pill { display: inline-flex; align-items: center; gap: 6px; height: 30px; padding: 0 11px; border-radius: 999px; border: 1px solid var(--line-2); background: rgba(255,255,255,.035); font-size: 10.5px; font-weight: 700; letter-spacing: 1.2px; color: rgba(255,255,255,.9); white-space: nowrap; }
.pill .dot { width: 5px; height: 5px; border-radius: 50%; background: #fff; box-shadow: 0 0 8px rgba(255,255,255,.8); }
.icon-btn { width: 44px; height: 44px; border-radius: 50%; border: 1px solid var(--line); background: rgba(255,255,255,.03); color: #fff; display: grid; place-items: center; flex: none; }
.icon-btn.sm { width: 40px; height: 40px; border-radius: 13px; }
.icon-btn.plain { border-color: transparent; background: transparent; }

/* cabeçalho de página */
.pagehead { padding-top: 12px; }
.eyebrow { display: flex; align-items: center; gap: 8px; font-size: 11px; font-weight: 600; letter-spacing: 1.6px; text-transform: uppercase; color: var(--ter); line-height: 1.3; }
.eyebrow::before { content: ""; width: 16px; height: 1px; background: rgba(255,255,255,.38); flex: none; }
.eyebrow--plain::before { display: none; }
h1 { margin: 8px 0 8px; font-size: 30px; line-height: 1.15; letter-spacing: -.3px; font-weight: 700; }
.ipad h1 { font-size: 36px; margin-top: 10px; }
.lead { margin: 0; max-width: 340px; font-size: 14px; line-height: 1.5; color: var(--sec); }
.ipad .lead { max-width: 560px; font-size: 15px; }

/* faixa de acesso */
.access { margin-top: 14px; display: flex; align-items: center; gap: 11px; padding: 10px 12px; border: 1px solid var(--line); border-radius: 16px; background: linear-gradient(180deg, rgba(255,255,255,.045), rgba(255,255,255,.015)); }
.access .a-ico { width: 32px; height: 32px; border-radius: 50%; border: 1px solid rgba(255,255,255,.18); display: grid; place-items: center; flex: none; color: #fff; }
.access .a-body { flex: 1; min-width: 0; }
.access .a-title { font-size: 12.5px; font-weight: 600; letter-spacing: .15px; line-height: 1.3; }
.access .a-sub { font-size: 11.5px; line-height: 1.4; color: var(--ter); margin-top: 1px; }
.access .a-tag { flex: none; display: inline-flex; align-items: center; gap: 4px; font-size: 9px; font-weight: 700; letter-spacing: 1.3px; color: rgba(255,255,255,.72); border: 1px solid var(--line-2); border-radius: 999px; padding: 4px 8px; }
.access.warn { border-color: rgba(255,255,255,.26); background: rgba(255,255,255,.05); }
.a-btn { flex: none; height: 36px; padding: 0 12px; border-radius: 999px; border: 1px solid rgba(255,255,255,.32); background: rgba(255,255,255,.06); color: #fff; font-size: 11px; font-weight: 600; display: inline-flex; align-items: center; gap: 5px; }

/* cards de função */
.fn-list { display: flex; flex-direction: column; gap: 12px; margin-top: 16px; }
.ipad .fn-list { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin-top: 18px; }
.fn { position: relative; display: flex; align-items: flex-start; gap: 11px; padding: 16px; border-radius: 22px; border: 1px solid var(--line); background: linear-gradient(180deg, #141414 0%, #0A0A0A 100%); box-shadow: inset 0 1px 0 rgba(255,255,255,.05), 0 18px 40px -32px rgba(0,0,0,.9); }
.ipad .fn { padding: 17px 16px; }
.fn.active { border-color: rgba(255,255,255,.55); background: radial-gradient(110% 170% at 0% 0%, rgba(255,255,255,.10), rgba(255,255,255,0) 55%), linear-gradient(180deg, #1B1B1B 0%, #0C0C0C 100%); box-shadow: inset 0 1px 0 rgba(255,255,255,.18), 0 0 0 1px rgba(255,255,255,.07), 0 26px 60px -32px rgba(255,255,255,.30); }
.fn.locked { background: linear-gradient(180deg, #0C0C0C 0%, #080808 100%); border-color: rgba(255,255,255,.065); box-shadow: inset 0 1px 0 rgba(255,255,255,.03); }
.fn-tile { width: 52px; height: 52px; flex: none; display: grid; place-items: center; border-radius: 16px; border: 1px solid rgba(255,255,255,.16); background: radial-gradient(circle at 36% 28%, rgba(255,255,255,.17), rgba(255,255,255,.03) 62%); }
.fn.active .fn-tile { border-color: rgba(255,255,255,.5); background: radial-gradient(circle at 36% 28%, rgba(255,255,255,.26), rgba(255,255,255,.05) 62%); box-shadow: 0 0 26px -8px rgba(255,255,255,.5), inset 0 1px 0 rgba(255,255,255,.22); }
.fn.locked .fn-tile { opacity: .42; border-color: rgba(255,255,255,.1); background: rgba(255,255,255,.022); }
.fn-art { display: block; }
.fn-body { flex: 1; min-width: 0; padding-top: 1px; }
.fn-name { font-size: 16px; font-weight: 600; line-height: 1.25; letter-spacing: 0; }
.fn.locked .fn-name { color: rgba(255,255,255,.62); }
.fn-desc { margin: 3px 0 8px; font-size: 13px; line-height: 1.4; color: var(--sec); }
.fn.locked .fn-desc { color: var(--mut); }
.fn-state { display: flex; align-items: center; flex-wrap: wrap; gap: 6px 8px; min-height: 22px; }
.badge { display: inline-flex; align-items: center; gap: 5px; height: 22px; padding: 0 8px; border-radius: 999px; border: 1px solid var(--line-2); font-size: 10.5px; font-weight: 700; letter-spacing: 1.2px; line-height: 1; text-transform: uppercase; white-space: nowrap; color: rgba(255,255,255,.72); }
.badge--active { background: #fff; color: #050505; border-color: #fff; }
.badge--active .bdot { background: #050505; box-shadow: none; }
.badge--locked { border-color: rgba(255,255,255,.1); color: rgba(255,255,255,.46); letter-spacing: 1.05px; padding: 0 7px; }
.badge--busy { border-color: rgba(255,255,255,.36); color: #fff; }
.bdot { width: 4px; height: 4px; border-radius: 50%; background: rgba(255,255,255,.8); flex: none; }
.bdot--hollow { background: transparent; border: 1px solid rgba(255,255,255,.55); }
.fn-note { font-size: 10.5px; color: var(--ter); letter-spacing: .1px; }
/* task-38 (final, user choice): switch is centred on the whole card (not the name row / tile). */
.toggle-hit { flex: none; align-self: center; width: 52px; height: 44px; margin: 0 -4px 0 0; display: grid; place-items: center; }
.toggle { position: relative; width: 52px; height: 32px; border-radius: 16px; background: rgba(255,255,255,.10); border: 1px solid rgba(255,255,255,.18); box-shadow: inset 0 1px 2px rgba(0,0,0,.35); }
.toggle::after { content: ""; position: absolute; top: 2px; left: 2px; width: 26px; height: 26px; border-radius: 50%; background: #fff; box-shadow: 0 2px 7px rgba(0,0,0,.55); }
.fn.active .toggle { background: #fff; border-color: #fff; box-shadow: 0 0 18px -4px rgba(255,255,255,.45); }
.fn.active .toggle::after { left: 22px; background: #050505; box-shadow: 0 2px 5px rgba(0,0,0,.25); }
.fn.locked .toggle { background: rgba(255,255,255,.035); border-color: rgba(255,255,255,.08); box-shadow: none; }
.fn.locked .toggle::after { background: rgba(255,255,255,.22); box-shadow: none; }
.fn.busy .toggle { background: rgba(255,255,255,.06); border-color: rgba(255,255,255,.3); }
.fn.busy .toggle::after { display: none; }
.fn-list.all-busy .toggle-hit { opacity: .35; }
.fn-list.all-busy .fn.busy .toggle-hit { opacity: 1; }
.fn.busy .toggle::before { content: ""; position: absolute; left: 50%; top: 50%; width: 15px; height: 15px; margin: -7.5px 0 0 -7.5px; border-radius: 50%; border: 1.6px solid rgba(255,255,255,.22); border-top-color: #fff; }
.trust { display: flex; align-items: center; justify-content: center; gap: 6px; margin-top: 16px; font-size: 11.5px; line-height: 1.45; color: var(--ter); text-align: center; }
.ipad .trust { margin-top: 18px; }

/* tab bar flutuante */
.tabbar { width: 336px; max-width: calc(100% - 32px); height: 58px; flex: none; margin: 24px auto 14px; padding: 5px; display: flex; gap: 4px; border-radius: 29px; border: 1px solid rgba(255,255,255,.14); background: rgba(16,16,16,.86); backdrop-filter: blur(18px); box-shadow: 0 22px 44px -20px #000, inset 0 1px 0 rgba(255,255,255,.08); }
.tab { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; border-radius: 24px; color: rgba(255,255,255,.5); font-size: 10.5px; font-weight: 600; letter-spacing: .3px; }
.tab svg { display: block; }
.tab.active { color: #fff; background: rgba(255,255,255,.12); box-shadow: inset 0 1px 0 rgba(255,255,255,.08); }
.homebar { width: 134px; height: 5px; border-radius: 3px; background: rgba(255,255,255,.6); margin: 0 auto 8px; flex: none; }
.ipad .homebar { margin-bottom: 10px; }

/* LOGIN */
.login-content { padding: 0 16px; align-items: center; }
.login-brand { margin-top: 30px; font-size: 24px; font-weight: 700; letter-spacing: 5.2px; text-shadow: 0 0 32px rgba(255,255,255,.3); }
.login-stage { position: relative; width: 100%; display: flex; flex-direction: column; align-items: center; margin-top: 50px; }
.login-card { position: relative; z-index: 2; width: 100%; max-width: 358px; padding: 24px; border-radius: 28px; border: 1px solid rgba(255,255,255,.14); background: linear-gradient(180deg, rgba(20,20,20,.88) 0%, rgba(7,7,7,.92) 100%); backdrop-filter: blur(18px); box-shadow: 0 44px 90px -42px #000, inset 0 1px 0 rgba(255,255,255,.10); }
.login-card::before { content: ""; position: absolute; inset: 0; border-radius: inherit; pointer-events: none; background: radial-gradient(90% 60% at 50% 0%, rgba(255,255,255,.08), transparent 65%); }
.login-card > * { position: relative; }
.login-title { margin: 9px 0 8px; font-size: 28px; line-height: 1.16; letter-spacing: -.3px; font-weight: 700; }
.login-lead { margin: 0 0 18px; font-size: 14px; line-height: 1.5; color: var(--sec); }
.field-head { display: flex; align-items: baseline; justify-content: space-between; margin-bottom: 7px; }
.field-head label { font-size: 11px; font-weight: 600; letter-spacing: 1.4px; text-transform: uppercase; color: rgba(255,255,255,.62); }
.field-head span { font-family: var(--mono); font-size: 10px; letter-spacing: .4px; color: var(--mut); }
.field { height: 56px; display: flex; align-items: center; gap: 10px; padding: 0 14px; border-radius: 16px; border: 1px solid rgba(255,255,255,.16); background: rgba(0,0,0,.46); box-shadow: inset 0 2px 6px rgba(0,0,0,.45); color: #fff; }
.field .fi { display: grid; place-items: center; color: var(--ter); flex: none; }
.field .placeholder { font-family: var(--mono); font-size: 17px; font-weight: 600; letter-spacing: 1.4px; color: rgba(255,255,255,.40); }
.field .value { font-family: var(--mono); font-size: 17px; font-weight: 700; letter-spacing: 1.1px; }
.field.focused { border-color: rgba(255,255,255,.58); box-shadow: 0 0 0 3px rgba(255,255,255,.08), inset 0 2px 6px rgba(0,0,0,.45); }
.field.error { border-color: rgba(255,255,255,.5); box-shadow: 0 0 0 3px rgba(255,255,255,.07), inset 0 2px 6px rgba(0,0,0,.45); }
.btn-primary { width: 100%; height: 54px; margin-top: 16px; border: 0; border-radius: 27px; background: #fff; color: #050505; font-family: inherit; font-size: 16px; font-weight: 600; letter-spacing: .2px; display: flex; align-items: center; justify-content: center; gap: 8px; box-shadow: 0 18px 36px -18px rgba(255,255,255,.42); }
.btn-primary .uic { margin-top: 1px; }
.btn-primary.loading { background: #EDEDED; color: rgba(5,5,5,.72); }
.spinner-dark { width: 16px; height: 16px; border-radius: 50%; border: 2px solid rgba(5,5,5,.2); border-top-color: #050505; display: inline-block; }
.secure { margin: 12px 0 0; display: flex; align-items: center; justify-content: center; gap: 5px; font-size: 11.5px; color: var(--ter); }
.inline-error { display: flex; align-items: flex-start; gap: 7px; margin: 8px 0 12px; padding: 9px 10px; border-radius: 12px; border: 1px solid rgba(255,255,255,.28); background: rgba(255,255,255,.055); font-size: 12px; line-height: 1.45; color: rgba(255,255,255,.86); }
.inline-error .uic { flex: none; margin-top: 1px; }
.login-note { margin: 22px 0 0; font-size: 13px; line-height: 1.5; color: var(--ter); text-align: center; }
.login-note strong { color: #fff; font-weight: 600; }
.login-footer { margin-top: auto; padding: 14px 0 10px; font-family: var(--mono); font-size: 10px; letter-spacing: 1.5px; color: rgba(255,255,255,.32); text-transform: uppercase; }
.ipad .login-content { padding: 0 24px; }
.ipad .login-brand { margin-top: 56px; font-size: 28px; letter-spacing: 6px; }
.ipad .login-stage { margin-top: 72px; }
.ipad .login-card { max-width: 430px; padding: 28px; }
.ipad .login-note { margin-top: 26px; font-size: 13.5px; }
.login-orb { left: 50%; top: 236px; width: 560px; height: 560px; margin-left: -280px; }
.login-orb.b { width: 700px; height: 700px; margin-left: -350px; top: 166px; }

/* MODAIS */
.overlay { position: absolute; inset: 0; z-index: 6; background: rgba(0,0,0,.74); backdrop-filter: blur(5px); -webkit-backdrop-filter: blur(5px); }
.scene { position: absolute; inset: 0; z-index: 2; overflow: hidden;
  background: radial-gradient(120% 70% at 50% -8%, rgba(255,255,255,.085) 0%, rgba(255,255,255,0) 58%), radial-gradient(70% 50% at 0% 104%, rgba(255,255,255,.036), transparent 70%), #050505; }
.scene .content { height: 100%; min-height: 0; }
.scene .tabbar { position: absolute; left: 50%; bottom: 38px; transform: translateX(-50%); margin: 0; z-index: 3; }
.scene .homebar { position: absolute; left: 50%; bottom: 10px; transform: translateX(-50%); margin: 0; z-index: 3; }
.modal-wrap { position: absolute; inset: 0; z-index: 7; display: flex; align-items: center; justify-content: center; padding: 32px; }
.modal { position: relative; width: 326px; border-radius: 28px; padding: 24px; text-align: center; border: 1px solid rgba(255,255,255,.22); background: radial-gradient(100% 70% at 50% 0%, rgba(255,255,255,.08), transparent 60%), linear-gradient(180deg, #171717 0%, #090909 100%); box-shadow: 0 50px 100px -30px #000, inset 0 1px 0 rgba(255,255,255,.14), 0 0 80px -30px rgba(255,255,255,.22); }
.modal-x { position: absolute; top: 10px; right: 10px; width: 44px; height: 44px; display: grid; place-items: center; }
.modal-x span { width: 34px; height: 34px; border-radius: 50%; border: 1px solid rgba(255,255,255,.12); display: grid; place-items: center; color: rgba(255,255,255,.66); }
.medal { position: relative; width: 68px; height: 68px; margin: 4px auto 14px; border-radius: 50%; display: grid; place-items: center; border: 1px solid rgba(255,255,255,.5); background: radial-gradient(circle at 38% 28%, rgba(255,255,255,.26), rgba(255,255,255,.05) 64%); box-shadow: 0 0 42px -8px rgba(255,255,255,.42), inset 0 1px 0 rgba(255,255,255,.3); color: #fff; }
.medal::before { content: ""; position: absolute; inset: -9px; border-radius: 50%; border: 1px dashed rgba(255,255,255,.18); }
.medal::after { content: ""; position: absolute; inset: 6px; border-radius: 50%; border: 1px solid rgba(255,255,255,.10); }
.modal-eyebrow { font-family: var(--mono); font-size: 9px; font-weight: 600; letter-spacing: 2.4px; color: rgba(255,255,255,.42); text-transform: uppercase; }
.modal-title { margin: 6px 0 0; font-size: 27px; line-height: 1.12; font-weight: 800; letter-spacing: 1.3px; text-transform: uppercase; }
.modal-title span { display: block; }
.modal-body { margin: 12px auto 0; max-width: 262px; font-size: 14px; line-height: 1.55; color: var(--sec); }
.modal-body strong { color: #fff; font-weight: 600; }
.modal-chip { display: inline-flex; align-items: center; gap: 6px; margin-top: 16px; height: 28px; padding: 0 11px; border-radius: 999px; border: 1px solid rgba(255,255,255,.18); background: rgba(255,255,255,.035); font-size: 9.5px; font-weight: 700; letter-spacing: 1.4px; color: rgba(255,255,255,.82); text-transform: uppercase; }
.modal-btn { width: 100%; height: 52px; margin-top: 20px; border-radius: 26px; background: #fff; color: #050505; display: flex; align-items: center; justify-content: center; font-size: 14px; font-weight: 700; letter-spacing: 2.4px; box-shadow: 0 16px 30px -18px rgba(255,255,255,.4); }
/* task-38: injected modal has no chip — body → FECHAR = 26 pt; restore keeps chip (16/20). */
.modal--nochip .modal-btn { margin-top: 26px; }

/* task-44: overlay custom de ativação do acesso (intro → ativando → ativado / falha) */
.access-modal .modal-body { max-width: 262px; }
.access-modal .modal-btn { margin-top: 26px; letter-spacing: .2px; font-size: 16px; font-weight: 600; }
.access-intro .modal-btn { margin-top: 20px; }
.access-secondary { width: 100%; height: 44px; margin-top: 8px; display: flex; align-items: center; justify-content: center; font-size: 14px; font-weight: 600; color: rgba(255,255,255,.62); letter-spacing: .1px; }
.access-modal--failure .modal-title { font-size: 26px; }
.ring-spin { width: 34px; height: 34px; border-radius: 50%; border: 2.6px solid rgba(255,255,255,.18); border-top-color: #fff; }

/* task-47: aba BYPASS */
.byp-panel { margin-top: 12px; }
.byp-stepper { display: flex; align-items: center; justify-content: center; gap: 22px; padding: 4px 0 2px; }
.byp-stepbtn { width: 46px; height: 46px; border-radius: 50%; border: 1px solid rgba(255,255,255,.24); background: rgba(255,255,255,.045); display: grid; place-items: center; font-size: 24px; font-weight: 400; line-height: 1; color: #fff; }
.byp-stepbtn.dim { opacity: .3; }
.byp-val { min-width: 112px; text-align: center; font-family: var(--mono); font-size: 30px; font-weight: 600; letter-spacing: -.5px; }
.byp-val span { font-size: 16px; font-weight: 500; color: var(--ter); margin-left: 3px; letter-spacing: 0; }
.byp-steperfoot { display: flex; justify-content: space-between; align-items: center; gap: 10px; margin-top: 8px; font-size: 11px; color: var(--ter); }
.byp-save { font-family: var(--mono); font-size: 9.5px; letter-spacing: .4px; color: rgba(255,255,255,.55); display: inline-flex; align-items: center; gap: 4px; }
.byp-step { display: flex; gap: 12px; align-items: flex-start; }
.byp-step-num { flex: none; width: 24px; height: 24px; border-radius: 50%; border: 1px solid rgba(255,255,255,.24); display: grid; place-items: center; font: 600 11px var(--mono); color: rgba(255,255,255,.72); margin-top: 1px; }
.byp-step-t { font-size: 14px; font-weight: 600; line-height: 1.25; letter-spacing: .1px; }
.byp-step-s { margin-top: 3px; font-size: 12px; line-height: 1.5; color: var(--ter); }
.byp-note { display: flex; gap: 6px; align-items: flex-start; margin: 8px 0 0 36px; font-size: 11.5px; line-height: 1.5; color: var(--ter); }
.byp-note b { color: rgba(255,255,255,.78); font-weight: 600; }
.byp-note .uic { flex: none; margin-top: 1px; opacity: .85; }
.byp-btn { height: 52px; border-radius: 26px; display: flex; align-items: center; justify-content: center; gap: 8px; font-size: 15px; font-weight: 600; letter-spacing: .1px; margin: 12px 0 0 36px; }
.byp-btn--secondary { border: 1px solid rgba(255,255,255,.24); background: rgba(255,255,255,.055); color: #fff; }
.byp-btn--primary { background: #fff; color: #050505; box-shadow: 0 18px 36px -20px rgba(255,255,255,.4); }
.byp-btn.disabled { opacity: .35; }
.byp-btn--danger { background: #FF453A; color: #050505; box-shadow: 0 18px 36px -20px rgba(255,69,58,.35); }
.byp-btn--loading { background: rgba(255,255,255,.08); border: 1px solid rgba(255,255,255,.18); color: rgba(255,255,255,.72); box-shadow: none; }
.byp-svc-desc { margin-top: 2px; font-size: 12px; line-height: 1.5; color: var(--ter); }
.byp-sep { height: 1px; background: rgba(255,255,255,.08); margin: 16px 0; }
.byp-conn-detail { margin: 8px 0 0 36px; font-size: 12px; line-height: 1.4; color: var(--ter); }
.byp-help { display: flex; align-items: center; justify-content: center; gap: 6px; height: 44px; margin-top: 10px; font-size: 12.5px; font-weight: 600; color: rgba(255,255,255,.62); }
.byp-status .badge { flex: none; }
.byp-status .a-sub { max-width: 224px; }

/* CONTA */
.panel { border: 1px solid var(--line); border-radius: 22px; padding: 16px; background: linear-gradient(180deg, #141414 0%, #0A0A0A 100%); box-shadow: inset 0 1px 0 rgba(255,255,255,.05), 0 18px 40px -34px rgba(0,0,0,.9); }
.sec-head { display: flex; align-items: center; justify-content: space-between; gap: 10px; margin-bottom: 12px; }
.sec-head .eyebrow { color: var(--ter); }
.sec-ico { color: var(--ter); display: inline-flex; }
.key-row { display: flex; align-items: center; gap: 8px; justify-content: space-between; }
.key { font-family: var(--mono); font-size: 19px; font-weight: 700; letter-spacing: .8px; white-space: nowrap; }
.key-sub { margin-top: 4px; font-size: 11.5px; color: var(--ter); }
.divider { height: 1px; background: var(--sep); margin: 14px 0; }
.lic-main { display: flex; align-items: flex-end; justify-content: space-between; gap: 12px; }
.stat { font-size: 22px; font-weight: 600; line-height: 1.15; letter-spacing: -.2px; font-family: var(--mono); }
.lic-sub { margin-top: 5px; font-size: 11.5px; color: var(--ter); line-height: 1.45; }
.lic-exp { text-align: right; flex: none; }
.lic-exp .lbl { font-size: 10px; font-weight: 600; letter-spacing: 1.3px; color: var(--ter); text-transform: uppercase; }
.lic-exp .val { margin-top: 4px; font-size: 13px; font-weight: 600; font-family: var(--mono); letter-spacing: .2px; }
.lic-exp .val2 { margin-top: 2px; font-size: 11px; color: var(--ter); font-family: var(--mono); }
.progress { margin-top: 14px; height: 4px; border-radius: 2px; background: rgba(255,255,255,.10); overflow: hidden; }
.progress span { display: block; height: 100%; width: 97%; border-radius: 2px; background: #fff; box-shadow: 0 0 10px rgba(255,255,255,.5); }
.lic-meta { display: flex; justify-content: space-between; margin-top: 8px; font-size: 10.5px; color: var(--ter); }
.fn-mini { display: flex; align-items: center; gap: 12px; }
.fn-mini .fn-tile { width: 44px; height: 44px; border-radius: 14px; }
.fn-mini .fn-tile img { width: 24px; height: 24px; }
.fn-mini-body { flex: 1; min-width: 0; }
.fn-mini-name { font-size: 16px; font-weight: 600; letter-spacing: .2px; line-height: 1.25; }
.fn-mini-sub { font-size: 11.5px; color: var(--ter); margin-top: 2px; line-height: 1.4; }
.mini-btn { flex: none; height: 34px; padding: 0 12px; border-radius: 17px; border: 1px solid rgba(255,255,255,.2); background: rgba(255,255,255,.035); color: #fff; font-size: 11.5px; font-weight: 600; display: inline-flex; align-items: center; gap: 2px; }
.grid2 { display: grid; grid-template-columns: 1fr 1fr; gap: 14px 12px; }
.kv .k { font-size: 10px; font-weight: 600; letter-spacing: 1.3px; color: var(--ter); text-transform: uppercase; }
.kv .v { margin-top: 4px; font-size: 14px; font-weight: 600; line-height: 1.3; letter-spacing: .1px; }
.kv .v.mono { font-family: var(--mono); font-size: 13px; font-weight: 600; letter-spacing: .1px; }
.kv .v .sub { display: block; margin-top: 2px; font-size: 10.5px; font-weight: 400; color: var(--ter); letter-spacing: .1px; }
.compat-lead { display: flex; align-items: center; gap: 10px; margin-bottom: 10px; }
.compat-lead .ci { width: 36px; height: 36px; border-radius: 50%; border: 1px solid rgba(255,255,255,.2); display: grid; place-items: center; flex: none; }
.compat-lead .ct { flex: 1; min-width: 0; }
.compat-lead .ct b { display: block; font-size: 14px; font-weight: 600; letter-spacing: .15px; }
.compat-lead .ct span { display: block; margin-top: 2px; font-size: 11px; line-height: 1.4; color: var(--ter); }
.badge--ok { border-color: rgba(255,255,255,.32); color: rgba(255,255,255,.86); }
.kv-rows { margin-top: 4px; }
.kv-row { display: flex; align-items: center; justify-content: space-between; gap: 10px; padding: 8px 0; border-top: 1px solid rgba(255,255,255,.06); }
.kv-row .k { font-size: 11px; color: var(--ter); letter-spacing: .2px; }
.kv-row .v { font-size: 12px; font-weight: 600; text-align: right; line-height: 1.35; }
.kv-row .v .mono { font-family: var(--mono); font-size: 10.5px; font-weight: 500; color: var(--ter); display: block; margin-top: 1px; letter-spacing: .2px; }
.compat-foot { margin-top: 8px; font-family: var(--mono); font-size: 9.5px; color: var(--mut); letter-spacing: .3px; }
.btn-ghost { width: 100%; height: 52px; border-radius: 26px; border: 1px solid rgba(255,255,255,.22); background: rgba(255,255,255,.03); color: #fff; font-family: inherit; font-size: 15px; font-weight: 600; letter-spacing: .2px; display: flex; align-items: center; justify-content: center; gap: 8px; }
.acct-foot { text-align: center; padding: 4px 0 0; }
.acct-foot p { margin: 0 0 5px; font-family: var(--mono); font-size: 9.5px; letter-spacing: 1.1px; color: rgba(255,255,255,.32); text-transform: uppercase; }
.acct-foot p.sec { font-family: inherit; font-size: 11px; letter-spacing: 0; text-transform: none; color: var(--ter); display: flex; align-items: center; justify-content: center; gap: 5px; }
.acct-stack { display: flex; flex-direction: column; gap: 12px; }
.ipad .account-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; align-items: start; }
.ipad .account-col { display: flex; flex-direction: column; gap: 14px; }

/* --- HOTFIX task-34: Login minimalista + Início sem lead --- */
.fire-hint { display: flex; align-items: center; gap: 5px; margin-top: -2px; font-size: 12px; line-height: 1.45; color: var(--ter); letter-spacing: .05px; }
.fire-hint .uic { flex: none; opacity: .85; }
.login-min-stage { flex: 1 1 auto; width: 100%; display: flex; align-items: center; justify-content: center; padding: 24px 0; min-height: 0; }
.login-min-safe { height: 34px; flex: none; }
.login-card--min { width: 100%; max-width: 358px; padding: 24px; margin: 0 auto; }
.login-min-title { margin: 0 0 18px; font-size: 28px; line-height: 1.18; letter-spacing: -.3px; font-weight: 700; text-align: center; }
.login-card--min .btn-primary { margin-top: 12px; }
.login-card--min .inline-error { margin: 10px 0 0; }
.login-min .homebar { position: absolute; left: 50%; bottom: 8px; transform: translateX(-50%); margin: 0; z-index: 3; }

/* LOADING ESQUELETO */
.skel { height: 104px; border-radius: 22px; border: 1px solid rgba(255,255,255,.06); background: linear-gradient(180deg, #101010, #090909); position: relative; overflow: hidden; padding: 16px; display: flex; gap: 14px; align-items: flex-start; }
.skel .sh { background: rgba(255,255,255,.07); border-radius: 8px; }
.skel .s-tile { width: 52px; height: 52px; border-radius: 16px; flex: none; }
.skel .s-lines { flex: 1; display: flex; flex-direction: column; gap: 9px; padding-top: 3px; }
.skel .s-line1 { width: 46%; height: 14px; }
.skel .s-line2 { width: 70%; height: 10px; opacity: .7; }
.skel .s-line3 { width: 34%; height: 16px; border-radius: 999px; opacity: .7; }
.skel .s-load { margin-left: auto; width: 52px; height: 32px; border-radius: 16px; opacity: .6; }
.load-note { display: flex; align-items: center; justify-content: center; gap: 8px; margin-top: 18px; font-size: 12.5px; color: var(--ter); }
.spinner { width: 15px; height: 15px; border-radius: 50%; border: 1.7px solid rgba(255,255,255,.2); border-top-color: #fff; display: inline-block; }

/* LAUNCH */
.launch { position: relative; z-index: 2; height: 100%; display: flex; flex-direction: column; align-items: center; }
.launch-mark { margin-top: 216px; width: 112px; height: 112px; filter: drop-shadow(0 0 26px rgba(255,255,255,.28)); }
.launch-brand { margin-top: 30px; font-size: 24px; font-weight: 700; letter-spacing: 5.2px; text-shadow: 0 0 34px rgba(255,255,255,.35); }
.launch-sub { margin-top: 10px; font-family: var(--mono); font-size: 9px; letter-spacing: 2.6px; color: rgba(255,255,255,.44); text-transform: uppercase; }
.launch-load { position: absolute; left: 0; right: 0; bottom: 62px; display: flex; align-items: center; justify-content: center; gap: 8px; font-size: 12px; color: var(--ter); letter-spacing: .2px; }
.launch .homebar { position: absolute; bottom: 8px; left: 50%; transform: translateX(-50%); margin: 0; }
.launch-orb { left: 50%; top: 150px; width: 520px; height: 520px; margin-left: -260px; }
.launch-orb.b { width: 660px; height: 660px; margin-left: -330px; top: 80px; }

/* dispositivo de maquete */
.stage .tag { font-family: var(--mono); font-size: 11px; color: #777; text-align: center; margin-top: 8px; }
"""

STATUSBAR = """
<div class="statusbar" aria-hidden="true">
  <span>9:41</span>
  <span class="sb-r">
    <svg width="17" height="11" viewBox="0 0 17 11" fill="#fff"><rect x="0" y="7" width="3" height="4" rx=".8"/><rect x="4.6" y="5" width="3" height="6" rx=".8"/><rect x="9.2" y="2.6" width="3" height="8.4" rx=".8"/><rect x="13.8" y="0" width="3" height="11" rx=".8"/></svg>
    <svg width="16" height="11" viewBox="0 0 16 11" fill="none" stroke="#fff" stroke-width="1.5" stroke-linecap="round"><path d="M1.3 4.2a9.7 9.7 0 0 1 13.4 0"/><path d="M3.8 6.8a6.2 6.2 0 0 1 8.4 0"/><path d="M6.2 9.2a2.7 2.7 0 0 1 3.6 0"/><circle cx="8" cy="10" r=".8" fill="#fff" stroke="none"/></svg>
    <svg width="26" height="12" viewBox="0 0 26 12" fill="none"><rect x=".7" y=".7" width="21" height="10.6" rx="3.2" stroke="#fff" stroke-opacity=".5" stroke-width="1.1"/><rect x="2.3" y="2.3" width="17.8" height="7.4" rx="1.8" fill="#fff"/><path d="M23.4 4v4a2.2 2.2 0 0 0 0-4Z" fill="#fff" fill-opacity=".6"/></svg>
  </span>
</div>
"""


def orbits(kind: str) -> str:
    if kind == "login":
        return '<div class="orbits"><span class="orbit login-orb"></span><span class="orbit b login-orb b"></span></div>'
    if kind == "launch":
        return '<div class="orbits"><span class="orbit launch-orb"></span><span class="orbit b launch-orb b"></span></div>'
    if kind == "home":
        return '<div class="orbits"><span class="orbit" style="width:520px;height:520px;right:-220px;top:-150px"></span><span class="orbit b" style="width:660px;height:660px;right:-290px;top:-220px"></span></div>'
    if kind == "account":
        return '<div class="orbits"><span class="orbit" style="width:480px;height:480px;left:-240px;bottom:-80px"></span><span class="orbit b" style="width:620px;height:620px;left:-310px;bottom:-150px"></span></div>'
    return ""


def topbar(active_pill: str = "ATIVA", show_refresh: bool = True) -> str:
    refresh = f'<span class="icon-btn" role="button" aria-label="Atualizar">{uic("refresh", 18)}</span>' if show_refresh else ""
    return f'<header class="topbar"><div class="brand">EXTERNAL IOS</div><div class="top-actions"><span class="pill"><span class="dot"></span>{active_pill}</span>{refresh}</div></header>'


def tabbar(active: str = "home") -> str:
    h = "active" if active == "home" else ""
    a = "active" if active == "account" else ""
    b = "active" if active == "bypass" else ""
    return (
        '<nav class="tabbar" aria-label="Navegação principal">'
        f'<span class="tab {h}">{uic("home", 19)}<span>Início</span></span>'
        f'<span class="tab {b}">{uic("clock", 19)}<span>BYPASS</span></span>'
        f'<span class="tab {a}">{uic("user", 19)}<span>Conta</span></span>'
        "</nav>"
    )


def homebar() -> str:
    return '<div class="homebar" aria-hidden="true"></div>'


# ---------------------------------------------------------------------------
# Início
# ---------------------------------------------------------------------------
def fn_card(fid, name, desc, state, busy_id=None) -> str:
    if busy_id and fid == busy_id:
        cls = "fn busy"
        badge = f'<span class="badge badge--busy"><span class="spinner" style="width:11px;height:11px;border-width:1.4px"></span>ATIVANDO…</span>'
        toggle = '<div class="toggle-hit" role="switch" aria-checked="false" aria-disabled="true" aria-label="Ativando HS ALTO + ANTENA"><span class="toggle"></span></div>'
        return (
            f'<article class="fn {cls}" data-fn-id="{fid}">'
            f'<div class="fn-tile">{fn_icon(fid)}</div>'
            f'<div class="fn-body"><div class="fn-name">{name}</div><p class="fn-desc">{desc}</p>'
            f'<div class="fn-state">{badge}</div></div>{toggle}</article>'
        )

    if state == "active":
        cls, badge, note = "fn active", '<span class="badge badge--active"><span class="bdot"></span>ATIVA</span>', '<span class="fn-note">Injetada</span>'
        toggle = f'<div class="toggle-hit" role="switch" aria-checked="true" aria-label="Desativar {name}"><span class="toggle"></span></div>'
    elif state == "available":
        cls, badge, note = "fn", '<span class="badge"><span class="bdot"></span>DISPONÍVEL</span>', ""
        toggle = f'<div class="toggle-hit" role="switch" aria-checked="false" aria-label="Ativar {name}"><span class="toggle"></span></div>'
    elif state == "locked:maintenance":
        cls, badge, note = "fn locked", f'<span class="badge badge--locked">{uic("lock", 11, 2)} EM MANUTENÇÃO</span>', ""
        toggle = f'<div class="toggle-hit" role="switch" aria-checked="false" aria-disabled="true" aria-label="{name}, em manutenção"><span class="toggle"></span></div>'
    else:  # locked:await
        cls, badge, note = "fn locked", f'<span class="badge badge--locked">{uic("lock", 11, 2)} AGUARDANDO PUBLICAÇÃO</span>', ""
        toggle = f'<div class="toggle-hit" role="switch" aria-checked="false" aria-disabled="true" aria-label="{name}, aguardando publicação"><span class="toggle"></span></div>'

    return (
        f'<article class="{cls}" data-fn-id="{fid}">'
        f'<div class="fn-tile">{fn_icon(fid)}</div>'
        f'<div class="fn-body"><div class="fn-name">{name}</div><p class="fn-desc">{desc}</p>'
        f'<div class="fn-state">{badge}{note}</div></div>{toggle}</article>'
    )


def access_strip(kind: str = "ready") -> str:
    if kind == "preparing":
        return (
            '<div class="access"><span class="a-ico"><span class="spinner"></span></span>'
            '<div class="a-body"><div class="a-title">Preparando acesso…</div><div class="a-sub">Localizando o container do Free Fire.</div></div></div>'
        )
    if kind == "carrier":
        return (
            f'<div class="access warn"><span class="a-ico">{uic("alert", 16)}</span>'
            '<div class="a-body"><div class="a-title">Acesso necessário</div><div class="a-sub">Escolha uma pasta em “No Meu iPhone” para liberar a rota hotd0g.</div></div>'
            '<span class="a-btn">Escolher pasta</span></div>'
        )
    return (
        f'<div class="access"><span class="a-ico">{uic("shield-check", 16)}</span>'
        '<div class="a-body"><div class="a-title">Acesso pronto</div><div class="a-sub">Container e assetindexer do Free Fire localizados.</div></div>'
        f'<span class="a-tag">{uic("check", 10, 2.4)} PRONTO</span></div>'
    )


def home_body(ipad=False, busy_id=None, access="ready", minimal=False) -> str:
    cards = "\n".join(fn_card(*f, busy_id=busy_id) for f in FUNCTIONS)
    if minimal:
        pagehead = (
            '<div class="pagehead">'
            '<div class="eyebrow">FUNÇÕES EXTERNAS</div>'
            '<h1>Escolha sua função</h1>'
            f'<div class="fire-hint">{uic("info", 12, 1.9)}<span>Feche o Free Fire antes de ativar.</span></div>'
            '</div>'
        )
    else:
        pagehead = (
            '<div class="pagehead">'
            '<div class="eyebrow">FUNÇÕES EXTERNAS</div>'
            '<h1>Escolha sua função</h1>'
            '<p class="lead">Uma função ativa por vez. Feche o Free Fire antes de ativar, trocar ou desativar.</p>'
            '</div>'
        )
    return (
        f'<div class="pad"><div class="inner">'
        f'{topbar()}'
        f'{pagehead}'
        f'{access_strip(access)}'
        f'<div class="fn-list{" all-busy" if busy_id else ""}">{cards}</div>'
        f'<div class="trust">{uic("lock", 12, 1.8)} O arquivo original do Free Fire é preservado e restaurado ao desativar.</div>'
        '</div></div>'
    )


def home_screen(screen: str, ipad=False, busy_id=None, access="ready", seed=11, minimal=False) -> str:
    cls = "device ipad" if ipad else "device"
    if minimal:
        cls += " minimal"
    body = home_body(ipad=ipad, busy_id=busy_id, access=access, minimal=minimal)
    return (
        f'<section class="{cls}" data-screen="{screen}" data-seed="{seed}">'
        f'<canvas class="fx" aria-hidden="true"></canvas>{orbits("home")}'
        '<div class="content">' + STATUSBAR + body +
        '<div class="grow"></div>' + tabbar("home") + homebar() +
        '</div></section>'
    )


# ---------------------------------------------------------------------------
# Login
# ---------------------------------------------------------------------------
def login_screen(screen: str, ipad=False, mode: str = "idle", seed=5) -> str:
    """mode: idle | error | loading"""
    cls = "device ipad" if ipad else "device"
    value_html = '<span class="placeholder">XXXX-XXXX-XXXX</span>'
    field_cls = "field"
    error_html = ""
    btn_cls = "btn-primary"
    btn_inner = f"Entrar {uic('arrow-right', 18)}"
    secure = f'<p class="secure">{uic("lock", 12, 1.8)} Conexão protegida · sua key fica no Keychain</p>'
    if mode == "error":
        value_html = '<span class="value">ABCD-EFGH-IJKL</span>'
        field_cls = "field error"
        error_html = (
            f'<div class="inline-error">{uic("alert", 14, 1.8)}<span>Key inválida. Confira os 12 caracteres e tente novamente.</span></div>'
        )
    elif mode == "loading":
        value_html = '<span class="value">ABCD-EFGH-IJKL</span>'
        field_cls = "field focused"
        btn_cls = "btn-primary loading"
        btn_inner = '<span class="spinner-dark"></span> Entrando…'
        secure = ""
    return (
        f'<section class="{cls}{" fixed" if not ipad else ""}" data-screen="{screen}" data-seed="{seed}">'
        f'<canvas class="fx" aria-hidden="true"></canvas>{orbits("login")}'
        f'<div class="content login-content">{STATUSBAR}'
        '<div class="login-brand">EXTERNAL IOS</div>'
        '<div class="login-stage">'
        '<div class="login-card">'
        '<div class="eyebrow">ACESSO LICENCIADO</div>'
        '<h1 class="login-title">Acesse sua licença</h1>'
        '<p class="login-lead">Use a key do PROXY REMOTE para liberar as funções externas no seu dispositivo.</p>'
        '<div class="field-head"><label>KEY DE ACESSO</label><span>12 caracteres</span></div>'
        f'<div class="{field_cls}"><span class="fi">{uic("key", 18)}</span>{value_html}</div>'
        f'{error_html}'
        f'<button class="{btn_cls}" type="button">{btn_inner}</button>'
        f'{secure}'
        '</div>'
        '<p class="login-note">Ainda não tem uma key? <strong>Solicite ao seu revendedor.</strong></p>'
        '</div>'
        '<div class="grow"></div>'
        '<div class="login-footer">EXTERNAL IOS · 1.0.0 (1)</div>'
        f'{homebar()}</div></section>'
    )


def login_minimal_screen(screen: str, mode: str = "idle", seed=5) -> str:
    """Login minimalista (task-34): wordmark + heading + campo + botão; card centrado."""
    value_html = '<span class="placeholder">XXXX-XXXX-XXXX</span>'
    field_cls = "field"
    error_html = ""
    btn_cls = "btn-primary"
    btn_inner = f"Entrar {uic('arrow-right', 18)}"
    if mode == "error":
        value_html = '<span class="value">ABCD-EFGH-IJKL</span>'
        field_cls = "field error"
        error_html = (
            f'<div class="inline-error">{uic("alert", 14, 1.8)}<span>Key inválida. Confira os 12 caracteres e tente novamente.</span></div>'
        )
    elif mode == "loading":
        value_html = '<span class="value">ABCD-EFGH-IJKL</span>'
        field_cls = "field focused"
        btn_cls = "btn-primary loading"
        btn_inner = '<span class="spinner-dark"></span> Entrando…'
    return (
        f'<section class="device fixed login-min" data-screen="{screen}" data-seed="{seed}">'
        f'<canvas class="fx" aria-hidden="true"></canvas>{orbits("login")}'
        f'<div class="content login-content">{STATUSBAR}'
        '<div class="login-brand">EXTERNAL IOS</div>'
        '<div class="login-min-stage">'
        '<div class="login-card login-card--min">'
        '<h1 class="login-min-title">Entre com sua key</h1>'
        f'<div class="{field_cls}"><span class="fi">{uic("key", 18)}</span>{value_html}</div>'
        f'{error_html}'
        f'<button class="{btn_cls}" type="button">{btn_inner}</button>'
        '</div></div>'
        '<div class="login-min-safe"></div>'
        f'{homebar()}</div></section>'
    )


# ---------------------------------------------------------------------------
# Conta
# ---------------------------------------------------------------------------
def lic_panel() -> str:
    return (
        '<div class="panel">'
        '<div class="sec-head"><span class="eyebrow">LICENÇA</span><span class="badge badge--active"><span class="bdot"></span>ATIVA</span></div>'
        '<div class="key-row"><span class="key">ABCD-EFGH-IJKL</span><span class="icon-btn sm" role="button" aria-label="Copiar key">' + uic("copy", 17) + '</span></div>'
        '<div class="key-sub">Sua key do PROXY REMOTE · toque para copiar</div>'
        '<div class="divider"></div>'
        '<div class="lic-main"><div><div class="stat">6 dias restantes</div><div class="lic-sub">Plano de 7 dias</div></div>'
        '<div class="lic-exp"><div class="lbl">Válida até</div><div class="val">25/12/2026</div><div class="val2">14:32</div></div></div>'
        '<div class="progress" role="progressbar" aria-label="Tempo restante do plano" aria-valuemin="0" aria-valuemax="100" aria-valuenow="97"><span></span></div>'
        '<div class="lic-meta"><span>Ativada em 18/12/2026 · 14:32</span><span>97% restante</span></div>'
        '</div>'
    )


def active_panel() -> str:
    return (
        '<div class="panel">'
        '<div class="sec-head"><span class="eyebrow">FUNÇÃO ATIVA</span><span class="sec-ico">' + uic("spark", 15) + '</span></div>'
        '<div class="fn-mini"><div class="fn-tile">' + fn_icon("ext_hs_alto", 24) + '</div>'
        '<div class="fn-mini-body"><div class="fn-mini-name">HS ALTO</div><div class="fn-mini-sub">Injetada · asset v1.0.0-mock</div></div>'
        '<span class="mini-btn">Trocar ' + uic("chevron-right", 12, 2) + '</span></div>'
        '</div>'
    )


def device_panel() -> str:
    return (
        '<div class="panel">'
        '<div class="sec-head"><span class="eyebrow">DISPOSITIVO</span><span class="sec-ico">' + uic("iphone", 16) + '</span></div>'
        '<div class="grid2">'
        '<div class="kv"><div class="k">Modelo</div><div class="v">iPhone 14 Pro</div></div>'
        '<div class="kv"><div class="k">Identificador</div><div class="v mono">iPhone15,2</div></div>'
        '<div class="kv"><div class="k">iOS</div><div class="v">17.3.1 <span class="sub">build 21D61</span></div></div>'
        '<div class="kv"><div class="k">Aplicativo</div><div class="v">1.0.0 <span class="sub">build 1</span></div></div>'
        '</div>'
        '</div>'
    )


def compat_panel() -> str:
    return (
        '<div class="panel">'
        '<div class="sec-head"><span class="eyebrow">COMPATIBILIDADE</span><span class="badge badge--ok">' + uic("check", 10, 2.4) + ' COMPATÍVEL</span></div>'
        '<div class="compat-lead"><span class="ci">' + uic("shield-check", 18) + '</span>'
        '<div class="ct"><b>Ambiente compatível</b><span>Rota de acesso detectada e ativa neste dispositivo.</span></div></div>'
        '<div class="kv-rows">'
        '<div class="kv-row"><span class="k">Rota de acesso</span><span class="v">Worse Query<span class="mono">worse_query</span></span></div>'
        '<div class="kv-row"><span class="k">iOS mínimo</span><span class="v">15.0</span></div>'
        '<div class="kv-row"><span class="k">Jogo</span><span class="v">Free Fire<span class="mono">com.dts.freefireth</span></span></div>'
        '<div class="kv-row"><span class="k">Alvo</span><span class="v">assetindexer<span class="mono">avatar/assetindexer</span></span></div>'
        '</div>'
        '<div class="compat-foot">worse_query · iOS 17.3.1 · pronto</div>'
        '</div>'
    )


def logout_btn() -> str:
    return f'<div class="btn-ghost" role="button" aria-label="Sair da conta">{uic("power", 18)} Sair</div>'


def account_foot() -> str:
    return (
        '<div class="acct-foot"><p>EXTERNAL IOS 1.0.0 (1) · Motor WQ Files · GPL-3.0</p>'
        f'<p class="sec">{uic("lock", 11, 1.8)} Token e key protegidos no Keychain</p></div>'
    )


def account_body(ipad=False) -> str:
    if ipad:
        inner = (
            '<div class="account-grid">'
            '<div class="account-col">' + lic_panel() + active_panel() + logout_btn() + '</div>'
            '<div class="account-col">' + device_panel() + compat_panel() + account_foot() + '</div>'
            '</div>'
        )
    else:
        inner = (
            '<div class="acct-stack">' + lic_panel() + active_panel() + device_panel() + compat_panel() + logout_btn() + account_foot() + '</div>'
        )
    return (
        f'<div class="pad"><div class="inner">{topbar()}'
        '<div class="pagehead"><div class="eyebrow">CONTA</div><h1>Conta</h1>'
        '<p class="lead">Licença, dispositivo e rota de acesso em um só lugar.</p></div>'
        f'<div style="height:16px"></div>{inner}</div></div>'
    )


def account_screen(screen: str, ipad=False, seed=17) -> str:
    cls = "device ipad" if ipad else "device"
    return (
        f'<section class="{cls}" data-screen="{screen}" data-seed="{seed}">'
        f'<canvas class="fx" aria-hidden="true"></canvas>{orbits("account")}'
        '<div class="content">' + STATUSBAR + account_body(ipad=ipad) +
        '<div class="grow"></div>' + tabbar("account") + homebar() +
        '</div></section>'
    )


# ---------------------------------------------------------------------------
# Modais
# ---------------------------------------------------------------------------
def modal_screen(screen: str, kind: str, seed=41) -> str:
    """kind: injected | deactivated"""
    if kind == "injected":
        icon = uic("check", 30, 2.2)
        title = "<span>INJETADO</span><span>COM SUCESSO</span>"
        # task-38: no status chip and no "verificado" in the body; body → FECHAR = 26.
        body = "HS ALTO foi injetado no Free Fire. Abra o jogo para aplicar."
        chip = ""
    else:
        icon = '<svg width="30" height="30" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M4.2 12a7.8 7.8 0 1 0 2.3-5.5"/><path d="M4 4.2v4.2h4.2"/></svg>'
        title = "<span>DESATIVADO</span><span>COM SUCESSO</span>"
        body = "O arquivo original foi restaurado. O Free Fire voltou ao estado normal."
        chip = f'{uic("shield-check", 12, 1.9)} ORIGINAL RESTAURADO'

    # fundo: Início compacto (primeiros cards) recortado na viewport
    cards = "\n".join(fn_card(*f) for f in FUNCTIONS[:4])
    scene = (
        '<div class="scene" aria-hidden="true">'
        f'<canvas class="fx"></canvas>{orbits("home")}'
        '<div class="content">' + STATUSBAR +
        '<div class="pad"><div class="inner">' + topbar() +
        '<div class="pagehead"><div class="eyebrow">FUNÇÕES EXTERNAS</div><h1>Escolha sua função</h1>'
        f'<div class="fire-hint">{uic("info", 12, 1.9)}<span>Feche o Free Fire antes de ativar.</span></div></div>'
        + access_strip("ready") +
        f'<div class="fn-list">{cards}</div></div></div>'
        + tabbar("home") + homebar() +
        '</div></div>'
    )
    modal = (
        '<div class="modal-wrap">'
        f'<div class="modal{" modal--nochip" if not chip else ""}" role="dialog" aria-modal="true" aria-labelledby="m-title-{kind}">'
        f'<span class="modal-x" role="button" aria-label="Fechar">{uic("xmark", 15)}</span>'
        f'<div class="medal">{icon}</div>'
        '<div class="modal-eyebrow">EXTERNAL IOS</div>'
        f'<h2 class="modal-title" id="m-title-{kind}">{title}</h2>'
        f'<p class="modal-body">{body}</p>'
        + (f'<div class="modal-chip">{chip}</div>' if chip else '') +
        '<div class="modal-btn" role="button">FECHAR</div>'
        '</div></div>'
    )
    return (
        f'<section class="device fixed" data-screen="{screen}" data-seed="{seed}">'
        f'{scene}<div class="overlay"></div>{modal}</section>'
    )


# ---------------------------------------------------------------------------
# task-44: overlay custom de ativação do acesso (substitui o alerta de risco)
# ---------------------------------------------------------------------------
def access_modal_screen(screen: str, state: str, seed=51) -> str:
    """state: intro | activating | success | failure"""
    cards = "\n".join(fn_card(*f) for f in FUNCTIONS[:4])
    scene = (
        '<div class="scene" aria-hidden="true">'
        f'<canvas class="fx"></canvas>{orbits("home")}'
        '<div class="content">' + STATUSBAR +
        '<div class="pad"><div class="inner">' + topbar() +
        '<div class="pagehead"><div class="eyebrow">FUNÇÕES EXTERNAS</div><h1>Escolha sua função</h1>'
        f'<div class="fire-hint">{uic("info", 12, 1.9)}<span>Feche o Free Fire antes de ativar.</span></div></div>'
        + access_strip("ready") +
        f'<div class="fn-list">{cards}</div></div></div>'
        + tabbar("home") + homebar() +
        '</div></div>'
    )
    if state == "intro":
        icon = uic("power", 30, 2.0)
        title = "<span>LIBERAR ACESSO</span>"
        body = "Libere o acesso ao Free Fire para usar as funções."
        buttons = ('<div class="modal-btn" role="button">Ativar acesso</div>'
                   '<div class="access-secondary" role="button">Agora não</div>')
        show_x = True
    elif state == "activating":
        icon = '<span class="ring-spin" role="progressbar" aria-label="Ativando acesso"></span>'
        title = "<span>ATIVANDO ACESSO</span>"
        body = "Isso pode levar alguns segundos. Mantenha o Free Fire fechado e não feche o app."
        buttons = ""
        show_x = False
    elif state == "success":
        icon = uic("check", 30, 2.2)
        title = "<span>ACESSO ATIVADO</span>"
        body = "Tudo pronto. O acesso ao Free Fire está liberado."
        buttons = '<div class="modal-btn" role="button">Continuar</div>'
        show_x = True
    else:  # failure
        icon = uic("alert", 26, 2.0)
        title = "<span>NÃO FOI POSSÍVEL</span><span>ATIVAR</span>"
        body = "Vamos usar o acesso alternativo. Você pode tentar de novo na próxima abertura do app."
        buttons = '<div class="modal-btn" role="button">Continuar</div>'
        show_x = True
    modal = (
        '<div class="modal-wrap">'
        f'<div class="modal access-modal access-modal--{state}" role="dialog" aria-modal="true" aria-labelledby="a-title-{state}">'
        + (f'<span class="modal-x" role="button" aria-label="Fechar"><span>{uic("xmark", 15)}</span></span>' if show_x else '') +
        f'<div class="medal">{icon}</div>'
        '<div class="modal-eyebrow">EXTERNAL IOS</div>'
        f'<h2 class="modal-title" id="a-title-{state}">{title}</h2>'
        f'<p class="modal-body">{body}</p>'
        f'{buttons}'
        '</div></div>'
    )
    return (
        f'<section class="device fixed" data-screen="{screen}" data-seed="{seed}">'
        f'{scene}<div class="overlay"></div>{modal}</section>'
    )


# ---------------------------------------------------------------------------
# task-47: aba BYPASS (histórico de login)
# ---------------------------------------------------------------------------
def bypass_screen(screen: str, vpn: str = "desconectada", service: str = "ativo", ipad: bool = False, seed=31) -> str:
    """task-49 BYPASS v2: vpn = desconectada|conectando|conectada|desconectando; service = ativo|preparo|indisponivel."""
    cls = "device ipad" if ipad else "device"
    top = (
        '<div class="topbar"><div class="brand">EXTERNAL IOS</div>'
        '<div class="top-actions"><span class="pill"><span class="dot"></span>BYPASS</span>'
        f'<span class="icon-btn">{uic("refresh", 18, 1.9)}</span></div></div>'
    )
    pagehead = (
        '<div class="pagehead"><div class="eyebrow">HISTÓRICO DE LOGIN</div>'
        '<h1>BYPASS HISTÓRICO</h1>'
        '<p class="lead">Atrase a hora do histórico de login no Free Fire e escolha por quantas horas.</p></div>'
    )
    if vpn == "conectando":
        vpn_strip = (
            '<div class="access byp-status">'
            '<span class="a-ico"><span class="spinner"></span></span>'
            '<div class="a-body"><div class="a-title">Conectando VPN…</div>'
            '<div class="a-sub">Aguardando o iPhone concluir a conexão.</div></div>'
            '<span class="badge badge--busy"><span class="spinner" style="width:10px;height:10px;border-width:1.4px"></span>CONECTANDO</span></div>'
        )
    elif vpn == "conectada":
        vpn_strip = (
            '<div class="access byp-status">'
            f'<span class="a-ico">{uic("shield-check", 16)}</span>'
            '<div class="a-body"><div class="a-title">VPN conectada</div>'
            '<div class="a-sub">A VPN do BYPASS está ligada. Histórico atrasado em 2 h.</div></div>'
            '<span class="badge badge--active"><span class="bdot"></span>CONECTADA</span></div>'
        )
    elif vpn == "desconectando":
        vpn_strip = (
            '<div class="access byp-status">'
            '<span class="a-ico"><span class="spinner"></span></span>'
            '<div class="a-body"><div class="a-title">Desconectando VPN…</div>'
            '<div class="a-sub">Aguardando o iPhone encerrar a conexão.</div></div>'
            '<span class="badge badge--busy"><span class="spinner" style="width:10px;height:10px;border-width:1.4px"></span>DESCONECTANDO</span></div>'
        )
    else:
        vpn_strip = (
            '<div class="access byp-status">'
            f'<span class="a-ico">{uic("power", 16)}</span>'
            '<div class="a-body"><div class="a-title">VPN desconectada</div>'
            '<div class="a-sub">Toque em Conectar para ligar a VPN do BYPASS.</div></div>'
            '<span class="badge">DESCONECTADA</span></div>'
        )

    if service == "preparo":
        svc_badge = '<span class="badge badge--locked">EM PREPARAÇÃO</span>'
        svc_desc = "O serviço novo ainda não está disponível."
    elif service == "indisponivel":
        svc_badge = '<span class="badge">INDISPONÍVEL</span>'
        svc_desc = "Não foi possível falar com o serviço. Toque em atualizar para tentar de novo."
    else:
        svc_badge = '<span class="badge">ATIVO</span>'
        svc_desc = "Serviço disponível. O atraso é aplicado enquanto a VPN estiver conectada."
    service_panel = (
        '<div class="panel byp-panel">'
        '<div class="sec-head"><span class="eyebrow">SERVIÇO</span>' + svc_badge + '</div>'
        f'<div class="byp-svc-desc">{svc_desc}</div></div>'
    )

    disabled = (service == "preparo")
    hours = (
        '<div class="panel byp-panel">'
        '<div class="sec-head"><span class="eyebrow">HORAS DE ATRASO</span>'
        f'<span class="sec-ico">{uic("clock", 16)}</span></div>'
        '<div class="byp-stepper">'
        '<span class="byp-stepbtn" role="button" aria-label="Diminuir horas">−</span>'
        '<span class="byp-val">2<span>h</span></span>'
        '<span class="byp-stepbtn" role="button" aria-label="Aumentar horas">+</span>'
        '</div>'
        '<div class="byp-steperfoot"><span>Entre 1 e 48 horas · padrão 2 h</span>'
        + (f'<span class="byp-save">Salvo neste aparelho</span></div>' if service == "preparo"
           else f'<span class="byp-save">{uic("check", 10, 2.2)} Salvo</span></div>') +
        '</div>'
    )

    if vpn == "conectando":
        main_btn = '<div class="byp-btn byp-btn--loading" role="button"><span class="spinner" style="width:15px;height:15px"></span> Conectando…</div>'
    elif vpn == "desconectando":
        main_btn = '<div class="byp-btn byp-btn--loading" role="button"><span class="spinner" style="width:15px;height:15px"></span> Desconectando…</div>'
    elif vpn == "conectada":
        main_btn = f'<div class="byp-btn byp-btn--danger" role="button">{uic("power", 16)} Desconectar</div>'
    else:
        main_btn = f'<div class="byp-btn byp-btn--primary{(" disabled" if disabled else "")}" role="button">{uic("power", 16)} Conectar</div>'

    conn = (
        '<div class="panel byp-panel">'
        '<div class="sec-head"><span class="eyebrow">COMO ATIVAR</span><span class="badge">2 PASSOS</span></div>'
        '<div class="byp-step"><span class="byp-step-num">1</span><div>'
        '<div class="byp-step-t">Baixar certificado</div>'
        '<div class="byp-step-s">Um único perfil com as duas CAs raiz do BYPASS.</div></div></div>'
        f'<div class="byp-note">{uic("info", 13)}<span>Depois de instalar, ative a confiança total para as duas CAs em '
        '<b>Ajustes → Geral → Sobre → Configurações de Confiança de Certificados</b>.</span></div>'
        f'<div class="byp-btn byp-btn--secondary{(" disabled" if disabled else "")}" role="button">{uic("shield-check", 16)} Baixar certificado</div>'
        '<div class="byp-sep"></div>'
        '<div class="byp-step"><span class="byp-step-num">2</span><div>'
        '<div class="byp-step-t">Conectar VPN</div>'
        '<div class="byp-step-s">O app cria e liga a VPN IKEv2 sozinho. Não é preciso instalar perfil de VPN no Safari.</div></div></div>'
        f'<div class="byp-note">{uic("lock", 12)}<span>A VPN é criada e ligada pelo app — o certificado é um perfil separado.</span></div>'
        + main_btn +
        '</div>'
    )
    helprow = f'<div class="byp-help" role="button">{uic("info", 14)} Ajuda</div>'
    trust = f'<div class="trust">{uic("lock", 12, 1.8)} O ajuste vale apenas para o histórico de login do Free Fire.</div>'
    body = (
        '<div class="pad"><div class="inner">' + top + pagehead + vpn_strip + service_panel + hours + conn + helprow + trust
        + '</div></div>'
    )
    return (
        f'<section class="{cls}" data-screen="{screen}" data-seed="{seed}">'
        f'<canvas class="fx" aria-hidden="true"></canvas>{orbits("home")}'
        '<div class="content">' + STATUSBAR + body +
        '<div class="grow"></div>' + tabbar("bypass") + homebar() +
        '</div></section>'
    )


# ---------------------------------------------------------------------------
# Launch
# ---------------------------------------------------------------------------
def launch_screen(screen: str = "launch", seed=3) -> str:
    return (
        f'<section class="device fixed" data-screen="{screen}" data-seed="{seed}">'
        f'<canvas class="fx" aria-hidden="true"></canvas>{orbits("launch")}'
        f'<div class="content">{STATUSBAR}'
        '<div class="launch">'
        '<img class="launch-mark" src="../Launch/EXLaunchMark.svg" alt="">'
        '<div class="launch-brand">EXTERNAL IOS</div>'
        '<div class="launch-sub">ACESSO LICENCIADO</div>'
        '<div class="launch-load"><span class="spinner"></span> Verificando acesso…</div>'
        f'{homebar()}</div></div></section>'
    )


# ---------------------------------------------------------------------------
# Loading skeleton (Início)
# ---------------------------------------------------------------------------
def home_loading_screen(screen: str = "home-loading", seed=13) -> str:
    skels = "".join(
        '<div class="skel"><span class="sh s-tile"></span><div class="s-lines"><span class="sh s-line1"></span><span class="sh s-line2"></span><span class="sh s-line3"></span></div><span class="sh s-load"></span></div>'
        for _ in range(4)
    )
    return (
        f'<section class="device fixed" data-screen="{screen}" data-seed="{seed}">'
        f'<canvas class="fx" aria-hidden="true"></canvas>{orbits("home")}'
        '<div class="content">' + STATUSBAR +
        '<div class="pad"><div class="inner">' + topbar("ATIVA") +
        '<div class="pagehead"><div class="eyebrow">FUNÇÕES EXTERNAS</div><h1>Escolha sua função</h1>'
        '<p class="lead">Uma função ativa por vez. Feche o Free Fire antes de ativar, trocar ou desativar.</p></div>'
        f'<div class="fn-list">{skels}</div>'
        '<div class="load-note"><span class="spinner"></span> Carregando funções…</div>'
        '</div></div><div class="grow"></div>' + tabbar("home") + homebar() +
        '</div></section>'
    )


# ---------------------------------------------------------------------------
# JS partículas
# ---------------------------------------------------------------------------
JS = r"""
(function () {
  function mulberry32(a) { return function () { a |= 0; a = a + 0x6D2B79F5 | 0; var t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }
  var reduce = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  function setup(dev) {
    var canvas = dev.querySelector('canvas.fx'); if (!canvas) return;
    var w = dev.clientWidth, h = dev.clientHeight; if (w < 2 || h < 2) return;
    var dpr = window.devicePixelRatio || 1;
    canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr);
    var ctx = canvas.getContext('2d'); ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    var seed = parseInt(dev.getAttribute('data-seed') || '7', 10) || 7;
    var rnd = mulberry32(seed * 7919 + 17);
    var area = w * h;
    var dustN = Math.max(26, Math.min(84, Math.round(area / 9000)));
    var bokehN = Math.max(5, Math.min(16, Math.round(area / 38000)));
    var dust = [], bokeh = [], i;
    for (i = 0; i < dustN; i++) dust.push({ x: rnd() * w, y: rnd() * h, r: 0.6 + Math.pow(rnd(), 1.6) * 1.6, a: 0.18 + rnd() * 0.47, vy: 5 + rnd() * 9, vx: (rnd() - 0.5) * 2.2, ph: rnd() * 6.28, tw: 0.5 + rnd() * 1.3, sw: 2 + rnd() * 5 });
    for (i = 0; i < bokehN; i++) bokeh.push({ x: rnd() * w, y: rnd() * h, r: 3 + rnd() * 4, a: 0.08 + rnd() * 0.14, vy: 2 + rnd() * 5, vx: (rnd() - 0.5) * 1.4, ph: rnd() * 6.28, tw: 0.3 + rnd() * 0.8 });
    var links = [];
    for (var a = 0; a < dust.length; a++) for (var b = a + 1; b < dust.length; b++) {
      var dx = dust[a].x - dust[b].x, dy = dust[a].y - dust[b].y, d = Math.sqrt(dx * dx + dy * dy);
      if (d > 40 && d < 92 && dust[a].r < 2.3 && dust[b].r < 2.3) links.push([a, b, d]);
    }
    links.sort(function (p, q) { return p[2] - q[2]; });
    var used = {}, chosen = [], maxLinks = Math.min(14, Math.round(area / 42000) + 4);
    for (var k = 0; k < links.length && chosen.length < maxLinks; k++) {
      var l = links[k];
      if ((used[l[0]] || 0) >= 2 || (used[l[1]] || 0) >= 2) continue;
      used[l[0]] = (used[l[0]] || 0) + 1; used[l[1]] = (used[l[1]] || 0) + 1; chosen.push(l);
    }
    var t0 = performance.now();
    function draw(now) {
      var t = (now - t0) / 1000;
      ctx.clearRect(0, 0, w, h); ctx.lineCap = 'round';
      for (var c = 0; c < chosen.length; c++) {
        var ll = chosen[c], p = dust[ll[0]], q = dust[ll[1]];
        var tw = 0.78 + 0.22 * Math.sin(t * p.tw + p.ph);
        var aa = 0.105 * (1 - ll[2] / 104) * tw;
        if (aa <= 0.004) continue;
        ctx.strokeStyle = 'rgba(255,255,255,' + aa.toFixed(3) + ')'; ctx.lineWidth = 0.7;
        ctx.beginPath(); ctx.moveTo(p.x, p.y); ctx.lineTo(q.x, q.y); ctx.stroke();
      }
      for (var d = 0; d < bokeh.length; d++) {
        var o = bokeh[d], tw2 = 0.78 + 0.22 * Math.sin(t * o.tw + o.ph);
        var g = ctx.createRadialGradient(o.x, o.y, 0, o.x, o.y, o.r * 3.2);
        g.addColorStop(0, 'rgba(255,255,255,' + (o.a * tw2).toFixed(3) + ')');
        g.addColorStop(0.45, 'rgba(255,255,255,' + (o.a * tw2 * 0.45).toFixed(3) + ')');
        g.addColorStop(1, 'rgba(255,255,255,0)');
        ctx.fillStyle = g; ctx.beginPath(); ctx.arc(o.x, o.y, o.r * 3.2, 0, 6.2832); ctx.fill();
      }
      for (var i2 = 0; i2 < dust.length; i2++) {
        var p2 = dust[i2], tw3 = 0.72 + 0.28 * Math.sin(t * p2.tw + p2.ph);
        ctx.fillStyle = 'rgba(255,255,255,' + (p2.a * tw3).toFixed(3) + ')';
        ctx.beginPath(); ctx.arc(p2.x + Math.sin(t * 0.35 + p2.ph * 0.6) * p2.sw * 0.35, p2.y, p2.r, 0, 6.2832); ctx.fill();
      }
    }
    if (reduce) { draw(t0); return; }
    var last = 0;
    function step(now) {
      var dt = Math.min(0.05, (now - (last || now)) / 1000); last = now;
      for (var i3 = 0; i3 < dust.length; i3++) { var pp = dust[i3]; pp.y -= pp.vy * dt; pp.x += (Math.sin(now / 1000 * 0.3 + pp.ph) * 0.8 + pp.vx) * dt; if (pp.y < -20) { pp.y = h + 18; pp.x = rnd() * w; } if (pp.x < -20) pp.x = w + 18; if (pp.x > w + 20) pp.x = -18; }
      for (var j = 0; j < bokeh.length; j++) { var oo = bokeh[j]; oo.y -= oo.vy * dt; if (oo.y < -30) { oo.y = h + 28; oo.x = rnd() * w; } }
      draw(now); requestAnimationFrame(step);
    }
    requestAnimationFrame(step);
  }
  function all() { document.querySelectorAll('.device').forEach(setup); window.__exReady = true; }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', all); else all();
})();
"""


# ---------------------------------------------------------------------------
# Montagem
# ---------------------------------------------------------------------------
def build_screens():
    screens = [
        ("bypass", bypass_screen("bypass")),
        ("bypass-conectando", bypass_screen("bypass-conectando", vpn="conectando")),
        ("bypass-conectada", bypass_screen("bypass-conectada", vpn="conectada")),
        ("bypass-indisponivel", bypass_screen("bypass-indisponivel", vpn="conectada", service="indisponivel")),
        ("bypass-preparo", bypass_screen("bypass-preparo", service="preparo")),
        ("bypass-ipad", bypass_screen("bypass-ipad", vpn="conectada", ipad=True, seed=33)),
        ("access-intro", access_modal_screen("access-intro", "intro")),
        ("access-activating", access_modal_screen("access-activating", "activating")),
        ("access-success", access_modal_screen("access-success", "success")),
        ("access-failure", access_modal_screen("access-failure", "failure")),
        ("login-minimal", login_minimal_screen("login-minimal")),
        ("login-minimal-error", login_minimal_screen("login-minimal-error", mode="error")),
        ("home-minimal", home_screen("home-minimal", minimal=True, seed=11)),
        ("login", login_screen("login", mode="idle")),
        ("login-error", login_screen("login-error", mode="error")),
        ("login-loading", login_screen("login-loading", mode="loading")),
        ("login-ipad", login_screen("login-ipad", ipad=True)),
        ("home", home_screen("home")),
        ("home-busy", home_screen("home-busy", busy_id="ext_hs_alto_antena")),
        ("home-loading", home_loading_screen()),
        ("home-ipad", home_screen("home-ipad", ipad=True, seed=19)),
        ("modal-injetado", modal_screen("modal-injetado", "injected")),
        ("modal-desativado", modal_screen("modal-desativado", "deactivated")),
        ("conta", account_screen("conta")),
        ("conta-ipad", account_screen("conta-ipad", ipad=True, seed=23)),
        ("launch", launch_screen()),
    ]
    return screens


SCREEN_LABELS = {
    "bypass": "BYPASS v2 — VPN desconectada (serviço ativo)",
    "bypass-conectando": "BYPASS v2 — conectando VPN",
    "bypass-conectada": "BYPASS v2 — VPN conectada (Desconectar vermelho)",
    "bypass-indisponivel": "BYPASS v2 — VPN conectada + serviço indisponível",
    "bypass-preparo": "BYPASS v2 — VPN desconectada + serviço em preparação",
    "bypass-ipad": "BYPASS — iPad",
    "access-intro": "Acesso — LIBERAR ACESSO (intro)",
    "access-activating": "Acesso — ATIVANDO ACESSO",
    "access-success": "Acesso — ACESSO ATIVADO",
    "access-failure": "Acesso — NÃO FOI POSSÍVEL ATIVAR (fallback)",
    "login-minimal": "Login minimalista (task-34) — idle",
    "login-minimal-error": "Login minimalista — erro inline",
    "home-minimal": "Início sem lead + micro-hint (task-34)",
    "login": "Login — idle", "login-error": "Login — erro", "login-loading": "Login — loading",
    "login-ipad": "Login — iPad", "home": "Início — iPhone (scroll completo)", "home-busy": "Início — ativando",
    "home-loading": "Início — carregando", "home-ipad": "Início — iPad", "modal-injetado": "Modal — INJETADO COM SUCESSO",
    "modal-desativado": "Modal — DESATIVADO COM SUCESSO", "conta": "Conta — iPhone", "conta-ipad": "Conta — iPad", "launch": "Launch",
}


def build_html() -> str:
    screens = build_screens()
    parts = []
    for name, html in screens:
        parts.append(f'<div class="mock">{html}<div class="tag">{SCREEN_LABELS.get(name, name)} · {name}</div></div>')
    return (
        '<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
        "<title>EXTERNAL IOS — preview (mockups)</title><style>" + CSS + "</style></head><body>"
        '<div class="stage">' + "\n".join(parts) + "</div><script>" + JS + "</script></body></html>"
    )


def screenshot_all():
    from playwright.sync_api import sync_playwright

    os.makedirs(MOCKUPS, exist_ok=True)
    html_path = os.path.join(HERE, "external-ios-preview.html")
    file_url = "file:///" + html_path.replace("\\", "/")
    mapping = [
        ("bypass", "ex-bypass-iphone.png"),
        ("bypass-conectando", "ex-bypass-conectando-iphone.png"),
        ("bypass-conectada", "ex-bypass-conectada-iphone.png"),
        ("bypass-indisponivel", "ex-bypass-indisponivel-iphone.png"),
        ("bypass-preparo", "ex-bypass-preparo-iphone.png"),
        ("bypass-ipad", "ex-bypass-ipad.png"),
        ("access-intro", "ex-access-liberar-iphone.png"),
        ("access-activating", "ex-access-ativando-iphone.png"),
        ("access-success", "ex-access-ativado-iphone.png"),
        ("access-failure", "ex-access-falha-iphone.png"),
        ("login-minimal", "ex-login-minimal-iphone.png"),
        ("login-minimal-error", "ex-login-minimal-erro-iphone.png"),
        ("home-minimal", "ex-home-minimal-iphone.png"),
        ("login", "ex-login-iphone.png"),
        ("login-error", "ex-login-error-iphone.png"),
        ("login-loading", "ex-login-loading-iphone.png"),
        ("login-ipad", "ex-login-ipad.png"),
        ("home", "ex-home-iphone.png"),
        ("home-busy", "ex-home-busy-iphone.png"),
        ("home-loading", "ex-home-loading-iphone.png"),
        ("home-ipad", "ex-home-ipad.png"),
        ("modal-injetado", "ex-modal-injetado-iphone.png"),
        ("modal-desativado", "ex-modal-desativado-iphone.png"),
        ("conta", "ex-conta-iphone.png"),
        ("conta-ipad", "ex-conta-ipad.png"),
        ("launch", "ex-launch-iphone.png"),
    ]
    with sync_playwright() as p:
        b = p.chromium.launch(channel="chrome", headless=True, args=["--no-sandbox", "--disable-gpu"])
        ctx = b.new_context(viewport={"width": 1400, "height": 1000}, device_scale_factor=2, reduced_motion="reduce")
        pg = ctx.new_page()
        errs = []
        pg.on("pageerror", lambda e: errs.append(str(e)))
        pg.goto(file_url, wait_until="networkidle")
        pg.wait_for_function("window.__exReady === true", timeout=15000)
        pg.wait_for_timeout(700)
        for name, out in mapping:
            el = pg.locator(f'[data-screen="{name}"]')
            el.scroll_into_view_if_needed()
            pg.wait_for_timeout(120)
            el.screenshot(path=os.path.join(MOCKUPS, out))
            print("shot", out)
        if errs:
            print("PAGE ERRORS:", errs[:3])
        b.close()


if __name__ == "__main__":
    html = build_html()
    with open(os.path.join(HERE, "external-ios-preview.html"), "w", encoding="utf-8") as f:
        f.write(html)
    print("wrote external-ios-preview.html", len(html), "bytes")
    if "--html-only" not in sys.argv:
        screenshot_all()
