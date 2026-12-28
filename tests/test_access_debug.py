"""Auditoria independente task-36/task-37 (access-debug).

Cobre o hotfix do fechamento do app ao tocar "Ativar acesso kernel" (iOS 18.2.1,
EXTERNAL IOS 1.0.3/build 4) e a auditoria das rotas de acesso:

  * causa raiz por cÃƒÂ³digo: `kexploit_abort()` fora de `g_inExploitPhase` chamava
    `exit(g_failureCode)` (3105/3106); `kexploit_opa334()` zera a fase antes de
    retornar 0 e o wrapper chamava `proc_self()`/`sandbox_escape()` depois, que
    usam `early_kread*`/`early_kwrite*` Ã¢â‚¬â€ qualquer FAILURE() ali encerrava o app
    silenciosamente ("fica carregando e depois fecha");
  * o hotfix: `kexploit_run_guarded()` + `EXKernelChainBody` + `kexploit_abort`
    sem exit + base scan limitado + `kernel-debug.log` (append+fsync);
  * fonte exclusiva 3105 (kexploit/offsets/sandbox_escape + bad_query + MHA-C2):
    hashes byte a byte contra `ThreeOneOSFive` e ausÃƒÂªncia de artefatos 3106
    (MGImageReader, `sandbox_probe_report`, `KRW_*_RETRY_LIMIT`, "3106");
  * rotas: kernel explÃƒÂ­cito/1 tentativa, fallback kernelÃ¢â€ â€™hotd0g (inclusive
    timeout 120 s e `sFallbackForced`), bad_queryÃ¢â€ â€™MHA-C2Ã¢â€ â€™bad_query/POSIX,
    worse_query/hotd0g preservados, sem exit/abort/assert/@throw nos EX*;
  * MHA-C2 (bundle `com.apple.mobile.MobileHouseArrest`) sÃƒÂ³ na rota bad_query,
    nunca no kernel; App Group preservado; riscos documentados no relatÃƒÂ³rio;
  * evidÃƒÂªncia de que o IPA 1.0.3 embarcou o 3106 (se o arquivo ainda existir);
  * regressÃƒÂµes abertas (F-04/F-05/F-06) marcadas `xfail` nÃƒÂ£o-estrito: viram
    XPASS quando o kernel-ios aplicar a correÃƒÂ§ÃƒÂ£o.

Roda com: python -m pytest external-ios/tests/test_access_debug.py -q
"""
from __future__ import annotations

import hashlib
import plistlib
import re
import zipfile
from pathlib import Path

import pytest

APP = Path(__file__).resolve().parents[1]  # external-ios/
ROOT = APP.parent
REPORT = APP / "ACCESS-DEBUG-REPORT.md"

# --- Hashes da fonte 3105 (ThreeOneOSFive/kexploit, exploit, mcm_bridge) -------
# CÃƒÂ³pia byte a byte de:
# C:\...\work\3105-recente\ThreeOneOSFive\{kexploit,exploit}
SHA_3105 = {
    "kexploit/offsets.m": "b5bccb1d3c11bdfac88e6a6eb971777373e6cd0b80ccf0ecd937848d28353951",
    "kexploit/offsets.h": "baab9905ad153122d924dc2fb5a2de2ab64272279ba7ea4431349d2a04ab555b",
    "kexploit/sandbox_escape.m": "d274d81d5d0f171ed18157b4334df24053dec6bedd85ebb9b1935dbaee880baf",
    "kexploit/sandbox_escape.h": "171739e7bc734a307a0935923006ef6e1766e1074815c8e308818234e7b3c2f0",
    "kexploit/krw.m": "565a428cb1cb8f1af4fbfbe4fba2ee71dd39568ac292f4f49794f1c14b2005bd",
    "kexploit/krw.h": "657133666ca03749bd7755ccd56ed59370daf4725a45f3c6c49381cd2a42a438",
    "kexploit/kutils.m": "6a9c9f2123a80d2980b92a8f867dcd4ffdca42b5ff87cb426b4fd718f1b5fd29",
    "kexploit/kutils.h": "030af5e2289601e7699597bb7a6126f0fe6e88efa945645a0ef6215a786835dd",
    "kexploit/vnode.m": "469e30cdafa6d703ca1df4e31c14369147db3c993353176a3a3a067a786025f8",
    "kexploit/vnode.h": "2ba7b28860f8e5eca5be44991cf934dece7ec1c4ca57c7d35fb0dfccd5a75d88",
    "kexploit/xpaci.h": "f19f5367ac838818312951073ee576ac7f2861ed236851aaecf3ba769494e4f1",
    "kexploit/machine_info.h": "00116d925a305e6bcfb15864bddb688f019ec78ea70727647ce3eec6b56d841a",
    "exploit/bad_query.c": "d119cd7343451d0909236c1f9258dd902323472bd47c9bc36a23aa19d70738a7",
    "exploit/bad_query.h": "3c4bca13792b926d3336b0bf0673c59ffdc9a666bddd6da266575ef0328e1bc9",
    "exploit/mcm_bridge.m": "cd969890e82b1e75c920a7611d888accd9a2c4b42fd4b587147509d938b1252f",
    "exploit/mcm_bridge.h": "1ecc334319183f57113f989699a8c4da309ae0cc8380dc2fcdd6186cf3c2477d",
}

# 3105 original (38926 B) -> 38886 B: only the task-36 hotfix was added.
SHA_3105_OPA334_ORIGINAL = "1dfcd625a1a0b2f8b28ebb94e50f990ad6cc8cd928ee08e7dfc92e90b94e68cb"
# Final patched files (1.0.5: task-36 guard/no-exit + task-37 stdout capture, abort-site, proc_self trace, hash additions).
# Atualize aqui se o kernel-ios alterar o patch (o diff deve continuar restrito ao hotfix).
SHA_OPA334_PATCHED = "0bbe2228e2ec92a64e9a1883ad3ee60535bb399e2239df89ae3b078803366917"
SHA_OPA334_H_PATCHED = "25826c51a51219ea7f18bd338c9fd71a90c21e5b941c070f22f57ef2a58ff7af"

KEXPLOIT_FILES = {
    "EXKernelPolicy.h", "kexploit_opa334.h", "kexploit_opa334.m", "krw.h", "krw.m",
    "kutils.h", "kutils.m", "machine_info.h", "NOTICE.md", "offsets.h", "offsets.m",
    "PORT-NOTES.md", "sandbox_escape.h", "sandbox_escape.m", "vnode.h", "vnode.m",
    "xpaci.h",
}


def _read(name: str) -> str:
    return (APP / name).read_text(encoding="utf-8", errors="replace")


def _sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def _clean(name: str) -> str:
    return _strip_comments(_read(name))


def _function_body(source: str, signature_regex: str) -> str:
    """Extrai o corpo `{...}` da primeira funÃƒÂ§ÃƒÂ£o cuja assinatura casa."""
    m = re.search(signature_regex, source, re.S)
    assert m, f"assinatura nÃƒÂ£o encontrada: {signature_regex}"
    start = source.find("{", m.start())
    assert start != -1, f"sem '{{' apÃƒÂ³s assinatura: {signature_regex}"
    depth = 0
    for i in range(start, len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[start : i + 1]
    raise AssertionError(f"corpo nÃƒÂ£o fechou: {signature_regex}")


# ---------------------------------------------------------------------------
# 1) Fonte exclusiva 3105 (kernel + bad_query + MHA-C2)
# ---------------------------------------------------------------------------
def test_fontes_3105_byte_a_byte_sem_artefatos_3106():
    for rel, expected in SHA_3105.items():
        path = APP / rel
        assert path.exists(), f"fonte 3105 ausente: {rel}"
        assert _sha(path) == expected, f"{rel} nÃƒÂ£o ÃƒÂ© a cÃƒÂ³pia byte a byte do 3105 ThreeOneOSFive"

    kdir = APP / "kexploit"
    names = {p.name for p in kdir.iterdir() if p.is_file()}
    assert names == KEXPLOIT_FILES, f"arquivos inesperados em kexploit/: {sorted(names ^ KEXPLOIT_FILES)}"
    assert not (kdir / "MGImageReader.m").exists()
    assert not (kdir / "MGImageReader.h").exists()

    # O kexploit_opa334.m atual = 3105 original + SOMENTE o hotfix documentado.
    opa = APP / "kexploit" / "kexploit_opa334.m"
    assert _sha(opa) == SHA_OPA334_PATCHED, (
        "kexploit_opa334.m mudou: revise que o diff vs 3105 original (sha %s) "
        "continua restrito ao hotfix e atualize SHA_OPA334_PATCHED" % SHA_3105_OPA334_ORIGINAL
    )
    assert _sha(APP / "kexploit" / "kexploit_opa334.h") == SHA_OPA334_H_PATCHED

    # Nenhum artefato da linha 3106 no cÃƒÂ³digo do exploit. Os limites de retry
    # (KRW_*_RETRY_LIMIT / FAIL_*) sÃƒÂ£o o hotfix declarado da task-36 dentro do
    # arquivo 3105 (o relatÃƒÂ³rio/PORT-NOTES registram que nÃƒÂ£o sÃƒÂ£o cÃƒÂ³pia do 3106).
    for rel in ["kexploit/kexploit_opa334.m", "kexploit/kexploit_opa334.h", "kexploit/offsets.m",
                "kexploit/sandbox_escape.m", "kexploit/sandbox_escape.h"]:
        code = _clean(rel)
        for tok in ["MGImageReader", "sandbox_probe_report", "3106"]:
            assert tok not in code, f"token 3106 '{tok}' em {rel}"
    code = _clean("kexploit/kexploit_opa334.m")
    for tok in ["KRW_OUTER_RETRY_LIMIT", "KRW_CORRUPT_RETRY_LIMIT", "KRW_RACE_ROUND_LIMIT",
                "FAIL_OOB_RETRY_EXHAUSTED", "FAIL_OOB_CORRUPT_EXHAUSTED",
                "FAIL_RACE_ROUND_EXHAUSTED"]:
        assert tok in code, f"limite de retry ausente: {tok}"


def test_3106_nao_e_fonte_e_3105_e_a_atribuicao():
    # O relatÃƒÂ³rio registra a origem 3105 e o que o 3106 mudou (usado sÃƒÂ³ p/ comparaÃƒÂ§ÃƒÂ£o).
    assert REPORT.exists(), "ACCESS-DEBUG-REPORT.md ausente"
    report = REPORT.read_text(encoding="utf-8", errors="replace")
    for token in ["3105-recente", "ThreeOneOSFive", "1dfcd625a1a0", "0x8badf00d"]:
        assert token in report, f"relatÃƒÂ³rio nÃƒÂ£o registra {token}"
    # bad_query continua byte a byte 3105; MHA-C2 tambÃƒÂ©m.
    assert SHA_3105["exploit/bad_query.c"] in report
    assert SHA_3105["exploit/mcm_bridge.m"] in report


# ---------------------------------------------------------------------------
# 2) Causa raiz do fechamento: exit() fora de g_inExploitPhase
# ---------------------------------------------------------------------------
def test_causa_raiz_exit_fora_da_fase_documentada_com_evidencia():
    """A falha pÃƒÂ³s-exploit (sandbox_escape) chamava kexploit_abort -> exit()."""
    report = REPORT.read_text(encoding="utf-8", errors="replace") if REPORT.exists() else ""
    # evidÃƒÂªncias que o relatÃƒÂ³rio deve citar (linhas do 3105 original e do wrapper 1.0.3)
    for token in ["exit(g_failureCode)", "g_inExploitPhase", "kexploit_abort",
                  "sandbox_escape", "early_kread", "is_kaddr_valid"]:
        assert token in report, f"relatÃƒÂ³rio sem evidÃƒÂªncia '{token}'"

    # No cÃƒÂ³digo atual, a fase continua sendo zerada antes do return 0 (o motivo
    # pelo qual o guard externo ÃƒÂ© necessÃƒÂ¡rio) e o abort pÃƒÂ³s-fase tem que passar
    # pelo guard, nÃƒÂ£o por exit().
    src = _clean("kexploit/kexploit_opa334.m")
    abort = _function_body(src, r"void\s+kexploit_abort\s*\(\s*int\s+code\s*\)")
    assert not re.search(r"(?<!pthread_)exit\s*\(", abort), "kexploit_abort voltou a chamar exit()"
    assert "g_inExploitPhase" in abort and "longjmp(g_failureJmp, 1)" in abort
    assert "g_guardArmed" in abort and "longjmp(g_guardJmp, 1)" in abort
    assert "pthread_exit" in abort  # ÃƒÂºltimo recurso, nunca exit

    k = _function_body(src, r"int\s+kexploit_opa334\s*\(\s*void\s*\)")
    assert "setjmp(g_failureJmp)" in k
    assert re.search(r"g_inExploitPhase\s*=\s*1\s*;", k)
    assert re.search(r"g_inExploitPhase\s*=\s*0\s*;\s*\n\s*return 0\s*;", k), (
        "o caminho de sucesso deve zerar g_inExploitPhase antes de retornar 0 "
        "(ÃƒÂ© o que torna o guard externo necessÃƒÂ¡rio)"
    )


def test_guard_armado_para_toda_cadeia_kexploit_sandbox_probe():
    header = _read("kexploit/kexploit_opa334.h")
    assert "int kexploit_run_guarded(int (*body)(void *ctx), void *ctx);" in header
    assert "int kexploit_last_failure_code(void);" in header

    k = _clean("kexploit/kexploit_opa334.m")
    guard = _function_body(k, r"int\s+kexploit_run_guarded\s*\([^)]*\)")
    assert "g_guardArmed = 1;" in guard
    assert "setjmp(g_guardJmp)" in guard
    assert "return -(int)g_failureCode;" in guard  # cÃƒÂ³digo negativo no abort capturado
    assert "g_guardArmed = 0;" in guard
    assert "exit(" not in guard
    assert "body(ctx)" in guard

    wrapper = _clean("EXKernelExploit.m")
    guard_call = _function_body(wrapper, r"\+\s*\(EXKernelVerdict\)runSynchronously")
    assert "kexploit_run_guarded(EXKernelChainBody, &gEXKernelChainContext)" in guard_call

    chain = _function_body(wrapper, r"static\s+int\s+EXKernelChainBody\s*\(\s*void\s*\*\w+\s*\)")
    order = [chain.find("kexploit_opa334()"), chain.find("proc_self()"),
             chain.find("sandbox_escape("), chain.find("sandbox_access_is_active()")]
    assert all(i >= 0 for i in order), f"etapas ausentes em EXKernelChainBody: {order}"
    assert order == sorted(order), f"ordem da cadeia 3105 mudou: {order}"
    assert "sandbox_probe_report" not in wrapper
    assert "sandbox_probe_report" not in _read("kexploit/sandbox_escape.h")
    assert "sandbox_access_is_active" in _read("kexploit/sandbox_escape.h")


def test_sem_exit_abort_throw_nos_EX_e_guard_nunca_volta_a_active():
    names = ["EXKernelExploit.m", "EXInjector.m", "EXSession.m", "EXDeviceInfo.m",
             "EXBadQuery.m", "EXMHA.m", "EXAPIClient.m", "EXSecurityGuard.m", "EXKeychain.m"]
    # NSException é permitido SOMENTE no @try/@catch do picker do carrier
    # (task-60/upstream #122): captura NSInternalInconsistencyException em vez
    # de crashar. Ainda proibimos @throw e qualquer exit/abort/raise/kill.
    pat = re.compile(r"(?<![A-Za-z0-9_])(exit|_exit|abort|raise|kill|NSAssert|NSCAssert)\s*\(|@throw")
    inj_code = _clean("EXInjector.m")
    assert "@catch (NSException *exception)" in inj_code and "@throw" not in inj_code
    exc_hits = [ln.strip() for ln in inj_code.splitlines() if "NSException" in ln]
    assert exc_hits and all(any(k in ln for k in (
        "pickerFailed", "@catch", "NSException *exception", '@"NSException"',
        "exception.name", "exception.reason")) for ln in exc_hits), (
        f"NSException fora do @try/@catch do picker: {exc_hits[:5]}"
    )
    for name in names:
        code = _clean(name)
        hits = [ln.strip() for ln in code.splitlines() if pat.search(ln)]
        assert not hits, f"chamada que encerra/levanta exceÃƒÂ§ÃƒÂ£o em {name}: {hits[:3]}"

    # O abort pÃƒÂ³s-exploit vira veredito Failed e o wrapper nunca o reclassifica
    # como Active; fallback forÃƒÂ§ado (timeout/nota) tambÃƒÂ©m nÃƒÂ£o volta a Active.
    wrapper = _clean("EXKernelExploit.m")
    assert "guardedResult < 0" in wrapper
    assert "sFallbackForced" in wrapper
    fb = _function_body(wrapper, r"\+\s*\(void\)noteFallbackWithDiagnostic")
    assert "sState == EXKernelStateRunning" in fb and "sFallbackForced = YES" in fb
    rs = _function_body(wrapper, r"\+\s*\(EXKernelVerdict\)runSynchronously")
    assert "if (sFallbackForced)" in rs


def test_base_scan_limitado_e_loops_restantes_documentados():
    src = _clean("kexploit/kexploit_opa334.m")
    assert "baseScanSteps" in src
    assert re.search(r"baseScanSteps\s*>\s*65536", src)
    assert "FAILURE(2)" in src  # aborta via longjmp (nunca exit) ao estourar o limite

    # F-04 aplicado: alÃƒÂ©m do base scan, os loops de corrida/retry deixaram de ser
    # infinitos (limites KRW_*_RETRY_LIMIT, FAILURE -> longjmp na fase de exploit).
    n_while = len(re.findall(r"while\s*\(\s*true\s*\)", src))
    assert n_while == 1, f"deve restar sÃƒÂ³ o while(true) do base scan (limitado); achei {n_while}"
    assert "for (int corruptAttempt = 0; corruptAttempt < KRW_CORRUPT_RETRY_LIMIT" in src
    assert "for (int raceRound = 0; raceRound < KRW_RACE_ROUND_LIMIT" in src
    assert "for (int attempt = 0; attempt < KRW_OUTER_RETRY_LIMIT" in src
    assert "wiredRetries > 64" in src
    report = REPORT.read_text(encoding="utf-8", errors="replace") if REPORT.exists() else ""
    assert "F-04" in report


# ---------------------------------------------------------------------------
# 3) Rotas e fallbacks
# ---------------------------------------------------------------------------
def test_kernel_explicito_uma_tentativa_e_fallback_para_hotd0g():
    session = _clean("EXSession.m")
    act = _function_body(session, r"-\s*\(void\)activateKernelAccessWithCompletion")
    assert "runWithCompletion:" in act
    assert "EXKernelStateFailed" in act
    # ApÃƒÂ³s o tÃƒÂ©rmino do guard: faixa de veredito e fallback.
    wrapper = _clean("EXKernelExploit.m")
    rs = _function_body(wrapper, r"\+\s*\(EXKernelVerdict\)runSynchronously")
    assert "if (sAttempted)" in rs, "deve haver no mÃƒÂ¡ximo 1 tentativa de kernel por launch"
    assert "sAttempted = YES" in rs
    assert "EXKernelVerdictLimited" in rs

    inj = _clean("EXInjector.m")
    carrier = _function_body(inj, r"-\s*\(BOOL\)needsHotdogCarrier")
    assert "EXKernelExploit isSupported" in carrier and "EXKernelStateFailed" in carrier
    assert "EXBadQuery isSupported" in carrier and "EXBadQueryStateFailed" in carrier
    assert "EXKernelStateFailed" in carrier

    # Kernel Failed -> nÃƒÂ£o bloqueia carrier; kernel Active -> probe POSIX antes de usar.
    prepare = _function_body(inj, r"-\s*\(BOOL\)_syncPrepareAccessWithContainer")
    assert "kernelState == EXKernelStateFailed" in prepare
    assert "findGameContainerPath]" in prepare
    assert "noteFallbackWithDiagnostic" in prepare
    # Active sem assetindexer -> fallback uma vez (reentra jÃƒÂ¡ com state Failed).
    idx = prepare.find("_syncLocateTargetInContainer")
    tail = prepare[idx:]
    assert "noteFallbackWithDiagnostic" in tail
    assert "_syncPrepareAccessWithContainer:outContainer target:outTarget format:outFormat error:outError" in tail

    # Timeout de 120 s do kernel forÃƒÂ§a a rota alternativa e encerra `_preparingAccess`.
    assert "EXSessionKernelTimeout = 120.0" in session
    timeout = act[act.find("dispatch_after("):]
    assert "noteFallbackWithDiagnostic" in timeout
    assert "TIMEOUT do activateKernelAccess" in timeout


def test_timeout_kernel_forca_fallback():
    session = _read("EXSession.m")
    assert "EXSessionKernelTimeout = 120.0" in session
    act = _function_body(session, r"-\s*\(void\)activateKernelAccessWithCompletion")
    timeout = act[act.find("dispatch_after("):]
    assert "noteFallbackWithDiagnostic" in timeout
    assert "s->_preparingAccess = NO" in timeout
    assert "prepareAccessWithCompletion" in timeout
    wrapper = _clean("EXKernelExploit.m")
    fb = _function_body(wrapper, r"\+\s*\(void\)noteFallbackWithDiagnostic")
    assert "sState == EXKernelStateRunning" in fb


def test_bad_query_probe_e_fallback_worse_query_hotd0g():
    bq = _clean("EXBadQuery.m")
    probe = _function_body(bq, r"\+\s*\(BOOL\)probe")
    assert "EXBadQueryAppDataRoot" in probe
    assert "noteFailedWithDiagnostic" in probe
    assert "EXBadQueryStateFailed" in bq

    dev = _clean("EXDeviceInfo.m")
    route_start = dev.find('NSString *route = @"unknown";')
    route_end = dev.find("info.route = route;", route_start)
    assert route_start >= 0 and route_end > route_start, "bloco de rota nÃƒÂ£o localizado em EXDeviceInfo"
    route = dev[route_start:route_end]
    # kernel (se suportado e nÃƒÂ£o falhou) vem antes de bad_query, que vem antes
    # de worse_query/hotd0g; failed cai para a lÃƒÂ³gica WQ existente.
    order = [route.find("kernelSupported"), route.find("badQuerySupported"),
             route.find("worseQueryAvailable")]
    assert all(i >= 0 for i in order) and order == sorted(order), order
    assert "EXBadQueryStateFailed" in route
    assert "worse_query" in route and "hotd0g" in route

    # Policy do bad_query: 26.0Ã¢â‚¬â€œ26.6.1 (o header C ÃƒÂ© a fonte da verdade).
    bqp = _read("exploit/EXBadQueryPolicy.h")
    assert "26" in bqp and "6" in bqp
    assert "EXBadQueryPolicy" in bqp


# ---------------------------------------------------------------------------
# 4) DiagnÃƒÂ³stico persistente kernel-debug.log
# ---------------------------------------------------------------------------
def test_diagnostico_persistente_kernel_debug_log():
    w = _clean("EXKernelExploit.m")
    assert 'EXTERNALIOS' in _read("EXKernelExploit.m")
    assert 'kernel-debug.log' in _read("EXKernelExploit.m")
    append = _function_body(w, r"static\s+void\s+EXKernelAppendDebugLine\s*\(")
    assert "O_WRONLY | O_CREAT | O_APPEND" in append
    assert "fsync(fd)" in append
    assert "close(fd)" in append
    assert "createDirectoryAtPath" in append

    body = _function_body(w, r"static\s+int\s+EXKernelChainBody")
    for stage in ["STAGE 1/2", "kexploit_opa334()", "proc_self()", "sandbox_escape(",
                  "sandbox_access_is_active()"]:
        assert stage in body
    # antes E depois: o retorno de cada etapa ÃƒÂ© gravado.
    assert body.count("EXKernelDebugLog") >= 8
    assert "kexploit_opa334() retornou" in body
    assert "sandbox_escape() retornou" in body
    assert "sandbox_access_is_active() = %d" in body

    rs = _function_body(w, r"\+\s*\(EXKernelVerdict\)runSynchronously")
    assert "CPUBundle" not in rs
    assert "CFBundleShortVersionString" in rs and "cpufamily=" in rs
    assert "guard: kexploit_run_guarded() armado" in rs
    assert "verdict=%ld" in rs
    assert "debugLogExcerpt" in w and "diagnosticForCopy" in w
    assert "kernel-debug.log" in _read("EXKernelExploit.h")

    # VisÃƒÂ­vel na Conta (copiar diagnÃƒÂ³stico) e no Files app.
    account = _read("EXAccountViewController.m")
    assert "diagnosticForCopy" in account
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    assert info.get("UIFileSharingEnabled") is True
    assert info.get("LSSupportsOpeningDocumentsInPlace") is True

    # Sem segredos no log: nada de token/key/senha nos literais do diagnÃƒÂ³stico.
    diag_area = _read("EXKernelExploit.m")
    for secret in ["X-EX-SIG", "enc_key", "mac_key", "password", "senha"]:
        assert secret not in diag_area


# ---------------------------------------------------------------------------
# 5) MHA-C2 (bad_query, iOS 26.0Ã¢â‚¬â€œ26.6.1) Ã¢â‚¬â€ e independÃƒÂªncia do kernel
# ---------------------------------------------------------------------------
def test_mha_c2_bundle_entitlements_e_guard():
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    assert info["CFBundleIdentifier"] == "com.apple.mobile.MobileHouseArrest", (
        "mcm_bridge.m exige bundle com.apple.mobile.MobileHouseArrest para MHA-C2"
    )
    ver = tuple(int(x) for x in info["CFBundleShortVersionString"].split("."))
    assert ver >= (1, 0, 4) and int(info["CFBundleVersion"]) >= 5

    ts = plistlib.loads((APP / "entitlements-trollstore.plist").read_bytes())
    assert ts["application-identifier"] == "EXTERNAL000.com.apple.mobile.MobileHouseArrest"
    for name in ["entitlements.plist", "entitlements-trollstore.plist", "entitlements-hotd0g.plist"]:
        ent = plistlib.loads((APP / name).read_bytes())
        assert "group.com.proxyremote.externalios" in ent.get("com.apple.security.application-groups", []), (
            f"{name} perdeu o App Group (worse_query/EXTERNALIOS)"
        )

    mcm = _read("exploit/mcm_bridge.m")
    assert 'com.apple.mobile.MobileHouseArrest' in mcm
    assert "MCMActivateContainerPath" in mcm
    assert "MCMActivateContainerPath(2, EXMHAGameBundleID, NO" in _clean("EXMHA.m")
    assert 'EXMHAGameBundleID = @"com.dts.freefireth"' in _read("EXMHA.m")
    assert "MCMBridgeAvailable" in _read("EXMHA.m")
    assert "EXMHA_SIMULATOR" in _read("EXMHA.m")  # simulador: isSupported=NO/resolve=nil
    assert "isApplicationContainerPath" in _read("EXMHA.m")
    assert "EXMHA isActive" in _read("EXInjector.m")
    # O kernel nunca usa MHA-C2.
    assert "EXMHA" not in _read("EXKernelExploit.m")
    assert "EXMHA" not in _read("EXKernelExploit.h")
    # task-40: MHA-C2 passou a ser fallback do probe bad_query quando o root
    # grant retorna -4 (não é mais proibido em EXBadQuery.m; continua fora do kernel).
    assert '#import "EXMHA.h"' in _read("EXBadQuery.m")
    bq_probe = _function_body(_clean("EXBadQuery.m"), r"\+\s*\(BOOL\)probe\b")
    assert "[EXMHA resolveGameContainerPath]" in bq_probe


def test_mha_c2_so_rota_bad_query_com_fallback_e_kernel_intacto():
    inj = _clean("EXInjector.m")
    locate = _function_body(inj, r"-\s*\(nullable NSString \*\)_syncLocateContainerWithError")
    kpos = locate.find("if ([EXKernelExploit isActive])")
    bqpos = locate.find("else if ([EXBadQuery isActive])")
    mhapos = locate.find("EXMHA resolveGameContainerPath")
    assert 0 <= kpos < bqpos < mhapos, "MHA-C2 nÃƒÂ£o pode ser consultado no ramo kernel"
    # MHA primeiro; se falhar, cai em bad_query+POSIX/metadata.
    after_mha = locate[mhapos:]
    assert "EXBadQuery findGameContainerPath" in after_mha
    assert "MHA-C2 nao resolveu" in locate
    # Os helpers de I/O testam kernel antes de bad_query/EXMHA.
    for fn in ["EX_syncStatPath", "EX_syncListDir", "EX_syncReadPath", "EX_syncWritePath"]:
        body = _function_body(inj, fn + r"\s*\(")
        k = body.find("EXKernelExploit isActive")
        b = body.find("EXBadQuery isActive")
        m = body.find("EXMHA isActive")
        assert 0 <= k < b and (m == -1 or b < m), f"{fn}: ordem kernelÃ¢â€ â€™bad_queryÃ¢â€ â€™MHA violada"

    # README/relatÃƒÂ³rio registram os requisitos e riscos do bundle MHA.
    assert "MHA-C2" in REPORT.read_text(encoding="utf-8", errors="replace")


# ---------------------------------------------------------------------------
# 6) RegressÃƒÂµes abertas (xfail nÃƒÂ£o-estrito): XPASS quando o kernel-ios corrigir
# ---------------------------------------------------------------------------
def test_f05_selfproc_zero_tem_diagnostico_proprio():
    wrapper = _clean("EXKernelExploit.m")
    chain = _function_body(wrapper, r"static\s+int\s+EXKernelChainBody\s*\(\s*void\s*\*\w+\s*\)")
    assert re.search(r"selfProc\s*==\s*0\)\s*return\s+-1000", chain), (
        "EXKernelChainBody deve retornar -1000 quando proc_self()==0"
    )
    rs = _function_body(wrapper, r"\+\s*\(EXKernelVerdict\)runSynchronously")
    pos_self = rs.find("guardedResult == -1000")
    pos_guard = rs.find("guardedResult < 0")
    assert 0 <= pos_self < pos_guard, "cÃƒÂ³digo -1000 (proc_self=0) deve ser tratado antes do abort genÃƒÂ©rico"
    assert "proc_self() retornou 0" in rs


def test_f06_fallback_mha_leitura_limitada_antes_de_ler():
    inj = _clean("EXInjector.m")
    body = _function_body(inj, r"static\s+NSData\s*\*_Nullable\s+EX_syncReadPath\s*\(")
    if "dataWithContentsOfFile:path" not in body:
        return  # corrigido sem leitura direta
    read_at = body.find("dataWithContentsOfFile:path")
    before = body[:read_at]
    assert ("stat(" in before or "attributesOfItemAtPath" in before or "fileSize" in before), (
        "EX_syncReadPath: MHA fallback carrega o arquivo inteiro primeiro; "
        "maxBytes==0 (chamadas do assetindexer) ignora o teto e pode causar jetsam"
    )
    assert "256U * 1024U * 1024U" in body, "fallback MHA sem teto de 256 MiB quando maxBytes==0"
    write = _function_body(inj, r"static\s+BOOL\s+EX_syncWritePath\s*\(")
    assert "256U * 1024U * 1024U" in write, "fallback MHA de escrita sem teto de 256 MiB"


# ---------------------------------------------------------------------------
# 7) EvidÃƒÂªncia histÃƒÂ³rica: o IPA 1.0.3 embarcou o 3106 (nÃƒÂ£o o 3105)
# ---------------------------------------------------------------------------
def test_ipa_1_0_3_evidencia_3106_e_sem_3105():
    ipa = ROOT / "EXTERNAL-IOS-1.0.3.ipa"
    if not ipa.exists():
        pytest.skip("EXTERNAL-IOS-1.0.3.ipa nÃƒÂ£o estÃƒÂ¡ mais no workspace (substituÃƒdo pelo 1.0.4)")
    try:
        with zipfile.ZipFile(ipa) as z:
            entries = z.namelist()
            app_dir = next(n for n in entries if n.endswith(".app/Info.plist"))
            info = plistlib.loads(z.read(app_dir))
            if info.get("CFBundleShortVersionString") != "1.0.3":
                pytest.skip("o arquivo EXTERNAL-IOS-1.0.3.ipa aponta para outra versÃƒÂ£o")
            assert info.get("CFBundleVersion") == "4"
            exe = app_dir[: -len("Info.plist")] + "ExternalIOS"
            data = z.read(exe)
    except (StopIteration, KeyError):
        pytest.skip("IPA 1.0.3 em formato inesperado")

    # Marcadores 3106 presentes no binÃƒÂ¡rio 1.0.3 (kexploit 3106 + probe prÃƒÂ³pria).
    assert b"sandbox_probe_report" in data
    assert b"OOB read race failed" in data
    assert b"icmp6filter corruption" in data
    assert b"3106" in data
    # Marcador 3105 ausente: a fonte do kernel embarcada era o 3106.
    assert b"3105" not in data

    report = REPORT.read_text(encoding="utf-8", errors="replace")
    assert "sandbox_probe_report" in report and "OOB read race failed" in report


def test_relatorio_access_debug_completo():
    assert REPORT.exists(), "ACCESS-DEBUG-REPORT.md nÃƒÂ£o foi entregue"
    text = REPORT.read_text(encoding="utf-8", errors="replace")
    assert len(text) > 8000, "relatÃƒÂ³rio curto demais para a auditoria pedida"
    for token in ["F-01", "F-02", "F-03", "F-04", "F-05", "F-06", "F-07",
                  "MHA-C2", "worse_query", "hotd0g", "bad_query", "kernel-debug.log",
                  "Ajustes", "panic", "0x8badf00d", "kexploit_run_guarded",
                  "sandbox_probe_report", "com.apple.mobile.MobileHouseArrest"]:
        assert token in text, f"relatÃƒÂ³rio sem a seÃƒÂ§ÃƒÂ£o/termo obrigatÃƒÂ³rio: {token}"
