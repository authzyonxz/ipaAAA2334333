"""task-50: diagnóstico real da falha de escrita (campo 1.2.0/16 iOS 26.7.1).

O `wq_write` falhava com errno só no wq_log; a UI mostrava a mensagem genérica
"Não foi possível gravar o arquivo do jogo...". Cobertura estática:

1. `EXInjector.lastWriteDiagnostic` (etapa/alvo/rota/writeError/resultado/
   rollbackError) + forwarding em `EXSession` + rodapé e "Copiar diagnóstico"
   da Conta;
2. mensagens de erro de write/rollback/restore passam a incluir o Detalhe
   (errno real) sem vazar UUID/caminho do container;
3. `EX_syncWritePath`: fallback secundário MHA-C2 apenas depois de o `wq_write`
   falhar, somente se suportado e ainda não ativo, tentando ativar o container
   e escrever direto — sem mascarar o erro original; o write direto ainda é
   verificado (SHA-1/tamanho) pelo chamador;
4. o fallback não se aplica às rotas kernel/bad_query (saem antes) e não
   substitui o fix primário de write probe em WQAccess (ios26-3106).
"""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def _read(name: str) -> str:
    return (ROOT / name).read_text(encoding="utf-8", errors="replace")


def _function_body(src: str, start_marker: str) -> str:
    start = src.index(start_marker)
    end = src.index("\n}\n", start)
    return src[start:end + 3]


def test_last_write_diagnostic_api_forwarding_e_conta():
    inj_h = _read("EXInjector.h")
    inj_m = _read("EXInjector.m")
    ses_h = _read("EXSession.h")
    ses_m = _read("EXSession.m")
    acct = _read("EXAccountViewController.m")

    assert "lastWriteDiagnostic" in inj_h and "writeError=" in inj_h, (
        "EXInjector.h deve documentar lastWriteDiagnostic (writeError/etapa/rota)"
    )
    assert "lastWriteDiagnostic" in inj_m
    assert "ex_recordWriteDiagnosticForStage" in inj_m
    assert "writeError=%@" in inj_m and "resultado=%@" in inj_m
    assert "wq_write_grant_diagnostic" in inj_m and "writeGrant=%@" in inj_m, (
        "diagnóstico deve anexar o walk do wq_grant_write (write probe)"
    )
    assert "targetPath.lastPathComponent" in inj_m, "diagnóstico deve usar só o basename do alvo"
    # EXSession forwarding (Conta lê pela session, não toca EXInjector)
    assert "@property (nonatomic, copy, readonly, nullable) NSString *lastWriteDiagnostic;" in ses_h
    assert "- (NSString *)lastWriteDiagnostic" in ses_m
    assert "return [EXInjector sharedInjector].lastWriteDiagnostic;" in ses_m
    # Rodapé + "Copiar diagnóstico"
    assert "session.lastWriteDiagnostic" in acct
    assert "foot = [foot stringByAppendingFormat:@\"\\n\\n%@\", session.lastWriteDiagnostic];" in acct
    assert "[text appendFormat:@\"%@\\n\", session.lastWriteDiagnostic];" in acct


def test_apply_write_failure_diag_e_detalhe_nas_mensagens():
    inj = _read("EXInjector.m")
    apply_body = _function_body(inj, "- (NSError *)_syncApplyFunction:(EXFunctionInfo *)function token:(NSString *)token")

    assert "self.lastWriteDiagnostic = nil;" in apply_body, "apply deve limpar o diagnóstico anterior"
    assert "__block NSString *rollbackWriteError = nil;" in apply_body
    assert "rollbackWriteError = writeError.length ? writeError : @\"falha desconhecida\";" in apply_body
    assert "rollbackWriteError = @\"rollback gravou, mas a verificação SHA-1 falhou\";" in apply_body
    # Um registro por resultado (alvo intacto / rollback ok / rollback falhou)
    assert apply_body.count("[self ex_recordWriteDiagnosticForStage:@\"apply\"") == 3
    for result in ("alvo_intacto", "restaurado", "rollback_falhou"):
        assert f'result:@"{result}"' in apply_body, f"resultado {result} ausente no diagnóstico do apply"
    # Detalhe do errno real anexado às três mensagens (base preservada)
    assert apply_body.count("EXWriteFailureDetailSuffix(writeError, @\"apply\", route") == 3
    assert "rollbackError:rollbackWriteError]" in apply_body
    assert "EXWriteFailureDetailSuffix(writeError, @\"apply\", route, rollbackWriteError)" in apply_body
    for base in (
        "Não foi possível gravar o arquivo do jogo. Feche o Free Fire completamente e tente novamente.",
        "Não foi possível gravar o arquivo do jogo. O arquivo anterior foi restaurado. Feche o Free Fire e tente novamente.",
        "Não foi possível gravar o arquivo do jogo e a restauração automática falhou. ",
    ):
        assert base in apply_body, f"mensagem base do apply alterada/removida: {base[:40]}"
    # O log original (com o erro real) continua existindo.
    assert "wq_log(@\"EXTERNAL: wq_write falhou em %@: %@\", targetPath, writeError ?: @\"?\");" in apply_body


def test_restore_write_failure_diag_e_detalhe_nas_mensagens():
    inj = _read("EXInjector.m")
    body = _function_body(inj, "- (NSError *)_syncRestoreOriginalForAsset:(nullable EXAssetInfo *)activeAsset")

    assert "self.lastWriteDiagnostic = nil;" in body, "restore deve limpar o diagnóstico anterior"
    assert "__block NSString *rollbackWriteError = nil;" in body
    assert "rollbackWriteError = @\"rollback do restore gravou, mas a verificação SHA-1 falhou\";" in body
    assert body.count("[self ex_recordWriteDiagnosticForStage:@\"restore\"") == 3
    for result in ("alvo_intacto", "estado_anterior_mantido", "rollback_falhou"):
        assert f'result:@"{result}"' in body, f"resultado {result} ausente no diagnóstico do restore"
    assert body.count("EXWriteFailureDetailSuffix(writeError, @\"restore\", route") == 3
    assert "EXWriteFailureDetailSuffix(writeError, @\"restore\", route, rollbackWriteError)" in body
    for base in (
        "Não foi possível restaurar o arquivo original. O arquivo do jogo continua com o asset atual. ",
        "Não foi possível restaurar o arquivo original; o estado anterior foi mantido. ",
        "Não foi possível restaurar o arquivo original e o estado anterior não pôde ser confirmado. ",
    ):
        assert base in body, f"mensagem base do restore alterada/removida: {base[:40]}"


def test_detalhe_do_erro_usa_errno_sem_uuid_ou_caminho_completo():
    inj = _read("EXInjector.m")
    helper = _function_body(inj, "static NSString *EXWriteFailureDetailSuffix(NSString *writeError, NSString *stage,")
    assert "Detalhe: %@" in helper
    assert "etapa=%@; rota=%@" in helper
    assert "writeError.length ? writeError" in helper
    assert "targetPath" not in helper, "detalhe do erro não deve receber o caminho completo do container"
    # Diagnóstico usa só o leaf; nenhuma linha nova de write expõe o targetPath inteiro.
    diag = _function_body(inj, "- (NSString *)ex_recordWriteDiagnosticForStage:(NSString *)stage")
    assert "targetPath.lastPathComponent" in diag
    assert "@\"write: etapa=%@ alvo=%@ rota=%@ writeError=%@ resultado=%@\"" in diag
    assert "rollbackError=%@" in diag
    assert "writeError.length ? writeError : @\"?\"" in diag
    assert "wq_write_grant_diagnostic()" in diag
    assert "writeGrant=%@" in diag


def test_sync_write_path_tenta_mha_so_depois_do_wq_write_e_sem_mascarar():
    inj = _read("EXInjector.m")
    body = _function_body(inj, "static BOOL EX_syncWritePath(NSString *path, NSData *data, NSString *_Nullable *_Nullable errorText)")

    # Rotas diretas saem antes e não entram no fallback MHA-C2.
    i_kernel = body.index("if ([EXKernelExploit isActive])")
    i_badquery = body.index("if ([EXBadQuery isActive])")
    i_wq = body.index("if (wq_write(path, data, &primaryError)) return YES;")
    i_mha = body.index("if ([EXMHA isSupported] && ![EXMHA isActive])")
    i_resolve = body.index("NSString *mhaContainer = [EXMHA resolveGameContainerPath];")
    i_direct = body.index("if ([data writeToFile:path options:0 error:&error])", i_resolve)
    assert i_kernel < i_badquery < i_wq < i_mha < i_resolve < i_direct, (
        "ordem esperada: kernel/bad_query → wq_write → fallback MHA-C2 → resolve → escrita direta"
    )
    # Condição: só quando suportado e ainda não ativo.
    assert "[EXMHA isSupported] && ![EXMHA isActive]" in body
    # Só retorna YES depois de a escrita direta ter sucesso.
    direct_seg = body[i_direct:i_direct + 260]
    assert "return YES;" in direct_seg
    # O erro original (wq_write) sempre acompanha o erro do fallback (não mascara).
    assert "primaryError ?: @\"wq_write falhou\"" in body
    assert "fallback MHA-C2: %@" in body
    assert "fallback MHA-C2 não ativou o container" in body
    assert "EXTERNAL: wq_write falhou (%@); fallback MHA-C2 ativou=%@" in body
    # MHA já ativo (ou path-only): mantém os dois erros (direto + wq_write).
    assert "directError" in body and "@\"%@; wq_write: %@\"" in body
    # O fallback não deve retornar sucesso sem o write direto.
    assert "if ([EXMHA isActive] && mhaContainer.length)" in body
    assert "@\"dados acima do limite de 256 MiB\"" in body
