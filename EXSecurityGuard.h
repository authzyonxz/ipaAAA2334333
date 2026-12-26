//
//  EXSecurityGuard.h
//  EXTERNAL IOS
//
//  Client-side anti-crack checks (defense in depth; the real boundary is the
//  server: product keys, device binding, signed session, AEAD, revocation).
//
//  task-32 base: P_TRACED debugger, DYLD_INSERT_LIBRARIES, Frida default ports,
//  classic jailbreak/hook paths, plus ptrace(PT_DENY_ATTACH).
//
//  task-75 layers (conservative, no false positive on legitimate devices):
//   - anti-injection: loaded dyld images (_dyld_image_count/_dyld_get_image_name)
//     matched ONLY against known instrumentation/tweak image markers.
//     HARD (block): Frida/gadget and cycript/cynject in THIS process.
//     SOFT (attestation/score only; never blocks alone): Substrate,
//     libsubstitute, libhooker, ElleKit, tweak inject/loader/support — a
//     TrollStore/JB environment can load these in every process legitimately.
//     App/system/TrollStore loader images are never flagged by path alone;
//   - environment: DYLD_* / FRIDA_* injection knobs, plus Frida ports
//     27042/27043/27044;
//   - bundle/build integrity: allowlist of valid bundle IDs (MHA default,
//     appid-sagittarius variant, standard), external executable name,
//     CFBundleShortVersionString / CFBundleVersion expected by this release;
//   - signing identity (application-identifier / signing id vs bundle) is a
//     SOFT signal in the attestation (`identity_ok`) and never blocks a
//     legitimate re-sign by itself; bundle/build mismatches are hard;
//   - SecStaticCodeCheckValidity/CDHash are intentionally NOT used as a gate:
//     ad-hoc/TrollStore/Signulous re-signs change CDHash/requirements. This
//     was evaluated and documented in EXTERNAL-SECURITY-CONTRACT.md.
//
//  Default posture: block login/refresh/activations when compromised. A
//  simulator build (EXTERNAL_SIMULATOR=1) skips the checks unless
//  EX_SECURITY_STRICT_SIM=1 is set, so the CI smoke can run on a Mac.
//
//  GPL-3.0-or-later.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EXSecurityThreat) {
    EXSecurityThreatNone = 0,
    EXSecurityThreatDebugger,
    EXSecurityThreatInjection,
    EXSecurityThreatFrida,
    EXSecurityThreatJailbreak,
    // task-75 (appended to preserve the old numeric values)
    EXSecurityThreatInjectedLibrary,
    EXSecurityThreatBundleMismatch,
    EXSecurityThreatBuildMismatch,
    EXSecurityThreatSignature, // reserved: signing identity is soft (identity_ok)
};

@interface EXSecurityGuard : NSObject

+ (instancetype)sharedGuard;
/// Installs ptrace(PT_DENY_ATTACH). Called from +load and EXSession init.
+ (void)installAntiDebugging;
/// Runs the checks (cached briefly). Safe to call from the main thread.
- (BOOL)isCompromised;
/// Last detected threat (EXSecurityThreatNone when clean).
- (EXSecurityThreat)threat;
/// Stable identifier for the server attestation: "none", "ptrace", "dyld",
/// "injected_lib", "frida_port", "jailbreak_path", "bundle_mismatch",
/// "build_mismatch" (or "signature" for the reserved soft enum value).
- (NSString *)threatIdentifier;
/// Generic PT-BR message shown to the user (never reveals which check fired).
- (NSString *)blockedMessage;

#pragma mark Identity / version (read from SecTask + Info.plist)

/// Bundle IDs accepted by this build: default MHA, appid-sagittarius variant
/// and the standard bundle (com.proxyremote.externalios). Anything else is a
/// hard bundle_mismatch.
+ (NSArray<NSString *> *)allowedBundleIdentifiers;
/// Version/build compiled into this release (must match Info.plist; verified
/// by scripts/verify_external_ios.py and the task-75 tests).
+ (NSString *)expectedAppVersion;
+ (NSString *)expectedAppBuild;
- (NSString *)bundleIdentifier;
/// SecTaskCopySigningIdentifier (fallback: application-identifier / bundle).
- (NSString *)signingIdentifier;
/// application-identifier entitlement value ("" when the install has none,
/// e.g. some ad-hoc builds).
- (NSString *)applicationIdentifier;
/// SOFT coherence: application-identifier suffix (after team id) == bundle, or
/// signing identifier == bundle when there is no application-identifier.
/// Wildcard app ids / Signulous-like re-signs are reported as false but never
/// block by themselves (the server can score it; hotd0g has its own rules).
- (BOOL)signingIdentityCoherent;

#pragma mark Anti-injection helpers

/// Official, unit-testable marker check. Only names matching known
/// instrumentation/tweak images are suspicious; app/system/TrollStore loader
/// paths are not flagged merely for their path.
+ (BOOL)isSuspiciousInjectedImagePath:(NSString *)imagePath;
/// The full marker list (hard + soft; split-string light obfuscation).
+ (NSArray<NSString *> *)suspiciousInjectedImageMarkers;
/// HARD instrumentation markers: Frida/gadget + cycript/cynject (clear
/// instrumentation in this process; safe to block).
+ (NSArray<NSString *> *)hardInjectedImageMarkers;
/// SOFT tweak-environment markers: Substrate, libsubstitute, libhooker,
/// ElleKit, tweak inject/loader/support. Reported in the attestation
/// (`soft_signals`/`injected_images`) for server scoring; NEVER blocks alone.
+ (NSArray<NSString *> *)softTweakImageMarkers;
+ (BOOL)isHardInjectedImagePath:(NSString *)imagePath;
+ (BOOL)isSoftTweakImagePath:(NSString *)imagePath;

#pragma mark Server attestation (task-75)

/// app_integrity object (schema 1):
/// {schema, guard:"ok"|"compromised", threat, build, version, bundle,
///  signing_id, application_identifier, identity_ok, soft_signals,
///  injected_images, ts}.
/// The API client adds device_id/os/os_build/model/machine/route. No secrets.
- (NSDictionary<NSString *, id> *)attestationDictionary;

@end

NS_ASSUME_NONNULL_END
