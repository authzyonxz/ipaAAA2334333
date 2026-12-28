//
//  EXKeychain.m
//  EXTERNAL IOS
//
//  Key + token + v2 session material (enc_key/mac_key/session_id) and the
//  stable device.id in the iOS Keychain (Security.framework). Values are never
//  logged and never stored in NSUserDefaults or files.
//  GPL-3.0-or-later.
//

#import "EXKeychain.h"
#import "EXModels.h"
#import <Security/Security.h>

static NSString *const EXKeychainService = @"com.proxyremote.externalios.credentials";
static NSString *const EXKeychainKeyAccount = @"api-key";
static NSString *const EXKeychainTokenAccount = @"api-token";
static NSString *const EXKeychainEncKeyAccount = @"enc-key";
static NSString *const EXKeychainMacKeyAccount = @"mac-key";
static NSString *const EXKeychainSessionIDAccount = @"session-id";
static NSString *const EXKeychainSessionCertificateAccount = @"session-cert";
static NSString *const EXKeychainDeviceIDAccount = @"device-id";

static const NSUInteger EXKeychainSessionKeyLength = 32;

@implementation EXKeychain

#pragma mark - Low level item helpers

+ (NSMutableDictionary *)_baseQueryForAccount:(NSString *)account
{
    NSMutableDictionary *query = [NSMutableDictionary dictionary];
    query[(__bridge id)kSecClass] = (__bridge id)kSecClassGenericPassword;
    query[(__bridge id)kSecAttrService] = EXKeychainService;
    query[(__bridge id)kSecAttrAccount] = account;
    // Data protection keychain, not synchronizable, available after first unlock
    // on this device only (never leaves the phone through backups).
    query[(__bridge id)kSecAttrSynchronizable] = @NO;
    query[(__bridge id)kSecUseDataProtectionKeychain] = @YES;
    return query;
}

+ (BOOL)_storeData:(NSData *)data forAccount:(NSString *)account error:(NSError **)error
{
    if (![data isKindOfClass:NSData.class] || !data.length) {
        if (error) *error = EXMakeError(EXErrorCodeKeychain, @"Credencial vazia não pode ser salva.");
        return NO;
    }
    NSMutableDictionary *query = [self _baseQueryForAccount:account];
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, NULL);
    if (status == errSecSuccess) {
        NSDictionary *changes = @{ (__bridge id)kSecValueData: data,
                                   (__bridge id)kSecAttrAccessible: (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly };
        status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)changes);
    } else if (status == errSecItemNotFound) {
        NSMutableDictionary *add = [query mutableCopy];
        add[(__bridge id)kSecValueData] = data;
        add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
        add[(__bridge id)kSecAttrDescription] = @"EXTERNAL IOS";
        status = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
        if (status == errSecDuplicateItem) {
            NSDictionary *changes = @{ (__bridge id)kSecValueData: data,
                                       (__bridge id)kSecAttrAccessible: (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly };
            status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)changes);
        }
    }
    if (status != errSecSuccess) {
        if (error) *error = EXMakeError(EXErrorCodeKeychain, @"Não foi possível salvar suas credenciais com segurança neste aparelho.");
        return NO;
    }
    return YES;
}

+ (BOOL)_storeValue:(NSString *)value forAccount:(NSString *)account error:(NSError **)error
{
    NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding];
    return [self _storeData:data forAccount:account error:error];
}

+ (nullable NSData *)_loadDataForAccount:(NSString *)account
{
    NSMutableDictionary *query = [self _baseQueryForAccount:account];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess || !result) return nil;
    NSData *data = CFBridgingRelease(result);
    if (![data isKindOfClass:NSData.class] || !data.length) return nil;
    return data;
}

+ (nullable NSString *)_loadValueForAccount:(NSString *)account
{
    NSData *data = [self _loadDataForAccount:account];
    if (!data.length) return nil;
    NSString *value = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return value.length ? value : nil;
}

+ (BOOL)_deleteAccount:(NSString *)account error:(NSError **)error
{
    NSMutableDictionary *query = [self _baseQueryForAccount:account];
    OSStatus status = SecItemDelete((__bridge CFDictionaryRef)query);
    if (status == errSecSuccess || status == errSecItemNotFound) return YES;
    if (error) *error = EXMakeError(EXErrorCodeKeychain, @"Não foi possível remover suas credenciais deste aparelho.");
    return NO;
}

+ (BOOL)_deleteAccounts:(NSArray<NSString *> *)accounts error:(NSError **)error
{
    NSError *firstError = nil;
    for (NSString *account in accounts) {
        NSError *itemError = nil;
        if (![self _deleteAccount:account error:&itemError] && !firstError) firstError = itemError;
    }
    if (firstError) {
        if (error) *error = firstError;
        return NO;
    }
    return YES;
}

#pragma mark - Public API

+ (BOOL)saveAPIKey:(NSString *)key token:(NSString *)token error:(NSError *_Nullable *_Nullable)error
{
    if (![key isKindOfClass:NSString.class] || !key.length || ![token isKindOfClass:NSString.class] || !token.length) {
        if (error) *error = EXMakeError(EXErrorCodeKeychain, @"Não foi possível salvar credenciais incompletas.");
        return NO;
    }
    NSError *saveError = nil;
    if (![self _storeValue:key forAccount:EXKeychainKeyAccount error:&saveError]) {
        if (error) *error = saveError;
        return NO;
    }
    if (![self _storeValue:token forAccount:EXKeychainTokenAccount error:&saveError]) {
        // Do not leave a key without its matching token behind.
        NSError *ignored = nil;
        [self _deleteAccount:EXKeychainKeyAccount error:&ignored];
        if (error) *error = saveError;
        return NO;
    }
    return YES;
}

+ (BOOL)saveAPIKey:(NSString *)key
             token:(NSString *)token
            encKey:(NSData *)encKey
            macKey:(NSData *)macKey
         sessionID:(nullable NSString *)sessionID
             error:(NSError *_Nullable *_Nullable)error
{
    if (![key isKindOfClass:NSString.class] || !key.length ||
        ![token isKindOfClass:NSString.class] || !token.length ||
        ![encKey isKindOfClass:NSData.class] || encKey.length != EXKeychainSessionKeyLength ||
        ![macKey isKindOfClass:NSData.class] || macKey.length != EXKeychainSessionKeyLength) {
        if (error) *error = EXMakeError(EXErrorCodeKeychain, @"Não foi possível salvar uma sessão segura incompleta.");
        return NO;
    }
    NSError *saveError = nil;
    BOOL ok = [self _storeValue:key forAccount:EXKeychainKeyAccount error:&saveError] &&
              [self _storeValue:token forAccount:EXKeychainTokenAccount error:&saveError] &&
              [self _storeData:encKey forAccount:EXKeychainEncKeyAccount error:&saveError] &&
              [self _storeData:macKey forAccount:EXKeychainMacKeyAccount error:&saveError];
    if (ok && sessionID.length) {
        ok = [self _storeValue:sessionID forAccount:EXKeychainSessionIDAccount error:&saveError];
    } else if (ok) {
        NSError *ignored = nil;
        [self _deleteAccount:EXKeychainSessionIDAccount error:&ignored];
    }
    if (!ok) {
        // Never leave a half-written session behind (a later launch would try to
        // decrypt with mismatched keys).
        NSError *ignored = nil;
        [self clearCredentialsWithError:&ignored];
        if (error) *error = saveError ?: EXMakeError(EXErrorCodeKeychain, @"Não foi possível salvar a sessão segura.");
        return NO;
    }
    return YES;
}

+ (BOOL)saveSessionToken:(NSString *)token
                  encKey:(NSData *)encKey
                  macKey:(NSData *)macKey
               sessionID:(nullable NSString *)sessionID
                   error:(NSError *_Nullable *_Nullable)error
{
    if (![token isKindOfClass:NSString.class] || !token.length ||
        ![encKey isKindOfClass:NSData.class] || encKey.length != EXKeychainSessionKeyLength ||
        ![macKey isKindOfClass:NSData.class] || macKey.length != EXKeychainSessionKeyLength) {
        if (error) *error = EXMakeError(EXErrorCodeKeychain, @"Não foi possível salvar uma sessão segura incompleta.");
        return NO;
    }
    NSError *saveError = nil;
    BOOL ok = [self _storeValue:token forAccount:EXKeychainTokenAccount error:&saveError] &&
              [self _storeData:encKey forAccount:EXKeychainEncKeyAccount error:&saveError] &&
              [self _storeData:macKey forAccount:EXKeychainMacKeyAccount error:&saveError];
    if (ok && sessionID.length) {
        ok = [self _storeValue:sessionID forAccount:EXKeychainSessionIDAccount error:&saveError];
    }
    if (!ok) {
        if (error) *error = saveError ?: EXMakeError(EXErrorCodeKeychain, @"Não foi possível salvar a sessão segura.");
        return NO;
    }
    return YES;
}

+ (nullable NSString *)loadAPIKey
{
    return [self _loadValueForAccount:EXKeychainKeyAccount];
}

+ (nullable NSString *)loadToken
{
    return [self _loadValueForAccount:EXKeychainTokenAccount];
}

+ (nullable NSData *)loadEncKey
{
    NSData *data = [self _loadDataForAccount:EXKeychainEncKeyAccount];
    return data.length == EXKeychainSessionKeyLength ? data : nil;
}

+ (nullable NSData *)loadMacKey
{
    NSData *data = [self _loadDataForAccount:EXKeychainMacKeyAccount];
    return data.length == EXKeychainSessionKeyLength ? data : nil;
}

+ (nullable NSString *)loadSessionID
{
    return [self _loadValueForAccount:EXKeychainSessionIDAccount];
}

+ (BOOL)saveSessionCertificateJSON:(nullable NSString *)json error:(NSError *_Nullable *_Nullable)error
{
    if (![json isKindOfClass:NSString.class] || !json.length) {
        return [self _deleteAccount:EXKeychainSessionCertificateAccount error:error];
    }
    return [self _storeValue:json forAccount:EXKeychainSessionCertificateAccount error:error];
}

+ (nullable NSString *)loadSessionCertificateJSON
{
    return [self _loadValueForAccount:EXKeychainSessionCertificateAccount];
}

+ (nullable NSString *)loadOrCreateDeviceID
{
    // The process-wide cache guarantees one stable device.id even if a Keychain
    // read/store fails transiently between two logins.
    static NSString *cachedDeviceID;
    @synchronized(self) {
        NSString *stored = [self _loadValueForAccount:EXKeychainDeviceIDAccount];
        if (stored.length) {
            cachedDeviceID = stored;
            return stored;
        }
        if (cachedDeviceID.length) return cachedDeviceID;
        // Stable random UUID (lowercase), persisted in the Keychain. This is
        // the device.id used for the server-side device binding.
        NSString *fresh = [NSUUID.UUID.UUIDString lowercaseString];
        cachedDeviceID = fresh;
        NSError *error = nil;
        if (![self _storeValue:fresh forAccount:EXKeychainDeviceIDAccount error:&error]) {
            return fresh; // login still works; binding may need a Keychain-enabled retry
        }
        return fresh;
    }
}

+ (BOOL)hasCredentials
{
    NSString *key = [self loadAPIKey];
    NSString *token = [self loadToken];
    return key.length > 0 && token.length > 0;
}

+ (BOOL)hasSessionMaterial
{
    return [self loadToken].length > 0 && [self loadEncKey] != nil && [self loadMacKey] != nil;
}

+ (nullable NSDictionary<NSString *, NSString *> *)loadCredentials
{
    NSString *key = [self loadAPIKey];
    NSString *token = [self loadToken];
    if (!key.length || !token.length) return nil;
    return @{ @"key": key, @"token": token };
}

+ (BOOL)clearSessionWithError:(NSError *_Nullable *_Nullable)error
{
    return [self _deleteAccounts:@[EXKeychainTokenAccount, EXKeychainEncKeyAccount,
                                   EXKeychainMacKeyAccount, EXKeychainSessionIDAccount,
                                   EXKeychainSessionCertificateAccount]
                           error:error];
}

+ (BOOL)clearCredentialsWithError:(NSError *_Nullable *_Nullable)error
{
    // The device.id is deliberately NOT deleted: device binding survives logout
    // and a 401, so the same device can log in again with its key.
    return [self _deleteAccounts:@[EXKeychainKeyAccount, EXKeychainTokenAccount,
                                   EXKeychainEncKeyAccount, EXKeychainMacKeyAccount,
                                   EXKeychainSessionIDAccount, EXKeychainSessionCertificateAccount]
                           error:error];
}

@end
