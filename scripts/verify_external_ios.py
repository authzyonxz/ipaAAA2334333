#!/usr/bin/env python3
"""Verificador estatico do fork EXTERNAL IOS (build/Info/entitlements/IPA).

Nao compila Objective-C/Swift (isso exige macOS + Xcode); confere o contrato
de build do fork: nomes de bundle/payload/executavel/IPA, Info.plist,
entitlements (App Group / TrollStore / hotd0g), fontes EX*.m listados no
build.sh, WQShortcuts.swift + AppIntents, root factory do main.m e o IPA final.

Uso:
    python3 scripts/verify_external_ios.py
    python3 scripts/verify_external_ios.py --root /caminho/do/fork
    python3 scripts/verify_external_ios.py --ipa EXTERNAL-IOS.ipa
    python3 scripts/verify_external_ios.py --ipa EXTERNAL-IOS.ipa --ipa EXTERNAL-IOS-trollstore.tipa

So usa a biblioteca padrao (roda no Windows, Linux e macOS). Exit 0 = sem
falhas; exit 1 = falhas. Avisos nao mudam o exit code.
"""
from __future__ import annotations

import argparse
import hashlib
import unicodedata
import plistlib
import re
import stat
import sys
import zipfile
from pathlib import Path

APP_NAME = "ExternalIOS"
EXPECTED_BUNDLE_ID = "com.apple.mobile.MobileHouseArrest"
EXPECTED_DISPLAY_NAME = "EXTERNAL IOS"
EXPECTED_VERSION = "1.2.9"
EXPECTED_BUILD = "24"
EXPECTED_MIN_OS = "15.0"
EXPECTED_APP_GROUP = "group.com.proxyremote.externalios"
EXPECTED_TROLLSTORE_ID = "EXTERNAL000.com.apple.mobile.MobileHouseArrest"
EXPECTED_IPA = "EXTERNAL-IOS.ipa"
EXPECTED_TROLLSTORE_IPA = "EXTERNAL-IOS-trollstore.tipa"


class Report:
    def __init__(self) -> None:
        self.ok = 0
        self.errors: list[str] = []
        self.warnings: list[str] = []

    def check(self, condition: bool, message: str) -> bool:
        if condition:
            self.ok += 1
        else:
            self.errors.append(message)
            print(f"FAIL: {message}")
        return bool(condition)

    def warn(self, message: str) -> None:
        self.warnings.append(message)
        print(f"AVISO: {message}")


def load_plist(path: Path, report: Report) -> dict | None:
    try:
        with path.open("rb") as handle:
            value = plistlib.load(handle)
    except Exception as exc:  # noqa: BLE001 - relatorio
        report.check(False, f"{path.name}: plist invalido ({type(exc).__name__}: {exc})")
        return None
    if not isinstance(value, dict):
        report.check(False, f"{path.name}: raiz do plist nao e' dict")
        return None
    return value


def check_info(info: dict, report: Report, *, label: str = "Info.plist",
               allowed_bundles: tuple[str, ...] | None = None) -> None:
    allowed = tuple(allowed_bundles) if allowed_bundles else (EXPECTED_BUNDLE_ID,)
    report.check(info.get("CFBundleIdentifier") in allowed,
                 f"{label}: CFBundleIdentifier deve ser {' ou '.join(allowed)} (veio {info.get('CFBundleIdentifier')!r})")
    report.check(info.get("CFBundleDisplayName") == EXPECTED_DISPLAY_NAME,
                 f"{label}: CFBundleDisplayName deve ser {EXPECTED_DISPLAY_NAME!r} (veio {info.get('CFBundleDisplayName')!r})")
    report.check(info.get("CFBundleExecutable") == APP_NAME,
                 f"{label}: CFBundleExecutable deve ser {APP_NAME} (veio {info.get('CFBundleExecutable')!r})")
    report.check(info.get("CFBundleShortVersionString") == EXPECTED_VERSION,
                 f"{label}: CFBundleShortVersionString deve ser {EXPECTED_VERSION} (veio {info.get('CFBundleShortVersionString')!r})")
    report.check(str(info.get("CFBundleVersion")) == EXPECTED_BUILD,
                 f"{label}: CFBundleVersion deve ser {EXPECTED_BUILD} (veio {info.get('CFBundleVersion')!r})")
    report.check(info.get("MinimumOSVersion") == EXPECTED_MIN_OS,
                 f"{label}: MinimumOSVersion deve ser {EXPECTED_MIN_OS} (veio {info.get('MinimumOSVersion')!r})")
    report.check(info.get("CFBundleName") in (EXPECTED_DISPLAY_NAME, APP_NAME),
                 f"{label}: CFBundleName inesperado: {info.get('CFBundleName')!r}")
    report.check(info.get("CFBundlePackageType") == "APPL",
                 f"{label}: CFBundlePackageType deve ser APPL")
    report.check(info.get("UIFileSharingEnabled") is True,
                 f"{label}: UIFileSharingEnabled deve ser true (build.sh valida)")
    report.check(info.get("LSSupportsOpeningDocumentsInPlace") is True,
                 f"{label}: LSSupportsOpeningDocumentsInPlace deve ser true (build.sh valida)")
    for key in ("CFBundleIdentifier", "CFBundleName", "CFBundleDisplayName", "CFBundleExecutable"):
        value = str(info.get(key, ""))
        if "WQFiles" in value or "wqfiles" in value or "WQ Files" in value:
            report.check(False, f"{label}: referencia antiga do WQ em {key}={value!r}")


def check_entitlements(root: Path, report: Report) -> None:
    names = ("entitlements.plist", "entitlements-hotd0g.plist", "entitlements-trollstore.plist")
    loaded: dict[str, dict | None] = {}
    for name in names:
        path = root / name
        if not report.check(path.is_file(), f"entitlements ausente: {name}"):
            loaded[name] = None
            continue
        data = load_plist(path, report)
        loaded[name] = data
        if data is None:
            continue
        groups = data.get("com.apple.security.application-groups")
        report.check(isinstance(groups, list) and EXPECTED_APP_GROUP in groups,
                     f"{name}: App Group {EXPECTED_APP_GROUP} ausente (veio {groups!r})")
        if isinstance(groups, list):
            report.check("group.cz.kolbi.wqfiles" not in groups,
                         f"{name}: App Group antigo do WQ presente")
        if name == "entitlements.plist":
            report.check(EXPECTED_TROLLSTORE_ID not in str(data),
                         "entitlements.plist: nao deve ter application-identifier do TrollStore")
            report.check("com.apple.developer.siri" not in data,
                         "entitlements.plist: nao deve ter com.apple.developer.siri (use hotd0g)")
        elif name == "entitlements-hotd0g.plist":
            report.check(data.get("com.apple.developer.siri") is True,
                         "entitlements-hotd0g.plist: com.apple.developer.siri=true obrigatorio")
        elif name == "entitlements-trollstore.plist":
            report.check(data.get("application-identifier") == EXPECTED_TROLLSTORE_ID,
                         f"entitlements-trollstore.plist: application-identifier deve ser {EXPECTED_TROLLSTORE_ID}")
            report.check(str(data.get("application-identifier", "")).endswith("." + EXPECTED_BUNDLE_ID),
                         "entitlements-trollstore.plist: application-identifier nao aponta para o bundle novo")
            report.check(data.get("com.apple.developer.siri") is True,
                         "entitlements-trollstore.plist: com.apple.developer.siri=true (hotd0g iOS 18) obrigatorio")
    return


def code_lines(text: str) -> str:
    """Remove comentarios de shell (# ...) para procurar caminhos antigos reais."""
    out = []
    for line in text.splitlines():
        stripped = line.lstrip()
        if stripped.startswith("#"):
            continue
        out.append(line.split(" #", 1)[0])
    return "\n".join(out)


def objc_code_lines(text: str) -> str:
    """Remove comentarios // (linha inteira ou finais) para checks de codigo ObjC."""
    out = []
    for line in text.splitlines():
        stripped = line.lstrip()
        if stripped.startswith("//"):
            continue
        out.append(line.split("//", 1)[0])
    return "\n".join(out)


def check_build(root: Path, report: Report) -> None:
    path = root / "build.sh"
    if not report.check(path.is_file(), "build.sh ausente"):
        return
    text = path.read_text(encoding="utf-8", errors="replace")
    code = code_lines(text)

    # Saida padrao: EXTERNAL-IOS.ipa (qualquer nome de variavel e' aceito).
    default_match = re.search(r"FINAL_IPA=\$\{[A-Za-z0-9_]+:-([^}]+)\}", code)
    if default_match:
        report.check(Path(default_match.group(1)).name == EXPECTED_IPA,
                     f"build.sh: saída padrão deve ser {EXPECTED_IPA} (veio {default_match.group(1)!r})")
    else:
        report.check(EXPECTED_IPA in code, f"build.sh: saída padrão {EXPECTED_IPA} não encontrada")

    app_name_configured = (APP_NAME + ".app" in code or
                           re.search(r'APP_NAME\s*=\s*["\']?' + re.escape(APP_NAME), code) is not None)
    report.check(app_name_configured,
                 f"build.sh: payload {APP_NAME}.app não referenciado/parametrizado")
    report.check("Payload" in code, "build.sh: diretório Payload não referenciado")
    for stale in ("Payload/WQFiles.app", "WQFiles-trollstore.tipa", "$APP/WQFiles",
                  "$app_path/WQFiles", "Payload/WQFiles.app/WQFiles"):
        report.check(stale not in code, f"build.sh: referência antiga ainda presente: {stale}")
    # O executável validado tem de ser ExternalIOS (validate_app).
    report.check("ExternalIOS" in code and ("validate_app" in code or "app_path" in code),
                 "build.sh: validate_app/executável ExternalIOS não referenciado")

    report.check("WQShortcuts.swift" in code and "swiftc" in code,
                 "build.sh: WQShortcuts.swift/swiftc ausente (Shortcuts/App Intents)")
    report.check("appintentsmetadataprocessor" in code and "Metadata.appintents" in code,
                 "build.sh: geração de Metadata.appintents ausente")
    report.check("check_shortcut_actions" in code,
                 "build.sh: validação das acções do WQShortcuts.swift ausente")
    report.check("actool" in code and "Assets.car" in code,
                 "build.sh: compilação do catálogo de ícones (actool/Assets.car) ausente")
    report.check("codesign" in code and "codesign --verify" in code,
                 "build.sh: assinatura ad-hoc/verificação codesign ausente")
    report.check("plutil" in code and "PlistBuddy" in code,
                 "build.sh: plutil/PlistBuddy ausente")
    report.check("zip" in code and "validate_app" in code and "unzip -t" in code,
                 "build.sh: empacotamento/validação do ZIP (zip/unzip/validate_app) ausente")
    report.check("MINIMUM_IOS_VERSION=15.0" in code,
                 "build.sh: MINIMUM_IOS_VERSION=15.0 não encontrado")
    report.check(EXPECTED_MIN_OS == "15.0", "constante interna do verificador divergente")

    # Fontes EX*.m: build.sh precisa listar todos os EX*.m (ou usar glob EX*.m).
    ex_m = sorted(p.name for p in root.glob("EX*.m") if p.is_file())
    if not ex_m:
        report.check(False, "nenhum EX*.m encontrado na raiz do fork (ios-core/ios-ui ainda não entregaram?)")
    else:
        glob_used = bool(re.search(r"\bEX\*\.m\b", code))
        missing = []
        for name in ex_m:
            if glob_used:
                continue
            if not re.search(r"(?<![A-Za-z0-9_])" + re.escape(name) + r"(?![A-Za-z0-9_])", code):
                missing.append(name)
        report.check(not missing, f"build.sh: EX*.m não listados: {', '.join(missing)}")

    # WQShortcuts.swift continua presente e o objeto Swift e' linkado.
    report.check((root / "WQShortcuts.swift").is_file(), "WQShortcuts.swift ausente")
    swift_linked = bool(re.search(r"SWIFT_OBJECT|WQShortcutsIntents\.o|WQShortcuts\.o", code))
    report.check(swift_linked, "build.sh: objeto Swift dos Shortcuts não é linkado ao binário")

    # Security v2 (task-32): EXCrypto.swift/CryptoKit + EXSecurityGuard.m.
    report.check((root / "EXCrypto.swift").is_file() and (root / "EXCrypto.h").is_file(),
                 "EXCrypto.swift/EXCrypto.h ausentes (security v2)")
    report.check((root / "EXSecurityGuard.m").is_file(),
                 "EXSecurityGuard.m ausente (security v2)")
    report.check("EXCrypto.swift" in code and "EXCrypto.h" in code,
                 "build.sh: EXCrypto.swift/EXCrypto.h não referenciados")
    report.check("EXCrypto.swift" in code and "-module-name EXCrypto" in code,
                 "build.sh: EXCrypto.swift não compilado no módulo Swift EXCrypto")
    report.check("CryptoKit" in code and "-framework CryptoKit" in code,
                 "build.sh: -framework CryptoKit ausente (EXCrypto)")
    report.check(bool(re.search(r"EXCRYPTO_OBJECT|EXCrypto\.o", code)) and "$EXCRYPTO_OBJECT" in code,
                 "build.sh: objeto Swift EXCrypto.o não é linkado ao binário")
    report.check("EXSecurityGuard.m" in code,
                 "build.sh: EXSecurityGuard.m não listado/obrigatório")

    # main.m: só troca a fábrica do root para EXRootController.
    main_path = root / "main.m"
    if report.check(main_path.is_file(), "main.m ausente"):
        main = main_path.read_text(encoding="utf-8", errors="replace")
        report.check(re.search(r'#import\s+["<]EXRootController\.h[">]', main) is not None,
                     "main.m: #import \"EXRootController.h\" ausente")
        report.check(("[EXRootController new]" in main) or
                     bool(re.search(r"\[\[EXRootController alloc\]\s+init", main)),
                     "main.m: root factory não usa EXRootController")
        factory_start = re.search(r"static\s+UIViewController\s*\*\s*wq_make_root_view_controller\s*\(", main)
        if factory_start:
            block = main[factory_start.start():factory_start.start() + 700]
            report.check("EXRootController" in block,
                         "main.m: wq_make_root_view_controller não retorna EXRootController")
        report.check((root / "EXRootController.h").is_file(),
                     "EXRootController.h ausente (ios-ui ainda não entregou?)")

    # Gate de preflight: o runner antigo do WQ (tests/run_all_tests.sh) não deve
    # ser obrigatório por padrão no EXTERNAL IOS.
    old_gate_default = ("run_all_tests.sh" in code and
                        re.search(r"WQ_SKIP_PREFLIGHT:-0", code) is not None)
    report.check(not old_gate_default,
                 "build.sh: tests/run_all_tests.sh (suíte antiga do WQ) ainda é o gate padrão; "
                 "use skip por padrão ou um runner próprio do EXTERNAL IOS (ver BUILD-EXTERNAL.md)")
    if "WQ_SKIP_PREFLIGHT" not in code:
        report.warn("build.sh não usa WQ_SKIP_PREFLIGHT (ok se o gate antigo foi removido/substituído)")

    # O workflow/documentação devem mencionar o .tipa do TrollStore.
    workflow = root / ".github" / "workflows" / "build-external-ios.yml"
    doc = root / "BUILD-EXTERNAL.md"
    troll_mentioned = EXPECTED_TROLLSTORE_IPA in code
    for candidate in (workflow, doc):
        if candidate.is_file() and EXPECTED_TROLLSTORE_IPA in candidate.read_text(encoding="utf-8", errors="replace"):
            troll_mentioned = True
    if not troll_mentioned:
        report.warn(f"{EXPECTED_TROLLSTORE_IPA} não mencionado em build.sh/workflow/BUILD-EXTERNAL.md")


def check_workflow(root: Path, report: Report) -> None:
    path = root / ".github" / "workflows" / "build-external-ios.yml"
    if not report.check(path.is_file(), "workflow .github/workflows/build-external-ios.yml ausente"):
        return
    text = path.read_text(encoding="utf-8", errors="replace")
    report.check("macos-" in text, "workflow: runner macOS não declarado")
    report.check("actions/checkout@" in text, "workflow: actions/checkout ausente")
    report.check("actions/upload-artifact@" in text, "workflow: actions/upload-artifact ausente")
    report.check("WQ_SKIP_PREFLIGHT" in text, "workflow: WQ_SKIP_PREFLIGHT não definido")
    report.check(EXPECTED_IPA in text, f"workflow: {EXPECTED_IPA} não referenciado")
    report.check("build.sh" in text, "workflow: build.sh não referenciado")
    report.check("verify_external_ios.py" in text,
                 "workflow: verificador scripts/verify_external_ios.py não usado")
    report.check(EXPECTED_TROLLSTORE_IPA in text, f"workflow: {EXPECTED_TROLLSTORE_IPA} não referenciado")


def check_api_v2(root: Path, report: Report) -> None:
    """Regressoes do split protocolo X-EX-V (sempre 2) x X-EX-BUILD (build do app)."""
    path = root / "EXAPIClient.m"
    if not report.check(path.is_file(), "EXAPIClient.m ausente"):
        return
    text = path.read_text(encoding="utf-8", errors="replace")
    code = code_lines(text)
    protocol = re.search(r'EXAPIProtocolVersion\s*=\s*@"([0-9]+)"', text)
    build = re.search(r'EXAPIBuild\s*=\s*@"([0-9]+)"', text)
    report.check(protocol is not None and protocol.group(1) == "2",
                 "EXAPIClient.m: EXAPIProtocolVersion deve ser @\"2\" (X-EX-V)")
    report.check(build is not None and build.group(1) == EXPECTED_BUILD,
                 f"EXAPIClient.m: EXAPIBuild deve ser @\"{EXPECTED_BUILD}\" (X-EX-BUILD)")
    bad_xv = re.search(r'@"X-EX-V"\s*:\s*EXAPIBuild|setValue:EXAPIBuild\s+forHTTPHeaderField:@"X-EX-V"', code)
    report.check(bad_xv is None,
                 "EXAPIClient.m: X-EX-V nao pode usar EXAPIBuild (use EXAPIProtocolVersion)")
    report.check(code.count('forHTTPHeaderField:@"X-EX-V"') >= 2
                 and 'setValue:EXAPIProtocolVersion forHTTPHeaderField:@"X-EX-V"' in code,
                 "EXAPIClient.m: requests devem enviar X-EX-V com EXAPIProtocolVersion")
    report.check(code.count('forHTTPHeaderField:@"X-EX-BUILD"') >= 2
                 and 'setValue:EXAPIBuild forHTTPHeaderField:@"X-EX-BUILD"' in code,
                 "EXAPIClient.m: requests devem enviar X-EX-BUILD com EXAPIBuild")


KERNEL_SOURCE_FILES = (
    "kexploit/kexploit_opa334.m", "kexploit/krw.m", "kexploit/kutils.m",
    "kexploit/offsets.m", "kexploit/sandbox_escape.m", "kexploit/vnode.m",
    "kexploit/kexploit_opa334.h", "kexploit/krw.h", "kexploit/kutils.h",
    "kexploit/offsets.h", "kexploit/sandbox_escape.h", "kexploit/vnode.h",
    "kexploit/xpaci.h", "kexploit/machine_info.h", "kexploit/EXKernelPolicy.h",
    "exploit/bad_query.c", "exploit/bad_query.h", "exploit/EXBadQueryPolicy.h",
    "exploit/mcm_bridge.m", "exploit/mcm_bridge.h",
    "EXKernelExploit.h", "EXKernelExploit.m", "EXBadQuery.h", "EXBadQuery.m",
    "EXMHA.h", "EXMHA.m",
)
KERNEL_REMOVED_FILES = ("kexploit/MGImageReader.m", "kexploit/MGImageReader.h")
# Fontes 3105-recente/ThreeOneOSFive (origem EXCLUSIVA; 3106 nao e' usado):
# hashes SHA-256 dos arquivos copiados byte a byte. bad_query (mesma origem
# 3105-recente) fica no dicionario separado.
KERNEL_3105_SHA256 = {
    "kexploit/kexploit_opa334.m": "0bbe2228e2ec92a64e9a1883ad3ee60535bb399e2239df89ae3b078803366917",  # 3105 + patch kexploit_run_guarded (task-36)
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
    # MHA-C2 (mcm_bridge) tambem e' 3105-recente/ThreeOneOSFive, copia fiel.
    "exploit/mcm_bridge.m": "cd969890e82b1e75c920a7611d888accd9a2c4b42fd4b587147509d938b1252f",
    "exploit/mcm_bridge.h": "1ecc334319183f57113f989699a8c4da309ae0cc8380dc2fcdd6186cf3c2477d",
}


def mentions_3106_as_origin(text: str) -> list[str]:
    """Linhas que citam 3106 sem negacao (nao usado/nao e' origem)."""
    bad = []
    for line in text.splitlines():
        if "3106" not in line:
            continue
        low = unicodedata.normalize("NFKD", line).encode("ascii", "ignore").decode("ascii").lower()
        if any(tok in low for tok in ("nao", "not ", "nunca", "sem ", "descart", "remov",
                                      "nada", "substitu", "anterior", "linha 3106", "so existe",
                                      "so' existe", "redistribu", "copia", "histor", "fora ",
                                      "nenhum", "iosurface_uaf_probe", "referencias citadas",
                                      # task-43/task-41: correcoes worse_query iOS 27 portadas do
                                      # 3106 3.2.8 (nao sao origem de kernel/bad_query/MHA-C2)
                                      "worse_query", "task-43", "task-41", "3.2.8", "portad",
                                      "wqaccess", "containermanager", "mha", "app group",
                                      "appgroup", "0x8000000000", "ordem do 3106",
                                      "ios26-3106", "test_3106", "0x8100000000",
                                      "5 do 3106", "gester", "task-45")):
            continue
        bad.append(line.strip())
    return bad


def check_kernel(root: Path, report: Report) -> None:
    """Task-35: kernel (iOS 17-18.7.1) + bad_query (iOS 26.0-26.6.1)."""
    missing = [rel for rel in KERNEL_SOURCE_FILES if not (root / rel).is_file()]
    report.check(not missing, f"kernel/bad_query: fontes 3105 ausentes: {', '.join(missing)}")
    stale = [rel for rel in KERNEL_REMOVED_FILES if (root / rel).exists()]
    report.check(not stale, f"kexploit: arquivos so' do 3106 ainda presentes: {', '.join(stale)}")
    all_hashes = dict(KERNEL_3105_SHA256)
    all_hashes.update(KERNEL_BAD_QUERY_SHA256)
    for rel, expected in all_hashes.items():
        path = root / rel
        if path.is_file():
            actual = hashlib.sha256(path.read_bytes()).hexdigest()
            report.check(actual == expected, f"{rel}: SHA-256 divergente dos fontes 3105-recente ({actual[:16]}...)")
        else:
            report.check(False, f"{rel}: ausente (SHA-256 esperado 3105-recente {expected[:16]}...)")

    prov_path = root / "exploit/PROVENANCE.md"
    prov = prov_path.read_text(encoding="utf-8", errors="replace") if prov_path.is_file() else ""
    report.check(prov_path.is_file(), "exploit/PROVENANCE.md ausente (origem 3105-recente + hashes)")
    report.check("3105" in prov and all(h in prov for h in KERNEL_BAD_QUERY_SHA256.values())
                 and "mcm_bridge" in prov,
                 "exploit/PROVENANCE.md: deve registrar 3105/3105-recente + SHA-256 bad_query/mcm_bridge")

    policy_path = root / "kexploit/EXKernelPolicy.h"
    policy = policy_path.read_text(encoding="utf-8", errors="replace") if policy_path.is_file() else ""
    report.check("EX_KERNEL_CPU_FAMILY_A10" in policy and "0x67CEEE93" in policy,
                 "EXKernelPolicy.h: A10 (0x67CEEE93) ausente")
    report.check("ex_kernel_policy_supported" in policy and "ex_kernel_policy_reason" in policy,
                 "EXKernelPolicy.h: funcoes de politica ausentes")
    report.check("17.7.x" in policy and "18.7.1" in policy and "18.7.2" in policy,
                 "EXKernelPolicy.h: matriz 17.0-17.7.x / 18.0-18.7.1 / 18.7.2 ausente")
    report.check("EX_KERNEL_IOS18_PATCHED" in policy,
                 "EXKernelPolicy.h: constante de patch 18.7.2 ausente")
    report.check("EX_KERNEL_SUPPORTED_RANGE" in policy,
                 "EXKernelPolicy.h: rotulo EX_KERNEL_SUPPORTED_RANGE ausente")

    bq_policy_path = root / "exploit/EXBadQueryPolicy.h"
    bq_policy = bq_policy_path.read_text(encoding="utf-8", errors="replace") if bq_policy_path.is_file() else ""
    report.check("EX_BAD_QUERY_MAX_MINOR" in bq_policy and "EX_BAD_QUERY_MAX_PATCH_AT_6" in bq_policy,
                 "EXBadQueryPolicy.h: limites 26.0-26.6.1 ausentes")
    report.check("major != 26" in bq_policy and "26.6.1" in bq_policy,
                 "EXBadQueryPolicy.h: politica 26.0-26.6.1 ausente")
    report.check("ex_bad_query_policy_supported" in bq_policy and "EX_BAD_QUERY_SUPPORTED_RANGE" in bq_policy,
                 "EXBadQueryPolicy.h: funcao/rotulo de politica ausentes")

    # Simulador: kexploit/exploit NAO sao compilados (EXKernelExploit.m/EXBadQuery.m
    # entram pelo glob EX*.m e sao stubs); o build_simulator nao pode ligar IOKit.
    sim_path = root / "scripts/build_simulator.sh"
    sim = sim_path.read_text(encoding="utf-8", errors="replace") if sim_path.is_file() else ""
    report.check(sim_path.is_file(), "scripts/build_simulator.sh ausente")
    report.check("kexploit" not in sim and "bad_query" not in sim and "mcm_bridge" not in sim,
                 "build_simulator.sh: nao deve compilar kexploit/exploit/mcm_bridge no simulador")
    report.check("-framework IOKit" not in sim and "-framework IOSurface" not in sim,
                 "build_simulator.sh: nao deve linkar IOKit/IOSurface no simulador")

    for rel in ("EXKernelExploit.m", "EXBadQuery.m", "EXMHA.m"):
        path = root / rel
        text = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""
        report.check("TARGET_OS_SIMULATOR" in text and "EXTERNAL_SIMULATOR" in text,
                     f"{rel}: falta guarda TARGET_OS_SIMULATOR/EXTERNAL_SIMULATOR")
    kernel_m = (root / "EXKernelExploit.m").read_text(encoding="utf-8", errors="replace") if (root / "EXKernelExploit.m").is_file() else ""
    kh = (root / "EXKernelExploit.h").read_text(encoding="utf-8", errors="replace") if (root / "EXKernelExploit.h").is_file() else ""
    report.check("EXKernelStateUnsupported" in kernel_m and "EXKernelErrorUnsupported" in kernel_m,
                 "EXKernelExploit.m: stub unsupported do simulador ausente")
    bq_m = (root / "EXBadQuery.m").read_text(encoding="utf-8", errors="replace") if (root / "EXBadQuery.m").is_file() else ""
    report.check("EXBadQueryStateUnsupported" in bq_m,
                 "EXBadQuery.m: stub unsupported do simulador ausente")
    sources = {p.name: code_lines(p.read_text(encoding="utf-8", errors="replace"))
               for p in root.glob("EX*.m")}
    exmha = (root / "EXMHA.m").read_text(encoding="utf-8", errors="replace") if (root / "EXMHA.m").is_file() else ""
    exmha_h = (root / "EXMHA.h").read_text(encoding="utf-8", errors="replace") if (root / "EXMHA.h").is_file() else ""
    mcm = (root / "exploit/mcm_bridge.m").read_text(encoding="utf-8", errors="replace") if (root / "exploit/mcm_bridge.m").is_file() else ""
    report.check("EXMHA_SIMULATOR" in exmha and "TARGET_OS_SIMULATOR" in exmha and "EXTERNAL_SIMULATOR" in exmha,
                 "EXMHA.m: guarda de simulador (EXMHA_SIMULATOR) ausente")
    report.check("com.apple.mobile.MobileHouseArrest" in exmha and "com.apple.mobile.MobileHouseArrest" in exmha_h,
                 "EXMHA: constante do bundle MHA com.apple.mobile.MobileHouseArrest ausente")
    report.check("MCMActivateContainerPath" in mcm and "com.apple.mobile.MobileHouseArrest" in mcm,
                 "exploit/mcm_bridge.m: hard check do bundle MHA/MCMActivateContainerPath ausente")
    injector_raw = (root / "EXInjector.m").read_text(encoding="utf-8", errors="replace") if (root / "EXInjector.m").is_file() else ""
    report.check('#import "EXMHA.h"' in injector_raw and "[EXMHA isActive]" in injector_raw
                 and "[EXMHA resolveGameContainerPath]" in injector_raw,
                 "EXInjector.m: integracao EXMHA (import/isActive/resolveGameContainerPath) ausente")
    report.check("kernel-debug.log" in kernel_m and "fsync(" in kernel_m
                 and "debugLogExcerpt" in kernel_m and "diagnosticForCopy" in kernel_m
                 and "debugLogExcerpt" in kh and "diagnosticForCopy" in kh,
                 "EXKernelExploit: diagnostico persistente (kernel-debug.log/fsync/debugLogExcerpt/diagnosticForCopy) ausente")
    seh = (root / "kexploit/sandbox_escape.h").read_text(encoding="utf-8", errors="replace") if (root / "kexploit/sandbox_escape.h").is_file() else ""
    report.check("sandbox_access_is_active" in seh and "sandbox_probe_report" not in seh,
                 "kexploit/sandbox_escape.h: deve ser a API 3105 (sandbox_access_is_active, sem sandbox_probe_report)")
    report.check("sandbox_access_is_active" in objc_code_lines(kernel_m)
                 and "sandbox_probe_report" not in objc_code_lines(kernel_m),
                 "EXKernelExploit.m: wrapper deve usar sandbox_access_is_active (API 3105), sem sandbox_probe_report")
    report.check("MGImageReader" not in kernel_m and "MGImageReader" not in kh,
                 "EXKernelExploit: ainda referencia MGImageReader (so' 3106)")
    ko_h = (root / "kexploit/kexploit_opa334.h").read_text(encoding="utf-8", errors="replace") if (root / "kexploit/kexploit_opa334.h").is_file() else ""
    ko_m = (root / "kexploit/kexploit_opa334.m").read_text(encoding="utf-8", errors="replace") if (root / "kexploit/kexploit_opa334.m").is_file() else ""
    report.check("kexploit_run_guarded" in ko_h and "kexploit_last_failure_code" in ko_h,
                 "kexploit_opa334.h: patch task-36 (kexploit_run_guarded/kexploit_last_failure_code) ausente")
    ko_code = objc_code_lines(ko_m)
    report.check("kexploit_run_guarded" in ko_m and "kexploit_last_failure_code" in ko_m
                 and "pthread_exit" in ko_m,
                 "kexploit_opa334.m: guarda contra exit()/pthread_exit ausente")
    report.check(re.search(r'(?<![\w])exit\s*\(', ko_code) is None,
                 "kexploit_opa334.m: ainda ha chamada exit() (deve retornar erro via guarda)")
    report.check("kexploit_run_guarded" in kernel_m and "sandbox_access_is_active" in kernel_m,
                 "EXKernelExploit.m: wrapper deve usar kexploit_run_guarded + sandbox_access_is_active (3105)")

    # API C/Objetivo-C esperada pela integracao.
    kh = (root / "EXKernelExploit.h").read_text(encoding="utf-8", errors="replace") if (root / "EXKernelExploit.h").is_file() else ""
    report.check(all(sym in kh for sym in (
        "ex_kernel_is_supported", "ex_kernel_is_active", "ex_kernel_run",
        "ex_kernel_read_file", "ex_kernel_write_file", "ex_kernel_file_exists",
        "ex_kernel_list_dir")),
        "EXKernelExploit.h: API ex_kernel_* incompleta")
    bh = (root / "EXBadQuery.h").read_text(encoding="utf-8", errors="replace") if (root / "EXBadQuery.h").is_file() else ""
    report.check(all(sym in bh for sym in (
        "ex_bad_query_is_supported", "ex_bad_query_is_active", "grantPath", "probe")),
        "EXBadQuery.h: API ex_bad_query_*/grantPath/probe incompleta")

    # Sem auto-run: runWithCompletion so' em EXKernelExploit (definicao) e
    # EXSession (ativacao explicita); ex_kernel_run so' na implementacao.
    sources = {p.name: code_lines(p.read_text(encoding="utf-8", errors="replace"))
               for p in root.glob("EX*.m")}
    run_refs = sorted(name for name, text in sources.items() if "runWithCompletion" in text)
    report.check(run_refs == ["EXKernelExploit.m", "EXSession.m"]
                 and sources.get("EXSession.m", "").count("runWithCompletion") == 1,
                 f"kernel: runWithCompletion deve existir so em EXKernelExploit.m/EXSession.m (veio {run_refs})")
    ek_run_refs = sorted(name for name, text in sources.items() if "ex_kernel_run(" in text)
    report.check(ek_run_refs == ["EXKernelExploit.m"],
                 f"kernel: ex_kernel_run() so pode ser definido em EXKernelExploit.m (veio {ek_run_refs})")
    act_refs = sorted(name for name, text in sources.items()
                      if "activateKernelAccessWithCompletion" in
                      "\n".join(line.split("//", 1)[0] for line in text.splitlines()))
    report.check(act_refs == ["EXAccessViewController.m", "EXSession.m"],
        f"kernel: activateKernelAccessWithCompletion deve existir so em EXSession.m/EXAccessViewController.m (veio {act_refs})")
    home = sources.get("EXHomeViewController.m", "")
    access = sources.get("EXAccessViewController.m", "")
    report.check("_pendingKernelToggleFunctionID" in home and "ex_resumeKernelToggleWithFunctionID" in home
                 and "needsKernelSetup" in home,
                 "task-39/44: toggle NeedsKernel deve abrir o overlay direto e retomar o toggle pendente")
    report.check("Ativar acesso kernel?" not in home and "Ativar acesso kernel?" not in access
                 and "pode reiniciar" not in home + access
                 and "pode reiniciar" not in sources.get("EXAccountViewController.m", "")
                 and "travamentos" not in home + access,
                 "task-44: alerta nativo de risco/reinicio nao pode aparecer na UI de ativacao")
    report.check("EXAccessViewController" in home and "EXAccessViewController" in sources.get("EXAccountViewController.m", "")
                 and all(x in access for x in ("EXAccessStageIntro", "EXAccessStageActivating",
                                               "EXAccessStageSuccess", "EXAccessStageFailure",
                                               '@"Ativar acesso"', '@"Agora não"', '@"Continuar"'))
                 and "EXAccessViewController" in sources.get("EXAccessViewController.m", ""),
                 "task-44: overlay EXAccessViewController (intro/ativando/sucesso/falha) ausente")
    access_code = objc_code_lines((root / "EXAccessViewController.m").read_text(encoding="utf-8", errors="replace"))
    report.check(access_code.count("activateKernelAccessWithCompletion") == 1,
                 "task-44: overlay deve chamar activateKernelAccessWithCompletion exatamente 1 vez (1 tentativa/launch)")
    report.check("NeedsKernel" in sources.get("EXInjector.m", "")
                 and "EXKernelStateFailed" in sources.get("EXInjector.m", ""),
                 "EXInjector.m: prepareAccess deve reportar NeedsKernel e cair no fallback apos falha")
    report.check("EXErrorCodeNeedsKernel" in sources.get("EXInjector.m", ""),
                 "EXInjector.m: erro NeedsKernel ausente")

    # Rota/fallback/carrier: kernel/bad_query tem prioridade; carrier so' hotd0g.
    dev = sources.get("EXDeviceInfo.m", "")
    report.check('route = @"kernel"' in dev and 'route = @"bad_query"' in dev,
                 "EXDeviceInfo.m: rotas kernel/bad_query ausentes")
    report.check("EXKernelStateFailed" in dev and "EXBadQueryStateFailed" in dev,
                 "EXDeviceInfo.m: fallback pos-falha kernel/bad_query ausente")
    injector = sources.get("EXInjector.m", "")
    report.check("EXKernelStateFailed" in injector and "EXBadQueryStateFailed" in injector,
                 "EXInjector.m: fallback pos-falha kernel/bad_query ausente")
    report.check("carrierRequired" in dev and '[self.route isEqualToString:@"hotd0g"]' in dev,
                 "EXDeviceInfo.m: carrierRequired deve valer apenas para hotd0g (kernel/bad_query sem carrier)")
    report.check("kernel · iOS" in dev and "bad_query · iOS" in dev,
                 "EXDeviceInfo.m: rotulos 'kernel · iOS'/'bad_query · iOS' ausentes")
    account = sources.get("EXAccountViewController.m", "")
    report.check("Ativar acesso kernel" in home,
                 "Home: CTA 'Ativar acesso kernel' ausente")
    report.check("Acesso kernel ativo" in account and "KERNEL ATIVO" in account,
                 "Conta: textos de estado kernel ativo ausentes")
    report.check("bad_query ativo" in account or "BAD_QUERY ATIVO" in account,
                 "Conta: texto de estado bad_query ativo ausente")

    # build.sh (device): kexploit em objetos separados sem -Werror; app segue -Werror.
    build_path = root / "build.sh"
    bsh = build_path.read_text(encoding="utf-8", errors="replace") if build_path.is_file() else ""
    report.check("KEXPLOIT_SOURCES" in bsh and "KEXPLOIT_OBJECTS" in bsh
                 and "$KEXPLOIT_OBJECTS" in bsh,
                 "build.sh: bloco KEXPLOIT_SOURCES/objetos/link ausente")
    report.check('I"$ROOT/kexploit"' in bsh and 'I"$ROOT/exploit"' in bsh,
                 "build.sh: -I kexploit/exploit ausente")
    report.check("-framework IOKit" in bsh and "-framework IOSurface" in bsh,
                 "build.sh: -framework IOKit/IOSurface ausente")
    report.check("BAD_QUERY_OBJECT" in bsh and "bad_query.c" in bsh and "$BAD_QUERY_OBJECT" in bsh,
                 "build.sh: bad_query.c nao compilado/linkado em objeto proprio")
    report.check("-Werror" in bsh and "-Wno-error" in bsh,
                 "build.sh: -Werror do app deve permanecer (com excecoes pontuais)")
    report.check("3105" in bsh and "exploit/PROVENANCE.md" in bsh,
                 "build.sh: atribuicao 3105-recente ou PROVENANCE ausente")
    bsh_code = code_lines(bsh)
    report.check("MGImageReader" not in bsh_code,
                 "build.sh: ainda referencia MGImageReader (arquivo so' do 3106)")
    report.check("mcm_bridge.m" in bsh and "MHA_BRIDGE_OBJECT" in bsh and "$MHA_BRIDGE_OBJECT" in bsh,
                 "build.sh: mcm_bridge.m/MHA_BRIDGE_OBJECT nao compilado/linkado (device MHA-C2)")
    report.check("EXMHA.m" in bsh,
                 "build.sh: EXMHA.m nao referenciado")
    report.check('EXPECTED_BUNDLE_ID_FIXED="com.apple.mobile.MobileHouseArrest"' in bsh
                 and 'EXPECTED_TROLLSTORE_APP_ID="EXTERNAL000.com.apple.mobile.MobileHouseArrest"' in bsh,
                 "build.sh: EXPECTED_BUNDLE_ID_FIXED/EXPECTED_TROLLSTORE_APP_ID MHA ausentes")
    report.check(f'== "{EXPECTED_VERSION}"' in bsh and f'== "{EXPECTED_BUILD}"' in bsh,
                 "build.sh: validacao de versao 1.0.6/7 ausente")
    report.check("-lxpc" not in bsh_code,
                 "build.sh: -lxpc nao deve voltar (XPC via libSystem/autolink)")
    wf_path = root / ".github/workflows/build-external-ios.yml"
    wf = wf_path.read_text(encoding="utf-8", errors="replace") if wf_path.is_file() else ""
    report.check("EXTERNAL000.com.apple.mobile.MobileHouseArrest" in wf
                 and "EXTERNAL000.com.proxyremote.externalios" not in wf,
                 "build-external-ios.yml: application-identifier MHA nao atualizado (ainda exige o antigo?)")
    report.check("EXKernelExploit.m" in bsh and "EXBadQuery.m" in bsh,
                 "build.sh: EXKernelExploit.m/EXBadQuery.m nao referenciados")

    # Atribuicao/licenca 3105-only: kernel + bad_query = 3105/3105-recente.
    third_path = root / "THIRD_PARTY_NOTICES.md"
    third = third_path.read_text(encoding="utf-8", errors="replace") if third_path.is_file() else ""
    report.check(third_path.is_file(), "THIRD_PARTY_NOTICES.md ausente")
    report.check("3105 / 3105-recente" in third and "bad_query" in third
                 and "kernel" in third and "GPL-3.0" in third
                 and ("MobileHouseArrest" in third or "MHA-C2" in third or "mcm_bridge" in third)
                 and all(s in third for s in ("opa334", "DarkSword", "FilzaSlop", "CrazyMind90")),
                 "THIRD_PARTY_NOTICES.md: atribuicao 3105 (kernel+bad_query+MHA-C2)/creditos ausente")
    notice_path = root / "kexploit/NOTICE.md"
    notice = notice_path.read_text(encoding="utf-8", errors="replace") if notice_path.is_file() else ""
    report.check(notice_path.is_file() and "3105" in notice and "GPL-3.0" in notice
                 and all(s in notice for s in ("opa334", "DarkSword", "FilzaSlop", "CrazyMind90")),
                 "kexploit/NOTICE.md: origem 3105/creditos/licenca ausentes")
    port_path = root / "kexploit/PORT-NOTES.md"
    port = port_path.read_text(encoding="utf-8", errors="replace") if port_path.is_file() else ""
    report.check(port_path.is_file() and "3105" in port and "EXKernelPolicy" in port
                 and ("mcm_bridge" in port or "MHA" in port),
                 "kexploit/PORT-NOTES.md: notas de porte 3105/EXKernelPolicy/MHA ausentes")
    report.check("kexploit_run_guarded" in port and "kexploit_last_failure_code" in port,
                 "kexploit/PORT-NOTES.md: patch task-36 (kexploit_run_guarded/kexploit_last_failure_code) nao documentado")
    readme_path = root / "EXTERNAL-README.md"
    readme = readme_path.read_text(encoding="utf-8", errors="replace") if readme_path.is_file() else ""
    report.check("3105" in readme and "bad_query" in readme and "kernel" in readme,
                 "EXTERNAL-README.md: documentacao 3105/kernel/bad_query ausente")
    builddoc_path = root / "BUILD-EXTERNAL.md"
    builddoc = builddoc_path.read_text(encoding="utf-8", errors="replace") if builddoc_path.is_file() else ""
    report.check("3105" in builddoc,
                 "BUILD-EXTERNAL.md: atribuicao 3105 ausente")
    origin_docs = [("THIRD_PARTY_NOTICES.md", third), ("kexploit/NOTICE.md", notice),
                   ("kexploit/PORT-NOTES.md", port), ("exploit/PROVENANCE.md", prov),
                   ("EXTERNAL-README.md", readme), ("BUILD-EXTERNAL.md", builddoc),
                   ("build.sh", bsh), ("EXKernelExploit.h", kh), ("EXKernelExploit.m", kernel_m)]
    bad_origin = [rel for rel, txt in origin_docs if mentions_3106_as_origin(txt)]
    report.check(not bad_origin,
                 f"atribuicao 3105-only: 3106 ainda citado como origem em {bad_origin}")


def check_ui_task38(root: Path, report: Report) -> None:
    """Task-38 (1.0.7): textos sem 'verificado', X dentro do card, toggles no titulo, hooks de smoke."""
    ui = {}
    for pth in root.glob("EX*.m"):
        ui[pth.name] = pth.read_text(encoding="utf-8", errors="replace")
    ui_visible = ("EXSuccessModal.m", "EXFunctionCardView.m", "EXAccountViewController.m",
                  "EXHomeViewController.m", "EXTheme.m", "EXMainTabController.m",
                  "EXRootController.m", "EXLoginViewController.m", "EXBackgroundView.m")
    all_ui = "\n".join(text for name, text in ui.items() if name in ui_visible)
    old = ("ARQUIVO VERIFICADO", "Injetada e verificada", "Ativa, injetada e verificada",
           "foi injetado e verificado", "restaurado e verificado")
    found = [p for p in old if p in all_ui]
    report.check(not found, f"task-38: textos antigos ainda visiveis na UI: {found}")
    modal = ui.get("EXSuccessModal.m", "")
    report.check("foi injetado no Free Fire" in modal and "O arquivo original foi restaurado." in modal,
                 "task-38: bodies novos do modal ausentes")
    card = ui.get("EXFunctionCardView.m", "")
    account = ui.get("EXAccountViewController.m", "")
    report.check('exPlainText = @"Injetada"' in card or '@"Injetada"' in card,
                 "task-38: EXFunctionCardView deve mostrar 'Injetada'")
    report.check('sub = @"Injetada"' in account or '@"Injetada"' in account,
                 "task-38: Conta deve mostrar 'Injetada'")
    # task-77: o modal de sucesso virou NOTIFICAÇÃO in-app no topo (sem X/cartão modal).
    report.check("_xButton" not in modal and "xmark" not in modal
                 and "EXNotificationBanner sharedBanner" in modal,
                 "task-38/77: EXSuccessModal deve ser a notificação in-app (sem X/cartão modal antigo)")
    report.check(re.search(r'_toggle\.centerYAnchor\s+constraintEqualToAnchor:self\.centerYAnchor', card) is not None
                 and re.search(r'_toggle\.centerYAnchor\s+constraintEqualToAnchor:_(?:nameLabel|iconTile)\.centerYAnchor', card) is None,
                 "task-38/atual: toggle deve ficar centralizado no card (centerY == self.centerY)")
    home = ui.get("EXHomeViewController.m", "")
    report.check("EX_DEBUG_MODAL" in home and "home-bottom" in home
                 and home.count("ex_debugHooksIfNeeded") >= 2,
                 "task-38: hooks de smoke (EX_DEBUG_MODAL/home-bottom) ausentes no Home")
    report.check("injected" in home and "restored" in home and '@"HS ALTO"' in home,
                 "task-38: hook EX_DEBUG_MODAL deve aceitar injected/restored e nome fake")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace") if (root / "BUILD-EXTERNAL.md").is_file() else ""
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace") if (root / "EXTERNAL-README.md").is_file() else ""
    report.check("EXAccessViewController" in builddoc and "EXAccessViewController" in readme
                 and "WQAccessGrantPolicy" in builddoc and "5.1.7" in builddoc and "5.1.8" in builddoc,
                 "docs 1.0.9: falta overlay/Login/worse_query no BUILD/README (5.1.7/5.1.8)")


def check_backup_task39(root: Path, report: Report) -> None:
    """Task-39: baseline no primeiro acesso, backup completo do container/manifest, restore so assetindexer."""
    inj_h = (root / "EXInjector.h").read_text(encoding="utf-8", errors="replace") if (root / "EXInjector.h").is_file() else ""
    inj_m = (root / "EXInjector.m").read_text(encoding="utf-8", errors="replace") if (root / "EXInjector.m").is_file() else ""
    report.check(all(sym in inj_h for sym in (
        "containerBackupState", "containerBackupStatusText", "containerBackupDiagnostic",
        "containerBackupManifestPath", "restoreContainerBackupWithError", "lastBaselineDiagnostic")),
        "EXInjector.h: API de backup do container/baseline ausente")
    report.check(all(sym in inj_m for sym in (
        'EXContainerBackupFolderName = @"container"', 'EXContainerBackupManifestName = @"manifest.json"',
        'EXContainerBackupStagingFolderName = @"container.staging"', "assetindexer_original_sha1")),
        "EXInjector.m: layout backup/container/{manifest.json,files}, staging ou assetindexer_original_sha1 ausente")
    report.check("NSFileSystemFreeSize" in inj_m and "EXContainerBackupMinReserveBytes" in inj_m
                 and "128ULL * 1024ULL * 1024ULL" in inj_m,
                 "EXInjector.m: checagem de espaco livre (128MiB/10%) ausente")
    report.check("EXContainerBackupQueue" in inj_m and "dispatch_async(EXContainerBackupQueue()" in inj_m,
                 "EXInjector.m: backup do container deve rodar em queue dedicada")
    report.check("archive" in inj_m and "assetindexer_original_sha1" in inj_m and "completed" in inj_m,
                 "EXInjector.m: archive/manifest de conclusao incompletos")
    report.check(all(k in inj_m for k in ('@"copied_bytes"', '@"assetindexer_target"',
                                           '@"assetindexer_original_sha1"', '@"excluded"',
                                           '@"completed"', '@"container_path"',
                                           '@"file_count"', '@"total_bytes"')),
                 "EXInjector.m: manifest do container sem copied_bytes/assetindexer_target/excluded/etc.")
    all_m = "\n".join(p.read_text(encoding="utf-8", errors="replace") for p in root.glob("EX*.m"))
    report.check(all_m.count("restoreContainerBackupWithError") == 1
                 and "[self restoreContainerBackupWithError" not in all_m,
                 "task-39: restoreContainerBackupWithError deve existir mas NAO ser chamado (restore so assetindexer)")
    report.check("#if EXTERNAL_SIMULATOR" in inj_m and "no real container in the simulator" in inj_m,
                 "task-39: backup do container deve ser no-op no simulador/mock")
    report.check("_syncEnsureBaselineBackupForTarget" in inj_m
                 and "baseline criado no primeiro acesso" in inj_m and "backup reutilizado" in inj_m,
                 "task-39: baseline do primeiro acesso/reuso nao implementados")
    report.check("baseline validado" in inj_m or "backup reutilizado no apply" in inj_m,
                 "task-39: apply deve reutilizar o baseline validado")
    acct = (root / "EXAccountViewController.m").read_text(encoding="utf-8", errors="replace") if (root / "EXAccountViewController.m").is_file() else ""
    report.check("containerBackupStatusText" in acct and "containerBackupDiagnostic" in acct
                 and "ex_scheduleContainerBackupRefreshIfNeeded" in acct,
                 "task-39: Conta deve mostrar status/diagnostico do backup do container")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace") if (root / "BUILD-EXTERNAL.md").is_file() else ""
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace") if (root / "EXTERNAL-README.md").is_file() else ""
    report.check(all(t in builddoc for t in ("backup/container", "copied_bytes", "container.staging",
                                             "restoreContainerBackupWithError", "assetindexer_original_sha1")),
                 "BUILD-EXTERNAL: §5.1.4 backup do container/manifest incompleto")
    report.check("backup/container" in readme and "1.0.8" in readme,
                 "EXTERNAL-README: backup do container/versao 1.0.8 ausente")


def check_badquery_task40(root: Path, report: Report) -> None:
    """Task-40: probe root grant -4 -> MHA-C2 -> bad_query_list -> Failed (sem 'fora de 26')."""
    pp = root / "EXBadQueryProbePolicy.h"
    bq_path = root / "EXBadQuery.m"
    inj_path = root / "EXInjector.m"
    pp_txt = pp.read_text(encoding="utf-8", errors="replace") if pp.is_file() else ""
    bq = bq_path.read_text(encoding="utf-8", errors="replace") if bq_path.is_file() else ""
    inj = inj_path.read_text(encoding="utf-8", errors="replace") if inj_path.is_file() else ""
    acct = (root / "EXAccountViewController.m").read_text(encoding="utf-8", errors="replace") if (root / "EXAccountViewController.m").is_file() else ""
    report.check(pp.is_file() and all(x in pp_txt for x in (
        "EXBadQueryProbeOutcomeRootGrant", "EXBadQueryProbeOutcomeMHA",
        "EXBadQueryProbeOutcomeList", "EXBadQueryProbeOutcomeFailed",
        "ex_bad_query_probe_outcome")),
        "task-40: EXBadQueryProbePolicy.h/decision table ausente")
    report.check("#import <Foundation" not in pp_txt and "#import <UIKit" not in pp_txt
                 and "#include <Foundation" not in pp_txt and "#include <UIKit" not in pp_txt,
                 "task-40: EXBadQueryProbePolicy.h deve ser C puro (sem Foundation/UIKit)")
    report.check('#import "EXBadQueryProbePolicy.h"' in bq and '#import "EXMHA.h"' in bq,
                 "task-40: EXBadQuery.m deve incluir EXBadQueryProbePolicy.h e EXMHA.h")
    start = bq.find("+ (BOOL)probe")
    end = bq.find("+ (BOOL)tryActivateViaMHAWithReason")
    block = bq[start:end] if start >= 0 and end > start else ""
    i_root = block.find("grantPath:EXBadQueryAppDataRoot")
    i_mha = block.find("resolveGameContainerPath")
    i_list = block.find("EXBadQueryRawListChildren")
    i_fail = block.find("noteFailedWithDiagnostic")
    report.check(i_root >= 0 and i_mha > i_root and i_list > i_mha and i_fail > i_list,
                 "task-40: probe deve tentar root grant -> MHA-C2 -> bad_query_list -> so' entao Failed")
    report.check("bad_query ativo via MHA-C2 (root grant handle" in block
                 and "bad_query ativo via bad_query_list (root grant handle" in block
                 and "bad_query falhou no probe: root grant handle" in block
                 and "MHA-C2" in block and "bad_query_list" in block,
                 "task-40: diagnosticos novos do probe (MHA/list/root) ausentes")
    report.check("iOS fora de 26" not in block and "fora de 26.0" not in block,
                 "task-40: probe nao pode dizer 'fora de 26.0-26.6.1' quando root grant falha em 26")
    report.check("EXBadQueryMarkActive" in bq and "sBQState = EXBadQueryStateActive" in bq,
                 "task-40: EXBadQueryMarkActive deve marcar EXBadQueryStateActive")
    report.check("EXBadQueryRawListChildren" in bq and "EXBQListRaw" in bq
                 and "EXBadQueryDynamicMaxInode" in bq,
                 "task-40: fallback bad_query_list (EXBQListRaw/DynamicMaxInode) ausente")
    report.check("tryActivateViaMHAWithReason" in (root / "EXBadQuery.h").read_text(encoding="utf-8", errors="replace")
                 and "+ (BOOL)tryActivateViaMHAWithReason" in bq,
                 "task-40: tryActivateViaMHAWithReason ausente no header/impl")
    report.check("EXBadQueryReadPOSIX" in bq and "EXBadQueryRawListChildren" in bq
                 and "findGameContainerPath" in bq,
                 "task-40: findGameContainerPath/metadata POSIX fallback ausente")
    report.check("tryActivateViaMHAWithReason" in inj and "EXMHA isSupported" in inj and "EXMHA isActive" in inj,
                 "task-40: EXInjector deve retentar MHA quando probe Failed e MHA disponivel")
    report.check("EXPathIsGameContainer" in inj and "EX_syncReadPath" in inj,
                 "task-40: EXPathIsGameContainer/worse_query metadata fallback ausente")
    report.check("EXBadQuery lastDiagnostic" in acct or "lastDiagnostic" in acct and "bad_query:" in acct,
                 "task-40: Conta deve mostrar EXBadQuery lastDiagnostic")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace") if (root / "BUILD-EXTERNAL.md").is_file() else ""
    report.check("EXBadQueryProbePolicy" in builddoc and "root grant" in builddoc and "bad_query_list" in builddoc,
                 "task-40: BUILD-EXTERNAL deve documentar probe root grant -4/MHA-C2/bad_query_list")


def check_login_task42(root: Path, report: Report) -> None:
    """Task-42: Login P0 button nao pode esticar (height 54; tightBottom < 750)."""
    path = root / "EXLoginViewController.m"
    text = path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""
    report.check(re.search(r'_loginButton\.heightAnchor\s+constraintEqualToConstant:\s*54(?:\.0)?', text) is not None,
                 "task-42: _loginButton deve ter heightAnchor == 54 (P0 do botao gigante)")
    code = objc_code_lines(text)
    report.check("_cardCenterYConstraint" in code and "viewDidLayoutSubviews" in code
                 and re.search(r'center\s*=\s*brandBottom\s*\+\s*\(\s*frameHeight\s*-\s*brandBottom\s*\)\s*/\s*2\.0', code) is not None
                 and re.search(r'minimumCenter\s*=\s*brandBottom\s*\+\s*24\.0\s*\+\s*cardHeight\s*/\s*2\.0', code) is not None,
                 "task-42/P1: Login deve centralizar _cardCenterYConstraint no frame visivel (brandBottom + (frameHeight-brandBottom)/2, clamp 24+cardHeight/2)")
    report.check("contentHeightEqual" not in code and "tightBottom" not in code and "_stageView" not in code,
                 "task-42/P1: Login nao deve voltar ao layout antigo (contentHeightEqual/tightBottom/_stageView)")
    report.check("_scrollView.contentInset = UIEdgeInsetsZero" in code
                 and "_scrollView.contentOffset" in code,
                 "task-42/P1: Login deve resetar contentInset/contentOffset no viewDidLayoutSubviews")


def check_worse_query_task43(root: Path, report: Report) -> None:
    """Task-43: worse_query iOS 26.7+/27 (flags, lstat nao-fatal, CM index, diagnostico)."""
    gp = root / "WQAccessGrantPolicy.h"
    wa_p = root / "WQAccess.m"
    wh_p = root / "WQAccess.h"
    inj_p = root / "EXInjector.m"
    dev_p = root / "EXDeviceInfo.m"
    devh_p = root / "EXDeviceInfo.h"
    acct_p = root / "EXAccountViewController.m"
    gp_t = gp.read_text(encoding="utf-8", errors="replace") if gp.is_file() else ""
    wa = wa_p.read_text(encoding="utf-8", errors="replace") if wa_p.is_file() else ""
    wh = wh_p.read_text(encoding="utf-8", errors="replace") if wh_p.is_file() else ""
    inj = inj_p.read_text(encoding="utf-8", errors="replace") if inj_p.is_file() else ""
    dev = dev_p.read_text(encoding="utf-8", errors="replace") if dev_p.is_file() else ""
    devh = devh_p.read_text(encoding="utf-8", errors="replace") if devh_p.is_file() else ""
    acct = acct_p.read_text(encoding="utf-8", errors="replace") if acct_p.is_file() else ""
    report.check(gp.is_file() and all(x in gp_t for x in (
        "WQGrantFlagCandidates", "WQ_GRANT_FLAG_CANDIDATE_COUNT 6", "wq_grant_plan",
        "0x0000008000000000ULL", "0x0000000800000000ULL", "0x0000004000000000ULL",
        "0x0000001000000000ULL", "0x0000000000000000ULL", "0x0000008100000000ULL",
        "Gester")),
        "task-43/task-45: WQAccessGrantPolicy.h/6 flag candidates (3106 + Gester)/wq_grant_plan ausente")
    report.check("#import <Foundation" not in gp_t and "#import <UIKit" not in gp_t,
                 "task-43: WQAccessGrantPolicy.h deve ser C puro")
    report.check(all(x in wh for x in (
        "wq_container_identifier_map", "wq_container_paths_for_identifier",
        "wq_container_path_has_identifier", "wq_container_index_cached_count",
        "wq_worse_query_diagnostic")),
        "task-43: APIs publicas do indice CM/worse_query ausentes no WQAccess.h")
    report.check("wq_grant_plan(ctx)" in wa and "WQGrantFlagCandidates[flagIndex]" in wa
                 and "wq_grant_token_needs_stat_after_query" in wa
                 and "seguindo para o worse_query" in wa,
                 "task-43: wq_grant_plan/flags/lstat nao-fatal ausentes em WQAccess.m")
    report.check("wq.preferredQueryFlags.v" in wa and "wq_preferred_flags_key" in wa,
                 "task-43: preferencia aprendida wq.preferredQueryFlags.v<major>.<build> ausente")
    enum_fn = wa.find("void wq_enumerate_invalidate(void)")
    reset_fn = wa.find("BOOL wq_reset_access_cache(")
    report.check(enum_fn >= 0 and "wq_label_caches_invalidate" in wa[enum_fn:enum_fn + 700]
                 and reset_fn >= 0 and "wq_label_caches_invalidate" in wa[reset_fn:reset_fn + 2500],
                 "task-43: wq_enumerate_invalidate/wq_reset_access_cache devem invalidar o indice CM")
    i_idx = inj.find("wq_container_paths_for_identifier(EXGameBundleID)")
    i_ls = inj.find("wq_ls_container_paths(")
    report.check(i_idx >= 0 and i_ls > i_idx and "indice do ContainerManager" in inj,
                 "task-43: EXInjector deve consultar wq_container_paths_for_identifier ANTES de wq_ls_container_paths")
    report.check("wq_container_path_has_identifier(path, EXGameBundleID)" in inj
                 and "wq_worse_query_diagnostic()" in inj,
                 "task-43: EXPathIsGameContainer/EXInjector devem usar o indice CM e o diagnostico worse_query")
    report.check("worseQueryDiagnosticText" in devh and "worseQueryDiagnosticText" in dev
                 and "wq_worse_query_diagnostic" in dev,
                 "task-43: EXDeviceInfo.worseQueryDiagnosticText ausente")
    report.check("worseQueryDiagnosticText" in acct and "worse_query" in acct,
                 "task-43: Conta deve mostrar o diagnostico worse_query (rodape/Copiar diagnostico)")
    dp = root / "EXContainerDiscoveryPolicy.h"
    dp_t = dp.read_text(encoding="utf-8", errors="replace") if dp.is_file() else ""
    report.check(dp.is_file() and all(x in dp_t for x in (
        "ex_is_application_container_path", "ex_discovery_source_order", "EXDiscoverySourceIndex"))
        and "#import <Foundation" not in dp_t,
        "task-43: EXContainerDiscoveryPolicy.h (C puro, indice CM primeiro) ausente")
    report.check("ex_is_application_container_path" in inj,
                 "task-43: EXInjector deve validar candidatos do indice com ex_is_application_container_path")
    # task-45 (1.0.12): instrumentacao de campo + retry do indice CM + path-only
    report.check("wq_diag_set(@\"appgroup\"" in wa
                 and "entitled=%@ chosen=%@ root=%@ src=%@" in wa
                 and "wq_diag_set(@\"cm\"" in wa
                 and "retry(flags=0x100000000,part=0):" in wa
                 and "wq_diag_set(@\"last_grant\"" in wa
                 and "wq_diag_set(@\"token\"" in wa
                 and "\" | appgroup: %@\"" in wa and "\" | cm: %@\"" in wa and "\" | last_grant: %@\"" in wa,
                 "task-45: instrumentacao appgroup/CM/last_grant ausente em WQAccess.m")
    report.check("MHA-C2: isSupported=YES attempted=%@ active=%@ diag=%@" in inj
                 and "MHA-C2: isSupported=NO attempted=NO active=NO" in inj,
                 "task-45: diagnostico MHA-C2 isSupported/attempted ausente em EXInjector.m")
    report.check("backup do container copiado via MHA-C2 (fallback)" in inj,
                 "task-45: fallback de backup MHA-C2 ausente em EXInjector.m")


def check_bypass_task47(root: Path, report: Report) -> None:
    """Task-47 (1.1.0) + task-49 (1.2.0): aba BYPASS independente.

    Contrato: base URL default VAZIA ("EM PREPARAÇÃO", estado "em preparação")
    com o host final
    https://proxyios.online + paths /bypass/* (serviço NOVO/isolado do Proxy
    Remote; sem /api/external/keys); endpoints /bypass/{ca,profile,hours,status}
    + /bypass/roots (task-49: um perfil com as 2 CAs raiz); horas 1-48 default 2
    com auto-save (450 ms) e fallback local; token X-Bypass-Token / ?token=
    (Safari); sem UIAlertController no BYPASS; sem /api/external ou domínio
    antigo. O VPN (NEVPNManager/IKEv2) é coberto por check_bypass_vpn_task49.
    """
    bh = root / "EXBypassViewController.h"
    bm = root / "EXBypassViewController.m"
    mt = root / "EXMainTabController.m"
    b = bm.read_text(encoding="utf-8", errors="replace") if bm.is_file() else ""
    h = bh.read_text(encoding="utf-8", errors="replace") if bh.is_file() else ""
    tab = mt.read_text(encoding="utf-8", errors="replace") if mt.is_file() else ""
    # código sem linhas de comentário // (os comentários podem citar o que é proibido)
    code = "\n".join(ln for ln in b.splitlines() if not ln.lstrip().startswith("//"))
    hcode = "\n".join(ln for ln in h.splitlines() if not ln.lstrip().startswith("//"))
    tabcode = "\n".join(ln for ln in tab.splitlines() if not ln.lstrip().startswith("//"))
    report.check(bh.is_file() and bm.is_file(),
                 "task-47: EXBypassViewController.h/.m ausentes")
    report.check('EXBypassServiceBaseURL = @""' in code
                 and "proxyios.online" in b and "/bypass/" in b
                 and "sslip" not in b.lower() and "179.199.158.184" not in b,
                 "task-47: base default deve ser vazia e o host final proxyios.online (/bypass/*) ficar em comentário/constante")
    report.check(all(x in code or x in hcode for x in (
                 "EXBypassServiceBaseURL", "EXBypassServiceToken",
                 "EXBypassCAPath", "EXBypassProfilePath", "EXBypassRootsPath",
                 "EXBypassHoursPath", "EXBypassStatusPath")),
                 "task-47: constantes públicas da aba BYPASS ausentes no header/impl")
    report.check(all(x in code for x in (
                 '"/bypass/ca"', '"/bypass/profile"', '"/bypass/hours"',
                 '"/bypass/status"', '"/bypass/roots"')),
                 "task-47/task-49: paths /bypass/{ca,profile,hours,status,roots} ausentes")
    report.check("EX_BYPASS_BASE_URL" in code and "EX_BypassBaseURL" in code
                 and "EX_BYPASS_TOKEN" in code and "EX_BypassToken" in code,
                 "task-47: overrides env/Info EX_BYPASS_BASE_URL/EX_BypassBaseURL e token ausentes")
    report.check("api/external" not in code and "remotebypass" not in code.lower()
                 and "bypass.proxyios.online" not in b and "sslip" not in b.lower(),
                 "task-47: BYPASS não pode usar /api/external, Proxy Remote, remotebypass ou subdomínio antigo")
    report.check("ex_openServicePath:EXBypassRootsPath" in code
                 and "EXBypassRootsPath" in hcode,
                 "task-47/task-49: botão Baixar certificado deve abrir /bypass/roots no Safari (um perfil com as 2 CAs)")
    report.check("UIAlertController" not in code and "UIAlertController" not in hcode,
                 "task-47: aba BYPASS não deve usar UIAlertController (avisos/erros inline)")
    report.check("X-Bypass-Token" in code and "?token=%@" in code
                 and "stringByAddingPercentEncodingWithAllowedCharacters" in code,
                 "task-47: token X-Bypass-Token / ?token= url-encoded ausentes")
    report.check("openURL:" in code and "UIApplication sharedApplication" in code
                 and 'isEqualToString:@"https"' in code and 'hasPrefix:@"https://"' in code,
                 "task-47: CA/perfil devem abrir no Safari via openURL https (e rejeitar http)")
    report.check("ephemeralSessionConfiguration" in code
                 and "timeoutIntervalForRequest" in code and "EXBypassRequestTimeout" in code
                 and "EXBypassResourceTimeout" in code and "NSURLSession" in code,
                 "task-47: cliente HTTP deve ser NSURLSession ephemeral com timeouts curtos")
    report.check(all(x in code for x in (
                 '"ca_ready"', '"profile_ready"', '"vpn_ready"', '"auth_required"',
                 '"min_hours"', '"max_hours"', '"service"', '"hours"')),
                 "task-47: contrato do /bypass/status/hours (readiness/auth/limites) não parseado")
    report.check("EXBypassHoursDebounce" in code and "dispatch_after" in code
                 and "_saveGeneration" in code and "EXBypassLocalHoursKey" in code
                 and "NSUserDefaults" in code,
                 "task-47: auto-save 450 ms + fallback local de horas (EXBypassHoursLocal) ausente")
    report.check("EXBypassViewController" in tab
                 and 'initWithSymbol:@"clock" title:@"BYPASS"' in tab
                 and "_pages = @[home, bypass, account];" in tab
                 and "_buttons = @[homeButton, bypassButton, accountButton];" in tab
                 and "EX_DEBUG_SCREEN" in tab,
                 "task-47: MainTab deve ter Início · BYPASS · Conta (BYPASS índice 1) com ícone clock")
    report.check("BYPASS" in tab and "EXBypassViewController" in tabcode,
                 "task-47: EXMainTabController sem a terceira aba BYPASS")
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")
    report.check("BYPASS" in readme and "proxyios.online" in readme and "/bypass/" in readme
                 and "EXBypassViewController" in readme,
                 "task-47: EXTERNAL-README sem a seção/contrato da aba BYPASS")
    report.check("BYPASS" in builddoc and "proxyios.online" in builddoc and "/bypass/" in builddoc,
                 "task-47: BUILD-EXTERNAL sem a seção técnica da aba BYPASS")


def check_bypass_vpn_task49(root: Path, report: Report) -> None:
    """Task-49 (1.2.0): BYPASS v2 — NEVPNManager/IKEv2 (Conectar→liga; Desconectar
    vermelho), /bypass/roots (um perfil com as 2 CAs raiz), estado real da VPN
    independente do /bypass/status, entitlement + NetworkExtension no build.

    Decisão do lead: NÃO usar SecPKCS12Import/Keychain — identityData +
    identityDataPassword (NEVPNProtocol.h) direto no NEVPNProtocolIKEv2.
    """
    vh = root / "EXBypassVPNManager.h"
    vm = root / "EXBypassVPNManager.m"
    vh_t = vh.read_text(encoding="utf-8", errors="replace") if vh.is_file() else ""
    vm_t = vm.read_text(encoding="utf-8", errors="replace") if vm.is_file() else ""
    vm_code = "\n".join(ln for ln in vm_t.splitlines() if not ln.lstrip().startswith("//"))
    bm = (root / "EXBypassViewController.m").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXBypassViewController.m").is_file() else ""
    bm_code = "\n".join(ln for ln in bm.splitlines() if not ln.lstrip().startswith("//"))
    theme_h = (root / "EXTheme.h").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXTheme.h").is_file() else ""
    bsh = (root / "build.sh").read_text(encoding="utf-8", errors="replace") \
        if (root / "build.sh").is_file() else ""
    sim = (root / "scripts" / "build_simulator.sh").read_text(encoding="utf-8", errors="replace") \
        if (root / "scripts" / "build_simulator.sh").is_file() else ""
    ent = (root / "entitlements-trollstore.plist").read_text(encoding="utf-8", errors="replace") \
        if (root / "entitlements-trollstore.plist").is_file() else ""

    report.check(vh.is_file() and vm.is_file(),
                 "task-49: EXBypassVPNManager.h/.m ausentes")
    report.check(all(x in vh_t for x in (
                 "EXBypassVPNStateUnknown", "EXBypassVPNStateDisconnected",
                 "EXBypassVPNStateConnecting", "EXBypassVPNStateConnected",
                 "EXBypassVPNStateDisconnecting", "EXBypassVPNStateFailed",
                 "EXBypassVPNStateReasserting", "EXBypassVPNStateUnavailable",
                 "EXBypassVPNStateDidChangeNotification", "sharedManager",
                 "connectWithBaseURL:", "disconnectWithCompletion:",
                 "refreshState", "lastErrorText")),
                 "task-49: API pública do EXBypassVPNManager (estados/notificação/connect/disconnect) incompleta")
    report.check(all(x in vm_code for x in (
                 "NEVPNProtocolIKEv2", "NEVPNManager", "identityData", "identityDataPassword",
                 "NEVPNIKEAuthenticationMethodCertificate",
                 "serverCertificateIssuerCommonName", "serverCertificateCommonName",
                 "localIdentifier", "remoteIdentifier", "serverAddress",
                 "NEVPNIKEv2DeadPeerDetectionRateHigh", "enablePFS",
                 "useExtendedAuthentication", "NEVPNIKEv2EncryptionAlgorithmAES256",
                 "NEVPNIKEv2IntegrityAlgorithmSHA256", "lifetimeMinutes",
                 "loadFromPreferencesWithCompletionHandler",
                 "saveToPreferencesWithCompletionHandler",
                 "startVPNTunnelAndReturnError", "stopVPNTunnel",
                 "onDemandEnabled = NO", "NEVPNStatusDidChangeNotification")),
                 "task-49: EXBypassVPNManager não configura IKEv2/NEVPNManager (campos/start/stop/status) como o contrato")
    report.check("SecPKCS12Import" not in vm_code and "identityReference" not in vm_code
                 and "SecItemAdd" not in vm_code,
                 "task-49: usar identityData/identityDataPassword direto (lead) e não SecPKCS12Import/Keychain")
    report.check("com.apple.security.pkcs12" in vm_code and "com.apple.vpn.managed" in vm_code
                 and "NSPropertyListSerialization" in vm_code
                 and "com.apple.security.pkcs12" in vm_code,
                 "task-49: parse do /bypass/profile (plist: PKCS#12 + com.apple.vpn.managed) ausente")
    report.check("X-Bypass-Token" in vm_code and '"/bypass/profile"' in vm_code
                 and "TARGET_OS_SIMULATOR" in vm_code and "EXBypassVPNStateUnavailable" in vm_code,
                 "task-49: download em memória com X-Bypass-Token e fallback de simulador ausentes")
    report.check(all(x in bm_code for x in (
                 "EXBypassVPNManager", "EXBypassVPNStateDidChangeNotification",
                 "EXActionButtonStyleDestructive", "connectWithBaseURL:_baseURL token:_token",
                 "disconnectWithCompletion:", "EXBypassRootsPath",
                 "ex_openServicePath:EXBypassRootsPath", "_lastVPNState")),
                 "task-49: UI deve usar EXBypassVPNManager, botão Destructive/Desconectar, /bypass/roots e estado VPN real")
    report.check("EXBypassVPNStateConnected" in bm_code and "EXBypassVPNStateConnecting" in bm_code
                 and "EXBypassVPNStateDisconnecting" in bm_code,
                 "task-49: UI não mapeia Connected/Connecting/Disconnecting para o botão vermelho/estados")
    report.check("UIAlertController" not in bm_code,
                 "task-49: BYPASS continua sem UIAlertController (erros de VPN inline)")
    report.check("EXActionButtonStyleDestructive" in theme_h and "danger" in theme_h,
                 "task-49: EXTheme sem EXActionButtonStyleDestructive/danger (botão Desconectar vermelho)")
    report.check("-framework NetworkExtension" in bsh and "-framework NetworkExtension" in sim,
                 "task-49: build.sh e scripts/build_simulator.sh devem linkar -framework NetworkExtension")
    report.check("com.apple.developer.networking.vpn.api" in ent and "allow-vpn" in ent,
                 "task-49: entitlements-trollstore.plist sem com.apple.developer.networking.vpn.api=[allow-vpn]")
    report.check("networking.vpn.api" not in (
                 (root / "entitlements.plist").read_text(encoding="utf-8", errors="replace")
                 if (root / "entitlements.plist").is_file() else "")
                 and "networking.vpn.api" not in (
                 (root / "entitlements-hotd0g.plist").read_text(encoding="utf-8", errors="replace")
                 if (root / "entitlements-hotd0g.plist").is_file() else ""),
                 "task-49: default/hotd0g (perfis sem Personal VPN) devem ficar sem o entitlement allow-vpn; o .tipa TrollStore o carrega")
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")
    report.check(all(x in readme for x in (
                 "BYPASS v2", "EXBypassVPNManager", "NEVPNManager", "/bypass/roots",
                 "identityData", "Desconectar", "1.2.0")),
                 "task-49: EXTERNAL-README sem a seção BYPASS v2/NEVPNManager/roots")
    report.check(all(x in builddoc for x in (
                 "task-49", "EXBypassVPNManager", "NEVPNManager", "/bypass/roots",
                 "allow-vpn", "NetworkExtension")),
                 "task-49: BUILD-EXTERNAL sem a seção técnica do BYPASS v2")


def check_write_diag_task50(root: Path, report: Report) -> None:
    """task-50 (campo 1.2.0/16, iOS 26.7.1): falha de escrita do assetindexer.

    O wq_write falhava com errno só no wq_log e a UI mostrava a mensagem
    genérica. O diagnóstico real (writeError/etapa/rota/resultado) agora vai
    para lastWriteDiagnostic/EXSession, rodapé da Conta e "Copiar diagnóstico";
    as mensagens de erro incluem o Detalhe; EX_syncWritePath tenta MHA-C2 como
    fallback secundário (só após wq_write falhar, suportado e ainda não ativo,
    sem mascarar o erro original). O fix primário de write probe é em
    WQAccess (ios26-3106) e é coberto pelos testes dele.
    """
    inj_h = (root / "EXInjector.h").read_text(encoding="utf-8", errors="replace")
    inj = (root / "EXInjector.m").read_text(encoding="utf-8", errors="replace")
    ses_h = (root / "EXSession.h").read_text(encoding="utf-8", errors="replace")
    ses = (root / "EXSession.m").read_text(encoding="utf-8", errors="replace")
    acct = (root / "EXAccountViewController.m").read_text(encoding="utf-8", errors="replace")

    def body(src: str, marker: str) -> str:
        start = src.find(marker)
        if start < 0:
            return ""
        end = src.find("\n}\n", start)
        return src[start:end + 3] if end > start else ""

    apply_body = body(inj, "- (NSError *)_syncApplyFunction:(EXFunctionInfo *)function token:(NSString *)token")
    restore_body = body(inj, "- (NSError *)_syncRestoreOriginalForAsset:(nullable EXAssetInfo *)activeAsset")
    write_body = body(inj, "static BOOL EX_syncWritePath(NSString *path, NSData *data, NSString *_Nullable *_Nullable errorText)")

    report.check("lastWriteDiagnostic" in inj_h and "writeError=" in inj_h,
                 "task-50: EXInjector.h sem lastWriteDiagnostic (writeError/etapa/rota)")
    report.check("lastWriteDiagnostic" in inj and "ex_recordWriteDiagnosticForStage" in inj
                 and 'writeError=%@ resultado=%@' in inj
                 and "targetPath.lastPathComponent" in inj
                 and "wq_write_grant_diagnostic" in inj and "writeGrant=%@" in inj,
                 "task-50: EXInjector sem gravação do diagnóstico real (basename, writeError/resultado)")
    report.check(apply_body.count('ex_recordWriteDiagnosticForStage:@"apply"') == 3
                 and all(f'result:@"{r}"' in apply_body for r in ("alvo_intacto", "restaurado", "rollback_falhou"))
                 and apply_body.count('EXWriteFailureDetailSuffix(writeError, @"apply", route') == 3
                 and "rollbackWriteError" in apply_body
                 and "self.lastWriteDiagnostic = nil;" in apply_body,
                 "task-50: apply deve registrar writeError/resultado e anexar Detalhe às 3 falhas de escrita")
    report.check(restore_body.count('ex_recordWriteDiagnosticForStage:@"restore"') == 3
                 and all(f'result:@"{r}"' in restore_body for r in ("alvo_intacto", "estado_anterior_mantido", "rollback_falhou"))
                 and restore_body.count('EXWriteFailureDetailSuffix(writeError, @"restore", route') == 3
                 and "rollbackWriteError" in restore_body
                 and "self.lastWriteDiagnostic = nil;" in restore_body,
                 "task-50: restore deve registrar writeError/resultado e anexar Detalhe às 3 falhas de escrita")
    report.check("Detalhe: %@" in inj and "etapa=%@; rota=%@" in inj
                 and "wq_write falhou em %@: %@" in inj,
                 "task-50: Detalhe do errno nas mensagens / log do wq_write ausentes")
    report.check("lastWriteDiagnostic" in ses_h
                 and "return [EXInjector sharedInjector].lastWriteDiagnostic;" in ses,
                 "task-50: EXSession deve encaminhar lastWriteDiagnostic")
    report.check("session.lastWriteDiagnostic" in acct
                 and 'foot = [foot stringByAppendingFormat:@"\\n\\n%@", session.lastWriteDiagnostic];' in acct
                 and '[text appendFormat:@"%@\\n", session.lastWriteDiagnostic];' in acct,
                 "task-50: Conta deve mostrar lastWriteDiagnostic no rodapé e em Copiar diagnóstico")
    # Fallback secundário MHA-C2 em EX_syncWritePath.
    i_wq = write_body.find("if (wq_write(path, data, &primaryError)) return YES;")
    i_mha = write_body.find("if ([EXMHA isSupported] && ![EXMHA isActive])")
    i_resolve = write_body.find("NSString *mhaContainer = [EXMHA resolveGameContainerPath];")
    i_direct = write_body.find("if ([data writeToFile:path options:0 error:&error])", max(i_resolve, 0))
    report.check(i_wq >= 0 and i_mha > i_wq and i_resolve > i_mha and i_direct > i_resolve,
                 "task-50: fallback MHA-C2 deve vir só depois do wq_write e tentar resolve+escrita direta")
    report.check("EXKernelExploit isActive" in write_body[:max(i_wq, 0)]
                 and "EXBadQuery isActive" in write_body[:max(i_wq, 0)],
                 "task-50: rotas kernel/bad_query devem sair antes do fallback MHA-C2")
    report.check("primaryError ?: @\"wq_write falhou\"" in write_body
                 and "fallback MHA-C2: %@" in write_body
                 and "fallback MHA-C2 não ativou o container" in write_body
                 and "directError" in write_body,
                 "task-50: fallback MHA-C2 não deve mascarar o erro original do wq_write")
    report.check((root / "tests" / "test_external_ios_write_diag.py").is_file(),
                 "task-50: tests/test_external_ios_write_diag.py ausente")
    wqh = (root / "WQAccess.h").read_text(encoding="utf-8", errors="replace")
    wqm = (root / "WQAccess.m").read_text(encoding="utf-8", errors="replace")
    wqs = (root / "WQAccessSafety.h").read_text(encoding="utf-8", errors="replace")
    report.check("BOOL wq_grant_write(NSString *path);" in wqh
                 and "NSString *wq_write_grant_diagnostic(void);" in wqh
                 and "wq_grant_write" in wqm and "wq_grant_write_unchecked" in wqm
                 and "WQTokenSatisfies" in wqs and "WQPathWriteProbe" in wqs,
                 "task-50: fix primário WQAccess (wq_grant_write/write probe/diagnóstico) ausente")
    report.check('wq_diag_set(@"last_write"' in wqm
                 and "last_write" in wqm and "wq_write_grant_diagnostic" in wqm,
                 "task-50: WQAccess sem instrumentação last_write/wq_write_grant_diagnostic")
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")
    report.check(all(x in readme for x in (
                 "task-50", "lastWriteDiagnostic", "writeError", "Detalhe:", "MHA-C2")),
                 "task-50: EXTERNAL-README sem a seção de diagnóstico de escrita")
    report.check(all(x in builddoc for x in (
                 "task-50", "lastWriteDiagnostic", "writeError", "EXWriteFailureDetailSuffix",
                 "WQPathWriteProbe")),
                 "task-50: BUILD-EXTERNAL sem a seção técnica do diagnóstico de escrita")


def check_ui_task73(root: Path, report: Report) -> None:
    """task-73 (1.2.7/build 21) — REVISÃO 2 (feedback direto do usuário):
    separador inline SOMENTE HS × HS + ANTENA no Início (sem nova aba);
    SOMENTE HS = mira minimalista (anel r7.8 + 4 ticks + ponto r1.5);
    HS + ANTENA = SOMENTE antena de transmissão (torre + ondas; SEM mira);
    cards SEM descrição (só nome + estado + switch; a11y nome+estado);
    tipografia e movimento suave com Reduce Motion. NÃO toca BYPASS/VPN/EXInjector."""
    import struct

    home = (root / "EXHomeViewController.m").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXHomeViewController.m").is_file() else ""
    card = (root / "EXFunctionCardView.m").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXFunctionCardView.m").is_file() else ""
    tab = (root / "EXMainTabController.m").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXMainTabController.m").is_file() else ""
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")
    design = (root / "EXTERNAL-DESIGN.md").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXTERNAL-DESIGN.md").is_file() else ""
    icons = root / "Design" / "Icons"
    manifest_t = (icons / "manifest.json").read_text(encoding="utf-8", errors="replace") \
        if (icons / "manifest.json").is_file() else ""
    icons_readme = (icons / "README.md").read_text(encoding="utf-8", errors="replace") \
        if (icons / "README.md").is_file() else ""
    gen = (icons / "make_function_icons.py").read_text(encoding="utf-8", errors="replace") \
        if (icons / "make_function_icons.py").is_file() else ""
    prevgen = (icons / "make_preview.py").read_text(encoding="utf-8", errors="replace") \
        if (icons / "make_preview.py").is_file() else ""

    home_code = "\n".join(ln for ln in home.splitlines() if not ln.lstrip().startswith("//"))
    card_code = "\n".join(ln for ln in card.splitlines() if not ln.lstrip().startswith("//"))

    report.check(all(x in home_code for x in (
        "SOMENTE HS", "HS + ANTENA", "EXGroupSegmentedControl", "EXGroupSegmentButton",
        'hasSuffix:@"_antena"', "_selectedGroup = EXFunctionGroupHSOnly;",
        "ex_cardsForSelectedGroup", "ex_arrangeCardsForWidth", "ex_selectGroupAtIndex",
        "ex_updateGroupUI", "setActiveDotVisible", "Função ativa em", "Ver grupo",
        "ex_selectActiveGroupAnimated", "ex_ensureGroupForFunction",
        "ex_scrollToGroupStartAnimated", "ex_scrollToActiveCardAnimated", "ex_setScrollOffsetY")),
        "task-73: separador inline SOMENTE HS × HS + ANTENA / agrupamento por _antena ausente no Início")
    report.check("ext_hs_" not in home_code,
                 "task-73: Início não pode hardcodar ids ext_hs_ (grupo vem do sufixo _antena)")
    report.check(all(x in tab for x in ("_pages = @[home, bypass, account];",)) and
                 "SOMENTE HS" not in tab and "HS + ANTENA" not in tab and
                 "EXGroupSegmentedControl" not in tab and
                 "UITabBarItem" not in home_code and "UITabBarController" not in home_code and
                 not list(root.glob("EX*Group*.m")),
                 "task-73: separador deve ser inline no Início — NAO criar nova aba/tela no UITabBarController")
    report.check("ex_cardsForSelectedGroup" in home_code and "width >= 700.0 ? 2 : 1" in home_code and
                 "_arrangedGroup == _selectedGroup" in home_code and
                 "Nenhuma função disponível em %@" in home_code and
                 "ex_ensureGroupForFunction" in home_code,
                 "task-73: 1 coluna iPhone / 2 iPad por grupo, re-layout ao trocar grupo ou empty-state por grupo ausente")
    report.check(all(x in home_code for x in (
        "ex_animateVisibleCardsIn", "usingSpringWithDamping",
        "CGAffineTransformMakeTranslation(0.0, 10.0)", "ex_selectGroupAtIndex",
        "ex_scrollToGroupStartAnimated", "ex_scrollToActiveCardAnimated")) and
                 home_code.count("UIAccessibilityIsReduceMotionEnabled") >= 3 and
                 all(x in card_code for x in (
                     "CGAffineTransformMakeScale(0.985, 0.985)",
                     "UIViewAnimationOptionTransitionCrossDissolve",
                     "UIViewAnimationOptionAllowUserInteraction")) and
                 card_code.count("UIAccessibilityIsReduceMotionEnabled") >= 2,
                 "task-73: transições suaves (grupo/cards/scroll/realce) ou guarda de Reduce Motion ausente")

    # REV.2 — tipografia nova E cards SEM descrição (feedback do usuário).
    report.check(all(x in home_code for x in ("title.exBasePointSize = 31.0", "hintLabel.exBasePointSize = 12.5")) and
                 "_nameLabel.exBasePointSize = 17.5;" in card_code and
                 "[_textStack setCustomSpacing:9.0 afterView:_nameLabel]" in card_code and
                 "_nameLabel.numberOfLines = 0" in card_code and "NSLineBreakByWordWrapping" in card_code and
                 "_nameLabel.widthAnchor constraintEqualToAnchor:_textStack.widthAnchor" in card_code and
                 "_nameLabel.exPlainText = name;" in card_code and
                 "_descLabel" not in card_code and "EXCardDescriptionForFunction" not in card_code and
                 "descriptionText" not in card_code and
                 not any(x in card_code for x in ("Mira de cabeça precisa", "Mira de pescoço",
                                                  "Mira de peito", "Bala mágica com antena")) and
                 '"Ativa, injetada"' in card_code and "parts addObject:name" in card_code,
                 "task-73 rev.2: tipografia (31/12.5/17.5) ou cards SEM descrição/a11y nome+estado ausentes")

    # REV.2 — Core Graphics: mira minimalista (SOMENTE HS) × antena-only (HS + ANTENA).
    crosshair_sec = antenna_sec = glyph_section = ""
    if all(x in card_code for x in ("static void EXDrawCrosshairGlyph", "static void EXDrawAntennaGlyph",
                                    "static void EXDrawFunctionGlyph")):
        c0 = card_code.index("static void EXDrawCrosshairGlyph")
        a0 = card_code.index("static void EXDrawAntennaGlyph")
        g0 = card_code.index("static void EXDrawFunctionGlyph")
        crosshair_sec = card_code[c0:a0]
        antenna_sec = card_code[a0:g0]
        ge = card_code.find("#pragma mark - EXFunctionIconTileView", g0)
        glyph_section = card_code[g0:ge if ge > 0 else len(card_code)]
    report.check("EXDrawCrosshairGlyph" in glyph_section and "EXDrawAntennaGlyph" in glyph_section and
                 'rangeOfString:@"antena"' in glyph_section and
                 "EXDrawCrosshairGlyph" not in antenna_sec and
                 all(x in crosshair_sec for x in ("7.8", "1.5", "1.1", "4.5", "19.5", "22.9")) and
                 all(x in antenna_sec for x in ("20.2", "7.4", "8.5", "22.2", "15.5", "9.3", "14.7",
                                                "20.8", "6.4", "1.35", "4.1", "44.0")) and
                 not any(x in glyph_section for x in ("4.55", "18.36", "5.64", "10.2", "13.4",
                                                      "0.82", "19.3", "2.35")) and
                 "glyphSide = side * 0.54" in card_code and
                 not any(x in glyph_section for x in ('isEqualToString:@"bullet"', 'isEqualToString:@"neck"',
                                                      'isEqualToString:@"chest"', "bala_magica")),
                 "task-73 rev.2: Core Graphics deve ser mira minimalista / antena-only (sem mira), sem glifos antigos")
    report.check(all(x in gen for x in ("CROSSHAIR", "ANTENNA", "_radio_arcs", "M12 20.2V7.4", "44.0")) and
                 '"glyph": "antenna" if antenna else "crosshair"' in gen and
                 "CROSSHAIR_ANTENA" not in gen and
                 "MIRA &amp; ANTENA" in prevgen and "SOMENTE HS" in prevgen and
                 'fn["description"]' not in prevgen,
                 "task-73 rev.2: geradores não reproduzem mira minimal/antena-only ou preview ainda exibe descrição")

    ids = ["ext_hs_alto", "ext_hs_pescoco", "ext_hs_peito", "ext_bala_magica"]
    assets_ok = True
    for fid in ids + [i + "_antena" for i in ids]:
        svg = icons / "svg" / (fid + ".svg")
        if not svg.is_file():
            assets_ok = False
            continue
        svgt = svg.read_text(encoding="utf-8", errors="replace")
        if not ('viewBox="0 0 24 24"' in svgt and 'stroke="#FFFFFF"' in svgt):
            assets_ok = False
        if fid.endswith("_antena"):
            # SOMENTE antena (sem mira).
            if any(x in svgt for x in ('r="7.8"', 'r="1.5"', "M12 1.1v3.4")) or not all(
                    x in svgt for x in ("M12 20.2V7.4", "8.5 22.2", "15.5 22.2", "9.3 20.8H14.7",
                                        'cx="12" cy="6.4" r="1.35"', "4.1 4.1", "7.4 7.4")):
                assets_ok = False
        else:
            if not all(x in svgt for x in ('r="7.8"', 'r="1.5"', "M12 1.1v3.4",
                                           "M12 19.5v3.4", "M1.1 12h3.4", "M19.5 12h3.4")):
                assets_ok = False
            if any(x in svgt for x in ("4.55", "18.36", "5.64", "20.2", "22.2")):
                assets_ok = False
        for suffix, size in (("", 64), ("@2x", 128), ("@3x", 192)):
            png = icons / (fid + suffix + ".png")
            if not png.is_file():
                assets_ok = False
                continue
            data = png.read_bytes()
            if data[:8] != b"\x89PNG\r\n\x1a\n":
                assets_ok = False
                continue
            w, h = struct.unpack(">II", data[16:24])
            if (w, h) != (size, size):
                assets_ok = False
    report.check(assets_ok and all((icons / "svg" / (fid + ".svg")).is_file()
                                    for fid in ids + [i + "_antena" for i in ids]),
                 "task-73 rev.2: 24 PNGs (64/128/192) e 8 SVGs (mira minimalista / antena-only) ausentes ou fora da geometria")
    same_ok = (len({(icons / (i + ".png")).read_bytes() for i in ids}) == 1 and
               len({(icons / (i + "_antena.png")).read_bytes() for i in ids}) == 1 and
               (icons / (ids[0] + ".png")).read_bytes() != (icons / (ids[0] + "_antena.png")).read_bytes()) \
        if all((icons / (i + ".png")).is_file() for i in ids + [i + "_antena" for i in ids]) else False
    report.check(same_ok,
                 "task-73 rev.2: ícone deve ser o MESMO dentro de cada grupo (mira × antena) e distinto entre grupos")
    report.check(all(x in manifest_t for x in (
        '"version": 3', '"label": "SOMENTE HS"', '"label": "HS + ANTENA"',
        '"icon": "crosshair"', '"icon": "antenna"', '"glyph": "crosshair"', '"glyph": "antenna"',
        '"group": "hs"', '"group": "hs_antena"', '"antenna": true', '"antenna": false')) and
                 manifest_t.count('"id": "ext_') == 8,
                 "task-73 rev.2: manifest.json v3 sem groups/glyph crosshair|antenna/8 funções")
    preview_html = icons / "preview.html"
    preview_png = root / "Design" / "Mockups" / "function-icons-preview.png"
    home_preview = root / "Design" / "Mockups" / "home-grupos-task73-preview.png"
    preview_text = preview_html.read_text(encoding="utf-8", errors="replace") if preview_html.is_file() else ""
    report.check(preview_html.is_file() and preview_png.is_file() and home_preview.is_file() and
                 all(x in preview_text for x in ("SOMENTE HS", "HS + ANTENA", "MIRA &amp; ANTENA",
                                                 "antena de transmissão")) and
                 not any(x in preview_text for x in ("Mira de cabeça precisa", "Mira de pescoço",
                                                     "Mira de peito", "Bala mágica com antena")) and
                 "mira minimalista" in icons_readme.lower() and "antena de transmissão" in icons_readme and
                 "sem mira" in icons_readme.lower(),
                 "task-73 rev.2: preview em fundo escuro (ícones/home) ou Design/Icons/README desatualizados (sem descrições)")
    report.check(all(x in readme for x in ("task-73", "SOMENTE HS", "HS + ANTENA",
                                           "EXGroupSegmentedControl", "EXDrawCrosshairGlyph", "EXDrawAntennaGlyph",
                                           "antena de transmissão", "mira minimalista")) and
                 "sem descrição" in readme.lower() and
                 all(x in builddoc for x in ("task-73", "SOMENTE HS", "HS + ANTENA",
                                             "EXGroupSegmentedControl", "EXDrawCrosshairGlyph",
                                             "EXDrawAntennaGlyph", "antena de transmissão")) and
                 "sem descrição" in builddoc.lower() and
                 "rev.2" in design.lower() and "antena de transmissão" in design and "sem descrição" in design.lower(),
                 "task-73 rev.2: README/BUILD/EXTERNAL-DESIGN sem a seção UI/ícones atualizada (mira minimalista, antena-only, sem descrição)")


def check_task60(root: Path, report: Report) -> None:
    """task-60 (1.2.3/19): iOS 27.3 (24C69) hotd0g — signer dev./Sem prefixo,
    variante appid-sagittarius (workflow), diagnóstico PT-BR e picker @try/@catch.

    O usuário 27.3 tem application-identifier dev.sagittarius3983.giraffe7620
    (WQSiriClientBundleID = sagittarius3983.giraffe7620) × bundle MHA → 4097.
    Só hotd0g no 27.3; a variante muda o CFBundleIdentifier para o ID visto.
    """
    safety = (root / "WQAccessSafety.h").read_text(encoding="utf-8", errors="replace")
    devinfo = (root / "EXDeviceInfo.m").read_text(encoding="utf-8", errors="replace")
    injector = (root / "EXInjector.m").read_text(encoding="utf-8", errors="replace")
    wf = (root / ".github" / "workflows" / "build-external-ios.yml").read_text(encoding="utf-8", errors="replace")
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")

    report.check("(?:dev\\\\.)?(?:app\\\\.)?" in safety
                 and "[A-Za-z]+[0-9]+" in safety and "sagittarius3983.giraffe7620" in safety,
                 "task-60: WQSiriIDLooksLikeSignulous deve reconhecer dev./app./sem prefixo <word><digits>.<word><digits>")
    report.check('#import "WQAccessSafety.h"' in devinfo
                 and devinfo.count("WQSiriIDLooksLikeSignulous(seen)") >= 2
                 and "Match provisioning identifier" in devinfo
                 and "variante de build com bundle" in devinfo
                 and "sagittarius3983.giraffe7620" in devinfo
                 and "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa" in devinfo,
                 "task-60: EXHotdogIdentityPTBR/EXSignatureSummary sem ação PT-BR (Match/variante appid)")
    picker_ok = all(x in injector for x in (
        "NSInternalInconsistencyException", "@catch (NSException *exception)",
        "pickerFailed(exception)", "@try {", "gEXCarrierPicker = nil",
        "import-copy", "#122", "asCopy"))
    report.check(picker_ok, "task-60: picker do carrier sem @try/@catch NSInternalInconsistencyException (import-copy #122)")
    report.check(all(x in wf for x in (
        "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa", "sagittarius3983.giraffe7620",
        "entitlements-hotd0g.plist", "/usr/libexec/PlistBuddy",
        "codesign --force --sign - --entitlements",
        "external-ios-appid-sagittarius-ipa-",
        "EXTERNAL-IOS.ipa", "EXTERNAL-IOS-trollstore.tipa")),
        "task-60: workflow sem a variante appid-sagittarius (ou padrão MHA alterado)")
    report.check(all(x in readme for x in (
        "1.2.9", "27.3", "24C69", "Match provisioning identifier",
        "sagittarius3983.giraffe7620", "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa",
        "import-copy", "#122", "Desvincular dispositivo", "No Meu iPhone",
        "WQSiriIDLooksLikeSignulous")),
        "task-60: EXTERNAL-README sem a seção 1.2.3/27.3 (variante/signer/picker)")
    report.check(all(x in builddoc for x in (
        "1.2.9", "27.3", "Match provisioning identifier",
        "sagittarius3983.giraffe7620", "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa",
        "NSInternalInconsistencyException", "import-copy", "#122",
        "WQSiriIDLooksLikeSignulous")),
        "task-60: BUILD-EXTERNAL sem o Apêndice G (task-60)")
    report.check('EXAPIBuild = @"24"' in (root / "EXAPIClient.m").read_text(encoding="utf-8", errors="replace")
                 and '?: @"24"' in devinfo,
                 "task-60: EXAPIBuild/fallback do appBuild devem ser 20 (1.2.7)")


def check_backup_original_task72(root: Path, report: Report) -> None:
    """task-72 (1.2.7/21): backup do assetindexer original + restore com nome/
    caminho original; fallback seguro quando o asset.filename do servidor está
    desatualizado (mtime do assetindexer* atual), sem renomear o arquivo do jogo.
    """
    inj = (root / "EXInjector.m").read_text(encoding="utf-8", errors="replace")
    hdr = (root / "EXInjector.h").read_text(encoding="utf-8", errors="replace")
    ses = (root / "EXSession.m").read_text(encoding="utf-8", errors="replace")
    acct = (root / "EXAccountViewController.m").read_text(encoding="utf-8", errors="replace")
    wf = (root / ".github" / "workflows" / "build-external-ios.yml").read_text(encoding="utf-8", errors="replace")
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")

    report.check("originalFilename" in hdr and "originalPath" in hdr,
                 "task-72: EXLocalApplyState sem originalFilename/originalPath")
    report.check(all(x in inj for x in (
        '@"original_filename": targetPath.lastPathComponent',
        '@"original_path": targetPath', '"schema": @2',
        "EXMetaOriginalPath", "EXMetaOriginalFilename",
        "EXMetaOriginalPathIsConsistent", "EXEnsureOriginalIdentityMetadata",
        "state.originalPath = targetPath;", "state.originalFilename = EXMetaOriginalFilename(meta)")),
        "task-72: metadata schema 2 (original_filename/original_path) ou load local ausente")
    restore_ok = all(x in inj for x in (
        "NSString *originalFilename = local.originalFilename",
        "NSString *targetPath = local.originalPath.length ? local.originalPath : local.targetPath;",
        "![targetPath.lastPathComponent isEqualToString:originalFilename]",
        "não vou restaurar sobre outro arquivo", "EX_syncWritePath(targetPath, originalData",
        "O arquivo original do jogo (%@) não foi encontrado no caminho salvo no backup",
        "O arquivo original do jogo (%@) está diferente do backup original",
        "nome original %@"))
    report.check(restore_ok,
                 "task-72: restore não usa o caminho/nome original ou não recusa TargetMissing/Divergent")
    report.check("lastBaselineDiagnostic" in ses and "session.lastBaselineDiagnostic" in acct
                 and "Backup original: %@" in acct,
                 "task-72: lastBaselineDiagnostic (arquivo original) deve chegar ao Copiar diagnóstico")
    report.check(all(x in inj for x in (
        "mtimeNs", "EXStatMtimeNs", "candidate.mtimeNs > best.mtimeNs",
        "assetindexer do servidor %@ ausente na pasta principal; fallback seguro por evidencia no avatar",
        "fallback seguro escolheu o assetindexer atual",
        "if (wanted.length && [names containsObject:wanted])",
        "BOOL exactMatch = strictExact && EXIsExactAssetIndexerName(name, wanted);")),
        "task-72: resolução por evidência/fallback ou prioridade do filename exato ausente")
    report.check("if (strictExact && !exactMatch) continue;" not in inj,
                 "task-72: scan ainda descarta assetindexer* quando o filename do servidor está desatualizado")
    report.check("não é o arquivo exato esperado" not in inj,
                 "task-72: locate ainda aborta pelo nome exato desatualizado")
    report.check("return strictExpected.length ? strictExpected : nil;" in inj,
                 "task-72: EXExpectedAssetIndexerFilename não deve mais usar o canônico fixo")
    report.check(all(x in inj for x in (
        "expectedShaHexForGuard",
        "previousIsInjected", "local.appliedSha1Hex",
        "O arquivo atual do jogo já contém um asset injetado",
        "não há um backup original válido para restaurar depois",
        "O backup “original” atual é idêntico ao asset desta função",
        "EXEnsureOriginalIdentityMetadata(metadata, targetPath)")),
        "task-72: guard de arquivo já injetado / metadata original no apply ausente")
    report.check(not re.search(r"moveItemAtPath:[^\n]*targetPath|rename\s*\(|replaceItemAtURL", inj),
                 "task-72: o arquivo do jogo não pode ser renomeado/movido")
    report.check((root / "tests" / "test_external_ios_backup_filename.py").is_file(),
                 "task-72: tests/test_external_ios_backup_filename.py ausente")
    report.check(all(x in readme for x in (
        "task-72", "original_filename", "original_path", "asset.filename",
        "fallback", "mtime", "1.2.9")),
        "task-72: EXTERNAL-README sem a seção 5.9 (backup/nome original)")
    report.check(all(x in builddoc for x in (
        "task-72", "original_filename", "original_path", "asset.filename",
        "fallback", "mtime", "1.2.9")),
        "task-72: BUILD-EXTERNAL sem o Apêndice H (task-72)")
    report.check("EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa" in wf
                 and "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa" in readme,
                 "task-72: variante appid do workflow/docs deve acompanhar 1.2.7")


def check_ui_task74(root: Path, report: Report) -> None:
    """task-74 (1.2.7/build 21): toast compacto/idempotente e fim da notificação
    duplicada no fluxo de acesso. Cobre: causa raiz (banner + toast "Acesso
    pronto" no Início; showToast sem token/dedupe; posição atrás da tab bar),
    cápsula branca 32 pt acima da tab bar (safeArea −76), dedupe 1,2 s, geração,
    update in-place, Reduce Motion, a11y; Conta com 1 toast guardado; preview e docs."""
    import struct

    theme_h = (root / "EXTheme.h").read_text(encoding="utf-8", errors="replace")
    theme = (root / "EXTheme.m").read_text(encoding="utf-8", errors="replace")
    tcode = "\n".join(ln for ln in theme.splitlines() if not ln.lstrip().startswith("//"))
    home = (root / "EXHomeViewController.m").read_text(encoding="utf-8", errors="replace")
    home_code = "\n".join(ln for ln in home.splitlines() if not ln.lstrip().startswith("//"))
    account = (root / "EXAccountViewController.m").read_text(encoding="utf-8", errors="replace")
    acc_code = "\n".join(ln for ln in account.splitlines() if not ln.lstrip().startswith("//"))
    tab = (root / "EXMainTabController.m").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXMainTabController.m").is_file() else ""
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")
    design = (root / "EXTERNAL-DESIGN.md").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXTERNAL-DESIGN.md").is_file() else ""

    const_ok = all(f"{n} = {v};" in tcode and n in theme_h for n, v in (
        ("EXToastHeight", "32.0"), ("EXToastCornerRadius", "16.0"), ("EXToastFontSize", "12.5"),
        ("EXToastIconSize", "12.5"), ("EXToastBottomOffset", "76.0"), ("EXToastVisibleSeconds", "2.0"),
        ("EXToastDedupeWindow", "1.2"), ("EXToastFadeInDuration", "0.22"), ("EXToastFadeOutDuration", "0.18")))
    report.check(const_ok,
                 "task-74: constantes do toast compacto (32/16/12.5/12.5/76/2.0/1.2/0.22/0.18) ausentes")
    report.check(all(x in tcode for x in (
        "toast.backgroundColor = [EXTheme inverseBackground]",
        "toast.layer.cornerRadius = EXToastCornerRadius",
        "toast.layer.shadowOpacity = 0.30f", "toast.layer.shadowRadius = 10.0",
        "toast.heightAnchor constraintEqualToConstant:EXToastHeight",
        "label.exBasePointSize = EXToastFontSize", "pointSize:EXToastIconSize",
        "constant:13.0", "constant:-13.0", "stack.spacing = 6.0", "label.numberOfLines = 1",
        "bottomAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.bottomAnchor constant:-EXToastBottomOffset",
        "toast.userInteractionEnabled = NO", "toast.accessibilityLabel = text",
        "UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text)",
        "UIAccessibilityIsReduceMotionEnabled", "EXToastSymbolForText",
        '"checkmark"', '"arrow.clockwise"', '"doc.on.doc"', '"exclamationmark.triangle.fill"')) and
                 "viewWithTag:EXToastViewTag" not in tcode and
                 "toast.layer.cornerRadius = 22.0" not in tcode,
                 "task-74: toast compacto branco (32 pt/raio 16/texto 12,5/ícone 12,5/13+6/a11y/Reduce Motion) ausente")
    report.check(all(x in tcode for x in (
        "static __weak UIView *EXToastCurrentView", "EXToastCurrentLabel", "EXToastCurrentIcon",
        "EXToastCurrentText", "static NSUInteger EXToastGeneration", "EXToastShownAt",
        "NSUInteger generation = ++EXToastGeneration;", "EXToastScheduleDismiss",
        "existing.superview == view", "sameText", "recent", "[existing.layer removeAllAnimations]",
        "existing.alpha = 1.0", "EXToastCurrentLabel.exPlainText = text", "if (!sameText || !recent)",
        "CGAffineTransformMakeScale(1.035, 1.035)")) and
                 'viewWithTag:EXToastViewTag' not in tcode,
                 "task-74: showToast não está idempotente (instância única/dedupe/update in-place) ausente")
    reuse = tcode.find("existing != nil && existing.superview == view")
    create = tcode.find("UIView *toast = [[UIView alloc] initWithFrame:CGRectZero];")
    dismiss_ok = False
    if reuse >= 0 and create > reuse:
        dismiss_ok = "return;" in tcode[reuse:create]
        d0 = tcode.find("static void EXToastScheduleDismiss")
        d1 = tcode.find("+ (void)showToast:", d0)
        dismiss_ok = dismiss_ok and d0 >= 0 and d1 > d0 and \
            "generation != EXToastGeneration || EXToastCurrentView != toast" in tcode[d0:d1] and \
            "EXToastCurrentView == toast" in tcode[d0:d1] and "removeFromSuperview" in tcode[d0:d1]
    report.check(dismiss_ok,
                 "task-74: reuso deve retornar antes de criar outro toast e o timer deve ser tokenizado pela geração")
    tab_metrics = all(x in tab for x in ("constraintEqualToConstant:58.0", "safeAreaLayoutGuide.bottomAnchor constant:-10.0"))
    report.check(tab_metrics and "EXToastBottomOffset = 76.0" in tcode,
                 "task-74: toast deve ficar acima da tab bar (58 + 10 + 8 = 76 do safeArea)")
    report.check('showToast:@"Acesso pronto"' not in home_code and
                 all(x in home_code for x in ("_lastAccessBannerKind", "becameReady", "ex_applyAccessBannerKind:",
                                               "CGAffineTransformMakeScale(1.015, 1.015)",
                                               'announce:@"Acesso pronto"')) and
                 home_code.count("ex_applyAccessBannerKind:") >= 7 and
                 home_code.count("EXTheme showToast:") == 1,
                 "task-74: Início deve confirmar 'Acesso pronto' só pelo banner (pulso/announce), sem toast duplicado")
    flow_code = (root / "EXAccessViewController.m").read_text(encoding="utf-8", errors="replace")
    report.check(acc_code.count('showToast:@"Acesso pronto"') == 1 and
                 all(x in acc_code for x in ("ex_showAccessReadyToastIfNeeded", "_lastAccessReadyToastAt",
                                             "(now - _lastAccessReadyToastAt) < 3.0")) and
                 "ACESSO ATIVADO" in flow_code,
                 "task-74: Conta deve manter UM toast 'Acesso pronto' com guarda de 3 s (+ overlay intacto)")
    banner_code = (root / "EXNotificationBanner.m").read_text(encoding="utf-8", errors="replace") \
        if (root / "EXNotificationBanner.m").is_file() else ""
    report.check("if (!_operationInProgress) return;" in home_code and
                 "flow.suppressSuccessNotification = (functionID.length > 0);" in home_code and
                 "_stage == EXAccessStageSuccess || strongSelf->_stage == EXAccessStageFailure" in flow_code and
                 "EXNotificationDismissReasonReplaced" in banner_code and "ex_teardown" in banner_code,
                 "task-74/77: finish/sucesso do acesso/presenter precisam de execução única e supressão com pending toggle")
    preview = root / "Design" / "Mockups" / "toast-task74-preview.png"
    png_ok = False
    if preview.is_file():
        data = preview.read_bytes()
        if data[:8] == b"\x89PNG\r\n\x1a\n":
            w, h = struct.unpack(">II", data[16:24])
            png_ok = (w, h) == (1400, 900)
    report.check(png_ok and (root / "Design" / "preview" / "make_toast_task74_preview.py").is_file(),
                 "task-74: preview do toast (Design/Mockups/toast-task74-preview.png 1400×900 + gerador) ausente")
    report.check(all(x in readme for x in ("task-74", "EXToastHeight", "idempotente", "Acesso pronto",
                                           "toast-task74-preview.png")) and
                 all(x in builddoc for x in ("task-74", "EXToastHeight", "idempotente", "Acesso pronto",
                                             "toast-task74-preview.png")) and
                 "task-74" in design and "cápsula branca" in design and "32 pt" in design,
                 "task-74: README/BUILD/EXTERNAL-DESIGN sem a seção do toast/duplicata atualizada")


def check_task77(root: Path, report: Report) -> None:
    """task-77 (1.2.7/build 21): acesso e função como NOTIFICAÇÃO in-app no topo
    (EXNotificationBanner — uma superfície por vez, sem modal/scrim), fim das
    telas duplicadas (suppress do sucesso do acesso com toggle pendente), previews
    antes×depois e bump 1.2.7/21 em plist/API/segurança/workflow/docs."""
    import struct

    def rd(name: str) -> str:
        pth = root / name
        return pth.read_text(encoding="utf-8", errors="replace") if pth.is_file() else ""

    banner = rd("EXNotificationBanner.m")
    banner_h = rd("EXNotificationBanner.h")
    access = rd("EXAccessViewController.m")
    access_h = rd("EXAccessViewController.h")
    home = rd("EXHomeViewController.m")
    modal = rd("EXSuccessModal.m")
    modal_h = rd("EXSuccessModal.h")
    readme = rd("EXTERNAL-README.md")
    builddoc = rd("BUILD-EXTERNAL.md")
    design = rd("EXTERNAL-DESIGN.md")
    info = (root / "Info.plist").read_text(encoding="utf-8", errors="replace")
    wf = rd(".github/workflows/build-external-ios.yml")

    def code(text: str) -> str:
        return "\n".join(ln for ln in text.splitlines() if not ln.lstrip().startswith("//"))

    bc = code(banner)
    ac = code(access)
    hc = code(home)
    mc = code(modal)

    report.check((root / "EXNotificationBanner.h").is_file() and (root / "EXNotificationBanner.m").is_file() and
                 all(x in bc for x in ("+ (instancetype)sharedBanner", "dispatch_once", "presentationToken",
                                       "EXNotificationDismissReasonReplaced", "isEqualToString:_signature",
                                       "sameOwner", "_autoToken", "_token", "ex_teardown",
                                       "blockingTouches", "UIPanGestureRecognizer", "UITapGestureRecognizer",
                                       "UIAccessibilityIsReduceMotionEnabled",
                                       "UIAccessibilityAnnouncementNotification",
                                       "UIAccessibilityLayoutChangedNotification",
                                       "EXNotificationProgressView", "startCountdownWithDuration",
                                       "[EXTheme hapticSuccess]", "[EXTheme hapticError]",
                                       "EXNotificationGlyphPower", "EXNotificationGlyphSpinner",
                                       "EXNotificationGlyphSuccess", "EXNotificationGlyphWarning",
                                       "EXNotificationGlyphFunction", "EXNotificationGlyphRestore")),
                 "task-77: EXNotificationBanner (presenter único/idempotente, notificação no topo) ausente/incompleto")
    report.check(all(x in bc for x in ("EXNotificationCornerRadius = 24.0", "EXNotificationMaxWidth = 366.0",
                                       "EXNotificationTopInset = 8.0", "EXNotificationSideInset = 12.0",
                                       "EXNotificationSlideInDuration = 0.42",
                                       "EXNotificationDismissDuration = 0.24",
                                       "EXNotificationSuccessAutoDismiss = 3.2",
                                       "EXNotificationFailureAutoDismiss = 6.0")) and
                 "usingSpringWithDamping:0.82" in bc and
                 "pointInside:(CGPoint)point withEvent:" in bc and
                 "if (self.blockingTouches) return YES;" in bc and
                 bc.count("[[EXNotificationCardView alloc] initWithFrame") == 1 and
                 not any(x in bc for x in ("UIVisualEffectView", "UIBlurEffect", "UIAlertController")),
                 "task-77: medidas/movimento/1 instância/sem scrim do banner fora do esperado")
    report.check(all(x in bc for x in ("if ([signature isEqualToString:_signature])",
                                       "if (sameOwner || owner == nil)",
                                       "EXNotificationDismissReasonReplaced",
                                       "if (token != s->_autoToken || !s->_presenting || s->_dismissing) return;",
                                       "if (!_dismissOnTap || !_presenting || _dismissing) return;",
                                       "if (!_dismissOnSwipe || !_presenting || _dismissing || _card == nil) return;")),
                 "task-77: dedupe/renew/morph/replace/tap/swipe/auto-token do presenter ausentes")

    report.check(all(x in ac for x in ("EXNotificationBanner sharedBanner", "showFromOwner:self",
                                       "EXNotificationGlyphPower", "EXNotificationGlyphSpinner",
                                       "EXNotificationGlyphSuccess", "EXNotificationGlyphWarning",
                                       "blockingTouches:blocking", "dismissOnTap:dismissOnTap",
                                       "EXNotificationFailureAutoDismiss", "EXNotificationSuccessAutoDismiss",
                                       "suppressSuccessNotification", "ex_bannerDismissed",
                                       "if (stage == EXAccessStageSuccess && self.suppressSuccessNotification)",
                                       "[self ex_finishWithResult:EXAccessFlowResultSuccess animated:NO];")) and
                 all(x in ac for x in ("LIBERAR ACESSO", "Ativar acesso", "Agora não", "ATIVANDO ACESSO",
                                       "ACESSO ATIVADO", "Continuar", "NÃO FOI POSSÍVEL\\nATIVAR",
                                       "ROTA ALTERNATIVA", "onFinish", "EXAccessFlowResultSuccess")) and
                 "suppressSuccessNotification" in access_h and
                 ac.count("activateKernelAccessWithCompletion") == 1 and
                 "strongSelf->_stage == EXAccessStageSuccess || strongSelf->_stage == EXAccessStageFailure" in ac and
                 not any(x in ac for x in ("_xButton", "EXAccessCardView", "_dimView", "presentViewController:self")),
                 "task-77: EXAccessViewController deve ser notificação (sem cartão modal/X/scrim), com suppress do sucesso com pending toggle")
    report.check("flow.suppressSuccessNotification = (functionID.length > 0);" in hc and
                 "if (!_operationInProgress) return;" in hc and
                 "isKindOfClass:[EXSuccessModal class]" not in hc and
                 "ex_presentSuccessModalDeactivating" in hc and "EXNotificationBanner" not in hc,
                 "task-77: Home deve ligar suppressSuccessNotification no pending toggle e usar o presenter único (sem retry de presentedViewController)")
    report.check(all(x in mc for x in ("EXNotificationBanner sharedBanner", "showFromOwner:self",
                                       "INJETADO\\nCOM SUCESSO", "DESATIVADO\\nCOM SUCESSO",
                                       "ORIGINAL RESTAURADO", "EXNotificationGlyphFunction",
                                       "EXNotificationGlyphRestore", "EXNotificationSuccessAutoDismiss",
                                       "dismissOnTap:YES", "dismissOnSwipe:YES", "blockingTouches:NO",
                                       "onClose", "dismissModalAnimated")) and
                 "FECHAR" not in mc and "_xButton" not in mc and "EXModalCardView" not in mc and
                 "presentViewController:self" not in mc and "EXAccessViewControllerKind" not in mc,
                 "task-77: EXSuccessModal deve virar notificação (sem FECHAR/X/cartão modal) mantendo a API")
    names = ["ex-access-liberar-notif-iphone.png", "ex-access-ativando-notif-iphone.png",
             "ex-access-ativado-notif-iphone.png", "ex-access-falha-notif-iphone.png",
             "ex-modal-injetado-notif-iphone.png", "ex-modal-desativado-notif-iphone.png"]
    png_ok = True
    for n in names:
        pth = root / "Design" / "Mockups" / n
        if not pth.is_file():
            png_ok = False
            continue
        d = pth.read_bytes()
        if d[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", d[16:24]) != (780, 1690):
            png_ok = False
    sheet = root / "Design" / "Mockups" / "task77-access-modais-antes-depois.png"
    sheet_ok = False
    if sheet.is_file():
        d = sheet.read_bytes()
        sheet_ok = d[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">II", d[16:24]) == (1440, 1191)
    report.check(png_ok and sheet_ok and
                 all((root / "Design" / "Mockups" / old).is_file() for old in (
                     "ex-access-liberar-iphone.png", "ex-access-ativando-iphone.png",
                     "ex-access-ativado-iphone.png", "ex-access-falha-iphone.png",
                     "ex-modal-injetado-iphone.png", "ex-modal-desativado-iphone.png")) and
                 (root / "Design" / "preview" / "make_task77_preview.py").is_file(),
                 "task-77: previews antes×depois (6 notif 780×1690 + prancha 1440×1191 + gerador) ausentes")
    report.check(all(x in info for x in ("<string>1.2.9</string>", "<string>24</string>")) and
                 'EXAPIBuild = @"24"' in rd("EXAPIClient.m") and
                 'EXSecurityExpectedAppVersion = @"1.2.9"' in rd("EXSecurityGuard.m") and
                 'EXSecurityExpectedAppBuild = @"24"' in rd("EXSecurityGuard.m") and
                 'EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa' in wf and
                 "runner_label" in wf and "macos-26" in wf and "cancel-in-progress: false" in wf and
                 "runs-on: ${{ inputs.runner_label || 'macos-26' }}" in wf and
                 "concert" not in wf,
                 "task-77: bump 1.2.7/build 21 incompleto (plist/EXAPIBuild/EXSecurityGuard/workflow) ou workflow perdeu runner_label/macos-26")
    report.check(all(x in readme for x in ("task-77", "1.2.9", "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa",
                                           "EXNotificationBanner", "NOTIFICAÇÃO")) and
                 all(x in builddoc for x in ("task-77", "1.2.9", "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa",
                                             "EXNotificationBanner")) and
                 "15.22" in design and "task-77" in design and "SUPERSEDED" in design,
                 "task-77: README/BUILD/EXTERNAL-DESIGN sem a seção nova (notificação/1.2.7/preview)")


def check_task78(root: Path, report: Report) -> None:
    """task-78 (1.2.7/21; bump 1.2.7/22 é do lead): redesign das abas BYPASS e
    CONTA — EXSurfaceStyleHero, hero VPN+SERVIÇO, CTA 54, presets 2/6/12/24/48,
    atalho espelhado no passo 2, Conta em cartões (Licença hero, Função ativa
    com glifo 52, Dispositivo em tiles, Compatibilidade, Diagnóstico próprio,
    Sair), loading inline, iPad 2 colunas, Reduce Motion; previews antes×depois
    e docs §15.23/§5.14/task-78. Sem bump (1.2.7/21 permanece)."""
    import struct

    def rd(name: str) -> str:
        pth = root / name
        return pth.read_text(encoding="utf-8", errors="replace") if pth.is_file() else ""

    def code(text: str) -> str:
        return "\n".join(ln for ln in text.splitlines() if not ln.lstrip().startswith("//"))

    theme_h, theme = rd("EXTheme.h"), rd("EXTheme.m")
    tcode = code(theme)
    byp, acct = rd("EXBypassViewController.m"), rd("EXAccountViewController.m")
    bcode, acode = code(byp), code(acct)
    readme, builddoc, design = rd("EXTERNAL-README.md"), rd("BUILD-EXTERNAL.md"), rd("EXTERNAL-DESIGN.md")
    info = rd("Info.plist")
    wf = rd(".github/workflows/build-external-ios.yml")

    report.check("EXSurfaceStyleHero" in theme_h and "EXSurfaceStyleHero" in tcode and
                 all(x in tcode for x in ("[UIColor colorWithWhite:0.112 alpha:0.985]",
                                          "radius = 26.0;", "sheen = YES;", "glow = YES;")),
                 "task-78: token EXSurfaceStyleHero (26 pt, gradiente/sheen/glow) ausente no EXTheme")
    report.check(all(x in bcode for x in (
                     "EXBypassStatusView", "VPN DO BYPASS",
                     "footerStack", "self.surfaceStyle = EXSurfaceStyleHero;",
                     "self.surfaceStyle = EXSurfaceStyleCard;",
                     "_iconTile.widthAnchor constraintEqualToConstant:58.0",
                     "[_vpnStatusView.footerStack addArrangedSubview:serviceStack];",
                     "exBasePointSize = 22.0", "exBasePointSize = 42.0",
                     "NSArray<NSNumber *> *presetValues = @[@2, @6, @12, @24, @48];",
                     "ex_presetTapped:", "[self ex_setSelectedHours:sender.tag announce:YES];",
                     "[_connectButton.heightAnchor constraintEqualToConstant:54.0].active = YES;",
                     "ex_sectionHeaderWithSymbol:", "_howConnectButton",
                     "BOOL showHowShortcut = _connectButton.enabled && !connected && !busy;",
                     "[_howConnectButton addTarget:self action:@selector(ex_connectTapped)",
                     "UIAccessibilityIsReduceMotionEnabled", "if (state != _lastAnimatedVPNState) {",
                     "self->_vpnStatusView.alpha = 1.0;")),
                 "task-78: hero/CTA 54/presets/atalho/Reduce Motion do BYPASS incompletos")
    report.check(byp.count("@implementation EXBypassViewController") == 1 and
                 byp.count("@implementation EXBypassHelpViewController") == 1 and
                 byp.count("@implementation EXBypassStatusView") == 1 and
                 byp.count("- (void)ex_buildInterface") == 1,
                 "task-78: EXBypassViewController.m com blocos duplicados (repair do arquivo)")
    report.check(all(x in bcode for x in (
                     "EXBypassVPNStateConnected", "EXBypassVPNStateConnecting", "EXBypassVPNStateDisconnecting",
                     "EXBypassVPNStateUnavailable", "EXBypassVPNStateFailed", "connectWithBaseURL:_baseURL token:_token",
                     "disconnectWithCompletion:", "EXBypassRootsPath", "2 PASSOS", "COMO ATIVAR", "HORAS DE ATRASO",
                     "Baixar certificado", "Conectar VPN", "ex_openServicePath:EXBypassRootsPath")),
                 "task-78: estados/chamadas/copy essenciais do BYPASS foram perdidos")
    report.check(all(x in acode for x in (
                     "initWithStack:stack style:EXSurfaceStyleHero", "ex_headerWithSymbol:",
                     "ex_makeDiagnosticPanel", "_diagnosticPanel", "_syncNotice", "ex_updateSyncNotice",
                     "Atualizando dados…", "self->_warningNotice.alpha = 1.0;",
                     "UIAccessibilityIsReduceMotionEnabled", "heightAnchor constraintEqualToConstant:6.0",
                     'ex_headerWithSymbol:@"key" text:@"LICENÇA"',
                     'ex_headerWithSymbol:@"sparkles" text:@"FUNÇÃO ATIVA"',
                     'ex_headerWithSymbol:@"iphone" text:@"DISPOSITIVO"',
                     'ex_headerWithSymbol:@"checkmark.shield.fill" text:@"COMPATIBILIDADE"',
                     'ex_headerWithSymbol:@"info.circle" text:@"DIAGNÓSTICO"',
                     "exBasePointSize = 20.0", 'accessibilityLabel = @"Copiar key"',
                     "EXActionButtonStyleSecondary")) and
                 "EXSurfaceStyleCard" in acode,
                 "task-78: hero/cabeçalhos/loading/Reduce Motion da Conta incompletos")
    # Compatibilidade SEM o diagnóstico; Diagnóstico em cartão próprio com o mesmo texto/cópia.
    compat = acode.split("- (EXPanelView *)ex_makeCompatPanel")[1].split("- (EXPanelView *)ex_makeDiagnosticPanel")[0]
    diag = acode.rsplit("- (EXPanelView *)ex_makeDiagnosticPanel", 1)[1].split("- (EXLabel *)ex_kvValueLabel")[0]
    report.check("_compatFootLabel" not in compat and "_copyDiagnosticButton" not in compat and
                 "_compatBadge" in compat and "_carrierButton" in compat and
                 all(x in diag for x in ("DIAGNÓSTICO", "_compatFootLabel", "_copyDiagnosticButton",
                                         "Copiar diagnóstico", "EXSurfaceStyleInset")) and
                 "EXSurfaceStyleInset" in acct.split("- (UIView *)ex_deviceColumnWithKey:")[1][:900] and
                 "size:52.0" in acct and "EXFunctionIconTileView" in acct,
                 "task-78: Diagnóstico deve sair da Compatibilidade para cartão próprio (e glifo 52/tiles)")
    grid = acct.split("- (void)ex_arrangeGridForWidth:")[1].split("#pragma mark - Notifications")[0]
    report.check(all(x in grid for x in ("UIStackViewDistributionFillEqually", "_diagnosticPanel",
                                         "@[_licensePanel, _compatPanel]",
                                         "@[_activeFunctionPanel, _devicePanel, _diagnosticPanel]",
                                         "columns.axis = UILayoutConstraintAxisHorizontal", "_logoutButton", "_footerView")),
                 "task-78: Conta iPad deve ter 2 colunas (licença+compat | função+dispositivo+diagnóstico)")
    report.check(all(x in acode for x in (
                     "key.statusText", "key.remainingText", "key.expiresAt", "key.days", "key.remainingSeconds",
                     "serverBaseURL", "containerBackupStatusText", "worseQueryDiagnosticText",
                     "lastWriteDiagnostic", "Sair da conta?", "logoutWithCompletion", "ex_applyLicense:",
                     "ex_applyDeviceAndCompatibility:", "ex_carrierButtonTapped", "ex_copyKey",
                     "ex_copyDiagnosticTapped", "ex_goHomeTapped")),
                 "task-78: dados/ações existentes da Conta não podem sumir")

    # previews + gerador
    mock = root / "Design" / "Mockups"
    iphone_after = ["ex-bypass-desconectada-task78-iphone.png", "ex-bypass-conectada-task78-iphone.png",
                    "ex-bypass-conectando-task78-iphone.png", "ex-bypass-preparo-task78-iphone.png",
                    "ex-bypass-indisponivel-task78-iphone.png", "ex-bypass-erro-task78-iphone.png",
                    "ex-conta-task78-iphone.png", "ex-conta-aviso-task78-iphone.png",
                    "ex-conta-atualizando-task78-iphone.png"]
    imgs_ok = True
    for n in iphone_after:
        pth = mock / n
        if not pth.is_file():
            imgs_ok = False
            continue
        d = pth.read_bytes()
        if d[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", d[16:24])[0] != 780:
            imgs_ok = False
    for n in ("ex-bypass-task78-ipad.png", "ex-conta-task78-ipad.png"):
        pth = mock / n
        if not pth.is_file() or struct.unpack(">II", pth.read_bytes()[16:24])[0] != 1668:
            imgs_ok = False
    sheets_ok = True
    for n in ("task78-bypass-antes-depois.png", "task78-conta-antes-depois.png",
              "task78-conta-estados.png", "task78-ipad-antes-depois.png"):
        pth = mock / n
        if not pth.is_file():
            sheets_ok = False
            continue
        d = pth.read_bytes()
        if d[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", d[16:24])[0] != 1440:
            sheets_ok = False
    old_ok = all((mock / n).is_file() for n in (
        "ex-bypass-iphone.png", "ex-bypass-conectada-iphone.png", "ex-bypass-conectando-iphone.png",
        "ex-bypass-preparo-iphone.png", "ex-bypass-indisponivel-iphone.png", "ex-bypass-ipad.png",
        "ex-conta-iphone.png", "ex-conta-ipad.png"))
    gen_ok = (root / "Design" / "preview" / "make_task78_preview.py").is_file() and \
        (root / "Design" / "preview" / "task78-bypass-antes-depois.html").is_file()
    report.check(imgs_ok and sheets_ok and old_ok and gen_ok,
                 "task-78: previews antes×depois (6 BYPASS + 3 CONTA + 2 iPad + 4 pranchas + gerador/HTML) ausentes")

    report.check(all(x in readme for x in ("task-78", "5.14", "EXSurfaceStyleHero", "presets",
                                           "task78-bypass-antes-depois.png", "task78-conta-antes-depois.png",
                                           "DIAGNÓSTICO")) and
                 all(x in builddoc for x in ("task-78", "EXSurfaceStyleHero", "task78-bypass-antes-depois.png",
                                             "task78-conta-antes-depois.png", "EXBypassViewController.m")) and
                 all(x in design for x in ("15.23", "task-78", "EXSurfaceStyleHero", "BYPASS", "CONTA")),
                 "task-78: README/BUILD/EXTERNAL-DESIGN sem a seção do redesign (previews/tokens)")
    report.check("<string>1.2.9</string>" in info and "<string>24</string>" in info and
                 'EXAPIBuild = @"24"' in rd("EXAPIClient.m") and
                 'EXSecurityExpectedAppVersion = @"1.2.9"' in rd("EXSecurityGuard.m") and
                 "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa" in wf,
                 "task-78: NÃO fazer bump — 1.2.7/build 21 deve permanecer (1.2.7/22 é do lead)")


def check_anticrack_task75(root: Path, report: Report) -> None:
    """task-75 (1.2.7/21): anticrack extra + atestação app_integrity (task-76).

    Checa: anti-injeção por imagens dyld (marcadores split; sem falso positivo
    por path), env DYLD/FRIDA + portas Frida ampliadas, allowlist de bundles
    (MHA/appid-sagittarius/standard), executable/versão/build hard, identidade
    de assinatura SOFT (identity_ok; SecStaticCodeCheckValidity não é gate),
    atestação no login + header X-EX-INTEGRITY (canonical/HMAC inalterados),
    mapeamento integrity_failed/429 não-fatal, reporte público
    /api/external/integrity (sem key/token; throttled), Keychain avaliado e docs.
    """
    guard = (root / "EXSecurityGuard.m").read_text(encoding="utf-8", errors="replace")
    guard_h = (root / "EXSecurityGuard.h").read_text(encoding="utf-8", errors="replace")
    api = (root / "EXAPIClient.m").read_text(encoding="utf-8", errors="replace")
    api_h = (root / "EXAPIClient.h").read_text(encoding="utf-8", errors="replace")
    session = (root / "EXSession.m").read_text(encoding="utf-8", errors="replace")
    kc = (root / "EXKeychain.m").read_text(encoding="utf-8", errors="replace")
    models = (root / "EXModels.m").read_text(encoding="utf-8", errors="replace")
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")
    contract = (root / "EXTERNAL-SECURITY-CONTRACT.md").read_text(encoding="utf-8", errors="replace")
    guard_code = "\n".join(ln for ln in guard.splitlines() if not ln.lstrip().startswith("//"))

    report.check(all(x in guard for x in (
        "#import <mach-o/dyld.h>", "_dyld_image_count", "_dyld_get_image_name",
        "isSuspiciousInjectedImagePath:", "EXSecurityHardInjectedImages",
        "hardInjectedImageMarkers", "softTweakImageMarkers",
        "isHardInjectedImagePath:", "isSoftTweakImagePath:",
        "EXSecurityThreatInjectedLibrary", "27044",
        '[key hasPrefix:@"DYLD_"]', '[key hasPrefix:@"FRIDA_"]',
        "/usr/lib/libcycript.dylib", "P_TRACED", "PT_DENY_ATTACH", "EXTERNAL_SIMULATOR")),
        "task-75: anti-injeção dyld/portas/env/JB ausente em EXSecurityGuard.m")
    report.check(guard.count("stringByAppendingString:") >= 10
                 and 'stringByAppendingString:@"strate"' in guard
                 and 'stringByAppendingString:@"kit"' in guard,
                 "task-75: marcadores de imagens devem ser split-string (obfuscação leve)")
    report.check(all(x in guard for x in (
        '@"com.apple.mobile.MobileHouseArrest"', '@"sagittarius3983.giraffe7620"',
        '@"com.proxyremote.externalios"', 'EXSecurityExpectedAppVersion = @"1.2.9"',
        'EXSecurityExpectedAppBuild = @"24"', 'EXSecurityExpectedExecutable = @"ExternalIOS"',
        "allowedBundleIdentifiers", "SecTaskCopyValueForEntitlement", "SecTaskCopySigningIdentifier",
        'CFSTR("application-identifier")', "signingIdentityCoherent",
        "EXSecurityThreatBundleMismatch", "EXSecurityThreatBuildMismatch")),
        "task-75: allowlist/identidade/versão/SecTask ausentes em EXSecurityGuard")
    detect_start = guard.find("- (EXSecurityThreat)_detectThreat")
    detect_end = guard.find("- (BOOL)isCompromised", detect_start)
    detect = guard[detect_start:detect_end] if detect_start >= 0 and detect_end > detect_start else ""
    report.check("EXSecurityThreatSignature" not in detect
                 and "EXSecurityBundleIdentityValid()" in detect
                 and "EXSecurityBuildIdentityValid()" in detect,
                 "task-75: bundle/build hard e assinatura soft (Signature fora do _detectThreat)")
    report.check("EXSecurityHardInjectedImages()" in detect
                 and "EXSecuritySoftInjectedImageNames()" not in detect,
                 "task-75: _detectThreat deve usar só imagens HARD (soft tweaks vão para o attestation)")
    report.check("/usr/lib/libellekit.dylib" not in guard
                 and "/Library/TweakInject" not in guard
                 and "/var/jb/usr/lib/libellekit.dylib" not in guard,
                 "task-75: libs soft (ElleKit/TweakInject) não podem virar path hard novo")
    report.check("SecStaticCodeCheckValidity" not in guard_code,
                 "task-75: SecStaticCodeCheckValidity/CDHash não podem ser gate")
    report.check(all(x in guard for x in (
        '@"schema": @1', '@"guard": compromised ? @"compromised" : @"ok"',
        '@"threat": [self threatIdentifier]', '@"identity_ok": @(identityCoherent)',
        '@"soft_signals":', '@"injected_images":', '@"identity_mismatch"', '@"tweak_image"',
        '@"signing_id":', '@"application_identifier":', '@"ts": @((int64_t)[NSDate.date timeIntervalSince1970])')),
        "task-75: attestationDictionary sem schema/guard/threat/identity_ok/soft_signals/injected_images/ts")
    report.check("isSuspiciousInjectedImagePath:" in guard_h
                 and "attestationDictionary" in guard_h
                 and "signingIdentityCoherent" in guard_h,
                 "task-75: API pública da guarda (attestation/identity) ausente no header")

    report.check(all(x in api for x in (
        "appIntegrityPayload", "appIntegrityHeaderValue", "X-EX-INTEGRITY",
        '@"device_id"', '@"os_build"', '@"machine"', '@"route"',
        'body[@"app_integrity"] = [self appIntegrityPayload]',
        "attestationDictionary", "EXBase64Encode")),
        "task-75: app_integrity (login/header/payload device) ausente em EXAPIClient")
    plain_start = api.find("- (NSMutableURLRequest *)_plainRequestForPath:")
    plain_end = api.find("#pragma mark", plain_start + 10)
    plain = api[plain_start:plain_end] if plain_start >= 0 else ""
    report.check("appIntegrityHeaderValue" in plain and '@"X-EX-INTEGRITY"' in plain,
                 "task-75: header X-EX-INTEGRITY deve ser setado em _plainRequestForPath (todas as requests)")
    signed_start = api.find("- (nullable NSMutableURLRequest *)_signedRequestForMethod:")
    signed_end = api.find("#pragma mark Envelope opening", signed_start)
    signed = api[signed_start:signed_end] if signed_start >= 0 and signed_end > signed_start else ""
    report.check('EXR2|REQ|%@|%@|%lld|%@|%@' in signed and "X-EX-INTEGRITY" not in signed,
                 "task-75: canonical EXR2|REQ/HMAC devem ficar inalterados (header fora do canonical)")
    report.check('isEqualToString:@"integrity_failed"' in api
                 and "EXErrorCodeSecurityBlocked" in api
                 and "o ambiente deste aparelho não foi aceito pelo servidor" in api,
                 "task-75: integrity_failed deve mapear para erro genérico não-fatal")
    fatal = models[models.find("BOOL EXErrorIsCredentialFatal"):models.find("#pragma mark - SHA-1")]
    report.check("EXErrorCodeSecurityBlocked" not in fatal and "EXErrorCodeRateLimited" not in fatal,
                 "task-75: SecurityBlocked/RateLimited não podem ser credenciais fatais (não limpar Keychain)")
    report.check('"/api/external/integrity"' in api and "reportIntegrityIfNeeded" in api
                 and "reportIntegrityIfNeeded" in api_h and "reportIntegrityIfNeeded" in session
                 and "600.0" in api
                 and "NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request" in api,
                 "task-75: reporte best-effort /api/external/integrity ausente")
    rep_start = api.find("- (void)reportIntegrityIfNeeded")
    rep_end = api.find("#pragma mark Request construction", rep_start)
    rep = api[rep_start:rep_end] if rep_start >= 0 and rep_end > rep_start else ""
    report.check(rep and "Authorization" not in rep and "Bearer" not in rep and "sessionToken" not in rep,
                 "task-75: reporte de compromise não pode levar key/token/Authorization")
    report.check("X-EX-INTEGRITY" not in rep or "appIntegrityHeaderValue" in rep,
                 "task-75: reporte deve usar o mesmo header de atestação (via _plainRequestForPath)")
    report.check("kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly" in kc
                 and "kSecAttrSynchronizable" in kc and "@NO" in kc
                 and "kSecUseDataProtectionKeychain" in kc
                 and "kSecAttrAccessibleWhenUnlockedThisDeviceOnly" not in kc,
                 "task-75: Keychain deve manter AfterFirstUnlockThisDeviceOnly/Sync NO/DataProtection")
    report.check("WhenUnlockedThisDeviceOnly" in contract
                 and "AfterFirstUnlockThisDeviceOnly" in contract,
                 "task-75: contrato deve documentar a avaliação do Keychain")
    report.check((root / "tests" / "test_external_ios_anticrack.py").is_file(),
                 "task-75: tests/test_external_ios_anticrack.py ausente")
    report.check(all(x in readme for x in (
        "task-75", "app_integrity", "X-EX-INTEGRITY", "_dyld_image_count",
        "identity_ok", "/api/external/integrity", "task-76",
        "soft_signals", "injected_images", "softTweakImageMarkers")),
        "task-75: EXTERNAL-README sem a seção 5.11 (anticrack/attestação)")
    report.check(all(x in builddoc for x in (
        "task-75", "app_integrity", "X-EX-INTEGRITY", "_dyld_image_count",
        "identity_ok", "/api/external/integrity", "task-76",
        "soft_signals", "injected_images", "softTweakImageMarkers")),
        "task-75: BUILD-EXTERNAL sem o Apêndice I (task-75)")
    report.check(all(x in contract for x in (
        "task-75", "app_integrity", "X-EX-INTEGRITY", "_dyld_image_count",
        "identity_ok", "/api/external/integrity", "task-76",
        "soft_signals", "injected_images", "softTweakImageMarkers")),
        "task-75: EXTERNAL-SECURITY-CONTRACT sem a seção task-75 (cliente/attestação)")


def check_anticrack_task79(root: Path, report: Report) -> None:
    """task-79 (1.2.7/build 22): anticrack contra o @IOSIPACrack.

    Checa: EXSessionCertificate (ECDSA P-256/SHA-256 com a pública pinada,
    claims/fn Base64/ticket/gate C), gate real em EXRootController +
    EXSession._applyPayload + EXAPIClient + EXInjector (sem confiar em
    isAuthenticated), activation_ticket/X-EX-TICKET/X-EX-SESSION-CERT,
    bloqueio duro de injeção/TrollFools/repack (C probe + load commands +
    Frameworks/.troll-fools/.bak + Info SBAppUsesLocalNotifications + marcas
    FORGED_/XXXX), Keychain/erros, docs/contrato §12 e relatório do crack.
    """
    cert_h = (root / "EXSessionCertificate.h").read_text(encoding="utf-8", errors="replace")
    cert_m = (root / "EXSessionCertificate.m").read_text(encoding="utf-8", errors="replace")
    guard = (root / "EXSecurityGuard.m").read_text(encoding="utf-8", errors="replace")
    guard_h = (root / "EXSecurityGuard.h").read_text(encoding="utf-8", errors="replace")
    api = (root / "EXAPIClient.m").read_text(encoding="utf-8", errors="replace")
    api_h = (root / "EXAPIClient.h").read_text(encoding="utf-8", errors="replace")
    session = (root / "EXSession.m").read_text(encoding="utf-8", errors="replace")
    root_c = (root / "EXRootController.m").read_text(encoding="utf-8", errors="replace")
    injector = (root / "EXInjector.m").read_text(encoding="utf-8", errors="replace")
    keychain = (root / "EXKeychain.m").read_text(encoding="utf-8", errors="replace")
    models_h = (root / "EXModels.h").read_text(encoding="utf-8", errors="replace")
    models_m = (root / "EXModels.m").read_text(encoding="utf-8", errors="replace")
    readme = (root / "EXTERNAL-README.md").read_text(encoding="utf-8", errors="replace")
    builddoc = (root / "BUILD-EXTERNAL.md").read_text(encoding="utf-8", errors="replace")
    contract = (root / "EXTERNAL-SECURITY-CONTRACT.md").read_text(encoding="utf-8", errors="replace")
    analysis_candidates = [root.parent / "crack-analysis" / "IOSIPACRACK-ANALYSIS.md",
                           root / "CRACK-ANALYSIS-IOSIPACrack.md"]
    analysis = next((p.read_text(encoding="utf-8", errors="replace") for p in analysis_candidates if p.is_file()), "")

    report.check((root / "EXSessionCertificate.h").is_file()
                 and (root / "EXSessionCertificate.m").is_file()
                 and (root / "tests" / "test_external_ios_anticrack_cert.py").is_file(),
                 "task-79: EXSessionCertificate.{h,m}/teste novo ausentes")
    report.check(all(x in cert_h + cert_m for x in (
        "SecKeyCreateWithData", "SecKeyVerifySignature",
        "kSecKeyAlgorithmECDSASignatureMessageX962SHA256",
        "kSecAttrKeyTypeECSECPrimeRandom", "pinnedServerPublicKeyData",
        'EXSessionCertificateRequiredBuild = @"22"',
        'EXSessionCertificateExpectedKid = @"ex-k1"',
        "fingerprintForPayloadFunctions:", "verifySessionCertificateInPayload:",
        "verifyActivationTicket:", "EXSessionCertificateGateIsOpen",
        "EXSessionCertificateResetGate", "EXSecurityHardTamperDetected()")),
        "task-79: módulo do certificado/ticket/gate C incompleto")
    report.check(all(x in cert_m for x in (
        '@"v", @"sid", @"kid", @"did", @"ths", @"fn", @"act", @"iat", @"exp", @"bld"',
        '@"v", @"jti", @"sid", @"kid", @"did", @"ths", @"fid"',
        '@"ash", @"asz", @"iat", @"exp", @"bld"',
        'stringByAppendingFormat:@"#act=%@"', 'componentsJoinedByString:@";"',
        'hasAsset ? [NSString stringWithFormat:@"%llu", rawSize] : @""',
        "strcmp", "exp - iat", "jti", "assetRawSha1Hex.lowercaseString")),
        "task-79: claims/fn Base64/ticket do certificado divergentes do contrato §11")
    report.check("pinnedServerPublicKeyData" in api_h + api
                 and "EXBase64Decode(EXAPIPinnedServerPublicKeyBase64, 65)" in api
                 and "EXAPIExpectedKid" in api,
                 "task-79: chave pública P-256 pinada não exposta/verificada")

    report.check(all(x in api for x in (
        '"X-EX-SESSION-CERT"', '"X-EX-TICKET"', 'rangeOfString:@"/asset"',
        "EXAPIBase64JSONHeaderValue", "sessionCertificateExpiresAt > now",
        "certificateExemptPath", 'isEqualToString:@"/api/external/me"',
        'isEqualToString:@"/api/external/logout"', "sessionCertificateExpiresWithin:",
        "EXSecurityHardTamperDetected()", "EXSessionCertificateGateIsOpen()",
        'isEqualToString:@"session_cert_invalid"', 'isEqualToString:@"forged_token"',
        'isEqualToString:@"activation_ticket_invalid"', "EXErrorCodeSessionCertificate",
        "adoptSessionCertificate:", "adoptActivationTicket:")),
        "task-79: headers/erros/gate de cert/ticket ausentes em EXAPIClient")
    report.check("EXR2|REQ|%@|%@|%lld|%@|%@" in api
                 and 'X-EX-SESSION-CERT' not in api[api.find("EXR2|REQ|"):api.find("EXR2|REQ|") + 120],
                 "task-79: canonical/HMAC devem permanecer inalterados (headers fora do canonical)")
    report.check("sessionCertificateExpiresAt > now + 30" not in api,
                 "task-79/F-V9-1: header do cert deve ser enviado enquanto exp>now (não cortar 30s antes)")

    report.check(all(x in session for x in (
        "EXSessionCertificate verifySessionCertificateInPayload:json token:token",
        "verifyActivationTicket:json[@\"activation_ticket\"]",
        "EXSecurityHardTamperDetected()", "EXSessionObjectHasForgedMarker(json, 0)",
        "EXSessionStringHasForgedMarker(token)", "EXErrorCodeSessionCertificate",
        "_finishSessionCertificateFailure:", "EXSessionCertificateResetGate()",
        "adoptSessionCertificate:sessionCertificate", "adoptActivationTicket:activationTicket",
        "adoptActivationTicket:nil", "EXSessionCertificate isEnforcementRequired",
        "sessionCertificateExpiresWithin:60", "refreshWithCompletion:",
        "sessionEncKey.length != 32",
        "loadSessionCertificateJSON", "setFunctionID:targetID active:YES token:")),
        "task-79: EXSession sem validação de cert/ticket/gate/forged markers/reconcile")
    report.check(session.index("verifySessionCertificateInPayload:json token:token")
                 < session.index("self.state = EXSessionStateAuthenticated"),
                 "task-79: _applyPayload deve validar o cert antes de aplicar estado")
    report.check(all(x in root_c for x in (
        "EXRootSessionGateIsOpen", "EXSecurityHardTamperDetected()",
        "EXSessionCertificateGateIsOpen()", "EXMainTabController",
        "ex_appWillEnterForeground", "refreshWithCompletion:")),
        "task-79: EXRootController sem gate C/foreground/revalidação")
    report.check(root_c.index("EXRootSessionGateIsOpen()") < root_c.index("EXMainTabController alloc")
                 and root_c.count("EXMainTabController alloc") == 1,
                 "task-79: MainTab deve ser criado somente após o gate de cert")
    report.check(all(x in injector for x in (
        "EXSecurityHardTamperDetected()", "EXSessionCertificateGateIsOpen()",
        "currentActivationTicket == nil", "isEnforcementRequired")),
        "task-79: EXInjector sem boundary gate/ticket independente")

    report.check(all(x in guard + guard_h for x in (
        "__attribute__((constructor))", "EXSecurityHardProbeRefresh",
        "EXSecurityHardTamperDetected", "EXSecurityHookProviderPresent",
        "_NSGetExecutablePath", "_dyld_image_count", "_dyld_get_image_name",
        "mach-o/loader.h", "LC_RPATH", "LC_LOAD_WEAK_DYLIB", "LC_LOAD_DYLIB",
        "MH_MAGIC_64", "Frameworks", ".troll-fools", ".bak",
        "IOSIPACrack", "TrollFools", "CydiaSubstrate", "ExternalIOS",
        "SBAppUsesLocalNotifications", "MSHookMessageEx",
        "EXSecurityThreatRepackaged", "repackImageMarkers")),
        "task-79: C probe/bloqueio duro de injeção/TrollFools/repack incompleto")
    report.check("repackImageMarkers" in guard
                 and 'stringByAppendingString:@"Crack"' in guard
                 and 'stringByAppendingString:@"Fools"' in guard
                 and "EXSecurityImageInsideAppBundle" in guard,
                 "task-79: marcadores do crack/bundle images devem ser split/bundle-aware")
    report.check("EXSecurityInfoTampered" in guard
                 and "SBAppUsesLocalNotifications" in guard
                 and "EXSecurityHardTamperDetected()" in guard[
                     guard.find("- (EXSecurityThreat)_detectThreat"):guard.find("- (BOOL)isCompromised")],
                 "task-79: _detectThreat deve consultar o C probe primeiro e Info tamper")

    report.check("EXKeychainSessionCertificateAccount" in keychain
                 and "saveSessionCertificateJSON" in keychain
                 and "loadSessionCertificateJSON" in keychain
                 and "EXKeychainSessionCertificateAccount" in keychain[keychain.find("clearSessionWithError"):],
                 "task-79: Keychain deve guardar/limpar session_cert com a sessão")
    report.check("EXErrorCodeSessionCertificate" in models_h
                 and "EXErrorCodeSessionCertificate" not in models_m[
                     models_m.find("BOOL EXErrorIsCredentialFatal"):models_m.find("#pragma mark - SHA-1")],
                 "task-79: EXErrorCodeSessionCertificate deve limpar sessão mas não ser fatal p/ key")
    report.check(all(x in readme + builddoc + contract for x in (
        "task-79", "task-80", "session_cert", "activation_ticket", "EXSessionCertificate",
        "X-EX-SESSION-CERT", "X-EX-TICKET", "IOSIPACrack", "TrollFools", "Frameworks",
        "LC_RPATH", "SBAppUsesLocalNotifications", "repackaged")),
        "task-79: docs/contrato sem a seção cliente §12/README §5.15/BUILD task-79")
    report.check("## 12." in contract and "## 11." in contract
                 and "task-79" in analysis and "1.2.7" in analysis,
                 "task-79: contrato §12/§11 ou anexo task-79 no relatório do crack ausentes")


def check_dual_active_task89(root: Path, report: Report) -> None:
    """task-89: ativação dupla (1 HS + HOLOGRAMA), cert/ticket build>=24 e
    EXInjector multi-alvo (assetindexer legado × shaders em backup-shaders)."""
    rd = lambda name: (root / name).read_text(encoding="utf-8", errors="replace")
    cert = rd("EXSessionCertificate.m")
    certh = rd("EXSessionCertificate.h")
    sess = rd("EXSession.m")
    sessh = rd("EXSession.h")
    api = rd("EXAPIClient.m")
    apih = rd("EXAPIClient.h")
    inj = rd("EXInjector.m")
    injh = rd("EXInjector.h")
    contract = rd("EXTERNAL-SECURITY-CONTRACT.md")
    readme = rd("EXTERNAL-README.md")
    builddoc = rd("BUILD-EXTERNAL.md")
    report.check('EXSessionCertificateRequiredBuild = @"22"' in cert
                 and "EXSessionCertificateRequiredBuild; // \"22\"" in certh
                 and 'EXSessionCertificateDualActiveBuild = @"24"' in cert
                 and "EXSessionCertificateDualActiveBuild; // \"24\"" in certh
                 and "isDualActiveRequiredForBuild:" in certh
                 and "fingerprintForPayloadFunctions:(nullable id)rawFunctions\n                                       activeFunctions:" in certh
                 and "canonicalActiveFunctionIDsForPayload:" in certh,
                 "task-89: cert dual build24/RequiredBuild22 constantes/helpers ausentes")
    report.check(all(x in cert for x in (
        "canonicalActiveFunctionIDsForPayload", "canonicalActiveClaimForPayload",
        "sort_order", 'componentsJoinedByString:@"+"', "holoCount > 1 || hsCount > 1",
        "fingerprintForPayloadFunctions:payload[@\"functions\"]",
        "activeFunctions:payload[@\"active_functions\"]",
        "fingerprintForPayloadFunctions:payload[@\"functions\"]\n                                           activeFunction:payload[@\"active_function\"]",
        "isDualActiveRequiredForBuild:build", "legacyOK", "holoOK", "activeSet",
        'dict[@"active"]')),
        "task-89: cert build24 act canônico/fn/legado 22-23 ausente")
    report.check(all(x in sessh for x in (
        "@property (nonatomic, copy, readonly) NSSet<NSString *> *activeFunctionIDs;",
        "@property (nonatomic, copy, readonly, nullable) NSString *activeHologramID;",
        "@property (nonatomic, strong, readonly, nullable) EXAssetInfo *activeHologramAsset;",
        "- (BOOL)isFunctionActive:(NSString *)functionID;",
        "- (void)deactivateFunctionWithID:(NSString *)functionID",
        "- (void)deactivateFunctionWithCompletion:",
        "- (void)activateFunctionWithID:(NSString *)functionID")),
        "task-89: EXSession.h sem activeFunctionIDs/isFunctionActive:/deactivateFunctionWithID:")
    report.check(all(x in sess for x in (
        "active_functions", "active_hologram_asset", "EXFunctionIdentifierIsHologram",
        "self.activeFunctionIDs = activeIDs", "self.activeHologramID = holoID",
        "setFunctionID:function.identifier active:YES",
        "setFunctionID:functionID active:NO", "isHolo ? self.activeHologramAsset : self.activeAsset",
        "setFunctionID:nil token:", "previousHoloAsset", "rollbackIDs",
        "failedIsHolo", "previousSlotID", "cleanupInactive", "holoActive",
        "setFunctionID:targetID active:YES", "applyFunctionAsset:freshFunction",
        "[self _resetActiveFunctionState]")),
        "task-89: EXSession sem estado dual/ativação-desativação por slot/rollback/reconcile")
    deact = sess[sess.find("- (void)deactivateFunctionWithID:"):]
    deact = deact[:deact.find("- (void)deactivateFunctionWithCompletion:")]
    report.check("setFunctionID:functionID active:NO" in deact
                 and "action:EXSessionFunctionActionDeactivate" in deact
                 and "setFunctionID:nil" not in deact
                 and "restoreOriginalForAsset:previousAsset" in deact,
                 "task-89: deactivateFunctionWithID deve usar active:false e nunca null-all")
    report.check(all(x in api for x in (
        '@"function_id": functionID, @"active": @YES', '@"function_id": functionID, @"active": @NO',
        '@"function_id": NSNull.null', "hologramAsset", "UnityFS",
        "rawData.length != (NSUInteger)rawSizeValue", "EXDataMatchesDigest")) and
                 "setFunctionID:(nullable NSString *)functionID\n                                           active:(BOOL)active" in apih,
                 "task-89: EXAPIClient active:true/false/null ou asset shader sem UnityFS ausente")
    report.check(all(x in injh for x in (
        "EXInjectorTargetKindAssetIndexer", "EXInjectorTargetKindShaders",
        "currentLocalStateForTargetKind:", "restoreOriginalForTargetKind:",
        "targetKindForAssetFilename:", "backupShadersDirectoryPath;")) and
                 'static NSString *const EXCanonicalShadersFilename =\n    @"shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D";' in inj
                 and 'static NSString *const EXShadersBackupFolderName = @"backup-shaders";' in inj,
                 "task-89: EXInjector sem enum/backup-shaders/canonical shaders")
    sapply = inj[inj.find("- (NSError *)_syncApplyShaderFunction:"):]
    sapply = sapply[:sapply.find("\n- (void)applyFunctionAsset:")]
    srest = inj[inj.find("- (NSError *)_syncRestoreShaderOriginalForAsset:"):]
    srest = srest[:srest.find("\n- (void)restoreOriginalWithCompletion:")]
    report.check(all(x in sapply for x in (
        "_syncPrepareShadersAccessWithContainer", "_expectedShadersFilename",
        "_syncLoadLocalStateForKind:EXInjectorTargetKindShaders",
        "_syncReadOriginalBackupForKind:EXInjectorTargetKindShaders",
        "_syncCreateFreshBackupForKind:EXInjectorTargetKindShaders",
        "_syncBaseMetadataForKind:EXInjectorTargetKindShaders",
        "[EXInjector backupShadersDirectoryPath]", "EX_syncWritePath(targetPath, download.data"))
        and "_expectedTargetFilename" not in sapply
        and "_syncApplyFunction:" not in sapply
        and "_syncCreateFreshBackupForTarget:" not in sapply,
        "task-89: apply shader não é isolado (kind Shaders/backup-shaders/prep próprio)")
    report.check(all(x in srest for x in (
        "_syncLoadLocalStateForKind:EXInjectorTargetKindShaders",
        "_syncReadOriginalBackupForKind:EXInjectorTargetKindShaders",
        "_syncClearAppliedMetadataForKind:EXInjectorTargetKindShaders",
        "_syncPrepareShadersAccessWithContainer", "_expectedShadersFilename"))
        and "_expectedTargetFilename" not in srest
        and "EX_syncWritePath(targetPath, originalData" in srest,
        "task-89: restore shader não é isolado (kind Shaders/backup-shaders)")
    report.check("targetKindForAssetFilename:function.asset.filename" in inj
                 and "_syncApplyShaderFunction:function token:token" in inj
                 and "targetKindForAssetFilename:activeAsset.filename" in inj
                 and "_syncRestoreShaderOriginalForAsset:activeAsset" in inj
                 and "_syncEnsureShadersBaselineBackupForTarget:shaderTarget" in inj
                 and "EXCanonicalShadersFilename" in inj
                 and "EXIsAssetIndexerName" not in inj[inj.find("- (BOOL)_syncLocateShadersTargetInContainer:"):inj.find("- (BOOL)_syncLocateTargetInContainer:")]
                 and "Shaders" not in inj[inj.find("- (NSError *)_syncApplyFunction:"):inj.find("- (NSError *)_syncApplyShaderFunction:")],
                 "task-89: dispatch multi-alvo/baseline shaders ou isolamento HS×shaders ausente")
    report.check("EXSecurityHardTamperDetected" in inj
                 and "EXSessionCertificateGateIsOpen" in inj
                 and "currentActivationTicket == nil" in inj
                 and '@"X-EX-SESSION-CERT"' in api and '@"X-EX-TICKET"' in api
                 and "certificateExemptPath" in api,
                 "task-89: gate C/ticket/headers F-V9-1 foram afrouxados")
    report.check(all(x in contract for x in (
        "task-89", "ativação dupla", "active_functions", "backup-shaders",
        "EXSessionCertificateDualActiveBuild", "EXSessionCertificateRequiredBuild=@\"22\"",
        "shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D")) and
                 all(x in readme.lower() for x in ("task-89", "ativação dupla", "active_functions", "backup-shaders"))
                 and all(x in builddoc.lower() for x in ("task-89", "ativação dupla", "active_functions", "backup-shaders")),
                 "task-89: contrato/README/BUILD sem a seção dual-active/shards")
    report.check((root / "tests/test_external_ios_dual_active.py").is_file()
                 and "check_dual_active_task89(root, report)" in rd("scripts/verify_external_ios.py"),
                 "task-89: teste dual-active/registro no verify ausente")


def check_ipa(path: Path, report: Report) -> None:
    if not report.check(path.is_file(), f"IPA não encontrado: {path}"):
        return
    try:
        archive = zipfile.ZipFile(path)
    except Exception as exc:  # noqa: BLE001
        report.check(False, f"{path.name}: ZIP inválido ({type(exc).__name__}: {exc})")
        return
    with archive:
        names = set(archive.namelist())
        prefix = f"Payload/{APP_NAME}.app"
        # task-60/task-87: a variante appid-sagittarius tem bundle próprio
        # (sagittarius3983.giraffe7620) e é o único IPA que pode diferir do MHA.
        is_appid_variant = "appid-sagittarius" in path.name.lower()
        info_path = f"{prefix}/Info.plist"
        exe_path = f"{prefix}/{APP_NAME}"
        report.check(info_path in names, f"{path.name}: {info_path} ausente")
        report.check(exe_path in names, f"{path.name}: executável {exe_path} ausente")
        report.check(f"{prefix}/Metadata.appintents/extract.actionsdata" in names,
                     f"{path.name}: Metadata.appintents ausente")
        report.check(f"{prefix}/Assets.car" in names, f"{path.name}: Assets.car ausente")
        stale = [name for name in names if "WQFiles.app" in name]
        report.check(not stale, f"{path.name}: Payload antigo WQFiles.app presente")
        if exe_path in names:
            info = archive.getinfo(exe_path)
            mode = (info.external_attr >> 16) & 0o777
            report.check(bool(mode & stat.S_IXUSR), f"{path.name}: executável sem bit de execução")
        if info_path in names:
            try:
                info = plistlib.loads(archive.read(info_path))
            except Exception as exc:  # noqa: BLE001
                report.check(False, f"{path.name}: Info.plist inválido ({type(exc).__name__})")
            else:
                check_info(info, report, label=f"{path.name}:Info.plist",
                           allowed_bundles=((EXPECTED_BUNDLE_ID, "sagittarius3983.giraffe7620")
                                            if is_appid_variant else None))
                report.check(info.get("WQBuildCommit") is None or isinstance(info.get("WQBuildCommit"), str),
                             f"{path.name}: WQBuildCommit inválido")
    report.check(zipfile.is_zipfile(path), f"{path.name}: não é ZIP")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Verificador estático EXTERNAL IOS")
    parser.add_argument("--root", default=str(Path(__file__).resolve().parents[1]),
                        help="diretório do fork (default: pai de scripts/)")
    parser.add_argument("--ipa", action="append", default=[],
                        help="IPA/TIPA a validar (pode repetir)")
    args = parser.parse_args(argv)

    if hasattr(sys.stdout, "reconfigure"):
        try:
            sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        except Exception:
            pass

    root = Path(args.root).resolve()
    report = Report()
    print(f"== EXTERNAL IOS: verificação estática ({root}) ==")

    info_path = root / "Info.plist"
    if report.check(info_path.is_file(), "Info.plist ausente"):
        info = load_plist(info_path, report)
        if info is not None:
            check_info(info, report)
    check_entitlements(root, report)
    check_build(root, report)
    check_workflow(root, report)
    check_api_v2(root, report)
    check_kernel(root, report)
    check_ui_task38(root, report)
    check_backup_task39(root, report)
    check_badquery_task40(root, report)
    check_login_task42(root, report)
    check_worse_query_task43(root, report)
    check_bypass_task47(root, report)
    check_bypass_vpn_task49(root, report)
    check_write_diag_task50(root, report)
    check_task60(root, report)
    check_backup_original_task72(root, report)
    check_ui_task73(root, report)
    check_ui_task74(root, report)
    check_task77(root, report)
    check_task78(root, report)
    check_anticrack_task75(root, report)
    check_anticrack_task79(root, report)
    check_dual_active_task89(root, report)

    for ipa in args.ipa:
        check_ipa(Path(ipa).resolve(), report)

    print(f"\n{report.ok} checks OK, {len(report.errors)} falha(s), {len(report.warnings)} aviso(s)")
    if report.errors:
        print("FALHAS:")
        for error in report.errors:
            print(f"  - {error}")
        return 1
    print("EXTERNAL IOS: verificação estática OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
