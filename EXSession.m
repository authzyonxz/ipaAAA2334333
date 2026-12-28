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
#import "EXSessionCertificate.h"
#import "EXKernelExploit.h"

#pragma clang diagnostic ignored "-Warc-retain-cycles"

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

/// task-79: obvious forged markers from the @IOSIPACrack payload (token
/// FORGED_…, key/masked XXXX-****-****-XXXX). A real server payload never has
/// them; the signed session_cert is the cryptographic check, this is an
/// independent tripwire for the known crack/repackaged payloads.
static BOOL EXSessionStringHasForgedMarker(id value)
{
    if (![value isKindOfClass:NSString.class] || ![(NSString *)value length]) return NO;
    NSString *text = (NSString *)value;
    NSString *upper = text.uppercaseString;
    return [upper rangeOfString:@"FORGED_"].location != NSNotFound ||
           [upper rangeOfString:@"XXXX-****-****"].location != NSNotFound ||
           [upper rangeOfString:@"XXXX-****-****-XXXX"].location != NSNotFound;
}

static BOOL EXSessionObjectHasForgedMarker(id value, NSUInteger depth)
{
    if (depth > 4 || value == nil) return NO;
    if (EXSessionStringHasForgedMarker(value)) return YES;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)value) {
            if (EXSessionObjectHasForgedMarker(item, depth + 1)) return YES;
        }
    } else if ([value isKindOfClass:NSDictionary.class]) {
        for (id item in [(NSDictionary *)value allValues]) {
            if (EXSessionObjectHasForgedMarker(item, depth + 1)) return YES;
        }
    }
    return NO;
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

/// task-89: which backend mutation POST /function just performed. Needed to
/// validate exactly the right activation ticket / resulting active state
/// (the response has no `function_id`; contract §3 keeps the shape minimal).
typedef NS_ENUM(NSInteger, EXSessionFunctionAction) {
    EXSessionFunctionActionActivate = 0,
    EXSessionFunctionActionDeactivate,
    EXSessionFunctionActionDeactivateAll,
};

#pragma mark - Readwrite extensions

@interface EXSession ()
@property (nonatomic, readwrite) EXSessionState state;
@property (nonatomic, strong, readwrite, nullable) EXKeyInfo *keyInfo;
@property (nonatomic, copy, readwrite) NSArray<EXFunctionInfo *> *functions;
@property (nonatomic, copy, readwrite, nullable) NSString *activeFunctionID;
@property (nonatomic, strong, readwrite, nullable) EXAssetInfo *activeAsset;
@property (nonatomic, copy, readwrite) NSSet<NSString *> *activeFunctionIDs;
@property (nonatomic, copy, readwrite, nullable) NSString *activeHologramID;
@property (nonatomic, strong, readwrite, nullable) EXAssetInfo *activeHologramAsset;
@property (nonatomic, strong, readwrite) EXAppConfig *config;
@property (nonatomic, strong, readwrite) EXDeviceInfo *deviceInfo;
@property (nonatomic, readwrite) EXAccessState accessState;
@property (nonatomic, copy, readwrite) NSString *accessDetail;
@property (nonatomic, copy, readwrite, nullable) NSString *lastErrorMessage;
@property (nonatomic, copy, readwrite, nullable) NSString *warningMessage;
- (void)_persistSessionCertificate;
- (void)_finishSessionCertificateFailure:(NSError *)error;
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
    NSError *_lastActiveResponseError;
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
    _activeFunctionIDs = [NSSet set];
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
    [self _resetActiveFunctionState];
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

- (BOOL)isFunctionActive:(NSString *)functionID
{
    return [functionID isKindOfClass:NSString.class] && [self.activeFunctionIDs containsObject:functionID];
}

- (void)_resetActiveFunctionState
{
    self.activeFunctionIDs = [NSSet set];
    self.activeHologramID = nil;
    self.activeHologramAsset = nil;
}

/// task-89: derive the active state from the payload. Build >= 24 uses the
/// signed `active_functions` set (1 HS + HOLOGRAMA; ordered by sort_order);
/// builds 22/23 keep the legacy single HS slot (`active_function`) and ignore
/// the additive dual fields (backend contract §6).
- (BOOL)_parseActiveStateFromPayload:(NSDictionary *)json
                           functions:(NSArray<EXFunctionInfo *> *)functions
                           activeIDs:(NSSet<NSString *> *_Nullable *_Nullable)outIDs
                                hsID:(NSString *_Nullable *_Nullable)outHS
                             hsAsset:(EXAssetInfo *_Nullable *_Nullable)outHSAsset
                              holoID:(NSString *_Nullable *_Nullable)outHolo
                           holoAsset:(EXAssetInfo *_Nullable *_Nullable)outHoloAsset
                             flagged:(NSArray<EXFunctionInfo *> *_Nullable *_Nullable)outFlagged
                               error:(NSError *_Nullable *_Nullable)outError
{
    NSMutableDictionary<NSString *, EXFunctionInfo *> *byID = [NSMutableDictionary dictionary];
    for (EXFunctionInfo *function in functions) {
        if (function.identifier.length) byID[function.identifier] = function;
    }
    BOOL dual = [EXSessionCertificate isDualActiveRequired];
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    if (dual) {
        id raw = json[@"active_functions"];
        if (![raw isKindOfClass:NSArray.class]) {
            if (outError) *outError = EXMakeError(EXErrorCodeInvalidResponse,
                @"Resposta inválida do servidor (funções ativas ausentes). Atualize a tela.");
            return NO;
        }
        for (id item in (NSArray *)raw) {
            if (![item isKindOfClass:NSString.class] || ![(NSString *)item length] ||
                byID[item] == nil || [seen containsObject:item]) {
                if (outError) *outError = EXMakeError(EXErrorCodeInvalidResponse,
                    @"Resposta inválida do servidor (funções ativas inconsistentes). Atualize a tela.");
                return NO;
            }
            [seen addObject:item];
            [ids addObject:item];
        }
    } else {
        id rawActive = json[@"active_function"];
        if ([rawActive isKindOfClass:NSString.class] && [(NSString *)rawActive length] &&
            byID[rawActive] != nil) {
            [ids addObject:(NSString *)rawActive];
            [seen addObject:(NSString *)rawActive];
        }
    }
    [ids sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSInteger oa = byID[a].sortOrder, ob = byID[b].sortOrder;
        if (oa != ob) return oa < ob ? NSOrderedAscending : NSOrderedDescending;
        return [a compare:b];
    }];
    NSString *hsID = nil, *holoID = nil;
    NSUInteger hsCount = 0, holoCount = 0;
    for (NSString *identifier in ids) {
        if (EXFunctionIdentifierIsHologram(identifier)) {
            holoCount++;
            if (!holoID.length) holoID = identifier;
        } else {
            hsCount++;
            if (!hsID.length) hsID = identifier;
        }
    }
    if ((dual && (hsCount > 1 || holoCount > 1)) ||
        (hsCount > 1)) {
        if (outError) *outError = EXMakeError(EXErrorCodeInvalidResponse,
            @"Resposta inválida do servidor (mais de uma função ativa no mesmo slot). Atualize a tela.");
        return NO;
    }
    NSMutableArray<EXFunctionInfo *> *flagged = [NSMutableArray arrayWithCapacity:functions.count];
    for (EXFunctionInfo *function in functions) {
        [flagged addObject:[function functionWithActive:[seen containsObject:function.identifier]]];
    }
    EXAssetInfo *hsAsset = nil;
    if (hsID.length) {
        id rawAsset = json[@"active_asset"];
        if ([rawAsset isKindOfClass:NSDictionary.class]) hsAsset = [EXAssetInfo assetInfoWithDictionary:rawAsset];
        if (!hsAsset) hsAsset = byID[hsID].asset;
    }
    EXAssetInfo *holoAsset = nil;
    if (holoID.length) {
        id rawHoloAsset = json[@"active_hologram_asset"];
        if ([rawHoloAsset isKindOfClass:NSDictionary.class]) holoAsset = [EXAssetInfo assetInfoWithDictionary:rawHoloAsset];
        if (!holoAsset) holoAsset = byID[holoID].asset;
    }
    if (outIDs) *outIDs = [NSSet setWithArray:ids];
    if (outHS) *outHS = hsID;
    if (outHSAsset) *outHSAsset = hsAsset;
    if (outHolo) *outHolo = holoID;
    if (outHoloAsset) *outHoloAsset = holoAsset;
    if (outFlagged) *outFlagged = [flagged copy];
    return YES;
}

#pragma mark Payload handling

- (NSError *)_applyPayload:(NSDictionary *)json token:(nullable NSString *)token
{
    // task-79: never accept a payload while the C-level anti-repackaging probe
    // is positive (the old crack hooks isAuthenticated/_applyPayload and calls
    // the original with a forged payload).
    if (EXSecurityHardTamperDetected()) {
        EXSessionCertificateResetGate();
        return EXMakeError(EXErrorCodeSecurityBlocked,
            @"Sua sessão não pôde ser validada com segurança. Entre novamente.");
    }
    // task-79: independent tripwire for the known crack payload markers
    // (token FORGED_…, key/masked XXXX-****-****-XXXX, session_id FORGED_…).
    if (EXSessionObjectHasForgedMarker(json, 0) ||
        EXSessionStringHasForgedMarker(token) ||
        EXSessionStringHasForgedMarker([EXAPIClient sharedClient].sessionID)) {
        EXSessionCertificateResetGate();
        return EXMakeError(EXErrorCodeSessionCertificate,
            @"A sessão segura não pôde ser validada. Entre novamente.");
    }
    if (![json isKindOfClass:NSDictionary.class]) {
        return EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor. Tente novamente.");
    }
    EXKeyInfo *keyInfo = [EXKeyInfo keyInfoWithDictionary:json[@"key"]];
    if (!keyInfo) {
        return EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor (dados da key ausentes). Tente novamente.");
    }
    // task-79: verify the server's ECDSA session_cert (signature, sid/kid/did/
    // token hash/build/exp and fn over the payload's functions + active) BEFORE
    // touching any state. Build >= 22 requires it; build <= 21 is legacy.
    NSError *certificateError = nil;
    NSDictionary<NSString *, id> *sessionCertificate =
        [EXSessionCertificate verifySessionCertificateInPayload:json token:token error:&certificateError];
    if (certificateError) {
        EXSessionCertificateResetGate();
        return EXMakeError(EXErrorCodeSessionCertificate,
            certificateError.localizedDescription.length ? certificateError.localizedDescription
                : @"A sessão segura não pôde ser validada. Entre novamente.");
    }
    // task-79: build >= 22 also requires the real v2 session material (token +
    // 32-byte enc/mac keys + session_id). A boolean/hooked "authenticated" state
    // without the server session keys is not a session.
    if ([EXSessionCertificate isEnforcementRequired]) {
        EXAPIClient *client = [EXAPIClient sharedClient];
        if (client.sessionEncKey.length != 32 || client.sessionMacKey.length != 32 ||
            !client.sessionToken.length || !client.sessionID.length) {
            EXSessionCertificateResetGate();
            return EXMakeError(EXErrorCodeSessionCertificate,
                @"A sessão segura não pôde ser validada. Entre novamente.");
        }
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
    NSSet<NSString *> *activeIDs = nil;
    NSString *activeID = nil, *holoID = nil;
    EXAssetInfo *activeAsset = nil, *holoAsset = nil;
    NSArray<EXFunctionInfo *> *flagged = nil;
    NSError *activeStateError = nil;
    if (![self _parseActiveStateFromPayload:json functions:functions activeIDs:&activeIDs
                                       hsID:&activeID hsAsset:&activeAsset
                                     holoID:&holoID holoAsset:&holoAsset
                                     flagged:&flagged error:&activeStateError]) {
        return activeStateError ?: EXMakeError(EXErrorCodeInvalidResponse,
            @"Resposta inválida do servidor (funções ativas inconsistentes). Atualize a tela.");
    }
    self.keyInfo = keyInfo;
    self.functions = flagged;
    self.activeFunctionIDs = activeIDs;
    self.activeFunctionID = activeID.length ? activeID : nil;
    self.activeAsset = activeAsset;
    self.activeHologramID = holoID.length ? holoID : nil;
    self.activeHologramAsset = holoAsset;
    self.config = [EXAppConfig configWithDictionary:json[@"config"]];
    CFAbsoluteTime deviceStart = CFAbsoluteTimeGetCurrent();
    self.deviceInfo = [EXDeviceInfo currentDevice];
    EXSessionLogSlow(@"EXDeviceInfo.currentDevice (payload)", deviceStart);
    self.state = EXSessionStateAuthenticated;
    self.lastErrorMessage = nil;
    if (token.length) _token = [token copy];
    _apiKey = [keyInfo.key copy];
    // task-79: only after all checks passed; persist the cert with the session.
    [[EXAPIClient sharedClient] adoptSessionCertificate:sessionCertificate];
    [[EXAPIClient sharedClient] adoptActivationTicket:nil];
    [self _persistSessionCertificate];
    return nil;
}

/// task-89: applies the answer of POST /api/external/function. `requestedID` +
/// `action` tell which mutation succeeded (the backend keeps the response shape
/// minimal: activation_ticket.claims.fid is the activated id; deactivation has
/// no ticket and no function_id). Verifies the renewed session_cert (build 24
/// signs the whole active set) + the one-use ticket for the activated target
/// before touching state.
- (BOOL)_applyActiveFunctionResponse:(NSDictionary *)json
                        requestedID:(nullable NSString *)requestedID
                             action:(EXSessionFunctionAction)action
{
    _lastActiveResponseError = nil;
    if (EXSecurityHardTamperDetected()) {
        EXSessionCertificateResetGate();
        _lastActiveResponseError = EXMakeError(EXErrorCodeSecurityBlocked,
            @"Sua sessão não pôde ser validada com segurança. Entre novamente.");
        return NO;
    }
    if (EXSessionObjectHasForgedMarker(json, 0) || EXSessionStringHasForgedMarker(_token)) {
        EXSessionCertificateResetGate();
        _lastActiveResponseError = EXMakeError(EXErrorCodeSessionCertificate,
            @"A sessão segura não pôde ser validada. Entre novamente.");
        return NO;
    }
    if (![json isKindOfClass:NSDictionary.class]) {
        _lastActiveResponseError = EXMakeError(EXErrorCodeInvalidResponse,
            @"Resposta inválida do servidor ao atualizar a função ativa. Atualize a tela.");
        return NO;
    }
    if (![json objectForKey:@"active_function"] && ![json objectForKey:@"active_functions"]) {
        _lastActiveResponseError = EXMakeError(EXErrorCodeInvalidResponse,
            @"Resposta inválida do servidor ao atualizar a função ativa. Atualize a tela.");
        return NO;
    }
    // task-79: POST /function success carries a renewed session_cert (new act,
    // exp, fn) and, for a successful activation, an activation_ticket. Both are
    // verified before the response is allowed to change local active state.
    NSError *certificateError = nil;
    NSDictionary<NSString *, id> *sessionCertificate =
        [EXSessionCertificate verifySessionCertificateInPayload:json token:_token error:&certificateError];
    if (certificateError) {
        _lastActiveResponseError = EXMakeError(EXErrorCodeSessionCertificate,
            certificateError.localizedDescription.length ? certificateError.localizedDescription
                : @"A sessão segura não pôde ser validada. Entre novamente.");
        return NO;
    }
    NSArray<EXFunctionInfo *> *responseFunctions = self.functions;
    id rawFunctions = json[@"functions"];
    if ([rawFunctions isKindOfClass:NSArray.class] && [(NSArray *)rawFunctions count]) {
        NSMutableArray<EXFunctionInfo *> *parsed = [NSMutableArray array];
        for (id item in (NSArray *)rawFunctions) {
            if (![item isKindOfClass:NSDictionary.class]) continue;
            EXFunctionInfo *function = [EXFunctionInfo functionInfoWithDictionary:item];
            if (function) [parsed addObject:function];
        }
        if (parsed.count) responseFunctions = [parsed copy];
    }
    NSSet<NSString *> *activeIDs = nil;
    NSString *hsID = nil, *holoID = nil;
    EXAssetInfo *hsAsset = nil, *holoAsset = nil;
    NSArray<EXFunctionInfo *> *flagged = nil;
    NSError *stateError = nil;
    if (![self _parseActiveStateFromPayload:json functions:responseFunctions activeIDs:&activeIDs
                                       hsID:&hsID hsAsset:&hsAsset holoID:&holoID
                                    holoAsset:&holoAsset flagged:&flagged error:&stateError]) {
        _lastActiveResponseError = stateError ?: EXMakeError(EXErrorCodeInvalidResponse,
            @"Resposta inválida do servidor ao atualizar a função ativa. Atualize a tela.");
        return NO;
    }

    NSDictionary<NSString *, id> *activationTicket = nil;
    if (action == EXSessionFunctionActionActivate) {
        NSString *activatedID = requestedID;
        if (!activatedID.length) {
            activatedID = activeIDs.count == 1 ? (NSString *)activeIDs.anyObject : nil;
        }
        if (!activatedID.length || ![activeIDs containsObject:activatedID]) {
            _lastActiveResponseError = EXMakeError(EXErrorCodeInvalidResponse,
                @"Resposta inválida do servidor ao ativar a função. Atualize a tela e tente novamente.");
            return NO;
        }
        EXFunctionInfo *activatedFunction = nil;
        for (EXFunctionInfo *function in responseFunctions) {
            if ([function.identifier isEqualToString:activatedID]) { activatedFunction = function; break; }
        }
        if (!activatedFunction || !activatedFunction.asset) {
            _lastActiveResponseError = EXMakeError(EXErrorCodeInvalidResponse,
                @"Resposta inválida do servidor ao ativar a função. Atualize a tela e tente novamente.");
            return NO;
        }
        NSString *assetSha1Hex = EXNormalizeDigestToHex(activatedFunction.asset.rawSha1);
        NSError *ticketError = nil;
        activationTicket = [EXSessionCertificate verifyActivationTicket:json[@"activation_ticket"]
                                                              functionID:activatedID
                                                          assetRawSha1Hex:assetSha1Hex ?: @""
                                                           assetRawSize:activatedFunction.asset.rawSize
                                                                  token:_token
                                                                  error:&ticketError];
        if (ticketError) {
            _lastActiveResponseError = EXMakeError(EXErrorCodeSecurityBlocked,
                ticketError.localizedDescription.length ? ticketError.localizedDescription
                    : @"A ativação segura não pôde ser validada. Tente novamente.");
            return NO;
        }
    } else if (action == EXSessionFunctionActionDeactivate) {
        if (!requestedID.length || [activeIDs containsObject:requestedID]) {
            _lastActiveResponseError = EXMakeError(EXErrorCodeInvalidResponse,
                @"Resposta inválida do servidor ao desativar a função. Atualize a tela.");
            return NO;
        }
    } else if (activeIDs.count != 0) {
        _lastActiveResponseError = EXMakeError(EXErrorCodeInvalidResponse,
            @"Resposta inválida do servidor ao desativar as funções. Atualize a tela.");
        return NO;
    }
    self.functions = flagged;
    self.activeFunctionIDs = activeIDs;
    self.activeFunctionID = hsID.length ? hsID : nil;
    self.activeAsset = hsAsset;
    self.activeHologramID = holoID.length ? holoID : nil;
    self.activeHologramAsset = holoAsset;
    [[EXAPIClient sharedClient] adoptSessionCertificate:sessionCertificate];
    [[EXAPIClient sharedClient] adoptActivationTicket:activationTicket];
    [self _persistSessionCertificate];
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
    EXSessionCertificateResetGate();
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
    EXSessionCertificateResetGate();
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
    // task-79: the old crack hooks this method (returns nil) and fakes
    // isCompromised=NO. The independent C probe cannot be hooked by it.
    BOOL hardTamper = EXSecurityHardTamperDetected();
    if (![guard isCompromised] && !hardTamper) return nil;
    // task-75: best-effort report to the public integrity endpoint (throttled;
    // no key/token); blocked operations never proceed.
    [[EXAPIClient sharedClient] reportIntegrityIfNeeded];
    wq_log(@"EXTERNAL: security guard bloqueou a operacao (ameaca=%ld hard=%d)", (long)guard.threat, hardTamper ? 1 : 0);
    return EXMakeError(EXErrorCodeSecurityBlocked, [guard blockedMessage]);
}

/// task-79: persists the current validated session_cert JSON in the Keychain
/// next to the session (public signed claims; no secrets). Called after every
/// successful cert verification (login, /me, /function). Clears the item when
/// no certificate is present (legacy build < 22).
- (void)_persistSessionCertificate
{
    NSDictionary<NSString *, id> *certificate = [[EXAPIClient sharedClient] currentSessionCertificate];
    NSError *error = nil;
    if (certificate.count) {
        NSData *json = [NSJSONSerialization dataWithJSONObject:certificate options:0 error:NULL];
        NSString *text = json.length ? [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding] : nil;
        if (![EXKeychain saveSessionCertificateJSON:text error:&error]) {
            wq_log(@"EXTERNAL: falha ao salvar session_cert no Keychain (codigo %ld)", (long)error.code);
        }
    } else {
        if (![EXKeychain saveSessionCertificateJSON:nil error:&error]) {
            wq_log(@"EXTERNAL: falha ao limpar session_cert do Keychain (codigo %ld)", (long)error.code);
        }
    }
}

/// task-79: an invalid session certificate/ticket identity clears the session
/// material (token/enc/mac/session_id/cert) but keeps the key + device.id so
/// the user can log in again without retyping the key.
- (void)_finishSessionCertificateFailure:(NSError *)error
{
    [self _clearSessionMaterial];
    self.state = EXSessionStateNeedsLogin;
    self.keyInfo = nil;
    self.functions = @[];
    [self _resetActiveFunctionState];
    self.activeFunctionID = nil;
    self.activeAsset = nil;
    self.lastErrorMessage = error.localizedDescription.length
        ? error.localizedDescription : @"A sessão segura não pôde ser validada. Entre novamente.";
    wq_log(@"EXTERNAL: session_cert invalido -> NeedsLogin (sessao limpa; key mantida)");
    [self _notifySessionChanged];
}

- (void)_resetSessionForLogout
{
    EXSessionCertificateResetGate();
    self.state = EXSessionStateNeedsLogin;
    self.keyInfo = nil;
    self.functions = @[];
    [self _resetActiveFunctionState];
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
            [s _resetActiveFunctionState];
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
    // task-79: an invalid/missing session_cert clears the session material
    // (token/enc/mac/session_id/cert) but keeps the key + device.id, and goes
    // straight to NeedsLogin (login screen prefilled) from any auth mode.
    if (error.code == EXErrorCodeSessionCertificate) {
        _busy = NO;
        [self _finishSessionCertificateFailure:error];
        if (completion) completion(NO, error);
        return;
    }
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
        [self _resetActiveFunctionState];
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
        [self _resetActiveFunctionState];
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
            // task-79/80: upgrade de build (sessão antiga 21 → app 22) faz o
            // /me responder 403 integrity_failed (X-EX-BUILD != app_build da
            // sessão). Limpa a sessão antiga e refaz o login com a key salva
            // (que emite cert novo); se for bloqueio real, o login falha uma
            // vez e para (sem loop).
            if (error.code == EXErrorCodeSecurityBlocked && storedKey.length &&
                mode == EXAuthFailureModeAutoLogin) {
                wq_log(@"EXTERNAL: /me bloqueado por integrity/build; tentando relogin com a key salva");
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
        // task-79: restore the stored certificate only so the /me request can
        // carry X-EX-SESSION-CERT when still valid; trust is established only
        // after /me returns a freshly signed cert verified by _applyPayload.
        NSString *storedCertJSON = [EXKeychain loadSessionCertificateJSON];
        NSDictionary<NSString *, id> *storedCert = nil;
        if (storedCertJSON.length) {
            NSData *certData = [storedCertJSON dataUsingEncoding:NSUTF8StringEncoding];
            id parsed = certData.length ? [NSJSONSerialization JSONObjectWithData:certData options:0 error:NULL] : nil;
            if ([parsed isKindOfClass:NSDictionary.class]) storedCert = parsed;
        }
        [[EXAPIClient sharedClient] adoptSessionCertificate:storedCert];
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
                if (error.code == EXErrorCodeSecurityBlocked) {
                    NSString *storedKey = self->_apiKey.length ? self->_apiKey : [EXKeychain loadAPIKey];
                    if (storedKey.length) {
                        wq_log(@"EXTERNAL: refresh bloqueado por integrity/build; tentando relogin com a key salva");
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

- (void)_mutateBackendFunctionID:(nullable NSString *)functionID
                          active:(BOOL)active
                     requestedID:(nullable NSString *)requestedID
                          action:(EXSessionFunctionAction)action
                      completion:(void (^)(NSError *_Nullable error))completion
{
    NSString *token = _token;
    if (!token.length) {
        if (completion) completion(EXNotAuthenticatedError());
        return;
    }
    [[EXAPIClient sharedClient] setFunctionID:functionID active:active token:token
                                   completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
        NSError *resultError = error;
        if (!resultError) {
            if (![self _applyActiveFunctionResponse:json requestedID:requestedID action:action]) {
                resultError = self->_lastActiveResponseError ?:
                    EXMakeError(EXErrorCodeInvalidResponse,
                        @"Resposta inválida do servidor ao atualizar a função ativa. Atualize a tela.");
            }
        }
        if (completion) completion(resultError);
    }];
}

/// Legacy single-slot entry point kept for old callers/tests. New dual-active
/// code uses _mutateBackendFunctionID:active:requestedID:action:completion:.
- (void)_setBackendFunctionID:(nullable NSString *)functionID
                   completion:(void (^)(NSError *_Nullable error))completion
{
    EXSessionFunctionAction action = functionID.length ? EXSessionFunctionActionActivate
                                                       : EXSessionFunctionActionDeactivateAll;
    [self _mutateBackendFunctionID:functionID active:YES requestedID:functionID action:action
                        completion:completion];
}

#pragma mark Activate / deactivate

- (void)_recoverFromApplyFailure:(NSError *)applyError
                    previousHSID:(nullable NSString *)previousHSID
                  previousHoloID:(nullable NSString *)previousHoloID
                         failedID:(nullable NSString *)failedID
                   fileUnchanged:(BOOL)fileUnchanged
                       completion:(void (^)(void))completion
{
    void (^finish)(void) = ^{ if (completion) completion(); };
    if (!failedID.length) { finish(); return; }
    BOOL failedIsHolo = EXFunctionIdentifierIsHologram(failedID);
    // Undo ONLY the slot that was being activated (never null-all: the
    // companion slot may be active and must remain untouched).
    NSString *previousSlotID = failedIsHolo ? previousHoloID : previousHSID;
    if (!fileUnchanged) {
        [self _mutateBackendFunctionID:failedID active:NO requestedID:failedID
                                action:EXSessionFunctionActionDeactivate completion:^(NSError *offError) {
            if (offError) {
                self.warningMessage = [NSString stringWithFormat:
                    @"O arquivo do jogo não pôde ser confirmado após a falha e a função %@ também não pôde ser desativada no servidor. Atualize a tela e tente novamente.",
                    failedID];
            } else {
                self.warningMessage = [NSString stringWithFormat:
                    @"O arquivo do jogo não pôde ser confirmado após a falha. A função %@ foi desativada no servidor; feche o Free Fire e tente novamente.",
                    failedID];
            }
            finish();
        }];
        return;
    }
    if (!previousSlotID.length) {
        // The slot was empty before: just turn off the failed target.
        [self _mutateBackendFunctionID:failedID active:NO requestedID:failedID
                                action:EXSessionFunctionActionDeactivate completion:^(NSError *offError) {
            if (offError) {
                self.warningMessage = @"Não foi possível atualizar o estado da função no servidor após a falha. Atualize a tela e verifique a função ativa.";
            } else {
                self.warningMessage = @"A função foi desativada no servidor; tente ativar novamente.";
            }
            finish();
        }];
        return;
    }
    // File unchanged: restore the previous function of this same slot. The
    // other slot is untouched by this activation/rollback.
    [self _mutateBackendFunctionID:previousSlotID active:YES requestedID:previousSlotID
                            action:EXSessionFunctionActionActivate completion:^(NSError *rollbackError) {
        // The rollback activation may issue a fresh one-use ticket; it is not
        // used (no download), so never leave it adopted.
        [[EXAPIClient sharedClient] adoptActivationTicket:nil];
        if (!rollbackError) { finish(); return; }
        [self _mutateBackendFunctionID:failedID active:NO requestedID:failedID
                                action:EXSessionFunctionActionDeactivate completion:^(NSError *offError) {
            if (offError) {
                self.warningMessage = @"Não foi possível reverter o estado da função no servidor após a falha. Atualize a tela e verifique a função ativa.";
            } else if ([previousSlotID isEqualToString:failedID]) {
                self.warningMessage = @"A função não pôde ser restaurada no servidor; ela foi desativada. Tente ativar novamente.";
            } else {
                self.warningMessage = @"A função anterior não pôde ser restaurada no servidor; a nova função foi desativada. Tente ativar novamente.";
            }
            finish();
        }];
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
            if (!mockFunction) { completion(NO, EXMakeError(EXErrorCodeInvalidInput, @"Função inválida.")); return; }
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
        // task-80 (F-V9-1): /function is a cert-required route for sessions
        // build>=22. If the cert is within 60 s of expiring (or already
        // expired), renew it via GET /me (exempt from the cert header) before
        // activating. If renewal fails, abort safely.
        if ([EXSessionCertificate isEnforcementRequired] &&
            [[EXAPIClient sharedClient] sessionCertificateExpiresWithin:60]) {
            wq_log(@"EXTERNAL: session_cert perto de expirar; renovando via /me antes de ativar");
            __weak EXSession *weakRenew = self;
            [self refreshWithCompletion:^(BOOL success, NSError *_Nullable error) {
                EXSession *strongSelf = weakRenew;
                if (!strongSelf) return;
                if (!success || [[EXAPIClient sharedClient] sessionCertificateExpiresWithin:60]) {
                    NSError *renewError = error ?: EXMakeError(EXErrorCodeSessionCertificate,
                        @"A sessão segura está expirando. Entre novamente.");
                    strongSelf.lastErrorMessage = renewError.localizedDescription;
                    [strongSelf _notifySessionChanged];
                    completion(NO, renewError);
                    return;
                }
                [strongSelf activateFunctionWithID:functionID completion:completion];
            }];
            return;
        }
        // Capture BOTH slots before the mutation (only the target slot may be
        // touched by activation or rollback; the companion stays intact).
        NSString *previousHSID = self.activeFunctionID;
        NSString *previousHoloID = self.activeHologramID;
        self->_busy = YES;
        self.lastErrorMessage = nil;
        self.warningMessage = nil;
        [self _notifySessionChanged];

        // 1) Activate on the backend first (contract: activating the target
        //    slot does NOT turn off the other active function).
        [[EXAPIClient sharedClient] adoptActivationTicket:nil];
        [[EXAPIClient sharedClient] setFunctionID:function.identifier active:YES token:self->_token
                                       completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
            if (error) {
                self->_busy = NO;
                [self _handleSessionExpiredIfNeeded:error];
                self.lastErrorMessage = error.localizedDescription;
                [self _notifySessionChanged];
                completion(NO, error);
                return;
            }
            if (![self _applyActiveFunctionResponse:json requestedID:function.identifier
                                            action:EXSessionFunctionActionActivate]) {
                NSError *invalid = self->_lastActiveResponseError ?:
                    EXMakeError(EXErrorCodeInvalidResponse,
                        @"Resposta inválida do servidor ao ativar a função. Atualize a tela e tente novamente.");
                if (invalid.code == EXErrorCodeSessionCertificate) {
                    self->_busy = NO;
                    [self _finishSessionCertificateFailure:invalid];
                    completion(NO, invalid);
                    return;
                }
                // Backend may have mutated before the invalid response/ticket;
                // the local files were not touched -> restore the previous slot.
                [self _recoverFromApplyFailure:invalid previousHSID:previousHSID previousHoloID:previousHoloID
                                      failedID:function.identifier fileUnchanged:YES completion:^{
                    self->_busy = NO;
                    self.lastErrorMessage = invalid.localizedDescription;
                    [self _notifySessionChanged];
                    completion(NO, invalid);
                }];
                return;
            }
            [self _notifySessionChanged];

            // 2+3) Download, validate, backup, wq_write and read-back verify.
            // EXInjector routes by asset filename (assetindexer.* vs shaders.*);
            // the companion target is never touched.
            [[EXInjector sharedInjector] applyFunctionAsset:function token:self->_token
                                                 completion:^(NSError *applyError) {
                // One-use ticket: never keep it after the download attempt.
                [[EXAPIClient sharedClient] adoptActivationTicket:nil];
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
                BOOL unchanged = [applyError.userInfo[EXErrorUserInfoTargetUnchangedKey] boolValue];
                [self _recoverFromApplyFailure:applyError previousHSID:previousHSID previousHoloID:previousHoloID
                                      failedID:function.identifier fileUnchanged:unchanged completion:^{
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

- (void)deactivateFunctionWithID:(NSString *)functionID
                     completion:(void (^)(BOOL success, NSError *_Nullable error))completion
{
    EXSessionOnMain(^{
        if (!completion) return;
#if EXTERNAL_SIMULATOR
        if (self->_mockMode) {
            if (self->_busy) { completion(NO, EXBusyError()); return; }
            EXFunctionInfo *mockFunction = [self functionWithIdentifier:functionID];
            if (!mockFunction) { completion(NO, EXMakeError(EXErrorCodeInvalidInput, @"Função inválida.")); return; }
            self->_busy = YES;
            self.lastErrorMessage = nil;
            self.warningMessage = nil;
            [self _notifySessionChanged];
            __weak EXSession *weakMock = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                EXSession *s = weakMock;
                if (!s) return;
                NSMutableSet<NSString *> *remaining = [s.activeFunctionIDs mutableCopy];
                [remaining removeObject:functionID];
                NSString *keep = remaining.count ? remaining.anyObject : nil;
                [s _mockApplyActiveID:keep];
                s->_busy = NO;
                wq_log(@"EXTERNAL: desativacao simulada (EX_DEBUG_MOCK=1) %@", functionID);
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
        // task-80 (F-V9-1): deactivation also uses POST /function (cert
        // required for build>=22 sessions); renew near expiry via /me first.
        if ([EXSessionCertificate isEnforcementRequired] &&
            [[EXAPIClient sharedClient] sessionCertificateExpiresWithin:60]) {
            wq_log(@"EXTERNAL: session_cert perto de expirar; renovando via /me antes de desativar");
            __weak EXSession *weakRenew = self;
            [self refreshWithCompletion:^(BOOL success, NSError *_Nullable error) {
                EXSession *strongSelf = weakRenew;
                if (!strongSelf) return;
                if (!success || [[EXAPIClient sharedClient] sessionCertificateExpiresWithin:60]) {
                    NSError *renewError = error ?: EXMakeError(EXErrorCodeSessionCertificate,
                        @"A sessão segura está expirando. Entre novamente.");
                    strongSelf.lastErrorMessage = renewError.localizedDescription;
                    [strongSelf _notifySessionChanged];
                    completion(NO, renewError);
                    return;
                }
                [strongSelf deactivateFunctionWithID:functionID completion:completion];
            }];
            return;
        }
        // task-89: deactivate ONLY this id. The companion slot is untouched on
        // the backend and in the local files; restore only this target's backup.
        BOOL wasActive = [self isFunctionActive:functionID];
        BOOL isHolo = EXFunctionIdentifierIsHologram(functionID);
        EXAssetInfo *previousAsset = isHolo ? self.activeHologramAsset : self.activeAsset;
        if (!previousAsset) previousAsset = function.asset;
        self->_busy = YES;
        self.lastErrorMessage = nil;
        self.warningMessage = nil;
        [self _notifySessionChanged];
        [[EXAPIClient sharedClient] adoptActivationTicket:nil];

        __weak EXSession *weakSelf = self;
        [[EXAPIClient sharedClient] setFunctionID:functionID active:NO token:self->_token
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
            if (![weakSelf _applyActiveFunctionResponse:json requestedID:functionID
                                                  action:EXSessionFunctionActionDeactivate]) {
                EXSession *strongSession = weakSelf;
                NSError *invalid = strongSession ? strongSession->_lastActiveResponseError :
                    EXMakeError(EXErrorCodeInvalidResponse,
                        @"Resposta inválida do servidor ao desativar a função. Atualize a tela e tente novamente.");
                if (invalid.code == EXErrorCodeSessionCertificate) {
                    [weakSelf _setBusyFlag:NO];
                    [weakSelf _finishSessionCertificateFailure:invalid];
                    completion(NO, invalid);
                    return;
                }
                [weakSelf _setBusyFlag:NO];
                weakSelf.lastErrorMessage = invalid.localizedDescription;
                [weakSelf _notifySessionChanged];
                completion(NO, invalid);
                return;
            }
            [weakSelf _notifySessionChanged];
            if (!wasActive || !previousAsset) {
                // Idempotent no-op: the target was already off (or had no asset).
                [weakSelf _setBusyFlag:NO];
                NSString *accessDetail = [EXInjector sharedInjector].lastAccessDetail;
                if (!accessDetail.length) accessDetail = @"Free Fire localizado.";
                [weakSelf _setAccessState:EXAccessStateReady detail:accessDetail];
                [weakSelf _notifySessionChanged];
                completion(YES, nil);
                return;
            }
            // 2) Restore only this target's original bytes + read-back verify.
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
                if (unchanged) {
                    // File still holds X's injected asset: reactivate ONLY X so
                    // the backend agrees again (companion untouched).
                    [weakSelf _mutateBackendFunctionID:functionID active:YES requestedID:functionID
                                                action:EXSessionFunctionActionActivate completion:^(NSError *rollbackError) {
                        [[EXAPIClient sharedClient] adoptActivationTicket:nil];
                        if (rollbackError) {
                            weakSelf.warningMessage = @"Não foi possível restaurar o arquivo original nem reativar a função no servidor. Atualize a tela e tente novamente.";
                        }
                        [weakSelf _setBusyFlag:NO];
                        [weakSelf _handleSessionExpiredIfNeeded:restoreError];
                        weakSelf.lastErrorMessage = restoreError.localizedDescription;
                        [weakSelf _notifySessionChanged];
                        completion(NO, restoreError);
                    }];
                } else {
                    weakSelf.warningMessage = @"O arquivo do jogo não pôde ser restaurado com segurança e a função foi desativada no servidor. "
                                          @"Feche o Free Fire e ative novamente para regularizar.";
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
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                EXSession *s = weakMock;
                if (!s) return;
                [s _mockApplyActiveID:nil];
                s->_busy = NO;
                wq_log(@"EXTERNAL: desativacao simulada (EX_DEBUG_MOCK=1) todas");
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
        // task-80 (F-V9-1): deactivation also uses POST /function (cert
        // required for build>=22 sessions); renew near expiry via /me first.
        if ([EXSessionCertificate isEnforcementRequired] &&
            [[EXAPIClient sharedClient] sessionCertificateExpiresWithin:60]) {
            wq_log(@"EXTERNAL: session_cert perto de expirar; renovando via /me antes de desativar");
            __weak EXSession *weakRenew = self;
            [self refreshWithCompletion:^(BOOL success, NSError *_Nullable error) {
                EXSession *strongSelf = weakRenew;
                if (!strongSelf) return;
                if (!success || [[EXAPIClient sharedClient] sessionCertificateExpiresWithin:60]) {
                    NSError *renewError = error ?: EXMakeError(EXErrorCodeSessionCertificate,
                        @"A sessão segura está expirando. Entre novamente.");
                    strongSelf.lastErrorMessage = renewError.localizedDescription;
                    [strongSelf _notifySessionChanged];
                    completion(NO, renewError);
                    return;
                }
                [strongSelf deactivateFunctionWithCompletion:completion];
            }];
            return;
        }
        // Legacy "deactivate all" (POST {function_id:null}): restore BOTH
        // active targets independently; one restore never overwrites the other.
        NSString *previousID = self.activeFunctionID;
        EXAssetInfo *previousAsset = self.activeAsset;
        if (!previousAsset && previousID.length) previousAsset = [self functionWithIdentifier:previousID].asset;
        NSString *previousHoloID = self.activeHologramID;
        EXAssetInfo *previousHoloAsset = self.activeHologramAsset;
        if (!previousHoloAsset && previousHoloID.length) previousHoloAsset = [self functionWithIdentifier:previousHoloID].asset;
        self->_busy = YES;
        self.lastErrorMessage = nil;
        self.warningMessage = nil;
        [self _notifySessionChanged];

        __weak EXSession *weakSelf = self;
        [[EXAPIClient sharedClient] adoptActivationTicket:nil];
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
            if (![weakSelf _applyActiveFunctionResponse:json requestedID:nil
                                                  action:EXSessionFunctionActionDeactivateAll]) {
                EXSession *strongSession = weakSelf;
                NSError *invalid = strongSession ? strongSession->_lastActiveResponseError :
                    EXMakeError(EXErrorCodeInvalidResponse,
                        @"Resposta inválida do servidor ao desativar as funções. Atualize a tela e tente novamente.");
                [weakSelf _setBusyFlag:NO];
                if (invalid.code == EXErrorCodeSessionCertificate) {
                    [weakSelf _finishSessionCertificateFailure:invalid];
                    completion(NO, invalid);
                    return;
                }
                weakSelf.lastErrorMessage = invalid.localizedDescription;
                [weakSelf _notifySessionChanged];
                completion(NO, invalid);
                return;
            }
            [weakSelf _notifySessionChanged];

            NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
            if (previousID.length && previousAsset) {
                [targets addObject:@{ @"id": previousID, @"asset": previousAsset }];
            }
            if (previousHoloID.length && previousHoloAsset) {
                [targets addObject:@{ @"id": previousHoloID, @"asset": previousHoloAsset }];
            }
            if (!targets.count) {
                [weakSelf _setBusyFlag:NO];
                completion(YES, nil);
                return;
            }
            __block NSUInteger index = 0;
            __block NSError *firstRestoreError = nil;
            NSMutableArray<NSString *> *rollbackIDs = [NSMutableArray array];
            __block void (^restoreNext)(void);
            restoreNext = ^{
                EXSession *strong = weakSelf;
                if (!strong) return;
                if (index >= targets.count) {
                    if (!firstRestoreError) {
                        [strong _setBusyFlag:NO];
                        NSString *accessDetail = [EXInjector sharedInjector].lastAccessDetail;
                        if (!accessDetail.length) accessDetail = @"Free Fire localizado.";
                        [strong _setAccessState:EXAccessStateReady detail:accessDetail];
                        [strong _notifySessionChanged];
                        completion(YES, nil);
                        return;
                    }
                    if (!rollbackIDs.count) {
                        strong.warningMessage = @"O arquivo do jogo não pôde ser restaurado com segurança e a função foi desativada no servidor. "
                                              @"Feche o Free Fire e ative novamente para regularizar.";
                        [strong _setBusyFlag:NO];
                        [strong _handleSessionExpiredIfNeeded:firstRestoreError];
                        strong.lastErrorMessage = firstRestoreError.localizedDescription;
                        [strong _notifySessionChanged];
                        completion(NO, firstRestoreError);
                        return;
                    }
                    __block NSUInteger rindex = 0;
                    __block void (^reactivateNext)(void);
                    reactivateNext = ^{
                        EXSession *s = weakSelf;
                        if (!s) return;
                        if (rindex >= rollbackIDs.count) {
                            [[EXAPIClient sharedClient] adoptActivationTicket:nil];
                            s.warningMessage = @"Parte do jogo não pôde ser restaurada; a(s) função(ões) cujo arquivo continuou ativo foi(ram) reativada(s) no servidor. "
                                            @"Feche o Free Fire e tente novamente.";
                            [s _setBusyFlag:NO];
                            [s _handleSessionExpiredIfNeeded:firstRestoreError];
                            s.lastErrorMessage = firstRestoreError.localizedDescription;
                            [s _notifySessionChanged];
                            completion(NO, firstRestoreError);
                            return;
                        }
                        NSString *rid = rollbackIDs[rindex++];
                        [s _mutateBackendFunctionID:rid active:YES requestedID:rid action:EXSessionFunctionActionActivate
                                         completion:^(NSError *__unused rollbackError) {
                            reactivateNext();
                        }];
                    };
                    reactivateNext();
                    return;
                }
                NSDictionary *target = targets[index++];
                [[EXInjector sharedInjector] restoreOriginalForAsset:target[@"asset"] completion:^(NSError *restoreError) {
                    EXSession *s = weakSelf;
                    if (!s) return;
                    if (restoreError) {
                        if (!firstRestoreError) firstRestoreError = restoreError;
                        if ([restoreError.userInfo[EXErrorUserInfoTargetUnchangedKey] boolValue]) {
                            [rollbackIDs addObject:target[@"id"]];
                        }
                    }
                    restoreNext();
                }];
            };
            restoreNext();
        }];
    });
}

#pragma mark Reconciliation

- (void)_reconcileAfterRefreshWithCompletion:(void (^)(void))completion
{
    void (^finish)(void) = ^{ if (completion) completion(); };
    __weak EXSession *weakSelf = self;
    NSMutableArray<NSDictionary *> *targets = [NSMutableArray array];
    for (EXFunctionInfo *function in self.functions) {
        if (![self.activeFunctionIDs containsObject:function.identifier]) continue;
        EXAssetInfo *asset = nil;
        if (EXFunctionIdentifierIsHologram(function.identifier)) asset = self.activeHologramAsset;
        else asset = self.activeAsset;
        if (!asset) asset = function.asset;
        if (asset) [targets addObject:@{ @"id": function.identifier, @"function": function, @"asset": asset }];
    }
    BOOL hsActive = NO, holoActive = NO;
    for (NSDictionary *target in targets) {
        if (EXFunctionIdentifierIsHologram(target[@"id"])) holoActive = YES; else hsActive = YES;
    }
    __block void (^cleanupInactive)(void);
    __block NSUInteger index = 0;
    __block void (^nextTarget)(void);
    nextTarget = ^{
        EXSession *s = weakSelf;
        if (!s) return;
        if (index >= targets.count) { cleanupInactive(); return; }
        NSDictionary *target = targets[index++];
        NSString *targetID = target[@"id"];
        EXAssetInfo *targetAsset = target[@"asset"];
        EXInjectorTargetKind kind = EXFunctionIdentifierIsHologram(targetID)
            ? EXInjectorTargetKindShaders : EXInjectorTargetKindAssetIndexer;
        [[EXInjector sharedInjector] currentLocalStateForTargetKind:kind
                                                         completion:^(EXLocalApplyState *local, NSError *stateError) {
            EXSession *strong = weakSelf;
            if (!strong) return;
            if (!local) {
                strong.warningMessage = [NSString stringWithFormat:
                    @"A função %@ está ativa no servidor, mas não foi possível verificar o arquivo do jogo neste aparelho. Ative-a novamente.",
                    targetID];
                nextTarget();
                return;
            }
            // Direct raw replacement: compare the active asset by RAW SHA-1,
            // independently for each target (assetindexer vs shaders).
            BOOL matchesActive = EXDigestsEqual(local.currentSha1Hex, targetAsset.rawSha1);
            if (local.state == EXAppliedStateApplied && matchesActive &&
                [local.appliedFunctionID isEqualToString:targetID]) {
                nextTarget();
                return;
            }
            if (local.state == EXAppliedStateDivergent) {
                if (stateError) {
                    strong.warningMessage = [NSString stringWithFormat:
                        @"A função %@ está ativa no servidor, mas %@ Ative-a novamente para regularizar.",
                        targetID, stateError.localizedDescription];
                } else {
                    strong.warningMessage = [NSString stringWithFormat:
                        @"A função %@ está ativa no servidor, mas o arquivo do jogo está diferente do backup original (o Free Fire pode ter sido atualizado). Ative a função novamente para reaplicar com segurança.",
                        targetID];
                }
                nextTarget();
                return;
            }
            if (local.state == EXAppliedStateNoBackup) {
                strong.warningMessage = [NSString stringWithFormat:
                    @"A função %@ está ativa no servidor, mas não há backup local neste aparelho para confirmar o arquivo do jogo. Ative a função novamente para reaplicar com segurança.",
                    targetID];
                nextTarget();
                return;
            }
            // Original, applied-with-another-function or target-missing: reapply
            // THIS target only (the companion target is reconciled separately).
            void (^applyTarget)(void) = ^{
                EXSession *ss = weakSelf;
                if (!ss) return;
                EXFunctionInfo *freshFunction = [ss functionWithIdentifier:targetID] ?: target[@"function"];
                [[EXInjector sharedInjector] applyFunctionAsset:freshFunction token:[ss _currentToken]
                                                     completion:^(NSError *applyError) {
                    [[EXAPIClient sharedClient] adoptActivationTicket:nil];
                    EXSession *sss = weakSelf;
                    if (!sss) return;
                    if (applyError) {
                        [sss _updateAccessStateForInjectorError:applyError];
                        [sss _handleSessionExpiredIfNeeded:applyError];
                        sss.warningMessage = [NSString stringWithFormat:
                            @"A função %@ não pôde ser reaplicada ao jogo: %@ Ative-a novamente.",
                            targetID, applyError.localizedDescription];
                    }
                    nextTarget();
                }];
            };
            // task-79/task-88: build >= 22 requires an activation_ticket for
            // /asset. Re-POST /function for this active id (one target at a
            // time, sequentially) to get a fresh cert covering the whole set +
            // a one-use ticket for this target, then download/inject it.
            if ([EXSessionCertificate isEnforcementRequired]) {
                [[EXAPIClient sharedClient] setFunctionID:targetID active:YES token:[strong _currentToken]
                                               completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
                    EXSession *ss = weakSelf;
                    if (!ss) return;
                    if (error) {
                        [ss _handleSessionExpiredIfNeeded:error];
                        ss.warningMessage = [NSString stringWithFormat:
                            @"A função %@ está ativa no servidor, mas não foi possível renovar a ativação segura: %@ Ative-a novamente.",
                            targetID, error.localizedDescription];
                        nextTarget();
                        return;
                    }
                    if (![ss _applyActiveFunctionResponse:json requestedID:targetID
                                                   action:EXSessionFunctionActionActivate]) {
                        NSError *responseError = ss->_lastActiveResponseError ?:
                            EXMakeError(EXErrorCodeInvalidResponse,
                                @"Resposta inválida do servidor ao renovar a ativação segura. Ative novamente.");
                        if (responseError.code == EXErrorCodeSessionCertificate) {
                            [ss _finishSessionCertificateFailure:responseError];
                            return;
                        }
                        ss.warningMessage = [NSString stringWithFormat:
                            @"A função %@ está ativa no servidor, mas não foi possível validar a ativação segura: %@ Ative-a novamente.",
                            targetID, responseError.localizedDescription];
                        nextTarget();
                        return;
                    }
                    applyTarget();
                }];
            } else {
                applyTarget();
            }
        }];
    };
    // Targets that are NOT active on the backend may still hold a leftover
    // injected file locally (e.g. app killed after a server-side deactivation):
    // restore only those target kinds, independently, after the active ones.
    cleanupInactive = ^{
        NSArray<NSNumber *> *kinds = @[@(EXInjectorTargetKindAssetIndexer), @(EXInjectorTargetKindShaders)];
        __block NSUInteger k = 0;
        __block void (^nextCleanup)(void);
        nextCleanup = ^{
            EXSession *s = weakSelf;
            if (!s) return;
            if (k >= kinds.count) { finish(); return; }
            EXInjectorTargetKind kind = (EXInjectorTargetKind)kinds[k++].integerValue;
            BOOL activeForKind = kind == EXInjectorTargetKindShaders ? holoActive : hsActive;
            if (activeForKind) { nextCleanup(); return; }
            [[EXInjector sharedInjector] currentLocalStateForTargetKind:kind completion:^(EXLocalApplyState *local, NSError *stateError) {
                EXSession *ss = weakSelf;
                if (!ss) return;
                (void)stateError;
                if (local && local.state == EXAppliedStateApplied) {
                    [[EXInjector sharedInjector] restoreOriginalForTargetKind:kind completion:^(NSError *restoreError) {
                        EXSession *sss = weakSelf;
                        if (!sss) return;
                        if (restoreError) {
                            sss.warningMessage = [NSString stringWithFormat:
                                @"A função foi desativada no servidor, mas o arquivo do jogo não pôde ser restaurado automaticamente: %@",
                                restoreError.localizedDescription];
                        }
                        nextCleanup();
                    }];
                    return;
                }
                if (local && local.state == EXAppliedStateDivergent) {
                    ss.warningMessage = @"O arquivo do jogo está diferente do backup original (o Free Fire pode ter sido atualizado). "
                                      @"Ative uma função novamente para reaplicar com segurança.";
                }
                nextCleanup();
            }];
        };
        nextCleanup();
    };
    if (targets.count == 0) {
        // Backend says nothing is active: restore any target this app left
        // injected (assetindexer and/or shaders), independently.
        NSArray<NSNumber *> *kinds = @[@(EXInjectorTargetKindAssetIndexer), @(EXInjectorTargetKindShaders)];
        __block NSUInteger k = 0;
        __block void (^nextKind)(void);
        nextKind = ^{
            EXSession *s = weakSelf;
            if (!s) return;
            if (k >= kinds.count) { finish(); return; }
            EXInjectorTargetKind kind = (EXInjectorTargetKind)kinds[k++].integerValue;
            [[EXInjector sharedInjector] currentLocalStateForTargetKind:kind completion:^(EXLocalApplyState *local, NSError *stateError) {
                EXSession *strong = weakSelf;
                if (!strong) return;
                (void)stateError;
                if (!local) { nextKind(); return; }
                if (local.state == EXAppliedStateApplied) {
                    [[EXInjector sharedInjector] restoreOriginalForTargetKind:kind completion:^(NSError *restoreError) {
                        EXSession *sss = weakSelf;
                        if (!sss) return;
                        if (restoreError) {
                            sss.warningMessage = [NSString stringWithFormat:
                                @"A função foi desativada no servidor, mas o arquivo do jogo não pôde ser restaurado automaticamente: %@",
                                restoreError.localizedDescription];
                        }
                        nextKind();
                    }];
                    return;
                }
                if (local.state == EXAppliedStateDivergent) {
                    strong.warningMessage = @"O arquivo do jogo está diferente do backup original (o Free Fire pode ter sido atualizado). "
                                          @"Ative uma função novamente para reaplicar com segurança.";
                }
                nextKind();
            }];
        };
        nextKind();
        return;
    }
    nextTarget();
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
    BOOL holo = EXFunctionIdentifierIsHologram(activeID);
    NSSet<NSString *> *activeSet = activeID.length ? [NSSet setWithObject:activeID] : [NSSet set];
    for (EXFunctionInfo *function in self.functions) {
        BOOL active = [activeSet containsObject:function.identifier];
        [flagged addObject:[function functionWithActive:active]];
    }
    self.functions = flagged;
    self.activeFunctionIDs = activeSet;
    self.activeFunctionID = (activeID.length > 0 && !holo) ? activeID : nil;
    self.activeAsset = (activeID.length > 0 && !holo) ? [self functionWithIdentifier:activeID].asset : nil;
    self.activeHologramID = (activeID.length > 0 && holo) ? activeID : nil;
    self.activeHologramAsset = (activeID.length > 0 && holo) ? [self functionWithIdentifier:activeID].asset : nil;
}
#endif

@end
