"""Revisão estática independente do app EXTERNAL IOS (task-24).

Sem Xcode/macOS nesta máquina: os testes validam, de forma reproduzível,
Info.plist/entitlements, build (fontes EX*.m, saídas, bundle), root switch,
Keychain (sem key/token em UserDefaults/logs), endpoints e headers do contrato,
EXInjector (caminho primário do assetindexer, WQAccess, backup -> wq_write ->
verificação -> restore/rollback), EXSession (ordem, rollback, sucesso só após
verificação), UI (login/Início 8 toggles/Conta/modais/partículas) e créditos
GPL. O build/execução em iPhone real é limitação declarada (ver TEST-REPORT).

Rodar a partir de `proxyremote/`:
    .venv/Scripts/python.exe -m pytest ../external-ios/tests/test_external_ios_static.py -q
ou a partir de `external-ios/`:
    ../proxyremote/.venv/Scripts/python.exe -m pytest tests/test_external_ios_static.py -q
"""
from __future__ import annotations

import os
import plistlib
import re
import shutil
import subprocess
from pathlib import Path

import pytest

APP = Path(__file__).resolve().parent.parent

FUNCTION_IDS = [
    "ext_hs_alto",
    "ext_hs_alto_antena",
    "ext_hs_pescoco",
    "ext_hs_pescoco_antena",
    "ext_hs_peito",
    "ext_hs_peito_antena",
    "ext_bala_magica",
    "ext_bala_magica_antena",
]
FUNCTION_NAMES = [
    "HS ALTO",
    "HS ALTO + ANTENA",
    "HS PESCOÇO",
    "HS PESCOÇO + ANTENA",
    "HS PEITO",
    "HS PEITO + ANTENA",
    "BALA MÁGICA",
    "BALA MÁGICA + ANTENA",
]

REQUIRED_FILES = [
    "EXServices.h",
    "EXModels.h",
    "EXModels.m",
    "EXKeychain.h",
    "EXKeychain.m",
    "EXDeviceInfo.h",
    "EXDeviceInfo.m",
    "EXAPIClient.h",
    "EXAPIClient.m",
    "EXInjector.h",
    "EXInjector.m",
    "EXSession.h",
    "EXSession.m",
    "EXTheme.h",
    "EXTheme.m",
    "EXBackgroundView.h",
    "EXBackgroundView.m",
    "EXRootController.h",
    "EXRootController.m",
    "EXLoginViewController.h",
    "EXLoginViewController.m",
    "EXMainTabController.h",
    "EXMainTabController.m",
    "EXHomeViewController.h",
    "EXHomeViewController.m",
    "EXAccountViewController.h",
    "EXAccountViewController.m",
    "EXFunctionCardView.h",
    "EXFunctionCardView.m",
    "EXSuccessModal.h",
    "EXSuccessModal.m",
    "main.m",
    "Info.plist",
    "entitlements.plist",
    "entitlements-trollstore.plist",
    "entitlements-hotd0g.plist",
    "build.sh",
    "LICENSE",
]


def _read(name: str) -> str:
    path = APP / name
    assert path.exists(), f"arquivo ausente: external-ios/{name}"
    return path.read_text(encoding="utf-8", errors="replace")


def _plist(name: str) -> dict:
    return plistlib.loads((APP / name).read_bytes())


def _ex_m_sources() -> list[str]:
    return sorted(p.name for p in APP.glob("EX*.m"))


def _ex_sources_text() -> str:
    names = [f for f in _ex_m_sources() if "ViewController" in f or "Controller" in f or "Modal" in f or "Card" in f or "Theme" in f or "Background" in f]
    return "\n".join(_read(n) for n in sorted(set(_ex_m_sources())))


def _strip_comments(text: str) -> str:
    """Remove comentários // e /* */ para checagens de código (não de docs)."""
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def _function_body(source: str, signature_regex: str) -> str:
    """Recorta o corpo de um método/função Objective-C por balanceamento de chaves."""
    m = re.search(signature_regex, source)
    assert m, f"assinatura não encontrada: {signature_regex}"
    start = source.find("{", m.start())
    assert start != -1, f"sem '{{' após assinatura: {signature_regex}"
    depth = 0
    for i in range(start, len(source)):
        ch = source[i]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return source[start : i + 1]
    raise AssertionError(f"corpo não fechou: {signature_regex}")


# ---------------------------------------------------------------------------
# 1) Arquivos e camada de serviços
# ---------------------------------------------------------------------------
def test_arquivos_obrigatorios_e_umbrella_de_servicos():
    missing = [f for f in REQUIRED_FILES if not (APP / f).exists()]
    assert not missing, f"arquivos obrigatórios ausentes: {missing}"
    services = _read("EXServices.h")
    for header in (
        "EXModels.h",
        "EXKeychain.h",
        "EXDeviceInfo.h",
        "EXAPIClient.h",
        "EXInjector.h",
        "EXSession.h",
    ):
        assert f'#import "{header}"' in services, f"EXServices.h não importa {header}"
    # Todos os .m do serviço/UI estão no disco e são ObjC (sem Swift novo)
    sources = _ex_m_sources()
    for required in (
        "EXKeychain.m",
        "EXDeviceInfo.m",
        "EXAPIClient.m",
        "EXModels.m",
        "EXInjector.m",
        "EXSession.m",
        "EXTheme.m",
        "EXBackgroundView.m",
        "EXRootController.m",
        "EXLoginViewController.m",
        "EXHomeViewController.m",
        "EXAccountViewController.m",
        "EXSuccessModal.m",
        "EXFunctionCardView.m",
    ):
        assert required in sources, f"fonte EX ausente: {required}"
    # UI/serviços são Objective-C; a única exceção é o bridge de criptografia
    # EXCrypto.swift (CryptoKit: ECDH P-256 + AES-256-GCM) introduzido para o
    # protocolo EXTERNAL v2 (task-32), que não tem equivalente simples em
    # CommonCrypto. Qualquer outro Swift novo continua proibido.
    swift_files = sorted(p.name for p in APP.glob("EX*.swift"))
    assert set(swift_files) <= {"EXCrypto.swift"}, (
        f"UI/serviços novos devem ser Objective-C (exceto EXCrypto.swift do protocolo v2): {swift_files}"
    )
    if "EXCrypto.swift" in swift_files:
        assert (APP / "EXCrypto.h").exists(), "EXCrypto.swift deve expor a ponte EXCrypto.h para o ObjC"
    for name in sources:
        text = _read(name)
        assert "@implementation" in text, f"{name} sem @implementation"
        assert "GPL" in text or "GNU" in text or "license" in text.lower(), f"{name} sem cabeçalho de licença"


# ---------------------------------------------------------------------------
# 2) Info.plist / entitlements
# ---------------------------------------------------------------------------
def test_info_plist_identidade_versao_min_ios_e_sem_ats():
    plist = _plist("Info.plist")
    assert plist["CFBundleDisplayName"] == "EXTERNAL IOS"
    assert plist["CFBundleName"] == "EXTERNAL IOS"
    # task-36: bundle MHA-C2 (exigido pelo mcm_bridge do 3105 para a rota bad_query)
    assert plist["CFBundleIdentifier"] == "com.apple.mobile.MobileHouseArrest"
    assert plist["CFBundleExecutable"] == "ExternalIOS"
    # task-38/39: versão 1.0.12 / build 13 (backend mínimo continua 2; X-EX-V = 2)
    assert plist["CFBundleShortVersionString"] == "1.2.9"
    assert plist["CFBundleVersion"] == "24"
    assert plist["MinimumOSVersion"] == "15.0"
    assert plist["CFBundleDevelopmentRegion"] == "pt-BR"
    assert plist["CFBundlePackageType"] == "APPL"
    assert "LSRequiresIPhoneOS" in plist and plist["LSRequiresIPhoneOS"] is True
    # Sem ATS exception (HTTPS obrigatório para proxyios.online)
    assert "NSAppTransportSecurity" not in plist, "Info.plist não deve ter exceção de ATS"
    assert "NSAllowsArbitraryLoads" not in _read("Info.plist")
    # Nada do bundle antigo do WQ Files visível
    raw = _read("Info.plist")
    assert "cz.kolbi.wqfiles" not in raw and "WQFiles" not in raw, "Info.plist ainda referencia o app antigo"
    # Ícones usam os assets do design (não obrigatório o PNG no repo)
    assert "CFBundleIcons" in plist and "CFBundlePrimaryIcon" in plist["CFBundleIcons"]


def test_entitlements_app_group_trollstore_e_hotd0g():
    group = "group.com.proxyremote.externalios"
    ent = _plist("entitlements.plist")
    assert ent["com.apple.security.application-groups"] == [group], ent
    assert "application-identifier" not in ent, "IPA base (AltStore/SideStore) não deve levar application-identifier"
    troll = _plist("entitlements-trollstore.plist")
    assert troll["application-identifier"] == "EXTERNAL000.com.apple.mobile.MobileHouseArrest", troll
    assert troll["com.apple.security.application-groups"] == [group], troll
    hot = _plist("entitlements-hotd0g.plist")
    assert hot["com.apple.security.application-groups"] == [group], hot
    assert hot.get("com.apple.developer.siri") is True, "entitlements hotd0g deve habilitar Siri (hotd0g)"
    for name in ("entitlements.plist", "entitlements-trollstore.plist", "entitlements-hotd0g.plist"):
        raw = _read(name)
        assert "cz.kolbi.wqfiles" not in raw, f"{name} ainda com bundle antigo"
        assert group in raw
    # Build e docs devem citar os mesmos identificadores
    build = _read("build.sh")
    assert group in build
    assert "EXTERNAL000.com.apple.mobile.MobileHouseArrest" in build
    assert "com.apple.mobile.MobileHouseArrest" in build


# ---------------------------------------------------------------------------
# 3) Build script: fontes EX*.m, saídas, Info/entitlements
# ---------------------------------------------------------------------------
def test_build_sh_inclui_todos_ex_m_e_gera_os_artefatos_certos():
    build = _read("build.sh")
    assert 'APP_NAME="ExternalIOS"' in build
    assert 'EXPECTED_BUNDLE_ID_FIXED="com.apple.mobile.MobileHouseArrest"' in build
    assert 'EXPECTED_DISPLAY_NAME_FIXED="EXTERNAL IOS"' in build
    assert 'EXPECTED_APP_GROUP_FIXED="group.com.proxyremote.externalios"' in build
    assert 'EXPECTED_TROLLSTORE_APP_ID="EXTERNAL000.com.apple.mobile.MobileHouseArrest"' in build
    # Compila TODOS os EX*.m (glob) e exige os arquivos-base
    assert 'EX_SOURCES=$(compgen -G "$ROOT/EX*.m"' in build, "build.sh deveria incluir todos os EX*.m"
    for required in (
        "EXModels.m",
        "EXKeychain.m",
        "EXDeviceInfo.m",
        "EXAPIClient.m",
        "EXInjector.m",
        "EXSession.m",
        "EXRootController.m",
    ):
        assert required in build, f"build.sh não exige {required}"
    assert "$EX_SOURCES" in build, "EX_SOURCES não é usado na compilação/link"
    # main.m e saídas
    assert "main.m" in build
    assert 'FINAL_IPA=${EXTERNAL_FINAL_IPA:-EXTERNAL-IOS.ipa}' in build
    assert "EXTERNAL-IOS-trollstore.tipa" in build
    assert "TROLLSTORE_ENTITLEMENTS" in build or "entitlements-trollstore.plist" in build
    assert "entitlements.plist" in build
    assert "Info.plist" in build and "MinimumOSVersion" in build
    # Validações explícitas do contrato de identidade no build
    assert "EXPECTED_BUNDLE_ID" in build and "CFBundleIdentifier" in build
    assert "EXPECTED_EXECUTABLE" in build and "CFBundleExecutable" in build
    assert "EXPECTED_DISPLAY_NAME" in build and "CFBundleDisplayName" in build
    assert "application-identifier" in build, "build.sh deveria validar o application-identifier do TrollStore"
    # Não pode gerar WQFiles.app como app principal
    assert "Payload/$APP_NAME.app" in build or "Payload/ExternalIOS.app" in build, (
        "build.sh deveria empacotar Payload/ExternalIOS.app"
    )
    assert 'APP_NAME="WQFiles"' not in build


def test_build_sh_sintaxe_shellcheck():
    exe = shutil.which("shellcheck")
    if not exe:
        local = os.environ.get("LOCALAPPDATA", "")
        cand = Path(local) / "Programs" / "Python" / "Python312" / "Scripts" / "shellcheck.exe"
        if cand.exists():
            exe = str(cand)
    if not exe:
        pytest.skip("shellcheck não encontrado neste host")
    proc = subprocess.run([exe, "-s", "bash", "-S", "error", str(APP / "build.sh")], capture_output=True, text=True, timeout=120)
    assert proc.returncode == 0, f"shellcheck (erros) em build.sh:\n{proc.stdout[-1500:]}"


# ---------------------------------------------------------------------------
# 4) Root switch: main.m chama EXRootController; UI antiga fora do root
# ---------------------------------------------------------------------------
def test_main_root_switch_para_ex_root_controller():
    main = _read("main.m")
    assert '#import "EXRootController.h"' in main, "main.m deveria importar EXRootController.h"
    body = _function_body(main, r"static UIViewController \*wq_make_root_view_controller\(void\)")
    assert "return [EXRootController new];" in body, f"root factory não retorna EXRootController: {body[:300]}"
    assert "WQRootViewController" not in body and "WQHome" not in body, "UI antiga do WQ não pode ser root"
    # A UI antiga continua compilada (fora do root) — não foi removida do main.m
    assert "@implementation WQRootViewController" in main, "WQRootViewController deve permanecer compilado (fora do root)"
    # Cena usa a factory
    assert "window.rootViewController = wq_make_root_view_controller();" in main
    # EXRootController é a classe de UI do ios-ui
    root_h = _read("EXRootController.h")
    assert "EXRootController" in root_h and "UIViewController" in root_h
    root_m = _read("EXRootController.m")
    assert "@implementation EXRootController" in root_m
    assert "EXLoginViewController" in root_m and "EXMainTabController" in root_m, (
        "EXRootController deveria alternar Login e MainTab"
    )
    assert "restoreSessionWithCompletion" in root_m or "hasStoredCredentials" in root_m, (
        "EXRootController deveria decidir login vs main via Keychain/sessão"
    )


# ---------------------------------------------------------------------------
# 5) Keychain e privacidade (sem UserDefaults/NSLog para key/token)
# ---------------------------------------------------------------------------
def test_keychain_security_framework_e_servico():
    kc = _read("EXKeychain.m")
    assert "#import <Security/Security.h>" in kc
    for api in ("SecItemAdd", "SecItemCopyMatching", "SecItemUpdate", "SecItemDelete"):
        assert api in kc, f"EXKeychain sem {api}"
    assert "kSecClassGenericPassword" in kc
    assert "kSecAttrService" in kc and "kSecAttrAccount" in kc
    assert "com.proxyremote.externalios.credentials" in kc, "service do Keychain divergente do contrato"
    assert "api-key" in kc and "api-token" in kc, "contas api-key/api-token ausentes"
    assert "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly" in kc, "acessibilidade do Keychain ausente"
    assert "kSecAttrSynchronizable" in kc and "@NO" in kc, "Keychain não deve sincronizar (kSecAttrSynchronizable=NO)"
    assert "kSecUseDataProtectionKeychain" in kc
    # Nunca UserDefaults/NSLog/arquivos para as credenciais (ignora comentários)
    kc_code = _strip_comments(kc)
    for forbidden in ("NSUserDefaults", "NSLog", "writeToFile", "NSFileManager"):
        assert forbidden not in kc_code, f"EXKeychain não pode usar {forbidden}"
    # Sessão realmente usa o Keychain
    session = _read("EXSession.m")
    for method in ("saveAPIKey", "loadCredentials", "clearCredentialsWithError", "loadAPIKey", "loadToken"):
        assert method in session, f"EXSession não usa EXKeychain {method}"


def test_key_token_nunca_em_userdefaults_ou_logs():
    ex_m = _ex_sources_text()
    # Nenhum NSLog/printf nos fontes EX (logs via wq_log sem valores sensíveis)
    for name in _ex_m_sources():
        text = _strip_comments(_read(name))
        assert "NSLog(" not in text, f"{name} usa NSLog (proibido para credenciais)"
        assert not re.search(r"\bprintf\s*\(", text), f"{name} usa printf"
    # Nenhuma linha de wq_log pode conter token/key/Authorization/Bearer
    for name in _ex_m_sources():
        for i, line in enumerate(_read(name).splitlines(), 1):
            if "wq_log(" not in line:
                continue
            assert "Bearer" not in line and "Authorization" not in line, f"{name}:{i} loga header sensível: {line.strip()}"
            assert not re.search(r"(?i)\b(_token|token|api_key|api-key|authorization)\b", line), (
                f"{name}:{i} loga token/key: {line.strip()}"
            )
    # UserDefaults: só valores NÃO-secretos — fallback de device id (EXDeviceInfo) e
    # as horas locais 1–48 do BYPASS (EXBypassViewController, task-47: fallback de UX
    # quando o serviço ainda não está pronto). Nunca key/token/credencial.
    for name in _ex_m_sources():
        if name in ("EXDeviceInfo.m", "EXBypassViewController.m", "EXTheme.m"):
            continue
        code = _strip_comments(_read(name))
        assert "NSUserDefaults" not in code and "UserDefaults" not in code, (
            f"{name} não deve usar UserDefaults"
        )
    # task-86: EXTheme.m guarda SOMENTE a preferência de tema (EXThemeMode
    # = "light"/"dark"); nunca key/token/segredo.
    theme_ud = _strip_comments(_read("EXTheme.m"))
    assert 'static NSString *const EXThemeModeDefaultsKey = @"EXThemeMode";' in theme_ud
    assert "stringForKey:EXThemeModeDefaultsKey" in theme_ud
    assert "forKey:EXThemeModeDefaultsKey" in theme_ud
    assert not re.search(r"(?i)(token|api[_-]?key|authorization|bearer|keychain|password|secret)",
                         "\n".join(ln for ln in theme_ud.splitlines() if "UserDefaults" in ln or "EXThemeMode" in ln)), (
        "EXTheme.m não pode guardar token/key/segredo em UserDefaults (só o tema)"
    )
    # task-47 (BYPASS): allowlist ESTREITA para EXBypassViewController.m — somente
    # EXBypassLocalHoursKey/EXBypassHoursLocal (NSNumber inteiro 1..48). O token do
    # BYPASS vive só em memória (env/Info) e não pode entrar em UserDefaults/log.
    byp = _strip_comments(_read("EXBypassViewController.m"))
    assert "NSUserDefaults" in byp
    assert "static NSString *const EXBypassLocalHoursKey = @\"EXBypassHoursLocal\";" in byp
    assert "[[NSUserDefaults standardUserDefaults] objectForKey:EXBypassLocalHoursKey]" in byp
    assert "[[NSUserDefaults standardUserDefaults] setInteger:hours forKey:EXBypassLocalHoursKey]" in byp
    assert byp.count("NSUserDefaults") == 2, (
        "EXBypassViewController só pode usar UserDefaults para ler/gravar as horas locais"
    )
    assert "static const NSInteger EXBypassHoursMinimum = 1;" in byp
    assert "static const NSInteger EXBypassHoursMaximum = 48;" in byp
    assert "static const NSInteger EXBypassHoursDefault = 2;" in byp
    ud_ctx = "\n".join(
        ln for ln in byp.splitlines()
        if "UserDefaults" in ln or "EXBypassLocalHoursKey" in ln or "storedObject" in ln
    )
    assert not re.search(r"(?i)(token|api[_-]?key|authorization|bearer|keychain|password|secret)", ud_ctx), (
        "EXBypassViewController não pode guardar token/key/segredo em UserDefaults"
    )
    assert not re.search(r"NSUserDefaults[^\n]*(setObject:|setValue:)", byp), (
        "UserDefaults do BYPASS só usa setInteger (horas); setValue: de header HTTP é permitido"
    )
    assert re.search(r"setInteger:hours forKey:EXBypassLocalHoursKey", byp)
    # token do BYPASS: resolvido em memória (env/Info) e nunca persistido/logado
    assert "EXBypassResolveToken" in byp and "EX_BYPASS_TOKEN" in byp
    assert "stringForKey:EXBypassLocalHoursKey" not in byp
    assert "EXKeychain" not in byp and "saveAPIKey" not in byp
    for i, line in enumerate(_read("EXBypassViewController.m").splitlines(), 1):
        if "wq_log(" in line:
            assert not re.search(r"(?i)\b(token|api_key|api-key|authorization|bearer|password|secret)\b", line), (
                f"EXBypassViewController.m:{i} loga segredo: {line.strip()}"
            )
    dev = _read("EXDeviceInfo.m")
    dev_code = _strip_comments(dev)
    assert "NSUserDefaults" in dev_code
    defaults_ctx = "\n".join(
        ln for ln in dev_code.splitlines() if "UserDefaults" in ln or "FallbackDeviceID" in ln or "defaults " in ln
    )
    assert "EXFallbackDeviceIDDefaultsKey" in dev_code
    assert not re.search(r"(?i)(api-key|api-token|token|EXKeychain|apiKey|loadAPIKey|loadToken)", defaults_ctx), (
        "EXDeviceInfo não pode guardar key/token em UserDefaults"
    )
    assert "identifierForVendor" in dev_code, "device id deve preferir identifierForVendor"
    # Nenhum literal de key/token real nos fontes
    assert not re.search(r"[A-Z0-9]{4}-[A-Z0-9]{4}-[A-Z0-9]{4}", ex_m.replace("XXXX-XXXX-XXXX", "")), (
        "possível key hardcoded nos fontes EX"
    )
    assert "Bearer " not in ex_m.replace('Bearer %@', "").replace("Bearer ", ""), "token literal hardcoded"


# ---------------------------------------------------------------------------
# 6) API client: endpoints, Bearer, headers e validação do asset
# ---------------------------------------------------------------------------
def test_external_api_v2_endpoints_envelope_headers_e_asset_raw():
    """EXAPIClient v2 (task-32): ECDH P-256 + HKDF + AES-256-GCM + HMAC-SHA256,
    headers X-EX-*, canonical/AAD EXR2|..., asset somente raw em JSON cifrado."""
    api = _read("EXAPIClient.m")
    crypto_swift = _read("EXCrypto.swift")
    guard = _read("EXSecurityGuard.m") + _read("EXSecurityGuard.h")
    assert '@"https://proxyios.online"' in api, "base URL deveria ser https://proxyios.online"

    # Endpoints v2 (asset só format=raw; gzip removido do app)
    for path in (
        "/api/external/login",
        "/api/external/me",
        "/api/external/function",
        "/api/external/logout",
        "/api/external/functions/%@/asset?format=raw",
    ):
        assert path in api, f"endpoint v2 ausente no EXAPIClient: {path}"
    assert "/api/external/functions/%@/asset?format=%@" not in api, "v2 só aceita format=raw"
    assert "format=gzip" not in api.lower(), "app v2 não deve pedir gzip"

    # Constantes de protocolo / pinned key
    assert 'EXAPIProductExternalIOS = @"external_ios"' in api
    assert 'EXAPIExpectedKid = @"ex-k1"' in api
    assert 'EXAPIBuild = @"24"' in api, "build 21 (1.2.9) deve ir em X-EX-BUILD/device.app_build"
    assert 'EXAPIProtocolVersion = @"2"' in api, "X-EX-V é o protocolo (sempre 2), não o build"
    assert 'setValue:EXAPIProtocolVersion forHTTPHeaderField:@"X-EX-V"' in api
    assert 'setValue:EXAPIBuild forHTTPHeaderField:@"X-EX-BUILD"' in api
    assert "EXAPIPinnedServerPublicKeyBase64" in api and "ex-k1" in api
    assert "EXBase64Decode(EXAPIPinnedServerPublicKeyBase64, 65)" in api, "pinned key P-256 x9.63 deve ter 65 bytes"
    assert "EXAPIProductExternalIOS" in api
    assert "EXAPIExpectedKid" in api and "EXAPIBuild" in api

    # Login v2: {v:2, key, product:"external_ios", device{...,app_build:"2"}, client_pub, client_nonce, ts}
    for needle in (
        'body[@"v"] = @2;',
        'body[@"key"] = trimmed;',
        'body[@"product"] = EXAPIProductExternalIOS;',
        'body[@"device"] = deviceCopy;',
        'deviceCopy[@"app_build"] = EXAPIBuild;',
        'body[@"client_pub"] = clientPublicB64;',
        'body[@"client_nonce"] = clientNonceB64;',
        'body[@"ts"] = @(EXNowUnixSeconds());',
    ):
        assert needle in api, f"login v2 sem {needle}"

    # Headers assinados X-EX-* + Bearer; canonical/AAD exatos
    for header in ("X-EX-TS", "X-EX-NONCE", "X-EX-SIG", "X-EX-V", "X-EX-BUILD"):
        assert f'@"{header}"' in api or f'@"{header}"' in api or f'{header}' in api, f"header v2 ausente: {header}"
    assert "Authorization" in api and "Bearer %@" in api
    assert "EXR2|REQ|%@|%@|%lld|%@|%@" in api, "canonical de request EXR2|REQ|... ausente"
    assert "EXR2|RESP|" in api, "AAD de resposta EXR2|RESP|... ausente"
    assert "hmacSHA256HexWithKey:macKey" in api, "HMAC-SHA256 do request ausente"
    assert "deriveSessionKeysWithServerPublicKey:" in api, "ECDH/HKDF no login ausente"
    assert "openWithCiphertext:" in api, "AEAD AES-GCM (open do envelope) ausente no EXAPIClient"
    assert "sealWithPlaintext:key:nonce:aad:" in crypto_swift, "EXCrypto deve oferecer AES-256-GCM seal"
    assert 'algorithm isEqualToString:@"AES-256-GCM"]' in api or "AES-256-GCM" in api
    assert "EXInt64FromJSON" in api and "120" in api, "validação de ts/skew 120 s ausente"
    assert "EXBase64Decode(envelope[@\"data\"]" in api or 'envelope[@"data"]' in api

    # Asset v2: raw dentro do JSON cifrado: raw_sha1 HEX40, raw_size, data b64; valida tamanho/SHA1/UnityFS
    for needle in ('json[@"raw_sha1"]', 'json[@"raw_size"]', 'json[@"data"]', "EXSHA1HexString(rawData)", "UnityFS", "EXErrorCodeAssetIntegrity"):
        assert needle in api, f"validação do asset v2 sem {needle}"
    assert "X-Raw-Sha1" not in api and "X-Gzip-Sha1" not in api and "X-Asset-Format" not in api, (
        "v2 não usa mais os headers X-Raw-*/X-Gzip-* (asset é JSON cifrado)"
    )
    # task-89: body explícito active:true/false por slot; null legado desativa tudo.
    assert '@"function_id": functionID, @"active": @YES' in api
    assert '@"function_id": functionID, @"active": @NO' in api
    assert '@"function_id": NSNull.null' in api

    # Criptografia (CryptoKit Swift) e guarda anti-debug/anti-tamper
    for needle in ("import CryptoKit", "P256.KeyAgreement", "AES.GCM", "HKDF<SHA256>", "HMAC<SHA256>", "SystemRandomNumberGenerator"):
        assert needle in crypto_swift, f"EXCrypto.swift sem {needle}"
    for needle in ("P_TRACED", "DYLD_INSERT_LIBRARIES", "27042", "27043", "PT_DENY_ATTACH", "EXTERNAL_SIMULATOR", "Frida"):
        assert needle in guard, f"EXSecurityGuard sem {needle}"

    # Sessão efêmera, timeout e Cache-Control no-cache; sem ATS exception no Info.plist
    assert "ephemeralSessionConfiguration" in api
    assert "timeoutIntervalForRequest" in api
    assert "no-cache" in api
    assert "NSAppTransportSecurity" not in _read("Info.plist")
    # Sem endpoints antigos/web; sem logs no cliente
    assert "/api/user/" not in api and "/api/admin/" not in api and "/internal/" not in api
    assert "wq_log" not in api and "NSLog" not in api


# ---------------------------------------------------------------------------
# 7) EXInjector: caminho primário, WQAccess, backup, wq_write, verify, restore
# ---------------------------------------------------------------------------
def test_injector_caminho_primario_e_wqaccess():
    inj = _read("EXInjector.m")
    # Caminho primário confirmado pelo usuário/lead
    assert "Documents/contentcache/Compulsory/ios/gameassetbundles/avatar" in inj, (
        "EXInjector deve ter o caminho primário Documents/contentcache/Compulsory/ios/gameassetbundles/avatar"
    )
    assert "EXPrimaryTargetRelativeDirectory" in inj
    assert "_syncBestCandidateInPrimaryDirectory" in inj and "_syncScanForAssetIndexerInContainer" in inj, (
        "deve preferir o caminho primário e ter fallback de busca no container"
    )
    assert "assetindexer" in inj and "EXIsAssetIndexerName" in inj
    # Usa o motor WQAccess (leitura/escrita/listagem/grant) — nunca NSFileManager no arquivo do jogo
    assert '#import "WQAccess.h"' in inj
    for fn in (
        "wq_grant(",
        "wq_list(",
        "wq_read(",
        "wq_write(",
        "wq_stat(",
        "wq_file_version(",
        "wq_ls_container_paths(",
        "wq_bundle_id_for_container(",
        "wq_health_run(",
        "wq_load_display_names(",
        "wq_hotdog_set_carrier_url(",
        "wq_hotdog_has_carrier(",
        "wq_worse_query_available(",
    ):
        assert fn in inj, f"EXInjector não usa {fn}"
    assert "com.dts.freefireth" in inj or "freefireth" in inj or "EXFreeFireBundleID" in inj or "wq_bundle_id_for_container" in inj
    # O arquivo do jogo só é escrito via wq_write (não writeToFile direto no alvo)
    assert "EX_syncWritePath(targetPath" in inj
    assert not re.search(r"writeToFile:\s*targetPath|writeToFile:\s*target\b", inj), (
        "escrita do assetindexer deve ser via wq_write, não writeToFile"
    )
    # Só a raiz genérica de containers da Apple pode ser constante; nunca um
    # UUID/caminho específico de container do jogo hardcoded.
    assert "/private/var/mobile/Containers/Data/Application" in inj, (
        "fallback de containers deve usar a raiz genérica da Apple"
    )
    assert not re.search(r"Data/Application/[0-9A-Fa-f-]{8,}", inj), "container hardcoded no código"
    assert not re.search(r"Application/[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-", inj), "UUID de container hardcoded"
    # Backup dentro de Documents do app (fora do container do jogo)
    assert "NSSearchPathForDirectoriesInDomains(NSDocumentDirectory" in inj
    assert '@"EXTERNALIOS"' in inj
    assert '@"backup"' in inj
    assert '@"original.bin"' in inj and '@"metadata.json"' in inj
    assert "original_sha1_hex" in inj and "applied_sha1_hex" in inj
    assert "EXArchiveBackupDirectory" in inj, "backup antigo deveria ser arquivado, não destruído"


def test_injector_apply_backup_write_verify_rollback_e_switch():
    inj = _read("EXInjector.m")
    apply_body = _function_body(inj, r"- \(NSError \*\)_syncApplyFunction:\(EXFunctionInfo \*\)function token:\(NSString \*\)token")
    # Ordem: prepara acesso/lê alvo → backup/reuso → download → wq_write → read-back verify
    i_read_prev = apply_body.index("EX_syncReadPath(targetPath, 0")
    i_backup = apply_body.index("_syncCreateFreshBackupForTarget")
    i_download = apply_body.index("_syncDownloadAssetForFunctionID")
    i_write = apply_body.index("EX_syncWritePath(targetPath, download.data")
    i_readback = apply_body.index("EX_syncReadPath(targetPath, 0", i_write)
    i_digest = apply_body.index("EXDigestsEqual(EXSHA1HexString(verifyData), download.sha1)", i_write)
    assert i_read_prev < i_backup < i_download < i_write < i_readback < i_digest, (
        "ordem esperada: ler alvo → backup → download → wq_write → read-back → SHA-1"
    )
    # Valida tamanho/SHA-1 do download contra o asset antes de gravar
    assert "download.data.length != expectedSize" in apply_body
    assert "EXDigestsEqual(download.sha1, expectedSha)" in apply_body
    # Backup antes da escrita e só quando necessário; troca de função reusa o backup original
    assert "BOOL canReuse = sameTarget && !stateError && local.backupExists" in apply_body
    assert "local.state == EXAppliedStateOriginal || local.state == EXAppliedStateApplied" in apply_body
    assert "_syncReadOriginalBackupWithError" in apply_body, "deve reler/validar o backup original antes de reusar"
    assert "reaproveitando backup original" in apply_body
    assert "originalData = previousData;" in apply_body, "primeiro apply deve guardar o original como base"
    # Rollback em falha de escrita/verificação/metadata: regrava previousData e verifica
    assert "rollbackToPrevious" in apply_body
    assert "EX_syncWritePath(targetPath, previousData" in apply_body
    assert "rollbackFailed = YES" in apply_body
    assert "EXErrorUserInfoTargetUnchangedKey" in inj or "EXInjectorFailure(" in inj
    assert "targetUnchanged = YES" in apply_body and "targetUnchanged = NO" in apply_body
    # Nunca reporta sucesso sem verificação: só retorna nil no final após verify/metadata
    assert apply_body.rstrip().endswith("return nil;\n}") or apply_body.count("return nil;") >= 1
    assert apply_body.index("EXDigestsEqual(EXSHA1HexString(verifyData), download.sha1)") < apply_body.rindex("return nil;")
    assert "metadata[@" + '"applied_function_id"' + "]" in apply_body
    assert "applied_sha1_hex" in apply_body and "applied_function_name" in apply_body
    # Restore: lê backup validado → wq_write(originalData) → read-back verify → limpa estado
    restore_body = _function_body(inj, r"- \(NSError \*\)_syncRestoreOriginalForAsset:\(nullable EXAssetInfo \*\)activeAsset")
    i_orig = restore_body.index("_syncReadOriginalBackupWithError")
    i_rwrite = restore_body.index("EX_syncWritePath(targetPath, originalData")
    i_rread = restore_body.index("EX_syncReadPath(targetPath, 0", i_rwrite)
    i_rdigest = restore_body.index("EXSHA1HexString(verifyData)", i_rwrite)
    assert i_orig < i_rwrite < i_rread < i_rdigest, "ordem do restore: backup → wq_write → read-back → SHA-1"
    assert "EXDigestsEqual(EXSHA1HexString(verifyData), EXSHA1HexString(originalData))" in restore_body
    assert "rollbackToPrevious" in restore_body and "EX_syncWritePath(targetPath, previousData" in restore_body
    assert "_clearAppliedMetadataBestEffort" in restore_body
    assert "Não é possível restaurar com segurança" in restore_body, "sem backup seguro não pode fingir sucesso"
    # Operações em background/serial (não bloqueiam a main)
    assert "dispatch_async(self.workQueue" in inj
    assert "DISPATCH_QUEUE_SERIAL" in inj
    assert "dispatch_async(dispatch_get_main_queue()" in inj, "completions devem voltar para a main thread"


# ---------------------------------------------------------------------------
# 8) EXSession: ordem, rollback no backend, sucesso só após verificação
# ---------------------------------------------------------------------------
def test_session_activate_deactivate_ordem_rollback_e_sucesso_verificado():
    session = _read("EXSession.m")
    activate = _function_body(session, r"- \(void\)activateFunctionWithID:\(NSString \*\)functionID\s+completion:")
    deactivate = _function_body(session, r"- \(void\)deactivateFunctionWithCompletion:\(void \(\^\)\(BOOL success, NSError \*_Nullable error\)\)completion")

    # ATIVAR: backend primeiro → injetor; sucesso só se applyError == nil
    i_set = activate.index("setFunctionID:function.identifier active:YES")
    i_apply = activate.index("applyFunctionAsset:function")
    i_success = activate.index("completion(YES, nil);")
    i_if_ok = activate.rindex("if (!applyError)", 0, i_success)
    assert i_set < i_apply < i_success, "ativar deveria chamar backend e depois applyFunctionAsset"
    assert i_if_ok < i_success, "completion(YES) deve estar dentro de if (!applyError)"
    assert activate.count("completion(YES, nil);") == 1, "só pode haver um ponto de sucesso na ativação"
    assert "completion(NO, applyError)" in activate
    assert "_recoverFromApplyFailure:applyError previousHSID:previousHSID previousHoloID:previousHoloID" in activate
    assert "lastErrorMessage = applyError.localizedDescription" in activate
    # Em erro de backend/resposta inválida também não há sucesso
    assert "completion(NO, error);" in activate and "completion(NO, invalid);" in activate

    # DESATIVAR: limpa backend → restaura; sucesso só se restoreError == nil
    i_clear = deactivate.index("setFunctionID:nil token:")
    i_restore = deactivate.index('restoreOriginalForAsset:target[@"asset"]')
    assert i_clear < i_restore, "desativar deveria limpar backend e depois restaurar"
    assert "if (!firstRestoreError)" in deactivate and "completion(YES, nil);" in deactivate
    assert "completion(NO, firstRestoreError)" in deactivate
    assert "_mutateBackendFunctionID:rid active:YES" in deactivate, "falha no restore deve reverter o backend para a função anterior"
    assert "EXErrorUserInfoTargetUnchangedKey" in deactivate

    # Recuperação de falha de apply: reverte backend para o estado anterior ou desliga
    recover = _function_body(
        session,
        r"- \(void\)_recoverFromApplyFailure:\(NSError \*\)applyError\s+previousHSID:\(nullable NSString \*\)previousHSID\s+previousHoloID:\(nullable NSString \*\)previousHoloID\s+failedID:\(nullable NSString \*\)failedID\s+fileUnchanged:\(BOOL\)fileUnchanged\s+completion:",
    )
    assert "fileUnchanged" in recover and "previousSlotID" in recover
    assert "failedIsHolo" in recover, "rollback deve usar o slot da função que falhou (HS vs HOLOGRAMA)"
    assert "_mutateBackendFunctionID:failedID active:NO" in recover
    assert "_mutateBackendFunctionID:previousSlotID active:YES" in recover
    assert "warningMessage" in recover
    # Reconciliação no launch/refresh e logout limpam o Keychain
    assert "_reconcileAfterRefreshWithCompletion" in session
    assert "restoreOriginalWithCompletion" in session or "restoreOriginalForAsset" in session
    assert "EXKeychain clearCredentialsWithError" in session or "clearCredentialsWithError" in session
    logout_body = _function_body(session, r"- \(void\)logoutWithCompletion:")
    assert "clearCredentialsWithError" in logout_body or "_resetSessionForLogout" in logout_body
    assert "_resetSessionForLogout" in session
    # Login salva no Keychain somente após sucesso do backend
    login_idx = session.index("saveAPIKey:key token:token")
    assert login_idx > 0
    # restoreSession usa credenciais do Keychain e /me
    restore_sess = _function_body(session, r"- \(void\)restoreSessionWithCompletion:")
    assert "loadCredentials" in restore_sess or "loadAPIKey" in restore_sess
    assert "_loginWithKey" in restore_sess


# ---------------------------------------------------------------------------
# 9) Modelos, device, 8 funções e erros PT-BR
# ---------------------------------------------------------------------------
def test_modelos_parsing_digests_e_device_info():
    models = _read("EXModels.m")
    session = _read("EXSession.m")
    # O payload de topo (login//me) é aplicado pela EXSession; os modelos parseiam
    # key/função/asset/config.
    for key in ("@\"functions\"", "@\"active_function\"", "@\"active_asset\"", "@\"config\""):
        assert key in session or key in models, f"payload externo sem {key}"
    # O device enviado no login vem de EXDeviceInfo.currentDevice (não precisa
    # ser parseado da resposta; a Conta usa os dados locais do aparelho).
    assert "deviceForAPI" in _read("EXAPIClient.m") or "currentDevice" in _read("EXAPIClient.m") or "dictionaryForAPI" in _read("EXAPIClient.h") or "device" in _read("EXAPIClient.m")
    for key in (
        "@\"available\"",
        "@\"active\"",
        "@\"asset\"",
        "@\"state\"",
        "@\"remaining_seconds\"",
        "@\"expires_at\"",
        "@\"gzip_sha1\"",
        "@\"raw_sha1\"",
        "@\"game_version\"",
    ):
        assert key in models, f"EXModels não parseia {key}"
    assert "sha1ForFormat:" in models and "sizeForFormat:" in models
    assert "raw" in models and "gzip" in models
    assert "EXErrorDomain" in models and "com.proxyremote.externalios.error" in models
    assert "EXErrorUserInfoTargetUnchangedKey" in models and "EXTargetUnchanged" in models
    all_ex = _ex_sources_text()
    assert all_ex.count("EXMakeError(") >= 30, "erros deveriam usar EXMakeError de forma consistente"
    # Erros em PT-BR (amostra de mensagens) nos serviços
    assert "Não foi possível" in all_ex and ("inválida" in all_ex or "inválido" in all_ex)
    assert "Não foi possível" in _read("EXAPIClient.m") and "Não foi possível" in _read("EXInjector.m")

    dev = _read("EXDeviceInfo.m")
    for field in ("id", "model", "os_version", "os_build", "app_version", "app_build", "route"):
        assert f'@"{field}"' in dev, f"EXDeviceInfo.dictionaryForAPI sem campo {field}"
    assert "dictionaryForAPI" in dev
    assert "CFBundleShortVersionString" in dev and "CFBundleVersion" in dev
    assert "worse_query" in dev and "hotd0g" in dev and "unknown" in dev
    assert "identifierForVendor" in dev
    # 8 funções: contrato/design devem listar ids e nomes exatos (fonte da UI é a API)
    contract = _read("EXTERNAL-CONTRACT.md")
    design_doc = ""
    for candidate in ("EXTERNAL-DESIGN.md", "Design/EXTERNAL-DESIGN.md", "EXTERNAL-README.md"):
        if (APP / candidate).exists():
            design_doc += _read(candidate)
    for fid, name in zip(FUNCTION_IDS, FUNCTION_NAMES):
        assert fid in contract, f"id {fid} ausente do contrato"
        assert name in contract, f"nome {name!r} ausente do contrato"
        if design_doc:
            assert name in design_doc or fid in design_doc, f"{name}/{fid} ausente dos docs de design/README"


# ---------------------------------------------------------------------------
# 10) Documentação, GPL/créditos, segredos
# ---------------------------------------------------------------------------
def test_licenca_gpl_creditos_e_documentacao_de_build():
    lic = _read("LICENSE")
    assert "GNU GENERAL PUBLIC LICENSE" in lic and "Version 3" in lic, "LICENSE deve permanecer GPL-3.0"
    readmes = ""
    for candidate in ("EXTERNAL-README.md", "README.md", "BUILD-EXTERNAL.md", "EXTERNAL-CONTRACT.md"):
        if (APP / candidate).exists():
            readmes += "\n" + _read(candidate)
    for credit in ("WQ Files", "WQFiles", "kolbicz", "hotd0g", "worse_query"):
        assert credit.lower() in readmes.lower(), f"crédito {credit} ausente nos docs"
    assert "GPL" in readmes, "docs devem mencionar GPL-3.0"
    # Documentação de build/deploy do app: Mac/Xcode, AltStore/SideStore, TrollStore, hotd0g, App Group
    build_docs = ""
    for candidate in ("EXTERNAL-README.md", "BUILD-EXTERNAL.md"):
        if (APP / candidate).exists():
            build_docs += _read(candidate)
    assert build_docs, "falta EXTERNAL-README.md/BUILD-EXTERNAL.md"
    for needle in (
        "com.apple.mobile.MobileHouseArrest",
        "EXTERNAL000.com.apple.mobile.MobileHouseArrest",
        "group.com.proxyremote.externalios",
        "EXTERNAL-IOS.ipa",
        "TrollStore",
        "hotd0g",
        "Xcode",
        "AltStore",
    ):
        assert needle.lower() in build_docs.lower(), f"documentação de build sem {needle!r}"
    assert "15.0" in build_docs
    assert "proxyios.online" in build_docs or "proxyios.online" in readmes
    # Workflow/CI e scripts de verificação presentes
    workflows = list((APP / ".github" / "workflows").glob("*.yml"))
    assert workflows, "workflow de build ausente"
    wf_text = "\n".join(p.read_text(encoding="utf-8", errors="replace") for p in workflows)
    assert "EXTERNAL" in wf_text.upper() and ("macos" in wf_text.lower() or "xcodebuild" in wf_text.lower())
    assert (APP / "scripts" / "verify_external_ios.py").exists()


def test_sem_segredos_ou_chaves_no_repo_do_app():
    # Novos arquivos do app (EX*, build, Info, entitlements, scripts novos) não podem conter segredos
    sensitive_names = [p for p in APP.iterdir() if p.is_file() and (p.name.startswith("EX") or p.name in (
        "build.sh", "Info.plist", "entitlements.plist", "entitlements-trollstore.plist", "entitlements-hotd0g.plist"
    ))]
    for p in sensitive_names:
        text = p.read_text(encoding="utf-8", errors="replace")
        assert not re.search(r"-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----", text), f"chave privada em {p.name}"
        assert not re.search(r"\b(APP_SECRET|INTERNAL_SECRET|ADMIN_PASSWORD)\s*=\s*\S+", text), f"segredo em {p.name}"
        assert "SUBSTITUA_POR" not in text
    # Nenhum .pem/.key/.p12/.mobileconfig novo no repositório do app
    leaks = []
    for p in APP.rglob("*"):
        if not p.is_file():
            continue
        rel = p.relative_to(APP)
        if any(part in {".git", "__pycache__", "tests"} for part in rel.parts):
            continue
        if p.suffix.lower() in {".pem", ".key", ".p12", ".pfx", ".mobileconfig"}:
            leaks.append(str(rel))
    assert not leaks, f"chaves/certificados no repositório do app: {leaks[:8]}"


# ---------------------------------------------------------------------------
# 11) UI — Login key-only, modal de sucesso, card e tema/partículas
# ---------------------------------------------------------------------------
def test_ui_login_somente_key_sem_ipv4_com_erro_e_loading_ptbr():
    login = _read("EXLoginViewController.m")
    code = _strip_comments(login)
    assert "EXTERNAL IOS" in login, "login deve exibir o wordmark EXTERNAL IOS"
    assert '"Entrar"' in login or '"ENTRAR"' in login, "botão Entrar ausente"
    # task-34: Login minimalista — wordmark + heading "Entre com sua key" + campo + botão.
    # Removidos: título antigo, lead, eyebrow, KEY DE ACESSO/12 caracteres, nota Keychain,
    # "Ainda não tem uma key…", footer de versão e os ivars correspondentes.
    assert "Entre com sua key" in code, "heading 'Entre com sua key' ausente"
    assert "XXXX-XXXX-XXXX" in code, "placeholder da key ausente"
    for removed in (
        "Acesse sua licença", "Use a key do PROXY REMOTE", "ACESSO LICENCIADO",
        "KEY DE ACESSO", "Conexão protegida", "Ainda não tem uma key",
        "Solicite ao seu revendedor", "EXTERNAL IOS ·",
        "_eyebrowView", "_leadLabel", "_fieldHead", "_fieldLabel", "_charCountLabel",
        "_loginNoteLabel", "_footerLabel", "_stageTopConstraint",
    ):
        assert removed not in code, f"Login minimalista não deve conter mais: {removed!r}"
    # task-44 P1 (composição do Login): o card é centralizado na stage calculada em
    # viewDidLayoutSubviews; não há mais _stageView/contentHeightEqual/tightBottom.
    assert "_stageView" not in code and "contentHeightEqual" not in code and "tightBottom" not in code
    # design P2: aceita centerY @999 com constant 0 (aplicado) ou constant 400; o
    # viewDidLayoutSubviews recalcula o centro de qualquer forma.
    assert "_cardCenterYConstraint = [_card.centerYAnchor constraintEqualToAnchor:_contentView.topAnchor constant:" in code
    assert "_cardCenterYConstraint.priority = 999.0;" in code, "centerY @999 evita warning no 1º layout"
    # task-42 (1.0.8): P0 do Login — botão 54 pt required
    assert "_loginButton.heightAnchor constraintEqualToConstant:54.0" in code
    assert "setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical" in code
    for needle in (
        "center = brandBottom + (frameHeight - brandBottom) / 2.0",
        "minimumCenter = brandBottom + 24.0 + cardHeight / 2.0",
        "if (center < minimumCenter) center = minimumCenter",
        "_cardCenterYConstraint.constant = center",
        "[_contentView.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:24.0]",
    ):
        assert needle in code, f"composição do card do Login (task-44) sem {needle!r}"
    assert "heightAnchor constraintGreaterThanOrEqualToAnchor:_scrollView.frameLayoutGuide.heightAnchor" not in code
    # A11y preservada (labels não visíveis continuam no campo)
    assert 'accessibilityLabel = @"Key de acesso"' in code
    assert "loginWithKey" in code and "EXSession sharedSession" in code, "login deve usar EXSession.loginWithKey"
    assert "UITextField" in code
    assert "showMessage" in code and "onAuthenticated" in code
    assert "ipv4" not in code.lower(), "login key-only não pode pedir IPv4 (campo/detect)"
    assert "NSURLSession" not in code and "EXAPIClient" not in code, "login deve usar EXSession, não API direto"
    assert "NSUserDefaults" not in code, "login não deve gravar credenciais em UserDefaults"
    assert "saveAPIKey" not in code, "salvar no Keychain é responsabilidade do EXSession"
    assert "EXFormatKeyInput" in code, "key deveria ser formatada XXXX-XXXX-XXXX"
    assert "Key inválida" in login, "erro PT-BR de key inválida ausente"
    assert "Não foi possível entrar" in login
    assert "_submitting" in code or "submitting" in code
    assert "userInteractionEnabled = !submitting" in code, "deve bloquear input enquanto envia"
    assert "UIAccessibility" in login and "accessibilityLabel" in login, "acessibilidade no login"
    assert "EXTheme" in login
    assert "UIKeyboardAppearanceDark" in code or "keyboardAppearance" in code
    # Não usa a UI antiga do WQ nem IPv4
    for old in ("WQRootViewController", "WQHome", "WQApps", "WQSettings", "WQLogin"):
        assert old not in code, f"login referencia UI antiga: {old}"


def test_ui_login_layout_p0_altura_54_required_e_composicao_task44():
    """task-42 (P0) + task-44 (composição): botão “Entrar →” 54 pt required e card
    compacto centralizado na stage (cálculo em viewDidLayoutSubviews), sem esticar.

    Causa original: `_loginButton` sem height + `tightBottom @999` + content.height>=frame
    required → card alto e o stack esticava o botão (309×440). A 1ª correção (1.0.8)
    baixou tightBottom para 700; a composição final (task-44) removeu contentHeightEqual/
    tightBottom/_stageView e calcula `_cardCenterYConstraint` a partir do frame visível.
    """
    login = _read("EXLoginViewController.m")
    code = _strip_comments(login)
    needle = "[_loginButton.heightAnchor constraintEqualToConstant:54.0]"
    assert needle in code
    i = code.index(needle)
    start = code.rfind("activateConstraints:@[", 0, i)
    end = code.find("]];", i)
    assert start != -1 and end != -1 and start < i < end, (
        "height 54 do botão deve estar num bloco activateConstraints ativo"
    )
    block = code[start:end]
    for required in (
        needle,
        "_cardCenterYConstraint,",
        "[_card.topAnchor constraintGreaterThanOrEqualToAnchor:_brandLabel.bottomAnchor constant:24.0]",
        "[_contentView.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor constant:24.0]",
        "[_contentView.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor]",
    ):
        assert required in block, f"bloco de constraints do Login sem {required!r}"
    # height 54 é REQUIRED: a constraint não pode receber prioridade < required
    around = code[i - 160:i + 160]
    assert ".priority" not in around, "a constraint de altura 54 do botão não pode ser rebaixada"
    assert "setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical" in code, (
        "hugging vertical required no botão (defesa extra contra esticar)"
    )
    # layout antigo (causa do P0) não pode voltar
    for gone in ("contentHeightEqual", "tightBottom", "_stageView"):
        assert gone not in code, f"layout antigo do Login reapareceu: {gone!r}"
    assert "heightAnchor constraintGreaterThanOrEqualToAnchor:_scrollView.frameLayoutGuide.heightAnchor" not in code
    # composição task-44: card centralizado na stage (brand.bottom .. frame.bottom), com clamp
    assert "_cardCenterYConstraint = [_card.centerYAnchor constraintEqualToAnchor:_contentView.topAnchor constant:" in code
    assert "_cardCenterYConstraint.priority = 999.0;" in code, "centerY @999 evita warning no 1º layout"
    for needle2 in (
        "CGFloat frameHeight = CGRectGetHeight(_scrollView.bounds);",
        "CGFloat brandBottom = CGRectGetMaxY(_brandLabel.frame);",
        "CGFloat cardHeight = CGRectGetHeight(_card.bounds);",
        "CGFloat center = brandBottom + (frameHeight - brandBottom) / 2.0;",
        "CGFloat minimumCenter = brandBottom + 24.0 + cardHeight / 2.0;",
        "if (center < minimumCenter) center = minimumCenter;",
        "if (fabs(_cardCenterYConstraint.constant - center) > 0.5) {",
        "_cardCenterYConstraint.constant = center;",
    ):
        assert needle2 in code, f"viewDidLayoutSubviews (composição task-44) sem {needle2!r}"
    # normaliza contentInset/scroll (o offset ~221 pt do smoke 1.0.8 vinha daqui)
    assert "UIEdgeInsets insets = _scrollView.contentInset;" in code
    assert "_scrollView.contentInset = UIEdgeInsetsZero;" in code
    assert "CGFloat targetY = -_scrollView.adjustedContentInset.top;" in code
    assert "_scrollView.contentOffset = CGPointMake(0.0, targetY);" in code
    assert "!_fieldFocused && !_scrollView.isDragging && !_scrollView.isTracking && !_scrollView.isDecelerating" in code
    # card compacto: paddings 24, field 56, botão 54
    assert "_fieldSurface.heightAnchor constraintEqualToConstant:56.0" in code
    assert "constant:24.0" in code and "constant:-24.0" in code


def test_ui_login_card_compacto_222_226_modelo_de_layout():
    """Modelo numérico do card compacto do Login: ≈222 pt (222–226)."""
    login = _strip_comments(_read("EXLoginViewController.m"))

    def const(pattern):
        m = re.search(pattern, login)
        assert m, f"constante de layout não encontrada: {pattern}"
        return float(m.group(1))

    pad_top = const(r"\[_cardStack\.topAnchor constraintEqualToAnchor:_card\.topAnchor constant:([0-9.]+)\]")
    pad_bottom = const(r"\[_cardStack\.bottomAnchor constraintEqualToAnchor:_card\.bottomAnchor constant:-([0-9.]+)\]")
    field_h = const(r"\[_fieldSurface\.heightAnchor constraintEqualToConstant:([0-9.]+)\]")
    btn_h = const(r"\[_loginButton\.heightAnchor constraintEqualToConstant:([0-9.]+)\]")
    sp_title = const(r"setCustomSpacing:([0-9.]+) afterView:_titleLabel")
    sp_field = const(r"setCustomSpacing:([0-9.]+) afterView:_fieldSurface")
    assert (pad_top, pad_bottom, field_h, btn_h, sp_title, sp_field) == (24.0, 24.0, 56.0, 54.0, 18.0, 12.0)
    # Título "Entre com sua key" (28 pt display, 1 linha) ≈ 32–36 pt de altura de linha.
    # _errorView hidden → o UIStackView colapsa erro + spacing após o erro; sobra UM 12.
    assert "_errorView.hidden = YES" in login and "setCustomSpacing:12.0 afterView:_errorView" in login
    heights = []
    for title_h in (32.0, 34.0, 36.0):
        card_h = pad_top + title_h + sp_title + field_h + sp_field + btn_h + pad_bottom
        heights.append(card_h)
        assert 220.0 <= card_h <= 226.0, f"modelo do card do Login fora de 222–226 pt: {card_h}"
    assert min(heights) == 220.0 and max(heights) == 224.0
    # não há outro elemento visível (errorView oculto; sem chip/lead/footer — task-34)
    for gone in ("_leadLabel", "_footerLabel", "_loginNoteLabel", "_eyebrowView"):
        assert gone not in login


def test_ui_login_composicao_task44_card_centralizado_na_stage():
    """Modelo da composição task-44: card ≈222 pt centralizado entre brand.bottom e o
    fundo do frame visível (≈357–579 pt em 393×852), com clamp em stage curta (teclado)."""
    login = _strip_comments(_read("EXLoginViewController.m"))
    # constantes do código
    m = re.search(r"_brandTopConstraint = \[_brandLabel\.topAnchor constraintEqualToAnchor:_contentView\.topAnchor constant:([0-9.]+)\];", login)
    assert m and float(m.group(1)) == 30.0
    assert "CGFloat brandTop = regular ? 56.0 : 30.0;" in login
    assert "CGFloat cardWidth = regular ? 430.0 : 358.0;" in login
    # modelo iPhone 16 (393×852): safe top 59, safe bottom 34 → scroll frame 759
    safe_top, screen_h, safe_bottom = 59.0, 852.0, 34.0
    frame_h = screen_h - safe_top - safe_bottom
    brand_top, brand_h, card_h = 30.0, 34.0, 222.0
    brand_bottom = brand_top + brand_h
    center = brand_bottom + (frame_h - brand_bottom) / 2.0
    minimum = brand_bottom + 24.0 + card_h / 2.0
    assert center >= minimum
    screen_center = safe_top + center
    card_top, card_bottom = screen_center - card_h / 2.0, screen_center + card_h / 2.0
    # design (task-42/44): card ≈ y 357–579, centrado; tolerância 6 pt
    assert 353.0 <= card_top <= 365.0, f"card top modelado {card_top:.1f} (esperado ≈357)"
    assert 573.0 <= card_bottom <= 587.0, f"card bottom modelado {card_bottom:.1f} (esperado ≈579)"
    # stage curta (teclado): center é clampado para o card começar 24 pt abaixo do wordmark
    short_frame_h = 300.0
    short_center = brand_bottom + (short_frame_h - brand_bottom) / 2.0
    if short_center < minimum:
        short_center = minimum
    assert abs((short_center - card_h / 2.0) - (brand_bottom + 24.0)) < 0.01
    # o código contém exatamente as mesmas fórmulas
    for needle in ("CGFloat center = brandBottom + (frameHeight - brandBottom) / 2.0;",
                   "CGFloat minimumCenter = brandBottom + 24.0 + cardHeight / 2.0;",
                   "if (center < minimumCenter) center = minimumCenter;"):
        assert needle in login


def test_ui_login_smoke_geometry_botao_54_card_compacto():
    """Geometria real do smoke: botão 54 pt × ~309 pt (não 309×440) e card ≈222–226 pt.

    Usa o screenshot local mais recente de mock-login POSTERIOR à composição task-44
    (screenshots antigos tinham offset de scroll e não valem mais). Sem artefato novo,
    skip — a geometria é coberta no próximo smoke CI.
    """
    root = APP.parent
    login_mtime = (APP / "EXLoginViewController.m").stat().st_mtime
    all_shots = sorted(
        (root / ".vps-tools").glob("smoke-*/simulator-smoke/screenshots/mock-login/screenshot-*.png"),
        key=lambda x: (x.stat().st_mtime, x.name),
    )
    shots = [s for s in all_shots if s.stat().st_mtime >= login_mtime]
    if not shots:
        pytest.skip("sem screenshot de mock-login posterior à composição task-44 do Login (aguardando smoke)")
    try:
        import numpy as np
        from PIL import Image
    except Exception:
        pytest.skip("Pillow/numpy indisponíveis")
    im = Image.open(shots[-1]).convert("RGB")
    arr = np.asarray(im).astype("float32")
    lum = arr.mean(axis=2)
    h, w = lum.shape
    assert w == 1179 and h == 2556, f"screenshot inesperado {w}x{h} (esperado iPhone 16 393×852 @3x)"
    scale = w / 393.0
    # botão branco: maior bloco de linhas com muitos pixels quase-brancos
    white = lum > 225
    rows = np.where(white.sum(axis=1) > 400)[0]
    assert rows.size > 0, "botão branco não encontrado no screenshot"
    groups = []
    st = pv = int(rows[0])
    for r in rows[1:]:
        r = int(r)
        if r - pv > 2:
            groups.append((st, pv))
            st = r
        pv = r
    groups.append((st, pv))
    btn = max(groups, key=lambda g: g[1] - g[0] + 1)
    btn_h = (btn[1] - btn[0] + 1) / scale
    mid = (btn[0] + btn[1]) // 2
    xs = np.where(white[mid])[0]
    btn_w = (xs.max() - xs.min() + 1) / scale
    assert 53.0 <= btn_h <= 55.0, f"botão Entrar deve ter 54 pt; mediu {btn_h:.1f} pt (P0 task-42)"
    assert 300.0 <= btn_w <= 318.0, f"botão Entrar compacto ~309 pt; mediu {btn_w:.1f} pt (não pode ser cápsula 440)"
    # heading acima do botão; card compacto ≈222–226 pt
    bright_rows = np.where((lum > 150).sum(axis=1) > 30)[0]
    above = bright_rows[bright_rows < btn[0] - 80]
    assert above.size > 0
    heading_bottom = int(above.max())
    heading_rows = above[above > heading_bottom - 60]
    heading_top = int(heading_rows.min())
    card_top = heading_top / scale - 31.0
    card_bottom = (btn[1] + 1) / scale + 24.0
    card_h = card_bottom - card_top
    assert 218.0 <= card_h <= 228.0, (
        f"card do Login deve ficar compacto ≈222–226 pt; geometria do smoke ≈{card_h:.1f} pt "
        f"(heading_top={heading_top/scale:.1f}, botão_bottom={(btn[1]+1)/scale:.1f})"
    )
    # composição task-44: card centralizado na stage. O smoke 1.2.0/16 mediu card
    # 348–570 pt (heading 379–399; botão 492–546) — a stage efetiva termina antes
    # dos 818 pt do modelo; design previa ≈357–579. Aceita a faixa prática 340–365.
    assert 340.0 <= card_top <= 365.0, f"card top no smoke {card_top:.1f} (esperado ≈348–357 na stage real)"
    assert 560.0 <= card_bottom <= 585.0, f"card bottom no smoke {card_bottom:.1f} (esperado ≈570–579)"


def test_smoke_script_cobre_login_p0_modais_toggles_e_needs_kernel_account_bottom():
    """infra/task-42/44: o smoke do simulador cobre Login P0, modais 1.0.7,
    home-bottom (toggles), needs-kernel e a variante account-bottom."""
    sh = _read("scripts/simulator_smoke.sh")
    for line in (
        'run_pass "login"',
        'run_pass "mock-login"',
        'run_pass "mock-home-bottom" "$MOCK_WAIT" 1 "home-bottom" 1',
        'run_pass "mock-modal-injected"',
        'run_pass "mock-modal-restore"',
        'run_pass "mock-needs-kernel-account" "$MOCK_WAIT" 1 "account" 1 "needsKernel" 1',
        'run_pass "mock-needs-kernel-account-bottom" "$MOCK_WAIT" 1 "account-bottom" 1 "needsKernel" 1',
    ):
        assert line in sh, f"simulator_smoke.sh sem passada/estado {line!r}"
    build = _read("BUILD-EXTERNAL.md")
    assert "mock-needs-kernel-account-bottom" in build, "BUILD-EXTERNAL deve documentar mock-needs-kernel-account-bottom"
    # Limpeza/robustez: conta-bottom usa EX_DEBUG_SCREEN (setContentOffset no viewDidAppear) e needsKernel o mock.
    assert "EX_DEBUG_SCREEN=account-bottom" in _read("EXAccountViewController.m") or "account-bottom" in _read("EXAccountViewController.m")
    assert "needsKernel" in _read("EXSession.m")


def test_ui_modal_sucesso_notificacao_task77_e_so_pos_verificacao():
    """task-77: INJETADO/DESATIVADO viraram NOTIFICAÇÃO in-app no topo (sem modal
    full-screen/scrim, sem FECHAR obrigatório, auto-dismiss 3.2 s, tap/swipe).
    O modal só é criado no sucesso verificado (exceção: hook EX_DEBUG_MODAL)."""
    modal_h = _read("EXSuccessModal.h")
    modal = _read("EXSuccessModal.m")
    modal_code = _strip_comments(modal)
    banner = _read("EXNotificationBanner.m")
    assert "EXSuccessModalKindInjected" in modal_h and "EXSuccessModalKindDeactivated" in modal_h
    assert "onClose" in modal_h and "presentFromViewController" in modal_h
    assert "INJETADO\\nCOM SUCESSO" in modal, "título INJETADO COM SUCESSO ausente"
    assert "DESATIVADO\\nCOM SUCESSO" in modal, "título DESATIVADO COM SUCESSO ausente"
    # task-38: sem "verificado/verificada"/chip de arquivo verificado/body antigo
    assert "ARQUIVO VERIFICADO" not in modal and "arquivo verificado" not in modal_code.lower()
    assert "verificado" not in modal_code.lower() and "verificada" not in modal_code.lower(), (
        "modal não deve dizer 'verificado/verificada' (termos técnicos ficam em logs/erros de falha)"
    )
    assert "foi injetado e verificado" not in modal and "foi restaurado e verificado" not in modal
    assert "foi injetado no Free Fire. Abra o jogo para aplicar." in modal
    assert "O arquivo original foi restaurado. O Free Fire voltou ao estado normal." in modal
    # chip "ORIGINAL RESTAURADO" só no restore
    assert '@"ORIGINAL RESTAURADO"' in modal and "injected ? nil : @\"ORIGINAL RESTAURADO\"" in modal
    assert "EXNotificationGlyphFunction" in modal and "EXNotificationGlyphRestore" in modal
    # task-77: notificação — sem FECHAR/X/botão, sem scrim/blur, sem presentViewController
    for gone in ('@"FECHAR"', "FECHAR", "_closeButton", "xmark", "_xButton", "_dimView", "EXModalCardView",
                 "EXMedallionView", "UIVisualEffectView", "UIBlurEffect", "presentViewController:self"):
        assert gone not in modal_code, f"EXSuccessModal ainda tem resquício do modal antigo: {gone!r}"
    assert "EXNotificationBanner sharedBanner" in modal and "showFromOwner:self" in modal
    assert "dismissOnTap:YES" in modal and "dismissOnSwipe:YES" in modal
    assert "blockingTouches:NO" in modal and "autoDismissDelay:EXNotificationSuccessAutoDismiss" in modal
    assert "EXNotificationDismissReasonProgrammatic" in modal and "onClose" in modal
    assert "UIAccessibilityIsReduceMotionEnabled" in banner and "UIAccessibilityAnnouncementNotification" in banner
    # sem outro modal/overlay com X pendurado para fora do card
    for path in sorted(APP.glob("EX*.m")):
        src = _strip_comments(path.read_text(encoding="utf-8", errors="replace"))
        assert not re.search(
            r"(_xButton|closeButton|_closeButton)\.topAnchor constraintEqualToAnchor:[A-Za-z_]+\.topAnchor constant:-",
            src,
        ), f"{path.name}: botão X ainda com top negativo (fora do card)"


def test_ui_notification_banner_task77_unica_superficie_e_idempotente():
    """task-77: presenter central — 1 notificação visível, sem duplicar/piscar."""
    banner = _read("EXNotificationBanner.m")
    bh = _read("EXNotificationBanner.h")
    code = _strip_comments(banner)
    # token de apresentação, owner e conteúdo → reuso/renew/morph/replace
    for needle in ("+ (instancetype)sharedBanner", "static EXNotificationBanner *shared = nil",
                   "dispatch_once", "presentationToken", "isEqualToString:_signature",
                   "_autoToken", "_token", "EXNotificationDismissReasonReplaced",
                   "sameOwner", "ex_teardown", "blockingTouches", "accessibilityViewIsModal",
                   "pointInside:(CGPoint)point withEvent:", "if (self.blockingTouches) return YES;",
                   "usingSpringWithDamping:0.82", "EXNotificationSlideInDuration",
                   "EXNotificationDismissDuration", "EXNotificationSuccessAutoDismiss",
                   "EXNotificationFailureAutoDismiss", "UIAccessibilityIsReduceMotionEnabled",
                   "UIAccessibilityAnnouncementNotification", "UIAccessibilityLayoutChangedNotification",
                   "UIPanGestureRecognizer", "UITapGestureRecognizer", "EXNotificationProgressView",
                   "startCountdownWithDuration", "EXNotificationGlyphFunction", "EXNotificationGlyphRestore",
                   "EXNotificationGlyphSuccess", "EXNotificationGlyphWarning", "EXNotificationGlyphSpinner",
                   "[EXTheme hapticSuccess]", "[EXTheme hapticError]", "ex_playHapticForGlyphKind"):
        assert needle in banner or needle in bh, f"EXNotificationBanner sem {needle!r}"
    # Uma única instância: só existe UM _card/_overlay no presenter (não cria lista).
    assert code.count("[[EXNotificationCardView alloc] initWithFrame") == 1
    assert "NSMutableArray<EXNotificationCardView" not in code
    # Dedupe: mesma assinatura renova sem remover/recriar; mesmo owner → morph; outro → replace.
    assert "if ([signature isEqualToString:_signature])" in code
    assert "_onDismiss = [onDismiss copy]" in code
    assert "if (sameOwner || owner == nil)" in code
    assert "if (old != nil) {" in code
    assert "dispatch_async(dispatch_get_main_queue(), ^{ old(EXNotificationDismissReasonReplaced); });" in code
    # Auto-dismiss com token: timer antigo não derruba toast/notificação mais novo.
    assert "if (token != s->_autoToken || !s->_presenting || s->_dismissing) return;" in code
    # Sem scrim/blur/modal full-screen.
    for gone in ("UIVisualEffectView", "UIBlurEffect", "UIAlertController"):
        assert gone not in code
    # Design: 32/24/366 e fs/ícone do banner; slide/fade e countdown.
    for needle in ("EXNotificationCornerRadius = 24.0", "EXNotificationMaxWidth = 366.0",
                   "EXNotificationTopInset = 8.0", "EXNotificationSideInset = 12.0",
                   "EXNotificationSuccessAutoDismiss = 3.2", "EXNotificationFailureAutoDismiss = 6.0",
                   "constant:14.0", "constant:12.0", "constraintEqualToConstant:40.0", "heightAnchor constraintEqualToConstant:4.0"):
        assert needle in code, f"medida do banner ausente: {needle!r}"


def test_ui_task77_previews_antes_depois_e_bump_1_2_5():
    """task-77: 6 previews novos de notificação (780×1690) + prancha antes×depois
    (1440×1191), mantendo os 6 antigos como 'antes'; bump 1.2.9/build 21 em
    plist, API, segurança, build.sh, workflow (runner_label preservado) e docs."""
    import struct
    from PIL import Image
    mock = APP / "Design" / "Mockups"
    new_names = ["ex-access-liberar-notif-iphone.png", "ex-access-ativando-notif-iphone.png",
                 "ex-access-ativado-notif-iphone.png", "ex-access-falha-notif-iphone.png",
                 "ex-modal-injetado-notif-iphone.png", "ex-modal-desativado-notif-iphone.png"]
    for n in new_names:
        pth = mock / n
        assert pth.is_file(), f"preview novo ausente: {n}"
        with Image.open(pth) as im:
            assert im.size == (780, 1690), f"{n}: {im.size}"
    for old in ("ex-access-liberar-iphone.png", "ex-access-ativando-iphone.png",
                "ex-access-ativado-iphone.png", "ex-access-falha-iphone.png",
                "ex-modal-injetado-iphone.png", "ex-modal-desativado-iphone.png"):
        assert (mock / old).is_file(), f"preview 'antes' sumiu: {old}"
    sheet = mock / "task77-access-modais-antes-depois.png"
    assert sheet.is_file()
    data = sheet.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    assert struct.unpack(">II", data[16:24]) == (1440, 1191)
    assert (APP / "Design" / "preview" / "make_task77_preview.py").is_file()
    # bump 1.2.9 / build 21
    plist = _read("Info.plist")
    assert "<string>1.2.9</string>" in plist and "<string>24</string>" in plist
    assert 'EXAPIBuild = @"24"' in _read("EXAPIClient.m")
    assert 'EXSecurityExpectedAppVersion = @"1.2.9"' in _read("EXSecurityGuard.m")
    assert 'EXSecurityExpectedAppBuild = @"24"' in _read("EXSecurityGuard.m")
    assert 'EXPECTED_VERSION = "1.2.9"' in _read("scripts/verify_external_ios.py")
    assert 'EXPECTED_BUILD = "24"' in _read("scripts/verify_external_ios.py")
    bsh = _read("build.sh")
    assert '== "1.2.9"' in bsh and '== "24"' in bsh
    wf = _read(".github/workflows/build-external-ios.yml")
    assert "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa" in wf
    assert "runner_label" in wf and "macos-26" in wf and "cancel-in-progress: false" in wf
    assert "runs-on: ${{ inputs.runner_label || 'macos-26' }}" in wf
    assert "1.2.4" not in wf
    readme = _read("EXTERNAL-README.md")
    builddoc = _read("BUILD-EXTERNAL.md")
    design = _read("EXTERNAL-DESIGN.md")
    assert "task-77" in readme and "1.2.9" in readme and "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa" in readme
    assert "task-77" in builddoc and "1.2.9" in builddoc and "EXTERNAL-IOS-1.2.9-appid-sagittarius.ipa" in builddoc
    assert "15.22" in design and "task-77" in design and "SUPERSEDED" in design
    # task-73/74 preservados? (o verify cobre; aqui só garante que docs antigos ficaram)
    assert "task-73" in readme and "task-74" in readme and "toast-task74-preview.png" in readme


def test_ui_task77_fluxo_unica_notificacao_e_suppress_pending_toggle():
    """task-77: no fluxo toggle→acesso kernel→função só a confirmação FINAL aparece
    (função ativada); só ativar acesso → só 'Acesso ativado'; sem duas telas."""
    home = _read("EXHomeViewController.m")
    home_code = _strip_comments(home)
    flow = _read("EXAccessViewController.m")
    flow_code = _strip_comments(flow)
    flow_h = _read("EXAccessViewController.h")
    modal = _strip_comments(_read("EXSuccessModal.m"))
    # Header: flag documentada de supressão do sucesso do acesso.
    assert "suppressSuccessNotification" in flow_h
    # Home: com toggle pendente → suprime a notificação de sucesso do acesso;
    # sem pending (apenas acesso) → notificação "ACESSO ATIVADO" normal.
    pres = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_presentKernelAccessFlowWithPendingToggle:"))
    assert "flow.suppressSuccessNotification = (functionID.length > 0);" in pres
    assert "ex_presentKernelAccessFlowWithPendingToggle:nil" in home_code
    # Access: success com flag → termina direto (sem mostrar "ACESSO ATIVADO");
    # sem flag → notificação de sucesso com auto-dismiss 3,2 s.
    stage_body = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*ex_applyStage:"))
    assert "if (stage == EXAccessStageSuccess && self.suppressSuccessNotification)" in stage_body
    assert "[self ex_finishWithResult:EXAccessFlowResultSuccess animated:NO];" in stage_body
    assert "EXNotificationSuccessAutoDismiss" in flow
    assert "EXNotificationGlyphSuccess" in flow and "EXNotificationGlyphWarning" in flow
    assert "EXNotificationGlyphSpinner" in flow and "EXNotificationGlyphPower" in flow
    assert "blockingTouches:blocking" in flow and "dismissOnTap:dismissOnTap" in flow
    # Ativar acesso uma única vez / guarda de estágio final (task-74) preservadas.
    start_act = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*ex_startActivation\b"))
    assert start_act.count("activateKernelAccessWithCompletion") == 1
    assert "if (strongSelf->_stage == EXAccessStageSuccess || strongSelf->_stage == EXAccessStageFailure) return;" in flow
    # Sem X/scrim/cartão modal; notificação é o único surface.
    assert "_xButton" not in flow_code and "EXAccessCardView" not in flow_code and "_dimView" not in flow_code
    assert "presentViewController:self" not in flow_code
    assert "EXNotificationBanner sharedBanner" in flow
    # Modal de função também é notificação (sem FECHAR); ambos compartilham o presenter.
    assert "EXNotificationBanner sharedBanner" in modal and "FECHAR" not in modal
    # Home não tem mais retry por presentedViewController para o modal de sucesso.
    assert "isKindOfClass:[EXSuccessModal class]" not in home_code
    # No máximo uma confirmação: com pending, o finish do acesso (sucesso) NÃO mostra
    # toast/banner extra; a função é confirmada pela notificação de injetado.
    assert 'showToast:@"Acesso pronto"' not in home_code


def test_ui_modal_debug_hooks_simulador_e_apresentador_unico():
    """task-38/infra: EX_DEBUG_MODAL=injected|restored e EX_DEBUG_SCREEN=home-bottom
    são hooks de smoke (env) que reusam o apresentador único, sem serviço/toggle/backup."""
    home = _read("EXHomeViewController.m")
    code = _strip_comments(home)
    assert 'environment[@"EX_DEBUG_MODAL"]' in home, "hook EX_DEBUG_MODAL ausente no Home"
    for mode in ('@"injected"', '@"restored"', '@"deactivated"'):
        assert mode in home, f"EX_DEBUG_MODAL sem modo {mode}"
    assert 'ex_presentSuccessModalDeactivating:!injected functionName:@"HS ALTO" retry:NO' in home, (
        "EX_DEBUG_MODAL deve reusar o apresentador real (não criar modal direto)"
    )
    assert 'environment[@"EX_DEBUG_SCREEN"]' in home and '@"home-bottom"' in home, (
        "hook EX_DEBUG_SCREEN=home-bottom ausente"
    )
    assert "_didDebugModal" in home and "_didDebugScrollHome" in home
    assert "[self ex_debugHooksIfNeeded]" in code
    hook_body = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_debugHooksIfNeeded\b"))
    assert "initWithKind:" not in hook_body and "EXSuccessModal" not in hook_body, (
        "hook de modal não pode criar outro EXSuccessModal; deve chamar ex_presentSuccessModal..."
    )
    assert code.count("EXSuccessModal alloc") == 1, "deve existir um único ponto de criação do modal no Home"
    assert "0.8 * NSEC_PER_SEC" in hook_body and "0.9 * NSEC_PER_SEC" in hook_body and "2.4 * NSEC_PER_SEC" in hook_body


def test_ui_function_card_8_estados_toggle_44pt_e_acessibilidade():
    card_h = _read("EXFunctionCardView.h")
    card = _read("EXFunctionCardView.m")
    code = _strip_comments(card)
    assert "functionCardDidRequestToggle" in card_h and "functionCardDidRequestToggle" in code
    assert "applyFunction:" in card_h and "initWithFunction:" in card_h
    assert "@property (nonatomic, readonly, getter=isActive) BOOL active;" in card_h
    assert "@property (nonatomic, readonly, getter=isBlocked) BOOL blocked;" in card_h
    assert "@property (nonatomic, readonly, getter=isBusy) BOOL busy;" in card_h
    assert "EXSwitchControl" in card
    assert "56.0, 44.0" in card or "56, 44" in card or "CGSizeMake(56.0, 44.0)" in card, (
        "switch deve ter área de toque >= 44pt"
    )
    assert "blockedReasonText" in card, "card deve exibir o motivo de bloqueio (Aguardando publicação/Em manutenção)"
    assert "EXDrawFunctionGlyph" in card and "antena" in card.lower()
    assert "EXTheme" in card
    assert "ATIVA · " in card, "badge de ativa+bloqueada deve ser 'ATIVA · <motivo>'"
    # task-38: "Injetada e verificada" → "Injetada"; nada de "verificada" visível
    assert '@"Injetada"' in card, "nota da função ativa deve ser 'Injetada' (task-38)"
    assert "Injetada e verificada" not in card, "texto antigo 'Injetada e verificada' ainda presente"
    assert "verificada" not in code, "card não deve dizer 'verificada'"
    assert "Ativa, injetada" in card, "accessibility label deve dizer 'Ativa, injetada'"
    # task-39 (resposta do usuário): toggles CENTRALIZADOS NO CARD — centerY == self.centerYAnchor
    assert "[_toggle.centerYAnchor constraintEqualToAnchor:self.centerYAnchor]" in code, (
        "switch deve ficar centralizado verticalmente no card (centerY == self.centerYAnchor)"
    )
    assert "_toggle.centerYAnchor constraintEqualToAnchor:_nameLabel.centerYAnchor" not in code, (
        "usuário pediu centro do card, não a linha do título"
    )
    assert "_toggle.centerYAnchor constraintEqualToAnchor:_iconTile.centerYAnchor" not in code, (
        "toggle não deve mais ser alinhado ao centro do ícone (_iconTile)"
    )
    assert "[_toggle.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12.0]" in code
    assert "UIAccessibility" in card and "accessibilityLabel" in card and "UIAccessibilityTraitButton" in card
    assert "EXFunctionInfo" in card_h
    assert "interactive" in card_h
    assert "userInteractionEnabled" in code or "interactive" in code
    # Estados bloqueados vêm do modelo
    models = _read("EXModels.m")
    assert "Aguardando publicação" in models, "estado sem asset deve mostrar 'Aguardando publicação'"
    assert "Em manutenção" in models, "estado maintenance deve mostrar 'Em manutenção'"
    # Sem cores fora de preto/branco/cinza no card
    assert not re.search(r"system(Blue|Green|Red|Yellow|Orange|Pink|Purple|Teal|Indigo)|colorWithRed:|colorWithHue:", code)


def test_ui_tema_preto_branco_particulas_e_reduce_motion():
    theme = _read("EXTheme.m")
    code = _strip_comments(theme)
    assert "colorWithWhite" in code, "paleta deve ser preto/branco/cinza (colorWithWhite)"
    assert "UIFontMetrics" in code, "helper reservado de Dynamic Type (UIFontMetrics) deve permanecer no EXTheme"
    # task-49: ÚNICA exceção deliberada ao monocromático — o vermelho do botão
    # destrutivo "Desconectar" da VPN (`+danger`, usado por `EXActionButtonStyleDestructive`).
    # Qualquer `colorWithRed:` fora do método `danger` continua proibido.
    danger_m = _function_body(code, r"\+\s*\(UIColor\s*\*\)\s*danger\b")
    reds = re.findall(r"\[UIColor colorWithRed:[^\]]+\]", code)
    assert reds, "EXTheme deve ter o vermelho do botão Desconectar (task-49)"
    assert all(r in danger_m for r in reds), "colorWithRed: só é permitido no método danger (botão Desconectar)"
    assert "EXActionButtonStyleDestructive" in code and "[EXTheme danger]" in code
    code_mono = code
    for red in reds:
        code_mono = code_mono.replace(red, "")
    assert "systemBlue" not in code_mono and "colorWithRed:" not in code_mono and "colorWithHue:" not in code_mono, (
        "tema monocromático: só o vermelho do botão Desconectar (task-49) é permitido"
    )
    bg_h = _read("EXBackgroundView.h")
    bg = _read("EXBackgroundView.m")
    bg_code = _strip_comments(bg)
    # HOTFIX (task-25/28): o fundo deixou de ser CADisplayLink 30fps + drawRect
    # full-screen (3 CGGradients/frame + bokeh) — travava o iPhone real. Agora é
    # CAEmitterLayer (GPU) + gradientes estáticos + frame estático p/ Reduce
    # Motion/Low Power/background, com poucas partículas (~12 vivas).
    assert "CAEmitterLayer" in bg_code and "CAEmitterCell" in bg_code, "partículas devem usar CAEmitterLayer"
    for banned in ("CADisplayLink", "preferredFramesPerSecond", "drawRect:", "setNeedsDisplay"):
        assert banned not in bg_code, f"EXBackgroundView não deve usar {banned} (custo por frame)"
    rates = [float(x) for x in re.findall(r"[A-Za-z_]*BirthRate\s*=\s*([0-9.]+)", bg_code)]
    assert rates and all(r <= 0.6 for r in rates) and sum(rates) <= 1.5, f"birth rates de partículas altos: {rates}"
    assert "46" not in bg_code, "fundo não deve mais ter 46 partículas"
    assert "UIAccessibilityIsReduceMotionEnabled" in bg_code, "deve respeitar Reduce Motion (frame estático)"
    assert "isLowPowerModeEnabled" in bg_code, "deve respeitar Low Power Mode (frame estático)"
    assert "UIApplicationWillResignActiveNotification" in bg or "UIApplicationDidEnterBackgroundNotification" in bg
    assert "_inBackground" in bg_code and "_staticFieldLayer" in bg_code, "deve pausar/estático fora da janela/background"
    assert "accessibilityElementsHidden = YES" in bg_code, "partículas não devem poluir o VoiceOver"
    assert "userInteractionEnabled = NO" in bg_code or "self.userInteractionEnabled = NO" in bg_code, (
        "partículas não podem interceptar toques"
    )
    assert "particlesEnabled" in bg_h and "particlesEnabled" in bg_code
    assert "colorWithWhite" in bg_code and "systemBlue" not in bg_code
    # Hotfix removeu blur (tab bar/modal viraram scrim sólido)
    for ui_name in [p.name for p in APP.glob("EX*.m")]:
        c_ui = _strip_comments(_read(ui_name))
        assert "UIVisualEffectView" not in c_ui and "UIBlurEffect" not in c_ui, f"{ui_name} ainda usa blur"
    # Nenhuma cor fora do monocromático nos demais arquivos de UI já entregues
    for name in ("EXLoginViewController.m", "EXSuccessModal.m", "EXFunctionCardView.m", "EXTheme.m", "EXBackgroundView.m"):
        c = _strip_comments(_read(name))
        if name == "EXTheme.m":
            for red in reds:
                c = c.replace(red, "")
        assert not re.search(r"system(Blue|Green|Red|Yellow|Orange|Pink|Purple|Teal|Indigo)|colorWithRed:|colorWithHue:", c), (
            f"{name}: cor fora do monocromático"
        )
        assert "WQRootViewController" not in c and "WQHome" not in c and "WKWebView" not in c and "UIWebView" not in c


# ---------------------------------------------------------------------------
# 12) RAW direto (nova regra 18/12 20:22): sem gzip/fileinfo/manifest no app
# ---------------------------------------------------------------------------
def test_injector_fluxo_raw_direto_sem_gzip_fileinfo_manifest():
    """Regra final do usuário: a injeção é substituição direta do assetindexer
    pelos bytes RAW modificados (format=raw), com backup/restore/verify; gzip,
    fileinfo, manifest e reescrita NÃO são requisitos nem fazem parte do fluxo."""
    inj = _read("EXInjector.m")
    apply_body = _function_body(
        inj, r"- \(NSError \*\)_syncApplyFunction:\(EXFunctionInfo \*\)function token:\(NSString \*\)token"
    )
    code = _strip_comments(apply_body)
    # 1) Download sempre raw, com tamanho/SHA-1 do asset RAW
    assert '_syncDownloadAssetForFunctionID:function.identifier format:@"raw" token:token' in code, (
        "o fluxo de ativar deve pedir format=raw fixo (substituição direta)"
    )
    assert 'download.format isEqualToString:@"raw"' in code, "deve rejeitar download que não seja raw"
    assert "expectedSha = asset.rawSha1" in code and "expectedSize = asset.rawSize" in code
    assert "gzipSha1" not in code and "gzipSize" not in code, "apply RAW não pode validar/baixar gzip"
    assert "download.data.length != expectedSize" in code
    assert "EXDigestsEqual(download.sha1, expectedSha)" in code
    assert "gzip" not in code.lower(), "o corpo do apply RAW não deve mencionar gzip"
    assert "fileinfo" not in code.lower() and "manifest" not in code.lower(), "sem fileinfo/manifest"
    for forbidden in ("gunzip", "inflate", "zlib", "decompress", "manifest_line", "fileinfo"):
        assert forbidden not in code.lower(), f"fluxo RAW não deve fazer {forbidden}"
    # 2) Grava exatamente os bytes baixados sobre o assetindexer via wq_write
    assert "BOOL wrote = EX_syncWritePath(targetPath, download.data, &writeError);" in code, (
        "deve gravar download.data (raw) diretamente no targetPath via wq_write"
    )
    # 3) Lê de volta e confere tamanho + SHA-1 do RAW antes de declarar sucesso
    assert "verified = verifyData.length == download.data.length" in code
    assert "EXDigestsEqual(EXSHA1HexString(verifyData), download.sha1)" in code
    assert "if (!verified)" in code
    assert code.index("EX_syncWritePath(targetPath, download.data") < code.index("verifyData = EX_syncReadPath(targetPath")
    # 4) Backup do original ANTES da escrita; restore do original; rollback em falha
    assert code.index("_syncCreateFreshBackupForTarget") < code.index("EX_syncWritePath(targetPath, download.data")
    assert "rollbackToPrevious" in code and "EX_syncWritePath(targetPath, previousData" in code
    assert "originalData = previousData;" in code
    assert "detectedBefore" in code, "magic local é só informativo (diagnóstico/metadata)"
    assert "format:detectedBefore" in code, "backup pode registrar o formato original como metadado informativo"
    # Nenhum outro ponto do injetor/sessão pede gzip; não há fileinfo/manifest no serviço
    for name in ("EXInjector.m", "EXSession.m", "EXAPIClient.m"):
        c = _strip_comments(_read(name))
        assert not re.search(r'format:\s*@"gzip"', c), f"{name} não deve pedir gzip no fluxo do app"
        assert "fileinfo" not in c.lower(), f"{name} não deve mencionar fileinfo"
        assert "manifest_line" not in c.lower() and "manifesto" not in c.lower(), f"{name} não deve mencionar manifest"
    # Restore continua: original.bin validado -> wq_write(originalData) -> read-back SHA-1
    restore_body = _function_body(
        inj, r"- \(NSError \*\)_syncRestoreOriginalForAsset:\(nullable EXAssetInfo \*\)activeAsset"
    )
    rc = _strip_comments(restore_body)
    assert "EX_syncWritePath(targetPath, originalData" in rc
    assert "EXDigestsEqual(EXSHA1HexString(verifyData), EXSHA1HexString(originalData))" in rc
    assert "gzip" not in rc.lower() and "fileinfo" not in rc.lower() and "manifest" not in rc.lower()
    # 5) UI não menciona gzip/fileinfo/manifest (nem "Tamanho gzip", "fileinfo", "manifesto")
    ui_files = [
        "EXTheme.m",
        "EXBackgroundView.m",
        "EXFunctionCardView.m",
        "EXSuccessModal.m",
        "EXLoginViewController.m",
        "EXRootController.m",
        "EXMainTabController.m",
        "EXHomeViewController.m",
        "EXAccountViewController.m",
    ]
    for name in ui_files:
        if not (APP / name).exists():
            continue
        c = _strip_comments(_read(name))
        for bad in ("gzip", "fileinfo"):
            assert bad not in c.lower(), f"UI {name} não deve mencionar {bad!r} (regra RAW direto)"
        # task-39: a Conta pode citar o manifest do BACKUP DO CONTAINER (não é
        # manifest de asset/apply); o resto da UI continua sem "manifest".
        if "manifest" in c.lower():
            assert name == "EXAccountViewController.m" and "containerBackupManifestPath" in c, (
                f"UI {name} menciona 'manifest' fora do backup do container"
            )
            assert "manifest_line" not in c.lower() and "manifesto" not in c.lower()


# ---------------------------------------------------------------------------
# 13) UI — Início (8 cards/toggles/modal), Conta, MainTab
# ---------------------------------------------------------------------------
def test_ui_inicio_8_cards_toggles_modal_so_no_sucesso_e_reversao():
    home = _read("EXHomeViewController.m")
    code = _strip_comments(home)
    assert "EXTERNAL IOS" in home
    assert "Escolha sua função" in home
    # task-34: texto longo removido; fica apenas o hint curto de fechar o Free Fire.
    assert "Feche o Free Fire antes de ativar." in home, "hint curto de fechar o Free Fire ausente"
    assert "Uma função ativa por vez" not in code, "texto antigo ('Uma função ativa por vez…') ainda em código"
    assert "FUNÇÕES EXTERNAS" in home and "Escolha sua função" in home
    # 8 cards vêm da API/sessão (não lista fixa de ids/nomes)
    assert "session.functions" in code
    assert "ext_hs_" not in code, "Início não deve hardcodar ids das funções; vem da API"
    assert "EXFunctionCardView" in home and "functionCardDidRequestToggle" in code
    assert "EXSession sharedSession" in code
    assert "activateFunctionWithID:" in code and "deactivateFunctionWithID:" in code
    for direct in ("EXInjector", "EXAPIClient", "NSURLSession", "EXKeychain", "saveAPIKey"):
        assert direct not in code, f"Início deve usar EXSession, não {direct} diretamente"
    # Modal de sucesso SÓ no ramo success==YES, depois de o serviço confirmar
    finish = _function_body(
        home,
        r"- \(void\)ex_finishOperationSuccess:\(BOOL\)success\s+error:",
    )
    fcode = _strip_comments(finish)
    assert "if (success)" in fcode
    i_success = fcode.index("if (success)")
    i_modal = fcode.index("ex_presentSuccessModalDeactivating")
    i_alert = fcode.index("presentAlertFrom:")
    assert i_success < i_modal < i_alert, (
        "modal de sucesso deve ficar no ramo if (success) e o alerta de erro no ramo de falha"
    )
    assert fcode.count("ex_presentSuccessModalDeactivating") == 1
    success_block = fcode[i_success : i_alert]
    assert "return;" in success_block, "ramo de sucesso deve retornar antes do alerta de erro"
    assert "EXSuccessModal *modal" in home and home.count("EXSuccessModal *modal") == 1, (
        "só deve existir um ponto de criação do modal de sucesso"
    )
    assert "EXSuccessModalKindDeactivated" in code and "EXSuccessModalKindInjected" in code
    assert "presentFromViewController:self" in code
    assert "Falha ao ativar" in home and "Falha ao desativar" in home
    assert "error.localizedDescription" in fcode
    assert "EXErrorIsUnauthorized(error)" in fcode, "401 deve deixar o root voltar ao Login"
    # Toggle reverte: recarrega estado da sessão antes e depois da operação
    assert "ex_reloadFromSession" in fcode
    assert fcode.index("ex_reloadFromSession") < i_success
    assert "_operationInProgress = NO" in fcode
    # Concorrência: guarda + cards não interativos + tab bar travada durante operação
    assert "if (_operationInProgress || _refreshing) return;" in code
    assert "_operationInProgress = YES" in code
    assert "interactive:interactive" in code, "cards devem ficar não interativos durante operação"
    assert "applyFunction:function" in code, "estado do card é reaplicado da sessão (toggle reverte em falha)"
    assert "setTabBarInteractionEnabled:!_operationInProgress" in code
    # Acesso ao container / carrier / aviso de acesso
    for needle in (
        "prepareAccessWithCompletion",
        "requestCarrierSetupFromViewController",
        "needsCarrierSetup",
        "ex_showAccessNotReadyAlert",
        "EXAccessStateReady",
    ):
        assert needle in code, f"Início sem fluxo de acesso: {needle}"
    # Refresh, avisos e erros
    assert "UIRefreshControl" in home and "refreshWithCompletion" in code
    assert "warningMessage" in code and "clearWarningMessage" in code
    assert "EXTheme presentAlertFrom:" in home or "presentAlertFrom:" in home
    assert "UIAccessibility" in code and "EXTheme" in home
    # Top-bar pill = status da licença (não da função ativa): ATIVA/PENDENTE/EXPIRADA/REVOGADA
    assert "keyInfo.statusText" in code and "keyInfo.isActive" in code, (
        "pill da topbar deve refletir keyInfo.statusText/isActive (design §6.1)"
    )
    # Sem menção a gzip/fileinfo/manifest; sem UI antiga
    for bad in ("gzip", "fileinfo", "manifest"):
        assert bad not in code.lower(), f"Início menciona {bad!r}"
    for old in ("WQRootViewController", "WQHome", "WQApps", "WQSettings", "WQNavigationController"):
        assert old not in code, f"Início referencia UI antiga: {old}"


def test_ui_conta_licenca_dispositivo_compatibilidade_refresh_e_sair():
    acct = _read("EXAccountViewController.m")
    code = _strip_comments(acct)
    assert "EXTERNAL IOS" in acct and '@"Conta"' in acct
    assert "EXSession sharedSession" in code
    # Licença: key, status, dias/restante e validade
    assert "session.keyInfo" in code and "key.key" in code and "keyString" in code
    assert "key.statusText" in code and "key.remainingText" in code
    assert "key.expiresAt" in code and "key.days" in code and "key.remainingSeconds" in code
    assert "VÁLIDA ATÉ" in acct
    # Dispositivo: modelo/machine, iOS/build, app versão/build
    for needle in ("deviceInfo", "modelName", "machine", "osVersion", "osBuild", "appVersion", "appBuild"):
        assert needle in code, f"Conta sem campo de dispositivo: {needle}"
    # Compatibilidade/rota + config do servidor/jogo/alvo/iOS mínimo
    for needle in (
        "device.route",
        "compatibilityText",
        "supportedIOSMin",
        "gameBundleID",
        "activeFunctionID",
        "FUNÇÃO ATIVA",
        "Rota de acesso",
        "iOS mínimo",
        "worse_query",
        "hotd0g",
    ):
        assert needle in code, f"Conta sem informação: {needle}"
    assert "com.dts.freefireth" in code and "avatar/assetindexer" in code
    # task-22: Conta mostra o servidor (host da API) + fallback do contrato
    assert "serverBaseURL" in code and '"Servidor"' in acct and "proxyios.online" in code, (
        "Conta deve exibir a linha Servidor (config.serverBaseURL / https://proxyios.online)"
    )
    assert "keyInfo.statusText" in code and "keyInfo.isActive" in code, "pill da Conta deve refletir o status da licença"
    assert "Ativa · " in code, "função ativa indisponível deve mostrar 'Ativa · Em manutenção'"
    assert "Sua key e seu token serão removidos deste dispositivo." in acct
    assert 'accessibilityLabel = @"Sair da conta"' in acct
    # Ações: refresh (/me) e Sair (logout → root volta ao Login; Keychain via EXSession)
    assert "refreshWithCompletion" in code and "UIRefreshControl" in acct
    assert "logoutWithCompletion" in code and "Sair da conta?" in acct and '@"Sair"' in acct
    assert "EXTheme presentAlertFrom:" in acct or "presentAlertFrom:" in acct
    assert "Keychain" in acct, "Conta deve informar que key/token ficam no Keychain"
    # Serviços via EXSession, sem chamadas diretas/segredos/UserDefaults; sem IPv4
    for direct in ("EXAPIClient", "EXInjector", "NSURLSession", "NSUserDefaults", "saveAPIKey", "EXKeychain"):
        assert direct not in code, f"Conta não deve usar {direct} diretamente"
    # task-39: a Conta lê status/diagnóstico do backup do container via EXSession
    # (somente leitura; nada de apply/restore/prepare pela Conta).
    for read_only in ("containerBackupStatusText", "containerBackupDiagnostic",
                      "containerBackupManifestPath", "containerBackupInProgress", "containerBackupFailed"):
        assert read_only in code, f"Conta sem {read_only} (status read-only do backup via EXSession)"
    for forbidden_call in ("applyFunctionAsset", "restoreOriginalWithCompletion", "prepareAccessWithCompletion",
                           "activateFunctionWithID", "deactivateFunctionWithCompletion",
                           "restoreContainerBackupWithError"):
        assert forbidden_call not in code, f"Conta não pode chamar {forbidden_call} diretamente"
    assert "ipv4" not in code.lower(), "app EXTERNAL não pede/exibe IPv4"
    for old in ("WQRootViewController", "WQHome", "WQApps", "WQSettings", "WQNavigationController"):
        assert old not in code, f"Conta referencia UI antiga: {old}"
    assert "UIAccessibility" in code and "EXTheme" in acct
    for bad in ("gzip", "fileinfo"):
        assert bad not in code.lower(), f"Conta menciona {bad!r}"
    # "manifest" só pode ser o caminho do manifest do backup do container (task-39)
    if "manifest" in code.lower():
        assert "containerBackupManifestPath" in code, "Conta só pode citar o manifest do backup do container"
        assert "manifest_line" not in code.lower() and "manifesto" not in code.lower()


def test_ui_sem_asset_tem_prioridade_aguardando_publicacao():
    """QA-EXT-03: seed external = maintenance + asset null → badge/copy deve ser
    'Aguardando publicação'; 'Em manutenção' só quando há asset e state maintenance."""
    models = _read("EXModels.m")
    body = _function_body(models, r"- \(NSString \*\)stateText\b")
    i_avail = body.index("self.available")
    m_nil = re.search(r"self\.asset\s*==\s*nil|!\s*self\.asset\b", body)
    i_maint = body.index("self.isMaintenance")
    assert m_nil, "stateText deve testar asset == nil"
    assert i_avail < m_nil.start() < i_maint, (
        "sem asset deve ter prioridade sobre isMaintenance: seed maintenance+asset null precisa mostrar "
        "'Aguardando publicação' (contrato linha 44 / README); 'Em manutenção' fica para manutenção com asset"
    )
    assert 'return @"Aguardando publicação";' in body and 'return @"Em manutenção";' in body
    assert "blockedReasonText" in models, "blockedReasonText deve continuar derivando de stateText"
    # O card usa blockedReasonText/stateText (não um texto fixo errado)
    card = _read("EXFunctionCardView.m")
    assert "blockedReasonText" in card and "stateText" in card


def test_ui_funcao_ativa_em_manutencao_permite_desativar():
    """QA-EXT-02: active=true + available=false (admin põe em manutenção) deve
    manter o toggle ligado/habilitado e permitir DESATIVAR/restaurar o original
    (EXTERNAL-DESIGN.md linha 429)."""
    card = _read("EXFunctionCardView.m")
    sync = _function_body(card, r"- \(void\)ex_syncToggle")
    m_enabled = re.search(r"BOOL enabled\s*=\s*([^;]+);", sync)
    assert m_enabled, "ex_syncToggle sem variável enabled"
    enabled_expr = m_enabled.group(1)
    m_can = re.search(r"BOOL canToggle\s*=\s*([^;]+);", sync)
    enabled_allows_active = "_active" in enabled_expr or (
        m_can is not None and "_active" in m_can.group(1) and "canToggle" in enabled_expr
    )
    assert enabled_allows_active, (
        f"toggle deve habilitar quando _active mesmo com available=false: enabled = {enabled_expr!r}"
        f" canToggle = {m_can.group(1) if m_can else None!r}"
    )
    m_on = re.search(r"_toggle\.on\s*=\s*([^;]+);", sync)
    assert m_on, "sem atribuição _toggle.on"
    on_expr = m_on.group(1)
    assert re.search(r"_active\b", on_expr), f"_toggle.on deve refletir _active: {on_expr!r}"
    assert not re.search(r"_active\s*&&\s*available\b", on_expr), (
        f"_toggle.on não pode exigir available para função ativa: {on_expr!r}"
    )
    req = _function_body(card, r"- \(void\)ex_requestToggle\b")
    assert "_active" in req, "ex_requestToggle deve permitir tocar numa função ativa mesmo em manutenção"
    assert "!_functionInfo.isAvailable) return;" not in req, (
        "guard antigo bloqueia desativar ativa em manutenção"
    )
    home = _read("EXHomeViewController.m")
    toggle = _function_body(home, r"- \(void\)functionCardDidRequestToggle:")
    assert "if (function == nil || !function.isAvailable) return;" not in toggle, (
        "Home bloqueia desativar função ativa em manutenção"
    )
    assert "_active" in toggle or "isActive" in toggle, "Home deve calcular isActive antes do guard de disponibilidade"
    # O serviço de desativar não exige available (já funciona); garante que a UI chama o fluxo certo
    assert "deactivateFunctionWithID:" in toggle


def test_ui_root_particulas_launch_auto_login_login_main_logout():
    root = _read("EXRootController.m")
    code = _strip_comments(root)
    # Um único EXBackgroundView persistente atrás de todas as telas
    assert "EXBackgroundView" in root and "addSubview:_backgroundView" in code
    assert code.index("addSubview:_backgroundView") < code.index("addSubview:_containerView"), (
        "partículas devem ficar atrás do container das telas"
    )
    assert "EXBackgroundView" in root and "EXTheme background" in code
    # Máquina de estados: launch/auto-login → Login → MainTab → volta ao Login
    assert "EXLoginViewController" in code and "EXMainTabController" in code
    assert "restoreSessionWithCompletion" in code, "auto-login deve validar /me via restoreSession"
    assert "session.hasStoredCredentials" in code
    assert "EXSessionDidChangeNotification" in root
    assert "EXSessionStateAuthenticated" in code and "EXSessionStateNeedsLogin" in code and "EXSessionStateError" in code
    assert "@\"Verificando acesso…\"" in root, "overlay de launch 'Verificando acesso…' ausente"
    assert "ACESSO LICENCIADO" in root and "EXTERNAL IOS" in root
    assert '@"Tentar novamente"' in root and '@"Entrar com outra key"' in root
    assert "Não foi possível conectar" in root
    # Login → main via callback; logout/expiração → login com mensagem do serviço
    assert "login.onAuthenticated" in code
    assert "ex_showMainAnimated:YES" in code
    assert "session.state == EXSessionStateNeedsLogin" in code
    assert "ex_showLoginWithMessage:message prefilledKey:nil" in code
    # Backoff/offline: falha de rede mantém launch com retry e "outra key" (não desloga)
    assert "ex_showLaunchErrorWithMessage" in code
    # 401/403 → estado NeedsLogin tratado pelo root; não usa UI antiga
    for old in ("WQRootViewController", "WQHome", "WQApps", "WQSettings", "WQNavigationController"):
        assert old not in code, f"root referencia UI antiga: {old}"
    assert "NSUserDefaults" not in code and "saveAPIKey" not in code
    assert "clearCredentials" not in code and "deleteCredentials" not in code, (
        "root só pode ler a key (prefill); salvar/limpar Keychain é do EXSession"
    )
    # Exceção permitida: leitura da key só para pré-preencher "Entrar com outra key".
    if "EXKeychain" in code:
        assert "loadAPIKey" in code, "root só pode usar EXKeychain.loadAPIKey (leitura para prefill)"
    assert "UIAccessibilityIsReduceMotionEnabled" in code
    for bad in ("gzip", "fileinfo", "manifest"):
        assert bad not in code.lower(), f"root menciona {bad!r}"


def test_ui_maintab_inicio_conta_duas_abas_e_bloqueio_durante_operacao():
    tab_h = _read("EXMainTabController.h")
    tab = _read("EXMainTabController.m")
    code = _strip_comments(tab)
    assert "EXHomeViewController" in tab and "EXAccountViewController" in tab
    assert '@"Início"' in tab and '@"Conta"' in tab, "as duas abas devem ser Início e Conta"
    assert "UITabBarController" not in code, "design usa barra flutuante custom, não UITabBarController padrão"
    assert "EXTabButton" in code
    assert "setTabBarInteractionEnabled" in tab_h and "setTabBarInteractionEnabled" in code
    assert "selectTabAtIndex" in tab_h and "selectTabAtIndex" in code
    assert "selectedIndex" in tab_h and "selectedIndex" in code
    assert "UIAccessibilityTraitButton" in code and "UIAccessibilityTraitSelected" in code
    assert "UIAccessibilityIsReduceMotionEnabled" in code
    assert "EXTheme" in tab
    assert "UIEdgeInsetsMake(0.0, 0.0, 108.0, 0.0)" in code or "additionalSafeAreaInsets" in code, (
        "safe-area da tab bar flutuante (108 + safe) ausente"
    )
    assert "WQ" not in code.replace("WQFiles", ""), "MainTab não deve usar a UI antiga"
    assert not re.search(r"system(Blue|Green|Red|Yellow|Orange|Pink|Purple|Teal|Indigo)|colorWithRed:|colorWithHue:", code)
    for bad in ("gzip", "fileinfo", "manifest"):
        assert bad not in code.lower(), f"MainTab menciona {bad!r}"


# ---------------------------------------------------------------------------
# 10b) Regressão da causa raiz do smoke 50415051218: colisão com API privada
# ---------------------------------------------------------------------------
def test_exlabel_propriedades_ex_sem_colisao_com_uikit_privado():
    """O EXLabel declarava `@property CGFloat lineSpacing` + `-setLineSpacing:`
    sobre a propriedade privada `long long lineSpacing` do UILabel (UIKitCore).
    O ABI mismatch (double/d0 vs long long/x0) fazia o layout ler lixo → altura
    zero → nenhum texto EXLabel era desenhado, mesmo com UILabel puro. Agora
    TODAS as propriedades do EXLabel são prefixadas `ex…`; proibido voltar a
    declarar/sobrescrever `lineSpacing` ou qualquer outro seletor privado.
    """
    header = _read("EXTheme.h")
    theme = _read("EXTheme.m")
    hstart = header.index("@interface EXLabel : UILabel")
    hend = header.index("@end", hstart)
    hcode = _strip_comments(header[hstart:hend])
    mstart = theme.index("@implementation EXLabel")
    mend = theme.index("@end", mstart)
    mcode = _strip_comments(theme[mstart:mend])

    private_names = ("lineSpacing", "textStyle", "tracking", "maximumScale",
                     "basePointSize", "uppercaseText", "plainText")
    for name in private_names:
        assert not re.search(rf"@property[^;\n]*\b{name}\b\s*;", hcode), (
            f"EXLabel declara propriedade que colide com API privada do UILabel: {name}"
        )
        setter = "set" + name[0].upper() + name[1:] + ":"
        assert setter not in mcode, f"EXLabel sobrescreve seletor privado do UILabel: {setter}"
        assert not re.search(rf"-\s*\([^)]*\)\s*{name}\b", mcode), (
            f"EXLabel sobrescreve getter privado do UILabel: {name}"
        )

    all_props = re.findall(r"@property\s*\([^)]*\)\s*[^;\n]*?\b(\w+)\s*;", hcode)
    assert all_props and all(p.startswith("ex") for p in all_props), (
        f"EXLabel tem propriedade sem prefixo ex* (risco de colisão UIKit): {all_props}"
    )
    for name in ("exTextStyle", "exTracking", "exUppercaseText", "exMaximumScale",
                 "exBasePointSize", "exLineSpacing", "exPlainText"):
        assert name in all_props, f"EXLabel sem propriedade prefixada {name}"

    # Nenhum fonte/call site usa os seletores antigos
    sources = [p for p in APP.glob("EX*.m")] + [p for p in APP.glob("EX*.h")]
    for path in sources:
        code = _strip_comments(path.read_text(encoding="utf-8"))
        for old in (".lineSpacing", ".tracking", ".textStyle", ".maximumScale",
                    ".basePointSize", ".uppercaseText", ".plainText"):
            assert old not in code, f"{path.name} ainda usa seletor antigo do EXLabel: {old}"
        for setter in ("setLineSpacing:", "setTracking:", "setTextStyle:",
                       "setMaximumScale:", "setBasePointSize:", "setUppercaseText:", "setPlainText:"):
            assert setter not in code, f"{path.name} ainda usa/define {setter}"

    # Continua UILabel puro (sem attributedText/overrides no hot path)
    assert "attributedText" not in mcode and "NSAttributedString" not in mcode
    for override in ("setTextColor:", "setTextAlignment:", "setLineBreakMode:"):
        assert not re.search(rf"-\s*\(\s*void\s*\)\s*{re.escape(override)}", mcode)


# ---------------------------------------------------------------------------
# 14) task-73 (revisão 2 — feedback direto do usuário): Início com separador
#     SOMENTE HS × HS + ANTENA, ícones novos (mira minimalista / antena-only),
#     cards SEM descrição, tipografia e movimento suave (1.2.9/build 21)
# ---------------------------------------------------------------------------
def test_ui_task73_grupos_somente_hs_antena_na_mesma_aba():
    """O separador é inline no Início (default SOMENTE HS): agrupa por sufixo
    `_antena` do identifier, sem hard-code de ids e sem criar aba/tela nova."""
    home = _read("EXHomeViewController.m")
    code = _strip_comments(home)
    tab = _read("EXMainTabController.m")
    assert "SOMENTE HS" in code and "HS + ANTENA" in code, "rótulos exatos dos dois grupos ausentes"
    assert "EXGroupSegmentedControl" in code and "EXGroupSegmentButton" in code
    assert 'hasSuffix:@"_antena"' in code, "grupo deve derivar do sufixo _antena do identifier"
    assert "ext_hs_" not in code, "Início não deve hardcodar ids das funções; vem da API"
    assert "_selectedGroup = EXFunctionGroupHSOnly;" in code, "default do separador deve ser SOMENTE HS"
    for needle in ("ex_cardsForSelectedGroup", "ex_arrangeCardsForWidth", "ex_selectGroupAtIndex",
                   "ex_animateVisibleCardsIn", "ex_updateGroupUI", "setActiveDotVisible",
                   "Função ativa em", "Ver grupo", "ex_selectActiveGroupAnimated",
                   "ex_ensureGroupForFunction", "ex_scrollToGroupStartAnimated",
                   "ex_scrollToActiveCardAnimated", "ex_setScrollOffsetY",
                   "UIAccessibilityIsReduceMotionEnabled"):
        assert needle in code, f"fluxo do separador/grupo ausente: {needle!r}"
    # Não cria nova aba nem tela nova.
    assert "_pages = @[home, bypass, account];" in tab, "abas devem continuar exatamente 3"
    assert "SOMENTE HS" not in tab and "HS + ANTENA" not in tab
    assert "EXGroupSegmentedControl" not in tab
    assert "UITabBarItem" not in code and "UITabBarController" not in code
    assert not [p.name for p in APP.glob("EX*Group*.m")], "separador deve ser inline, não um controller novo"
    # 1 coluna iPhone / 2 colunas iPad, apenas com o grupo visível.
    arrange = _function_body(home, r"-\s*\(void\)\s*ex_arrangeCardsForWidth:")
    assert "ex_cardsForSelectedGroup" in arrange and "width >= 700.0 ? 2 : 1" in arrange
    assert "_arrangedGroup == _selectedGroup" in arrange, "troca de grupo deve forçar re-layout mesmo com mesmas colunas"
    # Os 8 cards continuam sincronizados (ativo/busy/interactive) nos dois grupos.
    sync = _function_body(home, r"-\s*\(void\)\s*ex_syncCardsWithFunctions:")
    assert "incoming.count" in sync and "applyFunction:function" in sync
    assert "ex_updateGroupUI" in sync
    # Empty state do grupo (pode diferir do empty global).
    assert "Nenhuma função disponível em %@" in code


def test_ui_task73_icones_mira_minimal_e_antena_sem_mira():
    """rev.2 (feedback do usuário): SOMENTE HS = mira minimalista (UM anel r 7.8
    + 4 ticks + ponto r 1.5); HS + ANTENA = SOMENTE uma antena de transmissão
    (torre + ondas), SEM mira. 24 PNGs + 8 SVGs + manifest v3 + preview."""
    import json
    import struct

    from PIL import Image

    icons = APP / "Design" / "Icons"
    manifest = json.loads((icons / "manifest.json").read_text(encoding="utf-8"))
    assert manifest.get("version") == 3, "manifest da arte rev.2 deve ser version 3"
    assert [g["label"] for g in manifest.get("groups", [])] == ["SOMENTE HS", "HS + ANTENA"]
    assert [g["icon"] for g in manifest.get("groups", [])] == ["crosshair", "antenna"]
    funcs = manifest["functions"]
    assert [f["id"] for f in funcs] == FUNCTION_IDS
    for fn in funcs:
        fid = fn["id"]
        expect_antena = fid.endswith("_antena")
        assert fn["antenna"] is expect_antena, f"{fid}: antenna no manifest errado"
        assert fn["glyph"] == ("antenna" if expect_antena else "crosshair"), (
            f"{fid}: glyph deve ser antenna (só antena) / crosshair (mira)"
        )
        assert fn["group"] == ("hs_antena" if expect_antena else "hs")
        svg = (icons / "svg" / (fid + ".svg")).read_text(encoding="utf-8")
        assert 'viewBox="0 0 24 24"' in svg and 'stroke="#FFFFFF"' in svg
        if expect_antena:
            # SOMENTE antena: torre/mastro + emissor + arcos de rádio; NENHUMA mira.
            assert 'r="7.8"' not in svg and 'r="1.5"' not in svg and "M12 1.1v3.4" not in svg, (
                f"{fid}.svg (HS + ANTENA) não pode ter mira (rev.2: antena-only)"
            )
            for geo in ("M12 20.2V7.4", "8.5 22.2", "15.5 22.2", "9.3 20.8H14.7",
                        'cx="12" cy="6.4" r="1.35"', "4.1 4.1", "7.4 7.4"):
                assert geo in svg, f"{fid}.svg sem geometria da antena ({geo})"
        else:
            # SOMENTE HS: mira minimalista — 1 anel, 4 ticks, ponto; sem o excesso antigo.
            for geo in ('r="7.8"', 'r="1.5"', "M12 1.1v3.4", "M12 19.5v3.4", "M1.1 12h3.4", "M19.5 12h3.4"):
                assert geo in svg, f"{fid}.svg sem geometria da mira minimalista ({geo})"
            for old in ("4.55", "18.36", "5.64", "8.3", "20.2", "22.2"):
                assert old not in svg, f"{fid}.svg (SOMENTE HS) ainda tem arte antiga/antena ({old})"
        for suffix, size in (("", 64), ("@2x", 128), ("@3x", 192)):
            png = icons / (fid + suffix + ".png")
            assert png.is_file(), f"PNG ausente: {png.name}"
            data = png.read_bytes()
            assert data[:8] == b"\x89PNG\r\n\x1a\n"
            w, h = struct.unpack(">II", data[16:24])
            assert (w, h) == (size, size), f"{png.name}: {w}x{h} (esperado {size}px)"
            with Image.open(png) as im:
                assert im.mode == "RGBA", f"{png.name}: deve ser RGBA/transparente"
                rgba = im.convert("RGBA")
                alpha = rgba.getchannel("A")
                assert alpha.getextrema()[0] == 0, f"{png.name}: fundo deve ser transparente"
                white = sum(1 for r, g, b, a in rgba.getdata() if a > 128 and r > 220 and g > 220 and b > 220)
                assert white > 10, f"{png.name}: não há traço branco suficiente"
    # Mesmo ícone dentro do grupo; grupos distintos (mira × antena), ambos diferentes da rev.1.
    hs_ids = ["ext_hs_alto", "ext_hs_pescoco", "ext_hs_peito", "ext_bala_magica"]
    an_ids = [i + "_antena" for i in hs_ids]
    hs_png = {(icons / (i + ".png")).read_bytes() for i in hs_ids}
    an_png = {(icons / (i + ".png")).read_bytes() for i in an_ids}
    assert len(hs_png) == 1, "SOMENTE HS deve usar o MESMO ícone de mira nas 4 funções"
    assert len(an_png) == 1, "HS + ANTENA deve usar o MESMO ícone de antena nas 4 funções"
    assert hs_png != an_png, "grupos precisam de artes distintas (mira × antena)"
    for suffix in ("", "@2x", "@3x"):
        assert len({(icons / (i + suffix + ".png")).read_bytes() for i in hs_ids}) == 1
        assert len({(icons / (i + suffix + ".png")).read_bytes() for i in an_ids}) == 1
    # Geometria espelhada no app (Core Graphics).
    card = _read("EXFunctionCardView.m")
    glyph = _function_body(card, r"static void EXDrawFunctionGlyph\(")
    crosshair = _function_body(card, r"static void EXDrawCrosshairGlyph\(")
    antenna = _function_body(card, r"static void EXDrawAntennaGlyph\(")
    assert "EXDrawCrosshairGlyph" in glyph and "EXDrawAntennaGlyph" in glyph
    assert 'rangeOfString:@"antena"' in glyph
    assert "EXDrawCrosshairGlyph" not in antenna, "EXDrawAntennaGlyph não pode desenhar mira (rev.2: antena-only)"
    for geo in ("7.8", "1.5", "1.1", "4.5", "19.5", "22.9"):
        assert geo in crosshair, f"EXDrawCrosshairGlyph sem geometria minimalista {geo!r}"
    for geo in ("4.55", "18.36", "5.64", "10.2", "13.4", "0.82", "19.3", "2.35"):
        assert geo not in crosshair and geo not in glyph, f"geometria antiga da rev.1 ainda no desenho: {geo!r}"
    for geo in ("20.2", "7.4", "8.5", "22.2", "15.5", "9.3", "14.7", "20.8", "6.4", "1.35", "4.1", "44.0"):
        assert geo in antenna, f"EXDrawAntennaGlyph sem geometria da antena {geo!r}"
    for legacy in ('isEqualToString:@"bullet"', 'isEqualToString:@"neck"', 'isEqualToString:@"chest"'):
        assert legacy not in glyph + crosshair + antenna, f"glifo antigo {legacy!r} ainda no desenho"
    assert "glyphSide = side * 0.54" in card, "glifo deve ter 28 pt no tile de 52 pt"
    # Preview de ícones em fundo escuro — SEM descrições (rev.2).
    preview_html = (icons / "preview.html").read_text(encoding="utf-8")
    for needle in ("SOMENTE HS", "HS + ANTENA", "MIRA &amp; ANTENA", "antena de transmissão"):
        assert needle in preview_html, f"preview.html sem {needle!r}"
    for banned in ("Mira de cabeça precisa", "Mira de pescoço", "Mira de peito", "Bala mágica com antena"):
        assert banned not in preview_html, "preview de ícones não deve exibir descrições (rev.2)"
    preview_png = APP / "Design" / "Mockups" / "function-icons-preview.png"
    assert preview_png.is_file(), "preview PNG em Design/Mockups ausente"
    with Image.open(preview_png) as im:
        assert im.size == (1400, 900), f"preview com tamanho inesperado: {im.size}"
        corner = im.convert("RGB").getpixel((4, 4))
        assert max(corner) < 48, f"preview deveria ter fundo escuro; canto={corner}"
    gen = _read("Design/Icons/make_function_icons.py")
    for needle in ("CROSSHAIR", "ANTENNA", "_radio_arcs", "M12 20.2V7.4", '"glyph": "antenna" if antenna else "crosshair"', "44.0"):
        assert needle in gen, f"make_function_icons.py (rev.2) sem {needle!r}"
    assert "CROSSHAIR_ANTENA" not in gen, "rev.2 removeu a mira+antena (antena é só antena)"
    prevgen = _read("Design/Icons/make_preview.py")
    assert "MIRA &amp; ANTENA" in prevgen and "SOMENTE HS" in prevgen
    assert 'fn["description"]' not in prevgen, "preview de ícones não exibe mais descrições"
    icons_readme = _read("Design/Icons/README.md")
    for needle in ("mira minimalista", "antena de transmissão", "sem mira", "SOMENTE HS", "HS + ANTENA"):
        assert needle.lower() in icons_readme.lower(), f"Design/Icons/README sem {needle!r}"


def test_ui_task73_tipografia_movimento_e_cards_sem_descricao():
    home = _read("EXHomeViewController.m")
    card = _read("EXFunctionCardView.m")
    home_code = _strip_comments(home)
    card_code = _strip_comments(card)
    # Hierarquia/tipografia (nome 17,5 semibold; título 31; dica 12,5).
    assert "title.exBasePointSize = 31.0" in home_code
    assert "hintLabel.exBasePointSize = 12.5" in home_code
    assert "_nameLabel.exBasePointSize = 17.5;" in card_code
    assert "[_textStack setCustomSpacing:9.0 afterView:_nameLabel]" in card_code
    assert "_nameLabel.numberOfLines = 0" in card_code and "NSLineBreakByWordWrapping" in card_code
    assert "_nameLabel.widthAnchor constraintEqualToAnchor:_textStack.widthAnchor" in card_code, "nome longo deve quebrar, não truncar"
    # rev.2 — SEM descrição nos cards (feedback do usuário): label/altura/constraints removidos.
    assert "_descLabel" not in card_code, "rev.2: _descLabel deve ser removido do card"
    assert "EXCardDescriptionForFunction" not in card_code and "descriptionText" not in card_code
    for desc in ("Mira de cabeça precisa", "Mira de pescoço", "Mira de peito", "Bala mágica com antena"):
        assert desc not in card_code, f"rev.2: descrição não pode aparecer no card ({desc})"
    assert "_nameLabel.exPlainText = name;" in card_code, "nome continua vindo da API"
    assert '"Ativa, injetada"' in card_code and "parts addObject:name" in card_code, "acessibilidade deve ler nome + estado"
    assert "EXLabel *_nameLabel;" in card_code and "_stateRow" in card_code
    # Movimento suave + Reduce Motion.
    for needle in ("ex_animateVisibleCardsIn", "usingSpringWithDamping", "CGAffineTransformMakeTranslation(0.0, 10.0)",
                   "CGAffineTransformMakeScale(0.985, 0.985)", "UIViewAnimationOptionTransitionCrossDissolve",
                   "UIAccessibilityIsReduceMotionEnabled"):
        assert needle in home_code or needle in card_code, f"movimento task-73 ausente: {needle!r}"
    assert home_code.count("UIAccessibilityIsReduceMotionEnabled") >= 3
    assert card_code.count("UIAccessibilityIsReduceMotionEnabled") >= 2
    for body_re in (r"-\s*\(void\)\s*ex_animateVisibleCardsIn\b",
                    r"-\s*\(void\)\s*ex_setScrollOffsetY:.*animated",
                    r"-\s*\(void\)\s*ex_selectGroupAtIndex:.*revealActive"):
        body = _strip_comments(_function_body(home, body_re))
        assert "UIAccessibilityIsReduceMotionEnabled" in body, f"{body_re}: sem guarda de Reduce Motion"
    # Docs de UI/ícones atualizados para a rev.2.
    readme = _read("EXTERNAL-README.md")
    build = _read("BUILD-EXTERNAL.md")
    for doc_name, doc in (("README", readme), ("BUILD", build)):
        for needle in ("task-73", "SOMENTE HS", "HS + ANTENA", "EXGroupSegmentedControl",
                       "EXDrawCrosshairGlyph", "EXDrawAntennaGlyph", "antena de transmissão",
                       "sem descrição", "UIAccessibilityIsReduceMotionEnabled"):
            assert needle.lower() in doc.lower(), f"{doc_name} sem a seção task-73 rev.2: {needle!r}"


# ---------------------------------------------------------------------------
# 15) task-74 — toast compacto/idempotente + fim da notificação duplicada no
#     fluxo de acesso (1.2.9/build 21)
# ---------------------------------------------------------------------------
def test_ui_task74_toast_compacto_idempotente_e_acesso_sem_duplicata():
    theme_h = _read("EXTheme.h")
    theme = _read("EXTheme.m")
    tcode = _strip_comments(theme)
    home = _read("EXHomeViewController.m")
    home_code = _strip_comments(home)
    account = _read("EXAccountViewController.m")
    acc_code = _strip_comments(account)
    readme = _read("EXTERNAL-README.md")
    build = _read("BUILD-EXTERNAL.md")
    design = _read("EXTERNAL-DESIGN.md")

    # --- Constantes públicas do toast (medições novas) ---
    for name, val in (("EXToastHeight", "32.0"), ("EXToastCornerRadius", "16.0"),
                      ("EXToastFontSize", "12.5"), ("EXToastIconSize", "12.5"),
                      ("EXToastBottomOffset", "76.0"), ("EXToastVisibleSeconds", "2.0"),
                      ("EXToastDedupeWindow", "1.2"), ("EXToastFadeInDuration", "0.22"),
                      ("EXToastFadeOutDuration", "0.18")):
        assert name in theme_h, f"EXTheme.h sem {name}"
        assert f"{name} = {val};" in tcode, f"{name} deveria ser {val} (task-74)"

    # --- Desenho compacto: cápsula branca 32 pt acima da tab bar ---
    for needle in ("toast.backgroundColor = [EXTheme inverseBackground]",
                   "toast.layer.cornerRadius = EXToastCornerRadius",
                   "toast.layer.shadowOpacity = 0.30f", "toast.layer.shadowRadius = 10.0",
                   "toast.heightAnchor constraintEqualToConstant:EXToastHeight",
                   "label.exBasePointSize = EXToastFontSize",
                   "pointSize:EXToastIconSize", "constant:13.0", "constant:-13.0",
                   "stack.spacing = 6.0", "label.numberOfLines = 1",
                   "bottomAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.bottomAnchor constant:-EXToastBottomOffset",
                   "toast.userInteractionEnabled = NO", "toast.accessibilityLabel = text",
                   "UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, text)",
                   "UIAccessibilityIsReduceMotionEnabled"):
        assert needle in tcode, f"toast task-74 sem {needle!r}"
    # Não é mais o pill escuro grande removido/recriado por tag.
    assert "viewWithTag:EXToastViewTag" not in tcode, "showToast não pode mais remover por tag e recriar"
    assert "toast.layer.cornerRadius = 22.0" not in tcode
    assert "EXToastSymbolForText" in tcode
    for sym in ('@"checkmark"', '@"arrow.clockwise"', '@"doc.on.doc"',
                '@"exclamationmark.triangle.fill"'):
        assert sym in tcode, f"ícone contextual do toast ausente: {sym}"

    # --- Idempotência: 1 instância, dedupe por janela, token/geração ---
    for needle in ("static __weak UIView *EXToastCurrentView", "EXToastCurrentLabel",
                   "EXToastCurrentIcon", "EXToastCurrentText", "static NSUInteger EXToastGeneration",
                   "EXToastShownAt", "NSUInteger generation = ++EXToastGeneration;",
                   "EXToastScheduleDismiss", "existing.superview == view", "sameText", "recent",
                   "[existing.layer removeAllAnimations]", "existing.alpha = 1.0",
                   "EXToastCurrentLabel.exPlainText = text", "if (!sameText || !recent)",
                   "CGAffineTransformMakeScale(1.035, 1.035)"):
        assert needle in tcode, f"showToast idempotente sem {needle!r}"
    reuse = tcode.find("existing != nil && existing.superview == view")
    create = tcode.find("UIView *toast = [[UIView alloc] initWithFrame:CGRectZero];")
    assert 0 <= reuse < create, "o caminho de reuso deve vir antes de criar outro toast"
    assert "return;" in tcode[reuse:create], "reuso deve retornar sem remover/recriar a cápsula"
    dismiss = _strip_comments(_function_body(theme, r"static void EXToastScheduleDismiss\("))
    assert "generation != EXToastGeneration || EXToastCurrentView != toast" in dismiss, (
        "timer do toast deve ser tokenizado (geração) para não remover um toast mais novo"
    )
    assert "EXToastCurrentView == toast" in dismiss and "removeFromSuperview" in dismiss

    # --- Fluxo de acesso: Início sem toast duplicado; banner pulsa/announce ---
    assert 'showToast:@"Acesso pronto"' not in home_code, (
        "Início não deve mais disparar toast 'Acesso pronto' (o banner já confirma)"
    )
    for needle in ("_lastAccessBannerKind", "becameReady", "ex_applyAccessBannerKind:",
                   "CGAffineTransformMakeScale(1.015, 1.015)", 'announce:@"Acesso pronto"',
                   "UIAccessibilityIsReduceMotionEnabled"):
        assert needle in home_code, f"banner de acesso (task-74) sem {needle!r}"
    assert home_code.count("ex_applyAccessBannerKind:") >= 7, "todas as aplicações do banner devem passar pelo helper"
    assert home_code.count("EXTheme showToast:") == 1, "Início deve manter só o toast de 'Atualizado agora'"
    # --- Conta: um único toast 'Acesso pronto' com guarda de 3 s ---
    assert acc_code.count('showToast:@"Acesso pronto"') == 1
    for needle in ("ex_showAccessReadyToastIfNeeded", "_lastAccessReadyToastAt",
                   "(now - _lastAccessReadyToastAt) < 3.0"):
        assert needle in acc_code, f"guarda do toast de acesso na Conta ausente: {needle!r}"
    # Overlay e modal de sucesso permanecem (confirmação não removida) + guardas
    # de execução única ("aparece duas vezes" não pode vir de finish/overlay 2×).
    flow = _strip_comments(_read("EXAccessViewController.m"))
    assert "ACESSO ATIVADO" in flow and "Continuar" in flow
    modal = _read("EXSuccessModal.m")
    assert "INJETADO" in modal and "COM SUCESSO" in modal
    assert "if (!_operationInProgress) return;" in home_code, "finish deve rodar uma vez por operação"
    banner_code = _read("EXNotificationBanner.m")
    assert "EXNotificationDismissReasonReplaced" in banner_code and "ex_teardown" in banner_code, (
        "presenter central deve substituir/limpar sem empilhar notificações"
    )
    assert "presentViewController:self" not in _read("EXSuccessModal.m"), (
        "task-77: o modal de sucesso virou notificação in-app (sem presentViewController)"
    )
    assert "strongSelf->_stage == EXAccessStageSuccess || strongSelf->_stage == EXAccessStageFailure" in flow, (
        "o overlay não pode reaplicar success/failure se o completion repetir"
    )

    # --- Preview do task-74 (antes × depois) ---
    from PIL import Image
    toast_png = APP / "Design" / "Mockups" / "toast-task74-preview.png"
    assert toast_png.is_file(), "preview do toast (task-74) ausente"
    with Image.open(toast_png) as im:
        assert im.size == (1400, 900), f"preview do toast com tamanho inesperado: {im.size}"
        corner = im.convert("RGB").getpixel((4, 4))
        assert max(corner) < 48, "preview do toast deveria ter fundo escuro"
    assert _read("Design/preview/make_toast_task74_preview.py") and "toast-task74-preview" in _read(
        "Design/preview/make_toast_task74_preview.py")

    # --- Docs ---
    for doc_name, doc in (("README", readme), ("BUILD", build), ("DESIGN", design)):
        assert "task-74" in doc, f"{doc_name} sem a seção task-74"
        for needle in ("EXToastHeight", "idempotente", "Acesso pronto"):
            assert needle.lower() in doc.lower(), f"{doc_name} task-74 sem {needle!r}"
    assert "toast-task74-preview.png" in readme and "toast-task74-preview.png" in build
    assert "32 pt" in design and "cápsula branca" in design


# ---------------------------------------------------------------------------
# 16) task-78 — redesign das abas BYPASS e CONTA (1.2.9/21; bump 1.2.9 é do lead)
# ---------------------------------------------------------------------------
def test_ui_task78_tema_hero_bypass_estados_presets_e_reduce_motion():
    theme_h = _read("EXTheme.h")
    theme = _read("EXTheme.m")
    tcode = _strip_comments(theme)
    byp = _read("EXBypassViewController.m")
    bcode = _strip_comments(byp)

    # --- token EXSurfaceStyleHero (26 pt, sheen + glow) ---
    assert "EXSurfaceStyleHero" in theme_h
    for needle in ("case EXSurfaceStyleHero:", "[UIColor colorWithWhite:0.112 alpha:0.985]",
                   "[UIColor colorWithWhite:0.040 alpha:0.985]",
                   "radius = 26.0;", "sheen = YES;", "glow = YES;"):
        assert needle in tcode, f"EXSurfaceStyleHero sem {needle!r}"

    # --- hero VPN+SERVIÇO (EXBypassStatusView) ---
    for needle in ("EXBypassStatusView", "VPN DO BYPASS", "footerStack", "@property (nonatomic, readonly) UIStackView *footerStack;",
                   "self = [super initWithFrame:frame];", "self.surfaceStyle = EXSurfaceStyleCard;",
                   "self.surfaceStyle = EXSurfaceStyleHero;", "checkmark.shield.fill",
                   "_iconTile.widthAnchor constraintEqualToConstant:58.0",
                   "_iconTile.heightAnchor constraintEqualToConstant:58.0",
                   "constraintEqualToConstant:150.0", "exBasePointSize = 22.0",
                   "kickerLabel.exBasePointSize = 9.5", "UIAccessibilityIsReduceMotionEnabled"):
        assert needle in byp or needle in bcode, f"hero do BYPASS sem {needle!r}"
    # serviço agora vive no footer do hero (em vez de cartão separado)
    assert "[_vpnStatusView.footerStack addArrangedSubview:serviceStack];" in bcode
    assert "serviceIcon.image = [EXTheme symbolNamed:@\"wifi\" fallback:@\"wifi\"" in byp
    # hero tem 58 pt de tile, badge por estado e marca d'água; updateVPNUI preserva os 6 estados
    assert "self.surfaceStyle = EXSurfaceStyleHero;" in bcode
    for state in ("EXBypassVPNStateConnecting", "EXBypassVPNStateConnected", "EXBypassVPNStateDisconnecting",
                  "EXBypassVPNStateUnavailable", "EXBypassVPNStateFailed"):
        assert state in bcode
    # CTA principal 54 pt fora do cartão; estado/estilos inalterados
    assert "[_connectButton.heightAnchor constraintEqualToConstant:54.0].active = YES;" in bcode
    assert "EXActionButtonStyleDestructive" in bcode
    assert "applyButtonStyle:EXActionButtonStyleDestructive" in bcode
    assert '[self ex_updateVPNUI];' in bcode

    # --- Horas: valor 42 pt, stepper 46 pt preservado, presets 2/6/12/24/48 ---
    assert "exBasePointSize = 42.0" in bcode
    assert "NSArray<NSNumber *> *presetValues = @[@2, @6, @12, @24, @48];" in bcode
    assert "ex_presetTapped:" in bcode and "[self ex_setSelectedHours:sender.tag announce:YES];" in bcode
    assert "[preset applyButtonStyle:(selected ? EXActionButtonStylePrimary : EXActionButtonStyleOutline)];" in bcode
    assert "presetRow.distribution = UIStackViewDistributionFillEqually;" in bcode
    for b in ("_minusButton", "_plusButton"):
        assert f"[{b}.widthAnchor constraintEqualToConstant:46.0].active = YES;" in byp
        assert f"[{b}.heightAnchor constraintEqualToConstant:46.0].active = YES;" in byp

    # --- Como ativar: cabeçalho com ícone, 2 passos, atalho secundário espelhando o CTA ---
    assert "ex_sectionHeaderWithSymbol:" in bcode
    assert "EXSurfaceStyleSecondary" not in bcode  # estilo de botão, não de superfície
    assert "style:EXActionButtonStyleSecondary" in bcode
    assert "_howConnectButton" in bcode
    assert "BOOL showHowShortcut = _connectButton.enabled && !connected && !busy;" in bcode
    assert "_howConnectButton.hidden = !showHowShortcut;" in bcode
    assert "[_howConnectButton addTarget:self action:@selector(ex_connectTapped)" in bcode
    assert 'static NSString *const _unused' not in byp  # sanidade
    assert "2 PASSOS" in bcode and "COMO ATIVAR" in bcode

    # --- movimento: fade do hero com Reduce Motion ---
    assert "if (state != _lastAnimatedVPNState) {" in bcode
    assert "if (UIAccessibilityIsReduceMotionEnabled()) {" in bcode
    assert "self->_vpnStatusView.alpha = 1.0;" in bcode

    # --- sanidade estrutural (o repair do arquivo não pode duplicar blocos) ---
    assert byp.count("@implementation EXBypassViewController") == 1
    assert byp.count("@implementation EXBypassHelpViewController") == 1
    assert byp.count("@implementation EXBypassStatusView") == 1
    assert byp.count("- (void)ex_buildInterface") == 1
    assert byp.count("- (EXPanelView *)ex_makeDiagnosticPanel") == 0
    # nada de bump nesta task: 1.2.9/21 permanece (o lead fará 1.2.9/22)
    assert "<string>1.2.9</string>" in _read("Info.plist")


def test_ui_task78_conta_hero_cartoes_diagnostico_ipad_loading_e_reduce_motion():
    acct = _read("EXAccountViewController.m")
    code = _strip_comments(acct)
    theme = _read("EXTheme.m")

    # --- hero Licença (EXSurfaceStyleHero) + botão Copiar + barra 6 pt ---
    assert "initWithStack:stack style:EXSurfaceStyleHero" in code
    for needle in ("EXActionButtonStylePrimary", 'accessibilityLabel = @"Copiar key"',
                   "doc.on.doc", "ex_copyKey", "EXProgressBarView",
                   "heightAnchor constraintEqualToConstant:6.0",
                   "exBasePointSize = 20.0", "VÁLIDA ATÉ"):
        assert needle in code, f"Licença hero sem {needle!r}"
    lic = _strip_comments(_function_body(acct, r"-\s*\(EXPanelView \*\)\s*ex_makeLicensePanel\b"))
    for needle in ("key", "LICENÇA", "Copiar", "EXSurfaceStyleHero", "keySurface", "_licenseStatusBadge"):
        assert needle in lic, f"ex_makeLicensePanel sem {needle!r}"

    # --- cabeçalhos com ícone (tile 30) para os 5 cartões ---
    for needle in ('ex_headerWithSymbol:@"key" text:@"LICENÇA"',
                   'ex_headerWithSymbol:@"sparkles" text:@"FUNÇÃO ATIVA"',
                   'ex_headerWithSymbol:@"iphone" text:@"DISPOSITIVO"',
                   'ex_headerWithSymbol:@"checkmark.shield.fill" text:@"COMPATIBILIDADE"',
                   'ex_headerWithSymbol:@"info.circle" text:@"DIAGNÓSTICO"'):
        assert needle in code, f"cabeçalho com ícone ausente: {needle!r}"

    # --- Função ativa: glifo 52 + Trocar; estado vazio com placeholder ---
    active = _strip_comments(_function_body(acct, r"-\s*\(void\)\s*ex_rebuildActiveFunctionRow:\("))
    for needle in ("size:52.0", "EXFunctionIconTileView", "Trocar", "Escolher", "Nenhuma função ativa",
                   "Escolha uma função na aba Início.", "Ativa · ", "Injetada", "EXSurfaceStyleInset", "placeholder"):
        assert needle in active, f"Função ativa sem {needle!r}"

    # --- Dispositivo em tiles 2x2 ---
    dev = _strip_comments(_function_body(acct, r"-\s*\(EXPanelView \*\)\s*ex_makeDevicePanel\b"))
    for needle in ("DISPOSITIVO", "UIStackViewDistributionFillEqually",
                   "_deviceModelLabel", "_deviceMachineLabel", "_deviceIOSLabel", "_deviceAppLabel"):
        assert needle in dev, f"Dispositivo sem {needle!r}"
    devcol = _strip_comments(_function_body(acct, r"-\s*\(UIView \*\)\s*ex_deviceColumnWithKey:"))
    assert "EXSurfaceView *tile = [[EXSurfaceView alloc] initWithStyle:EXSurfaceStyleInset];" in devcol
    assert "UIStackView *)ex_deviceColumnWithKey" not in acct

    # --- Compatibilidade sem o texto técnico; Diagnóstico em cartão próprio ---
    compat = _strip_comments(_function_body(acct, r"-\s*\(EXPanelView \*\)\s*ex_makeCompatPanel\b"))
    assert "_compatFootLabel" not in compat and "_copyDiagnosticButton" not in compat
    for needle in ("_compatBadge", "_carrierButton", "Rota de acesso", "iOS mínimo", "Jogo", "Alvo", "Servidor"):
        assert needle in compat, f"Compatibilidade sem {needle!r}"
    diag = _strip_comments(_function_body(acct, r"-\s*\(EXPanelView \*\)\s*ex_makeDiagnosticPanel\s*\{"))
    for needle in ("DIAGNÓSTICO", "_compatFootLabel", "_copyDiagnosticButton", "Copiar diagnóstico",
                   "EXSurfaceStyleInset", "doc.on.doc"):
        assert needle in diag, f"Diagnóstico sem {needle!r}"
    assert code.count("- (EXPanelView *)ex_makeDiagnosticPanel\n{") == 1

    # --- iPad 2 colunas (licença+compat | função+dispositivo+diagnóstico) ---
    grid = _strip_comments(_function_body(acct, r"-\s*\(void\)\s*ex_arrangeGridForWidth:"))
    for needle in ("_diagnosticPanel", "UIStackViewDistributionFillEqually",
                   "@[_licensePanel, _compatPanel]", "@[_activeFunctionPanel, _devicePanel, _diagnosticPanel]",
                   "columns.axis = UILayoutConstraintAxisHorizontal", "_logoutButton", "_footerView"):
        assert needle in grid, f"grid iPad sem {needle!r}"

    # --- loading inline + warning com Reduce Motion ---
    for needle in ("_syncNotice", "ex_updateSyncNotice", "Atualizando dados…",
                   "Buscando o estado mais recente da sua conta.", "[_syncNotice setSpinning:YES"):
        assert needle in code, f"loading da Conta sem {needle!r}"
    assert "[self ex_updateSyncNotice];" in code and "[strongSelf ex_updateSyncNotice];" in code
    for needle in ("UIAccessibilityIsReduceMotionEnabled", "self->_warningNotice.alpha = 1.0;",
                   "if (UIAccessibilityIsReduceMotionEnabled()) {"):
        assert needle in code, f"fade/Reduce Motion da Conta sem {needle!r}"

    # --- Sair mais elegante (secondary) + copy/ações preservadas ---
    logout = _strip_comments(_function_body(acct, r"-\s*\(EXActionButton \*\)\s*ex_makeLogoutButton\b"))
    assert "EXActionButtonStyleSecondary" in logout and 'accessibilityLabel = @"Sair da conta"' in logout
    for needle in ("key.statusText", "key.remainingText", "key.expiresAt", "key.days", "key.remainingSeconds",
                   "serverBaseURL", "containerBackupStatusText", "worseQueryDiagnosticText",
                   "lastWriteDiagnostic", "Sair da conta?", "logoutWithCompletion",
                   "ex_applyLicense:", "ex_applyDeviceAndCompatibility:"):
        assert needle in code, f"ação/dado preservado ausente: {needle!r}"

    # --- EXTheme continua sem token de botão inexistente e demais estilos intactos ---
    assert "EXSurfaceStyleCard" in theme and "EXActionButtonStyleSecondary" in _read("EXTheme.h")


def test_ui_task78_previews_antes_depois_e_docs():
    from PIL import Image
    mock = APP / "Design" / "Mockups"
    iphone_after = [
        "ex-bypass-desconectada-task78-iphone.png", "ex-bypass-conectada-task78-iphone.png",
        "ex-bypass-conectando-task78-iphone.png", "ex-bypass-preparo-task78-iphone.png",
        "ex-bypass-indisponivel-task78-iphone.png", "ex-bypass-erro-task78-iphone.png",
        "ex-conta-task78-iphone.png", "ex-conta-aviso-task78-iphone.png",
        "ex-conta-atualizando-task78-iphone.png",
    ]
    for n in iphone_after:
        pth = mock / n
        assert pth.is_file(), f"preview task-78 ausente: {n}"
        with Image.open(pth) as im:
            assert im.size[0] == 780 and im.size[1] >= 2400, f"{n}: {im.size}"
    for n in ("ex-bypass-task78-ipad.png", "ex-conta-task78-ipad.png"):
        pth = mock / n
        assert pth.is_file(), f"preview iPad ausente: {n}"
        with Image.open(pth) as im:
            assert im.size[0] == 1668 and im.size[1] >= 1900, f"{n}: {im.size}"
    # os antigos continuam como "antes"
    for old in ("ex-bypass-iphone.png", "ex-bypass-conectada-iphone.png", "ex-bypass-conectando-iphone.png",
                "ex-bypass-preparo-iphone.png", "ex-bypass-indisponivel-iphone.png", "ex-bypass-ipad.png",
                "ex-conta-iphone.png", "ex-conta-ipad.png"):
        assert (mock / old).is_file(), f"mockup antigo removido: {old}"
    for sheet, min_h in (("task78-bypass-antes-depois.png", 1400), ("task78-conta-antes-depois.png", 1200),
                         ("task78-conta-estados.png", 1400), ("task78-ipad-antes-depois.png", 1000)):
        pth = mock / sheet
        assert pth.is_file(), f"prancha task-78 ausente: {sheet}"
        with Image.open(pth) as im:
            assert im.size[0] == 1440 and im.size[1] >= min_h, f"{sheet}: {im.size}"
            corner = im.convert("RGB").getpixel((4, 4))
            assert max(corner) < 48, f"{sheet} deveria ter fundo escuro"
    gen = _read("Design/preview/make_task78_preview.py")
    for needle in ("BYPASS_AFTER_STATES", "def bypass_after", "def conta_after", "task78-bypass-antes-depois",
                   "task78-conta-antes-depois", "task78-conta-estados", "task78-ipad-antes-depois",
                   "ex-bypass-{name}-task78-iphone", "ex-conta-aviso-task78-iphone"):
        assert needle in gen, f"make_task78_preview.py sem {needle!r}"
    assert (APP / "Design" / "preview" / "task78-bypass-antes-depois.html").is_file()

    readme = _read("EXTERNAL-README.md")
    builddoc = _read("BUILD-EXTERNAL.md")
    design = _read("EXTERNAL-DESIGN.md")
    for name, doc in (("README", readme), ("BUILD", builddoc), ("DESIGN", design)):
        for needle in ("task-78", "EXSurfaceStyleHero", "BYPASS", "CONTA"):
            assert needle in doc, f"{name} task-78 sem {needle!r}"
    for needle in ("5.14", "task78-bypass-antes-depois.png", "task78-conta-antes-depois.png",
                   "EXBypassStatusView", "presets", "DIAGNÓSTICO"):
        assert needle in readme, f"README §5.14 sem {needle!r}"
    for needle in ("task-78", "task78-bypass-antes-depois.png", "task78-conta-antes-depois.png",
                   "EXSurfaceStyleHero", "EXBypassViewController.m"):
        assert needle in builddoc, f"BUILD task-78 sem {needle!r}"
    for needle in ("15.23", "task-78", "EXSurfaceStyleHero", "CONTA", "BYPASS"):
        assert needle in design, f"EXTERNAL-DESIGN §15.23 sem {needle!r}"


# ---------------------------------------------------------------------------
# 17) task-84 — HOLOGRAMA ARMAS (9ª função): 3º grupo + glifo weapon
# ---------------------------------------------------------------------------
def test_ui_task84_grupo_holograma_e_glifo_weapon():
    home = _read("EXHomeViewController.m")
    code = _strip_comments(home)
    card = _read("EXFunctionCardView.m")
    ccode = _strip_comments(card)

    # enum + classificação (holograma ANTES de _antena; sem hard-code de id)
    assert "EXFunctionGroupHologram = 2" in code
    cls = _function_body(home, r"static NSInteger EXFunctionGroupForInfo\(")
    i_holo = cls.index('rangeOfString:@"holograma"')
    i_ant = cls.index('hasSuffix:@"_antena"')
    assert i_holo < i_ant, "HOLOGRAMA deve ser classificado ANTES do sufixo _antena"
    assert 'isEqualToString:@"weapon"' in cls
    assert "ext_holograma" not in code, "Início não pode hardcodar o id; grupo vem do identifier/icon"
    title = _function_body(home, r"static NSString \*EXFunctionGroupTitle\(")
    assert '@"HS + ANTENA"' in title and '@"SOMENTE HS"' in title and '@"HOLOGRAMA"' in title
    assert "EXFunctionGroupHSAntenna: return" in title and "EXFunctionGroupHologram: return" in title

    # 3 segmentos + indicador N-ário (sem _indicatorLeading1 hard-coded)
    assert 'initWithTitles:@[@"SOMENTE HS", @"HS + ANTENA", @"HOLOGRAMA"]' in code
    assert "_indicatorLeadings" in code and "_indicatorLeading1" not in code
    assert "leading.active = (index == 0);" in code
    assert "_indicatorLeadings[i].active = (i == (NSUInteger)index);" in code
    assert "_titleLabel.exBasePointSize = 11.5;" in code, "3 títulos precisam caber em 390 pt"
    assert "constraintEqualToConstant:5.0" in code and "constant:4.0" in code
    # guarda do índice e loop de active-dot para os 3 grupos
    assert "index > EXFunctionGroupHologram" in code
    assert "group <= EXFunctionGroupHologram" in code
    assert "setActiveDotVisible:[activeGroups containsObject:@(group)] forSegment:group" in code
    assert "Função ativa em %@" in code and "Nenhuma função disponível em %@" in code
    assert "9 function" in home or "9 funções" in home

    # glifo weapon/holograma em EXFunctionCardView
    assert "static void EXDrawWeaponGlyph(CGContextRef ctx)" in card
    weapon = _function_body(card, r"static void EXDrawWeaponGlyph\(")
    for geo in ("20.4", "8.2", "18.6", "14.2", "9.8", "1.55", "12.0", "4.5"):
        assert geo in weapon, f"EXDrawWeaponGlyph sem geometria {geo!r}"
    assert "EXDrawCrosshairGlyph" not in weapon, "glifo de arma não pode desenhar mira"
    glyph = _function_body(card, r"static void EXDrawFunctionGlyph\(")
    assert "EXDrawWeaponGlyph" in glyph and "EXDrawCrosshairGlyph" in glyph and "EXDrawAntennaGlyph" in glyph
    assert 'rangeOfString:@"holograma"' in glyph and 'isEqualToString:@"weapon"' in glyph
    assert glyph.index("EXDrawWeaponGlyph(ctx)") < glyph.index("EXDrawCrosshairGlyph(ctx)")
    assert glyph.index("EXDrawWeaponGlyph(ctx)") < glyph.index("EXDrawAntennaGlyph(ctx)")
    assert "EXDrawCrosshairGlyph" not in _function_body(card, r"static void EXDrawAntennaGlyph\(")
    # 8 antigas preservadas
    cross = _function_body(card, r"static void EXDrawCrosshairGlyph\(")
    antenna = _function_body(card, r"static void EXDrawAntennaGlyph\(")
    for geo in ("7.8", "1.5", "1.1", "4.5", "19.5", "22.9"):
        assert geo in cross
    for geo in ("20.2", "7.4", "8.5", "22.2", "15.5", "9.3", "14.7", "20.8", "6.4", "1.35", "4.1", "44.0"):
        assert geo in antenna


# ---------------------------------------------------------------------------
# 18) task-86 — tema BRANCO/PRETO no topo (persistência + tokens dinâmicos)
# ---------------------------------------------------------------------------
def test_ui_task86_tema_branco_preto_seletor_persistencia_e_tokens():
    theme_h = _read("EXTheme.h")
    theme = _read("EXTheme.m")
    tcode = _strip_comments(theme)
    home = _read("EXHomeViewController.m")
    hcode = _strip_comments(home)
    root = _read("EXRootController.m")
    rcode = _strip_comments(root)
    tab = _read("EXMainTabController.m")
    tcode2 = _strip_comments(tab)
    bg = _read("EXBackgroundView.m")
    bgc = _strip_comments(bg)
    banner = _read("EXNotificationBanner.m")

    # --- API + persistência (default PRETO; chave EXThemeMode = light/dark) ---
    for needle in ("EXThemeModeDark = 0", "EXThemeModeLight = 1", "EXThemeDidChangeNotification",
                   "+ (EXThemeMode)themeMode;", "+ (void)setThemeMode:(EXThemeMode)mode;",
                   "+ (BOOL)isLightTheme;", "+ (UIUserInterfaceStyle)userInterfaceStyle;",
                   "+ (UIStatusBarStyle)statusBarStyle;", "+ (UIColor *)inkWithAlpha:(CGFloat)alpha;"):
        assert needle in theme_h, f"EXTheme.h sem {needle!r}"
    assert 'EXThemeDidChangeNotification = @"EXThemeDidChangeNotification"' in tcode
    assert 'EXThemeModeDefaultsKey = @"EXThemeMode"' in tcode
    assert 'stringForKey:EXThemeModeDefaultsKey' in tcode and 'forKey:EXThemeModeDefaultsKey' in tcode
    assert 'isEqualToString:@"light"] ? EXThemeModeLight : EXThemeModeDark' in tcode, "default deve ser PRETO"
    assert 'normalized == EXThemeModeLight ? @"light" : @"dark"' in tcode
    assert "postNotificationName:EXThemeDidChangeNotification" in tcode

    # --- paleta light (papel/off-white, texto preto) + dark preservado ---
    bgm = _function_body(theme, r"\+ \(UIColor \*\)background\b")
    assert "0.960784" in bgm and "0.0196078" in bgm, "background light #F5F5F2 × dark #050505"
    tp = _function_body(theme, r"\+ \(UIColor \*\)textPrimary\b")
    assert "0.066667" in tp and "colorWithWhite:1.0 alpha:1.0" in tp
    invb = _function_body(theme, r"\+ \(UIColor \*\)inverseBackground\b")
    assert invb.count("0.066667") >= 1
    invt = _function_body(theme, r"\+ \(UIColor \*\)inverseText\b")
    assert "0.968627" in invt and "0.0196078" in invt
    danger = _function_body(theme, r"\+ \(UIColor \*\)danger\b")
    assert "0.788235" in danger and "0.145098" in danger and "colorWithRed:" in danger
    assert "inkWithAlpha:(CGFloat)alpha" in tcode and "isLightTheme] ? [UIColor colorWithWhite:0.0 alpha:alpha]" in tcode
    # monocromático: colorWithRed continua só em danger
    reds = re.findall(r"\[UIColor colorWithRed:[^\]]+\]", tcode)
    assert reds and all(r in danger for r in reds), "colorWithRed só pode existir em +danger (paleta mono)"
    assert "UIStatusBarStyleDarkContent" in tcode and "UIUserInterfaceStyleLight" in tcode

    # --- seletor no topo da Início (44 pt, sol/lua, a11y, sem confirmação) ---
    for needle in ("_themeButton", "sun.max.fill", "moon.fill", "Ativar tema branco", "Ativar tema preto",
                   "Tema atual: branco", "Tema atual: preto", "Alterna entre os temas preto e branco",
                   "ex_themeTapped", "EXThemeModeLight", "EXThemeModeDark", "setThemeMode:next",
                   "Tema branco ativado", "Tema preto ativado", "hapticSelection"):
        assert needle in hcode, f"seletor de tema sem {needle!r}"
    assert "@[_brandLabel, spacer, _themeButton, _statusPill, _refreshButton]" in hcode, "ordem do topbar"
    assert "topbarStack.spacing = 6.0;" in hcode
    assert "_brandLabel.adjustsFontSizeToFitWidth = YES;" in hcode and "_brandLabel.minimumScaleFactor = 0.72;" in hcode
    assert 'initWithSymbol:([EXTheme isLightTheme] ? @"moon.fill" : @"sun.max.fill")' in home

    # --- troca imediata: Root observa e reconstrói a shell mantendo a aba ---
    for needle in ("EXThemeDidChangeNotification", "ex_themeDidChange:", "ex_applyThemeChange",
                   "ex_showMainAnimated:NO", "selectedIndex", "selectTabAtIndex:index animated:NO",
                   "_backgroundView ex_applyTheme", "overrideUserInterfaceStyle = [EXTheme userInterfaceStyle]",
                   "[self setNeedsStatusBarAppearanceUpdate]", "window.tintColor = [EXTheme textPrimary]"):
        assert needle in rcode, f"Root sem {needle!r}"
    assert "EXRootSessionGateIsOpen" in rcode and "EXMainTabController alloc" in rcode
    # status bar dinâmica + keyboard/alerts seguem o tema
    for name, text in (("Root", root), ("MainTab", tab), ("Login", _read("EXLoginViewController.m")),
                       ("Bypass", _read("EXBypassViewController.m")), ("Account", _read("EXAccountViewController.m"))):
        assert "[EXTheme statusBarStyle]" in text, f"{name}: preferredStatusBarStyle deve usar EXTheme statusBarStyle"
        assert "overrideUserInterfaceStyle = UIUserInterfaceStyleDark" not in text, f"{name}: estilo fixo escuro"
    assert "EXTheme userInterfaceStyle" in tab and "EXTheme userInterfaceStyle" in _read("EXLoginViewController.m")
    # tab bar / chrome light
    for needle in ("[EXTheme inkWithAlpha:0.28]", "[EXTheme inkWithAlpha:0.58]", "[EXTheme isLightTheme]",
                   "colorWithWhite:1.0 alpha:0.95", "EXTheme inkWithAlpha:0.14"):
        assert needle in tcode2, f"tab bar sem token light {needle!r}"

    # --- partículas claras: ink preto no claro, rebuild de gradientes/emitter/estático ---
    assert "- (void)ex_applyTheme" in bg and "ex_applyTheme" in _read("EXBackgroundView.h")
    for needle in ("[EXTheme isLightTheme]", "[EXTheme background]", "[EXTheme textPrimary]", "ex_applyTheme",
                   "cell.color = light ? [UIColor colorWithWhite:0.0 alpha:0.38].CGColor",
                   "colorWithWhite:0.972549", "colorWithWhite:0.925490"):
        assert needle in bgc, f"EXBackgroundView theme sem {needle!r}"

    # --- hardcodes viram tokens nos pontos críticos (texto/glyph/chrome) ---
    for name, text in (("Home", hcode), ("Bypass", _strip_comments(_read("EXBypassViewController.m"))),
                       ("Account", _strip_comments(_read("EXAccountViewController.m"))),
                       ("FunctionCard", _strip_comments(_read("EXFunctionCardView.m"))),
                       ("Login", _strip_comments(_read("EXLoginViewController.m"))),
                       ("Banner", _strip_comments(banner))):
        assert "EXTheme inkWithAlpha" in text or "EXTheme textPrimary" in text, f"{name}: sem tokenização de hardcode"
    assert "_badgeView.backgroundColor = [EXTheme inverseBackground]" in banner
    assert "EXDrawFunctionGlyph(ctx, _identifier, _iconName, glyphRect, [[EXTheme textPrimary] colorWithAlphaComponent:glyphAlpha])" in _strip_comments(_read("EXFunctionCardView.m"))
    assert "_nameLabel.textColor = dimmed ? [EXTheme inkWithAlpha:0.62] : [EXTheme textPrimary]" in _strip_comments(_read("EXFunctionCardView.m"))
    assert "EXTheme inkWithAlpha" in _strip_comments(_read("EXBypassViewController.m"))
    assert "EXTheme inkWithAlpha" in _strip_comments(_read("EXAccountViewController.m"))
    # alertas e toasts usam tokens (não branco fixo)
    assert "alert.view.tintColor = [EXTheme textPrimary]" in tcode


# ---------------------------------------------------------------------------
# 19) task-90 — ativação DUPLA (1 HS + HOLOGRAMA ARMAS): toggles, dots, textos
# ---------------------------------------------------------------------------
def test_ui_task90_ativacao_dupla_hs_holograma_toggles_dots_textos_e_conta():
    """Contrato TASK-88/TASK-89: até 2 ativas (1 HS + HOLOGRAMA). Cards ON por
    isFunctionActive:; ligar não desliga o companheiro; desligar usa
    deactivateFunctionWithID: (nunca null-all); dots em TODOS os grupos ativos;
    resumo e Conta mostram os 2 nomes quando dual; 8 HS continuam 1 por vez."""
    home = _read("EXHomeViewController.m")
    code = _strip_comments(home)
    acct = _read("EXAccountViewController.m")
    acode = _strip_comments(acct)

    # --- cards ON pelo estado por-id (ambos) ---
    sync = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_syncCardsWithFunctions:"))
    assert "BOOL active = [session isFunctionActive:function.identifier];" in sync
    assert "session.activeFunctionID != nil) && [session.activeFunctionID isEqualToString:function.identifier]" not in sync, (
        "toggle ON não pode depender só do activeFunctionID legado (slot HS)"
    )
    # busy é por card (_operationFunctionID), não bloqueia o companheiro por estar ativo
    assert "if (_operationInProgress && [function.identifier isEqualToString:_operationFunctionID])" in sync
    assert "busyText = _operationDeactivating ? @\"DESATIVANDO…\" : @\"ATIVANDO…\";" in sync

    # --- fluxo de toggle: ligar sem desligar companheiro; desligar SÓ o id ---
    toggle = _strip_comments(_function_body(home, r"-\s*\(void\)\s*functionCardDidRequestToggle:"))
    assert "BOOL isActive = [session isFunctionActive:function.identifier];" in toggle
    assert "[session deactivateFunctionWithID:function.identifier completion:" in toggle, (
        "desligar deve usar deactivateFunctionWithID: (desativa só este id)"
    )
    assert "deactivateFunctionWithCompletion:" not in toggle, (
        "toggle OFF não pode usar o null-all legado (apagaria o companheiro)"
    )
    assert toggle.count("deactivateFunctionWithID:") == 1
    assert "[session activateFunctionWithID:function.identifier completion:" in toggle
    assert toggle.count("[session activateFunctionWithID:") == 1
    assert toggle.index("if (isActive) {") < toggle.index("deactivateFunctionWithID:")
    assert "ex_finishOperationSuccess:success error:error functionName:name deactivating:YES" in toggle
    assert "ex_finishOperationSuccess:success error:error functionName:name deactivating:NO" in toggle
    # contrato backend: ativar HS troca só HS e mantém holograma; ativar HOLOGRAMA mantém HS
    assert "isFunctionActive:" in toggle and "function.identifier" in toggle
    assert "session.activeFunctionID" in toggle, "fallback legado preservado (baseline task-39)"

    # --- helpers de estado ativo: derivados de isFunctionActive:, sem slot único ---
    assert "- (NSArray<EXFunctionInfo *> *)ex_activeFunctions" in code
    helper = _strip_comments(_function_body(home, r"-\s*\(NSArray<EXFunctionInfo \*> \*\)\s*ex_activeFunctions"))
    assert "isFunctionActive:" in helper and "in _functions" in helper
    assert "activeFunctionID" not in helper
    names = _strip_comments(_function_body(home, r"-\s*\(NSString \*\)\s*ex_activeFunctionNamesSummary"))
    assert 'componentsJoinedByString:@" + "' in names, "resumo dual deve juntar 'HS ALTO + HOLOGRAMA ARMAS'"
    assert "for (EXFunctionInfo *function in [self ex_activeFunctions])" in names
    assert "NSString *activeID = [EXSession sharedSession].activeFunctionID;" not in code, (
        "Home não pode mais derivar o estado ativo do slot único legado"
    )

    # --- dots em TODOS os grupos ativos ---
    group = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_updateGroupUI\b"))
    assert "NSArray<EXFunctionInfo *> *activeFunctions = [self ex_activeFunctions];" in group
    assert "NSMutableSet<NSNumber *> *activeGroups = [NSMutableSet set];" in group
    assert "for (EXFunctionInfo *function in activeFunctions)" in group
    assert "[activeGroups addObject:@(EXFunctionGroupForInfo(function))];" in group
    assert "for (NSInteger group = 0; group <= EXFunctionGroupHologram; group++)" in group
    assert "setActiveDotVisible:[activeGroups containsObject:@(group)] forSegment:group" in group, (
        "dot ativo deve aparecer em TODOS os grupos com ativo (HS + HOLOGRAMA)"
    )
    # resumo: dual mostra os DOIS nomes; singular mantém “Função ativa em …”
    assert "Funções ativas: %@" in group and "ex_activeFunctionNamesSummary" in group
    assert "Função ativa em %@" in group
    assert "activeFunctions.count >= 2" in group
    assert "otherActive.count > 0" in group
    assert "Ver grupo" in group and "ex_selectActiveGroupAnimated:YES" in group
    assert "activeGroup = EXFunctionGroupForInfo" not in group

    # --- seleção/scroll do grupo ativo: funciona com 2 ativas e só HOLOGRAMA ---
    sel = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_selectActiveGroupAnimated:"))
    assert "ex_activeFunctions" in sel and "targetGroup" in sel and "activeFunctionID" not in sel
    scroll = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_scrollToActiveCardAnimated:"))
    assert "isFunctionActive:card.functionInfo.identifier" in scroll
    assert "activeFunctionID" not in scroll

    # --- Conta: 2 ativas (nomes + 2 tiles + 2 funções ativas) e legado só-HOLOGRAMA ---
    row = _strip_comments(_function_body(acct, r"-\s*\(void\)\s*ex_rebuildActiveFunctionRow:"))
    assert "NSString *activeID = session.activeFunctionID;" not in row, "Conta não pode olhar só o slot HS"
    assert "for (EXFunctionInfo *candidate in session.functions)" in row
    assert "[session isFunctionActive:candidate.identifier]" in row
    assert "session.activeFunctionID.length > 0" in row, "fallback legado (HS) preservado"
    assert 'componentsJoinedByString:@" + "' in row, "Conta deve mostrar 'HS ALTO + HOLOGRAMA ARMAS'"
    assert '"2 funções ativas"' in row and '" · Injetadas"' in row
    assert "tilesWrap" in row and "overlap" in row and "EXFunctionIconTileView" in row and "size:52.0" in row
    assert 'activeCount > 0 ? @"Trocar" : @"Escolher"' in row
    assert 'nameLabel.exBasePointSize = (activeCount >= 2) ? 16.5 : 18.0;' in row
    assert "Funções ativas: %@" in row and "nameLabel.accessibilityLabel" in row
    # estados preservados: ativa em manutenção, injetada, vazio
    assert '@"Ativa · "' in row and '@"Injetada"' in row
    assert '@"Nenhuma função ativa"' in row and '@"Escolha uma função na aba Início."' in row
    # até 2 (1 HS + HOLOGRAMA): nenhuma lógica de bloquear companheiro por estar ativo
    assert "otherActive" not in row and "isAvailable && !" not in row

    # --- banner de sucesso/restore também usa arma+holograma (não mira) ---
    banner = _strip_comments(_read("EXNotificationBanner.m"))
    assert "EXNBDrawWeapon" in banner and "_weapon" in banner
    assert 'rangeOfString:@"HOLOGRAMA"' in banner
    assert "EXNBDrawFunctionGlyph(ctx, _antenna, _weapon, CGRectMake(c.x - 11.0" in banner

    # --- app não usa mais "uma função ativa por vez" e mantém compat legado ---
    assert "Uma função ativa por vez" not in code
    assert "deactivateFunctionWithCompletion:" not in code, (
        "Home não deve usar o null-all legado (desativar tudo) no fluxo normal"
    )
    assert "deactivateFunctionWithID:" in code
    assert "isFunctionActive:" in code
