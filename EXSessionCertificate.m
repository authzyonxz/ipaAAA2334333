//
//  EXSessionCertificate.m
//  EXTERNAL IOS
//
//  task-79: ECDSA P-256/SHA-256 session certificate + activation ticket
//  verification and the independent C gate that blocks forged local payloads
//  (e.g. @IOSIPACrack's faked isAuthenticated/_applyPayload).
//
//  GPL-3.0-or-later.
//

#import "EXSessionCertificate.h"
#import "EXAPIClient.h"
#import "EXCrypto.h"
#import "EXDeviceInfo.h"
#import "EXModels.h"
#import "EXSecurityGuard.h"
#import <Security/Security.h>
#import <TargetConditionals.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>

NSString *const EXSessionCertificateErrorDomain = @"EXSessionCertificateErrorDomain";
NSString *const EXSessionCertificateErrorKey = @"EXSessionCertificateError";
NSString *const EXSessionCertificateRequiredBuild = @"22";
NSString *const EXSessionCertificateDualActiveBuild = @"24";
NSString *const EXSessionCertificateExpectedKid = @"ex-k1";

static volatile int g_exSessionCertificateGateOpen = 0;
static volatile int g_exSessionCertificateLegacyAllowed = 0;

static NSError *EXSessionCertificateError(NSString *message)
{
    NSDictionary *info = @{
        NSLocalizedDescriptionKey: message.length ? message
            : @"A sessão segura não pôde ser validada. Entre novamente.",
        EXSessionCertificateErrorKey: @YES,
    };
    return [NSError errorWithDomain:EXSessionCertificateErrorDomain
                               code:1
                           userInfo:info];
}

static NSError *EXSessionCertificateSessionError(void)
{
    return EXSessionCertificateError(@"A sessão segura não pôde ser validada. Entre novamente.");
}

static NSError *EXSessionCertificateTicketError(void)
{
    return EXSessionCertificateError(@"A ativação segura não pôde ser validada. Tente novamente.");
}

static BOOL EXSessionCertificateMockBypass(void)
{
#if EXTERNAL_SIMULATOR
    NSString *mock = NSProcessInfo.processInfo.environment[@"EX_DEBUG_MOCK"];
    if ([mock isEqualToString:@"1"]) return YES;
#endif
    return NO;
}

BOOL EXSessionCertificateGateIsOpen(void)
{
    if (EXSessionCertificateMockBypass()) return YES;
    if (EXSecurityHardTamperDetected()) return NO;
    if (g_exSessionCertificateGateOpen) return YES;
    if (g_exSessionCertificateLegacyAllowed && ![EXSessionCertificate isEnforcementRequired]) return YES;
    return NO;
}

void EXSessionCertificateResetGate(void)
{
    g_exSessionCertificateGateOpen = 0;
    g_exSessionCertificateLegacyAllowed = 0;
}

void EXSessionCertificateMarkLegacySession(void)
{
    if ([EXSessionCertificate isEnforcementRequired]) return;
    if (EXSecurityHardTamperDetected()) return;
    g_exSessionCertificateLegacyAllowed = 1;
}

static NSString *EXSessionCertificateCurrentBuild(void)
{
    id value = NSBundle.mainBundle.infoDictionary[@"CFBundleVersion"];
    if ([value isKindOfClass:NSString.class]) return value;
    if (value) return [value description];
    return @"";
}

static BOOL EXSessionCertificateStrictInt(id value, int64_t *out)
{
    if (![value isKindOfClass:NSNumber.class]) return NO;
    const char *type = [(NSNumber *)value objCType];
    if (!type || strcmp(type, @encode(BOOL)) == 0 || strcmp(type, "c") == 0 || strcmp(type, "B") == 0) return NO;
    double asDouble = [(NSNumber *)value doubleValue];
    int64_t asInt = [(NSNumber *)value longLongValue];
    if ((double)asInt != asDouble) return NO;
    if (out) *out = asInt;
    return YES;
}

static BOOL EXSessionCertificateStrictDecimalString(NSString *value, int64_t *out)
{
    if (![value isKindOfClass:NSString.class] || !value.length || value.length > 20) return NO;
    if ([value rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location != NSNotFound) {
        return NO;
    }
    char *end = NULL;
    errno = 0;
    long long parsed = strtoll(value.UTF8String, &end, 10);
    if (errno != 0 || end == NULL || *end != '\0') return NO;
    if (out) *out = (int64_t)parsed;
    return YES;
}

static BOOL EXSessionCertificateIsHexLower(NSString *text, NSUInteger length)
{
    if (![text isKindOfClass:NSString.class] || text.length != length) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
    return [text rangeOfCharacterFromSet:[allowed invertedSet]].location == NSNotFound;
}

static BOOL EXSessionCertificateConstantTimeEqual(NSString *a, NSString *b)
{
    if (![a isKindOfClass:NSString.class] || ![b isKindOfClass:NSString.class]) return NO;
    NSData *da = [a dataUsingEncoding:NSUTF8StringEncoding];
    NSData *db = [b dataUsingEncoding:NSUTF8StringEncoding];
    if (!da || !db || da.length != db.length) return NO;
    const uint8_t *pa = da.bytes;
    const uint8_t *pb = db.bytes;
    uint8_t diff = 0;
    for (NSUInteger i = 0; i < da.length; i++) diff |= (uint8_t)(pa[i] ^ pb[i]);
    return diff == 0;
}

static NSString *EXSessionCertificateTokenHash(NSString *token)
{
    if (![token isKindOfClass:NSString.class] || !token.length) return nil;
    NSData *data = [token dataUsingEncoding:NSUTF8StringEncoding];
    if (!data.length) return nil;
    return [[EXCrypto sha256Hex:data] lowercaseString];
}

static NSData *EXSessionCertificateDecodeBase64URL(NSString *text)
{
    if (![text isKindOfClass:NSString.class] || !text.length || text.length > 4096) return nil;
    if ([text rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) return nil;
    NSString *normalized = [[text stringByReplacingOccurrencesOfString:@"-" withString:@"+"]
                            stringByReplacingOccurrencesOfString:@"_" withString:@"/"];
    NSUInteger remainder = normalized.length % 4;
    if (remainder == 1) return nil;
    if (remainder > 0) normalized = [normalized stringByAppendingString:[@"====" substringToIndex:4 - remainder]];
    NSData *data = [[NSData alloc] initWithBase64EncodedString:normalized options:0];
    return data.length ? data : nil;
}

/// Verifies ECDSA P-256/SHA-256 (ASN.1 DER) over the UTF-8 claims using the
/// pinned server P-256 key (the same key pinned for the ECDH login envelope).
static BOOL EXSessionCertificateVerifySignature(NSString *claims, NSString *signatureBase64URL)
{
    if (![claims isKindOfClass:NSString.class] || !claims.length) return NO;
    NSData *message = [claims dataUsingEncoding:NSUTF8StringEncoding];
    NSData *signature = EXSessionCertificateDecodeBase64URL(signatureBase64URL);
    if (!message.length || signature.length < 8 || signature.length > 512) return NO;
    NSData *publicKeyData = [EXAPIClient pinnedServerPublicKeyData];
    if (publicKeyData.length != 65 || ((const uint8_t *)publicKeyData.bytes)[0] != 0x04) return NO;
    NSDictionary *attributes = @{
        (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeECSECPrimeRandom,
        (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPublic,
        (__bridge id)kSecAttrKeySizeInBits: @256,
    };
    CFErrorRef keyError = NULL;
    SecKeyRef key = SecKeyCreateWithData((__bridge CFDataRef)publicKeyData,
                                         (__bridge CFDictionaryRef)attributes,
                                         &keyError);
    if (!key) {
        if (keyError) CFRelease(keyError);
        return NO;
    }
    CFErrorRef verifyError = NULL;
    BOOL valid = SecKeyVerifySignature(key,
        kSecKeyAlgorithmECDSASignatureMessageX962SHA256,
        (__bridge CFDataRef)message,
        (__bridge CFDataRef)signature,
        &verifyError);
    if (verifyError) CFRelease(verifyError);
    CFRelease(key);
    return valid ? YES : NO;
}

#pragma mark - Claim parsing

/// Splits `k=v|k=v|...` in exact expected key order. Rejects missing/extra/
/// reordered keys, empty values (act may be "-"), pipe/equals in values.
static BOOL EXSessionCertificateParseClaims(NSString *claims,
                                            NSArray<NSString *> *expectedKeys,
                                            NSDictionary<NSString *, NSString *> *_Nullable *_Nullable out,
                                            NSError *_Nullable *_Nullable error)
{
    if (![claims isKindOfClass:NSString.class] || !claims.length || claims.length > 4096) {
        if (error) *error = EXSessionCertificateSessionError();
        return NO;
    }
    NSArray<NSString *> *parts = [claims componentsSeparatedByString:@"|"];
    if (parts.count != expectedKeys.count) {
        if (error) *error = EXSessionCertificateSessionError();
        return NO;
    }
    NSMutableDictionary<NSString *, NSString *> *values = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < expectedKeys.count; i++) {
        NSString *part = parts[i];
        NSString *key = expectedKeys[i];
        NSString *prefix = [key stringByAppendingString:@"="];
        if (![part hasPrefix:prefix]) {
            if (error) *error = EXSessionCertificateSessionError();
            return NO;
        }
        NSString *value = [part substringFromIndex:prefix.length];
        if (!value.length || [value containsString:@"="] || [value containsString:@"|"]) {
            if (error) *error = EXSessionCertificateSessionError();
            return NO;
        }
        values[key] = value;
    }
    if (out) *out = [values copy];
    return YES;
}

@implementation EXSessionCertificate

#pragma mark - Fingerprint

+ (nullable NSString *)fingerprintForPayloadFunctions:(nullable id)rawFunctions
                                       activeFunction:(nullable id)rawActiveFunction
                                                error:(NSError *_Nullable *_Nullable)error
{
    if (![rawFunctions isKindOfClass:NSArray.class]) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSArray *functions = (NSArray *)rawFunctions;
    if (functions.count == 0 || functions.count > 64) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSCharacterSet *forbidden = [NSCharacterSet characterSetWithCharactersInString:@"|;"];
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *rows = [NSMutableArray array];
    NSMutableSet<NSString *> *seenIDs = [NSMutableSet set];
    for (id item in functions) {
        if (![item isKindOfClass:NSDictionary.class]) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        NSDictionary *dict = (NSDictionary *)item;
        id idValue = dict[@"id"];
        if (![idValue isKindOfClass:NSString.class] || ![(NSString *)idValue length] ||
            [(NSString *)idValue rangeOfCharacterFromSet:forbidden].location != NSNotFound) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        NSString *identifier = (NSString *)idValue;
        if ([seenIDs containsObject:identifier]) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        [seenIDs addObject:identifier];

        NSString *rawSha1 = @"", *gzipSha1 = @"", *filename = @"", *gameVersion = @"";
        unsigned long long rawSize = 0, gzipSize = 0;
        BOOL hasAsset = NO;
        id assetValue = dict[@"asset"];
        if (!(assetValue == nil || assetValue == NSNull.null)) {
            if (![assetValue isKindOfClass:NSDictionary.class]) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
            NSDictionary *asset = (NSDictionary *)assetValue;
            id rawSha1Value = asset[@"raw_sha1"];
            id gzipSha1Value = asset[@"gzip_sha1"];
            id rawSizeValue = asset[@"raw_size"];
            id gzipSizeValue = asset[@"gzip_size"];
            id filenameValue = asset[@"filename"];
            id gameVersionValue = asset[@"game_version"];
            int64_t rawSizeInt = 0, gzipSizeInt = 0;
            if (![rawSha1Value isKindOfClass:NSString.class] ||
                ![gzipSha1Value isKindOfClass:NSString.class] ||
                ![filenameValue isKindOfClass:NSString.class] ||
                ![gameVersionValue isKindOfClass:NSString.class] ||
                !EXSessionCertificateStrictInt(rawSizeValue, &rawSizeInt) ||
                !EXSessionCertificateStrictInt(gzipSizeValue, &gzipSizeInt) ||
                rawSizeInt < 0 || gzipSizeInt < 0) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
            rawSha1 = (NSString *)rawSha1Value;
            gzipSha1 = (NSString *)gzipSha1Value;
            filename = (NSString *)filenameValue;
            gameVersion = (NSString *)gameVersionValue;
            rawSize = (unsigned long long)rawSizeInt;
            gzipSize = (unsigned long long)gzipSizeInt;
            hasAsset = YES;
            if ([rawSha1 rangeOfCharacterFromSet:forbidden].location != NSNotFound ||
                [gzipSha1 rangeOfCharacterFromSet:forbidden].location != NSNotFound ||
                [filename rangeOfCharacterFromSet:forbidden].location != NSNotFound ||
                [gameVersion rangeOfCharacterFromSet:forbidden].location != NSNotFound) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
        }
        // task-80: raw_sha1/gzip_sha1 are used EXACTLY as sent in the payload
        // (Base64), not converted to hex. Sizes are decimal; asset==null is
        // id + 6 empty fields = "id||||||" (no zero placeholders).
        NSString *rawSizeText = hasAsset ? [NSString stringWithFormat:@"%llu", rawSize] : @"";
        NSString *gzipSizeText = hasAsset ? [NSString stringWithFormat:@"%llu", gzipSize] : @"";
        NSString *line = [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%@|%@",
                          identifier, rawSha1, rawSizeText, gzipSha1, gzipSizeText, filename, gameVersion];
        [rows addObject:@{ @"id": identifier, @"line": line }];
    }
    [rows sortUsingComparator:^NSComparisonResult(NSDictionary<NSString *, NSString *> *a,
                                                   NSDictionary<NSString *, NSString *> *b) {
        const char *left = [a[@"id"] UTF8String];
        const char *right = [b[@"id"] UTF8String];
        int comparison = strcmp(left ?: "", right ?: "");
        if (comparison < 0) return NSOrderedAscending;
        if (comparison > 0) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSString *active = @"-";
    if (rawActiveFunction != nil && rawActiveFunction != NSNull.null) {
        if (![rawActiveFunction isKindOfClass:NSString.class]) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        NSString *candidate = (NSString *)rawActiveFunction;
        if (candidate.length) {
            if (![seenIDs containsObject:candidate]) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
            active = candidate;
        }
    }
    NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithCapacity:rows.count];
    for (NSDictionary<NSString *, NSString *> *row in rows) [lines addObject:row[@"line"]];
    NSString *canonical = [[lines componentsJoinedByString:@";"] stringByAppendingFormat:@"#act=%@", active];
    NSData *data = [canonical dataUsingEncoding:NSUTF8StringEncoding];
    if (!data.length) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    return [[EXCrypto sha256Hex:data] lowercaseString];
}

#pragma mark - Dual-active canonical act (task-89 / build >= 24)

+ (BOOL)_isBuildAtLeast:(NSString *)required build:(nullable NSString *)buildString
{
    if (![buildString isKindOfClass:NSString.class] || !buildString.length) return NO;
    if ([buildString rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location != NSNotFound) return NO;
    long long value = strtoll(buildString.UTF8String, NULL, 10);
    long long threshold = strtoll(required.UTF8String, NULL, 10);
    return value >= threshold;
}

+ (BOOL)isDualActiveRequiredForBuild:(nullable NSString *)buildString
{
    return [self _isBuildAtLeast:EXSessionCertificateDualActiveBuild build:buildString];
}

+ (BOOL)isDualActiveRequired
{
    if (EXSessionCertificateMockBypass()) return NO;
    return [self isDualActiveRequiredForBuild:EXSessionCertificateCurrentBuild()];
}

+ (nullable NSArray<NSString *> *)canonicalActiveFunctionIDsForPayload:(NSDictionary *)payload
                                                                  error:(NSError *_Nullable *_Nullable)error
{
    if (![payload isKindOfClass:NSDictionary.class]) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    id rawFunctions = payload[@"functions"];
    id rawActive = payload[@"active_functions"];
    if (![rawFunctions isKindOfClass:NSArray.class] || ![(NSArray *)rawFunctions count] ||
        [(NSArray *)rawFunctions count] > 64 || ![rawActive isKindOfClass:NSArray.class]) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSMutableDictionary<NSString *, NSNumber *> *sortOrders = [NSMutableDictionary dictionary];
    for (id item in (NSArray *)rawFunctions) {
        if (![item isKindOfClass:NSDictionary.class]) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        id idValue = ((NSDictionary *)item)[@"id"];
        if (![idValue isKindOfClass:NSString.class] || ![(NSString *)idValue length]) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        NSInteger order = 0;
        id rawOrder = ((NSDictionary *)item)[@"sort_order"];
        if ([rawOrder isKindOfClass:NSNumber.class]) {
            order = [(NSNumber *)rawOrder integerValue];
        } else if ([rawOrder isKindOfClass:NSString.class] &&
                   [(NSString *)rawOrder rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location == NSNotFound) {
            order = (NSInteger)strtoll([(NSString *)rawOrder UTF8String], NULL, 10);
        } else if (rawOrder != nil && rawOrder != NSNull.null) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        if (sortOrders[idValue] != nil) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        sortOrders[idValue] = @(order);
    }
    NSMutableArray<NSString *> *ids = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (id item in (NSArray *)rawActive) {
        if (![item isKindOfClass:NSString.class] || ![(NSString *)item length] ||
            [seen containsObject:item] || sortOrders[item] == nil) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        if ([(NSString *)item rangeOfString:@"+"].location != NSNotFound ||
            [(NSString *)item rangeOfString:@"|"].location != NSNotFound ||
            [(NSString *)item rangeOfString:@";"].location != NSNotFound) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        [seen addObject:item];
        [ids addObject:item];
    }
    // Canonical order: sort_order ascending (HS 101..108 first, HOLOGRAMA 109
    // last); deterministic ASCII id tie-breaker.
    [ids sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSInteger oa = sortOrders[a].integerValue;
        NSInteger ob = sortOrders[b].integerValue;
        if (oa != ob) return oa < ob ? NSOrderedAscending : NSOrderedDescending;
        int c = strcmp(a.UTF8String ?: "", b.UTF8String ?: "");
        return c < 0 ? NSOrderedAscending : (c > 0 ? NSOrderedDescending : NSOrderedSame);
    }];
    // task-88: at most 1 HS + the fixed HOLOGRAMA companion.
    NSUInteger holoCount = 0, hsCount = 0;
    for (NSString *identifier in ids) {
        if ([identifier isEqualToString:@"ext_holograma_armas"]) holoCount++;
        else hsCount++;
    }
    if (holoCount > 1 || hsCount > 1 || (holoCount && hsCount && ids.count != 2)) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    return [ids copy];
}

+ (nullable NSString *)canonicalActiveClaimForPayload:(NSDictionary *)payload
                                                error:(NSError *_Nullable *_Nullable)error
{
    NSArray<NSString *> *ids = [self canonicalActiveFunctionIDsForPayload:payload error:error];
    if (!ids) return nil;
    return ids.count ? [ids componentsJoinedByString:@"+"] : @"-";
}

+ (nullable NSString *)fingerprintForPayloadFunctions:(nullable id)rawFunctions
                                       activeFunctions:(nullable id)rawActiveFunctions
                                                error:(NSError *_Nullable *_Nullable)error
{
    if (![rawFunctions isKindOfClass:NSArray.class]) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSArray *functions = (NSArray *)rawFunctions;
    if (functions.count == 0 || functions.count > 64) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSCharacterSet *forbidden = [NSCharacterSet characterSetWithCharactersInString:@"|;"];
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *rows = [NSMutableArray array];
    NSMutableSet<NSString *> *seenIDs = [NSMutableSet set];
    for (id item in functions) {
        if (![item isKindOfClass:NSDictionary.class]) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        NSDictionary *dict = (NSDictionary *)item;
        id idValue = dict[@"id"];
        if (![idValue isKindOfClass:NSString.class] || ![(NSString *)idValue length] ||
            [(NSString *)idValue rangeOfCharacterFromSet:forbidden].location != NSNotFound) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        NSString *identifier = (NSString *)idValue;
        if ([seenIDs containsObject:identifier]) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        [seenIDs addObject:identifier];
        NSString *rawSha1 = @"", *gzipSha1 = @"", *filename = @"", *gameVersion = @"";
        unsigned long long rawSize = 0, gzipSize = 0;
        BOOL hasAsset = NO;
        id assetValue = dict[@"asset"];
        if (!(assetValue == nil || assetValue == NSNull.null)) {
            if (![assetValue isKindOfClass:NSDictionary.class]) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
            NSDictionary *asset = (NSDictionary *)assetValue;
            id rawSha1Value = asset[@"raw_sha1"];
            id gzipSha1Value = asset[@"gzip_sha1"];
            id rawSizeValue = asset[@"raw_size"];
            id gzipSizeValue = asset[@"gzip_size"];
            id filenameValue = asset[@"filename"];
            id gameVersionValue = asset[@"game_version"];
            int64_t rawSizeInt = 0, gzipSizeInt = 0;
            if (![rawSha1Value isKindOfClass:NSString.class] ||
                ![gzipSha1Value isKindOfClass:NSString.class] ||
                ![filenameValue isKindOfClass:NSString.class] ||
                ![gameVersionValue isKindOfClass:NSString.class] ||
                !EXSessionCertificateStrictInt(rawSizeValue, &rawSizeInt) ||
                !EXSessionCertificateStrictInt(gzipSizeValue, &gzipSizeInt) ||
                rawSizeInt < 0 || gzipSizeInt < 0) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
            rawSha1 = (NSString *)rawSha1Value;
            gzipSha1 = (NSString *)gzipSha1Value;
            filename = (NSString *)filenameValue;
            gameVersion = (NSString *)gameVersionValue;
            rawSize = (unsigned long long)rawSizeInt;
            gzipSize = (unsigned long long)gzipSizeInt;
            hasAsset = YES;
            if ([rawSha1 rangeOfCharacterFromSet:forbidden].location != NSNotFound ||
                [gzipSha1 rangeOfCharacterFromSet:forbidden].location != NSNotFound ||
                [filename rangeOfCharacterFromSet:forbidden].location != NSNotFound ||
                [gameVersion rangeOfCharacterFromSet:forbidden].location != NSNotFound) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
        }
        NSString *rawSizeText = hasAsset ? [NSString stringWithFormat:@"%llu", rawSize] : @"";
        NSString *gzipSizeText = hasAsset ? [NSString stringWithFormat:@"%llu", gzipSize] : @"";
        NSString *line = [NSString stringWithFormat:@"%@|%@|%@|%@|%@|%@|%@",
                          identifier, rawSha1, rawSizeText, gzipSha1, gzipSizeText, filename, gameVersion];
        [rows addObject:@{ @"id": identifier, @"line": line }];
    }
    [rows sortUsingComparator:^NSComparisonResult(NSDictionary<NSString *, NSString *> *a,
                                                   NSDictionary<NSString *, NSString *> *b) {
        const char *left = [a[@"id"] UTF8String];
        const char *right = [b[@"id"] UTF8String];
        int comparison = strcmp(left ?: "", right ?: "");
        if (comparison < 0) return NSOrderedAscending;
        if (comparison > 0) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    NSDictionary *payloadShape = @{ @"functions": functions,
                                    @"active_functions": rawActiveFunctions ?: [NSNull null] };
    NSError *canonicalError = nil;
    NSString *active = [self canonicalActiveClaimForPayload:payloadShape error:&canonicalError];
    if (!active.length) {
        if (error) *error = canonicalError ?: EXSessionCertificateSessionError();
        return nil;
    }
    NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithCapacity:rows.count];
    for (NSDictionary<NSString *, NSString *> *row in rows) [lines addObject:row[@"line"]];
    NSString *canonical = [[lines componentsJoinedByString:@";"] stringByAppendingFormat:@"#act=%@", active];
    NSData *data = [canonical dataUsingEncoding:NSUTF8StringEncoding];
    if (!data.length) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    return [[EXCrypto sha256Hex:data] lowercaseString];
}

#pragma mark - Public verification

+ (BOOL)isEnforcementRequiredForBuild:(nullable NSString *)buildString
{
    if (![buildString isKindOfClass:NSString.class] || !buildString.length) return NO;
    if ([buildString rangeOfCharacterFromSet:[[NSCharacterSet decimalDigitCharacterSet] invertedSet]].location != NSNotFound) {
        return NO;
    }
    long long value = strtoll(buildString.UTF8String, NULL, 10);
    long long required = strtoll(EXSessionCertificateRequiredBuild.UTF8String, NULL, 10);
    return value >= required;
}

+ (BOOL)isEnforcementRequired
{
    if (EXSessionCertificateMockBypass()) return NO;
    return [self isEnforcementRequiredForBuild:EXSessionCertificateCurrentBuild()];
}

+ (nullable NSDictionary<NSString *, id> *)verifySessionCertificateInPayload:(NSDictionary *)payload
                                                                         token:(nullable NSString *)token
                                                                         error:(NSError *_Nullable *_Nullable)error
{
    EXSessionCertificateResetGate();
    if (EXSessionCertificateMockBypass()) {
        g_exSessionCertificateGateOpen = 1;
        return nil;
    }
    if (![payload isKindOfClass:NSDictionary.class]) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSString *build = EXSessionCertificateCurrentBuild();
    int64_t currentBuild = 0;
    if (!EXSessionCertificateStrictInt(@([build longLongValue]), &currentBuild)) currentBuild = 0;
    BOOL required = [self isEnforcementRequiredForBuild:build];
    id certValue = payload[@"session_cert"];
    if (certValue == nil || certValue == NSNull.null) {
        if (required) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        EXSessionCertificateMarkLegacySession();
        return nil;
    }
    if (![certValue isKindOfClass:NSDictionary.class]) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSDictionary *cert = (NSDictionary *)certValue;
    id claimsValue = cert[@"claims"];
    id sigValue = cert[@"sig"];
    if (![claimsValue isKindOfClass:NSString.class] || ![(NSString *)claimsValue length] ||
        ![sigValue isKindOfClass:NSString.class] || ![(NSString *)sigValue length]) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSString *claims = (NSString *)claimsValue;
    NSString *sig = (NSString *)sigValue;
    if (!EXSessionCertificateVerifySignature(claims, sig)) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSDictionary<NSString *, NSString *> *values = nil;
    NSArray<NSString *> *keys = @[@"v", @"sid", @"kid", @"did", @"ths", @"fn", @"act", @"iat", @"exp", @"bld"];
    if (!EXSessionCertificateParseClaims(claims, keys, &values, error)) return nil;
    if (![values[@"v"] isEqualToString:@"1"]) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    if (!EXSessionCertificateConstantTimeEqual(values[@"kid"], EXSessionCertificateExpectedKid)) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSString *expectedToken = [token isKindOfClass:NSString.class] ? token : @"";
    NSString *tokenHash = EXSessionCertificateTokenHash(expectedToken);
    if (!tokenHash || !EXSessionCertificateConstantTimeEqual(values[@"ths"], tokenHash)) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSString *expectedSID = [EXAPIClient sharedClient].sessionID ?: @"";
    if (!expectedSID.length || !EXSessionCertificateConstantTimeEqual(values[@"sid"], expectedSID)) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSString *expectedDevice = [EXDeviceInfo currentDevice].deviceId ?: @"";
    if (!expectedDevice.length || !EXSessionCertificateConstantTimeEqual(values[@"did"], expectedDevice)) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    int64_t bld = 0, iat = 0, exp = 0;
    if (!EXSessionCertificateStrictDecimalString(values[@"bld"], &bld) ||
        !EXSessionCertificateStrictDecimalString(values[@"iat"], &iat) ||
        !EXSessionCertificateStrictDecimalString(values[@"exp"], &exp)) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    int64_t now = (int64_t)[NSDate.date timeIntervalSince1970];
    if (bld != currentBuild || iat > now + 120 || exp <= now ||
        exp <= iat || (exp - iat) > 7200) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    NSError *fingerprintError = nil;
    BOOL dualActive = [self isDualActiveRequiredForBuild:build];
    NSString *computedFn = nil;
    NSString *activeClaim = nil;
    if (dualActive) {
        // task-88/task-89: build >= 24 signs the whole active set. `act` is
        // the canonical `+` join (HS first, HOLOGRAMA last) or `-`; `fn` is
        // computed with that same canonical act. The legacy fields must agree
        // with the signed set so a patched payload cannot desync the UI.
        NSArray<NSString *> *activeIDs = [self canonicalActiveFunctionIDsForPayload:payload error:&fingerprintError];
        if (!activeIDs) {
            if (error) *error = fingerprintError ?: EXSessionCertificateSessionError();
            return nil;
        }
        activeClaim = activeIDs.count ? [activeIDs componentsJoinedByString:@"+"] : @"-";
        computedFn = [self fingerprintForPayloadFunctions:payload[@"functions"]
                                           activeFunctions:payload[@"active_functions"]
                                                    error:&fingerprintError];
        if (!computedFn.length || !EXSessionCertificateConstantTimeEqual(values[@"fn"], computedFn)) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        NSString *hsID = nil, *holoID = nil;
        for (NSString *identifier in activeIDs) {
            if ([identifier isEqualToString:@"ext_holograma_armas"]) holoID = identifier;
            else if (!hsID.length) hsID = identifier;
        }
        id rawLegacy = payload[@"active_function"];
        BOOL legacyOK = hsID.length
            ? ([rawLegacy isKindOfClass:NSString.class] && [(NSString *)rawLegacy isEqualToString:hsID])
            : (rawLegacy == nil || rawLegacy == NSNull.null ||
               ([rawLegacy isKindOfClass:NSString.class] && ![(NSString *)rawLegacy length]));
        id rawHolo = payload[@"active_hologram"];
        BOOL holoOK = holoID.length
            ? ([rawHolo isKindOfClass:NSString.class] && [(NSString *)rawHolo isEqualToString:holoID])
            : (rawHolo == nil || rawHolo == NSNull.null ||
               ([rawHolo isKindOfClass:NSString.class] && ![(NSString *)rawHolo length]));
        if (!legacyOK || !holoOK) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        NSSet<NSString *> *activeSet = [NSSet setWithArray:activeIDs];
        for (id item in (NSArray *)payload[@"functions"]) {
            if (![item isKindOfClass:NSDictionary.class]) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
            NSDictionary *dict = (NSDictionary *)item;
            id itemID = dict[@"id"];
            if (![itemID isKindOfClass:NSString.class]) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
            BOOL flagged = [dict[@"active"] isKindOfClass:NSNumber.class] ? [dict[@"active"] boolValue] : NO;
            if (flagged != [activeSet containsObject:itemID]) {
                if (error) *error = EXSessionCertificateSessionError();
                return nil;
            }
        }
    } else {
        computedFn = [self fingerprintForPayloadFunctions:payload[@"functions"]
                                           activeFunction:payload[@"active_function"]
                                                    error:&fingerprintError];
        if (!computedFn.length || !EXSessionCertificateConstantTimeEqual(values[@"fn"], computedFn)) {
            if (error) *error = EXSessionCertificateSessionError();
            return nil;
        }
        // Legacy (build 22/23): active_function is the HS slot only.
        id rawActive = payload[@"active_function"];
        activeClaim = (rawActive == nil || rawActive == NSNull.null) ? @"-" :
            ([rawActive isKindOfClass:NSString.class] && [(NSString *)rawActive length] ? (NSString *)rawActive : @"-");
    }
    if (!EXSessionCertificateConstantTimeEqual(values[@"act"], activeClaim)) {
        if (error) *error = EXSessionCertificateSessionError();
        return nil;
    }
    g_exSessionCertificateGateOpen = 1;
    g_exSessionCertificateLegacyAllowed = 0;
    return @{ @"claims": claims, @"sig": sig };
}

+ (nullable NSDictionary<NSString *, id> *)verifyActivationTicket:(nullable id)ticket
                                                      functionID:(NSString *)functionID
                                                  assetRawSha1Hex:(NSString *)assetRawSha1Hex
                                                       assetRawSize:(unsigned long long)assetRawSize
                                                              token:(nullable NSString *)token
                                                              error:(NSError *_Nullable *_Nullable)error
{
    if (EXSessionCertificateMockBypass()) return nil;
    BOOL required = [self isEnforcementRequired];
    if (ticket == nil || ticket == NSNull.null) {
        if (required) {
            if (error) *error = EXSessionCertificateTicketError();
            return nil;
        }
        return nil;
    }
    if (![ticket isKindOfClass:NSDictionary.class] ||
        ![functionID isKindOfClass:NSString.class] || !functionID.length ||
        ![assetRawSha1Hex isKindOfClass:NSString.class] || !assetRawSha1Hex.length) {
        if (error) *error = EXSessionCertificateTicketError();
        return nil;
    }
    NSDictionary *ticketDict = (NSDictionary *)ticket;
    id claimsValue = ticketDict[@"claims"];
    id sigValue = ticketDict[@"sig"];
    if (![claimsValue isKindOfClass:NSString.class] || ![(NSString *)claimsValue length] ||
        ![sigValue isKindOfClass:NSString.class] || ![(NSString *)sigValue length]) {
        if (error) *error = EXSessionCertificateTicketError();
        return nil;
    }
    NSString *claims = (NSString *)claimsValue;
    NSString *sig = (NSString *)sigValue;
    if (!EXSessionCertificateVerifySignature(claims, sig)) {
        if (error) *error = EXSessionCertificateTicketError();
        return nil;
    }
    NSDictionary<NSString *, NSString *> *values = nil;
    NSArray<NSString *> *keys = @[@"v", @"jti", @"sid", @"kid", @"did", @"ths", @"fid",
                                   @"ash", @"asz", @"iat", @"exp", @"bld"];
    if (!EXSessionCertificateParseClaims(claims, keys, &values, error)) return nil;
    if (![values[@"v"] isEqualToString:@"1"] ||
        !EXSessionCertificateIsHexLower(values[@"jti"], 32) ||
        !EXSessionCertificateConstantTimeEqual(values[@"kid"], EXSessionCertificateExpectedKid) ||
        !EXSessionCertificateConstantTimeEqual(values[@"fid"], functionID) ||
        !EXSessionCertificateConstantTimeEqual(values[@"ash"], assetRawSha1Hex.lowercaseString)) {
        if (error) *error = EXSessionCertificateTicketError();
        return nil;
    }
    NSString *expectedToken = [token isKindOfClass:NSString.class] ? token : @"";
    NSString *tokenHash = EXSessionCertificateTokenHash(expectedToken);
    NSString *expectedSID = [EXAPIClient sharedClient].sessionID ?: @"";
    NSString *expectedDevice = [EXDeviceInfo currentDevice].deviceId ?: @"";
    if (!tokenHash || !expectedSID.length || !expectedDevice.length ||
        !EXSessionCertificateConstantTimeEqual(values[@"ths"], tokenHash) ||
        !EXSessionCertificateConstantTimeEqual(values[@"sid"], expectedSID) ||
        !EXSessionCertificateConstantTimeEqual(values[@"did"], expectedDevice)) {
        if (error) *error = EXSessionCertificateTicketError();
        return nil;
    }
    int64_t asz = 0, iat = 0, exp = 0, bld = 0;
    int64_t currentBuild = [EXSessionCertificateCurrentBuild() longLongValue];
    if (!EXSessionCertificateStrictDecimalString(values[@"asz"], &asz) ||
        !EXSessionCertificateStrictDecimalString(values[@"iat"], &iat) ||
        !EXSessionCertificateStrictDecimalString(values[@"exp"], &exp) ||
        !EXSessionCertificateStrictDecimalString(values[@"bld"], &bld) ||
        asz <= 0 || (unsigned long long)asz != assetRawSize ||
        bld != currentBuild) {
        if (error) *error = EXSessionCertificateTicketError();
        return nil;
    }
    int64_t now = (int64_t)[NSDate.date timeIntervalSince1970];
    if (iat > now + 120 || exp <= now || exp <= iat || (exp - iat) > 600) {
        if (error) *error = EXSessionCertificateTicketError();
        return nil;
    }
    return @{ @"claims": claims, @"sig": sig };
}

@end
