# EXTERNAL IOS — contrato do fork (lead / 18-12-2026)

Base: fork de **WQ Files 0.9.75** (`kolbicz/WQFiles`, GPL-3.0) — motor de acesso a containers/app data. A UI antiga do WQ Files NÃO será a UI do EXTERNAL IOS (fica compilada mas fora do root, para preservar o motor e utilitários). O app se chama **EXTERNAL IOS**.

## Marca e build
- Nome exibido: **EXTERNAL IOS** (wordmark em caixa alta).
- Bundle ID novo: `com.proxyremote.externalios` (app separado; NÃO usar `cz.kolbi.wqfiles`).
- App Group novo (entitlements): `group.com.proxyremote.externalios`; TrollStore `application-identifier`: `EXTERNAL000.com.proxyremote.externalios`.
- Alvo do projeto: `EXTERNAL-IOS.ipa` / `EXTERNAL-IOS-trollstore.tipa`; payload interno `ExternalIOS.app`; CFBundleShortVersionString `1.0.0`, CFBundleVersion `1`. Manter GPL-3.0, LICENSE e créditos ao WQ Files / hotd0g / worse_query.
- Host do backend: `https://proxyios.online` (HTTPS Let's Encrypt; sem ATS exception). Base das APIs do app: `/api/external`.
- Design: preto/branco, fundo com partículas brancas animadas; login, abas **Início** e **Conta**; sem as telas antigas do WQ Files.

## Funções (8) — exclusivas
| id | nome |
|---|---|
| `ext_hs_alto` | HS ALTO |
| `ext_hs_alto_antena` | HS ALTO + ANTENA |
| `ext_hs_pescoco` | HS PESCOÇO |
| `ext_hs_pescoco_antena` | HS PESCOÇO + ANTENA |
| `ext_hs_peito` | HS PEITO |
| `ext_hs_peito_antena` | HS PEITO + ANTENA |
| `ext_bala_magica` | BALA MÁGICA |
| `ext_bala_magica_antena` | BALA MÁGICA + ANTENA |

- `scope='external'`, `kind='asset'`, `sort_order` 101..108, ícone `head`/`neck`/`chest`/`bullet` (o app usa arte própria).
- Seed inicial: `state='maintenance'`, sem asset; upload em External publica (state active).
- Exclusividade: **uma função ativa por key** (o jogo usa um `assetindexer` por vez).
- As 5 funções atuais do PROXY REMOTE (4 HS + BYPASS HISTÓRICO) e o site `/app` continuam inalterados; os itens `scope='external'` não aparecem no `/api/user/me`, `/api/admin/functions` nem contadores existentes.

## Backend — APIs externas (app)
Autenticação: key do PROXY REMOTE (tabela `keys`, mesmo ciclo pending→active→expired/revoked). Login **somente por key** (o app não pede IPv4); pendente ativa no primeiro login. Token opaco aleatório, hash no DB (`external_sessions` com key_id, device, created/expires/last_seen), `Authorization: Bearer <token>`. `expires_at` do token limitado pela key.

- `POST /api/external/login`
  - req: `{"key":"XXXX-XXXX-XXXX","device":{"id":"<id>","model":"iPhone14,2","os_version":"17.3.1","os_build":"21D61","app_version":"1.0.0","app_build":"1","route":"hotd0g|worse_query|unknown"}}` (campos de device tolerantes/opcionais).
  - 200: `{"ok":true,"token":"<opaque>","key":{"key","status","days","activated_at","expires_at","remaining_seconds"},"device":{...},"functions":[...],"active_function":null|"id","active_asset":{...}|null,"config":{"game_bundle":"com.dts.freefireth","target":"avatar/assetindexer","supported_ios_min":"15.0"}}`.
  - erros: 400 (key inválida/formato), 401/403 (expirada/revogada) com `detail` em português.
- `GET /api/external/me` (Bearer): mesmo payload sem token; 401 se token inválido/key expirada/revogada.
- `POST /api/external/function` (Bearer): `{"function_id":"ext_hs_alto"}` ativa; `{"function_id":null}` desativa. Valida função external/state active/asset existe; exclusivo (limpa anterior); persiste em `keys.external_active_function`; 409 se indisponível. Retorna `{"ok":true,"active_function":...,"active_asset":...}`.
- `GET /api/external/functions/{id}/asset?format=raw|gzip` (Bearer): bytes `raw_blob` (default) ou `gzip_blob`; 404 se sem asset; 401/403 sem licença. Headers: `X-Raw-Sha1`, `X-Raw-Size`, `X-Gzip-Sha1`, `X-Gzip-Size`, `X-Gzip-Wire`, `X-Game-Version`, `X-Asset-Format`.
- `POST /api/external/logout` (Bearer): invalida token → `{"ok":true}`.

### Item de função em JSON
`{"id","name","description","icon","sort_order","state","available":bool,"active":bool,"asset":null|{"id","filename","game_version","raw_sha1","raw_size","gzip_sha1","gzip_size","gzip_wire","uploaded_at"}}`.
`available` = state active + asset atual existe. O app mostra as 8 sempre; sem asset → bloqueada/“aguardando publicação”.

## Backend — admin e reseller (aba EXTERNAL)
- **Admin**: `GET /api/admin/external/functions` → `{items:[...8...]}`; `POST /api/admin/external/functions/{id}/asset` (multipart: `file` + `game_version` opcional; mesmas validações/limites do upload atual: UnityFS, linha `avatar/assetindexer`, gzip determinístico, hashes) → publica, state=active; `POST /api/admin/external/functions/{id}/state` `{state}`. 
- **Reseller**: mesmos endpoints sob `/api/reseller/external/functions` (GET, upload, state) — o pedido do usuário é "admin reseller"; reseller só mexe nestes 8 itens external, não nas funções web nem em keys de terceiros.
- Upload das 8 funções é o que libera cada uma no app; cada asset é o `assetindexer` raw (UnityFS) modificado. O backend pode reutilizar a tabela `assets` e o pipeline de upload existente. Migration idempotente; banco atual preservado. Atualizar API.md/ARCHITECTURE.md e testes; manter os 150 testes atuais verdes.

## App EXTERNAL IOS
- **Login**: tela preta com partículas brancas, wordmark `EXTERNAL IOS`, campo de key, botão entrar, loading/erro. Salva **key e token no Keychain** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, sem UserDefaults/NSLog). Auto-login na próxima abertura; logout limpa Keychain.
- **Início**: 8 cards em lista (scroll), cada um com ícone, nome, estado e **toggle**; um ativo por vez. Função indisponível (sem asset/manutenção) fica bloqueada com selo. Ativar:
  1. chama `POST /api/external/function` (ativa alvo no backend);
  2. baixa o asset **modificado RAW** (`format=raw`) de `/api/external/functions/{id}/asset` e valida SHA-1/tamanho; **não precisa de gzip, fileinfo nem manifest** (o arquivo modificado é enviado/publicado como está no External);
  3. acessa o container de dados do jogo **`com.dts.freefireth`** via motor WQ Files (hotd0g/worse_query), localiza o `assetindexer` no caminho confirmado pelo usuário: **`<container>/Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/`** (arquivo `assetindexer` ou `assetindexer.<hash>` — listar essa pasta e escolher o arquivo que começa com `assetindexer`; fallback: busca recursiva no container por `contentcache`+`avatar/assetindexer`), guarda o original (backup em arquivo do app + metadata path/formato/SHA-1) e substitui in-place via `wq_write`;
  4. verifica o arquivo escrito; então mostra modal **`INJETADO COM SUCESSO`** com botão **`FECHAR`**.
  - Desativar: restaura o arquivo original guardado, verifica, limpa estado ativo no backend e mostra **`DESATIVADO COM SUCESSO`** com **`FECHAR`**.
  - Trocar de função ativa: mantém o backup original, substitui pelo novo asset e mostra `INJETADO COM SUCESSO`.
  - Falha em qualquer etapa: alerta/erro claro em PT-BR, toggle volta ao estado anterior, backend revertido (quando possível); nunca mostrar sucesso sem ter escrito e verificado o arquivo. Fechar o Free Fire antes de ativar é recomendado na UI.
  - **Substituição direta arquivo → arquivo (confirmado pelo usuário em 18/12 20:22):** gravar exatamente os bytes do arquivo modificado (raw) baixado do External sobre o `assetindexer` original encontrado em `Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/`; backup do original e restauração no desativar. **Não requer gzip, fileinfo, manifest nem reescrita de assetindexer** — apenas arquivo por arquivo. Se houver detecção defensiva de magic/fallback, ela não é requisito do fluxo; o padrão é raw direto.
- **Conta**: key (mascarada ou completa), status, validade/expiração/dias restantes, dispositivo (modelo + identificador `utsname.machine`), versão do iOS, build do iOS (`kern.osversion`), versão/build do app, compatibilidade/rota de acesso (`worse_query`/`hotd0g`/indisponível), função ativa e botão **Sair**. Atualizar via `/api/external/me`; mostrar dados locais do dispositivo.
- **Acesso/containers**: reaproveitar `WQAccess` / `WQHotdog` / `WQLns` do WQ Files. No launch/login rodar `wq_load_display_names()` e checagem de saúde em background. Resolver container por `wq_ls_container_paths(NULL)` + `wq_bundle_id_for_container(path)` == `com.dts.freefireth`; fallback listar `/private/var/mobile/Containers/Data/Application` + `wq_container_label`. Se iOS 18/27 com rota hotd0g e faltar carrier, oferecer `UIDocumentPickerViewController` de pasta (On My iPhone) e `wq_hotdog_set_carrier_url`. Se não houver acesso, mostrar diagnóstico/erro; não fingir injeção.
- UI/arquivos: telas novas em Objective-C UIKit (padrão do projeto), arquivos `EX*.h/.m`; `main.m` só troca a fábrica `wq_make_root_view_controller` para `[EXRootController new]`; UI antiga do WQ Files permanece compilada mas inacessível. Não usar Swift novo (a não ser que indispensável) para simplificar o build (`build.sh`).
- Build: adaptar `build.sh` (incluir os novos `.m`, renomear payload/app/executável/ipa, manter validações ou ajustá-las a Info.plist novo), `Info.plist` (display name, bundle, versão, executável), entitlements. Manter `MinimumOSVersion=15.0`.
- Não logar key/token em NSLog/arquivos; não colocar key em UserDefaults.

## Donos (write scopes)
- **backend**: `proxyremote/backend/**`, testes novos de backend em `proxyremote/tests/` (não editar testes de frontend/iOS), `API.md`, `ARCHITECTURE.md`.
- **admin-ui**: `proxyremote/web/admin.html`, `admin.js`, `reseller.html`, `reseller.js`, `assets/css/panel.css`.
- **design**: `external-ios/EXTERNAL-DESIGN.md`, `external-ios/Design/**`, `external-ios/icons/**` (novo ícone do app; não tocar no resto do fork).
- **ios-core**: todos os novos `external-ios/EX*.h/.m` de serviço (API, Keychain, device, injector), `main.m`, `build.sh`, `Info.plist`, `entitlements*.plist`, `external-ios/EXTERNAL-README.md`; NÃO editar arquivos de UI `EXRootController/EXLogin/EXHome/EXAccount/EXTheme/EXBackground` (iOS-UI).
- **ios-ui**: `external-ios/EXRootController.{h,m}`, `EXLoginViewController.{h,m}`, `EXMainTabController.{h,m}`, `EXHomeViewController.{h,m}`, `EXAccountViewController.{h,m}`, `EXTheme.{h,m}`, `EXBackgroundView.{h,m}`, `EXFunctionCardView.{h,m}`, `EXSuccessModal.{h,m}` (usar `EXServices.h` do ios-core; combinar interfaces via mensagens).
- **infra**: `external-ios/BUILD-EXTERNAL.md`, `.github/workflows/**`, revisão de build/entitlements/CI; não editar main.m/Info/build.sh sem alinhar com ios-core.
- **tester**: `proxyremote/tests/test_external_*.py`, `external-ios/tests/**`, `proxyremote/TEST-REPORT.md`; QA independente.
- Lead: integração, deploy do site/backend na VPS, build final/entrega, coordenação.

## Restrições
- Não acessar/deployar VPS sem o lead. Trabalhar no repositório local.
- Não quebrar a plataforma PROXY REMOTE existente (site, 5 funções, admin/reseller, trava de login, BYPASS, logs limpos). Rodar testes relevantes.
- Fork GPL-3.0: manter LICENSE e créditos; nome do app EXTERNAL IOS; não remover atribuições do WQ Files.
- Não há Xcode/macOS nesta máquina Windows: iOS será validado por revisão estática + checklist; build/CI documentado para Mac/GitHub Actions.
