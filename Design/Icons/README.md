# Design/Icons — arte das 8 funções externas (task-73, revisão 2)

Arte própria do EXTERNAL IOS, em **dois grupos com um ícone por grupo** (pedido direto do usuário; a revisão 2 atende o feedback “os ícones estão feios — use outra antena e remova essa mira das funções de HS com antena”):

| Grupo | Ícone | Funções (mesmo ícone para todas) |
|---|---|---|
| **SOMENTE HS** | **mira minimalista** — **um** anel fino (r=7.8) + **4** ticks cardeais + ponto central (r=1.5) | HS ALTO · HS PESCOÇO · HS PEITO · BALA MÁGICA |
| **HS + ANTENA** | **somente uma antena de transmissão** (SEM mira) — mastro/torre com base tripé, emissor no topo e 2 arcos de sinal de cada lado (ondas de rádio) | HS ALTO + ANTENA · HS PESCOÇO + ANTENA · HS PEITO + ANTENA · BALA MÁGICA + ANTENA |

> Revisão 2: **nenhum** glifo de cabeça/pescoço/peito/estrela; o grupo **HS + ANTENA** não tem mais mira — é só a antena. O grupo **SOMENTE HS** perdeu o anel duplo e os 8 ticks (ficou limpo). O grupo é derivado do identificador (`_antena` no final).
>
> **As descrições não aparecem mais nos cards do app** (feedback do usuário): a UI mostra só nome + estado/badge + switch. `description` continua no `manifest.json` apenas como metadado histórico da API — **não** é exibida no `preview.html` nem nos mockups.

Branco `#FFFFFF` sobre fundo transparente, viewBox 24, traço 1.65 (todos os traços), `stroke-linecap/linejoin: round`. Sem cores, sem CDN.

## Geometria (24×24) — espelhada 1:1 em `EXDrawCrosshairGlyph` / `EXDrawAntennaGlyph`

- **Mira (SOMENTE HS)** — centro 12,12: anel **r=7.8** (stroke 1.65); ponto central **r=1.5** (fill); 4 ticks cardeais de **1.1→4.5** / **19.5→22.9** (cruzam o anel).
- **Antena (HS + ANTENA)** — mastro **12,20.2 → 12,7.4**; base tripé **12,19.2 → 8.5,22.2** e **→ 15.5,22.2**; travessa **9.3,20.8 → 14.7,20.8**; emissor **(12, 6.4)** r=1.35; 2 arcos de cada lado centrados no emissor — **r=4.1** e **r=7.4**, a **±44°** (ondas de rádio).
- `EXFunctionCardView.m` (`EXDrawFunctionGlyph`) escolhe `EXDrawAntennaGlyph` para `_antena` e `EXDrawCrosshairGlyph` para o resto. O bundle **não** carrega estes PNGs em runtime; os assets são fonte/preview e devem ser mantidos em sincronia com o `.m` (mesma geometria, e `make_function_icons.py` documenta os mesmos números).

## Arquivos

| id (`EXFunctionInfo.identifier`) | Nome | Grupo | SVG | PNG 64 / 128 / 192 px |
|---|---|---|---|---|
| `ext_hs_alto` | HS ALTO | SOMENTE HS | `svg/ext_hs_alto.svg` | `ext_hs_alto.png`, `@2x`, `@3x` |
| `ext_hs_alto_antena` | HS ALTO + ANTENA | HS + ANTENA | `svg/ext_hs_alto_antena.svg` | `ext_hs_alto_antena.png`, … |
| `ext_hs_pescoco` | HS PESCOÇO | SOMENTE HS | `svg/ext_hs_pescoco.svg` | `ext_hs_pescoco.png`, … |
| `ext_hs_pescoco_antena` | HS PESCOÇO + ANTENA | HS + ANTENA | `svg/ext_hs_pescoco_antena.svg` | `ext_hs_pescoco_antena.png`, … |
| `ext_hs_peito` | HS PEITO | SOMENTE HS | `svg/ext_hs_peito.svg` | `ext_hs_peito.png`, … |
| `ext_hs_peito_antena` | HS PEITO + ANTENA | HS + ANTENA | `svg/ext_hs_peito_antena.svg` | `ext_hs_peito_antena.png`, … |
| `ext_bala_magica` | BALA MÁGICA | SOMENTE HS | `svg/ext_bala_magica.svg` | `ext_bala_magica.png`, … |
| `ext_bala_magica_antena` | BALA MÁGICA + ANTENA | HS + ANTENA | `svg/ext_bala_magica_antena.svg` | `ext_bala_magica_antena.png`, … |

`manifest.json` (`version: 3`) traz `groups` (`hs` → ícone `crosshair`; `hs_antena` → ícone `antenna`; labels exatos **SOMENTE HS** / **HS + ANTENA**) e, em cada função, `group`, `glyph` (`crosshair` | `antenna`), `antenna` (bool), `svg`, `png`, `png2x`, `png3x` e `description` (metadado — a UI não exibe).

## Preview

- `preview.html` — folha de prova em fundo escuro `#050505`: 8 cards com grupo, arte em 72 px e tamanhos 34/28/22 px. **Sem descrições** (rev.2).
- `../Mockups/function-icons-preview.png` — screenshot 1400×900 do `preview.html` (fundo escuro).
- `../Mockups/home-grupos-task73-preview.png` — 3 quadros da Home (SOMENTE HS default / HS + ANTENA / ativa no outro grupo), cards sem descrição; gerado por `../preview/make_home_task73_preview.py`.
- `make_preview.py` gera HTML+PNG (`--html-only` só o HTML).

## Como usar no app

- A arte é **desenhada** por `EXDrawFunctionGlyph(ctx, identifier, iconName, rect, color)` (`EXFunctionCardView.m`) — tile 52 pt, glifo **28 pt** (`side * 0.54`), branco; `tileStyle` controla alpha/glow.
- Se o bundle um dia carregar os PNGs: `Icons/<id>` (`[UIImage imageNamed:@"Icons/ext_hs_alto"]`) ou `EXDSFunctionIconAsset(functionID)`; fallback SF Symbol `"scope"`.
- Grupo: `[[function.identifier lowercaseString] hasSuffix:@"_antena"]` → HS + ANTENA; senão SOMENTE HS (ver `EXHomeViewController.m` — nenhum id hard-coded).

## Fontes / regeneração

- `svg/<id>.svg` — fontes vetoriais (viewBox 24, 64×64, `stroke="#FFFFFF"`).
- `make_function_icons.py` → SVGs + `manifest.json` (CROSSHAIR minimalista; ANTENNA = torre + `_radio_arcs` ±44°; sem `CROSSHAIR_ANTENA`).
- `export_pngs.py` → PNGs 64/128/192 (Chrome headless + Playwright; fundo transparente; `channel="chrome"`).
- `make_preview.py` → `preview.html` + `../Mockups/function-icons-preview.png`.
- Requer `Pillow`, `numpy` e `playwright` com Chrome do sistema.

## Verificação

`scripts/verify_external_ios.py` (`check_ui_task73`) e `tests/test_external_ios_static.py` conferem: 24 PNGs + 8 SVGs presentes e com as dimensões certas; ícones idênticos dentro de cada grupo; **mira × antena** (sem mira no grupo `_antena`, sem antena no grupo HS); manifest v3 com `groups`/`glyph`/`antenna`; preview em fundo escuro **sem descrições**; geometria espelhada no `.m`; cards sem `_descLabel`; ausência dos glifos antigos.
