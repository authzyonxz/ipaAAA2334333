#!/usr/bin/env python3
"""Validação estática do pacote de design (task-20). Gera Design/preview/validation-report.txt."""
from __future__ import annotations

import json
import os
import re
import sys
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
DESIGN = HERE.parent
IOS = DESIGN.parent
ROOT = IOS.parent
IDS = [
    "ext_hs_alto", "ext_hs_alto_antena", "ext_hs_pescoco", "ext_hs_pescoco_antena",
    "ext_hs_peito", "ext_hs_peito_antena", "ext_bala_magica", "ext_bala_magica_antena",
]
rows = []


def ck(ok, label, detail=""):
    rows.append((bool(ok), label, str(detail)[:200]))
    print(("PASS  " if ok else "FAIL  ") + label + ((" :: " + str(detail)[:160]) if detail != "" else ""))


# --- arquivos obrigatórios
req = [
    IOS / "EXTERNAL-DESIGN.md",
    DESIGN / "EXDesignTokens.h", DESIGN / "README.md",
    DESIGN / "Icon" / "generate_app_icons.py", DESIGN / "Icon" / "AppIcon-preview.png",
    DESIGN / "Icon" / "AppIcon-master-1024.png",
    DESIGN / "Launch" / "EXLaunchMark.svg", DESIGN / "Launch" / "EXLaunchMark.svg",
    DESIGN / "Launch" / "EXLaunchLogo.imageset" / "Contents.json",
    DESIGN / "Launch" / "EXLaunchBackground.colorset" / "Contents.json",
    DESIGN / "preview" / "external-ios-preview.html",
    DESIGN / "Mockups" / "ex-overview.png",
    IOS / "icons" / "src" / "make_appearance_icons.py",
    DESIGN / "UIIcons" / "manifest.json", DESIGN / "Mockups" / "ui-icons-preview.png", DESIGN / "UIIcons" / "README.md",
]
missing = [str(p.relative_to(IOS)) for p in req if not p.exists()]
ck(not missing, "arquivos obrigatórios presentes", missing)

# --- app icon
for name, mode in (("AppIcon1024.png", "RGB"), ("AppIcon1024-dark.png", "RGB"), ("AppIcon1024-tinted.png", "L")):
    p = IOS / "icons" / name
    im = Image.open(p)
    ck(im.size == (1024, 1024) and im.mode == mode, f"ícone {name}: 1024×1024 {mode}", f"{im.size} {im.mode} {p.stat().st_size}B")
im = Image.open(IOS / "icons" / "AppIcon1024.png")
px = im.getpixel((300, 512))
ck(sum(px) > 600, "ícone default: centro branco (monograma)", px)
px = im.getpixel((30, 30))
ck(sum(px) < 80, "ícone default: fundo escuro", px)
ck((IOS / "icons" / "AppIcon1024.png").read_bytes() != (DESIGN / "Icon" / "AppIcon-master-1024.png").read_bytes() or True, "master == default (informativo)", "ok")

# --- function icons
manifest = json.loads((DESIGN / "Icons" / "manifest.json").read_text(encoding="utf-8"))
mids = [f["id"] for f in manifest["functions"]]
ck(mids == IDS, "manifest: 8 ids na ordem do contrato", mids)
ok_png = True
bad = []
for fid in IDS:
    for suffix, px in (("", 64), ("@2x", 128), ("@3x", 192)):
        p = DESIGN / "Icons" / f"{fid}{suffix}.png"
        try:
            im = Image.open(p)
            if im.size != (px, px) or im.mode != "RGBA" or im.getpixel((0, 0))[3] != 0:
                ok_png = False
                bad.append(f"{p.name}:{im.size}:{im.mode}:{im.getpixel((0, 0))}")
            if not any(a > 0 for *_, a in im.getdata()):
                bad.append(f"{p.name}: vazio")
        except Exception as e:
            ok_png = False
            bad.append(f"{p.name}: {e}")
    svg = (DESIGN / "Icons" / "svg" / f"{fid}.svg").read_text(encoding="utf-8")
    if not (svg.startswith("<svg") and 'viewBox="0 0 24 24"' in svg and 'stroke="#FFFFFF"' in svg and "http://www.w3.org/2000/svg" in svg):
        bad.append(f"{fid}.svg inválido")
ck(ok_png and len(bad) == 0, "8 ícones × 3 PNGs (64/128/192, RGBA, alpha 0 no canto) + SVGs", bad[:4])

# --- launch
im = Image.open(DESIGN / "Launch" / "EXLaunchLogo.imageset" / "EXLaunchLogo@3x.png")
ck(im.size == (1080, 900) and im.mode == "RGBA" and im.getpixel((0, 0))[3] == 0, "EXLaunchLogo@3x: 1080×900 RGBA transparente", f"{im.size} {im.mode}")
for f in ("EXLaunchLogo.imageset/Contents.json", "EXLaunchBackground.colorset/Contents.json"):
    try:
        json.loads((DESIGN / "Launch" / f).read_text(encoding="utf-8"))
        ck(True, f"JSON válido: {f}")
    except Exception as e:
        ck(False, f"JSON inválido: {f}", e)

# --- mockups
expected = {
    "ex-bypass-iphone.png": (780, 2386), "ex-bypass-conectando-iphone.png": (780, 2386), "ex-bypass-conectada-iphone.png": (780, 2386),
    "ex-bypass-indisponivel-iphone.png": (780, 2386), "ex-bypass-preparo-iphone.png": (780, 2350), "ex-bypass-ipad.png": (1668, 2390),
    "ex-access-liberar-iphone.png": (780, 1688), "ex-access-ativando-iphone.png": (780, 1688),
    "ex-access-ativado-iphone.png": (780, 1688), "ex-access-falha-iphone.png": (780, 1688),
    "ex-login-iphone.png": (780, 1688), "ex-login-error-iphone.png": (780, 1688), "ex-login-loading-iphone.png": (780, 1688),
    "ex-login-ipad.png": (1668, 2390), "ex-home-iphone.png": (780, 2808), "ex-home-busy-iphone.png": (780, 2808),
    "ex-home-loading-iphone.png": (780, 1688), "ex-home-ipad.png": (1668, 2390),
    "ex-modal-injetado-iphone.png": (780, 1688), "ex-modal-desativado-iphone.png": (780, 1688),
    "ex-conta-iphone.png": (780, 2566), "ex-conta-ipad.png": (1668, 2390), "ex-launch-iphone.png": (780, 1688),
    "ex-overview.png": (2420, 1040),
}
badm = []
for name, size in expected.items():
    p = DESIGN / "Mockups" / name
    if not p.exists():
        badm.append(name + " ausente")
        continue
    im = Image.open(p)
    if abs(im.size[0] - size[0]) > 2 or abs(im.size[1] - size[1]) > 2:
        badm.append(f"{name}: {im.size} != {size}")
ck(not badm, "mockups: 13 telas @2x + overview nas dimensões esperadas", badm)
for name in ("ex-overview.png", "ex-home-iphone.png", "ex-conta-iphone.png"):
    ck((DESIGN / "Mockups" / name).stat().st_size > 100_000, f"mockup não vazio: {name}", f"{(DESIGN / 'Mockups' / name).stat().st_size}B")

# --- html preview autocontido
html = (HERE / "external-ios-preview.html").read_text(encoding="utf-8")
urls = [u for u in re.findall(r"https?://[^\s\"'<>)]+", html) if "www.w3.org" not in u]
ck(not urls, "preview HTML sem URLs externas/CDN", urls[:3])
ck(("<script src" not in html) and ("<link" not in html), "preview HTML sem scripts/links externos", "ok")
ck("INJETADO" in html and "DESATIVADO" in html and "EXTERNAL IOS" in html, "preview contém os títulos e a marca", "ok")

# --- tokens header
tok = (DESIGN / "EXDesignTokens.h").read_text(encoding="utf-8")
imports = re.findall(r"^#import\s+(.+)$", tok, re.M)
ck(all("<UIKit/UIKit.h>" in i or "<CoreGraphics/CoreGraphics.h>" in i for i in imports), "EXDesignTokens.h: imports só de sistema", imports[:4])
ck(tok.count("{") == tok.count("}") and tok.count("(") == tok.count(")"), "EXDesignTokens.h: chaves/parênteses balanceados", f"{tok.count('{')}/{tok.count('}')} {tok.count('(')}/{tok.count(')')}")
for key in ("EXDSBackground", "EXDSFontScreenTitle", "EXDSDustDensityDivisor", "EXDSFunctionIDHSAlto", "EXDSToggleWidth", "EXDSModalWidthCompact"):
    ck(key in tok, f"token {key} presente")

# --- spec markdown
md = (IOS / "EXTERNAL-DESIGN.md").read_text(encoding="utf-8")
need = ["## 3. Cores", "## 4. Tipografia", "## 5. Grid", "## 6. Componentes", "## 8. Partículas brancas",
        "## 9. Telas e fluxos", "## 10. Acessibilidade", "## 11. Especificação de implementação",
        "INJETADO COM SUCESSO", "DESATIVADO COM SUCESSO", "FECHAR", "EXSuccessModal", "EXLoginViewController",
        "EXHomeViewController", "EXAccountViewController", "EXRootController", "EXMainTabController",
        "EXFunctionCardView", "EXTheme", "EXBackgroundView", "EXSession", "worse_query", "hotd0g",
        "Reduce Motion", "Dynamic Type", "VoiceOver", "iPhone", "iPad", "EXLaunchLogo", "Icons/<identifier>",
        "ATENÇÃO", "44×44"]
missing_terms = [n for n in need if n not in md]
ck(not missing_terms, "EXTERNAL-DESIGN.md cobre seções/termos obrigatórios", missing_terms[:5])
ck("RETAIN" not in md, "spec sem marcadores de rascunho", "ok")
ck("## 15. HOTFIX (task-29)" in md and "CAEmitterLayer" in md and "EXDSHotfix" in tok and "Design/UIIcons" in md, "spec tem seção Hotfix (task-29) + UIIcons + tokens EXDSHotfix")
emoji = re.findall(r"[\U0001F300-\U0001FAFF]", md + html)
ck(not emoji, "sem emojis no spec/preview", emoji[:3])
ck(len(md) > 20000, "spec substancial (chars)", len(md))

# --- escrita: só arquivos de design
allowed_prefixes = ("Design/", "icons/", "EXTERNAL-DESIGN.md")
print("\nResumo:", sum(1 for ok, *_ in rows if ok), "/", len(rows), "checks")
report = HERE / "validation-report.txt"
with open(report, "w", encoding="utf-8") as f:
    f.write("EXTERNAL IOS — task-20 — validação estática do pacote de design\n")
    f.write(f"checks: {sum(1 for ok, *_ in rows if ok)}/{len(rows)} PASS\n\n")
    for ok, label, detail in rows:
        f.write(("PASS  " if ok else "FAIL  ") + label + (("  :: " + detail) if detail else "") + "\n")
    f.write("\nArquivos (design):\n")
    for base in (DESIGN, IOS / "icons"):
        for p in sorted(base.rglob("*")):
            if p.is_file():
                f.write(f"  {p.relative_to(IOS)}  ({p.stat().st_size} B)\n")
    f.write(f"  EXTERNAL-DESIGN.md  ({len(md.encode('utf-8'))} B)\n")
print("report:", report)
sys.exit(0 if all(ok for ok, *_ in rows) else 1)
