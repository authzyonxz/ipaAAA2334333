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
#import <mach-o/loader.h>
#import <mach-o/fat.h>
#import <sys/stat.h>
#import <dirent.h>
#import <limits.h>
#import <stdint.h>
#import <ctype.h>
#import <dlfcn.h>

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

#ifndef PATH_MAX
#define PATH_MAX 1024
#endif

// Simulator/EXTERNAL_SIMULATOR builds skip the device-only bundle/Mach-O
// probe entirely (so no unused C helpers under -Werror and no Mac-layout
// false positives).
#if (defined(EXTERNAL_SIMULATOR) && EXTERNAL_SIMULATOR) || (defined(TARGET_OS_SIMULATOR) && TARGET_OS_SIMULATOR)
#define EX_SECURITY_C_PROBE_SIMULATOR 1
#else
#define EX_SECURITY_C_PROBE_SIMULATOR 0
#endif

// task-79: independent C-level anti-repackaging probe. It does not call any
// ObjC guard method, so the old @IOSIPACrack dylib's Substrate hooks on
// isCompromised/threat/_detectThreat cannot disable it. Once tampered, the
// sticky flag stays set for the process. Simulator builds are a no-op.
#if !EX_SECURITY_C_PROBE_SIMULATOR
static volatile int g_exSecurityHardTamper = 0;
static volatile int g_exSecurityHookProviderSeen = 0;

static int EXSecStartsWith(const char *text, const char *prefix)
{
    return strncmp(text, prefix, strlen(prefix)) == 0;
}

static int EXSecContainsCI(const char *haystack, const char *needle)
{
    size_t needleLength = strlen(needle);
    if (needleLength == 0) return 1;
    size_t haystackLength = strlen(haystack);
    if (needleLength > haystackLength) return 0;
    for (size_t i = 0; i + needleLength <= haystackLength; i++) {
        size_t j = 0;
        while (j < needleLength &&
               tolower((unsigned char)haystack[i + j]) == tolower((unsigned char)needle[j])) {
            j++;
        }
        if (j == needleLength) return 1;
    }
    return 0;
}

static int EXSecEndsWithCI(const char *text, const char *suffix)
{
    size_t textLength = strlen(text);
    size_t suffixLength = strlen(suffix);
    if (suffixLength == 0) return 1;
    if (suffixLength > textLength) return 0;
    const char *tail = text + (textLength - suffixLength);
    for (size_t i = 0; i < suffixLength; i++) {
        if (tolower((unsigned char)tail[i]) != tolower((unsigned char)suffix[i])) return 0;
    }
    return 1;
}

static int EXSecPathInsideDirectory(const char *path, const char *directory)
{
    size_t length = strlen(directory);
    if (length == 0 || strncmp(path, directory, length) != 0) return 0;
    return path[length] == '/' || path[length] == '\0';
}

/// Recursively scans the app bundle (root + up to depth 3) for TrollFools /
/// crack artifacts. Official bundles contain none of: .troll-fools, *.bak,
/// IOSIPACrack, TrollFools, CydiaSubstrate. Localized *.lproj directories are
/// normal and have none of these names.
static int EXSecScanBundleDirectory(const char *directory, int depth)
{
    DIR *dir = opendir(directory);
    if (!dir) return 0;
    int bad = 0;
    struct dirent *entry = NULL;
    while ((entry = readdir(dir)) != NULL) {
        const char *name = entry->d_name;
        if (!name || !name[0] || strcmp(name, ".") == 0 || strcmp(name, "..") == 0) continue;
        if (EXSecContainsCI(name, ".troll-fools") ||
            EXSecEndsWithCI(name, ".bak") ||
            EXSecContainsCI(name, "iosipacrack") ||
            EXSecContainsCI(name, "trollfools") ||
            EXSecContainsCI(name, "cydiasubstrate")) {
            bad = 1;
            break;
        }
        if (depth >= 3) continue;
        char child[PATH_MAX];
        int written = snprintf(child, sizeof(child), "%s/%s", directory, name);
        if (written <= 0 || (size_t)written >= sizeof(child)) continue;
        struct stat childStat;
        if (lstat(child, &childStat) == 0 && S_ISDIR(childStat.st_mode)) {
            if (EXSecScanBundleDirectory(child, depth + 1)) {
                bad = 1;
                break;
            }
        }
    }
    closedir(dir);
    return bad;
}

/// Reads the main executable's Mach-O load commands and enforces the official
/// allowlist: only /System/Library/* and /usr/lib/* dylibs (including weak
/// system libs such as AppIntents/Symbols), and only /usr/lib/* or
/// /System/Library/* rpaths. The official binary has rpath /usr/lib/swift; the
/// crack adds LC_RPATH @executable_path/Frameworks and LC_LOAD_WEAK_DYLIB
/// @rpath/IOSIPACrack.dylib, both rejected here.
static int EXSecProbeMainExecutableLoadCommands(const char *executablePath)
{
    int fd = open(executablePath, O_RDONLY);
    if (fd < 0) return 0; // unreadable: do not false-positive; bundle/dyld checks still run
    struct stat fileStat;
    if (fstat(fd, &fileStat) != 0 || fileStat.st_size < 32) {
        close(fd);
        return 1;
    }
    uint8_t header[32];
    if (read(fd, header, sizeof(header)) != (ssize_t)sizeof(header)) {
        close(fd);
        return 1;
    }
    uint32_t magic = 0;
    memcpy(&magic, header, sizeof(magic));
    if (magic != MH_MAGIC_64) {
        // Fat/other slices: not expected on device arm64; let other checks run.
        close(fd);
        return 0;
    }
    uint32_t ncmds = 0;
    uint32_t sizeofcmds = 0;
    memcpy(&ncmds, header + 16, sizeof(ncmds));
    memcpy(&sizeofcmds, header + 20, sizeof(sizeofcmds));
    if (ncmds == 0 || ncmds > 4096 || sizeofcmds < sizeof(struct load_command) ||
        sizeofcmds > (1u << 20) || (off_t)(32 + sizeofcmds) > fileStat.st_size) {
        close(fd);
        return 1;
    }
    uint8_t *commands = malloc(sizeofcmds);
    if (!commands) {
        close(fd);
        return 0;
    }
    if (lseek(fd, 32, SEEK_SET) != 32 || read(fd, commands, sizeofcmds) != (ssize_t)sizeofcmds) {
        free(commands);
        close(fd);
        return 1;
    }
    close(fd);
    int bad = 0;
    uint32_t offset = 0;
    for (uint32_t index = 0; index < ncmds; index++) {
        if (offset + sizeof(struct load_command) > sizeofcmds) { bad = 1; break; }
        struct load_command *command = (struct load_command *)(commands + offset);
        uint32_t commandSize = command->cmdsize;
        if (commandSize < sizeof(struct load_command) || offset + commandSize > sizeofcmds) { bad = 1; break; }
        uint32_t type = command->cmd;
        if (type == LC_RPATH || type == LC_LOAD_DYLIB || type == LC_LOAD_WEAK_DYLIB ||
            type == LC_REEXPORT_DYLIB || type == LC_LOAD_UPWARD_DYLIB || type == LC_LAZY_LOAD_DYLIB) {
            // dylib_command/rpath_command both store the string offset at +8.
            if (commandSize <= 12) { bad = 1; break; }
            uint32_t nameOffset = 0;
            memcpy(&nameOffset, commands + offset + 8, sizeof(nameOffset));
            if (nameOffset >= commandSize || commandSize - nameOffset == 0) { bad = 1; break; }
            const char *name = (const char *)(commands + offset + nameOffset);
            if (memchr(name, '\0', commandSize - nameOffset) == NULL) { bad = 1; break; }
            if (type == LC_RPATH) {
                if (!EXSecStartsWith(name, "/usr/lib/") && !EXSecStartsWith(name, "/System/Library/")) {
                    bad = 1;
                    break;
                }
            } else {
                if (!EXSecStartsWith(name, "/System/Library/") && !EXSecStartsWith(name, "/usr/lib/")) {
                    bad = 1;
                    break;
                }
            }
        }
        offset += commandSize;
    }
    free(commands);
    return bad;
}

/// Any image loaded from inside this app bundle (other than the main
/// executable) is a bundled/injected dylib/framework: hard. IOSIPACrack and
/// TrollFools names are hard anywhere. Global JB CydiaSubstrate/Substitute/
/// ElleKit stay soft (EXSecurityGuard soft markers).
static int EXSecProbeDyldImages(const char *bundleDirectory, const char *executableReal, const char *executableRaw)
{
    uint32_t count = _dyld_image_count();
    if (count > 8192) count = 8192;
    for (uint32_t index = 0; index < count; index++) {
        const char *name = _dyld_get_image_name(index);
        if (!name || !name[0]) continue;
        char resolved[PATH_MAX];
        const char *path = realpath(name, resolved) ? resolved : name;
        if (EXSecPathInsideDirectory(path, bundleDirectory) &&
            strcmp(path, executableReal) != 0 && strcmp(path, executableRaw) != 0 &&
            strcmp(name, executableReal) != 0 && strcmp(name, executableRaw) != 0) {
            return 1;
        }
        if (EXSecContainsCI(path, "iosipacrack") ||
            EXSecContainsCI(path, "trollfools") ||
            EXSecContainsCI(path, ".troll-fools")) {
            return 1;
        }
    }
    return 0;
}
#endif // !EX_SECURITY_C_PROBE_SIMULATOR

BOOL EXSecurityHardProbeRefresh(void)
{
#if EX_SECURITY_C_PROBE_SIMULATOR
    // The simulator shares the Mac filesystem (and has no TrollStore/Frameworks
    // layout); the repackaging probe is a device check only.
    return NO;
#else
    if (g_exSecurityHardTamper) return YES;
    char executableRaw[PATH_MAX];
    uint32_t size = (uint32_t)sizeof(executableRaw);
    if (_NSGetExecutablePath(executableRaw, &size) != 0) {
        g_exSecurityHardTamper = 1;
        return YES;
    }
    char executableReal[PATH_MAX];
    const char *executable = realpath(executableRaw, executableReal) ? executableReal : executableRaw;
    const char *baseName = strrchr(executable, '/');
    baseName = baseName ? baseName + 1 : executable;
    if (strcmp(baseName, "ExternalIOS") != 0) g_exSecurityHardTamper = 1;
    char bundleDirectory[PATH_MAX];
    if (strlen(executable) >= sizeof(bundleDirectory)) {
        g_exSecurityHardTamper = 1;
        return YES;
    }
    strcpy(bundleDirectory, executable);
    char *lastSlash = strrchr(bundleDirectory, '/');
    if (!lastSlash) {
        g_exSecurityHardTamper = 1;
        return YES;
    }
    *lastSlash = '\0';

    char frameworksPath[PATH_MAX];
    struct stat frameworksStat;
    int written = snprintf(frameworksPath, sizeof(frameworksPath), "%s/Frameworks", bundleDirectory);
    if (written > 0 && (size_t)written < sizeof(frameworksPath) &&
        lstat(frameworksPath, &frameworksStat) == 0) {
        g_exSecurityHardTamper = 1; // any Frameworks entry is unexpected (official app has none)
    }
    if (EXSecScanBundleDirectory(bundleDirectory, 0)) g_exSecurityHardTamper = 1;
    if (EXSecProbeMainExecutableLoadCommands(executable)) g_exSecurityHardTamper = 1;
    if (EXSecProbeDyldImages(bundleDirectory, executable, executableRaw)) g_exSecurityHardTamper = 1;
    if (dlsym(RTLD_DEFAULT, "MSHookMessageEx") != NULL ||
        dlsym(RTLD_DEFAULT, "MSHookFunction") != NULL) {
        g_exSecurityHookProviderSeen = 1;
    }
    return g_exSecurityHardTamper ? YES : NO;
#endif
}

BOOL EXSecurityHardTamperDetected(void)
{
    return EXSecurityHardProbeRefresh();
}

BOOL EXSecurityHookProviderPresent(void)
{
#if EX_SECURITY_C_PROBE_SIMULATOR
    return NO;
#else
    (void)EXSecurityHardProbeRefresh();
    return g_exSecurityHookProviderSeen ? YES : NO;
#endif
}

/// C constructor runs independently of the ObjC +load/runtime and before the
/// UI can be built. It inspects the already-mapped dyld images, the bundle on
/// disk and the main executable's load commands.
__attribute__((constructor))
static void EXSecurityHardProbeConstructor(void)
{
    (void)EXSecurityHardProbeRefresh();
}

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
static NSString *const EXSecurityExpectedAppVersion = @"1.2.9";
static NSString *const EXSecurityExpectedAppBuild = @"24";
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
    // task-79: independent C-level bundle/Mach-O/dyld probe also at +load.
    (void)EXSecurityHardProbeRefresh();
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

+ (NSArray<NSString *> *)repackImageMarkers
{
    static NSArray<NSString *> *markers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // task-79: names unique to the @IOSIPACrack/TrollFools repackaging.
        markers = @[
            [@"IOSIPA" stringByAppendingString:@"Crack"],
            [@"Troll" stringByAppendingString:@"Fools"],
            [@"." stringByAppendingString:@"troll-fools"],
        ];
    });
    return markers;
}

static BOOL EXSecurityImageInsideAppBundle(NSString *imagePath)
{
    if (!imagePath.length) return NO;
    NSString *executable = NSBundle.mainBundle.executablePath;
    if (executable.length && [imagePath isEqualToString:executable]) return NO;
    NSString *bundle = NSBundle.mainBundle.bundlePath;
    if (!bundle.length) return NO;
    NSString *path = imagePath.stringByResolvingSymlinksInPath;
    NSString *resolvedBundle = bundle.stringByResolvingSymlinksInPath;
    if (resolvedBundle.length) bundle = resolvedBundle;
    if (executable.length) {
        NSString *resolvedExecutable = executable.stringByResolvingSymlinksInPath;
        if (resolvedExecutable.length && [path isEqualToString:resolvedExecutable]) return NO;
    }
    return [path hasPrefix:[bundle stringByAppendingString:@"/"]];
}

+ (BOOL)isHardInjectedImagePath:(NSString *)imagePath
{
    if (![imagePath isKindOfClass:NSString.class] || !imagePath.length) return NO;
    if (EXSecurityImageInsideAppBundle(imagePath)) return YES;
    if (EXSecurityImagePathMatches(imagePath, [self repackImageMarkers])) return YES;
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

/// task-79: the official Info.plist has no SBAppUsesLocalNotifications; the
/// crack/TrollFools added it (=1). This app has no local-notification feature.
/// Treat it as a repackaging marker (hard). If a future legitimate release
/// adopts local notifications, remove this check together with the feature.
static BOOL EXSecurityInfoTampered(void)
{
    id value = NSBundle.mainBundle.infoDictionary[@"SBAppUsesLocalNotifications"];
    if (!value) return NO;
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value boolValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value length] > 0;
    return YES;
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
            case EXSecurityThreatRepackaged: return @"repackaged";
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
    if (EXSecurityHookProviderPresent()) [softSignals addObject:@"hook_provider"];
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
    // task-79: independent C probe first (bundle dylibs/Frameworks/.troll-fools/
    // .bak/Mach-O rpaths+dylibs). Not hookable by the old crack's guard hooks.
    if (EXSecurityHardTamperDetected()) return EXSecurityThreatRepackaged;
    if (EXSecurityDebuggerAttached()) return EXSecurityThreatDebugger;
    if (EXSecurityDyldInjection()) return EXSecurityThreatInjection;
    // HARD images only (Frida/gadget/cycript). Substrate/Substitute/libhooker/
    // ElleKit/tweak-inject are SOFT (attestation soft_signals/injected_images):
    // a legitimate TrollStore/JB environment may load them in every process.
    if (EXSecurityHardInjectedImages()) return EXSecurityThreatInjectedLibrary;
    if (EXSecurityFridaPort()) return EXSecurityThreatFrida;
    if (EXSecurityJailbreakPath()) return EXSecurityThreatJailbreak;
    if (EXSecurityInfoTampered()) return EXSecurityThreatRepackaged;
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
