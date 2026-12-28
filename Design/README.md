# external-ios/Design — pacote visual do EXTERNAL IOS (task-20)

**Comece por:** [`../EXTERNAL-DESIGN.md`](../EXTERNAL-DESIGN.md) (spec visual + implementação) e [`Mockups/ex-overview.png`](Mockups/ex-overview.png) (visão geral).

| Caminho | Conteúdo |
|---|---|
| `../EXTERNAL-DESIGN.md` | spec: paleta, tipografia/Dynamic Type, grid, componentes, partículas, telas/estados, acessibilidade, UIKit/ObjC, copy PT-BR, validação |
| `EXDesignTokens.h` | tokens C/ObjC (`EXDS*`): cores, fontes, trackings, métricas, movimento, partículas, ids/ícones das funções (opcional; `EXTheme` é a implementação canônica) |
| `Mockups/` | 13 mockups @2x + `ex-overview.png` (login idle/erro/loading, Início iPhone/busy/loading/iPad, 2 modais, Conta iPhone/iPad, launch) |
| **task-34 (Login minimalista/Início sem lead)** | `Mockups/ex-login-minimal-iphone.png`, `ex-login-minimal-erro-iphone.png`, `ex-home-minimal-iphone.png`, **`ex-login-minimal-wireframe.png`** (medidas anotadas; gerado por `preview/make_login_wireframe.py`); `ex-overview.png` atualizado; ver `EXTERNAL-DESIGN.md §15.10` |
| `preview/external-ios-preview.html` | preview estático autocontido (sem CDN) que gerou os mockups; abra no navegador |
| `preview/build_preview.py`, `preview/make_overview.py` | geradores dos mockups (Playwright + Chrome; `prefers-reduced-motion` → frame estático determinístico) |
| `Icons/` | 8 ícones de função: `svg/<id>.svg`, `<id>.png` + `@2x` + `@3x` (64/128/192), `manifest.json`, `README.md`, scripts; folha de prova em `Mockups/function-icons-preview.png` |
| `Icon/` | ícone do app: `AppIcon-master-1024.png`, `AppIcon-preview.png`, `generate_app_icons.py`, `make_icon_preview.py` |
| `UIIcons/` | **fallback vetorial próprio dos SF Symbols da UI** (hotfix task-29): 17 glifos (`svg/` + PNG 64/128/192), `manifest.json` (SF Symbol → arquivo), `README.md`; folha de prova em `Mockups/ui-icons-preview.png`; `make_ui_icons.py` |
| `Launch/` | `EXLaunchMark.svg`, `EXLaunchLogo.png/@2x/@3x`, `EXLaunchLogo.imageset/`, `EXLaunchBackground.colorset/`, `README.md`, `make_launch.py`, `logo.html` |
| `../icons/AppIcon1024*.png` | ícone final usado pelo build (sobrescrito; RGB/RGB/L) — `icons/src/make_appearance_icons.py` aponta para o gerador novo |

## Regenerar

```bash
# da raiz do repo; requer Pillow, numpy e Playwright com Chrome do sistema
python3 external-ios/Design/Icon/generate_app_icons.py        # AppIcon1024*.png + master
python3 external-ios/Design/Icon/make_icon_preview.py         # folha do ícone
python3 external-ios/Design/Icons/make_function_icons.py      # SVGs + manifest
python3 external-ios/Design/Icons/export_pngs.py              # PNGs @1x/@2x/@3x
python3 external-ios/Design/Icons/make_preview.py             # folha dos ícones
python3 external-ios/Design/Launch/make_launch.py             # logo + imageset/colorset
python3 external-ios/Design/preview/build_preview.py          # preview HTML + mockups
python3 external-ios/Design/preview/make_overview.py          # ex-overview.png
python3 external-ios/Design/preview/make_login_wireframe.py   # wireframe do Login minimalista (task-34)
python3 external-ios/Design/UIIcons/make_ui_icons.py         # fallback dos SF Symbols (hotfix)
```

## Handoff

- **ios-ui:** `EXTheme.{h,m}` e `EXBackgroundView.{h,m}` já no repo; implementar `EXRootController`, `EXLoginViewController`, `EXMainTabController`, `EXHomeViewController`, `EXAccountViewController`, `EXFunctionCardView`, `EXSuccessModal` conforme `EXTERNAL-DESIGN.md` §6–§12. Reusar `EXTheme` e `EXServices` (`EXSession`).
- **ios-core:** copiar `Icons/*.png` para `$APP/Icons/`; `-I external-ios/Design` (opcional, para `EXDesignTokens.h`); incluir `Launch/EXLaunchLogo.imageset` e `Launch/EXLaunchBackground.colorset` no catálogo/`UILaunchScreen`; `UIUserInterfaceStyle=Dark`.
- **Escopo de design:** `Design/**`, `icons/**`, `EXTERNAL-DESIGN.md` — nenhum `.m/.h` de UI/serviço, `build.sh`, `Info.plist` ou backend foi tocado.

## task-38 (UI 1.0.7) — modal sem chip, X dentro do card, toggles alinhados
- Mockups atualizados: `ex-modal-injetado-iphone.png` (sem chip; body novo; gap 26; X 10/10), `ex-modal-desativado-iphone.png` (chip ORIGINAL RESTAURADO; body novo), `ex-home-minimal-iphone.png` / `ex-home-iphone.png` (toggles centralizados no card; nota "Injetada"), `ex-conta-iphone.png` ("Injetada · asset v…"), `ex-overview.png`.
- Spec/checklist em `EXTERNAL-DESIGN.md §15.14`. Regenerar: `python3 preview/build_preview.py` e `python3 preview/make_overview.py`.

## task-44 (UI 1.0.9) — overlay custom de ativação do acesso (substitui o alerta de risco)
- Mockups: `ex-access-liberar-iphone.png` (intro), `ex-access-ativando-iphone.png`, `ex-access-ativado-iphone.png`, `ex-access-falha-iphone.png`.
- Spec (copy exata, medidas, fluxo, guardas, strings de risco a remover): `EXTERNAL-DESIGN.md §15.16`.
- Preview: telas `access-intro`, `access-activating`, `access-success`, `access-failure` em `preview/build_preview.py`. Sem smoke/prints nesta rodada (pedido do usuário).

## task-47 (UI 1.1.0) — nova aba BYPASS (BYPASS HISTÓRICO)
- Mockups v2 (task-49): `ex-bypass-iphone.png` (VPN desconectada), `ex-bypass-conectando-iphone.png`, `ex-bypass-conectada-iphone.png` (Desconectar vermelho), `ex-bypass-indisponivel-iphone.png` (VPN conectada + serviço INDISPONÍVEL), `ex-bypass-preparo-iphone.png`, `ex-bypass-ipad.png`; **tab bar de 3 abas na ordem canônica Início · BYPASS · Conta (BYPASS índice 1)** em todos os mockups; `ex-overview.png` regenerado. Preview: `bypass`, `bypass-preparo`, `bypass-ipad`.
- UIIcons: + `clock` e `info` → 19 glifos / 57 PNGs / 29 SF (`make_ui_icons.py`).
- Spec completa (tab bar, tela, medidas, copy, estados de API, configuração/URLs, Ajuda, checklist): `EXTERNAL-DESIGN.md §15.18`.

## task-85 (UI 1.2.8) — tema BRANCO + seletor no topo
- Spec/paleta light 1:1 e seletor 44×44: `EXTERNAL-DESIGN.md §15.24`. Sem preview (urgência).
