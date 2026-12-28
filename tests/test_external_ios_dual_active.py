"""task-89 (1.2.9/build 24): ativação DUAL 1 HS + HOLOGRAMA ARMAS.

Cobre o contrato task-88 (`proxyremote/research/TASK88-DUAL-ACTIVE-CONTRACT.md`):
1. `EXSessionCertificate` build>=24: `act` canônico = ids ativos em sort_order
   unidos por `+` (ou `-`) e `fn` das 9 funções + `#act=<canônico>`; build
   22/23 continuam EXATAMENTE legado (`active_function` do slot HS);
   `EXSessionCertificateRequiredBuild` continua "22" e o novo
   `EXSessionCertificateDualActiveBuild` é "24";
2. `EXSession`: `active_functions`/`active_hologram`/`active_hologram_asset`/
   `functions[].active`; `activeFunctionIDs` (NSSet) + `activeFunctionID`
   legado = HS; `isFunctionActive:`; `activateFunctionWithID:` mantido;
   `deactivateFunctionWithID:` novo (active:false, NUNCA null-all com
   companheiro); `deactivateFunctionWithCompletion:` legado restaura ambos;
   rollback por slot; reconcile com tickets sequenciais e restauração de alvo
   inativo residual;
3. `EXAPIClient` body active:true/false e null legado; asset HOLOGRAMA
   (`shaders.*`) não exige magic UnityFS (SHA-1/tamanho continuam);
4. `EXInjector` multi-alvo: shaders.* => backup-shaders independente,
   resolução próprio (exato/prefixo no avatar/contentcache), apply/restore/
   state por kind, baseline dos dois, dispatch por asset.filename; HS mantém
   backup/caminho legado; nunca cruza bytes assetindexer x shaders;
5. docs/verify/contrato e thresholds do backend em 22.
"""
from __future__ import annotations

import hashlib
import re
from pathlib import Path

APP = Path(__file__).resolve().parents[1]
WORKSPACE = APP.parent

HOLO = "ext_holograma_armas"
HS_IDS = ["ext_hs_alto", "ext_hs_pescoco", "ext_hs_peito", "ext_bala_magica",
          "ext_hs_alto_antena", "ext_hs_pescoco_antena", "ext_hs_peito_antena",
          "ext_bala_magica_antena"]


def _read(name: str) -> str:
    return (APP / name).read_text(encoding="utf-8", errors="replace")


def _strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    return re.sub(r"//[^\n]*", "", text)


def _function_body(source: str, signature_regex: str) -> str:
    for m in re.finditer(signature_regex, source, re.S):
        start = source.find("{", m.start())
        semi = source.find(";", m.start())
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
                    return source[start:i + 1]
        raise AssertionError(f"corpo não fechou: {signature_regex}")
    raise AssertionError(f"assinatura não encontrada: {signature_regex}")


# ---------------------------------------------------------------------------
# Referência independente do contrato task-88 §5
# ---------------------------------------------------------------------------
def _reference_functions() -> list[dict]:
    out = []
    for n, ident in enumerate(HS_IDS):
        raw = f"raw-{n}".encode()
        out.append({
            "id": ident, "name": ident, "sort_order": 101 + n, "active": False,
            "state": "active", "available": True,
            "asset": {
                "id": f"asset-{n}", "filename": f"assetindexer.{n:032x}~3D",
                "game_version": "1.2.9", "raw_sha1": f"rawsha{n}", "raw_size": 1000 + n,
                "gzip_sha1": f"gzsha{n}", "gzip_size": 500 + n, "wire": "gzip",
                "uploaded_at": "2026-12-28T00:00:00Z",
            },
        })
    out.append({
        "id": HOLO, "name": "HOLOGRAMA ARMAS", "sort_order": 109, "active": False,
        "state": "active", "available": True,
        "asset": {
            "id": "asset-holo", "filename": "shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D",
            "game_version": "1.2.9", "raw_sha1": "rawholo", "raw_size": 1650997,
            "gzip_sha1": "gzholo", "gzip_size": 900000, "wire": "gzip",
            "uploaded_at": "2026-12-28T00:00:00Z",
        },
    })
    return out


def _reference_fingerprint(functions: list[dict], active_ids: list[str]) -> str:
    rows = []
    for f in sorted(functions, key=lambda x: x["id"].encode()):
        a = f.get("asset")
        if a:
            line = "|".join(str(x) for x in [
                f["id"], a["raw_sha1"], a["raw_size"], a["gzip_sha1"],
                a["gzip_size"], a["filename"], a["game_version"],
            ])
        else:
            line = f["id"] + "||||||"
        rows.append(line)
    act = "+".join(active_ids) if active_ids else "-"
    return hashlib.sha256((";".join(rows) + "#act=" + act).encode()).hexdigest()


def test_cert_build24_act_canonico_fn_e_legado_22_23_intacto():
    cert = _read("EXSessionCertificate.m")
    h = _read("EXSessionCertificate.h")
    assert 'NSString *const EXSessionCertificateRequiredBuild = @"22";' in cert
    assert "EXSessionCertificateRequiredBuild; // \"22\"" in h
    assert 'NSString *const EXSessionCertificateDualActiveBuild = @"24";' in cert
    assert "EXSessionCertificateDualActiveBuild; // \"24\"" in h
    assert "isDualActiveRequiredForBuild:" in h and "isDualActiveRequired;" in h
    assert "fingerprintForPayloadFunctions:(nullable id)rawFunctions\n                                       activeFunctions:" in h
    assert "canonicalActiveFunctionIDsForPayload:" in h
    assert "canonicalActiveClaimForPayload:" in h
    # implementação: canonical ordena por sort_order, une com '+', '-'
    canon = _function_body(cert, r"\+ \(nullable NSArray<NSString \*> \*\)canonicalActiveFunctionIDsForPayload:")
    assert "active_functions" in canon and "sort_order" in canon
    assert "componentsJoinedByString:@\"+\"" in cert
    assert "holoCount > 1 || hsCount > 1" in canon
    assert '"ext_holograma_armas"' in canon
    assert "fingerprintForPayloadFunctions:payload[@\"functions\"]" in cert
    assert "activeFunctions:payload[@\"active_functions\"]" in cert
    verify = _function_body(cert, r"\+ \(nullable NSDictionary<NSString \*, id> \*\)verifySessionCertificateInPayload:")
    assert "isDualActiveRequiredForBuild:build" in verify
    assert "canonicalActiveFunctionIDsForPayload:payload" in verify
    assert "fingerprintForPayloadFunctions:payload[@\"functions\"]" in verify
    assert "activeFunctions:payload[@\"active_functions\"]" in verify
    # consistência dos campos legados/flag com o set assinado (build 24)
    for needle in ('payload[@"active_function"]', 'payload[@"active_hologram"]', 'dict[@"active"]',
                   "legacyOK", "holoOK", "activeSet"):
        assert needle in verify, f"verify build24 sem {needle}"
    # build 22/23: exatamente legado (active_function, fn legado)
    assert "fingerprintForPayloadFunctions:payload[@\"functions\"]\n                                           activeFunction:payload[@\"active_function\"]" in cert
    assert "activeFunction:(nullable id)rawActiveFunction" in h
    # fingerprint novo = mesmas linhas Base64 + #act canônico
    fp = _function_body(cert, r"\+ \(nullable NSString \*\)fingerprintForPayloadFunctions:\(nullable id\)rawFunctions\s+activeFunctions:")
    assert 'componentsJoinedByString:@";"' in fp and 'stringByAppendingFormat:@"#act=%@"' in fp
    assert "canonicalActiveClaimForPayload" in fp
    # referência independente (9 funções, HS+HOLOGRAMA e só HOLOGRAMA)
    funcs = _reference_functions()
    assert _reference_fingerprint(funcs, [HS_IDS[0], HOLO]) != _reference_fingerprint(funcs, [HS_IDS[0]])
    assert _reference_fingerprint(funcs, [HOLO]) == _reference_fingerprint(funcs, [HOLO])
    # ticket continua one-use/build atual (não muda com dual)
    ticket = _function_body(cert, r"\+ \(nullable NSDictionary<NSString \*, id> \*\)verifyActivationTicket:")
    assert "fid" in ticket and "bld != currentBuild" in ticket


def test_session_api_estado_dual_e_deactivate_por_id():
    s = _read("EXSession.m")
    h = _read("EXSession.h")
    for needle in (
        "@property (nonatomic, copy, readonly) NSSet<NSString *> *activeFunctionIDs;",
        "@property (nonatomic, copy, readonly, nullable) NSString *activeHologramID;",
        "@property (nonatomic, strong, readonly, nullable) EXAssetInfo *activeHologramAsset;",
        "- (BOOL)isFunctionActive:(NSString *)functionID;",
        "- (void)deactivateFunctionWithID:(NSString *)functionID",
        "- (void)deactivateFunctionWithCompletion:",
        "- (void)activateFunctionWithID:(NSString *)functionID",
    ):
        assert needle in h, f"EXSession.h sem {needle}"
    assert "activeFunctionID" in h and ("Legacy/HS slot" in h or "legado" in h.lower())
    parser = _function_body(s, r"- \(BOOL\)_parseActiveStateFromPayload:")
    for needle in ('active_functions', 'active_function', 'active_hologram_asset', 'sortOrder',
                   'EXFunctionIdentifierIsHologram', "functionWithActive:", 'EXSessionCertificate isDualActiveRequired'):
        assert needle in parser, f"parser dual sem {needle}"
    assert "self.activeFunctionIDs = activeIDs" in _function_body(s, r"- \(NSError \*\)_applyPayload:")
    apply = _function_body(s, r"- \(BOOL\)_applyActiveFunctionResponse:\(NSDictionary \*\)json\s+requestedID:")
    assert "requestedID:(nullable NSString *)requestedID" in s
    assert "EXSessionFunctionActionActivate" in apply and "EXSessionFunctionActionDeactivate" in apply
    assert "verifySessionCertificateInPayload" in apply and "verifyActivationTicket" in apply
    assert "self.activeFunctionIDs = activeIDs" in apply and "self.activeHologramID = holoID" in apply
    # ativar: active:true, mantém HOLOGRAMA; desativar específico: active:false (nunca null-all)
    act = _function_body(s, r"- \(void\)activateFunctionWithID:\(NSString \*\)functionID")
    assert "setFunctionID:function.identifier active:YES" in act
    assert "action:EXSessionFunctionActionActivate" in act
    assert "applyFunctionAsset:function" in act
    deact = _function_body(s, r"- \(void\)deactivateFunctionWithID:\(NSString \*\)functionID")
    assert "setFunctionID:functionID active:NO" in deact
    assert "action:EXSessionFunctionActionDeactivate" in deact
    assert "setFunctionID:nil" not in deact, "deactivateFunctionWithID nunca pode desligar tudo"
    assert "restoreOriginalForAsset:previousAsset" in deact
    assert "isHolo ? self.activeHologramAsset : self.activeAsset" in deact
    # legado all: restaura os DOIS alvos independentes; rollback por slot
    allb = _function_body(s, r"- \(void\)deactivateFunctionWithCompletion:")
    assert "setFunctionID:nil token:" in allb and "action:EXSessionFunctionActionDeactivateAll" in allb
    assert 'restoreOriginalForAsset:target[@"asset"]' in allb
    assert "previousHoloAsset" in allb and "rollbackIDs" in allb
    recover = _function_body(s, r"- \(void\)_recoverFromApplyFailure:\(NSError \*\)applyError")
    assert "failedIsHolo" in recover and "previousSlotID" in recover
    assert "_mutateBackendFunctionID:failedID active:NO" in recover
    assert "_mutateBackendFunctionID:previousSlotID active:YES" in recover
    # isFunctionActive / reset
    assert "return [functionID isKindOfClass:NSString.class] && [self.activeFunctionIDs containsObject:functionID];" in s
    assert "[self _resetActiveFunctionState]" in s
    # reconcile: tickets sequenciais por alvo + restauração de inativos residuais
    rec = _function_body(s, r"- \(void\)_reconcileAfterRefreshWithCompletion:")
    for needle in ("setFunctionID:targetID active:YES", "action:EXSessionFunctionActionActivate",
                   "applyFunctionAsset:freshFunction", "currentLocalStateForTargetKind",
                   "restoreOriginalForTargetKind", "cleanupInactive", "holoActive"):
        assert needle in rec, f"reconcile dual sem {needle}"


def test_apiclient_body_active_e_asset_holo_sem_unityfs():
    api = _read("EXAPIClient.m")
    h = _read("EXAPIClient.h")
    assert "- (nullable NSURLSessionDataTask *)setFunctionID:(nullable NSString *)functionID\n                                           active:(BOOL)active" in h
    body = _function_body(api, r"- \(nullable NSURLSessionDataTask \*\)setFunctionID:\(nullable NSString \*\)functionID\s+active:")
    assert '@"function_id": functionID, @"active": @YES' in body
    assert '@"function_id": functionID, @"active": @NO' in body
    assert '@"function_id": NSNull.null' in body
    assert "return [self setFunctionID:functionID active:YES token:token completion:completion];" in api
    dl = _function_body(api, r"- \(nullable NSURLSessionDataTask \*\)downloadAssetForFunctionID:")
    assert "hologramAsset" in dl and "!hologramAsset &&" in dl and "UnityFS" in dl
    assert "rangeOfString:@\"holograma\"" in dl
    assert "rawData.length != (NSUInteger)rawSizeValue" in dl and "EXDataMatchesDigest" in dl
    # headers F-V9-1/ticket continuam iguais
    signed = _function_body(api, r"- \(nullable NSMutableURLRequest \*\)_signedRequestForMethod:")
    assert '@"X-EX-SESSION-CERT"' in signed and '@"X-EX-TICKET"' in signed
    assert "certificateExemptPath" in signed


def test_injector_multi_alvo_shaders_separado_do_assetindexer():
    inj = _read("EXInjector.m")
    h = _read("EXInjector.h")
    for needle in (
        "EXInjectorTargetKindAssetIndexer", "EXInjectorTargetKindShaders",
        "- (void)currentLocalStateForTargetKind:",
        "- (void)restoreOriginalForTargetKind:",
        "+ (EXInjectorTargetKind)targetKindForAssetFilename:",
        "+ (nullable NSString *)backupShadersDirectoryPath;",
    ):
        assert needle in h, f"EXInjector.h sem {needle}"
    assert 'static NSString *const EXCanonicalShadersFilename =\n    @"shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D";' in inj
    assert 'static NSString *const EXShadersBackupFolderName = @"backup-shaders";' in inj
    # resolução própria shaders (exato/prefixo; nunca assetindexer)
    assert "_syncBestShadersCandidateInPrimaryDirectory" in inj and "_syncScanForShadersInContainer" in inj
    loc = _function_body(inj, r"- \(BOOL\)_syncLocateShadersTargetInContainer:")
    assert "EXCanonicalShadersFilename" in loc and "shaders.*" in loc and "Nada foi alterado" in loc
    assert "EXIsAssetIndexerName" not in loc
    shaders_helper = _function_body(inj, r"static BOOL EXIsShadersName\(NSString \*name\)")
    assert 'hasPrefix:@"shaders."' in shaders_helper and 'isEqualToString:@"shaders"' in shaders_helper
    # dispatch por asset.filename no apply e no restore
    apply_pub = _function_body(inj, r"- \(void\)applyFunctionAsset:\(EXFunctionInfo \*\)function")
    assert "targetKindForAssetFilename:function.asset.filename" in apply_pub
    assert "_syncApplyShaderFunction:function token:token" in apply_pub
    assert "_syncApplyFunction:function token:token" in apply_pub
    restore_pub = _function_body(inj, r"- \(void\)restoreOriginalForAsset:\(nullable EXAssetInfo \*\)activeAsset")
    assert "targetKindForAssetFilename:activeAsset.filename" in restore_pub
    assert "_syncRestoreShaderOriginalForAsset:activeAsset" in restore_pub
    assert "_syncRestoreOriginalForAsset:activeAsset" in restore_pub
    # apply shader: kind Shaders + backup-shaders + prep shaders; nunca chama HS apply
    sapply = _function_body(inj, r"- \(NSError \*\)_syncApplyShaderFunction:")
    for needle in ("_syncPrepareShadersAccessWithContainer", "_expectedShadersFilename",
                   "_syncLoadLocalStateForKind:EXInjectorTargetKindShaders",
                   "_syncReadOriginalBackupForKind:EXInjectorTargetKindShaders",
                   "_syncCreateFreshBackupForKind:EXInjectorTargetKindShaders",
                   "_syncBaseMetadataForKind:EXInjectorTargetKindShaders",
                   "[EXInjector backupShadersDirectoryPath]", "EX_syncWritePath(targetPath, download.data"):
        assert needle in sapply, f"apply shader sem {needle}"
    assert "_expectedTargetFilename" not in sapply
    assert "_syncApplyFunction:" not in sapply and "_syncCreateFreshBackupForTarget:" not in sapply
    # restore shader: kind Shaders, backup-shaders, restore original; não mexe assetindexer
    srestore = _function_body(inj, r"- \(NSError \*\)_syncRestoreShaderOriginalForAsset:")
    for needle in ("_syncLoadLocalStateForKind:EXInjectorTargetKindShaders",
                   "_syncReadOriginalBackupForKind:EXInjectorTargetKindShaders",
                   "_syncClearAppliedMetadataForKind:EXInjectorTargetKindShaders",
                   "_syncPrepareShadersAccessWithContainer", "_expectedShadersFilename"):
        assert needle in srestore, f"restore shader sem {needle}"
    assert "_expectedTargetFilename" not in srestore
    assert "EX_syncWritePath(targetPath, originalData" in srestore
    # ensure baseline shader separado + prepare chama os dois (best-effort)
    ensure = _function_body(inj, r"- \(BOOL\)_syncEnsureShadersBaselineBackupForTarget:")
    assert "_syncLoadLocalStateForKind:EXInjectorTargetKindShaders" in ensure
    assert "_syncCreateFreshBackupForKind:EXInjectorTargetKindShaders" in ensure
    assert "_syncReadOriginalBackupForKind:EXInjectorTargetKindShaders" in ensure
    prep = _function_body(inj, r"- \(void\)prepareAccessWithCompletion:")
    assert "_syncEnsureBaselineBackupForTarget:baselineTarget" in prep
    assert "_syncEnsureShadersBaselineBackupForTarget:shaderTarget" in prep
    # helpers por kind usam o diretório certo (e HS legado continua root backup)
    for name in ("_syncCreateFreshBackupForKind", "_syncReadOriginalBackupForKind",
                 "_syncLoadLocalStateForKind", "_syncClearAppliedMetadataForKind", "_syncBaseMetadataForKind"):
        assert "EXBackupDirectoryForTargetKind(kind)" in _function_body(inj, r"- \([^\n]*\)" + re.escape(name) + ":")
    hs_load = _function_body(inj, r"- \(EXLocalApplyState \*\)_syncLoadLocalStateWithError:")
    assert "[EXInjector backupDirectoryPath]" in hs_load
    hs_apply = _function_body(inj, r"- \(NSError \*\)_syncApplyFunction:\(EXFunctionInfo \*\)function token:\(NSString \*\)token")
    assert "Shaders" not in hs_apply and "_syncApplyShaderFunction" not in hs_apply
    # gate/ticket continuam no download
    dl = _function_body(inj, r"- \(nullable EXAssetDownload \*\)_syncDownloadAssetForFunctionID:")
    assert "EXSecurityHardTamperDetected" in dl and "EXSessionCertificateGateIsOpen" in dl
    assert "currentActivationTicket == nil" in dl


def test_docs_verify_e_thresholds_22():
    cert = _read("EXSessionCertificate.m")
    contract = _read("EXTERNAL-SECURITY-CONTRACT.md")
    readme = _read("EXTERNAL-README.md")
    builddoc = _read("BUILD-EXTERNAL.md")
    verify = _read("scripts/verify_external_ios.py")
    assert 'EXSessionCertificateRequiredBuild = @"22"' in cert
    assert 'EXSessionCertificateDualActiveBuild = @"24"' in cert
    assert 'report.check(\'EXSessionCertificateRequiredBuild = @"22"\' in cert' in verify
    # docs atuais descrevem task-89/build24/dual-active/backup-shaders
    for term in ("task-89", "ativação dupla", "active_functions", "EXSessionCertificateDualActiveBuild"):
        assert term in contract, f"contrato sem {term}"
    assert "backup-shaders" in contract and "shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D" in contract
    for doc, name in ((readme, "README"), (builddoc, "BUILD")):
        for term in ("task-89", "ativação dupla", "active_functions", "backup-shaders"):
            assert term in doc.lower(), f"{name} sem {term}"
    assert "check_dual_active_task89" in verify
    assert "check_dual_active_task89(root, report)" in verify
    # backend contract congelado: v9/min_build continuam 22; dual build 24
    bc = WORKSPACE / "proxyremote" / "research" / "TASK88-DUAL-ACTIVE-CONTRACT.md"
    if bc.is_file():
        b = bc.read_text(encoding="utf-8", errors="replace")
        assert "EXTERNAL_DUAL_BUILD" in b and "EXTERNAL_V9_BUILD` continua **22**" in b
        assert "backup-shaders" not in b  # app-side detail


def test_verify_check_dual_active_registered_e_nao_afrouxa_anticrack():
    v = _read("scripts/verify_external_ios.py")
    assert "def check_dual_active_task89(" in v
    assert v.index("check_anticrack_task79(root, report)") < v.rindex("check_dual_active_task89(root, report)")
    assert v.rindex("check_dual_active_task89(root, report)") < v.index("for ipa in args.ipa:")
    # tasks antigas continuam exigindo build>=22 + cert/bld; nenhum threshold virou 24
    assert 'check_anticrack_task79' in v
    assert 'EXSessionCertificateRequiredBuild = @"22"' in v
    assert 'EXSessionCertificateDualActiveBuild = @"24"' in v
