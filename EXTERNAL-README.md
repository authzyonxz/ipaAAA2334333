# EXTERNAL IOS

App iOS (Objective-C/UIKit) do projeto **EXTERNAL IOS**: login por key, 8 funções
de HS/BALA MÁGICA e injeção do `assetindexer` licenciado no Free Fire
(`com.dts.freefireth`) via motor do **WQ Files 0.9.75**. Interface preta/branca
com partículas, telas **Login**, **Início** e **Conta**.

> **Base e licença.** Este diretório é um fork de
> [WQ Files 0.9.75](https://github.com/kolbicz/WQFiles) (GPL-3.0-or-later).
> O motor de acesso a containers (`WQ*.m`, `WQAccess`, `WQHotdog`,
> `WQLaunchServices`, `WQHealth`, `WQShortcuts.swift`, etc.) permanece no
> repositório e continua compilado; a UI antiga do WQ Files fica fora do root
> (inalcançável). Créditos: WQ Files / kolbicz; **worse_query** de Taj C
> (forcequit); **hotd0g** de Simon Münch (lostfnm). O projeto inteiro é
> **GPL-3.0-or-later** — veja `LICENSE`. Mantenha os créditos ao redistribuir.

Contrato completo do projeto: [`EXTERNAL-CONTRACT.md`](EXTERNAL-CONTRACT.md).
Guia detalhado de build, assinatura, CI, TrollStore e checklist no iPhone:
[`BUILD-EXTERNAL.md`](BUILD-EXTERNAL.md). Design:
[`EXTERNAL-DESIGN.md`](EXTERNAL-DESIGN.md) e `Design/`.

> **Build real validado (18/12/2026):** GitHub Actions `Build EXTERNAL IOS (unsigned / TrollStore)` run **50412952857** (repo `authzyonxz/ipaAAA2334333`, commit `11d33c2`, runner `macos-15-arm64`, Xcode 16.4 / SDK iOS 18.5) concluiu **success** em 23:48 UTC. Artefatos: `EXTERNAL-IOS.ipa` (ad-hoc, App Group presente -> AltStore/SideStore/Sideloadly re-assinam) e `EXTERNAL-IOS-trollstore.tipa` (application-identifier EXTERNAL000.com.apple.mobile.MobileHouseArrest). Compatibilidade SDK 18.5: guarda `#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000` em `WQUI.h` (UIBarButtonItemStyleProminent), troca de UI_USER_INTERFACE_IDIOM() por UIDevice.currentDevice.userInterfaceIdiom em `EXBackgroundView.m`, e `-Wno-error=deprecated-declarations` no `build.sh`. **Ainda falta teste em iPhone real** (container/assetindexer, hotd0g carrier, injeção/restauração).

---

## 1. O que o app faz

- **Login** somente por **key** do PROXY REMOTE (`XXXX-XXXX-XXXX`), sem IPv4.
  **API v2**: `POST /api/external/login` faz ECDH P-256 efêmero com a pública
  pinada do servidor e recebe o payload em **AES-256-GCM** (HKDF-SHA256
  `enc`/`mac`); a key é ativada se estiver pendente e fica vinculada ao
  `device.id` (UUID estável no Keychain). Key, token, `enc_key`, `mac_key`,
  `session_id` e `device.id` ficam no **Keychain** (nunca em `NSUserDefaults`,
  arquivos ou logs).
- **Auto-login**: na próxima abertura valida `GET /api/external/me` assinado
  (HMAC-SHA256 + timestamp + nonce) e com resposta AEAD; se a sessão expirou
  (401), tenta **um re-login automático** com a key salva e o mesmo `device.id`;
  erros fatais de credencial (key revogada/expirada, `device_mismatch`) limpam a
  key e voltam ao Login com a mensagem; sem rede/rate-limit a key é preservada e
  o app mostra erro e permite tentar de novo.
- **Início**: as 8 funções external na ordem do servidor, com estado, descrição
  e toggle (uma ativa por vez):
  `HS ALTO`, `HS ALTO + ANTENA`, `HS PESCOÇO`, `HS PESCOÇO + ANTENA`,
  `HS PEITO`, `HS PEITO + ANTENA`, `BALA MÁGICA`, `BALA MÁGICA + ANTENA`.
  Função sem asset ou em manutenção aparece bloqueada (“Aguardando
  publicação”/“Em manutenção”).
  **task-73 (1.2.4)**: um separador inline — **SOMENTE HS** (padrão) ×
  **HS + ANTENA** — mostra só o grupo escolhido, na mesma aba Início e no mesmo
  scroll (sem novo item no `UITabBarController`). A função ativa no outro grupo
  nunca some: o segmento ganha um ponto e aparece o aviso “Função ativa em …”
  com o botão “Ver grupo”. Ícones novos: mira para SOMENTE HS e a mesma mira +
  antena para HS + ANTENA (ver §5.10).
- **Ativar** (somente com o Free Fire fechado) — **substituição direta
  arquivo → arquivo, sempre RAW** (requisito confirmado pelo usuário em
  18/12 20:22):
   0. **acesso uma vez ao entrar (1.0.7)**: no primeiro acesso Ready, antes de
      qualquer toggle, o app cria o **baseline** do `assetindexer`
      (`original.bin` + `metadata.json`) e agenda o **backup completo do
      container** do Free Fire (`backup/container/`), em background; ver
      “Acesso uma vez + backup do primeiro acesso” abaixo. Nos toggles
      seguintes, o baseline validado é reaproveitado;
   1. `POST /api/external/function` ativa a função no backend;
  2. baixa o asset **modificado RAW** (`GET /api/external/functions/{id}/asset?format=raw`,
     requisição assinada → resposta AES-256-GCM com `raw_sha1` HEX, `raw_size` e
     `data` base64), decifra **só em memória** e valida tamanho + SHA-1 + magic
     `UnityFS\0`; não usa mais os headers `X-Raw-*` do v1;
  3. localiza o `assetindexer` do Free Fire via rota ativa (kernel/bad_query/
     worse_query/hotd0g), **usa o baseline validado** em
     `Documents/EXTERNALIOS/backup` (`original.bin` + `metadata.json`; criado no
     primeiro acesso ou, se faltava, criado aqui) e grava in-place com
     `wq_write` **exatamente os bytes RAW baixados**;
  4. **lê o arquivo de volta e compara SHA-1 + tamanho**; só então mostra
     **INJETADO COM SUCESSO**.
  - **Não** usa gzip, `fileinfo`, manifest nem reescrita de `assetindexer`:
    apenas arquivo por arquivo. O magic do arquivo local (`UnityFS\0`, gzip ou
    desconhecido) é detectado apenas para diagnóstico/metadata e **nunca**
    bloqueia a gravação raw; o formato do backup original é guardado como
    informação (`raw`/`gzip`/`unknown`).
- **Trocar de função**: mantém o backup original, baixa/valida o novo asset e
  regrava; só então mostra **INJETADO COM SUCESSO**.
- **Desativar**: limpa a função no backend, restaura **somente o
  `assetindexer` original** do baseline, lê de volta e compara o SHA-1; só então mostra
  **DESATIVADO COM SUCESSO**. Em falha, o backend é reativado quando o arquivo
  não mudou e o toggle volta ao estado anterior. O **backup completo do
  container** é mantido como cópia de segurança e **não** é restaurado por
  padrão (não sobrescreve progresso/atualizações do jogo; ver
  `restoreContainerBackupWithError:` em “Backup completo do container”).
- **Conta**: key (mascarada), status, validade/expiração/dias restantes,
  dispositivo (modelo + `utsname.machine`), versão do iOS, build do iOS
  (`kern.osversion`), versão/build do app, rota de acesso
  (`worse_query`/`hotd0g`/indisponível), função ativa e produto; botão **Sair**
  (POST `/api/external/logout` assinado, limpa o Keychain — preserva só o
  `device.id` — e volta ao Login).
- **Reconciliação no launch/login/refresh**: compara `active_function` do
  backend com o estado local (hash do arquivo × backup × metadata). Se ativo e
  o arquivo está original, reaplica; se divergente/atualizado ou sem backup,
  avisa claramente (`warningMessage`) em vez de fingir sucesso.
- **Acesso ao container**: reaproveita `WQAccess`/`WQHotdog`/`WQLns` para
  localizar o container de dados de `com.dts.freefireth` (sem UUID fixo) e o
  arquivo
  `<container>/Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer*`
  (com fallback de busca recursiva por `contentcache` + `avatar/assetindexer` e
  nome `assetindexer`/`assetindexer.*`). O magic `UnityFS\0`/gzip é apenas uma
  preferência defensiva na escolha do arquivo; candidatos com magic
  desconhecido pelo nome continuam aceitos e o fluxo grava o RAW.
  Em iOS 18/27 com hotd0g, se faltar o carrier, a tela Início mostra
  **“Acesso necessário”** e o botão **“Configurar acesso”** abre o
  `UIDocumentPicker` para escolher uma pasta em **No Meu iPhone**; o bookmark é
  salvo por `wq_hotdog_set_carrier_url`.

### Onde ficam os arquivos e backups

- **Game container**: `com.dts.freefireth` → `Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer[.<hash>]` (caminho resolvido em runtime; nunca fixo no código).
- **Backup original (fora do container do jogo)**:
  `Documents/EXTERNALIOS/backup/original.bin` e
  `Documents/EXTERNALIOS/backup/metadata.json` (caminho do alvo, formato do
  original detectado — informativo `raw`/`gzip`/`unknown` —, SHA-1/tamanho do
  original, função aplicada, SHA-1/tamanho aplicado, datas). É o **baseline**
  criado automaticamente no primeiro acesso Ready (e reutilizado/validado em
  todo apply; se o jogo atualizar, o antigo é arquivado e um novo baseline é
  criado).
  Backups antigos/atualização do jogo são arquivados em
  `Documents/EXTERNALIOS/backup/archive/<data-hora>/` (nunca apagados
  silenciosamente).
- **Backup completo do container (1.0.7, cópia de segurança)**: no primeiro
  acesso Ready, em background (fila utility), o app copia **todos os
  arquivos/pastas do container** de dados do Free Fire (Documents, Library,
  tmp etc.) para `Documents/EXTERNALIOS/backup/container/files/…`, com
  `Documents/EXTERNALIOS/backup/container/manifest.json` (caminho do
  container, datas, contagem de arquivos/pastas/symlinks, tamanho total e
  copiado, espaço livre, alvo/SHA-1 do `assetindexer` original, exclusões).
  O `assetindexer` dentro da cópia é sempre o **original** (`original.bin`).
  A cópia em andamento fica em `backup/container.staging/` e só é publicada
  quando tudo terminou; o backup completo anterior vai para
  `backup/archive/<data-hora>-<id>/container/`. Idempotente: manifest
  `completed:true` + mesmo container + mesmo `assetindexer` original → não
  recopia; container mudou/jogo atualizou → arquiva e refaz. Checa espaço
  livre (`livre >= total + max(128 MiB, 10%)`); falha não derruba o acesso
  (fica diagnóstico/estado e tenta de novo no próximo prepare/apply). O
  metadata plist do MCM na raiz do container (do sistema) não é copiado.
  **Desativar restaura só o `assetindexer`**; o container backup fica
  guardado e `restoreContainerBackupWithError:` existe para uso manual/futuro,
  mas não é chamado por padrão.
- `UIFileSharingEnabled` e `LSSupportsOpeningDocumentsInPlace` estão ligados:
  a pasta do app aparece em **Arquivos → No Meu iPhone → EXTERNAL IOS**.
- O `wq_write` também mantém o backup interno do WQ Files (Backups) por
  segurança extra.

### Acesso uma vez + backup do primeiro acesso (1.0.7)

- **Acesso uma vez ao entrar**: o login já dispara a preparação automática de
  acesso (`_afterAuthSuccess` → `_kickAccessPreparation`). Em `bad_query`
  (iOS 26.0–26.6.1, MHA-C2), `worse_query` e `hotd0g`, ela é automática como
  antes. No **kernel** (iOS 17–18.7.1) o exploit continua **explícito**: a tela
  personalizada `EXAccessViewController` (intro “Liberar acesso” → “Ativando
  acesso…” → “Acesso ativado”/“Não foi possível ativar”; task-44) aparece **uma
  vez por abertura** (1 tentativa/launch; nunca auto-executa). Tocar em qualquer
  **toggle com `NeedsKernel`** abre **direto** essa mesma tela; ao confirmar e o
  kernel + `prepareAccess` (que cria/valida o baseline) terminarem, o app
  **retoma o toggle** que o usuário pediu. Depois que o acesso está Ready,
  **nenhum toggle pede acesso/backup de novo**.
- **Baseline do assetindexer no primeiro acesso Ready**: antes de qualquer
  toggle, o app cria (ou reutiliza, se já válido) `backup/original.bin` +
  `metadata.json` para o `assetindexer` atual. Idempotente: estado
  `Original`/`Applied` com `original.bin` validado é reaproveitado (não
  sobrescreve o backup com arquivo já injetado); backup corrompido nunca é
  sobrescrito silenciosamente; jogo atualizado/alvo mudado → arquiva o antigo
  e cria novo baseline. Falha de backup não derruba o acesso: diagnóstico +
  retry no apply. O apply usa sempre o baseline validado (`originalData`),
  nunca o arquivo já modificado, e registra “backup reutilizado”.
- **Backup completo do container**: depois do baseline, em fila de background
  própria, o app copia o container inteiro para `backup/container/files/…`
  com manifest e progresso (“Backup do container: em andamento (x/y)” →
  “concluído”/“falhou”); ver “Onde ficam os arquivos e backups” e
  [`BUILD-EXTERNAL.md`](BUILD-EXTERNAL.md) §5.1.4. O prepare não espera a
  cópia do container (watchdog de 30 s inalterado); o baseline do assetindexer
  é enfileirado no `workQueue` antes do completion do prepare, então qualquer
  apply fica FIFO atrás dele.
- **Simulador/mock**: baseline e backup do container são **no-op** em
  `EXTERNAL_SIMULATOR`/`EX_DEBUG_MOCK=1` (não tocam
  `Documents/EXTERNALIOS/backup`); nenhum env novo; passadas mock
  (`EX_DEBUG_MOCK`, `EX_DEBUG_ACCESS=needsCarrier|needsKernel`,
  `EX_DEBUG_SCREEN=…`, `EX_DEBUG_MODAL=…`) seguem iguais.

### Erros (sempre em PT-BR)

- Sem internet/timeout: “Não foi possível conectar…”, “Tempo esgotado…”.
- Key inválida/expirada/revogada: mensagem do servidor ou fallback PT-BR; sessão
  inválida volta ao Login.
- Função sem asset/manutenção: “Aguardando publicação”/“Em manutenção”;
  `409` do servidor é mostrado como função indisponível.
- Asset com hash/tamanho/cabeçalhos inválidos: o download é descartado e nada é
  gravado.
- Arquivo em uso/permissão: “Não foi possível gravar o arquivo do jogo. Feche o
  Free Fire completamente e tente novamente.” (o arquivo anterior é restaurado
  e verificado quando possível).
- O arquivo do jogo mudou durante a operação (jogo aberto/atualizado): a
  operação é abortada e o backend é regularizado; nada é reportado como
  sucesso.
- Backup ausente/corrompido: erro explícito; nunca se promete restauração que
  não pode ser comprovada. Falha ao criar o baseline/backup do container **não**
  derruba o acesso Ready: fica em `lastBaselineDiagnostic` /
  `containerBackupStatusText` (visível na Conta e no “Copiar diagnóstico”) e é
  tentada de novo no apply/próximo prepare.

---

## 2. Build (macOS + Xcode)

Não há Xcode/macOS nesta máquina Windows: o código foi revisado estaticamente
aqui; o build real precisa de um Mac com Xcode (ou do workflow do GitHub
Actions). Guia completo: [`BUILD-EXTERNAL.md`](BUILD-EXTERNAL.md).

```bash
# na raiz do fork (external-ios/)
python3 scripts/verify_external_ios.py          # verificação estática (roda no Windows/Linux/macOS)

# Mac com Xcode (SDK iphoneos, swiftc, actool, appintentsmetadataprocessor, vtool)
bash build.sh                                   # gera EXTERNAL-IOS.ipa + EXTERNAL-IOS-trollstore.tipa
EXTERNAL_TROLLSTORE=0 bash build.sh             # só EXTERNAL-IOS.ipa
EXTERNAL_FINAL_IPA="$PWD/out/EXTERNAL-IOS.ipa" bash build.sh
python3 scripts/verify_external_ios.py --ipa EXTERNAL-IOS.ipa --ipa EXTERNAL-IOS-trollstore.tipa
```

Saídas (na pasta do `EXTERNAL_FINAL_IPA`, por padrão a raiz do fork):

| Arquivo | Conteúdo | Entitlements |
|---|---|---|
| EXTERNAL-IOS.ipa | `Payload/ExternalIOS.app`, executável `ExternalIOS` | `entitlements.plist` — App Group `group.com.proxyremote.externalios` (sem `application-identifier`) |
| EXTERNAL-IOS-trollstore.tipa | mesmo app re-assinado | `entitlements-trollstore.plist` — `application-identifier = EXTERNAL000.com.apple.mobile.MobileHouseArrest` + App Group + `com.apple.developer.siri` |

- **Bundle ID**: `com.apple.mobile.MobileHouseArrest` (MHA-C2 — ver §5.5) · **Display name**: `EXTERNAL IOS`
  · **Versão**: `1.2.9` (build `24`; mínimo aceito pelo backend: build 2) · **Mínimo**: iOS 15.0 · **Payload**:
  `ExternalIOS.app` · **Executável**: `ExternalIOS`.
  Nota de versão: **1.0.2 (build 3) não foi publicada** (task-34); a **build atual é 1.2.9/build 24** (**ativação dupla 1 HS + HOLOGRAMA ARMAS**, core task-89/backend v10; §5.17/5.18), com kernel (iOS 17.0–18.7.1), bad_query do 3105 (iOS 26.0–26.6.1) e fallback hotd0g/worse_query. A 1.2.8 trouxe grupo/glifo **HOLOGRAMA ARMAS** + tema **BRANCO/PRETO** no topo (§5.16); a 1.2.4 corrige backup/restore do assetindexer original com o nome/caminho original e fallback de filename desatualizado (§5.9); a 1.2.3 adicionou a **variante appid** para o hotd0g no iOS 27.3 (Signulous `dev.`), diagnóstico de identidade e proteção do picker (§5.8).

**Hotfix 1.0.8 (build 9):** (a) `bad_query` em iOS 26.0–26.6.1: quando o grant do root retorna **-4** (sem sandbox token), o probe agora segue por **MHA-C2** → **`bad_query_list`** → só então falha (diagnóstico correto); (b) Login: botão “Entrar” com altura fixa **54 pt** e fallback de teclado com prioridade 700 (corrigia o botão esticado no login minimalista). Kernel 3105 e MHA-C2/bad_query/MHA continuam iguais.

**Hotfix 1.0.9 (build 10):** (a) **worse_query no iOS 26.7–27.2 / 27.3 beta 1** (task-43): a descoberta consulta primeiro o **índice do ContainerManager** (`wq_container_paths_for_identifier` → `EXContainerDiscoveryPolicy.h`) antes de LaunchServices/listagem; identidade por `wq_container_path_has_identifier`/metadata; **`lstat` deixa de ser portão** antes do grant; 5 flags candidatas com preferência aprendida por build (`WQAccessGrantPolicy.h`, `wq.preferredQueryFlags.v<major>.<build>`); `wq_worse_query_diagnostic` aparece na Conta/Copiar diagnóstico e no `_failureDiagnostic` (todo iOS ≥26); bundle MHA/App Group mantidos (App Group OK no aparelho; **sem variante standard**); (b) **overlay de ativação** (task-44): `EXAccessViewController` substitui o alerta nativo — intro “Liberar acesso”/“Ativar acesso”/“Agora não” → ativando → “ACESSO ATIVADO”/“Continuar” ou falha amigável, sem texto de risco/reboot na UI, 1 tentativa/launch, retoma toggle pendente; (c) **Login P1** (task-42): card centralizado por `_cardCenterYConstraint` em `viewDidLayoutSubviews` (sem `_stageView`/`tightBottom`/`contentHeightEqual`), botão 54 pt, reset de inset/offset; corrige o deslocamento do Login minimalista.
- `build.sh` compila **todos os `EX*.m`** da raiz (serviços `EXModels`,
  `EXKeychain`, `EXDeviceInfo`, `EXAPIClient`, `EXInjector`, `EXSession` + UI
  `EXRootController`, `EXTheme`, `EXBackgroundView`, `EXFunctionCardView`,
  `EXSuccessModal`, `EXLoginViewController`, `EXMainTabController`,
  `EXHomeViewController`, `EXAccountViewController`, `EXAccessViewController`) além do motor WQ Files,
  `main.m` e do objeto Swift `WQShortcutsIntents.o` (`WQShortcuts.swift`,
  App Intents; module-name `WQFiles` mantido). Arquivos `EX*.m` novos são
  incluídos automaticamente pelo glob.
- `main.m` foi alterado **só** na fábrica `wq_make_root_view_controller()`:
  continua protegida por `wq_ios_supported()` e retorna `[EXRootController new]`.
  Todo o bootstrap do WQ em `main()` (resolvers de label/LaunchServices, health,
  crash/log, scan lifecycle) permanece igual.
- `Info.plist`: `CFBundleIdentifier=com.apple.mobile.MobileHouseArrest`,
  `CFBundleDisplayName`/`CFBundleName=EXTERNAL IOS`,
  `CFBundleExecutable=ExternalIOS`, `CFBundleShortVersionString=1.0.7`,
  `CFBundleVersion=7`, `MinimumOSVersion=15.0`,
  `UIFileSharingEnabled=true`, `LSSupportsOpeningDocumentsInPlace=true`,
  `UIUserInterfaceStyle=Dark`; sem tipos de documento/UT antigos do WQ.
  `UILaunchScreen` usa `EXLaunchLogo`/`EXLaunchBackground` (asset catalog,
  `Design/Launch`).
- `Design/Icons/*.png` (8 funções, 1x/@2x/@3x) são copiados para `$APP/Icons/`
  e para a raiz do bundle (para `[UIImage imageNamed:@"ext_hs_alto"]`); ícone
  do app vem de `icons/AppIcon1024*.png` via `actool`/`Assets.car`.
- **Preflight antigo do WQ não é o gate**: `tests/run_all_tests.sh` verifica
  nomes/bundle/App Group antigos e quebra com o rename. O `build.sh` não o
  executa por padrão; `WQ_SKIP_PREFLIGHT=1` é aceito como no-op legado.
  Opcionalmente use `EXTERNAL_PREFLIGHT_RUNNER=/caminho/runner.sh`. A suíte
  antiga permanece no repo como referência/atribuição.
- Variáveis: `EXTERNAL_FINAL_IPA` (alias legado `WQFILES_FINAL_IPA`),
  `EXTERNAL_TROLLSTORE=0|1` (default 1), `WQ_ENTITLEMENTS`
  (`entitlements.plist` default; `entitlements-hotd0g.plist` para perfil com
  Siri; `entitlements-trollstore.plist` torna o IPA principal TrollStore e o
  `.tipa` uma cópia), `WQ_EXTRA_CFLAGS`.
- Requer Xcode completo (não só CLT): `swiftc`, `clang`, `xcrun actool`,
  `xcrun appintentsmetadataprocessor`, `xcrun vtool`, `plutil`,
  `/usr/libexec/PlistBuddy`, `codesign`, `zip`, `unzip`, `git`.
- O `build.sh` valida antes de publicar: bundle/versão/build/min OS/executável,
  App Group assinado, `application-identifier` do TrollStore (e ausência no
  build padrão), metadata AppIntents/Shortcuts, `Assets.car`/ícone, SDK ≥ 27.1
  stamp, `codesign --verify`, conteúdo do ZIP. **Os dois artefatos (`.ipa` e
  `.tipa`) só são publicados depois que todas as validações passam**; se algo
  falhar, os arquivos anteriores não são substituídos. Com
  `EXTERNAL_TROLLSTORE=0`, um `.tipa` antigo na mesma pasta é removido para não
  ficar inconsistente com o `.ipa` novo.
- CI: `.github/workflows/build-external-ios.yml` (macOS, sem certificados;
  artefatos não assinados para re-assinatura/TrollStore).

**Hotfix 1.0.10 (build 11):** no iOS 27.2.1 o índice do ContainerManager voltou vazio (`CM_index=0`) e o app não chamava o MHA-C2 na rota worse_query; agora, quando índice/LS/list não acham, o `EXInjector` chama `[EXMHA resolveGameContainerPath]` (o 3106 usa MCMActivateContainerPath(2, bundle) no 27.2.1) e usa o path do jogo para o grant worse_query no container real.

**Hotfix 1.0.11 (build 12):** reforço do fallback MHA-C2: se o lease MCM (0x900000000) falhar no 27.2.1, o `EXMHA` tenta **path-only** `MCMContainerPathForIdentifier` (flags 0x100000000, sem token) como no 3106 3.2.8, e o diagnóstico de falha passa a mostrar `MHA-C2: active=… diag=…`; o mcm_bridge 3105 não foi alterado.

**Hotfix 1.0.12 (build 13):** 6º candidato de flag **`0x8100000000`** (Gester/MIT, iOS 27.2) + instrumentação do worse_query (`appgroup: entitled/chosen/root/src`, `cm: classes/retry flags`, `last_grant: flags=[…]`, `MHA-C2: isSupported/attempted/active/diag`) + retry do índice CM com flags `0x100000000`/part 0 + fallback de cópia do container via MHA-C2. Sem mudança de default (27+→0, 26→1); `mcm_bridge` 3105 intocado.

**1.1.0 (build 14) — deploy do BYPASS:** nova aba **BYPASS** (3 abas Início·BYPASS·Conta), proxy/VPN novos em `https://proxyios.online/bypass/*` (serviço isolado; sem keys/funções do Proxy Remote), horas 1–48, “Baixar certificado” (CA MITM nova) e “Conectar” (perfil IKEv2 + OnDemand). `Info.plist` ativa `EX_BypassBaseURL`/`EX_BypassToken`; o serviço foi deployado na VPS (pool 10.88.0.0/24, location `/bypass/`, PXR intacto).

**1.1.1 (build 15) — correção do crash ao entrar:** o `EXBypassStatusView` sobrescrevia `initWithFrame:` chamando `[super initWithStyle:]`; `EXSurfaceView -initWithStyle:` chama `[self initWithFrame:]`, gerando recursão infinita e fechando o app ao carregar a 3ª aba após o login. Agora usa `[super initWithFrame:frame]` + `self.surfaceStyle = EXSurfaceStyleCard`; teste de regressão incluso.

**1.2.4 (build 20) — backup do assetindexer original com nome/caminho original (task-72):** metadata schema 2 grava `original_filename` + `original_path`; o restore grava os bytes originais **no caminho/nome original** (nunca no `asset.filename` do servidor) e não restaura sobre arquivo errado; o apply/scan aceitam fallback seguro para o `assetindexer*` atual do avatar por evidência (mtime mais novo) quando o filename do servidor está desatualizado — mantendo o nome original, sem renomear; exige `asset.filename` exato como prioridade quando existe; arquiva backup antigo em update e nunca snapshot de arquivo já injetado. Ver §5.9.

**1.2.3 (build 19) — iOS 27.3 (24C69) hotd0g: identidade do signer + variante appid + picker (task-60):** o signer grava `application-identifier = dev.sagittarius3983.giraffe7620` (`WQSiriClientBundleID = sagittarius3983.giraffe7620`) enquanto o app instalado é `com.apple.mobile.MobileHouseArrest`; o `siriactionsd` responde **4097**. O diagnóstico reconhece Signulous-like com `app.`/`dev.`/sem prefixo e mostra a ação (ativar **Match provisioning identifier** OU usar a variante **`EXTERNAL-IOS-1.2.4-appid-sagittarius.ipa`**, bundle `sagittarius3983.giraffe7620`); o picker do carrier ganhou `@try/@catch` (`NSInternalInconsistencyException` por import-copy do signer, upstream #122). Ver §5.8.

**1.2.2 (build 18) — localização exata do assetindexer no kernel (task-51):** o apply usa o **`asset.filename` exato** vindo do servidor (hoje `assetindexer.dPZCmLmuumo4oaLW5H6oNbHz1EI~3D`) e só substitui o arquivo com esse nome; a localização genérica também prefere esse nome exato, e o cache de alvo é invalidado se não for o arquivo esperado. Antes, um score por prefixo/magic podia escolher outro `assetindexer*` (ex.: `assetindexer` puro ou hash hexadecimal).

**1.2.1 (build 17) — correção da gravação no iOS 26.7.1/worse_query (task-50):** o `wq_grant` passou a validar **escrita** com `WQPathWriteProbe`/`WQTokenSatisfies` (`wq_grant_write`), re-caminhando os candidatos quando o token cacheado é read-only e preservando o grant de leitura se nenhum escrever; o `wq_write` deixou de falhar após o “acesso liberado”. O erro real (`writeError`/errno/etapa/rota/resultado e flags tentadas) agora aparece no rodapé da Conta, no “Copiar diagnóstico” e como `Detalhe:` na mensagem; fallback MHA-C2 só depois do `wq_write` falhar. Ver §5.7.

**1.2.0 (build 16) — BYPASS v2:** um **único** perfil de certificados em `/bypass/roots` (2 CAs raiz: BYPASS MITM CA + BYPASS VPN CA) + **Conectar** cria/liga a VPN IKEv2 pelo app via **NEVPNManager** (`identityData` do `/bypass/profile`); conectado vira botão **vermelho Desconectar** (stopVPNTunnel); estado real da VPN separado do status do serviço; entitlement `com.apple.developer.networking.vpn.api` no .tipa e `-framework NetworkExtension`. Sem perfil VPN no Safari/OnDemand. `/bypass/status` com VPN ligada corrigido (allow-host `proxyios.online`).

### Validação estática feita no Windows

```bash
python3 scripts/verify_external_ios.py     # contrato de build/Info/entitlements/main/build.sh
python3 - <<'PY' ... plistlib ...          # Info.plist e entitlements*.plist válidos
shellcheck -s bash build.sh                # sem erros de sintaxe/erros
```

O que **não** foi validado aqui: compilação Objective-C real, `actool`,
`codesign`, instalação e execução no iPhone — isso é o checklist do
`BUILD-EXTERNAL.md` (Mac/CI + aparelho).

---

## 3. Instalação

> Use uma key válida do PROXY REMOTE e instale somente em aparelho seu. O app
> não pede IPv4 e não instala perfil VPN — ele baixa o `assetindexer` licenciado
> pelo backend e o grava no container do Free Fire.

### 3.1 AltStore / SideStore / FlekStore / Sideloadly / Feather etc. (IPA padrão)

1. Instale `EXTERNAL-IOS.ipa` pelo gerenciador (conta Apple gratuita: **7 dias**
   e até **3 apps**; renove/reaplica quando expirar; Developer Mode ligado em
   Ajustes → Privacidade e Segurança em iOS 16+).
2. **Preserve o App Group `group.com.proxyremote.externalios`** no perfil/
   re-assinatura (Custom Entitlements / App Group no gerenciador; veja o
   `BUILD-EXTERNAL.md` §4). Sem App Group, `worse_query` não funciona; o app
   pode ainda usar hotd0g onde ele existe.
3. Para **hotd0g**: use um perfil com `com.apple.developer.siri` (ou
   `WQ_ENTITLEMENTS=entitlements-hotd0g.plist` antes de re-assinar; adicione a
   entitlement no sideloader). O `application-identifier` deve corresponder ao
   bundle `com.apple.mobile.MobileHouseArrest` do perfil (ex.: `TEAMID.com.apple.mobile.MobileHouseArrest`).
4. Abra o app e entre com a key. Se o iOS pedir para confiar no desenvolvedor:
   Ajustes → Geral → VPN e Gerenciamento de Dispositivos → confiar.

### 3.2 TrollStore (`.tipa`)

1. Instale `EXTERNAL-IOS-trollstore.tipa` pelo TrollStore (o `.tipa` já leva
   `application-identifier=EXTERNAL000.com.apple.mobile.MobileHouseArrest` e o App
   Group). **Não** use o `.tipa` em AltStore/SideStore (o identifier não é um
   Team ID real); use o `.ipa` nesses casos.
2. O TrollStore mantém os entitlements do IPA, então hotd0g/worse_query
   funcionam sem re-assinatura (iOS 16: o `application-identifier` é necessário
   para o siriactionsd).
3. Abra o app; o fluxo é o mesmo (login por key, Início, Conta).

### 3.3 Rotas de acesso (versão 1.2.4 — kernel 3105 + bad_query/MHA-C2 3105 + WQ Files)

| iOS | Rota | Observação |
|---|---|---|
| 17.0–17.7.x (exceto A10 no 17) e 18.0–18.7.1 | **kernel** (3105 / 3105-recente) | **explícita**: botão “Ativar acesso kernel” + tela `EXAccessViewController` (intro → ativando → ativado / falha; sem alerta nativo), 1× por abertura; 18.2.1 incluído; 18.7.2+ recusado (CVE-2025-43510/43520); A10+iOS 17 recusado |
| 26.0–26.6.1 | **bad_query + MHA-C2** (3105 / 3105-recente) | automática, sem unlock e sem carrier; MHA-C2 descobre/ativa o container |
| 26.7–27.2 e 27.3 beta 1 (`24C5037i`) | **worse_query** (WQ Files, App Group) | rota existente, sem regressão |
| 15, 16, 18.7.2+ e 27.3 beta 2+ | **hotd0g** (iOS 18/27: carrier `No Meu iPhone`) | rota existente |

**Fallback**: kernel falhou → hotd0g (com carrier em iOS 18); bad_query falhou →
worse_query se disponível, senão hotd0g. O estado de falha fica visível
(`warningMessage`/diagnóstico) e nunca impede a rota alternativa. A rota
kernel é **uma tentativa por abertura** do app: depois de falhar, só reabrir
o app permite tentar de novo. bad_query é automática e não tem botão.

- **hotd0g carrier (iOS 18/27)**: na primeira vez a Início mostra **“Acesso
  necessário”**; toque em **“Configurar acesso”** e escolha **qualquer pasta em
  No Meu iPhone** (Arquivos → No Meu iPhone; não precisa ser a pasta do app).
  O app guarda o bookmark de FileProvider (`wq_hotdog_set_carrier_url`) e
  refaz a localização do container. Se o seletor for cancelado, nenhum alerta
  de erro é mostrado. O serviço de Atalhos (siriactionsd) precisa estar
  respondendo; se ficar travado, reinicie o aparelho.
- A tela Conta mostra a rota/compatibilidade (ex.: `hotd0g · iOS 18.5 · carrier
  OK`, `worse_query · iOS 26.1 · App Group OK`, `kernel · iOS 18.2.1 · ativo
  (completo)`, `bad_query · iOS 26.2 · ativo`). `accessDetail` explica falhas
  (App Group ausente, carrier não configurado, etc.).
- O app **não** usa caminho fixo absoluto: o container é resolvido por
  `wq_ls_container_paths` + `wq_bundle_id_for_container`/`wq_container_label`,
  com fallback por `wq_list("/private/var/mobile/Containers/Data/Application")`.

#### bad_query em iOS 26.0–26.6.1: root grant -4 não é fatal (task-40 / 1.0.8)

Em algumas builds do iOS 26 o `bad_query()` no **root**
`/var/mobile/Containers/Data/Application` retorna **-4**:
`container_query_get_single_result` acha o resultado, mas
`container_copy_sandbox_token` devolve `NULL` (o root não é “grantable” em toda
build 26 — como o próprio 3105 documenta, o `ContainerStore` dele cai para
MHA-C2/`bad_query_list`). O nosso probe antigo tratava -4 como falha total e
marcava a rota como Failed, pulando inclusive MHA-C2 e a descoberta.

Agora `EXBadQuery probe` (decisão na tabela C pura
[`EXBadQueryProbePolicy.h`](EXBadQueryProbePolicy.h)) faz:

1. `grantPath` no root → se `>= 0`: **Active** (caminho de sempre);
2. se o root grant falhar (ex.: -4): tenta **MHA-C2**
   (`[EXMHA resolveGameContainerPath]` → `MCMActivateContainerPath(2,
   "com.dts.freefireth", NO)`); se resolver o container → **Active** com
   diagnóstico `bad_query ativo via MHA-C2 (root grant handle -4; container …)`;
3. senão, tenta **`bad_query_list`** no root (fsgetpath/inode walk, via
   `EXBadQueryRawListChildren` + `EXBadQueryDynamicMaxInode`, **sem exigir
   Active nem root grant**); se listar `N > 0` entradas → **Active** com
   diagnóstico `bad_query ativo via bad_query_list (root grant handle -4, N
   entradas)`;
4. só se **tudo** falhar → **Failed**, com diagnóstico PT-BR correto
   (`bad_query falhou no probe: root grant handle -4 … sem sandbox token;
   MHA-C2 não resolveu (…); bad_query_list: …`) e fallback para
   worse_query/hotd0g. Nunca mais diz “iOS fora de 26.0–26.6.1” quando o
   aparelho está em 26.

Discovery não exige root grant: `listDirectory` tenta grant→POSIX, cai para
`bad_query_list` e, se preciso, POSIX direto (token MHA); `readFile`/`writeFile`/
`statPath`/`fileExists`/`fileVersionAtPath` tentam POSIX direto quando o grant
falha (MHA ativo) ou o handle é negativo; `findGameContainerPath` lê o metadata
do container por `readFile` e, se vazio, por POSIX direto, e aceita o container
quando o metadata casa mesmo sem `lstat` do diretório. Se o probe falhou mas o
MHA-C2 resolver depois, `EXInjector` tenta uma recuperação (`tryActivateViaMHA`)
uma vez, sem loop. `EXPathIsGameContainer` ganhou um último recurso de metadata
via rota WQ para worse_query/hotd0g. Na **Conta**, o rodapé da rota bad_query
mostra o diagnóstico do `bad_query` (root/MHA/list) e o “Copiar diagnóstico”
inclui `bad_query:`; é possível ver qual fallback o probe usou.

#### worse_query em iOS 26.7–27.2 / 27.3 beta 1: fix do 1.0.9 (task-43 + análise 3106 3.2.8 / task-41)

**Sintoma (1.0.8/9):** no iOS 27 o app dizia “não achou o container” mesmo com o
Free Fire instalado (o 1.0.8 funcionou no iOS 26 por `bad_query`). Em 26.7+ a
rota é `worse_query` (precisa do App Group). A análise do **3106 3.2.8**
(`exploit/worse_query.m` 41.868 B, sha256 `0ea93420…`; `helpers/ContainerStore.swift`)
mostrou **três portas fechadas** no nosso baseline WQ Files 0.9.75:

1. **`lstat` era portão rígido antes do grant.** Em builds 27.x `stat()` de um
   caminho sem token pode ser recusado (EPERM) e o nosso `wq_grant_unchecked`
   retornava NO **sem nunca rodar a query**. Agora a decisão é
   [`WQAccessGrantPolicy.h`](WQAccessGrantPolicy.h): sem `stat` ainda tenta o
   worse_query; o token precisa tornar o alvo stat-ável (lstat + open); hotd0g
   só depois de recusa EPERM/EACCES, nunca para alvo ausente (ENOENT).
2. **Só 2 flags de query + preferência em memória.** Agora são **5 flags candidatas** (worse_query) na ordem do 3106 3.2.8:
   `0x8000000000, 0x0800000000, 0x4000000000, 0x1000000000, 0x0`; preferência persistida por build em
   `wq.preferredQueryFlags.v<major>.<build>` (default 27+ → 0/standard,
   26.x → 1/alternative) e **walk completo**: só para em erro de infraestrutura
   (`-1/-2/-3/-4/-9`); `-5` também pode ser “flag sem resultado”
   (`container_query_get_single_result` NULL) e **continua**; `-6/-7/-8`
   continuam (token que não abre é liberado); preferência aprendida que falha
   no walk é limpa.
3. **Descoberta no 27:** o app recusa o full inode scan (`EXWQFullScanDecline`)
   → o store do LaunchServices nunca é descoberto; o grant no parent é negado
   em algumas builds e no 27.2+ o xattr identifier e o metadata plist
   root-only não são legíveis. Agora o **índice do containermanagerd** resolve
   direto (`wq_container_paths_for_identifier(EXGameBundleID)`,
   `wq_container_identifier_map`, `wq_container_path_has_identifier`;
   classes `{0,2,5,7,8,10,11,13}`, TTL 60 s, invalidado com o cache de labels),
   consultado **antes** de LaunchServices/listagem; candidatos são validados
   por [`EXContainerDiscoveryPolicy.h`](EXContainerDiscoveryPolicy.h) (só
   `/private/var/mobile/Containers/Data/Application/<UUID>`), e
   `EXPathIsGameContainer` usa o mesmo índice. LS/listagem ficam de fallback.
4. **Cache swap:** além do `WQCacheSwapReset`/`wq_reset_access_cache` que o
   baseline já tinha, o `WQCacheSwapBegin` agora **auto-repara** quando o
   recover falha (loga `WQCacheStateString`, reset, continua o swap) e o
   recover sincroniza o unlink do marker (`WQAccessSafety.h`, task-41).

**Diagnóstico novo (Conta → rodapé/Copiar diagnóstico e `_failureDiagnostic`):**
`worse_query: iOS 27.0.1 (24A350) supported_os=YES patched=NO available=YES App Group=OK (group.com.proxyremote.externalios) rota=automatic flags=default 0 (standard) CM_index=123`.
Como interpretar:

- **`App Group=NONE` / `available=NO`** → o signer **descartou o App Group**
  (Sideloadly padrão, perfil wildcard `*`, conta gratuita). Re-assine
  preservando `group.com.proxyremote.externalios` (§3.1/Apêndice). Sem grupo
  a rota cai em hotd0g e, sem carrier no iOS 27, dá o mesmo “não achou o
  container”. O 3106 diz que “MHA não carrega App Group”, mas isso é limitação
  do esquema de assinatura deles (perfil enterprise/wildcard), **não do iOS**:
  o nosso IPA carrega bundle MHA **e** App Group na própria assinatura. O
  bundle MHA foi mantido (sem variante standard nesta versão); a variante
  `com.proxyremote.externalios` + App Group só se o diagnóstico mostrar
  `App Group=NONE` (decisão do lead; novo app id, perde a ativação MHA-C2 em
  26.0–26.6.1).
- **`patched=YES` / `supported_os=NO`** → iOS 27.3 beta 2+/release: a Apple
  patchou o worse_query; a rota é hotd0g + carrier no `No Meu iPhone`
  (esperado, não é regressão).
- **`App Group=OK` e `CM_index=0`/`not built`** → anexar os logs
  `EXTERNAL: indice do ContainerManager: …`.
- **`App Group=OK`, `CM_index>0` e ainda falha** → anexar
  `grant: … flags [..] tentadas, último=.., lstat inicial=..` (se
  `lstat inicial=Operation not permitted (errno 1)` é o caso 27.x que o fix
  ataca; `-1/-2/-3/-4/-9` é infra/API/App Group/lock).
- `flags=N (candidate N)` = preferência aprendida naquele build; se o walk
  falhou e limpou, aparece `default …` e “preferência de flags N falhou;
  limpando…”.

**Limitações conhecidas (1.0.9):** write probe/`wq_grant_ex` ainda **não
integrado** (os helpers `WQPathWriteProbe`/`WQTokenSatisfies` existem em
`WQAccessSafety.h`; o grant de leitura continua com a semântica antiga e um
token read-only pode passar); `worse_query_recover()`→reset no launch não foi
portado como no 3106 (cache: auto-repair no `Begin` + reset throttle 60 s no 1º
`-5`); sem `worse_query_forget_all`. **Ainda sem validação em iPhone real** —
pedir versão+build exatos, **Conta → Copiar diagnóstico** e como assinou.
**Proveniência:** correções de worse_query portadas do **3106 3.2.8**
(GPL-3.0; `THIRD_PARTY_NOTICES.md`); kernel/bad_query/MHA-C2 continuam
**3105**. Detalhes/linhas/hashes: `BUILD-EXTERNAL.md` §5.1.7 e
`proxyremote/TEST-REPORT.md` §21.

#### 1.0.10 (task-45) — caso real iOS 27.2.1 (24B156): `CM_index=0`/`flags=default 0` → fallback MHA-C2 na rota worse_query

No iOS **27.2.1 (24B156)** o diagnóstico real da 1.0.9/10 foi:
`supported_os=YES patched=NO available=YES App Group=OK (group.4585de141b4f6bbf.1) rota=automatic flags=default 0 (standard) CM_index=0`.
O `group.4585…1` é o **remap do signer** (grupo derivado da conta) — o
`wq_app_group()` lê o entitlement dinamicamente e usou esse grupo; `App Group=OK`
confirma root/swap. O problema era a **descoberta**: `CM_index=0` (a enumeração
do containermanagerd não devolveu nenhuma entrada), o store do LaunchServices
não é descoberto (o app recusa o full scan e não tem path lembrado) e a
listagem do parent é recusada; além disso o **MHA-C2 só rodava dentro de
`[EXBadQuery isActive]`** (nunca no 27). `flags=default 0` é consequência: a
preferência só é salva quando um token abre o alvo; as tentativas foram no root
(não grantable), não no container do jogo.

**1.0.10:** `EXInjector._syncLocateContainerWithError` chama
`[EXMHA resolveGameContainerPath]` (MCM `MCMActivateContainerPath(2,
"com.dts.freefireth", NO)`) **depois do índice CM vazio e antes de LS/listagem**
(o 3106 3.2.8 usa MHA-C2/MCM como fonte de path no 27.2.1 em
`ContainerStore.resolveAppContainerPath`, sem gate de SO/backend). O `EXMHA`
ganhou **path-only**: se o lease falha, tenta `MCMContainerPathForIdentifier`
(flags 0x100000000, sem token; porta 3106 `mcm_bridge.m:312-338`, sem tocar no
`exploit/mcm_bridge.m` 3105). O path do MCM serve ao grant worse_query no
container real (o root é que não é grantable), e com `EXMHA isActive` os
`EX_syncListDir`/`EX_syncReadPath`/`EX_syncWritePath` já usam Foundation/POSIX —
a injeção pode funcionar só com o token MHA, mesmo que `flags` continue
`default 0`. O `_failureDiagnostic` agora anexa `MHA-C2: active=… diag=…` e o
diagnóstico `worse_query:` vale todo iOS ≥26 (inclusive 27.3b2+ patched).

**Limitações/1.0.11:** sem validação em device ainda; se o MCM recusar
lookup/lease nesta assinatura, o 1.0.11 traz instrumentação fina (App Group
`entitled/chosen/root/src`, `cm_classes`, `last_grant` por candidato,
`lastMHAWorseQueryDiagnostic`). `CM_index=0` segue sem causa fechada — hipótese
barata: retry com `container_query_operation_set_flags(0x100000000)` + `part 0`
(como o `MCMEnumerateIdentifiersForClass` usa; o índice não seta flags) +
`cm_classes` no log; ressalva: 3106/WQ 0.9.75 não usam o índice CM no 27.2.1 (cache/LS)
(usam LS DB/cache achado por scan — o nosso app recusa o full scan). O backup
completo do container (`wq_copy_to_local`) pode falhar sob MHA-only (não-fatal;
baseline/apply/verify usam `EX_sync*`). **Upstream:** 0.9.75 é a última release
(18/12/2026) — não existe 0.9.76+; nada novo a portar.
**Campo:** instalar 1.0.10 e enviar “Conta → Copiar diagnóstico” completo + log
(`MHA-C2: active=… diag=…`, `EXTERNAL: container do Free Fire resolvido via
MHA-C2…`, `indice do ContainerManager…`). Detalhes: `BUILD-EXTERNAL.md`
§5.1.9 e `proxyremote/TEST-REPORT.md` §22.

#### 1.0.11/12 (entregue) e 1.0.12/13 (bump do lead; build/push conforme lead) — MHA-C2 + path-only; 6º candidato de flag (Gester) e instrumentação de campo (task-45)

**1.0.11/12 (entregue; build CI 50520443963):** consolida o fallback MHA-C2 na
rota worse_query descrito no bloco 1.0.10 + **path-only** em `EXMHA`
(`MCMContainerPathForIdentifier`, flags 0x100000000, quando o lease MCM
0x900000000 falha — porta MHA-C2 do 3106 3.2.8 `mcm_bridge.m:312-338`, sem tocar no
`exploit/mcm_bridge.m` 3105) + `MHA-C2: active=… diag=…` no
`_failureDiagnostic`. `Info.plist` = 1.0.11/12.

**1.0.12/13 (bump 1.0.12/13 aplicado pelo lead em 15:14; build/push conforme o
lead):** `Info.plist`/verify já estão em 1.0.12/13 (verify 223 OK). Mudanças:

1. **6º candidato de flag `0x8100000000`** em `WQAccessGrantPolicy.h`:
   `{0x8000000000, 0x0800000000, 0x4000000000, 0x1000000000, 0x0,
   0x8100000000}` — count **6**; a ordem preserva os 5 flags do 3106 e o default
   27+→0 / 26.x→1; preferência aprendida vale p/ índices 0..5. Valor
   documentado pelo **Gester** (`sasobhabha/Gester`, MIT, `docs/EXPLOIT.md` §1):
   `0x8100000000` = `0x8000000000` (extension type 3) | `0x100000000`
   ("include path"), p/ class-7 + part 3 + partDomain vazio no 27.2. Só a
   constante foi usada (nenhum código do Gester copiado); crédito em
   `THIRD_PARTY_NOTICES.md` (seção “Gester (MIT)”).
2. **Instrumentação de campo** no `WQAccess.m` (`wq_diag_set/get`), anexada ao
   fim de `wq_worse_query_diagnostic()` (o prefixo `worse_query: iOS …
   supported_os=… patched=… available=… App Group=… rota=… flags=…
   CM_index=…` continua igual):
   - `appgroup: entitled=… chosen=… root=… src=token|containermanager|filemanager`
     (fonte do root escolhido; se `src` não for `token`, o swap pode estar na
     pasta errada);
   - `cm: api=… path=… id=… flags=… part=… c0:<seen>/<accepted> c2:… c5:… c7:…
     c8:… c10:… c11:… c13:… [retry(flags=0x100000000,part=0): …]` (símbolos e
     objetos vistos/aceitos por classe; `retry` só quando a 1ª passada veio
     vazia);
   - `last_grant: key=… haveStat=… lstatErr=… flags=[0:<code>{<stage>;f0 r=…
     t=… c=… e=…} …] hit=… handle=…` (`<code>` = retorno de `wq_query`;
     `r`=result, `t`=token, `c`=consume handle (-999 = sem token), `e`=errno;
     stage `cache-begin-ok`/`cache-begin-fail`/`lib-…`/`lock-fail`/`recover-fail`);
   - `MHA-C2: isSupported=… attempted=… active=… diag=…` no
     `_failureDiagnostic` (alerta + Conta → Copiar diagnóstico).
3. **Retry do índice CM com flags `0x100000000` + part 0** quando a 1ª passada
   (sem flags) volta vazia — mesma combinação de
   `MCMEnumerateIdentifiersForClass` (achado ios26-3106, §22; flags do índice CM); a trace registra
   `retry(...)` e as contagens da 2ª passada.
4. **Fallback de cópia do backup completo sob MHA-only**
   (`_syncCopyContainerFile`): se `wq_copy_to_local` falhar e `[EXMHA isActive]`,
   tenta `NSFileManager copyItemAtPath:` direto (token MHA cobre o container);
   não-fatal, idempotente, loga `backup do container copiado via MHA-C2
   (fallback)`.
5. **Testes/verify:** `tests/test_external_ios_worse_query_27.py` **12**
   (matriz C de 6 candidatos, default/learned/walk de 6, instrumentação
   appgroup/cm/last_grant/MHA-C2, backup fallback, path-only, índice→MHA→LS,
   descoberta simulada); `tests/test_worse_query_3106.py` **12 passed + 1 skip**
   (ajustado p/ 6 candidatos/walk 6); `scripts/verify_external_ios.py`
   **223 OK / 0 falhas**; suíte externa dos 7 arquivos **93 passed, 3 skipped**;
   clang `-fsyntax-only` (SDK 18.6) OK em `WQAccess.m`/`EXInjector.m`.

**Como ler os campos novos:** `appgroup src=token` → root é o folder para o qual
os tokens são emitidos (correto); `src=filemanager/containermanager` → pode ser
o folder errado; `cm … c2:0/0` → a classe 2 iterou 0 objetos; se
`retry(…):` também 0/0 → enumeração vazia mesmo com flags (não é falta de
flags); `last_grant flags=[0:-5{cache-begin-ok;f0 r=0 t=0 c=-999 e=0} …]` →
`r=0` = `container_query_get_single_result` NULL (flag sem resultado),
`r=1 t=0` = result sem token, `r=1 t=1 c=-1` = consume falhou, `c>=0` =
handle; `cache-begin-fail` = swap do `Library/Caches` não começou;
`MHA-C2: isSupported=NO` → bundle instalado ≠ `com.apple.mobile.MobileHouseArrest`
ou faltou símbolo no `mcm_bridge`; `isSupported=YES attempted=YES active=NO
diag=…` → MCM consultado e falhou (`lookup denied posix=…`, `container root
open failed errno=…`, `MCM object contained no sandbox token` ou `path-only`);
`attempted=NO` → o bloco só roda com `matches.count==0` (o índice CM já tinha
candidatos que falharam na listagem).

**Riscos:** 1.0.12/13 ainda sem device; `0x8100000000` é o valor do Gester p/
27.2 — não é garantido que o daemon aceite os bits do mesmo modo (é só um
candidato adicional no fim do walk; default inalterado); a instrumentação deixa
a linha longa (~600–1000 chars; o prefixo até `CM_index=` continua válido); sem
smoke/push. Hashes 1.0.12/13 (pós-bump): `WQAccess.m` `a3255ea1…` (253.675 B),
`WQAccessGrantPolicy.h` `9a679370…` (6.805 B), `EXInjector.m` `8afa1762…`
(150.851 B), `EXMHA.m` `870e7476…` (inalterado), `EXDeviceInfo.m` `9aa4e558…`,
`EXAccountViewController.m` `3a17ac1d…`, `Info.plist` `bc370690…` (1.0.12/13),
test_27 `46128029…`, test_worse_query_3106 `47de1987…`, verify `678f076e…`,
`THIRD_PARTY_NOTICES.md` `77cc896b…`, TEST-REPORT `a5f92bde…`;
`WQAccess.h`/`WQAccessSafety.h` inalterados (`38ee0b83…`/`b8acca92…`).
Detalhes: `proxyremote/TEST-REPORT.md` §23 e `BUILD-EXTERNAL.md` §5.1.10.

---

## 4. Uso

1. **Login**: digite a key (`XXXX-XXXX-XXXX`) e toque em entrar. Sem IPv4.
2. **Início**: aguarde “Preparando acesso…” / “Acesso pronto”. Se aparecer
   “Acesso necessário”, use “Configurar acesso” (carrier) ou “Tentar novamente”.
3. **Feche o Free Fire completamente** antes de ativar/desativar/trocar.
4. Ligue o toggle da função desejada. O app ativa no backend, baixa e valida o
   asset, faz backup do original, grava e verifica. Só então aparece
   **INJETADO COM SUCESSO** → **FECHAR**.
   O modal de injeção não exibe chip de status; o de restauração mantém o selo
   **ORIGINAL RESTAURADO**. O **X** de fechar fica dentro do card.
5. Abra o Free Fire. Para trocar, feche o jogo, ative outra função (o backup
   original é mantido) e reabra.
6. Para desligar: feche o jogo, desligue o toggle; ao restaurar e verificar os
   bytes originais aparece **DESATIVADO COM SUCESSO** → **FECHAR**.
7. **Conta**: dados da key/dispositivo/rota; **Sair** revoga o token, limpa o
   Keychain e volta ao Login.

> Se o arquivo do jogo estiver em uso (Free Fire aberto), a gravação pode
> falhar: o app mostra erro PT-BR e restaura o estado anterior/backend; feche o
> jogo e tente de novo. Se o Free Fire foi atualizado (novo `assetindexer` ou
> conteúdo diferente), o app avisa que o arquivo diverge e permite reaplicar
> ativando novamente; o backup antigo é arquivado em `backup/archive/`.

---

## 5. Arquitetura de serviços (`EX*.h/.m`)

| Arquivo | Papel |
|---|---|
| `EXServices.h` | Umbrella para a UI (`EXModels`, `EXKeychain`, `EXDeviceInfo`, `EXAPIClient`, `EXInjector`, `EXSession`). |
| `EXModels.{h,m}` | `EXKeyInfo`, `EXAssetInfo`, `EXFunctionInfo`, `EXAppConfig`, enums `EXSessionState`/`EXAccessState`/`EXAppliedState`, erros `EXErrorDomain`/`EXErrorCode` (PT-BR), helpers SHA-1 hex/Base64, datas. |
| `EXKeychain.{h,m}` | Key + token + **v2 session material** (`enc-key`, `mac-key`, `session-id`) + **device.id** (`device-id`, UUID estável) no Keychain (`kSecClassGenericPassword`, service `com.proxyremote.externalios.credentials`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, não sincronizável). `saveAPIKey:token:encKey:macKey:sessionID:error:`, `loadEncKey/loadMacKey/loadSessionID`, `loadOrCreateDeviceID`, `clearSessionWithError:` (mantém key + device.id) e `clearCredentialsWithError:` (limpa key + sessão; mantém device.id). Sem UserDefaults/NSLog/arquivos. |
| `EXDeviceInfo.{h,m}` | Modelo (`utsname.machine` + nome de marketing), iOS version, `kern.osversion`, app version/build, **device.id do Keychain** (`EXKeychain loadOrCreateDeviceID`; fallback `identifierForVendor`), rota (`wq_access_route`, `wq_worse_query_available`, `wq_hotdog_has_carrier`, `wq_hotdog_status`), compatibilidade; payload `device` do login. |
| `EXCrypto.{h,swift}` | Ponte **CryptoKit** (Swift, módulo `EXCrypto`, compilado separadamente no `build.sh`; interface ObjC escrita à mão em `EXCrypto.h`, sem header gerado): ECDH P-256 (`EXCryptoEphemeralKey`, x9.63 65 B), HKDF-SHA256 (`EXTERNAL-IOS|v2|enc`/`|mac`), AES-256-GCM (nonce 12, tag 16, AAD exato), HMAC-SHA256, SHA-256, random. A chave privada efêmera vive só na memória do login. |
| `EXSecurityGuard.{h,m}` | Anti-crack (defesa em profundidade): `P_TRACED` via `sysctl`, `DYLD_INSERT_LIBRARIES`/`FRIDA_GADGET`, portas Frida 27042/27043, paths clássicos de jailbreak/hook, `ptrace(PT_DENY_ATTACH)` no `+load`. Bloqueia login/refresh/ativar/desativar com `EXErrorCodeSecurityBlocked`; no build de simulador (`EXTERNAL_SIMULATOR=1`) ignora salvo `EX_SECURITY_STRICT_SIM=1`. |
| `EXAPIClient.{h,m}` | HTTPS `https://proxyios.online`, **API v2 apenas** (sem fallback plaintext/v1): login ECDH (`POST /api/external/login` com `v:2, product:"external_ios", client_pub, client_nonce, ts, device`), envelope AES-256-GCM (`kid ex-k1`), `enc_key/mac_key/session_id` em memória; `GET /api/external/me`, `POST /api/external/function`, `GET /api/external/functions/{id}/asset?format=raw`, `POST /api/external/logout` assinados (`Authorization`, `X-EX-TS`, `X-EX-NONCE`, `X-EX-SIG`, `X-EX-V:2`, `X-EX-BUILD:2`; canonical `EXR2|REQ|METHOD|PATH|TS|NONCE|SHA256_BODY`); respostas AEAD abertas com AAD exato; valida `ts ±120 s`, nonce de resposta único (cache 64); `/asset` decifra RAW na memória, valida `raw_size`, `raw_sha1` **hex** e magic UnityFS; timeouts 15 s API / 120 s asset; erros PT-BR (`invalid_key`, `key_revoked`, `key_expired`, `device_mismatch`, `unsupported_build`, `rate_limited`, `server_unavailable`, `unauthorized`, `function_unavailable`, `function_not_found`, `asset_not_found`, `unsupported_format`); callbacks na main thread; sem logar segredos. |
| `EXInjector.{h,m}` | Coração: health/`wq_load_display_names`, carrega LaunchServices, localiza container `com.dts.freefireth` e `assetindexer` (primário `Documents/contentcache/Compulsory/ios/gameassetbundles/avatar`; fallback recursivo; magic só informativo), bootstrap hotd0g carrier (`UIDocumentPicker` → `wq_hotdog_set_carrier_url`), backup em `Documents/EXTERNALIOS/backup` + metadata, baixa **sempre RAW** (`format=raw`), grava os bytes exatos com `wq_write` in-place, read-back SHA-1/tamanho, rollback verificado, restauração verificada, estado local (`EXLocalApplyState`), fila serial em background. |
| `EXSession.{h,m}` | `EXSession.sharedSession`: estado, funções, ativo, config, device, access state, login/auto-login/refresh/logout v2, ativar/desativar (backend + injector + rollback), reconcile no launch/refresh, warnings, preparação de acesso e picker do carrier. v2: salva key+token+enc/mac/session_id; **401 em `/me` → 1 relogin automático com a key salva (device.id preservado)**; erros fatais de credencial limpam a key e vão ao Login com mensagem (ex.: `device_mismatch` → “Key já vinculada a outro dispositivo”); rede/timeout/rate-limit mantêm a key; 401 em ativar/desativar limpa só a sessão (key+device.id ficam); `EXSecurityGuard` bloqueia operações; logout limpa tudo menos device.id. Completions e notificações (`EXSessionDidChangeNotification`, `EXAccessStateDidChangeNotification`) na main thread. |
| UI (`ios-ui`) | `EXRootController`, `EXLoginViewController`, `EXMainTabController`, `EXHomeViewController`, `EXAccountViewController`, `EXTheme`, `EXBackgroundView`, `EXFunctionCardView`, `EXSuccessModal`. |
| Build/infra | `main.m` (só a fábrica do root), `build.sh`, `Info.plist`, `entitlements*.plist`, `scripts/verify_external_ios.py`, `.github/workflows/build-external-ios.yml`, `BUILD-EXTERNAL.md`. |

### API usada (resumo — v2)

Base `https://proxyios.online`, prefixo `/api/external`, JSON UTF-8. **Sem
fallback v1/plaintext**: requisições autenticadas levam `Authorization: Bearer
<token>` + `X-EX-TS`, `X-EX-NONCE` (16 B aleatórios por request), `X-EX-SIG`
(HMAC-SHA256 lowercase hex sobre `EXR2|REQ|<METHOD>|<PATH_WITH_QUERY>|<TS>|<NONCE_B64>|<HEX_SHA256_BODY>`),
`X-EX-V: 2`, `X-EX-BUILD: 2`; respostas HTTP 200 são envelopes
`{v:2, alg:"AES-256-GCM", ts, nonce, data, tag}` abertos com
`enc_key` e `AAD = EXR2|RESP|<METHOD> <PATH_WITH_QUERY>|<req_nonce_b64>|<ts>|<resp_nonce_b64>`.
Contrato autoritativo: [`EXTERNAL-SECURITY-CONTRACT.md`](EXTERNAL-SECURITY-CONTRACT.md).

- `POST /api/external/login` — `{v:2, key, product:"external_ios", device:{id,model,os_version,os_build,app_version,app_build:"2",route}, client_pub, client_nonce, ts}` → envelope de login (`kid:"ex-k1"`, `server_nonce`, `salt`, `ts`, `nonce`, `data`, `tag`); plaintext `{ok, token, session_id, key:{id,masked,key,status,days,activated_at,expires_at,remaining_seconds,days_left,product}, device, functions[8], active_function, active_asset, config}`. Erros de login são JSON plaintext `{v:2,ok:false,code,ts}` (HTTP 401/403/400/429/503).
- `GET /api/external/me` — mesmo payload sem `token`/`session_id` (envelope AEAD).
- `POST /api/external/function` — `{"function_id":"ext_..."}` / `{"function_id":null}` → `{ok, active_function, active_asset, functions}`; erros lógicos vêm cifrados `{ok:false,code,detail}`.
- `GET /api/external/functions/{id}/asset?format=raw` — plaintext `{ok,function_id,format:"raw",raw_sha1:"<HEX40>",raw_size,data:"<b64 RAW>"}`; o app só aceita `raw`, valida tamanho/SHA-1/magic e **não grava cache do asset em disco**.
- `POST /api/external/logout` — assinado; `{ok:true}` cifrado; apaga a sessão.

A UI deve usar `EXSession.sharedSession` (ver comentários em `EXServices.h` /
`EXSession.h`): `restoreSessionWithCompletion:`, `loginWithKey:completion:`,
`refreshWithCompletion:`, `activateFunctionWithID:completion:`,
`deactivateFunctionWithCompletion:`, `prepareAccessWithCompletion:`,
`requestCarrierSetupFromViewController:completion:`, `logoutWithCompletion:`.
Sucesso de ativar/desativar **só** é retornado depois de escrita/restauração
verificada; a UI nunca deve mostrar o modal de sucesso quando `success == NO`.

---

## 5.1 Hotfix de runtime (travamentos / “Verificando acesso…” / diagnóstico)

Feedback real no iPhone motivou um endurecimento de runtime (sem mudar o contrato):

- **Timeouts**: `restoreSession`/`login`/`refresh` têm watchdog de **15 s** com
  *generation token*: o completion é chamado exatamente uma vez e o estado sai
  de `Loading` (auto-login → `Error`; login → `NeedsLogin`; refresh → permanece
  `Authenticated` com `lastErrorMessage`). Respostas atrasadas depois do
  timeout são ignoradas. O `EXAPIClient` usa 15 s de request timeout (asset:
  resource 120 s / espera de download 90 s).
- **Launch nunca espera reconcile**: o completion de restore/login/refresh é
  entregue assim que `/me`/`/login` responde. A preparação de acesso e o
  reconcile (`active_function` × arquivo local) rodam depois, em background:
  o reconcile só começa com `accessState == Ready`, tem flag própria
  (`isBusy` fica YES durante ele) e watchdog de **25 s**; não há loop de
  notificações/reconcile/refresh.
- **`prepareAccess`**: roda na workQueue do `EXInjector` (nunca na main), junta
  chamadas concorrentes (`_preparingAccess`), tem debounce e watchdog de
  **30 s** (estado `NeedsAccess` + retry). O fallback de varredura foi
  limitado (20 s, 2500 diretórios, 60k entradas, 500 checagens de magic); o
  caminho primário
  `Documents/contentcache/Compulsory/ios/gameassetbundles/avatar` é tentado
  primeiro. `wq_load_display_names` só é carregado quando a rota
  `worse_query` precisa (em hotd0g usa-se o fallback `wq_list`+label).
- **`wq_health_run` desligado do caminho padrão**: num App Group novo o health
  chamava `wq_enumerate(maxInode 0)`, que abre o alerta **“Scan all files?”**
  (texto do WQ Files) via `wq_confirm_full_scan` do `main.m` e fica esperando
  num semáforo (ou inicia um scan de inodes de minutos). O `EXInjector` instala
  `wq_set_full_scan_ui` recusando qualquer full scan e **não executa health**
  por padrão. Para diagnóstico opcional: `EX_ENABLE_WQ_HEALTH=1` (roda health
  com o full scan recusado; nunca abre alerta). A localização real do container
  (`wq_ls_container_paths`/`wq_list`/`wq_grant`/`wq_read`) continua sendo o
  teste de acesso efetivo.
- **Main thread**: `EXSession`/`EXInjector` nunca chamam WQ de I/O na main; os
  completions e notificações são sempre despachados para a main. Foi adicionado
  um *watchdog* de diagnóstico (ping na main a cada 1 s; loga
  `ALERTA main thread ocupada por N ms` se >250 ms) e logs de duração
  (`wq_log`, sem key/token): transições de estado, `restore/login/refresh`,
  `prepareAccess`, `apply`/`restore`, download, `wq_write`, leitura de
  verificação e `EXDeviceInfo.currentDevice`. O probe de rota/carrier do
  `EXDeviceInfo` roda **uma vez por processo numa queue de background** (cache):
  `wq_hotdog_has_carrier` faz bookmark/iCloud lookup (~4 s no simulador) e
  nunca mais é chamado na main; `EXInjector.needsHotdogCarrier` espera no
  máximo 2 s pelo resultado (na workQueue) em vez de repetir o probe. Em
  `worse_query` o carrier nem é consultado.
- **Logs**: `wq_log` do WQ (visível em Ajustes → Log do WQ/arquivo de log);
  nenhuma linha loga key, token, Authorization ou Bearer.
- **Modo mock de simulador** (`EXTERNAL_SIMULATOR=1` apenas — nunca no IPA de
  device): `EX_DEBUG_MOCK=1` deixa a sessão `Authenticated` com key fake
  (`DEMO-MOCK-0001`), 8 funções (1 ativa, 3 ativas disponíveis, 1 em manutenção
  com asset, 1 em manutenção sem asset, 1 ativa sem asset), `accessState=Ready`
  e `isBusy=NO`, sem rede e sem Keychain; ativar/desativar/refresh/logout são
  simulados localmente. Para o smoke: `EX_DEBUG_MOCK=1` (core) e
  `EX_DEBUG_SCREEN=login|home|account|account-bottom|home-bottom`,
  `EX_DEBUG_MODAL=injected|restored` (mostra o modal de sucesso só para
  screenshot, sem serviço) + `EX_DEBUG_STATIC_BG=1` (UI, ios-ui).
  Variáveis são lidas de `NSProcessInfo.environment` (com `simctl`:
  `SIMCTL_CHILD_EX_DEBUG_MOCK=1`, etc.).

## 5.2 Segurança v2 — AES-256-GCM, ECDH P-256, anti-replay, device binding e anti-crack

Implementação do contrato [`EXTERNAL-SECURITY-CONTRACT.md`](EXTERNAL-SECURITY-CONTRACT.md)
(**build 24 / versão 1.2.9**; o backend correspondente é a task-30; mínimo aceito continua build 2):

- **Primitivas** (`EXCrypto.swift` + `EXCrypto.h`, CryptoKit): ECDH P-256
  (`EXCryptoEphemeralKey`, chave pública x9.63 65 B começando `0x04`), HKDF-SHA256
  (`shared` + `client_nonce||server_nonce||salt` → `enc_key`/`mac_key`, infos
  `EXTERNAL-IOS|v2|enc` e `EXTERNAL-IOS|v2|mac`), AES-256-GCM (nonce 12 B, tag
  16 B, AAD explícito), HMAC-SHA256, SHA-256. A pública estática do servidor é
  **pinada** no app (`kid ex-k1`); não há fallback plaintext/v1 nem chave
  alternativa. A privada efêmera do app vive só na memória do login.
- **Login**: o app envia `client_pub` + `client_nonce` (16 B) + `ts`; valida o
  envelope (kid, `ts ±120 s`, `server_nonce`, `salt`, `nonce 12 B`, tag) com o
  AAD `EXR2|RESP|POST /api/external/login|<client_nonce_b64>|<resp_ts>|<resp_nonce_b64>`
  e deriva as chaves de sessão. Guarda **key + token + enc_key + mac_key +
  session_id** no Keychain (`AfterFirstUnlockThisDeviceOnly`); nada em
  UserDefaults/arquivo/log.
- **Requisições assinadas**: `Authorization`, `X-EX-TS`, `X-EX-NONCE` novo por
  request, `X-EX-SIG` (HMAC-SHA256 hex sobre
  `EXR2|REQ|METHOD|PATH_WITH_QUERY|TS|NONCE_B64|HEX_SHA256_BODY`), `X-EX-V:2`,
  `X-EX-BUILD:2`. Respostas só abrem com o AAD exato; `ts` fora de ±120 s e
  nonce de resposta repetido são rejeitados (cache dos últimos 64 nonces).
  Erros autenticados são mapeados por `code` (pt-BR); 401 = sessão expirada.
- **Device binding**: `device.id` é um UUID aleatório persistido no Keychain
  (sobrevive a logout, 401 e reinstalação enquanto o Keychain persistir); é
  enviado em todo login e **nunca** apagado pelo app. `device_mismatch` (403) →
  “Esta key já está vinculada a outro dispositivo. Solicite a desvinculação ao
  revendedor ou administrador.” (limpa a key para o usuário entrar com outra; o
  admin/reseller pode resetar o binding).
- **401 / re-login**: em `/me` (auto-login ou refresh) o app tenta **um**
  re-login automático com a key salva e o mesmo `device.id`; se falhar por
  rede, mantém a key e vai ao Login; se falhar por credencial fatal
  (`invalid_key`, `key_revoked`, `key_expired`, `device_mismatch`) limpa a key e
  vai ao Login com a mensagem específica. Erro de rede nunca apaga a key. Em
  401 durante ativar/desativar, só a sessão é limpa (key + device.id ficam).
  Logout limpa key+token+enc/mac/session_id e preserva o device.id.
- **Anti-crack** (`EXSecurityGuard`): debugger (`sysctl` `P_TRACED`),
  `DYLD_INSERT_LIBRARIES`/`FRIDA_GADGET`, portas Frida 27042/27043, paths
  clássicos de jailbreak/hook e `ptrace(PT_DENY_ATTACH)` no `+load`. Com o
  ambiente comprometido, login/refresh/ativar/desativar retornam
  `EXErrorCodeSecurityBlocked`; a mensagem ao usuário é genérica. Builds de
  simulador (`EXTERNAL_SIMULATOR=1`) ignoram os checks (salvo
  `EX_SECURITY_STRICT_SIM=1`) para o smoke; o IPA de device não tem bypass.
- **Anti-roubo de asset**: `/asset?format=raw` é decifrado em memória,
  verificado (`raw_size`, `raw_sha1` hex, magic UnityFS) e entregue ao
  `EXInjector`; não há cache de asset em disco (só o backup do arquivo original
  do jogo em `Documents/EXTERNALIOS/backup`).
- **Honestidade**: proteção client-side nunca é impossível de quebrar (sem App
  Attest/DeviceCheck); a fronteira real é o servidor (key por produto, device
  binding, sessão assinada, AEAD por sessão, revogação, janela de ts, nonce
  único). Rotação da chave estática ECDH exige novo app (sem forward secrecy).
- **Build**: `build.sh` compila `EXCrypto.swift` com CryptoKit (`swiftc`
  separado, módulo `EXCrypto`; sem header gerado), linka `-framework CryptoKit`,
  valida `EXCrypto.h/.swift`/`EXSecurityGuard.m`, copia `Design/UIIcons/*.png`
  → `$APP/UIIcons/` e exige Info.plist 1.0.4/build 5 (mínimo do backend: build 2). `scripts/build_simulator.sh`,
  `scripts/verify_external_ios.py` e `tests/test_external_ios_static.py` foram
  atualizados por infra/tester para o v2 (build 2, X-EX-*, EXCrypto.swift
  permitido) e, na 1.0.4, para incluir kernel/bad_query.

## 5.3 hotd0g no iOS 18.2.1 — carrier, identidade e onboarding (task-34)

No **iOS 18.2.1** o motor WQ Files só tem **hotd0g** (`worse_query` só existe
no iOS 26–27.3 beta 1). A partir da **1.0.4** o iOS 17–18.7.1 tem a rota
**kernel** (ver §5.4), que tem prioridade sobre hotd0g; o hotd0g continua
sendo a rota de fallback (e a única em 18.7.2+). O texto abaixo é o
comportamento de carrier/identidade/onboarding do hotd0g — que continua
valendo no fallback:

- **Carrier FileProvider**: no iOS 18 o hotd0g exige uma pasta em **“No Meu
  iPhone”** (ou iCloud Drive). O app pede para escolher/criar uma pasta (não
  precisa ser a do EXTERNAL IOS; evite a pasta do próprio app e iCloud quando
  o picker oferecer “Outros locais”). O bookmark é salvo por
  `wq_hotdog_set_carrier_url` e um prepareAccess completo é refeito.
- **Onboarding**: ao entrar em `NeedsCarrier`, a Home mostra o banner
  “Acesso necessário” + “Escolher pasta” e **abre um aviso com as instruções
  uma vez** (após `viewDidAppear`, sem modal/operação em andamento) com os
  botões “Escolher pasta”/“Agora não”. A **Conta** também tem o botão
  “Configurar acesso hotd0g” (ou “Trocar pasta do carrier hotd0g”) e o
  diagnóstico real. O picker é `UIDocumentPickerViewController` de pasta
  (`UTTypeFolder`, `asCopy:NO`), com uma nova tentativa se a view ainda não
  estiver na window.
- **Correções de causa raiz**:
  - **probe >2 s → NeedsCarrier falso**: o probe de carrier roda em background
    e levou 2,2 s no iOS 18.5 (e até ~8,8 s no simulador). `needsHotdogCarrier`
    agora, se o probe ainda não terminou após 2 s, chama
    `wq_hotdog_has_carrier()` **direto na workQueue** (nunca na main) antes de
    decidir; e, se o carrier aparecer depois, o `EXSession` re-tenta
    `prepareAccess` uma vez automaticamente.
  - **cache obsoleto após salvar a pasta**: o probe podia terminar antes do
    picker com `carrier=NO`; depois de salvar, o cache não era atualizado e
    `needsHotdogCarrier` continuava YES — o usuário escolhia a pasta e o app
    continuava em “Acesso necessário”. `setHotdogCarrierURL` agora chama
    `[EXDeviceInfo noteHotdogCarrierSaved]` (cache → carrier OK) e limpa
    `_cachedContainerPath`/`_cachedTargetPath`.
  - **falso positivo de carrier** (`wq_hotdog_has_carrier` retornava YES por
    qualquer arquivo em Mobile Documents): se a localização do container falhar
    com `wq_hotdog_status()` indicando “no FileProvider carrier”/“plain bookmark
    route is refused”, o erro vira `EXErrorCodeNeedsCarrier` (banner
    “Escolher pasta”), não `NoContainer`/“Tentar novamente”.
  - **tri-state**: enquanto o probe não termina, a Conta mostra “verificando
    carrier…” (não “carrier não configurado”) e `carrierRequired` não acusa
    falta antes da hora.
- **Identidade / 4097 (VoiceShortcuts XPC)**: o siriactionsd só atende app cujo
  `application-identifier` (ou signing identifier) aponte para o bundle
  instalado (`com.apple.mobile.MobileHouseArrest`). O **EXTERNAL-IOS-trollstore.tipa**
  tem `application-identifier = EXTERNAL000.com.apple.mobile.MobileHouseArrest`
  (o WQSiriClientBundleID tira o time e compara com o bundle) e agora também
  `com.apple.developer.siri` (necessário em iOS 16/17 pelo upstream; iOS 18
  não testado lá; inofensivo no 27). O **IPA padrão** (`entitlements.plist`)
  não tem application-identifier: AltStore/SideStore/Sideloadly assinam com
  `TEAMID.com.apple.mobile.MobileHouseArrest` (casa); **TrollStore com o IPA padrão**
  não tem app-id → 4097. Nesse caso use o `.tipa` no TrollStore ou re-assine
  mantendo `application-identifier = <TeamID>.com.apple.mobile.MobileHouseArrest`
  (alternativa: `WQ_ENTITLEMENTS=entitlements-hotd0g.plist`, com perfil
  Siri-enabled). `EXSecurityGuard`/anti-crack não interfere aqui.
- **Diagnóstico**: `EXDeviceInfo.hotdogDiagnosticText` (PT-BR, usado na Conta e
  nas mensagens de erro) mostra rota/iOS, carrier (OK/verificando/não
  configurado), `wq_hotdog_status()` real (traduzido quando conhecido), problema
  de identidade com **visto × instalado**, `wq_hotdog_service_refused()` e o
  resumo de assinatura (`application-identifier`/signing id × bundle instalado).
  Os logs `wq_log` registram `probe de dispositivo em background…`, abertura/
  retorno do picker, `carrier hotd0g salvo (pasta …); hasCarrier=… status=…
  identity=… assinatura=…`, `needsCarrier` com probeReady/carrierCached/status/
  identity/assinatura e falhas de container com o diagnóstico completo. Nada de
  segredos é logado (apenas nomes de pasta/IDs de assinatura).
- **Mensagens de erro**: incluem o passo a passo (“Abra Arquivos → No Meu
  iPhone e escolha ou crie uma pasta”), o diagnóstico e — em identidade/4097 —
  a orientação “use o EXTERNAL-IOS-trollstore.tipa no TrollStore ou re-assine
  mantendo o bundle/application-identifier”. O texto inglês do WQ (“WQ Files”,
  “WQFiles-trollstore.tipa”) é traduzido/substituído pelo app.
- **Checklist rápido iOS 18.2.1**: (1) instalar o `.tipa` no TrollStore (ou IPA
  re-assinado com app-id); (2) abrir o Free Fire uma vez; (3) no EXTERNAL IOS,
  tocar em “Escolher pasta”/“Configurar acesso hotd0g”; (4) Arquivos → No Meu
  iPhone → escolher/criar uma pasta (ex.: “hotd0g”); (5) aguardar “Acesso
  pronto”. Se aparecer identidade/4097, confira Conta → Compatibilidade
  (“assinatura … × instalado …”) e reinstale o `.tipa` ou re-assine; se o
  `status` disser “serviço Atalhos recusou/reiniciar”, reinicie o aparelho.

## 5.4 Kernel (iOS 17–18.7.1) + bad_query/MHA-C2 (iOS 26.0–26.6.1) — 1.0.4 / task-36

> **1.0.4 (build 5) — hotfix crítico do fechamento do app.** Na 1.0.3, ao tocar
> “Ativar acesso kernel” no iOS 18.2.1 o app ficava carregando e fechava.
> Causa: `kexploit_abort()` do 3105 chamava `exit()` quando `g_inExploitPhase`
> já era 0 (fase pós-exploit: `proc_self`/`sandbox_escape` usam
> `early_kread*`); qualquer falha ali encerrava o app. Correção: a cadeia
> inteira roda dentro de `kexploit_run_guarded()` (setjmp/longjmp), **`exit()`
> removido**; um abort pós-exploit retorna erro, mostra alerta e cai para
> hotd0g. **Tudo agora é 3105 / 3105-recente** — kernel, offsets,
> sandbox_escape, bad_query e MHA-C2. O bundle passou a
> `com.apple.mobile.MobileHouseArrest` (ver §5.5).

### Kernel — 3105 / 3105-recente (`kexploit/`, `EXKernelExploit.{h,m}`)

- **Matriz** (`kexploit/EXKernelPolicy.h`): iOS **17.0–17.7.x** e
  **18.0–18.7.1**; **A10 + iOS 17 recusado** (trava/reinicia); **18.7.2+**
  recusado (CVE-2025-43510 / CVE-2025-43520). Também exige `kern.osversion`
  plausível (18.2.1 = `22D68`). Simulador: indisponível. O `offsets.m` do 3105
  cobre 17.0–18.7 (inclusive o branch 18.1–18.3, que é o de 18.2.1).
- **Cadeia** (ordem do `KernelExploit.swift` do 3105): `kexploit_opa334()` →
  `proc_self()` → `sandbox_escape()` → `sandbox_access_is_active()`. **Sem
  `sandbox_probe_report`** (símbolo que não existe no 3105). Verdict **full**
  (rc 0 e `sandbox_access_is_active() == 1`), **limited** (rc 0, probe 0 — o
  3105 considera kernel R/W ativo em iOS < 26) ou **failed**. A cadeia toda
  roda em `kexploit_run_guarded()`; abort pós-exploit → `-failureCode` →
  failed + fallback hotd0g **sem fechar o app**. Em `limited`, o `EXInjector`
  tenta POSIX/metadata; se o container não ficar acessível,
  `noteFallbackWithDiagnostic:` marca failed e cai para hotd0g.
- **Sem MHA-C2 no kernel**: a rota kernel é POSIX/metadata após o escape (ou
  kernel R/W do 3105); o MHA-C2 é exclusivo do bad_query.
- **Segurança/UX**: nunca automático. Enquanto disponível e não ativo,
  `prepareAccess` devolve `EXAccessStateNeedsKernel`/`EXErrorCodeNeedsKernel`;
  a Home mostra “Acesso necessário” + **“Ativar acesso kernel”** → tela
  personalizada `EXAccessViewController` (§15.16 do `EXTERNAL-DESIGN.md`:
  intro → ativando → ativado / falha, sem alerta nativo/risco) →
  `-[EXSession activateKernelAccessWithCompletion:]`. **Uma tentativa por
  abertura**; falhou → `warningMessage` + fallback; reabrir para tentar de
  novo. Watchdog de 120 s: chama `noteFallbackWithDiagnostic` (Running →
  Failed), devolve `ready=NO` com timeout e cai para hotd0g. Sem carrier em
  kernel.
- **Diagnóstico persistente**: `Documents/EXTERNALIOS/kernel-debug.log` (append
  + `fsync` por linha) grava app/iOS/build/CPU (cpufamily/A10), política,
  guard, antes/depois de cada etapa, verdict/abort code e duração. A Conta
  mostra o diagnóstico + caminho do log e tem o botão **“Copiar diagnóstico”**
  (`EXKernelExploit diagnosticForCopy`); o arquivo fica em Arquivos →
  EXTERNAL IOS → EXTERNALIOS.
- **Diagnóstico 1.0.5 (trace completo do 3105)**: no mesmo diretório,
  `kernel-stdout.log` captura stdout/stderr do exploit (PCB/socket, “kaddr
  isn't valid”, “getsockopt failed”, backtrace). `kernel-debug.log` ganha
  `abort detail` (`what`, função, linha, endereço, errno), `proc_self trace`
  (`rwSocketPcb → rwSocket → thread → thread_ro → proc`) e os offsets usados
  (inclusive A12: `thread_t_tro` etc.). Enviar **os dois logs**.
- **Patch 3105** (`kexploit/kexploit_opa334.{h,m}`): `kexploit_run_guarded`,
  `kexploit_last_failure_code`, remoção do `exit()` (último recurso
  `pthread_exit` + watchdog), limite de 65.536 páginas no scan do kernel base.
  Hashes finais em `kexploit/PORT-NOTES.md`.
- **Limitação honesta**: sem iPhone aqui; a execução real (e um eventual
  panic/reinício do aparelho) só se valida em device; o log diz até onde a
  cadeia chegou.

### bad_query + MHA-C2 — 3105 / 3105-recente (`exploit/`, `EXBadQuery.{h,m}`, `EXMHA.{h,m}`)

- **Origem**: `bad_query.{c,h}` e `mcm_bridge.{h,m}` do **3105 / 3105-recente**
  (`ThreeOneOSFive/exploit`), GPL-3.0; hashes em `exploit/PROVENANCE.md`.
  `EXBadQuery`/`EXMHA` são bridges nossas.
- **Matriz**: **iOS 26.0–26.6.1** apenas (26.6.2+/26.7+ ficam com worse_query;
  26.7–27.2 e 27.3 beta 1 intactos).
- **MHA-C2**: `mcm_bridge` exige `CFBundleIdentifier =
  com.apple.mobile.MobileHouseArrest` (`mcm_bridge.m:289`) → é o bundle do IPA
  principal desde a 1.0.4. Na rota bad_query a descoberta/ativação é
  **primária por MHA-C2**: `MCMActivateContainerPath(2, "com.dts.freefireth",
  NO)` e, se o direto falhar, o candidate scan
  `MCMEnumerateIdentifiersForClass(2, 1024)` + `MCMActivateContainerPath`.
  Se MHA falhar → `EXBadQuery findGameContainerPath` (bad_query + POSIX +
  metadata) → WQ LaunchServices/lista.
- **bad_query**: `bad_query(path, true, NULL, false)` / `bad_query_release` /
  `bad_query_list` (fsgetpath, teto dinâmico) como no 3105. `EX_sync*` do
  `EXInjector`: kernel → POSIX; bad_query → grant + POSIX; com MHA ativo e
  grant recusado, usa POSIX direto (token do MCM); senão `wq_*`.
- **Sem unlock e sem carrier**; a Conta mostra `bad_query · iOS 26.x · ativo`
  e o diagnóstico do MHA-C2.
- **Fallback**: MHA-C2 falhou → bad_query + POSIX/metadata; tudo falhou →
  worse_query (se disponível) ou hotd0g, sem fechar o app.

## 5.5 Bundle `com.apple.mobile.MobileHouseArrest` + MHA-C2 — impactos (1.0.4)

O MHA-C2 exige o bundle `com.apple.mobile.MobileHouseArrest`; o IPA principal
e o `.tipa` passaram a usá-lo (`application-identifier =
EXTERNAL000.com.apple.mobile.MobileHouseArrest`). Display name/executável
continuam “EXTERNAL IOS”/`ExternalIOS`. O App Group
`group.com.proxyremote.externalios` continua nos 3 entitlements; o IPA padrão
continua sem `application-identifier`.

| Item | Efeito |
| --- | --- |
| Kernel 17–18.7.1 / bad_query 26.0–26.6.1 | **não usam App Group**; seguem funcionando. MHA-C2 só no bad_query. |
| worse_query 26.7–27.2 / 27.3 beta 1 | App Group **OK** no aparelho do usuário; o “não achou o container” da 1.0.8 era descoberta/identity no iOS 27 (LS/full-scan decline, `lstat` rígido, flags) — **corrigido em 1.0.9/10** (índice do ContainerManager, 5 flags, lstat não-fatal; ver §3.3). Bundle MHA + App Group mantidos (sem variante standard). **Ainda sem validação em iPhone 27 real.** |
| hotd0g (15/16, 18.7.2+, 27.3 beta 2+) | `WQSiriClientBundleID` casa (`com.apple.mobile.MobileHouseArrest`), mas o siriactionsd pode recusar bundle `com.apple.*`; fallback incerto. |
| Keychain / device.id | o access group padrão muda com o bundle → `device.id`/key/token antigos ficam inacessíveis. Key já vinculada pode dar `device_mismatch` (“Key já vinculada a outro dispositivo”): admin/revendedor deve usar **“Desvincular dispositivo”** e o usuário logar de novo. O service do Keychain não mudou. |
| Instalação | AltStore/SideStore/Sideloadly podem recusar App ID `com.apple.*`; o `.tipa` no TrollStore (app-id `EXTERNAL000.com.apple.mobile.MobileHouseArrest`) é o caminho recomendado. |
| Rollback | Reinstalar a 1.0.3 (bundle antigo) restaura a Keychain antiga; o kernel de 1.0.4 (com guard) é o recomendado. |

## 5.6 BYPASS — aba independente (BYPASS v2, 1.2.0 / task-49)

O **BYPASS** é um serviço **novo e separado** (mitmproxy + VPN IKEv2 próprios)
para **atrasar o horário do histórico de login** do Free Fire. **Não** usa o
Proxy Remote, `/api/external`, keys/licenças nem o domínio antigo. No app ele
aparece como a **terceira aba `BYPASS`** — ordem **Início · BYPASS · Conta**
(BYPASS = índice 1; ícone `clock`), em `EXMainTabController` +
`EXBypassViewController.{h,m}` + `EXBypassVPNManager.{h,m}`.

**Fluxo v2 (task-49 — substitui o fluxo antigo de instalar perfil VPN no
Safari):** um **único perfil de certificados** (`/bypass/roots`) + **Conectar**
que liga a VPN sozinho pelo **NEVPNManager**; quando conectada, o botão fica
**vermelho “Desconectar”**.

### O que a tela oferece

- **HORAS DE ATRASO**: stepper **1–48 h** (default 2), com **auto-save 450 ms**
  após a última alteração (`POST /bypass/hours`). Enquanto o serviço não está
  configurado, o valor fica **salvo localmente** (`EXBypassHoursLocal` em
  `NSUserDefaults`, não é segredo) e a tela diz “Salvo neste aparelho”.
- **Baixar certificado**: abre no **Safari** `{base}/bypass/roots`
  (`EXBypassRootsPath`) — **um único** `.mobileconfig` (`BYPASS Certificados`,
  ~9,9 KB) com as **2 CAs raiz**: **BYPASS MITM CA** + **BYPASS VPN CA**, sem
  identidade/senha. Instale o perfil e ative a confiança total das **duas** CAs
  em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.
  (`/bypass/ca` — MITM-only — e `/bypass/ca.crt` continuam como legado; o
  botão usa `/bypass/roots`.)
- **Conectar**: **não abre o Safari** — `EXBypassVPNManager` baixa
  `{base}/bypass/profile` **em memória** (`X-Bypass-Token`), extrai o PKCS#12
  (`PayloadContent` + `Password`) e o payload `com.apple.vpn.managed` (IKEv2),
  cria o `NEVPNProtocolIKEv2` e chama `loadFromPreferences` →
  `saveToPreferences` → `startVPNTunnelAndReturnError:`. **Sem OnDemand**:
  a VPN liga/desliga pelos botões.
- **Desconectar**: com a VPN **conectada**, o botão principal fica **vermelho
  “Desconectar”** (`EXActionButtonStyleDestructive`/`EXTheme danger`) e chama
  `stopVPNTunnel`; ao desconectar volta a “Conectar”.
- **Estado real da VPN**: mapeado de `NEVPNManager.connection.status` +
  `NEVPNStatusDidChangeNotification` — `Connectando…`/`Conectada`/
  `Desconectada`/`Desconectando…`/`Reconectando…` — independente do painel
  **SERVIÇO** (`EM PREPARAÇÃO`/`VERIFICANDO`/`ATIVO`/`INDISPONÍVEL`). Se
  `/bypass/status` falhar com a VPN ligada, o estado/botão vermelho continuam
  visíveis. O app **não** depende de `vpn_connected` do status (não existe).
- **Ajuda**: card próprio do tema (sem `UIAlertController`); erros de VPN
  (token, download, PKCS#12, entitlement/simulador, save/start) aparecem
  **inline**.

### Configuração e contrato do serviço

- **Base URL**: **origem** `https://proxyios.online` com paths `/bypass/*`
  (mesma VPS, **serviço/projeto novo e isolado do Proxy Remote**; sem
  `/api/external`, sem keys do app, sem `remotebypass.xyz` nem sslip).
  `Info.plist` (1.1.1/15+; atual **1.2.0/16**) já traz `EX_BypassBaseURL = https://proxyios.online`
  e `EX_BypassToken` (token novo só do BYPASS); a constante
  `EXBypassServiceBaseURL` no código-fonte continua `@""` (fallback “EM
  PREPARAÇÃO” se nenhum override vier). Precedência: env `EX_BYPASS_BASE_URL`
  > Info.plist `EX_BypassBaseURL` > constante. O join tolera uma base
  `…/bypass` sem duplicar o segmento. **Só HTTPS** (ATS padrão, sem exceção;
  http é rejeitado). Endpoints finais:
  `https://proxyios.online/bypass/{roots,ca,ca.crt,profile,hours,status}`.
- **Token novo do BYPASS** (não é key do Proxy Remote): `EX_BypassToken` no
  Info.plist / env `EX_BYPASS_TOKEN` / constante `EXBypassServiceToken`
  (vazia no repo). Nunca é logado/gravado em UserDefaults. `GET
  /bypass/status` diz `auth_required`; sem token e com `auth_required=true`,
  “Conectar” fica desabilitado e a tela mostra “Token do BYPASS ausente”.
- **`GET /bypass/roots`** (público): `.mobileconfig` com **2×
  `com.apple.security.root`** (`BYPASS MITM CA`, `BYPASS VPN CA`), sem PKCS#12
  nem senha (`filename="bypass-roots.mobileconfig"`). Verificado no ar:
  HTTP 200 (~9,9 KB).
- **`GET /bypass/profile`**: `.mobileconfig` único
  (`filename="bypass-vpn.mobileconfig"`) com CA VPN + CA MITM + identidade
  cliente **PKCS#12** (`com.apple.security.pkcs12`, `PayloadContent` +
  `Password`) + payload **`com.apple.vpn.managed`/IKEv2**
  (`RemoteAddress=proxyios.online`, `RemoteIdentifier=proxyios.online`,
  `LocalIdentifier=bypass-a3f5a553ebc9d79a.client`,
  `ServerCertificateIssuer=BYPASS VPN CA`,
  `ServerCertificateCommonName=proxyios.online`, AES-256/SHA2-256/DH14,
  lifetimes 480/60, EnablePFS=1, DPD High). Exige `X-Bypass-Token` (aceita
  também `?token=`/Bearer). É consumido **em memória** pelo app (não é mais
  aberto no Safari).
- **`GET /bypass/hours`** (público): `{"hours":2,"min":1,"max":48,
  "min_hours":1,"max_hours":48,"updated_at":...}`.
  **`POST /bypass/hours`**: JSON `{"hours":12}` + `X-Bypass-Token` (header;
  query também aceita) → 2xx `{"ok":true,"hours":12,"min":1,"max":48}`; fora
  da faixa → **400** `{"ok":false,"error":"..."}`. O app só marca “Salvo” em
  2xx; erro 400/401/403/5xx/timeout vira aviso inline, mantendo as horas
  anteriores.
- **`GET /bypass/status`** (público): `{"ok":true,"service":"bypass",
  "version":"1.0.0","hours":2,"min_hours":1,"max_hours":48,"vpn_ready":true,
  "ca_ready":true,"profile_ready":true,"auth_required":true}`. **Não** inclui
  `vpn_connected`/`cert_installed` (VPN é local via NEVPNManager).
  `ok != true`, `service != "bypass"`, timeout ou base vazia → “em
  preparação”/“indisponível”, nunca crash.

### NEVPNManager / build / entitlement (task-49)

- **`EXBypassVPNManager`**: `state` (`Unknown`, `Disconnected`, `Connecting`,
  `Connected`, `Disconnecting`, `Failed`, `Reasserting`, `Unavailable`),
  `statusText`, `isConnected`, `isBusy`, `lastError`/`lastErrorText`,
  `connectWithBaseURL:token:completion:`, `disconnectWithCompletion:`,
  `refreshState`; notificação `EXBypassVPNStateDidChangeNotification` (main
  thread); API no cabeçalho `EXBypassVPNManager.h`.
- **IKEv2**: `NEVPNProtocolIKEv2` com
  `authenticationMethod = NEVPNIKEAuthenticationMethodCertificate`,
  **`identityData = p12Data` + `identityDataPassword = password`** (decisão do
  lead: **não** usar `SecPKCS12Import`/Keychain/`identityReference`),
  `serverAddress`/`remoteIdentifier = proxyios.online`, `localIdentifier` do
  payload, `serverCertificateIssuerCommonName = BYPASS VPN CA`,
  `serverCertificateCommonName = proxyios.online`, AES256/SHA256/DH14
  (480/60 min), `enablePFS = YES`, `deadPeerDetectionRate = High`,
  `useExtendedAuthentication = NO`, `onDemandEnabled = NO`. O estado real vem
  de `connection.status` + `NEVPNStatusDidChangeNotification`; `Conectar` =
  `startVPNTunnelAndReturnError:`; `Desconectar` = `stopVPNTunnel`.
- **Build**: `-framework NetworkExtension` em `build.sh` **e**
  `scripts/build_simulator.sh`; **entitlement
  `com.apple.developer.networking.vpn.api = [allow-vpn]`** em
  `entitlements-trollstore.plist` (caminho de device suportado:
  **EXTERNAL-IOS-trollstore.tipa** no TrollStore). `entitlements.plist`
  (IPA padrão/AltStore/SideStore) e `entitlements-hotd0g.plist` (perfil Siri
  de terceiros, sem Personal VPN) ficam **sem** o entitlement — nesses casos o
  NEVPNManager retorna erro e o app mostra a mensagem inline (sem crash).
  **Simulador**: `NEVPNManager` não é utilizável → `state=Unavailable` e erro
  claro; compila e não crasha.
- Cliente HTTP do VC (horas/status) e o download do perfil no manager:
  `NSURLSession` ephemeral, timeouts curtos, `no-store`, sem cookies, só
  HTTPS, só `/bypass/*`; sem `/api/external`/Proxy Remote.

**Limites/segurança:** as CAs (VPN + MITM) são sensíveis — instale só no
aparelho do usuário; o perfil de VPN passa a ser criado pelo iOS via
NEVPNManager (não é mais um `.mobileconfig` de VPN instalado no Safari); remova
os perfis de certificado para desfazer; o jogo pode usar TLS pinning (não
afirmamos que o bypass de histórico funciona em todo build sem teste em
device); o BYPASS é independente do acesso às funções do app
(kernel/bad_query/worse_query/hotd0g continuam como antes). **Sem smoke/prints
e sem validação em device ainda**; versão **1.2.0/build 16**; `/bypass/roots`
já no ar (task-46/§24).

## 5.7 Gravação do assetindexer: write probe e diagnóstico real do erro (task-50 / 1.2.1)

**Campo 1.2.0/16 — iOS 26.7.1 (23H30), iPhone 11, rota worse_query:** o grant
funcionou (`last_grant … flags=[2:4{cache-begin-ok;f2 r=1 t=1 c=4 e=2}] hit=2
handle=4`), o backup do container ficou OK, mas o **apply** falhou em
`Não foi possível gravar o arquivo do jogo. Feche o Free Fire completamente e
tente novamente.` A causa provável é a limitação já conhecida: o `wq_grant`
só testa **leitura**, cacheia o candidato 2 (token read-only) e o `wq_write`
abre `O_RDWR` → `EPERM`; os helpers de write probe (`WQPathWriteProbe` /
`WQTokenSatisfies`) ainda não estavam integrados à seleção de token.

**Fix primário — WQAccess (task-50, ios26-3106, não editado por ios-core):**
`wq_grant_write(NSString *path)` (nova API em `WQAccess.h`; `wq_write` e
`wq_write*`/`wq_replace_file_from` mantêm a assinatura e passam a usá-la em
`wq_mutation_open` quando o open é de escrita). Se há handle cacheado, ele é
validado com `WQTokenSatisfies`/`WQPathWriteProbe`; token read-only é
descartado do cache (sem liberar antes da hora) e os candidatos são
percorridos com o probe de escrita; se nenhum passa, o handle de leitura é
restaurado e `wq_grant` normal continua para a leitura não quebrar. Rotas
17/18/hotd0g/27.3 beta 2+ seguem o caminho antigo. O resultado é registrado em
`wq_diag_set(@"last_write")` (anexado ao fim de `wq_worse_query_diagnostic()`)
e exposto por `wq_write_grant_diagnostic()`.

**Diagnóstico no app (task-50, ios-core):** o erro real do write deixou de
existir só no `wq_log`:

- **`EXInjector.lastWriteDiagnostic`** (encaminhado por
  **`EXSession.lastWriteDiagnostic`**) é preenchido em toda falha de escrita do
  apply/restore, com o formato
  `write: etapa=apply alvo=assetindexer rota=worse_query writeError=Operation
  not permitted (errno 1) resultado=alvo_intacto ...` (resultados:
  `alvo_intacto`, `restaurado`, `rollback_falhou`, `estado_anterior_mantido`),
  mais `rollbackError=` quando o rollback também falhou/ não confirmou o
  SHA-1. Quando houve walk de `wq_grant_write`, a linha também traz
  `writeGrant=<resumo de wq_write_grant_diagnostic()>` (flags tentadas com
  write probe, `writeErrno`, hit/handle, `readGrantRestored`/`readFallback`).
  Só o **nome do arquivo** (`assetindexer`) entra — nunca o UUID/caminho
  do container; o diagnóstico é limpo no início de cada apply/restore.
- O rodapé da **Conta** e o **“Copiar diagnóstico”** mostram essa linha
  (`lastWriteDiagnostic`); em iOS 26+ o `worse_query_diagnostic` também passa a
  trazer `last_write:` do WQAccess.
- As mensagens de erro de write/rollback/restore (Home/Conta/`lastError`)
  mantêm o texto base e anexam **`Detalhe: <writeError> (etapa=…; rota=…)`**
  (+ `Rollback: …` quando houver) — o usuário vê o errno real, sem caminho
  sensível. O `wq_log` original continua (`wq_write falhou em …: …`).

**Fallback secundário MHA-C2 em `EX_syncWritePath`:** depois de o `wq_write`
falhar, **somente** se `EXMHA.isSupported && !EXMHA.isActive` (e fora das
rotas kernel/bad_query, que saem antes), tenta `[EXMHA
resolveGameContainerPath]`; se o MHA-C2 ativar o container, faz a escrita
direta (`writeToFile:options:0`, mesmo inode, limite 256 MiB) e devolve
sucesso — a verificação SHA-1/tamanho do apply/restore continua obrigatória. O
erro original do `wq_write` **não é mascarado**: se o fallback falhar, o
`errorText` combina `wq_write` + fallback MHA-C2 (ou `MHA-C2 direto` +
`wq_write` se o MHA já estava ativo); a tentativa/resultado também vai para o
log e para o diagnóstico (`MHA-C2: …` no “Copiar diagnóstico”). Em
simulador/`EXMHA.isSupported=NO` o fallback nem é tentado.

**Limites:** o fix primário (token write-capable) depende do patch em
WQAccess/testes do ios26-3106; o fallback MHA-C2 só ajuda se o MCM ativar o
container (no campo iOS 26.7.1 o `MHA-C2` pode estar indisponível/recusado).
**Sem smoke/prints e sem validação em iPhone real ainda**; versão
**1.2.1/build 17**. Diagnóstico esperado no campo após
instalar: erro com `Detalhe: Operation not permitted (errno 1)` (se o write
probe ainda não resolver) e linha `write: … writeError=…` no “Copiar
diagnóstico”.

## 5.8 iOS 27.3 (24C69): hotd0g × identidade do signer, variante appid e picker (task-60 / 1.2.3)

**Caso do usuário (1.2.1/build 17; iOS 27.3 24C69, iPhone 11 A13):** kernel
indisponível (esperado), bad_query indisponível, `worse_query`
`supported_os=NO patched=YES available=NO` (patched no 27.3), **App Group OK**
(`group.dadbf5c0a2c88bc7.2`), **MHA-C2 path-only** resolveu o container, mas o
**hotd0g falha com `NSCocoaErrorDomain 4097`** (siriactionsd):
`application-identifier = dev.sagittarius3983.giraffe7620` × bundle instalado
`com.apple.mobile.MobileHouseArrest`. O `siriactionsd` identifica o cliente pelo
sufixo do app id (`WQSiriClientBundleID = sagittarius3983.giraffe7620`) e só
aceita um bundle instalado com esse ID. No **iOS 27.3** o único caminho é o
**hotd0g** (upstream 0.9.75+ funciona no 27.3 final; issue #96 fechada).

### Solução (duas opções)

1. **No Signulous, ativar “Match provisioning identifier”** e re-assinar (o
   app passa a ser instalado com o bundle/app id coerentes; se o iOS instalar
   como app novo, exporte os backups antes).
2. **Instalar a variante de build `EXTERNAL-IOS-1.2.4-appid-sagittarius.ipa`**
   (artifact `external-ios-appid-sagittarius-ipa-<run>` do CI; mesma
   assinatura ad-hoc do build padrão, mas com
   **`CFBundleIdentifier = sagittarius3983.giraffe7620`** — o
   `WQSiriClientBundleID` visto — e `entitlements-hotd0g.plist`: App Group +
   Siri, **sem** `application-identifier`). Ao re-assinar com o **mesmo
   signer**, o `application-identifier` continua
   `dev.sagittarius3983.giraffe7620` (sufixo `sagittarius3983.giraffe7620`),
   que agora **casa** com o bundle instalado → hotd0g aceito. O IPA/tipa
   padrão MHA **não mudam**.
3. Alternativa: usar um signer que mantenha o `application-identifier`
   coerente com o bundle instalado (ex.: o
   **`EXTERNAL-IOS-trollstore.tipa`** no TrollStore, em que app id e bundle
   são `com.apple.mobile.MobileHouseArrest`).

**Depois de instalar a variante (ou re-assinar com Match):**

- **Re-login obrigatório** e **o admin/revendedor deve usar “Desvincular
  dispositivo”** para a key (o bundle mudou → novo container/Documents e nova
  Keychain/`device.id`; a key antiga vinculada a outro dispositivo dá
  `device_mismatch`).
- **Carrier do hotd0g no iOS 27:** escolha uma pasta em **“No Meu iPhone”**
  pelo botão **“Configurar acesso hotd0g”** (Início/Conta). Em iOS 27.3 o
  **MHA-C2 não é usado** — o caminho é hotd0g + carrier.
- Se o aparelho mostrar **4097** ainda: confira “Copiar diagnóstico” —
  `assinatura confere (sagittarius3983.giraffe7620; application-identifier
  dev.sagittarius3983.giraffe7620)` — e se o carrier foi escolhido. O
  diagnóstico agora mostra explicitamente a ação quando o app id é
  Signulous-like.

### Diagnóstico de identidade (task-60)

- `WQSiriIDLooksLikeSignulous` foi ampliado: reconhece `app.<word><digits>.
  <word><digits>` (Signulous antigo), **`dev.<word><digits>.<word><digits>`**
  (caso `dev.sagittarius3983.giraffe7620`) e o sufixo **sem prefixo**
  `<word><digits>.<word><digits>` (ex.: `sagittarius3983.giraffe7620`).
- `EXSignatureSummary` (usado em `EXDeviceInfo.signatureSummary`, no rodapé
  `assinatura: … × instalado: …` e no “Copiar diagnóstico”) e
  `EXHotdogIdentityPTBR` mostram ação em **PT-BR**: **ativar “Match
  provisioning identifier” no Signulous** OU **usar a variante de build com
  bundle `<seen>`** (ex.: `sagittarius3983.giraffe7620` →
`EXTERNAL-IOS-1.2.4-appid-sagittarius.ipa`) / um signer que mantenha o
  `application-identifier`. O texto deixa de sugerir só o `.tipa` no
  TrollStore.

### Picker do carrier no iOS 27 — crash por import-copy (upstream #122)

Em iOS 27, alguns signers forçam a escolha de pasta a ser **import-copy**
(`asCopy`); o `UIDocumentPickerViewController
initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO` então lança
**`NSInternalInconsistencyException`** e o app fechava. `EXInjector
_presentCarrierPickerFromViewController` agora envolve criação+apresentação do
picker em **`@try/@catch`** (o catch específico de
`NSInternalInconsistencyException` e um catch genérico de `NSException`),
limpa o picker em andamento (`gEXCarrierPicker = nil`), registra no log
(`signer forçou import-copy (asCopy/folder import); upstream #122`) e devolve
`EXErrorCodeNeedsCarrier` com mensagem clara: o signer força import-copy e o
iOS 27 recusa escolher a pasta; use o `EXTERNAL-IOS-trollstore.tipa`/signer
coerente (no Signulous, Match provisioning identifier) ou escolha a pasta em
“No Meu iPhone”. O alerta existente (“Não foi possível configurar o acesso
[hotd0g]”) mostra o texto; **sem crash**.

### Workflow / versão

`.github/workflows/build-external-ios.yml` gera, **depois do build padrão** e
sem alterá-lo, a variante em `build/external-ios/EXTERNAL-IOS-1.2.4-appid-
sagittarius.ipa`: descompacta o IPA padrão, muda `CFBundleIdentifier` para
`sagittarius3983.giraffe7620` com `/usr/libexec/PlistBuddy`, re-assina ad-hoc
com `entitlements-hotd0g.plist`, verifica signing identifier/App Group/Siri/
ausência de `application-identifier`, re-zipa e faz upload como
`external-ios-appid-sagittarius-ipa-<run>`. **Versão 1.2.4 (build 20)** em
`Info.plist`, `build.sh`, `verify_external_ios.py`, `EXAPIClient.m` (`EXAPIBuild`)
e docs; **sem testes/smoke/prints nesta rodada** (ordem do lead — build/CI
fica com o lead).

## 5.9 Backup do assetindexer original + restore com nome/caminho original (task-72 / 1.2.4)

**Pedido do usuário (22/12/2026):** auditar o EXTERNAL IOS porque “não deve
estar criando o backup do arquivo assetindexer original do jogo e/ou
restaurando corretamente com o nome original — tudo original”.

### O que a auditoria achou (antes)

1. **Metadata sem nome original explícito:** `original.bin` + metadata guardava
   só `target_path`; não havia `original_filename`/`original_path`. O restore
   usava `local.targetPath`; se o jogo renomeasse/atualizasse o arquivo
   (`TargetMissing`) ou o conteúdo mudasse (`Divergent`), não havia garantia
   documentada de restaurar no **nome/caminho original**.
2. **`asset.filename` exato era obrigatório também quando desatualizado:** no
   apply, `_expectedTargetFilename = asset.filename` e
   `_syncBestCandidateInPrimaryDirectory` devolvia nil se esse nome não
   existisse; o scan era `strictExact` e filtrava os demais `assetindexer*`.
   Se o jogo **1.135.5** renomeasse o assetindexer (hash novo) enquanto os
   assets do servidor ainda apontassem para `assetindexer.dPZCm…~3D` (46.192 B),
   o apply falhava (`TargetNotFound`) sem nunca tentar o arquivo atual do
   avatar. Antes, `assetindexer*` podia ter sido escolhido só por prefixo/
   magic/score.
3. **Baseline genérico preso ao nome canônico fixo:** com `_expectedTargetFilename`
   nil, o primário procurava primeiro `EXCanonicalAssetIndexerFilename`; se
   houvesse um arquivo antigo com esse nome e um novo com hash diferente,
   podia snapshotar/atacar o antigo em vez do arquivo atual do jogo.
4. **Possível snapshot de arquivo já injetado:** quando `canReuse` era false
   (ex.: `NoBackup`/`Divergent`/`TargetMissing`) e o arquivo atual **já
   continha exatamente o asset** que seria aplicado (estado local perdido/
   trocado), o ramo fresh podia copiar esse arquivo como se fosse o “original”.
5. **Sem cobertura de teste** para nome canônico/task-51, `original_filename`/
   `original_path`, fallback de filename desatualizado ou restore com nome
   original.

### O que foi corrigido (1.2.4)

**Metadata schema 2 + restore no caminho/nome original (`EXInjector.m/.h`):**

- `EXMakeBaseMetadata` grava **`original_filename`**, **`original_path`** (e
  mantém `target_path`, `format`, sha/size, `backup_file: "original.bin"`,
  `schema: 2`). O nome no disco do backup continua `original.bin`; o nome
  original fica no metadata. Metadata schema 1 (sem os campos) continua
  válido: `EXMetaOriginalPath`/`EXMetaOriginalFilename` derivam de
  `target_path`; `EXMetadataIsValid` exige que `original_path.lastPathComponent
  == original_filename` (quando presentes).
- `EXLocalApplyState` expõe `originalPath`/`originalFilename`; `_syncLoadLocalState`
  carrega e usa o **caminho original** (não o filename do servidor) para o
  estado `Original/Applied/Divergent/TargetMissing` e para o restore.
- `_syncRestoreOriginalForAsset` usa `local.originalPath`/`local.originalFilename`
  (`targetPath = originalPath`), **aborta** se o leaf do caminho não conferir
  com `original_filename` (“não vou restaurar sobre outro arquivo”), e continua
  gravando os bytes originais com `EX_syncWritePath(targetPath, originalData…)`
  + read-back SHA-1/tamanho. `TargetMissing` e `Divergent` continuam
  retornando erro **sem write** (não fingem sucesso), agora com mensagem que
  cita o nome original e orienta “Ativar novamente” para criar um backup do
  arquivo atual. O log final inclui `nome original`.
- Metadata legado reutilizado no apply é **atualizado** com
  `original_path`/`original_filename` sem mudar a identidade (nunca inventa o
  nome a partir do `asset.filename`).
- “Copiar diagnóstico” (Conta) inclui `Backup original: <lastBaselineDiagnostic>`;
  `EXSession.lastBaselineDiagnostic` encaminha esse texto (com o nome do
  arquivo original).

**Resolução do alvo atual quando o filename do servidor está desatualizado:**

- **Prioridade:** se `asset.filename` do servidor existir no avatar, ele é
  escolhido exatamente como antes (apply e scan retornam o candidato EXATO;
  `EXExpectedAssetIndexerFilename` devolve só o nome do servidor; o nome
  canônico fixo deixou de ser “esperado”).
- **Fallback seguro no avatar:** se o nome exato do servidor **não** existir, a
  pasta principal (`Documents/contentcache/Compulsory/ios/gameassetbundles/avatar`)
  é vasculhada por candidatos **`assetindexer*`** (`EXIsAssetIndexerName` —
  nunca outro arquivo qualquer); entre eles ganha o **mtime mais novo**
  (`mtimeNs`, “arquivo atual do jogo”), desempatando por score/tamanho
  (`EXCandidateScore`). O scan do container também deixou de ser
  `strictExact`: se o nome do servidor não existir, ele considera
  `assetindexer*` (retornando o exato imediatamente se aparecer).
- `_syncLocateTargetInContainer` **não aborta mais** quando o nome escolhido
  difere do filename do servidor; loga `filename do servidor … ausente;
  fallback seguro escolheu o assetindexer atual … (nome original preservado)`
  e mantém o nome do arquivo do jogo. Só aceita `assetindexer*` (defensivo).
  **O arquivo nunca é renomeado** para o filename do servidor.
- **Backup/update:** o baseline (1º Ready) usa o `targetPath` resolvido (sem
  nome canônico fixo). Se o jogo atualizou/renomeou (`sameTarget` false,
  `TargetMissing`/`Divergent` sem backup corrompido), o backup antigo é
  arquivado em `backup/archive/…` e um **novo baseline** é criado com o
  `original_filename`/`original_path` novos. Backup válido do mesmo target
  continua reutilizado e nunca sobrescrito; `stateError`/corrompido não é
  sobrescrito.
- **Nunca snapshotar arquivo já injetado:** no ramo fresh do apply, se o
  arquivo atual já tem o SHA-1 do asset que será aplicado
  (`expectedShaHexForGuard`) **ou** o SHA aplicado anterior registrado no
  metadata (`local.appliedSha1Hex` — asset injetado por aplicação anterior,
  inclusive em caminho renomeado), e não há backup válido reutilizável, o
  apply **recusa** com `EXErrorCodeBackupFailed` (“já contém um asset injetado
  … não há um backup original válido para restaurar depois”) em vez de
  copiá-lo como original. `canReuse` continua exigindo backup revalidado
  (`original.bin` SHA-1/tamanho) e `state Original/Applied`.
  Também se recusa um backup reutilizado cujo SHA-1 seja **igual ao asset**
  que seria aplicado (“O backup ‘original’ atual é idêntico ao asset desta
  função…”) — baseline que na verdade snapshotou um arquivo injetado após
  perda de metadata; nada é alterado.
- **Limites:** se **os dois** arquivos (nome antigo do servidor e arquivo novo)
  existirem no avatar, a regra de prioridade escolhe o `asset.filename` exato
  do servidor (conforme pedido); o fallback por mtime só atua quando o nome
  exato está ausente. Se dois `assetindexer*` tiverem o mesmo mtime, o
  desempate é score/tamanho. Se o avatar não tiver nenhum `assetindexer*`, o
  scan do container ainda pode achar um `assetindexer*` (mesmo nome-padrão,
  nunca arquivo qualquer). O container backup continua sendo segurança e
  **não** é restaurado por padrão.

**Testes/verify/bump:** novo `tests/test_external_ios_backup_filename.py`
(metadata/legado, restore no nome original, prioridade do filename do
servidor + fallback por mtime, scan sem strictExact, guard de arquivo já
injetado, baseline/update/arquivamento, docs); `verify_external_ios.py` ganha
`check_backup_original_task72`; versão **1.2.4/build 20**, workflow gera
também `EXTERNAL-IOS-1.2.4-appid-sagittarius.ipa`. Sem teste em iPhone real;
o CI/build gera o IPA (o lead dispara). Para conferir no aparelho após
instalar: `Documentos → EXTERNALIOS → backup → metadata.json` deve mostrar
`"schema": 2`, `"original_filename": "<nome real do assetindexer>"`,
`"original_path": "<caminho original>"`; o apply/restore nos logs mostram
`nome original`; “Copiar diagnóstico” mostra a linha `Backup original:`.

## 5.10 Início — separador SOMENTE HS × HS + ANTENA, ícones de mira e navegação suave (task-73 / 1.2.4)

Pedido direto do usuário (26/12): separar as funções **sem antena** das **com
antena** por um “separador clicável” — **sem criar nova aba** —, trocar os ícones
e melhorar fonte/tipografia e a suavidade da navegação. **Revisão 2 (mesmo dia,
feedback direto do usuário)**: os ícones foram refeitos — **SOMENTE HS = mira
minimalista** e **HS + ANTENA = somente uma antena de transmissão (sem mira)** — e
**as descrições foram removidas dos cards** (o app mostra só nome + estado +
switch). Versão mantida: **1.2.4/build 20** (sem bump).

### Agrupamento (mesma aba Início)

- `EXGroupSegmentedControl` (em `EXHomeViewController.m`) é um segmento inline
  de 48 pt com dois botões acessíveis: **`SOMENTE HS`** (default) e
  **`HS + ANTENA`**; pílula branca desliza com mola (0,32 s; Reduce Motion →
  instantâneo). Não é `UITabBarItem` nem tela nova: `EXMainTabController` segue
  com exatamente 3 páginas (`home, bypass, account`).
- Grupo derivado **só do identifier da API**: `[identifier.lowercaseString
  hasSuffix:@"_antena"]` → HS + ANTENA; senão SOMENTE HS (nenhum id hard-coded
  no Início). `_functions` mantém a ordem do servidor; `_cards`/`_cardIDs`
  continuam com os 8 cards e `ex_syncCardsWithFunctions:` aplica
  active/busy/interactive a **todos** (o estado não se perde ao trocar o grupo).
- `ex_cardsForSelectedGroup` filtra; `ex_arrangeCardsForWidth:` monta **1
  coluna** no iPhone e **2 colunas** (`width >= 700`) no iPad só com o grupo
  visível; `_arrangedGroup` garante o re-layout ao trocar de grupo mesmo sem
  mudar o nº de colunas. Empty state: “Nenhuma função disponível em <GRUPO>.”
  quando o grupo escolhido tem 0 funções (o outro pode ter 4). Skeleton/loading
  e pull-to-refresh continuam.
- **Função ativa no outro grupo**: ponto de 6 pt no segmento que contém a ativa
  + `EXNoticeView` neutro “Função ativa em <GRUPO>” / “<NOME> está ativa. Toque
  para ver esse grupo.” com ação **“Ver grupo”** — troca o grupo e rola até o
  card ativo. Toggle retomado pelo kernel (`ex_resumeKernelToggleWithFunctionID`)
  chama `ex_ensureGroupForFunction:` antes de operar, então um card do grupo
  oculto nunca fica inacessível.

### Movimento (Reduce Motion respeitado em tudo)

- Troca de grupo: pílula desliza (mola 0,32 s), cards fazem fade-out curto
  (0,12 s), re-layout, e o novo grupo entra com fade + slide de 10 pt em
  cascata (0,30 s, delay 0,035 s por card) — `ex_animateVisibleCardsIn`.
- Se o usuário estava rolado fundo no grupo anterior, o scroll desliza para o
  início do separador (0,32 s ease-in-out) em vez de abrir no meio; se já está
  no topo, o offset é preservado (`ex_scrollToGroupStartAnimated:`). “Ver grupo”
  rola até o card ativo (`ex_scrollToActiveCardAnimated:`). O card em operação
  entra em vista com o mesmo glide (`ex_setScrollOffsetY:animated:`).
- Card: realce de toque com escala 0,985 e volta com mola (0,12 s / 0,28 s);
  o `EXSurfaceView` faz crossfade de 0,24 s ao mudar para ATIVA (ativa/desativa).
- Tudo checa `UIAccessibilityIsReduceMotionEnabled()` → sem animação quando
  ligado (estado final imediato). Haptics e anúncios de VoiceOver
  (`“SOMENTE HS: 4 funções”`, “VPN/…” ficam nas outras telas) mantidos.

### Tipografia

- Título “Escolha sua função”: 31 pt bold (Display, antes 30); dica “Feche o
  Free Fire antes de ativar.” 12,5 pt; eyebrow 11 pt.
- Segmentos: caixa alta 12,5 pt semibold, selecionado em tinta escura
  (`inverseText` ≈ #050505) sobre a pílula branca; não selecionado em
  `textSecondary` (α .68).
- Cards: nome **17,5 pt semibold** (era 17), **sem descrição** (revisão 2: o
  label `_descLabel` e o texto “Mira de …” foram removidos; `function.summary`
  continua vindo da API mas não é exibido), nome→estado 9 pt, topo do texto
  16 pt; nomes longos **quebram em 2 linhas** (`numberOfLines = 0`,
  `NSLineBreakByWordWrapping`, título com largura do stack) — nunca truncam
  (“HS PESCOÇO + ANTENA” etc.). Acessibilidade do card lê **nome + estado**
  (“HS ALTO. Disponível” / “HS ALTO. Ativa, injetada”), sem descrição.
  Badge/nota e contraste Preto/Branco mantidos; sem cores novas fora do
  `danger` do botão Desconectar (BYPASS).

### Ícones (task-73, revisão 2 — feedback do usuário)

`Design/Icons/` foi refeito duas vezes. Na **revisão 2** (o usuário achou os
ícones anteriores feios e pediu para tirar a mira das funções com antena):
- **SOMENTE HS = mira minimalista**: **um** anel fino (r 7.8) + **4** ticks
  cardeais (cruzam o anel) + ponto central (r 1.5) — sem anel duplo, sem 8 ticks.
  Mesmo ícone nas 4 funções.
- **HS + ANTENA = somente uma antena de transmissão (SEM mira)**: mastro/torre
  `12,20.2 → 12,7.4`, base tripé (`8.5/15.5,22.2` + travessa `9.3–14.7,20.8`),
  emissor `(12,6.4)` r 1.35 e **2 arcos de sinal de cada lado** (r 4.1 e 7.4,
  ±44° — ondas de rádio). Mesmo ícone nas 4 funções. **Não há mais mira nem
  glifo de cabeça/pescoço/peito/estrela.**
Atualizados os **24 PNGs** (64/128/192 px), os **8 SVGs**, `manifest.json` (v3:
`groups` com ícones `crosshair`/`antenna`, `group`, `glyph: "crosshair"|"antenna"`,
`antenna`), `preview.html` **sem descrições**, `Design/Mockups/function-icons-preview.png`
(fundo escuro, “MIRA & ANTENA”), `Design/Icons/README.md`, `make_function_icons.py`
(`CROSSHAIR` / `ANTENNA` / `_radio_arcs`; sem `CROSSHAIR_ANTENA`), `make_preview.py`
e `export_pngs.py` reexecutado.
No app o desenho é Core Graphics: `EXDrawCrosshairGlyph` (mira minimalista) e
**`EXDrawAntennaGlyph`** (só antena) escolhidos por `EXDrawFunctionGlyph`
(`_antena` → antena), glifo 28 pt no tile de 52 pt (`side * 0.54`).
`scripts/verify_external_ios.py` (`check_ui_task73`) e
`tests/test_external_ios_static.py` verificam assets, geometria, grupos,
ausência de descrição e movimento.

**Previews (fundo escuro)**: `Design/Mockups/function-icons-preview.png`
(folha dos 8 ícones — “MIRA & ANTENA”, 1400×900, **sem descrições**) e
`Design/Mockups/home-grupos-task73-preview.png` (3 quadros da Home: SOMENTE HS
default; HS + ANTENA; ativa no outro grupo com aviso “Ver grupo” — **cards sem
descrição**, só nome + estado + switch) — HTML/gerador em
`Design/preview/home-task73-preview.html` e
`Design/preview/make_home_task73_preview.py`.

### Revisão 2 — feedback direto do usuário (26/12, antes do build)

- **Cards sem descrição**: `EXFunctionCardView.m` não tem mais `_descLabel`,
  `EXCardDescriptionForFunction` nem `descriptionText`; o stack do texto é
  `[nome, estado]` (espaço 9 pt), o card ficou mais enxuto (≈84 pt com nome de
  1 linha; ≈103 pt com nome de 2 linhas). Acessibilidade = nome + estado.
  `function.summary` continua no modelo/API, apenas não é exibido.
- **Ícones**: `EXDrawCrosshairGlyph` (anel r 7.8 + 4 ticks + ponto r 1.5) e
  `EXDrawAntennaGlyph` (mastro/tripé + emissor + arcos ±44° r 4.1/7.4) — o grupo
  `_antena` **não** desenha mira. Preview e docs atualizados (`MIRA & ANTENA`).
- **Mantidos**: separador SOMENTE HS × HS + ANTENA (default SOMENTE HS), 1/2
  colunas, dot + “Ver grupo”, tipografia (nome 17,5, título 31, segmentos 12,5),
  animações/Reduce Motion, versão **1.2.4/build 20**.

### Fora do escopo / não tocado

`EXBypass*`, VPN/NEVPNManager, `EXInjector`, `EXSession`, backend/proxyremote,
rotas e versão (1.2.4/build 20). Sem Xcode/simulador local; build/CI e validação
em iPhone são do lead.

## 5.11 Anticrack extra + atestação de integridade ao servidor (task-75 / 1.2.4)

**Pedido do usuário (26/12/2026):** “melhorar o sistema anticrack, adicionar
proteções extra não só na IPA como no servidor também”. O servidor é a task-76
(`proxyremote/backend`); aqui está a parte da IPA. **Defense in depth:** as
checagens locais dificultam patch/injeção, mas a fronteira real continua sendo
o servidor (key/produto, device binding, sessão assinada, AEAD, revogação,
atestação de integridade). **Nada de bypass/VPN/UI/ícones/EXInjector foi
tocado; versão mantida 1.2.4/build 20.**

### O que foi adicionado

**1) Anti-injeção/anti-hook (`EXSecurityGuard`):**
- `_dyld_image_count`/`_dyld_get_image_name` enumeram as imagens carregadas no
  processo, divididas em **HARD** e **SOFT** (política do lead: usuário usa
  TrollStore e pode ter ambiente JB/tweaks com ElleKit/Substrate/Substitute/
  libhooker carregados em todos os processos — **não** podem bloquear):
  - **HARD (bloqueia):** imagens Frida/libfrida/gadget e cycript/cynject
    (instrumentação clara neste processo), via
    `+[EXSecurityGuard isHardInjectedImagePath:]` /
    `EXSecurityHardInjectedImages()` → `EXSecurityThreatInjectedLibrary`.
  - **SOFT (só atestação/score, nunca bloqueia sozinho):** Substrate,
    libsubstitute, libhooker, ElleKit, tweak inject/loader/support
    (`softTweakImageMarkers`); vão para o `app_integrity` como
    `soft_signals:["tweak_image"]` e `injected_images:[<basenames>]` (sem
    paths). O servidor/score decide; `guard` continua `"ok"`/`threat:"none"`.
  - `+isSuspiciousInjectedImagePath:` cobre hard+soft (diagnóstico/testes);
    **não** há bloqueio por path de app/sistema/TrollStore/loader legítimo; o
    executável principal é ignorado; marcadores são montados por split-string
    leve (“strings split”) para não aparecerem prontos num `strings` trivial.
- `DYLD_INSERT_LIBRARIES`/`FRIDA_GADGET` (já existiam) + **qualquer env
  `DYLD_*`/`FRIDA_*`**; portas Frida **27042/27043/27044**; paths JB clássicos
  já existentes (+ `/usr/lib/libcycript.dylib`/`libcynject.dylib`); debugger
  `P_TRACED` e `PT_DENY_ATTACH` continuam. **Não** foram adicionados paths
  hard novos para ElleKit/TweakInject/Substitute (ficam só como sinal soft de
  imagem). Simulador continua isento (`EXTERNAL_SIMULATOR`;
  `EX_SECURITY_STRICT_SIM=1` força).
- Novas ameaças: `EXSecurityThreatInjectedLibrary` (`injected_lib`),
  `EXSecurityThreatBundleMismatch` (`bundle_mismatch`),
  `EXSecurityThreatBuildMismatch` (`build_mismatch`); `threatIdentifier`
  mapeia para os nomes aceitos pelo servidor (`ptrace`, `dyld`, `frida_port`,
  `jailbreak_path`, `injected_lib`, `bundle_mismatch`, `build_mismatch`).

**2) Identidade/assinatura/versão (`EXSecurityGuard` + Info/SecTask):**
- **Allowlist de bundle** (hard): `com.apple.mobile.MobileHouseArrest` (IPA/
  `.tipa` padrão), `sagittarius3983.giraffe7620` (variante appid task-60) e
  `com.proxyremote.externalios` (standard/compat). Fora disso →
  `bundle_mismatch`. Executável esperado `ExternalIOS`.
- **Versão/build esperados** (hard): `CFBundleShortVersionString=1.2.4`,
  `CFBundleVersion=20` (constantes em `EXSecurityGuard.m`, conferidas pelo
  verify/testes contra Info.plist e `EXAPIBuild`). Info adulterada →
  `build_mismatch`; `EX_Bypass`/features não entram.
- **Assinatura é sinal SOFT (`identity_ok`)**: lê
  `application-identifier` via `SecTaskCopyValueForEntitlement` e o
  `SecTaskCopySigningIdentifier`; coerente quando o sufixo do app id (após o
  team id) == bundle, ou o signing id == bundle quando não há app id. Um
  re-sign legítimo (AltStore/SideStore/TrollStore/Signulous, wildcard de
  perfil, prefixo `dev.` do Signulous no IPA MHA) **não é bloqueado** pela
  guarda: só `identity_ok=false` na atestação (o servidor pode pontuar; o
  hotd0g continua com suas próprias regras — a variante appid é o caminho
  quando o app id tem outro sufixo).
- **`SecStaticCodeCheckValidity`/CDHash foram avaliados e NÃO são gate:**
  ad-hoc/TrollStore/Signulous alteram requisitos/CDHash legitimamente; usá-los
  como bloqueio geraria falso positivo. A integridade de identidade fica com
  allowlist bundle + versão/build + atestação ao servidor; CDHash não é
  enviado. Decisão registrada no contrato.
- **Keychain:** mantido `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` +
  `kSecAttrSynchronizable=NO` + `kSecUseDataProtectionKeychain=YES` (já era o
  caso). `WhenUnlockedThisDeviceOnly` foi avaliado e **não** trocado: quebraria
  auto-login/background antes do primeiro desbloqueio; `SecAccessControl`
  biométrico também quebraria o fluxo automático. Nenhum segredo novo em
  UserDefaults/log; buffers temporários de nonce/chaves seguem o
  gerenciamento ARC/EXCrypto existente (sem mudança insegura).

**3) Atestação `app_integrity` ao servidor (schema fechado com task-76):**
- **Login:** campo JSON top-level `app_integrity` no corpo de
  `POST /api/external/login` (ao lado de `product`/`device`); a resposta
  continua AEAD/ECDH. **Requisições autenticadas:** header
  **`X-EX-INTEGRITY: <base64 standard do JSON>`** em **todas** (`/me`,
  `/function`, `/asset`, `/logout`) — o header **não** entra no canonical/
  `X-EX-SIG`; `EXR2|REQ|…`/AAD/shapes **inalterados**. O servidor valida a
  atestação depois do HMAC/sessão.
- **Objeto (schema 1):** `{schema, guard:"ok"|"compromised", threat,
  build:"20", version:"1.2.4", bundle, signing_id, application_identifier,
  identity_ok, soft_signals, injected_images, device_id, os, os_build, model,
  machine, route, ts}`. `soft_signals` = `identity_mismatch` (se
  `identity_ok=false`), `tweak_image` (se libs soft carregadas), `hard_image`
  (só em reporte de compromise); `injected_images` = basenames (sem paths).
  `guard=compromised` quando `isCompromised`; `threat` = `threatIdentifier`
  (`none`/`ptrace`/`dyld`/`injected_lib`/`frida_port`/`jailbreak_path`/
  `bundle_mismatch`/`build_mismatch`); `ts` epoch atual (login = ts do login;
  requests = agora, ±120 s). Sem segredos (só metadata pública do app/device).
- **Validação server (task-76):** `guard!="ok"` ou `threat!="none"`; `build`
  inválido/≠ `device.app_build`/`X-EX-BUILD`; bundle fora da allowlist;
  `device_id` ≠ device.id/sessão; `ts` fora ±120 s; `schema`≠1 → **HTTP 403
  plaintext `{"v":2,"ok":false,"code":"integrity_failed","ts":…}`**, genérico,
  sem apagar a sessão; eventos em `external_security_events`. `os`/`model`/
  `os_build`/`version` divergentes só geram evento `device_info_changed`;
  `signing_id`/extras são aceitos (não rejeitados); o backend registra
  `identity_ok`, `soft_signals` e `injected_images` no `integrity_ok`/
  `integrity_report` e emite evento **`integrity_soft_signal`** (info) quando
  há sinal soft — base para score/monitoramento server-side; **não** bloqueiam
  por si (task-76; rejeição só para `guard`/`threat`/build/bundle/device/ts).
- **Compatibilidade:** clientes antigos (1.2.1/build≥2) sem o campo/header
  seguem aceitos (`integrity=absent`). `EXAPIBuild=20`/headers v2 inalterados;
  canonical/HMAC/AAD não mudaram. O header é enviado também no login
  (inofensivo; o body é a fonte).
- **Cliente:** `EXAPIClient` monta o payload com `EXSecurityGuard` +
  `EXDeviceInfo` (device_id/os/os_build/model/machine/route); adiciona
  `app_integrity` ao body do login e `X-EX-INTEGRITY` em `_plainRequestForPath`
  (logo, todas as requests). `integrity_failed` → `EXErrorCodeSecurityBlocked`
  **não-fatal** (“…não foi aceito pelo servidor…”, sem detalhe; key/sessão
  preservadas). `429 rate_limited` → `EXErrorCodeRateLimited` também não-fatal
  (backoff; **não** limpa Keychain/sessão). `401 unauthorized` (inclui idle
  timeout 24 h da task-76) segue o relogin automático existente com a key do
  Keychain.
- **Reporte de compromise (task-76 `POST /api/external/integrity`):** quando
  `EXSecurityGuard.isCompromised` bloqueia login/refresh/ativação/request,
  `EXAPIClient.reportIntegrityIfNeeded` envia **best-effort, 1×/processo/10
  min**, sem key/token/Authorization, `{v:2, app_integrity}` (mesmo objeto com
  `guard=compromised`), para o endpoint **público** de registro — que nunca
  libera/autoriza nada (rate limit por IP/device; 200/429/erro ignorados).
  Gate em `EXSession._securityBlockedErrorIfNeeded`, no login e nas requests
  assinadas; throttle local evita loops.

**Testes/verify:** novo `tests/test_external_ios_anticrack.py` (6 testes:
dyld/marcadores sem falso positivo, allowlist/build/signature soft, atestação
login+header/canonical, integrity_failed/429/reporte, Keychain avaliado,
docs/verify); `scripts/verify_external_ios.py` ganha `check_anticrack_task75`;
clang device rc=0 nos arquivos alterados. Sem teste em iPhone; deploy do
servidor é do lead/backend.

**Limites honestos:** a guarda local pode ser patchada (por isso a atestação e
o servidor são a fronteira); `identity_ok` é soft (servidor task-76 só registra,
não rejeita); libs de ambiente tweak/JB (Substrate/Substitute/libhooker/
ElleKit/tweak inject) são **soft** (`soft_signals`/`injected_images` →
`integrity_soft_signal` no servidor, sem bloqueio) para não derrubar
TrollStore/JB legítimo;
`SecStaticCodeCheckValidity`/CDHash não são prova; o endpoint de reporte
depende do deploy da task-76 (antes disso, o 404 é ignorado); não há proteção
contra um dispositivo/jailbreak que remova as checagens — defesa em
profundidade, não invulnerabilidade. Nada foi testado em device.

## 5.12 Toast compacto + fim da notificação duplicada no fluxo de acesso (task-74 / 1.2.4)

**Feedback direto do usuário (26/12):** ao ativar/“liberar o sistema”, a notificação
parecia aparecer duas vezes (aparece, some e reaparece rápido), era feia e grande.

### Causa raiz encontrada

- **Mesma confirmação em dobro no Início:** o evento “acesso pronto” era confirmado
  2× — o banner de acesso virava **“Acesso pronto”** (+ tag PRONTO) e, no completion
  de `ex_accessActionTapped` (carrier e `prepareAccess`), um toast com o **mesmo
  texto** “Acesso pronto” era disparado. No caminho kernel, o overlay “ACESSO
  ATIVADO” + o banner “Acesso pronto”/“Kernel ativo” são também duas superfícies do
  mesmo evento.
- **`EXTheme showToast:` não era idempotente:** a cada chamada fazia
  `[[view viewWithTag:EXToastViewTag] removeFromSuperview]` e criava outro toast com
  timer próprio — duas chamadas próximas (mesmo texto) → o primeiro pill some e o
  outro aparece = “aparece, some e reaparece rápido”; o timer antigo não tinha
  token/geração.
- **Posição errada:** o toast ficava em `safeArea.bottom − 14`, **atrás da tab bar
  flutuante** (58 pt + 10 pt) — e o pill escuro 22 pt / ~40 pt / 13,5 pt era grande
  e pouco elegante.
- **Conta:** o caminho do carrier mostrava “Acesso pronto” sem guarda contra
  completion repetido/toque duplo.

### Correções

- **`showToast` idempotente e compacto** (`EXTheme.h/.m`): **cápsula branca** de
  **32 pt**, raio **16**, texto **12,5 semibold**, ícone **contextual 12,5**
  (`checkmark` / `arrow.clockwise` / `doc.on.doc` / `exclamationmark.triangle.fill`),
  padding 13/6, sombra suave; **bottom = safeArea − 76** (8 pt acima da tab bar;
  nunca atrás/sobre ela); fade+slide 0,22 s, fade-out 0,18 s, visível 2,0 s; Reduce
  Motion → sem slide/pulso; `accessibilityLabel` = texto + anúncio.
  - **1 instância viva** reutilizada; `EXToastGeneration` (token): timer antigo vira
    no-op; **mesma mensagem em `EXToastDedupeWindow` (1,2 s)** → renova o timer
    **sem remover/recriar**; mensagem nova → troca texto/ícone na MESMA cápsula +
    pulso 1,035; nunca dois pills concorrentes.
  - Constantes públicas: `EXToastHeight=32`, `EXToastCornerRadius=16`,
    `EXToastFontSize=12.5`, `EXToastIconSize=12.5`, `EXToastBottomOffset=76`,
    `EXToastVisibleSeconds=2.0`, `EXToastDedupeWindow=1.2`,
    `EXToastFadeInDuration=0.22`, `EXToastFadeOutDuration=0.18`.
- **Início:** removido o toast duplicado “Acesso pronto” dos 2 completions de
  `ex_accessActionTapped`; o banner (`ex_applyAccessBannerKind:`) é a confirmação —
  ao **passar** a Ready dá um pulso 1,015→1,0 (0,16 s + mola 0,26 s; Reduce Motion
  respeitado) + `announce:@"Acesso pronto"`; `_lastAccessBannerKind` evita repetir
  no mesmo estado.
- **Conta:** `ex_showAccessReadyToastIfNeeded` (guarda `_lastAccessReadyToastAt`
  3 s) → no máximo **1 toast** “Acesso pronto” no caminho do carrier; o overlay
  `EXAccessViewController` (“ACESSO ATIVADO”/Continuar) segue único e inalterado.
- **Guardas de execução única (defesa em profundidade):**
  `ex_finishOperationSuccess:` ignora um finish duplicado (`if (!_operationInProgress) return;`);
  `ex_presentSuccessModalDeactivating:` não agenda outro modal quando o
  `EXSuccessModal` já está na tela; `EXAccessViewController` não reaplica
  success/failure se o completion repetir (`_stage` final) — o “ACESSO ATIVADO”/
  “INJETADO COM SUCESSO” não piscam duas vezes.
- **Preview:** `Design/Mockups/toast-task74-preview.png` (antes × depois, variações
  de ícone, regras) + `Design/preview/make_toast_task74_preview.py`.
- **Testes/verify:** `tests/test_external_ios_static.py` (`test_ui_task74_*`),
  `scripts/verify_external_ios.py` (`check_ui_task74`). Versão mantida **1.2.4/build 20**.

## 5.13 Acesso e função como NOTIFICAÇÃO + fim das telas duplicadas (task-77 / 1.2.7)

**Feedback direto do usuário (26/12 ~11:47):** “aquelas telas quando eu ativo o
acesso… melhorar o design da tela quando ativa o acesso kernel e outros etc e
quando uma função é ativa também”; depois: “essas telas estão bugadas: quando
clico, meio que elas aparecem duas vezes; e faça aquelas telas serem aparecidas
por notificação.”

### O que mudou

- **Novo componente central `EXNotificationBanner` (`.h/.m`)**: notificação
  **in-app no topo da janela** (sem scrim escuro, sem modal full-screen):
  cartão **366 pt** (iPad até 420) com raio **24**, borda 1 pt `.17`, gradiente
  `#1B1B1B → #0A0A0A` + sheen, sombra preta suave; margem topo **8 pt** do
  safe-area, **12 pt** laterais; ícone de status 40 pt (mira/antena da função
  quando é função), título **15,5 semibold**, mensagem **12,5 regular** (`.68`),
  chip opcional, barra de progresso 4 pt (ativando), hairline de countdown 2 pt
  (auto-dismiss) e botões compactos 44 pt (`EXActionButton`).
  - **Slide-in** do topo com mola (0,42 s, damping 0,82) / **slide-out** 0,24 s;
    **auto-dismiss 3,2 s** (sucesso/função) e **6,0 s** (falha do acesso);
    **tap** e **swipe para cima** dispensam (intro/ativando não: 2 botões e sem
    cancelar a tentativa); `UIAccessibilityIsReduceMotionEnabled` → sem mola,
    fade curto, sem countdown; `accessibilityLabel` + `UIAccessibilityAnnouncement`
    + `UIAccessibilityLayoutChangedNotification`.
  - **Uma única notificação visível por vez**: mesma assinatura (título+mensagem+
    glifo+chip+ações+progresso) → **renova** o timer sem remover/recriar;
    mesmo owner/próxima etapa → **morph in place** (crossfade do conteúdo +
    altura animada, sem repetir slide-in); outra notificação → **substitui in
    place** e avisa o owner anterior (`Replaced`); timers antigos são no-op
    (`_token`/`_autoToken`); `blockingTouches` só na intro/ativando/falha
    (transparente, sem scrim) — sucesso/função deixam a tela interativa.
- **`EXAccessViewController` virou owner de notificação** (mesmos 4 estágios,
  mesma copy, `onFinish`, guardas e chamada única a
  `activateKernelAccessWithCompletion`):
  - **intro**: `LIBERAR ACESSO` + `Ativar acesso` / `Agora não` no cartão;
    bloqueia toques atrás (sem escuro); swipe = cancelar.
  - **ativando**: spinner + barra de progresso; sem botões; não cancela.
  - **sucesso**: selo branco + check, auto-dismiss 3,2 s, tap/swipe.
  - **falha**: selo de aviso, chip **`ROTA ALTERNATIVA`**, botão **`Continuar`**
    (outline), auto 6,0 s, tap/swipe.
  - **`suppressSuccessNotification`** (novo, `EXAccessViewController.h`):
    quando há **toggle pendente** (Home liga em
    `ex_presentKernelAccessFlowWithPendingToggle:`), o sucesso do acesso **não**
    vira notificação — só a confirmação final da função (`INJETADO COM SUCESSO`)
    aparece. Sem pendente, só `ACESSO ATIVADO`. **Nunca duas telas/notificações
    para o mesmo clique.**
- **`EXSuccessModal` virou notificação** (API pública igual: `initWithKind:
  functionName:`, `onClose`, `presentFromViewController:`,
  `dismissModalAnimated:completion:`): tile **mira/antena** + selo check (injeção)
  ou badge restore (desativação), `INJETADO COM SUCESSO` /
  `DESATIVADO COM SUCESSO` (renderizados em 1 linha na notificação), body com o
  nome da função / restauração, chip **`ORIGINAL RESTAURADO`** só no restore;
  **sem FECHAR obrigatório**, sem X, sem scrim, sem `presentViewController:`;
  auto-dismiss 3,2 s + tap/swipe.
- **Apresentação única (central presenter)**: `EXHomeViewController`
  `ex_presentSuccessModalDeactivating:` não faz mais polling/retry por
  `presentedViewController` — entrega ao presenter; `ex_finishOperationSuccess:`
  continua ignorando finish duplicado; `EXAccessViewController` ignora
  success/failure fora de ordem; o presenter reusa/substitui sem empilhar.
- **Bump 1.2.7/build 22**: `Info.plist`, `build.sh`, `EXAPIClient` (`EXAPIBuild=@"21"`),
  `EXSecurityGuard` (`expectedAppVersion/Build` 1.2.7/22), fallbacks em
  `EXDeviceInfo`/`EXAccountViewController`, workflow (artefato
  **`EXTERNAL-IOS-1.2.7-appid-sagittarius.ipa`**; `runner_label`/macos-26/
  concurrency preservados), verify/testes/docs.
- **Previews**: 6 mockups novos `Design/Mockups/ex-access-*-notif-iphone.png` +
  `ex-modal-*-notif-iphone.png` e a prancha **`task77-access-modais-antes-depois.png`**
  (antes 1.2.4 × depois 1.2.7), gerados por
  `Design/preview/make_task77_preview.py`. Docs: `EXTERNAL-DESIGN.md` §15.16
  (superseded) e §15.22.
- **Testes/verify**: `tests/test_external_ios_static.py` (task-77: notificação,
  presenter único, supressão), kernel/baseline atualizados (sem X/cartão modal),
  runtime (version 1.2.7/22 + sem FECHAR), `check_task77` no
  `scripts/verify_external_ios.py`. **Sem tocar** BYPASS/VPN, `EXInjector`,
  backend, task-73 (separador/ícones) e task-74 (toast).

## 5.14 Redesign das abas BYPASS e CONTA — hero, presets, cartões, ícones e botões (task-78)

**Feedback direto do usuário (26/12 ~21:45):** “melhorar a tela bypass e conta — melhorar o design, ícones, botões etc.” A
1.2.7/build 22 já estava entregue; **a task-78 não faz bump** (o lead fará 1.2.7/build 22 junto com task-79/80).

### BYPASS — `EXBypassViewController.m`
- **Hero `EXBypassStatusView`** (`EXSurfaceStyleHero`, 26 pt, gradiente mais claro + sheen + glow; tile 58 pt):
  - estados reais da VPN: tile **power** (desconectada/ocupado), **spinner** (conectando), **tile branco + shield-check**
    (conectada); kicker `VPN DO BYPASS`, título 22 pt, detalhe 12,5 pt, badge (`DESCONECTADA` / `CONECTANDO` /
    `CONECTADA` / `DESCONECTANDO`) e marca d’água discreta (power/shield, α .05);
  - **SERVIÇO** virou uma linha compacta dentro do hero (ícone `wifi` + `SERVIÇO` + badge + descrição) — readiness do
    `/bypass/status`, independente da VPN; os 4 textos/estados e `_certificateButton.enabled` foram preservados;
  - **CTA principal** `_connectButton` imediatamente abaixo do hero: 54 pt, `Conectar` (primary) / `Desconectar`
    (destructive vermelho) / `Conectando…`/`Desconectando…` (loading) — mesmos estados, guardas e chamadas ao
    `EXBypassVPNManager` (`connectWithBaseURL:token:` / `disconnectWithCompletion:`); o aviso de erro inline
    (`EXNoticeView`) continua logo abaixo.
- **HORAS DE ATRASO**: valor 42 pt mono, stepper 46 pt (`minus`/`plus`), **presets 2 h · 6 h · 12 h · 24 h · 48 h**
  (`EXActionButton` compacto 44 pt; selecionado = branco; chama `ex_setSelectedHours:announce:YES`), rodapé
  `Entre 1 e 48 horas · padrão 2 h` + estado (`✓ Salvo` / `Salvando…` / `Salvo neste aparelho` /
  `Não foi possível salvar`) e aviso inline. Auto-save 450 ms, faixa 1–48, fallback local e “Salvar” removido
  continuam intactos.
- **COMO ATIVAR**: 2 passos limpos em cartão próprio — número em tile 28 pt, título 15,5, sub 12,5, notas 11,5;
  passo 1 = **Baixar certificado** (`EXActionButtonStyleSecondary`, 52 pt, `checkmark.shield`) com as notas de confiança
  total; passo 2 = **Conectar VPN** com atalho secundário **`Conectar VPN`** (outline 52 pt) que **espelha o CTA do
  hero** (`_howConnectButton`, oculto quando conectado/ocupado/indisponível) — sem segundo listener: ambos chamam
  `ex_connectTapped`. Divisor + `2 PASSOS` preservados.
- **Ajuda** agora é pílula outline 44 pt (`info.circle`) + nota de confiança + micro-rodapé `EXTERNAL IOS · BYPASS`.
  O cartão `EXBypassHelpViewController` (“COMO ATIVAR O BYPASS”, 3 passos, `Entendi`) foi mantido.
- **Cabeçalhos**: ícone em tile 30 pt + rótulo mono 10/1,6 (substitui o eyebrow com régua); página com eyebrow +
  display 31 pt + lead 13,5 pt, alinhada ao Início (task-73).

### CONTA — `EXAccountViewController.m`
- **Licença (hero)** em `EXSurfaceStyleHero`: ícone `key` + `LICENÇA` + badge `ATIVA`; key 20 pt mono + botão
  **`Copiar`** (pílula branca 44 pt, `doc.on.doc`, `accessibilityLabel=@"Copiar key"`; tocar na key também copia);
  dica; `6 dias restantes` (30 pt) + plano; `VÁLIDA ATÉ`/data/hora; barra de progresso **6 pt**; meta
  `Ativada em … · …` + `97% restante`. Todos os labels/cálculos de `ex_applyLicense:` preservados.
- **FUNÇÃO ATIVA**: tile do glifo novo **mira/antena** 52 pt (`EXFunctionIconTileView`), nome 18 pt, sub 11,5,
  botão **`Trocar`**/`Escolher` 44 pt; estado vazio com tile tracejado + `+`; copy `Ativa · …`, `Injetada`,
  `Trocar` mantidos.
- **DISPOSITIVO**: 2×2 **tiles inset** (30 pt radius 14): `MODELO`, `IDENTIFICADOR`, `IOS` + build, `APLICATIVO` +
  build — todos os valores de `EXDeviceInfo` preservados.
- **COMPATIBILIDADE**: ícone-orb 42 pt + título/sub + badge + CTA `Configurar acesso hotd0g`/`Ativar acesso kernel` +
  linhas Rota de acesso, iOS mínimo, Jogo, Alvo, **Servidor** — mesmos estados (`COMPATÍVEL`, `KERNEL ATIVO/INATIVO`,
  `VERIFICANDO` com spinner, `PENDENTE`, `bad_query`, etc.) e `ex_updateCarrierButtonWithSession:device:`.
- **DIAGNÓSTICO** (novo cartão): caixa inset mono 9,5 com `_compatFootLabel` (worse_query/kernel/hotd0g/bad_query/
  backup do container/write/baseline/Produto) + botão **`Copiar diagnóstico`** (`_copyDiagnosticButton`) — mesmo
  texto e mesmo `ex_copyDiagnosticTapped` (nada removido; só saiu da Compatibilidade).
- **Sair**: botão glass 52 pt (`EXActionButtonStyleSecondary`, ícone `power`), `accessibilityLabel=@"Sair da conta"`;
  confirmação `Sair da conta?` e `logoutWithCompletion` intactos. Rodapé discreto (versão/build + Keychain).
- **Loading/warning**: faixa inline `EXNoticeView` **`Atualizando dados…`** (spinner) enquanto o `/me` roda
  (`_syncNotice` / `ex_updateSyncNotice`), botão de refresh com loading, `_warningNotice` existente + CTA de acesso
  no card de compatibilidade. Erros de refresh/logout/carrier continuam nos alertas existentes.
- **iPad (>= 700 pt)**: 2 colunas — esquerda `Licença` (hero) + `Compatibilidade`; direita `Função ativa` +
  `Dispositivo` + `Diagnóstico`; `Sair` e rodapé em largura total. iPhone: 1 coluna na ordem
  Licença → Função ativa → Dispositivo → Compatibilidade → Diagnóstico → Sair → rodapé.

### Tema, ícones e botões
- Novo token **`EXSurfaceStyleHero`** no `EXTheme` (raio 26, gradiente `#1D1D1D → #0A0A0A`, borda .20, sheen,
  glow suave, `EXSurfaceStyleCard` mantido para os demais cartões).
- Ícones SF todos da allowlist iOS 15 (`key`, `key.fill`, `sparkles`, `iphone`, `checkmark.shield.fill`,
  `info.circle(.fill)`, `wifi`, `clock`, `power`, `folder`, `doc.on.doc`, `minus`, `plus`, `chevron.right`,
  `lock.fill`, `xmark`, `arrow.clockwise`); glifo de função = mira/antena desenhado (task-73). Sem símbolo novo
  fora da allowlist.
- Botões: `EXActionButton` primary/secondary/outline/quiet/destructive/compact; 54 pt no CTA do hero, 52 pt nos
  passos/Sair, 44 pt em compactos; loading/haptic/disabled já do tema; novas pílulas de preset e “Copiar”.
- Movimento/Feedback: Reduce Motion respeitado (âncoras `UIAccessibilityIsReduceMotionEnabled` preservadas nos
  fluxos existentes), `UIAccessibilityTraitHeader`/announcements, hit targets >= 44 pt, Dynamic Type via EXLabel
  (hotfix plain text). Sem blur/scrim novo; paleta só preto/branco/cinza + vermelho `danger` no `Desconectar`.

### Previews (antes × depois) e docs
- Novos mockups 780×1690 em `Design/Mockups/`: `ex-bypass-{desconectada,conectada,conectando,preparo,indisponivel,erro}-task78-iphone.png`,
  `ex-conta-{,aviso-,atualizando-}task78-iphone.png`; iPad `ex-bypass-task78-ipad.png` / `ex-conta-task78-ipad.png`.
- Pranchas: **`task78-bypass-antes-depois.png`** (1440×1707, 6 colunas depois: 5 estados antigos + base para o erro),
  **`task78-conta-antes-depois.png`** (1440×1559, antes × depois normal), **`task78-conta-estados.png`**
  (1440×1696, aviso + atualizando), **`task78-ipad-antes-depois.png`** (1440×1241).
- Gerador/HTML: `Design/preview/make_task78_preview.py` (+ `task78-*.html`). Antigos mockups preservados como “antes”.
- Docs: `EXTERNAL-DESIGN.md` §15.23; este §5.14; `BUILD-EXTERNAL.md` task-78.

### Testes / verify
- `tests/test_external_ios_static.py`: novos testes task-78 (tema hero, hero/tabs, presets/atalho, Conta em
  cartões/diagnóstico/2 colunas, previews + gerador, sem remover dados/ações) e runtime alinhado a 1.2.7/22.
- `scripts/verify_external_ios.py`: **`check_task78`** (chamado após `check_task77`).
- Sem bump de versão: `Info.plist`/`EXAPIBuild`/`EXSecurityGuard` permanecem 1.2.7/22; 1.2.7/22 fica com o lead.
- Fora do escopo: backend/bypass API/NEVPN server/EXSession/EXInjector/anticrack; task-73/74/75/77 preservadas.

## 5.15 Anticrack contra o crack @IOSIPACrack — `session_cert` ECDSA, `activation_ticket` e bloqueio duro de injeção/TrollFools (task-79 / 1.2.7)

**Pedido do usuário (26/12/2026 ~21:45):** o cracker entregou uma IPA crackeada
(`External - @IOSIPACrack.ipa`, base 1.2.2/18 + TrollFools) removendo o login; o
usuário pediu “melhorar significativamente o anticrack servidor, IPA, etc.”.
Análise em `crack-analysis/IOSIPACRACK-ANALYSIS.md` (+ anexo task-79). Servidor
= task-80 / contrato **§11**; esta é a parte da IPA, contrato **§12**.
**Sem bump neste working tree** (Info/`EXAPIBuild` seguem 1.2.7/22; o lead fará
**1.2.7/build 22**; o gate de cert só ativa com `CFBundleVersion >= 22`).
**Não tocados:** BYPASS/Conta/UI (task-78), backend, deploy.

### O que o crack fazia e o que agora o barra

O `IOSIPACrack.dylib` (CydiaSubstrate/MSHookMessageEx) hookava
`EXSecurityGuard` (isCompromised→NO), `EXSession` (isAuthenticated→YES,
security block→nil, logout/expiry no-op, login/restore/`_applyPayload` com
payload forjado de 8 funções + token `FORGED_…` + key `XXXX-****-****-XXXX`) e
`EXHomeViewController viewDidLoad`; o binário principal ganhou
`LC_LOAD_WEAK_DYLIB @rpath/IOSIPACrack.dylib` + `LC_RPATH @executable_path/
Frameworks`, + `Frameworks/IOSIPACrack.dylib`, `Frameworks/CydiaSubstrate.
framework`, `.troll-fools` e `ExternalIOS.troll-fools.bak`; Info ganhou
`SBAppUsesLocalNotifications`.

1. **`session_cert` ECDSA P-256/SHA-256 (`EXSessionCertificate`)** — o servidor
   assina com a mesma chave P-256 pinada do ECDH; o app verifica assinatura
   **DER/base64url** com `SecKeyVerifySignature` + claims `v=1|sid|kid=ex-k1|
   did|ths=sha256(token)|fn|act|iat|exp|bld` contra token/sessão/device/build/
   `fn`. `EXSession._applyPayload:token:` valida **antes de aplicar**; sem cert
   válido (build≥22) → `EXErrorCodeSessionCertificate` → limpa sessão (mantém
   key) → Login. O **gate real** é C, não `isAuthenticated`: `EXRootController`
   só mostra MainTab se `EXRootSessionGateIsOpen()` (gate C +
   `EXSecurityHardTamperDetected()` + isAuthenticated); `viewDidLoad`,
   `ex_sessionDidChange:`, foreground e `ex_showMainAnimated:` passam por ele.
   `EXAPIClient` exige o gate C nas requests assinadas (exceto `/me`, que é o
   bootstrap/renovação) e `EXInjector` repete gate + ticket; para **sessões
   build≥22** o header **`X-EX-SESSION-CERT`** (base64 standard JSON) é
   **obrigatório em toda rota autenticada exceto `GET /me` e `POST /logout`**
   (F-V9-1); o app envia enquanto `exp > now` (margem 0; servidor aceita +30 s
   skew), e em **ativação/desativação** renova proativamente via `/me` se
   faltar ≤60 s (foreground também renova via `/me`). `/me` nunca leva cert
   (renovação); cert expirado/inválido → 403 `session_cert_invalid`.
2. **`fn` assinado cobre as 8 funções + assets reais:** SHA-256 das linhas
   `id|raw_sha1|raw_size|gzip_sha1|gzip_size|filename|game_version` ordenadas
   por id ASCII, com **`raw_sha1`/`gzip_sha1` em Base64 exatamente como no
   payload** (`asset=null` → `id||||||`), + `#act=<ativo ou ->`. Payload
   forjado (UUIDs/hashes fake) não reproduz o `fn` do servidor.
3. **`activation_ticket` one-use** (build≥22): `POST /function` sucesso com
   função ativa devolve ticket assinado `v=1|jti(32hex)|sid|kid|did|ths|fid|
   ash(sha1 hex do RAW)|asz|iat|exp|bld`; o app valida antes de ativar e envia
   `X-EX-TICKET` (base64 standard JSON) **só** no `/asset`; o servidor exige e
   consome one-use. Reconcile/restore que precisa reaplicar asset re-POSTa
   `/function` para o mesmo id (novo cert+ticket). Replay/expiração/asset
   errado → 403 `activation_ticket_invalid`.
4. **Bloqueio duro de injeção/TrollFools/repack** — probe C independente em
   `EXSecurityGuard` (`+load` + `__attribute__((constructor))` + reconsultado
   por guard/sessão/API/root/injector): imagem dyld carregada de dentro do app
   bundle (`Frameworks/IOSIPACrack.dylib`, `CydiaSubstrate` do bundle),
   `Frameworks/`, `.troll-fools`, `*.bak`, nomes `IOSIPACrack`/`TrollFools`/
   `CydiaSubstrate` no bundle, e parser Mach-O que rejeita `LC_RPATH
   @executable_path/Frameworks` e `LC_LOAD_WEAK_DYLIB @rpath/IOSIPACrack.dylib`
   (allowlist oficial: dylibs `/System/Library/*`/`/usr/lib/*`, rpaths
   `/usr/lib/*`/`/System/Library/*`; oficial só tem `/usr/lib/swift`) →
   `threat=repackaged`, bloqueio + reporte. `SBAppUsesLocalNotifications`
   (chave do crack, ausente do Info oficial) também é marca. **Libs globais de
   JB (Substrate/Substitute/libhooker/ElleKit/tweak inject) continuam SOFT**
   (`soft_signals`/`injected_images` → `integrity_soft_signal`), para não
   derrubar TrollStore/JB legítimo; `MSHookMessageEx`/`MSHookFunction` = sinal
   soft `hook_provider`. **Marcas** `FORGED_`/`XXXX-****-****-XXXX` em
   payload/token/sessão são rejeitadas independentemente do cert.
5. **Keychain/erros/compat:** `session-cert` salvo junto à sessão
   (`AfterFirstUnlockThisDeviceOnly`, Sync NO, DataProtection) e limpo em
   logout/401/cert inválido; `session_cert_invalid`/`forged_token` →
   `EXErrorCodeSessionCertificate` (não-fatal p/ key; limpa sessão);
   `activation_ticket_invalid` → genérico. Build≤21 legado sem cert/ticket
   (`EXSessionCertificateRequiredBuild = "22"`); simulador `EX_DEBUG_MOCK=1`
   isento; clientes antigos seguem aceitos no servidor até `min_build` 22.
   **Upgrade 1.2.6/21 → 1.2.7/22:** sessão antiga no Keychain pode receber 403
   `integrity_failed` no `/me` (X-EX-BUILD 22 ≠ app_build 21 da sessão); o app
   limpa a sessão antiga e faz **um relogin automático com a key salva** (novo
   cert), sem loop; se for bloqueio real, o login falha uma vez.
   **F-V9-1 (servidor):** o regime v9 é decidido pelo `app_build` da **sessão**;
   `X-EX-BUILD` tem de igualar o `app_build` da sessão em toda request (todos
   os builds), senão 403 `integrity_failed` — por isso **Info.plist=1.2.7/22,
   `EXAPIBuild=@"22"`, device.app_build=22, `EXSecurityExpectedAppBuild=@"22"` e
   `bld=22` do cert têm de subir juntos**; `X-EX-SESSION-CERT` obrigatório em
   sessão 22 exceto `/me`/`logout` (acima).

**Bump 1.2.7/22 (lead):** `Info.plist` 1.2.7/22, `EXAPIBuild=@"22"`,
`EXSecurityExpectedAppVersion/Build` 1.2.7/22 e asserts/verify/workflow; sem
isso o gate fica em modo legado 21.

**Testes/verify:** `tests/test_external_ios_anticrack_cert.py` (fingerprint com
vetor fixo/Base64, ECDSA/chave pinada/claims, gate sem `isAuthenticated`,
ticket/headers/reconcile/erros, probe C + Mach-O real do crack × oficial,
`FORGED_`/legado 21/22/mock/Keychain, docs); `scripts/verify_external_ios.py`:
`check_anticrack_task79`; clang device/sim; **sem teste em device**.
**Limites:** app local continua patchável; cert prova emissão do servidor, não
integridade do binário; atacante pode tentar copiar cert/ticket legítimos
(mitigado por TTL/one-use/sid/device/token/asset/`fn`); CDHash não é gate; sem
App Attest/DeviceCheck — defesa em profundidade, fronteira é o servidor (§11).

## 5.16 Release 1.2.8/build 23 — HOLOGRAMA ARMAS (3º grupo + glifo) e tema BRANCO/PRETO no topo (tasks 84/85/86/87)

**Pedido do usuário (28/12/2026):** nova IPA com a 9ª função **HOLOGRAMA ARMAS**
(`ext_holograma_armas`, `icon=weapon`, `sort_order=109`) e um **seletor de tema
BRANCO/PRETO no topo**, persistente, em todas as telas. **UI congelada após
tasks 84/85/86; bump 1.2.8/build 23 feito na task-87**; backend/VPS/DB não
foram alterados (v9/min_build 22 continuam aceitando build 23).

- **HOLOGRAMA ARMAS (task-84):** a Home agora tem **3 grupos** no mesmo
  separador inline — `SOMENTE HS`, `HS + ANTENA` e **`HOLOGRAMA`** (o
  identificador contendo `holograma` é classificado **antes** de `_antena`;
  sem hard-code do id). A 9ª função usa **glifo próprio de arma/holograma**
  (`EXDrawWeaponGlyph`/icon `weapon`) e as 8 funções antigas mantêm
  grupos/glifos; header/contagem dinâmicos (9 funções); layout 390 pt/iPad.
- **Tema BRANCO/PRETO no topo (tasks 85/86):** `EXTheme` ganhou paleta
  **light** completa (fundo claro, superfícies, strokes, textos, inverso,
  scrim, hairline, partículas/linhas escuras) e modo dinâmico; seletor
  circular **44×44** no topo da Home (sol/lua, acessibilidade label/value/hint)
  alterna **PRETO ↔ BRANCO** ao vivo em Início, BYPASS, Conta, Login, modais,
  banners e tab bar. Preferência persistida em `NSUserDefaults` chave
  **`EXThemeMode`** (`"light"`/`"dark"`), **default preto** (visual atual
  preservado); leitura antes do 1º frame; `UIAccessibilityReduceMotion`
  respeitado; contraste/ícones nos dois temas.
- **Build 1.2.8/23 (task-87):** bump coerente `Info.plist` 1.2.8/23,
  `EXAPIBuild=@"23"`, `EXSecurityExpectedAppVersion/Build` 1.2.8/23,
  `build.sh`, workflow, `verify`/testes/docs/fallbacks; artefatos
  **`EXTERNAL-IOS-1.2.8.ipa`**, **`EXTERNAL-IOS-1.2.8-trollstore.tipa`** e
  **`EXTERNAL-IOS-1.2.8-appid-sagittarius.ipa`** (run GitHub Actions e hashes
  no `LEIA-ME-1.2.8.md`). **`EXSessionCertificateRequiredBuild` continua
  `@"22"`** e os thresholds v9/min_build/anti-downgrade do backend continuam
  **22**; cert/ticket de build 23 usam `bld=23` (>=22), F-V9-1 coerente.
  Anticrack da 1.2.7 (`session_cert` ECDSA, `activation_ticket`, C probe
  anti-TrollFools) permanece integral.
  **Build entregue:** GitHub Actions run **52329067408** (run_number 46,
  `macos-26-intel`, `build_trollstore=true`) **success**; 3 IPAs em
  `external-ios-1.2.8/` com `SHA256SUMS.txt` e `LEIA-ME-1.2.8.md`.

## 5.17 Ativação dupla 1 HS + HOLOGRAMA ARMAS — core 1.2.9/build 24 (task-89/task-88)

**Pedido do usuário:** permitir **duas funções ativas ao mesmo tempo** — uma
das 8 HS (`assetindexer.*`) e **HOLOGRAMA ARMAS** (`ext_holograma_armas`,
`shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D`, 1.65 MB) —, com ativar/desativar
independentes e troca de HS mantendo o HOLOGRAMA. **Core task-89 (sem bump
ainda; UI task-90; backend task-88/v10):**

- **Sessão/API:** consome `active_functions` (ordenado por sort_order),
  `active_hologram`, `active_hologram_asset` e `functions[].active`; expõe
  `activeFunctionIDs` (`NSSet`), `activeFunctionID` legado = slot HS,
  `activeHologramID/Asset`, `isFunctionActive:`. `activateFunctionWithID:`
  mantém o companheiro; **novo `deactivateFunctionWithID:`** envia
  `{"function_id":X,"active":false}` e desativa SÓ X; legado
  `deactivateFunctionWithCompletion:` (`{function_id:null}`) desativa tudo e
  restaura ambos. `EXAPIClient setFunctionID:active:` (true/false/null legado).
- **Cert build >= 24 (task-88):** `EXSessionCertificateDualActiveBuild=@"24"`;
  `act` = ids ativos em sort_order unidos por `+` (ou `-`), `fn` das 9 funções
  + `#act=<canônico>`; builds 22/23 permanecem legado; **`EXSessionCertificateRequiredBuild`
  continua `@"22"`** e thresholds v9/min_build do backend continuam **22**.
  Ticket one-use por ativação/alvo; reconcile obtém cert+ticket sequencialmente
  via `/function {function_id:targetID, active:true}` e baixa cada alvo.
- **EXInjector multi-alvo:** HS continua `assetindexer.*`/`backup` legado;
  HOLOGRAMA usa `shaders.*`, resolução exata/prefixo no avatar/contentcache,
  **backup próprio `backup-shaders`** (original.bin+metadata.json), apply/
  restore/estado próprios; nunca cruza bytes nem sobrescreve o backup do outro.
  Baseline dos dois no primeiro Ready; restore de HS só mexe assetindexer;
  restore de shader só mexe shader; restore all restaura ambos. Gate C/ticket
  mantidos. Detalhes no contrato §14.
- **Testes/verify:** `tests/test_external_ios_dual_active.py`;
  `check_dual_active_task89` no verify; suíte relevante e clang device/sim.
  **Sem bump/build/push nesta task** (release 1.2.9/24 fica para a próxima).

## 5.18 Release 1.2.9/build 24 — ativação dupla 1 HS + HOLOGRAMA ARMAS (tasks 88/89/90/91)

**Pedido do usuário:** duas funções ativas ao mesmo tempo — **uma HS** (uma das 8;
`assetindexer.*`) **+ HOLOGRAMA ARMAS** (`ext_holograma_armas`; `shaders.*`,
1.65 MB) — com ativar/desativar independentes, troca de HS mantendo o HOLOGRAMA
e restauração por alvo. **UI task-90 e core task-89 congelados; release
task-91:** bump 1.2.9/build 24; backend v10 task-88 (deploy pelo lead).

- **Ativação dupla (UI/core):** Home com 3 grupos/dots, 2 cards ativos (HS +
  HOLOGRAMA); `activeFunctionIDs`/`isFunctionActive:`, `deactivateFunctionWithID:`
  (`{function_id:X,"active":false}` — desliga SÓ X), `activateFunctionWithID:`
  mantém o companheiro; legado `deactivateFunctionWithCompletion:` desliga tudo.
  Resumo “HS + HOLOGRAMA ARMAS”; banner com glifo de arma+holograma.
- **Cert/ticket build 24:** `act` canônico `+` por `sort_order`
  (`HS+HOLOGRAMA`) / `-`; `fn` das 9 funções + `#act`; validação
  `active_functions`/`active_hologram*`/`functions[].active`; ticket one-use por
  ativação/alvo; reconcile obtém tickets sequencialmente via `/function`.
  **`EXSessionCertificateRequiredBuild` continua `@"22"`** (gate v9) e
  **`EXSessionCertificateDualActiveBuild=@"24"`**; builds 22/23 continuam
  legado no servidor; **thresholds backend v9/min_build continuam 22** (o lead
  ajusta `EXTERNAL_MIN_BUILD` no deploy; não tocados por esta release).
- **EXInjector multi-arquivo:** HS segue `assetindexer.*`/backup legado;
  HOLOGRAMA usa resolução própria `shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D`/
  prefixo no avatar/contentcache, backup **`backup-shaders`** independente e
  apply/restore/state próprios; nunca cruza bytes/backups; baseline dos dois;
  desativar HS restaura só assetindexer; HOLOGRAMA só shaders; desativar tudo
  restaura ambos. **1.2.8 preservada:** HOLOGRAMA ARMAS grupo/glifo + tema
  BRANCO/PRETO no topo (persistência `EXThemeMode`, default preto) e anticrack
  1.2.7/1.2.8 (`session_cert`, `activation_ticket`, C probe, F-V9-1).
- **Bump 1.2.9/24 (task-91):** `Info.plist` 1.2.9/24, `EXAPIBuild=@"24"`,
  `EXSecurityExpectedAppVersion/Build` 1.2.9/24, `build.sh`, workflow/appid
  **`EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa`**, verify/testes/docs/fallbacks;
  artefatos **`EXTERNAL-IOS-1.2.9.ipa`**, **`EXTERNAL-IOS-1.2.9-trollstore.tipa`**,
  **`EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa`** em `external-ios-1.2.9/` com
  `SHA256SUMS.txt`/`LEIA-ME-1.2.9.md` (run id/hashes). Sem device/codesign
  local; sem zip de fonte limpo; sem deploy VPS/backend/DB.

## 6. Segurança e limites conhecidos

- Key, token, material de sessão v2 (`enc_key`/`mac_key`/`session_id`) e o
  `device.id`: só Keychain (`AfterFirstUnlockThisDeviceOnly`, não sincronizável)
  e memória do processo; nunca em `NSUserDefaults`, arquivos, URLs ou `NSLog`.
  Logs técnicos (`wq_log`) registram apenas caminho/função/hash do asset e
  categorias — nunca key/token/senhas de sessão.
- HTTPS com o certificado Let's Encrypt de `proxyios.online`; a API do app usa
  `/api/external/*` e o **BYPASS** usa `/bypass/*` no mesmo domínio, mas em
  serviço novo/isolado (sem `/api/external`, sem keys do Proxy Remote). Sem
  exceção ATS em nenhum dos dois.
  O v2 adiciona AEAD/ECDH/HMAC sobre o TLS (não substitui o TLS).
- O asset v2 é validado por `raw_size`/`raw_sha1` (hex) e magic UnityFS após a
  decriptação em memória; o arquivo do jogo é relido após a escrita; nunca há
  “sucesso” sem verificação. (O v1 com headers `X-Raw-*`/gzip foi removido.)
- O backup original fica **fora** do container do jogo
  (`Documents/EXTERNALIOS/backup`). O app não tem botão para apagar o backup;
  backups antigos são arquivados.
- **Requisitos/limites**: precisa que o Free Fire esteja instalado e os dados
  acessíveis; iOS 15+; hotd0g em iOS 18/27 exige carrier no `No Meu iPhone`; o
  App Group precisa ser preservado na assinatura para `worse_query`; o
  `assetindexer` deve existir no container (abra o jogo pelo menos até a tela
  inicial se a pasta ainda não existir). A ativação é **substituição direta
  arquivo → arquivo com o RAW** baixado; o magic do arquivo local é só
  informativo e não bloqueia a gravação (o backup original guarda os bytes
  exatos para restauração). O asset publicado no painel precisa ser um
  `assetindexer` UnityFS válido (validação do upload/backend).
- **Não validado em iPhone nesta máquina Windows**: build real (Xcode/macOS) e
  teste de injeção/restauração no aparelho são o próximo passo
  (`BUILD-EXTERNAL.md`, checklist §7). Revisão estática cobriu plists, fontes,
  endpoints, Keychain, build, root factory e fluxos.
- **Rota kernel (17–18.7.1)**: experimental e potencialmente destrutiva (ver
  §5.4); explícita, 1 tentativa por abertura, recusada em A10+iOS 17, 18.7.2+
  e no simulador. **bad_query (26.0–26.6.1)**: automática, sem unlock. Em
  ambos os casos o fallback é a rota anterior (hotd0g/worse_query).
- Conduta: use somente com keys/licenças próprias e em aparelhos seus; o
  projeto não inclui assets do jogo nem burla paywalls de terceiros.

---

## 7. Créditos e licença

- **WQ Files 0.9.75** — kolbicz / contributors — GPL-3.0-or-later.
  Motor de acesso a containers, `WQAccess`, `WQHotdog`, `WQLaunchServices`,
  `WQHealth`, `WQShortcuts`, etc. (arquivos `WQ*` e `WQShortcuts.swift`).
- **worse_query** — Taj C (forcequit) — GPL-3.0-or-later.
- **hotd0g** — Simon Münch (lostfnm) — GPL-3.0-or-later.
- **3105 / 3105-recente** — autor YangJiii — GPL-3.0. **Todo o exploit
  portado**: kernel (`kexploit_opa334`, `krw`, `kutils`, `offsets`,
  `sandbox_escape`, `vnode`), `bad_query` e o MHA-C2
  (`exploit/mcm_bridge`; MobileHouseArrest-PoC, linhagem 0xjohnnydev /
  FilzaSlop). Linhagens creditadas pelo 3105: DarkSword/kexploit_opa334,
  Dopamine/opa334, FilzaSlop/0xjohnnydev + CrazyMind90, Regitela.
  Ver `kexploit/NOTICE.md`, `kexploit/PORT-NOTES.md`,
  `exploit/PROVENANCE.md`, `THIRD_PARTY_NOTICES.md`.
- **EXTERNAL IOS** — camada de serviços/UI/backend do projeto PROXY REMOTE;
  também GPL-3.0-or-later. Veja `LICENSE`, `THIRD_PARTY_NOTICES.md`,
  `EXTERNAL-CONTRACT.md`, `EXTERNAL-DESIGN.md`.
