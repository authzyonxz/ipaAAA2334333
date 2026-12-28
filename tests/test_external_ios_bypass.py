"""QA independente da task-47/task-49 — aba BYPASS v2 (1.2.0/build 16) do EXTERNAL IOS.

Sem device/smoke (ordem do usuário): valida estaticamente o contrato v2:

  * serviço NOVO/isolado em `https://proxyios.online/bypass/*` (Info
    `EX_BypassBaseURL`; constante `EXBypassServiceBaseURL` vazia; overrides
    env > Info > constante; só HTTPS; sem `/api/external`/keys/Proxy Remote,
    sem `remotebypass`/sslip/`bypass.proxyios.online`);
  * **`/bypass/roots`** = UM `.mobileconfig` com as 2 CAs raiz (BYPASS MITM CA
    + BYPASS VPN CA), sem p12/senha; “Baixar certificado” abre no Safari;
  * **`Conectar` NÃO abre Safari**: `EXBypassVPNManager` baixa `/bypass/profile`
    em memória (X-Bypass-Token), parseia PKCS#12+Password + IKEv2 e cria
    `NEVPNProtocolIKEv2` via `identityData`/`identityDataPassword` (**sem**
    SecPKCS12Import/Keychain), `saveToPreferences` → `startVPNTunnel`;
  * estados reais via `NEVPNStatus`/`NEVPNStatusDidChangeNotification` +
    `EXBypassVPNStateDidChangeNotification`; `Connected` → botão **vermelho
    “Desconectar”** (`EXActionButtonStyleDestructive`/`EXTheme danger`) →
    `stopVPNTunnel`; strip da VPN **separado** do painel `SERVIÇO`
    (`/bypass/status` pode falhar com VPN conectada e o botão vermelho continua);
  * NEVPNManager/NetworkExtension/entitlement `com.apple.developer.networking.vpn.api`
    (`allow-vpn` no `entitlements-trollstore.plist`; default/hotd0g sem, de
    propósito), `-framework NetworkExtension` em build.sh/build_simulator.sh;
  * horas 1–48/default 2/auto-save 450 ms/fallback `EXBypassHoursLocal` (único
    UserDefaults), token nunca logado, ajuda overlay custom (sem
    UIAlertController), MainTab 3 abas (Início · BYPASS índice 1 · Conta 2),
    docs §5.6/BUILD Apêndice E/verify task-49/design §15.19.

Rode a partir de `external-ios/`:
    ../proxyremote/.venv/Scripts/python.exe -m pytest tests/test_external_ios_bypass.py -q
"""
from __future__ import annotations

import plistlib
import re
from pathlib import Path

APP = Path(__file__).resolve().parent.parent
FINAL_HOST = "https://proxyios.online"


def _read(name: str) -> str:
    return (APP / name).read_text(encoding="utf-8", errors="replace")


def _strip_comments(src: str) -> str:
    """Remove comentários `//` e `/* */` SEM comer `//` dentro de string literals
    (ex.: `@"https://"`), essencial para os asserts de HTTPS."""
    out: list[str] = []
    i, n = 0, len(src)
    in_string = False
    escaped = False
    while i < n:
        c = src[i]
        if in_string:
            out.append(c)
            if escaped:
                escaped = False
            elif c == "\\":
                escaped = True
            elif c == '"':
                in_string = False
            i += 1
            continue
        if c == '"':
            in_string = True
            out.append(c)
            i += 1
            continue
        if src.startswith("//", i):
            while i < n and src[i] != "\n":
                i += 1
            continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        out.append(c)
        i += 1
    return "".join(out)


def _function_body(src: str, pattern: str) -> str:
    """Corpo `{...}` da função cujo cabeçalho casa com `pattern` (src sem comentários)."""
    m = re.search(pattern, src)
    assert m, f"função não encontrada: {pattern}"
    i = src.index("{", m.end())
    depth = 0
    for j in range(i, len(src)):
        if src[j] == "{":
            depth += 1
        elif src[j] == "}":
            depth -= 1
            if depth == 0:
                return src[i:j + 1]
    raise AssertionError(f"corpo sem fechamento: {pattern}")


def _byp() -> tuple[str, str, str]:
    raw = _read("EXBypassViewController.m")
    return raw, _strip_comments(raw), _read("EXBypassViewController.h")


def _mgr() -> tuple[str, str, str]:
    raw = _read("EXBypassVPNManager.m")
    return raw, _strip_comments(raw), _read("EXBypassVPNManager.h")


# ---------------------------------------------------------------------------
# 0) Regressão do crash 1.1.0 (EXBypassStatusView recursivo)
# ---------------------------------------------------------------------------
def test_task47_ex_bypass_status_view_init_nao_recursivo():
    """Regressão 1.1.0: EXBypassStatusView sobrescreve initWithFrame: e chamava
    [super initWithStyle:], que faz [self initWithFrame:] -> recursão infinita
    ao carregar a 3ª aba depois do login. Deve chamar [super initWithFrame:] e
    aplicar o estilo pela propriedade."""
    raw = _read("EXBypassViewController.m")
    assert "self = [super initWithFrame:frame];" in raw
    assert "self.surfaceStyle = EXSurfaceStyleCard;" in raw
    assert "[super initWithStyle:EXSurfaceStyleCard]" not in raw


# ---------------------------------------------------------------------------
# 1) Configuração do serviço / base / overrides / paths
# ---------------------------------------------------------------------------
def test_task49_constantes_base_vazia_info_paths_overrides_https_e_join():
    raw, byp, hdr = _byp()
    assert 'NSString *const EXBypassServiceBaseURL = @"";' in byp
    assert 'NSString *const EXBypassServiceToken = @"";' in byp
    for const, path in (
        ("EXBypassRootsPath", "/bypass/roots"),
        ("EXBypassCAPath", "/bypass/ca"),          # legado (compatibilidade)
        ("EXBypassProfilePath", "/bypass/profile"),
        ("EXBypassHoursPath", "/bypass/hours"),
        ("EXBypassStatusPath", "/bypass/status"),
    ):
        assert f'NSString *const {const} = @"{path}";' in byp
        assert const in hdr and path in hdr, f"header sem documentar {const}/{path}"
    # Info.plist agora ativa a origem + token do BYPASS (deploy 1.1.0+); sem ATS exception
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    assert info["EX_BypassBaseURL"] == FINAL_HOST
    token = info.get("EX_BypassToken", "")
    assert isinstance(token, str) and len(token) >= 20 and " " not in token, "EX_BypassToken ausente/vazio no Info"
    assert "NSAppTransportSecurity" not in info and "NSAllowsArbitraryLoads" not in info
    # constante default vazia; host final só em comentário no código
    assert FINAL_HOST in raw, "host final proxyios.online deve estar documentado em comentário"
    assert "proxyios.online" not in byp, "host final não pode estar hardcoded no código (vem do Info/override)"
    assert "bypass.proxyios.online" not in raw and "sslip" not in raw.lower() and "179.199.158.184" not in raw
    # override env > Info > constante; só https; trim de '/'
    resolve = _function_body(byp, r"static\s+NSString\s+\*EXBypassResolveBaseURL\(void\)")
    order = re.findall(r"(EX_BYPASS_BASE_URL|EX_BypassBaseURL|EXBypassBaseURL|EXBypassServiceBaseURL)", resolve)
    assert order == ["EX_BYPASS_BASE_URL", "EXBypassBaseURL", "EX_BypassBaseURL", "EXBypassBaseURL",
                     "EXBypassServiceBaseURL"], f"precedência base URL mudou: {order}"
    assert 'while ([value hasSuffix:@"/"])' in resolve
    assert 'hasPrefix:@"https://"' in resolve
    assert 'return @"";' in resolve
    tok = _function_body(byp, r"static\s+NSString\s+\*EXBypassResolveToken\(void\)")
    assert re.findall(r"(EX_BYPASS_TOKEN|EX_BypassToken|EXBypassToken|EXBypassServiceToken)", tok) == [
        "EX_BYPASS_TOKEN", "EXBypassToken", "EX_BypassToken", "EXBypassToken", "EXBypassServiceToken"]
    # EXBypassJoinURL: base origem OU base terminando em /bypass -> mesma URL final (sem duplicar)
    join = _function_body(byp, r"static\s+NSString\s+\*EXBypassJoinURL\(NSString \*base,\s*NSString \*path\)")
    for needle in ('while ([b hasSuffix:@"/"])', 'if (![p hasPrefix:@"/"]) p = [@"/" stringByAppendingString:p];',
                   'hasSuffix:@"/bypass"', 'hasPrefix:@"/bypass/"', 'b = [b substringToIndex:b.length - 7];',
                   'return [b stringByAppendingString:p];'):
        assert needle in join, f"EXBypassJoinURL sem {needle!r}"
    assert "EXBypassJoinURL(_baseURL, path)" in _function_body(byp, r"-\s*\(NSString\s+\*\)\s*ex_urlStringForPath:")
    # nunca Proxy Remote/API antiga/keys
    for label, text in (("EXBypassViewController.m", byp), ("EXBypassViewController.h", _strip_comments(hdr)),
                        ("EXMainTabController.m", _strip_comments(_read("EXMainTabController.m")))):
        low = text.lower()
        for bad in ("bypass.proxyios.online", "remotebypass", "proxyremote", "/api/external", "exapiclient",
                    "exsession", "loginwithkey", "saveapikey", "authorization", "bearer "):
            assert bad not in low, f"{label}: referência antiga/Proxy Remote proibida: {bad!r}"


# ---------------------------------------------------------------------------
# 2) EXBypassVPNManager — API, estados, notificação, simulador, erros
# ---------------------------------------------------------------------------
def test_task49_manager_api_estados_notificacao_simulador_e_erros():
    mraw, m, mh = _mgr()
    assert '#import <NetworkExtension/NetworkExtension.h>' in m
    for state in ("EXBypassVPNStateUnknown = 0", "EXBypassVPNStateDisconnected = 1",
                  "EXBypassVPNStateConnecting = 2", "EXBypassVPNStateConnected = 3",
                  "EXBypassVPNStateDisconnecting = 4", "EXBypassVPNStateFailed = 5",
                  "EXBypassVPNStateReasserting = 6", "EXBypassVPNStateUnavailable = 7"):
        assert state in mh, f"enum EXBypassVPNState sem {state!r}"
    assert "NSNotificationName const EXBypassVPNStateDidChangeNotification" in mh
    assert "NSNotificationName const EXBypassVPNStateDidChangeNotification = @\"EXBypassVPNStateDidChangeNotification\";" in mraw
    for needle in (
        "sharedManager", "@property (nonatomic, readonly) EXBypassVPNState state;",
        "getter=isConnected", "getter=isBusy", "statusText", "lastError", "lastErrorText",
        "- (void)refreshState;", "- (void)refreshStatus;",
        "- (void)connectWithBaseURL:(NSString *)baseURL",
        "token:(nullable NSString *)token",
        "completion:(nullable void (^)(BOOL success, NSError *_Nullable error))completion;",
        "- (void)disconnectWithCompletion:",
    ):
        assert needle in mh, f"EXBypassVPNManager.h sem {needle!r}"
    for needle in (
        "+ (instancetype)sharedManager", "- (NSString *)statusText", "- (NSString *)lastErrorText",
        "- (void)refreshState", "- (void)refreshStatus", "- (void)connectWithBaseURL:",
        "- (void)disconnectWithCompletion:",
        "postNotificationName:EXBypassVPNStateDidChangeNotification",
    ):
        assert needle in m or needle in mraw, f"EXBypassVPNManager.m sem {needle!r}"
    assert "addObserver:self" in mraw and "selector:@selector(ex_statusDidChange:)" in mraw
    assert "name:NEVPNStatusDidChangeNotification" in mraw
    # statusText PT-BR (contrato)
    for text in ("VPN conectada", "Conectando VPN…", "VPN desconectada", "Desconectando VPN…",
                 "Reconectando VPN…", "VPN indisponível neste aparelho", "Falha na VPN", "VPN não configurada"):
        assert f'@{text!r}'.replace("'", '"') in mraw, f"statusText sem {text!r}"
    # mapeamento NEVPNStatus -> EXBypassVPNState
    mapping = _function_body(m, r"-\s*\(EXBypassVPNState\)\s*ex_stateForNEVPNStatus:")
    for nevpn, ours in (("Connected", "Connected"), ("Connecting", "Connecting"),
                        ("Disconnecting", "Disconnecting"), ("Reasserting", "Reasserting")):
        assert f"case NEVPNStatus{nevpn}:" in mapping
        assert re.search(rf"case NEVPNStatus{nevpn}:\s*return EXBypassVPNState{ours};", mapping), (
            f"mapeamento NEVPNStatus{nevpn} -> {ours} ausente"
        )
    for nevpn in ("Disconnected", "Invalid"):
        assert f"case NEVPNStatus{nevpn}:" in mapping, f"mapeamento NEVPNStatus{nevpn} ausente"
    assert "return EXBypassVPNStateDisconnected;" in mapping
    assert "return EXBypassVPNStateFailed;" in mapping, "deve preservar Failed quando o túnel nunca configurou"
    # simulador: Unavailable + mensagem clara; sem crash
    assert "#if TARGET_OS_SIMULATOR" in mraw
    assert "VPN indisponível no simulador. Use um iPhone com o app assinado (.tipa/TrollStore)." in mraw
    assert "EXBypassVPNStateUnavailable" in m
    # erros amigáveis/entitlement
    for text in (
        "NEVPNManager indisponível neste aparelho.",
        "Sem permissão para configurar a VPN (entitlement Personal VPN). Use o build TrollStore (.tipa) com o entitlement allow-vpn.",
        "Configuração de VPN inválida. Verifique se o app foi assinado com o entitlement Personal VPN e tente novamente.",
        "A VPN está desabilitada. Ative-a em Ajustes → Geral → VPN e Gerenciamento de Dispositivos.",
        "A configuração da VPN está desatualizada. Toque em Conectar novamente.",
        "Serviço BYPASS em preparação. Configure o endereço do serviço e tente novamente.",
        "Endereço do serviço BYPASS inválido (só HTTPS).",
        "Token do BYPASS ausente ou inválido.",
        "Serviço BYPASS indisponível (HTTP %ld).",
        "Não foi possível baixar o perfil da VPN (HTTP %ld).",
        "Tempo esgotado ao baixar o perfil da VPN.",
        "O serviço BYPASS não retornou o perfil da VPN.",
        "Perfil da VPN sem payload IKEv2.",
        "Identidade PKCS#12 vazia no perfil da VPN.",
        "Perfil da VPN sem configuração IKEv2.",
        "Perfil da VPN sem LocalIdentifier.",
    ):
        assert text in mraw, f"erro do manager sem {text!r}"


# ---------------------------------------------------------------------------
# 3) Manager: download em memória, parse do profile, IKEv2/identityData, start/stop
# ---------------------------------------------------------------------------
def test_task49_manager_profile_ikev2_identitydata_sem_keychain_start_stop():
    mraw, m, mh = _mgr()
    # download em memória via NSURLSession ephemeral; token no header; só HTTPS; timeouts 15/25
    for needle in (
        'static NSString *const EXBypassVPNProfilePath = @"/bypass/profile";',
        "static NSTimeInterval const EXBypassVPNRequestTimeout = 15.0;",
        "static NSTimeInterval const EXBypassVPNResourceTimeout = 25.0;",
        "EXBypassVPNJoinURL(base, EXBypassVPNProfilePath)",
        "ephemeralSessionConfiguration", "timeoutIntervalForRequest = EXBypassVPNRequestTimeout;",
        "timeoutIntervalForResource = EXBypassVPNResourceTimeout;",
        "HTTPShouldSetCookies = NO;", "HTTPCookieStorage = nil;", "URLCredentialStorage = nil;",
        "request.HTTPMethod = @\"GET\";",
        '[request setValue:@"no-store" forHTTPHeaderField:@"Cache-Control"];',
        "if (cleanToken.length > 0)",
        '[request setValue:cleanToken forHTTPHeaderField:@"X-Bypass-Token"];',
        "dataTaskWithRequest:request",
    ):
        assert needle in m, f"download do /bypass/profile sem {needle!r}"
    assert 'hasPrefix:@"https://"' in m or 'isEqualToString:@"https"' in m, "manager deve exigir HTTPS"
    # parse plist do mobileconfig: payload p12 + vpn.managed/IKEv2
    for needle in (
        "NSPropertyListSerialization propertyListWithData:",
        '@"PayloadContent"', '@"com.apple.security.pkcs12"', '@"com.apple.vpn.managed"',
        '@"Password"', '@"IKEv2"', '@"RemoteAddress"', '@"RemoteIdentifier"', '@"LocalIdentifier"',
        '@"ServerCertificateCommonName"', '@"ServerCertificateIssuer"', '@"EnablePFS"',
    ):
        assert needle in m, f"parse do profile sem {needle!r}"
    # NEVPNProtocolIKEv2 + identityData/identityDataPassword direto (SEM SecPKCS12Import/Keychain)
    for needle in (
        "NEVPNProtocolIKEv2 *protocol = [[NEVPNProtocolIKEv2 alloc] init];",
        "protocol.authenticationMethod = NEVPNIKEAuthenticationMethodCertificate;",
        "protocol.identityData = identityData;",
        "protocol.identityDataPassword = identityPassword;",
        "protocol.useExtendedAuthentication = NO;",
        'protocol.enablePFS = EXBypassVPNBool(ike[@"EnablePFS"], YES);',
        "protocol.deadPeerDetectionRate = NEVPNIKEv2DeadPeerDetectionRateHigh;",
        "protocol.serverAddress = remoteAddress;", "protocol.remoteIdentifier = remoteIdentifier;",
        "protocol.localIdentifier = localIdentifier;",
        "protocol.serverCertificateIssuerCommonName = serverIssuer;",
        "protocol.serverCertificateCommonName = serverCN;",
        "EXBypassVPNString(p12, @\"Password\")",
        "NSData *identityData = (NSData *)p12Content;",
        "NEVPNIKEv2EncryptionAlgorithmAES256", "NEVPNIKEv2IntegrityAlgorithmSHA256",
        "EXBypassVPNDHGroup", "EXBypassVPNLifetime(ikeParams[@\"LifeTimeInMinutes\"], 480)",
        "EXBypassVPNLifetime(childParams[@\"LifeTimeInMinutes\"], 60)",
    ):
        assert needle in m, f"config IKEv2 sem {needle!r}"
    for gone in ("SecPKCS12Import", "SecItemImport", "SecItemAdd", "SecItemCopyMatching", "kSecClass",
                 "identityReference", "identityReferenceData"):
        assert gone not in m, f"manager NÃO deve usar {gone!r} (lead: identityData/identityDataPassword direto)"
    # NEVPNManager: load -> set protocol -> enabled -> onDemand OFF -> save -> start; disconnect -> stop
    for needle in (
        "[manager loadFromPreferencesWithCompletionHandler:",
        "manager.protocolConfiguration = protocol;", "manager.enabled = YES;",
        "manager.onDemandEnabled = NO;", "manager.onDemandRules = nil;",
        'manager.localizedDescription = @"BYPASS VPN";',
        "[manager saveToPreferencesWithCompletionHandler:",
        "startVPNTunnelAndReturnError:&startError", "[manager.connection stopVPNTunnel];",
        "NEVPNStatusDidChangeNotification",
        "NEVPNStatusConnected", "NEVPNStatusConnecting", "NEVPNStatusDisconnecting", "NEVPNStatusReasserting",
    ):
        assert needle in m, f"fluxo NEVPNManager sem {needle!r}"
    assert m.count("startVPNTunnelAndReturnError") == 1
    assert m.count("stopVPNTunnel") == 1
    # nenhum log de token/URL
    for gone in ("wq_log", "NSLog", "printf("):
        assert gone not in m, f"manager não deve logar ({gone})"
    assert "EXBypassVPNStateDidChangeNotification" in m


# ---------------------------------------------------------------------------
# 4) Entitlement/build/Info/roots: NEVPNManager & NetworkExtension AGORA permitidos
# ---------------------------------------------------------------------------
def test_task49_entitlement_allow_vpn_networkextension_build_e_roots():
    # apenas o build TrollStore (.tipa) recebe o entitlement Personal VPN (default/hotd0g não, de propósito)
    ent = plistlib.loads((APP / "entitlements-trollstore.plist").read_bytes())
    vpn_ent = ent.get("com.apple.developer.networking.vpn.api")
    assert vpn_ent == ["allow-vpn"], f"entitlements-trollstore deve ter allow-vpn; veio {vpn_ent!r}"
    for f in ("entitlements.plist", "entitlements-hotd0g.plist"):
        p = APP / f
        if p.exists():
            e = plistlib.loads(p.read_bytes())
            assert "com.apple.developer.networking.vpn.api" not in e, (
                f"{f}: default/hotd0g não recebem Personal VPN (só o .tipa TrollStore)"
            )
    # NetworkExtension linkado no device E no simulador
    assert "-framework NetworkExtension" in _read("build.sh"), "build.sh deve linkar NetworkExtension"
    assert "-framework NetworkExtension" in _read("scripts/build_simulator.sh"), (
        "scripts/build_simulator.sh deve linkar NetworkExtension"
    )
    # Info já contém a base e o token do BYPASS; sem ATS exception
    info = plistlib.loads((APP / "Info.plist").read_bytes())
    assert info["EX_BypassBaseURL"] == FINAL_HOST
    assert isinstance(info.get("EX_BypassToken"), str) and len(info["EX_BypassToken"]) >= 20
    assert "NSAppTransportSecurity" not in info
    # /bypass/roots: 1 perfil (2 CAs) no Safari; CA legado e profile não são usados pelo botão
    raw, byp, hdr = _byp()
    assert 'NSString *const EXBypassRootsPath = @"/bypass/roots";' in byp
    assert "EXBypassRootsPath" in hdr and "/bypass/roots" in hdr
    cert = _function_body(byp, r"-\s*\(void\)\s*ex_certificateTapped\b")
    assert "ex_openServicePath:EXBypassRootsPath" in cert
    assert "EXBypassCAPath" not in cert and "EXBypassProfilePath" not in cert
    # só roots abre Safari; /bypass/profile NUNCA vai para Safari (vai para o manager)
    op = _function_body(byp, r"-\s*\(void\)\s*ex_openServicePath:")
    assert "EXBypassProfilePath" not in op and "EXBypassCAPath" not in op
    assert "isCertificatePath" in op
    assert byp.count("ex_openServicePath:EXBypass") == 1, "o único Safari do BYPASS é o certificado (/bypass/roots)"
    # token do Info não pode vazar para docs/logs
    tok_val = info["EX_BypassToken"]
    docs = _read("EXTERNAL-README.md") + _read("BUILD-EXTERNAL.md") + _read("EXTERNAL-DESIGN.md")
    assert tok_val not in docs, "valor do EX_BypassToken não pode aparecer em docs"
    assert tok_val not in _read("EXBypassViewController.m") + _read("EXBypassVPNManager.m")
    assert tok_val not in _read("EXTERNAL-README.md")


# ---------------------------------------------------------------------------
# 5) Safari apenas para roots; Conectar sem Safari; token query; copy v1 removida
# ---------------------------------------------------------------------------
def test_task49_safari_roots_token_query_conectar_sem_safari_e_copy_v1_removida():
    raw, byp, hdr = _byp()
    op = _function_body(byp, r"-\s*\(void\)\s*ex_openServicePath:")
    for needle in (
        '[[UIApplication sharedApplication] openURL:url options:@{} completionHandler:',
        'isEqualToString:@"https"',
        'BOOL isCertificatePath = [path isEqualToString:EXBypassRootsPath];',
        'if (isCertificatePath && _token.length > 0)',
        'stringByAddingPercentEncodingWithAllowedCharacters:',
        '@"?token=%@"',
        '"Safari aberto — certificado"',
        'Instale o perfil com as duas CAs raiz do BYPASS',
        'Configurações de Confiança de Certificados',
        'Instale o perfil com as duas CAs raiz do BYPASS e ative a confiança total para as duas em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.',
    ):
        assert needle in op, f"ex_openServicePath sem {needle!r}"
    for gone in ("EXBypassProfilePath", "EXBypassCAPath", "Safari aberto — perfil VPN"):
        assert gone not in op, f"ex_openServicePath não deve usar {gone!r}"
    # certificado: roots no Safari; conectado/erros NÃO abrem Safari
    cert = _function_body(byp, r"-\s*\(void\)\s*ex_certificateTapped\b")
    assert "ex_openServicePath:EXBypassRootsPath" in cert
    conn = _function_body(byp, r"-\s*\(void\)\s*ex_connectTapped\b")
    for needle in ("EXBypassVPNManager *manager = [EXBypassVPNManager sharedManager];",
                   "connectWithBaseURL:_baseURL token:_token completion:",
                   "disconnectWithCompletion:", "if (state == EXBypassVPNStateConnected)"):
        assert needle in conn, f"ex_connectTapped sem {needle!r}"
    assert "ex_openServicePath" not in conn and "openURL" not in conn and "Safari" not in conn, (
        "Conectar NÃO pode abrir Safari (NEVPNManager)"
    )
    # Conectar usa /bypass/profile só dentro do manager; v1 copy removida
    for gone in ("OnDemand", "Safari aberto — perfil VPN", "Certificado: %@ · Perfil VPN: %@",
                 "Instale o perfil de VPN IKEv2", "o perfil da VPN IKEv2"):
        assert gone not in byp, f"copy/fluxo v1 ainda no controller: {gone!r}"
    # URL builder continua via EXBypassJoinURL e base vazia -> @""
    urlf = _function_body(byp, r"-\s*\(NSString\s+\*\)\s*ex_urlStringForPath:")
    assert 'if (_baseURL.length == 0) return @"";' in urlf
    assert "EXBypassJoinURL(_baseURL, path)" in urlf
    # HTTPS only + Safari openURL (não NSURLSession) para roots
    assert "NSURLSession" not in op
    # token nunca logado
    for name in ("EXBypassViewController.m", "EXBypassVPNManager.m"):
        raw2 = _read(name)
        assert "NSLog(" not in raw2 and "printf(" not in raw2 and "wq_log(" not in raw2, f"{name} não deve logar"


# ---------------------------------------------------------------------------
# 6) UI: strip VPN real + botão vermelho Desconectar; SERVIÇO separado; erros inline
# ---------------------------------------------------------------------------
def test_task49_ui_vpn_strip_estado_real_botao_vermelho_desconectar_e_servico_separado():
    raw, byp, hdr = _byp()
    ui = _function_body(byp, r"-\s*\(void\)\s*ex_updateVPNUI\b")
    for needle in (
        "EXBypassVPNManager *manager = [EXBypassVPNManager sharedManager];",
        "EXBypassVPNState state = manager.state;",
        "BOOL connected = (state == EXBypassVPNStateConnected);",
        "BOOL connecting = (state == EXBypassVPNStateConnecting || state == EXBypassVPNStateReasserting);",
        "BOOL disconnecting = (state == EXBypassVPNStateDisconnecting);",
        "BOOL busy = connecting || disconnecting;",
        "BOOL tokenMissing = baseConfigured && _serviceState == EXBypassServiceStateReady &&",
        "_authRequired && (_token.length == 0);",
    ):
        assert needle in ui, f"ex_updateVPNUI sem {needle!r}"
    # estados reais (strip): badges/títulos/detalhes
    for text in ('@"CONECTADA"', '@"CONECTANDO"', '@"DESCONECTANDO"', '@"DESCONECTADA"',
                 '@"VPN conectada"', '@"Conectando VPN…"', '@"Desconectando VPN…"', '@"VPN desconectada"',
                 '@"Aguardando o iPhone concluir a conexão."', '@"Aguardando o iPhone encerrar a conexão."',
                 '@"Toque em Conectar para ligar a VPN do BYPASS."',
                 '@"A VPN do BYPASS está ligada. Histórico atrasado em %ld h."',
                 '@"VPN indisponível neste aparelho."'):
        assert text in ui, f"VPN strip sem {text}"
    # conectado -> botão vermelho "Desconectar", habilitado mesmo se serviço INDISPONÍVEL/base vazia
    ci = ui.index("} else if (connected) {")
    ce = ui.index("} else {", ci)
    red = ui[ci:ce]
    for needle in (
        "applyButtonStyle:EXActionButtonStyleDestructive",
        'titleText = @"Desconectar"', "loading = NO;", "enabled = YES;",
        'accessibilityLabel = @"Desconectar VPN"',
        'symbolNamed:@"power"',
    ):
        assert needle in red, f"botão vermelho Desconectar sem {needle!r}"
    assert "if (_serviceState" not in red and "if (_baseURL" not in red, (
        "Connected + Desconectar não podem depender do SERVIÇO/base (estado VPN é independente)"
    )
    # conectando/desconectando: loading/disabled; desconectado: Conectar
    for text in ('@"Conectando…"', '@"Desconectando…"', '@"Desconectar VPN"', '@"Conectar VPN"',
                 '@"Conectando VPN"', '@"Desconectando VPN"', 'titleText = @"Conectar"'):
        assert text in ui, f"estados do botão principal sem {text}"
    # erro inline (EXNoticeView) e títulos de falha connect/disconnect; sem UIAlertController
    conn = _function_body(byp, r"-\s*\(void\)\s*ex_connectTapped\b")
    for text in ("Não foi possível desconectar a VPN", "Não foi possível conectar a VPN",
                 "O serviço BYPASS ainda está em preparação.", "Token do BYPASS ausente"):
        assert text in conn or text in byp
    for text in ('@"Não foi possível conectar a VPN"', "EXNoticeView", "EXNoticeToneError",
                 "Token do BYPASS ausente",
                 "O serviço exige autenticação do app. Configure o token do BYPASS para conectar a VPN.",
                 "Verifique a permissão de VPN do app e tente novamente."):
        assert text in byp, f"aviso inline da VPN sem {text!r}"
    assert "UIAlertController" not in byp
    # painel SERVIÇO separado (readiness only; nunca declara estado da VPN)
    svc = _function_body(byp, r"-\s*\(void\)\s*ex_updateServiceUI\b")
    for text in ('@"EM PREPARAÇÃO"', '@"VERIFICANDO"', '@"ATIVO"', '@"INDISPONÍVEL"',
                 '@"SERVIÇO"',
                 '@"O serviço novo ainda não está disponível."',
                 '@"Consultando o serviço BYPASS."',
                 '@"Serviço disponível. O atraso é aplicado enquanto a VPN estiver conectada."',
                 '@"Não foi possível falar com o serviço. Toque em atualizar para tentar de novo."',
                 "_certificateButton.enabled = configured && _serviceState != EXBypassServiceStatePreparation;"):
        assert text in byp, f"painel SERVIÇO sem {text!r}"
    # não condiciona a VPN ao status do serviço (sem vpn_connected/cert_installed do servidor)
    for gone in ("vpn_connected", "cert_installed"):
        assert gone not in byp, f"UI do BYPASS não deve depender de {gone!r} do /bypass/status"
    # observa a notificação do manager e refresca no ciclo de vida
    assert "EXBypassVPNStateDidChangeNotification" in byp
    assert "addObserver:self" in byp and "selector:@selector(ex_vpnStateDidChange:)" in byp
    assert "name:EXBypassVPNStateDidChangeNotification" in byp
    assert "[[EXBypassVPNManager sharedManager] refreshState];" in byp
    assert "- (void)ex_vpnStateDidChange:" in byp
    assert "removeObserver:self" in byp


# ---------------------------------------------------------------------------
# 7) Horas 1–48/default 2/debounce 450 ms/POST/fallback local (mantido do v1)
# ---------------------------------------------------------------------------
def test_task49_horas_1_a_48_default_2_debounce_stepper_e_fallback_local():
    raw, byp, hdr = _byp()
    for line in (
        "static const NSInteger EXBypassHoursMinimum = 1;",
        "static const NSInteger EXBypassHoursMaximum = 48;",
        "static const NSInteger EXBypassHoursDefault = 2;",
        "static const NSTimeInterval EXBypassHoursDebounce = 0.45;",
        'static NSString *const EXBypassLocalHoursKey = @"EXBypassHoursLocal";',
    ):
        assert line in byp, f"faltando constante: {line}"
    assert 'initWithSymbol:@"minus" accessibilityLabel:@"Diminuir horas"' in byp
    assert 'initWithSymbol:@"plus" accessibilityLabel:@"Aumentar horas"' in byp
    for b in ("_minusButton", "_plusButton"):
        assert f"[{b}.widthAnchor constraintEqualToConstant:46.0].active = YES;" in byp
        assert f"[{b}.heightAnchor constraintEqualToConstant:46.0].active = YES;" in byp
    assert 'NSString stringWithFormat:@"Entre %ld e %ld horas · padrão 2 h"' in byp
    assert 'accessibilityLabel = [NSString stringWithFormat:@"Atraso de %ld horas", (long)_selectedHours];' in byp
    for st in ('@"✓ Salvo"', '@"Salvando…"', '@"Salvo neste aparelho"', '@"Não foi possível salvar"'):
        assert st in byp, f"estado de horas ausente: {st}"
    setf = _function_body(byp, r"-\s*\(void\)\s*ex_setSelectedHours:\(NSInteger\)hours\s+announce:")
    for needle in ("if (hours < _minHours) hours = _minHours;", "if (hours > _maxHours) hours = _maxHours;",
                   "_selectedHours = hours;", "[self ex_scheduleHoursSave];"):
        assert needle in setf, f"ex_setSelectedHours sem {needle!r}"
    assert "_selectedHours - 1" in _function_body(byp, r"-\s*\(void\)\s*ex_minusTapped\b")
    assert "_selectedHours + 1" in _function_body(byp, r"-\s*\(void\)\s*ex_plusTapped\b")
    sched = _function_body(byp, r"-\s*\(void\)\s*ex_scheduleHoursSave\b")
    for needle in ("_saveGeneration += 1;", "EXBypassHoursDebounce * NSEC_PER_SEC", "dispatch_after",
                   "if (generation != strongSelf->_saveGeneration) return;", "ex_commitPendingHours"):
        assert needle in sched, f"debounce do auto-save sem {needle!r}"
    commit = _function_body(byp, r"-\s*\(void\)\s*ex_commitPendingHours\b")
    assert "if (_baseURL.length == 0) {" in commit
    local = commit[commit.index("if (_baseURL.length == 0) {"):commit.index("[self ex_requestPath:EXBypassHoursPath")]
    for needle in ("_savedHours = hours;", "EXBypassHoursSaveStateLocal", "[self ex_persistLocalHours:hours]", "return;"):
        assert needle in local, f"fallback local sem {needle!r}"
    assert 'NSDictionary *body = @{@"hours": @(hours)};' in commit
    assert 'ex_requestPath:EXBypassHoursPath method:@"POST" jsonBody:body' in commit
    assert "status >= 200 && status < 300" in commit
    assert 'EXBypassIntegerFromJSON(json, @[@"hours", @"bypass_hours", @"hours_current"], hours)' in commit
    assert "if (status == 400)" in commit and 'EXBypassStringFromJSON(json, @[@"error"])' in commit
    assert "status == 401 || status == 403" in commit and "status >= 500" in commit
    for needle in ("Token do BYPASS ausente ou inválido.", "EXBypassHoursSaveStateFailed",
                   "O serviço BYPASS não respondeu."):
        assert needle in commit, f"erro de POST sem {needle!r}"
    load = _function_body(byp, r"-\s*\(void\)\s*ex_loadLocalHours\b")
    for needle in ("objectForKey:EXBypassLocalHoursKey", "isKindOfClass:[NSNumber class]",
                   "if (stored < EXBypassHoursMinimum || stored > EXBypassHoursMaximum) stored = EXBypassHoursDefault;",
                   "_savedHours = stored;", "_selectedHours = stored;"):
        assert needle in load, f"ex_loadLocalHours sem {needle!r}"
    aj = _function_body(byp, r"-\s*\(void\)\s*ex_applyHoursJSON:")
    for needle in ('@[@"min", @"min_hours"]', '@[@"max", @"max_hours"]',
                   '@[@"hours", @"bypass_hours", @"hours_current"]',
                   "if (minH < EXBypassHoursMinimum) minH = EXBypassHoursMinimum;",
                   "if (maxH > EXBypassHoursMaximum) maxH = EXBypassHoursMaximum;"):
        assert needle in aj, f"ex_applyHoursJSON sem {needle!r}"
    assert 'initWithTitle:@"Salvar' not in byp
    assert '[[NSUserDefaults standardUserDefaults] setInteger:hours forKey:EXBypassLocalHoursKey]' in byp
    assert byp.count("NSUserDefaults") == 2, "BYPASS só usa UserDefaults para horas locais (1 leitura + 1 escrita)"
    # privacidade: token/keys nunca em UserDefaults/logs
    assert "EXBypassLocalHoursKey" in byp
    for i, line in enumerate(raw.splitlines(), 1):
        if "NSUserDefaults" in line or "EXBypassLocalHoursKey" in line:
            assert not re.search(r"(?i)(token|api[_-]?key|secret|password)", line), (
                f"EXBypassViewController.m:{i} não pode guardar segredo em UserDefaults: {line.strip()}"
            )


# ---------------------------------------------------------------------------
# 8) Textos v2, ajuda custom, sem UIAlertController, sem copy v1
# ---------------------------------------------------------------------------
def test_task49_textos_ajuda_custom_sem_ualertcontroller_e_sem_copy_v1():
    raw, byp, hdr = _byp()
    assert "UIAlertController" not in byp, "BYPASS não pode usar UIAlertController"
    assert "EXBypassHelpViewController" in byp
    for text in (
        '@"BYPASS HISTÓRICO"', '@"HISTÓRICO DE LOGIN"', '@"HORAS DE ATRASO"',
        '@"Atrase a hora do histórico de login no Free Fire e escolha por quantas horas."',
        '@"BYPASS"', '@"COMO ATIVAR"', '@"2 PASSOS"', '@"SERVIÇO"',
        '@"Baixar certificado"', '@"Um único perfil com as duas CAs raiz do BYPASS."',
        '@"Depois de instalar, ative a confiança total para as duas CAs em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados."',
        '@"Conectar VPN"',
        '@"O app cria e liga a VPN IKEv2 sozinho. Não é preciso instalar perfil de VPN no Safari."',
        '@"A VPN é criada e ligada pelo app — o certificado é um perfil separado."',
        '@"Conectar"', '@"Ajuda"',
        '@"O ajuste vale apenas para o histórico de login do Free Fire."',
        '@"Não foi possível abrir o Safari"', '@"Safari aberto"',
        '@"COMO ATIVAR O BYPASS"', '@"Entendi"',
        'Baixe o certificado e instale o perfil com as duas CAs raiz do BYPASS.',
        'Ative a confiança total para as duas CAs em Ajustes → Geral → Sobre → Configurações de Confiança de Certificados.',
        'Toque em Conectar. O app cria e liga a VPN IKEv2; quando quiser, toque em Desconectar.',
        'A VPN é ligada e desligada pelo app — não é preciso instalar perfil de VPN no Safari. Na primeira vez, o iPhone pode pedir permissão; toque em Permitir.',
    ):
        assert text in byp, f"copy do BYPASS v2 ausente: {text}"
    # copy/comportamento v1 removidos
    for gone in ("OnDemand", "Safari aberto — perfil VPN", "Certificado: %@ · Perfil VPN: %@",
                 "Instale o perfil de VPN IKEv2", "O perfil de VPN é separado do certificado."):
        assert gone not in byp, f"copy v1 ainda presente: {gone!r}"
    helpf = _function_body(byp, r"-\s*\(void\)\s*ex_helpTapped\b")
    assert "EXBypassHelpViewController" in helpf and "presentFromViewController:self" in helpf
    assert "UIAccessibilityTraitHeader" in byp and "UIAccessibilityPostNotification" in byp
    for needle in ("EXNoticeView", "EXTheme showToast", "EXTheme announce", "EXNoticeToneError"):
        assert needle in byp
    # a11y/tema
    for needle in ('initWithSymbol:@"minus" accessibilityLabel:@"Diminuir horas"',
                   'initWithSymbol:@"plus" accessibilityLabel:@"Aumentar horas"',
                   'initWithSymbol:@"xmark" accessibilityLabel:@"Fechar"',
                   'initWithSymbol:@"arrow.clockwise" accessibilityLabel:@"Atualizar"',
                   "EXLabel", "EXTheme", "EXActionButton", "EXActionButtonStyleDestructive"):
        assert needle in byp, f"a11y/tema do BYPASS sem {needle!r}"
    assert "[EXTheme danger]" in _read("EXTheme.m"), "EXTheme deve definir danger para o botão Desconectar"


# ---------------------------------------------------------------------------
# 9) MainTab: 3 abas, ordem canônica, índice 1, debug, ícone clock
# ---------------------------------------------------------------------------
def test_task47_main_tab_tres_abas_ordem_canonica_indice_1_debug_e_icone_clock():
    tab = _strip_comments(_read("EXMainTabController.m"))
    assert '#import "EXBypassViewController.h"' in tab
    assert 'initWithSymbol:@"house" title:@"Início"' in tab
    assert 'initWithSymbol:@"clock" title:@"BYPASS"' in tab
    assert 'initWithSymbol:@"person" title:@"Conta"' in tab
    assert "_buttons = @[homeButton, bypassButton, accountButton];" in tab
    assert "EXBypassViewController *bypass = [[EXBypassViewController alloc] initWithNibName:nil bundle:nil];" in tab
    assert "_pages = @[home, bypass, account];" in tab, "ordem canônica: [home, bypass, account] (BYPASS índice 1)"
    assert "constraintEqualToConstant:336.0" in tab
    assert "[_tabBar.heightAnchor constraintEqualToConstant:58.0]" in tab
    assert "page.additionalSafeAreaInsets = UIEdgeInsetsMake(0.0, 0.0, 108.0, 0.0);" in tab
    m = re.search(
        r'if \(\[debugScreen isEqualToString:@"account"\] \|\| \[debugScreen isEqualToString:@"account-bottom"\]\)\s*\{\s*'
        r'\[self selectTabAtIndex:2 animated:NO\];\s*\}\s*'
        r'else if \(\[debugScreen isEqualToString:@"bypass"\] \|\| \[debugScreen isEqualToString:@"bypass-bottom"\]\)\s*\{\s*'
        r'\[self selectTabAtIndex:1 animated:NO\];',
        tab,
    )
    assert m, "EX_DEBUG_SCREEN: bypass -> índice 1 e account -> índice 2 devem estar corretos"
    assert "[(EXBypassViewController *)newPage handleBecameVisible];" in tab
    assert "isKindOfClass:[EXBypassViewController class]" in tab
    assert "UIAccessibilityIsReduceMotionEnabled()" in tab
    assert tab.count("[[EXTabButton alloc] initWithSymbol:") == 3


# ---------------------------------------------------------------------------
# 10) Docs/verify/design v2 (task-49)
# ---------------------------------------------------------------------------
def test_task49_docs_verify_design_v2_host_proxyios_roots_nevpnmanager():
    readme = _read("EXTERNAL-README.md")
    build = _read("BUILD-EXTERNAL.md")
    design = _read("EXTERNAL-DESIGN.md")
    ver = _read("scripts/verify_external_ios.py")
    docs = readme + "\n" + build
    for needle in (
        "BYPASS", "BYPASS HISTÓRICO", "HORAS DE ATRASO", "Baixar certificado", "Conectar",
        "Desconectar", "proxyios.online", "/bypass/roots", "/bypass/ca", "/bypass/profile",
        "/bypass/hours", "/bypass/status", "X-Bypass-Token", "EM PREPARAÇÃO", "1.2.0", "task-49",
        "EXBypassVPNManager", "NEVPNManager", "NEVPNProtocolIKEv2", "NetworkExtension", "allow-vpn",
        "identityData", "startVPNTunnel", "stopVPNTunnel", "NEVPNStatus", "vpn_ready", "auth_required",
    ):
        assert needle in docs, f"README/BUILD task-49 sem {needle!r}"
    assert "bypass.179.199.158.184.sslip.io" not in docs, "host antigo sslip não pode voltar aos docs"
    # design §15.19 (v2) + ordem canônica das abas (índice 1)
    assert "15.19" in design and "task-49" in design
    assert "BYPASS = índice 1" in design and "Início · BYPASS · Conta" in design
    assert "_pages = @[home, bypass, account]" in design
    assert "Desconectar" in design and ("NEVPNManager" in design or "NEVPN" in design)
    # verify: check_bypass_task47 atualizado + check_bypass_vpn_task49 chamado
    assert "def check_bypass_task47" in ver and "def check_bypass_vpn_task49" in ver
    assert "check_bypass_task47(root, report)" in ver and "check_bypass_vpn_task49(root, report)" in ver
    for needle in (
        "EXBypassVPNManager", "EXBypassVPNStateDidChangeNotification", "EXBypassRootsPath",
        "/bypass/roots", "identityData", "identityDataPassword", "SecPKCS12Import",
        "NetworkExtension", "allow-vpn", "Desconectar", "NEVPNProtocolIKEv2",
        "startVPNTunnelAndReturnError", "stopVPNTunnel", "bypass.proxyios.online", "remotebypass",
    ):
        assert needle in ver, f"verify sem check task-49: {needle!r}"
    # o verify NÃO pode mais proibir NEVPNManager/NetworkExtension/entitlement (v1 -> v2)
    for stale in ("sem NEVPNManager", "sem NetworkExtension/NEVPNManager/entitlements",
                  "não deve linkar NetworkExtension", "nenhum entitlement de VPN/NetworkExtension"):
        assert stale not in ver, f"verify ainda contém assert v1 obsoleto: {stale!r}"
