//
//  EXDeviceInfo.h
//  EXTERNAL IOS
//
//  Device / build / access-route information for the login payload and the
//  Conta screen.  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface EXDeviceInfo : NSObject

/// Stable device.id: random UUID persisted in the Keychain (v2 device binding);
/// identifierForVendor / persisted UUID are defensive fallbacks only.
@property (nonatomic, copy, readonly) NSString *deviceId;
/// Marketing model name when known ("iPhone 14 Pro"), else UIDevice.model.
@property (nonatomic, copy, readonly) NSString *modelName;
/// utsname.machine, e.g. "iPhone14,2".
@property (nonatomic, copy, readonly) NSString *machine;
/// e.g. "18.5".
@property (nonatomic, copy, readonly) NSString *osVersion;
/// kern.osversion, e.g. "22F76".
@property (nonatomic, copy, readonly) NSString *osBuild;
@property (nonatomic, copy, readonly) NSString *appVersion;
@property (nonatomic, copy, readonly) NSString *appBuild;

/// "kernel", "bad_query", "worse_query", "hotd0g" or "unknown" (sent to the
/// API as device.route).
@property (nonatomic, copy, readonly) NSString *route;
/// "kernel", "bad_query", "worse_query", "hotd0g" or "Indisponível" (PT-BR,
/// for the Conta screen).
@property (nonatomic, copy, readonly) NSString *routeText;
/// One-line diagnostic: "hotd0g · iOS 18.5 · carrier OK" (PT-BR).
@property (nonatomic, copy, readonly) NSString *compatibilityText;

@property (nonatomic, readonly) BOOL iosSupported;
@property (nonatomic, readonly) BOOL worseQueryAvailable;
@property (nonatomic, readonly) BOOL worseQuerySupportedOS;
@property (nonatomic, readonly) BOOL hotdogHasCarrier;
/// Kernel route (ported from 3105): iOS 17.0–17.7.x and 18.0–18.7.1 only;
/// A10 + iOS 17 and 18.7.2+ are refused; never on the simulator.
@property (nonatomic, readonly) BOOL kernelSupported;
/// YES after the 3105 chain completed (verdict full OR limited).
@property (nonatomic, readonly) BOOL kernelActive;
/// EXKernelState raw value (0 unsupported, 1 idle, 2 running, 3 active, 4 failed).
@property (nonatomic, readonly) NSInteger kernelState;
/// PT-BR short kernel state ("kernel ativo (completo)", "kernel disponível"…).
@property (nonatomic, copy, readonly) NSString *kernelStatusText;
/// PT-BR kernel diagnostic from the last attempt (no secrets).
@property (nonatomic, copy, readonly) NSString *kernelDiagnosticText;
/// bad_query route: iOS 26.0–26.6.1 only (3105/3105-recente bad_query).
@property (nonatomic, readonly) BOOL badQuerySupported;
@property (nonatomic, readonly) BOOL badQueryActive;
@property (nonatomic, copy, readonly) NSString *badQueryStatusText;
/// YES when the only route is hotd0g (iOS 18+/27) and no carrier is configured.
@property (nonatomic, readonly) BOOL carrierRequired;
/// wq_hotdog_status() — a short reason for the last hotd0g failure, never nil.
@property (nonatomic, copy, readonly) NSString *hotdogStatus;
/// Raw WQAccessRoute value (0 automatic, 1 prefer hotd0g, 2 worse_query only).
@property (nonatomic, readonly) NSInteger accessRoutePreference;
/// Signature summary for the hotd0g/Siri path: the bundle ID the Siri
/// Shortcuts service sees (application-identifier or signing id) vs the
/// installed bundle ID (PT-BR, e.g. "assinatura confere (com.proxyremote.externalios)").
@property (nonatomic, copy, readonly) NSString *signatureSummary;
/// One-line PT-BR diagnostic for the hotd0g route: iOS, carrier state, live
/// wq_hotdog_status() (translated when known), identity problem (seen ×
/// installed), signature summary and service-refused hint. Never nil; for
/// Conta's compatibility footer and error alerts.
@property (nonatomic, copy, readonly) NSString *hotdogDiagnosticText;
/// task-43: one-line worse_query diagnostic for the Conta screen and "Copiar
/// diagnóstico": iOS build + patched flag, availability, App Group, access
/// route, learned query flags and ContainerManager index size. Never nil.
@property (nonatomic, copy, readonly) NSString *worseQueryDiagnosticText;

+ (instancetype)currentDevice;
/// JSON payload for POST /api/external/login ("device" object).
- (NSDictionary<NSString *, id> *)dictionaryForAPI;

/// Starts (once per process, on a background queue) the WQ route/carrier/status
/// probe. wq_hotdog_has_carrier() does bookmark/iCloud lookups (~4 s measured)
/// and is NEVER called on the main thread. currentDevice reads the cached
/// snapshot; callers that need the result off-main can wait for it.
+ (void)prewarmProbes;
+ (BOOL)hotdogCarrierProbeReady;
+ (BOOL)hotdogHasCarrierCached;
/// Off-main only: waits up to `timeout` for the single background probe and
/// returns the cached carrier flag (NO on timeout/unknown). Main-thread callers
/// get the cached value immediately without blocking.
+ (BOOL)waitForHotdogCarrierProbe:(NSTimeInterval)timeout;
/// Updates the cached carrier probe after wq_hotdog_set_carrier_url() saved a
/// folder: without this, a probe that finished before the picker (carrier=NO)
/// would keep needsHotdogCarrier returning YES forever and the hotd0g route
/// would fail even after the user chose a valid folder.
+ (void)noteHotdogCarrierSaved;
/// Class-level convenience for the two diagnostics above (same text as the
/// instance properties; useful before a device object is available).
+ (NSString *)signatureSummary;
+ (NSString *)hotdogDiagnosticText;

@end

NS_ASSUME_NONNULL_END
