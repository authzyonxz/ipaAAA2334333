//
//  EXBypassVPNManager.m
//  EXTERNAL IOS — BYPASS v2 (task-49, 1.2.0)
//
//  IKEv2 personal VPN using NEVPNManager. The profile is downloaded in memory
//  from {base}/bypass/profile (X-Bypass-Token) and parsed from the
//  .mobileconfig: a PKCS#12 payload (PayloadContent + Password) and the
//  com.apple.vpn.managed/IKEv2 payload. The identity is passed straight to
//  NEVPNProtocol.identityData/identityDataPassword (no Keychain import and no
//  persistent SecIdentityRef needed — both properties are in NEVPNProtocol.h
//  since iOS 8).
//
//  Real state comes from NEVPNManager.connection.status (mapped to
//  EXBypassVPNState) + NEVPNStatusDidChangeNotification. It is completely
//  independent from the BYPASS API /bypass/status: a service status failure
//  never hides or blocks the VPN state.
//
//  GPL-3.0-or-later.
//

#import "EXBypassVPNManager.h"
#import <NetworkExtension/NetworkExtension.h>
#import <TargetConditionals.h>

NSNotificationName const EXBypassVPNStateDidChangeNotification = @"EXBypassVPNStateDidChangeNotification";

static NSString *const EXBypassVPNErrorDomain = @"EXBypassVPN";
static NSString *const EXBypassVPNProfilePath = @"/bypass/profile";
static NSTimeInterval const EXBypassVPNRequestTimeout = 15.0;
static NSTimeInterval const EXBypassVPNResourceTimeout = 25.0;

@interface EXBypassVPNManager ()
@property (nonatomic, copy, readwrite, nullable) NSError *lastError;
@end

@implementation EXBypassVPNManager {
    NEVPNManager *_manager;
    NSURLSessionDataTask *_downloadTask;
    NSUInteger _operationGeneration;
}

+ (instancetype)sharedManager
{
    static EXBypassVPNManager *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[EXBypassVPNManager alloc] init];
    });
    return shared;
}

- (instancetype)init
{
    self = [super init];
    if (self) {
        _state = EXBypassVPNStateUnknown;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(ex_statusDidChange:)
                                                     name:NEVPNStatusDidChangeNotification
                                                   object:nil];
#if TARGET_OS_SIMULATOR
        _state = EXBypassVPNStateUnavailable;
        _lastError = [self ex_errorWithCode:1
                                    message:@"VPN indisponível no simulador. Use um iPhone com o app assinado (.tipa/TrollStore)."];
#else
        // Probe the real status once; safe/no-op if NEVPNManager is not usable
        // (no entitlement, no configuration yet).
        dispatch_async(dispatch_get_main_queue(), ^{
            [self refreshState];
        });
#endif
    }
    return self;
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [_downloadTask cancel];
}

#pragma mark - Public state

- (BOOL)isConnected
{
    return _state == EXBypassVPNStateConnected || _state == EXBypassVPNStateReasserting;
}

- (BOOL)isBusy
{
    return _state == EXBypassVPNStateConnecting || _state == EXBypassVPNStateDisconnecting;
}

- (NSString *)statusText
{
    switch (_state) {
        case EXBypassVPNStateConnected:
            return @"VPN conectada";
        case EXBypassVPNStateConnecting:
            return @"Conectando VPN…";
        case EXBypassVPNStateDisconnected:
            return @"VPN desconectada";
        case EXBypassVPNStateDisconnecting:
            return @"Desconectando VPN…";
        case EXBypassVPNStateReasserting:
            return @"Reconectando VPN…";
        case EXBypassVPNStateUnavailable:
            return @"VPN indisponível neste aparelho";
        case EXBypassVPNStateFailed:
            return @"Falha na VPN";
        case EXBypassVPNStateUnknown:
        default:
            return @"VPN não configurada";
    }
}

- (NSString *)lastErrorText
{
    return _lastError.localizedDescription;
}

#pragma mark - Errors / state helpers

- (NSError *)ex_errorWithCode:(NSInteger)code message:(NSString *)message
{
    return [NSError errorWithDomain:EXBypassVPNErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"Falha na VPN do BYPASS."}];
}

- (void)ex_notifyStateChanged
{
    if ([NSThread isMainThread]) {
        [[NSNotificationCenter defaultCenter] postNotificationName:EXBypassVPNStateDidChangeNotification
                                                            object:self];
    } else {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            EXBypassVPNManager *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            [[NSNotificationCenter defaultCenter] postNotificationName:EXBypassVPNStateDidChangeNotification
                                                                object:strongSelf];
        });
    }
}

/// Must be called on the main thread.
- (void)ex_setState:(EXBypassVPNState)state error:(nullable NSError *)error
{
    BOOL stateChanged = (state != _state);
    BOOL errorChanged = !((error == nil && _lastError == nil) || [error isEqual:_lastError]);
    _state = state;
    if (errorChanged) _lastError = [error copy];
    if (stateChanged || errorChanged) [self ex_notifyStateChanged];
}

/// Main-thread mapping of NEVPNStatus to EXBypassVPNState. Preserves a Failed
/// state (with its error) when the underlying tunnel has never been configured,
/// so a failed connect does not silently look "Disconnected, no error".
- (EXBypassVPNState)ex_stateForNEVPNStatus:(NEVPNStatus)status preserveFailure:(BOOL)preserveFailure
{
    switch (status) {
        case NEVPNStatusConnected:
            return EXBypassVPNStateConnected;
        case NEVPNStatusConnecting:
            return EXBypassVPNStateConnecting;
        case NEVPNStatusDisconnecting:
            return EXBypassVPNStateDisconnecting;
        case NEVPNStatusReasserting:
            return EXBypassVPNStateReasserting;
        case NEVPNStatusDisconnected:
        case NEVPNStatusInvalid:
        default:
            if (preserveFailure && _lastError != nil && _state == EXBypassVPNStateFailed) {
                return EXBypassVPNStateFailed;
            }
            return EXBypassVPNStateDisconnected;
    }
}

- (NSString *)ex_describeNEVPNError:(NSError *)error fallback:(NSString *)fallback
{
    if (error == nil) return fallback;
    NSString *detail = error.localizedDescription.length > 0 ? error.localizedDescription : @"erro desconhecido";
    if ([error.domain isEqualToString:NEVPNErrorDomain]) {
        switch (error.code) {
            case NEVPNErrorConfigurationInvalid:
                return [NSString stringWithFormat:@"Configuração de VPN inválida. Verifique se o app foi assinado com o entitlement Personal VPN e tente novamente. (%@)", detail];
            case NEVPNErrorConfigurationDisabled:
                return [NSString stringWithFormat:@"A VPN está desabilitada. Ative-a em Ajustes → Geral → VPN e Gerenciamento de Dispositivos. (%@)", detail];
            case NEVPNErrorConnectionFailed:
                return [NSString stringWithFormat:@"Não foi possível iniciar a VPN. Verifique a conexão e tente novamente. (%@)", detail];
            case NEVPNErrorConfigurationStale:
                return [NSString stringWithFormat:@"A configuração da VPN está desatualizada. Toque em Conectar novamente. (%@)", detail];
            case NEVPNErrorConfigurationReadWriteFailed:
                return [NSString stringWithFormat:@"Sem permissão para configurar a VPN (entitlement Personal VPN). Use o build TrollStore (.tipa) com o entitlement allow-vpn. (%@)", detail];
            case NEVPNErrorConfigurationUnknown:
            default:
                return [NSString stringWithFormat:@"%@ (%@)", fallback, detail];
        }
    }
    return [NSString stringWithFormat:@"%@ (%@)", fallback, detail];
}

- (void)ex_applyConnectionStatusOnMain
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self ex_applyConnectionStatusOnMain]; });
        return;
    }
    NEVPNStatus status = NEVPNStatusInvalid;
    @try {
        NEVPNManager *manager = _manager ?: [NEVPNManager sharedManager];
        if (manager != nil) {
            _manager = manager;
            status = manager.connection.status;
        }
    } @catch (NSException *exception) {
        (void)exception;
        [self ex_setState:EXBypassVPNStateUnavailable
                    error:[self ex_errorWithCode:1 message:@"NEVPNManager indisponível neste aparelho."]];
        return;
    }
    EXBypassVPNState mapped = [self ex_stateForNEVPNStatus:status preserveFailure:YES];
    NSError *error = _lastError;
    if (mapped == EXBypassVPNStateConnected || mapped == EXBypassVPNStateConnecting ||
        mapped == EXBypassVPNStateReasserting) {
        error = nil; // a live tunnel clears the previous failure
    }
    [self ex_setState:mapped error:error];
}

- (void)ex_statusDidChange:(NSNotification *)notification
{
    (void)notification;
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ex_applyConnectionStatusOnMain];
    });
}

#pragma mark - refreshState

- (void)refreshState
{
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refreshState]; });
        return;
    }
#if TARGET_OS_SIMULATOR
    [self ex_setState:EXBypassVPNStateUnavailable
                error:[self ex_errorWithCode:1
                                     message:@"VPN indisponível no simulador. Use um iPhone com o app assinado (.tipa/TrollStore)."]];
    return;
#else
    NEVPNManager *manager = nil;
    @try {
        manager = [NEVPNManager sharedManager];
    } @catch (NSException *exception) {
        (void)exception;
        [self ex_setState:EXBypassVPNStateFailed
                    error:[self ex_errorWithCode:1 message:@"NEVPNManager indisponível neste aparelho."]];
        return;
    }
    if (manager == nil) {
        [self ex_setState:EXBypassVPNStateFailed
                    error:[self ex_errorWithCode:1 message:@"NEVPNManager indisponível neste aparelho."]];
        return;
    }
    _manager = manager;
    __weak typeof(self) weakSelf = self;
    @try {
        [manager loadFromPreferencesWithCompletionHandler:^(NSError * _Nullable error) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf == nil) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (error != nil) {
                    NSString *message = [strongSelf ex_describeNEVPNError:error
                                                                 fallback:@"Não foi possível carregar a configuração da VPN."];
                    [strongSelf ex_setState:EXBypassVPNStateFailed
                                      error:[strongSelf ex_errorWithCode:(NSInteger)error.code message:message]];
                    return;
                }
                [strongSelf ex_applyConnectionStatusOnMain];
            });
        }];
    } @catch (NSException *exception) {
        (void)exception;
        [self ex_setState:EXBypassVPNStateFailed
                    error:[self ex_errorWithCode:1 message:@"Não foi possível consultar a VPN neste aparelho."]];
    }
#endif
}

- (void)refreshStatus
{
    [self refreshState];
}

#pragma mark - URL / profile parsing

static NSString *EXBypassVPNTrimmed(NSString *value)
{
    if (![value isKindOfClass:[NSString class]]) return @"";
    return [(NSString *)value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *EXBypassVPNJoinURL(NSString *base, NSString *path)
{
    NSString *b = EXBypassVPNTrimmed(base);
    while ([b hasSuffix:@"/"]) b = [b substringToIndex:MAX(0, (NSInteger)b.length - 1)];
    NSString *p = path.length > 0 ? path : @"";
    if (![p hasPrefix:@"/"]) p = [@"/" stringByAppendingString:p];
    // The base is the origin (https://proxyios.online), but tolerate a base
    // ending in /bypass (the server location) without duplicating the segment.
    if ([[b lowercaseString] hasSuffix:@"/bypass"] && [p hasPrefix:@"/bypass/"]) {
        b = [b substringToIndex:(NSUInteger)MAX(0, (NSInteger)b.length - 7)];
        while ([b hasSuffix:@"/"]) b = [b substringToIndex:MAX(0, (NSInteger)b.length - 1)];
    }
    return [b stringByAppendingString:p];
}

static NSString *EXBypassVPNString(NSDictionary *dict, NSString *key)
{
    if (![dict isKindOfClass:[NSDictionary class]]) return @"";
    id value = dict[key];
    if ([value isKindOfClass:[NSString class]]) return EXBypassVPNTrimmed((NSString *)value);
    return @"";
}

static NSDictionary *EXBypassVPNFindPayload(NSArray *payloads, NSString *payloadType)
{
    if (![payloads isKindOfClass:[NSArray class]]) return nil;
    for (id item in payloads) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        if ([EXBypassVPNString((NSDictionary *)item, @"PayloadType") isEqualToString:payloadType]) {
            return (NSDictionary *)item;
        }
    }
    return nil;
}

static NEVPNIKEv2EncryptionAlgorithm EXBypassVPNEncryption(NSString *name)
{
    NSString *v = [name uppercaseString];
    if ([v isEqualToString:@"AES-128"] || [v isEqualToString:@"AES128"]) return NEVPNIKEv2EncryptionAlgorithmAES128;
    if ([v isEqualToString:@"AES-256-GCM"] || [v isEqualToString:@"AES256GCM"]) return NEVPNIKEv2EncryptionAlgorithmAES256GCM;
    if ([v isEqualToString:@"AES-128-GCM"] || [v isEqualToString:@"AES128GCM"]) return NEVPNIKEv2EncryptionAlgorithmAES128GCM;
    if ([v isEqualToString:@"CHACHA20-POLY1305"] || [v isEqualToString:@"CHACHA20POLY1305"]) return NEVPNIKEv2EncryptionAlgorithmChaCha20Poly1305;
    return NEVPNIKEv2EncryptionAlgorithmAES256;
}

static NEVPNIKEv2IntegrityAlgorithm EXBypassVPNIntegrity(NSString *name)
{
    NSString *v = [name uppercaseString];
    if ([v isEqualToString:@"SHA2-384"] || [v isEqualToString:@"SHA384"]) return NEVPNIKEv2IntegrityAlgorithmSHA384;
    if ([v isEqualToString:@"SHA2-512"] || [v isEqualToString:@"SHA512"]) return NEVPNIKEv2IntegrityAlgorithmSHA512;
    return NEVPNIKEv2IntegrityAlgorithmSHA256;
}

static NSInteger EXBypassVPNDHGroup(id value)
{
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [(NSString *)value integerValue];
    return 14;
}

static int32_t EXBypassVPNLifetime(id value, int32_t fallback)
{
    if ([value isKindOfClass:[NSNumber class]]) {
        NSInteger n = [(NSNumber *)value integerValue];
        if (n > 0) return (int32_t)n;
    }
    return fallback;
}

static BOOL EXBypassVPNBool(id value, BOOL fallback);

/// Extracts PKCS#12 + IKEv2 values and builds the NEVPNProtocolIKEv2. Called on
/// the main thread; returns nil + error message when the profile is incomplete.
- (nullable NEVPNProtocolIKEv2 *)ex_protocolFromMobileConfigData:(NSData *)data
                                                        errorText:(NSError * _Nullable * _Nullable)errorText
{
    NSError *plistError = nil;
    id plist = nil;
    @try {
        plist = [NSPropertyListSerialization propertyListWithData:data
                                                          options:NSPropertyListImmutable
                                                           format:NULL
                                                            error:&plistError];
    } @catch (NSException *exception) {
        (void)exception;
        plist = nil;
    }
    if (![plist isKindOfClass:[NSDictionary class]]) {
        NSString *message = @"Perfil da VPN inválido (não foi possível ler o .mobileconfig).";
        if (errorText) *errorText = [self ex_errorWithCode:10 message:message];
        return nil;
    }
    NSDictionary *root = (NSDictionary *)plist;
    NSArray *payloads = root[@"PayloadContent"];
    if (![payloads isKindOfClass:[NSArray class]]) {
        if (errorText) *errorText = [self ex_errorWithCode:11 message:@"Perfil da VPN inválido (sem PayloadContent)."];
        return nil;
    }
    NSDictionary *p12 = EXBypassVPNFindPayload(payloads, @"com.apple.security.pkcs12");
    NSDictionary *vpn = EXBypassVPNFindPayload(payloads, @"com.apple.vpn.managed");
    if (p12 == nil) {
        if (errorText) *errorText = [self ex_errorWithCode:12 message:@"Perfil da VPN sem identidade PKCS#12."];
        return nil;
    }
    if (vpn == nil) {
        if (errorText) *errorText = [self ex_errorWithCode:13 message:@"Perfil da VPN sem payload IKEv2."];
        return nil;
    }
    id p12Content = p12[@"PayloadContent"];
    if (![p12Content isKindOfClass:[NSData class]] || [(NSData *)p12Content length] == 0) {
        if (errorText) *errorText = [self ex_errorWithCode:14 message:@"Identidade PKCS#12 vazia no perfil da VPN."];
        return nil;
    }
    NSData *identityData = (NSData *)p12Content;
    NSString *identityPassword = EXBypassVPNString(p12, @"Password");

    NSDictionary *ike = vpn[@"IKEv2"];
    if (![ike isKindOfClass:[NSDictionary class]]) {
        if (errorText) *errorText = [self ex_errorWithCode:15 message:@"Perfil da VPN sem configuração IKEv2."];
        return nil;
    }
    NSString *remoteAddress = EXBypassVPNString(ike, @"RemoteAddress");
    NSString *remoteIdentifier = EXBypassVPNString(ike, @"RemoteIdentifier");
    NSString *localIdentifier = EXBypassVPNString(ike, @"LocalIdentifier");
    NSString *serverCN = EXBypassVPNString(ike, @"ServerCertificateCommonName");
    NSString *serverIssuer = EXBypassVPNString(ike, @"ServerCertificateIssuer");
    if (remoteAddress.length == 0) remoteAddress = remoteIdentifier;
    if (remoteIdentifier.length == 0) remoteIdentifier = remoteAddress;
    if (remoteAddress.length == 0) remoteAddress = @"proxyios.online";
    if (remoteIdentifier.length == 0) remoteIdentifier = remoteAddress;
    if (serverCN.length == 0) serverCN = @"proxyios.online";
    if (serverIssuer.length == 0) serverIssuer = @"BYPASS VPN CA";
    if (localIdentifier.length == 0) {
        if (errorText) *errorText = [self ex_errorWithCode:16 message:@"Perfil da VPN sem LocalIdentifier."];
        return nil;
    }

    NEVPNProtocolIKEv2 *protocol = [[NEVPNProtocolIKEv2 alloc] init];
    protocol.serverAddress = remoteAddress;
    protocol.remoteIdentifier = remoteIdentifier;
    protocol.localIdentifier = localIdentifier;
    protocol.authenticationMethod = NEVPNIKEAuthenticationMethodCertificate;
    protocol.identityData = identityData;
    protocol.identityDataPassword = identityPassword;
    protocol.serverCertificateIssuerCommonName = serverIssuer;
    protocol.serverCertificateCommonName = serverCN;
    protocol.useExtendedAuthentication = NO;
    protocol.enablePFS = EXBypassVPNBool(ike[@"EnablePFS"], YES);
    protocol.deadPeerDetectionRate = NEVPNIKEv2DeadPeerDetectionRateHigh;
    protocol.disableMOBIKE = EXBypassVPNBool(ike[@"DisableMOBIKE"], NO);
    protocol.disconnectOnSleep = NO;

    NSDictionary *ikeParams = ike[@"IKESecurityAssociationParameters"];
    NSDictionary *childParams = ike[@"ChildSecurityAssociationParameters"];
    if (![ikeParams isKindOfClass:[NSDictionary class]]) ikeParams = @{};
    if (![childParams isKindOfClass:[NSDictionary class]]) childParams = @{};
    protocol.IKESecurityAssociationParameters.encryptionAlgorithm =
        EXBypassVPNEncryption(EXBypassVPNString(ikeParams, @"EncryptionAlgorithm"));
    protocol.IKESecurityAssociationParameters.integrityAlgorithm =
        EXBypassVPNIntegrity(EXBypassVPNString(ikeParams, @"IntegrityAlgorithm"));
    protocol.IKESecurityAssociationParameters.diffieHellmanGroup =
        (NEVPNIKEv2DiffieHellmanGroup)EXBypassVPNDHGroup(ikeParams[@"DiffieHellmanGroup"]);
    protocol.IKESecurityAssociationParameters.lifetimeMinutes =
        EXBypassVPNLifetime(ikeParams[@"LifeTimeInMinutes"], 480);
    protocol.childSecurityAssociationParameters.encryptionAlgorithm =
        EXBypassVPNEncryption(EXBypassVPNString(childParams, @"EncryptionAlgorithm"));
    protocol.childSecurityAssociationParameters.integrityAlgorithm =
        EXBypassVPNIntegrity(EXBypassVPNString(childParams, @"IntegrityAlgorithm"));
    protocol.childSecurityAssociationParameters.diffieHellmanGroup =
        (NEVPNIKEv2DiffieHellmanGroup)EXBypassVPNDHGroup(childParams[@"DiffieHellmanGroup"]);
    protocol.childSecurityAssociationParameters.lifetimeMinutes =
        EXBypassVPNLifetime(childParams[@"LifeTimeInMinutes"], 60);

    if (errorText) *errorText = nil;
    return protocol;
}

static BOOL EXBypassVPNBool(id value, BOOL fallback)
{
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value boolValue];
    if ([value isKindOfClass:[NSString class]]) {
        NSString *v = [(NSString *)value lowercaseString];
        if ([v isEqualToString:@"yes"] || [v isEqualToString:@"true"] || [v isEqualToString:@"1"]) return YES;
        if ([v isEqualToString:@"no"] || [v isEqualToString:@"false"] || [v isEqualToString:@"0"]) return NO;
    }
    return fallback;
}

#pragma mark - connect

- (void)connectWithBaseURL:(NSString *)baseURL
                     token:(nullable NSString *)token
                completion:(nullable void (^)(BOOL success, NSError *_Nullable error))completion
{
    void (^done)(BOOL, NSError *) = ^(BOOL success, NSError *error) {
        if (completion == nil) return;
        if ([NSThread isMainThread]) completion(success, error);
        else dispatch_async(dispatch_get_main_queue(), ^{ completion(success, error); });
    };
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self connectWithBaseURL:baseURL token:token completion:completion];
        });
        return;
    }

#if TARGET_OS_SIMULATOR
    NSError *simError = [self ex_errorWithCode:1
                                       message:@"VPN indisponível no simulador. Use um iPhone com o app assinado (.tipa/TrollStore)."];
    [self ex_setState:EXBypassVPNStateUnavailable error:simError];
    done(NO, simError);
    return;
#endif
    if (_state == EXBypassVPNStateConnected || _state == EXBypassVPNStateReasserting) {
        done(YES, nil);
        return;
    }
    if (_state == EXBypassVPNStateConnecting || _state == EXBypassVPNStateDisconnecting) {
        done(NO, [self ex_errorWithCode:20 message:@"A VPN já está sendo conectada ou desconectada. Aguarde alguns instantes."]);
        return;
    }

    NSString *base = EXBypassVPNTrimmed(baseURL);
    while ([base hasSuffix:@"/"]) base = [base substringToIndex:MAX(0, (NSInteger)base.length - 1)];
    if (base.length == 0) {
        NSError *error = [self ex_errorWithCode:21 message:@"Serviço BYPASS em preparação. Configure o endereço do serviço e tente novamente."];
        [self ex_setState:EXBypassVPNStateFailed error:error];
        done(NO, error);
        return;
    }
    if (![[base lowercaseString] hasPrefix:@"https://"]) {
        NSError *error = [self ex_errorWithCode:22 message:@"Endereço do serviço BYPASS inválido (só HTTPS)."];
        [self ex_setState:EXBypassVPNStateFailed error:error];
        done(NO, error);
        return;
    }
    NSString *urlString = EXBypassVPNJoinURL(base, EXBypassVPNProfilePath);
    NSURL *url = [NSURL URLWithString:urlString];
    if (url == nil || ![[[url scheme] lowercaseString] isEqualToString:@"https"]) {
        NSError *error = [self ex_errorWithCode:22 message:@"Endereço do perfil da VPN inválido."];
        [self ex_setState:EXBypassVPNStateFailed error:error];
        done(NO, error);
        return;
    }

    _operationGeneration += 1;
    NSUInteger generation = _operationGeneration;
    [_downloadTask cancel];
    _downloadTask = nil;

    // Show Connecting while the profile is downloaded/saved/started.
    [self ex_setState:EXBypassVPNStateConnecting error:nil];

    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    configuration.timeoutIntervalForRequest = EXBypassVPNRequestTimeout;
    configuration.timeoutIntervalForResource = EXBypassVPNResourceTimeout;
    configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    configuration.HTTPShouldSetCookies = NO;
    configuration.HTTPCookieStorage = nil;
    configuration.URLCredentialStorage = nil;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration];

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                            cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                        timeoutInterval:EXBypassVPNRequestTimeout];
    request.HTTPMethod = @"GET";
    [request setValue:@"application/x-apple-aspen-config, application/xml, text/xml, */*" forHTTPHeaderField:@"Accept"];
    [request setValue:@"no-store" forHTTPHeaderField:@"Cache-Control"];
    NSString *cleanToken = EXBypassVPNTrimmed(token);
    if (cleanToken.length > 0) {
        [request setValue:cleanToken forHTTPHeaderField:@"X-Bypass-Token"];
    }

    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request
                                            completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf == nil) return;
        NSInteger status = 0;
        if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
            status = [(NSHTTPURLResponse *)response statusCode];
        }
        NSData *body = [data isKindOfClass:[NSData class]] ? data : nil;
        NSError *fetchError = [error isKindOfClass:[NSError class]] ? error : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            EXBypassVPNManager *manager = strongSelf;
            if (manager == nil) return;
            if (generation != manager->_operationGeneration) {
                done(NO, [manager ex_errorWithCode:23 message:@"Conexão da VPN cancelada."]);
                return;
            }
            manager->_downloadTask = nil;
            if (fetchError != nil) {
                NSString *message = @"Não foi possível baixar o perfil da VPN. Verifique a conexão e tente novamente.";
                if (fetchError.code == NSURLErrorTimedOut) {
                    message = @"Tempo esgotado ao baixar o perfil da VPN. Verifique a conexão e tente novamente.";
                }
                [manager ex_failWithMessage:message code:30 completion:done];
                return;
            }
            if (status < 200 || status >= 300) {
                NSString *message = nil;
                if (status == 401 || status == 403) {
                    message = @"Token do BYPASS ausente ou inválido. Verifique a configuração do app e tente novamente.";
                } else if (status == 404 || status >= 500) {
                    message = [NSString stringWithFormat:@"Serviço BYPASS indisponível (HTTP %ld). Tente novamente em instantes.", (long)status];
                } else {
                    message = [NSString stringWithFormat:@"Não foi possível baixar o perfil da VPN (HTTP %ld).", (long)status];
                }
                [manager ex_failWithMessage:message code:31 completion:done];
                return;
            }
            if (body.length == 0) {
                [manager ex_failWithMessage:@"O serviço BYPASS não retornou o perfil da VPN." code:32 completion:done];
                return;
            }
            NSError *parseError = nil;
            NEVPNProtocolIKEv2 *protocol = [manager ex_protocolFromMobileConfigData:body errorText:&parseError];
            if (protocol == nil) {
                [manager ex_failWithMessage:(parseError.localizedDescription ?: @"Perfil da VPN inválido.")
                                       code:33
                                 completion:done];
                return;
            }
            [manager ex_saveAndStartProtocol:protocol generation:generation completion:done];
        });
    }];
    _downloadTask = task;
    [task resume];
}

- (void)ex_failWithMessage:(NSString *)message
                      code:(NSInteger)code
                completion:(void (^)(BOOL, NSError *))completion
{
    NSError *error = [self ex_errorWithCode:code message:message];
    [self ex_setState:EXBypassVPNStateFailed error:error];
    if (completion) completion(NO, error);
}

- (void)ex_saveAndStartProtocol:(NEVPNProtocolIKEv2 *)protocol
                     generation:(NSUInteger)generation
                     completion:(void (^)(BOOL, NSError *))completion
{
    NEVPNManager *manager = nil;
    @try {
        manager = [NEVPNManager sharedManager];
    } @catch (NSException *exception) {
        (void)exception;
        manager = nil;
    }
    if (manager == nil) {
        NSError *error = [self ex_errorWithCode:40 message:@"NEVPNManager indisponível neste aparelho."];
        [self ex_setState:EXBypassVPNStateFailed error:error];
        completion(NO, error);
        return;
    }
    _manager = manager;
    __weak typeof(self) weakSelf = self;
    @try {
        [manager loadFromPreferencesWithCompletionHandler:^(NSError * _Nullable loadError) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf == nil) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                EXBypassVPNManager *control = strongSelf;
                if (control == nil) return;
                if (generation != control->_operationGeneration) {
                    completion(NO, [control ex_errorWithCode:23 message:@"Conexão da VPN cancelada."]);
                    return;
                }
                if (loadError != nil) {
                    NSString *message = [control ex_describeNEVPNError:loadError
                                                             fallback:@"Não foi possível carregar a configuração da VPN."];
                    [control ex_failWithMessage:message code:41 completion:completion];
                    return;
                }
                // Persist the profile (OnDemand is OFF: the user controls the
                // tunnel with Conectar/Desconectar).
                manager.protocolConfiguration = protocol;
                manager.enabled = YES;
                manager.onDemandEnabled = NO;
                manager.onDemandRules = nil;
                manager.localizedDescription = @"BYPASS VPN";
                [manager saveToPreferencesWithCompletionHandler:^(NSError * _Nullable saveError) {
                    __strong typeof(weakSelf) secondSelf = weakSelf;
                    if (secondSelf == nil) return;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        EXBypassVPNManager *control2 = secondSelf;
                        if (control2 == nil) return;
                        if (generation != control2->_operationGeneration) {
                            completion(NO, [control2 ex_errorWithCode:23 message:@"Conexão da VPN cancelada."]);
                            return;
                        }
                        if (saveError != nil) {
                            NSString *message = [control2 ex_describeNEVPNError:saveError
                                                                       fallback:@"Não foi possível salvar a configuração da VPN."];
                            [control2 ex_failWithMessage:message code:42 completion:completion];
                            return;
                        }
                        NSError *startError = nil;
                        BOOL started = NO;
                        @try {
                            started = [manager.connection startVPNTunnelAndReturnError:&startError];
                        } @catch (NSException *exception) {
                            (void)exception;
                            startError = [control2 ex_errorWithCode:43
                                                            message:@"Exceção ao iniciar a VPN neste aparelho."];
                        }
                        if (!started) {
                            NSString *message = [control2 ex_describeNEVPNError:startError
                                                                       fallback:@"Não foi possível iniciar a VPN."];
                            [control2 ex_failWithMessage:message code:44 completion:completion];
                            return;
                        }
                        // The real state will arrive via NEVPNStatusDidChange.
                        control2.lastError = nil;
                        [control2 ex_setState:EXBypassVPNStateConnecting error:nil];
                        completion(YES, nil);
                    });
                }];
            });
        }];
    } @catch (NSException *exception) {
        (void)exception;
        NSError *error = [self ex_errorWithCode:40 message:@"Não foi possível configurar a VPN neste aparelho."];
        [self ex_setState:EXBypassVPNStateFailed error:error];
        completion(NO, error);
    }
}

#pragma mark - disconnect

- (void)disconnectWithCompletion:(nullable void (^)(BOOL success, NSError *_Nullable error))completion
{
    void (^done)(BOOL, NSError *) = ^(BOOL success, NSError *error) {
        if (completion == nil) return;
        if ([NSThread isMainThread]) completion(success, error);
        else dispatch_async(dispatch_get_main_queue(), ^{ completion(success, error); });
    };
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self disconnectWithCompletion:completion];
        });
        return;
    }

    _operationGeneration += 1;
    [_downloadTask cancel];
    _downloadTask = nil;

#if TARGET_OS_SIMULATOR
    done(NO, [self ex_errorWithCode:1
                            message:@"VPN indisponível no simulador. Use um iPhone com o app assinado (.tipa/TrollStore)."]);
    return;
#else
    NEVPNManager *manager = nil;
    @try {
        manager = _manager ?: [NEVPNManager sharedManager];
    } @catch (NSException *exception) {
        (void)exception;
        manager = nil;
    }
    if (manager == nil) {
        NSError *error = [self ex_errorWithCode:50 message:@"NEVPNManager indisponível neste aparelho."];
        [self ex_setState:EXBypassVPNStateFailed error:error];
        done(NO, error);
        return;
    }
    _manager = manager;
    NEVPNStatus status = NEVPNStatusInvalid;
    @try {
        status = manager.connection.status;
    } @catch (NSException *exception) {
        (void)exception;
    }
    if (status == NEVPNStatusConnected || status == NEVPNStatusConnecting ||
        status == NEVPNStatusReasserting) {
        [self ex_setState:EXBypassVPNStateDisconnecting error:nil];
        @try {
            [manager.connection stopVPNTunnel];
        } @catch (NSException *exception) {
            (void)exception;
            NSError *error = [self ex_errorWithCode:51 message:@"Não foi possível desconectar a VPN."];
            [self ex_setState:EXBypassVPNStateFailed error:error];
            done(NO, error);
            return;
        }
        done(YES, nil);
        return;
    }
    // No active tunnel: make sure UI returns to Conectar even if a download was
    // in flight or a previous attempt failed.
    [self ex_setState:EXBypassVPNStateDisconnected error:nil];
    done(YES, nil);
#endif
}

@end
