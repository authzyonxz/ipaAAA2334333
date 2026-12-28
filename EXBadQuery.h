//
//  EXBadQuery.h
//  EXTERNAL IOS
//
//  bad_query sandbox-grant route for iOS 26.0–26.6.1.
//
//  Source: **3105 / 3105-recente** `ThreeOneOSFive/exploit/bad_query.c` + `.h`
//  (GPL-3.0; SHA-256 preserved byte-for-byte in exploit/). The grant
//  semantics follow 3105 SandboxAccess/SandboxAccess probe:
//      handle = bad_query(path, true, NULL, false)   // class 13 systemgroup
//                                                     // mobilegestaltcache
//                                                     // + part-domain traversal
//      bad_query_release(handle)
//  bad_query_list(path, maxInode) is the fsgetpath inode-list fallback used
//  when a plain opendir after the grant is refused (3105 ContainerStore).
//
//  Route matrix: iOS 26.0–26.6.1 only. 26.7+ / 27.x keep worse_query; 15/16,
//  18.7.2+ and 27.3 beta 2+ keep hotd0g; 17/18.0–18.7.1 use the kernel route.
//  bad_query needs NO user unlock (unlike the kernel route) and NO carrier.
//
//  Simulator: compiled to a stub (never links exploit/bad_query.c); reports
//  unsupported and does nothing.
//
//  GPL-3.0-or-later. See THIRD_PARTY_NOTICES.md.
//

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import "exploit/EXBadQueryPolicy.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EXBadQueryState) {
    EXBadQueryStateUnsupported = 0, // not iOS 26.0–26.6.1, or simulator
    EXBadQueryStateIdle,            // supported; probe not run yet
    EXBadQueryStateActive,          // probe passed / grants are in use
    EXBadQueryStateFailed,          // probe or grant failed → fallback route
};

@interface EXBadQuery : NSObject

#pragma mark Policy

/// Pure: iOS 26.0–26.6.1 only.
+ (BOOL)isSupportedForMajor:(NSInteger)major minor:(NSInteger)minor patch:(NSInteger)patch;
/// Current device: policy + never on the simulator.
+ (BOOL)isSupported;
+ (NSString *)supportSummary;
+ (nullable NSString *)unsupportedReason;

#pragma mark State (thread-safe)

@property (class, nonatomic, readonly) EXBadQueryState state;
@property (class, nonatomic, readonly) BOOL isActive;
@property (class, nonatomic, readonly, copy) NSString *statusText;
/// PT-BR diagnostic of the last probe/grant (never contains secrets).
@property (class, nonatomic, readonly, copy) NSString *lastDiagnostic;

#pragma mark Probe / grants

/// Runs the 3105 bad_query probe: grants /var/mobile/Containers/Data/Application
/// (create=true, nil group, is_group=false) and releases it. Idempotent. On
/// failure marks state Failed so EXInjector falls back to worse_query/hotd0g.
///
/// task-40 (iOS 26 root grant -4): 3105/3106 document that the App Data ROOT
/// is not grantable on every iOS 26 build (container_query returns a result
/// but container_copy_sandbox_token is NULL -> handle -4). That is NOT fatal:
///   root grant >= 0                                     -> Active (root)
///   root < 0 + [EXMHA resolveGameContainerPath] path    -> Active via MHA-C2
///   root < 0 + MHA failed + bad_query_list N > 0        -> Active via list
///   all failed                                          -> Failed (fallback)
/// The decision table is the pure C header EXBadQueryProbePolicy.h.
/// Synchronous; call off the main thread (EXInjector workQueue).
+ (BOOL)probe;
/// task-40: recovery path used by EXInjector when an earlier probe failed but
/// MHA-C2 can now resolve the game container (transient MCM refusal). Returns
/// YES and sets Active with a PT-BR diagnostic when EXMHA resolves a path.
/// Never turns Failed into Active without a real MHA-C2 container path.
+ (BOOL)tryActivateViaMHAWithReason:(nullable NSString *)reason;
/// Marks the route failed (e.g. discovery failed after a good probe).
+ (void)noteFailedWithDiagnostic:(NSString *)diagnostic;
/// bad_query(path, true, NULL, false): returns the sandbox-extension handle
/// (>= 0) or a negative bad_query error code (-255/-254/-1..-5).
+ (int64_t)grantPath:(NSString *)path;
+ (void)releaseHandle:(int64_t)handle;

#pragma mark POSIX access with per-path bad_query grants

/// Each helper grants the path, performs plain POSIX I/O, then releases the
/// handle. If the per-path grant fails (or, for read/write, the POSIX operation
/// fails) and MHA-C2 is active, it retries the same POSIX operation directly
/// (the MCM token covers the activated container); with handle < 0 it also
/// tries the direct POSIX read/list as a last resort. Same signatures/semantics
/// as the EXKernelExploit helpers and the same hard caps (256 MiB, absolute
/// path, no traversal, regular file).
+ (nullable NSData *)readFile:(NSString *)path
                     maxBytes:(NSUInteger)maxBytes
                        error:(NSString *_Nullable *_Nullable)errorText;
+ (BOOL)writeFile:(NSString *)path
             data:(NSData *)data
            error:(NSString *_Nullable *_Nullable)errorText;
+ (BOOL)fileExists:(NSString *)path;
/// Grants the path, lstat()s it and releases the grant (used by EXInjector's
/// scan/stat dispatch; the caller's path must be absolute).
+ (BOOL)statPath:(NSString *)path outStat:(struct stat *)outStat;
+ (nullable NSArray<NSString *> *)listDirectory:(NSString *)path
                                          error:(NSString *_Nullable *_Nullable)errorText;
+ (nullable NSDictionary<NSString *, NSNumber *> *)fileVersionAtPath:(NSString *)path;

/// Lists /var/mobile/Containers/Data/Application (grant when possible, else
/// bad_query_list fsgetpath fallback) and identifies com.dts.freefireth by its
/// MCM metadata plist. Metadata read tries the per-path grant, then plain
/// POSIX/MHA when the grant is refused; no root grant is required.
+ (nullable NSString *)findGameContainerPath;

@end

/// C entry points (consistent with ex_kernel_*).
FOUNDATION_EXPORT BOOL ex_bad_query_is_supported(void);
FOUNDATION_EXPORT BOOL ex_bad_query_is_active(void);

NS_ASSUME_NONNULL_END
