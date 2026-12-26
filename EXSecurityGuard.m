//
//  EXSecurityGuard.m
//  EXTERNAL IOS
//
//  Anti-debug / anti-hook / anti-injection checks for security v2 + task-75.
//  No secret is logged: only a numeric threat category / stable threat id when
//  the guard blocks an operation. GPL-3.0-or-later.
//

#import "EXSecurityGuard.h"
#import "WQAccess.h"
#import <TargetConditionals.h>
#import <mach-o/dyld.h>

// Apple's QA1361 struct kinfo_proc is guarded by __APPLE_API_UNSTABLE in some
// SDKs; request that API surface before <sys/sysctl.h> (Chromium/iOS does the
// same). <sys/proc.h> is optional across SDK versions: include it only when
// present, and keep a fallback for P_TRACED (Darwin value 0x00000800).
#ifndef __APPLE_API_UNSTABLE
#define __APPLE_API_UNSTABLE 1
#endif
#import <sys/sysctl.h>
#import <sys/types.h>
#if __has_include(<sys/proc.h>)
#import <sys/proc.h>
#endif
#ifndef P_TRACED
#define P_TRACED 0x00000800
#endif
#import <sys/socket.h>
#import <sys/select.h>
#import <sys/time.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#import <fcntl.h>
#import <unistd.h>
#import <stdlib.h>
#import <string.h>
#import <errno.h>

// iOS SDK does not ship <sys/ptrace.h>; declare the small Darwin ABI we use
// directly. PT_DENY_ATTACH is request 31 on Darwin (sideload build only; the
// App Store forbids it, and this app is distributed outside the App Store).
#define EX_PT_DENY_ATTACH 31
extern int ptrace(int _request, pid_t _pid, void *_addr, int _data);

// SecTask symbols (same declarations as EXDeviceInfo.m; linked via Security).
typedef struct __SecTask *EXSecTaskRef;
extern EXSecTaskRef SecTaskCreateFromSelf(CFAllocatorRef _Nullable allocator);
extern CFTypeRef _Nullable SecTaskCopyValueForEntitlement(EXSecTaskRef task, CFStringRef entitlement,
                                                          CFErrorRef _Nullable *error);
extern CFStringRef _Nullable SecTaskCopySigningIdentifier(EXSecTaskRef task, CFErrorRef _Nullable *error);

static const NSTimeInterval EXSecurityCacheSeconds = 1.0;

// task-75: expected identity of this release. scripts/verify_external_ios.py
// and tests/test_external_ios_anticrack.py assert these match Info.plist and
// EXAPIClient's EXAPIBuild; bump them together with the version.
static NSString *const EXSecurityExpectedAppVersion = @"1.2.6";
static NSString *const EXSecurityExpectedAppBuild = @"21";
static NSString *const EXSecurityExpectedExecutable = @"ExternalIOS";

@implementation EXSecurityGuard {
    EXSecurityThreat _threat;
    CFAbsoluteTime _lastCheckAt;
    BOOL _lastCheckValid;
}

+ (instancetype)sharedGuard
{
    static EXSecurityGuard *guard;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ guard = [EXSecurityGuard new]; });
    return guard;
}

/// +load runs before main(): deny debugger attachment as early as possible.
+ (void)load
{
    [self installAntiDebugging];
}

/// Simulator smoke builds skip the device checks (the simulator shares the
/// Mac's filesystem, e.g. /usr/sbin/sshd). EX_SECURITY_STRICT_SIM=1 forces
/// them for local QA.
static BOOL EXSecuritySimulatorBypass(void)
{
#if (defined(EXTERNAL_SIMULATOR) && EXTERNAL_SIMULATOR) || (defined(TARGET_OS_SIMULATOR) && TARGET_OS_SIMULATOR)
    const char *strict = getenv("EX_SECURITY_STRICT_SIM");
    if (!strict || strcmp(strict, "1") != 0) return YES;
#endif
    return NO;
}

+ (void)installAntiDebugging
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (EXSecuritySimulatorBypass()) return;
        ptrace(EX_PT_DENY_ATTACH, 0, 0, 0);
    });
}

- (instancetype)init
{
    self = [super init];
    if (self) _threat = EXSecurityThreatNone;
    return self;
}

#pragma mark - Public identity / version constants (task-75)

+ (NSArray<NSString *> *)allowedBundleIdentifiers
{
    // Default MHA (.ipa/.tipa), task-60 appid-sagittarius variant, and the
    // standard bundle kept in the allowlist for future/compat builds.
    return @[
        @"com.apple.mobile.MobileHouseArrest",
        @"sagittarius3983.giraffe7620",
        @"com.proxyremote.externalios",
    ];
}

+ (NSString *)expectedAppVersion { return EXSecurityExpectedAppVersion; }
+ (NSString *)expectedAppBuild { return EXSecurityExpectedAppBuild; }

/// Identity snapshot from SecTask + main bundle; immutable for the process.
/// No secrets: bundle/signing identifiers are already public app metadata.
static NSDictionary<NSString *, NSString *> *EXSecurityIdentitySnapshot(void)
{
    static NSDictionary<NSString *, NSString *> *snapshot;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary<NSString *, NSString *> *values = [NSMutableDictionary dictionary];
        values[@"bundle"] = NSBundle.mainBundle.bundleIdentifier ?: @"";
        NSString *appID = @"";
        NSString *signing = @"";
        EXSecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
        if (task) {
            CFTypeRef value = SecTaskCopyValueForEntitlement(task, CFSTR("application-identifier"), NULL);
            if (value && CFGetTypeID(value) == CFStringGetTypeID()) {
                appID = (NSString *)CFBridgingRelease(value);
            } else if (value) {
                CFRelease(value);
            }
            CFStringRef identifier = SecTaskCopySigningIdentifier(task, NULL);
            if (identifier) signing = (NSString *)CFBridgingRelease(identifier);
            CFRelease(task);
        }
        values[@"application_identifier"] = appID ?: @"";
        values[@"signing_id"] = signing.length ? signing : (appID ?: @"");
        snapshot = [values copy];
    });
    return snapshot;
}

- (NSString *)bundleIdentifier { return EXSecurityIdentitySnapshot()[@"bundle"] ?: @""; }
- (NSString *)signingIdentifier { return EXSecurityIdentitySnapshot()[@"signing_id"] ?: @""; }
- (NSString *)applicationIdentifier { return EXSecurityIdentitySnapshot()[@"application_identifier"] ?: @""; }

/// SOFT signing identity check. `application-identifier` is "TEAMID.bundle.id"
/// (the Siri/hotd0g service strips the team prefix); it must equal the
/// installed bundle. Without an app id, the code-signing identifier is the
/// fallback. A mismatch is reported via identity_ok (attestation/server
/// score) but NEVER blocks by itself: AltStore/SideStore/TrollStore/Signulous
/// legitimately re-sign with different team prefixes/wildcards.
- (BOOL)signingIdentityCoherent
{
    NSDictionary<NSString *, NSString *> *identity = EXSecurityIdentitySnapshot();
    NSString *bundle = identity[@"bundle"] ?: @"";
    NSString *appID = identity[@"application_identifier"] ?: @"";
    NSString *signing = identity[@"signing_id"] ?: @"";
    if (!bundle.length) return NO;
    if (appID.length) {
        NSRange dot = [appID rangeOfString:@"."];
        NSString *suffix = dot.location == NSNotFound ? appID : [appID substringFromIndex:NSMaxRange(dot)];
        return suffix.length > 0 && [suffix isEqualToString:bundle];
    }
    return signing.length > 0 && [signing isEqualToString:bundle];
}

#pragma mark - Individual checks

static BOOL EXSecurityDebuggerAttached(void)
{
    int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid() };
    struct kinfo_proc info;
    memset(&info, 0, sizeof(info));
    size_t size = sizeof(info);
    if (sysctl(mib, 4, &info, &size, NULL, 0) != 0) return NO;
    return (info.kp_proc.p_flag & P_TRACED) != 0;
}

static BOOL EXSecurityDyldInjection(void)
{
    const char *inserted = getenv("DYLD_INSERT_LIBRARIES");
    if (inserted && inserted[0] != '\0') return YES;
    // Common Frida spawn variables; harmless when absent.
    const char *frida = getenv("FRIDA_GADGET");
    if (frida && frida[0] != '\0') return YES;
    // task-75: other DYLD_/FRIDA_ injection knobs. A normal iOS app (including
    // TrollStore/TrollStore Lite and sideloaded re-signs) has none of these;
    // they are only set by debuggers/instrumentation launchers.
    for (NSString *key in NSProcessInfo.processInfo.environment) {
        if (![key isKindOfClass:NSString.class]) continue;
        if ([key hasPrefix:@"DYLD_"] || [key hasPrefix:@"FRIDA_"]) return YES;
    }
    return NO;
}

static BOOL EXSecurityPortOpen(uint16_t port)
{
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) return NO;
    int flags = fcntl(fd, F_GETFL, 0);
    if (flags >= 0) fcntl(fd, F_SETFL, flags | O_NONBLOCK);
    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_family = AF_INET;
    address.sin_port = htons(port);
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    int rc = connect(fd, (struct sockaddr *)&address, (socklen_t)sizeof(address));
    BOOL open = NO;
    if (rc == 0) {
        open = YES;
    } else if (errno == EINPROGRESS) {
        fd_set writers;
        FD_ZERO(&writers);
        FD_SET(fd, &writers);
        struct timeval timeout;
        timeout.tv_sec = 0;
        timeout.tv_usec = 150000;
        if (select(fd + 1, NULL, &writers, NULL, &timeout) > 0) {
            int socketError = 0;
            socklen_t length = (socklen_t)sizeof(socketError);
            if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &socketError, &length) == 0 && socketError == 0) {
                open = YES;
            }
        }
    }
    close(fd);
    return open;
}

static BOOL EXSecurityFridaPort(void)
{
    // Frida's default agent ports (+ gadget/extra used by newer tooling).
    return EXSecurityPortOpen(27042) || EXSecurityPortOpen(27043) || EXSecurityPortOpen(27044);
}

static BOOL EXSecurityJailbreakPath(void)
{
    static NSArray<NSString *> *paths;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        paths = @[
            @"/Applications/Cydia.app",
            @"/Applications/Sileo.app",
            @"/Applications/Zebra.app",
            @"/Applications/Installer.app",
            @"/Applications/blackra1n.app",
            @"/usr/sbin/sshd",
            @"/usr/bin/ssh",
            @"/bin/bash",
            @"/etc/apt",
            @"/etc/ssh/sshd_config",
            @"/private/var/lib/apt",
            @"/private/var/lib/cydia",
            @"/private/var/lib/dpkg",
            @"/var/lib/dpkg",
            @"/var/jb",
            @"/var/jb/usr",
            @"/var/jb/usr/sbin/sshd",
            @"/Library/MobileSubstrate/MobileSubstrate.dylib",
            @"/Library/MobileSubstrate/DynamicLibraries",
            @"/usr/lib/libsubstrate.dylib",
            @"/usr/lib/libsubstitute.dylib",
            @"/usr/lib/libhooker.dylib",
            @"/usr/lib/libcycript.dylib",
            @"/usr/lib/libcynject.dylib",
            @"/usr/lib/libfrida-gadget.dylib",
            @"/usr/lib/frida",
            @"/private/var/containers/Bundle/Application/.jb",
            @"/var/mobile/Library/Preferences/com.saurik.mobilesubstrate.plist",
        ];
    });
    for (NSString *path in paths) {
        if (access(path.UTF8String, F_OK) == 0) return YES;
    }
    return NO;
}

#pragma mark Anti-injection image checks (task-75)

static BOOL EXSecurityImagePathMatches(NSString *imagePath, NSArray<NSString *> *markers)
{
    if (![imagePath isKindOfClass:NSString.class] || !imagePath.length) return NO;
    NSString *lower = imagePath.lowercaseString;
    NSString *executable = NSBundle.mainBundle.executablePath;
    if (executable.length && [imagePath isEqualToString:executable]) return NO;
    for (NSString *marker in markers) {
        if (marker.length && [lower rangeOfString:marker].location != NSNotFound) return YES;
    }
    return NO;
}

+ (NSArray<NSString *> *)hardInjectedImageMarkers
{
    static NSArray<NSString *> *markers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // HARD: clear instrumentation in this process (Frida/gadget/cycript).
        // Split-string light obfuscation (not a secret) to slow a trivial
        // `strings` patch. App/system/TrollStore loader images never match.
        markers = @[
            [@"fri" stringByAppendingString:@"da"],
            [@"cy" stringByAppendingString:@"cript"],
            [@"cy" stringByAppendingString:@"nject"],
            [@"lib" stringByAppendingString:@"frida"],
            [@"frida" stringByAppendingString:@"gadget"],
        ];
    });
    return markers;
}

+ (NSArray<NSString *> *)softTweakImageMarkers
{
    static NSArray<NSString *> *markers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // SOFT only: a TrollStore/JB environment can legitimately load these
        // tweak/substrate libraries in every process. Reported in the
        // attestation (soft_signals/injected_images) for server scoring; they
        // NEVER set isCompromised/threat by themselves.
        markers = @[
            [@"sub" stringByAppendingString:@"strate"],
            [@"libsub" stringByAppendingString:@"stitute"],
            [@"lib" stringByAppendingString:@"hooker"],
            [@"elle" stringByAppendingString:@"kit"],
            [@"tweak" stringByAppendingString:@"inject"],
            [@"tweak_" stringByAppendingString:@"inject"],
            [@"tweak" stringByAppendingString:@"loader"],
            [@"tweak" stringByAppendingString:@"support"],
        ];
    });
    return markers;
}

+ (NSArray<NSString *> *)suspiciousInjectedImageMarkers
{
    return [[self hardInjectedImageMarkers] arrayByAddingObjectsFromArray:[self softTweakImageMarkers]];
}

+ (BOOL)isHardInjectedImagePath:(NSString *)imagePath
{
    return EXSecurityImagePathMatches(imagePath, [self hardInjectedImageMarkers]);
}

+ (BOOL)isSoftTweakImagePath:(NSString *)imagePath
{
    return EXSecurityImagePathMatches(imagePath, [self softTweakImageMarkers]);
}

+ (BOOL)isSuspiciousInjectedImagePath:(NSString *)imagePath
{
    return [self isHardInjectedImagePath:imagePath] || [self isSoftTweakImagePath:imagePath];
}

static NSArray<NSString *> *EXSecurityMatchedImageBasenames(NSArray<NSString *> *markers)
{
    // Enumerate the images actually loaded in this process (not the filesystem):
    // a Frida/cycript/substrate/etc. dylib injected into the app shows up here.
    NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
    uint32_t count = _dyld_image_count();
    if (count > 8192) count = 8192;
    for (uint32_t index = 0; index < count; index++) {
        const char *name = _dyld_get_image_name(index);
        if (!name || !name[0]) continue;
        NSString *path = [NSString stringWithUTF8String:name];
        if (!path.length || !EXSecurityImagePathMatches(path, markers)) continue;
        NSString *base = path.lastPathComponent;
        if (base.length) [names addObject:base];
    }
    return names.array ?: @[];
}

static BOOL EXSecurityHardInjectedImages(void)
{
    return EXSecurityMatchedImageBasenames([EXSecurityGuard hardInjectedImageMarkers]).count > 0;
}

static NSArray<NSString *> *EXSecurityHardInjectedImageNames(void)
{
    return EXSecurityMatchedImageBasenames([EXSecurityGuard hardInjectedImageMarkers]);
}

static NSArray<NSString *> *EXSecuritySoftInjectedImageNames(void)
{
    return EXSecurityMatchedImageBasenames([EXSecurityGuard softTweakImageMarkers]);
}

#pragma mark Bundle / build integrity (task-75)

static BOOL EXSecurityBundleIdentityValid(void)
{
    NSBundle *bundle = NSBundle.mainBundle;
    NSString *identifier = bundle.bundleIdentifier ?: @"";
    if (![EXSecurityGuard.allowedBundleIdentifiers containsObject:identifier]) return NO;
    NSString *executable = bundle.executablePath.lastPathComponent ?: @"";
    return [executable isEqualToString:EXSecurityExpectedExecutable];
}

static BOOL EXSecurityBuildIdentityValid(void)
{
    NSDictionary *plist = NSBundle.mainBundle.infoDictionary ?: @{};
    id versionValue = plist[@"CFBundleShortVersionString"];
    id buildValue = plist[@"CFBundleVersion"];
    NSString *version = [versionValue isKindOfClass:NSString.class] ? versionValue
        : (versionValue ? [versionValue description] : @"");
    NSString *build = [buildValue isKindOfClass:NSString.class] ? buildValue
        : (buildValue ? [buildValue description] : @"");
    return [version isEqualToString:EXSecurityExpectedAppVersion] &&
           [build isEqualToString:EXSecurityExpectedAppBuild];
}

#pragma mark - Attestation (task-75)

- (NSString *)threatIdentifier
{
    if ([self isCompromised]) {
        switch (_threat) {
            case EXSecurityThreatDebugger: return @"ptrace";
            case EXSecurityThreatInjection: return @"dyld";
            case EXSecurityThreatFrida: return @"frida_port";
            case EXSecurityThreatJailbreak: return @"jailbreak_path";
            case EXSecurityThreatInjectedLibrary: return @"injected_lib";
            case EXSecurityThreatBundleMismatch: return @"bundle_mismatch";
            case EXSecurityThreatBuildMismatch: return @"build_mismatch";
            case EXSecurityThreatSignature: return @"signature";
            case EXSecurityThreatNone:
            default: return @"none";
        }
    }
    return @"none";
}

- (NSDictionary<NSString *, id> *)attestationDictionary
{
    BOOL compromised = [self isCompromised];
    NSDictionary<NSString *, NSString *> *identity = EXSecurityIdentitySnapshot();
    NSDictionary *plist = NSBundle.mainBundle.infoDictionary ?: @{};
    id versionValue = plist[@"CFBundleShortVersionString"];
    id buildValue = plist[@"CFBundleVersion"];
    NSString *version = [versionValue isKindOfClass:NSString.class] ? versionValue
        : (versionValue ? [versionValue description] : @"");
    NSString *build = [buildValue isKindOfClass:NSString.class] ? buildValue
        : (buildValue ? [buildValue description] : @"");
    BOOL identityCoherent = [self signingIdentityCoherent];
    // SOFT signals for server scoring (task-76): never set guard/threat here.
    // Tweak/substrate images can be loaded by a legitimate TrollStore/JB
    // environment; identity mismatch can be a legitimate re-sign. Only
    // basenames are sent (no filesystem paths/secrets).
    NSArray<NSString *> *hardImages = EXSecurityHardInjectedImageNames();
    NSArray<NSString *> *softImages = EXSecuritySoftInjectedImageNames();
    NSMutableOrderedSet<NSString *> *allImages = [NSMutableOrderedSet orderedSet];
    [allImages addObjectsFromArray:hardImages];
    [allImages addObjectsFromArray:softImages];
    NSMutableArray<NSString *> *softSignals = [NSMutableArray array];
    if (!identityCoherent) [softSignals addObject:@"identity_mismatch"];
    if (softImages.count) [softSignals addObject:@"tweak_image"];
    if (hardImages.count) [softSignals addObject:@"hard_image"];
    // The API client adds device_id/os/os_build/model/machine/route. Only
    // public app metadata + a coarse threat id are included; no secrets.
    return @{
        @"schema": @1,
        @"guard": compromised ? @"compromised" : @"ok",
        @"threat": [self threatIdentifier],
        @"build": build,
        @"version": version,
        @"bundle": identity[@"bundle"] ?: @"",
        @"signing_id": identity[@"signing_id"] ?: @"",
        @"application_identifier": identity[@"application_identifier"] ?: @"",
        @"identity_ok": @(identityCoherent),
        @"soft_signals": [softSignals copy],
        @"injected_images": allImages.array ?: @[],
        @"ts": @((int64_t)[NSDate.date timeIntervalSince1970]),
    };
}

#pragma mark - Public

- (EXSecurityThreat)_detectThreat
{
    if (EXSecurityDebuggerAttached()) return EXSecurityThreatDebugger;
    if (EXSecurityDyldInjection()) return EXSecurityThreatInjection;
    // HARD images only (Frida/gadget/cycript). Substrate/Substitute/libhooker/
    // ElleKit/tweak-inject are SOFT (attestation soft_signals/injected_images):
    // a legitimate TrollStore/JB environment may load them in every process.
    if (EXSecurityHardInjectedImages()) return EXSecurityThreatInjectedLibrary;
    if (EXSecurityFridaPort()) return EXSecurityThreatFrida;
    if (EXSecurityJailbreakPath()) return EXSecurityThreatJailbreak;
    if (!EXSecurityBundleIdentityValid()) return EXSecurityThreatBundleMismatch;
    if (!EXSecurityBuildIdentityValid()) return EXSecurityThreatBuildMismatch;
    // Signing identity (application-identifier/signing id vs bundle) is SOFT:
    // it only sets identity_ok=false in the attestation for server scoring; a
    // legitimate re-sign must not be blocked here.
    return EXSecurityThreatNone;
}

- (BOOL)isCompromised
{
    if (EXSecuritySimulatorBypass()) {
        _threat = EXSecurityThreatNone;
        return NO;
    }
    @synchronized(self) {
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if (_lastCheckValid && (now - _lastCheckAt) < EXSecurityCacheSeconds) {
            return _threat != EXSecurityThreatNone;
        }
        _threat = [self _detectThreat];
        _lastCheckAt = now;
        _lastCheckValid = YES;
        return _threat != EXSecurityThreatNone;
    }
}

- (EXSecurityThreat)threat
{
    return _threat;
}

- (NSString *)blockedMessage
{
    return @"Não foi possível continuar: o ambiente deste aparelho não é confiável. "
            "Feche o aplicativo e tente novamente.";
}

@end
