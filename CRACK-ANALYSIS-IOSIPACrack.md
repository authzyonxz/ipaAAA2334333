# Análise do crack `External - @IOSIPACrack.ipa` (26/12/2026)

## Identidade
- Arquivo: `C:\Users\Administrador\Downloads\External - @IOSIPACrack.ipa`
- Tamanho: 5.930.273 B; SHA-256 `ad9db674f4357ed744b2c1a7f4a47f5210687b9cbdcbb02e1d334b7a8b65b55d`
- Extraído em `crack-analysis/IOSIPACrack/` (somente leitura, não executar).
- **Base = EXTERNAL IOS 1.2.2 / build 18** (Info.plist CFBundleShortVersionString 1.2.2, CFBundleVersion 18,
  CFBundleIdentifier `com.apple.mobile.MobileHouseArrest`). Não é baseado na 1.2.4/1.2.5/1.2.6.

## O que foi alterado em relação à 1.2.2 oficial
Comparado com `EXTERNAL-IOS-1.2.2.ipa` (e `EXTERNAL-IOS-trollstore-1.2.2.tipa`):
- **Adicionados 5 arquivos (TrollFools):**
  - `Payload/ExternalIOS.app/ExternalIOS.troll-fools.bak` — backup do binário (original 1.2.2 re-assinado; 3.377.811 B)
  - `Payload/ExternalIOS.app/Frameworks/IOSIPACrack.dylib` — 120.051 B, SHA-256 `d85b737d842ac99baafe609f...` (tweak Logos)
  - `Payload/ExternalIOS.app/Frameworks/CydiaSubstrate.framework/CydiaSubstrate` — 416.691 B
  - `.../CydiaSubstrate.framework/Info.plist` (CFBundleIdentifier `com.saurik.CydiaSubstate`, 0.9)
  - `.../CydiaSubstrate.framework/.troll-fools` (marcador do TrollFools)
- **Binário `ExternalIOS`** (`Payload/ExternalIOS.app/ExternalIOS`, 3.377.763 B):
  - `__text`, `__objc_classname` e `__objc_methname` têm **hash idêntico** ao da 1.2.2 oficial (o código NÃO foi patchado).
  - `ncmds` 56 → 58; `sizeofcmds` 7320 → 7416 (+96 B): adicionou `LC_RPATH @executable_path/Frameworks` e
    `LC_LOAD_WEAK_DYLIB @rpath/IOSIPACrack.dylib`.
  - Tamanho da assinatura ad-hoc (LC_CODE_SIGNATURE) 44.960 → 65.726; `_CodeSignature/CodeResources` atualizado.
- **Info.plist**: só chave nova `SBAppUsesLocalNotifications = 1` e re-serialização (tamanho/formatação).
- Nada mais alterado (54 outros arquivos diferem apenas porque são da 1.2.2; não há mudança em assets/lproj/etc.).

## O dylib `IOSIPACrack.dylib`
- Mach-O arm64 DYLIB; ID Logos: `__ZL…_logos_method…` para os hooks; string `TG - @IOSIPACrack`;
  símbolo `__ZL…log …`; caminho de build `/mnt/c/Users/FuTuRe/Desktop/Crack/Dylib/.theos/obj/debug/arm64/…Tweak.xm…o`;
  dylib ID `/Library/MobileSubstrate/DynamicLibraries/MHAUnlock.dylib` (template), carrega
  `@executable_path/Frameworks/CydiaSubstrate.framework/CydiaSubstrate` e usa `_MSHookMessageEx`.
- **Hooks Logos (evidência em `crack-analysis/IOSIPACrack/dylib-strings.txt` e `dylib-disasm.txt`):**
  - `EXSecurityGuard`: `isCompromised`, `threat`, `_detectThreat`, `blockedMessage`, + meta `installAntiDebugging`, `load`.
    Desmontagem: `isCompromised` → retorna **NO (0)** fixo; `_securityBlockedErrorIfNeeded` → **nil**.
  - `EXSession`: `isAuthenticated` (→ **YES (1)** fixo), `loginWithKey:completion:`, `setKeyInfo:`,
    `_applyPayload:token:`, `_saveCredentialsForKey:token:`, `_finishAuthFailure:mode:completion:`,
    `restoreSessionWithCompletion:`, `_handleSessionExpiredIfNeeded:` (no-op), `_startReconcileIfNeeded`,
    `_kickAccessPreparation`, `_securityBlockedErrorIfNeeded` (nil), `logoutWithCompletion:`,
    `_resetSessionForLogout`, `_clearSessionMaterial`, `_clearStoredCredentials`,
    `_armAuthWatchdogForGeneration:mode:completion:`, `_reloginAfterExpiryWithStoredKey:completion:`.
  - `EXKeychain`: `loadAPIKey` (para pegar a key antiga; usa `g_lastKey`).
  - `EXHomeViewController`: `viewDidLoad` → chama original e agenda `mhaPipeline` (dispatch ~0,3 s depois).
- **Fluxo observado na desmontagem:**
  - `loginWithKey:` guarda a key em `g_lastKey` e chama o original (sem servidor válido).
  - `_applyPayload:token:` só chama o original se o dict tiver `functions` E `ok`; senão chama `mhaPayload()`
    (payload forjado) e chama o original com ele.
  - `restoreSessionWithCompletion:` tenta `EXKeychain loadAPIKey`; se existir, guarda em `g_lastKey` e roda `mhaPipeline`.
  - `viewDidLoad` de Home dispara `mhaPipeline` depois de ~0,3 s; `_finishAuthFailure` também cai em `mhaPipeline`.
  - `isAuthenticated` sempre YES; logout/limpar credenciais/expiração/watchdog/relogin/segurança bloqueada são anulados.
- **Dados forjados embutidos (`mhaKeyDict`, `mhaPayload`, `mhaKeyInfo`, `g_forgedToken`, `mhaRandHex`):**
  - `EXKeyInfo`: `activated_at`, `days`, `days_left`, `expires_at`, `id`, `key`, `masked` (`XXXX-****-****-XXXX`),
    `product=external_ios`, `remaining_seconds`, `status=active`, `functions`.
  - `session_id`, `token` com prefixo `FORGED_` (`0123456789abcdef` p/ random hex); `active_asset`, `active_function`.
  - Payload com as 8 funções `ext_hs_alto`, `ext_hs_alto_antena`, `ext_hs_pescoco`, `_antena`, `ext_hs_peito`, `_antena`,
    `ext_bala_magica`, `_antena`, com UUIDs, nomes PT-BR, descriptions e metadados de asset (filename
    `assetindexer.bin`, game_version `1.135.5`, raw_size/gzip_size/raw_sha1/gzip_sha1/gzip_wire).
  - `config`: `game_bundle=com.dts.freefireth`, `target=avatar/assetindexer`, `supported_ios_min=15.0`;
    `device`: app_build/app_version `1.2.2`, model `iPhone9,4`, os `15.8.8` (19H422), route `hotd0g`.
  - **Não há bytes de assets no dylib** — é payload/metadados forjados, não uma sessão/token válidos do servidor.
    A API real (HMAC/AEAD/sessão emitida pelo servidor) continua sendo a fronteira; o crack burla o gate/client-side
    e mostra Home/Conta/funções “ativas” sem login. Ainda assim, é vazamento de UI/premium e base para outros patches.

## Por que o anticrack atual (até 1.2.6) não barra
1. O gate de login é **client-side**: `EXSession.isAuthenticated`/`_applyPayload`/`restoreSession` etc. são ObjC e
   foram todos hookados por Substrate. Não há prova criptográfica do servidor exigida para desbloquear a UI.
2. O `EXSecurityGuard` novo (1.2.3/1.2.4+) tem `isCompromised`/`threat`/`_detectThreat` etc. — os mesmos nomes,
   hookados para NO/none. CydiaSubstrate/Substitute/ElleKit são **soft** (por design, p/ não derrubar JB legítimo);
   `IOSIPACrack` não é conhecido pelo guard; não há bloqueio de dylib injetada no bundle/Frameworks nem de
   `LC_LOAD_WEAK_DYLIB`/`LC_RPATH` inesperados.
3. O payload forjado (`functions` + `ok`) é aceito por `_applyPayload:token:` sem assinatura/MAC do servidor.
4. Não há **certificado de sessão assinado pelo servidor**; `isAuthenticated` é booleano local e hookável.
5. O servidor é sólido para requests (HMAC/nonce/sessão), mas não impede que a UI seja liberada localmente
   com payload forjado. Também não havia `min_build` alto para forçar o app novo.

## Correções recomendadas (próxima IPA 1.2.7/build 22 + backend v9)
### Servidor (fronteira criptográfica; não depende de checks locais)
1. **Certificado de sessão assinado (ECDSA P-256/SHA-256)** emitido no login e reemitido em `/me`, refresh e `/function`.
   Sugestão de formato canônico (string `|`-separada, assinatura base64url; ver proposta §Schema):
   `v=1|sid=…|kid=…|did=<device.id>|ths=<sha256(token) hex>|fn=<fingerprint das funções+assets>|act=<active_function>|iat=…|exp=…|bld=<build>`.
   App verifica com a **chave pública P-256 já pinada** (ou chave de assinatura dedicada + nova pública pinada).
   O payload de login passa a incluir `session_cert={claims,sig}`; versões antigas ignoram (compatibilidade).
2. **`functions`/asset metadata assinados**: `fn` no cert = SHA-256 de uma string canônica das funções
   (`id|raw_sha1|raw_size|gzip_sha1|gzip_size|filename|game_version`, ordenado por id, + `#act=<active>`).
   App recalcula a partir do payload e compara; payload forjado do dylib (mesmo que copie ids/hashes antigos)
   não vale sem `session_cert` válido; e sessão antiga/outra key não passa em `ths`/`did`/`exp`.
3. **Certificado de ativação/ticket** assinado no `/function` (curta validade, one-use, ligado a sid+function+asset hash+nonce)
   e exigido pelo app antes de injetar/baixar asset; asset só é entregue com sessão/ticket válidos.
4. **`min_build`** elevado para 22 (1.2.7) após publicar a IPA nova; builds antigos → 400 `unsupported_build`.
   Opcional: exigir `app_integrity` presente e `guard=ok` para builds ≥22 (ausente = rejeitar em vez de `absent`).
5. Auditoria/rate-limits já existentes (v8) + eventos de `forged_token`/`session_cert_invalid`/`missing_integrity`;
   revalidação de sessão em foreground/ativação; revogação imediata.

### IPA (defense in depth; tudo que o dylib hooka precisa de verificação independente)
1. **Gate por certificado**: `EXRootController`/`EXHomeViewController`/`EXAccountViewController` só mostram app
   autenticado se `EXSession` tiver `session_cert` **verificado** (ECDSA com chave pública pinada, claims batem:
   sid, device, ths == sha256(token), fn == função atual, exp > now). Não confiar só em `isAuthenticated`.
   `_applyPayload:token:` valida o cert e o `fn` antes de aplicar (rejeita payload forjado).
2. **Bloqueio duro de injeção**: detectar imagens `_dyld`/`LC_LOAD_DYLIB` estranhas (qualquer `.dylib` em
   `Frameworks/`, `CydiaSubstrate`, `IOSIPACrack`, `TrollFools`, `.troll-fools`, `.bak` no bundle, RPATH inesperado);
   bloquear quando lib de instrumentação está carregada do bundle/processo (manter soft só p/ libs globais de JB
   legítimo, se necessário). Rodar checagens em C/+load antes do runtime ObjC e em pontos independentes
   (EXAPIClient/EXSession/guard) — não só um método hookável.
3. **Integridade do bundle**: exigir Info.plist/versão/build esperados; verificar que não existem arquivos
   adicionais em `Frameworks` nem dylibs embutidas; conferir load commands esperados (sem LC_LOAD_WEAK_DYLIB extra).
4. **Não expor um único ponto de verdade**: checar cert em gate de tela + antes de ativar função + a cada foreground
   (chamada `/me` que devolve cert novo); em 401/cert inválido limpar sessão e voltar ao login.
5. Rejeitar marcas triviais (`FORGED_`, `XXXX-****-****-XXXX`), sessão sem token/mac_key, funcões sem cert.
6. Testes estáticos/clang; roteiro de ataque simulado: dylib que sobrescreve isAuthenticated/guard e injeta payload
   DEVE continuar no login / não ativar função.

### Fora de escopo / limites honestos
- Sem conta Apple Developer não há App Attest/DeviceCheck real; atestação `app_integrity` é auto-declarada.
- Qualquer cliente controlado pelo atacante pode ser patchado; a fronteira real é o servidor (sessão HMAC +
  certificado ECDSA). O que se busca é: sem login válido, nenhuma função/asset real e nenhuma UI premium confiável;
  e aumentar muito o custo de bypass.

## Anexo task-79/task-80 — resposta implementada na 1.2.7/build 22 (26/12/2026)

**Defesas adicionadas após este relatório (código no working tree; build/CI e bump 1.2.7/22 são do lead):**

1. **Gate por certificado de sessão ECDSA P-256/SHA-256** (`EXSessionCertificate.{h,m}` + backend v9):
   o servidor assina `session_cert` com a mesma chave P-256 pinada do ECDH (§11 do contrato); o app verifica
   assinatura DER/base64url + claims (`v=1|sid|kid=ex-k1|did|ths|fn|act|iat|exp|bld`) contra token/sessão/device/
   build/`fn` antes de `_applyPayload` aplicar qualquer estado. O `EXRootController` só mostra MainTab com
   `EXSessionCertificateGateIsOpen()` (gate C, não hookável pelos métodos ObjC antigos) + C probe limpo — **não
   confia mais em `isAuthenticated`**. Payload forjado do `IOSIPACrack` (8 funções com UUIDs/hashes fake,
   `FORGED_…`, `XXXX-****-****-XXXX`) não tem `session_cert` válido e é rejeitado; `isAuthenticated→YES` e
   `_applyPayload` hookado não abrem o gate.
2. **`fn` no cert cobre as 8 funções + assets reais:** SHA-256 de `id|raw_sha1(Base64 do payload)|raw_size|
   gzip_sha1(Base64)|gzip_size|filename|game_version` ordenado por id + `#act=`; qualquer função/asset/ativo
   diferente do assinado falha. Hash/base64 do payload fake não coincide com o servidor.
3. **Tickets de ativação one-use** (`activation_ticket`, claims `v=1|jti|sid|kid|did|ths|fid|ash|asz|iat|exp|bld`,
   TTL 180 s, `X-EX-TICKET` no `/asset`): o servidor exige/consome um ticket válido para entregar o RAW; o app
   valida antes de ativar/baixar e reemite via `/function` no reconcile build≥22. Replay/expiração/asset errado/
   outra função → 403 `activation_ticket_invalid`.
4. **Bloqueio duro de injeção/TrollFools/repack** (`EXSecurityGuard` C probe independente, `+load` + constructor
   + múltiplos pontos): qualquer imagem dyld carregada de dentro do bundle (ex.: `Frameworks/IOSIPACrack.dylib`,
   `Frameworks/CydiaSubstrate.framework/CydiaSubstrate`), presença de `Frameworks/`, `.troll-fools`, `*.bak`,
   nomes `IOSIPACrack`/`TrollFools`/`CydiaSubstrate` no bundle, `LC_RPATH @executable_path/Frameworks`/
   `LC_LOAD_WEAK_DYLIB @rpath/IOSIPACrack.dylib` (allowlist de load commands: só `/System/Library/*` e
   `/usr/lib/*`; rpaths `/usr/lib/*`/`/System/Library/*`) e Info `SBAppUsesLocalNotifications` (chave que o crack
   adicionou) → `threat=repackaged`/`guard=compromised`, bloqueio de login/requests/UI/injeção + reporte ao
   endpoint público `/api/external/integrity`. **Libs globais de JB legítimo (Substrate/Substitute/libhooker/
   ElleKit/tweak inject) continuam SOFT** para não derrubar TrollStore/JB; CydiaSubstrate só é HARD se vier do
   bundle. `MSHookMessageEx`/`MSHookFunction` presente = sinal soft `hook_provider` no attestation.
5. **Marcas e sessão:** rejeição de `FORGED_`/`XXXX-****-****-XXXX` em payload/token/sessão; build≥22 exige
   token + enc_key/mac_key 32 B + session_id (sem "sessão" só booleana); `session_cert`/ticket/erros
   (`session_cert_invalid`, `activation_ticket_invalid`, `forged_token`) mapeados; `EXErrorCodeSessionCertificate`
   limpa sessão mantendo key/device (volta ao Login); cert salvo no Keychain (`session-cert`) e limpo em logout/401.
6. **Compatibilidade:** build 21 (sem cert/ticket) e clientes antigos seguem aceitos até o lead subir
   `EXTERNAL_MIN_BUILD=22`; simulador `EX_DEBUG_MOCK=1` isento. Bump 1.2.7/22 (`Info.plist`, `EXAPIBuild`,
   `EXSecurityExpectedAppVersion/Build`) é etapa do lead.

**O que ainda NÃO é barrado / limites:** o app local continua patchável por quem tem controle total do aparelho
(o cert prova a emissão do servidor, não a integridade do binário); um atacante pode tentar copiar
`session_cert`/ticket de um login legítimo (mitigado por TTL curta, ticket one-use, `sid`/`ths`/`did`/`fn`/
`ash`/`asz`); `SecStaticCodeCheckValidity`/CDHash não são gate (re-sign legítimo); sem App Attest/DeviceCheck.
Sem teste em iPhone real nesta etapa — validação é estática/clang + testes do backend v9 (11) e do app
(`tests/test_external_ios_anticrack_cert.py`).
