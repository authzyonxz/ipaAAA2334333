//
//  EXSessionCertificate.h
//  EXTERNAL IOS
//
//  task-79 (anti-@IOSIPACrack): cryptographic proof of the server session.
//
//  The backend (task-80 / contract §11) signs a short-lived `session_cert`
//  with the same pinned P-256 key used for the ECDH login:
//
//    claims = v=1|sid=<session_id>|kid=ex-k1|did=<device.id>|
//             ths=<sha256(token) hex>|fn=<fingerprint hex>|
//             act=<active_function or ->|iat=<ts>|exp=<ts>|bld=<build>
//    sig    = ECDSA P-256 / SHA-256 over UTF-8(claims), ASN.1 DER,
//             base64url without padding.
//
//  `fn` is the SHA-256 over all payload functions sorted by id:
//    id|raw_sha1(Base64 as sent)|raw_size|gzip_sha1(Base64 as sent)|
//    gzip_size|filename|game_version ; ... #act=<active or ->
//
//  A Substrate hook that fakes `isAuthenticated` / `_applyPayload` cannot mint
//  a valid signature. This module verifies the signature + claims against the
//  live token/session/device/build and the payload's own functions. It also
//  verifies the short-lived `activation_ticket` returned by POST /function and
//  enforces the independent C gate used by EXRootController and EXAPIClient.
//
//  Enforcement: builds >= 22 (EXSessionCertificateRequiredBuild) MUST present a
//  valid session_cert (and ticket for activation). Build <= 21 is legacy
//  compatible (no cert -> legacy gate allowed), which lets the server keep
//  old clients until min_build is raised. Simulator EX_DEBUG_MOCK=1 is
//  allowed to run without a certificate.
//
//  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Error domain for local certificate/ticket failures (used in userInfo).
FOUNDATION_EXPORT NSString *const EXSessionCertificateErrorDomain;
/// userInfo key (NSNumber BOOL): this error is a session-certificate failure;
/// EXSession clears the session material (keeping the key) and returns to Login.
FOUNDATION_EXPORT NSString *const EXSessionCertificateErrorKey;
/// Minimum CFBundleVersion that requires session_cert + activation_ticket.
FOUNDATION_EXPORT NSString *const EXSessionCertificateRequiredBuild; // "22"
/// Minimum CFBundleVersion whose session_cert `act` covers the whole active
/// set (1 HS + HOLOGRAMA, canonical `+` join) instead of the legacy single HS.
/// task-89: build 22/23 remain legacy; build >= 24 is dual-active canonical.
FOUNDATION_EXPORT NSString *const EXSessionCertificateDualActiveBuild; // "24"
/// Key id expected in session_cert/activation_ticket claims ("ex-k1").
FOUNDATION_EXPORT NSString *const EXSessionCertificateExpectedKid;

@interface EXSessionCertificate : NSObject

/// YES when the given CFBundleVersion (integer string) requires signed certs.
+ (BOOL)isEnforcementRequiredForBuild:(nullable NSString *)buildString;
/// Enforcement for the running build (Info.plist CFBundleVersion).
+ (BOOL)isEnforcementRequired;
/// YES when the build uses the task-88 dual-active canonical `act` / `/asset`
/// per-active-set rules (build >= 24). Builds 22/23 keep the exact legacy
/// single-slot cert/ticket semantics.
+ (BOOL)isDualActiveRequiredForBuild:(nullable NSString *)buildString;
+ (BOOL)isDualActiveRequired;

/// Recomputes the canonical fn fingerprint from the RAW payload `functions`
/// array and `active_function` (Base64 sha1 strings kept exactly as sent).
/// Returns nil + error on malformed payloads (never silently normalizes trust).
+ (nullable NSString *)fingerprintForPayloadFunctions:(nullable id)rawFunctions
                                       activeFunction:(nullable id)rawActiveFunction
                                                error:(NSError *_Nullable *_Nullable)error;

/// task-89 (build >= 24): same 9-function fingerprint + `#act=<canonical>`,
/// where canonical = active ids in `sort_order` joined by `+` (or `-`).
/// Validates `active_functions` (array of known ids, no duplicates).
+ (nullable NSString *)fingerprintForPayloadFunctions:(nullable id)rawFunctions
                                       activeFunctions:(nullable id)rawActiveFunctions
                                                error:(NSError *_Nullable *_Nullable)error;

/// task-89: canonical ordered active ids from payload `active_functions`
/// (IDs in `sort_order`; HS first, HOLOGRAMA last per backend). Validates the
/// array against the payload's functions list and rejects duplicates/unknowns.
+ (nullable NSArray<NSString *> *)canonicalActiveFunctionIDsForPayload:(NSDictionary *)payload
                                                                  error:(NSError *_Nullable *_Nullable)error;
/// Computes `act` (`a+b` or `-`) from `canonicalActiveFunctionIDsForPayload:`.
+ (nullable NSString *)canonicalActiveClaimForPayload:(NSDictionary *)payload
                                                error:(NSError *_Nullable *_Nullable)error;

/// Verifies `payload[@"session_cert"]` against token, current session_id,
/// device.id, build and the payload's functions/active function. On success
/// returns the validated {"claims","sig"} dictionary and opens the C gate.
/// In legacy mode (build < 22, no cert) returns nil without error and marks the
/// legacy gate allowed. On any failure returns nil + NSError (gate stays shut).
+ (nullable NSDictionary<NSString *, id> *)verifySessionCertificateInPayload:(NSDictionary *)payload
                                                                         token:(nullable NSString *)token
                                                                         error:(NSError *_Nullable *_Nullable)error;

/// Verifies `activation_ticket` from a successful POST /function (active
/// function) against the function/asset/token/session/device/build. Build >= 22
/// requires a valid ticket; build < 22 may omit it (legacy). Returns the
/// validated ticket dict, nil + error on failure; in legacy mode without a
/// ticket returns nil without error.
+ (nullable NSDictionary<NSString *, id> *)verifyActivationTicket:(nullable id)ticket
                                                       functionID:(NSString *)functionID
                                                   assetRawSha1Hex:(NSString *)assetRawSha1Hex
                                                        assetRawSize:(unsigned long long)assetRawSize
                                                               token:(nullable NSString *)token
                                                               error:(NSError *_Nullable *_Nullable)error;

@end

NS_ASSUME_NONNULL_END

/// Independent C gate (task-79): true only after EXSession verified a valid
/// session certificate (or legacy build < 22 / simulator mock). Also false if
/// the C anti-repackaging probe detected tampering. Not an ObjC method, so the
/// old crack's Substrate hooks cannot force it open. EXRootController and
/// EXAPIClient consult it directly.
FOUNDATION_EXPORT BOOL EXSessionCertificateGateIsOpen(void);
/// Closes the gate (logout / 401 / invalid cert / credential clear).
FOUNDATION_EXPORT void EXSessionCertificateResetGate(void);
/// Opens the legacy gate for builds < 22 only; ignored for build >= 22 or when
/// the C anti-repackaging probe is tampered. Called by the cert verifier.
FOUNDATION_EXPORT void EXSessionCertificateMarkLegacySession(void);
