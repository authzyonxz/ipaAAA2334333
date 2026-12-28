//
//  EXCrypto.h
//  EXTERNAL IOS
//
//  Objective-C interface for the CryptoKit implementation in EXCrypto.swift.
//  The declarations below mirror the @objc selectors exposed by the Swift
//  classes exactly, so Objective-C files do not need a generated Swift header.
//
//  Primitives (security contract v2): ECDH P-256 (x9.63 uncompressed, 65 B),
//  HKDF-SHA256 (info "EXTERNAL-IOS|v2|enc" / "|mac"), AES-256-GCM
//  (nonce 12 B, tag 16 B, explicit AAD) and HMAC-SHA256.
//
//  EXCryptoEphemeralKey keeps the ephemeral ECDH private key in memory only for
//  the duration of the login handshake; it is never persisted or logged.
//  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXCrypto : NSObject

/// Cryptographically secure random bytes (SystemRandomNumberGenerator).
+ (NSData *)randomBytes:(NSInteger)count;
/// Lowercase hex SHA-256.
+ (NSString *)sha256Hex:(NSData *)data;
/// Lowercase hex HMAC-SHA256.
+ (NSString *)hmacSHA256HexWithKey:(NSData *)key data:(NSData *)data;
/// Raw 32-byte HMAC-SHA256.
+ (NSData *)hmacSHA256WithKey:(NSData *)key data:(NSData *)data;
/// HKDF-SHA256 (extract+expand). Returns nil on invalid parameters/length.
+ (nullable NSData *)hkdfSHA256WithIKM:(NSData *)ikm
                                  salt:(NSData *)salt
                                  info:(NSString *)info
                                length:(NSInteger)length;
/// AES-256-GCM seal. Returns @{@"ciphertext": NSData, @"tag": NSData (16 B)}
/// or nil on invalid key/nonce/parameters. `aad` is authenticated verbatim.
+ (nullable NSDictionary<NSString *, NSData *> *)sealWithPlaintext:(NSData *)plaintext
                                                                key:(NSData *)key
                                                              nonce:(NSData *)nonce
                                                                aad:(NSData *)aad;
/// AES-256-GCM open (verifies tag + AAD). Returns nil if authentication fails.
+ (nullable NSData *)openWithCiphertext:(NSData *)ciphertext
                                    tag:(NSData *)tag
                                    key:(NSData *)key
                                  nonce:(NSData *)nonce
                                    aad:(NSData *)aad;

@end

/// One ephemeral ECDH P-256 key pair for a login attempt.
@interface EXCryptoEphemeralKey : NSObject

- (instancetype)init;
/// X9.63 uncompressed public key (65 bytes, first byte 0x04).
- (NSData *)publicKeyData;
/// Validates the pinned server public key (65 B, 0x04), performs ECDH and
/// derives the session keys:
///   salt_full = clientNonce(16) || serverNonce(16) || salt(16)
///   enc_key   = HKDF-SHA256(shared, salt_full, "EXTERNAL-IOS|v2|enc", 32)
///   mac_key   = HKDF-SHA256(shared, salt_full, "EXTERNAL-IOS|v2|mac", 32)
/// Returns @{@"enc_key": NSData(32), @"mac_key": NSData(32), @"shared": NSData(32)}
/// or nil when the server key is not a valid P-256 point / lengths are wrong.
- (nullable NSDictionary<NSString *, NSData *> *)deriveSessionKeysWithServerPublicKey:(NSData *)serverPublicKey
                                                                          clientNonce:(NSData *)clientNonce
                                                                          serverNonce:(NSData *)serverNonce
                                                                                 salt:(NSData *)salt;

@end

NS_ASSUME_NONNULL_END
