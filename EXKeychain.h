//
//  EXKeychain.h
//  EXTERNAL IOS
//
//  Storage for the API key, bearer token and the v2 session material
//  (enc_key, mac_key, session_id) plus the stable device.id. Security.framework
//  only — never NSUserDefaults, never logs. Service:
//  com.proxyremote.externalios.credentials
//  Accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly.
//  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXKeychain : NSObject

/// Saves (or updates) the API key and the bearer token. Both are required.
+ (BOOL)saveAPIKey:(NSString *)key token:(NSString *)token error:(NSError *_Nullable *_Nullable)error;
/// v2: saves the complete session (key + token + enc_key + mac_key + session_id)
/// in a single call. On any failure the partial session is removed.
+ (BOOL)saveAPIKey:(NSString *)key
             token:(NSString *)token
            encKey:(NSData *)encKey
            macKey:(NSData *)macKey
         sessionID:(nullable NSString *)sessionID
             error:(NSError *_Nullable *_Nullable)error;
/// v2: replaces only the session material (token/enc/mac/session_id); the key
/// and the device.id are kept (used when a 401 triggers a token renewal).
+ (BOOL)saveSessionToken:(NSString *)token
                  encKey:(NSData *)encKey
                  macKey:(NSData *)macKey
               sessionID:(nullable NSString *)sessionID
                   error:(NSError *_Nullable *_Nullable)error;
/// Returns the stored API key, or nil.
+ (nullable NSString *)loadAPIKey;
/// Returns the stored bearer token, or nil. Never log this value.
+ (nullable NSString *)loadToken;
/// YES only when both the API key and the token are stored.
+ (BOOL)hasCredentials;
/// YES when token + 32-byte enc_key + 32-byte mac_key are stored (v2 session).
+ (BOOL)hasSessionMaterial;
/// Returns @{@"key": ..., @"token": ...} when both exist, otherwise nil.
+ (nullable NSDictionary<NSString *, NSString *> *)loadCredentials;
/// v2 session material (32 bytes each). Never log these values.
+ (nullable NSData *)loadEncKey;
+ (nullable NSData *)loadMacKey;
+ (nullable NSString *)loadSessionID;
/// task-79: the validated server session_cert JSON (public signed claims; no
/// secrets). Stored next to the session and removed by clearSession/credentials.
+ (BOOL)saveSessionCertificateJSON:(nullable NSString *)json error:(NSError *_Nullable *_Nullable)error;
+ (nullable NSString *)loadSessionCertificateJSON;
/// Stable random UUID used as device.id (v2 device binding). Created and stored
/// on first use; survives logout, 401 and app reinstalls while the Keychain does.
+ (nullable NSString *)loadOrCreateDeviceID;
/// Removes the whole session + key (logout / fatal credential error). The
/// device.id is intentionally preserved so the same device can log in again
/// after an admin/reseller unbind.
+ (BOOL)clearCredentialsWithError:(NSError *_Nullable *_Nullable)error;
/// Removes only token/enc_key/mac_key/session_id (a 401: the key is kept for
/// the automatic re-login). The device.id is preserved.
+ (BOOL)clearSessionWithError:(NSError *_Nullable *_Nullable)error;

@end

NS_ASSUME_NONNULL_END
