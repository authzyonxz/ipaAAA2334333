//
//  EXModels.h
//  EXTERNAL IOS
//
//  Value objects shared by the EXTERNAL IOS services and UI.
//  Fork of WQ Files 0.9.75 (GPL-3.0-or-later); this file is GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#pragma mark - Errors

/// Domain of every NSError produced by the EXTERNAL IOS services.
extern NSErrorDomain const EXErrorDomain;

typedef NS_ENUM(NSInteger, EXErrorCode) {
    EXErrorCodeUnknown = 0,
    EXErrorCodeNetwork,
    EXErrorCodeTimeout,
    EXErrorCodeServer,
    EXErrorCodeInvalidResponse,
    EXErrorCodeInvalidCredentials,      // key inválida / formato inválido (400)
    EXErrorCodeUnauthorized,            // token inválido, key expirada ou revogada (401/403)
    EXErrorCodeFunctionUnavailable,     // função em manutenção / sem asset / 409
    EXErrorCodeAssetUnavailable,        // 404 no download do asset
    EXErrorCodeAssetIntegrity,          // hash/tamanho/cabeçalhos do asset não conferem
    EXErrorCodeKeychain,
    EXErrorCodeBusy,
    EXErrorCodeNotAuthenticated,
    EXErrorCodeInvalidInput,
    EXErrorCodeUnsupportedIOS,
    EXErrorCodeNeedsCarrier,            // hotd0g (iOS 18/27) sem carrier configurado
    EXErrorCodeNoContainer,             // container do Free Fire inacessível/não encontrado
    EXErrorCodeTargetNotFound,          // assetindexer não encontrado no container
    EXErrorCodeInvalidTargetFormat,     // magic do assetindexer desconhecido
    EXErrorCodeBackupFailed,
    EXErrorCodeWriteFailed,
    EXErrorCodeVerificationFailed,
    EXErrorCodeRollbackFailed,
    EXErrorCodeRestoreFailed,
    EXErrorCodeCancelled,
    EXErrorCodeStaleState,
    EXErrorCodeDeviceMismatch,      // key vinculada a outro device.id (403 login)
    EXErrorCodeUnsupportedBuild,    // app build < 2 / headers v2 rejeitados
    EXErrorCodeRateLimited,         // muitas tentativas de login (429)
    EXErrorCodeSecurityBlocked,     // EXSecurityGuard: ambiente não confiável
    EXErrorCodeCrypto,              // falha de ECDH/HKDF/AES-GCM/HMAC ou envelope inválido
    EXErrorCodeNeedsKernel,         // iOS 17–18.7.1: rota kernel disponível, mas ainda não confirmada pelo usuário
    EXErrorCodeSessionCertificate,  // task-79: session_cert/assinatura inválidos (limpa sessão, mantém key)
};

/// Error userInfo key (NSNumber, BOOL): on a failed apply/restore, YES when the
/// game file is known to still hold exactly the bytes it had before the call
/// (so the caller may safely roll the backend back to its previous function).
extern NSString *const EXErrorUserInfoTargetUnchangedKey;
/// Error userInfo key (NSNumber, BOOL): YES when the local file could not be
/// put back into any known state (rollback failed).
extern NSString *const EXErrorUserInfoRollbackFailedKey;

/// Builds an NSError in EXErrorDomain. `message` must be a user-facing text in
/// Brazilian Portuguese (it becomes localizedDescription).
NSError *EXMakeError(EXErrorCode code, NSString *message);
NSError *EXMakeErrorWithCause(EXErrorCode code, NSString *message, NSError *_Nullable cause);
/// YES for errors that mean the session/token is no longer valid (401/403).
BOOL EXErrorIsUnauthorized(NSError *_Nullable error);
/// YES when the stored key/session cannot be used anymore and must be removed
/// from the Keychain (invalid/expired/revoked key, device mismatch). Never true
/// for network/timeout/rate-limit errors: those keep the key for auto-login.
BOOL EXErrorIsCredentialFatal(NSError *_Nullable error);

#pragma mark - SHA-1 helpers

/// Lowercase hex SHA-1 of `data` (40 chars).
NSString *EXSHA1HexString(NSData *data);
/// Standard Base64 SHA-1 of `data` (28 chars, with '=' padding).
NSString *EXSHA1Base64String(NSData *data);
/// Accepts either a 40-char hex digest or a Base64 SHA-1 (as sent by the API).
/// Returns lowercase hex or nil when `digest` is not a valid SHA-1 text.
NSString *_Nullable EXNormalizeDigestToHex(NSString *_Nullable digest);
/// Compares two digest strings regardless of hex/Base64 encoding or case.
BOOL EXDigestsEqual(NSString *_Nullable a, NSString *_Nullable b);
/// YES when the SHA-1 of `data` matches `digest` (hex or Base64).
BOOL EXDataMatchesDigest(NSData *data, NSString *_Nullable digest);

#pragma mark - EXKeyInfo

/// License/key data returned by /api/external/login and /api/external/me.
@interface EXKeyInfo : NSObject
@property (nonatomic, copy, readonly) NSString *key;
/// Server status: pending, active, expired, revoked (or unknown).
@property (nonatomic, copy, readonly) NSString *status;
@property (nonatomic, readonly) NSInteger days;
/// "external_ios" (v2). Defaults to external_ios when omitted.
@property (nonatomic, copy, readonly) NSString *product;
@property (nonatomic, strong, readonly, nullable) NSDate *activatedAt;
@property (nonatomic, strong, readonly, nullable) NSDate *expiresAt;
@property (nonatomic, readonly) NSTimeInterval remainingSeconds;

@property (nonatomic, readonly) BOOL isActive;
@property (nonatomic, readonly) BOOL isPending;
@property (nonatomic, readonly) BOOL isExpiredOrRevoked;
/// "Ativa", "Pendente", "Expirada", "Revogada" (PT-BR).
@property (nonatomic, copy, readonly) NSString *statusText;
/// Key with the middle groups hidden: "ABCD-••••-WXYZ".
@property (nonatomic, copy, readonly) NSString *maskedKey;
/// "12 dias restantes", "Menos de 1 dia", "Expirada", ... (PT-BR).
@property (nonatomic, copy, readonly) NSString *remainingText;
/// Localized expiry date ("18/12/2026 21:30") or "—".
@property (nonatomic, copy, readonly) NSString *expiresAtText;
@property (nonatomic, readonly) NSInteger remainingDays;

+ (nullable instancetype)keyInfoWithDictionary:(NSDictionary *)dictionary;
@end

#pragma mark - EXAssetInfo

/// task-84/task-89: fixed HOLOGRAMA ARMAS companion id (backend contract v10).
FOUNDATION_EXPORT NSString *const EXHologramFunctionIdentifier;
/// YES for the hologram companion (identifier contains "holograma"; fixed id
/// `ext_holograma_armas`, icon `weapon`). Used to route the 2nd active slot /
/// shaders target without hard-coding the id across the app.
FOUNDATION_EXPORT BOOL EXFunctionIdentifierIsHologram(NSString *_Nullable identifier);

/// Metadata of the asset (assetindexer) currently attached to a function.
/// SHA-1 strings are kept as the API sends them (Base64); use the helpers
/// above / -sha1ForFormat: to compare.
@interface EXAssetInfo : NSObject
@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, copy, readonly) NSString *filename;
@property (nonatomic, copy, readonly) NSString *gameVersion;
@property (nonatomic, copy, readonly) NSString *rawSha1;
@property (nonatomic, readonly) unsigned long long rawSize;
@property (nonatomic, copy, readonly) NSString *gzipSha1;
@property (nonatomic, readonly) unsigned long long gzipSize;
/// Wire representation of the gzip hash (escaped Base64, as the game manifest
/// uses). Informational; not needed by the UI.
@property (nonatomic, copy, readonly) NSString *gzipWire;
@property (nonatomic, copy, readonly) NSString *target;
@property (nonatomic, strong, readonly, nullable) NSDate *uploadedAt;

+ (nullable instancetype)assetInfoWithDictionary:(NSDictionary *)dictionary;
- (NSString *)sha1ForFormat:(NSString *)format;
- (unsigned long long)sizeForFormat:(NSString *)format;
@end

#pragma mark - EXFunctionInfo

/// One of the 8 EXTERNAL functions returned by the API.
@interface EXFunctionInfo : NSObject
/// API id, e.g. "ext_hs_alto".
@property (nonatomic, copy, readonly) NSString *identifier;
@property (nonatomic, copy, readonly) NSString *name;
/// The API "description" field (not named `description` because that is an
/// NSObject selector).
@property (nonatomic, copy, readonly) NSString *summary;
@property (nonatomic, copy, readonly) NSString *icon;
@property (nonatomic, readonly) NSInteger sortOrder;
/// "active", "maintenance", ...
@property (nonatomic, copy, readonly) NSString *state;
/// state == active AND an asset exists.
@property (nonatomic, readonly, getter=isAvailable) BOOL available;
@property (nonatomic, readonly, getter=isActive) BOOL active;
@property (nonatomic, strong, readonly, nullable) EXAssetInfo *asset;

@property (nonatomic, readonly, getter=isMaintenance) BOOL maintenance;
/// "Disponível", "Em manutenção" ou "Aguardando publicação" (PT-BR).
@property (nonatomic, copy, readonly) NSString *stateText;
/// Same text when the function cannot be activated, nil when available.
@property (nonatomic, copy, readonly, nullable) NSString *blockedReasonText;

+ (nullable instancetype)functionInfoWithDictionary:(NSDictionary *)dictionary;
/// Returns a copy with `active` set to `active`.
- (instancetype)functionWithActive:(BOOL)active;
@end

#pragma mark - EXAppConfig

/// Server-provided configuration (game bundle, target path, minimum iOS).
@interface EXAppConfig : NSObject
@property (nonatomic, copy, readonly) NSString *gameBundleID;
@property (nonatomic, copy, readonly) NSString *target;
@property (nonatomic, copy, readonly) NSString *supportedIOSMin;
@property (nonatomic, copy, readonly) NSString *serverBaseURL;

+ (instancetype)defaultConfig;
+ (instancetype)configWithDictionary:(nullable NSDictionary *)dictionary;
@end

#pragma mark - EXAccessState

/// State of the game-container access (shown by the Início screen and Conta).
typedef NS_ENUM(NSInteger, EXAccessState) {
    EXAccessStateUnknown = 0,   // not checked yet
    EXAccessStatePreparing,     // locating container / checking health
    EXAccessStateReady,         // container and assetindexer found
    EXAccessStateNeedsCarrier,  // iOS 18/27 hotd0g: pick an "On My iPhone" folder
    EXAccessStateNeedsKernel,   // iOS 17–18.7.1: kernel route supported, waiting for the explicit "Ativar acesso kernel" confirmation
    EXAccessStateNeedsAccess,   // no container / assetindexer found; retry may help
    EXAccessStateError,         // unexpected failure
};

/// State of the local game file relative to the app's backup metadata.
typedef NS_ENUM(NSInteger, EXAppliedState) {
    EXAppliedStateUnknown = 0,  // not checked yet
    EXAppliedStateNoBackup,     // no backup metadata in the app
    EXAppliedStateOriginal,     // game file matches the stored original backup
    EXAppliedStateApplied,      // game file matches an injected asset (see appliedFunctionID)
    EXAppliedStateDivergent,    // game file matches neither original nor injected record
    EXAppliedStateTargetMissing,// backup exists but the target file was not found
};

NS_ASSUME_NONNULL_END
