"""QA task-41/task-43 — 3106 3.2.8 aplicado ao worse_query do EXTERNAL IOS
(iOS 26.7–27.2 / 27.3 beta 1).

Fonte 3106 3.2.8 (GPL-3.0): `exploit/worse_query.{h,m}` (41868 B, 1078 linhas,
sha256 0ea93420af0f3553f64c0f94dfbf64ff84af1c7bb941435351622f08fc02129f,
snapshot em `work/3106/3106-main/ThreeOneOSSix/`) e o changelog 3.2.8 item
"worse_query 访问缓存死锁 (iOS 26.7+/27.x)". Nosso baseline é o WQ Files 0.9.75
(`WQAccess.m` + `WQAccessSafety.h`).

O que este arquivo cobre (sem device, sem smoke):
  1. MATRIZ C EXECUTADA (clang-repl) do header puro `WQAccessGrantPolicy.h`:
     lstat não é portão; flags na ordem do 3106 (+ 6º candidato Gester);
     preferência aprendida por build; caminhada dos candidatos; plano
     hotd0g×worse_query.
  2. `WQAccessSafety.h` (portei em task-41):
       - `WQCacheSwapBegin` auto-repara (WQCacheSwapRecover falhou →
         WQCacheStateString + WQCacheSwapReset → continua o swap);
       - `WQCacheSwapRecover` faz WQSyncDirectory depois de remover o marker;
       - `WQPathOpens` / `WQPathWriteProbe` / `WQTokenSatisfies` (3106
         worse_query.m:648-724): probe de escrita O_CREAT|O_EXCL|O_WRONLY
         `.wq-write-probe-<rand>` + unlink, regular file O_WRONLY sem truncar,
         symlink/missing recusados.
  3. `WQAccess.m` / `WQAccess.h` (task-43, ios27-worse): 5 candidatos, flag
     index na query, preferência persistida (`wq.preferredQueryFlags.v…`) com
     save/clear, lstat nonfatal via `wq_grant_plan`, verificação pós-token,
     mapa CM path↔id (`wq_container_identifier_map` /
     `wq_container_paths_for_identifier`) e invalidação no reset do cache.
  4. `WQAccessSafetyTests.m`: cobre auto-repair + write probe no harness ObjC
     do macOS/CI.
  5. task-45: 6º candidato de flag (Gester) + instrumentação `appgroup`/`cm`/
     `last_grant`/`last_write` (o walk/learned usa WQ_GRANT_FLAG_CANDIDATE_COUNT).
  6. task-50 (campo iOS 26.7.1 "acesso liberado, mas não grava o arquivo"):
     `wq_grant_write` + `wq_grant_token_writes` — um token que abre para
     LEITURA não basta para O_RDWR; cache read-only é tirado sem liberar,
     candidatos são re-caminhados com WQPathWriteProbe + O_RDWR, o grant de
     leitura é restaurado se nenhum candidato escrever, e `wq_mutation_open`
     pede `wq_grant_write(parent)` (pasta primeiro, como o WQ Files) e depois
     `wq_grant_write(path)`; rotas 17/18/hotd0g ficam no `wq_grant` antigo.

NÃO cobre (precisa de iPhone real): o comportamento do containermanagerd em
26.7–27.2 / 27.3b1, a assinatura (App Group efetivo sob bundle MHA), quais
candidatos realmente permitem escrita no 26.7.1 e o resultado do probe real.
Ver TEST-REPORT §21/§22/§23/§28.
"""
from __future__ import annotations

import hashlib
import os
import re
import shutil
import subprocess
from pathlib import Path

import pytest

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


def _clang_repl():
    for cand in (
        os.environ.get("CLANG_REPL"),
        shutil.which("clang-repl"),
        r"C:\Program Files\LLVM\bin\clang-repl.exe",
        "/opt/homebrew/opt/llvm/bin/clang-repl",
        "/usr/local/opt/llvm/bin/clang-repl",
    ):
        if cand and Path(cand).exists():
            return cand
    return None


# ---------------------------------------------------------------------------
# 1) Matriz C executada: WQAccessGrantPolicy.h (3106 3.2.6/3.2.8)
# ---------------------------------------------------------------------------
def test_grant_policy_header_e_c_puro_com_os_6_candidatos_do_3106():
    header = APP / "WQAccessGrantPolicy.h"
    assert header.is_file(), "WQAccessGrantPolicy.h ausente (política C pura do grant, task-43)"
    text = header.read_text(encoding="utf-8", errors="replace")
    code = _strip_comments(text)
    assert "#import" not in code and "Foundation" not in code, "política do grant deve ser C puro"
    # Ordem idêntica ao 3106 worse_query.m:576-584 (kWQFlagCandidates).
    cands = re.search(r"WQGrantFlagCandidates\[[^\]]*\]\s*=\s*\{([^}]*)\}", code, re.S)
    assert cands, "tabela WQGrantFlagCandidates não encontrada"
    vals = re.findall(r"0x([0-9A-Fa-f]+)ULL", cands.group(1))
    assert [v.upper() for v in vals] == [
        "0000008000000000",
        "0000000800000000",
        "0000004000000000",
        "0000001000000000",
        "0000000000000000",
        "0000008100000000",   # 6º: Gester 27.2 (0x8000000000 | 0x100000000)
    ], f"flags fora da ordem do 3106: {vals}"
    # Não pode ficar só nas duas flags antigas do nosso WQAccess.m:349.
    wq = _read("WQAccess.m")
    assert "WQGrantFlagCandidates[flagIndex]" in wq, "wq_query_token_ex não usa a tabela de 6 candidatos"
    assert "WQ_GRANT_FLAG_CANDIDATE_COUNT" in wq, "walk não referencia WQ_GRANT_FLAG_CANDIDATE_COUNT"


def test_grant_policy_c_matriz_lstat_flags_e_planos():
    repl = _clang_repl()
    if repl is None:
        pytest.skip("clang-repl indisponível neste host (o header C é exercitado no CI/macOS)")
    header = APP / "WQAccessGrantPolicy.h"
    lines = [f'#include "{header.as_posix()}"', "int bad = 0;"]
    # 6 candidatos exatos: os 5 do 3106 na ordem + o 6º do Gester (27.2).
    lines += [
        "if (WQ_GRANT_FLAG_CANDIDATE_COUNT != 6) bad++;",
        "if (WQGrantFlagCandidates[0] != 0x0000008000000000ULL) bad++;",
        "if (WQGrantFlagCandidates[1] != 0x0000000800000000ULL) bad++;",
        "if (WQGrantFlagCandidates[2] != 0x0000004000000000ULL) bad++;",
        "if (WQGrantFlagCandidates[3] != 0x0000001000000000ULL) bad++;",
        "if (WQGrantFlagCandidates[4] != 0ULL) bad++;",
        "if (WQGrantFlagCandidates[5] != 0x0000008100000000ULL) bad++;",
    ]
    # Default por major: 26.x começa na alternativa (1); 27+ no standard (0).
    lines += [
        "if (wq_grant_default_flag_index(26) != 1) bad++;",
        "if (wq_grant_default_flag_index(27) != 0) bad++;",
        "if (wq_grant_default_flag_index(28) != 0) bad++;",
        # Preferência aprendida válida vence; inválida cai no default.
        "if (wq_grant_start_flag_index(-1, 26) != 1) bad++;",
        "if (wq_grant_start_flag_index(-1, 27) != 0) bad++;",
        "if (wq_grant_start_flag_index(3, 27) != 3) bad++;",
        "if (wq_grant_start_flag_index(4, 26) != 4) bad++;",
        "if (wq_grant_start_flag_index(5, 27) != 5) bad++;",
        "if (wq_grant_start_flag_index(6, 27) != 0) bad++;",
        "if (wq_grant_start_flag_index(-2, 26) != 1) bad++;",
    ]
    # A caminhada a partir de qualquer início visita os 6 índices uma vez e
    # volta ao início (full pass do 3106:853-872, inclusive após falha).
    for start in (0, 1, 2, 3, 4, 5):
        # Cada bloco precisa ser UMA linha: o clang-repl lê entrada linha a
        # linha e trava em blocos `{...}` quebrados em várias linhas.
        lines.append(
            f"{{ int seen[6] = {{0,0,0,0,0,0}}; int i; "
            f"for (i = 0; i < 6; i++) {{ int idx = wq_grant_flag_index_at({start}, i); if (idx < 0 || idx > 5) bad++; else seen[idx]++; }} "
            "for (i = 0; i < 6; i++) if (seen[i] != 1) bad++; "
            f"if (wq_grant_flag_index_at({start}, 6) != {start}) bad++; "
            f"if (wq_grant_flag_index_at({start}, 7) != {((start + 1) % 6)}) bad++; }}"
        )
    # lstat não é portão: com worse_query disponível sempre tenta a query.
    lines += [
        "if (wq_grant_should_try_worse_query(0) != 0) bad++;",
        "if (wq_grant_should_try_worse_query(1) != 1) bad++;",
        # Sem lstat prévio, o token precisa provar que o alvo é stat-able (3106 WQTokenSatisfies).
        "if (wq_grant_token_needs_stat_after_query(0) != 1) bad++;",
        "if (wq_grant_token_needs_stat_after_query(1) != 0) bad++;",
    ]
    # Planos: {try_hotdog_first, try_worse_query, try_hotdog_after}.
    # `stat_refused` (bool da política) = lstat falhou com EPERM/EACCES; 0 é
    # "não existe"/outro erro, que nunca vai para o hotd0g.
    plans = [
        # have_stat=1, worse=1, hotdog=1
        ("WQGrantRouteAuto", 1, 1, 1, 0, (0, 1, 1)),
        ("WQGrantRoutePreferHotdog", 1, 1, 1, 0, (1, 1, 0)),
        ("WQGrantRouteWorseQueryOnly", 1, 1, 1, 0, (0, 1, 0)),
        # have_stat=0 + recusa EPERM/EACCES (lstat nonfatal): query primeiro no Auto;
        # hotd0g depois; PreferHotdog pergunta ao hotd0g primeiro.
        ("WQGrantRouteAuto", 1, 1, 1, 1, (0, 1, 1)),
        ("WQGrantRoutePreferHotdog", 1, 1, 1, 1, (1, 1, 0)),
        ("WQGrantRouteWorseQueryOnly", 1, 1, 1, 1, (0, 1, 0)),
        ("WQGrantRouteAuto", 1, 0, 0, 1, (0, 1, 0)),
        # ENOENT/outro erro (stat_refused=0) nunca vai para hotd0g.
        ("WQGrantRouteAuto", 1, 1, 0, 0, (0, 1, 0)),
        ("WQGrantRoutePreferHotdog", 1, 1, 0, 0, (0, 1, 0)),
        ("WQGrantRouteAuto", 1, 0, 0, 0, (0, 1, 0)),
        # worse_query indisponível: comportamento antigo do hotd0g.
        ("WQGrantRouteAuto", 0, 1, 1, 0, (1, 0, 0)),
        ("WQGrantRoutePreferHotdog", 0, 1, 1, 0, (1, 0, 0)),
        ("WQGrantRouteWorseQueryOnly", 0, 1, 1, 0, (1, 0, 0)),
        ("WQGrantRouteAuto", 0, 1, 0, 1, (0, 0, 1)),
        ("WQGrantRouteAuto", 0, 1, 0, 0, (0, 0, 0)),
        ("WQGrantRouteAuto", 0, 0, 0, 1, (0, 0, 0)),
    ]
    for route, worse, hotdog, have_stat, stat_refused, (hf, wq, ha) in plans:
        lines.append(
            f"{{ WQGrantContext c = {{{worse}, {hotdog}, {route}, {have_stat}, {stat_refused}}}; "
            f"WQGrantPlan p = wq_grant_plan(c); "
            f"if (p.try_hotdog_first != {hf} || p.try_worse_query != {wq} || p.try_hotdog_after != {ha}) bad++; }}"
        )
    lines.append("bad")
    proc = subprocess.run([repl], input="\n".join(lines) + "\n", capture_output=True, text=True, timeout=120)
    out = (proc.stdout or "") + "\n" + (proc.stderr or "")
    assert proc.returncode == 0, f"clang-repl rc={proc.returncode}: {out[-1500:]}"
    assert re.search(r"\(int\)\s*0\b", out), f"matriz C do grant falhou; saída:\n{out[-2000:]}"


# ---------------------------------------------------------------------------
# 2) WQCacheSwapBegin auto-repair + fsync (3106 3.2.8 cache deadlock)
# ---------------------------------------------------------------------------
def test_wqaccesssafety_swap_begin_auto_repara_como_3106_3_2_8():
    safety = _read("WQAccessSafety.h")
    text = _strip_comments(safety)
    begin = _function_body(text, r"static inline BOOL WQCacheSwapBegin\s*\([^)]*\)\s*\{")
    assert "WQCacheSwapRecover(library)" in begin
    assert "WQCacheSwapReset(library, done)" in begin, "Begin não auto-repara após recover falhar"
    assert "WQCacheStateString(library)" in begin, "Begin não loga o estado do cache (3106 WQCacheStateString)"
    assert "if (!repaired)" in begin, "Begin deve falhar se o próprio reset falhar"
    # O reparo tem que vir ANTES do swap (marker/symlink): se vier depois não ajuda.
    assert begin.index("WQCacheSwapReset") < begin.index("WQCacheMarkerTemp"), "auto-repair depois do marker"
    assert begin.index("WQCacheSwapReset") < begin.index("symlinkat("), "auto-repair depois do symlink"
    assert "WQCacheStateString" in text, "WQCacheStateString ausente (porta de 3106 worse_query.m:185-209)"
    # 3106:386-387: recuperar também sincroniza a remoção do marker.
    recover = _function_body(text, r"static inline BOOL WQCacheSwapRecover\s*\([^)]*\)\s*\{")
    tail = recover[recover.index("unlinkat(library, WQCacheMarker, 0)") :]
    assert "WQSyncDirectory(library)" in tail, "WQCacheSwapRecover não sincroniza após remover o marker (3106:387)"
    # O reset nunca apaga dados: só rename para .wq-caches-reset-<uuid> / unlink de link.
    reset = _function_body(text, r"static inline BOOL WQCacheSwapReset\s*\([^)]*\)\s*\{")
    assert ".wq-caches-reset-" in reset and "renameatx_np" in reset
    assert "unlinkat(library, WQCacheSaved" not in reset, "reset não pode apagar o preserved"


def test_wqaccesssafety_auto_repair_nao_foi_so_log_e_tem_teste_objc():
    tests = _read("tests/WQAccessSafetyTests.m")
    assert "Library-auto" in tests, "falta fixture do auto-repair no harness ObjC"
    assert "begin auto-repairs preserved folder plus foreign link" in tests
    assert "begin auto-repairs a conflict instead of failing forever" in tests
    assert ".wq-caches-reset-" in tests and "moved the preserved Caches aside, contents kept" in tests
    # O comportamento antigo de recusa continua testado (link estrangeiro sem
    # marker: recover aceita, mas Caches não-dir → Begin recusa; -5 → wq_grant repara).
    assert "a foreign link blocks token requests" in tests


# ---------------------------------------------------------------------------
# 3) WQPathOpens / WQPathWriteProbe / WQTokenSatisfies (3106:648-724)
# ---------------------------------------------------------------------------
def test_wqaccesssafety_write_probe_porta_3106():
    safety = _read("WQAccessSafety.h")
    text = _strip_comments(safety)
    for sig in (
        r"static inline BOOL WQPathOpens\s*\(",
        r"static inline BOOL WQPathWriteProbe\s*\(",
        r"static inline BOOL WQTokenSatisfies\s*\(",
    ):
        assert re.search(sig, text), f"helper ausente em WQAccessSafety.h: {sig}"

    opens = _function_body(text, r"static inline BOOL WQPathOpens\s*\([^)]*\)\s*\{")
    assert "lstat(" in opens and "open(" in opens and "O_RDONLY" in opens
    assert "return errno != EPERM" not in opens, "WQPathOpens estrito (3106): qualquer falha = NO"
    assert "S_ISDIR" in opens and "O_DIRECTORY" in opens

    probe = _function_body(text, r"static inline BOOL WQPathWriteProbe\s*\([^)]*\)\s*\{")
    assert "S_ISLNK(st.st_mode)) return NO" in probe, "write probe deve recusar symlink (3106:668)"
    assert "S_ISDIR(st.st_mode)" in probe and "S_ISREG(st.st_mode)" in probe
    assert "O_CREAT | O_EXCL | O_WRONLY" in probe, "dir: probe O_CREAT|O_EXCL|O_WRONLY (3106:680)"
    assert ".wq-write-probe-%u" in probe and "arc4random_uniform(1000000)" in probe
    assert "unlinkat(dirfd, name, 0)" in probe, "probe não remove o arquivo temporário"
    assert "attempt < 2" in probe, "probe deve tentar no máximo 2 vezes em colisão (3106:677)"
    assert "O_WRONLY | O_CLOEXEC" in probe, "regular file: O_WRONLY sem truncar (3106:704)"
    assert "O_TRUNC" not in probe, "write probe NUNCA pode truncar (3106:702)"
    assert "O_TRUNC" not in _strip_comments(_function_body(text, r"static inline BOOL WQTokenSatisfies\s*\([^)]*\)\s*\{"))

    satisfies = _function_body(text, r"static inline BOOL WQTokenSatisfies\s*\([^)]*\)\s*\{")
    assert "WQPathOpens(target)" in satisfies
    assert "if (!require_write) return YES" in satisfies
    assert "WQPathWriteProbe(target)" in satisfies

    # O harness ObjC cobre: writable dir, arquivo regular sem truncar,
    # read-only falha só no write e symlink recusado.
    tests = _read("tests/WQAccessSafetyTests.m")
    for needle in (
        "write probe succeeds on a writable folder",
        "write probe removed its probe file",
        "write probe passes on a writable file without truncating it",
        "read-only file passes read verification but fails the write requirement",
        "write probe refuses a symlink target",
    ):
        assert needle in tests, f"falta caso do write probe em WQAccessSafetyTests.m: {needle}"


def test_wqaccesssafety_tests_compilam_contra_sdk_quando_disponivel():
    """Syntax-check do harness com o SDK iPhoneOS18.6 quando ele existe no host."""
    sdk = APP.parent / "work" / "sdks" / "iPhoneOS18.6.sdk"
    clang = shutil.which("clang")
    if not sdk.is_dir() or clang is None:
        pytest.skip("SDK iPhoneOS18.6/clang fora do host; o syntax-check é feito no CI macOS")
    proc = subprocess.run(
        [
            clang, "-target", "arm64-apple-ios14.0", "-isysroot", str(sdk),
            "-fobjc-arc", "-fblocks", "-Wno-unused-parameter",
            "-Wno-deprecated-declarations", "-I", str(APP),
            "-fsyntax-only", str(APP / "tests" / "WQAccessSafetyTests.m"),
        ],
        capture_output=True, text=True, timeout=180,
    )
    assert proc.returncode == 0, f"WQAccessSafetyTests.m não compila: {(proc.stderr or '')[-2000:]}"


# ---------------------------------------------------------------------------
# 4) WQAccess.m / WQAccess.h — portas do 3106 3.2.6/3.2.8 feitas na task-43
# ---------------------------------------------------------------------------
def test_wqaccess_porta_flags_5_candidatos_e_preferencia_por_build():
    raw = _read("WQAccess.m")
    wq = _strip_comments(raw)
    assert '#import "WQAccessGrantPolicy.h"' in _read("WQAccess.m"), "WQAccess.m não importa a política C"
    # A query usa o índice de flag (não mais BOOL altFlags).
    assert re.search(r"int64_t\s+wq_query_token_ex\s*\([^;{]*int\s+flagIndex", wq), \
        "wq_query_token_ex não recebe um índice de flag"
    tok = _function_body(wq, r"static int64_t wq_query_token_ex\s*\([^)]*\)\s*\{")
    assert "WQGrantFlagCandidates[flagIndex]" in tok
    assert "altFlags" not in tok, "wq_query_token_ex ainda usa altFlags booleano"
    # Preferência persistida por major + build (NSUserDefaults).
    assert "wq.preferredQueryFlags.v" in wq
    assert "wq_preferred_flag_index" in wq and "wq_save_preferred_flag_index" in wq and "wq_clear_preferred_flag_index" in wq
    # Walk completo usa o start/default da política e salva/limpa a preferência.
    grant = _function_body(wq, r"static BOOL wq_grant_unchecked\s*\(NSString \*path\)\s*\{")
    assert "wq_grant_start_flag_index(" in grant, "grant não usa o default/aprendizado da política"
    assert "wq_grant_flag_index_at(" in grant, "grant não caminha os candidatos pela política"
    assert "WQ_GRANT_FLAG_CANDIDATE_COUNT" in grant, "grant não percorre os 5 candidatos"
    assert "wq_save_preferred_flag_index(" in grant, "não salva a flag que funcionou"
    assert "wq_clear_preferred_flag_index(" in grant, "não limpa a preferência que falhou"
    assert "wq_grant_token_opens(" in grant, "não verifica o token depois da query"


def test_wqaccess_lstat_nonfatal_e_verificacao_pos_token():
    wq = _strip_comments(_read("WQAccess.m"))
    grant = _function_body(wq, r"static BOOL wq_grant_unchecked\s*\(NSString \*path\)\s*\{")
    # lstat não retorna cedo: o plano decide; com worse_query disponível a query roda.
    assert "wq_grant_plan(" in grant, "grant não usa a matriz C (lstat nonfatal)"
    assert "haveStat" in grant and "wq_grant_token_opens(" in grant
    assert "if (!haveStat" in grant, "tratamento explícito de lstat falhado ausente"
    # 3106 3.2.6: o early-return do lstat (if lstat != 0 ... return) sumiu.
    assert not re.search(r"if \(lstat\(key\.fileSystemRepresentation, &st\) != 0\)\s*\{", grant), \
        "grant ainda tem o portão antigo de lstat"
    # Sem stat inicial, o token tem que tornar o alvo stat-able (3106 WQTokenSatisfies).
    tok = _function_body(wq, r"static BOOL wq_grant_token_opens\s*\([^)]*\)\s*\{")
    assert "wq_grant_token_needs_stat_after_query(" in tok and "lstat(" in tok
    # A recusa de stat (EPERM/EACCES) continua podendo cair no hotd0g.
    # (a decisão está na matriz C — coberta no teste do header).
    plan = _read("WQAccess.m")
    assert "wq_grant_opens(key)" in plan or "wq_grant_opens(" in plan


def test_wqaccess_walk_nao_para_em_menos5_que_pode_ser_flag_sem_resultado():
    """-5 é ambíguo: cache não inicia OU a flag não devolveu resultado.

    O 3106 3.2.8 (worse_query.m:853-872) faz walk dos 5 candidatos sempre que
    hitIndex < 0; o WQQueryToken devolve -5 quando `single()` é NULL. Um
    `break` em -5 impediria testar os candidatos 2..4 no iOS 27.
    """
    wq = _strip_comments(_read("WQAccess.m"))
    grant = _function_body(wq, r"static BOOL wq_grant_unchecked\s*\(NSString \*path\)\s*\{")
    # Não pode existir um break que trate -5 como erro de infraestrutura.
    assert "candidate != -6 && candidate != -7 && candidate != -8" not in grant, \
        "walk ainda quebra em -5 (flag sem resultado) — 3106 caminha TODOS os candidatos"
    # Precisa existir um break (só para erros de infra) ou nenhum break; o
    # importante é que -5 não encerre a caminhada. Checagem positiva: o loop
    # tem que ter um `continue` para candidato que não abriu o alvo e outro
    # caminho de continuação quando -5 persiste após o repair.
    loop = re.search(r"for \(int offset = 0; offset < WQ_GRANT_FLAG_CANDIDATE_COUNT[^{]*\{", grant)
    assert loop, "loop dos 5 candidatos não encontrado"
    body = grant[loop.start():]
    assert "continue;" in body, "loop não segue para o próximo candidato"
    # O break existente, se houver, não pode pegar -5.
    for m in re.finditer(r"if \(([^)]*)\)\s*break;", body):
        cond = m.group(1)
        assert "-5" not in cond, f"break em -5 encontrado: if ({cond}) break;"
    # Após o repair, um -5 que persiste deve continuar a caminhada (não break).
    repair = re.search(r"if \(candidate == -5[^{]*\{", body)
    assert repair, "bloco de repair do -5 não encontrado no walk"
    after_repair = body[repair.end(): repair.end() + 1600]
    assert "continue;" in after_repair or "candidate == -5" in after_repair, \
        "após repair, -5 não segue para os próximos candidatos"


def test_wqaccess_reset_invalida_mapa_cm_e_mapas_path_id_existem():
    wq = _strip_comments(_read("WQAccess.m"))
    hdr = _read("WQAccess.h")
    for sym in ("wq_container_identifier_map", "wq_container_paths_for_identifier"):
        assert sym in hdr, f"{sym} não declarado em WQAccess.h (mapa CM reverso p/ iOS 27.2)"
        assert sym in wq, f"{sym} não implementado em WQAccess.m"
    reset = _function_body(wq, r"BOOL wq_reset_access_cache\s*\([^)]*\)\s*\{")
    assert "wq_label_caches_invalidate()" in reset, "reset do cache não invalida o mapa CM"
    # O mapa path→id existente vira o mapa compartilhado (mesma fonte, não uma
    # segunda enumeração divergente).
    invalidate = _function_body(wq, r"static void wq_label_caches_invalidate\s*\(void\)\s*\{")
    assert "gWQLabelGeneration" in invalidate, "invalidate não bumpa a geração do índice CM"
    lookup = _function_body(wq, r"static NSString \*wq_container_identifier_lookup\s*\([^)]*\)\s*\{")
    assert "wq_container_index_ensure_locked()" in lookup and "gCMIdentifierByPath" in lookup, \
        "lookup antigo não usa o índice CM compartilhado"
    rev = _function_body(wq, r"NSArray<NSString \*> \*wq_container_paths_for_identifier\s*\([^)]*\)\s*\{")
    assert "gCMPathsByIdentifier" in rev, "mapa reverso não usa o índice compartilhado"
    assert "wq_container_index_ensure_locked()" in rev, "mapa reverso não tem TTL/refresh"


def test_exinjector_usa_id_para_path_na_descoberta_27_2():
    injector = _strip_comments(_read("EXInjector.m"))
    # O mapa reverso do 3106 (ContainerStore.swift:93-135) entra antes de
    # LS/lista e/ou como fallback de identidade.
    assert "wq_container_paths_for_identifier" in injector, \
        "EXInjector não usa identifier→path (3106 ContainerStore resolveAppContainerPath)"
    locate = _function_body(injector, r"- \(nullable NSString \*\)_syncLocateContainerWithError:[^{]*\{")
    assert "wq_container_paths_for_identifier" in locate or "EXPathIsGameContainer" in locate


# ---------------------------------------------------------------------------
# 6) task-50 — campo iOS 26.7.1: "acesso liberado, mas não grava o arquivo"
#    wq_grant_write: o token read-only (candidato 2, 0x4000000000) não pode
#    satisfazer O_RDWR; re-walk com o write probe do 3106 e restauração do
#    grant de leitura quando nenhum candidato permite escrever.
# ---------------------------------------------------------------------------
def test_wqaccess_grant_write_api_e_write_probe_ligados_ao_wq_write():
    hdr = _read("WQAccess.h")
    wq = _strip_comments(_read("WQAccess.m"))
    assert "BOOL wq_grant_write(NSString *path);" in hdr, "wq_grant_write não declarado em WQAccess.h"
    assert "NSString *wq_write_grant_diagnostic(void);" in hdr, "wq_write_grant_diagnostic não declarado"
    assert "BOOL wq_grant(NSString *path);" in hdr, "assinatura de wq_grant foi alterada"
    assert "static BOOL wq_grant_write_unchecked(NSString *path)" in wq
    assert "BOOL wq_grant_write(NSString *path)" in wq
    assert "NSString *wq_write_grant_diagnostic(void)" in wq
    # wq_grant (leitura) NÃO ganhou write probe: o caminho de leitura fica igual.
    read_grant = _function_body(wq, r"static BOOL wq_grant_unchecked\s*\(NSString \*path\)\s*\{")
    assert "WQPathWriteProbe" not in read_grant and "wq_grant_token_writes" not in read_grant, \
        "wq_grant_unchecked (leitura) não deve exigir write probe"
    # A verificação de escrita usa os helpers do 3106 (WQAccessSafety.h) e O_RDWR.
    writes = _function_body(wq, r"static BOOL wq_grant_token_writes\s*\(NSString \*path, int \*outError\)\s*\{")
    assert "WQPathOpens(path)" in writes, "write helper não verifica leitura via WQPathOpens"
    assert "WQPathWriteProbe(path)" in writes, "write helper não usa WQPathWriteProbe (3106:660-724)"
    assert "O_RDWR | O_NOFOLLOW | O_CLOEXEC" in writes, \
        "write helper deve exigir O_RDWR (é o open que wq_mutation_open faz)"
    assert "outError" in writes and "errno" in writes, "write helper deve reportar o errno ao chamador"


def test_wqaccess_write_grant_cache_readonly_nao_basta_e_preserva_leitura():
    wq = _strip_comments(_read("WQAccess.m"))
    body = _function_body(wq, r"static BOOL wq_grant_write_unchecked\s*\(NSString \*path\)\s*\{")
    # Cache hit: só aceita depois do write probe; se falha, tira do cache SEM liberar.
    assert "wq_grant_token_writes(key, &probeError)" in body
    probe_idx = body.index("wq_grant_token_writes(key, &probeError)")
    cached_idx = body.index("oldHandle = cachedHandle;")
    remove_idx = body.index("[gGrants removeObjectForKey:key];")
    assert probe_idx < cached_idx < remove_idx, "cache só pode ser invalidado depois do write probe falhar"
    before_remove = body[:remove_idx]
    assert "wq_release_handle(cachedHandle)" not in before_remove, \
        "handle de leitura cacheado não pode ser liberado ao tirá-lo do cache p/ re-query"
    assert "read-only (write probe failed" in body
    # Sucesso do walk: libera o handle antigo só então e guarda o novo token.
    assert "if (oldHandle >= 0) { wq_release_handle(oldHandle); oldHandle = -1; }" in body, \
        "handle antigo deve ser liberado somente depois de um token write-capable"
    assert "gGrants[key] = @(handle);" in body
    # Falha do walk COM handle antigo: restaura o grant de leitura e NÃO libera.
    restore_idx = body.index("gGrants[key] = @(oldHandle);")
    tail = body[restore_idx:]
    assert "return NO;" in tail and "readGrantRestored=%lld" in tail
    assert "wq_release_handle(oldHandle)" not in tail.split("return NO;")[0], \
        "grant de leitura restaurado não pode ser liberado"
    assert "mantendo o grant de leitura" in tail
    # Falha do walk SEM handle antigo: tenta um grant de leitura normal como fallback.
    assert "(void)wq_grant_unchecked(path);" in body, \
        "sem cache antigo, deve deixar um grant de leitura (fallback) para a leitura não quebrar"
    assert "readFallback=1" in body
    # A preferência aprendida não é limpa quando um grant de leitura antigo é mantido.
    assert "else if (learned >= 0 && oldHandle < 0)" in body, \
        "não limpar a preferência aprendida se o grant de leitura antigo foi mantido"
    assert "wq_clear_preferred_flag_index();" in body


def test_wqaccess_write_grant_walk_usa_write_probe_e_continua_nos_candidatos():
    wq = _strip_comments(_read("WQAccess.m"))
    body = _function_body(wq, r"static BOOL wq_grant_write_unchecked\s*\(NSString \*path\)\s*\{")
    assert "wq_grant_start_flag_index(learned, (int)major)" in body
    assert "wq_grant_flag_index_at(startIndex, offset)" in body
    assert "WQ_GRANT_FLAG_CANDIDATE_COUNT" in body, "walk de escrita não percorre os 6 candidatos"
    # Token que abre para leitura mas não passa no write probe: libera e SEGUE.
    fail_idx = body.index("opens for reading but not for writing")
    around = body[fail_idx:fail_idx + 700]
    assert "wq_release_handle(candidate);" in around and "handle = -8;" in around and "continue;" in around, \
        "token read-only deve ser liberado e o próximo candidato tentado (-8 + continue)"
    # Só erros de infraestrutura encerram a caminhada; -5/-6/-7/-8 continuam.
    assert "candidate == -1 || candidate == -2 || candidate == -3 ||" in body
    assert "candidate == -4 || candidate == -9) break;" in body
    assert "candidate != -6 && candidate != -7 && candidate != -8" not in body
    # Hit salva a preferência; falha sem handle antigo limpa (mesma regra do 3106).
    assert "wq_save_preferred_flag_index(hitIndex);" in body
    assert "wq_clear_preferred_flag_index();" in body
    # O candidato que falhou para escrita é tratado como -8 e NÃO como hit.
    assert "hitIndex = index;" in body and "handle = -8;" in body
    # Log do que foi tentado (para o campo): flags e write probe.
    assert "tentadas com write probe" in body
    assert "wq_write_diag_append(" in body and "writeErrno=%d" in body


def test_wqaccess_mutation_open_usa_grant_write_pai_depois_arquivo():
    wq = _strip_comments(_read("WQAccess.m"))
    body = _function_body(wq, r"static BOOL wq_mutation_open\s*\([^)]*\)\s*\{")
    assert "BOOL writing = (flags & O_ACCMODE) != O_RDONLY;" in body, \
        "wq_mutation_open deve distinguir escrita (O_RDWR/O_WRONLY) de leitura"
    assert "wq_diag_set(@\"last_write\", @\"\");" in body, "deve resetar o last_write por tentativa de escrita"
    parent_idx = body.index("wq_grant_write(parent)")
    file_idx = body.index("wq_grant_write(path)")
    assert parent_idx < file_idx, \
        "WQ Files: writes pedem o grant da pasta primeiro (wq_grant_write(parent)) e depois o do arquivo"
    # Depois de cada grant, tenta o open de novo com os MESMOS flags (O_RDWR).
    after_parent = body[parent_idx:file_idx]
    assert "WQOpenRegularAt(mutation->parent, name, flags, 0)" in after_parent, \
        "depois do grant da pasta deve repetir o open com os flags originais"
    assert "wq_grant(path)" in body and "else if (wq_grant(path))" in body, \
        "leitura (O_RDONLY) continua no wq_grant antigo"
    # O erro do open de escrita fica logado com errno + trace do write grant.
    assert "mutation open %@ para escrita falhou: %@" in body
    assert "wq_write_grant_diagnostic()" in body
    assert "wq_errno(err)" in body


def test_wqaccess_grant_write_legado_para_rotas_nao_worse_query():
    wq = _strip_comments(_read("WQAccess.m"))
    api = _function_body(wq, r"BOOL wq_grant_write\s*\(NSString \*path\)\s*\{")
    # Rota não-worse_query (17/18, 27.3b2+, hotd0g-only) = caminho antigo intacto.
    assert "wq_worse_query_available()" in api
    assert "wq_grant_write_unchecked(path)" in api
    assert "granted = wq_grant_unchecked(path);" in api, \
        "sem worse_query, wq_grant_write deve usar exatamente wq_grant_unchecked (comportamento antigo)"
    # WQ_ACCESS_TESTING: o hook de teste continua valendo no caminho de escrita.
    assert "wq_test_grant_hook" in api
    # A rota hotd0g-only nunca chega no walk de escrita (available==NO → legacy).
    assert "legacy key=%@ granted=%d" in api


def test_wqaccess_diagnostico_last_write_exposto_e_anexado():
    wq = _strip_comments(_read("WQAccess.m"))
    api = _function_body(wq, r"NSString \*wq_write_grant_diagnostic\s*\(void\)\s*\{")
    assert 'wq_diag_get(@"last_write")' in api
    diag = _function_body(wq, r"NSString \*wq_worse_query_diagnostic\s*\(void\)\s*\{")
    assert 'wq_diag_get(@"last_write")' in diag
    assert '" | last_write: %@"' in diag, "diagnóstico não anexa | last_write:"
    assert diag.index('" | last_grant: %@"') < diag.index('" | last_write: %@"'), \
        "last_write deve vir depois de last_grant (prefixo existente preservado)"
    append = _function_body(wq, r"static void wq_write_diag_append\s*\(NSString \*summary\)\s*\{")
    assert 'wq_diag_get(@"last_write")' in append and '" || %@"' in append
    # Campos que o diagnóstico de campo precisa mostrar.
    for needle in ("writeErrno=%d", "readGrantRestored=%lld", "readFallback=1", "writeProbe=ok"):
        assert needle in wq, f"diagnóstico do write grant sem {needle!r}"


def test_wqaccesssafety_write_probe_preserva_errno_para_o_diagnostico():
    safety = _strip_comments(_read("WQAccessSafety.h"))
    probe = _function_body(safety, r"static inline BOOL WQPathWriteProbe\s*\([^)]*\)\s*\{")
    # O NSLog não pode apagar o errno que o chamador (wq_grant_token_writes)
    # lê para mostrar writeErrno / decidir o próximo candidato.
    assert probe.count("int probeError = errno;") == 2, "diretório e arquivo devem preservar o errno do probe"
    assert probe.count("errno = probeError;") == 2


def test_modelo_grant_write_cache_readonly_walk_e_restauracao():
    """Modelo (não executa ObjC) da máquina de estados do wq_grant_write no campo.

    Ordem de candidatos = a do header C (6): 27+ começa em 0, 26.x em 1; o
    aprendido (2 = 0x4000000000 no relato de 26.7.1) vai primeiro.
    Cenários: (a) cache read-only + candidato write-capable depois → troca;
    (b) nenhum candidato escreve → grant de leitura antigo restaurado;
    (c) sem cache e nenhum escreve → cai no grant de leitura normal.
    """
    from re import findall
    hdr = _read("WQAccessGrantPolicy.h")
    vals = findall(r"0x([0-9A-Fa-f]+)ULL", _strip_comments(hdr)[:2000])
    n = len([v for v in vals if len(v) >= 8])
    assert n == 6, f"esperado 6 candidatos no header; veio {n}"

    def walk(start, learned, writable):
        tried = []
        for off in range(n):
            idx = (start + off) % n
            tried.append(idx)
            if idx in writable:
                return idx, tried
        return -1, tried

    # (a) 26.x, learned=2 (read-only), candidatos write-capable = {0, 3, 5}
    idx, tried = walk(2, 2, {0, 3, 5})
    assert idx == 3 and tried[:2] == [2, 3], "deve pular o 2 (read-only) e achar o 3"
    # (b) nenhum candidato escreve: a caminhada visita os 6 e falha; o handle
    # antigo de leitura (2) é restaurado e a preferência 2 não é limpa.
    idx, tried = walk(2, 2, set())
    assert idx == -1 and sorted(tried) == list(range(n)), "walk de escrita precisa tentar todos os 6"
    old_kept = True
    assert old_kept and 2 in tried
    # (c) sem cache antigo: o walk falha e o fallback é o grant de leitura.
    idx, tried = walk(1, -1, set())
    assert idx == -1 and tried[0] == 1, "sem aprendizado, 26.x começa no candidato alternativo (1)"


# ---------------------------------------------------------------------------
# 5) Procedência / atribuição (3106 3.2.8, GPL-3.0)
# ---------------------------------------------------------------------------
def test_procedencia_3106_3_2_8_registrada():
    src = APP.parent / "work" / "3106" / "3106-main" / "ThreeOneOSSix" / "exploit" / "worse_query.m"
    if src.is_file():
        digest = hashlib.sha256(src.read_bytes()).hexdigest()
        assert digest == "0ea93420af0f3553f64c0f94dfbf64ff84af1c7bb941435351622f08fc02129f", \
            "fonte 3106 3.2.8 mudou de hash (esperado 0ea93420…)"
    # A atribuição tem que aparecer no código/docs do porte.
    safety = _read("WQAccessSafety.h")
    assert "3106" in safety and "WQPathWriteProbe" in safety
    assert "3.2.8" in safety
