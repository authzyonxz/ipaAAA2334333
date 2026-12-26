#!/usr/bin/env python3
"""EXTERNAL IOS — arte das 8 funções (task-73 revisão 2 / feedback direto do usuário).

Gera os SVGs-fonte (viewBox 24, traço branco) em Design/Icons/svg/ e o manifest.json.
Os PNGs @1x/@2x/@3x (64/128/192 px) são exportados por export_pngs.py (Playwright/Chrome).

Revisão 2 (feedback do usuário, 26/12): os ícones da revisão 1 estavam feios/poluídos.
Agora:
  SOMENTE HS   → **mira minimalista**: UM anel fino (r 7.8) + 4 ticks cardeais
                 (cruzam o anel) + ponto central (r 1.5). Sem anel duplo, sem 8 ticks.
  HS + ANTENA  → **somente uma antena de transmissão** (SEM mira): torre/mastro
                 com base tripé, emissor (ponto) no topo e 2 arcos de sinal de
                 cada lado (ondas de rádio). Ícone limpo e cheio, P&B.

O desenho é espelhado 1:1 em EXFunctionCardView.m (`EXDrawCrosshairGlyph` e
`EXDrawAntennaGlyph`, escolhidos por `EXDrawFunctionGlyph`) — qualquer mudança de
geometria precisa ser feita nos dois lugares (e nos PNGs via export_pngs.py).
"""
from __future__ import annotations

import json
import math
import os

HERE = os.path.dirname(os.path.abspath(__file__))
SVG_DIR = os.path.join(HERE, "svg")
os.makedirs(SVG_DIR, exist_ok=True)

ROOT_OPEN = (
    '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 24 24" '
    'fill="none" stroke="#FFFFFF" stroke-width="1.65" stroke-linecap="round" stroke-linejoin="round" '
    'aria-hidden="true">'
)

# SOMENTE HS — mira minimalista: anel r=7.8, ponto r=1.5, 4 ticks cardeais
# (r 10.9 → 7.5, cruzando o anel).
CROSSHAIR = (
    '<circle cx="12" cy="12" r="7.8"/>'
    '<circle cx="12" cy="12" r="1.5" fill="#FFFFFF" stroke="none"/>'
    '<path d="M12 1.1v3.4M12 19.5v3.4M1.1 12h3.4M19.5 12h3.4"/>'
)


def _radio_arcs(emitter_x: float, emitter_y: float, radius: float, half_angle_deg: float = 44.0) -> str:
    """Dois arcos simétricos (esquerda/direita) em volta do emissor — ondas de rádio."""
    a = math.radians(half_angle_deg)
    dx = radius * math.cos(a)
    dy = radius * math.sin(a)
    sx, ex = emitter_x + dx, emitter_x + dx
    sy, ey = emitter_y - dy, emitter_y + dy
    right = f'M{sx:.2f} {sy:.2f}a{radius} {radius} 0 0 1 0 {ey - sy:.2f}'
    left = f'M{emitter_x - dx:.2f} {sy:.2f}a{radius} {radius} 0 0 0 0 {ey - sy:.2f}'
    return right + left


# HS + ANTENA — SOMENTE uma antena de transmissão (sem mira):
# mastro 12,20.2 → 12,7.4; base tripé (pernas até 8.5/15.5,22.2 + travessa 9.3–14.7,20.8);
# emissor (12,6.4) r=1.35; 2 arcos de sinal de cada lado (r 4.1 e r 7.4, ±44°).
ANTENNA = (
    '<path d="M12 20.2V7.4"/>'
    '<path d="M12 19.2L8.5 22.2M12 19.2L15.5 22.2"/>'
    '<path d="M9.3 20.8H14.7"/>'
    '<circle cx="12" cy="6.4" r="1.35" fill="#FFFFFF" stroke="none"/>'
    + '<path d="' + _radio_arcs(12.0, 6.4, 4.1) + '"/>'
    + '<path d="' + _radio_arcs(12.0, 6.4, 7.4) + '"/>'
)

# (id, nome, grupo, antena, descrição (metadado; a UI NÃO exibe mais descrição nos cards))
FUNCTIONS = [
    ("ext_hs_alto", "HS ALTO", "hs", False, "Mira de cabeça precisa para tiros à distância."),
    ("ext_hs_alto_antena", "HS ALTO + ANTENA", "hs_antena", True, "Mira de cabeça com antena de rastreamento."),
    ("ext_hs_pescoco", "HS PESCOÇO", "hs", False, "Mira de pescoço para confrontos próximos."),
    ("ext_hs_pescoco_antena", "HS PESCOÇO + ANTENA", "hs_antena", True, "Mira de pescoço com antena de rastreamento."),
    ("ext_hs_peito", "HS PEITO", "hs", False, "Mira de peito para combate corpo a corpo."),
    ("ext_hs_peito_antena", "HS PEITO + ANTENA", "hs_antena", True, "Mira de peito com antena de rastreamento."),
    ("ext_bala_magica", "BALA MÁGICA", "hs", False, "Mira mágica com rastreamento em estrela."),
    ("ext_bala_magica_antena", "BALA MÁGICA + ANTENA", "hs_antena", True, "Bala mágica com antena de rastreamento."),
]


def svg_for(antenna: bool) -> str:
    return ROOT_OPEN + (ANTENNA if antenna else CROSSHAIR) + "</svg>"


def main():
    manifest = {
        "version": 3,
        "theme": "EXTERNAL IOS",
        "task": "task-73 (revisão 2 — feedback do usuário)",
        "art": "SOMENTE HS: mira minimalista (anel + 4 ticks + ponto) · HS + ANTENA: antena de transmissão (torre + ondas), sem mira",
        "viewBox": 24,
        "pngLogicalSize": 64,
        "groups": [
            {"id": "hs", "label": "SOMENTE HS", "icon": "crosshair"},
            {"id": "hs_antena", "label": "HS + ANTENA", "icon": "antenna"},
        ],
        "functions": [],
    }
    for fid, name, group, antenna, desc in FUNCTIONS:
        svg = svg_for(antenna)
        with open(os.path.join(SVG_DIR, fid + ".svg"), "w", encoding="utf-8") as f:
            f.write(svg + "\n")
        manifest["functions"].append(
            {
                "id": fid,
                "name": name,
                "description": desc,
                "group": group,
                "glyph": "antenna" if antenna else "crosshair",
                "antenna": antenna,
                "svg": "svg/" + fid + ".svg",
                "png": fid + ".png",
                "png2x": fid + "@2x.png",
                "png3x": fid + "@3x.png",
            }
        )
    with open(os.path.join(HERE, "manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=2)
    print("wrote", len(FUNCTIONS), "SVGs + manifest.json (crosshair minimal / antenna-only)")


if __name__ == "__main__":
    main()
