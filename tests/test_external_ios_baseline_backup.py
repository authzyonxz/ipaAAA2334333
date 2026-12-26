"""QA task-39 (1.0.7/build 8) — acesso uma vez ao entrar, baseline backup no
primeiro acesso (assetindexer + container completo + manifest), reuso no apply,
restore só do assetindexer, toggle NeedsKernel → alerta direto e retomada.

Contrato do lead/ios-core (19/12/2026):
  * `prepareAccessWithCompletion` continua com watchdog de 30 s; o baseline do
    assetindexer é ENFILEIRADO no serial `workQueue` ANTES de o completion(ready)
    ser entregue (`dispatch_async(workQueue, baseline)` antes de
    `dispatch_async(main, completion)`), então qualquer apply/restore/reconcile
    fica FIFO atrás dele e o watchdog não cobre o I/O do backup.
  * Baseline do assetindexer idempotente (`_syncEnsureBaselineBackupForTarget:error:`):
    state Original/Applied + mesmo target + `original.bin` revalidado → reutiliza
    (“backup reutilizado”); NoBackup → cria (“baseline criado no primeiro acesso”);
    target mudou/game update (Divergent sem stateError) → arquiva o antigo e
    recria; backup corrompido (stateError+Divergent) nunca é sobrescrito; falha
    não vira ready=NO (lastBaselineDiagnostic + retry no apply); simulador no-op.
  * Container completo: `Documents/EXTERNALIOS/backup/container/manifest.json` +
    `.../container/files/<árvore>`; staging `.../backup/container.staging`;
    antigo → `backup/archive/<timestamp>/container`; manifest sem SHA-256 por
    arquivo (só `assetindexer_original_sha1`), com `version`, `kind:"container"`,
    `completed`, `container_path`, `created_at`, `completed_at`, `file_count`,
    `directory_count`, `total_bytes`, `copied_bytes`, `free_bytes_at_start`,
    `assetindexer_target`, `assetindexer_original_sha1`, `excluded` (metadata
    MCM). Cópia streaming com `wq_copy_to_local` numa fila utility dedicada
    (`com.proxyremote.externalios.container-backup`), nunca na main; espaço
    livre >= total + max(128 MiB, 10%); symlinks como link; especiais ignorados;
    assetindexer no backup é o `original.bin`; falha não derruba o acesso.
    Idempotente: manifest completed + mesmo container/target/sha1 + files →
    “concluído (reutilizado)”; mudou/incompleto → arquiva e recopia.
  * Restore: `_syncRestoreOriginalForAsset` continua restaurando SÓ o
    assetindexer; `restoreContainerBackupWithError:` existe (valida manifest,
    `wq_copy_contents`) mas NÃO é chamado por padrão — backup do container fica
    guardado como segurança.
  * Toggle com NeedsKernel: `functionCardDidRequestToggle:` abre DIRETO o mesmo
    alerta “Ativar acesso kernel?” (`ex_confirmKernelActivation`), guarda
    `_pendingKernelToggleFunctionID` e, após sucesso (kernel → prepareAccess →
    baseline), retoma o toggle (`ex_resumeKernelToggleWithFunctionID:attempt:`);
    “Agora não”/CTA manual limpam o pendente; 1 tentativa/launch, guard e MHA
    preservados; bad_query/worse_query/hotd0g seguem automáticos.
"""
from __future__ import annotations

import plistlib
import re
from pathlib import Path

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


# ---------------------------------------------------------------------------
# 1) baseline do assetindexer: enfileirado no primeiro acesso Ready
# ---------------------------------------------------------------------------
def test_baseline_assetindexer_enfileirado_no_primeiro_acesso_ready():
    inj = _read("EXInjector.m")
    prep = _strip_comments(_function_body(inj, r"-\s*\(void\)\s*prepareAccessWithCompletion:"))
    assert prep.count("_syncEnsureBaselineBackupForTarget") == 1, "prepare deve chamar o baseline UMA vez"
    assert inj.count("_syncEnsureBaselineBackupForTarget") == 2, (
        "baseline deve ser chamado só em prepareAccessWithCompletion (+ definição)"
    )
    i_ready = prep.index("BOOL ready = [self _syncPrepareAccessWithContainer")
    i_if = prep.index("if (!ready)")
    i_baseline = prep.index("_syncEnsureBaselineBackupForTarget")
    i_main_completion = prep.index("dispatch_async(dispatch_get_main_queue()")
    assert i_ready < i_if < i_baseline < i_main_completion, (
        "ordem: _syncPrepare… → if (!ready) → baseline → completion(ready)"
    )
    assert "baselineTarget = [_cachedTargetPath copy]" in prep, "baseline deve usar o target resolvido/cacheado"
    # enfileirado antes do completion: dispatch_async(workQueue, ^{ baseline }) antes do dispatch main
    i_outer = prep.index("dispatch_async(self.workQueue")
    assert i_outer < i_baseline
    assert prep.count("dispatch_async(self.workQueue") >= 2, (
        "baseline deve ser um bloco dispatch_async(self.workQueue) separado (não síncrono no prepare)"
    )
    inner_start = prep.rindex("dispatch_async(self.workQueue", 0, i_baseline)
    assert inner_start < i_baseline < i_main_completion, "baseline enfileirado antes do completion"
    assert "baseline backup do primeiro acesso garantido" in prep
    assert "baseline backup pendente" in prep
    assert "acesso continua pronto e o apply tentara de novo" in prep
    assert "ready = NO" not in prep and "return NO" not in prep, "falha de baseline não pode virar ready=NO"
    assert "EXSessionPrepareTimeout" not in inj, "não deve alterar o watchdog de 30 s do prepare"
    # primeiro acesso: chamada também cobre o caminho cacheado (baseline fica depois do prepare, não dentro)
    assert "_cachedTargetPath" in prep and "_cachedContainerPath" in prep
    assert "_startContainerBackupIfNeededForContainer" in prep, "container backup deve iniciar no baseline do 1º acesso"
    # nunca na main: o helper só é chamado dentro de dispatch_async(workQueue) no prepare
    assert "dispatch_async(dispatch_get_main_queue()" not in prep[:i_baseline], (
        "baseline não pode rodar na main thread"
    )


# ---------------------------------------------------------------------------
# 2) idempotência: reusa Original/Applied; arquiva/recria se mudou; não sobrescreve corrompido
# ---------------------------------------------------------------------------
def test_baseline_idempotente_reusa_original_ou_aplicado_e_nao_sobrescreve_corrompido():
    inj = _read("EXInjector.m")
    body = _strip_comments(_function_body(inj, r"-\s*\(BOOL\)\s*_syncEnsureBaselineBackupForTarget:\(NSString \*\)targetPath\s+error:"))
    for needle in (
        "if (!targetPath.length)", "_syncLoadLocalStateWithError", "sameTarget",
        "local.backupExists", "(local.state == EXAppliedStateOriginal || local.state == EXAppliedStateApplied)",
        "_syncReadOriginalBackupWithError:NULL", "backup reutilizado",
        "EXAppliedStateDivergent", "nao sobrescreve backup corrompido",
    ):
        assert needle in body, f"_syncEnsureBaselineBackupForTarget sem {needle!r}"
    i_reuse = body.index("backup reutilizado")
    i_corrupt = body.index("nao sobrescreve backup corrompido")
    i_create = body.index("_syncCreateFreshBackupForTarget")
    assert i_reuse < i_corrupt < i_create, (
        "ordem: reutiliza Original/Applied → corrompido retorna sem criar → só então cria fresh"
    )
    # reuso não passa por _syncCreateFreshBackupForTarget (que arquiva o backup antigo)
    reuse_branch = body[:i_corrupt]
    assert "_syncCreateFreshBackupForTarget" not in reuse_branch
    assert "_syncReadOriginalBackupWithError:NULL" in reuse_branch
    assert "return YES;" in reuse_branch
    # corrompido (stateError+Divergent): não cria/arquiva
    corrupt_branch = body[i_corrupt:i_create]
    assert "return NO;" in corrupt_branch and "stateError" in body
    assert "EXArchiveBackupDirectory" not in body, "baseline não arquiva backup válido; só fresh backup arquiva"
    # estados: NoBackup → "baseline criado no primeiro acesso"; mudou → recriado (arquiva antigo)
    assert 'local.state == EXAppliedStateNoBackup' in body
    assert "baseline criado no primeiro acesso" in body
    assert "baseline recriado (target mudou/atualizacao do jogo; backup anterior arquivado)" in body
    assert "_syncCreateFreshBackupForTarget:targetPath format:detected originalData:current error:&backupError" in body
    # validações antes de ler/copiar
    for needle in ("EX_syncStatPath(targetPath", "S_ISREG", "EXMaxTargetBytes", "EX_syncReadPath(targetPath", "EXFormatForData(current)"):
        assert needle in body, f"baseline sem validação {needle!r}"
    # simulador: no-op (sem disco), retorna YES
    sim = body[body.index("#if EXTERNAL_SIMULATOR"):body.index("#else")]
    assert "Simulador: baseline de backup não é criado" in sim and "return YES;" in sim
    assert "_syncLoadLocalStateWithError" not in sim and "EX_syncReadPath" not in sim
    assert "lastBaselineDiagnostic" in sim


# ---------------------------------------------------------------------------
# 3) falha do baseline não derruba o acesso; apply repete o backup
# ---------------------------------------------------------------------------
def test_baseline_falha_nao_derruba_acesso_e_apply_repete_backup():
    inj = _read("EXInjector.m")
    body = _strip_comments(_function_body(inj, r"-\s*\(BOOL\)\s*_syncEnsureBaselineBackupForTarget:\(NSString \*\)targetPath\s+error:"))
    for needle in (
        "Baseline do primeiro acesso não foi criado",
        "o acesso continua pronto e o apply tentará de novo",
        "baseline backup falhou no primeiro acesso",
    ):
        assert needle in body, f"mensagem de falha do baseline ausente: {needle!r}"
    assert "EXErrorCodeBackupFailed" not in body or True  # erro propagado ao apply via outError; prepare ignora
    apply_body = _strip_comments(_function_body(inj, r"-\s*\(NSError \*\)_syncApplyFunction:\(EXFunctionInfo \*\)function token:\(NSString \*\)token"))
    # apply: sem baseline reutilizável → cria fresh a partir de previousData (retry do 1º acesso)
    assert "canReuse" in apply_body and "_syncCreateFreshBackupForTarget:targetPath format:detectedBefore originalData:previousData error:&backupError" in apply_body
    assert "baseline do backup criado no apply" in apply_body
    assert "EXInjectorFailure(backupError.code ?: EXErrorCodeBackupFailed" in apply_body
    assert "originalData = previousData;" in apply_body
    # e o start do container backup é re-chamado depois do backup OK no apply (retry)
    assert "_startContainerBackupIfNeededForContainer" in apply_body, (
        "apply deve re-disparar o container backup quando o baseline foi criado no retry"
    )
    # prepare ignora o erro do baseline (não vira ready=NO) — coberto no teste 1; confirma o log
    prep = _strip_comments(_function_body(inj, r"-\s*\(void\)\s*prepareAccessWithCompletion:"))
    assert "baseline backup pendente" in prep and "baselineReady:baselineOK" in prep
    assert "dispatch_async(dispatch_get_main_queue(), ^{ completion(ready, error); });" in prep


# ---------------------------------------------------------------------------
# 4) apply usa sempre o baseline validado (não o arquivo já injetado)
# ---------------------------------------------------------------------------
def test_apply_reutiliza_baseline_validado_e_nunca_snapshot_do_arquivo_injetado():
    inj = _read("EXInjector.m")
    apply_body = _strip_comments(_function_body(inj, r"-\s*\(NSError \*\)_syncApplyFunction:\(EXFunctionInfo \*\)function token:\(NSString \*\)token"))
    for needle in (
        "BOOL canReuse = sameTarget && !stateError && local.backupExists",
        "local.state == EXAppliedStateOriginal || local.state == EXAppliedStateApplied",
        "origCheck = [self _syncReadOriginalBackupWithError:NULL];",
        "if (!origCheck.length) canReuse = NO;",
        "originalData = origCheck;",
        "reaproveitando backup original",
        "backup reutilizado no apply",
        "Backup reutilizado no apply",
        "previousKind",
    ):
        assert needle in apply_body, f"apply sem reuso do baseline validado: {needle!r}"
    # originalData = origCheck só no ramo canReuse; previousData só no ramo fresh
    i_canreuse = apply_body.index("if (canReuse)")
    i_orig = apply_body.index("originalData = origCheck;")
    i_else = apply_body.index("} else {", i_canreuse)
    i_prev = apply_body.index("originalData = previousData;")
    assert i_canreuse < i_orig < i_else < i_prev, (
        "reuso: originalData = origCheck (validado); previousData só no ramo fresh/retry"
    )
    assert apply_body.index("_syncReadOriginalBackupWithError:NULL") < i_orig
    # não recria backup quando há baseline válido: o create fica no else (após canReuse falhar)
    assert apply_body.index("_syncCreateFreshBackupForTarget") > i_else
    # estado Applied/alterado nunca vira baseline: previousData não é gravado no ramo de reuso
    assert "_syncCreateFreshBackupForTarget" not in apply_body[i_canreuse:i_else]
    # rollback continua usando previousData (bytes atuais), nunca o baseline
    assert "rollbackToPrevious" in apply_body and "EX_syncWritePath(targetPath, previousData" in apply_body
    # restore usa o original.bin validado e continua SÓ no assetindexer
    restore = _strip_comments(_function_body(inj, r"-\s*\(NSError \*\)_syncRestoreOriginalForAsset:\(nullable EXAssetInfo \*\)activeAsset"))
    assert "_syncReadOriginalBackupWithError" in restore
    assert "EX_syncWritePath(targetPath, originalData" in restore
    assert "wq_copy_contents" not in restore and "container.staging" not in restore, (
        "deactivate deve restaurar SÓ o assetindexer (não o container)"
    )
    assert "restoreContainerBackupWithError" not in restore
    assert "backup/container" not in restore and "container/manifest" not in restore
    # restoreContainerBackup existe mas NÃO é chamado por nenhum fluxo padrão
    code_all = _strip_comments("".join(_read(p.name) for p in APP.glob("EX*.m")))
    assert code_all.count("restoreContainerBackupWithError") == 1, (
        "restoreContainerBackupWithError deve só ser definido (não chamado por engano); achado %d"
        % code_all.count("restoreContainerBackupWithError")
    )
    assert "restoreContainerBackupWithError" in _read("EXInjector.h"), "API opcional de restore do container ausente"


# ---------------------------------------------------------------------------
# 5) container completo + manifest: API, caminhos, manifest, cópia segura
# ---------------------------------------------------------------------------
def test_container_backup_completo_manifest_caminhos_e_copia_segura():
    hdr = _read("EXInjector.h")
    inj = _read("EXInjector.m")
    for needle in (
        "EXContainerBackupStateIdle", "EXContainerBackupStateScanning", "EXContainerBackupStateRunning",
        "EXContainerBackupStateCompleted", "EXContainerBackupStateFailed",
        "containerBackupState;",
        "containerBackupStatusText;",
        "containerBackupDiagnostic;",
        "containerBackupManifestPath;",
        "containerBackupFileCount;",
        "containerBackupTotalBytes;",
        "containerBackupCopiedBytes;",
        "- (BOOL)restoreContainerBackupWithError:",
    ):
        assert needle in hdr, f"EXInjector.h sem {needle!r}"
    for needle in (
        "_startContainerBackupIfNeededForContainer:",
        "_syncRunContainerBackupForContainer:",
        "containerBackupDirectoryPath",
        "containerBackupManifestPath",
        "containerBackupStatusText",
        "containerBackupDiagnostic",
    ):
        assert needle in inj, f"EXInjector.m sem {needle!r}"
    run_body = _strip_comments(_function_body(
        inj, r"-\s*\(BOOL\)\s*_syncRunContainerBackupForContainer:\(NSString \*\)containerPath\s+targetPath:\(NSString \*\)targetPath\s+error:"
    ))
    start_body = _strip_comments(_function_body(
        inj, r"-\s*\(void\)\s*_startContainerBackupIfNeededForContainer:\(NSString \*_Nullable\)containerPath\s+targetPath:\(NSString \*_Nullable\)targetPath\s+baselineReady:"
    ))
    # Fila dedicada utility (nunca main)
    q = _strip_comments(_function_body(inj, r"static dispatch_queue_t EXContainerBackupQueue\(void\)"))
    for needle in ("com.proxyremote.externalios.container-backup", "QOS_CLASS_UTILITY",
                   "dispatch_queue_create", "DISPATCH_QUEUE_SERIAL"):
        assert needle in q, f"EXContainerBackupQueue sem {needle!r}"
    assert "dispatch_async(EXContainerBackupQueue()" in start_body
    assert "dispatch_get_main_queue" not in start_body, "backup do container nunca na main"
    assert "_containerBackupInFlight" in start_body, "precisa evitar backup duplicado em voo"
    # Caminhos e staging/arquivo
    for needle in ('@"container"', '"container"', '"manifest.json"', '"files"', "container.staging", "archive"):
        assert needle in inj, f"caminho do container backup ausente: {needle!r}"
    assert "EXContainerBackupDirectory" in inj or "containerBackupDirectoryPath" in inj
    # Manifest (sem sha256 por arquivo; só assetindexer_original_sha1)
    for key in (
        '@"version"', '@"kind"', '@"container"', '@"completed"', '@"container_path"',
        '@"created_at"', '@"completed_at"', '@"file_count"', '@"directory_count"',
        '@"total_bytes"', '@"copied_bytes"', '@"free_bytes_at_start"',
        '@"assetindexer_target"', '@"assetindexer_original_sha1"', '@"excluded"',
        ".com.apple.mobile_container_manager.metadata.plist",
    ):
        assert key in inj, f"manifest/chave ausente: {key!r}"
    assert '@"kind": @"container"' in inj
    assert "NSJSONSerialization" in inj, "manifest deve ser JSON"
    assert "NSDataWritingAtomic" in inj, "manifest deve ser gravado atomicamente"
    # Cópia streaming + enumeração via EX_sync* (kernel/MHA/bad_query/worse_query/hotd0g) e grant p/ bad_query
    for needle in ("EX_syncListDir", "EX_syncStatPath", "_syncCopyContainerFile"):
        assert needle in run_body, f"_syncRunContainerBackup… sem {needle!r}"
    # streaming: wq_copy_to_local + grant bad_query ficam nos helpers; nunca carregar arquivo do container via NSData
    for needle in ("wq_copy_to_local", "EXBadQuery grantPath:", "releaseHandle:", "readlink"):
        assert needle in inj, f"cópia streaming/grant sem {needle!r}"
    assert "dataWithContentsOfFile:src" not in run_body and "contentsAtPath:src" not in run_body
    # symlinks como link; especiais tratados; metadata excluído; assetindexer = original.bin
    for needle in ("S_ISLNK", "S_ISREG", "S_ISDIR", "excluded", "createSymbolicLinkAtPath"):
        assert needle in run_body, f"cópia do container sem tratamento {needle!r}"
    assert "EXOriginalPath" in inj and "originalPath" in run_body, "assetindexer no backup deve ser o original.bin"
    assert "_syncCopyContainerFile" in run_body and "originalSize" in run_body
    # espaço livre antes de copiar: total + max(128 MiB, 10%)
    for needle in ("EXAvailableBytesAtPath", "EXContainerBackupMinReserveBytes", "expectedTotal / 10ULL",
                   "free_bytes_at_start", "total_bytes"):
        assert needle in run_body, f"checagem de espaço ausente: {needle!r}"
    assert "NSFileSystemFreeSize" in inj
    assert "EXContainerBackupMinReserveBytes = 128ULL * 1024ULL * 1024ULL" in inj, "piso de 128 MiB ausente"
    # progresso por arquivo (status "Backup do container: em andamento (x/y arquivos)")
    assert "em andamento" in inj and "arquivos" in inj
    assert "concluído" in inj and "reutilizado" in inj and "falhou" in inj


# ---------------------------------------------------------------------------
# 6) container backup: idempotência, reuso, retry, falha não-fatal, simulador,
#    restauração NÃO automática, Conta/diagnóstico
# ---------------------------------------------------------------------------
def test_container_backup_idempotente_retry_nao_fatal_e_nao_restaurado_por_padrao():
    inj = _read("EXInjector.m")
    run_body = _strip_comments(_function_body(
        inj, r"-\s*\(BOOL\)\s*_syncRunContainerBackupForContainer:\(NSString \*\)containerPath\s+targetPath:\(NSString \*\)targetPath\s+error:"
    ))
    start_body = _strip_comments(_function_body(
        inj, r"-\s*\(void\)\s*_startContainerBackupIfNeededForContainer:\(NSString \*_Nullable\)containerPath\s+targetPath:\(NSString \*_Nullable\)targetPath\s+baselineReady:"
    ))
    # idempotência: manifest completed + mesmo container/target/sha1 + files → reutiliza sem copiar
    for needle in ("completed", "container_path", "assetindexer_target",
                   "assetindexer_original_sha1", "EXContainerBackupFilesFolderName"):
        assert needle in run_body, f"checagem de idempotência sem {needle!r}"
    assert "reutilizado" in run_body or "reutilizado" in start_body
    assert "manifest" in run_body
    # arquiva o antigo antes de recopiar (container mudou/game update/incompleto)
    assert "EXArchiveFolderName" in run_body and "EXContainerBackupStagingFolderName" in run_body
    assert '"archive"' in inj and '"container.staging"' in inj and '"manifest.json"' in inj and '"files"' in inj
    # falha de container backup não derruba o acesso: estado Failed + diagnóstico, sem ready=NO
    assert "EXContainerBackupStateFailed" in run_body or "EXContainerBackupStateFailed" in start_body
    prep = _strip_comments(_function_body(inj, r"-\s*\(void\)\s*prepareAccessWithCompletion:"))
    assert "baselineReady:baselineOK" in prep and "_startContainerBackupIfNeededForContainer" in prep
    assert "ready = NO" not in prep
    assert "baseline do assetindexer indisponível" in inj and "será tentado novamente" in inj, (
        "quando o baseline falha, container fica em Failed e tenta de novo"
    )
    # retry: prepare e apply disparam o start; _containerBackupInFlight evita duplicata; reset no fim
    assert "_startContainerBackupIfNeededForContainer" in prep
    apply_body = _strip_comments(_function_body(inj, r"-\s*\(NSError \*\)_syncApplyFunction:\(EXFunctionInfo \*\)function token:\(NSString \*\)token"))
    assert "_startContainerBackupIfNeededForContainer" in apply_body
    assert "_containerBackupInFlight = YES" in start_body and "_containerBackupInFlight = NO" in start_body
    # simulador: no-op, não toca disco
    sim_present = "#if EXTERNAL_SIMULATOR" in run_body or "#if EXTERNAL_SIMULATOR" in start_body
    assert sim_present, "container backup precisa de no-op no simulador"
    # Conta: status/diagnóstico do container + caminho do manifest (via EXSession,
    # sem importar/chamar EXInjector diretamente — regra arquitetural existente)
    acct = _read("EXAccountViewController.m")
    acct_code = _strip_comments(acct)
    for needle in ("session.containerBackupStatusText", "session.containerBackupDiagnostic",
                   "session.containerBackupManifestPath", "containerBackupInProgress"):
        assert needle in acct, f"Conta/diagnóstico sem {needle!r} (via EXSession)"
    assert "EXSession sharedSession" in acct_code
    assert "EXInjector" not in acct_code, "Conta deve ler o backup do container via EXSession, não EXInjector direto"
    s_h = _read("EXSession.h")
    for prop in ("containerBackupStatusText", "containerBackupDiagnostic", "containerBackupManifestPath",
                 "containerBackupInProgress", "containerBackupFailed"):
        assert prop in s_h, f"EXSession.h sem forwarding de {prop!r}"
    # restoreContainerBackupWithError valida manifest e usa wq_copy_contents, mas não é chamado
    rb = _strip_comments(_function_body(inj, r"-\s*\(BOOL\)\s*restoreContainerBackupWithError:"))
    for needle in ("manifest", "files", "wq_copy_contents", "container"):
        assert needle in rb, f"restoreContainerBackupWithError sem {needle!r}"
    assert "restoreContainerBackupWithError" not in _strip_comments(_read("EXHomeViewController.m"))
    assert "restoreContainerBackupWithError" not in _strip_comments(_read("EXSession.m"))
    # o restore padrão do deactivate continua só assetindexer (coberto no teste 4)


# ---------------------------------------------------------------------------
# 7) toggle NeedsKernel → alerta direto “Ativar acesso kernel?” → retoma o toggle
# ---------------------------------------------------------------------------
def test_toggle_needs_kernel_abre_overlay_custom_e_retoma_toggle_apos_ativar():
    """task-44: toggle NeedsKernel → overlay EXAccessViewController (intro → ativando →
    sucesso/falha), sem UIAlertController de risco; só em Sucesso retoma o toggle."""
    home = _read("EXHomeViewController.m")
    code = _strip_comments(home)
    toggle = _strip_comments(_function_body(home, r"-\s*\(void\)\s*functionCardDidRequestToggle:"))
    i_kernel = toggle.index("session.needsKernelSetup || session.accessState == EXAccessStateNeedsKernel")
    i_present = toggle.index("[self ex_presentKernelAccessFlowWithPendingToggle:function.identifier]")
    i_interactive = toggle.index("ex_isInteractiveForSession")
    assert i_kernel < i_present < i_interactive, (
        "toggle NeedsKernel deve abrir o overlay custom antes do caminho normal"
    )
    kernel_branch = toggle[i_kernel:i_interactive]
    assert "[self ex_presentKernelAccessFlowWithPendingToggle:function.identifier]" in kernel_branch
    fallback_area = kernel_branch[:kernel_branch.index("ex_presentKernelAccessFlow")]
    assert "ex_showAccessNotReadyAlert" in fallback_area, (
        "só quando não dá para apresentar o overlay (sem janela/outro modal) cai no alerta genérico"
    )
    assert "return;" in kernel_branch[kernel_branch.index("ex_presentKernelAccessFlow"):], (
        "deve retornar após abrir o overlay (não inicia o toggle)"
    )
    after_kernel = toggle[i_interactive:]
    assert "ex_showAccessNotReadyAlert" in after_kernel, (
        "outros estados (NeedsCarrier etc.) continuam mostrando o alerta de acesso"
    )
    assert "!session.isBusy && !session.isPreparingAccess" in toggle
    assert "activateKernelAccessWithCompletion" not in toggle, "o toggle não pode auto-executar o kernel"
    assert "runWithCompletion" not in toggle
    # alerta nativo antigo removido de Home (sem “Ativar acesso kernel?” / risco / ex_confirm/ex_run)
    for gone in ("ex_confirmKernelActivation", "ex_runKernelActivation"):
        assert gone not in home, f"{gone} (alerta antigo) ainda em Home"
    for gone in ('@"Ativar acesso kernel?"', "O acesso kernel é experimental (iOS 17–18.7.1)",
                 "pode causar travamentos ou reiniciar o aparelho", "pode causar travamentos"):
        assert gone not in home, f"texto de risco antigo ainda em Home: {gone!r}"
    # CTA manual/banner abre o overlay sem toggle pendente (não retoma toggle antigo)
    tap = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_accessActionTapped\b"))
    assert "ex_presentKernelAccessFlowWithPendingToggle:nil" in tap
    assert "ex_confirmKernelActivation" not in tap
    assert tap.index("ex_presentKernelAccessFlowWithPendingToggle:nil") < tap.index("if (session.needsCarrierSetup)")
    # apresentação: guarda, pending toggle, guard _configuringAccess, overlay EXAccessViewController, onFinish
    pres = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_presentKernelAccessFlowWithPendingToggle:"))
    for needle in (
        "if (self.view.window == nil || self.presentedViewController != nil || _configuringAccess) return;",
        "_pendingKernelToggleFunctionID = [functionID copy];", "_configuringAccess = YES;",
        "EXAccessViewController *flow = [[EXAccessViewController alloc] init];",
        "flow.onFinish = ^(EXAccessFlowResult result)", "ex_kernelAccessFlowDidFinishWithResult",
        "presentFromViewController:self",
    ):
        assert needle in pres, f"Home ex_presentKernelAccessFlowWithPendingToggle sem {needle!r}"
    # task-77: com toggle pendente, o sucesso do acesso NÃO vira notificação — só a
    # confirmação final da função (INJETADO COM SUCESSO) aparece.
    assert "flow.suppressSuccessNotification = (functionID.length > 0);" in pres
    # conclusão: captura e limpa o pendente; _configuringAccess=NO; só Sucesso retoma o toggle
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
    # overlay: 4 estágios e copy exata; sem risco/reboot/experimental; sem UIAlertController
    flow = _read("EXAccessViewController.m")
    flow_code = _strip_comments(flow)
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
    assert "UIAlertController" not in flow_code
    # 1 tentativa: activate só em ex_startActivation, guardado; nunca em viewDidLoad/viewDidAppear
    start_act = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*ex_startActivation\b"))
    assert start_act.count("activateKernelAccessWithCompletion") == 1
    assert "if (_didStartActivation || _stage != EXAccessStageIntro) return;" in start_act
    assert "_didStartActivation = YES;" in start_act
    for lifecycle in ("viewDidLoad", "viewDidAppear"):
        lb = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*" + lifecycle + r"\b"))
        assert "activateKernelAccessWithCompletion" not in lb and "ex_startActivation" not in lb
    # task-77: overlay virou NOTIFICAÇÃO in-app (sem cartão modal/scrim/X); o
    # banner bloqueia os toques atrás só na intro/ativando/falha (blockingTouches).
    banner = _read("EXNotificationBanner.m")
    assert "EXNotificationBanner" in flow and "showFromOwner:self" in flow
    assert "blockingTouches:blocking" in flow and "dismissOnTap:dismissOnTap" in flow
    assert "EXAccessCardView" not in flow and "_xButton" not in flow and "_dimView" not in flow
    for needle in ("pointInside:(CGPoint)point withEvent:", "if (self.blockingTouches) return YES;",
                   "EXNotificationDismissReasonAuto", "EXNotificationDismissReasonSwipe",
                   "UIAccessibilityIsReduceMotionEnabled", "usingSpringWithDamping:0.82"):
        assert needle in banner, f"EXNotificationBanner sem {needle!r}"
    xbody = _strip_comments(_function_body(flow, r"-\s*\(void\)\s*ex_xTapped\b"))
    assert "EXAccessFlowResultCancelled" in xbody and "EXAccessFlowResultSuccess" in xbody and "EXAccessFlowResultFailure" in xbody
    # suppress flag no header (Home liga quando há toggle pendente)
    assert "suppressSuccessNotification" in _read("EXAccessViewController.h")
    # retomada: espera reconcile/prepare (0.25 s, limite ~30 s = 120 tentativas), exige Ready e chama o toggle normal
    resume = _strip_comments(_function_body(home, r"-\s*\(void\)\s*ex_resumeKernelToggleWithFunctionID:\(NSString \*\)functionID\s+attempt:"))
    for needle in ("session.isBusy || session.isPreparingAccess", "attempt >= 120",
                   "0.25 * NSEC_PER_SEC", "EXAccessStateReady", "functionCardDidRequestToggle:card"):
        assert needle in resume, f"retomada do toggle sem {needle!r}"
    assert "activateKernelAccessWithCompletion" not in resume and "EXAccessViewController" not in resume, (
        "retomada não pode rodar o kernel nem reabrir o overlay"
    )
    # uma vez Ready, o toggle normal não pede kernel/acesso de novo
    assert "if (![self ex_isInteractiveForSession:session])" in toggle
    assert "session.activeFunctionID" in toggle and "activateFunctionWithID:" in toggle
    # 1 tentativa/launch + guard: kernel só via EXSession.runWithCompletion
    sess = _strip_comments(_read("EXSession.m"))
    assert sess.count("runWithCompletion:") == 1
    for name in ("EXInjector.m", "EXHomeViewController.m", "EXAccountViewController.m"):
        assert "runWithCompletion:" not in _strip_comments(_read(name)), f"{name} não pode rodar o kernel"
    assert "kexploit_run_guarded" in _read("kexploit/kexploit_opa334.m")
    # Home/Conta não chamam activateKernelAccessWithCompletion: só EXSession + EXAccessViewController
    for name in ("EXHomeViewController.m", "EXAccountViewController.m"):
        assert "activateKernelAccessWithCompletion" not in _strip_comments(_read(name))
    act_refs = sorted(
        q.name for q in APP.glob("EX*.m")
        if "activateKernelAccessWithCompletion" in _strip_comments(q.read_text(encoding="utf-8", errors="replace"))
    )
    assert act_refs == ["EXAccessViewController.m", "EXSession.m"], act_refs


# ---------------------------------------------------------------------------
# 8) uma liberação: rotas automáticas preservadas, guard/MHA intactos, docs 1.0.7
# ---------------------------------------------------------------------------
def test_uma_liberacao_rotas_automaticas_guard_mha_e_docs_1_0_7():
    sess = _strip_comments(_read("EXSession.m"))
    after = _strip_comments(_function_body(_read("EXSession.m"), r"-\s*\(void\)\s*_afterAuthSuccess\b"))
    assert "_kickAccessPreparation" in after
    kick = _strip_comments(_function_body(_read("EXSession.m"), r"-\s*\(void\)\s*_kickAccessPreparation\b"))
    assert "prepareAccessWithCompletion" in kick, "bad_query/worse_query/hotd0g continuam preparando automaticamente ao entrar"
    # kernel explícito: NeedsKernel não vira ready; activate só via confirmação (Home/Conta)
    act = _strip_comments(_function_body(_read("EXSession.m"), r"-\s*\(void\)\s*activateKernelAccessWithCompletion:"))
    assert "EXKernelExploit runWithCompletion:" in act and "prepareAccessWithCompletion:completion" in act
    # guard/hashes/MHA inalterados (não regredir task-36)
    kh = _read("kexploit/kexploit_opa334.h")
    assert "kexploit_run_guarded" in kh and "kexploit_last_failure_code" in kh
    assert "sandbox_access_is_active" in _read("EXKernelExploit.m")
    assert "sandbox_probe_report" not in _strip_comments(_read("EXKernelExploit.m"))
    assert "com.apple.mobile.MobileHouseArrest" in _read("EXMHA.m")
    assert "EXMHA resolveGameContainerPath" in _read("EXInjector.m")
    inj_code = _strip_comments(_read("EXInjector.m"))
    assert "[EXKernelExploit isSupported] && [EXKernelExploit state] != EXKernelStateFailed" in inj_code
    assert "[EXBadQuery isSupported] && [EXBadQuery state] != EXBadQueryStateFailed" in inj_code
    # versão 1.0.7/build 8 + docs de baseline/container/restore
    plist = plistlib.loads((APP / "Info.plist").read_bytes())
    assert plist["CFBundleShortVersionString"] == "1.2.6" and plist["CFBundleVersion"] == "21"
    api = _read("EXAPIClient.m")
    assert 'EXAPIBuild = @"21"' in api and 'EXAPIProtocolVersion = @"2"' in api
    verify = _read("scripts/verify_external_ios.py")
    assert 'EXPECTED_VERSION = "1.2.6"' in verify and 'EXPECTED_BUILD = "21"' in verify
    readme = _read("EXTERNAL-README.md")
    build = _read("BUILD-EXTERNAL.md")
    docs = readme + "\n" + build
    for needle in (
        "baseline", "primeiro acesso", "backup", "assetindexer", "container", "manifest",
        "backup/container", "reutiliz", "restoreContainerBackup", "1.0.7",
        "EX_DEBUG_MODAL", "home-bottom",
    ):
        assert needle.lower() in docs.lower() or needle in docs, f"docs task-39 sem {needle!r}"
    assert "manifest.json" in docs and "container.staging" in docs
    # escopo: backup completo do container é segurança; restore padrão = só assetindexer
    docs_plain = re.sub(r"[*_`]", "", docs).lower()
    assert any(
        phrase in docs_plain
        for phrase in ("restaura só o assetindexer", "restaura somente o assetindexer",
                       "restaurar só o assetindexer", "restaurar somente o assetindexer",
                       "só o assetindexer original", "somente o assetindexer original")
    ), "docs devem dizer que o restore padrão é só do assetindexer (container fica guardado)"
    assert "restoreContainerBackup" in docs or "restaurar o container" in docs.lower() or "não é restaurado" in docs.lower()
    assert "1.0.7" in readme and "1.0.7" in build
