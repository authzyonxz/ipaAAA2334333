//
//  EXAPIClient.h
//  EXTERNAL IOS
//
//  HTTPS client for the EXTERNAL API v2 at https://proxyios.online.
//
//  Protocol (EXTERNAL-SECURITY-CONTRACT.md, sections 2-5; app 1.0.2 / build 3, protocol v2):
//   - Login: ECDH P-256 ephemeral (x9.63) against the pinned server key,
//     HKDF-SHA256 enc/mac keys, AES-256-GCM login envelope (AAD per contract).
//     No plaintext/v1 fallback.
//   - Every authenticated request is signed with HMAC-SHA256 over the exact
//     canonical string and carries Authorization + X-EX-TS / X-EX-NONCE /
//     X-EX-SIG / X-EX-V / X-EX-BUILD. Responses are AES-256-GCM envelopes; the
//     client validates ts ±120 s, rejects replayed response nonces and opens
//     only with the exact AAD.
//   - /asset?format=raw is decrypted in memory and verified (raw_size + hex
//     raw_sha1) before EXAssetDownload is delivered. No asset is cached to disk.
//   - The key/token/enc_key/mac_key are never logged; URLs never contain them.
//   - Every completion runs on the main thread.
//
//  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>
#import "EXModels.h"

NS_ASSUME_NONNULL_BEGIN

/// Default API origin (contract): https://proxyios.online
extern NSString *const EXDefaultAPIBaseURL;

/// A fully validated asset download returned by -downloadAssetForFunctionID:...
@interface EXAssetDownload : NSObject
/// The bytes for the requested format (v2 EXTERNAL flow: always RAW).
@property (nonatomic, strong, readonly) NSData *data;
/// Response headers (v2 synthesizes X-* validation headers from the envelope).
@property (nonatomic, copy, readonly) NSDictionary<NSString *, NSString *> *headers;
/// v2: always "raw".
@property (nonatomic, copy, readonly) NSString *format;
@property (nonatomic, copy, readonly) NSString *gameVersion;
/// SHA-1 of `data` (lowercase hex; v2 /asset returns hex).
@property (nonatomic, copy, readonly) NSString *rawSha1;
@property (nonatomic, readonly) unsigned long long rawSize;
@property (nonatomic, copy, readonly) NSString *gzipSha1;
@property (nonatomic, readonly) unsigned long long gzipSize;
@property (nonatomic, copy, readonly) NSString *gzipWire;
/// SHA-1 of `data` in lowercase hex.
@property (nonatomic, copy, readonly) NSString *sha1;
@end

/// json: parsed (decrypted, for v2) response object (NSDictionary), nil on error.
typedef void (^EXAPIDictionaryCompletion)(NSDictionary<NSString *, id> *_Nullable json, NSError *_Nullable error);
typedef void (^EXAPIAssetCompletion)(EXAssetDownload *_Nullable download, NSError *_Nullable error);
typedef void (^EXAPILogoutCompletion)(BOOL success, NSError *_Nullable error);

@interface EXAPIClient : NSObject

@property (nonatomic, copy, readonly) NSString *baseURLString;
@property (class, nonatomic, readonly) EXAPIClient *sharedClient;

/// v2 session material held in memory only (never logged/persisted here).
@property (nonatomic, copy, readonly, nullable) NSString *sessionToken;
@property (nonatomic, strong, readonly, nullable) NSData *sessionEncKey;
@property (nonatomic, strong, readonly, nullable) NSData *sessionMacKey;
@property (nonatomic, copy, readonly, nullable) NSString *sessionID;

- (instancetype)initWithBaseURLString:(NSString *)baseURLString NS_DESIGNATED_INITIALIZER;
- (instancetype)init;

/// v2: adopts the session material loaded from the Keychain (auto-login) or
/// after a login. The client uses it to sign requests and open envelopes.
- (void)adoptSessionToken:(nullable NSString *)token
                   encKey:(nullable NSData *)encKey
                   macKey:(nullable NSData *)macKey
                sessionID:(nullable NSString *)sessionID;
/// Forgets the in-memory session material (logout / fatal failure).
- (void)clearSession;

/// POST /api/external/login — v2 ECDH login. On success the decrypted payload
/// (plus token/session_id merged for EXSession) is returned and the client
/// keeps the derived enc_key/mac_key for the following requests.
- (nullable NSURLSessionDataTask *)loginWithKey:(NSString *)key
                                         device:(nullable NSDictionary<NSString *, id> *)device
                                     completion:(EXAPIDictionaryCompletion)completion;

/// GET /api/external/me — signed v2 request with the adopted session.
- (nullable NSURLSessionDataTask *)fetchMeWithToken:(NSString *)token
                                         completion:(EXAPIDictionaryCompletion)completion;

/// POST /api/external/function — {"function_id": id} activates;
/// {"function_id": null} deactivates. Signed v2 request.
- (nullable NSURLSessionDataTask *)setFunctionID:(nullable NSString *)functionID
                                           token:(NSString *)token
                                      completion:(EXAPIDictionaryCompletion)completion;

/// GET /api/external/functions/{id}/asset?format=raw — signed v2 request; the
/// envelope is opened in memory and the RAW bytes are delivered only after
/// raw_size + raw_sha1 + UnityFS checks pass. v1 gzip is no longer accepted.
- (nullable NSURLSessionDataTask *)downloadAssetForFunctionID:(NSString *)functionID
                                                        format:(NSString *)format
                                                         token:(NSString *)token
                                                    completion:(EXAPIAssetCompletion)completion;

/// POST /api/external/logout — signed v2 request. `success` is YES when the
/// server acknowledged the encrypted {ok:true} or the session was already
/// invalid (401); NO for network/server errors.
- (nullable NSURLSessionDataTask *)logoutWithToken:(NSString *)token
                                        completion:(nullable EXAPILogoutCompletion)completion;

/// task-75: best-effort report of a compromised integrity attestation to the
/// public POST /api/external/integrity (no key/token; throttled to 1 per 10 min
/// per process). Never affects the normal login/request flow; ignored errors.
- (void)reportIntegrityIfNeeded;

@end

NS_ASSUME_NONNULL_END
