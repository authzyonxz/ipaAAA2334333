//
//  EXMHA.m
//  EXTERNAL IOS
//
//  MHA-C2 bridge for the bad_query route (iOS 26.0–26.6.1), ported from
//  3105 / 3105-recente `exploit/mcm_bridge.{h,m}` + ContainerStore MHA-C2
//  helpers. GPL-3.0. See exploit/PROVENANCE.md and THIRD_PARTY_NOTICES.md.
//

#import "EXMHA.h"
#import "WQAccess.h"
#import <TargetConditionals.h>

#if TARGET_OS_SIMULATOR
#define EXMHA_SIMULATOR 1
#elif defined(EXTERNAL_SIMULATOR) && EXTERNAL_SIMULATOR
#define EXMHA_SIMULATOR 1
#else
#define EXMHA_SIMULATOR 0
#endif

#if !EXMHA_SIMULATOR
#import "exploit/mcm_bridge.h"
#endif

#define EXMHALOG(fmt, ...) wq_log(@"[EXMHA] " fmt, ##__VA_ARGS__)

static NSString *const EXMHAGameBundleID = @"com.dts.freefireth";
static NSString *const EXMHABundleID = @"com.apple.mobile.MobileHouseArrest";
static NSString *const EXMHAApplicationPathPrefix = @"/private/var/mobile/Containers/Data/Application/";

static NSLock *EXMHALock(void)
{
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    return lock;
}

static NSString *sMHAResolvedPath;
static NSString *sMHADiagnostic = @"";

@implementation EXMHA

+ (BOOL)isSupported
{
#if EXMHA_SIMULATOR
    return NO;
#else
    NSString *bundle = NSBundle.mainBundle.bundleIdentifier ?: @"";
    if (![bundle isEqualToString:EXMHABundleID]) return NO;
    return MCMBridgeAvailable() ? YES : NO;
#endif
}

+ (BOOL)isActive
{
    NSLock *lock = EXMHALock();
    [lock lock];
    BOOL active = sMHAResolvedPath.length > 0;
    [lock unlock];
    return active;
}

+ (NSString *)lastDiagnostic
{
    NSLock *lock = EXMHALock();
    [lock lock];
    NSString *diagnostic = sMHADiagnostic;
    [lock unlock];
    return diagnostic.length ? diagnostic : @"MHA-C2 ainda não executado.";
}

+ (BOOL)isApplicationContainerPath:(nullable NSString *)path
{
    if (![path isKindOfClass:NSString.class] || path.length == 0) return NO;
    NSString *canonical = path;
    if ([canonical hasPrefix:@"/var/"]) canonical = [@"/private" stringByAppendingString:canonical];
    if (![canonical hasPrefix:EXMHAApplicationPathPrefix]) return NO;
    NSString *tail = [canonical substringFromIndex:EXMHAApplicationPathPrefix.length];
    if (tail.length < 8) return NO;
    return [tail rangeOfString:@"/"].location == NSNotFound;
}

+ (nullable NSString *)resolveGameContainerPath
{
#if EXMHA_SIMULATOR
    return nil;
#else
    NSLock *lock = EXMHALock();
    [lock lock];
    NSString *cached = sMHAResolvedPath;
    [lock unlock];
    if (cached.length) return cached;

    if (![self isSupported]) {
        NSString *bundle = NSBundle.mainBundle.bundleIdentifier ?: @"?";
        NSString *diagnostic = [NSString stringWithFormat:
            @"MHA-C2 indisponível: bundle instalado é “%@” (precisa ser %@) ou mcm_bridge sem símbolos; usando bad_query/POSIX.",
            bundle, EXMHABundleID];
        [lock lock]; sMHADiagnostic = diagnostic; [lock unlock];
        EXMHALOG(@"%@", diagnostic);
        return nil;
    }

    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    NSString *error = nil;
    NSString *path = MCMActivateContainerPath(2, EXMHAGameBundleID, NO, &error);
    NSString *directDetail = error.length ? error : @"";

    // MHA-C2 candidate scan (3105 ContainerStore installedAppsFromMHACandidates):
    // enumerate class-2 identifiers, pick the Free Fire candidate(s), activate.
    if (!(path.length && [self isApplicationContainerPath:path])) {
        NSString *enumError = nil;
        NSArray<NSString *> *identifiers = MCMEnumerateIdentifiersForClass(2, 1024, &enumError) ?: @[];
        NSUInteger candidates = 0;
        for (NSString *identifier in identifiers) {
            if (![identifier isKindOfClass:NSString.class]) continue;
            if ([identifier caseInsensitiveCompare:EXMHAGameBundleID] != NSOrderedSame &&
                [identifier rangeOfString:@"freefire" options:NSCaseInsensitiveSearch].location == NSNotFound) {
                continue;
            }
            candidates++;
            NSString *candidateError = nil;
            NSString *candidatePath = MCMActivateContainerPath(2, identifier, NO, &candidateError);
            if (candidatePath.length && [self isApplicationContainerPath:candidatePath]) {
                path = candidatePath;
                directDetail = [NSString stringWithFormat:@"candidato %@ (enum=%lu)", identifier, (unsigned long)identifiers.count];
                break;
            }
            if (!directDetail.length) directDetail = candidateError ?: @"candidato sem caminho";
        }
        // task-45 (3106 3.2.8 path-only fallback): the MCM lease can be refused
        // on newer builds while the container path is still available via
        // MCMContainerPathForIdentifier (flags 0x100000000, no sandbox token).
        // 3106 uses that path and lets worse_query/the filesystem grant access
        // separately; EX_sync* fall back to the wq_* engine when a direct open
        // is not permitted. Keep the 3105 mcm_bridge untouched.
        if (!(path.length && [self isApplicationContainerPath:path])) {
            NSString *pathOnlyError = nil;
            NSString *pathOnly = MCMContainerPathForIdentifier(2, EXMHAGameBundleID, NO, &pathOnlyError);
            if (pathOnly.length && [self isApplicationContainerPath:pathOnly]) {
                path = pathOnly;
                directDetail = [NSString stringWithFormat:@"path-only (MCMContainerPathForIdentifier; lease/enum: %@; enum=%lu; pathOnlyErr=%@)",
                                directDetail.length ? directDetail : @"-", (unsigned long)identifiers.count,
                                pathOnlyError.length ? pathOnlyError : @"-"];
            } else if (pathOnlyError.length && !directDetail.length) {
                directDetail = pathOnlyError;
            }
        }
        if (!(path.length && [self isApplicationContainerPath:path])) {
            NSString *diagnostic = [NSString stringWithFormat:
                @"MHA-C2 não resolveu %@ (direto: %@; enum class-2=%lu; candidatos=%lu; enumErro=%@); bad_query/POSIX seguirá.",
                EXMHAGameBundleID, directDetail.length ? directDetail : @"sem detalhe",
                (unsigned long)identifiers.count, (unsigned long)candidates,
                enumError.length ? enumError : @"-"];
            [lock lock]; sMHADiagnostic = diagnostic; [lock unlock];
            EXMHALOG(@"%@ (%.0f ms)", diagnostic, (CFAbsoluteTimeGetCurrent() - start) * 1000.0);
            return nil;
        }
    }

    [lock lock];
    sMHAResolvedPath = [path copy];
    if ([directDetail hasPrefix:@"path-only"]) {
        sMHADiagnostic = [NSString stringWithFormat:@"MHA-C2 resolveu o container %@ via MCMContainerPathForIdentifier(2) (path-only, sem token; worse_query/POSIX seguirá).", path];
    } else {
        sMHADiagnostic = [NSString stringWithFormat:@"MHA-C2 ativou o container %@ via MCMActivateContainerPath(2).", path];
    }
    [lock unlock];
    EXMHALOG(@"resolveu/ativou %@ em %.0f ms", path, (CFAbsoluteTimeGetCurrent() - start) * 1000.0);
    return path;
#endif
}

+ (nullable NSString *)containerPathForIdentifier:(NSString *)bundleID
{
#if EXMHA_SIMULATOR
    return nil;
#else
    if (![self isSupported] || bundleID.length == 0) return nil;
    NSString *error = nil;
    NSString *path = MCMContainerPathForIdentifier(2, bundleID, NO, &error);
    if (path.length && [self isApplicationContainerPath:path]) return path;
    EXMHALOG(@"MCMContainerPathForIdentifier(%@) falhou: %@", bundleID, error ?: @"sem caminho");
    return nil;
#endif
}

+ (NSArray<NSString *> *)enumerateAppIdentifiers
{
#if EXMHA_SIMULATOR
    return @[];
#else
    if (![self isSupported]) return @[];
    NSString *error = nil;
    NSArray<NSString *> *identifiers = MCMEnumerateIdentifiersForClass(2, 1024, &error);
    if (!identifiers) identifiers = @[];
    EXMHALOG(@"MCMEnumerateIdentifiersForClass(2) -> %lu identificador(es) (%@)",
             (unsigned long)identifiers.count, error ?: @"ok");
    return identifiers;
#endif
}

@end
