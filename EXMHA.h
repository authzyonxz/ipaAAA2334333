//
//  EXMHA.h
//  EXTERNAL IOS
//
//  MHA-C2 (MobileHouseArrest-PoC) bridge for the **bad_query route**
//  (iOS 26.0–26.6.1), ported from 3105 / 3105-recente:
//      exploit/mcm_bridge.{h,m}
//      helpers/ContainerStore.swift  (resolveAppContainerPath /
//                                     installedAppsFromMHACandidates /
//                                     dynamicAppIdentifiers)
//
//  With CFBundleIdentifier = com.apple.mobile.MobileHouseArrest (the hard
//  requirement in mcm_bridge.m), containermanagerd hands out a sandbox token
//  for a class-2 app container via MCMActivateContainerPath(2, bundleID, NO):
//  that discovers AND activates the com.dts.freefireth container for the
//  bad_query flow. If MHA-C2 fails (wrong bundle, MCM refuses, simulator), the
//  bad_query route still uses POSIX + bad_query grants + metadata plist, and
//  then falls back to worse_query/hotd0g — no crash, no close.
//
//  NOT used by the kernel route: iOS 17.0–18.7.1 kernel is POSIX/metadata after
//  the 3105 sandbox escape and never requires MHA-C2.
//
//  MHA-C2 credit: 3105 / 3105-recente (MobileHouseArrest-PoC, 0xjohnnydev /
//  FilzaSlop lineage as credited by the 3105 project). GPL-3.0.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXMHA : NSObject

/// YES only when: not simulator AND the running bundle is
/// com.apple.mobile.MobileHouseArrest AND mcm_bridge loaded its symbols.
+ (BOOL)isSupported;
/// YES after resolveGameContainerPath succeeded and activated the container.
@property (class, nonatomic, readonly) BOOL isActive;
/// PT-BR diagnostic of the last MHA-C2 attempt (never contains secrets).
@property (class, nonatomic, readonly, copy) NSString *lastDiagnostic;

/// 3105 ContainerStore.resolveAppContainerPath: MCMActivateContainerPath(2,
/// "com.dts.freefireth", NO) — activates the game container and returns its
/// /private/var/... path. Falls back to MCMEnumerateIdentifiersForClass(2) +
/// MCMContainerPathForIdentifier when the direct lookup is refused. Cached for
/// the launch. Returns nil when MHA-C2 is unavailable/refused.
+ (nullable NSString *)resolveGameContainerPath;
/// Same lookup for an arbitrary app bundle id (diagnostics / candidate scan).
+ (nullable NSString *)containerPathForIdentifier:(NSString *)bundleID;
/// MCMEnumerateIdentifiersForClass(2, 1024) — class-2 app container ids.
+ (NSArray<NSString *> *)enumerateAppIdentifiers;
/// YES for /private/var/mobile/Containers/Data/Application/<UUID> (or /var/...).
+ (BOOL)isApplicationContainerPath:(nullable NSString *)path;

@end

NS_ASSUME_NONNULL_END
