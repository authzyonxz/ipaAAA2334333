//
//  EXInjector.m
//  EXTERNAL IOS
//
//  The heart of the app. Everything here runs on a private serial queue; no
//  blocking file-system / WQ / network wait happens on the main thread.
//
//  Safety rules:
//   - Never report success without reading the game file back and comparing
//     its SHA-1 and length with the bytes that were supposed to be there.
//   - The original assetindexer is kept in Documents/EXTERNALIOS/backup
//     (original.bin + metadata.json), never inside the game container.
//   - Switching functions keeps the original backup; deactivating restores
//     the verified original bytes.
//   - On any failed write/restore the previous bytes are put back and
//     verified; the caller learns through userInfo whether the file is known
//     to be unchanged (EXErrorUserInfoTargetUnchangedKey).
//
//  GPL-3.0-or-later. Fork of WQ Files 0.9.75.
//

#import "EXInjector.h"
#import "EXAPIClient.h"
#import "EXDeviceInfo.h"
#import "EXModels.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <sys/stat.h>
#import <unistd.h>
#import <limits.h>
#include <stdlib.h>
#include <string.h>
#import "WQAccess.h"
#import "WQHealth.h"
#import "WQHotdog.h"
#import "WQLaunchServices.h"
#import "EXKernelExploit.h"
#import "EXBadQuery.h"
#import "EXMHA.h"
#import "EXContainerDiscoveryPolicy.h"
#import "EXSessionCertificate.h"
#import "EXSecurityGuard.h"

#pragma mark - Constants

static NSString *const EXGameBundleID = @"com.dts.freefireth";
static NSString *const EXAppDataContainerParent = @"/private/var/mobile/Containers/Data/Application";
static NSString *const EXPrimaryTargetRelativeDirectory =
    @"Documents/contentcache/Compulsory/ios/gameassetbundles/avatar";
// task-51 legacy canonical name (also used by task-51 server assets). task-72:
// it is NO LONGER an exact gate / hardcoded expected name — the server
// asset.filename is preferred when present and otherwise the current
// assetindexer* in the avatar is chosen by evidence (newest mtime first).
// Kept as the documented legacy reference only (never renames the game file).
static NSString *const EXCanonicalAssetIndexerFilename =
    @"assetindexer.dPZCmLmuumo4oaLW5H6oNbHz1EI~3D";
// task-89: HOLOGRAMA ARMAS uses a separate shaders target. Exact filename is
// preferred when the server publishes it; a shaders* file in the avatar/
// contentcache is the fallback. NEVER shares bytes/backup with assetindexer.
static NSString *const EXCanonicalShadersFilename =
    @"shaders.BMhRmCsrcU9ZiRDgeggTMr1deoc~3D";
static NSString *const EXShadersBackupFolderName = @"backup-shaders";
static NSString *const EXArchiveFolderName = @"archive";
// task-39: full-container backup (kept as a safety copy; restoring only the
// assetindexer stays the default when deactivating).
static NSString *const EXContainerBackupFolderName = @"container";
static NSString *const EXContainerBackupFilesFolderName = @"files";
static NSString *const EXContainerBackupManifestName = @"manifest.json";
static NSString *const EXContainerBackupStagingFolderName = @"container.staging";
static NSString *const EXContainerIdentityMetadataName =
    @".com.apple.mobile_container_manager.metadata.plist";
// Extra headroom kept free on the backup volume: at least 128 MiB or 10 % of
// the container size (whichever is larger).
static const unsigned long long EXContainerBackupMinReserveBytes = 128ULL * 1024ULL * 1024ULL;

static const NSUInteger EXMaxTargetBytes = 128U * 1024U * 1024U;
static const NSUInteger EXScanMaxDepth = 14;
static const NSUInteger EXScanMaxDirectories = 2500;
static const NSUInteger EXScanMaxEntries = 60000;
static const NSUInteger EXScanMaxMagicChecks = 500;
// The primary directory is tried first; this deadline only bounds the fallback
// recursive scan so a slow container can never hang prepareAccess for minutes.
static const CFTimeInterval EXScanDeadlineSeconds = 20.0;
// Must stay below EXAPIClient's resource timeout (120 s).
static const NSTimeInterval EXAssetWaitSeconds = 90.0;

#pragma mark - Small helpers

static NSError *EXInjectorFailure(EXErrorCode code, NSString *message, BOOL targetUnchanged,
                                  BOOL rollbackFailed, NSError *_Nullable cause)
{
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[NSLocalizedDescriptionKey] = message.length ? message : @"Ocorreu um erro inesperado. Tente novamente.";
    info[EXErrorUserInfoTargetUnchangedKey] = @(targetUnchanged);
    if (rollbackFailed) info[EXErrorUserInfoRollbackFailedKey] = @YES;
    if (cause) info[NSUnderlyingErrorKey] = cause;
    return [NSError errorWithDomain:EXErrorDomain code:code userInfo:info];
}

/// task-50: append the real write errno to the user-facing write error. The
/// full detail (grant/write probe, MHA fallback, rollback) goes to
/// lastWriteDiagnostic / "Copiar diagnóstico"; here only the errno and stage
/// are added, using the target's last path component (never the container
/// UUID).
static NSString *EXWriteFailureDetailSuffix(NSString *writeError, NSString *stage,
                                            NSString *route, NSString *_Nullable rollbackError)
{
    NSString *err = writeError.length ? writeError : @"falha desconhecida";
    NSString *suffix = [NSString stringWithFormat:@" Detalhe: %@ (etapa=%@; rota=%@).",
                        err, stage.length ? stage : @"apply", route.length ? route : @"?"];
    if (rollbackError.length) suffix = [suffix stringByAppendingFormat:@" Rollback: %@.", rollbackError];
    return suffix;
}

#pragma mark - Direct access dispatch (kernel / bad_query routes)

// On the kernel route (iOS 17–18.7.1) the 3105 sandbox escape leaves plain
// POSIX access in place (no grants). On the bad_query route (iOS 26.0–26.6.1)
// every path needs a bad_query sandbox-extension grant, which EXBadQuery
// takes/releases around each POSIX operation. Both expose the same helper
// API, so everything below — container discovery, scan, read, write, rollback
// and read-back verification — goes through these six functions. When neither
// route is active they call the original WQ Files engine unchanged, which is
// what keeps worse_query (26.7–27.2 / 27.3 beta 1) and hotd0g working.
// Every caller of these helpers is a _sync* method running on self.workQueue
// (never the main thread), so the heavy wq_* calls stay off-main exactly as
// before the kernel/bad_query routes were added.

static BOOL EX_syncStatPath(NSString *path, struct stat *st)
{
    if ([EXKernelExploit isActive]) return lstat(path.fileSystemRepresentation, st) == 0;
    if ([EXBadQuery isActive]) {
        if ([EXBadQuery statPath:path outStat:st]) return YES;
        // MHA-C2: the MCM token covers the activated container even if a
        // per-path bad_query grant is refused.
        if ([EXMHA isActive]) return lstat(path.fileSystemRepresentation, st) == 0;
        return NO;
    }
    if (lstat(path.fileSystemRepresentation, st) == 0) return YES;
    return wq_stat(path, st);
}

static NSArray<NSString *> *_Nullable EX_syncListDir(NSString *dir, NSString *_Nullable *_Nullable errorText)
{
    if ([EXKernelExploit isActive]) return [EXKernelExploit listDirectory:dir error:errorText];
    if ([EXBadQuery isActive]) {
        NSArray<NSString *> *names = [EXBadQuery listDirectory:dir error:errorText];
        if (names != nil) return names;
        if ([EXMHA isActive]) {
            NSError *error = nil;
            NSArray<NSString *> *mhaNames = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:&error];
            if (mhaNames != nil) return mhaNames;
            if (errorText) *errorText = error.localizedDescription ?: @"listagem MHA-C2 falhou";
        }
        return nil;
    }
    if ([EXMHA isActive]) {
        // MHA-C2 token is still active while the route already fell back to
        // worse_query/hotd0g: plain Foundation access is faster than WQ here.
        NSError *error = nil;
        NSArray<NSString *> *mhaNames = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:&error];
        if (mhaNames != nil) return mhaNames;
    }
    return wq_list(dir, errorText);
}

static NSData *_Nullable EX_syncReadPath(NSString *path, NSUInteger maxBytes, NSString *_Nullable *_Nullable errorText)
{
    if ([EXKernelExploit isActive]) return [EXKernelExploit readFile:path maxBytes:maxBytes error:errorText];
    if ([EXBadQuery isActive]) {
        NSData *data = [EXBadQuery readFile:path maxBytes:maxBytes error:errorText];
        if (data != nil) return data;
        if ([EXMHA isActive]) {
            // Same 256 MiB ceiling as the kernel/bad_query helpers: stat first
            // so an unexpected huge file cannot jetsam the app (access-debug F-06).
            struct stat st;
            NSUInteger cap = maxBytes > 0 ? maxBytes : (256U * 1024U * 1024U);
            if (lstat(path.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode) &&
                (unsigned long long)st.st_size <= (unsigned long long)cap) {
                NSData *direct = [NSData dataWithContentsOfFile:path];
                if (direct != nil && direct.length <= cap) return direct;
            }
            if (errorText) *errorText = @"leitura direta MHA-C2 falhou, alvo não regular ou acima do limite";
        }
        return nil;
    }
    if ([EXMHA isActive]) {
        struct stat st;
        NSUInteger cap = maxBytes > 0 ? maxBytes : (256U * 1024U * 1024U);
        if (lstat(path.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode) &&
            (unsigned long long)st.st_size <= (unsigned long long)cap) {
            NSData *direct = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
            if (direct != nil && direct.length <= cap) return direct;
        }
    }
    return wq_read(path, maxBytes, errorText);
}

static BOOL EX_syncWritePath(NSString *path, NSData *data, NSString *_Nullable *_Nullable errorText)
{
    if ([EXKernelExploit isActive]) return [EXKernelExploit writeFile:path data:data error:errorText];
    if ([EXBadQuery isActive]) {
        if ([EXBadQuery writeFile:path data:data error:errorText]) return YES;
        if ([EXMHA isActive]) {
            if (data.length > 256U * 1024U * 1024U) {
                if (errorText) *errorText = @"dados acima do limite de 256 MiB";
                return NO;
            }
            NSError *error = nil;
            // Non-atomic: truncates/writes the same inode like wq_write.
            if ([data writeToFile:path options:0 error:&error]) return YES;
            if (errorText) *errorText = error.localizedDescription ?: @"escrita direta MHA-C2 falhou";
        }
        return NO;
    }
    NSString *directError = nil;
    if ([EXMHA isActive]) {
        if (data.length <= 256U * 1024U * 1024U) {
            NSError *error = nil;
            if ([data writeToFile:path options:0 error:&error]) return YES;
            directError = error.localizedDescription ?: @"escrita direta MHA-C2 falhou";
        } else {
            directError = @"dados acima do limite de 256 MiB";
        }
    }
    NSString *primaryError = nil;
    if (wq_write(path, data, &primaryError)) return YES;
    if (directError.length) {
        // MHA-C2 was already active before this call: keep both errors instead
        // of overwriting the direct-write failure with the wq_write one.
        if (errorText) *errorText = [NSString stringWithFormat:@"%@; wq_write: %@",
                                      directError, primaryError ?: @"falha desconhecida"];
        return NO;
    }
    // task-50 secondary fallback: on the worse_query/hotd0g route the cached
    // wq grant can be read-only (the same limitation the write probe fixes in
    // WQAccess). Only when MHA-C2 is supported and not active yet, try to
    // activate the game container and write directly; never mask the original
    // wq_write error. A successful direct write is still read back/verified by
    // the apply/restore caller (SHA-1 + size), exactly like a wq_write.
    if ([EXMHA isSupported] && ![EXMHA isActive]) {
        CFAbsoluteTime mhaStart = CFAbsoluteTimeGetCurrent();
        NSString *mhaContainer = [EXMHA resolveGameContainerPath];
        wq_log(@"EXTERNAL: wq_write falhou (%@); fallback MHA-C2 ativou=%@ container=%@ (%.0f ms; %@)",
               primaryError ?: @"?", [EXMHA isActive] ? @"SIM" : @"NÃO",
               mhaContainer.length ? @"sim" : @"não",
               (CFAbsoluteTimeGetCurrent() - mhaStart) * 1000.0,
               [EXMHA lastDiagnostic] ?: @"?");
        if ([EXMHA isActive] && mhaContainer.length) {
            NSString *mhaWriteError = nil;
            if (data.length > 256U * 1024U * 1024U) {
                mhaWriteError = @"dados acima do limite de 256 MiB";
            } else {
                NSError *error = nil;
                if ([data writeToFile:path options:0 error:&error]) {
                    wq_log(@"EXTERNAL: escrita direta via fallback MHA-C2 funcionou em %@", path.lastPathComponent);
                    return YES;
                }
                mhaWriteError = error.localizedDescription ?: @"escrita direta MHA-C2 falhou";
            }
            if (errorText) *errorText = [NSString stringWithFormat:@"%@; fallback MHA-C2: %@",
                                          primaryError ?: @"wq_write falhou", mhaWriteError ?: @"?"];
            return NO;
        }
        if (errorText) *errorText = [NSString stringWithFormat:@"%@; fallback MHA-C2 não ativou o container (%@)",
                                      primaryError ?: @"wq_write falhou", [EXMHA lastDiagnostic] ?: @"?"];
        return NO;
    }
    if (errorText) *errorText = primaryError ?: @"falha desconhecida";
    return NO;
}

static BOOL EX_syncGrantPath(NSString *path)
{
    // MHA-C2 already holds the container token; kernel/bad_query need no
    // pre-grant either. wq_* auto-grants on its own when we fall through.
    if ([EXKernelExploit isActive] || [EXBadQuery isActive] || [EXMHA isActive]) return YES;
    return wq_grant(path);
}

static NSDictionary<NSString *, NSNumber *> *_Nullable EX_syncFileVersion(NSString *path)
{
    if ([EXKernelExploit isActive]) return [EXKernelExploit fileVersionAtPath:path];
    if ([EXBadQuery isActive]) {
        NSDictionary<NSString *, NSNumber *> *version = [EXBadQuery fileVersionAtPath:path];
        if (version != nil) return version;
        if ([EXMHA isActive]) {
            struct stat st;
            if (lstat(path.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode)) {
                long long mtime = (long long)st.st_mtimespec.tv_sec * 1000000000LL + (long long)st.st_mtimespec.tv_nsec;
                return @{ @"size": @((unsigned long long)st.st_size), @"mtime": @(mtime),
                          @"ino": @((unsigned long long)st.st_ino), @"dev": @((unsigned long long)st.st_dev) };
            }
        }
        return nil;
    }
    if ([EXMHA isActive]) {
        struct stat st;
        if (lstat(path.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode)) {
            long long mtime = (long long)st.st_mtimespec.tv_sec * 1000000000LL + (long long)st.st_mtimespec.tv_nsec;
            return @{ @"size": @((unsigned long long)st.st_size), @"mtime": @(mtime),
                      @"ino": @((unsigned long long)st.st_ino), @"dev": @((unsigned long long)st.st_dev) };
        }
    }
    return wq_file_version(path);
}

static NSString *_Nullable EXFormatForLeadingBytes(const unsigned char *_Nullable bytes, NSUInteger length)
{
    static const unsigned char unityHeader[8] = { 'U', 'n', 'i', 't', 'y', 'F', 'S', 0x00 };
    if (length >= 8 && memcmp(bytes, unityHeader, 8) == 0) return @"raw";
    if (length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B) return @"gzip";
    return nil;
}

static NSString *_Nullable EXFormatForData(NSData *_Nullable data)
{
    if (!data.length) return nil;
    return EXFormatForLeadingBytes(data.bytes, data.length);
}

static NSString *EXTimestampString(void)
{
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.dateFormat = @"yyyyMMdd-HHmmss";
    return [formatter stringFromDate:NSDate.date];
}

static BOOL EXEnsureDirectory(NSString *path, NSError *_Nullable *_Nullable outError)
{
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if ([fm fileExistsAtPath:path isDirectory:&isDir]) {
        if (isDir) return YES;
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O caminho de dados do EXTERNAL IOS está ocupado por um arquivo.");
        return NO;
    }
    NSError *error = nil;
    if (![fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:&error]) {
        if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
            @"Não foi possível criar a pasta de backup do EXTERNAL IOS.", error);
        return NO;
    }
    return YES;
}

#pragma mark - Backup metadata

static NSString *EXMetadataPath(NSString *backupDir) { return [backupDir stringByAppendingPathComponent:@"metadata.json"]; }
static NSString *EXOriginalPath(NSString *backupDir) { return [backupDir stringByAppendingPathComponent:@"original.bin"]; }

static NSDictionary *_Nullable EXReadMetadataDictionary(NSString *backupDir, BOOL *_Nullable outExists)
{
    NSString *path = EXMetadataPath(backupDir);
    BOOL exists = [NSFileManager.defaultManager fileExistsAtPath:path];
    if (outExists) *outExists = exists;
    if (!exists) return nil;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data.length) return nil;
    id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [json isKindOfClass:NSDictionary.class] ? json : nil;
}

static NSString *_Nullable EXMetaTargetPath(NSDictionary *meta)
{
    id value = meta[@"target_path"];
    return [value isKindOfClass:NSString.class] && [value length] ? value : nil;
}

/// task-72: the ORIGINAL assetindexer path/filename. New metadata (schema 2)
/// stores original_path + original_filename explicitly; metadata written by
/// older builds only has target_path, which was the original path, so it is
/// used as the legacy fallback. Restore uses these, never the server
/// asset.filename.
static NSString *_Nullable EXMetaOriginalPath(NSDictionary *meta)
{
    id value = meta[@"original_path"];
    if ([value isKindOfClass:NSString.class] && [value length]) return value;
    return EXMetaTargetPath(meta);
}

static NSString *_Nullable EXMetaOriginalFilename(NSDictionary *meta)
{
    id value = meta[@"original_filename"];
    if ([value isKindOfClass:NSString.class] && [value length]) return value;
    NSString *path = EXMetaOriginalPath(meta);
    return path.lastPathComponent.length ? path.lastPathComponent : nil;
}

static BOOL EXMetaOriginalPathIsConsistent(NSDictionary *meta)
{
    NSString *path = EXMetaOriginalPath(meta);
    NSString *name = EXMetaOriginalFilename(meta);
    if (!path.length || !name.length) return NO;
    return [path.lastPathComponent isEqualToString:name];
}

static NSString *_Nullable EXMetaFormat(NSDictionary *meta)
{
    id value = meta[@"format"];
    if ([value isKindOfClass:NSString.class] && ([value isEqualToString:@"raw"] || [value isEqualToString:@"gzip"] || [value isEqualToString:@"unknown"])) return value;
    return nil;
}

static NSString *_Nullable EXMetaOriginalSha1Hex(NSDictionary *meta)
{
    return EXNormalizeDigestToHex(meta[@"original_sha1_hex"] ?: meta[@"original_sha1_b64"]);
}

static unsigned long long EXMetaOriginalSize(NSDictionary *meta)
{
    id value = meta[@"original_size"];
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value unsignedLongLongValue];
    if ([value isKindOfClass:NSString.class]) return strtoull([(NSString *)value UTF8String], NULL, 10);
    return 0;
}

static NSString *_Nullable EXMetaAppliedSha1Hex(NSDictionary *meta)
{
    id value = meta[@"applied_sha1_hex"] ?: meta[@"applied_sha1_b64"];
    if (!value) return nil;
    return EXNormalizeDigestToHex(value);
}

static BOOL EXMetadataIsValid(NSDictionary *meta)
{
    if (![meta isKindOfClass:NSDictionary.class]) return NO;
    if (!EXMetaTargetPath(meta)) return NO;
    // task-72: original_path/original_filename may be absent in legacy schema 1
    // metadata (derived from target_path), but when present they must agree.
    if (!EXMetaOriginalPathIsConsistent(meta)) return NO;
    if (!EXMetaFormat(meta)) return NO;
    if (!EXMetaOriginalSha1Hex(meta)) return NO;
    if (EXMetaOriginalSize(meta) == 0 || EXMetaOriginalSize(meta) > EXMaxTargetBytes) return NO;
    return YES;
}

static NSDictionary *EXMakeBaseMetadata(NSString *targetPath, NSString *format, NSData *originalData, long long now)
{
    return @{
        // schema 2: original_filename/original_path preserved explicitly so the
        // restore always writes back to the exact original name/path even if
        // the game renamed the assetindexer after an update (task-72).
        @"schema": @2,
        @"target_path": targetPath ?: @"",
        @"original_filename": targetPath.lastPathComponent ?: @"",
        @"original_path": targetPath ?: @"",
        @"format": format ?: @"",
        @"original_sha1_hex": EXSHA1HexString(originalData),
        @"original_sha1_b64": EXSHA1Base64String(originalData),
        @"original_size": @((unsigned long long)originalData.length),
        @"created_at": @(now),
        @"updated_at": @(now),
        @"backup_file": @"original.bin",
    };
}

/// task-72: upgrade legacy schema-1 metadata without changing its identity.
/// Used when an existing original backup is reused by the apply: the original
/// path/name are preserved (never invented from the server asset.filename).
static void EXEnsureOriginalIdentityMetadata(NSMutableDictionary *meta, NSString *fallbackPath)
{
    if (![meta isKindOfClass:NSMutableDictionary.class]) return;
    NSString *path = EXMetaOriginalPath(meta);
    if (!path.length) path = fallbackPath;
    NSString *name = EXMetaOriginalFilename(meta);
    if (!name.length) name = path.lastPathComponent;
    if (path.length && !meta[@"original_path"]) meta[@"original_path"] = path;
    if (name.length && !meta[@"original_filename"]) meta[@"original_filename"] = name;
    if (!meta[@"schema"]) meta[@"schema"] = @2;
}

static BOOL EXWriteMetadataDictionary(NSDictionary *meta, NSString *backupDir, NSError *_Nullable *_Nullable outError)
{
    NSError *error = nil;
    NSData *data = [NSJSONSerialization dataWithJSONObject:meta options:NSJSONWritingPrettyPrinted error:&error];
    if (!data) {
        if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
            @"Não foi possível preparar os metadados do backup local.", error);
        return NO;
    }
    if (![data writeToFile:EXMetadataPath(backupDir) options:NSDataWritingAtomic error:&error]) {
        if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
            @"Não foi possível salvar os metadados do backup local.", error);
        return NO;
    }
    return YES;
}

/// Moves everything in the backup folder (except archive/) into
/// backup/archive/<stamp>/ so a stale backup is preserved, never destroyed.
static BOOL EXArchiveBackupDirectory(NSString *backupDir, NSError *_Nullable *_Nullable outError)
{
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *contents = [fm contentsOfDirectoryAtPath:backupDir error:NULL];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSString *name in contents) {
        if (![name isEqualToString:EXArchiveFolderName]) [names addObject:name];
    }
    if (!names.count) return YES;
    NSString *archiveRoot = [backupDir stringByAppendingPathComponent:EXArchiveFolderName];
    NSString *stamp = [NSString stringWithFormat:@"%@-%@", EXTimestampString(),
                       [[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""] substringToIndex:8]];
    NSString *dest = [archiveRoot stringByAppendingPathComponent:stamp];
    NSError *error = nil;
    if (![fm createDirectoryAtPath:dest withIntermediateDirectories:YES attributes:nil error:&error]) {
        if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
            @"Não foi possível preservar o backup anterior do jogo.", error);
        return NO;
    }
    for (NSString *name in names) {
        NSString *src = [backupDir stringByAppendingPathComponent:name];
        NSString *dst = [dest stringByAppendingPathComponent:name];
        if (![fm moveItemAtPath:src toPath:dst error:&error]) {
            if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
                @"Não foi possível preservar o backup anterior do jogo.", error);
            return NO;
        }
    }
    wq_log(@"EXTERNAL: backup anterior arquivado em %@", dest);
    return YES;
}

#pragma mark - Assetindexer candidate helpers

static BOOL EXIsAssetIndexerName(NSString *name)
{
    NSString *lower = name.lowercaseString;
    if ([lower isEqualToString:@"assetindexer"]) return YES;
    if (![lower hasPrefix:@"assetindexer."]) return NO;
    NSString *ext = [lower substringFromIndex:@"assetindexer.".length];
    if (!ext.length) return NO;
    static NSSet<NSString *> *ignored;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ignored = [NSSet setWithArray:@[@"bak", @"old", @"orig", @"tmp", @"temp", @"backup", @"disabled", @"download"]];
    });
    if ([ignored containsObject:ext]) return NO;
    if ([ext rangeOfString:@"bak"].location != NSNotFound || [ext rangeOfString:@"tmp"].location != NSNotFound) return NO;
    return YES;
}

/// task-72: the server's asset.filename is only a PREFERRED name when applying.
/// With no server name there is no hardcoded canonical name: the current game
/// file is chosen from the assetindexer* candidates in the avatar folder by
/// evidence (newest mtime first), so a renamed/updated game file is still
/// found. The old canonical constant is kept only as a legacy/log reference.
static NSString *EXExpectedAssetIndexerFilename(NSString *strictExpected)
{
    return strictExpected.length ? strictExpected : nil;
}

static BOOL EXIsShadersName(NSString *name)
{
    NSString *lower = name.lowercaseString;
    if ([lower isEqualToString:@"shaders"]) return YES;
    if (![lower hasPrefix:@"shaders."]) return NO;
    NSString *ext = [lower substringFromIndex:@"shaders.".length];
    if (!ext.length) return NO;
    static NSSet<NSString *> *ignored;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ignored = [NSSet setWithArray:@[@"bak", @"old", @"orig", @"tmp", @"temp", @"backup", @"disabled", @"download"]];
    });
    if ([ignored containsObject:ext]) return NO;
    if ([ext rangeOfString:@"bak"].location != NSNotFound || [ext rangeOfString:@"tmp"].location != NSNotFound) return NO;
    return YES;
}

/// task-89: backup dir per target kind. HS keeps the legacy root `backup`;
/// HOLOGRAMA uses `backup-shaders` (independent original.bin + metadata.json).
static NSString *EXBackupDirectoryForTargetKind(EXInjectorTargetKind kind)
{
    if (kind == EXInjectorTargetKindShaders) return [EXInjector backupShadersDirectoryPath];
    return [EXInjector backupDirectoryPath];
}

static BOOL EXIsExactAssetIndexerName(NSString *name, NSString *expected)
{
    if (!name.length || !expected.length) return NO;
    return [name isEqualToString:expected];
}

static NSInteger EXDirectoryPriority(NSString *name)
{
    NSString *lower = name.lowercaseString;
    if ([lower isEqualToString:@"contentcache"]) return 1000;
    if ([lower isEqualToString:@"gameassetbundles"]) return 500;
    if ([lower isEqualToString:@"avatar"]) return 400;
    if ([lower isEqualToString:@"compulsory"]) return 300;
    if ([lower isEqualToString:@"documents"]) return 200;
    if ([lower isEqualToString:@"files"]) return 190;
    if ([lower isEqualToString:@"library"]) return 160;
    if ([lower isEqualToString:@"caches"]) return 150;
    if ([lower isEqualToString:@"application support"]) return 140;
    if ([lower isEqualToString:@"tmp"]) return 100;
    return 0;
}

/// The WQ health check calls wq_enumerate(maxInode 0), which on a fresh App
/// Group opens WQ's "Scan all files?" alert through main.m's callback and then
/// waits on a semaphore until the user answers (or starts a minutes-long inode
/// scan). EXTERNAL IOS never needs that scan: it locates the Free Fire
/// container directly. Health is therefore DISABLED in the normal path and
/// only runs when explicitly asked for diagnostics with EX_ENABLE_WQ_HEALTH=1
/// (and even then the full scan is declined below, so no alert can appear).
static BOOL EXWQHealthDebugEnabled(void)
{
    static BOOL enabled;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *value = NSProcessInfo.processInfo.environment[@"EX_ENABLE_WQ_HEALTH"];
        enabled = [value isEqualToString:@"1"] || [value isEqualToString:@"true"] || [value isEqualToString:@"YES"];
    });
    return enabled;
}

static BOOL EXWQFullScanDecline(NSString *what, int64_t ids, double seconds)
{
    wq_log(@"EXTERNAL: full scan declined (%@, %lld ids, %.0f s) - EXTERNAL IOS does not scan the device",
           what ?: @"?", (long long)ids, seconds);
    return NO;
}

static void EXLogSlow(NSString *label, CFAbsoluteTime start)
{
    double ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0;
    if (ms >= 100.0) wq_log(@"EXTERNAL: %@ levou %.0f ms", label, ms);
}

static NSString *EXFormatDisplay(NSString *format)
{
    if ([format isEqualToString:@"raw"]) return @"raw";
    if ([format isEqualToString:@"gzip"]) return @"gzip";
    return @"formato não identificado";
}

static NSInteger EXCandidateScore(NSString *path, NSString *name, unsigned long long size, BOOL primaryDirectory, BOOL magicValid)
{
    NSString *lower = path.lowercaseString;
    NSInteger score = 0;
    if (primaryDirectory) score += 10000;
    // Magic is only a defensive preference: a file named assetindexer* in the
    // confirmed folder is accepted even when its first bytes are unknown.
    if (magicValid) score += 100;
    if ([lower rangeOfString:@"/contentcache/"].location != NSNotFound) score += 1000;
    if ([lower rangeOfString:@"/gameassetbundles/"].location != NSNotFound) score += 200;
    if ([lower rangeOfString:@"/avatar/"].location != NSNotFound) score += 150;
    if ([lower rangeOfString:@"/compulsory/"].location != NSNotFound) score += 100;
    if ([name isEqualToString:@"assetindexer"]) {
        score += 20;
    } else {
        NSString *ext = [name pathExtension].lowercaseString;
        NSCharacterSet *hex = [NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"];
        if (ext.length >= 6 && [ext rangeOfCharacterFromSet:[hex invertedSet]].location == NSNotFound) score += 15;
        else score += 5;
    }
    if (size > 4096) score += 10;
    return score;
}

static long long EXStatMtimeNs(const struct stat *st)
{
    return (long long)st->st_mtimespec.tv_sec * 1000000000LL + (long long)st->st_mtimespec.tv_nsec;
}

/// A candidate found while scanning.
@interface EXTargetCandidate : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *format;
@property (nonatomic) unsigned long long size;
@property (nonatomic) NSInteger score;
@property (nonatomic) NSUInteger componentCount;
/// task-72: mtime (ns) is the primary "current game file" evidence when the
/// server asset.filename is stale/missing and several assetindexer* candidates
/// exist in the avatar folder (the game update writes a newer file; the old
/// one may linger). Only used for among-assetindexer tie-breaking.
@property (nonatomic) long long mtimeNs;
@end
@implementation EXTargetCandidate
@end

#pragma mark - Local state model (readwrite access)

@interface EXLocalApplyState ()
@property (nonatomic, readwrite) EXAppliedState state;
@property (nonatomic, copy, readwrite, nullable) NSString *targetPath;
@property (nonatomic, copy, readwrite, nullable) NSString *originalPath;
@property (nonatomic, copy, readwrite, nullable) NSString *originalFilename;
@property (nonatomic, copy, readwrite, nullable) NSString *format;
@property (nonatomic, readwrite) BOOL targetExists;
@property (nonatomic, readwrite) BOOL backupExists;
@property (nonatomic, copy, readwrite, nullable) NSString *currentSha1Hex;
@property (nonatomic, readwrite) unsigned long long currentSize;
@property (nonatomic, copy, readwrite, nullable) NSString *originalSha1Hex;
@property (nonatomic, copy, readwrite, nullable) NSString *appliedSha1Hex;
@property (nonatomic, copy, readwrite, nullable) NSString *appliedFunctionID;
@property (nonatomic, copy, readwrite, nullable) NSString *appliedFunctionName;
@end

@implementation EXLocalApplyState
- (BOOL)isInjected { return self.state == EXAppliedStateApplied; }
@end

#pragma mark - Carrier folder picker delegate

@interface EXCarrierPickerDelegate : NSObject <UIDocumentPickerDelegate>
@property (nonatomic, copy) void (^completion)(BOOL saved, NSError *_Nullable error);
@end

static EXCarrierPickerDelegate *gEXCarrierPicker;

@implementation EXCarrierPickerDelegate

- (void)finish:(BOOL)saved error:(NSError *_Nullable)error
{
    void (^completion)(BOOL, NSError *) = self.completion;
    self.completion = nil;
    if (gEXCarrierPicker == self) gEXCarrierPicker = nil;
    if (!completion) return;
    // The document picker dismisses itself; give it a moment before the UI
    // presents the next screen/alert.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        completion(saved, error);
    });
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    (void)controller;
    NSURL *url = urls.firstObject;
    BOOL saved = url != nil && [EXInjector.sharedInjector setHotdogCarrierURL:url];
    if (saved) {
        wq_log(@"EXTERNAL: carrier hotd0g salvo pelo seletor de pasta (%@)", url.lastPathComponent ?: @"?");
        [self finish:YES error:nil];
    } else {
        EXDeviceInfo *device = [EXDeviceInfo currentDevice];
        wq_log(@"EXTERNAL: seletor de pasta nao produziu carrier valido (pasta %@); status=%@ identity=%@ assinatura=%@",
               url.lastPathComponent ?: @"?", wq_hotdog_status() ?: @"unknown",
               wq_hotdog_identity_problem() ?: @"ok", device.signatureSummary ?: @"?");
        NSString *message = [NSString stringWithFormat:
            @"A pasta “%@” não pôde ser usada como carrier do hotd0g. Abra Arquivos → No Meu iPhone, "
             "escolha ou crie uma pasta (não a pasta do EXTERNAL IOS) e tente novamente. "
             "Diagnóstico: %@", url.lastPathComponent ?: @"?", device.hotdogDiagnosticText];
        NSError *error = [NSError errorWithDomain:EXErrorDomain code:EXErrorCodeNeedsCarrier userInfo:@{
            NSLocalizedDescriptionKey: message,
            EXErrorUserInfoTargetUnchangedKey: @YES,
        }];
        [self finish:NO error:error];
    }
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller
{
    (void)controller;
    [self finish:NO error:EXMakeError(EXErrorCodeCancelled, @"Seleção de pasta cancelada.")];
}

@end

#pragma mark - EXInjector

@interface EXInjector ()
@property (nonatomic, copy, readwrite, nullable) NSString *lastAccessDetail;
@property (nonatomic, copy, readwrite, nullable) NSString *lastBaselineDiagnostic;
@property (nonatomic, copy, readwrite, nullable) NSString *lastWriteDiagnostic;
@property (atomic, readwrite) EXContainerBackupState containerBackupState;
@property (atomic, copy, readwrite, nullable) NSString *containerBackupStatusText;
@property (atomic, copy, readwrite, nullable) NSString *containerBackupDiagnostic;
@property (atomic, copy, readwrite, nullable) NSString *containerBackupManifestPath;
@property (atomic, readwrite) NSUInteger containerBackupFileCount;
@property (atomic, readwrite) unsigned long long containerBackupTotalBytes;
@property (atomic, readwrite) unsigned long long containerBackupCopiedBytes;
@property (nonatomic, strong) dispatch_queue_t workQueue;
@end

@implementation EXInjector {
    NSString *_cachedContainerPath;
    NSString *_cachedTargetPath;
    // task-51: set around apply/prepare to force lookup by the exact asset
    // filename from the server (never substitute a different assetindexer*).
    NSString *_expectedTargetFilename;
    // task-89: separate shaders target cache/expected name (never mixed with
    // the assetindexer cache above).
    NSString *_cachedShadersContainerPath;
    NSString *_cachedShadersTargetPath;
    NSString *_expectedShadersFilename;
    BOOL _healthRan;
    WQHealthState _healthWorst;
    NSString *_healthDiagnostic;
    BOOL _containerBackupInFlight;
}

+ (instancetype)sharedInjector
{
    static EXInjector *injector;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ injector = [EXInjector new]; });
    return injector;
}

- (instancetype)init
{
    self = [super init];
    if (!self) return nil;
    _workQueue = dispatch_queue_create("com.proxyremote.externalios.injector", DISPATCH_QUEUE_SERIAL);
    // The old WQ full-scan UI is not reachable from EXTERNAL IOS: never let a
    // WQ call show the "Scan all files?" alert or start an inode scan.
    wq_set_full_scan_ui(EXWQFullScanDecline, NULL);
    return self;
}

#pragma mark Paths

+ (NSString *)workingDirectoryPath
{
    NSString *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    if (!documents.length) return nil;
    return [documents stringByAppendingPathComponent:@"EXTERNALIOS"];
}

+ (NSString *)backupDirectoryPath
{
    NSString *working = [self workingDirectoryPath];
    return working.length ? [working stringByAppendingPathComponent:@"backup"] : nil;
}

+ (NSString *)backupShadersDirectoryPath
{
    NSString *working = [self workingDirectoryPath];
    return working.length ? [working stringByAppendingPathComponent:EXShadersBackupFolderName] : nil;
}

+ (EXInjectorTargetKind)targetKindForAssetFilename:(NSString *)filename
{
    if ([filename isKindOfClass:NSString.class] && EXIsShadersName(filename)) {
        return EXInjectorTargetKindShaders;
    }
    return EXInjectorTargetKindAssetIndexer;
}

+ (NSString *)containerBackupDirectoryPath
{
    NSString *backup = [self backupDirectoryPath];
    return backup.length ? [backup stringByAppendingPathComponent:EXContainerBackupFolderName] : nil;
}

#pragma mark Access state helpers

- (BOOL)needsHotdogCarrier
{
    // The kernel route (iOS 17.0–17.7.x / 18.0–18.7.1) and the bad_query route
    // (iOS 26.0–26.6.1) never use the hotd0g carrier. After a kernel failure
    // the route falls back to hotd0g and the normal carrier logic below applies.
    if ([EXKernelExploit isSupported] && [EXKernelExploit state] != EXKernelStateFailed) return NO;
    if ([EXBadQuery isSupported] && [EXBadQuery state] != EXBadQueryStateFailed) return NO;
    NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    if (major < 18 || wq_worse_query_available()) return NO;
    // iOS 18+ hotd0g only: wq_hotdog_has_carrier() does bookmark/iCloud lookups
    // (~4 s on the simulator). EXDeviceInfo probes it ONCE on a background
    // queue; here (injector workQueue, never main) we wait a bounded time for
    // that cached result instead of calling WQ repeatedly.
    if ([EXDeviceInfo hotdogCarrierProbeReady]) return ![EXDeviceInfo hotdogHasCarrierCached];
    // Probe still running (it measured 2.2 s on iOS 18.5 and up to 8.8 s in the
    // simulator): wait a bounded time, then ask WQ directly here on the
    // injector workQueue. Never assume "no carrier" just because the probe
    // hasn't finished — that produced a false NeedsCarrier.
    if ([EXDeviceInfo waitForHotdogCarrierProbe:2.0]) return NO;
    if ([EXDeviceInfo hotdogCarrierProbeReady]) return ![EXDeviceInfo hotdogHasCarrierCached];
    BOOL carrier = wq_hotdog_has_carrier();
    wq_log(@"EXTERNAL: probe de carrier ainda pendente; wq_hotdog_has_carrier direto na workQueue=%d status=%@",
           carrier ? 1 : 0, wq_hotdog_status() ?: @"unknown");
    return !carrier;
}

/// carrier ausente de verdade? (status setado pelo WQ depois de uma tentativa)
- (BOOL)_hotdogStatusIndicatesMissingCarrier
{
    if (wq_worse_query_available()) return NO;
    NSString *status = wq_hotdog_status();
    if (!status.length) return NO;
    return [status rangeOfString:@"no FileProvider carrier"].location != NSNotFound ||
           [status rangeOfString:@"plain bookmark route is refused"].location != NSNotFound;
}

/// PT-BR action message for the NeedsCarrier case, with the real diagnostic.
- (NSString *)_hotdogCarrierMessage
{
    EXDeviceInfo *device = [EXDeviceInfo currentDevice];
    NSString *identity = wq_hotdog_identity_problem();
    NSString *diagnostic = device.hotdogDiagnosticText;
    if (identity.length) {
        return [NSString stringWithFormat:
            @"O hotd0g não conseguiu autenticar este app no serviço Atalhos (iOS %@). "
             "Use o EXTERNAL-IOS-trollstore.tipa no TrollStore ou re-assine mantendo o bundle com application-identifier. "
             "Diagnóstico: %@", device.osVersion, diagnostic];
    }
    return [NSString stringWithFormat:
        @"O acesso ao Free Fire neste iPhone (iOS %@, rota hotd0g) precisa de uma pasta em “No Meu iPhone”. "
         "Toque em “Configurar acesso hotd0g”, abra Arquivos → No Meu iPhone e escolha ou crie uma pasta "
         "(não precisa ser a do EXTERNAL IOS). Diagnóstico: %@", device.osVersion, diagnostic];
}

- (NSString *)_routeName
{
    return [EXDeviceInfo currentDevice].route ?: @"unknown";
}

- (void)_syncRunHealthIfNeeded
{
    if (_healthRan) return;
    _healthRan = YES;
    if (!EXWQHealthDebugEnabled()) {
        _healthDiagnostic = nil;
        wq_log(@"EXTERNAL: wq_health_run ignorado no fluxo padrao (evita alerta/scan do WQ); use EX_ENABLE_WQ_HEALTH=1 para diagnostico");
        return;
    }
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    NSArray<WQHealthCheck *> *checks = wq_health_run(nil);
    double elapsed = CFAbsoluteTimeGetCurrent() - start;
    _healthWorst = wq_health_worst(checks ?: @[]);
    NSMutableArray<NSString *> *problems = [NSMutableArray array];
    for (WQHealthCheck *check in checks) {
        if (check.state == WQHealthFailed || check.state == WQHealthWarning) {
            NSString *text = check.detail.length ? check.detail : check.title;
            if (text.length) [problems addObject:text];
        }
    }
    _healthDiagnostic = problems.count ? [problems componentsJoinedByString:@" "] : nil;
    wq_log(@"EXTERNAL: health (diagnostico) worst=%ld em %.0f ms%@", (long)_healthWorst, elapsed * 1000.0,
           _healthDiagnostic.length ? [@" " stringByAppendingString:_healthDiagnostic] : @"");
}

- (NSString *)_failureDiagnostic
{
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if ([EXKernelExploit isSupported] && [EXKernelExploit state] == EXKernelStateFailed) {
        NSString *diagnostic = [EXKernelExploit lastDiagnostic];
        if (diagnostic.length) [parts addObject:diagnostic];
    }
    if ([EXBadQuery isSupported] && [EXBadQuery state] == EXBadQueryStateFailed) {
        NSString *diagnostic = [EXBadQuery lastDiagnostic];
        if (diagnostic.length) [parts addObject:diagnostic];
    }
    if (!wq_worse_query_available()) {
        EXDeviceInfo *device = [EXDeviceInfo currentDevice];
        if (device.hotdogDiagnosticText.length) [parts addObject:device.hotdogDiagnosticText];
    }
    // task-43: on iOS 26.7+/27 a worse_query failure used to carry no detail
    // at all (the generic "container not found"). Include the route state —
    // build/patched, App Group, learned flags and ContainerManager index size
    // — so "Copiar diagnóstico" and the alert explain what was tried. iOS
    // 26.7+/27 covers the patched builds too (27.3 beta 2+: supported_os=NO,
    // patched=YES, route hotd0g). With an active kernel/bad_query direct path
    // this is skipped.
    if (![EXKernelExploit isActive] && ![EXBadQuery isActive] &&
        NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26) {
        NSString *worseQuery = wq_worse_query_diagnostic();
        if (worseQuery.length) [parts addObject:worseQuery];
    }
    // task-45: on iOS 27 the MHA-C2 lookup is a discovery source even on the
    // worse_query route (CM_index can be 0). Always surface its last outcome
    // so a failed MHA-C2 says whether it was unsupported, the lease was
    // refused, or the path-only fallback also failed; "attempted" separates
    // "não rodou" from "rodou e falhou".
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26) {
        if ([EXMHA isSupported]) {
            NSString *mhaDiag = [EXMHA lastDiagnostic];
            BOOL attempted = mhaDiag.length &&
                ![mhaDiag isEqualToString:@"MHA-C2 ainda não executado."];
            [parts addObject:[NSString stringWithFormat:
                @"MHA-C2: isSupported=YES attempted=%@ active=%@ diag=%@",
                attempted ? @"YES" : @"NO", [EXMHA isActive] ? @"YES" : @"NO",
                mhaDiag.length ? mhaDiag : @"-"]];
        } else {
            [parts addObject:@"MHA-C2: isSupported=NO attempted=NO active=NO diag=bundle MHA/mcm_bridge indisponível"];
        }
    }
    if (_healthDiagnostic.length) [parts addObject:_healthDiagnostic];
    return parts.count ? [parts componentsJoinedByString:@" "] : @"";
}

/// task-50: record the real write failure (errno, stage, route, outcome and any
/// rollback/MHA fallback error) for the Conta footer and "Copiar diagnóstico".
/// Only the target's last path component is used — never the container UUID.
/// The full wq_write error previously existed only in wq_log.
- (NSString *)ex_recordWriteDiagnosticForStage:(NSString *)stage
                                         target:(NSString *)targetPath
                                          error:(nullable NSString *)writeError
                                         result:(NSString *)result
                                  rollbackError:(nullable NSString *)rollbackError
{
    NSString *leaf = targetPath.lastPathComponent;
    NSMutableString *diag = [NSMutableString stringWithFormat:
        @"write: etapa=%@ alvo=%@ rota=%@ writeError=%@ resultado=%@",
        stage.length ? stage : @"apply",
        leaf.length ? leaf : @"assetindexer",
        [self _routeName] ?: @"?",
        writeError.length ? writeError : @"?",
        result.length ? result : @"?"];
    if (rollbackError.length) [diag appendFormat:@" rollbackError=%@", rollbackError];
    // task-50: the write-grant walk from WQAccess (wq_grant_write /
    // WQPathWriteProbe): flags tried with write probe, erros/hit/read grant
    // restored. Empty on routes where no write grant was attempted.
    NSString *writeGrant = wq_write_grant_diagnostic();
    if (writeGrant.length) [diag appendFormat:@" writeGrant=%@", writeGrant];
    self.lastWriteDiagnostic = [diag copy];
    return self.lastWriteDiagnostic ?: @"";
}

#pragma mark Container / target lookup

static BOOL EXContainerMetadataIsGame(NSData *metadata)
{
    if (!metadata.length) return NO;
    id plist = [NSPropertyListSerialization propertyListWithData:metadata
                                                         options:NSPropertyListImmutable
                                                           format:NULL error:NULL];
    if (![plist isKindOfClass:NSDictionary.class]) return NO;
    id identifier = ((NSDictionary *)plist)[@"MCMMetadataIdentifier"];
    return [identifier isKindOfClass:NSString.class] &&
        [(NSString *)identifier caseInsensitiveCompare:EXGameBundleID] == NSOrderedSame;
}

static BOOL EXPathIsGameContainer(NSString *path)
{
    // Kernel / bad_query: the container's MCM metadata plist is the identity
    // source of truth (com.dts.freefireth), read with plain POSIX (kernel) or
    // a bad_query grant (26.0–26.6.1). The WQ helpers stay as a fallback.
    NSString *metadataPath = [path stringByAppendingPathComponent:
        @".com.apple.mobile_container_manager.metadata.plist"];
    BOOL directRoute = [EXKernelExploit isActive] || [EXBadQuery isActive] || [EXMHA isActive];
    if (directRoute) {
        if (EXContainerMetadataIsGame(EX_syncReadPath(metadataPath, 1024U * 1024U, NULL))) return YES;
    }
    // task-43: iOS 27.2+ — the identifier xattr and the root-owned metadata
    // plist can't be read. The ContainerManager index maps path ↔ identifier
    // without file access, so identify through it before the slower label
    // path (which tries xattrs, a grant and LaunchServices).
    if (wq_container_path_has_identifier(path, EXGameBundleID)) return YES;
    NSString *bundle = wq_bundle_id_for_container(path);
    if (bundle.length && [bundle caseInsensitiveCompare:EXGameBundleID] == NSOrderedSame) return YES;
    NSString *label = wq_container_label(path);
    if (label.length && [label caseInsensitiveCompare:EXGameBundleID] == NSOrderedSame) return YES;
    // task-40: last resort for worse_query/hotd0g (and for an Active bad_query
    // where the identity helpers are unavailable): read the MCM metadata via
    // the active WQ route (wq_read/grants). Harmless if refused.
    if (!directRoute && EXContainerMetadataIsGame(EX_syncReadPath(metadataPath, 1024U * 1024U, NULL))) return YES;
    return NO;
}

// /private/var/mobile/Containers/Data/Application/<UUID> only (also accepts
// the /var form). A bundle-id map value from the container manager is only
// trusted for an app-data container, never for a bundle/group/daemon path.
static BOOL EXIsApplicationContainerPath(NSString *path)
{
    if (![path isKindOfClass:NSString.class] || path.length == 0) return NO;
    return ex_is_application_container_path(path.UTF8String) ? YES : NO;
}

- (nullable NSString *)_syncLocateContainerWithError:(NSError *_Nullable *_Nullable)outError
{
    NSMutableArray<NSString *> *matches = [NSMutableArray array];
    // Direct routes first: kernel (plain POSIX after the 3105 escape) and
    // bad_query (POSIX after a bad_query grant, iOS 26.0–26.6.1). The game
    // container is identified by its MCM metadata plist (com.dts.freefireth).
    if ([EXKernelExploit isActive]) {
        CFAbsoluteTime kernelStart = CFAbsoluteTimeGetCurrent();
        NSString *container = [EXKernelExploit findGameContainerPath];
        EXLogSlow(@"busca do container via kernel/POSIX", kernelStart);
        if (container.length) [matches addObject:container];
    } else if ([EXBadQuery isActive]) {
        // bad_query route (iOS 26.0–26.6.1): MHA-C2 is the primary discovery
        // and activation path (3105): MCMActivateContainerPath(2, bundle, NO)
        // returns the container path and activates its sandbox token. If
        // MHA-C2 is unavailable/refused, bad_query + POSIX + metadata plist
        // is the fallback; WQ LaunchServices/listing stays after that.
        CFAbsoluteTime mhaStart = CFAbsoluteTimeGetCurrent();
        NSString *mhaContainer = [EXMHA resolveGameContainerPath];
        EXLogSlow(@"busca/ativação do container via MHA-C2 (bad_query)", mhaStart);
        if (mhaContainer.length) {
            [matches addObject:mhaContainer];
        } else {
            wq_log(@"EXTERNAL: MHA-C2 nao resolveu o container (%@); tentando bad_query+POSIX/metadata", [EXMHA lastDiagnostic] ?: @"?");
            CFAbsoluteTime bqStart = CFAbsoluteTimeGetCurrent();
            NSString *container = [EXBadQuery findGameContainerPath];
            EXLogSlow(@"busca do container via bad_query", bqStart);
            if (container.length) [matches addObject:container];
        }
    }
    // task-43 (iOS 27, worse_query): the ContainerManager index maps
    // com.dts.freefireth to its app-data container without stat/xattr/metadata
    // (unreadable on 27.2), without the LaunchServices store (only known after
    // a full inode scan, which this app declines) and without a grant on the
    // app-data parent (refused on some builds). 3106 resolves the same way
    // (worse_query_identifier_paths → ContainerStore.resolveAppContainerPath).
    // Ask the index before LaunchServices/listing; it also helps the
    // bad_query/hotd0g fallbacks reach the container when the direct route
    // didn't resolve it.
    NSUInteger indexedCandidates = 0;
    if (matches.count == 0) {
        CFAbsoluteTime indexStart = CFAbsoluteTimeGetCurrent();
        NSArray<NSString *> *indexedPaths = wq_container_paths_for_identifier(EXGameBundleID);
        NSInteger indexCount = wq_container_index_cached_count();
        wq_log(@"EXTERNAL: indice do ContainerManager: %ld caminho(s) no total, %lu para %@ (%.0f ms)",
               (long)indexCount, (unsigned long)indexedPaths.count, EXGameBundleID,
               (CFAbsoluteTimeGetCurrent() - indexStart) * 1000.0);
        for (id entry in indexedPaths) {
            if (![entry isKindOfClass:NSString.class]) continue;
            NSString *path = (NSString *)entry;
            if (!EXIsApplicationContainerPath(path)) continue;
            indexedCandidates++;
            if (![matches containsObject:path]) [matches addObject:path];
        }
    }
    // task-45 (iOS 27.2.1): the ContainerManager index can come back empty
    // (CM_index=0) and the LaunchServices store/listing need a scan this app
    // declines. MHA-C2 is NOT gated to bad_query: EXMHA.isSupported only asks
    // for the MHA bundle and mcm_bridge, and 3106 3.2.8 still uses
    // MCMActivateContainerPath(2, bundle, NO) as its path source on 27.2.1
    // (ContainerStore.resolveAppContainerPath: LS -> MHA-C2 -> identifier
    // paths -> metadata scan). Resolve the game container through it; with
    // the real container path, wq_list/wq_read can then request the
    // worse_query token for that container (the root parent is refused, which
    // is why no flag was ever learned: flags=default 0).
    if (matches.count == 0 && [EXMHA isSupported]) {
        CFAbsoluteTime mhaStart = CFAbsoluteTimeGetCurrent();
        NSString *mhaContainer = [EXMHA resolveGameContainerPath];
        EXLogSlow(@"busca do container via MHA-C2 (rota worse_query/hotd0g)", mhaStart);
        if (mhaContainer.length && EXIsApplicationContainerPath(mhaContainer)) {
            wq_log(@"EXTERNAL: container do Free Fire resolvido via MHA-C2 na rota worse_query: %@", mhaContainer);
            [matches addObject:mhaContainer];
        } else {
            wq_log(@"EXTERNAL: MHA-C2 nao resolveu o container na rota worse_query (%@)",
                   [EXMHA lastDiagnostic] ?: @"?");
        }
    }
    CFAbsoluteTime lsStart = CFAbsoluteTimeGetCurrent();
    NSArray<NSString *> *lsPaths = nil;
    if (matches.count == 0) {
        lsPaths = wq_ls_container_paths(NULL);
        // Loading the display-names database can be slow and is only needed for
        // the worse_query route (its LaunchServices store). On hotd0g (iOS 15-18 /
        // 27.3+) the direct listing fallback below works without it.
        if (lsPaths.count == 0 && wq_worse_query_available() && !wq_display_names_loaded()) {
            CFAbsoluteTime namesStart = CFAbsoluteTimeGetCurrent();
            wq_load_display_names();
            wq_log(@"EXTERNAL: wq_load_display_names levou %.0f ms", (CFAbsoluteTimeGetCurrent() - namesStart) * 1000.0);
            lsPaths = wq_ls_container_paths(NULL);
        }
        EXLogSlow(@"busca de containers (LaunchServices)", lsStart);
        for (id entry in lsPaths) {
            if (![entry isKindOfClass:NSString.class]) continue;
            if (EXPathIsGameContainer(entry)) [matches addObject:entry];
        }
    }
    NSString *listError = nil;
    if (!matches.count) {
        CFAbsoluteTime listStart = CFAbsoluteTimeGetCurrent();
        NSArray<NSString *> *names = EX_syncListDir(EXAppDataContainerParent, &listError);
        EXLogSlow(@"listagem de containers (fallback wq_list)", listStart);
        for (NSString *name in names) {
            if (!name.length) continue;
            NSString *full = [EXAppDataContainerParent stringByAppendingPathComponent:name];
            if (EXPathIsGameContainer(full)) [matches addObject:full];
        }
    }
    if (!matches.count) {
        if ([self _hotdogStatusIndicatesMissingCarrier]) {
            NSString *message = [self _hotdogCarrierMessage];
            wq_log(@"EXTERNAL: container nao localizado e o status do hotd0g indica carrier ausente -> NeedsCarrier");
            self.lastAccessDetail = message;
            if (outError) *outError = EXMakeError(EXErrorCodeNeedsCarrier, message);
            return nil;
        }
        NSString *detail = [self _failureDiagnostic];
        wq_log(@"EXTERNAL: container %@ nao localizado (indice=%lu, ls=%lu, fallback err=%@, diag=%@)",
               EXGameBundleID, (unsigned long)indexedCandidates, (unsigned long)lsPaths.count,
               listError ?: @"-", detail.length ? detail : @"-");
        NSString *message = @"Não foi possível localizar o Free Fire (com.dts.freefireth) neste aparelho. "
                            @"Verifique se o Free Fire está instalado e abra-o uma vez; depois toque em Tentar novamente.";
        if (detail.length) message = [message stringByAppendingFormat:@" Detalhe: %@", detail];
        if (outError) *outError = EXMakeError(EXErrorCodeNoContainer, message);
        return nil;
    }
    NSString *lastListError = nil;
    for (NSString *candidate in matches) {
        EX_syncGrantPath(candidate);
        NSString *verifyError = nil;
        NSArray<NSString *> *children = EX_syncListDir(candidate, &verifyError);
        if (children != nil) {
            if (indexedCandidates > 0 && [candidate isEqualToString:matches.firstObject])
                wq_log(@"EXTERNAL: container do Free Fire resolvido pelo indice do ContainerManager: %@", candidate);
            return candidate;
        }
        lastListError = verifyError;
    }
    if ([self _hotdogStatusIndicatesMissingCarrier]) {
        NSString *message = [self _hotdogCarrierMessage];
        wq_log(@"EXTERNAL: container encontrado mas sem acesso e o status do hotd0g indica carrier ausente -> NeedsCarrier");
        self.lastAccessDetail = message;
        if (outError) *outError = EXMakeError(EXErrorCodeNeedsCarrier, message);
        return nil;
    }
    NSString *detail = [self _failureDiagnostic];
    wq_log(@"EXTERNAL: container encontrado mas sem acesso (%@); diag=%@", lastListError ?: @"-", detail.length ? detail : @"-");
    NSString *message = @"O Free Fire foi encontrado, mas o EXTERNAL IOS não conseguiu acesso aos dados do jogo. "
                        @"Feche o Free Fire, confira a rota de acesso e tente novamente.";
    if (detail.length) message = [message stringByAppendingFormat:@" Detalhe: %@", detail];
    if (outError) *outError = EXMakeError(EXErrorCodeNoContainer, message);
    return nil;
}

- (nullable EXTargetCandidate *)_syncBestCandidateInPrimaryDirectory:(NSString *)primaryDir
{
    NSString *listError = nil;
    NSArray<NSString *> *names = EX_syncListDir(primaryDir, &listError);
    if (!names.count) return nil;
    // task-51: exact filename first. During apply this is asset.filename from
    // the server; on generic locate it is the current game's canonical name.
    // A different assetindexer* in the same folder must never win by score.
    NSString *wanted = EXExpectedAssetIndexerFilename(_expectedTargetFilename);
    if (wanted.length && [names containsObject:wanted]) {
        NSString *full = [primaryDir stringByAppendingPathComponent:wanted];
        struct stat st;
        if (EX_syncStatPath(full, &st) && S_ISREG(st.st_mode) && !S_ISLNK(st.st_mode)) {
            NSData *head = EX_syncReadPath(full, 16, NULL);
            NSString *detected = head ? EXFormatForLeadingBytes(head.bytes, head.length) : nil;
            EXTargetCandidate *candidate = [EXTargetCandidate new];
            candidate.path = full;
            candidate.format = detected ?: @"unknown";
            candidate.size = (unsigned long long)st.st_size;
            candidate.score = 1000000;
            candidate.componentCount = full.pathComponents.count;
            candidate.mtimeNs = EXStatMtimeNs(&st);
            wq_log(@"EXTERNAL: candidato EXATO %@ (formato detectado %@, %llu bytes)",
                   full, candidate.format, candidate.size);
            if (!detected) {
                wq_log(@"EXTERNAL: candidato exato %@ com magic nao reconhecido (informativo); aceito pelo nome exato",
                       full);
            }
            return candidate;
        }
    }
    if (wanted.length) {
        // task-72: the server asset filename is stale (game updated and renamed
        // the assetindexer, e.g. a new hash suffix). Fall back to the real
        // assetindexer* in the game avatar folder — never any other file.
        wq_log(@"EXTERNAL: assetindexer do servidor %@ ausente na pasta principal; fallback seguro por evidencia no avatar (assetindexer* atual)",
               wanted);
    }
    EXTargetCandidate *best = nil;
    for (NSString *name in names) {
        if (!EXIsAssetIndexerName(name)) continue;
        NSString *full = [primaryDir stringByAppendingPathComponent:name];
        struct stat st;
        if (!EX_syncStatPath(full, &st) || !S_ISREG(st.st_mode) || S_ISLNK(st.st_mode)) continue;
        NSData *head = EX_syncReadPath(full, 16, NULL);
        NSString *detected = head ? EXFormatForLeadingBytes(head.bytes, head.length) : nil;
        NSString *format = detected ?: @"unknown";
        if (!detected) {
            wq_log(@"EXTERNAL: candidato principal %@ com magic nao reconhecido (informativo); aceito pelo nome assetindexer", full);
        }
        EXTargetCandidate *candidate = [EXTargetCandidate new];
        candidate.path = full;
        candidate.format = format;
        candidate.size = (unsigned long long)st.st_size;
        candidate.score = EXCandidateScore(full, name, candidate.size, YES, detected != nil);
        candidate.componentCount = full.pathComponents.count;
        candidate.mtimeNs = EXStatMtimeNs(&st);
        wq_log(@"EXTERNAL: candidato principal %@ (formato detectado %@, %llu bytes, score %ld)",
               full, format, candidate.size, (long)candidate.score);
        // task-72: among assetindexer* candidates in the avatar folder, the
        // newest file is the current game file (a game update writes the new
        // name/hash; an old one may linger). Score/size only break mtime ties.
        if (!best || candidate.mtimeNs > best.mtimeNs ||
            (candidate.mtimeNs == best.mtimeNs &&
             (candidate.score > best.score ||
              (candidate.score == best.score && candidate.size > best.size)))) {
            best = candidate;
        }
    }
    if (best) {
        wq_log(@"EXTERNAL: candidato do avatar escolhido por evidencia: %@ (mtimeNs=%lld, score=%ld; esperado do servidor=%@)",
               best.path.lastPathComponent, best.mtimeNs, (long)best.score,
               _expectedTargetFilename.length ? _expectedTargetFilename : @"(nenhum)");
    }
    return best;
}

- (nullable EXTargetCandidate *)_syncScanForAssetIndexerInContainer:(NSString *)container
                                                    truncated:(BOOL *)outTruncated
{
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + EXScanDeadlineSeconds;
    NSMutableArray<NSArray *> *stack = [NSMutableArray array];
    [stack addObject:@[container, @0]];
    NSUInteger visitedDirs = 0, entriesSeen = 0, magicChecks = 0;
    BOOL truncated = NO;
    EXTargetCandidate *best = nil;
    NSString *lastListError = nil;
    NSString *wanted = EXExpectedAssetIndexerFilename(_expectedTargetFilename);
    BOOL strictExact = _expectedTargetFilename.length > 0;

    while (stack.count) {
        if (CFAbsoluteTimeGetCurrent() > deadline) { truncated = YES; break; }
        NSArray *item = stack.lastObject;
        [stack removeLastObject];
        NSString *dir = item[0];
        NSUInteger depth = [item[1] unsignedIntegerValue];
        if (visitedDirs++ >= EXScanMaxDirectories) { truncated = YES; break; }
        NSString *listError = nil;
        NSArray<NSString *> *names = EX_syncListDir(dir, &listError);
        if (!names) {
            if (listError.length) lastListError = listError;
            continue;
        }
        NSMutableArray<NSArray *> *subdirs = [NSMutableArray array];
        BOOL stop = NO;
        for (NSUInteger i = 0; i < names.count; i++) {
            if (entriesSeen >= EXScanMaxEntries) { truncated = YES; stop = YES; break; }
            entriesSeen++;
            if ((i & 0x7F) == 0 && CFAbsoluteTimeGetCurrent() > deadline) { truncated = YES; stop = YES; break; }
            NSString *name = names[i];
            if (!name.length || [name isEqualToString:@"."] || [name isEqualToString:@".."]) continue;
            NSString *full = [dir stringByAppendingPathComponent:name];
            struct stat st;
            if (!EX_syncStatPath(full, &st)) continue;
            if (S_ISLNK(st.st_mode)) continue;
            if (S_ISDIR(st.st_mode)) {
                if (depth < EXScanMaxDepth) [subdirs addObject:@[full, @(depth + 1)]];
                continue;
            }
            if (!S_ISREG(st.st_mode)) continue;
            if (!EXIsAssetIndexerName(name)) continue;
            // task-72: when the server asset.filename is stale/absent, do NOT
            // discard a renamed assetindexer*: only a valid assetindexer* name
            // can ever be considered, and if the preferred server name exists
            // it is returned immediately below (priority).
            BOOL exactMatch = strictExact && EXIsExactAssetIndexerName(name, wanted);
            if (magicChecks >= EXScanMaxMagicChecks) { truncated = YES; continue; }
            magicChecks++;
            NSData *head = EX_syncReadPath(full, 16, NULL);
            NSString *detected = head ? EXFormatForLeadingBytes(head.bytes, head.length) : nil;
            NSString *format = detected ?: @"unknown";
            if (!detected) {
                wq_log(@"EXTERNAL: candidato assetindexer %@ com magic nao reconhecido (informativo); aceito pelo nome", full);
            }
            EXTargetCandidate *candidate = [EXTargetCandidate new];
            candidate.path = full;
            candidate.format = format;
            candidate.size = (unsigned long long)st.st_size;
            candidate.score = EXCandidateScore(full, name, candidate.size, NO, detected != nil);
            candidate.componentCount = full.pathComponents.count;
            candidate.mtimeNs = EXStatMtimeNs(&st);
            wq_log(@"EXTERNAL: candidato assetindexer %@ (formato detectado %@, %llu bytes, score %ld)",
                   full, format, candidate.size, (long)candidate.score);
            if (exactMatch) {
                if (outTruncated) *outTruncated = truncated;
                wq_log(@"EXTERNAL: candidato EXATO encontrado no scan: %@", full);
                return candidate;
            }
            BOOL better = NO;
            if (!best) better = YES;
            else if (candidate.score != best.score) better = candidate.score > best.score;
            else if (candidate.mtimeNs != best.mtimeNs) better = candidate.mtimeNs > best.mtimeNs;
            else if (candidate.size != best.size) better = candidate.size > best.size;
            else better = candidate.componentCount < best.componentCount;
            if (better) {
                best = candidate;
            }
        }
        if (stop) break;
        // Highest-priority subfolder must be popped first (stack LIFO): sort
        // ascending and append in that order.
        [subdirs sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
            NSInteger pa = EXDirectoryPriority(((NSString *)a[0]).lastPathComponent);
            NSInteger pb = EXDirectoryPriority(((NSString *)b[0]).lastPathComponent);
            if (pa != pb) return pa < pb ? NSOrderedAscending : NSOrderedDescending;
            return [(NSString *)a[0] compare:(NSString *)b[0]];
        }];
        [stack addObjectsFromArray:subdirs];
    }
    if (outTruncated) *outTruncated = truncated;
    if (!best && lastListError.length) wq_log(@"EXTERNAL: ultimo erro de listagem na busca: %@", lastListError);
    return best;
}

#pragma mark - HOLOGRAMA shaders target (task-89; separate from assetindexer)

- (nullable EXTargetCandidate *)_syncBestShadersCandidateInPrimaryDirectory:(NSString *)primaryDir
{
    NSArray<NSString *> *names = EX_syncListDir(primaryDir, NULL);
    if (!names.count) return nil;
    NSString *wanted = _expectedShadersFilename.length ? _expectedShadersFilename : nil;
    EXTargetCandidate *best = nil;
    for (NSString *name in names) {
        if (!EXIsShadersName(name)) continue;
        NSString *full = [primaryDir stringByAppendingPathComponent:name];
        struct stat st;
        if (!EX_syncStatPath(full, &st) || !S_ISREG(st.st_mode) || S_ISLNK(st.st_mode)) continue;
        NSData *head = EX_syncReadPath(full, 16, NULL);
        NSString *detected = head ? EXFormatForLeadingBytes(head.bytes, head.length) : nil;
        EXTargetCandidate *candidate = [EXTargetCandidate new];
        candidate.path = full;
        candidate.format = detected ?: @"unknown";
        candidate.size = (unsigned long long)st.st_size;
        candidate.score = EXCandidateScore(full, name, candidate.size, YES, detected != nil);
        candidate.componentCount = full.pathComponents.count;
        candidate.mtimeNs = EXStatMtimeNs(&st);
        wq_log(@"EXTERNAL: candidato shaders %@ (formato detectado %@, %llu bytes)",
               full, candidate.format, candidate.size);
        if (wanted.length && [name isEqualToString:wanted]) {
            return candidate;
        }
        if (!best || candidate.mtimeNs > best.mtimeNs ||
            (candidate.mtimeNs == best.mtimeNs &&
             (candidate.score > best.score || (candidate.score == best.score && candidate.size > best.size)))) {
            best = candidate;
        }
    }
    return best;
}

- (nullable EXTargetCandidate *)_syncScanForShadersInContainer:(NSString *)container
                                                       truncated:(BOOL *)outTruncated
{
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + EXScanDeadlineSeconds;
    NSMutableArray<NSArray *> *stack = [NSMutableArray array];
    [stack addObject:@[container, @0]];
    NSUInteger visitedDirs = 0, entriesSeen = 0;
    BOOL truncated = NO;
    EXTargetCandidate *best = nil;
    NSString *wanted = _expectedShadersFilename.length ? _expectedShadersFilename : nil;
    while (stack.count) {
        if (CFAbsoluteTimeGetCurrent() > deadline) { truncated = YES; break; }
        NSArray *item = stack.lastObject;
        [stack removeLastObject];
        NSString *dir = item[0];
        NSUInteger depth = [item[1] unsignedIntegerValue];
        if (visitedDirs++ >= EXScanMaxDirectories) { truncated = YES; break; }
        NSArray<NSString *> *names = EX_syncListDir(dir, NULL);
        if (!names) continue;
        NSMutableArray<NSArray *> *subdirs = [NSMutableArray array];
        BOOL stop = NO;
        for (NSUInteger i = 0; i < names.count; i++) {
            if (entriesSeen >= EXScanMaxEntries) { truncated = YES; stop = YES; break; }
            entriesSeen++;
            if ((i & 0x7F) == 0 && CFAbsoluteTimeGetCurrent() > deadline) { truncated = YES; stop = YES; break; }
            NSString *name = names[i];
            if (!name.length || [name isEqualToString:@"."] || [name isEqualToString:@".."]) continue;
            NSString *full = [dir stringByAppendingPathComponent:name];
            struct stat st;
            if (!EX_syncStatPath(full, &st) || S_ISLNK(st.st_mode)) continue;
            if (S_ISDIR(st.st_mode)) {
                if (depth < EXScanMaxDepth) [subdirs addObject:@[full, @(depth + 1)]];
                continue;
            }
            if (!S_ISREG(st.st_mode) || !EXIsShadersName(name)) continue;
            NSData *head = EX_syncReadPath(full, 16, NULL);
            NSString *detected = head ? EXFormatForLeadingBytes(head.bytes, head.length) : nil;
            EXTargetCandidate *candidate = [EXTargetCandidate new];
            candidate.path = full;
            candidate.format = detected ?: @"unknown";
            candidate.size = (unsigned long long)st.st_size;
            candidate.score = EXCandidateScore(full, name, candidate.size, NO, detected != nil);
            candidate.componentCount = full.pathComponents.count;
            candidate.mtimeNs = EXStatMtimeNs(&st);
            wq_log(@"EXTERNAL: candidato shaders %@ (formato detectado %@, %llu bytes)",
                   full, candidate.format, candidate.size);
            if (wanted.length && [name isEqualToString:wanted]) {
                if (outTruncated) *outTruncated = truncated;
                return candidate;
            }
            BOOL better = !best ||
                candidate.score > best.score ||
                (candidate.score == best.score && candidate.mtimeNs > best.mtimeNs) ||
                (candidate.score == best.score && candidate.mtimeNs == best.mtimeNs && candidate.size > best.size);
            if (better) best = candidate;
        }
        if (stop) break;
        [subdirs sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
            NSInteger pa = EXDirectoryPriority(((NSString *)a[0]).lastPathComponent);
            NSInteger pb = EXDirectoryPriority(((NSString *)b[0]).lastPathComponent);
            if (pa != pb) return pa < pb ? NSOrderedAscending : NSOrderedDescending;
            return [(NSString *)a[0] compare:(NSString *)b[0]];
        }];
        [stack addObjectsFromArray:subdirs];
    }
    if (outTruncated) *outTruncated = truncated;
    return best;
}

- (BOOL)_syncLocateShadersTargetInContainer:(NSString *)container
                                     target:(NSString *_Nullable *_Nullable)outTarget
                                     format:(NSString *_Nullable *_Nullable)outFormat
                                      error:(NSError *_Nullable *_Nullable)outError
{
    NSString *primaryDir = [container stringByAppendingPathComponent:EXPrimaryTargetRelativeDirectory];
    EX_syncGrantPath(primaryDir);
    EXTargetCandidate *best = [self _syncBestShadersCandidateInPrimaryDirectory:primaryDir];
    if (!best) {
        BOOL truncated = NO;
        best = [self _syncScanForShadersInContainer:container truncated:&truncated];
        if (!best) {
            NSString *expected = _expectedShadersFilename.length ? _expectedShadersFilename : EXCanonicalShadersFilename;
            NSString *message = [NSString stringWithFormat:
                @"O arquivo de shaders do HOLOGRAMA ARMAS (shaders.*, esperado: %@) não foi encontrado no avatar/contentcache do Free Fire. "
                 "Nada foi alterado no jogo. Abra o Free Fire até a tela inicial e tente novamente.",
                expected];
            wq_log(@"EXTERNAL: alvo shaders nao encontrado (esperado=%@, truncado=%d)", expected, truncated ? 1 : 0);
            if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound, message);
            return NO;
        }
    }
    if (outTarget) *outTarget = best.path;
    if (outFormat) *outFormat = best.format ?: @"unknown";
    return YES;
}

- (BOOL)_syncPrepareShadersAccessWithContainer:(NSString *_Nullable *_Nullable)outContainer
                                         target:(NSString *_Nullable *_Nullable)outTarget
                                         format:(NSString *_Nullable *_Nullable)outFormat
                                          error:(NSError *_Nullable *_Nullable)outError
{
    if (_cachedShadersContainerPath.length && _cachedShadersTargetPath.length) {
        struct stat cst, tst;
        BOOL ok = EX_syncStatPath(_cachedShadersContainerPath, &cst) && S_ISDIR(cst.st_mode) &&
                  EX_syncStatPath(_cachedShadersTargetPath, &tst) && S_ISREG(tst.st_mode) &&
                  EXIsShadersName(_cachedShadersTargetPath.lastPathComponent);
        if (ok && _expectedShadersFilename.length &&
            ![_cachedShadersTargetPath.lastPathComponent isEqualToString:_expectedShadersFilename]) {
            ok = NO;
        }
        if (ok) {
            if (outContainer) *outContainer = _cachedShadersContainerPath;
            if (outTarget) *outTarget = _cachedShadersTargetPath;
            if (outFormat) {
                NSData *head = EX_syncReadPath(_cachedShadersTargetPath, 16, NULL);
                *outFormat = head ? (EXFormatForLeadingBytes(head.bytes, head.length) ?: @"unknown") : @"unknown";
            }
            return YES;
        }
        _cachedShadersContainerPath = nil;
        _cachedShadersTargetPath = nil;
    }
    NSString *container = _cachedContainerPath;
    struct stat cst;
    if (!container.length || !EX_syncStatPath(container, &cst) || !S_ISDIR(cst.st_mode)) {
        // Resolve routes/container through the existing HS prepare (it never
        // changes bytes); the shaders locate then runs in the same container.
        NSError *containerError = nil;
        NSString *fresh = nil;
        if (![self _syncPrepareAccessWithContainer:&fresh target:NULL format:NULL error:&containerError] ||
            !fresh.length) {
            if (outError) *outError = containerError ?: EXMakeError(EXErrorCodeNoContainer,
                @"Não foi possível localizar o Free Fire para acessar os shaders do HOLOGRAMA ARMAS.");
            return NO;
        }
        container = fresh;
    }
    NSError *locateError = nil;
    NSString *target = nil, *format = nil;
    if (![self _syncLocateShadersTargetInContainer:container target:&target format:&format error:&locateError]) {
        if (outError) *outError = locateError ?: EXMakeError(EXErrorCodeTargetNotFound,
            @"O arquivo de shaders (shaders.*) do Free Fire não foi encontrado. Nada foi alterado.");
        return NO;
    }
    _cachedShadersContainerPath = container;
    _cachedShadersTargetPath = target;
    wq_log(@"EXTERNAL: alvo shaders pronto: %@ (formato detectado %@)", target, format ?: @"unknown");
    if (outContainer) *outContainer = container;
    if (outTarget) *outTarget = target;
    if (outFormat) *outFormat = format;
    return YES;
}

- (BOOL)_syncLocateTargetInContainer:(NSString *)container
                              target:(NSString *_Nullable *_Nullable)outTarget
                              format:(NSString *_Nullable *_Nullable)outFormat
                               error:(NSError *_Nullable *_Nullable)outError
{
    // Primary path confirmed by the game layout on iOS:
    // <container>/Documents/contentcache/Compulsory/ios/gameassetbundles/avatar/assetindexer*
    NSString *primaryDir = [container stringByAppendingPathComponent:EXPrimaryTargetRelativeDirectory];
    EX_syncGrantPath(primaryDir);
    EXTargetCandidate *best = [self _syncBestCandidateInPrimaryDirectory:primaryDir];
    if (!best) {
        BOOL truncated = NO;
        best = [self _syncScanForAssetIndexerInContainer:container truncated:&truncated];
        if (!best) {
            NSString *message;
            if (_expectedTargetFilename.length) {
                message = [NSString stringWithFormat:
                    @"Não foi encontrado nenhum arquivo assetindexer* válido no avatar do jogo "
                     "(o servidor ainda aponta para %@; o Free Fire pode ter atualizado o nome). "
                     "Abra o Free Fire até a tela inicial e tente novamente.",
                    _expectedTargetFilename];
            } else if (truncated) {
                message = @"A busca pelo assetindexer do Free Fire demorou demais e foi interrompida. "
                          @"Feche o Free Fire e tente novamente.";
            } else {
                message = @"O container do Free Fire foi localizado, mas o arquivo assetindexer não foi encontrado. "
                          @"Abra o Free Fire até a tela inicial e tente novamente.";
            }
            wq_log(@"EXTERNAL: assetindexer nao encontrado em %@ (truncated=%d, esperado=%@)",
                   container, truncated, _expectedTargetFilename.length ? _expectedTargetFilename : @"(heuristica)");
            if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound, message);
            return NO;
        }
    }
    if (best && !EXIsAssetIndexerName(best.path.lastPathComponent)) {
        // Defensivo: o fallback nunca pode escolher um arquivo que não seja
        // assetindexer* (o nome original do jogo é preservado; nunca renomear).
        wq_log(@"EXTERNAL: alvo escolhido %@ nao e um assetindexer*; abortando",
               best.path.lastPathComponent ?: @"?");
        if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound,
            @"O arquivo atual do assetindexer não pôde ser identificado com segurança. Nada foi alterado.");
        return NO;
    }
    if (best && _expectedTargetFilename.length &&
        !EXIsExactAssetIndexerName(best.path.lastPathComponent, _expectedTargetFilename)) {
        // task-72: o nome exato do servidor está desatualizado (jogo atualizou
        // e renomeou o assetindexer) — usamos o assetindexer* atual encontrado
        // por evidência no avatar, preservando o nome original; NUNCA renomear
        // o arquivo do jogo para o nome do servidor.
        wq_log(@"EXTERNAL: filename do servidor %@ ausente; fallback seguro escolheu o assetindexer atual %@ (nome original preservado)",
               _expectedTargetFilename, best.path.lastPathComponent ?: @"?");
    }
    wq_log(@"EXTERNAL: alvo escolhido %@ (formato %@, %llu bytes, score %ld)",
           best.path, best.format, best.size, (long)best.score);
    if (outTarget) *outTarget = best.path;
    if (outFormat) *outFormat = best.format;
    return YES;
}

- (BOOL)_syncCachedTargetIsValid:(NSString *_Nullable *_Nullable)outContainer
                          target:(NSString *_Nullable *_Nullable)outTarget
                          format:(NSString *_Nullable *_Nullable)outFormat
{
    if (!_cachedContainerPath.length || !_cachedTargetPath.length) return NO;
    struct stat cst, tst;
    if (!EX_syncStatPath(_cachedContainerPath, &cst) || !S_ISDIR(cst.st_mode)) return NO;
    if (!EX_syncStatPath(_cachedTargetPath, &tst) || !S_ISREG(tst.st_mode)) return NO;
    if (_expectedTargetFilename.length &&
        !EXIsExactAssetIndexerName(_cachedTargetPath.lastPathComponent, _expectedTargetFilename)) {
        wq_log(@"EXTERNAL: alvo em cache %@ nao e o assetindexer exato esperado (%@); localizando novamente",
               _cachedTargetPath.lastPathComponent ?: @"?", _expectedTargetFilename);
        return NO;
    }
    NSData *head = EX_syncReadPath(_cachedTargetPath, 16, NULL);
    NSString *format = head ? EXFormatForLeadingBytes(head.bytes, head.length) : nil;
    if (outContainer) *outContainer = _cachedContainerPath;
    if (outTarget) *outTarget = _cachedTargetPath;
    if (outFormat) *outFormat = format ?: @"unknown";
    return YES;
}

- (BOOL)_syncPrepareAccessWithContainer:(NSString *_Nullable *_Nullable)outContainer
                                 target:(NSString *_Nullable *_Nullable)outTarget
                                 format:(NSString *_Nullable *_Nullable)outFormat
                                  error:(NSError *_Nullable *_Nullable)outError
{
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion < 15) {
        self.lastAccessDetail = @"Este aparelho precisa de iOS 15 ou superior.";
        if (outError) *outError = EXMakeError(EXErrorCodeUnsupportedIOS, @"O EXTERNAL IOS requer iOS 15 ou superior.");
        return NO;
    }
    if ([self _syncCachedTargetIsValid:outContainer target:outTarget format:outFormat]) {
        NSString *filename = [_cachedTargetPath lastPathComponent];
        NSString *format = outFormat ? *outFormat : nil;
        self.lastAccessDetail = [NSString stringWithFormat:@"Free Fire localizado · rota %@ · %@ (%@)",
                                 [self _routeName], filename ?: @"assetindexer", EXFormatDisplay(format)];
        return YES;
    }
    _cachedContainerPath = nil;
    _cachedTargetPath = nil;

    if (NSThread.isMainThread) {
        wq_log(@"EXTERNAL: AVISO prepareAccess chamado na main thread (deveria estar na workQueue)");
    }
    CFAbsoluteTime prepareStart = CFAbsoluteTimeGetCurrent();
    // No-op by default: wq_health_run would prompt WQ's "Scan all files?" alert.
    [self _syncRunHealthIfNeeded];
    // The WQ UI only allows a route that exists; normalise an impossible
    // "worse_query only" preference so hotd0g can still be attempted.
    if (wq_access_route() == WQAccessRouteWorseQueryOnly && !wq_worse_query_available()) {
        wq_set_access_route(WQAccessRouteAuto);
    }
    // ---- Kernel route (iOS 17.0–17.7.x / 18.0–18.7.1) --------------------
    // Explicit confirmation only. While the route is supported but not active,
    // report NeedsKernel and DO NOT run the chain: the Home banner + risk alert
    // call EXSession -activateKernelAccessWithCompletion: for that. After a
    // failure the app falls through to the original hotd0g flow below.
    if ([EXKernelExploit isSupported]) {
        EXKernelState kernelState = [EXKernelExploit state];
        if (kernelState == EXKernelStateActive) {
            // A "limited" verdict (or an unexpected failure) can leave the
            // kernel R/W established without POSIX access to the game
            // container. Probe it before using the kernel I/O path: if the
            // container is not visible, mark the route failed and fall through
            // to the normal hotd0g fallback below.
            CFAbsoluteTime kernelProbeStart = CFAbsoluteTimeGetCurrent();
            NSString *kernelContainer = [EXKernelExploit findGameContainerPath];
            EXLogSlow(@"verificacao do container via kernel/POSIX", kernelProbeStart);
            if (kernelContainer.length) {
                wq_log(@"EXTERNAL: prepareAccess via rota kernel (verdict=%ld, iOS %@)",
                       (long)[EXKernelExploit verdict], [EXKernelExploit osVersionText]);
            } else {
                [EXKernelExploit noteFallbackWithDiagnostic:
                    @"O kernel ficou ativo, mas o container do Free Fire não ficou acessível por POSIX; usando a rota hotd0g."];
                wq_log(@"EXTERNAL: kernel sem acesso POSIX ao container -> fallback hotd0g");
            }
        } else if (kernelState == EXKernelStateFailed) {
            wq_log(@"EXTERNAL: rota kernel falhou nesta abertura; usando fallback hotd0g (%@)", [EXKernelExploit lastDiagnostic] ?: @"?");
        } else {
            NSString *detail = [NSString stringWithFormat:
                @"O iOS %@ suporta a rota kernel (17.0–17.7.x e 18.0–18.7.1). Toque em “Ativar acesso kernel”: o exploit pode travar ou reiniciar o aparelho se falhar.",
                [EXKernelExploit osVersionText]];
            self.lastAccessDetail = detail;
            wq_log(@"EXTERNAL: rota kernel disponivel, aguardando confirmacao explicita (estado=%ld)", (long)kernelState);
            if (outError) *outError = EXMakeError(EXErrorCodeNeedsKernel, detail);
            return NO;
        }
    }
    // ---- bad_query route (iOS 26.0–26.6.1; automatic, no user unlock) ----
    // The 3105 probe is a bad_query grant on the App Data root. If it fails we
    // just fall through to the pre-existing worse_query / hotd0g flow.
    if ([EXBadQuery isSupported] && [EXBadQuery state] != EXBadQueryStateFailed) {
        if ([EXBadQuery state] == EXBadQueryStateIdle) {
            CFAbsoluteTime probeStart = CFAbsoluteTimeGetCurrent();
            BOOL ok = [EXBadQuery probe];
            wq_log(@"EXTERNAL: bad_query probe %@ em %.0f ms (%@)", ok ? @"OK" : @"FALHOU",
                   (CFAbsoluteTimeGetCurrent() - probeStart) * 1000.0, [EXBadQuery lastDiagnostic] ?: @"?");
            if (!ok) {
                // probe() records its own reason; mark the route failed here as
                // well so the fallback below is deterministic (worse_query/hotd0g).
                [EXBadQuery noteFailedWithDiagnostic:[EXBadQuery lastDiagnostic] ?: @"bad_query probe falhou."];
            }
        }
        if ([EXBadQuery isActive]) {
            wq_log(@"EXTERNAL: prepareAccess via rota bad_query (iOS %@)", [EXDeviceInfo currentDevice].osVersion ?: @"?");
        } else {
            wq_log(@"EXTERNAL: bad_query indisponivel; fallback para a rota existente");
        }
    }
    // task-40: if the earlier probe failed but MHA-C2 can now resolve the game
    // container (transient MCM refusal), recover without a relaunch. The
    // `![EXMHA isActive]` guard prevents a loop when a discovery failure
    // already used MHA-C2 (then a recursive prepare must not set Active again).
    if ([EXBadQuery isSupported] && [EXBadQuery state] == EXBadQueryStateFailed &&
        [EXMHA isSupported] && ![EXMHA isActive]) {
        if ([EXBadQuery tryActivateViaMHAWithReason:@"probe anterior falhou; MHA-C2 resolveu depois"]) {
            wq_log(@"EXTERNAL: bad_query recuperado via MHA-C2 apos probe falho (%@)",
                   [EXBadQuery lastDiagnostic] ?: @"?");
        }
    }
    if (self.needsHotdogCarrier) {
        NSString *message = [self _hotdogCarrierMessage];
        EXDeviceInfo *device = [EXDeviceInfo currentDevice];
        self.lastAccessDetail = message;
        wq_log(@"EXTERNAL: acesso exige carrier hotd0g (iOS %@) apos %.0f ms; probeReady=%d carrierCached=%d status=%@ identity=%@ assinatura=%@",
               device.osVersion, (CFAbsoluteTimeGetCurrent() - prepareStart) * 1000.0,
               [EXDeviceInfo hotdogCarrierProbeReady] ? 1 : 0, [EXDeviceInfo hotdogHasCarrierCached] ? 1 : 0,
               wq_hotdog_status() ?: @"unknown", wq_hotdog_identity_problem() ?: @"ok",
               device.signatureSummary ?: @"?");
        wq_log(@"EXTERNAL: diagnostico hotd0g: %@", device.hotdogDiagnosticText ?: @"?");
        if (outError) *outError = EXMakeError(EXErrorCodeNeedsCarrier, message);
        return NO;
    }

    CFAbsoluteTime containerStart = CFAbsoluteTimeGetCurrent();
    NSError *containerError = nil;
    NSString *container = [self _syncLocateContainerWithError:&containerError];
    EXLogSlow(@"localizacao do container", containerStart);
    if (!container.length) {
        if ([EXBadQuery isActive]) {
            // bad_query probe passed but neither MHA-C2 nor POSIX/metadata
            // could find the game container: fall back to worse_query/hotd0g
            // immediately instead of leaving the user stuck on NoContainer.
            [EXBadQuery noteFailedWithDiagnostic:[NSString stringWithFormat:
                @"bad_query ativo, mas o container não foi localizado (MHA-C2: %@); usando a rota alternativa.",
                [EXMHA lastDiagnostic] ?: @"?"]];
            wq_log(@"EXTERNAL: bad_query sem container -> fallback para worse_query/hotd0g");
            return [self _syncPrepareAccessWithContainer:outContainer target:outTarget format:outFormat error:outError];
        }
        self.lastAccessDetail = @"Não foi possível localizar o container do Free Fire (com.dts.freefireth).";
        wq_log(@"EXTERNAL: prepareAccess falhou (container) em %.0f ms", (CFAbsoluteTimeGetCurrent() - prepareStart) * 1000.0);
        if (outError) *outError = containerError ?: EXMakeError(EXErrorCodeNoContainer,
            @"Não foi possível localizar o Free Fire neste aparelho. Abra o Free Fire uma vez e tente novamente.");
        return NO;
    }
    CFAbsoluteTime targetStart = CFAbsoluteTimeGetCurrent();
    NSError *targetError = nil;
    NSString *target = nil;
    NSString *format = nil;
    if (![self _syncLocateTargetInContainer:container target:&target format:&format error:&targetError]) {
        if ([EXKernelExploit isActive]) {
            // Kernel route active but the assetindexer is not reachable through
            // POSIX (limited escape): fall back to hotd0g once.
            [EXKernelExploit noteFallbackWithDiagnostic:
                @"O kernel ficou ativo, mas o assetindexer não foi localizado por POSIX; usando a rota hotd0g."];
            wq_log(@"EXTERNAL: kernel ativo sem assetindexer via POSIX -> fallback hotd0g");
            return [self _syncPrepareAccessWithContainer:outContainer target:outTarget format:outFormat error:outError];
        }
        if ([EXBadQuery isActive]) {
            [EXBadQuery noteFailedWithDiagnostic:
                @"bad_query ativo, mas o assetindexer não foi localizado (POSIX/MHA-C2); usando a rota alternativa."];
            wq_log(@"EXTERNAL: bad_query sem assetindexer -> fallback para worse_query/hotd0g");
            return [self _syncPrepareAccessWithContainer:outContainer target:outTarget format:outFormat error:outError];
        }
        self.lastAccessDetail = @"Container do Free Fire localizado, mas o assetindexer não foi encontrado. "
                                @"Abra o Free Fire até a tela inicial e tente novamente.";
        wq_log(@"EXTERNAL: prepareAccess falhou (assetindexer) em %.0f ms", (CFAbsoluteTimeGetCurrent() - prepareStart) * 1000.0);
        if (outError) *outError = targetError ?: EXMakeError(EXErrorCodeTargetNotFound,
            @"O arquivo assetindexer do Free Fire não foi encontrado. Abra o Free Fire e tente novamente.");
        return NO;
    }
    EXLogSlow(@"localizacao do assetindexer", targetStart);
    _cachedContainerPath = container;
    _cachedTargetPath = target;
    self.lastAccessDetail = [NSString stringWithFormat:@"Free Fire localizado · rota %@ · %@ (%@)",
                             [self _routeName], target.lastPathComponent ?: @"assetindexer", EXFormatDisplay(format)];
    wq_log(@"EXTERNAL: prepareAccess pronto em %.0f ms (rota %@, alvo %@, formato detectado %@)",
           (CFAbsoluteTimeGetCurrent() - prepareStart) * 1000.0, [self _routeName], target.lastPathComponent ?: @"assetindexer", format ?: @"unknown");
    if (outContainer) *outContainer = container;
    if (outTarget) *outTarget = target;
    if (outFormat) *outFormat = format;
    return YES;
}

#pragma mark Access public API

- (void)prepareAccessWithCompletion:(void (^)(BOOL ready, NSError *_Nullable error))completion
{
    if (!completion) return;
    dispatch_async(self.workQueue, ^{
        NSError *error = nil;
        BOOL ready = [self _syncPrepareAccessWithContainer:NULL target:NULL format:NULL error:&error];
        if (!ready) {
            wq_log(@"EXTERNAL: prepareAccess terminou com falha (codigo %ld): %@", (long)error.code,
                   error.localizedDescription ?: @"?");
        } else {
            // task-39: baseline backup on the first Ready access, BEFORE any
            // toggle can call _syncApplyFunction. Both the cached-target path
            // and the freshly located target path end here, so the baseline is
            // guaranteed for either. A failure here NEVER turns ready into NO:
            // it is logged + kept in lastBaselineDiagnostic and the apply
            // retries the backup before writing. Runs on self.workQueue, never
            // on the main thread; a no-op on the simulator.
            //
            // The baseline is ENQUEUED on this serial workQueue BEFORE the
            // completion is delivered: it runs immediately after this block,
            // and any apply/restore/reconcile work queued after Ready is FIFO
            // behind it. That keeps the 30 s Session prepare watchdog from
            // covering the baseline I/O (a slow/large assetindexer can no
            // longer cause "prepare timed out" before a valid baseline) while
            // still guaranteeing the baseline happens before any toggle write.
            NSString *baselineTarget = [_cachedTargetPath copy];
            NSString *baselineContainer = [_cachedContainerPath copy];
            dispatch_async(self.workQueue, ^{
                CFAbsoluteTime baselineStart = CFAbsoluteTimeGetCurrent();
                NSError *baselineError = nil;
                BOOL baselineOK = [self _syncEnsureBaselineBackupForTarget:baselineTarget error:&baselineError];
                NSTimeInterval baselineMs = (CFAbsoluteTimeGetCurrent() - baselineStart) * 1000.0;
                if (baselineOK) {
                    wq_log(@"EXTERNAL: baseline backup do primeiro acesso garantido em %.0f ms (%@)",
                           baselineMs, self.lastBaselineDiagnostic ?: @"ok");
                } else {
                    wq_log(@"EXTERNAL: baseline backup pendente em %.0f ms; acesso continua pronto e o apply tentara de novo (%@)",
                           baselineMs, baselineError.localizedDescription ?: self.lastBaselineDiagnostic ?: @"?");
                }
                // task-89: also snapshot the SHADERS original for HOLOGRAMA
                // ARMAS in its own backup-shaders dir, when present. Best effort:
                // a missing shader file never turns Ready into NO (the shader
                // apply will surface a clear error and touch nothing).
                NSString *shaderTarget = nil;
                NSError *shaderLocateError = nil;
                NSString *previousShaderExpected = _expectedShadersFilename;
                _expectedShadersFilename = nil;
                BOOL shaderLocated = [self _syncPrepareShadersAccessWithContainer:NULL target:&shaderTarget
                                                                           format:NULL error:&shaderLocateError];
                _expectedShadersFilename = previousShaderExpected;
                if (shaderLocated && shaderTarget.length) {
                    NSError *shaderBaselineError = nil;
                    BOOL shaderBaselineOK = [self _syncEnsureShadersBaselineBackupForTarget:shaderTarget
                                                                                   error:&shaderBaselineError];
                    wq_log(@"EXTERNAL: baseline shaders%@ (%@)", shaderBaselineOK ? @" ok" : @" pendente",
                           shaderBaselineOK ? (shaderTarget.lastPathComponent ?: @"?")
                                            : (shaderBaselineError.localizedDescription ?: @"?"));
                } else {
                    wq_log(@"EXTERNAL: baseline shaders adiado; alvo shaders ainda nao localizado (%@)",
                           shaderLocateError.localizedDescription ?: @"?");
                }
                // task-39: after the assetindexer baseline, schedule the full
                // container backup on its own background queue (never on the
                // main thread and never blocking prepare/apply; see
                // _startContainerBackupIfNeededForContainer:...).
                [self _startContainerBackupIfNeededForContainer:baselineContainer
                                                      targetPath:baselineTarget
                                                    baselineReady:baselineOK];
            });
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(ready, error); });
    });
}

- (BOOL)setHotdogCarrierURL:(NSURL *)url
{
    if (!url) return NO;
    BOOL saved = wq_hotdog_set_carrier_url(url);
    if (saved) {
        // A new carrier invalidates the cached target/access (the next
        // prepare resolves it again with the fresh grant chain).
        _cachedContainerPath = nil;
        _cachedTargetPath = nil;
        // Critical: the background probe may have finished BEFORE the picker
        // with carrier=NO; update its cache or needsHotdogCarrier would keep
        // returning YES and the hotd0g route would fail even after a valid
        // folder was chosen.
        [EXDeviceInfo noteHotdogCarrierSaved];
        wq_log(@"EXTERNAL: carrier hotd0g salvo (pasta %@); hasCarrier=%d status=%@ identity=%@ assinatura=%@",
               url.lastPathComponent ?: @"?", wq_hotdog_has_carrier() ? 1 : 0,
               wq_hotdog_status() ?: @"unknown", wq_hotdog_identity_problem() ?: @"ok",
               [EXDeviceInfo currentDevice].signatureSummary ?: @"?");
    } else {
        wq_log(@"EXTERNAL: nao foi possivel salvar o carrier hotd0g (pasta %@); status=%@ assinatura=%@",
               url.lastPathComponent ?: @"?", wq_hotdog_status() ?: @"unknown",
               [EXDeviceInfo currentDevice].signatureSummary ?: @"?");
    }
    return saved;
}

- (void)_presentCarrierPickerFromViewController:(UIViewController *)viewController
                                      completion:(void (^)(BOOL saved, NSError *_Nullable error))completion
                                         attempt:(NSUInteger)attempt
{
    void (^done)(BOOL, NSError *) = [completion copy];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!done) return;
        if (!viewController || viewController.view.window == nil) {
            if (attempt == 0) {
                // A tab transition can briefly detach the view; retry once.
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [self _presentCarrierPickerFromViewController:viewController completion:done attempt:1];
                });
                return;
            }
            wq_log(@"EXTERNAL: seletor de pasta hotd0g nao abriu (view sem window)");
            done(NO, EXMakeError(EXErrorCodeNeedsCarrier,
                @"Não foi possível abrir o seletor de pasta agora. Tente novamente pelo botão “Configurar acesso hotd0g” na tela Início ou na Conta."));
            return;
        }
        if (gEXCarrierPicker != nil) {
            done(NO, EXMakeError(EXErrorCodeBusy, @"Já existe uma seleção de pasta aberta."));
            return;
        }
        if (viewController.presentedViewController != nil) {
            wq_log(@"EXTERNAL: seletor de pasta hotd0g adiado (outra tela modal aberta)");
            done(NO, EXMakeError(EXErrorCodeBusy, @"Feche a janela aberta e toque em “Configurar acesso hotd0g” novamente."));
            return;
        }
        EXCarrierPickerDelegate *delegate = [EXCarrierPickerDelegate new];
        gEXCarrierPicker = delegate;
        delegate.completion = done;
        void (^pickerFailed)(NSException *) = ^(NSException *exception) {
            gEXCarrierPicker = nil;
            BOOL internal = [exception.name isEqualToString:NSInternalInconsistencyException];
            wq_log(@"EXTERNAL: seletor de pasta hotd0g falhou (%@): %@ — %@",
                   exception.name ?: @"NSException", exception.reason ?: @"?",
                   internal ? @"signer forçou import-copy (asCopy/folder import); upstream #122" : @"exceção do UIDocumentPicker");
            NSString *detail = [NSString stringWithFormat:@"%@ — %@", exception.name ?: @"NSException",
                                exception.reason ?: @"sem detalhe"];
            NSString *message = [NSString stringWithFormat:
                @"O seletor de pasta do hotd0g não pôde abrir neste aparelho: o signer força import-copy (asCopy) e o iOS 27 recusa escolher a pasta do carrier (upstream #122). "
                 "Use o EXTERNAL-IOS-trollstore.tipa no TrollStore ou um signer que preserve o bundle/application-identifier (no Signulous, ative “Match provisioning identifier”); "
                 "depois escolha a pasta em “No Meu iPhone”. "
                 "Detalhe: %@", detail];
            done(NO, EXMakeError(EXErrorCodeNeedsCarrier, message));
        };
        // task-60: on iOS 27 some signers force the folder import to be a copy
        // (asCopy=YES internally); UIDocumentPicker initForOpeningContentTypes:
        // asCopy:NO then raises NSInternalInconsistencyException and the picker
        // never opens. Catch it (upstream #122) instead of crashing, clear the
        // in-flight picker and surface the actionable error to the caller's
        // alert ("Não foi possível configurar o acesso hotd0g").
        @try {
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
                initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO];
            picker.delegate = delegate;
            picker.allowsMultipleSelection = NO;
            picker.modalPresentationStyle = UIModalPresentationFormSheet;
            wq_log(@"EXTERNAL: abrindo seletor de pasta hotd0g (tela %@)", NSStringFromClass(viewController.class));
            [viewController presentViewController:picker animated:YES completion:nil];
        } @catch (NSException *exception) {
            // NSInternalInconsistencyException is the exception NAME (checked
            // inside pickerFailed); the catch class is NSException.
            pickerFailed(exception);
        }
    });
}

- (void)presentCarrierPickerFromViewController:(UIViewController *)viewController
                                    completion:(void (^)(BOOL saved, NSError *_Nullable error))completion
{
    [self _presentCarrierPickerFromViewController:viewController completion:completion attempt:0];
}

- (void)locateTargetWithCompletion:(void (^)(NSString *_Nullable containerPath,
                                              NSString *_Nullable targetPath,
                                              NSError *_Nullable error))completion
{
    if (!completion) return;
    dispatch_async(self.workQueue, ^{
        NSString *container = nil, *target = nil, *format = nil;
        NSError *error = nil;
        BOOL ok = [self _syncPrepareAccessWithContainer:&container target:&target format:&format error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(ok ? container : nil, ok ? target : nil, error);
        });
    });
}

#pragma mark Local state

- (EXLocalApplyState *)_syncLoadLocalStateWithError:(NSError *_Nullable *_Nullable)outError
{
    EXLocalApplyState *state = [EXLocalApplyState new];
    state.state = EXAppliedStateUnknown;
    NSString *backupDir = [EXInjector backupDirectoryPath];
    if (!backupDir.length) {
        state.state = EXAppliedStateNoBackup;
        return state;
    }
    BOOL metaFileExists = NO;
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, &metaFileExists);
    if (!meta) {
        state.state = EXAppliedStateNoBackup;
        if (metaFileExists) {
            // metadata.json exists but is unreadable/invalid: the backup
            // cannot be trusted.
            state.state = EXAppliedStateDivergent;
            state.backupExists = [NSFileManager.defaultManager fileExistsAtPath:EXOriginalPath(backupDir)];
            if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
                @"O backup local do jogo está corrompido ou incompleto (metadados inválidos).");
        }
        return state;
    }
    if (!EXMetadataIsValid(meta)) {
        state.state = EXAppliedStateDivergent;
        state.backupExists = [NSFileManager.defaultManager fileExistsAtPath:EXOriginalPath(backupDir)];
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup local do jogo está corrompido ou incompleto (metadados inválidos).");
        return state;
    }
    // task-72: restore/check the ORIGINAL path/name (schema 2
    // original_path/original_filename; legacy metadata falls back to
    // target_path, which was the original path). local.targetPath is therefore
    // the original file the backup belongs to, not the server asset.filename.
    NSString *targetPath = EXMetaOriginalPath(meta) ?: EXMetaTargetPath(meta);
    NSString *format = EXMetaFormat(meta);
    NSString *originalSha = EXMetaOriginalSha1Hex(meta);
    unsigned long long originalSize = EXMetaOriginalSize(meta);
    state.targetPath = targetPath;
    state.originalPath = targetPath;
    state.originalFilename = EXMetaOriginalFilename(meta) ?: targetPath.lastPathComponent;
    state.format = format;
    state.originalSha1Hex = originalSha;
    state.appliedSha1Hex = EXMetaAppliedSha1Hex(meta);
    state.appliedFunctionID = [meta[@"applied_function_id"] isKindOfClass:NSString.class] ? meta[@"applied_function_id"] : nil;
    state.appliedFunctionName = [meta[@"applied_function_name"] isKindOfClass:NSString.class] ? meta[@"applied_function_name"] : nil;
    state.backupExists = [NSFileManager.defaultManager fileExistsAtPath:EXOriginalPath(backupDir)];

    // Verify the stored original backup first.
    NSData *originalData = [NSData dataWithContentsOfFile:EXOriginalPath(backupDir)];
    if (!originalData.length || originalData.length != originalSize ||
        !EXDigestsEqual(EXSHA1HexString(originalData), originalSha)) {
        state.state = EXAppliedStateDivergent;
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup local do arquivo original está corrompido ou não confere com o registro. Nada foi alterado.");
        return state;
    }

    struct stat st;
    if (!EX_syncStatPath(targetPath, &st) || !S_ISREG(st.st_mode)) {
        state.state = EXAppliedStateTargetMissing;
        state.targetExists = NO;
        return state;
    }
    state.targetExists = YES;
    NSString *readError = nil;
    NSData *currentData = EX_syncReadPath(targetPath, 0, &readError);
    if (!currentData) {
        state.state = EXAppliedStateDivergent;
        if (outError) *outError = EXMakeError(EXErrorCodeUnknown,
            [NSString stringWithFormat:@"Não foi possível ler o arquivo do jogo (%@).", readError ?: @"sem permissão"]);
        return state;
    }
    NSString *currentSha = EXSHA1HexString(currentData);
    state.currentSha1Hex = currentSha;
    state.currentSize = (unsigned long long)currentData.length;
    NSString *currentFormat = EXFormatForData(currentData);
    if (currentFormat.length) state.format = currentFormat;

    if (EXDigestsEqual(currentSha, originalSha)) {
        state.state = EXAppliedStateOriginal;
    } else if (state.appliedSha1Hex.length && EXDigestsEqual(currentSha, state.appliedSha1Hex)) {
        state.state = EXAppliedStateApplied;
    } else {
        state.state = EXAppliedStateDivergent;
    }
    return state;
}

- (EXLocalApplyState *)_syncLoadLocalStateForKind:(EXInjectorTargetKind)kind error:(NSError *_Nullable *_Nullable)outError
{
    EXLocalApplyState *state = [EXLocalApplyState new];
    state.state = EXAppliedStateUnknown;
    NSString *backupDir = EXBackupDirectoryForTargetKind(kind);
    if (!backupDir.length) {
        state.state = EXAppliedStateNoBackup;
        return state;
    }
    BOOL metaFileExists = NO;
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, &metaFileExists);
    if (!meta) {
        state.state = EXAppliedStateNoBackup;
        if (metaFileExists) {
            // metadata.json exists but is unreadable/invalid: the backup
            // cannot be trusted.
            state.state = EXAppliedStateDivergent;
            state.backupExists = [NSFileManager.defaultManager fileExistsAtPath:EXOriginalPath(backupDir)];
            if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
                @"O backup local do jogo está corrompido ou incompleto (metadados inválidos).");
        }
        return state;
    }
    if (!EXMetadataIsValid(meta)) {
        state.state = EXAppliedStateDivergent;
        state.backupExists = [NSFileManager.defaultManager fileExistsAtPath:EXOriginalPath(backupDir)];
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup local do jogo está corrompido ou incompleto (metadados inválidos).");
        return state;
    }
    // task-72: restore/check the ORIGINAL path/name (schema 2
    // original_path/original_filename; legacy metadata falls back to
    // target_path, which was the original path). local.targetPath is therefore
    // the original file the backup belongs to, not the server asset.filename.
    NSString *targetPath = EXMetaOriginalPath(meta) ?: EXMetaTargetPath(meta);
    NSString *format = EXMetaFormat(meta);
    NSString *originalSha = EXMetaOriginalSha1Hex(meta);
    unsigned long long originalSize = EXMetaOriginalSize(meta);
    state.targetPath = targetPath;
    state.originalPath = targetPath;
    state.originalFilename = EXMetaOriginalFilename(meta) ?: targetPath.lastPathComponent;
    state.format = format;
    state.originalSha1Hex = originalSha;
    state.appliedSha1Hex = EXMetaAppliedSha1Hex(meta);
    state.appliedFunctionID = [meta[@"applied_function_id"] isKindOfClass:NSString.class] ? meta[@"applied_function_id"] : nil;
    state.appliedFunctionName = [meta[@"applied_function_name"] isKindOfClass:NSString.class] ? meta[@"applied_function_name"] : nil;
    state.backupExists = [NSFileManager.defaultManager fileExistsAtPath:EXOriginalPath(backupDir)];

    // Verify the stored original backup first.
    NSData *originalData = [NSData dataWithContentsOfFile:EXOriginalPath(backupDir)];
    if (!originalData.length || originalData.length != originalSize ||
        !EXDigestsEqual(EXSHA1HexString(originalData), originalSha)) {
        state.state = EXAppliedStateDivergent;
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup local do arquivo original está corrompido ou não confere com o registro. Nada foi alterado.");
        return state;
    }

    struct stat st;
    if (!EX_syncStatPath(targetPath, &st) || !S_ISREG(st.st_mode)) {
        state.state = EXAppliedStateTargetMissing;
        state.targetExists = NO;
        return state;
    }
    state.targetExists = YES;
    NSString *readError = nil;
    NSData *currentData = EX_syncReadPath(targetPath, 0, &readError);
    if (!currentData) {
        state.state = EXAppliedStateDivergent;
        if (outError) *outError = EXMakeError(EXErrorCodeUnknown,
            [NSString stringWithFormat:@"Não foi possível ler o arquivo do jogo (%@).", readError ?: @"sem permissão"]);
        return state;
    }
    NSString *currentSha = EXSHA1HexString(currentData);
    state.currentSha1Hex = currentSha;
    state.currentSize = (unsigned long long)currentData.length;
    NSString *currentFormat = EXFormatForData(currentData);
    if (currentFormat.length) state.format = currentFormat;

    if (EXDigestsEqual(currentSha, originalSha)) {
        state.state = EXAppliedStateOriginal;
    } else if (state.appliedSha1Hex.length && EXDigestsEqual(currentSha, state.appliedSha1Hex)) {
        state.state = EXAppliedStateApplied;
    } else {
        state.state = EXAppliedStateDivergent;
    }
    return state;
}


- (void)currentLocalStateWithCompletion:(void (^)(EXLocalApplyState *_Nullable localState, NSError *_Nullable error))completion
{
    if (!completion) return;
    dispatch_async(self.workQueue, ^{
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        NSError *error = nil;
        EXLocalApplyState *state = [self _syncLoadLocalStateWithError:&error];
        EXLogSlow(@"leitura do estado local (backup + arquivo do jogo)", start);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(state, error); });
    });
}

#pragma mark Backup creation / helpers

- (BOOL)_syncCreateFreshBackupForTarget:(NSString *)targetPath
                                 format:(NSString *)format
                           originalData:(NSData *)originalData
                                  error:(NSError *_Nullable *_Nullable)outError
{
    NSString *backupDir = [EXInjector backupDirectoryPath];
    if (!backupDir.length) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"Não foi possível acessar a pasta de backup do EXTERNAL IOS.");
        return NO;
    }
    NSError *error = nil;
    if (!EXEnsureDirectory(backupDir, &error)) {
        if (outError) *outError = error;
        return NO;
    }
    if (!EXArchiveBackupDirectory(backupDir, &error)) {
        if (outError) *outError = error;
        return NO;
    }
    NSString *originalPath = EXOriginalPath(backupDir);
    if (![originalData writeToFile:originalPath options:NSDataWritingAtomic error:&error]) {
        if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
            @"Não foi possível salvar o backup do arquivo original do jogo.", error);
        return NO;
    }
    NSData *written = [NSData dataWithContentsOfFile:originalPath];
    if (!written.length || written.length != originalData.length ||
        !EXDigestsEqual(EXSHA1HexString(written), EXSHA1HexString(originalData))) {
        [NSFileManager.defaultManager removeItemAtPath:originalPath error:NULL];
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup do arquivo original não pôde ser verificado após a gravação. Nada foi alterado no jogo.");
        return NO;
    }
    long long now = (long long)[NSDate.date timeIntervalSince1970];
    NSDictionary *meta = EXMakeBaseMetadata(targetPath, format, originalData, now);
    if (!EXWriteMetadataDictionary(meta, backupDir, &error)) {
        [NSFileManager.defaultManager removeItemAtPath:originalPath error:NULL];
        if (outError) *outError = error;
        return NO;
    }
    wq_log(@"EXTERNAL: backup original criado em %@ (sha1 %@, %llu bytes)",
           originalPath, EXSHA1HexString(originalData), (unsigned long long)originalData.length);
    return YES;
}

- (nullable NSData *)_syncReadOriginalBackupWithError:(NSError *_Nullable *_Nullable)outError
{
    NSString *backupDir = [EXInjector backupDirectoryPath];
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, NULL);
    if (!EXMetadataIsValid(meta)) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup local do jogo está corrompido ou incompleto.");
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfFile:EXOriginalPath(backupDir)];
    if (!data.length || data.length != EXMetaOriginalSize(meta) ||
        !EXDigestsEqual(EXSHA1HexString(data), EXMetaOriginalSha1Hex(meta))) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup local do arquivo original está corrompido ou não confere com o registro.");
        return nil;
    }
    return data;
}

- (BOOL)_syncCreateFreshBackupForKind:(EXInjectorTargetKind)kind
                            targetPath:(NSString *)targetPath
                                format:(NSString *)format
                          originalData:(NSData *)originalData
                                 error:(NSError *_Nullable *_Nullable)outError
{
    NSString *backupDir = EXBackupDirectoryForTargetKind(kind);
    if (!backupDir.length) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"Não foi possível acessar a pasta de backup do EXTERNAL IOS.");
        return NO;
    }
    NSError *error = nil;
    if (!EXEnsureDirectory(backupDir, &error)) {
        if (outError) *outError = error;
        return NO;
    }
    if (!EXArchiveBackupDirectory(backupDir, &error)) {
        if (outError) *outError = error;
        return NO;
    }
    NSString *originalPath = EXOriginalPath(backupDir);
    if (![originalData writeToFile:originalPath options:NSDataWritingAtomic error:&error]) {
        if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
            @"Não foi possível salvar o backup do arquivo original do jogo.", error);
        return NO;
    }
    NSData *written = [NSData dataWithContentsOfFile:originalPath];
    if (!written.length || written.length != originalData.length ||
        !EXDigestsEqual(EXSHA1HexString(written), EXSHA1HexString(originalData))) {
        [NSFileManager.defaultManager removeItemAtPath:originalPath error:NULL];
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup do arquivo original não pôde ser verificado após a gravação. Nada foi alterado no jogo.");
        return NO;
    }
    long long now = (long long)[NSDate.date timeIntervalSince1970];
    NSDictionary *meta = EXMakeBaseMetadata(targetPath, format, originalData, now);
    if (!EXWriteMetadataDictionary(meta, backupDir, &error)) {
        [NSFileManager.defaultManager removeItemAtPath:originalPath error:NULL];
        if (outError) *outError = error;
        return NO;
    }
    wq_log(@"EXTERNAL: backup original criado em %@ (sha1 %@, %llu bytes)",
           originalPath, EXSHA1HexString(originalData), (unsigned long long)originalData.length);
    return YES;
}


- (nullable NSData *)_syncReadOriginalBackupForKind:(EXInjectorTargetKind)kind error:(NSError *_Nullable *_Nullable)outError
{
    NSString *backupDir = EXBackupDirectoryForTargetKind(kind);
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, NULL);
    if (!EXMetadataIsValid(meta)) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup local do jogo está corrompido ou incompleto.");
        return nil;
    }
    NSData *data = [NSData dataWithContentsOfFile:EXOriginalPath(backupDir)];
    if (!data.length || data.length != EXMetaOriginalSize(meta) ||
        !EXDigestsEqual(EXSHA1HexString(data), EXMetaOriginalSha1Hex(meta))) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup local do arquivo original está corrompido ou não confere com o registro.");
        return nil;
    }
    return data;
}


/// task-39: baseline backup on the first Ready access. Idempotent and shared by
/// prepareAccessWithCompletion (first access) and the apply fallback.
///
/// - A valid backup for the SAME target (state Original or Applied, original.bin
///   re-verified) is reused and NEVER overwritten/archived (so an already
///   injected target is never snapshotted as if it were the original).
/// - No backup, a different target, or a target modified by a game update
///   (Divergent without a corrupt backup) snapshots the current bytes with
///   _syncCreateFreshBackupForTarget (which archives the old backup first).
/// - A corrupt/invalid backup (stateError + Divergent) is never silently
///   overwritten: access stays Ready, the diagnostic is recorded and the apply
///   reports the corruption through its existing EXErrorCodeBackupFailed path.
/// - Simulator: no real game container — mock mode sets Ready without touching
///   the filesystem, so this helper is a no-op there.
- (BOOL)_syncEnsureBaselineBackupForTarget:(NSString *)targetPath
                                     error:(NSError *_Nullable *_Nullable)outError
{
#if EXTERNAL_SIMULATOR
    (void)targetPath;
    (void)outError;
    self.lastBaselineDiagnostic = @"Simulador: baseline de backup não é criado (sem container real).";
    wq_log(@"EXTERNAL: baseline backup ignorado no simulador");
    return YES;
#else
    if (!targetPath.length) {
        self.lastBaselineDiagnostic = @"Baseline não criado: o assetindexer ainda não foi resolvido.";
        if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound, self.lastBaselineDiagnostic);
        return NO;
    }
    NSError *stateError = nil;
    EXLocalApplyState *local = [self _syncLoadLocalStateWithError:&stateError];
    BOOL sameTarget = local.targetPath.length && [local.targetPath isEqualToString:targetPath];
    BOOL validState = !stateError && local.backupExists &&
        (local.state == EXAppliedStateOriginal || local.state == EXAppliedStateApplied);
    if (sameTarget && validState) {
        NSData *existing = [self _syncReadOriginalBackupWithError:NULL];
        if (existing.length) {
            NSString *kind = local.state == EXAppliedStateApplied ? @"aplicado" : @"original";
            self.lastBaselineDiagnostic = [NSString stringWithFormat:
                @"Backup baseline reutilizado (%@, %llu bytes, sha1 %@).",
                kind, (unsigned long long)existing.length, local.originalSha1Hex ?: @"?"];
            wq_log(@"EXTERNAL: backup reutilizado (baseline do primeiro acesso, estado %@, %llu bytes)",
                   kind, (unsigned long long)existing.length);
            return YES;
        }
        // _syncLoadLocalStateWithError already verified original.bin; getting
        // here means it disappeared/changed concurrently. Never archive it.
        self.lastBaselineDiagnostic = @"Baseline não reutilizado: o backup original não pôde ser validado agora; o apply tentará de novo.";
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed, self.lastBaselineDiagnostic);
        wq_log(@"EXTERNAL: baseline backup nao validou o original existente; mantendo acesso pronto");
        return NO;
    }
    if (stateError && local.state == EXAppliedStateDivergent) {
        // Corrupt metadata/original backup, or the target could not be read:
        // do not archive/overwrite it here. prepare stays Ready; the apply
        // surfaces the same EXErrorCodeBackupFailed as before.
        self.lastBaselineDiagnostic = [NSString stringWithFormat:
            @"Baseline não criado: backup local inválido/corrompido (%@); o apply tentará de novo.",
            stateError.localizedDescription ?: @"estado divergente"];
        if (outError) *outError = stateError;
        wq_log(@"EXTERNAL: baseline backup nao sobrescreve backup corrompido: %@",
               stateError.localizedDescription ?: @"?");
        return NO;
    }
    struct stat st;
    if (!EX_syncStatPath(targetPath, &st) || !S_ISREG(st.st_mode)) {
        self.lastBaselineDiagnostic = @"Baseline não criado: assetindexer ausente ou inválido.";
        if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound, self.lastBaselineDiagnostic);
        return NO;
    }
    if (st.st_size <= 0 || (unsigned long long)st.st_size > EXMaxTargetBytes) {
        self.lastBaselineDiagnostic = @"Baseline não criado: assetindexer com tamanho inesperado.";
        if (outError) *outError = EXMakeError(EXErrorCodeInvalidTargetFormat, self.lastBaselineDiagnostic);
        return NO;
    }
    NSString *readError = nil;
    NSData *current = EX_syncReadPath(targetPath, 0, &readError);
    if (!current.length || current.length > EXMaxTargetBytes) {
        self.lastBaselineDiagnostic = [NSString stringWithFormat:
            @"Baseline não criado: leitura do assetindexer falhou (%@).", readError ?: @"sem permissão"];
        if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound, self.lastBaselineDiagnostic);
        wq_log(@"EXTERNAL: %@", self.lastBaselineDiagnostic);
        return NO;
    }
    NSString *detected = EXFormatForData(current) ?: local.format ?: @"unknown";
    NSError *backupError = nil;
    if (![self _syncCreateFreshBackupForTarget:targetPath format:detected originalData:current error:&backupError]) {
        self.lastBaselineDiagnostic = [NSString stringWithFormat:
            @"Baseline do primeiro acesso não foi criado (%@); o acesso continua pronto e o apply tentará de novo.",
            backupError.localizedDescription ?: @"falha desconhecida"];
        if (outError) *outError = backupError;
        wq_log(@"EXTERNAL: baseline backup falhou no primeiro acesso: %@", backupError.localizedDescription ?: @"?");
        return NO;
    }
    // First access (no backup yet) vs. a game update / changed target: the
    // second case archives the previous backup inside
    // _syncCreateFreshBackupForTarget before writing the new baseline.
    NSString *what = (local.state == EXAppliedStateNoBackup)
        ? @"baseline criado no primeiro acesso"
        : @"baseline recriado (target mudou/atualizacao do jogo; backup anterior arquivado)";
    wq_log(@"EXTERNAL: %@ em %@ (%@, %llu bytes, sha1 %@)",
           what, targetPath, detected, (unsigned long long)current.length, EXSHA1HexString(current));
    // task-72: record the original assetindexer filename in the diagnostic so
    // "Copiar diagnóstico" proves which file was backed up (and restore uses it).
    self.lastBaselineDiagnostic = [NSString stringWithFormat:@"%@ (%@, %llu bytes, sha1 %@; arquivo original %@).",
        what, detected, (unsigned long long)current.length, EXSHA1HexString(current),
        targetPath.lastPathComponent ?: @"?"];
    return YES;
#endif
}

/// task-89: baseline of the SHADERS original (HOLOGRAMA ARMAS), in the separate
/// backup-shaders dir. Never touches/archives the assetindexer backup. Best
/// effort at Ready; apply retries it before writing.
- (BOOL)_syncEnsureShadersBaselineBackupForTarget:(NSString *)targetPath
                                            error:(NSError *_Nullable *_Nullable)outError
{
#if EXTERNAL_SIMULATOR
    (void)targetPath;
    (void)outError;
    wq_log(@"EXTERNAL: baseline shaders ignorado no simulador");
    return YES;
#else
    if (!targetPath.length) {
        if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound,
            @"O arquivo de shaders do HOLOGRAMA ARMAS ainda não foi resolvido.");
        return NO;
    }
    NSError *stateError = nil;
    EXLocalApplyState *local = [self _syncLoadLocalStateForKind:EXInjectorTargetKindShaders error:&stateError];
    BOOL sameTarget = local.targetPath.length && [local.targetPath isEqualToString:targetPath];
    BOOL validState = !stateError && local.backupExists &&
        (local.state == EXAppliedStateOriginal || local.state == EXAppliedStateApplied);
    if (sameTarget && validState) {
        NSData *existing = [self _syncReadOriginalBackupForKind:EXInjectorTargetKindShaders error:NULL];
        if (existing.length) {
            wq_log(@"EXTERNAL: backup baseline shaders reutilizado (%llu bytes, sha1 %@)",
                   (unsigned long long)existing.length, local.originalSha1Hex ?: @"?");
            return YES;
        }
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup original dos shaders não pôde ser validado agora.");
        return NO;
    }
    if (stateError && local.state == EXAppliedStateDivergent) {
        wq_log(@"EXTERNAL: baseline shaders nao sobrescreve backup corrompido: %@",
               stateError.localizedDescription ?: @"?");
        if (outError) *outError = stateError;
        return NO;
    }
    struct stat st;
    if (!EX_syncStatPath(targetPath, &st) || !S_ISREG(st.st_mode)) {
        if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound,
            @"O arquivo de shaders do Free Fire não foi encontrado ao criar o backup.");
        return NO;
    }
    if (st.st_size <= 0 || (unsigned long long)st.st_size > EXMaxTargetBytes) {
        if (outError) *outError = EXMakeError(EXErrorCodeInvalidTargetFormat,
            @"O arquivo de shaders encontrado tem um tamanho inesperado. Nada foi alterado.");
        return NO;
    }
    NSString *readError = nil;
    NSData *current = EX_syncReadPath(targetPath, 0, &readError);
    if (!current.length) {
        if (outError) *outError = EXMakeError(EXErrorCodeTargetNotFound,
            [NSString stringWithFormat:@"Não foi possível ler o arquivo de shaders (%@).", readError ?: @"sem permissão"]);
        return NO;
    }
    NSString *detected = EXFormatForData(current) ?: @"unknown";
    NSError *backupError = nil;
    if (![self _syncCreateFreshBackupForKind:EXInjectorTargetKindShaders targetPath:targetPath
                                      format:detected originalData:current error:&backupError]) {
        if (outError) *outError = backupError;
        return NO;
    }
    wq_log(@"EXTERNAL: baseline shaders criado (%@, %llu bytes, sha1 %@, arquivo %@)",
           detected, (unsigned long long)current.length, EXSHA1HexString(current),
           targetPath.lastPathComponent ?: @"?");
    return YES;
#endif
}

- (void)_clearAppliedMetadataBestEffort
{
    NSString *backupDir = [EXInjector backupDirectoryPath];
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, NULL);
    if (!EXMetadataIsValid(meta)) return;
    NSMutableDictionary *updated = [meta mutableCopy];
    for (NSString *key in @[@"applied_function_id", @"applied_function_name", @"applied_sha1_hex",
                            @"applied_sha1_b64", @"applied_size"]) {
        [updated removeObjectForKey:key];
    }
    updated[@"updated_at"] = @((long long)[NSDate.date timeIntervalSince1970]);
    NSError *error = nil;
    if (!EXWriteMetadataDictionary(updated, backupDir, &error)) {
        wq_log(@"EXTERNAL: aviso: nao foi possivel limpar os campos aplicados do metadata: %@", error.localizedDescription ?: @"?");
    }
}

- (NSMutableDictionary *)_baseMetadataForReuseOrNew
{
    // The metadata currently on disk is valid (the caller verified it).
    NSString *backupDir = [EXInjector backupDirectoryPath];
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, NULL);
    return meta ? [meta mutableCopy] : [NSMutableDictionary dictionary];
}

- (void)_syncClearAppliedMetadataForKind:(EXInjectorTargetKind)kind
{
    NSString *backupDir = EXBackupDirectoryForTargetKind(kind);
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, NULL);
    if (!EXMetadataIsValid(meta)) return;
    NSMutableDictionary *updated = [meta mutableCopy];
    for (NSString *key in @[@"applied_function_id", @"applied_function_name", @"applied_sha1_hex",
                            @"applied_sha1_b64", @"applied_size"]) {
        [updated removeObjectForKey:key];
    }
    updated[@"updated_at"] = @((long long)[NSDate.date timeIntervalSince1970]);
    NSError *error = nil;
    if (!EXWriteMetadataDictionary(updated, backupDir, &error)) {
        wq_log(@"EXTERNAL: aviso: nao foi possivel limpar os campos aplicados do metadata: %@", error.localizedDescription ?: @"?");
    }
}


- (NSMutableDictionary *)_syncBaseMetadataForKind:(EXInjectorTargetKind)kind
{
    // The metadata currently on disk is valid (the caller verified it).
    NSString *backupDir = EXBackupDirectoryForTargetKind(kind);
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, NULL);
    return meta ? [meta mutableCopy] : [NSMutableDictionary dictionary];
}


#pragma mark Download helper

- (nullable EXAssetDownload *)_syncDownloadAssetForFunctionID:(NSString *)functionID
                                                        format:(NSString *)format
                                                         token:(NSString *)token
                                                         error:(NSError *_Nullable *_Nullable)outError
{
    // task-79 (independent boundary): no download/injection while the C-level
    // anti-repackaging probe is positive or the C session-cert gate is shut;
    // build >= 22 also requires a validated one-use activation ticket (the
    // server enforces/consumes it on GET /asset). EXInjector is not hooked by
    // the old crack, so these checks are a second line beyond EXSession.
    if (EXSecurityHardTamperDetected() || !EXSessionCertificateGateIsOpen()) {
        if (outError) *outError = EXMakeError(EXErrorCodeSecurityBlocked,
            @"Sua sessão não pôde ser validada com segurança. Entre novamente.");
        return nil;
    }
    if ([EXSessionCertificate isEnforcementRequired] &&
        [EXAPIClient sharedClient].currentActivationTicket == nil) {
        if (outError) *outError = EXMakeError(EXErrorCodeSecurityBlocked,
            @"A ativação segura ainda não foi validada. Ative a função novamente.");
        return nil;
    }
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block EXAssetDownload *download = nil;
    __block NSError *downloadError = nil;
    NSURLSessionDataTask *task = [[EXAPIClient sharedClient]
        downloadAssetForFunctionID:functionID format:format token:token
                        completion:^(EXAssetDownload *result, NSError *error) {
        download = result;
        downloadError = error;
        dispatch_semaphore_signal(semaphore);
    }];
    if (!task) {
        if (outError) *outError = downloadError ?: EXMakeError(EXErrorCodeNetwork,
            @"Não foi possível iniciar o download do asset.");
        return nil;
    }
    CFAbsoluteTime waitStart = CFAbsoluteTimeGetCurrent();
    long waitResult = dispatch_semaphore_wait(semaphore,
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(EXAssetWaitSeconds * NSEC_PER_SEC)));
    double waitedMs = (CFAbsoluteTimeGetCurrent() - waitStart) * 1000.0;
    if (waitResult != 0) {
        [task cancel];
        wq_log(@"EXTERNAL: timeout no download de %@ (%.0f ms); tarefa cancelada", functionID ?: @"?", waitedMs);
        if (outError) *outError = EXMakeError(EXErrorCodeTimeout,
            @"O download do asset demorou demais. Verifique sua internet e tente novamente.");
        return nil;
    }
    wq_log(@"EXTERNAL: download %@ terminou em %.0f ms (%llu bytes)", functionID ?: @"?", waitedMs,
           (unsigned long long)download.data.length);
    if (outError) *outError = downloadError;
    return download ?: nil;
}

#pragma mark Apply

- (NSError *)_syncApplyFunction:(EXFunctionInfo *)function token:(NSString *)token
{
    __block BOOL targetUnchanged = YES;
    __block BOOL rollbackFailed = NO;
    self.lastWriteDiagnostic = nil;
    NSError *(^fail)(EXErrorCode, NSString *) = ^NSError *(EXErrorCode code, NSString *message) {
        return EXInjectorFailure(code, message, targetUnchanged, rollbackFailed, nil);
    };

    EXAssetInfo *asset = function.asset;
    if (!asset) {
        return fail(EXErrorCodeAssetUnavailable,
            @"Esta função ainda não tem asset publicado. Aguarde a publicação no painel.");
    }
    NSString *container = nil, *targetPath = nil, *resolvedFormat = nil;
    NSError *accessError = nil;
    // task-51: use the exact filename from the server asset. If a previous
    // generic locate cached a different assetindexer*, the cache is rejected
    // and the lookup is redone by this exact name.
    NSString *previousExpected = _expectedTargetFilename;
    _expectedTargetFilename = asset.filename.length ? asset.filename : nil;
    BOOL prepared = [self _syncPrepareAccessWithContainer:&container target:&targetPath format:&resolvedFormat error:&accessError];
    _expectedTargetFilename = previousExpected;
    if (!prepared) {
        return EXInjectorFailure(accessError.code ?: EXErrorCodeNoContainer,
            accessError.localizedDescription ?: @"Não foi possível acessar os dados do Free Fire.", YES, NO, accessError);
    }

    struct stat st;
    if (!EX_syncStatPath(targetPath, &st) || !S_ISREG(st.st_mode)) {
        return fail(EXErrorCodeTargetNotFound,
            @"O arquivo assetindexer do Free Fire não foi encontrado. Abra o Free Fire e tente novamente.");
    }
    if (st.st_size <= 0 || (unsigned long long)st.st_size > EXMaxTargetBytes) {
        return fail(EXErrorCodeInvalidTargetFormat,
            @"O arquivo assetindexer encontrado tem um tamanho inesperado. Nada foi alterado no jogo.");
    }
    NSDictionary *versionBefore = EX_syncFileVersion(targetPath);
    NSString *readError = nil;
    NSData *previousData = EX_syncReadPath(targetPath, 0, &readError);
    if (!previousData.length) {
        return fail(EXErrorCodeTargetNotFound,
            [NSString stringWithFormat:@"Não foi possível ler o arquivo assetindexer do Free Fire (%@). Feche o Free Fire e tente novamente.",
             readError ?: @"sem permissão"]);
    }
    // Direct file -> file replacement: the asset is ALWAYS downloaded raw and
    // written byte-for-byte over the target. The local magic is detected for
    // diagnostics/metadata only and never blocks the raw write.
    NSString *detectedBefore = EXFormatForData(previousData) ?: @"unknown";
    wq_log(@"EXTERNAL: alvo %@ tem formato local detectado %@ (informativo; sera gravado o asset RAW)",
           targetPath, detectedBefore);
    NSString *previousSha = EXSHA1HexString(previousData);
    NSString *expectedShaHexForGuard = EXNormalizeDigestToHex(asset.rawSha1);

    // Read the local backup state. A valid backup for the same target and a
    // target matching either its original or its applied hash is reused (so
    // switching functions keeps the original backup).
    NSError *stateError = nil;
    EXLocalApplyState *local = [self _syncLoadLocalStateWithError:&stateError];
    if (stateError && local.state == EXAppliedStateDivergent) {
        return fail(EXErrorCodeBackupFailed,
            stateError.localizedDescription ?: @"O backup local do jogo está corrompido. Nada foi alterado.");
    }
    BOOL sameTarget = local.targetPath.length && [local.targetPath isEqualToString:targetPath];
    BOOL canReuse = sameTarget && !stateError && local.backupExists &&
                    (local.state == EXAppliedStateOriginal || local.state == EXAppliedStateApplied);
    // Re-check the actual original backup file rather than trusting metadata alone.
    NSData *origCheck = nil;
    if (canReuse) {
        origCheck = [self _syncReadOriginalBackupWithError:NULL];
        if (!origCheck.length) canReuse = NO;
        // task-72: a baseline that is byte-identical to the asset being applied
        // is not a restorable original (it was snapshotted from an injected
        // file, e.g. after metadata loss). Refuse instead of "restoring" the
        // injection later.
        if (canReuse && expectedShaHexForGuard.length &&
            EXDigestsEqual(EXSHA1HexString(origCheck), expectedShaHexForGuard)) {
            return fail(EXErrorCodeBackupFailed,
                @"O backup “original” atual é idêntico ao asset desta função, ou seja, não é um arquivo original válido para restaurar depois. "
                 "Nada foi alterado; reinstale o Free Fire ou use um backup original verificado.");
        }
    }

    NSData *originalData = nil;
    NSMutableDictionary *metadata = nil;
    NSString *backupDir = [EXInjector backupDirectoryPath];
    if (canReuse) {
        originalData = origCheck;
        metadata = [self _baseMetadataForReuseOrNew];
        // Switching/reapplying: keep the original backup untouched, whatever
        // the current/local format or the previous applied function was.
        wq_log(@"EXTERNAL: reaproveitando backup original de %@ (estado %ld)", backupDir, (long)local.state);
        // task-39: the baseline is ALWAYS the validated originalData read above
        // (never previousData when the target is already injected/applied).
        NSString *previousKind = EXDigestsEqual(previousSha, local.originalSha1Hex) ? @"original"
            : (local.appliedSha1Hex.length && EXDigestsEqual(previousSha, local.appliedSha1Hex) ? @"aplicado" : @"desconhecido");
        wq_log(@"EXTERNAL: backup reutilizado no apply (baseline validado %llu bytes; alvo atual %@; estado local %ld)",
               (unsigned long long)originalData.length, previousKind, (long)local.state);
        self.lastBaselineDiagnostic = [NSString stringWithFormat:
            @"Backup reutilizado no apply: baseline validado de %llu bytes (alvo atual %@).",
            (unsigned long long)originalData.length, previousKind];
    } else {
        // First application, game update (new path or changed file) or a
        // leftover backup we cannot reuse: archive any old backup and snapshot
        // the current (original) bytes as the new baseline.
        // task-72: never snapshot a file that already contains the asset being
        // applied — it is an injected file, not an original. Without a valid
        // previous baseline we cannot restore it later, so refuse safely.
        BOOL previousIsInjected =
            (expectedShaHexForGuard.length && EXDigestsEqual(previousSha, expectedShaHexForGuard)) ||
            (local.appliedSha1Hex.length && EXDigestsEqual(previousSha, local.appliedSha1Hex));
        if (previousIsInjected) {
            return fail(EXErrorCodeBackupFailed,
                @"O arquivo atual do jogo já contém um asset injetado (desta função ou de uma aplicação anterior), mas não há um backup original válido para restaurar depois. "
                 "Nada foi alterado; reinstale o Free Fire ou use “Restaurar original” se houver um backup válido.");
        }
        if (local.state == EXAppliedStateDivergent || local.state == EXAppliedStateTargetMissing ||
            local.state == EXAppliedStateNoBackup) {
            wq_log(@"EXTERNAL: backup anterior sera arquivado (estado local %ld, meta path %@, alvo %@)",
                   (long)local.state, local.targetPath ?: @"-", targetPath);
        }
        NSError *backupError = nil;
        if (![self _syncCreateFreshBackupForTarget:targetPath format:detectedBefore originalData:previousData error:&backupError]) {
            return EXInjectorFailure(backupError.code ?: EXErrorCodeBackupFailed,
                backupError.localizedDescription ?: @"Não foi possível salvar o backup do arquivo original.", YES, NO, backupError);
        }
        wq_log(@"EXTERNAL: baseline do backup criado no apply (estado local anterior %ld; target %@)",
               (long)local.state, sameTarget ? @"mesmo caminho" : @"caminho novo/ausente");
        originalData = previousData;
        metadata = [self _baseMetadataForReuseOrNew];
    }
    if (metadata.count && targetPath.length) {
        // task-72: legacy schema-1 metadata (target_path only) is upgraded with
        // the original path/name; fresh schema-2 metadata already carries them.
        EXEnsureOriginalIdentityMetadata(metadata, targetPath);
    }
    if (!originalData.length || !metadata.count) {
        return fail(EXErrorCodeBackupFailed,
            @"Não foi possível preparar o backup do arquivo original. Nada foi alterado no jogo.");
    }
    // task-39: the assetindexer baseline exists (reused or just created); make
    // sure the full-container backup is scheduled — this also retries it after
    // a first-access baseline failure. Idempotent: a completed manifest is
    // reused, an in-flight backup is not duplicated, and any failure here is
    // diagnostic-only (never blocks or fails the apply).
    [self _startContainerBackupIfNeededForContainer:container targetPath:targetPath baselineReady:YES];
    wq_log(@"EXTERNAL: apply RAW %@ em %@ (alvo %llu bytes, original %llu bytes, formato local %@)",
           function.identifier, targetPath, (unsigned long long)previousData.length,
           (unsigned long long)originalData.length, detectedBefore);

    // Download ALWAYS raw (format=raw) and validate SHA-1/size of the raw blob.
    NSString *expectedSha = asset.rawSha1;
    unsigned long long expectedSize = asset.rawSize;
    if (!EXNormalizeDigestToHex(expectedSha) || expectedSize == 0 || expectedSize > EXMaxTargetBytes) {
        return fail(EXErrorCodeAssetIntegrity,
            @"Os dados do asset desta função estão incompletos no servidor. Atualize a tela e tente novamente.");
    }
    NSError *downloadError = nil;
    CFAbsoluteTime downloadStart = CFAbsoluteTimeGetCurrent();
    EXAssetDownload *download = [self _syncDownloadAssetForFunctionID:function.identifier format:@"raw" token:token error:&downloadError];
    EXLogSlow(@"download do asset RAW", downloadStart);
    if (!download) {
        EXErrorCode code = (downloadError && [downloadError.domain isEqualToString:EXErrorDomain])
            ? (EXErrorCode)downloadError.code : EXErrorCodeNetwork;
        return EXInjectorFailure(code,
            downloadError.localizedDescription ?: @"Não foi possível baixar o asset. Verifique sua internet e tente novamente.",
            YES, NO, downloadError);
    }
    if (![download.format isEqualToString:@"raw"] || download.data.length != expectedSize ||
        !EXDigestsEqual(download.sha1, expectedSha)) {
        return fail(EXErrorCodeAssetIntegrity,
            @"O asset do servidor mudou desde a atualização da tela. Atualize e tente novamente. Nada foi gravado no jogo.");
    }
    // The game file must not have changed while the asset was downloading.
    if (versionBefore) {
        NSDictionary *versionNow = EX_syncFileVersion(targetPath);
        if (versionNow && ![versionBefore isEqualToDictionary:versionNow]) {
            targetUnchanged = NO;
            return fail(EXErrorCodeStaleState,
                @"O arquivo do jogo foi alterado durante a operação. Feche o Free Fire completamente e tente novamente.");
        }
    }

    __block NSString *rollbackWriteError = nil;
    BOOL (^rollbackToPrevious)(void) = ^BOOL{
        if (![previousData length]) return NO;
        NSString *writeError = nil;
        if (!EX_syncWritePath(targetPath, previousData, &writeError)) {
            wq_log(@"EXTERNAL: rollback wq_write falhou: %@", writeError ?: @"?");
            rollbackWriteError = writeError.length ? writeError : @"falha desconhecida";
            return NO;
        }
        NSData *check = EX_syncReadPath(targetPath, 0, NULL);
        BOOL ok = check.length == previousData.length && EXDigestsEqual(EXSHA1HexString(check), previousSha);
        if (!ok) rollbackWriteError = @"rollback gravou, mas a verificação SHA-1 falhou";
        return ok;
    };

    // Write in place with wq_write (same inode / owner / xattrs).
    NSString *writeError = nil;
    CFAbsoluteTime writeStart = CFAbsoluteTimeGetCurrent();
    BOOL wrote = EX_syncWritePath(targetPath, download.data, &writeError);
    EXLogSlow(@"wq_write do assetindexer", writeStart);
    if (!wrote) {
        wq_log(@"EXTERNAL: wq_write falhou em %@: %@", targetPath, writeError ?: @"?");
        NSString *route = [self _routeName];
        NSData *nowData = EX_syncReadPath(targetPath, 0, NULL);
        if (nowData.length == previousData.length && EXDigestsEqual(EXSHA1HexString(nowData), previousSha)) {
            targetUnchanged = YES;
            [self ex_recordWriteDiagnosticForStage:@"apply" target:targetPath error:writeError
                                            result:@"alvo_intacto" rollbackError:nil];
            return fail(EXErrorCodeWriteFailed,
                [@"Não foi possível gravar o arquivo do jogo. Feche o Free Fire completamente e tente novamente."
                 stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"apply", route, nil)]);
        }
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            [self ex_recordWriteDiagnosticForStage:@"apply" target:targetPath error:writeError
                                            result:@"restaurado" rollbackError:nil];
            return fail(EXErrorCodeWriteFailed,
                [@"Não foi possível gravar o arquivo do jogo. O arquivo anterior foi restaurado. Feche o Free Fire e tente novamente."
                 stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"apply", route, nil)]);
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        [self ex_recordWriteDiagnosticForStage:@"apply" target:targetPath error:writeError
                                        result:@"rollback_falhou" rollbackError:rollbackWriteError];
        return fail(EXErrorCodeRollbackFailed,
            [@"Não foi possível gravar o arquivo do jogo e a restauração automática falhou. "
             @"Feche o Free Fire e toque em Ativar novamente."
             stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"apply", route, rollbackWriteError)]);
    }

    // Read back and verify SHA-1 + size. Never trust the write result alone.
    NSString *verifyReadError = nil;
    CFAbsoluteTime verifyStart = CFAbsoluteTimeGetCurrent();
    NSData *verifyData = EX_syncReadPath(targetPath, 0, &verifyReadError);
    EXLogSlow(@"leitura de verificacao do assetindexer", verifyStart);
    BOOL verified = verifyData.length == download.data.length &&
                    EXDigestsEqual(EXSHA1HexString(verifyData), download.sha1);
    if (!verified) {
        wq_log(@"EXTERNAL: verificacao pos-escrita falhou em %@ (lido %lu bytes, esperado %lu)",
               targetPath, (unsigned long)verifyData.length, (unsigned long)download.data.length);
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            return fail(EXErrorCodeVerificationFailed,
                @"A verificação do arquivo gravado falhou (SHA-1 não confere). O arquivo original foi restaurado. "
                 "Feche o Free Fire e tente novamente.");
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        return fail(EXErrorCodeRollbackFailed,
            @"A verificação do arquivo gravado falhou e não foi possível restaurar o arquivo anterior. "
             "Feche o Free Fire e toque em Ativar novamente.");
    }

    // Record the applied function in the backup metadata. If this fails the
    // injected file would not be restorable by our records, so undo it.
    long long now = (long long)[NSDate.date timeIntervalSince1970];
    metadata[@"applied_function_id"] = function.identifier;
    metadata[@"applied_function_name"] = function.name ?: function.identifier;
    metadata[@"applied_sha1_hex"] = download.sha1;
    metadata[@"applied_sha1_b64"] = EXSHA1Base64String(download.data);
    metadata[@"applied_size"] = @((unsigned long long)download.data.length);
    metadata[@"updated_at"] = @(now);
    NSError *metaError = nil;
    if (!EXWriteMetadataDictionary(metadata, backupDir, &metaError)) {
        wq_log(@"EXTERNAL: falha ao salvar metadata pos-injecao: %@", metaError.localizedDescription ?: @"?");
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            return fail(EXErrorCodeBackupFailed,
                @"O asset foi gravado, mas não foi possível registrar o estado da injeção; o arquivo anterior foi restaurado. "
                 "Tente novamente.");
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        return fail(EXErrorCodeRollbackFailed,
            @"O asset foi gravado, mas não foi possível registrar o estado e a restauração automática falhou. "
             "Feche o Free Fire e toque em Ativar novamente.");
    }

    wq_log(@"EXTERNAL: injecao RAW verificada %@ (sha1 %@, %llu bytes, funcao %@)",
           targetPath, download.sha1, (unsigned long long)download.data.length, function.identifier);
    return nil;
}

- (NSError *)_syncApplyShaderFunction:(EXFunctionInfo *)function token:(NSString *)token
{
    __block BOOL targetUnchanged = YES;
    __block BOOL rollbackFailed = NO;
    self.lastWriteDiagnostic = nil;
    NSError *(^fail)(EXErrorCode, NSString *) = ^NSError *(EXErrorCode code, NSString *message) {
        return EXInjectorFailure(code, message, targetUnchanged, rollbackFailed, nil);
    };

    EXAssetInfo *asset = function.asset;
    if (!asset) {
        return fail(EXErrorCodeAssetUnavailable,
            @"Esta função ainda não tem asset publicado. Aguarde a publicação no painel.");
    }
    NSString *container = nil, *targetPath = nil, *resolvedFormat = nil;
    NSError *accessError = nil;
    // task-51: use the exact filename from the server asset. If a previous
    // generic locate cached a different assetindexer*, the cache is rejected
    // and the lookup is redone by this exact name.
    NSString *previousExpected = _expectedShadersFilename;
    _expectedShadersFilename = (asset.filename.length && EXIsShadersName(asset.filename)) ? asset.filename : nil;
    BOOL prepared = [self _syncPrepareShadersAccessWithContainer:&container target:&targetPath format:&resolvedFormat error:&accessError];
    _expectedShadersFilename = previousExpected;
    if (!prepared) {
        return EXInjectorFailure(accessError.code ?: EXErrorCodeNoContainer,
            accessError.localizedDescription ?: @"Não foi possível acessar os dados do Free Fire.", YES, NO, accessError);
    }

    struct stat st;
    if (!EX_syncStatPath(targetPath, &st) || !S_ISREG(st.st_mode)) {
        return fail(EXErrorCodeTargetNotFound,
            @"O arquivo de shaders do HOLOGRAMA ARMAS não foi encontrado. Abra o Free Fire e tente novamente. Nada foi alterado.");
    }
    if (st.st_size <= 0 || (unsigned long long)st.st_size > EXMaxTargetBytes) {
        return fail(EXErrorCodeInvalidTargetFormat,
            @"O arquivo de shaders encontrado tem um tamanho inesperado. Nada foi alterado no jogo.");
    }
    NSDictionary *versionBefore = EX_syncFileVersion(targetPath);
    NSString *readError = nil;
    NSData *previousData = EX_syncReadPath(targetPath, 0, &readError);
    if (!previousData.length) {
        return fail(EXErrorCodeTargetNotFound,
            [NSString stringWithFormat:@"Não foi possível ler o arquivo de shaders do Free Fire (%@). Feche o Free Fire e tente novamente.",
             readError ?: @"sem permissão"]);
    }
    // Direct file -> file replacement: the asset is ALWAYS downloaded raw and
    // written byte-for-byte over the target. The local magic is detected for
    // diagnostics/metadata only and never blocks the raw write.
    NSString *detectedBefore = EXFormatForData(previousData) ?: @"unknown";
    wq_log(@"EXTERNAL: alvo shaders %@ tem formato local detectado %@ (informativo; sera gravado o asset RAW)",
           targetPath, detectedBefore);
    NSString *previousSha = EXSHA1HexString(previousData);
    NSString *expectedShaHexForGuard = EXNormalizeDigestToHex(asset.rawSha1);

    // Read the local backup state. A valid backup for the same target and a
    // target matching either its original or its applied hash is reused (so
    // switching functions keeps the original backup).
    NSError *stateError = nil;
    EXLocalApplyState *local = [self _syncLoadLocalStateForKind:EXInjectorTargetKindShaders error:&stateError];
    if (stateError && local.state == EXAppliedStateDivergent) {
        return fail(EXErrorCodeBackupFailed,
            stateError.localizedDescription ?: @"O backup local dos shaders está corrompido. Nada foi alterado.");
    }
    BOOL sameTarget = local.targetPath.length && [local.targetPath isEqualToString:targetPath];
    BOOL canReuse = sameTarget && !stateError && local.backupExists &&
                    (local.state == EXAppliedStateOriginal || local.state == EXAppliedStateApplied);
    // Re-check the actual original backup file rather than trusting metadata alone.
    NSData *origCheck = nil;
    if (canReuse) {
        origCheck = [self _syncReadOriginalBackupForKind:EXInjectorTargetKindShaders error:NULL];
        if (!origCheck.length) canReuse = NO;
        // task-72: a baseline that is byte-identical to the asset being applied
        // is not a restorable original (it was snapshotted from an injected
        // file, e.g. after metadata loss). Refuse instead of "restoring" the
        // injection later.
        if (canReuse && expectedShaHexForGuard.length &&
            EXDigestsEqual(EXSHA1HexString(origCheck), expectedShaHexForGuard)) {
            return fail(EXErrorCodeBackupFailed,
                @"O backup “original” atual é idêntico ao asset desta função, ou seja, não é um arquivo original válido para restaurar depois. "
                 "Nada foi alterado; reinstale o Free Fire ou use um backup original verificado.");
        }
    }

    NSData *originalData = nil;
    NSMutableDictionary *metadata = nil;
    NSString *backupDir = [EXInjector backupShadersDirectoryPath];
    if (canReuse) {
        originalData = origCheck;
        metadata = [self _syncBaseMetadataForKind:EXInjectorTargetKindShaders];
        // Switching/reapplying: keep the original backup untouched, whatever
        // the current/local format or the previous applied function was.
        wq_log(@"EXTERNAL: reaproveitando backup original de %@ (estado %ld)", backupDir, (long)local.state);
        // task-39: the baseline is ALWAYS the validated originalData read above
        // (never previousData when the target is already injected/applied).
        NSString *previousKind = EXDigestsEqual(previousSha, local.originalSha1Hex) ? @"original"
            : (local.appliedSha1Hex.length && EXDigestsEqual(previousSha, local.appliedSha1Hex) ? @"aplicado" : @"desconhecido");
        wq_log(@"EXTERNAL: backup reutilizado no apply (baseline validado %llu bytes; alvo atual %@; estado local %ld)",
               (unsigned long long)originalData.length, previousKind, (long)local.state);
        self.lastBaselineDiagnostic = [NSString stringWithFormat:
            @"Backup reutilizado no apply: baseline validado de %llu bytes (alvo atual %@).",
            (unsigned long long)originalData.length, previousKind];
    } else {
        // First application, game update (new path or changed file) or a
        // leftover backup we cannot reuse: archive any old backup and snapshot
        // the current (original) bytes as the new baseline.
        // task-72: never snapshot a file that already contains the asset being
        // applied — it is an injected file, not an original. Without a valid
        // previous baseline we cannot restore it later, so refuse safely.
        BOOL previousIsInjected =
            (expectedShaHexForGuard.length && EXDigestsEqual(previousSha, expectedShaHexForGuard)) ||
            (local.appliedSha1Hex.length && EXDigestsEqual(previousSha, local.appliedSha1Hex));
        if (previousIsInjected) {
            return fail(EXErrorCodeBackupFailed,
                @"O arquivo atual do jogo já contém um asset injetado (desta função ou de uma aplicação anterior), mas não há um backup original válido para restaurar depois. "
                 "Nada foi alterado; reinstale o Free Fire ou use “Restaurar original” se houver um backup válido.");
        }
        if (local.state == EXAppliedStateDivergent || local.state == EXAppliedStateTargetMissing ||
            local.state == EXAppliedStateNoBackup) {
            wq_log(@"EXTERNAL: backup anterior sera arquivado (estado local %ld, meta path %@, alvo %@)",
                   (long)local.state, local.targetPath ?: @"-", targetPath);
        }
        NSError *backupError = nil;
        if (![self _syncCreateFreshBackupForKind:EXInjectorTargetKindShaders targetPath:targetPath format:detectedBefore originalData:previousData error:&backupError]) {
            return EXInjectorFailure(backupError.code ?: EXErrorCodeBackupFailed,
                backupError.localizedDescription ?: @"Não foi possível salvar o backup do arquivo original.", YES, NO, backupError);
        }
        wq_log(@"EXTERNAL: baseline do backup criado no apply (estado local anterior %ld; target %@)",
               (long)local.state, sameTarget ? @"mesmo caminho" : @"caminho novo/ausente");
        originalData = previousData;
        metadata = [self _syncBaseMetadataForKind:EXInjectorTargetKindShaders];
    }
    if (metadata.count && targetPath.length) {
        // task-72: legacy schema-1 metadata (target_path only) is upgraded with
        // the original path/name; fresh schema-2 metadata already carries them.
        EXEnsureOriginalIdentityMetadata(metadata, targetPath);
    }
    if (!originalData.length || !metadata.count) {
        return fail(EXErrorCodeBackupFailed,
            @"Não foi possível preparar o backup do arquivo original. Nada foi alterado no jogo.");
    }
    // task-39: the assetindexer baseline exists (reused or just created); make
    // sure the full-container backup is scheduled — this also retries it after
    // a first-access baseline failure. Idempotent: a completed manifest is
    // reused, an in-flight backup is not duplicated, and any failure here is
    // diagnostic-only (never blocks or fails the apply).
    [self _startContainerBackupIfNeededForContainer:container targetPath:targetPath baselineReady:YES];
    wq_log(@"EXTERNAL: apply RAW %@ em %@ (alvo %llu bytes, original %llu bytes, formato local %@)",
           function.identifier, targetPath, (unsigned long long)previousData.length,
           (unsigned long long)originalData.length, detectedBefore);

    // Download ALWAYS raw (format=raw) and validate SHA-1/size of the raw blob.
    NSString *expectedSha = asset.rawSha1;
    unsigned long long expectedSize = asset.rawSize;
    if (!EXNormalizeDigestToHex(expectedSha) || expectedSize == 0 || expectedSize > EXMaxTargetBytes) {
        return fail(EXErrorCodeAssetIntegrity,
            @"Os dados do asset desta função estão incompletos no servidor. Atualize a tela e tente novamente.");
    }
    NSError *downloadError = nil;
    CFAbsoluteTime downloadStart = CFAbsoluteTimeGetCurrent();
    EXAssetDownload *download = [self _syncDownloadAssetForFunctionID:function.identifier format:@"raw" token:token error:&downloadError];
    EXLogSlow(@"download do asset RAW", downloadStart);
    if (!download) {
        EXErrorCode code = (downloadError && [downloadError.domain isEqualToString:EXErrorDomain])
            ? (EXErrorCode)downloadError.code : EXErrorCodeNetwork;
        return EXInjectorFailure(code,
            downloadError.localizedDescription ?: @"Não foi possível baixar o asset. Verifique sua internet e tente novamente.",
            YES, NO, downloadError);
    }
    if (![download.format isEqualToString:@"raw"] || download.data.length != expectedSize ||
        !EXDigestsEqual(download.sha1, expectedSha)) {
        return fail(EXErrorCodeAssetIntegrity,
            @"O asset do servidor mudou desde a atualização da tela. Atualize e tente novamente. Nada foi gravado no jogo.");
    }
    // The game file must not have changed while the asset was downloading.
    if (versionBefore) {
        NSDictionary *versionNow = EX_syncFileVersion(targetPath);
        if (versionNow && ![versionBefore isEqualToDictionary:versionNow]) {
            targetUnchanged = NO;
            return fail(EXErrorCodeStaleState,
                @"O arquivo do jogo foi alterado durante a operação. Feche o Free Fire completamente e tente novamente.");
        }
    }

    __block NSString *rollbackWriteError = nil;
    BOOL (^rollbackToPrevious)(void) = ^BOOL{
        if (![previousData length]) return NO;
        NSString *writeError = nil;
        if (!EX_syncWritePath(targetPath, previousData, &writeError)) {
            wq_log(@"EXTERNAL: rollback wq_write falhou: %@", writeError ?: @"?");
            rollbackWriteError = writeError.length ? writeError : @"falha desconhecida";
            return NO;
        }
        NSData *check = EX_syncReadPath(targetPath, 0, NULL);
        BOOL ok = check.length == previousData.length && EXDigestsEqual(EXSHA1HexString(check), previousSha);
        if (!ok) rollbackWriteError = @"rollback gravou, mas a verificação SHA-1 falhou";
        return ok;
    };

    // Write in place with wq_write (same inode / owner / xattrs).
    NSString *writeError = nil;
    CFAbsoluteTime writeStart = CFAbsoluteTimeGetCurrent();
    BOOL wrote = EX_syncWritePath(targetPath, download.data, &writeError);
    EXLogSlow(@"wq_write do shaders", writeStart);
    if (!wrote) {
        wq_log(@"EXTERNAL: wq_write falhou em %@: %@", targetPath, writeError ?: @"?");
        NSString *route = [self _routeName];
        NSData *nowData = EX_syncReadPath(targetPath, 0, NULL);
        if (nowData.length == previousData.length && EXDigestsEqual(EXSHA1HexString(nowData), previousSha)) {
            targetUnchanged = YES;
            [self ex_recordWriteDiagnosticForStage:@"apply" target:targetPath error:writeError
                                            result:@"alvo_intacto" rollbackError:nil];
            return fail(EXErrorCodeWriteFailed,
                [@"Não foi possível gravar o arquivo do jogo. Feche o Free Fire completamente e tente novamente."
                 stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"apply", route, nil)]);
        }
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            [self ex_recordWriteDiagnosticForStage:@"apply" target:targetPath error:writeError
                                            result:@"restaurado" rollbackError:nil];
            return fail(EXErrorCodeWriteFailed,
                [@"Não foi possível gravar o arquivo do jogo. O arquivo anterior foi restaurado. Feche o Free Fire e tente novamente."
                 stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"apply", route, nil)]);
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        [self ex_recordWriteDiagnosticForStage:@"apply" target:targetPath error:writeError
                                        result:@"rollback_falhou" rollbackError:rollbackWriteError];
        return fail(EXErrorCodeRollbackFailed,
            [@"Não foi possível gravar o arquivo do jogo e a restauração automática falhou. "
             @"Feche o Free Fire e toque em Ativar novamente."
             stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"apply", route, rollbackWriteError)]);
    }

    // Read back and verify SHA-1 + size. Never trust the write result alone.
    NSString *verifyReadError = nil;
    CFAbsoluteTime verifyStart = CFAbsoluteTimeGetCurrent();
    NSData *verifyData = EX_syncReadPath(targetPath, 0, &verifyReadError);
    EXLogSlow(@"leitura de verificacao do shaders", verifyStart);
    BOOL verified = verifyData.length == download.data.length &&
                    EXDigestsEqual(EXSHA1HexString(verifyData), download.sha1);
    if (!verified) {
        wq_log(@"EXTERNAL: verificacao pos-escrita falhou em %@ (lido %lu bytes, esperado %lu)",
               targetPath, (unsigned long)verifyData.length, (unsigned long)download.data.length);
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            return fail(EXErrorCodeVerificationFailed,
                @"A verificação do arquivo gravado falhou (SHA-1 não confere). O arquivo original foi restaurado. "
                 "Feche o Free Fire e tente novamente.");
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        return fail(EXErrorCodeRollbackFailed,
            @"A verificação do arquivo gravado falhou e não foi possível restaurar o arquivo anterior. "
             "Feche o Free Fire e toque em Ativar novamente.");
    }

    // Record the applied function in the backup metadata. If this fails the
    // injected file would not be restorable by our records, so undo it.
    long long now = (long long)[NSDate.date timeIntervalSince1970];
    metadata[@"applied_function_id"] = function.identifier;
    metadata[@"applied_function_name"] = function.name ?: function.identifier;
    metadata[@"applied_sha1_hex"] = download.sha1;
    metadata[@"applied_sha1_b64"] = EXSHA1Base64String(download.data);
    metadata[@"applied_size"] = @((unsigned long long)download.data.length);
    metadata[@"updated_at"] = @(now);
    NSError *metaError = nil;
    if (!EXWriteMetadataDictionary(metadata, backupDir, &metaError)) {
        wq_log(@"EXTERNAL: falha ao salvar metadata pos-injecao: %@", metaError.localizedDescription ?: @"?");
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            return fail(EXErrorCodeBackupFailed,
                @"O asset foi gravado, mas não foi possível registrar o estado da injeção; o arquivo anterior foi restaurado. "
                 "Tente novamente.");
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        return fail(EXErrorCodeRollbackFailed,
            @"O asset foi gravado, mas não foi possível registrar o estado e a restauração automática falhou. "
             "Feche o Free Fire e toque em Ativar novamente.");
    }

    wq_log(@"EXTERNAL: injecao RAW verificada %@ (sha1 %@, %llu bytes, funcao %@)",
           targetPath, download.sha1, (unsigned long long)download.data.length, function.identifier);
    return nil;
}

- (void)applyFunctionAsset:(EXFunctionInfo *)function
                     token:(NSString *)token
                completion:(void (^)(NSError *_Nullable error))completion
{
    if (!completion) return;
    dispatch_async(self.workQueue, ^{
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        // task-89: route by the server asset filename (shaders.* => separate
        // HOLOGRAMA target/backup; assetindexer.* => legacy HS path). Never
        // cross the two files.
        BOOL shaderTarget = (function != nil &&
            ([EXInjector targetKindForAssetFilename:function.asset.filename] == EXInjectorTargetKindShaders ||
             EXFunctionIdentifierIsHologram(function.identifier)));
        NSError *error = shaderTarget ? [self _syncApplyShaderFunction:function token:token]
                                      : [self _syncApplyFunction:function token:token];
        if (error) {
            wq_log(@"EXTERNAL: apply %@ falhou em %.0f ms (codigo %ld)", function.identifier ?: @"?",
                   (CFAbsoluteTimeGetCurrent() - start) * 1000.0, (long)error.code);
        } else {
            wq_log(@"EXTERNAL: apply %@ concluido em %.0f ms", function.identifier ?: @"?",
                   (CFAbsoluteTimeGetCurrent() - start) * 1000.0);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
    });
}

#pragma mark Restore

- (NSError *)_syncRestoreOriginalForAsset:(nullable EXAssetInfo *)activeAsset
{
    __block BOOL targetUnchanged = YES;
    __block BOOL rollbackFailed = NO;
    self.lastWriteDiagnostic = nil;
    NSError *(^fail)(EXErrorCode, NSString *) = ^NSError *(EXErrorCode code, NSString *message) {
        return EXInjectorFailure(code, message, targetUnchanged, rollbackFailed, nil);
    };

    NSError *stateError = nil;
    EXLocalApplyState *local = [self _syncLoadLocalStateWithError:&stateError];
    switch (local.state) {
        case EXAppliedStateNoBackup: {
            // Nothing was recorded by this app. If the backend says a function
            // is active, verify whether the target still holds that very asset:
            // if it does, there is no original backup to restore from and
            // claiming success would be false.
            wq_log(@"EXTERNAL: restore sem backup local (asset informado=%@)", activeAsset.identifier ?: @"-");
            NSString *container = nil, *targetPath = nil;
            NSError *accessError = nil;
            NSString *previousExpected = _expectedTargetFilename;
            _expectedTargetFilename = activeAsset.filename.length ? activeAsset.filename : nil;
            BOOL prepared = [self _syncPrepareAccessWithContainer:&container target:&targetPath format:NULL error:&accessError];
            _expectedTargetFilename = previousExpected;
            if (!prepared) {
                return EXInjectorFailure(accessError.code ?: EXErrorCodeNoContainer,
                    accessError.localizedDescription ?: @"Não foi possível acessar o arquivo do jogo para verificar a restauração.",
                    YES, NO, accessError);
            }
            if (!activeAsset) {
                // No expected asset to compare with: the target was not
                // recorded as modified by this app.
                return nil;
            }
            NSData *current = EX_syncReadPath(targetPath, 0, NULL);
            if (!current.length) {
                return fail(EXErrorCodeRestoreFailed,
                    @"Não foi possível ler o arquivo do jogo para verificar a restauração. Feche o Free Fire e tente novamente.");
            }
            // The active asset is always compared by its RAW SHA-1.
            if (EXDigestsEqual(EXSHA1HexString(current), activeAsset.rawSha1)) {
                return fail(EXErrorCodeBackupFailed,
                    @"O arquivo do jogo contém o asset ativo, mas não há backup do arquivo original neste aparelho. "
                     "Não é possível restaurar com segurança. Reinstale o app ou repare o Free Fire.");
            }
            wq_log(@"EXTERNAL: sem backup local e alvo difere do asset ativo; tratado como original");
            return nil;
        }
        case EXAppliedStateOriginal: {
            [self _clearAppliedMetadataBestEffort];
            return nil;
        }
        case EXAppliedStateTargetMissing: {
            targetUnchanged = NO;
            NSString *originalName = local.originalFilename ?: local.originalPath.lastPathComponent ?: @"assetindexer";
            return fail(EXErrorCodeTargetNotFound,
                [NSString stringWithFormat:
                    @"O arquivo original do jogo (%@) não foi encontrado no caminho salvo no backup "
                     "(o Free Fire pode ter sido atualizado ou renomeado o assetindexer). "
                     "Nada foi alterado; toque em Ativar novamente para criar um backup do arquivo atual.",
                    originalName]);
        }
        case EXAppliedStateDivergent: {
            NSString *originalName = local.originalFilename ?: local.originalPath.lastPathComponent ?: @"assetindexer";
            if (stateError) {
                return fail(EXErrorCodeBackupFailed,
                    stateError.localizedDescription ?: @"O backup local do jogo está corrompido. Nada foi alterado.");
            }
            return fail(EXErrorCodeRestoreFailed,
                [NSString stringWithFormat:
                    @"O arquivo original do jogo (%@) está diferente do backup original (o Free Fire pode ter sido atualizado ou alterado). "
                     "Não foi possível restaurar com segurança; nada foi alterado no jogo. "
                     "Toque em Ativar novamente para criar um backup do arquivo atual.",
                    originalName]);
        }
        case EXAppliedStateApplied:
            break;
        default:
            return fail(EXErrorCodeRestoreFailed,
                @"Não foi possível determinar o estado do arquivo do jogo para restaurar. Nada foi alterado.");
    }

    // task-72: restore always writes the original bytes to the ORIGINAL
    // path/name recorded in metadata (schema 2 original_path/original_filename;
    // legacy target_path fallback). Never to the server asset.filename and
    // never renaming the game file.
    NSString *originalFilename = local.originalFilename ?: local.originalPath.lastPathComponent ?: local.targetPath.lastPathComponent;
    NSString *targetPath = local.originalPath.length ? local.originalPath : local.targetPath;
    if (originalFilename.length && ![targetPath.lastPathComponent isEqualToString:originalFilename]) {
        return fail(EXErrorCodeRestoreFailed,
            [NSString stringWithFormat:
                @"O nome original do arquivo do jogo (%@) não confere com o caminho salvo no backup (%@); "
                 "não vou restaurar sobre outro arquivo. Nada foi alterado.",
                originalFilename, targetPath.lastPathComponent ?: @"?"]);
    }
    NSString *readError = nil;
    NSData *previousData = EX_syncReadPath(targetPath, 0, &readError);
    if (!previousData.length) {
        return fail(EXErrorCodeRestoreFailed,
            [NSString stringWithFormat:@"Não foi possível ler o arquivo do jogo para restaurar (%@). Feche o Free Fire e tente novamente.",
             readError ?: @"sem permissão"]);
    }
    NSString *previousSha = EXSHA1HexString(previousData);
    NSError *backupError = nil;
    NSData *originalData = [self _syncReadOriginalBackupWithError:&backupError];
    if (!originalData.length) {
        return EXInjectorFailure(EXErrorCodeBackupFailed,
            backupError.localizedDescription ?: @"O backup local do arquivo original está corrompido. Nada foi alterado.",
            YES, NO, backupError);
    }
    if (previousData.length == originalData.length && EXDigestsEqual(previousSha, EXSHA1HexString(originalData))) {
        // Already original (e.g. a previous restore wrote the bytes but did not
        // update metadata): record it and succeed.
        [self _clearAppliedMetadataBestEffort];
        return nil;
    }

    __block NSString *rollbackWriteError = nil;
    BOOL (^rollbackToPrevious)(void) = ^BOOL{
        NSString *writeError = nil;
        if (!EX_syncWritePath(targetPath, previousData, &writeError)) {
            wq_log(@"EXTERNAL: rollback do restore falhou: %@", writeError ?: @"?");
            rollbackWriteError = writeError.length ? writeError : @"falha desconhecida";
            return NO;
        }
        NSData *check = EX_syncReadPath(targetPath, 0, NULL);
        BOOL ok = check.length == previousData.length && EXDigestsEqual(EXSHA1HexString(check), previousSha);
        if (!ok) rollbackWriteError = @"rollback do restore gravou, mas a verificação SHA-1 falhou";
        return ok;
    };

    NSString *writeError = nil;
    BOOL wrote = EX_syncWritePath(targetPath, originalData, &writeError);
    if (!wrote) {
        wq_log(@"EXTERNAL: wq_write (restore) falhou em %@: %@", targetPath, writeError ?: @"?");
        NSString *route = [self _routeName];
        NSData *nowData = EX_syncReadPath(targetPath, 0, NULL);
        if (nowData.length == originalData.length && EXDigestsEqual(EXSHA1HexString(nowData), EXSHA1HexString(originalData))) {
            [self _clearAppliedMetadataBestEffort];
            return nil;
        }
        if (nowData.length == previousData.length && EXDigestsEqual(EXSHA1HexString(nowData), previousSha)) {
            targetUnchanged = YES;
            [self ex_recordWriteDiagnosticForStage:@"restore" target:targetPath error:writeError
                                            result:@"alvo_intacto" rollbackError:nil];
            return fail(EXErrorCodeRestoreFailed,
                [@"Não foi possível restaurar o arquivo original. O arquivo do jogo continua com o asset atual. "
                 @"Feche o Free Fire completamente e tente novamente."
                 stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"restore", route, nil)]);
        }
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            [self ex_recordWriteDiagnosticForStage:@"restore" target:targetPath error:writeError
                                            result:@"estado_anterior_mantido" rollbackError:nil];
            return fail(EXErrorCodeRestoreFailed,
                [@"Não foi possível restaurar o arquivo original; o estado anterior foi mantido. "
                 @"Feche o Free Fire completamente e tente novamente."
                 stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"restore", route, nil)]);
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        [self ex_recordWriteDiagnosticForStage:@"restore" target:targetPath error:writeError
                                        result:@"rollback_falhou" rollbackError:rollbackWriteError];
        return fail(EXErrorCodeRollbackFailed,
            [@"Não foi possível restaurar o arquivo original e o estado anterior não pôde ser confirmado. "
             @"Feche o Free Fire e abra o app novamente."
             stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"restore", route, rollbackWriteError)]);
    }

    NSString *verifyReadError = nil;
    NSData *verifyData = EX_syncReadPath(targetPath, 0, &verifyReadError);
    BOOL verified = verifyData.length == originalData.length &&
                    EXDigestsEqual(EXSHA1HexString(verifyData), EXSHA1HexString(originalData));
    if (!verified) {
        wq_log(@"EXTERNAL: verificacao pos-restore falhou em %@ (lido %lu bytes, esperado %lu)",
               targetPath, (unsigned long)verifyData.length, (unsigned long)originalData.length);
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            return fail(EXErrorCodeRestoreFailed,
                @"A verificação da restauração falhou; o arquivo anterior foi mantido. "
                 "Feche o Free Fire completamente e tente novamente.");
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        return fail(EXErrorCodeRollbackFailed,
            @"A verificação da restauração falhou e o estado anterior não pôde ser confirmado. "
             "Feche o Free Fire e abra o app novamente.");
    }

    // The file is verified as the original bytes. Clear the applied record;
    // even if metadata cannot be updated, the state is detected as Original
    // because the current hash equals the recorded original hash.
    [self _clearAppliedMetadataBestEffort];
    wq_log(@"EXTERNAL: original restaurado e verificado %@ (nome original %@, sha1 %@, %llu bytes)",
           targetPath, originalFilename ?: @"?", EXSHA1HexString(originalData), (unsigned long long)originalData.length);
    return nil;
}

- (NSError *)_syncRestoreShaderOriginalForAsset:(nullable EXAssetInfo *)activeAsset
{
    __block BOOL targetUnchanged = YES;
    __block BOOL rollbackFailed = NO;
    self.lastWriteDiagnostic = nil;
    NSError *(^fail)(EXErrorCode, NSString *) = ^NSError *(EXErrorCode code, NSString *message) {
        return EXInjectorFailure(code, message, targetUnchanged, rollbackFailed, nil);
    };

    NSError *stateError = nil;
    EXLocalApplyState *local = [self _syncLoadLocalStateForKind:EXInjectorTargetKindShaders error:&stateError];
    switch (local.state) {
        case EXAppliedStateNoBackup: {
            // Nothing was recorded by this app. If the backend says a function
            // is active, verify whether the target still holds that very asset:
            // if it does, there is no original backup to restore from and
            // claiming success would be false.
            wq_log(@"EXTERNAL: restore sem backup local (asset informado=%@)", activeAsset.identifier ?: @"-");
            NSString *container = nil, *targetPath = nil;
            NSError *accessError = nil;
            NSString *previousExpected = _expectedShadersFilename;
            _expectedShadersFilename = activeAsset.filename.length ? activeAsset.filename : nil;
            BOOL prepared = [self _syncPrepareShadersAccessWithContainer:&container target:&targetPath format:NULL error:&accessError];
            _expectedShadersFilename = previousExpected;
            if (!prepared) {
                return EXInjectorFailure(accessError.code ?: EXErrorCodeNoContainer,
                    accessError.localizedDescription ?: @"Não foi possível acessar o arquivo do jogo para verificar a restauração.",
                    YES, NO, accessError);
            }
            if (!activeAsset) {
                // No expected asset to compare with: the target was not
                // recorded as modified by this app.
                return nil;
            }
            NSData *current = EX_syncReadPath(targetPath, 0, NULL);
            if (!current.length) {
                return fail(EXErrorCodeRestoreFailed,
                    @"Não foi possível ler o arquivo do jogo para verificar a restauração. Feche o Free Fire e tente novamente.");
            }
            // The active asset is always compared by its RAW SHA-1.
            if (EXDigestsEqual(EXSHA1HexString(current), activeAsset.rawSha1)) {
                return fail(EXErrorCodeBackupFailed,
                    @"O arquivo do jogo contém o asset ativo, mas não há backup do arquivo original neste aparelho. "
                     "Não é possível restaurar com segurança. Reinstale o app ou repare o Free Fire.");
            }
            wq_log(@"EXTERNAL: sem backup local e alvo difere do asset ativo; tratado como original");
            return nil;
        }
        case EXAppliedStateOriginal: {
            [self _syncClearAppliedMetadataForKind:EXInjectorTargetKindShaders];
            return nil;
        }
        case EXAppliedStateTargetMissing: {
            targetUnchanged = NO;
            NSString *originalName = local.originalFilename ?: local.originalPath.lastPathComponent ?: @"shaders";
            return fail(EXErrorCodeTargetNotFound,
                [NSString stringWithFormat:
                    @"O arquivo original do jogo (%@) não foi encontrado no caminho salvo no backup "
                     "(o Free Fire pode ter sido atualizado ou renomeado o arquivo de shaders). "
                     "Nada foi alterado; toque em Ativar novamente para criar um backup do arquivo atual.",
                    originalName]);
        }
        case EXAppliedStateDivergent: {
            NSString *originalName = local.originalFilename ?: local.originalPath.lastPathComponent ?: @"shaders";
            if (stateError) {
                return fail(EXErrorCodeBackupFailed,
                    stateError.localizedDescription ?: @"O backup local do jogo está corrompido. Nada foi alterado.");
            }
            return fail(EXErrorCodeRestoreFailed,
                [NSString stringWithFormat:
                    @"O arquivo original do jogo (%@) está diferente do backup original (o Free Fire pode ter sido atualizado ou alterado). "
                     "Não foi possível restaurar com segurança; nada foi alterado no jogo. "
                     "Toque em Ativar novamente para criar um backup do arquivo atual.",
                    originalName]);
        }
        case EXAppliedStateApplied:
            break;
        default:
            return fail(EXErrorCodeRestoreFailed,
                @"Não foi possível determinar o estado do arquivo do jogo para restaurar. Nada foi alterado.");
    }

    // task-72: restore always writes the original bytes to the ORIGINAL
    // path/name recorded in metadata (schema 2 original_path/original_filename;
    // legacy target_path fallback). Never to the server asset.filename and
    // never renaming the game file.
    NSString *originalFilename = local.originalFilename ?: local.originalPath.lastPathComponent ?: local.targetPath.lastPathComponent;
    NSString *targetPath = local.originalPath.length ? local.originalPath : local.targetPath;
    if (originalFilename.length && ![targetPath.lastPathComponent isEqualToString:originalFilename]) {
        return fail(EXErrorCodeRestoreFailed,
            [NSString stringWithFormat:
                @"O nome original do arquivo do jogo (%@) não confere com o caminho salvo no backup (%@); "
                 "não vou restaurar sobre outro arquivo. Nada foi alterado.",
                originalFilename, targetPath.lastPathComponent ?: @"?"]);
    }
    NSString *readError = nil;
    NSData *previousData = EX_syncReadPath(targetPath, 0, &readError);
    if (!previousData.length) {
        return fail(EXErrorCodeRestoreFailed,
            [NSString stringWithFormat:@"Não foi possível ler o arquivo do jogo para restaurar (%@). Feche o Free Fire e tente novamente.",
             readError ?: @"sem permissão"]);
    }
    NSString *previousSha = EXSHA1HexString(previousData);
    NSError *backupError = nil;
    NSData *originalData = [self _syncReadOriginalBackupForKind:EXInjectorTargetKindShaders error:&backupError];
    if (!originalData.length) {
        return EXInjectorFailure(EXErrorCodeBackupFailed,
            backupError.localizedDescription ?: @"O backup local do arquivo original está corrompido. Nada foi alterado.",
            YES, NO, backupError);
    }
    if (previousData.length == originalData.length && EXDigestsEqual(previousSha, EXSHA1HexString(originalData))) {
        // Already original (e.g. a previous restore wrote the bytes but did not
        // update metadata): record it and succeed.
        [self _syncClearAppliedMetadataForKind:EXInjectorTargetKindShaders];
        return nil;
    }

    __block NSString *rollbackWriteError = nil;
    BOOL (^rollbackToPrevious)(void) = ^BOOL{
        NSString *writeError = nil;
        if (!EX_syncWritePath(targetPath, previousData, &writeError)) {
            wq_log(@"EXTERNAL: rollback do restore falhou: %@", writeError ?: @"?");
            rollbackWriteError = writeError.length ? writeError : @"falha desconhecida";
            return NO;
        }
        NSData *check = EX_syncReadPath(targetPath, 0, NULL);
        BOOL ok = check.length == previousData.length && EXDigestsEqual(EXSHA1HexString(check), previousSha);
        if (!ok) rollbackWriteError = @"rollback do restore gravou, mas a verificação SHA-1 falhou";
        return ok;
    };

    NSString *writeError = nil;
    BOOL wrote = EX_syncWritePath(targetPath, originalData, &writeError);
    if (!wrote) {
        wq_log(@"EXTERNAL: wq_write (restore) falhou em %@: %@", targetPath, writeError ?: @"?");
        NSString *route = [self _routeName];
        NSData *nowData = EX_syncReadPath(targetPath, 0, NULL);
        if (nowData.length == originalData.length && EXDigestsEqual(EXSHA1HexString(nowData), EXSHA1HexString(originalData))) {
            [self _syncClearAppliedMetadataForKind:EXInjectorTargetKindShaders];
            return nil;
        }
        if (nowData.length == previousData.length && EXDigestsEqual(EXSHA1HexString(nowData), previousSha)) {
            targetUnchanged = YES;
            [self ex_recordWriteDiagnosticForStage:@"restore" target:targetPath error:writeError
                                            result:@"alvo_intacto" rollbackError:nil];
            return fail(EXErrorCodeRestoreFailed,
                [@"Não foi possível restaurar o arquivo original. O arquivo do jogo continua com o asset atual. "
                 @"Feche o Free Fire completamente e tente novamente."
                 stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"restore", route, nil)]);
        }
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            [self ex_recordWriteDiagnosticForStage:@"restore" target:targetPath error:writeError
                                            result:@"estado_anterior_mantido" rollbackError:nil];
            return fail(EXErrorCodeRestoreFailed,
                [@"Não foi possível restaurar o arquivo original; o estado anterior foi mantido. "
                 @"Feche o Free Fire completamente e tente novamente."
                 stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"restore", route, nil)]);
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        [self ex_recordWriteDiagnosticForStage:@"restore" target:targetPath error:writeError
                                        result:@"rollback_falhou" rollbackError:rollbackWriteError];
        return fail(EXErrorCodeRollbackFailed,
            [@"Não foi possível restaurar o arquivo original e o estado anterior não pôde ser confirmado. "
             @"Feche o Free Fire e abra o app novamente."
             stringByAppendingString:EXWriteFailureDetailSuffix(writeError, @"restore", route, rollbackWriteError)]);
    }

    NSString *verifyReadError = nil;
    NSData *verifyData = EX_syncReadPath(targetPath, 0, &verifyReadError);
    BOOL verified = verifyData.length == originalData.length &&
                    EXDigestsEqual(EXSHA1HexString(verifyData), EXSHA1HexString(originalData));
    if (!verified) {
        wq_log(@"EXTERNAL: verificacao pos-restore falhou em %@ (lido %lu bytes, esperado %lu)",
               targetPath, (unsigned long)verifyData.length, (unsigned long)originalData.length);
        if (rollbackToPrevious()) {
            targetUnchanged = YES;
            return fail(EXErrorCodeRestoreFailed,
                @"A verificação da restauração falhou; o arquivo anterior foi mantido. "
                 "Feche o Free Fire completamente e tente novamente.");
        }
        targetUnchanged = NO;
        rollbackFailed = YES;
        return fail(EXErrorCodeRollbackFailed,
            @"A verificação da restauração falhou e o estado anterior não pôde ser confirmado. "
             "Feche o Free Fire e abra o app novamente.");
    }

    // The file is verified as the original bytes. Clear the applied record;
    // even if metadata cannot be updated, the state is detected as Original
    // because the current hash equals the recorded original hash.
    [self _syncClearAppliedMetadataForKind:EXInjectorTargetKindShaders];
    wq_log(@"EXTERNAL: original restaurado e verificado %@ (nome original %@, sha1 %@, %llu bytes)",
           targetPath, originalFilename ?: @"?", EXSHA1HexString(originalData), (unsigned long long)originalData.length);
    return nil;
}

- (void)restoreOriginalWithCompletion:(void (^)(NSError *_Nullable error))completion
{
    [self restoreOriginalForAsset:nil completion:completion];
}

- (void)restoreOriginalForAsset:(nullable EXAssetInfo *)activeAsset
                     completion:(void (^)(NSError *_Nullable error))completion
{
    if (!completion) return;
    dispatch_async(self.workQueue, ^{
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        // task-89: shaders.* asset => restore ONLY the independent shaders
        // backup; assetindexer/nil => legacy HS path.
        BOOL shaderTarget = activeAsset != nil &&
            ([EXInjector targetKindForAssetFilename:activeAsset.filename] == EXInjectorTargetKindShaders ||
             EXFunctionIdentifierIsHologram(activeAsset.identifier));
        NSError *error = shaderTarget ? [self _syncRestoreShaderOriginalForAsset:activeAsset]
                                      : [self _syncRestoreOriginalForAsset:activeAsset];
        wq_log(@"EXTERNAL: restore terminou em %.0f ms%@", (CFAbsoluteTimeGetCurrent() - start) * 1000.0,
               error ? [NSString stringWithFormat:@" (falha codigo %ld)", (long)error.code] : @"");
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
    });
}


- (void)currentLocalStateForTargetKind:(EXInjectorTargetKind)kind
                           completion:(void (^)(EXLocalApplyState *_Nullable localState,
                                                NSError *_Nullable error))completion
{
    if (!completion) return;
    dispatch_async(self.workQueue, ^{
        NSError *error = nil;
        EXLocalApplyState *state = [self _syncLoadLocalStateForKind:kind error:&error];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(state, error); });
    });
}

- (void)restoreOriginalForTargetKind:(EXInjectorTargetKind)kind
                          completion:(void (^)(NSError *_Nullable error))completion
{
    if (!completion) return;
    dispatch_async(self.workQueue, ^{
        NSError *error = kind == EXInjectorTargetKindShaders
            ? [self _syncRestoreShaderOriginalForAsset:nil]
            : [self _syncRestoreOriginalForAsset:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
    });
}

#pragma mark - Full container backup (task-39)

#if !EXTERNAL_SIMULATOR
static dispatch_queue_t EXContainerBackupQueue(void)
{
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_queue_attr_t attr = dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0);
        queue = dispatch_queue_create("com.proxyremote.externalios.container-backup", attr);
    });
    return queue;
}
#endif

static NSString *EXCanonicalVarPathForCompare(NSString *path)
{
    if ([path hasPrefix:@"/var/"]) return [@"/private" stringByAppendingString:path];
    return path ?: @"";
}

static NSString *EXFormatBackupSize(unsigned long long bytes)
{
    if (bytes >= 1024ULL * 1024ULL * 1024ULL) {
        return [NSString stringWithFormat:@"%.2f GB", (double)bytes / (1024.0 * 1024.0 * 1024.0)];
    }
    if (bytes >= 1024ULL * 1024ULL) {
        return [NSString stringWithFormat:@"%.1f MB", (double)bytes / (1024.0 * 1024.0)];
    }
    if (bytes >= 1024ULL) return [NSString stringWithFormat:@"%.1f KB", (double)bytes / 1024.0];
    return [NSString stringWithFormat:@"%llu B", bytes];
}

static unsigned long long EXAvailableBytesAtPath(NSString *path)
{
    NSError *error = nil;
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfFileSystemForPath:path error:&error];
    id freeValue = attrs[NSFileSystemFreeSize];
    if (![freeValue isKindOfClass:NSNumber.class]) return 0;
    return [(NSNumber *)freeValue unsignedLongLongValue];
}

/// Reads a symlink target. On the bad_query route (without MHA) a per-path
/// grant is consumed first; other routes use plain readlink (kernel/MHA) or
/// the WQ-granted FS context. Returns nil when the link cannot be read.
static NSString *EXReadSymlinkTargetWithRoute(NSString *path)
{
    int64_t handle = -1;
    if ([EXBadQuery isActive] && ![EXMHA isActive] && ![EXKernelExploit isActive]) {
        handle = [EXBadQuery grantPath:path];
    }
    char buffer[PATH_MAX];
    ssize_t length = readlink(path.fileSystemRepresentation, buffer, sizeof(buffer) - 1);
    if (handle >= 0) [EXBadQuery releaseHandle:handle];
    if (length <= 0) return nil;
    buffer[length] = '\0';
    return [NSString stringWithUTF8String:buffer];
}

/// Copies one regular file into the staging tree. wq_copy_to_local streams in
/// chunks (no GB-sized NSData in memory), verifies the source did not change
/// and publishes atomically; on bad_query (without MHA) a per-file grant is
/// consumed first. The assetindexer target is copied from original.bin so the
/// full-container backup always keeps the ORIGINAL bytes even if a toggle is
/// applied while the copy runs.
- (BOOL)_syncCopyContainerFile:(NSString *)srcPath
                      toStaging:(NSString *)dstPath
                     targetPath:(NSString *)targetPath
                   originalPath:(NSString *)originalPath
                    originalSize:(unsigned long long)originalSize
                           error:(NSError *_Nullable *_Nullable)outError
{
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *fmError = nil;
    if (![fm createDirectoryAtPath:dstPath.stringByDeletingLastPathComponent
       withIntermediateDirectories:YES attributes:nil error:&fmError]) {
        if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
            @"Não foi possível criar a pasta do backup do container.", fmError);
        return NO;
    }
    if ([EXCanonicalVarPathForCompare(srcPath) isEqualToString:EXCanonicalVarPathForCompare(targetPath)]) {
        if (!originalPath.length || originalSize == 0) {
            if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
                @"O original do assetindexer não está disponível para o backup do container.");
            return NO;
        }
        if (![fm copyItemAtPath:originalPath toPath:dstPath error:&fmError]) {
            if (outError) *outError = EXMakeErrorWithCause(EXErrorCodeBackupFailed,
                @"Não foi possível copiar o assetindexer original para o backup do container.", fmError);
            return NO;
        }
        NSDictionary *attrs = [fm attributesOfItemAtPath:dstPath error:&fmError];
        unsigned long long copied = [attrs[NSFileSize] isKindOfClass:NSNumber.class]
            ? [(NSNumber *)attrs[NSFileSize] unsignedLongLongValue] : 0;
        if (copied != originalSize) {
            [fm removeItemAtPath:dstPath error:NULL];
            if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
                @"O assetindexer original copiado para o backup do container não confere em tamanho.");
            return NO;
        }
        return YES;
    }
    int64_t grantHandle = -1;
    if ([EXBadQuery isActive] && ![EXMHA isActive] && ![EXKernelExploit isActive]) {
        grantHandle = [EXBadQuery grantPath:srcPath];
    }
    NSString *copyError = nil;
    BOOL ok = wq_copy_to_local(srcPath, dstPath, &copyError);
    if (grantHandle >= 0) [EXBadQuery releaseHandle:grantHandle];
    // task-45: under MHA-only (CM_index=0, flags never learned) the wq engine
    // may not be able to grant the file, while the MHA-C2 container token
    // already covers it. The full-container backup is a non-fatal safety copy;
    // fall back to a plain Foundation copy through the active MHA extension.
    if (!ok && [EXMHA isActive] && ![EXKernelExploit isActive]) {
        NSError *mhaError = nil;
        [fm removeItemAtPath:dstPath error:NULL];
        if ([fm copyItemAtPath:srcPath toPath:dstPath error:&mhaError]) {
            ok = YES;
            wq_log(@"EXTERNAL: backup do container copiado via MHA-C2 (fallback): %@",
                   srcPath.lastPathComponent ?: srcPath);
        } else if (mhaError.localizedDescription.length) {
            copyError = mhaError.localizedDescription;
        }
    }
    if (!ok) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            [NSString stringWithFormat:@"cópia de %@ falhou (%@)", srcPath.lastPathComponent ?: srcPath,
             copyError ?: @"erro desconhecido"]);
        return NO;
    }
    return YES;
}

/// Starts (or retries) the full-container backup on a DEDICATED utility queue.
/// Never called on the main thread; never blocks prepareAccess/apply/restore
/// (the assetindexer baseline is on self.workQueue; the full copy is separate).
/// Idempotent: a completed manifest for the same container + same assetindexer
/// original is reused without copying; an in-flight backup is not duplicated.
/// All failures are diagnostic-only (state Failed + status text + log).
- (void)_startContainerBackupIfNeededForContainer:(NSString *_Nullable)containerPath
                                       targetPath:(NSString *_Nullable)targetPath
                                    baselineReady:(BOOL)baselineReady
{
#if EXTERNAL_SIMULATOR
    (void)containerPath;
    (void)targetPath;
    (void)baselineReady;
    return; // no real container in the simulator / EX_DEBUG_MOCK: no-op
#else
    if (!baselineReady) {
        if (self.containerBackupState != EXContainerBackupStateRunning &&
            self.containerBackupState != EXContainerBackupStateScanning &&
            self.containerBackupState != EXContainerBackupStateCompleted) {
            NSString *text = @"Backup do container: falhou — baseline do assetindexer indisponível; será tentado novamente.";
            self.containerBackupState = EXContainerBackupStateFailed;
            self.containerBackupStatusText = text;
            self.containerBackupDiagnostic = text;
            wq_log(@"EXTERNAL: %@", text);
        }
        return;
    }
    if (!containerPath.length || !targetPath.length) {
        NSString *text = @"Backup do container: falhou — container ou assetindexer não resolvido.";
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        wq_log(@"EXTERNAL: %@", text);
        return;
    }
    @synchronized (self) {
        if (_containerBackupInFlight) {
            wq_log(@"EXTERNAL: backup do container ja em andamento; nao duplicar");
            return;
        }
        _containerBackupInFlight = YES;
    }
    dispatch_async(EXContainerBackupQueue(), ^{
        NSError *error = nil;
        BOOL ok = [self _syncRunContainerBackupForContainer:containerPath targetPath:targetPath error:&error];
        @synchronized (self) { self->_containerBackupInFlight = NO; }
        if (!ok) {
            wq_log(@"EXTERNAL: backup do container terminou com falha: %@",
                   error.localizedDescription ?: self.containerBackupStatusText ?: @"?");
        }
    });
#endif
}

/// Synchronous worker (runs on EXContainerBackupQueue only). Copies the whole
/// game container into backup/container/files via a staging folder; writes the
/// manifest only when complete, archives an older backup, and updates the
/// containerBackup* properties as it goes.
- (BOOL)_syncRunContainerBackupForContainer:(NSString *)containerPath
                                 targetPath:(NSString *)targetPath
                                      error:(NSError *_Nullable *_Nullable)outError
{
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *backupDir = [EXInjector backupDirectoryPath];
    NSString *containerBackupDir = [EXInjector containerBackupDirectoryPath];
    NSString *manifestPath = containerBackupDir.length
        ? [containerBackupDir stringByAppendingPathComponent:EXContainerBackupManifestName] : nil;
    self.containerBackupManifestPath = manifestPath;
    if (!backupDir.length || !containerBackupDir.length || !manifestPath.length) {
        NSString *text = @"Backup do container: falhou — pasta de backup indisponível.";
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }
    NSError *fmError = nil;
    if (!EXEnsureDirectory(backupDir, &fmError)) {
        NSString *text = [NSString stringWithFormat:@"Backup do container: falhou — %@",
                          fmError.localizedDescription ?: @"pasta de backup indisponível"];
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }
    NSDictionary *meta = EXReadMetadataDictionary(backupDir, NULL);
    BOOL metaValid = EXMetadataIsValid(meta);
    NSString *originalSha = metaValid ? EXMetaOriginalSha1Hex(meta) : nil;
    NSString *originalPath = EXOriginalPath(backupDir);
    unsigned long long originalSize = metaValid ? EXMetaOriginalSize(meta) : 0;
    BOOL originalAvailable = originalSha.length > 0 && originalSize > 0 &&
        [fm fileExistsAtPath:originalPath];

    // ---- Reuse a completed backup for the same container + original? ------
    NSDictionary *existing = nil;
    NSData *existingData = [NSData dataWithContentsOfFile:manifestPath];
    if (existingData.length) {
        id json = [NSJSONSerialization JSONObjectWithData:existingData options:0 error:NULL];
        if ([json isKindOfClass:NSDictionary.class]) existing = (NSDictionary *)json;
    }
    NSString *oldContainer = [existing[@"container_path"] isKindOfClass:NSString.class] ? existing[@"container_path"] : nil;
    NSString *oldTarget = [existing[@"assetindexer_target"] isKindOfClass:NSString.class] ? existing[@"assetindexer_target"] : nil;
    NSString *oldSha = [existing[@"assetindexer_original_sha1"] isKindOfClass:NSString.class] ? existing[@"assetindexer_original_sha1"] : nil;
    BOOL oldCompleted = [existing[@"completed"] isKindOfClass:NSNumber.class] && [(NSNumber *)existing[@"completed"] boolValue];
    NSString *filesDir = [containerBackupDir stringByAppendingPathComponent:EXContainerBackupFilesFolderName];
    BOOL isDir = NO;
    BOOL filesExist = [fm fileExistsAtPath:filesDir isDirectory:&isDir] && isDir;
    BOOL sameContainer = oldContainer.length &&
        [EXCanonicalVarPathForCompare(oldContainer) isEqualToString:EXCanonicalVarPathForCompare(containerPath)];
    BOOL sameTarget = oldTarget.length &&
        [EXCanonicalVarPathForCompare(oldTarget) isEqualToString:EXCanonicalVarPathForCompare(targetPath)];
    BOOL sameSha = oldSha.length && originalSha.length && [oldSha caseInsensitiveCompare:originalSha] == NSOrderedSame;
    if (oldCompleted && filesExist && sameContainer && sameTarget && sameSha) {
        NSUInteger oldFiles = [existing[@"file_count"] isKindOfClass:NSNumber.class]
            ? [(NSNumber *)existing[@"file_count"] unsignedIntegerValue] : 0;
        unsigned long long oldBytes = [existing[@"total_bytes"] isKindOfClass:NSNumber.class]
            ? [(NSNumber *)existing[@"total_bytes"] unsignedLongLongValue] : 0;
        self.containerBackupFileCount = oldFiles;
        self.containerBackupTotalBytes = oldBytes;
        self.containerBackupCopiedBytes = oldBytes;
        self.containerBackupState = EXContainerBackupStateCompleted;
        self.containerBackupStatusText = [NSString stringWithFormat:
            @"Backup do container: concluído (reutilizado, %lu arquivos, %@)",
            (unsigned long)oldFiles, EXFormatBackupSize(oldBytes)];
        self.containerBackupDiagnostic = @"Manifest completo e mesmo container/assetindexer original; a cópia não foi refeita.";
        wq_log(@"EXTERNAL: %@", self.containerBackupStatusText);
        return YES;
    }
    if (!originalAvailable) {
        NSString *text = @"Backup do container: falhou — baseline do assetindexer (original.bin) indisponível.";
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }

    // ---- Scan: count files/bytes and check free space ---------------------
    self.containerBackupState = EXContainerBackupStateScanning;
    self.containerBackupStatusText = @"Backup do container: analisando arquivos…";
    self.containerBackupDiagnostic = nil;
    self.containerBackupFileCount = 0;
    self.containerBackupTotalBytes = 0;
    self.containerBackupCopiedBytes = 0;
    wq_log(@"EXTERNAL: backup do container iniciando — analisando %@", containerPath);

    struct stat rootStat;
    if (!EX_syncStatPath(containerPath, &rootStat) || !S_ISDIR(rootStat.st_mode)) {
        NSString *text = @"Backup do container: falhou — container do Free Fire inacessível.";
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }
    // Each entry: rel (path relative to container), kind (0 file, 1 dir, 2 symlink), size.
    NSMutableArray<NSDictionary *> *entries = [NSMutableArray array];
    NSMutableArray<NSString *> *dirs = [NSMutableArray arrayWithObject:@""]; // relative dirs to scan
    NSUInteger fileCount = 0, dirCount = 0, symlinkCount = 0, skippedSpecial = 0, skippedSymlinks = 0;
    unsigned long long sourceTotal = 0, targetCurrentSize = 0;
    BOOL targetSeen = NO;
    BOOL scanFailed = NO;
    NSString *scanReason = nil;
    NSUInteger scannedDirs = 0;
    while (dirs.count > 0 && !scanFailed) {
        NSString *relDir = dirs.lastObject;
        [dirs removeLastObject];
        NSString *absDir = relDir.length ? [containerPath stringByAppendingPathComponent:relDir] : containerPath;
        NSString *listError = nil;
        NSArray<NSString *> *names = EX_syncListDir(absDir, &listError);
        if (names == nil) {
            scanFailed = YES;
            scanReason = [NSString stringWithFormat:@"não foi possível listar %@ (%@)",
                          relDir.length ? relDir : @".", listError ?: @"sem permissão"];
            break;
        }
        scannedDirs++;
        if (scannedDirs % 200 == 0) {
            self.containerBackupStatusText = [NSString stringWithFormat:
                @"Backup do container: analisando… (%lu pastas, %lu arquivos)",
                (unsigned long)scannedDirs, (unsigned long)fileCount];
        }
        for (NSString *name in names) {
            if (!name.length || [name isEqualToString:@"."] || [name isEqualToString:@".."]) continue;
            NSString *rel = relDir.length ? [relDir stringByAppendingPathComponent:name] : name;
            if (relDir.length == 0 && [name isEqualToString:EXContainerIdentityMetadataName]) continue; // iOS-owned
            NSString *abs = [containerPath stringByAppendingPathComponent:rel];
            if ([EXCanonicalVarPathForCompare(abs) hasPrefix:EXCanonicalVarPathForCompare(backupDir)]) continue;
            struct stat st;
            if (!EX_syncStatPath(abs, &st)) {
                scanFailed = YES;
                scanReason = [NSString stringWithFormat:@"não foi possível ler atributos de %@", rel];
                break;
            }
            if (S_ISLNK(st.st_mode)) {
                symlinkCount++;
                [entries addObject:@{ @"rel": rel, @"kind": @2, @"size": @(0) }];
            } else if (S_ISDIR(st.st_mode)) {
                dirCount++;
                [entries addObject:@{ @"rel": rel, @"kind": @1, @"size": @(0) }];
                [dirs addObject:rel];
            } else if (S_ISREG(st.st_mode)) {
                fileCount++;
                unsigned long long sz = (unsigned long long)st.st_size;
                sourceTotal += sz;
                if ([EXCanonicalVarPathForCompare(abs) isEqualToString:EXCanonicalVarPathForCompare(targetPath)]) {
                    targetSeen = YES;
                    targetCurrentSize = sz;
                }
                [entries addObject:@{ @"rel": rel, @"kind": @0, @"size": @(sz) }];
            } else {
                skippedSpecial++; // sockets/fifos/devices: not copyable content
            }
        }
    }
    if (scanFailed) {
        NSString *text = [NSString stringWithFormat:@"Backup do container: falhou — %@", scanReason ?: @"falha ao analisar"];
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }
    // The assetindexer target is written from original.bin: budget its original
    // size, not the current (possibly injected) size.
    unsigned long long expectedTotal = sourceTotal;
    if (targetSeen) expectedTotal = (sourceTotal - targetCurrentSize) + originalSize;

    unsigned long long freeBytes = EXAvailableBytesAtPath(backupDir);
    unsigned long long reserve = expectedTotal / 10ULL;
    if (reserve < EXContainerBackupMinReserveBytes) reserve = EXContainerBackupMinReserveBytes;
    if (freeBytes == 0 || expectedTotal > (unsigned long long)(-1) - reserve ||
        freeBytes < expectedTotal + reserve) {
        NSString *text = [NSString stringWithFormat:
            @"Backup do container: falhou — espaço insuficiente (precisa de %@ + reserva %@, livre %@).",
            EXFormatBackupSize(expectedTotal), EXFormatBackupSize(reserve), EXFormatBackupSize(freeBytes)];
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        self.containerBackupFileCount = fileCount;
        self.containerBackupTotalBytes = expectedTotal;
        wq_log(@"EXTERNAL: %@", text);
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed, text);
        return NO;
    }
    wq_log(@"EXTERNAL: backup do container: %lu arquivos, %lu pastas, %lu links, %llu bytes; livre %@",
           (unsigned long)fileCount, (unsigned long)dirCount, (unsigned long)symlinkCount,
           expectedTotal, EXFormatBackupSize(freeBytes));

    // ---- Copy into a staging folder (all-or-nothing publication) ----------
    NSString *stagingDir = [backupDir stringByAppendingPathComponent:EXContainerBackupStagingFolderName];
    if ([fm fileExistsAtPath:stagingDir]) [fm removeItemAtPath:stagingDir error:NULL];
    if (![fm createDirectoryAtPath:stagingDir withIntermediateDirectories:YES attributes:nil error:&fmError]) {
        NSString *text = [NSString stringWithFormat:@"Backup do container: falhou — %@",
                          fmError.localizedDescription ?: @"não foi possível criar a pasta temporária"];
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }
    NSString *stagingFilesDir = [stagingDir stringByAppendingPathComponent:EXContainerBackupFilesFolderName];
    if (![fm createDirectoryAtPath:stagingFilesDir withIntermediateDirectories:YES attributes:nil error:&fmError]) {
        NSString *text = [NSString stringWithFormat:@"Backup do container: falhou — %@",
                          fmError.localizedDescription ?: @"não foi possível criar a pasta de arquivos"];
        [fm removeItemAtPath:stagingDir error:NULL];
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }
    self.containerBackupState = EXContainerBackupStateRunning;
    self.containerBackupFileCount = fileCount;
    self.containerBackupTotalBytes = expectedTotal;
    self.containerBackupCopiedBytes = 0;
    self.containerBackupStatusText = [NSString stringWithFormat:
        @"Backup do container: em andamento (0/%lu arquivos)", (unsigned long)fileCount];
    wq_log(@"EXTERNAL: %@", self.containerBackupStatusText);

    NSUInteger copiedFiles = 0;
    unsigned long long copiedBytes = 0;
    NSUInteger nextLogAt = fileCount > 0 ? MAX((NSUInteger)1, fileCount / 10) : 1;
    NSString *copyFailure = nil;
    for (NSDictionary *entry in entries) {
        NSString *rel = entry[@"rel"];
        NSInteger kind = [entry[@"kind"] integerValue];
        NSString *src = [containerPath stringByAppendingPathComponent:rel];
        NSString *dst = [stagingFilesDir stringByAppendingPathComponent:rel];
        if (kind == 1) {
            if (![fm createDirectoryAtPath:dst withIntermediateDirectories:YES attributes:nil error:&fmError]) {
                copyFailure = [NSString stringWithFormat:@"pasta %@: %@", rel, fmError.localizedDescription ?: @"?"];
                break;
            }
            continue;
        }
        if (kind == 2) {
            NSString *linkTarget = EXReadSymlinkTargetWithRoute(src);
            if (!linkTarget.length) { skippedSymlinks++; continue; }
            if (![fm createDirectoryAtPath:dst.stringByDeletingLastPathComponent
                  withIntermediateDirectories:YES attributes:nil error:&fmError]) {
                copyFailure = [NSString stringWithFormat:@"pasta de %@: %@", rel, fmError.localizedDescription ?: @"?"];
                break;
            }
            if (![fm createSymbolicLinkAtPath:dst withDestinationPath:linkTarget error:&fmError]) {
                skippedSymlinks++; // metadata-only link: do not fail the whole backup
                continue;
            }
            continue;
        }
        NSError *copyError = nil;
        if (![self _syncCopyContainerFile:src toStaging:dst targetPath:targetPath
                             originalPath:originalPath originalSize:originalSize error:&copyError]) {
            copyFailure = [NSString stringWithFormat:@"%@: %@", rel,
                           copyError.localizedDescription ?: @"erro desconhecido"];
            break;
        }
        copiedFiles++;
        NSDictionary *attrs = [fm attributesOfItemAtPath:dst error:NULL];
        unsigned long long copied = [attrs[NSFileSize] isKindOfClass:NSNumber.class]
            ? [(NSNumber *)attrs[NSFileSize] unsignedLongLongValue] : 0;
        copiedBytes += copied;
        self.containerBackupCopiedBytes = copiedBytes;
        self.containerBackupStatusText = [NSString stringWithFormat:
            @"Backup do container: em andamento (%lu/%lu arquivos, %@)",
            (unsigned long)copiedFiles, (unsigned long)fileCount, EXFormatBackupSize(copiedBytes)];
        if (copiedFiles >= nextLogAt || copiedFiles == fileCount) {
            wq_log(@"EXTERNAL: %@", self.containerBackupStatusText);
            nextLogAt = copiedFiles + MAX((NSUInteger)1, fileCount / 10);
        }
    }
    if (copyFailure.length) {
        [fm removeItemAtPath:stagingDir error:NULL];
        NSString *text = [NSString stringWithFormat:
            @"Backup do container: falhou após %lu/%lu arquivos — %@",
            (unsigned long)copiedFiles, (unsigned long)fileCount, copyFailure];
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        wq_log(@"EXTERNAL: %@", text);
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed, text);
        return NO;
    }

    // ---- Manifest (only after every item was copied) ----------------------
    long long now = (long long)[NSDate.date timeIntervalSince1970];
    NSDictionary *manifest = @{
        @"version": @1,
        @"kind": @"container",
        @"completed": @YES,
        @"container_path": containerPath ?: @"",
        @"created_at": @(now),
        @"completed_at": @(now),
        @"file_count": @(copiedFiles),
        @"directory_count": @(dirCount),
        @"symlink_count": @(symlinkCount),
        @"skipped_special": @(skippedSpecial),
        @"skipped_symlinks": @(skippedSymlinks),
        @"total_bytes": @(copiedBytes),
        @"copied_bytes": @(copiedBytes),
        @"source_bytes": @(sourceTotal),
        @"free_bytes_at_start": @(freeBytes),
        @"assetindexer_target": targetPath ?: @"",
        @"assetindexer_original_sha1": originalSha ?: @"",
        @"excluded": @[EXContainerIdentityMetadataName],
    };
    NSData *manifestData = [NSJSONSerialization dataWithJSONObject:manifest
        options:NSJSONWritingPrettyPrinted error:&fmError];
    NSString *stagingManifest = [stagingDir stringByAppendingPathComponent:EXContainerBackupManifestName];
    if (!manifestData.length || ![manifestData writeToFile:stagingManifest options:NSDataWritingAtomic error:&fmError]) {
        [fm removeItemAtPath:stagingDir error:NULL];
        NSString *text = [NSString stringWithFormat:@"Backup do container: falhou — %@",
                          fmError.localizedDescription ?: @"não foi possível gravar o manifest"];
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }

    // ---- Publish: archive older backup, then move staging into place ------
    if ([fm fileExistsAtPath:containerBackupDir]) {
        NSString *archiveRoot = [backupDir stringByAppendingPathComponent:EXArchiveFolderName];
        NSString *stamp = [NSString stringWithFormat:@"%@-%@", EXTimestampString(),
                           [[NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""] substringToIndex:8]];
        NSString *archiveDest = [[archiveRoot stringByAppendingPathComponent:stamp]
            stringByAppendingPathComponent:EXContainerBackupFolderName];
        if ([fm fileExistsAtPath:archiveDest]) {
            archiveDest = [[archiveRoot stringByAppendingPathComponent:
                [stamp stringByAppendingString:NSUUID.UUID.UUIDString]] stringByAppendingPathComponent:EXContainerBackupFolderName];
        }
        if (![fm createDirectoryAtPath:archiveDest.stringByDeletingLastPathComponent
              withIntermediateDirectories:YES attributes:nil error:&fmError] ||
            ![fm moveItemAtPath:containerBackupDir toPath:archiveDest error:&fmError]) {
            [fm removeItemAtPath:stagingDir error:NULL];
            NSString *text = [NSString stringWithFormat:@"Backup do container: falhou — não foi possível arquivar o backup anterior (%@)",
                              fmError.localizedDescription ?: @"?"];
            self.containerBackupState = EXContainerBackupStateFailed;
            self.containerBackupStatusText = text;
            self.containerBackupDiagnostic = text;
            return NO;
        }
        wq_log(@"EXTERNAL: backup anterior do container arquivado em %@", archiveDest);
    }
    if (![fm moveItemAtPath:stagingDir toPath:containerBackupDir error:&fmError]) {
        NSString *text = [NSString stringWithFormat:@"Backup do container: falhou — não foi possível publicar a cópia (%@)",
                          fmError.localizedDescription ?: @"?"];
        self.containerBackupState = EXContainerBackupStateFailed;
        self.containerBackupStatusText = text;
        self.containerBackupDiagnostic = text;
        return NO;
    }
    self.containerBackupState = EXContainerBackupStateCompleted;
    self.containerBackupCopiedBytes = copiedBytes;
    self.containerBackupTotalBytes = copiedBytes;
    self.containerBackupFileCount = copiedFiles;
    self.containerBackupStatusText = [NSString stringWithFormat:
        @"Backup do container: concluído (%lu arquivos, %@)",
        (unsigned long)copiedFiles, EXFormatBackupSize(copiedBytes)];
    self.containerBackupDiagnostic = [NSString stringWithFormat:
        @"Cópia completa do container em %@ (manifest: %@); assetindexer original incluído.",
        containerBackupDir, manifestPath];
    wq_log(@"EXTERNAL: %@", self.containerBackupStatusText);
    wq_log(@"EXTERNAL: backup do container concluido em %@ (%lu arquivos, %lu pastas, %@; manifest %@)",
           containerBackupDir, (unsigned long)copiedFiles, (unsigned long)dirCount,
           EXFormatBackupSize(copiedBytes), manifestPath);
    return YES;
}

/// Optional/manual full-container restore. NOT called by deactivate/restore:
/// deactivating a function only restores the assetindexer original (the
/// container backup is a safety copy, so game progress/updates are not
/// overwritten by default). Validates the completed manifest and copies the
/// backup files back with WQ's replace-same-named tree helper.
- (BOOL)restoreContainerBackupWithError:(NSError *_Nullable *_Nullable)outError
{
    NSString *containerBackupDir = [EXInjector containerBackupDirectoryPath];
    NSString *manifestPath = containerBackupDir.length
        ? [containerBackupDir stringByAppendingPathComponent:EXContainerBackupManifestName] : nil;
    NSData *data = manifestPath.length ? [NSData dataWithContentsOfFile:manifestPath] : nil;
    id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
    if (![json isKindOfClass:NSDictionary.class] ||
        ![(NSDictionary *)json[@"completed"] isKindOfClass:NSNumber.class] ||
        ![(NSNumber *)((NSDictionary *)json)[@"completed"] boolValue]) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup completo do container não está concluído. Nada foi restaurado.");
        return NO;
    }
    NSString *containerPath = [((NSDictionary *)json)[@"container_path"] isKindOfClass:NSString.class]
        ? ((NSDictionary *)json)[@"container_path"] : nil;
    NSString *filesDir = [containerBackupDir stringByAppendingPathComponent:EXContainerBackupFilesFolderName];
    BOOL isDir = NO;
    if (!containerPath.length || ![NSFileManager.defaultManager fileExistsAtPath:filesDir isDirectory:&isDir] || !isDir) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            @"O backup completo do container está incompleto. Nada foi restaurado.");
        return NO;
    }
    NSString *errorText = nil;
    BOOL ok = wq_copy_contents(filesDir, containerPath, &errorText);
    if (!ok) {
        if (outError) *outError = EXMakeError(EXErrorCodeBackupFailed,
            [NSString stringWithFormat:@"Não foi possível restaurar o backup completo do container (%@).",
             errorText ?: @"erro desconhecido"]);
        return NO;
    }
    wq_log(@"EXTERNAL: backup completo do container restaurado manualmente em %@", containerPath);
    return YES;
}

@end
