"""task-75 (1.2.6/build 21): camadas extras de anticrack na IPA + atestação
`app_integrity` ao servidor (task-76).

Cobertura estática:
1. anti-injeção por imagens carregadas (`_dyld_image_count`/`_dyld_get_image_name`):
   HARD = Frida/cycript (bloqueia); SOFT = Substrate/libsubstitute/libhooker/
   ElleKit/tweak inject (só `soft_signals`/`injected_images`; TrollStore/JB
   legítimo não pode ser bloqueado) — sem flagar app/sistema/TrollStore;
2. identidade: allowlist de bundles (MHA, appid-sagittarius, standard),
   executable, versão/build esperados; application-identifier/signing id vs
   bundle é SINAL SOFT (`identity_ok`) — não bloqueia re-sign legítimo;
3. atestação `app_integrity` (schema 1) no login (body) + header
   `X-EX-INTEGRITY` (base64) em todas as requests; canonical/HMAC inalterados;
4. `integrity_failed` → erro genérico não-fatal; `rate_limited` (429) não é
   fatal (não limpa Keychain/sessão); reporte best-effort (1×/10min) ao
   endpoint público `/api/external/integrity` sem key/token;
5. Keychain: avaliação de `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`
   documentada (não usada para não quebrar auto-login/background) — mantém
   AfterFirstUnlockThisDeviceOnly + Synchronizable NO + DataProtection.
"""
from __future__ import annotations

import plistlib
import re
from pathlib import Path

APP = Path(__file__).resolve().parents[1]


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


def _decoded_markers_for(function_name: str) -> list[str]:
    """Reconstrói os marcadores split-string do EXSecurityGuard.m (sem executar)."""
    body = _function_body(
        _read("EXSecurityGuard.m"),
        rf"\+ \(NSArray<NSString \*> \*\){function_name}\s*\n\{{",
    )
    return [a + b for a, b in re.findall(r'\[@"([^"]+)" stringByAppendingString:@"([^"]+)"\]', body)]


def _decoded_markers() -> list[str]:
    return _decoded_markers_for("hardInjectedImageMarkers") + _decoded_markers_for("softTweakImageMarkers")


def test_guard_anti_injecao_dyld_imagens_e_sem_falso_positivo_de_path():
    guard = _read("EXSecurityGuard.m")
    hdr = _read("EXSecurityGuard.h")
    assert "#import <mach-o/dyld.h>" in guard
    assert "_dyld_image_count" in guard and "_dyld_get_image_name" in guard, (
        "anti-injeção deve enumerar as imagens carregadas via dyld"
    )
    assert "EXSecurityHardInjectedImages" in guard and "EXSecurityThreatInjectedLibrary" in guard
    assert "isSuspiciousInjectedImagePath:" in hdr and "isSuspiciousInjectedImagePath:" in guard
    assert "isHardInjectedImagePath:" in hdr + guard and "isSoftTweakImagePath:" in hdr + guard
    markers = _decoded_markers()
    joined = "|".join(markers)
    for expected in ("frida", "cycript", "substrate", "libsubstitute", "libhooker", "ellekit", "tweakinject"):
        assert expected in joined, f"marcador de instrumentação ausente: {expected}"
    # Marcadores NÃO podem ser nomes genéricos de app/sistema/TrollStore.
    for forbidden in ("trollstore", "system/library", "externalios", "mobilehousearrest", "uikit", "foundation"):
        assert forbidden not in joined.lower(), f"marcador genérico causaria falso positivo: {forbidden}"
    # Só o match por marcador; caminho de app/sistema/TrollStore não é flagado por prefixo.
    # HARD = Frida/cycript; SOFT = substrate/libsubstitute/libhooker/ellekit/tweak inject.
    hard = _decoded_markers_for("hardInjectedImageMarkers")
    soft = _decoded_markers_for("softTweakImageMarkers")
    assert any("frida" in m or "fridagadget" in m for m in hard) and "cycript" in hard and "cynject" in hard
    assert "substrate" in soft and "libsubstitute" in soft and "libhooker" in soft
    assert "ellekit" in soft and "tweakinject" in soft and "tweak_inject" in soft
    assert not any(("substrate" in m or "ellekit" in m or "hooker" in m) for m in hard), (
        "libs de ambiente tweak/JB não podem ser marcadores HARD"
    )
    assert not any(("frida" in m or "cycript" in m) for m in soft)
    helper = _function_body(guard, r"static BOOL EXSecurityImagePathMatches\(")
    assert "rangeOfString:marker" in helper and "executablePath" in helper
    assert "TrollStore" not in helper and "/System/Library" not in helper
    suspicious = _function_body(guard, r"\+ \(BOOL\)isSuspiciousInjectedImagePath:\(NSString \*\)imagePath")
    assert "isHardInjectedImagePath" in suspicious and "isSoftTweakImagePath" in suspicious
    # _detectThreat só usa imagens HARD; as soft vão para o attestation.
    detect = _function_body(guard, r"- \(EXSecurityThreat\)_detectThreat")
    assert "EXSecurityHardInjectedImages()" in detect and "EXSecuritySoftInjectedImageNames()" not in detect
    att = _function_body(guard, r"- \(NSDictionary<NSString \*, id> \*\)attestationDictionary")
    assert '@"soft_signals":' in att and '@"injected_images":' in att
    for signal in ('@"identity_mismatch"', '@"tweak_image"', '@"hard_image"'):
        assert signal in att, f"soft_signals sem {signal}"
    assert "27042" in guard and "27043" in guard and "27044" in guard
    assert "DYLD_INSERT_LIBRARIES" in guard and "FRIDA_GADGET" in guard
    assert '[key hasPrefix:@"DYLD_"]' in guard and '[key hasPrefix:@"FRIDA_"]' in guard, (
        "getenv/DYLD_* devem ser verificados além de DYLD_INSERT_LIBRARIES"
    )
    assert "/usr/lib/libcycript.dylib" in guard and "/var/jb" in guard
    # Libs soft (ElleKit/TweakInject) NÃO entram como path hard novo.
    assert "/usr/lib/libellekit.dylib" not in guard and "/Library/TweakInject" not in guard
    assert "/var/jb/usr/lib/libellekit.dylib" not in guard
    for old in ("P_TRACED", "PT_DENY_ATTACH", "EXTERNAL_SIMULATOR", "Frida"):
        assert old in guard + hdr, f"checagem base sumiu: {old}"


def test_guard_identidade_allowlist_build_e_signature_soft():
    guard = _read("EXSecurityGuard.m")
    hdr = _read("EXSecurityGuard.h")
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    api = _read("EXAPIClient.m")
    # allowlist exata
    allow = guard[guard.index("allowedBundleIdentifiers"):guard.index("expectedAppVersion")]
    for bundle in (
        "com.apple.mobile.MobileHouseArrest",
        "sagittarius3983.giraffe7620",
        "com.proxyremote.externalios",
    ):
        assert f'@"{bundle}"' in allow, f"bundle fora da allowlist: {bundle}"
    # versão/build esperados batem com Info.plist e EXAPIBuild
    assert 'EXSecurityExpectedAppVersion = @"1.2.6"' in guard
    assert 'EXSecurityExpectedAppBuild = @"21"' in guard
    assert info["CFBundleShortVersionString"] == "1.2.6" and info["CFBundleVersion"] == "21"
    assert 'EXAPIBuild = @"21"' in api
    assert 'EXSecurityExpectedExecutable = @"ExternalIOS"' in guard
    # identidade via SecTask + Info
    assert "SecTaskCreateFromSelf" in guard and "SecTaskCopyValueForEntitlement" in guard
    assert "SecTaskCopySigningIdentifier" in guard
    assert 'CFSTR("application-identifier")' in guard
    assert "signingIdentityCoherent" in guard and "identity_ok" in guard
    # bundle/executable e build/versão são HARD
    detect = _function_body(guard, r"- \(EXSecurityThreat\)_detectThreat")
    assert "EXSecurityBundleIdentityValid()" in detect and "EXSecurityThreatBundleMismatch" in detect
    assert "EXSecurityBuildIdentityValid()" in detect and "EXSecurityThreatBuildMismatch" in detect
    # assinatura é SOFT: _detectThreat não retorna Signature; identity_ok no attestation.
    assert "EXSecurityThreatSignature" not in detect, (
        "identidade de assinatura deve ser sinal soft (identity_ok), não bloquear re-sign legítimo"
    )
    assert "hard" not in guard[guard.index("Signing identity"):guard.index("return EXSecurityThreatNone")].lower()
    att = _function_body(guard, r"- \(NSDictionary<NSString \*, id> \*\)attestationDictionary")
    for key in ("schema", "guard", "threat", "build", "version", "bundle", "signing_id",
                "application_identifier", "identity_ok", "ts"):
        assert f'@"{key}"' in att, f"attestation sem {key}"
    assert '@"schema": @1' in att
    assert '@"guard": compromised ? @"compromised" : @"ok"' in att
    # SecStaticCodeCheckValidity/CDHash: avaliado e NÃO usado como gate.
    assert "SecStaticCodeCheckValidity" not in _strip_comments(guard), (
        "SecStaticCodeCheckValidity não deve ser gate (ad-hoc/TrollStore/re-sign)"
    )
    assert "SecStaticCodeCheckValidity" in guard + hdr  # decisão documentada no comentário


def test_attestation_app_integrity_login_e_header_sem_mudar_canonical():
    api = _read("EXAPIClient.m")
    hdr = _read("EXAPIClient.h")
    # app_integrity no body do login
    assert 'body[@"app_integrity"] = [self appIntegrityPayload];' in api
    # header em _plainRequestForPath (vale p/ login + todas as assinadas)
    plain = _function_body(api, r"- \(NSMutableURLRequest \*\)_plainRequestForPath:")
    assert "appIntegrityHeaderValue" in plain and '@"X-EX-INTEGRITY"' in plain
    assert "setValue:integrityHeader forHTTPHeaderField:@\"X-EX-INTEGRITY\"" in plain
    payload_fn = _function_body(api, r"- \(NSDictionary<NSString \*, id> \*\)appIntegrityPayload\s*\n\{")
    for key in ("device_id", "os", "os_build", "model", "machine", "route"):
        assert f'payload[@"{key}"]' in payload_fn, f"app_integrity sem {key}"
    assert "attestationDictionary" in payload_fn
    header_fn = _function_body(api, r"- \(NSString \*\)appIntegrityHeaderValue\s*\n\{")
    assert "NSJSONSerialization" in header_fn and "EXBase64Encode" in header_fn
    # Canonical/HMAC inalterados (header não entra no canonical).
    signed = _function_body(api, r"- \(nullable NSMutableURLRequest \*\)_signedRequestForMethod:")
    assert '"EXR2|REQ|%@|%@|%lld|%@|%@"' in signed
    assert "X-EX-INTEGRITY" not in signed, "header de integridade não pode entrar no canonical/HMAC"
    assert 'setValue:EXAPIBuild forHTTPHeaderField:@"X-EX-BUILD"' in signed
    # login body: app_integrity é top-level e o device.app_build continua EXAPIBuild.
    login = _function_body(api, r"- \(nullable NSURLSessionDataTask \*\)loginWithKey:")
    assert 'deviceCopy[@"app_build"] = EXAPIBuild;' in login
    assert 'body[@"app_integrity"]' in login
    assert "client_pub" in login and "client_nonce" in login


def test_integrity_failed_e_rate_limit_nao_fatal_e_reporte_best_effort():
    api = _read("EXAPIClient.m")
    hdr = _read("EXAPIClient.h")
    models = _read("EXModels.m")
    session = _read("EXSession.m")
    # erro genérico (sem motivo/detalhe) para integrity_failed
    assert 'isEqualToString:@"integrity_failed"' in api
    assert "EXErrorCodeSecurityBlocked" in api
    assert "o ambiente deste aparelho não foi aceito pelo servidor" in api
    assert "EXErrorCodeSecurityBlocked" not in models[models.index("EXErrorIsCredentialFatal"):models.index("#pragma mark - SHA-1")], (
        "SecurityBlocked não deve ser fatal (não limpar Keychain/sessão)"
    )
    assert "EXErrorCodeRateLimited" not in models[models.index("EXErrorIsCredentialFatal"):models.index("#pragma mark - SHA-1")]
    # report endpoint público, sem Authorization/key, throttle 600 s
    assert "- (void)reportIntegrityIfNeeded;" in hdr
    report = _function_body(api, r"- \(void\)reportIntegrityIfNeeded")
    assert '"/api/external/integrity"' in report
    assert "app_integrity" in report and '"v": @2' in report
    assert "Authorization" not in report and "Bearer" not in report and "sessionToken" not in report, (
        "reporte de compromise é público: sem key/token"
    )
    assert "600.0" in report and "everReported" in report
    # chamado quando o guard bloqueia (login, signed e gates do EXSession)
    assert "reportIntegrityIfNeeded" in session
    assert session.count("reportIntegrityIfNeeded") >= 1
    assert api.count("[self reportIntegrityIfNeeded]") >= 2
    # 429 existing → RateLimited; login/session state logic keeps key (EXModels).
    assert 'isEqualToString:@"rate_limited"' in api
    assert "EXErrorCodeRateLimited" in api
    # Nenhum segredo logado / token em URL.
    assert "NSLog" not in api and "wq_log" not in api


def test_keychain_hardening_avaliado_sem_regressao_de_auto_login():
    kc = _read("EXKeychain.m")
    assert "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly" in kc
    assert "kSecAttrSynchronizable" in kc and "@NO" in kc
    assert "kSecUseDataProtectionKeychain" in kc
    # WhenUnlockedThisDeviceOnly foi avaliado e rejeitado (quebra background/auto-login);
    # não pode ter sido trocado silenciosamente.
    assert "kSecAttrAccessibleWhenUnlockedThisDeviceOnly" not in kc
    contract = _read("EXTERNAL-SECURITY-CONTRACT.md")
    assert "WhenUnlockedThisDeviceOnly" in contract, "avaliação do Keychain deve estar documentada"
    assert "AfterFirstUnlockThisDeviceOnly" in contract


def test_docs_verify_task75():
    readme = _read("EXTERNAL-README.md")
    build = _read("BUILD-EXTERNAL.md")
    contract = _read("EXTERNAL-SECURITY-CONTRACT.md")
    ver = _read("scripts/verify_external_ios.py")
    for needle in ("task-75", "app_integrity", "X-EX-INTEGRITY", "_dyld_image_count",
                   "identity_ok", "/api/external/integrity", "task-76"):
        assert needle in readme, f"README sem {needle!r}"
        assert needle in build, f"BUILD sem {needle!r}"
        assert needle in contract, f"contract sem {needle!r}"
    for needle in ("soft_signals", "injected_images", "isHardInjectedImagePath", "softTweakImageMarkers"):
        assert needle in readme, f"README sem {needle!r}"
        assert needle in build, f"BUILD sem {needle!r}"
        assert needle in contract, f"contract sem {needle!r}"
    assert "def check_anticrack_task75" in ver and "check_anticrack_task75(root, report)" in ver
    for needle in ("app_integrity", "X-EX-INTEGRITY", "allowedBundleIdentifiers", "identity_ok",
                   "isSuspiciousInjectedImagePath", "_dyld_image_count", "integrity_failed",
                   "SecStaticCodeCheckValidity"):
        assert needle in ver, f"verify sem {needle!r}"
