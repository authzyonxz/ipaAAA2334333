//
//  EXSession.m
//  EXTERNAL IOS
//
//  App-facing session/model. All state changes, completions and notifications
//  happen on the main thread.
//
//  Activation order (contract):
//    1. POST /api/external/function (activate target)
//    2. download + validate asset (EXAPIClient)
//    3. backup original + wq_write + read-back verification (EXInjector)
//    4. success is reported ONLY after the verified write.
//  Deactivation:
//    1. POST /api/external/function {function_id: null}
//    2. restore original backup + read-back verification (EXInjector)
//    3. success is reported ONLY after the verified restore.
//  Any failure reverts the backend to the previous function (or nil) when the
//  local file is known to be unchanged, so the toggle falls back cleanly.
//
//  GPL-3.0-or-later. Fork of WQ Files 0.9.75.
//

#import "EXSession.h"
#import "EXAPIClient.h"
#import "EXInjector.h"
#import "EXKeychain.h"
#import "EXModels.h"
#import "WQAccess.h"
#import "EXSecurityGuard.h"
#import "EXKernelExploit.h"

NSNotificationName const EXSessionDidChangeNotification = @"EXSessionDidChangeNotification";
NSNotificationName const EXAccessStateDidChangeNotification = @"EXAccessStateDidChangeNotification";

static NSError *EXBusyError(void)
{
    return EXMakeError(EXErrorCodeBusy, @"Já existe uma operação em andamento. Aguarde terminar e tente novamente.");
}

static NSError *EXNotAuthenticatedError(void)
{
    return EXMakeError(EXErrorCodeNotAuthenticated, @"Sua sessão expirou ou a key não é mais válida. Entre novamente.");
}

static void EXSessionOnMain(dispatch_block_t block)
{
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

// Hotfix (runtime): no auth request may leave the UI in Loading forever.
// restore/login/refresh get a hard 15 s watchdog with a generation token so a
// late callback after the timeout is ignored. prepareAccess gets a 30 s
// watchdog; the background reconcile gets 25 s (it must never block launch).
static const NSTimeInterval EXSessionAuthTimeout = 15.0;
static const NSTimeInterval EXSessionPrepareTimeout = 30.0;
static const NSTimeInterval EXSessionReconcileTimeout = 25.0;
// The 3105 kernel chain usually takes 10–40 s (3105: "may take 10–30s, device
// may briefly freeze"); allow 120 s before giving up on the UI state.
static const NSTimeInterval EXSessionKernelTimeout = 120.0;

static NSString *EXSessionStateName(EXSessionState state)
{
    switch (state) {
        case EXSessionStateUnknown: return @"Unknown";
        case EXSessionStateLoading: return @"Loading";
        case EXSessionStateNeedsLogin: return @"NeedsLogin";
        case EXSessionStateAuthenticated: return @"Authenticated";
        case EXSessionStateError: return @"Error";
    }
    return @"?";
}

static NSString *EXAccessStateName(EXAccessState state)
{
    switch (state) {
        case EXAccessStateUnknown: return @"Unknown";
        case EXAccessStatePreparing: return @"Preparing";
        case EXAccessStateReady: return @"Ready";
        case EXAccessStateNeedsCarrier: return @"NeedsCarrier";
        case EXAccessStateNeedsKernel: return @"NeedsKernel";
        case EXAccessStateNeedsAccess: return @"NeedsAccess";
        case EXAccessStateError: return @"Error";
    }
    return @"?";
}

/// Logs only when a step took >= 100 ms (no secrets in the label).
static void EXSessionLogSlow(NSString *label, CFAbsoluteTime start)
{
    double ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0;
    if (ms >= 100.0) wq_log(@"EXTERNAL: %@ levou %.0f ms", label, ms);
}

#if EXTERNAL_SIMULATOR
/// Simulator smoke/diagnostic mode (EX_DEBUG_MOCK=1): fake authenticated state,
/// 8 functions, no network, no Keychain, no real credentials. Only compiled in
/// the simulator build (EXTERNAL_SIMULATOR=1 is defined by
/// scripts/build_simulator.sh); the device IPA is unaffected.
static BOOL EXSimulatorMockEnabled(void)
{
    static BOOL enabled;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *value = NSProcessInfo.processInfo.environment[@"EX_DEBUG_MOCK"];
        enabled = [value isEqualToString:@"1"] || [value isEqualToString:@"true"] || [value isEqualToString:@"YES"];
    });
    return enabled;
}
#endif

typedef NS_ENUM(NSInteger, EXAuthFailureMode) {
    EXAuthFailureModeLogin = 0,
    EXAuthFailureModeAutoLogin,
    EXAuthFailureModeRefresh,
    EXAuthFailureModeRelogin, // automatic re-login after a 401 (key kept)
};

#pragma mark - Readwrite extensions

@interface EXSession ()
@property (nonatomic, readwrite) EXSessionState state;
@property (nonatomic, strong, readwrite, nullable) EXKeyInfo *keyInfo;
@property (nonatomic, copy, readwrite) NSArray<EXFunctionInfo *> *functions;
@property (nonatomic, copy, readwrite, nullable) NSString *activeFunctionID;
@property (nonatomic, strong, readwrite, nullable) EXAssetInfo *activeAsset;
@property (nonatomic, strong, readwrite) EXAppConfig *config;
@property (nonatomic, strong, readwrite) EXDeviceInfo *deviceInfo;
@property (nonatomic, readwrite) EXAccessState accessState;
@property (nonatomic, copy, readwrite) NSString *accessDetail;
@property (nonatomic, copy, readwrite, nullable) NSString *lastErrorMessage;
@property (nonatomic, copy, readwrite, nullable) NSString *warningMessage;
@end

@implementation EXSession {
    BOOL _busy;
    BOOL _preparingAccess;
    NSString *_token;
    NSString *_apiKey;
    NSMutableArray *_prepareCompletions;
    // Hotfix runtime state: generation tokens invalidate late callbacks; the
    // background reconcile has its own flag so it never blocks auth completion.
    NSUInteger _authGeneration;
    NSUInteger _accessGeneration;
    NSUInteger _lastReconciledGeneration;
    BOOL _reconcileInFlight;
    CFAbsoluteTime _authStartedAt;
    CFAbsoluteTime _lastPrepareKickTime;
#if EXTERNAL_SIMULATOR
    BOOL _mockMode;
#endif
}

+ (instancetype)sharedSession
{
    static EXSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ session = [EXSession new]; });
    return session;
}

- (instancetype)init
{
    self = [super init];
    if (!self) return nil;
    _state = EXSessionStateUnknown;
    _functions = @[];
    _config = [EXAppConfig defaultConfig];
    CFAbsoluteTime deviceStart = CFAbsoluteTimeGetCurrent();
    _deviceInfo = [EXDeviceInfo currentDevice];
    EXSessionLogSlow(@"EXDeviceInfo.currentDevice (init)", deviceStart);
    _accessState = EXAccessStateUnknown;
    _accessDetail = @"Ainda não verificamos o acesso ao Free Fire.";
    _prepareCompletions = [NSMutableArray array];
    [self _startMainThreadWatchdog];
#if EXTERNAL_SIMULATOR
    _mockMode = EXSimulatorMockEnabled();
    if (_mockMode) [self _applySimulatorMock];
#endif
    return self;
}

#pragma mark Computed properties

- (void)_setBusyFlag:(BOOL)busy { _busy = busy; }
- (nullable NSString *)_currentToken { return _token; }
// isBusy covers the background reconcile too: UI toggles/refresh/logout stay
// disabled until it finishes, but the launch/login transition is already done.
- (BOOL)isBusy { return _busy || _reconcileInFlight; }
- (BOOL)isPreparingAccess { return _preparingAccess; }
- (BOOL)isAuthenticated { return _state == EXSessionStateAuthenticated; }
- (BOOL)needsCarrierSetup { return _accessState == EXAccessStateNeedsCarrier; }
- (BOOL)needsKernelSetup { return _accessState == EXAccessStateNeedsKernel; }

#pragma mark container backup (task-39 forwarding from EXInjector)

- (NSString *)containerBackupStatusText
{
    return [EXInjector sharedInjector].containerBackupStatusText;
}

- (NSString *)containerBackupDiagnostic
{
    return [EXInjector sharedInjector].containerBackupDiagnostic;
}

- (NSString *)containerBackupManifestPath
{
    return [EXInjector sharedInjector].containerBackupManifestPath;
}

- (BOOL)containerBackupInProgress
{
    EXContainerBackupState state = [EXInjector sharedInjector].containerBackupState;
    return state == EXContainerBackupStateScanning || state == EXContainerBackupStateRunning;
}

- (BOOL)containerBackupFailed
{
    return [EXInjector sharedInjector].containerBackupState == EXContainerBackupStateFailed;
}

- (NSString *)lastWriteDiagnostic
{
    return [EXInjector sharedInjector].lastWriteDiagnostic;
}

- (NSString *)lastBaselineDiagnostic
{
    return [EXInjector sharedInjector].lastBaselineDiagnostic;
}

- (BOOL)hasStoredCredentials
{
#if EXTERNAL_SIMULATOR
    if (_mockMode) return YES;
#endif
    // v2: the key may be stored without a valid session (e.g. after a 401):
    // auto-login can always re-login with it (device.id is preserved).
    return [EXKeychain loadAPIKey].length > 0;
}

/// Re-reads EXDeviceInfo after its background WQ probe finishes so the Conta
/// route/carrier text is accurate without ever doing the ~4 s carrier probe on
/// the main thread. Called at safe checkpoints (auth success, access end).
- (void)_refreshDeviceInfoFromCache
{
    EXDeviceInfo *latest = [EXDeviceInfo currentDevice];
    EXDeviceInfo *current = self.deviceInfo;
    if (!latest) return;
    BOOL becameCarrierReady = (current == nil || !current.hotdogHasCarrier) && latest.hotdogHasCarrier;
    BOOL changed = current == nil ||
        ![latest.route isEqualToString:current.route] ||
        latest.hotdogHasCarrier != current.hotdogHasCarrier ||
        ![latest.hotdogStatus isEqualToString:current.hotdogStatus] ||
        latest.kernelState != current.kernelState ||
        latest.kernelActive != current.kernelActive ||
        latest.badQueryActive != current.badQueryActive ||
        latest.badQuerySupported != current.badQuerySupported;
    if (changed) self.deviceInfo = latest;
    // A carrier discovered after the probe finished (iCloud/FileProvider
    // becoming available) should retry a NeedsCarrier state once instead of
    // leaving the user stuck on the banner. The probe itself never runs on main.
    if (becameCarrierReady && self.isAuthenticated && self.accessState == EXAccessStateNeedsCarrier) {
        __weak EXSession *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            EXSession *s = weakSelf;
            if (!s) return;
            if (s.isAuthenticated && s.accessState == EXAccessStateNeedsCarrier &&
                !s.isPreparingAccess && !s.isBusy) {
                wq_log(@"EXTERNAL: carrier detectado apos o probe; re-tentando prepareAccess");
                [s prepareAccessWithCompletion:nil];
            }
        });
    }
}

/// Diagnostic only: pings the main queue once a second from a utility queue and
/// logs when the main thread takes more than 250 ms to answer. This is what
/// tells "travando" caused by main-thread starvation apart from a state bug.
- (void)_startMainThreadWatchdog
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        __weak EXSession *weakSelf = self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            wq_log(@"EXTERNAL: watchdog da main thread ativo (limiar 250 ms)");
            while (weakSelf != nil) {
                CFAbsoluteTime sent = CFAbsoluteTimeGetCurrent();
                dispatch_semaphore_t answered = dispatch_semaphore_create(0);
                dispatch_async(dispatch_get_main_queue(), ^{ dispatch_semaphore_signal(answered); });
                dispatch_semaphore_wait(answered, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)));
                double ms = (CFAbsoluteTimeGetCurrent() - sent) * 1000.0;
                if (ms >= 250.0) wq_log(@"EXTERNAL: ALERTA main thread ocupada por %.0f ms", ms);
                [NSThread sleepForTimeInterval:1.0];
            }
        });
    });
}

- (NSString *)accessTitle
{
    switch (_accessState) {
        case EXAccessStateUnknown: return @"Acesso não verificado";
        case EXAccessStatePreparing: return @"Preparando acesso…";
        case EXAccessStateReady:
            return [EXKernelExploit isActive] ? @"Kernel ativo" : @"Acesso pronto";
        case EXAccessStateNeedsCarrier: return @"Acesso necessário";
        case EXAccessStateNeedsKernel: return @"Acesso kernel necessário";
        case EXAccessStateNeedsAccess: return @"Acesso necessário";
        case EXAccessStateError: return @"Falha no acesso";
    }
    return @"Acesso não verificado";
}

#pragma mark Notifications

- (void)_notifySessionChanged
{
    if (NSThread.isMainThread) {
        [NSNotificationCenter.defaultCenter postNotificationName:EXSessionDidChangeNotification object:self];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:EXSessionDidChangeNotification object:self];
        });
    }
}

- (void)_notifyAccessChanged
{
    if (NSThread.isMainThread) {
        [NSNotificationCenter.defaultCenter postNotificationName:EXAccessStateDidChangeNotification object:self];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:EXAccessStateDidChangeNotification object:self];
        });
    }
}

- (void)_setAccessState:(EXAccessState)state detail:(NSString *)detail
{
    NSString *cleanDetail = detail.length ? detail : @"";
    if (_accessState == state && [self.accessDetail isEqualToString:cleanDetail]) return;
    self.accessState = state;
    self.accessDetail = cleanDetail;
    [self _notifyAccessChanged];
}

- (void)_updateAccessStateForInjectorError:(NSError *)error
{
    if (!error || ![error.domain isEqualToString:EXErrorDomain]) return;
    EXErrorCode code = (EXErrorCode)error.code;
    if (code == EXErrorCodeNeedsCarrier) {
        [self _setAccessState:EXAccessStateNeedsCarrier detail:error.localizedDescription];
    } else if (code == EXErrorCodeNeedsKernel) {
        [self _setAccessState:EXAccessStateNeedsKernel detail:error.localizedDescription];
    } else if (code == EXErrorCodeNoContainer || code == EXErrorCodeTargetNotFound ||
               code == EXErrorCodeUnsupportedIOS || code == EXErrorCodeInvalidTargetFormat) {
        [self _setAccessState:EXAccessStateNeedsAccess detail:error.localizedDescription];
    }
}

/// A 401/403 during any operation means the token/key is no longer valid:
/// clear the Keychain and send the UI back to Login (the caller still reports
/// the original error). Never called in the middle of a rollback request.
- (void)_handleSessionExpiredIfNeeded:(NSError *)error
{
    if (!EXErrorIsUnauthorized(error)) return;
    // v2: a 401 expires the session, not the key/binding. Keep the key and the
    // device.id in the Keychain so a new login (or auto-login) can reuse them;
    // the login screen is shown because an operation failed mid-session.
    [self _clearSessionMaterial];
    self.state = EXSessionStateNeedsLogin;
    self.keyInfo = nil;
    self.functions = @[];
    self.activeFunctionID = nil;
    self.activeAsset = nil;
    self.lastErrorMessage = error.localizedDescription.length
        ? error.localizedDescription : @"Sua sessão expirou. Entre novamente.";
}

#pragma mark Small public helpers

- (void)clearWarningMessage
{
    EXSessionOnMain(^{
        if (self.warningMessage == nil) return;
        self.warningMessage = nil;
        [self _notifySessionChanged];
    });
}

- (void)clearLastError
{
    EXSessionOnMain(^{
        if (self.lastErrorMessage == nil) return;
        self.lastErrorMessage = nil;
        [self _notifySessionChanged];
    });
}

- (nullable EXFunctionInfo *)functionWithIdentifier:(NSString *)identifier
{
    if (!identifier.length) return nil;
    for (EXFunctionInfo *function in self.functions) {
        if ([function.identifier isEqualToString:identifier]) return function;
    }
    return nil;
}

#pragma mark Payload handling

- (NSError *)_applyPayload:(NSDictionary *)json token:(nullable NSString *)token
{
    if (![json isKindOfClass:NSDictionary.class]) {
        return EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor. Tente novamente.");
    }
    EXKeyInfo *keyInfo = [EXKeyInfo keyInfoWithDictionary:json[@"key"]];
    if (!keyInfo) {
        return EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor (dados da key ausentes). Tente novamente.");
    }
    NSMutableArray<EXFunctionInfo *> *functions = [NSMutableArray array];
    id rawFunctions = json[@"functions"];
    if ([rawFunctions isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)rawFunctions) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            EXFunctionInfo *function = [EXFunctionInfo functionInfoWithDictionary:item];
            if (function) [functions addObject:function];
        }
    }
    NSString *activeID = nil;
    id rawActive = json[@"active_function"];
    if ([rawActive isKindOfClass:NSString.class] && [(NSString *)rawActive length]) activeID = rawActive;
    EXAssetInfo *activeAsset = nil;
    id rawAsset = json[@"active_asset"];
    if ([rawAsset isKindOfClass:NSDictionary.class]) activeAsset = [EXAssetInfo assetInfoWithDictionary:rawAsset];

    EXFunctionInfo *activeFunction = nil;
    if (activeID.length) {
        for (EXFunctionInfo *function in functions) {
            if ([function.identifier isEqualToString:activeID]) { activeFunction = function; break; }
        }
        if (!activeFunction) activeID = nil; // unknown id: never show a ghost active function
    }
    if (activeID.length && !activeAsset) activeAsset = activeFunction.asset;
    if (!activeID.length) activeAsset = nil;

    NSMutableArray<EXFunctionInfo *> *flagged = [NSMutableArray arrayWithCapacity:functions.count];
    for (EXFunctionInfo *function in functions) {
        [flagged addObject:[function functionWithActive:(activeID.length && [function.identifier isEqualToString:activeID])]];
    }

    self.keyInfo = keyInfo;
    self.functions = flagged;
    self.activeFunctionID = activeID.length ? activeID : nil;
    self.activeAsset = activeAsset;
    self.config = [EXAppConfig configWithDictionary:json[@"config"]];
    CFAbsoluteTime deviceStart = CFAbsoluteTimeGetCurrent();
    self.deviceInfo = [EXDeviceInfo currentDevice];
    EXSessionLogSlow(@"EXDeviceInfo.currentDevice (payload)", deviceStart);
    self.state = EXSessionStateAuthenticated;
    self.lastErrorMessage = nil;
    if (token.length) _token = [token copy];
    _apiKey = [keyInfo.key copy];
    return nil;
}

/// Applies the 3-key answer of POST /api/external/function:
/// {ok, active_function, active_asset}. Updates local active flags.
- (BOOL)_applyActiveFunctionResponse:(NSDictionary *)json
{
    if (![json isKindOfClass:NSDictionary.class]) return NO;
    if (![json objectForKey:@"active_function"]) return NO;
    id rawActive = json[@"active_function"];
    NSString *activeID = ([rawActive isKindOfClass:NSString.class] && [(NSString *)rawActive length]) ? rawActive : nil;
    EXAssetInfo *activeAsset = nil;
    id rawAsset = json[@"active_asset"];
    if ([rawAsset isKindOfClass:NSDictionary.class]) activeAsset = [EXAssetInfo assetInfoWithDictionary:rawAsset];
    EXFunctionInfo *activeFunction = nil;
    if (activeID.length) {
        activeFunction = [self functionWithIdentifier:activeID];
        if (!activeFunction) activeID = nil;
    }
    if (activeID.length && !activeAsset) activeAsset = activeFunction.asset;
    if (!activeID.length) activeAsset = nil;

    NSMutableArray<EXFunctionInfo *> *flagged = [NSMutableArray arrayWithCapacity:self.functions.count];
    for (EXFunctionInfo *function in self.functions) {
        BOOL active = activeID.length && [function.identifier isEqualToString:activeID];
        [flagged addObject:[function functionWithActive:active]];
    }
    self.functions = flagged;
    self.activeFunctionID = activeID.length ? activeID : nil;
    self.activeAsset = activeAsset;
    return YES;
}

#pragma mark Credential helpers

- (void)_saveCredentialsForKey:(NSString *)key token:(NSString *)token
{
    if (!key.length || !token.length) return;
    EXAPIClient *client = [EXAPIClient sharedClient];
    NSData *encKey = client.sessionEncKey;
    NSData *macKey = client.sessionMacKey;
    NSString *sessionID = client.sessionID;
    NSError *error = nil;
    // v2: the whole session material is persisted (key, token, enc_key, mac_key,
    // session_id). The device.id stays in its own stable Keychain item.
    if (![EXKeychain saveAPIKey:key token:token encKey:encKey macKey:macKey sessionID:sessionID error:&error]) {
        // The session still works in memory; warn that it will not survive a relaunch.
        self.warningMessage = @"Não foi possível salvar suas credenciais com segurança neste aparelho. "
                              @"Você precisará entrar novamente ao reabrir o app.";
        wq_log(@"EXTERNAL: falha ao salvar credenciais no Keychain (codigo %ld)", (long)error.code);
    }
}

/// Removes key + token + enc_key + mac_key + session_id (logout / fatal error).
/// Keeps the device.id so the same device can log in again after an unbind.
- (void)_clearStoredCredentials
{
    NSError *error = nil;
    if (![EXKeychain clearCredentialsWithError:&error]) {
        wq_log(@"EXTERNAL: falha ao limpar credenciais do Keychain (codigo %ld)", (long)error.code);
    }
    [[EXAPIClient sharedClient] clearSession];
    _token = nil;
    _apiKey = nil;
}

/// Removes only the session material (a 401): the key and the device.id stay
/// so an automatic re-login (or the login screen) can reuse the same key.
- (void)_clearSessionMaterial
{
    NSError *error = nil;
    if (![EXKeychain clearSessionWithError:&error]) {
        wq_log(@"EXTERNAL: falha ao limpar sessao do Keychain (codigo %ld)", (long)error.code);
    }
    [[EXAPIClient sharedClient] clearSession];
    _token = nil;
}

/// Returns the PT-BR security block error when EXSecurityGuard detected a
/// debugger/injection/Frida/jailbreak; nil when the environment is trustworthy.
- (nullable NSError *)_securityBlockedErrorIfNeeded
{
    EXSecurityGuard *guard = [EXSecurityGuard sharedGuard];
    if (![guard isCompromised]) return nil;
    // task-75: best-effort report to the public integrity endpoint (throttled;
    // no key/token); blocked operations never proceed.
    [[EXAPIClient sharedClient] reportIntegrityIfNeeded];
    wq_log(@"EXTERNAL: security guard bloqueou a operacao (ameaca=%ld)", (long)guard.threat);
    return EXMakeError(EXErrorCodeSecurityBlocked, [guard blockedMessage]);
}

- (void)_resetSessionForLogout
{
    self.state = EXSessionStateNeedsLogin;
    self.keyInfo = nil;
    self.functions = @[];
    self.activeFunctionID = nil;
    self.activeAsset = nil;
    self.config = [EXAppConfig defaultConfig];
    self.deviceInfo = [EXDeviceInfo currentDevice];
    self.lastErrorMessage = nil;
    self.warningMessage = nil;
    self.accessState = EXAccessStateUnknown;
    self.accessDetail = @"Ainda não verificamos o acesso ao Free Fire.";
    [self _notifyAccessChanged];
}

#pragma mark Auth flows

- (void)_logSessionState:(NSString *)reason
{
    wq_log(@"EXTERNAL: sessao state=%@ busy=%d reconcile=%d access=%@ funcoes=%lu ativa=%@ (%@)",
           EXSessionStateName(self.state), _busy ? 1 : 0, _reconcileInFlight ? 1 : 0,
           EXAccessStateName(self.accessState), (unsigned long)self.functions.count,
           self.activeFunctionID ?: @"-", reason ?: @"-");
}

- (void)_armAuthWatchdogForGeneration:(NSUInteger)generation
                                 mode:(EXAuthFailureMode)mode
                           completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    __weak EXSession *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(EXSessionAuthTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXSession *s = weakSelf;
        if (!s) return;
        if (generation != s->_authGeneration || !s->_busy) return;
        // Invalidate every pending callback of this attempt: late network
        // responses will see the new generation and be ignored.
        s->_authGeneration++;
        s->_busy = NO;
        NSError *timeout = EXMakeError(EXErrorCodeTimeout,
            @"Tempo esgotado. Verifique sua internet e tente novamente.");
        if (mode == EXAuthFailureModeAutoLogin) {
            s.state = EXSessionStateError;
        } else if (mode == EXAuthFailureModeLogin) {
            s.state = EXSessionStateNeedsLogin;
        } else if (mode == EXAuthFailureModeRelogin) {
            // The old session was already cleared before the re-login attempt.
            s.state = EXSessionStateNeedsLogin;
            s.keyInfo = nil;
            s.functions = @[];
            s.activeFunctionID = nil;
            s.activeAsset = nil;
        }
        // Refresh keeps Authenticated with the current data.
        s.lastErrorMessage = timeout.localizedDescription;
        wq_log(@"EXTERNAL: TIMEOUT de autenticacao apos %.0f s (modo=%ld) -> estado=%@",
               EXSessionAuthTimeout, (long)mode, EXSessionStateName(s.state));
        [s _notifySessionChanged];
        if (completion) completion(NO, timeout);
    });
}

- (void)_finishAuthFailure:(NSError *)error
                      mode:(EXAuthFailureMode)mode
                completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    // Fatal credential errors (invalid/expired/revoked key, device mismatch):
    // the key is useless on this device -> remove it and go to Login with the
    // specific PT-BR message. Network/timeout/rate-limit keep the key.
    BOOL fatal = EXErrorIsCredentialFatal(error);
    if (fatal) [self _clearStoredCredentials];
    _busy = NO;
    if (fatal) {
        self.state = EXSessionStateNeedsLogin;
        self.keyInfo = nil;
        self.functions = @[];
        self.activeFunctionID = nil;
        self.activeAsset = nil;
    } else if (mode == EXAuthFailureModeAutoLogin) {
        // Keep the key; the launch screen offers "Tentar novamente".
        self.state = EXSessionStateError;
    } else if (mode == EXAuthFailureModeLogin) {
        self.state = EXSessionStateNeedsLogin;
    } else if (mode == EXAuthFailureModeRelogin) {
        // The old session is gone and the automatic re-login failed (network):
        // the key stays in the Keychain, but the user must authenticate again.
        self.state = EXSessionStateNeedsLogin;
        self.keyInfo = nil;
        self.functions = @[];
        self.activeFunctionID = nil;
        self.activeAsset = nil;
    }
    // mode == Refresh (non-fatal): keep Authenticated and the current data.
    self.lastErrorMessage = error.localizedDescription;
    wq_log(@"EXTERNAL: autenticacao falhou (modo=%ld codigo=%ld) em %.0f ms -> estado=%@: %@",
           (long)mode, (long)error.code, (CFAbsoluteTimeGetCurrent() - _authStartedAt) * 1000.0,
           EXSessionStateName(self.state), error.localizedDescription ?: @"?");
    [self _notifySessionChanged];
    if (completion) completion(NO, error);
}

/// Called only when /me or /login succeeded. Leaves Loading immediately; the
/// reconcile + access preparation run afterwards and never gate the callback.
- (void)_finishAuthSuccessWithGeneration:(NSUInteger)generation
                              completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    if (generation != _authGeneration) return; // timed out / superseded
    _busy = NO;
    self.lastErrorMessage = nil;
    [self _refreshDeviceInfoFromCache];
    wq_log(@"EXTERNAL: autenticacao OK em %.0f ms -> estado=%@ funcoes=%lu ativa=%@",
           (CFAbsoluteTimeGetCurrent() - _authStartedAt) * 1000.0, EXSessionStateName(self.state),
           (unsigned long)self.functions.count, self.activeFunctionID ?: @"-");
    [self _notifySessionChanged];
    if (completion) completion(YES, nil);
    [self _afterAuthSuccess];
}

- (void)_loginWithKey:(NSString *)key
                  mode:(EXAuthFailureMode)mode
            generation:(NSUInteger)generation
            completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    NSString *trimmed = [key stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) {
        [self _finishAuthFailure:EXMakeError(EXErrorCodeInvalidInput, @"Informe sua key para entrar.") mode:mode completion:completion];
        return;
    }
    NSError *blockedError = [self _securityBlockedErrorIfNeeded];
    if (blockedError) {
        [self _finishAuthFailure:blockedError mode:mode completion:completion];
        return;
    }
    CFAbsoluteTime deviceStart = CFAbsoluteTimeGetCurrent();
    EXDeviceInfo *device = [EXDeviceInfo currentDevice];
    EXSessionLogSlow(@"EXDeviceInfo.currentDevice (login)", deviceStart);
    CFAbsoluteTime apiStart = CFAbsoluteTimeGetCurrent();
    [[EXAPIClient sharedClient] loginWithKey:trimmed device:[device dictionaryForAPI]
                                  completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
        if (generation != self->_authGeneration) return; // late answer after timeout/supersede
        wq_log(@"EXTERNAL: POST /api/external/login respondeu em %.0f ms%@",
               (CFAbsoluteTimeGetCurrent() - apiStart) * 1000.0,
               error ? [NSString stringWithFormat:@" (erro %ld)", (long)error.code] : @"");
        if (error) {
            [self _finishAuthFailure:error mode:mode completion:completion];
            return;
        }
        id rawToken = json[@"token"];
        if (![rawToken isKindOfClass:NSString.class] || ![(NSString *)rawToken length]) {
            [self _finishAuthFailure:EXMakeError(EXErrorCodeInvalidResponse,
                @"Resposta inválida do servidor (token ausente). Tente novamente.") mode:mode completion:completion];
            return;
        }
        CFAbsoluteTime applyStart = CFAbsoluteTimeGetCurrent();
        NSError *applyError = [self _applyPayload:json token:rawToken];
        EXSessionLogSlow(@"aplicar payload de login", applyStart);
        if (applyError) {
            [self _finishAuthFailure:applyError mode:mode completion:completion];
            return;
        }
        CFAbsoluteTime keychainStart = CFAbsoluteTimeGetCurrent();
        [self _saveCredentialsForKey:(self.keyInfo.key.length ? self.keyInfo.key : trimmed) token:rawToken];
        EXSessionLogSlow(@"salvar credenciais no Keychain", keychainStart);
        [self _finishAuthSuccessWithGeneration:generation completion:completion];
    }];
}

- (void)_reloadWithToken:(NSString *)token
                     key:(nullable NSString *)storedKey
                    mode:(EXAuthFailureMode)mode
              generation:(NSUInteger)generation
              completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    CFAbsoluteTime apiStart = CFAbsoluteTimeGetCurrent();
    [[EXAPIClient sharedClient] fetchMeWithToken:token completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
        if (generation != self->_authGeneration) return; // late answer after timeout/supersede
        wq_log(@"EXTERNAL: GET /api/external/me respondeu em %.0f ms%@",
               (CFAbsoluteTimeGetCurrent() - apiStart) * 1000.0,
               error ? [NSString stringWithFormat:@" (erro %ld)", (long)error.code] : @"");
        if (error) {
            if (EXErrorIsUnauthorized(error) && storedKey.length && mode == EXAuthFailureModeAutoLogin) {
                [self _reloginAfterExpiryWithStoredKey:storedKey completion:completion];
                return;
            }
            [self _finishAuthFailure:error mode:mode completion:completion];
            return;
        }
        CFAbsoluteTime applyStart = CFAbsoluteTimeGetCurrent();
        NSError *applyError = [self _applyPayload:json token:token];
        EXSessionLogSlow(@"aplicar payload de /me", applyStart);
        if (applyError) {
            [self _finishAuthFailure:applyError mode:mode completion:completion];
            return;
        }
        // Keep the Keychain in sync with the key returned by /me (it can be
        // normalised by the server) while the token stays the same.
        NSString *key = self.keyInfo.key;
        if (key.length) {
            NSDictionary<NSString *, NSString *> *stored = [EXKeychain loadCredentials];
            if (![stored[@"key"] isEqualToString:key] || ![stored[@"token"] isEqualToString:token]) {
                [self _saveCredentialsForKey:key token:token];
            }
        }
        [self _finishAuthSuccessWithGeneration:generation completion:completion];
    }];
}

/// Called on the main thread when /me answers 401 (restore or refresh). The
/// session material is dropped, the key and device.id are kept, and a fresh v2
/// login is attempted. A new generation invalidates the old watchdog/callbacks
/// and arms a 15 s Relogin watchdog. A network failure keeps the key; fatal
/// credential errors clear it (EXErrorIsCredentialFatal).
- (void)_reloginAfterExpiryWithStoredKey:(NSString *)storedKey
                              completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    if (!storedKey.length) {
        [self _finishAuthFailure:EXNotAuthenticatedError() mode:EXAuthFailureModeRelogin completion:completion];
        return;
    }
    [self _clearSessionMaterial];
    NSUInteger generation = ++self->_authGeneration;
    self->_authStartedAt = CFAbsoluteTimeGetCurrent();
    wq_log(@"EXTERNAL: /me retornou 401; tentando relogin automatico com a chave salva (device.id preservado)");
    [self _armAuthWatchdogForGeneration:generation mode:EXAuthFailureModeRelogin completion:completion];
    [self _loginWithKey:storedKey mode:EXAuthFailureModeRelogin generation:generation completion:completion];
}

- (void)restoreSessionWithCompletion:(void (^_Nullable)(BOOL success, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            self.state = EXSessionStateAuthenticated;
            if (completion) completion((BOOL)YES, nil);
            return;
        }
#endif
        NSError *blockedError = [self _securityBlockedErrorIfNeeded];
        if (blockedError) {
            self.state = EXSessionStateError;
            self.lastErrorMessage = blockedError.localizedDescription;
            wq_log(@"EXTERNAL: restoreSession bloqueado pelo security guard");
            [self _notifySessionChanged];
            if (completion) completion(NO, blockedError);
            return;
        }
        if (self->_busy || self->_reconcileInFlight) {
            if (completion) completion(NO, EXBusyError());
            return;
        }
        CFAbsoluteTime keyStart = CFAbsoluteTimeGetCurrent();
        NSString *key = [EXKeychain loadAPIKey];
        NSString *token = [EXKeychain loadToken];
        NSData *encKey = [EXKeychain loadEncKey];
        NSData *macKey = [EXKeychain loadMacKey];
        NSString *sessionID = [EXKeychain loadSessionID];
        EXSessionLogSlow(@"EXKeychain.loadCredentials (restore)", keyStart);
        if (!key.length && !token.length && encKey == nil && macKey == nil) {
            self->_busy = NO;
            self.state = EXSessionStateNeedsLogin;
            self.lastErrorMessage = nil;
            self.warningMessage = nil;
            wq_log(@"EXTERNAL: restoreSession sem credenciais no Keychain -> NeedsLogin");
            [self _notifySessionChanged];
            if (completion) completion(NO, nil);
            return;
        }
        NSUInteger generation = ++self->_authGeneration;
        self->_authStartedAt = CFAbsoluteTimeGetCurrent();
        self->_busy = YES;
        self.state = EXSessionStateLoading;
        self.lastErrorMessage = nil;
        self.warningMessage = nil;
        BOOL haveSessionMaterial = token.length > 0 && encKey.length == 32 && macKey.length == 32;
        BOOL credentialsPresent = key.length > 0 && haveSessionMaterial;
        BOOL keyPresent = key.length > 0;
        wq_log(@"EXTERNAL: restoreSession inicio (credenciais completas=%d, chave=%d)",
               credentialsPresent ? 1 : 0, keyPresent ? 1 : 0);
        [self _notifySessionChanged];
        [self _armAuthWatchdogForGeneration:generation mode:EXAuthFailureModeAutoLogin completion:completion];
        if (haveSessionMaterial) {
            [[EXAPIClient sharedClient] adoptSessionToken:token encKey:encKey macKey:macKey sessionID:sessionID];
            [self _reloadWithToken:token key:key mode:EXAuthFailureModeAutoLogin generation:generation completion:completion];
        } else if (key.length) {
            // No usable v2 session material (v1 upgrade or interrupted login):
            // log in again with the stored key; the device.id is the same.
            wq_log(@"EXTERNAL: restoreSession sem material v2; refazendo login com a chave salva");
            [[EXAPIClient sharedClient] clearSession];
            [self _loginWithKey:key mode:EXAuthFailureModeAutoLogin generation:generation completion:completion];
        } else {
            // Leftover token/keys without a key: cannot sign nor re-login.
            [self _clearSessionMaterial];
            self->_busy = NO;
            self.state = EXSessionStateNeedsLogin;
            wq_log(@"EXTERNAL: restoreSession sem chave utilizavel -> NeedsLogin");
            [self _notifySessionChanged];
            if (completion) completion(NO, nil);
        }
    });
}

- (void)loginWithKey:(NSString *)key completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
        if (!completion) return;
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            if (!self.isAuthenticated) [self _applySimulatorMock];
            wq_log(@"EXTERNAL: login simulado (EX_DEBUG_MOCK=1)");
            [self _notifySessionChanged];
            completion((BOOL)YES, nil);
            return;
        }
#endif
        if (self->_busy || self->_reconcileInFlight) { completion(NO, EXBusyError()); return; }
        NSUInteger generation = ++self->_authGeneration;
        self->_authStartedAt = CFAbsoluteTimeGetCurrent();
        self->_busy = YES;
        self.state = EXSessionStateLoading;
        self.lastErrorMessage = nil;
        self.warningMessage = nil;
        wq_log(@"EXTERNAL: login inicio");
        [self _notifySessionChanged];
        [self _armAuthWatchdogForGeneration:generation mode:EXAuthFailureModeLogin completion:completion];
        [self _loginWithKey:key ?: @"" mode:EXAuthFailureModeLogin generation:generation completion:completion];
    });
}

- (void)refreshWithCompletion:(void (^_Nullable)(BOOL success, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            if (completion) completion((BOOL)YES, nil);
            return;
        }
#endif
        NSError *blockedError = [self _securityBlockedErrorIfNeeded];
        if (blockedError) {
            self.lastErrorMessage = blockedError.localizedDescription;
            wq_log(@"EXTERNAL: refresh bloqueado pelo security guard");
            [self _notifySessionChanged];
            if (completion) completion(NO, blockedError);
            return;
        }
        if (self->_busy || self->_reconcileInFlight) {
            if (completion) completion(NO, EXBusyError());
            return;
        }
        if (self.state != EXSessionStateAuthenticated || !self->_token.length) {
            if (self.hasStoredCredentials) {
                // Recover from an auto-login error (e.g. offline at launch).
                [self restoreSessionWithCompletion:completion];
            } else if (completion) {
                completion(NO, EXNotAuthenticatedError());
            }
            return;
        }
        NSUInteger generation = ++self->_authGeneration;
        self->_authStartedAt = CFAbsoluteTimeGetCurrent();
        self->_busy = YES;
        self.lastErrorMessage = nil;
        wq_log(@"EXTERNAL: refresh inicio");
        [self _notifySessionChanged];
        [self _armAuthWatchdogForGeneration:generation mode:EXAuthFailureModeRefresh completion:completion];
        NSString *token = self->_token;
        CFAbsoluteTime apiStart = CFAbsoluteTimeGetCurrent();
        [[EXAPIClient sharedClient] fetchMeWithToken:token completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
            if (generation != self->_authGeneration) return; // late after timeout/supersede
            wq_log(@"EXTERNAL: GET /api/external/me (refresh) respondeu em %.0f ms%@",
                   (CFAbsoluteTimeGetCurrent() - apiStart) * 1000.0,
                   error ? [NSString stringWithFormat:@" (erro %ld)", (long)error.code] : @"");
            if (error) {
                if (EXErrorIsUnauthorized(error)) {
                    NSString *storedKey = self->_apiKey.length ? self->_apiKey : [EXKeychain loadAPIKey];
                    if (storedKey.length) {
                        [self _reloginAfterExpiryWithStoredKey:storedKey completion:completion];
                        return;
                    }
                }
                [self _finishAuthFailure:error mode:EXAuthFailureModeRefresh completion:completion];
                return;
            }
            CFAbsoluteTime applyStart = CFAbsoluteTimeGetCurrent();
            NSError *applyError = [self _applyPayload:json token:token];
            EXSessionLogSlow(@"aplicar payload de refresh", applyStart);
            if (applyError) {
                [self _finishAuthFailure:applyError mode:EXAuthFailureModeRefresh completion:completion];
                return;
            }
            [self _finishAuthSuccessWithGeneration:generation completion:completion];
        }];
    });
}

- (void)logoutWithCompletion:(void (^_Nullable)(BOOL success))completion
{
    EXSessionOnMain(^{
        if (self->_busy || self->_reconcileInFlight) {
            if (completion) completion(NO);
            return;
        }
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            self->_mockMode = NO;
            [self _resetSessionForLogout];
            wq_log(@"EXTERNAL: logout simulado (EX_DEBUG_MOCK=1)");
            [self _notifySessionChanged];
            if (completion) completion(YES);
            return;
        }
#endif
        NSString *token = self->_token.length ? self->_token : [EXKeychain loadToken];
        // Best effort: signed POST /api/external/logout (v2) without blocking
        // the UI. A non-nil block is required so the client actually sends it.
        if (token.length) {
            [[EXAPIClient sharedClient] logoutWithToken:token completion:^(BOOL success, NSError *logoutError) {
                (void)success;
                (void)logoutError;
            }];
        }
        // Invalidate any pending auth/access callback and background reconcile.
        self->_authGeneration++;
        self->_accessGeneration++;
        self->_lastReconciledGeneration = 0;
        self->_reconcileInFlight = NO;
        self->_lastPrepareKickTime = 0.0;
        if (self->_preparingAccess) {
            self->_preparingAccess = NO;
            [self _drainPrepareCompletionsWithReady:NO error:EXMakeError(EXErrorCodeCancelled, @"Sessão encerrada.")];
        }
        [self _clearStoredCredentials];
        [self _resetSessionForLogout];
        wq_log(@"EXTERNAL: logout concluido -> NeedsLogin");
        [self _notifySessionChanged];
        if (completion) completion(YES);
    });
}

#pragma mark Backend state helper

- (void)_setBackendFunctionID:(nullable NSString *)functionID
                   completion:(void (^)(NSError *_Nullable error))completion
{
    NSString *token = _token;
    if (!token.length) {
        if (completion) completion(EXNotAuthenticatedError());
        return;
    }
    [[EXAPIClient sharedClient] setFunctionID:functionID token:token completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
        NSError *resultError = error;
        if (!resultError) {
            if (![self _applyActiveFunctionResponse:json]) {
                resultError = EXMakeError(EXErrorCodeInvalidResponse,
                    @"Resposta inválida do servidor ao atualizar a função ativa. Atualize a tela.");
            }
        }
        if (completion) completion(resultError);
    }];
}

#pragma mark Activate / deactivate

- (void)_recoverFromApplyFailure:(NSError *)applyError
                previousActiveID:(nullable NSString *)previousActiveID
                      completion:(void (^)(void))completion
{
    BOOL unchanged = [applyError.userInfo[EXErrorUserInfoTargetUnchangedKey] boolValue];
    // Unchanged file -> backend can safely return to what it was; changed or
    // unknown file -> leave the backend deactivated so the UI does not claim
    // an active function over an unknown file.
    NSString *rollbackID = unchanged ? previousActiveID : nil;
    __weak EXSession *weakSelf = self;
    [self _setBackendFunctionID:rollbackID completion:^(NSError *rollbackError) {
        if (!weakSelf) return;
        if (rollbackError && rollbackID.length) {
            // Could not go back to the previous function: at least turn it off.
            [weakSelf _setBackendFunctionID:nil completion:^(NSError *offError) {
                if (offError) {
                    weakSelf.warningMessage = @"Não foi possível reverter o estado da função no servidor após a falha. "
                                          @"Atualize a tela e verifique a função ativa.";
                } else if (!unchanged) {
                    weakSelf.warningMessage = @"O arquivo do jogo não pôde ser confirmado após a falha. A função foi desativada no servidor; "
                                          @"feche o Free Fire e tente novamente.";
                } else {
                    weakSelf.warningMessage = @"A função anterior não pôde ser restaurada no servidor; a função foi desativada. "
                                          @"Tente ativar novamente.";
                }
                if (completion) completion();
            }];
            return;
        }
        if (rollbackError) {
            weakSelf.warningMessage = @"Não foi possível atualizar o estado da função no servidor após a falha. "
                                  @"Atualize a tela e verifique a função ativa.";
        } else if (!unchanged) {
            weakSelf.warningMessage = @"O arquivo do jogo não pôde ser confirmado após a falha. A função foi desativada no servidor; "
                                  @"feche o Free Fire e tente novamente.";
        }
        if (completion) completion();
    }];
}

- (void)activateFunctionWithID:(NSString *)functionID
                    completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
        if (!completion) return;
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            if (self->_busy) { completion(NO, EXBusyError()); return; }
            EXFunctionInfo *mockFunction = [self functionWithIdentifier:functionID];
            if (!mockFunction) {
                completion(NO, EXMakeError(EXErrorCodeInvalidInput, @"Função inválida. Atualize a tela e tente novamente."));
                return;
            }
            if (!mockFunction.available || !mockFunction.asset) {
                completion(NO, EXMakeError(EXErrorCodeFunctionUnavailable,
                    mockFunction.blockedReasonText ?: @"Esta função não está disponível para ativação agora."));
                return;
            }
            self->_busy = YES;
            self.lastErrorMessage = nil;
            self.warningMessage = nil;
            [self _notifySessionChanged];
            __weak EXSession *weakMock = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                EXSession *s = weakMock;
                if (!s) return;
                [s _mockApplyActiveID:mockFunction.identifier];
                s->_busy = NO;
                wq_log(@"EXTERNAL: ativacao simulada (EX_DEBUG_MOCK=1) %@", mockFunction.identifier);
                [s _notifySessionChanged];
                completion((BOOL)YES, nil);
            });
            return;
        }
#endif
        NSError *blockedError = [self _securityBlockedErrorIfNeeded];
        if (blockedError) {
            self.lastErrorMessage = blockedError.localizedDescription;
            wq_log(@"EXTERNAL: operacao bloqueada pelo security guard");
            [self _notifySessionChanged];
            completion(NO, blockedError);
            return;
        }
        if (self->_busy || self->_reconcileInFlight) { completion(NO, EXBusyError()); return; }
        if (self.state != EXSessionStateAuthenticated || !self->_token.length) {
            completion(NO, EXNotAuthenticatedError());
            return;
        }
        EXFunctionInfo *function = [self functionWithIdentifier:functionID];
        if (!function) {
            completion(NO, EXMakeError(EXErrorCodeInvalidInput, @"Função inválida. Atualize a tela e tente novamente."));
            return;
        }
        if (!function.available || !function.asset) {
            completion(NO, EXMakeError(EXErrorCodeFunctionUnavailable,
                function.blockedReasonText ?: @"Esta função não está disponível para ativação agora."));
            return;
        }
        NSString *previousActiveID = self.activeFunctionID;
        self->_busy = YES;
        self.lastErrorMessage = nil;
        self.warningMessage = nil;
        [self _notifySessionChanged];

        // 1) Activate on the backend first (contract).
        [[EXAPIClient sharedClient] setFunctionID:function.identifier token:self->_token
                                       completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
            if (error) {
                self->_busy = NO;
                [self _handleSessionExpiredIfNeeded:error];
                self.lastErrorMessage = error.localizedDescription;
                [self _notifySessionChanged];
                completion(NO, error);
                return;
            }
            if (![self _applyActiveFunctionResponse:json]) {
                NSError *invalid = EXMakeError(EXErrorCodeInvalidResponse,
                    @"Resposta inválida do servidor ao ativar a função. Atualize a tela e tente novamente.");
                [self _recoverFromApplyFailure:invalid previousActiveID:previousActiveID completion:^{
                    self->_busy = NO;
                    self.lastErrorMessage = invalid.localizedDescription;
                    [self _notifySessionChanged];
                    completion(NO, invalid);
                }];
                return;
            }
            [self _notifySessionChanged];

            // 2+3) Download, validate, backup, wq_write and read-back verify.
            [[EXInjector sharedInjector] applyFunctionAsset:function token:self->_token
                                                 completion:^(NSError *applyError) {
                if (!applyError) {
                    self->_busy = NO;
                    NSString *accessDetail = [EXInjector sharedInjector].lastAccessDetail;
                    if (!accessDetail.length) accessDetail = @"Free Fire localizado.";
                    [self _setAccessState:EXAccessStateReady detail:accessDetail];
                    [self _notifySessionChanged];
                    completion(YES, nil);
                    return;
                }
                [self _updateAccessStateForInjectorError:applyError];
                [self _recoverFromApplyFailure:applyError previousActiveID:previousActiveID completion:^{
                    self->_busy = NO;
                    [self _handleSessionExpiredIfNeeded:applyError];
                    self.lastErrorMessage = applyError.localizedDescription;
                    [self _notifySessionChanged];
                    completion(NO, applyError);
                }];
            }];
        }];
    });
}

- (void)deactivateFunctionWithCompletion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
        if (!completion) return;
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            if (self->_busy) { completion(NO, EXBusyError()); return; }
            self->_busy = YES;
            self.lastErrorMessage = nil;
            self.warningMessage = nil;
            [self _notifySessionChanged];
            __weak EXSession *weakMock = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                EXSession *s = weakMock;
                if (!s) return;
                [s _mockApplyActiveID:nil];
                s->_busy = NO;
                wq_log(@"EXTERNAL: desativacao simulada (EX_DEBUG_MOCK=1)");
                [s _notifySessionChanged];
                completion((BOOL)YES, nil);
            });
            return;
        }
#endif
        NSError *blockedError = [self _securityBlockedErrorIfNeeded];
        if (blockedError) {
            self.lastErrorMessage = blockedError.localizedDescription;
            wq_log(@"EXTERNAL: operacao bloqueada pelo security guard");
            [self _notifySessionChanged];
            completion(NO, blockedError);
            return;
        }
        if (self->_busy || self->_reconcileInFlight) { completion(NO, EXBusyError()); return; }
        if (self.state != EXSessionStateAuthenticated || !self->_token.length) {
            completion(NO, EXNotAuthenticatedError());
            return;
        }
        NSString *previousID = self.activeFunctionID;
        EXAssetInfo *previousAsset = self.activeAsset;
        if (!previousAsset && previousID.length) previousAsset = [self functionWithIdentifier:previousID].asset;
        self->_busy = YES;
        self.lastErrorMessage = nil;
        self.warningMessage = nil;
        [self _notifySessionChanged];

        // 1) Clear the backend selection first; if the local restore then
        // fails, the backend is re-activated so the toggle can stay on.
        __weak EXSession *weakSelf = self;
        [[EXAPIClient sharedClient] setFunctionID:nil token:self->_token
                                       completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
            if (!weakSelf) return;
            if (error) {
                [weakSelf _setBusyFlag:NO];
                [weakSelf _handleSessionExpiredIfNeeded:error];
                weakSelf.lastErrorMessage = error.localizedDescription;
                [weakSelf _notifySessionChanged];
                completion(NO, error);
                return;
            }
            if (![weakSelf _applyActiveFunctionResponse:json]) {
                NSError *invalid = EXMakeError(EXErrorCodeInvalidResponse,
                    @"Resposta inválida do servidor ao desativar a função. Atualize a tela e tente novamente.");
                [weakSelf _setBusyFlag:NO];
                weakSelf.lastErrorMessage = invalid.localizedDescription;
                [weakSelf _notifySessionChanged];
                completion(NO, invalid);
                return;
            }
            [weakSelf _notifySessionChanged];

            // 2) Restore original bytes + read-back verify.
            [[EXInjector sharedInjector] restoreOriginalForAsset:previousAsset completion:^(NSError *restoreError) {
                if (!restoreError) {
                    [weakSelf _setBusyFlag:NO];
                    NSString *accessDetail = [EXInjector sharedInjector].lastAccessDetail;
                    if (!accessDetail.length) accessDetail = @"Free Fire localizado.";
                    [weakSelf _setAccessState:EXAccessStateReady detail:accessDetail];
                    [weakSelf _notifySessionChanged];
                    completion(YES, nil);
                    return;
                }
                [weakSelf _updateAccessStateForInjectorError:restoreError];
                BOOL unchanged = [restoreError.userInfo[EXErrorUserInfoTargetUnchangedKey] boolValue];
                if (unchanged && previousID.length) {
                    // The file still holds the previous injected asset: put the
                    // backend back on the previous function so both agree.
                    [weakSelf _setBackendFunctionID:previousID completion:^(NSError *rollbackError) {
                        if (rollbackError) {
                            weakSelf.warningMessage = @"Não foi possível restaurar o arquivo original nem reativar a função anterior no servidor. "
                                                  @"Atualize a tela e tente novamente.";
                        }
                        [weakSelf _setBusyFlag:NO];
                        [weakSelf _handleSessionExpiredIfNeeded:restoreError];
                        weakSelf.lastErrorMessage = restoreError.localizedDescription;
                        [weakSelf _notifySessionChanged];
                        completion(NO, restoreError);
                    }];
                } else {
                    if (!unchanged) {
                        weakSelf.warningMessage = @"O arquivo do jogo não pôde ser restaurado com segurança e a função foi desativada no servidor. "
                                              @"Feche o Free Fire e ative novamente para regularizar.";
                    }
                    [weakSelf _setBusyFlag:NO];
                    [weakSelf _handleSessionExpiredIfNeeded:restoreError];
                    weakSelf.lastErrorMessage = restoreError.localizedDescription;
                    [weakSelf _notifySessionChanged];
                    completion(NO, restoreError);
                }
            }];
        }];
    });
}

#pragma mark Reconciliation

- (void)_reconcileAfterRefreshWithCompletion:(void (^)(void))completion
{
    void (^finish)(void) = ^{ if (completion) completion(); };
    NSString *activeID = self.activeFunctionID;
    EXAssetInfo *activeAsset = self.activeAsset;
    EXFunctionInfo *activeFunction = activeID.length ? [self functionWithIdentifier:activeID] : nil;
    if (activeID.length && !activeAsset) activeAsset = activeFunction.asset;

    __weak EXSession *weakSelf = self;
    [[EXInjector sharedInjector] currentLocalStateWithCompletion:^(EXLocalApplyState *local, NSError *stateError) {
        if (!weakSelf) { finish(); return; }
        if (!local) {
            if (activeID.length) {
                weakSelf.warningMessage = [NSString stringWithFormat:@"A função %@ está ativa no servidor, mas não foi possível verificar o arquivo do jogo neste aparelho. Ative-a novamente.", activeID];
            }
            finish();
            return;
        }
        if (!activeID.length) {
            // Backend says nothing is active.
            if (local.state == EXAppliedStateApplied) {
                // The app had left an injected file; put the original back so
                // the device matches the backend.
                [[EXInjector sharedInjector] restoreOriginalWithCompletion:^(NSError *restoreError) {
                    if (restoreError) {
                        weakSelf.warningMessage = [NSString stringWithFormat:@"A função ativa foi desativada no servidor, mas o arquivo do jogo não pôde ser restaurado automaticamente: %@",
                                               restoreError.localizedDescription];
                    }
                    finish();
                }];
                return;
            }
            if (local.state == EXAppliedStateDivergent) {
                weakSelf.warningMessage = @"O arquivo do jogo está diferente do backup original (o Free Fire pode ter sido atualizado). "
                                      @"Ative uma função novamente para reaplicar com segurança.";
                finish();
                return;
            }
            finish();
            return;
        }

        // Backend reports an active function.
        if (!activeFunction || !activeAsset) {
            weakSelf.warningMessage = [NSString stringWithFormat:@"A função %@ está ativa no servidor, mas não está disponível neste aparelho. Atualize a tela ou desative e ative novamente.", activeID];
            finish();
            return;
        }
        // Direct raw replacement: the active asset is always compared by the
        // RAW SHA-1, independently of the local file's old magic.
        BOOL matchesActive = EXDigestsEqual(local.currentSha1Hex, activeAsset.rawSha1);
        if (local.state == EXAppliedStateApplied && matchesActive &&
            [local.appliedFunctionID isEqualToString:activeID]) {
            // In sync; nothing to do.
            finish();
            return;
        }
        if (local.state == EXAppliedStateDivergent) {
            if (stateError) {
                weakSelf.warningMessage = [NSString stringWithFormat:@"A função %@ está ativa no servidor, mas %@ Ative-a novamente para regularizar.", activeID, stateError.localizedDescription];
            } else {
                weakSelf.warningMessage = [NSString stringWithFormat:@"A função %@ está ativa no servidor, mas o arquivo do jogo está diferente do backup original (o Free Fire pode ter sido atualizado). Ative a função novamente para reaplicar com segurança.", activeID];
            }
            finish();
            return;
        }
        if (local.state == EXAppliedStateNoBackup) {
            weakSelf.warningMessage = [NSString stringWithFormat:@"A função %@ está ativa no servidor, mas não há backup local neste aparelho para confirmar o arquivo do jogo. Ative a função novamente para reaplicar com segurança.", activeID];
            finish();
            return;
        }
        // Original, applied-with-another-function/asset or target-missing (game
        // update created a new path): reapply the active asset and verify.
        [[EXInjector sharedInjector] applyFunctionAsset:activeFunction token:[weakSelf _currentToken]
                                             completion:^(NSError *applyError) {
            if (!applyError) {
                finish();
                return;
            }
            [weakSelf _updateAccessStateForInjectorError:applyError];
            [weakSelf _handleSessionExpiredIfNeeded:applyError];
            BOOL unchanged = [applyError.userInfo[EXErrorUserInfoTargetUnchangedKey] boolValue];
            NSString *rollbackID = nil;
            if (unchanged && local.state == EXAppliedStateApplied && local.appliedFunctionID.length &&
                ![local.appliedFunctionID isEqualToString:activeID]) {
                rollbackID = local.appliedFunctionID;
            }
            [weakSelf _setBackendFunctionID:rollbackID completion:^(NSError *rollbackError) {
                if (rollbackError && rollbackID.length) {
                    [weakSelf _setBackendFunctionID:nil completion:^(NSError *__unused offError) {
                        weakSelf.warningMessage = [NSString stringWithFormat:@"A função %@ está ativa no servidor, mas não pôde ser reaplicada ao jogo: %@ Ative novamente.", activeID, applyError.localizedDescription];
                        finish();
                    }];
                } else if (rollbackError) {
                    weakSelf.warningMessage = [NSString stringWithFormat:@"A função %@ não pôde ser reaplicada ao jogo (%@) e o estado do servidor não pôde ser atualizado. Atualize a tela e tente novamente.", activeID, applyError.localizedDescription];
                    finish();
                } else {
                    NSString *tail = rollbackID.length
                        ? [NSString stringWithFormat:@"A função anterior (%@) foi mantida no servidor.", rollbackID]
                        : @"A função foi desativada no servidor. Ative-a novamente.";
                    weakSelf.warningMessage = [NSString stringWithFormat:@"A função %@ não pôde ser reaplicada ao jogo: %@ %@", activeID, applyError.localizedDescription, tail];
                    finish();
                }
            }];
        }];
    }];
}

/// Runs after auth success: starts access preparation but NEVER waits for it.
- (void)_afterAuthSuccess
{
    if (!self.isAuthenticated) return;
    [self _refreshDeviceInfoFromCache];
    [self _kickAccessPreparation];
    if (self.accessState == EXAccessStateReady) [self _startReconcileIfNeeded];
}

/// Background reconciliation of the backend active_function with the local
/// game file. It runs only after access is Ready, owns _reconcileInFlight (also
/// reflected by isBusy) and has a 25 s watchdog so the UI can never stay
/// locked on it. It never runs before the login/launch completion.
- (void)_startReconcileIfNeeded
{
    if (!self.isAuthenticated) return;
    if (self.accessState != EXAccessStateReady) return;
    if (_reconcileInFlight) return;
    if (_lastReconciledGeneration == _authGeneration) return;
    NSUInteger generation = _authGeneration;
    _reconcileInFlight = YES;
    wq_log(@"EXTERNAL: reconcile inicio (geracao %lu)", (unsigned long)generation);
    [self _notifySessionChanged];
    __block BOOL finished = NO;
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    __weak EXSession *weakSelf = self;
    void (^finish)(void) = ^{
        EXSession *s = weakSelf;
        if (finished) {
            // A watchdog already cleared the busy flag; if this is still the
            // same auth generation, let the UI refresh when the late work ends.
            if (s && generation == s->_authGeneration) {
                wq_log(@"EXTERNAL: reconcile tardio terminou em %.0f ms (geracao %lu)",
                       (CFAbsoluteTimeGetCurrent() - start) * 1000.0, (unsigned long)generation);
                [s _notifySessionChanged];
            }
            return;
        }
        finished = YES;
        if (!s) return;
        s->_reconcileInFlight = NO;
        wq_log(@"EXTERNAL: reconcile terminou em %.0f ms (geracao %lu)",
               (CFAbsoluteTimeGetCurrent() - start) * 1000.0, (unsigned long)generation);
        if (generation == s->_authGeneration) {
            s->_lastReconciledGeneration = generation;
            [s _notifySessionChanged];
        }
    };
    [self _reconcileAfterRefreshWithCompletion:^{ finish(); }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(EXSessionReconcileTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        EXSession *s = weakSelf;
        if (!s || finished) return;
        if (generation != s->_authGeneration || !s->_reconcileInFlight) return;
        finished = YES;
        s->_reconcileInFlight = NO;
        s->_lastReconciledGeneration = generation;
        s.warningMessage = @"A verificação da função ativa está demorando mais que o normal e continuará em segundo plano. Se a função aparecer como ativa mas o jogo não mudar, ative-a novamente.";
        wq_log(@"EXTERNAL: TIMEOUT do reconcile apos %.0f s", EXSessionReconcileTimeout);
        [s _notifySessionChanged];
    });
}

#pragma mark Access preparation

- (void)_drainPrepareCompletionsWithReady:(BOOL)ready error:(NSError *_Nullable)error
{
    if (!_prepareCompletions.count) return;
    NSArray *completions = [_prepareCompletions copy];
    [_prepareCompletions removeAllObjects];
    for (void (^completion)(BOOL, NSError *) in completions) completion(ready, error);
}

- (void)_kickAccessPreparation
{
    if (_preparingAccess || self.accessState == EXAccessStateReady) return;
    // Debounce duplicate automatic kicks (e.g. auth success + home viewDidAppear).
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (_lastPrepareKickTime > 0.0 && now - _lastPrepareKickTime < 1.0) return;
    _lastPrepareKickTime = now;
    [self prepareAccessWithCompletion:nil];
}

- (void)prepareAccessWithCompletion:(void (^_Nullable)(BOOL ready, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            if (self.accessState != EXAccessStateReady) {
                [self _setAccessState:EXAccessStateReady detail:@"Free Fire localizado (mock de simulador)."];
                [self _notifySessionChanged];
            }
            if (completion) completion(YES, nil);
            return;
        }
#endif
        if (completion) [self->_prepareCompletions addObject:[completion copy]];
        if (self->_preparingAccess) return;
        if (self.accessState == EXAccessStateReady) {
            [self _drainPrepareCompletionsWithReady:YES error:nil];
            [self _startReconcileIfNeeded];
            return;
        }
        self->_preparingAccess = YES;
        NSUInteger accessGen = ++self->_accessGeneration;
        self->_lastPrepareKickTime = CFAbsoluteTimeGetCurrent();
        [self _setAccessState:EXAccessStatePreparing detail:@"Verificando o acesso ao Free Fire…"];
        [self _notifySessionChanged];
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        wq_log(@"EXTERNAL: prepareAccess inicio");
        __weak EXSession *weakSelf = self;
        [[EXInjector sharedInjector] prepareAccessWithCompletion:^(BOOL ready, NSError *error) {
            EXSession *s = weakSelf;
            if (!s) return;
            if (accessGen != s->_accessGeneration) {
                wq_log(@"EXTERNAL: prepareAccess antigo ignorado (geracao %lu != %lu)",
                       (unsigned long)accessGen, (unsigned long)s->_accessGeneration);
                return;
            }
            s->_preparingAccess = NO;
            if (ready) {
                NSString *detail = [EXInjector sharedInjector].lastAccessDetail;
                [s _setAccessState:EXAccessStateReady detail:detail.length ? detail : @"Free Fire localizado."];
            } else {
                NSError *effective = error ?: EXMakeError(EXErrorCodeNoContainer, @"Não foi possível acessar os dados do Free Fire.");
                EXErrorCode code = (EXErrorCode)effective.code;
                EXAccessState state = EXAccessStateError;
                if (code == EXErrorCodeNeedsCarrier) state = EXAccessStateNeedsCarrier;
                else if (code == EXErrorCodeNeedsKernel) state = EXAccessStateNeedsKernel;
                else if (code == EXErrorCodeNoContainer || code == EXErrorCodeTargetNotFound ||
                         code == EXErrorCodeUnsupportedIOS || code == EXErrorCodeInvalidTargetFormat ||
                         code == EXErrorCodeTimeout) state = EXAccessStateNeedsAccess;
                [s _setAccessState:state detail:effective.localizedDescription ?: @"Não foi possível acessar os dados do Free Fire."];
            }
            wq_log(@"EXTERNAL: prepareAccess terminou em %.0f ms (ready=%d estado=%@)",
                   (CFAbsoluteTimeGetCurrent() - start) * 1000.0, ready ? 1 : 0, EXAccessStateName(s.accessState));
            [s _refreshDeviceInfoFromCache];
            [s _notifySessionChanged];
            if (ready) [s _startReconcileIfNeeded];
            [s _drainPrepareCompletionsWithReady:ready error:ready ? nil : (error ?: EXMakeError(EXErrorCodeNoContainer, @"Não foi possível acessar os dados do Free Fire."))];
        }];
        // Watchdog: if the injector blocks (WQ/hotd0g/scan), report a clear
        // error and allow retry instead of hanging on "Preparando acesso...".
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(EXSessionPrepareTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            EXSession *s = weakSelf;
            if (!s) return;
            if (accessGen != s->_accessGeneration || !s->_preparingAccess) return;
            s->_accessGeneration++;
            s->_preparingAccess = NO;
            NSError *timeoutError = EXMakeError(EXErrorCodeTimeout,
                @"A preparação do acesso demorou demais. Feche o Free Fire e toque em Tentar novamente.");
            wq_log(@"EXTERNAL: TIMEOUT do prepareAccess apos %.0f s", EXSessionPrepareTimeout);
            [s _refreshDeviceInfoFromCache];
            [s _setAccessState:EXAccessStateNeedsAccess detail:timeoutError.localizedDescription];
            [s _notifySessionChanged];
            [s _drainPrepareCompletionsWithReady:NO error:timeoutError];
        });
    });
}

- (void)requestCarrierSetupFromViewController:(UIViewController *)viewController
                                    completion:(void (^_Nullable)(BOOL ready, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            if (completion) completion(YES, nil);
            return;
        }
#endif
        if (self->_busy || self->_reconcileInFlight) {
            if (completion) completion(NO, EXBusyError());
            return;
        }
        [[EXInjector sharedInjector] presentCarrierPickerFromViewController:viewController
            completion:^(BOOL saved, NSError *error) {
                if (!saved) {
                    if (completion) completion(NO, error ?: EXMakeError(EXErrorCodeCancelled, @"Seleção de pasta cancelada."));
                    return;
                }
                // A saved bookmark is not proof of access: run the full
                // preparation again and only then report ready.
                [self prepareAccessWithCompletion:^(BOOL ready, NSError *prepareError) {
                    if (completion) completion(ready, prepareError);
                }];
            }];
    });
}

- (void)activateKernelAccessWithCompletion:(void (^_Nullable)(BOOL ready, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            // The simulator never runs the kernel chain.
            if (completion) completion(NO, EXMakeError(EXErrorCodeUnsupportedIOS,
                @"A rota kernel não está disponível no simulador. Use um iPhone real."));
            return;
        }
#endif
        if (![EXKernelExploit isSupported]) {
            NSString *reason = [EXKernelExploit unsupportedReason] ?: @"A rota kernel não é suportada neste aparelho.";
            if (completion) completion(NO, EXMakeError(EXErrorCodeUnsupportedIOS, reason));
            return;
        }
        if (self->_preparingAccess || self->_busy || self->_reconcileInFlight) {
            if (completion) completion(NO, EXBusyError());
            return;
        }
        // Already active (or the single attempt already failed): just run the
        // normal preparation — never re-run the chain automatically.
        if ([EXKernelExploit isActive] || [EXKernelExploit state] == EXKernelStateFailed) {
            [self prepareAccessWithCompletion:completion];
            return;
        }
        if ([EXKernelExploit state] == EXKernelStateRunning) {
            if (completion) completion(NO, EXBusyError());
            return;
        }
        self->_preparingAccess = YES;
        NSUInteger accessGen = ++self->_accessGeneration;
        [self _setAccessState:EXAccessStatePreparing
                       detail:@"Ativando acesso kernel… O aparelho pode ficar alguns segundos sem responder. Não feche o app."];
        [self _notifySessionChanged];
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        wq_log(@"EXTERNAL: activateKernelAccess inicio (iOS %@)", [EXKernelExploit osVersionText]);
        __weak EXSession *weakSelf = self;
        [EXKernelExploit runWithCompletion:^(EXKernelVerdict verdict, NSError *_Nullable error) {
            EXSession *s = weakSelf;
            if (!s) return;
            if (accessGen != s->_accessGeneration) {
                wq_log(@"EXTERNAL: activateKernelAccess antigo ignorado (geracao %lu != %lu)",
                       (unsigned long)accessGen, (unsigned long)s->_accessGeneration);
                return;
            }
            s->_preparingAccess = NO;
            wq_log(@"EXTERNAL: activateKernelAccess terminou em %.0f ms (verdict=%ld)",
                   (CFAbsoluteTimeGetCurrent() - start) * 1000.0, (long)verdict);
            [s _refreshDeviceInfoFromCache];
            if (verdict == EXKernelVerdictFull || verdict == EXKernelVerdictLimited) {
                [s _notifySessionChanged];
                [s prepareAccessWithCompletion:completion];
                return;
            }
            // Kernel failed → fall back to hotd0g; surface the real diagnostic.
            NSString *diagnostic = [EXKernelExploit lastDiagnostic];
            s.warningMessage = diagnostic.length
                ? [NSString stringWithFormat:@"A rota kernel falhou: %@ Usando a rota alternativa (hotd0g).", diagnostic]
                : @"A rota kernel falhou. Usando a rota alternativa (hotd0g).";
            [s _notifySessionChanged];
            [s prepareAccessWithCompletion:^(BOOL ready, NSError *_Nullable prepareError) {
                (void)ready;
                // The kernel attempt itself failed: always report ready=NO with
                // the real diagnostic so the UI shows "Não foi possível ativar o
                // acesso kernel" + the fallback notice. The hotd0g preparation
                // runs meanwhile and its state (Ready/NeedsCarrier/…) is what
                // the Home banner reflects once the alert is dismissed.
                NSString *kernelText = diagnostic.length
                    ? [NSString stringWithFormat:@"A rota kernel falhou: %@", diagnostic]
                    : @"A rota kernel falhou.";
                NSString *message = [kernelText stringByAppendingString:@" A rota hotd0g será usada como alternativa."];
                if (prepareError.localizedDescription.length &&
                    prepareError.code != EXErrorCodeNeedsCarrier &&
                    prepareError.code != EXErrorCodeCancelled) {
                    message = [message stringByAppendingFormat:@" %@", prepareError.localizedDescription];
                }
                NSError *effective = EXMakeError(prepareError ? prepareError.code : (error ? error.code : EXErrorCodeUnknown), message);
                if (completion) completion(NO, effective);
            }];
        }];
        // Watchdog: the kernel chain may legitimately take 10–40 s. If it has
        // not returned in 120 s, report a clear state instead of hanging.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(EXSessionKernelTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            EXSession *s = weakSelf;
            if (!s) return;
            if (accessGen != s->_accessGeneration || !s->_preparingAccess) return;
            s->_accessGeneration++;
            s->_preparingAccess = NO;
            NSError *timeoutError = EXMakeError(EXErrorCodeTimeout,
                @"A ativação do acesso kernel demorou demais (120 s). O app vai usar a rota hotd0g. Se o aparelho continuar instável, reinicie-o. Diagnóstico em Documentos/EXTERNALIOS/kernel-debug.log.");
            [EXKernelExploit noteFallbackWithDiagnostic:
                @"Tempo esgotado (120 s) na cadeia de kernel; a rota hotd0g foi mantida como alternativa. Diagnóstico em Documentos/EXTERNALIOS/kernel-debug.log."];
            wq_log(@"EXTERNAL: TIMEOUT do activateKernelAccess apos %.0f s", EXSessionKernelTimeout);
            s.warningMessage = timeoutError.localizedDescription;
            [s _refreshDeviceInfoFromCache];
            [s _notifySessionChanged];
            [s prepareAccessWithCompletion:^(BOOL ready, NSError *_Nullable prepareError) {
                (void)ready;
                (void)prepareError;
                if (completion) completion(NO, timeoutError);
            }];
        });
    });
}

#if EXTERNAL_SIMULATOR
#pragma mark - Simulator mock (EX_DEBUG_MOCK=1; EXTERNAL_SIMULATOR builds only)

- (void)_applySimulatorMock
{
    long long now = (long long)[NSDate.date timeIntervalSince1970];
    NSData *fakeRaw = [@"EXTERNAL IOS simulator mock asset (no real bytes)" dataUsingEncoding:NSUTF8StringEncoding];
    NSString *fakeSha = EXSHA1Base64String(fakeRaw);
    NSArray<NSString *> *ids = @[@"ext_hs_alto", @"ext_hs_alto_antena", @"ext_hs_pescoco", @"ext_hs_pescoco_antena",
                                 @"ext_hs_peito", @"ext_hs_peito_antena", @"ext_bala_magica", @"ext_bala_magica_antena"];
    NSArray<NSString *> *names = @[@"HS ALTO", @"HS ALTO + ANTENA", @"HS PESCOÇO", @"HS PESCOÇO + ANTENA",
                                   @"HS PEITO", @"HS PEITO + ANTENA", @"BALA MÁGICA", @"BALA MÁGICA + ANTENA"];
    NSArray<NSString *> *icons = @[@"head", @"head", @"neck", @"neck", @"chest", @"chest", @"bullet", @"bullet"];
    NSArray<NSString *> *summaries = @[@"Headshot alto", @"Headshot alto + antena", @"Headshot no pescoço",
                                       @"Headshot no pescoço + antena", @"Headshot no peito", @"Headshot no peito + antena",
                                       @"Bala mágica", @"Bala mágica + antena"];
    NSMutableArray<NSDictionary *> *functionDicts = [NSMutableArray arrayWithCapacity:ids.count];
    for (NSUInteger i = 0; i < ids.count; i++) {
        BOOL maintenance = (i == 5 || i == 6);
        BOOL hasAsset = (i != 6 && i != 7);
        NSString *state = maintenance ? @"maintenance" : @"active";
        NSDictionary *asset = nil;
        if (hasAsset) {
            asset = @{ @"id": [NSString stringWithFormat:@"mock-asset-%lu", (unsigned long)i],
                       @"filename": @"assetindexer.mock",
                       @"game_version": @"1.0.0-mock",
                       @"raw_sha1": fakeSha, @"raw_size": @(fakeRaw.length),
                       @"gzip_sha1": fakeSha, @"gzip_size": @(fakeRaw.length),
                       @"gzip_wire": @"", @"uploaded_at": @(now) };
        }
        BOOL available = [state isEqualToString:@"active"] && asset != nil;
        [functionDicts addObject:@{
            @"id": ids[i], @"name": names[i], @"description": summaries[i], @"icon": icons[i],
            @"sort_order": @(101 + (NSInteger)i), @"state": state,
            @"available": @(available), @"active": @(i == 0),
            @"asset": asset ?: NSNull.null,
        }];
    }
    id asset0 = functionDicts.firstObject[@"asset"];
    NSDictionary *payload = @{
        @"ok": @YES,
        @"key": @{ @"key": [NSString stringWithFormat:@"%@-%@-%@", @"DEMO", @"MOCK", @"0001"], @"status": @"active", @"days": @7,
                   @"activated_at": @(now - 3600), @"expires_at": @(now + 6 * 86400),
                   @"remaining_seconds": @(6 * 86400) },
        @"device": [self.deviceInfo dictionaryForAPI] ?: @{},
        @"functions": functionDicts,
        @"active_function": @"ext_hs_alto",
        @"active_asset": asset0 ?: NSNull.null,
        @"config": @{ @"game_bundle": @"com.dts.freefireth", @"target": @"avatar/assetindexer",
                      @"supported_ios_min": @"15.0" },
    };
    NSError *error = [self _applyPayload:payload token:nil];
    if (error) {
        wq_log(@"EXTERNAL: mock de simulador falhou ao aplicar payload: %@", error.localizedDescription ?: @"?");
        return;
    }
    self->_accessState = EXAccessStateReady;
    self->_accessDetail = @"Free Fire localizado (mock de simulador).";
#if EXTERNAL_SIMULATOR
    // Simulator-only visual states for the smoke (EX_DEBUG_ACCESS=needsCarrier)
    // so the "Acesso necessário" banner/CTA can be captured without a device.
    // Never compiled into the device build.
    NSString *debugAccess = NSProcessInfo.processInfo.environment[@"EX_DEBUG_ACCESS"];
    if ([debugAccess isEqualToString:@"needsCarrier"]) {
        self->_accessState = EXAccessStateNeedsCarrier;
        self->_accessDetail = @"O iOS 18 usa a rota hotd0g e precisa de uma pasta em “No Meu iPhone”. Toque em “Configurar acesso hotd0g”.";
    } else if ([debugAccess isEqualToString:@"needsKernel"]) {
        self->_accessState = EXAccessStateNeedsKernel;
        self->_accessDetail = @"O iOS 18.2.1 suporta a rota kernel. Ative o acesso kernel na aba Início — o aparelho pode travar ou reiniciar durante a ativação.";
    }
#endif
    self->_lastReconciledGeneration = self->_authGeneration; // 0 == 0: no auto reconcile in mock
    self->_reconcileInFlight = NO;
    wq_log(@"EXTERNAL: MOCK de simulador ativo (EX_DEBUG_MOCK=1): Authenticated, 8 funcoes, sem rede/Keychain");
}

- (void)_mockApplyActiveID:(nullable NSString *)activeID
{
    NSMutableArray<EXFunctionInfo *> *flagged = [NSMutableArray arrayWithCapacity:self.functions.count];
    for (EXFunctionInfo *function in self.functions) {
        BOOL active = activeID.length > 0 && [function.identifier isEqualToString:activeID];
        [flagged addObject:[function functionWithActive:active]];
    }
    self.functions = flagged;
    self.activeFunctionID = activeID.length > 0 ? activeID : nil;
    self.activeAsset = activeID.length > 0 ? [self functionWithIdentifier:activeID].asset : nil;
}
#endif

@end
