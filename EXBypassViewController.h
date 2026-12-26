//
//  EXBypassViewController.h
//  EXTERNAL IOS
//
//  BYPASS tab (third tab, between Início and Conta; 1.1.0 / task-47):
//  delays the Free Fire login-history clock through the NEW, independent
//  BYPASS service — never the Proxy Remote API / old domain.
//
//  Screens:
//    - hours stepper 1..48 (default 2; GET/POST {base}/bypass/hours; local
//      fallback when the service is not configured yet);
//    - "Baixar certificado" -> Safari opens {base}/bypass/ca (CA-only
//      .mobileconfig for the new mitmproxy CA);
//    - "Conectar" -> Safari opens {base}/bypass/profile (IKEv2 VPN profile with
//      embedded client identity + CA and OnDemand AlwaysConnect; iOS connects
//      by itself after the profile is installed);
//    - instructions (trust the certificate in Settings) and service status.
//
//  The service base URL is EMPTY by default (shows "em preparação"): set the
//  single constant EXBypassServiceBaseURL below, or override it without a
//  rebuild through Info.plist key EX_BypassBaseURL / env EX_BYPASS_BASE_URL.
//  The optional bypass-only token (X-Bypass-Token) uses the same mechanism:
//  EXBypassServiceToken / EX_BypassToken / EX_BYPASS_TOKEN. Never logged.
//
//  GPL-3.0-or-later.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Single place to set the NEW BYPASS service base.
/// Final base (once the deploy is confirmed): https://proxyios.online (origin;
/// the paths are /bypass/*). A base ending in "/bypass" is tolerated too.
/// Empty = "em preparação" (no network calls; connect buttons disabled).
FOUNDATION_EXPORT NSString *const EXBypassServiceBaseURL;
/// Optional bypass-only token (empty = none; never logged / never in the repo).
FOUNDATION_EXPORT NSString *const EXBypassServiceToken;

/// Paths of the new BYPASS service (relative to the base URL).
FOUNDATION_EXPORT NSString *const EXBypassRootsPath;   // /bypass/roots (one profile: 2 root CAs)
FOUNDATION_EXPORT NSString *const EXBypassCAPath;      // /bypass/ca (legacy MITM-only)
FOUNDATION_EXPORT NSString *const EXBypassProfilePath; // /bypass/profile
FOUNDATION_EXPORT NSString *const EXBypassHoursPath;   // /bypass/hours
FOUNDATION_EXPORT NSString *const EXBypassStatusPath;  // /bypass/status

@interface EXBypassViewController : UIViewController

/// Refreshes hours/status when EXMainTabController makes the BYPASS tab visible.
- (void)handleBecameVisible;

/// Resolved base URL (Info.plist EX_BypassBaseURL > env EX_BYPASS_BASE_URL >
/// EXBypassServiceBaseURL; trimmed, trailing slash removed). Empty = not set.
+ (NSString *)resolvedServiceBaseURL;
/// Resolved optional token (Info.plist EX_BypassToken > env EX_BYPASS_TOKEN >
/// EXBypassServiceToken). Empty = no auth header.
+ (NSString *)resolvedServiceToken;

@end

NS_ASSUME_NONNULL_END
