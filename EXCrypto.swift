//
//  EXCrypto.swift
//  EXTERNAL IOS
//
//  CryptoKit bridge for the EXTERNAL API v2 protocol:
//    ECDH P-256 (x9.63, 65 B) + HKDF-SHA256 + AES-256-GCM + HMAC-SHA256.
//  Compiled only by build.sh (Swift + CryptoKit, deployment target iOS 15).
//  The ephemeral ECDH private key lives in memory for one login handshake and
//  is never persisted or logged. No secret is logged here.
//
//  The @objc selectors below are mirrored by EXCrypto.h (hand-written), so the
//  Objective-C sources do not depend on a generated Swift header.
//
//  GPL-3.0-or-later.
//

import Foundation
import CryptoKit

// Swift type name differs from the module name (EXCrypto) and from the
// Objective-C class name exposed to EXCrypto.h (@objc(EXCrypto)).
@objc(EXCrypto)
final class EXCryptoBox: NSObject {

    /// Cryptographically secure random bytes.
    @objc(randomBytes:)
    static func randomBytes(_ count: Int) -> NSData {
        guard count > 0 else { return NSData() }
        var rng = SystemRandomNumberGenerator()
        let bytes = (0..<count).map { _ in UInt8.random(in: UInt8.min...UInt8.max, using: &rng) }
        return Data(bytes) as NSData
    }

    /// Lowercase hex SHA-256.
    @objc(sha256Hex:)
    static func sha256Hex(_ data: NSData) -> String {
        return SHA256.hash(data: data as Data).map { String(format: "%02x", $0) }.joined()
    }

    /// Lowercase hex HMAC-SHA256.
    @objc(hmacSHA256HexWithKey:data:)
    static func hmacSHA256Hex(key: NSData, data: NSData) -> String {
        let code = HMAC<SHA256>.authenticationCode(for: data as Data, using: SymmetricKey(data: key as Data))
        return Data(code).map { String(format: "%02x", $0) }.joined()
    }

    /// Raw 32-byte HMAC-SHA256.
    @objc(hmacSHA256WithKey:data:)
    static func hmacSHA256(key: NSData, data: NSData) -> NSData {
        let code = HMAC<SHA256>.authenticationCode(for: data as Data, using: SymmetricKey(data: key as Data))
        return Data(code) as NSData
    }

    /// HKDF-SHA256 (extract + expand).
    @objc(hkdfSHA256WithIKM:salt:info:length:)
    static func hkdfSHA256(ikm: NSData, salt: NSData, info: String, length: Int) -> NSData? {
        guard length > 0, length <= 255 * 32 else { return nil }
        let key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: ikm as Data),
                                         salt: salt as Data,
                                         info: Data(info.utf8),
                                         outputByteCount: length)
        return key.withUnsafeBytes { Data($0) } as NSData
    }

    /// AES-256-GCM seal (nonce 12 B, tag 16 B, explicit AAD).
    @objc(sealWithPlaintext:key:nonce:aad:)
    static func seal(plaintext: NSData, key: NSData, nonce: NSData, aad: NSData) -> NSDictionary? {
        let keyData = key as Data
        let nonceData = nonce as Data
        guard keyData.count == 32, nonceData.count == 12 else { return nil }
        guard let nonceBox = try? AES.GCM.Nonce(data: nonceData) else { return nil }
        guard let sealed = try? AES.GCM.seal(plaintext as Data,
                                             using: SymmetricKey(data: keyData),
                                             nonce: nonceBox,
                                             authenticating: aad as Data) else { return nil }
        return ["ciphertext": sealed.ciphertext as NSData, "tag": sealed.tag as NSData]
    }

    /// AES-256-GCM open; returns nil on tag/AAD failure.
    @objc(openWithCiphertext:tag:key:nonce:aad:)
    static func open(ciphertext: NSData, tag: NSData, key: NSData, nonce: NSData, aad: NSData) -> NSData? {
        let keyData = key as Data
        let nonceData = nonce as Data
        guard keyData.count == 32, nonceData.count == 12, (tag as Data).count == 16 else { return nil }
        guard let nonceBox = try? AES.GCM.Nonce(data: nonceData) else { return nil }
        guard let box = try? AES.GCM.SealedBox(nonce: nonceBox,
                                               ciphertext: ciphertext as Data,
                                               tag: tag as Data) else { return nil }
        guard let plain = try? AES.GCM.open(box,
                                            using: SymmetricKey(data: keyData),
                                            authenticating: aad as Data) else { return nil }
        return plain as NSData
    }
}

@objc(EXCryptoEphemeralKey)
final class EXCryptoEphemeralKey: NSObject {

    private let privateKey: P256.KeyAgreement.PrivateKey

    @objc override init() {
        self.privateKey = P256.KeyAgreement.PrivateKey()
        super.init()
    }

    /// X9.63 uncompressed public key (65 bytes, first byte 0x04).
    @objc(publicKeyData)
    func publicKeyData() -> NSData {
        return privateKey.publicKey.x963Representation as NSData
    }

    /// ECDH P-256 + HKDF-SHA256 derivation of enc_key/mac_key.
    @objc(deriveSessionKeysWithServerPublicKey:clientNonce:serverNonce:salt:)
    func deriveSessionKeys(serverPublicKey: NSData,
                           clientNonce: NSData,
                           serverNonce: NSData,
                           salt: NSData) -> NSDictionary? {
        let serverData = serverPublicKey as Data
        let clientData = clientNonce as Data
        let serverNonceData = serverNonce as Data
        let saltData = salt as Data
        guard serverData.count == 65, serverData.first == 0x04,
              clientData.count == 16, serverNonceData.count == 16, saltData.count == 16 else {
            return nil
        }
        guard let serverKey = try? P256.KeyAgreement.PublicKey(x963Representation: serverData) else {
            return nil
        }
        guard let secret = try? privateKey.sharedSecretFromKeyAgreement(with: serverKey) else {
            return nil
        }
        let shared = secret.withUnsafeBytes { Data($0) }
        guard shared.count == 32 else { return nil }

        // salt_full = client_nonce || server_nonce || salt  (contract §2/§3)
        var saltFull = Data()
        saltFull.append(clientData)
        saltFull.append(serverNonceData)
        saltFull.append(saltData)

        let encKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: shared),
                                            salt: saltFull,
                                            info: Data("EXTERNAL-IOS|v2|enc".utf8),
                                            outputByteCount: 32)
        let macKey = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: shared),
                                            salt: saltFull,
                                            info: Data("EXTERNAL-IOS|v2|mac".utf8),
                                            outputByteCount: 32)
        let encData = encKey.withUnsafeBytes { Data($0) }
        let macData = macKey.withUnsafeBytes { Data($0) }
        guard encData.count == 32, macData.count == 32 else { return nil }
        return ["enc_key": encData as NSData, "mac_key": macData as NSData, "shared": shared as NSData]
    }
}
