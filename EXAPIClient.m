//
//  EXAPIClient.m
//  EXTERNAL IOS
//
//  HTTPS client for https://proxyios.online — EXTERNAL API v2 (build 2).
//  ECDH P-256 + HKDF-SHA256 + AES-256-GCM + HMAC-SHA256 per
//  EXTERNAL-SECURITY-CONTRACT.md. There is NO plaintext/v1 fallback.
//  All completions are delivered on the main thread. Keys/tokens/nonces are
//  never logged; URLs never contain secrets.
//  GPL-3.0-or-later.
//

#import "EXAPIClient.h"
#import "EXCrypto.h"
#import "EXSecurityGuard.h"
#import "EXDeviceInfo.h"
#import "EXSessionCertificate.h"
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

NSString *const EXDefaultAPIBaseURL = @"https://proxyios.online";

// Hotfix: auth/API calls must fail fast; EXSession also enforces a 15 s watchdog.
static const NSTimeInterval EXAPIRequestTimeout = 15.0;
static const NSTimeInterval EXAPIResourceTimeout = 120.0;
static const unsigned long long EXAPIMaxAssetBytes = 80ULL * 1024ULL * 1024ULL;
// v2 contract: timestamps outside ±120 s are rejected; response nonces are
// single-use (we keep the last 64).
static const int64_t EXAPIAllowedSkewSeconds = 120;
static const NSUInteger EXAPIResponseNonceCacheSize = 64;
static NSString *const EXAPIProductExternalIOS = @"external_ios";
static NSString *const EXAPIExpectedKid = @"ex-k1";
// X-EX-V is the protocol version (always 2); X-EX-BUILD / device.app_build
// carry the app build (1.2.9 = build 24; the backend minimum remains 2).
static NSString *const EXAPIProtocolVersion = @"2";
static NSString *const EXAPIBuild = @"24";
// Server static ECDH P-256 public key, pinned from the contract (kid ex-k1).
// Built at runtime from two chunks (light obfuscation: the key is public, and
// the pin is what defeats a MITM). No fallback: if it is invalid the client
// refuses to log in.
static NSString *EXAPIPinnedServerPublicKeyBase64;
static void EXEnsurePinnedServerKeyLoaded(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        EXAPIPinnedServerPublicKeyBase64 = [@"BGsNoPXcGLpS0MBTSxongfC2dCej9in7rijaI2ERpO74Y"
            stringByAppendingString:@"DEpzrUS3e4Y6c6DtNtjJHMyAr5o9bnqEWZtIfgJrP4="];
    });
}

static BOOL EXStatusIsSuccess(NSInteger status)
{
    return status >= 200 && status < 300;
}

static void EXDeliverMain(dispatch_block_t block)
{
    dispatch_async(dispatch_get_main_queue(), block);
}

static int64_t EXNowUnixSeconds(void)
{
    return (int64_t)floor(NSDate.date.timeIntervalSince1970);
}

static BOOL EXInt64FromJSON(id value, int64_t *out)
{
    if (![value isKindOfClass:NSNumber.class]) return NO;
    double number = [value doubleValue];
    if (!isfinite(number) || number > 9.0e18 || number < -9.0e18) return NO;
    if (out) *out = (int64_t)[value longLongValue];
    return YES;
}

static BOOL EXTimestampIsFresh(int64_t timestamp)
{
    int64_t now = EXNowUnixSeconds();
    int64_t delta = timestamp - now;
    if (delta < 0) delta = -delta;
    return delta <= EXAPIAllowedSkewSeconds;
}

static NSString *_Nullable EXBase64Encode(NSData *data)
{
    return [data base64EncodedStringWithOptions:0];
}

static NSData *_Nullable EXBase64Decode(id value, NSUInteger expectedLength)
{
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = (NSString *)value;
    if (!text.length) return nil;
    NSData *data = [[NSData alloc] initWithBase64EncodedString:text options:0];
    if (!data) return nil;
    if (expectedLength > 0 && data.length != expectedLength) return nil;
    return data;
}

static NSDictionary *_Nullable EXJSONDictionaryFromData(NSData *_Nullable data)
{
    if (!data.length) return nil;
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [parsed isKindOfClass:NSDictionary.class] ? (NSDictionary *)parsed : nil;
}

static NSData *_Nullable EXJSONBody(NSDictionary *body, NSError **error)
{
    NSError *jsonError = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:body options:0 error:&jsonError];
    if (!data) {
        if (error) *error = EXMakeError(EXErrorCodeInvalidInput, @"Não foi possível preparar a solicitação.");
        return nil;
    }
    return data;
}

/// Maps a server logical/plaintext `code` to a PT-BR NSError. This is the only
/// place where login codes (invalid_key, device_mismatch, ...) become messages.
static NSError *EXErrorForServerCode(NSString *_Nullable code, NSString *_Nullable detail)
{
    NSString *name = [code isKindOfClass:NSString.class] ? code.lowercaseString : @"";
    NSString *extra = [detail isKindOfClass:NSString.class] ?
        [detail stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";

    if ([name isEqualToString:@"invalid_key"]) {
        return EXMakeError(EXErrorCodeInvalidCredentials, @"Key inválida. Confira os caracteres e tente novamente.");
    }
    if ([name isEqualToString:@"key_revoked"]) {
        return EXMakeError(EXErrorCodeUnauthorized, @"Esta key foi revogada. Entre em contato com o revendedor.");
    }
    if ([name isEqualToString:@"key_expired"]) {
        return EXMakeError(EXErrorCodeUnauthorized, @"Esta key expirou. Adquira uma nova key para continuar.");
    }
    if ([name isEqualToString:@"device_mismatch"]) {
        return EXMakeError(EXErrorCodeDeviceMismatch,
            @"Esta key já está vinculada a outro dispositivo. Se você trocou de aparelho ou atualizou o aplicativo para esta versão, peça ao revendedor ou administrador para desvincular o dispositivo antigo (“Desvincular dispositivo”) e tente entrar novamente.");
    }
    if ([name isEqualToString:@"unsupported_build"]) {
        return EXMakeError(EXErrorCodeUnsupportedBuild, @"Atualize o aplicativo para continuar.");
    }
    // task-75: server-side integrity attestation rejection (403 plaintext
    // {"code":"integrity_failed"}). Generic message; non-fatal (session/key
    // are preserved) so a false positive/re-sign can be recovered by updating.
    if ([name isEqualToString:@"integrity_failed"] ||
        [name isEqualToString:@"security_blocked"] ||
        [name isEqualToString:@"integrity_required"]) {
        return EXMakeError(EXErrorCodeSecurityBlocked,
            @"Não foi possível continuar: o ambiente deste aparelho não foi aceito pelo servidor. "
             "Atualize o aplicativo e tente novamente.");
    }
    // task-79: the server rejected our session certificate / a forged token.
    // EXErrorCodeSessionCertificate makes EXSession clear the session material
    // (keeping the key) and return to Login.
    if ([name isEqualToString:@"session_cert_invalid"] ||
        [name isEqualToString:@"forged_token"]) {
        return EXMakeError(EXErrorCodeSessionCertificate,
            @"Sua sessão segura não pôde ser validada. Entre novamente.");
    }
    if ([name isEqualToString:@"activation_ticket_invalid"]) {
        return EXMakeError(EXErrorCodeSecurityBlocked,
            @"Não foi possível validar a ativação segura. Tente novamente.");
    }
    if ([name isEqualToString:@"bad_request"]) {
        return EXMakeError(EXErrorCodeInvalidInput,
            extra.length ? extra : @"Requisição inválida. Atualize o aplicativo e tente novamente.");
    }
    if ([name isEqualToString:@"rate_limited"]) {
        return EXMakeError(EXErrorCodeRateLimited, @"Muitas tentativas. Aguarde alguns minutos e tente novamente.");
    }
    if ([name isEqualToString:@"server_unavailable"]) {
        return EXMakeError(EXErrorCodeServer, @"Servidor temporariamente indisponível. Tente novamente em instantes.");
    }
    if ([name isEqualToString:@"unauthorized"]) {
        return EXMakeError(EXErrorCodeUnauthorized, @"Sua sessão expirou. Entre novamente.");
    }
    if ([name isEqualToString:@"function_unavailable"]) {
        return EXMakeError(EXErrorCodeFunctionUnavailable,
            extra.length ? extra : @"Esta função não está disponível para ativação agora. Aguarde a publicação do asset ou tente outra função.");
    }
    if ([name isEqualToString:@"function_not_found"]) {
        return EXMakeError(EXErrorCodeFunctionUnavailable, extra.length ? extra : @"Função não encontrada.");
    }
    if ([name isEqualToString:@"asset_not_found"]) {
        return EXMakeError(EXErrorCodeAssetUnavailable,
            extra.length ? extra : @"O asset desta função não está disponível no servidor. Aguarde a publicação.");
    }
    if ([name isEqualToString:@"unsupported_format"]) {
        return EXMakeError(EXErrorCodeAssetUnavailable,
            extra.length ? extra : @"Formato de asset não suportado. Atualize o aplicativo.");
    }
    if (extra.length) return EXMakeError(EXErrorCodeServer, extra);
    return EXMakeError(EXErrorCodeInvalidResponse, @"Não foi possível concluir a solicitação. Tente novamente.");
}

/// Plaintext non-2xx response (login errors, 401 unauthorized, 400 unsupported_build).
static NSError *EXHTTPError(NSInteger status, NSData *_Nullable data)
{
    NSDictionary *json = EXJSONDictionaryFromData(data);
    NSString *code = [json[@"code"] isKindOfClass:NSString.class] ? json[@"code"] : nil;
    NSString *detail = [json[@"detail"] isKindOfClass:NSString.class] ? json[@"detail"] : nil;
    if (code.length) return EXErrorForServerCode(code, detail);
    if (status == 400) return EXMakeError(EXErrorCodeInvalidInput, @"Requisição inválida. Atualize o aplicativo e tente novamente.");
    if (status == 401) return EXMakeError(EXErrorCodeUnauthorized, @"Sua sessão expirou. Entre novamente.");
    if (status == 403) return EXMakeError(EXErrorCodeUnauthorized, @"Acesso não autorizado. Sua key pode ter expirado ou sido revogada.");
    if (status == 404) return EXMakeError(EXErrorCodeServer, @"Recurso não encontrado no servidor.");
    if (status == 429) return EXMakeError(EXErrorCodeRateLimited, @"Muitas tentativas. Aguarde alguns minutos e tente novamente.");
    if (status >= 500) return EXMakeError(EXErrorCodeServer, @"Servidor temporariamente indisponível. Tente novamente em instantes.");
    return EXMakeError(EXErrorCodeServer, [NSString stringWithFormat:@"Não foi possível concluir a solicitação (HTTP %ld).", (long)status]);
}

static NSError *EXNetworkError(NSError *_Nullable error)
{
    if (!error) return EXMakeError(EXErrorCodeNetwork, @"Não foi possível conectar. Verifique sua internet e tente novamente.");
    if ([error.domain isEqualToString:NSURLErrorDomain]) {
        switch (error.code) {
            case NSURLErrorTimedOut:
                return EXMakeErrorWithCause(EXErrorCodeTimeout,
                    @"Tempo esgotado. Verifique sua internet e tente novamente.", error);
            case NSURLErrorCancelled:
                return EXMakeErrorWithCause(EXErrorCodeCancelled, @"Solicitação cancelada.", error);
            case NSURLErrorNotConnectedToInternet:
            case NSURLErrorNetworkConnectionLost:
            case NSURLErrorDataNotAllowed:
            case NSURLErrorInternationalRoamingOff:
            case NSURLErrorCannotFindHost:
            case NSURLErrorCannotConnectToHost:
            case NSURLErrorDNSLookupFailed:
                return EXMakeErrorWithCause(EXErrorCodeNetwork,
                    @"Não foi possível conectar. Verifique sua internet e tente novamente.", error);
            case NSURLErrorSecureConnectionFailed:
            case NSURLErrorServerCertificateHasBadDate:
            case NSURLErrorServerCertificateUntrusted:
            case NSURLErrorServerCertificateHasUnknownRoot:
            case NSURLErrorServerCertificateNotYetValid:
            case NSURLErrorClientCertificateRejected:
            case NSURLErrorClientCertificateRequired:
                return EXMakeErrorWithCause(EXErrorCodeNetwork,
                    @"Não foi possível estabelecer uma conexão segura com o servidor. Tente novamente.", error);
            default:
                break;
        }
    }
    return EXMakeErrorWithCause(EXErrorCodeNetwork,
        @"Não foi possível conectar ao servidor. Verifique sua internet e tente novamente.", error);
}

static NSString *EXURLEncodePathComponent(NSString *text)
{
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~"];
    return [text stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

/// task-79: base64 standard JSON for X-EX-SESSION-CERT / X-EX-TICKET.
static NSString *EXAPIBase64JSONHeaderValue(id value)
{
    if (!value) return @"";
    NSData *json = [NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
    if (!json.length) return @"";
    return EXBase64Encode(json) ?: @"";
}

/// Reads exp from a signed {"claims":"...|exp=<int>|..."} object. Only used to
/// avoid sending an already-expired optional X-EX-SESSION-CERT header (the
/// server validates the signature/claims itself).
static int64_t EXAPIExpiryFromSignedClaimObject(id object)
{
    if (![object isKindOfClass:NSDictionary.class]) return 0;
    id claims = ((NSDictionary *)object)[@"claims"];
    if (![claims isKindOfClass:NSString.class]) return 0;
    for (NSString *part in [(NSString *)claims componentsSeparatedByString:@"|"]) {
        if ([part hasPrefix:@"exp="]) {
            return strtoll([[part substringFromIndex:4] UTF8String], NULL, 10);
        }
    }
    return 0;
}

#pragma mark - EXAssetDownload

@interface EXAssetDownload ()
@property (nonatomic, strong, readwrite) NSData *data;
@property (nonatomic, copy, readwrite) NSDictionary<NSString *, NSString *> *headers;
@property (nonatomic, copy, readwrite) NSString *format;
@property (nonatomic, copy, readwrite) NSString *gameVersion;
@property (nonatomic, copy, readwrite) NSString *rawSha1;
@property (nonatomic, readwrite) unsigned long long rawSize;
@property (nonatomic, copy, readwrite) NSString *gzipSha1;
@property (nonatomic, readwrite) unsigned long long gzipSize;
@property (nonatomic, copy, readwrite) NSString *gzipWire;
@property (nonatomic, copy, readwrite) NSString *sha1;
@end

@implementation EXAssetDownload
@end

#pragma mark - EXAPIClient

@interface EXAPIClient ()
@property (nonatomic, copy, readwrite) NSString *baseURLString;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, copy, readwrite, nullable) NSString *sessionToken;
@property (nonatomic, strong, readwrite, nullable) NSData *sessionEncKey;
@property (nonatomic, strong, readwrite, nullable) NSData *sessionMacKey;
@property (nonatomic, copy, readwrite, nullable) NSString *sessionID;
@property (nonatomic, strong) NSMutableArray<NSString *> *seenResponseNonces;
@property (nonatomic, strong) NSMutableSet<NSString *> *seenResponseNonceSet;
@property (nonatomic, copy, nullable) NSDictionary<NSString *, id> *sessionCertificate;
@property (nonatomic, readonly) int64_t sessionCertificateExpiresAt;
@property (nonatomic, copy, nullable) NSDictionary<NSString *, id> *activationTicket;
@property (nonatomic, readonly) int64_t activationTicketExpiresAt;
- (NSDictionary<NSString *, id> *)appIntegrityPayload;
- (NSString *)appIntegrityHeaderValue;
@end

@implementation EXAPIClient

+ (instancetype)sharedClient
{
    static EXAPIClient *client;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ client = [[EXAPIClient alloc] initWithBaseURLString:EXDefaultAPIBaseURL]; });
    return client;
}

+ (nullable NSData *)pinnedServerPublicKeyData
{
    EXEnsurePinnedServerKeyLoaded();
    return EXBase64Decode(EXAPIPinnedServerPublicKeyBase64, 65);
}

+ (NSString *)expectedKeyIdentifier
{
    return EXAPIExpectedKid;
}

- (instancetype)init
{
    return [self initWithBaseURLString:EXDefaultAPIBaseURL];
}

- (instancetype)initWithBaseURLString:(NSString *)baseURLString
{
    self = [super init];
    if (!self) return nil;
    NSString *base = baseURLString.length ? baseURLString : EXDefaultAPIBaseURL;
    while (base.length > 1 && [base hasSuffix:@"/"]) base = [base substringToIndex:base.length - 1];
    _baseURLString = [base copy];
    _seenResponseNonces = [NSMutableArray array];
    _seenResponseNonceSet = [NSMutableSet set];
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = EXAPIRequestTimeout;
    config.timeoutIntervalForResource = EXAPIResourceTimeout;
    config.HTTPMaximumConnectionsPerHost = 4;
    config.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    config.URLCache = nil;
    _session = [NSURLSession sessionWithConfiguration:config delegate:nil delegateQueue:nil];
    return self;
}

- (void)dealloc
{
    [_session invalidateAndCancel];
}

#pragma mark Session material

- (void)adoptSessionToken:(nullable NSString *)token
                   encKey:(nullable NSData *)encKey
                   macKey:(nullable NSData *)macKey
                sessionID:(nullable NSString *)sessionID
{
    self.sessionToken = token.length ? [token copy] : nil;
    self.sessionEncKey = encKey.length == 32 ? [encKey copy] : nil;
    self.sessionMacKey = macKey.length == 32 ? [macKey copy] : nil;
    self.sessionID = sessionID.length ? [sessionID copy] : nil;
}

- (void)clearSession
{
    self.sessionToken = nil;
    self.sessionEncKey = nil;
    self.sessionMacKey = nil;
    self.sessionID = nil;
    self.sessionCertificate = nil;
    self.activationTicket = nil;
    _sessionCertificateExpiresAt = 0;
    _activationTicketExpiresAt = 0;
}

- (void)adoptSessionCertificate:(nullable NSDictionary<NSString *, id> *)certificate
{
    if ([certificate isKindOfClass:NSDictionary.class] && [(NSDictionary *)certificate count] > 0) {
        self.sessionCertificate = [certificate copy];
        _sessionCertificateExpiresAt = EXAPIExpiryFromSignedClaimObject(certificate);
    } else {
        self.sessionCertificate = nil;
        _sessionCertificateExpiresAt = 0;
    }
}

- (nullable NSDictionary<NSString *, id> *)currentSessionCertificate
{
    return self.sessionCertificate;
}

- (BOOL)sessionCertificateExpiresWithin:(NSTimeInterval)seconds
{
    if (self.sessionCertificate == nil || _sessionCertificateExpiresAt <= 0) return YES;
    int64_t now = EXNowUnixSeconds();
    return _sessionCertificateExpiresAt <= now + (int64_t)seconds;
}

- (BOOL)hasUsableSessionCertificate
{
    return self.sessionCertificate != nil && _sessionCertificateExpiresAt > EXNowUnixSeconds();
}

- (void)adoptActivationTicket:(nullable NSDictionary<NSString *, id> *)ticket
{
    if ([ticket isKindOfClass:NSDictionary.class] && [(NSDictionary *)ticket count] > 0) {
        self.activationTicket = [ticket copy];
        _activationTicketExpiresAt = EXAPIExpiryFromSignedClaimObject(ticket);
    } else {
        self.activationTicket = nil;
        _activationTicketExpiresAt = 0;
    }
}

- (nullable NSDictionary<NSString *, id> *)currentActivationTicket
{
    return self.activationTicket;
}

#pragma mark Integrity attestation (task-75)

/// Full app_integrity object: EXSecurityGuard's identity/build/threat fields
/// plus device_id/os/os_build/model/machine/route. No secrets. Built fresh so
/// the ts is current (server accepts ±120 s); the header and the login body
/// may differ by at most a second.
- (NSDictionary<NSString *, id> *)appIntegrityPayload
{
    NSMutableDictionary<NSString *, id> *payload =
        [[[EXSecurityGuard sharedGuard] attestationDictionary] mutableCopy];
    EXDeviceInfo *device = [EXDeviceInfo currentDevice];
    payload[@"device_id"] = device.deviceId ?: @"";
    payload[@"os"] = device.osVersion ?: @"";
    payload[@"os_build"] = device.osBuild ?: @"";
    payload[@"model"] = device.machine ?: @"unknown";
    payload[@"machine"] = device.machine ?: @"unknown";
    payload[@"route"] = device.route ?: @"unknown";
    return [payload copy];
}

/// X-EX-INTEGRITY: base64 standard JSON of app_integrity (task-76 accepts this
/// header on every request; it is validated after the HMAC/session checks and
/// is NOT part of the canonical string — old clients/canonical stay compatible).
- (NSString *)appIntegrityHeaderValue
{
    NSError *error = nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:[self appIntegrityPayload] options:0 error:&error];
    if (!json.length || error) return @"";
    return EXBase64Encode(json) ?: @"";
}

/// task-75: best-effort compromised report to the public task-76 endpoint.
/// No key/token is sent; throttled to 1 per 10 min per process (also bounded
/// by the server's per-IP/per-device rate limit). Errors are ignored and this
/// never runs for a clean guard. Cannot be used to authorize anything.
- (void)reportIntegrityIfNeeded
{
    EXSecurityGuard *guard = [EXSecurityGuard sharedGuard];
    BOOL hardTamper = EXSecurityHardTamperDetected();
    if (![guard isCompromised] && !hardTamper) return;
    static CFAbsoluteTime lastReportAt = 0;
    static BOOL everReported = NO;
    @synchronized(self) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (everReported && (now - lastReportAt) < 600.0) return;
        everReported = YES;
        lastReportAt = now;
    }
    if (!self.baseURLString.length || self.session == nil) return;
    NSMutableDictionary<NSString *, id> *integrity = [[self appIntegrityPayload] mutableCopy];
    if (hardTamper) {
        // The ObjC guard methods may be hooked (the old crack forces
        // isCompromised=NO); the C probe cannot. Report the real state.
        integrity[@"guard"] = @"compromised";
        integrity[@"threat"] = @"repackaged";
    }
    NSData *body = EXJSONBody(@{ @"v": @2, @"app_integrity": [integrity copy] }, NULL);
    if (!body.length) return;
    NSMutableURLRequest *request = [self _plainRequestForPath:@"/api/external/integrity" method:@"POST"];
    request.HTTPBody = body;
    request.timeoutInterval = 8.0;
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:EXAPIProtocolVersion forHTTPHeaderField:@"X-EX-V"];
    [request setValue:EXAPIBuild forHTTPHeaderField:@"X-EX-BUILD"];
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            (void)data;
            (void)response;
            (void)error;
        }];
    [task resume];
}

#pragma mark Request construction

- (NSMutableURLRequest *)_plainRequestForPath:(NSString *)path method:(NSString *)method
{
    NSURL *url = [NSURL URLWithString:[self.baseURLString stringByAppendingString:path]];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:EXAPIRequestTimeout];
    request.HTTPMethod = method;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [request setValue:@"no-cache" forHTTPHeaderField:@"Cache-Control"];
    NSString *version = NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: @"1.2.9";
    NSString *build = NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"] ?: EXAPIBuild;
    [request setValue:[NSString stringWithFormat:@"EXTERNAL-IOS/%@ (%@) iOS/%@", version, build,
                       NSProcessInfo.processInfo.operatingSystemVersionString ?: @""]
   forHTTPHeaderField:@"User-Agent"];
    // task-75: attestation header on all external requests (login + signed).
    NSString *integrityHeader = [self appIntegrityHeaderValue];
    if (integrityHeader.length) [request setValue:integrityHeader forHTTPHeaderField:@"X-EX-INTEGRITY"];
    return request;
}

/// Builds a signed v2 request: canonical
/// EXR2|REQ|<METHOD>|<PATH_WITH_QUERY>|<TS>|<NONCE_B64>|<HEX_SHA256_BODY>
/// and HMAC-SHA256(mac_key, canonical) lowercase hex.
- (nullable NSMutableURLRequest *)_signedRequestForMethod:(NSString *)method
                                                     path:(NSString *)path
                                                     body:(nullable NSData *)body
                                         requestNonceB64:(NSString *_Nullable *_Nullable)outNonceB64
                                                    error:(NSError *_Nullable *_Nullable)error
{
    NSString *token = self.sessionToken;
    NSData *encKey = self.sessionEncKey;
    NSData *macKey = self.sessionMacKey;
    if (!token.length || encKey.length != 32 || macKey.length != 32) {
        if (error) *error = EXMakeError(EXErrorCodeNotAuthenticated, @"Sua sessão expirou. Entre novamente.");
        return nil;
    }
    // task-79: C-level hard tamper always blocks. The independent C session
    // certificate gate is required for every signed request except /me, which
    // is the bootstrap/renewal call that returns a fresh session_cert (the
    // server still authenticates it by token/HMAC/nonce and the response is
    // verified by EXSessionCertificate before any state is applied).
    if (EXSecurityHardTamperDetected()) {
        [self reportIntegrityIfNeeded];
        if (error) *error = EXMakeError(EXErrorCodeSecurityBlocked, @"Sua sessão não pôde ser validada com segurança. Entre novamente.");
        return nil;
    }
    if (![path isEqualToString:@"/api/external/me"] && !EXSessionCertificateGateIsOpen()) {
        if (error) *error = EXMakeError(EXErrorCodeSecurityBlocked, @"Sua sessão não pôde ser validada com segurança. Entre novamente.");
        return nil;
    }
    if ([[EXSecurityGuard sharedGuard] isCompromised]) {
        [self reportIntegrityIfNeeded];
        if (error) *error = EXMakeError(EXErrorCodeSecurityBlocked, [[EXSecurityGuard sharedGuard] blockedMessage]);
        return nil;
    }
    int64_t timestamp = EXNowUnixSeconds();
    NSData *nonceData = [EXCrypto randomBytes:16];
    NSString *nonceB64 = EXBase64Encode(nonceData);
    NSData *bodyData = body ?: [NSData data];
    NSString *bodyHash = [EXCrypto sha256Hex:bodyData];
    if (nonceData.length != 16 || !nonceB64.length || bodyHash.length != 64) {
        if (error) *error = EXMakeError(EXErrorCodeCrypto, @"Não foi possível preparar a solicitação segura. Tente novamente.");
        return nil;
    }
    NSString *canonical = [NSString stringWithFormat:@"EXR2|REQ|%@|%@|%lld|%@|%@",
                           method, path, (long long)timestamp, nonceB64, bodyHash];
    NSString *signature = [EXCrypto hmacSHA256HexWithKey:macKey
                                                    data:[canonical dataUsingEncoding:NSUTF8StringEncoding]];
    if (signature.length != 64) {
        if (error) *error = EXMakeError(EXErrorCodeCrypto, @"Não foi possível preparar a solicitação segura. Tente novamente.");
        return nil;
    }
    NSMutableURLRequest *request = [self _plainRequestForPath:path method:method];
    request.timeoutInterval = EXAPIRequestTimeout;
    request.HTTPBody = body;
    if (body) [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:[NSString stringWithFormat:@"Bearer %@", token] forHTTPHeaderField:@"Authorization"];
    [request setValue:[NSString stringWithFormat:@"%lld", (long long)timestamp] forHTTPHeaderField:@"X-EX-TS"];
    [request setValue:nonceB64 forHTTPHeaderField:@"X-EX-NONCE"];
    [request setValue:signature forHTTPHeaderField:@"X-EX-SIG"];
    [request setValue:EXAPIProtocolVersion forHTTPHeaderField:@"X-EX-V"];
    [request setValue:EXAPIBuild forHTTPHeaderField:@"X-EX-BUILD"];
    // task-79/task-80 (F-V9-1) server-validated headers (outside canonical/HMAC/AAD).
    // For sessions with app_build >= 22, X-EX-SESSION-CERT is MANDATORY on every
    // authenticated request except GET /me (renewal bootstrap) and POST /logout.
    // Send it while exp > now (margin 0; the server allows +30s skew);
    // EXSession proactively renews via /me when the cert is close to expiring
    // before /function. Expired cert is omitted on /me so renewal still works.
    int64_t now = EXNowUnixSeconds();
    BOOL certificateExemptPath = [path isEqualToString:@"/api/external/me"] ||
                                 [path isEqualToString:@"/api/external/logout"];
    if (!certificateExemptPath && self.sessionCertificate && self.sessionCertificateExpiresAt > now) {
        NSString *header = EXAPIBase64JSONHeaderValue(self.sessionCertificate);
        if (header.length) [request setValue:header forHTTPHeaderField:@"X-EX-SESSION-CERT"];
    }
    if ([path rangeOfString:@"/asset"].location != NSNotFound &&
        self.activationTicket && self.activationTicketExpiresAt > now) {
        NSString *header = EXAPIBase64JSONHeaderValue(self.activationTicket);
        if (header.length) [request setValue:header forHTTPHeaderField:@"X-EX-TICKET"];
    }
    if (outNonceB64) *outNonceB64 = nonceB64;
    return request;
}

#pragma mark Envelope opening

- (NSError *)_cryptoFailureError
{
    return EXMakeError(EXErrorCodeCrypto,
        @"Não foi possível validar a resposta segura do servidor. Tente novamente.");
}

- (NSError *)_clockFailureError
{
    return EXMakeError(EXErrorCodeCrypto,
        @"Não foi possível validar a resposta segura do servidor (relógio). Verifique a data e hora do aparelho e tente novamente.");
}

/// Validates a response envelope (ts ±120 s, replay nonce, AEAD tag/AAD),
/// decrypts it and returns the plaintext dictionary. `ok:false` becomes an
/// NSError (logical errors from /function, /asset, ...).
- (nullable NSDictionary *)_openResponseEnvelope:(NSDictionary *)envelope
                                           method:(NSString *)method
                                             path:(NSString *)path
                                 requestNonceB64:(NSString *)requestNonceB64
                                            error:(NSError *_Nullable *_Nullable)error
{
    NSError *cryptoError = [self _cryptoFailureError];
    id version = envelope[@"v"];
    id algorithm = envelope[@"alg"];
    if (![version isKindOfClass:NSNumber.class] || [version integerValue] != 2 ||
        ![algorithm isKindOfClass:NSString.class] || ![algorithm isEqualToString:@"AES-256-GCM"]) {
        if (error) *error = cryptoError;
        return nil;
    }
    int64_t timestamp = 0;
    if (!EXInt64FromJSON(envelope[@"ts"], &timestamp)) {
        if (error) *error = cryptoError;
        return nil;
    }
    if (!EXTimestampIsFresh(timestamp)) {
        if (error) *error = [self _clockFailureError];
        return nil;
    }
    NSString *nonceB64 = [envelope[@"nonce"] isKindOfClass:NSString.class] ? envelope[@"nonce"] : nil;
    NSData *nonce = EXBase64Decode(nonceB64, 12);
    NSData *tag = EXBase64Decode(envelope[@"tag"], 16);
    NSData *ciphertext = EXBase64Decode(envelope[@"data"], 0);
    if (!nonce || !tag || !ciphertext || !nonceB64.length) {
        if (error) *error = cryptoError;
        return nil;
    }
    NSData *encKey = self.sessionEncKey;
    if (encKey.length != 32) {
        if (error) *error = EXMakeError(EXErrorCodeNotAuthenticated, @"Sua sessão expirou. Entre novamente.");
        return nil;
    }
    @synchronized(self) {
        if ([self.seenResponseNonceSet containsObject:nonceB64]) {
            if (error) *error = EXMakeError(EXErrorCodeCrypto,
                @"Resposta duplicada do servidor foi recusada. Tente novamente.");
            return nil;
        }
    }
    NSString *aad = [NSString stringWithFormat:@"EXR2|RESP|%@ %@|%@|%lld|%@",
                     method, path, requestNonceB64, (long long)timestamp, nonceB64];
    NSData *plainData = [EXCrypto openWithCiphertext:ciphertext
                                                  tag:tag
                                                  key:encKey
                                                nonce:nonce
                                                  aad:[aad dataUsingEncoding:NSUTF8StringEncoding]];
    if (!plainData) {
        if (error) *error = cryptoError;
        return nil;
    }
    NSDictionary *plain = EXJSONDictionaryFromData(plainData);
    if (!plain) {
        if (error) *error = EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor. Tente novamente.");
        return nil;
    }
    // Register the nonce only after successful AEAD authentication.
    @synchronized(self) {
        if ([self.seenResponseNonceSet containsObject:nonceB64]) {
            if (error) *error = EXMakeError(EXErrorCodeCrypto,
                @"Resposta duplicada do servidor foi recusada. Tente novamente.");
            return nil;
        }
        [self.seenResponseNonceSet addObject:nonceB64];
        [self.seenResponseNonces addObject:nonceB64];
        while (self.seenResponseNonces.count > EXAPIResponseNonceCacheSize) {
            NSString *oldest = self.seenResponseNonces.firstObject;
            if (oldest) [self.seenResponseNonceSet removeObject:oldest];
            [self.seenResponseNonces removeObjectAtIndex:0];
        }
    }
    if (![plain[@"ok"] isKindOfClass:NSNumber.class] || ![plain[@"ok"] boolValue]) {
        NSString *code = [plain[@"code"] isKindOfClass:NSString.class] ? plain[@"code"] : nil;
        NSString *detail = [plain[@"detail"] isKindOfClass:NSString.class] ? plain[@"detail"] : nil;
        if (error) *error = EXErrorForServerCode(code, detail);
        return nil;
    }
    return plain;
}

#pragma mark Signed task

- (nullable NSURLSessionDataTask *)_performSignedRequestWithMethod:(NSString *)method
                                                              path:(NSString *)path
                                                              body:(nullable NSData *)body
                                                   requestTimeout:(NSTimeInterval)timeout
                                                         completion:(EXAPIDictionaryCompletion)completion
{
    if (!completion) return nil;
    NSError *signError = nil;
    NSString *requestNonce = nil;
    NSMutableURLRequest *request = [self _signedRequestForMethod:method
                                                           path:path
                                                           body:body
                                               requestNonceB64:&requestNonce
                                                          error:&signError];
    if (!request || !requestNonce.length) {
        EXDeliverMain(^{ completion(nil, signError ?: EXMakeError(EXErrorCodeCrypto, @"Não foi possível preparar a solicitação segura.")); });
        return nil;
    }
    if (timeout > 0.0) request.timeoutInterval = timeout;
    __block BOOL finished = NO;
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (finished) return;
        finished = YES;
        if (error) {
            NSError *networkError = EXNetworkError(error);
            EXDeliverMain(^{ completion(nil, networkError); });
            return;
        }
        if (![response isKindOfClass:NSHTTPURLResponse.class]) {
            EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor.")); });
            return;
        }
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (status == 401) {
            EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeUnauthorized, @"Sua sessão expirou. Entre novamente.")); });
            return;
        }
        if (status != 200) {
            NSError *httpError = EXHTTPError(status, data);
            EXDeliverMain(^{ completion(nil, httpError); });
            return;
        }
        NSDictionary *envelope = EXJSONDictionaryFromData(data);
        if (!envelope) {
            EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor. Tente novamente.")); });
            return;
        }
        NSError *envelopeError = nil;
        NSDictionary *plain = [self _openResponseEnvelope:envelope
                                                   method:method
                                                     path:path
                                         requestNonceB64:requestNonce
                                                    error:&envelopeError];
        if (!plain) {
            NSError *finalError = envelopeError ?: EXMakeError(EXErrorCodeCrypto, @"Não foi possível validar a resposta segura do servidor. Tente novamente.");
            EXDeliverMain(^{ completion(nil, finalError); });
            return;
        }
        EXDeliverMain(^{ completion(plain, nil); });
    }];
    [task resume];
    return task;
}

#pragma mark Login (v2 ECDH)

/// Validates and opens the login envelope, derives the session keys from the
/// ephemeral ECDH key and adopts the new session in memory.
- (nullable NSDictionary *)_openLoginEnvelope:(NSDictionary *)envelope
                                    ephemeral:(EXCryptoEphemeralKey *)ephemeral
                             serverPublicKey:(NSData *)serverPublicKey
                                  clientNonce:(NSData *)clientNonce
                              clientNonceB64:(NSString *)clientNonceB64
                                       error:(NSError *_Nullable *_Nullable)error
{
    NSError *cryptoError = [self _cryptoFailureError];
    id version = envelope[@"v"];
    id algorithm = envelope[@"alg"];
    id kid = envelope[@"kid"];
    if (![version isKindOfClass:NSNumber.class] || [version integerValue] != 2 ||
        ![algorithm isKindOfClass:NSString.class] || ![algorithm isEqualToString:@"AES-256-GCM"] ||
        ![kid isKindOfClass:NSString.class] || ![(NSString *)kid isEqualToString:EXAPIExpectedKid]) {
        if (error) *error = cryptoError;
        return nil;
    }
    int64_t timestamp = 0;
    if (!EXInt64FromJSON(envelope[@"ts"], &timestamp)) {
        if (error) *error = cryptoError;
        return nil;
    }
    if (!EXTimestampIsFresh(timestamp)) {
        if (error) *error = [self _clockFailureError];
        return nil;
    }
    NSData *serverNonce = EXBase64Decode(envelope[@"server_nonce"], 16);
    NSData *salt = EXBase64Decode(envelope[@"salt"], 16);
    NSData *nonce = EXBase64Decode(envelope[@"nonce"], 12);
    NSData *tag = EXBase64Decode(envelope[@"tag"], 16);
    NSData *ciphertext = EXBase64Decode(envelope[@"data"], 0);
    NSString *nonceB64 = [envelope[@"nonce"] isKindOfClass:NSString.class] ? envelope[@"nonce"] : nil;
    if (!serverNonce || !salt || !nonce || !tag || !ciphertext || !nonceB64.length) {
        if (error) *error = cryptoError;
        return nil;
    }
    NSDictionary *derived = [ephemeral deriveSessionKeysWithServerPublicKey:serverPublicKey
                                                                clientNonce:clientNonce
                                                                serverNonce:serverNonce
                                                                       salt:salt];
    NSData *encKey = [derived[@"enc_key"] isKindOfClass:NSData.class] ? derived[@"enc_key"] : nil;
    NSData *macKey = [derived[@"mac_key"] isKindOfClass:NSData.class] ? derived[@"mac_key"] : nil;
    if (encKey.length != 32 || macKey.length != 32) {
        if (error) *error = cryptoError;
        return nil;
    }
    NSString *aad = [NSString stringWithFormat:@"EXR2|RESP|POST /api/external/login|%@|%lld|%@",
                     clientNonceB64, (long long)timestamp, nonceB64];
    NSData *plainData = [EXCrypto openWithCiphertext:ciphertext
                                                  tag:tag
                                                  key:encKey
                                                nonce:nonce
                                                  aad:[aad dataUsingEncoding:NSUTF8StringEncoding]];
    if (!plainData) {
        if (error) *error = cryptoError;
        return nil;
    }
    NSDictionary *plain = EXJSONDictionaryFromData(plainData);
    if (!plain) {
        if (error) *error = EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor. Tente novamente.");
        return nil;
    }
    if (![plain[@"ok"] isKindOfClass:NSNumber.class] || ![plain[@"ok"] boolValue]) {
        NSString *code = [plain[@"code"] isKindOfClass:NSString.class] ? plain[@"code"] : nil;
        NSString *detail = [plain[@"detail"] isKindOfClass:NSString.class] ? plain[@"detail"] : nil;
        if (error) *error = EXErrorForServerCode(code, detail);
        return nil;
    }
    NSString *token = [plain[@"token"] isKindOfClass:NSString.class] ? plain[@"token"] : nil;
    NSString *sessionID = [plain[@"session_id"] isKindOfClass:NSString.class] ? plain[@"session_id"] : nil;
    if (!token.length) {
        if (error) *error = EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor (sessão ausente). Tente novamente.");
        return nil;
    }
    @synchronized(self) {
        if ([self.seenResponseNonceSet containsObject:nonceB64]) {
            if (error) *error = EXMakeError(EXErrorCodeCrypto, @"Resposta duplicada do servidor foi recusada. Tente novamente.");
            return nil;
        }
        [self.seenResponseNonceSet addObject:nonceB64];
        [self.seenResponseNonces addObject:nonceB64];
        while (self.seenResponseNonces.count > EXAPIResponseNonceCacheSize) {
            NSString *oldest = self.seenResponseNonces.firstObject;
            if (oldest) [self.seenResponseNonceSet removeObject:oldest];
            [self.seenResponseNonces removeObjectAtIndex:0];
        }
    }
    [self adoptSessionToken:token encKey:encKey macKey:macKey sessionID:sessionID];
    return plain;
}

- (nullable NSURLSessionDataTask *)loginWithKey:(NSString *)key
                                         device:(nullable NSDictionary<NSString *, id> *)device
                                     completion:(EXAPIDictionaryCompletion)completion
{
    if (!completion) return nil;
    if (![key isKindOfClass:NSString.class] || !key.length) {
        EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidInput, @"Informe sua key para entrar.")); });
        return nil;
    }
    if (EXSecurityHardTamperDetected()) {
        [self reportIntegrityIfNeeded];
        NSError *hardBlocked = EXMakeError(EXErrorCodeSecurityBlocked, @"O ambiente deste aparelho não é confiável. Feche o aplicativo e tente novamente.");
        EXDeliverMain(^{ completion(nil, hardBlocked); });
        return nil;
    }
    if ([[EXSecurityGuard sharedGuard] isCompromised]) {
        [self reportIntegrityIfNeeded];
        NSError *blocked = EXMakeError(EXErrorCodeSecurityBlocked, [[EXSecurityGuard sharedGuard] blockedMessage]);
        EXDeliverMain(^{ completion(nil, blocked); });
        return nil;
    }
    NSString *trimmed = [key stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length) {
        EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidInput, @"Informe sua key para entrar.")); });
        return nil;
    }
    EXEnsurePinnedServerKeyLoaded();
    NSData *serverPublicKey = EXBase64Decode(EXAPIPinnedServerPublicKeyBase64, 65);
    if (serverPublicKey.length != 65 || ((const unsigned char *)serverPublicKey.bytes)[0] != 0x04) {
        EXDeliverMain(^{ completion(nil, [self _cryptoFailureError]); });
        return nil;
    }
    EXCryptoEphemeralKey *ephemeral = [EXCryptoEphemeralKey new];
    NSData *clientPublic = [ephemeral publicKeyData];
    if (clientPublic.length != 65 || ((const unsigned char *)clientPublic.bytes)[0] != 0x04) {
        EXDeliverMain(^{ completion(nil, [self _cryptoFailureError]); });
        return nil;
    }
    NSData *clientNonce = [EXCrypto randomBytes:16];
    NSString *clientNonceB64 = EXBase64Encode(clientNonce);
    NSString *clientPublicB64 = EXBase64Encode(clientPublic);
    if (clientNonce.length != 16 || !clientNonceB64.length || !clientPublicB64.length) {
        EXDeliverMain(^{ completion(nil, [self _cryptoFailureError]); });
        return nil;
    }
    NSMutableDictionary *deviceCopy = [device isKindOfClass:NSDictionary.class]
        ? [device mutableCopy] : [NSMutableDictionary dictionary];
    deviceCopy[@"app_build"] = EXAPIBuild;
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"v"] = @2;
    body[@"key"] = trimmed;
    body[@"product"] = EXAPIProductExternalIOS;
    body[@"device"] = deviceCopy;
    body[@"client_pub"] = clientPublicB64;
    body[@"client_nonce"] = clientNonceB64;
    body[@"ts"] = @(EXNowUnixSeconds());
    // task-75/task-76: app_integrity top-level in the login body (plaintext
    // JSON alongside product/device; response remains AEAD; replay protected
    // by ts/client_nonce). The same header is sent on every request.
    body[@"app_integrity"] = [self appIntegrityPayload];
    NSError *bodyError = nil;
    NSData *payload = EXJSONBody(body, &bodyError);
    if (!payload) {
        EXDeliverMain(^{ completion(nil, bodyError); });
        return nil;
    }
    NSMutableURLRequest *request = [self _plainRequestForPath:@"/api/external/login" method:@"POST"];
    request.HTTPBody = payload;
    request.timeoutInterval = EXAPIRequestTimeout;
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [request setValue:EXAPIProtocolVersion forHTTPHeaderField:@"X-EX-V"];
    [request setValue:EXAPIBuild forHTTPHeaderField:@"X-EX-BUILD"];
    __block BOOL finished = NO;
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (finished) return;
        finished = YES;
        if (error) {
            NSError *networkError = EXNetworkError(error);
            EXDeliverMain(^{ completion(nil, networkError); });
            return;
        }
        if (![response isKindOfClass:NSHTTPURLResponse.class]) {
            EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor.")); });
            return;
        }
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (!EXStatusIsSuccess(status)) {
            NSError *httpError = EXHTTPError(status, data);
            EXDeliverMain(^{ completion(nil, httpError); });
            return;
        }
        NSDictionary *envelope = EXJSONDictionaryFromData(data);
        if (!envelope) {
            EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidResponse, @"Resposta inválida do servidor. Tente novamente.")); });
            return;
        }
        NSError *envelopeError = nil;
        NSDictionary *plain = [self _openLoginEnvelope:envelope
                                             ephemeral:ephemeral
                                      serverPublicKey:serverPublicKey
                                           clientNonce:clientNonce
                                       clientNonceB64:clientNonceB64
                                                error:&envelopeError];
        if (!plain) {
            NSError *finalError = envelopeError ?: [self _cryptoFailureError];
            EXDeliverMain(^{ completion(nil, finalError); });
            return;
        }
        EXDeliverMain(^{ completion(plain, nil); });
    }];
    [task resume];
    return task;
}

#pragma mark Public API

- (nullable NSURLSessionDataTask *)fetchMeWithToken:(NSString *)token
                                         completion:(EXAPIDictionaryCompletion)completion
{
    if (!completion) return nil;
    if (![token isKindOfClass:NSString.class] || !token.length) {
        EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeNotAuthenticated, @"Sua sessão expirou. Entre novamente.")); });
        return nil;
    }
    return [self _performSignedRequestWithMethod:@"GET"
                                            path:@"/api/external/me"
                                            body:nil
                                  requestTimeout:EXAPIRequestTimeout
                                      completion:completion];
}

- (nullable NSURLSessionDataTask *)setFunctionID:(nullable NSString *)functionID
                                           token:(NSString *)token
                                      completion:(EXAPIDictionaryCompletion)completion
{
    return [self setFunctionID:functionID active:YES token:token completion:completion];
}

- (nullable NSURLSessionDataTask *)setFunctionID:(nullable NSString *)functionID
                                           active:(BOOL)active
                                            token:(NSString *)token
                                       completion:(EXAPIDictionaryCompletion)completion
{
    if (!completion) return nil;
    if (![token isKindOfClass:NSString.class] || !token.length) {
        EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeNotAuthenticated, @"Sua sessão expirou. Entre novamente.")); });
        return nil;
    }
    if (functionID != nil && (![functionID isKindOfClass:NSString.class] || !functionID.length)) {
        EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidInput, @"Função inválida.")); });
        return nil;
    }
    // task-89: keep the legacy shape for null (deactivate all) and for the
    // old setFunctionID:token: entry point (active=YES + id); explicit
    // active:false selects a single slot on the backend.
    NSDictionary *body = nil;
    if (functionID == nil) {
        body = @{ @"function_id": NSNull.null };
    } else if (active) {
        body = @{ @"function_id": functionID, @"active": @YES };
    } else {
        body = @{ @"function_id": functionID, @"active": @NO };
    }
    NSError *bodyError = nil;
    NSData *payload = EXJSONBody(body, &bodyError);
    if (!payload) {
        EXDeliverMain(^{ completion(nil, bodyError); });
        return nil;
    }
    return [self _performSignedRequestWithMethod:@"POST"
                                            path:@"/api/external/function"
                                            body:payload
                                  requestTimeout:EXAPIRequestTimeout
                                      completion:completion];
}

- (nullable NSURLSessionDataTask *)logoutWithToken:(NSString *)token
                                        completion:(nullable EXAPILogoutCompletion)completion
{
    if (!completion) return nil;
    if (![token isKindOfClass:NSString.class] || !token.length ||
        !self.sessionToken.length || self.sessionEncKey.length != 32 || self.sessionMacKey.length != 32) {
        [self clearSession];
        EXDeliverMain(^{ completion(YES, nil); });
        return nil;
    }
    return [self _performSignedRequestWithMethod:@"POST"
                                            path:@"/api/external/logout"
                                            body:[NSData data]
                                  requestTimeout:EXAPIRequestTimeout
                                      completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
        (void)json;
        if (!error || EXErrorIsUnauthorized(error)) {
            [self clearSession];
            completion(YES, nil);
            return;
        }
        completion(NO, error);
    }];
}

#pragma mark Asset download (v2 raw only, decrypted in memory)

- (nullable NSURLSessionDataTask *)downloadAssetForFunctionID:(NSString *)functionID
                                                        format:(NSString *)format
                                                         token:(NSString *)token
                                                    completion:(EXAPIAssetCompletion)completion
{
    if (!completion) return nil;
    if (![functionID isKindOfClass:NSString.class] || !functionID.length) {
        EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidInput, @"Função inválida.")); });
        return nil;
    }
    if (![format isEqualToString:@"raw"]) {
        EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeInvalidInput,
            @"Formato de asset inválido. O EXTERNAL IOS usa apenas RAW.")); });
        return nil;
    }
    if (![token isKindOfClass:NSString.class] || !token.length) {
        EXDeliverMain(^{ completion(nil, EXMakeError(EXErrorCodeNotAuthenticated, @"Sua sessão expirou. Entre novamente.")); });
        return nil;
    }
    NSString *path = [NSString stringWithFormat:@"/api/external/functions/%@/asset?format=raw",
                      EXURLEncodePathComponent(functionID)];
    return [self _performSignedRequestWithMethod:@"GET"
                                            path:path
                                            body:nil
                                  requestTimeout:EXAPIResourceTimeout
                                      completion:^(NSDictionary<NSString *, id> *json, NSError *error) {
        if (error) {
            completion(nil, error);
            return;
        }
        NSString *responseFormat = [json[@"format"] isKindOfClass:NSString.class] ? json[@"format"] : nil;
        if (![responseFormat isEqualToString:@"raw"]) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity, @"O servidor entregou um formato de asset diferente do solicitado. O download foi descartado."));
            return;
        }
        if ([json[@"function_id"] isKindOfClass:NSString.class] &&
            ![(NSString *)json[@"function_id"] isEqualToString:functionID]) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity, @"O servidor entregou o asset de outra função. O download foi descartado."));
            return;
        }
        int64_t rawSizeValue = 0;
        if (!EXInt64FromJSON(json[@"raw_size"], &rawSizeValue) || rawSizeValue <= 0 ||
            (unsigned long long)rawSizeValue > EXAPIMaxAssetBytes) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity, @"O tamanho do asset informado pelo servidor é inválido. O download foi descartado."));
            return;
        }
        NSString *rawSha1Input = [json[@"raw_sha1"] isKindOfClass:NSString.class] ? json[@"raw_sha1"] : nil;
        NSString *rawSha1Hex = EXNormalizeDigestToHex(rawSha1Input);
        if (rawSha1Hex.length != 40) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity, @"O SHA-1 do asset informado pelo servidor é inválido. O download foi descartado."));
            return;
        }
        id dataValue = json[@"data"];
        if (![dataValue isKindOfClass:NSString.class] || ![(NSString *)dataValue length]) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity, @"O servidor não retornou os dados do asset."));
            return;
        }
        NSString *base64Asset = (NSString *)dataValue;
        // Reject oversized payloads before allocating the decoded buffer.
        if (base64Asset.length > ((EXAPIMaxAssetBytes * 4ULL) / 3ULL + 32ULL)) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity, @"O asset recebido é maior que o limite permitido."));
            return;
        }
        NSData *rawData = [[NSData alloc] initWithBase64EncodedString:base64Asset options:0];
        if (!rawData) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity, @"Os dados do asset não puderam ser decodificados. O download foi descartado."));
            return;
        }
        if (rawData.length != (NSUInteger)rawSizeValue || !EXDataMatchesDigest(rawData, rawSha1Hex)) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity,
                @"O asset baixado não passou na verificação de integridade (SHA-1/tamanho). Nada foi gravado no jogo. Tente novamente."));
            return;
        }
        // task-89: assetindexer.* (HS) must still be a UnityFS bundle, but the
        // HOLOGRAMA ARMAS target is a shaders.* file (not an assetindexer):
        // validate SHA-1/size above and do not require UnityFS magic for it.
        BOOL hologramAsset = [functionID rangeOfString:@"holograma" options:NSCaseInsensitiveSearch].location != NSNotFound;
        static const unsigned char unity[8] = { 'U', 'n', 'i', 't', 'y', 'F', 'S', 0x00 };
        if (!hologramAsset && (rawData.length < 8 || memcmp(rawData.bytes, unity, 8) != 0)) {
            completion(nil, EXMakeError(EXErrorCodeAssetIntegrity,
                @"O asset recebido não é um assetindexer UnityFS válido. O download foi descartado."));
            return;
        }
        EXAssetDownload *download = [EXAssetDownload new];
        download.data = rawData;
        // v2 does not use X-Raw-*/X-Gzip-* response headers: integrity was
        // already verified above from the decrypted JSON (raw_size/raw_sha1).
        download.headers = @{ @"X-EX-V": EXAPIProtocolVersion, @"X-EX-BUILD": EXAPIBuild };
        download.format = @"raw";
        download.gameVersion = [json[@"game_version"] isKindOfClass:NSString.class] ? json[@"game_version"] : @"";
        download.rawSha1 = rawSha1Hex;
        download.rawSize = (unsigned long long)rawSizeValue;
        download.gzipSha1 = @"";
        download.gzipSize = 0;
        download.gzipWire = @"";
        download.sha1 = EXSHA1HexString(rawData);
        completion(download, nil);
    }];
}

@end
