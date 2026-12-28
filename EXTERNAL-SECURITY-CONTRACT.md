# EXTERNAL IOS — contrato de segurança v2 + keys por produto

**Status:** autoritativo para backend, admin/reseller e app iOS (build **2**, versão 1.0.1).
**Objetivo do usuário (18/12/2026):** (1) ao gerar keys no admin/reseller, escolher o **produto** `PROXY IOS` ou `EXTERNAL - IOS`; a key só vale para o produto escolhido; (2) EXTERNAL com API **AES-256-GCM**, **nonce**, **timestamp**, **anti-replay**, **device binding**, **anti-crack** e proteção contra roubo de arquivos / uso sem licença / reutilização de key.

> **Honestidade:** proteção client-side nunca é “impossível de quebrar”. A fronteira de segurança real é o servidor: key por produto, device binding, sessão assinada, AEAD por sessão e revogação. As camadas do app (pin da chave pública ECDH, anti-debug/jailbreak, Keychain, sem cache de asset) elevam bastante a barra; não usar App Attest porque não há conta Apple Developer. Nada de segredo privado no app/repo.

## 1. Produtos e keys

- `keys.product` ∈ `proxy_ios` (default e **todas as keys existentes**), `external_ios`. Migração DB **v4**: `keys.product TEXT NOT NULL DEFAULT 'proxy_ios'`; `keys.external_device_id TEXT NULL`; `keys.external_device_bound_at INTEGER NULL`; `external_nonces(session_id TEXT, nonce TEXT, expires_at INTEGER, PRIMARY KEY(session_id, nonce))`; ajustar `external_sessions` para guardar `device_id`, `enc_key`, `mac_key` (ou equivalentes), `expires_at`.
- **Gerar key**: `POST /api/admin/keys/generate` e `POST /api/reseller/keys/generate` aceitam `product`: `"proxy_ios"` (default se omitido, compatível com chamadas antigas) ou `"external_ios"`. Validar; produto inválido → 422. Custo em créditos do reseller **igual** para ambos. Resposta: cada item de `keys` inclui `product`; `/api/{admin,reseller}/keys` e listagens incluem `product` (e `external_device_bound`/device mascarado se útil). Admin e reseller podem gerar ambos.
- **Validação de produto (server-side, obrigatória)**:
  - `/api/external/login` e todo `/api/external/*`: só key `external_ios`. `proxy_ios` → `invalid_key` (mensagem genérica; não revelar que existe).
  - Login/refresh/`/api/user/me`/IP/keys/assinatura e demais rotas do app web/proxy: só key `proxy_ios`. `external_ios` → mesma resposta genérica de key inválida (401/403). Nenhuma rota web/proxy pode aceitar external key; nenhuma rota external pode aceitar proxy key.
  - Chaves antigas (44 no deploy) viram `proxy_ios` e continuam funcionando no PROXY REMOTE; não valem no EXTERNAL.
- **Device binding (anti-compartilhamento/reuso)**: no primeiro login external, `keys.external_device_id = device.id` (UUID estável do app) e `external_device_bound_at=now`. Login de outro `device.id` para a mesma key → 403 genérico (`code:"device_mismatch"`), sem sesão/token. Login do mesmo device renova sessão normalmente. Admin/reseller: `POST /api/{admin,reseller}/keys/{id}/external-device/reset` limpa binding + apaga sessões/nonces da key; UI oferece “Desvincular dispositivo” (só keys external) com confirmação. Revogar/expirar key mata sessões/nonces.
- Reseller continua só podendo operar keys do próprio `reseller_id`; admin qualquer uma.

## 2. Primitivas criptográficas

- **ECDH P-256 (secp256r1)** + **HKDF-SHA256** + **AES-256-GCM** + **HMAC-SHA256**.
- Servidor usa **par ECDH P-256 estático**:
  - Pública (raw X9.63 não comprimida, 65 bytes, base64) — **pinada no app**; kid `ex-k1`:
    `BGsNoPXcGLpS0MBTSxongfC2dCej9in7rijaI2ERpO74YDEpzrUS3e4Y6c6DtNtjJHMyAr5o9bnqEWZtIfgJrP4=`
  - Privada: 32 bytes raw, base64, **somente no servidor** via env `EXTERNAL_ECDH_PRIVATE_KEY` (o lead guarda em `.vps-tools/external-ecdh-private.b64` e injeta no unit/systemd; nunca no repo/ZIP). `EXTERNAL_ECDH_KID=ex-k1`. Rotação futura exige novo app; sem fallback plaintext.
  - Python: `cryptography` (`ec.SECP256R1`, `ECDH`, `HKDF`, `AESGCM`); funciona com 3.4.8 (VPS) e 48 (local). Sem dependência nova além de `cryptography` já existente.
- App: gera **par efêmero P-256 por login**; guarda a privada só em memória durante o login; envia a pública raw 65 B + `client_nonce` 16 B aleatórios. Deriva `shared = ECDH(client_priv, server_pub_pinada)`.
- `server_nonce` 16 B e `salt` 16 B aleatórios por login (server). Derivação (ambos os lados):
  - `salt_full = client_nonce || server_nonce || salt` (48 bytes)
  - `enc_key = HKDF-SHA256(ikm=shared, salt=salt_full, info="EXTERNAL-IOS|v2|enc", len=32)`
  - `mac_key = HKDF-SHA256(ikm=shared, salt=salt_full, info="EXTERNAL-IOS|v2|mac", len=32)`
  - usados só naquela sessão; nunca em logs/UserDefaults; apagar no logout/401/expiração. Guardar em Keychain (com o token e a key).
- App: CryptoKit (Swift) ou CommonCrypto/Security equivalente; o resultado precisa interoperar byte a byte com o Python. `cryptography` HKDF usa `salt=salt_full` e `info` ASCII acima; ECDH shared secret = coordenada x de 32 bytes (X9.63), igual ao CryptoKit `sharedSecretFromKeyAgreement` (32 B). AES-GCM: nonce 12 B, tag 16 B, AAD ASCII abaixo.
- App build mínimo: **CFBundleShortVersionString 1.0.1 / CFBundleVersion 2**; header `X-EX-BUILD: 2`. Server pode rejeitar build <2 (config; default 2). Rotas v1 plaintext são **removidas/desativadas** (400/404/401), sem fallback.

## 3. Login v2 — `POST /api/external/login`

Request JSON (HTTPS):
```json
{"v":2,"key":"XXXX-XXXX-XXXX","product":"external_ios",
 "device":{"id":"<uuid estável>","model":"iPhone...","os_version":"18.5","os_build":"22F76","app_version":"1.0.1","app_build":"2","route":"hotd0g"},
 "client_pub":"<b64 65 B>","client_nonce":"<b64 16 B>","ts":1790000000}
```
- Validar: `v==2`, `ts` dentro de **±120 s**, `client_pub` 65 B começando `0x04`, `client_nonce` 16 B, `device.id` UUID/1..64 chars; `key` normalizada; `product` se enviado deve ser `external_ios`; key **external**, status pending (→active) ou active, não expirada/revogada; device binding; limite de tentativas (ex.: 10 falhas/5 min por IP+key → 429 `rate_limited`).
- **Sessão**: `token` 32 B aleatórios; guardar só SHA-256; `sid` aleatório; `expires_at = min(key.expires_at, now + 7 dias)`; invalidar/apagar **todas** as sessões+não-nonces anteriores da mesma key (uma sessão ativa por key); guardar `enc_key`/`mac_key` (idealmente cifradas com `app_secret`; se raw, DB 600), `device_id`, `key_id`, `created_at`, `last_seen_at`; limpar sessões/nonces expirados.
- **Resposta de sucesso (envelope login — tudo sensível cifrado)**:
```json
{"v":2,"alg":"AES-256-GCM","kid":"ex-k1","server_nonce":"<b64 16>","salt":"<b64 16>",
 "ts":1790000000,"nonce":"<b64 12>","data":"<b64 ciphertext>","tag":"<b64 16>"}
```
  - `AAD = b"EXR2|RESP|" + b"POST /api/external/login" + b"|" + client_nonce_b64 + b"|" + str(ts) + b"|" + nonce_b64` (ASCII).
  - Plaintext (JSON) = payload de sessão: `{"ok":true,"token":"<token>","session_id":"<sid>","key":{id,masked,status,expires_at,days_left,product:"external_ios"},"functions":[...mesmo shape atual...],"active_function":...,"active_asset":...,"config":{...}}`. (Pode reutilizar o payload atual de `/me`; token só aqui, nunca em texto claro.)
- **Erros de login** (sem sessão): HTTP 4xx JSON **plaintext** `{"v":2,"ok":false,"code":"invalid_key|key_expired|key_revoked|device_mismatch|unsupported_build|bad_request|rate_limited","ts":...}`; mensagens genéricas; sem detalhes de key/device. App mapeia para PT-BR.
- App: decifra com `enc_key`/AAD; rejeita tag inválida, `ts` fora de ±120 s e reuso de nonce de resposta; guarda `token`, `enc_key`, `mac_key`, `sid`, device id/key no Keychain; descarta `client_priv`; só então considera autenticado.

## 4. Requisições autenticadas assinadas

Headers em **toda** chamada autenticada (`/me`, `/function`, `/asset`, `/logout`):
- `Authorization: Bearer <token>`
- `X-EX-TS: <unix segundos>`
- `X-EX-NONCE: <b64 16 B aleatórios>`
- `X-EX-SIG: <hex minúsculo HMAC-SHA256(mac_key, canonical)>`
- `X-EX-V: 2`, `X-EX-BUILD: 2`

Canonical (ASCII, `\n` não; usa `|`):
```
EXR2|REQ|<METHOD>|<PATH_WITH_QUERY>|<TS>|<NONCE_B64>|<HEX_SHA256_BODY>
```
- `PATH_WITH_QUERY` exatamente como enviado (ex.: `/api/external/me`, `/api/external/functions/ext_hs_alto/asset?format=raw`); body vazio → SHA-256 de zero bytes; JSON com encoding exato dos bytes enviados. App assina os bytes reais.
- Server valida (nessa ordem): token hash → sessão existente/não expirada → key external/active/não expirada/revogada → device id igual ao da sessão/key → `ts` ±120 s → nonce ainda não usado (inserir em `external_nonces` com expiração now+300; PK `(session_id, nonce)`; conflito = replay 401) → SHA-256(body) → HMAC constant-time. Falha = HTTP **401** (ou 403) plaintext `{"v":2,"ok":false,"code":"unauthorized","ts":...}`; app trata 401 como sessão inválida: limpa sessão e volta ao login (key fica para auto-login).
- Atualizar `last_seen_at`; `expires_at` nunca além da key. Logout/nova sessão/revogação apaga sessão/nonces.

## 5. Respostas autenticadas — AES-256-GCM

- Para toda requisição autenticada com assinatura válida (inclusive erros lógicos), HTTP **200** com envelope:
```json
{"v":2,"alg":"AES-256-GCM","ts":1790000000,"nonce":"<b64 12>","data":"<b64 ciphertext>","tag":"<b64 16>"}
```
  - `nonce` 12 B aleatório por resposta; `ts` unix do servidor.
  - `AAD = b"EXR2|RESP|" + METHOD + b" " + PATH_WITH_QUERY + b"|" + req_nonce_b64 + b"|" + str(ts) + b"|" + nonce_b64` (ASCII).
  - Plaintext JSON:
    - `GET /api/external/me`: mesmo shape atual de `/me` + `ok:true` (key/functions/active_function/active_asset/config/device...); sem token.
    - `POST /api/external/function` body `{"function_id":"ext_..."}`: sucesso `{"ok":true,"active_function":...,"active_asset":...,"functions":[...]}`; falta de asset/manutenção → `{"ok":false,"code":"function_unavailable","detail":"Função em manutenção ou sem arquivo publicado."}` (HTTP 200 cifrado).
    - `GET /api/external/functions/{id}/asset?format=raw`: sucesso `{"ok":true,"function_id":"...","format":"raw","raw_sha1":"<hex>","raw_size":N,"data":"<b64 dos bytes RAW exatos>"}`; **somente `format=raw`**; gzip não é usado pelo app external; erro lógico `{"ok":false,"code":"..."}`. `data` decifrado só em memória; app confere `raw_size`+`raw_sha1` antes de gravar; nunca logar/gravar ciphertext/plaintext como asset.
    - `POST /api/external/logout`: `{"ok":true}` cifrado; apaga sessão/nonces; app limpa Keychain/sessão.
  - App: decifra com `enc_key`/AAD, valida `ts` ±120 s e nonce de resposta não repetido (cache últimos ≥32 nonces), só então usa; erro de decifragem/validade = não aplicar dados, mostrar erro; nunca usar payload plaintext. 
- **Não há** mais resposta plaintext de `/me`, `/function`, `/asset`, `/logout`; não há rota de asset sem assinatura; remover/desativar `/api/external/*` v1 plaintext.

## 6. Camadas anti-crack / antifraude

Server-side (fronteira real):
1. Keys por produto (seção 1) e device binding (1 device/key; reset só admin/reseller).
2. Sessão única por key (novo login invalida a anterior), token 32 B só como hash, expira ≤7 dias e ≤expiração da key, revogação/expiração mata sessões na hora.
3. Login HMAC? login usa ECDH+AEAD; requisições HMAC-SHA256 com body hash; nonce/timestamp/replay; respostas AEAD com AAD ligado a método+path+nonce da requisição (impede trocar/colar respostas).
4. Limite de tentativas de login; erros genéricos; sem enumeração; sem logar key/token/segredos; CORS/rotas separadas.
5. Assets só via envelope cifrado autenticado; nunca URL estática/plaintext; `external_ios` key não acessa nada web/proxy e vice-versa.
6. `min_app_build` (2) no login/headers; v1 desativado; se key expirar/revogar durante a sessão, requests seguintes falham.
7. `external_sessions` com chaves simétricas protegidas (ideal cifrar com `app_secret`/AES-GCM ou DB 600; nunca retornar em APIs).
8. Rate limit simples de requisições por sessão (opcional, ex.: 60/min) → 429.

App (defense in depth):
1. Pinar a chave pública ECDH do servidor (constante acima; sem fallback; se inválida, abortar login). TLS padrão/ATS estrito; a chave estática pinada autentica a sessão mesmo se o TLS for intermediado sem a privada do servidor.
2. `EXSecurityGuard` (novo): detectar debugger (`sysctl` P_TRACED), `DYLD_INSERT_LIBRARIES`, `frida`/portas 27042, paths clássicos de jailbreak/hooking; se comprometido, bloquear login/refresh/ativos e exibir erro genérico (manter opção de não bloquear em builds debug? default bloquear). `ptrace(PT_DENY_ATTACH)` pode ser incluído (build sideload; não App Store).
3. Keychain: `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` (key, token, enc/mac keys, device_id); sem UserDefaults/arquivos/logs; apagar tudo no logout/401/expiração/revogação. `device.id` = UUID aleatório persistido no Keychain (sobrevive a reinstalação enquanto Keychain persistir); se perder, admin/reseller faz reset de dispositivo.
4. Zero cache persistente de asset/resposta; raw só em memória; zerar buffers sensíveis quando possível; backup do `assetindexer` original continua permitido (é o jogo original). Não embutir assets nem chave privada no app.
5. Validar no app: `v`, `kid`, tamanho/prefixo `0x04` da pub, `ts`, nonces, SHA-1/size do asset, `ok`; nunca “pular” login por falha de decrypt/rede. UI de erro clara, sem fallback para API v1.
6. Obfuscação leve de strings/chave pública (split/XOR) e remoção de logs de debug; sem segredos estáticos além da pública; aceitar que binário pode ser patchado — servidor continua barrando sem sessão/chave/device.
7. Atualizar Conta/versão: 1.0.1 (build 2); eventual linha “Produto: EXTERNAL - IOS · Proteção AES-256-GCM” (opcional).

## 7. Critérios de aceite / testes obrigatórios

Backend (`proxyremote/tests/test_external_security.py` + atualizar existentes):
- Migração v4 preserva keys/functions; 44 keys antigas `proxy_ios`; external key só external; product validation em generate/list; reseller com ambos; reset binding.
- Fluxo v2 completo com par ECDH de teste: login → decifra payload (token etc.) → assina `/me` → decifra → ativa/baixa asset (raw em base64, SHA-1/size) → logout; shapes equivalentes aos atuais.
- Negativos: key proxy no external e external no web; device diferente; key revogada/expirada; token errado/ausente; HMAC inválido/body/path/method adulterado; nonce repetido; ts velho/futuro; tag/ciphertext adulterado; AAD trocado; resposta replay; nova sessão invalida antiga; logout/revogação invalidam; asset sem assinatura → 401; v1 plaintext desativado; rate limit; build <2.
- UI admin/reseller: seletor de produto gera key do produto certo; badge na lista; reset de dispositivo; E2E/contrato atualizados; bump cache-busting.
- iOS estático/clang/CryptoKit build: rodar verifier/static + build no GitHub Actions (lead); testes de interoperabilidade podem usar vetores gerados pelo backend (ex.: fixture JSON com pub/cliente/nonce/chaves/AAD/tag) para garantir AES-GCM/HKDF/ECDH iguais.
- Documentar em `API.md`, `ARCHITECTURE.md`, `TEST-REPORT.md`; trecho de segurança e limitações honestas.

## 8. Fora de escopo / riscos residuais

- Sem App Attest/DeviceCheck (sem conta Apple Developer); sem hardware-backed key attestation.
- Atacante com jailbreak/controle total do aparelho e engenharia reversa pode bypassar checagens locais e UI; não consegue derivar a `enc_key` sem a privada do servidor e não passa no device binding sem a key; mitigar com rotação de chave estática e monitoramento se necessário.
- Se `EXTERNAL_ECDH_PRIVATE_KEY` vazar, gerar novo par/kid e publicar app atualizado; sessões antigas não têm forward secrecy (chave estática); rotação periódica recomendada.
- Multi-worker: nonce/limites devem usar DB (não memória) para valer com mais de um worker; SQLite do projeto é single-process, mas usar DB é robusto.
- TLS/HTTPS continua obrigatório (o app usa `https://proxyios.online`); a criptografia de aplicação é uma camada adicional, não substitui TLS.

## 9. Servidor — hardening v8 (task-76): rate limits, auditoria, atestação, idle

Aditivo **compatível** com clientes atuais (1.2.1/1.2.4, build >= 2): nada muda no
canonical/HMAC, nos AADs, nos envelopes, nos shapes do login/`/me` ou no mínimo de build.
Itens marcados **obrigatórios** são server-side; o app só precisa enviar `app_integrity`
(seção 10) e tratar 429/403/401 como descrito.

### 9.1 `app_integrity` no servidor (opcional; clientes antigos sem o campo seguem aceitos)

- **Login** (`POST /api/external/login`): campo JSON top-level `app_integrity` (em claro, como
  `product`/`device`); fallback: header `X-EX-INTEGRITY`. **Requests autenticadas**: header
  `X-EX-INTEGRITY: <base64 standard do JSON>` (aceito também no body JSON do `POST /function`;
  o header não entra no canonical/HMAC). **Reporte**: `POST /api/external/integrity` (§9.3).
- Campos (ver seção 10): `schema` (se presente, 1), `guard` (`"ok"`|`"compromised"`), `threat`
  (`"none"` ou resumo), `build`, `version`, `bundle`, `signing_id`, `device_id`, `os`,
  `os_build`, `model`, `machine`, `ts`, extras `application_identifier`, `identity_ok`,
  `soft_signals`, `injected_images`. Extras desconhecidos são ignorados.
- **Validação server-side** (qualquer violação → **HTTP 403 plaintext**
  `{"v":2,"ok":false,"code":"integrity_failed","ts":...}`, genérico, sem motivo; sessão do
  request **não** é apagada; no login não ativa key/cria sessão/binding):
  - `guard == "ok"` e `threat` ausente/`"none"`; `guard="compromised"` ou threat ≠ none → rejeita.
  - `build` inteiro `>= EXTERNAL_MIN_BUILD` (2) e **igual** a `device.app_build` (login) ou
    `X-EX-BUILD` (request); ausente/inválido → rejeita.
  - `bundle` na allowlist: `com.apple.mobile.MobileHouseArrest`, `sagittarius3983.giraffe7620`,
    `com.proxyremote.externalios` (env `EXTERNAL_INTEGRITY_BUNDLES` csv sobrescreve).
  - `device_id` igual a `device.id` (login) / `session.device_id` (request).
  - `ts` se presente: int ±120 s do relógio do servidor (replay já é bloqueado por nonce/ts).
  - `schema` se presente: 1. `guard/build/bundle/device_id` são obrigatórios quando o objeto
    é enviado; `threat` ausente = `"none"`; `ts` ausente é tolerado.
  - **`os`/`os_build`/`model`/`version` divergentes NÃO rejeitam**: aceita + evento
    `device_info_changed` (login e primeiro request que promove a sessão). `build` divergente
    continua rejeitando. `signing_id`/`application_identifier` são registrados (assinatura
    sideload varia; sem allowlist). `identity_ok=false` e `soft_signals`/`injected_images`
    (tweaks benignos, ElleKit/Substrate/Substitute/libhooker, TrollStore) são **SOFT**: nunca
    rejeitam; registrados no detail de `integrity_ok`/`integrity_report` e geram
    `integrity_soft_signal` (info) quando não vazios.
- **Ausente**: aceito; a sessão é marcada `external_sessions.integrity="absent"` e o login
  gera evento `integrity_absent` (requests sem header não geram evento). Com atestação válida:
  `integrity="ok"`, `integrity_last_at=now`, evento `integrity_ok` (login; no request, quando
  promove a sessão ou a cada ≥1 h). `integrity`/`integrity_last_at` são internos (não vão em
  `/me` nem em outro payload). `integrity_failed` é evento warning com `reason` interno
  (`compromised`, `threat`, `build_mismatch`, `build_old`, `build_invalid`, `bundle_not_allowed`,
  `device_mismatch`, `ts_out_of_window`, `ts_invalid`, `schema`, `malformed`, `field_invalid`).

### 9.2 Rate limits extras (todos em SQLite `external_rate_limits`; multi-worker; 429 plaintext)

Formato da resposta: HTTP **429** `{"v":2,"ok":false,"code":"rate_limited","ts":...}` (igual ao
login). **O app deve tratar 429 como não-fatal: backoff/retry; NÃO limpar Keychain/sessão.**
Janelas fixas alinhadas ao epoch; contadores em DB; janelas antigas são limpas.

| bucket | limite default | env | observação |
|---|---|---|---|
| login falhas `(IP, key)` | 10 / 5 min | `EXTERNAL_LOGIN_FAIL_LIMIT` | inalterado (task-30); sucesso do par limpa |
| login falhas por **IP** (global) | 40 / 5 min | `EXTERNAL_LOGIN_IP_FAIL_LIMIT` | conta falhas de credencial/integridade; **sucesso de qualquer key no IP zera**; generoso p/ NAT/CGNAT |
| login falhas por **device.id** | 25 / 10 min | `EXTERNAL_LOGIN_DEVICE_FAIL_LIMIT` | sucesso do device zera |
| emissão de sessões `(IP, key_ref)` | 20 / 5 min | `EXTERNAL_LOGIN_ISSUE_LIMIT` | `key_ref` = SHA-256 truncado (não a key); limita novos logins |
| requests por sessão (geral) | 120 / min | `EXTERNAL_SESSION_RPM` | todas as rotas autenticadas válidas (HMAC ok) |
| `GET /asset` por sessão | 30 / min | `EXTERNAL_ASSET_RPM` | além do geral; protege banda/abuso |
| `POST /function` por sessão | 30 / min | `EXTERNAL_FUNCTION_RPM` | além do geral; protege ativar/desativar |
| reports de integridade por IP | 10 / 10 min | `EXTERNAL_INTEGRITY_REPORT_IP_LIMIT` | `POST /api/external/integrity` |
| reports de integridade por device | 10 / 10 min | `EXTERNAL_INTEGRITY_REPORT_DEVICE_LIMIT` | idem |

- Login: contadores de falha (IP/device) são incrementados em `invalid_key`, `key_revoked`,
  `key_expired`, `device_mismatch` e `integrity_failed`; `bad_request`/`unsupported_build` não
  contam. Um sucesso zera `login_fail_ip:<ip>`, `login_fail_device:<device>` e as falhas do par
  `(IP,key)`. Ao atingir o limite, as tentativas seguintes levam 429 até a janela virar (não há
  reset por sucesso depois de bloqueado).
- Requests: o rate por sessão só conta requisições com HMAC válido (garbage de assinatura não
  queima a cota); o nonce é consumido antes do HMAC e do rate — após 429, use nonce novo.
- Auditoria de rate limit: evento `rate_limited` (warning) com `detail.scope` ∈
  `login_ip_key`, `login_ip_global`, `login_device`, `login_issue`, `session`, `asset`,
  `function`, `integrity_report_ip`, `integrity_report_device`, e `detail.limit`.

### 9.3 Reporte de comprometimento — `POST /api/external/integrity` (público, best-effort)

- Sem `Authorization`/key/token. Body JSON: `{"app_integrity": {...}}` (ou `{"v":2,"app_integrity":...}`;
  aceito o objeto direto no topo se contiver `guard`). Limite ~16 KiB.
- Validação apenas estrutural/ts±120 para classificar; **nunca** autoriza, cria sessão ou toca
  key/licença. Aceite: HTTP **200** `{"v":2,"ok":true,"ts":...}`; JSON/objeto inválido: **400**
  `{"v":2,"ok":false,"code":"bad_request","ts":...}`; rate: **429** `rate_limited`.
- `guard="compromised"`/threat≠none/bundle fora da allowlist/build inválido/device ausente →
  evento `integrity_failed` (severity warning; `detail.source="report"`, `reasons`, `guard`,
  `threat`, `build`, `bundle`, `version`, `signing_id`, `os`, `model`, `identity_ok`,
  `soft_signals`, `injected_images`); senão `integrity_report` (info); com sinais soft não
  vazios também `integrity_soft_signal` (info). O app pode reportar best-effort 1×/processo/10 min.

### 9.4 Idle timeout de sessão

- Além do TTL absoluto (`expires_at <= min(key.expires_at, now+7d)`), a sessão expira por
  **inatividade**: `now - last_seen_at >= EXTERNAL_SESSION_IDLE_SECONDS` (default **86400 s = 24 h**,
  mínimo 300; env configurável; o limiar é inclusivo — no segundo exato de ociosidade já expira, i.e. `last_seen_at <= now - IDLE`). `last_seen_at` atualiza a cada request válido.
- Expirada/ociosa → **HTTP 401 plaintext** `{"v":2,"ok":false,"code":"unauthorized","ts":...}`;
  sessão + nonces são apagados; evento `session_expired` (`reason:"idle"`/`"absolute"`). O app
  trata 401 como sessão inválida → relogin automático com a key do Keychain (device binding
  preserva; mesmo device renova). Sessões ociosas são limpas no startup e no login.

### 9.5 Auditoria / anti-sharing — `external_security_events`

- Tabela append-only (DB v8): `id, ts, event, severity, ip, device_id, key_id, session_id, detail`
  (JSON curto, sanitizado). **Nunca** grava key/token/chaves/senha/HMAC; `key_id` é o UUID da
  key; `detail.key_ref` é hash truncado; `device_id`/`ip` são identificadores de abuso.
  Retenção default 30 dias (`EXTERNAL_SECURITY_EVENT_RETENTION_DAYS`), limpeza no startup/login.
- Eventos: `login_ok` (info; detail build/version/integrity/replaced), `login_failed`
  (detail `code`, `key_ref`), `device_mismatch` (login ou binding da sessão), `auth_failed`
  (detail `reason`: `session_not_found`, `key_product`, `key_revoked`, `key_expired`,
  `session_key_invalid`, `missing_token`), `invalid_signature` (`hmac`/`malformed`),
  `invalid_nonce` (`replay`/`malformed`), `invalid_timestamp` (`out_of_window`/`malformed`),
  `invalid_request` (`unsupported_build`/`missing_version_headers`), `integrity_ok`,
  `integrity_absent`, `integrity_failed`, `integrity_soft_signal`, `integrity_report`,
  `device_info_changed` (`fields`: os/os_build/model/app_version), `rate_limited`, `session_expired`,
  `session_replaced` (novo login apagou a sessão anterior), `logout`, `key_new_ip`,
  `key_multi_ip` (≥ `EXTERNAL_KEY_MULTI_IP_THRESHOLD=3` IPs distintos em 24 h), `multi_key_device`
  (≥ `EXTERNAL_DEVICE_MULTI_KEY_THRESHOLD=3` keys external vinculadas ao mesmo `device_id`),
  `device_reset` (admin/reseller; detail `by`, `bound_was`, `actor_id`).
- **Detecção é sinal/auditoria, não bloqueio**, para `multi_key_device`/`key_multi_ip`/
  `device_info_changed`/soft signals (evita falso positivo em NAT/troca de aparelho/tweaks).
  Bloqueios duros: device binding, sessão única, build mínimo, rate limits, `integrity_failed`.
- Admin (somente `require_admin`; 401 sem sessão, 403 para reseller):
  - `GET /api/admin/external/security/summary?window=86400` (60..604800 s) → `{ok, generated_at,
    window_seconds, since, events_total, by_event, by_severity, active_sessions,
    rate_limited, integrity:{ok,absent,failed}, multi_key_device_alerts, key_multi_ip_alerts,
    top_ips, top_devices, limits:{...}}` (`limits` mostra os defaults acima).
  - `GET /api/admin/external/security/events?limit=100&event=&severity=&since=&until=` (limit
    1..500) → `{ok, items:[{id,ts,event,severity,ip,device_id,key_id,session_id,detail}], total, limit}`,
    mais recentes primeiro; `detail` parseado como JSON quando possível.

### 9.6 DB v8 e deploy (sem deploy automático; lead aplica com backup)

- `meta.schema_version = "8"`. Novas tabelas `external_security_events`, `external_rate_limits`;
  `external_sessions.integrity TEXT NOT NULL DEFAULT 'absent'` e `integrity_last_at INTEGER`.
  Migração v7→v8 **idempotente** no startup (`init_db`) / `migrate_schema`: `ALTER TABLE`s,
  `CREATE TABLE/INDEX IF NOT EXISTS`; **preserva** keys/functions/sessions/`external_sessions`
  existentes (sessões antigas ficam `integrity='absent'` e continuam válidas). Nenhuma env nova
  é obrigatória (defaults acima); `EXTERNAL_ECDH_PRIVATE_KEY` continua obrigatória para o login.
- Deploy: backup do `DATA_DIR`/DB → atualizar backend → reiniciar (migração automática) →
  `pytest tests/test_external_security_extra.py tests/test_external_security.py ...` → smoke.
  Clientes 1.2.1/build≥2 continuam logando sem `app_integrity`; 1.2.4/build 20 envia a atestação.
- **Limites honestos**: rate limit por sessão é por bucket `sid` (não por key/IP); janela fixa
  (pode permitir rajada na virada); `multi_key_device`/`key_multi_ip` não bloqueiam por default
  (só auditam); sem rate-limit de staff login nesta task (escopo external); 429 não invalida
  sessão; atestação é auto-declarada (cliente comprometido pode mentir/omitir) — a fronteira
  real continua produto + binding + sessão + AEAD/HMAC + revogação; reporte público é
  best-effort e pode ser forjado (só audita, rate-limited). `_rate_touch`/auditoria são
**fail-open** em erro de DB (não derrubam tráfego legítimo; erro logado). A tabela legada
`external_login_failures` guarda `key_norm` (formato da key, não token) para o limite
por (IP,key); eventos/API/buckets novos usam `key_ref` hash. `EXTERNAL_LOGIN_FAIL_LIMIT`
é configurável por env (default 10).

## 10. Cliente IPA — task-75: anticrack extra + atestação `app_integrity` (1.2.4/build 20)

**Escopo:** `external-ios` (task-75); servidor correspondente na §9 (task-76).
Defense in depth: a fronteira continua sendo o servidor (key/produto, device
binding, sessão assinada, AEAD, revogação, atestação); as checagens locais
dificultam patch/injeção. **Sem bump** (mantido 1.2.4/build 20); não foram
tocados bypass/VPN/UI/ícones/EXInjector, rotas ou backend. Sem teste em device;
deploy é do lead.

### 10.1 Anti-injeção / anti-hook (`EXSecurityGuard`)

- **Imagens dyld:** `_dyld_image_count()` + `_dyld_get_image_name()` enumeram as
  imagens carregadas neste processo; basenames por
  `+hardInjectedImageMarkers`/`+softTweakImageMarkers` (split-string leve),
  consultados por `+isHardInjectedImagePath:`/`+isSoftTweakImagePath:`.
  - **HARD (bloqueia):** Frida/`libfrida`/gadget, cycript/cynject →
    `EXSecurityHardInjectedImages()` no `_detectThreat` →
    `EXSecurityThreatInjectedLibrary` (`injected_lib`). É instrumentação clara
    neste processo.
  - **SOFT (NUNCA bloqueia):** Substrate, libsubstitute, libhooker, ElleKit,
    tweak inject/loader/support. Um ambiente TrollStore/JB legítimo pode
    carregá-las em todos os processos; hard block derrubaria o usuário.
    Vão só no `app_integrity` como `soft_signals:["tweak_image"]` e
    `injected_images:[basenames]` (sem paths); `guard="ok"`, `threat="none"`.
  - Sem bloqueio por path de app/sistema/TrollStore/loader; executável principal
    ignorado; marcadores não incluem `TrollStore`, `/System/Library`,
    `ExternalIOS`, `MobileHouseArrest`, UIKit/Foundation.
- **Env/DYLD:** `DYLD_INSERT_LIBRARIES`/`FRIDA_GADGET` (já existiam) + qualquer
  chave `DYLD_*`/`FRIDA_*` no ambiente. **Portas Frida:** 27042/27043 (já
  existiam) + 27044. **JB paths:** lista clássica pré-existente (Cydia/Sileo/
  Zebra/sshd/`/var/jb`/`/Library/MobileSubstrate`/`/usr/lib/libsubstrate|
  libsubstitute|libhooker|libfrida-gadget` etc.) + só
  `/usr/lib/libcycript.dylib`/`libcynject.dylib`; **não** foram adicionados
  paths hard para ElleKit/TweakInject/Substitute (ficam como sinal soft de
  imagem). Debugger `P_TRACED`/`PT_DENY_ATTACH` inalterados; simulador isento
  por `EXTERNAL_SIMULATOR` (`EX_SECURITY_STRICT_SIM=1` força).
- **Identidade/versão:** allowlist hard de bundle =
  `com.apple.mobile.MobileHouseArrest` (IPA/tipa), `sagittarius3983.giraffe7620`
  (variante appid task-60) e `com.proxyremote.externalios`; executável
  `ExternalIOS`. `CFBundleShortVersionString`/`CFBundleVersion` esperados
  `1.2.4`/`20` (`EXSecurityExpectedAppVersion/Build`; acompanhar em bump —
  verify/testes comparam com Info.plist e `EXAPIBuild`). Bundle fora da
  allowlist → `bundle_mismatch`; Info/versão adulterada → `build_mismatch`
  (hard). `SecTaskCopyValueForEntitlement("application-identifier")` +
  `SecTaskCopySigningIdentifier` definem `identity_ok` (soft): coerente quando
  o sufixo do app id == bundle, ou signing id == bundle sem app id. Re-sign
  legítimo (AltStore/SideStore/TrollStore/Signulous/wildcard/prefixo `dev.`)
  **não** bloqueia; `identity_ok=false` vira `soft_signals:["identity_mismatch"]`
  para score/auditoria. **`SecStaticCodeCheckValidity`/CDHash avaliados e NÃO
  usados como gate** (ad-hoc/TrollStore/Signulous alteram requisitos/CDHash;
  falso positivo); nenhum CDHash é enviado.
- **Keychain (avaliado, sem regressão):** mantidos
  `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`,
  `kSecAttrSynchronizable=NO`, `kSecUseDataProtectionKeychain=YES` (já era o
  caso). `WhenUnlockedThisDeviceOnly` foi avaliado e rejeitado: quebraria
  auto-login/background antes do primeiro desbloqueio; `SecAccessControl`
  biométrico idem. Nenhum segredo novo em UserDefaults/log; sem mudança
  insegura de buffers/ARC (nonces/chaves seguem EXCrypto/Keychain existentes).
- `threatIdentifier`: `ptrace`, `dyld`, `injected_lib`, `frida_port`,
  `jailbreak_path`, `bundle_mismatch`, `build_mismatch`, `none` (e `signature`
  reservado; nunca emitido como hard).

### 10.2 Atestação `app_integrity` (schema 1 — fechado com task-76)

- **Objeto:** `{schema:1, guard:"ok"|"compromised", threat, build:"20",
  version:"1.2.4", bundle, signing_id, application_identifier, identity_ok,
  soft_signals:[...], injected_images:[...], device_id, os, os_build, model,
  machine, route, ts}`; `ts` epoch inteiro (login = ts do login; requests =
  agora; ±120 s). Sem segredos. `soft_signals` = `identity_mismatch` (se
  identity falsa), `tweak_image` (libs soft carregadas), `hard_image` (só em
  reporte comprometido); `injected_images` = basenames hard+soft, sem paths.
- **Envio:** login → campo JSON top-level `app_integrity` no corpo de
  `POST /api/external/login` (ao lado de `product`/`device`; resposta
  AEAD/ECDH inalterada). **Todas as requests autenticadas** (e o login) →
  header `X-EX-INTEGRITY: <base64 standard do JSON>` via
  `_plainRequestForPath` (`/me`, `/function`, `/asset`, `/logout`). O header
  **não** entra no canonical `EXR2|REQ|…`/`X-EX-SIG`/AAD/shapes; canonical,
  HMAC, AAD, `X-EX-V:2`, `X-EX-BUILD:20` e envelopes **inalterados**.
- **Validação server (§9/task-76):** `guard="ok"` e `threat="none"`;
  `build` inteiro ≥ min e == `device.app_build`/`X-EX-BUILD`; bundle na
  allowlist; `device_id` == device.id/sessão; `ts` ±120 s; `schema`=1; qualquer
  falha → **403 plaintext `{"v":2,"ok":false,"code":"integrity_failed","ts":…}`**
  genérico, sem apagar sessão; eventos `external_security_events`.
  `os`/`model`/`os_build`/`version` divergentes → evento
  `device_info_changed` (não rejeita); `identity_ok`/`soft_signals`/
  `injected_images` → registrados no meta e evento `integrity_soft_signal`
  (info; não rejeita) para score/auditoria.
- **Compatibilidade:** clientes antigos (1.2.1/build≥2, sem o campo/header)
  seguem aceitos (`integrity=absent`, evento `integrity_absent`); o cliente
  1.2.4 envia atestação. `app_integrity` atual é aditivo; servidor antigo ignora
  campo/header; clientes antigos não têm header/campo. Allowlist cobre
  MHA/TrollStore, appid-sagittarius e standard.
- **Erros no cliente:** `integrity_failed`/`security_blocked`/
  `integrity_required` → `EXErrorCodeSecurityBlocked` **não-fatal**, mensagem
  genérica (“…o ambiente deste aparelho não foi aceito pelo servidor…”), sem
  motivo/detalhe; key/sessão preservadas. `429 rate_limited` →
  `EXErrorCodeRateLimited` **não-fatal** (backoff; não limpa Keychain/sessão;
  `EXErrorIsCredentialFatal` não inclui ambos). `401 unauthorized` (inclui idle
  timeout 24 h da task-76) → relogin automático existente com key do Keychain.
- **Reporte de compromise (público):** quando `isCompromised` bloqueia
  login/refresh/ativação/request, `EXAPIClient.reportIntegrityIfNeeded` envia
  **best-effort, 1×/processo/10 min**, sem key/token/Authorization, `POST
  /api/external/integrity` com `{v:2, app_integrity}` (mesmo objeto;
  `guard="compromised"`, threat; inclui `injected_images` hard+soft). Gate em
  `EXSession._securityBlockedErrorIfNeeded`, login e `_signedRequestForMethod`;
  endpoint público da task-76 só registra (`integrity_failed`/`integrity_report`
  + `integrity_soft_signal`), rate limit por IP/device (10/10 min), nunca
  autoriza/cria sessão; 200/429/404/erros são ignorados; throttle local evita
  loops.

### 10.3 Testes / gates

`tests/test_external_ios_anticrack.py` (6 testes): marcadores hard/soft
decodificados do split + sem falso positivo de path; allowlist/build/executable
e `identity_ok` soft (Signature fora do `_detectThreat`; SecStaticCodeCheckValidity
fora do código); atestação login+header/canonical inalterado; `integrity_failed`
genérico/não-fatal, 429 não-fatal, reporte sem key/token/throttle; Keychain
avaliado/sem regressão; docs/verify. `scripts/verify_external_ios.py`:
`check_anticrack_task75`. Clang device rc=0 nos arquivos alterados. Sem device.

### 10.4 Limites honestos

Guarda local é patchável; `identity_ok` e imagens soft só sinalizam (não
bloqueiam); `SecStaticCodeCheckValidity`/CDHash não são prova;
`soft_signals`/`injected_images`/`identity_ok` são registrados/score no
servidor, **não** rejeitados; reporte depende do deploy da task-76; sem
App Attest/DeviceCheck; um dispositivo com controle total pode remover as
checagens — defesa em profundidade, não invulnerabilidade.

## 11. Servidor v9 — anticrack `@IOSIPACrack`: `session_cert` ECDSA, `activation_ticket` one-use e build >= 22

**Status:** autoritativo para backend e app 1.2.7/build **22** (task-80 backend / task-79 iOS); complementa §9 (v8) sem alterar canonical/HMAC/AAD/envelopes. **Compatível com builds <=21** (não recebem cert/ticket; continuam no fluxo v8 até `min_build=22`).

### 11.1 Chave e formato de assinatura

- **Mesma chave ECDH P-256** do servidor (`EXTERNAL_ECDH_PRIVATE_KEY`) e **mesma pública pinada** no app (`BGsNo…` / `EXAPIPinnedServerPublicKeyBase64`), `kid` = `EXTERNAL_KID` (`ex-k1`). Nenhuma chave/segredo novo no app.
- Assinatura: **ECDSA P-256 + SHA-256**, sobre os **bytes UTF-8 da string `claims`**, formato **ASN.1 DER**, `sig` em **base64url sem padding**. O app aceita padding/standard por tolerância.
- Objeto assinado: `{"claims":"<string>","sig":"<base64url DER>"}`.
- **Somente build >= 22** recebe cert/ticket (`build = app_build do login` / `X-EX-BUILD`). Builds <=21: payloads exatamente como v8 (sem `session_cert`/`activation_ticket`; `app_integrity` opcional).

### 11.2 `session_cert` — certificado de sessão assinado

Top-level no plaintext AEAD de: **login** (junto com `token`/`session_id`), **`GET /me`** (reemissão) e **`POST /function` sucesso** (ativação/desativação; em erro lógico não há cert). O cert **não** vai em `/asset`/`/logout`. `AAD`/envelope inalterados; clientes antigos ignoram o campo extra.

Claims (ordem fixa, sem espaços, `|`-separadas):
```
v=1|sid=<session_id>|kid=ex-k1|did=<device_id>|ths=<sha256(token) hex lower>|fn=<fn_hex>|act=<active_function_id ou ->|iat=<int>|exp=<int>|bld=<int>
```
- `sid` = `session_id` (sid da sessão); `kid` = `EXTERNAL_KID` (`ex-k1`, **não** o UUID da key); `did` = `device.id` da sessão; `ths` = SHA-256 hex minúsculo do token (UTF-8) emitido (mesmo `token_hash` do DB); `act` = **build 22/23 (legado):** `active_function` (slot HS) ou `-`; **build >= 24:** `"+".join(active_ids em sort_order)` ou `-` (ver §13); `bld` = build inteiro (ex.: `22`/`24`).
- `iat=now`; `exp = min(now + EXTERNAL_SESSION_CERT_TTL (default 3600), session.expires_at, key.expires_at)` — curto (1 h), nunca além da sessão/key; `exp - iat <= 3600`. Reemitir em `/me` e `/function` renova `iat`/`exp` e `act`/`fn`.
- **`fn`** (fingerprint de funções+assets): `fn = sha256_hex_lowercase( utf8( linhas + "#act=" + <act> ) )`, onde `<act>` é o do build (legado = slot HS; build>=24 = act canônico `+`; ver §13):
  - pegue **todas as funções do payload** (`functions` — hoje **9 external**, desde a task-81: as 8 originais + `ext_holograma_armas`/HOLOGRAMA ARMAS/icon `weapon`/sort 109; a contagem é dinâmica pelo payload, app aceita 1..64), ordene por `id` em ordem **ASCII/codepoint crescente**;
  - para cada função: `id|raw_sha1|raw_size|gzip_sha1|gzip_size|filename|game_version` (**7 campos**), usando `asset.raw_sha1` / `asset.gzip_sha1` **exatamente como vêm no payload (Base64, sem converter para hex)**, `raw_size`/`gzip_size` em decimal, `filename`/`game_version` strings; **`asset == null` → `id||||||`** (6 pipes vazios);
  - junte as linhas com `;` (sem `;` final) e anexe `#act=<act>`; `sha256` hex minúsculo. `state`/`available`/`icon`/`description`/`sort_order` **não** entram.
  - Valores não podem conter `|`/`;` (ids/filename/game_version atuais não contêm).
- **App** recalcula `fn` do payload recebido e compara com `claims.fn`; valida `v/sid/kid/did/ths/act/iat/exp/bld`, `exp > now`, `exp - iat <= 7200`; qualquer divergência/extra faltando → rejeita o payload e não libera UI/injeção (gate real: `EXRootController`/`EXSession` só avança com cert válido). Em 401/cert inválido: limpar sessão e voltar ao login; em foreground/antes de ativar, chamar `/me` para renovar.
- **`X-EX-SESSION-CERT` (obrigatório em sessão build>=22; validado sempre que enviado)**: `X-EX-SESSION-CERT: <base64 standard do JSON {"claims","sig"}>`. Em **sessão build>=22** o servidor **exige** o header em toda request autenticada — **exceto `GET /me`** (bootstrap/renovação: o app pode omiti-lo se o cert expirou e recebe um cert novo) **e `POST /logout`** (limpeza sempre permitida) — **independentemente do valor de `X-EX-BUILD`**. Ausente nas rotas exigidas → **403 plaintext `session_cert_invalid`** (`reason:"missing"`) + evento. Sempre que enviado (qualquer build), o servidor valida assinatura, `exp` (+ `EXTERNAL_CERT_SKEW_SECONDS`, default 30), `sid`, `ths`, `kid`, `did`, `bld` e formato de `fn`/`act`; não compara `fn`/`act` atuais. **Inválido → 403 plaintext** `{"v":2,"ok":false,"code":"session_cert_invalid","ts":...}` + evento `session_cert_invalid` (`reason`: `missing|malformed|signature|claims_missing|version|kid|sid|ths|did|bld|fn_invalid|act_invalid|claims_invalid|iat_future|expired`).

### 11.3 `activation_ticket` — ticket de ativação one-use assinado

Emitido no plaintext de **`POST /api/external/function` sucesso com função ATIVA** (build >=22), top-level `activation_ticket` (mesmo formato `{claims,sig}`). Em `function_id:null`, `{"function_id":X,"active":false}` e erros lógicos **não** há ticket. Desativar/nova ativação invalida tickets anteriores da sessão; logout/novo login/revogação/reset apagam tickets. **task-88 (dual, build>=24):** ativar HOLOGRAMA preserva HS; ativar HS preserva HOLOGRAMA; active:false desliga só X; null desliga tudo — ver §13.

Claims (ordem fixa, `|`):
```
v=1|jti=<32 hex>|sid=<sid>|kid=ex-k1|did=<device_id>|ths=<sha256(token) hex>|fid=<function_id>|ash=<raw_sha1 HEX 40 lower>|asz=<raw_size int>|iat=<ts>|exp=<ts>|bld=<int>
```
- `jti` = 16 bytes aleatórios (32 hex) — chave do registro one-use em `external_activation_tickets`; `ash` = **SHA-1 dos bytes RAW do asset em HEX minúsculo (40)** (convertido do metadata Base64 do payload); `asz` = `raw_size`; `fid` = id da função ativada; `ths` idem cert; `kid`=`ex-k1`; `exp = min(now + EXTERNAL_ACTIVATION_TICKET_TTL (default 180; 120–300), session.expires_at, key.expires_at)`.
- **Uso no download**: `GET /api/external/functions/{id}/asset?format=raw` (build >=22) **exige** header `X-EX-TICKET: <base64 standard do JSON {"claims","sig"}>` (header extra, **não** entra no canonical/HMAC/AAD; como `X-EX-INTEGRITY`). O servidor valida assinatura/claims (`sid/kid/did/ths` da sessão, `fid`==id pedido, `ash/asz`==asset atual, `exp>now`, `bld`==X-EX-BUILD), exige `fid ∈ active_ids` (build>=24; HS e/ou HOLOGRAMA ativos) ou, p/ build 22/23, a regra legada `keys.external_active_function == fid` e o registro DB (`jti` existe, não usado, não expirado, mesmos `sid/key_id/function_id/raw_sha1/raw_size`), e **consome atomicamente** (`used_at=now`) antes de entregar. **Qualquer falha → HTTP 403 plaintext** `{"v":2,"ok":false,"code":"activation_ticket_invalid","ts":...}` genérico, sem bytes, + evento `activation_ticket_invalid` (`reason`: `missing|malformed|signature|claims_missing|version|kid|sid|ths|did|function_mismatch|not_active|claims_invalid|expired|asset_mismatch|not_found|session_mismatch|replay|error`). Reuso → 403 `replay`.
- **App**: valida o ticket no `/function` response (assinatura/claims/exp/ash/asz/fid/sid/bld) antes de aceitar a ativação/injetar; baixa o asset com `X-EX-TICKET`; confere os bytes RAW baixados contra `ash` (SHA-1 hex) e `asz`; ticket é de uso único — para novo download, chamar `/function` de novo (novo ticket; o anterior morre). `format=gzip` continua erro lógico `unsupported_format` (antes do ticket).
- **Builds <=21**: `/function` sem `activation_ticket` e `/asset` sem exigir ticket (fluxo v8).

### 11.4 Build >= 22 — enforcement server-side (automático) e `min_build`

- **`EXTERNAL_V9_BUILD` (default 22) e anti-downgrade (F-V9-1)**: o regime v9 é decidido pelo **`app_build` da SESSÃO** (`external_sessions.app_build`, capturado no login), **não** pelo `X-EX-BUILD` do request. **Em toda request autenticada e para todos os builds**, `X-EX-BUILD` tem de ser **igual ao `app_build` da sessão**; divergente → **403 plaintext `integrity_failed`** (evento `integrity_failed` reason `build_session_mismatch`, detalhe `session_build`/`request_build`), sem cair no fluxo legado. Ex.: sessão nascida 22 + `X-EX-BUILD: 21` (mesmo sem `app_integrity`/cert/ticket) → 403; sessão 21 + header 22 → 403. (Clientes 1.2.x usam a mesma constante `EXAPIBuild` no login e no header; v8 antigo idem.)
- **Sessão build>=22** exige, independentemente do header:
  - **`app_integrity` PRESENTE** em toda request autenticada (header `X-EX-INTEGRITY`/campo no body do POST), com `guard="ok"`, `threat="none"`, `bundle` na allowlist, `build == device.app_build` (login) e `build == X-EX-BUILD` (request), `device_id`, `ts` etc. (§9.1). Ausente → **403 `integrity_failed`** + eventos `missing_integrity`/`integrity_failed` (`reason:"missing"`); conta como falha de login/rate. **Soft signals** (`identity_ok=false`, `soft_signals`, `injected_images`) continuam **aceitos**.
  - **`X-EX-SESSION-CERT`** nas rotas não isentas (§11.2: `GET /me` e `POST /logout` isentos); ausente → **403 `session_cert_invalid`**.
  - **`X-EX-TICKET`** no `GET /asset?format=raw` (§11.3).
- **Build >= 24 (task-88 — ATIVAÇÃO DUAL):** mesmo enforcement v9 (integridade, cert header, ticket); `act` canônico `"+".join(active_ids em sort_order)` ou `-`, `fn` com esse act; `/asset` aceita ticket se `fid ∈ active_ids`. `EXTERNAL_DUAL_BUILD` default **24**; `EXTERNAL_MIN_BUILD` default 2 (lead seta 24 após a IPA 1.2.9/24). Ver §13.
- **Sessão build<=21** (e header igual): comportamento v8 inalterado — `app_integrity` opcional, sem cert/ticket, sem exigir headers v9. **`X-EX-BUILD` continua tendo de bater com o `app_build` da sessão** (regra acima).
- **Transição (`EXTERNAL_MIN_BUILD` default 2)**: enquanto builds <=21 forem aceitos no login, um cliente modificado com **key válida** pode se declarar build 22 no login e receber sessão 21 (fluxo legado sem cert/ticket); o crack sem key/token válidos não passa do login real. **O corte `EXTERNAL_MIN_BUILD=22` elimina essa janela** — aplicar logo após distribuir a IPA 1.2.7/22.
- **`EXTERNAL_MIN_BUILD`** (default **2**; env): permanece 2 no deploy v9 para não quebrar 1.2.7/22. Depois de distribuir a IPA 1.2.7/22, o lead seta `EXTERNAL_MIN_BUILD=22` → login/requests com build <22 passam a **400 `unsupported_build`** (via `_external_check_version`/login). Ordem de rollout: deploy backend v9 (com min 2) → IPA 1.2.7/22 → `EXTERNAL_MIN_BUILD=22` + restart → validar.
- Demais camadas v8 (rate limits, idle 24h, sessão única, device binding, HMAC/nonce/ts, auditoria) permanecem.

### 11.5 DB v9, eventos e limpeza

- **DB v10 (task-88):** `meta.schema_version = "10"`; `keys.external_active_hologram TEXT NULL` (slot HOLOGRAMA ARMAS; `external_active_function` = slot HS; migração move holo single-slot antigo, preserva keys/sessions/functions/assets — ver §13.6). Histórico: `meta.schema_version = "9"`; migração **v8→v9 idempotente** no startup/`migrate_schema`: `CREATE TABLE IF NOT EXISTS external_activation_tickets` (`jti` PK, `sid`, `key_id`, `function_id`, `raw_sha1` hex, `raw_size`, `issued_at`, `expires_at`, `used_at`) + índices `sid`, `key_id`, `expires_at`; **nenhuma coluna/tabela existente é alterada**; keys/functions/sessions/`external_sessions` preservados.
- Tickets expirados ou de sessões inexistentes são limpos no startup e no login; `_delete_external_session` (logout/401/expiração/device), `_purge_external_key_sessions`, reset de device e revogação apagam tickets (por `sid`/`key_id`); novo login apaga tickets das sessões antigas; nova ativação/desativação invalida tickets anteriores da sessão.
- **Eventos novos** em `external_security_events` (sem key/token/ticket/sig/claims): `session_cert_invalid`, `activation_ticket_invalid`, `missing_integrity`, `forged_token` (`reason:"forged_prefix"` para token `FORGED_…`, ou `"unknown_token"`; também registra `auth_failed`). Admin `summary`/`events` já os expõem; `summary.limits` inclui `v9_build`, `session_cert_ttl`, `activation_ticket_ttl`, `cert_skew_seconds`.
- **Env novas**: `EXTERNAL_V9_BUILD=22`, `EXTERNAL_SESSION_CERT_TTL=3600`, `EXTERNAL_ACTIVATION_TICKET_TTL=180`, `EXTERNAL_CERT_SKEW_SECONDS=30` (todas opcionais). `EXTERNAL_MIN_BUILD` e `EXTERNAL_ECDH_PRIVATE_KEY` inalterados. **task-88:** `EXTERNAL_DUAL_BUILD=24` (build do act `+`/dual); `EXTERNAL_V9_BUILD=22` e `EXTERNAL_MIN_BUILD=2` default inalterados (lead seta `EXTERNAL_MIN_BUILD=24` no deploy da IPA 1.2.9/24).

### 11.6 O que cada camada barra (contra o `@IOSIPACrack`) e limites honestos

- O crack (base 1.2.2/18 + TrollFools dylib) **não tem token/mac_key/sessão válidos**: sem login real, qualquer chamada à API real falha (HMAC/nonce/sessão → 401); `forged_token` registra `FORGED_…`/token desconhecido. Ele libera UI localmente com payload forjado (o crack é base 1.2.2/18 e embute 8 funções/UUIDs/hashes fake) — o **gate de cert** no app 1.2.7 exige `session_cert` ECDSA válido do servidor sobre `fn` (9 funções+assets reais, incluindo HOLOGRAMA ARMAS) e compara `fn` recalculado do payload: payload forjado/sem cert é rejeitado. **Tickets** impedem reuso/roubo de asset: só a função ativa, com ticket one-use assinado e asset atual (ash/asz), baixa bytes; replay/expiração/outra sessão/outro device/função errada/asset alterado → 403.
- Servidor **exige** `X-EX-SESSION-CERT` em sessão build>=22 (exceto `/me` renovação e `/logout`), validando assinatura/claims; o gate de UI (validar cert+fn e só então liberar) continua no app. `session_cert` é stateless (sem jti) — invalidação prática = sessão (sid/ths) morta em logout/novo login/revogação/reset, `exp` curto (1 h) e reemissão. `app_integrity` continua auto-declarada (pode ser omitida/forjada por cliente comprometido; build>=22 exige presença, mas atacante com controle total pode extrair cert de um login legítimo). Na transição com `min_build=2`, cliente modificado com key válida pode se declarar build 22 no login (sessão legada); só `min_build=22` fecha isso. Sem App Attest/DeviceCheck (sem conta Apple Developer); defesa em profundidade, não invulnerabilidade. A fronteira real é o servidor: login válido + sessão (HMAC/nonce) + cert ECDSA + ticket one-use + asset real; UI/payload forjado localmente não tem valor real.

## 12. Cliente IPA — task-79: `EXSessionCertificate`, gate de sessão, `activation_ticket` e bloqueio duro de injeção/TrollFools (1.2.7/build 22)

**Escopo:** `external-ios` (task-79); servidor correspondente na §11 (task-80).
Defense in depth contra o crack `@IOSIPACrack` (base 1.2.2/18 + TrollFools:
`Frameworks/IOSIPACrack.dylib` + CydiaSubstrate, hooks em `EXSecurityGuard`,
`EXSession`, `EXKeychain` e `EXHomeViewController`). **Sem bump neste
working tree** (Info/`EXAPIBuild` seguem 1.2.7/22 até o lead fazer
1.2.7/build 22; o gate de cert só é exigido com `CFBundleVersion >= 22`).
**Não tocados:** BYPASS/Conta/UI (task-78), backend, deploy.

### 12.1 Certificado de sessão ECDSA (peça central)

`EXSessionCertificate.{h,m}` verifica o `session_cert` emitido pelo servidor
(§11) **com a mesma chave pública P-256 pinada do ECDH**
(`+[EXAPIClient pinnedServerPublicKeyData]`, x9.63 de 65 bytes, `kid=ex-k1`):
ECDSA P-256/SHA-256 sobre os bytes UTF-8 de `claims`, assinatura **ASN.1 DER
base64url sem padding**, via `SecKeyCreateWithData` +
`SecKeyVerifySignature(kSecKeyAlgorithmECDSASignatureMessageX962SHA256)`.

- **Claims exatas (ordem fixa):**
  `v=1|sid=<session_id>|kid=ex-k1|did=<device.id>|ths=<sha256(token) hex
  minúsculo>|fn=<sha256 hex>|act=<active_function ou ->|iat=<int>|exp=<int>|
  bld=<int>`.
  Valida `v=1`, `kid=ex-k1`, `sid == EXAPIClient.sessionID`,
  `ths == sha256(token)`, `did == EXDeviceInfo.deviceId`,
  `bld == CFBundleVersion atual`, `iat <= now+120`, `exp > now`,
  `exp-iat <= 7200`, e `act` == `active_function` do payload.
- **`fn` (integridade do payload):** `sha256_hex( linhas + "#act=" + act )`,
  com as funções **ordenadas por `id` ASCII crescente** (`strcmp`), cada linha
  `id|raw_sha1|raw_size|gzip_sha1|gzip_size|filename|game_version` usando
  **`raw_sha1`/`gzip_sha1` exatamente como no payload (Base64, NÃO hex)**,
  sizes decimais; `asset == null` → `id||||||` (6 campos vazios, sem zeros).
  `state/available/icon/description/sort_order` não entram. Payload forjado
  do crack (8 funções/UUIDs/hashes fake) não reproduce o `fn` assinado.
- **Onde sai:** top-level `session_cert` no plaintext de **login**, **`GET
  /me`** e **`POST /function` sucesso** (build >= 22; §11). O app ignora/legado
  em build <= 21. **F-V9-1 (§11):** em sessão build >= 22 o header
  `X-EX-SESSION-CERT` (base64 standard do JSON) é **obrigatório em toda rota
  autenticada exceto `GET /me` e `POST /logout`**; ausente/inválido → 403
  `session_cert_invalid` (limpa e reloga). O app envia o header enquanto
  `exp > now` (margem 0; servidor aceita +30 s skew) e **nunca no `/me`**
  (renovação) nem `/logout`; em ativação/desativação, se faltar ≤60 s para
  expirar, `EXSession` renova proativamente via `/me` antes do `/function`
  (foreground também chama `/me`). Se o refresh de renovação falhar e o cert
  não estiver utilizável, a operação é abortada com erro (sem 403/loop).
- **Gate real no app:** `EXSession._applyPayload:token:` verifica assinatura +
  claims + `fn` **antes de alterar qualquer estado**; em falha retorna
  `EXErrorCodeSessionCertificate` → `_finishAuthFailure` limpa o material de
  sessão (token/enc/mac/session_id/cert), mantém key/device.id e vai para
  Login. `EXRootController` **não confia em `isAuthenticated`** (o dylib o hooka
  para YES): o helper C `EXRootSessionGateIsOpen()` exige
  `EXSessionCertificateGateIsOpen()` (gate C, não método ObjC, aberto só por
  `verifySessionCertificateInPayload`) + `EXSecurityHardTamperDetected()`;
  `ex_showMainAnimated:` recusa MainTab sem isso (e `ex_sessionDidChange:`,
  foreground e `viewDidLoad` passam por ele). `EXAPIClient` exige o gate C nas
  requests assinadas (exceto `/me`, bootstrap/renovação) e `EXInjector` repete
  gate + ticket antes de baixar/injetar. `EXSession` revalida em foreground via
  `GET /me` (`EXRootController` observa `UIApplicationWillEnterForeground...`),
  renova cert/`exp`; cert inválido → limpa sessão → Login.
- **Keychain:** `EXKeychain` ganha a conta `session-cert` (mesmo serviço
  DataProtection/AfterFirstUnlockThisDeviceOnly/Synchronizable=NO);
  `saveSessionCertificateJSON:`/`loadSessionCertificateJSON`; salvo a cada
  cert verificado, carregado só para o header opcional no restore, removido em
  `clearSession`/`clearCredentials`/logout/401/cert inválido.

### 12.2 Tickets de ativação one-use (`activation_ticket`)

`POST /function` sucesso com função ativa (build >= 22) traz `activation_ticket`
assinado igual ao cert. Claims (ordem fixa):
`v=1|jti=<32 hex>|sid|kid=ex-k1|did|ths|fid=<function_id>|ash=<sha1 hex
minúsculo 40 do RAW>|asz=<raw_size>|iat|exp|bld` (`exp-iat <= 600`; servidor
TTL 180 s). `EXSessionCertificate verifyActivationTicket:functionID:
assetRawSha1Hex:assetRawSize:token:error:` valida assinatura, `jti` hex32,
`fid`, `ash` (via `EXNormalizeDigestToHex(asset.rawSha1)` — metadata Base64 →
hex), `asz`, sessão/device/token/build/exp antes de aceitar a ativação.
- `_applyActiveFunctionResponse:` valida cert (novo `fn`/`act`) **e** ticket
  antes de mudar `activeFunctionID`/`activeAsset`; adota cert+ticket no
  `EXAPIClient`; ativação limpa ticket antigo antes do `/function` e depois do
  download (one-use). Desativação/`active=nil` não tem ticket; limpa-o.
- `EXAPIClient` envia `X-EX-TICKET: <base64 standard do JSON>` **somente** em
  `GET /api/external/functions/{id}/asset?format=raw`, quando `exp > now`
  (header fora do canonical/HMAC/AAD; o servidor exige/consome one-use para
  build >= 22 e responde 403 `activation_ticket_invalid`). `EXInjector` exige
  gate aberto + ticket presente (build >= 22) antes de baixar/injetar.
- **Restore/refresh com função ativa** (`_reconcileAfterRefreshWithCompletion`):
  se o arquivo precisa ser reaplicado e build >= 22, o app re-POSTa `/function`
  para o mesmo `activeID` (renova cert/fn e obtém ticket) antes de
  `applyFunctionAsset`; se o arquivo local já confere, não há download/ticket.
- **Erros:** `session_cert_invalid`/`forged_token` → `EXErrorCodeSessionCertificate`
  (limpa sessão, mantém key); `activation_ticket_invalid` → genérico
  `EXErrorCodeSecurityBlocked` (não libera ativação; sessão preservada);
  `integrity_failed`/`rate_limited`/401 mantêm o comportamento §9/§10.

### 12.3 Bloqueio duro de injeção/TrollFools/repack (`EXSecurityGuard` C probe)

Além das checagens ObjC (que o dylib hookou por nome), um **probe C
independente** roda em `+load`, num `__attribute__((constructor))` e é
reconsultado por `EXSecurityGuard`, `EXSession`, `EXAPIClient`,
`EXRootController` e `EXInjector` via `EXSecurityHardTamperDetected()` /
`EXSecurityHardProbeRefresh()` (símbolo C, não método ObjC). Sticky por
processo; simulador isento (device only). Ele bloqueia:
- **Imagem dyld carregada de dentro do app bundle**: qualquer `_dyld_image_name`
  sob `<ExternalIOS.app>/` diferente do executável principal (ex.:
  `Frameworks/IOSIPACrack.dylib`, `Frameworks/CydiaSubstrate.framework/
  CydiaSubstrate`); nomes `IOSIPACrack`, `TrollFools`, `.troll-fools` em
  qualquer lugar. **CydiaSubstrate/Substitute/libhooker/ElleKit globais de JB
  continuam SOFT** (`softTweakImageMarkers`; `soft_signals`/`injected_images`
  → `integrity_soft_signal`); só origem no bundle/marcas do crack são HARD.
- **Bundle**: presença de `Frameworks/` (o app oficial não tem nenhum
  framework embutido), arquivos `.troll-fools`, sufixo `.bak`, nomes
  `IOSIPACrack`/`TrollFools`/`CydiaSubstrate` no bundle (scan recursivo
  limitado); `Frameworks/` + `.troll-fools` + `ExternalIOS.troll-fools.bak` do
  crack são pegos. `Info.plist`: `SBAppUsesLocalNotifications` (chave que só o
  crack/TrollFools adicionou; o app oficial não usa notificações locais) →
  `EXSecurityThreatRepackaged` (`threatIdentifier` = `repackaged`).
- **Mach-O do executável principal**: parser em C de `LC_LOAD_DYLIB`/`LC_LOAD_
  WEAK_DYLIB`/`LC_REEXPORT_DYLIB`/`LC_LOAD_UPWARD_DYLIB`/`LC_LAZY_LOAD_DYLIB`
  e `LC_RPATH`; allowlist = dylibs `/System/Library/*` ou `/usr/lib/*` (weak
  system libs legítimas como AppIntents/Symbols são aceitas) e rpaths
  `/usr/lib/*` ou `/System/Library/*` (oficial: `/usr/lib/swift`). O crack
  adicionou `LC_RPATH @executable_path/Frameworks` e `LC_LOAD_WEAK_DYLIB
  @rpath/IOSIPACrack.dylib` → HARD. `__text` idêntico ao oficial não engana:
  a checagem é dos load commands/bundle.
- **Provedor de hook (soft):** `dlsym(RTLD_DEFAULT, "MSHookMessageEx"/
  "MSHookFunction")` presente → `soft_signals:["hook_provider"]`; não bloqueia
  sozinho (JB legítimo), mas é reportado.
- **Marcas do crack:** JSON/token/sessão com `FORGED_…` ou
  `XXXX-****-****-XXXX` → rejeitado independentemente do cert (tripwire).
- **Múltiplos pontos:** `_detectThreat` consulta o C probe **primeiro**;
  `_securityBlockedErrorIfNeeded`, `EXRootSessionGateIsOpen`, `_applyPayload`,
  `_applyActiveFunctionResponse`, `EXAPIClient` (login/requests) e `EXInjector`
  também consultam diretamente. `reportIntegrityIfNeeded` override
  `guard="compromised"`/`threat="repackaged"` quando o C probe acusa (mesmo
  que o hook tenha forçado `isCompromised=NO`), enviando ao endpoint público
  `/api/external/integrity` (1×/10min).

### 12.4 Compatibilidade / limites honestos

- **Build <= 21:** legado — sem `session_cert`/`activation_ticket`
  (`EXSessionCertificateRequiredBuild = "22"`; `isEnforcementRequired` é
  falso); o gate C abre em modo legacy (`MarkLegacySession`) e o app continua
  funcionando como antes; `EX_DEBUG_MOCK=1` no simulador também é isento.
- **Upgrade 1.2.6/21 → 1.2.7/22 com sessão antiga no Keychain:** o `/me` de
  restore pode responder 403 `integrity_failed` porque `X-EX-BUILD` (22) difere
  do `app_build` da sessão antiga (21); `EXSession._reloadWithToken`/`refresh`
  tratam esse `EXErrorCodeSecurityBlocked` (e 401/cert inválido) limpando a
  sessão antiga e fazendo **um relogin automático com a key salva** (novo
  cert); se for bloqueio real o login falha uma vez e para (sem loop).
- **Regime v9 decidido pela sessão (F-V9-1):** `X-EX-BUILD` tem de igualar o
  `app_build` da sessão em toda request, **para todos os builds** (anti-downgrade
  22→21); divergente → 403 `integrity_failed`. Em sessão build>=22,
  `X-EX-SESSION-CERT` é obrigatório nas rotas não isentas (`/me`/`logout`
  isentos) — o app envia `exp > now` e renova proativamente ≤60 s antes em
  `/function`; `/logout` isento; `app_integrity` obrigatório (§11.4). Por isso
  o bump tem de ser coerente em **todos** os lugares: `Info.plist` 1.2.7/22,
  `EXAPIBuild=@"22"`, `device.app_build=22`, `EXSecurityExpectedAppBuild=@"22"`,
  `bld=22` do cert e asserts/verify/workflow.
- **Build >= 22 (1.2.7):** cert obrigatório no login/`/me`/`/function`;
  ticket obrigatório na ativação/download; `app_integrity` obrigatório no
  servidor; `bld`/`X-EX-BUILD` têm de acompanhar Info/`EXAPIBuild` — **o bump
  1.2.7/22 inclui `Info.plist`, `EXAPIBuild`, `EXSecurityExpectedAppVersion/
  Build` e os asserts/verify**. Clientes antigos continuam aceitos até
  `min_build` 22 (§11).
- **Limites:** o app pode ser patchado por um atacante com controle total; o
  cert prova que o servidor emitiu aquela sessão/funções, não que o binário é
  íntegro; o atacante pode tentar copiar cert/ticket de uma sessão legítima
  (curta duração/one-use/sid/device/token/asset amarram). `SecStaticCodeCheck
  Validity`/CDHash continuam não sendo gate (re-sign legítimo). C probe é
  device-only (simulador não valida o bundle). Sem App Attest/DeviceCheck.
  Defesa em profundidade; a fronteira real é o servidor (§11).

### 12.5 Testes/gates

Novo `tests/test_external_ios_anticrack_cert.py`: fingerprint de referência
(Base64, `asset=null → ||||||`, vetor fixo), ECDSA/chave pinada/claims,
gate Root/`_applyPayload`/requests/`EXInjector` (sem confiar em
`isAuthenticated`), ticket/headers/reconcile/erros, probe C + Mach-O real do
crack × oficial, `FORGED_`/build 22/22/mock/Keychain, docs/verify.
`scripts/verify_external_ios.py` ganha `check_anticrack_task79`; clang device e
sim; pytest focado (`test_external_ios_anticrack_cert.py`,
`test_external_ios_anticrack.py`, static/access/etc). Sem teste em iPhone.

## 13. Servidor v10 — ATIVAÇÃO DUAL (task-88): 1 HS (8 atuais) + HOLOGRAMA ARMAS

**Status:** implementado no backend v10 (`SCHEMA_VERSION="10"`); normativo para a IPA 1.2.9/build **24**. Resumo executivo em `proxyremote/research/TASK88-DUAL-ACTIVE-CONTRACT.md`. Aditivo a §11: canonical/HMAC/AAD/envelopes inalterados; builds 22/23 mantêm exatamente o legado (cert `act` = slot HS; `/asset` só HS; payloads legados = slot HS).

### 13.1 Regra e slots
- **Duas funções ativas SOMENTE:** 1 HS (qualquer uma das 8: `ext_hs_*`, `ext_bala_magica*`) **+** `ext_holograma_armas` (HOLOGRAMA ARMAS, companion; asset `shaders.*`, icon `weapon`, sort 109). Dois HS nunca (ativar outro HS substitui o anterior). Só HOLOGRAMA permitido. Desligar um não desliga o outro.
- **DB:** `keys.external_active_hologram TEXT NULL` (slot HOLOGRAMA; só `ext_holograma_armas`); `keys.external_active_function` = **slot HS** (uma das 8; NULL). `active_ids` = `[HS se válido] + [HOLOGRAMA se válido]` **em ordem de `sort_order`** (HS 101..108 primeiro; holo 109 último) — `[]` se nenhum.
- **Migração v9→v10 idempotente:** adiciona a coluna; se `external_active_function='ext_holograma_armas'` (single-slot antigo) move para `external_active_hologram` e zera o slot HS; normaliza HS só p/ as 8 e holo só `ext_holograma_armas`; preserva keys/sessions/functions/assets/tickets; `meta.schema_version="10"`.

### 13.2 Payloads (login, `GET /me`, `POST /function` sucesso) — aditivo
- **Novos:** `active_functions` (`list[str]`, ordem de sort_order), `active_hologram` (`"ext_holograma_armas"|null`), `active_hologram_asset` (asset view|null).
- **Legado inalterado:** `active_function`/`active_asset` = **slot HS apenas** (null se só holograma). `functions[]`: `active=true` para ambos os slots ativos; `available` inalterado; `asset` do HOLOGRAMA vem no payload da função normalmente (`shaders.*`).
- Exemplos: só HS → `active_function=HS, active_functions=[HS], active_hologram=null`; só HOLO → `active_function=null, active_asset=null, active_functions=[holo], active_hologram=holo, active_hologram_asset={...}`; ambos → `active_function=HS, active_functions=[HS, holo], active_hologram=holo`; nenhum → `[]`/nulls.

### 13.3 `POST /api/external/function`
- `{"function_id":X}` / `{"function_id":X,"active":true}`: **ativa X**. X=`ext_holograma_armas` → grava slot holograma (**não mexe** no HS). X=HS → grava slot HS (**substitui** o HS anterior; **não mexe** no holograma). Valida `function_not_found`/`function_unavailable` (state=active e asset) como antes.
- `{"function_id":X,"active":false}`: **desativa SOMENTE X** se for o slot atual (idempotente; não mexe no outro; **não** exige state/asset; X inexistente → `function_not_found`). Sucesso **sem** `activation_ticket`; invalida tickets não usados da sessão; inclui `session_cert` (build>=22).
- `{"function_id":null}` (legado): desativa **ambos** os slots; sem ticket; invalida tickets; com cert. (`active` é ignorado quando `function_id` é null.)
- `active` que não seja bool → `bad_request`. Ativação bem-sucedida (build>=22) emite `activation_ticket` (fid = X; um ticket por ativação; invalida pendentes). Sucesso inclui `active_functions`, `active_hologram`, `active_hologram_asset`, `active_function`, `active_asset`, `functions` (+`session_cert`/`activation_ticket`).

### 13.4 Tickets e `/asset`
- Ticket inalterado (`v=1|jti|sid|kid=ex-k1|did|ths|fid|ash|asz|iat|exp|bld`; one-use; TTL 180 s); emitido só em ativação; **toda ativação/desativação bem-sucedida invalida tickets não usados da sessão** (só o mais recente vale). Para baixar 2 assets ativos: ativar HS → baixar HS com ticket HS → ativar HOLO → baixar HOLO com ticket HOLO (ou ordem inversa).
- **Build >= 24:** `/asset` aceita ticket se `fid ∈ active_ids` (HS ou HOLOGRAMA), mantendo `fid`/`ash`/`asz` do asset pedido e `sid/ths/did/kid/bld`; `fid` fora do set → 403 `activation_ticket_invalid` (`not_active`), sem bytes.
- **Builds 22/23 (legado):** regra antiga `fid == external_active_function` (slot HS); holo sozinho/não-HS → `not_active` (403). Old apps precisam da IPA 1.2.9/24 para dual.

### 13.5 `session_cert` — mudança SÓ para build >= 24
- **`EXTERNAL_DUAL_BUILD`** (env, default **24**); `EXTERNAL_V9_BUILD` continua **22**; `EXTERNAL_MIN_BUILD` default **2** (lead seta 24 no deploy).
- **Build >= 24:** `act = "+".join(active_ids em sort_order)` ou `"-"` (ex.: `ext_hs_alto+ext_holograma_armas`; só holo `ext_holograma_armas`; só HS `ext_hs_alto`; nenhum `-`); `fn` = mesmo fingerprint das 9 funções + `#act=<act canônico>`; `bld`=24; demais claims iguais (`v=1|sid|kid=ex-k1|did|ths|fn|act|iat|exp|bld`). Emitido em login/`/me`/`/function` sucesso; `exp` ≤ 3600/sessão/key.
- **Builds 22/23 (legado EXATO):** `act = external_active_function` (slot HS) ou `-` (**não inclui HOLOGRAMA**); `fn` com esse act legado. `X-EX-SESSION-CERT` validado no server: build 22/23 aceitam `-` ou **um** id external (inclusive holograma single de cert antigo); build>=24 aceitam `-` ou ids válidos, sem duplicata, em ordem de `sort_order`, **no máx. 1 HS + 1 HOLOGRAMA** (`+`). O server não compara `act`/`fn` com o estado atual (o app compara com o payload; `/me` reemite).
- **App (task-89):** build>=24 usa `active_functions` p/ `act` (`+`) e `fn`; builds 22/23 mantêm o código legado; `EXSessionCertificateRequiredBuild=22` (gate v9) + `EXSessionCertificateDualActiveBuild=24`; `bld=24`; upgrade 21→24 reloga 1× (mensagem/compat).

### 13.6 Compatibilidade / limites honestos
- Builds <=23: recebem os campos extras (`active_functions`/`active_hologram*`), mas devem ignorá-los; `active_function`/`active_asset` = slot HS; cert/asset legados; **não** suportam dual completo (ex.: HOLOGRAMA ativo sozinho não é visto/baixado pelo old app). Recomenda-se atualizar para 1.2.9/24.
- Envs/limits: `EXTERNAL_DUAL_BUILD=24` novo; `summary.limits` inclui `dual_active_build` e `hologram_function`; eventos sem novos nomes obrigatórios (`not_active` p/ fora do set). Testes: `tests/test_external_dual_active_v10.py` + suíte externa/backend.

## 14. Cliente IPA — task-89: ativação dupla (1 HS + HOLOGRAMA ARMAS), cert/ticket build >= 24 e EXInjector multi-alvo

**Escopo:** app EXTERNAL IOS 1.2.9/build 24 (task-89; UI task-90). Backend/VPS/DB
não mudam nesta task: `EXTERNAL_V9_BUILD` e thresholds v9/min_build continuam
**22**; `EXTERNAL_DUAL_BUILD=24` (§13). O bump 1.2.9/24 é de release posterior.

### 14.1 Sessão/API (`EXSession`, `EXModels`, `EXAPIClient`)
- Payload login/`/me`/`/function` build>=24: a app consome **`active_functions`**
  (ids ordenados por `sort_order`, HS 101..108 primeiro, HOLOGRAMA 109 último),
  **`active_hologram`**, **`active_hologram_asset`** e **`functions[].active`**;
  `active_function`/`active_asset` legados continuam = slot HS (nil se só
  HOLOGRAMA). Builds 22/23 ignoram os campos novos e usam só o slot HS legado.
- Estado público: `activeFunctionIDs` (`NSSet<NSString *>`; HS e/ou
  `ext_holograma_armas`), `activeFunctionID` legado = HS (nil se só holo),
  `activeAsset` = HS, `activeHologramID`/`activeHologramAsset`,
  `-isFunctionActive:`. `functions[].active` é derivado do set canonico.
- `-activateFunctionWithID:completion:` (mantido): ativar HS substitui só o HS
  e mantém o HOLOGRAMA; ativar HOLOGRAMA adiciona/ mantém o HS; `active:true`.
- **`-deactivateFunctionWithID:completion:` (novo):** `POST /function
  {"function_id":X,"active":false}`; desativa SÓ X; restaura só o backup do
  alvo de X; rollback só do slot de X se o arquivo ficou inalterado; **nunca**
  usa `{function_id:null}` quando há companheiro ativo.
- `-deactivateFunctionWithCompletion:` (legado): `{function_id:null}` desativa
  tudo e restaura os DOIS alvos (assetindexer e shaders), com rollback por
  alvo cujo arquivo ficou inalterado.
- `EXAPIClient` ganha `setFunctionID:active:token:completion:` com body
  `active:true`/`active:false`/`null` legado. O asset do HOLOGRAMA
  (`shaders.*`) não exige magic UnityFS (SHA-1/tamanho continuam validados);
  HS continua exigindo UnityFS. Headers F-V9-1 (`X-EX-SESSION-CERT`/ticket)
  inalterados.

### 14.2 Certificado/ticket build >= 24 (`EXSessionCertificate`)
- Constantes: **`EXSessionCertificateRequiredBuild=@"22"`** (gate v9 inalterado)
  e **`EXSessionCertificateDualActiveBuild=@"24"`**. Helpers
  `isDualActiveRequiredForBuild:`/`isDualActiveRequired`,
  `canonicalActiveFunctionIDsForPayload:error:`,
  `canonicalActiveClaimForPayload:error:` e
  `fingerprintForPayloadFunctions:activeFunctions:error:`.
- **Build >= 24:** `act` = ids ativos em `sort_order` unidos por `+`
  (`ext_hs_alto+ext_holograma_armas`; só holo `ext_holograma_armas`; nenhum
  `-`); `fn` = mesmas linhas Base64 das 9 funções ordenadas por id +
  `#act=<act>`; `bld=24`; `act`/`fn` verificados contra `active_functions` do
  payload; `active_function`/`active_hologram`/`functions[].active` têm de
  concordar com o set assinado (anti-tamper).
- **Build 22/23 (legado EXATO):** caminho antigo `fingerprintForPayloadFunctions:
  activeFunction:payload[@"active_function"]`; `act` = slot HS ou `-`;
  ticket/asset antigos (fid == slot HS). `EXSessionCertificateRequiredBuild`
  **não sobe**.
- Ticket `activation_ticket`: continua one-use por ativação, `fid/ash/asz/bld`
  do alvo; em dual o app ativa/baixa **um alvo por vez**; reconcile re-POSTa
  `/function {function_id:targetID, active:true}` sequencialmente (novo cert +
  ticket de cada alvo; cada chamada invalida tickets pendentes; ticket adotado
  e limpo após o download).

### 14.3 EXInjector multi-alvo (`assetindexer.*` × `shaders.*`)
- `EXInjectorTargetKindAssetIndexer` = HS (caminho legado intacto; backup
  `Documents/EXTERNALIOS/backup`); `EXInjectorTargetKindShaders` = HOLOGRAMA
  (`backup-shaders` próprio, `original.bin` + `metadata.json` independentes).
  `backup-shaders` nunca é arquivado/sobrescrito pelo backup do assetindexer
  (e vice-versa). `EXCanonicalShadersFilename =
  shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D` (1.650.997 B).
- Resolução separada do alvo shaders: exato pelo `asset.filename` no avatar
  (`.../gameassetbundles/avatar`), fallback por prefixo `shaders`/`shaders.`
  no avatar e scan no container/contentcache; nunca aceita
  `assetindexer*`. Sem shaders → erro claro `target_not_found`, nada alterado.
- Dispatch por `asset.filename` (fallback `identifier` holorama):
  `applyFunctionAsset:` → `_syncApplyShaderFunction:` quando shaders.*;
  `restoreOriginalForAsset:` → `_syncRestoreShaderOriginalForAsset:`; HS
  continua `_syncApplyFunction:`/`_syncRestoreOriginalForAsset:`. Shaders usa
  `_syncPrepareShadersAccessWithContainer:` + backup/state kind Shaders;
  nunca chama o apply/restore HS nem grava em `assetindexer*` (e vice-versa).
- Baseline dos DOIS originais no primeiro Ready: HS baseline (como antes) +
  `_syncEnsureShadersBaselineBackupForTarget:` best-effort em `backup-shaders`
  (shader ausente não derruba o Ready). `apply` reutiliza/cria o baseline do
  SEU alvo; `restore` restaura só o backup do alvo (shader não toca HS; HS não
  toca shader). Metadados `applied_function_id` por alvo; schema 2 compatível
  (cada dir tem seu original.bin/metadata.json; HS antigo continua válido).
- Estado local por alvo: `currentLocalStateForTargetKind:` /
  `restoreOriginalForTargetKind:`; reconcile processa `active_functions` por
  alvo (HS e/ou shader) e restaura alvos inativos residuais independentemente.
- GATE mantido: `EXSecurityHardTamperDetected()`, `EXSessionCertificateGateIsOpen()`,
  ticket obrigatório (build>=22) antes de qualquer download/escrita.

### 14.4 Compatibilidade/limites
- Builds 22/23: legado (não suportam dual; `EXSessionCertificateRequiredBuild`
  = 22; `EXSessionCertificateDualActiveBuild` = 24). Backend `EXTERNAL_V9_BUILD`
  e `EXTERNAL_MIN_BUILD` continuam **22/2** no contrato; o lead define o deploy
  de `EXTERNAL_DUAL_BUILD=24`/min 24 e o bump 1.2.9/24.
- Limites: app local patchável; cert/ticket copiados mitigados por TTL/one-use/
  sid/device/token/asset/fn/bld; sem App Attest; shader é asset licenciado do
  servidor (mesmo canal autenticado/ticket). Sem teste em device nesta task.
