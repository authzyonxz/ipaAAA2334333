# ACCESS-DEBUG-REPORT — fechamento do app ao "Ativar acesso kernel" (iOS 18.2.1, 1.0.3/build 4)

Auditoria independente **task-37 / access-debug** (implementação task-36 = kernel-ios).
Data: 2026-12-19. Escopo: causa raiz do fechamento, diff 3105×3106, revisão do
hotfix 1.0.4/5, auditoria das rotas kernel / bad_query / worse_query / hotd0g,
MHA-C2 (3130→3105) e diagnóstico persistente.

> **Sem iPhone físico/logs nesta sessão.** Tudo abaixo é conclusão *por código*
> (mais binário do IPA 1.0.3). O que depende de hardware está marcado como
> não confirmado e pedido ao usuário na §8.3.

---

## 0. TL;DR

1. **Causa raiz (por código, alta confiança): `exit(1)` silencioso via
   `kexploit_abort()` fora de `g_inExploitPhase`.** O `kexploit_opa334()` do
   3105 (e do 3106, idênticos nisso) zera `g_inExploitPhase` **antes** de
   retornar sucesso (`3105 kexploit_opa334.m:1026`, `3106 :1062`). O wrapper
   então chama `proc_self()` e `sandbox_escape()` (`1.0.3 EXKernelExploit.m:440,445`),
   que usam `early_kread*`/`early_kwrite*`. Nesses primitivos, qualquer
   endereço inválido ou falha de `getsockopt`/`setsockopt` chama
   `FAILURE()` → `kexploit_abort()` (`3105 :461-490, :450-459, :498-505`), que
   com `g_inExploitPhase == 0` fazia **`exit(g_failureCode)`** (`:40-48`), depois
   de `fflush` + `sleep(2)`. Resultado: o app fica em "Ativando acesso kernel…"
   e **fecha sozinho, sem crash report** (exit é encerramento limpo; não passa
   pelo handler de sinais).
2. **Trocar 3105↔3106, sozinho, NÃO corrige.** O `exit()` pós-fase existe no
   3105 original também. O diff 3105×3106 para iOS 18.2.1 é: limites de retry
   (3106), remoção de código A18 morto em `pe_v1`, remoção de `g_kernel_slide`,
   e a guarda A10+iOS17 em `offsets.m`. **Nenhum offset de 18.1–18.3 muda**;
   `sandbox_escape.m` só difere no nome do probe (`.3105_` × `.3106_`). O que
   corrige o fechamento é o **guard** `kexploit_run_guarded()` + remoção do
   `exit()` + watchdog→fallback — implementado na 1.0.4.
3. **1.0.3 embarcou o 3106** (evidência no binário na §2: `sandbox_probe_report`,
   `OOB read race failed`, `icmp6filter corruption`, `3106`, ausência de `3105`).
4. **1.0.4/build 5 (no disco, revisado):** fonte 3105 byte a byte + hotfix
   documentado; `exit()` removido; guard cobre kexploit→proc_self→sandbox_escape→
   `sandbox_access_is_active`; base scan e loops de corrida limitados; timeout
   120 s força fallback hotd0g; `Documents/EXTERNALIOS/kernel-debug.log` com
   append+fsync antes/depois das etapas; MHA-C2 do 3105 integrado **só** na rota
   bad_query (bundle `com.apple.mobile.MobileHouseArrest`).
5. **Riscos abertos / decisões do lead:** bundle MHA muda identidade do app
   (Keychain → `device_mismatch` em keys já vinculadas; UserDefaults/Documents
   novos; assinatura; hotd0g/Siri; ver §7) — **F-07**. F-01…F-06 e **F-09**
   (fallback bad_query→hotd0g quando a discovery falha) estão corrigidos na
   1.0.4; **F-10** foi atendido parcialmente (Conta mostra MHA-C2). Restam
   recomendações: log persistente do *site* do abort (**F-08**) e desaninhar
   MHA de `EXBadQuery isActive` (**F-11**).
6. **Perguntas ao usuário (sem resposta ainda):** o aparelho **reinicia** ou só
   o app fecha? Modelo (A17/A18?), build exato, instalação (TrollStore `.tipa`
   × AltStore/SideStore IPA), crash/panic em Ajustes → Privacidade e Segurança
   → Análise e Melhorias → Dados de Análise. Ver §8.3.

---

## 1. Sintoma e método

- Relato: iPhone **iOS 18.2.1** (build 22D68), **EXTERNAL IOS 1.0.3 (build 4)**;
  ao tocar **"Ativar acesso kernel"** (Home/Conta → alerta de risco → confirmar):
  "fica carregando e depois fecha".
- não há logs do aparelho no workspace; análise feita por:
  (a) leitura do IPA 1.0.3 (`EXTERNAL-IOS-1.0.3.ipa`, Info.plist 1.0.3/4);
  (b) código 1.0.3 congelado (snapshot 09:09) + código 1.0.4 em edição;
  (c) fontes **3105 reais** em
  `...\work\3105-recente\ThreeOneOSFive\` e diff contra
  `...\work\3105-recente\ThreeOneOSSix\` (que **é 3106**; nunca usado como fonte);
  (d) política/roteamento em `EXKernelExploit.*`, `EXSession.m`, `EXInjector.m`,
  `EXDeviceInfo.m`, `EXBadQuery.*`, `EXMHA.*`, `EXKernelPolicy.h`,
  `EXBadQueryPolicy.h`, `WQHotdog.m`/`WQAccessSafety.h`.

---

## 2. Evidência de que o IPA 1.0.3 embarcou o 3106

`EXTERNAL-IOS-1.0.3.ipa`: `Payload/ExternalIOS.app/Info.plist` →
`CFBundleIdentifier=com.proxyremote.externalios`,
`CFBundleShortVersionString=1.0.3`, `CFBundleVersion=4`; binário
`ExternalIOS` = 3.115.024 bytes. Strings (ASCII) encontradas no binário:

| String | Ocorrências | 1ª posição |
| --- | ---: | ---: |
| `sandbox_probe_report` | 1 | 2.571.178 |
| `OOB read race failed` (só 3106) | 1 | 1.845.759 |
| `icmp6filter corruption` (só 3106) | 1 | — |
| `3106` | 1 | 1.848.833 |
| `3105` | **0** | — |
| `kexploit_abort` | 1 | 2.568.571 |
| `kexploit aborted` | 1 | 1.846.953 |
| `pe_v2` | 15 | — |

> Nota (09:30): o `EXTERNAL-IOS-1.0.3.ipa` foi **substituído pelo
> `EXTERNAL-IOS-1.0.4.ipa`** (4.414.824 B, 09:29) no workspace; os offsets acima
> foram medidos no 1.0.3 antes da substituição e ficam registrados aqui. O teste
> `test_ipa_1_0_3_evidencia_3106_e_sem_3105` vira **skip** quando o arquivo não é
> mais 1.0.3.

**Verificação independente do IPA 1.0.4 (build de 09:29, 4.414.824 B; SHA-256
`fe5ea31f86e47d152be01fd191e2e4798b47153c519eecfdf6ee957f84ddf98d`)** —
confirmada por access-debug e tester: `Info.plist` 1.0.4/5 bundle
`com.apple.mobile.MobileHouseArrest`; binário 3.136.112 B: `3105`=1, `3106`=0,
`sandbox_probe_report`=0, `kexploit_run_guarded`=3, `guard caught`=2,
`kernel-debug.log`=2, `kexploit_abort`=1, `OOB read race failed`=1,
`com.apple.mobile.MobileHouseArrest`=3. (Os nomes `KRW_*_RETRY_LIMIT` são
macros de compilação e não aparecem como string; o texto `OOB read race failed`
confirma o caminho limitado.) O 1.0.4 embarcou **3105 + guard**, sem
`sandbox_probe_report`, coerente com a fonte congelada.

E o snapshot do código 1.0.3 confirmava: `kexploit/kexploit_opa334.m` = 3106
(41.649 B, SHA-256 `dfb5a31d4bb9…`), `sandbox_escape.m` = 3106 + probe próprio
(10.825 B), `sandbox_escape.h` com `sandbox_probe_report` (só existia no
wrapper 1.0.3; o 3105/3106 originais têm `sandbox_escape.h` de 205 B com 3
funções). O `OOB read race failed` confirma que o **3106** (limites de retry)
estava no binário, não o 3105.

---

## 3. Causa raiz: `exit(g_failureCode)` na fase pós-exploit

### 3.1 Cadeia exata (3105 original; 3106 é igual nesse ponto)

`...\ThreeOneOSFive\kexploit\kexploit_opa334.m`:

| Linha | Código / efeito |
| ---: | --- |
| 28–36 | comentário reconhece: "Outside the exploit phase … the original fatal behavior is kept"; `g_inExploitPhase`, `g_failureJmp`, `g_failureCode` |
| 40–49 | `kexploit_abort(int code)`: `g_failureCode=…; fflush; sleep(2); if (g_inExploitPhase) longjmp(g_failureJmp,1); **exit(g_failureCode);**` |
| 450–459 | `set_target_kaddr()`: `setsockopt` falhou → `FAILURE(0)` (→ abort) |
| 461–490 | `early_kread()`: `!is_kaddr_valid(where)` → `kexploit_abort(1)` (**470**); `getsockopt` falhou → `kexploit_abort(1)` (**488**) |
| 498–505 | `early_kwrite32bytes()`: `setsockopt` falhou → `FAILURE(0)` (→ abort) |
| 507–512 | `early_kwrite64()` = `early_kread` + `early_kwrite32bytes` |
| 936–950 | `kexploit_opa334()`: `g_inExploitPhase = 1; if (setjmp(g_failureJmp) != 0) { …; g_inExploitPhase = 0; return -g_failureCode; }` |
| 1026–1027 | **caminho de sucesso: `g_inExploitPhase = 0; return 0;`** |

No wrapper 1.0.3 (`EXKernelExploit.m`): `:433` `kexploit_opa334()` → `:440`
`proc_self()` → `:445` `sandbox_escape(selfProc)` → `:447`
`sandbox_probe_report(...)`. (`EXKernelExploit.m:433-462` do snapshot.)

`proc_self()` (`kutils.m:24-32`) lê `rwSocketPcb → socket → background_thread →
thread_ro → proc` por `kread64` → `early_kread64` (`krw.m:36-39`). Se o offset
não casar e algum desses endereços não for kernel-válido (> `0xFFFFF…`),
`is_kaddr_valid` (`krw.m:19-24`) falha → `kexploit_abort(1)` → **exit(1)**.

`sandbox_escape()` (`sandbox_escape.m:51-264`) usa `early_kread64`/`early_kread`/
`early_kwrite32bytes`/`early_kwrite64` em **34 pontos** (linhas 51,52,55,57,60,
63,69,71,79,81,88,89,92,94,146,152,157,159,167,169,179,182,185,190,196,197,202,
208,209,223,227,234,236,264 — leitura de `proc_ro`, varredura de candidatos a
`ucred`, `label`, `sandbox`, `ext_set`, `patch_chain`/`patch_ext`, `set_rw_class`).
Qualquer leitura/escrita desse primitivo que falhe (endereço candidato fora do
mapeado, `getsockopt`/`setsockopt` != 0) chama `kexploit_abort()` com
`g_inExploitPhase == 0` → `exit(1)`.

**Portanto:** o fechamento não precisa de crash; é `exit(1)` limpo depois de
~2 s de `sleep` dentro do abort. Somando o tempo normal do exploit (10–30 s,
`README` 3105/3106; `KernelExploit.swift` fala em 10–30 s; `pe_v2` A18 tem
`sleep(8)`), o sintoma é exatamente "fica carregando e depois fecha". Não há
crash report porque `exit()` não levanta sinal — o handler de crash do WQ
(`WQCrash.m:22` instala SIGABRT/SIGSEGV/SIGBUS/SIGILL/SIGFPE/SIGTRAP, chamado
em `main.m:11400-11412`) **não** é acionado por `exit`.

### 3.2 Por que 3105 × 3106 não é a causa

Diff completo `ThreeOneOSFive\kexploit` (3105) × `ThreeOneOSSix\kexploit` (3106):

| Arquivo | 3105 | 3106 | Diferenças |
| --- | ---: | ---: | --- |
| `kexploit_opa334.m` | 38.886 B (1.028 l.) | 41.649 B (1.064 l.) | +limites `KRW_OUTER_RETRY_LIMIT=5`, `KRW_CORRUPT_RETRY_LIMIT=20`, `KRW_RACE_ROUND_LIMIT=10`, `FAIL_OOB_RETRY_EXHAUSTED=90`, `FAIL_OOB_CORRUPT_EXHAUSTED=91`, `FAIL_RACE_ROUND_EXHAUSTED=92`; remove ramos mortos `isA18Device` em `pe_v1`; remove `g_kernel_slide` (vira print). Nada muda em `pe_v2`, offsets, `gIsA18Above`. |
| `offsets.m` | 49.641 B | 50.097 B | **só** adiciona guarda A10+iOS17 (`kexploit_abort(1)`); 18.x (18.0 / 18.1–18.3 / 18.4–18.5 / 18.6–18.7) idênticos, inclusive overrides A18. |
| `sandbox_escape.m` | 8.801 B | 8.801 B | **só** cabeçalho e nome do arquivo de probe (`.3105_` × `.3106_`); lógica idêntica. |
| `krw.*`, `kutils.*`, `vnode.*`, `offsets.h`, `kexploit_opa334.h`, `xpaci.h`, `machine_info.h` | — | — | **hash idêntico**. |

Consequências:
- **Nenhum offset de 18.2.1 (18.1–18.3, build 22D68) difere entre 3105 e 3106.**
  O suporte a 18.2.1 é o mesmo nos dois (`offsets.m:655-702`; `A18` em
  `687-693`; `gIsA18Above` em `238-242`, `gIsPACSupported` em `250` — ambos
  setados por `offsets_init()`, chamado no início de `kexploit_opa334()`).
- O 3106 *melhora* o comportamento de falha (limites → `longjmp` dentro da fase,
  sem exit), então **não** introduziu o fechamento; o 3105 original tem o mesmo
  `exit()` pós-fase. Trocar só a fonte para 3105 **não** teria corrigido o
  fechamento sem o guard. A 1.0.4 adota 100% o 3105 (exigência do usuário) e o
  hotfix de guard/limites é a correção real.
- O texto do `PORT-NOTES.md` da 1.0.4 registra isso (como patch task-36 no
  arquivo 3105).

### 3.3 Exit × panic/reboot × watchdog × crash (como distinguir)

| Hipótese | Compatível com o sintoma? | Como confirmar |
| --- | --- | --- |
| **`exit(1)` pós-exploit (esta análise)** | **Sim**: some depois de "carregando", sem spawn/reboot; sem crash report; `sleep(2)` no abort. | `kernel-debug.log` (1.0.4) mostraria `STAGE 1/2: kexploit_opa334() retornou 0` + `STAGE 2/2: … iniciando` **sem** o "retornou"; no 1.0.3 não havia log. Em 1.0.4 o abort vira `verdict=failed` + alerta + fallback (não fecha). |
| **Kernel panic / reboot** | Possível (o exploit pode corromper memória; há relatos do próprio 3105: "may restart the app/phone"; A10+17 reboots). Mas o usuário disse "fecha o app", não "reinicia"; se o aparelho **reinicia** ou dá respring, é panic. | Ver se o iPhone reinicia / pede senha; Ajustes → Privacidade e Segurança → Análise e Melhorias → Dados de Análise → `panic-full-*.ips`/`panic-*.ips`; no 1.0.4 o último registro do `kernel-debug.log` indica a etapa. |
| **Watchdog 0x8badf00d** | Improvável: o wrapper roda em fila serial de background (`runWithCompletion` → `EXKernelWorkQueue`), a main thread está livre para a UI; o exploit pode congelar por segundos, mas não bloquear a main. Watchdog de launch só mata se a main não responder. | `.ips` com `0x8badf00d`; nenhum encontrado aqui. |
| **Jetsam / OOM** | Possível em tese (loops sem limite no 3105 podiam alocar); mas o sintoma seria morte por memória, com log `JetsamEvent`/`.ips`. O `exit()` pós-fase é explicação mais direta e tem bug concreto. | `JetsamEvent-*.ips`; 1.0.4 limita retries/race rounds (F-04). |
| **Crash ObjC/SIGSEGV** | Possível, mas o handler `WQCrash` gravaria `last-crash.txt`/`.ips`; não achamos force-unwrap/`@throw`/assert nos EX*. | `ExternalIOS-*.ips`; `wq_crash` — `main.m:11400-11412` instala handlers. |

### 3.4 Perguntas que fecham o diagnóstico (sem resposta ainda)

- O iPhone **reinicia** (tela preta → maçã → pede senha) ou **só o app some**
  para a Home? (panic × exit)
- Modelo exato (Ajustes → Geral → Sobre → Nome do modelo) — A18 (iPhone 16/16
  Pro) usa `pe_v2` + `sleep(8)`; A17/A16 usa `pe_v1`.
- Build exato do iOS (Ajustes → Geral → Sobre → Versão; 18.2.1 = 22D68).
- Instalação: TrollStore `.tipa` × AltStore/SideStore/Sideloadly IPA (muda
  entitlements/identidade hotd0g; relevante para o bundle MHA, §7).
- `ExternalIOS-*.ips` / `panic-*.ips` / `JetsamEvent` em Ajustes → Privacidade
  e Segurança → Análise e Melhorias → Dados de Análise.
- `kernel-debug.log` na próxima tentativa (1.0.4): Arquivos → No Meu iPhone →
  EXTERNAL IOS → EXTERNALIOS → kernel-debug.log (ou Conta → Copiar diagnóstico).

---

## 4. Correção aplicada na 1.0.4 — revisão independente

Estado revisado (snapshot 09:09–09:25; hash final do kexploit em §11).

### 4.1 Guard externo cobre a cadeia inteira

- `kexploit_opa334.h`: exporta `kexploit_run_guarded(int (*body)(void *), void *ctx)`
  e `kexploit_last_failure_code(void)`.
- `kexploit_opa334.m:48-68` (≈): `kexploit_abort()` agora:
  `g_inExploitPhase` → `longjmp(g_failureJmp,1)`; senão `g_guardArmed` →
  `longjmp(g_guardJmp,1)`; senão **`pthread_exit(NULL)`** (último recurso; só
  encerra a thread de fundo; o watchdog de 120 s da Session força fallback).
  **Não há mais `exit()`** no arquivo (varredura em §6.6).
- `kexploit_run_guarded()` (`:74-90`): zera `g_failureCode`, arma
  `g_guardArmed=1`, `setjmp(g_guardJmp)`; no longjmp devolve
  `-(int)g_failureCode`; no retorno normal desarma e devolve `body(ctx)`.
- `EXKernelExploit.m:273-299` `EXKernelChainBody`: ordem 3105
  `kexploit_opa334()` → `proc_self()` → `sandbox_escape()` →
  `sandbox_access_is_active()`; loga antes/depois de cada etapa.
- `EXKernelExploit.m:575` `kexploit_run_guarded(EXKernelChainBody, &gEXKernelChainContext)`
  — **toda** a cadeia (não só o sandbox) está sob o guard.
- Semântica de setjmp revisada: `kexploit_opa334()` mantém o `setjmp(g_failureJmp)`
  interno (fase de exploit); um `FAILURE` dentro da fase cai no `longjmp` interno
  (mais recente) e retorna negativo sem tocar no guard; um `FAILURE` depois do
  `return 0` (fase zerada) cai no guard externo. Os locais do `EXKernelChainBody`
  ficam num struct global (`gEXKernelChainContext`) — correto para sobreviver ao
  `longjmp`; `runSynchronously` lê o struct depois do retorno, não variáveis
  locais modificadas após o setjmp. O caminho de longjmp não desmonta locks
  (o `EXKernelLock` é solto em `:548` antes do guard e re-adquirido em `:627`).

### 4.2 Veredito pós-guard (`EXKernelExploit.m:585-623`)

- `ret != 0` → `Failed` (kexploit falhou na fase; retorno negativo do 3105).
- `guardedResult == -1000` → `proc_self()` retornou 0 (F-05 corrigido: código
  distinto de abort; mensagem própria).
- `guardedResult < 0` → **abort pós-exploit capturado pelo guard** →
  `Failed`, diagnóstico "o app permaneceu aberto e vai usar hotd0g; se o
  aparelho ficar instável, reinicie-o". (É o que antes era `exit(1)`.)
- `sbxRet == 0 && accessActive > 0` → `Full`; senão, para iOS < 26 →
  `Limited` (semântica 3105: R/W vale, probe pode falhar); senão `Failed`.
- `Limited` **não** é tratado como sucesso cego: `EXInjector.m:1021-1034` faz
  probe POSIX do container e, se falhar, `noteFallbackWithDiagnostic` →
  hotd0g; `:1078-1092` idem quando o assetindexer não é achado.
- `sFallbackForced` (`:96`, `:628-634`, `:673-687`): se o watchdog/fallback já
  marcou `Failed` enquanto a thread do kernel ainda rodava, o retorno tardio
  **não** volta a `Active`.

### 4.3 Watchdog de 120 s → fallback (F-03)

`EXSession.m:1625-1643`: após 120 s sem retorno: incrementa geração,
`_preparingAccess=NO`, chama **`noteFallbackWithDiagnostic`** (antes não
chamava → estado ficava `Running` e o próximo `prepareAccess` retornava
`NeedsKernel`/Busy), `_refreshDeviceInfoFromCache`, notifica, e chama
`prepareAccessWithCompletion` (hotd0g). Revisão: ok.

### 4.4 Limites de retry e scan (F-04)

- `kexploit_opa334.m:451-472`: `KRW_OUTER_RETRY_LIMIT=5` em
  `physical_oob_read_mo_with_retry` → `FAILURE(FAIL_OOB_RETRY_EXHAUSTED=90)`.
- `:635-649`: `KRW_CORRUPT_RETRY_LIMIT=20` no loop de corrupção do
  `icmp6filter` → `FAILURE(91)`.
- `:708-802` / `:862-969`: `KRW_RACE_ROUND_LIMIT=10` em `pe_v1`/`pe_v2` →
  `FAILURE(92)`.
- `:841-850`: `wiredRetries > 64` no `do/while` de alocação wired do `pe_v2`.
- `:1065-1060`: base scan `while (true)` com `baseScanSteps > 65536` páginas →
  `FAILURE(2)`.
- Todos os `FAILURE` acima são dentro de `g_inExploitPhase==1` → `longjmp`
  interno → `kexploit_opa334()` retorna negativo → wrapper `Failed` → hotd0g.
  **Não fecham o app.**
- Estes limites espelham os do 3106; ficam documentados como **hotfix task-36
  aplicado ao arquivo 3105** (não são fonte/atribuição 3106; ver §11 e
  `PORT-NOTES.md` — atualizar o hash final lá).

### 4.5 Diagnóstico persistente

Ver §8.

---

## 5. Achados (status)

| ID | Achado | Severidade | Status 1.0.4 | Evidência |
| --- | --- | --- | --- | --- |
| **F-01** | `kexploit_abort()` pós-fase chamava `exit(g_failureCode)` → app fecha silenciosamente após `sandbox_escape`/`proc_self` | **Crítica** | **Corrigido**: guard + `exit()` removido + timeout→fallback | 3105 `kexploit_opa334.m:40-49,1026`; 1.0.3 `EXKernelExploit.m:440-447`; 1.0.4 `:575` |
| **F-02** | Wrapper 1.0.3 usava `sandbox_probe_report` (símbolo só do probe próprio sobre 3106); 3105 `sandbox_escape.h` só tem `sandbox_escape`, `sandbox_access_is_active`, `sandbox_elevate_to_root` | Média (build/API) | **Corrigido**: 3105 byte a byte; wrapper usa `sandbox_access_is_active()` | `sandbox_escape.h` 205 B; `EXKernelExploit.m:292-298` |
| **F-03** | Timeout 120 s do kernel não forçava fallback (estado `Running` → `NeedsKernel`/Busy; só saía relançando) | Alta | **Corrigido**: `noteFallbackWithDiagnostic` no timeout | `EXSession.m:1625-1643`; `EXKernelExploit.m:673-687` |
| **F-04** | 3105 tinha `while (true)` sem limite (corrupção icmp6filter, `pe_v1`, `pe_v2`, base scan, retry OOB) → "Ativando…" para sempre; 120 s só avisava | Alta (hang) | **Corrigido**: limites acima; só resta o base scan limitado | 3105 `:411-420,581,649,794,992`; 1.0.4 `:451-472,635-649,708-802,862-969,1065-1060` |
| **F-05** | `guardedResult < 0` vinha antes de `selfProc == 0`; `EXKernelChainBody` retornava `-2` → mensagem "abortou na fase pós-exploit (código 2)" em vez de `proc_self=0` | Baixa (diagnóstico) | **Corrigido**: `return -1000` + ramo próprio antes de `< 0` | `EXKernelExploit.m:289,593-597` |
| **F-06** | Fallback MHA de leitura usava `[NSData dataWithContentsOfFile:]` sem teto antes de ler; `maxBytes==0` (assetindexer) aceitava qualquer tamanho → risco de jetsam; fallback de escrita sem teto | Média (bad_query/MHA) | **Corrigido**: `lstat` + cap 256 MiB antes de ler; escrita rejeita >256 MiB | `EXInjector.m:115-136,138-152` |
| **F-07** | Bundle `com.apple.mobile.MobileHouseArrest` muda identidade: Keychain default group → `device.id` novo → `device_mismatch` em keys antigas; UserDefaults/Documents novos (backups, carrier, log); assinatura/App ID; hotd0g/Siri; ver §7 | **Alta (produto)** | **Aberto/decisão lead**; mitigação documentada | §7; `EXKeychain.m:15,33`; `EXTERNAL-README` |
| **F-08** | `kexploit_abort()` só imprime em stdout; o log persistente registra "iniciando" sem "retornou", mas não o *site*/código do abort (nem se o guard foi acionado) | Baixa (diagnóstico) | **Recomendado**: hook C de log no abort (ver §8.2) | `kexploit_opa334.m:48-68` |
| **F-09** | bad_query: probe OK mas discovery falha não chamava `noteFailedWithDiagnostic` → rota ficava `bad_query` e não caía em worse_query/hotd0g (só erro) | Média (fallback) | **Corrigido**: `noteFailed` no container/assetindexer → reentra com state Failed → hotd0g | `EXInjector.m:1086-1091,1115-1118`; `EXBadQuery.m:378-399` |
| **F-10** | `EXDeviceInfo`/UI não mostravam estado MHA-C2 nem diagnóstico MHA; `EXMHA.isSupported` não é version-gated (só usado em bad_query — ok) | Baixa (UX) | **Parcial**: Conta mostra `EXMHA lastDiagnostic` (`EXAccountViewController.m:1388-1389,1467-1468`); `EXDeviceInfo` ainda não | `EXDeviceInfo.m:360-399` |
| **F-11** | Após `noteFailed` do bad_query com `EXMHA.isActive=YES`, `EX_syncGrantPath` continua retornando YES (pula `wq_grant`); helpers caem em `wq_*` (que auto-grantam); MHA direto aninhado em `[EXBadQuery isActive]` (achado do ios-core) | Baixa (fallback) | **Recomendado**: desaninhar MHA e incluir em `EXPathIsGameContainer` | `EXInjector.m:180-184,1086-1118` |

---

## 6. Auditoria das rotas

### 6.1 Kernel — iOS 17.0–17.7.x / 18.0–18.7.1 (inclui 18.2.1)

- **Política** (`kexploit/EXKernelPolicy.h`): 17.x (exceto **A10+iOS17**, que
  trava/reinicia — recusado), 18.x até 18.7.1; 18.7.2+ recusado (CVE-2025-43510
  /43520). `EXKernelExploit` também exige build plausível (`EXKernelBuildLooksPlausible`,
  2+ dígitos, letra maiúscula, sufixo). Simulador: `isSupported=NO` e
  `runSynchronously` recusa.
- **Explícito/uma vez**: único caminho é `EXSession.activateKernelAccessWithCompletion:`
  → alerta de risco (Home e Conta) → `EXKernelExploit.runWithCompletion:` →
  fila serial de background; `sAttempted` permite 1 tentativa/launch; nunca
  auto-run. `runSynchronously` recusa main thread.
- **Sem carrier**: `needsHotdogCarrier` retorna NO enquanto kernel suportado e
  `state != Failed` (`EXInjector.m:615-640`).
- **Fallbacks** (todos revisados):
  1. `kexploit_opa334` retorna ≠0 → `Failed` → `prepareAccess` → hotd0g.
  2. pós-exploit aborta (antes `exit`) → guard → `Failed` → hotd0g + alerta.
  3. `proc_self=0` → `-1000` → `Failed` → hotd0g.
  4. `Limited`/`Active` mas container não acessível por POSIX →
     `noteFallbackWithDiagnostic` → hotd0g (`EXInjector.m:1021-1034`).
  5. `Active` mas assetindexer não achado → `noteFallback` + reentra
     (`:1109-1118`).
  6. timeout 120 s → `noteFallback` → hotd0g (`EXSession.m:1625-1643`).
  7. `noteFallback` nunca volta a `Active` (`sFallbackForced`).
- **Riscos residuais**: (a) um abort pós-exploit no meio de `sandbox_escape`
  pode deixar o R/W ou o sandbox parcialmente alterados; o código avisa para
  reiniciar se o aparelho ficar instável e cai para hotd0g no mesmo processo;
  (b) falha do kernel exige **relaunch** para tentar de novo (por design);
  (c) `Limited` ainda usa POSIX: `EXInjector` verifica antes de confiar;
  (d) MHA-C2 **não** é usado no kernel (teste garante ausência de `EXMHA` em
  EXKernelExploit/EXBadQuery e ordem kernel→bad_query→MHA nos helpers).
- 18.2.1: coberto pelos offsets 18.1–18.3 (`offsets.m:655-702`) e A18
  (`gIsA18Above`, `pe_v2` + `sleep(8)`); coberto pela policy (18.2.1 < 18.7.2);
  build 22D68 casa `EXKernelBuildLooksPlausible`.

### 6.2 bad_query — iOS 26.0–26.6.1 (+ MHA-C2)

- `EXBadQueryPolicy.h`: 26.0–26.6.1 apenas (26.6.2+/26.7+ → worse_query/hotd0g).
- `EXBadQuery probe` (`EXBadQuery.m:378-399`): grant em
  `/var/mobile/Containers/Data/Application`; falha → `noteFailedWithDiagnostic`
  (`state=Failed`) → `EXDeviceInfo` route deixa de ser bad_query e cai na lógica
  WQ (worse_query/hotd0g). Sem exit/assert; `dlsym`/`dlopen` checados;
  leituras com teto (256 MiB; `EXBadQueryReadPOSIX`), `fsgetpath` com teto de
  inode dinâmico; `bad_query.c` (3105) sem exit/abort.
- Rota (`EXInjector._syncPrepareAccessWithContainer`): probe automático se
  `Idle`; nunca requer unlock; `EX_sync*` usa grant por path com fallback
  `bad_query_list`/`fsgetpath`.
- **MHA-C2** (`EXMHA.*`; `exploit/mcm_bridge.{h,m}` 3105 byte a byte):
  no ramo `else if ([EXBadQuery isActive])` de `_syncLocateContainerWithError`
  (`EXInjector.m:731-742`): primeiro `EXMHA resolveGameContainerPath`
  (`MCMActivateContainerPath(2, "com.dts.freefireth", NO)` → ativa token sandbox
  do container; se recusado, enumera class-2 e tenta candidatos
  `com.dts.freefireth`/`freefire`); se MHA falhar →
  `[EXBadQuery findGameContainerPath]` (POSIX/grants + metadata plist) →
  LaunchServices → listagem WQ. Helpers `EX_syncStatPath/ListDir/ReadPath/
  WritePath/FileVersion` fazem bad_query primeiro e só então fallback POSIX
  direto se `[EXMHA isActive]` (`:84-171`).
  - **Coexistência**: MHA (token MCM do container) e `bad_query` (grants por
    path) coexistem; o código tenta bad_query primeiro e usa MHA como fallback
    (F-06 corrigido: cap 256 MiB / `lstat` antes de ler; escrita cap 256 MiB).
  - **Kernel independente**: kernel nunca chama EXMHA; em 18.2.1 (rota kernel)
    MHA-C2 não é necessário nem consultado. Bundle MHA não altera o caminho
    kernel (só `EX_sync*` `isActive` gates, sempre após o teste kernel).
  - **Requisitos**: bundle `com.apple.mobile.MobileHouseArrest`
    (`mcm_bridge.m:289`); `mcm_bridge.m` compilado (device; excluído do
    simulador; `-lxpc` via build); app-id do `.tipa` =
    `EXTERNAL000.com.apple.mobile.MobileHouseArrest`; `Info.plist` bundle MHA.
  - **Fallback (F-09 corrigido)**: `EXBadQuery probe` OK + container não
    encontrado → `[EXBadQuery noteFailedWithDiagnostic:…]` (`EXInjector.m:1086-1091`)
    → reentra `_syncPrepareAccessWithContainer` já com state `Failed` → hotd0g;
    assetindexer ausente idem (`:1115-1118`). Revisão: ok.
  - **Risco residual (F-11)**: depois de `noteFailed` com `EXMHA.isActive=YES`,
    os helpers `EX_sync*` caem em `wq_*` mas `EX_syncGrantPath` ainda retorna
    YES por MHA (pula `wq_grant`); os `wq_*` auto-grantam (`wq_list`/`wq_open`),
    então o fallback deve funcionar. Recomendação: desaninhar MHA de
    `[EXBadQuery isActive]` e incluir MHA em `EXPathIsGameContainer`.
  - **Risco do bundle**: ver §7 (F-07).

### 6.3 worse_query — iOS 26.7–27.2 e 27.3 beta 1 (24C5037i)

- Não usa kernel/bad_query/MHA; rota WQ existente (`wq_worse_query_available`,
  App Group). `EXKernelExploit`/`EXBadQuery` são `unsupported` nessas versões →
  `EXDeviceInfo` route cai em `worse_query`/`hotd0g` (`EXDeviceInfo.m:373-399`).
- Depende de **App Group** `group.com.proxyremote.externalios` — preservado nos
  3 entitlements (teste). Bundle MHA não altera o App Group, mas o perfil de
  assinatura precisa continuar com o grupo (ver §7).
- Regressão esperada: nenhuma mudança de código WQ; risco é só de assinatura/
  identidade (bundle).

### 6.4 hotd0g — iOS 15/16, 18.7.2+, 27.3 beta 2+

- Fluxo WQ existente intacto (`WQHotdog.m`); `needsHotdogCarrier` não bloqueia
  enquanto kernel/bad_query suportado e não falhou; após falha aplica a lógica
  de carrier (iOS 18+: probe em background com timeout limitado
  `waitForHotdogCarrierProbe:2.0`; iOS <18 sem carrier).
- `_hotdogStatusIndicatesMissingCarrier` → `NeedsCarrier` com mensagem/diagnóstico
  real; picker de pasta (`UIDocumentPicker`), bookmark, `notifyHotdogCarrierSaved`.
- **Impacto do bundle MHA**: `WQSiriClientBundleID(application-identifier,
  signingIdentifier)` = sufixo após team ID = `com.apple.mobile.MobileHouseArrest`
  → "casa" com o bundle instalado em teoria (`EXDeviceInfo` `EXSignatureSummary`).
  Mas o `siriactionsd` pode tratar bundle `com.apple.*` de forma especial e
  pode já existir app de sistema com esse ID (colisão na instalação). **Testar
  hotd0g em 18.7.2+ / 27.3b2+ e 15/16**; se quebrar, publicar build separado
  (ver §7.4).

### 6.5 Matriz de fallback (resumo)

```
iOS 17.0–17.7.x / 18.0–18.7.1 → kernel (botão explícito)
   falha/abort/timeout/POSIX falha → hotd0g (carrier em 18+)
iOS 26.0–26.6.1 → bad_query (automático) + MHA-C2 (bundle MHA)
   probe falha → Failed → worse_query? não existe em 26.x → hotd0g
   probe OK, MHA falha → bad_query/POSIX/metadata → LaunchServices/WQ → hotd0g
   probe OK, discovery falha → noteFailed → hotd0g (F-09 corrigido)
iOS 26.7–27.2 / 27.3b1 → worse_query (App Group) → hotd0g (preferência/carrier)
iOS 15/16, 18.7.2+, 27.3b2+ → hotd0g
```

### 6.6 Varredura `exit`/`abort`/`assert`/`@throw`/force-unwrap

Varredura em `external-ios/*.{m,c,h}`, `kexploit/*`, `exploit/*`
(comentários removidos), resultados:

- `kexploit/kexploit_opa334.m:67` `pthread_exit(NULL)` — último recurso do
  `kexploit_abort` sem guard (thread de fundo; Session watchdog cobre).
- `main.m:6566` `exit(0)` — só o botão "Quit Now" do seletor de idioma do WQ
  legado (inalcançável pelo EXRootController; não é chamado por nenhum EX*).
- `WQCrash.m:129` `raise(signal)` — re-raise intencional do handler de crash
  (para o iOS gerar o `.ips`) — não é caminho de encerramento silencioso.
- `WQScanTask.m` `NSAssert(NSThread.isMainThread…)` — só nas tarefas de scan do
  WQ (UI WQ inalcançável; `EXInjector` faz `wq_set_full_scan_ui(EXWQFullScanDecline,
  NULL)`); nenhum uso em EX*.
- **Nenhum** `exit(`, `_exit(`, `abort(`, `@throw`, `NSException`, `NSAssert`,
  `NSCAssert`, `raise(` em `EX*.m` (EXKernelExploit, EXInjector, EXSession,
  EXDeviceInfo, EXBadQuery, EXMHA, EXAPIClient, EXSecurityGuard, EXKeychain).
- `dispatch_sync` não aparece nos EX*; há `dispatch_semaphore_wait` com
  timeout (EXSession espera resposta da main por 1,5 s;
  `waitForHotdogCarrierProbe:2.0`); `EXScanDeadlineSeconds` limita a varredura
  do assetindexer; `EXKernelMaxReadBytes`/Write 256 MiB; path caps 1024 B.
- Swift: `EXCrypto.swift` sem force-unwrap (`!`) em caminho crítico (não
  auditado linha a linha aqui — fora do escopo do crash).
- `EXSecurityGuard`/anti-debug: sem dependência de bundle id; não interfere na
  rota kernel. `EXSecurityGuard` é checado em login/refresh (não no exploit).

---

## 7. MHA-C2 e o bundle `com.apple.mobile.MobileHouseArrest`

### 7.1 Requisito e mecanismo (3105)

- `exploit/mcm_bridge.m` (3105, byte a byte) **só funciona** se
  `NSBundle.mainBundle.bundleIdentifier == @"com.apple.mobile.MobileHouseArrest"`
  (`mcm_bridge.m:289-292`); `MCMEnumerateIdentifiersForClass`, `MCMContainerPathForIdentifier`
  e `MCMActivateContainerPath` usam `libsystem_containermanager.dylib` via
  `dlsym` (`container_query_*`, `container_copy_sandbox_token`,
  `container_object_sandbox_extension_activate`). `MCMActivateContainerPath`
  guarda um lease (`MCMRetainedLease`) e ativa o token; `EXMHA` chama
  `MCMActivateContainerPath(2, "com.dts.freefireth", NO)` e valida o caminho
  `/private/var/mobile/Containers/Data/Application/<UUID>`; fallback: enumera
  class-2 e tenta `com.dts.freefireth`/`*freefire*`.
- O README do 3105 diz: "Device functionality requires signing with an
  enterprise certificate"; "SideStore, AltStore, 3uTools, LiveContainer are
  not supported installation paths"; "The target bundle identifier is
  intentionally `com.apple.mobile.MobileHouseArrest`; changing it can break the
  MHA-C2 app-container workflow".

### 7.2 Escopo correto (confirmado com o lead)

- **MHA-C2 é para a rota bad_query (iOS 26.0–26.6.1)**, para descoberta/
  ativação de containers via MCM + grants do bad_query.
- **Não é requisito do kernel (iOS 17–18.7.1)**: o 18.2.1 do usuário não usa
  MHA; kernel = POSIX/metadata após o sandbox escape; `EXKernelExploit` não
  referencia `EXMHA` (teste garante).
- No bad_query, MHA é primário para descoberta/ativação; se falhar, cai em
  `bad_query`+POSIX/metadata (e depois WQ), sem fechar o app.
- O bundle MHA é uma mudança **global** do app (não só do bad_query).

### 7.3 Riscos do bundle MHA (F-07) — decisão do lead

1. **Keychain / device binding (maior impacto)**: `EXKeychain` usa service
   explícito `com.proxyremote.externalios.credentials` (`EXKeychain.m:15`) e o
   **access group padrão** (sem `kSecAttrAccessGroup`). O access group padrão
   deriva do app-id; com o bundle novo, os itens antigos (device.id, token,
   enc_key, mac_key) ficam inacessíveis → o app gera **novo `device.id`**.
   Keys já vinculadas ao device antigo → `device_mismatch` ("Key já vinculada a
   outro dispositivo") até reset: admin/reseller
   `POST /api/{admin,reseller}/keys/{id}/external-device/reset` (a UI admin já
   tem "Desvincular dispositivo"). O README (tabela de impacto do bundle) e a
   mensagem de `device_mismatch` no `EXAPIClient` já orientam o usuário
   (atualizados pelo ios-core). Alternativa: entitlements com
   `keychain-access-groups` incluindo o app-id antigo (não testado em
   AltStore/SideStore; TrollStore permite) — ou reinstalar a build antiga.
2. **App novo, não update**: bundle id diferente → instala lado a lado com o
   1.0.3; UserDefaults e Documents são por bundle → **backups do jogo em
   `Documents/EXTERNALIOS/backup`, carrier do hotd0g (UserDefaults), e o novo
   `kernel-debug.log` começam vazios**. O App Group
   (`group.com.proxyremote.externalios`) permanece o mesmo nos 3 entitlements
   (preservado; é o que worse_query usa).
3. **Assinatura**: `com.apple.*` como App ID pode ser recusado por
   AltStore/SideStore/perfis comuns; o 3105 exige enterprise signing. O
   `.tipa` TrollStore (app-id `EXTERNAL000.com.apple.mobile.MobileHouseArrest`)
   é o caminho natural. O `entitlements.plist` (IPA base, sem app-id) continua
   sem App Group? — contém o App Group, mas AltStore/SideStore precisam de
   perfil com App Group; manter instruções e, se necessário, **build separada
   MHA (bad_query) × build padrão (hotd0g/worse_query)**.
4. **hotd0g/Siri**: `WQSiriClientBundleID` passa a devolver
   `com.apple.mobile.MobileHouseArrest` (casa com o app-id/installed bundle em
   teoria). Riscos: `siriactionsd` pode não aceitar bundle `com.apple.*`; pode
   haver app de sistema com esse ID (colisão). **Testar 15/16, 18.7.2+,
   27.3b2+**. Se hotd0g quebrar, build separada (MHA só 26.0–26.6.1).
5. **worse_query (26.7–27.2/27.3b1)**: depende do App Group; preservado.
   Validar com perfil que inclua o grupo (o bundle pode exigir novo App ID
   + capability).
6. **Backend**: login usa key+IPv4+device.id+versão/build; não envia bundle id
   → não muda API. O efeito é o device.id novo (item 1). O `app_build` sobe
   para 5 (min 2 aceito).
7. **Anti-crack/`EXSecurityGuard`**: sem checks de bundle; sem impacto.
8. **`MCMActivateContainerPath` + bad_query**: coexistem; token MHA só cobre o
   container ativado; `EX_sync*` tenta bad_query antes e usa POSIX direto só
   como fallback; F-06 (cap 256 MiB/`lstat`) corrigido.
9. **`EXMHA isSupported`** não verifica iOS 26 (só bundle+símbolos); inofensivo
   porque só é chamado dentro do ramo bad_query.

### 7.4 Recomendações MHA

- Manter bundle MHA **somente se** o lead aceitar o custo de identidade; avisar
  usuários: re-login + reset de dispositivo das keys external antigas; backups
  antigos não migram; carrier do hotd0g re-selecionar.
- Documentar instalação recomendada (TrollStore `.tipa`) e manter IPA/entitlements
  coerentes; se hotd0g/Siri ou AltStore forem requisito, **duas builds**:
  `EXTERNAL-IOS` padrão (bundle `com.proxyremote.externalios`, hotd0g/worse_query)
  e `EXTERNAL-IOS-MHA` (bundle MHA, bad_query 26.0–26.6.1).
- Testar em 26.0–26.6.1: MHA resolve container, bad_query grants, leitura/
  escrita, fallback MHA→bad_query, e em 26.7+/18.7.2+ o hotd0g/worse_query.
- Se possível, oferecer migração de keychain (keychain-access-groups com os dois
  app-ids) para preservar `device.id`; senão documentar reset.

---

## 8. Diagnóstico persistente (`Documents/EXTERNALIOS/kernel-debug.log`)

### 8.1 Implementado (revisado)

- `EXKernelDebugLogPath` (`EXKernelExploit.m:192-198`):
  `Documents/EXTERNALIOS/kernel-debug.log` (mesma pasta do backup; visível no
  Files app — `UIFileSharingEnabled` e `LSSupportsOpeningDocumentsInPlace` =
  true no Info.plist).
- `EXKernelAppendDebugLine` (`:218-243`): `open(O_WRONLY|O_CREAT|O_APPEND,0600)`
  → `write` em loop (EINTR) → **`fsync(fd)`** → `close`; cria o diretório;
  `@synchronized` para serializar.
- Antes/depois de cada etapa (`EXKernelChainBody` `:273-299`):
  `STAGE 1/2: kexploit_opa334() — iniciando` / `retornou %d`;
  `STAGE 2/2: proc_self() — iniciando` / `retornou 0x%llx`;
  `sandbox_escape(0x…) — iniciando` / `retornou %d`;
  `sandbox_access_is_active() — verificando` / `= %d`.
  Cabeçalho (`:557-568`): versão/build do app, iOS versão/build, `hw.machine`,
  `cpufamily`, A10, policy, "guard armado". Fim: `verdict`, `last failure
  code`, duração (`:577, :644`).
- `debugLogPath`, `debugLogExcerpt` (últimos 6.000 B), `diagnosticForCopy`
  (`:690-725`); a Conta usa `diagnosticForCopy` (`EXAccountViewController.m:1469`)
  e mostra o caminho do log (`:1385`); botão de copiar diagnóstico.
- Sem segredos: só versões, CPU, códigos, caminhos e etapas (não há
  token/enc_key/mac_key/senha).
- **Sobrevive a panic/reboot?** O `fsync` por linha garante o que já foi
  escrito; um panic depois de "STAGE 2/2 … iniciando" deixa a última linha
  gravada; um `exit(1)` (não mais usado) também. Um panic durante
  `kexploit_opa334` deixa "STAGE 1/2 … iniciando" sem "retornou" → indica
  panic na fase 1; abort pós-exploit deixa "STAGE 2/2 … iniciando" sem
  "retornou" + `guard: … retornou -N` na 1.0.4.

### 8.2 Lacunas e recomendações

- **F-08**: `kexploit_abort()` (C) não grava no log; só `printf` (não coletado).
  Adicionar um hook fraco opcional, ex.:
  `__attribute__((weak)) void ex_kernel_abort_log(int code, int inPhase, int guardArmed);`
  chamado antes do `longjmp`/`pthread_exit`; o wrapper implementa gravando
  `"abort code=%d phase=%d guard=%d"` no `kernel-debug.log` (fsync). Assim
  sabermos qual check falhou (is_kaddr_valid 470/488 etc.) — hoje só a etapa.
- Registrar também o *backtrace* é opcional (custa tempo no abort; o `sleep(2)`
  já existe). Um contador de passos/`g_inExploitPhase` no log basta.
- Expor o `last-crash.txt` do `WQCrash` (Application Support/Crash) no
  diagnóstico/Conta ou copiá-lo para `Documents/EXTERNALIOS/` para o usuário
  poder enviar (hoje fica em Application Support, não visível no Files).
- Após mudança de bundle, o log antigo fica no container do app antigo; avisar
  o usuário para coletar antes de desinstalar o 1.0.3.
- Retenção: log append sem rotação é pequeno (dezenas de linhas/tentativa);
  opcional truncar em ~256 KB.
- `EXDeviceInfo` não mostra estado MHA; `EXMHA lastDiagnostic` só vai para
  `wq_log`; incluir em Conta/diagnóstico (F-10).

### 8.3 O que pedir ao usuário (mensagem pronta)

> Para fechar o diagnóstico do fechamento no "Ativar acesso kernel":
> 1. Depois de tocar o botão, **o iPhone reinicia** (tela preta/maçã/pede
>    senha) ou **só o app volta para a Home**?
> 2. Modelo do iPhone (Ajustes → Geral → Sobre → Nome do modelo) e versão do
>    iOS (Ajustes → Geral → Sobre → Versão; 18.2.1 = 22D68).
> 3. Instalou por **TrollStore (.tipa)** ou **AltStore/SideStore/Sideloadly (IPA)**?
> 4. Enviar, se existirem: **Ajustes → Privacidade e Segurança → Análise e
>    Melhorias → Dados de Análise** → `ExternalIOS-*.ips`, `panic-*.ips`,
>    `JetsamEvent-*.ips` (procure "External"/"panic").
> 5. Na 1.0.4, após tentar: **Arquivos → No Meu iPhone → EXTERNAL IOS →
>    EXTERNALIOS → kernel-debug.log** (ou Conta → copiar diagnóstico).
> 6. Se o aparelho ficar instável depois, reinicie antes de tentar de novo;
>    a rota hotd0g continua disponível.

(No iPhone, "Análise e Melhorias"/"Dados de Análise" fica em Ajustes →
Privacidade e Segurança; em versões pt-BR pode aparecer como "Análise e
Melhorias".)

---

## 9. Testes adicionados / executados

Arquivo novo: `external-ios/tests/test_access_debug.py` (independente; não
edita os arquivos do kernel-ios). Cobre:

- **Proveniência 3105**: hashes byte a byte de `offsets.*`, `sandbox_escape.*`,
  `krw.*`, `kutils.*`, `vnode.*`, `xpaci.h`, `machine_info.h`,
  `bad_query.{c,h}`, `mcm_bridge.{h,m}`; `kexploit_opa334.{m,h}` = 3105 + hotfix
  (sha final); ausência de `MGImageReader`/`sandbox_probe_report`/`3106` no
  código; presença dos limites de retry do hotfix.
- **Causa raiz**: relatório contém as evidências (`exit(g_failureCode)`,
  `g_inExploitPhase`, `kexploit_abort`, `sandbox_escape`, `early_kread`,
  `is_kaddr_valid`); `kexploit_abort` sem `exit()`; fase zerada antes do
  `return 0`; guard + `pthread_exit` de último recurso.
- **Guard**: `kexploit_run_guarded` no header e no wrapper; ordem
  kexploit→proc_self→sandbox_escape→sandbox_access_is_active; `-1000` antes
  de `<0`; `sFallbackForced`; `noteFallbackWithDiagnostic`.
- **Sem terminação nos EX***: `exit/_exit/abort/raise/kill/NSAssert/NSCAssert/
  @throw/NSException` ausentes em EXKernelExploit/EXInjector/EXSession/
  EXDeviceInfo/EXBadQuery/EXMHA/EXAPIClient/EXSecurityGuard/EXKeychain.
- **Loops**: base scan limitado; só 1 `while (true)`; limites
  `KRW_OUTER/CORRUPT/RACE_ROUND`, `FAIL_*`, `wiredRetries > 64`.
- **Rotas/fallback**: kernel explícito/1 tentativa; timeout 120 s →
  `noteFallback`; `needsHotdogCarrier`; kernel Failed→hotd0g; Active sem
  container/assetindexer→fallback; bad_query probe/falha; prioridade
  kernel→bad_query→worse_query/hotd0g em `EXDeviceInfo`.
- **Diagnóstico**: path/append/fsync/stages antes-e-depois; header; versão/build
  a 1.0.4/5; `debugLogExcerpt`/`diagnosticForCopy`; Conta; Files.
- **MHA-C2**: bundle `com.apple.mobile.MobileHouseArrest` no Info.plist; app-id
  do `.tipa`; App Group preservado nos 3 entitlements; `mcm_bridge` 3105
  chamado com `MCMActivateContainerPath(2, "com.dts.freefireth", NO)`;
  MHA só no ramo bad_query; fallback MHA→bad_query; kernel sem EXMHA; ordem
  kernel→bad_query→MHA nos helpers; F-06 (cap 256 MiB / stat antes de ler).
- **Evidência 1.0.3**: teste lê o IPA (se ainda existir) e confere os
  marcadores 3106 / ausência de 3105.
- **Relatório**: completude (F-01…F-07, MHA-C2, rotas, `kernel-debug.log`,
  etc.).

Execução e resultado: §9.1.

### 9.1 Resultado (2026-12-19, estado final 1.0.4/5, kexploit `a98e7f2e…`)

- `python -m pytest external-ios/tests/test_access_debug.py -q` → **16 passed**
  (0.60 s) antes de o IPA 1.0.3 ser substituído; depois do build 1.0.4 no
  workspace (09:29) → **15 passed, 1 skipped** (o teste do IPA 1.0.3 é skip
  esperado).
- `python -m pytest external-ios/tests/test_external_ios_kernel_policy.py -q`
  (suite do tester) → **7 passed**.
- `test_external_ios_static.py` (tester) e `scripts/verify_external_ios.py`
  (infra) são de outros donos; pelo relato deles: static 27 OK, verifier ~164 OK
  (as falhas restantes eram docs/hash, não código).
- Nota: `SHA_OPA334_PATCHED` em `test_access_debug.py` deve ser atualizado se o
  patch do kexploit mudar; o teste de fonte confere o hash e avisa.

---

## 10. Limitações

- **Sem iPhone físico / logs**: a causa raiz é conclusão por código (muito
  forte: bug concreto + caminho de execução + sintoma), não observação direta.
  Confirmar com: (a) aparelho reinicia? (b) crash/panic `.ips`; (c)
  `kernel-debug.log` da 1.0.4; (d) a 1.0.4 **não** deve mais fechar — deve
  mostrar alerta "Não foi possível ativar o acesso kernel" + fallback hotd0g.
- Não executo o exploit (sem hardware); não validei offsets 18.2.1 em runtime
  nem o `sandbox_escape` real.
- Não validei MHA-C2/`mcm_bridge` em iPhone iOS 26, nem a assinatura MHA em
  AltStore/SideStore, nem hotd0g com o bundle MHA.
- Não compilei o app (clang/CI é do kernel-ios/infra); a revisão é estática +
  leitura do IPA 1.0.3.
- `EXCrypto.swift`/rede/API v2 não foram reauditados a fundo (fora do escopo
  do fechamento).
- O diff 3105×3106 foi feito byte a byte nos arquivos de `kexploit/`; outros
  helpers (KernelExploit.swift etc.) foram lidos para entender a semântica
  3105 (limited <26; `sandbox_access_is_active`).
- O teste de hash do `kexploit_opa334.m` precisa ser atualizado se o
  kernel-ios mudar o patch (constante `SHA_OPA334_PATCHED`).

---

## 11. Hashes / referências

Fonte 3105 (`...\work\3105-recente\ThreeOneOSFive\`), SHA-256:

| Arquivo | SHA-256 / observação |
| --- | --- |
| `kexploit/kexploit_opa334.m` | original **1dfcd625a1a0**b2f8… (`1dfcd625a1a0b2f8b28ebb94e50f990ad6cc8cd928ee08e7dfc92e90b94e68cb`, 38.886 B) → 1.0.4 patch `a98e7f2eafb7d4e7471a127aa69f876bb0b910c6e160d4d4c3dddbbd55c1c3be1` (43.034 B) |
| `kexploit/kexploit_opa334.h` | `b78901b4d0eb…` original → patch `ae6f9724c6d1ef8cd05472376356efbef95acf158dd6a6549ddd9dad9eba06dd` |
| `kexploit/offsets.m` | `b5bccb1d3c11bdfac88e6a6eb971777373e6cd0b80ccf0ecd937848d28353951` (49.641 B) |
| `kexploit/sandbox_escape.m` | `d274d81d5d0f171ed18157b4334df24053dec6bedd85ebb9b1935dbaee880baf` (8.801 B) |
| `kexploit/sandbox_escape.h` | `171739e7bc734a307a0935923006ef6e1766e1074815c8e308818234e7b3c2f0` (205 B) |
| `kexploit/krw.m` | `565a428cb1cb8f1af4fbfbe4fba2ee71dd39568ac292f4f49794f1c14b2005bd` |
| `kexploit/kutils.m` | `d75ffcf30363c04735103a82524ee4b86806ed3b36c3cc85d2608db53060de43` |
| `kexploit/vnode.m` | `469e30cdafa6d703ca1df4e31c14369147db3c993353176a3a3a067a786025f8` |
| `exploit/bad_query.c` | `d119cd7343451d0909236c1f9258dd902323472bd47c9bc36a23aa19d70738a7` (7.196 B) |
| `exploit/bad_query.h` | `3c4bca13792b926d3336b0bf0673c59ffdc9a666bddd6da266575ef0328e1bc9` (286 B) |
| `exploit/mcm_bridge.m` | `cd969890e82b1e75c920a7611d888accd9a2c4b42fd4b587147509d938b1252f` (12.935 B) |
| `exploit/mcm_bridge.h` | `1ecc334319183f57113f989699a8c4da309ae0cc8380dc2fcdd6186cf3c2477d` (701 B) |

Referências de código principais (estado 1.0.4 revisado):

- `kexploit/kexploit_opa334.m`: 48-68 `kexploit_abort`; 74-90
  `kexploit_run_guarded`; 451-472 / 635-649 / 708-802 / 862-969 limites;
  1065-1060 base scan; 977-990 fase de exploit; 1020/1068 (clear antes do
  return 0).
- `EXKernelExploit.m`: 192-253 log; 273-299 `EXKernelChainBody`; 519-646
  `runSynchronously`; 575 guard; 588-623 veredito; 673-687 `noteFallback`;
  690-725 diagnóstico.
- `EXSession.m`: 60 timeout 120 s; 1542-1645 `activateKernelAccess…`; 1625-1643
  watchdog.
- `EXInjector.m`: 84-200 helpers `EX_sync*`; 615-640 `needsHotdogCarrier`;
  719-819 `_syncLocateContainerWithError`; 983-... `_syncPrepareAccessWithContainer`;
  rota kernel ~1021-1054; MHA-C2 731-744; `noteFailed` bad_query 1086-1091 e
  1115-1118; fallback kernel→hotd0g 1109-1118.
- `EXDeviceInfo.m`: 373-399 rota; 447-467 compatibilidade.
- `EXBadQuery.m`: 300-399 policy/probe; 411-447 grants/read; 494-584 list/version/
  findGame.
- `EXMHA.h/.m`; `exploit/mcm_bridge.m:289` (guard de bundle).
- `Info.plist`: `CFBundleIdentifier=com.apple.mobile.MobileHouseArrest`,
  1.0.4/5; `entitlements-trollstore.plist` app-id
  `EXTERNAL000.com.apple.mobile.MobileHouseArrest`; App Group
  `group.com.proxyremote.externalios` nos 3 entitlements.
- 1.0.3 (pré-fix): `EXKernelExploit.m:433,440,445,447`; 3106
  `kexploit_opa334.m:40-48,1062`; 3105 `:40-49,1026`.

---

## 12. Anexo — linha do tempo do fechamento (1.0.3, iOS 18.2.1)

1. Usuário toca "Ativar acesso kernel" no banner Acesso necessário (Home) ou
   Conta → alerta de risco → "Ativar" → `EXSession
   activateKernelAccessWithCompletion:` → `EXKernelExploit runWithCompletion:`
   (fila serial background) → `runSynchronously` → `kexploit_opa334()`.
2. `kexploit_opa334()`: `g_inExploitPhase = 1`; `offsets_init()`; pe_v1 (A17
   ou anterior) ou pe_v2 (A18/M4; `sleep(8)`); exploração leva ~10–30 s; em
   sucesso: `krw_sockets_leak_forever()`; `sleep(1)`; **`g_inExploitPhase = 0`**;
   `return 0`.
3. Wrapper: `proc_self()` → lê `rwSocketPcb` etc. via `early_kread64`.
   `sandbox_escape(selfProc)` → ~34 leituras/escritas via `early_kread*`/
   `early_kwrite*`; tenta achar `ucred`/`label`/`sandbox`/`ext_set` e patchear
   `ext_data`/classe `read-write`/encher `ext_set`.
4. Se **qualquer** um desses acessos falhar (endereço candidato inválido →
   `is_kaddr_valid` false → `kexploit_abort(1)`; ou `getsockopt`/`setsockopt`
   != 0 → `FAILURE(0)`/`kexploit_abort(1)`), e como `g_inExploitPhase == 0`,
   `kexploit_abort` faz `fflush` + `sleep(2)` + **`exit(1)`**.
5. O processo é encerrado limpo; a Home aparece; nenhum `.ips`/crash report do
   app; o aparelho não reinicia. Exatamente "fica carregando e depois fecha".
6. 1.0.4: o mesmo ponto agora faz `longjmp(g_guardJmp)` → `-failureCode` →
   `verdict=Failed` → alerta "Não foi possível ativar…" → preparação cai para
   hotd0g; o app permanece aberto; `kernel-debug.log` registra a etapa e o
   código.
