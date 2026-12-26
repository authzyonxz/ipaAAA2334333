"""QA task-40 (1.0.8/build 9) — bad_query em iOS 26.0–26.6.1 quando o root
grant retorna -4 (`container_copy_sandbox_token` NULL em
/var/mobile/Containers/Data/Application).

Relato do usuário (1.0.7/8, iOS 26): “Não foi possível localizar o Free Fire …
bad_query falhou no probe (handle -4, create=true, group=NULL). iOS fora de
26.0–26.6.1 ou patch da Apple; usando a rota alternativa.”

Contrato (task-40/lead + ios-core), espelhado no C puro
`external-ios/EXBadQueryProbePolicy.h`:
    root grant >= 0                                    -> Active (root)
    root < 0 + MHA-C2 ([EXMHA resolveGameContainerPath]) -> Active (MHA-C2)
    root < 0 + MHA falhou + bad_query_list N > 0        -> Active (list)
    tudo falha                                          -> Failed (fallback)
NÃO exigir root grant em lugar nenhum. O probe antigo marcava Failed nesse
-4 e pulava MHA-C2/discovery; a falha total agora explica root grant/handle +
MHA-C2 + bad_query_list (sem culpar “iOS fora de 26.0–26.6.1”).
"""
from __future__ import annotations

import hashlib
import os
import plistlib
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
    m = re.search(signature_regex, source, re.S)
    assert m, f"assinatura não encontrada: {signature_regex}"
    start = source.find("{", m.start())
    assert start != -1, f"sem '{{' após assinatura: {signature_regex}"
    depth = 0
    for i in range(start, len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[start : i + 1]
    raise AssertionError(f"corpo não fechou: {signature_regex}")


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


# ---------------------------------------------------------------------------
# 1) Matriz simulada EXECUTADA em C (EXBadQueryProbePolicy.h, sem Foundation)
# ---------------------------------------------------------------------------
def test_policy_c_probe_simulada_root_menos_4_mha_e_bad_query_list():
    header = APP / "EXBadQueryProbePolicy.h"
    assert header.is_file(), "EXBadQueryProbePolicy.h ausente (política C pura do probe task-40)"
    text = header.read_text(encoding="utf-8", errors="replace")
    text_code = _strip_comments(text)
    assert "Foundation" not in text_code and "#import" not in text_code, "policy do probe deve ser C puro (sem Foundation)"
    for needle in (
        "EXBadQueryProbeOutcomeRootGrant", "EXBadQueryProbeOutcomeMHA",
        "EXBadQueryProbeOutcomeList", "EXBadQueryProbeOutcomeFailed",
        "ex_bad_query_probe_outcome", "root_handle", "mha_available", "list_entries",
        "root_handle >= 0", "mha_available", "list_entries > 0",
    ):
        assert needle in text, f"EXBadQueryProbePolicy.h sem {needle!r}"
    assert "Foundation" not in text_code
    # fica na raiz (não em exploit/: preserva os fontes 3105 byte a byte)
    assert not (APP / "exploit" / "EXBadQueryProbePolicy.h").exists()

    repl = _clang_repl()
    if repl is None:
        pytest.skip("clang-repl indisponível neste host (o header C é exercitado no CI/macOS)")
    lines = [f'#include "{header.as_posix()}"', "int bad = 0;"]
    cases = [
        # root >= 0 -> RootGrant (mesmo com MHA/list disponíveis)
        (0, 0, 0, "EXBadQueryProbeOutcomeRootGrant"),
        (1, 0, 0, "EXBadQueryProbeOutcomeRootGrant"),
        (12, 1, 50, "EXBadQueryProbeOutcomeRootGrant"),
        (9223372036854775807, 1, 7, "EXBadQueryProbeOutcomeRootGrant"),
        # root < 0 + MHA OK -> MHA (MHA vence list)
        (-4, 1, 0, "EXBadQueryProbeOutcomeMHA"),
        (-4, 1, 50, "EXBadQueryProbeOutcomeMHA"),
        (-4, 2, 7, "EXBadQueryProbeOutcomeMHA"),  # qualquer não-zero
        (-1, 1, 0, "EXBadQueryProbeOutcomeMHA"),
        (-255, 1, 0, "EXBadQueryProbeOutcomeMHA"),
        (-9223372036854775807, 1, 0, "EXBadQueryProbeOutcomeMHA"),
        # root < 0 + MHA falha + list N > 0 -> List
        (-4, 0, 1, "EXBadQueryProbeOutcomeList"),
        (-4, 0, 42, "EXBadQueryProbeOutcomeList"),
        (-4, 0, 2, "EXBadQueryProbeOutcomeList"),
        (-255, 0, 999, "EXBadQueryProbeOutcomeList"),
        # tudo falha -> Failed (root<0, MHA=0, list <= 0/NULL)
        (-4, 0, 0, "EXBadQueryProbeOutcomeFailed"),
        (-4, 0, -1, "EXBadQueryProbeOutcomeFailed"),
        (-255, 0, 0, "EXBadQueryProbeOutcomeFailed"),
        (-1, 0, 0, "EXBadQueryProbeOutcomeFailed"),
        (-9223372036854775807, 0, 0, "EXBadQueryProbeOutcomeFailed"),
    ]
    for root_handle, mha, entries, expected in cases:
        lines.append(
            f"if (ex_bad_query_probe_outcome({root_handle}, {mha}, {entries}) != {expected}) bad++;"
        )
    lines.append("bad")
    proc = subprocess.run([repl], input="\n".join(lines) + "\n", capture_output=True, text=True, timeout=120)
    out = (proc.stdout or "") + "\n" + (proc.stderr or "")
    assert proc.returncode == 0, f"clang-repl rc={proc.returncode}: {out[-1500:]}"
    assert re.search(r"\(int\)\s*0\b", out), f"matriz do probe falhou no C; saída:\n{out[-2000:]}"


# ---------------------------------------------------------------------------
# 2) probe: root <0 NÃO é fatal; MHA-C2 → bad_query_list → só então Failed
# ---------------------------------------------------------------------------
def test_probe_usa_policy_e_tenta_mha_e_list_antes_de_marcar_falha():
    bq = _read("EXBadQuery.m")
    code = _strip_comments(bq)
    probe = _strip_comments(_function_body(bq, r"\+\s*\(BOOL\)probe\b"))

    # imports/policy C
    assert '#import "EXBadQueryProbePolicy.h"' in bq, "EXBadQuery.m deve usar a política C do probe"
    assert '#import "EXMHA.h"' in bq, "probe precisa consultar EXMHA (MHA-C2) como fallback do root grant"
    assert "ex_bad_query_probe_outcome" in probe, "probe deve usar ex_bad_query_probe_outcome()"
    assert "EXBadQueryProbeOutcomeRootGrant" in probe and "EXBadQueryProbeOutcomeMHA" in probe
    assert "EXBadQueryProbeOutcomeList" in probe
    # chamada com (handle, mha disponível, nº de filhos da list)
    assert re.search(
        r"ex_bad_query_probe_outcome\(\s*handle\s*,\s*mhaPath\.length\s*>\s*0\s*\?\s*1\s*:\s*0\s*,\s*\(long\)listChildren\.count\s*\)",
        probe,
    ), "ex_bad_query_probe_outcome deve receber (handle, MHA disponível, nº de entradas da list)"

    # idempotência preservada
    assert "if (current == EXBadQueryStateActive) return YES;" in probe
    assert "if (current == EXBadQueryStateFailed) return NO;" in probe
    assert "if (![self isSupported]) return NO;" in probe

    # ordem: root grant -> (handle<0) -> MHA -> list -> outcome -> (só então) Failed
    i_root = probe.index("int64_t handle = [self grantPath:EXBadQueryAppDataRoot];")
    i_neg = probe.index("if (handle < 0)")
    i_mha = probe.index("[EXMHA resolveGameContainerPath]")
    i_list = probe.index("EXBadQueryRawListChildren(EXBadQueryAppDataRoot, &listError)")
    i_outcome = probe.index("ex_bad_query_probe_outcome(")
    i_fail = probe.index("noteFailedWithDiagnostic:")
    assert i_root < i_neg < i_mha < i_list < i_outcome < i_fail, (
        "ordem esperada: root grant → if (handle<0) → MHA-C2 → bad_query_list → outcome → noteFailed"
    )
    # list só é tentada se MHA falhar (else do if mhaPath.length)
    assert "if (mhaPath.length)" in probe and "} else {" in probe
    assert probe.index("if (mhaPath.length)") < i_list
    # noteFailed só ocorre UMA vez, depois de tudo; não há Failed precoce
    assert probe.count("noteFailedWithDiagnostic:") == 1
    assert probe.count("sBQState = EXBadQueryStateFailed") == 0, "probe usa noteFailedWithDiagnostic no fim"
    assert "EXBadQueryStateFailed" not in probe[:i_fail].replace("if (current == EXBadQueryStateFailed) return NO;", ""), (
        "probe não pode marcar Failed antes de tentar MHA-C2/bad_query_list"
    )

    # resultados -> Active/YES com diagnóstico correto
    root_sec = probe[i_outcome:]
    assert "if (outcome == EXBadQueryProbeOutcomeRootGrant)" in root_sec
    assert "[self releaseHandle:handle];" in root_sec
    assert "bad_query ativo: grant em %@ confirmado (root grant handle %lld)." in root_sec
    assert "if (outcome == EXBadQueryProbeOutcomeMHA)" in root_sec
    assert "bad_query ativo via MHA-C2 (root grant handle %lld; container %@)." in root_sec
    assert "if (outcome == EXBadQueryProbeOutcomeList)" in root_sec
    assert "bad_query ativo via bad_query_list (root grant handle %lld, %ld entradas)." in root_sec
    assert "EXBadQueryMarkActive" in root_sec
    assert root_sec.count("return YES;") >= 3, "root/MHA/list devem retornar YES"
    assert root_sec.rstrip().endswith("return NO;\n}") or "noteFailedWithDiagnostic:diagnostic];\n    return NO;" in root_sec

    # diagnóstico de falha total: explica root/handle + MHA/list; NÃO culpa o iOS 26
    fail_area = probe[i_fail - 1800:]
    for needle in ("root grant handle %lld", "sem sandbox token", "MHA-C2 não resolveu", "bad_query_list:",
                   "Usando a rota alternativa"):
        assert needle in fail_area, f"diagnóstico de falha total sem {needle!r}"
    assert "fora de 26.0–26.6.1" not in probe and "fora de 26" not in probe, (
        "diagnóstico não pode mais dizer 'iOS fora de 26.0–26.6.1' (o aparelho é 26 suportado)"
    )
    assert "patch da Apple" not in probe

    # logs do probe e helper de estado
    for needle in ("probe: root grant falhou (handle %lld em %@); tentando MHA-C2 e bad_query_list",
                   "probe: MHA-C2 resolveu o container %@",
                   "probe: MHA-C2 nao resolveu (%@); tentando bad_query_list no root",
                   "probe: bad_query_list no root -> %ld entradas"):
        assert needle in probe, f"log do probe ausente: {needle!r}"
    mark = _strip_comments(_function_body(bq, r"static\s+void\s+EXBadQueryMarkActive\(NSString \*diagnostic\)"))
    assert "sBQState = EXBadQueryStateActive;" in mark and "sBQDiagnostic" in mark
    assert 'EXBQLOG(@"probe OK: %@"' in mark


# ---------------------------------------------------------------------------
# 3) recuperação via MHA (tryActivateViaMHAWithReason:) e retry no EXInjector
# ---------------------------------------------------------------------------
def test_try_activate_via_mha_e_retry_no_injector_com_guard():
    bq = _read("EXBadQuery.m")
    hdr = _read("EXBadQuery.h")
    assert "+ (BOOL)tryActivateViaMHAWithReason:(nullable NSString *)reason;" in hdr
    for doc in ("root grant -4", "MHA-C2", "bad_query_list", "EXBadQueryProbePolicy.h"):
        assert doc in hdr, f"EXBadQuery.h sem documentação {doc!r}"
    body = _strip_comments(_function_body(bq, r"\+\s*\(BOOL\)tryActivateViaMHAWithReason:"))
    for needle in ("if (![self isSupported]) return NO;", "if ([self isActive]) return YES;",
                   "[EXMHA resolveGameContainerPath]", "if (!path.length)", "return NO;",
                   "EXBadQueryMarkActive", "bad_query ativo via MHA-C2", "root grant não obtido",
                   "return YES;"):
        assert needle in body, f"tryActivateViaMHAWithReason sem {needle!r}"
    assert body.index("[EXMHA resolveGameContainerPath]") < body.index("EXBadQueryMarkActive"), (
        "não pode marcar Active sem um path real do MHA-C2"
    )

    inj = _strip_comments(_read("EXInjector.m"))
    prep = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(BOOL\)\s*_syncPrepareAccessWithContainer:"))
    assert "tryActivateViaMHAWithReason:" in prep, "EXInjector deve ter o retry seguro via MHA após probe Failed"
    i_probe_block = prep.index("[EXBadQuery isSupported] && [EXBadQuery state] != EXBadQueryStateFailed")
    i_retry = prep.index("tryActivateViaMHAWithReason:")
    i_carrier = prep.index("if (self.needsHotdogCarrier)")
    assert i_probe_block < i_retry < i_carrier, "retry MHA deve ficar depois do bloco bad_query e antes do carrier"
    retry_area = prep[i_retry - 400:i_retry + 500]
    for needle in ("[EXBadQuery isSupported]", "EXBadQueryStateFailed", "[EXMHA isSupported]",
                   "![EXMHA isActive]", "tryActivateViaMHAWithReason:", "bad_query recuperado via MHA-C2"):
        assert needle in retry_area, f"retry MHA sem guarda/condição {needle!r}"
    # guarda ![EXMHA isActive] evita loop na recursão de discovery (MHA já ativo)
    assert "![EXMHA isActive]" in retry_area
    # estado Failed deixa de pular MHA no discovery: após retry Active, o locate usa MHA
    assert "if ([EXBadQuery isSupported] && [EXBadQuery state] != EXBadQueryStateFailed)" in prep
    assert "if ([EXBadQuery isActive])" in prep


# ---------------------------------------------------------------------------
# 4) listDirectory/readFile/findGameContainerPath sem root grant + metadata fallback
# ---------------------------------------------------------------------------
def test_discovery_list_read_e_metadata_funcionam_sem_root_grant():
    bq = _read("EXBadQuery.m")
    code = _strip_comments(bq)
    # root grant específico só existe no probe
    assert code.count("grantPath:EXBadQueryAppDataRoot") == 1, (
        "grant do root só pode ser tentado no probe; discovery não pode exigir root grant"
    )

    raw = _strip_comments(_function_body(bq, r"static\s+NSArray<NSString \*> \*EXBadQueryRawListChildren\("))
    for needle in ("EXBadQueryDynamicMaxInode(grantForm)", "EXBQListRaw(copy, ceiling)", "free(listed)",
                   "componentsSeparatedByString:@\"\\n\"", "hasPrefix:prefix",
                   'rangeOfString:@"/"].location != NSNotFound', "return [children copy];"):
        assert needle in raw, f"EXBadQueryRawListChildren sem {needle!r}"
    for forbidden in ("[self isActive]", "isActive]", "grantPath:", "[self releaseHandle") :
        assert forbidden not in raw, f"bad_query_list fallback não pode exigir {forbidden!r}"

    list_dir = _strip_comments(_function_body(bq, r"\+\s*\(nullable NSArray<NSString \*> \*\)listDirectory:"))
    i_raw = list_dir.index("EXBadQueryRawListChildren(path, &rawError)")
    assert "grantPath:path" in list_dir
    assert i_raw > list_dir.index("grantPath:path"), "listDirectory: grant → POSIX → raw list (fallback) → POSIX direto"
    assert "if (handle < 0 || [EXMHA isActive])" in list_dir, "fallback POSIX direto (MHA) ausente na listagem"
    assert "EXBadQueryListPOSIX(path, &directError)" in list_dir
    # não retorna cedo quando o grant falhou (só valida isActive/caminho antes)
    i_grant = list_dir.index("int64_t handle = [self grantPath:path];")
    assert "return nil;" not in list_dir[i_grant:i_raw], (
        "listDirectory não pode desistir quando o grant do root/path falha"
    )

    read = _strip_comments(_function_body(bq, r"\+\s*\(nullable NSData \*\)readFile:\s*\(NSString \*\)path\s+maxBytes:"))
    assert "int64_t handle = [self grantPath:path];" in read
    assert "if (handle < 0 || [EXMHA isActive])" in read, "readFile deve tentar POSIX direto (MHA) quando o grant falha"
    assert "EXBadQueryReadPOSIX(path, maxBytes, &directError)" in read
    assert "bad_query grant falhou (handle %lld); leitura direta:" in read

    # write/stat/fileExists/fileVersion: fallback direto quando grant falha / MHA ativo
    for sig in (r"\+\s*\(BOOL\)writeFile:", r"\+\s*\(BOOL\)statPath:", r"\+\s*\(BOOL\)fileExists:",
                r"\+\s*\(nullable NSDictionary<NSString \*, NSNumber \*> \*\)fileVersionAtPath:"):
        body = _strip_comments(_function_body(bq, sig))
        assert ("handle < 0 || [EXMHA isActive]" in body) or ("handle < 0" in body and "EXMHA isActive" in body), (
            f"{sig}: sem fallback direto quando grant falha/MHA ativo"
        )

    find = _strip_comments(_function_body(bq, r"\+\s*\(nullable NSString \*\)findGameContainerPath\b"))
    for needle in ("listDirectory:EXBadQueryAppDataRoot error:&listError", "readFile:metadataPath maxBytes:1024U * 1024U",
                   "EXBadQueryReadPOSIX(metadataPath, 1024U * 1024U, NULL)", "MCMMetadataIdentifier",
                   "com.dts.freefireth", "EXBadQueryAppDataRoot", "@\"/private\" stringByAppendingString:container"):
        assert needle in find, f"findGameContainerPath sem fallback {needle!r}"
    assert "grantPath:EXBadQueryAppDataRoot" not in find
    # aceita container mesmo se lstat do diretório for negado (metadata casou)
    assert "dirOK" in find and "metadata de %@ casou; aceitando sem lstat do diretorio" in find
    # metadata: tenta readFile (grant/POSIX/MHA) e depois POSIX direto
    i_r = find.index("readFile:metadataPath")
    i_d = find.index("EXBadQueryReadPOSIX(metadataPath")
    assert i_r < i_d
    assert "if (data.length == 0)" in find[i_r:i_d + 80]

    # EXInjector: MHA primário → find; EXPathIsGameContainer ganha fallback metadata (worse_query/hotd0g)
    inj_raw = _read("EXInjector.m")
    locate = _strip_comments(_function_body(inj_raw, r"-\s*\(nullable NSString \*\)_syncLocateContainerWithError:"))
    assert locate.index("EXMHA resolveGameContainerPath") < locate.index("EXBadQuery findGameContainerPath")
    game = _strip_comments(_function_body(inj_raw, r"static BOOL EXPathIsGameContainer\(NSString \*path\)"))
    for needle in ("EX_syncReadPath(metadataPath, 1024U * 1024U, NULL)", "EXContainerMetadataIsGame",
                   "wq_bundle_id_for_container", "wq_container_label", "directRoute"):
        assert needle in game, f"EXPathIsGameContainer sem {needle!r}"
    # fallback metadata para rotas WQ (worse_query/hotd0g) depois dos helpers WQ
    assert game.index("wq_bundle_id_for_container") < game.index("if (!directRoute && EXContainerMetadataIsGame")
    assert game.index("wq_container_label") < game.index("if (!directRoute && EXContainerMetadataIsGame")


# ---------------------------------------------------------------------------
# 5) falha total: Failed com diagnóstico correto, fallback e Conta
# ---------------------------------------------------------------------------
def test_falha_total_failed_diagnostico_correto_fallback_e_conta():
    bq = _strip_comments(_read("EXBadQuery.m"))
    probe = _strip_comments(_function_body(_read("EXBadQuery.m"), r"\+\s*\(BOOL\)probe\b"))
    fail_sec = probe[probe.index("EXBadQueryProbeOutcomeList"):]
    for needle in (
        "root grant handle %lld em %@ (sem sandbox token)",
        "MHA-C2 não resolveu (%@)",
        "bad_query_list: %@",
        "Usando a rota alternativa",
    ):
        assert needle in fail_sec, f"diagnóstico de falha sem {needle!r}"
    assert "fora de 26.0–26.6.1" not in probe and "patch da Apple" not in probe

    # noteFailedWithDiagnostic continua marcando Failed + diagnóstico para o fallback
    nf = _strip_comments(_function_body(_read("EXBadQuery.m"), r"\+\s*\(void\)noteFailedWithDiagnostic:"))
    assert "sBQState = EXBadQueryStateFailed;" in nf and "sBQDiagnostic" in nf
    # _failureDiagnostic inclui bad_query lastDiagnostic; rota cai para worse_query/hotd0g
    inj = _strip_comments(_read("EXInjector.m"))
    fd = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(NSString \*\)_failureDiagnostic\b"))
    assert "[EXBadQuery isSupported] && [EXBadQuery state] == EXBadQueryStateFailed" in fd
    assert "[EXBadQuery lastDiagnostic]" in fd
    assert "_failureDiagnostic" in inj
    assert "Detalhe: %@" in inj
    dev = _strip_comments(_read("EXDeviceInfo.m"))
    assert "info.badQuerySupported && [EXBadQuery state] != EXBadQueryStateFailed" in dev
    assert 'route = info.worseQueryAvailable ? @"worse_query" : @"hotd0g";' in dev
    assert '"worse_query"' in dev and '"hotd0g"' in dev
    # Conta mostra o diagnóstico do probe/rota bad_query (inclusive root -4 / MHA / list)
    acct = _read("EXAccountViewController.m")
    assert "[EXBadQuery lastDiagnostic]" in acct
    assert 'foot = [foot stringByAppendingFormat:@"\\n\\nbad_query: %@", badQuery];' in acct, (
        "rodapé da Conta deve mostrar o diagnóstico do bad_query (task-40)"
    )
    assert "bad_query: %@\\n" in acct, "Copiar diagnóstico deve incluir o diagnóstico do bad_query"
    # Conta continua sem EXInjector direto
    assert "EXInjector" not in _strip_comments(acct)


# ---------------------------------------------------------------------------
# 6) worse_query 26.7–27.2 / 27.3 beta 1 — auditoria sem regressão
# ---------------------------------------------------------------------------
def test_worse_query_26_7_a_27_2_e_27_3_beta1_sem_regressao():
    policy = _read("exploit/EXBadQueryPolicy.h")
    for needle in ("26", "EX_BAD_QUERY_MAX_MINOR 6", "EX_BAD_QUERY_MAX_PATCH_AT_6 1", "26.0–26.6.1"):
        assert needle in policy, f"EXBadQueryPolicy.h alterada/regredida: sem {needle!r}"
    dev = _strip_comments(_read("EXDeviceInfo.m"))
    route = dev[dev.index('NSString *route = @"unknown";'):dev.index("info.route = route;")]
    order = [route.index("info.kernelSupported"), route.index("info.badQuerySupported"),
             route.index("info.worseQueryAvailable")]
    assert order == sorted(order), "ordem kernel → bad_query → worse_query/hotd0g preservada"
    assert "info.badQuerySupported && [EXBadQuery state] != EXBadQueryStateFailed" in route
    assert "route = info.worseQueryAvailable ? @\"worse_query\" : @\"hotd0g\";" in route
    assert "WQAccessRoutePreferHotdog" in route and "WQAccessRouteWorseQueryOnly" in route
    # disponibilidade: 26.7+ não tem bad_query; worse_query disponível decide rota
    assert "worseQueryAvailable = wq_worse_query_available()" in dev or "wq_worse_query_available()" in dev
    assert "info.badQuerySupported = [EXBadQuery isSupported]" in dev

    inj = _strip_comments(_read("EXInjector.m"))
    need = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(BOOL\)\s*needsHotdogCarrier\b"))
    assert "if (major < 18 || wq_worse_query_available()) return NO;" in need, (
        "worse_query disponível não pode exigir carrier hotd0g"
    )
    miss = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(BOOL\)\s*_hotdogStatusIndicatesMissingCarrier\b"))
    assert "if (wq_worse_query_available()) return NO;" in miss
    locate = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(nullable NSString \*\)_syncLocateContainerWithError:"))
    for needle in ("wq_ls_container_paths(NULL)", "wq_worse_query_available()", "wq_load_display_names()",
                   "EX_syncListDir(EXAppDataContainerParent", "EXPathIsGameContainer(entry)"):
        assert needle in locate, f"discovery worse_query sem {needle!r}"
    prep = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(BOOL\)\s*_syncPrepareAccessWithContainer:"))
    assert "if ([EXBadQuery isSupported] && [EXBadQuery state] != EXBadQueryStateFailed)" in prep
    assert "if (self.needsHotdogCarrier)" in prep
    # rotas automáticas (bad_query/worse_query/hotd0g) — sem alerta de kernel
    sess = _strip_comments(_read("EXSession.m"))
    after = _strip_comments(_function_body(_read("EXSession.m"), r"-\s*\(void\)\s*_afterAuthSuccess\b"))
    assert "_kickAccessPreparation" in after
    kick = _strip_comments(_function_body(_read("EXSession.m"), r"-\s*\(void\)\s*_kickAccessPreparation\b"))
    assert "prepareAccessWithCompletion" in kick
    # carrierRequired continua só para hotd0g
    cr = _strip_comments(_function_body(_read("EXDeviceInfo.m"), r"-\s*\(BOOL\)carrierRequired\b"))
    assert '[self.route isEqualToString:@"hotd0g"]' in cr
    # nenhum gate novo exige root grant ou bloqueia worse_query
    assert "EXBadQueryProbeOutcomeRootGrant" not in _strip_comments(_read("EXSession.m"))
    assert "EXBadQueryStateFailed" not in _strip_comments(_read("EXSession.m"))


# ---------------------------------------------------------------------------
# 7) fontes 3105/MHA intactos, versão e docs
# ---------------------------------------------------------------------------
def test_fontes_3105_mha_intactos_versao_1_0_8_e_docs_root_menos_4():
    # fontes 3105 byte a byte (task-40 NÃO altera exploit/ nem mcm_bridge/kexploit)
    expected = {
        "exploit/bad_query.c": "d119cd7343451d0909236c1f9258dd902323472bd47c9bc36a23aa19d70738a7",
        "exploit/bad_query.h": "3c4bca13792b926d3336b0bf0673c59ffdc9a666bddd6da266575ef0328e1bc9",
        "exploit/mcm_bridge.m": "cd969890e82b1e75c920a7611d888accd9a2c4b42fd4b587147509d938b1252f",
        "exploit/mcm_bridge.h": "1ecc334319183f57113f989699a8c4da309ae0cc8380dc2fcdd6186cf3c2477d",
        "kexploit/kexploit_opa334.m": "0bbe2228e2ec92a64e9a1883ad3ee60535bb399e2239df89ae3b078803366917",
    }
    for rel, sha in expected.items():
        actual = hashlib.sha256((APP / rel).read_bytes()).hexdigest()
        assert actual == sha, f"{rel} mudou (task-40 só pode mexer na orquestração/probe): {actual[:16]}"
    # MHA-C2 não foi alterado para a correção
    assert "MCMActivateContainerPath(2, EXMHAGameBundleID, NO" in _read("EXMHA.m")

    # versão alvo 1.0.8/build 9 (aceita 1.0.7/8 somente enquanto o bump do lead não chega)
    plist = plistlib.loads((APP / "Info.plist").read_bytes())
    ver = (plist["CFBundleShortVersionString"], plist["CFBundleVersion"])
    assert ver in {("1.2.6", "21")}, f"versão inesperada {ver}"
    if ver == ("1.2.6", "21"):
        api = _read("EXAPIClient.m")
        assert 'EXAPIBuild = @"21"' in api and 'EXAPIProtocolVersion = @"2"' in api
    else:
        assert 'EXAPIBuild = @"21"' in _read("EXAPIClient.m")

    # docs: explicam o root grant -4 e os fallbacks (sem culpar o iOS 26 suportado)
    readme = _read("EXTERNAL-README.md")
    build = _read("BUILD-EXTERNAL.md")
    docs = readme + "\n" + build
    for needle in ("root grant", "-4", "bad_query_list", "MHA-C2", "probe", "26.0–26.6.1",
                   "EXBadQueryProbePolicy.h"):
        assert needle.lower() in docs.lower(), f"docs task-40 sem {needle!r}"
    assert "fora de 26.0–26.6.1" not in build or "não" in build[build.index("fora de 26.0–26.6.1") - 80:build.index("fora de 26.0–26.6.1") + 40], (
        "docs não podem manter o diagnóstico antigo que culpava 'fora de 26.0–26.6.1'"
    )
