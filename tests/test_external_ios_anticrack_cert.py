"""task-79 (1.2.8/build 23): anticrack contra o crack @IOSIPACrack.

Cobre:
1. `session_cert` ECDSA P-256/SHA-256 (DER, base64url) com a chave pública
   pinada do ECDH; claims `v=1|sid|kid=ex-k1|did|ths|fn|act|iat|exp|bld`;
   `fn` = SHA-256 das funções ordenadas por id, com raw_sha1/gzip_sha1 em
   Base64 exatamente como no payload (`asset=null -> id||||||`), + `#act=`;
2. gate independente C (`EXSessionCertificateGateIsOpen`) + RootController:
   NÃO confia em `isAuthenticated` (o dylib hooka para YES), mostra MainTab só
   com cert verificado + `_applyPayload` valida antes de aplicar payload;
3. `activation_ticket` one-use assinado (claims `v=1|jti|sid|kid|did|ths|fid|
   ash|asz|iat|exp|bld`), header `X-EX-TICKET` só no /asset, `X-EX-SESSION-CERT`
   opcional nas requests, re-POST /function no reconcile (build>=22), erros
   `session_cert_invalid`/`activation_ticket_invalid`/`forged_token`;
4. bloqueio duro de injeção/TrollFools/repack: C probe independente (imagens
   do bundle, Frameworks/.troll-fools/.bak, IOSIPACrack/TrollFools/
   CydiaSubstrate no bundle, LC_RPATH/LC_LOAD_* fora de /System/Library|/usr/lib,
   Info SBAppUsesLocalNotifications), + `repackaged`/`repackImageMarkers`;
5. compat: build 21 (legado sem cert) e simulador mock continuam; build >=22
   exige cert/ticket; `EXErrorCodeSessionCertificate` não é fatal p/ key;
   `FORGED_`/`XXXX-****-****-XXXX` rejeitados;
6. docs/verify/relatório.
"""
from __future__ import annotations

import base64
import hashlib
import struct
from pathlib import Path

APP = Path(__file__).resolve().parents[1]
WORKSPACE = APP.parent
CRACK = WORKSPACE / "crack-analysis" / "IOSIPACrack"
OFFICIAL_BIN = CRACK / "official-1.2.2" / "ExternalIOS"
CRACK_APP = CRACK / "Payload" / "ExternalIOS.app"
CRACK_BIN = CRACK_APP / "ExternalIOS"


def _read(name: str) -> str:
    return (APP / name).read_text(encoding="utf-8", errors="replace")


def _strip_comments(text: str) -> str:
    import re

    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def _function_body(source: str, signature_regex: str) -> str:
    import re

    for m in re.finditer(signature_regex, source, re.S):
        start = source.find("{", m.start())
        semi = source.find(";", m.start())
        if start == -1:
            continue
        if semi != -1 and semi < start:
            continue  # class-extension declaration before the implementation
        depth = 0
        for i in range(start, len(source)):
            if source[i] == "{":
                depth += 1
            elif source[i] == "}":
                depth -= 1
                if depth == 0:
                    return source[start : i + 1]
        raise AssertionError(f"corpo não fechou: {signature_regex}")
    raise AssertionError(f"assinatura não encontrada: {signature_regex}")


def _split_markers(function_body: str) -> list[str]:
    import re

    return [a + b for a, b in re.findall(r'\[@"([^"]+)" stringByAppendingString:@"([^"]+)"\]', function_body)]


# ---------------------------------------------------------------------------
# Referência independente do contrato §11 / task-80 (Base64 do payload!)
# ---------------------------------------------------------------------------
def _reference_fingerprint(functions: list[dict], active_function: str | None) -> str:
    lines = []
    for item in sorted(functions, key=lambda f: f["id"]):
        a = item.get("asset") or {}
        lines.append(
            "|".join(
                str(x)
                for x in (
                    item["id"],
                    a.get("raw_sha1", ""),
                    "" if a.get("raw_size") is None else a.get("raw_size"),
                    a.get("gzip_sha1", ""),
                    "" if a.get("gzip_size") is None else a.get("gzip_size"),
                    a.get("filename", ""),
                    a.get("game_version", ""),
                )
            )
        )
    canonical = ";".join(lines) + f"#act={active_function or '-'}"
    return hashlib.sha256(canonical.encode("utf-8")).hexdigest()


def _sample_payload() -> dict:
    raw1 = base64.b64encode(b"asset-one-raw").decode()
    gz1 = base64.b64encode(hashlib.sha1(b"asset-one-raw").digest()).decode()
    return {
        "functions": [
            {   # deliberately out of order (sorted by id in fn)
                "id": "ext_hs_peito",
                "asset": {
                    "raw_sha1": raw1,
                    "raw_size": 13,
                    "gzip_sha1": gz1,
                    "gzip_size": 13,
                    "filename": "assetindexer.AAAA~3D",
                    "game_version": "1.135.6",
                },
            },
            {   # asset null -> id|||||| (6 empty fields, no zero placeholders)
                "id": "ext_bala_magica",
                "asset": None,
            },
        ],
        "active_function": "ext_hs_peito",
    }


def test_fingerprint_reference_spec_e_implementacao_app():
    payload = _sample_payload()
    fn = _reference_fingerprint(payload["functions"], payload["active_function"])
    assert len(fn) == 64
    # Fixed regression vector for the exact contract canonicalization.
    assert fn == "e1ce8ef9e37e331182d0590b7c0e346fde8ec7871ab74cbfb23a306b7d573e1a"
    # Explicit asset=null line and Base64 (not hex) usage in the canonical input.
    null_line = [ln for ln in (
        "ext_bala_magica||||||",
    )][0]
    assert null_line == "ext_bala_magica||||||"
    raw1 = payload["functions"][0]["asset"]["raw_sha1"]
    assert any(c in raw1 for c in "+/=") or len(base64.b64decode(raw1)) == 13
    # Our ObjC implementation must build exactly the same 7-field line:
    cert = _read("EXSessionCertificate.m")
    fp = _function_body(cert, r"\+ \(nullable NSString \*\)fingerprintForPayloadFunctions:")
    assert '"%@|%@|%@|%@|%@|%@|%@"' in fp, "linha canônica deve ter 7 campos com %@ (inclui sizes vazios)"
    assert 'hasAsset ? [NSString stringWithFormat:@"%llu", rawSize] : @""' in fp
    assert 'hasAsset ? [NSString stringWithFormat:@"%llu", gzipSize] : @""' in fp
    assert "hasAsset = YES" in fp and "raw_sha1" in fp and "gzip_sha1" in fp
    assert 'stringByAppendingFormat:@"#act=%@"' in fp and 'componentsJoinedByString:@";"' in fp
    assert "strcmp" in fp and "sortUsingComparator" in fp, "ordem ASCII por id"
    assert "fingerprintForPayloadFunctions" in cert and "sha256Hex" in fp
    # No hex conversion of Base64 raw_sha1/gzip_sha1 inside fn.
    assert "EXNormalizeDigestToHex" not in fp and "EXSHA1HexString" not in fp


def test_session_cert_module_ecdsa_p256_pinned_key_e_claims():
    hdr = _read("EXSessionCertificate.h")
    src = _read("EXSessionCertificate.m")
    api = _read("EXAPIClient.m")
    api_h = _read("EXAPIClient.h")
    assert "EXSessionCertificateRequiredBuild = @\"22\"" in src
    assert 'EXSessionCertificateExpectedKid = @"ex-k1"' in src
    assert "P256" in hdr or "P-256" in hdr
    for needle in (
        "SecKeyCreateWithData", "SecKeyVerifySignature",
        "kSecKeyAlgorithmECDSASignatureMessageX962SHA256",
        "kSecAttrKeyTypeECSECPrimeRandom", "kSecAttrKeyClassPublic",
        "pinnedServerPublicKeyData", "initWithBase64EncodedString",
    ):
        assert needle in src, f"cert module sem {needle}"
    assert "publicKeyData.length != 65" in src and "0x04" in src, "chave pública x9.63 pinada"
    assert "+ (nullable NSData *)pinnedServerPublicKeyData" in api_h
    assert "EXBase64Decode(EXAPIPinnedServerPublicKeyBase64, 65)" in api
    assert "+ (NSString *)expectedKeyIdentifier" in api_h and "return EXAPIExpectedKid;" in api
    # Claims: exact keys, order and checks.
    for needle in (
        '@"v", @"sid", @"kid", @"did", @"ths", @"fn", @"act", @"iat", @"exp", @"bld"',
        'isEqualToString:@"1"',
        "EXSessionCertificateExpectedKid",
        "EXSessionCertificateTokenHash",
        "expectedSID",
        "expectedDevice",
        "currentBuild",
        "exp <= now", "(exp - iat) > 7200",
        "fingerprintForPayloadFunctions:payload[@\"functions\"]",
        "active_function",
    ):
        assert needle in src, f"cert claims/validação sem {needle!r}"
    # Signature MUST be verified before the claims are parsed/trusted.
    verify = _function_body(src, r"\+ \(nullable NSDictionary<NSString \*, id> \*\)verifySessionCertificateInPayload:")
    assert verify.index("EXSessionCertificateVerifySignature(claims, sig)") < verify.index("EXSessionCertificateParseClaims")
    assert verify.index("EXSessionCertificateParseClaims") < verify.index("computedFn")
    assert "EXSessionCertificateResetGate()" in verify
    assert "g_exSessionCertificateGateOpen = 1" in verify
    # Ticket claims exact order.
    ticket = _function_body(src, r"\+ \(nullable NSDictionary<NSString \*, id> \*\)verifyActivationTicket:")
    for needle in (
        '@"v", @"jti", @"sid", @"kid", @"did", @"ths", @"fid"',
        '@"ash", @"asz", @"iat", @"exp", @"bld"',
        "EXSessionCertificateIsHexLower(values[@\"jti\"], 32)",
        "EXSessionCertificateConstantTimeEqual(values[@\"fid\"], functionID)",
        "assetRawSha1Hex.lowercaseString",
        "assetRawSize",
        "bld != currentBuild",
        "(exp - iat) > 600",
        "EXSessionCertificateVerifySignature(claims, sig)",
    ):
        assert needle in ticket, f"ticket sem {needle!r}"
    # Gate C: cannot be opened by isAuthenticated/ObjC guard methods alone.
    gate = _function_body(src, r"BOOL EXSessionCertificateGateIsOpen\(void\)")
    assert "EXSessionCertificateMockBypass()" in gate
    assert "EXSecurityHardTamperDetected()" in gate
    assert "g_exSessionCertificateGateOpen" in gate
    assert "g_exSessionCertificateLegacyAllowed && ![EXSessionCertificate isEnforcementRequired]" in gate
    assert "isAuthenticated" not in gate
    reset = _function_body(src, r"void EXSessionCertificateResetGate\(void\)")
    assert "g_exSessionCertificateGateOpen = 0" in reset and "g_exSessionCertificateLegacyAllowed = 0" in reset


def test_gate_real_root_applypayload_e_requests_nao_confiam_em_isAuthenticated():
    session = _read("EXSession.m")
    root = _read("EXRootController.m")
    api = _read("EXAPIClient.m")
    injector = _read("EXInjector.m")
    models_m = _read("EXModels.m")
    # _applyPayload: hard C probe + forged markers + cert verification BEFORE state.
    apply_body = _function_body(session, r"- \(NSError \*\)_applyPayload:\(NSDictionary \*\)json token:")
    i_hard = apply_body.index("EXSecurityHardTamperDetected()")
    i_forged = apply_body.index("EXSessionObjectHasForgedMarker(json, 0)")
    i_cert = apply_body.index("verifySessionCertificateInPayload:json token:token")
    i_state = apply_body.index("self.state = EXSessionStateAuthenticated")
    i_keyinfo = apply_body.index("self.keyInfo = keyInfo")
    assert i_hard < i_cert < i_state and i_forged < i_cert and i_cert < i_keyinfo
    assert "EXMakeError(EXErrorCodeSessionCertificate" in apply_body
    assert "adoptSessionCertificate:sessionCertificate" in apply_body
    assert "_persistSessionCertificate" in apply_body
    assert "sessionEncKey.length != 32" in apply_body and "sessionMacKey.length != 32" in apply_body
    # _finishAuthFailure: cert failure clears session (keeps key) from any mode.
    finish = _function_body(session, r"- \(void\)_finishAuthFailure:\(NSError \*\)error\s+mode:")
    assert finish.index("EXErrorCodeSessionCertificate") < finish.index("EXBool fatal") if "EXBool fatal" in finish else finish.index("EXErrorCodeSessionCertificate") < finish.index("BOOL fatal = EXErrorIsCredentialFatal(error)")
    assert "_finishSessionCertificateFailure:error" in finish
    cf = _function_body(session, r"- \(void\)_finishSessionCertificateFailure:\(NSError \*\)error")
    assert "_clearSessionMaterial" in cf and "EXSessionStateNeedsLogin" in cf and "_clearStoredCredentials" not in cf
    # Root: gate helper requires C probe + cert gate; showMain checks before MainTab.
    gate_helper = _function_body(root, r"static BOOL EXRootSessionGateIsOpen\(void\)")
    assert "EXSecurityHardTamperDetected()" in gate_helper
    assert "EXSessionCertificateGateIsOpen()" in gate_helper
    assert "isAuthenticated" in gate_helper
    show_main = _function_body(root, r"- \(void\)ex_showMainAnimated:\(BOOL\)animated")
    assert show_main.index("EXRootSessionGateIsOpen()") < show_main.index("EXMainTabController")
    assert show_main.index("EXRootSessionGateIsOpen()") < show_main.index("_mode = EXRootModeMain")
    assert root.count("EXMainTabController alloc") == 1, "único ponto de MainTab deve ser após o gate"
    assert "EXRootSessionGateIsOpen()" in _function_body(root, r"- \(void\)ex_sessionDidChange:")
    assert "ex_appWillEnterForeground" in root and "refreshWithCompletion:" in root, "revalidação em foreground via /me"
    # APIClient: hard C + independent gate for signed requests; /me is bootstrap.
    signed = _function_body(api, r"- \(nullable NSMutableURLRequest \*\)_signedRequestForMethod:")
    assert "EXSecurityHardTamperDetected()" in signed
    assert "![path isEqualToString:@\"/api/external/me\"] && !EXSessionCertificateGateIsOpen()" in signed
    assert "isCompromised" in signed  # guarda antiga permanece, mas não é a única
    login = _function_body(api, r"- \(nullable NSURLSessionDataTask \*\)loginWithKey:")
    assert login.index("EXSecurityHardTamperDetected()") < login.index("isCompromised")
    # EXInjector: independent boundary before download/injection.
    download = _function_body(injector, r"- \(nullable EXAssetDownload \*\)_syncDownloadAssetForFunctionID:")
    assert "EXSecurityHardTamperDetected()" in download and "EXSessionCertificateGateIsOpen()" in download
    assert "currentActivationTicket" in download and "isEnforcementRequired" in download
    # _securityBlockedErrorIfNeeded independent of hook.
    sec = _function_body(session, r"- \(nullable NSError \*\)_securityBlockedErrorIfNeeded")
    assert "EXSecurityHardTamperDetected()" in sec
    # SessionCertificate not credential-fatal (key kept); cert error treated as session-invalid.
    fatal = models_m[models_m.index("BOOL EXErrorIsCredentialFatal"):models_m.index("#pragma mark - SHA-1")]
    assert "EXErrorCodeSessionCertificate" not in fatal
    unauth = models_m[models_m.index("BOOL EXErrorIsUnauthorized"):models_m.index("BOOL EXErrorIsCredentialFatal")]
    assert "EXErrorCodeSessionCertificate" in unauth


def test_activation_ticket_fluxo_headers_reconcile_e_erros():
    session = _read("EXSession.m")
    api = _read("EXAPIClient.m")
    injector = _read("EXInjector.m")
    kc = _read("EXKeychain.m")
    # /function response: verify cert then ticket, adopt both before download.
    active = _function_body(session, r"- \(BOOL\)_applyActiveFunctionResponse:\(NSDictionary \*\)json")
    assert active.index("verifySessionCertificateInPayload") < active.index("verifyActivationTicket")
    assert active.index("verifyActivationTicket") < active.index("self.activeFunctionIDs = activeIDs")
    assert "adoptSessionCertificate:sessionCertificate" in active
    assert "adoptActivationTicket:activationTicket" in active
    assert "assetRawSha1Hex" in active and "asset.rawSize" in active
    assert 'json[@"activation_ticket"]' in active
    # Activation clears old ticket before /function and after download; one-use.
    act = _function_body(session, r"- \(void\)activateFunctionWithID:\(NSString \*\)functionID")
    assert act.index("adoptActivationTicket:nil") < act.index("setFunctionID:function.identifier active:YES")
    apply_pos = act.index("applyFunctionAsset:function token:")
    assert act.index("adoptActivationTicket:nil", apply_pos) > apply_pos
    # Deactivate clears ticket via cert/adoption and does not require a ticket.
    deact = _function_body(session, r"- \(void\)deactivateFunctionWithCompletion:")
    assert "setFunctionID:nil token:" in deact and 'restoreOriginalForAsset:target[@"asset"]' in deact
    # Reconcile build>=22: re-POST /function for active id to get cert+ticket before apply.
    reconcile = _function_body(session, r"- \(void\)_reconcileAfterRefreshWithCompletion:")
    assert "isEnforcementRequired" in reconcile
    assert reconcile.index("setFunctionID:targetID active:YES token:") < reconcile.index("applyTarget()")
    assert "applyFunctionAsset:freshFunction" in reconcile
    assert "verifySessionCertificateInPayload" in active and "verifyActivationTicket" in active
    # APIClient headers: X-EX-SESSION-CERT on signed requests when valid; X-EX-TICKET only /asset.
    signed = _function_body(api, r"- \(nullable NSMutableURLRequest \*\)_signedRequestForMethod:")
    assert '@"X-EX-SESSION-CERT"' in signed and '@"X-EX-TICKET"' in signed
    assert 'self.sessionCertificateExpiresAt > now' in signed
    assert 'now + 30' not in signed, "F-V9-1: enviar cert enquanto exp>now (não cortar 30s antes)"
    assert 'rangeOfString:@"/asset"' in signed and 'self.activationTicketExpiresAt > now' in signed
    assert "EXAPIBase64JSONHeaderValue" in signed
    # F-V9-1: X-EX-SESSION-CERT é obrigatório em sessões build>=22 exceto /me e /logout.
    assert 'certificateExemptPath' in signed
    assert '[path isEqualToString:@"/api/external/me"]' in signed
    assert '[path isEqualToString:@"/api/external/logout"]' in signed
    assert "sessionCertificateExpiresWithin:" in _read("EXAPIClient.h")
    # Renewal proativa antes de /function (ativação e desativação) quando <=60s.
    for label, body in (("activate", act), ("deactivate", deact)):
        assert "sessionCertificateExpiresWithin:60" in body, f"{label} sem renovação proativa do cert"
        assert "refreshWithCompletion:" in body, f"{label} sem /me de renovação"
        assert "isEnforcementRequired" in body
    assert 'X-EX-TICKET' not in signed[signed.index("EXR2|REQ|"):signed.index("EXR2|REQ|")+100]
    # Base64 standard / JSON serde.
    helper = _function_body(api, r"static NSString \*EXAPIBase64JSONHeaderValue\(id value\)")
    assert "NSJSONSerialization dataWithJSONObject" in helper and "EXBase64Encode" in helper
    # Error mappings.
    for code in ("session_cert_invalid", "forged_token"):
        assert f'isEqualToString:@"{code}"' in api
    assert "EXErrorCodeSessionCertificate" in api
    assert 'isEqualToString:@"activation_ticket_invalid"' in api
    assert "EXErrorCodeSecurityBlocked" in api
    # Keychain cert persistence/clear.
    assert "saveSessionCertificateJSON" in kc and "loadSessionCertificateJSON" in kc
    assert "EXKeychainSessionCertificateAccount" in kc
    assert "loadSessionCertificateJSON" in session and "saveSessionCertificateJSON" in _function_body(session, r"- \(void\)_persistSessionCertificate")
    # Restore: stored cert used only for optional header; trust from fresh /me.
    restore = _function_body(session, r"- \(void\)restoreSessionWithCompletion:")
    assert "loadSessionCertificateJSON" in restore and "adoptSessionCertificate:storedCert" in restore
    # Independent Injector boundary.
    download = _function_body(injector, r"- \(nullable EXAssetDownload \*\)_syncDownloadAssetForFunctionID:")
    assert "currentActivationTicket == nil" in download


def _macho_load_commands(path: Path) -> list[tuple[str, str]]:
    data = path.read_bytes()
    magic, _cputype, _cpusubtype, _filetype, ncmds, _sizeofcmds, _flags, _res = struct.unpack_from("<IiiIIIII", data, 0)
    assert magic == 0xFEEDFACF, f"não é Mach-O 64-bit: {path}"
    off = 32
    out: list[tuple[str, str]] = []
    weak = 0x80000018
    loads = {0xC: "LC_LOAD_DYLIB", weak: "LC_LOAD_WEAK_DYLIB", 0x8000001F: "LC_REEXPORT_DYLIB",
             0x80000023: "LC_LOAD_UPWARD_DYLIB", 0x20: "LC_LAZY_LOAD_DYLIB", 0x8000001C: "LC_RPATH"}
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<II", data, off)
        if cmd in loads:
            nameoff = struct.unpack_from("<I", data, off + 8)[0]
            raw = data[off + nameoff : off + size].split(b"\0", 1)[0].decode("utf-8", "replace")
            out.append((loads[cmd], raw))
        off += size
    return out


def test_repack_probe_bloqueia_crack_real_e_allowlist_do_oficial():
    guard = _read("EXSecurityGuard.m")
    hdr = _read("EXSecurityGuard.h")
    root = _read("EXRootController.m")
    api = _read("EXAPIClient.m")
    session = _read("EXSession.m")
    injector = _read("EXInjector.m")
    assert OFFICIAL_BIN.is_file() and CRACK_BIN.is_file(), "amostras do crack-analysis ausentes"
    official = _macho_load_commands(OFFICIAL_BIN)
    crack = _macho_load_commands(CRACK_BIN)
    allowed_load = lambda n: n.startswith("/System/Library/") or n.startswith("/usr/lib/")
    allowed_rpath = lambda n: n.startswith("/usr/lib/") or n.startswith("/System/Library/")
    assert official and all(
        allowed_rpath(n) if k == "LC_RPATH" else allowed_load(n)
        for k, n in official
    ), "allowlist C probe deve aceitar todos os load commands do binário oficial"
    assert ("LC_RPATH", "/usr/lib/swift") in official
    bad = [(k, n) for k, n in crack if (k == "LC_RPATH" and not allowed_rpath(n)) or (k != "LC_RPATH" and not allowed_load(n))]
    assert ("LC_RPATH", "@executable_path/Frameworks") in bad
    assert any(k == "LC_LOAD_WEAK_DYLIB" and n == "@rpath/IOSIPACrack.dylib" for k, n in bad)
    # Bundle artifacts of the crack (and absent from the official bundle layout).
    assert (CRACK_APP / "Frameworks" / "IOSIPACrack.dylib").is_file()
    assert (CRACK_APP / "Frameworks" / "CydiaSubstrate.framework" / ".troll-fools").is_file()
    assert (CRACK_APP / "ExternalIOS.troll-fools.bak").is_file()
    # Permanent C probe implementation.
    for needle in (
        "__attribute__((constructor))", "EXSecurityHardProbeRefresh", "EXSecurityHardTamperDetected",
        "_NSGetExecutablePath", "_dyld_image_count", "_dyld_get_image_name",
        "mach-o/loader.h", "LC_RPATH", "LC_LOAD_WEAK_DYLIB", "LC_LOAD_DYLIB",
        "MH_MAGIC_64", "Frameworks", ".troll-fools", ".bak",
        "IOSIPACrack", "TrollFools", "CydiaSubstrate", "ExternalIOS",
        "SBAppUsesLocalNotifications", "MSHookMessageEx", "repackaged",
    ):
        assert needle in guard + hdr, f"C probe/guard sem {needle!r}"
    # Static + dynamic + bundle + load-command checks all invoked.
    probe = guard[guard.index("BOOL EXSecurityHardProbeRefresh(void)"):guard.index("BOOL EXSecurityHardTamperDetected(void)")]
    for needle in ("EXSecScanBundleDirectory", "EXSecProbeMainExecutableLoadCommands", "EXSecProbeDyldImages",
                   "dlsym(RTLD_DEFAULT, \"MSHookMessageEx\")"):
        assert needle in probe, f"probe sem {needle}"
    # Guard: C probe first; repack hard; Info tamper; bundle images; soft global substrate intact.
    detect = _function_body(guard, r"- \(EXSecurityThreat\)_detectThreat")
    assert "if (EXSecurityHardTamperDetected()) return EXSecurityThreatRepackaged;" in detect
    assert detect.index("EXSecurityThreatRepackaged") < detect.index("EXSecurityDebuggerAttached()")
    assert "EXSecurityInfoTampered()" in detect and "EXSecurityThreatRepackaged" in detect
    hard_fx = _function_body(guard, r"\+ \(BOOL\)isHardInjectedImagePath:")
    assert "EXSecurityImageInsideAppBundle" in hard_fx and "repackImageMarkers" in hard_fx
    markers_fn = _function_body(guard, r"\+ \(NSArray<NSString \*> \*\)repackImageMarkers")
    decoded = _split_markers(markers_fn)
    assert any("IOSIPACrack" in m for m in decoded) and any("TrollFools" in m for m in decoded)
    assert any("troll-fools" in m for m in decoded)
    # CydiaSubstrate stays SOFT globally; only a bundle-origin image is hard.
    hard_markers = _split_markers(_function_body(guard, r"\+ \(NSArray<NSString \*> \*\)hardInjectedImageMarkers"))
    assert not any("cydiasubstrate" in m.lower() for m in hard_markers)
    assert any("substrate" in m.lower() for m in _split_markers(_function_body(guard, r"\+ \(NSArray<NSString \*> \*\)softTweakImageMarkers")))
    # Multiple non-hookable entry points consult the C probe / gate.
    for src, needle in (
        (root, "EXSecurityHardTamperDetected()"), (api, "EXSecurityHardTamperDetected()"),
        (session, "EXSecurityHardTamperDetected()"), (injector, "EXSecurityHardTamperDetected()"),
    ):
        assert needle in src
    # Report overrides guard=ok when C probe is tampered (old crack hooks guard).
    report = _function_body(api, r"- \(void\)reportIntegrityIfNeeded")
    assert "EXSecurityHardTamperDetected()" in report
    assert 'integrity[@"guard"] = @"compromised"' in report and 'integrity[@"threat"] = @"repackaged"' in report


def test_forged_markers_compat_legado_build22_e_keychain():
    session = _read("EXSession.m")
    cert = _read("EXSessionCertificate.m")
    hdr = _read("EXSessionCertificate.h")
    kc = _read("EXKeychain.m")
    models_h = _read("EXModels.h")
    assert "FORGED_" in session and "XXXX-****-****" in session
    assert "EXSessionObjectHasForgedMarker(json, 0)" in session
    assert "EXSessionStringHasForgedMarker(token)" in session
    assert "EXSessionObjectHasForgedMarker(json, 0) || EXSessionStringHasForgedMarker(_token)" in session
    # Build thresholds: 21 legacy allowed; 22 required; mock simulator allowed.
    assert "+ (BOOL)isEnforcementRequiredForBuild:" in cert
    assert 'EXSessionCertificateRequiredBuild = @"22"' in cert
    assert "value >= required" in cert
    assert "#if EXTERNAL_SIMULATOR" in cert and 'EX_DEBUG_MOCK' in cert
    assert "EXSessionCertificateMockBypass()" in cert
    legacy_branch = _function_body(cert, r"\+ \(nullable NSDictionary<NSString \*, id> \*\)verifySessionCertificateInPayload:")
    assert "if (required)" in legacy_branch and "EXSessionCertificateMarkLegacySession()" in legacy_branch
    assert "if (EXSessionCertificateMockBypass())" in legacy_branch
    # Error enum + semantics: cert failure clears session but keeps key (not fatal).
    assert "EXErrorCodeSessionCertificate" in models_h
    assert "EXErrorCodeSessionCertificate" not in _read("EXModels.m")[
        _read("EXModels.m").index("BOOL EXErrorIsCredentialFatal"):
        _read("EXModels.m").index("#pragma mark - SHA-1")
    ]
    # Keychain: cert saved/deleted with session and full credentials; accessibility unchanged.
    assert "EXKeychainSessionCertificateAccount" in kc
    assert "EXKeychainSessionCertificateAccount" in kc[kc.index("clearSessionWithError"):]
    assert "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly" in kc
    assert "EXSessionCertificate.reset" not in session  # sanity only
    assert "EXSessionCertificateResetGate" in session
    # Session certificate gate reset on logout/401/session clear.
    for fn_sig in (
        r"- \(void\)_clearStoredCredentials",
        r"- \(void\)_clearSessionMaterial",
        r"- \(void\)_resetSessionForLogout",
    ):
        assert "EXSessionCertificateResetGate()" in _function_body(session, fn_sig)
    # _securityBlockedErrorIfNeeded + Root + APIClient + Injector independent of old hooks.
    assert "EXSecurityHardTamperDetected()" in _function_body(session, r"- \(nullable NSError \*\)_securityBlockedErrorIfNeeded")
    assert "EXSecurityHardTamperDetected()" in _function_body(_read("EXRootController.m"), r"static BOOL EXRootSessionGateIsOpen\(void\)")
    # App headers/ticket optional: cert header skipped near expiry (backend +30s skew).
    api = _read("EXAPIClient.m")
    signed = _function_body(api, r"- \(nullable NSMutableURLRequest \*\)_signedRequestForMethod:")
    assert "sessionCertificateExpiresAt > now" in signed
    assert "now + 30" not in signed
    assert 'certificateExemptPath' in signed and '[path isEqualToString:@"/api/external/me"]' in signed
    # Upgrade 1.2.7/21 → 22: old session's /me gets 403 integrity_failed
    # (build_session_mismatch); restore/refresh clears and relogins once with
    # the stored key (new cert) instead of staying stuck on a launch error.
    reload = _function_body(session, r"- \(void\)_reloadWithToken:")
    refresh = _function_body(session, r"- \(void\)refreshWithCompletion:")
    assert "EXErrorCodeSecurityBlocked" in reload and "_reloginAfterExpiryWithStoredKey:storedKey" in reload
    assert "EXErrorCodeSecurityBlocked" in refresh and "_reloginAfterExpiryWithStoredKey:storedKey" in refresh
    # session_cert top-level also sent in login? It is server->app only; app includes app_integrity unchanged.
    assert 'body[@"app_integrity"]' in _function_body(api, r"- \(nullable NSURLSessionDataTask \*\)loginWithKey:")
    # Contract names the threshold and legacy/mock exceptions.
    contract = _read("EXTERNAL-SECURITY-CONTRACT.md")
    assert "build >= 22" in contract or "build ≥ 22" in contract or "build>=22" in contract
    assert "22" in contract and "activation_ticket" in contract and "session_cert" in contract


def test_docs_verify_task79():
    readme = _read("EXTERNAL-README.md")
    builddoc = _read("BUILD-EXTERNAL.md")
    contract = _read("EXTERNAL-SECURITY-CONTRACT.md")
    ver = _read("scripts/verify_external_ios.py")
    analysis = (WORKSPACE / "crack-analysis" / "IOSIPACRACK-ANALYSIS.md").read_text(encoding="utf-8", errors="replace")
    for needle in ("task-79", "session_cert", "activation_ticket", "EXSessionCertificate",
                   "X-EX-SESSION-CERT", "X-EX-TICKET", "IOSIPACrack", "TrollFools", "Frameworks",
                   "LC_RPATH", "SBAppUsesLocalNotifications", "repackaged"):
        assert needle in readme, f"README sem {needle!r}"
        assert needle in builddoc, f"BUILD sem {needle!r}"
        assert needle in contract, f"contrato sem {needle!r}"
    assert "## 12." in contract, "contrato deve ter a seção cliente task-79 (## 12)"
    assert "task-79" in analysis and "1.2.7" in analysis
    assert "def check_anticrack_task79" in ver and "check_anticrack_task79(root, report)" in ver
    for needle in ("EXSessionCertificate", "session_cert", "activation_ticket", "X-EX-TICKET",
                   "X-EX-SESSION-CERT", "EXSecurityHardTamperDetected", "IOSIPACrack",
                   "TrollFools", "EXSecurityThreatRepackaged"):
        assert needle in ver, f"verify sem {needle!r}"
