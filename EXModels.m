//
//  EXModels.m
//  EXTERNAL IOS
//
//  GPL-3.0-or-later. Fork of WQ Files 0.9.75.
//

#import "EXModels.h"
#import <CommonCrypto/CommonDigest.h>
#import <time.h>
#include <math.h>
#include <stdlib.h>

NSErrorDomain const EXErrorDomain = @"com.proxyremote.externalios.error";
NSString *const EXErrorUserInfoTargetUnchangedKey = @"EXTargetUnchanged";
NSString *const EXErrorUserInfoRollbackFailedKey = @"EXRollbackFailed";

NSError *EXMakeError(EXErrorCode code, NSString *message)
{
    return EXMakeErrorWithCause(code, message, nil);
}

NSError *EXMakeErrorWithCause(EXErrorCode code, NSString *message, NSError *_Nullable cause)
{
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[NSLocalizedDescriptionKey] = message.length ? message : @"Ocorreu um erro inesperado. Tente novamente.";
    if (cause) info[NSUnderlyingErrorKey] = cause;
    return [NSError errorWithDomain:EXErrorDomain code:code userInfo:info];
}

BOOL EXErrorIsUnauthorized(NSError *_Nullable error)
{
    return error && [error.domain isEqualToString:EXErrorDomain] &&
           (error.code == EXErrorCodeUnauthorized || error.code == EXErrorCodeNotAuthenticated ||
            error.code == EXErrorCodeSessionCertificate);
}

BOOL EXErrorIsCredentialFatal(NSError *_Nullable error)
{
    if (!error || ![error.domain isEqualToString:EXErrorDomain]) return NO;
    switch (error.code) {
        case EXErrorCodeUnauthorized:
        case EXErrorCodeNotAuthenticated:
        case EXErrorCodeInvalidCredentials:
        case EXErrorCodeDeviceMismatch:
            return YES;
        default:
            return NO;
    }
}

#pragma mark - SHA-1 / digest helpers

static NSString *EXHexFromBytes(const unsigned char *bytes, size_t length)
{
    static const char hex[] = "0123456789abcdef";
    NSMutableString *out = [NSMutableString stringWithCapacity:length * 2];
    for (size_t i = 0; i < length; i++) {
        [out appendFormat:@"%c%c", hex[bytes[i] >> 4], hex[bytes[i] & 0x0F]];
    }
    return out;
}

static BOOL EXIsHexString(NSString *text)
{
    if (text.length == 0) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"];
    return [text rangeOfCharacterFromSet:[allowed invertedSet]].location == NSNotFound;
}

NSString *EXSHA1HexString(NSData *data)
{
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    return EXHexFromBytes(digest, CC_SHA1_DIGEST_LENGTH);
}

NSString *EXSHA1Base64String(NSData *data)
{
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(data.bytes, (CC_LONG)data.length, digest);
    NSData *raw = [NSData dataWithBytes:digest length:CC_SHA1_DIGEST_LENGTH];
    return [raw base64EncodedStringWithOptions:0];
}

NSString *_Nullable EXNormalizeDigestToHex(NSString *_Nullable digest)
{
    if (![digest isKindOfClass:NSString.class]) return nil;
    NSString *text = [(NSString *)digest stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return nil;
    if (text.length == 40 && EXIsHexString(text)) return text.lowercaseString;
    // Base64 of 20 bytes (28 chars, '=' padded). Accept URL-safe variants too.
    NSString *b64 = [[text stringByReplacingOccurrencesOfString:@"-" withString:@"+"]
                     stringByReplacingOccurrencesOfString:@"_" withString:@"/"];
    NSData *raw = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
    if (raw.length == CC_SHA1_DIGEST_LENGTH) {
        return EXHexFromBytes(raw.bytes, CC_SHA1_DIGEST_LENGTH);
    }
    return nil;
}

BOOL EXDigestsEqual(NSString *_Nullable a, NSString *_Nullable b)
{
    NSString *na = EXNormalizeDigestToHex(a);
    NSString *nb = EXNormalizeDigestToHex(b);
    return na != nil && nb != nil && [na isEqualToString:nb];
}

BOOL EXDataMatchesDigest(NSData *data, NSString *_Nullable digest)
{
    NSString *want = EXNormalizeDigestToHex(digest);
    if (!want) return NO;
    return [want isEqualToString:EXSHA1HexString(data)];
}

#pragma mark - JSON coercion helpers

static id _Nullable EXJSONValue(id _Nullable value)
{
    if (value == NSNull.null) return nil;
    return value;
}

static BOOL EXBoolFromValue(id _Nullable value)
{
    value = EXJSONValue(value);
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value boolValue];
    if ([value isKindOfClass:NSString.class]) {
        NSString *s = [(NSString *)value lowercaseString];
        return [s isEqualToString:@"1"] || [s isEqualToString:@"true"] || [s isEqualToString:@"yes"] ||
               [s isEqualToString:@"sim"] || [s isEqualToString:@"active"];
    }
    return NO;
}

static NSInteger EXIntegerFromValue(id _Nullable value)
{
    value = EXJSONValue(value);
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value integerValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value integerValue];
    return 0;
}

static unsigned long long EXUnsignedLongLongFromValue(id _Nullable value)
{
    value = EXJSONValue(value);
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value unsignedLongLongValue];
    if ([value isKindOfClass:NSString.class]) return strtoull([(NSString *)value UTF8String], NULL, 10);
    return 0;
}

static NSString *EXStringFromValue(id _Nullable value, NSString *fallback)
{
    value = EXJSONValue(value);
    if ([value isKindOfClass:NSString.class]) return (NSString *)value;
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value stringValue];
    return fallback;
}

static NSDate *_Nullable EXDateFromJSONValue(id _Nullable value)
{
    value = EXJSONValue(value);
    if ([value isKindOfClass:NSNumber.class]) {
        double seconds = [(NSNumber *)value doubleValue];
        if (seconds > 1e12) seconds /= 1000.0; // tolerate milliseconds
        if (seconds <= 0) return nil;
        return [NSDate dateWithTimeIntervalSince1970:seconds];
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *s = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!s.length) return nil;
        NSCharacterSet *numeric = [NSCharacterSet characterSetWithCharactersInString:@"0123456789."];
        if ([s rangeOfCharacterFromSet:[numeric invertedSet]].location == NSNotFound) {
            double seconds = s.doubleValue;
            if (seconds <= 0) return nil;
            if (seconds > 1e12) seconds /= 1000.0;
            return [NSDate dateWithTimeIntervalSince1970:seconds];
        }
        static NSISO8601DateFormatter *fractional;
        static NSISO8601DateFormatter *plain;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            fractional = [NSISO8601DateFormatter new];
            fractional.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
            plain = [NSISO8601DateFormatter new];
            plain.formatOptions = NSISO8601DateFormatWithInternetDateTime;
        });
        NSDate *d = [fractional dateFromString:s] ?: [plain dateFromString:s];
        if (d) return d;
    }
    return nil;
}

static NSDateFormatter *EXDateDisplayFormatter(void)
{
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"pt_BR"];
        formatter.dateStyle = NSDateFormatterShortStyle;
        formatter.timeStyle = NSDateFormatterShortStyle;
    });
    return formatter;
}

#pragma mark - EXKeyInfo

@interface EXKeyInfo ()
@property (nonatomic, copy, readwrite) NSString *key;
@property (nonatomic, copy, readwrite) NSString *status;
@property (nonatomic, readwrite) NSInteger days;
@property (nonatomic, copy, readwrite) NSString *product;
@property (nonatomic, strong, readwrite, nullable) NSDate *activatedAt;
@property (nonatomic, strong, readwrite, nullable) NSDate *expiresAt;
@property (nonatomic, readwrite) NSTimeInterval remainingSeconds;
@end

@implementation EXKeyInfo

+ (nullable instancetype)keyInfoWithDictionary:(NSDictionary *)dictionary
{
    if (![dictionary isKindOfClass:NSDictionary.class]) return nil;
    NSString *key = EXStringFromValue(dictionary[@"key"], @"");
    if (!key.length) return nil;
    EXKeyInfo *info = [EXKeyInfo new];
    info.key = key;
    info.status = EXStringFromValue(dictionary[@"status"], @"unknown").lowercaseString;
    id daysValue = EXJSONValue(dictionary[@"days"]);
    if (daysValue == nil) daysValue = EXJSONValue(dictionary[@"days_left"]);
    info.days = EXIntegerFromValue(daysValue);
    NSString *product = EXStringFromValue(dictionary[@"product"], @"");
    info.product = product.length ? product.lowercaseString : @"external_ios";
    info.activatedAt = EXDateFromJSONValue(dictionary[@"activated_at"]);
    info.expiresAt = EXDateFromJSONValue(dictionary[@"expires_at"]);
    id remaining = EXJSONValue(dictionary[@"remaining_seconds"]);
    if ([remaining isKindOfClass:NSNumber.class] || [remaining isKindOfClass:NSString.class]) {
        double value = [remaining doubleValue];
        info.remainingSeconds = value > 0.0 ? value : 0.0;
    } else if (info.expiresAt) {
        double value = [info.expiresAt timeIntervalSinceNow];
        info.remainingSeconds = value > 0.0 ? value : 0.0;
    } else {
        info.remainingSeconds = 0.0;
    }
    if (info.status.length && ![info.status isEqualToString:@"active"]) {
        info.remainingSeconds = 0.0;
    }
    return info;
}

- (BOOL)isActive { return [self.status isEqualToString:@"active"]; }
- (BOOL)isPending { return [self.status isEqualToString:@"pending"]; }
- (BOOL)isExpiredOrRevoked
{
    return [self.status isEqualToString:@"expired"] || [self.status isEqualToString:@"revoked"];
}

- (NSString *)statusText
{
    if ([self.status isEqualToString:@"active"]) return @"Ativa";
    if ([self.status isEqualToString:@"pending"]) return @"Pendente";
    if ([self.status isEqualToString:@"expired"]) return @"Expirada";
    if ([self.status isEqualToString:@"revoked"]) return @"Revogada";
    return self.status.length ? self.status : @"Desconhecido";
}

- (NSString *)maskedKey
{
    NSArray<NSString *> *parts = [self.key componentsSeparatedByString:@"-"];
    if (parts.count >= 2) {
        NSMutableArray<NSString *> *out = [NSMutableArray array];
        [out addObject:parts[0]];
        for (NSUInteger i = 1; i + 1 < parts.count; i++) [out addObject:@"••••"];
        [out addObject:parts[parts.count - 1]];
        return [out componentsJoinedByString:@"-"];
    }
    if (self.key.length > 6) {
        return [NSString stringWithFormat:@"%@••••%@", [self.key substringToIndex:2],
                [self.key substringFromIndex:self.key.length - 2]];
    }
    return self.key.length ? @"••••" : @"—";
}

- (NSInteger)remainingDays
{
    if (!self.isActive || self.remainingSeconds <= 0) return 0;
    return (NSInteger)ceil(self.remainingSeconds / 86400.0);
}

- (NSString *)remainingText
{
    if (!self.isActive) return self.statusText;
    if (self.remainingSeconds <= 0) return @"Expirada";
    NSInteger daysLeft = self.remainingDays;
    if (daysLeft <= 0) return @"Menos de 1 dia restante";
    if (daysLeft == 1) return @"1 dia restante";
    return [NSString stringWithFormat:@"%ld dias restantes", (long)daysLeft];
}

- (NSString *)expiresAtText
{
    if (!self.expiresAt) return @"—";
    return [EXDateDisplayFormatter() stringFromDate:self.expiresAt];
}

@end

#pragma mark - EXAssetInfo

NSString *const EXHologramFunctionIdentifier = @"ext_holograma_armas";

BOOL EXFunctionIdentifierIsHologram(NSString *identifier)
{
    if (![identifier isKindOfClass:NSString.class] || !identifier.length) return NO;
    return [identifier rangeOfString:@"holograma" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

@interface EXAssetInfo ()
@property (nonatomic, copy, readwrite) NSString *identifier;
@property (nonatomic, copy, readwrite) NSString *filename;
@property (nonatomic, copy, readwrite) NSString *gameVersion;
@property (nonatomic, copy, readwrite) NSString *rawSha1;
@property (nonatomic, readwrite) unsigned long long rawSize;
@property (nonatomic, copy, readwrite) NSString *gzipSha1;
@property (nonatomic, readwrite) unsigned long long gzipSize;
@property (nonatomic, copy, readwrite) NSString *gzipWire;
@property (nonatomic, copy, readwrite) NSString *target;
@property (nonatomic, strong, readwrite, nullable) NSDate *uploadedAt;
@end

@implementation EXAssetInfo

+ (nullable instancetype)assetInfoWithDictionary:(NSDictionary *)dictionary
{
    if (![dictionary isKindOfClass:NSDictionary.class]) return nil;
    EXAssetInfo *info = [EXAssetInfo new];
    info.identifier = EXStringFromValue(dictionary[@"id"], @"");
    info.filename = EXStringFromValue(dictionary[@"filename"], @"");
    info.gameVersion = EXStringFromValue(dictionary[@"game_version"], @"");
    info.rawSha1 = EXStringFromValue(dictionary[@"raw_sha1"], @"");
    info.rawSize = EXUnsignedLongLongFromValue(dictionary[@"raw_size"]);
    info.gzipSha1 = EXStringFromValue(dictionary[@"gzip_sha1"], @"");
    info.gzipSize = EXUnsignedLongLongFromValue(dictionary[@"gzip_size"]);
    id wire = EXJSONValue(dictionary[@"gzip_wire"]);
    if ([wire isKindOfClass:NSString.class]) info.gzipWire = wire;
    else if ([wire isKindOfClass:NSNumber.class]) info.gzipWire = [(NSNumber *)wire stringValue];
    else info.gzipWire = @"";
    info.target = EXStringFromValue(dictionary[@"target"], @"avatar/assetindexer");
    info.uploadedAt = EXDateFromJSONValue(dictionary[@"uploaded_at"]);
    return info;
}

- (NSString *)sha1ForFormat:(NSString *)format
{
    return [format isEqualToString:@"gzip"] ? self.gzipSha1 : self.rawSha1;
}

- (unsigned long long)sizeForFormat:(NSString *)format
{
    return [format isEqualToString:@"gzip"] ? self.gzipSize : self.rawSize;
}

@end

#pragma mark - EXFunctionInfo

@interface EXFunctionInfo ()
@property (nonatomic, copy, readwrite) NSString *identifier;
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, copy, readwrite) NSString *summary;
@property (nonatomic, copy, readwrite) NSString *icon;
@property (nonatomic, readwrite) NSInteger sortOrder;
@property (nonatomic, copy, readwrite) NSString *state;
@property (nonatomic, readwrite, getter=isAvailable) BOOL available;
@property (nonatomic, readwrite, getter=isActive) BOOL active;
@property (nonatomic, strong, readwrite, nullable) EXAssetInfo *asset;
@end

@implementation EXFunctionInfo

+ (nullable instancetype)functionInfoWithDictionary:(NSDictionary *)dictionary
{
    if (![dictionary isKindOfClass:NSDictionary.class]) return nil;
    NSString *identifier = EXStringFromValue(dictionary[@"id"] ?: dictionary[@"identifier"], @"");
    if (!identifier.length) return nil;
    EXFunctionInfo *info = [EXFunctionInfo new];
    info.identifier = identifier;
    info.name = EXStringFromValue(dictionary[@"name"], identifier);
    info.summary = EXStringFromValue(dictionary[@"description"] ?: dictionary[@"summary"], @"");
    info.icon = EXStringFromValue(dictionary[@"icon"], @"");
    info.sortOrder = EXIntegerFromValue(dictionary[@"sort_order"]);
    info.state = EXStringFromValue(dictionary[@"state"], @"maintenance").lowercaseString;
    if ([dictionary[@"asset"] isKindOfClass:NSDictionary.class]) {
        info.asset = [EXAssetInfo assetInfoWithDictionary:dictionary[@"asset"]];
    }
    if (dictionary[@"available"] != nil) {
        info.available = EXBoolFromValue(dictionary[@"available"]);
    } else {
        info.available = [info.state isEqualToString:@"active"] && info.asset != nil;
    }
    // An asset is required for every EXTERNAL function; never present one as
    // available without it.
    if (info.asset == nil) info.available = NO;
    info.active = EXBoolFromValue(dictionary[@"active"]);
    return info;
}

- (instancetype)functionWithActive:(BOOL)active
{
    EXFunctionInfo *copy = [EXFunctionInfo new];
    copy.identifier = self.identifier;
    copy.name = self.name;
    copy.summary = self.summary;
    copy.icon = self.icon;
    copy.sortOrder = self.sortOrder;
    copy.state = self.state;
    copy.available = self.available;
    copy.active = active;
    copy.asset = self.asset;
    return copy;
}

- (BOOL)isMaintenance { return [self.state isEqualToString:@"maintenance"]; }

- (NSString *)stateText
{
    if (self.available) return @"Disponível";
    // Seed state is maintenance + no asset: "sem asset" must win so the 8 cards
    // initially say "Aguardando publicação" (contract). Maintenance with an
    // asset published shows "Em manutenção".
    if (self.asset == nil) return @"Aguardando publicação";
    if (self.isMaintenance) return @"Em manutenção";
    return @"Indisponível";
}

- (NSString *)blockedReasonText
{
    return self.available ? nil : self.stateText;
}

@end

#pragma mark - EXAppConfig

@interface EXAppConfig ()
@property (nonatomic, copy, readwrite) NSString *gameBundleID;
@property (nonatomic, copy, readwrite) NSString *target;
@property (nonatomic, copy, readwrite) NSString *supportedIOSMin;
@property (nonatomic, copy, readwrite) NSString *serverBaseURL;
@end

@implementation EXAppConfig

+ (instancetype)defaultConfig
{
    return [self configWithDictionary:nil];
}

+ (instancetype)configWithDictionary:(nullable NSDictionary *)dictionary
{
    EXAppConfig *config = [EXAppConfig new];
    NSDictionary *d = [dictionary isKindOfClass:NSDictionary.class] ? dictionary : @{};
    NSString *bundle = EXStringFromValue(d[@"game_bundle"], @"");
    config.gameBundleID = bundle.length ? bundle : @"com.dts.freefireth";
    NSString *target = EXStringFromValue(d[@"target"], @"");
    config.target = target.length ? target : @"avatar/assetindexer";
    NSString *minimum = EXStringFromValue(d[@"supported_ios_min"], @"");
    config.supportedIOSMin = minimum.length ? minimum : @"15.0";
    // The API origin is fixed in the app; never follow a URL supplied by the server.
    config.serverBaseURL = @"https://proxyios.online";
    return config;
}

@end
