//
//  EXDeviceInfo.m
//  EXTERNAL IOS
//
//  GPL-3.0-or-later. Uses the WQ Files access-route / hotd0g helpers.
//

#import "EXDeviceInfo.h"
#import <UIKit/UIKit.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import "WQAccess.h"
#import "WQAccessSafety.h"   // WQSiriIDLooksLikeSignulous (task-60, iOS 27.3)
#import "WQHotdog.h"
#import "EXKeychain.h"
#import "EXKernelExploit.h"
#import "EXBadQuery.h"

static NSString *const EXFallbackDeviceIDDefaultsKey = @"EXDeviceFallbackID";

// WQ route/carrier/status probe snapshot. Filled ONCE per process on a utility
// queue by +prewarmProbes; guarded by @synchronized(EXDeviceInfo.class).
static BOOL sProbeReady;
static BOOL sProbeWorseQueryAvailable;
static BOOL sProbeWorseQuerySupportedOS;
static NSInteger sProbeAccessRoutePreference;
static BOOL sProbeHotdogHasCarrier;

static NSString *EXMachineIdentifier(void)
{
    struct utsname info;
    if (uname(&info) != 0) return @"unknown";
    NSString *machine = [NSString stringWithUTF8String:info.machine];
    return machine.length ? machine : @"unknown";
}

static NSString *EXOSBuild(void)
{
    char value[64] = {0};
    size_t size = sizeof(value);
    if (sysctlbyname("kern.osversion", value, &size, NULL, 0) == 0 && size > 0) {
        value[sizeof(value) - 1] = '\0';
        NSString *build = [NSString stringWithUTF8String:value];
        if (build.length) return build;
    }
    return @"—";
}

/// Secure-task / signature helpers for the hotd0g (Siri Shortcuts XPC) path.
/// Mirrors WQSiriClientBundleID from WQAccessSafety.h (the bundle ID
/// siriactionsd derives from application-identifier, or the signing id).
typedef struct __SecTask *EXSecTaskRef;
extern EXSecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(EXSecTaskRef task, CFStringRef entitlement, CFErrorRef *error);
extern CFStringRef SecTaskCopySigningIdentifier(EXSecTaskRef task, CFErrorRef *error);

static NSString *EXSeenSiriBundleID(NSString *applicationIdentifier, NSString *signingIdentifier)
{
    if (applicationIdentifier.length) {
        NSRange dot = [applicationIdentifier rangeOfString:@"."];
        if (dot.location == NSNotFound) return applicationIdentifier;
        NSString *bundle = [applicationIdentifier substringFromIndex:NSMaxRange(dot)];
        return bundle.length ? bundle : nil;
    }
    return signingIdentifier.length ? signingIdentifier : nil;
}

/// "assinatura: <seen> × instalado: <installed>" or "assinatura confere (...)".
static NSString *EXSignatureSummary(void)
{
    static NSString *summary;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *appID = nil, *signing = nil;
        EXSecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
        if (task) {
            CFTypeRef value = SecTaskCopyValueForEntitlement(task, CFSTR("application-identifier"), NULL);
            if (value && CFGetTypeID(value) == CFStringGetTypeID()) appID = CFBridgingRelease(value);
            else if (value) CFRelease(value);
            CFStringRef identifier = SecTaskCopySigningIdentifier(task, NULL);
            if (identifier) signing = CFBridgingRelease(identifier);
            CFRelease(task);
        }
        NSString *seen = EXSeenSiriBundleID(appID, signing);
        NSString *installed = NSBundle.mainBundle.bundleIdentifier ?: @"?";
        if (!seen.length) {
            summary = [NSString stringWithFormat:@"assinatura sem application-identifier nem signing identifier · instalado: %@ (use o .tipa no TrollStore ou re-assine mantendo o bundle)", installed];
        } else if (![seen isEqualToString:installed]) {
            if (WQSiriIDLooksLikeSignulous(seen)) {
                summary = [NSString stringWithFormat:
                    @"assinatura: %@ × instalado: %@ — app id do signer (Signulous-like) não confere com o bundle. "
                     "Ative “Match provisioning identifier” no Signulous OU use a variante de build com bundle %@ "
                    "(ex.: EXTERNAL-IOS-1.2.6-appid-sagittarius.ipa, CFBundleIdentifier sagittarius3983.giraffe7620) "
                     "ou um signer que mantenha o application-identifier.", seen, installed, seen];
            } else {
                summary = [NSString stringWithFormat:
                    @"assinatura: %@ × instalado: %@ — re-assine mantendo o bundle/application-identifier, "
                     "ative “Match provisioning identifier” se for Signulous, ou use a variante de build com bundle %@",
                    seen, installed, seen];
            }
        } else if (appID.length) {
            summary = [NSString stringWithFormat:@"assinatura confere (%@; application-identifier %@)", installed, appID];
        } else {
            summary = [NSString stringWithFormat:@"assinatura confere (%@; signing identifier)", installed];
        }
    });
    return summary ?: @"assinatura desconhecida";
}

/// Translates the English wq_hotdog_identity_problem() into a PT-BR, actionable
/// message with the seen × installed IDs (when present in the string).
static NSString *EXHotdogIdentityPTBR(NSString *problem)
{
    if (!problem.length) return @"";
    NSArray<NSString *> *quoted = [problem componentsSeparatedByString:@"\""];
    NSString *seen = quoted.count >= 2 ? quoted[1] : nil;
    NSString *installed = quoted.count >= 4 ? quoted[3] : nil;
    if (seen.length && installed.length) {
        if (WQSiriIDLooksLikeSignulous(seen)) {
            return [NSString stringWithFormat:
                @"identidade hotd0g: assinatura “%@” × instalado “%@” — o app id do signer (Signulous-like) não confere com o bundle. "
                 "Ative “Match provisioning identifier” no Signulous OU use a variante de build com bundle %@ "
                "(ex.: EXTERNAL-IOS-1.2.6-appid-sagittarius.ipa, bundle sagittarius3983.giraffe7620) ou um signer que mantenha o application-identifier.",
                seen, installed, seen];
        }
        return [NSString stringWithFormat:
            @"identidade hotd0g: assinatura “%@” × instalado “%@” — re-assine mantendo o bundle/application-identifier ou use a variante de build com bundle %@",
            seen, installed, seen];
    }
    if (seen.length && [problem rangeOfString:@"no record of"].location != NSNotFound) {
        return [NSString stringWithFormat:@"o iOS ainda não registrou o app “%@” no LaunchServices — reinicie o aparelho e tente novamente", seen];
    }
    if ([problem rangeOfString:@"no application-identifier"].location != NSNotFound ||
        [problem rangeOfString:@"neither an application-identifier"].location != NSNotFound) {
        return @"assinatura sem application-identifier: use o EXTERNAL-IOS-trollstore.tipa no TrollStore ou re-assine mantendo o bundle com application-identifier";
    }
    return [NSString stringWithFormat:
        @"identidade hotd0g não confere: ative “Match provisioning identifier” no Signulous ou use a variante de build com o bundle visto / um signer que mantenha o application-identifier (%@)",
        EXSignatureSummary()];
}

/// PT-BR label for the live wq_hotdog_status(); unknown strings are shown raw.
static NSString *EXHotdogStatusPTBR(NSString *status)
{
    if (!status.length) return @"unknown";
    NSRange carrier = [status rangeOfString:@"no FileProvider carrier"];
    if (carrier.location != NSNotFound) {
        return @"sem carrier FileProvider (escolha uma pasta em “No Meu iPhone”)";
    }
    if ([status rangeOfString:@"plain bookmark route is refused"].location != NSNotFound) {
        return @"bookmark simples recusado neste iOS; escolha uma pasta em “No Meu iPhone”";
    }
    if ([status hasPrefix:@"connection failed: "]) {
        return [@"falha ao conectar ao Atalhos: " stringByAppendingString:[status substringFromIndex:@"connection failed: ".length]];
    }
    if ([status hasPrefix:@"connection lost: "]) {
        return [@"conexão com o Atalhos perdida: " stringByAppendingString:[status substringFromIndex:@"connection lost: ".length]];
    }
    if ([status hasPrefix:@"active ("]) return [@"ativo " stringByAppendingString:[status substringFromIndex:@"active".length]];
    if ([status rangeOfString:@"not probed yet"].location != NSNotFound) return @"ainda não testado";
    return status;
}

/// Marketing names for the most common arm64 iPhones/iPads. Falls back to
/// UIDevice.model ("iPhone"/"iPad") when the identifier is unknown.
static NSString *EXMarketingModelName(NSString *machine, NSString *fallback)
{
    static NSDictionary<NSString *, NSString *> *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @{
            @"iPhone12,1": @"iPhone 11", @"iPhone12,3": @"iPhone 11 Pro", @"iPhone12,5": @"iPhone 11 Pro Max",
            @"iPhone12,8": @"iPhone SE (2ª geração)",
            @"iPhone13,1": @"iPhone 12 mini", @"iPhone13,2": @"iPhone 12", @"iPhone13,3": @"iPhone 12 Pro",
            @"iPhone13,4": @"iPhone 12 Pro Max",
            @"iPhone14,2": @"iPhone 13 Pro", @"iPhone14,3": @"iPhone 13 Pro Max", @"iPhone14,4": @"iPhone 13 mini",
            @"iPhone14,5": @"iPhone 13", @"iPhone14,6": @"iPhone SE (3ª geração)",
            @"iPhone14,7": @"iPhone 14", @"iPhone14,8": @"iPhone 14 Plus",
            @"iPhone15,2": @"iPhone 14 Pro", @"iPhone15,3": @"iPhone 14 Pro Max",
            @"iPhone15,4": @"iPhone 15", @"iPhone15,5": @"iPhone 15 Plus",
            @"iPhone16,1": @"iPhone 15 Pro", @"iPhone16,2": @"iPhone 15 Pro Max",
            @"iPhone17,1": @"iPhone 16 Pro", @"iPhone17,2": @"iPhone 16 Pro Max",
            @"iPhone17,3": @"iPhone 16", @"iPhone17,4": @"iPhone 16 Plus",
            @"iPhone17,5": @"iPhone 16e",
            @"iPhone18,1": @"iPhone 17 Pro", @"iPhone18,2": @"iPhone 17 Pro Max",
            @"iPhone18,3": @"iPhone 17", @"iPhone18,4": @"iPhone Air",
            @"iPad8,1": @"iPad Pro 11\" (1ª geração)", @"iPad8,2": @"iPad Pro 11\" (1ª geração)",
            @"iPad8,3": @"iPad Pro 11\" (1ª geração)", @"iPad8,4": @"iPad Pro 11\" (1ª geração)",
            @"iPad8,5": @"iPad Pro 12.9\" (3ª geração)", @"iPad8,6": @"iPad Pro 12.9\" (3ª geração)",
            @"iPad8,7": @"iPad Pro 12.9\" (3ª geração)", @"iPad8,8": @"iPad Pro 12.9\" (3ª geração)",
            @"iPad8,9": @"iPad Pro 11\" (2ª geração)", @"iPad8,10": @"iPad Pro 11\" (2ª geração)",
            @"iPad8,11": @"iPad Pro 12.9\" (4ª geração)", @"iPad8,12": @"iPad Pro 12.9\" (4ª geração)",
            @"iPad11,1": @"iPad mini (5ª geração)", @"iPad11,2": @"iPad mini (5ª geração)",
            @"iPad11,3": @"iPad Air (3ª geração)", @"iPad11,4": @"iPad Air (3ª geração)",
            @"iPad11,6": @"iPad (8ª geração)", @"iPad11,7": @"iPad (8ª geração)",
            @"iPad12,1": @"iPad (9ª geração)", @"iPad12,2": @"iPad (9ª geração)",
            @"iPad13,1": @"iPad Air (4ª geração)", @"iPad13,2": @"iPad Air (4ª geração)",
            @"iPad13,4": @"iPad Pro 11\" (3ª geração)", @"iPad13,5": @"iPad Pro 11\" (3ª geração)",
            @"iPad13,6": @"iPad Pro 11\" (3ª geração)", @"iPad13,7": @"iPad Pro 11\" (3ª geração)",
            @"iPad13,8": @"iPad Pro 12.9\" (5ª geração)", @"iPad13,9": @"iPad Pro 12.9\" (5ª geração)",
            @"iPad13,10": @"iPad Pro 12.9\" (5ª geração)", @"iPad13,11": @"iPad Pro 12.9\" (5ª geração)",
            @"iPad13,16": @"iPad Air (5ª geração)", @"iPad13,17": @"iPad Air (5ª geração)",
            @"iPad13,18": @"iPad (10ª geração)", @"iPad13,19": @"iPad (10ª geração)",
            @"iPad14,1": @"iPad mini (6ª geração)", @"iPad14,2": @"iPad mini (6ª geração)",
            @"iPad14,3": @"iPad Pro 11\" (4ª geração)", @"iPad14,4": @"iPad Pro 11\" (4ª geração)",
            @"iPad14,5": @"iPad Pro 12.9\" (6ª geração)", @"iPad14,6": @"iPad Pro 12.9\" (6ª geração)",
            @"iPad14,8": @"iPad Air 11\" (M2)", @"iPad14,9": @"iPad Air 11\" (M2)",
            @"iPad14,10": @"iPad Air 13\" (M2)", @"iPad14,11": @"iPad Air 13\" (M2)",
            @"iPad15,3": @"iPad Air 11\" (M3)", @"iPad15,4": @"iPad Air 13\" (M3)",
            @"iPad16,1": @"iPad mini (A17 Pro)", @"iPad16,2": @"iPad mini (A17 Pro)",
            @"iPad16,3": @"iPad Pro 11\" (M4)", @"iPad16,4": @"iPad Pro 11\" (M4)",
            @"iPad16,5": @"iPad Pro 13\" (M4)", @"iPad16,6": @"iPad Pro 13\" (M4)",
            @"iPad15,7": @"iPad (A16)", @"iPad15,8": @"iPad (A16)",
            @"iPod9,1": @"iPod touch (7ª geração)",
        };
    });
    NSString *name = names[machine];
    return name.length ? name : (fallback.length ? fallback : machine);
}

@interface EXDeviceInfo ()
@property (nonatomic, copy, readwrite) NSString *deviceId;
@property (nonatomic, copy, readwrite) NSString *modelName;
@property (nonatomic, copy, readwrite) NSString *machine;
@property (nonatomic, copy, readwrite) NSString *osVersion;
@property (nonatomic, copy, readwrite) NSString *osBuild;
@property (nonatomic, copy, readwrite) NSString *appVersion;
@property (nonatomic, copy, readwrite) NSString *appBuild;
@property (nonatomic, copy, readwrite) NSString *route;
@property (nonatomic, copy, readwrite) NSString *hotdogStatus;
@property (nonatomic, readwrite) NSInteger accessRoutePreference;
@property (nonatomic, readwrite) BOOL iosSupported;
@property (nonatomic, readwrite) BOOL worseQueryAvailable;
@property (nonatomic, readwrite) BOOL worseQuerySupportedOS;
@property (nonatomic, readwrite) BOOL hotdogHasCarrier;
@property (nonatomic, readwrite) BOOL kernelSupported;
@property (nonatomic, readwrite) BOOL kernelActive;
@property (nonatomic, readwrite) NSInteger kernelState;
@property (nonatomic, copy, readwrite) NSString *kernelStatusText;
@property (nonatomic, copy, readwrite) NSString *kernelDiagnosticText;
@property (nonatomic, readwrite) BOOL badQuerySupported;
@property (nonatomic, readwrite) BOOL badQueryActive;
@property (nonatomic, copy, readwrite) NSString *badQueryStatusText;
@end

@implementation EXDeviceInfo

+ (NSString *)_deviceIdentifier
{
    // v2 device binding: device.id is a random UUID persisted in the Keychain
    // (stable across launches, logout and reinstalls while the Keychain does).
    NSString *keychainID = [EXKeychain loadOrCreateDeviceID];
    if (keychainID.length) return keychainID;
    // Defensive fallbacks only if the Keychain is unavailable.
    NSString *vendor = UIDevice.currentDevice.identifierForVendor.UUIDString;
    if (vendor.length) return vendor;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *stored = [defaults stringForKey:EXFallbackDeviceIDDefaultsKey];
    if (stored.length) return stored;
    NSString *fresh = NSUUID.UUID.UUIDString.lowercaseString;
    [defaults setObject:fresh forKey:EXFallbackDeviceIDDefaultsKey];
    return fresh;
}

/// Runs the WQ probes once per process on a background queue. The expensive
/// call is wq_hotdog_has_carrier() (bookmark + iCloud lookups; ~4 s on the
/// simulator) — it used to run on the main thread in every currentDevice call.
+ (void)prewarmProbes
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
            BOOL worse = wq_worse_query_available();
            BOOL worseOS = wq_worse_query_supported_os();
            NSInteger preference = (NSInteger)wq_access_route();
            BOOL needsCarrier = !worse || preference == WQAccessRoutePreferHotdog;
            CFAbsoluteTime carrierStart = CFAbsoluteTimeGetCurrent();
            BOOL carrier = needsCarrier ? wq_hotdog_has_carrier() : NO;
            double carrierMs = (CFAbsoluteTimeGetCurrent() - carrierStart) * 1000.0;
            @synchronized(EXDeviceInfo.class) {
                sProbeWorseQueryAvailable = worse;
                sProbeWorseQuerySupportedOS = worseOS;
                sProbeAccessRoutePreference = preference;
                sProbeHotdogHasCarrier = carrier;
                sProbeReady = YES;
            }
            NSString *identity = wq_hotdog_identity_problem();
            wq_log(@"EXTERNAL: probe de dispositivo em background: %.0f ms (carrier %.0f ms, carrierProbe=%d, carrier=%d, rota %@, status=%@, identidade=%@, %@)",
                   (CFAbsoluteTimeGetCurrent() - start) * 1000.0, carrierMs, needsCarrier ? 1 : 0, carrier ? 1 : 0,
                   worse ? @"worse_query" : @"hotd0g", wq_hotdog_status() ?: @"unknown",
                   identity.length ? EXHotdogIdentityPTBR(identity) : @"ok", EXSignatureSummary());
        });
    });
}

+ (BOOL)hotdogCarrierProbeReady
{
    @synchronized(EXDeviceInfo.class) { return sProbeReady; }
}

+ (BOOL)hotdogHasCarrierCached
{
    @synchronized(EXDeviceInfo.class) { return sProbeReady && sProbeHotdogHasCarrier; }
}

+ (BOOL)waitForHotdogCarrierProbe:(NSTimeInterval)timeout
{
    // Never block the main thread on this probe.
    if (NSThread.isMainThread) return [self hotdogHasCarrierCached];
    [self prewarmProbes];
    NSTimeInterval wait = timeout > 0.0 ? timeout : 0.0;
    CFAbsoluteTime deadline = CFAbsoluteTimeGetCurrent() + wait;
    for (;;) {
        BOOL ready = NO;
        BOOL carrier = NO;
        @synchronized(EXDeviceInfo.class) {
            ready = sProbeReady;
            carrier = sProbeHotdogHasCarrier;
        }
        if (ready) return carrier;
        if (CFAbsoluteTimeGetCurrent() >= deadline) break;
        [NSThread sleepForTimeInterval:0.02];
    }
    return [self hotdogHasCarrierCached];
}

+ (void)noteHotdogCarrierSaved
{
    @synchronized(EXDeviceInfo.class) {
        sProbeHotdogHasCarrier = YES;
        sProbeReady = YES;
    }
    wq_log(@"EXTERNAL: cache de carrier atualizado (pasta salva pelo seletor): hasCarrier=%d status=%@",
           wq_hotdog_has_carrier() ? 1 : 0, wq_hotdog_status() ?: @"unknown");
}

+ (instancetype)currentDevice
{
    // Async, once per process: never call wq_hotdog_has_carrier() on main.
    [self prewarmProbes];
    EXDeviceInfo *info = [EXDeviceInfo new];
    NSBundle *bundle = NSBundle.mainBundle;
    NSDictionary *plist = bundle.infoDictionary ?: @{};
    NSString *machine = EXMachineIdentifier();
    UIDevice *device = UIDevice.currentDevice;
    info.deviceId = [self _deviceIdentifier];
    info.machine = machine;
    info.modelName = EXMarketingModelName(machine, device.model);
    info.osVersion = device.systemVersion.length ? device.systemVersion : @"0.0";
    info.osBuild = EXOSBuild();
    info.appVersion = plist[@"CFBundleShortVersionString"] ?: @"1.2.6";
    info.appBuild = plist[@"CFBundleVersion"] ?: @"21";
    CFAbsoluteTime probeStart = CFAbsoluteTimeGetCurrent();
    info.iosSupported = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 15;

    BOOL ready = NO;
    BOOL worse = NO, worseOS = NO, carrier = NO;
    NSInteger preference = WQAccessRouteAuto;
    @synchronized(EXDeviceInfo.class) {
        ready = sProbeReady;
        worse = sProbeWorseQueryAvailable;
        worseOS = sProbeWorseQuerySupportedOS;
        preference = sProbeAccessRoutePreference;
        carrier = sProbeHotdogHasCarrier;
    }
    if (ready) {
        info.worseQueryAvailable = worse;
        info.worseQuerySupportedOS = worseOS;
        info.accessRoutePreference = preference;
    } else {
        // Cheap, non-blocking defaults until the background probe finishes:
        // availability/preference are cheap; the carrier probe is not.
        info.worseQueryAvailable = wq_worse_query_available();
        info.worseQuerySupportedOS = wq_worse_query_supported_os();
        info.accessRoutePreference = (NSInteger)wq_access_route();
    }
    // wq_hotdog_status() is a cheap locked copy; always show the live value.
    info.hotdogStatus = wq_hotdog_status() ?: @"unknown";
    info.hotdogHasCarrier = ready ? carrier : NO;
    // Kernel (iOS 17–18.7.1) and bad_query (iOS 26.0–26.6.1) route state.
    // Both are pure/cached reads: safe on the main thread (no probe here).
    info.kernelSupported = [EXKernelExploit isSupported];
    info.kernelActive = [EXKernelExploit isActive];
    info.kernelState = (NSInteger)[EXKernelExploit state];
    info.kernelStatusText = [EXKernelExploit statusText] ?: @"kernel indisponível";
    info.kernelDiagnosticText = [EXKernelExploit lastDiagnostic] ?: @"";
    info.badQuerySupported = [EXBadQuery isSupported];
    info.badQueryActive = [EXBadQuery isActive];
    info.badQueryStatusText = [EXBadQuery statusText] ?: @"bad_query indisponível";
    if ((CFAbsoluteTimeGetCurrent() - probeStart) * 1000.0 >= 100.0) {
        wq_log(@"EXTERNAL: EXDeviceInfo.currentDevice (cache=%d) levou %.0f ms",
               ready ? 1 : 0, (CFAbsoluteTimeGetCurrent() - probeStart) * 1000.0);
    }

    NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    NSString *route = @"unknown";
    if (info.iosSupported) {
        // Route matrix (task-35, lead rev 3):
        //   iOS 17.0–17.7.x / 18.0–18.7.1 -> kernel (unless it failed)
        //   iOS 26.0–26.6.1               -> bad_query (unless it failed)
        //   iOS 26.7–27.2 / 27.3 beta 1   -> worse_query (existing WQ logic)
        //   iOS 15/16, 18.7.2+, 27.3 b2+  -> hotd0g (existing WQ logic)
        // A failed kernel/bad_query falls through to the pre-existing logic so
        // the current route (hotd0g with carrier, worse_query) is the fallback.
        if (info.kernelSupported && info.kernelState != EXKernelStateFailed) {
            route = @"kernel";
        } else if (info.badQuerySupported && [EXBadQuery state] != EXBadQueryStateFailed) {
            route = @"bad_query";
        } else {
            WQAccessRoute effectivePreference = (WQAccessRoute)info.accessRoutePreference;
            if (effectivePreference == WQAccessRoutePreferHotdog) {
                BOOL hotdogReady = major < 18 || info.hotdogHasCarrier;
                route = (hotdogReady || !info.worseQueryAvailable) ? @"hotd0g" : @"worse_query";
            } else if (effectivePreference == WQAccessRouteWorseQueryOnly) {
                route = info.worseQueryAvailable ? @"worse_query" : @"unknown";
            } else {
                // task-40: worse_query gate (26.7–27.2 / 27.3 beta 1) when
                // wq_worse_query_available() is true; otherwise hotd0g.
                // needsHotdogCarrier returns NO when worse_query is available.
                route = info.worseQueryAvailable ? @"worse_query" : @"hotd0g";
            }
        }
    }
    info.route = route;
    return info;
}

- (BOOL)carrierRequired
{
    NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    // While the background probe is still running the carrier state is
    // unknown, not "missing": don't tell the user to configure it yet.
    return self.iosSupported && [self.route isEqualToString:@"hotd0g"] && major >= 18 &&
           [EXDeviceInfo hotdogCarrierProbeReady] && !self.hotdogHasCarrier;
}

/// "carrier OK" / "verificando carrier…" / "carrier não configurado".
- (NSString *)_carrierStateText
{
    if (self.hotdogHasCarrier) return @"carrier OK";
    if (![EXDeviceInfo hotdogCarrierProbeReady]) return @"verificando carrier…";
    return @"carrier não configurado";
}

- (NSString *)routeText
{
    if ([self.route isEqualToString:@"kernel"]) return @"kernel";
    if ([self.route isEqualToString:@"bad_query"]) return @"bad_query";
    if ([self.route isEqualToString:@"worse_query"]) return @"worse_query";
    if ([self.route isEqualToString:@"hotd0g"]) return @"hotd0g";
    return @"Indisponível";
}

/// Short PT-BR kernel state used in the "kernel · iOS 18.2.1 · estado" line.
- (NSString *)_kernelStateLine
{
    switch ((EXKernelState)self.kernelState) {
        case EXKernelStateActive:
            return [EXKernelExploit verdict] == EXKernelVerdictLimited ? @"ativo (limitado)" : @"ativo (completo)";
        case EXKernelStateRunning:
            return @"ativando…";
        case EXKernelStateFailed:
            return @"falhou — usando hotd0g";
        case EXKernelStateIdle:
            return @"aguardando confirmação";
        case EXKernelStateUnsupported:
        default:
            return @"indisponível";
    }
}

- (NSString *)compatibilityText
{
    if (!self.iosSupported) return @"iOS 15 ou superior é necessário";
    NSInteger major = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    if ([self.route isEqualToString:@"kernel"]) {
        return [NSString stringWithFormat:@"kernel · iOS %@ · %@", self.osVersion, [self _kernelStateLine]];
    }
    if ([self.route isEqualToString:@"bad_query"]) {
        NSString *state = self.badQueryActive ? @"ativo" : @"verificando";
        return [NSString stringWithFormat:@"bad_query · iOS %@ · %@", self.osVersion, state];
    }
    if ([self.route isEqualToString:@"worse_query"]) {
        NSString *group = wq_app_group().length ? @"App Group OK" : @"App Group ausente";
        return [NSString stringWithFormat:@"worse_query · iOS %@ · %@", self.osVersion, group];
    }
    if ([self.route isEqualToString:@"hotd0g"]) {
        if (major < 18) return [NSString stringWithFormat:@"hotd0g · iOS %@ · sem carrier necessário", self.osVersion];
        return [NSString stringWithFormat:@"hotd0g · iOS %@ · %@", self.osVersion, [self _carrierStateText]];
    }
    return [NSString stringWithFormat:@"Rota indisponível · iOS %@", self.osVersion];
}

+ (NSString *)signatureSummary
{
    return EXSignatureSummary();
}

+ (NSString *)hotdogDiagnosticText
{
    return [[self currentDevice] hotdogDiagnosticText];
}

- (NSString *)signatureSummary
{
    return EXSignatureSummary();
}

- (NSString *)hotdogDiagnosticText
{
    if (![self.route isEqualToString:@"hotd0g"]) return self.compatibilityText;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    [parts addObject:[NSString stringWithFormat:@"hotd0g · iOS %@", self.osVersion]];
    [parts addObject:[self _carrierStateText]];
    NSString *identity = wq_hotdog_identity_problem();
    if (identity.length) [parts addObject:EXHotdogIdentityPTBR(identity)];
    NSString *status = wq_hotdog_status();
    if (status.length && [status rangeOfString:@"not probed yet"].location == NSNotFound &&
        ![status hasPrefix:@"reset;"]) {
        [parts addObject:[@"status: " stringByAppendingString:EXHotdogStatusPTBR(status)]];
    }
    if (wq_hotdog_service_refused()) {
        [parts addObject:@"serviço Atalhos (siriactionsd) recusou a conexão; reinicie o aparelho"];
    }
    [parts addObject:EXSignatureSummary()];
    return [parts componentsJoinedByString:@" · "];
}

- (NSString *)worseQueryDiagnosticText
{
    // task-43: built by WQAccess (build + patched flag, availability, App
    // Group, access route, learned query flags, ContainerManager index size).
    return wq_worse_query_diagnostic();
}

- (NSDictionary<NSString *, id> *)dictionaryForAPI
{
    return @{
        @"id": self.deviceId ?: @"",
        @"model": self.machine ?: @"unknown",
        @"os_version": self.osVersion ?: @"",
        @"os_build": self.osBuild ?: @"",
        @"app_version": self.appVersion ?: @"",
        @"app_build": self.appBuild ?: @"",
        @"route": self.route ?: @"unknown",
    };
}

@end
