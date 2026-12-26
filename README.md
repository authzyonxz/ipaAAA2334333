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

> **Build real validado (18/12/2026):** GitHub Actions `Build EXTERNAL IOS (unsigned / TrollStore)` run **50412952857** (repo `authzyonxz/ipaAAA2334333`, commit `11d33c2`, runner `macos-15-arm64`, Xcode 16.4 / SDK iOS 18.5) concluiu **success** em 23:48 UTC. Artefatos: `EXTERNAL-IOS.ipa` (ad-hoc, App Group presente -> AltStore/SideStore/Sideloadly re-assinam) e `EXTERNAL-IOS-trollstore.tipa` (application-identifier EXTERNAL000.com.proxyremote.externalios). Compatibilidade SDK 18.5: guarda `#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000` em `WQUI.h` (UIBarButtonItemStyleProminent), troca de UI_USER_INTERFACE_IDIOM() por UIDevice.currentDevice.userInterfaceIdiom em `EXBackgroundView.m`, e `-Wno-error=deprecated-declarations` no `build.sh`. **Ainda falta teste em iPhone real** (container/assetindexer, hotd0g carrier, injeção/restauração).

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
- **Ativar** (somente com o Free Fire fechado) — **substituição direta
  arquivo → arquivo, sempre RAW** (requisito confirmado pelo usuário em
  18/12 20:22):
  1. `POST /api/external/function` ativa a função no backend;
  2. baixa o asset **modificado RAW** (`GET /api/external/functions/{id}/asset?format=raw`,
     requisição assinada → resposta AES-256-GCM com `raw_sha1` HEX, `raw_size` e
     `data` base64), decifra **só em memória** e valida tamanho + SHA-1 + magic
     `UnityFS\0`; não usa mais os headers `X-Raw-*` do v1;
  3. localiza o `assetindexer` do Free Fire via WQ, guarda o original em
     `Documents/EXTERNALIOS/backup` (`original.bin` + `metadata.json`) e grava
     in-place com `wq_write` **exatamente os bytes RAW baixados**;
  4. **lê o arquivo de volta e compara SHA-1 + tamanho**; só então mostra
     **INJETADO COM SUCESSO**.
  - **Não** usa gzip, `fileinfo`, manifest nem reescrita de `assetindexer`:
    apenas arquivo por arquivo. O magic do arquivo local (`UnityFS\0`, gzip ou
    desconhecido) é detectado apenas para diagnóstico/metadata e **nunca**
    bloqueia a gravação raw; o formato do backup original é guardado como
    informação (`raw`/`gzip`/`unknown`).
- **Trocar de função**: mantém o backup original, baixa/valida o novo asset e
  regrava; só então mostra **INJETADO COM SUCESSO**.
- **Desativar**: limpa a função no backend, restaura os bytes originais do
  backup, lê de volta e compara o SHA-1; só então mostra
  **DESATIVADO COM SUCESSO**. Em falha, o backend é reativado quando o arquivo
  não mudou e o toggle volta ao estado anterior.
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
  original, função aplicada, SHA-1/tamanho aplicado, datas).
  Backups antigos/atualização do jogo são arquivados em
  `Documents/EXTERNALIOS/backup/archive/<data-hora>/` (nunca apagados
  silenciosamente).
- `UIFileSharingEnabled` e `LSSupportsOpeningDocumentsInPlace` estão ligados:
  a pasta do app aparece em **Arquivos → No Meu iPhone → EXTERNAL IOS**.
- O `wq_write` também mantém o backup interno do WQ Files (Backups) por
  segurança extra.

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
  não pode ser comprovada.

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
| `EXTERNAL-IOS.ipa` | `Payload/ExternalIOS.app`, executável `ExternalIOS` | `entitlements.plist` — App Group `group.com.proxyremote.externalios` (sem `application-identifier`) |
| `EXTERNAL-IOS-trollstore.tipa` | mesmo app re-assinado | `entitlements-trollstore.plist` — `application-identifier = EXTERNAL000.com.proxyremote.externalios` + App Group |

- **Bundle ID**: `com.proxyremote.externalios` · **Display name**: `EXTERNAL IOS`
  · **Versão**: `1.0.0` (build `1`) · **Mínimo**: iOS 15.0 · **Payload**:
  `ExternalIOS.app` · **Executável**: `ExternalIOS`.
- `build.sh` compila **todos os `EX*.m`** da raiz (serviços `EXModels`,
  `EXKeychain`, `EXDeviceInfo`, `EXAPIClient`, `EXInjector`, `EXSession` + UI
  `EXRootController`, `EXTheme`, `EXBackgroundView`, `EXFunctionCardView`,
  `EXSuccessModal`, `EXLoginViewController`, `EXMainTabController`,
  `EXHomeViewController`, `EXAccountViewController`) além do motor WQ Files,
  `main.m` e do objeto Swift `WQShortcutsIntents.o` (`WQShortcuts.swift`,
  App Intents; module-name `WQFiles` mantido). Arquivos `EX*.m` novos são
  incluídos automaticamente pelo glob.
- `main.m` foi alterado **só** na fábrica `wq_make_root_view_controller()`:
  continua protegida por `wq_ios_supported()` e retorna `[EXRootController new]`.
  Todo o bootstrap do WQ em `main()` (resolvers de label/LaunchServices, health,
  crash/log, scan lifecycle) permanece igual.
- `Info.plist`: `CFBundleIdentifier=com.proxyremote.externalios`,
  `CFBundleDisplayName`/`CFBundleName=EXTERNAL IOS`,
  `CFBundleExecutable=ExternalIOS`, `CFBundleShortVersionString=1.0.0`,
  `CFBundleVersion=1`, `MinimumOSVersion=15.0`,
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
   bundle `com.proxyremote.externalios` do perfil (ex.: `TEAMID.com.proxyremote.externalios`).
4. Abra o app e entre com a key. Se o iOS pedir para confiar no desenvolvedor:
   Ajustes → Geral → VPN e Gerenciamento de Dispositivos → confiar.

### 3.2 TrollStore (`.tipa`)

1. Instale `EXTERNAL-IOS-trollstore.tipa` pelo TrollStore (o `.tipa` já leva
   `application-identifier=EXTERNAL000.com.proxyremote.externalios` e o App
   Group). **Não** use o `.tipa` em AltStore/SideStore (o identifier não é um
   Team ID real); use o `.ipa` nesses casos.
2. O TrollStore mantém os entitlements do IPA, então hotd0g/worse_query
   funcionam sem re-assinatura (iOS 16: o `application-identifier` é necessário
   para o siriactionsd).
3. Abra o app; o fluxo é o mesmo (login por key, Início, Conta).

### 3.3 Rotas de acesso (motor WQ Files)

| iOS | Rota | Observação |
|---|---|---|
| 15, 16, 17, 18 | **hotd0g** | iOS 18+: precisa de um carrier (`No Meu iPhone`) |
| 26.x – 27.3 beta 1 | **worse_query** (precisa do App Group) | rota preferida; hotd0g disponível como fallback |
| 27.3 beta 2+ | **hotd0g** | Apple corrigiu o worse_query |

- **hotd0g carrier (iOS 18/27)**: na primeira vez a Início mostra **“Acesso
  necessário”**; toque em **“Configurar acesso”** e escolha **qualquer pasta em
  No Meu iPhone** (Arquivos → No Meu iPhone; não precisa ser a pasta do app).
  O app guarda o bookmark de FileProvider (`wq_hotdog_set_carrier_url`) e
  refaz a localização do container. Se o seletor for cancelado, nenhum alerta
  de erro é mostrado. O serviço de Atalhos (siriactionsd) precisa estar
  respondendo; se ficar travado, reinicie o aparelho.
- A tela Conta mostra a rota/compatibilidade (ex.: `hotd0g · iOS 18.5 · carrier
  OK`, `worse_query · iOS 26.1 · App Group OK`). `accessDetail` explica falhas
  (App Group ausente, carrier não configurado, etc.).
- O app **não** usa caminho fixo absoluto: o container é resolvido por
  `wq_ls_container_paths` + `wq_bundle_id_for_container`/`wq_container_label`,
  com fallback por `wq_list("/private/var/mobile/Containers/Data/Application")`.

---

## 4. Uso

1. **Login**: digite a key (`XXXX-XXXX-XXXX`) e toque em entrar. Sem IPv4.
2. **Início**: aguarde “Preparando acesso…” / “Acesso pronto”. Se aparecer
   “Acesso necessário”, use “Configurar acesso” (carrier) ou “Tentar novamente”.
3. **Feche o Free Fire completamente** antes de ativar/desativar/trocar.
4. Ligue o toggle da função desejada. O app ativa no backend, baixa e valida o
   asset, faz backup do original, grava e verifica. Só então aparece
   **INJETADO COM SUCESSO** → **FECHAR**.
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
  `EX_DEBUG_SCREEN=login|home|account` + `EX_DEBUG_STATIC_BG=1` (UI, ios-ui).
  Variáveis são lidas de `NSProcessInfo.environment` (com `simctl`:
  `SIMCTL_CHILD_EX_DEBUG_MOCK=1`, etc.).

## 5.2 Segurança v2 — AES-256-GCM, ECDH P-256, anti-replay, device binding e anti-crack

Implementação do contrato [`EXTERNAL-SECURITY-CONTRACT.md`](EXTERNAL-SECURITY-CONTRACT.md)
(**build 2 / versão 1.0.1**; o backend correspondente é a task-30):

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
  → `$APP/UIIcons/` e exige Info.plist 1.0.1/build 2. `scripts/build_simulator.sh`,
  `scripts/verify_external_ios.py` e `tests/test_external_ios_static.py` foram
  atualizados por infra/tester para o v2 (build 2, X-EX-*, EXCrypto.swift
  permitido, versão 1.0.1).

## 6. Segurança e limites conhecidos

- Key, token, material de sessão v2 (`enc_key`/`mac_key`/`session_id`) e o
  `device.id`: só Keychain (`AfterFirstUnlockThisDeviceOnly`, não sincronizável)
  e memória do processo; nunca em `NSUserDefaults`, arquivos, URLs ou `NSLog`.
  Logs técnicos (`wq_log`) registram apenas caminho/função/hash do asset e
  categorias — nunca key/token/senhas de sessão.
- HTTPS com o certificado Let's Encrypt de `proxyios.online`; sem exceção ATS.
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
- Conduta: use somente com keys/licenças próprias e em aparelhos seus; o
  projeto não inclui assets do jogo nem burla paywalls de terceiros.

---

## 7. Créditos e licença

- **WQ Files 0.9.75** — kolbicz / contributors — GPL-3.0-or-later.
  Motor de acesso a containers, `WQAccess`, `WQHotdog`, `WQLaunchServices`,
  `WQHealth`, `WQShortcuts`, etc. (arquivos `WQ*` e `WQShortcuts.swift`).
- **worse_query** — Taj C (forcequit) — GPL-3.0-or-later.
- **hotd0g** — Simon Münch (lostfnm) — GPL-3.0-or-later.
- **EXTERNAL IOS** — camada de serviços/UI/backend do projeto PROXY REMOTE;
  também GPL-3.0-or-later. Veja `LICENSE`, `EXTERNAL-CONTRACT.md`,
  `EXTERNAL-DESIGN.md`.
