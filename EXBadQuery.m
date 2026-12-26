//
//  EXBadQuery.m
//  EXTERNAL IOS
//
//  bad_query route (iOS 26.0–26.6.1), ported from 3105 / 3105-recente
//  (`exploit/bad_query.c`, `helpers/SandboxAccess.swift`, `ContainerStore`).
//  GPL-3.0-or-later. See THIRD_PARTY_NOTICES.md.
//

#import "EXBadQuery.h"
#import "EXBadQueryProbePolicy.h"
#import "EXMHA.h"
#import "WQAccess.h"
#import <TargetConditionals.h>
#import <sys/stat.h>
#import <sys/mount.h>
#import <sys/fsgetpath.h>
#import <fcntl.h>
#import <unistd.h>
#import <dirent.h>
#import <errno.h>
#import <string.h>
#import <stdlib.h>

#if TARGET_OS_SIMULATOR
#define EX_BAD_QUERY_SIMULATOR 1
#elif defined(EXTERNAL_SIMULATOR) && EXTERNAL_SIMULATOR
#define EX_BAD_QUERY_SIMULATOR 1
#else
#define EX_BAD_QUERY_SIMULATOR 0
#endif

#if !EX_BAD_QUERY_SIMULATOR
#import "exploit/bad_query.h"
#endif

#define EXBQLOG(fmt, ...) wq_log(@"[EXBadQuery] " fmt, ##__VA_ARGS__)

static NSString *const EXBadQueryAppDataRoot = @"/var/mobile/Containers/Data/Application";
static NSString *const EXBadQueryMetadataName = @".com.apple.mobile_container_manager.metadata.plist";
static NSString *const EXBadQueryGameBundleID = @"com.dts.freefireth";
static const NSUInteger EXBadQueryMaxReadBytes = 256U * 1024U * 1024U;
static const NSUInteger EXBadQueryMaxWriteBytes = 256U * 1024U * 1024U;
static const NSUInteger EXBadQueryMaxPathBytes = 1024U;

/// bad_query's part-domain is built with a fixed number of ".." segments
/// (3105 uses "/var/mobile/Containers/Data/Application" as the root).
/// EXInjector works with "/private/var/..." for identity/backup stability, so
/// the grant is always requested for the "/var/..." spelling; POSIX itself
/// accepts either. This is what makes both routes agree on the same paths.
static NSString *EXBadQueryGrantForm(NSString *path)
{
    if ([path hasPrefix:@"/private/var/"]) return [path substringFromIndex:8]; // "/var/..."
    return path;
}

#pragma mark - Raw bad_query bridge (stubbed on the simulator)

#if EX_BAD_QUERY_SIMULATOR
static int64_t EXBQGrantRaw(const char *path) { (void)path; return -1; }
static void EXBQReleaseRaw(int64_t handle) { (void)handle; }
static char *EXBQListRaw(char *path, int64_t maxInode) { (void)path; (void)maxInode; return NULL; }
#else
static int64_t EXBQGrantRaw(const char *path) { return bad_query((char *)path, true, NULL, false); }
static void EXBQReleaseRaw(int64_t handle) { bad_query_release(handle); }
static char *EXBQListRaw(char *path, int64_t maxInode) { return bad_query_list(path, maxInode); }
#endif

#pragma mark - State

static NSLock *EXBadQueryLock(void)
{
    static NSLock *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSLock new]; });
    return lock;
}

static BOOL sBQResolved;
static BOOL sBQSupported;
static EXBadQueryState sBQState = EXBadQueryStateUnsupported;
static NSString *sBQDiagnostic = @"";

static void EXBadQuerySetError(NSString *_Nullable *_Nullable errorText, NSString *message)
{
    if (errorText) *errorText = message ?: @"";
}

/// Marks the route Active with a PT-BR diagnostic and logs it (`[EXBadQuery]
/// probe OK: ...`). Used by probe (root/MHA/list) and by the MHA retry.
static void EXBadQueryMarkActive(NSString *diagnostic)
{
    NSLock *lock = EXBadQueryLock();
    [lock lock];
    sBQState = EXBadQueryStateActive;
    sBQDiagnostic = diagnostic.length ? [diagnostic copy] : @"bad_query ativo.";
    NSString *logged = sBQDiagnostic;
    [lock unlock];
    EXBQLOG(@"probe OK: %@", logged);
}

static BOOL EXBadQueryPathIsSafe(NSString *path, NSString **errorText)
{
    if (![path isKindOfClass:NSString.class] || path.length == 0) {
        EXBadQuerySetError(errorText, @"caminho vazio");
        return NO;
    }
    if (path.length > EXBadQueryMaxPathBytes) {
        EXBadQuerySetError(errorText, @"caminho longo demais");
        return NO;
    }
    if (![path hasPrefix:@"/"]) {
        EXBadQuerySetError(errorText, @"caminho precisa ser absoluto");
        return NO;
    }
    if ([path rangeOfString:@"/../"].location != NSNotFound || [path hasSuffix:@"/.."] ||
        [path rangeOfString:@"/./"].location != NSNotFound || [path hasSuffix:@"/."]) {
        EXBadQuerySetError(errorText, @"caminho com componente de traversal recusado");
        return NO;
    }
    return YES;
}

#pragma mark - POSIX helpers (the caller holds a bad_query grant for `path`)

static NSData *EXBadQueryReadPOSIX(NSString *path, NSUInteger maxBytes, NSString **errorText)
{
    NSUInteger cap = maxBytes > 0 ? maxBytes : EXBadQueryMaxReadBytes;
    if (cap > EXBadQueryMaxReadBytes) cap = EXBadQueryMaxReadBytes;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        EXBadQuerySetError(errorText, [NSString stringWithFormat:@"open: %s", strerror(errno)]);
        return nil;
    }
    struct stat st;
    if (fstat(fd, &st) != 0) {
        NSString *message = [NSString stringWithFormat:@"fstat: %s", strerror(errno)];
        close(fd);
        EXBadQuerySetError(errorText, message);
        return nil;
    }
    if (!S_ISREG(st.st_mode)) {
        close(fd);
        EXBadQuerySetError(errorText, @"não é um arquivo regular");
        return nil;
    }
    if (st.st_size < 0 || (unsigned long long)st.st_size > (unsigned long long)cap) {
        NSString *message = [NSString stringWithFormat:@"arquivo maior que o limite (%lld > %lu bytes)",
                             (long long)st.st_size, (unsigned long)cap];
        close(fd);
        EXBadQuerySetError(errorText, message);
        return nil;
    }
    NSUInteger length = (NSUInteger)st.st_size;
    NSMutableData *data = [NSMutableData dataWithLength:length];
    if (!data) {
        close(fd);
        EXBadQuerySetError(errorText, @"sem memória para ler o arquivo");
        return nil;
    }
    uint8_t *bytes = data.mutableBytes;
    NSUInteger offset = 0;
    while (offset < length) {
        ssize_t n = read(fd, bytes + offset, length - offset);
        if (n < 0) {
            if (errno == EINTR) continue;
            NSString *message = [NSString stringWithFormat:@"read: %s", strerror(errno)];
            close(fd);
            EXBadQuerySetError(errorText, message);
            return nil;
        }
        if (n == 0) break;
        offset += (NSUInteger)n;
    }
    close(fd);
    data.length = offset;
    return [data copy];
}

static BOOL EXBadQueryWritePOSIX(NSString *path, NSData *data, NSString **errorText)
{
    if (![data isKindOfClass:NSData.class] || data.length > EXBadQueryMaxWriteBytes) {
        EXBadQuerySetError(errorText, @"dados inválidos ou acima do limite de 256 MiB");
        return NO;
    }
    const char *cpath = path.fileSystemRepresentation;
    struct stat lst;
    if (lstat(cpath, &lst) != 0) {
        EXBadQuerySetError(errorText, [NSString stringWithFormat:@"lstat: %s", strerror(errno)]);
        return NO;
    }
    if (S_ISLNK(lst.st_mode)) {
        EXBadQuerySetError(errorText, @"recusado: o alvo é um symlink");
        return NO;
    }
    if (!S_ISREG(lst.st_mode)) {
        EXBadQuerySetError(errorText, @"recusado: o alvo não é um arquivo regular");
        return NO;
    }
    int fd = open(cpath, O_WRONLY | O_CLOEXEC);
    if (fd < 0) {
        EXBadQuerySetError(errorText, [NSString stringWithFormat:@"open: %s", strerror(errno)]);
        return NO;
    }
    struct stat fst;
    if (fstat(fd, &fst) != 0) {
        NSString *message = [NSString stringWithFormat:@"fstat: %s", strerror(errno)];
        close(fd);
        EXBadQuerySetError(errorText, message);
        return NO;
    }
    if (fst.st_dev != lst.st_dev || fst.st_ino != lst.st_ino) {
        close(fd);
        EXBadQuerySetError(errorText, @"recusado: o arquivo mudou de identidade durante a abertura");
        return NO;
    }
    if (ftruncate(fd, 0) != 0) {
        NSString *message = [NSString stringWithFormat:@"ftruncate: %s", strerror(errno)];
        close(fd);
        EXBadQuerySetError(errorText, message);
        return NO;
    }
    const uint8_t *bytes = data.bytes;
    NSUInteger offset = 0, total = data.length;
    while (offset < total) {
        ssize_t n = write(fd, bytes + offset, total - offset);
        if (n < 0) {
            if (errno == EINTR) continue;
            NSString *message = [NSString stringWithFormat:@"write: %s", strerror(errno)];
            close(fd);
            EXBadQuerySetError(errorText, message);
            return NO;
        }
        offset += (NSUInteger)n;
    }
    if (fsync(fd) != 0) {
        NSString *message = [NSString stringWithFormat:@"fsync: %s", strerror(errno)];
        close(fd);
        EXBadQuerySetError(errorText, message);
        return NO;
    }
    if (close(fd) != 0) {
        EXBadQuerySetError(errorText, [NSString stringWithFormat:@"close: %s", strerror(errno)]);
        return NO;
    }
    return YES;
}

static NSArray<NSString *> *EXBadQueryListPOSIX(NSString *path, NSString **errorText)
{
    DIR *dir = opendir(path.fileSystemRepresentation);
    if (!dir) {
        EXBadQuerySetError(errorText, [NSString stringWithFormat:@"opendir: %s", strerror(errno)]);
        return nil;
    }
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    struct dirent *entry;
    errno = 0;
    while ((entry = readdir(dir)) != NULL) {
        const char *name = entry->d_name;
        if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0) continue;
        NSString *string = [NSString stringWithUTF8String:name];
        if (string.length) [names addObject:string];
    }
    int savedErrno = errno;
    closedir(dir);
    if (savedErrno != 0 && names.count == 0) {
        EXBadQuerySetError(errorText, [NSString stringWithFormat:@"readdir: %s", strerror(savedErrno)]);
        return nil;
    }
    [names sortUsingSelector:@selector(compare:)];
    return [names copy];
}

/// Coarse watermark so bad_query_list does not walk to the 2M ceiling when the
/// volume's highest inode is lower (same idea as 3105 ContainerStore/Pathleak).
static int64_t EXBadQueryDynamicMaxInode(NSString *path)
{
    const int64_t ceiling = 2000000;
    struct statfs sfs;
    if (statfs(path.fileSystemRepresentation, &sfs) != 0) return ceiling;
    fsid_t fsid = sfs.f_fsid;
    char buf[1200];
    const int64_t step = 8192;
    int64_t probe = ceiling;
    while (probe > step) {
        if (fsgetpath(buf, sizeof(buf), &fsid, (uint64_t)probe) > 0) return probe + step;
        probe -= step;
    }
    // 3106 Pathleak.dynamicMaxInode: if the coarse sweep found nothing, keep
    // the full range instead of risking a 1..8192-only walk that would report
    // zero containers (task-40 list-only fallback when the root grant is -4).
    return ceiling;
}

/// task-40: bad_query_list (fsgetpath inode walk) listing of the direct children
/// of `path`, WITHOUT requiring EXBadQuery to be Active and WITHOUT any root
/// grant. 3105 ContainerStore uses bad_query_list as the fallback when the
/// traversal grant is refused (root grant -4 on some iOS 26 builds). Returns a
/// sorted array of child names (possibly empty) or nil when the C call failed.
static NSArray<NSString *> *EXBadQueryRawListChildren(NSString *path, NSString *_Nullable *_Nullable errorText)
{
    NSString *grantForm = EXBadQueryGrantForm(path);
    int64_t ceiling = EXBadQueryDynamicMaxInode(grantForm);
    char *copy = strdup(grantForm.fileSystemRepresentation);
    if (!copy) {
        EXBadQuerySetError(errorText, @"sem memória para bad_query_list");
        return nil;
    }
    char *listed = EXBQListRaw(copy, ceiling);
    free(copy);
    if (!listed) {
        EXBadQuerySetError(errorText, @"bad_query_list retornou NULL");
        return nil;
    }
    NSMutableArray<NSString *> *children = [NSMutableArray array];
    NSString *prefix = [grantForm hasSuffix:@"/"] ? grantForm : [grantForm stringByAppendingString:@"/"];
    NSString *all = [NSString stringWithUTF8String:listed] ?: @"";
    free(listed);
    for (NSString *line in [all componentsSeparatedByString:@"\n"]) {
        if (!line.length || ![line hasPrefix:prefix]) continue;
        NSString *tail = [line substringFromIndex:prefix.length];
        if (!tail.length || [tail rangeOfString:@"/"].location != NSNotFound) continue;
        [children addObject:tail];
    }
    [children sortUsingSelector:@selector(compare:)];
    return [children copy];
}

#pragma mark - EXBadQuery

@implementation EXBadQuery

+ (void)_resolveInitialState
{
    NSLock *lock = EXBadQueryLock();
    [lock lock];
    if (!sBQResolved) {
        sBQResolved = YES;
#if EX_BAD_QUERY_SIMULATOR
        sBQSupported = NO;
#else
        NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
        sBQSupported = ex_bad_query_policy_supported((int)v.majorVersion, (int)v.minorVersion, (int)v.patchVersion) ? YES : NO;
#endif
        sBQState = sBQSupported ? EXBadQueryStateIdle : EXBadQueryStateUnsupported;
    }
    [lock unlock];
}

+ (BOOL)isSupportedForMajor:(NSInteger)major minor:(NSInteger)minor patch:(NSInteger)patch
{
    return ex_bad_query_policy_supported((int)major, (int)minor, (int)patch) ? YES : NO;
}

+ (BOOL)isSupported
{
    [self _resolveInitialState];
    NSLock *lock = EXBadQueryLock();
    [lock lock];
    BOOL supported = sBQSupported;
    [lock unlock];
    return supported;
}

+ (NSString *)supportSummary
{
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    NSString *os = [NSString stringWithFormat:@"%ld.%ld.%ld", (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion];
#if EX_BAD_QUERY_SIMULATOR
    return [NSString stringWithFormat:@"simulador · iOS %@ · bad_query indisponível", os];
#else
    if ([self isSupported]) return [NSString stringWithFormat:@"iOS %@ · bad_query suportado (26.0–26.6.1)", os];
    return [self unsupportedReason] ?: @"bad_query indisponível";
#endif
}

+ (nullable NSString *)unsupportedReason
{
    if ([self isSupported]) return nil;
#if EX_BAD_QUERY_SIMULATOR
    return @"A rota bad_query não está disponível no simulador. Use um iPhone real.";
#else
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    return [NSString stringWithFormat:@"A rota bad_query só existe em iOS 26.0–26.6.1 (este aparelho está em iOS %ld.%ld.%ld).",
            (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion];
#endif
}

+ (EXBadQueryState)state
{
    [self _resolveInitialState];
    NSLock *lock = EXBadQueryLock();
    [lock lock];
    EXBadQueryState state = sBQState;
    [lock unlock];
    return state;
}

+ (BOOL)isActive
{
    return [self state] == EXBadQueryStateActive;
}

+ (NSString *)statusText
{
    switch ([self state]) {
        case EXBadQueryStateUnsupported:
            return @"bad_query indisponível";
        case EXBadQueryStateIdle:
            return @"bad_query disponível";
        case EXBadQueryStateActive:
            return @"bad_query ativo";
        case EXBadQueryStateFailed:
            return @"bad_query falhou — usando rota alternativa";
    }
    return @"bad_query indisponível";
}

+ (NSString *)lastDiagnostic
{
    NSLock *lock = EXBadQueryLock();
    [lock lock];
    NSString *diagnostic = sBQDiagnostic;
    [lock unlock];
    if (diagnostic.length) return diagnostic;
    return [self statusText];
}

+ (BOOL)probe
{
    if (![self isSupported]) return NO;
    EXBadQueryState current = [self state];
    if (current == EXBadQueryStateActive) return YES;
    if (current == EXBadQueryStateFailed) return NO;

    int64_t handle = [self grantPath:EXBadQueryAppDataRoot];
    NSString *mhaPath = nil;
    NSArray<NSString *> *listChildren = nil;
    NSString *listError = nil;
    if (handle < 0) {
        // task-40: root grant -4 (query found a result but no sandbox token for
        // /var/mobile/Containers/Data/Application) is NOT fatal. 3105/3106 fall
        // back to MHA-C2 (MCMActivateContainerPath) first, then to the
        // bad_query_list (fsgetpath inode walk) enumeration. No root grant is
        // required for either.
        EXBQLOG(@"probe: root grant falhou (handle %lld em %@); tentando MHA-C2 e bad_query_list",
                handle, EXBadQueryAppDataRoot);
        mhaPath = [EXMHA resolveGameContainerPath];
        if (mhaPath.length) {
            EXBQLOG(@"probe: MHA-C2 resolveu o container %@", mhaPath);
        } else {
            EXBQLOG(@"probe: MHA-C2 nao resolveu (%@); tentando bad_query_list no root",
                    [EXMHA lastDiagnostic] ?: @"sem detalhe");
            listChildren = EXBadQueryRawListChildren(EXBadQueryAppDataRoot, &listError);
            EXBQLOG(@"probe: bad_query_list no root -> %ld entradas%@",
                    (long)listChildren.count,
                    listError.length ? [NSString stringWithFormat:@" (erro: %@)", listError] : @"");
        }
    }

    // Pure C decision table (EXBadQueryProbePolicy.h; simulated tests compile it):
    // root>=0 -> RootGrant; else MHA -> MHA; else list N>0 -> List; else Failed.
    EXBadQueryProbeOutcome outcome = ex_bad_query_probe_outcome(
        handle, mhaPath.length > 0 ? 1 : 0, (long)listChildren.count);
    if (outcome == EXBadQueryProbeOutcomeRootGrant) {
        [self releaseHandle:handle];
        EXBadQueryMarkActive([NSString stringWithFormat:
            @"bad_query ativo: grant em %@ confirmado (root grant handle %lld).",
            EXBadQueryAppDataRoot, handle]);
        return YES;
    }
    if (outcome == EXBadQueryProbeOutcomeMHA) {
        EXBadQueryMarkActive([NSString stringWithFormat:
            @"bad_query ativo via MHA-C2 (root grant handle %lld; container %@).", handle, mhaPath]);
        return YES;
    }
    if (outcome == EXBadQueryProbeOutcomeList) {
        EXBadQueryMarkActive([NSString stringWithFormat:
            @"bad_query ativo via bad_query_list (root grant handle %lld, %ld entradas).",
            handle, (long)listChildren.count]);
        return YES;
    }
    // Only now: root grant failed (e.g. -4 = container_copy_sandbox_token NULL),
    // MHA-C2 did not resolve a container and bad_query_list returned no children.
    NSString *mhaDetail = [EXMHA lastDiagnostic];
    if (!mhaDetail.length) mhaDetail = @"sem detalhe";
    NSString *listDetail = listError.length
        ? [NSString stringWithFormat:@"erro: %@", listError]
        : [NSString stringWithFormat:@"%ld entradas", (long)listChildren.count];
    NSString *diagnostic = [NSString stringWithFormat:
        @"bad_query falhou no probe: root grant handle %lld em %@ (sem sandbox token); MHA-C2 não resolveu (%@); bad_query_list: %@. Usando a rota alternativa.",
        handle, EXBadQueryAppDataRoot, mhaDetail, listDetail];
    [self noteFailedWithDiagnostic:diagnostic];
    return NO;
}

+ (BOOL)tryActivateViaMHAWithReason:(nullable NSString *)reason
{
    if (![self isSupported]) return NO;
    if ([self isActive]) return YES;
    NSString *path = [EXMHA resolveGameContainerPath];
    if (!path.length) {
        EXBQLOG(@"retry MHA-C2 nao resolveu (%@)", [EXMHA lastDiagnostic] ?: @"sem detalhe");
        return NO;
    }
    EXBadQueryMarkActive([NSString stringWithFormat:
        @"bad_query ativo via MHA-C2 (root grant não obtido; %@; container %@).",
        reason.length ? reason : @"recuperação após probe", path]);
    return YES;
}

+ (void)noteFailedWithDiagnostic:(NSString *)diagnostic
{
    NSLock *lock = EXBadQueryLock();
    [lock lock];
    sBQState = EXBadQueryStateFailed;
    sBQDiagnostic = diagnostic.length ? [diagnostic copy] : @"bad_query falhou.";
    [lock unlock];
    EXBQLOG(@"fallback: %@", sBQDiagnostic);
}

+ (int64_t)grantPath:(NSString *)path
{
    if (![self isSupported]) return -1;
    if (![path isKindOfClass:NSString.class] || path.length == 0 || ![path hasPrefix:@"/"]) return -255;
    char *copy = strdup(EXBadQueryGrantForm(path).fileSystemRepresentation);
    if (!copy) return -1;
    int64_t handle = EXBQGrantRaw(copy);
    free(copy);
    return handle;
}

+ (void)releaseHandle:(int64_t)handle
{
    if (handle >= 0) EXBQReleaseRaw(handle);
}

+ (nullable NSData *)readFile:(NSString *)path
                     maxBytes:(NSUInteger)maxBytes
                        error:(NSString *_Nullable *_Nullable)errorText
{
    if (![self isActive]) {
        EXBadQuerySetError(errorText, @"Rota bad_query inativa.");
        return nil;
    }
    NSString *bad = nil;
    if (!EXBadQueryPathIsSafe(path, &bad)) {
        EXBadQuerySetError(errorText, bad);
        return nil;
    }
    int64_t handle = [self grantPath:path];
    NSString *firstError = nil;
    if (handle >= 0) {
        NSData *data = EXBadQueryReadPOSIX(path, maxBytes, &firstError);
        [self releaseHandle:handle];
        if (data) return data;
    }
    // task-40: per-path grant refused (root grant is -4 on some iOS 26 builds
    // and the same may happen here) or POSIX read with grant failed. MHA-C2's
    // MCM token covers the activated container; a direct POSIX read is also the
    // last resort for metadata on list-only Active.
    if (handle < 0 || [EXMHA isActive]) {
        NSString *directError = nil;
        NSData *direct = EXBadQueryReadPOSIX(path, maxBytes, &directError);
        if (direct) {
            if (handle < 0) {
                EXBQLOG(@"read: grant falhou (handle %lld) em %@; leitura direta (MHA/POSIX) OK",
                        handle, path.lastPathComponent ?: path);
            }
            return direct;
        }
        if (handle < 0) {
            EXBadQuerySetError(errorText, [NSString stringWithFormat:
                @"bad_query grant falhou (handle %lld); leitura direta: %@",
                handle, directError ?: @"falhou"]);
        } else if (errorText && firstError.length) {
            EXBadQuerySetError(errorText, firstError);
        }
        return nil;
    }
    if (errorText && firstError.length) EXBadQuerySetError(errorText, firstError);
    return nil;
}

+ (BOOL)writeFile:(NSString *)path
             data:(NSData *)data
            error:(NSString *_Nullable *_Nullable)errorText
{
    if (![self isActive]) {
        EXBadQuerySetError(errorText, @"Rota bad_query inativa.");
        return NO;
    }
    NSString *bad = nil;
    if (!EXBadQueryPathIsSafe(path, &bad)) {
        EXBadQuerySetError(errorText, bad);
        return NO;
    }
    int64_t handle = [self grantPath:path];
    NSString *firstError = nil;
    if (handle >= 0) {
        BOOL ok = EXBadQueryWritePOSIX(path, data, &firstError);
        [self releaseHandle:handle];
        if (ok) return YES;
    }
    if (handle < 0 || [EXMHA isActive]) {
        // task-40: same MHA-C2/POSIX fallback as readFile when the grant is
        // refused (the MCM token covers the activated container).
        NSString *directError = nil;
        if (EXBadQueryWritePOSIX(path, data, &directError)) {
            if (handle < 0) {
                EXBQLOG(@"write: grant falhou (handle %lld) em %@; escrita direta (MHA/POSIX) OK",
                        handle, path.lastPathComponent ?: path);
            }
            return YES;
        }
        if (handle < 0) {
            EXBadQuerySetError(errorText, [NSString stringWithFormat:
                @"bad_query grant falhou (handle %lld); escrita direta: %@",
                handle, directError ?: @"falhou"]);
        } else if (errorText && firstError.length) {
            EXBadQuerySetError(errorText, firstError);
        }
        return NO;
    }
    if (errorText && firstError.length) EXBadQuerySetError(errorText, firstError);
    return NO;
}

+ (BOOL)fileExists:(NSString *)path
{
    if (![self isActive] || ![path isKindOfClass:NSString.class] || path.length == 0) return NO;
    int64_t handle = [self grantPath:path];
    struct stat st;
    if (handle >= 0) {
        BOOL exists = lstat(path.fileSystemRepresentation, &st) == 0;
        [self releaseHandle:handle];
        if (exists) return YES;
    }
    if (handle < 0 || [EXMHA isActive]) {
        return lstat(path.fileSystemRepresentation, &st) == 0;
    }
    return NO;
}

+ (BOOL)statPath:(NSString *)path outStat:(struct stat *)outStat
{
    if (![self isActive] || ![path isKindOfClass:NSString.class] || path.length == 0 || outStat == NULL) return NO;
    int64_t handle = [self grantPath:path];
    if (handle >= 0) {
        BOOL ok = lstat(path.fileSystemRepresentation, outStat) == 0;
        [self releaseHandle:handle];
        if (ok) return YES;
    }
    if (handle < 0 || [EXMHA isActive]) {
        return lstat(path.fileSystemRepresentation, outStat) == 0;
    }
    return NO;
}

+ (nullable NSArray<NSString *> *)listDirectory:(NSString *)path
                                          error:(NSString *_Nullable *_Nullable)errorText
{
    if (![self isActive]) {
        EXBadQuerySetError(errorText, @"Rota bad_query inativa.");
        return nil;
    }
    NSString *bad = nil;
    if (!EXBadQueryPathIsSafe(path, &bad)) {
        EXBadQuerySetError(errorText, bad);
        return nil;
    }
    int64_t handle = [self grantPath:path];
    NSArray<NSString *> *names = nil;
    if (handle >= 0) {
        names = EXBadQueryListPOSIX(path, errorText);
        [self releaseHandle:handle];
        if (names != nil) return names;
    }
    // task-40: 3105's fsgetpath inode enumeration (bad_query_list) needs NO
    // root grant and no Active state — this is the main fallback when the root
    // grant returns -4 (container_copy_sandbox_token NULL).
    NSString *rawError = nil;
    NSArray<NSString *> *fallback = EXBadQueryRawListChildren(path, &rawError);
    if (fallback != nil) return fallback;
    // Last resort: direct POSIX listing (MHA-C2 token covers the container;
    // also tried when the grant failed).
    if (handle < 0 || [EXMHA isActive]) {
        NSString *directError = nil;
        NSArray<NSString *> *direct = EXBadQueryListPOSIX(path, &directError);
        if (direct != nil) {
            if (handle < 0) {
                EXBQLOG(@"list: grant falhou (handle %lld) em %@; listagem direta (MHA/POSIX) OK",
                        handle, path.lastPathComponent ?: path);
            }
            return direct;
        }
        if (handle < 0) {
            EXBadQuerySetError(errorText, [NSString stringWithFormat:
                @"bad_query grant falhou (handle %lld); bad_query_list: %@; listagem direta: %@",
                handle, rawError ?: @"falhou", directError ?: @"falhou"]);
        } else if (errorText && rawError.length) {
            EXBadQuerySetError(errorText, rawError);
        }
        return nil;
    }
    if (errorText && rawError.length) EXBadQuerySetError(errorText, rawError);
    return nil;
}

+ (nullable NSDictionary<NSString *, NSNumber *> *)fileVersionAtPath:(NSString *)path
{
    if (![self isActive] || ![path isKindOfClass:NSString.class] || path.length == 0) return nil;
    int64_t handle = [self grantPath:path];
    struct stat st;
    BOOL ok = NO;
    if (handle >= 0) {
        ok = lstat(path.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode);
        [self releaseHandle:handle];
    }
    if (!ok && (handle < 0 || [EXMHA isActive])) {
        ok = lstat(path.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode);
    }
    if (!ok) return nil;
    long long mtime = (long long)st.st_mtimespec.tv_sec * 1000000000LL + (long long)st.st_mtimespec.tv_nsec;
    return @{
        @"size": @((unsigned long long)st.st_size),
        @"mtime": @(mtime),
        @"ino": @((unsigned long long)st.st_ino),
        @"dev": @((unsigned long long)st.st_dev),
    };
}

+ (nullable NSString *)findGameContainerPath
{
    if (![self isActive]) return nil;
    NSString *listError = nil;
    NSArray<NSString *> *children = [self listDirectory:EXBadQueryAppDataRoot error:&listError];
    if (children.count == 0) {
        if (listError.length) EXBQLOG(@"findGameContainerPath: root sem entradas (%@)", listError);
        return nil;
    }
    NSUInteger checked = 0;
    for (NSString *name in children) {
        if (checked++ >= 4096) break;
        NSString *container = [EXBadQueryAppDataRoot stringByAppendingPathComponent:name];
        NSString *metadataPath = [container stringByAppendingPathComponent:EXBadQueryMetadataName];
        NSData *data = [self readFile:metadataPath maxBytes:1024U * 1024U error:NULL];
        if (data.length == 0) {
            // task-40: per-path grant may be refused on the same builds where
            // the root grant is -4. Try plain POSIX/MHA directly for metadata.
            data = EXBadQueryReadPOSIX(metadataPath, 1024U * 1024U, NULL);
        }
        if (data.length == 0) continue;
        id plist = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
        if (![plist isKindOfClass:NSDictionary.class]) continue;
        id identifier = ((NSDictionary *)plist)[@"MCMMetadataIdentifier"];
        if (![identifier isKindOfClass:NSString.class]) continue;
        if ([(NSString *)identifier caseInsensitiveCompare:EXBadQueryGameBundleID] == NSOrderedSame) {
            struct stat st;
            BOOL dirOK = lstat(container.fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode);
            if (!dirOK) dirOK = [self statPath:container outStat:&st] && S_ISDIR(st.st_mode);
            if (!dirOK) {
                // The metadata plist inside it was readable and identifies the
                // game; accept the container even if lstat is denied (list-only
                // Active / MHA token scope).
                EXBQLOG(@"findGameContainerPath: metadata de %@ casou; aceitando sem lstat do diretorio", name);
            }
            // Return the canonical "/private/var/..." form used by
            // EXInjector/WQ so backup metadata target paths stay stable.
            NSString *canonical = [container hasPrefix:@"/var/"] ? [@"/private" stringByAppendingString:container] : container;
            EXBQLOG(@"findGameContainerPath: com.dts.freefireth em %@ (MHA-C2 ativo=%d)", canonical, [EXMHA isActive] ? 1 : 0);
            return canonical;
        }
    }
    return nil;
}

@end

#pragma mark - C entry points

BOOL ex_bad_query_is_supported(void)
{
    return [EXBadQuery isSupported] ? YES : NO;
}

BOOL ex_bad_query_is_active(void)
{
    return [EXBadQuery isActive] ? YES : NO;
}
