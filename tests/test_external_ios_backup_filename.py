"""task-72 (1.2.4/20): backup do assetindexer original + restore com nome/caminho
original; resolução segura quando o filename do servidor está desatualizado.

Caso do usuário (22/12): suspeita de que o backup do assetindexer original não
estava sendo criado e/ou o restore não devolvia o arquivo com o nome original.
A auditoria achou:
  * metadata só guardava target_path (sem original_filename/original_path);
  * apply/scan exigiam o asset.filename EXATO do servidor — se o jogo 1.135.5
    renomeou o assetindexer (hash novo), o resolve falhava (nome antigo);
  * o baseline genérico preferia o nome canônico fixo em vez do arquivo atual;
  * restore depende de target_path; se o nome mudou, TargetMissing/Divergent.

Cobertura estática (mesmo estilo dos testes de baseline/static):
1. schema 2 do metadata: original_filename + original_path; legado deriva de
   target_path; consistência validada;
2. restore usa o caminho/nome ORIGINAL do metadata, nunca o asset.filename do
   servidor; nome divergente/TargetMissing/Divergent não restauram arquivo
   errado;
3. resolução: asset.filename exato tem prioridade; ausente → fallback seguro
   só entre assetindexer* do avatar por evidência (mtime mais novo), sem
   renomear o arquivo do jogo; scan não é mais strict-exact;
4. apply: nunca snapshot de arquivo que já contém o asset (sem backup válido);
   backup antes da mutação; metadata preserva original_filename/path;
   arquivamento em update; troca de função reusa backup;
5. docs/verify.
"""
from __future__ import annotations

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


def test_metadata_schema2_original_filename_e_path_com_legado():
    inj = _read("EXInjector.m")
    hdr = _read("EXInjector.h")
    make = _function_body(inj, r"static NSDictionary \*EXMakeBaseMetadata\(")
    assert '"original_filename"' in make and '"original_path"' in make, (
        "EXMakeBaseMetadata deve gravar original_filename e original_path (schema 2)"
    )
    assert 'targetPath.lastPathComponent' in make, "original_filename deve ser o leaf do caminho original"
    assert '"schema": @2' in make
    assert '"backup_file": @"original.bin"' in make, "o nome no disco continua original.bin"
    assert "originalFilename" in hdr and "originalPath" in hdr, (
        "EXLocalApplyState deve expor originalFilename/originalPath"
    )
    # legado: metadata sem os campos novos deriva de target_path
    for name in ("EXMetaOriginalPath", "EXMetaOriginalFilename"):
        body = _function_body(inj, rf"static NSString \*_Nullable {name}\(NSDictionary \*meta\)")
        if name == "EXMetaOriginalPath":
            assert 'meta[@"original_path"]' in body and "return EXMetaTargetPath(meta);" in body
        else:
            assert 'meta[@"original_filename"]' in body and "path.lastPathComponent" in body
    valid = _function_body(inj, r"static BOOL EXMetadataIsValid\(NSDictionary \*meta\)")
    assert "EXMetaOriginalPathIsConsistent(meta)" in valid, (
        "EXMetadataIsValid deve validar original_filename × original_path"
    )
    load = _function_body(inj, r"- \(EXLocalApplyState \*\)_syncLoadLocalStateWithError:")
    assert "EXMetaOriginalPath(meta)" in load and "state.originalPath = targetPath;" in load
    assert "state.originalFilename = EXMetaOriginalFilename(meta)" in load, (
        "o estado local deve carregar o nome original do metadata"
    )


def test_restore_grava_no_caminho_e_nome_originais_nao_no_server_filename():
    inj = _read("EXInjector.m")
    restore = _strip_comments(_function_body(inj, r"- \(NSError \*\)_syncRestoreOriginalForAsset:"))
    assert "local.originalFilename" in restore and "local.originalPath" in restore, (
        "restore deve usar originalFilename/originalPath do metadata"
    )
    assert "NSString *targetPath = local.originalPath.length ? local.originalPath : local.targetPath;" in restore
    assert "![targetPath.lastPathComponent isEqualToString:originalFilename]" in restore, (
        "restore deve abortar se o nome original não conferir com o caminho salvo"
    )
    assert "não vou restaurar sobre outro arquivo" in restore
    # A escrita/verificação continuam no targetPath (que agora é o original).
    assert "EX_syncWritePath(targetPath, originalData" in restore
    assert "EX_syncReadPath(targetPath, 0" in restore
    assert "EXDigestsEqual(EXSHA1HexString(verifyData), EXSHA1HexString(originalData))" in restore
    # A seção Applied (após o switch) NÃO usa activeAsset.filename nem o nome do servidor.
    applied = restore[restore.index("NSString *originalFilename"):]
    assert "activeAsset.filename" not in applied, "restore não pode usar asset.filename do servidor"
    assert "_expectedTargetFilename" not in applied, "restore não pode usar _expectedTargetFilename"
    # Nunca renomeia/move o arquivo do jogo.
    assert not re.search(r"moveItemAtPath:\s*targetPath|rename\s*\(|replaceItemAtURL|setResourceValue.*name", restore), (
        "restore não pode renomear o arquivo do jogo"
    )
    # Log final inclui o nome original.
    assert "nome original" in restore


def test_restore_target_missing_e_divergent_nao_restauram_arquivo_errado():
    inj = _read("EXInjector.m")
    restore = _strip_comments(_function_body(inj, r"- \(NSError \*\)_syncRestoreOriginalForAsset:"))
    missing = restore[restore.index("case EXAppliedStateTargetMissing"):restore.index("case EXAppliedStateDivergent")]
    assert "local.originalFilename" in missing and "originalName" in missing
    assert "não foi encontrado no caminho salvo no backup" in missing, (
        "TargetMissing deve citar o arquivo original/nome e que nada foi alterado"
    )
    assert "toque em Ativar novamente para criar um backup do arquivo atual" in missing
    diverg = restore[restore.index("case EXAppliedStateDivergent"):restore.index("case EXAppliedStateApplied")]
    assert "local.originalFilename" in diverg
    assert "está diferente do backup original" in diverg
    assert "Não foi possível restaurar com segurança" in diverg
    assert "nada foi alterado no jogo" in diverg
    assert "return fail(" in missing and "return fail(" in diverg
    # O switch retorna antes de qualquer write; Applied é o único caso que segue.
    i_missing = restore.index("case EXAppliedStateTargetMissing")
    i_diverg = restore.index("case EXAppliedStateDivergent")
    i_write = restore.index("EX_syncWritePath(targetPath, originalData")
    assert i_missing < i_diverg < i_write


def test_resolucao_server_filename_exato_tem_prioridade():
    inj = _read("EXInjector.m")
    primary = _function_body(inj, r"- \(nullable EXTargetCandidate \*\)_syncBestCandidateInPrimaryDirectory:")
    assert "EXExpectedAssetIndexerFilename(_expectedTargetFilename)" in primary
    assert "if (wanted.length && [names containsObject:wanted])" in primary, (
        "asset.filename do servidor (quando existe no avatar) deve ter prioridade"
    )
    i_exact = primary.index("if (wanted.length && [names containsObject:wanted])")
    i_loop = primary.index("for (NSString *name in names)")
    assert i_exact < i_loop, "o candidato exato do servidor deve ser verificado antes do fallback"
    scan = _function_body(inj, r"- \(nullable EXTargetCandidate \*\)_syncScanForAssetIndexerInContainer:")
    assert "BOOL exactMatch = strictExact && EXIsExactAssetIndexerName(name, wanted);" in scan
    assert "if (exactMatch) {" in scan and "candidato EXATO encontrado no scan" in scan
    expected = _function_body(inj, r"static NSString \*EXExpectedAssetIndexerFilename\(NSString \*strictExpected\)")
    assert "return strictExpected.length ? strictExpected : nil;" in expected, (
        "sem asset.filename do servidor, não usar o nome canônico fixo como exact esperado"
    )


def test_fallback_para_assetindexer_atual_quando_server_filename_antigo():
    inj = _read("EXInjector.m")
    primary = _function_body(inj, r"- \(nullable EXTargetCandidate \*\)_syncBestCandidateInPrimaryDirectory:")
    assert "assetindexer do servidor %@ ausente na pasta principal; fallback seguro por evidencia no avatar" in primary
    assert "candidate.mtimeNs = EXStatMtimeNs(&st);" in primary, "candidatos do avatar devem carregar mtime"
    assert "candidate.mtimeNs > best.mtimeNs" in primary, (
        "entre assetindexer* do avatar, o mais recente (arquivo atual do jogo) deve ganhar"
    )
    assert "EXIsAssetIndexerName(name)" in primary
    # Não pode retornar nil só porque o nome exato do servidor não existe mais.
    early = primary[primary.index("if (wanted.length && [names containsObject:wanted])"):primary.index("EXTargetCandidate *best = nil;")]
    assert "return nil;" not in early, "filename antigo ausente não pode abortar o fallback"
    scan = _function_body(inj, r"- \(nullable EXTargetCandidate \*\)_syncScanForAssetIndexerInContainer:")
    assert "if (strictExact && !exactMatch) continue;" not in scan, "scan não pode descartar assetindexer* renomeado"
    assert "EXIsAssetIndexerName(name)" in scan
    assert "candidate.mtimeNs = EXStatMtimeNs(&st);" in scan
    locate = _function_body(inj, r"- \(BOOL\)_syncLocateTargetInContainer:\(NSString \*\)container")
    assert "fallback seguro escolheu o assetindexer atual" in locate, (
        "locate deve logar/aceitar o fallback quando o filename do servidor está ausente"
    )
    assert "não é o arquivo exato esperado" not in locate, (
        "não abortar mais quando o nome exato do servidor estiver desatualizado"
    )
    assert "if (best && !EXIsAssetIndexerName(best.path.lastPathComponent))" in locate, (
        "fallback nunca pode escolher um arquivo que não seja assetindexer*"
    )
    # O arquivo do jogo nunca é renomeado para o filename do servidor.
    assert not re.search(r"moveItemAtPath:[^\n]*targetPath|rename\s*\(|replaceItemAtURL", primary + scan + locate)


def test_apply_backup_antes_da_mutacao_preserva_original_filename_e_nunca_snapshot_injetado():
    inj = _read("EXInjector.m")
    apply = _strip_comments(_function_body(inj, r"- \(NSError \*\)_syncApplyFunction:"))
    # metadata original (baseline/apply) é preenchido a partir do caminho original resolvido
    assert "EXEnsureOriginalIdentityMetadata(metadata, targetPath)" in apply, (
        "apply deve gravar/preservar original_filename/original_path no metadata"
    )
    i_ensure = apply.index("EXEnsureOriginalIdentityMetadata(metadata, targetPath)")
    i_write = apply.index("EX_syncWritePath(targetPath, download.data")
    assert i_ensure < i_write, "metadata com nome original deve estar pronto antes do write"
    # Nunca snapshot de arquivo que já contém o asset: guarda antes do fresh backup.
    i_guard = apply.index("expectedShaHexForGuard")
    i_fresh = apply.index("_syncCreateFreshBackupForTarget:targetPath format:detectedBefore originalData:previousData")
    assert i_guard < i_fresh, "guard de arquivo já injetado deve vir antes do snapshot fresh"
    assert "previousIsInjected" in apply and "local.appliedSha1Hex" in apply, (
        "guard deve reconhecer também asset de aplicação anterior (SHA aplicado no metadata)"
    )
    assert "O arquivo atual do jogo já contém um asset injetado" in apply
    assert "não há um backup original válido para restaurar depois" in apply
    assert "O backup “original” atual é idêntico ao asset desta função" in apply, (
        "canReuse deve recusar baseline que na verdade é o próprio asset (snapshot de injetado)"
    )
    # backup é criado/validado antes do write; reuso só com backup revalidado.
    i_reuse = apply.index("if (canReuse)")
    assert "_syncReadOriginalBackupWithError:NULL" in apply[i_reuse:i_fresh]
    assert "originalData = origCheck;" in apply
    assert "originalData = previousData;" in apply
    # arquivamento (no fresh backup) acontece antes do write; swap reusa cânone.
    assert "EXArchiveBackupDirectory" in _function_body(inj, r"- \(BOOL\)_syncCreateFreshBackupForTarget:")
    assert "EXArchiveBackupDirectory" not in apply, "o arquivo do jogo não é arquivado/movido; só o backup"
    assert "reaproveitando backup original" in apply and "Backup reutilizado no apply" in apply
    # apply não renomeia o arquivo do jogo.
    assert not re.search(r"moveItemAtPath:[^\n]*targetPath|rename\s*\(|replaceItemAtURL", apply)


def test_baseline_e_update_arquivam_backup_antigo_e_criam_novo_original():
    inj = _read("EXInjector.m")
    baseline = _strip_comments(_function_body(inj, r"- \(BOOL\)_syncEnsureBaselineBackupForTarget:\(NSString \*\)targetPath\s+error:"))
    # O baseline genérico usa o targetPath resolvido (fallback por evidência), não um nome canônico fixo.
    assert "targetPath" in baseline
    assert "EXCanonicalAssetIndexerFilename" not in baseline
    # target mudou/atualização: sameTarget false → fresh backup (que arquiva o antigo antes).
    assert "sameTarget" in baseline and "_syncCreateFreshBackupForTarget:targetPath format:detected originalData:current error:&backupError" in baseline
    assert "baseline recriado (target mudou/atualizacao do jogo; backup anterior arquivado)" in baseline
    # Backup válido do mesmo target é reutilizado e NUNCA arquivado/sobrescrito.
    assert "Backup baseline reutilizado" in baseline
    assert "EXArchiveBackupDirectory" not in baseline
    # Metadata fresh registra o nome original (schema 2), então o update de nome muda original_filename.
    make = _function_body(inj, r"static NSDictionary \*EXMakeBaseMetadata\(")
    assert '"original_filename": targetPath.lastPathComponent' in make
    assert '"original_path": targetPath' in make


def test_docs_e_verify_task72():
    readme = _read("EXTERNAL-README.md")
    build = _read("BUILD-EXTERNAL.md")
    ver = _read("scripts/verify_external_ios.py")
    for needle in ("task-72", "original_filename", "original_path", "asset.filename", "fallback", "mtime"):
        assert needle in readme, f"README sem {needle!r}"
        assert needle in build, f"BUILD sem {needle!r}"
    assert "def check_backup_original_task72" in ver and "check_backup_original_task72(root, report)" in ver
    for needle in ("original_filename", "original_path", "originalPath", "originalFilename",
                   "mtimeNs", "fallback seguro", "EXEnsureOriginalIdentityMetadata"):
        assert needle in ver, f"verify sem {needle!r}"
