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

