# EXTERNAL IOS — build, CI, assinatura e instalação

> **Fork:** WQ Files 0.9.75 (`kolbicz/WQFiles`, GPL-3.0) com nova marca **EXTERNAL IOS**.
> **Contrato do projeto:** [`EXTERNAL-CONTRACT.md`](EXTERNAL-CONTRACT.md).
> **Motor WQ / sideloading:** o guia original do upstream continua em
> [`docs/sideloading.md`](docs/sideloading.md) (regras de hotd0g, worse_query e
> App Group); este documento traz o que muda para o EXTERNAL IOS.
> **Escopo deste guia:** compilar/empacotar, GitHub Actions, assinatura e
> instalação. Não faz deploy na VPS nem altera backend/site.

## 1. Resultado esperado

| Artefato | Payload / executável | Entitlements | Uso |
|---|---|---|---|
| `EXTERNAL-IOS.ipa` | `Payload/ExternalIOS.app/ExternalIOS` | `entitlements.plist` (App Group `group.com.proxyremote.externalios`, **sem** `application-identifier`) | AltStore / SideStore / FlekStore / Sideloadly / Impactor / Feather / ESign etc. re-assinarem; também base do build |
| `EXTERNAL-IOS-trollstore.tipa` | idem | `entitlements-trollstore.plist` (`application-identifier = EXTERNAL000.com.apple.mobile.MobileHouseArrest` + App Group + **`com.apple.developer.siri=true`** desde task-34) | TrollStore (especialmente hotd0g em iOS 16/17, onde o `application-identifier` é obrigatório; Siri incluído para hotd0g iOS 18) |
| `entitlements-hotd0g.plist` | idem | App Group + `com.apple.developer.siri=true` | para signers que re-assinam o IPA principal e aceitam/peçam Siri (hotd0g iOS 18; o `.tipa` já leva Siri) |

- Bundle ID: **`com.apple.mobile.MobileHouseArrest`** (task-36/MHA-C2: hard check em
  `exploit/mcm_bridge.m:289`; o app inteiro passa a usar esse bundle).
- App Group: **`group.com.proxyremote.externalios`** (mantido nos 3
  entitlements; sob bundle MHA pode não funcionar → `worse_query` em
  26.7+/27 pode cair para `hotd0g`; kernel/bad_query não usam App Group).
- Keychain/device.id: o serviço continua `com.proxyremote.externalios.credentials`;
  o device.id antigo fica inacessível com o novo bundle → pode ocorrer
  `device_mismatch` (reset do dispositivo no admin).
- Nome exibido: **EXTERNAL IOS**; `CFBundleExecutable`: **`ExternalIOS`**.
- Versão: **1.2.9** (`CFBundleShortVersionString`), build **24** (`CFBundleVersion`).
  (Bump task-36: rotas kernel + bad_query **exclusivamente do 3105 / 3105-recente**, hotfix do exit no kernel; task-35 trouxe as rotas, task-34:
  hotd0g iOS 18.2.1 + Login mínimo/Home; security v2 desde 1.0.1/2.)
  Security v2 (task-32): API externa **v2** com ECDH P-256 + HKDF-SHA256 +
  AES-256-GCM + HMAC-SHA256 via **CryptoKit** (`EXCrypto.swift`), headers
  `X-EX-TS`/`X-EX-NONCE`/`X-EX-SIG`/`X-EX-V:2`/`X-EX-BUILD:2`, `EXSecurityGuard`
  anti-debug; **sem fallback plaintext/v1**. Contrato autoritativo:
  [`EXTERNAL-SECURITY-CONTRACT.md`](EXTERNAL-SECURITY-CONTRACT.md).
- **MHA-C2 (3105)**: `exploit/mcm_bridge.{h,m}` + `EXMHA.{h,m}` (MHA-C2 =
  MobileHouseArrest-PoC, 3105/3105-recente) ativam o container do Free Fire na
  rota `bad_query` (iOS 26.0–26.6.1) via `MCMActivateContainerPath(2,
  "com.dts.freefireth", NO)`; exigem `CFBundleIdentifier =
  com.apple.mobile.MobileHouseArrest`. Se o MHA-C2 falhar, o bad_query segue
  com POSIX + grants + metadata e cai para worse_query/hotd0g. O kernel
  (iOS 17–18.7.1) não usa MHA-C2. No simulador `EXMHA.m` é stub; `mcm_bridge.m`
  não é compilado.
- Mínimo: **iOS 15.0** (`MinimumOSVersion`); binário arm64 (deployment target 15.0).
- TrollStore `application-identifier`: **`EXTERNAL000.com.apple.mobile.MobileHouseArrest`**.
- O binário continua contendo o motor WQ Files (classes `WQ*`, `main.m`, etc.) e
  os créditos/licença GPL-3.0; o que muda são bundle, executável, payload,
  nome exibido, IPAs, entitlements e a UI/root (`EXRootController`).

> **Importante:** `EXTERNAL-IOS.ipa` é assinado **ad-hoc** (`codesign -s -`) com
> o App Group — **não** com certificado Apple. Ele não instala direto em iPhone
> comum via AirDrop/Arquivos; é preciso re-assinar (AltStore/SideStore/FlekStore
> etc.) ou usar o `.tipa` no TrollStore. O workflow do GitHub Actions **não**
> assina com certificado e não usa segredos.

## 2. Requisitos

### 2.1 Mac com Xcode (build local)

- macOS recente (o fork será validado em Mac com Xcode; builds de CI usam
  `macos-15`).
- **Xcode completo** (não só Command Line Tools): `build.sh` usa
  `swiftc`, `actool`, `xcrun appintentsmetadataprocessor` e `xcrun vtool`,
  que só existem com o Xcode instalado. `xcodebuild`/`swiftc`/`clang` são do
  Xcode; o SDK `iphoneos` é obrigatório.
- Ferramentas de linha de comando (já vêm com Xcode/macOS): `plutil`,
  `/usr/libexec/PlistBuddy`, `codesign`, `zip`, `unzip`, `xcrun`, `git`.
- `python3` (o `scripts/verify_external_ios.py` só usa a biblioteca padrão;
  o preflight antigo do WQ usa Python/Ruby, mas não é o gate do fork).
- `Design/` é opcional: o `build.sh` inclui `-I "$ROOT/Design"` e copia
  `Design/Icons/*.png` para `$APP/Icons/` (e o catálogo/launch logo quando o
  design entregar); não é um requisito extra de runner.
- Xcode 27.1+ não precisa de stamp; Xcode mais antigo (ex.: 16/26) compila com
  SDK anterior e o `build.sh` estampa **SDK 27.1** no binário via `vtool`,
  mantendo `minos 15.0` (para tela cheia no iPhone Duo). O build falha se o
  binário terminar com SDK < 27.1.

```bash
# uma vez, se necessário
sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
sudo xcodebuild -license accept
xcodebuild -runFirstLaunch
xcode-select -p
xcodebuild -version
xcrun --sdk iphoneos --show-sdk-path
swiftc --version
```

### 2.2 GitHub Actions

- Runner `macos-15` (Xcode pré-instalado; o workflow imprime versão/SDK).
- Nenhum certificado, perfil ou segredo Apple é usado no CI.
- O workflow está em [`.github/workflows/build-external-ios.yml`](.github/workflows/build-external-ios.yml).

### 2.3 Windows/Linux (sem Xcode)

Não é possível compilar Objective-C/Swift para iPhone. Nesta máquina Windows
foram feitas apenas validações estáticas (`python3 scripts/verify_external_ios.py`,
YAML, plists, fontes e paths); o build real e o teste no iPhone são do lead num
Mac ou via GitHub Actions.

## 3. Build local no Mac

```bash
# na raiz do fork (onde estão build.sh, Info.plist, WQ*.m, EX*.m)
python3 scripts/verify_external_ios.py          # confere o contrato da fonte

# Build padrão (App Group, ad-hoc): gera os DOIS artefatos (EXTERNAL_TROLLSTORE=1)
bash build.sh                                   # opcional: WQ_SKIP_PREFLIGHT=1 (no-op legado)
ls -lh EXTERNAL-IOS.ipa EXTERNAL-IOS-trollstore.tipa

# Validação dos IPAs (ZIP, Payload/ExternalIOS.app, Info.plist, Shortcuts, ícones)
python3 scripts/verify_external_ios.py --ipa EXTERNAL-IOS.ipa \
  --ipa EXTERNAL-IOS-trollstore.tipa
```

Saída esperada: `wrote …/EXTERNAL-IOS.ipa` e o `.tipa` na mesma pasta. O
`build.sh` valida `CFBundleIdentifier`, versão, build, `MinimumOSVersion`,
`CFBundleExecutable`, metadata AppIntents, ícone, assinatura, App Group e o
`application-identifier` do TrollStore **antes de publicar qualquer artefato**:
o `.ipa` é validado em `IPA_TMP` e o `.tipa` é re-assinado/validado em
`TIPA_TMP`; só depois de todas as validações os dois são movidos para
`EXTERNAL-IOS.ipa`/`EXTERNAL-IOS-trollstore.tipa`. Se qualquer etapa falhar
(`build validation failed: …` / `codesign` do TrollStore etc.), **nem o IPA nem
o `.tipa` anteriores são substituídos**. Com `EXTERNAL_TROLLSTORE=0`, o IPA é
publicado e um `EXTERNAL-IOS-trollstore.tipa` antigo da mesma pasta é removido
(`removed stale …`).

### 3.1 TrollStore (`.tipa`)

O `.tipa` é o mesmo app com `entitlements-trollstore.plist` (app-id TrollStore + App Group + Siri, desde task-34); o TrollStore mantém
os entitlements exatamente como estão no IPA. **Por padrão
(`EXTERNAL_TROLLSTORE=1`) o build já gera `EXTERNAL-IOS-trollstore.tipa` ao
lado do `.ipa`**, sem uma segunda compilação (o `build.sh` re-assina uma cópia
com o entitlement TrollStore). Para gerar só o `.ipa`, use
`EXTERNAL_TROLLSTORE=0` (nesse caso, um `.tipa` antigo da mesma pasta é removido
para não ficar inconsistente com o novo `.ipa`).

```bash
# Padrão: gera EXTERNAL-IOS.ipa + EXTERNAL-IOS-trollstore.tipa
bash build.sh

# Só o IPA padrão (sem TrollStore; remove .tipa antigo da mesma pasta)
EXTERNAL_TROLLSTORE=0 bash build.sh

# Exemplo para gravar o IPA padrão em outro caminho (absolute, diretório existente)
EXTERNAL_FINAL_IPA="$PWD/build/external-ios/EXTERNAL-IOS.ipa" bash build.sh
python3 scripts/verify_external_ios.py --ipa EXTERNAL-IOS.ipa \
  --ipa EXTERNAL-IOS-trollstore.tipa
```

Confira os entitlements assinados (macOS):

```bash
tmp=$(mktemp -d)
unzip -q EXTERNAL-IOS-trollstore.tipa -d "$tmp"
codesign -d --entitlements :- "$tmp/Payload/ExternalIOS.app" 2>/dev/null \
  | grep -E 'application-identifier|application-groups' -A1
codesign --verify --deep --strict "$tmp/Payload/ExternalIOS.app"
rm -rf "$tmp"
```

Deve aparecer `EXTERNAL000.com.apple.mobile.MobileHouseArrest` e
`group.com.proxyremote.externalios`. **Nunca** use o `.tipa` em AltStore/SideStore
(eles esperam o `.ipa` sem `application-identifier`); e não use o `.ipa` padrão
no TrollStore em iOS 16/17 para hotd0g (falta o `application-identifier` → erro
4097).

### 3.2 Variáveis de ambiente do build

| Variável | Efeito |
|---|---|
| `EXTERNAL_FINAL_IPA=…` | Override do caminho do IPA padrão (caminho absoluto em diretório existente). Default: `EXTERNAL-IOS.ipa` na raiz do fork. O alias legado `WQFILES_FINAL_IPA` continua aceito. O workflow não depende do override: gera o default e move para `build/external-ios/`. |
| `EXTERNAL_TROLLSTORE=1` | Default: gera também `EXTERNAL-IOS-trollstore.tipa` (mesma pasta), com `entitlements-trollstore.plist`. `EXTERNAL_TROLLSTORE=0` desliga o `.tipa` e remove um `.tipa` antigo da mesma pasta. A publicação dos dois é feita só depois de todas as validações; falha no `.tipa` não substitui o `.ipa` anterior. |
| `WQ_ENTITLEMENTS=…` | Entitlements do `codesign` ad-hoc do IPA principal. Default: `entitlements.plist` (App Group, sem `application-identifier`). `entitlements-hotd0g.plist` = App Group + Siri (opcional). Se você passar `entitlements-trollstore.plist`, o IPA principal vira TrollStore e o `.tipa` é só uma cópia — evite no build normal. |
| `WQ_SKIP_PREFLIGHT=1` | **No-op legado**: o gate antigo do WQ não roda mais por padrão; o valor é aceito por compatibilidade (inclusive no workflow). Ver §3.3. |
| `EXTERNAL_PREFLIGHT_RUNNER=…` | Opcional: caminho de um runner próprio de pré-build (se o fork/lead configurar um); não é necessário para o build. |
| `WQ_EXTRA_CFLAGS` | Flags extras repassadas ao `clang` (opcional; o build já usa `-Wall -Wextra -Werror -O2`). |

### 3.3 Preflight / testes antigos do WQ Files

A suíte `tests/run_all_tests.sh` do **upstream** WQ Files testa o projeto antigo
(`WQFiles.app`, `WQFiles.ipa`, `cz.kolbi.wqfiles`, App Group antigo,
`test_release_policy.py`, `test_update_source.py` etc.). Ela **continua no
repositório como referência do motor**, mas **não é o gate do EXTERNAL IOS** e
vai falhar com a renomeação — não trate isso como regressão do fork.

- O `build.sh` do EXTERNAL IOS **não executa o preflight antigo do WQ por
  padrão** (o gate foi removido; `WQ_SKIP_PREFLIGHT=1` é aceito como no-op
  legado). Se o time configurar um runner próprio, ele entra por
  `EXTERNAL_PREFLIGHT_RUNNER`; o build padrão não depende dele. Com runner, o
  build imprime `EXTERNAL_PREFLIGHT_RUNNER passed`; runner ausente ou com
  saída ≠ 0 aborta antes do build; sem runner, imprime
  `legacy WQ preflight skipped`.
- O workflow de CI não usa o preflight antigo: exporta `WQ_SKIP_PREFLIGHT=1`
  (inofensivo), roda `scripts/verify_external_ios.py` (estático) antes/depois
  do build e valida assinatura/entitlements.
- Se você rodar manualmente `tests/run_all_tests.sh` (upstream), espere falhas
  de nomes/bundle antigos — não é regressão do EXTERNAL IOS. Os testes novos do
  projeto ficam em `external-ios/tests/` e
  `proxyremote/tests/test_external_*.py`.

### 3.4 Limpeza / não versionar artefatos

- `.gitignore` do upstream ignora `build/` e `*.ipa`. O workflow grava em
  `build/external-ios/` (ignorado). **Não commite** `EXTERNAL-IOS.ipa` nem
  `EXTERNAL-IOS-trollstore.tipa`; `*.tipa` ainda não está no `.gitignore`
  original (sugestão: adicionar `*.tipa` no fork/lead).
- O `.ipa`/`.tipa` contém o app + assets; não coloque chaves, tokens,
  certificados `.p12`, perfis ou senhas no repositório.

## 4. GitHub Actions

Workflow: [`.github/workflows/build-external-ios.yml`](.github/workflows/build-external-ios.yml)
— **somente leitura** (`contents: read`), sem segredos, sem assinatura real.

### 4.1 Onde o arquivo precisa estar

O GitHub só executa workflows em `.github/workflows/` na **raiz do repositório**.
- Se o fork EXTERNAL IOS for um repositório próprio (com `build.sh` na raiz),
  o arquivo já está no lugar.
- Se você rodar no monorepo (com `external-ios/` dentro), copie o YAML para
  `.github/workflows/build-external-ios.yml` na raiz do monorepo. O passo
  **“Localizar fonte do fork”** detecta `build.sh` na raiz ou em
  `external-ios/` e usa o diretório correto nos passos seguintes.

### 4.2 Como rodar / o que faz

1. `Actions` → **Build EXTERNAL IOS (unsigned / TrollStore)** → **Run workflow**
   (ou push de uma tag `v*`).
2. Checkout do repositório (`actions/checkout@v4`, `fetch-depth: 0`).
3. Imprime toolchain (`xcodebuild -version`, SDK `iphoneos`, `swiftc`).
4. `python3 scripts/verify_external_ios.py` — verificador estático da fonte.
5. `WQ_SKIP_PREFLIGHT=1 bash build.sh` (com `EXTERNAL_TROLLSTORE=1`) → gera
   `EXTERNAL-IOS.ipa` (ad-hoc, App Group) **e** `EXTERNAL-IOS-trollstore.tipa`
   (TrollStore) numa única compilação; `build.sh` valida os dois em temporários
   e só então publica (falha em um não substitui o outro); o workflow move
   ambos para `build/external-ios/`.
6. `build_trollstore=false` no `workflow_dispatch` → `EXTERNAL_TROLLSTORE=0`:
   só o `.ipa` padrão (e remove `.tipa` antigo da pasta, se houver).
7. Valida os dois IPAs (`scripts/verify_external_ios.py --ipa …`), confere
   `codesign --verify --deep --strict`, App Group, e no `.tipa` o
   `application-identifier` TrollStore; no `.ipa` padrão garante que **não**
   há `application-identifier`.
8. Upload dos artefatos (retenção 14 dias):
   - `external-ios-ipa-<run_number>` → `EXTERNAL-IOS.ipa`;
   - `external-ios-trollstore-tipa-<run_number>` → `EXTERNAL-IOS-trollstore.tipa`.
9. Resumo do build no job summary.

Inputs (`workflow_dispatch`):
- `build_trollstore` (boolean, default `true`): gerar também o `.tipa`.
Disparos: `workflow_dispatch` e push de tags `v*`. Não há gatilho em PR/branch
para evitar builds desnecessários.

### 4.3 Limitações do CI

- GitHub-hosted runners **não assinam** com certificado Apple; o resultado é
  ad-hoc, como o build local. Baixe o artefato e:
  - re-assine/instale o `.ipa` com AltStore/SideStore/FlekStore/Sideloadly/
    Impactor/Feather/ESign; ou
  - instale o `.tipa` no TrollStore.
- Xcode do runner pode ser mais antigo que 27.1; o `build.sh` faz o stamp de
  SDK para 27.1. Se o runner mudar de imagem/Xcode e algum passo falhar,
  ajuste `runs-on`/`DEVELOPER_DIR` e veja §6.
- Os artefatos expiram em 14 dias e não criam Release no GitHub; anexe
  manualmente ao Release/tag se for publicar (e atualize o `size`/URL do
  `source.json` próprio — §5.2).
- O workflow **não** roda o preflight antigo do WQ (`tests/run_all_tests.sh`);
  ver §3.3. Validação em iPhone real é manual (§7).

## 4.4 Smoke no iOS Simulator (diagnóstico de travamento / textos invisíveis)

Para investigar **UI/travamento/textos que não aparecem** sem um iPhone físico
(task-27 / hotfix), existe um build de **simulador** separado do build de
device (o `build.sh` e o `.ipa` de device não foram alterados):

- [`scripts/build_simulator.sh`](scripts/build_simulator.sh) — compila o mesmo
  working tree (`WQ*.m` + `EX*.m` + `main.m`) com `-sdk iphonesimulator` e
  target `<arch>-apple-ios15.0-simulator` (arm64 no `macos-15`; em Mac Intel
  cai para `x86_64`, ou `EXTERNAL_SIM_ARCH`). Usa `-fobjc-arc -fmodules`,
  mesmos frameworks do device + `-framework CryptoKit`, `-DEXTERNAL_SIMULATOR=1`;
  **compila `EXCrypto.swift` em módulo Swift separado (`-module-name EXCrypto`
  → `EXCrypto.o`, CryptoKit)**, como o `build.sh`; a interface ObjC é o
  `EXCrypto.h` escrito à mão (**não há `WQFiles-Swift.h`/header gerado**).
  **Não** compila `WQShortcuts.swift`/gera `Metadata.appintents` (AppIntents
  são metadata opcional; `WQShortcuts.m` é Objective-C puro); **sem** `-Werror`,
  **sem** entitlements/App Group de device; assinatura ad-hoc de simulador
  (sem entitlements). Gera `build/simulator/ExternalIOS.app` com
  `CFBundleSupportedPlatforms = [iPhoneSimulator]` (senão o `simctl install`
  recusa). `actool` é best-effort para ícones/Launch; copia `Design/Icons`,
  `Design/UIIcons/*.png` → `$APP/UIIcons/` (`refresh.png` obrigatório), lproj,
  themes e release notes.
- [`scripts/simulator_smoke.sh`](scripts/simulator_smoke.sh) — escolhe um
  iPhone simulator (prefere **iPhone 16 em iOS 18.x**; ou `EXTERNAL_SIM_DEVICE`),
  boota (sem `erase` por padrão no CI), instala, lança, espera, tira
  screenshots e coleta logs/crash. Chamadas críticas do `simctl`
  (bootstatus/install/launch/screenshot/log show) têm **timeout portátil**
  (`run_timeout`: bootstatus 150s, install 120s, **launch 120s + 1 retry após
  5s (default; `EXTERNAL_SIM_LAUNCH_TIMEOUT`/`EXTERNAL_SIM_LAUNCH_RETRIES`)**,
  screenshot 25s, log show 45s etc.), esperam o **SpringBoard** no `launchctl`
  após o boot e imprimem timestamp — um boot/screenshot pendurado não fica
  15+ min; falha rápido com artefatos. O retry do `simctl launch` cobre o cold
  start do Simulator visto no run 50417963502 (primeiro launch sem mock com
  `rc=124` em 30s; mocks logo depois em <1s; app nem chegou a logar). Se o
  cliente estourar o timeout mas o app já estiver vivo (`launchctl list`), a
  passada segue como sucesso.
- [`.github/workflows/smoke-external-ios.yml`](.github/workflows/smoke-external-ios.yml)
  — workflow separado **Smoke EXTERNAL IOS (iOS Simulator)**, `workflow_dispatch`
  em `macos-15` (sem segredos, sem signing real, sem push/deploy), timeout 30min.
  O `build-external-ios.yml` de device permanece intacto.

### Como disparar (GitHub Actions)

`Actions` → **Smoke EXTERNAL IOS (iOS Simulator)** → **Run workflow**
(inputs: `wait_seconds` default `20` para a passada `login`; `mock_wait_seconds`
default `8`; `device` vazio = automático — prefere iPhone 16 em iOS 18.x;
`sim_arch` vazio = arquitetura do runner). O workflow força `EXTERNAL_SIM_ERASE=0`
(runner limpo; erase pode pendurar o CoreSimulator), `EXTERNAL_SIM_LAUNCH_TIMEOUT=120`,
`EXTERNAL_SIM_LAUNCH_RETRIES=1`, `EXTERNAL_SIM_VISUAL_PASSES=1` e tem timeout de 30min. O workflow:
1. localiza o fork (`build.sh` na raiz ou em `external-ios/`), imprime
   toolchain/runtimes/devices e roda `scripts/verify_external_ios.py`;
2. `bash scripts/build_simulator.sh 2>&1 | tee build/simulator-build.log`;
3. `bash scripts/simulator_smoke.sh 2>&1 | tee build/smoke-driver.log`;
4. publica o artifact **`external-ios-simulator-smoke-<run_number>`** (14 dias)
   e o resumo no job summary; o upload acontece mesmo em falha (`if: always()`).

> O workflow precisa estar em `.github/workflows/` na **raiz** do repositório.
> No fork onde `external-ios/` é a raiz, já está no lugar; num monorepo, copie
> `external-ios/.github/workflows/smoke-external-ios.yml` para a raiz. O smoke
> compila o working tree do commit disparado: dispare **antes/depois** do
> hotfix para comparar (o `summary.txt`/`environment.txt` mostram o commit).

### Passadas e artefatos

| Passada | Env (via `SIMCTL_CHILD_*`) | Objetivo |
|---|---|---|
| `login` | nenhuma | **Reprodução real**: simulador limpo, sem credenciais → Login; screenshots em 2, 5, 10, 20, 30 s (configurável por `wait_seconds`). |
| `mock-login` | `EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=login EX_DEBUG_STATIC_BG=1` | Login em modo debug (quando ios-core/ios-ui entregarem as envs). |
| `mock-home` | `EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=home EX_DEBUG_STATIC_BG=1` | Home com estado autenticado fake (8 cards/nomes/ícones), sem key real; captura os toggles **centralizados no card** (decisão final do usuário). |
| `mock-home-bottom` | `EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=home-bottom EX_DEBUG_STATIC_BG=1` | Home rolada ao fim (~0.9s/2.4s) para os 4 cards de baixo/toggles; `simctl` não faz swipe. |
| `mock-account` | `EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=account EX_DEBUG_STATIC_BG=1` | Aba Conta mock (key mascarada, device, rota, função ativa). |
| `mock-account-bottom` | `EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=account-bottom EX_DEBUG_STATIC_BG=1` | Conta rolada ao fim (após ~0.9s `setContentOffset`; design/QA): painel COMPATIBILIDADE (CTA carrier, diagnóstico) e rodapé Produto. `simctl` não tem swipe. |
| `mock-modal-injected` | `EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=home EX_DEBUG_STATIC_BG=1 EX_DEBUG_MODAL=injected` | Modal **INJETADO COM SUCESSO** real (função fake “HS ALTO”), sem chip “ARQUIVO VERIFICADO”/“verificado”, X dentro do card (task-38); não toca serviço/toggle/backup. |
| `mock-modal-restore` | `... EX_DEBUG_MODAL=restored` | Modal **DESATIVADO COM SUCESSO** (chip `ORIGINAL RESTAURADO`), body novo, X dentro do card; idem sem serviço real. |
| `mock-needs-carrier` | `EX_DEBUG_MOCK=1 EX_DEBUG_SCREEN=home EX_DEBUG_STATIC_BG=1 EX_DEBUG_ACCESS=needsCarrier EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT=1` | Home em **NeedsCarrier** sem auto-prompt: faixa “Acesso necessário” + CTA “Configurar acesso hotd0g”. Mock simulator-only. |
| `mock-needs-carrier-alert` | idem, **sem** `EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT` | Alerta automático “Configurar acesso hotd0g” (Agora não/Escolher pasta) após ~0.6s. |
| `mock-needs-kernel` | `... EX_DEBUG_SCREEN=home ... EX_DEBUG_ACCESS=needsKernel EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT=1` | Home em **NeedsKernel**: faixa “Acesso necessário” + “Ativar acesso kernel”; **não** roda kernel (simulador). |
| `mock-needs-kernel-account` | `... EX_DEBUG_SCREEN=account ... EX_DEBUG_ACCESS=needsKernel EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT=1` | Conta em NeedsKernel (topo): badge/estado kernel; o CTA/ROTA ficam abaixo da dobra (ver próxima passada). |
| `mock-needs-kernel-account-bottom` | `... EX_DEBUG_SCREEN=account-bottom ... EX_DEBUG_ACCESS=needsKernel EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT=1` | Conta rolada ao fim em NeedsKernel: badge, CTA power “Ativar acesso kernel”, ROTA `Kernel`/`kernel · iOS …` e diagnóstico kernel (design §15.12/15.14; cobre o gap do print de topo). |

Padrão **13 passadas** = 8 base (`login`, `mock-login`, `mock-home`,
`mock-home-bottom`, `mock-account`, `mock-account-bottom`,
`mock-modal-injected`, `mock-modal-restore`) + 5 de estado
(`mock-needs-carrier`, `mock-needs-carrier-alert`, `mock-needs-kernel`,
`mock-needs-kernel-account`, `mock-needs-kernel-account-bottom`). Os dois
blocos extras são opcionais e ligados por default:
`EXTERNAL_SIM_VISUAL_PASSES=0` desliga Home rolada + modais (sobram 5 base +
5 estado = 10); `EXTERNAL_SIM_STATE_PASSES=0` desliga os 5 estados. `EX_DEBUG_ACCESS`
(`needsCarrier`/`needsKernel`) e `EX_DEBUG_MODAL` (`injected`/`restored` são
lidos no mock; `EX_DEBUG_SCREEN=home-bottom`/`account-bottom` são env-only;
em device sem env nada disso roda e não há auto-run de kernel/bad_query no
simulador. `EX_DEBUG_MODAL` reutiliza o único presenter do `EXSuccessModal`
sem chamar serviço, toggle ou backup.

- As envs de debug são **simulador-only** (guardadas por `#if
  EXTERNAL_SIMULATOR` no app) e não usam key/token reais nem rede
  (`EX_DEBUG_MOCK=1` no EXSession; `EX_DEBUG_SCREEN=login|home|account` e
  `EX_DEBUG_STATIC_BG=1` no Root/MainTab). Elas foram implementadas no
  hotfix/v2; se um commit antigo não as tiver, as passadas mock apenas mostram
  o Login normal — sem erro; o `login` sem env já captura
  wordmark/card/campo/botão/footer e é a reprodução do usuário.
  `EX_SECURITY_STRICT_SIM=1` força os checks do `EXSecurityGuard` no simulador
  (por padrão o guard é bypassado no smoke, pois o simulador compartilha o
  filesystem do Mac).
- Layout do artifact:
  - `screenshots/login/screenshot-{2,5,10,20,30}s.png` (principal);
  - `screenshots/{mock-login,mock-home,mock-home-bottom,mock-account,mock-account-bottom,mock-modal-injected,mock-modal-restore,mock-needs-carrier,mock-needs-carrier-alert,mock-needs-kernel,mock-needs-kernel-account}/screenshot-*.png`;
  - `logs/<pass>/{launch.txt,launch-info.txt,app-log-show.txt,log-stream.txt,process-state.txt,launchctl-end.txt,ps-end.txt}`;
  - `logs/install.txt`; `crash/*.ips|*.crash` (últimos 30min do Simulator,
    incluindo `ExternalIOS*`); `environment.txt`, `device.txt`, `summary.txt`.
- `summary.txt` traz por passada `launch_rc`, `launch_attempts`,
  `launch_timeout_seconds`, `app_pid`, `alive_at_end`, `screenshots`,
  `screenshots_dir`; e `failed_passes`. `logs/<pass>/launch-attempts.txt`
  registra cada tentativa de launch; `process-state.txt` diz
  se o processo estava vivo em cada instante; `logs/<pass>/app-log-show.txt` e
  `log-stream.txt` trazem `EXTERNAL ...`/estado (sem segredos); crash logs
  ficam em `crash/`.
- **Como interpretar:** tela em branco/textos ausentes com `alive=yes` e sem
  crash → problema de UI/desenho (labels/cores/constraints; compare `login`
  real vs `mock-*`); `alive=no`/crash → ver `crash/` e logs; app preso em
  "Verificando acesso…" → logs de estado; o `login` sem env é o mais fiel ao
  usuário (nenhum mock).
- **Não há interação por toque** no script (o `simctl` não clica): modais e
  navegação manual não são exercitados; para Home/Conta usamos as envs mock.
  O smoke não substitui o teste no iPhone real.

### Rodar localmente no Mac (opcional)

```bash
bash scripts/build_simulator.sh
EXTERNAL_SIM_WAIT=30 bash scripts/simulator_smoke.sh
# screenshots em build/simulator-smoke/screenshots/<pass>/; resumo em summary.txt
open build/simulator-smoke/screenshots/login/screenshot-10s.png
```

Requisitos: Xcode completo + um runtime iOS para Simulator (`xcrun simctl list
runtimes`; se faltar, instale pelo Xcode). O script escolhe um iPhone
disponível (prefere iPhone 16/iOS 18.x) e não toca em dispositivo físico. No
CI o runner é limpo a cada run, então `EXTERNAL_SIM_ERASE=0` (default) evita
hangs de erase; localmente, use `EXTERNAL_SIM_ERASE=1` para zerar
Keychain/UserDefaults antes do boot.

### Troubleshooting do smoke

| Sintoma | Causa provável / correção |
|---|---|
| `nenhum iPhone simulator disponível` / `simctl list falhou` | Xcode sem runtime iOS de Simulator. Instale em Xcode → Settings → Components (ou `xcodebuild -downloadPlatform iOS`) e rode de novo; veja `environment.txt`. |
| Build simulator falha (`clang: error`, framework, `swiftc`/CryptoKit etc.) | O smoke compila `EXCrypto.swift` (Swift/CryptoKit) e linka `CryptoKit`; não compila `WQShortcuts.swift`/AppIntents metadata. Veja `build/simulator-build.log` no log do job; provável diferença de SDK/framework/`#if` do simulador — mande o erro ao infra/ios-core. `-Werror` não é usado aqui. |
| `simctl install` falha | Confira `logs/install.txt`; normalmente `CFBundleSupportedPlatforms` (deve ser `iPhoneSimulator` — o script ajusta) ou app incompleto/sem executável. |
| App fecha logo após o launch / `alive_at_end=no` | Veja `summary.txt`, `logs/<pass>/app-log-show.txt`, `crash/`; pode ser crash de runtime (não de build) — é exatamente o que o smoke quer capturar. |
| Screenshot preto/branco ou textos ausentes | Compare `screenshots/login/*` com `mock-*`; anexe `summary.txt`/logs ao reportar. Se `launch_rc=0` e `alive=yes`, o app abriu; o defeito é visual/estado. |
| `macro is not defined`/erro de `SIMCTL_CHILD_` | O env só é passado ao app via `simctl launch` (prefixo `SIMCTL_CHILD_`); o script já faz isso. `EX_DEBUG_*` só existe quando ios-core/ios-ui compilarem o modo mock. |
| Textos de `EXLabel` invisíveis (só ícones/superfícies/`UILabel` puro aparecem) | **Causa raiz (hotfix task-25, achada com o smoke 50415051218):** `EXLabel` declarava `lineSpacing` (e outros nomes) colidindo com o accessor **privado** `long long lineSpacing` de `UILabel`; o ABI mismatch (`CGFloat`/double vs `long long`) zerava a altura na layout e nenhum texto era desenhado. Corrigido renomeando todas as propriedades para `ex*` (`exLineSpacing`, `exTracking`, `exTextStyle`, `exUppercaseText`, `exMaximumScale`, `exBasePointSize`, `exPlainText`) e ajustando a UI (169 usos). **Não reintroduzir** nomes de propriedade/método em `EXLabel` que possam colidir com UIKit. |
| `Failed to boot`/timeout de boot | O script limita bootstatus a 150s e imprime timestamps; veja `environment.txt`/`simulator.log`. Rode com `device: "iPhone 16"` (ou outro iPhone/runtime iOS 18.x disponível), deixe `EXTERNAL_SIM_ERASE=0` (default do workflow); se persistir, o runner pode estar sem runtime iOS ou com CoreSimulator lento — tente de novo/outro device. |
| `login` com `launch_rc=124`, `app_pid=unknown`, `alive=no`, screenshots = Home do SpringBoard e `app-log-show.txt` ~88 bytes | **Cold start/flake do Simulator, não crash do app** (visto no run 50417963502: primeiro launch sem mock estourou 30s; mocks no mesmo build lançaram em <1s; sem crash/log do app). O harness atual usa launch timeout **120s**, **1 retry** após 5s, espera o **SpringBoard** após bootstatus e, se o cliente expirar mas o app estiver vivo, marca sucesso. `launch-attempts.txt` mostra as tentativas. Se persistir, re-dispare (ou rode `login` depois dos mocks); compare `app-log-show`/`crash/` para distinguir. |
| Step "Smoke no Simulator" demorou muito/pendurado | Versão atual tem timeouts por chamada (`run_timeout`) e `EXTERNAL_SIM_ERASE=0`; o run antigo (commit 4172a34) podia ficar no bootstatus/erase sem timeout. Veja os echoes `[HH:MM:SS] ...` para saber a fase; se falhar, o artifact inclui `environment.txt` e `simulator.log`. |
| Artifact não aparece | O upload é `if: always()`; se o build falhar antes de criar `build/`, o artifact pode conter só o log (`if-no-files-found: warn`). Veja os logs do job. |
| `EXTERNAL_SIM_ARCH=arm64` não inicia em Mac Intel | Simulador só roda binários da arquitetura do host; deixe vazio (auto) ou use `x86_64` em Intel. `macos-15` do Actions é arm64. |

## 5. Assinatura e instalação

> Regras de sandbox do motor WQ (App Group, hotd0g, worse_query, erros) estão
> em [`docs/sideloading.md`](docs/sideloading.md); aqui vai o resumo aplicado ao
> EXTERNAL IOS. O bundle/App Group são novos; não use o IPA/`source.json` do WQ
> Files original para instalar o EXTERNAL IOS.

### 5.1 Qual rota de acesso funciona em cada iOS

| iOS | Rota | O que a assinatura precisa | Onde instalar |
|---|---|---|---|
| **iOS 26.0–26.x e 27.0–27.3 beta 1** | `worse_query` (se houver App Group); senão/também `hotd0g` | App Group para worse_query (o nome que o signer entregar; o motor usa o que receber); hotd0g precisa de carrier em iOS 18/27 | AltStore, SideStore, Impactor, Sideloadly (pago), Feather/ESign (perfil com App Group), TrollStore onde suportado |
| **iOS 27.3 beta 2+** | `hotd0g` (worse_query foi corrigido) | `application-identifier` coerente com o bundle instalado; carrier em iOS 27 | mesmos signers; TrollStore/`.tipa` onde suportado |
| **iOS 15–18** (inclui **18.2.1**) | `hotd0g` | `application-identifier` coerente com o bundle instalado (obrigatório em iOS 16/17; TrollStore sem ele → 4097); carrier em iOS 18 (pasta em **No Meu iPhone**/iCloud; ver §5.1.1) | AltStore/SideStore/Impactor/Sideloadly, TrollStore (`EXTERNAL-IOS-trollstore.tipa`) onde suportado |
| **iOS 14 ou anterior** | não suportado | — | — |

- A rota é decidida pelo motor WQ e aparece na aba **Conta** do app
  (`worse_query`, `hotd0g` ou indisponível). Se não houver acesso, o app deve
  mostrar diagnóstico/erro — nunca fingir injeção.
- **hotd0g carrier (iOS 18 e 27):** com o iCloud Drive ativo o motor costuma
  achar um FileProvider sozinho; senão o app oferece escolher uma pasta em
  **On My iPhone** (via `UIDocumentPickerViewController` →
  `wq_hotdog_set_carrier_url`). A pasta é só um bookmark, não é lida. No
  EXTERNAL IOS siga o aviso na aba Início/Conta quando solicitado; se o
  seletor não aparecer, registre o bug.
- **Developer Mode:** iOS 16+ exige *Ajustes → Privacidade e Segurança → Modo
  Desenvolvedor* para apps assinados em desenvolvimento. Reinicie se pedido.
- **Conta gratuita Apple ID:** 7 dias de validade (o AltStore/SideStore renova)
  e no máximo 3 apps sideloaded ativos por dispositivo/apple ID.
- **App Group wildcard:** perfis `App ID: *` não carregam App Group. Se o
  signer não conseguir incluir o grupo, aparece “No App Group” e o
  worse_query fica indisponível; o motor cai para hotd0g (em iOS 18/27, precisa
  de carrier). Use AltStore/SideStore/Impactor ou perfil explícito com App
  Group. Em iOS 26/27 sem App Group, espere a rota hotd0g + carrier.
- **`application-identifier`:** em iOS 16/17, e sempre que hotd0g é usado, o
  `application-identifier` da assinatura precisa apontar para o bundle ID
  instalado (`TEAMID.com.apple.mobile.MobileHouseArrest`, ou
  `EXTERNAL000.com.apple.mobile.MobileHouseArrest` no `.tipa` do TrollStore). O
  `.ipa` padrão **não** leva esse entitlement justamente para poder ser
  re-assinado por qualquer ferramenta; quem assina deve manter o ID coerente.
  Signulous e similares: ativar **Match provisioning identifier**.

### 5.1.1 Onboarding no iPhone real — iOS 18.2.1 / rota hotd0g (passo a passo)

> Aplicável ao relato de iPhone real em **iOS 18.2.1**: nessa versão a rota
> local é **hotd0g** (não há `worse_query`). O hotd0g depende de dois pilares:
> **assinatura coerente** (`application-identifier`) e, no iOS 18,
> **carrier FileProvider** (uma pasta em **No Meu iPhone**/iCloud). O erro
> **4097** é falha de XPC local (`VoiceShortcuts`), não da API/key.

**Antes de instalar**

1. Escolha o artefato: no iOS 18.2.1 use o `EXTERNAL-IOS.ipa` **re-assinado**
   pelo seu signer (AltStore/SideStore/Sideloadly/Impactor/Feather/ESign etc.).
   O `EXTERNAL-IOS-trollstore.tipa` só serve onde o TrollStore é suportado
   (ele carrega `EXTERNAL000.com.apple.mobile.MobileHouseArrest`; não use esse ID fora
   do TrollStore). O IPA ad-hoc padrão não instala direto no iPhone.
2. **Identidade/app-id:** use um App ID explícito `com.apple.mobile.MobileHouseArrest`
   (evite perfil wildcard `*`). O `application-identifier` efetivo deve ser
   exatamente `<TeamID>.com.apple.mobile.MobileHouseArrest`, com o mesmo Team ID do
   certificado/perfil instalado. **Signulous:** marque *Match provisioning
   identifier*. Em AltStore/SideStore use o mesmo Apple ID/Team ID na
   re-assinatura; em Feather/ESign/Sideloadly confira os entitlements antes de
   instalar. Se o signer aceitar, inclua `com.apple.developer.siri`
   (`entitlements-hotd0g.plist`): desde a task-34 o **`.tipa` do TrollStore já
   leva Siri**; é o próximo teste se o app-id já estiver correto e o 4097
   persistir.
3. **Modo Desenvolvedor (iOS 16+):** Ajustes → Privacidade e Segurança → Modo
   Desenvolvedor; reinicie se pedido. Confie no perfil em Ajustes → Geral → VPN
   e Gerenciamento de Dispositivos (apps de desenvolvimento).
4. Instale o **Free Fire** (`com.dts.freefireth`) pela App Store e abra-o uma
   vez: o app precisa do container/arquivo `assetindexer` do jogo.
5. Tenha o app **Arquivos** disponível e crie/abra uma pasta em **Arquivos →
   No Meu iPhone** (pode ser a própria pasta **EXTERNAL IOS**, visível graças a
   `UIFileSharingEnabled`/`LSSupportsOpeningDocumentsInPlace`, ou uma pasta
   vazia criada para isso). Se "No Meu iPhone" não aparecer, ative o **iCloud
   Drive** (Ajustes → seu nome → iCloud → iCloud Drive / app Arquivos) e/ou
   crie a pasta em Arquivos → No Meu iPhone. Com iCloud Drive ativo o motor às
   vezes acha um FileProvider sozinho; a escolha manual da pasta é o caminho
   garantido. A pasta é apenas um **bookmark**: não é lida nem alterada pelo
   app.
6. Abra o EXTERNAL IOS e entre com a **key** (sem senha/IPv4). Na aba **Conta**
   confirme iOS 18.2.1, rota **hotd0g** e o estado de acesso/carrier.

**Configurar o carrier (quando a Início/Conta pedir "Acesso necessário"/"Configurar acesso")**

1. Feche o Free Fire. Na **Início**, toque em **Configurar acesso** (ou
   "Tentar novamente" depois de escolher a pasta).
2. No seletor de Arquivos (`UIDocumentPickerViewController`), escolha **uma
   pasta** em **No Meu iPhone** (não um arquivo): por exemplo `EXTERNAL IOS`
   ou uma pasta vazia criada para isso. O hotd0g do iOS 18 espera esse
   FileProvider local; a pasta não precisa ser a do app.
3. Confirme. O app guarda o bookmark via `wq_hotdog_set_carrier_url` (não é
   leitura de arquivos) e o banner deve passar para **"Acesso pronto"**.
4. Se o seletor não abrir ou o banner continuar em erro, veja `logs`/Conta e o
   checklist de 4097 abaixo; reabra o app depois de configurar.
5. Só então ative uma função na **Início** (com o Free Fire fechado) e confira
   a injeção/leitura. Se falhar, o app deve mostrar erro e reverter — nunca
   mostrar "INJETADO COM SUCESSO" sem acesso real.

**Erro 4097 / `VoiceShortcuts XPC interrupted` no iOS 18.2.1 — checklist**

- O sintoma é do **hotd0g local** (`NSCocoaErrorDomain 4097`, `VoiceShortcuts
  XPC interrupted`), não da key/API: login/`/me` podem estar funcionando e a
  rota local falhar. Verifique na ordem:
- **App-id/identidade:** `application-identifier` instalado deve ser
  exatamente `<TeamID>.com.apple.mobile.MobileHouseArrest`. Causas comuns: perfil
  wildcard `*`, Team ID diferente do perfil/certificado instalado, entitlement
  ausente, ou `EXTERNAL000...` (só `.tipa` TrollStore). Re-assine com o ID
  correto (Signulous: *Match provisioning identifier*; AltStore/SideStore:
  mesmo Apple ID/Team ID) e reinstale limpo.
- **Siri/entitlements:** se o app-id já bate e o 4097 persiste, re-assine com
  perfil que inclua `com.apple.developer.siri` (`entitlements-hotd0g.plist`,
  quando o signer aceitar) e reinstale.
- **Carrier:** confirme iCloud Drive ativo e/ou selecione uma pasta em **No Meu
  iPhone** pelo botão "Configurar acesso"; se a pasta foi apagada/movida,
  escolha de novo. Sem carrier o hotd0g não acessa o container.
- **Cache do sistema:** se o diagnóstico indicar `LaunchServices record: no`
  ou após trocar a assinatura, reinicie o iPhone e/ou reinstale o app; aguarde
  o SpringBoard estabilizar e tente de novo.
- **Ordem de teste:** (1) key/login ok? (2) Conta mostra `hotd0g`/iOS 18.2.1?
  (3) "Acesso pronto"/carrier configurado? (4) com Free Fire fechado, ativar
  função. Para suporte, capture a mensagem exata do app e os logs do
  dispositivo (sem key/token).

### 5.1.2 Rotas kernel e bad_query — fonte exclusiva 3105 (task-36/37, base 1.0.6/build 7)

A versão **1.0.6/build 7** usa **exclusivamente o 3105 / 3105-recente**
(`work/3105-recente/ThreeOneOSFive/`): **kernel/offsets/sandbox_escape e
bad_query são todos do 3105** (o 3106 **não** é usado como fonte nem há crédito ao 3106 por estes componentes). A decisão de rota é pelo iOS (e CPU,
no caso A10) em `EXDeviceInfo`; a rota aparece na **Conta**
(`kernel · iOS X · estado`, `bad_query · iOS X · estado`, etc.).

**Diagnóstico 1.0.5 (task-37, troubleshooting do A12/18.2.1):** além do
`kernel-debug.log`, o app grava `Documents/EXTERNALIOS/kernel-stdout.log` com
o stdout/stderr integral do 3105 durante a cadeia (valores de PCB/socket,
`kaddr isn't valid`, `getsockopt failed`, backtrace) e registra no debug log
`abort detail` (`what`/função/linha/endereço/errno), `proc_self trace` e os
offsets usados. Nenhuma lógica de exploit foi alterada nessa instrumentação.

| iOS | Rota principal | Observações |
|---|---|---|
| **17.0–17.7.x** (exceto A10) e **18.0–18.7.1** (inclui **18.2.1**) | **kernel** | Port do kexploit do **3105-recente/ThreeOneOSFive** (GPL-3.0). **Não auto-executa**: Home/Conta mostram “Acesso necessário” + “Ativar acesso kernel”; o toque abre a tela personalizada `EXAccessViewController` (intro “Liberar acesso” → “Ativando acesso…” → “Acesso ativado”/“Não foi possível ativar”; sem alerta nativo), e só após “Ativar acesso” o `EXSession -activateKernelAccessWithCompletion:` roda `kexploit_opa334 → proc_self → sandbox_escape → sandbox_access_is_active` em background, **1 tentativa por abertura**. Pode travar/reiniciar o aparelho se falhar. Não usa carrier. Falhou → fallback **hotd0g** (com carrier em iOS 18). |
| **A10 + iOS 17** | — (kernel recusado) | `EXKernelExploit unsupportedReason` explica; segue **hotd0g**. |
| **26.0–26.6.1** | **bad_query** | `bad_query` do **3105 / 3105-recente** (GPL-3.0). **Automático** (sem unlock/confirmação), sem carrier; `EXBadQuery probe`/grants por path. Falhou → fallback **worse_query** (se disponível) ou **hotd0g**. |
| **26.7–27.2 / 27.3 beta 1** | **worse_query** | Mantido (WQ Files), sem regressão. |
| **15/16, 18.7.2+, 27.3 beta 2+** | **hotd0g** | Mantido; carrier em iOS 18/27 (ver §5.1.1). |
| **Simulador** | nunca kernel/bad_query | `EXKernelExploit.m`/`EXBadQuery.m` são stubs `#if TARGET_OS_SIMULATOR || EXTERNAL_SIMULATOR`; `kexploit/*` e `exploit/bad_query.c` **não** são compilados no simulador. |

**MHA-C2 (bad_query, 3105):** `exploit/mcm_bridge.{h,m}` (cópia fiel do
3105-recente; SHA-256 `cd969890e82b1e75c920a7611d888accd9a2c4b42fd4b587147509d938b1252f`
e `1ecc334319183f57113f989699a8c4da309ae0cc8380dc2fcdd6186cf3c2477d`) é
compilado em objeto próprio (`MHA_BRIDGE_OBJECT`) e linkado; `EXMHA.m` (glob
`EX*.m`) o usa para ativar o container do Free Fire via
`MCMActivateContainerPath(2, "com.dts.freefireth", NO)` numa rota **bad_query**
(iOS 26.0–26.6.1). O hard check de bundle em `mcm_bridge.m:289` exige
`CFBundleIdentifier = com.apple.mobile.MobileHouseArrest` (por isso o app
inteiro mudou de bundle). Se o MHA-C2 falhar (bundle errado, MCM recusado,
simulador), o bad_query continua com POSIX+grants+metadata e cai para
worse_query/hotd0g; o kernel não usa MHA-C2. **Simulador:** `EXMHA.m` é stub
(`EXMHA_SIMULATOR`), `mcm_bridge.m` **não** é compilado; `build_simulator.sh`
não referencia MHA/mcm_bridge.

**Hotfix do crash “Ativar acesso kernel” (task-36):** no 3105 original,
`kexploit_abort()` fora da fase de exploit chamava `exit()`; um FAILURE()
durante `sandbox_escape()`/primitivas após `kexploit_opa334()` fechava o app.
O patch **`kexploit_run_guarded()`/`kexploit_last_failure_code()`** (em
`kexploit/kexploit_opa334.{h,m}`) arma um `setjmp/longjmp` para **toda a
cadeia** e converte o abort em código de erro negativo; sem guarda, o fallback
é `pthread_exit` (nunca `exit()`). `EXKernelExploit.m` roda a cadeia dentro de
`kexploit_run_guarded()` e usa `sandbox_access_is_active()` (a API 3105 **não
tem** `sandbox_probe_report`); falha → diagnóstico/fallback hotd0g, sem
fechar o app. `kexploit/PORT-NOTES.md` e `exploit/PROVENANCE.md` registram os
hashes finais e a modificação; os demais arquivos 3105 são cópia fiel.

**Build/composição (device):** `build.sh` compila `kexploit/*.m` em objetos
separados (`-O2 -fobjc-arc`, sem `-Werror`; exceções conhecidas de warnings;
**sem MGImageReader** — não usado, não existe nos fontes 3105), `exploit/bad_query.c`
em objeto próprio (`-Wno-error=sign-compare`), liga
`-framework IOKit -framework IOSurface` (sem `-lxpc`: no iOS o XPC vem do
libSystem/autolink) e inclui `-I kexploit -I exploit`; o restante do app
(`WQ*`/`EX*`) continua com `-Werror`. `EXKernelExploit.m`/`EXBadQuery.m` entram
pelo glob `EX*.m`. `scripts/build_simulator.sh` não menciona/compila
`kexploit`/`exploit` nem IOKit/IOSurface — só os stubs EX (18 `EX*.m`).

**Arquivos/proveniência (tudo 3105-recente/ThreeOneOSFive):**
- kernel: `kexploit_opa334.{m,h}` (cópia 3105 + patch task-36),
  `krw.{m,h}`, `kutils.{m,h}`, `offsets.{m,h}`, `sandbox_escape.{m,h}`,
  `vnode.{m,h}`, `xpaci.h`, `machine_info.h` (7 `.m`, 9 headers 3105;
  `EXKernelPolicy.h` é a única adição, política C); `kexploit/NOTICE.md` e
  `kexploit/PORT-NOTES.md`; créditos Dopamine/opa334, DarkSword,
  FilzaSlop/CrazyMind90, Regitela.
- bad_query: `exploit/bad_query.c/.h` (SHA-256
  `d119cd7343451d0909236c1f9258dd902323472bd47c9bc36a23aa19d70738a7` e
  `3c4bca13792b926d3336b0bf0673c59ffdc9a666bddd6da266575ef0328e1bc9`),
  `exploit/PROVENANCE.md`, `exploit/EXBadQueryPolicy.h`.
- **Atribuição:** `THIRD_PARTY_NOTICES.md` credita **3105 / 3105-recente** ao
  kernel e ao bad_query; **não** há crédito ao 3106 como origem (só menção
  negativa “não usado”, se houver).
- Políticas: `EXKernelPolicy.h` (17.0–17.7.x / 18.0–18.7.1 / 18.7.2+ recusado /
  A10 0x67CEEE93 + iOS 17 recusado); `EXBadQueryPolicy.h` (26.0–26.6.1).

**Limitações/validação:** o exploit kernel e o bad_query **só podem ser
validados em iPhone real**; nesta máquina/Mac/Simulador apenas compilamos
(objetos separados) e testamos política/estado/UI com mocks. O kernel pode
panic/reboot; use com o aparelho desbloqueado e sem chamadas/downloads; uma
falha cai em hotd0g. bad_query em iOS 26.0–26.6.1 também só se confirma em
device. O smoke de simulador cobre os estados visuais via `EX_DEBUG_ACCESS`
(`needsCarrier`/`needsKernel`) e o `mock-account-bottom`; **não** executa
kernel/bad_query.

### 5.1.3 UI 1.0.7 (task-38) e acesso uma vez + baseline (task-39)

**task-38 (1.0.7/build 8):** o `EXSuccessModal` injetado **não mostra mais** o
chip “ARQUIVO VERIFICADO” nem a palavra “verificado/verificada”; bodies:
“<função> foi injetado no Free Fire. Abra o jogo para aplicar.” e “O arquivo
original foi restaurado. O Free Fire voltou ao estado normal.”; o restore mantém
o chip `ORIGINAL RESTAURADO`. O **X** ficou **dentro do card** (`topAnchor =
card.top + 10`, `trailing = card.trailing - 10`, 44×44). Os **toggles** dos
cards ficam **centralizados no card** (`_toggle.centerYAnchor ==
self.centerYAnchor`, decisão final do usuário; antes estavam no tile do ícone e
chegaram a ser alinhados ao título na task-38, mas o pedido final foi centro do
card), com trailing -12; textos `Injetada`/“Ativa, injetada”. `EXAccount`
mostra `Injetada` no status da função (logs técnicos de injeção/restauração
“verificada” permanecem só em `wq_log`/erros). Verificador cobre esses pontos
+ hooks de smoke:
- `EX_DEBUG_MODAL=injected|restored` (mock + Home): apresenta o modal real
  0.8s após `viewDidAppear` com nome fake “HS ALTO”, **sem** chamar
  serviço/toggle/backup;
- `EX_DEBUG_SCREEN=home-bottom`: rola a Home ao fim (0.9s/2.4s) para os
  cards de baixo;
- `EX_DEBUG_SCREEN=account-bottom`: já existente (Conta rolada ao fim).

**task-39 (1.0.7/build 8):** o acesso é liberado **uma vez ao entrar**:
- kernel continua **explícito** (tela personalizada `EXAccessViewController`
  “Liberar acesso” → “Ativando acesso…” → “Acesso ativado” / falha amigável;
  sem alerta nativo/risco; 1× por abertura; 1 tentativa/launch); aos tocar num
  toggle com `NeedsKernel`, o app abre **direto** a mesma tela; após sucesso →
  `prepareAccess` → baseline → toggle. bad_query/worse_query/hotd0g seguem
  automáticos ao entrar;
- no **primeiro acesso Ready**, antes de qualquer toggle, cria o **baseline**
  do `assetindexer` (`Documents/EXTERNALIOS/backup/original.bin` + metadata),
  idempotente; falha de backup não derruba o acesso (diagnóstico/retry no
  apply);
- `_syncApplyFunction` usa sempre o baseline validado/reutilizado (não cria
  backup novo em cima de arquivo já modificado);
- **simulador/mock:** baseline é no-op em `EX_DEBUG_MOCK=1` e não toca
  `Documents/EXTERNALIOS/backup`; nenhum env novo; passadas mock atuais
  continuam iguais (sem auto-alerta/auto-run em `needsKernel`);
- **backup completo (decisão final do usuário):** no primeiro acesso, além
  do `assetindexer` original, o app guarda o **container inteiro** do Free
  Fire (pode ter vários GB; roda após Ready, em background/serial, com
  manifest/estado no backup); o restore ao desativar continua sendo **somente
  o `assetindexer` original** (restore total do container não é feito por
  padrão). Em simulador/mock o backup é no-op (não toca
  `Documents/EXTERNALIOS/backup`). Ver §5.1.4 (backup/restore) para o layout e
  manifest.

### 5.1.4 Backup completo do container + baseline do assetindexer (task-39, 1.0.7/8)

Layout em `Documents/EXTERNALIOS/backup/container/` (manifest + `files/…`).

Implementação em `EXInjector.{h,m}` (device real; **no-op no simulador/mock**).

**Quando roda.** No primeiro acesso Ready (`prepareAccess`): o
`_syncEnsureBaselineBackupForTarget:error:` cria/reutiliza o baseline do
`assetindexer` (`backup/original.bin` + `metadata.json`). O baseline é
enfileirado no `self.workQueue` (serial) **antes** de o completion de prepare ser
entregue — não segura o watchdog de 30 s (`EXSessionPrepareTimeout` inalterado) e
qualquer `apply`/`restore`/reconcile fica FIFO atrás dele. Depois dele,
`_startContainerBackupIfNeededForContainer:targetPath:baselineReady:` agenda a
cópia completa do container numa **fila dedicada**
`com.proxyremote.externalios.container-backup` (`QOS_CLASS_UTILITY`, serial), sem
bloquear prepare/apply/UI. Falha de backup nunca derruba o acesso (só
diagnóstico/log; o apply tenta o baseline de novo).

**Layout** (`Documents/EXTERNALIOS/backup/`, fora do container do jogo e nunca
incluído na cópia):
- `original.bin` + `metadata.json` — baseline do `assetindexer` (formato atual).
- `container/manifest.json` — manifest do backup completo;
  `container/files/…` — árvore copiada do container (relativa à raiz:
  `Documents/…`, `Library/…`, `tmp/…` etc.).
- `container.staging/` — cópia em andamento; só é promovida a `container/`
  depois de TODOS os arquivos e do manifest (tudo-ou-nada). Em falha é
  removida e o backup completo anterior (se havia) fica intacto.
- `archive/<data-hora>-<id>/container/` — backup completo anterior arquivado
  quando o container muda/o jogo atualiza (nunca apagado silenciosamente);
  `archive/<data-hora>-<id>/` também recebe o backup antigo do assetindexer
  via `EXArchiveBackupDirectory`.

**Manifest JSON** (sem SHA-256 por arquivo — seria GBs de hash/I/O; o hash do
original do assetindexer está em `assetindexer_original_sha1`): `version:1`,
`kind:"container"`, `completed:true`, `container_path`, `created_at`,
`completed_at`, `file_count`, `directory_count`, `symlink_count`,
`skipped_special`, `skipped_symlinks`, `total_bytes`, `copied_bytes`,
`source_bytes`, `free_bytes_at_start`, `assetindexer_target`,
`assetindexer_original_sha1`, `excluded:[".com.apple.mobile_container_manager.metadata.plist"]`.
O metadata plist do MCM na raiz do container é do sistema e não é copiado (iOS
recusa gravar esse nome); sockets/FIFOs/devices são contados em
`skipped_special`; symlinks são recriados quando legíveis (`skipped_symlinks`
se não). O `assetindexer` dentro de `container/files` é sempre o **original**
(copiado de `original.bin`), mesmo que um toggle seja aplicado durante a cópia.

**Cópia e idempotência.**
- Escaneia listando via `EX_syncListDir`/`EX_syncStatPath` (kernel, MHA,
  bad_query, worse_query, hotd0g), conta arquivos/dirs e soma bytes; checa
  espaço livre com `attributesOfFileSystemForPath:` (`NSFileSystemFreeSize`):
  exige `livre >= total_esperado + max(128 MiB, 10%)`; senão
  `containerBackupState = Failed` + diagnóstico de espaço, sem copiar.
- Arquivos regulares via `wq_copy_to_local(src, dst, &err)` (streaming em
  chunks, sem GB em memória; verifica que a origem não mudou; publicação
  atômica). Em `bad_query` sem MHA consome `[EXBadQuery grantPath:]` antes de
  cada arquivo e `releaseHandle:` depois. Kernel/MHA usam POSIX direto pelo
  mesmo helper.
- Progresso: `containerBackupState` (Idle/Scanning/Running/Completed/Failed),
  `containerBackupStatusText` (“Backup do container: em andamento (12/345
  arquivos, 1.2 MB)”, “concluído (N arquivos, X)”, “falhou — motivo”),
  `containerBackupDiagnostic`, `containerBackupManifestPath`,
  `containerBackupFileCount/TotalBytes/CopiedBytes`. `wq_log` registra 0 %, 10 %
  … 100 %.
- **Reuso:** manifest `completed:true` + mesmo `container_path` + mesmo
  `assetindexer_target` + mesmo `assetindexer_original_sha1` do metadata atual +
  `files/` existente → status “concluído (reutilizado)”, sem recopiar. Se o
  container mudou ou o jogo atualizou (baseline recriado → sha diferente), o
  backup antigo é arquivado e a cópia é refeita. Uma cópia em andamento não é
  duplicada (`_containerBackupInFlight`).
- Retry: além do prepare, `_syncApplyFunction` agenda
  `_startContainerBackupIfNeededForContainer:targetPath:baselineReady:YES` depois
  de reusar/criar o baseline (cobre falha de baseline no primeiro acesso). O
  apply **não** espera a cópia do container — ela roda na fila utility.

**Desativar/restaurar (decisão do lead/usuário, 1.0.7):** ao desativar uma
função o app restaura **somente o `assetindexer` original**
(`_syncRestoreOriginalForAsset` → `restoreOriginalForAsset:`), como antes; o
backup completo do container fica guardado como cópia de segurança (não
sobrescreve progresso/atualizações do jogo). A função
`- (BOOL)restoreContainerBackupWithError:` existe (valida manifest +
`wq_copy_contents(filesDir, containerPath)`) para uso futuro/manual, mas **NÃO é
chamada** por toggle/desativar/apply.

**Conta/diagnóstico:** a Conta anexa `containerBackupStatusText` ao rodapé de
compatibilidade (e o diagnóstico se Failed) e ao “Copiar diagnóstico” (status,
diagnóstico, manifest path); enquanto Scanning/Running a Conta atualiza o rodapé
a cada 1 s (limite 300 tentativas). **Simulador/mock:** `#if EXTERNAL_SIMULATOR`
→ baseline e backup do container são no-op; `EX_DEBUG_MOCK=1` não toca
`Documents/EXTERNALIOS/backup` e não mostra estado de backup; nenhum env
`EX_DEBUG_*` novo; passadas mock existentes inalteradas.

### 5.1.5 bad_query em iOS 26 com root grant -4 (task-40)

Em algumas builds **iOS 26.0–26.6.1**, `bad_query(root, create=true)` em
`/var/mobile/Containers/Data/Application` retorna **-4**: a query acha o
resultado, mas `container_copy_sandbox_token` vem NULL (sem token de sandbox).
O 3105 **não exige** esse grant do root; o fluxo correto é:

1. `EXBadQuery +probe` tenta o root grant; se `handle >= 0` → Active (root),
   como antes.
2. Se falhar (ex.: -4), **não desiste**: tenta **MHA-C2**
   (`[EXMHA resolveGameContainerPath]`, `MCMActivateContainerPath(2,
   "com.dts.freefireth", NO)`); se resolver o container → Active via MHA-C2
   (diagnóstico `bad_query ativo via MHA-C2 (root grant handle -4 …)`).
3. Se o MHA-C2 não resolver, tenta **`bad_query_list`** no root
   (`EXBadQueryRawListChildren` → `EXBQListRaw` + `EXBadQueryDynamicMaxInode`,
   sem exigir Active); se listar N>0 → Active via `bad_query_list`.
4. Só se root, MHA-C2 e `bad_query_list` falharem → Failed, com diagnóstico
   PT-BR `bad_query falhou no probe: root grant handle -4 … MHA-C2 não
   resolveu … bad_query_list: …` (**não** mais “iOS fora de 26.0–26.6.1”).
   `EXInjector` também faz retry `state==Failed && MHA disponível` →
   `tryActivateViaMHAWithReason:`; `findGameContainerPath`/metadata usa
   `EXBadQueryReadPOSIX`; `EXPathIsGameContainer` cai para `EX_syncReadPath`
   no worse_query. A matriz pura está em **`EXBadQueryProbePolicy.h`**
   (`ex_bad_query_probe_outcome`, testável em C; fora de `exploit/`, que
   permanece 3105 sem alterações).
5. **worse_query (26.7–27.2 / 27.3 beta 1):** `needsHotdogCarrier` já não o
   bloqueia; a descoberta por metadata/LS foi reforçada para o caso de
   `EXBadQuery` não estar ativo; sem regressão intencional. Se o usuário em
   26.7+ ainda reportar erro, pedir Conta→Copiar diagnóstico/logs.
6. **Simulador:** nada disso roda no sim (mock/sem container); o smoke não
   cobre iOS 26 real — validação do fix é no iPhone 26 do usuário.

### 5.2 AltStore / SideStore / FlekStore

1. Gere o `EXTERNAL-IOS.ipa` (§3 ou workflow) e baixe-o.
2. **AltStore/SideStore:** *My Apps → +* (canto superior) → escolha o
   `.ipa`; informe seu Apple ID e deixe o app assinar/instalar. Ou use a
   fonte própria (§ abaixo) quando houver Release pública.
3. **FlekStore:** instale pelo arquivo `.ipa` ou adicione a fonte JSON própria
   (quando publicada); assine com sua conta conforme o app.
4. Os signers costumam acrescentar o Team ID ao bundle ID e ao App Group
   (`…externalios.<TEAMID>`); o motor WQ usa o App Group que **receber**. Se a
   rota/App Group não funcionar, confira na aba Conta/diagnóstico e as regras
   de perfil da §5.1.
5. **Fonte JSON própria (opcional):** `source.json` na raiz do fork é a fonte
   antiga do **WQ Files** — não a publique como se fosse EXTERNAL IOS nem use
   `scripts/update_source.py` (ele ainda exige `Payload/WQFiles.app`,
   `WQFiles.ipa` e o bundle antigo). Use
   [`scripts/external-source.example.json`](scripts/external-source.example.json):
   copie para `external-source.json`, troque `OWNER/REPO`, `downloadURL`,
   `iconURL`, `size` (bytes do IPA), data e descrição; hospede em GitHub
   Pages/Gist/raw e adicione a URL no AltStore/SideStore/FlekStore. O
   `downloadURL` precisa ser público (Release/asset do GitHub, não o artefato
   temporário do Actions, que expira em 14 dias). O workflow atual **não**
   publica Release nem atualiza a fonte.

### 5.3 TrollStore (`.tipa`)

1. Use `EXTERNAL-IOS-trollstore.tipa` (§3.1), **não** o `.ipa` padrão.
2. Abra no TrollStore → *Install*; o TrollStore mantém
   `application-identifier = EXTERNAL000.com.apple.mobile.MobileHouseArrest` e o App
   Group.
3. Em iOS 16/17 o `application-identifier` é necessário para hotd0g; é por
   isso que o `.tipa` existe. Instalar o `.tipa` por cima do `.ipa` (ou
   vice-versa) mantém os dados.
4. Se o app instalar mas o acesso não abrir logo após instalar/jailbreak,
   reinicie o dispositivo (ou `uicache` em jailbreak) para o LaunchServices
   registrar o app. Veja “LaunchServices record: no” no §6.
5. TrollStore suporta versões específicas de iOS; o upstream testou
   iOS/iPadOS 15.8.8, 16.4.1/16.5, 17.7.11, 18.0.1 (TrollStore/TrollStore Lite).
   Em iOS 26/27 use um signer compatível (AltStore/SideStore etc.) conforme
   §5.1.

### 5.4 Feather / ESign / KSign / Signulous e outros signers

- Precisam de perfil com App Group para worse_query; perfis wildcard (`*`) não
  servem. Sem App Group, o motor cai para hotd0g (carrier em iOS 18/27).
- Preferir signer que mantenha `application-identifier` = bundle instalado.
  Signulous: **Match provisioning identifier**.
- Certificados corporativos: confiar em *Ajustes → Geral → VPN e Dispositivos*.
- Se o signer alterar o bundle ID para outro (`app.team...`) e o
  `application-identifier` não acompanhar, hotd0g é cortado (4097); ver §6.

## 6. Troubleshooting

| Sintoma | Causa provável / correção |
|---|---|
| `build validation failed: …` / `wrote` não aparece | Leia a linha do `fail`; rode `python3 scripts/verify_external_ios.py`; confira `Info.plist`, `build.sh` e `EX*.m` listados. O IPA anterior não é substituído. |
| `preflight failed` / `preflight runner missing` / testes `test_build.py`, `test_release_policy.py`, `test_update_source.py` falhando | É o preflight **antigo do WQ Files** (nomes/bundle antigos). Não é o gate do EXTERNAL IOS; o `build.sh` atual não o executa por padrão (`WQ_SKIP_PREFLIGHT` é no-op legado). Se você rodou o runner antigo manualmente, ignore para o fork; use `scripts/verify_external_ios.py`. |
| `xcrun: error` / `appintentsmetadataprocessor` não encontrado / `actool` ausente | Só Command Line Tools ou Xcode incompleto. Instale o Xcode completo, `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`, `sudo xcodebuild -license accept`, `xcodebuild -runFirstLaunch`. |
| Erro de `swiftc`/módulo `WQFiles`/AppIntents | `WQShortcuts.swift` precisa continuar compilando (`-module-name WQFiles`, `-import-objc-header WQShortcuts.h`, metadata) e `EXCrypto.swift` é um **módulo Swift separado** (`-module-name EXCrypto`, CryptoKit → `EXCrypto.o`), com interface ObjC `EXCrypto.h` escrita à mão (não há `WQFiles-Swift.h`). Veja o log do `swiftc`/`appintentsmetadataprocessor`. |
| `actool`/ícone falha | `icons/AppIcon1024.png`, `-dark.png`, `-tinted.png` precisam existir (o fork usa os três). Não é um problema de assinatura. |
| `build.sh` ainda gera/valida `WQFiles.app`, `WQFiles.ipa` ou `cz.kolbi.wqfiles` | Estado antigo do fork: execute o build atualizado (payload `ExternalIOS.app`, executável `ExternalIOS`, IPA `EXTERNAL-IOS.ipa`, TrollStore `EXTERNAL-IOS-trollstore.tipa`). O verificador acusa refs antigas. |
| `validate_app`/`bundle identifier does not match` | `Info.plist` e `build.sh` fora de sincronia (ou IPA antigo). Rode o verificador; regenere o IPA; confira `CFBundleIdentifier=com.apple.mobile.MobileHouseArrest`. |
| `signed app is missing required App Group` / `codesign` falha | `entitlements.plist` sem `group.com.proxyremote.externalios` ou build usando entitlements errado. Default: `entitlements.plist` (App Group, sem `application-identifier`); o `.tipa` é gerado automaticamente com `entitlements-trollstore.plist`. Só passe `WQ_ENTITLEMENTS=entitlements-trollstore.plist` se quiser que o IPA principal seja o TrollStore (normalmente não). |
| `EXTERNAL-IOS.ipa` não foi criado | Veja se o `build.sh` gravou em outro caminho (override `EXTERNAL_FINAL_IPA`/alias `WQFILES_FINAL_IPA`), se o diretório final existe e se o build terminou; o output padrão deve ser `EXTERNAL-IOS.ipa` na raiz do fork. Para o `.tipa`, confira `EXTERNAL_TROLLSTORE=1` (default) e se `entitlements-trollstore.plist` passou na validação. |
| `The application could not be verified` / “Untrusted Developer” / instalação recusada | IPA ad-hoc não instala direto: re-assine com AltStore/SideStore/FlekStore/Sideloadly/Impactor/Feather/ESign. Em certificado empresarial, confie em VPN e Dispositivos. |
| **“No App Group”** (rota worse_query indisponível) | O signer não incluiu o App Group ou usou perfil wildcard (`*`). Use AltStore/SideStore/Impactor ou perfil explícito com App Groups; no iOS 26/27 sem App Group o app usa hotd0g (precisa carrier). |
| **hotd0g sem conexão / erro 4097** (`VoiceShortcuts XPC interrupted`, `NSCocoaErrorDomain 4097`) — inclui **iOS 18.2.1** | `application-identifier` não aponta para o bundle instalado (ex.: `TEAMID.…` ≠ instalado, `*`, ou ausente) → assine com o ID correto; Signulous: *Match provisioning identifier*. `LaunchServices record: no` → reinicie o dispositivo/uicache. `.ipa` padrão no TrollStore → use `EXTERNAL-IOS-trollstore.tipa`. Se X=Y e record=yes, reinicie o dispositivo. **No iOS 18.2.1** confira também o carrier (pasta em **No Meu iPhone**/iCloud) e, se o app-id já bate, tente `com.apple.developer.siri`; passo a passo completo em **§5.1.1**. |
| hotd0g não acha a pasta no iOS 18/27 | Falta carrier FileProvider. Com iCloud Drive ativo costuma resolver; senão escolha uma pasta em **On My iPhone** quando o app solicitar (bookmark, não leitura) e tente de novo. |
| Rotas: app mostra “indisponível”/erro de acesso, mesmo com App Group | iOS 27.3 beta 2+ tem worse_query corrigido → hotd0g (e carrier em iOS 27); confira a rota na Conta; em iOS 15–18 só hotd0g; veja logs/diagnóstico e as regras do §5.1. |
| “Aguardando publicação” / card bloqueado | A função external está em manutenção ou sem asset. Admin/reseller: aba **EXTERNAL** → publique o asset (upload) e deixe `state=active`. As 8 funções nascem em manutenção/sem asset. |
| Login: key inválida/expirada/revogada / erro 401/403 | Confira a key no admin (status, validade, revogada) e digite sem espaços; o app EXTERNAL usa **somente key** (não pede IPv4). Erros em PT-BR; a key/token não devem aparecer em log. |
| Asset baixa, mas erro de SHA-1/tamanho ou “falha ao ativar” | Arquivo do backend divergente/corrompido ou interrupção de rede. O app deve mostrar erro, reverter toggle/backend e **não** mostrar “INJETADO COM SUCESSO”; tente de novo com rede estável e verifique o asset publicado. |
| Container do Free Fire não encontrado / sem permissão | Free Fire (`com.dts.freefireth`) precisa estar instalado e a rota de acesso funcionando (App Group/carrier). O app deve mostrar diagnóstico claro; não deve fingir injeção. |
| Ativação falha com Free Fire aberto / arquivo em uso | Feche o Free Fire antes de ativar/desativar; tente novamente. O backup original deve permanecer; nunca mostrar sucesso sem read-back verificado. |
| Toggle voltou sozinho / backend com função diferente | Houve falha em alguma etapa; o app reverte o backend quando possível. Confira a aba Conta (`/api/external/me`), a rota e a mensagem de erro; reabra o app para reconciliar. |
| App instala e abre em preto / não entra na UI | Build sem `EXRootController`/UI compilada, ou `main.m` sem a troca da factory; rode `python3 scripts/verify_external_ios.py` e confira se todos os `EX*.m` estão no `build.sh`. |
| Tela não preenche no iPhone Duo / SDK antigo | Esperado se o binário não foi estampado. O `build.sh` deve estampar SDK 27.1 quando o Xcode for mais antigo; veja `stamped SDK 27.1` e valide `vtool -show-build`. |
| CI falha só nos testes antigos / `test_build.py` | O workflow e o `build.sh` do fork não rodam esses testes; se você executou o preflight WQ manualmente, é esperado que falhem (nomes antigos). Suíte WQ é upstream; testes novos são `external-ios/tests/` e `proxyremote/tests/test_external_*.py`. |
| AltStore “Archive appears to be corrupt”/“data couldn't be read” | Baixe o IPA de novo (ou instale pela fonte); problema ocasional do signer, já visto no upstream. |

### 6.1 Como ver o diagnóstico do app

- Aba **Conta** do EXTERNAL IOS: rota de acesso, dispositivo, iOS/build, versão
  do app, função ativa/status da key.
- Em erro de ativação/desativação, o alerta em PT-BR deve dizer a etapa que
  falhou; se algo abrir errado, capture a tela/diagnóstico e o log do backend
  (`proxyremote`/nginx) **sem** a key/token.
- No console do Mac (Console.app → dispositivo), filtre pelo processo
  `ExternalIOS`; **não** deve haver key/token em NSLog. Se houver, é bug de
  segurança — reporte ao ios-core/lead.

## 7. Checklist de teste no iPhone (validação real — lead)

> Não há iPhone/Xcode nesta máquina Windows; este checklist é para o build
> final validado pelo lead num Mac/CI + dispositivo real. Marque cada item e
> anexe evidências (screenshots/gravações/logs sem segredos).

### 7.1 Build e instalação

- [ ] `python3 scripts/verify_external_ios.py` sem falhas (fonte e IPA).
- [ ] `EXTERNAL-IOS.ipa` e `EXTERNAL-IOS-trollstore.tipa` gerados; `unzip -l`
      mostra `Payload/ExternalIOS.app/ExternalIOS`, `Info.plist`,
      `Metadata.appintents/`, `Assets.car`.
- [ ] Info.plist do IPA: bundle `com.apple.mobile.MobileHouseArrest`, display
`EXTERNAL IOS`, exe `ExternalIOS`, versão `1.2.9` build `24`, minOS `15.0`.
- [ ] Assinatura ad-hoc com App Group `group.com.proxyremote.externalios`;
      `.tipa` com `application-identifier EXTERNAL000.com.apple.mobile.MobileHouseArrest`.
- [ ] Instalação por AltStore/SideStore **ou** TrollStore `.tipa` num iPhone
      compatível; Developer Mode ligado se necessário; app abre.

### 7.2 Login, Keychain, conta

- [ ] Primeira abertura sem sessão → tela de login EXTERNAL IOS (wordmark,
      partículas, campo key, botão, loading/erro; **não pede IPv4**).
- [ ] Login com key ativa → entra na Início; key e token salvos no Keychain
      (`AfterFirstUnlockThisDeviceOnly`), sem UserDefaults/NSLog.
- [ ] Fechar e reabrir o app → auto-login (token válido) sem digitar key.
- [ ] Reiniciar o iPhone e abrir → sessão/Keychain persistem (após primeiro
      desbloqueio).
- [ ] Key inválida → erro PT-BR claro; key expirada/revogada → erro/401/403 e
      não entra; loading some; sem crash.
- [ ] Conta: key (mascarada/completa), status, dias/validade/expiração,
      dispositivo (modelo + `utsname.machine`), versão iOS, build iOS
      (`kern.osversion`), versão/build do app, rota de acesso
      (`worse_query`/`hotd0g`/indisponível), função ativa.
- [ ] Logout → limpa Keychain/token, volta ao login, `/api/external/logout`
      invalida a sessão; reabrir não auto-logina.
- [ ] Nenhuma key/token em NSLog/UserDefaults/arquivos do app; logs do site
      (uvicorn/nginx) sem key/token em URL/body/log.

### 7.3 Funções (8) e injeção

- [ ] Início lista as **8** funções na ordem: HS ALTO; HS ALTO + ANTENA;
      HS PESCOÇO; HS PESCOÇO + ANTENA; HS PEITO; HS PEITO + ANTENA;
      BALA MÁGICA; BALA MÁGICA + ANTENA.
- [ ] Funções sem asset/manutenção aparecem bloqueadas com selo
      (“Aguardando publicação”/“Em manutenção”); com asset publicado ficam
      disponíveis.
- [ ] Só uma função ativa por vez; toggles exclusivos; durante a operação
      ficam desabilitados (sem concorrência).
- [ ] Antes de ativar: aviso para fechar o Free Fire; acesso ao container
      `com.dts.freefireth` detectado; erro claro se não houver.
- [ ] Com Free Fire fechado, ativar cada uma das 8 (ou ao menos uma de cada
      ícone/tipo): backend `POST /api/external/function` ativa; o app baixa o
      asset **RAW direto** (`GET .../asset?format=raw`, sem gzip/fileinfo/
      manifest) e confere SHA-1/tamanho; localiza o `assetindexer` no caminho
      confirmado `<container>/Documents/contentcache/Compulsory/ios/
      gameassetbundles/avatar/` (`assetindexer` ou `assetindexer.<hash>`;
      fallback de busca no container); guarda backup do original (caminho,
      formato, SHA-1) no app; `wq_write` in-place; read-back confere; modal
      **INJETADO COM SUCESSO** + **FECHAR**; toggle fica ON.
- [ ] Os bytes gravados no `assetindexer` são exatamente o RAW modificado
      baixado (o app não precisa recomprimir nem reescrever assetindexer/
      fileinfo/manifest); o backup original permanece intacto.
- [ ] Abrir o Free Fire e confirmar visualmente o efeito da função (HS/cabeça/
      peito/bala etc.); para cada asset publicado, o efeito corresponde.
- [ ] Trocar de função ativa: mantém o backup original, substitui pelo novo
      asset, modal **INJETADO COM SUCESSO**; backend/Conta mostram a nova.
- [ ] Desativar: restaura o arquivo original do backup, read-back confere
      SHA-1 do original, backend desativa (active_function null), modal
      **DESATIVADO COM SUCESSO** + **FECHAR**; Free Fire volta ao original.
- [ ] Fechar/reabrir o app com função ativa: reconcile com `/api/external/me`;
      se arquivo local divergir, reaplica ou sinaliza claramente — não mostra
      sucesso falso.
- [ ] Erros: sem rede, backend fora, key revogada/expirada, asset indisponível,
      container sem permissão, Free Fire aberto/arquivo em uso, falha de
      escrita/read-back → alerta PT-BR, toggle reverte, backend revertido
      quando possível, **sem** modal de sucesso.
- [ ] Após desativar, o `assetindexer` original é restaurado byte a byte
      (SHA-1 igual ao backup).

### 7.4 Rotas / iOS / aparência

- [ ] iOS 26/27 com App Group: rota `worse_query`; acesso a containers funciona.
- [ ] iOS 15–18: rota `hotd0g`; em iOS 18, se pedir carrier, escolher pasta em
      **On My iPhone** e tentar; rota passa a funcionar; em iOS 16/17 não pede
      carrier.
- [ ] iOS 18/27 com hotd0g sem carrier → app mostra diagnóstico/erro e oferece
      o seletor; não finge injeção.
- [ ] **iOS 18.2.1 (onboarding §5.1.1):** login → Conta mostra `hotd0g`;
      carrier configurado com pasta em **No Meu iPhone**/iCloud (bookmark);
      app-id `<TeamID>.com.apple.mobile.MobileHouseArrest` coerente (erro 4097);
      função ativa com Free Fire fechado; restaurar verificado.
- [ ] Sem App Group (signer wildcard) em iOS 26/27 → fallback hotd0g (+carrier)
      ou diagnóstico claro; não mostra sucesso sem acesso.
- [ ] Tela preta/branco, partículas, ícones; iPhone 390×844 e iPad: sem
      overflow, hit targets ≥44pt, Dynamic Type razoável; modais fecham;
      partículas não travam a UI.
- [ ] Backend/API v2: `/api/external/login` ECDH+AEAD; `/me`; `/function`;
      asset `format=raw` (envelope cifrado com `raw_sha1` hex/`raw_size`/`data`
      b64; **somente raw**); `/logout` assinado; 401/403/404/`device_mismatch`
      corretos; isolamento das 5 funções web; key `proxy_ios` não entra no
      external e key `external_ios` não entra no site/proxy.
- [ ] Admin/reseller: aba **EXTERNAL** lista as 8, upload/publicação e estado
      funcionam; funções web continuam intactas.

### 7.5 Logs limpos

- [ ] `journalctl -u pxr-api`/nginx/uvicorn: nenhuma key/token em URL, corpo
      de request ou log; apenas status/caminho.
- [ ] Console do iPhone: nenhum NSLog com key/token (nem em erro).
- [ ] App: nenhuma key/token em UserDefaults, arquivos do app ou logs; token
      só no Keychain.
- [ ] Capturas/screenshots compartilhadas sem key/token visíveis.

## 8. Como usar a API / credenciais (app)

- **Servidor:** `https://proxyios.online` (Let's Encrypt; sem ATS exception).
- **Login do app (security v2, desde 1.0.1/build 2; atual 1.1.0/build 14):** key do PROXY REMOTE (formato
  `XXXX-XXXX-XXXX`) **somente**, sem IPv4, mas **não é mais plaintext**:
  `POST /api/external/login` envia envelope **v2** (`v:2`, `key`, `product:
  "external_ios"`, `device`, `client_pub`, `client_nonce`, `ts`) e a resposta
  vem cifrada/autenticada (ECDH P-256 + HKDF-SHA256 + AES-256-GCM + HMAC),
  conforme [`EXTERNAL-SECURITY-CONTRACT.md`](EXTERNAL-SECURITY-CONTRACT.md).
  O app guarda `token`/`enc_key`/`mac_key` no Keychain
  (`AfterFirstUnlockThisDeviceOnly`), nunca em UserDefaults/NSLog; as chamadas
  seguintes levam `Authorization` + `X-EX-TS`, `X-EX-NONCE` (novo por request),
  `X-EX-SIG`, `X-EX-V:2`, `X-EX-BUILD:2`; respostas são decifradas; **sem
  fallback plaintext/v1**. Contrato de rotas/JSON: `EXTERNAL-CONTRACT.md`.
- **Endpoints do app (rotas; o envelope v2 está no security contract):**

  | Método | Rota | Uso |
  |---|---|---|
  | POST | `/api/external/login` | login v2 (key-only; envelope cifrado); ativa key pendente; gera token/keys |
  | GET | `/api/external/me` | sessão atual, funções, função ativa, asset (v2 assinado/cifrado) |
  | POST | `/api/external/function` | ativa (exclusivo) / `null` desativa (v2) |
  | GET | `/api/external/functions/{id}/asset?format=raw` | asset licenciado (v2: só `raw`; resposta cifrada com `raw_sha1` hex/`raw_size`/`data` b64 → bytes RAW na memória; gzip/outro formato → erro lógico `unsupported_format`) |
  | POST | `/api/external/logout` | invalida token/sessão (v2) |

- **Pré-requisitos para o app funcionar:** o backend no ar; a key ativa (não
  expirada/revogada); a função external escolhida com asset publicado
  (admin/reseller → **EXTERNAL** → upload + `state=active`); o app com acesso
  ao container do Free Fire (rota/carrier).
- **Credenciais:**
  - O **usuário final** só usa a key no app; não há senha/admin embutidos no
    app. Não coloque key, token, senha ou `.p12` no repositório, workflow,
    issues ou capturas.
  - **Admin/reseller** usam as credenciais do site (`https://proxyios.online/admin`
    ou `/reseller`) para gerar keys e publicar os assets external; isso é
    externo ao app.
  - O CI não tem segredos: só `GITHUB_TOKEN` automático com `contents: read`.
- **Teste rápido de API (terminal, sem gravar segredos em arquivo):**

  ```bash
  curl -sS https://proxyios.online/health
  # Login v2 NÃO é mais plaintext: um curl simples com {"key":...} não funciona.
  # O envelope exige ECDH P-256 + HKDF + AES-256-GCM + HMAC (X-EX-*); use o app
  # ou os testes de interoperabilidade do contrato EXTERNAL-SECURITY-CONTRACT.md.
  ```

- **Não use** `/api/user/login` (site, exige IPv4) para testar o app external:
  o login do EXTERNAL IOS é `/api/external/login` (key-only, sem IPv4, v2).
  Não envie key/token em logs, issues ou capturas; em builds v2 não há
  fallback plaintext/v1.

## 9. Escopo, créditos e limitações

- **Licença:** GPL-3.0; manter `LICENSE`, créditos ao WQ Files (kolbicz), hotd0g
  (lostfnm) e worse_query (forcequitOS) e avisos de terceiros. Este guia não
  substitui `LICENSE`.
- **Upstream:** README, `docs/sideloading.md`, `tests/` e `source.json` antigos
  permanecem como referência do WQ Files; nomes antigos (`WQFiles.app`,
  `cz.kolbi.wqfiles`, `group.cz.kolbi.wqfiles`, `WQFiles.ipa`) pertencem ao
  upstream e não ao EXTERNAL IOS.
- **Validação nesta máquina (Windows, sem Xcode/macOS/iPhone):**
  - `scripts/verify_external_ios.py` na fonte (v2 **1.1.0/build 14**):
    **223 checks OK, 0 falhas/avisos** (Info/entitlements/build/main/EX*/
    EXCrypto/CryptoKit/EXSecurityGuard/UIIcons/workflow/Siri no `.tipa`/
    `X-EX-V` protocolo × `X-EX-BUILD`/kernel+bad_query/políticas/guardas/
    hashes 3105). (Com os IPAs do
    dry-run de device 1.0.0 anteriores ao bump: 100 checks OK; o IPA v2 é
    validado no CI/Mac pelo build.sh, que confere o Info 1.0.7/8.)
  - YAML do workflow validado com PyYAML; `bash -n` e `shellcheck -S warning`
    limpos em `build.sh`; links/JSON do guia e da fonte de exemplo validados.
  - **Dry-run do `build.sh`** em Git Bash/Windows com toolchain macOS
    simulada (`xcrun`/`swiftc`/`clang`/`actool`/`vtool`/
    `appintentsmetadataprocessor`/`codesign`/`plutil`/`PlistBuddy`/`zip`):
    gerou `EXTERNAL-IOS.ipa` + `EXTERNAL-IOS-trollstore.tipa`, validou e
    publicou; cenários OK: padrão; `EXTERNAL_TROLLSTORE=0` com `.tipa` antigo
    (removido); `WQ_ENTITLEMENTS=entitlements-trollstore.plist` (IPA principal
    TrollStore + `.tipa` cópia); `EXTERNAL_FINAL_IPA` e alias
    `WQFILES_FINAL_IPA`; `EXTERNAL_PREFLIGHT_RUNNER` (sucesso, ausente e
    falha); **falha simulada do `codesign` do TrollStore** → rc=1, `.ipa` e
    `.tipa` sentinela anteriores preservados e nenhum temporário sobrando
    (publicação atômica).
  - **Smoke no simulador (task-27/32):** `bash -n` e `shellcheck -S warning`
    limpos em `scripts/build_simulator.sh` e `scripts/simulator_smoke.sh`;
    `smoke-external-ios.yml` validado com PyYAML. **Dry-run v2** em Git Bash
    com `xcrun`/`swiftc`/`clang`/`actool`/`PlistBuddy`/`codesign` falsos:
    build simulador OK (24 WQ + **16 EX** + main + **EXCrypto.swift →
    EXCrypto.o/CryptoKit**; target arm64-apple-ios15.0-simulator; Info
    `iPhoneSimulator` 1.0.1/2; actool OK; **51 ícones `UIIcons`** copiados,
    `refresh.png` presente). O smoke de 4 passadas (`login`, `mock-login`,
    `mock-home`, `mock-account`) foi validado em dry-run (fake `simctl`) antes
    do v2; o ciclo 1.0.4/5 tem **5 passadas base** (`login`, `mock-login`,
    `mock-home`, `mock-account` + `mock-account-bottom`, onde `EX_DEBUG_SCREEN=
    account-bottom` rola a Conta ao fim para CTA/diagnóstico/Produto; `simctl`
    não faz swipe) e, com `EXTERNAL_SIM_STATE_PASSES=1` (default), mais 4 de
    estado (`mock-needs-carrier`, `mock-needs-carrier-alert`,
    `mock-needs-kernel`, `mock-needs-kernel-account`) para os envs
    `EX_DEBUG_ACCESS`/`EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT`; o smoke real
    (Xcode/Simulator) é disparado pelo lead e os
    screenshots/logs reais ficam no artifact
    `external-ios-simulator-smoke-<run>`. **PNGs de shim (1×1) não são
    evidência visual.** O `build.sh` de device não foi alterado por infra.
  - **Runs reais no Simulator (lead):** `50415051218` (hotfix 4172a34) →
    4 passadas, 14 screenshots, app vivo, 0 crash nosso; textos ainda ausentes
    (causa raiz `EXLabel.lineSpacing` colidindo com accessor privado de
    `UILabel`; corrigido no commit e6282d1). `50417963502` (e6282d1, v2
    1.0.1/2) → build simulador OK; **mock-login/mock-home/mock-account com
    textos 100% visíveis, 0 crash, 0 warnings de Auto Layout**; **falhou só a
    passada `login`** por cold start do Simulator (`launch_rc=124` em 30s; app
    nunca executou; screenshots = SpringBoard; `app-log-show.txt` 88 B; mocks
    no mesmo build lançaram em <1s). Harness ajustado: launch 120s + retry +
    espera SpringBoard (retry validado em dry-run). **`50420211807` (b8a392b,
    harness novo) → SUCCESS:** 4 passadas, 10 screenshots, `failed_passes=none`;
    **`login` real `launch_rc=0`, `launch_attempts=1`, pid 7497, `alive=yes`**;
    screenshot-10s mostra o Login completo (EXTERNAL IOS, títulos, campo,
    Entrar, footer); logs `mostrando Login`/`probe background … carrier=1 rota
    hotd0g`; 2 crash logs são `TypeToSiriWidgetExtension` do sistema (nenhum do
    app). O build device 1.0.1(2) (`50419480795`) buildou com sucesso; a
    validação em iPhone real continua pendente. **Ciclo atual 1.0.4/5** inclui task-36 (kernel+bad_query+MHA-C2 3105-only,
    hotfix do exit, bundle MHA); **build device `50486705965` concluído com
    sucesso** — `EXTERNAL-IOS.ipa`/`EXTERNAL-IOS-trollstore.tipa` (1.0.4/5,
    bundle `com.apple.mobile.MobileHouseArrest`) validados localmente com
    `verify_external_ios.py --ipa` = **202 checks OK / 0 falhas** (164 fonte +
    38 IPA), além do `EXTERNAL-IOS-1.0.4.ipa` local; smoke 1.0.4/5 no
    simulador ainda não foi disparado/baixado nesta máquina. O exploit
    kernel/bad_query/MHA-C2 e o iPhone real continuam pendentes de validação.
  - **Dry-run final 1.0.4/5 (task-36 + MHA-C2):** `build_simulator.sh` OK com
    **24 WQ*.m + 19 EX*.m + main.m + EXCrypto (CryptoKit)**; Info
    `iPhoneSimulator` 1.0.4/5 com bundle **`com.apple.mobile.MobileHouseArrest`**;
    UIIcons/actool OK; `kexploit/*`, `exploit/bad_query.c` e
    `exploit/mcm_bridge.m` **não** são compilados no simulador (só stubs
    `EXKernelExploit.m`/`EXBadQuery.m`/`EXMHA.m`); `simulator_smoke.sh` OK com
    **9 passadas** (5 base + 4 de estado), bundle lido do Info.plist
    (`com.apple.mobile.MobileHouseArrest`), 9 screenshots de shim (1×1 falsos),
    `failed_passes=none`; verifier **164 OK**.
    **Risco de link device:** o kernel-ios compilou os 7 `kexploit/*.m` (3105
    + patch guard), `bad_query.c`, `mcm_bridge.m` e os `EX*.m` com
    clang/SDK iPhoneOS real; o **link final** (`-framework IOKit -framework
    IOSurface`, sem `-lxpc`; XPC via libSystem/autolink) e o bundle MHA
    (`application-identifier EXTERNAL000.com.apple.mobile.MobileHouseArrest`)
    só rodam no macOS/CI. Se o runner reclamar de link/bundle, capturar o
    erro exato. O exploit kernel/bad_query/MHA-C2 **não** pode ser
    executado/testado no simulador; a primeira execução real é no iPhone
    (risco de panic/reboot no kernel; MHA-C2 depende do bundle MHA).
  - **Dry-run final 1.0.7/8 (task-38/39):** `build_simulator.sh` rc=0 — **24
    WQ*.m + 19 EX*.m + main.m + EXCrypto/CryptoKit**, Info `iPhoneSimulator`
    1.0.7/8 bundle `com.apple.mobile.MobileHouseArrest`, UIIcons/actool OK;
    `simulator_smoke.sh` rc=0 — **12 passadas** (8 base: `login`, `mock-login`,
    `mock-home`, `mock-home-bottom`, `mock-account`, `mock-account-bottom`,
    `mock-modal-injected`, `mock-modal-restore` + 4 de estado), 12
    screenshots de shim (1×1 falsos), `bundle_id=com.apple.mobile.
    MobileHouseArrest` lido do Info, `failed_passes=none`; verifier **187 OK**;
    `bash -n`/shellcheck/PyYAML OK. `EX_DEBUG_MODAL`/`home-bottom` e os textos
    novos do modal/toggles-centro foram checados por código no verifier; os
    PNGs reais saem no smoke do lead (1.0.7/8). O backup do container é no-op
    no mock (sem “em andamento” eterno).
  - **Dry-run final 1.0.9/10 (task-43 + task-44 + Login P1):** **sem smoke** por
    ordem do usuário. `build_simulator.sh` rc=0 — **24 WQ*.m + 20 EX*.m + main.m
    + EXCrypto/CryptoKit** (inclui `EXAccessViewController.m`), Info
    `iPhoneSimulator` **1.0.9/10**, bundle MHA, actool/UIIcons OK; verifier
    **219 OK**; `bash -n`/shellcheck/PyYAML OK. Não houve screenshots/prints
    novos; a UI (overlay task-44, Login P1 e worse_query 27) é validada por
    código/estática + testes/dry-run; o build device/CI do lead fecha o ciclo.
  - **NÃO é build real:** `clang`/`swiftc`/`actool`/`codesign`/`vtool`/`simctl`
    eram falsos; não valida compilação real Objective-C/Swift (CryptoKit),
    UIKit, warnings `-Werror`, AppIntents/actool reais, assinatura real,
    instalação ou teste no iPhone/Simulator. O lead valida no Mac/CI +
    dispositivo real seguindo o checklist da §7 (e o smoke real no Simulator,
    §4.4). O build de device v2 também é validado pelo CI do lead.
  - Revisão estática do app/backend: endpoints e headers do `EXAPIClient`
    conferem com `/api/external/*` do backend (login key-only, Bearer, asset
    headers `X-*`, erros 400/401/403/404/409); fluxo final usa **RAW direto**
    (`format=raw`). Riscos/limitações estão no relatório da task-23 e §6.
  - A suíte antiga do WQ (`tests/run_all_tests.sh`) não foi atualizada (é do
    upstream); `source.json`/`scripts/update_source.py` também não foram
    adaptados ao EXTERNAL IOS (ver §5.2).
- Dúvidas de contrato: `EXTERNAL-CONTRACT.md`; detalhes do app/serviços:
  `EXTERNAL-README.md` (ios-core); design: `EXTERNAL-DESIGN.md`; QA:
  `proxyremote/TEST-REPORT.md` (seção EXTERNAL IOS).

---

## Apêndice A — revisão estática de build/CI (task-23)

Revisão independente do fork EXTERNAL IOS (sem macOS/Xcode/iPhone nesta
máquina). Evidências e achados:

**Conferido (todo o contrato de build):**

- `build.sh`: compila todos os `EX*.m` (serviços + UI, inclui
  `EXSecurityGuard.m`) via glob + lista de obrigatórios; mantém
  `WQShortcuts.swift` (`-module-name WQFiles`), metadata AppIntents,
  `actool`/ícones, `lproj`, themes/release notes, `vtool` stamp SDK 27.1;
  **security v2**: compila `EXCrypto.swift` como módulo Swift separado
  (`-module-name EXCrypto` → `EXCrypto.o`) com `-framework CryptoKit` e linka
  o objeto; interface ObjC é `EXCrypto.h` escrito à mão (**sem
  `WQFiles-Swift.h`/header gerado**); `EXCrypto.h/.swift`/`EXSecurityGuard.m`
  são obrigatórios; copia `Design/UIIcons/*.png` → `$APP/UIIcons/` (valida
  `refresh.png`), `Design/Icons` e Launch via Assets.car; valida
  `CFBundleIdentifier` (`com.apple.mobile.MobileHouseArrest`), `CFBundleDisplayName`
  (`EXTERNAL IOS`), `CFBundleExecutable` (`ExternalIOS`), **`1.0.7`/`8`**,
  `MinimumOSVersion 15.0`, Shortcuts, Assets.car, App Group,
  `application-identifier` TrollStore e ausência dele no IPA padrão; publica
  `Payload/ExternalIOS.app/ExternalIOS` em `EXTERNAL-IOS.ipa` +
  `EXTERNAL-IOS-trollstore.tipa`; preflight antigo do WQ removido.
- `Info.plist`: bundle/display/name/executable/versão/build/minOS corretos;
  `UIFileSharingEnabled`/`LSSupportsOpeningDocumentsInPlace=true`;
  `UIUserInterfaceStyle=Dark`; `UILaunchScreen` com `EXLaunchLogo`/
  `EXLaunchBackground`; sem `CFBundleDocumentTypes`/UT antigos; ícones
  `CFBundleIcons` atualizados pelo `actool`.
- `entitlements*.plist`: `entitlements.plist` = App Group novo, sem
  `application-identifier`; `entitlements-hotd0g.plist` = App Group + Siri;
  `entitlements-trollstore.plist` = `application-identifier`
  `EXTERNAL000.com.apple.mobile.MobileHouseArrest` + App Group + **Siri (task-34)**;
  nenhum resquício de
  `group.cz.kolbi.wqfiles`/`WQFILES000`.
- `main.m`: apenas `#import "EXRootController.h"` e a fábrica do root passa a
  retornar `[EXRootController new]` (UI antiga continua compilada, fora do
  root); `WQShortcuts.swift`/`WQShortcuts.h` não foram alterados.
- `Info.plist`/`build.sh`/`main.m` revisados contra o estado anterior do fork;
  o verificador acusa refs antigas (`Payload/WQFiles.app`, `$APP/WQFiles` etc.).
- Workflow YAML: `macos-15`, checkout, toolchain, verificador, build com
  `WQ_SKIP_PREFLIGHT=1`/`EXTERNAL_TROLLSTORE`, validação de estrutura e
  `codesign`, upload dos dois artefatos, permissões `contents: read`, sem
  segredos; sintaxe validada com PyYAML e caminhos conferidos.
- `scripts/verify_external_ios.py`: **223 checks** na fonte v2 (0 falhas/avisos;
  inclui EXCrypto/CryptoKit/EXSecurityGuard/UIIcons, Siri no `.tipa`, regressão
  `X-EX-V` protocolo 2 × `X-EX-BUILD` build, kernel/bad_query — arquivos,
  hashes 3105, políticas, guardas de simulador, sem auto-run, fallback e
  licenças); 100 checks com os IPAs
  do dry-run de device 1.0.0 anteriores ao bump; `scripts/external-source.example.json`
  JSON válido; links do guia resolvem.
- Integração app ↔ backend: endpoints/headers do `EXAPIClient` conferem com
  `/api/external/*` do backend; **security v2 (desde 1.0.1/build 2; atual 1.1.0/build 14)** passa a usar o
  contrato [`EXTERNAL-SECURITY-CONTRACT.md`](EXTERNAL-SECURITY-CONTRACT.md):
  ECDH P-256/HKDF/AES-256-GCM/HMAC via `EXCrypto.swift`/CryptoKit, requests
  assinadas (`X-EX-TS`/`X-EX-NONCE`/`X-EX-SIG`/`X-EX-V:2`/`X-EX-BUILD:2`),
  respostas cifradas, sem fallback plaintext/v1; `EXInjector` usa
  `format=raw` (RAW direto) e `EXSecurityGuard` faz os checks anti-debug (bypass
  no simulador por padrão; `EX_SECURITY_STRICT_SIM=1` força). O hotfix/QA
  estático do tester passou 26/26 no estado de hotfix; o v2 tem testes
  próprios (task-33) e build/execução real no CI/iPhone do lead.

**Achados de build/CI (reportados ao ios-core e corrigidos/revalidados):**

1. `.tipa` antigo permanecia na pasta com `EXTERNAL_TROLLSTORE=0`; e o `.ipa`
   era publicado antes de o `.tipa` ser validado (risco de artefatos
   inconsistentes em falha). Corrigido: publicação atômica dos dois (valida
   `.ipa` e `.tipa` em temporários e só então move); `EXTERNAL_TROLLSTORE=0`
   remove `.tipa` antigo. Revalidado no dry-run, inclusive falha simulada de
   `codesign` do TrollStore (rc=1, ambos os arquivos sentinela preservados,
   nenhum temporário sobrando).
2. Mensagem "legacy WQ preflight skipped" aparecia mesmo com
   `EXTERNAL_PREFLIGHT_RUNNER`; corrigido (`EXTERNAL_PREFLIGHT_RUNNER passed`
   quando usado; ausente/falho aborta; senão "skipped"). Revalidado.

**Riscos/limitações que permanecem (validação real obrigatória no Mac/CI +
iPhone):**

- Sem Xcode/macOS, **não** houve compilação real Objective-C/Swift; em
  particular `-Wall -Wextra -Werror`, imports/APIs UIKit, `actool`,
  `appintentsmetadataprocessor`, `vtool`, `codesign` e o linker só serão
  exercitados no Mac/CI. O dry-run com toolchain falsa valida o script e o
  empacotamento, não o código-fonte.
- Workflow Ações ainda não foi executado em `macos-15`; o Xcode do runner pode
  exigir ajuste de `runs-on`/`DEVELOPER_DIR` (o stamp 27.1 é automático).
- `*.tipa` não está no `.gitignore` upstream (sugestão: adicionar); não
  commitar artefatos.
- Suíte WQ antiga (`tests/run_all_tests.sh`, `test_build.py`,
  `test_release_policy.py`, `test_update_source.py`), `source.json` e
  `scripts/update_source.py` são do upstream e não foram adaptados; não são
  gate do EXTERNAL IOS.
- Assinatura real (perfil/App Group/application-identifier), AltStore/SideStore/
  FlekStore, TrollStore, carrier hotd0g, rota worse_query e o fluxo completo no
  iPhone dependem do lead (§7) — nenhum deles foi validado em dispositivo real.
### 5.1.6 Hotfix 1.0.8/9 (task-40 + task-42)

- **bad_query iOS 26.0–26.6.1:** root grant `-4` (sem sandbox token no root) não é mais fatal; `EXBadQuery probe` segue MHA-C2 → `bad_query_list` → só então Failed (diagnóstico correto). O kernel 3105 não mudou.
- **Login (P0):** `_loginButton` altura fixa 54 pt + `tightBottom` prioridade 700; corrige o botão gigante do Login minimalista.

### 5.1.7 Fix iOS 27 — worse_query 26.7–27.2 / 27.3 beta 1 + análise 3106 3.2.8 (task-43/task-41; 1.0.9/10)

**Sintoma:** 1.0.8/9 funcionou em iOS 26.0–26.6.1 (`bad_query` + MHA-C2, task-40), mas em **iOS 27** deu “não achou o container do jogo” com o Free Fire instalado. Em 26.7+ a rota é `worse_query` (App Group). O 3106 3.2.8 (fonte `work/3106/3106-main/ThreeOneOSSix/`, `exploit/worse_query.m` 41.868 B / 1.078 linhas, sha256 `0ea93420af0f3553f64c0f94dfbf64ff84af1c7bb941435351622f08fc02129f`) já tinha passado por isso (3.2.6 “iOS 27 grant hardening” e 3.2.8 cache deadlock); comparamos linha a linha com o nosso baseline `WQ Files 0.9.75`.

**Causas raiz corrigidas (task-43):**

1. **`lstat` era portão antes do grant.** `wq_grant_unchecked` retornava NO se `lstat` falhasse (só tentava hotd0g em EPERM/EACCES). Em 27.x `stat()` de caminho sem token pode ser recusado → a query **nunca rodava**. 3106 3.2.6 (`worse_query.m:772-784`): lstat nonfatal, loga e segue; o token é verificado depois (`WQTokenSatisfies` = lstat + open; `-8` se não abrir). Agora: `WQAccessGrantPolicy.h` (C puro) → `wq_grant_plan`; sem stat ainda tenta worse_query; pós-token `wq_grant_token_opens` exige lstat quando não havia stat; hotd0g depois só p/ recusa (EPERM/EACCES), nunca p/ ENOENT; `PreferHotdog` pergunta antes.
2. **Só 2 flags + preferência em memória.** 3106 3.2.8 (`worse_query.m:576-644`, `839-877`): **5 candidatos** `{0x8000000000, 0x0800000000, 0x4000000000, 0x1000000000, 0x0}`; preferência aprendida persistida; default 27+→0 (standard), 26.x→1 (alternative); walk **completo** (só termina com hit). Agora: `WQGrantFlagCandidates` na ordem do 3106; `NSUserDefaults` `wq.preferredQueryFlags.v<major>.<build>` (nosso: por major **+ build**; 3106 por major); candidato que emite e não abre = `-8` + release + próximo; learned que falha no walk = limpa; salva o índice que abriu. **Correção da revisão (task-41):** `-5` é ambíguo (cache não inicia **ou** `container_query_get_single_result` NULL = flag sem resultado); o walk só para em `-1/-2/-3/-4/-9` e segue em `-5` (após repair 1×), `-6`, `-7`, `-8` — igual ao 3106 (sem break).
3. **Descoberta no 27:** o app recusa o full inode scan (`EXWQFullScanDecline`) → o store LS nunca é descoberto; LS API recusada; grant no parent negado em algumas builds; 27.2+ xattr identifier e metadata plist root-only ilegíveis. 3106 `worse_query_identifier_paths()` (`worse_query.m:1003-1078`) / `ContainerStore.resolveAppContainerPath` (`ContainerStore.swift:93-135`): índice do containermanagerd (classes `{0,2,5,7,8,10,11,13}`, cap 4096/classe, TTL 60 s). Agora: `wq_container_identifier_map` (path→id), `wq_container_paths_for_identifier` (id→paths, exato + case-insensitive), `wq_container_path_has_identifier`, `wq_container_index_cached_count`; TTL 60 s; `wq_label_caches_invalidate` (geração) + `wq_reset_access_cache` + `wq_enumerate_invalidate` invalidam; `wq_container_label` usa o mesmo índice; `EXInjector._syncLocateContainerWithError` consulta `wq_container_paths_for_identifier(EXGameBundleID)` **antes** de LS/listagem e filtra por `ex_is_application_container_path` (só `/private/var/mobile/Containers/Data/Application/<UUID>`; `EXContainerDiscoveryPolicy.h`); `EXPathIsGameContainer` checa `wq_container_path_has_identifier` antes de xattr/LS/metadata.
4. **Cache swap (task-41):** o baseline já tinha `WQCacheSwapReset`/`WQCacheLockOpenForRepair`/`wq_reset_access_cache` + retry throttle 60 s no `-5`; adicionamos `WQCacheStateString` (3106 `worse_query.m:185-209`), **auto-repair** no `WQCacheSwapBegin` quando `WQCacheSwapRecover` falha (loga estado, `WQCacheSwapReset`, continua o swap; se reset falhar mantém erro → `-5`) e `WQSyncDirectory` após o unlink do marker no recover (3106:386-387).

**Arquivos e hashes (1.0.9/10):** `WQAccessGrantPolicy.h` `6e23be0b…` (6.432 B, novo); `EXContainerDiscoveryPolicy.h` `69aea571…` (3.091 B, novo); `WQAccess.m` `ff00d44f…` (246.661 B, era 235.259 B `eca9e6ce…`); `WQAccess.h` `38ee0b83…` (25.361 B); `WQAccessSafety.h` `b8acca92…` (40.258 B, task-41; era 33.913 B); `EXInjector.m` `8060f3eb…` (147.483 B); `EXDeviceInfo.h` `03139829…` / `.m` `3ab0a78c…` (`worseQueryDiagnosticText`); `EXAccountViewController.m` `956925ca…` (rodapé + Copiar diagnóstico com `worse_query:`); `EXBadQuery.m` `d0622c2d…` (31.123 B; só o fix do lead em `EXBadQueryDynamicMaxInode` — §21.6 do TEST-REPORT). Testes: `tests/test_external_ios_worse_query_27.py` `5f7b6c23…` (8), `tests/test_worse_query_3106.py` `e7166923…` (12+1 skip), `tests/WQAccessSafetyTests.m` `6fc41349…` (auto-repair + write probe ObjC).

**Diagnóstico novo (`wq_worse_query_diagnostic`, na Conta/Copiar diagnóstico e no `_failureDiagnostic`):**
`worse_query: iOS 27.0.1 (24A350) supported_os=YES patched=NO available=YES App Group=OK (group.com.proxyremote.externalios) rota=automatic flags=default 0 (standard) CM_index=123`.
Logs: `EXTERNAL: indice do ContainerManager: N caminho(s) no total, M para com.dts.freefireth`, `grant: lstat(…) falhou antes do grant … seguindo para o worse_query (3106 3.2.6: lstat não é portão)`, `grant: as … query flags funcionam neste aparelho …; preferência salva`, `grant: worse_query não abriu … flags [..] tentadas, último=.., lstat inicial=..`, `[wqfiles] App group: … (entitled: …)`. **Triage:** `App Group=NONE` → signer descartou o grupo (re-assinar preservando; wildcard/conta grátis/Sideloadly padrão não levam); `patched=YES` → 27.3 beta 2+/release é hotd0g + carrier (esperado); `CM_index=0` → anexar logs do índice; `CM_index>0` e falha → anexar a linha do grant (`lstat inicial=Operation not permitted` = caso 27.x; `-1/-2/-3/-4/-9` = infra/API/App Group/lock).

**Bundle MHA × App Group (task-41):** o IPA entregue tem, na **própria assinatura**, `CFBundleIdentifier=com.apple.mobile.MobileHouseArrest` **e** `com.apple.security.application-groups=[group.com.proxyremote.externalios]`; o `.tipa` tem `application-identifier=EXTERNAL000.com.apple.mobile.MobileHouseArrest` + grupo + Siri. No iOS não há regra “MHA não pode ter App Group”: é entitlement de assinatura. O “cannot carry an App Group” do 3106 (CHANGELOG:475) é limitação do esquema de assinatura deles (3105 era enterprise/wildcard; wildcard `*` e conta grátis não carregam App Group); por isso renomearam para `com.qingtang.3106` e removeram o guard MHA do `mcm_bridge` (changelog:389; `mcm_bridge.m:288-320`; MCM devolve caminho mesmo sem ativar token p/ não-MHA). **Decisão 1.0.9: manter bundle MHA + App Group (sem variante standard).** Se o diagnóstico mostrar `App Group=NONE`, re-assinar com perfil que preserve o grupo; a variante standard `com.proxyremote.externalios` + App Group (novo app id/Keychain/device.id, `.tipa` app-id, build constants, guard `exploit/mcm_bridge.m:289`/`EXMHA.isSupported`, perda da ativação MHA-C2 em 26.0–26.6.1 → só `bad_query_list`/POSIX) é decisão do lead e não foi feita.

**Limitações (1.0.9):** (a) **write probe/`wq_grant_ex` não integrado**: `WQPathOpens`/`WQPathWriteProbe`/`WQTokenSatisfies` já existem e estão testados em `WQAccessSafety.h` (porta 3106 `worse_query.m:648-724`), mas o `wq_grant` de leitura continua com `wq_grant_opens` (EACCES não fatal), o cache `gGrants` não re-verifica hit e `EXInjector` escreve por `wq_write`/grants; token read-only ainda pode passar; (b) **`worse_query_recover()`→reset no launch não portado**: `wq_app_group()` só chama `WQRecoverCacheSwapAtPath`; reparo ocorre no auto-repair do `Begin` ou no 1º `-5` (throttle 60 s) — o 3106 também reseta no launch via `SandboxAccess.prepare`/`worse_query_recover`; (c) sem `worse_query_forget_all` público p/ retry após EPERM/EACCES; (d) preferência por build (nosso) vs major (3106) — mais queries após update de build, sem herdar flag errada; (e) read path mantém semântica antiga de EACCES; (f) `CM_index=not built` possível se o diagnóstico rodar antes do índice; (g) **sem validação em iPhone real** (26.7–27.2/27.3b1) — pedir build exato + Conta→Copiar diagnóstico + como assinou; (h) 27.3 beta 2+ é hotd0g + carrier (patched, esperado).

**Testes/validação local (sem smoke, ordem do lead):** `verify_external_ios.py` **219 OK / 0** (estado 1.0.9/10); `test_worse_query_3106.py` **12 passed + 1 skipped** (matriz C `WQAccessGrantPolicy.h` via clang-repl, estáticos de auto-repair/write probe/walk `-5`, índice/invalidação, hash 3106, syntax-check do harness ObjC com SDK 18.6); `test_external_ios_worse_query_27.py` **8 passed**; `test_external_ios_static.py`+`test_external_ios_badquery_probe.py`+os dois acima **59 passed, 2 skipped**; `proxyremote/tests/test_external_ios_runtime.py`+`test_external_contract.py` **28 passed**. **Pendente no tester:** `tests/test_external_ios_kernel_policy.py` tem 4 asserções desatualizadas (versão 1.0.8, “3106 ausente” no THIRD_PARTY, alerta antigo do Home movido pela task-44 p/ `EXAccessViewController.m:498/530/598`) — não é regressão do fix. `WQAccessSafetyTests.m` só roda em macOS (syntax-check ok aqui). Detalhes completos (3106×baseline linha a linha, bundle, bad_query/`EXBadQueryDynamicMaxInode`, limitações, triage): **`proxyremote/TEST-REPORT.md` §21**; também `EXTERNAL-README.md` §3.3.

### 5.1.8 Overlay de ativação (task-44) + Login P1 (task-42) + dry-run 1.0.9/10

**task-44 — overlay de ativação (substitui o alerta nativo de risco):**
- Novo `EXAccessViewController.{h,m}` (design §15.16): card monochrome no estilo
  do app, estados **intro** (`LIBERAR ACESSO` · “Ativar acesso” · “Agora não” ·
  X), **ativando** (`ATIVANDO ACESSO` · spinner · sem X/botões/toques),
  **sucesso** (`ACESSO ATIVADO` · check · “Continuar”) e **falha**
  (`NÃO FOI POSSÍVEL
ATIVAR` · copy amigável · “Continuar”).
- Home (CTA “Ativar acesso kernel” e toggle com `NeedsKernel`) e Conta (CTA
  kernel) apresentam esse overlay; o **UIAlertController** “Ativar acesso
  kernel?” com texto de risco/reboot foi **removido** da UI de ativação.
  `wq_log`/diagnóstico técnicos continuam (Conta → Copiar diagnóstico).
- **1 tentativa por abertura**: o overlay chama
  `-[EXSession activateKernelAccessWithCompletion:]` **uma única vez**, somente
  após o toque explícito em “Ativar acesso”; nunca auto-executa nem repete.
  “Agora não”/X no intro cancela e limpa o toggle pendente; no sucesso, retoma
  `_pendingKernelToggleFunctionID` (`ex_resumeKernelToggleWithFunctionID:`).
  `access_refs` no verifier: `activateKernelAccessWithCompletion` só em
  `EXAccessViewController.m` + `EXSession.m`.
- Sem texto visível de “pode reiniciar”, “risco” ou “travamentos” na ativação
  (o alerta nativo saiu; o `hotd0g` e o “Sair da conta?” continuam com
  `UIAlertController` próprios, não-kernel).
- Testes/estática: `EXAccessStage*`, strings de estado, 1 chamada de ativação,
  ausência de `Ativar acesso kernel?`/“pode reiniciar”/“travamentos”, Home/Conta
  usando o overlay, pending toggle — checados no verifier.

**Login P1 (task-42, sobre o P0 de 1.0.8):**
- `_loginButton.heightAnchor == 54` required; o card é centralizado por
  `_cardCenterYConstraint` (initial `constant=400`, priority 999) calculado em
  `-viewDidLayoutSubviews`:
  `center = brandBottom + (frameHeight − brandBottom) / 2.0`, com clamp
  `center >= brandBottom + 24.0 + cardHeight / 2.0`; reset defensivo de
  `contentInset`/`contentOffset`; `contentView.bottom = card.bottom + 24`.
- Removidos `_stageView`, `contentHeightEqual` e `tightBottom` (o layout antigo
  que esticava o botão). Verifier exige o novo cálculo e a ausência dos
  antigos; o check antigo `tightBottom.priority < 750` foi substituído.

**Validação 1.0.9/10 (sem smoke, por ordem do usuário):**
- `scripts/verify_external_ios.py` = **223 checks OK / 0 falhas** (inclui
  task-43: `WQAccessGrantPolicy.h`, `EXContainerDiscoveryPolicy.h`, índice
  ContainerManager antes de LS, `lstat` não-fatal, 5 flags, `worseQueryDiagnosticText`,
  `worse_query` na Conta/diagnóstico; task-44; Login P1; task-40/42/38/39).
- Dry-run `build_simulator.sh` rc=0: **24 WQ*.m + 20 EX*.m + main.m +
  EXCrypto/CryptoKit**, Info `iPhoneSimulator` 1.0.9/10, bundle MHA,
  actool/UIIcons OK. **Sem `simulator_smoke.sh`/prints/testes repetitivos**;
  o build device/CI e a validação real ficam com o lead/tester.
- Testes locais (tester/ios26-3106/ios27-worse): worse_query 8 passed;
  `test_worse_query_3106.py` 12 passed + 1 skipped; estáticos 32 passed +
  1 skipped; `WQAccessSafetyTests.m` só macOS. `test_external_ios_kernel_policy.py`
  tinha asserts antigos do alerta/versão (tester atualiza — não é regressão).
- `THIRD_PARTY_NOTICES` atualizado: kernel/bad_query/MHA-C2 seguem
  **exclusivamente 3105**; as correções worse_query iOS 27 são atribuídas ao
  **3106 3.2.8** (GPL-3.0) e o texto de proveniência foi ajustado para permitir
  essa exceção sem aceitar 3106 como origem de exploit.

### 5.1.9 Hotfix 1.0.10 — iOS 27.2.1 (24B156): `CM_index=0`/`flags=default 0` → fallback MHA-C2 na rota worse_query (task-45)

**Relato real (1.0.9/10, iPhone 27.2.1 build 24B156):**
`worse_query: iOS 27.2.1 (24B156) supported_os=YES patched=NO available=YES App Group=OK (group.4585de141b4f6bbf.1) rota=automatic flags=default 0 (standard) CM_index=0` → “Não foi possível localizar o Free Fire (com.dts.freefireth)”, jogo instalado.

**Leitura do diagnóstico:** (a) `App Group=OK (group.4585…1)` = **remap do signer** (grupo derivado da conta, não o `group.com.proxyremote.externalios` das entitlements); `wq_app_group()` lê o entitlement dinamicamente e usou o grupo cujo container URL resolve — root/swap ok, não é bug (o 3106 também usa o grupo real dinâmico); (b) `flags=default 0` = `wq_preferred_flag_index()<0`, nenhuma preferência salva — a preferência só é salva quando **um token abre o alvo**; as tentativas foram no **root** `/var/mobile/Containers/Data/Application` (não grantable), não no container do jogo; (c) `CM_index=0` = o índice foi **construído** (senão diria `not built`) e `container_query_iterate_results_sync` nas classes `{0,2,5,7,8,10,11,13}` não produziu nenhuma entrada válida; (d) **causa do NoContainer:** índice CM vazio + store do LaunchServices nunca descoberto (o app recusa o full inode scan, `EXWQFullScanDecline` em `EXInjector.m:449/619`; em produção `wq_find_ls_store` só usa o path lembrado em `NSUserDefaults`, `wq_ls_test_daemon_search=NO`) + parent não listável + **o MHA-C2 só era chamado dentro de `else if ([EXBadQuery isActive])`** (`EXInjector.m:820-839` antigo) → em 27.2.1 nunca rodava.

**Por que MHA-C2 no 27.2.1 é o caminho certo (3106 3.2.8):** `ContainerStore.resolveAppContainerPath` (`ContainerStore.swift:93-135`) = LS snapshot → **`MCMActivateContainerPath(2, bundleID, false)`** → `worse_query_identifier_paths` → metadata scan; **sem gate de SO/backend**; também em `installedAppsFromAPI` (:180), `installedAppsFromMCM` (:262/275-323), `installedAppsFromMHACandidates` (:326-386). O 3106 é bundle **`com.qingtang.3106` (não-MHA)** e chama MCM mesmo assim: `mcm_bridge.m:292-360` removeu o guard MHA e tem **path-only fallback** (lease 0x900000000 falhou → `MCMContainerPathForIdentifier` 0x100000000 → `open(O_DIRECTORY)` ok → devolve path; “MCM itself does not require the caller to be MobileHouseArrest”). O nosso bundle **MHA** passa no guard 3105 (`exploit/mcm_bridge.m:289`) e `EXMHA.isSupported` é YES. O path do MCM é alvo válido do worse_query (a query mira o path via App Group classe 7/part 3/part-domain; o 3106 faz MCM path → `SandboxAccess.grant(path:)`). E com `[EXMHA isActive]`, `EX_syncListDir`/`EX_syncReadPath`/`EX_syncWritePath` já usam Foundation/POSIX (`EXInjector.m:126-133/156-165/185-191`), com fallback `wq_*` — a injeção pode funcionar só com o token MHA.

**Mudanças 1.0.10 (arquivos/hashes):**

- `EXInjector.m` `a7044f17…` (149.489 B; era `8060f3eb…`/147.483 B): `_syncLocateContainerWithError` → após índice CM vazio: `if ([EXMHA isSupported]) [EXMHA resolveGameContainerPath]` → valida `EXIsApplicationContainerPath` → `matches` → depois LS → listagem; log `EXTERNAL: container do Free Fire resolvido via MHA-C2 na rota worse_query: …`; `_failureDiagnostic` anexa `MHA-C2: active=YES/NO diag=…` e o bloco `worse_query:` passa a valer todo iOS ≥26 (inclui 27.3b2+ patched).
- `EXMHA.m` `870e7476…` (8.072 B; era 6.547 B): **path-only (3106 `mcm_bridge.m:312-338`)** — se `MCMActivateContainerPath(2, game, NO)` não resolve (lease/enum), tenta `MCMContainerPathForIdentifier(2, EXMHAGameBundleID, NO, &err)` e usa o path se tiver forma de app container; diagnóstico distingue “ativou via MCMActivateContainerPath” de “path-only, sem token; worse_query/POSIX seguirá”. `exploit/mcm_bridge.m` (3105) **intocado** (hash cobrado por `test_access_debug.py`).
- `WQAccess.m`/`WQAccess.h`/`WQAccessGrantPolicy.h`/`WQAccessSafety.h`/`EXContainerDiscoveryPolicy.h`: **inalterados** na 1.0.10 (mesmos hashes do §5.1.7 / TEST-REPORT §21).
- Bump 1.0.10/build 11 (`Info.plist` `55fbf2c3…`, `EXAPIClient.m`, `verify_external_ios.py` 220 checks; `EXDeviceInfo.m` `7d9e326c…`; `EXAccountViewController.m` `f101c042…`) — lead/infra.
- Testes: `tests/test_external_ios_worse_query_27.py` `238a5d17…` (34.147 B) → **11 passed** (+3 task-45: estático do bloco MHA-C2, simulação índice-vazio→MHA→sucesso, path-only/diagnóstico em EXMHA/_failureDiagnostic); `tests/test_worse_query_3106.py` (task-41) **12 passed + 1 skipped**; static+badquery+kernel_policy **46 passed + 1 skipped**; proxyremote runtime/contract 28 passed; **verify 220 OK / 0**.

**Limitações / 1.0.11:** (a) **sem device ainda** — se o MCM recusar lookup/lease para esta assinatura, o fallback não resolve; (b) `CM_index=0` sem causa fechada — hipóteses: enumeração restrita à assinatura (bundle MHA + grupo remapeado) ou falta de flags no iterate: `MCMEnumerateIdentifiersForClass` (`exploit/mcm_bridge.m:99-101`) usa `container_query_operation_set_flags(0x100000000)` + `set_part(0)`, o índice **não seta** — retry barato quando `count==0` + `cm_classes` no log; ressalva: 3106/WQ 0.9.75 não usam o índice no 27.2.1 (usam LS DB achado por scan — o 3106 enumera `InternalDaemon`+`System` via Pathleak 6–13 s e persiste o path, `ContainerStore.swift:572-666`; o nosso app recusa o full scan e não tem store lembrado → `wq_ls_container_paths` nil); (c) backup completo do container: `_syncCopyContainerFile` (`EXInjector.m:2318-2330`) usa `wq_copy_to_local` direto → pode falhar sob MHA-only (não-fatal; baseline/apply/verify usam `EX_sync*`); (d) path-only do EXMHA não faz `open` de verificação como o 3106 — valida pelo formato e deixa `EX_syncListDir`/`wq_list` falharem no loop de matches; (e) após sucesso MHA, `CM_index=0 flags=default 0` podem permanecer — esperado; (f) **instrumentação fina 1.0.11:** `wq_diag_*` (App Group `entitled/chosen/root/src`, `cm=api/path/id + c<class>:seen/accepted`, `last_grant=flags=[0:<code>{stage;token r/t/c/e}…]`), `lastMHAWorseQueryDiagnostic` (plano em `.tmp-task45/instrumentation-plan.md`); (g) **upstream:** 0.9.75 é a última release (18/12/2026 17:00Z; GitHub API) — **não existe 0.9.76+**; o README do WQ lista 27.2.1 testado via worse_query, mas usando o LS DB (scan), não o índice CM.

**Campo (1.0.10):** pedir ao usuário instalar 1.0.10 e mandar **Conta → Copiar diagnóstico** completo: deve conter `worse_query: … App Group=OK (…) flags=… CM_index=…` **e** `MHA-C2: active=YES/NO diag=…` (+ logs `EXTERNAL: container do Free Fire resolvido via MHA-C2…`, `[EXMHA] resolveu/ativou …`, `EXTERNAL: MHA-C2 nao resolveu…`, `indice do ContainerManager…`). `active=YES` + app funcionando = resolvido; `active=NO` com `lookup denied posix=…`/lease → 1.0.11 instrumenta; `MHA-C2 indisponível: bundle instalado é …` → signer mudou o bundle (MHA-C2 não roda); `App Group=NONE` → re-assinar; `patched=YES` → 27.3b2+ hotd0g/carrier. Detalhes/linhas/hashes: **`proxyremote/TEST-REPORT.md` §22**; `EXTERNAL-README.md` §3.3 (bloco 1.0.10).

### 5.1.10 Hotfix 1.0.11/12 (task-45): iOS 27.2.1 — fallback MHA-C2, path-only, 6º flag (Gester) e instrumentação

**Caso real (1.0.9/10, iOS 27.2.1 24B156):** `worse_query: supported_os=YES
patched=NO available=YES App Group=OK (group.4585de141b4f6bbf.1) rota=automatic
flags=default 0 (standard) CM_index=0`. O índice do ContainerManager veio
vazio, LaunchServices/full-scan estão indisponíveis e as 5 flags não abriram
o alvo; o app não chamava o MHA-C2 na rota worse_query. Correções (mantendo o
bundle MHA e o App Group; **sem variante standard**; `exploit/mcm_bridge.m`
3105 **intocado**):

- **1.0.10 (task-45):** após índice CM vazio, o `EXInjector`
  (`_syncLocateContainerWithError`) chama **`[EXMHA resolveGameContainerPath]`**
  antes de LS/listagem (container válido → route worse_query); log
  `container do Free Fire resolvido via MHA-C2 na rota worse_query`; diagnóstico
  de falha inclui `MHA-C2: ...`; `worse_query:` em todo iOS ≥26.
- **1.0.11:** `EXMHA` ganha **path-only** (`MCMContainerPathForIdentifier(2,
  game, NO, &err)` → flags `0x100000000`, sem token) quando o lease MCM
  (`MCMActivateContainerPath`) falha; o path é validado por formato de app
  container. Diagnóstico distingue “ativou via MCMActivateContainerPath” de
  “path-only, sem token; worse_query/POSIX seguirá”.
- **1.0.12:** **6º candidato de flag** `0x0000008100000000` (Gester, MIT, iOS
  27.2) em `WQAccessGrantPolicy.h` (`WQ_GRANT_FLAG_CANDIDATE_COUNT 6`; ordem
  após os 5 flags do 3106 3.2.8; default 27+→0, 26→1); **instrumentação de campo** no
  `wq_worse_query_diagnostic`: `appgroup: entitled/chosen/root/src`, `cm:
  classes/retry flags`, `last_grant: flags=[0:<code>{stage;token r/t/c/e}…]`;
  retry barato do índice CM com flags `0x100000000`/part 0; **fallback de
  cópia do container via MHA-C2**; bloco `MHA-C2: isSupported=YES attempted=…
  active=… diag=…` / `isSupported=NO attempted=NO active=NO` no diagnóstico;
  Conta/Copiar diagnóstico atualizados.
- **Verifier 223 OK** ganhou: `WQ_GRANT_FLAG_CANDIDATE_COUNT 6` + flag
  `0x8100000000` + `Gester`; instrumentação `appgroup/cm/last_grant`;
  diagnóstico `MHA-C2: isSupported...`; fallback de backup MHA-C2; checks
  task-43/44/42/40/38/39 preservados.
- **Docs/testes:** `THIRD_PARTY` inclui **Gester (MIT)** e segue kernel/bad_query/
  MHA-C2 em 3105 (worse_query 3106 3.2.8; 6º flag Gester); README hotfix
  1.0.10/1.0.11/1.0.12; `TEST-REPORT §22` (task-45) e `§23` (1.0.12);
  `test_external_ios_worse_query_27.py` 11+ passed; `test_worse_query_3106.py`
  12+1 skip; verify 223/0. Hashes: `WQAccess.m a3255ea1…`,
  `WQAccessGrantPolicy.h 9a679370…`, `EXInjector.m 8afa1762…`,
  `EXMHA.m 870e7476…`, `EXDeviceInfo.m 7d9e326c…`, `EXAccount… f101c042…`.
- **Limitações (1.0.12):** sem validação em iPhone 27.2.1 ainda; se o MCM
  recusar lookup/lease para esta assinatura, o path-only não resolve;
  `CM_index=0` sem causa fechada; write-probe/`wq_grant_ex` e reset no launch
  continuam pendentes; `27.3 beta 2+` é hotd0g/carrier (patched). Pedir ao
  usuário: instalar 1.0.12, `Conta → Copiar diagnóstico` completo; se
  `MHA-C2: active=YES` e o jogo abriu = resolvido; `active=NO` enviar
  `lookup denied posix=…`/lease.
- **Validação local 1.0.12/13 (sem smoke, ordem do usuário):** verifier 223 OK;
  dry-run `build_simulator.sh` rc=0 — **24 WQ*.m + 20 EX*.m + main.m +
  EXCrypto**, Info `iPhoneSimulator` **1.0.12/13**, bundle MHA, actool OK;
  `bash -n`/shellcheck/PyYAML OK. Sem prints/testes repetitivos; build device/CI
  fica com o lead.

**Detalhe de hashes/testes do lote 1.0.12/13 (snapshot pós-bump do lead, 15:16; ios26-3106):** `WQAccess.m` `a3255ea1…` (253.675 B), `WQAccess.h` `38ee0b83…` (inalterado), `WQAccessGrantPolicy.h` `9a679370…` (6.805 B), `WQAccessSafety.h` `b8acca92…` (inalterado), `EXInjector.m` `8afa1762…` (150.851 B), `EXMHA.m` `870e7476…` (inalterado), `EXDeviceInfo.m` `9aa4e558…`, `EXAccountViewController.m` `3a17ac1d…`, `Info.plist` `bc370690…` (1.0.12/13), `scripts/verify_external_ios.py` `678f076e…`, `THIRD_PARTY_NOTICES.md` `77cc896b…` (seção “Gester (MIT)”), `tests/test_external_ios_worse_query_27.py` `46128029…` (**12**), `tests/test_worse_query_3106.py` `47de1987…` (**12 passed + 1 skip**, ajustado p/ 6 candidatos/walk de 6), `proxyremote/TEST-REPORT.md` `a5f92bde…` (§23). **Suíte externa (7 arquivos: worse_query_3106, worse_query_27, static, badquery_probe, kernel_policy, access_debug, baseline_backup): 93 passed, 3 skipped; verify 223 OK / 0 falhas; kernel_policy 7/7.** Leitura dos campos novos (`appgroup:`/`cm:`/`last_grant:`/`MHA-C2: isSupported|attempted|active|diag`) em `proxyremote/TEST-REPORT.md` §23.3. `exploit/mcm_bridge.m` e `exploit/bad_query.c` (3105) intocados; `THIRD_PARTY` credita o Gester (MIT) só pela constante do 6º candidato.

## Apêndice D — BYPASS: nova aba independente (task-47, alvo 1.1.0/build 14)

**Pedido do usuário:** nova aba **BYPASS** no IPA EXTERNAL IOS —
**BYPASS HISTÓRICO** (atrasa 1–48 h o horário do histórico de login do Free
Fire), com **Baixar certificado** (CA do mitmproxy novo) e **Conectar**
(perfil VPN IKEv2 + certificado embutido + OnDemand), **serviço/projeto NOVO
e isolado** — não é o Proxy Remote, não usa `/api/external`, keys/licenças nem
o domínio antigo `remotebypass.xyz`. Servidor: task-46 (`bypass/`,
`TEST-REPORT §24`, deploy no VPS pendente de `VPS_PASS`/chave).

**Arquivos/aba.** `EXBypassViewController.{h,m}` (novo; UI + cliente HTTP
próprio, sem tocar `EXModels`/`EXAPIClient`) e `EXMainTabController.{h,m}`:
3 abas **Início · BYPASS · Conta** (BYPASS = **índice 1**, ícone `clock`,
decisão do lead; `EX_DEBUG_SCREEN=bypass` → 1, `account` → 2; tab bar
336×58). Sem `UIAlertController` na aba: estados/erros via `EXNoticeView`/
labels/toasts, Ajuda em card próprio (`COMO ATIVAR O BYPASS`). Símbolos:
`clock`, `minus`, `plus`, `checkmark.shield`/`shield`, `lock.fill`/`lock`,
`info.circle`/`info`, `exclamationmark.triangle.fill`, `arrow.clockwise`,
`xmark`, `house`, `person` (runtime allowlist: `minus`/`plus` são SF iOS 13+).

**Host/configuração (decisão final do usuário).** Base
`EXBypassServiceBaseURL` **vazia por padrão** → tela “Bypass em preparação”,
sem chamadas, botões desabilitados. **Host final: `https://proxyios.online`
com paths `/bypass/*`** — mesma VPS, mas **serviço novo e isolado** do Proxy
Remote (sem `/api/external`, sem keys do app; sem `bypass.proxyios.online`/
sslip/`remotebypass.xyz`). TLS/vhost `/bypass/*` entram quando o deploy
rodar; quando o infra confirmar, a constante vira `https://proxyios.online`
(paths continuam `/bypass/ca|profile|hours|status`). Override sem rebuild:
env `EX_BYPASS_BASE_URL` > Info.plist `EX_BypassBaseURL` > constante. Só
HTTPS (ATS padrão sem exceção; http rejeitado). Token novo do BYPASS:
`EXBypassServiceToken` (vazia no repo) / env `EX_BYPASS_TOKEN` > Info
`EX_BypassToken`; nunca logado nem em UserDefaults.

**Contrato (infra/task-46).**
- `GET /bypass/ca` (público) → `.mobileconfig` **CA-only**
  (`application/x-apple-aspen-config`, `filename="bypass-ca.mobileconfig"`);
  `GET /bypass/ca.crt` (opcional) → PEM. Botão usa `/bypass/ca` no Safari.
- `GET /bypass/profile` → `.mobileconfig` **único**
  (`filename="bypass-vpn.mobileconfig"`): CA VPN nova + CA MITM nova +
  identidade cliente PKCS#12 + payload IKEv2 com **OnDemand AlwaysConnect**.
  Exige token se configurado (`auth_required`): `X-Bypass-Token` **ou**
  `?token=<urlencoded>` (Safari não manda header; o app só anexa `?token=`
  a `/bypass/profile`/`/bypass/ca` quando há token, sem logar a URL).
- `GET /bypass/hours` (público) → `{"hours":2,"min":1,"max":48,
  "min_hours":1,"max_hours":48,"updated_at":…}`. `POST /bypass/hours` JSON
  `{"hours":N}` + `X-Bypass-Token` → 2xx `{"ok":true,"hours":N,"min":1,
  "max":48}`; fora da faixa → 400 `{"ok":false,"error":"…"}`.
- `GET /bypass/status` (público) → `{"ok":true,"service":"bypass",
  "version":"1.0.0","hours":2,"min_hours":1,"max_hours":48,"vpn_ready":true,
  "ca_ready":true,"profile_ready":true,"auth_required":true}`. **Sem**
  `vpn_connected`/`cert_installed` (estado local do iOS; **sem
  NEVPNManager**). `ok!=true`/`service!="bypass"`/timeout/base vazia →
  “em preparação”/“indisponível”, sem crash.

**Comportamento.** Stepper 1–48 h (default 2) com **auto-save debounce 450 ms**
(geração cancela timer antigo; `_savingHours` bloqueia taps durante POST);
resposta 2xx confirma/“✓ Salvo”; 400 mostra `error`; 401/403/5xx → aviso
inline e estado offline (refresh Recovery via status); base vazia → “Salvo
neste aparelho” (`EXBypassHoursLocal` em `NSUserDefaults` — único uso, não é
segredo). `GET status`+`GET hours` ao abrir/atualizar; estados
EM PREPARAÇÃO/VERIFICANDO/ATIVO/INDISPONÍVEL; `vpn_ready`/`ca_ready`/
`profile_ready` habilitam botões; `auth_required && token vazio` →
“Conectar” desabilitado + “Token do BYPASS ausente”. HTTP: `NSURLSession`
ephemeral, `timeoutIntervalForRequest=5 s`, resource 8 s, `no-store`,
`Accept: application/json`, só HTTPS, uma requisição in-flight, completions
na main; `dealloc` invalida sessão.

**Safari.** `UIApplication openURL:` (https) para `/bypass/ca` e
`/bypass/profile`; iOS sempre mostra confirmação. CA: instalar e confiar em
Ajustes → Geral → Sobre → Configurações de Confiança de Certificados. VPN:
instalar perfil → OnDemand conecta sozinho; se não, Ajustes → Geral → VPN e
Gerenciamento de Dispositivos → Conectar; para desconectar, remover o perfil.
**Sem NetworkExtension/NEVPNManager**, **sem** `-framework` novo no
`build.sh`, **sem** entitlement `com.apple.developer.networking.vpn.api` e
sem exceção ATS no Info.plist.

**Gates/limitações.** `verify_external_ios.py` ganhou
`check_bypass_task47` (base vazia/default, host proxyios.online+/bypass/*,
isolamento sem /api/external, paths, token query/header, HTTPS/Safari,
timeouts/ephemeral, status/hours, auto-save, aba índice 1, docs, ausência de
NetworkExtension/UIAlertController). Testes: `tests/test_external_ios_bypass.py`
(tester) + allowlist `minus`/`plus` no runtime. Sem smoke/prints (ordem do
usuário); **sem validação em device**; host/TLS/vhost dependem do deploy
(task-46). Bump alvo 1.1.0/build 14 fica com o lead.

## Apêndice E — BYPASS v2: NEVPNManager/IKEv2, `/bypass/roots` e botão vermelho `Desconectar` (task-49 / 1.2.0)

**Pedido do usuário (task-49, 19/12 ~16:05):** um **único perfil de
certificados** (as 2 CAs raiz juntas) em **“Baixar certificado”**; **“Conectar”
liga a VPN sozinho** pelo app (sem abrir Safari/instalar `.mobileconfig` de
VPN); quando conectada, o botão principal fica **vermelho “Desconectar”**;
estado real da VPN (antes “sempre INDISPONÍVEL” era o proxy bloqueando
`proxyios.online` com a VPN ligada — allow-host do mitmproxy corrigido).
**Substitui o fluxo do Apêndice D (task-47) no que conflitar** (Safari
CA-only/OnDemand, “sem NEVPNManager”).

**Arquivos/UI.** `EXBypassViewController.{h,m}` reescrita (~90 KB) +
`EXBypassVPNManager.{h,m}` (novo) + `EXTheme` com
`EXActionButtonStyleDestructive`/`EXTheme danger` (#FF453A) — botão
**`Desconectar`** vermelho; `EXMainTabController` mantém **Início · BYPASS ·
Conta** (BYPASS índice 1, ícone `clock`). `EXBypassRootsPath =
@"/bypass/roots"`; `/bypass/ca` ficou legacy (MITM-only, não é mais o botão).
Sem `UIAlertController` na aba: erros de VPN/API em `EXNoticeView`/toast
inline.

**“Baixar certificado” → `/bypass/roots` (Safari).** `GET
https://proxyios.online/bypass/roots` = **um** `.mobileconfig`
`bypass-roots.mobileconfig` (`BYPASS Certificados`, ~9,9 KB) com **2×
`com.apple.security.root`**: **BYPASS MITM CA** + **BYPASS VPN CA**, **sem**
PKCS#12/senha. Instalar e ativar a confiança das **duas** CAs em Ajustes →
Geral → Sobre → Configurações de Confiança de Certificados. Verificado no ar
(HTTP 200; `bypass/` + `TEST-REPORT §24`); `?token=` só se houver token (o
endpoint é público).

**“Conectar” → NEVPNManager (sem Safari).** `EXBypassVPNManager`:
- baixa `{base}/bypass/profile` **em memória** via `NSURLSession` ephemeral
  (15 s/25 s, `no-store`, sem cookies, só HTTPS), `X-Bypass-Token` header se
  houver token; `Accept: application/x-apple-aspen-config, application/xml…`;
- `NSPropertyListSerialization` no `.mobileconfig`: extrai
  `com.apple.security.pkcs12` (`PayloadContent` NSData + `Password`) e
  `com.apple.vpn.managed` → `IKEv2` (aceita `RemoteAddress` ou
  `RemoteIdentifier`; `LocalIdentifier` obrigatório);
- **decisão do lead (sem `SecPKCS12Import`/Keychain/`identityReference`):**
  `NEVPNProtocolIKEv2.identityData = p12Data` e
  `identityDataPassword = password`, `authenticationMethod =
  NEVPNIKEAuthenticationMethodCertificate` (props de `NEVPNProtocol.h`,
  iOS 8+);
- campos: `serverAddress`/`remoteIdentifier = proxyios.online` **do payload**
  (`RemoteAddress`), `localIdentifier = bypass-a3f5a553ebc9d79a.client`,
  `serverCertificateIssuerCommonName = BYPASS VPN CA`,
  `serverCertificateCommonName = proxyios.online`,
  `enablePFS = YES`, `deadPeerDetectionRate = High`,
  `useExtendedAuthentication = NO`, `disableMOBIKE` lido de
  `DisableMOBIKE` (payload = 0), `IKESecurityAssociationParameters`
  AES-256/SHA2-256/DH14/480 min, `childSecurityAssociationParameters`
  AES-256/SHA2-256/DH14/60 min; `onDemandEnabled = NO` e `onDemandRules = nil`
  no `NEVPNManager` (**o usuário liga/desliga pelo botão**);
- sequência: `[NEVPNManager sharedManager]` → `loadFromPreferences` →
  `protocolConfiguration` → `enabled = YES` → `localizedDescription = @"BYPASS
  VPN"` → `saveToPreferences` → `[connection
  startVPNTunnelAndReturnError:]`; `Desconectar` → `stopVPNTunnel`;
- **estado real** por `connection.status` + `NEVPNStatusDidChangeNotification`
  → `EXBypassVPNState`: `Unknown`, `Disconnected`, `Connecting`, `Connected`,
  `Disconnecting`, `Failed`, `Reasserting` (NEVPNStatusReasserting→
  Reconectando), `Unavailable` (simulador/NEVPNManager inutilizável).
  `refreshState` (alias `refreshStatus`) recarrega prefs/status; a notificação
  pública `EXBypassVPNStateDidChangeNotification` é postada na main thread;
  `connectWithBaseURL:token:completion:`/`disconnectWithCompletion:` também
  completam na main thread; `lastError`/`lastErrorText`/`statusText`/
  `isConnected`/`isBusy` para a UI;
- **erros inline** (sem alerta): base vazia “Serviço BYPASS em preparação.”;
  401/403 “Token do BYPASS ausente ou inválido…”; 404/5xx “Serviço BYPASS
  indisponível (HTTP N)…”; plist/perfil inválido/incompleto;
  `NEVPNErrorConfigurationInvalid/ReadWriteFailed` → dica de entitlement
  Personal VPN; `startVPNTunnelAndReturnError` falhou; **simulador** →
  `Unavailable` + “VPN indisponível no simulador…” (compila e não crasha).
  Há proteção de geração (`_operationGeneration`): `Desconectar` durante o
  download cancela o `NSURLSessionDataTask` e invalida a tentativa antiga;
  `load/save` que falham voltam para `Failed` com `lastError`.

**Estado em dois blocos independentes.** A UI mostra strip **VPN** próprio
(DESCONECTADA/CONECTANDO/CONECTADA/DESCONECTANDO, spinner/power/check) e o
painel **SERVIÇO** (ATIVO/EM PREPARAÇÃO/VERIFICANDO/INDISPONÍVEL) por
`/bypass/status`. **A VPN não depende de `/bypass/status`/`vpn_ready`**: se
o status falhar com a VPN ligada, strip + botão vermelho `Desconectar`
continuam; só base vazia impede baixar o perfil. `EXBypassVPNStateConnected` →
`Desconectar`; `Connecting`/`Reasserting` → “Conectando…”/loading e botão
desabilitado; `Disconnecting` → “Desconectando…”/desabilitado;
`Disconnected`/`Failed`/`Unknown` → “Conectar”.

**Build/entitlement.** `build.sh` (device) e `scripts/build_simulator.sh`
linkam **`-framework NetworkExtension`**; `entitlements-trollstore.plist`
(device **EXTERNAL-IOS-trollstore.tipa**) recebe
**`com.apple.developer.networking.vpn.api = [allow-vpn]`** (Personal VPN).
`entitlements.plist` (IPA padrão/AltStore/SideStore) e
`entitlements-hotd0g.plist` (perfis Siri de terceiros, sem Personal VPN)
ficam **de propósito sem** o entitlement — o app mostra o erro do
NEVPNManager inline nesses builds; o caminho suportado para “Conectar” é o
`.tipa` no TrollStore. `Info.plist` (1.1.1/15+; atual **1.2.0/16**) já traz
`EX_BypassBaseURL = https://proxyios.online` e `EX_BypassToken` (novo token só
do BYPASS; nunca logado; constante-fonte `EXBypassServiceBaseURL` segue `@""`
→ fallback “EM PREPARAÇÃO”); `EX_BypassBaseURL`/`EX_BYPASS_BASE_URL` e
`EX_BypassToken`/`EX_BYPASS_TOKEN` continuam como override; paths
`/bypass/{roots,ca,ca.crt,profile,hours,status}`; sem `/api/external`/Proxy
Remote/sslip/`bypass.proxyios.online`; só HTTPS/ATS padrão. **Sem
`NEVPNManager`/`NetworkExtension` não era permitido na 1.1.0 (task-47); agora
é o caminho principal (task-49).**

**Gates/limitações.** `verify_external_ios.py`: `check_bypass_task47`
atualizado (paths + roots; removidas as asserções “sem NetworkExtension/
entitlement”) + novo **`check_bypass_vpn_task49`** (API/estados do manager,
`identityData`/`identityDataPassword` e **não** `SecPKCS12Import`/Keychain,
campos IKEv2/NEVPNManager, roots na UI, botão Destructive/danger, VPN separada,
`-framework NetworkExtension` nos dois builds, `allow-vpn` no trollstore,
README/BUILD). Baseline anterior task-47: verify 242 OK, static 32+1 skip,
runtime 15, `test_external_ios_bypass.py` 11 (v2). **Versão 1.2.0/build 16**
(bump do lead feito); `Info.plist` já em 1.2.0/16. Sem smoke/prints;
**sem validação em device**; risco aberto: TrollStore/iOS pode não honrar o
entitlement Personal VPN — nesse caso o erro aparece inline como
`NEVPNErrorConfigurationReadWriteFailed/Invalid` (diagnóstico no alerta) e o
restante da aba segue; TLS pinning do jogo e funcionamento fim-a-fim do
histórico continuam sem teste em device.

## Apêndice F — task-50: falha de escrita no iOS 26.7.1 / `writeError` no diagnóstico (1.2.1/17)

> **1.2.2/build 18 (task-51):** o apply no kernel agora busca pelo **nome exato** `asset.filename` (`assetindexer.dPZCmLmuumo4oaLW5H6oNbHz1EI~3D`); candidato `assetindexer*` diferente nunca é aceito. `EXExpectedAssetIndexerFilename`/`EXIsExactAssetIndexerName`, verificação no cache e no scan, log `candidato EXATO` e erro explícito se o nome exato não existir.

**Campo (1.2.0/16, iOS 26.7.1 23H30, iPhone 11, rota worse_query):** grant OK
(`last_grant … flags=[2:4{cache-begin-ok;f2 r=1 t=1 c=4 e=2}] hit=2
handle=4`), backup do container OK, apply falha em `EXInjector.m` com
`Não foi possível gravar o arquivo do jogo. Feche o Free Fire completamente e
tente novamente.` Causa provável (fundamentada no código; a confirmar no aparelho): `wq_grant` valida só leitura e cacheia
o candidato 2 (read-only); `wq_write` abre `O_RDWR` e recebe `EPERM`; os
helpers `WQPathWriteProbe`/`WQTokenSatisfies` (já em `WQAccessSafety.h`) não
estavam integrados à escolha/cache de token.

**Fix primário — WQAccess (task-50, ios26-3106; ios-core NÃO edita esses
arquivos/tests):** nova `BOOL wq_grant_write(NSString *path)` em `WQAccess.h`
(sem mudar assinaturas de `wq_write*`). `wq_mutation_open` usa-a quando o open
tem escrita (`O_RDWR`/`O_WRONLY`; `wq_write*`, `wq_write_from_file*`,
`wq_replace_file_from`). Com handle cacheado, valida com
`WQTokenSatisfies`/`WQPathWriteProbe`; token read-only sai do cache (sem
liberar antes), caminha candidatos com write probe e cacheia o write-capable;
se nenhum passar, restaura o handle de leitura e retorna NO (fallback
`wq_grant` para leitura). Rotas não-worse_query (17/18/hotd0g/27.3b2+)
seguem o caminho antigo. Instrumentação: `wq_diag_set(@"last_write", …)`
anexado ao fim de `wq_worse_query_diagnostic()` e
`NSString *wq_write_grant_diagnostic(void)` para o app.

**Diagnóstico no app (ios-core):**
- `EXInjector.lastWriteDiagnostic` (readonly em `EXInjector.h`; readwrite na
  class extension) + forwarding `EXSession.lastWriteDiagnostic`. Gravado por
  `ex_recordWriteDiagnosticForStage:target:error:result:rollbackError:` em
  **toda** falha de write do apply (3 resultados: `alvo_intacto`,
  `restaurado`, `rollback_falhou`) e do restore (`alvo_intacto`,
  `estado_anterior_mantido`, `rollback_falhou`). Formato:
  `write: etapa=apply alvo=assetindexer rota=worse_query writeError=Operation
  not permitted (errno 1) resultado=alvo_intacto [rollbackError=…] [writeGrant=…]`.
  O `writeGrant=` vem de `wq_write_grant_diagnostic()` (task-50/WQAccess:
  flags tentadas com write probe, `writeErrno`, hit/handle, leitura
  restaurada). Só `targetPath.lastPathComponent` — sem UUID/caminho do container; reset
  (`self.lastWriteDiagnostic = nil`) no início de `_syncApplyFunction` e
  `_syncRestoreOriginalForAsset`; `__block NSString *rollbackWriteError`
  captura falha/SHA-1 do rollback; o `wq_log` original é preservado.
- `EXWriteFailureDetailSuffix(writeError, stage, route, rollbackError)`:
  anexa `Detalhe: <writeError> (etapa=…; rota=…)` (+ `Rollback: …`) às
  mensagens base de write/rollback/restore (Home/Conta/`lastError`). O
  arquivo/caminho completo não entra no detalhe (só o errno real).
- Conta: rodapé (`foot`) e “Copiar diagnóstico” (`ex_copyDiagnosticTapped`)
  incluem `session.lastWriteDiagnostic`; em iOS 26+ o
  `worseQueryDiagnosticText` também traz `last_write:` (WQAccess).
- **Fallback secundário MHA-C2 em `EX_syncWritePath`:** só depois de
  `wq_write(path,data,&primaryError)` falhar, e só com
  `[EXMHA isSupported] && ![EXMHA isActive]`; as rotas kernel/bad_query
  retornam antes (nunca passam pelo fallback). Chama
  `[EXMHA resolveGameContainerPath]`; se `EXMHA.isActive` e há container,
  escrita direta (`writeToFile:options:0`, ≤256 MiB) → `return YES` (o caller
  continua lendo de volta e conferindo SHA-1/tamanho). Se falhar, o
  `errorText` combina o erro primário + o do fallback (`primaryError ?:
  @"wq_write falhou"`, `fallback MHA-C2: …` / `fallback MHA-C2 não ativou o
  container (…)`); se `EXMHA.isActive` já na entrada, preserva `directError` +
  `wq_write`. Nada é mascarado: sucesso só após escrita direta; `EXMHA.isSupported=NO`
  (simulador/bundle não-MHA) não tenta. Log:
  `EXTERNAL: wq_write falhou (%@); fallback MHA-C2 ativou=%@ container=%@ …`.

**Testes/verify/docs:** novo `tests/test_external_ios_write_diag.py` (5
testes: API/forwarding/Conta; apply; restore; Detalhe sem UUID; ordem/condição
do fallback MHA e não-mascaramento do erro primário); `verify_external_ios.py`
com `check_write_diag_task50` (chamado no `main`); README §5.7 e este
Apêndice F. Testes existentes de apply/static/baseline/access/kernel devem
seguir verdes (mensagens base preservadas). **Sem validação em device**;
versão **1.2.1/build 17** (bump do lead aplicado; `Info.plist` 1.2.1/17).
Se o write probe ainda não resolver no aparelho, o erro do usuário passa a
mostrar `Detalhe: Operation not permitted (errno 1)` e o “Copiar diagnóstico”
mostra `write: … writeError=…` + `writeGrant=…`; com o fix, `wq_grant_write`
deve obter token write-capable e o apply gravar.

## Apêndice G — task-60: iOS 27.3 (24C69) hotd0g × signer `dev.` + variante appid + picker crash (1.2.3/19)

**Campo (1.2.1/17, iOS 27.3 24C69, iPhone 11 A13):** kernel indisponível,
bad_query indisponível, `worse_query supported_os=NO patched=YES available=NO`,
App Group OK (`group.dadbf5c0a2c88bc7.2`), **MHA-C2 path-only** resolveu o
container, hotd0g falha **NSCocoaErrorDomain 4097** (siriactionsd):
`application-identifier=dev.sagittarius3983.giraffe7620` × bundle instalado
`com.apple.mobile.MobileHouseArrest`. `WQSiriClientBundleID` =
`sagittarius3983.giraffe7620` (sufixo após o 1º ponto). No 27.3 final só há
hotd0g (upstream 0.9.75+ funciona; issue #96 fechada).

**Bump 1.2.3/build 19:** `Info.plist` (`1.2.3`/`19`), `build.sh`
(`EXPECTED_VERSION/BUILD`), `scripts/verify_external_ios.py`
(`EXPECTED_VERSION/BUILD`), `EXAPIClient.m` (`EXAPIBuild=@"19"`),
`EXDeviceInfo.m` fallback `19`, README/BUILD. As referências históricas
1.2.2/18 nos changelogs permanecem. **Sem rodar testes/smoke/prints** (ordem do
lead; CI/build é do lead).

**`WQSiriIDLooksLikeSignulous` ampliado (`WQAccessSafety.h`):** regex
`^(?:dev\.)?(?:app\.)?[A-Za-z]+[0-9]+\.[A-Za-z]+[0-9]+$` — reconhece
`app.black2545.jasper7513` (Signulous antigo), `dev.sagittarius3983.
giraffe7620` e o sufixo sem prefixo `sagittarius3983.giraffe7620` (caso do
campo); também `dev.app.…`. `WQSiriClientBundleID` não mudou (continua
removendo o 1º segmento). `WQHotdog.m` (mensagem inglesa) passa a classificar
o caso `dev.` como Signulous-like por causa do helper ampliado.

**`EXDeviceInfo.m` (importa `WQAccessSafety.h`):**
- `EXSignatureSummary` (no rodapé/`Copiar diagnóstico`): na divergência
  `assinatura: <seen> × instalado: <installed>`, se `WQSiriIDLooksLikeSignulous(seen)`
  → ação PT-BR: **ative “Match provisioning identifier” no Signulous OU use a
variante de build com bundle `<seen>` (ex.: EXTERNAL-IOS-1.2.4-appid-
  sagittarius.ipa, CFBundleIdentifier `sagittarius3983.giraffe7620`) ou um
  signer que mantenha o application-identifier**; caso contrário, mensagem
  genérica + “re-assine mantendo o bundle/application-identifier, ative Match
  provisioning identifier se for Signulous, ou use a variante de build com
  bundle `<seen>`”. O ramo `application-identifier` confere continua igual.
- `EXHotdogIdentityPTBR` (usado em `hotdogDiagnosticText`/Conta/probe):
  quando `seen` é Signulous-like, retorna a mesma ação PT-BR com `<seen>`/
  `<installed>`/exemplo; nos outros casos adiciona “use a variante … bundle
  `<seen>`”; fallback final também cita Match provisioning identifier/variante.
  O puzzle das quoted strings do problema inglês (`quoted[1]`/`quoted[3]`)
  continua o mesmo.

**`EXInjector _presentCarrierPickerFromViewController` (upstream #122):** no
iOS 27 certos signers forçam a escolha de pasta a ser **import-copy**
(`asCopy`); `[[UIDocumentPickerViewController alloc]
initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO]` lança
**`NSInternalInconsistencyException`**. O bloco de criação/configuração/
`presentViewController:` agora fica em **`@try`** com
`@catch (NSInternalInconsistencyException *)` e `@catch (NSException *)` →
`pickerFailed(exception)`: `gEXCarrierPicker = nil` (sem picker pendurado),
log `EXTERNAL: seletor de pasta hotd0g falhou (<name>): <reason> — signer
forçou import-copy (asCopy/folder import); upstream #122`, e
`done(NO, EXMakeError(EXErrorCodeNeedsCarrier, …))` com mensagem: o signer
força import-copy e o iOS 27 recusa escolher a pasta; use
`EXTERNAL-IOS-trollstore.tipa`/signer que preserve o bundle/application-
identifier (no Signulous, Match provisioning identifier) ou escolha a pasta em
“No Meu iPhone”; inclui `Detalhe: <name> — <reason>`. O caller
(`EXSession requestCarrierSetupFromViewController` → Home/Conta) já mostra o
alerta “Não foi possível configurar o acesso [hotd0g]” com essa mensagem;
**sem crash**. (O picker continua `asCopy:NO` — não há fallback para
import-copy porque o carrier hotd0g precisa de bookmark da pasta real.)

**Variante appid no workflow (`build-external-ios.yml`, depois do build
padrão):** novo passo gera
`build/external-ios/EXTERNAL-IOS-1.2.4-appid-sagittarius.ipa` a partir do
`EXTERNAL-IOS.ipa` padrão (que **não** é alterado): `unzip` → app →
`/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier
sagittarius3983.giraffe7620"` → `codesign --force --sign -
--entitlements "$APP_DIR/entitlements-hotd0g.plist"` → `codesign --verify
--deep --strict`; confere `Identifier=sagittarius3983.giraffe7620` no
`codesign -dv`, App Group + `com.apple.developer.siri` no entitlements e
**ausência de `application-identifier`** (o signing identifier vira o
bundle; `entitlements-hotd0g.plist` já tem App Group+Siri); re-zipa e
`unzip -tqq`. Upload: `external-ios-appid-sagittarius-ipa-<run>`. Os uploads
`EXTERNAL-IOS.ipa`/`EXTERNAL-IOS-trollstore.tipa` e os checks do IPA/tipa
padrão MHA continuam iguais (a variante não é passada ao verify porque muda o
bundle esperado; os checks dela são no passo). `EXTERNAL_TROLLSTORE=0` não
impede a variante (ela vem do `EXTERNAL-IOS.ipa`).

**Por que a variante funciona:** o usuário re-assina com o mesmo signer; o
`application-identifier` continua `dev.sagittarius3983.giraffe7620`, cujo
sufixo `sagittarius3983.giraffe7620` = `CFBundleIdentifier` instalado →
`WQSiriClientBundleID` casa; se o signer não escrever app id, o signing
identifier (bundle) também casa. **Impactos:** bundle novo = app novo/novo
container e nova Keychain/`device.id` → **re-login** e **admin/revendedor
“Desvincular dispositivo”**; não instalar lado a lado com o MHA (nomes
iguais); no iOS 27.3 o caminho é **hotd0g + carrier em “No Meu iPhone”**
(MHA-C2 não é usado). `sagittarius3983.giraffe7620` é o valor visto neste
caso; outro signer/ID exige a mesma variante com o bundle = `WQSiriClientBundleID`
dele (ou Match provisioning identifier).

**Docs/verify:** README §5.8 + changelog 1.2.3; este Apêndice G;
`verify_external_ios.py` ganha `check_task60` (versão 1.2.3/19, regex ampliado,
ação PT-BR em EXDeviceInfo, `@try/@catch`+`NSInternalInconsistencyException` no
picker, passo/artefato da variante no workflow, docs) — **não executado nesta
rodada** (sem testes; lead roda CI). Pendente: CI gerar o artifact e o
usuário testar a variante no iPhone 27.3 (hotd0g/carrier), pois não há teste
em device aqui; se o Signulous ignorar o bundle da variante ou o picker
continuar lançando outra exceção, o diagnóstico/alerta já mostram o motivo.

## Apêndice H — task-72: backup do assetindexer original + restore com nome/caminho original (1.2.4/20)

**Pedido do usuário (22/12/2026 ~13:48):** auditar o EXTERNAL IOS (IPA) — suspeita
de que o backup do `assetindexer` original não estava sendo criado e/ou o
restore não devolvia o arquivo com o nome original (“tudo original”). Produção:
game_version **1.135.5**; assets EXTERNAL com filename canônico 46.192 B.

### Auditoria (achados concretos antes da correção)

1. **Metadata sem nome original:** `EXMakeBaseMetadata` guardava `target_path`
   + `original.bin`, sem `original_filename`/`original_path`. O restore usava
   `local.targetPath`; com rename/update do jogo (`TargetMissing`) ou conteúdo
   diferente (`Divergent`), não havia caminho/nome original explícito para
   restaurar; a mensagem não citava o nome.
2. **Filename do servidor era gate rígido:** no apply,
   `_expectedTargetFilename = asset.filename`; `_syncBestCandidateInPrimaryDirectory`
   retornava nil se o nome exato não existisse; `_syncScanForAssetIndexerInContainer`
   tinha `strictExact && !exactMatch → continue`; `_syncLocateTargetInContainer`
   abortava se `best` não fosse o nome exato. Se o jogo 1.135.5 renomeou o
   `assetindexer` (novo hash) e o servidor ainda tinha o filename antigo, o
   apply falhava (`TargetNotFound`) sem tentar o `assetindexer*` atual.
3. **Baseline genérico preso ao nome canônico:** com `_expectedTargetFilename`
   nil, `EXExpectedAssetIndexerFilename` devolvia `EXCanonicalAssetIndexerFilename`
   e o primário retornava esse nome exato se existisse, antes de considerar o
   arquivo mais novo do avatar. Um `assetindexer.dPZCm…~3D` antigo podia ser
   snapshotado/atacado em vez do arquivo novo.
4. **Possível snapshot de arquivo injetado:** com `canReuse == NO`
   (`NoBackup`/`Divergent`/`TargetMissing`) e o arquivo atual já igual ao asset
   que seria aplicado (estado local perdido), o ramo fresh podia copiar esse
   arquivo como “original”.
5. **Cobertura ausente:** nenhum teste citava nome canônico/task-51,
   `original_filename`/`original_path`, fallback de filename desatualizado ou
   restore pelo nome original.

### Correções (EXInjector.m/.h, EXSession.h/.m, EXAccountViewController.m)

**Metadata schema 2 (nome/caminho original):**
- `EXMakeBaseMetadata`: `"schema": @2`, **`"original_filename":
  targetPath.lastPathComponent`**, **`"original_path": targetPath`** (mantém
  `target_path`, `format`, sha/size, `"backup_file": "original.bin"`).
- `EXMetaOriginalPath` (`original_path`, fallback legado `target_path`) e
  `EXMetaOriginalFilename` (`original_filename`, fallback leaf do path).
  `EXMetadataIsValid` chama `EXMetaOriginalPathIsConsistent` (leaf de
  `original_path` == `original_filename`); schema 1 continua válido por
  derivação de `target_path`.
- `EXLocalApplyState` ganha `originalPath`/`originalFilename` (readonly no .h,
  readwrite na class extension). `_syncLoadLocalStateWithError` usa
  `EXMetaOriginalPath(meta)` como `targetPath` (o arquivo original do backup) e
  preenche `state.originalPath`/`state.originalFilename`; estados
  `Original/Applied/Divergent/TargetMissing` passam a ser calculados sobre o
  caminho original.
- `EXEnsureOriginalIdentityMetadata(metadata, targetPath)`: ao reutilizar
  metadata schema 1, grava `original_path`/`original_filename` derivados do
  caminho original resolvido (nunca do `asset.filename`); fresh schema 2 já
  nasce preenchido. Chamado no apply antes do write.
- `_syncRestoreOriginalForAsset`: `originalFilename = local.originalFilename ?:
  local.originalPath.lastPathComponent`; `targetPath = local.originalPath
  .length ? local.originalPath : local.targetPath`; **aborta** se
  `![targetPath.lastPathComponent isEqualToString:originalFilename]` (“não vou
  restaurar sobre outro arquivo”). Escrita/verificação continuam
  `EX_syncWritePath(targetPath, originalData…)` + read-back SHA-1. O switch
  `Applied` é o único que segue para write; `TargetMissing`/`Divergent` (e
  erro de estado) retornam `fail` antes, com mensagem citando `originalName` e
  orientando “Ativar novamente”; log final “nome original %@”. O ramo
  `NoBackup` continua sem escrever (só verifica se o alvo já é o asset ativo).
- `lastBaselineDiagnostic` inclui `arquivo original <leaf>`; `EXSession`
  encaminha `lastBaselineDiagnostic`; “Copiar diagnóstico” (Conta) inclui
  `Backup original: …` (prova o baseline e o nome original).

**Resolução do alvo (filename do servidor desatualizado):**
- `EXExpectedAssetIndexerFilename(strictExpected)` agora devolve **só**
  `strictExpected` (ou nil); o nome canônico fixo `EXCanonicalAssetIndexerFilename`
  deixa de ser exact esperado (fica como referência legada).
- Primário (`_syncBestCandidateInPrimaryDirectory`): `wanted =
  EXExpectedAssetIndexerFilename(_expectedTargetFilename)`; **se `wanted`
  existe no avatar → retorno EXATO imediato (prioridade)**; se não existe,
  loga `assetindexer do servidor %@ ausente na pasta principal; fallback seguro
  por evidencia no avatar (assetindexer* atual)` e coleta candidatos
  `EXIsAssetIndexerName` (regulares, não-symlink, ≤ tamanho); escolhe por
  **`mtimeNs` mais novo** (`EXStatMtimeNs`), desempatando por
  `EXCandidateScore`/tamanho; seta `candidate.mtimeNs`. Sem `_expectedTargetFilename`
  (baseline genérico/scan) não há preferência por nome canônico: mesmo
  critério de evidência.
- Scan (`_syncScanForAssetIndexerInContainer`): remove
  `if (strictExact && !exactMatch) continue;`; `exactMatch = strictExact &&
  EXIsExactAssetIndexerName(name, wanted)`; se o exato do servidor aparecer →
  retorno imediato; senão considera `assetindexer*` e escolhe por score, depois
  `mtimeNs` mais novo, depois tamanho/componentCount. (Só nomes
  `EXIsAssetIndexerName`; nunca outro arquivo.)
- `_syncLocateTargetInContainer`: remove o abort por `best` ≠ expected; valida
  apenas `EXIsAssetIndexerName(best.path.lastPathComponent)` (defensivo) e, se
  `expected` existia mas o escolhido é outro `assetindexer*`, loga `filename
  do servidor %@ ausente; fallback seguro escolheu o assetindexer atual %@
  (nome original preservado)`. Mensagem de “não encontrado” agora fala em
  nenhum `assetindexer*` válido no avatar (e cita o filename antigo do
  servidor). **Nunca renomeia** o arquivo do jogo para o nome do servidor.
- O fallback só atua quando o filename do servidor **não existe**; se o
  `asset.filename` exato existe (mesmo que também haja outro), ele mantém a
  prioridade (requisito). Se dois `assetindexer*` tiverem o mesmo mtime, o
  desempate é score/tamanho. O `_syncCachedTargetIsValid` continua rejeitando
  cache com nome diferente do esperado (re-resolve até o fallback).

**Backup antes de mutar / update / nunca snapshotar injetado:**
- No apply, antes do `_syncCreateFreshBackupForTarget` do ramo fresh:
  `expectedShaHexForGuard = EXNormalizeDigestToHex(asset.rawSha1)`;
  `previousIsInjected` = SHA atual == `expectedShaHexForGuard` **ou** ==
  `local.appliedSha1Hex` (asset de aplicação anterior, inclusive caminho
  renomeado); se true → `fail(EXErrorCodeBackupFailed, @"O arquivo atual do
  jogo já contém um asset injetado (desta função ou de uma aplicação
  anterior), mas não há um backup original válido para restaurar depois…")` —
  **não copia** arquivo injetado como original. `canReuse` continua exigindo
  backup revalidado e `Original/Applied`.
- No `canReuse`, se `origCheck` tiver SHA-1 igual ao `expectedShaHexForGuard`
  do asset → `fail(EXErrorCodeBackupFailed, @"O backup “original” atual é
  idêntico ao asset desta função…")`: um baseline que na verdade copiou um
  arquivo injetado (metadata perdida) nunca é aceito como original.
- Update de jogo (`sameTarget` false / `TargetMissing` / `Divergent` sem
  `stateError`) → `_syncCreateFreshBackupForTarget` arquiva o backup antigo em
  `backup/archive/…` e grava novo `original.bin` + metadata com o
  `original_filename`/`original_path` do arquivo atual; baseline genérico usa o
  `targetPath` resolvido (sem canônico). Backup válido do mesmo target é
  reutilizado (`Backup baseline reutilizado`), nunca arquivado/sobrescrito;
  `stateError`/corrompido não é sobrescrito.
- Container backup segue sendo segurança, não restaurado por padrão.

### Testes/verify/docs/bump

- Novo **`tests/test_external_ios_backup_filename.py`** (8 testes):
  metadata schema 2 + legado/consistência; restore no `originalPath`/
  `originalFilename` e recusa de nome divergente; TargetMissing/Divergent sem
  write; prioridade do filename exato do servidor; fallback `assetindexer*`
  atual por mtime (primário+scan+locate) sem renomear; apply com guarda de
  arquivo já injetado e metadata original antes do write; baseline/update/
  arquivamento/reuso; docs+verify.
- `verify_external_ios.py`: novo `check_backup_original_task72` (metadados,
  restore original, resolução mtime/fallback, guard, docs, verify); `check_task60`
  atualizado para variante 1.2.4 / EXAPIBuild 20.
- **Bump 1.2.4/build 20:** `Info.plist`, `build.sh`, `verify_external_ios.py`,
  `EXAPIClient.m` (`EXAPIBuild=@"20"`), fallbacks `1.2.4`/`20` em
  `EXDeviceInfo.m`/`EXAccountViewController.m`, README/BUILD; workflow gera
  `EXTERNAL-IOS-1.2.4-appid-sagittarius.ipa` (mesma variante task-60).
- Rodado localmente (Windows): `pytest` novo + baseline/static/access/kernel
  (ver resultado no relatório do lead); `verify_external_ios.py`; clang
  `-fsyntax-only` device dos arquivos alterados. **Sem teste em iPhone real**;
  build/CI (IPA/TIPA + variante) é do lead.
- **Fora do escopo:** backend/proxyremote/ExternalX, rotas, login, BYPASS,
  kernel/bad_query/worse_query/hotd0g e container backup não foram alterados.

---

## task-73 — Início: separador SOMENTE HS × HS + ANTENA, ícones de mira e navegação suave (1.2.4/build 20)

- **UI/arquivos**: `EXHomeViewController.m` (classes privadas `EXGroupSegmentButton`
  + `EXGroupSegmentedControl`; `_groupControl`, `_activeElsewhereNotice`,
  `_functions`, `_selectedGroup`/`_arrangedGroup`; `ex_cardsForSelectedGroup`,
  `ex_refreshCardsVisibility`, `ex_updateGroupUI`, `ex_animateVisibleCardsIn`,
  `ex_selectGroupAtIndex:animated:revealActive:`, `ex_selectActiveGroupAnimated:`,
  `ex_ensureGroupForFunction:`, `ex_scrollToGroupStartAnimated:`,
  `ex_scrollToActiveCardAnimated:`, `ex_setScrollOffsetY:animated:`);
  `EXFunctionCardView.m` (`EXDrawCrosshairGlyph` + `EXDrawAntennaGlyph` +
  `EXDrawFunctionGlyph`; glifo 28 pt; **sem descrição** — rev.2; realce de toque,
  crossfade do surface);
  `Design/Icons/**` (novos SVGs/PNGs/manifest/preview/README/geradores).
- **Grupo**: derivado do identifier (`hasSuffix:@"_antena"`), nunca hard-coded;
  default `SOMENTE HS`; 1 coluna iPhone / 2 iPad; estado ativo/busy/interactive
  aplicado aos 8 cards (`ex_syncCardsWithFunctions:`); dot no segmento + aviso
  “Função ativa em … / Ver grupo” + `ex_ensureGroupForFunction:` para toggle
  retomado; empty state por grupo (`Nenhuma função disponível em <GRUPO>.`).
  **Sem nova aba** — `EXMainTabController._pages = @[home, bypass, account]`
  continua igual.
- **Animações** (todas com `UIAccessibilityIsReduceMotionEnabled`): pílula do
  segmento com mola 0,32 s; fade-out 0,12 s + fade/slide em cascata 0,30 s
  (delay 0,035 s/card); glide de scroll 0,32 s (grupo/ativo/card em operação);
  realce de toque 0,985 (0,12 s / mola 0,28 s); crossfade do surface 0,24 s;
  entrada inicial em cascata.
- **Tipografia (rev.2)**: título 31 pt; dica 12,5; segmentos 12,5 semibold; nome
  17,5 semibold; **sem descrição nos cards** (label `_descLabel` removido;
  nome→estado 9 pt, topo 16); nomes longos quebram (nunca truncam);
  acessibilidade = nome + estado (“HS ALTO. Disponível”/“HS ALTO. Ativa,
  injetada”).
- **Ícones (rev.2 — feedback do usuário)**: 8× (1x/@2x/@3x) PNG 64/128/192 + 8 SVG
  + manifest **v3** (`groups` icons `crosshair`/`antenna`; `group`;
  `glyph:"crosshair"|"antenna"`; `antenna`) + preview (1400×900, fundo escuro,
  **sem descrições**) + README + `make_function_icons.py` (`CROSSHAIR` minimal /
  `ANTENNA` / `_radio_arcs`; sem `CROSSHAIR_ANTENA`) + `export_pngs.py` +
  `make_preview.py`. **SOMENTE HS** = mira minimalista (anel r 7.8 + 4 ticks
  cardeais 1.1→4.5 / 19.5→22.9 + ponto r 1.5). **HS + ANTENA** = **somente
  antena de transmissão, sem mira**: mastro 12,20.2→12,7.4; tripé
  12,19.2→8.5,22.2 e →15.5,22.2; travessa 9.3–14.7,20.8; emissor (12,6.4) r 1.35;
  arcos r 4.1 e 7.4, ±44°. App: `EXDrawCrosshairGlyph` + `EXDrawAntennaGlyph`
  (escolhidos por `EXDrawFunctionGlyph` via `_antena`).
- **Testes/verify**: `tests/test_external_ios_static.py` (teste task-73),
  `scripts/verify_external_ios.py` (`check_ui_task73`), runtime
  `proxyremote/tests/test_external_ios_runtime.py` (glyph test atualizado +
  versão/build 1.2.4/20). `pytest` relevante + verify verdes; clang
  `-fsyntax-only` de `EXHomeViewController.m`/`EXFunctionCardView.m` 0 diags.
- **Previews (rev.2)**: `Design/Mockups/function-icons-preview.png` (1400×900,
  “MIRA & ANTENA”, **sem descrições**) e `Design/Mockups/home-grupos-task73-preview.png`
  (1400×1067, 3 quadros: SOMENTE HS default / HS + ANTENA / ativa no outro grupo;
  cards **sem descrição**, ícones novos) + HTML/gerador em
  `Design/preview/make_home_task73_preview.py` (Playwright Chrome headless).
- **Revisão 2 — feedback direto do usuário (26/12)**: cards sem `_descLabel`/
  `EXCardDescriptionForFunction`/`descriptionText` (stack `[nome, estado]`);
  ícones refeitos (mira minimalista; antena-only sem mira); manifest v3; preview
  e README sem descrições; testes/verify atualizados. Versão 1.2.4/build 20.
- **Versão**: mantida **1.2.4/build 20** (sem bump); IPA/CI é do lead.
- **Fora do escopo**: BYPASS/VPN (`EXBypass*`), `EXInjector`, backend/proxyremote,
  `EXSession`, rotas e entitlement.

## task-74 — toast compacto/idempotente + fim da notificação duplicada no acesso (1.2.4/build 20)

- **Causa raiz:** (1) o Início confirmava “Acesso pronto” **duas vezes** — banner
  de acesso + toast com o mesmo texto nos 2 completions de `ex_accessActionTapped`;
  (2) `showToast` **removia e recriava** o pill a cada chamada (sem token/dedupe),
  então chamadas próximas piscavam “some e reaparece”; (3) o toast estava em
  `safeArea.bottom − 14`, **atrás da tab bar flutuante** (58+10 pt), com pill escuro
  22 r / ~40 pt / 13,5 pt; (4) a Conta disparava “Acesso pronto” sem guarda.
- **EXTheme.h/.m — novo toast:** cápsula **branca** `EXToastHeight=32`, raio 16,
  texto `EXToastFontSize=12.5` semibold, ícone contextual `EXToastIconSize=12.5`
  (check/refresh/copy/alerta), padding 13/6, sombra suave; `EXToastBottomOffset=76`
  → **8 pt acima da tab bar**; `EXToastVisibleSeconds=2.0`; fade-in 0,22 s / out
  0,18 s; Reduce Motion; a11y label+anúncio. **Idempotente:** 1 instância
  (`EXToastCurrentView/Label/Icon/Text`), `EXToastGeneration` (token do timer),
  `EXToastDedupeWindow=1.2` renova sem remover/recriar; mensagem nova atualiza a
  mesma cápsula + pulso 1,035; timers antigos no-op.
- **Início (`EXHomeViewController.m`):** removidos os 2 `showToast:@"Acesso pronto"`
  (duplicata do banner); novo `ex_applyAccessBannerKind:` + `_lastAccessBannerKind`
  → pulso 1,015→1,0 (0,16 s + mola 0,26 s) + `announce:@"Acesso pronto"` só quando
  **passa** a Ready; Reduce Motion respeitado.
- **Conta (`EXAccountViewController.m`):** `ex_showAccessReadyToastIfNeeded` com
  guarda `_lastAccessReadyToastAt` (3 s) → **1 toast** “Acesso pronto” no carrier;
  overlay `EXAccessViewController` inalterado.
- **Guardas de execução única:** `ex_finishOperationSuccess:` ignora finish
  duplicado; `ex_presentSuccessModalDeactivating:` não agenda retry se o
  `EXSuccessModal` já está apresentado; `EXAccessViewController` não reaplica
  success/failure (`_stage` final) — evita “ACESSO ATIVADO”/“INJETADO COM SUCESSO”
  em dobro por completion repetido.
- **Preview:** `Design/Mockups/toast-task74-preview.png` (1400×900; antes/depois,
  variações, regras) + `Design/preview/make_toast_task74_preview.py`.
- **Testes/verify:** `tests/test_external_ios_static.py` (`test_ui_task74_*`),
  `scripts/verify_external_ios.py` (`check_ui_task74`), docs/README §5.12,
  `EXTERNAL-DESIGN.md` §6.12/§15.21. Versão mantida **1.2.4/build 20**.

## task-77 — notificações de acesso/função, fim da apresentação duplicada e bump 1.2.7/build 22

- **Novo `EXNotificationBanner.h/.m`** (presenter central + cartão no topo):
  366 pt (máx 420), raio 24, topo safeArea+8, laterais 12, ícone 40, título
  15,5 semibold, mensagem 12,5, chip opcional, progresso 4 pt, countdown 2 pt;
  slide-in 0,42 s mola (damping 0,82), slide-out 0,24 s, auto-dismiss 3,2 s
  (sucesso/função) / 6,0 s (falha), tap/swipe dismiss, Reduce Motion,
  VoiceOver. **Sem scrim/modal full-screen**. Uma notificação visível: mesma
  assinatura renova; mesmo owner → morph in place; outra → substitui in place
  (`Replaced`); tokens `_token`/`_autoToken`.
- **`EXAccessViewController`**: 4 estágios agora como notificação — intro com
  `Ativar acesso`/`Agora não` (blockingTouches, swipe=cancelar), ativando com
  spinner+progresso (sem cancelar), sucesso auto 3,2 s, falha com chip
  `ROTA ALTERNATIVA` + `Continuar` + auto 6,0 s. `suppressSuccessNotification`
  (Home liga quando há toggle pendente) → **só a confirmação final** (função
  injetada); sem pendente → só `ACESSO ATIVADO`. Copy/onFinish/guards/1 tentativa
  preservados; `EXAccessCardView`, X e `_dimView` removidos.
- **`EXSuccessModal`**: notificação com tile mira/antena + selo check/restore,
  chip `ORIGINAL RESTAURADO` no restore; sem FECHAR/X/scrim; auto 3,2 s;
  tap/swipe; API pública intacta.
- **Home**: `flow.suppressSuccessNotification = (functionID.length > 0);`;
  `ex_presentSuccessModalDeactivating:` sem polling de `presentedViewController`
  (entrega ao presenter); `ex_finishOperationSuccess:` mantém guarda
  `if (!_operationInProgress) return;`.
- **Bump 1.2.7/build 22**: `Info.plist`, `build.sh`, `EXAPIClient`
  (`EXAPIBuild=@"21"`), `EXSecurityGuard` (1.2.7/22), fallbacks
  `EXDeviceInfo`/`EXAccountViewController`, workflow
  (`EXTERNAL-IOS-1.2.7-appid-sagittarius.ipa`; `runner_label`/`macos-26`/
  `concurrency` preservados), verify, testes (static/runtime/kernel/baseline/
  anticrack/badquery), docs.
- **Previews**: `Design/Mockups/ex-access-{liberar,ativando,ativado,falha}-notif-iphone.png`,
  `ex-modal-{injetado,desativado}-notif-iphone.png` e
  `task77-access-modais-antes-depois.png` (comparação 1.2.4 × 1.2.7);
  gerador `Design/preview/make_task77_preview.py`.
- **Fora do escopo**: BYPASS/VPN, `EXInjector`, backend, task-73/74 preservadas.

## task-78 — redesign das abas BYPASS e CONTA (hero, presets, cartões, ícones, botões)

**Pedido do usuário (26/12 ~21:45):** “melhorar a tela bypass e conta — melhorar o design, ícones, botões etc.”
**Sem bump:** 1.2.7/build 22 permanece; o lead fará 1.2.7/build 22 (task-79/80). Nada de backend/bypass API/NEVPN
server/anticrack foi tocado; `EXSession`, `EXAPIClient`, `EXSecurityGuard`, `EXRootController`,
`EXNotificationBanner`, `EXAccessViewController` não foram editados.

### Arquivos
- `EXTheme.h/.m`: novo **`EXSurfaceStyleHero`** (raio 26; `#1D1D1D → #0A0A0A`, borda branca .20, sheen radial,
  glow suave) — usado no hero do BYPASS e no cartão Licença. `EXSurfaceStyleCard` (22 pt) segue nos demais cartões.
- `EXBypassViewController.m` (103 KB):
  - `EXBypassStatusView` reescrito como **hero**: tile 58 pt (58×58, raio 18), kicker `VPN DO BYPASS`, título 22 pt,
    detalhe 12,5 pt, badge no topo-direita, marca d’água 150 pt α .05, `footerStack` com a linha **SERVIÇO**
    (`wifi` 14 + eyebrow 9,5 + badge + descrição 12 pt). `applyTitle:detail:badge:symbol:badgeStyle:spinning:`
    mantém a API e os 6 estados; conectado = tile branco + `checkmark.shield.fill` + borda 1,5/α .34.
  - CTA `_connectButton` 54 pt logo abaixo do hero (`Conectar`/`Desconectar`/`Conectando…`/`Desconectando…`),
    `_vpnErrorNotice` inline; `ex_updateVPNUI` preservado (mesmas strings, ramos, chamadas e guardas) + espelho do
    atalho `_howConnectButton` no passo 2.
  - **Horas**: `_hoursValueLabel` 42 pt, `_minusButton`/`_plusButton` 46×46 (inalterados), `_presetButtons`
    [2,6,12,24,48] h (44 pt, `FillEqually`, selecionado primary), `ex_presetTapped:` →
    `ex_setSelectedHours:announce:YES`; `ex_updateHoursUI` atualiza estilos; auto-save 450 ms / fallback local
    intactos; `_hoursErrorNotice`/estado inalterados.
  - **Como ativar**: `ex_sectionHeaderWithSymbol:text:trailing:` (tile 30 + label mono 10/1,6) + 2 passos
    (`ex_makeStepRow` 15,5/12,5 + número 28 pt) + notas 11,5; `_certificateButton` 52 pt secondary;
    `_howConnectButton` outline 52 pt espelhando o CTA; divisor; `_connectionInfoNotice`/`_connectionErrorNotice`.
  - **Ajuda**: `_helpButton` outline compacto 44 pt (`info.circle`) + `trustWrap` + micro-rodapé
    `EXTERNAL IOS · BYPASS`. `EXBypassHelpViewController` (3 passos/`Entendi`) mantido.
  - Cabeçalho de página: eyebrow `HISTÓRICO DE LOGIN`, display 31 pt, lead 13,5 pt; gutters 16, coluna máx 640.
- `EXAccountViewController.m` (93 KB):
  - `EXPanelView` ganhou `initWithStack:style:` (hero); `EXProgressBarView` 4 → **6 pt** (glow 8).
  - `ex_buildInterface`: topbar, pagehead (display 31/lead 13,5), `_warningNotice`, **`_syncNotice`** (loading),
    `_gridStack`; `ex_updateSyncNotice` chamado no reload/refresh (`Atualizando dados…`, spinner via
    `setSpinning:title:message:`).
  - **`ex_makeLicensePanel`** hero: header `key`/`LICENÇA`/badge, `_licenseKeyLabel` 20 pt, botão **`Copiar`**
    (`EXActionButton` primary compacto 44, `doc.on.doc`, a11y `Copiar key`), superfície inset, hint, divider,
    `_statLabel` 30 pt + `_planSubLabel` 11,5, `VÁLIDA ATÉ` (9/1,2) + data mono 12,5 + hora 10,5, `_progressBar`
    6 pt, meta 9,5 (`Ativada em …` / `% restante`). `ex_applyLicense:` inalterado.
  - **`ex_rebuildActiveFunctionRow:`**: tile **52** (`EXFunctionIconTileView`, glifo mira/antena), nome 18,
    sub 11,5, `Trocar`/`Escolher` compacto 44 com chevron; estado vazio com placeholder inset 52 + `plus`.
  - **Dispositivo**: `ex_deviceColumnWithKey:value:sub:` agora devolve tile `EXSurfaceView` inset (padding 11/9);
    2×2 `FillEqually` espaçamento 6; labels `_device*` inalterados.
  - **Compatibilidade**: orb 42, badge, `_compatTitleLabel` 14,5, `_carrierButton` 52 pt; 5 linhas
    (`ex_infoRowWithKey`, padding 7/7, valores 12,5, detalhes 9,5) — `_compatFootLabel`/`_copyDiagnosticButton`
    saíram daqui.
  - **`ex_makeDiagnosticPanel`** (novo): header `info.circle`/`DIAGNÓSTICO`, `_compatFootLabel` mono 9,5 em
    `EXSurfaceStyleInset` (padding 12/10), `_copyDiagnosticButton` compacto com spacer à esquerda.
  - `ex_makeLogoutButton`: `Sair` 52 pt **secondary** (`power` 17), a11y `Sair da conta`; `ex_makeFooterView`
    mantém versão/build + Keychain (tracking .9).
  - **`ex_arrangeGridForWidth:`**: iPhone 1 coluna (Licença → Função → Dispositivo → Compatibilidade →
    Diagnóstico → Sair → rodapé); **iPad >= 700 pt**: HStack 2 colunas `[Licença, Compatibilidade]` ×
    `[Função ativa, Dispositivo, Diagnóstico]`, depois `Sair` e rodapé em largura total.
  - `ex_headerWithSymbol:text:trailing:`: tile 30 (ícone 15) + label mono 10/1,6; símbolos/fallbacks da allowlist.
  - **Não alterados**: `ex_applyLicense:`, `ex_applyDeviceAndCompatibility:`, `ex_updateCarrierButtonWithSession:`,
    `ex_copyDiagnosticTapped`, `ex_copyKey`, `ex_carrierButtonTapped`, `ex_showAccessReadyToastIfNeeded`,
    `ex_presentKernelAccessFlow`, refresh/logout, `ex_updateWarning`, guardas task-74 ('Acesso pronto' 1×/3 s).
- `Design/preview/make_task78_preview.py` (+ HTMLs `task78-*.html`), mockups `ex-*-task78-*`, pranchas
  `task78-bypass-antes-depois.png` (1440×1707), `task78-conta-antes-depois.png` (1440×1559),
  `task78-conta-estados.png` (1440×1696), `task78-ipad-antes-depois.png` (1440×1241).
- `EXTERNAL-DESIGN.md` §15.23; `EXTERNAL-README.md` §5.14; este BUILD.
- `tests/test_external_ios_static.py` (novos testes task-78) e `scripts/verify_external_ios.py`
  (`check_task78`, chamado após `check_task77`). `proxyremote/tests/test_external_ios_runtime.py`: só alinhado
  1.2.5→1.2.7/22 (estava defasado; Info já era 1.2.7/22).

### Validação (task-78)
- clang stub `-fsyntax-only -Wall -Wextra -Werror`: `EXTheme.m`, `EXBypassViewController.m`,
  `EXAccountViewController.m` = **0 diag**.
- `test_external_ios_bypass.py` **11 passed**; `test_external_ios_static.py` **43 passed** (+3 task-78);
  runtime **15 passed**; suíte relevante (EXTERNAL + runtime, incluindo os testes novos do ios-core):
  **165 passed, 1 skipped**; `verify_external_ios.py` **374 OK / 0 falha / 0 aviso**.
- Sem Xcode/simulador local; previews são HTML/CSS estáticos; IPA 1.2.7/build 22 fica com o lead.

## Apêndice I — task-75: anticrack extra na IPA + atestação `app_integrity` ao servidor (1.2.4/build 20)

**Pedido do usuário (26/12/2026):** “melhorar o sistema anticrack, adicionar
proteções extra não só na IPA como no servidor também”. Servidor = task-76
(`proxyremote/backend`); este apêndice cobre a IPA. **Sem bump** (mantido
1.2.4/build 20); **não tocados**: bypass/VPN/UI/ícones/EXInjector, rotas,
backend; sem teste em device; sem deploy (lead).

### Arquivos
`EXSecurityGuard.h/.m` (camadas novas + atestação), `EXAPIClient.h/.m`
(`app_integrity` no login + header `X-EX-INTEGRITY` em todas as requests,
reporte `/api/external/integrity`, mapeamento `integrity_failed`/429),
`EXSession.m` (reporte quando o guard bloqueia), `tests/test_external_ios_anticrack.py`
(novo), `scripts/verify_external_ios.py` (`check_anticrack_task75`),
`EXTERNAL-SECURITY-CONTRACT.md` (seção cliente/task-75), README §5.11; este
apêndice. `EXKeychain.m` **não** foi alterado (ver avaliação abaixo).

### Anti-injeção / anti-hook (EXSecurityGuard)
- **Imagens dyld:** `#import <mach-o/dyld.h>`; `_dyld_image_count()` +
  `_dyld_get_image_name()` (cap 8192) → basenames por
  `EXSecurityMatchedImageBasenames` / `+isHardInjectedImagePath:` /
  `+isSoftTweakImagePath:`. Marcadores montados por **split-string leve** em
  `+hardInjectedImageMarkers` / `+softTweakImageMarkers` (para não saírem
  prontos num `strings`):
  - **HARD (bloqueia):** `frida`, `libfrida`, `fridagadget`, `cycript`,
    `cynject` → `EXSecurityHardInjectedImages()` no `_detectThreat` (após env,
    antes das portas) → `EXSecurityThreatInjectedLibrary` (`injected_lib`).
  - **SOFT (attestation/score; NUNCA bloqueia):** `substrate`, `libsubstitute`,
    `libhooker`, `ellekit`, `tweak`+`inject` / `tweak_inject` / `tweakloader` /
    `tweaksupport` → `EXSecuritySoftInjectedImageNames()` só no
    `attestationDictionary` (`soft_signals:["tweak_image"]`,
    `injected_images:[basenames]`). **Política do lead:** TrollStore/JB
    legítimo pode carregar essas libs em todos os processos; hard block
    derrubaria o usuário.
  - `+isSuspiciousInjectedImagePath:` = hard‖soft (diagnóstico/testes). **Sem
    bloqueio por path** de app/sistema/TrollStore/loader legítimo; executável
    principal (`NSBundle.mainBundle.executablePath`) é ignorado; marcadores não
    incluem `TrollStore`, `/System/Library`, `ExternalIOS`,
    `MobileHouseArrest`, UIKit, Foundation.
- **Env:** `DYLD_INSERT_LIBRARIES`/`FRIDA_GADGET` continuam; loop em
  `NSProcessInfo.environment` flagra **qualquer chave `DYLD_*`/`FRIDA_*`**
  (normais/TrollStore não têm).
- **Portas:** 27042/27043 (existentes) + **27044**.
- **Jailbreak paths:** lista antiga (inalterada: `/var/jb`, Cydia/Sileo/
  Zebra, sshd, `/Library/MobileSubstrate`, `/usr/lib/libsubstrate|libsubstitute|
  libhooker|libfrida-gadget`, etc.) + só `/usr/lib/libcycript.dylib` e
  `/usr/lib/libcynject.dylib` (instrumentação clara). **Não** foram
  adicionados paths hard novos para ElleKit/TweakInject/Substitute; TrollStore
  sem JB não é flagado por esses paths.
- **Debugger:** `P_TRACED`/`PT_DENY_ATTACH` intactos; `EXTERNAL_SIMULATOR`
  bypass mantido (`EX_SECURITY_STRICT_SIM=1` força).
- `threatIdentifier` mapeia: Debugger→`ptrace`, Injection→`dyld`,
  InjectedLibrary→`injected_lib`, Frida→`frida_port`, Jailbreak→
  `jailbreak_path`, BundleMismatch→`bundle_mismatch`,
  BuildMismatch→`build_mismatch`, Signature→`signature` (reservado), None→`none`.

### Identidade / versão / assinatura
- `+allowedBundleIdentifiers` = `com.apple.mobile.MobileHouseArrest`,
  `sagittarius3983.giraffe7620`, `com.proxyremote.externalios` (os 3 no
  default do backend task-76).
- `+expectedAppVersion` = `1.2.4`, `+expectedAppBuild` = `20`
  (`EXSecurityExpectedAppVersion/Build`); `EXSecurityExpectedExecutable =
  ExternalIOS`. `EXSecurityBundleIdentityValid()` (bundle allowlist +
  `executablePath.lastPathComponent == ExternalIOS`) →
  `EXSecurityThreatBundleMismatch`; `EXSecurityBuildIdentityValid()`
  (Info `CFBundleShortVersionString`/`CFBundleVersion` iguais às constantes) →
  `EXSecurityThreatBuildMismatch`. Ambos HARD; verificar no bump de versão
  (testes/verify comparam com Info e `EXAPIBuild`).
- `EXSecurityIdentitySnapshot()` (dispatch_once) lê
  `SecTaskCopyValueForEntitlement(CFSTR("application-identifier"))` +
  `SecTaskCopySigningIdentifier` + `NSBundle.mainBundle.bundleIdentifier`.
  `signingIdentityCoherent`: app id tem `TEAMID.bundle` → sufixo após 1º ponto
  == bundle; sem app id → signing id == bundle. **SOFT**: `identity_ok` no
  attestation; `_detectThreat` NÃO retorna `EXSecurityThreatSignature`;
  re-sign legítimo (AltStore/SideStore/TrollStore/Signulous/wildcard/prefixo
  `dev.`) não bloqueia. `SecStaticCodeCheckValidity`/CDHash: **não usados como
  gate** (avaliado: ad-hoc/TrollStore/Signulous alteram requisitos/CDHash;
  falso positivo); comentário no header + contrato.
- **Keychain (inalterado):** `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`,
  `kSecAttrSynchronizable=@NO`, `kSecUseDataProtectionKeychain=@YES` já estão
  em EXKeychain (`_baseQueryForAccount`, `_storeData`). `WhenUnlockedThisDeviceOnly`
  e `SecAccessControl` biométrico foram avaliados e rejeitados (quebrariam
  auto-login/background); decisão no contrato. Sem segredos novos em
  UserDefaults/log; sem alteração insegura de buffers/ARC.

### Atestação `app_integrity` (cliente) — schema fechado com task-76
- `-[EXSecurityGuard attestationDictionary]`: `schema:@1`, `guard:"ok"|
  "compromised"` (via `isCompromised`), `threat: threatIdentifier`, `build`,
  `version` (Info), `bundle`, `signing_id`, `application_identifier`,
  `identity_ok` (@(identityCoherent)), `soft_signals` (`identity_mismatch` se
  identity falsa, `tweak_image` se libs soft, `hard_image` em reporte
  comprometido), `injected_images` (basenames hard+soft, sem paths), `ts`
  (epoch, `NSDate.date.timeIntervalSince1970`). Sem segredos.
- `-[EXAPIClient appIntegrityPayload]`: copia o dicionário + `device_id`
  (`EXDeviceInfo.deviceId`), `os`, `os_build`, `model`, `machine`, `route`
  (`EXDeviceInfo.currentDevice`). `appIntegrityHeaderValue` = JSON →
  `EXBase64Encode` standard.
- **Login:** `body[@"app_integrity"] = [self appIntegrityPayload]` antes do
  `EXJSONBody` (top-level ao lado de `product`/`device`; resposta AEAD/ECDH
  continua). **Todas as requests:** `_plainRequestForPath` seta
  `X-EX-INTEGRITY: <base64>` (inclui login e requests assinadas); o header
  **não** entra no canonical `EXR2|REQ|…`, `X-EX-SIG`, AAD ou shapes —
  `EXAPIBuild=20`/`X-EX-V:2` inalterados; clientes antigos sem atestação
  aceitos (`integrity=absent`).
- **Erros server:** `EXErrorForServerCode` mapeia `integrity_failed` /
  `security_blocked` / `integrity_required` → `EXErrorCodeSecurityBlocked`
  **não-fatal**, mensagem genérica “Não foi possível continuar: o ambiente
  deste aparelho não foi aceito pelo servidor. Atualize o aplicativo e tente
  novamente.” (sem motivo). `rate_limited`/429 já mapeia
  `EXErrorCodeRateLimited` (não fatal; `EXErrorIsCredentialFatal` não inclui
  SecurityBlocked/RateLimited → Keychain/sessão preservadas; backoff).
  `401 unauthorized` (idle timeout 24h task-76) segue relogin automático.
- **Reporte de compromise:** `EXAPIClient.reportIntegrityIfNeeded` (declarado
  no `.h`) exige `guard.isCompromised`; throttle estático
  `everReported`/`600.0 s`; `POST /api/external/integrity` body
  `{v:2, app_integrity}` (via `_plainRequestForPath` → leva header
  `X-EX-INTEGRITY`, **sem** Authorization/Bearer/sessionToken); timeout 8 s;
  resposta ignorada (200/429/404/erro; endpoint público task-76; nunca
  autoriza). Chamado em `EXSession._securityBlockedErrorIfNeeded`, no login
  bloqueado e em `_signedRequestForMethod` bloqueado.
- **Sinais SOFT no server (task-76):** `_validate_app_integrity` guarda
  `identity_ok`, `soft_signals` e `injected_images` no `meta`; login/requests
  emitem `integrity_soft_signal` (info) quando presentes; `/api/external/integrity`
  também registra esses campos e emite o evento. **Não** causam 403 (só
  `guard`/`threat`/build/bundle/device/ts são hard); servem para score/auditoria
  do backend/lead.

### Testes/gates
- **`tests/test_external_ios_anticrack.py` (6):**
  `test_guard_anti_injecao_dyld_imagens_e_sem_falso_positivo_de_path` (decodifica
  os marcadores split; garante ausência de TrollStore/system/app; dyld/portas/
  env/JB; checagens antigas), `test_guard_identidade_allowlist_build_e_signature_soft`
  (allowlist, 1.2.4/20, executable, SecTask, hard bundle/build, Signature soft,
  attestation keys/schema, SecStaticCodeCheckValidity ausente do código/gate),
  `test_attestation_app_integrity_login_e_header_sem_mudar_canonical`,
  `test_integrity_failed_e_rate_limit_nao_fatal_e_reporte`,
  `test_keychain_hardening_avaliado_sem_regressao_de_auto_login`,
  `test_docs_verify_task75`.
- `scripts/verify_external_ios.py`: `check_anticrack_task75` (adicional, depois
  dos checks task-73/task-72; não altera os existentes).
- Clang device `-fsyntax-only -Wall -Wextra -Werror` nos arquivos alterados;
  rodar pytest do arquivo novo + suíte externa relevante. Sem device.
- **Pendente/deploy:** backend task-76 precisa subir `/api/external/integrity`
  e a validação `app_integrity`; antes do deploy, o cliente já envia
  header/body (servidor antigo ignora campos/headers desconhecidos) e o
  reporte 404 é ignorado. `EXTERNAL-SECURITY-CONTRACT.md` recebe a seção
  cliente/task-75 + server/task-76. Limites: checks locais patcháveis;
  `identity_ok` soft; CDHash não é prova; defesa em profundidade.

## task-79 — anticrack contra o `@IOSIPACrack`: `session_cert` ECDSA, `activation_ticket`, bloqueio duro de injeção/TrollFools (1.2.7/build 22)

**Pedido do usuário (26/12/2026 ~21:45):** IPA crackeada removendo login; “melhorar
significativamente o anticrack servidor, IPA, etc.”. Análise:
`crack-analysis/IOSIPACRACK-ANALYSIS.md` (+ anexo task-79). Servidor = task-80 /
contrato §11; IPA = task-79 / contrato §12. **Sem bump neste working tree**
(Info/`EXAPIBuild`/`EXSecurityExpected*` seguem 1.2.7/22; lead faz 1.2.7/22 — o
gate de cert só ativa com `CFBundleVersion >= 22`). Não tocados:
BYPASS/Conta/UI task-78, backend/deploy. Sem teste em device.

### Arquivos novos/alterados
- **Novos:** `EXSessionCertificate.h/.m` (verificação ECDSA P-256/SHA-256 +
  claims + `fn` + ticket + gate C), `tests/test_external_ios_anticrack_cert.py`.
- **Alterados:** `EXSecurityGuard.h/.m` (C probe anti-repack/load commands/
  bundle + `repackaged`/Info tamper/soft hook_provider), `EXAPIClient.h/.m`
  (`pinnedServerPublicKeyData`/`expectedKeyIdentifier`, `X-EX-SESSION-CERT`/
  `X-EX-TICKET`, gate/hard C, mapeamento de erros, report override),
  `EXSession.m` (cert antes de aplicar, gate, ticket, reconcile, forged
  markers, Keychain), `EXRootController.m` (gate C + foreground /me),
  `EXInjector.m` (boundary gate/ticket), `EXKeychain.h/.m` (conta
  `session-cert`), `EXModels.h/.m` (`EXErrorCodeSessionCertificate` não-fatal /
  Unauthorized), docs/verify/crack-analysis.

### Certificado de sessão (ECDSA) e gate real
- Backend §11 assina `session_cert={"claims","sig"}` com a **mesma chave P-256
  do ECDH** (`EXTERNAL_ECDH_PRIVATE_KEY`; app pina via
  `+[EXAPIClient pinnedServerPublicKeyData]` 65 B x9.63). `sig` = ECDSA
  P-256/SHA-256 sobre UTF-8(claims), ASN.1 DER, base64url sem padding.
  App: `SecKeyCreateWithData` + `SecKeyVerifySignature(...MessageX962SHA256)`.
- `claims` exatas: `v=1|sid|kid=ex-k1|did|ths=sha256(token)|fn|act|iat|exp|bld`
  (ordem fixa; `EXSessionCertificateParseClaims` rejeita faltando/extra/
  reordenado/`=`). Valida sid == `EXAPIClient.sessionID`, ths == sha256(token),
  did == `EXDeviceInfo.deviceId`, bld == Info `CFBundleVersion` atual,
  kid==`ex-k1`, iat<=now+120, exp>now, exp-iat<=7200, act==payload.
- `fn`: `sha256_hex` das linhas (id ASCII asc via `strcmp`) `id|raw_sha1|
  raw_size|gzip_sha1|gzip_size|filename|game_version` + `;` + `#act=<act or ->`;
  **raw_sha1/gzip_sha1 = Base64 exatamente como no payload** (não hex; conferido
  contra `_fingerprint` do test_external_anticrack_v9); asset null →
  `id||||||` (6 campos vazios; implementação usa strings vazias para sizes,
  não `0`). `state/available/icon/description/sort_order` fora.
- Top-level `session_cert` no plaintext de login/`/me`/`/function` sucesso
  (build≥22). **F-V9-1 (task-80):** em sessão build≥22 o header
  `X-EX-SESSION-CERT` (base64 standard) é **obrigatório em toda rota
  autenticada exceto `GET /me` e `POST /logout`**; o app o envia enquanto
  `exp > now` (margem 0; servidor aceita +30 s skew) e **nunca no `/me`**
  (renovação) nem no `/logout`. Em ativação/desativação, se faltar ≤60 s para
  expirar, `EXSession` renova proativamente via `/me` antes do `/function`
  (`sessionCertificateExpiresWithin:60` + `refreshWithCompletion:`); foreground
  também chama `/me`. Sem cert/ inválido em rota não isenta → 403
  `session_cert_invalid` (limpa e reloga). Regime v9 é decidido pelo
  `app_build` da **sessão**: `X-EX-BUILD` deve igualar o `app_build` da sessão
  em toda request (todos os builds; anti-downgrade 22→21), senão 403
  `integrity_failed`; por isso Info/`EXAPIBuild`/`device.app_build`/`bld`/
  `EXSecurityExpectedAppBuild` têm de subir **juntos**.
- `EXSession._applyPayload`: hard C probe + forged markers + cert verification
  **antes** de `self.keyInfo`/`self.state`; falha →
  `EXErrorCodeSessionCertificate` → `_finishAuthFailure` limpa material de
  sessão (key/device mantidos) e vai a NeedsLogin; `_finishSessionCertificateFailure`
  não apaga key. `EXSessionCertificate` também exige (build≥22) token +
  enc_key/mac_key 32 B + session_id (bloqueia “sessão” só booleana).
- **Root gate:** helper C `EXRootSessionGateIsOpen()` = `!EXSecurityHardTamperDetected()`
  + `EXSessionCertificateGateIsOpen()` + isAuthenticated; `ex_showMainAnimated:`
  recusa MainTab sem isso (único alloc de `EXMainTabController`); aplicado em
  `viewDidLoad`, `ex_handleRestoreCompletion`/`ex_advanceFromLaunchState`,
  `ex_sessionDidChange:`. `EXRootController` observa
  `UIApplicationWillEnterForegroundNotification` → `refreshWithCompletion`
  (GET /me renova cert; inválido → sessão limpa → Login).
  `EXSessionCertificateGateIsOpen` (C) só abre por
  `verifySessionCertificateInPayload` (g_cert) ou legacy<22
  (`g_legacy`, ignorado se enforcement) ou simulador mock; consulta C probe.
  Não é método ObjC; o dylib antigo não o hooka.
- `EXAPIClient._signedRequest`: hard C bloqueia; gate C obrigatório para toda
  request assinada **exceto `/me`** (bootstrap/renovação; resposta ainda
  verificada em `_applyPayload`); login também checa hard C.
- Keychain: `saveSessionCertificateJSON`/`loadSessionCertificateJSON`
  (`session-cert`; AfterFirstUnlockThisDeviceOnly/Sync NO/DataProtection);
  salvo em `_applyPayload`/`_applyActiveFunctionResponse`; restore carrega só
  para header opcional; `clearSession`/`clearCredentials` removem.

### `activation_ticket` (one-use) e fluxo
- Claims: `v=1|jti(32hex)|sid|kid=ex-k1|did|ths|fid|ash(sha1 hex lowercase 40
  do RAW)|asz(raw_size)|iat|exp|bld`; `exp-iat<=600` (server TTL 180).
  App valida `ash == EXNormalizeDigestToHex(asset.rawSha1)` (Base64→hex),
  `asz == asset.rawSize`, `fid`, sessão/device/token/build/exp/assinatura.
- `_applyActiveFunctionResponse:` valida cert (novo fn/act) e ticket antes de
  mudar `activeFunctionID`/`activeAsset`; adota cert+ticket; `_lastActiveResponseError`
  leva erro tipado aos chamadores (activate/deactivate: cert→
  `_finishSessionCertificateFailure`; ticket→rollback/erro). Ativação limpa
  ticket antes do `/function` e depois do download; desativação/act nil zera.
- `EXAPIClient` envia `X-EX-TICKET` base64 standard **só** em path `/asset` se
  `exp>now`; `X-EX-SESSION-CERT` em assinadas não isentas (`/function`, `/asset`,
  etc; nunca `/me`/`/logout`) enquanto `exp>now`; canonical/HMAC/AAD intactos
  (`EXR2|REQ|...` inalterado).
- `_reconcileAfterRefreshWithCompletion:` build≥22 e arquivo a reaplicar →
  re-POST `/function` `activeID` (novo cert+ticket) + valida
  `_applyActiveFunctionResponse` antes de `applyFunctionAsset`; se local já
  confere, não baixa/ticket.
- `EXInjector._syncDownloadAssetForFunctionID:` boundary independente:
  `EXSecurityHardTamperDetected()`/`EXSessionCertificateGateIsOpen()` e, se
  enforcement, `currentActivationTicket != nil`; senão erro antes de baixar.
- Erros: `session_cert_invalid`/`forged_token` → `EXErrorCodeSessionCertificate`
  (não-fatal p/ key; Unauthorized inclui; CredentialFatal não); 
  `activation_ticket_invalid` → `EXErrorCodeSecurityBlocked` genérico;
  `integrity_failed`/rate limit/401 como §§9–10. 403 de ticket no asset →
  rollback/erro; sem bytes.

### Bloqueio duro de injeção/TrollFools/repack (C probe)
- `EXSecurityGuard.m`: `EXSecurityHardProbeRefresh`/`EXSecurityHardTamperDetected`
  (C, sticky; `__attribute__((constructor))` + `+load` + múltiplos pontos).
  Device-only (`TARGET_OS_SIMULATOR` no-op). (1) `_NSGetExecutablePath` →
  bundle dir; qualifica imagens `_dyld_image_count`/`_dyld_get_image_name`:
  qualquer imagem sob `<ExternalIOS.app>/` ≠ executável principal → hard
  (pega `Frameworks/IOSIPACrack.dylib` e `CydiaSubstrate` do bundle); nomes
  `IOSIPACrack`/`TrollFools`/`.troll-fools` → hard. (2) Filesystem: qualquer
  `Frameworks` no bundle; scan recursivo (depth 3) de `.troll-fools`,
  sufixo `.bak`, nomes `IOSIPACrack`/`TrollFools`/`CydiaSubstrate` → hard.
  (3) Mach-O `LC_LOAD_DYLIB`/`LC_LOAD_WEAK_DYLIB`/`LC_REEXPORT_DYLIB`/
  `LC_LOAD_UPWARD_DYLIB`/`LC_LAZY_LOAD_DYLIB`/`LC_RPATH`: allowlist dylibs
  `/System/Library/*`/`/usr/lib/*` e rpaths `/usr/lib/*`/`/System/Library/*`
  (oficial: rpath `/usr/lib/swift`, weak system AppIntents/Symbols aceitos);
  crack: `LC_RPATH @executable_path/Frameworks` + `LC_LOAD_WEAK_DYLIB
  @rpath/IOSIPACrack.dylib` → hard. (4) `dlsym(RTLD_DEFAULT,
  "MSHookMessageEx"/"MSHookFunction")` → SOFT `hook_provider` (não bloqueia).
  (5) ObjC: `isHardInjectedImagePath` também considera imagem dentro do
  bundle + `repackImageMarkers` (split `IOSIPA`+`Crack`, `Troll`+`Fools`,
  `.`+`troll-fools`); `EXSecurityInfoTampered` =
  `SBAppUsesLocalNotifications` (chave só do crack; oficial não tem) →
  `EXSecurityThreatRepackaged` (`threatIdentifier` `repackaged`).
  `_detectThreat` consulta C probe **primeiro**; `_securityBlockedErrorIfNeeded`
  e `_applyPayload`/`_applyActiveFunctionResponse`/Root/API/Injector idem.
  `reportIntegrityIfNeeded` força `guard=compromised`/`threat=repackaged` se C
  probe acusa (mesmo com isCompromised hookado NO).
- **Soft preservado:** Substrate/Substitute/libhooker/ElleKit/tweak inject
  globais não são hard (task-75); CydiaSubstrate só é hard se vier do bundle.
- **Marcas do crack:** `FORGED_`/`XXXX-****-****-XXXX` em JSON/token/sessão
  rejeitados por `EXSessionObjectHasForgedMarker`/`StringHasForgedMarker`
  (recursivo depth 4) independentemente do cert.

### Testes/gates
- `tests/test_external_ios_anticrack_cert.py` (7): vetor fixo de fingerprint
  (`e1ce8ef9...`, Base64, `asset=null → ||||||`), ECDSA/chave/claims, gate
  Root/`_applyPayload`/requests/Injector sem isAuthenticated, ticket/headers/
  reconcile/erros, C probe + Mach-O real oficial×crack, `FORGED_`/21×22/mock/
  Keychain, docs/verify. `scripts/verify_external_ios.py`:
  `check_anticrack_task79` (fim, antes de `check_ipa`; chamado após
  `check_task78`). Clang device/sim rc=0 nos alterados; suite relevante +
  backend v9 (`test_external_anticrack_v9.py` **12 passed**; backend full 295).
  Sem device.
- **Bump 1.2.7/22 (lead):** `Info.plist`, `EXAPIBuild=@"22"`,
  `EXSecurityExpectedAppVersion/Build`, `device.app_build=22`, `bld=22` do cert,
  tests/verify/workflow — **tudo junto**; sem isso o gate fica legacy 21 ou o
  servidor responde 403 `integrity_failed` (build da sessão/`X-EX-BUILD`). O
  `EXTERNAL_MIN_BUILD` sobe 22 no deploy depois da IPA.
- **Upgrade com sessão antiga 21→22:** `/me` pode dar 403 `integrity_failed`
  (build da sessão ≠ X-EX-BUILD); `_reloadWithToken`/`refresh` detectam
  `EXErrorCodeSecurityBlocked` e fazem um relogin automático com a key salva
  (nova sessão/cert); sem loop se o bloqueio for real.
- **Limites:** app local patchável; cert prova emissão do servidor, não
  binário; cert/ticket copiados de sessão legítima mitigados por TTL/one-use/
  sid/device/token/asset/fn; CDHash não é gate; sem App Attest/DeviceCheck;
  C probe device-only; relatório `crack-analysis/IOSIPACRACK-ANALYSIS.md`
  atualizado com anexo task-79.

## task-84/85/86/87 — release EXTERNAL IOS 1.2.8/build 23: HOLOGRAMA ARMAS + tema BRANCO/PRETO no topo

**Pedido (28/12/2026):** nova IPA com a 9ª função **HOLOGRAMA ARMAS** e um
**seletor de tema BRANCO/PRETO no topo** (persistente, em todas as telas).
UI congelada após tasks 84/85/86; bump 1.2.8/build 23 feito na task-87.
**Backend/VPS/DB intactos** (v9/min_build **22** continuam aceitando build 23;
`EXSessionCertificateRequiredBuild=@"22"` **não muda**; cert/ticket do build 23
usam `bld=23` — coerente com Info/`EXAPIBuild`/`EXSecurityExpectedAppBuild`).

### task-84 — HOLOGRAMA ARMAS (3º grupo + glifo weapon)
- `EXHomeViewController`: `EXFunctionGroupHologram` (índice 2); classificação
  por `identifier` contendo `holograma` **antes** de `_antena` (sem hard-code
  de id); segmentado com 3 títulos `SOMENTE HS`, `HS + ANTENA`, `HOLOGRAMA`;
  loops/active-dot/vazio/contagem e layout 390 pt/iPad; header/“9 funções”
  dinâmico; 8 funções antigas inalteradas.
- `EXFunctionCardView`: glifo próprio de arma/holograma (`EXDrawWeaponGlyph`,
  id `holograma`/`icon=weapon`) antes do fallback crosshair; `+ANTENA`/HS
  continuam com antena/crosshair.
- Testes estáticos task-84 (3 grupos, `holograma` antes de `_antena`,
  `HOLOGRAMA`, glifo weapon, sem `ext_holograma` hard-coded).

### task-85/86 — tema BRANCO/PRETO no topo
- `EXTheme`: paleta light completa (background/deepBackground/surface/
  surfaceRaised/strokes/texts/inverse/scrim/hairline/danger), modo dinâmico;
  dark idêntico ao visual anterior; partículas/linhas escuras no claro.
  Preferência em `NSUserDefaults` **`EXThemeMode`** (`light`/`dark`), default
  **dark**, leitura antes do 1º frame; `UIAccessibilityReduceMotion`.
- Seletor circular **44×44** no topo da Home (ícone sol/lua, accessibility
  label/value/hint); troca imediata em Início, BYPASS, Conta, Login, modais,
  banner/notificações, tab bar e fundo; persiste ao reabrir.
- Testes estáticos/runtime task-86 (seletor, persistência, paleta light/dark,
  sem regressão de segurança/sessão/anticrack).

### task-87 — bump 1.2.8/build 23 + build/validação
- Bump coerente: `Info.plist` **1.2.8/23**, `EXAPIBuild=@"23"` + fallback,
  `EXSecurityExpectedAppVersion=@"1.2.8"`/Build `@"23"`, `EXDeviceInfo`/
  `EXAccountViewController` fallbacks, `build.sh`, workflow (appid
  `EXTERNAL-IOS-1.2.8-appid-sagittarius.ipa`), `verify` `EXPECTED_*`/asserts
  atuais, testes atuais (static/anticrack/kernel/badquery/baseline/runtime) e
  docs. **Mantidos em 22:** `EXSessionCertificateRequiredBuild`, thresholds
  v9/min_build/F-V9-1 do backend e seções de compatibilidade.
- Push GitHub (`github_push.py` → main), dispatch
  `build-external-ios.yml` com `runner_label=macos-26-intel` e
  `build_trollstore=true`; 3 artefatos baixados/validados em
  `external-ios-1.2.8/` + `SHA256SUMS.txt` + `LEIA-ME-1.2.8.md` (run id).
- Gates: verify (esperado 0 falhas), static/runtime/anticrack/bypass etc.,
  Info.plist 1.2.8/23 nos 3 IPAs, SHA-256. Sem device/codesign local; sem zip
  de fonte limpo; sem deploy VPS/backend.
- **Build entregue:** GitHub Actions run **52329067408** (run_number 46,
  `macos-26-intel`, `build_trollstore=true`) **success** — artefatos
  `external-ios-ipa-46`, `external-ios-trollstore-tipa-46`,
  `external-ios-appid-sagittarius-ipa-46`; validados e empacotados em
  `external-ios-1.2.8/` (`SHA256SUMS.txt` + `LEIA-ME-1.2.8.md`).
  `verify_external_ios.py --ipa` aceita a variante appid (bundle
  `sagittarius3983.giraffe7620`) e fecha **432 checks OK / 0 falhas** com os 3.

## task-89 — core 1.2.9/build 24: ativação dupla (1 HS + HOLOGRAMA ARMAS), cert/ticket v24 e EXInjector multi-alvo

**Sem bump/build/push nesta task** (`Info` segue 1.2.8/23; release 1.2.9/24 é
posterior; UI task-90; backend task-88/v10). Backend/VPS/DB não alterados:
`EXTERNAL_V9_BUILD`/thresholds v9/min_build continuam **22**;
`EXTERNAL_DUAL_BUILD=24` (env backend). Contrato completo no
`EXTERNAL-SECURITY-CONTRACT.md` §14 e `proxyremote/research/TASK88-DUAL-ACTIVE-CONTRACT.md`.

### Sessão/API/cert
- `EXSession.h`: `activeFunctionIDs` (`NSSet<NSString *>`; HS e/ou
  `ext_holograma_armas`), `activeFunctionID` legado = HS, `activeAsset` = HS,
  `activeHologramID`/`activeHologramAsset`, `isFunctionActive:`,
  `activateFunctionWithID:` (mantido), **`deactivateFunctionWithID:` (novo,
  `active:false` só X)** e `deactivateFunctionWithCompletion:` (legado null-all).
  `_parseActiveStateFromPayload:` lê `active_functions`/`active_hologram`/
  `active_hologram_asset`/`functions[].active`; build>=24 usa o set; build 22/23
  legado (slot HS).
- `EXAPIClient` `setFunctionID:active:token:completion:` (body active true/false;
  null legado). HOLOGRAMA (`shaders.*`) não exige magic UnityFS no download
  (SHA-1/tamanho permanecem); HS continua UnityFS.
- `EXSessionCertificate`: `EXSessionCertificateRequiredBuild=@"22"` +
  **`EXSessionCertificateDualActiveBuild=@"24"`**; build>=24 `act` canônico
  (`+`, sort_order) e `fn` 9 funções + `#act`; valida `active_functions`,
  consistência legada/flags; build 22/23 legado intacto; ticket one-use.
- Ativar/trocar HS mantém HOLOGRAMA; ativar HOLOGRAMA mantém HS; falha de apply
  faz rollback só do slot afetado. Reconcile por alvo com tickets sequenciais
  (`/function targetID active:true` → apply → limpar ticket) e restaura alvos
  inativos residuais.

### EXInjector multi-alvo
- `EXInjectorTargetKindAssetIndexer` (HS; backup `backup`, caminho legado
  intocado) e `EXInjectorTargetKindShaders` (HOLOGRAMA; `backup-shaders`
  independente). `targetKindForAssetFilename:`, `currentLocalStateForTargetKind:`,
  `restoreOriginalForTargetKind:`, `backupShadersDirectoryPath`.
- Resolução shaders própria: exato `shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D` no
  avatar; fallback prefixo `shaders`/`shaders.` e scan contentcache/container;
  nunca aceita `assetindexer*`; ausência → erro claro, nada alterado.
- Dispatch por `asset.filename`: `_syncApplyShaderFunction:` /
  `_syncRestoreShaderOriginalForAsset:` (kind Shaders, backup-shaders) vs
  `_syncApplyFunction:`/`_syncRestoreOriginalForAsset:` (HS legado).
  Baseline dos dois no primeiro Ready (best-effort; shader ausente não derruba
  Ready). Nunca cruza arquivos/backups; restore de um não toca o outro.
- Gate C/ticket e download validados como antes; `EXArchiveBackupDirectory` etc
  permanecem por alvo.

### Testes/gates
- Novo `tests/test_external_ios_dual_active.py` (cert build24/legado,
  sessão/API, API body, multi-alvo shaders×assetindexer, docs/verify);
  `check_dual_active_task89` no verify; atualizados asserts antigos de
  activate/deactivate/cert/reconcile. Suíte relevante + runtime; clang
  device/sim 0 diag; sem device. Ver `LEIA-ME` da release 1.2.9 quando o lead
  fizer bump/build/push.

## task-91 — release EXTERNAL IOS 1.2.9/build 24: ativação dupla (1 HS + HOLOGRAMA ARMAS)

**Tasks 88 (backend v10), 89 (core multi-arquivo), 90 (UI dual) congeladas;
release task-91.** Bump coerente 1.2.8/23 → **1.2.9/24**:
`Info.plist` 1.2.9/24, `EXAPIBuild=@"24"` + fallback 1.2.9,
`EXSecurityExpectedAppVersion=@"1.2.9"`/Build `@"24"`, `EXDeviceInfo`/
`EXAccountViewController` fallbacks, `build.sh`, workflow
(`EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa`), `verify` `EXPECTED_*`/asserts
atuais, testes atuais e docs. **Mantidos:** `EXSessionCertificateRequiredBuild=@"22"`,
`EXSessionCertificateDualActiveBuild=@"24"`, thresholds v9/min_build do backend
em **22** (lead ajusta `EXTERNAL_MIN_BUILD` no deploy; não toquei VPS/backend/DB).

### Novidades 1.2.9
- **Ativação dupla HS + HOLOGRAMA ARMAS:** UI com 2 cards ativos, dots nos 3
  grupos; core com `activeFunctionIDs`/`isFunctionActive:`/
  `deactivateFunctionWithID:` (`active:false` só X)/`activateFunctionWithID:`
  (mantém companheiro); legado `deactivateFunctionWithCompletion:` restaura
  ambos; `functions[].active` para ambos; resumo/banner dual.
- **Cert/ticket build 24:** `act="+".join(active_ids sort_order)` ou `-`, `fn`
  das 9 funções + `#act`; `bld=24`; valida `active_functions`/legado/flags;
  build 22/23 legado; ticket one-use por alvo; reconcile sequencial por alvo.
- **EXInjector multi-arquivo:** HS `assetindexer.*` (backup legado) ×
  HOLOGRAMA `shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D`/prefixo (backup-shaders
  próprio, resolução/apply/restore/state próprios); nunca cruza bytes/backups;
  baseline dos dois; desativar um não toca o outro; desativar tudo restaura ambos.
- **Preservado da 1.2.8:** HOLOGRAMA ARMAS grupo/glifo; tema BRANCO/PRETO no
  topo (`EXThemeMode`, default preto); anticrack 1.2.7/1.2.8 (`session_cert`,
  `activation_ticket`, C probe anti-TrollFools, F-V9-1).

### Build/validação (task-91)
- Push `github_push.py` (inclui fix do verify p/ variante appid e docs/run id
  da 1.2.8); dispatch `build-external-ios.yml` em `main` com
  `runner_label=macos-26-intel` e `build_trollstore=true`; acompanhar até
  success; baixar `external-ios-ipa-<n>`, `external-ios-trollstore-tipa-<n>`,
  `external-ios-appid-sagittarius-ipa-<n>`; validar Info 1.2.9/24/bundles,
  `verify_external_ios.py --ipa` nos 3, ZIPs/executável, SHA-256; montar
  `external-ios-1.2.9/` com `SHA256SUMS.txt` + `LEIA-ME-1.2.9.md` (run id e
  hashes). Sem teste em device; sem zip de fonte limpo; sem tocar VPS/backend/DB.
