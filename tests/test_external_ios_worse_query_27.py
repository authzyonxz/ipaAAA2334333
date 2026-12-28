"""task-43 — worse_query no iOS 26.7–27.2 / 27.3 beta 1: “não achou o container”.

Relato: 1.0.8/9 funcionou no iOS 26 (bad_query), mas em iOS 27 o worse_query
não acha o container do Free Fire mesmo com App Group OK. Causas encontradas
(3106 3.2.6/3.2.8 + nossa descoberta):

  1. `wq_grant_unchecked` tratava `lstat` como portão: em builds 27.x
     endurecidas o `stat()` de um path sem token é recusado (EPERM) e o query
     nunca rodava (3106 3.2.6 tornou o lstat não-fatal).
  2. Só 2 flags de query eram tentadas; 3106 3.2.8 percorre 5 candidatos
     (0x8000000000, 0x0800000000, 0x4000000000, 0x1000000000, 0) e aprende a
     preferência por build.
  3. Nenhuma fonte de descoberta sobrava no iOS 27: o app declina o full scan
     (`wq_set_full_scan_ui(EXWQFullScanDecline)`), então `wq_find_ls_store`
     nunca acha o store LS; a LS API é recusada (-54); o grant no parent
     `Data/Application` é negado. O índice path↔identifier do ContainerManager
     (que já existia só para labels) resolve `com.dts.freefireth` → path direto,
     como o 3106 (`worse_query_identifier_paths` / `path_identifiers`).
  4. Falha de worse_query não tinha diagnóstico (App Group/build/patched/índice).

Os testes abaixo executam a matriz C (clang-repl) e conferem o contrato
estático do código que a usa. Rode com:
    python -m pytest external-ios/tests/test_external_ios_worse_query_27.py -q
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

APP = Path(__file__).resolve().parents[1]  # external-ios/


def _read(name: str) -> str:
    return (APP / name).read_text(encoding="utf-8", errors="replace")


def _strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def _function_body(source: str, signature_regex: str) -> str:
    # Skip forward declarations (the name followed by ");"): only a match whose
    # next token is "{" starts a definition.
    for m in re.finditer(signature_regex, source, re.S):
        start = source.find("{", m.end())
        semi = source.find(";", m.end())
        if start == -1:
            continue
        if semi != -1 and semi < start:
            continue
        depth = 0
        for i in range(start, len(source)):
            if source[i] == "{":
                depth += 1
            elif source[i] == "}":
                depth -= 1
                if depth == 0:
                    return source[start : i + 1]
    raise AssertionError(f"corpo não encontrado: {signature_regex}")


def _clang_repl():
    for cand in (
        os.environ.get("CLANG_REPL"),
        shutil.which("clang-repl"),
        r"C:\Program Files\LLVM\bin\clang-repl.exe",
        "/opt/homebrew/opt/llvm/bin/clang-repl",
        "/usr/local/opt/llvm/bin/clang-repl",
    ):
        if cand and Path(cand).exists():
            return cand
    return None


def _run_repl(lines: list[str]) -> str:
    repl = _clang_repl()
    if repl is None:
        pytest.skip("clang-repl indisponível neste host (a matriz C roda no CI/macOS)")
    proc = subprocess.run([repl], input="\n".join(lines) + "\n", capture_output=True, text=True, timeout=120)
    out = (proc.stdout or "") + "\n" + (proc.stderr or "")
    assert proc.returncode == 0, f"clang-repl rc={proc.returncode}: {out[-1500:]}"
    return out


# ---------------------------------------------------------------------------
# 1) Matriz C EXECUTADA — flags (5 candidatos, defaults 26/27, preferência)
#    e plano de grant (lstat NÃO é portão para worse_query)
# ---------------------------------------------------------------------------
def test_policy_c_grant_flags_e_lstat_nao_fatal_matriz():
    header = APP / "WQAccessGrantPolicy.h"
    assert header.is_file(), "WQAccessGrantPolicy.h ausente (política C task-43)"
    text = header.read_text(encoding="utf-8", errors="replace")
    text_code = _strip_comments(text)
    assert "Foundation" not in text_code and "#import" not in text_code, "policy C não pode depender de Foundation"
    for needle in (
        "WQ_GRANT_FLAG_CANDIDATE_COUNT 6",
        "0x0000008000000000ULL", "0x0000000800000000ULL",
        "0x0000004000000000ULL", "0x0000001000000000ULL", "0x0000000000000000ULL",
        "0x0000008100000000ULL", "Gester",
        "wq_grant_plan", "wq_grant_default_flag_index", "wq_grant_start_flag_index",
        "wq_grant_flag_index_at", "wq_grant_token_needs_stat_after_query",
        "WQGrantRouteWorseQueryOnly",
    ):
        assert needle in text, f"WQAccessGrantPolicy.h sem {needle!r}"
    # fica na raiz, não em exploit/ (fontes 3105 intactos)
    assert not (APP / "exploit" / "WQAccessGrantPolicy.h").exists()

    lines = [
        f'#include "{header.as_posix()}"',
        "int bad = 0;",
        # One line on purpose: clang-repl waits/runs badly on a multi-line lambda.
        "int plan_of(int worse,int hd,int route,int have,int err,int which){ "
        "WQGrantContext c; c.worse_available=worse; c.hotdog_supported=hd; "
        "c.route=route; c.have_stat=have; c.stat_refused=err; "
        "WQGrantPlan p=wq_grant_plan(c); "
        "return which==0?p.try_hotdog_first:which==1?p.try_worse_query:p.try_hotdog_after; }",
    ]
    # tabela dos 6 candidatos: os 5 do 3106 3.2.8 + 0x8100000000 (Gester 27.2)
    expected_flags = [
        0x0000008000000000, 0x0000000800000000, 0x0000004000000000,
        0x0000001000000000, 0x0000000000000000, 0x0000008100000000,
    ]
    lines.append("if (WQ_GRANT_FLAG_CANDIDATE_COUNT != 6) bad++;")
    for i, value in enumerate(expected_flags):
        lines.append(f"if (WQGrantFlagCandidates[{i}] != {value}ULL) bad++;")
    # default por major: 27+ standard (0), 26.x alternative (1)
    for major, idx in ((27, 0), (28, 0), (30, 0), (26, 1), (25, 1), (17, 1)):
        lines.append(f"if (wq_grant_default_flag_index({major}) != {idx}) bad++;")
    # preferência aprendida válida vence; inválida cai no default
    for learned, major, idx in ((2, 27, 2), (4, 26, 4), (-1, 27, 0), (-1, 26, 1),
                                (5, 27, 5), (6, 27, 0), (99, 26, 1), (-7, 27, 0)):
        lines.append(f"if (wq_grant_start_flag_index({learned}, {major}) != {idx}) bad++;")
    # caminhada circular start..start+5 (todos os 6 candidatos, inclusive 0x8100000000)
    walks = {
        0: [0, 1, 2, 3, 4, 5], 1: [1, 2, 3, 4, 5, 0], 3: [3, 4, 5, 0, 1, 2],
        4: [4, 5, 0, 1, 2, 3], 5: [5, 0, 1, 2, 3, 4],
    }
    for start, order in walks.items():
        for off, want in enumerate(order):
            lines.append(f"if (wq_grant_flag_index_at({start}, {off}) != {want}) bad++;")
    # pós-token: quem não tinha stat precisa provar com stat
    lines.append("if (wq_grant_token_needs_stat_after_query(0) != 1) bad++;")
    lines.append("if (wq_grant_token_needs_stat_after_query(1) != 0) bad++;")
    lines.append("if (wq_grant_should_try_worse_query(1) != 1) bad++;")
    lines.append("if (wq_grant_should_try_worse_query(0) != 0) bad++;")

    # (worse, hotdog, route, have_stat, stat_refused) -> (try_hotdog_first, try_worse_query, try_hotdog_after)
    # stat_refused=1 when lstat failed with EPERM/EACCES; 0 for a missing path.
    REFUSED, MISSING = 1, 0
    cases = [
        # stat ok: comportamento antigo, agora com plano explícito
        (1, 1, 0, 1, 0, (0, 1, 1)),      # auto: query, hotd0g depois
        (1, 1, 1, 1, 0, (1, 1, 0)),      # prefer hotd0g: hotd0g antes
        (1, 1, 2, 1, 0, (0, 1, 0)),      # worse_query only
        (0, 1, 0, 1, 0, (1, 0, 0)),      # only hotd0g disponível
        (1, 0, 0, 1, 0, (0, 1, 0)),      # sem hotd0g
        # lstat recusado + worse_query disponível => QUERY MESMO ASSIM (3106 3.2.6)
        (1, 1, 0, 0, REFUSED, (0, 1, 1)),
        (1, 1, 0, 0, REFUSED, (0, 1, 1)),
        (1, 1, 2, 0, REFUSED, (0, 1, 0)),  # only: query, nunca hotd0g
        (1, 1, 1, 0, REFUSED, (1, 1, 0)),  # prefer hotd0g: hotd0g antes, query depois
        (1, 0, 0, 0, REFUSED, (0, 1, 0)),  # sem hotd0g ainda tenta query
        # path inexistente (stat_refused=0) + worse_query: tenta query, sem hotd0g
        (1, 1, 0, 0, MISSING, (0, 1, 0)),
        (1, 1, 2, 0, MISSING, (0, 1, 0)),
        # rota só hotd0g (worse_query indisponível): comportamento antigo
        (0, 1, 0, 0, REFUSED, (0, 0, 1)),
        (0, 1, 0, 0, MISSING, (0, 0, 0)),
        (0, 0, 0, 0, REFUSED, (0, 0, 0)),
        (0, 1, 0, 1, 0, (1, 0, 0)),
    ]
    for worse, hd, route, have, err, want in cases:
        for which in range(3):
            lines.append(
                f"if (plan_of({worse}, {hd}, {route}, {have}, {err}, {which}) != {want[which]}) bad++;"
            )
    lines.append("bad")
    out = _run_repl(lines)
    assert re.search(r"\(int\)\s*0\b", out), f"matriz C de flags/lstat falhou; saída:\n{out[-2000:]}"


# ---------------------------------------------------------------------------
# 2) WQAccess.m usa a política, os 6 candidatos e a preferência persistida
# ---------------------------------------------------------------------------
def test_wqaccess_usa_policy_5_flags_e_preferencia():
    wq = _read("WQAccess.m")
    code = _strip_comments(wq)
    assert '#import "WQAccessGrantPolicy.h"' in wq
    # a tabela C é a fonte única das flags; não sobrou o ternário de 2 flags
    assert "WQGrantFlagCandidates[flagIndex]" in code, "wq_query_token_ex deve usar WQGrantFlagCandidates[flagIndex]"
    assert "altFlags ? 0x0000000800000000ULL : 0x0000008000000000ULL" not in code
    assert "preferAlt" not in code, "preferência antiga em memória (2 flags) deve sumir"
    assert "wq.preferredQueryFlags.v%ld.%@" in code, "chave de preferência por major+build (NSUserDefaults)"
    for fn in ("wq_preferred_flag_index", "wq_save_preferred_flag_index", "wq_clear_preferred_flag_index"):
        assert re.search(rf"static (?:int|void) {fn}\b", code), f"helper {fn} ausente"

    grant = _strip_comments(_function_body(wq, r"static BOOL wq_grant_unchecked\(NSString \*path\)"))
    for needle in (
        "WQGrantContext ctx", "wq_grant_plan(ctx)",
        "wq_grant_start_flag_index(learned", "wq_grant_flag_index_at(startIndex, offset)",
        "WQ_GRANT_FLAG_CANDIDATE_COUNT", "wq_query(key, index)",
        "wq_save_preferred_flag_index(hitIndex)", "wq_clear_preferred_flag_index()",
        "wq_grant_token_opens(key, haveStat)",
    ):
        assert needle in grant, f"wq_grant_unchecked sem {needle!r}"
    # candidato que emite token mas não abre: libera, -8 e SEGUE para o próximo
    assert re.search(r"wq_release_handle\(candidate\);\s*handle = -8;\s*continue;", grant)
    # só erros de infraestrutura param a caminhada; -6/-7/-8 seguem
    # -5 também pode ser "sem resultado para esta flag": NÃO pode parar o walk
    assert "candidate == -1 || candidate == -2 || candidate == -3" in grant
    assert "candidate == -4 || candidate == -9" in grant
    assert "candidate != -6 && candidate != -7 && candidate != -8" not in grant
    # auto-repair -5 continua (throttle 60 s) e re-tenta o MESMO candidato
    assert "candidate == -5 && !repairedThisCall" in grant
    assert "candidate = wq_query(key, index);" in grant


# ---------------------------------------------------------------------------
# 3) lstat não é portão do worse_query (3106 3.2.6)
# ---------------------------------------------------------------------------
def test_lstat_nao_e_portao_do_worse_query():
    wq = _read("WQAccess.m")
    grant = _strip_comments(_function_body(wq, r"static BOOL wq_grant_unchecked\(NSString \*path\)"))
    assert "BOOL haveStat = lstat(key.fileSystemRepresentation, &st) == 0;" in grant
    assert "int statError = haveStat ? 0 : errno;" in grant
    assert "BOOL statRefused = !haveStat && (statError == EPERM || statError == EACCES);" in grant
    # o early-return antigo (só hotd0g quando lstat falhava) sumiu
    old_gate = re.compile(
        r"if \(lstat\(key\.fileSystemRepresentation, &st\) != 0\) \{.*?return handle >= 0;",
        re.S,
    )
    assert not old_gate.search(grant), "portão rígido de lstat ainda está no wq_grant_unchecked"
    assert "if (!haveStat && !plan.try_hotdog_first && !plan.try_worse_query && !plan.try_hotdog_after)" in grant
    assert "seguindo para o worse_query" in grant
    assert re.search(r"if \(!haveStat && plan\.try_worse_query\)\s*\{", grant), "lstat falho com query planejado deve só logar e seguir"

    tok = _strip_comments(_function_body(wq, r"static BOOL wq_grant_token_opens\(NSString \*path, BOOL hadStat\)"))
    assert "wq_grant_token_needs_stat_after_query(hadStat ? 1 : 0)" in tok
    assert "lstat(path.fileSystemRepresentation, &st) != 0) return NO;" in tok
    assert "return wq_grant_opens(path);" in tok
    # o open sozinho continua aceitando EACCES (root-only) — só EPERM é negação
    opens = _strip_comments(_function_body(wq, r"static BOOL wq_grant_opens\(NSString \*path\)"))
    assert "return errno != EPERM;" in opens

    # ENOENT não vai para hotd0g; EPERM/EACCES ainda podem (fallback preservado)
    pol = _read("WQAccessGrantPolicy.h")
    assert "int refused = !ctx.have_stat && ctx.stat_refused;" in pol
    assert "plan.try_hotdog_after = hotdog && refused;" in pol


# ---------------------------------------------------------------------------
# 4) Índice path↔identifier do ContainerManager (iOS 27.2 identity) exposto
# ---------------------------------------------------------------------------
def test_mapa_container_manager_27_2_publico_e_invalidado():
    h = _read("WQAccess.h")
    for decl in (
        "NSDictionary<NSString *, NSString *> *wq_container_identifier_map(void);",
        "NSArray<NSString *> *wq_container_paths_for_identifier(NSString *identifier);",
        "BOOL wq_container_path_has_identifier(NSString *path, NSString *identifier);",
        "NSInteger wq_container_index_cached_count(void);",
        "NSString *wq_worse_query_diagnostic(void);",
    ):
        assert decl in h, f"WQAccess.h sem declaração pública: {decl}"

    wq = _read("WQAccess.m")
    code = _strip_comments(wq)
    # classes e limite do 3106 (worse_query.m:1003-1077)
    assert "const uint64_t classes[] = { 0, 2, 5, 7, 8, 10, 11, 13 };" in code
    assert "accepted < 4096" in code
    assert "container_result_get_identifier" in code, "fallback de símbolo do 3106"
    assert "#define WQ_CONTAINER_INDEX_TTL 60.0" in code
    # mapa reverso de fato construído e consultado (case-insensitive de fallback)
    assert "gCMPathsByIdentifier" in code and "reverse[v]" in code
    assert "caseInsensitiveCompare:identifier" in code
    build = code[code.index("static void wq_container_index_rebuild_locked"):]
    assert "gCMIdentifierByPath = [map copy];" in build
    assert "gCMPathsByIdentifier = [reverseCopy copy];" in build
    # o lookup de labels usa o MESMO índice (não mais um cache paralelo)
    lookup = _strip_comments(_function_body(wq, r"static NSString \*wq_container_identifier_lookup\(NSString \*key, WQLabelIdentity state, NSArray<NSNumber \*> \*current\)"))
    assert "wq_container_index_ensure_locked()" in lookup
    assert "gCMIdentifierByPath[key]" in lookup
    assert "wq_label_identity_matches(gCMIdentities, key, state, current)" in lookup
    # wq_container_label continua alcançando o mapa (passa por wq_container_identifier_lookup)
    label = _strip_comments(_function_body(wq, r"NSString \*wq_container_label\(NSString \*dir\)"))
    assert "wq_container_identifier_lookup(WQCanonicalVarPath(dir), state, identity)" in label
    # API reversa e identity-bound
    paths_fn = _strip_comments(_function_body(wq, r"NSArray<NSString \*> \*wq_container_paths_for_identifier\(NSString \*identifier\)"))
    assert "wq_container_index_ensure_locked()" in paths_fn
    assert "gCMPathsByIdentifier[identifier]" in paths_fn and "return paths ?: @[];" in paths_fn
    has_fn = _strip_comments(_function_body(wq, r"BOOL wq_container_path_has_identifier\(NSString \*path, NSString \*identifier\)"))
    assert "wq_label_identity(key, &identity)" in has_fn and "wq_container_identifier_lookup" in has_fn
    # invalidação: geração (refresh) + reset manual
    inv = _strip_comments(_function_body(wq, r"static void wq_label_caches_invalidate\(void\)"))
    assert "atomic_fetch_add(&gWQLabelGeneration, 1);" in inv
    reset = _strip_comments(_function_body(wq, r"BOOL wq_reset_access_cache\(NSString \*\*errorText\)"))
    assert "wq_label_caches_invalidate();" in reset, "reset do cache precisa invalidar o índice CM"
    enum_inv = _strip_comments(_function_body(wq, r"void wq_enumerate_invalidate\(void\)"))
    assert "wq_label_caches_invalidate();" in enum_inv
    ensure = _strip_comments(_function_body(wq, r"static void wq_container_index_ensure_locked\(void\)"))
    assert "generation != gCMIndexGeneration" in ensure and "WQ_CONTAINER_INDEX_TTL" in ensure


# ---------------------------------------------------------------------------
# 5) EXInjector resolve pelo índice ANTES de LS/listagem; identidade e falha
# ---------------------------------------------------------------------------
def test_exinjector_usa_indice_antes_de_ls_e_listagem():
    inj = _read("EXInjector.m")
    code = _strip_comments(inj)
    assert '#import "EXContainerDiscoveryPolicy.h"' in inj
    loc = _strip_comments(_function_body(inj, r"- \(nullable NSString \*\)_syncLocateContainerWithError:\(NSError \*_Nullable \*_Nullable\)outError"))
    i_index = loc.find("wq_container_paths_for_identifier(EXGameBundleID)")
    i_ls = loc.find("wq_ls_container_paths(")
    i_list = loc.find("EX_syncListDir(EXAppDataContainerParent")
    assert i_index != -1, "EXInjector não consulta o índice do ContainerManager"
    assert i_ls != -1 and i_list != -1
    assert i_index < i_ls < i_list, "ordem deve ser índice CM → LaunchServices → listagem"
    # só consulta quando as rotas diretas não acharam, e aceita só app container
    before = loc[:i_index]
    assert "if (matches.count == 0)" in before[-800:]
    assert "EXIsApplicationContainerPath(path)" in loc[i_index:]
    assert "indice do ContainerManager" in loc
    assert "indice=%lu" in loc, "log final deve incluir candidatos do índice"
    assert "resolvido pelo indice do ContainerManager" in loc
    # helper de filtro usa a policy C executada
    helper = _strip_comments(_function_body(inj, r"static BOOL EXIsApplicationContainerPath\(NSString \*path\)"))
    assert "ex_is_application_container_path(path.UTF8String)" in helper
    # EXPathIsGameContainer identifica pelo índice antes do label legado
    ident = _strip_comments(_function_body(inj, r"static BOOL EXPathIsGameContainer\(NSString \*path\)"))
    assert "wq_container_path_has_identifier(path, EXGameBundleID)" in ident
    assert ident.find("wq_container_path_has_identifier") < ident.find("wq_container_label(path)")
    # diagnóstico anexado quando worse_query está em jogo
    diag = _strip_comments(_function_body(inj, r"- \(NSString \*\)_failureDiagnostic"))
    assert "wq_worse_query_diagnostic()" in diag
    assert "operatingSystemVersion.majorVersion >= 26" in diag, "diagnóstico deve aparecer também em 27.3 beta 2+ (patched)"
    # log final inclui o diagnóstico da rota
    assert "wq_worse_query_diagnostic" in code


# ---------------------------------------------------------------------------
# 6) Diagnóstico visível: EXDeviceInfo + Conta/"Copiar diagnóstico"
# ---------------------------------------------------------------------------
def test_diagnostico_worse_query_na_conta_e_copiar_diagnostico():
    hdr = _read("EXDeviceInfo.h")
    assert "NSString *worseQueryDiagnosticText;" in hdr
    dev = _read("EXDeviceInfo.m")
    getter = _strip_comments(_function_body(dev, r"- \(NSString \*\)worseQueryDiagnosticText"))
    assert "return wq_worse_query_diagnostic();" in getter
    acct = _read("EXAccountViewController.m")
    assert acct.count("worseQueryDiagnosticText") >= 2, "footer + Copiar diagnóstico devem mostrar o diagnóstico"
    copy = _strip_comments(_function_body(acct, r"- \(void\)ex_copyDiagnosticTapped"))
    assert "worseQueryDiagnosticText" in copy
    # o diagnóstico contém os campos que distinguem as hipóteses
    wq = _read("WQAccess.m")
    diag = _strip_comments(_function_body(wq, r"NSString \*wq_worse_query_diagnostic\(void\)"))
    for token in (
        "supported_os=", "patched=", "available=", "App Group=", "rota=", "flags=", "CM_index=",
        "wq_worse_query_supported_os()", "WQWorseQueryPatchedBuild(build)",
        "wq_worse_query_available()", "wq_app_group()", "wq_container_index_cached_count()",
    ):
        assert token in diag, f"wq_worse_query_diagnostic sem {token!r}"


# ---------------------------------------------------------------------------
# 7) Matriz C EXECUTADA — filtro de path do índice e ordem das fontes
# ---------------------------------------------------------------------------
def test_policy_c_path_do_indice_e_ordem_das_fontes():
    header = APP / "EXContainerDiscoveryPolicy.h"
    assert header.is_file(), "EXContainerDiscoveryPolicy.h ausente"
    text = header.read_text(encoding="utf-8", errors="replace")
    text_code = _strip_comments(text)
    assert "Foundation" not in text_code and "#import" not in text_code
    for needle in (
        "ex_is_application_container_path", "EXDiscoverySourceIndex",
        "EXDiscoverySourceLaunchServices", "EXDiscoverySourceAppDataList",
        "ex_discovery_source_order",
    ):
        assert needle in text, f"EXContainerDiscoveryPolicy.h sem {needle!r}"
    assert not (APP / "exploit" / "EXContainerDiscoveryPolicy.h").exists()

    uid = "12345678-1234-1234-1234-123456789ABC"
    valid = [
        f"/private/var/mobile/Containers/Data/Application/{uid}",
        f"/var/mobile/Containers/Data/Application/{uid}",
        "/private/var/mobile/Containers/Data/Application/ABCDEF12",
    ]
    invalid = [
        "",
        f"/private/var/mobile/Containers/Data/Application/{uid}/Documents",
        f"/private/var/mobile/Containers/Data/Application/{uid}/",
        "/private/var/mobile/Containers/Data/Application/",
        "/private/var/mobile/Containers/Data/Application/..",
        "/private/var/mobile/Containers/Data/Application/short",
        "/private/var/mobile/Containers/Data/Application",  # parent: não é container
        f"/private/var/mobile/Containers/Data/PluginKitPlugin/{uid}",
        f"/private/var/mobile/Containers/Shared/AppGroup/{uid}",
        f"/private/var/containers/Bundle/Application/{uid}",
        f"/var/mobile/Containers/Data/ApplicationX/{uid}",
        f"/private/var/mobile/Containers/Data/Application/{uid}/../evil",
    ]
    lines = [f'#include "{header.as_posix()}"', "int bad = 0;"]
    for p in valid:
        lines.append(f'if (ex_is_application_container_path("{p}") != 1) bad++;')
    for p in invalid:
        lines.append(f'if (ex_is_application_container_path("{p}") != 0) bad++;')
    # ordem das fontes: índice primeiro; LS; listagem; nenhuma
    lines += [
        "if (ex_discovery_source_order(1, 5, 100) != EXDiscoverySourceIndex) bad++;",
        "if (ex_discovery_source_order(2, 0, 0) != EXDiscoverySourceIndex) bad++;",
        "if (ex_discovery_source_order(0, 5, 100) != EXDiscoverySourceLaunchServices) bad++;",
        "if (ex_discovery_source_order(0, 0, 100) != EXDiscoverySourceAppDataList) bad++;",
        "if (ex_discovery_source_order(0, 0, 0) != EXDiscoverySourceNone) bad++;",
        "bad",
    ]
    out = _run_repl(lines)
    assert re.search(r"\(int\)\s*0\b", out), f"matriz C de path/ordem falhou; saída:\n{out[-2000:]}"


# ---------------------------------------------------------------------------
# 8) Simulação da descoberta: mapa do CM resolve com LS=vazio e root negado
# ---------------------------------------------------------------------------
def test_descoberta_simulada_indice_sem_ls_nem_grant_do_root():
    """Modelo em Python do fluxo de _syncLocateContainerWithError no iOS 27.

    Fontes (na ordem do código): índice CM → LaunchServices → listagem do
    parent. Só candidatos com forma de app container são aceitos; o primeiro
    candidato que o grant+listagem abre vence. No iOS 27 do usuário: LS store
    nunca achado, listagem do parent negada; só o índice pode produzir o
    candidato — era exatamente o que faltava.
    """
    game = "com.dts.freefireth"
    game_path = "/private/var/mobile/Containers/Data/Application/11111111-2222-3333-4444-555555555555"
    other_path = "/private/var/mobile/Containers/Data/Application/AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
    bad_hit = "/private/var/containers/Bundle/Application/99999999-2222-3333-4444-555555555555"
    canonical_re = re.compile(
        r"^/(?:private/)?var/mobile/Containers/Data/Application/([^/]{8,128})$"
    )

    def is_app_container(path: str) -> bool:
        return bool(canonical_re.match(path))

    def discover(cm_paths_by_bundle, ls_paths, list_names, listable, cm_map):
        matches: list[str] = []
        # 1) índice CM (wq_container_paths_for_identifier(EXGameBundleID))
        for path in cm_paths_by_bundle.get(game, []):
            if is_app_container(path) and path not in matches:
                matches.append(path)
        # 2) LaunchServices: só roda se matches vazio; identifica via índice/LS
        if not matches:
            for path in ls_paths:
                if path in cm_map and cm_map[path].casefold() == game:
                    if is_app_container(path) and path not in matches:
                        matches.append(path)
        # 3) listagem do parent: só se ainda vazio
        if not matches:
            for name in list_names:
                full = "/private/var/mobile/Containers/Data/Application/" + name
                if cm_map.get(full, "").casefold() == game and is_app_container(full):
                    matches.append(full)
        for candidate in matches:
            if candidate in listable:  # EX_syncGrantPath + EX_syncListDir != nil
                return candidate, matches
        return None, matches

    cm_map = {game_path: game, other_path: "com.other.app", bad_hit: game}
    # cenário do usuário: LS vazio (store nunca achado) e listagem do parent negada
    found, candidates = discover({game: [bad_hit, game_path]}, [], [], {game_path}, cm_map)
    assert found == game_path, "o índice CM deve resolver o container do jogo sem LS/scan/root grant"
    assert bad_hit not in candidates, "valor do índice fora de Data/Application/<id> deve ser filtrado"
    # regressão: sem o índice, nada é encontrado (o bug do iOS 27)
    found_bug, candidates_bug = discover({}, [], [], {game_path}, cm_map)
    assert found_bug is None and candidates_bug == []
    # fallback: índice vazio → LS identifica via mapa path→id
    found_ls, _ = discover({}, [game_path, other_path], [], {game_path}, cm_map)
    assert found_ls == game_path
    # fallback: índice e LS vazios → listagem do parent identifica via mapa
    uid = game_path.rsplit("/", 1)[1]
    found_list, _ = discover({}, [], [uid, "outro"], {game_path}, cm_map)
    assert found_list == game_path
    # candidato do índice que não abre não vence; o próximo listável vence
    stale = "/private/var/mobile/Containers/Data/Application/DEADDEAD-0000-0000-0000-000000000000"
    cm_map[stale] = game
    found2, _ = discover({game: [stale, game_path]}, [], [], {game_path}, cm_map)
    assert found2 == game_path
    # e se nenhum abre → NoContainer (não devolve candidato inválido)
    found3, _ = discover({game: [stale]}, [], [], set(), cm_map)
    assert found3 is None


# ---------------------------------------------------------------------------
# 9) task-45 (iOS 27.2.1 / 24B156): MHA-C2 como fonte de descoberta na rota
#    worse_query — CM_index=0 e sem LS store, o MCM/MHA-C2 ainda resolve o
#    container (3106 usa MCMActivateContainerPath(2, bundle, NO) no 27.2.1).
# ---------------------------------------------------------------------------
def test_mha_c2_como_fonte_de_descoberta_na_rota_worse_query():
    inj = _read("EXInjector.m")
    loc = _strip_comments(_function_body(
        inj, r"- \(nullable NSString \*\)_syncLocateContainerWithError:\(NSError \*_Nullable \*_Nullable\)outError"))
    i_index = loc.find("wq_container_paths_for_identifier(EXGameBundleID)")
    assert i_index != -1
    # o primeiro resolveGameContainerPath do arquivo é o do bloco bad_query;
    # o fallback da rota worse_query é o que vem DEPOIS do índice CM.
    i_mha = loc.find("[EXMHA resolveGameContainerPath]", i_index)
    assert i_mha != -1, "MHA-C2 precisa ser tentado também na rota worse_query (após o índice CM)"
    i_ls = loc.find("wq_ls_container_paths(")
    i_list = loc.find("EX_syncListDir(EXAppDataContainerParent")
    assert i_index < i_mha < i_ls < i_list, "ordem: índice CM → MHA-C2 → LaunchServices → listagem"
    block = loc[i_index:i_ls]
    for needle in (
        "if (matches.count == 0 && [EXMHA isSupported])",
        "[EXMHA resolveGameContainerPath]",
        "EXIsApplicationContainerPath(mhaContainer)",
        "[matches addObject:mhaContainer];",
        "container do Free Fire resolvido via MHA-C2 na rota worse_query",
        "MHA-C2 nao resolveu o container na rota worse_query",
    ):
        assert needle in block, f"bloco MHA-C2 da rota worse_query sem {needle!r}"
    # o path vem do MCM por bundle id (com.dts.freefireth), não é um chute;
    # a verificação de listagem do loop final continua valendo.
    assert "EXIsApplicationContainerPath(mhaContainer)" in block
    # o fallback MHA também não pode apagar o caminho de listagem/LS
    assert "if (matches.count == 0)" in block[block.find("wq_container_paths_for_identifier"):]


def test_descoberta_simulada_indice_vazio_mha_resolve():
    """Modelo do fluxo 27.2.1: índice CM=0, LS store ausente, listagem do parent
    negada; MHA-C2 devolve o path do container → encontrado."""
    import re as _re

    game_path = "/private/var/mobile/Containers/Data/Application/AAAAAAAA-1111-2222-3333-444444444444"
    bundle_path = "/private/var/containers/Bundle/Application/BBBBBBBB-1111-2222-3333-444444444444"
    path_ok = _re.compile(r"^/private/var/mobile/Containers/Data/Application/[^/]{8,128}$")

    def discover(index_paths, mha_path, ls_paths, list_paths, listable):
        matches = []
        # 1) índice CM
        for p in index_paths:
            if path_ok.match(p) and p not in matches:
                matches.append(p)
        # 2) MHA-C2 (task-45) — só quando ainda não achou e isSupported
        if not matches and mha_path:
            if path_ok.match(mha_path) and mha_path not in matches:
                matches.append(mha_path)
        # 3) LS; 4) listagem
        if not matches:
            matches.extend(p for p in ls_paths if path_ok.match(p))
        if not matches:
            matches.extend(p for p in list_paths if path_ok.match(p))
        for candidate in matches:
            if candidate in listable:   # EX_syncGrantPath + EX_syncListDir
                return candidate
        return None

    # cenário 27.2.1 (1.0.9): índice=0, MHA não era tentado, LS/list vazios → None
    assert discover([], None, [], [], {game_path}) is None
    # fallback novo: MHA-C2 devolve o container → listável via MHA/worse_query no container
    assert discover([], game_path, [], [], {game_path}) == game_path
    # MHA devolvendo bundle/app-group/lixo não é aceito
    assert discover([], bundle_path, [], [], {bundle_path}) is None
    assert discover([], "/private/var/mobile/Containers/Shared/AppGroup/x", [], [], set()) is None
    # se MHA não abrir o container, ainda cai em LS/listagem (não piora)
    assert discover([], game_path, [], [], set()) is None
    assert discover([], game_path, [game_path], [], {game_path}) == game_path
    # índice CM presente continua vencendo (não regressão do 1.0.9)
    assert discover([game_path], None, [], [], {game_path}) == game_path


# ---------------------------------------------------------------------------
# 10) task-45 (1.0.11): path-only do MHA-C2 (sem tocar mcm_bridge 3105) e
#     diagnóstico `MHA-C2: active=… diag=…` na falha
# ---------------------------------------------------------------------------
def test_mha_c2_path_only_em_exmha_e_diagnostico_na_falha():
    exmha = _read("EXMHA.m")
    code = _strip_comments(exmha)
    resolve = _strip_comments(_function_body(exmha, r"\+ \(nullable NSString \*\)resolveGameContainerPath"))
    # ordem: MCMActivateContainerPath → enumeração class-2 → path-only
    i_act = resolve.find("MCMActivateContainerPath(2, EXMHAGameBundleID")
    i_enum = resolve.find("MCMEnumerateIdentifiersForClass(2")
    i_only = resolve.find("MCMContainerPathForIdentifier(2, EXMHAGameBundleID, NO, &pathOnlyError)")
    assert i_act != -1 and i_enum != -1 and i_only != -1, "path-only do MHA-C2 ausente em EXMHA.resolveGameContainerPath"
    assert i_act < i_enum < i_only, "path-only deve ser o último fallback, após activate e enumeração"
    assert "path-only (MCMContainerPathForIdentifier" in resolve
    assert "if (pathOnly.length && [self isApplicationContainerPath:pathOnly])" in resolve
    assert "path = pathOnly;" in resolve
    assert "path-only, sem token; worse_query/POSIX seguirá" in resolve
    # sMHADiagnostic é setado no caminho path-only (diagnóstico diferencia de activate)
    assert "if ([directDetail hasPrefix:@\"path-only\"])" in resolve
    # a fonte 3105 do exploit/mcm_bridge.m NÃO foi alterada: path-only fica em EXMHA.m
    mcm = _read("exploit/mcm_bridge.m")
    assert "MCMContainerPathForIdentifier(uint64_t cls, NSString *identifier, BOOL group" in mcm  # já existia no 3105
    assert "path-only" not in mcm and "pathOnly" not in mcm, "não alterar exploit/mcm_bridge.m (hash 3105)"
    # o path-only usa o mesmo MCMContainerPathForIdentifier já presente no bridge 3105
    assert "MCMContainerPathForIdentifier" in code

    inj = _read("EXInjector.m")
    diag = _strip_comments(_function_body(inj, r"- \(NSString \*\)_failureDiagnostic"))
    assert "MHA-C2: isSupported=YES attempted=" in diag and "active=" in diag
    assert "[EXMHA isSupported]" in diag and "[EXMHA isActive]" in diag and "[EXMHA lastDiagnostic]" in diag
    assert "diag=" in diag


# ---------------------------------------------------------------------------
# 11) task-45 / 1.0.12: 6º candidato 0x8100000000 (Gester 27.2) +
#     instrumentação (appgroup/CM/last_grant/MHA-C2) + fallback de backup MHA
# ---------------------------------------------------------------------------
def test_instrumentacao_task45_appgroup_cm_grant_e_mha_c2():
    wq = _read("WQAccess.m")
    code = _strip_comments(wq)
    # App Group: entitled/chosen/root/src
    assert 'wq_diag_set(@"appgroup"' in code and "wq_group_root_source" in code
    assert "entitled=%@ chosen=%@ root=%@ src=%@" in code
    assert 'source = @"token";' in code and 'source = @"containermanager";' in code
    assert 'source = @"filemanager";' in code
    # CM trace por classe + retry com flags 0x100000000/part 0 quando vazio
    assert 'wq_diag_set(@"cm"' in code
    assert "api=%d path=%d id=%d flags=%d part=%d" in code
    assert "c%llu:%lu/%lu" in code and "seen++" in code and "accepted++" in code
    assert "retry(flags=0x100000000,part=0):" in code
    assert "setFlags(query, 0x100000000ULL);" in code and "setPart(query, 0);" in code
    # grant: estágio do cache/query, token (result/token/consume/errno), last_grant
    for needle in (
        'wq_diag_set(@"token"', "f%d r=%d t=%d c=%lld e=%d",
        'wq_diag_set(@"query_stage"', "cache-begin-ok", "cache-begin-fail",
        'wq_diag_set(@"last_grant"',
        "haveStat=%d lstatErr=%d flags=[%@] hit=%d handle=%lld root=%@",
        "wq_diag_get(@\"query_stage\")", "wq_diag_get(@\"token\")",
    ):
        assert needle in code, f"instrumentação sem {needle!r}"
    # linha do diagnóstico preserva o prefixo e acrescenta os traces
    diag = _strip_comments(_function_body(wq, r"NSString \*wq_worse_query_diagnostic\(void\)"))
    assert "worse_query: iOS %ld.%ld.%ld (%@) supported_os=%@ patched=%@ available=%@ App Group=%@ rota=%@ flags=%@ CM_index=%@" in diag
    assert '" | appgroup: %@"' in diag and '" | cm: %@"' in diag and '" | last_grant: %@"' in diag
    # 6º candidato creditado
    pol = _read("WQAccessGrantPolicy.h")
    assert "Gester" in pol and "0x0000008100000000ULL" in pol
    assert "WQ_GRANT_FLAG_CANDIDATE_COUNT 6" in pol
    # label do candidato 5
    lbl = _strip_comments(_function_body(wq, r"static NSString \*wq_flag_candidate_label\(int index\)"))
    assert 'index == 5 ? @"0x8100000000"' in lbl

    inj = _read("EXInjector.m")
    diag_i = _strip_comments(_function_body(inj, r"- \(NSString \*\)_failureDiagnostic"))
    assert "MHA-C2: isSupported=YES attempted=%@ active=%@ diag=%@" in diag_i
    assert "MHA-C2: isSupported=NO attempted=NO active=NO" in diag_i
    assert "MHA-C2 ainda não executado." in diag_i
    # fallback opcional do backup completo sob MHA-only (não-fatal)
    copy_fn = _strip_comments(_function_body(
        inj, r"- \(BOOL\)_syncCopyContainerFile:\(NSString \*\)srcPath"))
    assert "[EXMHA isActive]" in copy_fn
    assert "copyItemAtPath:srcPath toPath:dstPath" in copy_fn
    assert "backup do container copiado via MHA-C2 (fallback)" in copy_fn
