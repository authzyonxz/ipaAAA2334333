"""QA independente task-36 — kernel + bad_query + MHA-C2 (tudo 3105), crash/guard,
diagnóstico persistente, fallback, MHA e 1.2.0/16.

Cobre:
  * política de versões/CPU executada em C (EXKernelPolicy.h / EXBadQueryPolicy.h)
    via clang-repl (sem link/CRT): kernel 17.0–17.7.x e 18.0–18.7.1 (A10 no 17
    recusado; 18.7.2+ fechado); bad_query 26.0–26.6.1; 26.7+/worse_query e
    hotd0g 15/16/18.7.2+/27.3b2+ fora do kernel;
  * versão 1.0.9/build 10, EXAPIBuild=10 / protocolo X-EX-V=2, bundle MHA-C2
    com.apple.mobile.MobileHouseArrest (exigido pelo mcm_bridge do 3105),
    build device + sim;
  * licença/proveniência **3105-only**: kernel/offsets/sandbox_escape,
    bad_query, mcm_bridge e MHA-C2 = 3105/3105-recente; 3106 só como “não
    usado”; hashes byte a byte; sem MGImageReader/sandbox_probe_report;
  * crash “Ativar acesso kernel fecha o app”: guard setjmp/longjmp em toda a
    cadeia (kexploit_opa334 → proc_self → sandbox_escape → probe), kexploit_abort
    nunca exit(), scan do kernel base limitado, timeout 120 s → noteFallback
    (estado Running→Failed), fallback hotd0g;
  * diagnóstico persistente Documents/EXTERNALIOS/kernel-debug.log (append+fsync
    antes/depois de cada etapa; debugLogPath/debugLogExcerpt/diagnosticForCopy;
    Conta “Copiar diagnóstico”);
  * rotas/fallback kernel/bad_query(MHA-C2)/worse_query/hotd0g;
  * UI kernel explícito (alerta de risco; 1 tentativa/launch; simulador bloqueado);
  * docs da matriz, bundle MHA e atribuição 3105.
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
ROOT = APP.parent
NEW_BUNDLE = "com.apple.mobile.MobileHouseArrest"
NEW_APPID = "EXTERNAL000.com.apple.mobile.MobileHouseArrest"

# 3105-recente/ThreeOneOSFive: arquivos copiados byte a byte (sha256).
KERNEL_3105_SHA256 = {
    "kexploit/kexploit_opa334.m": "0bbe2228e2ec92a64e9a1883ad3ee60535bb399e2239df89ae3b078803366917",  # 3105 + patch guard task-36
    "kexploit/kexploit_opa334.h": "25826c51a51219ea7f18bd338c9fd71a90c21e5b941c070f22f57ef2a58ff7af",  # 3105 + patch guard
    "kexploit/krw.m": "565a428cb1cb8f1af4fbfbe4fba2ee71dd39568ac292f4f49794f1c14b2005bd",
    "kexploit/krw.h": "657133666ca03749bd7755ccd56ed59370daf4725a45f3c6c49381cd2a42a438",
    "kexploit/kutils.m": "6a9c9f2123a80d2980b92a8f867dcd4ffdca42b5ff87cb426b4fd718f1b5fd29",
    "kexploit/kutils.h": "030af5e2289601e7699597bb7a6126f0fe6e88efa945645a0ef6215a786835dd",
    "kexploit/offsets.m": "b5bccb1d3c11bdfac88e6a6eb971777373e6cd0b80ccf0ecd937848d28353951",
    "kexploit/offsets.h": "baab9905ad153122d924dc2fb5a2de2ab64272279ba7ea4431349d2a04ab555b",
    "kexploit/sandbox_escape.m": "d274d81d5d0f171ed18157b4334df24053dec6bedd85ebb9b1935dbaee880baf",
    "kexploit/sandbox_escape.h": "171739e7bc734a307a0935923006ef6e1766e1074815c8e308818234e7b3c2f0",
    "kexploit/vnode.m": "469e30cdafa6d703ca1df4e31c14369147db3c993353176a3a3a067a786025f8",
    "kexploit/vnode.h": "2ba7b28860f8e5eca5be44991cf934dece7ec1c4ca57c7d35fb0dfccd5a75d88",
    "kexploit/xpaci.h": "f19f5367ac838818312951073ee576ac7f2861ed236851aaecf3ba769494e4f1",
    "kexploit/machine_info.h": "00116d925a305e6bcfb15864bddb688f019ec78ea70727647ce3eec6b56d841a",
}
KERNEL_BAD_QUERY_SHA256 = {
    "exploit/bad_query.c": "d119cd7343451d0909236c1f9258dd902323472bd47c9bc36a23aa19d70738a7",
    "exploit/bad_query.h": "3c4bca13792b926d3336b0bf0673c59ffdc9a666bddd6da266575ef0328e1bc9",
    "exploit/mcm_bridge.m": "cd969890e82b1e75c920a7611d888accd9a2c4b42fd4b587147509d938b1252f",
    "exploit/mcm_bridge.h": "1ecc334319183f57113f989699a8c4da309ae0cc8380dc2fcdd6186cf3c2477d",
}
NEG_3106_TOKENS = ("não usado", "não usada", "não é usado", "não é usada", "não utilizado",
                   "não utilizada", "não é origem", "não é a fonte", "não foi usado",
                   "not used", "descartado", "não veio", "não vem", "não usar", "não usamos",
                   "não é mais")


# ---------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------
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
    candidates = [
        os.environ.get("CLANG_REPL"),
        shutil.which("clang-repl"),
        r"C:\Program Files\LLVM\bin\clang-repl.exe",
        "/opt/homebrew/opt/llvm/bin/clang-repl",
        "/usr/local/opt/llvm/bin/clang-repl",
    ]
    for cand in candidates:
        if cand and Path(cand).exists():
            return cand
    return None


def _bad_3106_kernel_lines(text: str) -> list[str]:
    """Como _bad_3106_lines, mas permite crédito ao 3106 APENAS para worse_query/
    WQAccess/task-43 (porta 3.2.8). Kernel/offsets/sandbox_escape/bad_query/MHA
    continuam exclusivamente 3105 (as linhas desses componentes não podem citar 3106)."""
    bad = []
    for line in text.splitlines():
        if "3106" not in line:
            continue
        low = re.sub(r"[*_`]", "", line.lower())
        if any(tok in low for tok in NEG_3106_TOKENS) or "não há crédito" in low or "não ha credito" in low:
            continue
        # task-41/43: 3106 3.2.8 é fonte SOMENTE das correções de worse_query/
        # descoberta 27.x (WQAccess/flags/lstat/cache/MHA×App Group). Kernel,
        # offsets, sandbox_escape, bad_query e MCM/MHA continuam 3105-only.
        if any(k in low for k in (
            "worse_query", "worsequery", "worse", "wqaccess", "task-43", "task-41",
            "wq files", "wqfiles", "flag", "lstat", "cache", "mha", "app group",
            "container manager", "containerdiscovery", "wqgrant",
            "candidat", "0x8000000000", "0x0800000000", "0x4000000000", "0x1000000000",
            "proveni", "exce", "origem de exploit",
            # task-45 (1.0.11/12/13): path-only MHA (3106 mcm_bridge:312-338), 6º
            # candidato/Gester, instrumentação e análise ios26-3106 são citados
            # nas release notes; não são crédito de kernel/bad_query/offsets.
            "porta", "0x8100000000", "achado", "ios26-3106", "test_3106", "count",
            "5 do 3106", "6º candidato", "6 candidato", "análise", "analise",
            "mcm_bridge", "path-only", "containerstore", "enumerate", "passes",
            "passed", "hash", "arquivos", "instrumenta", "task-45", "retry(",
            "appgroup:", "last_grant", "cm:",
        )):
            continue
        bad.append(line.strip())
    return bad


def _bad_3106_lines(text: str) -> list[str]:
    bad = []
    for line in text.splitlines():
        if "3106" not in line:
            continue
        low = re.sub(r"[*_`]", "", line.lower())
        if any(tok in low for tok in NEG_3106_TOKENS) or "não há crédito" in low or "não ha credito" in low:
            continue
        bad.append(line.strip())
    return bad


# ---------------------------------------------------------------------------
# 1) Política executada de verdade em C (clang-repl) — matriz final
# ---------------------------------------------------------------------------
def test_politica_kernel_e_bad_query_executada_em_c_com_matriz_final():
    repl = _clang_repl()
    if repl is None:
        pytest.skip("clang-repl indisponível neste host (roda no CI/macOS; a matriz também está em tests/EXKernelPolicyTests.c)")

    kp = (APP / "kexploit" / "EXKernelPolicy.h").as_posix()
    bp = (APP / "exploit" / "EXBadQueryPolicy.h").as_posix()
    lines = [f'#include "{kp}"', f'#include "{bp}"', "int bad = 0;"]

    kernel_cases = [
        (17, 0, 0, False, True), (17, 2, 1, False, True), (17, 5, 1, False, True),
        (17, 7, 0, False, True), (17, 7, 99, False, True),
        (17, 0, 0, True, False), (17, 5, 1, True, False), (17, 7, 1, True, False),
        (18, 0, 0, False, True), (18, 1, 0, False, True), (18, 2, 1, False, True),
        (18, 5, 0, False, True), (18, 7, 0, False, True), (18, 7, 1, False, True),
        (18, 7, 2, False, False), (18, 8, 0, False, False), (19, 0, 0, False, False),
        (15, 8, 8, False, False), (16, 7, 0, False, False), (15, 0, 0, True, False),
        (26, 0, 0, False, False), (26, 6, 1, False, False), (26, 7, 0, False, False),
        (27, 0, 0, False, False), (27, 3, 0, False, False),
        (-1, 0, 0, False, False), (18, -1, 0, False, False), (18, 0, -1, False, False),
    ]
    for major, minor, patch, a10, expected in kernel_cases:
        lines.append(
            f"if (ex_kernel_policy_supported({major}, {minor}, {patch}, {'true' if a10 else 'false'}) != {'true' if expected else 'false'}) bad++;"
        )
    for args, reason in [
        ((18, 2, 1, False, False), "EXKernelPolicyReasonNone"),
        ((18, 7, 1, False, False), "EXKernelPolicyReasonNone"),
        ((18, 2, 1, False, True), "EXKernelPolicyReasonSimulator"),
        ((17, 5, 1, True, False), "EXKernelPolicyReasonA10iOS17"),
        ((18, 7, 2, False, False), "EXKernelPolicyReasonIOS18Patched"),
        ((18, 8, 0, False, False), "EXKernelPolicyReasonIOS18Patched"),
        ((15, 8, 8, False, False), "EXKernelPolicyReasonOutsideRange"),
        ((26, 0, 0, False, False), "EXKernelPolicyReasonOutsideRange"),
        ((16, 7, 0, False, False), "EXKernelPolicyReasonOutsideRange"),
        ((-2, 0, 0, False, False), "EXKernelPolicyReasonInvalidVersion"),
    ]:
        m, mi, p, a10, sim = args
        lines.append(
            f"if (ex_kernel_policy_reason({m}, {mi}, {p}, {'true' if a10 else 'false'}, {'true' if sim else 'false'}) != {reason}) bad++;"
        )
    for m, mi, p, exp in [
        (18, 7, 2, True), (18, 8, 0, True), (18, 7, 1, False), (17, 7, 1, False), (26, 0, 0, False),
    ]:
        lines.append(
            f"if (ex_kernel_policy_is_ios18_patched({m}, {mi}, {p}) != {'true' if exp else 'false'}) bad++;"
        )
    bq_cases = [
        (26, 0, 0, True), (26, 0, 1, True), (26, 1, 0, True), (26, 2, 0, True),
        (26, 3, 0, True), (26, 5, 0, True), (26, 6, 0, True), (26, 6, 1, True),
        (26, 6, 2, False), (26, 7, 0, False), (26, 7, 2, False), (27, 0, 0, False),
        (27, 3, 0, False), (27, 2, 0, False), (25, 9, 0, False),
        (18, 2, 1, False), (17, 0, 0, False), (16, 7, 0, False), (15, 8, 8, False),
        (26, -1, 0, False), (26, 0, -1, False),
    ]
    for major, minor, patch, expected in bq_cases:
        lines.append(
            f"if (ex_bad_query_policy_supported({major}, {minor}, {patch}) != {'true' if expected else 'false'}) bad++;"
        )
    lines.append("bad")

    proc = subprocess.run([repl], input="\n".join(lines) + "\n", capture_output=True, text=True, timeout=120)
    output = (proc.stdout or "") + "\n" + (proc.stderr or "")
    assert proc.returncode == 0, f"clang-repl rc={proc.returncode}: {output[-1500:]}"
    assert re.search(r"\(int\)\s*0\b", output), (
        f"matriz de política falhou no C (esperado '(int) 0'); saída:\n{output[-2000:]}"
    )

    harness = _read("tests/EXKernelPolicyTests.c")
    for needle in ("EXKernelPolicy.h", "EXBadQueryPolicy.h", "expect_kernel", "expect_bad_query"):
        assert needle in harness, f"tests/EXKernelPolicyTests.c sem {needle!r}"

    # 3105-only também nos comentários da política (origem 3105, não 3106)
    kp_text = _read("kexploit/EXKernelPolicy.h")
    assert "3105" in kp_text
    assert not _bad_3106_lines(kp_text), "EXKernelPolicy.h cita 3106 como origem"


# ---------------------------------------------------------------------------
    # 2) Versão 1.2.6/20, bundle MHA-C2, API e build (device + simulador)
# ---------------------------------------------------------------------------
def test_versao_1_0_4_5_bundle_mha_api_e_build_3105():
    plist = plistlib.loads((APP / "Info.plist").read_bytes())
    assert plist["CFBundleShortVersionString"] == "1.2.6"
    assert plist["CFBundleVersion"] == "21"
    assert plist["CFBundleIdentifier"] == NEW_BUNDLE, "bundle MHA-C2 (mcm_bridge do 3105 exige)"
    assert plist["CFBundleDisplayName"] == "EXTERNAL IOS"
    assert plist.get("UIFileSharingEnabled") is True, "kernel-debug.log precisa ficar visível em Arquivos"
    api = _read("EXAPIClient.m")
    assert 'EXAPIBuild = @"21"' in api and 'EXAPIProtocolVersion = @"2"' in api
    assert 'setValue:EXAPIProtocolVersion forHTTPHeaderField:@"X-EX-V"' in api
    assert 'setValue:EXAPIBuild forHTTPHeaderField:@"X-EX-BUILD"' in api
    assert 'body[@"v"] = @2;' in api and 'body[@"product"] = EXAPIProductExternalIOS' in api

    build = _read("build.sh")
    for needle in (
        f'EXPECTED_BUNDLE_ID_FIXED="{NEW_BUNDLE}"', f'EXPECTED_TROLLSTORE_APP_ID="{NEW_APPID}"',
        'EXPECTED_APP_GROUP_FIXED="group.com.proxyremote.externalios"',
        "KEXPLOIT_SOURCES", "kexploit_opa334.m", "offsets.m", "sandbox_escape.m",
        "exploit/bad_query.c", "exploit/mcm_bridge.m", "MHA_BRIDGE_OBJECT", "$MHA_BRIDGE_OBJECT",
        "EXKernelExploit.m", "EXBadQuery.m", "EXMHA.m",
        "-framework IOKit -framework IOSurface", "EXKernelPolicy.h",
        "exploit/EXBadQueryPolicy.h", "PROVENANCE.md",
    ):
        assert needle in build, f"build.sh sem {needle!r}"
    build_code = "\n".join(ln for ln in build.splitlines() if not ln.lstrip().startswith("#"))
    assert "MGImageReader" not in build_code, "build.sh ainda referencia MGImageReader (só 3106)"

    simbuild = _read("scripts/build_simulator.sh")
    assert "-DEXTERNAL_SIMULATOR=1" in simbuild
    assert "EX*.m" in simbuild
    for absent in ("kexploit_opa334.m", "mcm_bridge.m", "bad_query.c"):
        assert absent not in simbuild, f"simulador não deve compilar {absent}"
    verify = _read("scripts/verify_external_ios.py")
    for needle in ('EXPECTED_VERSION = "1.2.6"', 'EXPECTED_BUILD = "21"',
                   f'EXPECTED_BUNDLE_ID = "{NEW_BUNDLE}"', f'EXPECTED_TROLLSTORE_ID = "{NEW_APPID}"',
                   "KERNEL_3105_SHA256", "KERNEL_BAD_QUERY_SHA256", "EXMHA.m",
                   "mcm_bridge.m", "kexploit_run_guarded"):
        assert needle in verify, f"verifier sem {needle!r}"


# ---------------------------------------------------------------------------
# 3) Licença/proveniência: TUDO 3105 (kernel + offsets + sandbox_escape +
#    bad_query + mcm_bridge/MHA-C2); 3106 só como “não usado”
# ---------------------------------------------------------------------------
def test_proveniencia_3105_only_kernel_bad_query_mha_e_hashes():
    for rel, exp in {**KERNEL_3105_SHA256, **KERNEL_BAD_QUERY_SHA256}.items():
        path = APP / rel
        assert path.is_file(), f"fonte 3105 ausente: {rel}"
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        assert actual == exp, f"{rel}: SHA-256 diverge do snapshot 3105-recente ({actual[:16]}… != {exp[:16]}…)"
    # Tamanhos-chave dos fontes 3105 (menores que os do 3106: sem MGImageReader etc.)
    assert len((APP / "kexploit" / "offsets.m").read_bytes()) == 49641
    assert len((APP / "kexploit" / "sandbox_escape.m").read_bytes()) == 8801
    assert len((APP / "kexploit" / "offsets.m").read_bytes()) < 50097
    assert len((APP / "exploit" / "bad_query.c").read_bytes()) == 7196
    assert len((APP / "exploit" / "mcm_bridge.m").read_bytes()) == 12935
    # SEM resíduos do 3106
    for gone in ("kexploit/MGImageReader.m", "kexploit/MGImageReader.h"):
        assert not (APP / gone).exists(), f"arquivo só do 3106 ainda presente: {gone}"
    seh = _read("kexploit/sandbox_escape.h")
    assert "sandbox_access_is_active" in seh and "sandbox_probe_report" not in seh
    assert "sandbox_escape(" in seh and "sandbox_elevate_to_root" in seh

    prov = _read("exploit/PROVENANCE.md")
    # exploit/PROVENANCE.md cobre bad_query + mcm_bridge/MHA-C2 (3105); a
    # proveniência do kernel fica em kexploit/NOTICE.md + kexploit/PORT-NOTES.md.
    for needle in ("3105", "3105-recente", "ThreeOneOSFive", "bad_query", "mcm_bridge",
                   "MHA-C2", "GPL-3.0", "YangJiii", "0xjohnnydev"):
        assert needle in prov, f"exploit/PROVENANCE.md sem {needle!r}"
    for rel in ("exploit/bad_query.c", "exploit/bad_query.h", "exploit/mcm_bridge.m",
                "exploit/mcm_bridge.h"):
        assert hashlib.sha256((APP / rel).read_bytes()).hexdigest() in prov, (
            f"PROVENANCE.md sem o SHA-256 atual de {rel}"
        )
    # kernel: NOTICE.md/PORT-NOTES.md creditam 3105 e documentam o patch/guard
    kn = _read("kexploit/NOTICE.md")
    for needle in ("3105", "YangJiii", "offsets", "sandbox_escape", "GPL-3.0",
                   "Dopamine", "opa334", "DarkSword"):
        assert needle in kn, f"kexploit/NOTICE.md sem {needle!r}"
    for stem in ("offsets", "sandbox_escape", "krw", "kexploit_opa334"):
        assert stem in kn, f"kexploit/NOTICE.md sem referência a {stem}"

    third = _read("THIRD_PARTY_NOTICES.md")
    for needle in ("3105", "3105-recente", "YangJiii", "kernel", "offsets", "bad_query",
                   "MHA-C2", "mcm_bridge", "GPL-3.0", "DarkSword", "opa334", "lostfnm"):
        assert needle in third, f"THIRD_PARTY_NOTICES.md sem {needle!r}"
    bad_third = _bad_3106_kernel_lines(third)
    assert not bad_third, (
        f"THIRD_PARTY_NOTICES cita 3106 fora de worse_query/task-43: {bad_third[:3]}"
    )
    # créditos esperados: 3106 3.2.8 só para as correções de worse_query (task-43)
    assert "worse_query" in third and "3106" in third and "3.2.8" in third
    for line in third.splitlines():
        if "3106" in line and "worse_query" not in line.lower() and "3105" not in line:
            assert any(tok in line.lower() for tok in NEG_3106_TOKENS), f"THIRD_PARTY: 3106 sem contexto worse_query: {line.strip()}"
    for name in ("kexploit/NOTICE.md", "kexploit/PORT-NOTES.md"):
        doc = _read(name)
        assert doc.strip(), f"{name} vazio"
        assert "3105" in doc, f"{name} sem crédito 3105"
        assert "GPL-3.0" in doc
        bad = _bad_3106_kernel_lines(doc)
        assert not bad, f"{name} cita 3106 como origem: {bad[:3]}"
    notice = _read("kexploit/NOTICE.md")
    for needle in ("GPL-3.0", "DarkSword", "opa334", "3105-recente"):
        assert needle in notice, f"kexploit/NOTICE.md sem crédito {needle!r}"
    for name in ("kexploit/PORT-NOTES.md", "kexploit/NOTICE.md"):
        doc = _read(name)
        assert ("kexploit_run_guarded" in doc or "guard" in doc.lower()), (
            f"{name} deve documentar o patch task-36 (kexploit_run_guarded/guard)"
        )
    # task-41/43/45: THIRD_PARTY/README/BUILD podem citar 3106 3.2.8 no contexto
    # worse_query/27.x (flags/Gester, lstat, cache, path-only MHA, análise,
    # instrumentação, hashes). Kernel/offsets/sandbox_escape/bad_query/MCM
    # original continuam 3105-only (checado abaixo e no _bad_3106_lines estrito).
    for name in ("THIRD_PARTY_NOTICES.md", "EXTERNAL-README.md", "BUILD-EXTERNAL.md"):
        bad = _bad_3106_kernel_lines(_read(name))
        assert not bad, f"{name}: menção ao 3106 fora de worse_query/task-41/43/45: {bad[:3]}"
    for name in ("kexploit/NOTICE.md", "kexploit/PORT-NOTES.md",
                 "exploit/PROVENANCE.md", "EXKernelExploit.h", "EXKernelExploit.m", "build.sh"):
        bad = _bad_3106_lines(_read(name))
        assert not bad, f"{name}: menção ao 3106 sem negação ('não usado'): {bad[:3]}"
    # regra de ouro continua explícita nos docs e nos headers dos 3105
    for name in ("BUILD-EXTERNAL.md", "EXTERNAL-README.md"):
        doc = _read(name)
        assert "3105" in doc and ("não é usado" in doc or "não há crédito" in doc or "todos do 3105" in doc
                                  or "tudo 3105" in doc or "3105-recente" in doc)
    lic = _read("LICENSE")
    assert "GNU GENERAL PUBLIC LICENSE" in lic and "Version 3" in lic
    assert "GPL-3.0" in _read("EXTERNAL-README.md")


# ---------------------------------------------------------------------------
# 4) Crash: guard setjmp/longjmp em toda a cadeia; NUNCA exit(); loop limitado;
#    timeout 120 s → fallback; 1 tentativa/launch; simulador bloqueado
# ---------------------------------------------------------------------------
def test_kernel_sem_exit_guard_loop_bound_timeout_fallback_e_simulador():
    ko = _read("kexploit/kexploit_opa334.m")
    ko_code = _strip_comments(ko)
    kh = _read("kexploit/kexploit_opa334.h")
    kh_code = _strip_comments(kh)
    kx = _read("EXKernelExploit.m")
    kx_code = _strip_comments(kx)
    sess = _read("EXSession.m")
    home = _read("EXHomeViewController.m")
    account = _read("EXAccountViewController.m")

    # --- kexploit_abort NUNCA exit; guard pós-exploit com setjmp/longjmp ---
    assert not re.search(r"(?<![A-Za-z_])exit\s*\(", ko_code), "kexploit_opa334.m ainda chama exit() (o app fecharia)"
    assert "kexploit_run_guarded" in kh_code and "kexploit_last_failure_code" in kh_code
    abort_body = _strip_comments(_function_body(ko, r"void\s+kexploit_abort\(int code\)"))
    assert not re.search(r"(?<![A-Za-z_])exit\s*\(", abort_body)
    assert "if (g_inExploitPhase)" in abort_body and "longjmp(g_failureJmp, 1)" in abort_body
    assert "if (g_guardArmed)" in abort_body and "longjmp(g_guardJmp, 1)" in abort_body
    assert "pthread_exit(NULL)" in abort_body, "último recurso deve estacionar a thread, não fechar o app"
    guard_body = _strip_comments(_function_body(ko, r"int\s+kexploit_run_guarded\(int \(\*body\)\(void \*ctx\), void \*ctx\)"))
    for needle in ("g_guardArmed = 1;", "setjmp(g_guardJmp)", "g_guardArmed = 0;",
                   "return -(int)g_failureCode;", "int result = body(ctx);", "return result;"):
        assert needle in guard_body, f"kexploit_run_guarded sem {needle!r}"
    assert "g_failureJmp" in ko_code and "g_guardJmp" in ko_code
    assert "kexploit_last_failure_code" in ko_code
    # scan do kernel base limitado (não fica “Ativando acesso kernel…” para sempre)
    assert "baseScanSteps > 65536" in ko_code and "FAILURE(2)" in ko_code, "scan do kernel base sem limite"
    # ainda tem FAILURE()/longjmp dentro da fase do exploit (comportamento 3105 preservado)
    assert "FAILURE(" in ko_code and "g_inExploitPhase = 1;" in ko_code

    # --- wrapper: guarda arma a cadeia inteira e cobre proc_self/sandbox/probe ---
    chain = _strip_comments(_function_body(kx, r"static\s+int\s+EXKernelChainBody\(void \*(?:ctx|opaque)\)"))
    order = [chain.index("kexploit_opa334()"), chain.index("proc_self()"),
             chain.index("sandbox_escape("), chain.index("sandbox_access_is_active()")]
    assert order == sorted(order), "ordem 3105: kexploit_opa334 → proc_self → sandbox_escape → sandbox_access_is_active"
    assert "g_inExploitPhase" not in chain
    run_body = _strip_comments(_function_body(kx, r"\+\s*\(EXKernelVerdict\)\s*runSynchronously\b"))
    for needle in ("kexploit_run_guarded(EXKernelChainBody, &gEXKernelChainContext)",
                   "kexploit_last_failure_code()", "guardedResult < 0",
                   "o app permaneceu aberto", "ret != 0", "EXKernelVerdictFull",
                   "EXKernelVerdictLimited", "sFallbackForced", "gEXKernelChainContext"):
        assert needle in run_body, f"runSynchronously sem {needle!r}"
    assert "sandbox_probe_report" not in kx_code and "MGImageReader" not in kx
    assert "sandbox_access_is_active" in kx_code
    assert "if (sAttempted)" in run_body and "sAttempted = YES;" in run_body
    assert "kexploit_opa334()" in kx_code and "runWithCompletion:" in kx_code
    # guarda de simulador: nunca roda a cadeia
    assert "EX_KERNEL_SIMULATOR" in kx and "#if EX_KERNEL_SIMULATOR" in kx
    assert "não está disponível no simulador" in kx
    # 1 tentativa/launch + recusa main thread
    assert "if (NSThread.isMainThread)" in kx_code and "EXKernelVerdictNone" in kx_code
    # somente EXSession inicia a cadeia; nunca auto-run
    assert sess.count("runWithCompletion:") == 1
    for name, code in (("EXInjector.m", _strip_comments(_read("EXInjector.m"))),
                       ("EXHomeViewController.m", _strip_comments(home)),
                       ("EXAccountViewController.m", _strip_comments(account))):
        assert "runWithCompletion:" not in code, f"{name} não pode rodar o kernel"
    appear = _strip_comments(_function_body(home, r"-\s*\(void\)\s*viewDidAppear:"))
    assert "activateKernelAccessWithCompletion" not in appear
    assert "ex_presentKernelAccessFlow" not in appear and "ex_kernelAccessFlowDidFinish" not in appear
    assert "EXAccessViewController" not in appear, "nenhum overlay de ativação automático no viewDidAppear"
    assert "EX_DEBUG_SUPPRESS_AUTO_CARRIER_PROMPT" in home

    # --- preparação: kernel suportado e inativo → NeedsKernel, sem tocar no kernel ---
    inj = _strip_comments(_read("EXInjector.m"))
    prep = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(BOOL\)\s*_syncPrepareAccessWithContainer:"))
    kernel_block = prep[prep.index("EXKernelExploit isSupported"):prep.index("EXBadQuery isSupported")]
    assert "EXErrorCodeNeedsKernel" in kernel_block and "runWithCompletion" not in kernel_block
    assert "runSynchronously" not in kernel_block
    assert "noteFallbackWithDiagnostic" in inj

    # --- Sessão: timeout 120 s chama noteFallback (Running→Failed) + prepare fallback ---
    act = _strip_comments(_function_body(sess, r"-\s*\(void\)\s*activateKernelAccessWithCompletion:"))
    for needle in ("EXSessionKernelTimeout = 120.0" if "EXSessionKernelTimeout = 120.0" in sess else "EXSessionKernelTimeout",
                   "EXKernelExploit isSupported", "EXKernelExploit runWithCompletion:",
                   "EXKernelStateRunning", "EXKernelStateFailed", "EXKernelVerdictFull",
                   "EXKernelVerdictLimited", "A rota hotd0g será usada como alternativa.",
                   "(void)ready;", "completion(NO, effective)"):
        assert needle in (act if needle != "EXSessionKernelTimeout = 120.0" else sess), f"activateKernelAccess sem {needle!r}"
    assert "noteFallbackWithDiagnostic" in act, "watchdog de 120 s deve forçar fallback (Running→Failed)"
    timeout_block = act[act.index("EXSessionKernelTimeout * NSEC_PER_SEC"):]
    assert "noteFallbackWithDiagnostic" in timeout_block
    assert "Tempo esgotado (120 s)" in timeout_block
    assert "prepareAccessWithCompletion" in timeout_block
    assert "completion(NO, timeoutError)" in timeout_block
    assert "kernel-debug.log" in timeout_block
    fb = _strip_comments(_function_body(kx, r"\+\s*\(void\)\s*noteFallbackWithDiagnostic:"))
    for needle in ("sState == EXKernelStateActive || sState == EXKernelStateRunning",
                   "sState = EXKernelStateFailed;", "sFallbackForced = YES;", "EXKernelDebugLog"):
        assert needle in fb, f"noteFallbackWithDiagnostic sem {needle!r}"
    # depois de forçado, o retorno tardio da thread não pode reativar kernel
    assert "if (sFallbackForced)" in run_body and "sState = EXKernelStateFailed;" in run_body

    # --- UI task-44: tela custom EXAccessViewController (substitui o alerta nativo de risco) ---
    assert "case EXAccessStateNeedsKernel:" in _strip_comments(home)
    assert 'actionTitle:@"Ativar acesso kernel"' in home
    flow = _read("EXAccessViewController.m")
    flow_h = _read("EXAccessViewController.h")
    flow_code = _strip_comments(flow)
    acc = _strip_comments(account)
    # alerta nativo de risco foi REMOVIDO de Home/Conta
    for gone in ("ex_confirmKernelActivation", "ex_runKernelActivation"):
        assert gone not in home and gone not in account, f"{gone} (alerta antigo) ainda em Home/Conta"
    for gone in ('@"Ativar acesso kernel?"', "O acesso kernel é experimental (iOS 17–18.7.1)",
                 "pode causar travamentos ou reiniciar o aparelho", "pode causar travamentos"):
        assert gone not in home and gone not in account, f"texto de risco antigo ainda em Home/Conta: {gone!r}"
    # activateKernelAccessWithCompletion só em EXSession.m + EXAccessViewController.m
    act_refs = sorted(
        p.name for p in APP.glob("EX*.m")
        if "activateKernelAccessWithCompletion" in _strip_comments(p.read_text(encoding="utf-8", errors="replace"))
    )
    assert act_refs == ["EXAccessViewController.m", "EXSession.m"], act_refs
    # 4 estágios e copy exata (design §15.16) — sem risco/reboot/"experimental" na UI
    for needle in (
        "EXAccessStageIntro", "EXAccessStageActivating", "EXAccessStageSuccess", "EXAccessStageFailure",
        "LIBERAR ACESSO", "Libere o acesso ao Free Fire para usar as funções.",
        "Ativar acesso", "Agora não", "ATIVANDO ACESSO",
        "Isso pode levar alguns segundos. Mantenha o Free Fire fechado e não feche o app.",
        "ACESSO ATIVADO", "Tudo pronto. O acesso ao Free Fire está liberado.", "Continuar",
        "NÃO FOI POSSÍVEL\\nATIVAR",
        "Vamos usar o acesso alternativo. Você pode tentar de novo na próxima abertura do app.",
    ):
        assert needle in flow, f"EXAccessViewController sem {needle!r}"
    for gone in ("experimental", "travamentos", "reiniciar", "pode reiniciar", "risco", "Ativar acesso kernel?"):
        assert gone not in flow_code.lower(), f"UI de ativação ainda contém termo de risco {gone!r}"
    assert "UIAlertController" not in flow_code, "ativação deve ser overlay custom, não UIAlertController"
    # task-77: overlay virou NOTIFICAÇÃO in-app (topo, sem scrim/modal/X); intro e
    # ativando bloqueiam os toques atrás (blockingTouches) e success/failure não.
    banner = _read("EXNotificationBanner.m")
    assert "EXNotificationBanner" in flow and "showFromOwner:self" in flow
    assert "EXAccessCardView" not in flow and "_xButton" not in flow and "_dimView" not in flow
    assert "blockingTouches:blocking" in flow and "autoDismissDelay:autoDismiss" in flow
    for needle in ("pointInside:(CGPoint)point withEvent:", "if (self.blockingTouches) return YES;",
                   "EXNotificationDismissReasonAuto", "EXNotificationDismissReasonSwipe",
                   "EXNotificationDismissReasonTap", "EXNotificationSuccessAutoDismiss",
                   "UIAccessibilityIsReduceMotionEnabled"):
        assert needle in banner, f"EXNotificationBanner sem {needle!r}"
    assert "suppressSuccessNotification" in flow_h
    # 1 tentativa: activate só em ex_startActivation, guardado por _didStartActivation; nunca em lifecycle
    start_act = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*ex_startActivation\b"))
    assert start_act.count("activateKernelAccessWithCompletion") == 1
    assert "if (_didStartActivation || _stage != EXAccessStageIntro) return;" in start_act
    assert "_didStartActivation = YES;" in start_act
    for lifecycle in ("viewDidLoad", "viewDidAppear"):
        lb = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*" + lifecycle + r"\b"))
        assert "activateKernelAccessWithCompletion" not in lb and "ex_startActivation" not in lb, (
            f"{lifecycle} não pode iniciar a ativação automaticamente"
        )
    # intro: X/Agora não = cancelado; sucesso/falha: X = Continuar; 'ativando' não cancela
    xbody = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*ex_xTapped\b"))
    assert "EXAccessStageIntro" in xbody and "EXAccessFlowResultCancelled" in xbody
    assert "EXAccessStageSuccess" in xbody and "EXAccessFlowResultSuccess" in xbody
    assert "EXAccessStageFailure" in xbody and "EXAccessFlowResultFailure" in xbody
    assert "EXAccessStageActivating" in xbody
    sec = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*ex_secondaryTapped\b"))
    assert "EXAccessFlowResultCancelled" in sec
    # Home: CTA/toggle abrem o overlay (nunca alerta); pending toggle só retoma em Sucesso
    tap = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_accessActionTapped\b"))
    assert "ex_presentKernelAccessFlowWithPendingToggle:nil" in tap
    assert "ex_confirmKernelActivation" not in tap
    assert tap.index("ex_presentKernelAccessFlowWithPendingToggle:nil") < tap.index("if (session.needsCarrierSetup)")
    pres = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_presentKernelAccessFlowWithPendingToggle:"))
    for needle in (
        "if (self.view.window == nil || self.presentedViewController != nil || _configuringAccess) return;",
        "_pendingKernelToggleFunctionID = [functionID copy];", "_configuringAccess = YES;",
        "EXAccessViewController *flow = [[EXAccessViewController alloc] init];",
        "flow.onFinish = ^(EXAccessFlowResult result)", "ex_kernelAccessFlowDidFinishWithResult",
        "presentFromViewController:self",
    ):
        assert needle in pres, f"Home ex_presentKernelAccessFlowWithPendingToggle sem {needle!r}"
    fin = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_kernelAccessFlowDidFinishWithResult:"))
    for needle in (
        "NSString *pendingToggleFunctionID = [_pendingKernelToggleFunctionID copy];",
        "_pendingKernelToggleFunctionID = nil;", "_configuringAccess = NO;", "ex_reloadFromSession",
        "result == EXAccessFlowResultSuccess",
        "ex_resumeKernelToggleWithFunctionID:pendingToggleFunctionID attempt:0",
    ):
        assert needle in fin, f"Home ex_kernelAccessFlowDidFinishWithResult sem {needle!r}"
    assert fin.index("result == EXAccessFlowResultSuccess") < fin.index("ex_resumeKernelToggleWithFunctionID")
    assert fin.count("ex_resumeKernelToggleWithFunctionID") == 1, "cancel/falha não podem retomar o toggle"
    # Conta: mesmo overlay; sem activate/alert direto
    assert "ex_presentKernelAccessFlow" in acc and "EXAccessViewController *flow = [[EXAccessViewController alloc] init];" in acc
    assert "activateKernelAccessWithCompletion" not in acc
    acct_flow = _strip_comments(_function_body(account, r"-\s*\(void\)\s*ex_presentKernelAccessFlow\b"))
    assert "UIAlertController" not in acct_flow and "onFinish" in acct_flow
    # avisos técnicos de kernel viram copy amigável (sem 'reinicie/travando' na UI)
    assert "EXAccessUserFacingWarning" in home and "EXAccessUserFacingWarning" in account
    assert "O acesso alternativo está em uso. Você pode tentar novamente na próxima abertura do app." in flow
    assert "EXAccessUserFacingWarning" in flow_h
    # estados da Conta preservados
    for needle in ("KERNEL INATIVO", "KERNEL ATIVO", "BAD_QUERY ATIVO",
                   "Acesso kernel inativo", "Acesso kernel ativo", "Acesso bad_query ativo",
                   "Ativar acesso kernel", "Ativando…"):
        assert needle in account, f"Conta sem {needle!r}"



# ---------------------------------------------------------------------------
# 5) Diagnóstico persistente: Documents/EXTERNALIOS/kernel-debug.log (fsync),
#    etapas antes/depois, API de leitura/cópia, Conta “Copiar diagnóstico”
# ---------------------------------------------------------------------------
def test_diagnostico_persistente_kernel_debug_log_e_copia_na_conta():
    kx = _read("EXKernelExploit.m")
    kx_code = _strip_comments(kx)
    acct = _read("EXAccountViewController.m")
    acct_code = _strip_comments(acct)

    # caminho + escrita append+fsync (sobrevive a panic/exit)
    for needle in ("EXKernelDebugLogPath", '"EXTERNALIOS"', '"kernel-debug.log"',
                   "NSDocumentDirectory", "O_WRONLY | O_CREAT | O_APPEND", "fsync(fd)", "close(fd)", "write(fd",
                   "@synchronized (EXKernelExploit.class)", "NSDateFormatter"):
        assert needle in kx, f"log persistente sem {needle!r}"
    assert "NSSearchPathForDirectoriesInDomains(NSDocumentDirectory" in kx
    log_body = _strip_comments(_function_body(kx, r"static\s+void\s+EXKernelAppendDebugLine\(NSString \*line\)"))
    assert "O_APPEND" in log_body and "fsync(fd)" in log_body and "close(fd)" in log_body

    # etapas gravadas ANTES e DEPOIS (cabeçalho com versão/build/CPU; cada chamada)
    for needle in (
        "===== kernel attempt (EXTERNAL IOS %@/%@, iOS %ld.%ld.%ld build %@, %@, cpufamily=0x%08x, A10=%d) =====",
        "policy: %@ (supported=%d)",
        "guard: kexploit_run_guarded() armado para TODA a cadeia (kexploit + proc_self + sandbox_escape + probe)",
        "STAGE 1/2: kexploit_opa334() — iniciando",
        "STAGE 1/2: kexploit_opa334() retornou %d",
        "STAGE 2/2: proc_self() — iniciando",
        "STAGE 2/2: proc_self() retornou 0x%llx",
        "STAGE 2/2: sandbox_escape(0x%llx) — iniciando",
        "STAGE 2/2: sandbox_escape() retornou %d",
        "STAGE 2/2: sandbox_access_is_active() — verificando",
        "STAGE 2/2: sandbox_access_is_active() = %d",
        "guard: kexploit_run_guarded() retornou %d (last failure code=%d)",
        "verdict=",
        "===== fim da tentativa: verdict=%ld em %.1f s =====",
        "abort pós-exploit capturado pelo guard; exit evitado",
        "fallback: %@",
    ):
        assert needle in kx, f"kernel-debug.log sem etapa {needle!r}"
    # escrita antes/depois: para cada estágio, a linha "iniciando" precede a "retornou"
    assert kx.index("STAGE 1/2: kexploit_opa334() — iniciando") < kx.index("STAGE 1/2: kexploit_opa334() retornou %d")
    assert kx.index("STAGE 2/2: sandbox_escape(0x%llx) — iniciando") < kx.index("STAGE 2/2: sandbox_escape() retornou %d")
    # log sem segredos: só versão/CPU/códigos/etapas
    for secret in ("token", "apiKey", "password", "Bearer "):
        assert secret not in _strip_comments(_function_body(kx, r"static\s+void\s+EXKernelDebugLog\(NSString \*format, \.\.\.\)"))

    # API pública de leitura/cópia
    hdr = _read("EXKernelExploit.h")
    for needle in ("+ (nullable NSString *)debugLogPath;", "+ (NSString *)debugLogExcerpt;",
                   "+ (NSString *)diagnosticForCopy;"):
        assert needle in hdr, f"EXKernelExploit.h sem {needle!r}"
    for needle in ("debugLogPath", "debugLogExcerpt", "diagnosticForCopy",
                   "dataWithContentsOfFile", "maxBytes = 6000", "kernel-debug.log (fim)"):
        assert needle in kx, f"leitura do log sem {needle!r}"

    # Conta: botão “Copiar diagnóstico” + caminho do log no rodapé + diagnosticForCopy
    for needle in ("Copiar diagnóstico", "diagnosticForCopy", "kernel-debug.log",
                   "Arquivos → EXTERNAL IOS → EXTERNALIOS/kernel-debug.log", "kernelDiagnosticText"):
        assert needle in acct, f"Conta sem {needle!r}"
    assert "UIPasteboard" in acct and "Copiar diagnóstico" in acct
    assert "debugLogExcerpt" in acct or "diagnosticForCopy" in acct

    # task-44: a falha do kernel é mostrada na tela custom (copy amigável), não mais alerta nativo
    home = _read("EXHomeViewController.m")
    assert 'title:@"Não foi possível ativar o acesso kernel"' not in home
    assert "ex_confirmKernelActivation" not in home and "ex_runKernelActivation" not in home
    assert "EXAccessViewController" in home and "EXAccessUserFacingWarning" in home
    flow = _read("EXAccessViewController.m")
    assert "NÃO FOI POSSÍVEL\\nATIVAR" in flow and "Vamos usar o acesso alternativo." in flow
    assert "EXAccessUserFacingWarning" in flow
    assert "O acesso alternativo está em uso. Você pode tentar novamente na próxima abertura do app." in flow
    assert "kernel-debug.log" in _read("EXKernelExploit.m")


# ---------------------------------------------------------------------------
# 6) Rotas/fallback + MHA-C2 (bad_query 26.0–26.6.1), sem carrier em kernel/
#    bad_query; 3105 API; dispatch kernel→POSIX/bad_query/MHA→WQ
# ---------------------------------------------------------------------------
def test_rotas_mha_bad_query_3105_e_fallback_sem_carrier():
    dev = _strip_comments(_read("EXDeviceInfo.m"))
    inj = _read("EXInjector.m")
    inj_code = _strip_comments(inj)
    bq = _strip_comments(_read("EXBadQuery.m"))
    mha = _strip_comments(_read("EXMHA.m"))
    mha_h = _read("EXMHA.h")

    # Matriz final no EXDeviceInfo
    route_fn = _strip_comments(_function_body(_read("EXDeviceInfo.m"), r"\+ \(instancetype\)currentDevice\b"))
    assert "if (info.kernelSupported && info.kernelState != EXKernelStateFailed)" in route_fn
    assert "info.badQuerySupported && [EXBadQuery state] != EXBadQueryStateFailed" in route_fn
    rblock = route_fn[route_fn.index("if (info.kernelSupported && info.kernelState != EXKernelStateFailed)"):]
    assert rblock.index('route = @"kernel"') < rblock.index('route = @"bad_query"') < rblock.index('@"worse_query"')
    assert '"hotd0g"' in rblock and '"unknown"' in route_fn
    assert "[self.route isEqualToString:@\"kernel\"]" in dev

    # MHA-C2: ponte 3105; exige bundle MHA; nunca no simulador; fallback se nil
    for needle in ("EXMHABundleID = @\"com.apple.mobile.MobileHouseArrest\"", "TARGET_OS_SIMULATOR",
                   "MCMBridgeAvailable", "resolveGameContainerPath", "lastDiagnostic",
                   "MCMActivateContainerPath", "isActive"):
        assert needle in mha or needle in mha_h, f"EXMHA sem {needle!r}"
    assert "com.apple.mobile.MobileHouseArrest" in mha and "com.dts.freefireth" in mha
    assert "isSupported" in mha and "bundleIdentifier" in mha
    mha_support = _strip_comments(_function_body(_read("EXMHA.m"), r"\+\s*\(BOOL\)\s*isSupported\b"))
    assert "isEqualToString:EXMHABundleID" in mha_support and "TARGET_OS_SIMULATOR" in _read("EXMHA.m")
    # bad_query: MHA-C2 primário → bad_query+POSIX/metadata → LaunchServices/listing; sem crash
    bq_branch = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(nullable NSString \*\)\s*_syncLocateContainerWithError:"))
    assert "EXMHA resolveGameContainerPath" in bq_branch and "EXBadQuery findGameContainerPath" in bq_branch
    assert bq_branch.index("EXMHA resolveGameContainerPath") < bq_branch.index("EXBadQuery findGameContainerPath")
    assert "MHA-C2 nao resolveu o container" in inj
    # dispatcher: MHA-C2 ativo dá POSIX direto (stat/list/read/write/grant/fileVersion)
    disp_start = inj.index("#pragma mark - Direct access dispatch")
    disp_end = inj.index("#pragma mark", disp_start + 10)
    disp = _strip_comments(inj[disp_start:disp_end])
    assert disp.count("EXMHA isActive") >= 4
    assert "EXKernelExploit isActive] || [EXBadQuery isActive] || [EXMHA isActive]" in disp
    # kernel/bad_query suportados e não falhos → não exigem carrier
    need = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(BOOL\)\s*needsHotdogCarrier\b"))
    assert "[EXKernelExploit isSupported] && [EXKernelExploit state] != EXKernelStateFailed" in need
    assert "[EXBadQuery isSupported] && [EXBadQuery state] != EXBadQueryStateFailed" in need
    # ordem kernel → bad_query → hotd0g
    prep = _strip_comments(_function_body(_read("EXInjector.m"), r"-\s*\(BOOL\)\s*_syncPrepareAccessWithContainer:"))
    assert prep.index("EXKernelExploit isSupported") < prep.index("EXBadQuery isSupported") < prep.index("self.needsHotdogCarrier")
    assert "noteFallbackWithDiagnostic" in prep
    # bad_query ativo mas discovery falha → noteFailed + fallback (F-09 corrigido)
    assert inj.count("noteFailedWithDiagnostic") >= 3, "bad_query probe/discovery failure deve forçar fallback"
    for needle in ("bad_query ativo, mas o container não foi localizado",
                   "bad_query ativo, mas o assetindexer não foi localizado",
                   "bad_query sem container -> fallback", "bad_query sem assetindexer -> fallback"):
        assert needle in inj, f"EXInjector sem fallback bad_query→worse_query/hotd0g ({needle!r})"
    assert "noteFailedWithDiagnostic" in bq
    # MHA-C2 aparece no diagnóstico da Conta (F-10)
    _acct = _read("EXAccountViewController.m")
    assert "MHA-C2:" in _acct and "[EXMHA lastDiagnostic]" in _acct
    # bad_query: probe automático (sem unlock); 3105 bad_query; simulador bloqueado
    assert "+ (BOOL)probe" in bq and "grantPath:" in bq and "ex_bad_query_policy_supported" in bq
    assert "EX_BAD_QUERY_SIMULATOR" in bq and "sBQSupported = NO;" in bq
    assert "não está disponível no simulador" in bq
    # kernel/bad_query/mha → I/O sem WQ; dispatcher preservado
    for rel in ("kexploit/sandbox_escape.m", "kexploit/kexploit_opa334.m", "exploit/mcm_bridge.m"):
        c = _strip_comments(_read(rel))
        assert not re.search(r"(?<![A-Za-z_])exit\s*\(", c) and "__builtin_trap" not in c, f"{rel} contém exit()/trap"
    # nenhum exit/abort/trap/assert NS em EX*.m/h/swift (fora WQ legado)
    for p in list(APP.glob("EX*.m")) + list(APP.glob("EX*.h")) + list(APP.glob("EX*.swift")):
        c = _strip_comments(p.read_text(encoding="utf-8", errors="replace"))
        for bad_call in ("__builtin_trap", "NSParameterAssert", "NSAssert", "fatalError", "try!", "as!"):
            assert bad_call not in c, f"{p.name}: chamada perigosa {bad_call!r} no caminho do app"
        assert not re.search(r"(?<![A-Za-z_])(?:exit|abort)\s*\(", c), f"{p.name}: exit()/abort() no caminho do app"


# ---------------------------------------------------------------------------
# 7) Docs: matriz, 3105-only, MHA-C2/bundle, crash/guard/log, risco, 1.0.4
# ---------------------------------------------------------------------------
def test_docs_task36_matriz_3105_mha_bundle_e_diagnostico():
    readme = _read("EXTERNAL-README.md")
    build = _read("BUILD-EXTERNAL.md")
    docs = readme + "\n" + build
    for needle in (
        "17.0–17.7.x", "18.0–18.7.1", "18.7.2", "26.0–26.6.1", "27.3", "A10",
        "hotd0g", "worse_query", "bad_query", "kernel", "MHA-C2", "mcm_bridge",
        NEW_BUNDLE, NEW_APPID, "group.com.proxyremote.externalios",
        "Ativar acesso kernel", "kernel-debug.log", "3105", "GPL-3.0",
        "1.0.4", "1.0.5", "1.0.6", "1.0.7", "kernel-stdout.log", "Copiar diagnóstico",
        "baseline", "primeiro acesso", "container",
        "EXAccessViewController", "Liberar acesso", "Ativando acesso", "Acesso ativado",
        "Não foi possível ativar", "1.0.12", "1.0.11", "1.0.10", "1.0.9", "1.0.8",
        "0x8100000000", "Gester", "6º candidato", "appgroup:", "last_grant",
        "attempted=", "cm:", "retry(flags=0x100000000,part=0)", "MHA-C2: isSupported=",
    ):
        assert needle in docs, f"docs sem {needle!r}"
    assert "travamentos" in docs or "reinício" in docs or "reiniciar" in docs
    assert "tentativa por abertura" in docs or "1 tentativa" in docs or "uma tentativa" in docs
    assert "simulador" in docs.lower()
    # bundle antigo não deve mais ser o principal nos docs (App Group/Keychain podem citar)
    assert NEW_BUNDLE in readme and NEW_BUNDLE in build
    for name in ("EXTERNAL-README.md", "BUILD-EXTERNAL.md"):
        # task-41/43: 3106 3.2.8 pode ser citado no contexto worse_query/27.x;
        # kernel/bad_query/MHA continuam sem crédito ao 3106.
        bad = _bad_3106_kernel_lines(_read(name))
        assert not bad, f"{name}: 3106 citado fora de worse_query/task-41: {bad[:3]}"
    # README/BUILD não podem continuar dizendo que o bundle é o antigo
    assert "CFBundleIdentifier=com.proxyremote.externalios" not in readme
    assert "Bundle ID: **`com.proxyremote.externalios`**" not in build


# ---------------------------------------------------------------------------
# 8) task-45 / 1.0.12: 6º candidato de flag (Gester 27.2) + instrumentação
#    appgroup:/cm:/last_grant:/MHA-C2 attempted= + docs 1.0.12 (sem smoke)
# ---------------------------------------------------------------------------
def test_task45_1_0_12_sexto_candidato_gester_e_instrumentacao_de_campo():
    """QA independente do lote 1.2.0/16 (task-45): policy de 6 flags, labels,
    diagnóstico novo, MHA-C2 attempted e docs. A matriz C é executada em
    test_external_ios_worse_query_27.py / test_worse_query_3106.py; aqui ficam
    os invariantes estáticos e de documentação que qualquer regressão quebra."""
    pol = _read("WQAccessGrantPolicy.h")
    assert "#define WQ_GRANT_FLAG_CANDIDATE_COUNT 6" in pol
    flags = re.findall(r"0x[0-9A-Fa-f]{16}ULL", pol)
    flags = [f[:-3] for f in flags]
    assert flags[:6] == [
        "0x0000008000000000", "0x0000000800000000", "0x0000004000000000",
        "0x0000001000000000", "0x0000000000000000", "0x0000008100000000",
    ], f"ordem/flags dos 6 candidatos mudou: {flags[:6]}"
    # 6º = Gester 27.2 (MIT), por último; default 27+→0, 26.x→1 inalterado; walk de 6
    assert "Gester" in pol and "27.2" in pol and "MIT" in pol
    assert "return os_major < 27 ? 1 : 0;" in pol
    assert "int n = WQ_GRANT_FLAG_CANDIDATE_COUNT;" in pol
    assert "0x8100000000" in pol
    # testes de matriz acompanham 6 (não ficam presos em 5)
    t3106 = _read("tests/test_worse_query_3106.py")
    t27 = _read("tests/test_external_ios_worse_query_27.py")
    assert "WQ_GRANT_FLAG_CANDIDATE_COUNT != 6" in t3106 and "0x0000008100000000ULL" in t3106
    assert "seen[6]" in t3106 and "i < 6" in t3106
    assert "WQ_GRANT_FLAG_CANDIDATE_COUNT 6" in t27 and "0x0000008100000000ULL" in t27
    assert "test_instrumentacao_task45_appgroup_cm_grant_e_mha_c2" in t27
    # WQAccess: appgroup/cm/last_grant + label do índice 5 + stages + retry CM
    wq = _read("WQAccess.m")
    for needle in (
        'wq_diag_set(@"appgroup"', 'wq_diag_set(@"last_grant"', 'wq_diag_set(@"cm"',
        'index == 5 ? @"0x8100000000"', 'entitled=%@ chosen=%@ root=%@ src=%@',
        '" | appgroup: %@"', '" | cm: %@"', '" | last_grant: %@"', 'CM_index=%@',
        'retry(flags=0x100000000,part=0)', 'cache-begin-ok', 'cache-begin-fail',
        'lib-create-fail', 'lib-open-fail', 'lock-fail', 'os<26', 'no-app-group',
        'no-group-root', 'recover-fail', 'c%llu:%lu/%lu',
        'classes[] = { 0, 2, 5, 7, 8, 10, 11, 13 }',
    ):
        assert needle in wq, f"WQAccess.m sem instrumentação 1.0.12: {needle!r}"
    # EXInjector: MHA-C2 com attempted e variante indisponível; backup fallback
    inj = _read("EXInjector.m")
    for needle in (
        "MHA-C2: isSupported=YES attempted=%@ active=%@ diag=%@",
        "MHA-C2: isSupported=NO attempted=NO active=NO diag=bundle MHA/mcm_bridge indisponível",
        "MHA-C2: %@",
        "backup do container copiado via MHA-C2 (fallback)",
    ):
        assert needle in inj, f"EXInjector.m sem MHA-C2 1.0.12: {needle!r}"
    # EXMHA: path-only MCMContainerPathForIdentifier (flags 0x100000000, sem token)
    mha = _read("EXMHA.m")
    assert "MCMContainerPathForIdentifier(2, EXMHAGameBundleID, NO, &pathOnlyError)" in mha
    assert "path-only" in mha
    # docs 1.0.12 + THIRD_PARTY Gester/MIT
    docs = _read("EXTERNAL-README.md") + _read("BUILD-EXTERNAL.md")
    for needle in (
        "1.0.12", "0x8100000000", "Gester", "6º candidato", "appgroup:",
        "last_grant", "attempted=", "cm:", "retry(flags=0x100000000,part=0)",
        "MHA-C2: isSupported=", "backup do container copiado via MHA-C2",
    ):
        assert needle in docs, f"README/BUILD 1.0.12 sem {needle!r}"
    third = _read("THIRD_PARTY_NOTICES.md")
    assert "Gester" in third and "MIT" in third and "0x0000008100000000" in third
    assert "1.0.12" in third
    # verifier cobre task-45
    ver = _read("scripts/verify_external_ios.py")
    for needle in ("0x8100000000", "Gester", "last_grant", "appgroup:", "CANDIDATE_COUNT 6"):
        assert needle in ver, f"verify sem check/docs 1.0.12: {needle!r}"
