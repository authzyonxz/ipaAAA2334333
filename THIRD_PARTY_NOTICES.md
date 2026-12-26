# EXTERNAL IOS — Avisos de terceiros e atribuição (GPL-3.0) — 1.0.12

Este app é um fork do **WQ Files 0.9.75** (GPL-3.0-or-later) e incorpora, na
versão **1.2.2 (build 18)**. O kernel, o bad_query e o MHA-C2 usam
**exclusivamente código do 3105 / 3105-recente**; as correções da rota
**worse_query** para iOS 26.7+/27 foram portadas do **3106 3.2.8** (GPL-3.0):

| Componente | Origem | Licença | Onde |
| --- | --- | --- | --- |
| **kernel exploit (kexploit / offsets / sandbox_escape)** | **3105 / 3105-recente** (`ThreeOneOSFive/kexploit/`, GPL-3.0) | GPL-3.0 | `kexploit/**`, `EXKernelExploit.{h,m}` |
| **bad_query** | **3105 / 3105-recente** (`ThreeOneOSFive/exploit/bad_query.{c,h}`) | GPL-3.0 | `exploit/bad_query.{c,h}`, `EXBadQuery.{h,m}` |
| **MHA-C2 / MobileHouseArrest-PoC (`mcm_bridge`)** | **3105 / 3105-recente** (`ThreeOneOSFive/exploit/mcm_bridge.{h,m}`) | GPL-3.0 | `exploit/mcm_bridge.{h,m}`, `EXMHA.{h,m}` |
| **worse_query** | Taj C (forcequitOS), GPL-3.0-or-later | GPL-3.0-or-later | WQ Files (`WQAccess.m`, upstream) |
| **correções worse_query iOS 26.7+/27** (flags/lstat/índice CM/diagnóstico) | **3106 3.2.8** (GPL-3.0; `worse_query.m`, `ContainerStore.swift`) | GPL-3.0 | `WQAccessGrantPolicy.h`, `EXContainerDiscoveryPolicy.h`, `WQAccess.m`/`EXInjector.m` (task-43) |
| **hotd0g** | Simon Münch (lostfnm), GPL-3.0-or-later | GPL-3.0-or-later | WQ Files (`WQHotdog.m`, upstream) |
| **WQ Files** | Christoph Kolbicz (kolbicz), GPL-3.0-or-later | GPL-3.0-or-later | base do fork (`WQ*.m`, `main.m`) |

> **Atribuição correta:** **tudo é 3105 / 3105-recente** — kernel, offsets,
> sandbox_escape, bad_query e MHA-C2/mcm_bridge. A cópia anterior (usada na 1.0.3) foi **substituída integralmente** em
> 1.0.6 e não é usada como fonte. Hashes e caminhos: [`exploit/PROVENANCE.md`](exploit/PROVENANCE.md),
> [`kexploit/PORT-NOTES.md`](kexploit/PORT-NOTES.md),
> [`kexploit/NOTICE.md`](kexploit/NOTICE.md).

## Créditos dos projetos de origem (3105)

- **3105** — autor **YangJiii**, **GPL-3.0**. Dono de todo o exploit portado
  (kernel, offsets, sandbox escape, bad_query e MHA-C2/mcm_bridge).
- **Dopamine** — opa334 e contribuidores. Exploração de kernel iOS 17/18.
- **DarkSword / darksword-kexploit-fun** — linhagem do `kexploit_opa334`.
- **FilzaSlop** — 0xjohnnydev e contribuidores; **CrazyMind90** — base do
  `sandbox_escape`; **MobileHouseArrest-PoC (MHA-C2)** — 0xjohnnydev /
  linhagem FilzaSlop, incluído no 3105.
- **Regitela** — bloqueio A10 + iOS 17 e detecção de jailbreak (referência).
- **worse_query** — Taj C (forcequitOS), GPL-3.0-or-later.
- **WQManager** — hseons (GPL-3.0), **AltGallery** — bebound,
  **WCMigrate/XChatTransfer** — yangokok886, **YumEdit** — H4CNPE,
  **Erosion-CN** — Kianuni, **Pocket Poster / Nugget** — LeminLimez,
  **GestaltX** — huamidev: referência citada no WQ Files; não fazem parte do exploit portado.

O aviso de copyright do 3105 está preservado em
[`kexploit/NOTICE.md`](kexploit/NOTICE.md); o `LICENSE` (GPL-3.0) está em
[`LICENSE`](LICENSE).

## O que o EXTERNAL IOS adiciona

- `EXKernelExploit.{h,m}`, `exploit/EXBadQueryPolicy.h`,
  `kexploit/EXKernelPolicy.h`: gate de versão/CPU/build, estado, uma tentativa
  por abertura, helpers POSIX com limites, log persistente
  `kernel-debug.log`, guard de abort (`kexploit_run_guarded`, patch em
  `kexploit_opa334.{h,m}`) — não é exploit novo.
- `EXBadQuery.{h,m}`, `EXMHA.{h,m}`: bridges Objective-C para `bad_query` e
  para o `mcm_bridge`/MHA-C2 do 3105 (descoberta/ativação na rota bad_query).
- Integração em `EXInjector`/`EXSession`/`EXDeviceInfo`, UI Home/Conta e
  build/testes — GPL-3.0-or-later, como o resto do fork.

## Modificações

- `kexploit/kexploit_opa334.{h,m}`: **modificados** pela task-36 (guard
  `kexploit_run_guarded`/`kexploit_last_failure_code`, remoção do `exit()`,
  limite de 65.536 páginas no scan do kernel base). Ver
  [`kexploit/PORT-NOTES.md`](kexploit/PORT-NOTES.md).
- `exploit/bad_query.{c,h}` e `exploit/mcm_bridge.{h,m}`: **não alterados**
  (cópia byte a byte do 3105; hashes em `exploit/PROVENANCE.md`).
- Demais arquivos de `kexploit/`: cópia byte a byte do 3105.

## Bundle ID / MHA-C2 (1.0.12)

O MHA-C2 exige `CFBundleIdentifier = com.apple.mobile.MobileHouseArrest`
(`mcm_bridge.m:289`); o IPA principal passou a usar esse bundle e o `.tipa`
usa `EXTERNAL000.com.apple.mobile.MobileHouseArrest`. O App Group
`group.com.proxyremote.externalios` continua nos entitlements. O MHA-C2 é
usado **somente na rota bad_query (iOS 26.0–26.6.1)**; o kernel
(17.0–18.7.1) não depende dele. Riscos (App Group/worse_query em 26.7+,
hotd0g/Siri e reset de `device.id`) estão em
[`EXTERNAL-README.md`](EXTERNAL-README.md) §5.5.

## Matriz de rotas (1.0.12)

| iOS | Rota |
| --- | --- |
| 17.0–17.7.x (exceto A10 no 17) e 18.0–18.7.1 | `kernel` (3105; POSIX/metadata; explícita 1×/abertura) |
| 26.0–26.6.1 | `bad_query` + MHA-C2 (3105; automática) |
| 26.7–27.2 e 27.3 beta 1 (`24C5037i`) | `worse_query` (WQ Files; sem regressão) |
| 15/16, 18.7.2+, 27.3 beta 2+ | `hotd0g` (com carrier em 18/27) |

Fallback: kernel falhou → `hotd0g`; bad_query falhou → `worse_query` (se
disponível) ou `hotd0g`. Nenhuma falha de rota fecha o app.

## Gester (MIT) — 6º candidato de flags do worse_query (1.0.12)

- `WQAccessGrantPolicy.h` inclui `0x0000008100000000` como 6º candidato de
  flags da query class-7 (`part` 3, `partDomain` vazio): valor documentado
  pelo **Gester** (<https://github.com/sasobhabha/Gester>, licença MIT,
  `docs/EXPLOIT.md` §1, alvo iOS 27.0.1–27.2; "bit 32 = include path, bit 39
  = sandbox extension type 3"). Apenas a constante foi usada; nenhum código do
  Gester foi copiado. O Gester é MIT; o restante deste projeto continua
  GPL-3.0-or-later.
- A mesma documentação pública do Gester confirmou que um App Group dinâmico
  (qualquer `com.apple.security.application-groups` que resolva
  `containerURLForSecurityApplicationGroupIdentifier:`) é suficiente para a
  técnica class-7 e que o swap de `Library/Caches` + part 3 é o caminho
  primário no 27.2 — usado só como referência de diagnóstico.
