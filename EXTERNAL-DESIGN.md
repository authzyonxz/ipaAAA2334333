# EXTERNAL IOS — Design System & UI Specification

**task-20 · design · 18/12/2026** — fonte de verdade visual/UX do app **EXTERNAL IOS** (fork WQ Files, UIKit Objective-C, iOS 15+, iPhone + iPad). Contrato: [`EXTERNAL-CONTRACT.md`](EXTERNAL-CONTRACT.md). Implementação: **ios-ui** (telas), **ios-core** (serviços/build), integração/deploy: **lead**. Este documento não altera código, build nem backend.

> **Direção:** preto profundo, luz branca, poeira de estrelas. Interface monocromática (só preto/branco/cinza translúcido), tipografia SF do sistema, superfícies de vidro com fio de luz, um instrumento/reticle como assinatura (marca, ícones das funções) e um campo de **partículas brancas animadas** ao fundo. Nada de cores, CDN, fontes externas ou a UI antiga do WQ Files.

**Estado desta entrega (design):** assets, tokens, ícone, mockups e este spec **prontos e no disco**. `EXTheme.{h,m}` e `EXBackgroundView.{h,m}` já existem no repo (ios-ui) e estão alinhados a este spec; as demais telas (`EXRootController`, `EXLoginViewController`, `EXMainTabController`, `EXHomeViewController`, `EXAccountViewController`, `EXFunctionCardView`, `EXSuccessModal`) são implementação da ios-ui seguindo as seções §7–§12.

---

## 1. Mapa de arquivos (design)

| Caminho | O que é |
|---|---|
| `EXTERNAL-DESIGN.md` | este spec (fonte de verdade visual/UX + instruções de implementação) |
| `Design/EXDesignTokens.h` | header C/ObjC com tokens (`EXDS*`): cores, fontes, tracking, métricas, movimento, partículas, ids/ícones |
| `Design/Icons/**` | arte das 8 funções: `svg/<id>.svg`, `<id>.png` + `@2x` + `@3x`, `manifest.json`, `README.md`, `make_function_icons.py`, `export_pngs.py`, `make_preview.py`, `preview.html`; folha de prova em `Design/Mockups/function-icons-preview.png` |
| `Design/Icon/**` | ícone do app: `generate_app_icons.py`, `make_icon_preview.py`, `AppIcon-master-1024.png`, `AppIcon-preview.png` |
| `icons/AppIcon1024.png` `-dark.png` `-tinted.png` | **ícone novo do app** (sobrescritos; 1024×1024; RGB / RGB / L) — usados pelo `build.sh` |
| `icons/src/make_appearance_icons.py` | atalho de compatibilidade → `Design/Icon/generate_app_icons.py` (o gerador antigo do WQ Files foi aposentado) |
| `Design/Launch/**` | launch: `EXLaunchMark.svg`, `EXLaunchLogo.png/@2x/@3x`, `EXLaunchLogo.imageset/`, `EXLaunchBackground.colorset/`, `logo.html`, `make_launch.py`, `README.md` |
| `Design/Mockups/**` | 13 mockups PNG @2x + `ex-overview.png` (visão geral) |
| `Design/preview/external-ios-preview.html` | preview HTML estático (sem CDN) com todas as telas/estados; gerado por `build_preview.py` |
| `Design/preview/build_preview.py`, `make_overview.py` | geradores dos mockups (Playwright + Chrome) |
| `Design/README.md` | índice curto de `Design/` |

**Fora do escopo (não editados):** `main.m`, `EX*.m/.h` de serviço/UI, `build.sh`, `Info.plist`, entitlements, backend, `proxyremote/web/**`.

### Mockups (aprovados para implementação)

| Arquivo (`Design/Mockups/`) | Tela/estado | Tamanho |
|---|---|---|
| `ex-overview.png` | visão geral (6 telas + ícone) | 2420×1040 |
| `ex-login-iphone.png` | Login idle | 780×1688 (390×844 @2x) |
| `ex-login-error-iphone.png` | Login erro (key inválida) | 780×1688 |
| `ex-login-loading-iphone.png` | Login enviando | 780×1688 |
| `ex-login-ipad.png` | Login iPad | 1668×2390 |
| `ex-home-iphone.png` | Início (scroll completo, 8 cards) | 780×2808 |
| `ex-home-busy-iphone.png` | Início ativando (toggle busy, demais desabilitados) | 780×2808 |
| `ex-home-loading-iphone.png` | Início carregando (skeleton) | 780×1688 |
| `ex-home-ipad.png` | Início iPad (2 colunas) | 1668×2390 |
| `ex-modal-injetado-iphone.png` | **INJETADO COM SUCESSO** | 780×1688 |
| `ex-modal-desativado-iphone.png` | **DESATIVADO COM SUCESSO** | 780×1688 |
| `ex-conta-iphone.png` | Conta (scroll completo) | 780×2566 |
| `ex-conta-ipad.png` | Conta iPad (2 colunas) | 1668×2390 |
| `ex-launch-iphone.png` | Launch / “Verificando acesso…” | 780×1688 |

Os mockups usam a fonte **Segoe UI** (Windows) como aproximação da SF; no app, **todas as fontes são do sistema** (`UIFont`/SF). O canvas de partículas dos mockups é uma emulação do `EXBackgroundView` (mesmos parâmetros). Pequenas diferenças de métrica são esperadas — prevalecem as regras deste spec e os `EXTextStyle` do `EXTheme`.

---

## 2. Identidade

- **Nome:** `EXTERNAL IOS` (sempre caixa alta, com tracking largo; nunca “External iOS” no wordmark).
- **Assinatura:** monograma geométrico **EX** dentro de uma **retícula/órbita** (anel + 4 ticks cardeais + brilhos de 4 pontas) + poeira branca. O mesmo motivo aparece no ícone, na marca de launch e nos 8 ícones de função (retícula + glifo).
- **Tom:** técnico, silencioso, premium; textos curtos em PT-BR; sem exclamações, sem emojis.
- **Princípio de cor:** **nenhuma cor fora de preto/branco/cinza**. Status nunca é só cor: sempre ícone + texto (pílula `ATIVA`, `DISPONÍVEL`, cadeado + `BLOQUEADA`/`AGUARDANDO PUBLICAÇÃO`/`EM MANUTENÇÃO`). O único “acento” é branco puro (botão primário, toggle ligado, badge ativa, foco).
- **Superfícies:** fundo `#050505` com halo radial branco muito sutil no topo; cards `#141414 → #0A0A0A`; ativo `#1B1B1B → #0C0C0C` + radial branco 10% no canto superior esquerdo; modal `#171717 → #090909`.
- **Sem:** gradientes coloridos, imagens remotas, blur pesado, sombras coloridas, ícones de marca, logo do WQ Files. Créditos GPL (WQ Files) ficam no rodapé discreto da Conta e no `LICENSE`.

### 2.1 Wordmark

- Texto **puro** (sem ícone) — `UILabel` com `NSKernAttributeName`.
- Login: 24 pt, peso **heavy** (700–800), tracking **5.5**, `#FFFFFF`, sombra/glow branco suave (`shadowColor` branco α .35, radius 14). `accessibilityLabel = @"EXTERNAL IOS"`; `accessibilityTraits = .header` na tela de login.
- Header do app: 15 pt, **bold**, tracking **3.2**, white; à esquerda, alinhado à margem (16 pt iPhone / 24 pt iPad).
- Não usar imagem/wordmark bitmap na UI; o texto escala pelo sistema (não cresce com Dynamic Type — marca).

### 2.2 Ícone do app (novo)

**Conceito:** preto quase absoluto, halo central, **retícula circular** (anel r=332, 15 pt de traço, 4 ticks cardeais + ticks extras externos arredondados, órbita fina r=446 com 4 pontos) e **monograma EX** geométrico (altura 300, traço 62, cantos arredondados 8), branco quase puro com glow; poeira branca (≈46 partículas), bokeh, constelações finas e dois brilhos de 4 pontas (superior direito e inferior esquerdo). Sem letras pequenas: a 29–40 pt lê-se o **EX** + anel; a 60 pt é inequívoco.

- **Geometria (espaço 1024):** centro `(512,512)`; anel `r=332, w=15`; ticks em N/E/S/W de `r=354→400`, `w=16`, pontas redondas; órbita `r=446, w=3` (α .27) + 4 pontos a 45°; E: `x 266–480`, `y 362–662`, barras 62 (meio até 448); X: diagonais `(527,392)–(757,632)` e `(757,392)–(527,632)`, traço 62; brilhos em `(772,252)` r34 e `(226,756)` r17. Partículas fora da caixa do monograma (α .16–.72, r .9–3.1), bokeh r 6–17 (α .045–.105), linhas α ≤ .11.
- **Arquivos finais:** `icons/AppIcon1024.png` (RGB, full-bleed, sem alpha), `icons/AppIcon1024-dark.png` (RGB; fundo #000 mais profundo, mais partículas, halo mais forte — iOS 18 dark), `icons/AppIcon1024-tinted.png` (**L** grayscale; preto 0, marca ~255, cinza para anel/partículas — iOS 18 tinted). Resolução 1024×1024. `build.sh` já copia os 3 para o `AppIcon.appiconset`.
- **Legibilidade:** testado em 180 / 120 / 64 / 44 / 29 px — ver `Design/Icon/AppIcon-preview.png` (também mostra default/dark/tinted).
- **Regenerar:** `python3 external-ios/Design/Icon/generate_app_icons.py` (Pillow + numpy, determinístico; também salva `Design/Icon/AppIcon-master-1024.png`). `python3 .../make_icon_preview.py` refaz a folha.
- **Não** adicionar cantos arredondados/alpha no PNG principal (o iOS mascara); não usar imagens antigas do WQ Files.

### 2.3 Arte das 8 funções

Sistema de ícones próprio (não usa `icons.js` do site): **retícula** (anel + 4 ticks) + **glifo central**; variantes **“+ ANTENA”** adicionam mastro + 2 arcos de sinal no canto superior direito. Branco `#FFFFFF` em fundo transparente; `viewBox 24`, traço 1.65 (glifo pescoço 2.1), cap/join round. Tamanho no card: **26 pt** (tile 52 pt). Podem ser reduzidos a 22–24 pt sem perder a leitura.

| id / arquivo | Nome | Glifo | + antena |
|---|---|---|---|
| `ext_hs_alto` | HS ALTO | ponto central (headshot) | — |
| `ext_hs_alto_antena` | HS ALTO + ANTENA | ponto central | ✓ |
| `ext_hs_pescoco` | HS PESCOÇO | pino/coluna (ponto + haste) | — |
| `ext_hs_pescoco_antena` | HS PESCOÇO + ANTENA | pino/coluna | ✓ |
| `ext_hs_peito` | HS PEITO | bullseye (anel + ponto) | — |
| `ext_hs_peito_antena` | HS PEITO + ANTENA | bullseye | ✓ |
| `ext_bala_magica` | BALA MÁGICA | estrela de 4 pontas | — |
| `ext_bala_magica_antena` | BALA MÁGICA + ANTENA | estrela | ✓ |

- **Uso no app:** `ios-core` copia `Design/Icons/*.png` → `$APP/Icons/`; `[UIImage imageNamed:@"Icons/ext_hs_alto"]` (resolve `@2x/@3x`). O nome lógico é o próprio `EXFunctionInfo.identifier`.
- **Fallback** (se o bundle não tiver os PNGs): SF Symbol `scope` (`EXDSFunctionSymbolFallback()`), ou desenhar o equivalente. Não usar `head/neck/chest/bullet` do site.
- **Estados:** normal α 1.0; card bloqueado: tile α 0.42; card ativo: tile com glow/borda .5 (o PNG continua branco). Não recolorir.
- Fontes: `Design/Icons/svg/`; PNGs 64/128/192 (`@1x/@2x/@3x`); `manifest.json` (id → nome, descrição, glifo, antena, svg, pngs). `Design/Icons/README.md` tem o mapa e os comandos.
- **Descrições vindas da API** (`EXFunctionInfo.summary`) são exibidas como `fn-desc`; os seeds atuais são curtos (“Headshot alto”, “Headshot no pescoço + antena”, …). Os mockups usam exatamente esses textos.

### 2.4 Launch screen

- Fundo `#050505`; arte **transparente** `EXLaunchLogo` = marca EX (104 pt) + wordmark `EXTERNAL IOS` (24 pt, tracking 5.2) + `ACESSO LICENCIADO` (mono 9 pt, tracking 2.6) + poeira/constelação estática. `Design/Launch/EXLaunchLogo.imageset` (1x 360×300, 2x 720×600, 3x 1080×900) + `EXLaunchBackground.colorset` (#050505). Instruções de `Info.plist`/`actool` em `Design/Launch/README.md` (`UILaunchScreen`: `UIColorName=EXLaunchBackground`, `UIImageName=EXLaunchLogo`).
- **Logo após o launch**, enquanto `EXSession` restaura o token: overlay de código em `EXRootController` com o mesmo fundo/partículas, `EXBrandMarkView` 104 pt (ou `EXLaunchMark.svg`), wordmark, spinner branco e “Verificando acesso…”. Ver `ex-launch-iphone.png`.
- Launch do sistema é estático (sem animação); a animação de partículas começa no app (`EXBackgroundView`). Reduce Motion: frame estático também.
- O logo é seguro para iPhone e iPad (360×300 pt, centralizado; margem ≥ 15 pt em 390 pt de largura).

---

## 3. Cores

Valores em `Design/EXDesignTokens.h` (`EXDS*`) e implementados em `EXTheme` (ios-ui). **Não usar hex fora desta tabela** (exceto preto/branco puros).

| Papel | Valor | Uso |
|---|---|---|
| `background` | `#050505` | fundo do app; atrás das partículas |
| `deepBackground` | `#000000` | vinheta/faixas, scrim de modal |
| `surface` | `#0D0D0D` | cards, painéis |
| `surfaceRaised` | `#131313` | linhas internas, tiles |
| `surfaceActive` | `#1A1A1A` | pressed/estado ativo de item |
| `cardTop → cardBottom` | `#141414 → #0A0A0A` | gradiente vertical dos cards de função/painéis |
| `cardActiveTop → cardActiveBottom` | `#1B1B1B → #0C0C0C` + radial branco α .10 no topo-left | card ativo |
| `modalTop → modalBottom` | `#171717 → #090909` | card de modal |
| `white` / `textPrimary` | `#FFFFFF` | títulos, valores, ícones, foco |
| `textSecondary` | `rgba(255,255,255,.68)` | corpo, descrições, valores secundários |
| `textTertiary` | `rgba(255,255,255,.52)` | labels, microtexto, metadados (≥4.5:1 sobre #050505) |
| `textMuted` | `rgba(255,255,255,.36)` | **só decorativo** (não usar em texto informativo essencial) |
| `textDisabled` | `rgba(255,255,255,.30)` | disabled (estado também sinalizado por forma/posição) |
| `textInverse` | `#050505` | texto sobre branco (botão primário, badge ATIVA, toggle on) |
| `strokeSubtle` | `rgba(255,255,255,.06)` | divisores internos |
| `stroke` / `hairline` | `rgba(255,255,255,.10)` | borda de cards/controles, separadores |
| `strokeMedium` | `rgba(255,255,255,.22)` | borda de badges/pills/secundários, input |
| `strokeStrong` | `rgba(255,255,255,.55)` | card ativo, foco de campo, tile ativo |
| `fillSubtle` | `rgba(255,255,255,.05)` | pills, estado padrão de controle |
| `fillHover` | `rgba(255,255,255,.10)` | hover/pressed leve |
| `fillPressed` | `rgba(255,255,255,.16)` | pressed |
| `separator` | `rgba(255,255,255,.08)` | linha entre linhas da Conta |
| `badgeActiveFill / Text` | `#FFFFFF` / `#050505` | badge **ATIVA** (pílula cheia) |
| `badgeOutline` | `rgba(255,255,255,.24)` + texto `.70` | **DISPONÍVEL** |
| `badgeLocked` | `rgba(255,255,255,.10)` + texto `.46` + cadeado | **AGUARDANDO PUBLICAÇÃO** / **EM MANUTENÇÃO** |
| `tileTop → tileBottom` | `rgba(255,255,255,.13) → .03` | tile do ícone (radial em 36% 28%) |
| `overlay`/`scrim` | `rgba(0,0,0,.78)` (+ blur 5 pt) | backdrop de modal/alerta |
| `particle` | `#FFFFFF` α .08–.65 | poeira/bokeh (ver §8) |
| sucesso/erro/atenção | **branco/cinza** (ícone + texto) | nunca cor; ver §7.5 |

**Sombras:** sempre pretas (`rgba(0,0,0,.9)`), difusas; **glow** branco só em ativo/foco/medalha (α ≤ .45). Sem glow colorido. `scrim` do `EXTheme` é preto .78 — usar.

**Gradientes de referência (CSS dos mockups):**
```
card:        linear-gradient(180deg,#141414,#0A0A0A)
card ativo:  radial-gradient(110% 170% at 0% 0%, rgba(255,255,255,.10), transparent 55%),
             linear-gradient(180deg,#1B1B1B,#0C0C0C)
modal:       radial-gradient(100% 70% at 50% 0%, rgba(255,255,255,.08), transparent 60%),
             linear-gradient(180deg,#171717,#090909)
tile:        radial-gradient(circle at 36% 28%, rgba(255,255,255,.17), rgba(255,255,255,.03) 62%)
fundo:       radial-gradient(120% 70% at 50% -8%, rgba(255,255,255,.085), transparent 58%),
             radial-gradient(70% 50% at 0% 104%, rgba(255,255,255,.036), transparent 70%), #050505
```

---

## 4. Tipografia

**Só fontes do sistema** (sem CDN, sem arquivo de fonte): `UIFont.systemFont` / `UIFontMetrics` / `monospacedSystemFont` / `monospacedDigitSystemFont`. Nunca Swift; nunca fontes custom.

A implementação canônica é `EXTextStyle` + `EXLabel` do `EXTheme` (ios-ui): cada estilo mapeia fonte-base + `UIFontTextStyle` + tracking + uppercase + teto de escala. `Design/EXDesignTokens.h` traz helpers equivalentes (`EXDSFont*`) e os trackings.

| Papel | Base (pt) | Peso | Tracking | `UIFontTextStyle` | Teto | Onde |
|---|---|---|---|---|---|---|
| Wordmark login | 24 | heavy | 5.5 | fixo (marca) | — | Login topo |
| Wordmark header | 15 | bold | 3.2 | fixo (marca) | — | topbar Início/Conta |
| Screen title (`Display`) | 30 (iPad 36) | bold | -0.3 | `.largeTitle` | 40 | “Escolha sua função”, “Conta” |
| Modal title | 27 | heavy | 1.3 | `.title1` | 34 | modais de sucesso (2 linhas) |
| Section/Title | 22 | semibold | 0 | `.title2` | 30 | valor de dias (“6 dias restantes”) |
| Card title | 16–17 | semibold | 0–.2 | `.headline` | 24 | nome da função / “HS ALTO” |
| Lead / Body | 14–15 | regular | 0 | `.body` | 22 | subtítulos, textos de apoio |
| Callout | 14 | semibold | 0 | `.body` | 22 | títulos de aviso |
| Card description | 13 | regular | 0 | `.subheadline` | 20 | descrição da função |
| Caption / helper | 12.5–13 | regular | 0 | `.footnote` | 18 | notas, ajuda, rodapé |
| Eyebrow / Section label | 10.5–11 | semibold (mono no EXTheme) | 1.3–1.6 | `.caption2` | 14 | `FUNÇÕES EXTERNAS`, `LICENÇA` (uppercase) |
| Badge | 10–10.5 | bold (mono no EXTheme) | 1.1–1.3 | `.caption2` | 14 | `ATIVA`, `DISPONÍVEL`, `EM MANUTENÇÃO` (uppercase) |
| Button | 16 | semibold | .2 | `.headline` | 22 | “Entrar” |
| Modal button | 14 | bold | 2.4 | `.headline` | 20 | “FECHAR” (uppercase) |
| Field label | 11 | semibold | 1.4 | `.caption2` | 14 | `KEY DE ACESSO` (uppercase) |
| Field text / key | 17 | bold mono | 1.0–1.4 | `.body` | 22 | valor da key; placeholder `.36` α |
| Account label | 10–11 | semibold | 1.3 | `.caption2` | 14 | `MODELO`, `VÁLIDA ATÉ` (uppercase) |
| Account value | 14.5 | semibold | .1 | `.body` | 22 | valores; mono 13 para `iPhone15,2` etc. |
| Tab label | 10.5 | semibold | .3 | fixo | — | Início / Conta |
| Modal chip | 9.5 | bold | 1.4 | fixo (micro) | — | `ARQUIVO VERIFICADO` |

Regras:
- **Dynamic Type:** tudo que é conteúdo usa `UIFontMetrics` + teto (tabela); `adjustsFontForContentSizeCategory`/`EXLabel`; layout cresce (cards, painéis, modais com scroll se necessário). Wordmark, tab bar e micro-chips podem ser fixos. Testar AX3/AX5: títulos podem quebrar em 2 linhas; nunca truncar nome de função ou valor; botões ≥44 pt.
- **Bold Text** do sistema: usar `UIFontDescriptor`/peso semibold→bold quando ativo (EXTheme cuida; se não, aceitar). Nunca reduzir contraste.
- Números: `monospacedDigitSystemFont` para dias/horários/contadores; `monospacedSystemFont` para key, SHA/ids e valores técnicos (`iPhone15,2`, `worse_query`, `1.0.0`).
- Uppercase é sempre via atributo/`uppercaseText`, mantendo o texto acessível original (VoiceOver lê o plain text).
- Linha: títulos 1.15–1.2; corpo 1.45–1.55; labels 1.3.
- **Não** usar SF Rounded, itálico, sublinhado decorativo ou fontes serifadas.

---

## 5. Grid, espaçamento e raios

Base 4/8 pt. Tudo em **pt**; margens respeitam `safeAreaInsets` (topo/baixo) e `layoutMarginsGuide`.

| Token (`EXTheme` / `EXDS`) | Valor |
|---|---|
| Margem lateral | **16** iPhone / **24** iPad (landscape/regular) |
| Content max width | **980** (centralizado em iPad/desktop) |
| Top bar (wordmark/pill/refresh) | altura 44; começa abaixo do status bar (safe top) |
| Cabeçalho de página | `eyebrow` 11 (linha 16) → 6–8 → `h1` 30/36 → 8 → lead 14/15 (máx. 340/560 de largura) |
| Gap entre cards | **12** iPhone / **14** iPad |
| Card padding | **16**; raio **22** |
| Tile do ícone | **52×52**, raio **16**, ícone **26**; na Conta (mini) 44×44 r14, ícone 24 |
| Toggle | visual **52×32** (knob 26); área de toque **56×44** |
| Botão primário | altura **54**, raio **27** (pill), largura total |
| Botão compacto/ghost | altura **44–52**, raio pill; “Trocar” 34 pt de altura visual + hit 44 |
| Campo key | altura **56**, raio **16**, padding 14–16 |
| Tab bar | **244×58**, raio 29, flutuante; `bottom = safe.bottom + 10`; itens ≥ 48 pt de altura, 96 pt de largura |
| Espaço para a tab bar | conteúdo com `bottom inset ≥ 108 + safe.bottom` |
| Modal | largura **326** iPhone (margens 32) / **420** iPad; raio **28**, padding **24** |
| Medalhão do modal | **68** (aro tracejado `inset -9`); ícone 30 |
| Pills/badges | altura **22–30**; raio pill; padding horizontal 8–11 |
| Avatares/strip de acesso | ícone 32, padding 10–12, raio 16 |

- **iPhone:** margem 16; 1 coluna; conteúdo rola verticalmente (8 cards + faixa de acesso + trust note + tab bar). Em 390×844 a primeira dobra mostra header, título, faixa de acesso, card ativo e ~2–3 cards.
- **iPad:** margem 24; `maxWidth 980`; **2 colunas** de cards (`gap 14`), título 36; Conta em 2 colunas (esq.: Licença, Função ativa, Sair; dir.: Dispositivo, Compatibilidade, rodapé); tab bar centralizada embaixo (mesma pílula); Login com card 430 de largura.
- **Landscape:** mesmas regras de regular width; conteúdo central; se a altura ficar curta, scroll (nunca comprimir fontes).
- Alinhamento: tudo à esquerda dentro dos cards (exceto modal, centrado); número de dias à esquerda e “Válida até” à direita; rows da Conta label esquerda / valor direita.
- Sem scroll horizontal em nenhum tamanho (360–1024+). Textos longos quebram; `adjustsFontSizeToFitWidth` não é permitido em nomes de função.

---

## 6. Componentes

### 6.1 Top bar (Início/Conta)
`[wordmark 15/bold/kern 3.2]` à esquerda; à direita `pill de status` + `EXIconButton` refresh 44×44 (SF `arrow.clockwise`, raio 50%, borda `.10`, fundo branco .03; vira spinner quando atualizando; `accessibilityLabel="Atualizar"`/“Atualizar funções”). A pill: `dot` branco 5 pt + `keyInfo.statusText` em uppercase (10.5 bold tracking 1.2), altura 30, borda `.22`, fundo branco .035. Status possíveis: ATIVA, PENDENTE, EXPIRADA, REVOGADA (sempre com o texto; cor nunca sozinha).

### 6.2 Card de função (`EXFunctionCardView`)
Anatomia: `[tile 52] gap 12–14 [título 16–17 / descrição 13 / badge 22 + nota opcional] [toggle 52×32, hit 56×44]`.

- **Raio 22, padding 16, borda 1, gradient `#141414→#0A0A0A`**, sombra preta suave + highlight interno `rgba(255,255,255,.05)`.
- **Ativo** (`.is-active` / `fn.active`): borda `rgba(255,255,255,.55)`, anel extra 1 pt α .07, radial branco 10% no topo-esq., tile com borda `.5` + glow (0 0 26 −8 α .5), **toggle ligado** (trilho branco, knob preto), badge **ATIVA** (pílula branca/preta, ponto preto) + nota “Injetada e verificada” (10.5, textTertiary).
- **Disponível**: card padrão; toggle off (trilho branco .10, knob branco); badge outline **DISPONÍVEL** (ponto vazado).
- **Bloqueado** (`!available`): card mais escuro (`#0C0C0C→#080808`, borda `.065`), tile α .42, título `.62`, descrição `.36`; toggle desabilitado (trilho branco .035, knob α .22, sem sombra), hit desabilitado; badge **EM MANUTENÇÃO** (se `maintenance`) ou **AGUARDANDO PUBLICAÇÃO** (sem asset), com SF `lock.fill` 11, borda `.10`, texto `.46`; `accessibilityTraits |= .notEnabled`. Não mostrar toggle “ligado” em bloqueado.
- **Ativando/Desativando**: card alvo recebe spinner de 15 pt no trilho do toggle (knob some), trilho com borda `.30`; badge vira **ATIVANDO…** / **DESATIVANDO…** (outline `.36`, spinner 11 + texto), demais toggles ficam com opacidade .35 e `enabled=NO`; card ativo antigo continua **ATIVA** até o sucesso (troca só ao concluir). `accessibilityValue`/label anunciam “Ativando …”.
- **Toque:** o toggle (hit 56×44) e o corpo do card disparam o mesmo pedido de toggle (`functionCardDidRequestToggle:` do `EXFunctionCardView`) — alvo grande e confortável; o card **só pede**, nunca muda de estado sozinho (a tela reaplica a verdade do `EXSession`). Em bloqueado/busy/sem acesso o toque é ignorado. Haptic leve (`UIImpactFeedbackGenerator` light) ao toque; sucesso/erro usam notification haptic.
- **Conteúdo:** `name`, `summary` (descrição da API), badge, ícone = asset `Icons/<identifier>`; nunca traduzir nomes.
- **Altura:** ~104–110 pt em 390 (título 1 linha; descrição 1–2 linhas); 2 linhas de título são permitidas se o Dynamic Type pedir; 8 cards ≈ 900–950 pt de lista.

### 6.3 Badges (`EXBadgeView`)
Pílulas uppercase, altura 22, raio pill, 10–10.5 bold, tracking 1.1–1.3. Variantes do `EXTheme`: `Solid` (ATIVA), `Outline` (DISPONÍVEL), `Muted` (bloqueado, com cadeado), `Neutral` (ATIVANDO…/contadores). Sempre texto + (quando aplicável) ícone. `accessibilityLabel` inclui o estado completo; não depender do símbolo.

### 6.4 Toggle custom (dentro de `EXFunctionCardView`)
Não usar `UISwitch` padrão (o trilho branco “on” some com o thumb branco). `UIControl` próprio ou `CALayer`:
- visual 52×32, raio 16; knob 26, inset 3 (on: knob à direita, preto `#050505`; off: knob à esquerda, branco).
- off: trilho `rgba(255,255,255,.10)`, borda `.18`, highlight interno; on: trilho `#FFFFFF`, borda branca, glow `0 0 18 -4 α .45`, knob preto.
- animação: 0.20–0.24 s `UIViewAnimationOptionCurveEaseInOut` (posição/cor); Reduce Motion → sem animação (troca direta). Sem bounce.
- **Hit:** container 56×44 (ou `point(inside:)` expandindo para ≥44×44); `accessibilityTraits = .button` (ou `.switchButton`); `accessibilityLabel` “Ativar HS ALTO”/“Desativar HS ALTO”; `accessibilityValue` “Ligado”/“Desligado”/“Ativando…”/“Desativando…”/“Indisponível”; `accessibilityHint` “Toque duas vezes para ativar” (ou motivo do bloqueio). Estado busy/locked: `enabled=NO` + trait `.notEnabled`.
- Não usar o toggle para “desfazer” erro; erro sempre restaura o estado real de `EXSession`.

### 6.5 Faixa de acesso / notices (`EXNoticeView` / `EXSurfaceView.banner`)
Faixa arredondada (raio 16, borda `.10`, fundo branco .045→.015, padding 10–12): círculo 32 com ícone (ou spinner) + título 12.5 semibold + detalhe 11.5 tertiary + tag/ação à direita. **Sempre derivada de `EXSession.accessState/accessTitle/accessDetail`** (não inventar texto):

| `EXAccessState` | Visual | Ação |
|---|---|---|
| `Unknown` / `Preparing` | spinner 15 no círculo; `accessTitle` (“Preparando acesso…”); `accessDetail` | nenhuma; toggles desabilitados enquanto não pronto |
| `Ready` | `checkmark.shield.fill` (16); `accessTitle` (“Acesso pronto”); `accessDetail` (“Container e assetindexer…”) | tag **PRONTO** com check; toggles liberados |
| `NeedsCarrier` (`needsCarrierSetup`) | `exclamationmark.triangle.fill`; `accessTitle`; `accessDetail` (“Escolha uma pasta…”) | botão **Escolher pasta** → `requestCarrierSetupFromViewController:completion:` |
| `NeedsAccess` / `Error` | alerta; `accessTitle`; `accessDetail` | botão **Tentar novamente** → `prepareAccessWithCompletion:` |

- `session.warningMessage` (ex.: aviso de reconciliação/rollback parcial): notice `attention` **acima da lista** (ou abaixo da faixa de acesso), com o texto e botão “Dispensar” → `clearWarningMessage`; não bloquear a tela. `accessibilityLiveRegion`/announce.
- `session.lastErrorMessage` autenticado (ex.: refresh falhou): notice `error` com “Tentar novamente” (refresh) e dispensar (`clearLastError`).
- Enquanto `accessState != Ready` ou `session.isBusy`: toggles desabilitados (opacidade .45) e a faixa explica o porquê; o refresh continua disponível. Nunca “fingir” injeção — o modal de sucesso só aparece com `success == YES` do `EXSession`.
- Erros de ação (ativar/desativar): **alerta** (não banner) com `error.localizedDescription`; ver §7.9.

### 6.6 Botões
- **Primário**: pílula branca, altura 54, raio 27, texto preto 16 semibold (“Entrar”, “FECHAR” 14 bold tracking 2.4), sombra `0 18 36 −18 rgba(255,255,255,.42)`; pressed fundo `#E6E6E6` + scale .99; disabled α .55 (sem sombra). `EXActionButton.primary`.
- **Secundário/ghost**: pílula borda `.22`, fundo branco .03, texto branco 15 semibold, altura 52 (Sair; “Escolher pasta” compacto 36–44); pressed fundo .08. `EXActionButton.outline` (Sair) / `.secondary`.
- **Mini “Trocar”** (Conta → Função ativa): 34 pt visual, borda `.20`, raio 17, 11.5 semibold + chevron 12; hit ≥44; ação = selecionar a aba Início.
- **Ícone** (`EXIconButton`): 44×44 círculo (refresh, fechar ×, copiar 40→hit 44); borda `.10`, ícone 17–18; pressed .10; focus ring. `accessibilityLabel` obrigatório.
- **Foco** (VoiceOver/teclado/Switch Control): anel ao redor do controle: 2 pt de fundo + 2 pt branco (ou `layer.borderWidth` + `shadow`), nunca só mudança de cor de texto.
- **Hit target mínimo 44×44** em tudo (inclusive X do modal, copiar, tabs).

### 6.7 Campo de key (Login)
- Label `KEY DE ACESSO` (11 semibold tracking 1.4, `.62` uppercase) à esquerda; “12 caracteres” mono 10 `.36` à direita; gap 7.
- Caixa: 56 pt, raio 16, borda `.16`, fundo `rgba(0,0,0,.46)`, sombra interna; ícone `key.fill` 18 `.52` à esquerda, gap 10; texto mono 17 bold, tracking 1.2, `#fff`; placeholder `XXXX-XXXX-XXXX` α .40.
- **Foco:** borda `.58` + anel branco α .08 (3 pt) — sem mudar layout. **Erro:** borda `.50` + anel α .07; mensagem inline (12, linha 1.45, ícone alerta 14) em caixa raio 12, borda `.28`, fundo branco .055, margem 8 acima/12 abaixo do campo. Não usar vermelho.
- Comportamento: `UITextField` (`keyboardType = asciiCapable`, `autocapitalization = allCharacters`, `autocorrection = no`, `spellChecking = no`, `textContentType = nil`, `returnKeyType = go`/`done`, `enablesReturnKeyAutomatically = NO`). Formatação ao digitar: maiúsculas, só `A–Z0–9`, agrupar `XXXX-XXXX-XXXX` (máx. 14 chars, 12 alfanuméricos); preservar cursor simples; colar funciona; `clearButtonMode` opcional. Enter dispara “Entrar”. Teclado: scroll view + `keyboardLayoutGuide`/notificação para o botão continuar visível; toque fora fecha teclado. `accessibilityLabel="Key de acesso"`, `accessibilityHint="12 caracteres, formato XXXX-XXXX-XXXX"`.
- Validação local antes da rede: se 12 alfanuméricos ausente → mensagem “Digite sua key completa: XXXX-XXXX-XXXX.”; senão `[EXSession.sharedSession loginWithKey:key completion:]`.
- Durante o loading: campo e botão desabilitados; botão vira spinner + “Entrando…” (fundo #EDEDED, texto α .72); teclado fecha; `accessibilityValue`/announce “Entrando…”. Em erro: reabilita, marca erro, anuncia a mensagem, foco no campo; em sucesso: Root troca para o Main (fade 0.3 s).

### 6.8 Tab bar flutuante (`EXMainTabController`)
- Pílula 244×58, raio 29, flutuante, `bottom = safe.bottom + 10`, centralizada; fundo `rgba(16,16,16,.86)` + `UIVisualEffectView`/blur (ou sólido se Reduce Transparency), borda `.14`, highlight interno, sombra preta `0 22 44 −20`; padding 5; 2 itens iguais.
- Item: ícone 19 SF (`house`/`house.fill`, `person`/`person.fill`) + label 10.5 semibold; inativo `.50`; ativo: fundo branco .12, raio 24, texto/ícone brancos. Hit ≥48 de altura e ~110 de largura. `UITabBarController`-like: seleção troca o conteúdo sem recriar estado (guardar scroll). `accessibilityTraits = .button` + `.selected` no ativo; label “Início”/“Conta”.
- Conteúdo por trás: `scrollView.contentInset.bottom = 108 + safe.bottom`; tab bar não encolhe o conteúdo (flutua) e fica acima do home indicator. Em iPad, mesma pílula centralizada; conteúdo 2 colunas.
- Teclado (Login): tab bar não aparece no Login.

### 6.9 Modal de sucesso (`EXSuccessModal`)

> **SUPERSEDED pela §15.22 (task-77):** virou notificação in-app no topo (`EXNotificationBanner`), sem FECHAR/X/scrim. Texto abaixo = registro histórico.
Card central (largura 326 iPhone / 420 iPad, raio 28, padding 24, gradiente radial/linear do §3, borda `.22`, sombra preta + glow branco suave, highlight superior) sobre **scrim preto .78 + blur 5** (respeitar Reduce Transparency → scrim sólido). Diálogo **não** fecha por toque fora; só **FECHAR** ou **×**. `accessibilityViewIsModal = YES`.

Anatomia vertical (exemplo `INJETADO`):
1. **×** no topo direito: botão 44×44 (círculo visual 34, borda `.12`, ícone xmark 15 `.66`), `accessibilityLabel="Fechar"`.
2. **Medalhão 68×68**: círculo borda `.5`, radial branco (glow `0 0 42 −8 α .42`), aro tracejado externo (inset −9, α .18) e aro interno (inset 6, α .10); ícone: `checkmark` 30 (injetado) ou circular arrow 30 (desativado). `accessibilityHidden=YES` (o título já diz).
3. Eyebrow mono 9 tracking 2.4 `.42`: `EXTERNAL IOS`.
4. **Título** 27 heavy tracking 1.3, 2 linhas: `INJETADO` / `COM SUCESSO` — ou `DESATIVADO` / `COM SUCESSO`. `accessibilityLabel` = “INJETADO COM SUCESSO” (frase única). `UIAccessibilityScreenChangedNotification` no título ao apresentar.
5. Corpo 14 regular `.68`, linha 1.55, máx. 262 de largura, com o nome da função em branco semibold:
   - injetado: “**{nome}** foi injetado e verificado no Free Fire. Abra o jogo para aplicar.” (ex.: `HS ALTO foi injetado e verificado no Free Fire. Abra o jogo para aplicar.`)
   - desativado: “O arquivo original foi restaurado e verificado. O Free Fire voltou ao estado normal.”
6. **Chip** (opcional, 28 pt, borda `.18`, fundo .035, mono 9.5 bold tracking 1.4): `ARQUIVO VERIFICADO` (shield-check) / `ORIGINAL RESTAURADO` (shield-check).
7. **Botão primário** `FECHAR` (54 pt, branco, texto preto 14 bold tracking 2.4, raio 27), largura total, margem-topo 20. Também é o único botão de saída (o × é equivalente, mesmo handler).
8. Texto de apoio inexistente; sem segundo botão.

Interação: apresenta com fade do scrim 0.22 s + card fade + scale 0.96→1.0 + translate 8→0 em 0.32 s (spring suave); Reduce Motion → só fade (0.15 s). Haptic `UINotificationFeedbackGenerator` success ao apresentar. Ao fechar: `dismiss` 0.2 s, devolve foco ao controle que iniciou (toggle/card) via `UIAccessibilityLayoutChangedNotification`, e o `EXSession` já reflete o estado. Enquanto o modal está visível, o conteúdo atrás fica inacessível (modal view/overlay). Nova tentativa só depois de fechar.

**Quando mostrar:** exclusivamente no completion `success == YES` de `activateFunctionWithID:` (injetado) ou `deactivateFunctionWithCompletion:` (desativado) — ou seja, após escrita/restauração **verificadas** pelo serviço. Nunca mostrar antes/por otimismo. Falha: **não** mostrar o modal; ver §7.9.

### 6.10 Painéis da Conta
`EXSurfaceView.card` (raio 22, padding 16, borda `.10`, gradiente). Cabeçalho de seção: `eyebrow` (`LICENÇA`, `FUNÇÃO ATIVA`, `DISPOSITIVO`, `COMPATIBILIDADE`) + à direita badge/ícone.
- **Licença:** badge ATIVA (SOLID); key completa em mono 19 bold tracking .8 (`keyInfo.key`) + botão copiar 44 (SF `doc.on.doc`, `accessibilityLabel="Copiar key"`, haptic + toast “Key copiada” de `EXTheme.showToast`); sub “Sua key do PROXY REMOTE · toque para copiar”; divisor; linha `6 dias restantes` (22 semibold mono-digit ou `keyInfo.remainingText`) + à direita `VÁLIDA ATÉ` / `25/12/2026` / `14:32` (derivar de `expiresAtText`/`expiresAt`; `expiresAtText` já vem “dd/MM/yyyy HH:mm”); barra de progresso 4 pt (trilho `.10`, fill branco, glow; `= clamp(remainingSeconds / (days*86400), 0, 1)`) com `accessibilityValue` “97% restante”; meta: “Ativada em {data}” e “{n}% restante”. `remainingText`/`statusText`/`expiresAtText` do `EXKeyInfo`; se `remainingDays<=0`, mostrar `remainingText` (“Expirada”/“Menos de 1 dia”).
- **Função ativa:** `activeFunctionID` + `functionWithIdentifier:`; tile 44 (ícone 24) + nome 16 semibold + sub “Injetada e verificada” (se ativa) + mini botão **Trocar** (→ aba Início). Se nenhuma: tile tracejado/ícone `minus` + “Nenhuma função ativa” + “Escolha uma função na aba Início.” (sem botão Trocar; ou “Abrir Início”). Se ativa mas em manutenção: mostrar badge/estado de aviso (“Em manutenção”).
- **Dispositivo:** grid 2×2: Modelo (`modelName`), Identificador (`machine`, mono), iOS (`osVersion` + “build {osBuild}”), Aplicativo (`appVersion` + “build {appBuild}”). Valores de `EXSession.sharedSession.deviceInfo` (`EXDeviceInfo.currentDevice`).
- **Compatibilidade:** cabeçalho + badge `COMPATÍVEL` (check) — ou `ATENÇÃO`/`INDISPONÍVEL` conforme `iosSupported`, `route`/`routeText`, `carrierRequired`. Linha-lead: ícone `checkmark.shield.fill` em círculo 36 + “Ambiente compatível” + “Rota de acesso detectada e ativa neste dispositivo.” Rows (label esq / valor dir): **Rota de acesso** → `{routeText}` (`worse_query`, `hotd0g` ou “Indisponível”; + mono `{route}`), **iOS mínimo** → `config.supportedIOSMin` (“15.0”), **Jogo** → “Free Fire” (+ mono `config.gameBundleID`), **Alvo** → `assetindexer` (+ mono `config.target`). Rodapé mono 9.5: `deviceInfo.compatibilityText` (ex.: “worse_query · iOS 17.3.1 · pronto”).
  - `NeedsCarrier`: “Acesso pendente” + badge `CONFIGURAR` + botão “Escolher pasta” (mesmo fluxo da faixa de acesso). `!iosSupported`: “iOS não suportado” + badge `INDISPONÍVEL` + texto do mínimo suportado. `route == unknown`: “Rota indisponível” + “Verifique o acesso ou tente novamente.” + “Tentar novamente”.
- **Sair:** `EXActionButton` outline, altura 52, ícone `power` 18, texto “Sair”; `accessibilityLabel="Sair da conta"`. Toque → alerta de confirmação: título “Sair da conta?”, mensagem “Sua key e seu token serão removidos deste dispositivo.”, ações **Cancelar** (cancel) e **Sair** (destructive, branco; sem vermelho — `overrideUserInterfaceStyle = dark`, `tintColor = white`). Confirmar → `[EXSession.sharedSession logoutWithCompletion:]`; limpar estado local/Keychain (serviço), fechar modal, Root → Login com fade. Em falha de rede: o serviço limpa o Keychain localmente de qualquer forma (best effort) e volta ao Login; anunciar se necessário.
- **Rodapé:** “EXTERNAL IOS 1.0.0 (1) · Motor WQ Files · GPL-3.0” (mono 9.5, `.32`) + “Token e key protegidos no Keychain” com `lock.fill` 11 (11, `.52`).
- **Atualização:** pull-to-refresh + botão refresh do topo → `refreshWithCompletion:`; durante, spinner no botão; atualizar keyInfo/functions/deviceInfo quando `EXSessionDidChangeNotification` chegar; ao voltar do background (scene active) chamar refresh silencioso. Valores nunca hardcoded no app.
- **Privacidade:** key completa é permitida pelo contrato; se preferir privacidade, usar `maskedKey` (“ABCD-••••-WXYZ”) + botão “olho” para revelar — mas o mockup usa a completa + copiar. Nunca logar key/token (`NSLog` proibido); não usar UserDefaults para segredos.

### 6.11 Skeleton / carregamento (Início)
- Enquanto `session.state` ainda carrega e não há `functions`: topbar normal (pill “ATIVA” se já houver keyInfo, senão placeholder), título + lead, e ~4 cards skeleton (altura 104, raio 22, borda `.06`, fundo #101010→#090909): bloco 52×52 r16, 3 linhas (46% × 14, 70% × 10, pílula 34% × 16) e bloco 52×32 à direita, branco α .07; pulsação suave de opacidade 0.8→1.0 (1.6 s) só se não Reduce Motion. Abaixo: spinner 15 + “Carregando funções…” (12.5, `.52`). Tab bar visível; toggles inexistentes.
- `refresh` em andamento com cards já na tela: não trocar por skeleton; só spinner no botão do topo e toggles desabilitados.
- Falha de carregamento (`lastErrorMessage`): notice de erro com “Tentar novamente” (não deixar tela vazia); manter cards antigos se houver.

### 6.12 Alertas e toasts
- **Erro de injeção/restauração/refresh/logout:** alerta escuro monocromático 1 botão “ENTENDI” (`EXTheme presentAlertFrom:title:message:`), título “Não foi possível ativar” / “Não foi possível desativar” / “Não foi possível atualizar” / “Não foi possível sair”, mensagem = `error.localizedDescription` (PT-BR do serviço). Antes de mostrar, reverter UI para `EXSession` e limpar pending; anunciar com `UIAccessibility.postNotification(.announcement, ...)`.
- **Sair:** confirmação com 2 botões (ver 6.10).
- **Toast (task-74 / 1.2.4 — substitui a pílula escura):** `EXTheme.showToast:` — **cápsula branca compacta** de **32 pt** (raio 16, texto 12,5 semibold, ícone contextual 12,5, padding 13/6, sombra suave), **acima da tab bar** (`safeArea.bottom − 76`) — nunca atrás/sobre ela; visível 2,0 s, fade-in 0,22 s / out 0,18 s, Reduce Motion. **Idempotente:** 1 instância reutilizada, mesma mensagem em 1,2 s renova o timer **sem remover/recriar**, mensagem nova troca texto/ícone na mesma cápsula (geração/token). Confirmar “Acesso pronto” **uma vez**: no Início o banner vira “Acesso pronto” + pulso/announce (sem toast); na Conta (sem banner) 1 toast com guarda de 3 s. Nunca para sucesso de injeção (modal) nem para erro com alerta.
- **Sem** `UIAlertController` azul: forçar `overrideUserInterfaceStyle = .dark` e `tintColor` branco, ou usar o alerta do `EXTheme`.

---

## 7. Movimento e háptica

| Evento | Duração | Curva |
|---|---|---|
| Toggle on/off (knob/trilho) | 0.20–0.24 s | ease-in-out |
| Press de botão/card (scale .98–.99) | 0.12–0.18 s | ease-out |
| Entrada de tela (fade + 12 pt ↑) | 0.35–0.45 s | ease-out |
| Entrada de cards (stagger) | 0.045 s por card (máx. 8; fade + 10 pt ↑) | ease-out |
| Modal: scrim / card | 0.22 s / 0.32 s (scale .96→1 + 8 pt) | ease-out / spring leve (damping .86) |
| Busca/refresh spinner | 0.85 s por volta | linear |
| Skeleton pulse | 1.6 s | ease-in-out, auto-reverse |

- **`prefers-reduced-motion` iOS** (`UIAccessibilityIsReduceMotionEnabled`): partículas estáticas; sem stagger/translate/scale, só fade 0.15 s; toggle sem animação; modal só fade; spinner do sistema (não animar loops decorativos). Observar `UIAccessibilityReduceMotionStatusDidChangeNotification`.
- **Háptica:** `UIImpactFeedbackGenerator` light no toque do toggle/botão; `UINotificationFeedbackGenerator` success ao apresentar modal de sucesso, `.error` em falha; selection nos tabs. Preparar (`prepare`) antes de animar; respeitar “Haptics” do sistema (o gerador já respeita).
- **Sem** loops chamativos, bounce exagerado, parallax de toque, confete, sons. Partículas são o único movimento ambiente.
- Animar apenas `transform`/`opacity`/cores (sem reflow em loop).

---

## 8. Partículas brancas (`EXBackgroundView`)

**Implementação de referência já no repo:** `EXBackgroundView.{h,m}` (ios-ui) — compatível com os números abaixo. Fundo: camada `EXBackgroundView` atrás de todo o conteúdo ( `zPosition` inferior), `userInteractionEnabled = NO`, `isAccessibilityElement = NO` / `.accessibilityElementsHidden = YES`; `particlesEnabled` (default YES; pode pausar).

**Visual:** poeira branca em 2 planos + bokeh + constelações raras, sobre gradiente quase preto (topo halo branco .085 → transparente; canto inferior esquerdo .036). Sem estrelas coloridas, sem nebulosas, sem linhas grossas. A poeira passa por trás de cards, modais e tab bar (blur do modal pode suavizá-la).

**Parâmetros (mockups = implementação):**
- Densidade: `n = round(46 × sqrt(area / (390×844)))` → **46** no iPhone 390×844 (37 dust + 9 bokeh); ~92 em 834×1194; **máx. 130** em iPad grande. `dust = round(n×0.80)`; `bokeh = n − dust`. `EXMaxParticles = 160`.
- Dust: r **0.6–2.2 pt**, α **0.18–0.65**, sobe **5–14 pt/s** com sway senoidal (amp 2–6 pt, 0.16–0.48 rad/s), twinkle 0.5–1.8 rad/s; wrap-around com margem ~24 pt.
- Bokeh: r **3–7 pt**, α **0.08–0.22**, sobe 2–7 pt/s, sway lento, twinkle 0.2–0.5 rad/s; desenhado como gradiente radial suave (sem clipping duro).
- Constelações: até **2 linhas por dust**, distância ≤ **92 pt**, α ≤ **0.10** (proporcional a `1 − d/92`), traço 0.6–0.7 pt; contar poucas (≤14–18). Não ligar bokeh.
- Loop: `CADisplayLink` a **30 fps** (`preferredFramesPerSecond = 30`); `dt` real com clamp; atualizar posições e redesenhar em um único contexto/`CAShapeLayer` (evitar 100 `CALayer`s). Pausar quando o app não está ativo ou a view sai da janela; retomar ao voltar; invalidar no `dealloc`. Em Low Power Mode, manter 30 fps (sem linhas se necessário).
- **Reduce Motion:** desenhar **um frame estático** (mesma distribuição, sem twinkle), **sem** display link; observar mudança de ajuste. **Reduce Transparency:** nada muda nas partículas; superfícies viram sólidas.
- Partículas atrás do **Login** e do **Launch/overlay** também; a tela de launch do sistema é estática (asset) — a animação começa no `EXRootController`/`EXBackgroundView`.
- Mockups: canvas 2D com o mesmo seed/parâmetros (estático, `prefers-reduced-motion` no screenshot). Ver `ex-login-iphone.png`, `ex-home-iphone.png`.

**Fundo do app:** `EXDSBackground()` / `EXTheme.background` `#050505` + dois glows radiais em `CAGradientLayer`/`UIImage` (ou CSS equivalente): topo-central `rgba(255,255,255,.085)` (até 58%) e canto inferior esquerdo `.036`; vinheta suave nas bordas. `EXBackgroundView` deve preencher a tela inclusive safe areas.

---

## 9. Telas e fluxos

### 9.1 Root / Launch / auto-login (`EXRootController`)
Fluxo: `application:didFinishLaunching` → janela com `EXRootController` (fundo `#050505` + `EXBackgroundView`). Estados de `EXSession.state`:
- `Unknown/Loading`: overlay de launch em código (marca `EXBrandMarkView` 104 pt, wordmark 24/5.2, spinner + “Verificando acesso…”, partículas). Chama `restoreSessionWithCompletion:` no launch.
- `NeedsLogin`: mostrar `EXLoginViewController` (crossfade 0.3 s). Se veio de 401/403, mensagem de sessão expirada no banner do Login (vinda de `lastErrorMessage`); se não havia credenciais, Login limpo.
- `Authenticated`: mostrar `EXMainTabController` (Início selecionado). Se `warningMessage`, a Home mostra o notice.
- `Error` (auto-login falhou por rede, credenciais mantidas): manter visual de launch/erro com `lastErrorMessage` + botões “Tentar novamente” (restoreSession) e “Usar outra key” → Login. Nunca apagar credenciais automaticamente.
- Ao detectar `EXSessionDidChangeNotification` com troca de estado, Root faz a transição; nunca empilhar telas. Logout → `NeedsLogin` → Login (limpar campos/erros locais).
- Deep links/notificações: não existem. Sem splash de marca além do launch.

### 9.2 Login (`EXLoginViewController`)

> **Atualização task-34 (§15.10):** o Login vigente é o **minimalista** — apenas wordmark `EXTERNAL IOS` no topo + card centralizado com “Entre com sua key”, campo e botão. O layout/estados descritos abaixo são a **v1 (task-20, histórica)**; o que permanece é o comportamento de campo/erro/loading/teclado descrito em §15.10 e §6.7. Mockup vigente: `Design/Mockups/ex-login-minimal-iphone.png`; wireframe: `ex-login-minimal-wireframe.png`.
Layout (390×844; ver `ex-login-iphone.png`):
- status bar do sistema (light content) → margem 16 → **wordmark** `EXTERNAL IOS` 24 heavy tracking 5.5, centralizado no topo (~30 pt abaixo do safe top; 56 pt no iPad).
- ~50 pt abaixo: **card** (máx. 358 de largura, padding 24, raio 28, borda `.14`, gradiente `rgba(20,20,20,.88)→rgba(7,7,7,.92)` + blur de fundo, sombra ampla; brilho radial .08 no topo): `eyebrow` (linha + “ACESSO LICENCIADO”), `h1` “Acesse sua licença” 28–30 bold, lead “Use a key do PROXY REMOTE para liberar as funções externas no seu dispositivo.”, campo de key (§6.7), botão “Entrar” (+ seta → 18 à direita, gap 8), linha de segurança com cadeado 12: “Conexão protegida · sua key fica no Keychain”.
- Abaixo do card (22 pt): “Ainda não tem uma key? **Solicite ao seu revendedor.**” (13, `.52`; destaque branco).
- Rodapé no fundo: `EXTERNAL IOS · 1.0.0 (1)` mono 10 tracking 1.5 `.32`, acima do home indicator.
- Fundo: `EXBackgroundView` + 2 órbitas finas (r≈280/350 pt, α .05/.03) atrás do card + halo.
- **Não** há campo IPv4 (login só por key), nem hero/marketing, nem ícone no topo; o login é a única tela sem tab bar.
- Estados:
  - **idle**: campo vazio (placeholder mono), botão branco ativo.
  - **foco**: borda/anel do campo (§6.7); teclado sobe; conteúdo rola para manter campo+botão visíveis.
  - **loading**: botão spinner + “Entrando…”, desabilitado (fundo #EDEDED, texto α .72); campo desabilitado; return do teclado inativo; `accessibilityValue` “Entrando…”; anúncio.
  - **erro local (formato)**: mensagem inline “Digite sua key completa: XXXX-XXXX-XXXX.”; sem request; foco no campo.
  - **erro servidor**: banner inline (ícone alerta + `error.localizedDescription`, ex.: “Key inválida. Confira os 12 caracteres e tente novamente.”); campo com borda erro; botão reabilitado; foco no campo; haptic error; anúncio. Não limpar a key digitada.
  - **erro de rede/timeout**: mesmo banner com mensagem do serviço (“Não foi possível conectar…”); botão reabilitado (tentar novamente).
  - **auto-login falhou** (Root): banner no topo do card com “Não foi possível verificar sua sessão.” + detalhe; botão “Tentar novamente” (restoreSession) — e o formulário continua disponível para entrar com outra key.
  - `session.isBusy` durante login: desabilitar tudo que dispara login; não empilhar requests.
- Ao sucesso: `EXSession` salva key+token no Keychain (serviço); Root → Main. Não exibir modal aqui.

### 9.3 Início (`EXHomeViewController`)

> **Atualização task-34 (§15.10):** o lead “Uma função ativa por vez. Feche o Free Fire antes de ativar, trocar ou desativar.” foi removido; o pagehead vigente é eyebrow + título + micro-hint `Feche o Free Fire antes de ativar.` (1 linha). O restante (topbar, faixa de acesso, 8 cards, trust note, tab bar) segue este §9.3. Mockup vigente: `Design/Mockups/ex-home-minimal-iphone.png`.
Ordem vertical (`ex-home-iphone.png`):
1. status bar → topbar (§6.1): wordmark 15 + pill de status (`keyInfo.statusText.uppercase`, mock “ATIVA”) + refresh 44.
2. `pagehead`: `eyebrow` “FUNÇÕES EXTERNAS” (linha 16 + texto 11 semibold tracking 1.6 `.52`) → `h1` “Escolha sua função” (30 bold; iPad 36) → lead “Uma função ativa por vez. Feche o Free Fire antes de ativar, trocar ou desativar.” (14, `.68`, máx. 340).
3. **Faixa de acesso** (§6.5) — derivada de `EXSession.accessState`; no mock “Acesso pronto” + “Container e assetindexer do Free Fire localizados.” + tag PRONTO.
4. **Lista de 8 cards** (`EXFunctionCardView`), na ordem de `session.functions` (sort_order 101..108): sempre os 8, mesmo bloqueados; 1 coluna iPhone / 2 colunas iPad (gap 14). Card 1 (mock) ativo: HS ALTO.
5. Trust note (11.5 `.52`, centralizada, cadeado 12): “O arquivo original do Free Fire é preservado e restaurado ao desativar.”
6. (scroll) → tab bar flutuante (Início ativo).
- **Pull-to-refresh** (`UIRefreshControl` branco) + botão refresh → `refreshWithCompletion:`; spinner no botão; não duplicar requests; ao receber `EXSessionDidChangeNotification`, atualizar todos os cards, pill, faixa de acesso e função ativa.
- **Estados dos cards** (fonte: `EXFunctionInfo`): active → ATIVA + toggle on + nota; available → DISPONÍVEL + toggle off; `!available` + `maintenance` → EM MANUTENÇÃO (cadeado, bloqueado); `!available` + asset nil → AGUARDANDO PUBLICAÇÃO (cadeado, bloqueado). `stateText`/`blockedReasonText` do modelo podem ser usados em uppercase. Bloqueado: toggles `enabled=NO` (UX: ao tocar no card bloqueado, nada; optional toast/announce com `blockedReasonText`; não abrir ação).
- **Fluxo Ativar** (toggle ou toque no card disponível e desligado):
  1. guardar `pendingFunctionID`, limpar erro anterior, haptic leve; UI: card alvo busy (spinner no trilho + badge “ATIVANDO…”), **todos** os toggles desabilitados (.35); card ativo atual continua ATIVA; faixa de acesso (se não Ready → não iniciar; botão já desabilitado).
  2. `[EXSession.sharedSession activateFunctionWithID:id completion:^(BOOL success, NSError *error){...}]` — o serviço faz POST, download, validação SHA-1/tamanho, backup, `wq_write`, verificação; só retorna `success=YES` após verificar.
  3. sucesso: limpar pending; atualizar cards com `session.functions`/`activeFunctionID`; haptic success; **apresentar `EXSuccessModal` “INJETADO COM SUCESSO”** com o nome do card e chip ARQUIVO VERIFICADO.
  4. falha: limpar pending; recarregar estado real (cards voltam ao estado anterior — toggle reverte); haptic error; alerta “Não foi possível ativar” + `error.localizedDescription`; nunca modal; anunciar. Se erro for 401/403, `EXSession` muda para `NeedsLogin` e Root leva ao Login.
  - Troca (outra função já ativa): mesmo fluxo com o alvo B; card A continua ATIVA até sucesso; backend reverte em falha (serviço garante); ao sucesso A fica disponível e B ativa; modal com nome de B. Não pedir confirmação extra (o lead pede fluidez); a UI já avisa “Feche o Free Fire” e “uma por vez”.
- **Fluxo Desativar** (toggle ou toque no card ativo): `pendingDeactivation=YES`; card ativo busy com “DESATIVANDO…” e spinner; todos os toggles desabilitados; chama `deactivateFunctionWithCompletion:`; sucesso → card(s) para disponível, nenhum ativo; modal **“DESATIVADO COM SUCESSO”** + chip ORIGINAL RESTAURADO; falha → alerta “Não foi possível desativar”, card ativo permanece, estado real recarregado.
- **Acesso:** se `accessState != Ready`: faixa com spinner/aviso/ação; toggles desabilitados (opacidade .45, `enabled=NO`); `needsCarrierSetup` → botão “Escolher pasta”; `NeedsAccess/Error` → “Tentar novamente”. Após sucesso do picker/preparo, `EXSessionDidChangeNotification` atualiza e libera.
- **Avisos:** `warningMessage` → notice attention acima da lista (com dispensar); `lastErrorMessage` autenticado → notice error com “Tentar novamente”; não usar alerts para avisos não fatais.
- **Ativar enquanto carrega/refresh:** desabilitado (`session.isBusy` ou lista vazia). Carregando inicial: skeleton (§6.11). Erro inicial: notice + retry, sem lista vazia.
- **Card em manutenção ativo** (se o servidor colocar state maintenance com a função ainda ativa): card mantém `.is-active` + aviso? O contrato diz `available=false`; se `active=true && !available`, badge deve mostrar “ATIVA · EM MANUTENÇÃO”/aviso e permitir desativar (toggle on) — o serviço cuida. Especificar: prioridade `active` para o toggle; badge “ATIVA” + notice/“EM MANUTENÇÃO” (pode mostrar badge “EM MANUTENÇÃO” ao lado e manter toggle on para permitir desligar). Ver `blockedReasonText`.
- **Acessibilidade:** ordem VoiceOver: wordmark/status → refresh → título/lead → faixa de acesso → cards (cada card = 1 elemento com label “HS ALTO, Headshot alto”, value “Ativa, injetada e verificada” / “Disponível” / “Bloqueada, aguardando publicação”; o toggle é um elemento separado com label “Ativar/Desativar HS ALTO”, value Ligado/Desligado) → tab bar. Ao terminar busy/erro, `UIAccessibilityLayoutChangedNotification`/announce. Anúncio de sucesso já é o modal.

### 9.4 Modais de sucesso (`EXSuccessModal`)
> **SUPERSEDED pela §15.22 (task-77):** notificação in-app no topo (`EXNotificationBanner`).
Ver §6.9. Dois conteúdos:
- **INJETADO COM SUCESSO** — título em 2 linhas; corpo com o nome da função; chip `ARQUIVO VERIFICADO`; icone check.
- **DESATIVADO COM SUCESSO** — título em 2 linhas; corpo “O arquivo original foi restaurado e verificado. O Free Fire voltou ao estado normal.”; chip `ORIGINAL RESTAURADO`; ícone de seta circular.
Apresentação: sobre a tela atual (Início), com scrim + blur; tab bar e conteúdo atrás inertes. Sem `UIAlertController` (é um card custom). Botão **FECHAR** e ×. Dismiss devolve foco e a Home já está atualizada. Se `session.warningMessage` existir após fechar, mostrar notice. Em iPad, card 420 de largura; centralizado; mesmo layout. Não mostrar em logout/login/erro.

### 9.5 Conta (`EXAccountViewController`)
Layout (`ex-conta-iphone.png`, iPad 2 colunas em `ex-conta-ipad.png`): statusbar → topbar (pill ATIVA + refresh) → `eyebrow` CONTA → `h1` Conta → lead “Licença, dispositivo e rota de acesso em um só lugar.” → 16 pt → painéis: Licença, Função ativa, Dispositivo, Compatibilidade, botão Sair, rodapé → tab bar (Conta ativo). No iPad: coluna esq. Licença + Função ativa + Sair; dir. Dispositivo + Compatibilidade + rodapé. Detalhes e campos em §6.10; valores sempre de `EXKeyInfo`, `EXDeviceInfo`, `EXAppConfig`, `activeFunctionID`/`functionWithIdentifier`. Pull-to-refresh + refresh; atualizar com notificações da sessão. Botão copiar key → `UIPasteboard.generalPasteboard.string = keyInfo.key` (sem logs) + toast “Key copiada” + haptic; nunca colocar a key em logs. “Trocar” → aba Início. “Sair” → confirmação → logout. Estados: sem função ativa; key pendente/expirada/revogada (badge e textos do modelo; `Sair` ainda disponível); rota indisponível/needsCarrier; atualizando.

### 9.6 iPad e rotação
- Regular width (≥ 600–700 pt): margem 24, `contentMaxWidth 980` centralizado; Início em grid 2 colunas; Conta 2 colunas; Login card 430; modal 420; tab bar 244 centralizada (mesma pílula); tipografia de título 36; lead 15.
- iPad split view/compact: cair para o layout iPhone (1 coluna, margem 16) quando a largura < 700.
- Suportar portrait e landscape (scroll); não fixar orientação; `UISupportedInterfaceOrientations` é do Info.plist (ios-core). Safe areas sempre.

---

## 10. Acessibilidade

- **Contraste:** texto principal `#fff` sobre `#050505` ≈ 20:1; secundário `.68` ≈ 9:1; terciário `.52` ≈ 5,5:1 (ok para ≥11 pt); `.46` (badge bloqueado) ≈ 4,5:1 — usar só em bold ≥10,5; `.36`/`.30` **não** para informação essencial. Texto preto sobre branco ≈ 20:1. Nunca cor como único sinal (ícone + texto em badges; toggle tem posição + valor; erro tem ícone + texto).
- **Alvos de toque:** ≥ 44×44 pt em todos os controles (toggle hit 56×44; refresh/copiar/× 44; tabs ≥48×96; botões 52–54; campo 56; “Trocar” hit 44).
- **Dynamic Type:** `EXTextStyle`/`EXLabel` + tetos (§4); layout cresce, nunca trunca nomes/valores; permitir quebra de título em 2 linhas; modais/contas podem rolar; testar AX3/AX5 e Bold Text; ícones/toggles não escalam; tab bar/labels fixos. `adjustsFontForContentSizeCategory` para textos custom.
- **VoiceOver (PT-BR):** labels claros e completos; cards agrupados com valor de estado; toggle separado com label de ação, value e hint; botões só-ícone com label; modal `accessibilityViewIsModal`, foco no título ao abrir, foco de volta ao fechar (`UIAccessibilityLayoutChangedNotification`), `screenChanged`; anúncios de loading/erro/sucesso via `UIAccessibility.postNotification`; ordem de leitura = visual; wordmark `.header`; imagens decorativas (ícones de função, partículas, órbitas, medalhão) `accessibilityElementsHidden` (o nome/estado está no texto); progressbar com valor; chip decorativo pode ser lido ou ocultado.
- **Reduce Motion:** partículas estáticas (sem display link/twinkle), sem parallax/scale/stagger; transições só fade curto; spinner do sistema permitido; observar mudança em runtime.
- **Reduce Transparency:** remover blur/`UIVisualEffectView` (cards/modais/tab bar ficam sólidos com α ≥ .92 e borda mais forte); partículas mantêm-se.
- **Increase Contrast / Differentiate Without Color:** bordas e textos secundários mais fortes (usar `strokeStrong`/branco .85); badges ganham borda 1,5; foco mais espesso. **Bold Text:** aplicar trait bold aos estilos.
- **Teclado/Switch Control:** ordem de foco lógica (fields, botões, toggles, tabs); `canBecomeFocused` natural; foco visível (anel); Enter no campo envia; Escape fecha modal? (opcional; `accessibilityPerformEscape` → FECHAR).
- **Landscape/zoom:** sem scroll horizontal em nenhum tamanho; conteúdo com scroll; hit areas sem sobreposição (mínimo 8 pt entre alvos).
- **Idioma:** PT-BR em todo o app; `accessibilityLanguage = @"pt-BR"` (ou `CFBundleDevelopmentRegion`); não usar abreviações sem explicação (“HS” é nome do produto).
- **Privacidade:** key/token nunca em logs/UserDefaults; ao mascarar, VoiceOver lê a versão mascarada; ao copiar, toast.

---

## 11. Especificação de implementação (UIKit Objective-C, sem Swift novo)

### 11.1 Classes e arquivos (donos conforme contrato)

| Arquivo (`external-ios/`) | Dono | Conteúdo |
|---|---|---|
| `EXTheme.{h,m}` | ios-ui | **já existe**: paleta, `EXTextStyle`, `EXLabel`, `EXSurfaceView`, `EXBadgeView`, `EXActionButton`, `EXIconButton`, `EXBrandMarkView`, `EXNoticeView`, alerta/toast/háptica. Fonte dos tokens no código. |
| `EXBackgroundView.{h,m}` | ios-ui | **já existe**: campo de partículas (CADisplayLink 30 fps, Reduce Motion, pausa). |
| `EXRootController.{h,m}` | ios-ui | janela/raiz, launch overlay, auto-login, transições Login ↔ Main, logout. |
| `EXLoginViewController.{h,m}` | ios-ui | tela de Login (§9.2). |
| `EXMainTabController.{h,m}` | ios-ui | tab bar flutuante Início/Conta (§6.8). |
| `EXHomeViewController.{h,m}` | ios-ui | Início, faixa de acesso, lista, toggles, refresh (§9.3). |
| `EXFunctionCardView.{h,m}` | ios-ui | card + tile + badges + toggle custom + estados (§6.2, §6.3, §6.4). |
| `EXAccountViewController.{h,m}` | ios-ui | Conta (§6.10, §9.5). |
| `EXSuccessModal.{h,m}` | ios-ui | modal de sucesso (§6.9, §9.4). |
| `EXServices.h` + `EXAPIClient`, `EXSession`, `EXModels`, `EXDeviceInfo`, `EXKeychain`, `EXInjector` | ios-core | **já existem**: estado, login, refresh, activate/deactivate, access, com completions na main thread e notificações. |
| `main.m`, `build.sh`, `Info.plist`, entitlements | ios-core | trocar fábrica do root para `[EXRootController new]`; `-I Design`; `Icons/*.png`; launch imageset/colorset; etc. |
| `Design/**`, `icons/**`, `EXTERNAL-DESIGN.md` | design | este pacote. |

### 11.2 Ligação com os serviços (obrigatório usar; não duplicar lógica)

- **Estado:** observar `EXSessionDidChangeNotification` (e `EXAccessStateDidChangeNotification`) e re-renderizar a partir de `EXSession.sharedSession`: `state`, `keyInfo`, `functions` (8, ordenados), `activeFunctionID`, `activeAsset`, `config`, `deviceInfo`, `accessState`, `accessTitle`, `accessDetail`, `needsCarrierSetup`, `isBusy`, `isPreparingAccess`, `lastErrorMessage`, `warningMessage`, `hasStoredCredentials`. Não guardar cópias próprias como fonte de verdade; usar `functionWithIdentifier:` para achar a função ativa.
- **Login:** `loginWithKey:completion:`; `restoreSessionWithCompletion:` no launch; `refreshWithCompletion:`; `logoutWithCompletion:`.
- **Ativar/desativar:** `activateFunctionWithID:completion:` / `deactivateFunctionWithCompletion:`. O serviço já faz POST → asset → backup → `wq_write` → verificação → rollback do backend; **só** `success=YES` → modal. Em `NO`, usar `error.localizedDescription` e recarregar estado (o serviço já reverteu quando possível; se `EXErrorUserInfoRollbackFailedKey`, o alerta deve ser explícito — usar a mensagem do erro).
- **Acesso:** `accessState`/`needsCarrierSetup`; `requestCarrierSetupFromViewController:completion:` (picker “No Meu iPhone”); `prepareAccessWithCompletion:` para retry. Enquanto `accessState != Ready`, não iniciar ativação (toggle desabilitado).
- **Avisos:** `warningMessage` → notice + `clearWarningMessage`; `lastErrorMessage` → banner/alerta + `clearLastError`.
- **Não** chamar `EXAPIClient`/`EXKeychain`/`EXInjector` diretamente na UI; tudo via `EXSession`. Não logar segredos. Completions/notificações já vêm na main thread — atualizar UI direto (ou `dispatch_async(main)` por segurança).
- **Threading:** UI na main; trabalho pesado do serviço já é assíncrono; não bloquear.
- **Memória:** remover observers no `dealloc`; blocks `weakSelf`; não reter modal/telas após dismiss.

### 11.3 Fluxo de estado sugerido (UI)

```
EXSession.state == Loading/Unknown → Launch overlay (Root)
EXSession.state == NeedsLogin      → EXLoginViewController (+ banner se lastErrorMessage)
EXSession.state == Error           → Launch/erro com “Tentar novamente” + “Usar outra key”
EXSession.state == Authenticated   → EXMainTabController:
    Início: 8 EXFunctionCardView (session.functions)
            local: pendingFunctionID (NSString*), pendingDeactivation (BOOL), lastActionError?
            accessState != Ready || isBusy → toggles disabled
            toggle on  → pendingFunctionID = fn.identifier; [session activate...]
            toggle off → pendingDeactivation = YES; [session deactivate...]
            completion success → modal (injetado / desativado); state = session.functions
            completion failure → pending=nil; alerta(error.localizedDescription); re-render
    Conta: keyInfo, deviceInfo, config, activeFunctionID → painéis
```

- **Pending vs `isBusy`:** `session.isBusy` pode ficar YES durante reconcile/refresh; para o card spinner/badge “ATIVANDO…” usar o `pendingFunctionID` local (setado imediatamente antes de chamar o serviço e limpo no completion); para desabilitar tudo: `session.isBusy || pendingFunctionID || pendingDeactivation || accessState != Ready || state != Authenticated`.
- **Atualização:** a cada notificação, comparar `activeFunctionID`/`functions` e atualizar cards por identidade (não recriar a lista inteira a cada notificação para preservar scroll/foco). Recriar apenas se a contagem/ordem mudar; melhor manter 8 `EXFunctionCardView` e chamar `configureWithFunction:`.
- **Scroll:** `UIScrollView` vertical com `contentInset.bottom = 108 + safe.bottom`; `contentInsetAdjustmentBehavior = always` (ou manual); tab bar fora do scroll (overlay no `EXMainTabController`).
- **Teclado:** no Login, `UIScrollView` + ajuste por notificação de teclado (`UIKeyboardWillChangeFrameNotification`) ou `keyboardLayoutGuide`; campo primeiro responder; return → login.
- **Transições:** Root troca child VCs com crossfade 0.3 s; tab troca conteúdo sem animação/`UIView.transition` crossDissolve 0.15 s; modal em `UIWindow`/`overFullScreen` com `transitionStyle` custom ou `UIView.animate`.
- **Acessibilidade do modal:** apresentar em uma `UIWindow` acima (ou `presentViewController:animated:NO` + `modalPresentationStyle = overFullScreen`, `modalTransitionStyle = crossDissolve`); view de scrim com `accessibilityViewIsModal = YES` na raiz; `UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, titleLabel)`; ao fechar, `UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, triggerControl)`.
- **Sons:** não há som; só háptica.

### 11.4 Reuso dos componentes EXTheme (nomes reais)

- Textos: `EXLabel` + `EXTextStyle` (`Wordmark`, `Display`, `Title`, `CardTitle`, `Body`, `Callout`, `Caption`, `Eyebrow`, `Badge`, `Button`, `MonoValue`, `MonoSmall`, `Metric`) + `tracking`, `uppercaseText`, `maximumScale`, `basePointSize`, `lineSpacing`.
- Superfícies: `EXSurfaceView` (`Card`, `CardActive`, `Inset`, `Banner`, `Field`, `TabBar`).
- Badges: `EXBadgeView` (`Neutral`, `Outline`, `Solid`, `Muted` + `symbolName`).
- Botões: `EXActionButton` (`Primary`, `Secondary`, `Outline`, `Quiet`; `compact` 44; `loading`, `loadingTitle`); `EXIconButton` (`symbol`, `accessibilityLabel`, `loading`).
- Marca: `EXBrandMarkView` (desenha o monograma/retícula com Core Graphics — use no Launch overlay e onde precisar da marca; não usar imagem).
- Avisos: `EXNoticeView` (`Neutral/Attention/Error/Success`, `configureWithSymbol:title:message:actionTitle:`, `onAction`, `setSpinning:title:message:`).
- Feedback: `EXTheme.hapticSelection/Success/Error`, `presentAlertFrom:title:message:`, `showToast:inView:`, `announce:`; `EXTheme.symbolNamed:fallback:pointSize:weight:`.
- O **toggle** e a **tab bar** podem ser custom (`CALayer`/`UIView`) já que `EXTheme` não traz um toggle custom (não usar `UISwitch` padrão).
- `Design/EXDesignTokens.h` é opcional: serve como referência numérica para novos componentes/QA (`EXDSColor*`, `EXDSFont*`, `EXDSDust*`, `EXDSDuration*`, `EXDSFunctionID*`, `EXDSFunctionIconAsset()`). Não editar `EXTheme` para incluir; pode-se importar o header com `-I Design` (ios-core).
- **SF Symbols** (fallbacks existem no `symbolNamed:fallback:`): `house`/`house.fill`, `person`/`person.fill`, `arrow.clockwise`, `key.fill`, `lock.fill`, `checkmark`, `xmark`, `doc.on.doc`, `checkmark.shield.fill`, `iphone`, `power`, `sparkles`, `arrow.right`, `chevron.right`, `exclamationmark.triangle.fill`, `info.circle`, `arrow.counterclockwise`, `scope`.
- **Assets:** ícones das funções `[UIImage imageNamed:@"Icons/<identifier>"]` (ou `imageWithContentsOfFile`), fallback `scope`; som de nada; logo/launch via imageset.

### 11.5 Ordem de implementação sugerida (ios-ui)
1. `EXTheme`/`EXBackgroundView` (já feito) → conferir tokens vs este doc.
2. `EXFunctionCardView` (tile, textos, badge, toggle, estados active/available/locked/busy; acessibilidade).
3. `EXSuccessModal` (2 variantes; overlay; a11y; animação; Reduce Motion).
4. `EXLoginViewController` (campo formatado, loading/erro, teclado; visual).
5. `EXHomeViewController` (lista, access strip, refresh, fluxos de toggle, alerts, notices, skeleton).
6. `EXAccountViewController` (painéis, copiar key, trocar, sair, refresh).
7. `EXMainTabController` + `EXRootController` (tab bar, auto-login, transições, launch overlay).
8. Build no Mac (`ios-core`/infra): incluir `Design/Icons/*.png`, `-I Design`, `EXLaunchLogo.imageset`, `EXLaunchBackground.colorset`, `UILaunchScreen`, `UIUserInterfaceStyle=Dark`; rodar em device/Simulator; QA visual contra `Design/Mockups/`.

---

## 12. Textos (PT-BR) — strings de referência

| Contexto | Texto |
|---|---|
| Wordmark | `EXTERNAL IOS` |
| Login eyebrow / título / lead | `ACESSO LICENCIADO` · `Acesse sua licença` · `Use a key do PROXY REMOTE para liberar as funções externas no seu dispositivo.` |
| Login campo / ajuda / botão | `KEY DE ACESSO` · `12 caracteres` · `XXXX-XXXX-XXXX` · `Entrar` · (loading) `Entrando…` |
| Login segurança / nota / rodapé | `Conexão protegida · sua key fica no Keychain` · `Ainda não tem uma key? Solicite ao seu revendedor.` · `EXTERNAL IOS · 1.0.0 (1)` |
| Login erros (exemplos; usar `localizedDescription`) | `Digite sua key completa: XXXX-XXXX-XXXX.` · `Key inválida. Confira os 12 caracteres e tente novamente.` · `Não foi possível conectar. Verifique sua internet e tente novamente.` |
| Início | eyebrow `FUNÇÕES EXTERNAS` · `Escolha sua função` · `Uma função ativa por vez. Feche o Free Fire antes de ativar, trocar ou desativar.` |
| Acesso | `Acesso pronto` · `Container e assetindexer do Free Fire localizados.` · `PRONTO` · `Preparando acesso…` · `Acesso necessário` · `Escolher pasta` · `Tentar novamente` |
| Cards | `ATIVA` · `DISPONÍVEL` · `AGUARDANDO PUBLICAÇÃO` · `EM MANUTENÇÃO` · `ATIVANDO…` · `DESATIVANDO…` · `Injetada e verificada` |
| Nota de confiança | `O arquivo original do Free Fire é preservado e restaurado ao desativar.` |
| Modal injetado | `INJETADO COM SUCESSO` · `{nome} foi injetado e verificado no Free Fire. Abra o jogo para aplicar.` · `ARQUIVO VERIFICADO` · `FECHAR` |
| Modal desativado | `DESATIVADO COM SUCESSO` · `O arquivo original foi restaurado e verificado. O Free Fire voltou ao estado normal.` · `ORIGINAL RESTAURADO` · `FECHAR` |
| Alertas | `Não foi possível ativar` · `Não foi possível desativar` · `Não foi possível atualizar` · `Não foi possível sair` · `ENTENDI` |
| Conta | `CONTA` · `Conta` · `Licença, dispositivo e rota de acesso em um só lugar.` · `LICENÇA` · `FUNÇÃO ATIVA` · `DISPOSITIVO` · `COMPATIBILIDADE` |
| Conta — licença | `Sua key do PROXY REMOTE · toque para copiar` · `VÁLIDA ATÉ` · `Plano de {n} dias` · `Ativada em {data}` · `{n}% restante` · `Copiar key` · `Key copiada` |
| Conta — ativa | `HS ALTO` · `Injetada e verificada` · `Trocar` · `Nenhuma função ativa` · `Escolha uma função na aba Início.` |
| Conta — dispositivo | `Modelo` · `Identificador` · `iOS` · `Aplicativo` · `build {n}` |
| Conta — compatibilidade | `COMPATÍVEL` · `Ambiente compatível` · `Rota de acesso detectada e ativa neste dispositivo.` · `Rota de acesso` · `iOS mínimo` · `Jogo` · `Alvo` · `Free Fire` · `assetindexer` |
| Conta — sair / rodapé | `Sair` · `Sair da conta?` · `Sua key e seu token serão removidos deste dispositivo.` · `Cancelar` · `EXTERNAL IOS 1.0.0 (1) · Motor WQ Files · GPL-3.0` · `Token e key protegidos no Keychain` |

Notas: versões de app/build vêm de `EXDeviceInfo` (`appVersion`, `appBuild`) — não fixar “1.0.0” no UI; o mock é ilustrativo. Datas em `pt_BR` (`dd/MM/yyyy` / `HH:mm`), como `EXKeyInfo.expiresAtText`. Nome da função no modal = `EXFunctionInfo.name`.

---

## 13. Validação desta entrega (task-20)

**Feito (design):**
- `Design/Mockups/**`: 13 mockups @2x + `ex-overview.png`; conferidos visualmente (iPhone 390×844, iPad 834×1194; scroll completo de Início/Conta; estados busy/loading/erro/logout; 2 modais; launch).
- Ícone novo: 3 PNGs 1024 (RGB/RGB/L) gravados em `icons/`; `Design/Icon/AppIcon-preview.png` mostra 180/120/64/44/29 px + default/dark/tinted; `generate_app_icons.py` determinístico; `icons/src/make_appearance_icons.py` atualizado (atalho).
- 8 ícones: 8 SVG + 24 PNG (64/128/192, RGBA, cantos transparentes, checagem automática no `export_pngs.py`); `manifest.json`; `Design/Mockups/function-icons-preview.png` (72/34/28/22 px + card ativo); README.
- Launch: `EXLaunchLogo.png/@2x/@3x` 360×300/720×600/1080×900 RGBA transparente; `EXLaunchLogo.imageset` + `EXLaunchBackground.colorset`; `EXLaunchMark.svg`; `logo.html`; README; mock `ex-launch-iphone.png`.
- `EXDesignTokens.h`: header C/ObjC válido (só UIKit); valores alinhados ao `EXTheme` onde coincidem (wordmark 24/heavy/5.5, scrim .78, raios/margens).
- Sem CDN, fontes externas, cores fora da paleta ou emojis em `Design/**`; preview HTML autocontido (`Design/preview/external-ios-preview.html`).
- Não tocados: `main.m`, `EX*.m/.h` de serviço/UI, `build.sh`, `Info.plist`, backend, `proxyremote/**`.

**Não coberto (fora do alcance Windows):** compilação Xcode/actool, execução real no iOS, VoiceOver/Haptic/CoreAnimation reais (validar no Mac/device), aparência exata com SF (mockups usam Segoe UI), backend real (mockups usam os seeds/valores de exemplo), revisão final de build/entitlements (ios-core/infra), deploy (lead).

**Checklist rápido para a ios-ui:**
- [ ] Usar `EXTheme`/`EXSession` (sem duplicar lógica); `EXFunctionCardView` com 8 estados; toggle custom com hit 44 e a11y.
- [ ] Modal só após `success==YES`; variantes com os títulos exatos; `accessibilityViewIsModal`; foco; Reduce Motion.
- [ ] Login: campo formatado, loading “Entrando…”, erros inline/alerta, teclado, auto-login/retry.
- [ ] Início: access strip conforme `EXAccessState`; toggles bloqueados quando `accessState != Ready`/busy; refresh+pull; skeleton; warning/error notices.
- [ ] Conta: todos os campos de `EXKeyInfo`/`EXDeviceInfo`/`EXAppConfig`; copiar key; trocar; sair (confirmação); progressbar acessível.
- [ ] iPad: 2 colunas, margem 24, max 980, tab bar central; compact → 1 coluna.
- [ ] Reduced Motion/Transparency/Increase Contrast/Bold Text; contraste ≥ AA; alvos ≥44.
- [ ] Assets: `[UIImage imageNamed:@"Icons/<id>"]` + fallback `scope`; `EXLaunchLogo`/`EXLaunchBackground`; `-I Design` opcional.
- [ ] Rodar no device: iPhone 390×844, 360×800, iPad 834×1194, landscape; comparar com `Design/Mockups/`.

---

## 14. Pendências / handoff

- **ios-ui:** implementar telas/classes restantes sobre `EXTheme`/`EXBackgroundView` e `EXServices`; usar `Design/Mockups/` + este doc; `EXDesignTokens.h` disponível.
- **ios-core:** incluir `Design/Icons/*.png` em `$APP/Icons/`; `-I external-ios/Design`; `EXLaunchLogo.imageset` + `EXLaunchBackground.colorset` no catálogo/`UILaunchScreen`; `UIUserInterfaceStyle=Dark`; build no Mac; validar que os 3 AppIcon são os novos.
- **lead:** integração, build final/entrega, deploy; pode usar `Design/Mockups/ex-overview.png` no relatório.
- **README/root:** menções antigas a “4 funções”/ícone do WQ Files (nos arquivos de build/README do fork) devem ser atualizadas por quem for dono; `EXTERNAL-README.md` é do ios-core. Nenhum arquivo de código foi tocado por design.
- Sem pendências de design bloqueantes. Se o `EXTheme` evoluir (ex.: toggle próprio), manter os valores/estados deste doc.

---

---

## 15. HOTFIX (task-29) — textos invisíveis, ícones faltando e travamento

**Relatos no iPhone real (build 1.0.0, run 50412952857):** “travando bastante e bugado, os textos não aparecem”; depois: **“aparece os ícones etc., alguns só, mas não todo; os nomes não aparecem; e trava muito na navegação.”**
**Método:** auditoria estática do código em `external-ios/` (EXTheme, EXBackgroundView, EXRootController, Login, Home, Account, MainTab, FunctionCard, SuccessModal, EXSession/EXModels) contra este spec + cálculo de contraste WCAG. **Sem screenshots do simulador** no momento do fechamento (task-27/infra ainda gerando; só havia build simulado fake em `.tmp_simcheck`). Nenhum `.m/.h`/build foi editado por design; o que depende de runtime está marcado como **hipótese a confirmar no simulador**.
**Novos artefatos desta task:** `Design/UIIcons/**` (17 glifos vetoriais próprios + 51 PNGs + `manifest.json`, fallback de SF Symbols), constantes `EXDSHotfix*` em `Design/EXDesignTokens.h`, esta seção.

### 15.1 Veredito rápido — ordem de ataque

| # | Achado | Severidade | Onde | Ação |
|---|---|---|---|---|
| F1 | `EXLabel` é a única classe de texto dos nomes e reconstrói `attributedText` a partir de `self.textColor` dentro de overrides de `setTextColor:`/`setTextAlignment:`/`setLineBreakMode:`; se o UIKit/iOS 26 mexer nessas propriedades ao aplicar o attributed string, o texto pode ser limpo/ficar com cor errada. Não há prova estática; **é o principal suspeito de “só ícones aparecem”.** | **P0** | `EXTheme.m:316-499` (`setTextColor` 426, `setTextAlignment` 432, `setLineBreakMode` 438, `ex_rebuild` 461-497) | aplicar o *fallback seguro* de `EXLabel` (§15.3) e validar no simulador; tornar `setText:`→`plainText` |
| F2 | Vários stacks verticais com `alignment = Leading` contêm `EXLabel` multilinha (`numberOfLines=0`) **sem largura definida** → altura intrínseca de 1 linha no momento do wrap; nomes/descrições podem ser cortados/colapsar. O modal (Center + width explícito) é o único caso modelar. | **P0/P1** | `EXFunctionCardView.m:492` (`_textStack`), `EXTheme.m:1499` (`EXNoticeView`), `EXHomeViewController.m:130` (`EXAccessBannerView`), `EXAccountViewController.m:542,671,721,1142` | trocar para `UIStackViewAlignmentFill` (ou `label.widthAnchor == stack.widthAnchor`) + `preferredMaxLayoutWidth`; testar AX |
| F3 | **Nenhum overlay cobre os textos no fluxo normal** (ordem de camadas ok, ver §15.4). Mas `_launchView` fica **acima** de `_containerView` e permanece visível se `EXSession` ficar em `Loading/Unknown` → tela de launch para sempre (só marca + wordmark + “Verificando acesso…”), o que parece “travado e sem textos”. | **P0** (estado) | `EXRootController.m:86-140, 324-346, 293, 374, 393`; `EXSession` (task-26) | fallback de timeout no Root (≤10 s → erro + “Tentar novamente”/“Entrar com outra key”); `_launchView.hidden=YES` + `bringSubviewToFront:_containerView` ao mostrar Login/Main; log de estado |
| F4 | Custo do fundo: `CADisplayLink` 30 fps + `drawRect` full-screen (780×1688=5,3 MB/frame, ~158 MB/s), **4 CGGradientRefs novos por frame**, 9 bokeh radiais, 74 fills de dust, O(n²) de constelações; `NSRunLoopCommonModes` continua durante scroll. Somado a **blur** (tab bar + modal full-screen) e sombras brancas grandes → travamento forte na navegação. | **P0** | `EXBackgroundView.m:236-272, 276-422`; `EXMainTabController.m:173-196`; `EXSuccessModal.m:240-250` | **default iPhone = fundo estático** (bake 1×) + remover blur (scrim sólido) e reduzir sombras — §15.5; se animar, `CAEmitterLayer` ≤16 partículas |
| F5 | SF Symbols: 17 nomes usados, todos legados/seguros (SF Symbols 1–2; iOS 13/14+), então nome inválido em iOS 18/26 **não** explica sozinho “alguns ícones”; porém quase todos chamam `fallback:nil` e `symbolNamed:` devolve `nil` em silêncio; `UIImageView` com `contentMode=Center` e lado = pointSize pode **cortar** o glifo. | P1 | `EXTheme.m:163-175`; `EXTheme.m:1280` etc.; `EXAccountViewController.m:1180,1190` | usar o fallback próprio `Design/UIIcons/**` e `ScaleAspectFit`/views ≥ pointSize×1.35 — §15.6 |
| F6 | Textos informativos abaixo de 4,5:1: `.32–.44` (rodapés, “12 caracteres”, “ACESSO LICENCIADO”, eyebrow do modal, `compatFoot`, descrição de card bloqueado). Não somem, mas ficam quase ilegíveis no brilho do sol/baixa visão. | P1 | ver tabela §15.3 | subir para ≥ `.52` (texto) / `.46` (micro bold) |
| F7 | `ex_showLoginWithMessage:` retorna cedo se já está em Login → mensagem nova (ex.: sessão expirada) não atualiza o banner; `_launchErrorStack.widthAnchor=360 @999` conflita com margens ≥24 em 390/360 (quebra constraint, log). | P2 | `EXRootController.m:371, 235, 254-257` | remover early-return se mensagem mudou; largura `<= view - 48` |
| F8 | Duplicação de sombra/glow em texto: `_launchBrand`, `brand` do Login (layer.shadow branco r16/17), tile ativo (glow r13), card ativo (r26), modal (r38 + medalhão r18); `EXMainTabController` blur 244×58 sobre fundo animado. | P1 | §15.5 | remover shadow de texto; glow só em ativo com raio menor; blur → sólido |

### 15.2 Texto — o que está certo e o que suspeitar

**Cores (verificado):** `textPrimary` = branco puro, `textSecondary` = branco .68, `textTertiary` = .52, `background` #050505, `surface` #0D0D0D, cards #141414→#0A0A0A, ativo #1B1B1B→#0C0C0C (`EXTheme.m:31-48`, `EXSurfaceView` 551-633). **Não existe texto branco sobre superfície branca** no fluxo normal: os únicos fundos brancos são o botão primário (`EXActionButton` → `foreground = inverseText` em `EXTheme.m:1171`), o badge ATIVA (`EXBadgeView` Solid → `inverseText`, `EXTheme.m:935`) e o trilho do toggle ligado (knob preto). Contraste preto↔branco ≈ 20:1. `EXSurfaceView` fill/sheen são sublayers **abaixo** dos subviews (`EXTheme.m:518-527`), `_surface` é adicionado antes de tile/texto/toggle (`EXFunctionCardView.m:452-…`), e `EXBackgroundView` fica atrás do `_containerView` (`EXRootController.m:84-102`) → **ordem de camadas ok**; o único “por cima” é `_launchView` (item F3).
**Contraste (WCAG, branco α sobre #050505):** 1.00 = 20,4:1 · .90 = 16,3 · .86 = 14,9 · .82 = 13,5 · .78 = 12,2 · .68 = 9,3 · .62 = 7,8 · .55 = 6,2 · .52 = 5,7 · .46 = 4,6 · .44 = 4,3 · .42 = 4,0 · .40 = 3,7 · .36 = 3,2 · .32 = 2,7 · .30 = 2,5. Em #141414 os valores caem ~5% (ex.: .52 = 5,6; .46 = 4,66).

**Correções de alpha (manter a hierarquia, subir só os ilegíveis):**

| Local | Hoje | → | Motivo |
|---|---|---|---|
| `EXRootController.m:190` “ACESSO LICENCIADO” | .44 | **.62** | 9 pt mono; 4,3:1 → 7,8:1 |
| `EXLoginViewController.m:213` “12 caracteres” | .36 | **.55** | 3,2:1 → 6,2:1 |
| `EXLoginViewController.m:401` rodapé; `EXAccountViewController.m:874` rodapé | .32 | **.50** | 2,7:1 → ~5,2:1 |
| `EXAccountViewController.m:758` `compatFoot` | .36 | **.55** | 3,2:1 → 6,2:1 |
| `EXSuccessModal.m:274` eyebrow “EXTERNAL IOS” | .42 | **.55** | 4,0:1 → 6,2:1 |
| `EXFunctionCardView.m:579` descrição de card bloqueado | .36 | **.48** | info do card; 3,2→~4,9:1 (bloqueio continua óbvio por tile/toggle/badge) |
| `EXBadgeStyleMuted` foreground (`EXTheme.m:927`) | .46 | **.52** | 4,6→5,7:1; é texto pequeno em bold |
| `EXLoginViewController.m:262` placeholder | .40 | **.52** | placeholder; melhora leitura do formato |
| `EXMainTabController.m:106` tab inativo | .50 | **.56** | 10,5 pt; 5,3→6,4:1 |
| `textTertiary` .52 / `textSecondary` .68 / `textPrimary` 1.0 | — | manter | ≥AA (5,7 / 9,3 / 20,4) |
| `.30`/`.28` (disabled) | — | manter | estado desabilitado é isento; sempre acompanhado de cadeado/toggle |

**F1 — fallback seguro de `EXLabel` (fazer primeiro; urgente):** o `EXLabel` atual tem 3 overrides que disparam `ex_rebuild` e um `attributedText` que depende de `self.textColor`:
- `setTextColor:` (`426-430`) → `[super setTextColor:]` + `ex_rebuild`;
- `setTextAlignment:` (`432-436`) e `setLineBreakMode:` (`438-442`) → `super` + `ex_rebuild`;
- `ex_rebuild` (`461-497`) usa `self.textColor` (490), `self.textAlignment`, `self.lineBreakMode` e no texto vazio faz `self.attributedText = nil` (466-470).
A documentação da Apple diz que atribuir `attributedText` **reescreve `textColor`, `font`, `textAlignment` e outros estilos** a partir da posição 0. Logo, qualquer reentrância/ordem diferente no UIKit (iOS 26 muda bastante a renderização de texto) ou um `textColor`/`textAlignment` aplicado depois pode deixar o rebuild com estado divergente; e **qualquer `label.text = …` continua não populando `_exPlainText`** — se um rebuild posterior ocorrer (mudança de Dynamic Type, textColor), `ex_rebuild` vê `_exPlainText == nil` e **zera o `attributedText`** (hoje o código usa `plainText`/`applyText:` em todos os EXLabel; não achei `.text=` em EXLabel, mas é uma armadilha real).
**Mitigação mínima (30 min, ios-ui):**
1. Guardar a verdade em campos próprios: `_exColor`, `_exAlignment`, `_exLineBreakMode`; em `setTextColor:`/`setTextAlignment:`/`setLineBreakMode:` atualizar o campo e chamar `ex_rebuild`; em `ex_rebuild` usar **os campos** (não `self.textColor`).
2. **Nunca** fazer `self.attributedText = nil` quando vazio: usar `self.attributedText = [[NSAttributedString alloc] initWithString:@""]` ou `self.text = @""` (não destruir estado).
3. Rotear `setText:` → `self.plainText = text` e `text` → `_exPlainText` (elimina a armadilha).
4. Em `ex_rebuild`, se `font == nil` use `base`; se `attributes` falhar, cair para `self.font = base; self.textColor = color; self.text = string` (caminho **plain**).
5. **Opção mais radical/segura para o hotfix:** flag `EX_LABEL_PLAIN_MODE` — em `ex_rebuild`, quando `_tracking == 0 && _lineSpacing == 0` (maioria dos cards), usar `self.attributedText = nil; self.font = font; self.textColor = color; self.text = string;` e só usar attributed para textos com tracking/linha. Isso elimina a classe inteira de falhas do attributed string; perde-se só o tracking fino em textos sem tracking (já era 0). Se o `plain` ainda falhar, o problema não é `EXLabel`.
6. Diagnóstico rápido no simulador: num label crítico (`_nameLabel` do card / `_titleLabel` do Login) logar `plainText`, `attributedText.length`, `font.pointSize`, `intrinsicContentSize`, `frame`, `textColor`, `hidden`, `alpha`; e/ou `layer.borderWidth = 1` + `backgroundColor = branco .10` para ver se a caixa tem altura. Se a caixa tem altura e o texto não aparece → problema de atributos; se altura 0 → layout (F2).
**F2 (stack Leading):** em `UIStackView` vertical com `.leading`, o arranged subview não é esticado à largura do stack; para `UILabel` com `numberOfLines=0` isso costuma congelar a altura em 1 linha (ou cortar). O `EXSuccessModal` escapa porque fixa `_titleLabel.widthAnchor == _contentStack.widthAnchor` (`EXSuccessModal.m:360-365`). **Ação:** trocar para `.fill` em `_textStack` (card, notice, access banner) e nos stacks de Conta que contenham labels multilinha; manter `_badge.widthAnchor <= _textStack.widthAnchor` (já existe). Alternativa: `preferredMaxLayoutWidth = width` no `layoutSubviews` dos labels. Validar com Dynamic Type AX3/AX5.
**Outros pontos de layout:** `_launchErrorStack.width = 360 @999` vs `leading/trailing ≥ 24` em 390 (máx 342) → quebra a constraint e pode bagunçar o erro; usar `width <= view - 48` (prioridade 999) sem igualdade fixa. A `_launchView` acima do container é intencional, mas o Root deve garantir `hidden=YES` e/ou trazer `_containerView` para frente ao mostrar Login/Main e ter **fallback de tempo** (F3): hoje `ex_advanceFromLaunchState` só sai em Authenticated/NeedsLogin/Error; qualquer `Loading` preso (rede/Keychain/restore) deixa a tela de launch para sempre. Task-26 adiciona timeout no `EXSession`; o Root deve ter um watchdog próprio (~10 s → `ex_showLaunchErrorWithMessage:` com “Tentar novamente” e “Entrar com outra key”) e logar transições (sem segredos).

### 15.3 SF Symbols — inventário completo (17 nomes, 25 grafias)

| SF Symbol | usos (arquivo:linha) | fallback no código | segurança iOS 15–18/26 | fallback próprio (`Design/UIIcons/`) |
|---|---|---|---|---|
| `arrow.clockwise` | Account:365, Home:446 | **nil** | seguro (SF 1) | `refresh` |
| `arrow.counterclockwise` | SuccessModal:120 | `arrow.uturn.backward` | seguro (SF 1) | `restore` |
| `arrow.right` | Login:318 | **nil** | seguro (SF 1) | `arrow_right` |
| `checkmark` | Account:681,1189; Home:137,182; SuccessModal:119; Theme:252 | parcial (`checkmark` em chip/notice) | seguro (SF 1) | `check` |
| `checkmark.shield` | Account:1190; Home:170; SuccessModal:312 | `checkmark.shield` | seguro (SF 1) | `shield_check` |
| `checkmark.shield.fill` | Account:1190; Home:169 | **nil** | seguro (SF 2, iOS 14) | `shield_check` |
| `chevron.right` | Account:1154 | **nil** | seguro (SF 1) | `chevron_right` |
| `circle.fill` | Account:1038; FunctionCard:475,596,603,605 | **nil** | seguro (SF 1) | `dot` |
| `doc.on.doc` | Account:508 | **nil** | seguro (SF 1) | `copy` |
| `exclamationmark.triangle.fill` | Account:990,1179,1180,1184,1185; Home:674; Login:289 | parcial (`exclamationmark.triangle` no Login) | seguro (SF 1) | `alert` |
| `house` | MainTab:207 | **nil** | seguro (SF 1) | `home` |
| `key.fill` | Login:231 | `key` | seguro (SF 1) | `key` |
| `lock.fill` | Account:877; FunctionCard:599; Home:555; Login:327 | `lock` | seguro (SF 1) | `lock` |
| `person` | MainTab:208 | **nil** | seguro (SF 1) | `user` |
| `power` | Account:847 | **nil** | seguro (SF 1) | `power` |
| `xmark` | SuccessModal:268 | **nil** | seguro (SF 1) | `xmark` |
| `sparkles` / `iphone` / `dot.fill` / `exclamationmark.triangle` / `key` / `lock` / `arrow.uturn.backward` | Account:479 (`ex_sectionIconNamed:`), Account:1374?; Theme:943; etc. | parcial | seguros (SF 1) | `spark`, `iphone`, `dot`, `alert`, `key`, `lock`, `restore` |

- **Nenhum nome inválido / “iOS 18+ only”** foi encontrado: todos existem desde SF Symbols 1–2 (iOS 13/14), então **um nome inexistente não explica sozinho “alguns ícones só”**. O que explica: (a) qualquer `fallback:nil` devolve **nil em silêncio** e o `UIImageView` fica vazio (`EXTheme.m:163-175`); (b) **clipping**: `UIImageView.contentMode = Center` com lado = pointSize — ex. `checkmark.shield.fill` 18 pt num view 18×18 (`EXAccountViewController.m:1180`), `arrow.clockwise` 16 pt em 20×20 (`EXTheme.m:1280`), `house`/`person` 18,5 em 22×22 (`EXMainTabController.m:56-60`), `doc.on.doc` 16 em 20×20 — o bitmap do símbolo costuma ser maior que o pointSize e é cortado. **Correção:** `contentMode = UIViewContentModeScaleAspectFit` (ou view ≥ `pointSize × 1.35`; ex. 18 → 24, 16 → 22, 18.5 → 26) em todos os `UIImageView` de símbolo — sem mudar o ponto do símbolo. (c) `EXNoticeView configureWithSymbol:` usa `fallback:nil` (`EXTheme.m:1606`): chamadores devem passar o fallback ou o resolvedor usar o mapa abaixo.
- **Fallback próprio entregue:** `Design/UIIcons/` — 17 glifos vetoriais (mesma linguagem dos ícones das funções; SVG 24 + PNG 64/128/192 brancos/transparentes), 51 PNGs, `manifest.json` com **`sfToFile`** (25 nomes → arquivo), `README.md`, `Design/Mockups/ui-icons-preview.png`. Ex.: `arrow.clockwise → refresh`, `checkmark.shield.fill → shield_check`, `doc.on.doc → copy`, `house → home`, `person → user`, `sparkles → spark`, `iphone → iphone`.
- **Receita:** (ios-core) copiar `Design/UIIcons/*.png` → `$APP/UIIcons/`; (ios-ui) em `EXTheme symbolNamed:fallback:`/`EXIconButton`/`EXBadgeView`/etc., se `systemImageNamed:` e o fallback devolverem nil, carregar `[UIImage imageNamed:@"UIIcons/<arquivo>"]` e devolver `imageWithRenderingMode:AlwaysTemplate`; alternativamente `EXTheme` ganha `+symbolOrVectorNamed:...` para isso. `manifest.json` lista o mapa. Os `accessibilityLabel` já existentes seguem mandando na leitura.
- Lista segura para continuar usando: todos os 17 acima (iOS 15+). Se quiser reduzir superfície, pode trocar por vetor próprio os que hoje têm `fallback:nil`: `arrow.clockwise`, `arrow.right`, `chevron.right`, `circle.fill`, `doc.on.doc`, `house`, `person`, `power`, `xmark`, `checkmark`, `checkmark.shield.fill`, `sparkles`, `iphone`.

### 15.4 Ordem de camadas — auditoria (nenhum overlay cobre texto no fluxo normal)

- **Root:** `_backgroundView` (subview 0) → `_containerView` (1) → `_launchView` (2) (`EXRootController.m:86-102, 136-146`). `_launchView.hidden = YES` no init (139), no Login (374) e no Main (393); `ex_showLaunchChecking` só é chamado no auto-login/retry. Enquanto `_mode == LaunchChecking` e o estado continuar `Loading/Unknown`, **a launch view fica por cima de tudo** e o `_containerView` nem tem filho → só marca, partículas e “Verificando acesso…”. É o cenário mais provável de “tela travada com textos invisíveis” **se** o restore não concluir. Mitigação F3 (watchdog + always-hide).
- **Início:** scroll → contentView → column → rootStack; `_surface` do card antes de tile/texto/toggle; `_tabBar` adicionada por último e trazida para frente (`EXMainTabController.m:338, 352`). `_skeletonStack`/`_cardsStack` são mutuamente exclusivos por `hidden` (Home:715-719): `loaded = functions.count > 0`; se `functions` vier vazio mas state Authenticated → `_emptyLabel`; não cobre texto.
- **Conta:** mesmos painéis `EXSurfaceView` (fill/sheen atrás dos subviews); sem overlay.
- **Modal:** `blurView` → `dimView` → `scrollView` → `contentView` → `_card` → `_contentStack`/`_xButton` (`EXSuccessModal.m:234-360`) → conteúdo acima. OK. (O blur full-screen é custo, não obstrução.)
- **Login:** scroll/content/card/stack; `_loginNoteLabel` e footer por último; sem overlay.
- **Conclusões:** não há “texto branco sobre superfície branca” nem camada cobrindo os labels nos fluxos normais; **a hipótese de overlay fica restrita ao `_launchView` preso (F3)**. Se o usuário vê a Home e os nomes faltam, olhar F1/F2 primeiro.

### 15.5 Custo do fundo/animações — orçamento e default seguro (iPhone)

**O que roda hoje (medido no código):** `EXBackgroundView` (`EXBackgroundView.m`): `CADisplayLink` a **30 fps** em `NSRunLoopCommonModes` (260-262); a cada tick `setNeedsDisplay` (248) → `drawRect` full-screen (276-422) com **4 CGGradientRefs criados/liberados por frame** (base, glow, vignette, bokeh; 285-314, 375-377), 1 `CGColorSpace` (285), 9 bokeh em gradiente radial (r 6,3–14,7 pt, `kCGGradientDrawsAfterEndLocation` → preenche também além do fim), 37 dust com halo (74 fills), constelações O(n²) (666 pares p/ 37 dust; ≤2 linhas/dust), 1,0–2,2 pt; backing store 780×1688 = **5,3 MB/frame**, ~**158 MB/s** a 30 fps (escala 2 em iPhone; 1x em iPad). O `drawRect` roda na **main thread**; `NSRunLoopCommonModes` mantém o timer ativo **durante o scroll e a desaceleração** (Home/Conta) → disputa com o UIScrollView. Ninguém observa **Low Power Mode**. `layoutSubviews` chama `setNeedsDisplay` mesmo quando o tamanho não mudou (154). `willResignActive`/`didBecomeActive` já pausam/retomam (157-167) e Reduce Motion já congela (253-272) — manter.
**Custo somado:** `EXMainTabController` usa `UIVisualEffectView`/`UIBlurEffectStyleDark` 244×58 + sombra r22 **sobre um fundo que muda a 30 fps** (179-185); `EXSuccessModal` usa blur **full-screen** (`UIBlurEffectStyleDark`) + dim (240-250) enquanto o fundo continua animando; sombras brancas: card ativo r26 (EXTheme 629-632), tile ativo r13 (FunctionCard 162-168), modal r38 (SuccessModal 40-42), medalhão r18 (114-116), tab bar r22 (MainTab 173-175), sombras de texto (`_launchBrand`, `brand` do Login). `shadowPath` já está presente em EXSurfaceView/tile/modal/tab bar — bom; as sombras de **texto** não têm path e são caras. `EXFunctionCardView` recria 1 gradiente radial por tile em `drawRect` (8× por carga/estado) — custo pequeno, mas cacheável.

**Novo default — iPhone (aplicar já; preserva o visual):**
1. **Fundo estático por padrão (0 fps).** Renderizar **uma vez** por tamanho/rotação (e ao mudar conteúdo? não): gradiente base + glow topo + vinheta + **≤24 dust (r .6–2.2, α .18–.65), ≤3 bokeh (α .08–.22), ≤3 linhas** (dist ≤92) numa `UIImage` (2x → downsample; ou `UIGraphicsImageRendererFormat.scale = 1.5`); exibir em `UIImageView` (`.scaleAspectFill`) ou `layer.contents`. Sem `CADisplayLink`, sem `drawRect` por frame, sem `setNeedsDisplay` em `layoutSubviews`. Em `Reduce Motion`, exatamente o mesmo frame. **É o default recomendado para iPhone** (o lead já sugeriu estático; visual preto/branco/partículas preservado, só sem movimento).
2. **Movimento opcional leve (se o produto quiser):** `CAEmitterLayer` com **≤16 partículas** (1–2 `CAEmitterCell` de dust branco, sprite pré-renderizado 6–10 px; sem bokeh/linhas — estes ficam no frame estático), `birthRate` calibrado p/ ~12–16 em tela, lifetime 20–40 s, velocity 5–14 pt/s + pequeno `emissionRange`; composição no render server (custo ~0 de CPU). `emitterLayer.speed = 0` quando: app em background, **Low Power Mode** (`NSProcessInfo.processInfo.lowPowerModeEnabled` + `NSProcessInfoPowerStateDidChangeNotification`), Reduce Motion; retomar no `didBecomeActive`. Sem blur por cima desse movimento.
3. **Se ainda mantiver `CADisplayLink` (paliativo, não default):** ≤16 partículas (12 dust + 2–4 bokeh), **15 fps**, **zero criação de gradiente por frame** (fundo/glow/vinheta/bokeh pré-renderizados em imagens; só compor), **sem O(n²)**/constelações (ou ≤3 pares fixos), `contentScaleFactor = 1.0`, **remover `NSRunLoopCommonModes`** (ou pausar em `scrollViewWillBeginDragging:` e retomar em `didEndDecelerating:`), pausar em background/low power/reduce motion, `setNeedsDisplay` só no tick (não em `layoutSubviews` sem mudança de tamanho). Ainda é pior que (1)/(2): usar só como ponte.
4. **Blur → sólido (grande ganho):**
   - `EXSuccessModal`: trocar o `UIVisualEffectView` full-screen por **scrim sólido** `rgba(0,0,0,.80–.84)` (o design permite; `EXTheme.scrim` .78) e **não** animar o fundo enquanto o modal está apresentado (pausar `EXBackgroundView` no `viewDidAppear` do modal / `viewWillAppear`; retomar ao fechar). Blur full-screen sobre partículas animadas é o pior caso de GPU.
   - Tab bar: `UIVisualEffectView` → fundo sólido `rgba(16,16,16,.94)` + borda `.14` + sombra (o caminho `Reduce Transparency` já existe: `_solidBackground` .97 — usar sempre). 
   - Se algum blur ficar: nunca sobre conteúdo animado; pausar o fundo durante o blur.
5. **Sombras:** manter `shadowPath` (já ok); **remover sombra dos textos** (`_launchBrand` 154-158 e `brand` do Login 153-158 — trocar por cor branca + tracking, sem `shadowRadius`); reduzir glow do card ativo (r26 → 12–16, opacidade .22 → .14–.18) e do tile (r13 → 8, .38 → .28) no iPhone; modal card r38 → 24 (path), medalhão r18 → 12; tab bar r22 → 14. Não é o maior custo, mas soma em listas de 8 cards.
6. **Outros:** manter **uma única** `EXBackgroundView` (já é root-only); não recriar em Login/Main; pausar quando `view.window == nil`/background (já); evitar `refreshParticles` em resizes de teclado (Login) — usar só mudança real de bounds; `EXRingSpinnerView`/`UIActivityIndicatorView` já são baratos.
7. **Metas de verificação:** scroll a 60 fps sem queda perceptível; main thread livre (sem `drawRect` de tela cheia por frame); CPU do processo em repouso <5%; sem `UIBlurEffect` sobre animação; memória <150 MB; abrir modal/alternar tabs sem hitch >16 ms. Instrumentos: Instruments (Time Profiler/Core Animation/GPU), `os_signpost`; **comparar antes/depois** no simulador (task-27) e num iPhone real.

### 15.6 Validação / limitações

- Auditoria **estática** (código desta árvore em 18/12/2026 ~21:00) + contraste calculado; **sem screenshots de simulador** disponíveis (task-27 em andamento). Nenhuma conclusão de runtime (F1/F2/F3) substitui o teste visual no simulador/iPhone.
- Entregues nesta task: `Design/UIIcons/**` (17 SVG + 51 PNG + manifest + preview + README), `EXDSHotfix*` em `Design/EXDesignTokens.h`, esta seção §15; `validate_design.py` atualizado para checar UIIcons; nenhum `.m/.h`/build tocado.
- **Checklist para ios-ui/ios-core:** (1) fallback de `EXLabel` ou plain-mode + `setText:`→`plainText`; (2) stack `.fill`/width nos labels multilinha; (3) fundo estático default + sem blur + sombras reduzidas; (4) pausar fundo em modal/low-power/scroll; (5) `ScaleAspectFit`/views maiores nos símbolos + fallback UIIcons; (6) alphas da tabela; (7) watchdog do launch + hide garantido; (8) testar no simulador (Login, Início, Conta, modal, tab) e repetir no iPhone; (9) se possível, um modo de diagnóstico atrás de flag (`EX_DEBUG_SOLID_BG=1`: fundo preto sólido, sem partículas/blur/sombras) para isolar causa.
- **Ordem de prioridade:** F1/F2 (textos) → F3 (watchdog) → F4 (fundo/blur) → F5 (ícones) → F6 (alpha) → F7/F8. As mudanças de design não alteram identidade: continua preto, branco, tipografia SF, retículas e partículas (estáticas por padrão).

---

### 15.7 Status pós-hotfix (task-25 da ios-ui) — revisão estática de 18/12/2026 ~21:15

A ios-ui aplicou o plano no disco (`EXTheme.m`, `EXBackgroundView.m`, `EXRootController.m`, Login/Home/Account/MainTab/FunctionCard/SuccessModal; sem screenshots ainda). Conferência estática do design:

| Item | Estado verificado |
|---|---|
| **P0-A `EXLabel`** | **Aplicado**: `EXTheme.m:408-560` agora é `UILabel` puro (`text`/`font`/`textColor`/`numberOfLines`; sem `attributedText`, sem `UIFontMetrics`, sem overrides de setter); `plainText`/`applyText:color:` mantidos; `setText:` herdado funciona (não há mais `_exPlainText` divergente). Nenhum `attributedText` de EXLabel no app (só restam `UIFontMetrics` em `_loginNoteLabel` e `_bodyLabel`, que são `UILabel` puro e sempre funcionaram). |
| **P0-B stacks** | **Aplicado**: labels ganharam largura explícita — `_nameLabel`/`_descLabel.width == _textStack.width` (`EXFunctionCardView.m:529-530`), AccessBanner `title/detail` (`EXHome:159-160`), Notice `title/message` (`EXTheme:1625-1626`); Conta: `remainingStack`, device columns, compat `leadText`, active-fn → `.fill` (conferido: só restam `.leading` nesses 3 stacks, agora com width dos labels). |
| **P0-C fundo** | **Aplicado**: `EXBackgroundView.m` reescrito — 3 `CAGradientLayer` estáticas (base/glow/vinheta, criadas 1×; só frames no layout), `CAEmitterLayer` com 3 `CAEmitterCell` (birthRates 0.50/0.40/0.20 × lifetime 10–13 s ≈ **12–13 vivas** no iPhone; densidade ×0.8–1.4 por área até ~17 no iPad), dot 64×64 pré-renderizado, `renderMode=Additive`; **sem CADisplayLink/drawRect/setNeedsDisplay**; pausa em Reduce Motion, **Low Power Mode** (`NSProcessInfoPowerStateDidChangeNotification`), background/off-window; frame estático pré-renderizado como fallback; `particlesEnabled=NO` suportado. |
| **Blur/sombras** | **Aplicado**: tab bar = pílula com gradiente sólido (sem `UIVisualEffectView`); modal = scrim sólido `.82` (sem blur full-screen); sombras reduzidas (card ativo r14/.16, tile r8/.28, modal r24, medalhão r12, tabbar r14, wordmarks r12). `shadowPath` preservado. |
| **Contraste P1** | **Aplicado**: varredura de alphas de texto ≤ .46 só encontrou o tab desabilitado `.28` (isento). Valores: launchSub .62, charCount .55, rodapés .50, compatFoot .55, eyebrow modal .55, desc bloqueado .48, badge muted .52, tab inativo .58. |
| **SF Symbols/ícones** | **Aplicado**: `symbolNamed:` nunca devolve nil — SF → fallback explícito → `UIIcons/<file>` do manifest (mapa de 25 grafias embutido em `EXTheme.m`) → retícula vetorial desenhada; `ScaleAspectFit` nos dois views limítrofes (compat 18/18, erro 13/14); demais views ≥ pointSize. **Pendente de build:** `build.sh` ainda não referencia `UIIcons` — ios-core precisa copiar `Design/UIIcons/*.png` → `$APP/UIIcons/` (a folha de prova saiu para `Design/Mockups/ui-icons-preview.png`; `Design/UIIcons/*.png` = 51 PNGs de ícones). |
| **Root/estado** | **Aplicado**: transições sem `alpha=0` (crossfade removido; `alpha=1` sempre), `_launchView.hidden=YES` + `bringSubviewToFront:_containerView` em Login/Main, `bringSubviewToFront:_launchView` ao mostrar launch/erro; **watchdog de 16 s** (`EXRootController.m:352-…`) → erro + “Tentar novamente”/“Entrar com outra key” (ios-core adicionou timeout de 15 s no `EXSession`). |

**Regressões/trade-offs temporários que o hotfix introduziu (aceitáveis para destravar, mas devem voltar):**
1. **Tracking/kern perdido**: `EXLabel setTracking:` e `setLineSpacing:` viraram no-op (`EXTheme.m:472-500`); o wordmark `EXTERNAL IOS` perde o tracking 5.5/3.2 (fica mais compacto), eyebrows/badges perdem 1.2–1.6. **É a assinatura da marca** — planejar a volta: reativar kerning **só** em labels de uma linha (wordmark, eyebrow, badge) via um `EXTrackedLabel` mínimo (attributedText setado 1×, sem overrides), validado no simulador; manter o `EXLabel` plain como fallback. Alternativa sem attributed: wordmark como asset/imagem (posso gerar se desejarem) ou `CATextLayer`.
2. **Dynamic Type desligado**: `EXLabel ex_scaledFont` usa fonte-base sem `UIFontMetrics` (`EXTheme.m:516-531`); `scaledFontForStyle:maximumPointSize:` ficou reservado (`EXTheme.m:164-176`). Como agora é `UILabel.font` puro (sem attributed), o `UIFontMetrics` pode ser reativado com segurança **depois** de confirmar o hotfix: `return [EXTheme scaledFontForStyle:_textStyle maximumPointSize:cap]` (cap = base × `_maximumScale`/defaultMaxScale) — restaura §4/§10 (AX3/AX5). `lineSpacing` idem (parágrafos multilinha ficam mais densos temporariamente).
3. **Densidade de partículas**: ~12 vivas (vs 46 do design original) — visual mais sóbrio; aceito no hotfix (o frame estático também usa ~24 dust). Se quiserem mais presença, subir birthRates ~1,5× (≤20 vivas) sem custo de CPU.
4. **P2 restante**: `_launchErrorStack.widthAnchor = 360 @999` + `<=360` + margens ≥24 (`EXRootController.m:258,279`) ainda conflita em 390/360 (quebra constraint, log; sem efeito visual grave) — trocar por `<= view-48`; e o early-return de `ex_showLoginWithMessage:` (se ainda existir) impede atualizar banner quando já está no Login.
5. **Validação**: feita por leitura estática; **falta o simulador/device** — prioridade de conferência: Login (wordmark sem tracking + textos), Início (nomes/descrições + 8 cards), Conta (key, painéis, rodapés com alphas novos), modal e tab bar; comparar com `Design/Mockups/`. Se os nomes aparecerem, F1/F2 confirmados. Depois: reintroduzir tracking/Dynamic Type de forma isolada e medir FPS/CPU com o novo fundo (alvo: scroll 60 fps, idle <5% CPU).

---

### 15.8 Causa raiz confirmada (smoke 50415051218) — colisão `lineSpacing` no `EXLabel`

**Smoke 50415051218 (simulador, 19/12/2026 ~00:15):** Login só tinha placeholder (UITextField), `_loginNoteLabel` (UILabel puro) e ícones; Início/Conta tinham tiles, toggles, SF Symbols, tab icons, progresso e partículas — mas **todo texto de `EXLabel` invisível**, inclusive badges/status pill com fundo branco sem palavras. **Causa raiz (ios-ui + runtime header):** `EXLabel` declarava `@property (nonatomic) CGFloat lineSpacing` (+ `-setLineSpacing:`/`-_lineSpacing`), que **colide com a propriedade privada `long long lineSpacing` do `UILabel`** usada pelo layout de texto. O UIKit lia lixo no lugar do lineSpacing → métricas/altura inválidas; os labels reservavam largura correta (a pill branca de ATIVA tinha a largura de “ATIVA”, só aparecia o ponto; o stack de segurança do Login ficava centralizado com o cadeado à esquerda de um texto invisível), mas **os glifos não eram desenhados** e sobravam faixas em branco (topo do card de Login ~156 pt, topo do Início ~190 pt, cards inflados, painel Licença). Isso explica por que: (a) trocar `attributedText` por `UILabel` puro **não** resolveu; (b) `UILabel` puro (`_loginNoteLabel`, `_bodyLabel`) e o placeholder do `UITextField` sempre funcionaram; (c) o resto (tiles, toggles, SF Symbols, progresso, partículas) renderizava normalmente. **Fix no disco (ios-ui):** todos os reservados do `EXLabel` renomeados para `ex…` — `exLineSpacing`, `exTracking`, `exUppercaseText`, `exMaximumScale`, `exBasePointSize`, `exPlainText`, `exTextStyle` — e call sites atualizados (varredura: nenhum uso antigo restou; clang 0 diag; 26/26 static; verifier 69 OK).

**Observações visuais dos screenshots (vs `Design/Mockups/`)** — nada além do `EXLabel` parece quebrado:
- **Login:** card, campo (ícone+placeholder), botão branco (seta) e cadeado do rodapé seguro renderizam; falta só o texto (eyebrow/título/lead/label do campo/“Entrar”/seguro/rodapé/wordmark). A nota “Ainda não tem uma key?…” (UILabel puro) aparece e está centrada. Card ficou mais curto/deslocado por causa das alturas erradas — deve voltar ao mock (~400 pt) quando os textos aparecerem.
- **Início:** partículas + glow do topo OK (glow um pouco mais forte que o mockup; aceitável); faixa de acesso só com ícone + pill do check (falta “Acesso pronto”/detalhe/“PRONTO”); 6 cards visíveis com tile, toggle, badge (pill com largura de texto e só o ponto); tab bar com os 2 ícones e pill selecionada, sem labels. Não há orbit rings do mockup no fundo novo — ok.
- **Conta:** pill branca ATIVA com largura e ponto; copiar, ícones, barra de progresso presentes; painéis vazios onde vão os textos. **Confirmar no smoke v2:** key 19 pt mono + botão copiar (deve caber em 294 pt), linhas de dispositivo/compatibilidade, rodapé e a nova linha “Produto: EXTERNAL - IOS · Proteção AES-256-GCM” (9.5 mono ≈ 268 pt < 294 → deve caber; sugiro “EXTERNAL IOS” sem hífen para bater com o wordmark, se o ios-core concordar).
- **Tab bar sobre o card 6** no screenshot é o comportamento flutuante esperado (scroll); conferir se o último card + trust note conseguem subir acima dela com `contentInset.bottom = 108 + safe`.
- **Icons/partículas:** SF Symbols todos visíveis no smoke (não foi preciso fallback), partículas legíveis; `build.sh` já copia `Design/UIIcons/*.png` → `$APP/UIIcons/` (linhas 314-319), então o fallback está disponível se algum símbolo faltar.
- **Prefill da key no Login:** ok, só não logar a key; conferir seleção/foco e contraste do campo preenchido.

**Follow-ups depois do smoke v2 confirmar textos (não bloquear o hotfix):**
1. **Dynamic Type:** reativar em `ex_scaledFont` via `[EXTheme scaledFontForStyle:_exTextStyle maximumPointSize:base.pointSize * cap]` (com `_exMaximumScale`/defaultMaxScale) — agora é `UILabel.font` puro, sem attributed, então é seguro; devolve §4/§10 (AX3/AX5).
2. **Tracking/kern:** `exTracking`/`exLineSpacing` seguem no-op (`EXLabel` plain); wordmark perdeu 5.5/3.2 e eyebrows/badges 1.2–1.6. Caminho recomendado: um `EXTrackedLabel` mínimo (UILabel/`CATextLayer` com attributedText setado **uma vez**, sem overrides de setters) **só** para wordmark (`EXTERNAL IOS` login/header) e, se estável, eyebrows/badges; validar no simulador; alternativa: wordmark como asset/imagem. `lineSpacing` pode voltar via paragraph style no mesmo helper para parágrafos longos.
3. **Lição de colisão:** não declarar propriedades/métodos com nomes genéricos em subclasses UIKit (`lineSpacing`, `tracking`, `textStyle`, `plainText`, `maximumScale`, `basePointSize`, `text`, `loading`, `compact`, `chosen`, `tone`, `progress`…). Revisar preventivamente os nomes restantes em subclasses (`EXEyebrowView.text`, `EXActionButton.loading/compact/titleText`, `EXIconButton.loading`, `EXSwitchControl.on/busy`, `EXTabButton.chosen`, `EXFunctionCardView.active/blocked/busy/interactive`, `EXNoticeView.tone`) — se algum controle apresentar comportamento estranho no device, o primeiro suspeito é colisão; renomear para `ex…`. (No smoke atual, toggles/tabs/badges/buttons/progresso responderam e renderizaram — não há evidência de outra colisão ativa.)
4. **Smoke v2:** conferir Login (wordmark + título + lead + campo + `Entrar` preto/branco + seguro + rodapé), Início (header com ATIVA/refresh, pagehead, faixa de acesso, 8 cards com nome/descrição/badge/nota, tab labels) e Conta (todos os painéis). Com textos restaurados, checar se “BALÁ MÁGICA + ANTENA” e “HS PESCOÇO + ANTENA” cabem em 1 linha (17 pt sem tracking; se quebrar em 2, ok) e se nada estoura 390/360.

*Validação do pacote de design mantida em 32/32 PASS (`Design/preview/validation-report.txt`).*

---

### 15.9 Smoke pós-fix (50417963502, commit e6282d1) — textos confirmados; ressalva no passe `login`

Screenshots em `.tmp-smoke4/simulator-smoke/screenshots/{mock-login,mock-home,mock-account}/screenshot-5s.png`. **Os textos voltaram**: o rename `ex…` resolveu a colisão; Login/Início/Conta estão muito próximos dos mockups. Sem warnings de Auto Layout nos logs de mock; 0 crash logs; `alive_at_end=yes` nos 3 passes mock.

**Conferência visual (vs `Design/Mockups/`):**
- **Login** (`mock-login`): wordmark `EXTERNAL IOS` no topo (sem kerning, previsto), eyebrow + rule, “Acesse sua licença”, lead em 2 linhas, `KEY DE ACESSO` / `12 caracteres`, campo, **“Entrar →” preto no botão branco**, “Conexão protegida · sua key fica no Keychain” centralizado, nota e rodapé `EXTERNAL IOS · 1.0.1 (2)`. Card voltou à altura cheia; tudo legível/centralizado. ✅
- **Início** (`mock-home`): header com wordmark + pill **ATIVA** + refresh; eyebrow, título “Escolha sua função”, lead; faixa **Acesso pronto** (detalhe 2 linhas) + **PRONTO** com texto; cards com nome, descrição, **ATIVA** + “Injetada e verificada” / **DISPONÍVEL**, toggle e tiles (retículas + antena); **todos os títulos em 1 linha**, incluindo “HS PESCOÇO + ANTENA”; tab bar com Início/Conta. ✅
- **Conta** (`mock-account`): `CONTA`/título/lead; LICENÇA + ATIVA + key mono `DEMO-MOCK-0001` + copiar; 6 dias restantes / VÁLIDA ATÉ 25/12/2026 00:35 / plano / barra / 86% restante; FUNÇÃO ATIVA HS ALTO com sublabel em 2 linhas + **Trocar**; DISPOSITIVO (iPhone / arm64 — simulador; iOS 18.5 build 24H241; app 1.0.1 build 2). ✅ (rodapé/Compatibilidade e a linha “Produto: …” ficam abaixo da dobra no shot de 5s — falta evidência visual; rolar numa próxima).
- **Ícone na Home Screen:** no screenshot do passe `login` (SpringBoard) o ícone novo aparece nítido e legível a ~60 px (EX + retícula + partículas) — validação real do `AppIcon1024`. ✅
- **Nits visuais (não bloqueiam):** wordmark sem tracking (follow-up); “Trocar” ficou mais alto/branco que o mock (pill outline 44 pt vs ghost 34 pt — ok, alvo maior; dá para baixar a borda de .55→.22 se quiser fidelidade); glow do topo um pouco mais forte que o mock (~20%); tab bar flutua sobre o card 5/“COMPATIBILIDADE” no scroll (esperado; confirmar inset final e o trust note acima dela); “Produto: EXTERNAL - IOS …” ainda sem screenshot — sugiro “EXTERNAL IOS” sem hífen (decisão ios-core) e confirmar que cabe em 1 linha.

**⚠️ Ressalva importante — passe `login` (real, sem mock) falhou no v2:** `launch_rc=124` (timeout de 30 s no `simctl launch`), `app_pid=unknown`, `alive_at_end=no` em 2/5/10/20 s; as 4 screenshots são idênticas e mostram a **Home Screen do SpringBoard** (ícone EXTERNAL IOS), `app-log-show.txt` com 88 bytes (sem nenhuma linha do app) e `crash_logs=0`. No mesmo build, os passes **mock** rodaram às 00:33–00:36 com pid/alive OK; o boot do simulador terminou ~00:29:20 e o `launch` do login foi ~00:31:00; no smoke anterior (50415051218) o pass login tinha rodado normal (`launch_rc=0`, pid 12890, “mostrando Login”). **Diagnóstico provável: flake de launch do simulador/cold start (infra/smoke), não regressão do app** — o app nem chegou a executar/logar. **Ação:** repetir o pass `login` sem mock (com retry/`bootstatus`/warm-up, ou depois dos mocks) e confirmar `alive=yes` + “mostrando Login” antes do sign-off; testar também em device real. Não considerar o `failed_passes=login` como bug de UI sem esse retry.

**Atualização (infra, 19/12):** a infra confirmou o flake e ajustou o harness no disco (falta lead commitar/pushar/disparar): `simctl launch` timeout **120 s** (era 30) + **1 retry** após 5 s (`launch-attempts.txt`), espera o **SpringBoard** no `launchctl` após o bootstatus + folga de 3 s, sucesso se o app já estiver vivo apesar do timeout do cliente, `summary` com `launch_attempts`/`launch_timeout_seconds`, workflow 25 min + env `EXTERNAL_SIM_LAUNCH_TIMEOUT=120`/`LAUNCH_RETRIES=1`. Dry-run com fake `simctl`: 1ª rc=124 → 2ª rc=0, `login` OK (`launch_attempts=2`, `app_pid=12345`, `alive_at_end=yes`); `bash -n`/shellcheck/PyYAML/verifier (69 OK) limpos. **Falta:** repetir o passe `login` sem mock no mesmo build (`e6282d1`) ou no próximo commit — é a única validação pendente do smoke; os mock passes + `.tmp-smoke4`/`.vps-tools/smoke-50417963502` confirmam os textos.

**Follow-ups (inalterados, pós-1.0.1):** Dynamic Type em `ex_scaledFont` via `scaledFontForStyle:maximumPointSize:`; tracking do wordmark (5.5/3.2) e eyebrows/badges via `EXTrackedLabel`/`CATextLayer` isolado ou wordmark asset; wording “EXTERNAL IOS”; conferir rodapé/Produto rolando a Conta; opcional: reduzir glow/borda do “Trocar”.

*Validação do design: 32/32 PASS (`Design/preview/validation-report.txt`).*

---

### 15.10 task-34 — Login minimalista + Início sem lead (wireframe/medidas)

**Pedido (lead/usuário, 18/12 ~22:00):** Login minimalista — **só** wordmark `EXTERNAL IOS` no topo + `Entre com sua key`; remover “Acesse sua licença”, lead, eyebrow (`ACESSO LICENCIADO`), `KEY DE ACESSO`/`12 caracteres`, nota Keychain, “Ainda não tem uma key…”, footer; **card da key centralizado verticalmente**. Início — remover a linha “Uma função ativa por vez. Feche o Free Fire antes de ativar, trocar ou desativar.”. ios-ui implementando (dentro da task-34 / hotd0g iOS 18.2.1); **design só entrega wireframe/medidas + mockups + esta seção** (sem editar `.m`).
**Contexto de smoke:** o reteste **50420211807** passou (login real sem mock: `launch_rc=0`, attempts=1, pid 7497, alive=yes; 4/4 passes; 0 crash do app) — era flake de harness; esse print ainda mostra o **Login antigo** (design v1). O smoke do **1.0.2** deve mostrar o minimalista.

**Evidências novas (design):** `Design/Mockups/ex-login-minimal-iphone.png` (780×1688), `ex-login-minimal-erro-iphone.png`, `ex-home-minimal-iphone.png` (780×2754, scroll), **`ex-login-minimal-wireframe.png`** (1400×1280, medidas anotadas), `ex-overview.png` atualizado; preview `Design/preview/external-ios-preview.html` ganhou `login-minimal`, `login-minimal-error`, `home-minimal`; gerador `Design/preview/make_login_wireframe.py`. Validação: 32/32 PASS.

#### 15.10.1 Login minimalista — wireframe & medidas (390×844; iPhone 16 393×852 análogo)

**Hierarquia final (topo → base):** `EXTERNAL IOS` (24 heavy, centrado) → **card** centralizado na vertical → **heading** `Entre com sua key` (28 bold, centrado, 1 linha) → **campo da key** (56) → [erro inline] → **botão `Entrar →`** (54). Nada mais.
- **Wordmark:** `top = safeArea.top + 30` (iPad/regular: +56), altura ≈29; sem eyebrow/rule; sem sombra pesada.
- **Stage (centralização):** área entre `brand.bottom` e o fim do conteúdo visível (`contentView.bottom` = fundo da tela quando sem teclado; = topo do teclado quando aberto). `card.centerY = stage.centerY`. Guardas: `card.top ≥ brand.bottom + 24`; `card.bottom ≤ contentView.bottom − 24`.
  - 390×844 (safe top 47, bottom 34): brand 77–106 → stage 106–810 (h 704) → **centerY 458** → card 222 → **y 347–569**.
  - iPhone 16 393×852 (safe top ≈59): brand 89–118 → stage 118–818 → centerY 468 → card ≈ **357–579**.
  - iPad 834×1194: brand 56–90 → centerY ≈ 632 → card 430×222 → ≈ **521–743**.
  - Não centralizar em `view.centerY` puro (fica ~36 pt alto demais por causa do wordmark).
- **Card:** `EXSurfaceStyleLoginCard` atual (raio 28, borda .14, gradiente/glass, sombra) · largura **358** (iPhone; máx = largura−32 → 360 usa 328) / **430** iPad · padding **24** em todos os lados · `centerX`.
- **Conteúdo (alturas/gaos):** heading **34** (28 bold, `.header`, centrado; base 28 = mesmo `_titleLabel` anterior, `exMaximumScale 1.25`) → **gap 18** → campo **56** (raio 16, ícone `key.fill` 17–20, placeholder mono 17 semibold; sem label acima) → **[erro]** → botão **54** (raio 27, “Entrar →” com `arrow.right` 18) → padding **24**.
  - Card sem erro: 24 + 34 + 18 + 56 + 12 + 54 + 24 = **222 pt**.
  - Com erro inline: **gap campo→erro 12** + erro (≈54–58; mesmo `_errorView`: ícone 14 + texto 12, padding 9–10, raio 12) + **gap erro→botão 12** → card ≈ **292–298 pt**; cresce e re-centraliza na stage (guardas de 24 mantêm; em tela curta o scroll assume).
- **Estados:** idle; foco (borda .58 + anel); loading (“Entrando…” no botão 54, campo desabilitado); erro local/servidor/rede no banner inline (mesmos textos de §6.7; `role=alert`/announce); erro não limpa a key. Teclado: o scroll termina em `keyboardLayoutGuide.top`, o card sobe centrado acima do teclado; se faltar espaço (erro + teclado em 360), o conteúdo cresce → scroll (não comprimir). iPad: 430/56.
- **Removidos da hierarquia (não só `hidden`):** `_eyebrowView`+rule, `_leadLabel`, `_fieldHead`/`_fieldLabel`/`_charCountLabel`, secure row (cadeado/“Conexão protegida…”), `_loginNoteLabel` (“Ainda não tem uma key…”), `_footerLabel` (versão/build). Versão/build continuam na Conta. **Manter**: campo, botão, `_errorView`, teclado/foco/loading, `_keyIconView`, placeholder.
- **A11y:** ordem palavra-marca → heading (`.header`, alvo do `UIAccessibilityScreenChangedNotification`) → campo (`accessibilityLabel="Key de acesso"`, hint dos 12 caracteres) → botão “Entrar”; placeholder não é a única fonte (label acessível permanece); erro anunciado; alvos 56/54; heading 20:1; hint/placeholder ≥.52.
- **Copy exata:** `EXTERNAL IOS` · `Entre com sua key` (sem ponto) · placeholder `XXXX-XXXX-XXXX` · botão `Entrar` (+ seta) · loading `Entrando…`. Erros inalterados (“Key inválida. Confira os 12 caracteres e tente novamente.”, etc.).

#### 15.10.2 Início — sem o lead + micro-hint de segurança

- **Removido:** a linha “Uma função ativa por vez. Feche o Free Fire antes de ativar, trocar ou desativar.” (e seus spacings de 8 pt). `_pagehead` = `[eyebrow, title, hintRow]`.
- **Micro-hint (recomendado e adotado):** 1 linha discreta — ícone `info.circle` 12 pt (view 14×14) `.52` + texto `Feche o Free Fire antes de ativar.` em 12 pt regular `textTertiary` (.52), gap 5, `margin-top 6` após o título, alinhado à esquerda. Mantém o requisito do contrato (“Fechar o Free Fire antes de ativar é recomendado na UI”) sem o parágrafo; não é o lead antigo.
- **Spacings:** `eyebrow → título` **8**; `título → hint` **6**; `pagehead → faixa de acesso` **16** (era 14). Pagehead ≈ 16+8+36+6+18 = **84 pt** (antes ≈108–124) → ganha ~24–40 pt; 1ª dobra mostra mais um card. Sem hint: pagehead ≈ 60 pt e spacing 16.
- **Não muda:** topbar/pill/refresh, faixa de acesso (título/detalhe/ação), 8 cards (estados, alturas), trust note (“O arquivo original…restaurado ao desativar.”), tab bar, espaçamentos do grid. Eyebrow `FUNÇÕES EXTERNAS` e título `Escolha sua função` permanecem.
- **A11y:** hint é texto real (não decorativo); ícone `accessibilityElementsHidden`; ordem eyebrow (static) → título → hint → faixa → cards → tab bar.

#### 15.10.3 Status da implementação (ios-ui, 22:00) — confere com as medidas

`EXLoginViewController.m`: `_titleLabel` = “Entre com sua key”, 28 bold, **centrado**, `.header`, `exMaximumScale 1.25`; `_stageView` top = `_brandLabel.bottom`, bottom = `_contentView.bottom`; `_card.centerY = _stageView.centerY`; guardas `top ≥ brand.bottom+24` e `bottom ≤ contentView.bottom−24` + `tightBottom` @999; card 358 @999/padding 24; espaçamentos `18` (heading→campo), `12` (campo→erro; erro oculto → campo→botão 12), `12` (erro→botão); eyebrow/lead/fieldHead/secure/nota/footer removidos. `EXHomeViewController.m`: `_pagehead` = eyebrow + título + `hintRow` (`info.circle` 12 em view 14, gap 5, label 12 `textTertiary`), spacings 8/6, `afterView:_pagehead` 16; lead removido. **Pequenas diferenças do wireframe (aceitas):** gap erro 12/12 (wireframe 10/12 → card com erro ~292–298); ícone do hint view 14 (pt 12). `mock-login`/`mock-home` do smoke 1.0.2 devem ser comparados a `ex-login-minimal-iphone.png` / `ex-home-minimal-iphone.png`.

#### 15.10.4 Checklist do smoke 1.0.2 (e regressão)

- [ ] **Login (mock-login):** só `EXTERNAL IOS`, card `Entre com sua key`, campo, `Entrar →`; **nenhum** eyebrow/lead/“KEY DE ACESSO”/“12 caracteres”/“Keychain”/nota/footer; card **verticalmente centrado** (390×844: ≈347–569; 393×852: ≈357–579; conferir centro ≈458/468, não colado ao topo); cards/inputs intactos.
- [ ] **Login erro (se capturável):** banner inline abaixo do campo, botão deslocado, card recentralizado; foco/erro; loading “Entrando…”.
- [ ] **Início (mock-home):** sem a linha “Uma função ativa por vez…”; eyebrow + título + hint de 1 linha; faixa de acesso; 8 cards; trust note; tab bar; espaçamento título→faixa agradável (16); mais conteúdo na 1ª dobra.
- [ ] **Não regressão:** Conta (inalterada), modais, loading, launch, hotd0g/carrier (task-34 core), fundo/partículas, Dynamic Type/tracking seguem como follow-up (§15.9).
- [ ] **Testes/verifier:** textos antigos removidos do Login/Início não devem ser exigidos por testes estáticos; se algum teste do tester procurar “Acesse sua licença”/“ACESSO LICENCIADO”/lead, atualizar para os novos textos (`Entre com sua key`, `Feche o Free Fire antes de ativar.`). Não achei referências antigas nos testes atuais no momento desta nota.
- [ ] **iPad/rotação/teclado:** card 430/56 centrado; teclado sobe o card; erro + teclado faz scroll.

**Não alterado por design:** cores/tokens, tipografia (heading reusa 28 bold; micro-hint 12), superfícies, Conta/modais/background, APIs. Follow-ups continuam: Dynamic Type em `ex_scaledFont`; tracking do wordmark (5.5/3.2) e eyebrows/badges; “EXTERNAL IOS” sem hífen no rodapé de Produto; conferir rodapé/Produto rolando a Conta.

---

### 15.11 task-34 — elementos hotd0g fora dos mockups (revisão de estilo, pré-smoke 1.0.2)

A task-34 adicionou UI de onboarding/diagnóstico **hotd0g** (ios-core/ios-ui) que não estava nos mockups: (a) na **Conta**, painel COMPATIBILIDADE com estado (`VERIFICANDO`/`PENDENTE`/`VERIFICAR`/`INCOMPATÍVEL`), título/sub detalhados, **botão** `Configurar acesso hotd0g` (vira `Trocar pasta do carrier hotd0g`) e rodapé com `hotdogDiagnosticText` + linha de Produto; (b) na **Home**, auto-prompt 1× (alerta `Configurar acesso hotd0g` → `Escolher pasta`) e faixa de acesso com ação `Configurar acesso hotd0g`; (c) estados de compatibilidade no badge do header. Esta seção é a **revisão de estilo por leitura do código** (22:30; ainda sem prints do 1.0.2) + o que conferir quando o smoke sair. Nada disso edita `.m`; é guia para ios-ui/ios-core.

**Inventário (código atual):** `EXAccountViewController.m:765-775` cria `_carrierButton` como `EXActionButtonStylePrimary` fixo (folder 15, 54 pt, pill); `:1290-1303` só alterna `titleText` (`need ? Configurar… : Trocar pasta…`), `hidden = !(isAuthenticated && hotd0g)`, enabled/loading. `:1206-1244` estados do badge/ícone/sub; `:1276-1284` footer = compatText + `\n` + `hotdogDiagnosticText` + `\nProduto: …`. Home `:920-957` alert com título `Configurar acesso hotd0g`, corpo longo; `:673` faixa `Acesso necessário` + ação `Configurar acesso hotd0g`; `EXAccessBannerView` é horizontal `[ícone 32 | textStack(título, detalhe, ação compacta 44 dentro da coluna)]` e o `_tagView` só aparece em Ready (portanto a ação longa **não colide** com o badge PRONTO). `EXActionButton.buttonStyle` é **readonly** e `_titlePointSize` default = 16 no primário (compact = 14).
**O CSS/HTML do preview não tem esses estados** — o smoke padrão (mock Ready) tende a mostrar, na Conta, o botão **“Trocar pasta do carrier hotd0g” branco primário** (ver abaixo) e o rodapé de diagnóstico; os estados PENDENTE/VERIFICANDO/auto-prompt só aparecem em NeedsCarrier/erro (provável que não apareçam no mock padrão — validar por código/teste ou um mock de estado).

#### 15.11.1 Ajustes recomendados (ordem de prioridade)

1. **Hierarquia do CTA hotd0g (P1) — primário só quando há ação necessária.** Hoje `_carrierButton` é sempre `Primary` (branco); quando `need == NO` (carrier já configurado / Ready) o botão vira `Trocar pasta do carrier hotd0g` **branco primário**, competindo com a ação principal da tela e parecendo etapa obrigatória. Proposta:
   - `attention = session.needsCarrierSetup || device.carrierRequired || (!hotdogHasCarrier && probeReady) || session.accessState` em {NeedsCarrier, NeedsAccess, Error} → **Primary** `Configurar acesso hotd0g` (como está, 54 pt, folder).
   - `session.accessState == Ready` (hotd0g) → **Outline/Secondary** (borda .22, fundo .03; sem branco sólido) `Trocar pasta do carrier hotd0g`; pode ser `compact` 48–52 pt por ser secundário.
   - **Probe ainda não pronto e accessState != Ready (`VERIFICANDO`)** → **esconder o botão** (ou, no mínimo, outline `Escolher pasta manualmente`), pois hoje ele mostra “Trocar pasta…” em branco enquanto o painel diz “Verificando carrier hotd0g” — contraditório. `show` deveria incluir `probeReady || attention`.
   - Como `EXActionButton.buttonStyle` é readonly: adicionar `- (void)applyButtonStyle:(EXActionButtonStyle)style` (seta `_buttonStyle` + `ex_applyAppearance` + `setNeedsLayout`) **ou** manter dois botões (primário/outline) alternando `hidden`. `EXActionButton` já tem `ex_applyAppearance`; expor um setter é o menor caminho.
2. **Consistência de copy (P1).** Em `accessPending` (badge `VERIFICAR`, `:1229-1233`) o sub diz “Toque em **Configurar acesso hotd0g** …”, mas `need` é false e o botão diz `Trocar pasta do carrier hotd0g`. Resolver com o `attention` acima (passa a mostrar `Configurar acesso hotd0g` também nesse estado) — ou trocar o sub para “Toque no botão abaixo para revisar a pasta do carrier…”. Preferência: incluir `accessPending` em `attention` (o usuário precisa de ação) e manter o sub.
3. **Rótulo longo em 360 pt (P2).** `Trocar pasta do carrier hotd0g` (30 chars) a 16 semibold + folder 16 + gap 8 + padding 32 ≈ 270–280 pt: cabe em 390 (painel ~310), mas em **360** (conteúdo ~280, disponível ~248) pode truncar (label 1 linha, sem shrink). Sugestão: `_carrierButton.titlePointSize = 14.5` (ou 15) + testar 360×800; alternativa se o ios-core aceitar: `Trocar pasta do hotd0g` (25 chars). `Configurar acesso hotd0g` (25) cabe em 16.
4. **Estados do badge/ícone (P2) — semântica visual.** Hoje: `VERIFICANDO` = `EXBadgeStyleMuted` + `exclamationmark.triangle.fill` + `spinning:NO`; `PENDENTE`/`VERIFICAR` = `Outline` + triângulo; `INCOMPATÍVEL` = `Muted` + triângulo. Ajustes:
   - **VERIFICANDO** → `EXBadgeStyleBusy` **com spinner** (`spinning:YES`, `symbolName:nil`); no círculo do ícone, usar `EXRingSpinnerView` (como o estado Preparing do banner) em vez do triângulo. Triângulo estático + Muted parece erro, não progresso.
   - **PENDENTE** → `Outline` + `exclamationmark.triangle.fill` (ok) — o CTA branco já dá o destaque; ou `Solid` branca se quiserem ainda mais urgência (reservado a “ATIVA” normalmente; manter Outline).
   - **VERIFICAR** → `Outline` + triângulo (ok).
   - **INCOMPATÍVEL** → subir de `Muted` para `Outline` (é bloqueio real; `Muted` some no fundo). Círculo do ícone: usar `lock.fill`/`xmark` em vez de triângulo (hoje o mesmo triângulo para todos os estados); opcional.
   - **1 badge só** no header (`COMPATIBILIDADE [PENDENTE]` etc.) — substituir `COMPATÍVEL` por estado está correto (o design original tinha o badge de compatibilidade; o estado hotd0g é a mesma dimensão). Títulos longos (`Carrier hotd0g não configurado`) ficam na linha abaixo com o ícone (36) — não disputam o badge.
5. **Rodapé de diagnóstico (P2).** `hotdogDiagnosticText` é uma linha longa juntada por ` · ` (`hotd0g · iOS X · carrier… · identidade… · status… · assinatura…`), em mono 9.5 `.55`, `numberOfLines=0`, dentro do `_compatFootLabel`; depois vem `Produto: …`. Recomendações: (a) inserir **linha em branco** antes do diagnóstico (`\n\n`) e/ou um rótulo curto `DIAGNÓSTICO hotd0g` em eyebrow 9.5 `.40` para separar do texto de compatibilidade e da linha de Produto; (b) manter 9.5 mono `.52–.55`, largura total, `lineBreakMode=WordWrapping` (já); (c) **não** colocar caminho absoluto longo/UID no texto visível (se o `hotdogDiagnosticText` incluir `container: /private/var/...`, mostrar só “container: ok/No Meu iPhone” e deixar o caminho nos logs) — senão vira 5–6 linhas de ruído e pode empurrar o resto; (d) “Produto: EXTERNAL - IOS · Proteção AES-256-GCM” → sugestão pendente “EXTERNAL IOS” sem hífen (decisão ios-core); (e) aceitável ficar abaixo da dobra — o smoke precisa de um print **rolado** para conferir (ver 15.11.2).
6. **Auto-prompt na Home (P2).** Título `Configurar acesso hotd0g` ok. O corpo atual tem 3 frases + dica de “Outros locais” (~300 chars → alerta de ~12 linhas). Encurtar para ~2 frases: `O iOS 18 usa a rota hotd0g e precisa de uma pasta em “No Meu iPhone”.\n\nToque em “Escolher pasta” e selecione ou crie uma pasta — não precisa ser a do EXTERNAL IOS.`; deixar “Arquivos → No Meu iPhone → …” e “Outros locais” para o sub do painel/erro do picker (já há espaço lá). Ações `Agora não` (cancel) / `Escolher pasta` (default, em negrito) — ordem atual correta. Disparo 1× por Home, 0,6 s após `viewDidAppear`, com guards de `presentedViewController`/busy — ok; garantir que não dispare durante o launch overlay nem em cima de outro alerta/modal (já guardado) e que, após “Agora não”, a faixa continue com a ação manual.
7. **Faixa de acesso NeedsCarrier (P2/OK).** `Acesso necessário` + detalhe `Escolha a pasta do carrier hotd0g para continuar.` + ação `Configurar acesso hotd0g` (compact 44 outline, 13 pt, dentro da coluna de texto) — com `_tagView` oculto, a largura (~212 pt) cabe nos ~291 pt da coluna; sem colisão. Ok manter outline; se quiserem mais destaque no NeedsCarrier, o banner pode usar `EXActionButtonStyleSecondary` (glass) sem virar branco (evita competir com o CTA da Conta). Título/detalhe já com width pinado.
8. **Espaçamentos/ordem (OK).** Painel COMPATIBILIDADE: header → 12 → leadRow → 12 → CTA → 12 → rows → 10 → foot. Botão escondido zera o spacing (stack view). Se o botão virar outline/compact, manter 48–52 de altura (alvo ≥44). Não colocar `_compatBadge` dentro da linha do título.
9. **A11y (OK/verificar).** `_carrierButton.accessibilityLabel = title` já; quando primário, o VoiceOver deve ler “Configurar acesso hotd0g, botão”; badge é lido como texto (“PENDENTE”); diagnóstico é texto real no rodapé (ok). Ao abrir o picker após o alerta, anunciar via `UIAccessibilityScreenChangedNotification` (o sistema faz). `Agora não` deve devolver foco à faixa/botão da Home.
10. **Strings/estados**: `VERIFICANDO` (não “VERIFICANDO…”?), `PENDENTE`, `VERIFICAR`, `INCOMPATÍVEL` — ok, uppercase curto; manter tamanho padrão do badge (10–10.5 bold, tracking 1.2; no-op no hotfix). Evitar 2 badges na mesma tela (já só 1).

#### 15.11.2 O que conferir no smoke 1.0.2 (hotd0g) — prints necessários

- **mock-account 5s** mostra até DISPOSITIVO; COMPATIBILIDADE (CTA + diagnóstico + Produto) fica **abaixo da dobra**. Pedir ao infra/lead **um print rolado da Conta** (ou captura full-scroll) para conferir: botão `Trocar pasta do carrier hotd0g` (se `need=false`, revisar se ficou branco → aplicar 15.11.1 #1), alinhamento/ícone folder, título/sub dos estados, linhas do diagnóstico, linha de Produto; se `need=true` (PENDENTE), CTA `Configurar acesso hotd0g` branco.
- **mock-home 5s**: título/eyebrow/hint; faixa `Acesso pronto` (Ready) — a ação `Configurar acesso hotd0g` e o alerta só aparecem em **NeedsCarrier**; o smoke padrão provavelmente não cobre. Se possível, rodar um mock `needsCarrier` (ou teste de UI) para ver a faixa com a ação longa e o alerta; senão, validar por leitura (já ok) + teste de fluxo.
- **mock-login 5s**: minimalista (ver §15.10); confirmar que nada dos elementos hotd0g aparece no Login.
- Estados `VERIFICANDO`/`PENDENTE`/`VERIFICAR`/`INCOMPATÍVEL` são transitórios/condicionais: se não saírem nos prints, conferir contraste por código (todos herdam EXBadgeView) e que o spinner do VERIFICANDO substitui o triângulo.
- Regressão: Conta/Home restantes, tab bar, partículas, modais, teclado; `hotdogDiagnosticText` não pode empurrar a tab bar nem cortar o `Sair`.

**Resumo:** a UI hotd0g está consistente com o sistema (mesmos tokens, badges, botão, rodapé mono). Os ajustes que valem a pena antes/junto do 1.0.2 são: **(1)** CTA branco só quando `attention`; outline quando Ready; esconder no VERIFICANDO; **(2)** incluir `accessPending` em `attention` (corrige o sub que cita “Configurar acesso hotd0g”); **(3)** badge VERIFICANDO com spinner/Busy (não triângulo Muted); **(4)** encurtar o corpo do alerta; **(5)** `titlePointSize` 14,5 no CTA longo p/ 360; **(6)** linha em branco antes do diagnóstico e evitar caminho absoluto longo. Nada bloqueia o build; são polimento/consistência.

*Validação do design: 32/32 PASS. Sem edições de `.m` pelo design.*

---

### 15.12 Rota kernel (iOS 17–18.7.1) + bad_query (iOS 26.0–26.6.1) — guia de estilo antecipado (task-35)

**Status (lead/infra, 18/12 ~22:10):** **smoke/build 1.0.2 cancelados** a pedido do usuário; a build final **1.0.3/4** só sai depois do port do **kernel (iOS 17.0–18.7.1)** e do **bad_query (iOS 26.0–26.6.1)** (task-35, kernel-ios), mantendo `worse_query` (26.7–27.2/27.3b1) e `hotd0g` (15/16, 18.7.2+, 27.3b2+) como fallback. Meu parecer visual de §15.10/§15.11 fica para o **smoke final**. **Cobertura (atualizada 22:12):** `simctl` não injeta swipe — a Conta fica abaixo da dobra. A ios-ui implementou **`EX_DEBUG_SCREEN=account-bottom`** no disco (`EXAccountViewController.m:307-327`: em `viewDidAppear`, `dispatch_after 0.9 s` → `setContentOffset(maxY)` com `contentSize.height - bounds.height + adjustedContentInset.bottom`; `EXMainTabController.m:328-329` abre a Conta para `account`/`account-bottom`), e a infra já adicionou a **5ª passada `mock-account-bottom`** ao `simulator_smoke.sh` (env mock + static bg, wait 8, shots 2 s/5 s) → o smoke 1.0.3/4 terá a Conta rolada (CTA/estado + diagnóstico + Produto). Conferi o hook: fórmula do offset correta; nos logs mock o probe resolve em ~260 ms (antes do scroll de 0.9 s) → conteúdo estável. **Se algum run demorar >0,9 s para o probe**, o `_compatFootLabel` cresce depois do scroll e o rodapé pode ficar cortado — re-scroll após `ex_reloadFromSession`/mudança de `contentSize` (ou 2ª chamada em ~2,5 s) torna robusto. O hook não tem guard `TARGET_OS_SIMULATOR` (como os demais `EX_DEBUG_SCREEN`; é env-only, sem efeito em device sem env) — ok, guard é opcional. **NeedsCarrier/needsKernel:** dependem de env opcional do ios-core (`EX_DEBUG_ACCESS=needsCarrier` + supressão do auto-prompt, auto-prompt capturável numa 2ª passada); se não sair a tempo, fica documentado como limitação e valido banner/alerta por código (`§15.11`). Os envs de kernel/bad_query (`needsKernel|kernelActive|badQueryActive|fallback`) seguem desejáveis para o smoke final.
Esta seção antecipa as regras de estilo para a **UI kernel/bad_query** que a kernel-ios está adicionando em Home/Conta (ainda sem código kernel nessas views em 22:10). É guia; nada aqui edita `.m`.

#### 15.12.1 Onde o estado aparece
- **NÃO criar novo pill/elemento na topbar da Home** (wordmark 24 + pill ATIVA ~75 + refresh 44 já ocupam ~290 dos 358 pt; sem tracking ainda; com tracking 5.5 fica no limite). Estado/caminho de acesso vive na **faixa de acesso** (banner) e no **painel COMPATIBILIDADE** da Conta (badge do header + título/sub + CTA + linha ROTA + diagnóstico).
- **Um CTA por superfície**, dependente da rota — **nunca** “Configurar acesso hotd0g” e “Ativar acesso kernel” juntos. `attention`/CTA por rota: kernel → kernel; bad_query → bad_query; `hotd0g`/`worse_query` → carrier (`§15.11`). **Sem carrier/copy de carrier quando kernel/bad_query ativo** (requisito da task). Se kernel falhar e cair para hotd0g → aí sim entra o fluxo NeedsCarrier (badge `FALLBACK` + sub “Usando rota alternativa: hotd0g”).
- **Home banner** (mesmo `EXAccessBannerView`, sem novo layout): usa `kind`/título/detalhe/ação; `_tagView` só em Ready; ação compacta 44 pt dentro da coluna de texto (cabe ~212 pt em 291). Para variantes, atualizar `EXAccessBannerKind` (ex.: NeedsKernel / NeedsBadQuery / KernelFailed) sem mudar a estrutura.

#### 15.12.2 Botões / CTA (mesma hierarquia do §15.11)
- **Kernel (iOS 17–18.7.1), inativo:** CTA **Primary branco** `Ativar acesso kernel` (54 pt, folder→usar `power`; ou `exclamationmark.triangle` se preferir o aviso). **Nunca automático**: só no toque do usuário → abre o aviso de risco → confirmação → executa. Sem auto-prompt de kernel (o alerta 1× de NeedsCarrier continua só para hotd0g).
- **Kernel ativo nesta abertura:** **sem CTA**; badge `KERNEL ATIVO` + título/sub. (Se quiserem ação: Outline `Reativar acesso kernel`, nunca Primary; preferência: sem CTA.)
- **Kernel falhou / fallback:** Primary `Ativar acesso kernel` (tentar de novo; aviso de risco **sempre** a cada tentativa) + badge `KERNEL FALHOU` e sub “Usando rota alternativa: hotd0g.”; se fallback precisar de carrier, mostrar também o CTA de carrier (secundário/Outlined) — mas apenas **um Primário** na tela.
- **bad_query (iOS 26.0–26.6.1):** se a ativação for explícita → Primary `Ativar acesso bad_query` (ícone `bolt`/`spark`; podemos adicionar `bolt` ao `Design/UIIcons` se quiserem — hoje o set tem `power`, `spark`, `alert`, `shield_check`); ativo → sem CTA, badge `BAD_QUERY ATIVO`. Sem aviso de reboot (não é kernel); se o ios-core quiser, um alerta curto de aviso de falha/instabilidade opcional.
- **Verificando/ativando:** desabilitar o CTA com loading (`Ativando…`); badge `VERIFICANDO` em `EXBadgeStyleBusy` + `spinning:YES` + `symbolName:nil`; no círculo do ícone, `EXRingSpinnerView` (o mesmo padrão do Preparing do banner). Esconder o CTA enquanto o probe não resolve (evita “Ativar kernel” enquanto “Verificando”).
- **Simulador:** kernel/bad_query **não executam** (“nunca … simulador”). Na UI de simulador, não deixar o CTA parecer funcional: mostrar estado `Disponível apenas em aparelho real` (badge `SIMULADOR`/`INDISPONÍVEL` outline) e usar envs de mock para as passadas visuais. (Se o smoke continuar com rota mockada para hotd0g, nada muda.)
- **`buttonStyle` readonly (EXActionButton):** mesma necessidade do §15.11 — expor `applyButtonStyle:`/setter ou usar dois botões alternando `hidden`; a faixa também fixa `Outline` no init → para NeedsCarrier/NeedsKernel vale `Primary` compacto branco (ação necessária); Error/NeedsAccess “Tentar novamente” pode ficar Outline.

#### 15.12.3 Aviso de risco do kernel (obrigatório, explícito)
> **Atualização task-44 (§15.16):** o alerta nativo de risco descrito abaixo foi **substituído** por um **overlay custom** em 4 estados (intro → ativando → acesso ativado / falha). Todo texto de risco/reboot/travamentos sai da UI de ativação; o fluxo explícito (só no toque do usuário), a 1 tentativa/launch e a retomada do toggle pendente permanecem. Ver §15.16.

Alerta `UIAlertController` (tint branco, sem vermelho), disparado **somente** pelo toque no CTA (Home ou Conta):
- Título: `Ativar acesso kernel?`
- Corpo (curto, ~5–6 linhas): `O acesso kernel é experimental (iOS 17–18.7.1) e pode causar travamentos ou reiniciar o aparelho. Não ative durante chamadas, jogos ou downloads.\n\nA ativação vale só para esta abertura do app: será necessário ativar de novo ao reabrir.`
- Ações: `Agora não` (cancel) · `Ativar acesso kernel` (default, em negrito). Sem “destructive”; sem terceiro botão.
- Durante: botão loading `Ativando…` + banner/estado `Preparando acesso...` (spinner). Sucesso → `Acesso pronto` + toast (`Acesso pronto`; ou `Acesso kernel ativo`); atualizar badge/title/sub e diagnóstico. Falha → alerta `Não foi possível ativar o acesso kernel` com a mensagem real + “A rota hotd0g será usada como alternativa.”; botões `OK` e, se fizer sentido, `Tentar novamente` (que reabre o aviso de risco) — nunca silenciar.
- bad_query (se explícito): `Ativar acesso bad_query?` + 1–2 frases (o que é, que vale para esta abertura, que pode falhar fora da faixa 26.0–26.6.1); ações `Agora não` / `Ativar acesso bad_query`. Sem aviso de reboot do kernel.

#### 15.12.4 Badges, títulos e diagnóstico (Conta — painel COMPATIBILIDADE)
- **1 badge no header** `COMPATIBILIDADE [estado]`; textos curtos (≤ ~13 chars para caber com “COMPATIBILIDADE” ~110 pt): `KERNEL ATIVO`, `KERNEL INATIVO`, `KERNEL FALHOU`, `BAD_QUERY ATIVO`, `BAD_QUERY INATIVO`, `VERIFICANDO`, `FALLBACK` (fallback quente), `INCOMPATÍVEL`, `VERIFICAR`. Evitar “KERNEL NÃO ATIVADO”/“AGUARDANDO KERNEL ATIVO” (longos; viram 2 linhas no badge).
- **Ícones (círculo 36) — usar os glifos do fallback atual (`Design/UIIcons`)**: kernel → `power` (ou `alert`); kernel ativo → `shield_check`; bad_query → `spark` (ou `bolt` se adicionarmos); verificando → spinner; falhou → `alert`; incompatível → `lock`. Não repetir o mesmo triângulo em todos os estados.
- **Títulos/sub (tom direto, sem gíria):**
  - `Acesso kernel inativo` / `Ative o acesso kernel para liberar o container do Free Fire. O acesso é experimental e vale para esta abertura do app.`
  - `Acesso kernel ativo` / `Container do Free Fire liberado via kernel (iOS 17–18.7.1).`
  - `Kernel indisponível neste iOS` / `Atualize o iOS ou use a rota alternativa.` (fora da faixa / 18.7.2+)
  - `Acesso bad_query inativo` / `Ative o acesso bad_query para liberar o container do Free Fire (iOS 26.0–26.6.1).`
  - `Acesso bad_query ativo` / `Container do Free Fire liberado via bad_query (iOS 26.0–26.6.1).`
  - `Usando rota alternativa (hotd0g)` / sub com o motivo real (kernel falhou/indisponível) + diagnóstico.
- **Linha ROTA** (já existe): valores `kernel`, `bad_query`, `worse_query`, `hotd0g` (minúsculos, como o contrato); se quiserem, detalhe mono secundário com a faixa (`iOS 17–18.7.1`) — cuidado com 2 linhas no valor à direita; ok se curto.
- **Diagnóstico:** acrescentar ao mesmo `_compatFootLabel` (mono 9.5 `.55`, wrap) uma linha de kernel/bad_query (ex.: `kernel · iOS 18.2.1 · offset 18.2 · status ok` / `bad_query · iOS 26.2 · grants 1 · status ok`); **sem caminhos absolutos longos nem UID** na UI (só em logs); **linha em branco antes** do bloco de diagnóstico (como §15.11 #5); Product line no fim (sugestão “EXTERNAL IOS” sem hífen, decisão ios-core).
- **Cores:** tudo monocromático — sem vermelho/alaranjado; aviso = triângulo + outline; ativo = check/shield + outline; Busy = spinner. Reservar branco sólido para CTA primário (e não para badges, exceto `ATIVA` da licença).

#### 15.12.5 Home — banner e hierarquia por rota (sugestão de copy)
| Estado | Título | Detalhe (2 linhas máx.) | Ação |
|---|---|---|---|
| Preparing (ativando) | `Preparando acesso...` | `Ativando acesso kernel…` / `Localizando o container do Free Fire.` (spinner) | — |
| Kernel inativo | `Acesso necessário` | `Ative o acesso kernel para liberar o container do Free Fire.` | **Primary compacto** `Ativar acesso kernel` (abre aviso) |
| Kernel ativo/Ready | `Acesso pronto` | `Kernel ativo · container do Free Fire localizado.` | — (tag PRONTO) |
| Kernel falhou → hotd0g | conforme rota (NeedsCarrier) | `Kernel falhou; usando hotd0g. Escolha a pasta do carrier…` | **Primary** `Configurar acesso hotd0g` |
| Bad_query inativo | `Acesso necessário` | `Ative o acesso bad_query para liberar o container do Free Fire.` | **Primary** `Ativar acesso bad_query` |
| Bad_query ativo/Ready | `Acesso pronto` | `bad_query ativo · container do Free Fire localizado.` | — (tag PRONTO) |
| NeedsCarrier (hotd0g) | `Acesso necessário` | (atual) | **Primary** `Configurar acesso hotd0g` (ver §15.11) |
| Error/NeedsAccess | `Falha no acesso` / `Acesso necessário` | detalhe real | Outline `Tentar novamente` |
- Título segue curto (`Acesso necessário`/`Acesso pronto`); o “como” fica no detalhe. Ação com até 25 chars cabe a 13–14 pt compacto; `Configurar acesso hotd0g`/`Ativar acesso kernel` ~200–210 pt < 291.
- **Auto-prompt:** só o de `NeedsCarrier` (§15.11). **Nada de auto-prompt/alerta automático para kernel/bad_query** — o alerta de risco só nasce do toque no CTA. (Se a task exigir “explicit 1x/launch”, isso é satisfeito pelo CTA + confirmação + execução só após o toque.)
- O hint `Feche o Free Fire antes de ativar.` permanece no pagehead (vale também para kernel/bad_query); trust note/tab bar/cards inalterados.
- **A11y:** CTA com `accessibilityLabel` explícito (`Ativar acesso kernel`), badge lido como texto (`KERNEL INATIVO`), spinner não é o único sinal (texto `VERIFICANDO`/`Preparando acesso...`), alerta anuncia título/corpo; foco volta ao banner/CTA ao fechar; botões ≥44/54.
- **Testes/smoke:** como kernel/bad_query não rodam em simulador, cobrir visualmente com mock states ou envs (`EX_DEBUG_ACCESS=needsKernel|kernelActive|badQueryActive|fallback`) + print rolado da Conta (`EX_DEBUG_ACCOUNT_SCROLL=1`); validar que **simulador nunca ativa** e que `sem carrier` aparece quando kernel/bad_query ativo; regressão hotd0g/worse_query.
- **Riscos de texto/estilo já conhecidos:** rótulos longos em botão de 16 pt truncam em 360 (usar 14–15 pt no CTA da Conta — `Configurar acesso hotd0g` (25) e `Ativar acesso kernel` (21) cabem a 16; “Trocar pasta do carrier hotd0g” precisa de 14.5 ou encurtar); não empilhar 2 CTAs visíveis; badge único; nada de cores novas.

**Em resumo:** kernel/bad_query devem reutilizar exatamente o vocabulário visual de §15.10–§15.11 (banner, badge, `EXActionButton`, painel, rodapé mono). A única adição de peso é o **aviso de risco explícito do kernel** (alerta sobre o CTA, sem auto-execução) e o estado/CTA por rota; o resto é copy e badges. Revisão visual final quando o smoke 1.0.3/4 com prints (rolados) e estados sair.

*Validação do design: 32/32 PASS. Sem edições de `.m` pelo design.*

---

### 15.13 Pós-implementação §15.11/§15.12 (ios-ui, 22:25) — conferência no disco e pendências

Sem smoke novo em `.vps-tools` ainda (último: 50420211807). A ios-ui diz §15.11/§15.12 implementados (clang UI 0 diag; testes de UI passando); conferi no código:
- **§15.11 feito:** `EXActionButton.applyButtonStyle:` existe e é usado (`EXAccountViewController.m:1392`); `_carrierButton` `Primary` só em `attention` (needsCarrierSetup/carrierRequired/!hasCarrier+probeReady/accessProblem[NeedsCarrier,NeedsAccess,Error]), `Outline` + `titlePointSize 14.5` em Ready (`:1374-1396`), `hidden` enquanto `VERIFICANDO` (`show = isAuthenticated && hotdog && !kernelMode && (probeReady || attention)`); `VERIFICANDO` = `EXBadgeStyleBusy` + `spinning:YES` + `symbolName:nil` + `EXRingSpinnerView` 18 no círculo (`:1288-1293`); `INCOMPATÍVEL` = Outline + `lock.fill`; `attention` inclui `accessProblem` → `VERIFICAR` mostra CTA `Configurar acesso hotd0g` (copy coerente); `_compatFootLabel` recebe `\n\n` antes do diagnóstico (`kernelDiagnosticText`/`hotdogDiagnosticText`); scroll de Conta agora em **0.9 s e 2.4 s** (`:312-335`) → robusto se o probe crescer o rodapé; `EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT=1` em `Home:933`; `EX_DEBUG_ACCESS=needsCarrier|needsKernel` em `EXSession.m:1687-1705` (simulador-only) → infra já pode ligar `mock-needs-carrier`/`mock-needs-kernel`.
- **§15.12 feito:** aviso kernel com a copy exata (`Home:1028-1041`: título `Ativar acesso kernel?`, experimental/reboot, `Agora não`/`Ativar acesso kernel`, sem auto-execução); banner NeedsKernel `Acesso necessário` + detalhe real + `Ativar acesso kernel` (`Home:676-681`), tap → aviso → `activateKernelAccess`; falha → alerta “Não foi possível ativar o acesso kernel” + fallback; Conta: `KERNEL ATIVO`/`KERNEL INATIVO` (`power`) / `BAD_QUERY ATIVO` (`sparkles`) / `VERIFICAR Acesso bad_query pendente`, ROTA `Kernel`/`Bad Query`, diagnósticos; CTA carrier oculto em kernel/bad_query (`kernelMode`); sem auto-prompt kernel; bad_query automático sem CTA.
- **Desvios aceitos:** (1) ação do banner NeedsCarrier/NeedsKernel continua **Outline compacta 13 pt** (não Primary) — ok para não arriscar layout antes do smoke; reavaliar só se o print mostrar fraca; (2) `Produto: EXTERNAL - IOS` com hífen (decisão ios-core) — follow-up de texto, não bloqueia.

**Pendência P1 — Conta mostra KERNEL INATIVO sem botão.** `EXAccountViewController.m:1273-1278` mostra `KERNEL INATIVO` / “Acesso kernel inativo” / sub “Ative o acesso kernel…” mas **não existe `_kernelButton` nem “Ativar acesso kernel” na Conta** (grep 0; `_carrierButton` é escondido em `kernelMode`). O único CTA está na faixa da Home. Resultado: na Conta o usuário lê “Ative o acesso kernel…” sem ação — e no `mock-needs-kernel` isso vai aparecer. Opções: **(recomendado)** adicionar `_kernelButton` Primary `Ativar acesso kernel` no painel COMPATIBILIDADE (mesmo slot do `_carrierButton`, visível quando `(kernelRoute || accessState == NeedsKernel) && !kernelActive`; ação = mesmo `ex_confirmKernelActivation`; fatorar o alerta p/ `EXTheme`/helper compartilhado); **ou**, mínimo, trocar o sub para `Volte à aba Início e toque em “Ativar acesso kernel”.` (dead-end resolvido sem código novo de alerta). Se o CTA for adicionado, `mock-account-bottom` cobre o estado kernel inativo; `mock-needs-kernel` cobre banner + (se suprimirem auto-prompt? não há auto-prompt kernel) alerta sob toque.
**Atualização 22:34 — P1 resolvido (kernel CTA na Conta):** a ios-ui passou a usar o **mesmo slot `_carrierButton`** como CTA dependente de rota (`EXAccountViewController.m:1374-1402`): `showKernel = isAuthenticated && kernelInactive` (`kernelMode = accessState==NeedsKernel || route==kernel`; inativo = `!(kernelActive || accessState==Ready)`), título `Ativar acesso kernel`, **Primary**, `loadingTitle "Ativando…"`; `showCarrier` restrito a `hotdog && !kernelMode`; tap em kernel → `ex_confirmKernelActivation` (mesmo alerta de risco de §15.12.3) → `activateKernelAccessWithCompletion:` (`:1423-1534`). Com kernel ativo/bad_query não há CTA (só o Outline “Trocar pasta…” em hotd0g Ready). Ok — coerente com “1 CTA por superfície”.
**Dois nits novos do CTA de kernel (P2, conferir no print):**
1. **Ícone:** `_carrierButton` é criado com `folder` (`:809-812`) e `ex_updateCarrierButton…` **não troca `leadingIcon`** — o CTA de kernel vai aparecer com **folder** + “Ativar acesso kernel” (a mensagem da ios-ui dizia “ícone power”, mas não há `leadingIcon = power` no código; só o ícone do círculo é `power`). Corrigir no update: `_carrierButton.leadingIcon = [EXTheme symbolNamed:(showKernel ? @"power" : @"folder") fallback:(showKernel ? @"power" : @"folder.fill") pointSize:15 weight:Semibold]` (setter existe) — e restaurar folder no caso carrier.
2. **`mock-needs-kernel` na Conta:** no simulador `device.route` é `hotd0g`; o `EX_DEBUG_ACCESS=needsKernel` só muda `accessState`. No bloco de ROTA (`:1316-1332`) o branch `hotdogRoute` vem **antes** de `kernelRoute || accessState == NeedsKernel` → **ROTA mostra “hotd0g”**, e o rodapé (`:1352-1361`) anexa `hotdogDiagnosticText` (kernelDiagnostic só se `kernelRoute`) → print mistura estado KERNEL INATIVO + CTA kernel com ROTA/diagnóstico hotd0g. Para o print ficar coerente: tratar `kernelMode` antes de `hotdogRoute` no routeTitle e gatear o diagnóstico hotd0g com `!kernelMode` (e anexar `kernelDiagnosticText` quando `kernelMode`), ou a infra não rodar `mock-needs-kernel` na Conta. (Em device com rota kernel o branch já dá `Kernel` — é só o caminho de debug.)
**Pendência P2 — ordem do VERIFICANDO.** Em `:1280-1294` o branch `hotdogRoute && accessPending` vem **antes** de `hotdogRoute && !probeReady`. Se o probe ainda não voltou e `accessState` já é NeedsCarrier/NeedsAccess/Error, o badge fica `VERIFICAR`/“Acesso hotd0g pendente” em vez de `VERIFICANDO` (Busy+spinner). Em mock o probe resolve ~260 ms, então raramente aparece; se quiserem o spinner enquanto o probe roda, mover `hotdogRoute && !probeReady` para antes de `carrierNeed`/`accessPending` (ordem anterior). Não bloqueia.
**Atualização 22:40 — os 3 nits foram aplicados pela ios-ui e conferidos no disco:**
1. `leadingIcon` agora alterna de forma route-aware (`EXAccountViewController.m:1401-1404`): `power` quando `showKernel`, `folder` no carrier (`fallback power/folder.fill`) → “Ativar acesso kernel” sai com o ícone certo.
2. ROTA (`:1318-1330`) testa `kernelMode` **antes** de `worse_query`/`hotd0g`; no debug `mock-needs-kernel` (route hotd0g + accessState NeedsKernel) mostra `Kernel` / `kernel · iOS …`. Rodapé (`:1358-1368`): `hotdogDiagnosticText` só quando `!kernelMode`; `kernelDiagnosticText` quando `kernelMode` → sem mistura no print.
3. `VERIFICANDO` (Busy+spinner) agora vem **antes** de `carrierNeed`/`accessPending`, com guarda `hotdogRoute && state != Ready && !probeReady` (`:1282-1290`) → spinner enquanto o probe roda; `carrierNeed`/`accessPending` depois.
Pendência fora do design: o verifier do tester/infra ainda restringe `activateKernelAccessWithCompletion` a `EXSession`/`Home`; a ios-ui pediu para incluir `EXAccountViewController.m` (o CTA kernel da Conta). Confirmar no verifier/testes antes do build.

**Nota — KERNEL FALHOU/fallback:** não há badge `KERNEL FALHOU`; quando kernel falha a rota cai para hotd0g/worse_query e o painel mostra o estado da rota de fallback (PENDENTE/…). Se `kernelDiagnosticText`/`warn` explicar a falha, ok; conferir em device real (não simulável). Opcional: badge `FALLBACK` + sub “Kernel falhou; usando rota alternativa (hotd0g)” quando `kernelState == Failed`.
**O que o smoke 1.0.3 deve mostrar (quando sair):** `mock-login` minimalista (§15.10); `mock-home` (hint 1 linha, sem lead); `mock-account` topo (badge estado + linhas; CTA `Kernel`/`Trocar pasta…`); **`mock-account-bottom`** (CTA + diagnóstico + Produto, 2 scrolls); `mock-needs-carrier` (banner NeedsCarrier + auto-prompt) e `mock-needs-carrier-suppressed`/`-alert` se a infra ligar; `mock-needs-kernel` (banner `Ativar acesso kernel`; Conta KERNEL INATIVO — hoje sem CTA → evidência da pendência P1). Verificar: CTA primário só em attention; Outline 14.5 em Ready; badge Busy no verificando; nenhum carrier CTA em kernel/bad_query; rodapé completo; alerta com copy de risco; `mock-account-bottom` não corta o Produto.

*Validação do design: 32/32 PASS. Sem edições de `.m` pelo design.*

---

### 15.14 task-38 — UI 1.0.7: modal sem chip/“verificado”, X dentro do card, toggles centralizados no card

**Pedido do usuário (após kernel 1.0.6):** remover “ARQUIVO VERIFICADO”/“verificado” do modal de injeção; ajustar o X de fechar que estava meio para fora; alinhar os toggles das funções. **Decisão final do usuário (via lead, 19/12 ~10:25):** toggles **centralizados no card** (`_toggle.centerYAnchor == self.centerYAnchor`), não na linha do título — a primeira versão (centro no nome) foi substituída. ios-ui implementou (**task-38 concluída no disco**, 19/12 ~10:20; clang 9 UI 0 diag; static 27; runtime 15; verifier 164 OK); **design atualizou os mockups e registra aqui as medidas/revisão** (sem editar `.m`). Smoke 1.0.7/8 ainda não estava em `.vps-tools` às 10:25; hooks no disco (`EX_DEBUG_MODAL=injected|restored`, `EX_DEBUG_SCREEN=home-bottom`), passadas `mock-modal-injected`/`mock-modal-restore`/`mock-home-bottom` a ligar no `simulator_smoke.sh` (infra).

#### 15.14.1 Mudanças e medidas (conferidas no código)

1. **Modal injetado — sem chip e sem “verificado”** (`EXSuccessModal.m:301-340`):
   - Chip `ARQUIVO VERIFICADO` **removido**; `_chipView` só é criado no restore.
   - Body: **`<nome> foi injetado no Free Fire. Abra o jogo para aplicar.`** (ex.: `HS ALTO foi injetado no Free Fire. Abra o jogo para aplicar.`) — texto plano, sem negrito no nome (hotfix anterior); 2 linhas a 14 pt.
   - **Spacing body→FECHAR = 26 pt** (antes: 16 + chip 28 + 20 = 64 pt). Título/eyebrow/medalhão/FECHAR inalterados (títulos `INJETADO\nCOM SUCESSO`; botão 52 pt; card 326; padding 24; top 26; bottom 24).
   - Efeito: card encolhe ≈ 66 pt (sem chip) mantendo respiro de 26 antes do FECHAR; a hierarquia medallhão → eyebrow → título → body → CTA fica mais limpa; o “INJETADO COM SUCESSO” já comunica o resultado — o chip era redundante.
2. **Modal restaurado — mantém chip e ganha body novo** (`:304-311`, `:334-336`):
   - Chip **`ORIGINAL RESTAURADO`** (shield-check) mantido; body **`O arquivo original foi restaurado. O Free Fire voltou ao estado normal.`** (sem “verificado”).
   - Spacings inalterados: body→chip **16**, chip→FECHAR **20**. Título `DESATIVADO\nCOM SUCESSO`.
3. **X dentro do card** (`:376-386`): `_xButton` 44×44 em **trailing −10 / top +10** (antes top −10 → 10 pt para fora), 44×44; `_contentStack.top` segue 26. Geometria (card 326): X em **x 272–316, y 10–54**; medalhão (68) em **x 129–197, y 26–94**; eyebrow/título ficam abaixo (y ≳ 104) → sem sobreposição com medalhão, eyebrow ou título; glifo (15 pt) centrado em (294, 32), dentro do raio 28. Visualmente deixa de “flutuar” fora da borda; a borda circular do `EXIconButton` 44 pt encosta no canto interno com 10 pt de folga. Único X da UI (não há outro modal com X).
4. **Toggles centralizados no card — decisão final do usuário** (`EXFunctionCardView.m:515-522`): `_toggle.centerYAnchor == self.centerYAnchor` (card center). Histórico: na 1ª versão da task-38 ficou `centerY == _nameLabel.centerY` (pedido “alinhar toggles”); o usuário então escolheu **“Centralizados no card”** e a ios-ui trocou para `self.centerYAnchor`; trailing **−12** e `_textStack.trailing = _toggle.leading − 6` mantidos; 8 cards usam a mesma classe.

   **Medidas/validação (Playwright no preview, card positions):** em **390** os **8/8** cards têm `cardMid == toggleMid` (**delta 0,0**), toggle dentro do card (hit 44×44; visual 32×52), gap corpo→toggle 11 no mock (no app, texto termina 6 pt antes do toggle); cartões de 1 linha com H ≈106 no mock (app ≈104). **Título em 2 linhas:** em 360, “HS PESCOÇO + ANTENA” e “BALA MÁGICA + ANTENA” quebram (nameH 20→40; cardH 106→144/126) e o toggle continua exatamente no centro (delta 0,0), dentro do card, sem sobrepor (a coluna de texto encolhe com o toggle). Stress com nome de 3 linhas: nameH 60, cardH 146–166 → delta 0,0, toggle dentro. **iPad** (2 colunas): 8/8 delta 0,0. No app, por construção: card 1 linha H≈104 → centro 52 → hit 30–74, visual 36–68; card 2 linhas H≈124 → centro 62 → visual 46–78; o tile (16–68) fica com centro 42 (10 pt acima do card center) — esperado, pois o eixo agora é o do card; sem colisão com tile/topo/glow (visual top ≥36 em 1 linha) e com folga horizontal de 6 pt para o texto.
5. **Copy “Injetada”** (`EXFunctionCardView.m:613`, a11y `:627`; `EXAccountViewController.m:1202`): nota do card ativo `Injetada e verificada` → **`Injetada`** (fica `ATIVA · Injetada`); a11y → **`Ativa, injetada`**; Conta → **`Injetada · asset v…`** (sufixo inalterado). “verificad*” restante é só técnico: `EXInjector.m:1432` (erro de backup: “não pôde ser verificado após a gravação” — verificação de backup, não status) e `EXSession.accessTitle` “Acesso não verificado” (não exibido). Nada visível de status “verificado” sobrou.

#### 15.14.2 Mockups atualizados (design)

- **`ex-modal-injetado-iphone.png`** (780×1690): sem chip; body `HS ALTO foi injetado no Free Fire. Abra o jogo para aplicar.` (sem negrito); gap body→FECHAR **26**; X em 10/10.
- **`ex-modal-desativado-iphone.png`**: chip `ORIGINAL RESTAURADO`; body `O arquivo original foi restaurado. O Free Fire voltou ao estado normal.`; spacings 16/20; X em 10/10.
- **`ex-home-minimal-iphone.png`** (e `ex-home-iphone`, `-busy`, `-loading`, `-ipad`): **toggles centralizados no card** (CSS `.toggle-hit align-self:center`); nota **`Injetada`**; fundo dos modais no preview atualizado para o Início minimal (hint de 1 linha).
- **`ex-conta-iphone.png`** (e iPad): sub da FUNÇÃO ATIVA **`Injetada · asset v1.0.0-mock`**.
- `ex-overview.png` regenerado (2420×1040); `Design/preview/build_preview.py` ajustado (`.toggle-hit margin -11/-4` para centro no nome; `.modal-x top/right 10`; `.modal--nochip .modal-btn margin-top 26`; copy/notes).
- Validação: **32/32 PASS**.

#### 15.14.3 Checklist do smoke 1.0.7/8

- [ ] **`mock-modal-injected`**: título `INJETADO COM SUCESSO`; **sem** `ARQUIVO VERIFICADO`/“verificado”; body `HS ALTO foi injetado no Free Fire. Abra o jogo para aplicar.` (2 linhas, texto plano); **sem chip** entre body e FECHAR; gap body→FECHAR ≈ 26 pt (não 64); FECHAR 52 branco; X **dentro** do card (10 pt do topo/direita), sem tocar medalhão/título/borda; card centrado.
- [ ] **`mock-modal-restore`**: chip `ORIGINAL RESTAURADO` presente; body `O arquivo original foi restaurado. O Free Fire voltou ao estado normal.`; spacings 16/20; X dentro; título `DESATIVADO COM SUCESSO`.
- [ ] **`mock-home-bottom`**: todos os 8 toggles com **centro == centro do card** (não mais no nome nem no tile) — conferir visualmente o eixo vertical da coluna de switches em cards de 1 e 2 linhas; toggle dentro do card, sem sobreposição com título/descrição/badge; tile alinhado ao topo como antes; `ATIVA · Injetada` no card ativo; `Injetada` também na Conta (`Injetada · asset v…`); a11y “Ativa, injetada”.
- [ ] **Regressões**: altura dos cards inalterada; texto de 1 linha nos títulos a 390/393; 360 (títulos em 2 linhas: toggle centra no bloco — ok); iPad 2 colunas; foco/loading/busy; `FECHAR`/X fecham; `EX_DEBUG_MODAL` só em simulador? (env-only, igual aos demais; sem efeito em device sem env); `home-bottom` scroll 0.9/2.4 s (mesmo padrão do account-bottom).
- [ ] **Pendências de smoke anteriores:** `mock-account-bottom` (CTA/diagnóstico/Produto), `mock-needs-kernel`/`mock-needs-carrier` se a infra ligar; login minimalista (§15.10); rodapé Produto “EXTERNAL - IOS” (decisão ios-core); tracking/Dynamic Type seguem follow-up (§15.9).

**Cobertura do smoke final 1.0.7/8 (dry-run infra 10:35, `simulator_smoke.sh`):** **12 passadas** — `login`, `mock-login`, `mock-home`, `mock-home-bottom`, `mock-account`, `mock-account-bottom`, `mock-modal-injected`, `mock-modal-restore`, `mock-needs-carrier` (com auto-prompt suprimido), `mock-needs-carrier-alert` (alerta), `mock-needs-kernel` (banner `Ativar acesso kernel`), `mock-needs-kernel-account` (`KERNEL INATIVO` + CTA power + ROTA Kernel). Dry-run com shim: 12 screenshots, rc=0; verifier 187 OK. Quando o artifact real sair, conferir nesta ordem: modal injetado/restore (§15.14) → home-bottom (toggles centro do card, 2 linhas se houver) → account-bottom (CTA/diagnóstico/Produto; Ready → Outline `Trocar pasta…`) → needs-kernel (banner + conta KERNEL INATIVO/CTA) → needs-carrier/-alert → login/home minimalistas → home/account topo.

**Avaliação de design:** as três mudanças são acertos — (1) tirar o chip do injetado elimina redundância com o título e o card fica mais seco; o gap 26 mantém respiro; (2) X dentro resolve o “meio para fora” sem invadir o conteúdo centrado; (3) toggle **centralizado no card** (decisão final do usuário) dá um eixo vertical estável à coluna de switches; validado 8/8 cards a delta 0,0 em 390/360/iPad e em título de 2 linhas, sem sobreposição (texto termina 6 pt antes do toggle; tile segue no topo). “Injetada” é mais curto e honesto (não afirma verificação que o app não refaz naquele momento). Nada a ajustar nas medidas; revisão visual final quando o smoke 1.0.7/8 sair.

*Validação do design: 32/32 PASS. Sem edições de `.m` pelo design.*

---

### 15.15 Smoke final 1.0.7/8 (50492938274, commit 9261adc) — parecer visual: **P0 no Login (botão gigante)**

Artifact: `.vps-tools/smoke-50492938274/simulator-smoke/` — 12 passadas, 26 PNGs, `failed_passes=none`, `alive_at_end=yes` em todas; 2 crash logs = `TypeToSiriWidgetExtension` (sistema); **0 warnings de Auto Layout** nos logs da app. Revisão visual de todos os PNGs de 5 s (e `login` 10 s/`mock-login` 2 s): **tudo bem nos pontos cobertos, exceto um P0 no Login**. (Este é o primeiro smoke que mostrou o **Login minimalista** — 1.0.2 cancelado; o smoke 1.0.1 era o Login v1. Por isso o defeito só aparece agora.)

#### P0 (bloqueia release) — Login: botão “Entrar →” esticado em cápsula gigante

- **Onde:** `mock-login/screenshot-2s|5s.png` e `login/screenshot-2s..20s.png` (idênticos entre si). Heading “Entre com sua key” e campo estão no topo; abaixo, o **botão branco vira uma cápsula gigante** (largura 309 pt × **altura 440,7 pt**, de y≈307 a 748 em pt no iPhone 16) e o **card tem ≈658 pt** de altura (o desenho é ≈222–226). Medido em pixels (1179×2556 @3x: faixa branca 922–2243 px, largura 921 px → 440,7 × 309,3 pt). “Entrar →” fica flutuando no meio da cápsula. Sem teclado; card centralizado; acontece em mock e real.
- **Por quê (confirmado no código):** `EXLoginViewController.m` (inalterado desde 22:00/task-34) **não tem constraint de altura no `_loginButton`** — só o `intrinsicContentSize` da `EXActionButton` (54 pt) com hugging vertical padrão **250** (nenhum `setContentHuggingPriority` no `EXTheme.m`). O layout do Login minimalista (task-34) tem, ao mesmo tempo: `tightBottom` (`contentView.bottom == card.bottom + 24`) com **prioridade 999** (`EXLoginViewController.m:325-326`), `contentView.height ≥ scroll.frame.height` **obrigatório** (`:339`), `contentHeightEqual` @750 (`:321-322`) e `card.centerY == stage.centerY` (`:356`). Com o frame ≈759 pt (852 − safe top 59 − safe bottom 34) e brand.bottom ≈59: `tightBottom` puxa `card.bottom = 735`; centro da stage = (59+759)/2 = 409 → **card height = 2×(735−409) = 652 pt**; o stack (604) precisa preencher 596 pt e o único arranged subview com hugging baixo é `_loginButton` → o UIStackView o **esticou** (≈54 + excedente; medido 441). O Auto Layout **não loga warning** porque todas as constraints são satisfeitas pelo stretch (hugging 250); por isso passou silencioso.
- **Não é da task-38** (EXLoginViewController/EXTheme não mudaram em 19/12; task-38 só tocou modal/card/account/home hooks). É regressão latente do Login minimalista (task-34), que só agora foi fotografada.
- **Fix sugerido (pequeno; sem editar `.m` pelo design):**
  1. **Altura fixa do botão:** `[_loginButton.heightAnchor constraintEqualToConstant:54.0].active = YES;` (espec §15.10: botão 54; pode também `setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical` como cinto).
  2. **Rebaixar/remover `tightBottom` @999:** com o botão fixo, `tightBottom` passa a conflitar com `contentHeightEqual` @750 e `height ≥ frame` obrigatório; use prioridade **≤700** ou remova. A guarda obrigatória `card.top ≥ brand.bottom + 24` já força o conteúdo a crescer quando a stage é curta (≈30+29+24+222+24 = 329 pt); `contentHeightEqual` @750 mantém `content = frame` no caso normal.
  3. **Re-smoke:** `login` (real) + `mock-login` + erro inline + teclado (idealmente screenshot com teclado/erro). Conferir: card **222–226 pt** centrado (390×844 → y≈347–569; iPhone 16 393×852 → ≈357–579 — §15.10), botão **54 pt** (y ≈ 491–545 se card em 347..569), title/field nos lugares, card com erro ≈290 e scroll; iPad card 430.
- **Critério:** sem este fix o Login 1.0.7/8 não deve ser aprovado; é 1 constraint + prioridade, baixo risco.

#### P3 (não bloqueiam; polimento opcional)

1. **Scroll por baixo da status bar** em `mock-home-bottom` e `mock-account-bottom`: ao rolar, o conteúdo passa atrás de “9:41”/Dynamic Island sem scrim — em `mock-account-bottom` o “build 24H241” fica sob o relógio; em `mock-home-bottom` o topo do card sob o relógio/ícones. Sugestão para próxima passada: `statusBarScrim` fixo (gradiente `#050505` opaco → transparente, altura safeTop+10..12) atrás da status bar em Home/Conta, ou clipar o scroll na safe area; não é bug funcional (comportamento padrão de scroll under-bar), mas melhora a leitura.
2. **Banners altos com ação** (`mock-needs-kernel`, `mock-needs-carrier`): o círculo do ícone (32) é centrado no `textStack` inteiro (título + detalhe + botão), então o triângulo fica ~30 pt abaixo do centro do título/detalhe (ex.: título y≈515, ícone centro y≈622 no preview). Para um alinhamento mais calmo: centrar o ícone só no bloco título+detalhe (ou `outer.alignment = Top` + topo do ícone ~2 pt). Cosmético.
3. **`mock-needs-kernel-account`**: badge `KERNEL INATIVO` fica atrás da tab bar e CTA power/ROTA Kernel/diagnóstico abaixo da dobra — **não é defeito**; é a passada precisar de `account-bottom` + `needsKernel` (concordo com a infra: `mock-needs-kernel-account-bottom`; o hook já funciona com `EX_DEBUG_SCREEN=account-bottom` + `EX_DEBUG_ACCESS=needsKernel`).
4. **Rodapé da Conta:** a 1ª linha (`hotd0g · iOS 18.5 · carrier OK`) repete o início do diagnóstico (`hotd0g · iOS 18.5 · carrier OK · assinatura confere…`); dedupe opcional.

#### Conferido e aprovado no smoke (além do P0)

- **`mock-modal-injected`:** sem chip/“verificado”; body `HS ALTO foi injetado no Free Fire. Abra o jogo para aplicar.` (2 linhas); gap body→FECHAR 26; X com círculo **dentro** do card (10/10), longe do medalhão/título; `FECHAR` 52; card centrado. **`mock-modal-restore`:** chip `ORIGINAL RESTAURADO`, body novo, X dentro, spacings 16/20. Ambos ótimos — nada a mudar.
- **`mock-home` / `mock-home-bottom`:** toggles **no centro do card** (visível nos 4 cards de baixo; ios-ui mediu delta ~1 px; visualmente alinhado; sem sobreposição), `ATIVA · Injetada`, hint de 1 linha, títulos em 1 linha, tab bar/trust note ok.
- **`mock-account` / `mock-account-bottom`:** `Injetada · asset v1.0.0-mock`; 1.0.7 build 8; COMPATIBILIDADE `COMPATÍVEL`; CTA **Outline 14.5** “Trocar pasta do carrier hotd0g” com folder (cabe em 1 linha); `Copiar diagnóstico`; diagnóstico completo + `Produto: EXTERNAL - IOS · Proteção AES-256-GCM`; `Sair`; rodapé `EXTERNAL IOS 1.0.7 (8) · …`; tudo acima da tab bar. Bom.
- **`mock-needs-kernel`:** banner `Acesso necessário` + detalhe real + CTA `Ativar acesso kernel` (outline compacto), sem auto-prompt; cards desabilitados; ok (nit #2 do ícone).
- **`mock-needs-carrier` / `-alert`:** banner + CTA primário `Configurar acesso hotd0g`; alerta `Configurar acesso hotd0g` com 2 parágrafos, ações `Escolher pasta` / `Agora não` (cancel em negrito), ordem iOS correta; ok.
- **`login` real:** além do P0, wordmark, heading, campo e centralização corretos; `mock-login` idem; `mock-home` header/partículas ok.
- 0 warnings de Auto Layout; 2 crashes são do sistema (`TypeToSiriWidgetExtension`), não do app; `alive_at_end=yes` nas 12 passadas.

**Veredito:** **P0 no Login impede aprovar 1.0.7/8 como está**; o resto do parecer visual é positivo (task-38 aprovada: modal sem chip/X dentro/`Injetada`/toggles no card; hotd0g/kernel/carrier ok nos pontos visíveis). Corrigir o botão (altura 54 + rebaixar tightBottom), re-smoke do Login real+mock e, se possível, incluir `mock-needs-kernel-account-bottom`, teclado/erro e os P3 acima.

**Atualização (lead/infra, 19/12 ~11:00):** P0 **confirmado e escalado (task-42, ios-ui)**; fix = `_loginButton.heightAnchor == 54` required + `tightBottom` @999 rebaixado/removido; o **1.0.7 já está com o usuário** — o fix entra na **1.0.8** (junto com o hotfix iOS 26). Re-smoke no próximo build vai cobrir `login` real + `mock-login` (+ `mock-login-error` se houver env de erro inline; teclado o simctl não abre sem toque) e a nova 13ª passada **`mock-needs-kernel-account-bottom`** (infra já adicionou ao `simulator_smoke.sh:477`; `account-bottom` + `needsKernel` → badge/CTA power/ROTA/diagnóstico). A infra também passou a incluir Login no roteiro fixo de inspeção e vai pedir check no verifier (`_loginButton.heightAnchor` + prioridade do tightBottom) para não regredir. Em 11:02 o fix ainda não estava no disco (`EXLoginViewController.m` 22:00; `tightBottom.priority = 999`). **Critério de aceite no próximo print:** card ≈222–226 pt centrado (393×852 → y≈357–579; 390×844 → 347–569) e botão 54 pt (y≈491–545), sem esticar; erro inline → card ≈290 + scroll; conferir também `mock-needs-kernel-account-bottom` (KERNEL INATIVO + CTA power + ROTA Kernel + diagnóstico kernel).

*Validação do design: 32/32 PASS. Sem edições de `.m` pelo design.*

---

### 15.16 task-44 — overlay custom “Liberar acesso” (substitui o alerta nativo de risco)

> **SUPERSEDED pela §15.22 (task-77, 1.2.7):** o overlay virou uma **notificação in-app no topo** (`EXNotificationBanner`), sem cartão modal/scrim/X/medalhão; o modal de função (`EXSuccessModal`) também. O texto histórico abaixo permanece como registro da task-44.

**Pedido direto do usuário:** “mande o agente de design remover aquele negócio/msg que aparece ao ativar o acesso que pode reiniciar o celular etc; apenas criar um negócio personalizado para ativar acesso e após acesso ativado etc; tá muito feio”. Ou seja: **remover o `UIAlertController` “Ativar acesso kernel?” + texto de risco/reboot/travamentos** e criar uma **tela/overlay personalizada com o visual do app** — intro (“Liberar acesso”, “Ativar acesso”, “Agora não”/X) → ativando (spinner, “Ativando acesso…”) → sucesso (“Acesso ativado”, check, “Continuar”) → falha amigável + fallback. Manter **1 tentativa/launch/guard** e **retomar o toggle pendente**. Sem “pode reiniciar” em UI visível; sem smoke/prints nesta rodada (pedido do usuário); versão alvo **1.0.9/10**; ios-ui implementa (claim design+ios-ui, task-44 rev 2).

**Mockups novos (design):** `Design/Mockups/ex-access-liberar-iphone.png` (intro), `ex-access-ativando-iphone.png`, `ex-access-ativado-iphone.png`, `ex-access-falha-iphone.png` (780×1688, Home minimal ao fundo + dim .82 sem blur). Preview: `access-intro`, `access-activating`, `access-success`, `access-failure`. Validação: 32/32 PASS.

#### 15.16.1 Shell e medidas (família do EXSuccessModal, sem blur pesado)

- **Overlay:** `EXAccessViewController` apresentado over-full-screen (`UIModalPresentationOverFullScreen`, cross-dissolve 0.22 s); `dim` preto **.82** (mesmo scrim do modal; **sem** UIBlurEffect pesado). Toque no dim **não** fecha. Sem swipe-dismiss/back interativo. `accessibilityViewIsModal = YES`.
- **Card:** 326 pt (iPhone; iPad 420; máx = largura−64), raio **28**, borda 1 pt `.22`, gradiente 180° #171717→#090909 + brilho radial no topo, sombra igual à do modal; padding **24**; topo **26**; base **24**; centrado verticalmente no overlay; dentro de scroll com guards 24 (Dynamic Type/tela curta rolam).
- **X:** 44×44 `EXIconButton` (`xmark`), **dentro** do card em trailing **−10** / top **+10** (como task-38, círculo 34 com borda .12); `accessibilityLabel = "Fechar"`; **só** em intro/sucesso/falha; **oculto em ativando**.
- **Medalhão:** 68 pt (anel tracejado + brilho, como EXSuccessModal). Glifos: intro `power` 30; ativando **spinner** (`EXRingSpinnerView` ~30–34, anel 2,6); sucesso `checkmark` 30; falha `exclamationmark.triangle.fill` 26 (sem vermelho, sem cor nova).
- **Tipografia:** eyebrow `EXTERNAL IOS` mono 9, tracking 2.4, `.42`; título **27 heavy uppercase**, centro, line-height 1.12, tracking 1.3 (pode ter 1–2 linhas); body **14 regular**, centro, `.68`, line-height 1.55, largura ~262–278 (2–3 linhas); primário `EXActionButtonStylePrimary` **52**, raio 26, 16 semibold tracking .2; secundário “Agora não” = **texto** 44 de altura, 14 semibold `.62`, centrado, sem borda/pill.
- **Gaps:** medalhão→eyebrow **10**; eyebrow→título **6**; título→body **12**; body→primário **26** (sucesso/falha); intro: body→primário **20**, primário→“Agora não” **8**; base 24. Sem chip.

#### 15.16.2 Os 4 estados (copy exata + ações)

| estado | X | medalhão | título | body | ações |
|---|---|---|---|---|---|
| **intro** | visível (cancelar) | `power` | **`LIBERAR ACESSO`** | `Libere o acesso ao Free Fire para usar as funções.` | primário **`Ativar acesso`** · texto **`Agora não`** |
| **ativando** | **oculto** | spinner | **`ATIVANDO ACESSO`** | `Isso pode levar alguns segundos. Mantenha o Free Fire fechado e não feche o app.` | nenhuma; bloqueia toque/backdrop; sem cancelar |
| **sucesso** | visível (= continuar) | `checkmark` (pop) | **`ACESSO ATIVADO`** | `Tudo pronto. O acesso ao Free Fire está liberado.` | primário **`Continuar`** |
| **falha** | visível (= continuar) | triângulo | **`NÃO FOI POSSÍVEL`** / **`ATIVAR`** (2 linhas) | `Vamos usar o acesso alternativo. Você pode tentar de novo na próxima abertura do app.` | primário **`Continuar`** (sem retry) |

- **Sem a palavra “kernel” e sem risco** nos 4 estados (o overlay é “acesso”, genérico e amigável).
- **Falha:** **não** oferecer “Tentar novamente” — a 1 tentativa/launch já foi consumida (`EXKernelExploit state == Failed`); chamar de novo só faria `prepareAccess` (fallback), então o texto já diz “na próxima abertura do app”. **Não exibir `error.localizedDescription` cru** (pode conter “trava/reinicie”, “experimental” etc.); o diagnóstico técnico fica na Conta/log. **Sem alerta/toast depois** — o overlay é o feedback.
- **Sucesso:** o estado ativado continua visível na Home/Conta (`KERNEL ATIVO` / `Acesso kernel ativo` / banner `Acesso pronto`) ao fechar; o overlay é o “após ativar”.
- **Cancelar** (X/“Agora não” na intro): dismiss, limpa `_pendingKernelToggleFunctionID`, nenhum estado muda.

#### 15.16.3 Fluxo, gatilhos e guardas (o que ios-ui deve preservar)

1. **Gatilhos → intro:** (a) CTA da faixa da Home (`NeedsKernel` → `ex_accessActionTapped`), (b) CTA `Ativar acesso kernel` da Conta (`kernelInactive`), (c) **toggle** com `needsKernelSetup`/`NeedsKernel`. Todos substituem `ex_confirmKernelActivation` por `present` do `EXAccessViewController`. Remover os dois `UIAlertController` de kernel: **Home `EXHomeViewController.m:1042`** e **Account `EXAccountViewController.m:1565`** (e a duplicação de `ex_runKernelActivation`; o overlay orquestra a chamada e devolve `.success/.failure/.cancelled`).
2. **Ativar acesso** → estado **ativando** → `[EXSession activateKernelAccessWithCompletion:]` **uma única vez** (botão some; double-tap bloqueado; `_configuringAccess`; sem X). Sucesso → **sucesso**; erro → **falha**.
3. **Retomar toggle pendente:** em sucesso, ao tocar `Continuar`/X → dismiss → Home `ex_reloadFromSession` e, se `_pendingKernelToggleFunctionID` existe, `ex_resumeKernelToggleWithFunctionID:attempt:0` (fluxo atual, espera reconcile, nunca re-executa kernel); Conta apenas `ex_reloadFromSession`. Em falha/cancelamento → limpar pending, reload (fallback já preparado pelo Session).
4. **Guardas intactos:** 1 tentativa/launch (`EXKernelExploit` Failed não re-executa), `activateKernelAccessWithCompletion` (inclui timeout 120 s/pending reconcile), nunca em simulador, sem auto-execução; `bad_query`/`worse_query`/`hotd0g` automáticos **não** abrem o overlay. Se `activateKernelAccess` for chamado de novo após Failed, o Session só prepara fallback (o overlay não deve chegar ao intro de novo no mesmo launch — o CTA/estado vira fallback).
5. **Fallback:** após falha, ao fechar o overlay a Home/Conta recarrega e mostra o estado real (hotd0g `Ready` → `Acesso pronto`; ou `NeedsCarrier` → banner/CTA para escolher a pasta). Nenhum alerta nativo.
6. **Gatilho do toggle** (`functionCardDidRequestToggle`): manter `_pendingKernelToggleFunctionID` antes de apresentar o overlay; se o overlay for cancelado → nil; se sucesso → retomar após dismiss.
7. **Estado pós-sucesso:** Home/Conta já mostram `KERNEL ATIVO`/“Acesso kernel ativo” (Conta) e `Acesso pronto` (Home) — sem mudanças de layout; `_compatBadge` etc. como em §15.12.

#### 15.16.4 Remover/ajustar texto de risco na UI (fora do alerta também)

- **Remover** (UIAlertController + mensagens): `EXHomeViewController.m:1042-1044`; `EXAccountViewController.m:1565-1570` (títulos “Ativar acesso kernel?” e textos “experimental… travamentos ou reiniciar…”).
- **`EXHomeViewController.m:1142`** (`ex_showAccessNotReadyAlert` NeedsKernel): `"Ative o acesso kernel na aba Início para liberar o Free Fire. O aparelho pode reiniciar."` → **`"Ative o acesso na aba Início para liberar o Free Fire."`**.
- **`EXAccountViewController.m:1301`** (sub KERNEL INATIVO): `"Ative o acesso kernel para liberar o container do Free Fire. O acesso é experimental e vale para esta abertura do app."` → **`"Ative o acesso para liberar o container do Free Fire nesta abertura do app."`**.
- **Home NeedsKernel — não usar `session.accessDetail`**: o `EXInjector.m:1166` preenche `lastAccessDetail` com “o exploit pode travar ou reiniciar o aparelho se falhar” e não vamos editar Injector (conflito iOS 27). No `case EXAccessStateNeedsKernel` usar detalhe local **`Libere o acesso ao Free Fire para usar as funções.`** (mesmo do intro) em vez de `session.accessDetail`.
- **`ex_updateWarning` (Home e Conta):** em falha/timeout de kernel, `session.warningMessage` carrega o diagnóstico cru (ex.: “A rota kernel falhou: … instável… reinicie-o”; timeout “reinicie-o”). Mapear para copy amigável **`O acesso alternativo está em uso. Você pode tentar novamente na próxima abertura do app.`** (ou esconder o notice nesse caso). Diagnóstico cru só no rodapé técnico da Conta e em logs.
- **Opcional, se `EXSession.m` estiver livre (sem conflito):** `:1603` preparing detail → `"Ativando acesso… Não feche o app."`; `:1744` debug `needsKernel` detail → `"Libere o acesso ao Free Fire para usar as funções."`. Se não for possível, o overlay cobre o preparing e a Home usa o detalhe local (acima), então não aparece risco.
- **Não exibir** `error.localizedDescription` no estado de falha (pode conter “A10… trava e reinicia”, “reinicie-o”, diagnóstico). `EXKernelExploit`/`EXInjector`/`EXDeviceInfo`: não editar (escopo/evitar conflito); apenas garantir que essas strings não cheguem à UI de ativação.
- **Testes/verifier:** trocar asserts de “Ativar acesso kernel?”/“pode reiniciar”/“travamentos”/“experimental”/alert de kernel por: ausência de `UIAlertController` no fluxo kernel; strings dos 4 estados; uso do overlay nos 3 gatilhos; `_pendingKernelToggleFunctionID` limpo/retomado; `EXAccessViewController` incluído no build/verifier; 1 tentativa/launch preservada.

#### 15.16.5 Acessibilidade, animação e checklist de aceite (sem smoke/prints)

- **A11y:** `accessibilityViewIsModal`; título `.header`; `UIAccessibilityScreenChangedNotification` no título a cada estado; anunciar “Acesso ativado”/“Não foi possível ativar”; X “Fechar”; “Agora não”/“Ativar acesso”/“Continuar” com labels claros; spinner com `accessibilityLabel` “Ativando acesso”; ordem de foco título→body→primário→secundário; alvos ≥44 (X 44, secundário 44, primário 52); contraste: título 20:1, body .68 ≈9,3:1, “Agora não” .62 ≈7,8:1; Dynamic Type no título/body/botões (cap ~21 no body) + scroll; `Reduce Motion` = sem pop/crossfade (corte), spinner pode continuar.
- **Animação:** present fade 0.22 s + card fade/rise 8–12 pt opcional; troca de estado crossfade ~0.2 s; check pop 0.85→1.0 em 0.28 s (só sem Reduce Motion); sem shake; sem blur. **Sem cores novas** (mono: branco/cinzas/`#050505`); sem destrutivo/vermelho.
- **Checklist estático:** [ ] nenhum `UIAlertController` “Ativar acesso kernel?” em Home/Account; [ ] nenhum “pode reiniciar”/“travamentos”/“experimental”/“risco” em strings visíveis da ativação (Home/Account/overlay/banners); [ ] overlay abre dos 3 gatilhos, com intro→ativando→sucesso/falha; [ ] “Ativar acesso” chama `activateKernelAccessWithCompletion` 1× e bloqueia double-tap; [ ] sucesso: `Continuar`/X retoma toggle pendente; [ ] falha: `Continuar`/X → fallback, sem retry, sem alerta/toast; [ ] cancelar: limpa pending; [ ] X oculto em ativando; X dentro do card em intro/sucesso/falha; [ ] 1 tentativa/launch intacta; bad_query/worse_query/hotd0g sem overlay; [ ] testes/verifier atualizados; build compila (clang 0 diag).
- **Aceite visual:** intro (power, `LIBERAR ACESSO`, body 2 linhas, branco `Ativar acesso`, texto `Agora não`, X dentro); ativando (spinner no medalhão, `ATIVANDO ACESSO`, body com “Não feche o app”, sem X/botões); sucesso (check, `ACESSO ATIVADO`, `Continuar`); falha (triângulo, `NÃO FOI POSSÍVEL / ATIVAR`, body de fallback, `Continuar`). Comparar com `ex-access-*-iphone.png`.

**Mockups (4) entregues:** `ex-access-liberar-iphone.png` · `ex-access-ativando-iphone.png` · `ex-access-ativado-iphone.png` · `ex-access-falha-iphone.png` — 780×1688, card 326 centrado, dim .82, sem chip, X dentro 10/10 (oculto em ativando), botões 16 semibold tracking .2, medalhão/spinner/check/triângulo; Home minimal ao fundo. `Design/README.md` atualizado; `EXTERNAL-DESIGN.md §15.12.3` marcado como superseded por esta seção. **Sem smoke/prints** (pedido do usuário); revisão visual fica para o próximo artifact (1.0.9/10).

*Validação do design: 32/32 PASS. Sem edições de `.m` pelo design.*

---

### 15.17 Pós-implementação task-44 + Login P1 (revisão estática, 19/12 ~13:40)

ios-ui pôs no disco `EXAccessViewController.h/.m` (13:28), Home/Account (13:28) e o novo layout do Login (13:31). **Revisão estática aprovada**; testes `test_external_ios_static.py` + `test_external_ios_runtime.py`: **47 passed, 1 skipped** (skip = screenshot pós-task-44 do Login, aguardando próximo smoke). Sem smoke/prints nesta rodada (pedido do usuário). Sem `.m` editado pelo design.

#### 15.17.1 Overlay — conferido no código

- **Shell:** `UIModalPresentationOverFullScreen` + cross-dissolve + dark; dim preto **.82** (sem blur); scroll view nas safe areas; card 326 (iPad 420, ≤ largura−64), raio 28, borda/sombra próprias, padding 24, topo 26, base 24; **X 44×44 dentro 10/10** (`EXIconButton` “Fechar”), oculto em ativando; medalhão 68 (desenho próprio com anel tracejado + disco; glifo 34) `power`/spinner `EXRingSpinnerView(30, 2.4)`/`checkmark`/triângulo; eyebrow mono 9 uppercase `.55`; título 27 heavy uppercase center (1–2 linhas, `NÃO FOI POSSÍVEL\nATIVAR`), `exMaximumScale 1.22`; body 14 UIFontMetrics cap 21; primário `EXActionButton` 52 (16, tracking .2); secundário Quiet 44 (14); gaps 10/6/12; body→primário 20 (intro) / 26 (outros); “Agora não” 8 abaixo; sem chip.
- **Copy dos 4 estados = §15.16.2** (conferida literalmente: `LIBERAR ACESSO`, `Libere o acesso ao Free Fire para usar as funções.`, `Ativar acesso`, `Agora não`; `ATIVANDO ACESSO`, `Isso pode levar alguns segundos. Mantenha o Free Fire fechado e não feche o app.`; `ACESSO ATIVADO`, `Tudo pronto. O acesso ao Free Fire está liberado.`, `Continuar`; `NÃO FOI POSSÍVEL\nATIVAR`, `Vamos usar o acesso alternativo. Você pode tentar de novo na próxima abertura do app.`, `Continuar`). Sem “kernel”, sem risco/reiniciar/travamentos/experimental nos 4 estados; `error.localizedDescription` é descartado (`(void)error`).
- **Fluxo:** `_didStartActivation` + stage == Intro + `ex_applyStage:Activating` (bloqueia `userInteractionEnabled`, scroll, X, botões) → `[EXSession activateKernelAccessWithCompletion:]` **1×** (única chamada fora do Session; grep confirma) → main → `ready ? Success : Failure`; `_didClose` guard; sem retry; X/Agora não/backdrop na intro = Cancelled; X/Continuar nos resultados = Success/Failure. **Desvio aceito:** toque no dim fecha em intro/sucesso/falha (equivale a Agora não/Continuar/X; bloqueado em ativando) — o spec dizia “dim não fecha”; é o padrão de modal e não muda o resultado. `EXAccessUserFacingWarning` mapeia qualquer warning com “kernel” → `O acesso alternativo está em uso. Você pode tentar novamente na próxima abertura do app.` (raw fica em Conta/log).
- **A11y/motion:** `accessibilityViewIsModal`, título `.header` + label sem `\n`, `ScreenChanged` em cada estágio, announce “Acesso ativado”/“Não foi possível ativar o acesso”, X “Fechar”, spinner visual com `accessibilityElementsHidden` no medalhão (o título “ATIVANDO ACESSO” carrega o estado); `Reduce Motion` desliga fade/pop (inclusive animação de entrada); pop do check 0.28 s; sem shake; sem cores novas.
- **Home:** `ex_presentKernelAccessFlowWithPendingToggle:` guarda `_configuringAccess`, seta `_pendingKernelToggleFunctionID`, apresenta `EXAccessViewController`; `onFinish` → `ex_kernelAccessFlowDidFinishWithResult:`: limpa pending, `_configuringAccess=NO`, reload; **só Success** chama `ex_resumeKernelToggleWithFunctionID:attempt:0` (reconcile/1 tentativa intactos; nunca re-executa kernel). CTA (`ex_accessActionTapped` NeedsKernel e retorno `EXErrorCodeNeedsKernel`) e toggle (`functionCardDidRequestToggle`) usam o overlay; `ex_confirmKernelActivation`/`ex_runKernelActivation` **removidos**; alerta de kernel **não existe mais** (grep 0; os únicos UIAlertController restantes são carrier hotd0g e “Sair da conta?”, não-kernel). Banner NeedsKernel usa `Libere o acesso ao Free Fire para usar as funções.` (não `session.accessDetail`); `ex_showAccessNotReadyAlert` → `Ative o acesso na aba Início para liberar o Free Fire.`; `ex_updateWarning` passa por `EXAccessUserFacingWarning`.
- **Conta:** `ex_carrierButtonTapped` kernelInactive → `ex_presentKernelAccessFlow` (onFinish → `_configuringAccess=NO` + reload; sem retomar toggle); removidos `ex_confirmKernelActivation`/`ex_runKernelActivation` + alerta; sub → `Ative o acesso para liberar o container do Free Fire nesta abertura do app.`; `ex_updateWarning` com `EXAccessUserFacingWarning`; **blocos `task-43` (worseQueryDiagnosticText no foot e no copiar diagnóstico) preservados** (`:1404`, `:1515`).
- **Strings de risco:** varredura em Home/Account/Access não acha “Ativar acesso kernel?”, “pode reiniciar”, “pode travar”, “travament…”, “experimental” nem “risco” em strings visíveis; só restam comentários e diagnósticos técnicos (Conta/log). OK.
- **P2 (recomendado antes do build, não bloqueia):** `_cardCenterYConstraint` nasce com `constant = 0` e prioridade **required**; no 1º passe de layout o guard obrigatório `card.top ≥ brand.bottom+24` (card top ≈ −111 vs ≈83) é violado → o Auto Layout quebra uma constraint e loga “Unable to satisfy constraints” uma vez, até `viewDidLayoutSubviews` ajustar para 409. O layout final fica certo, mas para evitar log/jump inicial: inicializar `_cardCenterYConstraint.constant` num valor seguro (ex.: 400) **ou** dar prioridade **999** à centerY (o guard vence no 1º passe; `viewDidLayoutSubviews` reposiciona). Se não der tempo, é inofensivo visualmente.
- **Testes:** static + runtime **47 passed, 1 skipped** (skip condicional: screenshot `mock-login` pós-task-44; será preenchido no próximo smoke). `EXAccessViewController` no build/verifier; `activateKernelAccessWithCompletion` só em `EXSession.m` + `EXAccessViewController.m`.

#### 15.17.2 Login P1 — novo layout (sem band-aid), conferido

- **Removidos:** `_stageView`, `contentHeightEqual`, `tightBottom`, `contentView.height ≥ frame`; **novo:** `_cardCenterYConstraint` (`card.centerY = contentView.top + constant`), `contentView.bottom == card.bottom + 24` (altura do content = brand+card+24, sem equalizar com frame), `_loginButton.height == 54` required. Em `viewDidLayoutSubviews`: zera `contentInset`/`scrollIndicatorInsets` se sobrarem; se `!_fieldFocused` e sem drag/deceleração → `contentOffset = (0, −adjustedContentInset.top)`; `frameHeight = scroll.bounds.height`; `brandBottom = maxY(brandLabel.frame)`; `center = brandBottom + (frameHeight − brandBottom)/2`, com **clamp** `center ≥ brandBottom + 24 + cardH/2`; atualiza constant se mudar >0.5. Teoria: 393×852 → brandTop 30 (label top 89), brandBottom 59, frame 759 (59→818) → center **409** content → card 298–520 content → **357–579** tela; heading ~387–407; campo 433–489; botão **501–555** (54);. 390×844 (safe 47/34, frame 763) → center 411 → card **347–569**. Com teclado, `frameHeight` = topo do teclado → card sobe centralizado; clamp deixa 24 pt abaixo do wordmark e o content cresce/rola quando falta espaço; `_fieldFocused` impede o reset de offset enquanto digita; `scrollRectToVisible` do foco mantido. Erro inline: `_card.bounds.height` cresce → `viewDidLayoutSubviews` recalcula centro; `contentView.bottom = card.bottom+24` acompanha; `ex_showError` anima `layoutIfNeeded`.
- **Aceite no próximo smoke/log:** brand label 89/glifos ~95–112; heading ~387–407; campo ~433–489; botão ~501–555; card 357–579 (393×852); idem erro/teclado e iPad 430. (O teste de screenshot pós-task-44 já existe e está skipado até o print; ele checa `card_top ≈ 350–370`.)
- **P2 (mesmo item acima):** constante inicial 0 com centerY required pode gerar um warning transitório no 1º layout; inicializar 400/prioridade 999 evita.
- **Sem smoke/prints** nesta rodada; nenhuma edição de `.m` pelo design. `EXTERNAL-README.md`/`BUILD-EXTERNAL.md` atualizados pela ios-ui (13:33). **Veredito estático: aprovado** (task-44 + Login P1), com os 2 P2 acima recomendados antes do build.

**Atualização 13:52 — P2 do centerY aplicado pela ios-ui (verificado no disco):** `EXLoginViewController.m:357-358` — `_cardCenterYConstraint` nasce com **`constant:400.0`** e **`priority = 999.0`** (não-required); o guard required de 24 pt vence no 1º passe (sem “Unable to satisfy constraints” e sem top negativo transitório), o card começa perto do centro e o `viewDidLayoutSubviews` refina para 409 (393×852) / 411 (390×844) com clamp e `_fieldFocused`. Validação da ios-ui: clang 10/10 UI 0 diag; static **32 passed / 1 skipped** (o assert do tester casa `constant:400.0` + `priority=999.0`); runtime 15 passed; verifier 218 OK / **1 falha não-UI** — `atribuicao 3105-only: 3106 ainda citado como origem em EXTERNAL-README.md` (texto task-43 do ios27-worse, linhas 399–473; já avisado ao ios27-worse). **Design: sem pendências**; task-44 concluída; Login P1 aprovado estático (falta só o print/smoke pós-task-44 confirmar brand 89 / card 357–579 / botão 54; teste de screenshot skipado espera `card_top ≈ 350–370`).

*Validação do design: 32/32 PASS.*

---

### 15.18 task-47 — nova aba **BYPASS** (BYPASS HISTÓRICO) · UI 1.1.0

> **Atualização task-49 (§15.19) — BYPASS v2:** o fluxo de ativação abaixo foi **substituído**: `Baixar certificado` → **um** perfil em `/bypass/roots` com as **2 CAs raiz**; `Conectar` **liga a VPN direto pelo app** (`NEVPNManager`, sem Safari/perfil VPN); quando conectada o botão principal fica **vermelho `Desconectar`**; o **estado da VPN** (strip) fica separado do **status do serviço** (painel `SERVIÇO`). Ajuda sem “instale perfil VPN”/OnDemand. §15.18.2 (strip de serviço/estados), §15.18.3 (`/bypass/ca`), a cópia dos passos e a Ajuda ficam **superseded** por §15.19; **permanecem** tab bar (Início · BYPASS · Conta), topbar/pill, pagehead, painel HORAS (1–48/default 2/auto-save 450 ms), trust, tabbar e base config.

**Pedido do usuário (lead, 19/12 ~15:20):** nova aba **BYPASS** (ordem canônica **Início · BYPASS · Conta**, BYPASS índice 1 — correção do lead ~15:25) no IPA EXTERNAL IOS com **BYPASS HISTÓRICO** — atrasa a hora do histórico de login do jogo; **proxy novo independente do Proxy Remote**; botão **“Baixar certificado”** (abre a instalação do CA do mitmproxy); botão **“Conectar”** (instala perfil de **VPN IKEv2** com certificado embutido; OnDemand conecta automaticamente); **stepper 1–48 h** (default 2); status/instruções (confiar no certificado em Ajustes→Geral→Sobre→Configurações de Confiança; perfil VPN é separado); visual bonito/no tema; nada de alerta feio; **sem smoke/prints** (mockup/revisão estática); URLs do serviço novo virão do infra (`/bypass/ca`, `/bypass/profile`, `/bypass/hours`, `/bypass/status`) — **configuráveis**; **não** usar Proxy Remote/keys; **decisão final ~15:45: host `https://proxyios.online` + `/bypass/*`, serviço novo isolado (§15.18.3)**; bump alvo **1.1.0/build 14**. ios-ui implementa; design entrega spec/mockups/assets. Sem `.m` editado pelo design.

**Entregas de design (no disco):**
- Mockups: **`Design/Mockups/ex-bypass-iphone.png`** (ATIVO — serviço ok, 780×2204), **`ex-bypass-preparo-iphone.png`** (EM PREPARAÇÃO — base URL vazia, 780×2238), **`ex-bypass-ipad.png`** (1668×2390). Preview: `bypass`, `bypass-preparo`, `bypass-ipad`; (`ex-bypass-ativo-iphone.png` foi removido após o contrato final: sem detecção de VPN local não existe estado “VPN conectada”.) `build_preview.py` com tab bar de **3 abas** (336 pt) — **todos os mockups** (Home/Conta/modais/Login/etc.) foram regenerados com as 3 abas na ordem **Início · BYPASS · Conta**; `ex-overview.png` regenerado.
- **UIIcons:** adicionados **`clock`** (`clock`, `clock.arrow.circlepath`) e **`info`** (`info.circle`, `info.circle.fill`) → **19 glifos / 57 PNGs / 29 mapeamentos SF** (`Design/UIIcons/{svg,*.png,manifest.json}`, `ui-icons-preview.png`); `make_ui_icons.py` atualizado. `Design/UIIcons/README.md` atualizado (19/29).
- Validação: **32/32 PASS**.

#### 15.18.1 Tab bar — 3 abas: **Início · BYPASS · Conta** (`BYPASS` = índice 1)

> **Ordem canônica (decisão do lead, 19/12 ~15:25):** **Início (0) · BYPASS (1) · Conta (2)** — a aba BYPASS fica no **meio**, não no fim. `EXMainTabController` já está `@[home, bypass, account]` e os debug hooks usam `bypass`/`bypass-bottom` → índice **1** e `account`/`account-bottom` → índice **2**. Mockups/preview regenerados nessa ordem (aba do meio selecionada em `ex-bypass-*.png`).

- `_pages = @[home, bypass, account]`; **BYPASS = índice 1**; **Conta = índice 2**; ordem **Início · BYPASS · Conta**. `EXMainTabController` adiciona `EXBypassViewController` no loop existente (mesmo `additionalSafeAreaInsets.bottom = 108`).
- **Pill:** largura **336 pt** (era 244; ≤ view−32 → **328 em 360**), altura 58, raio 29, padding 5, spacing 4; 3 abas iguais: **105,3 pt** cada em 390 / 102,7 em 360 (medido no mock). Mesmo gradiente/borda/selected pill de hoje. Em layout de 320: pill 288 → abas 88 pt (label 10.5 cabe).
- **Ícone:** `clock` (SF `clock`); no `EXTabButton.ex_applyChosen`, adicionar `else if ([_symbolName isEqualToString:@"clock"]) fallback = @"clock";` para o fallback cair no `UIIcons/clock.png` (hoje o default `circle.fill` daria só um ponto). Ícone 18.5 medium; escolhido branco / não escolhido `.58` / desabled `.28`; label 10.5 semibold **`BYPASS`** (caixa alta, como pedido). `accessibilityLabel = @"BYPASS"`.
- **Hooks (índices):** `EX_DEBUG_SCREEN=bypass`/`bypass-bottom` → índice **1**; `account`/`account-bottom` → índice **2**; `home` → 0. (Já implementados no MainTab; sem smoke agora.)
- `EXTabButton`/pill continuam os mesmos; `Home`/`Conta` inalterados exceto a pill mais larga.

#### 15.18.2 Tela BYPASS — top → bottom (iPhone 390; iPad mesma ordem, inner 980)

1. **Topbar (44):** wordmark `EXTERNAL IOS` (15 bold) + pill neutra **`● BYPASS`** (outline `.10`, dot; não é a pílula de licença) + **refresh** 44 (reconsulta `/bypass/status`). `accessibilityLabel` refresh = `Atualizar status do BYPASS`.
2. **Pagehead:** eyebrow **`HISTÓRICO DE LOGIN`** (rule); título **30 bold, `BYPASS HISTÓRICO`** (caixa alta literal; 1 linha em 360 e 390 — mock 34,5 px; `numberOfLines=0` por segurança); lead 14 `.68`: **`Atrase a hora do histórico de login no Free Fire e escolha por quantas horas.`** (2 linhas; max-width 340). Spacings 8/8; → status 14.
3. **Status strip** (visual do `EXAccessBannerView`: padding 10/12, radius 16, border `.10`, círculo 32 com `clock`, título 12.5 semibold, detalhe 11.5 `.52`, badge 22 à direita; margin-top 14). **Contrato final: 4 estados** — não há `vpn_connected`/`certificate_installed` nem `NEVPNManager`; o app **não sabe** se a VPN está conectada ou se o certificado foi confiado, então não mostra `DESCONECTADO`/`CONECTADO`/`CONECTANDO`/`CONFIGURAR`:
   | estado | badge | título | detalhe |
   |---|---|---|---|
   | em preparação (base vazia / `service=preparing`) | `EM PREPARAÇÃO` (`EXBadgeStyleMuted`) | `Bypass em preparação` | `O serviço novo ainda não está disponível.` |
   | verificando | `VERIFICANDO` (`EXBadgeStyleBusy` + spinner) | `Verificando status…` | `Consultando o serviço BYPASS.` |
   | ativo (`service=ready`, token ok) | `ATIVO` (`EXBadgeStyleSolid`, sólido) | `Bypass ativo` | `Histórico atrasado em {h} h · use Conectar para ativar a VPN.` |
   | ativo, mas `auth_required` sem token | `ATIVO` (solid) | `Bypass ativo` | `O serviço exige autenticação do app. Configure o token do BYPASS.` |
   | indisponível (base configurada, GET falhou) | `INDISPONÍVEL` (outline) | `Bypass indisponível` | `Não foi possível falar com o serviço. Toque em atualizar para tentar de novo.` |
   - `ATIVO` significa **serviço/horas ok** (não afirma VPN conectada — o texto diz “use Conectar para ativar a VPN”). Ícone do círculo é sempre `clock` (sem `alert` no strip).
   - **EM PREPARAÇÃO:** `Baixar certificado`/`Conectar` desabilitados (opacidade `.35`, `enabled=NO`); stepper continua local (`Salvo neste aparelho`). **VERIFICANDO/INDISPONÍVEL:** botões também desabilitados até o status ficar `ready` (+ refresh para tentar de novo); stepper local. Sem alerta.
4. **Painel `HORAS DE ATRASO`** (`EXSurfaceView`/panel r22, border `.10`, padding 16, margin-top 12): header eyebrow `HORAS DE ATRASO` + `clock` 16 `.52`; **stepper**: `−` 46×46 círculo (border `.24`, bg `.045`, glifo `−` 24), valor mono **30 semibold `2`** + unidade `h` 16 `.52`, `+` 46×46; gap 22; alinhado ao centro; botões desabilitados (opacidade .30) em 1 e 48; **1–48 h, default 2**; rodapé do painel: esquerda `Entre 1 e 48 horas · padrão 2 h` (11 `.52`); direita estado de salvamento mono 9.5: **`✓ Salvo`** / `Salvando…` / `Salvo neste aparelho` / `Não foi possível salvar`.
   - **Auto-save (sem botão salvar):** cada toque em −/+ atualiza o valor na hora e agenda **debounce 450 ms** → `POST /bypass/hours` `{ "hours": N }`; enquanto salva → `Salvando…`; sucesso → `✓ Salvo`; falha/offline → persiste local (`NSUserDefaults`, chave `EXBypassHoursLocal`, default 2, clamp 1–48) e mostra `Salvo neste aparelho` (sem alerta); próximo toque tenta de novo. Valor inicial: local; ao carregar `GET /bypass/status`/`hours` reconcilia (servidor vence se válido).
   - **A11y:** `−` label `Diminuir horas`, `+` `Aumentar horas`; valor `Atraso de 2 horas`; após mudar, `EXTheme announce:@"Atraso de 3 horas"`; alvos 46 (≥44); haptic selection opcional.
5. **Painel `COMO ATIVAR`** (mesmo panel, margin-top 12): header eyebrow `COMO ATIVAR` + badge **`2 PASSOS`** (outline).
   - **Passo 1** — círculo numerado 24 (border `.24`, mono 11); título 14 semibold **`Baixar certificado`**; sub 12 `.52`: **`Instale o certificado de segurança do BYPASS para confiar na conexão.`** (evitar jargão “mitmproxy” na UI; docs podem citar); nota 11.5 `.52` com `info` 13: **`Depois de baixar, confie no certificado em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.`**; botão **secundário** (glass/outline, 52, raio 26, ícone `shield_check` 16) **`Baixar certificado`** — alinhado à coluna do texto (indent 36 no mock; largura total −36), habilitado só quando `ready && ca_ready`. Ação: abrir **em Safari** `https://<base>/bypass/ca` (+`?token=` se houver token; é um `.mobileconfig` **CA-only** que o Safari instala) via `UIApplication openURL:`; se falhar: notice inline `Não foi possível abrir o Safari` / `Verifique sua conexão e tente novamente.` (sem alerta).
   - **Divisor** 1 pt `.08` (16/16).
   - **Passo 2** — número `2`; título **`Conectar VPN`**; sub 12 `.52`: **`Instale o perfil de VPN IKEv2. Com OnDemand, o iPhone conecta automaticamente.`**; nota com `lock` 12: **`O perfil de VPN é separado do certificado.`**; botão **primário** (branco, 52, raio 26, ícone `lock` 16) **`Conectar`** — habilitado só quando `ready && profile_ready && !tokenMissing`; ação: abrir em Safari `https://<base>/bypass/profile` (+`?token=` se houver token; `.mobileconfig` IKEv2 + cert + CA + OnDemand). O iOS mostra a revisão/instalação do perfil; **o app não instala silenciosamente**; após instalar, o OnDemand conecta sozinho. Se falhar a abertura: mesmo notice inline.
   - **Linha de prontidão + notices (implementação):** abaixo de `Conectar`, `Certificado: pronto · Perfil VPN: pronto` (de `ca_ready`/`profile_ready`; em preparo `em preparação`, em indisponível `indisponível`; com `tokenMissing` acrescenta ` · token ausente`). Notices inline: `Safari aberto — perfil VPN` / `Safari aberto — certificado` (info, ao abrir URL), `Não foi possível abrir o Safari` (erro), `Token do BYPASS ausente` — `O serviço exige autenticação do app. Configure o token do BYPASS para baixar o perfil da VPN.` (quando `auth_required` sem token; `Conectar` desabilitado). **Sem alertas.**
   - **Não** existe “Salvar” no painel de conexão; estados vêm do status strip. **Sem `UIAlertController`** em nenhuma ação (abrir Safari, falha de URL, erro de API, status).
6. **`Ajuda`** (quiet, 44 alto, `info` 14 + `Ajuda`, `.62`, centrado): abre **card custom** (mesma família EXSuccessModal/EXAccess: dim .82 sem blur, card 326/r28, título **`COMO ATIVAR O BYPASS`**, 3 passos numerados, nota e botão **`Entendi`** 52) — nunca alerta nativo. Copy (implementação): `1. Baixe o certificado e instale o perfil. Depois confie nele em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.` / `2. Toque em Conectar e instale o perfil da VPN IKEv2. O OnDemand conecta a VPN sozinho.` / `3. Escolha de 1 a 48 horas. O histórico de login do Free Fire passa a aparecer atrasado.` / nota do rodapé (VPN separada; histórico só enquanto o BYPASS estiver ativo) / `Entendi`.
7. **Trust/foot:** `lock` 12 + **`O ajuste vale apenas para o histórico de login do Free Fire.`** (11.5 `.52`, centrado, margin-top 16; `numberOfLines=0`). Depois, a tab bar flutuante (overlay fixo; no mock aparece ao fim).

Medidas do mock (Playwright, 390): h1 1 linha (34,5 px), tab bar 336×58, abas 105,3; step 46×46; botões 52×288; Ajuda 44; em 360: h1 1 linha, tab bar 328 / abas 102,7, botões 52×258. iPad: inner 980, mesmos componentes; h1 1 linha; mock `ex-bypass-ipad.png`.

#### 15.18.3 Configuração/URLs, API e estados (para ios-ui/ios-core/infra)

- **Configurável, serviço novo isolado (implementação final):** base em `EXBypassServiceBaseURL` (constante, **default `@""`**) ou `Info.plist` `EX_BypassBaseURL` ou env `EX_BYPASS_BASE_URL` (precedência env > plist > constante). **Vazia por default → EM PREPARAÇÃO**, sem chamadas. **Decisão final do lead/usuário (~15:45):** o host é **`https://proxyios.online` + `/bypass/*`** (mesma VPS, **serviço novo isolado**; sslip removido; o host fica só em comentário no código até o deploy). **Permitido apenas `/bypass/*` nesse host**; **não** usar `/api/external`, keys/licenças/funções do Proxy Remote. **Base = origem** (`https://proxyios.online`, sem sufixo) → URLs finais **`https://proxyios.online/bypass/ca|profile|hours|status`**; o joiner tolera defensivamente uma base terminada em `/bypass` (sem duplicar). A constante `EXBypassServiceBaseURL` segue `@""` → **EM PREPARAÇÃO** até o deploy. Token opcional: env `EX_BYPASS_TOKEN`/`EXBypassToken`, plist `EX_BypassToken`/`EXBypassToken`, constante `EXBypassServiceToken` (default `@""`); enviado como header **`X-Bypass-Token`** em `POST /bypass/hours`/endpoints protegidos e como **`?token=<urlencoded>`** em `/bypass/ca` e `/bypass/profile` (Safari não manda header); nunca logado. Endpoints: `GET /bypass/status`, `POST /bypass/hours` (`{"hours":N}`), `GET /bypass/ca` (`.mobileconfig` CA-only), `GET /bypass/profile` (`.mobileconfig` IKEv2 + cert + CA + OnDemand). HTTPS only/ATS; timeout **5 s** (recurso 8 s); sem retry agressivo; normalizar barra final.
- **Contrato final (infra/ios-core):** `GET /bypass/status` → `{ "service": "ready"|"preparing", "hours": 1..48, "ca_ready": bool, "profile_ready": bool, "auth_required": bool }` (`ca_ready`/`profile_ready` default YES; `auth_required` default NO; `hours` clamp 1–48; ausentes tolerados). **Não existem `vpn_connected`/`certificate_installed`** e **não há `NEVPNManager`** → o app não afirma VPN conectada nem certificado confiado; `ca_ready`/`profile_ready` são prontidão do **serviço** e habilitam os botões/linha de prontidão. `POST /bypass/hours` body `{"hours": N}` → 2xx; falha/rede → local + `Salvo neste aparelho`. Erro HTTP/rede no status → `INDISPONÍVEL`; base vazia/`service=preparing` → `EM PREPARAÇÃO`.
- **VPN/certificado:** sem detecção local; as instruções mandam baixar o CA, **confiar em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados**, e instalar o perfil VPN IKEv2 (OnDemand conecta sozinho). Copy do strip `ATIVO` usa “use Conectar para ativar a VPN.” (não “VPN conectada”).
- **Ciclo de vida:** `viewWillAppear` + `UIApplicationDidBecomeActiveNotification` → refresh status (ao voltar do Safari/Ajustes); botão refresh; `GET` em voo cancela/ignora anterior; carregar local antes para pintar o stepper. Sem polling contínuo.
- **Ações:** `UIApplication openURL:` (Safari) para `/bypass/ca` e `/bypass/profile`; não usar `SFSafariViewController` para `.mobileconfig` (Safari é o fluxo de instalação de perfil). Nenhum `UIAlertController` para erro/status/ajuda.
- **Docs/tests:** `EXTERNAL-README.md`/`BUILD-EXTERNAL.md` — seção BYPASS (URLs config, como instalar CA/confiar, conectar VPN, horas, riscos/limites, “servidor novo separado do Proxy Remote”); `verify_external_ios.py`: asserts estáticos de aba BYPASS/índice 1, strings, `proxyios.online` permitido **só** com `/bypass/*` (serviço novo isolado), sem `/api/external`/keys do Proxy Remote, URLs configuráveis, sem UIAlertController na tela; atualizar contagem de UIIcons (19/57; se algum assert contar 17/51 — não achei assert de contagem, mas README/doc devem refletir 19). Bump `1.1.0`/`14` (lead).

#### 15.18.4 Estados de API x UI (resumo p/ implementação)

| condição | strip | stepper/salvar | botões |
|---|---|---|---|
| base URL vazia / `service=preparing` | `EM PREPARAÇÃO` + `Bypass em preparação` | local; `Salvo neste aparelho` | desabilitados `.35` |
| GET status em andamento | `VERIFICANDO` (Busy + spinner) | local/ativo | desabilitados até `ready` |
| GET ok, `ready`, token ok | `ATIVO` + `Bypass ativo` / `Histórico atrasado em {h} h · use Conectar para ativar a VPN.` | ativo; `✓ Salvo` | `Baixar certificado` se `ca_ready`; `Conectar` se `profile_ready` |
| GET ok, `ready`, `auth_required` sem token | `ATIVO` + `O serviço exige autenticação do app. Configure o token do BYPASS.` | ativo | `Conectar` desabilitado; `Baixar certificado` se `ca_ready`; notice `Token do BYPASS ausente` |
| GET falhou (base configurada) | `INDISPONÍVEL` + `Bypass indisponível` | local; `Salvo neste aparelho` | desabilitados até `ready` |
| POST hours em voo | — | `Salvando…` | — |
| POST hours ok | — | `✓ Salvo` | — |
| POST hours falhou | — | `Salvo neste aparelho` | — |

#### 15.18.5 Checklist de aceite (estático; sem smoke)

- [ ] aba `BYPASS` no **meio** (índice **1**; ordem Início · BYPASS · Conta) na pill de 3 itens (336 pt; ≤ view−32), ícone `clock` (+ fallback `clock` no UIIcons), label `BYPASS`; Início (0) e Conta (2) mantidos; página `EXBypassViewController` no MainTab (additionalSafeAreaInsets 108); debug `bypass*` → índice 1, `account*` → índice 2.
- [ ] Tela: topbar + pill BYPASS + refresh; eyebrow `HISTÓRICO DE LOGIN`; título **`BYPASS HISTÓRICO`**; lead; status strip (estados acima); painel `HORAS DE ATRASO` com stepper 1–48 default 2, valor `2 h`, auto-save, fallback local, `Salvo`/`Salvando…`; painel `COMO ATIVAR` (1 `Baixar certificado` → `/bypass/ca`; 2 `Conectar VPN` → `/bypass/profile`; instruções de confiança + “VPN separado do certificado”); `Ajuda` custom; trust line.
- [ ] Sem `UIAlertController` na BYPASS; sem `/api/external`/keys do Proxy Remote e sem “Proxy Remote” na UI; `proxyios.online` permitido **só** com `/bypass/*` (serviço novo isolado; decisão final lead/usuário ~15:45); URLs configuráveis (`EXBypassServiceBaseURL`/`EX_BypassBaseURL`/`EX_BYPASS_BASE_URL`, vazio default → EM PREPARAÇÃO; token `EXBypassServiceToken`/`EX_BypassToken`/`EX_BYPASS_TOKEN`, header `X-Bypass-Token` + `?token=` no Safari); HTTPS/ATS; timeout 5 s; tratamento de erro sem crash.
- [ ] Status: 4 estados (EM PREPARAÇÃO/VERIFICANDO/ATIVO/INDISPONÍVEL); `ATIVO` não afirma VPN conectada; `ca_ready`/`profile_ready`/`auth_required`; `auth_required` sem token → `Conectar` desabilitado + notice `Token do BYPASS ausente`; refresh ao voltar do Safari/Ajustes; sem polling; sem inventar estado.
- [ ] A11y: labels dos botões (`Baixar certificado`, `Conectar`, `Ajuda`, refresh), stepper (`Diminuir horas`/`Aumentar horas`, valor `Atraso de N horas`, announce), tab `BYPASS`; alvos 46/52/44; Dynamic Type quando disponível (título/lead/panel; body EXLabel etc. seguem o padrão atual); contraste `.68/.52`; Reduce Motion (transição da tab já respeita; sem animações novas obrigatórias).
- [ ] Testes/verifier atualizados (aba BYPASS/índice 1, strings, config, no-alert); UIIcons 19 glifos/57 PNGs/29 SF; docs (`EXTERNAL-README`/`BUILD-EXTERNAL`/`Design/README`/`UIIcons/README`); bump 1.1.0/build 14.
- [ ] Comparar com `ex-bypass-iphone.png` (ATIVO), `ex-bypass-preparo-iphone.png` (EM PREPARAÇÃO) e `ex-bypass-ipad.png`.

**Contrato final aplicado (infra/ios-core, ~15:35):** 4 estados, sem `vpn_connected`/`cert_installed`/NEVPNManager, `ca_ready`/`profile_ready`/`auth_required`; `?token=` no CA/perfil; base vazia default; `EXBypassHoursLocal`; timeouts 5 s/8 s; debounce 450 ms. **Bate com o código de `EXBypassViewController.m` (78 KB, 15:30) e `EXMainTabController.m` (`@[home,bypass,account]`, índice 1, debug account=2/bypass=1).** `Info.plist` ainda em **1.0.12 (13)** — bump 1.1.0/14 fica com lead/ios-core. **Host final (lead/usuário, ~15:45):** `https://proxyios.online` + `/bypass/*`, mesma VPS, serviço novo isolado; sslip removido; `EXBypassServiceBaseURL` segue vazia → EM PREPARAÇÃO até deploy. Gates finais ios-ui: verify **242 OK/0**, static 32/1 skip, runtime 15, clang 11 UI 0 diag; **task-47 concluída**. Verificação estática (grep): sem `UIAlertController`, sem `/api/external`/keys Proxy Remote no Bypass (`proxyios.online` só com `/bypass/*`), copy/medidas/estado/auto-save/token conferem; `Ajuda` é overlay custom (título 25, 3 passos, `Entendi` 52, X dentro).

**Avaliação de design:** a aba segue a linguagem das outras (wordmark + pill, pagehead, painéis r22, badges, EXActionButton) com uma hierarquia simples: **status → horas → como ativar → ajuda**. O stepper grande é o foco da tela; os dois botões aparecem como passos numerados com instruções visíveis (confiança do certificado e aviso de VPN separada), sem alertas nativos. O tom evita jargão (“mitmproxy” fica nos docs) e não menciona Proxy Remote. Sem smoke/prints nesta rodada (pedido do usuário); revisão visual final quando houver artifact 1.1.0.

*Validação do design: 32/32 PASS. Sem edições de `.m` pelo design.*

---

### 15.19 task-49 — BYPASS v2: VPN direta (NEVPNManager), certificado único `/bypass/roots`, botão vermelho `Desconectar`

**Pedido do usuário (lead, 19/12 ~16:05):** (a) **um único perfil de certificados (2 CAs raiz juntas)** em “Baixar certificado” → `/bypass/roots`; (b) **Conectar liga a VPN sozinho** (NEVPNManager; **sem Safari/perfil VPN**); (c) quando **conectado**, botão principal **vermelho “Desconectar”**; estados reais **Conectando/Conectada/Desconectada/Desconectando**; **status do serviço separado do estado da VPN** (`INDISPONÍVEL` era bloqueio do proxy; já corrigido). Sem smoke; validação estática/mockups. Alvo **1.2.0/build 16**. ios-core/ios-ui implementam; design entrega §15.19 + mockups/copy.

**Mockups (no disco):** `Design/Mockups/ex-bypass-iphone.png` (VPN desconectada + serviço ativo, 780×2386), **`ex-bypass-conectando-iphone.png`** (780×2386), **`ex-bypass-conectada-iphone.png`** (botão vermelho, 780×2386), **`ex-bypass-indisponivel-iphone.png`** (**VPN conectada + SERVIÇO INDISPONÍVEL** → prova que não bloqueia, 780×2386), **`ex-bypass-preparo-iphone.png`** (serviço em preparação, botões `.35`, 780×2350), **`ex-bypass-ipad.png`** (VPN conectada, 1668×2390). Preview: `bypass`, `bypass-conectando`, `bypass-conectada`, `bypass-indisponivel`, `bypass-preparo`, `bypass-ipad`. `ex-bypass-ativo-iphone.png` não existe mais. Validação: **32/32 PASS**.

#### 15.19.1 Novo fluxo de 2 ações (substitui o de §15.18)

- **`Baixar certificado`** (secundário 52, `shield_check`, indent 36 no mock): abre **Safari** `https://proxyios.online/bypass/roots` (`?token=` se houver token) → **UM `.mobileconfig` com as duas CAs raiz** — **BYPASS MITM CA + BYPASS VPN CA** (sem identidade/senha). Instrução na tela: **`Depois de instalar, ative a confiança total para as duas CAs em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.`** `/bypass/ca` e o antigo CA-only **não são mais usados** (rota antiga removida do app/docs).
- **`Conectar`** (passo 2; **não abre Safari**): o app baixa **`/bypass/profile` em memória** via `NSURLSession` (header `X-Bypass-Token`; sem `?token=`), importa a identidade PKCS#12 para o Keychain (`SecPKCS12Import`), cria a configuração **IKEv2** no `NEVPNManager` (serverAddress/remoteIdentifier `proxyios.online`, localIdentifier do payload, Certificate auth com identity persistente, issuer `BYPASS VPN CA`, server CN `proxyios.online`, AES-256/SHA2-256/DH14, PFS, DPD High, **OnDemand OFF**) e chama `startVPNTunnel`. **Sem instalar perfil VPN no Safari**; 1ª vez o iOS pode pedir permissão de VPN (sistema).
- **`Desconectar`** (quando `Conectada`): `stopVPNTunnel`; estados reais via `NEVPNStatusDidChangeNotification`.
- Texto: sub passo 2 **`O app cria e liga a VPN IKEv2 sozinho. Não é preciso instalar perfil de VPN no Safari.`**; nota lock **`A VPN é criada e ligada pelo app — o certificado é um perfil separado.`**; removido o antigo `connectionDetailLabel` (“Certificado pronto · Perfil VPN pronto”).
- **Remover da UI** (grep): “instale o perfil da VPN”, “instale o perfil de VPN IKEv2”, “OnDemand”, “conecta automaticamente”, “Safari aberto — perfil VPN”, “/bypass/ca”.

#### 15.19.2 Status em DOIS blocos independentes

**A. Strip de VPN (principal, logo abaixo do pagehead — mesmo visual do access banner: círculo 32, título 12.5 semibold, detalhe 11.5 `.52`, badge 22; margin-top 14).** Dirigido **só** por `NEVPNManager` (`NEVPNStatusDidChangeNotification`); refresh do topo **não** mexe nele.

| estado real | ícone | badge | título | detalhe |
|---|---|---|---|---|
| Desconectada | `power` | `DESCONECTADA` (outline) | `VPN desconectada` | `Toque em Conectar para ligar a VPN do BYPASS.` |
| Conectando (`Connecting`/`Reconnecting`) | spinner | `CONECTANDO` (Busy + spinner) | `Conectando VPN…` | `Aguardando o iPhone concluir a conexão.` |
| Conectada (`Connected`) | `shield_check` | `CONECTADA` (solid branco + dot) | `VPN conectada` | `A VPN do BYPASS está ligada. Histórico atrasado em {h} h.` |
| Desconectando (`Disconnecting`) | spinner | `DESCONECTANDO` (Busy + spinner) | `Desconectando VPN…` | `Aguardando o iPhone encerrar a conexão.` |
| Indisponível neste aparelho (`Unavailable`, simulador) | `power` | `DESCONECTADA` (outline) | `VPN desconectada` | `VPN indisponível neste aparelho.` |
| `Failed`/`Unknown` | `power` | `DESCONECTADA` (outline) | `VPN desconectada` | `Toque em Conectar para ligar a VPN do BYPASS.` (+ notice inline se houver erro) |

- **Erro de conectar/desconectar:** `EXNoticeView` **inline** abaixo do strip (sem alerta): título **`Não foi possível conectar a VPN`** (ou **`Não foi possível desconectar a VPN`** quando a falha for do `stopVPNTunnel` — ver revisão), mensagem real amigável (ex.: `Verifique a permissão de VPN do app e tente novamente.`); o strip volta ao estado real (normalmente `DESCONECTADA`) e o botão a `Conectar`; a notice some ao tentar de novo. Sem `UIAlertController`.
- **`INDISPONÍVEL` do serviço nunca altera este strip** (nem esconde/desabilita `Desconectar`). Se VPN conectada e `/bypass/status` falhar → strip `VPN conectada` + botão vermelho `Desconectar` + painel `SERVIÇO` = `INDISPONÍVEL` (mock `ex-bypass-indisponivel-iphone.png`).

**B. Painel `SERVIÇO` (discreto; r22/p16; margin-top 12):** header eyebrow `SERVIÇO` + badge; descrição 12 `.52`:

| estado do serviço | badge | descrição |
|---|---|---|
| ativo (`service=ready`) | `ATIVO` (outline) | `Serviço disponível. O atraso é aplicado enquanto a VPN estiver conectada.` |
| em preparação (base vazia/`preparing`) | `EM PREPARAÇÃO` (muted) | `O serviço novo ainda não está disponível.` |
| indisponível (GET status falhou) | `INDISPONÍVEL` (outline) | `Não foi possível falar com o serviço. Toque em atualizar para tentar de novo.` |
| verificando (GET em voo) | `VERIFICANDO` (Busy + spinner) | `Consultando o serviço BYPASS.` |

- `auth_required` sem token: serviço segue `ATIVO`; **`Conectar` desabilitado** + notice **`Token do BYPASS ausente`** (mensagem: `O serviço exige autenticação do app. Configure o token do BYPASS para conectar a VPN.`); `Desconectar` continua habilitado se já conectada. `Baixar certificado` segue habilitado se base configurada.
- **Regra de habilitação (independente dos dois blocos):** em `EM PREPARAÇÃO` (base vazia/`service=preparing`): `Baixar certificado` e `Conectar` desabilitados (`.35`); se a VPN já estiver conectada, **`Desconectar` vermelho segue habilitado**. Em `INDISPONÍVEL`: **manter** `Baixar certificado`/`Conectar` habilitados (a URL/perfil podem funcionar; falha → notice inline). `Conectar` exige base configurada, `!tokenMissing`, estado `Desconectada`.
- Refresh (topbar) = só `/bypass/status`; VPN é ao vivo. Sem polling; sem `vpn_connected` no status.

#### 15.19.3 Botão principal — máquina de estados + vermelho `Desconectar`

| estado VPN | botão principal (passo 2) | ícone | habilitado? |
|---|---|---|---|
| Desconectada | `Conectar` — **Primary branco** 52 | `power` | sim (base ok, token ok, não preparo) |
| Conectando | `Conectando…` — **loading** (spinner, sem cor) | spinner | não (disabled) |
| **Conectada** | **`Desconectar` — vermelho destrutivo** 52 | `power` | **sim** (sempre; inclusive serviço indisponível/preparo) |
| Desconectando | `Desconectando…` — **loading** mantendo o estilo destructive (pill vermelho, spinner; aceito na revisão estática) | spinner | não (disabled) |

- **Token vermelho (novo token semântico, exceção pedida pelo usuário):** **`EXDanger` = `#FF453A`** (iOS systemRed dark) como **fill**; texto/ícone **`#050505`** → contraste **6,2:1** (AA). Raio 26, altura 52, `16 semibold`, tracking .2, sombra `0 18px 36px -20px rgba(255,69,58,.35)`; pressionado opacidade .82; desabilitado .45. **Só** o botão `Desconectar` usa vermelho; badges/notices/erros seguem monocromáticos. Implementação sugerida: `EXActionButtonStyleDestructive` + tokens `EXDSDanger`/`+[EXTheme danger]`; `accessibilityLabel = @"Desconectar VPN"`; `Conectar` = `"Conectar VPN"`; loading anuncia `Conectando…`/`Desconectando…`.
- Toque `Desconectar` → `stopVPNTunnel`; toque `Conectar` → fluxo de import+config+start acima; durante `Conectando…`/`Desconectando…` botão desabilitado (sem double-tap). Haptic success/erro + announce (`VPN conectada`/`VPN desconectada`) opcionais; `Reduce Motion` respeitado.

#### 15.19.4 `COMO ATIVAR` (2 passos) + `Ajuda` — copy nova (sem “instale perfil VPN”/OnDemand)

- **Passo 1** — número 24; `Baixar certificado`; sub **`Um único perfil com as duas CAs raiz do BYPASS.`**; nota info **`Depois de instalar, ative a confiança total para as duas CAs em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.`**; botão secundário 52 **`Baixar certificado`** → Safari `/bypass/roots`.
- **Divisor**.
- **Passo 2** — número; `Conectar VPN`; sub **`O app cria e liga a VPN IKEv2 sozinho. Não é preciso instalar perfil de VPN no Safari.`**; nota lock **`A VPN é criada e ligada pelo app — o certificado é um perfil separado.`**; botão conforme §15.19.3.
- **`Ajuda`** (quiet 44) → overlay custom `COMO ATIVAR O BYPASS` (título 25, 3 passos, `Entendi` 52, X): **`1. Baixe o certificado e instale o perfil com as duas CAs raiz do BYPASS.`** / **`2. Ative a confiança total para as duas CAs em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.`** / **`3. Toque em Conectar. O app cria e liga a VPN IKEv2; quando quiser, toque em Desconectar.`** / nota **`A VPN é ligada e desligada pelo app — não é preciso instalar perfil de VPN no Safari. Na primeira vez, o iPhone pode pedir permissão; toque em Permitir.`** / `Entendi`.
- **Permanecem (§15.18):** topbar/pill `BYPASS`/refresh, pagehead, painel `HORAS DE ATRASO` (stepper 46, 1–48, default 2, auto-save 450 ms, `EXBypassHoursLocal`, estados `✓ Salvo`/`Salvando…`/`Salvo neste aparelho`), trust, tab bar `Início · BYPASS · Conta` (índice 1), Ajuda shell, base config (`EXBypassServiceBaseURL`/`EX_BypassBaseURL`/`EX_BYPASS_BASE_URL`; vazia → EM PREPARAÇÃO; host=`https://proxyios.online`, `/bypass/*`), token (`X-Bypass-Token`; `?token=` no `/bypass/roots`).
- Medidas do mock: strip VPN → painel SERVIÇO 12 → HORAS 12 → COMO ATIVAR 12; h1 1 linha; tab bar 336; botão principal 52; Ajuda 44. Mock `ex-bypass-iphone.png` etc. (780×2386; preparo 2350; iPad 2390).

#### 15.19.5 Checklist de aceite (estático; sem smoke)

- [ ] `Baixar certificado` → `/bypass/roots` (Safari; UM `.mobileconfig` com 2 CAs raiz; sem `/bypass/ca`); copy “um único perfil com as duas CAs raiz” + confiança total para as duas em Ajustes→…; botão secundário 52.
- [ ] `Conectar` **não abre Safari**: baixa `/bypass/profile` em memória (X-Bypass-Token), importa P12/Keychain, cria config IKEv2 NEVPNManager e chama `startVPNTunnel`; sem OnDemand; erros inline (`Não foi possível conectar a VPN`, sem alerta); token ausente → `Conectar` desabilitado + notice `Token do BYPASS ausente`.
- [ ] Estados reais via `NEVPNStatusDidChangeNotification`: `DESCONECTADA`/`CONECTANDO`/`CONECTADA`/`DESCONECTANDO` no strip; `Conectando…`/`Desconectando…` loading disabled; `Conectar` Primary branco; `Desconectar` **vermelho #FF453A/#050505** (contraste 6,2:1) só em `CONECTADA`; a11y `Desconectar VPN`; `stopVPNTunnel` no toque.
- [ ] **Separação:** VPN strip independe do serviço; `INDISPONÍVEL`/`EM PREPARAÇÃO`/`VERIFICANDO`/`ATIVO` no painel `SERVIÇO`; VPN conectada + serviço indisponível mantém `VPN conectada` + `Desconectar` vermelho (mock); refresh só serviço; sem `vpn_connected` no status; sem `UIAlertController`.
- [ ] Copy nova de `COMO ATIVAR` e `Ajuda`; **sem** “instale o perfil da VPN”, “OnDemand”, “conecta automaticamente”, “Safari aberto — perfil VPN”, `/bypass/ca` na UI; Ajuda custom com `Entendi`; trust inalterado.
- [ ] Mantidos: tabbar 3 abas (Início · BYPASS · Conta), horas 1–48 default 2/auto-save 450 ms, token/base configuráveis, `EXBypassHoursLocal`; sem `/api/external`/keys Proxy Remote; host `proxyios.online` só com `/bypass/*`.
- [ ] Build: `-framework NetworkExtension`, entitlement `com.apple.developer.networking.vpn.api = [allow-vpn]` em `entitlements-trollstore.plist` (avaliar demais), guarda de simulador; bump **1.2.0/build 16**; testes/verifier atualizados (remover asserts “sem NetworkExtension” etc.); docs `EXTERNAL-README`/`BUILD-EXTERNAL`.
- [ ] Comparar com os 6 mockups; revisão estática quando `EXBypassVPNManager`/UI v2 estiverem no disco.

**Revisão estática da implementação (19/12 ~16:35; `EXBypassViewController.m` 90 KB, `EXBypassVPNManager.h/.m` 36 KB, `EXTheme` destructive, `EXMainTabController`):** conferem VPN strip independente + copy exata (incl. `Reasserting`→Conectando, `Unavailable`→`VPN indisponível neste aparelho.`), painel `SERVIÇO` (4 estados/descrições), botão `Conectar`/`Conectando…`/`Desconectar`/`Desconectando…` (red `#FF453A`/`#050505`, 52/26, 16/.2, .82/.45, a11y `Desconectar VPN`), `Desconectar` habilitado sempre em `Conectada` (inclusive serviço INDISPONÍVEL/preparo), `Conectar` com base+token+não-preparo, notice `Token do BYPASS ausente`, erro inline abaixo do strip, `Baixar certificado`→`EXBypassRootsPath` (`/bypass/roots`, `?token=`), copy de passo/nota/Ajuda (sem OnDemand/perfil VPN no Safari), `connectionDetailLabel` removido, painéis na ordem pagehead→VPN→erro→SERVIÇO→horas→COMO ATIVAR→Ajuda→trust, sem `UIAlertController`; static tests 33/33. **Nits apontados à ios-ui — RESOLVIDOS (19/12 ~16:45):** (1) `_vpnErrorTitle` dinâmico: falha de `disconnectWithCompletion:` mostra **`Não foi possível desconectar a VPN`** + mensagem real e a notice **permanece mesmo se o estado seguir `Connected`** (condição `_vpnErrorMessage.length && !busy`); falha de connect usa `Não foi possível conectar a VPN`; ambos limpam ao tentar de novo; (2) `EXTheme.h` agora diz “red pill, dark ink #050505”; (3) `/bypass/ca` marcado como legado e o helper de Safari/token aceita **só** `EXBypassRootsPath` (UI só chama roots). (4) `EXBypassVPNManager` usa `identityData`/`identityDataPassword` em vez de `SecPKCS12Import`→Keychain (escolha do ios-core; design não depende; ciência do lead); (5) **`Info.plist` ainda 1.1.1/15** — bump 1.2.0/build 16 pendente (lead/ios-core); (6) **Gates finais (ios-ui, 19/12 ~16:45):** verify **255 OK/0**, static 33/0, runtime 15/0, clang Bypass/Theme 0 diag; **PRONTO enviado ao lead**; `Info.plist` ainda 1.1.1/15 — bump 1.2.0/16 pendente com lead/ios-core.

**Avaliação:** o fluxo vira **2 ações independentes** (certificado = perfil único com 2 CAs; VPN = o app cria/liga). O strip de VPN é o herói (estado real, badge e ícone); o `SERVIÇO` fica como painel discreto abaixo, sem se misturar; o botão principal muda para **vermelho `Desconectar`** só quando `Conectada` (exceção semântica de cor, contraste AA) e continua habilitado mesmo com serviço indisponível — resolve a queixa “não detectava a VPN / sempre INDISPONÍVEL”. Sem smoke/prints nesta rodada.

*Validação do design: 32/32 PASS. Sem edições de `.m` pelo design.*

---

*EXTERNAL IOS · design (task-20) + hotfix de legibilidade/performance (task-29) + task-34 (Login minimalista/Início sem lead) + task-35 (guia kernel/bad_query) + task-38 (modal/toggles) + task-44 (overlay de acesso) + task-47 (aba BYPASS) + task-49 (BYPASS v2) · 19/12/2026 · GPL-3.0-or-later (fork de WQ Files 0.9.75; créditos preservados).*

---

### 15.20 task-73 — Início: separador SOMENTE HS × HS + ANTENA, ícones e navegação suave — **revisão 2 (feedback direto do usuário, 26/12)**

> Registro da implementação (ios-ui) e do feedback; o design não editou `.m`.
> Pedido do usuário: “os ícones estão feios — use outra antena e remova essa mira
> das funções de HS com antena; e não quero essas descrições nas funções no IPA”.

1. **Ícones (rev.2)**
   - **SOMENTE HS** = **mira minimalista**: 1 anel fino r 7.8 + 4 ticks cardeais
     (1.1→4.5 / 19.5→22.9, cruzando o anel) + ponto central r 1.5. Sem anel
     duplo, sem ticks diagonais/internos.
   - **HS + ANTENA** = **somente uma antena de transmissão (SEM mira)**: mastro
     12,20.2→12,7.4; base tripé 12,19.2→8.5,22.2 e →15.5,22.2; travessa
     9.3→14.7,20.8; emissor (12,6.4) r 1.35; 2 arcos de sinal de cada lado
     (r 4.1 e 7.4, ±44° em volta do emissor).
   - `Design/Icons/**`: 24 PNGs (64/128/192), 8 SVG, manifest **v3**
     (`groups` icons `crosshair`/`antenna`; `glyph`: `crosshair`|`antenna`;
     `antenna`), `preview.html` + `Design/Mockups/function-icons-preview.png`
     (“MIRA & ANTENA”, fundo escuro, **sem descrições**), README e geradores
     (`make_function_icons.py` com `CROSSHAIR`/`ANTENNA`/`_radio_arcs`;
     `make_preview.py`; `export_pngs.py`). App: `EXDrawCrosshairGlyph` +
     `EXDrawAntennaGlyph` (Core Graphics, mesma geometria; `_antena` → antena),
     glifo 28 pt no tile 52 (`side * 0.54`).
2. **Cards sem descrição (rev.2)**
   - Removidos `_descLabel`, `EXCardDescriptionForFunction` e `descriptionText`
     de `EXFunctionCardView.m`; stack de texto = `[nome, estado]` (espaço 9 pt;
     topo 16; nome 17,5 semibold, quebra em 2 linhas sem truncar). Card ≈84 pt
     (nome 1 linha) / ≈103 pt (2 linhas). `function.summary` continua vindo da
     API, mas não é exibido.
   - Acessibilidade do card = **nome + estado** (“HS ALTO. Disponível” /
     “HS ALTO. Ativa, injetada”); o switch mantém label próprio. Badge/nota
     permanecem.
   - Mockups/preview/docs de UI atualizados sem descrições
     (`Design/Mockups/home-grupos-task73-preview.png` 1400×1067, 3 quadros;
     `Design/preview/make_home_task73_preview.py`).
3. **Mantido da rev.1**: separador inline **SOMENTE HS** (default) ×
   **HS + ANTENA** na mesma aba (sem `UITabBarItem`; `_pages` seguem 3), grupo
   por `hasSuffix:@"_antena"`, 1 coluna iPhone / 2 iPad, dot + aviso “Função
   ativa em … / Ver grupo”, empty state por grupo, tipografia (título 31, dica
   12,5, segmentos 12,5 semibold) e animações com Reduce Motion (pílula 0,32 s;
   fade-out 0,12 s + cascata 0,30 s; scroll 0,32 s; realce 0,985; crossfade
   0,24 s).
4. **Gates**: static/runtime/verify atualizados para a rev.2 (mira minimal ×
   antena-only; `_descLabel` ausente; a11y nome+estado; previews sem
   descrições). Versão mantida **1.2.4/build 20**. Sem device/Xcode local.

*Validação estática: ver relatório do lead; sem edições de design em `.m`.*

---

### 15.21 task-74 — toast compacto/idempotente e fim da notificação duplicada no acesso (revisão pós-feedback, 26/12)

**Feedback do usuário:** ao ativar/“liberar o sistema”, a notificação aparecia
duas vezes (aparece, some e reaparece rápido), era feia e grande.

**Root cause:** (a) o Início confirmava o mesmo evento 2× — o banner vira
“Acesso pronto” e o completion de `ex_accessActionTapped` ainda disparava um toast
com o mesmo texto; (b) `showToast` removia/recriava o pill a cada chamada (sem
token/dedupe), então duas chamadas próximas piscavam; (c) o toast estava em
`safeArea.bottom − 14` **atrás da tab bar flutuante** (58 + 10 pt) e usava pill
escuro 22 r / ~40 pt / 13,5 pt; (d) a Conta não tinha guarda para “Acesso pronto”.

**Novo toast (EXTheme):** cápsula **branca** 32 pt, raio 16, 12,5 semibold, ícone
contextual 12,5 (check/refresh/copy/alerta), padding 13/6, sombra suave; bottom
**−76** do safeArea (8 pt acima da tab bar); visível 2,0 s; fade 0,22/0,18 s;
Reduce Motion; a11y label+anúncio. **Idempotente:** uma instância viva reutilizada;
`EXToastGeneration` tokeniza o timer; mesma mensagem em 1,2 s → renova o timer sem
piscar; mensagem nova → atualiza a mesma cápsula + pulso 1,035; timers antigos
no-op. Constantes: `EXToastHeight 32`, `EXToastCornerRadius 16`,
`EXToastFontSize 12.5`, `EXToastIconSize 12.5`, `EXToastBottomOffset 76`,
`EXToastVisibleSeconds 2.0`, `EXToastDedupeWindow 1.2`, fade 0.22/0.18.

**Fluxo de acesso:** no **Início**, toast “Acesso pronto” removido; o banner passa a
Ready com pulso 1,015→1,0 (0,16 s + mola 0,26 s) + `announce` só na transição
(`_lastAccessBannerKind`). Na **Conta** (sem banner), 1 toast “Acesso pronto” com
guarda de 3 s (`_lastAccessReadyToastAt`). Overlay `EXAccessViewController`
(“ACESSO ATIVADO”/Continuar) e `EXSuccessModal` seguem únicos e com o desenho atual.
**Guardas de execução única:** `ex_finishOperationSuccess:` ignora finish duplicado
(`if (!_operationInProgress) return;`); `ex_presentSuccessModalDeactivating:` não
agenda outro modal quando o `EXSuccessModal` já está na tela; o overlay não
reaplica success/failure (`_stage` final).

**Preview:** `Design/Mockups/toast-task74-preview.png` (antes × depois, variações,
regras) + `Design/preview/make_toast_task74_preview.py`. **Gates:** static/runtime/
verify (`check_ui_task74`); versão 1.2.4/build 20.

---

### 15.22 task-77 — acesso e função como NOTIFICAÇÃO in-app; fim das telas duplicadas (1.2.7 / build 22)

**Feedback direto do usuário (26/12 ~11:47):** melhorar o design das telas de
ativação de acesso (kernel e outras) e de ativação de função; depois: “essas telas
estão bugadas: quando clico, meio que elas aparecem duas vezes; e faça aquelas
telas serem aparecidas por notificação”.

#### Diagnóstico da duplicação

- No fluxo **toggle → acesso kernel → função**, depois de “ACESSO ATIVADO” (overlay)
  a Home retomava o toggle pendente e abria outra tela cheia “INJETADO COM SUCESSO”
  — duas confirmações em sequência para um clique.
- O presenter antigo era `presentViewController:` por tela (sem superfície
  central); combinações de `presentedViewController`/retry/`ex_finishOperationSuccess`
  podiam re-apresentar. A defesa de execução única (task-74) foi mantida e
  ampliada no presenter.

#### Nova superfície: `EXNotificationBanner`

- Cartão no **topo da janela** (não é modal full-screen; **sem scrim escuro**;
  tela de baixo visível; `blockingTouches` só em intro/ativando/falha —
  transparente, sem dim).
- Medidas: largura **366 pt** (até 420 no iPad), raio **24**, topo **safeArea + 8**,
  laterais **12**; padding 12/14; ícone de status **40** (mira/antena da função
  quando é função; selo check branco; aviso; spinner; power); título **15,5
  semibold**, mensagem **12,5 regular** (α .68); chip mono 9/1,1 oh 22; botões
  compactos **44** (primário branco 14,5 semibold; outline; quiet); barra de
  progresso **4 pt** (segmento 34% em vai-e-vem 1,15 s); countdown **2 pt**;
  gradiente `#1B1B1B → #0A0A0A` + sheen, borda 1 pt `.17`, sombra preta.
- Movimento: slide-in do topo com mola **0,42 s** (damping .82), slide-out
  **0,24 s**; **auto-dismiss 3,2 s** (sucesso/função) e **6,0 s** (falha);
  tap/swipe para cima dispensam (intro: swipe = cancelar; ativando: não cancela);
  Reduce Motion → fade curto, sem mola/pulso/countdown; VoiceOver: labels reais +
  `UIAccessibilityAnnouncementNotification` + layout changed.
- **Uma notificação por vez**: mesma assinatura → renova timer (sem piscar);
  mesmo owner/etapa seguinte → morph in place (crossfade de conteúdo + altura);
  outra notificação → substitui in place, owner antigo recebe `Replaced`; tokens
  `_token`/`_autoToken` fazem timers antigos virarem no-op.

#### Fluxos

| estado | glifo | título | chip | ação | dismiss |
|---|---|---|---|---|---|
| acesso intro | power em anel | `LIBERAR ACESSO` | — | `Ativar acesso` (primary) + `Agora não` (quiet) | swipe=cancelar; bloqueia toques atrás |
| acesso ativando | spinner | `ATIVANDO ACESSO` | — | — | progresso; não cancela; bloqueia |
| acesso sucesso | selo branco + check | `ACESSO ATIVADO` | — | — | auto 3,2 s / tap / swipe |
| acesso falha | selo de aviso | `NÃO FOI POSSÍVEL ATIVAR` | `ROTA ALTERNATIVA` | `Continuar` (outline) | auto 6,0 s / tap / swipe |
| função injetada | tile mira/antena + check | `INJETADO COM SUCESSO` | — | — | auto 3,2 s / tap / swipe |
| função desativada | tile + restore | `DESATIVADO COM SUCESSO` | `ORIGINAL RESTAURADO` | — | auto 3,2 s / tap / swipe |

- **Pending toggle**: `flow.suppressSuccessNotification = YES` → o sucesso do
  acesso **não** mostra “ACESSO ATIVADO”; a única confirmação é a notificação da
  função (`INJETADO COM SUCESSO`). Sem pendente → só `ACESSO ATIVADO`.
- `EXSuccessModal` mantém API (`initWithKind:functionName:`, `onClose`,
  `presentFromViewController:`, `dismissModalAnimated:completion:`), sem FECHAR/X.
- `EXAccessViewController` mantém `onFinish`, 4 estágios, copy, guardas e a única
  chamada a `activateKernelAccessWithCompletion`. O banner de acesso da Home
  (task-74) continua sendo a confirmação de estado “Acesso pronto”.

#### Previews e docs

- Novos mockups `Design/Mockups/ex-access-*-notif-iphone.png` e
  `ex-modal-*-notif-iphone.png` (780×1690) + prancha
  **`task77-access-modais-antes-depois.png`** (1440×1191; 1.2.4 × 1.2.7).
- `Design/preview/make_task77_preview.py`; README §5.13; BUILD task-77;
  bump 1.2.7/build 22.

*Registro da implementação (ios-ui); sem edição de `.m` pelo design.*

---

### 15.23 task-78 — redesign das abas BYPASS e CONTA (1.2.7/22; bump 1.2.7/22 fica com o lead)

**Feedback direto do usuário (26/12 ~21:45):** “melhorar a tela bypass e conta — melhorar o design, ícones, botões etc.”
O Início (task-73) e as notificações (task-77) definiram a linguagem: página com eyebrow + display 31 pt + lead
13,5; cartões 22 pt; glifos 52 pt; P&B + cinza; sem blur. BYPASS e CONTA foram recompostos nessa linguagem — **não
é tweak**: a hierarquia, os cartões, os ícones, os botões e os estados foram redesenhados.

#### Tokens novos / ajustados
- **`EXSurfaceStyleHero`**: raio 26, `#1D1D1D → #0A0A0A`, borda branca .20, sheen radial (10% → 0), glow branco
  suave (opacidade .16, raio 14, offset 0/10). Usado no hero VPN+SERVIÇO e na Licença. Os outros cartões seguem
  `EXSurfaceStyleCard` (22 pt, 4% → 2%).
- Botões: CTA do hero **54 pt**; passos/Sair/compat **52 pt**; compactos (presets, Copiar, Trocar, Copiar
  diagnóstico, Ajuda) **44 pt**; `EXActionButton` (primary/secondary/outline/quiet/destructive) + haptics/loading
  do tema. Preset selecionado = primary (branco/preto); não selecionado = outline. Desconectar segue
  `Destructive` (#FF453A, tinta #050505).
- Ícones: SF todos da allowlist iOS 15 — `power`, `checkmark.shield(.fill)`, `wifi`, `clock`, `info.circle(.fill)`,
  `lock.fill`, `minus`, `plus`, `arrow.clockwise`, `key(.fill)`, `sparkles`, `iphone`, `folder(.fill)`,
  `doc.on.doc`, `chevron.right`; o glifo de função continua a **mira/antena** desenhada (task-73). Tiles de ícone:
  hero 58 (raio 18); cabeçalhos 30 (raio 10); compat orb 42; função 52.

#### BYPASS — anatomia (390 pt; coluna máx 640; iPad coluna centralizada)
1. **Topbar**: wordmark `EXTERNAL IOS` · pill `BYPASS` · refresh 44 (loading = spinner). Igual ao Início.
2. **Page head**: `— HISTÓRICO DE LOGIN` · `BYPASS HISTÓRICO` (31) · lead.
3. **HERO VPN + SERVIÇO** (`EXBypassStatusView`, `EXSurfaceStyleHero`):
   - Linha: tile 58 (`power` 𐄂 `checkmark.shield.fill` 𐄂 spinner) · coluna: kicker `VPN DO BYPASS` + badge
     (`DESCONECTADA` outline / `CONECTANDO` busy+spinner / `CONECTADA` solid / `DESCONECTANDO` busy) · título 22
     (`VPN desconectada`, `Conectando VPN…`, `VPN conectada`, `Desconectando VPN…`) · detalhe 12,5.
   - conectada: tile vira **branco** com shield preto, borda do hero 1,5/α .34 e glow mais forte.
   - divisor 1 pt (α .10) e **SERVIÇO**: `wifi` 14 + `SERVIÇO` 9,5/1,6 + badge (`EM PREPARAÇÃO` muted / `VERIFICANDO`
     busy+spinner / `ATIVO` outline / `INDISPONÍVEL` outline) + descrição 12.0; readiness do `/bypass/status` —
     nunca declara estado de VPN.
   - marca d’água 150 pt (power/shield) α .05 no canto.
4. **CTA** fora do cartão, colado (gap 10): 54 pt; primary `Conectar`; destructive `Desconectar` (sempre habilitado
   quando conectada, independente de serviço/base); loading `Conectando…`/`Desconectando…`; disabled esmaecido
   (preparo/token ausente). Erro inline `EXNoticeView` (título/detalhe por caso) logo abaixo; sem alerta.
5. **HORAS DE ATRASO** (card): header `clock` tile + label; linha `−` 46 · valor **42** + `h` 17 · `+` 46 (EqualSpacing
   com 4 pt de margem); **presets** `2 h 6 h 12 h 24 h 48 h` (44 pt, FillEqually, gap 6); rodapé
   `Entre 1 e 48 horas · padrão 2 h` + estado mono 10,5 à direita; `EXNoticeView` de erro; auto-save 450 ms, faixa
   1–48, fallback local, a11y `Atraso de N horas` inalterados.
6. **COMO ATIVAR** (card): header `info` tile + label + badge `2 PASSOS`; passo 1 (`1` tile 28, `Baixar certificado`,
   sub, nota info, botão secondary 52 `checkmark.shield` + notices de Safari); divisor 1 pt; passo 2 (`2`, `Conectar VPN`,
   sub, nota lock, **`Conectar VPN`** outline 52 espelhando o CTA do hero — oculto quando conectado/ocupado/sem
   conexão possível). O texto-guia “Toque em Conectar…” continua no help.
7. **Ajuda** (pílula outline 44 `info.circle`) · **trust** (`lock.fill` + “O ajuste vale apenas para o histórico de
   login do Free Fire.”) · micro-rodapé mono `EXTERNAL IOS · BYPASS`. `EXBypassHelpViewController` (3 passos,
   `Entendi`, X 44) mantém-se como overlay custom (sem `UIAlertController`).

Estados do mockup: desconectada (serviço ATIVO), conectada, conectando, preparo (base vazia → `EM PREPARAÇÃO`,
CNA disabled, horas “Salvo neste aparelho”), indisponível (serviço offline, VPN independente), erro (token ausente
→ aviso inline + CTA disabled).

#### CONTA — anatomia (390 pt; iPad >= 700 pt = 2 colunas)
1. Topbar (`EXTERNAL IOS` · pill de licença · refresh) · pagehead `— CONTA` / `Conta` 31 / lead.
2. **`_warningNotice`** (EXNoticeView attention + `Dispensar`), depois **`_syncNotice`** (loading inline
   `Atualizando dados…` + spinner) quando `_refreshing`.
3. **LICENÇA — hero** (`EXSurfaceStyleHero`): header tile `key` + `LICENÇA` + badge (`ATIVA`/`PENDENTE`/…);
   `EXSurfaceStyleInset` com key mono 20 + botão branco `Copiar` 44; hint 11; divisor; métricas:
   `6 dias restantes` 30 + plano 11,5 + `VÁLIDA ATÉ` 9/1,2/data mono 12,5/hora 10,5; barra 6 pt com glow;
   meta 9,5 (`Ativada em …` / `97% restante`). Cálculos e textos de `ex_applyLicense:` intactos.
4. **FUNÇÃO ATIVA**: header `sparkles`; tile do glifo 52 (mira/antena), nome 18, sub 11,5
   (`Injetada · asset v…` / `Ativa · Em manutenção` / `Ativa no servidor`), `Trocar`/`Escolher` 44 com chevron →
   `ex_goHomeTapped`; estado vazio: placeholder inset 52 com `+`, `Nenhuma função ativa`, `Escolha uma função na
   aba Início.`
5. **DISPOSITIVO**: header `iphone`; 2×2 tiles inset (raio 14; padding 11/9): `MODELO` (14), `IDENTIFICADOR`
   (13 mono), `IOS` + `build …`, `APLICATIVO` + `build …`; caps mono 8,5/1,15; valores de `EXDeviceInfo`.
6. **COMPATIBILIDADE**: header `checkmark.shield.fill` + badge; orb 42 + título 14,5/sub 11,5; `_carrierButton`
   52 (`Configurar acesso hotd0g` / `Trocar pasta do carrier hotd0g` / `Ativar acesso kernel`); linhas
   Rota de acesso, iOS mínimo, Jogo, Alvo, Servidor (padding 7/7; valor 12,5; detalhe 9,5). Todos os estados
   (compatível, kernel ativo/inativo/limitado, verificando carrier com spinner, carrier pendente, hotd0g pending,
   bad_query, incompatível, rota desconhecida) inalterados.
7. **DIAGNÓSTICO** (novo cartão): header `info.circle`; caixa inset com `_compatFootLabel` mono 9,5/0,3
   (worse_query/kernel/hotd0g/bad_query/backup/write/baseline/Produto); botão compacto `Copiar diagnóstico`.
8. **Sair** 52 glass secondary (`power` 17), a11y `Sair da conta`, confirm `Sair da conta?`/logout intactos;
   **rodapé** discreto (versão/build + `lock` Keychain).
9. **iPad**: `[Licença, Compatibilidade]` × `[Função ativa, Dispositivo, Diagnóstico]` (HStack FillEqually, gap 14,
   top aligned) + `Sair` + rodapé largura total. iPhone = 1 coluna na ordem acima. Largura máx 980; coluna 786 no
   iPad de 834.
10. **Estados**: normal; aviso (warning notice + kernel inativo + CTA branco `Ativar acesso kernel` + rota Kernel
    + diagnóstico kernel); carregando (`Atualizando dados…` + refresh girando); erros de refresh/logout/carrier
    continuam em `EXTheme presentAlertFrom:` (inalterados). Loading do botão de refresh e desabilitados durante
    `session.isBusy` preservados.

#### Movimento / acessibilidade
- Sinergia com task-73/77: entrada de conteúdo sem novas animações pesadas; `UIAccessibilityIsReduceMotionEnabled`
  usado nos fluxos existentes (Home/tab bar/toast/banner; nada novo que ignore Reduce Motion). Transições de estado
  do hero (tile/spinner/badge) e do CTA loading são as do tema (`EXRingSpinnerView`, `EXActionButton.loading`).
- `UIAccessibilityTraitHeader` no título do help; labels/hints: `Copiar key`, `Sair da conta`, `Atraso de N horas`,
  `Diminuir horas`/`Aumentar horas`, `Atualizar`, `Desconectar VPN`/`Conectar VPN`, `Fechar`; headers das seções
  são texto real (não imagem). Alvos >= 44 pt (46 stepper, 44 compactos, 52/54 principais). Sem texto cortado:
  nomes longos quebram (numberOfLines=0), key usa `adjustsFontSizeToFitWidth` + truncate middle, tiles FillEqually.

#### Previews (antes × depois) e verificação
- `Design/preview/make_task78_preview.py` gera 6 estados BYPASS + 3 CONTA + 2 iPad (780×1690 / 1668×…) e as pranchas
  `task78-bypass-antes-depois.png` (1440×1707), `task78-conta-antes-depois.png` (1440×1559),
  `task78-conta-estados.png` (1440×1696), `task78-ipad-antes-depois.png` (1440×1241). Mockups antigos ficam como
  “antes”.
- `tests/test_external_ios_static.py` (`test_ui_task78_*`), `scripts/verify_external_ios.py` (`check_task78`):
  tokens/hero, presets/atalho, cartões de Conta/diagnóstico, 2 colunas iPad, previews, preservação de strings e
  ações; bump NÃO foi feito (1.2.7/22; 1.2.7/22 = lead).
- **Fora do escopo**: `EXSession`, `EXAPIClient`, `EXSecurityGuard`, `EXRootController`, `EXInjector`, keychain,
  backend/bypass API/NEVPN server/anticrack, task-73/74/75/77.

*Registro de implementação (ios-ui); o design não editou `.m`.*

---

### 15.24 task-85 — Tema BRANCO + seletor de tema no topo (UI 1.2.8)

**Pedido (lead/usuário, 28/12):** sistema de tema no topo para alternar **PRETO (atual) ↔ BRANCO** na IPA 1.2.8; design entrega paleta/spec curta (sem preview; ios-ui implementa). Sem edição de código de UI/backend, sem bump/build/push pelo design.

#### 15.20.1 Paleta light “papel” — mapa 1:1 de `EXTheme` (dark → light)

| token (`EXTheme.h`) | dark atual | **light novo** |
|---|---|---|
| `background` | `#050505` | **`#F5F5F2`** |
| `deepBackground` | `#000000` | **`#E9E9E4`** |
| `surface` | `#0D0D0D` | **`#FFFFFF`** |
| `surfaceRaised` | `#131313` | **`#F0F0EB`** |
| `strokeSubtle` | `#FFFFFF @ .10` | **`#000000 @ .10`** |
| `strokeMedium` | `#FFFFFF @ .22` | **`#000000 @ .22`** |
| `strokeStrong` | `#FFFFFF @ .55` | **`#000000 @ .55`** |
| `textPrimary` | `#FFFFFF` | **`#11110F`** (~17:1 em #F5F5F2) |
| `textSecondary` | `#FFFFFF @ .68` | **`#000000 @ .72`** (~8,8:1) |
| `textTertiary` | `#FFFFFF @ .52` | **`#000000 @ .58`** (~5,0:1) |
| `textDisabled` | `#FFFFFF @ .30` | **`#000000 @ .36`** (decorativo) |
| `inverseBackground` | `#FFFFFF` | **`#11110F`** |
| `inverseText` | `#050505` | **`#F7F7F3`** |
| `scrim` | `#000000 @ .78` | **`#000000 @ .60`** |
| `hairline` | `#FFFFFF @ .10` | **`#000000 @ .10`** |
| `danger` | `#FF453A` | **`#C9251C`** (fill; ink `inverseText` `#F7F7F3` → **5,2:1 AA**; dark permanece 6,2:1) |

- **Regras de inversão:** Primary = `inverseBackground`/`inverseText`; Secondary = `surface` + `strokeMedium` + `textPrimary`; Destructive = `danger` + `inverseText`; `EXBadgeStyleSolid` = `inverseBackground` + `inverseText`; selected/active usam `textPrimary`/`inverse*`; sombras e glows passam a **pretos** (card `0 18px 36px -20px #000 @.14`; hero glow `#000 @.08`; sem glow branco). Estados: busy=`strokeStrong`, muted=`textTertiary`, disabled `.42` (destructive `.45`), pressed primary `.86`/destructive `.84`.
- **Chrome:** tab bar `#FFFFFF @.90` (blur se mantido), border `#000 @.12`, shadow `#000 @.22`, inset highlight `#FFF @.70`; aba selecionada fill `#000 @.08` (era branco .12), tint `#11110F`, não selecionada `#000 @.58`, disabled `.28`. Topbar icons: `#FFF @.90`, border `#000 @.14`, shadow `#000 @.12`. Status pill: outline `strokeMedium`, texto `textSecondary`. Inputs: fill `surfaceRaised`/`#000 @.04`, border `strokeMedium`, placeholder `textTertiary`, cursor `textPrimary`, `keyboardAppearance = light`. Switch: `onTintColor` = `inverseBackground`, thumb `#FFF` no claro (`#050505` no dark). Toasts/banners: `surface`, border `strokeMedium`, shadow `#000 @.18`, ícone de erro `danger`; notice neutra `surfaceRaised`.
- **Modais/Login:** scrim `#000 @.60` (sem blur); card `surface`, r28, border `#000 @.10`, shadow `#000 @.28`; close `#000 @.06`; success ring/check via `inverse*`; login card `#FFF`, key field `surfaceRaised`, error box `#000 @.045` + border `#000 @.22` + ícone `danger`; logo/key icon em text tokens.
- **Partículas/linhas no claro:** gradiente `#F8F8F5 → #ECECE7`; bokeh `#000 @.05`/`.03`; linhas `#000 @.07`; dots **`#11110F @.30–.40`** (era branco .90); emitter `cell.color = #000 alpha .34`; dot image/fallback estático devem ser gerados/tintados em ink (não reutilizar bitmap branco); glows brancos → `#000 @.06–.08`. `EXBackgroundView` rebuilda gradientes/emitter/static frame no `EXThemeDidChangeNotification` (Reduce Motion/Low Power idem).
- **Sistema:** status bar `darkContent` no claro / `lightContent` no dark (atualizar no toggle); `Info.plist` sem `UIUserInterfaceStyle` fixo; launch screen estática permanece `#050505` e o tema salvo é aplicado no 1º frame (aceitável).

#### 15.20.2 Seletor de tema no topo

- **Onde:** somente na barra da **Início**, entre o wordmark e a pílula de status/refresh: `[wordmark] [spacer] [theme 44] [statusPill] [refresh 44]`; spacing 8 (6 se ≤360; wordmark pode escalar até .85/tracking 2.4 em 320). Não usar segmento `PRETO|BRANCO` (não cabe em 360).
- **Controle:** botão circular **44×44** (mesmo padrão do refresh/EXIconButton). No dark mostra **`sun.max.fill`** (ação: ativar tema branco); no light mostra **`moon.fill`** (ação: ativar tema preto). `accessibilityLabel` = `Ativar tema branco`/`Ativar tema preto`; `accessibilityValue` = `Tema atual: preto`/`Tema atual: branco`; `accessibilityHint` = `Alterna entre os temas preto e branco`; trait Button; alvo 44×44; pressed `.86`; foco = focus ring do sistema; estado não depende só de cor (ícone sol/lua + value). Ordem VoiceOver: wordmark → tema → status → refresh.
- **Comportamento:** toque alterna **imediatamente** (sem confirmação/alerta); atualização global ao vivo (Início, BYPASS, Conta, Login antes do login, launch→1º frame, modais/overlays/Ajuda, banners/toasts, tab bar, inputs/teclado, status bar); fade ~**0,18 s** (Reduce Motion → instantâneo); haptic selection; announce `Tema branco ativado`/`Tema preto ativado`.
- **Persistência:** `NSUserDefaults` chave **`EXThemeMode`** (`@"light"`/`@"dark"`), default **dark** (preserva o atual); ler antes do 1º frame (evitar flash); `EXTheme` singleton + `EXThemeDidChangeNotification`; toda view com `CGColor`/gradiente/sombra cacheada precisa reaplicar no tema (senão bordas/glows brancos permanecem).
- **Acessibilidade/contraste:** light AA (texto ≥ 5,0:1; primário ~17:1; destructive 5,2:1); inverted primary/badges AA; foco visível; alvo ≥44; Dynamic Type intacto; Reduce Motion respeitado.

#### 15.20.3 Hardcodes a virar token (não usar `colorWithWhite:1.0`/`whiteColor`/`blackColor` direto)

Contagem por arquivo (19/12, `EX*.m`): **`EXTheme.m` 68** (implementação dos tokens + gradientes/sheen/glow/shadows de `EXSurfaceStyle*`, `EXActionButton`, badges/notices — exceto `danger`/`inverse*` já theme-aware), **`EXNotificationBanner.m` 22** (badge fill 168; strokes do glifo 278–290), **`EXFunctionCardView.m` 16** (shadow 112, glyph 193, border 201, track 350), **`EXBypassViewController.m` 16** (watermark 262, icon tile 280–281, divider 350, rings/hero), **`EXHomeViewController.m` 15** (access banner fill 75, icon circle 83/87, tint 188, hero/cards), **`EXAccountViewController.m` 13** (gradientes/glow 164–173, icon box 529), **`EXLoginViewController.m` 10** (brand shadow 186, key icon 231, error box 280–284), **`EXBackgroundView.m` 10** (stops 70–71, glows/lines 81–94, dot 304), **`EXMainTabController.m` 8** (tints 105–107, fills 118/120, chrome), **`EXRootController.m` 3** (tint 167, launch brand 199/213). Varrer também `EXAccessViewController`, `EXSuccessModal`, `EXNotificationBanner`, `EXKernel*`/`EXBadQuery` (draws), `EXSession` etc.; `CGColor`/gradientes em layer reaplicar no theme change. **Sem preview nesta rodada (urgência).**

*Validação do design: 32/32 PASS. Sem edições de código pelo design; sem bump/build/push.*

---
