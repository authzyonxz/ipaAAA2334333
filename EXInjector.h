//
//  EXInjector.h
//  EXTERNAL IOS
//
//  Finds the Free Fire (com.dts.freefireth) data container and its
//  assetindexer through the WQ Files engine, creates the baseline backup of
//  the original file on the first Ready access (inside this app's Documents),
//  and reuses/validates that baseline for every apply. Writes the licensed
//  asset in place with wq_write and verifies it by reading the file back
//  (SHA-1 + size).
//  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "EXModels.h"

@class EXFunctionInfo;

NS_ASSUME_NONNULL_BEGIN

/// task-89: two independent injected targets. HS functions use assetindexer.*
/// (legacy backup dir Documents/EXTERNALIOS/backup); HOLOGRAMA ARMAS uses
/// shaders.* with its own backup dir/arquivo (backup-shaders) and never crosses
/// bytes with the assetindexer.
typedef NS_ENUM(NSInteger, EXInjectorTargetKind) {
    EXInjectorTargetKindAssetIndexer = 0,
    EXInjectorTargetKindShaders = 1,
};

/// Snapshot of the local game file compared to Documents/EXTERNALIOS/backup.
@interface EXLocalApplyState : NSObject
@property (nonatomic, readonly) EXAppliedState state;
@property (nonatomic, copy, readonly, nullable) NSString *targetPath;
/// task-72: original assetindexer path/filename recorded in the backup metadata
/// (schema 2: original_path/original_filename). Restore writes the original
/// bytes back to this exact path/name; legacy metadata falls back to
/// target_path. For baselines created here original_path == target_path.
@property (nonatomic, copy, readonly, nullable) NSString *originalPath;
@property (nonatomic, copy, readonly, nullable) NSString *originalFilename;
/// Informational only: "raw", "gzip" or "unknown" — detected from the first
/// bytes of the current target. Never used to choose the download format: the
/// app always downloads and writes the RAW modified asset.
@property (nonatomic, copy, readonly, nullable) NSString *format;
@property (nonatomic, readonly) BOOL targetExists;
@property (nonatomic, readonly) BOOL backupExists;
@property (nonatomic, copy, readonly, nullable) NSString *currentSha1Hex;
@property (nonatomic, readonly) unsigned long long currentSize;
@property (nonatomic, copy, readonly, nullable) NSString *originalSha1Hex;
@property (nonatomic, copy, readonly, nullable) NSString *appliedSha1Hex;
@property (nonatomic, copy, readonly, nullable) NSString *appliedFunctionID;
@property (nonatomic, copy, readonly, nullable) NSString *appliedFunctionName;
/// YES when state == EXAppliedStateApplied.
@property (nonatomic, readonly) BOOL isInjected;
@end

/// task-39: full-container backup state (the assetindexer baseline above is
/// separate and always created first). The full copy lives in
/// Documents/EXTERNALIOS/backup/container/{manifest.json,files/...} and is kept
/// as a safety copy: deactivating a function still restores only the
/// assetindexer original (restoreContainerBackupWithError: is ready but NOT
/// called by default).
typedef NS_ENUM(NSInteger, EXContainerBackupState) {
    EXContainerBackupStateIdle = 0,
    /// Counting files/bytes and checking free space.
    EXContainerBackupStateScanning = 1,
    /// Copying files into the staging folder (progress in statusText).
    EXContainerBackupStateRunning = 2,
    EXContainerBackupStateCompleted = 3,
    EXContainerBackupStateFailed = 4,
};

@interface EXInjector : NSObject

@property (class, nonatomic, readonly) EXInjector *sharedInjector;

/// Last human-readable access diagnostic (PT-BR). Set before a prepare/locate
/// completion is delivered on the main thread; safe to read from there.
@property (nonatomic, copy, readonly, nullable) NSString *lastAccessDetail;
/// task-39: last baseline-backup diagnostic (PT-BR) from the first Ready access
/// or from an apply. "baseline criado no primeiro acesso" / "backup
/// reutilizado" are logged with wq_log; a baseline failure never turns a Ready
/// access into an error (the apply retries the backup before writing).
@property (nonatomic, copy, readonly, nullable) NSString *lastBaselineDiagnostic;
/// task-50: last write-failure diagnostic from apply/restore (PT-BR), e.g.
/// "write: etapa=apply alvo=assetindexer rota=worse_query writeError=Operation
/// not permitted (errno 1) resultado=alvo_intacto ...". The real wq_write errno
/// was previously only in wq_log; the Conta footer and "Copiar diagnóstico"
/// include this line. It never contains a container UUID or credentials.
@property (nonatomic, copy, readonly, nullable) NSString *lastWriteDiagnostic;
/// Full-container backup (task-39): state, PT-BR status ("Backup do container:
/// em andamento/concluído/falhou (x/y)"), diagnostic, manifest location and
/// counters. Updated from the dedicated background queue; safe to read on main.
@property (atomic, readonly) EXContainerBackupState containerBackupState;
@property (atomic, copy, readonly, nullable) NSString *containerBackupStatusText;
@property (atomic, copy, readonly, nullable) NSString *containerBackupDiagnostic;
@property (atomic, copy, readonly, nullable) NSString *containerBackupManifestPath;
@property (atomic, readonly) NSUInteger containerBackupFileCount;
@property (atomic, readonly) unsigned long long containerBackupTotalBytes;
@property (atomic, readonly) unsigned long long containerBackupCopiedBytes;
/// YES when iOS 18/27 uses hotd0g as the only route and no carrier is saved.
@property (nonatomic, readonly) BOOL needsHotdogCarrier;

#pragma mark Access

/// Runs the WQ health/access bootstrap and locates the container and the
/// assetindexer. Blocking work on a background queue; completion on main.
/// On a Ready access it also ENQUEUES (idempotently) the baseline backup of the
/// assetindexer on the same serial workQueue, before the completion is
/// delivered — so the baseline runs before any toggle/apply/restore queued
/// after Ready without holding the Session prepare watchdog open. An existing
/// valid baseline (Original/Applied) is reused, a game update archives the old
/// one and snapshots the new original. A baseline failure is reported through
/// lastBaselineDiagnostic and never turns ready into NO — apply retries it.
/// On failure the NSError code is EXErrorCodeNeedsCarrier (pick a folder),
/// EXErrorCodeUnsupportedIOS, EXErrorCodeNoContainer or EXErrorCodeTargetNotFound.
- (void)prepareAccessWithCompletion:(void (^)(BOOL ready, NSError *_Nullable error))completion;

/// Saves a FileProvider bookmark chosen in UIDocumentPicker (a folder under
/// "On My iPhone") as the hotd0g carrier. Fast; safe on the main thread.
- (BOOL)setHotdogCarrierURL:(NSURL *)url;

/// Presents the system folder picker on `viewController`, saves the chosen
/// folder through wq_hotdog_set_carrier_url and returns whether it was saved.
/// Completion is called on the main thread, after the picker is dismissed.
- (void)presentCarrierPickerFromViewController:(UIViewController *)viewController
                                    completion:(void (^)(BOOL saved, NSError *_Nullable error))completion;

/// Locates the container + assetindexer only (no persistence). Main thread
/// completion. `targetPath` is validated by magic (UnityFS\0 / 1f 8b).
- (void)locateTargetWithCompletion:(void (^)(NSString *_Nullable containerPath,
                                              NSString *_Nullable targetPath,
                                              NSError *_Nullable error))completion;

#pragma mark Apply / restore

/// Activates `function` locally: downloads the RAW asset (format=raw) and
/// validates its SHA-1/size, uses the validated original baseline (created at
/// the first Ready access or, if that failed, snapshotted here before the
/// write; a previous original backup is never overwritten while the target
/// path is the same and still matches original/applied), writes the exact raw bytes in place with
/// wq_write, reads the file back and verifies SHA-1 + size. Completion is only
/// YES when the read-back matches the downloaded raw asset. Detection of the
/// previous local magic (raw/gzip) is informative only and never blocks the
/// raw replacement; no gzip, fileinfo or manifest handling is performed.
/// On failure, error.userInfo[EXErrorUserInfoTargetUnchangedKey] tells whether
/// the file still holds exactly the bytes it had before this call.
- (void)applyFunctionAsset:(EXFunctionInfo *)function
                     token:(NSString *)token
                completion:(void (^)(NSError *_Nullable error))completion;

/// Restores the original bytes saved in Documents/EXTERNALIOS/backup, writes
/// them with wq_write and verifies the read-back. When there is no backup it
/// only succeeds if the file is not recorded as injected. Completion is only
/// YES after verification. On failure the same userInfo key tells whether the
/// file still holds the injected bytes it had before this call.
- (void)restoreOriginalWithCompletion:(void (^)(NSError *_Nullable error))completion;

/// Same as -restoreOriginalWithCompletion:, with the backend's active asset.
/// When there is no local backup (EXAppliedStateNoBackup) it verifies the
/// target against the active asset hash: if the file still holds that asset
/// there is nothing safe to restore from, so it fails with a clear error
/// instead of claiming success; if the file differs, it was not left injected
/// by this app and success is returned.
- (void)restoreOriginalForAsset:(nullable EXAssetInfo *)activeAsset
                     completion:(void (^)(NSError *_Nullable error))completion;

/// Reads the app backup metadata and the current game file (SHA-1/size) and
/// reports the local state. Background work; completion on the main thread.
- (void)currentLocalStateWithCompletion:(void (^)(EXLocalApplyState *_Nullable localState,
                                                   NSError *_Nullable error))completion;

/// task-89: same as currentLocalStateWithCompletion: for a specific target
/// (assetindexer backup dir or backup-shaders). Completion on the main thread.
- (void)currentLocalStateForTargetKind:(EXInjectorTargetKind)kind
                           completion:(void (^)(EXLocalApplyState *_Nullable localState,
                                                NSError *_Nullable error))completion;
/// task-89: restore the original of a specific target kind (independent backup;
/// never touches the other target).
- (void)restoreOriginalForTargetKind:(EXInjectorTargetKind)kind
                          completion:(void (^)(NSError *_Nullable error))completion;
/// task-89: classify a server asset filename (shaders.* => Shaders, else HS).
+ (EXInjectorTargetKind)targetKindForAssetFilename:(nullable NSString *)filename;

/// Documents/EXTERNALIOS/backup (original.bin + metadata.json); nil when the
/// Documents directory is unavailable.
+ (nullable NSString *)backupDirectoryPath;
/// task-89: Documents/EXTERNALIOS/backup-shaders (original.bin + metadata.json
/// for the HOLOGRAMA shaders target; independent from the assetindexer backup).
+ (nullable NSString *)backupShadersDirectoryPath;
/// Documents/EXTERNALIOS; nil when the Documents directory is unavailable.
+ (nullable NSString *)workingDirectoryPath;
/// Documents/EXTERNALIOS/backup/container (manifest.json + files/...); nil when
/// the Documents directory is unavailable.
+ (nullable NSString *)containerBackupDirectoryPath;

/// task-39 (optional, NOT called by default): restores the full container from
/// the completed container backup into its recorded container path. Deactivating
/// a function still restores ONLY the assetindexer original — the container
/// backup is kept as a safety copy, since overwriting the whole container could
/// discard game progress/updates. Returns NO if the manifest is missing,
/// incomplete, or the copy fails.
- (BOOL)restoreContainerBackupWithError:(NSError *_Nullable *_Nullable)outError;

@end

NS_ASSUME_NONNULL_END
